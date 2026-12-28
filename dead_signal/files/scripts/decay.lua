-- DEAD SIGNAL — abandon (mode zombie) : herbes, lierre, mousse et racines dehors, moisissure,
-- humidité et peinture écaillée dedans, sang, humeurs vertes et détritus autour des objets.
-- Sur toute carte, à l'exécution : des décalques originaux (tools/generate_decay.py) posés
-- par-dessus les sols et les murs, et des débris pris dans la planche du joueur (papiers,
-- verre, chaises renversées). La saleté des meubles, objets, véhicules, portes et tuiles
-- eux-mêmes vient de scripts/patina.lua, posé et retiré d'ici.
--
-- API du jeu (_reference/api_dump) :
--   game/tilegrid/tilegrid.lua : floor_structure { id, wallID, roofID, roofObstructed... },
--     grid.tiles[index], index = getTileIndex(x, y), case 1..n couvrant ((x-1)*16, x*16].
--   game/environment_controller.lua (setupRoofTiles) et floor_tilegrid.lua
--     (verifyRoofObstruction) : roofObstructed = sous un toit, c'est la notion « dedans »
--     du jeu (pluie, sons).
--   game/tilegrid/floor_tilegrid_renderer.lua : RENDER_ORDER FLOOR=1, OFFICE_FLOOR=2, WALL=19,
--     ROOF=69, priorités du priorityRenderer. Un objet à 2.5 est sur les sols et sous les
--     murs, objets et personnages (détritus à 2.55) ; à 19.5, sur les murs. Tous sont dans l'image que le
--     jeu éclaire ensuite (MAIN_FRAMEBUFFER_PRIORITY) : lumières, vision nocturne et noir du
--     mod s'y appliquent comme au reste.
--
-- Cuit une fois par carte : un parcours de la grille, puis un SpriteBatch fixe par couche.
-- Placement tiré de la case et de l'identifiant de la carte : stable d'un chargement à
-- l'autre, rien n'entre dans les sauvegardes. Aucun décalque sur les toits (le jeu les
-- masque quand on entre) : leurs tuiles sont salies par patina.
local log = require('scripts/log')
local patina = require('scripts/patina')

local decay = {}

decay.FLOOR_PRIORITY = 2.5
decay.WALL_PRIORITY = 19.5
decay.DEBRIS_PRIORITY = 2.55
decay.MAX_DEBRIS = 6000
decay.MAX_PER_LAYER = 20000 -- au-delà, la densité baisse partout plutôt que de couper la carte

-- Variantes et taille de chaque famille (contrat avec generate_decay.py).
decay.FAMILIES = {
	tuft = { 6, 16, 16 }, weeds = { 3, 32, 32 }, moss = { 4, 32, 32 }, root = { 3, 48, 16 },
	ivy = { 4, 32, 16 }, leaf = { 3, 16, 16 }, mould = { 4, 32, 32 }, damp = { 3, 48, 48 },
	grime = { 3, 48, 48 }, crack = { 4, 32, 32 }, peel = { 3, 16, 16 },
	wallivy = { 3, 16, 16 }, wallmoss = { 3, 16, 16 }, wallmould = { 3, 16, 16 },
	wallpeel = { 3, 16, 16 },
	blood = { 3, 32, 32 }, ooze = { 3, 32, 32 }, smear = { 2, 48, 16 }, oil = { 2, 48, 48 },
	rubble = { 3, 16, 16 },
}

-- Images de débris de la planche du jeu (bs_objects), posées à plat sur le sol.
decay.DEBRIS = {
	paper = { 'Paper_1', 'Paper_3', 'Paper_5', 'paper_garbage', 'papers' },
	glass = { 'Broken_glass_1', 'Broken_glass_2', 'Broken_glass_4' },
	trash = { 'Cigarette_butts_1', 'Cigarette_butts_2', 'Trash_bag_1', 'Trash_bag_4',
		'Cup_1_fell', 'Mug_1_fell', 'paper_garbage', 'Cardboard_4' },
	fallen = { 'Chair_fell', 'Monitor_flat_1_fell', 'papers', 'Chair_fell' },
}

-- La planche est en alpha tout ou rien : la transparence des voiles se règle ici.
decay.ALPHA = { blood = 0.92, ooze = 0.9, smear = 0.87, oil = 0.84, damp = 0.55, grime = 0.47, crack = 0.77, mould = 0.92, moss = 0.92, wallmould = 0.92 }

-- Nature d'un sol d'après son nom et sa matière. Le plein air l'emporte (« sidewalktile »).
local OUTDOOR = { 'road', 'asphalt', 'sidewalk', 'pavement', 'grass', 'dirt', 'roof_' }
local INDOOR = { 'carpet', 'parq', 'wood', 'plank', 'marble', 'tile', 'office', 'rug', 'dance' }

local function matches(text, words)
	for _, word in ipairs(words) do
		if text:find(word, 1, true) then return true end
	end
	return false
end

--- 'out', 'in' ou nil (vide, eau : rien à poser).
function decay.kind(name, roofed)
	name = tostring(name or ''):lower()
	if name == '' or name:find('water', 1, true) or name:find('no_tile', 1, true)
		or name:find('black', 1, true) then return nil end
	if roofed then return 'in' end
	if matches(name, OUTDOOR) then return 'out' end
	return matches(name, INDOOR) and 'in' or 'out'
end

--- Tirage stable dans [0, 1[ pour une case.
function decay.hash(x, y, salt, seed)
	local n = math.sin(x * 127.1 + y * 311.7 + salt * 74.7 + seed * 0.013) * 43758.5453123
	return n - math.floor(n)
end

function decay.seed(mapID)
	local seed = 0
	for char in tostring(mapID):gmatch('.') do seed = (seed * 31 + char:byte()) % 100003 end
	return seed
end

-- Bruit doux à grande maille : la végétation vient par foyers, pas en semis régulier.
local function zone(x, y, seed)
	local cx, cy = math.floor(x / 7), math.floor(y / 7)
	local fx, fy = x / 7 - cx, y / 7 - cy
	local function at(i, j) return decay.hash(cx + i, cy + j, 99, seed) end
	local top = at(0, 0) + (at(1, 0) - at(0, 0)) * fx
	local bottom = at(0, 1) + (at(1, 1) - at(0, 1)) * fx
	return top + (bottom - top) * fy
end

-- Côtés d'une case : décalage et angle qui met le haut de l'image contre ce côté.
local SIDES = { { 0, -1, 0 }, { 1, 0, math.pi / 2 }, { 0, 1, math.pi }, { -1, 0, -math.pi / 2 } }

--- Liste des décalques d'une carte. Fonction pure.
-- @param map { width, height, tile, seed, floor(x, y) -> 'out'|'in'|nil, wall(x, y) -> booléen }
-- @return sols, murs : listes de { family, variant, x, y, angle, alpha }
function decay.plan(map)
	local floors, walls = {}, {}
	local tile, seed = map.tile or 16, map.seed or 0
	local density = math.min(1, decay.MAX_PER_LAYER / math.max(1, map.width * map.height * 0.45))
	local function wall(x, y)
		return x >= 1 and y >= 1 and x <= map.width and y <= map.height and map.wall(x, y)
	end
	-- Une grande image ne doit pas traverser un mur : aucune case de mur autour.
	local function open(x, y, reach)
		for dx = -reach, reach do
			for dy = -reach, reach do
				if wall(x + dx, y + dy) then return false end
			end
		end
		return true
	end
	local function add(list, family, x, y, salt, chance, angle, jitter, alpha)
		if decay.hash(x, y, salt, seed) >= chance * density then return false end
		if #list >= decay.MAX_PER_LAYER then return false end
		local count = decay.FAMILIES[family][1]
		jitter = jitter or 0
		list[#list + 1] = {
			family = family,
			variant = 1 + math.floor(decay.hash(x, y, salt + 0.31, seed) * count),
			x = (x - 0.5) * tile + (decay.hash(x, y, salt + 0.57, seed) - 0.5) * jitter,
			y = (y - 0.5) * tile + (decay.hash(x, y, salt + 0.83, seed) - 0.5) * jitter,
			angle = angle or decay.hash(x, y, salt + 0.19, seed) * math.pi * 2,
			alpha = alpha or 1,
		}
		return true
	end
	-- Dehors ou dedans : ce que dit le sol au pied du mur (dehors l'emporte pour le lierre).
	local function faces(x, y)
		local out, inside = false, false
		for _, side in ipairs(SIDES) do
			local nx, ny = x + side[1], y + side[2]
			if nx >= 1 and ny >= 1 and nx <= map.width and ny <= map.height and not wall(nx, ny) then
				local kind = map.floor(nx, ny)
				out, inside = out or kind == 'out', inside or kind == 'in'
			end
		end
		return out, inside
	end
	for y = 1, map.height do
		for x = 1, map.width do
			if wall(x, y) then
				local out, inside = faces(x, y)
				local lush = zone(x, y, seed)
				if out then
					if not add(walls, 'wallivy', x, y, 1, 0.08 + 0.45 * lush * lush, 0) then
						add(walls, 'wallmoss', x, y, 2, 0.20, 0)
					end
				elseif inside then
					if not add(walls, 'wallmould', x, y, 3, 0.10 + 0.20 * lush, 0) then
						add(walls, 'wallpeel', x, y, 4, 0.14, 0)
					end
				end
			else
				local kind = map.floor(x, y)
				if kind then
					local lush = zone(x, y, seed)
					local side
					for i, candidate in ipairs(SIDES) do
						if not side and wall(x + candidate[1], y + candidate[2]) then side = SIDES[i] end
					end
					if open(x, y, 1) then
						add(floors, 'grime', x, y, 5, 0.022, nil, 10, 0.9)
					end
					add(floors, 'crack', x, y, 6, side and 0.02 or 0.018, nil, 8, 0.85)
					add(floors, 'rubble', x, y, 18, side and 0.07 or 0.012, nil, 8)
					if open(x, y, 1) then
						add(floors, 'blood', x, y, 19, 0.0025, nil, 8)
						add(floors, 'ooze', x, y, 20, 0.0018, nil, 8)
					end
					if kind == 'out' then
						if side then
							if not add(floors, 'ivy', x, y, 7, 0.20 + 0.45 * lush, side[3]) then
								add(floors, 'root', x, y, 8, 0.10, side[3])
							end
							add(floors, 'tuft', x, y, 9, 0.20 + 0.25 * lush, nil, 6)
						else
							add(floors, 'moss', x, y, 10, 0.008 + 0.08 * lush * lush, nil, 8, 0.85)
							add(floors, 'leaf', x, y, 11, 0.03, nil, 10)
							add(floors, 'tuft', x, y, 12, 0.02 + 0.3 * lush * lush * lush, nil, 10)
							if lush > 0.55 and open(x, y, 1) then add(floors, 'weeds', x, y, 13, 0.07, nil, 6) end
						end
					else
						if side then
							add(floors, 'mould', x, y, 14, 0.08 + 0.30 * lush, nil, 4, 0.9)
							add(floors, 'peel', x, y, 15, 0.14, nil, 6)
						else
							add(floors, 'mould', x, y, 16, 0.004 + 0.012 * lush, nil, 8, 0.75)
						end
					end
				end
			end
		end
	end
	return floors, walls
end

-- Ce qu'on trouve au pied de chaque famille d'objets : { chance, ce qui tombe }.
-- « stain » : une famille de décalques ; « debris » : une liste d'images du jeu.
local AROUND = {
	wood = { { 0.5, debris = 'paper' }, { 0.3, debris = 'trash' }, { 0.3, stain = 'rubble' },
		{ 0.12, stain = 'blood' }, { 0.14, debris = 'fallen' } },
	fabric = { { 0.3, debris = 'trash' }, { 0.2, stain = 'blood' }, { 0.16, stain = 'ooze' },
		{ 0.2, debris = 'paper' } },
	metal = { { 0.35, stain = 'rubble' }, { 0.25, debris = 'trash' }, { 0.1, stain = 'oil' },
		{ 0.1, stain = 'ooze' } },
	porcelain = { { 0.35, stain = 'ooze' }, { 0.25, stain = 'blood' }, { 0.25, stain = 'rubble' } },
	screen = { { 0.6, debris = 'glass' }, { 0.3, debris = 'paper' } },
	glass = { { 0.6, debris = 'glass' }, { 0.2, stain = 'blood' } },
	vehicle = { { 0.8, stain = 'oil', under = true }, { 0.8, debris = 'glass' }, { 0.6, debris = 'glass' },
		{ 0.5, stain = 'rubble' }, { 0.3, stain = 'blood' }, { 0.3, debris = 'trash' } },
	door = { { 0.45, debris = 'paper' }, { 0.3, stain = 'smear' }, { 0.3, stain = 'rubble' },
		{ 0.15, stain = 'blood' } },
	misc = { { 0.3, debris = 'trash' }, { 0.25, stain = 'rubble' }, { 0.25, debris = 'paper' },
		{ 0.07, stain = 'ooze' } },
}

--- Détritus au pied des objets. Fonction pure.
-- @param map comme decay.plan, avec props = { { family, x, y, w, h } } (centre et taille en px)
-- @return décalques (comme ceux de plan), débris { quad, x, y, angle }
function decay.litter(map)
	local stains, debris = {}, {}
	local tile, seed = map.tile or 16, map.seed or 0
	local function ground(px, py)
		local x, y = math.floor(px / tile) + 1, math.floor(py / tile) + 1
		return x >= 1 and y >= 1 and x <= map.width and y <= map.height and not map.wall(x, y)
			and map.floor(x, y) ~= nil
	end
	for _, prop in ipairs(map.props or {}) do
		local rules = AROUND[prop.family]
		-- les bibelots n'attirent rien : seulement ce qui a la taille d'un meuble
		if rules and (prop.w * prop.h >= 300 or prop.family == 'screen') then
			local cx, cy = math.floor(prop.x), math.floor(prop.y)
			for i, rule in ipairs(rules) do
				local function roll(salt) return decay.hash(cx, cy, 200 + i * 7 + salt, seed) end
				if roll(0) < rule[1] then
					local angle = roll(1) * math.pi * 2
					local reach = rule.under and 0.25 or 0.5
					local x = prop.x + math.cos(angle) * (prop.w * reach + (rule.under and 0 or 4 + roll(2) * 8))
					local y = prop.y + math.sin(angle) * (prop.h * reach + (rule.under and 0 or 4 + roll(2) * 8))
					if ground(x, y) then
						if rule.stain and #stains < decay.MAX_DEBRIS then
							stains[#stains + 1] = { family = rule.stain,
								variant = 1 + math.floor(roll(3) * decay.FAMILIES[rule.stain][1]),
								x = x, y = y, angle = roll(4) * math.pi * 2, alpha = 1 }
						elseif rule.debris and #debris < decay.MAX_DEBRIS then
							local names = decay.DEBRIS[rule.debris]
							debris[#debris + 1] = { quad = names[1 + math.floor(roll(3) * #names)],
								x = x, y = y, angle = roll(4) * math.pi * 2 }
						end
					end
				end
			end
		end
	end
	return stains, debris
end

-- Objets de la carte autour desquels traînent des détritus.
local PROP_CLASSES = { map_obstacle = true, map_obstacle_aim = true, map_obstacle_visblocker = true,
	map_decor = true, door = true, interactable_object = true, sitable_object = true,
	dumpster = true, closet = true, vending_machine = true, security_monitor = true }

--- Meubles, véhicules et portes d'une carte : { family, x, y, w, h }.
function decay.props(world, quads)
	local out = {}
	for _, object in ipairs(world and world.objects or {}) do
		if PROP_CLASSES[object.class] then
			local name = type(object.quad) == 'string' and object.quad or ''
			local family = object.class == 'door' and 'door' or patina.family('bs_objects', name)
			local quad = quads and quads[name]
			local w = tonumber(quad and quad.w) or tonumber(object.width) or 16
			local h = tonumber(quad and quad.h) or tonumber(object.height) or 16
			local x, y
			if object.class == 'door' then x, y = object.x, object.y
			elseif object.getCenter then
				local ok, a, b = pcall(object.getCenter, object)
				if ok then x, y = a, b end
			end
			if not x and object.x then x, y = object.x + w / 2, object.y + h / 2 end
			if family and tonumber(x) and tonumber(y) then
				out[#out + 1] = { family = family, x = tonumber(x), y = tonumber(y), w = w, h = h }
			end
		end
	end
	return out
end

--- Lit la grille du jeu. nil et une raison si elle manque.
function decay.readWorld(world, floorTypes)
	local grid = world and world.getFloorTileGrid and world:getFloorTileGrid()
	if not (grid and grid.tiles and floorTypes and floorTypes.registeredByID) then
		return nil, 'grille des sols absente'
	end
	local width, height = grid:getSize()
	local tile = grid:getTileSize()
	local stride = grid:getTileIndex(1, 2) - grid:getTileIndex(1, 1)
	width = math.min(width, stride - 1)
	local names, tiles = {}, grid.tiles
	local function nameOf(id)
		local name = names[id]
		if name == nil then
			local data = floorTypes.registeredByID[id]
			name = data and (tostring(data.name) .. ' ' .. tostring(data.surfaceType or '')) or false
			names[id] = name
		end
		return name or nil
	end
	return {
		width = width, height = height, tile = tile,
		seed = decay.seed(world.getMapID and world:getMapID() or ''),
		floor = function(x, y)
			local data = tiles[grid:getTileIndex(x, y)]
			return decay.kind(nameOf(tonumber(data.id)), data.roofObstructed)
		end,
		wall = function(x, y) return tonumber(tiles[grid:getTileIndex(x, y)].wallID) ~= 0 end,
	}
end

--- deps : love, priorityRenderer, quadLoader, floors, patina (ceux du jeu par défaut).
function decay.new(deps)
	deps = deps or {}
	local state = { world = nil, layers = nil, renderer = nil, failed = nil, count = 0 }
	local api = {}

	local function renderer() return deps.priorityRenderer or priorityRenderer end

	local weather = deps.patina or patina

	local function clear()
		for _, layer in ipairs(state.layers or {}) do
			if state.renderer then pcall(state.renderer.remove, state.renderer, layer.object) end
			if layer.batch.release then pcall(layer.batch.release, layer.batch) end
		end
		state.world, state.layers, state.renderer, state.failed, state.count = nil, nil, nil, nil, 0
	end

	--- Retire les décalques et rend aux planches leurs pixels d'origine.
	function api:restore()
		clear()
		weather.restore()
	end

	local function layer(batch)
		local graphics = (deps.love or love).graphics
		return { batch = batch, object = { draw = function()
			local shader = graphics.getShader()
			if shader then graphics.setShader() end
			graphics.setColor(255, 255, 255, 255)
			graphics.draw(batch, 0, 0)
			if shader then graphics.setShader(shader) end
		end } }
	end

	local function newBatch(texture, size)
		return (deps.love or love).graphics.newSpriteBatch(texture, math.max(1, size), 'static')
	end

	local function bake(list)
		local quads = (deps.quadLoader or quadLoader).allQuads
		local sheet = quads.ds_tuft_1
		if not sheet then error('planche ds_decay absente', 0) end
		local batch = newBatch(sheet.texture, #list)
		-- SpriteBatch:setColor lit 0-1 (seul love.graphics.setColor est en 0-255), et un
		-- setColor() sans argument couperait les couleurs de TOUT le lot : on n'en appelle pas.
		for _, d in ipairs(list) do
			local size = decay.FAMILIES[d.family]
			batch:setColor(1, 1, 1, math.min(1, d.alpha * (decay.ALPHA[d.family] or 1))) -- 0-1
			batch:add(quads['ds_' .. d.family .. '_' .. d.variant].quad, d.x, d.y, d.angle, 1, 1,
				size[2] / 2, size[3] / 2)
		end
		return layer(batch)
	end

	--- Débris pris dans la planche du jeu. nil s'il n'y en a aucun de connu.
	local function scatter(list)
		local quads = (deps.quadLoader or quadLoader).allQuads
		local batch, texture
		for _, d in ipairs(list) do
			local quad = quads[d.quad]
			if quad and quad.quad and (texture == nil or quad.texture == texture) then
				if not batch then texture, batch = quad.texture, newBatch(quad.texture, #list) end
				batch:add(quad.quad, d.x, d.y, d.angle, 1, 1,
					(tonumber(quad.w) or 0) / 2, (tonumber(quad.h) or 0) / 2)
			end
		end
		return batch and layer(batch)
	end

	--- À chaque image en mode zombie : cuit la carte une fois, puis garde les couches posées
	-- (world:reset peut vider le priorityRenderer). Une panne est notée une fois, sans reprise.
	function api:apply(world)
		if world ~= state.world then
			clear()
			state.world = world
			-- les planches d'abord : les débris sont pris dans les images usées
			if world and world.getFloorTileGrid then
				local ok, err = pcall(weather.apply, { love = deps.love,
					quads = deps.quadLoader and deps.quadLoader.allQuads })
				if not ok then log.write('[patine] ' .. tostring(err)) end
			end
		end
		if state.failed or not (world and world.getFloorTileGrid) then return false end
		local target = renderer()
		if not (target and target.add and target.remove) then return false end
		local ok, err = pcall(function()
			if not state.layers then
				local map, why = decay.readWorld(world, deps.floors or floors)
				if not map then error(why, 0) end
				local ground, walls = decay.plan(map)
				map.props = decay.props(world, (deps.quadLoader or quadLoader).allQuads)
				local stains, debris = decay.litter(map)
				for _, d in ipairs(stains) do ground[#ground + 1] = d end
				state.count = #ground + #walls + #debris
				local layers = { bake(ground), bake(walls) }
				layers[1].priority = decay.FLOOR_PRIORITY
				layers[2].priority = decay.WALL_PRIORITY
				local extra = scatter(debris)
				if extra then
					extra.priority = decay.DEBRIS_PRIORITY
					layers[3] = extra
				end
				state.layers = layers
				state.renderer = target
				log.write('[abandon] ' .. #ground .. ' décalques au sol, ' .. #walls .. ' sur les murs, '
					.. #debris .. ' débris')
			end
			for _, layer in ipairs(state.layers) do
				if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[layer.object] == nil then
					target:add(layer.object, layer.priority)
				end
			end
			state.renderer = target
		end)
		if not ok then
			clear()
			state.world, state.failed = world, tostring(err)
			log.write('[abandon] décalques impossibles : ' .. tostring(err))
		end
		return ok
	end

	function api:getState() return state end

	return api
end

return decay
