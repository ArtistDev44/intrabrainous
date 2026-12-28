-- L'abri de l'injection (scripts/shelter.lua) : ni coup ni dégât, infectés figés, tirs annulés,
-- tout rendu ensuite. Le gel des acteurs du jeu lui-même ne se vérifie qu'en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local env = {}
package.loaded['scripts/global_mode'] = { listEnemyNPCs = function() return env.enemies end }
local shelter = require('scripts/shelter')

local Actor = {}
Actor.__index = Actor
function Actor:update() self.updates = self.updates + 1 end
function Actor:performMelee() self.hits = self.hits + 1 return true end
local function npc()
	local a = setmetatable({ updates = 0, hits = 0 }, Actor)
	a.body = { setLinearVelocity = function() a.halted = true end }
	return a
end

local function setup()
	local Player = { takeDamage = function(p, n) p.health = p.health - n end,
		changeHealth = function(p, n) p.health = p.health + n end,
		die = function(p) p.dead = true end, onHitMelee = function(p, _, n) p.health = p.health - n end }
	Player.__index = Player
	local player = setmetatable({ health = 100, PLAYER = true }, Player)
	_G.getPlayerActor = function() return player end
	local hunter, sleeper, stranger = npc(), npc(), npc()
	env = { player = player, hunter = hunter, stranger = stranger, enemies = { stranger }, calmed = {}, resets = 0 }
	local module = { reset = function() env.resets = env.resets + 1 end }
	env.owner = { spitter = module, exploder = module, screamer = module, deathEffects = { queue = { 1 } },
		zombies = { { actor = hunter, converted = true }, { actor = sleeper, converted = true, senses = true } },
		calmZombie = function(_, z) env.calmed[#env.calmed + 1] = z.actor end }
end

T.test('à l\'abri : aucun dégât, infectés figés, tirs et explosions annulés', function()
	setup()
	shelter.start(env.owner)
	local p = env.player
	p:takeDamage(30)
	p:onHitMelee(env.hunter, 30)
	p:changeHealth(-30)
	p:die()
	T.assertEqual(p.health, 100)
	T.assertEqual(p.dead, nil)
	p:changeHealth(5)
	T.assertEqual(p.health, 105, 'les soins passent')
	env.hunter:update(0.1)
	env.stranger:update(0.1)
	T.assertEqual(env.hunter.updates + env.stranger.updates, 0, 'figés')
	T.assertTrue(env.hunter.halted)
	T.assertFalse(env.hunter:performMelee())
	T.assertEqual(#env.calmed, 1, 'le poursuivant perd Sean')
	T.assertTrue(env.calmed[1] == env.hunter)
	T.assertEqual(env.resets, 3)
	T.assertEqual(#env.owner.deathEffects.queue, 0)
	local late = npc()
	env.enemies = { late }
	shelter.update(env.owner)
	late:update(0.1)
	T.assertEqual(late.updates, 0, 'arrivé ensuite : figé aussi')
end)

T.test('levé : tout est rendu, sans rien laisser sur les objets', function()
	setup()
	shelter.start(env.owner)
	shelter.start(env.owner)
	shelter.stop(env.owner)
	shelter.stop(env.owner)
	T.assertFalse(env.owner.sheltered)
	env.hunter:update(0.1)
	T.assertEqual(env.hunter.updates, 1)
	T.assertEqual(rawget(env.hunter, 'update'), nil)
	T.assertEqual(rawget(env.player, 'takeDamage'), nil)
	env.player:takeDamage(30)
	T.assertEqual(env.player.health, 70)
end)

T.test('enveloppé ensuite par un autre : la nôtre relaie', function()
	setup()
	shelter.start(env.owner)
	local ours = env.player.takeDamage
	env.player.takeDamage = function(self, n) return ours(self, n) end
	shelter.stop(env.owner)
	env.player:takeDamage(30)
	T.assertEqual(env.player.health, 70)
end)

os.exit(T.run() and 0 or 1)
