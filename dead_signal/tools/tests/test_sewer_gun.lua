-- Les balles de la mitrailleuse des égouts (scripts/sewer_gun.lua) : traversent et repoussent.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local recoil = require('scripts/recoil')
require('scripts/zombie_anim').clearLine = function(...) return require('scripts/global_mode').isWalkable(...) end
_G.print = function() end
local wall = false
package.loaded['scripts/global_mode'] = { isWalkable = function() return not wall end }
local class
_G.objects = { registerNew = function(c) class = c end, categorize = function() end }
local gun = require('scripts/sewer_gun')

local function bullet()
	local calls = { inactive = 0, wall = 0 }
	class.baseClass = { setWeapon = function() end, onBecomeInactive = function() end,
		_onHitBullet = function() calls.wall = calls.wall + 1 end }
	local b = setmetatable({ x = 0, y = 0, makeInactive = function() calls.inactive = calls.inactive + 1 end },
		{ __index = class })
	b:setWeapon({})
	b.x = 100
	return b, calls
end

local function infected()
	local npc = { NPC = true, x = 100, hits = 0 }
	npc.body = { getPosition = function() return npc.x, 0 end,
		setPosition = function(_, x) npc.x = x end }
	function npc:onHitBullet() self.hits = self.hits + 1 end
	return npc
end

T.test('projectile enregistré, jamais sauvegardé', function()
	T.assertTrue(gun.install())
	local b = bullet()
	b:setCanSave(true)
	T.assertFalse(b.canSave)
end)

T.test('un infecté n\'est touché qu\'une fois et recule ; la balle continue', function()
	gun.install()
	local b, calls = bullet()
	local npc = infected()
	b:_onHitBullet(npc, {})
	b:_onHitBullet(npc, {})
	T.assertEqual(npc.hits, 1)
	T.assertEqual(npc.x, 100) -- progressif : rien avant l'image suivante
	for _ = 1, 20 do recoil.update(0.02) end
	T.assertNear(npc.x, 100 + gun.PUSH, 0.01)
	T.assertEqual(calls.inactive, 0)
	for _ = 2, gun.PIERCE do b:_onHitBullet(infected(), {}) end
	T.assertEqual(calls.inactive, 1)
end)

T.test('pas de recul à travers un mur ni pour un boss ; le décor suit le jeu', function()
	gun.install()
	local b, calls = bullet()
	local npc = infected()
	wall = true
	b:_onHitBullet(npc, {})
	for _ = 1, 20 do recoil.update(0.02) end
	wall = false
	T.assertEqual(npc.x, 100)
	gun.state.owner = { zombies = { { actor = npc, boss = true } } }
	gun.push(npc, 1, 0)
	for _ = 1, 20 do recoil.update(0.02) end
	T.assertEqual(npc.x, 100)
	b:_onHitBullet({}, {})
	T.assertEqual(calls.wall, 1)
end)

os.exit(T.run() and 0 or 1)
