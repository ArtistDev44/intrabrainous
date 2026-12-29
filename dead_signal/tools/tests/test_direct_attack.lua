-- DEAD SIGNAL — en chasse, un zombie va droit sur le joueur et frappe : ni encerclement, ni place
-- choisie devant lui, ni attente, ni distance gardée. Au contact, les corps se serrent côte à côte.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
local controller = require('scripts/controller')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local global_mode = require('scripts/global_mode')
local species = require('scripts/species')
local screamer = require('scripts/screamer')
config.debug = false

local PX, PY = 1000, 1000
local KINDS = { 'normal', 'soldier', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer', 'crawler' }
local player, open
global_mode.isWalkable = function(x, y) return open(x, y) end
species.walkable = global_mode.isWalkable

local function reset()
	player = { x = PX, y = PY }
	function player:getCenter() return self.x, self.y end
	_G.getPlayerActor = function() return player end
	open = function() return true end
	controller.zombies, controller.horde, controller.hordeSeq = {}, nil, 0
	controller.hordeSlowApplied, controller.gameTime, controller.chaseCursor = 1, 0, 0
	controller.sightCursor, controller.mode = 0, 'global'
	controller.currentMapID, controller.currentWorldObj = 'iv2_map3', nil
	controller.features = { zombie = true }
	controller.director, controller.screamer, controller.spitter, controller.exploder = nil, nil, nil, nil
	controller.sheltered, controller.playerDead, controller.hunt = false, false, nil
end

local function add(x, y, kind)
	local npc = { x = x, y = y, health = 100, meleeRange = 33, hitboxW = 24, writes = 0 }
	npc.grid = { worldToGrid = function(_, wx, wy) return math.ceil(wx / 16), math.ceil(wy / 16) end }
	npc.body = {
		getPosition = function() return npc.x, npc.y end,
		setPosition = function(_, nx, ny) npc.x, npc.y = nx, ny end,
	}
	function npc:getCenter() return self.x, self.y end
	function npc:setDestPos(gx, gy) self.gx, self.gy, self.writes = gx, gy, self.writes + 1 end
	function npc:getTargetPos() return self.gx, self.gy end
	function npc:setPathUseDelay(v) self.pathUseDelay = v end
	function npc:setTargetViewAngleOverride() end
	function npc:runVerifiedRaycast(x1, y1) return open(x1, y1) end
	if kind == 'crawler' then npc.__dsMaim = 'crawl' elseif kind == 'soldier' then npc.__dsSoldier = true end
	local category = (kind == 'crawler' or kind == 'soldier') and 'normal' or kind or 'normal'
	local z = { actor = npc, category = category, wave = 1 }
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, category, x, y, true)
	return z, npc
end

local function dist(npc) return math.sqrt((npc.x - player.x) ^ 2 + (npc.y - player.y) ^ 2) end

--- Marche simulée vers la destination demandée ; each(z, distance, pas) à chaque image.
local function play(seconds, each, speed)
	for _ = 1, seconds / 0.05 do
		controller.gameTime = controller.gameTime + 0.05
		controller:updateHorde(0.05)
		for _, z in ipairs(controller.zombies) do
			local npc = z.actor
			local moved = 0
			npc.pathUseDelay = math.max(0, (npc.pathUseDelay or 0) - 0.05)
			if npc.gx and npc.pathUseDelay <= 0 and dist(npc) > 32 then
				-- dans la case du joueur, il va sur le joueur lui-même
				local tx, ty = npc.gx * 16 - 8, npc.gy * 16 - 8
				if npc.gx == math.ceil(player.x / 16) and npc.gy == math.ceil(player.y / 16) then
					tx, ty = player.x, player.y
				end
				local dx, dy = tx - npc.x, ty - npc.y
				local left = math.sqrt(dx * dx + dy * dy)
				moved = math.min(left, (speed or 80) * 0.05)
				if left > 0 then npc.x, npc.y = npc.x + dx / left * moved, npc.y + dy / left * moved end
			end
			if each then each(z, dist(npc), moved) end
		end
	end
end

T.test('huit zombies de chaque espèce, du même côté : tout droit, sans une image d arrêt', function()
	for _, kind in ipairs(KINDS) do
		reset()
		local start, length, idle, arrived = {}, {}, 0, {}
		for i = 1, 8 do
			local _, npc = add(PX + 190 + i * 8, PY - 90 + i * 20, kind)
			start[npc], length[npc] = dist(npc), 0
		end
		play(6, function(z, d, moved)
			local npc = z.actor
			if d <= 40 then arrived[npc] = true end
			if not arrived[npc] then
				length[npc] = length[npc] + moved
				if moved == 0 then idle = idle + 1 end
			end
			T.assertTrue(npc.x > PX - 5 or arrived[npc], kind .. ' : passé derrière le joueur avant de frapper')
		end)
		T.assertEqual(idle, 0, kind .. ' : images à l arrêt')
		for npc, from in pairs(start) do
			T.assertTrue(arrived[npc], kind .. ' : jamais au contact')
			T.assertTrue(length[npc] <= (from - 32) * 1.05, kind .. ' : détour ' .. length[npc] .. ' pour ' .. from)
		end
	end
end)

T.test('la destination est la case du joueur, pour tous et tout de suite', function()
	reset()
	for i = 1, 6 do add(PX + 100 + i * 20, PY + i * 15, KINDS[i]) end
	play(0.1)
	for _, z in ipairs(controller.zombies) do
		T.assertEqual(z.actor.gx, math.ceil(PX / 16), z.category)
		T.assertEqual(z.actor.gy, math.ceil(PY / 16), z.category)
	end
end)

T.test('couloir : personne ne vise un mur', function()
	reset()
	open = function(_, y) return math.abs(y - PY) <= 20 end
	for i = 1, 6 do add(PX + 90 + i * 20, PY - 5 + i) end
	play(5, function(z) T.assertTrue(math.abs(z.actor.y - PY) <= 20) end)
	for _, z in ipairs(controller.zombies) do T.assertTrue(dist(z.actor) <= 60) end
end)

T.test('60 zombies autour du joueur : destinations par image plafonnées', function()
	reset()
	for i = 1, 60 do add(PX + 80 + i * 2, PY + (i % 12) * 10) end
	local last, frame, old = 0, 0, horde_ai.glueSetDest
	horde_ai.glueSetDest = function(...) frame = frame + 1 return old(...) end
	local ok, err = pcall(play, 3, function(z)
		if z == controller.zombies[60] then last, frame = math.max(last, frame), 0 end
	end)
	horde_ai.glueSetDest = old
	T.assertTrue(ok, tostring(err))
	T.assertTrue(last > 0 and last <= config.horde.maxPathWritesPerFrame, 'max ' .. last)
end)

-- --- Au contact : côte à côte ------------------------------------------------------

local function crowd(n, spot)
	reset()
	local list = {}
	for i = 1, n do
		local _, npc = add(spot(i))
		list[i] = npc
	end
	return list
end

local function closest(list)
	local best = math.huge
	for i = 1, #list do for j = i + 1, #list do
		best = math.min(best, math.sqrt((list[i].x - list[j].x) ^ 2 + (list[i].y - list[j].y) ^ 2))
	end end
	return best
end

T.test('empilés au contact : ils se serrent côte à côte, de leur côté, toujours à portée', function()
	local list = crowd(5, function(i) return PX + 31, PY + i * 0.1 end)
	for _ = 1, 180 do
		local before = {}
		for i, npc in ipairs(list) do before[i] = { npc.x, npc.y } end
		controller:updateContactDistance()
		for i, npc in ipairs(list) do
			T.assertTrue(math.sqrt((npc.x - before[i][1]) ^ 2 + (npc.y - before[i][2]) ^ 2)
				<= 2, 'jamais un saut')
		end
	end
	T.assertTrue(closest(list) >= 18, 'écart ' .. closest(list))
	for _, npc in ipairs(list) do T.assertTrue(dist(npc) <= 33, 'à portée de frappe : ' .. dist(npc)) end
end)

T.test('seul, ou déjà à côté des autres : personne ne bouge ; jamais dans un mur', function()
	local one = crowd(1, function() return PX + 31, PY end)[1]
	controller:updateContactDistance()
	T.assertEqual(one.y, PY)
	local two = crowd(2, function(i) return PX + (i == 1 and 31 or -31), PY end)
	controller:updateContactDistance()
	T.assertTrue(two[1].y == PY and two[2].y == PY)
	local wall = crowd(3, function(i) return PX + 31, PY + i * 0.1 end)
	open = function(_, y) return math.abs(y - PY) < 8 end
	for _ = 1, 120 do controller:updateContactDistance() end
	for _, npc in ipairs(wall) do T.assertTrue(math.abs(npc.y - PY) < 8) end
end)

T.test('celui qui enfonce une porte garde sa place', function()
	local list = crowd(2, function(i) return PX + 40, PY + i * 0.1 end)
	controller.zombies[1].doorGoal = { x = PX + 20, y = PY }
	local y = list[1].y
	for _ = 1, 30 do controller:updateContactDistance() end
	T.assertEqual(list[1].y, y)
end)

-- --- Le hurleur : il ne s'arrête que pour crier --------------------------------------

T.test('hurleur : entre deux cris il avance, même en vue du joueur', function()
	reset()
	local api = screamer.new(config.screamer, { emit = function() return true end })
	local _, npc = add(PX + 200, PY, 'screamer')
	_G.world = { BITMASK_WORLD = 1 }
	player.runGenericRaycastNoObject = function() return {} end
	local calls, idle = 0, 0
	for _ = 1, 20 * 12 do
		npc.pathUseDelay = math.max(0, (npc.pathUseDelay or 0) - 0.05)
		api:update(0.05, { zombies = controller.zombies, player = player })
		if api:isBusy(npc) then calls = calls + 0.05 elseif npc.pathUseDelay > 0 then idle = idle + 0.05 end
	end
	_G.world = nil
	T.assertTrue(calls > 0, 'il crie bien')
	T.assertTrue(calls <= config.screamer.windup + config.screamer.screamTime + 0.2, 'arrêté ' .. calls .. ' s')
	T.assertTrue(idle <= 0.1, 'à l arrêt sans crier : ' .. idle)
end)

-- --- La réservation de case du jeu, avec son vrai code -------------------------------

local ROOT = '../../../_reference/game_extracted/game/'
T.test('jeu : la case du joueur, déjà prise, n est plus décalée en chasse', function()
	local file = io.open(ROOT .. 'world/actor_tile_occupancy.lua', 'rb')
	if not file then return end -- code du jeu extrait absent (jamais distribué)
	file:close()
	local queued = {}
	-- ses autres globales ne servent pas ici : des objets inertes
	local meta = { __call = function(self) return setmetatable({}, getmetatable(self)) end }
	meta.__index = function(t, key)
		local value = setmetatable({}, meta)
		rawset(t, key, value)
		return value
	end
	local env = setmetatable({}, { __index = function(t, key)
		if _G[key] ~= nil then return _G[key] end
		return meta.__index(t, key)
	end })
	env.world = { PATHFIND_TILE_STATE = { FREE = 0, WALKABLE = 1, OBSTRUCTED = 2, DOOR = 3 } }
	local chunk = assert(loadfile(ROOT .. 'world/actor_tile_occupancy.lua'))
	setfenv(chunk, env)()
	local grid = { getTileIndex = function(_, x, y) return y * 100 + x end }
	local class
	for _, value in pairs(env) do
		if type(value) == 'table' and rawget(value, 'adjustDestinationCoords') then class = value end
	end
	T.assertTrue(class ~= nil, 'classe du jeu trouvée')
	local occupancy = setmetatable({ gridW = 90, gridH = 90, grid = grid,
		reserved = setmetatable({}, { __index = function() return 0 end }),
		pathfindingGrid = setmetatable({}, { __index = function() return 0 end }) }, { __index = class })
	local function goon()
		local npc = { grid = grid }
		function npc:getTileOccupancy() return occupancy end
		function npc:reserveDestinationIndex(index)
			self:unreserveDestinationCoordinates()
			self.pathResIdx = index
			occupancy.reserved[index] = occupancy.reserved[index] + 1
		end
		function npc:unreserveDestinationCoordinates()
			if self.pathResIdx then
				occupancy.reserved[self.pathResIdx] = occupancy.reserved[self.pathResIdx] - 1
				self.pathResIdx = nil
			end
		end
		return npc
	end
	-- base_goon_state.addToPathQueue (src 285) : décale, demande le chemin, réserve
	local function path(npc)
		local x, y = npc:getTileOccupancy():adjustDestinationCoords(40, 40)
		queued[#queued + 1] = { x, y }
		npc:reserveDestinationIndex(grid:getTileIndex(x, y))
		return x, y
	end
	path(goon())
	local x, y = path(goon())
	T.assertTrue(math.max(math.abs(x - 40), math.abs(y - 40)) == 2, 'témoin : le jeu décale le deuxième')
	for _ = 1, 8 do
		local npc = goon()
		horde_ai.glueSimplify(npc)
		x, y = path(npc)
		T.assertTrue(x == 40 and y == 40, 'en chasse : ' .. x .. ',' .. y)
		T.assertEqual(npc.pathResIdx, nil, 'il ne réserve rien')
	end
	local calm = goon()
	horde_ai.glueSimplify(calm)
	calm.__dsSenses = true
	x, y = path(calm)
	T.assertTrue(x ~= 40 or y ~= 40, 'aux aguets, le jeu garde la main')
	T.assertTrue(calm.pathResIdx ~= nil)
	calm.__dsSenses = false
	path(calm)
	T.assertEqual(calm.pathResIdx, nil, 'sa réservation est rendue quand il chasse')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
