-- DEAD SIGNAL — recul d'un infecté touché : court, progressif, pesé, sans cumul, sans mur.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local recoil = require('scripts/recoil')
local zombie_anim = require('scripts/zombie_anim')

local wall = false
zombie_anim.clearLine = function() return not wall end

local function zombie()
	local npc = { x = 0, y = 0 }
	npc.body = { getPosition = function() return npc.x, npc.y end,
		setPosition = function(_, x, y) npc.x, npc.y = x, y end }
	return npc
end

local function run(seconds)
	for _ = 1, math.ceil(seconds / 0.02) do recoil.update(0.02) end
end

T.test('court, progressif, dans l axe du tir', function()
	recoil.reset()
	local npc = zombie()
	recoil.push(npc, 0, 1, 8)
	recoil.update(0.02)
	T.assertTrue(npc.y > 0 and npc.y < 2, 'pas d un bond')
	run(1)
	T.assertNear(npc.y, 8, 0.01)
	T.assertEqual(npc.x, 0)
end)

T.test('une rafale ne traverse pas la pièce', function()
	recoil.reset()
	local npc = zombie()
	for _ = 1, 100 do
		for _ = 1, 8 do recoil.push(npc, 1, 0, 6) end -- plombs d une même décharge
		recoil.update(0.02)
	end
	run(1)
	T.assertNear(npc.x, recoil.MAX, 0.01)
end)

T.test('le poids : le tank bouge à peine, le boss pas ; jamais à travers un mur', function()
	recoil.reset()
	local tank, boss, walled = zombie(), zombie(), zombie()
	recoil.push(tank, 1, 0, 8, { category = 'tank' })
	recoil.push(boss, 1, 0, 8, { category = 'normal', boss = true })
	run(1)
	T.assertTrue(tank.x > 0 and tank.x < 2)
	T.assertEqual(boss.x, 0)
	wall = true
	recoil.push(walled, 1, 0, 8)
	run(1)
	wall = false
	T.assertEqual(walled.x, 0)
end)

os.exit(T.run() and 0 or 1)
