-- DEAD SIGNAL — un long calcul étalé sur plusieurs images (scripts/spread.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local clock = 0
love = { timer = { getTime = function() return clock end } }
local spread = require('scripts/spread')

--- Un calcul de `steps` pas de 1 ms chacun.
local function work(steps, out)
	return spread.new(function()
		for i = 1, steps do
			clock = clock + 0.001
			out[#out + 1] = i
			spread.pause()
		end
	end)
end

T.test('le calcul rend la main au bout de son temps et reprend où il en était', function()
	local out = {}
	local job, images = work(10, out), 0
	repeat
		images = images + 1
		local before, over = clock, nil
		over = spread.step(job)
		T.assertTrue(clock - before <= spread.BUDGET + 0.0011, 'une image reste courte')
		clock = clock + 0.016
	until over or images > 50
	T.assertEqual(#out, 10)
	T.assertEqual(out[10], 10)
	T.assertTrue(images >= 3 and images <= 5, images .. ' images')
end)

T.test('un seul calcul à la fois, dans l ordre d arrivée, même après une image très longue', function()
	local done = {}
	local jobs = {}
	for i = 1, 3 do jobs[i] = work(8, {}) end
	-- demandés dans l'ordre 1, 2, 3, puis à l'envers : l'ordre d'arrivée compte seul
	for i = 1, 3 do if spread.step(jobs[i]) then done[#done + 1] = i end end
	for image = 1, 40 do
		if image == 2 then clock = clock + 2 end
		for i = 3, 1, -1 do
			if jobs[i] and spread.step(jobs[i]) then done[#done + 1] = i jobs[i] = nil end
		end
	end
	T.assertEqual(table.concat(done, ' '), '1 2 3')
end)

T.test('un calcul abandonné ne bloque pas les autres', function()
	local a, b = {}, {}
	local first, second = work(20, a), work(2, b)
	T.assertFalse(spread.step(first))
	T.assertFalse(spread.step(second))
	T.assertEqual(#b, 0, 'il attend son tour')
	local images, over = 0, false -- le premier n'est plus demandé : sa partie a été quittée
	while not over and images < 100 do images, over = images + 1, spread.step(second) end
	T.assertTrue(over and images <= spread.LEFT + 2, images .. ' images')
	T.assertEqual(#b, 2)
end)

T.test('hors d un calcul étalé, pause ne fait rien ; une erreur ressort et libère la place', function()
	spread.pause()
	local broken = spread.new(function() error('carte illisible', 0) end)
	local ok, why = pcall(spread.step, broken)
	T.assertFalse(ok)
	T.assertEqual(why, 'carte illisible')
	spread.pause()
	local out = {}
	T.assertTrue(spread.step(work(1, out)))
	T.assertEqual(#out, 1)
end)

T.test('occupé tant qu un calcul avance, plus dès qu il est fini ou abandonné', function()
	local out = {}
	clock = clock + 1
	T.assertFalse(spread.busy())
	local job = work(10, out)
	spread.step(job)
	T.assertTrue(spread.busy())
	clock = clock + 1 -- carte quittée : plus personne ne l'avance
	T.assertFalse(spread.busy())
	while not spread.step(job) do end
	T.assertFalse(spread.busy())
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
