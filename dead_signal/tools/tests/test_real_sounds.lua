-- DEAD SIGNAL — sons demandés au VRAI jeu (bytecode extrait).
--
-- sound:play (engine/soundchannel.lua:288) lit data.name sans garde : un nom que
-- le jeu n'a pas enregistré plante, et un appel protégé cache la panne. Les autres
-- tests imitent sound et acceptent n'importe quel nom : ils ne pouvaient pas
-- montrer que 'player_groan', nommé par player_controller.lua:4522 dans une
-- fonction que rien n'appelle, n'existe pas.
-- Ici, les sons sont ceux que le jeu enregistre, et sound.play est le sien. Sans
-- _reference/game_extracted (jamais distribué), le test s'annonce ignoré et réussit.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/sounds/player.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()

_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
local infection = require('scripts/infection')
local escape_steps = require('scripts/escape_steps')
local audio_director = require('scripts/audio_director')
local horde_ai = require('scripts/horde_ai')
local config = require('scripts/config')

-- ---------------------------------------------------------------------------
-- Sons du jeu : ses fichiers sont exécutés, tout global absent est inerte
-- ---------------------------------------------------------------------------
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return nil end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__unm' }) do meta[op] = function() return 0 end end

local modRequire = require
_G.require = function(name)
	if name:find('^engine/') or name:find('^game/') then return inert(name) end
	return modRequire(name)
end
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
assert(loadfile(ROOT .. 'engine/soundchannel.lua'))()
local names, count = {}, 0
register.newSoundData = function(data)
	registered.soundData[data.name] = data
	names[data.name], count = true, count + 1
	return data
end
register.newSoundChannel = function() end
local pipe = io.popen('find "' .. ROOT .. 'game/sounds/" -name "*.lua"')
for path in pipe:lines() do assert(loadfile(path))() end
pipe:close()

local played = {}
sound.manager = { play = function(_, name) played[#played + 1] = name return {} end }
sound.playWorld = function(self, name, parent, x, y) return self:play(name, parent, x, y) end
-- Sons du mod : enregistrés et chargés, comme après registerSounds en jeu.
audio_director.play = function(name) played[#played + 1] = name return true end
audio_director.playAt = audio_director.play

T.test('le vrai sound.play plante sur un nom inconnu, joue un nom du jeu', function()
	T.assertTrue(count > 500, 'sons du jeu lus : ' .. count)
	T.assertFalse(pcall(sound.play, sound, 'ds_nom_inconnu'))
	T.assertTrue(pcall(sound.play, sound, 'player_whistle'))
end)

T.test('infection : le gémissement ne coupe pas le mutator, tous les paliers arrivent', function()
	local logs, noises, views = {}, {}, {}
	local options = {}
	for key, value in pairs(config.infection) do options[key] = value end
	local player = { health = 100, x = 0, y = 0, slowdown = 1, topSpeed = 100 }
	function player:getHealth() return self.health end
	function player:getMaxHealth() return 100 end
	function player:changeHealth(amount) self.health = self.health + amount end
	function player:addHealthRegen(amount) return 0, amount end
	function player:getCenter() return self.x, self.y end
	function player:updateMoveSpeed() self.topSpeed = 100 * self.slowdown end
	local session = infection.start(options, {
		rng = function() return 0.99 end, log = function(msg) logs[#logs + 1] = msg end,
		hud = { message = function() end, infection = function(view) views[#views + 1] = view or false end },
		horde = horde_ai,
		noise = { SOUND_TYPES = { FOLEY = 3 }, emit = function(_, _, _, radius) noises[#noises + 1] = radius end },
	})
	session.model.level = 30
	for _ = 1, 600 do session:update(0.1, player, false) end
	T.assertEqual(table.concat(logs, '\n'):match('ERREUR[^\n]*'), nil)
	T.assertTrue(session.active, 'toujours en marche après un gémissement')
	T.assertTrue(#noises >= 2, 'les zombies entendent : ' .. #noises)
	session.model.level = 100
	for _ = 1, 300 do session:update(0.1, player, false) end
	T.assertTrue(player.health < 100, 'perte de santé à 100 %')
	T.assertTrue(views[#views].danger, 'jauge en alerte')
end)

T.test('sons du jeu nommés par le mod : tous enregistrés par le jeu', function()
	local own = table.concat(audio_director.voiceVariants.ds_external_moan_normal, ' ')
	T.assertTrue(own:find(infection.GROAN_SOUND, 1, true) ~= nil, 'gémissement : son livré avec le mod')
	for name in pairs({ interaction_bandage_use = 1, door_break = 1, door_bash = 1,
		door_interact_blocked = 1, radio_on = 1, radio_off = 1 }) do
		T.assertTrue(names[name] == true, name)
	end
	for kind, spec in pairs(escape_steps.KINDS) do
		for _, key in ipairs({ 'noiseSound', 'doneSound' }) do
			if spec[key] then T.assertTrue(names[spec[key]] == true, kind .. ' : ' .. spec[key]) end
		end
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
