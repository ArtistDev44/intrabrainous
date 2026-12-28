-- Chemins d'assets resolus après la disparition de MOD_DIRECTORY.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local paths = require('scripts/asset_paths')

T.test('sans dossier capture : chemin relatif inchange', function()
	T.assertEqual(paths.resolve(nil, 'music/ds.ogg'), 'music/ds.ogg')
	T.assertEqual(paths.resolve('', 'textures/zombies/ds.png'), 'textures/zombies/ds.png')
end)

T.test('dossier capture : prefixe unique et slash final neutralise', function()
	T.assertEqual(paths.resolve('mock-mod-dir', 'sounds/zombies/ds.ogg'),
		'mock-mod-dir/sounds/zombies/ds.ogg')
	T.assertEqual(paths.resolve('mock-mod-dir/', 'textures/effects/ds_decals'),
		'mock-mod-dir/textures/effects/ds_decals')
	T.assertEqual(paths.resolve('mock-mod-dir\\', 'music/ds.ogg'),
		'mock-mod-dir/music/ds.ogg')
end)

T.test('chemin deja absolu : jamais de double prefixe', function()
	local unix = string.char(47) .. 'tmp/dead_signal/files/music/ds.ogg'
	local windows = 'C:' .. string.char(92) .. 'mods/dead_signal/files/music/ds.ogg'
	T.assertEqual(paths.resolve('ignored', unix), unix)
	T.assertEqual(paths.resolve('ignored', windows), windows)
end)

T.test('mod local absolu : les threads recoivent la racine relative mods/', function()
	local absolute = 'S:' .. string.char(47) .. 'game/mods/dead_signal/files'
	T.assertEqual(paths.resolve(absolute, 'sounds/zombies/ds.ogg'),
		'mods/dead_signal/files/sounds/zombies/ds.ogg')
	T.assertEqual(paths.resolve(absolute .. string.char(47), 'textures/zombies/ds.png'),
		'mods/dead_signal/files/textures/zombies/ds.png')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
