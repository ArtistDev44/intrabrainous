-- DEAD SIGNAL — écraser un zombie à terre.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local config = require('scripts/config')
local zombie_anim = require('scripts/zombie_anim')
local downed = require('scripts/downed')
local shove = require('scripts/shove')
local bite = require('scripts/bite')
local stomp = require('scripts/stomp')

_G.actor = { DAMAGE_TYPE = { BULLET = 1, MELEE = 2, EXPLOSION = 3, LETHAL = 4, FIRE = 5 } }

local prompts, keys, player, qte, free, clear
_G.keyBinding = { COMMANDS = { MELEE = 'melee' }, getCommandKey = function() return 'v-keyboard' end }
_G.inputService = {
	addHandler = function(_, handler) keys = handler end,
	removeHandler = function(_, handler) if keys == handler then keys = nil end end,
}
_G.playerActor = { UI_PROMPTS_DEPTH = 1 }
_G.game = { addHUDElement = function() end }
_G.gui = { create = function()
	local element = { alive = true }
	function element:setCommand(c) self.command = c end
	function element:addDepth() end
	function element:setCenterObject(object) self.object = object end
	function element:setText(text) self.text = text end
	function element:isValid() return self.alive end
	function element:kill() self.alive = false end
	prompts[#prompts + 1] = element
	return element
end }
_G.getPlayerActor = function() return player end
bite.free = function() return free end
bite.getState = function() return nil end
shove.getState = function() return qte end
zombie_anim.clearLine = function() return clear end

local function zombie(x)
	local npc = { animVar = 'v', avatar = {}, health = 70, maxHealth = 70, x = x, y = 0, deaths = 0, blood = 0 }
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	function npc:createBlood() self.blood = self.blood + 1 end
	function npc:die() if not self.dead then self.dead, self.deaths = true, self.deaths + 1 end end
	function npc:knockUnconscious() self.unconscious = true end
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
	require('scripts/config').downed.stomp.prompt = true -- coupée d'origine ; essayée ici
	prompts, qte, free, clear = {}, nil, true, true
	player = { getCenter = function() return 0, 0 end }
	local owner = { zombies = { ... }, mode = 'quarantine' }
	function owner:findZombieEntry(npc) for _, z in ipairs(self.zombies) do if z.actor == npc then return z end end end
	function owner:getPlayerPos() return 0, 0 end
	downed.update(owner, 0.01)
	return owner
end

local function step(owner, seconds)
	for _ = 1, math.ceil((seconds or 0.02) / 0.02) do
		downed.update(owner, 0.02)
		stomp.update(owner, 0.02)
	end
end

local function shown()
	local last = prompts[#prompts]
	return last ~= nil and last.alive and last or nil
end

local function press(key) return keys.handleKeyPress(keys, key or 'v') end

T.test('invite à portée seulement, sur la touche réattribuée ; rien pour un zombie debout', function()
	local z, npc = zombie(60)
	local owner = world(z)
	step(owner)
	T.assertEqual(shown(), nil)
	T.assertFalse(press())
	downed.drop(npc)
	step(owner)
	T.assertEqual(shown(), nil, 'trop loin')
	T.assertFalse(press(), 'le coup du jeu passe')
	npc.x = 25
	downed.stateOf(npc).x = 25
	step(owner)
	T.assertEqual(shown().text, 'STOMP')
	T.assertEqual(shown().object.x, 25)
	T.assertFalse(press('c'), 'autre touche')
	clear = false
	step(owner)
	T.assertEqual(shown(), nil, 'derrière un mur')
end)

T.test('l\'appui tue une fois, avec du sang, sans que le corps à corps du jeu parte', function()
	local z, npc = zombie(20)
	local owner = world(z)
	downed.drop(npc) -- coup dans le délai de grâce : l'appui passe quand même
	stomp.update(owner, 0.01)
	T.assertTrue(press())
	T.assertTrue(npc.dead)
	T.assertEqual(npc.deaths, 1)
	T.assertFalse(npc.unconscious)
	T.assertEqual(npc.blood, config.downed.stomp.splats)
	T.assertTrue(npc.__dsStomped)
	T.assertEqual(npc.__dsSureKill, nil)
	T.assertEqual(shown(), nil)
	T.assertFalse(press())
end)

T.test('effondrement : des éclaboussures une fois ; faux mort : ni sang ni invite avant qu\'il bouge', function()
	local a, fallen = zombie(200)
	local b, feign = zombie(20)
	local owner = world(a, b)
	owner.getPlayerPos = function() return 1000, 0 end -- assez loin pour qu'il continue à feindre
	downed.drop(fallen)
	downed.drop(feign, nil, true)
	step(owner, 0.2)
	T.assertEqual(fallen.blood, config.downed.fallSplats)
	T.assertEqual(feign.blood, 0)
	T.assertEqual(shown(), nil)
	T.assertFalse(press())
	downed.wake(feign)
	step(owner)
	T.assertTrue(shown() ~= nil)
end)

T.test('délai entre deux coups : la touche est prise, sans tuer', function()
	local a, first = zombie(10)
	local b, second = zombie(20)
	local owner = world(a, b)
	downed.drop(first)
	downed.drop(second)
	step(owner)
	T.assertTrue(press())
	T.assertTrue(first.dead)
	step(owner, 0.1)
	T.assertEqual(shown(), nil)
	T.assertTrue(press())
	T.assertFalse(second.dead)
	step(owner, config.downed.stomp.cooldown)
	T.assertTrue(shown() ~= nil)
	T.assertTrue(press())
	T.assertTrue(second.dead)
end)

T.test('QTE prioritaire, joueur occupé, manette, fin de partie', function()
	local z, npc = zombie(20)
	local owner = world(z)
	downed.drop(npc)
	qte = {}
	step(owner)
	T.assertEqual(shown(), nil)
	T.assertFalse(press())
	qte = nil
	step(owner)
	free = false
	T.assertFalse(press(), 'menu, placard, drone')
	free = true
	T.assertFalse(keys.onJoyPress(keys, 'a'))
	T.assertTrue(keys.onJoyPress(keys, 'x'))
	T.assertTrue(npc.dead)
	stomp.reset()
	T.assertEqual(keys, nil)
end)

T.test('sans invite à l\'écran (d\'origine) : la touche achève quand même', function()
	local z, npc = zombie(20)
	local owner = world(z)
	require('scripts/config').downed.stomp.prompt = false
	downed.drop(npc)
	stomp.update(owner, 0.1)
	T.assertEqual(#prompts, 0)
	T.assertTrue(stomp.getTarget() == npc and stomp.press())
end)

os.exit(T.run() and 0 or 1)
