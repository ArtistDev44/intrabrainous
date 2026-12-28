-- Difficulté personnalisée et modificateurs du jeu suivis par le mod (scripts/game_mods.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
local mods = require('scripts/game_mods')

local normal = { noiseMultiplier = 0.8, gunNoiseMultiplier = 1 }
local function setup(difficulty, active)
	_G.game = {
		difficulty = difficulty,
		getDifficultyByID = function() return normal end,
		playthrough = { hasDifficultyMutator = function(_, id) return id == active end },
	}
	_G.noise = { GUNFIRE_NOISES = { [2] = true, [13] = true } }
end

T.test('sans le jeu, rien ne change', function()
	_G.game, _G.noise = nil, nil
	T.assertEqual(mods.meleeMult(), 1)
	T.assertEqual(mods.noiseMult(2), 1)
	T.assertEqual(mods.visionMult(), 1)
	T.assertFalse(mods.has('alwaysalert'))
end)

T.test('difficulté toute faite : ses valeurs ne comptent pas deux fois', function()
	setup({ id = 'easy', noiseMultiplier = 0.65, playerDamageMult = 0.67, enemyVisRangeMult = 1 })
	T.assertEqual(mods.meleeMult(), 1)
	T.assertEqual(mods.noiseMult(1), 1)
	T.assertEqual(mods.visionMult(), 1)
end)

T.test('personnalisée : dégâts reçus, bruit et vue suivent les curseurs', function()
	setup({ CUSTOM = true, noiseMultiplier = 0.4, gunNoiseMultiplier = 2,
		playerDamageMult = 0.5, enemyVisRangeMult = 1.5 })
	T.assertEqual(mods.meleeMult(), 0.5)
	T.assertNear(mods.noiseMult(1), 0.5)
	T.assertNear(mods.noiseMult(2), 2)
	T.assertEqual(mods.visionMult(), 1.5)
end)

T.test('modificateur coché', function()
	setup({}, 'alwaysalert')
	T.assertTrue(mods.has('alwaysalert'))
	T.assertFalse(mods.has('fogofwar'))
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
