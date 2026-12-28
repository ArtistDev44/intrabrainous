-- DEAD SIGNAL — point d'entree minimal du mod.
--
-- Au chargement du jeu, seul scripts/bootstrap.lua est requis. Il declare la
-- carte QUARANTAINE et les mutators indépendants « zombie » et « waves ».
-- Le contrôleur, l'audio, les localisations de gameplay et les assets ne sont
-- charges que lorsqu'au moins l'un des deux est actif (apply/postLoad).

-- Le chargeur de mods du jeu (game/steam.lua, makeRequireMethod) ne garde rien :
-- chaque require relit le fichier et en crée une nouvelle copie. Le bootstrap
-- chargeait les sons dans une copie d'audio_director, le contrôleur en lisait
-- une autre, vide, et refusait de les jouer : aucun son du mod en jeu.
-- Tous les scripts du mod partagent cet environnement, donc ce require aussi.
local loadModule, modules = require, {}
require = function(name)
	if modules[name] == nil then modules[name] = loadModule(name) end
	return modules[name]
end

-- MODENV n'a pas `package` : sans cette table, package.loaded[...] (un module déjà chargé,
-- sans le charger) plantait en jeu. C'est le cache ci-dessus.
package = { loaded = modules }

-- L'arbalète est une arme à part entière : elle existe avec ou sans le mode zombie.
local okBow, errBow = pcall(function() require('scripts/crossbow').install() end)
if not okBow then
	print('[DS] ERREUR arbalète : ' .. tostring(errBow))
end

-- Balles de la mitrailleuse des égouts : classe enregistrée au démarrage, comme le carreau.
local okGun, errGun = pcall(function() require('scripts/sewer_gun').install() end)
if not okGun then
	print('[DS] ERREUR mitrailleuse : ' .. tostring(errGun))
end

-- Fiche « Aide des touches » (P, Options > Commandes) et section Dead Signal de cet onglet.
local okHelp, errHelp = pcall(function()
	require('scripts/help_card').install(require('scripts/help_sheet'))
	require('scripts/options_menu').install()
end)
if not okHelp then
	print('[DS] ERREUR aide et réglages : ' .. tostring(errHelp))
end

-- Partie faite avec le mod Drone puis reprise sans lui (scripts/orphans.lua).
local okOrphans, errOrphans = pcall(function() require('scripts/orphans').install() end)
if not okOrphans then
	print('[DS] ERREUR armes d’un mod absent : ' .. tostring(errOrphans))
end

-- Colonne d'armes du HUD à la hauteur de l'écran, et touche « Weapon #7 ».
local okColumn, errColumn = pcall(function()
	require('scripts/weapon_column').install()
	require('scripts/weapon_seven').install()
end)
if not okColumn then
	print('[DS] ERREUR colonne d’armes : ' .. tostring(errColumn))
end

local ok, bootstrap = pcall(require, 'scripts/bootstrap')
if not ok or not bootstrap then
	print('[DS] ERREUR require scripts/bootstrap : ' .. tostring(bootstrap))
	return
end

-- MOD_DIRECTORY n'est pas expose dans MODENV. Le bootstrap recupere donc le
-- dossier reel via maps:getData('quarantine').modDirectory apres l'enregistrement
-- de la map, sans charger les assets tant que le mutator est inactif.
local okStart, errStart = pcall(bootstrap.start)
if not okStart then
	print('[DS] ERREUR initialisation bootstrap : ' .. tostring(errStart))
end

-- Au rechargement après une mort, le jeu peut appeler finishLoad sur une goutte de sang qui n'a
-- pas de données de sauvegarde : loadActor(nil) plante la partie (blood_droplet.lua:68).
local okDroplet, errDroplet = pcall(function()
	local class = objects and objects.registeredByID and objects.registeredByID['blood_droplet']
	local finish = class and class.finishLoad
	if not finish then return end
	class.finishLoad = function(self, ...)
		if self.saveData == nil then return end
		return finish(self, ...)
	end
end)
if not okDroplet then print('[DS] goutte de sang : ' .. tostring(errDroplet)) end

-- SOURDINE, les trois chapitres (tools/map_sourdine/). Déclarés ici, après le bootstrap, puis
-- ajoutés au groupe « Zombie » de « Load map ». Une carte en panne n'empêche pas les autres.
-- chaque texte est nommé en entier : le contrôle d'isolation lit les require tels quels
-- Troisième champ : la recette d'un chapitre joué sur une carte du jeu retouchée au chargement
-- (scripts/sourdine_carte.lua) ; sans lui, le chapitre a sa carte maps/<id>.gdsmap.
for _, chapter in ipairs({
	{ 'sourdine_1', function() require('maps/sourdine_1_localization') return require('maps/sourdine_1') end,
		'sourdine_recette_1' },
	{ 'sourdine_2', function() require('maps/sourdine_2_localization') return require('maps/sourdine_2') end,
		'sourdine_recette_2' },
	{ 'sourdine_3', function() require('maps/sourdine_3_localization') return require('maps/sourdine_3') end,
		'sourdine_recette_3' },
}) do
	local id, texts, recette = chapter[1], chapter[2], chapter[3]
	local okSourdine, errSourdine = pcall(function()
		local champs = texts()
		if recette then
			require('scripts/sourdine_carte').enregistrer(recette, id, champs)
		else
			maps:registerModMap('maps/', id .. '.gdsmap')
		end
		for _, category in ipairs(maps.registeredMapCategories or {}) do
			if category.id == 'ds_zombie' and category.levelList then
				table.insert(category.levelList, id)
			end
		end
	end)
	if not okSourdine then
		print('[DS] ERREUR map ' .. id .. ' : ' .. tostring(errSourdine))
	end
end
