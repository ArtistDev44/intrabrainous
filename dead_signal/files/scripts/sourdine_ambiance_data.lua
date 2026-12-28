-- DEAD SIGNAL — SOURDINE : l'ambiance, en données (moteur : scripts/sourdine_ambiance.lua).
--
-- Un chapitre ne déclare que ses zones et ses moments :
--   zones      { lieu = <préréglage>, etapes = { n } (régions du fichier de zones) ou rect = { x0, y0, x1, y1 } }
--   meteo      { { des = scène, pluie = true|false } } : la dernière entrée atteinte gagne
--   coupures   { des = scène, delai = s, etapes|rect, part = 0..1 } : les lampes du quartier s'éteignent
--   incendies  { x, y, r, des = scène, flammes = false (le décor brûle déjà) }
--   evenements { id, des|scene, delai, etapes|rect, son, x, y, duree (boucle : alarme), cle (réplique) }
--   radios     { id, x, y, r, des, cle } : un poste qui grésille et parle quand on passe
--   appels     { scene, apres = s, cle } : Steve ou la radio officielle, sans lieu
--   stades     { scène = 1..5 } : état de Steve à la radio (parasites de plus en plus forts)
-- « des » : à partir de cette scène ; « scene » : dans celle-ci seulement.
local data = {}

-- boucles : son -> volume (0 à 1). bruits : sons brefs autour du joueur, toutes les `tous` secondes.
data.LIEUX = {
	planque = { boucles = { ds_amb_batiment = 0.25 } },
	rue = { boucles = {}, bruits = { tous = { 25, 55 }, 'ds_amb_corbeau', 'ds_amb_lointaine_1', 'ds_amb_lointaine_2' } },
	rue_nuit = { boucles = { ds_amb_grillons_doux = 0.5 },
		bruits = { tous = { 18, 40 }, 'ds_amb_lointaine_1', 'ds_amb_benne', 'ds_amb_verre' } },
	cour = { boucles = {}, bruits = { tous = { 20, 45 }, 'ds_amb_corbeau', 'ds_amb_feuilles' } },
	boutique = { boucles = { ds_amb_tableau = 0.35 }, bruits = { tous = { 7, 18 }, 'ds_amb_goutte_1', 'ds_amb_goutte_2' } },
	barrage = { boucles = {}, bruits = { tous = { 14, 30 }, 'ds_amb_radio_voix', 'ds_amb_lointaine_2', 'ds_amb_corbeau' } },
	maison = { boucles = { ds_amb_batiment = 0.45 }, bruits = { tous = { 9, 22 }, 'ds_amb_craquement' } },
	jardin = { boucles = { ds_amb_grillons_doux = 0.6 }, bruits = { tous = { 15, 30 }, 'ds_amb_feuilles', 'ds_amb_branche' } },
	-- pour les chapitres 2 et 3 (et le métro)
	metro = { boucles = { ds_amb_tunnel = 0.8 },
		bruits = { tous = { 8, 20 }, 'ds_amb_goutte_1', 'ds_amb_goutte_2', 'ds_amb_rame' } },
	station = { boucles = { ds_amb_tunnel = 0.4, ds_amb_tableau = 0.25 },
		bruits = { tous = { 20, 40 }, 'ds_amb_carillon', 'ds_amb_rame' } },
	hopital = { boucles = { ds_amb_hopital = 0.6 },
		bruits = { tous = { 10, 24 }, 'ds_amb_moniteur', 'ds_amb_carillon', 'ds_amb_goutte_1' } },
	sous_sol = { boucles = { ds_amb_groupe = 0.35 }, bruits = { tous = { 6, 15 }, 'ds_amb_goutte_1', 'ds_amb_goutte_2' } },
	foret = { boucles = { ds_amb_grillons = 0.5, ds_amb_vent = 0.35 },
		bruits = { tous = { 9, 22 }, 'ds_amb_chouette', 'ds_amb_corbeau', 'ds_amb_branche', 'ds_amb_feuilles' } },
}

data.CHAPITRES = {
	-- Chapitre 1 : les étapes 1 à 13 du fichier de zones. Le soir tombe : pluie au barrage, le
	-- courant lâche, les incendies éclairent le retour.
	sourdine_1 = {
		zones = {
			{ lieu = 'planque', etapes = { 1 } }, { lieu = 'cour', etapes = { 2, 7, 13 } },
			{ lieu = 'rue', etapes = { 3, 4 } }, { lieu = 'boutique', etapes = { 5, 6 } },
			{ lieu = 'barrage', etapes = { 8, 9 } }, { lieu = 'maison', etapes = { 10 } },
			{ lieu = 'jardin', etapes = { 11 } }, { lieu = 'rue_nuit', etapes = { 12 } },
		},
		meteo = { { des = 'c1s4', pluie = true } },
		coupures = {
			{ des = 'c1s3b', delai = 8, etapes = { 6 }, part = 0.5 },  -- une lampe sur deux : on voit encore
			{ des = 'c1s5', delai = 90, etapes = { 10 }, part = 0.5 },
			{ des = 'c1s6b', delai = 4, etapes = { 11, 12 } },
		},
		incendies = {
			{ x = 2848, y = 2880, r = 170, des = 'c1s4' },
			{ x = 3552, y = 3264, r = 150, des = 'c1s4' },
			{ x = 2816, y = 2848, r = 170, des = 'c1s6', flammes = false },
			{ x = 1760, y = 1856, r = 170, des = 'c1s6b', flammes = false },
			{ x = 2016, y = 2400, r = 190, des = 'c1s6b' },
			{ x = 1088, y = 848, r = 150, des = 'c1s6b' },
		},
		evenements = {
			{ id = 'verre', scene = 'c1s2', delai = 14, etapes = { 3 }, son = 'ds_amb_verre', x = 2240, y = 1152,
				cle = 'steve_amb_fausse' },
			{ id = 'klaxon', scene = 'c1s2b', delai = 6, etapes = { 4 }, son = 'ds_amb_klaxon', x = 2720, y = 1440,
				duree = 14, cle = 'steve_amb_klaxon' },
			{ id = 'detecteur', scene = 'c1s3c', delai = 3, son = 'ds_amb_detecteur', x = 3520, y = 480, duree = 12 },
			{ id = 'benne', scene = 'c1s3c', delai = 9, son = 'ds_amb_benne', x = 2800, y = 880 },
			{ id = 'tonnerre', scene = 'c1s4', delai = 2, son = 'ds_amb_tonnerre' },
			{ id = 'porte', scene = 'c1s5', delai = 6, son = 'ds_amb_porte', x = 3520, y = 2552 },
			{ id = 'incendie', scene = 'c1s6b', delai = 8, son = 'ds_amb_alarme', x = 2400, y = 2080, duree = 20 },
		},
		radios = {
			{ id = 'barrage', x = 2960, y = 2672, r = 150, des = 'c1s4', cle = 'radio_amb_c1_barrage' },
			{ id = 'maison', x = 3280, y = 2528, r = 130, des = 'c1s5', cle = 'radio_amb_c1_maison' },
			{ id = 'rue', x = 1760, y = 2240, r = 150, des = 'c1s6b', cle = 'radio_amb_c1_rue' },
		},
	},
	-- Chapitres 2 et 3 : ajouter ici zones, meteo, coupures, incendies, evenements, radios quand
	-- leurs cartes seront construites. La radio et l'état de Steve sont déjà écrits.
	sourdine_2 = {
		-- rectangles ecrits avec la carte (tools/map_sourdine/zones_chapitre2.py)
		zones = require('scripts/sourdine_zones_2').ambiance or {},
		-- sous terre, la radio de Steve ne passe plus : ses appels attendent le retour à l'air libre
		muet = { station = true, metro = true },
		-- plus abîmé qu'au chapitre 1 : la pluie dès le départ, les épaves qui fument au boulevard
		meteo = { { des = 'c2s1', pluie = true } },
		incendies = {
			{ x = 4192, y = 3024, r = 150, des = 'c2s1' },
			{ x = 4624, y = 2992, r = 130, des = 'c2s1', flammes = false },
		},
		stades = { c2s1 = 2, c2s2 = 2, c2s3 = 2, c2s4 = 3, c2s5 = 3, c2s6 = 3 },
		appels = {
			{ scene = 'c2s2', apres = 25, cle = 'steve_amb_c2s2' },
			{ scene = 'c2s2', apres = 75, cle = 'radio_amb_c2_rumeurs' },
			{ scene = 'c2s3', apres = 20, cle = 'steve_amb_c2s3' },
			{ scene = 'c2s4', apres = 30, cle = 'steve_amb_c2s4' },
			{ scene = 'c2s5', apres = 15, cle = 'radio_amb_c2_boucle' },
			{ scene = 'c2s5', apres = 60, cle = 'steve_amb_c2s5' },
		},
	},
	sourdine_3 = {
		-- rectangles ecrits avec la carte (tools/map_sourdine/zones_chapitre3.py)
		zones = require('scripts/sourdine_zones_3').ambiance or {},
		-- dans les sous-sols, la radio de Steve ne passe plus
		muet = { sous_sol = true },
		-- la dégradation la plus forte : la pluie, et le quartier qui brûle au retour
		meteo = { { des = 'c3s1', pluie = true } },
		incendies = {
			{ x = 1600, y = 5840, r = 160, des = 'c3s6', flammes = false }, -- le char de la rue
			{ x = 1952, y = 5816, r = 150, des = 'c3s6' },
		},
		evenements = {
			{ id = 'gyrophares', scene = 'c3s6', delai = 1, son = 'ds_amb_alarme', x = 5048, y = 5440, duree = 40 },
		},
		stades = { c3s1 = 4, c3s2 = 4, c3s3 = 4, c3s4 = 4, c3s5 = 5, c3s6 = 5 },
		-- aucun appel de Steve après la surface : il ne revient qu'avec ses répliques du retour
		appels = {
			{ scene = 'c3s1', apres = 35, cle = 'steve_amb_c3s1' },
			{ scene = 'c3s2', apres = 70, cle = 'radio_amb_c3_secteur' },
		},
	},
}

return data
