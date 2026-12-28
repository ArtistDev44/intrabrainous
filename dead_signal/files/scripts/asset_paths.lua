-- Resolution des assets charges apres le boot du mod.
-- Le jeu remet MOD_DIRECTORY a nil des que files/main.lua retourne. Les modules
-- actives plus tard par le mutator recoivent donc le dossier capture au boot et
-- résolvent ici leurs chemins, sans charger d'asset pendant le boot.
--
-- Preuves du format « mods/<mod>/files/... » (desassemblage LuaJIT + crashlogs
-- du 2026-12-23) :
--   - engine/extrafilesystem.lua:150 loadLocalMod recoit le chemin ABSOLU
--     (« S:/steamapps/common/Intravenous 2/mods/<mod>/files/ », construits dans
--     loadMods ligne 69 via getWorkingDirectory() .. getModFolder() ..
--     'files/') et le pose dans MOD_DIRECTORY pendant le main.lua seulement.
--   - engine/sound_loader_thread.lua fait love.audio.newSource(item.path) dans
--     son thread : un chemin absolu S:/... y est refuse (« Could not open
--     file S:/... Does not exist. », crashlog 18:54:08).
--   - Les chemins relatifs a la racine du jeu resolvent dans les threads :
--     sons vanilla « sounds/... » (zip de l'exe) et DLC
--     « dlc/iv1_campaign_remaster/... » (fichiers OS hors zip, charges par
--     cache.newSound dans le thread musique, game/music/music_playlist.lua:135).
--     Le meme resolver C++ (love.dll) sert love.audio.newSource partout.
--   - Seul montage explicite : love.filesystem.mount(getSourceBaseDirectory(),
--     'intravenous/') (engine/init.lua) — le prefixe « intravenous/ » est une
--     ALTERNATIVE si « mods/... » s'avere muette en jeu (a tester par le
--     parent, ce module ne peut pas lancer le jeu).
local asset_paths = {}

--- Extrait la racine relative d'un mod local depuis le chemin absolu retenu
-- par maps.registerNew. Le thread audio utilise love.audio.newSource dans son
-- propre filesystem : un chemin S:/... y est refuse, alors que mods/<nom>/files/
-- est resolu depuis la racine du jeu. Les effets ET la playlist utilisent cette
-- racine relative ; aucun chemin absolu S:/ n'est transmis aux threads audio.
local function localRoot(modDirectory)
	local normalized = tostring(modDirectory):gsub('\\', '/')
	return normalized:match('^.*/(mods/.*)$') or normalized:match('^(mods/.*)$')
end

--- Retourne path inchange sans dossier, sinon prefixe par la racine utilisable.
-- Les chemins deja absolus ne sont jamais prefixes une seconde fois.
function asset_paths.resolve(modDirectory, path)
	assert(type(path) == 'string' and path ~= '', 'chemin asset invalide')
	if modDirectory == nil or modDirectory == '' then return path end
	if path:match('^/') or path:match('^%a:[/\\]') or path:match('^[/\\][/\\]') then
		return path
	end
	local directory = localRoot(modDirectory) or tostring(modDirectory)
	directory = directory:gsub('[/\\]+$', '')
	if directory == '' then return path end
	return directory .. '/' .. path
end

return asset_paths
