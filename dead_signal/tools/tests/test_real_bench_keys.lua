-- DEAD SIGNAL — F2, F3 et F4 sont libres, dans le VRAI code du jeu (bytecode extrait).
--
-- Réels ici : engine/key_binding, game/key_binds (touches par défaut),
-- game/input_handler, engine/input_service, game/actor (lecture de DEBUG_MODE).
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

local KEYS = { 'f2', 'f3', 'f4' }

T.test('aucune commande du jeu n utilise F2, F3 ou F4 par défaut', function()
	load('engine/key_binding.lua')
	load('game/key_binds.lua')
	local defaults = env.keyBinding.DEFAULT_KEYS
	T.assertEqual(type(rawget(defaults, '__name')), 'nil', 'vraies touches par défaut')
	local seen = {}
	local function scan(value, depth)
		if type(value) == 'string' then seen[value] = true end
		if type(value) == 'table' and depth < 6 then
			for k, v in pairs(value) do scan(k, depth + 1) scan(v, depth + 1) end
		end
	end
	scan(defaults, 0)
	T.assertTrue(seen.f5 and seen.f9 and seen.tab, 'les touches connues sont lues')
	for _, key in ipairs(KEYS) do T.assertFalse(seen[key] == true, key .. ' déjà prise') end
end)

T.test('le jeu n utilise pas Page préc. / suiv., Début, Fin (mutator Debug)', function()
	local defaults = env.keyBinding.DEFAULT_KEYS
	local seen = {}
	local function scan(value, depth)
		if type(value) == 'string' then seen[value] = true end
		if type(value) == 'table' and depth < 6 then
			for k, v in pairs(value) do scan(k, depth + 1) scan(v, depth + 1) end
		end
	end
	scan(defaults, 0)
	T.assertTrue(seen.f5, 'les touches connues sont lues')
	local handler = load('game/input_handler.lua')
	local function trace(key) calls = {} handler:_handleKeyPress(key) return table.concat(calls, ' ') end
	local unknown = trace('touche inconnue')
	for _, key in ipairs({ 'pageup', 'pagedown', 'home', 'end' }) do
		T.assertFalse(seen[key] == true, key .. ' déjà prise')
		T.assertEqual(trace(key), unknown, key)
	end
end)

T.test('le jeu, même lancé avec --debug, ne fait rien de F2, F3 et F4 en partie', function()
	local handler = load('game/input_handler.lua')
	local function trace(key)
		calls = {}
		handler:_handleKeyPress(key)
		return table.concat(calls, ' ')
	end
	for _, debug in ipairs({ false, true }) do
		env.DEBUG_MODE = debug
		local unknown = trace('touche inconnue')
		T.assertTrue(#calls > 0)
		for _, key in ipairs(KEYS) do T.assertEqual(trace(key), unknown, key) end
		T.assertEqual(trace('f8') ~= unknown, debug, 'F8 réagit avec --debug : la mesure voit la différence')
	end
end)

T.test('le vrai service des touches : fenêtre, puis banc, puis jeu', function()
	load('engine/input_service.lua')
	local service, order = env.inputService, {}
	local function handler(name, used)
		return { handleKeyPress = function(_, key)
			order[#order + 1] = name
			return used == key
		end, handleKeyRelease = function() return false end }
	end
	local bonus_window, test_bench = require('scripts/bonus_window'), require('scripts/test_bench')
	T.assertEqual(table.concat({ test_bench.GOOD_KEY, test_bench.OPEN_KEY, test_bench.BAD_KEY }, ' '),
		table.concat(KEYS, ' '), 'les touches prouvées libres sont celles du banc')
	local game, bench, window = handler('jeu'), handler('banc', 'f3'), handler('fenetre', 'f3')
	service:addHandler(game, 100)
	service:addHandler(bench, test_bench.INPUT_DEPTH)
	service:addHandler(window, bonus_window.INPUT_DEPTH)
	service:handleKeyPress('f3')
	T.assertEqual(table.concat(order, ' '), 'fenetre')
	service:removeHandler(window)
	order = {}
	service:handleKeyPress('f3')
	T.assertEqual(table.concat(order, ' '), 'banc')
	order = {}
	service:handleKeyPress('w')
	T.assertEqual(table.concat(order, ' '), 'banc jeu', 'les autres touches passent')
	service:removeHandler(bench)
	order = {}
	service:handleKeyPress('f3')
	T.assertEqual(table.concat(order, ' '), 'jeu')
end)

T.test('actor.getListableActors dit si le jeu est lancé avec --debug', function()
	load('game/actor.lua')
	local actor = env.actor
	T.assertEqual(type(actor.getListableActors), 'function')
	T.assertTrue(actor.mapListable ~= actor.mapListableNonDebug)
	env.DEBUG_MODE = false
	T.assertFalse(actor.getListableActors() == actor.mapListable)
	env.DEBUG_MODE = true
	T.assertTrue(actor.getListableActors() == actor.mapListable)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
