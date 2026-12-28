-- DRONE : murs et portes vus par le drone. Le drone n'est pas un objet physique : le mod
-- lit la grille des murs du jeu (game/tilegrid/floor_tilegrid.lua) et les portes
-- (objects/door.lua : width, body:getPosition() = le centre, body:getAngle(), opened ; la
-- porte de garage est un map_obstacle dont x, y sont le coin et non le centre).
--
-- Deux règles. En VOL (défaut) : dehors, le drone passe par-dessus les murs d'enceinte,
-- murets, clôtures et grillages ; il ne survole pas un bâtiment. Au SOL (`ground`) : les
-- murs arrêtent tout comme avant ; c'est la règle des ennemis, des tirs, du lancement et
-- de la récupération. « Bâtiment » = la donnée du jeu (tile.roofID, tile.roofObstructed
-- posée par les roof_obstructor) : un mur dont aucune case voisine n'est sous un toit est
-- un mur de dehors.
local map = {}

-- IDs de game/world/walls.lua : murets, clôtures, garde-corps et buisson se survolent.
local OVER = { [17] = true, [21] = true, [22] = true, [23] = false, [27] = true, [28] = true,
	[29] = false }
map.DOORS = { door = true, keycard_door = true, door_sliding = true, door_garage = true,
	door_inoperable = true, door_elevator = true, hideout_door = true }

local STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local AROUND = { { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

local function wallBlocks(def, id)
	if not def then return true end
	if def.window then return def.breakID ~= nil end -- intacte : bloque ; brisée : passe
	if OVER[id] ~= nil then return not OVER[id] end
	return (def.virtualHeight or 500) > 110
end

local function wallHides(def, id)
	if not def then return true end
	if def.window or OVER[id] ~= nil then return false end
	return (def.virtualHeight or 500) > 110
end

local function doorCenter(door)
	local body = door.body
	if body and body.getPosition then return body:getPosition() end
	return door.x, door.y
end
map.doorCenter = doorCenter

local function doorDistance(door, x, y)
	local angle, half = door.body:getAngle(), (door.width or 48) / 2
	local ux, uy = math.cos(angle), math.sin(angle)
	local dx, dy = doorCenter(door)
	local along = math.max(-half, math.min(half, (x - dx) * ux + (y - dy) * uy))
	return math.sqrt((x - dx - ux * along) ^ 2 + (y - dy - uy * along) ^ 2)
end
map.doorDistance = doorDistance

--- @param grid { getWallID(x, y), size() -> largeur, hauteur en cases, tile,
-- roofed(x, y) -> case d'un bâtiment (facultatif : sans elle, tout mur haut arrête) }
-- @param registry walls.registeredByID ; doors() -> liste des portes
function map.new(grid, registry, doors)
	local self = { grid = grid, registry = registry, doorList = doors or function() return {} end }

	function self.wallAt(x, y)
		local w, h = grid.size()
		if x < 0 or y < 0 or x >= w * grid.tile or y >= h * grid.tile then return false end
		local id = grid.getWallID(x, y)
		if not id or id == 0 then return true, 0 end
		return true, id, registry[id]
	end

	-- Mur de dehors : rien sous un toit autour de sa case. Calculé une fois par case.
	local outdoor = {}
	local function overflown(x, y)
		if not grid.roofed then return false end
		local t = grid.tile
		local w, h = grid.size()
		local tx, ty = math.floor(x / t), math.floor(y / t)
		local key = ty * w + tx
		local known = outdoor[key]
		if known == nil then
			known = true
			for i = 1, #AROUND do
				local nx, ny = tx + AROUND[i][1], ty + AROUND[i][2]
				if nx >= 0 and ny >= 0 and nx < w and ny < h then
					local roofed = grid.roofed(nx * t + t / 2, ny * t + t / 2)
					if roofed == nil then return false end -- toits pas encore posés
					if roofed then known = false break end
				end
			end
			outdoor[key] = known
		end
		return known
	end

	-- Axe de chaque porte fermée, calculé une fois : body:getAngle() est un appel au moteur
	-- qui, fait à chaque point de chaque rayon, figeait le jeu sur les grandes cartes.
	local axes = setmetatable({}, { __mode = 'k' })
	local function axis(door)
		if door.opened or not door.body then
			axes[door] = nil
			return nil
		end
		local a = axes[door]
		if not a then
			local angle = door.body:getAngle()
			local x, y = doorCenter(door)
			a = { math.cos(angle), math.sin(angle), (door.width or 48) / 2, x, y }
			axes[door] = a
		end
		return a
	end

	--- À rappeler de temps en temps : une porte a pu bouger.
	function self.refresh()
		for door in pairs(axes) do axes[door] = nil end
		self.near = nil
	end

	local function shutDoor(x, y, radius)
		local list = self.doorList()
		for i = 1, #list do
			local door = list[i]
			local a = axis(door)
			if a then
				local dx, dy = x - a[4], y - a[5]
				local far = a[3] + radius
				if dx < far and dx > -far and dy < far and dy > -far then
					local along = math.max(-a[3], math.min(a[3], dx * a[1] + dy * a[2]))
					if (dx - a[1] * along) ^ 2 + (dy - a[2] * along) ^ 2 < radius * radius then return door end
				end
			end
		end
	end

	--- Les portes qu'un rayon parti d'ici peut rencontrer (le même point sert à 144 rayons).
	local function doorsAround(x, y, reach)
		local list, near = self.doorList(), self.near
		if near and near.x == x and near.y == y and near.reach == reach and near.list == list then
			local same = true
			for i = 1, #near do
				if near[i].opened then same = false break end
			end
			if same and near.open == self.openCount(list) then return near end
		end
		near = { x = x, y = y, reach = reach, list = list, open = self.openCount(list) }
		for i = 1, #list do
			local door = list[i]
			local far = reach + (door.width or 48)
			local a = axis(door)
			if a and (a[4] - x) ^ 2 + (a[5] - y) ^ 2 <= far * far then near[#near + 1] = door end
		end
		self.near = near
		return near
	end

	function self.openCount(list)
		local n = 0
		for i = 1, #list do
			if list[i].opened then n = n + 1 end
		end
		return n
	end

	--- Le corps du drone tient-il ici ? Sinon, deuxième valeur : ce qui l'arrête.
	function self.free(x, y, radius, ground)
		for _, ox in ipairs({ -radius, radius }) do
			for _, oy in ipairs({ -radius, radius }) do
				local inside, id, def = self.wallAt(x + ox, y + oy)
				if not inside then return false, { kind = 'edge', x = x + ox, y = y + oy } end
				if id ~= 0 and wallBlocks(def, id)
					and (ground or (def and def.window) or not def or not overflown(x + ox, y + oy)) then
					return false, { kind = 'wall', id = id, name = def and def.name, x = x + ox, y = y + oy }
				end
			end
		end
		local door = shutDoor(x, y, radius + 3)
		if door then return false, { kind = 'door', id = door.id, name = door.class, x = door.x, y = door.y } end
		return true
	end

	--- Avance par petits pas et glisse le long des obstacles.
	function self.move(x, y, dx, dy, radius)
		local steps = math.max(1, math.ceil(math.max(math.abs(dx), math.abs(dy)) / 3))
		for _ = 1, steps do
			local ok, why = self.free(x + dx / steps, y, radius)
			if ok then x = x + dx / steps elseif dx ~= 0 and self.onBlock then self.onBlock(why) end
			ok, why = self.free(x, y + dy / steps, radius)
			if ok then y = y + dy / steps elseif dy ~= 0 and self.onBlock then self.onBlock(why) end
		end
		return x, y
	end

	--- Distance vue depuis (x, y) dans la direction `angle`, au plus `reach`. Le rayon
	-- saute de case en case (chacune lue une seule fois) ; les portes par intersection.
	function self.ray(x, y, angle, reach, ground)
		local cx, cy = math.cos(angle), math.sin(angle)
		local t = grid.tile
		local w, h = grid.size()
		local tx, ty = math.floor(x / t), math.floor(y / t)
		local sx, sy = cx > 0 and 1 or -1, cy > 0 and 1 or -1
		local ax, ay = math.abs(cx), math.abs(cy)
		local stepX, stepY = ax > 1e-9 and t / ax or math.huge, ay > 1e-9 and t / ay or math.huge
		local nextX = ax > 1e-9 and (cx > 0 and (tx + 1) * t - x or x - tx * t) / ax or math.huge
		local nextY = ay > 1e-9 and (cy > 0 and (ty + 1) * t - y or y - ty * t) / ay or math.huge
		local seen = reach
		while true do
			local r
			if nextX < nextY then
				r, nextX, tx = nextX, nextX + stepX, tx + sx
			else
				r, nextY, ty = nextY, nextY + stepY, ty + sy
			end
			if r >= reach then break end
			if tx < 0 or ty < 0 or tx >= w or ty >= h then seen = r break end
			local id = grid.getWallID(tx * t + t / 2, ty * t + t / 2)
			if id and id ~= 0 and wallHides(registry[id], id)
				and (ground or not registry[id] or not overflown(tx * t + t / 2, ty * t + t / 2)) then
				seen = math.min(reach, r + 8)
				break
			end
		end
		local near = doorsAround(x, y, reach)
		for i = 1, #near do
			local door = near[i]
			local a = axis(door)
			if a then
				local cross = cx * a[2] - cy * a[1]
				if cross > 1e-6 or cross < -1e-6 then
					local ox, oy = a[4] - x, a[5] - y
					local r = (ox * a[2] - oy * a[1]) / cross
					local along = (ox * cy - oy * cx) / cross
					if r > 0 and r + 6 < seen and math.abs(along) <= a[3] + 3 then seen = r + 6 end
				end
			end
		end
		return seen
	end

	function self.passable(x1, y1, x2, y2, ground)
		local steps = math.max(1, math.ceil(math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / 4))
		for i = 0, steps do
			if not self.free(x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps, 1, ground) then return false end
		end
		return true
	end

	function self.clearLine(x1, y1, x2, y2, ground)
		local distance = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
		if distance <= 6 then return true end
		return self.ray(x1, y1, math.atan2(y2 - y1, x2 - x1), distance - 6, ground) >= distance - 6
	end

	--- Le point au sol le plus proche (un drone ne reste pas posé sur un mur).
	function self.groundSpot(x, y, radius)
		if self.free(x, y, radius, true) then return x, y end
		for reach = 4, 64, 4 do
			for i = 0, 15 do
				local a = i * math.pi / 8
				local nx, ny = x + math.cos(a) * reach, y + math.sin(a) * reach
				if self.free(nx, ny, radius, true) then return nx, ny end
			end
		end
		return x, y
	end

	--- Trajet du drone rappelé : parcours en largeur case par case. nil si aucun passage.
	-- @return liste de centres de cases { x, y }
	function self.path(x1, y1, x2, y2, radius, limit)
		local t = grid.tile
		local w, h = grid.size()
		local sx, sy = math.floor(x1 / t), math.floor(y1 / t)
		local queue, from, head = { sy * w + sx }, { [sy * w + sx] = false }, 1
		while queue[head] and head <= (limit or 30000) do
			local node = queue[head]
			head = head + 1
			local cx, cy = node % w, math.floor(node / w)
			local px, py = cx * t + t / 2, cy * t + t / 2
			if (px - x2) ^ 2 + (py - y2) ^ 2 <= 24 ^ 2 and self.clearLine(px, py, x2, y2, true) then
				local points = {}
				while node do
					table.insert(points, 1, { x = node % w * t + t / 2, y = math.floor(node / w) * t + t / 2 })
					node = from[node]
				end
				return points
			end
			for i = 1, 4 do
				local nx, ny = cx + STEPS[i][1], cy + STEPS[i][2]
				local key = ny * w + nx
				if nx >= 0 and ny >= 0 and nx < w and ny < h and from[key] == nil
					and self.free(nx * t + t / 2, ny * t + t / 2, radius) then
					from[key] = node
					queue[#queue + 1] = key
				end
			end
		end
	end

	--- Vitre intacte la plus proche, à portée : centre de la case et sa définition.
	function self.glassNear(x, y, reach)
		local t, best = grid.tile
		local span = math.ceil(reach / t) + 1
		for ty = math.floor(y / t) - span, math.floor(y / t) + span do
			for tx = math.floor(x / t) - span, math.floor(x / t) + span do
				local cx, cy = tx * t + t / 2, ty * t + t / 2
				local d = math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2)
				if d <= reach and (not best or d < best.d) then
					local inside, id, def = self.wallAt(cx, cy)
					if inside and id ~= 0 and def and def.window and def.breakID then
						best = { x = cx, y = cy, d = d, def = def, id = id }
					end
				end
			end
		end
		return best
	end

	return self
end

return map
