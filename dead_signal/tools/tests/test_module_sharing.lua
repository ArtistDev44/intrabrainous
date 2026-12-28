-- Le chargeur de mods du jeu ne garde aucun module en mémoire (dump
-- _reference/api_dump/game/steam.lua.txt, makeRequireMethod) : chaque require
-- relit le fichier. main.lua doit donc partager les modules, sinon l'audio
-- chargé par le bootstrap reste invisible du contrôleur (retour du 24/12/2026 :
-- « aucun grognement n'est entendable »). Les autres tests ne pouvaient pas le
-- voir : le require standard, lui, partage les modules.
local T = require('test_harness')
local ROOT = '../../files/'

--- Même fonctionnement que le jeu : lecture, environnement commun, aucun cache.
local function gameLoader(reads)
	local env = {}
	for k, v in pairs(_G) do env[k] = v end
	env.package, env._G = nil, nil
	env.print = function() end
	env.require = function(name)
		local file = io.open(ROOT .. name .. '.lua', 'r')
		if not file then return end
		local source = file:read('*all')
		file:close()
		reads[name] = (reads[name] or 0) + 1
		return setfenv(assert(loadstring(source, name)), env)()
	end
	return env
end

local function upvalue(fn, wanted)
	for i = 1, 60 do
		local name, value = debug.getupvalue(fn, i)
		if name == wanted then return value end
	end
end

T.test('chargeur du jeu : sans main.lua, deux require donnent deux copies', function()
	local env = gameLoader({})
	T.assertTrue(env.require('scripts/config') ~= env.require('scripts/config'))
end)

T.test('main.lua : chaque script est lu une seule fois et partagé', function()
	local reads = {}
	local env = gameLoader(reads)
	env.require('main')
	local audio = env.require('scripts/audio_director')
	local controller = env.require('scripts/controller')
	T.assertEqual(env.require('scripts/audio_director'), audio)
	T.assertEqual(upvalue(controller.updateVoices, 'audio_director'), audio,
		'le contrôleur doit lire les sons chargés par le bootstrap')
	T.assertTrue((reads['scripts/log'] or 0) >= 1)
	for name, count in pairs(reads) do T.assertEqual(count, 1, name) end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
