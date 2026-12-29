-- DEAD SIGNAL — nids fongiques (mode zombie seulement) : des amas de corps colonisés contre les
-- murs, qui lâchent des spores et encrassent le filtre du masque. On les détruit (balles, feu,
-- mêlée, explosion) ou on les contourne. Ni jauge ni compteur : les spores, la respiration
-- (scripts/gasmask.lua, gasmask.spores) et un seul message.
--
-- PLACEMENT, à l'exécution (les cartes ne sont pas touchées), sans tirage au sort : contre un
-- mur long, dans un espace assez profond pour faire le tour du nuage, loin du départ, des
-- portes, des objets et des routes qui mènent du départ à tout ce qui se prend ou se franchit.
-- Seuls les nids détruits sont retenus (fait du joueur 'ds_nests', gardé par la sauvegarde).
--
-- TOUCHER UN NID sans corps physique ajouté au monde :
--   balles   : objects/bullet.lua update — le trajet parcouru à l'image est comparé au nid
--              (le jeu a déjà arrêté la balle au mur) ; elle s'y arrête (makeInactive) ;
--   mêlée    : actor:_performMelee du joueur, à portée et devant lui ;
--   feu      : les fire_spreading de la carte qui l'atteignent ;
--   explosion: game.dealExplosionDamage(rayon, explosif, cibles).
-- La zone de tir est l'ellipse du dessin (fungal_nest_art.HIT), tournée avec lui.
local config = require('scripts/config')
local view_cull = require('scripts/view_cull')
local log = require('scripts/log')
local decay = require('scripts/decay')
local art = require('scripts/fungal_nest_art')
local kit = require('scripts/fungus_kit')
local safe_zone = require('scripts/safe_zone')
local spread = require('scripts/spread')

local nests = {}

nests.FACT = 'ds_nests'
nests.GROUND_PRIORITY = 2.6  -- sur les champignons du sol (2,52), sous les objets et les corps
nests.SPORE_PRIORITY = 19.6  -- par-dessus les personnages : on est dedans

local DEFAULTS = {
	enabled = true,
	max = 5,               -- nids par carte, au plus
	cellsPer = 1400,       -- un nid pour ce nombre de tuiles accessibles
	radius = 48,           -- px : portée des spores depuis le centre du nid
	passage = 3,           -- tuiles libres au-delà du nuage, pour le contourner
	clearance = 16,        -- px entre le nuage et la route principale
	startGap = 320,        -- px : aucun près du départ
	spacing = 420,         -- px entre deux nids
	hp = 6,                -- une balle 1, un carreau ou un coup au corps à corps 2
	meleeDamage = 2,
	fireDamage = 4,        -- par seconde dans les flammes
	foulPerSecond = 0.035, -- part du filtre encrassée par seconde dans le nuage
	healthPerSecond = 0.01, -- sans masque à gaz actif : part de santé perdue par seconde
	message = true,
}

local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min
local cos, sin, pi = math.cos, math.sin, math.pi

local function cfg()
	local c = {}
	for k, v in pairs(DEFAULTS) do c[k] = v end
	for k, v in pairs(config.nests or {}) do c[k] = v end
	return c
end

local function dlog(msg) log.write('[nids] ' .. tostring(msg)) end

local function try(object, name, ...)
	local method = object and object[name]
	if not method then return nil end
	local ok, a, b = pcall(method, object, ...)
	if ok then return a, b end
end

local function tr(key, default)
	if _T then
		local ok, v = pcall(_T, key, default)
		if ok and type(v) == 'string' then return v end
	end
	return default
end

-- --- Géométrie (sans jeu ni écran) ------------------------------------------------------

-- Le mur d'un nid : décalage en tuiles, et angle qui met le haut du dessin contre lui.
local SIDES = { { 0, -1, 0 }, { 1, 0, pi / 2 }, { 0, 1, pi }, { -1, 0, -pi / 2 } }

--- Coordonnées dans le repère du nid : u le long du mur, v en s'en éloignant.
function nests.toLocal(nest, x, y)
	local dx, dy = x - nest.x, y - nest.y
	local c, s = cos(nest.angle), sin(nest.angle)
	return dx * c + dy * s, -dx * s + dy * c
end

function nests.toWorld(nest, u, v)
	local c, s = cos(nest.angle), sin(nest.angle)
	return nest.x + u * c - v * s, nest.y + u * s + v * c
end

--- Le segment (x0, y0)-(x1, y1) touche-t-il la zone de tir ? @return fraction du trajet, ou nil
function nests.segmentHit(nest, x0, y0, x1, y1)
	local hit = art.HIT
	local u0, v0 = nests.toLocal(nest, x0, y0)
	local u1, v1 = nests.toLocal(nest, x1, y1)
	local ax, ay = (u0 - hit.u) / hit.ru, (v0 - hit.v) / hit.rv
	local dx, dy = (u1 - hit.u) / hit.ru - ax, (v1 - hit.v) / hit.rv - ay
	local a = dx * dx + dy * dy
	local t = a > 0 and max(0, min(1, -(ax * dx + ay * dy) / a)) or 0
	if (ax + dx * t) ^ 2 + (ay + dy * t) ^ 2 > 1 then return nil end
	return t
end

--- Voie libre de mur entre deux points (pas de 8 px).
function nests.clearLine(map, x0, y0, x1, y1)
	local d = sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
	for i = 0, floor(d / 8) do
		local t = d > 0 and i * 8 / d or 0
		local x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
		if map.wall(floor(x / map.tile) + 1, floor(y / map.tile) + 1) then return false end
	end
	return true
end

--- Le point est-il dans les spores de ce nid ?
function nests.exposed(map, nest, x, y, radius)
	local u, v = nests.toLocal(nest, x, y)
	if v < -16 or u * u + v * v > radius * radius then return false end
	local fx, fy = nests.toWorld(nest, 0, 6)
	return nests.clearLine(map, fx, fy, x, y)
end

-- --- Placement --------------------------------------------------------------------------

--- Parcours depuis le départ. @return ordre des cases, parent de chaque case
local function walk(map, sx, sy)
	local stride = map.width + 2
	local parent, queue = {}, {}
	local function visit(x, y, from)
		if x < 1 or y < 1 or x > map.width or y > map.height then return end
		local i = y * stride + x
		if parent[i] or not map.pass(x, y) then return end
		parent[i] = from or i
		queue[#queue + 1] = i
	end
	for dx = -1, 1 do
		for dy = -1, 1 do visit(sx + dx, sy + dy) end
	end
	local head = 1
	while head <= #queue do
		local i = queue[head]
		head = head + 1
		local x = i % stride
		local y = (i - x) / stride
		visit(x + 1, y, i) visit(x - 1, y, i) visit(x, y + 1, i) visit(x, y - 1, i)
		if head % 500 == 0 then spread.pause() end
	end
	return queue, parent, stride
end

--- Les cases des routes qui mènent du départ aux buts, et aux bouts de la carte.
-- @return liste de { x, y } en pixels, nombre de cases accessibles
function nests.routes(map, start, targets)
	local t = map.tile
	local queue, parent, stride = walk(map, floor(start.x / t) + 1, floor(start.y / t) + 1)
	local function cellOf(i) local x = i % stride return x, (i - x) / stride end
	local ends = {}
	for _, goal in ipairs(targets or {}) do
		local gx, gy = floor(goal.x / t) + 1, floor(goal.y / t) + 1
		-- le but est souvent contre un mur : la case accessible la plus proche
		local best, bestD = nil, 17
		for dx = -3, 3 do
			for dy = -3, 3 do
				local i = (gy + dy) * stride + gx + dx
				local d = dx * dx + dy * dy
				if parent[i] and d < bestD then best, bestD = i, d end
			end
		end
		if best then ends[#ends + 1] = best end
	end
	-- le bout du monde, et le plus loin vers chacun des quatre coins
	ends[#ends + 1] = queue[#queue]
	local corners = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
	for _, k in ipairs(corners) do
		local best, score = nil, nil
		for n, i in ipairs(queue) do
			if n % 5000 == 0 then spread.pause() end
			local x, y = cellOf(i)
			local s = x * k[1] + y * k[2]
			if not score or s > score then best, score = i, s end
		end
		ends[#ends + 1] = best
	end
	local marked, out = {}, {}
	for _, i in ipairs(ends) do
		while i and not marked[i] do
			marked[i] = true
			local x, y = cellOf(i)
			out[#out + 1] = { x = (x - 0.5) * t, y = (y - 0.5) * t }
			i = parent[i] ~= i and parent[i] or nil
		end
	end
	return out, #queue, parent, stride
end

--- Où poser les nids. Fonction pure, stable pour une même carte et un même départ.
-- @param map { width, height, tile, seed, wall(x, y), free(x, y) : sol dégagé,
--   pass(x, y) : franchissable, portes comprises }
-- @param info { start = {x, y}, targets = {{x, y}}, doors = {{x, y}}, things = {{x, y}},
--   dead = {{x, y}} : nids déjà détruits }
function nests.plan(c, map, info)
	local t = map.tile
	local route, reachable, parent, stride = nests.routes(map, info.start, info.targets)
	local need = math.ceil((16 + c.radius) / t) + c.passage

	-- la route principale, rangée par cases pour la recherche de proximité
	local keep = c.radius + c.clearance
	local buckets = {}
	for _, p in ipairs(route) do
		local k = floor(p.x / keep) + floor(p.y / keep) * 4096
		buckets[k] = buckets[k] or {}
		table.insert(buckets[k], p)
	end
	local function onRoute(x, y)
		local bx, by = floor(x / keep), floor(y / keep)
		for dx = -1, 1 do
			for dy = -1, 1 do
				for _, p in ipairs(buckets[bx + dx + (by + dy) * 4096] or {}) do
					if (p.x - x) ^ 2 + (p.y - y) ^ 2 < keep * keep then return true end
				end
			end
		end
		return false
	end
	local function near(list, x, y, gap)
		for _, p in ipairs(list or {}) do
			if (p.x - x) ^ 2 + (p.y - y) ^ 2 < gap * gap then return true end
		end
		return false
	end

	local candidates = {}
	for y = 2, map.height - 1 do
		spread.pause()
		for x = 2, map.width - 1 do
			if parent[y * stride + x] and map.free(x, y) then
				for s, side in ipairs(SIDES) do
					local wx, wy = side[1], side[2]
					if map.wall(x + wx, y + wy) then
						local ax, ay = -wy, wx -- le long du mur
						local ok = true
						for a = -1, 1 do
							ok = ok and map.wall(x + wx + ax * a, y + wy + ay * a)
						end
						for a = -2, 2 do
							if not ok then break end
							for k = 0, need - 1 do
								if not map.free(x + ax * a - wx * k, y + ay * a - wy * k) then ok = false break end
							end
						end
						if ok then
							-- le dessin (32 px de profondeur) s'appuie sur la face du mur
							local cx = (x - 0.5) * t + wx * (t / 2 - art.HEIGHT / 2)
							local cy = (y - 0.5) * t + wy * (t / 2 - art.HEIGHT / 2)
							candidates[#candidates + 1] = { x = cx, y = cy, angle = side[3],
								order = decay.hash(x, y, 90 + s, map.seed or 0),
								variant = 1 + floor(decay.hash(x, y, 95, map.seed or 0) * art.VARIANTS) % art.VARIANTS }
						end
					end
				end
			end
		end
	end
	table.sort(candidates, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		if a.x ~= b.x then return a.x < b.x end
		return a.y < b.y
	end)

	local count = max(1, min(c.max, floor(reachable / c.cellsPer)))
	local spots, taken = {}, {}
	for _, p in ipairs(candidates) do
		if #taken >= count then break end
		if not near({ info.start }, p.x, p.y, c.startGap) and not near(taken, p.x, p.y, c.spacing)
			and not near(info.doors, p.x, p.y, c.radius + 32) and not near(info.things, p.x, p.y, 40)
			and not onRoute(p.x, p.y)
			and not safe_zone.contains(info.safe, p.x, p.y, c.radius + safe_zone.MARGIN) then
			taken[#taken + 1] = p
			-- un nid détruit garde sa place : il n'en repousse pas un ailleurs
			if not near(info.dead, p.x, p.y, 32) then spots[#spots + 1] = p end
		end
	end
	return spots
end

-- --- La partie en cours -----------------------------------------------------------------

local run = nil
local hooked = {}

function nests.newNest(c, spot)
	return { x = spot.x, y = spot.y, angle = spot.angle, variant = spot.variant or 1,
		hp = c.hp, state = 'alive', t = (spot.order or 0) * 7, flash = 0, puffs = {} }
end

local function burstSound(nest, volume)
	pcall(function()
		require('scripts/audio_director').play('ds_exploder_burst', nest.x, nest.y, nil, volume)
	end)
end

local function remember(nest)
	run.dead[#run.dead + 1] = { x = floor(nest.x), y = floor(nest.y) }
	local parts = {}
	for _, p in ipairs(run.dead) do parts[#parts + 1] = p.x .. ',' .. p.y end
	try(getPlayerActor and getPlayerActor() or nil, 'setFact', nests.FACT, table.concat(parts, ';'))
end

--- Blesse un nid. @return vrai s'il a encaissé
function nests.damage(nest, amount, x, y)
	if nest.state ~= 'alive' or not amount or amount <= 0 then return false end
	nest.hp = nest.hp - amount
	nest.flash = 0.12
	if amount >= 0.5 then
		if #nest.puffs > 7 then table.remove(nest.puffs, 1) end
		nest.puffs[#nest.puffs + 1] = { x = x or nest.x, y = y or nest.y, age = 0, life = 0.5, size = 14 }
	end
	if nest.hp <= 0 then
		nest.state, nest.dying = 'burst', 0
		nest.puffs[#nest.puffs + 1] = { x = nest.x, y = nest.y, age = 0, life = 1.6, size = 44 }
		if run then
			remember(nest)
			burstSound(nest, 0.55)
		end
	end
	return true
end

local BURST_TIME = 0.9

--- Fait vivre un nid : respiration, secousse, éclatement, nuages.
function nests.animate(nest, dt)
	nest.t = nest.t + dt
	nest.flash = max(0, nest.flash - dt)
	if nest.state == 'burst' then
		nest.dying = nest.dying + dt
		if nest.dying >= BURST_TIME then nest.state = 'husk' end
	end
	for i = #nest.puffs, 1, -1 do
		local p = nest.puffs[i]
		p.age = p.age + dt
		if p.age >= p.life then table.remove(nest.puffs, i) end
	end
end

local BREATH = 2.6 -- s par respiration

--- Image à montrer : genre et rang.
function nests.frame(nest)
	if nest.state == 'husk' then return 'husk', 1 end
	if nest.state == 'burst' then
		return 'burst', min(art.FRAMES.burst, 1 + floor(nest.dying / BURST_TIME * art.FRAMES.burst))
	end
	return 'idle', 1 + floor(nest.t % BREATH / BREATH * art.FRAMES.idle) % art.FRAMES.idle
end

-- --- Le dessin ---------------------------------------------------------------------------

local sheet, haze
local HAZE = 96

local function images()
	if sheet then return end
	local data = love.image.newImageData(art.sheetSize())
	for variant = 1, art.VARIANTS do
		for _, kind in ipairs(art.ORDER) do
			for frame = 1, art.FRAMES[kind] do
				local ox, oy = art.rect(variant, kind, frame)
				art.paint(variant, kind, frame, function(x, y, c, alpha)
					kit.put(data, ox + x, oy + y, c[1], c[2], c[3], alpha)
				end)
			end
		end
	end
	sheet = love.graphics.newImage(data)
	sheet:setFilter('nearest', 'nearest')
	-- voile de spores : des grains seulement, plus serrés au cœur
	haze = kit.cloud(love, HAZE, 7, 0.16)
end

local quads = {}

local function quad(variant, kind, frame)
	local i = art.index(variant, kind, frame)
	if not quads[i] then
		local x, y, w, h = art.rect(variant, kind, frame)
		local tw, th = art.sheetSize()
		quads[i] = love.graphics.newQuad(x, y, w, h, tw, th)
	end
	return quads[i]
end

function nests.drawGround(list)
	images()
	local g = love.graphics
	local x0, y0, x1, y1 = view_cull.rect(96) -- le dessin fait moins de 96 px autour du nid
	for _, nest in ipairs(list) do
		if nest.x > x0 and nest.x < x1 and nest.y > y0 and nest.y < y1 then
		local kind, frame = nests.frame(nest)
		local q = quad(nest.variant, kind, frame)
		-- secousse à l'impact : le dessin recule de deux pixels vers le mur
		local shake = nest.flash > 0 and 2 or 0
		local x, y = nests.toWorld(nest, shake > 0 and (floor(nest.t * 40) % 2 * 2 - 1) or 0, -shake)
		g.setColor(255, 255, 255, 255)
		g.draw(sheet, q, x, y, nest.angle, 1, 1, art.WIDTH / 2, art.HEIGHT / 2)
		if nest.flash > 0 then
			g.setBlendMode('add')
			g.setColor(150, 160, 120, floor(255 * min(1, nest.flash / 0.12)))
			g.draw(sheet, q, x, y, nest.angle, 1, 1, art.WIDTH / 2, art.HEIGHT / 2)
			g.setBlendMode('alpha')
		end
		end
	end
	g.setColor(255, 255, 255, 255)
end

local MOTES, PUFFS = 70, 11

--- Les spores : un voile au sol, des grains qui dérivent jusqu'au bord de la zone, une bouffée
-- à chaque expiration. Elles ne passent pas derrière le mur (v >= -4).
function nests.drawSpores(map, list, radius)
	images()
	local g = love.graphics
	local palette = art.colors(1)
	local pale, cap, thread = palette.pale, palette.cap, palette.thread
	local function mote(x, y, color, alpha, size)
		if alpha < 8 then return end
		g.setColor(color[1], color[2], color[3], min(255, floor(alpha)))
		g.rectangle('fill', floor(x), floor(y), size, size)
	end
	local function open(nest, x, y)
		if not map then return true end
		local fx, fy = nests.toWorld(nest, 0, 6)
		return nests.clearLine(map, fx, fy, x, y)
	end
	-- voile, volutes et grains restent à moins de 1,6 rayon du nid : hors de l'écran, ni
	-- tracé ni ligne de vue (une centaine par nid et par image)
	local x0, y0, x1, y1 = view_cull.rect(radius * 1.6 + 32)
	for _, nest in ipairs(list) do
		local alive = nest.state == 'alive' and nest.x > x0 and nest.x < x1 and nest.y > y0 and nest.y < y1
		if alive then
			local breath = (nest.t % BREATH) / BREATH
			-- voile
			local swell = 0.9 + 0.1 * sin(breath * 2 * pi)
			local hx, hy = nests.toWorld(nest, 0, radius * 0.22)
			g.setColor(thread[1], thread[2], thread[3], 190)
			g.draw(haze, hx, hy, nest.angle, radius * 2 * swell / HAZE, radius * 1.55 * swell / HAZE, HAZE / 2, HAZE / 2)
			-- le nuage : des volutes qui roulent sur toute la zone dangereuse — on voit où elle finit
			for i = 1, PUFFS do
				local a = pi * (i - 0.5) / PUFFS
				local reach = radius * (i % 2 == 0 and 0.72 or 0.42) * swell
				local u = cos(a) * reach + sin(nest.t * 0.8 + i * 1.9) * 4
				local v = sin(a) * reach + cos(nest.t * 0.6 + i * 2.7) * 4
				local x, y = nests.toWorld(nest, u, max(4, v))
				if open(nest, x, y) then
					local r = radius * (0.3 + 0.05 * sin(nest.t * 1.4 + i))
					g.setColor(pale[1], pale[2], pale[3], 170)
					g.draw(haze, x, y, i, r * 2 / HAZE, r * 2 / HAZE, HAZE / 2, HAZE / 2)
				end
			end
			-- grains en suspension
			for i = 1, MOTES do
				local seed = decay.hash(i, nest.variant, 11, 5)
				local life = 2.4 + 2 * decay.hash(i, nest.variant, 12, 5)
				local age = (nest.t / life + seed) % 1
				local a = pi * (-0.08 + 1.16 * decay.hash(i, nest.variant, 13, 5))
				local reach = 8 + (radius - 8) * age
				local u = cos(a) * reach + sin(nest.t * 1.7 + i) * 3
				local v = max(-4, sin(a) * reach + cos(nest.t * 1.3 + i * 2) * 3)
				local x, y = nests.toWorld(nest, u, v)
				if open(nest, x, y) then
					mote(x, y, i % 3 == 0 and cap or pale, 215 * sin(age * pi) ^ 0.6, i % 4 == 0 and 3 or 2)
				end
			end
			-- bouffée : un arc de grains qui part des sacs à chaque respiration
			if breath > 0.5 then
				local p = (breath - 0.5) * 2
				for i = 1, 22 do
					local a = pi * (i - 0.5) / 22
					local r = 10 + (radius - 10) * sqrt(p) * (0.85 + 0.15 * decay.hash(i, 3, 14, 5))
					local x, y = nests.toWorld(nest, cos(a) * r, sin(a) * r)
					if open(nest, x, y) then mote(x, y, pale, 190 * (1 - p), i % 2 + 1) end
				end
			end
		end
		local px0, py0, px1, py1 = view_cull.rect(64)
		for _, puff in ipairs(nest.puffs) do
			if puff.x > px0 and puff.x < px1 and puff.y > py0 and puff.y < py1 then
			local p = puff.age / puff.life
			local r = puff.size * sqrt(p)
			g.setColor(cap[1], cap[2], cap[3], floor(130 * (1 - p)))
			g.draw(haze, puff.x, puff.y, 0, (r + 6) * 2 / 32, (r + 6) * 2 / 32, 16, 16)
			local n = puff.size > 20 and 40 or 10
			for i = 1, n do
				local a = i * 2.39996
				local d = r * (0.35 + 0.65 * decay.hash(i, 5, 15, 5))
				mote(puff.x + cos(a) * d, puff.y + sin(a) * d, i % 2 == 0 and pale or cap,
					255 * (1 - p), i % 4 == 0 and 2 or 1)
			end
			end
		end
	end
	g.setColor(255, 255, 255, 255)
end

local function unshaded(draw)
	return { draw = function()
		local g = love.graphics
		local shader = g.getShader()
		if shader then g.setShader() end
		local ok, err = pcall(draw)
		if shader then g.setShader(shader) end
		if not ok and run and not run.drawFailed then
			run.drawFailed = true
			dlog('dessin : ' .. tostring(err))
		end
	end }
end

local layers = {
	{ priority = nests.GROUND_PRIORITY, object = unshaded(function()
		if run and run.list then nests.drawGround(run.list) end
	end) },
	{ priority = nests.SPORE_PRIORITY, object = unshaded(function()
		if run and run.list then nests.drawSpores(run.map, run.list, run.cfg.radius) end
	end) },
}

local function attach()
	local target = priorityRenderer
	if not (target and target.add) then return end
	for _, layer in ipairs(layers) do
		if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[layer.object] == nil then
			target:add(layer.object, layer.priority)
		end
	end
end

local function detach()
	if not (priorityRenderer and priorityRenderer.remove) then return end
	for _, layer in ipairs(layers) do pcall(priorityRenderer.remove, priorityRenderer, layer.object) end
end

-- --- Ce qui les blesse --------------------------------------------------------------------

local function living()
	return run and run.list or {}
end

--- Une balle a parcouru ce trajet. @return vrai si un nid l'arrête
function nests.shot(x0, y0, x1, y1, amount)
	local first, at = nil, nil
	for _, nest in ipairs(living()) do
		if nest.state == 'alive' then
			local t = nests.segmentHit(nest, x0, y0, x1, y1)
			if t and (not at or t < at) then first, at = nest, t end
		end
	end
	if not first then return false end
	nests.damage(first, amount or 1, x0 + (x1 - x0) * at, y0 + (y1 - y0) * at)
	return true
end

local function hookBullets()
	if hooked.bullet then return end
	local class = objects and objects.registeredByID and objects.registeredByID['bullet']
	local update = class and class.update
	if not update then return end
	hooked.bullet = true
	class.update = function(self, ...)
		local x0, y0 = self.x, self.y
		local result = update(self, ...)
		if run and run.list and x0 and self.x and (x0 ~= self.x or y0 ~= self.y) then
			local ok, stop = pcall(nests.shot, x0, y0, self.x, self.y,
				tostring(self.class):find('bolt') and 2 or 1)
			-- déjà rangée (mur ou personnage) : ne pas la rendre deux fois
			if ok and stop and not self.stored then pcall(self.makeInactive, self) end
		end
		return result
	end
end

--- Le joueur frappe : le nid devant lui, à portée, encaisse.
function nests.melee(player)
	local px, py = try(player, 'getCenter')
	if not px then return false end
	local facing = try(player, 'getViewAngleRad') or math.rad(tonumber(try(player, 'getViewAngle')) or 0)
	local reach = tonumber(player.meleeRange) or 32
	for _, f in ipairs({ 0.4, 0.7, 1 }) do
		local x, y = px + cos(facing) * reach * f, py + sin(facing) * reach * f
		for _, nest in ipairs(living()) do
			if nest.state == 'alive' and nests.segmentHit(nest, x, y, x, y)
				and nests.clearLine(run.map, px, py, x, y) then
				return nests.damage(nest, run.cfg.meleeDamage, x, y)
			end
		end
	end
	return false
end

local function hookMelee(player)
	if not player or player.__dsNestMelee or type(player._performMelee) ~= 'function' then return end
	local original = player._performMelee
	player.__dsNestMelee = true
	player._performMelee = function(self, ...)
		local result = original(self, ...)
		if run and run.list then pcall(nests.melee, self) end
		return result
	end
end

--- Une explosion de ce rayon à cet endroit.
function nests.blast(x, y, radius)
	for _, nest in ipairs(living()) do
		if (nest.x - x) ^ 2 + (nest.y - y) ^ 2 <= (radius + 16) ^ 2 then
			local fx, fy = nests.toWorld(nest, 0, 6)
			if nests.clearLine(run.map, x, y, fx, fy) then nests.damage(nest, 1000) end
		end
	end
end

local function hookBlasts()
	if hooked.blast or not (game and game.dealExplosionDamage) then return end
	hooked.blast = true
	local original = game.dealExplosionDamage
	game.dealExplosionDamage = function(...)
		if run and run.list then
			local args, radius, source = { ... }, nil, nil
			for i = 1, select('#', ...) do
				local a = args[i]
				if not radius and type(a) == 'number' then radius = a end
				if not source and type(a) == 'table' and a.getCenter then source = a end
			end
			local x, y = try(source, 'getCenter')
			if x then pcall(nests.blast, x, y, radius or 110) end
		end
		return original(...)
	end
end

--- Les flammes qui atteignent un nid le brûlent.
function nests.burn(flames, dt)
	for _, nest in ipairs(living()) do
		if nest.state == 'alive' then
			for _, f in ipairs(flames) do
				if nests.segmentHit(nest, f.x, f.y, f.x, f.y)
					or (f.x - nest.x) ^ 2 + (f.y - nest.y) ^ 2 <= 34 ^ 2 then
					nests.damage(nest, run.cfg.fireDamage * dt)
					nest.burning = true
					break
				end
			end
		end
	end
end

-- --- Chargement de la carte ----------------------------------------------------------------

local CROSSABLE = { [0] = true, [1] = true, [3] = true, [4] = true }
-- Ce qui se prend ou se franchit : les routes doivent y mener sans traverser les spores.
local GOALS = { 'extraction', 'exit', 'objective', 'trigger', 'keycard', 'ladder', 'stair', '^ds_cache',
	'^dropped_weapon', '^ammo_pickup', 'medkit', 'computer' }

local function readMap(world)
	local map, why = decay.readWorld(world, floors)
	if not map then error(why, 0) end
	local states, grid = world:getPathfindingGrid(), world:getFloorTileGrid()
	local stride = grid:getTileIndex(0, 1) - grid:getTileIndex(0, 0)
	local function state(x, y)
		if x < 1 or y < 1 or x > map.width or y > map.height then return nil end
		return tonumber(states[y * stride + x])
	end
	map.free = function(x, y) local s = state(x, y) return s ~= nil and s <= 1 and not map.wall(x, y) end
	map.pass = function(x, y) return CROSSABLE[state(x, y) or -1] == true end
	return map
end

local function survey(owner, list)
	local info = { targets = {}, doors = {}, things = {}, dead = run.dead }
	for i, o in ipairs(list or {}) do
		if i % 100 == 0 then spread.pause() end
		local class = tostring(o.class or '')
		local x, y = try(o, 'getCenter')
		x, y = x or o.x, y or o.y
		if x and y then
			if class:find('door') then
				info.doors[#info.doors + 1] = { x = o.initX or x, y = o.initY or y }
			end
			for _, pattern in ipairs(GOALS) do
				if class:find(pattern) then
					if #info.targets < 80 then info.targets[#info.targets + 1] = { x = x, y = y } end
					info.things[#info.things + 1] = { x = x, y = y }
					break
				end
			end
		end
	end
	for _, spot in ipairs(owner.scavenge and owner.scavenge.spots or {}) do
		info.targets[#info.targets + 1] = { x = spot.x, y = spot.y }
		info.things[#info.things + 1] = { x = spot.x, y = spot.y }
	end
	return info
end

local function readDead(player)
	local out = {}
	local text = try(player, 'getFact', nests.FACT)
	for x, y in tostring(text or ''):gmatch('(%-?%d+),(%-?%d+)') do
		out[#out + 1] = { x = tonumber(x), y = tonumber(y) }
	end
	return out
end

local function build(owner, player, px, py)
	local world = game.worldObject
	run.dead = readDead(player)
	run.map = readMap(world)
	local info = survey(owner, world.objects)
	info.start = { x = px, y = py }
	info.safe = safe_zone.rects(owner.currentMapID)
	local spots, list = nests.plan(run.cfg, run.map, info), {}
	px, py = owner:getPlayerPos() -- il a pu avancer pendant le calcul : aucun sous ses yeux
	for _, spot in ipairs(spots) do
		if not px or (spot.x - px) ^ 2 + (spot.y - py) ^ 2 >= run.cfg.startGap ^ 2 then
			list[#list + 1] = nests.newNest(run.cfg, spot)
			dlog('nid @ ' .. floor(spot.x) .. ',' .. floor(spot.y))
		end
	end
	run.list = list
	dlog(#run.list .. ' nid(s) posé(s)')
end

-- --- Image par image ------------------------------------------------------------------------

local function choke(player, c, dt)
	local value = tonumber(try(player, 'getHealth'))
	local maximum = tonumber(try(player, 'getMaxHealth'))
	if not value or not maximum then return end
	run.owed = run.owed + c.healthPerSecond * maximum * dt
	if run.owed >= 1 and value > 1 then -- les spores seules ne tuent pas sans masque à gaz actif
		local amount = min(floor(run.owed), value - 1)
		run.owed = run.owed - amount
		player:changeHealth(-amount)
	end
end

local function breathe(player, px, py, dt)
	local c, inside = run.cfg, false
	for _, nest in ipairs(run.list) do
		if nest.state == 'alive' and nests.exposed(run.map, nest, px, py, c.radius) then
			inside = true
			break
		end
	end
	if not inside then
		run.inside = false
		return
	end
	local masked = false
	pcall(function() masked = require('scripts/gasmask').spores(c.foulPerSecond * dt) end)
	if not masked then choke(player, c, dt) end
	if c.message ~= false and not run.inside then -- à chaque entrée dans un nuage
		require('scripts/hud').message(tr('ds_nest_spores', 'SPORES — Get out of the cloud, or shoot the nest'),
			3, nil, { danger = true })
	end
	run.inside = true
end

local function zombieRun(owner)
	return cfg().enabled ~= false and owner.features and owner.features.zombie == true
		and owner.modeActive == true and not owner.sheltered
end

local function step(owner, dt)
	local player = getPlayerActor and getPlayerActor() or nil
	local world = game and game.worldObject
	if not player or not world then return end
	if run.world ~= world then
		run.world, run.list, run.wait, run.building = world, nil, 1, nil -- le temps que la carte soit en place
	end
	local px, py = owner:getPlayerPos()
	if not px then return end
	if not run.list then
		run.wait = run.wait - dt
		if run.wait > 0 then return end
		run.building = run.building or spread.new(function() build(owner, player, px, py) end)
		if not spread.step(run.building) then return end
		run.building = nil
	end
	hookBullets()
	hookBlasts()
	hookMelee(player)
	attach()
	for _, nest in ipairs(run.list) do nests.animate(nest, dt) end
	run.check = run.check - dt
	if run.check <= 0 then
		run.check = 0.25
		-- les Molotov sont dans les objets dynamiques du jeu, leur étendue dans spreadList
		run.flames = require('scripts/colony_fire').flames(world.objects)
	end
	if #run.flames > 0 then nests.burn(run.flames, dt) end
	if not owner.playerDead then breathe(player, px, py, dt) end
end

function nests.update(owner, dt)
	if not dt or dt <= 0 then return end
	if not zombieRun(owner) then
		if run then nests.stop() end
		return
	end
	if run and run.failed then return end
	run = run or { cfg = cfg(), check = 0, flames = {}, owed = 0, dead = {} }
	local ok, err = pcall(step, owner, dt)
	if not ok then
		dlog('ERREUR, abandonné : ' .. tostring(err))
		detach()
		run = { failed = true }
	end
end

--- Retire les nids et leur dessin.
function nests.stop()
	detach()
	run = nil
end

--- Pour les essais : pose une liste de nids sur une carte sans jeu.
function nests.load(map, list)
	run = { cfg = cfg(), check = 0, flames = {}, owed = 0, dead = {}, map = map, list = list }
	return run
end

function nests.getState() return run end

return nests
