-- L'ambiance de la horde des égouts (scripts/sewer_mood.lua) : montée de la musique, respiration
-- du rouge, secousses, grondement, et retour à la normale. Le rendu et le mixage se jugent en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local env = {}
local config = { hud = { overlay = { reducedMotion = false } } }
package.loaded['scripts/config'] = config
package.loaded['scripts/rage_view'] = { breathe = function(v)
	env.pulse, env.low = v, math.min(env.low or 1, v)
end }
package.loaded['scripts/audio_director'] = { play = function(name)
	env.sounds[name] = (env.sounds[name] or 0) + 1
	local c = { getActive = function() return true end, setVolumeMult = function(c, v) c.mult = v end }
	if name == 'ds_horde_rumble' then env.container = c end
	return true, c, true
end }
local listener
package.loaded['scripts/sewer_horde'] = { listen = function(fn) listener = fn end,
	status = function() return env.status end }
local mood = require('scripts/sewer_mood')

local owner, player
local function newRun(reducedMotion)
	config.hud.overlay.reducedMotion = reducedMotion == true
	env = { sounds = {}, shakes = 0, status = { phase = 'pause', wave = 0, alive = 0 } }
	owner = {}
	player = { isDead = function() return env.dead == true end }
	_G.cutscene = { state = { getCutscene = function() return env.scene end } }
	_G.camera = { addRecoil = function() env.shakes = env.shakes + 1 end }
	_G.sound = { manager = { stopSound = function(_, c) env.stopped = c end } }
	listener('start', {}, owner)
end
local function run(seconds)
	for _ = 1, math.floor(seconds * 20 + 0.5) do mood.update(owner, player, 0.05) end
end
local function wave(n, alive)
	env.status = { phase = 'wave', wave = n, alive = alive or 40 }
	listener('wave_start', { wave = n, waves = 5 }, owner)
end

T.test('une vague : son, secousse brève, grondement, respiration ; la musique monte', function()
	newRun()
	run(2)
	T.assertEqual(env.shakes, 0)
	T.assertEqual(env.sounds.ds_horde_rumble, nil)
	wave(1)
	run(1)
	T.assertEqual(env.sounds.ds_horde_wave, 1)
	local shakes = env.shakes
	T.assertTrue(shakes > 10)
	run(6)
	T.assertEqual(env.shakes, shakes, 'pas de secousse continue')
	T.assertTrue(env.container.mult > 0.2 and env.container.mult < 0.3)
	T.assertTrue(env.low >= 1 - mood.WAVES[1].depth - 1e-6 and env.low < 0.95)
	local first = mood.music(owner)
	wave(5)
	run(10)
	local last = mood.music(owner)
	T.assertTrue(first < 0.9 and last > 1.3)
	T.assertEqual(env.sounds.ds_horde_tremor, 3, 'arrivée doublée, puis deux au loin')
	T.assertEqual(env.sounds.ds_horde_rumble, 1, 'une seule boucle')
end)

T.test('mouvements réduits : les sons, ni secousse ni respiration', function()
	newRun(true)
	wave(4)
	run(20)
	T.assertEqual(env.shakes, 0)
	T.assertEqual(env.low, 1)
	T.assertEqual(env.sounds.ds_horde_wave, 1)
end)

T.test('fin, mort, scène et sortie : tout revient', function()
	newRun()
	wave(3)
	run(5)
	env.status.phase = 'over'
	listener('end', { reason = 'cleared' }, owner)
	T.assertEqual(env.stopped, env.container, 'silence net')
	owner.sewerFinale = { hush = 0 }
	T.assertEqual(mood.music(owner), 0)
	owner.sewerFinale = nil
	run(8)
	T.assertEqual(env.sounds.ds_horde_over, nil)
	T.assertEqual(env.pulse, 1)
	T.assertTrue(math.abs(mood.music(owner) - 1) < 0.01)
	newRun()
	wave(2)
	run(3)
	env.scene = {}
	run(8)
	T.assertEqual(env.stopped, env.container)
	newRun()
	wave(2)
	run(3)
	env.dead = true
	run(0.1)
	T.assertEqual(env.stopped, env.container)
	newRun()
	wave(2)
	run(3)
	mood.stop(owner)
	T.assertEqual(env.stopped, env.container)
	T.assertEqual(env.pulse, 1)
	T.assertEqual(owner.sewerMood, nil)
	T.assertEqual(mood.music(owner), 1)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
