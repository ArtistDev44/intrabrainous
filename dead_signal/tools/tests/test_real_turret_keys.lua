-- DEAD SIGNAL — T, Y et U (tourelles) sont libres, dans le VRAI code du jeu (bytecode extrait).
--
-- Réels ici : engine/key_binding, game/key_binds (touches par défaut),
-- game/input_handler.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/input_handler.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()

-- ---------------------------------------------------------------------------
-- Environnement du jeu : tout ce qui manque est inerte, et chaque appel est noté
-- ---------------------------------------------------------------------------
local calls = {}
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(rawget(t, '__name') .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call(t)
	calls[#calls + 1] = rawget(t, '__name')
	return nil
end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__unm' }) do meta[op] = function() return 0 end end
local env = setmetatable({}, { __index = function(t, key)
	local value = _G[key]
	if value == nil and key ~= 'DEBUG_MODE' then value = inert(key) end
	rawset(t, key, value)
	return value
end })
env.require = function(name) return inert(name) end
env._T = function(key, fallback) return fallback or key end
env.table = setmetatable({}, { __index = table })
function env.table.find(list, object)
	for i, value in ipairs(list) do if value == object then return i end end
end
function env.table.removeObject(list, object)
	local at = env.table.find(list, object)
	if at then table.remove(list, at) end
end
local function load(path) return setfenv(assert(loadfile(ROOT .. path)), env)() end

T.test('les touches des tourelles ne sont prises ni par les commandes ni par le jeu', function()
	load('engine/key_binding.lua')
	load('game/key_binds.lua')
	local defaults = env.keyBinding.DEFAULT_KEYS
	local seen = {}
	local function scan(value, depth)
		if type(value) == 'string' then seen[value] = true end
		if type(value) == 'table' and depth < 6 then
			for k, v in pairs(value) do scan(k, depth + 1) scan(v, depth + 1) end
		end
	end
	scan(defaults, 0)
	T.assertTrue(seen.f5 and seen.tab, 'les touches connues sont lues')
	local handler = load('game/input_handler.lua')
	local function trace(key) calls = {} handler:_handleKeyPress(key) return table.concat(calls, ' ') end
	env.DEBUG_MODE = false
	local unknown = trace('touche inconnue')
	for _, key in ipairs({ 't', 'y', 'u' }) do
		T.assertFalse(seen[key] == true, key .. ' déjà prise')
		T.assertEqual(trace(key), unknown, key)
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
