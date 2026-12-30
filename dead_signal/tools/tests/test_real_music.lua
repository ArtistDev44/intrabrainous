-- DEAD SIGNAL — les musiques du mode zombie dans le VRAI mélangeur du jeu (engine/soundmanager,
-- sound_container, soundchannel) : volume réel, fondu, réglage « musique » du joueur.
-- Sans _reference/game_extracted, le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'engine/soundmanager.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/ending'] = { isPending = function() return false end }
local config = require('scripts/config')
local audio = require('scripts/audio_director')
local music = require('scripts/zombie_music')
package.path = package.path .. ';' .. ROOT .. '?.lua'
_G.love = nil

local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return nil end
local function number(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow' }) do meta[op] = number end
function meta.__unm() return 0 end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end
local realRequire = require
_G.require = function(name)
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD, _G.MOD_DIRECTORY = true, false
setmetatable(_G, { __index = function(_, key)
	if key == 'game' or key == 'musicPlayback' then return nil end
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
for _, name in ipairs({ 'engine/extramath', 'engine/extratable' }) do realRequire(name) end

local asked = {}
cache.cachedSounds = {}
local function source()
	local s = inert('source')
	s.volume, s.playing = 0, false
	s.setVolume = function(self, volume) self.volume = volume end
	s.play = function(self) self.playing = true return true end
	s.stop = function(self) self.playing = false end
	s.isPlaying = function(self) return self.playing end
	s.getChannelCount = function() return 2 end
	s.getActiveEffects = function() return {} end
	s.clone = source
	return s
end
cache.newSoundThreaded = function(_, path, kind, _, loop)
	asked[#asked + 1] = { path = path, kind = kind, loop = loop }
	return #asked
end
cache.processSourceLoadCache = function()
	for id, request in ipairs(asked) do
		if not request.done then
			request.done = true
			cache.cachedSounds[request.path] = true
			sound.onSoundLoaded(id, source(), 0)
		end
	end
end
assert(loadfile(ROOT .. 'engine/soundchannel.lua'))()
for _, kind in pairs(sound.VOLUME_TYPES) do sound[kind] = 1 end
camera.getCenter = function() return 0, 0 end
camera.getSoundOrigin = function() return 0, 0, 0, 0 end
audio.setModDirectory('S:/steamapps/common/Intravenous 2/mods/dead_signal/files/')
audio.registerAll()

_G.getPlayerActor = function() return {} end
local owner = { features = { zombie = true, night = true }, modeActive = true, zombies = {},
	isPlayerDead = function() return false end, getPlayerPos = function() return 0, 0 end,
	isDormantZombie = function() return false end }

local function run(seconds)
	for _ = 1, math.floor(seconds * 50 + 0.5) do
		music.update(owner, 0.02)
		sound.manager:process(0.02)
	end
	local heard = {}
	for _, c in ipairs(sound.manager.sounds) do heard[c.soundData.name] = c.soundObj.volume end
	return heard
end

T.test('les deux fichiers sont chargés en flux, en boucle, par leur chemin depuis la racine du jeu', function()
	for name, file in pairs({ ds_music_night = 'ds_music_night.ogg', ds_music_hunt = 'ds_music_hunt.ogg' }) do
		T.assertEqual(audio.paths[name], 'mods/dead_signal/files/music/' .. file)
		T.assertTrue(audio.isLoaded(name))
		local data = registered.soundData[name]
		T.assertEqual(data.soundType, 'stream')
		T.assertTrue(data.looping)
		T.assertEqual(data.volumeType, sound.VOLUME_TYPES.MUSIC)
	end
end)

T.test('nappe : monte sans saut jusqu\'à son volume, suit le réglage du joueur, puis se tait', function()
	local last, step = 0, 0
	for _ = 1, 100 do
		local now = run(0.1).ds_music_night or 0
		step, last = math.max(step, math.abs(now - last)), now
	end
	T.assertNear(last, config.music.night.volume, 0.001)
	T.assertTrue(step < 0.05, 'plus grand pas : ' .. step)
	sound.musicVolume = 0
	T.assertEqual(run(1).ds_music_night, nil, 'réglage à zéro')
	sound.musicVolume = 1
	T.assertNear(run(1).ds_music_night, config.music.night.volume, 0.001, 'et elle revient')
	music.reset()
	T.assertEqual(run(0).ds_music_night, nil)
	T.assertEqual(#sound.manager.sounds, 0)
end)

T.test('tension : son propre volume, puis le silence complet', function()
	owner.features.night = false
	owner.zombies = { { tracks = true, sees = true, actor = {} } }
	T.assertNear(run(4).ds_music_hunt, config.music.hunt.volume, 0.001)
	owner.zombies = {}
	run(11)
	T.assertEqual(#sound.manager.sounds, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
