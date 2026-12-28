-- DEAD SIGNAL — le son du masque (scripts/gasmask_audio.lua) : verre, respiration, arrêts.
-- Le moteur audio est imité.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local missing = {}
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/audio_director'] = { isLoaded = function(name) return not missing[name] end }

local played, stopped, clock = {}, {}, 0
local broken = false
sound = { manager = { pitch = 1 } }
function sound:play(name, parent, x, y, volume)
	if broken then error('moteur') end
	local c = { name = name, volume = volume, at = clock }
	function c:setPitch(p) self.pitch = p end
	played[#played + 1] = c
	return c, true
end
function sound.manager:stopSound(c) stopped[c] = true end

local config = require('scripts/config')
local audio = require('scripts/gasmask_audio')
audio.rng = T.makeRng(11)

local function newMask()
	local m = { worn = true, integrity = 1, air = 1, grace = 20, cfg = { grace = 20 } }
	function m:protecting() return self.worn and self.integrity > 0 end
	function m:level() return self:protecting() and self.integrity or 0 end
	return m
end

local player = { sprinting = false }
function player:getSprinting() return self.sprinting end
local x = 0

local function reset()
	audio.stop()
	played, stopped, clock, x, missing, broken = {}, {}, 0, 0, {}, false
	player.sprinting = false
	return newMask()
end

local function run(mask, seconds, frozen)
	for _ = 1, math.floor(seconds * 50 + 0.5) do
		clock = clock + 0.02
		x = x + (player.sprinting and 2 or 0)
		audio.update(0.02, mask, player, x, 0, frozen)
	end
end

local function count(pattern, from)
	local n = 0
	for _, c in ipairs(played) do
		if c.name:find(pattern) and c.at >= (from or 0) then n = n + 1 end
	end
	return n
end

local function last(pattern)
	for i = #played, 1, -1 do
		if played[i].name:find(pattern) then return played[i] end
	end
end

local function mean(pattern)
	local sum, n = 0, 0
	for _, c in ipairs(played) do
		if c.name:find(pattern) then sum, n = sum + c.volume, n + 1 end
	end
	return sum / math.max(1, n)
end

T.test('tous les sons sont sur le disque et enregistrés sans position', function()
	local defs = {}
	audio.registerSounds(function(name, def) defs[name] = def end,
		function(name, file) return { name = name, sound = file } end)
	local names = audio.names()
	T.assertEqual(#names, 55)
	for _, name in ipairs(names) do
		T.assertTrue(defs[name] and defs[name].noSpatial == true, name)
		local f = io.open('../../files/' .. defs[name].sound, 'rb')
		T.assertTrue(f ~= nil, 'fichier absent : ' .. name)
		f:close()
	end
end)

T.test('masque intact : souffle calme et discret, inspiration puis expiration', function()
	local mask = reset()
	run(mask, 40)
	T.assertTrue(#played >= 14 and #played <= 22, 'souffles : ' .. #played)
	T.assertEqual(count('calme'), #played)
	for i, c in ipairs(played) do
		T.assertTrue(c.name:find(i % 2 == 1 and '_in_' or '_out_') ~= nil, c.name)
		T.assertTrue(c.volume < 0.2, 'discret : ' .. c.volume)
	end
	for i = 3, #played do
		T.assertTrue(played[i].name ~= played[i - 2].name, 'variante répétée : ' .. played[i].name)
	end
end)

T.test('le souffle monte avec l’usure : plus rapide, plus fort, rauque puis sifflant', function()
	local rate, volume = {}, {}
	for i, case in ipairs({ { 1, 'calme' }, { 0.6, 'court' }, { 0.2, 'siffle' } }) do
		local mask = reset()
		mask.integrity = case[1]
		run(mask, 30)
		rate[i], volume[i] = count('_in_'), mean('_in_')
		T.assertEqual(count('_in_' .. case[2]), rate[i], case[2])
	end
	T.assertTrue(rate[1] < rate[2] and rate[2] < rate[3], table.concat(rate, ' '))
	T.assertTrue(volume[1] < volume[2] and volume[2] < volume[3])
end)

T.test('la réserve d’air et la course essoufflent aussi', function()
	local mask = reset()
	mask.air = 0.1
	run(mask, 10)
	T.assertTrue(count('siffle') > 0, 'à bout d’air')
	mask = reset()
	run(mask, 10)
	local calm = #played
	player.sprinting = true
	run(mask, 10)
	T.assertTrue(#played - calm > calm, 'on halète en courant')
	T.assertTrue(count('court', 10) > 0)
	player.sprinting = false
	run(mask, 20)
	T.assertEqual(last('_in_').name:find('calme') ~= nil, true, 'on récupère')
end)

T.test('un coup : un seul bruit de verre, plus lourd à chaque palier, puis l’éclatement', function()
	local mask = reset()
	run(mask, 1)
	T.assertEqual(count('crack'), 0)
	local volumes = {}
	for i, case in ipairs({ { 0.85, 'light' }, { 0.55, 'heavy' }, { 0.15, 'severe' } }) do
		mask.integrity = case[1]
		run(mask, 2)
		T.assertEqual(count('crack'), i)
		T.assertTrue(last('crack').name:find(case[2]) ~= nil, last('crack').name)
		volumes[i] = last('crack').volume
	end
	T.assertTrue(volumes[1] < volumes[2] and volumes[2] < volumes[3])
	mask.integrity = 0
	run(mask, 0.1)
	T.assertEqual(count('shatter'), 1)
	T.assertEqual(count('crack'), 3)
end)

T.test('un masque déjà fêlé au chargement ne claque pas, un masque neuf non plus', function()
	local mask = reset()
	mask.integrity = 0.4
	run(mask, 3)
	T.assertEqual(count('crack'), 0)
	mask.integrity = 1
	local before = clock
	run(mask, 0.4)
	T.assertEqual(count('crack'), 0)
	T.assertEqual(count('_in_', before), 1, 'une bouffée d’air')
end)

T.test('sans masque : hoquets et toux, de plus en plus serrés', function()
	local mask = reset()
	mask.integrity = 0
	run(mask, 10)
	local early = #played
	T.assertTrue(early > 2)
	T.assertEqual(count('gasp') + count('cough'), early)
	T.assertTrue(count('gasp') > 0)
	mask.grace = 0
	local before = clock
	run(mask, 10)
	T.assertTrue(#played - early > early, 'plus vite à l’asphyxie')
	T.assertTrue(count('cough', before) > 0)
end)

T.test('mort, cinématique et fin : tout s’arrête ; la pause ne lance rien', function()
	local mask = reset()
	run(mask, 1)
	mask.integrity = 0.5
	run(mask, 0.02)
	local breath, glass = last('_in_'), last('crack')
	local n = #played
	run(mask, 10, true)
	T.assertEqual(#played, n)
	T.assertTrue(stopped[breath] and stopped[glass])
	run(mask, 2)
	T.assertTrue(#played > n, 'le souffle revient')
	n = #played
	for _ = 1, 500 do audio.update(0, mask, player, x, 0, false) end
	T.assertEqual(#played, n)
	local current = played[#played]
	audio.stop()
	T.assertTrue(stopped[current])
	T.assertEqual(audio.getState(), nil)
end)

T.test('son non chargé, réglage coupé ou moteur en panne : rien ne casse', function()
	local mask = reset()
	for _, name in ipairs(audio.names()) do missing[name] = true end
	run(mask, 10)
	T.assertEqual(#played, 0)
	mask = reset()
	config.gasmaskAudio.enabled = false
	run(mask, 10)
	T.assertEqual(#played, 0)
	config.gasmaskAudio.enabled = true
	mask = reset()
	broken = true
	run(mask, 10)
	T.assertEqual(#played, 0)
end)

T.test('le ralenti du jeu ralentit aussi le souffle', function()
	local mask = reset()
	sound.manager.pitch = 0.5
	run(mask, 1)
	T.assertTrue(played[1].pitch < 0.56, tostring(played[1].pitch))
	sound.manager.pitch = 1
end)

T.run()
