-- DEAD SIGNAL — décor colonisé (mode zombie) : la matière des infectés (scripts/fungus_kit.lua)
-- au pied des murs, dans les angles, sur la tranche des murs et en plaques de mycélium ; par
-- dessus, les grandes colonies et les morts pris au mur (scripts/fungus_walls.lua).
--
-- Posé à l'exécution sur la carte chargée (les cartes ne sont pas touchées), d'après les murs
-- de sa grille (decay.readWorld), et tiré de la case et de la carte : stable d'un chargement
-- à l'autre. Aucun obstacle, rien dans les sauvegardes. Rien ne s'éloigne d'un mur : le
-- chemin reste nu, et tout est dessiné sous les objets à ramasser et les personnages.
-- Les images sont peintes au chargement ; une SpriteBatch fixe par couche. Réglages :
-- config.fungus.
local config = require('scripts/config')
local log = require('scripts/log')
local decay = require('scripts/decay')
local kit = require('scripts/fungus_kit')
local colonies = require('scripts/fungus_walls')
local safe_zone = require('scripts/safe_zone')
local breath = require('scripts/fungus_breath')

local fungus = {}

-- sur les sols et les décalques d'abandon, sous les murs, les objets et les personnages ;
-- puis sur les murs (decay.FLOOR_PRIORITY, decay.WALL_PRIORITY)
fungus.FLOOR_PRIORITY = 2.52
fungus.WALL_PRIORITY = 19.52

-- Familles d'images : nombre de dessins et taille. Le mur est en haut (et à gauche pour l'angle).
fungus.FAMILIES = {
	foot = { 4, 24, 16 },  -- colonie au pied d'un mur
	corner = { 3, 24, 24 }, -- colonie dans un angle
	crown = { 3, 16, 16 },  -- pousses sur la tranche d'un mur
	mat = { 3, 32, 32 },    -- plaque de mycélium, à plat
}
local ORDER = { 'foot', 'corner', 'crown', 'mat' }
local CELL, COLUMNS = 34, 12
-- tons de kit.dome / kit.shelf, en clés de palette (put reçoit une clé)
local KEYS = { deep = 'shadow', shadow = 'shadow', rim = 'rim', cap = 'cap', mid = 'cap', light = 'pale',
	pale = 'pale', glint = 'pale' }

local floor, sqrt = math.floor, math.sqrt

--- Tirage répétable, propre au dessin (math.random n'est pas touché).
local function dice(seed)
	local n = seed % 2147483646 + 1
	return function(low, high)
		n = (n * 48271) % 2147483647
		return low + n % (high - low + 1)
	end
end

--- Dessine une image : put(x, y, clé, alpha). Fonction pure.
function fungus.paint(family, variant, put)
	local size = fungus.FAMILIES[family]
	local w, h = size[2], size[3]
	local roll = dice(variant * 977 + #family * 131 + family:byte(1) * 17)
	local function set(x, y, key, alpha)
		if x >= 0 and y >= 0 and x < w and y < h then put(x, y, key, alpha or 255) end
	end
	-- filaments : des chemins tremblés qui partent d'un foyer
	local function threads(count, x0, y0, spread, long, alpha, down)
		for _ = 1, count do
			local x, y = x0 + roll(-spread, spread), y0 + roll(0, 2)
			local dx, dy = roll(-1, 1), down and roll(0, 1) or roll(-1, 1)
			for step = 1, long do
				set(x, y, step > long - 2 and 'rim' or 'thread', alpha)
				if roll(1, 3) == 1 then dx = roll(-1, 1) end
				if roll(1, 3) == 1 then dy = down and roll(0, 1) or roll(-1, 1) end
				x, y = x + dx, y + dy
			end
		end
	end
	local function cap(shape, x, y)
		kit.dome(set, KEYS, x, y, shape == 'big' and 3 or (shape == 'mid' and 2 or 1))
	end
	if family == 'foot' then
		for x = 3, w - 4 do -- croûte contre le mur
			for y = 0, roll(0, 2) do set(x, y, y == 0 and 'shadow' or 'rim', 190) end
		end
		threads(5, floor(w / 2), 1, 8, 9, 175, true)
		cap(variant % 2 == 0 and 'mid' or 'big', roll(7, 16), 4)
		cap('mid', roll(3, 8), roll(2, 4))
		cap('bud', roll(13, 21), roll(2, 6))
		kit.shelf(set, KEYS, variant % 2 == 0 and roll(5, 8) or roll(15, 18), 0, 4, 4, variant)
		for _ = 1, 3 do cap('bud', roll(2, 21), roll(5, 11)) end
	elseif family == 'corner' then
		for i = 0, 15 do
			for d = 0, roll(0, 2) do
				set(i, d, d == 0 and 'shadow' or 'rim', 200)
				set(d, i, d == 0 and 'shadow' or 'rim', 200)
			end
		end
		threads(7, 6, 4, 4, 11, 180)
		cap('big', 5, 5)
		cap('mid', roll(10, 14), 3)
		cap('mid', 3, roll(10, 14))
		for _ = 1, 4 do cap('bud', roll(3, 15), roll(3, 15)) end
	elseif family == 'crown' then
		threads(3, 8, 0, 5, 6, 190, true)
		cap(variant == 1 and 'mid' or 'bud', roll(4, 12), 2)
		cap('bud', roll(3, 13), roll(2, 4))
		if variant == 3 then cap('mid', roll(5, 11), 3) end
	else
		-- plaque : des grains de moisissure, des filaments et de petits chapeaux dispersés
		for y = 2, h - 3 do
			for x = 2, w - 3 do
				local d = sqrt((x - 16) ^ 2 + (y - 16) ^ 2) / 14
				if d < 1 and roll(1, 100) <= 26 * (1 - d * d) then set(x, y, roll(1, 3) == 1 and 'rim' or 'shadow', 170) end
			end
		end
		threads(7, 16, 15, 7, 10, 150)
		for i = 1, 6 do cap(i <= 2 and 'mid' or 'bud', roll(6, 24), roll(6, 24)) end
		for _ = 1, 9 do set(roll(5, 26), roll(5, 26), 'pale', 190) end
	end
end

--- Rectangle d'une image dans la planche.
function fungus.rect(family, design, tint)
	local index = 0
	for _, name in ipairs(ORDER) do
		if name == family then break end
		index = index + fungus.FAMILIES[name][1] * kit.VARIANTS
	end
	index = index + (design - 1) * kit.VARIANTS + tint - 1
	local size = fungus.FAMILIES[family]
	return index % COLUMNS * CELL + 1, floor(index / COLUMNS) * CELL + 1, size[2], size[3]
end

function fungus.sheetSize()
	local count = 0
	for _, name in ipairs(ORDER) do count = count + fungus.FAMILIES[name][1] * kit.VARIANTS end
	return COLUMNS * CELL, math.ceil(count / COLUMNS) * CELL
end

-- Côtés d'une case : décalage, et angle qui met le haut de l'image contre ce côté.
local SIDES = { { 0, -1, 0 }, { 1, 0, math.pi / 2 }, { 0, 1, math.pi }, { -1, 0, -math.pi / 2 } }
-- Angles : haut et gauche du dessin contre ces deux murs.
local CORNERS = { { 4, 1 }, { 1, 2 }, { 2, 3 }, { 3, 4 } }

--- Liste des pousses d'une carte. Fonction pure.
-- @param map comme decay.plan : { width, height, tile, seed, floor(x, y), wall(x, y) }
-- @return sols, murs : listes de { family, design, tint, x, y, angle }
function fungus.plan(map, density, max)
	density, max = density or 1, max or 6000
	local floors, walls = {}, {}
	local tile, seed = map.tile or 16, (map.seed or 0) + 4127
	local function wall(x, y)
		return x >= 1 and y >= 1 and x <= map.width and y <= map.height and map.wall(x, y)
	end
	local function roll(x, y, salt) return decay.hash(x, y, salt, seed) end
	-- foyers à grande maille : des colonies, et des pans de mur nus entre elles
	local function colony(x, y)
		local cx, cy = floor(x / 6), floor(y / 6)
		local fx, fy = x / 6 - cx, y / 6 - cy
		local function at(i, j) return roll(cx + i, cy + j, 51) end
		local top = at(0, 0) + (at(1, 0) - at(0, 0)) * fx
		local bottom = at(0, 1) + (at(1, 1) - at(0, 1)) * fx
		return math.max(0, (top + (bottom - top) * fy - 0.40) / 0.60)
	end
	local function add(list, family, x, y, salt, px, py, angle)
		if #list >= max then return end
		list[#list + 1] = { family = family, angle = angle, x = px, y = py,
			design = 1 + floor(roll(x, y, salt + 0.3) * fungus.FAMILIES[family][1]),
			-- une colonie garde sa teinte : par foyer plutôt que case par case
			tint = 1 + floor(roll(floor(x / 6), floor(y / 6), 52) * kit.VARIANTS) }
	end
	for y = 1, map.height do
		for x = 1, map.width do
			local lush = not wall(x, y) and map.floor(x, y) and colony(x, y) or 0
			if lush > 0 then
				local cx, cy = (x - 0.5) * tile, (y - 0.5) * tile
				local near = {}
				for i, side in ipairs(SIDES) do near[i] = wall(x + side[1], y + side[2]) end
				local corner
				for i, pair in ipairs(CORNERS) do
					if not corner and near[pair[1]] and near[pair[2]] then corner = i end
				end
				local cornered = corner and roll(x, y, 61) < (0.35 + lush) * density
				if cornered then
					local angle = (corner - 1) * math.pi / 2
					local c, s = math.cos(angle), math.sin(angle)
					local shift = 12 - tile / 2 -- le coin du dessin sur le coin de la case
					add(floors, 'corner', x, y, 62, cx + c * shift - s * shift,
						cy + s * shift + c * shift, angle)
				end
				for i, side in ipairs(SIDES) do
					if near[i] then
						if not cornered and roll(x, y, 63 + i) < (0.08 + 0.55 * lush) * density then
							add(floors, 'foot', x, y, 68 + i, cx, cy, side[3])
							if roll(x, y, 73 + i) < 0.5 * lush then
								add(floors, 'mat', x, y, 78 + i, cx + side[1] * 2, cy + side[2] * 2,
									roll(x, y, 83) * math.pi * 2)
							end
						end
						if roll(x, y, 84 + i) < 0.3 * lush * density then
							-- sur la case du mur, contre son bord côté sol
							add(walls, 'crown', x, y, 89 + i, cx + side[1] * tile, cy + side[2] * tile,
								side[3] + math.pi)
						end
					end
				end
			end
		end
	end
	return floors, walls
end

--- Ajoute à une carte de decay.readWorld ce que walls.plan demande : murs pleins, points à
-- éviter, point d'apparition.
function fungus.describe(map, world, types)
	types = types or walls -- registre des murs du jeu
	local grid = world:getFloorTileGrid()
	local registry = types and types.registeredByID
	if registry then
		local tall = {}
		map.tall = function(x, y)
			local id = tonumber(grid.tiles[grid:getTileIndex(x, y)].wallID)
			if tall[id] == nil then tall[id] = colonies.isTall(registry[id]) end
			return tall[id]
		end
	end
	map.avoid, map.spawn = colonies.avoid(world)
	return map
end

--- deps : love, priorityRenderer, floors, walls, camera (ceux du jeu par défaut).
function fungus.new(deps)
	deps = deps or {}
	local state = { world = nil, layers = nil, renderer = nil, failed = nil }
	local image
	local api = {}

	local function engine() return deps.love or love end

	local function sheet()
		if image then return image end
		local data = engine().image.newImageData(fungus.sheetSize())
		for _, family in ipairs(ORDER) do
			for design = 1, fungus.FAMILIES[family][1] do
				for tint = 1, kit.VARIANTS do
					local ox, oy = fungus.rect(family, design, tint)
					fungus.paint(family, design, function(x, y, key, alpha)
						local c = kit.color(key, tint)
						kit.put(data, ox + x, oy + y, c[1], c[2], c[3], alpha)
					end)
				end
			end
		end
		image = engine().graphics.newImage(data)
		image:setFilter('nearest', 'nearest')
		return image
	end

	local function bake(list)
		local g, texture = engine().graphics, sheet()
		local batch = g.newSpriteBatch(texture, math.max(1, #list), 'static')
		local quads = {}
		local tw, th = fungus.sheetSize()
		for _, d in ipairs(list) do
			local x, y, w, h = fungus.rect(d.family, d.design, d.tint)
			local key = x + y * tw
			quads[key] = quads[key] or g.newQuad(x, y, w, h, tw, th)
			local id = batch:add(quads[key], d.x, d.y, d.angle, 1, 1, w / 2, h / 2)
			-- pour le feu (scripts/colony_fire.lua) : lot, rang, image, x, y, angle, origine
			d.sprites = { { batch, id, quads[key], d.x, d.y, d.angle, w / 2, h / 2 } }
		end
		return { batch = batch, object = { draw = function()
			local shader = g.getShader()
			if shader then g.setShader() end
			g.setColor(255, 255, 255, 255)
			local live = breath.use(engine(), texture)
			g.draw(batch, 0, 0)
			if live then g.setShader() end
			if shader then g.setShader(shader) end
		end } }
	end

	--- Retire les pousses de la carte.
	function api:restore()
		for _, layer in ipairs(state.layers or {}) do
			if state.renderer then pcall(state.renderer.remove, state.renderer, layer.object) end
			if layer.batch.release then pcall(layer.batch.release, layer.batch) end
		end
		state.world, state.layers, state.renderer, state.failed, state.colonies = nil, nil, nil, nil, nil
		require('scripts/fungus_field').clear()
		require('scripts/mycelium').clear()
	end

	--- À chaque image en mode zombie : cuit la carte une fois, puis garde les couches posées.
	-- Une panne est notée une fois, sans reprise.
	function api:apply(world, safe)
		local cfg = config.fungus or {}
		if cfg.decor == false then self:restore() return false end
		if world ~= state.world then
			self:restore()
			state.world = world
		end
		if state.failed or not (world and world.getFloorTileGrid) then return false end
		local target = deps.priorityRenderer or priorityRenderer
		if not (target and target.add and target.remove) then return false end
		local ok, err = pcall(function()
			if not state.layers then
				local map, why = decay.readWorld(world, deps.floors or floors)
				if not map then error(why, 0) end
				local ground, walls = fungus.plan(map, cfg.density, cfg.max)
				ground, walls = safe_zone.strip(ground, safe), safe_zone.strip(walls, safe)
				local layers = { bake(ground), bake(walls) }
				layers[1].priority, layers[2].priority = fungus.FLOOR_PRIORITY, fungus.WALL_PRIORITY
				state.layers = layers
				log.write('[champignons] ' .. #ground .. ' colonies au sol, ' .. #walls .. ' sur les murs')
				if cfg.colonies ~= false then
					local timer = (deps.love or love).timer
					local started = timer and timer.getTime() or 0
					fungus.describe(map, world, deps.walls)
					local list = safe_zone.strip(colonies.plan(map, cfg), safe)
					for _, layer in ipairs(colonies.bake(list, deps)) do layers[#layers + 1] = layer end
					local dead = 0
					for _, item in ipairs(list) do
						if item.family == 'body' then dead = dead + 1 end
					end
					state.colonies = list
					log.write(string.format('[champignons] %d grandes colonies, dont %d morts au mur (%.0f ms)',
						#list, dead, ((timer and timer.getTime() or 0) - started) * 1000))
				end
				-- d'où viennent les spores (scripts/fungus_field.lua) ; une panne n'ôte pas le décor
				local fed, why = pcall(require('scripts/fungus_field').load, map, ground, state.colonies or {}, walls)
				if not fed then log.write('[champignons] air des colonies : ' .. tostring(why)) end
				-- le mycélium qui écoute (scripts/mycelium.lua)
				local webbed, woe = pcall(require('scripts/mycelium').load, map, state.colonies or {}, safe)
				if not webbed then log.write('[champignons] mycélium : ' .. tostring(woe)) end
			end
			for _, layer in ipairs(state.layers) do
				if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[layer.object] == nil then
					target:add(layer.object, layer.priority)
				end
			end
			state.renderer = target
		end)
		if not ok then
			self:restore()
			state.world, state.failed = world, tostring(err)
			log.write('[champignons] décor impossible : ' .. tostring(err))
		end
		return ok
	end

	function api:getState() return state end

	return api
end

return fungus
