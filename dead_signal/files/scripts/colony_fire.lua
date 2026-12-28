-- DEAD SIGNAL — « le feu contre la colonie » (mode zombie) : ce que le feu ou une grenade
-- atteint de la matière fongique flambe un instant, se recroqueville et laisse des cendres.
-- Ses spores retombent (scripts/fungus_field.lua : remove), ses tapis ne portent plus, et le
-- brasier s'entend : les infectés viennent voir.
--
-- Aucune arme ajoutée. Ce qui brûle, avec ce que le jeu a déjà :
--   Molotov   : ses flammes (fire_spreading dans game.dynamicObjects, et leur spreadList) ;
--   grenade   : game.dealExplosionDamage. Le sac d'un explosif (spores, ni feu ni fumée :
--               scorchMarks = false, scripts/death_effects.lua) ne brûle rien.
-- Les nids s'abîment déjà seuls (scripts/fungal_nests.lua) : ici, leurs cendres.
--
-- Sauvegarde : les foyers qui ont pris quelque chose (fait du joueur 'ds_burnt'), rejoués au
-- chargement de la carte : la même carte pose la même matière, le même foyer la reprend.
-- Coupé par config.colonyFire.enabled = false ou le réglage « feu » (ce qui a brûlé le reste).
-- Dessiné avant la composition : obscurité et vision nocturne s'appliquent ; les flammes et les
-- braises sont marquées « ne pas éclairer » (scripts/world_layer.lua).
local config = require('scripts/config')
local log = require('scripts/log')
local field = require('scripts/fungus_field')
local flames = require('scripts/flames')
local kit = require('scripts/fungus_kit')
local world_layer = require('scripts/world_layer')
local view_cull = require('scripts/view_cull')

local colony_fire = {}

colony_fire.FACT = 'ds_burnt'
colony_fire.ASH_PRIORITY = 2.62   -- sur les tapis et le sol des nids, sous les objets et les corps
colony_fire.FLAME_PRIORITY = 19.75 -- sur les colonies des murs, sous les corps et le joueur

local DEFAULTS = {
	enabled = true,
	reach = 14,        -- px entre une flamme et le bord de ce qu'elle allume
	burn = 2.6,        -- s de flammes sur une grande colonie
	pieceBurn = 1.4,   -- s sur une petite pousse
	blastRadius = 80,  -- px : portée d'une grenade sur la matière, au plus
	maxBurning = 12,   -- grandes colonies en feu à la fois (les autres prennent ensuite)
	maxPieces = 60,    -- petites pousses animées à la fois (au-delà : en cendres aussitôt)
	maxAsh = 400,      -- plaques de cendres gardées à l'écran
	maxSpots = 160,    -- foyers retenus par la sauvegarde
	noiseRange = 450,  -- px : distance à laquelle le brasier s'entend ; 0 : muet
	noiseEvery = 2.0,  -- s
}

local floor, min, max, sin, cos = math.floor, math.min, math.max, math.sin, math.cos

local run = nil
local hooked = false
-- cendres par carte chargée : elles survivent à un arrêt du module (planque)
local memory = setmetatable({}, { __mode = 'k' })

local function cfg()
	local c = {}
	for k, v in pairs(DEFAULTS) do c[k] = v end
	for k, v in pairs(config.colonyFire or {}) do c[k] = v end
	return c
end

local function dlog(msg) log.write('[feu] ' .. tostring(msg)) end

local function try(object, name, ...)
	local method = object and object[name]
	if not method then return nil end
	local ok, a, b = pcall(method, object, ...)
	if ok then return a, b end
end

function colony_fire.enabled()
	if (config.colonyFire or {}).enabled == false then return false end
	local ok, value = pcall(function() return require('scripts/settings').get('feu') end)
	return not (ok and value == 'non')
end

-- --- Les flammes du jeu -----------------------------------------------------------------

local function addFlame(out, seen, o)
	if type(o) ~= 'table' or seen[o] or o.class ~= 'fire_spreading' or o._isValid == false
		or (o.life and o.life <= 0) then return end
	seen[o] = true
	local x, y = try(o, 'getCenter')
	x, y = x or o.x, y or o.y
	if x and y then out[#out + 1] = { x = x, y = y } end
end

--- Les flammes qui brûlent : le foyer d'un Molotov (game.dynamicObjects) et ce qu'il a gagné
-- (spreadList : seul le foyer est dans la liste du jeu), plus les feux de la carte.
function colony_fire.flames(objects)
	local out, seen = {}, {}
	for _, list in ipairs({ game and game.dynamicObjects or {}, objects or {} }) do
		for _, o in ipairs(list) do
			if o.class == 'fire_spreading' then
				addFlame(out, seen, o)
				for _, s in ipairs(o.spreadList or {}) do addFlame(out, seen, s) end
			end
		end
	end
	return out
end

-- --- La matière ---------------------------------------------------------------------------

local CHAR = { 0.24, 0.19, 0.17 }

--- Recroqueville les images : k de 0 (intactes) à 1 ; left : la taille qui reste à la fin.
local function shrivel(sprites, k, left)
	for _, s in ipairs(sprites or {}) do
		local batch, id, quad, x, y, angle, ox, oy = s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8]
		if batch and id and x then
			local sx, sy = 1 - k * (1 - left), 1 - k * min(1, (1 - left) * 1.25)
			if left == 0 and k >= 1 then sx, sy = 0, 0 end
			pcall(function()
				local d = min(1, k * 1.6) -- noircit avant de rétrécir
				if batch.setColor then
					batch:setColor(1 - d * (1 - CHAR[1]), 1 - d * (1 - CHAR[2]), 1 - d * (1 - CHAR[3]), 1) -- 0-1
				end
				batch:set(id, quad, x, y, angle, sx, sy, ox, oy)
				if batch.setColor then batch:setColor(1, 1, 1, 1) end
			end)
		end
	end
end

-- --- Les cendres --------------------------------------------------------------------------

local ASH = 24
local ashImage

local function ashSheet()
	if ashImage then return ashImage end
	local data = love.image.newImageData(ASH * 3, ASH)
	for v = 1, 3 do
		local n = v * 7919
		local function roll(a, b)
			n = (n * 48271) % 2147483647
			return a + n % (b - a + 1)
		end
		for y = 0, ASH - 1 do
			for x = 0, ASH - 1 do
				local d = math.sqrt((x - 11.5) ^ 2 + ((y - 11.5) * 1.25) ^ 2) / 11
				local ox = (v - 1) * ASH + x
				if d < 1 and roll(1, 100) <= 115 * (1 - d * d) then
					local tone = roll(1, 100)
					if tone <= 6 then kit.put(data, ox, y, 156, 146, 132, 235)
					elseif tone <= 26 then kit.put(data, ox, y, 92, 84, 77, 225)
					elseif tone <= 60 then kit.put(data, ox, y, 46, 38, 34, 225)
					else kit.put(data, ox, y, 20, 17, 16, 205) end
				end
			end
		end
	end
	ashImage = love.graphics.newImage(data)
	ashImage:setFilter('nearest', 'nearest')
	return ashImage
end

-- Une grande plaque en trois petites : les pixels gardent la taille de ceux du décor.
local SPREAD = { { 0, 0 }, { -10, 4 }, { 11, 3 } }

local function addAsh(x, y, size)
	local a = run.ash
	local seed = floor(x) * 31 + floor(y) * 17
	for i = 1, size >= 20 and 3 or 1 do
		a.next = a.next % run.cfg.maxAsh + 1
		a.list[a.next] = { x = floor(x) + SPREAD[i][1], y = floor(y) + SPREAD[i][2],
			variant = (seed + i) % 3 + 1, sx = (seed + i) % 2 == 0 and 1 or -1, sy = 1 }
	end
	a.dirty = true
end

local function ember(x, y, size)
	if #run.hot >= 24 then table.remove(run.hot, 1) end
	run.hot[#run.hot + 1] = { x = x, y = y, size = size, age = 0 }
end

-- --- Prendre feu --------------------------------------------------------------------------

--- Les creux laissés par les morts réveillés (scripts/wall_wake.lua) et leur centre.
local function imprints()
	local wake = package.loaded['scripts/wall_wake']
	local state = wake and wake.getState and wake.getState()
	local out = {}
	for _, m in ipairs(state and state.imprints or {}) do
		local item = m.item
		out[#out + 1] = { m = m, x = item.x - sin(item.angle) * 14, y = item.y + cos(item.angle) * 14 }
	end
	return out
end

local function consume(b)
	if b.hollow then
		addAsh(b.x, b.y, 24)
	elseif b.id then
		local item = b.item
		for _, h in ipairs(imprints()) do
			if h.m.item == b.item then h.m.burnt = true end
		end
		field.remove(b.id) -- plus de spores, plus de tapis (celui qui écoute part avec elle)
		if b.carpet then
			for i = 1, 3 do
				addAsh(b.carpet.x + cos(i * 2.1) * b.carpet.r * 0.5, b.carpet.y + sin(i * 2.1) * b.carpet.r * 0.5, 24)
			end
		end
		shrivel(item.sprites, 1, b.body and 0.8 or 0.55) -- il en reste une croûte noire
		addAsh(b.x, b.y, b.size)
	else
		shrivel(b.piece.sprites, 1, 0)
		if b.piece.family ~= 'crown' then addAsh(b.x, b.y, 10) end
	end
end

local function save()
	local parts = {}
	for _, s in ipairs(run.spots) do parts[#parts + 1] = s.map .. ',' .. s.x .. ',' .. s.y .. ',' .. s.r end
	try(getPlayerActor and getPlayerActor() or nil, 'setFact', colony_fire.FACT, table.concat(parts, ';'))
	run.unsaved = false
end

local function remember(x, y, r)
	x, y, r = floor(x), floor(y), floor(r)
	for _, s in ipairs(run.spots) do
		if s.map == run.map and s.r >= r and (s.x - x) ^ 2 + (s.y - y) ^ 2 <= 16 then return end
	end
	run.spots[#run.spots + 1] = { map = run.map, x = x, y = y, r = r }
	while #run.spots > run.cfg.maxSpots do table.remove(run.spots, 1) end
	run.unsaved = true
end

--- Allume ce qu'un foyer en (x, y) atteint à reach px, sans traverser un mur.
-- @param instant déjà brûlé (chargement) : en cendres sans flammes
-- @return le nombre de prises
function colony_fire.ignite(x, y, reach, instant)
	if not run then return 0 end
	local taken = 0
	local function start(b)
		taken = taken + 1
		if instant then return consume(b) end
		run.burning[#run.burning + 1] = b
		if b.id or b.hollow then run.colonies = run.colonies + 1 else run.pieces = run.pieces + 1 end
	end
	local function catch(c, carpet)
		local item = c.type ~= 'nest' and field.item(c.id)
		if item and not item.burning and not item.removed
			and (instant or run.colonies < run.cfg.maxBurning) then
			item.burning = true
			start({ id = c.id, item = item, x = c.x, y = c.y, size = c.size, body = c.type == 'body',
				carpet = carpet, t = 0, time = run.cfg.burn, seed = c.id % 17 })
		end
	end
	-- le tapis qui écoute (scripts/mycelium.lua) brûle avec sa colonie, et l'emporte
	local web = package.loaded['scripts/mycelium']
	local carpet = web and web.at and web.at(x, y)
	if carpet and carpet.item then
		local id, entry = field.idOf(carpet.item)
		if id then catch({ id = id, x = entry.x, y = entry.y, size = entry.size, type = entry.type }, carpet) end
	end
	for _, c in ipairs(field.nearColonies(x, y, reach)) do
		if c.type ~= 'nest' and field.sees(x, y, c.x, c.y) then
			local m = web and web.at and web.at(c.x, c.y)
			catch(c, m and m.item == field.item(c.id) and m or nil)
		end
	end
	for _, d in ipairs(field.pieces(x, y, reach + 6)) do
		if field.sees(x, y, d.x, d.y) and field.burnPiece(d) then
			local b = { piece = d, x = d.x, y = d.y, size = 12, t = 0, time = run.cfg.pieceBurn,
				seed = floor(d.x + d.y) % 17 }
			if not instant and run.pieces >= run.cfg.maxPieces then
				taken = taken + 1
				consume(b)
			else
				start(b)
			end
		end
	end
	for _, h in ipairs(imprints()) do
		if not h.m.burnt and (h.x - x) ^ 2 + (h.y - y) ^ 2 <= (reach + 20) ^ 2 and field.sees(x, y, h.x, h.y) then
			h.m.burnt = true
			start({ hollow = true, x = h.x, y = h.y, size = 24, t = 0, time = run.cfg.burn, seed = floor(h.x) % 17 })
			-- rayon 1 : ce creux-là seulement, à recharbonner au chargement
			remember(h.x, h.y, 1)
		end
	end
	if taken > 0 and not instant then remember(x, y, reach) end
	return taken
end

local function nestList()
	local nests = package.loaded['scripts/fungal_nests']
	local state = nests and nests.getState and nests.getState()
	return state and state.list or {}
end

--- Une grenade a éclaté là.
function colony_fire.blast(x, y, radius)
	if not run or not colony_fire.enabled() then return end
	radius = min(radius or run.cfg.blastRadius, run.cfg.blastRadius)
	for _, nest in ipairs(nestList()) do
		if nest.state ~= 'husk' and (nest.x - x) ^ 2 + (nest.y - y) ^ 2 <= (radius + 16) ^ 2 then
			nest.burning = true
		end
	end
	if #run.blasts < 8 then run.blasts[#run.blasts + 1] = { x = x, y = y, r = radius } end
end

local function hookBlasts()
	if hooked or not (game and game.dealExplosionDamage) then return end
	hooked = true
	local original = game.dealExplosionDamage
	game.dealExplosionDamage = function(...)
		if run then
			local args, radius, source = { ... }, nil, nil
			for i = 1, select('#', ...) do
				local a = args[i]
				if not radius and type(a) == 'number' then radius = a end
				if not source and type(a) == 'table' and a.getCenter then source = a end
			end
			if source and source.scorchMarks ~= false then
				local x, y = try(source, 'getCenter')
				if x then pcall(colony_fire.blast, x, y, radius) end
			end
		end
		return original(...)
	end
end

-- --- Image par image ------------------------------------------------------------------------

--- Au chargement, les creux ne sont posés qu'ensuite (scripts/wall_wake.lua) : noircis alors.
local function rechar()
	local list = imprints()
	for _, h in ipairs(list) do
		for _, s in ipairs(not h.m.burnt and run.spots or {}) do
			if s.r == 1 and s.map == run.map and (s.x - h.x) ^ 2 + (s.y - h.y) ^ 2 <= 4 then h.m.burnt = true end
		end
	end
end

local function noisy(dt, player)
	run.quiet = run.quiet - dt
	local b = run.burning[1]
	if not b or run.quiet > 0 or run.cfg.noiseRange <= 0 then return end
	run.quiet = run.cfg.noiseEvery
	-- PERSON : les infectés vont voir, sans les réactions en chaîne d'un coup de feu
	-- (scripts/screamer.lua) ; l'audition réelle est rayon * rayRadiusMultiplier
	pcall(function()
		noise:emit(b.x, b.y, run.cfg.noiseRange / (tonumber(noise.rayRadiusMultiplier) or 0.5),
			player, noise.SOUND_TYPES.PERSON)
	end)
end

--- Fait avancer les brasiers. Sans jeu ni écran.
function colony_fire.advance(dt)
	if not run then return end
	run.clock = run.clock + dt
	for _, q in ipairs(run.blasts) do colony_fire.ignite(q.x, q.y, q.r) end
	run.blasts = {}
	for i = #run.burning, 1, -1 do
		local b = run.burning[i]
		b.t = b.t + dt
		if b.t >= b.time then
			table.remove(run.burning, i)
			if b.id or b.hollow then run.colonies = run.colonies - 1 else run.pieces = run.pieces - 1 end
			consume(b)
			if b.id or b.hollow then ember(b.x, b.y, b.size) end
		else
			-- la matière se recroqueville, par paliers de dix par seconde
			local step = floor(b.t * 10)
			if step ~= b.step then
				b.step = step
				if b.id then shrivel(b.item.sprites, b.t / b.time, b.body and 0.8 or 0.55)
				elseif b.piece then shrivel(b.piece.sprites, b.t / b.time, 0.3) end
			end
		end
	end
	for i = #run.hot, 1, -1 do
		local h = run.hot[i]
		h.age = h.age + dt
		if h.age > 6 then table.remove(run.hot, i) end
	end
	-- un nid que le feu a eu : ses cendres
	for _, nest in ipairs(nestList()) do
		if nest.burning and nest.state ~= 'alive' and not nest.ashed then
			nest.ashed = true
			addAsh(nest.x, nest.y, 24)
			ember(nest.x, nest.y, 24)
			remember(nest.x, nest.y, 0)
		end
	end
end

-- --- Dessin -------------------------------------------------------------------------------

local ashBatch, ashQuads, ashFor

local function drawAsh(g)
	local a = run.ash
	if #a.list == 0 then return end
	if not ashBatch or ashFor ~= a then
		local image = ashSheet()
		ashBatch = ashBatch or g.newSpriteBatch(image, run.cfg.maxAsh, 'dynamic')
		ashQuads = ashQuads or { g.newQuad(0, 0, ASH, ASH, ASH * 3, ASH), g.newQuad(ASH, 0, ASH, ASH, ASH * 3, ASH),
			g.newQuad(ASH * 2, 0, ASH, ASH, ASH * 3, ASH) }
		ashFor, a.dirty = a, true
	end
	if a.dirty then
		ashBatch:clear()
		for _, p in ipairs(a.list) do
			ashBatch:add(ashQuads[p.variant], p.x, p.y, 0, p.sx, p.sy, ASH / 2, ASH / 2)
		end
		a.dirty = false
	end
	g.setColor(255, 255, 255, 255)
	g.draw(ashBatch, 0, 0)
end

local function tongues(g, list, t)
	for _, f in ipairs(list) do
		flames.fire(g, f.x, f.y, t, f.seed, f.count, f.size, f.sx, f.sy)
	end
end

local function embers(g, list, t)
	for _, h in ipairs(list) do
		for i = 1, 5 do
			local glow = (1 - h.age / 6) * (0.6 + 0.4 * sin(t * 5 + i * 2.1 + h.x))
			g.setColor(255, 120 + i * 14, 40, floor(235 * max(0, glow)))
			g.rectangle('fill', floor(h.x + sin(i * 2.4 + h.y) * h.size * 0.6),
				floor(h.y + sin(i * 4.1 + h.x) * h.size * 0.35), i % 2 + 1, 1)
		end
	end
end

local function drawFire(g)
	local x0, y0, x1, y1 = view_cull.rect(64)
	local function seen(o) return o.x >= x0 and o.x <= x1 and o.y >= y0 and o.y <= y1 end
	local fires, hot, small, t = {}, {}, 0, run.clock
	for _, b in ipairs(run.burning) do
		if seen(b) then
			local p = b.t / b.time
			local swell = min(1, p * 4, (1 - p) * 3) -- prend, flambe, retombe
			if b.id or b.hollow then
				flames.smoke(g, b.x, b.y - 6, t, b.seed, 20 + b.size * 0.5)
				fires[#fires + 1] = { x = b.x, y = b.y, seed = b.seed, count = 4,
					size = max(10, min(44, b.size * 1.3) * swell), sx = b.size * 0.8, sy = b.size * 0.4, p = p }
			elseif small < 16 then
				small = small + 1
				fires[#fires + 1] = { x = b.x, y = b.y, seed = b.seed, count = 1,
					size = max(8, 20 * swell), sx = 5, sy = 3 }
			end
		end
	end
	for _, h in ipairs(run.hot) do
		if seen(h) then hot[#hot + 1] = h end
	end
	tongues(g, fires, t)
	embers(g, hot, t)
	-- les spores qui retombent
	for _, f in ipairs(fires) do
		if f.p then
			for i = 1, 6 do
				local age = (f.p * 1.4 + i * 0.17) % 1
				g.setColor(214, 196, 150, floor(190 * (1 - age)))
				g.rectangle('fill', floor(f.x + sin(i * 2.4 + f.seed) * f.sx * 1.5),
					floor(f.y - 34 * (1 - age) + sin(i * 5.3) * 6), 1, 1)
			end
		end
	end
	g.setColor(255, 255, 255, 255)
	if #fires > 0 or #hot > 0 then
		world_layer.emissive(g, function(pen)
			tongues(pen, fires, t)
			for _, h in ipairs(hot) do pen.rectangle('fill', floor(h.x), floor(h.y), 2, 1) end
		end, true)
	end
end

local function unshaded(draw)
	return { draw = function()
		if not run then return end
		local g = love.graphics
		local shader = g.getShader()
		if shader then g.setShader() end
		local ok, err = pcall(draw, g)
		if shader then g.setShader(shader) end
		if not ok and not run.drawFailed then
			run.drawFailed = true
			dlog('dessin : ' .. tostring(err))
		end
	end }
end

colony_fire.layers = {
	{ priority = colony_fire.ASH_PRIORITY, object = unshaded(drawAsh) },
	{ priority = colony_fire.FLAME_PRIORITY, object = unshaded(drawFire) },
}

local function attach()
	local target = priorityRenderer
	if not (target and target.add) then return end
	for _, layer in ipairs(colony_fire.layers) do
		if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[layer.object] == nil then
			target:add(layer.object, layer.priority)
		end
	end
end

local function detach()
	if not (priorityRenderer and priorityRenderer.remove) then return end
	for _, layer in ipairs(colony_fire.layers) do
		pcall(priorityRenderer.remove, priorityRenderer, layer.object)
	end
end

-- --- Chargement ----------------------------------------------------------------------------

local function readSpots(player)
	local out = {}
	for map, x, y, r in tostring(try(player, 'getFact', colony_fire.FACT) or ''):gmatch('([^;,]*),(%-?%d+),(%-?%d+),(%d+)') do
		out[#out + 1] = { map = map, x = tonumber(x), y = tonumber(y), r = tonumber(r) }
	end
	return out
end

--- La carte vient d'être posée : ce qui y avait brûlé est déjà en cendres.
function colony_fire.enter(mapID, player)
	run = { cfg = cfg(), map = tostring(mapID or '?'):gsub('[;,]', ''), stamp = field.stamp(), clock = 0,
		check = 0, quiet = 0, burning = {}, colonies = 0, pieces = 0, blasts = {}, hot = {} }
	run.spots = readSpots(player)
	local kept = memory[run.stamp]
	run.ash = kept or { list = {}, next = 0, dirty = true }
	if kept then return run end
	memory[run.stamp] = run.ash
	for _, s in ipairs(run.spots) do
		if s.map == run.map then
			if s.r > 1 then colony_fire.ignite(s.x, s.y, s.r, true) else addAsh(s.x, s.y, 24) end
		end
	end
	return run
end

--- Retire le dessin ; ce qui flambait finit en cendres.
function colony_fire.stop()
	detach()
	if run and run.burning then
		for _, b in ipairs(run.burning) do pcall(consume, b) end
		if run.unsaved then pcall(save) end
	end
	run = nil
end

local function step(owner, dt)
	local player = getPlayerActor and getPlayerActor() or nil
	if not player or not field.ready() then
		if run then colony_fire.stop() end
		return
	end
	if not run or run.stamp ~= field.stamp() then
		detach()
		colony_fire.enter(owner.currentMapID, player)
	end
	hookBlasts()
	attach()
	run.check = run.check - dt
	if run.check <= 0 then
		run.check = 0.2
		rechar()
		if colony_fire.enabled() then
			local world = game and game.worldObject
			for _, f in ipairs(colony_fire.flames(world and world.objects)) do
				colony_fire.ignite(f.x, f.y, run.cfg.reach)
			end
		end
	end
	colony_fire.advance(dt)
	noisy(dt, player)
	if run.unsaved then save() end
end

function colony_fire.update(owner, dt)
	if not dt or dt <= 0 then return end
	if not (owner.features and owner.features.zombie == true and owner.modeActive == true
		and not owner.sheltered) then
		if run then colony_fire.stop() end
		return
	end
	if run and run.failed then return end
	local ok, err = pcall(step, owner, dt)
	if not ok then
		dlog('ERREUR, abandonné : ' .. tostring(err))
		detach()
		run = { failed = true }
	end
end

function colony_fire.getState() return run end

return colony_fire
