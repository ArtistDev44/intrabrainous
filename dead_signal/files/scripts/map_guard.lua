-- DEAD SIGNAL — garde-fou game.readMap (crashlog 2026-12-27 20-36-31).
--
-- Cause racine (preuves : _reference/api_dump) :
--   - game/game.lua:441-442, game.readMap (proto child245 line 441) :
--       local decompressed = love.data.decompress('string',
--         game.MAP_COMPRESSION_ALGORITHM, love.filesystem.read(mapPath))
--     le résultat de love.filesystem.read n'est JAMAIS testé : si le fichier
--     carte est absent ou illisible, read rend nil et decompress lève
--     « bad argument #3 to 'decompress' (string expected, got nil) ».
--   - Le jeu a pourtant game.getMapExists (game/game.lua:447, proto child244 :
--     love.filesystem.getInfo(mapPath) ~= nil) qu'il n'utilise pas ici.
--   - L'appel a lieu dans le coroutine de chargement (loadingScreen.draw,
--     game/loading_screen.lua:180-196, resume puis love.errorhandler) : toute
--     erreur y est fatale et le traceback ne montre que la chaîne de draw,
--     d'où un message cryptique sans le chemin fautif.
--
-- Chemins qui peuvent arriver ici avec un fichier absent :
--   - maps:readMap (game/maps.lua:708) retombe sur game.readMap(getMapPath(id))
--     quand l'id n'est pas dans maps.registeredByID — par ex. une carte du mod
--     dont l'enregistrement a échoué (main.lua avale l'erreur dans un pcall) :
--     « maps/sourdine_X.gdsmap » n'existe pas pour les chapitres à recette ;
--   - le readMapFile par défaut (game/maps.lua:434) pour une entrée sans
--     readMapFile propre ;
--   - scripts/sourdine_carte.lua, lireJeu, sur une carte source de recette
--     absente ;
--   - une installation manuelle pendant que le jeu tourne (fichier en cours
--     de copie ou déjà supprimé) — fenêtre observée le 27/12 à 20:36.
--
-- Correctif : envelopper game.readMap pour vérifier l'existence AVANT (via
-- game.getMapExists, qui lit dans l'environnement JEU — MODENV ne donne pas
-- love.filesystem.getInfo aux mods) et lever une erreur qui NOMME le fichier
-- manquant au lieu du message decompress cryptique. Une carte illisible reste
-- un chargement impossible : on ne peut pas l'éviter, seulement l'expliquer.
-- Le cas normal (fichier présent) délègue à l'original, inchangé.
local map_guard = {}

--- Installe le garde-fou. `gameAPI` est la table globale `game` du jeu
--- (injectée explicitement dans les tests hors jeu). Rend true si le garde-fou
--- est en place (déjà installé compris), false sinon.
function map_guard.install(gameAPI, printFn)
	if gameAPI == nil then gameAPI = game end -- globale MODENV
	if printFn == nil then printFn = print end
	if type(gameAPI) ~= 'table' then
		if printFn then printFn('[DS] map_guard : table game absente, garde-fou NON installé') end
		return false
	end
	if gameAPI.__dsReadMapGuarded then return true end -- déjà en place
	local original = rawget(gameAPI, 'readMap')
	if type(original) ~= 'function' then
		if printFn then printFn('[DS] map_guard : game.readMap absent, garde-fou NON installé') end
		return false
	end
	local getExists = rawget(gameAPI, 'getMapExists')
	gameAPI.readMap = function(mapPath, ...)
		if type(getExists) == 'function' and not getExists(mapPath) then
			error(('DEAD SIGNAL : fichier carte introuvable ou illisible : %s')
				:format(tostring(mapPath)), 2)
		end
		return original(mapPath, ...)
	end
	gameAPI.__dsReadMapGuarded = true
	if printFn then printFn('[DS] map_guard : game.readMap protégé (fichier absent = erreur explicite)') end
	return true
end

return map_guard
