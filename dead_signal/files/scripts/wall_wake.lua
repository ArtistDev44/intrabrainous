-- DEAD SIGNAL — de rares corps muraux qui se détachent (mode zombie). Réglages : config.wallWake
-- et Options > « Morts au mur qui se réveillent ».
--
-- Environ un mort au mur sur vingt (tirage tenu de la carte et de sa place, plafond par carte)
-- est « encore vivant ». Rien ne le distingue tant que le joueur n'approche pas. Alors :
--   1. il frémit et la colonie craque (cfg.warning) ; le zombie de son espèce est déjà là,
--      invisible et inerte sous l'image ;
--   2. des fissures courent autour de lui (cfg.cracks) ;
--   3. la matière cède par morceaux, en trois fois, et il s'affaisse (cfg.detach) ;
--   4. il tombe en avant (cfg.fall), reste face contre terre (cfg.prone), puis se relève en
--      trois temps (cfg.rise), hébété (cfg.stagger), et chasse.
-- À tout moment avant d'être debout, un tir, un coup ou le joueur à moins de cfg.snap px le
-- fait se dresser aussitôt : jamais de cible offerte. Dès la chute, c'est la planche du zombie
-- qui est dessinée (poses dive et wake), et le mur garde l'empreinte vide (fungus_field.remove,
-- puis notre image déchirée).
--
-- Un ennemi de la carte (z.converted) : hors vague, hors plafond, sans effet sur le score ni les
-- objectifs ; il meurt comme les autres. Les places déjà ouvertes sont dans la sauvegarde.
-- Coût : au plus cfg.max distances par image ; une seule image peinte par réveil, en bandes de
-- 80 × 64 (wall_wake.ROWS).
local config = require('scripts/config')
local log = require('scripts/log')
local art = require('scripts/fungus_art')
local kit = require('scripts/fungus_kit')
local field = require('scripts/fungus_field')
local species = require('scripts/species')
local safe_zone = require('scripts/safe_zone')
local settings = require('scripts/settings')
local global_mode = require('scripts/global_mode')
local zombie_types = require('scripts/zombie_types')

local wall_wake = {}

wall_wake.KEY = 'ds_wall_wake'
wall_wake.IMPRINT_PRIORITY = 2.535 -- juste sur les colonies du sol (2,53)
wall_wake.OVER_PRIORITY = 19.545   -- sur les colonies des murs (19,53), sous les personnages (~20)
wall_wake.BURST = 1.1              -- s : débris et spores de l'arrachement
--- Les bandes de l'image d'un réveil : le corps seul, les fissures qui avancent, le vide qui
--- s'ouvre autour de lui, l'empreinte.
wall_wake.ROWS = { 'corpse', 'crack1', 'crack2', 'crack3', 'open1', 'open2', 'open3', 'torn' }
--- Poses de la planche du zombie (scripts/zombie_painter.lua), dans l'ordre de la relevée.
wall_wake.FALLING = 'pose_dive_1'
wall_wake.RISING = { 'pose_dive_3', 'pose_dive_2', 'pose_wake_1' }
wall_wake.DAZED = { 'pose_wake_2', 'pose_wake_3' }

local floor, sqrt, sin, cos, min, max, abs, pi =
	math.floor, math.sqrt, math.sin, math.cos, math.min, math.max, math.abs, math.pi
local FAR = 100000 -- px : le zombie caché est dessiné hors champ (comme les jambes de slumber.lua)
local W, H, WALL = 80, 64, art.WALL

local state          -- { world, map, spots, wake, stagger, imprints, bursts, clock, wait, used }
local pending        -- données lues dans une sauvegarde
local hooked = false
local deps = {}
local objects, renderer

local function cfg() return config.wallWake end
local function dlog(msg) log.write('[mur] ' .. tostring(msg)) end
local function engine() return deps.love or love end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if ok then return a, b end
end

local function sound(name, npc)
	local ok, director = pcall(require, 'scripts/audio_director')
	if not ok then return end
	pcall(function()
		if npc then director.playAt(name, npc, 0.9) else director.play(name) end
	end)
end

function wall_wake.setDeps(d) deps = d or {} end

-- ---------------------------------------------------------------------------
-- Le tirage
-- ---------------------------------------------------------------------------

--- Empreinte stable de la carte et d'une place, dans [0, 1[.
function wall_wake.roll(map, x, y)
	local h = 11
	for i = 1, #map do h = (h * 48271 + map:byte(i) + 1) % 2147483647 end
	h = (h * 48271 + floor(x) + 1) % 2147483647
	h = (h * 48271 + floor(y) + 1) % 2147483647
	for _ = 1, 3 do h = (h * 48271 + 1) % 2147483647 end
	return h / 2147483647
end

local function spotKey(item) return floor(item.x) .. ':' .. floor(item.y) end

--- Les morts de cette carte qui peuvent se réveiller. Fonction pure.
-- @param items liste de walls.plan (l'indice est l'identifiant de fungus_field)
function wall_wake.choose(map, items, chance, limit)
	local out = {}
	for id, item in ipairs(items or {}) do
		if item.family == 'body' then
			local r = wall_wake.roll(map, item.x, item.y)
			if r < chance then out[#out + 1] = { id = id, item = item, roll = r } end
		end
	end
	table.sort(out, function(a, b)
		if a.roll ~= b.roll then return a.roll < b.roll end
		return a.id < b.id
	end)
	for i = #out, limit + 1, -1 do out[i] = nil end
	return out
end

-- ---------------------------------------------------------------------------
-- Les images : le corps seul (il frémit), les fissures, le vide et l'empreinte
-- ---------------------------------------------------------------------------

local BLACK = { 10, 6, 4 }

local function segment(x, y, x0, y0, x1, y1, r)
	local dx, dy = x1 - x0, y1 - y0
	local t = max(0, min(1, ((x - x0) * dx + (y - y0) * dy) / max(0.001, dx * dx + dy * dy)))
	return sqrt((x - x0 - dx * t) ^ 2 + (y - y0 - dy * t) ^ 2) / r
end

--- Distance relative au corps de ce dessin : 1 ou moins, on est sur lui.
function wall_wake.silhouette(design)
	local p = art.pose(art.BODIES[design][2])
	local parts = {}
	local function add(x0, y0, x1, y1, r) parts[#parts + 1] = { x0, y0, x1, y1, r } end
	local sx, sy = (p.sl[1] + p.sr[1]) / 2, (p.sl[2] + p.sr[2]) / 2
	add(sx, sy, p.hips[1], p.hips[2], 10)
	add(p.sl[1], p.sl[2], p.sr[1], p.sr[2], 6)
	add(p.head[1], p.head[2], p.head[1], p.head[2], 7.5)
	for _, a in ipairs(p.arms) do
		local from = a[1] < 0 and p.sl or p.sr
		add(from[1], from[2], a[2], a[3], 5)
		add(a[2], a[3], a[4], a[5], 4)
	end
	for _, l in ipairs(p.legs) do
		add(p.hips[1], p.hips[2], l[2], l[3], 6)
		if l[4] then add(l[2], l[3], l[4], l[5], 5) end
	end
	return function(x, y)
		local best = 9
		for _, s in ipairs(parts) do best = min(best, segment(x, y, s[1], s[2], s[3], s[4], s[5])) end
		return best
	end
end

local function noise(x, y, k) return (sin(x * 12.9898 + y * 78.233 + k * 3.7) * 43758.5453) % 1 end

--- Fissures : des lignes brisées qui partent du bord du corps et fourchent, sombres, avec
--- une lèvre claire. Chaque pixel porte sa distance à la racine (0 à 1) : elles s'allongent.
local function cracks(design, near)
	local out = {}
	local function run(x, y, heading, length, from, width, k)
		for i = 0, length do
			heading = heading + (noise(i, k, design) - 0.5) * (i % 3 == 0 and 1.7 or 0.5)
			x, y = x + cos(heading), y + sin(heading) * 0.8
			local at = from + (1 - from) * i / length
			local px, py = floor(x + 0.5), floor(y + 0.5)
			-- large à la racine, fendue jusqu'au noir ; la lèvre du bas prend un peu de lumière
			local wide = i < length * width and 1 or 0
			if i % 3 ~= 2 then out[#out + 1] = { px + wide, py + 1, at, i < length * 0.4 and 'cap' or 'rim' } end
			out[#out + 1] = { px, py, at, 'deep' }
			if wide == 1 then out[#out + 1] = { px + 1, py, at, 'deep' } end
			if i == floor(length * 0.45) and width > 0 then
				run(x, y, heading + (k % 2 == 0 and 0.9 or -0.9), floor(length * 0.5), at, 0, k + 17)
			end
		end
	end
	for k, heading in ipairs({ -2.8, -0.35, 0.6, 1.35, 2.15, 2.85 }) do
		local a = heading + (noise(k, design, 11) - 0.5) * 0.45
		local x, y = 40, 22
		while near(x, y) <= 1 and x > 0 and x < W - 1 and y > 0 and y < H - 1 do
			x, y = x + cos(a), y + sin(a)
		end
		run(x, y, a, 14 + floor(noise(design, k, 12) * 9), 0, 0.65, k)
	end
	return out
end

--- Morceau de colonie (1 à 3) qui lâche à cet endroit : des blocs irréguliers, ceux d'en bas
--- d'abord, la tête en dernier.
local function chunk(x, y, design)
	local jx = x + (noise(floor(x / 4), floor(y / 4), design + 3) - 0.5) * 8
	local jy = y + (noise(floor(y / 4), floor(x / 4), design + 4) - 0.5) * 8
	local cx, cy = floor(jx / 11), floor(jy / 10)
	local order = cy * -0.34 + noise(cx, cy, design + 5) * 0.8
	return order < -0.45 and 1 or (order < 0.05 and 2 or 3)
end

--- Peint les bandes d'un mort : put(quelle, x, y, couleur, alpha). Fonction pure.
function wall_wake.paint(design, tint, put)
	local base = {}
	art.paint('body', design, tint, function(x, y, c, a) base[y * W + x] = { c, a or 255 } end)
	local near = wall_wake.silhouette(design)
	local tones = kit.tones(tint)
	local hollow, dark = tones.deep, tones.shadow
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local q = base[y * W + x]
			local d = near(x, y) + (noise(floor(x / 3), floor(y / 3), design) - 0.5) * 0.5
			if d <= 1 then
				if q then put('corpse', x, y, q[1], q[2]) end
				-- le creux : noir au fond, plus clair vers les bords, des fibres arrachées
				local c = d < 0.55 and hollow or (noise(x, y, 1) < (d - 0.55) * 1.6 and tones.rim or dark)
				if noise(floor((x + y) / 2), floor((x - y) / 7), 2) > 0.86 then c = tones.rim end
				if d < 0.8 and noise(x, y, 3) > 0.985 then c = tones.pale end
				put('torn', x, y, c, d > 0.9 and 225 or 250)
			elseif q and d <= 1.22 and near(x - 1, y - 2) <= 1 then
				-- la lèvre du creux, éclairée en bas à droite
				put('torn', x, y, noise(x, y, 4) < 0.6 and tones.mid or tones.cap, 255)
			elseif q then
				put('torn', x, y, q[1], q[2])
			end
		end
	end
	for _, q in ipairs(cracks(design, near)) do
		local x, y = q[1], q[2]
		if x >= 0 and y >= 0 and x < W and y < H then
			for stage = 1, 3 do
				if q[3] <= stage / 3 then put('crack' .. stage, x, y, q[4] == 'deep' and BLACK or tones[q[4]], q[4] == 'deep' and 255 or 225) end
			end
		end
	end
	-- le vide : sous lui d'emblée (caché tant qu'il ne s'affaisse pas), puis tout autour, un
	-- morceau après l'autre
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local d = near(x, y) + (noise(floor(x / 2), floor(y / 2), design + 1) - 0.5) * 0.45
			if d <= 1.5 then
				local from = chunk(x, y, design)
				for stage = 1, 3 do
					if d <= 1 or from <= stage then
						local c = d < 0.7 and hollow or (d < 1.3 and dark or tones.rim)
						if d > 1.3 and noise(x, y, 8) < 0.5 then c = tones.mid end
						put('open' .. stage, x, y, c, d > 1.3 and 215 or 250)
					end
				end
			end
		end
	end
	-- fibres encore tendues en travers, et lambeaux tombés au sol devant
	local function strand(x0, y0, x1, y1, sag)
		for i = 0, 30 do
			local t = i / 30
			local x = floor(x0 + (x1 - x0) * t + 0.5)
			local y = floor(y0 + (y1 - y0) * t + sin(t * pi) * sag + 0.5)
			if x >= 0 and y >= 0 and x < W and y < H and (i < 12 or i > 17) then
				put('torn', x, y, i % 5 == 0 and tones.pale or tones.thread, 220)
			end
		end
	end
	strand(24, 14, 46, 24, 4)
	strand(56, 18, 36, 34, 3)
	for i = 1, 16 do
		local x = 18 + floor(noise(i, design, 5) * 44)
		local y = 36 + floor(noise(design, i, 6) * 22)
		put('torn', x, y, i % 3 == 0 and tones.pale or tones.cap, 255)
		put('torn', x + 1, y, tones.rim, 255)
		put('torn', x, y + 1, dark, 220)
	end
end

--- Une seule image par réveil : ses bandes les unes sous les autres (wall_wake.ROWS).
local function images(design, tint)
	local api = engine()
	local data = api.image.newImageData(W, H * #wall_wake.ROWS)
	local row = {}
	for i, name in ipairs(wall_wake.ROWS) do row[name] = (i - 1) * H end
	wall_wake.paint(design, tint, function(which, x, y, c, a)
		if x >= 0 and y >= 0 and x < W and y < H then kit.put(data, x, y + row[which], c[1], c[2], c[3], a) end
	end)
	local image = api.graphics.newImage(data)
	image:setFilter('nearest', 'nearest')
	return image
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

--- La bande `name` : entière, ou sa part sur le mur ('wall') ou sur le sol ('floor').
local function quad(g, name, part)
	state.quads = state.quads or {}
	local key = name .. (part or '')
	if not state.quads[key] then
		local top, height = 0, H
		for i, row in ipairs(wall_wake.ROWS) do
			if row == name then top = (i - 1) * H end
		end
		if part == 'wall' then height = WALL elseif part == 'floor' then top, height = top + WALL, H - WALL end
		state.quads[key] = g.newQuad(0, top, W, height, W, H * #wall_wake.ROWS)
	end
	return state.quads[key]
end

--- Ce qui est hors de l'écran ne se dessine pas.
local function onScreen(x, y)
	local cam = deps.camera or camera
	if not (cam and cam.getViewBox) then return true end
	local ok, vx, vy, vw, vh = pcall(cam.getViewBox, cam)
	if not ok or type(vx) ~= 'number' or type(vw) ~= 'number' then return true end
	return x > vx - 96 and x < vx + vw + 96 and y > vy - 96 and y < vy + vh + 96
end

--- Décalage du frémissement : des secousses de plus en plus rapprochées, 2 puis 3 px.
function wall_wake.shiver(t, warning)
	local k = min(1, t / max(0.1, warning))
	local beat = 0.42 - 0.26 * k
	if t % beat > 0.11 + 0.05 * k then return 0, 0 end
	local amp = k > 0.6 and 3 or 2
	local side = floor(t / 0.055) % 2 == 0 and 1 or -1
	return amp * side, k > 0.35 and floor(t / 0.09) % 2 or 0
end

local function drawShaderless(fn)
	local g = engine().graphics
	local shader = g.getShader()
	if shader then g.setShader() end
	fn(g)
	g.setColor(255, 255, 255, 255)
	if shader then g.setShader(shader) end
end

--- Une empreinte que le feu a eue (scripts/colony_fire.lua) est charbonneuse.
local function tone(g, m)
	if m.burnt then g.setColor(66, 54, 48, 255) else g.setColor(255, 255, 255, 255) end
end

local function drawUnder()
	if not state then return end
	drawShaderless(function(g)
		g.setColor(255, 255, 255, 255)
		for _, m in ipairs(state.imprints) do
			if onScreen(m.item.x, m.item.y) then
				tone(g, m)
				g.draw(m.image, quad(g, 'torn', 'floor'), m.item.x, m.item.y, m.item.angle, 1, 1, W / 2, 0)
			end
		end
	end)
end

local function drawBurst(g, b)
	local tones, t = b.tones, b.t
	local a = b.item.angle
	local nx, ny = -sin(a), cos(a) -- vers le sol
	local u, v = b.u or 0, b.v or 13
	local cx, cy = b.item.x + cos(a) * u + nx * v, b.item.y + sin(a) * u + ny * v
	local power = b.power or 1 -- un morceau qui lâche : moins qu'un corps qui s'arrache
	local fade = 1 - t / wall_wake.BURST
	for i = 1, floor(14 * power) do -- spores
		local spread = (noise(i, 1, b.seed) - 0.5) * 40
		local out = 6 + noise(i, 2, b.seed) * 30 * min(1, t * 2.5)
		local x, y = cx - ny * spread + nx * out * 0.6, cy + nx * spread + ny * out * 0.6
		g.setColor(236, 214, 160, 80 * fade)
		g.circle('fill', floor(x), floor(y - t * 6), 2 + noise(i, 3, b.seed) * 5 * min(1, t * 3))
	end
	for i = 1, floor(22 * power) do -- débris : chapeaux et fibres qui retombent
		local heading = (noise(i, 4, b.seed) - 0.5) * 2.6
		local speed = 18 + noise(i, 5, b.seed) * 55
		local k = 1 - (1 - min(1, t * 1.8)) ^ 2
		local dx, dy = nx * cos(heading) - ny * sin(heading), ny * cos(heading) + nx * sin(heading)
		local x, y = cx + dx * speed * k * 0.6, cy + dy * speed * k * 0.6
		local c = i % 4 == 0 and tones.pale or (i % 2 == 0 and tones.cap or tones.rim)
		g.setColor(c[1], c[2], c[3], 255 * min(1, fade * 2))
		if i % 5 == 0 then
			g.line(floor(x), floor(y), floor(x + dx * 5), floor(y + dy * 5))
		else
			g.rectangle('fill', floor(x), floor(y), i % 3 == 0 and 3 or 2, 2)
		end
	end
end

local function drawOver()
	if not state then return end
	drawShaderless(function(g)
		g.setColor(255, 255, 255, 255)
		for _, m in ipairs(state.imprints) do
			if onScreen(m.item.x, m.item.y) then
				tone(g, m)
				g.draw(m.image, quad(g, 'torn', 'wall'), m.item.x, m.item.y, m.item.angle, 1, 1, W / 2, WALL)
			end
		end
		g.setColor(255, 255, 255, 255)
		local w = state.wake
		if w and not w.detached and onScreen(w.item.x, w.item.y) then
			local du, dv = wall_wake.shiver(w.t, w.warning)
			local a = w.item.angle
			local function layer(name, u, v)
				g.draw(w.image, quad(g, name), w.item.x + cos(a) * u - sin(a) * v,
					w.item.y + sin(a) * u + cos(a) * v, a, 1, 1, W / 2, WALL)
			end
			if w.crack > 0 then layer('crack' .. w.crack, 0, 0) end
			if w.open > 0 then layer('open' .. w.open, 0, 0) end
			-- il s'affaisse d'un cran à chaque morceau qui lâche
			local sag = w.open * 2
			if du ~= 0 or dv ~= 0 or w.open > 0 then
				layer('corpse', du, dv + sag)
			end
			if du ~= 0 or dv ~= 0 then
				-- la poussière qui tombe des attaches
				local tones = kit.tones(w.item.tint)
				g.setColor(tones.pale[1], tones.pale[2], tones.pale[3], 190)
				for i = 1, 6 do
					local u = (noise(i, floor(w.t * 5), 7) - 0.5) * 44
					local v = noise(floor(w.t * 5), i, 8) * 30
					g.rectangle('fill', floor(w.item.x + cos(a) * u - sin(a) * v),
						floor(w.item.y + sin(a) * u + cos(a) * v), 1, 1)
				end
				g.setColor(255, 255, 255, 255)
			end
		end
		for _, b in ipairs(state.bursts) do
			if onScreen(b.item.x, b.item.y) then drawBurst(g, b) end
		end
	end)
end

local function addLayers()
	local target = deps.priorityRenderer or priorityRenderer
	if not (target and target.add and target.remove) then return end
	if not objects then
		objects = { { { draw = drawUnder }, wall_wake.IMPRINT_PRIORITY }, { { draw = drawOver }, wall_wake.OVER_PRIORITY } }
	end
	for _, o in ipairs(objects) do
		if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[o[1]] == nil then
			target:add(o[1], o[2])
		end
	end
	renderer = target
end

-- ---------------------------------------------------------------------------
-- Le zombie caché sous l'image
-- ---------------------------------------------------------------------------

local function isLegs(anim)
	local list = anim and anim.images
	return list ~= nil and tostring(list.baseSpriteName):find('legs', 1, true) ~= nil
end

local function quadOf(npc, name)
	if deps.quadOf then return deps.quadOf(npc.animVar or '', name) end
	local ok, anim = pcall(require, 'scripts/zombie_anim')
	return ok and anim.quadOf(npc.animVar or '', name) or nil
end

--- Le dessin du personnage : hors champ tant que npc.__dsWallHidden, puis la pose de sa
--- planche que dit npc.__dsWallPose.
local function veil(npc)
	npc.__dsWallHidden = true
	local avatar = npc.avatar
	if type(avatar) == 'table' and type(avatar.advanceAnimations) == 'function' and not avatar.__dsWallVeil then
		avatar.__dsWallVeil = true
		local original = avatar.advanceAnimations
		avatar.advanceAnimations = function(self, x, y, rot, anims, ...)
			if npc.__dsWallHidden and not npc.dead then return original(self, x + FAR, y + FAR, rot, anims, ...) end
			local name, anim = npc.__dsWallPose, anims and anims[1]
			local q = name and anim and not npc.dead and not npc.__dsDown and quadOf(npc, name)
			if not (q and q.quad) then return original(self, x, y, rot, anims, ...) end
			if isLegs(anim) then
				-- les poses couchées ont leurs jambes ; debout, celles du jeu restent
				if name:find('dive', 1, true) then return original(self, x + FAR, y + FAR, rot, anims, ...) end
				return original(self, x, y, rot, anims, ...)
			end
			local loaded, poses = pcall(require, 'scripts/zombie_anim')
			if loaded then poses.settle(anim) end
			local frame, ox, oy = anim.curFrame, anim.origOffX, anim.origOffY
			anim.curFrame, anim.origOffX, anim.origOffY = q.quad, (tonumber(q.w) or 48) / 2,
				(tonumber(q.h) or 48) / 2
			local ok, err = pcall(original, self, x, y, rot, { anim }, ...)
			anim.curFrame, anim.origOffX, anim.origOffY = frame, ox, oy
			if not ok then dlog('dessin : ' .. tostring(err)) end
		end
	end
end

--- Taille du personnage à l'écran : plus grand tant qu'il tombe vers le sol.
local function scale(npc, k)
	local avatar = npc.avatar
	if type(avatar) ~= 'table' or type(avatar.setRenderScale) ~= 'function' then return end
	local mirrored = (tonumber(avatar.rScaleX) or 1) < 0 and -1 or 1
	pcall(avatar.setRenderScale, avatar, mirrored * k, k)
end

local function pose(npc, name)
	if npc.__dsWallPose == name then return end
	npc.__dsWallPose = name
	try(npc, 'setUpdated', true)
end

--- Rend au jeu son dessin ordinaire.
local function unveil(npc)
	npc.__dsWallHidden = nil
	pose(npc, nil)
	try(npc, 'setUpdated', true)
end

local function insert(owner, z)
	for _, other in ipairs(owner.zombies) do
		if other == z then return end
	end
	owner.zombies[#owner.zombies + 1] = z
end

--- Débris : (u, v) dans le repère du mort, power 1 pour un corps entier.
local function burst(w, u, v, power)
	state.bursts[#state.bursts + 1] = { item = w.item, t = 0, seed = (w.id * 7 + floor(w.t * 10)) % 97,
		tones = kit.tones(w.item.tint), u = u, v = v, power = power }
end

--- Il quitte le mur : la colonie est arrachée, son corps devient visible.
local function detach(w)
	if w.detached then return end
	w.detached = true
	local npc = w.z.actor
	if w.shadow then try(npc, 'setCanCastShadow', true) end
	field.remove(w.id) -- déjà retirée (le feu) : sans effet
	state.imprints[#state.imprints + 1] = { item = w.item, image = w.image }
	burst(w, 0, 13, 1)
	unveil(npc)
	sound('ds_fung_burst', npc)
end

--- Il se dresse : compté parmi les infectés présents, hébété, puis en chasse.
-- @param dazed vrai : la relevée est allée au bout, il se déplie encore pendant l'hébétude
local function stand(owner, w, dazed)
	if state.wake ~= w then return end
	state.wake = nil
	detach(w)
	local z, npc = w.z, w.z.actor
	scale(npc, 1)
	pose(npc, dazed and wall_wake.DAZED[1] or nil)
	z.dormant, z.ambient, z.senses = nil, nil, true
	npc.__dsDormant = false
	try(npc, 'setFOV', w.fov, w.poorFov) -- son champ de vision d'avant
	insert(owner, z)
	local x, y = try(npc, 'getCenter')
	z.hordeSeq = owner:registerHordeZombie(npc, z.category, x or w.x, y or w.y, true)
	owner:attendZombie(z)
	species.still(z, w.facing)
	state.stagger[#state.stagger + 1] = { z = z, left = cfg().stagger, dazed = dazed }
	sound('ds_creak_2')
	dlog('un mort se détache du mur (' .. tostring(z.category) .. ')')
end

--- Un coup sur lui avant qu'il soit debout le dresse avant d'être appliqué.
local function guard(owner, w)
	local npc = w.z.actor
	require('scripts/downed').guardDeath(npc)
	for _, name in ipairs({ 'takeDamage', 'die', 'knockUnconscious' }) do
		local original = npc[name]
		if type(original) == 'function' then
			npc[name] = function(self, ...)
				-- tué net alors qu'il gît sous le mur : il meurt étendu, sans se redresser ni pivoter
				local before, shown = self.__dsLaid, self.__dsWallPose
				if shown == wall_wake.FALLING or shown == wall_wake.RISING[1] then self.__dsLaid = shown end
				if state and state.wake == w then
					local ok, err = pcall(stand, owner, w)
					if not ok then unveil(self) dlog('sortie : ' .. tostring(err)) end
				elseif self.__dsWallPose then
					pose(self, nil)
				end
				local a, b = original(self, ...)
				self.__dsLaid = before
				return a, b
			end
		end
	end
end

--- Ce qu'il porte tant qu'il sort du mur : son dessin à lui, et la garde contre les coups.
function wall_wake.dress(owner, w)
	veil(w.z.actor)
	guard(owner, w)
end

--- Où poser ses pieds : devant le pan de mur, sur une case praticable.
local function footing(item)
	local nx, ny = -sin(item.angle), cos(item.angle)
	for _, d in ipairs({ 14, 18, 24 }) do
		local x, y = item.x + nx * d, item.y + ny * d
		if global_mode.isWalkable(x, y) then return x, y end
	end
end

-- ---------------------------------------------------------------------------
-- La séquence
-- ---------------------------------------------------------------------------

--- Les temps, dans l'ordre, et la clé de config.wallWake qui donne la durée de chacun.
wall_wake.PHASES = { 'shiver', 'crack', 'detach', 'fall', 'prone', 'rise' }
local DURATION = { crack = 'cracks', detach = 'detach', fall = 'fall', prone = 'prone', rise = 'rise' }
-- Où les trois morceaux lâchent : { u, v } dans le repère du mort
local CHUNKS = { { 10, 30 }, { -15, 16 }, { 6, 4 } }

--- Jusqu'où il s'affale : devant le pan, sans sortir du sol praticable.
local function landing(w)
	local nx, ny = -sin(w.item.angle), cos(w.item.angle)
	for d = cfg().reach, 14, -4 do
		local x, y = w.item.x + nx * d, w.item.y + ny * d
		if global_mode.isWalkable(x, y) then return x, y end
	end
	return w.x, w.y
end

local ENTER = {
	crack = function() sound('ds_creak_2') end,
	fall = function(w)
		detach(w)
		w.tx, w.ty = landing(w)
		pose(w.z.actor, wall_wake.FALLING)
	end,
	prone = function(w)
		scale(w.z.actor, 1)
		-- le choc au sol : un peu de poussière sous lui
		burst(w, 0, cfg().reach, 0.5)
	end,
	rise = function(w) sound('ds_external_rattle_normal', w.z.actor) end,
}

--- Un temps de la séquence. @param p part écoulée du temps en cours, de 0 à 1
local function animate(w, p)
	local npc = w.z.actor
	if w.phase == 'shiver' then
		if w.creaks == 0 and p >= 0.6 then
			w.creaks = 1
			sound('ds_creak_2')
		end
	elseif w.phase == 'crack' then
		w.crack = min(3, floor(p * 3) + 1)
	elseif w.phase == 'detach' then
		local open = min(3, floor(p * 3) + 1)
		if open > w.open then
			w.open = open
			burst(w, CHUNKS[open][1], CHUNKS[open][2], 0.45)
			sound(open == 2 and 'ds_creak_2' or 'ds_creak_1')
		end
	elseif w.phase == 'fall' then
		local eased = p * p
		try(npc, 'setPos', w.x + (w.tx - w.x) * eased, w.y + (w.ty - w.y) * eased)
		try(npc, 'setVelocity', 0, 0)
		scale(npc, 1.2 - 0.2 * eased)
		try(npc, 'setUpdated', true)
	elseif w.phase == 'prone' then
		-- face contre terre, puis deux sursauts avant de pousser sur ses bras
		pose(npc, p > 0.55 and floor(p * 12) % 3 == 0 and 'pose_dive_3' or wall_wake.FALLING)
	else
		pose(npc, wall_wake.RISING[min(#wall_wake.RISING, floor(p * #wall_wake.RISING) + 1)])
	end
end

--- Le joueur est-il sur lui ?
local function crowded(owner, w)
	local px, py = owner:getPlayerPos()
	if not px then return false end
	local x, y = try(w.z.actor, 'getCenter')
	x, y = x or w.x, y or w.y
	return (x - px) ^ 2 + (y - py) ^ 2 < cfg().snap ^ 2
end

local function advance(owner, w, dt)
	local npc = w.z.actor
	w.t, w.pt = w.t + dt, w.pt + dt
	try(npc, 'setPathUseDelay', 0.3)
	try(npc, 'setTargetViewAngleOverride', math.deg(w.facing) % 360)
	try(npc, 'forceViewAngle')
	if crowded(owner, w) then return stand(owner, w) end
	while true do
		local length = w.phase == 'shiver' and w.warning or max(0.05, cfg()[DURATION[w.phase]])
		if w.pt < length then return animate(w, w.pt / length) end
		animate(w, 1)
		local index = 1
		for i, name in ipairs(wall_wake.PHASES) do
			if name == w.phase then index = i end
		end
		local following = wall_wake.PHASES[index + 1]
		if not following then return stand(owner, w, true) end
		w.phase, w.pt = following, w.pt - length
		if ENTER[following] then ENTER[following](w) end
	end
end

--- Le frémissement commence. @return true si le zombie est en place sous l'image
function wall_wake.begin(owner, spot)
	local item = spot.item
	local class = art.BODIES[item.design][1]
	local category = class == 'soldier' and 'normal' or class
	if category == 'screamer' and owner.screamersFull and owner:screamersFull() then return false end
	local x, y = footing(item)
	if not x then return false end
	local facing = item.angle + pi / 2
	local painted = spot.image or images(item.design, item.tint)
	local z = owner:spawnZombieAt(category, x, y, { dormant = true, angle = math.deg(facing) % 360 })
	if not z then return false end
	local npc = z.actor
	if class == 'soldier' then
		npc.__dsSoldier = true
		zombie_types.applyVisual(npc, 'normal')
	end
	-- hors du contrôleur jusqu'à sa sortie : ni vue, ni mini-carte, ni mêlée
	for i = #owner.zombies, 1, -1 do
		if owner.zombies[i] == z then table.remove(owner.zombies, i) end
	end
	if owner.horde then owner.horde:forget(npc) end
	global_mode.markConverted(npc, z.category)
	z.converted = true
	local fov, poorFov = tonumber(npc.fovAngle) or 160, tonumber(npc.poorFOV) or 160
	try(npc, 'setFOV', 1, 1) -- aveugle ; endormi, le jeu lui refuse l'alerte (horde_ai.glueSimplify)
	local w = { id = spot.id, item = item, z = z, x = x, y = y, facing = facing, t = 0,
		warning = max(1.2, cfg().warning), image = painted, creaks = 0, fov = fov, poorFov = poorFov,
		phase = 'shiver', pt = 0, crack = 0, open = 0 }
	if try(npc, 'getCanCastShadow') then
		w.shadow = true
		try(npc, 'setCanCastShadow', false)
	end
	wall_wake.dress(owner, w)
	state.wake = w
	state.used[spotKey(item)] = true
	sound('ds_creak_1')
	sound('ds_external_rattle_normal', npc)
	return true
end

-- ---------------------------------------------------------------------------
-- Sauvegarde
-- ---------------------------------------------------------------------------

local function mapName()
	return state and state.map or nil
end

--- Une seule fois par lancement : hook.add empile sans remplacer.
function wall_wake.install()
	if hooked or not (hook and hook.add) then return false end
	hook.add('saveGame', wall_wake.KEY, function(saveTable)
		local ok, err = pcall(function()
			local list = {}
			for key in pairs(state and state.used or {}) do list[#list + 1] = key end
			table.sort(list)
			saveTable[wall_wake.KEY] = #list > 0 and { map = mapName(), spots = list } or nil
		end)
		if not ok then saveTable[wall_wake.KEY] = nil dlog('sauvegarde : ' .. tostring(err)) end
	end)
	hooked = true
	return true
end

function wall_wake.stash(saveData)
	local data = saveData and saveData[wall_wake.KEY]
	pending = type(data) == 'table' and data or nil
end

function wall_wake.forget() pending = nil end

--- Carte prête : les morts choisis, et les empreintes de ceux déjà partis.
local function open(owner, items)
	local map = tostring(owner.currentMapID)
	state = { world = owner.currentWorldObj, map = map, imprints = {}, bursts = {}, stagger = {},
		used = {}, wait = 0, spots = {} }
	local data = pending
	pending = nil
	if data and data.map == map then
		for _, key in ipairs(data.spots or {}) do state.used[key] = true end
	end
	for id, item in ipairs(items) do
		if item.family == 'body' and state.used[spotKey(item)] and not item.removed then
			field.remove(id)
			state.imprints[#state.imprints + 1] = { item = item, image = images(item.design, item.tint) }
		end
	end
	for _, spot in ipairs(wall_wake.choose(map, items, cfg().chance, cfg().max)) do
		if not state.used[spotKey(spot.item)] then
			spot.image = images(spot.item.design, spot.item.tint) -- peinte au chargement, pas à l'approche
			state.spots[#state.spots + 1] = spot
		end
	end
	dlog(#state.spots .. ' morts au mur encore vivants sur cette carte')
end

-- ---------------------------------------------------------------------------
-- Chaque image
-- ---------------------------------------------------------------------------

local function campaignMap(owner)
	local sourdine = package.loaded['scripts/sourdine_campaign']
	return sourdine and sourdine.isMap and sourdine.isMap(owner.currentMapID)
end

local function quiet(owner)
	if owner.sheltered or owner.playerDead then return true end
	if owner.sewerHorde and owner.sewerHorde.phase == 'pause' then return true end
	local darkness = package.loaded['scripts/darkness']
	return darkness and darkness.inCutscene and darkness.inCutscene() or false
end

--- Le joueur approche-t-il, à découvert, d'un des morts choisis ?
local function watch(owner)
	local c = cfg()
	local px, py = owner:getPlayerPos()
	if not px then return end
	local player = getPlayerActor and getPlayerActor() or nil
	for i = #state.spots, 1, -1 do
		local spot = state.spots[i]
		local item = spot.item
		if item.removed or item.burning then
			table.remove(state.spots, i) -- brûlé avant de s'être réveillé
		else
			local x, y = item.x - sin(item.angle) * 14, item.y + cos(item.angle) * 14
			local d2 = (x - px) ^ 2 + (y - py) ^ 2
			if d2 <= c.range * c.range and d2 >= c.closest * c.closest
				and not safe_zone.calm(owner, x, y) and owner:playerSeesPoint(player, px, py, { x = x, y = y }) then
				if wall_wake.begin(owner, spot) then
					table.remove(state.spots, i)
					state.wait = c.cooldown
				else
					state.wait = 2
				end
				return
			end
		end
	end
end

local function step(owner, dt)
	local w = state.wake
	if w then
		local npc = w.z.actor
		if npc._isValid == false then
			state.wake = nil
		elseif npc.dead or npc.IN_DEATH_QUEUE or (not w.detached and (w.item.removed or w.item.burning)) then
			stand(owner, w) -- mort ou colonie en feu sans passer par nos enveloppes
		else
			advance(owner, w, dt)
		end
	end
	for i = #state.stagger, 1, -1 do
		local s = state.stagger[i]
		s.left = s.left - dt
		if s.dazed and s.z.actor.__dsWallPose and s.left <= cfg().stagger * 0.5 then
			pose(s.z.actor, wall_wake.DAZED[2])
		end
		if s.left <= 0 then
			table.remove(state.stagger, i)
			local npc = s.z.actor
			pose(npc, nil)
			if not (npc.dead or npc.IN_DEATH_QUEUE or npc._isValid == false) then
				species.move(s.z)
				if owner:isDormantZombie(s.z) then
					owner:wakeZombie(s.z, getPlayerActor and getPlayerActor() or nil, 'mur')
				end
			end
		end
	end
	for i = #state.bursts, 1, -1 do
		local b = state.bursts[i]
		b.t = b.t + dt
		if b.t >= wall_wake.BURST then table.remove(state.bursts, i) end
	end
	state.wait = state.wait - dt
	if state.wait <= 0 and not state.wake and settings.get('reveils') ~= 'non' then watch(owner) end
end

function wall_wake.update(owner, dt)
	local c = cfg()
	if not (c and c.enabled) or not owner.mode or not (owner.features and owner.features.zombie)
		or (not c.campaign and campaignMap(owner)) then return end
	if state and state.failed then return end
	local ok, err = pcall(function()
		if not state or state.world ~= owner.currentWorldObj then
			local decor = owner.fungus and owner.fungus.getState and owner.fungus:getState()
			if not (decor and decor.colonies and field.ready()) then
				state = nil
				return
			end
			wall_wake.install()
			open(owner, decor.colonies)
		end
		if not dt or dt <= 0 or quiet(owner) then
			if state.wake or #state.imprints > 0 then addLayers() end
			return
		end
		step(owner, dt)
		if state.wake or #state.imprints > 0 or #state.bursts > 0 then addLayers() end
	end)
	if not ok then
		dlog('ERREUR, abandonné : ' .. tostring(err))
		if state and state.wake then unveil(state.wake.z.actor) scale(state.wake.z.actor, 1) end
		state = state or {}
		state.failed, state.wake = true, nil
		state.world, state.imprints, state.bursts = owner.currentWorldObj, state.imprints or {}, {}
	end
end

function wall_wake.reset()
	if state and state.wake then
		unveil(state.wake.z.actor)
		scale(state.wake.z.actor, 1)
	end
	for _, one in ipairs(state and state.stagger or {}) do one.z.actor.__dsWallPose = nil end
	if renderer and objects then
		for _, o in ipairs(objects) do pcall(renderer.remove, renderer, o[1]) end
	end
	state, objects, renderer = nil, nil, nil
end

function wall_wake.getState() return state end

return wall_wake
