-- DEAD SIGNAL — carte d'ensemble « vue du ciel ».
--
-- Sur toutes les cartes avec le mutator Mini-carte, et en Ravitaillement éloigné même sans lui.
--
-- La touche marquée M ouvre la carte entière, dézoomée ; le survol éclaire un quartier, un clic
-- choisit une cache (1 à 3 points selon sa valeur, carré creux si l'arme est prise), un clic droit
-- annule. Un clic ailleurs pose un repère. Des flèches au sol mènent alors à la cache ou au repère
-- par le chemin praticable. Sur ANTIDOTE, M reste au plan du guide : J, et l'étage de Sean seul.
--
-- Secret des missions : sols, murs, meubles, Sean, ennemis en vie (tous pareils) et l'objectif que
-- le mod affiche déjà (base). Rien des objectifs, cibles, objets ou sorties du jeu.
--
-- L'image de la carte est peinte à partir des grilles de la partie (sols, murs, obstacles), jamais
-- à partir d'images du jeu, par tranches de quelques milliers de cases par image : aucune saccade.
--
-- API du jeu, relevée dans _reference/api_dump :
--   main.lua : keypressed transmet le SCANCODE à inputService:handleKeyPress (la touche marquée M
--     en AZERTY a le scancode « ; ») ; mousepressed transmet handleMouseClick(bouton, x, y) ;
--   engine/input_service.lua : addHandler(gestionnaire, profondeur), le plus profond d'abord ; rendre
--     true arrête l'événement (game.mainInputHandler, profondeur 1, ne tire donc pas) ;
--   engine/key_binding.lua : assignedKeys[touche] = commande (« fire », « aim », « melee ») ;
--   engine/tilegrid.lua : getSize, getTileSize, getTileIndex, worldToGrid, tiles[i].id / .wallID
--     / .roofObstructed (comme scripts/decay.lua) ; world.lua : getPathfindingGrid ;
--   engine/camera.lua : x, y, scaleX, set / unset ; priorityRenderer:add ; layerRenderer:addLayer ;
--   gui/hud/hud_key_prompt.lua : les touches sont annoncées avec l'invite du jeu (comme
--     barricade.lua). L'interface du jeu se dessine SOUS les couches : le voile de la carte laisse
--     donc leur rectangle à découvert.
-- Toute panne retire la carte jusqu'à la partie suivante, sans rien toucher d'autre.
local cache_map = {}

local world_layer = require('scripts/world_layer')
local config = require('scripts/config')
local log = require('scripts/log')
local hud_overlay = require('scripts/hud_overlay')
local global_mode = require('scripts/global_mode')
local antidote = require('scripts/antidote')
local minimap = require('scripts/minimap')
local scavenge = require('scripts/scavenge')
local turrets = require('scripts/turrets')
local key_prompts = require('scripts/key_prompts')
local mod_keys = require('scripts/mod_keys')
local places = require('scripts/places')

cache_map.LAYER_PRIORITY = 100003      -- au-dessus de la mini-carte et de la carte d'ANTIDOTE
cache_map.INPUT_DEPTH = 388            -- avant le drone (200) et le jeu (1) ; refusée en vol
cache_map.MARK_OFFSET = 30.66          -- sur le noir et la visière : flèches et noms entiers
cache_map.KEYS = { 'm', 'j', 'k' }     -- la première lettre dont la touche est libre
cache_map.ANTIDOTE_KEYS = { 'j', 'k' } -- M est la carte du guide (scripts/guide_hud.lua)
cache_map.POINT_TIME = 2               -- secondes d'anneau au repère atteint
cache_map.PAINT_PER_FRAME = 6000       -- cases peintes par image
cache_map.ROUTE_PER_FRAME = 3000       -- cases parcourues par image
cache_map.PIXELS_PER_METER = 32
cache_map.ARRIVE = 96                  -- px monde
cache_map.TRAIL_FROM, cache_map.TRAIL_TO, cache_map.TRAIL_STEP = 40, 320, 40 -- px monde
cache_map.ARROW = 'move_direction_indicator' -- la flèche d'objectif du jeu
cache_map.HIT = 24                     -- px écran à 1080p
cache_map.SPOT = 100                   -- rayon éclairé au survol, à 1080p
cache_map.BLOCKED_KEYS = { fire = true, aim = true, melee = true }
cache_map.HINT_TIME = 8                -- secondes d'affichage de « M : carte des caches »

local state, layer

local function dlog(msg) log.write('[carte] ' .. tostring(msg)) end

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and value then return value end
	end
	return default
end

local function now() return love.timer.getTime() end

-- ---------------------------------------------------------------------------
-- Les invites de touches du jeu (HUDKeyPrompt)
-- ---------------------------------------------------------------------------

local prompts = key_prompts.new('carte')

local function mouseName(button)
	local ok, name = pcall(function() return keyBinding:getShortKeyDisplay(button) end)
	if ok and type(name) == 'string' and name ~= '' and name ~= 'N/A' then return name end
	return button == 1 and 'LMB' or 'RMB'
end

--- La touche affichée : celle d'Options > Commandes, sinon celle trouvée libre au départ.
local function keyLabel()
	local bound = mod_keys.bound('cacheMap')
	return bound and mod_keys.name(bound) or state.label
end

--- @param mode 'map' (carte ouverte), 'hint' (annonce en jeu) ou nil
local function showPrompts(mode)
	state.promptMode = mode
	if mode == 'map' then
		prompts:show({ { screen = 'left', rows = {
			{ keyLabel(), tr('ds_map_close', 'Close') },
			{ mouseName(1), state.hasCaches and tr('ds_map_choose', 'Choose a cache or a point')
				or tr('ds_map_point', 'Choose a point') },
			{ mouseName(2), tr('ds_map_cancel', 'Cancel') },
		} } })
	elseif mode == 'hint' then
		prompts:show({ { screen = 'bottom', rows = {
			{ keyLabel(), tr('ds_map_hint', 'Overview map') },
		} } })
	else
		prompts:show({})
	end
end

--- Le voile, en laissant à découvert la rangée d'invites (dessinées par le jeu, en dessous).
function cache_map.veil(sw, sh, holes)
	if #holes == 0 then return { { 0, 0, sw, sh } } end
	local top, bottom = holes[1].y, holes[1].y + holes[1].h
	local list, x = { { 0, 0, sw, top }, { 0, bottom, sw, sh - bottom } }, 0
	for _, hole in ipairs(holes) do
		list[#list + 1] = { x, top, hole.x - x, bottom - top }
		x = hole.x + hole.w
	end
	list[#list + 1] = { x, top, sw - x, bottom - top }
	return list
end

--- Le rectangle qui entoure les invites de la carte.
local function holes()
	local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
	for _, entry in ipairs(state.promptMode == 'map' and prompts.blocks[1] or {}) do
		local e = entry.element
		local ok, x, y = pcall(e.getPos, e, true)
		if ok and x and e.w and e.h then
			x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x + e.w), math.max(y1, y + e.h)
		end
	end
	if x1 < x0 then return {} end
	return { { x = x0, y = y0, w = x1 - x0, h = y1 - y0 } }
end

local function fail(where, err)
	pcall(prompts.clear, prompts)
	log.noteError('carte des caches, ' .. where .. ' : ' .. tostring(err))
	if state then
		state.broken, state.open = true, false
	end
end

-- ---------------------------------------------------------------------------
-- Logique pure
-- ---------------------------------------------------------------------------

--- Teinte d'une case (0-255). Volontairement plate : la carte doit se lire d'un coup d'œil.
function cache_map.shade(surface, indoor, wall, blocked, empty)
	if wall then return 158, 164, 154 end
	if empty then return 6, 8, 8 end
	local v
	if indoor then v = 34
	elseif surface == 'asphalt' then v = 70
	elseif surface == 'concrete' or surface == 'tile' then v = 84
	else v = 48 end -- terre, herbe
	if blocked then v = v + 26 end
	return v, v + 4, v + 2
end

--- Place du rectangle de cases { x0, y0, x1, y1 } (à partir de 1) sur l'écran.
-- @return px par case, abscisse et ordonnée à l'écran du coin de la grille
function cache_map.layout(sw, sh, box)
	local w, h = box.x1 - box.x0 + 1, box.y1 - box.y0 + 1
	local s = math.min(sw * 0.96 / w, sh * 0.9 / h)
	return s, (sw - w * s) / 2 - (box.x0 - 1) * s, (sh * 0.96 - h * s) / 2 - (box.y0 - 1) * s
end

--- Le point { x, y } le plus proche à moins de `radius`, ou nil.
function cache_map.hit(points, x, y, radius)
	local best, bestGap = nil, radius * radius
	for i, p in ipairs(points) do
		local gap = (p.x - x) ^ 2 + (p.y - y) ^ 2
		if gap <= bestGap then best, bestGap = i, gap end
	end
	return best
end

local NEIGHBOURS = {
	{ 1, 0, 10, 1 }, { -1, 0, 10, 1 }, { 0, 1, 10, 1 }, { 0, -1, 10, 1 },
	{ 1, 1, 14, 1.414 }, { 1, -1, 14, 1.414 }, { -1, 1, 14, 1.414 }, { -1, -1, 14, 1.414 },
}

--- Parcours des distances depuis une case, repris d'image en image (files par coût). Une case
-- qui touche un mur coûte plus : le chemin passe au milieu des rues et des portes.
-- @param open(gx, gy) vrai si la case se traverse à pied
function cache_map.newRoute(open, stride, gx, gy)
	local route = { open = open, stride = stride, cost = {}, len = {}, done = {}, buckets = {},
		current = 0, pending = 0 }
	local function seed(x, y)
		if not open(x, y) then return end
		local i = y * stride + x
		route.cost[i], route.len[i] = 0, 0
		route.buckets[0] = route.buckets[0] or {}
		route.buckets[0][#route.buckets[0] + 1] = i
		route.pending = route.pending + 1
	end
	seed(gx, gy)
	-- La case elle-même est encombrée (boîtes, corps) : on part des voisines.
	if route.pending == 0 then
		for dx = -2, 2 do
			for dy = -2, 2 do seed(gx + dx, gy + dy) end
		end
	end
	return route
end

--- Avance d'au plus `budget` cases. @return vrai quand tout est parcouru
function cache_map.stepRoute(route, budget)
	local open, stride, cost, len, done, buckets = route.open, route.stride, route.cost, route.len,
		route.done, route.buckets
	while route.pending > 0 and budget > 0 do
		local bucket = buckets[route.current]
		if not bucket or #bucket == 0 then
			buckets[route.current] = nil
			route.current = route.current + 1
		else
			local i = bucket[#bucket]
			bucket[#bucket] = nil
			route.pending = route.pending - 1
			if not done[i] and cost[i] == route.current then
				done[i] = true
				budget = budget - 1
				local x = i % stride
				local y = (i - x) / stride
				for n = 1, 8 do
					local d = NEIGHBOURS[n]
					local nx, ny = x + d[1], y + d[2]
					local j = ny * stride + nx
					-- Pas de coin coupé en diagonale.
					if not done[j] and open(nx, ny) and (n <= 4 or (open(nx, y) and open(x, ny))) then
						local tight = not (open(nx + 1, ny) and open(nx - 1, ny) and open(nx, ny + 1)
							and open(nx, ny - 1))
						local c = route.current + d[3] + (tight and 12 or 0)
						if not cost[j] or c < cost[j] then
							cost[j], len[j] = c, len[i] + d[4]
							buckets[c] = buckets[c] or {}
							buckets[c][#buckets[c] + 1] = j
							route.pending = route.pending + 1
						end
					end
				end
			end
		end
	end
	return route.pending == 0
end

--- La case parcourue la plus proche de (gx, gy) : son rang, ou nil.
function cache_map.entry(route, gx, gy)
	for r = 0, 3 do
		local best, bestCost = nil, math.huge
		for dx = -r, r do
			for dy = -r, r do
				local i = (gy + dy) * route.stride + gx + dx
				if route.cost[i] and route.cost[i] < bestCost then best, bestCost = i, route.cost[i] end
			end
		end
		if best then return best end
	end
end

--- Le chemin de (gx, gy) jusqu'au départ du parcours : liste de rangs de cases.
function cache_map.path(route, gx, gy, limit)
	local i = cache_map.entry(route, gx, gy)
	if not i then return nil end
	local stride, cost = route.stride, route.cost
	local list = { i }
	while cost[i] > 0 and #list < (limit or 4000) do
		local x = i % stride
		local y = (i - x) / stride
		local best, bestCost = nil, cost[i]
		for n = 1, 8 do
			local d = NEIGHBOURS[n]
			local nx, ny = x + d[1], y + d[2]
			local j = ny * stride + nx
			if cost[j] and cost[j] < bestCost and (n <= 4 or (route.open(nx, y) and route.open(x, ny))) then
				best, bestCost = j, cost[j]
			end
		end
		if not best then break end
		i = best
		list[#list + 1] = i
	end
	return list
end

--- Des flèches le long d'une ligne brisée : { x, y, angle, rang }, une tous les `step` px.
-- @param points { x1, y1, x2, y2, ... }
function cache_map.arrows(points, from, to, step)
	local list, travelled, nextAt = {}, 0, from
	for i = 1, #points - 3, 2 do
		local x, y, dx, dy = points[i], points[i + 1], points[i + 2] - points[i], points[i + 3] - points[i + 1]
		local length = math.sqrt(dx * dx + dy * dy)
		while length > 0 and nextAt <= travelled + length and nextAt <= to do
			local t = (nextAt - travelled) / length
			list[#list + 1] = { x = x + dx * t, y = y + dy * t, angle = math.atan2(dy, dx) }
			nextAt = nextAt + step
		end
		travelled = travelled + length
		if nextAt > to then break end
	end
	return list
end

-- ---------------------------------------------------------------------------
-- La partie
-- ---------------------------------------------------------------------------

local function player()
	return getPlayerActor and getPlayerActor() or nil
end

local function cutscenePlaying()
	local ok, playing = pcall(function() return cutscene.state:getCutscene() end)
	return ok and playing and true or false
end

--- Sean est-il aux commandes ? Ni mort, ni à la caméra (drone compris), ni en scène.
local function inControl()
	local owner, p = state.owner, player()
	if not p or owner.playerDead or owner.sheltered or p.dead or cutscenePlaying() then return false end
	if p.getState then
		local current = p:getState()
		local id = current and current.id
		if id == 'player_viewing_camera' or id == 'player_dummy' or id == 'player_game_over' then
			return false
		end
	end
	if dialogueHandler and dialogueHandler.isActive and dialogueHandler:isActive() then return false end
	return true
end

--- Une image de jeu récente : ni pause, ni menu.
local function live()
	return state ~= nil and not state.broken and now() - state.seen < 0.25 and not game.hudHidden
end

--- Scancode de la touche marquée d'une des lettres de cache_map.KEYS, libre dans le jeu.
function cache_map.findKey(letters)
	for _, letter in ipairs(letters or cache_map.KEYS) do
		local ok, code = pcall(love.keyboard.getScancodeFromKey, letter)
		code = ok and code and code ~= 'unknown' and code or letter
		local taken = keyBinding and keyBinding.assignedKeys and keyBinding.assignedKeys[code]
		if not taken then
			local okName, name = pcall(love.keyboard.getKeyFromScancode, code)
			return code, string.upper(okName and name and name ~= 'unknown' and name or letter)
		end
	end
end

local function spots()
	return state.owner.scavenge and state.owner.scavenge.spots or {}
end

--- ANTIDOTE : les étages sont côte à côte sur la même carte. Celui de Sean, en cases.
local function storey(px, py)
	local ok, data = pcall(require, 'scripts/antidote_data')
	local tile = state.grid.tile
	for i, r in ipairs(ok and data.floors and data.floors.levels or {}) do
		if px >= r.x0 and px < r.x1 and py >= r.y0 and py < r.y1 then
			return i, { x0 = math.floor(r.x0 / tile) + 1, y0 = math.floor(r.y0 / tile) + 1,
				x1 = math.ceil(r.x1 / tile), y1 = math.ceil(r.y1 / tile) }
		end
	end
end

local function within(x, y)
	local box, tile = state.box, state.grid.tile
	return box ~= nil and x >= (box.x0 - 1) * tile and x < box.x1 * tile
		and y >= (box.y0 - 1) * tile and y < box.y1 * tile
end

--- La grille de la partie, lue une fois. nil tant que le monde n'est pas prêt.
local function readGrid(world)
	local grid = world and world.getFloorTileGrid and world:getFloorTileGrid()
	local walk = world and world.getPathfindingGrid and world:getPathfindingGrid()
	if not (grid and grid.tiles and walk) then return nil end
	local width, height = grid:getSize()
	local stride = grid:getTileIndex(1, 2) - grid:getTileIndex(1, 1)
	return { grid = grid, walk = walk, tiles = grid.tiles, stride = stride,
		width = math.min(width, stride - 1), height = height, tile = (grid:getTileSize()) }
end

--- Vrai si la case se traverse à pied : ni mur, ni meuble, ni porte verrouillée ou de garage.
local function opener(g)
	local doors = scavenge.lockedDoors(game.worldObject.objects)
	local blocked = scavenge.blocker(doors, config.scavenge.doorRadius)
	local walk, stride, width, height, tile = g.walk, g.stride, g.width, g.height, g.tile
	return function(x, y)
		if x < 1 or y < 1 or x > width or y > height then return false end
		local s = tonumber(walk[y * stride + x])
		if s == 0 or s == 1 then return true end
		if s == 3 then return not blocked((x - 0.5) * tile, (y - 0.5) * tile, s) end
		return false
	end
end

--- Une tranche de l'image de la carte : un pixel par case.
function cache_map.paintStep(paint, g, floorTypes, budget)
	local data, width = paint.data, g.width
	local last = math.min(width * g.height, paint.at + budget)
	local surfaces = paint.surfaces
	for n = paint.at, last - 1 do
		local x, y = n % width + 1, math.floor(n / width) + 1
		local index = y * g.stride + x
		local cell = g.tiles[g.grid:getTileIndex(x, y)]
		local id = tonumber(cell.id)
		local surface = surfaces[id]
		if surface == nil then
			local floor = floorTypes and floorTypes.registeredByID and floorTypes.registeredByID[id]
			surface = floor and floor.surfaceType or false
			surfaces[id] = surface
		end
		local wall = tonumber(cell.wallID) ~= 0
		local empty = id == 0
		local clip = paint.clip
		if clip and (x < clip.x0 or x > clip.x1 or y < clip.y0 or y > clip.y1) then wall, empty = false, true end
		local s = tonumber(g.walk[index])
		local r, gr, b = cache_map.shade(surface, cell.roofObstructed == true or cell.roofObstructed == 1,
			wall, s ~= 0 and s ~= 1 and s ~= 3, empty)
		data:setPixel(x - 1, y - 1, r / 255, gr / 255, b / 255, 1) -- 0-1 : voir minimap.lua
		if wall or not empty then
			local box = paint.box
			box.x0, box.y0 = math.min(box.x0, x), math.min(box.y0, y)
			box.x1, box.y1 = math.max(box.x1, x), math.max(box.y1, y)
		end
	end
	paint.at = last
	return last >= width * g.height
end

local function paintMap()
	local g = state.grid
	if not state.paint then
		state.paint = { at = 0, surfaces = {}, data = love.image.newImageData(g.width, g.height),
			clip = state.clip,
			box = { x0 = math.huge, y0 = math.huge, x1 = -math.huge, y1 = -math.huge } }
	end
	if cache_map.paintStep(state.paint, g, floors, cache_map.PAINT_PER_FRAME) then
		state.image = love.graphics.newImage(state.paint.data)
		state.image:setFilter('nearest', 'nearest')
		local box = state.paint.box
		if box.x1 < box.x0 then box = { x0 = 1, y0 = 1, x1 = g.width, y1 = g.height } end
		state.box, state.paint = state.clip or box, nil
		dlog('carte peinte : ' .. g.width .. ' x ' .. g.height .. ' cases')
	end
end

local function cellOf(x, y)
	return state.grid.grid:worldToGrid(x, y)
end

local function routeFrom(x, y)
	local gx, gy = cellOf(x, y)
	return cache_map.newRoute(opener(state.grid), state.grid.stride, gx, gy)
end

local function refreshFull(full)
	for i, spot in ipairs(spots()) do full[i] = scavenge.full(spot) end
end

local function open()
	if not inControl() or not state.grid then return false end
	local px, py = player():getCenter()
	state.open, state.hover = true, nil
	state.health = player().getHealth and player():getHealth() or nil
	refreshFull(state.full)
	state.from = routeFrom(px, py) -- distances à pied, pour le survol
	state.hintUntil = 0
	showPrompts('map')
	return true
end

local function close()
	state.open, state.hover, state.from = false, nil, nil
	showPrompts(nil)
end

local function cancel()
	state.target, state.point, state.route, state.trail, state.meters = nil, nil, nil, nil, nil
	state.arrived, state.arrivedAt = false, nil
end

local function goal()
	if state.target then return spots()[state.target] end
	return state.point
end

local function choose(index)
	if state.target == index then return cancel() end
	if not state.full[index] then return end
	cancel()
	state.target = index
	local spot = spots()[index]
	state.route = routeFrom(spot.x, spot.y)
	dlog('cache choisie : ' .. index)
end

--- Un repère libre, en px monde.
local function choosePoint(x, y)
	if not within(x, y) then return end
	cancel()
	state.point = { x = x, y = y }
	state.route = routeFrom(x, y)
end

--- Ligne brisée lissée (px monde) depuis Sean jusqu'à la cache choisie.
local function trailPoints(px, py, spot)
	local route = state.route
	local gx, gy = cellOf(px, py)
	local cells = cache_map.path(route, gx, gy)
	if not cells then return nil end
	local tile, stride = state.grid.tile, route.stride
	local points = { px, py }
	for i = 3, math.min(#cells, 40), 2 do
		local x, y, n = 0, 0, 0
		for k = math.max(1, i - 2), math.min(#cells, i + 2) do
			local cx = cells[k] % stride
			x, y, n = x + (cx - 0.5) * tile, y + ((cells[k] - cx) / stride - 0.5) * tile, n + 1
		end
		points[#points + 1], points[#points + 2] = x / n, y / n
	end
	if #cells <= 40 then points[#points + 1], points[#points + 2] = spot.x, spot.y end
	return points, route.len[cells[1]]
end

local function follow()
	local spot = goal()
	if not spot or (state.target and not scavenge.full(spot)) then
		if spot then state.full[state.target] = false end
		return cancel()
	end
	local px, py = player():getCenter()
	local straight = math.sqrt((spot.x - px) ^ 2 + (spot.y - py) ^ 2)
	state.arrived = straight <= cache_map.ARRIVE
	if state.point and state.arrived then
		state.arrivedAt = state.arrivedAt or now()
		if now() - state.arrivedAt >= cache_map.POINT_TIME then return cancel() end
	end
	state.meters = math.floor(straight / cache_map.PIXELS_PER_METER + 0.5)
	state.trail, state.walked = nil, false
	if state.arrived or not state.routeDone then return end
	local points, length = trailPoints(px, py, spot)
	-- Sans chemin praticable connu (porte verrouillée...) : à vol d'oiseau.
	if not points then points = { px, py, spot.x, spot.y }
	else
		state.walked = true
		state.meters = math.floor(length * state.grid.tile / cache_map.PIXELS_PER_METER + 0.5)
	end
	state.trail = cache_map.arrows(points, cache_map.TRAIL_FROM,
		math.min(cache_map.TRAIL_TO, straight + 200), cache_map.TRAIL_STEP)
end

-- ---------------------------------------------------------------------------
-- Touches et souris
-- ---------------------------------------------------------------------------

local function guarded(where, fallback, f, ...)
	local ok, result = pcall(f, ...)
	if ok then return result end
	fail(where, result)
	return fallback
end

function cache_map.keyPress(key)
	if not live() then return false end
	return guarded('touche', false, function()
		if mod_keys.matches('cacheMap', key, state.key) then
			if state.open then close() return true end
			return open()
		end
		if not state.open then return false end
		if key == 'escape' then close() return true end
		local command = keyBinding and keyBinding.assignedKeys and keyBinding.assignedKeys[key]
		return cache_map.BLOCKED_KEYS[command] == true
	end)
end

--- Carte ouverte : le clic est pour elle, Sean ne tire pas.
function cache_map.mouseClick(button, x, y)
	-- Plan attribué à un bouton de souris dans les Options.
	if state and mod_keys.bound('cacheMap') == button then return cache_map.keyPress(button) end
	if not live() or not state.open then return false end
	return guarded('clic', true, function()
		if button == 2 then
			if goal() then cancel() else close() end
		elseif button == 1 and state.screen then
			local reach = cache_map.HIT * state.unit
			local i = cache_map.hit(state.screen, x, y, reach)
			local view = state.view
			if i then
				choose(i)
			elseif view then
				local tile = state.grid.tile
				local wx, wy = (x - view.ox) / view.s * tile, (y - view.oy) / view.s * tile
				local p = state.point
				if p and math.sqrt((p.x - wx) ^ 2 + (p.y - wy) ^ 2) / tile * view.s <= reach then cancel()
				else choosePoint(wx, wy) end
			end
		end
		return true
	end)
end

cache_map.handler = {
	handleKeyPress = function(_, key) return cache_map.keyPress(key) end,
	handleKeyRelease = function() return false end,
	handleMouseClick = function(_, button, x, y) return cache_map.mouseClick(button, x, y) end,
	handleMouseWheel = function() return live() and state.open or false end,
}

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

local function ink(g, c, a) g.setColor(c[1], c[2], c[3], a or 255) end

local function write(g, font, text, x, y, c)
	g.setFont(font)
	ink(g, hud_overlay.COLORS.outline, 235)
	for dx = -2, 2, 2 do
		for dy = -2, 2, 2 do
			if dx ~= 0 or dy ~= 0 then g.print(text, x + dx, y + dy) end
		end
	end
	ink(g, c)
	g.print(text, x, y)
end

--- Une cache : carré plein, 1 à 3 points selon sa valeur ; creux et terne une fois l'arme prise.
local function crate(g, x, y, tier, u, full, c)
	local r = 6 * u
	ink(g, hud_overlay.COLORS.outline)
	g.rectangle('fill', x - r - 2 * u, y - r - 2 * u, 2 * r + 4 * u, 2 * r + 4 * u)
	if not full then
		ink(g, hud_overlay.COLORS.dim, 200)
		g.setLineWidth(1.5 * u)
		g.rectangle('line', x - r + u, y - r + u, 2 * r - 2 * u, 2 * r - 2 * u)
		return
	end
	ink(g, c)
	g.rectangle('fill', x - r, y - r, 2 * r, 2 * r)
	for i = 1, tier do
		local px = x + (i - (tier + 1) / 2) * 7 * u
		ink(g, hud_overlay.COLORS.outline)
		g.rectangle('fill', px - 3 * u, y - r - 9 * u, 6 * u, 6 * u)
		ink(g, c)
		g.rectangle('fill', px - 2 * u, y - r - 8 * u, 4 * u, 4 * u)
	end
end

local function ring(g, x, y, r, width, c, a)
	ink(g, c, a)
	g.setLineWidth(width)
	g.circle('line', x, y, r, 40)
end

--- Le quartier survolé, à pleine clarté : un disque qui reprend l'image de la carte.
local function spotlight(g, x, y, radius, ox, oy, s, tint)
	if not state.disc then
		local vertices, map = minimap.disc(48, 0.6)
		state.unitDisc, state.discVertices = {}, vertices
		for i, v in ipairs(vertices) do state.unitDisc[i] = { v[1], v[2] } end
		state.disc = g.newMesh(vertices, 'triangles', 'stream')
		state.disc:setVertexMap(map)
		state.disc:setTexture(state.image)
	end
	local w, h = state.grid.width, state.grid.height
	for i, v in ipairs(state.discVertices) do
		v[1], v[2] = state.unitDisc[i][1] * radius, state.unitDisc[i][2] * radius
		v[3] = (x + v[1] - ox) / s / w
		v[4] = (y + v[2] - oy) / s / h
	end
	state.disc:setVertices(state.discVertices)
	g.setColor(tint[1], tint[2], tint[3], 255)
	g.draw(state.disc, x, y)
end

local function meters(route, spot)
	if not route or not spot then return nil end
	local i = cache_map.entry(route, cellOf(spot.x, spot.y))
	return i and math.floor(route.len[i] * state.grid.tile / cache_map.PIXELS_PER_METER + 0.5) or nil
end

local function drawMap(g)
	local sw, sh = g.getWidth(), g.getHeight()
	local u = sh / 1080
	local colors = hud_overlay.COLORS
	local night = state.owner.darknessApplied
	local tint = night and { 186, 255, 206 } or { 232, 240, 240 }
	g.setColor(5, 8, 8, 236)
	for _, r in ipairs(cache_map.veil(sw, sh, holes())) do g.rectangle('fill', r[1], r[2], r[3], r[4]) end
	if not state.image then return end
	local tile = state.grid.tile
	local s, ox, oy = cache_map.layout(sw, sh, state.box)
	state.view = { s = s, ox = ox, oy = oy }
	-- Grande carte : sous un pixel par case, les murs d'une case disparaîtraient.
	if state.image.setFilter then
		local filter = s < 1 and 'linear' or 'nearest'
		state.image:setFilter(filter, filter)
	end
	local function at(x, y) return ox + x / tile * s, oy + y / tile * s end
	g.setColor(tint[1] * 0.72, tint[2] * 0.72, tint[3] * 0.72, 255)
	g.draw(state.image, ox, oy, 0, s, s)

	state.screen, state.unit = {}, u
	-- Carte à quartiers : chaque lieu et sa spécialité.
	local map = places.of(state.owner.currentMapID)
	if map and state.hasCaches then
		local small = fonts.get('pixellari18')
		for _, place in ipairs(map.list) do
			local x, y = at(place.x, place.y)
			local name, what = places.name(place), places.specialty(place)
			write(g, small, name, math.floor(x - small:getWidth(name) / 2), math.floor(y - 18 * u), colors.accent)
			write(g, small, what, math.floor(x - small:getWidth(what) / 2), math.floor(y + 2 * u), colors.text)
		end
	end
	for i, spot in ipairs(spots()) do
		local x, y = at(spot.x, spot.y)
		state.screen[i] = { x = x, y = y }
	end
	local mx, my = love.mouse.getPosition()
	state.hover = cache_map.hit(state.screen, mx, my, cache_map.HIT * u)
	if state.hover then
		local p = state.screen[state.hover]
		spotlight(g, p.x, p.y, cache_map.SPOT * u, ox, oy, s, tint)
		ring(g, p.x, p.y, cache_map.SPOT * u, u, colors.accent, 90)
	end

	local p = player()
	local enemies = state.enemies
	for i = 1, #enemies, 2 do
		if within(enemies[i], enemies[i + 1]) then
			local x, y = at(enemies[i], enemies[i + 1])
			ink(g, minimap.COLORS.enemy)
			g.circle('fill', x, y, 3 * u, 10)
		end
	end
	local bx, by = turrets.basePosition()
	if bx then
		bx, by = at(bx, by)
		ink(g, colors.text)
		g.setLineWidth(2 * u)
		g.rectangle('line', bx - 7 * u, by - 7 * u, 14 * u, 14 * u)
		-- les quatre portes en traits, l'émetteur au centre
		ink(g, colors.accent)
		g.setLineWidth(3 * u)
		g.line(bx - 3 * u, by - 7 * u, bx + 3 * u, by - 7 * u)
		g.line(bx - 3 * u, by + 7 * u, bx + 3 * u, by + 7 * u)
		g.line(bx - 7 * u, by - 3 * u, bx - 7 * u, by + 3 * u)
		g.line(bx + 7 * u, by - 3 * u, bx + 7 * u, by + 3 * u)
		ink(g, colors.text)
		g.circle('fill', bx, by, 2.5 * u, 10)
	end
	local objective = minimap.marks and minimap.marks.objective
	if objective and within(objective.x, objective.y) then
		local x, y = at(objective.x, objective.y)
		ink(g, colors.accent)
		g.setLineWidth(2 * u)
		g.polygon('line', x, y - 8 * u, x + 8 * u, y, x, y + 8 * u, x - 8 * u, y)
	end
	for i, spot in ipairs(spots()) do
		local q = state.screen[i]
		local lit = i == state.hover or i == state.target
		crate(g, q.x, q.y, spot.tier, u, state.full[i], lit and colors.accent or colors.text)
	end
	if state.target and state.screen[state.target] then
		local q = state.screen[state.target]
		ring(g, q.x, q.y - 2 * u, 20 * u, 3 * u, colors.accent, 255)
	elseif state.point then
		local x, y = at(state.point.x, state.point.y)
		ring(g, x, y, 11 * u, 3 * u, colors.accent, 255)
		ink(g, colors.accent)
		g.circle('fill', x, y, 3 * u, 8)
	end
	local px, py = at(p:getCenter())
	ink(g, colors.outline)
	g.circle('fill', px, py, 8 * u, 16)
	ink(g, colors.accent)
	g.circle('fill', px, py, 6 * u, 16)

	local font = fonts.get('pixellari24')
	local shown = state.hover or state.target
	if shown and state.full[shown] then
		local n = state.fromDone and meters(state.from, spots()[shown])
		if n then
			local q = state.screen[shown]
			local text = n .. ' m'
			write(g, font, text, q.x - font:getWidth(text) / 2, q.y + 24 * u, colors.accent)
		end
	end
	-- Le curseur : celui du jeu est sous la carte.
	ink(g, colors.outline)
	g.setLineWidth(5 * u)
	g.line(mx - 10 * u, my, mx + 10 * u, my)
	g.line(mx, my - 10 * u, mx, my + 10 * u)
	ink(g, colors.accent)
	g.setLineWidth(2 * u)
	g.line(mx - 9 * u, my, mx + 9 * u, my)
	g.line(mx, my - 9 * u, mx, my + 9 * u)
end

--- La distance, au bout des flèches (ou sous la cache atteinte).
local function drawMeters(g)
	if not goal() or not state.meters or state.arrived then return end
	local last = state.trail and state.trail[#state.trail]
	if not last then return end
	local zoom = camera and camera.scaleX or 1
	local x = (last.x + math.cos(last.angle) * 22 - camera.x) * zoom
	local y = (last.y + math.sin(last.angle) * 22 - camera.y) * zoom
	local font = fonts.get('pixellari18')
	local text = state.meters .. ' m'
	write(g, font, text, math.floor(x - font:getWidth(text) / 2), math.floor(y - font:getHeight() / 2),
		hud_overlay.COLORS.accent)
end

local function drawScreen()
	if not live() or cutscenePlaying() then return end
	local g = love.graphics
	local font, width = g.getFont and g.getFont(), g.getLineWidth()
	g.setBlendMode('alpha', 'alphamultiply')
	if state.open then drawMap(g) else drawMeters(g) end
	g.setLineWidth(width)
	g.setColor(255, 255, 255, 255)
	if font then g.setFont(font) end
end

local function drawArrows(g)
	local c = hud_overlay.COLORS
	local spot = goal()
	if not spot then return end
	local pulse = 0.5 + 0.5 * math.sin(now() * 4)
	if state.arrived then
		ring(g, spot.x, spot.y, 26 + 3 * pulse, 2, c.accent, 230)
		return
	end
	-- la flèche de direction du jeu, prise dans sa planche à l'instant du dessin ; sa
	-- pointe regarde en haut à gauche, d'où les 135 degrés
	local quads = quadLoader and quadLoader.allQuads
	local arrow = quads and quads[cache_map.ARROW]
	if not (arrow and arrow.quad and arrow.texture) then return end
	local w, h = tonumber(arrow.w) or 16, tonumber(arrow.h) or 16
	local count = state.trail and #state.trail or 0
	for i = 1, count do
		local a = state.trail[i]
		g.setColor(255, 255, 255, 255 - 150 * (i - 1) / math.max(1, count - 1))
		g.draw(arrow.texture, arrow.quad, a.x, a.y, a.angle + math.rad(135), 1, 1, w / 2, h / 2)
	end
end

local function drawWorld()
	if not live() or state.open or not goal() or cutscenePlaying() then return end
	local g = love.graphics
	local shader = g.getShader and g.getShader()
	local cameraSet, width = false, g.getLineWidth()
	local ok, err = pcall(function()
		if camera.isSet == false and camera.set then
			camera:set()
			cameraSet = true
		end
		g.setShader()
		g.setBlendMode('alpha', 'alphamultiply')
		world_layer.overlay(g, function() drawArrows(g) end)
	end)
	pcall(g.setLineWidth, width)
	pcall(g.setColor, 255, 255, 255, 255)
	if shader then pcall(g.setShader, shader) end
	if cameraSet then pcall(camera.unset, camera) end
	if not ok then fail('flèches', err) end
end

local function drawLayer()
	if not state or state.broken then return end
	local ok, err = pcall(drawScreen)
	if not ok then fail('dessin', err) end
end

-- ---------------------------------------------------------------------------
-- Cycle de vie
-- ---------------------------------------------------------------------------

function cache_map.wanted(owner)
	local c = config.cacheMap
	local features = owner.features or {}
	return c ~= nil and c.enabled == true and owner.modeActive == true
		and (features.minimap == true or owner.scavenge ~= nil)
end

function cache_map.stop()
	local old = state
	state = nil
	if not old then return end
	pcall(prompts.clear, prompts)
	pcall(function() inputService:removeHandler(cache_map.handler) end)
	if old.object then pcall(function() priorityRenderer:remove(old.object) end) end
	for _, object in ipairs({ old.image, old.disc }) do
		pcall(function() object:release() end)
	end
end

local function start(owner)
	state = { owner = owner, world = owner.currentWorldObj, seen = now(), full = {}, enemies = {},
		enemiesAt = -math.huge, followAt = -math.huge, hasCaches = owner.scavenge ~= nil,
		antidote = antidote.isMap(owner.currentMapID) }
	state.key, state.label = cache_map.findKey(state.antidote and cache_map.ANTIDOTE_KEYS or cache_map.KEYS)
	if not state.key then error('aucune touche libre') end
	inputService:addHandler(cache_map.handler, cache_map.INPUT_DEPTH)
	-- Jamais retirée : une couche ôtée pendant un chargement fait planter le jeu (hud_overlay.lua).
	layer = layer or { LAYER_PRIORITY = cache_map.LAYER_PRIORITY, draw = drawLayer }
	layerRenderer:addLayer(layer)
	state.object = { draw = drawWorld }
	local priority = tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	priorityRenderer:add(state.object, priority + cache_map.MARK_OFFSET)
end

local function step(owner)
	local t = now()
	state.seen = t
	if not state.grid then
		state.grid = readGrid(game.worldObject)
		if not state.grid then return end
	end
	if state.antidote and player() then
		local level, rect = storey(player():getCenter())
		if level and level ~= state.level then
			if state.open then close() end
			cancel() -- un repère de l'autre étage ne veut plus rien dire
			pcall(function() state.image:release() end)
			pcall(function() state.disc:release() end)
			state.level, state.clip, state.image, state.disc, state.paint, state.box = level, rect
		end
	end
	if not state.image then paintMap() end
	if state.image and not state.announced then
		state.announced = true
		state.hintUntil = t + cache_map.HINT_TIME
	end
	-- Les parcours avancent par tranches.
	for _, name in ipairs({ 'from', 'route' }) do
		local route = state[name]
		if route then state[name .. 'Done'] = cache_map.stepRoute(route, cache_map.ROUTE_PER_FRAME)
		else state[name .. 'Done'] = false end
	end
	if state.open then
		local p = player()
		local health = p and p.getHealth and p:getHealth() or nil
		-- Touché, ou plus aux commandes (drone, scène, mort) : la carte se ferme.
		if not inControl() or (health and state.health and health < state.health) then
			close()
		elseif t - state.enemiesAt >= 0.2 then
			state.enemiesAt = t
			state.playerBit = state.playerBit or global_mode.resolvePlayerBit()
			minimap.enemies(game.worldObject, p, state.playerBit, state.enemies)
		end
	end
	if goal() and player() and t - state.followAt >= 0.1 then
		state.followAt = t
		follow()
	end
	local mode = nil
	if state.open then mode = 'map'
	-- ANTIDOTE : la carte d'ensemble n'est jamais proposée à l'écran (la touche reste).
	elseif not state.antidote and t < (state.hintUntil or 0) and inControl() then mode = 'hint' end
	showPrompts(mode)
end

--- Une image de jeu (controller:update).
function cache_map.update(owner)
	local ok, err = pcall(function()
		if not cache_map.wanted(owner) then return cache_map.stop() end
		if state and (state.owner ~= owner or state.world ~= owner.currentWorldObj) then cache_map.stop() end
		if not state then
			if cache_map.failed ~= nil and cache_map.failed == owner.currentWorldObj then return end
			start(owner)
		end
		if not state.broken then step(owner) end
	end)
	if not ok then
		fail('mise à jour', err)
		cache_map.failed = owner.currentWorldObj
		pcall(cache_map.stop)
	end
end

function cache_map.getState() return state end

return cache_map
