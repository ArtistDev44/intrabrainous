-- Relevé de fluidité (scripts/frame_probe.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local frame_probe = require('scripts/frame_probe')

local function run(probe, clock, seconds, frame, work)
	for _ = 1, math.floor(seconds / frame + 0.5) do
		probe:begin()
		clock.t = clock.t + work
		probe:finish(function() return 30 end)
		clock.t = clock.t + frame - work
	end
end

T.test('une ligne toutes les 10 s : images par seconde, pire image, part du mod', function()
	local clock, lines = { t = 5 }, {}
	local probe = frame_probe.new(function() return clock.t end, function(text) lines[#lines + 1] = text end)
	run(probe, clock, 9, 0.02, 0.003)
	T.assertEqual(#lines, 0)
	clock.t = clock.t + 0.08
	run(probe, clock, 1.2, 0.02, 0.003)
	T.assertEqual(#lines, 1)
	T.assertTrue(lines[1]:find('50 images/s', 1, true) ~= nil, lines[1])
	T.assertTrue(lines[1]:find('pire 100 ms', 1, true) ~= nil, lines[1])
	T.assertTrue(lines[1]:find('mod 3.0 ms/image', 1, true) ~= nil, lines[1])
	T.assertTrue(lines[1]:find('30 zombies', 1, true) ~= nil, lines[1])
	local band = probe.bands[4] -- pour le compte rendu de la partie
	T.assertTrue(math.abs(band.spent / band.frames - 0.003) < 1e-6, 'temps du mod par image')
	run(probe, clock, 21, 0.02, 0.003)
	T.assertEqual(#lines, 3)
end)

T.test('chargement ou fenêtre inactive : ignoré', function()
	local clock, lines = { t = 0 }, {}
	local probe = frame_probe.new(function() return clock.t end, function(text) lines[#lines + 1] = text end)
	probe:finish(function() return 0 end) -- sans début : sans effet
	run(probe, clock, 5, 0.02, 0.001)
	clock.t = clock.t + 40
	run(probe, clock, 5.2, 0.02, 0.001)
	T.assertEqual(#lines, 1)
	T.assertTrue(lines[1]:find('pire 20 ms', 1, true) ~= nil, lines[1])
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
