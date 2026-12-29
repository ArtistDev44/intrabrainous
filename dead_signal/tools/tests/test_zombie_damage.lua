-- Les zombies font deux fois plus mal, quelle que soit la difficulté.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local config = require('scripts/config')
local exploder = require('scripts/exploder')

T.test('le facteur des dégâts des zombies vaut 2', function()
	T.assertEqual(config.zombieDamageFactor, 2)
end)

T.test('explosion : part doublée, plafond tenu ; à pleine santé, elle ne tue pas', function()
	local cfg = config.exploder
	local edge = exploder.playerDamage(cfg, 100, 120, 1, 0)
	T.assertTrue(math.abs(exploder.playerDamage(cfg, 100, 120, 1, 0, 2) - edge * 2) <= 1, 'au point près')
	for _, difficulty in ipairs({ 0.67, 1, 1.5, 2 }) do
		T.assertEqual(exploder.playerDamage(cfg, 100, 0, difficulty, 0, 2), 80, 'au contact, x' .. difficulty)
	end
	T.assertEqual(exploder.playerDamage(cfg, 100, 0, 1, 50, 2), 30, 'plusieurs à la fois : 80 % en tout')
end)

T.test('de près les grognements se taisent, de loin ils s entendent', function()
	local audio = require('scripts/audio_director')
	T.assertEqual(audio.hushAt(40), 0)
	T.assertTrue(audio.hushAt(220) > 0 and audio.hushAt(220) < 1)
	T.assertEqual(audio.hushAt(500), 1)
end)

os.exit(T.run() and 0 or 1)
