-- DEAD SIGNAL — le feu contre la colonie : scripts/colony_fire.lua.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

package.loaded['scripts/log'] = { write = function(s) if s:find('ERREUR') then error(s) end end }

local field = require('scripts/fungus_field')
local fire = require('scripts/colony_fire')
local settings = require('scripts/settings')

local stored = {}
settings.reset({ storage = { read = function(id) return stored[id] end, write = function(id, v) stored[id] = v end } })

-- salle de 40 × 20 cases, mur en haut (rangée 1) et cloison en colonne 20 (x = 304..320)
local function map()
	return { width = 40, height = 20, tile = 16, wall = function(x, y) return y == 1 or x == 20 end }
end

local function batch()
	local b = { calls = {} }
	function b:set(id, quad, x, y, a, sx, sy) self.calls[id] = { sx = sx, sy = sy } end
	function b:setColor() end
	return b
end

local function world(b)
	local function item(family, x, id)
		return { family = family, x = x, y = 16, angle = 0, design = 2, tint = 1,
			sprites = { { b, id, 'q', x, 16, 0, 24, 16 } } }
	end
	local items = { item('body', 100, 1), item('body', 250, 2), item('body', 340, 3) }
	local ground = { { family = 'mat', x = 110, y = 40, sprites = { { b, 4, 'q', 110, 40, 0, 16, 16 } } } }
	field.clear()
	field.load(map(), ground, items, { { family = 'crown', x = 96, y = 12, sprites = { { b, 5, 'q', 96, 12, 0, 8, 8 } } } })
	return items, ground
end

local facts = {}
local player = {
	getFact = function(_, k) return facts[k] end,
	setFact = function(_, k, v) facts[k] = v end,
}
local noises, dynamic = {}, {}
getPlayerActor = function() return player end
noise = { rayRadiusMultiplier = 0.5, SOUND_TYPES = { PERSON = 8 },
	emit = function(_, x, y, r) noises[#noises + 1] = { x = x, y = y, r = r } end }
game = { dynamicObjects = dynamic, dealExplosionDamage = function() end }
local owner = { features = { zombie = true }, modeActive = true, currentMapID = 'antidote' }

local function flame(x, y, life, spread)
	return { class = 'fire_spreading', x = x, y = y, life = life or 5, spreadList = spread }
end

local function run(seconds)
	for _ = 1, math.floor(seconds / 0.1 + 0.5) do fire.update(owner, 0.1) end
end

local function reset()
	fire.stop()
	for i = #dynamic, 1, -1 do dynamic[i] = nil end
	facts, noises, stored.feu = {}, {}, nil
	settings.reset({ storage = { read = function(id) return stored[id] end, write = function(id, v) stored[id] = v end } })
end

T.test('les flammes : le foyer, son étendue, pas les éteintes', function()
	reset()
	dynamic[1] = flame(10, 10, 0, { flame(20, 10), flame(30, 10, 0) })
	dynamic[2] = { class = 'frag_grenade', x = 1, y = 1 }
	local list = fire.flames({ dynamic[1] })
	T.assertEqual(#list, 1)
	T.assertEqual(list[1].x, 20)
end)

T.test('un Molotov brûle colonie, tapis et tranche : flammes, puis air sain et cendres', function()
	reset()
	local b = batch()
	local items = world(b)
	local before = field.airborne(100, 40)
	T.assertTrue(before > 0)
	T.assertTrue(field.onMat(110, 40))
	dynamic[1] = flame(100, 30)
	run(0.5)
	local s = fire.getState()
	T.assertTrue(#s.burning >= 2, 'en feu ' .. #s.burning)
	T.assertFalse(field.onMat(110, 40), 'le tapis ne porte plus dès qu il flambe')
	T.assertFalse(items[1].removed == true, 'la colonie tient encore pendant les flammes')
	T.assertTrue(b.calls[1].sy < 1, 'elle se recroqueville')
	T.assertTrue(#noises >= 1 and noises[1].r == 900, 'le brasier s entend')
	run(4)
	T.assertEqual(#s.burning, 0)
	T.assertTrue(items[1].removed)
	T.assertTrue(field.airborne(100, 40) < before)
	T.assertTrue(b.calls[1].sy > 0, 'une croûte noire reste')
	T.assertEqual(b.calls[4].sx, 0, 'le tapis a disparu')
	T.assertEqual(b.calls[5].sx, 0)
	T.assertTrue(#s.ash.list >= 2)
	T.assertTrue(facts.ds_burnt:find('^antidote,100,30,14') ~= nil, facts.ds_burnt)
	T.assertFalse(items[2].removed == true, 'les autres sont intactes')
end)

T.test('le feu ne traverse pas un mur', function()
	reset()
	local b = batch()
	local items = world(b)
	-- colonie en 340, flamme de l autre côté de la cloison
	T.assertTrue(fire.getState() == nil)
	fire.update(owner, 0.1)
	T.assertEqual(fire.ignite(296, 30, 40), 0 + (items[2].removed and 0 or 1), 'seulement celle de ce côté')
	T.assertFalse(items[3].burning == true)
end)

T.test('grenade : brûle ; sac d un explosif (scorchMarks = false) : non', function()
	reset()
	local b = batch()
	local items = world(b)
	fire.update(owner, 0.1)
	local function blast(marks)
		local source = { scorchMarks = marks, getCenter = function() return 100, 40 end }
		game.dealExplosionDamage(200, source, {})
	end
	blast(false)
	run(0.5)
	T.assertEqual(#fire.getState().burning, 0)
	blast(nil)
	run(4)
	T.assertTrue(items[1].removed)
	T.assertFalse(items[2].removed == true, 'portée plafonnée')
end)

T.test('sauvegarde : rejoué au chargement, en cendres, sans flammes ni bruit ; autre carte intacte', function()
	reset()
	local items = world(batch())
	dynamic[1] = flame(100, 30)
	run(5)
	dynamic[1] = nil
	local saved = facts.ds_burnt
	noises = {}
	items = world(batch())
	run(0.3)
	T.assertTrue(items[1].removed)
	T.assertEqual(#fire.getState().burning, 0)
	T.assertEqual(#noises, 0)
	T.assertTrue(#fire.getState().ash.list >= 2)
	T.assertEqual(facts.ds_burnt, saved)
	-- planque : le module s arrête puis reprend, les cendres restent
	local count = #fire.getState().ash.list
	owner.sheltered = true
	run(0.2)
	owner.sheltered = false
	run(0.2)
	T.assertEqual(#fire.getState().ash.list, count)
	owner.currentMapID = 'quarantaine'
	items = world(batch())
	run(0.3)
	owner.currentMapID = 'antidote'
	T.assertFalse(items[1].removed == true)
end)

T.test('plafonds et réglage', function()
	reset()
	local b, items = batch(), {}
	for i = 1, 30 do items[i] = { family = 'colony', x = 40 + i * 8, y = 16, angle = 0, design = 1, tint = 1, sprites = {} } end
	field.clear()
	field.load(map(), {}, items)
	fire.update(owner, 0.1)
	fire.ignite(150, 30, 200)
	T.assertEqual(fire.getState().colonies, 12)
	stored.feu = 'non'
	settings.reset({ storage = { read = function(id) return stored[id] end, write = function() end } })
	items = world(b)
	dynamic[1] = flame(100, 30)
	run(1)
	T.assertEqual(#fire.getState().burning, 0)
end)

T.test('le tapis qui écoute brûle avec sa colonie', function()
	reset()
	local items = world(batch())
	package.loaded['scripts/mycelium'] = { at = function(x)
		if x > 150 and not items[1].removed then return { item = items[1], x = 130, y = 60, r = 46 } end
	end }
	run(0.1)
	dynamic[1] = flame(170, 100)
	run(4)
	T.assertTrue(items[1].removed)
	T.assertTrue(#fire.getState().ash.list >= 4)
	package.loaded['scripts/mycelium'] = nil
end)

T.test('le creux d un mort réveillé brûle aussi, et reste noir au chargement', function()
	reset()
	local function hollow()
		local items = world(batch())
		field.remove(1)
		local m = { item = items[1] }
		package.loaded['scripts/wall_wake'] = { getState = function() return { imprints = { m } } end }
		return m
	end
	local m = hollow()
	run(0.1)
	dynamic[1] = flame(100, 34)
	run(4)
	T.assertTrue(m.burnt)
	T.assertTrue(facts.ds_burnt:find('antidote,100,30,1;') or facts.ds_burnt:find('antidote,100,30,1$'), facts.ds_burnt)
	dynamic[1] = nil
	m = hollow()
	run(0.5)
	T.assertTrue(m.burnt)
	package.loaded['scripts/wall_wake'] = nil
end)

T.test('un nid que le feu a eu laisse des cendres', function()
	reset()
	world(batch())
	local nest = { x = 500, y = 100, state = 'husk', burning = true }
	package.loaded['scripts/fungal_nests'] = { getState = function() return { list = { nest } } end }
	run(0.3)
	T.assertTrue(nest.ashed)
	T.assertEqual(#fire.getState().ash.list, 3, 'une grande plaque')
	T.assertTrue(facts.ds_burnt:find('antidote,500,100,0') ~= nil)
	package.loaded['scripts/fungal_nests'] = nil
end)

T.run()
