-- DEAD SIGNAL — sa page de la fiche « Aide des touches » (scripts/help_card.lua).
-- Les commandes du jeu et des mods sont lues à l'ouverture (réattributions comprises).
-- Les touches écrites dans le mod sont des positions : h.key donne la lettre de CE clavier.
local config = require('scripts/config')
local mod_keys = require('scripts/mod_keys')

local help_sheet = { id = 'dead_signal', order = 1 }

function help_sheet.title() return 'Dead Signal' end

function help_sheet.rows(h)
	local tr, cmd, key = h.tr, h.command, h.key
	local none = tr('clavier seul', 'keyboard only')
	local function game(fr, en, name) return { tr(fr, en), cmd(name), cmd(name) } end
	return {
		{ tr('Combat et survie', 'Combat and survival') },
		{ tr('Morsure : marteler pour se dégager', 'Bitten: mash to break free'), cmd('MELEE'), 'X' },
		game('Zombie à terre : coup de crosse', 'Downed zombie: rifle butt', 'MELEE'),
		game('Zombie à terre : achever au pied', 'Downed zombie: finish off', 'INTERACT'),
		game('Viser (un corps qui se relève aussi)', 'Aim (rising corpses too)', 'AIM'),
		game('Tirer (arbalète comprise)', 'Shoot (crossbow too)', 'FIRE'),
		game('Recharger', 'Reload', 'RELOAD'),
		game('Ouvrir ou enfoncer une porte', 'Open or bash a door', 'CLIMB'),
		game('Porte fermée : clouer une planche', 'Closed door: nail a plank', 'INTERACT'),
		game('Changer de masque ou de filtre, tout près', 'Change mask or filter, up close', 'INTERACT'),
		game('Lunettes de vision nocturne', 'Night vision goggles', 'NIGHTVISION'),
		game('Katana (modificateur Katana)', 'Katana (Katana mutator)', 'WEAPON3'),

		{ tr('Plans', 'Maps') },
		{ tr('Plan des caches (mode Vagues)', 'Cache map (Waves)'), h.key(mod_keys.current('cacheMap')), none },
		{ tr('Carte d’ensemble (ANTIDOTE)', 'Overview map (ANTIDOTE)'), h.key(mod_keys.current('guideMap')), none },
		{ tr('Sur le plan : choisir / annuler', 'On the map: choose / cancel'),
			key(1) .. ' / ' .. key(2), none },

		{ tr('Base et tourelles (Vagues)', 'Base and turrets (Waves)') },
		{ tr('Ouvrir le choix ; poser, tourner', 'Open the choice; deploy, turn'), key(mod_keys.current('place')),
			tr('croix haut', 'D-pad up') },
		{ tr('Choix ouvert : modèle ou article suivant', 'Choice open: next turret or item'), key(mod_keys.current('category')),
			tr('croix gauche / droite', 'D-pad left / right') },
		{ tr('Acheter, réparer, améliorer, prendre', 'Buy, repair, upgrade, take'), key(mod_keys.current('buy')), 'A' },
		{ tr('Choix ouvert : recharger la tourelle', 'Choice open: reload the turret'), key(mod_keys.current('buy')), 'A' },
		{ tr('Fermer le choix (ou s’éloigner)', 'Close the choice (or walk away)'), key('escape'), 'B' },

		{ tr('Récit et bonus', 'Story and bonuses') },
		{ tr('Choisir un bonus', 'Pick a bonus'), tr('flèches + Entrée, pavé 1-3', 'arrows + Enter, numpad 1-3'),
			tr('croix + A', 'D-pad + A') },
		{ tr('Récit : avancer / tout passer', 'Story: next / skip all'),
			key(1) .. ' / ' .. key('escape'), 'X' },

		{ tr('Mode Debug seulement', 'Debug mode only') },
		{ tr('Liste des essais', 'Trials list'), key('delete') .. ' (F6)', none },
		{ tr('Vague ou séquence préc. / suiv.', 'Previous / next wave or scene'),
			key('pageup') .. ' / ' .. key('pagedown'), none },
		{ tr('Vagues : moment / menu', 'Waves: time of day / menu'), key('end') .. ' / ' .. key('home'), none },
		{ tr('Provoquer une morsure', 'Force a bite'), key(config.bite.debugKey), none },
		{ tr('Banc d’essai : liste / bon / problème', 'Test bench: list / good / bad'), 'F3 / F2 / F4', none },

		-- « Dark Ambience Loop » est en CC-BY 3.0 : cette ligne est obligatoire (LICENSES.md)
		{ tr('Musiques du mode zombie', 'Zombie mode music') },
		{ 'Dark Ambience Loop (CC-BY 3.0)', 'Iwan Gabovitch', 'Iwan Gabovitch' },
		{ tr('   son site', '   website'), 'qubodup.net', 'qubodup.net' },
		{ 'Post Apocalyptic Wastelands (CC0)', 'Juhani Junkala', 'Juhani Junkala' },
		{ 'Infestation in the Control Room (CC0)', 'Joth', 'Joth' },
	}
end

return help_sheet
