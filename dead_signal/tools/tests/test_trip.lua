-- Zombies qui trébuchent en courant (scripts/trip.lua). Le goon et ses états sont imités.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local trip = require('scripts/trip')
local config = require('scripts/config')
local cfg = config.trip

local sounds = {}
_G.sound = { playWorld = function(_, name) sounds[#sounds + 1] = name end }
trip.rng = function() return 0 end

local function newZombie(owner, category)
	local npc = { x = 300, y = 0, state = { id = 'goon_alert' }, trips = 0, said = 0 }
	function npc:getCenter() return self.x, self.y end
	function npc:getState() return self.state end
	function npc:attemptTalk() self.said = self.said + 1 end
	function npc:goToTripped()
		self:attemptTalk('goon_stumbled')
		self.trips = self.trips + 1
		self.state = { id = 'goon_combat_tripped', doForwardTrip = function() self.forward = true end }
	end
	local z = { actor = npc, category = category or 'sprinter' }
	owner.zombies[#owner.zombies + 1] = z
	return npc, z
end

local function newOwner()
	return { horde = {}, zombies = {},
		isDormantZombie = function(_, z) return z.dormant == true end,
		isZombieBusy = function() return false end }
end

--- Une demi-seconde de jeu ; chaque zombie debout avance de speed px/s.
local function run(owner, seconds, speed)
	for _ = 1, math.floor(seconds / 0.5 + 0.5) do
		for _, z in ipairs(owner.zombies) do
			if z.actor.state.id == 'goon_alert' then z.actor.x = z.actor.x + (speed or 100) * 0.5 end
			if z.actor.x > 700 then z.actor.x = z.actor.x - 400 end
		end
		trip.update(owner, 0.5, 0, 0)
	end
end

local function down(owner)
	local n = 0
	for _, z in ipairs(owner.zombies) do
		if z.actor.state.id ~= 'goon_alert' then n = n + 1 end
	end
	return n
end

T.test('un coureur tombe vers l\'avant, avec un son, sans réplique d\'humain', function()
	local owner = newOwner()
	local npc = newZombie(owner)
	sounds = {}
	run(owner, 2, 100)
	T.assertEqual(npc.trips, 1)
	T.assertTrue(npc.forward)
	T.assertEqual(sounds[1], 'body_fall')
	T.assertEqual(npc.said, 0)
	npc:attemptTalk()
	T.assertEqual(npc.said, 1, 'la parole est rendue')
end)

T.test('jamais deux à la fois, puis un répit', function()
	local owner = newOwner()
	for _ = 1, 6 do newZombie(owner) end
	run(owner, 5)
	T.assertEqual(down(owner), 1)
	local first
	for _, z in ipairs(owner.zombies) do
		if z.actor.state.id ~= 'goon_alert' then first = z.actor end
	end
	first.state = { id = 'goon_alert' } -- relevé
	run(owner, cfg.cooldown - 1)
	T.assertEqual(down(owner), 0)
	run(owner, 3)
	T.assertEqual(down(owner), 1)
	T.assertEqual(first.trips, 1, 'pas le même de sitôt')
end)

T.test('ni tank, ni explosif, ni immobile, ni endormi, ni au contact, ni très loin', function()
	local owner = newOwner()
	local still = {}
	for _, category in ipairs({ 'tank', 'exploder', 'screamer', 'spitter' }) do
		still[#still + 1] = newZombie(owner, category)
	end
	local asleep, z = newZombie(owner)
	z.dormant = true
	run(owner, 30)
	for _, npc in ipairs(still) do T.assertEqual(npc.trips, 0) end
	T.assertEqual(asleep.trips, 0)
	owner = newOwner()
	local slow = newZombie(owner)
	run(owner, 15, 20)
	T.assertEqual(slow.trips, 0)
	for _, x in ipairs({ 10, 5000 }) do
		owner = newOwner()
		local npc = newZombie(owner)
		for i = 1, 20 do npc.x = x + i % 2 * 40; trip.update(owner, 0.5, 0, 0) end
		T.assertEqual(npc.trips, 0)
	end
end)

T.test('rare ; plus fréquent près d\'un mort ; rien en pause', function()
	local owner = newOwner()
	local npc = newZombie(owner)
	trip.rng = function() return cfg.chance.sprinter end -- au-dessus de chance * 0,5 s
	run(owner, 10)
	T.assertEqual(npc.trips, 0)
	for x = 300, 700, 40 do trip.noteCorpse(owner, x, 0) end
	run(owner, 2)
	T.assertEqual(npc.trips, 1)
	trip.rng = function() return 0 end
	owner = newOwner()
	npc = newZombie(owner)
	for i = 1, 20 do npc.x = 300 + i * 50; trip.update(owner, 0, 0, 0) end
	T.assertEqual(npc.trips, 0)
end)

T.test('nouvelle partie : l\'état repart de zéro', function()
	local owner = newOwner()
	newZombie(owner)
	run(owner, 2)
	trip.noteCorpse(owner, 1, 1)
	owner.horde, owner.zombies = {}, {}
	local npc = newZombie(owner)
	run(owner, 2)
	T.assertEqual(npc.trips, 1)
end)

T.run()
