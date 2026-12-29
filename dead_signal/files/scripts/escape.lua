-- DEAD SIGNAL — Percée (identifiant « escape ») : rejoindre une sortie, horde aux trousses.
-- Ce qui peuple le trajet est dans scripts/breakthrough.lua.
--
-- Choix de la sortie, compte à rebours, zone d'arrivée et cadence de la horde.
-- Rien ici ne crée d'acteur ni n'affiche : controller.lua exécute les événements
-- rendus par update(). RÈGLE ABSOLUE : atteindre la sortie ne termine jamais un
-- niveau. Ni game.finishLevel, ni game.savePlayerPersistentData, ni trigger().
--
-- API du jeu, prouvées par désassemblage (_reference/api_dump/) :
--   world:getPathfindingGrid() (world.lua:896) : états de tuile, indexés par
--     gy * largeur interne + gx. PATHFIND_TILE_STATE : FREE 0, WALKABLE 1,
--     OBSTRUCTED 2, DOOR 3, GARAGE_DOOR 4, CLIMBABLE 5, WINDOW 6, OBSTRUCTED_LOW 7.
--   game.getPath(gx, gy, gx2, gy2) (multithreaded_pathfinding.lua:20) : recherche
--     de chemin du jeu, immédiate ; liste d'index de tuiles, ou false. Elle ne passe
--     que là où un carré de 2 x 2 tuiles est libre (pathfinder_thread.lua:259,
--     getIsPositionValid). Le joueur fait 30 px de large : il lui en faut autant.
--   Une porte verrouillée garde l'état DOOR (door.lua, obstructionType) : la
--     recherche du jeu la traverse, le joueur non. D'où obstacles().
--   door:getPFGridUpdateIndexes (door.lua:1074), locked, opened ; une porte
--     verrouillée s'enfonce, sauf unbreakableWhenLocked (getCanBash, door.lua:2032).
--   Une porte à carte n'a jamais `locked` : seul keycard_door:verifyKeycard
--     (keycard_door.lua:8, muet avec true) dit si le joueur peut l'ouvrir. Les
--     zombies, eux, la passent toujours.
--   floorTileGrid:getTileValue (tilegrid/tilegrid.lua:26) : numéro du sol. 0 et 100
--     (baseTileType de toutes les cartes) : le vide noir autour du décor.
--   invisible_wall (createHitbox, invisible_wall.lua:50) et ses variantes bloquent
--     le joueur sans rien inscrire dans la grille ; leur angle est ignoré.
--   Mur CLIMBABLE : le joueur l'escalade (player_controller.lua:3799), pas les zombies.
--   Classes qui terminent un niveau quand on marche dessus :
--     extraction_trigger.lua:72 et level_change.lua:13 appellent
--     game.finishLevel. La sortie en est tenue à l'écart. extraction_area reste
--     inerte tant qu'un objectif n'a pas appelé enable() (exfiltrate_task.lua:21),
--     extraction_area_npc ne réagit qu'à un PNJ (matchesFilter, ligne 58).
local escape = {}
escape.__index = escape

local wave_director = require('scripts/wave_director')
local escape_time = require('scripts/escape_time')

escape.PHASE = {
	SEARCH = 'search',           -- sortie pas encore choisie
	COUNTDOWN = 'countdown',
	HORDE = 'horde',             -- la sortie reste ouverte
	ESCAPED = 'escaped',
	DEAD = 'dead',
	UNAVAILABLE = 'unavailable', -- aucune sortie possible sur cette carte
}
local PHASE = escape.PHASE

local OPEN = { [0] = true, [1] = true }              -- praticable
local CROSSABLE = { [0] = true, [1] = true, [3] = true } -- et portes ordinaires
local CLIMBABLE = 5
local NO_FLOOR = { [0] = true, [100] = true }

-- Longueurs comptées en cinquièmes de tuile : 5 tout droit, 7 en diagonale.
local STRAIGHT, DIAGONAL = 5, 7
local CLIMB_COST = 20 -- escalader un mur coûte autant que quatre tuiles

-- Quand la zone coupe-t-elle le trajet ? Traverser une zone inerte est sans effet,
-- et beaucoup de cartes font démarrer le joueur dedans ou juste à côté.
escape.LEVEL_END_CLASSES = {
	level_switch = 'always', level_return = 'always',
	extraction_area = 'enabled', extraction_area_npc = 'never',
}
-- Portes que le joueur ne peut pas ouvrir pendant une partie.
escape.SEALED_DOORS = { door_inoperable = true, door_elevator = true, hideout_door = true }
-- Portes qu'un joueur peut enfoncer même verrouillées (keycard_door : jamais).
escape.FORCEABLE_DOORS = { door = true }
escape.INVISIBLE_WALLS = {
	invisible_wall = true, invisible_wall_sightblock = true,
	invisible_wall_seethrough = true, invisible_wall_seethrough_player = true,
}
-- Le repaire n'est pas une zone de combat : pas de mode Fuite.
escape.HIDEOUT_CLASS = 'hideout_door'

-- ===========================================================================
-- CHOIX DE LA SORTIE
-- ===========================================================================

--- Distance à pied depuis une tuile vers toutes celles que le joueur peut
-- atteindre, sans couper les angles de mur.
-- @param grid { width, height, stride, states, blocked = { [index] = true }, climb = bool,
--   wide = vrai pour refuser les passages d'une seule tuile de large }
-- @param limit longueur où s'arrêter (facultatif)
-- @return { dist = { [index] = longueur }, order = { index, ... }, du plus proche au
--   plus loin, from = { [index] = tuile précédente } }
function escape.flood(grid, sx, sy, limit)
	local width, height, stride = grid.width, grid.height, grid.stride
	local states, blocked = grid.states, grid.blocked or {}
	local function open(x, y)
		if x < 1 or y < 1 or x > width or y > height then return false end
		local index = y * stride + x
		return not blocked[index] and CROSSABLE[tonumber(states[index]) or -1] == true
	end
	local crossable, known = open, {}
	if grid.wide then
		crossable = function(x, y)
			local index = y * stride + x
			local answer = known[index]
			if answer == nil then
				local n, s, w, e = open(x, y - 1), open(x, y + 1), open(x - 1, y), open(x + 1, y)
				answer = open(x, y) and ((n and ((w and open(x - 1, y - 1)) or (e and open(x + 1, y - 1))))
					or (s and ((w and open(x - 1, y + 1)) or (e and open(x + 1, y + 1))))) or false
				known[index] = answer
			end
			return answer
		end
	end
	local function climbable(x, y)
		if x < 1 or y < 1 or x > width or y > height then return false end
		local index = y * stride + x
		return not blocked[index] and tonumber(states[index]) == CLIMBABLE
	end
	local dist, order, done, from = {}, {}, {}, {}
	local buckets, pending = {}, 0
	local origin = nil
	local function push(x, y, d)
		local index = y * stride + x
		if dist[index] and dist[index] <= d then return end
		dist[index], from[index] = d, origin
		local bucket = buckets[d]
		if not bucket then
			bucket = {}
			buckets[d] = bucket
		end
		bucket[#bucket + 1] = index
		pending = pending + 1
	end
	-- Contre un mur, la tuile du joueur peut être fermée : on part de ses voisines.
	for reach = 1, 2 do
		for dx = -reach, reach do
			for dy = -reach, reach do
				if crossable(sx + dx, sy + dy) then
					push(sx + dx, sy + dy, (dx == 0 or dy == 0)
						and STRAIGHT * (math.abs(dx) + math.abs(dy)) or DIAGONAL * math.max(math.abs(dx), math.abs(dy)))
				end
			end
		end
		if pending > 0 then break end
	end
	local d = 0
	while pending > 0 and d <= (limit or math.huge) do
		local bucket = buckets[d]
		if bucket then
			buckets[d] = nil
			for i = 1, #bucket do
				pending = pending - 1
				local index = bucket[i]
				if not done[index] then
					done[index], origin = true, index
					order[#order + 1] = index
					local x = index % stride
					local y = (index - x) / stride
					local w, e = crossable(x - 1, y), crossable(x + 1, y)
					local n, s = crossable(x, y - 1), crossable(x, y + 1)
					if w then push(x - 1, y, d + STRAIGHT) end
					if e then push(x + 1, y, d + STRAIGHT) end
					if n then push(x, y - 1, d + STRAIGHT) end
					if s then push(x, y + 1, d + STRAIGHT) end
					if grid.climb then
						-- Un mur s'escalade tout droit, avec un sol de l'autre côté.
						if climbable(x - 1, y) and crossable(x - 2, y) then push(x - 2, y, d + CLIMB_COST) end
						if climbable(x + 1, y) and crossable(x + 2, y) then push(x + 2, y, d + CLIMB_COST) end
						if climbable(x, y - 1) and crossable(x, y - 2) then push(x, y - 2, d + CLIMB_COST) end
						if climbable(x, y + 1) and crossable(x, y + 2) then push(x, y + 2, d + CLIMB_COST) end
					end
					if w and n and crossable(x - 1, y - 1) then push(x - 1, y - 1, d + DIAGONAL) end
					if e and n and crossable(x + 1, y - 1) then push(x + 1, y - 1, d + DIAGONAL) end
					if w and s and crossable(x - 1, y + 1) then push(x - 1, y + 1, d + DIAGONAL) end
					if e and s and crossable(x + 1, y + 1) then push(x + 1, y + 1, d + DIAGONAL) end
				end
			end
		end
		d = d + 1
	end
	return { dist = dist, order = order, from = from }
end

--- La tuile est-elle entourée de `room` tuiles libres de chaque côté ?
function escape.isRoomy(grid, x, y, room)
	for dx = -room, room do
		for dy = -room, room do
			local gx, gy = x + dx, y + dy
			if gx < 1 or gy < 1 or gx > grid.width or gy > grid.height then return false end
			local index = gy * grid.stride + gx
			if (grid.blocked and grid.blocked[index]) or not OPEN[tonumber(grid.states[index]) or -1] then
				return false
			end
		end
	end
	return true
end

local function straight(ax, ay, bx, by)
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

local function nearZone(zones, x, y, margin)
	for _, zone in ipairs(zones or {}) do
		if x >= zone.x1 - margin and x <= zone.x2 + margin
			and y >= zone.y1 - margin and y <= zone.y2 + margin then return true end
	end
	return false
end

--- Un vrai sol est-il posé ici ? Vrai si la carte ne permet pas de le savoir.
local function hasFloor(grid, index)
	local tiles = grid.tiles
	if not (tiles and tiles.getTileValue) then return true end
	local ok, id = pcall(tiles.getTileValue, tiles, index)
	return not (ok and NO_FLOOR[id])
end

--- Parmi ces lieux, les plus éloignés du joueur ET des dernières sorties. Si la carte
-- est trop petite, on cède dans cet ordre : un trajet plus court, un écart plus
-- petit, puis l'oubli de la sortie la plus ancienne.
function escape.freshest(list, farthest, recent, cfg)
	for keep = #recent, 0, -1 do
		for _, gap in ipairs({ cfg.exitGap, cfg.exitGap / 2 }) do
			for _, share in ipairs({ cfg.farShare, cfg.farShare / 2 }) do
				local kept = {}
				for _, point in ipairs(list) do
					local fresh = point.length >= farthest * share
					for i = 1, fresh and keep or 0 do
						if straight(point.x, point.y, recent[i].x, recent[i].y) < gap then
							fresh = false
							break
						end
					end
					if fresh then kept[#kept + 1] = point end
				end
				if #kept > 0 then return kept end
			end
		end
	end
	return {}
end

-- Dernières sorties par carte, le temps de la session : rien n'est écrit sur disque.
-- Les étapes (escape_steps.lua) y sont aussi, avec leur type dans `kind`.
local memory = {}

function escape.recentExits(mapID)
	return memory[mapID] or {}
end

function escape.remember(mapID, exit, max)
	if mapID == nil then return end
	local list = memory[mapID] or {}
	memory[mapID] = list
	table.insert(list, 1, { x = exit.x, y = exit.y, kind = exit.kind })
	while #list > max do list[#list] = nil end
end

--- Lieux possibles pour la sortie, dans l'ordre où les essayer.
-- @param relax vrai : critères assouplis pour une petite carte, jamais sous pathFloor
-- @param recent dernières sorties de cette carte, la plus récente d'abord
-- @return liste de { x, y, gx, gy, length } (px)
function escape.candidates(grid, field, px, py, cfg, rng, zones, relax, recent)
	local unit = grid.tile / STRAIGHT
	local function gather(room, minStraight, minPath, anywhere)
		local list, farthest = {}, 0
		for _, index in ipairs(field.order) do
			local length = field.dist[index] * unit
			if length >= minPath and length <= cfg.pathMax then
				local gx = index % grid.stride
				local gy = (index - gx) / grid.stride
				local x, y = (gx - 0.5) * grid.tile, (gy - 0.5) * grid.tile
				if straight(px, py, x, y) >= minStraight
					and not nearZone(zones, x, y, cfg.levelEndMargin)
					and (not grid.allowed or grid.allowed(x, y))
					and (anywhere or hasFloor(grid, index))
					and escape.isRoomy(grid, gx, gy, room) then
					list[#list + 1] = { x = x, y = y, gx = gx, gy = gy, index = index, length = length }
					farthest = math.max(farthest, length)
				end
			end
		end
		return escape.freshest(list, farthest, recent or {}, cfg)
	end
	local pool = gather(cfg.room, cfg.straightMin, cfg.pathMin)
	for _, anywhere in ipairs({ false, true }) do
		if #pool == 0 and relax then
			pool = gather(1, cfg.straightMin / 2, cfg.pathFloor, anywhere)
		end
	end
	local picked = {}
	while #pool > 0 and #picked < cfg.tries do
		local i = math.min(#pool, 1 + math.floor(rng() * #pool))
		picked[#picked + 1] = pool[i]
		pool[i] = pool[#pool]
		pool[#pool] = nil
	end
	return picked
end

--- Longueur en px d'un chemin rendu par le jeu, ou nil s'il passe par une tuile
-- interdite au joueur (porte verrouillée, zone de fin de niveau).
function escape.pathLength(grid, path)
	if type(path) ~= 'table' or #path == 0 then return nil end
	local length, lastX, lastY = 0, nil, nil
	for _, index in ipairs(path) do
		if grid.blocked and grid.blocked[index] then return nil end
		if not CROSSABLE[tonumber(grid.states[index]) or -1] and lastX then return nil end
		local x = index % grid.stride
		local y = (index - x) / grid.stride
		if lastX then length = length + straight(lastX, lastY, x, y) * grid.tile end
		lastX, lastY = x, y
	end
	return length
end

local function centre(grid, index)
	local gx = index % grid.stride
	return { x = (gx - 0.5) * grid.tile, y = ((index - gx) / grid.stride - 0.5) * grid.tile }
end

--- Chemin rendu par le jeu -> points en px, dans l'ordre depuis le joueur.
function escape.pathPoints(grid, path, px, py)
	local points = {}
	for i, index in ipairs(path) do points[i] = centre(grid, index) end
	local first, last = points[1], points[#points]
	if straight(first.x, first.y, px, py) > straight(last.x, last.y, px, py) then
		for i = 1, math.floor(#points / 2) do
			points[i], points[#points + 1 - i] = points[#points + 1 - i], points[i]
		end
	end
	return points
end

--- Trajet du parcours jusqu'à une tuile. @return points en px, nombre de murs à escalader
function escape.trace(grid, field, goal)
	local back, climbs, index = {}, 0, goal
	while index do
		back[#back + 1] = centre(grid, index)
		local before = field.from[index]
		-- Seule l'escalade avance de deux tuiles d'un coup.
		if before and grid.climb then
			local here, there = back[#back], centre(grid, before)
			if straight(here.x, here.y, there.x, there.y) > 1.5 * grid.tile then climbs = climbs + 1 end
		end
		index = before
	end
	local points = {}
	for i = #back, 1, -1 do points[#points + 1] = back[i] end
	return points, climbs
end

local function objectBox(object)
	local cx, cy = object:getCenter()
	local w, h = object:getDimensions()
	return { x1 = cx - w / 2, x2 = cx + w / 2, y1 = cy - h / 2, y2 = cy + h / 2 }
end

--- Porte à carte que ce joueur ne peut pas ouvrir. Dans le doute, elle est fermée.
local function lacksKeycard(door, player)
	if type(door.verifyKeycard) ~= 'function' then return false end
	local ok, open = pcall(door.verifyKeycard, door, player, true)
	return not (ok and open)
end

--- Cette porte arrête-t-elle le joueur ?
local function isShut(door, player, force)
	if escape.SEALED_DOORS[door.class] or lacksKeycard(door, player) then return true end
	if not door.locked or door.opened then return false end
	return not (force and escape.FORCEABLE_DOORS[door.class] and not door.unbreakableWhenLocked)
end

--- Tuiles interdites au trajet et zones de fin de niveau.
-- @param player joueur, pour ses cartes d'accès
-- @param force vrai : les portes verrouillées que le joueur peut enfoncer sont franchissables
function escape.obstacles(world, grid, px, py, player, force)
	local blocked, zones, hideout = {}, {}, false
	-- Un joueur qui démarre dans la zone doit pouvoir en sortir.
	local function blockBox(box, margin)
		if nearZone({ box }, px, py, 0) then return end
		for gx = math.max(1, math.floor(box.x1 / grid.tile) + 1 - margin),
			math.min(grid.width, math.ceil(box.x2 / grid.tile) + margin) do
			for gy = math.max(1, math.floor(box.y1 / grid.tile) + 1 - margin),
				math.min(grid.height, math.ceil(box.y2 / grid.tile) + margin) do
				blocked[gy * grid.stride + gx] = true
			end
		end
	end
	for _, object in ipairs(world.objects or {}) do
		local class = object.class
		if class == escape.HIDEOUT_CLASS then hideout = true end
		local ending = escape.LEVEL_END_CLASSES[class]
		if ending then
			local ok, box = pcall(objectBox, object)
			if ok then
				zones[#zones + 1] = box
				if ending == 'always' or (ending == 'enabled' and object.enabled) then
					-- Une tuile de marge, sauf si elle emmurait le joueur au départ.
					blockBox(box, nearZone({ box }, px, py, 2 * grid.tile) and 0 or 1)
				end
			end
		elseif escape.INVISIBLE_WALLS[class] then
			local ok, box = pcall(objectBox, object)
			if ok then blockBox(box, 0) end
		elseif object.DOOR and type(object.getPFGridUpdateIndexes) == 'function'
			and isShut(object, player, force) then
			local ok, indexes = pcall(object.getPFGridUpdateIndexes, object)
			if ok and type(indexes) == 'table' then
				for _, index in ipairs(indexes) do blocked[index] = true end
			end
		end
	end
	return blocked, zones, hideout
end

--- Lit la grille du jeu. nil si l'API est absente ou le monde incomplet.
function escape.readGrid(world)
	if not (world and world.getPathfindingGrid and world.getFloorTileGrid) then return nil end
	local states, tiles = world:getPathfindingGrid(), world:getFloorTileGrid()
	if not states or not tiles then return nil end
	local width, height = tiles:getSize()
	local tile = tiles:getTileSize()
	local stride = tiles:getTileIndex(0, 1) - tiles:getTileIndex(0, 0)
	return { width = math.min(width, stride - 1), height = height, stride = stride,
		tile = tile, states = states, tiles = tiles }
end

--- Tuile du joueur et grille annotée, prêtes pour escape.flood.
local function survey(world, px, py, player, wide, force)
	local grid = escape.readGrid(world)
	if not grid then return nil end
	local blocked, zones, hideout = escape.obstacles(world, grid, px, py, player, force)
	grid.blocked, grid.wide, grid.climb = blocked, wide, force == true
	local sx, sy = grid.tiles:worldToGrid(px, py)
	return grid, sx, sy, zones, hideout
end

--- Choisit une sortie que le joueur peut réellement atteindre.
-- 1. À pied, par des portes ordinaires et des passages d'au moins deux tuiles : le
--    parcours de la grille du jeu propose des lieux, et la recherche de chemin du
--    jeu (game.getPath) confirme.
-- 2. De même, par des passages d'une seule tuile : la grille est grossière, il peut
--    y avoir la place.
-- 3. Repli, quand le joueur démarre dans une zone close : murs à escalader et
--    portes verrouillées à enfoncer comptent aussi. La recherche du jeu, faite
--    pour les ennemis, ne connaît pas l'escalade : le parcours de la grille suffit.
-- Repli aussi si game.getPath est absent, échoue (il renonce après 15000 étapes)
-- ou ne passe que par une porte interdite.
-- @param env { world, px, py, player, cfg, rng, getPath = function|nil, log = function|nil,
--   recent = dernières sorties de la carte|nil, walkOnly = vrai : sans le repli 3,
--   allowed = function(x, y)|nil : lieux que la carte accepte pour la sortie }
-- @return { x, y, length, source = 'game'|'grid'|'force', points = { { x, y }, ... }
--   depuis le joueur, climbs = murs à escalader, reach = trajet le plus long possible
--   depuis ici, au plus pathMax } ; ou nil, raison
function escape.findExit(env)
	local cfg, px, py = env.cfg, env.px, env.py
	for pass = 1, env.walkOnly and 2 or 3 do
		local force = pass == 3
		local grid, sx, sy, zones, hideout = survey(env.world, px, py, env.player, pass == 1, force)
		if not grid then return nil, 'grille absente' end
		grid.allowed = env.allowed
		if hideout then return nil, 'repaire' end
		local unit = grid.tile / STRAIGHT
		local field = escape.flood(grid, sx, sy, cfg.pathMax / unit)
		local reach = #field.order > 0 and field.dist[field.order[#field.order]] * unit or 0
		local list = escape.candidates(grid, field, px, py, cfg, env.rng, zones, force, env.recent)
		if #list > 0 then
			for _, point in ipairs(env.getPath and not force and list or {}) do
				local ok, path = pcall(env.getPath, sx, sy, point.gx, point.gy)
				if not ok then
					if env.log then env.log('recherche de chemin du jeu : ' .. tostring(path)) end
					break
				end
				local length = path and escape.pathLength(grid, path)
				if length then
					return { x = point.x, y = point.y, source = 'game',
						length = math.max(length, point.length),
						points = escape.pathPoints(grid, path, px, py), climbs = 0, reach = reach }
				end
			end
			local first = list[1]
			local points, climbs = escape.trace(grid, field, first.index)
			return { x = first.x, y = first.y, length = first.length,
				source = force and 'force' or 'grid', points = points, climbs = climbs, reach = reach }
		end
	end
	return nil, 'aucun lieu assez loin'
end

--- Tuiles dégagées atteintes depuis (sx, sy), une sur trois dans chaque sens.
local function hordeTiles(grid, sx, sy, exit, cfg, limit)
	local points, void = {}, {}
	for _, index in ipairs(escape.flood(grid, sx, sy, limit).order) do
		local gx = index % grid.stride
		local gy = (index - gx) / grid.stride
		if gx % 3 == 0 and gy % 3 == 0 and escape.isRoomy(grid, gx, gy, 1) then
			local x, y = (gx - 0.5) * grid.tile, (gy - 0.5) * grid.tile
			if straight(x, y, exit.x, exit.y) >= cfg.exitClearance then
				local list = hasFloor(grid, index) and points or void
				list[#list + 1] = { x = x, y = y }
			end
		end
	end
	return #points > 0 and points or void
end

--- Points d'arrivée de la horde : reliés à pied au joueur, hors des abords de la
-- sortie. Recalculés pendant la horde : le joueur a pu changer de zone en escaladant
-- ou en ouvrant une porte. Trajet borné à hordePathMax : un point proche à vol
-- d'oiseau peut être de l'autre côté d'une rivière. À défaut, toute la zone, même un
-- peu trop proche ; les passages d'une seule tuile, où les zombies ne se faufilent
-- pas, en dernier recours.
function escape.hordePoints(world, px, py, exit, cfg, player)
	local grid, sx, sy = survey(world, px, py, player, true)
	if not grid then return {} end
	local function reaches(points, distance)
		for _, point in ipairs(points) do
			if straight(point.x, point.y, px, py) >= distance then return true end
		end
		return false
	end
	local all
	for _, wide in ipairs({ true, false }) do
		grid.wide = wide
		local near = hordeTiles(grid, sx, sy, exit, cfg, cfg.hordePathMax * STRAIGHT / grid.tile)
		if reaches(near, cfg.spawnMin) then return near end
		all = hordeTiles(grid, sx, sy, exit, cfg)
		if reaches(all, cfg.spawnMin / 2) then return all end
	end
	return all
end

--- Lieux dégagés qu'on rejoint à pied depuis (x, y), à moins de `radius` px de marche
-- (poches et caches de la Percée, scripts/breakthrough.lua).
function escape.around(world, x, y, radius, player)
	local grid, sx, sy = survey(world, x, y, player, true)
	local points = {}
	if not grid then return points end
	for _, index in ipairs(escape.flood(grid, sx, sy, radius * STRAIGHT / grid.tile).order) do
		local gx = index % grid.stride
		local gy = (index - gx) / grid.stride
		if gx % 2 == 0 and gy % 2 == 0 and escape.isRoomy(grid, gx, gy, 1) and hasFloor(grid, index) then
			points[#points + 1] = { x = (gx - 0.5) * grid.tile, y = (gy - 0.5) * grid.tile }
		end
	end
	return points
end

function escape.formatTime(seconds)
	local s = math.max(0, math.ceil(seconds or 0))
	return string.format('%d:%02d', math.floor(s / 60), s % 60)
end

-- ===========================================================================
-- DÉROULÉ
-- ===========================================================================

--- @param cfg config.escape ; @param waves config.waves ; @param rng tirage [0,1)
function escape.new(cfg, waves, rng)
	return setmetatable({
		cfg = cfg, waves = waves, rng = rng or math.random,
		phase = PHASE.SEARCH, exit = nil, points = {}, pointsAge = 0,
		steps = nil, -- étapes à faire avant la sortie (escape_steps.new), nil sans étape
		timer = 0, total = 0, elapsed = 0, hold = 0, distance = nil, exitDistance = nil,
		kills = 0, sceneWait = cfg.sceneWait or 0,
		searchTimer = cfg.searchDelay, searches = 0,
		horde = { wave = 0, queue = {}, groupLeft = 0, timer = 0, spot = nil },
	}, escape)
end

--- Carte à histoire : la partie attend le départ de la cinématique d'introduction
-- (updateEscape est figé tant qu'elle joue). Attente bornée, si elle ne part jamais.
function escape:awaitsScene(dt, played)
	if played or self.phase ~= PHASE.SEARCH or self.sceneWait <= 0 then return false end
	self.sceneWait = self.sceneWait - (tonumber(dt) or 0)
	return true
end

--- Faut-il chercher une sortie maintenant ? Une tentative au plus par intervalle.
function escape:wantsExit(dt)
	if self.phase ~= PHASE.SEARCH or (tonumber(dt) or 0) <= 0 then return false end
	self.searchTimer = self.searchTimer - dt
	if self.searchTimer > 0 then return false end
	self.searches = self.searches + 1
	self.searchTimer = self.searches < self.cfg.searchMax and self.cfg.searchRetry or self.cfg.searchSlow
	return true
end

--- Le joueur démarre parfois dans une zone close : la recherche continue alors
-- au ralenti, une porte ou un ascenseur peut s'ouvrir plus tard.
-- @param final vrai : aucune sortie possible sur cette carte (repaire)
-- @return true quand il faut prévenir le joueur, une seule fois
function escape:searchFailed(final)
	if final then self.phase = PHASE.UNAVAILABLE end
	return not final and self.searches == self.cfg.searchMax
end

--- Le mode est-il en jeu ? Non s'il est terminé ou n'a trouvé aucune sortie : la mort
-- du joueur et la flèche du HUD sont alors celles du jeu.
function escape:isActive()
	return self:isRunning()
		or (self.phase == PHASE.SEARCH and self.searches < self.cfg.searchMax)
end

function escape:setExit(exit, seconds)
	self.exit = exit
	self.total = seconds or escape_time.compute(self.cfg.time, { length = exit.length, climbs = exit.climbs })
	self.timer = self.total
	self.phase = PHASE.COUNTDOWN
	return self.total
end

--- Étape à faire { kind, x, y }, ou nil : la sortie est ouverte.
function escape:step()
	return self.steps and self.steps:current() or nil
end

--- Lieu à montrer maintenant : l'étape en cours, puis la sortie.
function escape:target() return self:step() or self.exit end

function escape:isRunning()
	return self.phase == PHASE.COUNTDOWN or self.phase == PHASE.HORDE
end

--- Plafond de vivants de la horde : celui des vagues, jamais dépassé.
function escape:aliveCap()
	return wave_director.maxAliveForWave(self.waves, math.max(self.horde.wave, self.cfg.hordeWave))
end

--- Points d'arrivée à recalculer ? Au début de la horde, puis régulièrement.
function escape:wantsPoints(dt)
	if self.phase ~= PHASE.HORDE or (tonumber(dt) or 0) <= 0 then return false end
	self.pointsAge = self.pointsAge - dt
	if self.pointsAge > 0 then return false end
	self.pointsAge = self.cfg.pointsRefresh
	return true
end

--- Prochain zombie de la horde, ou nil. La composition vient de composeWave :
-- toute nouvelle classe des vagues entre donc d'elle-même dans la horde.
function escape:stepHorde(dt, alive)
	local h, waves = self.horde, self.waves
	h.timer = h.timer - dt
	if h.timer > 0 then return nil end
	if #h.queue == 0 then
		h.wave = h.wave > 0 and h.wave + 1 or self.cfg.hordeWave
		h.queue = wave_director.composeWave(waves, h.wave, self.rng)
		if #h.queue == 0 then return nil end
	end
	local room = self:aliveCap() - alive
	if h.groupLeft <= 0 then
		-- Attendre de la place pour un vrai groupe, pas un zombie isolé.
		if room < math.max(1, waves.groupMin or 1) then return nil end
		h.groupLeft = math.min(room, wave_director.groupSize(waves, #h.queue, self.rng))
		h.spot = nil
	elseif room <= 0 then
		h.groupLeft = 0
		return nil
	end
	h.groupLeft = h.groupLeft - 1
	h.timer = h.groupLeft > 0 and waves.groupMemberDelay or self.cfg.groupInterval
	return { type = 'spawn', category = table.remove(h.queue, 1), wave = h.wave }
end

--- L'apparition a échoué : le zombie repasse en fin de file.
function escape:spawnFailed(category)
	local h = self.horde
	h.queue[#h.queue + 1] = category
	h.groupLeft = h.groupLeft + 1
	h.spot = nil
	h.timer = self.cfg.spawnRetry
end

--- Point d'arrivée du groupe en cours : loin du joueur et hors de sa vue.
-- @param sees function(point) -> vrai si le joueur voit ce point (facultatif)
function escape:hordeSpot(px, py, sees)
	local h, cfg = self.horde, self.cfg
	local function valid(point, max)
		local d = straight(px, py, point.x, point.y)
		return d >= cfg.spawnMin and d <= max and not (sees and sees(point))
	end
	if h.spot and valid(h.spot, math.huge) then return h.spot end
	h.spot = nil
	local far, best, bestDistance = nil, nil, 0
	for _ = 1, cfg.spawnTries do
		local point = self.points[1 + math.floor(self.rng() * #self.points)] or self.points[#self.points]
		if not point then return nil end
		if valid(point, cfg.spawnMax) then
			h.spot = point
			return point
		end
		if not far and valid(point, math.huge) then far = point end
		local d = straight(px, py, point.x, point.y)
		if d > bestDistance and not (sees and sees(point)) then best, bestDistance = point, d end
	end
	-- Petite carte : après plusieurs échecs, le point caché le plus éloigné convient.
	h.misses = far and 0 or (h.misses or 0) + 1
	if not far and h.misses > cfg.spawnMisses then far = best end
	h.spot = far
	return far
end

--- Avance le mode. dt = 0 (pause) ne change rien. Le compte à rebours et la horde ne
-- dépendent pas des étapes : seule la sortie les attend.
-- @param alive zombies vivants comptés dans le plafond
-- @return liste d'événements : alert { seconds }, horde, spawn { category, wave }, escaped,
--   et ceux des étapes (escape_steps:update), step_failed { error }
function escape:update(dt, px, py, alive)
	local events = {}
	dt = tonumber(dt) or 0
	if dt <= 0 or not self:isRunning() then return events end
	self.elapsed = self.elapsed + dt
	if px and py then
		if self:step() then
			local ok, result = pcall(self.steps.update, self.steps, dt, px, py)
			if ok then
				events = result
			else
				self.steps = nil
				events[1] = { type = 'step_failed', error = result }
			end
		end
		local target = self:target()
		self.distance = straight(px, py, target.x, target.y)
		self.exitDistance = straight(px, py, self.exit.x, self.exit.y)
		self.hold = target == self.exit and self.distance <= self.cfg.exitRadius and self.hold + dt or 0
		if self.hold >= self.cfg.holdTime then
			self.phase = PHASE.ESCAPED
			events[#events + 1] = { type = 'escaped' }
			return events
		end
	end
	if self.phase == PHASE.COUNTDOWN then
		local before = self.timer
		self.timer = math.max(0, before - dt)
		if self.timer <= 0 then
			self.phase = PHASE.HORDE
			events[#events + 1] = { type = 'horde' }
		else
			local alert = nil
			for _, seconds in ipairs(self.cfg.alerts) do
				if before > seconds and self.timer <= seconds then
					alert = math.min(alert or seconds, seconds)
				end
			end
			if alert then events[#events + 1] = { type = 'alert', seconds = alert } end
		end
	else
		events[#events + 1] = self:stepHorde(dt, alive or 0)
	end
	return events
end

function escape:noteKill() self.kills = self.kills + 1 end

function escape:playerDied()
	if self:isActive() then self.phase = PHASE.DEAD end
end

--- Valeurs affichées par le HUD, ou nil quand il n'y a rien à montrer.
function escape:hudState()
	if not self:isRunning() then return nil end
	local step = self:step()
	return {
		phase = self.phase, timer = self.timer, distance = self.distance,
		step = step and step.kind,
		hold = step and self.steps.hold or math.min(1, self.hold / self.cfg.holdTime),
		metre = self.cfg.pixelsPerMetre, urgent = self.timer <= self.cfg.urgentTime,
	}
end

function escape:stats()
	return {
		time = self.elapsed, kills = self.kills,
		horde = self.phase == PHASE.HORDE or self.timer <= 0,
		metres = self.exitDistance and math.floor(self.exitDistance / self.cfg.pixelsPerMetre + 0.5) or nil,
	}
end

return escape
