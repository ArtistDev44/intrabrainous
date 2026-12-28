-- DEAD SIGNAL — crashlog 2026-12-27 20-36-31 : reproduction hors jeu puis vérification
-- du garde-fou scripts/map_guard.lua et du contrôle de scripts/sourdine_carte.lua.
--
-- Ce que le crashlog dit : « 122029:442: bad argument #3 to 'decompress' (string
-- expected, got nil) », trace errorhandler → draw (4848:196) → draw (652:30) →
-- draw (26130:923). Le chunk 122029 est game/game.lua : readMap (proto line 441)
-- fait love.data.decompress('string', game.MAP_COMPRESSION_ALGORITHM,
-- love.filesystem.read(mapPath)) SANS tester read — fichier absent → nil →
-- decompress plante. 4848 est game/loading_screen.lua : draw (line 180) reprend
-- le coroutine de chargement (line ~195) et appelle love.errorhandler (line 196)
-- quand il échoue — d'où un traceback qui ne montre que la chaîne de draw.
--
-- Mécanisme reproduit ici, fidèle aux dumps (_reference/api_dump) :
--   - game.readMap (game.lua:441-442) tel quel, avec un « love.filesystem.read »
--     simulé par une table de fichiers (nil si absent) ;
--   - game.getMapExists (game.lua:447) : getInfo ~= nil ;
--   - les appelants fautifs : maps:readMap qui retombe sur game.readMap quand
--     l'id n'est pas enregistré (maps.lua:708), le readMapFile par défaut
--     (maps.lua:434), et lireJeu de scripts/sourdine_carte.lua.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local guard = require('scripts/map_guard')

-- ---- maquette de game.readMap fidèle à game.lua:441-447 ---------------------
local function makeGame(files)
	local game = { MAP_COMPRESSION_ALGORITHM = 'zlib', files = files }
	function game.getMapExists(mapPath) -- game.lua:447
		return game.files[mapPath] ~= nil
	end
	function game.readMap(mapPath) -- game.lua:441-442, sans test de read
		local raw = game.files[mapPath] -- love.filesystem.read : nil si absent
		if raw == nil then
			-- ce que lève love.data.decompress('string', algo, nil) dans le jeu
			error("bad argument #3 to 'decompress' (string expected, got nil)", 2)
		end
		local decompressed = 'DECOMP:' .. raw
		return 'TABLE:' .. decompressed, decompressed -- bitser.loads + brut
	end
	return game
end

local function silentPrint() end

-- ---- 1. reproduction du plantage, sans garde-fou ----------------------------
T.test('reproduction : readMap sur fichier absent plante dans decompress (crash 20-36-31)', function()
	local game = makeGame({ ['maps/present.gdsmap'] = 'BRUT' })
	local ok, err = pcall(game.readMap, 'maps/absent.gdsmap')
	T.assertFalse(ok, 'readMap doit planter sans garde-fou')
	T.assertTrue(tostring(err):find("bad argument #3 to 'decompress'", 1, true) ~= nil,
		'message exact du crashlog : ' .. tostring(err))
	T.assertTrue(tostring(err):find('string expected, got nil', 1, true) ~= nil)
end)

-- ---- 2. le garde-fou corrige ------------------------------------------------
T.test('garde-fou : fichier absent = erreur explicite qui nomme le fichier', function()
	local game = makeGame({})
	T.assertTrue(guard.install(game, silentPrint), 'installation')
	local ok, err = pcall(game.readMap, 'maps/sourdine_2.gdsmap')
	T.assertFalse(ok, 'le chargement reste impossible (c est bien une erreur)')
	T.assertTrue(tostring(err):find('DEAD SIGNAL', 1, true) ~= nil, 'préfixe mod : ' .. tostring(err))
	T.assertTrue(tostring(err):find('maps/sourdine_2.gdsmap', 1, true) ~= nil,
		'le fichier fautif est nommé : ' .. tostring(err))
	T.assertTrue(tostring(err):find('decompress', 1, true) == nil,
		'plus de message cryptique decompress : ' .. tostring(err))
end)

T.test('garde-fou : fichier présent = délégation inchangée à l original', function()
	local game = makeGame({ ['maps/present.gdsmap'] = 'BRUT' })
	guard.install(game, silentPrint)
	local t, s = game.readMap('maps/present.gdsmap')
	T.assertEqual(t, 'TABLE:DECOMP:BRUT', 'première valeur rendue par l original')
	T.assertEqual(s, 'DECOMP:BRUT', 'seconde valeur (forme sérialisée) inchangée')
end)

T.test('garde-fou : les arguments supplémentaires passent through', function()
	local game = makeGame({ ['maps/present.gdsmap'] = 'BRUT' })
	local received = nil
	local original = game.readMap
	game.readMap = function(path, ...) received = { path, ... }; return original(path, ...) end
	guard.install(game, silentPrint)
	game.readMap('maps/present.gdsmap', 'extra1', 'extra2')
	T.assertEqual(received[1], 'maps/present.gdsmap')
	T.assertEqual(received[2], 'extra1')
	T.assertEqual(received[3], 'extra2')
end)

T.test('garde-fou : idempotent', function()
	local game = makeGame({ ['maps/present.gdsmap'] = 'BRUT' })
	T.assertTrue(guard.install(game, silentPrint))
	local wrapped = rawget(game, 'readMap')
	T.assertTrue(guard.install(game, silentPrint), '2e installation rend true')
	T.assertEqual(rawget(game, 'readMap'), wrapped, 'pas de ré-enveloppement')
end)

T.test('garde-fou : installation dégradée sans erreur', function()
	T.assertFalse(guard.install(nil, silentPrint), 'pas de table game')
	T.assertFalse(guard.install({}, silentPrint), 'readMap absent')
	-- sans getMapExists, le garde-fou délègue simplement (comportement d avant)
	local game = makeGame({})
	game.getMapExists = nil
	T.assertTrue(guard.install(game, silentPrint), 'installation sans getMapExists')
	local ok, err = pcall(game.readMap, 'maps/absent.gdsmap')
	T.assertFalse(ok)
	T.assertTrue(tostring(err):find('decompress', 1, true) ~= nil,
		'sans getMapExists on retombe sur le comportement jeu : ' .. tostring(err))
end)

-- ---- 3. le contrôle de lireJeu (scripts/sourdine_carte.lua) -----------------
-- lireJeu est local : on l'exerce via carte.lire, comme en jeu (readMapFile de
-- l'entrée déclarée par carte.enregistrer appelle carte.lire).
T.test('sourdine_carte : source de recette absente = erreur qui nomme le fichier', function()
	local carte = dofile('../../files/scripts/sourdine_carte.lua')
	game = { -- globale lue par lireJeu au moment de l appel
		getMapExists = function(path) return false end,
		readMap = function(path) error('readMap ne devrait pas être appelé') end,
	}
	local ok, err = pcall(carte.lire, { source = 'iv2_inexistant', etapes = {} })
	T.assertFalse(ok, 'la lecture doit échouer')
	T.assertTrue(tostring(err):find('sourdine_carte : carte source introuvable', 1, true) ~= nil,
		'message explicite : ' .. tostring(err))
	T.assertTrue(tostring(err):find('maps/iv2_inexistant.gdsmap', 1, true) ~= nil,
		'fichier nommé : ' .. tostring(err))
	game = nil
end)

T.test('sourdine_carte : sans getMapExists (vieux mock), lireJeu délègue à readMap', function()
	local carte = dofile('../../files/scripts/sourdine_carte.lua')
	game = {
		readMap = function(path) error('readMap appelé pour ' .. tostring(path)) end,
	}
	local ok, err = pcall(carte.lire, { source = 'poche', etapes = {} })
	T.assertFalse(ok)
	T.assertTrue(tostring(err):find('readMap appelé pour maps/poche.gdsmap', 1, true) ~= nil,
		'la garde laisse passer quand getMapExists est absent : ' .. tostring(err))
	T.assertTrue(tostring(err):find('carte source introuvable', 1, true) == nil)
	game = nil
end)

T.run()
