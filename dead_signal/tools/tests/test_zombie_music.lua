-- DEAD SIGNAL — la musique du mode zombie (scripts/zombie_music.lua) : qui joue, quand, et les fondus.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
package.loaded['scripts/log'] = { write = function() end }

local heard, clear, pending, refuse = {}, true, false, false
package.loaded['scripts/audio_director'] = { play = function(name)
	if refuse then return false end
	local c = { name = name, mult = 1, active = true }
	c.setVolumeMult = function(self, m) self.mult = m end
	c.getActive = function(self) return self.active end
	heard[#heard + 1] = c
	return true, c, true
end }
package.loaded['scripts/horde_ai'] = { glueClearLine = function() return clear end }
package.loaded['scripts/ending'] = { isPending = function() return pending end }
local config = require('scripts/config')
local music = require('scripts/zombie_music')

sound = { musicVolume = 1, manager = { stopSound = function(_, c) c.stopped = true end } }
function getPlayerActor() return {} end

local function owner(night)
	music.reset()
	heard, clear, pending, refuse, sound.musicVolume = {}, true, false, false, 1
	local o = { features = { zombie = true, night = night }, modeActive = true, zombies = {} }
	function o:isDormantZombie(z) return z.dormant == true or z.senses == true end
	function o:getPlayerPos() return 0, 0 end
	function o:isPlayerDead() return self.dead == true end
	return o
end
local function zombie(o, x, fields)
	local z = fields or {}
	z.actor = { getCenter = function() return x, 0 end }
	o.zombies[#o.zombies + 1] = z
	return z
end
local function run(o, seconds) for _ = 1, math.floor(seconds * 50 + 0.5) do music.update(o, 0.02) end end

--- Le niveau entendu d'une boucle, 0 si elle ne joue pas.
local function level(name)
	local total = 0
	for _, c in ipairs(heard) do if c.name == name and not c.stopped then total = total + c.mult end end
	return total
end
local NIGHT, HUNT = music.NIGHT, music.HUNT

T.test('vision nocturne : la nappe monte en fondu et reste, même poursuivi ; jamais la tension', function()
	local o = owner(true)
	run(o, 0.5)
	T.assertTrue(level(NIGHT) > 0 and level(NIGHT) < 0.05, 'entrée douce : ' .. level(NIGHT))
	run(o, 3)
	T.assertTrue(level(NIGHT) > 0.2 and level(NIGHT) < 0.6)
	run(o, 5)
	T.assertNear(level(NIGHT), 1, 1e-6)
	zombie(o, 100, { tracks = true, sees = true })
	run(o, 60)
	T.assertNear(level(NIGHT), 1, 1e-6)
	T.assertEqual(level(HUNT), 0)
	T.assertEqual(#heard, 1, 'une seule boucle, lancée une fois')
end)

T.test('sans vision nocturne : silence tant que personne ne voit le joueur', function()
	local o = owner(false)
	zombie(o, 100, { dormant = true })
	zombie(o, 100, { senses = true })
	zombie(o, 100, { tracks = true, sees = false })
	zombie(o, 3000)
	zombie(o, 100).actor.dead = true
	run(o, 20)
	T.assertEqual(#heard, 0)
end)

T.test('vu : la tension monte en fondu, dure la poursuite, puis retombe en fondu', function()
	local o = owner(false)
	local z = zombie(o, 100, { tracks = true, sees = true })
	run(o, 1)
	local first = level(HUNT)
	T.assertTrue(first > 0 and first < 0.3, 'entrée douce : ' .. first)
	run(o, 3)
	T.assertNear(level(HUNT), 1, 1e-6)
	z.sees = false -- perdu de vue, il cherche encore
	run(o, 20)
	T.assertNear(level(HUNT), 1, 1e-6)
	z.tracks, z.senses = nil, true -- calmé
	run(o, 3)
	T.assertNear(level(HUNT), 1, 1e-6, 'gardée un instant')
	local before = 1
	for _ = 1, 6 do
		run(o, 1)
		T.assertTrue(level(HUNT) <= before and before - level(HUNT) < 0.4, 'sortie douce')
		before = level(HUNT)
	end
	run(o, 2)
	T.assertEqual(level(HUNT), 0)
	T.assertTrue(heard[1].stopped, 'silence : la boucle est arrêtée')
	T.assertEqual(level(NIGHT), 0)
end)

T.test('revu pendant la descente : elle remonte de là où elle est, sans nouvelle boucle', function()
	local o = owner(false)
	local z = zombie(o, 100, { tracks = true, sees = true })
	run(o, 5)
	z.tracks, z.senses = nil, true
	run(o, 7)
	local low = level(HUNT)
	T.assertTrue(low > 0 and low < 0.6)
	z.tracks, z.sees, z.senses = true, true, nil
	run(o, 0.5)
	T.assertTrue(level(HUNT) >= low and level(HUNT) < low + 0.4)
	run(o, 4)
	T.assertNear(level(HUNT), 1, 1e-6)
	T.assertEqual(#heard, 1)
end)

T.test('vagues : près et sans mur entre eux ; ensuite, tant qu\'un infecté est dans les parages', function()
	local o = owner(false)
	local x = config.music.chase.sight + 50
	local z = zombie(o, 0)
	z.actor.getCenter = function() return x, 0 end
	run(o, 5)
	T.assertEqual(#heard, 0, 'trop loin')
	x, clear = 300, false
	run(o, 5)
	T.assertEqual(#heard, 0, 'derrière un mur')
	clear = true
	run(o, 5)
	T.assertNear(level(HUNT), 1, 1e-6)
	x, clear = config.music.chase.keep - 50, false
	run(o, 10)
	T.assertNear(level(HUNT), 1, 1e-6)
	o.zombies = {}
	run(o, 12)
	T.assertEqual(level(HUNT), 0, 'accalmie : silence')
end)

T.test('égouts, écran de fin, mort : la place est laissée en fondu', function()
	local o = owner(true)
	run(o, 7)
	o.sewers = { container = {} }
	run(o, 1)
	T.assertTrue(level(NIGHT) > 0 and level(NIGHT) < 1)
	run(o, 4)
	T.assertEqual(level(NIGHT), 0)
	o.sewers = { hushed = false }
	run(o, 7)
	T.assertNear(level(NIGHT), 1, 1e-6, 'elle revient')
	pending = true
	run(o, 2.1)
	T.assertEqual(level(NIGHT), 0)
	pending = false
	run(o, 7)
	o.dead = true
	run(o, 2.1)
	T.assertEqual(level(NIGHT), 0)
end)

T.test('réglage musique à zéro : rien ne joue ; remonté : elle repart. Boucle coupée : relancée', function()
	local o = owner(true)
	sound.musicVolume = 0
	run(o, 10)
	T.assertEqual(#heard, 0)
	sound.musicVolume = 0.5
	run(o, 0.1)
	T.assertEqual(#heard, 1)
	heard[1].active = false
	run(o, 2.5)
	T.assertEqual(#heard, 2)
	T.assertTrue(heard[1].stopped)
	run(o, 5)
	T.assertEqual(#heard, 2)
end)

T.test('son refusé : quelques essais, puis plus rien ; hors du mode zombie, rien', function()
	local o = owner(true)
	refuse = true
	run(o, 5)
	T.assertTrue(music.getState().night.restarts <= 4)
	o = owner(true)
	o.features.zombie = false
	run(o, 5)
	T.assertEqual(#heard, 0)
	o = owner(true)
	run(o, 5)
	music.reset()
	T.assertTrue(heard[1].stopped, 'fin de partie')
	o.getPlayerPos = function() error('panne') end
	o.features.night = false
	run(o, 1)
	T.assertTrue(music.failed)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
