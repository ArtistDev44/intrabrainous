-- SOURDINE, chapitre 2 : la carte du jeu iv2_map17 (Poste de Police de Théo) devenue l'hôpital, atteinte à pied
-- depuis la planque par les rues du chapitre 1 puis le métro, retouchées au chargement par
-- scripts/sourdine_carte.lua. Données seulement ; unités : cases.
-- Plan : diagnostics/maquettes_v11/chapitre2.png. Lieux et portes du chapitre : sourdine_zones_2.lua.
-- Contrôle : python3 dead_signal/tools/map_sourdine/zones_chapitre2.py
local H = 172           -- iv2_map17 : x sur la carte = x d'origine + H (y inchangé)
local Q = 209           -- le quartier du chapitre 1 : y sur la carte = y du chapitre 1 + Q (x inchangé)
local MX, MY = 133, 266 -- le métro (sourdine_brique_metro.lua)

return {
	source = 'iv2_map17',
	taille = { 382, 314 }, decalage = { H, 0 }, fond_lumiere = 0,
	etapes = {
		{ 'vider', ennemis = true, objectifs = true, declencheurs = true },
		-- les cartes d'accès et les poignées des volets : aucun raccourci à ouvrir
		{ 'retirer', { H, 0, 382, 260 }, classes = { 'keycard', 'keycard_pickup', 'interaction_handle' } },

		-- la même planque, les mêmes rues : la carte du chapitre 1 telle qu'elle est jouée
		{ 'greffer', 'sourdine_recette_1', { 0, 36, 134, 103 }, { 0, 36 + Q } },
		-- le métro, station Saint-Paul puis station Hôpital
		{ 'greffer', 'sourdine_brique_metro', { 1, 0, 151, 34 }, { 1 + MX, MY }, sons = true },
		-- l'allée du local technique trop étroite pour la flèche : la caisse sous le groupe retirée
		{ 'retirer', { 254, 287, 257, 290 }, classes = { 'map_obstacle' } },
		-- du carrefour à la bouche ; le reste du quartier est fermé
		{ 'mur', { 133, 36 + Q, 134, 74 + Q }, 3 },
		{ 'mur', { 133, 78 + Q, 134, 103 + Q }, 3 },
		{ 'mur', { 134, 74 + Q, 135, 78 + Q }, 0 },
		{ 'sol', { 132, 74 + Q, 136, 78 + Q }, 1306 },
		{ 'mur', { 105, 82 + Q, 115, 83 + Q }, 3 },
		-- le quartier ne s'ouvre pas sur le vide autour de lui
		{ 'mur', { 0, 35 + Q, 134, 36 + Q }, 3 },
		{ 'mur', { 0, 103 + Q, 134, 104 + Q }, 3 },
		-- les portes des maisons et de la planque : fermées pour de bon
		{ 'verrou', { 112, 36 + Q, 134, 103 + Q }, true },
		{ 'verrou', { 33, 87 + Q, 35, 89 + Q }, true },   -- la chambre de Steve, côté salle
		{ 'verrou', { 42, 94 + Q, 44, 96 + Q }, true },   -- la chambre de Steve, côté cuisine
		{ 'verrou', { 52, 91 + Q, 54, 93 + Q }, true },   -- la porte du quai
		{ 'verrou', { 147, 76 + Q, 150, 78 + Q }, true },
		-- fermée à clé au chapitre 1 (une greffe rend les portes ouvertes)
		{ 'verrou', { 5, 82 + Q, 7, 85 + Q }, true },

		-- de la sortie du métro au boulevard (le barrage invisible du niveau d'origine retiré)
		{ 'retirer', { H + 95, 246, H + 112, 264 }, classes = { 'invisible_wall' } },
		{ 'sol', { H + 100, 250, H + 107, MY + 5 }, 1306 },
		{ 'mur', { H + 99, 249, H + 100, MY + 5 }, 3 },
		{ 'mur', { H + 107, 258, H + 108, MY + 5 }, 3 },
		{ 'mur', { H + 100, 250, H + 107, MY + 5 }, 0 },

		-- les rues du poste de police sortent de la carte : fermées à l'ouest et au sud
		{ 'mur', { H - 1, 0, H, 261 }, 3 },
		{ 'mur', { H, 260, H + 100, 261 }, 3 },

		-- l'hôpital : les accès que le poste de police a en trop
		{ 'mur', { H + 101, 150, H + 122, 151 }, 6 },          -- F1 : barrage de brancards
		{ 'mur', { H + 24, 140, H + 52, 141 }, 6 },            -- F7 : l'allée ouest du jardin
		{ 'verrou', { H + 45, 86, H + 48, 89 }, true },        -- F2
		{ 'retirer', { H + 45, 126, H + 50, 131 }, classes = { 'keycard_door' } },
		{ 'mur', { H + 47, 127, H + 48, 130 }, 3 },            -- F3
		{ 'verrou', { H + 124, 152, H + 127, 155 }, true },    -- F5 : porte ouest de l'annexe
		{ 'verrou', { H + 138, 170, H + 141, 173 }, true },    -- F6 : sous le tas
		-- les autres portes fermées du poste : ni coup de pied ni crochetage
		{ 'verrou', { H + 106, 86, H + 109, 89 }, true },
		{ 'verrou', { H + 120, 78, H + 123, 80 }, true },
		{ 'verrou', { H + 53, 130, H + 56, 133 }, true },
		{ 'verrou', { H + 56, 140, H + 59, 143 }, true },
		{ 'verrou', { H + 73, 152, H + 76, 154 }, true },
		{ 'verrou', { H + 52, 150, H + 62, 156 }, true },
		{ 'verrou', { H + 76, 121, H + 79, 124 }, true },
		{ 'verrou', { H + 91, 122, H + 94, 125 }, true },
		{ 'verrou', { H + 76, 136, H + 79, 139 }, true },
		{ 'verrou', { H + 122, 184, H + 126, 187 }, true },
		{ 'verrou', { H + 142, 212, H + 146, 215 }, true },
		{ 'verrou', { H + 121, 64, H + 124, 67 }, true },
		{ 'verrou', { H + 72, 225, H + 76, 228 }, true },
		-- le point de contrôle du couloir nord n'a plus de lecteur : ouvert
		{ 'retirer', { H + 110, 79, H + 114, 84 }, classes = { 'keycard_door' } },
		-- le sas de la quarantaine : c'est la campagne qui le tient fermé (sourdine_zones_2.lua : verrous)
		{ 'verrou', { H + 107, 75, H + 110, 78 }, false },
		-- la maternité : sa porte nord ouverte
		{ 'verrou', { H + 161, 146, H + 165, 149 }, false },
		-- la chaise devant le tableau électrique : le passage trop étroit pour la flèche
		{ 'retirer', { 276, 101, 279, 103 }, classes = { 'map_obstacle' } },
		-- l'allée de l'atelier, vers la sortie : élargie (les deux fraiseuses retirées)
		{ 'retirer', { 306, 159, 309, 166 }, classes = { 'map_obstacle' } },
		-- volet des urgences levé (les autres restent baissés)
		{ 'retirer', { H + 90, 155, H + 105, 160 }, classes = { 'door_garage' } },
		-- la porte de secours percée des vestiaires vers la cour
		{ 'porte', H + 147, 104, sens = 'h', quad = 'Door_metal_1' },

		-- des fourgons bâchés à la place des voitures de police du parking nord
		{ 'retirer', { H + 106, 108, H + 166, 142 }, classes = { 'map_obstacle', 'map_obstacle_visblocker' } },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_truck', x = H + 128, y = 116, w = 62, h = 180, angle = 4 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_truck', x = H + 158, y = 117, w = 62, h = 180, angle = -6 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_truck', x = H + 156, y = 136, w = 62, h = 180, angle = 90 },
		-- devant les urgences, les deux fourgons de police qui restent (police_car_5/6) : une ambulance
		-- (fourgonnette blanche Car_12_4, boîte 44x99 comme sur les cartes du jeu), un fourgon bâché et
		-- un brancard à côté ; une seconde ambulance dans le parking nord
		{ 'retirer', { H + 80, 148, H + 92, 162 }, classes = { 'map_obstacle', 'map_obstacle_visblocker' } },
		{ 'objet', classe = 'map_obstacle', quad = 'Car_12_4', x = H + 85, y = 152.5, w = 44, h = 99, angle = 90 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_truck', x = H + 85, y = 159.5, w = 62, h = 180, angle = 90 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_h_gurney', x = H + 89.5, y = 155.5, w = 26, h = 62, angle = 90 },
		{ 'objet', classe = 'map_obstacle', quad = 'Car_12_4', x = H + 120, y = 128, w = 44, h = 99, angle = 90 },

		-- la planque : la chambre de Steve n'est plus la même
		{ 'objet', classe = 'map_decor', quad = 'ds_h_candles', x = 31.5, y = 87 + Q, w = 44, h = 34, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_blood_pool', x = 35.5, y = 90 + Q, w = 56, h = 46, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_handprints', x = 33.5, y = 89.5 + Q, w = 44, h = 30, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_mattress', x = 38, y = 99 + Q, w = 46, h = 70, angle = 90, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_glass', x = 37, y = 84 + Q, w = 48, h = 34, angle = 40, depth = 10 },
		-- les rues du chapitre 1, quelques jours plus tard
		{ 'objet', classe = 'map_decor', quad = 'ds_h_corpse', x = 63, y = 62 + Q, w = 50, h = 56, angle = 120, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_blood_pool', x = 64, y = 45.5 + Q, w = 56, h = 46, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_drag_straight', x = 88, y = 46 + Q, w = 24, h = 48, angle = 90, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_body_pile_1', x = 108.5, y = 60 + Q, w = 88, h = 76, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_blood_pool', x = 111, y = 74 + Q, w = 56, h = 46, angle = 30, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_papers', x = 122, y = 76 + Q, w = 56, h = 44, angle = 20, depth = 10 },

		-- la sortie de la station et le boulevard : la manifestation est arrivée jusqu'ici
		{ 'objet', classe = 'map_decor', quad = 'ds_h_papers', x = H + 103, y = 240, w = 56, h = 44, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_footprints', x = H + 102, y = 215, w = 30, h = 64, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_car_burnt_3', x = H + 90, y = 189, w = 46, h = 104, angle = 90 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_car_burnt_1', x = H + 117, y = 187, w = 46, h = 104, angle = 70 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_tank', x = H + 70, y = 188, w = 90, h = 172, angle = 90 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_msg_dead', x = H + 112, y = 196, w = 164, h = 28, angle = 0, depth = 10 },
		-- le parvis de tri : des lits partout, les bonbonnes S-7 dans leurs caisses
		{ 'objet', classe = 'map_obstacle', quad = 'ds_h_gurney', x = H + 100, y = 178, w = 26, h = 62, angle = 70 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_h_hospital_bed', x = H + 116, y = 171, w = 36, h = 70, angle = 90 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_h_sheeted_bed', x = H + 99, y = 167, w = 36, h = 70, angle = 0 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_h_sheeted_bed', x = H + 118, y = 163, w = 36, h = 70, angle = 15 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_h_hospital_bed', x = H + 96, y = 172, w = 36, h = 70, angle = 100 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_h_hospital_bed', x = H + 90, y = 174, w = 36, h = 70, angle = 0 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_h_sheeted_bed', x = H + 100, y = 186, w = 36, h = 70, angle = 90 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_crate_army_2', x = H + 120, y = 176, w = 48, h = 30, angle = 10 },
		{ 'objet', classe = 'map_obstacle', quad = 'ds_crate_army_1', x = H + 121.5, y = 178.5, w = 50, h = 28, angle = 40 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_bodybags', x = H + 116, y = 157, w = 90, h = 64, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_bodybags', x = H + 98, y = 182, w = 90, h = 64, angle = 80, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_blood_pool', x = H + 111, y = 176, w = 56, h = 46, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_sign_urgences', x = H + 108, y = 160, w = 80, h = 20, angle = 0, depth = 45 },
		-- les urgences, les admissions, les chambres
		{ 'objet', classe = 'map_decor', quad = 'ds_h_drag_straight', x = H + 88, y = 150, w = 24, h = 48, angle = 90, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_blood_pool', x = H + 79, y = 147, w = 56, h = 46, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_papers', x = H + 64, y = 146, w = 56, h = 44, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_corpse_sitting', x = H + 72, y = 112, w = 48, h = 44, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_drag_straight', x = H + 74, y = 90, w = 24, h = 48, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_msg_noise', x = H + 95, y = 82.5, w = 152, h = 28, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_blood_pool', x = H + 115, y = 93, w = 56, h = 46, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_iv_stand', x = H + 96, y = 60, w = 30, h = 30, angle = 0, depth = 30 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_iv_stand', x = H + 119, y = 60, w = 30, h = 30, angle = 0, depth = 30 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_papers', x = H + 114, y = 62, w = 56, h = 44, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_scratches', x = H + 138, y = 75, w = 34, h = 30, angle = 0, depth = 10 },
		-- la cour, puis la maternité
		{ 'objet', classe = 'map_decor', quad = 'ds_h_msg_up', x = H + 141, y = 108, w = 140, h = 28, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_body_pile_2', x = H + 130, y = 130, w = 76, h = 66, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_drag_end', x = H + 158, y = 146, w = 34, h = 52, angle = 0, depth = 10 },
		{ 'objet', classe = 'map_decor', quad = 'ds_h_blood_pool', x = H + 150, y = 158, w = 56, h = 46, angle = 0, depth = 10 },
		-- le départ, dans la planque
		{ 'depart', 36, 83 + Q, angle = 180 },
	},
	points = {
		depart = { 36, 83 + Q }, chambre = { 33.5, 88 + Q }, steve = { 36, 93 + Q }, ruelle = { 59, 59 + Q },
		sortie_metro = { H + 103, 255 }, breche = { H + 147, 104 }, tas = { H + 139, 171.5 },
	},
	routes = {
		{ 'planque', { 36, 83 + Q }, { 33.5, 86 + Q }, { 38.5, 78 + Q }, { 53, 68.5 + Q }, { 59, 59 + Q } },
		{ 'ville', { 59, 59 + Q }, { 63, 46 + Q }, { 110, 46 + Q }, { 110.5, 72 + Q }, { 111, 76 + Q }, { 133, 76 + Q }, { 137, 285 } },
		{ 'metro', { 137, 285 }, { MX + 27, MY + 19 }, { MX + 46, MY + 16 }, { MX + 64, MY + 17 }, { MX + 72, MY + 28 },
			{ MX + 90, MY + 27 }, { MX + 105, MY + 28 }, { MX + 118, MY + 20 }, { MX + 132, MY + 20 }, { MX + 140.5, MY + 27 },
			{ MX + 140.5, MY + 9 }, { H + 103, 255 } },
		{ 'urgences', { H + 103, 255 }, { H + 101, 236 }, { H + 104, 190 }, { H + 108, 157 }, { H + 90, 150 }, { H + 78, 147 },
			{ H + 61.5, 146 } },
		{ 'sous_sol', { H + 61.5, 146 }, { H + 74, 143 }, { H + 74, 81 }, { H + 114, 81 }, { H + 117.5, 86 }, { H + 114, 101 },
			{ H + 102, 101 } },
		{ 'quarantaine', { H + 102, 101 }, { H + 117.5, 86 }, { H + 108.5, 79 }, { H + 108, 69 }, { H + 98, 62 }, { H + 116, 62 } },
		{ 'chambre12', { H + 116, 62 }, { H + 108.5, 74 }, { H + 108, 80 }, { H + 136.5, 80 }, { H + 141, 69 }, { H + 141, 50 } },
		{ 'sortie', { H + 141, 50 }, { H + 141, 69 }, { H + 137, 81 }, { H + 148, 81 }, { H + 147, 101 }, { H + 147, 110 },
			{ H + 135, 125 }, { H + 163, 145 }, { H + 163, 155 }, { H + 148, 160 }, { H + 139, 166 }, { H + 139, 176 }, { H + 140, 180 } },
	},
}
