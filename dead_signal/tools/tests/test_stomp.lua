-- DEAD SIGNAL — zombie à terre : coup de crosse, et « Achever » par l'interaction du jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local config = require('scripts/config')
local zombie_anim = require('scripts/zombie_anim')
local downed = require('scripts/downed')
local shove = require('scripts/shove')
local bite = require('scripts/bite')
local stomp = require('scripts/stomp')

_G.actor = { DAMAGE_TYPE = { BULLET = 1, MELEE = 2, EXPLOSION = 3, LETHAL = 4, FIRE = 5 } }

local player, qte, free
_G.getPlayerActor = function() return player end
bite.free = function() return free end
bite.getState = function() return nil end
shove.getState = function() return qte end
zombie_anim.clearLine = function() return true end

local function zombie(x)
	local npc = { animVar = 'v', avatar = {}, health = 70, maxHealth = 70, x = x, y = 0, deaths = 0, blood = 0 }
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	function npc:createBlood() self.blood = self.blood + 1 end
	function npc:die() if not self.dead then self.dead, self.deaths = true, self.deaths + 1 end end
	function npc:knockUnconscious() self.unconscious = true end
	function npc:updateBodyInteractionState(on) self.INTERACT = on end
	function npc:takeDamage(amount, kind)
		if kind == actor.DAMAGE_TYPE.MELEE and self.health - amount <= 0 then return self:knockUnconscious() end
		self.health = math.max(0, self.health - amount)
		if self.health <= 0 then self:die() end
	end
	return { actor = npc, category = 'normal' }, npc
end

zombie_anim.quadOf = function() return { quad = 'q', w = 48, h = 48 } end

local function world(...)
	stomp.reset()
	downed.reset()
	qte, free = nil, true
	player = { getCenter = function() return 0, 0 end }
	local owner = { zombies = { ... }, mode = 'quarantine' }
	function owner:findZombieEntry(npc) for _, z in ipairs(self.zombies) do if z.actor == npc then return z end end end
	function owner:getPlayerPos() return 0, 0 end
	downed.update(owner, 0.01)
	stomp.update(owner)
	return owner
end

local function step(owner, seconds)
	for _ = 1, math.ceil((seconds or 0.02) / 0.02) do
		downed.update(owner, 0.02)
		stomp.update(owner)
	end
end

T.test('« Achever » proposé à terre seulement ; retiré quand il se relève', function()
	local z, npc = zombie(20)
	local owner = world(z)
	step(owner)
	T.assertFalse(stomp.offers(npc, player))
	T.assertFalse(npc.INTERACT == true)
	downed.drop(npc, 1)
	step(owner)
	T.assertTrue(stomp.offers(npc, player))
	T.assertTrue(npc.INTERACT, 'le jeu peut l examiner')
	step(owner, 3)
	T.assertFalse(downed.isDown(npc))
	T.assertFalse(npc.INTERACT)
	T.assertFalse(stomp.execute(npc, player), 'debout : rien')
end)

T.test('achever tue une fois, avec du sang ; mort, le corps reste au jeu', function()
	local z, npc = zombie(20)
	local owner = world(z)
	downed.drop(npc) -- dans le délai de grâce : l'exécution passe quand même
	stomp.update(owner)
	T.assertTrue(stomp.execute(npc, player))
	T.assertTrue(npc.dead)
	T.assertEqual(npc.deaths, 1)
	T.assertFalse(npc.unconscious)
	T.assertEqual(npc.blood, config.downed.stomp.splats)
	T.assertTrue(npc.__dsStomped)
	T.assertEqual(npc.__dsSureKill, nil)
	npc.INTERACT = 'jeu'
	step(owner)
	T.assertEqual(npc.INTERACT, 'jeu')
	T.assertFalse(stomp.offers(npc, player))
end)

T.test('faux mort : rien ne le trahit avant qu\'il bouge', function()
	local z, feign = zombie(20)
	local owner = world(z)
	owner.getPlayerPos = function() return 1000, 0 end -- assez loin pour qu'il continue à feindre
	downed.drop(feign, nil, true)
	step(owner, 0.2)
	T.assertFalse(stomp.offers(feign, player))
	T.assertFalse(feign.INTERACT == true)
	downed.wake(feign)
	step(owner)
	T.assertTrue(stomp.offers(feign, player))
end)

T.test('QTE, joueur occupé ou mort, option coupée, fin de partie : rien', function()
	local z, npc = zombie(20)
	local owner = world(z)
	downed.drop(npc)
	step(owner)
	qte = {}
	T.assertFalse(stomp.offers(npc, player))
	qte, free = nil, false
	T.assertFalse(stomp.offers(npc, player), 'menu, placard, drone')
	free, owner.playerDead = true, true
	T.assertFalse(stomp.offers(npc, player))
	owner.playerDead = nil
	T.assertTrue(stomp.offers(npc, player))
	config.downed.stomp.enabled = false
	stomp.update(owner)
	config.downed.stomp.enabled = true
	T.assertFalse(npc.INTERACT)
	T.assertFalse(stomp.offers(npc, player))
	step(owner)
	stomp.reset()
	T.assertFalse(npc.INTERACT)
end)

T.test('coup de crosse : il blesse sans exécuter, le second tue ; la touche reste au jeu', function()
	local z, npc = zombie(20)
	local owner = world(z)
	local asked = 0
	player.finishOffEnemy = function() asked = asked + 1 end
	downed.drop(npc, 1)
	step(owner, 0.6)
	local blood = npc.blood
	npc:takeDamage(40, actor.DAMAGE_TYPE.MELEE)
	T.assertFalse(npc.dead == true)
	T.assertFalse(npc.unconscious == true)
	step(owner, 0.1)
	T.assertTrue(npc.blood > blood, 'du sang')
	T.assertEqual(downed.poseName(npc, false, downed.stateOf(npc), 0):sub(1, 9), 'pose_jolt', 'il encaisse')
	step(owner, 1)
	T.assertTrue(downed.isDown(npc) and not downed.stateOf(npc).rising, 'le coup le garde au sol')
	npc:takeDamage(40, actor.DAMAGE_TYPE.MELEE)
	T.assertTrue(npc.dead)
	T.assertEqual(npc.deaths, 1)
	T.assertEqual(asked, 0, 'jamais le geste d exécution')
end)

T.test('blessé puis relevé : une balle l effondre à nouveau', function()
	local z, npc = zombie(20)
	local owner = world(z)
	downed.drop(npc, 1)
	step(owner, 0.6)
	npc:takeDamage(40, actor.DAMAGE_TYPE.MELEE)
	step(owner, 4)
	T.assertFalse(downed.isDown(npc))
	npc:takeDamage(10, actor.DAMAGE_TYPE.BULLET)
	T.assertTrue(downed.isDown(npc))
end)

T.test('coup de crosse : le corps étendu est atteint au bord de la portée du jeu', function()
	local z, npc = zombie(40)
	local owner = world(z)
	local body = { getMeleePosition = function() return 0, 0 end, getViewAngle = function() return 0 end,
		meleeRange = 33, meleeAng = 0.6 }
	T.assertEqual(zombie_anim.meleeCatch(owner, body), nil, 'debout : la portée du jeu')
	downed.drop(npc)
	T.assertTrue(zombie_anim.meleeCatch(owner, body) == npc)
end)

--- Le joueur du jeu : finishOffEnemy entre dans l'état qui tient la cible 0,8 s.
local function gesturing(npc)
	player.state = { id = 'player_main_state' }
	player.finishOffEnemy = function(self, target)
		self.state = { id = 'player_finishing_enemy_off', target = target }
	end
end

T.test('achever : le geste du jeu, le zombie reste couché jusqu au bout, puis meurt', function()
	local z, npc = zombie(20)
	local owner = world(z)
	downed.drop(npc, 0.3)
	step(owner)
	gesturing(npc)
	T.assertTrue(stomp.execute(npc, player))
	T.assertEqual(player.state.id, 'player_finishing_enemy_off')
	T.assertFalse(stomp.offers(npc, player), 'rien à proposer pendant le geste')
	step(owner, 0.8)
	T.assertFalse(npc.dead == true, 'pas avant la fin du geste')
	T.assertTrue(downed.isDown(npc), 'il ne se relève pas pendant le geste')
	local blood = npc.blood
	npc:die() -- onFinish du jeu : die(joueur, joueur, true)
	step(owner)
	T.assertTrue(npc.blood > blood, 'le coup porte à la mort')
end)

T.test('achever interrompu : le zombie reprend son corps et peut encore se relever', function()
	local z, npc = zombie(20)
	local owner = world(z)
	local dynamic = 0
	function npc:makeDynamic() dynamic = dynamic + 1 end
	downed.drop(npc, 1)
	step(owner)
	gesturing(npc)
	T.assertTrue(stomp.execute(npc, player))
	player.state = { id = 'player_main_state' }
	step(owner)
	T.assertEqual(dynamic, 1)
	T.assertEqual(npc.__dsStomped, nil)
	step(owner, 4)
	T.assertFalse(downed.isDown(npc))
end)

T.test('à terre : taser, balle en caoutchouc et brûlure le tuent ; l aveuglante ne fait rien', function()
	local function fresh()
		local z, npc = zombie(20)
		npc.flashed = 0
		function npc:onHitRubberBullet() self.rubber = true end
		function npc:onFlashbanged() self.flashed = self.flashed + 1 end
		function npc:getState() return self.state end
		local owner = world(z)
		downed.drop(npc)
		step(owner)
		return owner, npc
	end
	local owner, npc = fresh()
	npc:onFlashbanged()
	T.assertEqual(npc.flashed, 0)
	npc:onHitRubberBullet()
	T.assertTrue(npc.dead)
	for _, id in ipairs({ 'goon_tazed', 'goon_hit_by_object', 'goon_burning' }) do
		owner, npc = fresh()
		npc.state = { id = id }
		step(owner)
		T.assertTrue(npc.dead, id)
	end
end)

T.test('assommé qui va se relever : la mêlée l attrape ; achevé, il reçoit la pose de cadavre', function()
	local z, npc = zombie(20)
	world(z)
	local body = { getMeleePosition = function() return 0, 0 end, getViewAngle = function() return 0 end,
		meleeRange = 33, meleeAng = 0.6 }
	local found = zombie_anim.meleeCatch({ zombies = {}, rising = { bodies = { { npc = npc } } } }, body)
	T.assertTrue(found == npc)
	npc.dead = true
	T.assertTrue(downed.corpse(npc))
	T.assertTrue(npc.__dsDown ~= nil)
	T.assertFalse(downed.corpse(npc), 'une seule fois')
end)

os.exit(T.run() and 0 or 1)
