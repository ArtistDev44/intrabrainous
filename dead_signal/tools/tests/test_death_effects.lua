-- Tests de la file et de l'API réelle simulée des morts explosives.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local death_effects = require('scripts/death_effects')

local function cfg()
	return {
		chances = { normal = 0, sprinter = 0, tank = 1 / 3 },
		maxChainDepth = 1,
		maxQueue = 8,
		maxPerFrame = 1,
		damage = 35,
		minDamage = 8,
		radius = 110,
		armorPenetration = 0,
	}
end

local function sequence(values)
	local i = 0
	return function()
		i = i + 1
		return values[((i - 1) % #values) + 1]
	end
end

T.test('death_effects : seul le Tank peut exploser avec une chance 1/3', function()
	local state = death_effects.new(cfg(), sequence({ 0.2, 0.4, 0.1 }))
	T.assertFalse(death_effects.enqueue(state, 'normal', 10, 20, 0))
	T.assertFalse(death_effects.enqueue(state, 'sprinter', 10, 20, 0))
	T.assertTrue(death_effects.enqueue(state, 'tank', 10, 20, 0))
	T.assertFalse(death_effects.enqueue(state, 'tank', 10, 20, 0))
	T.assertTrue(death_effects.enqueue(state, 'tank', 30, 40, 0))
	T.assertEqual(#state.queue, 2)
	T.assertEqual(state.totalQueued, 2)
end)

T.test('death_effects : profondeur, plafond et FIFO bornés', function()
	local state = death_effects.new(cfg(), function() return 0 end)
	T.assertFalse(death_effects.enqueue(state, 'tank', 0, 0, 2))
	for i = 1, 20 do
		death_effects.enqueue(state, 'tank', i, i, 0)
	end
	T.assertEqual(#state.queue, 8)
	T.assertEqual(state.totalQueued, 8)
	for i = 1, 8 do
		local entry = death_effects.next(state)
		T.assertEqual(entry.x, i)
	end
	T.assertEqual(death_effects.next(state), nil)
	T.assertEqual(#state.queue, 0)
end)

local function makeApi()
	local calls = {}
	local blast = {}
	local function method(name)
		blast[name] = function(self, ...)
			calls[#calls + 1] = { name = name, self = self, args = { ... } }
		end
	end
	for _, name in ipairs({ 'setPos', 'setThrowPosition', 'assignID', 'onPlacedIntoMap',
		'setDepth', 'setZ', 'setVirtualHeight', 'setThrower',
		'setUsePhysObjectAngle', '_explode' }) do
		method(name)
	end
	local api = {
		player = { id = 'player' },
		objects = {
			create = function(id)
				T.assertEqual(id, 'frag_grenade')
				calls[#calls + 1] = { name = 'create', args = { id } }
				return blast
			end,
		},
		game = {
			addDynamicObject = function(obj)
				calls[#calls + 1] = { name = 'addDynamicObject', args = { obj } }
			end,
		},
	}
	return api, blast, calls
end

T.test('death_effects.explode : vraie séquence grenade, zone configurée, effets vanilla préservés', function()
	local api, blast, calls = makeApi()
	local ok = death_effects.explode({ category = 'tank', x = 120, y = 240, depth = 0 }, cfg(), api)
	T.assertTrue(ok)
	T.assertEqual(blast.damage, 35)
	T.assertEqual(blast.minDamage, 8)
	T.assertEqual(blast.damageAdd, 0)
	T.assertEqual(blast.blastRange, 110)
	T.assertEqual(rawget(blast, 'lightCasterHeight'), nil,
		'la personnalisation lumineuse ne doit plus être posée sur l instance')
	T.assertEqual(rawget(blast, 'createExplosionEffect'), nil,
		'l effet d explosion vanilla ne doit plus être remplacé')
	T.assertEqual(blast.shrapnelCfg.amount, 0)
	T.assertEqual(#blast.killsToAchievements, 0)
	local names = {}
	for _, call in ipairs(calls) do names[#names + 1] = call.name end
	local joined = table.concat(names, ',')
	T.assertTrue(joined:find('setPos', 1, true) ~= nil)
	T.assertTrue(joined:find('_explode', 1, true) ~= nil)
	T.assertTrue(joined:find('addDynamicObject', 1, true) ~= nil)
	local explodeIndex, dynamicIndex = nil, nil
	for i, call in ipairs(calls) do
		if call.name == '_explode' then explodeIndex = i end
		if call.name == 'addDynamicObject' then dynamicIndex = i end
	end
	T.assertTrue(explodeIndex < dynamicIndex, '_explode doit précéder addDynamicObject')
end)

T.test('death_effects.explode : dégâts fixés cible par cible, puis réglages rendus', function()
	local api, blast = makeApi()
	local hits, victims = {}, {}
	blast.onBlast = function(self, target)
		hits[target] = { self.damage, self.minDamage }
	end
	local settings = cfg()
	settings.damageFor = function(target, distance)
		if target == 'ami' then return false end
		if target == 'joueur' then return distance * 2 end
	end
	settings.onVictim = function(target) victims[#victims + 1] = target end
	T.assertTrue(death_effects.explode({ x = 1, y = 2 }, settings, api))
	for _, target in ipairs({ 'joueur', 'ami', 'lampe' }) do blast:onBlast(target, 10) end
	T.assertTableEqual(hits.joueur, { 20, 20 })
	T.assertTableEqual(hits.lampe, { 35, 8 })
	T.assertEqual(hits.ami, nil)
	T.assertTableEqual(victims, { 'joueur', 'lampe' })
	T.assertEqual(blast.damage, 35)
	T.assertEqual(blast.minDamage, 8)
end)

T.test('death_effects.explode : fongique, ni feu ni fumée ni marque ; le bruit reste', function()
	local api, blast = makeApi()
	local noised, played = 0, 0
	local before = sound
	sound = { playWorld = function() played = played + 1 end }
	local real = sound
	blast.scorchMarks = { 'decal_scorch_1' }
	blast.createExplosionEffect = function() error('effet de feu') end
	blast.playExplosionSounds = function(self)
		noised = noised + 1
		sound:playWorld(self.blastSound)
	end
	blast._explode = function(self)
		self:createExplosionEffect(1, 2)
		self:playExplosionSounds(1, 2)
	end
	local settings = cfg()
	settings.fungal = true
	T.assertTrue(death_effects.explode({ x = 1, y = 2 }, settings, api))
	T.assertEqual(noised, 1, 'le bruit entendu par les zombies reste')
	T.assertEqual(played, 0, 'frag_explode est muet')
	T.assertTrue(sound == real, 'le son du jeu est rendu')
	T.assertEqual(blast.scorchMarks, false)
	local burst = require('scripts/spore_burst')
	T.assertEqual(#burst.getState().sites, 1)
	burst.reset()
	T.assertEqual(#burst.getState().sites, 0)
	sound = before
end)

T.test('death_effects.explode : une erreur moteur est contenue', function()
	local api = {
		objects = { create = function() error('mock failure') end },
		game = {},
	}
	T.assertFalse(death_effects.explode({ x = 1, y = 2 }, cfg(), api))
end)

T.test('death_effects : des milliers de morts ne font pas fuir la file', function()
	local state = death_effects.new(cfg(), function() return 0 end)
	for i = 1, 5000 do
		death_effects.enqueue(state, 'tank', i, i, 0)
		if i % 3 == 0 then death_effects.next(state) end
		T.assertTrue(#state.queue <= 8)
	end
	while death_effects.next(state) do end
	T.assertEqual(#state.queue, 0)
end)

T.run()
