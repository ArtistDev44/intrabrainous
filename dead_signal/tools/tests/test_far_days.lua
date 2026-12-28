-- Jours et nuits du Ravitaillement éloigné (scripts/far_days.lua) : directions, objectifs, cycle.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.love = { timer = { getTime = function() return 10 end } }

local config = require('scripts/config')
local wave_director = require('scripts/wave_director')
local darkness = require('scripts/darkness')
local minimap = require('scripts/minimap')
local hud = require('scripts/hud')
local turrets = require('scripts/turrets')
local base = require('scripts/base')
local global_mode = require('scripts/global_mode')
local far_days = require('scripts/far_days')

local messages = {}
hud.message = function(text) messages[#messages + 1] = text end
local clarity
darkness.setClarity = function(v) clarity = v end
darkness.inCutscene = function() return false end
global_mode.isWalkable = function() return true end
local turretState
turrets.getState = function() return turretState end

local function seeded(seed)
	local n = seed
	return function() n = (n * 16807) % 2147483647; return n / 2147483647 end
end

-- Une carte de 5440 x 3456 px, base au centre.
local BX, BY = 2720, 1728
local points = {}
for x = 80, 5360, 160 do
	for y = 80, 3376, 160 do points[#points + 1] = { x = x, y = y, d = 1 } end
end
local arrivals = { { x = BX, y = BY - 900 }, { x = BX + 900, y = BY }, { x = BX, y = BY + 900 }, { x = BX - 900, y = BY } }

local function newOwner()
	local owner = { modeActive = true, features = { night = true }, scavenge = { reachable = points, spots = {} },
		rng = seeded(7), spawnPoints = arrivals, zombies = {}, currentWorldObj = {}, px = BX, py = BY,
		guards = 0, drops = 0 }
	owner.director = wave_director.new(config.waves, seeded(3))
	owner.director:start()
	function owner:getPlayerPos() return self.px, self.py end
	function owner:spawnZombieAt(_, x, y) self.guards = self.guards + 1; return { x = x, y = y } end
	function owner:spawnSupplyDrop() self.drops = self.drops + 1 end
	return owner
end

T.test('les directions annoncées ont des arrivées, et changent d\'une nuit à l\'autre', function()
	local some = far_days.feasible({ arrivals[1], arrivals[2] }, BX, BY, 500, 1500)
	T.assertEqual(#some, 2)
	T.assertEqual(some[1].id, 'n'); T.assertEqual(some[2].id, 'e')
	T.assertEqual(#far_days.feasible({ { x = BX + 100, y = BY } }, BX, BY, 500, 1500), 0)
	local rng, previous = seeded(11), nil
	for _ = 1, 40 do
		local picked = far_days.pickDirections(rng, far_days.DIRECTIONS, 2, previous)
		T.assertEqual(#picked, 2)
		T.assertTrue(picked[1].id ~= picked[2].id)
		if previous then T.assertTrue(picked[1].id ~= previous.id) end
		previous = picked[1]
	end
end)

T.test('les objectifs sont dehors, dégagés, dans le secteur demandé et loin des caches', function()
	local rng = seeded(5)
	for _, sector in ipairs({ 'n', 'e', 's', 'w' }) do
		local spot = far_days.place(rng, points, BX, BY, sector, function() return true end, {})
		T.assertEqual(spot.sector, sector)
		T.assertTrue(math.max(math.abs(spot.x - BX) / 2640, math.abs(spot.y - BY) / 1648) >= config.farDays.outer)
	end
	local cache = { x = 80, y = 1680 }
	for _ = 1, 50 do
		local spot = far_days.place(rng, points, BX, BY, 'w', function() return true end, { cache })
		T.assertTrue((spot.x - cache.x) ^ 2 + (spot.y - cache.y) ^ 2 >= 112 ^ 2)
	end
	T.assertEqual(far_days.place(rng, points, BX, BY, 'n', function() return false end, {}), nil)
end)

T.test('la nuit tombe à la fin du jour et se lève au matin', function()
	T.assertEqual(far_days.nightLevel(true, 0, 0, false), 1)
	T.assertEqual(far_days.nightLevel(false, 60, 30, false), 0)
	T.assertEqual(far_days.nightLevel(false, 10, 80, false), 0.5)
	T.assertEqual(far_days.nightLevel(false, 90, 0, false), 1)
	T.assertEqual(far_days.nightLevel(false, 90, 0, true), 0)
	T.assertEqual(far_days.clock(65.2), '1:06')
end)

T.test('jour, nuit, directions imposées et jour suivant', function()
	far_days.stop()
	turretState, messages = nil, {}
	local owner = newOwner()
	far_days.update(owner, 0.1)
	T.assertEqual(owner.director.timer, config.farDays.firstDay)
	local state = far_days.getState()
	T.assertEqual(#state.directions, 1)
	T.assertEqual(clarity, 1)
	T.assertTrue(state.objective ~= nil)
	T.assertEqual(#minimap.marks.attacks, 1)
	T.assertTrue(minimap.marks.objective ~= nil)
	T.assertEqual(#far_days.panelLines(), 4)
	-- la vague commence : l'événement porte la direction annoncée
	owner.director.state = wave_director.STATE.SPAWNING
	owner.director.wave = 1
	local ev = { type = 'wave_start', wave = 1, directional = false, angle = 1 }
	far_days.onEvent(owner, ev)
	T.assertTrue(ev.directional)
	T.assertEqual(ev.angle, state.directions[1].angle)
	far_days.update(owner, 0.1)
	T.assertEqual(clarity, 0)
	-- jour suivant : minuterie longue, nouvelle annonce
	owner.director.state = wave_director.STATE.INTERMISSION
	owner.director.timer = config.waves.intermissionTime
	far_days.onEvent(owner, { type = 'intermission_start' })
	T.assertEqual(owner.director.timer, config.farDays.day)
	far_days.update(owner, 0.1)
	T.assertEqual(#state.directions, 1)
end)

T.test('deux côtés à partir de la nuit 4, par paquets', function()
	far_days.stop()
	local owner = newOwner()
	owner.director.wave = 3
	owner.director.state = wave_director.STATE.INTERMISSION
	far_days.update(owner, 0.1)
	local state = far_days.getState()
	T.assertEqual(#state.directions, 2)
	far_days.onEvent(owner, { type = 'wave_start', wave = 4 })
	local seen = {}
	for i = 1, config.farDays.group * 2 do
		far_days.onEvent(owner, { type = 'spawn' })
		seen[i] = owner.waveAngle
	end
	T.assertEqual(seen[1], state.directions[1].angle)
	T.assertEqual(seen[config.farDays.group + 1], state.directions[2].angle)
end)

T.test('objectif : rester dans le cercle, des gardes, puis la récompense', function()
	far_days.stop()
	local b = base.new(BX, BY, function() return true end)
	b.segments[1].hp = 1
	turretState = { scrap = 0, stock = { mg = 0, blast = 0, scan = 0 }, base = b, list = {} }
	local owner = newOwner()
	far_days.update(owner, 0.1)
	local o = far_days.getState().objective
	T.assertEqual(o.kind, 'generator')
	far_days.update(owner, 1)
	T.assertEqual(o.progress, 0) -- trop loin
	owner.px, owner.py = o.x, o.y
	far_days.update(owner, 6)
	T.assertEqual(o.progress, 0.5)
	T.assertEqual(owner.guards, config.farDays.guards)
	far_days.update(owner, 6)
	T.assertTrue(o.done)
	T.assertEqual(turretState.scrap, config.farDays.scrap.generator)
	T.assertEqual(b.segments[1].hp, base.wallMax(b))
	T.assertEqual(minimap.marks.objective, nil)
	far_days.update(owner, 1)
	T.assertEqual(far_days.getState().objective, o) -- pas de nouveau avant le matin
	-- le lendemain : un autre objectif, la radio, qui largue des munitions et un kit
	far_days.onEvent(owner, { type = 'intermission_start' })
	owner.director.state = wave_director.STATE.INTERMISSION
	far_days.update(owner, 0.1)
	local radio = far_days.getState().objective
	T.assertEqual(radio.kind, 'radio')
	owner.px, owner.py = radio.x, radio.y
	far_days.update(owner, 30)
	T.assertEqual(owner.drops, 1)
	T.assertEqual(turretState.stock.mg + turretState.stock.blast + turretState.stock.scan, 1)
end)

T.test('sans ravitaillement éloigné ou mort : rien, et le noir est rendu', function()
	far_days.stop()
	local owner = newOwner()
	far_days.update(owner, 0.1)
	owner.scavenge = nil
	clarity = nil
	far_days.update(owner, 0.1)
	T.assertEqual(far_days.getState(), nil)
	T.assertEqual(minimap.marks, nil)
	T.assertEqual(clarity, 0)
end)

T.test('mini-carte : un objectif hors champ reste au bord', function()
	local dx, dy, near = minimap.place(300, -400, 90, 100)
	T.assertTrue(not near); T.assertEqual(dx, 60); T.assertEqual(dy, -80)
end)

T.test('quartiers : objectifs au lieu logique, rue nommée depuis la base', function()
	local places = require('scripts/places')
	local map = places.of('quarantine')
	local near = {}
	for x = 80, 5360, 32 do
		for y = 80, 3376, 32 do near[#near + 1] = { x = x, y = y } end
	end
	for kind, anchors in pairs(map.objectives) do
		for i = 0, #anchors - 1 do
			local spot = far_days.placeAt(function() return i / #anchors end, map, kind, near,
				function() return true end, {})
			local place = places.byID(map, spot.place)
			T.assertTrue(places.at(map, spot.x, spot.y) == place, kind .. ' dans son lieu')
		end
	end
	T.assertEqual(far_days.placeAt(math.random, map, 'radio', near, function() return false end, {}), nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
