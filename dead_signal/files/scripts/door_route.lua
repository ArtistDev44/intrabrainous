-- DEAD SIGNAL — par où passer : chemin le plus court d'un zombie à sa cible, portes comprises.
--
-- La grille est celle du pathfinding du jeu (world:getPathfindingGrid : 0 libre, 1 praticable,
-- 3 porte, 4 garage). Une porte à défoncer est franchissable au prix du temps qu'il faut pour
-- la casser, compté en pixels de marche : le chemin trouvé dit donc s'il vaut mieux contourner,
-- et sinon QUELLE porte le sépare réellement de sa cible. Utilisé par scripts/barricade.lua.
--
-- Coût borné : MAX_NODES cases au plus par recherche ; l'appelant étale les recherches.
local door_route = {}

door_route.MAX_NODES = 3000
door_route.WAYPOINT = 128 -- px : point visé au plus loin sur un chemin libre

local CROSSABLE = { [0] = true, [1] = true, [3] = true, [4] = true }
local DIRS = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 },
	{ 1, 1, 1.4142 }, { 1, -1, 1.4142 }, { -1, 1, 1.4142 }, { -1, -1, 1.4142 } }
local STRIDE = 100000

local abs, ceil, floor, max, min = math.abs, math.ceil, math.floor, math.max, math.min

--- Grille d'un monde du jeu, ou nil si l'API est absente.
function door_route.gridOf(world)
	local ok, grid = pcall(function()
		local states, tiles = world:getPathfindingGrid(), world:getFloorTileGrid()
		local width, height = tiles:getSize()
		local tw = tiles:getTileSize()
		local stride = tiles:getTileIndex(0, 1) - tiles:getTileIndex(0, 0)
		return { tile = tw, width = min(width, stride - 1), height = height,
			state = function(gx, gy) return tonumber(states[gy * stride + gx]) end }
	end)
	return ok and grid or nil
end

-- Tas en deux listes gardées d'un appel à l'autre : une table par case ouverte faisait des
-- milliers d'allocations par recherche.
local costs, keys, size = {}, {}, 0

local function push(f, key)
	size = size + 1
	local i = size
	while i > 1 do
		local up = floor(i / 2)
		if costs[up] <= f then break end
		costs[i], keys[i], i = costs[up], keys[up], up
	end
	costs[i], keys[i] = f, key
end

local function pop()
	local top, f, key = keys[1], costs[size], keys[size]
	size = size - 1
	local n, i = size, 1
	if n > 0 then
		while true do
			local child = i * 2
			if child > n then break end
			if child < n and costs[child + 1] < costs[child] then child = child + 1 end
			if costs[child] >= f then break end
			costs[i], keys[i], i = costs[child], keys[child], child
		end
		costs[i], keys[i] = f, key
	end
	return top
end

--- Cases couvertes par les battants. `doors` = { { door =, cost = px ou false (mur), x =, y = } } ;
-- x, y : milieu du panneau, quand ce n'est pas door.x, door.y.
local function stamp(grid, doors)
	local tile, map = grid.tile, {}
	for _, d in ipairs(doors) do
		local door = d.door
		local px, py = d.x or door.x, d.y or door.y
		local angle, half = door.body:getAngle(), (door.width or 48) / 2 - 3
		local ux, uy = math.cos(angle), math.sin(angle)
		local reach = half + tile
		for gy = ceil((py - reach) / tile), ceil((py + reach) / tile) do
			for gx = ceil((px - reach) / tile), ceil((px + reach) / tile) do
				local dx, dy = (gx - 0.5) * tile - px, (gy - 0.5) * tile - py
				local along = max(-half, min(half, dx * ux + dy * uy))
				if (dx - ux * along) ^ 2 + (dy - uy * along) ^ 2 <= (tile * 0.55) ^ 2 then
					map[gy * STRIDE + gx] = d
				end
			end
		end
	end
	return map
end

--- Chemin le moins cher de (x, y) à (tx, ty).
-- @return { door = première porte à casser ou nil, length = px (portes comprises),
--   waypoint = { x, y } à viser en marchant }, false si aucun chemin, nil si on ne sait pas
--   (hors grille, recherche trop longue)
function door_route.find(grid, x, y, tx, ty, doors)
	local tile = grid.tile
	local sx, sy = ceil(x / tile), ceil(y / tile)
	local gx, gy = ceil(tx / tile), ceil(ty / tile)
	if sx < 1 or sy < 1 or gx < 1 or gy < 1 or sx > grid.width or gx > grid.width
		or sy > grid.height or gy > grid.height then return nil end
	local map = stamp(grid, doors)
	local start, goal = sy * STRIDE + sx, gy * STRIDE + gx
	local function passable(cx, cy)
		if cx < 1 or cy < 1 or cx > grid.width or cy > grid.height then return false end
		local d = map[cy * STRIDE + cx]
		if d then return d.cost ~= false, d end
		-- la cible peut se tenir sur une case marquée obstacle (contre un meuble)
		if cx == gx and cy == gy then return true end
		return CROSSABLE[grid.state(cx, cy) or 2] == true
	end
	local function guess(cx, cy)
		local dx, dy = abs(cx - gx), abs(cy - gy)
		return (max(dx, dy) + 0.4142 * min(dx, dy)) * tile
	end
	local cost, from, closed, count = { [start] = 0 }, {}, {}, 0
	size = 0
	push(guess(sx, sy), start)
	while size > 0 do
		local key = pop()
		if key == goal then
			local path = {}
			while key do path[#path + 1], key = key, from[key] end
			local first
			for i = #path, 1, -1 do
				first = map[path[i]]
				if first then break end
			end
			-- le point le plus loin qu'on voit sans traverser de mur ni de porte
			local wx, wy = tx, ty
			for i = #path - 1, 1, -1 do
				local cx, cy = path[i] % STRIDE, floor(path[i] / STRIDE)
				local px, py = (cx - 0.5) * tile, (cy - 0.5) * tile
				local clear, steps = true, max(1, ceil(max(abs(px - x), abs(py - y)) / (tile / 2)))
				for j = 1, steps do
					local qx, qy = x + (px - x) * j / steps, y + (py - y) * j / steps
					local ok, d = passable(ceil(qx / tile), ceil(qy / tile))
					if not ok or d then clear = false break end
				end
				if not clear or (px - x) ^ 2 + (py - y) ^ 2 > door_route.WAYPOINT ^ 2 then break end
				wx, wy = px, py
			end
			return { door = first and first.door, length = cost[goal], waypoint = { x = wx, y = wy } }
		end
		if not closed[key] then
			closed[key] = true
			count = count + 1
			if count > door_route.MAX_NODES then return nil end
			local cx, cy = key % STRIDE, floor(key / STRIDE)
			local here = map[key]
			for _, dir in ipairs(DIRS) do
				local nx, ny = cx + dir[1], cy + dir[2]
				local ok, d = passable(nx, ny)
				-- pas de coupe au ras d'un coin de mur
				if ok and dir[3] > 1 and not (passable(nx, cy) and passable(cx, ny)) then ok = false end
				if ok then
					local nkey = ny * STRIDE + nx
					local g = cost[key] + dir[3] * tile
					if d and d ~= here then g = g + d.cost end -- le prix de la porte, à l'entrée
					if g < (cost[nkey] or math.huge) then
						cost[nkey], from[nkey] = g, key
						push(g + guess(nx, ny), nkey)
					end
				end
			end
		end
	end
	return false
end

return door_route
