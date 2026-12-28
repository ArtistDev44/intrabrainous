-- DEAD SIGNAL — tout nom de son que le mod passe au moteur est enregistré (par le jeu ou par
-- le mod) : sound:playWorld plante sur un nom inconnu, et un champ d'arme manquant y arrive
-- sous forme de nil. Les noms sont lus dans les sources, pour couvrir les chemins rares.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré et réussit.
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
local audio_director = require('scripts/audio_director')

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
local names = {}
register.newSoundData = function(data)
	registered.soundData[data.name] = data
	names[data.name] = true
	return data
end
register.newSoundChannel = function() end
for path in io.popen('find "' .. ROOT .. 'game/sounds/" -name "*.lua"'):lines() do
	assert(loadfile(path))()
end
assert(loadfile(ROOT .. 'game/footstep_sounds.lua'))() -- les pas, footstep_metal compris
audio_director.registerAll() -- les sons du mod

local function read(path)
	local f = assert(io.open(path, 'rb'))
	local text = f:read('*a')
	f:close()
	return text
end

local MOD = '../../files/'
local sources = {}
for path in io.popen('ls ' .. MOD .. 'scripts/*.lua ' .. MOD .. 'maps/*.lua ' .. MOD .. 'main.lua'):lines() do
	sources[path] = read(path)
end

-- Sons de l'arbalète, enregistrés par crossbow.lua.
local crossbow = sources[MOD .. 'scripts/crossbow.lua']
for name in crossbow:gmatch("'(ds_xbow_%a+)'") do
	local ogg = io.open(MOD .. 'sounds/weapons/' .. name .. '.ogg', 'rb')
	if ogg then names[name] = true ogg:close() end
end

-- Formes sous lesquelles un nom de son est écrit dans le mod.
local PATTERNS = {
	"sound:play%(%s*'([%w_]+)'",
	"playWorld%(%s*'([%w_]+)'",
	"playAt%(%s*'([%w_]+)'",
	"doorSound%(%s*'([%w_]+)'",
	"%w*Sound%w*%s*=%s*'([%w_]+)'",
	"%w*Sound%w*%s*=%s*{%s*'([%w_]+)'",
	"SOUND%s*=%s*'([%w_]+)'",
}

local function check(found, name, where)
	T.assertTrue(names[name] == true, where .. ' : son inconnu ' .. name)
	found[#found + 1] = name
end

T.test('noms de sons écrits dans les scripts', function()
	local found = {}
	for path, text in pairs(sources) do
		for line in text:gmatch('[^\n]+') do
			if not line:match('^%s*%-%-') then
				for _, pattern in ipairs(PATTERNS) do
					for name in line:gmatch(pattern) do check(found, name, path) end
				end
			end
		end
	end
	T.assertTrue(#found > 20, 'noms trouvés : ' .. #found)
end)

T.test('tables de sons : tourelles et étages', function()
	local found = {}
	local turretSounds = sources[MOD .. 'scripts/turrets.lua']:match('turrets%.SOUNDS%s*=%s*(%b{})')
	for name in turretSounds:gmatch("'([%w_]+)'") do check(found, name, 'turrets.SOUNDS') end
	local kinds = sources[MOD .. 'scripts/floors.lua']:match('floors%.KINDS%s*=%s*(%b{})')
	for name in kinds:gmatch("{%s*[%d%.]+,%s*'([%w_]+)'%s*}") do check(found, name, 'floors.KINDS') end
	T.assertTrue(#found >= 9, 'noms trouvés : ' .. #found)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
