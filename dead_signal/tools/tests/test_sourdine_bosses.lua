-- La couche des boss de la campagne (scripts/sourdine_bosses.lua), avec le vrai boss.lua.
-- L'arène et la physique ne se vérifient qu'en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local say = print
_G.print = function() end

_G.actor = { DAMAGE_TYPE = { BULLET = 1, EXPLOSION = 2, MELEE = 3, LETHAL = 4, FIRE = 6 } }
package.loaded['scripts/audio_director'] = { play = function() end }
package.loaded['scripts/hud'] = { message = function() end }
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/zombie_types'] = { applyVisual = function() end, setSwell = function() end }
_G.getPlayerActor = function() return nil end

local data = require('scripts/boss_data')
local boss = require('scripts/boss')
local layer = require('scripts/sourdine_bosses')

local function zombie(x, y)
	local npc = { hp = 300, x = x, y = y }
	npc.body = { setPosition = function(_, a, b) npc.x, npc.y = a, b end }
	function npc:setMaxHealth(v) self.max = v end
	function npc:setHealth(v) self.hp = v end
	function npc:getHealth() return self.hp end
	function npc:getCenter() return self.x, self.y end
	function npc:getLookNormal() return 1, 0 end
	function npc:isDead() return self.hp <= 0 end
	function npc:getState() self.state = self.state or {} return self.state end
	function npc:takeDamage(amount) self.hp = self.hp - amount end
	return npc
end

local function game_()
	local owner = { zombies = {}, spawnPoints = {}, director = { score = 0, noteActivity = function() end } }
	owner.makeRng = function() return function() return 0 end end
	-- comme le contrôleur : un point trop proche du joueur est refusé
	function owner:spawnZombie() return nil end
	function owner:spawnZombieAt(category, x, y)
		local z = { actor = zombie(x, y), category = category, wave = 1 }
		self.zombies[#self.zombies + 1] = z
		return z
	end
	function owner:setZombiePace() end
	function owner:getPlayerPos() return 400, 100 end
	function owner:spawnSupplyDrop() end
	return owner
end

local function tourner(owner, secondes)
	for _ = 1, secondes * 10 do
		boss.update(owner, 0.1)
		layer.update(owner, 0.1)
	end
end

local function reset(owner)
	layer.arreter(owner)
	layer.morts = {}
	if owner then boss.reset(owner) end
end

local AT = { x = 120, y = 80 }

local function lancer(owner, scene, events, extra)
	local opts = { arrivee = AT, surEvenement = function(n, _, v) events[#events + 1] = { n, v } end }
	for k, v in pairs(extra or {}) do opts[k] = v end
	return layer.lancer(owner, scene, opts)
end

T.test('refuse une scène inconnue et une partie sans directeur', function()
	reset()
	T.assertFalse(layer.lancer(game_(), 'c1s1'))
	local owner = game_()
	owner.director = nil
	T.assertFalse(layer.lancer(owner, 'c2s6'))
	T.assertEqual(layer.enCours(), nil)
end)

T.test('la Couveuse arrive au point de l\'arène, réglée pour la scène, puis est vaincue', function()
	reset()
	local owner, events = game_(), {}
	local original = owner.spawnZombie
	T.assertTrue(lancer(owner, 'c2s6', events))
	tourner(owner, 2)
	local b = owner.boss.active[1]
	T.assertEqual(b.def.id, 'couveuse')
	T.assertEqual(b.z.actor.x, AT.x)
	T.assertEqual(b.def.params.maxBrood, 6)
	T.assertEqual(data.byID.couveuse.params.maxBrood, 9, 'les vagues ne changent pas')
	T.assertEqual(owner.spawnZombie, original, 'apparition rendue')
	T.assertEqual(events[1][1], 'arrive')
	T.assertFalse(layer.vaincu('c2s6'))
	b.z.actor.hp = math.floor(b.maxHealth * 0.2)
	tourner(owner, 1)
	T.assertEqual(events[2][2], 0.66)
	T.assertEqual(events[3][2], 0.33)
	T.assertEqual(#events, 3, 'chaque palier une seule fois')
	b.z.actor.hp = 0
	boss.onKill(owner, b.z)
	tourner(owner, 1)
	T.assertTrue(layer.vaincu('c2s6'))
	T.assertTrue(layer.termine('c2s6'))
	T.assertEqual(events[#events][1], 'vaincu')
end)

T.test('dans les scènes, les pouvoirs repris aux boss retirés sont coupés', function()
	for scene, off in pairs({ c2s6 = { 'spores' }, c3s5 = { 'charge', 'reseal' } }) do
		reset()
		local owner = game_()
		lancer(owner, scene, {})
		tourner(owner, 2)
		local b = owner.boss.active[1]
		for _, key in ipairs(off) do
			T.assertEqual(b.def.params[key], false, scene .. ' ' .. key)
			T.assertTrue(data.byID[b.def.id].params[key], 'les vagues gardent ' .. key)
		end
		b.z.actor.hp, b.burned = math.floor(b.maxHealth * 0.3), b.maxHealth
		tourner(owner, 30)
		T.assertFalse(b.cloudy or false)
		if scene == 'c3s5' then T.assertEqual(b.phase, 'chase', 'pas de charge') end
		if scene == 'c3s5' then T.assertTrue(b.broken, 'pas de ressoudure') end
		reset(owner)
	end
end)

T.test('le boss aide le joueur après plusieurs morts, sans descendre sous le plancher', function()
	T.assertEqual(layer.facteur(0), 1)
	T.assertEqual(layer.facteur(1), 1)
	T.assertNear(layer.facteur(2), 0.85)
	T.assertNear(layer.facteur(9), 0.7)
	reset()
	local owner = game_()
	lancer(owner, 'c3s5', {})
	tourner(owner, 2)
	local full = owner.boss.active[1].maxHealth
	owner.playerDead = true
	layer.update(owner, 0.1)
	T.assertEqual(layer.morts.c3s5, 1)
	T.assertEqual(layer.enCours(), nil)
	boss.reset(owner)
	owner = game_()
	lancer(owner, 'c3s5', {}, { morts = 2 })
	tourner(owner, 2)
	local b = owner.boss.active[1]
	T.assertEqual(b.maxHealth, math.floor(full * 0.85 + 0.5))
	T.assertEqual(b.z.actor.hp, b.maxHealth)
end)

T.test('un boss perdu revient blessé, puis la scène continue sans lui', function()
	reset()
	local owner, events = game_(), {}
	lancer(owner, 'c3s5', events)
	tourner(owner, 2)
	local first = owner.boss.active[1]
	first.z.actor.hp = math.floor(first.maxHealth * 0.6)
	tourner(owner, 1)
	for _ = 1, layer.RELANCES do
		owner.zombies = {} -- retiré sans mourir
		tourner(owner, 4)
		local b = owner.boss.active[1]
		T.assertTrue(b ~= nil and b ~= first, 'relancé')
		T.assertNear(b.z.actor.hp / b.maxHealth, 0.6, 0.01)
	end
	owner.zombies = {}
	tourner(owner, 4)
	T.assertTrue(layer.termine('c3s5'))
	T.assertFalse(layer.vaincu('c3s5'))
	T.assertEqual(events[#events][1], 'abandonne')
end)

T.test('une panne de boss.lua ne bloque pas la scène', function()
	reset()
	local owner = game_()
	owner.spawnZombieAt = function() error('panne') end
	lancer(owner, 'c2s6', {})
	tourner(owner, 20)
	T.assertTrue(layer.termine('c2s6'))
	T.assertEqual(rawget(owner, 'boss'), nil)
end)

_G.print = say
os.exit(T.run() and 0 or 1)
