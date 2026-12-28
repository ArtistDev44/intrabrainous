-- Socle des cartes du jeu (scripts/sourdine_carte.lua) sur des cartes de poche, sans le jeu.
-- La comparaison avec l'outil Python sur les vraies cartes : ds_test_sourdine_recette.py.
local ROOT = '../../files/'
package.path = ROOT .. '?.lua;' .. package.path
local carte = dofile(ROOT .. 'scripts/sourdine_carte.lua')
-- le lecteur du jeu, qui relit ce que le mod écrit (les fils du pathfinding)
local du_jeu = dofile('../../../_reference/game_extracted/engine/bitser.lua')

local passed, failed = 0, 0
local function check(cond, label)
	if cond then passed = passed + 1 else failed = failed + 1 print('  ECHEC ' .. label) end
end

local function indice(x, y, W) return (y + 1) * (W + 1) + x + 1 end

--- Carte 10 x 8 : un mur en (2, 2), une lampe et son interrupteur, un ennemi, un déclencheur.
local function poche()
	local W, H = 10, 8
	local son = {}
	for i = 1, W * H - 1 do son[2 * i - 1], son[2 * i] = 5, 0 end
	return {
		width = W, height = H, savedMapIndex = 9, soundEffectGrid = son,
		tiles = { { indice(1, 1, W), 100 } }, walls = { { indice(2, 2, W), 3 } }, roofs = {},
		envLight = { lightData = { 1, 500, 0 }, lightDataLength = 1 },
		objectIDCounter = { door = 4, ceiling_lamp = 1, light_switch = 1, position_marker = 1 },
		objects = {
			{ class = 'ceiling_lamp', data = { { id = 'ceiling_lamp_u_1', SMI = 1, x = 16, y = 16, w = 16, h = 4,
				interactionObject = 'light_switch_u_1',
				lightData = { castColor = { 1, 1, 1 }, x = 0, y = 0, id = 'ceiling_lamp_u_1_omni_light',
					lightData = { 4 * 32 + 4 + 1, 900, 0 }, lightDataLength = 1 } } } },
			{ class = 'light_switch', data = { { id = 'light_switch_u_1', SMI = 2, x = 32, y = 32, w = 4, h = 8,
				lamps = { 'ceiling_lamp_u_1', 'ceiling_lamp_u_7' } } } },
			{ class = 'cutscene_trigger', data = { { id = 'cutscene_trigger_u_1', SMI = 3, x = 0, y = 0, w = 16, h = 16 } } },
			{ class = 'player_spawn', data = { { id = 'player_spawn_u_1', SMI = 4, x = 24, y = 24, startAngle = 0 } } },
			-- comme iv1_5 : un seul position_marker, sans suffixe numerique ni w/h
			{ class = 'position_marker', data = { { id = 'laptoproom', SMI = 6, x = 100, y = 100, angle = 0 } } },
		},
		npcs = { { class = 'goon', data = { { id = 'goon_u_1', SMI = 5, x = 40, y = 40 } } } },
		envLightObstructors = {},
	}
end

local function lire() return poche() end
local function objets(m, classe)
	for _, g in ipairs(m.objects) do
		if g.class == classe then return g.data end
	end
	return {}
end

local recette = {
	source = 'poche', taille = { 30, 20 }, decalage = { 1, 2 },
	etapes = {
		{ 'vider', ennemis = true, declencheurs = true },
		{ 'greffer', 'poche', { 0, 0, 5, 5 }, { 15, 10 } },
		{ 'mur', { 20, 0, 23, 1 }, 12 },
		{ 'porte', 21, 0 },
		{ 'depart', 3, 4, angle = 90 },
	},
	points = { porte = { 21, 0 } },
}

local m = carte.transformer(recette, lire)
local W = 30
local murs, sols = {}, {}
for _, c in ipairs(m.walls) do murs[c[1]] = c[2] end
for _, c in ipairs(m.tiles) do sols[c[1]] = c[2] end
check(m.width == 30 and m.height == 20, 'taille')
check(murs[indice(3, 4, W)] == 3 and sols[indice(2, 3, W)] == 100, 'la carte d\'origine est décalée')
check(murs[indice(17, 12, W)] == 3 and sols[indice(16, 11, W)] == 100, 'la greffe tombe à sa place')
check(not murs[indice(20, 0, W)] and not murs[indice(22, 0, W)], 'la porte perce le mur')
check(#m.npcs == 0 and #objets(m, 'cutscene_trigger') == 0, 'vidée de ses ennemis et déclencheurs')
check(#m.soundEffectGrid == 2 * (30 * 20 - 1), 'grille sonore à la nouvelle taille')

local lampes, inters = objets(m, 'ceiling_lamp'), objets(m, 'light_switch')
check(#lampes == 2 and #inters == 2, 'lampe et interrupteur greffés')
check(lampes[2].id == 'ceiling_lamp_u_2' and lampes[2].interactionObject == 'light_switch_u_2', 'identifiants renumérotés')
check(inters[2].lamps[1] == 'ceiling_lamp_u_2' and inters[2].lamps[2] == 'ceiling_lamp_u_7', 'références suivies')
check(lampes[2].lightData.id == 'ceiling_lamp_u_2_omni_light', 'lumière renommée')
check(lampes[2].x == 16 + 15 * 16 and lampes[2].y == 16 + 10 * 16, 'lampe déplacée')
-- le texel (4, 4) de la source, greffée en (15, 10) dans une carte haute de 20 : (64, 44)
check(lampes[2].lightData.lightData[1] == 64 * 80 + 44 + 1, 'lumière réindexée')
check(objets(m, 'door')[1].id == 'door_u_5' and objets(m, 'door')[1].x == 21 * 16 + 8, 'porte numérotée après le compteur')
local smi, vus = 0, {}
for _, g in ipairs(m.objects) do
	for _, d in ipairs(g.data) do
		check(not vus[d.SMI], 'SMI unique ' .. d.SMI)
		vus[d.SMI], smi = true, math.max(smi, d.SMI)
	end
end
check(m.savedMapIndex > smi, 'savedMapIndex après le dernier SMI')
check(objets(m, 'player_spawn')[1].x == 48 and #objets(m, 'player_spawn') == 1, 'un seul départ, déplacé')

local function egales(a, b)
	if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
	for k, v in pairs(a) do
		if not egales(v, b[k]) then return false end
	end
	for k in pairs(b) do
		if a[k] == nil then return false end
	end
	return true
end
check(egales(m, carte.transformer(recette, lire)), 'déterministe')

local ok = pcall(carte.transformer, { source = 'poche', etapes = { { 'inconnue' } } }, lire)
check(not ok, 'étape inconnue refusée')

-- C2 : id explicite dans l'op objet — des position_marker_u_1..N sans trou, comme les attend
-- controller:collectSpawnPoints (qui s'arrete au premier index absent).
local r2 = carte.transformer({ source = 'poche', etapes = {
	{ 'objet', classe = 'position_marker', id = 'position_marker_u_1', x = 5, y = 5, w = 0, h = 0 },
	{ 'objet', classe = 'position_marker', id = 'position_marker_u_2', x = 6, y = 5, w = 0, h = 0 },
	{ 'objet', classe = 'position_marker', x = 7, y = 5, w = 0, h = 0 }, -- sans id : numerotation automatique
} }, lire)
local pm = objets(r2, 'position_marker')
check(#pm == 4, 'le modele et les trois poses')
check(pm[1].id == 'laptoproom', 'le modele est garde')
check(pm[2].id == 'position_marker_u_1' and pm[2].x == 80 and pm[2].y == 80, 'id impose, pose exactement en x*16 (w=0)')
check(pm[3].id == 'position_marker_u_2' and pm[3].x == 96, 'second id impose')
check(pm[4].id == 'position_marker_u_3' and pm[4].x == 112, 'la numerotation automatique suit les ids imposes')
check(r2.objectIDCounter.position_marker == 3, 'compteur de la classe aligne')
local vus2 = {}
for _, g in ipairs(r2.objects) do
	for _, d in ipairs(g.data) do
		check(not vus2[d.SMI], 'SMI unique apres ids imposes ' .. tostring(d.SMI))
		vus2[d.SMI] = true
	end
end
check(r2.savedMapIndex > 0, 'savedMapIndex apres les poses')
local okCollision = pcall(carte.transformer, { source = 'poche', etapes = {
	{ 'objet', classe = 'position_marker', id = 'position_marker_u_1', x = 5, y = 5, w = 0, h = 0 },
	{ 'objet', classe = 'position_marker', id = 'position_marker_u_1', x = 6, y = 6, w = 0, h = 0 },
} }, lire)
check(not okCollision, 'collision d identifiant impose refusee')
local okSansWH = pcall(carte.transformer, { source = 'poche', etapes = {
	{ 'objet', classe = 'position_marker', x = 5, y = 5 },
} }, lire)
check(not okSansWH, 'w et h toujours obligatoires quand le modele n en a pas')

-- En jeu : l'entrée déclarée lit la carte du jeu et rend table + forme sérialisée.
local declarees, lectures = {}, 0
maps = { registerNew = function(_, data, mod) declarees[data.id] = { data, mod } end }
game = { readMap = function(path)
	check(path == 'maps/poche.gdsmap', 'chemin de la carte du jeu : ' .. path)
	lectures = lectures + 1
	return poche(), 'brut'
end }
bitser = nil -- comme en jeu : déclaré aux mods, jamais fourni
carte.enregistrer(recette, 'essai', { name = 'Essai' })
local entree = declarees.essai
check(entree and entree[2] == true and entree[1].path == 'maps/essai' and entree[1].name == 'Essai', 'entrée déclarée')
local t, s = entree[1]:readMapFile()
entree[1]:readMapFile()
check(t.width == 30 and s ~= nil and lectures == 2, 'lue une fois (source et greffe), puis gardée')
check(carte.points(recette).porte.x == 336, 'repères en pixels')
check(type(s) == 'string' and egales(t, du_jeu.loads(s)), 'la forme sérialisée est relue par le bitser du jeu')

-- C1 : une source contenant un slash est un chemin complet, lu tel quel + .gdsmap (carte de DLC)
local chemins, verifies = {}, {}
game.getMapExists = function(chemin) verifies[#verifies + 1] = chemin return true end
game.readMap = function(path) chemins[#chemins + 1] = path return poche(), 'brut' end
carte.lire({ source = 'dlc/iv1_campaign_remaster/assets/maps/iv1_5', etapes = {} })
check(chemins[1] == 'dlc/iv1_campaign_remaster/assets/maps/iv1_5.gdsmap',
	'chemin complet lu tel quel + .gdsmap : ' .. tostring(chemins[1]))
check(verifies[1] == chemins[1], 'getMapExists verifie le meme chemin')
game.getMapExists = function() return false end
local okAbsent, errAbsent = pcall(carte.lire, { source = 'dlc/inexistant/carte', etapes = {} })
check(not okAbsent and tostring(errAbsent):find('dlc/inexistant/carte.gdsmap', 1, true),
	'erreur nommant la source absente : ' .. tostring(errAbsent))
game.getMapExists = nil
local ecrire = require('scripts/sourdine_bitser').dumps
local valeurs = { 0, -27, 100, -28, 101, -32768, 32767, 32768, -2147483648, 2147483647, 2147483648, 0.5, -1.25,
	52000.75, 1e-310, 1e300, math.huge, -math.huge, true, false, '', string.rep('a', 31), string.rep('é', 400),
	{ 1, 2, [4] = 4, a = { b = false } }, {} }
for i, v in ipairs(valeurs) do
	check(egales(v, du_jeu.loads(ecrire(v))), 'valeur ' .. i .. ' relue à l identique')
end

print(string.format('sourdine_carte : %d ok, %d echecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
