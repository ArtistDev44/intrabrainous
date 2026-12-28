-- Recette d'essai du socle (scripts/sourdine_carte.lua) : Ruelles d'Appartements sans ses
-- occupants, la planque du jeu greffée à l'est, un passage fermé par une porte entre les deux.
-- Contrôle : python3 dead_signal/tools/map_sourdine/recette.py essai --equivalence
return {
	source = 'iv2_map12',
	taille = { 260, 240 },
	etapes = {
		{ 'vider', ennemis = true, objectifs = true, declencheurs = true },
		{ 'greffer', 'iv2_hideout', { 20, 20, 100, 90 }, { 180, 169 } },
		-- la planque est fermée côté route par une porte de garage : on l'enlève
		{ 'retirer', { 188, 191, 191, 199 }, classes = { 'door_garage' } },
		-- le passage : du trottoir est de la carte à la route de la planque
		{ 'sol', { 170, 192, 190, 197 }, 1306 },
		{ 'mur', { 170, 192, 190, 197 }, 0 },
		{ 'mur', { 172, 191, 189, 192 }, 3 },
		{ 'mur', { 172, 197, 189, 198 }, 3 },
		{ 'mur', { 178, 192, 179, 197 }, 3 },
		{ 'lumiere', { 180, 191, 189, 198 }, 40000 },
		{ 'porte', 178, 194, sens = 'v', quad = 'Door_metal_1' },
	},
	points = {
		porte_est = { 178, 194 },
		planque = { 210, 206 },
	},
	routes = {
		{ 'spawn vers la planque', { 150, 195 }, { 178, 194 }, { 210, 206 } },
	},
}
