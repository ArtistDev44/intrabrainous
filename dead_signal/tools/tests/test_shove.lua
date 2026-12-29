-- DEAD SIGNAL — repousser un assaut de face et plongeons (scripts/shove.lua), avec les vrais
-- zombie_anim et bite ; le jeu est imité.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

package.loaded['scripts/audio_director'] = { playAt = function() end }
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/intro'] = { isOpen = function() return false end }
package.loaded['scripts/bonus_window'] = { canOpen = function() return true end }
package.loaded['scripts/horde_ai'] = {
	stateID = function(npc) return npc.id end,
	isPhysicalState = function(id) return id == 'goon_tripped' end,
	isStunned = function() return false end,
}
local drops = {}
local downed = {
	drop = function(npc, seconds) drops[#drops + 1] = { npc, seconds } npc.down = true return true end,
	isDown = function(npc) return npc.down == true end,
}
package.loaded['scripts/downed'] = downed

local anim = require('scripts/zombie_anim')
local data = require('scripts/zombie_painter_data')
local config = require('scripts/config')
local bite = require('scripts/bite')
local shove = require('scripts/shove')
local cfg = config.shove

local quads = {}
for _, def in ipairs(data.POSES) do
	local w, h = def[2]:match('(%d+)x(%d+)')
	for i = 1, def[3] do
		quads['ds_zombie_normal_' .. def[1] .. '_' .. i] = { quad = def[1] .. '_' .. i, w = tonumber(w), h = tonumber(h) }
	end
end

local elements, handlers = {}, {}
gui = { create = function()
	local e = { valid = true }
	function e:setCommand(c) self.command = c end
	function e:setText(t) self.text = t end
	function e:addDepth() end
	function e:setCenterObject() end
	function e:isValid() return self.valid end
	function e:kill() self.valid = false end
	elements[#elements + 1] = e
	return e
end }
game = { addHUDElement = function() end }
playerActor = { UI_PROMPTS_DEPTH = 150 }
keyBinding = { COMMANDS = { MELEE = 'melee' } }
function keyBinding:getCommandKey() return 'c' end
inputService = {
	addHandler = function(_, h) handlers[h] = true end,
	removeHandler = function(_, h) handlers[h] = nil end,
}

local player, owner

-- Regard vers +x. Le zombie est à (x, 0).
local function setup(x, category)
	shove.reset()
	anim.reset({ quads = quads })
	bite.reset()
	config.bite.enabled = false
	elements, drops = {}, {}
	player = { x = 0, y = 0, angle = 0, state = { id = 'player_main_state' } }
	function player:getCenter() return self.x, self.y end
	function player:getViewAngle() return self.angle end
	function player:getHealth() return 105 end
	function player:isDead() return false end
	function player:getInputState() return true end
	getPlayerActor = function() return player end
	local npc = { x = x, y = 0, animVar = 'ds_zombie_normal', avatar = {}, id = 'goon_alert', strikes = 0,
		meleeCooldown = 0 }
	function npc.avatar:advanceAnimations() end
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(px, py) self.x, self.y = px, py end
	function npc:setUpdated() end
	function npc:setVelocity() end
	function npc:isDead() return self.dead == true end
	function npc:isUnconscious() return false end
	function npc:canPerformMelee() return self.meleeCooldown <= 0 end
	function npc:performMelee()
		self.strikes, self.meleeCooldown, self.meleeDamageDelay = self.strikes + 1, 1.0, 0.2
		return true
	end
	local z = { actor = npc, category = category or 'normal' }
	owner = { mode = 'zombie', zombies = { z }, features = {}, isDormantZombie = function(_, e) return e.dormant == true end,
		getPlayerPos = function() return player.x, player.y end }
	-- ni bond court ni plongeon au hasard, sauf mention
	anim.random = function() return 0.99 end
	shove.rng = function() return 0.99 end
	anim.update(owner, 0.05)
	shove.update(owner, 0.05)
	return npc, z
end

local function run(seconds)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do
		anim.update(owner, 0.05)
		shove.update(owner, 0.05)
	end
end

local function key(k)
	local h = next(handlers)
	return h.handleKeyPress(h, k)
end

T.test('coup de face : QTE, invite sur la touche du coup au corps à corps, élan allongé', function()
	local npc = setup(30)
	shove.rng = function() return 0 end
	T.assertTrue(npc:performMelee())
	T.assertEqual(shove.getState().kind, 'strike')
	T.assertEqual(elements[1].command, 'melee')
	T.assertEqual(elements[1].text, 'SHOVE')
	run(cfg.time - 0.1)
	T.assertEqual(npc.strikes, 0, 'le joueur a le temps')
end)

T.test('réussite : repoussé, à terre, aucun coup', function()
	local npc = setup(30)
	shove.rng = function() return 0 end
	npc:performMelee()
	T.assertFalse(key('r'), 'les autres touches passent')
	T.assertTrue(key('c'))
	T.assertTrue(shove.getState() == nil)
	T.assertEqual(drops[1][1], npc)
	T.assertNear(npc.x, cfg.push, 0.01)
	T.assertFalse(elements[1].valid)
	T.assertFalse(key('c'), 'la touche est rendue')
	run(2)
	T.assertEqual(npc.strikes, 0)
end)

T.test('échec : le coup du jeu part', function()
	local npc = setup(30)
	shove.rng = function() return 0 end
	npc:performMelee()
	run(cfg.time + 0.2)
	T.assertEqual(npc.strikes, 1)
	T.assertTrue(shove.getState() == nil)
	T.assertEqual(#drops, 0)
end)

T.test('pas de QTE de dos, de côté, sur un tank, ni en rafale', function()
	for _, case in ipairs({ { -30, 'normal' }, { 30, 'tank' } }) do
		local npc = setup(case[1], case[2])
		shove.rng = function() return 0 end
		npc:performMelee()
		T.assertTrue(shove.getState() == nil, case[1] .. ' ' .. case[2])
	end
	local npc = setup(30)
	shove.rng = function() return 0 end
	player.angle = 90
	npc:performMelee()
	T.assertTrue(shove.getState() == nil, 'de côté')
	npc = setup(30)
	shove.rng = function() return 0 end
	npc:performMelee()
	key('c')
	npc.down, npc.meleeCooldown = false, 0
	run(cfg.fallback) -- moins que la recharge
	npc.x, npc.meleeCooldown = 30, 0
	npc:performMelee()
	T.assertTrue(shove.getState() == nil, 'pas de rafale')
end)

T.test('sans scripts/downed.lua : couché sur place, sans frapper', function()
	local npc = setup(30)
	package.loaded['scripts/downed'] = {}
	shove.rng = function() return 0 end
	npc:performMelee()
	key('c')
	T.assertTrue(anim.locked(npc))
	T.assertEqual(anim.stateOf(npc).sprawl, true)
	T.assertEqual(npc:performMelee(), false)
	package.loaded['scripts/downed'] = downed
end)

local function toDive(x)
	local npc = setup(x)
	shove.rng = function() return 0 end
	for _ = 1, 400 do
		anim.update(owner, 0.05)
		shove.update(owner, 0.05)
		if anim.locked(npc) then return npc end
	end
	T.assertTrue(false, 'pas de plongeon')
end

T.test('plongeon : de loin, après la grâce, visée figée ; il arrive près du joueur et frappe', function()
	local npc = toDive(120)
	T.assertEqual(npc.x, 120)
	T.assertEqual(shove.getState().kind, 'dive')
	run(cfg.dive.windup + cfg.dive.leap + 0.1)
	T.assertNear(npc.x, anim.cfg.lungeStop, 0.01)
	T.assertEqual(npc.strikes, 1)
	T.assertEqual(#drops, 0)
end)

T.test('plongeon de face : la touche le repousse à son arrivée', function()
	local npc = toDive(120)
	T.assertTrue(key('c'))
	T.assertEqual(#drops, 0, 'pas à distance')
	run(cfg.dive.windup + cfg.dive.leap + 0.1)
	T.assertEqual(npc.strikes, 0)
	T.assertEqual(drops[1][1], npc)
	T.assertNear(npc.x, cfg.push, 0.01)
end)

T.test('plongeon esquivé : il reste à terre, vulnérable', function()
	local npc = toDive(120)
	run(anim.stateOf(npc).windup - anim.cfg.lock / 2) -- la visée est figée
	player.y = 60
	run(cfg.dive.windup + cfg.dive.leap + 0.1)
	T.assertEqual(npc.strikes, 0)
	T.assertEqual(drops[1][2], cfg.dive.missDown)
	T.assertTrue(shove.getState() == nil)
end)

T.test('plongeon dans le dos : la même invite ; pas de plongeon de près ni d\'un zombie à terre', function()
	local behind = toDive(-120)
	T.assertEqual(shove.getState().kind, 'dive')
	T.assertTrue(key('c'))
	run(cfg.dive.windup + cfg.dive.leap + 0.1)
	T.assertEqual(behind.strikes, 0)
	T.assertNear(behind.x, -cfg.push, 0.01)
	for _, case in ipairs({ { 60 }, { 120, true } }) do
		local npc = setup(case[1])
		npc.down = case[2]
		shove.rng = function() return 0 end
		run(cfg.dive.grace + 3)
		T.assertFalse(anim.locked(npc))
	end
end)

T.test('la charge : ramassé, le corps recule, tient, puis la détente', function()
	local npc = toDive(120)
	local st = anim.stateOf(npc)
	local seen = {}
	while st.windup do
		seen[#seen + 1] = anim.torsoPose(st, 'idle', 1, 1)
		run(0.05)
	end
	T.assertEqual(seen[1], 'pose_wind_1')
	T.assertEqual(seen[#seen], 'pose_dive_2')
	T.assertTrue(#seen * 0.05 >= 0.9, 'une charge longue')
	T.assertEqual(npc.x > anim.cfg.lungeStop, true, 'pas encore arrivé')
end)

T.test('démontage : plus d\'invite ni de gestionnaire de touches', function()
	local npc = setup(30)
	shove.rng = function() return 0 end
	npc:performMelee()
	shove.reset()
	T.assertFalse(elements[1].valid)
	T.assertTrue(next(handlers) == nil)
	T.assertTrue(anim.onAttack == nil)
end)

T.run()
