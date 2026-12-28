-- Le compteur et la fin de la horde des égouts (scripts/sewer_finale.lua) : paliers, dernière
-- vague, silence puis retour, mort et reprise. Le rendu et le mixage se jugent en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local env = {}
package.loaded['scripts/audio_director'] = { play = function(name) env.sounds[#env.sounds + 1] = name end }
package.loaded['scripts/hud_overlay'] = { get = function()
	return { setTally = function(_, view) env.view = view end }
end }
package.loaded['localization/sewer_horde'] = true
local listener
package.loaded['scripts/sewer_horde'] = { listen = function(fn) listener = fn end,
	status = function() return env.status end }
local finale = require('scripts/sewer_finale')

local owner
local function newRun(killed)
	env = { sounds = {}, status = { phase = 'wave' } }
	owner = {}
	_G.getPlayerActor = function() return { isDead = function() return env.dead == true end } end
	_G.cutscene = { state = { getCutscene = function() return env.scene end } }
	listener('start', { killed = killed or 0, total = 423, waves = 5 }, owner)
end
local function run(seconds)
	for _ = 1, math.floor(seconds * 20 + 0.5) do finale.update(owner, 0.05) end
end
local function kills(from, to)
	for n = from, to do listener('kill', { killed = n, total = 423 }, owner) end
end

T.test('compteur, paliers, dernière vague nommée un instant', function()
	newRun()
	kills(1, 74)
	run(0.1)
	T.assertEqual(env.view.count, 74)
	T.assertEqual(env.view.pop, 0)
	kills(75, 75)
	run(0.1)
	T.assertTrue(env.view.pop > 0.9)
	T.assertEqual(env.sounds[1], 'ds_ui_confirm')
	run(3)
	T.assertEqual(env.view.pop, 0)
	kills(76, 151)
	T.assertEqual(#env.sounds, 2)
	listener('wave_start', { wave = 5, waves = 5 }, owner)
	run(0.1)
	T.assertEqual(env.view.label, 'last')
	run(5)
	T.assertEqual(env.view.label, 'kills')
end)

T.test('fin : silence net, écran nu, total, puis tout revient', function()
	newRun(400)
	kills(401, 423)
	T.assertEqual(#env.sounds, 0, 'le dernier mort ne tinte pas')
	listener('end', { reason = 'cleared', killed = 423 }, owner)
	T.assertEqual(owner.sewerFinale.hush, 0)
	run(1)
	T.assertEqual(env.view, nil)
	T.assertTrue(owner.sewerFinale.quiet)
	run(3)
	T.assertEqual(env.view.count, 423)
	T.assertEqual(env.view.label, 'silence')
	env.scene = {}
	run(30)
	env.scene = nil
	T.assertEqual(owner.sewerFinale.hush, 0, 'une scène fige le temps')
	run(7)
	T.assertEqual(env.view, nil)
	T.assertTrue(owner.sewerFinale.hush > 0 and owner.sewerFinale.hush < 1)
	T.assertTrue(not owner.sewerFinale.quiet)
	run(4)
	T.assertEqual(owner.sewerFinale, nil)
end)

T.test('reprise, mort, sortie, horde abandonnée et arrêt', function()
	newRun(250)
	kills(251, 251)
	T.assertEqual(#env.sounds, 0, 'paliers passés non rejoués')
	kills(300, 300)
	T.assertEqual(#env.sounds, 1)
	listener('end', { reason = 'death', killed = 300 }, owner)
	T.assertEqual(owner.sewerFinale, nil)
	T.assertEqual(env.view, nil)
	newRun()
	run(1)
	env.dead = true
	run(0.1)
	T.assertEqual(owner.sewerFinale, nil)
	newRun()
	listener('end', { reason = 'left', killed = 3 }, owner)
	T.assertEqual(env.view, nil)
	newRun()
	run(1)
	env.status = { phase = 'over' }
	run(0.1)
	T.assertEqual(owner.sewerFinale, nil)
	newRun()
	run(1)
	finale.stop(owner)
	T.assertEqual(env.view, nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
