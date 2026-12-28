-- Épreuve du socle (ds_test_sourdine_recette.py) : toutes les étapes, des cartes aux conduits,
-- cartes d'accès, gicleurs et obstructeurs de toit. N'est pas un chapitre.
return {
	source = 'iv2_map16',
	taille = { 460, 300 }, decalage = { 8, 12 }, fond_lumiere = 30000,
	etapes = {
		{ 'vider', ennemis = true, objectifs = true, declencheurs = true },
		{ 'greffer', 'iv2_map17', { 0, 0, 210, 260 }, { 248, 12 }, sons = true, sauf = { 'cover_point' } },
		{ 'greffer', 'iv2_hideout', { 20, 20, 100, 90 }, { 60, 60 } },
		{ 'retirer', { 0, 0, 120, 120 }, classes = { 'door_garage', 'map_decor' } },
		{ 'retirer', { 300, 100, 340, 140 } },
		{ 'sol', { 250, 0, 260, 12 }, 1306 },
		{ 'mur', { 250, 0, 260, 1 }, 3 },
		{ 'toit', { 250, 2, 255, 8 }, 965 },
		{ 'lumiere', { 250, 0, 260, 12 }, 0 },
		{ 'porte', 255, 6 },
		{ 'porte', 252, 9, sens = 'v', verrou = true },
		{ 'porte', 258, 9, sens = 'v', cle = 'blindage', quad = 'Door_metal_1' },
		{ 'verrou', { 250, 5, 260, 12 }, true }, { 'verrou', { 250, 9, 256, 12 }, false },
		{ 'objet', classe = 'map_obstacle', quad = 'Box_9', x = 253, y = 4, angle = 30, w = 32, h = 16, de = 'iv2_hideout' },
		{ 'objet', classe = 'ceiling_lamp', quad = 'lights_2_cold', x = 255.5, y = 5, de = 'iv2_hideout' },
		{ 'depart', 254.5, 3, angle = 90 },
	},
}
