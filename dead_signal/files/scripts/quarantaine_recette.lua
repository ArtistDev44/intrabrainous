-- QUARANTAINE — USINE (id 'quarantine_usine' = config.mapIDUsine) — la carte DLC iv1_5
-- « Repurposed Factory » (dlc/iv1_campaign_remaster), retouchée au chargement par
-- scripts/sourdine_carte.lua. SECONDE map : l'ancienne QUARANTAINE (id 'quarantine',
-- maps/quarantine.gdsmap) est conservée à l'identique. Enregistrée dans scripts/bootstrap.lua
-- via sourdine_carte.enregistrer('quarantaine_recette', 'quarantine_usine', …).
-- DONNÉES SEULEMENT (ni fonction ni require) ; unités : cases de 16 px.
-- DLC iv1_campaign_remaster REQUIS (sans lui, lireJeu lève une erreur qui nomme la source).
--
-- Choix d'implantation (mesures hors jeu : tools/map_quarantaine/choix_implantation.py, sortie
-- diagnostics/quarantaine_refonte/implantation.txt) :
--  * Depart (111.125, 69.125) = px (1778, 1106) : dans la composante PRINCIPALE au niveau corps
--    (rayon 14 px). Le player_spawn d'origine (210, 26) est dans la bande nord, composante SÉPARÉE
--    au niveau corps (intersection 0 avec la principale) — d'ou le deplacement.
--  * 30 marqueurs position_marker_u_1..30 (ids IMPOSÉS, sans trou : controller:collectSpawnPoints
--    s'arrete au premier index absent) : 6 sur les issues exterieures praticables pour un corps
--    (nord x 0..103, ouest y 0..30/41..66/81..96 — les bords sud et est ne sont PAS relies a la
--    composante principale au niveau corps, memes portes ouvertes), 24 en couronne autour du centre
--    de la composante (boite x 0..180, y 0..227 ; centre case (90, 113.5)) a 550-1300 px, pour que
--    des vagues arrivent de toutes les directions. Tous dans la composante principale (corps 14 px,
--    donc accessibles aux infectes de 12 px) ; 26 sur 30 aussi praticables au corps 16 px depuis le
--    depart (routes ci-dessous ; u_18, u_24, u_27, u_29 ne passent qu'au corps 14).
--  * Bande nord CONDAMNÉE : le door_garage (143.9, 44.9) reste ferme et sa poignee
--    (interaction_handle_u_5) est retiree — rien ne peut l'ouvrir. Mesure : meme en retirant le
--    garage (ou tous les garages), la bande nord ne rejoint pas la composante principale au niveau
--    corps ; la condamner ne ferme donc aucun passage praticable.
--  * L'avant-poste « For Supplies » n'est PAS aménagé ici : sa position est calculee en jeu par
--    base_site.choose (turrets.lua, sans court-circuit sur config.mapID) et base.lua est relatif au
--    centre ; base_site.fit/unseal gerent les murs. Aucun marqueur a moins de 420 px du centre de la
--    composante (emprise de l'enceinte, half = 264 px) ni a moins de 500 px du depart
--    (config.spawn.minDistanceFromPlayer).
--  * Classes de campagne retirees (carte entiere) : cover_point, point_of_interest, security_camera,
--    security_monitor, mod_blueprint. Gardees deliberement : portes (dont 16 verrouillees, points de
--    controle), door_garage, breaker_box, interaction_handle (sauf la poignee du garage nord),
--    closet, sitable_object, vent_entry, pickups (ammo/bandage/armor/pizza/dropped_weapon/money),
--    lampes et interrupteurs. Les controleurs de patrouille, vents et wires ne referencent aucun id
--    supprime (verifie hors jeu).
--
-- Controles : python3 dead_signal/tools/map_sourdine/recette.py quarantaine_recette --equivalence
--             python3 -m unittest dead_signal/tools/tests/ds_test_quarantaine_recette.py
--             luajit dead_signal/tools/tests/test_quarantaine_recette.lua
return {
	source = 'dlc/iv1_campaign_remaster/assets/maps/iv1_5',
	etapes = {
		-- plus rien de la campagne : 44 goon, 6 npc_spawn, extraction, 16 triggers, textes
		{ 'vider', ennemis = true, objectifs = true, declencheurs = true },
		-- les systemes de campagne qui restent (carte entiere)
		{ 'retirer', { 0, 0, 250, 250 }, classes = { 'cover_point', 'point_of_interest', 'security_camera', 'security_monitor', 'mod_blueprint' } },
		-- les 30 marqueurs de spawn (le modele est le position_marker 'laptoproom' de la carte,
		-- retire apres les poses ; w = 0, h = 0 : pose exacte en (x*16, y*16))
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_1', x = 2.125, y = 1.625, w = 0, h = 0 }, -- issue nord
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_2', x = 32.125, y = 1.625, w = 0, h = 0 }, -- issue nord
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_3', x = 62.125, y = 1.625, w = 0, h = 0 }, -- issue nord
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_4', x = 92.125, y = 1.625, w = 0, h = 0 }, -- issue nord
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_5', x = 1.625, y = 43.125, w = 0, h = 0 }, -- issue ouest
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_6', x = 1.625, y = 83.125, w = 0, h = 0 }, -- issue ouest
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_7', x = 119.875, y = 132.125, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_8', x = 90.125, y = 147.875, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_9', x = 58.375, y = 130.125, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_10', x = 53.875, y = 112.875, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_11', x = 60.125, y = 94.875, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_12', x = 68.125, y = 150.875, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_13', x = 68.125, y = 74.875, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_14', x = 144.125, y = 113.625, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_15', x = 116.625, y = 159.625, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_16', x = 90.125, y = 167.375, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_17', x = 43.875, y = 86.875, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_18', x = 33.875, y = 146.625, w = 0, h = 0 }, -- corps 14 seulement
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_19', x = 58.375, y = 59.375, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_20', x = 161.875, y = 113.625, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_21', x = 152.125, y = 149.375, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_22', x = 127.125, y = 174.875, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_23', x = 90.125, y = 185.375, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_24', x = 27.875, y = 77.625, w = 0, h = 0 }, -- corps 14 seulement
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_25', x = 89.875, y = 41.625, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_26', x = 49.375, y = 183.875, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_27', x = 49.375, y = 43.125, w = 0, h = 0 }, -- corps 14 seulement
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_28', x = 44.125, y = 164.125, w = 0, h = 0 },
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_29', x = 84.125, y = 206.125, w = 0, h = 0 }, -- corps 14 seulement
		{ 'objet', classe = 'position_marker', id = 'position_marker_u_30', x = 123.875, y = 204.125, w = 0, h = 0 },
		-- le marqueur de campagne 'laptoproom' (case 167.2, 83.8), qui a servi de modele
		{ 'retirer', { 160, 76, 175, 90 }, classes = { 'position_marker' } },
		-- le depart, dans la composante principale, face au centre de l'usine (angle en radians)
		{ 'depart', 111.125, 69.125, angle = 2.0 },
		-- bande nord condamnee : la poignee du door_garage (143.9, 44.9) part (case 149.4, 45.9)
		{ 'retirer', { 147, 43, 152, 49 }, classes = { 'interaction_handle' } },
	},
	points = {
		depart = { 111.125, 69.125 },
		centre = { 90, 113.5 }, -- centre de la boite englobante de la composante principale (corps)
	},
	-- routes de controle (corps 16 px, portes verrouillees fermees) : du depart vers chaque marqueur
	-- praticable a ce rayon ; u_18, u_24, u_27, u_29 ne passent qu'au corps 14 px (infectes : 12 px)
	routes = {
		{ 'u_1', { 111.125, 69.125 }, { 2.125, 1.625 } },
		{ 'u_2', { 111.125, 69.125 }, { 32.125, 1.625 } },
		{ 'u_3', { 111.125, 69.125 }, { 62.125, 1.625 } },
		{ 'u_4', { 111.125, 69.125 }, { 92.125, 1.625 } },
		{ 'u_5', { 111.125, 69.125 }, { 1.625, 43.125 } },
		{ 'u_6', { 111.125, 69.125 }, { 1.625, 83.125 } },
		{ 'u_7', { 111.125, 69.125 }, { 119.875, 132.125 } },
		{ 'u_8', { 111.125, 69.125 }, { 90.125, 147.875 } },
		{ 'u_9', { 111.125, 69.125 }, { 58.375, 130.125 } },
		{ 'u_10', { 111.125, 69.125 }, { 53.875, 112.875 } },
		{ 'u_11', { 111.125, 69.125 }, { 60.125, 94.875 } },
		{ 'u_12', { 111.125, 69.125 }, { 68.125, 150.875 } },
		{ 'u_13', { 111.125, 69.125 }, { 68.125, 74.875 } },
		{ 'u_14', { 111.125, 69.125 }, { 144.125, 113.625 } },
		{ 'u_15', { 111.125, 69.125 }, { 116.625, 159.625 } },
		{ 'u_16', { 111.125, 69.125 }, { 90.125, 167.375 } },
		{ 'u_17', { 111.125, 69.125 }, { 43.875, 86.875 } },
		{ 'u_19', { 111.125, 69.125 }, { 58.375, 59.375 } },
		{ 'u_20', { 111.125, 69.125 }, { 161.875, 113.625 } },
		{ 'u_21', { 111.125, 69.125 }, { 152.125, 149.375 } },
		{ 'u_22', { 111.125, 69.125 }, { 127.125, 174.875 } },
		{ 'u_23', { 111.125, 69.125 }, { 90.125, 185.375 } },
		{ 'u_25', { 111.125, 69.125 }, { 89.875, 41.625 } },
		{ 'u_26', { 111.125, 69.125 }, { 49.375, 183.875 } },
		{ 'u_28', { 111.125, 69.125 }, { 44.125, 164.125 } },
		{ 'u_30', { 111.125, 69.125 }, { 123.875, 204.125 } },
	},
}
