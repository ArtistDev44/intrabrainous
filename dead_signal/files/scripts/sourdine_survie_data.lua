-- DEAD SIGNAL — SOURDINE : survie et ennemis, données par chapitre (px de la carte).
--
--   documents  { id, x, y }         lecture facultative (texte ds_sd_indice_doc_<id>) ; sans x, y :
--                                    écrit mais pas encore posé
--   caches     { id, x, y, balles, soin }  à fouiller (touche Interagir) dans les passages secondaires
--   endormis   { x, y, angle }       infectés endormis à contourner (scripts/sourdine_endormis.lua)
--   poursuite  { scene, chemin, ... } poursuite scriptée (scripts/sourdine_poursuite.lua)
--
return {
	sourdine_1 = {
		documents = {
			{ id = 'arrete', x = 1192, y = 712 },       -- la ruelle nord
			{ id = 'voisine', x = 1736, y = 888 },    -- rue des voisins
			{ id = 'tract', x = 2664, y = 1288 },     -- le carrefour
			{ id = 'service', x = 2856, y = 472 },    -- l'arrière-cour
			{ id = 'pharmacie', x = 3624, y = 3048 }, -- au-delà du barrage
			{ id = 'maison', x = 3208, y = 2552 },    -- la maison
		},
		caches = {
			{ id = 'cour', x = 760, y = 936, balles = 6 },
			{ id = 'voisins', x = 1784, y = 808, balles = 6, soin = 20 },
			{ id = 'carrefour', x = 2616, y = 1000, balles = 6 },
			{ id = 'chars', x = 3512, y = 3192, balles = 8, soin = 20 },
			{ id = 'sud', x = 1928, y = 2792, balles = 8 },
		},
		-- les infectés cachés, immobiles (scripts/sourdine_endormis.lua), posés avec la carte
		endormis = require('scripts/sourdine_zones_1').dormeurs,
	},
	-- ecrit avec la carte (tools/map_sourdine/zones_chapitre2.py) : documents, caches, infectes caches
	sourdine_2 = require('scripts/sourdine_zones_2').survie,
	-- ecrit avec la carte (tools/map_sourdine/zones_chapitre3.py) : documents, caches, infectes caches, poursuite
	sourdine_3 = require('scripts/sourdine_zones_3').survie,
}
