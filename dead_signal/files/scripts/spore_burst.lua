-- DEAD SIGNAL — éclosion d'un zombie qui explose : chapeaux et polypores projetés qui
-- retombent et restent, filaments et tapis au sol, sang vert, grand nuage de spores pâle qui
-- se dissipe. Aucune flamme, aucune fumée. Image seule : dégâts, rayon et bruit restent ceux
-- de scripts/death_effects.lua, et le nuage n'a aucun effet de jeu.
--
-- Deux couches du priorityRenderer : le sol (sous les corps) et l'air (par-dessus les
-- personnages). Les restes ne sont pas sauvegardés. Matière : scripts/fungus_kit.lua.
local burst = {}

local kit = require('scripts/fungus_kit')
local blood = require('scripts/zombie_painter_data').BLOOD
local log = require('scripts/log')

burst.GROUND_PRIORITY = 2.62 -- sur les champignons du sol (2,52), sous les objets et les corps
burst.AIR_PRIORITY = 19.62   -- par-dessus les personnages
burst.MAX_SITES = 16         -- restes gardés au sol ; au-delà, les plus anciens s'effacent
burst.CLOUD_TIME = 3.2       -- s
burst.RADIUS = 130           -- px : portée du nuage, celle de l'explosion

local MAT, PUFF = 128, 32
local PI, floor, min, max = math.pi, math.floor, math.min, math.max
local cos, sin, sqrt, random = math.cos, math.sin, math.sqrt, math.random

local state = { sites = {}, clock = 0, images = nil, layers = nil, renderer = nil, failed = nil }
local deps = {}

local function engine() return deps.love or love end

--- Tirage reproductible : le même dessin à chaque lancement.
local function seeded(seed)
	local k = seed * 7919 + 101
	return function(a, b)
		k = (k * 16807) % 2147483647
		local r = k / 2147483647
		return a and a + (b - a) * r or r
	end
end

-- ---------------------------------------------------------------------------
-- Images peintes en mémoire
-- ---------------------------------------------------------------------------

local function newSheet(w, h, paint)
	local data = engine().image.newImageData(w, h)
	paint(function(x, y, c, alpha)
		x, y = floor(x + 0.5), floor(y + 0.5)
		if x >= 0 and y >= 0 and x < w and y < h then data:setPixel(x, y, c[1], c[2], c[3], alpha or 255) end
	end)
	local image = engine().graphics.newImage(data)
	image:setFilter('nearest', 'nearest')
	return image
end

local function mix(a, b, t)
	return { floor(a[1] + (b[1] - a[1]) * t), floor(a[2] + (b[2] - a[2]) * t), floor(a[3] + (b[3] - a[3]) * t) }
end

--- Grand chapeau vu de dessus, un bord déchiré : la chair et les lamelles y paraissent.
local function paintCap(set, tint)
	local shadow, rim = kit.color('shadow', tint), kit.color('rim', tint)
	local cap, pale = kit.color('cap', tint), kit.color('pale', tint)
	for y = 0, 12 do
		for x = 0, 12 do
			local dx, dy = x - 6, y - 6
			local d = sqrt(dx * dx + dy * dy)
			local torn = dx > 1 and dy > -1 and dy < dx * 0.9 and d > 2.4
			if d <= 5.6 and not torn then
				local c = cap
				if d > 4.5 then c = rim
				elseif (dx + 2) ^ 2 + (dy + 2) ^ 2 < 6 then c = pale
				elseif dx + dy > 3 then c = mix(cap, rim, 0.6) end
				set(x, y, c)
			elseif d <= 5.2 and torn then
				set(x, y, (x + y) % 2 == 0 and pale or shadow)
			end
		end
	end
	set(5, 5, rim) set(6, 6, shadow)
end

--- Polypore : une console en demi-lune, bandes de croissance et marge claire.
local function paintShelf(set, tint)
	local shadow, rim = kit.color('shadow', tint), kit.color('rim', tint)
	local cap, pale = kit.color('cap', tint), kit.color('pale', tint)
	for y = 0, 9 do
		for x = 0, 14 do
			local dx, dy = (x - 7) / 7, y / 8.6
			local d = sqrt(dx * dx + dy * dy) + 0.05 * sin(x * 2.3)
			if d <= 1 then
				local c = d > 0.84 and pale or d > 0.66 and rim or d > 0.46 and cap
					or d > 0.28 and mix(cap, rim, 0.5) or rim
				set(x, y, c)
			elseif d <= 1.14 then
				set(x, y, shadow)
			end
		end
	end
	-- l'arrachement, encore mouillé de sang vert
	for x = 4, 10 do set(x, 0, x % 3 == 0 and blood.fresh or blood.dark) end
end

local function paintStamp(set, shape, size, tint)
	local mid = floor(size / 2)
	kit.stamp(shape, mid, mid, function(x, y, key) set(x, y, kit.color(key, tint)) end)
end

--- Lambeau de chair gorgé de sang vert.
local function paintShred(set)
	for _, p in ipairs({ { 1, 1 }, { 2, 1 }, { 2, 2 }, { 3, 2 }, { 1, 2 }, { 4, 3 } }) do
		set(p[1], p[2], (p[1] + p[2]) % 2 == 0 and blood.fresh or blood.dark)
	end
	set(2, 1, mix(kit.color('cap'), blood.fresh, 0.5))
end

--- Tapis résiduel : flaque verte, feutrage clairsemé, filaments ramifiés, petits boutons.
local function paintMat(set, seed)
	local rng = seeded(seed)
	local function blot(cx, cy, r, color, alpha, holes)
		for y = floor(cy - r), floor(cy + r) do
			for x = floor(cx - r), floor(cx + r) do
				local d = sqrt((x - cx) ^ 2 + (y - cy) ^ 2) / r
				if d <= 1 and (d < 0.6 or rng() > (holes or 0.45)) then set(x, y, color, alpha) end
			end
		end
	end
	local mid = MAT / 2
	for _ = 1, 26 do
		local a, d = rng(0, 2 * PI), rng() ^ 0.8 * 30
		blot(mid + cos(a) * d, mid + sin(a) * d, rng(3, 9), mix(kit.color('shadow'), blood.dark, rng()), 150, 0.55)
	end
	for _ = 1, 9 do
		local a, d = rng(0, 2 * PI), rng() * 24
		blot(mid + cos(a) * d, mid + sin(a) * d, rng(3, 8), blood.dark, 215)
		blot(mid + cos(a) * d * 1.1, mid + sin(a) * d * 1.1, rng(1.5, 3.5), blood.fresh, 215)
	end
	for _ = 1, 40 do -- gouttes au loin
		local a, d = rng(0, 2 * PI), rng(28, 56)
		blot(mid + cos(a) * d, mid + sin(a) * d, rng(0.6, 1.8), rng() < 0.5 and blood.fresh or blood.dark, 210, 0.2)
	end
	local thread, pale = kit.color('thread'), kit.color('pale')
	local function strand(x, y, a, length, alpha, depth)
		for i = 1, floor(length) do
			a = a + rng(-0.35, 0.35)
			x, y = x + cos(a), y + sin(a)
			set(x, y, i < length * 0.45 and pale or thread, floor(alpha * (1 - 0.5 * i / length)))
			if depth < 2 and i % 9 == 0 then
				strand(x, y, a + (rng() < 0.5 and -1 or 1) * rng(0.6, 1.2), length - i, alpha * 0.8, depth + 1)
			end
		end
		return x, y
	end
	for i = 1, 13 do
		local a = i / 13 * 2 * PI + rng(-0.2, 0.2)
		strand(mid + cos(a) * 5, mid + sin(a) * 5, a, rng(24, 52), 235, 0)
	end
	for _ = 1, 90 do -- feutrage
		local a, d = rng(0, 2 * PI), rng() ^ 1.4 * 36
		set(mid + cos(a) * d, mid + sin(a) * d, rng() < 0.3 and pale or thread, floor(rng(130, 220)))
	end
	for _ = 1, 14 do
		local a, d = rng(0, 2 * PI), rng(8, 34)
		local x, y = floor(mid + cos(a) * d), floor(mid + sin(a) * d)
		kit.stamp(rng() < 0.25 and 'mid' or 'bud', x, y, function(px, py, key) set(px, py, kit.color(key, 2)) end)
	end
end

--- Bouffée de spores : un grain serré au cœur, qui s'effiloche au bord. Trois paliers
-- d'opacité, sans dégradé lisse.
local function paintPuff(set, seed)
	local rng = seeded(seed)
	local lumps = { { PUFF / 2, PUFF / 2, 11 } }
	for i = 1, 11 do
		local a = i / 11 * 2 * PI + rng(-0.3, 0.3)
		local d = rng(6, 11)
		lumps[#lumps + 1] = { PUFF / 2 + cos(a) * d, PUFF / 2 + sin(a) * d, rng(2.5, 5.5) }
	end
	local white = { 255, 255, 255 }
	for y = 0, PUFF - 1 do
		for x = 0, PUFF - 1 do
			local best = 0
			for _, l in ipairs(lumps) do
				best = max(best, 1 - sqrt((x - l[1]) ^ 2 + (y - l[2]) ^ 2) / l[3])
			end
			local grain = rng()
			if best > 0.45 then set(x, y, white, grain < 0.12 and 250 or 185)
			elseif best > 0.22 then set(x, y, white, grain < 0.25 and 200 or 120)
			elseif best > 0 and grain < 0.3 + best * 1.8 then set(x, y, white, 75) end
		end
	end
end

local function buildImages()
	if state.images then return state.images end
	local images = { mats = {}, puffs = {}, pieces = {} }
	for i = 1, 4 do images.mats[i] = newSheet(MAT, MAT, function(set) paintMat(set, i) end) end
	for i = 1, 3 do images.puffs[i] = newSheet(PUFF, PUFF, function(set) paintPuff(set, 20 + i) end) end
	for tint = 1, 2 do
		local p = {
			giant = newSheet(13, 13, function(set) paintCap(set, tint) end),
			shelf = newSheet(15, 10, function(set) paintShelf(set, tint) end),
			big = newSheet(9, 9, function(set) paintStamp(set, 'big', 8, tint) end),
			mid = newSheet(7, 7, function(set) paintStamp(set, 'mid', 6, tint) end),
			bud = newSheet(5, 5, function(set) paintStamp(set, 'bud', 4, tint) end),
			shred = newSheet(6, 5, paintShred),
		}
		images.pieces[tint] = p
	end
	state.images = images
	return images
end

-- ---------------------------------------------------------------------------
-- Un éclatement
-- ---------------------------------------------------------------------------

-- forme, nombre, portée mini et maxi (px), hauteur du jet
local THROWN = {
	{ 'shred', 10, 14, 70, 22 }, { 'bud', 10, 22, 92, 30 }, { 'mid', 6, 18, 76, 34 },
	{ 'big', 4, 16, 58, 38 }, { 'shelf', 5, 14, 62, 30 }, { 'giant', 3, 10, 40, 44 },
}

local function walkable(x, y)
	if not deps.isWalkable then return true end
	local ok, free = pcall(deps.isWalkable, x, y)
	return not ok or free ~= false
end

--- Jusqu'où un morceau va depuis (x, y) sans entrer dans un mur.
local function reachable(x, y, a, reach)
	local free = 0
	for d = 8, floor(reach), 8 do
		if not walkable(x + cos(a) * d, y + sin(a) * d) then return free end
		free = d
	end
	return walkable(x + cos(a) * reach, y + sin(a) * reach) and reach or free
end

--- L'éclosion en (x, y). Appelé une fois par explosion fongique.
function burst.spawn(x, y)
	if type(x) ~= 'number' or type(y) ~= 'number' then return false end
	local site = { x = x, y = y, born = state.clock, pieces = {}, puffs = {}, motes = {},
		mat = random(1, 4), turn = random(0, 3) * PI / 2 }
	for _, kind in ipairs(THROWN) do
		for i = 1, kind[2] do
			local a = (i + random()) / kind[2] * 2 * PI
			local reach = reachable(x, y, a, kind[3] + (kind[4] - kind[3]) * random())
			site.pieces[#site.pieces + 1] = {
				shape = kind[1], tint = random() < 0.3 and 2 or 1,
				dx = cos(a) * reach, dy = sin(a) * reach,
				air = 0.3 + 0.4 * random() + reach / 400, height = kind[5] * (0.6 + 0.8 * random()),
				rot = random() * 2 * PI, spin = (random() - 0.5) * 12,
			}
		end
	end
	for i = 1, 68 do
		local a, far = random() * 2 * PI, sqrt((i - 0.5) / 68)
		site.puffs[i] = {
			dx = cos(a), dy = sin(a), reach = far * burst.RADIUS * (0.7 + 0.25 * random()),
			size = 0.6 + 0.75 * random() + (1 - far) * 0.5, img = random(1, 3), rot = random() * 2 * PI,
			swirl = (random() - 0.5) * 0.7, life = burst.CLOUD_TIME * (0.55 + 0.45 * random()),
			tone = random(),
		}
	end
	for i = 1, 120 do
		local a = random() * 2 * PI
		site.motes[i] = {
			dx = cos(a), dy = sin(a), reach = sqrt(random()) * burst.RADIUS,
			life = burst.CLOUD_TIME * (0.6 + 0.6 * random()), phase = random() * 2 * PI,
			lift = random() * 16, size = random() < 0.25 and 2 or 1,
		}
	end
	state.sites[#state.sites + 1] = site
	while #state.sites > burst.MAX_SITES do table.remove(state.sites, 1) end
	return true
end

local function easeOut(t) return 1 - (1 - t) ^ 3 end

--- Position d'un morceau à l'âge donné : au sol (x, y), hauteur, et s'il a fini de bouger.
local function place(site, p, age)
	local t = age / p.air
	if t < 1 then
		return site.x + p.dx * t, site.y + p.dy * t, p.height * 4 * t * (1 - t), p.rot + p.spin * age, false
	end
	-- un petit rebond, puis il reste
	local b = min(1, (t - 1) / 0.3)
	return site.x + p.dx * (1 + 0.07 * b), site.y + p.dy * (1 + 0.07 * b), p.height * 0.14 * 4 * b * (1 - b),
		p.rot + p.spin * p.air * (1 + 0.15 * b), b >= 1
end

local function drawPiece(g, images, p, x, y, lift, rot)
	local image = images.pieces[p.tint][p.shape]
	local w, h = image:getDimensions()
	local scale = 1 + lift / 55
	if lift > 0.5 then
		g.setColor(0, 0, 0, 80)
		g.draw(image, x + 2, y + 2, rot, 1, 1, w / 2, h / 2)
	end
	g.setColor(255, 255, 255, 255)
	g.draw(image, x, y - lift * 0.3, rot, scale, scale, w / 2, h / 2)
end

--- Sol : tapis qui s'étale, morceaux retombés.
function burst.drawGround(g)
	local images = buildImages()
	for _, site in ipairs(state.sites) do
		local age = state.clock - site.born
		local spread = 0.3 + 0.7 * easeOut(min(1, age / 0.35))
		g.setColor(255, 255, 255, 255)
		g.draw(images.mats[site.mat], site.x, site.y, site.turn, spread, spread, MAT / 2, MAT / 2)
		for _, p in ipairs(site.pieces) do
			local x, y, lift, rot = place(site, p, age)
			if age >= p.air then drawPiece(g, images, p, x, y, lift, rot) end
		end
	end
end

--- Air : morceaux en vol, onde pâle, nuage et spores qui retombent.
function burst.drawAir(g)
	local images = buildImages()
	local pale, cap = kit.color('pale'), kit.color('cap')
	local light, deep = mix(pale, { 255, 250, 225 }, 0.4), mix(cap, pale, 0.35)
	for _, site in ipairs(state.sites) do
		local age = state.clock - site.born
		if age < burst.CLOUD_TIME * 1.2 then
			if age < 0.25 then
				local t = age / 0.25
				g.setColor(light[1], light[2], light[3], 170 * (1 - t))
				g.setLineWidth(6 * (1 - t) + 1)
				g.circle('line', site.x, site.y, 10 + burst.RADIUS * 0.8 * easeOut(t), 40)
			end
			for _, puff in ipairs(site.puffs) do
				local t = age / puff.life
				if t < 1 then
					local d = puff.reach * easeOut(min(1, age / 0.7)) + 10 * t
					local angle = puff.swirl * age * 0.4
					local dx = puff.dx * cos(angle) - puff.dy * sin(angle)
					local dy = puff.dx * sin(angle) + puff.dy * cos(angle)
					local alpha = 98 * min(1, age / 0.06) * (1 - t) ^ 1.3
					local c = mix(deep, light, puff.tone)
					g.setColor(c[1], c[2], c[3], alpha)
					local scale = puff.size * (0.45 + 0.75 * easeOut(t))
					g.draw(images.puffs[puff.img], site.x + dx * d, site.y + dy * d - 5 * t,
						puff.rot + puff.swirl * age, scale, scale, PUFF / 2, PUFF / 2)
				end
			end
			for _, m in ipairs(site.motes) do
				local t = age / m.life
				if t < 1 then
					local d = m.reach * easeOut(min(1, age / 0.9))
					local fall = m.lift * sin(PI * min(1, t * 1.1))
					g.setColor(light[1], light[2], light[3], 235 * (1 - t * t))
					g.rectangle('fill', site.x + m.dx * d + 3 * sin(m.phase + age * 2),
						site.y + m.dy * d - fall + 2 * cos(m.phase + age * 1.6), m.size, m.size)
				end
			end
		end
		for _, p in ipairs(site.pieces) do
			if age < p.air then drawPiece(g, images, p, place(site, p, age)) end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Cycle de vie
-- ---------------------------------------------------------------------------

local function layer(draw)
	return { draw = function()
		if state.failed then return end
		local g = engine().graphics
		local shader = g.getShader and g.getShader()
		if shader then g.setShader() end
		local width = g.getLineWidth and g.getLineWidth()
		local ok, err = pcall(draw, g)
		g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
		if width then g.setLineWidth(width) end
		if shader then g.setShader(shader) end
		if not ok then
			state.failed = tostring(err)
			log.write('[spores] dessin impossible : ' .. state.failed)
		end
	end }
end

--- Avance le temps (dt = 0 en pause) et garde les deux couches posées.
function burst.update(dt)
	state.clock = state.clock + (tonumber(dt) or 0)
	if #state.sites == 0 or state.failed then return end
	local target = deps.priorityRenderer or priorityRenderer
	if not (target and target.add and target.remove) then return end
	if not state.layers then
		state.layers = {
			{ priority = burst.GROUND_PRIORITY, object = layer(burst.drawGround) },
			{ priority = burst.AIR_PRIORITY, object = layer(burst.drawAir) },
		}
	end
	if not deps.isWalkable then
		local ok, mode = pcall(require, 'scripts/global_mode')
		if ok then deps.isWalkable = mode.isWalkable end
	end
	for _, l in ipairs(state.layers) do
		if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[l.object] == nil then
			local ok, err = pcall(target.add, target, l.object, l.priority)
			if not ok then
				state.failed = tostring(err)
				log.write('[spores] couche refusée : ' .. state.failed)
				return
			end
		end
	end
	state.renderer = target
end

--- Efface tous les restes et retire les couches. Idempotent.
function burst.reset()
	for _, l in ipairs(state.layers or {}) do
		if state.renderer then pcall(state.renderer.remove, state.renderer, l.object) end
	end
	state.sites, state.clock, state.layers, state.renderer, state.failed = {}, 0, nil, nil, nil
end

--- Pour les tests et le rendu hors jeu.
function burst.configure(injected) deps = injected or {} end
function burst.getState() return state end

return burst
