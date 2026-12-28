-- DEAD SIGNAL — campagne SOURDINE : enchaînement des scènes (campagne/game_design.md).
--
-- Une scène = des données (CHAPITRES) : objectif, condition de réussite, répliques, indice,
-- arrivées (scripts/sourdine_difficulty.lua) et boss (scripts/sourdine_bosses.lua). Les lieux
-- viennent du fichier de zones de la carte (scripts/sourdine_zones_N.lua). Un chapitre `livre`
-- s'enchaîne sur le suivant ; la fin du jeu (c3s6) est à part, plus bas (« La fin »).
--
-- Reprise : la scène en cours est gardée en mémoire (mort) et dans la sauvegarde du jeu (clé
-- ds_sourdine). Rien ici ne doit faire planter le jeu : tout passe par pcall.
local campaign = {}

local bonus_window = require('scripts/bonus_window')
local boss = require('scripts/boss')
local bosses = require('scripts/sourdine_bosses')
local difficulty = require('scripts/sourdine_difficulty')
local exit_arrow = require('scripts/exit_arrow') -- la flèche du jeu, à l'écran
local global_mode = require('scripts/global_mode')
local intro = require('scripts/intro') -- l'écran illustré d'ANTIDOTE
local art = require('scripts/sourdine_art')
local ambiance = require('scripts/sourdine_ambiance')
local survie = require('scripts/sourdine_survie') -- documents, caches, dormeurs, poursuite
local darkness = require('scripts/darkness')
local mod_keys = require('scripts/mod_keys')
local world_view = require('scripts/sourdine_world')
local log = require('scripts/log')
local radio = require('scripts/radio')
local progress = require('scripts/sourdine_progress') -- chapitres atteints, matériel, difficulté
local report = require('scripts/sourdine_report') -- le bilan de fin de chapitre
local steve_sniper = require('scripts/steve_sniper')
local steve_climb = require('scripts/steve_climb') -- son trajet jusqu'au toit
local planque_roof = require('scripts/planque_roof') -- la toiture, vue du dehors, et son arrivée
local game_ui = require('scripts/game_ui')
local wave_director = require('scripts/wave_director')

campaign.SAVE_KEY = 'ds_sourdine'
campaign.GRAB_RADIUS, campaign.GRAB_TIME = 36, 0.6 -- px, s : ramasser en restant dessus
campaign.READ_RADIUS = 56      -- px : examiner un indice
campaign.TAKE_RADIUS = 56     -- px : prendre tout de suite avec la touche Interagir
campaign.HELP_TIME = 14       -- s : la consigne en grand
campaign.FOLLOW = 84          -- px : Steve blessé suit à cette distance
campaign.INTRO_PATIENCE = 8   -- s : au-delà, le chapitre commence sans son introduction
campaign.SPAWN_MIN = 350       -- px : rien n'apparaît plus près du joueur
campaign.CALM_RADIUS = 500     -- px : pas de sauvegarde avec un chasseur plus près
campaign.CHECKPOINT_WAIT = 30  -- s : au-delà, le point de reprise est abandonné
campaign.END_WAIT = 4          -- s entre la dernière réplique et la suite
campaign.LAYER_PRIORITY = 111
campaign.COUNT_FLOOR = 120     -- s rendues au moins à un rechargement du retour (Steve le dit)
campaign.EARLY = 90            -- s restantes à l'arrivée : Steve parle encore
campaign.FIN_WAIT = 60         -- s sans ouvrir la porte : la fin vient quand même
campaign.FIN_PAUSE = 5         -- s entre l'injection et « rien ne change »
campaign.BLACK_TIME = 2        -- s de fondu au noir
campaign.DOOR_REACH = 80       -- px : toucher la porte de Steve
campaign.STEVE_KEY = 'blindage'
campaign.LIGHT = 0.75          -- part du noir levée une fois le courant rétabli
campaign.LIGHT_TIME = 2        -- s : la lumière revient
campaign.BRAKE = 0.4           -- après le médicament : vitesse de l'infection
campaign.BURN_REACH = 320      -- px : portée d'un cocktail lancé sur le tas
campaign.BURN_TIME = 3         -- s : le tas se consume
campaign.BURN_PATIENCE = 45    -- s devant le tas : il finit par prendre (jamais bloqué)
campaign.PASSED_CLEAR = 28     -- px au-delà d'une porte du trajet : elle peut se refermer
campaign.PASSED_REACH = 160    -- px : profondeur et demi-largeur (moitié) du côté « passé »
campaign.STUCK_REACH, campaign.STUCK_TIME = 120, 30 -- px, s : voir stepStuck
campaign.MAP_VERSION = 7       -- version des trajets sur les cartes du jeu, notée dans la sauvegarde

-- Qui parle (campagne/dialogues.md) : Steve par défaut.
local SEAN, SOLDAT = {}, { c2s5_1 = true, c2s5_3 = true, c2s5_5 = true }
for key in ([[c1s1_2 c1s1_5 c1s1_7 c1s3_2 c1s3_5 c1s4_9 c1s6_3 c1s6_7 c1s2_6 c1s2_8 c1s3_7 c1s3_9 c1s6_10 c1s6_11 c2s1_2 c2s1_6
	c2s2_2 c2s2_4 c2s3_1 c2s3_4 c2s3_6 c2s4_3 c2s4_4 c2s4_6 c2s5_2 c2s5_4 c2s5_6 c2s5_8 c2s6_1
	c2s6_4 c3s1_1 c3s1_4 c3s1_6 c3s2_1 c3s2_2 c3s2_4 c3s3_1 c3s3_3 c3s3_5 c3s4_1 c3s4_3 c3s4_5 c3s5_1
	c3s5_3 c3s5_4 c3s6_0 c3s6_1 c3s6_3 c3s6_6 c3s6_9 fin_3 fin_5 fin_6]]):gmatch('%S+') do SEAN[key] = true end
for key in ('c2s2_m0 c2s2_m2 c2s2_m3 c2s2_m4 c2s2_m5 c2s2_m6 c2s5_9'):gmatch('%S+') do SEAN[key] = true end

local function rect(x0, y0, x1, y1) return { x0 = x0, y0 = y0, x1 = x1, y1 = y1 } end
local function at(x, y, r) return { x = x, y = y, r = r } end

-- Champs d'une scène (tous facultatifs sauf id) :
--   lieu      nom du but (ds_sd_lieu_<lieu>) ; prendre : nom des choses à fouiller
--   issue     où aller une fois tout ramassé (sinon la zone de la scène)
--   puis      après la prise, il reste à rejoindre la zone de la scène
--   serrure   le point à « prendre » est zones[id].door ; manuel : la touche seule
--   duree     s à rester sur le point (le tableau électrique) ; verbe : ce que fait la touche
--   points    lieux à fouiller ou ramasser, tous (sinon zones[id].points)
--   sortie    { x0 = } : réussite à l'est de cette abscisse
--   tenir     s à passer dans `dedans` ; les arrivées ne commencent qu'à l'entrée
--   courant   la lumière est revenue ; freine : les antiviraux ralentissent l'infection
--   tas       { x, y, porte = } : tas à brûler au cocktail, il barre cette porte
--   porte     lignes dites à zones[id].door, puis point de reprise
--   badge     carte d'accès à aller chercher d'abord (objet de la carte, chapter.badge)
--   boss      combat de scripts/sourdine_bosses.lua, à l'entrée de l'arène ; puis la zone
--   compte    s du compte à rebours ; etapes : autres points de reprise ; finale : la fin
--   (rien)    atteindre la zone x, y, r du fichier de zones
--   sniper    tir synchronisé ; pr : point de reprise au début ; night, infection, rising
--   debut, fin, prises[n] : répliques ; quand : { condition, répliques... } ; vite : abandonnable
--   indice    { key = , lieux... } : facultatif (sinon zones[id].indice)
campaign.CHAPITRES = {
	-- Chapitre 1 : un trajet unique en treize étapes sur la carte du jeu iv2_map12 retouchée
	-- (scripts/sourdine_recette_1.lua). zones.verrous : les portes du trajet, ouvertes scène par scène,
	-- refermées derrière Sean (stepVerrous). Lieux : scripts/sourdine_zones_1.lua.
	-- perchoir : la scène où Steve attend dans la planque ; toit : sa montée (après la réplique
	-- `apres`), son poste jusqu'à la scène `jusque`, et la planque (sans tuiles de toit) en px
	-- planches : la porte que Sean cloue dans la maison, dessinée ensuite
	{ map = 'sourdine_1', zones = 'scripts/sourdine_zones_1', recette = 'scripts/sourdine_recette_1', livre = true,
		repli = true, -- aucune étape ne reste bloquée (stepStuck)
		toit = { apres = 'c1s1_7', jusque = 'c1s4b', poste = { x = 790, y = 1064 },
			chemin = { { x = 528, y = 1248 }, { x = 600, y = 1300 }, { x = 652, y = 1356 }, { x = 700, y = 1356 },
				{ x = 726, y = 1325 }, { x = 726, y = 1118 }, { x = 752, y = 1094 } },
			interieur = { { x0 = 0, y0 = 1028, x1 = 846, y1 = 1604 } },
			-- vue du dehors : la toiture dessinée, d'où Steve arrive, le bord où il se poste et
			-- le long duquel il glisse pendant un combat
			toiture = { x0 = 80, y0 = 1028, x1 = 848, y1 = 1604 },
			entree = { x = 716, y = 1168 }, bord = { x = 822, y = 1124 }, rail = { y0 = 1050, y1 = 1250 } },
		perchoir = 'c1s1', planches = { x = 3520, y = 2552, apres = 10 }, intro = art.INTRO, epilogue = art.BITE, scenes = {
		{ id = 'c1s1', prendre = 'sac', lieu = 'sortie', debut = { 'radio_1', 'c1s1_1', 'c1s1_8', 'c1s1_2' },
			prises = { { 'c1s1_3' }, { 'c1s1_4', 'c1s1_5' }, { 'c1s1_6' } }, fin = { 'c1s1_7' } },
		{ id = 'c1s1b', lieu = 'portail', sniper = true, debut = { 'c1s1_9' },
			quand = { { 'apres:8', 'c1s2_1' } }, indice = { key = 'indice_valises' } },
		{ id = 'c1s2', lieu = 'carrefour', sniper = true, pr = true,
			quand = { { 'ennemi:600', 'c1s2_2', vite = true }, { 'tir', 'c1s2_3', 'c1s2_6', 'c1s2_7' },
				{ 'reveil', 'c1s2_4', vite = true } } },
		{ id = 'c1s2b', lieu = 'epicerie', sniper = true,
			quand = { { 'pres', 'c1s2_5', lieu = 'pancartes' }, { 'pres', 'c1s2_8', lieu = 'porte' } },
			indice = { key = 'indice_c1s2' } },
		{ id = 'c1s3', lieu = 'reserve', pr = true, coups = 4,
			quand = { { 'dans', 'c1s3_1', 'c1s3_2' } } },
		{ id = 'c1s3b', prendre = 'rayon', lieu = 'sortie',
			prises = { { 'c1s3_4' }, { 'c1s3_7' } }, fin = { 'c1s3_5', 'c1s3_6' },
			quand = { { 'endormi:180', 'c1s3_3', vite = true } } },
		{ id = 'c1s3c', lieu = 'avenue', sniper = true, debut = { 'c1s3_8', 'c1s3_9', 'c1s3_10' } },
		{ id = 'c1s4', lieu = 'passage', sniper = true, pr = true, indice = { key = 'indice_coureurs' },
			quand = { { 'pres', 'c1s4_1', lieu = 'chars' }, { 'groupe:3', 'c1s4_2' },
				{ 'ordre', 'c1s4_3', vite = true, encore = true }, { 'salve', 'c1s4_4', 'c1s4_6' },
				{ 'ordres:3', 'c1s4_8' } } },
		{ id = 'c1s4b', lieu = 'passage', sniper = true, pr = true, apres_tir = 45,
			debut = { 'c1s4_7' },
			quand = { { 'voisins', 'c1s4_5', vite = true }, { 'ordres:3', 'c1s4_8' } },
			fin = { 'c1s4_9', 'c1s4_10' }, indice = { key = 'indice_c1s4' } },
		-- Steve est parti par les toits : plus de tir jusqu'au soir
		{ id = 'c1s5', prendre = 'planche', verbe = 'clouer', duree = 3, lieu = 'maison', pr = true,
			debut = { 'radio_2', 'c1s5_1' }, prises = { { 'c1s5_2' } }, fin = { 'c1s5_6' } },
		{ id = 'c1s6', lieu = 'porte', attente = 1, apparition = 160, debut = { 'c1s6_2', 'c1s6_3' },
			porte = { 'c1s6_4', 'c1s6_5', 'c1s6_6' } },
		{ id = 'c1s6b', lieu = 'planque', suit = true, pr = true, attente = 6, apparition = 260,
			quand = { { 'sprinter:600', 'c1s6_1', vite = true },
				{ 'referme', 'c1s6_9', 'c1s6_10' },
				{ 'pres', 'c1s6_7', 'c1s6_8', lieu = 'planque' } } },
		{ id = 'c1s6c', prendre = 'geste', ordre = true, vers = 'steve', blesse = true,
			prises = { {}, { 'c1s6_11' }, { 'c1s6_12' } } },
	} },
	-- Chapitre 2 : les rues du chapitre 1, le métro, puis l'hôpital sur la carte du jeu iv2_map17
	-- (scripts/sourdine_recette_2.lua). Portes du trajet et lieux : scripts/sourdine_zones_2.lua.
	{ map = 'sourdine_2', zones = 'scripts/sourdine_zones_2', recette = 'scripts/sourdine_recette_2', livre = true,
		intro = art.INTRO2, scenes = {
		{ id = 'c2s1', serrure = true, prendre = 'serrure', verbe = 'verrouiller', manuel = true, puis = true,
			lieu = 'avenue', debut = { 'c2s1_1', 'c2s1_2', 'c2s1_3' }, prises = { { 'c2s1_4' } },
			quand = { { 'pres', 'c2s1_5', 'c2s1_6', lieu = 'faubourg' } } },
		{ id = 'c2s2', pr = true, prendre = 'registre', debut = { 'radio_3', 'c2s2_1' }, fin = { 'c2s2_4', 'c2s2_5' },
			quand = { { 'hurleur:700', 'c2s2_2', 'c2s2_3' },
				-- le metro : une replique par troncon (lieux de scripts/sourdine_zones_2.lua)
				{ 'pres', 'c2s2_m0', 'c2s2_m1', lieu = 'bouche' }, { 'pres', 'c2s2_m2', lieu = 'hall' },
				{ 'pres', 'c2s2_m3', 'c2s2_m4', lieu = 'quai' }, { 'pres', 'c2s2_m5', lieu = 'tunnel' },
				{ 'pres', 'c2s2_m6', lieu = 'hopital' } }, indice = { key = 'indice_c2s2' } },
		{ id = 'c2s3', pr = true, night = true, prendre = 'tableau', verbe = 'activer', duree = 6,
			debut = { 'c2s3_1', 'c2s3_2' },
			quand = { { 'apres:40', 'c2s3_3', 'c2s3_4', 'c2s3_5' } }, fin = { 'c2s3_6' } },
		{ id = 'c2s4', pr = true, night = true, infection = true, courant = true, prendre = 'medicaments', debut = { 'c2s4_1' },
			quand = { { 'cracheur:600', 'c2s4_2' }, { 'apres:60', 'c2s4_3' } },
			fin = { 'c2s4_4', 'c2s4_5', 'c2s4_6', 'c2s4_7' }, indice = { key = 'indice_c2s4' } },
		{ id = 'c2s5', pr = true, night = true, infection = true, courant = true, freine = true, prendre = 'badge', soldat = true,
			fin = { 'c2s5_6', 'c2s5_7' }, indice = { key = 'indice_c2s5' },
			quand = { { 'pres', 'c2s5_1', 'c2s5_2', 'c2s5_3', 'c2s5_4', 'c2s5_5', lieu = 'soldat' },
				{ 'explosif:600', 'c2s5_8' } } },
		{ id = 'c2s6', pr = true, night = true, infection = true, courant = true, freine = true, boss = true, lieu = 'dehors',
			debut = { 'c2s5_9', 'c2s5_10' },
			arrive = { 'c2s6_1', 'c2s6_2' }, palier = { 'c2s6_3' }, vaincu = { 'c2s6_4', 'c2s6_5', 'radio_4' } },
	} },
	-- Chapitre 3 : la base sur la carte du jeu iv2_map16, quatre sous-sols, puis le retour par le métro et
	-- les rues du chapitre 1 (scripts/sourdine_recette_3.lua). Portes et lieux : scripts/sourdine_zones_3.lua.
	-- Sous terre, la radio de Steve ne passe plus : il ne reparle qu'au retour. Aucun siège.
	-- badge : la clé du badge du soldat, pris au chapitre 2 (c2s5, étape obligatoire) ; les clés ne
	-- passent pas d'une carte à l'autre, enter() le rend au chapitre 3 (progression du chapitre 2).
	{ map = 'sourdine_3', zones = 'scripts/sourdine_zones_3', recette = 'scripts/sourdine_recette_3', livre = true,
		intro = art.INTRO3, tourelle = true, freine = true, badge = 'badge_soldat', scenes = {
		-- un seul badge : celui du soldat (chapitre 2) ouvre la grille
		{ id = 'c3s1', night = true, infection = true, rising = true, serrure = true, prendre = 'grille',
			verbe = 'ouvrir', manuel = true, lieu = 'grille', debut = { 'c3s1_1', 'c3s1_2', 'c3s1_3', 'radio_5' }, fin = { 'c3s1_6' },
			quand = { { 'lu', 'c3s1_4', 'c3s1_5', quoi = 'indice_c3s1' } }, indice = { key = 'indice_c3s1' } },
		{ id = 'c3s2', pr = true, night = true, infection = true, rising = true, lieu = 'monte_charge',
			prendre = 'bande', puis = true,
			quand = { { 'etage:1', 'c3s2_1' }, { 'apres:45', 'c3s2_2' },
				{ 'lu', 'c3s2_4', quoi = 'indice_c3s2' } },
			indice = { key = 'indice_c3s2' } },
		{ id = 'c3s3', pr = true, night = true, infection = true, rising = true, prendre = 'commande',
			verbe = 'activer', duree = 3, lieu = 'commande',
			quand = { { 'etage:2', 'c3s3_1' }, { 'apres:40', 'c3s3_3' },
				{ 'lu', 'c3s3_5', quoi = 'indice_c3s3' } },
			indice = { key = 'indice_c3s3' } },
		{ id = 'c3s4', pr = true, night = true, infection = true, rising = true, prendre = 'antidote',
			quand = { { 'etage:3', 'c3s4_1' } },
			fin = { 'c3s4_3', 'c3s4_5' }, indice = { key = 'indice_c3s4' } },
		{ id = 'c3s5', pr = true, night = true, infection = true, rising = true, boss = true, lieu = 'tunnel',
			arrive = { 'c3s5_1' }, palier = { 'c3s5_3' }, vaincu = { 'c3s5_4' } },
		-- la voie de l'armée : la radio revient, Steve annonce le temps qui lui reste
		{ id = 'c3s6', pr = true, night = true, infection = true, rising = true, lieu = 'planque',
			compte = 240, finale = true, debut = { 'c3s5_5', 'c3s6_0', 'c3s6_1' },
			quand = { { 'pres', 'c3s6_2', 'c3s6_3', lieu = 'coude' },
				{ 'pres', 'c3s6_4', lieu = 'abri' },
				{ 'pres', 'c3s6_5', 'c3s6_6', lieu = 'quai' },
				{ 'pres', 'c3s6_7', lieu = 'sortie' },
				{ 'pres', 'c3s6_8', lieu = 'rue' },
				{ 'silence:8', 'c3s6_9', de = 'c3s6_8' } } },
	} },
}

local memory = {}   -- map -> { scene, etat, dites, mort } : survit aux morts
local pending       -- table lue dans la sauvegarde chargée
local run           -- partie en cours
local scene         -- scène en cours (fonction définie plus bas)
local layer         -- couche des sous-titres, jamais retirée (longueur figée pendant le dessin)
local hooked = false
local reported = {}

local function dlog(msg) log.write('[sourdine] ' .. tostring(msg)) end

local function fail(what, err)
	local msg = what .. ' ERREUR : ' .. tostring(err)
	if not reported[msg] then
		reported[msg] = true
		pcall(dlog, msg)
	end
end

local function safely(what, fn, ...)
	local ok, a = pcall(fn, ...)
	if ok then return a end
	fail(what, a)
end

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and type(value) == 'string' then return value end
	end
	return default
end

function campaign.chapter(mapID)
	for index, chapter in ipairs(campaign.CHAPITRES) do
		if chapter.map == mapID then return chapter, index end
	end
end

function campaign.isMap(mapID) return campaign.chapter(mapID) ~= nil end

--- Mutators imposés sur une carte de la campagne : la ville n'a ni vagues ni ce qui les
-- suppose. Vision nocturne selon le chapitre (chargée avec la carte) ; infection et morts
-- qui se relèvent sont rallumés scène par scène.
function campaign.features(mapID, removed)
	local _, index = campaign.chapter(mapID)
	if not index then return nil end
	return { zombie = true, waves = false, scavenge = false, escape = false, infection = false,
		rising = false, night = index > 1 and not (removed and removed.night) }
end

--- Ce que le joueur a décoché en lançant un chapitre déjà terminé. @param menu les cases du
-- lancement. En histoire (chapitre pas terminé) : rien ne se retire.
function campaign.removed(mapID, menu)
	local _, index = campaign.chapter(mapID)
	local out = {}
	for _, name in ipairs(index and progress.removable(index) or {}) do
		if menu[name] == false then out[name] = true end
	end
	return out
end

-- ===========================================================================
-- Répliques : file d'attente et sous-titre
-- ===========================================================================

--- Qui dit la ligne (indices et récit : ce que Sean lit ou voit).
local function speaker(key)
	if key:find('^indice_') or key == 'fin_1' or key == 'fin_7' then return 'sean', true end
	if key:find('^radio_') then return 'radio' end
	return SEAN[key] and 'sean' or SOLDAT[key] and 'soldier' or 'steve'
end

--- Le sous-titre de repli, quand le dialogue du jeu n'est pas disponible.
local function lineText(key)
	local text = tr('ds_sd_' .. key, key)
	local who, note = speaker(key)
	if note then return text end
	local name = who == 'radio' and tr('ds_sd_who_radio', 'Radio') or who == 'soldier'
		and tr('ds_sd_who_soldier', 'Soldier') or who == 'sean' and 'Sean' or 'Steve'
	return name .. ' : ' .. text
end

--- Déclare les répliques dès le lancement : une sauvegarde peut en contenir une en cours.
local function preloadDialogues()
	local real, keys = translation and translation.addBulk, {}
	if not real then return end
	translation.addBulk = function(language, texts)
		for k in pairs(texts) do keys[k] = true end
		return real(language, texts)
	end
	local before = package.loaded['localization/sourdine']
	package.loaded['localization/sourdine'] = nil
	local ok, err = pcall(require, 'localization/sourdine')
	translation.addBulk = real
	if not ok then package.loaded['localization/sourdine'] = before; error(err, 0) end
	for k in pairs(keys) do
		local key = k:match('^ds_sd_(.+)$')
		-- _m%d : les répliques du métro (c2s2_m0…) ; c3s6_reprise : le compte à rebours repris
		if key and (key:find('^c%d.*_m?%d+$') or key == 'c3s6_reprise' or key:find('^indice_') or key:find('^radio_')
			or key:find('^fin_%d+$'))
			and not key:find('^court_') then
			game_ui.register(k, (speaker(key)), tr(k, key))
		end
	end
end

--- Une ligne n'est jouée qu'une fois par partie, sauf `again`.
local function say(key, quick, again)
	if not run or (run.mem.dites[key] and not again) then return end
	run.mem.dites[key] = true
	run.queue[#run.queue + 1] = { key = key, quick = quick, age = 0 }
end

local function sayAll(keys, quick, again)
	for _, key in ipairs(keys or {}) do say(key, quick, again) end
end

local function stepLines(dt)
	local line = run.line
	if line then
		line.left = line.left - dt
		-- le cadre du jeu a son propre rythme : on attend qu'il ait fini (20 s au pire)
		if line.left <= -0.5 and not (line.shown and line.left > -20 and game_ui.talking()) then run.line = nil end
	end
	for i = #run.queue, 1, -1 do
		local waiting = run.queue[i]
		waiting.age = waiting.age + dt
		if waiting.quick and waiting.age > 3 then table.remove(run.queue, i) end
	end
	if not run.line and #run.queue > 0 then
		local key = table.remove(run.queue, 1).key
		local text = lineText(key)
		run.line = { key = key, text = text, left = 2 + 0.05 * #text }
		run.line.shown = game_ui.speak('ds_sd_' .. key, (speaker(key)), tr('ds_sd_' .. key, key),
			run.bite ~= nil)
		run.said[key] = run.clock -- dite maintenant : un silence se compte depuis là
		dlog('réplique ' .. key)
	end
end

local function keyLabel(id)
	local ok, name = pcall(mod_keys.label, id)
	return ok and type(name) == 'string' and name ~= 'nil' and name or '?'
end

--- Steve est-il à son poste ? (vrai aussi quand le chapitre n'a pas de toit à monter)
local function onRoof() return not run.chapter.toit or run.roof == true end

--- Son trajet : il part après la réplique `apres` (ou, sauvegarde reprise, peu après), et il est
-- déjà en haut passé la scène suivante.
local function stepRoof(dt)
	local plan = run.chapter.toit
	if not plan or run.roof or run.mem.scene < 2 then return end
	if run.mem.scene > 2 or run.mem.toit then
		run.roof, run.mem.toit = true, true
		return
	end
	if not run.climb then
		local said = run.said[plan.apres] and not (run.line and run.line.key == plan.apres)
		run.waited = (run.waited or 0) + dt
		if not (said or run.waited > 20) then return end
		run.climb = 0
	else
		run.climb = run.climb + dt
	end
	if steve_climb.at(plan, run.climb).pose == 'toit' then run.roof, run.mem.toit = true, true end
end

--- Scène pendant laquelle Steve est sur le toit (ou y va).
local function roofScene(s)
	local plan = run.chapter.toit
	if not plan or run.mem.scene < 2 or s.porte or s.suit or s.blesse then return false end
	for i, other in ipairs(run.chapter.scenes) do
		if other.id == plan.jusque then return run.mem.scene <= i end
	end
	return false
end

local PAD_HELP = { aide_c1s2 = true, court_c1s2 = true, aide_c1s4 = true, court_c1s4 = true }

--- La consigne d'une étape : « {E} », « {I} » et « {M} » deviennent les touches du joueur.
local function helpText(key)
	local keys = { E = tostring(run.keyName):upper(), I = keyLabel('sniper'):upper(), K = keyLabel('sniperFire'):upper(), M = 'M', T = keyLabel('place'):upper() }
	local ok, bound = pcall(mod_keys.bound, 'guideMap')
	if ok and bound then keys.M = tostring(mod_keys.name(bound)):upper() end
	-- à la manette, les consignes du tir ont leur texte (localization/steve_sniper.lua)
	local ok2, keyboard = pcall(function() return inputService:isKeyboard() end)
	if ok2 and keyboard == false then
		local function pad(input, default)
			local found, name = pcall(function() return joystickHandler:getKeyDisplay(input) end)
			return found and type(name) == 'string' and name or default
		end
		keys.I = pad(steve_sniper.PAD_CALL, 'Back')
		keys.K = keys.I
		if PAD_HELP[key] then key = key .. '_pad' end
	end
	return (tr('ds_sd_' .. key, key):gsub('{(%a)}', keys))
end

--- Une fois par objectif, dans la notification du HUD du jeu : le but et la touche utile.
local function announce()
	local help = run.help
	if not help or help.told then return end
	help.told = true
	-- la version courte ne suffit pas là où le geste est nouveau (brûler le tas)
	local body = helpText((run.helpName == 'c2s6' and 'aide_' or 'court_') .. run.helpName)
	if run.mem.scene == 1 and run.helpName == scene().id then
		body = body .. ' — ' .. helpText('plan')
	end
	game_ui.notify(help.title, body)
end

--- Le temps qui reste à Steve, et le fondu au noir de la fin.
local function drawEnding()
	if not run or (game and game.hudHidden) then return end
	if love.timer.getTime() - (run.seen or 0) > 0.25 then return end
	local g = love.graphics
	local w, h = getScreenWidth(), getScreenHeight()
	local fin = run.fin
	if fin and fin.phase == 'noir' then
		g.setColor(0, 0, 0, math.floor(255 * math.min(1, fin.t / campaign.BLACK_TIME)))
		g.rectangle('fill', 0, 0, w, h)
		g.setColor(255, 255, 255, 255)
		return
	end
	local font = fonts.get('pixellari30') or fonts.get('pixellari24')
	local s = not run.done and scene()
	local hold = s and s.tenir and run.armed and math.max(0, s.tenir - run.held) or nil
	if fin or not ((run.left or hold) and font) then return end
	local left = math.ceil(run.left or hold)
	local previous = g.getFont and g.getFont()
	g.setFont(font)
	g.setColor(8, 8, 10, 255)
	local text = string.format(run.left and 'STEVE  %d:%02d' or '%d:%02d', math.floor(left / 60), left % 60)
	g.printf(text, 2, h * 0.015 + 2, w, 'center')
	if left <= 120 then g.setColor(230, 70, 55, 255) else g.setColor(236, 232, 220, 255) end
	g.printf(text, 0, h * 0.015, w, 'center')
	g.setColor(255, 255, 255, 255)
	if previous then g.setFont(previous) end
end

local function drawSubtitle()
	local line = run and run.line
	if not line or line.shown or line.left <= 0 or (game and game.hudHidden) then return end
	-- menu de pause : update n'est plus appelé, le sous-titre s'efface
	if love.timer.getTime() - (run.seen or 0) > 0.25 then return end
	local g = love.graphics
	local font = fonts.get('pixellari24') or fonts.get('pixellari20')
	if not font then return end
	local w, h = getScreenWidth(), getScreenHeight()
	local width, x, y = w * 0.6, w * 0.2, h * 0.74
	local previous = g.getFont and g.getFont()
	g.setFont(font)
	g.setColor(8, 8, 10, 255)
	for dx = -2, 2, 2 do
		for dy = -2, 2, 2 do g.printf(line.text, x + dx, y + dy, width, 'center') end
	end
	g.setColor(216, 212, 201, 255)
	g.printf(line.text, x, y, width, 'center')
	g.setColor(255, 255, 255, 255)
	if previous then g.setFont(previous) end
end

local function attachSubtitle()
	if layer or not (layerRenderer and layerRenderer.addLayer and fonts) then return end
	local object = { LAYER_PRIORITY = campaign.LAYER_PRIORITY,
		draw = function()
			safely('compte', drawEnding)
			safely('sous-titre', drawSubtitle)
		end }
	if pcall(function() layerRenderer:addLayer(object) end) then layer = object end
end

-- ===========================================================================
-- Lieux et conditions
-- ===========================================================================

function scene() return run.chapter.scenes[run.mem.scene] end
local function zoneOf(s) return run.zones[s.id] or {} end

local function near(px, py, x, y, r) return (px - x) ^ 2 + (py - y) ^ 2 <= r * r end
local function inside(px, py, r) return px >= r.x0 and px <= r.x1 and py >= r.y0 and py <= r.y1 end

local function pointsOf(s)
	if s.serrure then
		local d = zoneOf(s).door
		return d and { d } or nil
	end
	return s.points or zoneOf(s).points
end

--- Étage du bunker qui contient ce point (zones.floors) ; 0 : dehors.
local function levelAt(x, y)
	local floors = run.zones.floors
	for i, r in ipairs(floors and floors.levels or {}) do
		if inside(x, y, r) then return i end
	end
	return 0
end

--- La liaison à prendre pour aller vers `target` quand il est à un autre étage.
local function passage(px, py, target)
	local floors = run.zones.floors
	if not (floors and target) then return target end
	local level, goal, first = levelAt(px, py), levelAt(target.x, target.y), nil
	for _ = 1, #floors.links do
		if level == goal then break end
		local nextLink
		for _, link in ipairs(floors.links) do
			if levelAt((link.x0 + link.x1) / 2, (link.y0 + link.y1) / 2) == level then
				if link.to == goal then nextLink = link break end
				nextLink = nextLink or link
			end
		end
		if not nextLink then break end
		first, level = first or nextLink, nextLink.to
	end
	if not first then return target end
	local id = first.sound == 'escalier' and 'escalier' or 'monte_charge'
	return { x = (first.x0 + first.x1) / 2, y = (first.y0 + first.y1) / 2, id = id, name = tr('ds_sd_lieu_' .. id, id) }
end

local function hasKey(id)
	local ok, has = pcall(function() return getPlayerActor():hasKey(id) end)
	return ok and has and true or false
end

local function giveKey(id)
	if not hasKey(id) then safely('clé', function() getPlayerActor():addKey(id) end) end
end

local function inHoldArea(s, px, py)
	local dedans = s.dedans or zoneOf(s).dedans
	if dedans and not s.dedans then return inside(px, py, dedans) end
	if s.dedans then return inside(px, py, s.dedans) end
	local z = zoneOf(s)
	return z.x ~= nil and near(px, py, z.x, z.y, z.r or 96)
end

--- Zombies (éventuellement d'une classe, ou endormis) à portée.
local function zombiesWithin(owner, px, py, range, category, dormant)
	local count = 0
	for _, z in ipairs(owner.zombies or {}) do
		if (not category or z.category == category) and (not dormant or z.dormant) then
			local x, y = z.actor:getCenter()
			if x and near(px, py, x, y, range) then count = count + 1 end
		end
	end
	return count
end

local CLASSES = { ennemi = false, endormi = false, sprinter = 'sprinter', hurleur = 'screamer',
	cracheur = 'spitter', explosif = 'exploder' }

local function condition(owner, rule, px, py)
	local name, arg = rule[1]:match('^(%a+):?(%d*)$')
	arg = tonumber(arg)
	local sniper = steve_sniper.getState()
	if name == 'pres' then
		local l = rule.lieu
		if type(l) == 'string' then l = (zoneOf(scene()).lieux or {})[l] end
		return l ~= nil and near(px, py, l.x, l.y, l.r)
	end
	if name == 'dans' then
		local zone = rule.zone or zoneOf(scene()).dedans
		return zone ~= nil and inside(px, py, zone)
	end
	if name == 'referme' then return run.shut == true end
	if name == 'apres' then return run.elapsed >= arg end
	if name == 'lu' then return run.mem.dites[rule.quoi] == true end
	if name == 'etage' then return levelAt(px, py) == arg end
	if name == 'silence' then
		local at_ = run.said[rule.de]
		return at_ and run.clock - at_ >= arg or false
	end
	if CLASSES[name] ~= nil then
		return zombiesWithin(owner, px, py, arg, CLASSES[name] or nil, name == 'endormi') > 0
	end
	if name == 'groupe' then return zombiesWithin(owner, px, py, 700) >= arg end
	if name == 'reveil' then return run.woken end
	if name == 'ordre' then return run.ordered end
	if name == 'tir' then return run.shots > 0 end
	if name == 'salve' then return run.salvo end
	if name == 'voisins' then return run.arrived end
	if name == 'ordres' then return sniper ~= nil and sniper.orders <= arg end
	if name == 'planche' then
		local b = owner.barricade and owner.barricade:getState()
		if not b then return false end
		if run.planks and b.planks < run.planks then return true end
		run.planks = b.planks
	end
	return false
end

--- Ce que le tir et les endormis ont fait depuis l'image précédente.
local function observe(owner)
	local sniper = steve_sniper.getState()
	run.ordered, run.salvo = false, false
	if sniper then
		if sniper.pending and not run.pending then
			run.ordered, run.marks = true, #sniper.marks
		end
		run.pending = sniper.pending ~= nil
		if run.orders and sniper.orders < run.orders then
			run.shots = run.shots + 1
			run.mem.bilan.tirs = run.mem.bilan.tirs + 1
			run.salvo = (run.marks or 0) >= 3
		end
		run.orders = sniper.orders
	end
	local asleep = {}
	for _, z in ipairs(owner.zombies or {}) do
		if z.dormant then asleep[z] = true elseif run.asleep[z] then run.woken = true end
	end
	run.asleep = asleep
end

-- ===========================================================================
-- Arrivées
-- ===========================================================================

local function alive(owner, px, py)
	local counts = {}
	for _, z in ipairs(owner.zombies or {}) do
		local x, y = z.actor:getCenter()
		if x and near(px, py, x, y, 1200) then counts[z.category] = (counts[z.category] or 0) + 1 end
	end
	return counts
end

local function choose(owner, points, category, px, py)
	local player = getPlayerActor()
	local kind = category == 'sprinter' and 'sprinter' or 'normal'
	local far, hidden, exact = {}, {}, {}
	local level = levelAt(px, py)
	local reach = zoneOf(scene()).portee -- grande carte : rien n'arrive de l'autre bout de la ville
	for _, p in ipairs(points) do
		-- jamais à un autre étage : il n'y aurait aucun chemin jusqu'au joueur
		if levelAt(p.x, p.y) == level and (not reach or near(px, py, p.x, p.y, reach)) and not near(px, py, p.x, p.y, scene().apparition or campaign.SPAWN_MIN) then
			far[#far + 1] = p
			if not owner:playerSeesPoint(player, px, py, p) then
				hidden[#hidden + 1] = p
				if p.kind == kind then exact[#exact + 1] = p end
			end
		end
	end
	local list = #exact > 0 and exact or #hidden > 0 and hidden or far
	if #list == 0 then return nil end
	return list[math.min(#list, 1 + math.floor(run.rng() * #list))]
end

local function spawn(owner, category, x, y, dormant)
	local ok, entry = pcall(owner.spawnZombieAt, owner, category, x, y, {
		wave = 1, sante = run.spec.santeSansNiveau, dormant = dormant or nil,
		group = dormant and 'lurker' or nil, angle = run.rng() * 360,
	})
	if not ok then
		fail('apparition', entry)
		return nil
	end
	return entry
end

--- La part d'endormis de la scène, posée d'un coup sur des points éloignés.
local function placeSleepers(owner, points, px, py)
	local wanted = math.floor(run.spec.total * run.spec.endormis + 0.5)
	local free = {}
	for _, p in ipairs(points) do
		if not near(px, py, p.x, p.y, campaign.SPAWN_MIN) then free[#free + 1] = p end
	end
	local placed, i = 0, #run.file
	while placed < wanted and i > 0 and #free > 0 do
		if run.file[i] == 'normal' then
			local p = free[placed % #free + 1]
			local x, y = p.x, p.y
			if placed >= #free then -- point déjà pris : à côté, si c'est praticable
				local nx, ny = x + (run.rng() - 0.5) * 96, y + (run.rng() - 0.5) * 96
				if global_mode.isWalkable(nx, ny) then x, y = nx, ny end
			end
			if spawn(owner, 'normal', x, y, true) then table.remove(run.file, i) end
			placed = placed + 1
		end
		i = i - 1
	end
end

local function stepArrivals(owner, s, dt, px, py)
	local points = zoneOf(s).spawns
	if not run.armed or not points or #points == 0 or #run.file == 0 then return end
	-- la rue voisine ne répond qu'au premier coup de feu (ou finit par venir)
	if s.apres_tir and run.shots == 0 and run.elapsed < s.apres_tir then return end
	if not run.sleepers then
		run.sleepers = true
		placeSleepers(owner, points, px, py)
	end
	run.wait = run.wait - dt
	if run.wait > 0 or #run.file == 0 then return end
	local category = run.file[1]
	if run.group <= 0 then
		run.group = difficulty.tailleGroupe(run.spec, #run.file, run.rng)
	end
	if not difficulty.peutArriver(run.spec, alive(owner, px, py), category) then
		run.wait = 2
		return
	end
	local p = choose(owner, points, category, px, py)
	if not (p and spawn(owner, category, p.x, p.y)) then
		run.wait = 2
		return
	end
	table.remove(run.file, 1)
	if run.shots > 0 then run.arrived = true end
	run.group = run.group - 1
	run.wait = run.group > 0 and run.spec.delaiMembre or run.pause
end

-- ===========================================================================
-- Boss : un directeur inerte, seulement pendant ces scènes
-- ===========================================================================

local function inertDirector()
	return { inerte = true, debugged = true, wave = 1, score = 0, wavesCompleted = 0,
		totalKills = wave_director.newCounts(), aliveByCategory = wave_director.newCounts(),
		update = function() return {} end, noteActivity = function() end,
		notifyKilled = function() end, gameOver = function() end, holdNextGroup = function() end }
end

local function startBoss(owner, s)
	run.bossStarted = true
	pcall(require, 'localization/boss')
	owner.director = owner.director or inertDirector()
	local z = zoneOf(s)
	local ok, why = bosses.lancer(owner, s.id, {
		arrivee = z.boss or (z.x and { x = z.x, y = z.y }),
		morts = difficulty.morts(run.mem.etat, s.id),
		surEvenement = function(name) sayAll(s[name]) end,
	})
	if not ok then
		dlog('boss de ' .. s.id .. ' indisponible : ' .. tostring(why))
		run.bossSkipped = true -- la scène se finit à la zone : jamais de partie bloquée
	end
end

-- ===========================================================================
-- Scènes
-- ===========================================================================

local function objectiveText(s)
	local text = tr('ds_sd_obj_' .. s.id, s.id)
	local points = pointsOf(s)
	if points then return text .. ' (' .. run.count .. '/' .. #points .. ')' end
	return text
end

--- Ce qu'il faut faire maintenant ; announce() le dit dès que le jeu a repris.
local function setHelp(name)
	if run.helpName == name then return end
	run.helpName = name
	run.help = { title = tr('ds_sd_obj_' .. scene().id, scene().id), text = helpText('aide_' .. name),
		left = campaign.HELP_TIME }
end

--- Ce qu'il faut rejoindre maintenant : le sac ou le rayon le plus proche, la porte de
-- Steve, puis le but de la scène. nil : rien (on tient la maison).
local function aimPoint(s, px, py)
	local points = pointsOf(s)
	local z = zoneOf(s)
	local function named(p, id) return p and { x = p.x, y = p.y, id = id, name = tr('ds_sd_lieu_' .. id, id) } end
	if points and run.count < #points then
		local best, bd
		for i, p in ipairs(points) do
			local d = (px - p.x) ^ 2 + (py - p.y) ^ 2
			if s.ordre then
				if i == run.count + 1 then best = p end
			elseif not run.got[i] and (not bd or d < bd) then
				best, bd = p, d
			end
		end
		-- on garde celui qu'on visait : entre deux sacs, la flèche ne bat pas à chaque pas
		if not s.ordre then
			local kept = run.aimed and not run.got[run.aimed] and points[run.aimed]
			if kept and bd > ((px - kept.x) ^ 2 + (py - kept.y) ^ 2) / 4 then
				best = kept
			else
				for i, p in ipairs(points) do
					if p == best then run.aimed = i end
				end
			end
		end
		return named(best, s.prendre or 'objet')
	end
	if s.badge and not hasKey(run.chapter.badge) then return named(s.badge, 'carte') end
	if s.tenir and run.armed then return nil end
	local pile = zoneOf(s).tas or s.tas
	-- un tas derrière l'arène (chapitre 2) : le boss d'abord, sinon la flèche contourne le bâtiment
	-- par la rue et le combat ne commence jamais
	if pile and s.boss and z.boss and not run.bossSkipped and not bosses.termine(s.id) then
		return named(z.boss, 'boss')
	end
	if pile and not run.burnt then return named(pile, 'tas') end
	if s.porte and z.door and not run.doorPassed then return named(z.door, 'porte') end
	if s.issue then return named(s.issue, s.lieu or 'sortie') end
	if s.vers then return named((z.lieux or {})[s.vers], s.vers) end
	-- dans l'arène : le boss d'abord
	if s.boss and z.boss and run.bossStarted and not run.bossSkipped and not bosses.termine(s.id) then
		return named(z.boss, 'boss')
	end
	if z.x then return named(z, s.lieu or 'but') end
end

local function stepArrow(owner, s, dt, px, py)
	local target = passage(px, py, aimPoint(s, px, py))
	run.target = target
	run.arrow = run.arrow or exit_arrow.new({ log = dlog })
	if target then
		local x, y, meters = run.view:route(px, py, target, dt)
		run.distance = math.floor(meters + 0.5)
		run.arrow:sync(true, { x = x, y = y })
		run.view:overview(target, meters, getPlayerActor())
	else
		run.distance = nil
		run.arrow:sync(true, nil)
		safely('flèche', run.arrow.release, run.arrow)
		run.view:overview(nil)
	end
end

--- Steve : sur son toit (ou au camp), à la porte, puis blessé derrière Sean.
local function stevePlace(s, px, py)
	if s.porte or s.suit then
		local z = zoneOf(s)
		local door = z.steve or z.door
		if not run.doorPassed then return door and { x = door.x, y = door.y } or nil end
		if not run.bite then return nil end
		local trail = run.trail
		if #trail == 0 then trail[1] = { x = run.bite.x, y = run.bite.y } end
		local last = trail[#trail]
		if (px - last.x) ^ 2 + (py - last.y) ^ 2 >= 144 then trail[#trail + 1] = { x = px, y = py } end
		local far = math.floor(campaign.FOLLOW / 12)
		while #trail > far + 1 do table.remove(trail, 1) end
		-- tant que Sean n'a pas pris d'avance, il reste où il a été mordu
		return #trail > far and { x = trail[1].x, y = trail[1].y, hurt = true }
			or { x = run.bite.x, y = run.bite.y, hurt = true }
	end
	local p = zoneOf(s).steve or s.steve
	return p and { x = p.x, y = p.y, hurt = s.blesse or nil } or nil
end

--- Tout ce que la scène montre dans la rue.
local function paintWorld(owner, s, px, py)
	local model = run.view.model
	model.markers, model.area, model.steve, model.ladder, model.roof = {}, nil, nil, nil, nil
	local pile = zoneOf(s).tas or s.tas
	model.pile = pile and { x = pile.x, y = pile.y, burnt = run.burnt, fire = run.burning ~= nil } or nil
	local points = pointsOf(s)
	local take = tostring(run.keyName):upper()
	if points and run.count < #points then
		for i, p in ipairs(points) do
			if not run.got[i] and (not s.ordre or i == run.count + 1) then
				local close = near(px, py, p.x, p.y, campaign.TAKE_RADIUS)
				model.markers[#model.markers + 1] = { x = p.x, y = p.y,
					progress = run.on == i and run.grab / (s.duree or campaign.GRAB_TIME) or nil,
					hint = close and (s.duree and tr('ds_sd_reste', 'stay here')
						or take .. ' : ' .. tr('ds_sd_' .. (s.verbe or 'prendre'), 'take')) or nil }
			end
		end
	end
	if s.tenir then
		model.area = s.dedans or zoneOf(s).dedans
	end
	local clue = s.indice
	if clue and not run.mem.dites[clue.key] then
		for _, p in ipairs(#clue > 0 and clue or zoneOf(s).indices or { zoneOf(s).indice }) do
			if near(px, py, p.x, p.y, 400) then
				model.markers[#model.markers + 1] = { x = p.x, y = p.y, image = 'Book_1',
					hint = near(px, py, p.x, p.y, campaign.READ_RADIUS) and string.format(tr('ds_sd_examine', '%s: examine'), take) or nil }
			end
		end
	end
	local plan, roof = run.chapter.toit, roofScene(s)
	local at_
	if roof then
		at_ = run.roof and { x = plan.poste.x, y = plan.poste.y, pose = 'toit' }
			or run.climb and steve_climb.at(plan, run.climb)
			or { x = plan.chemin[1].x, y = plan.chemin[1].y }
		local foot = plan.chemin[#plan.chemin]
		model.ladder = { x = foot.x, y = foot.y, tx = plan.poste.x, ty = plan.poste.y }
	elseif not (plan and run.mem.scene > 1 and not (s.porte or s.suit or s.blesse)) then
		at_ = stevePlace(s, px, py)
	end
	-- La toiture n'existe qu'une fois Sean dehors (chapitre qui a un toit) : elle apparaît en
	-- fondu et Steve, s'il est monté, s'avance jusqu'au bord. Dedans : ni toit ni Steve dessus.
	local view = plan and plan.toiture and planque_roof.step(run, plan, px, py, roof and run.roof)
	local body -- Steve tel qu'il est à l'écran sur le toit ; false : caché ; nil : pas de toit
	if roof and run.roof and plan.toiture then
		at_, body = nil, false
		if view and view.steve then
			body, view.steve.alpha = view.steve, view.alpha
		end
	end
	local sniper = steve_sniper.getState()
	local firing = sniper and sniper.tracers and #sniper.tracers > 0 and s.sniper or nil
	local one = body or at_
	if one then
		-- le fusil suit la première cible marquée, sinon Sean ; au poste, le tir synchronisé
		-- l'oriente ensuite exactement sur ce qu'il vise (scripts/steve_sniper.lua)
		local tx, ty = px, py
		local mark = sniper and sniper.marks and sniper.marks[1]
		if mark then
			local mx, my = mark.actor:getCenter()
			if mx then tx, ty = mx, my end
		end
		if not (one.pose == 'marche' or one.pose == 'monte') then one.angle = math.atan2(ty - one.y, tx - one.x) end
		one.firing = firing
		one.unarmed = one.hurt
	end
	model.steve = at_
	if view then
		view.steve = body or nil
		model.roof = view
	end
	owner.sniperWindow = s.sniper and s.fenetre or nil
	owner.sniperPerch = s.sniper and plan and (plan.bord or plan.poste) or nil
	owner.sniperRoofs = plan and plan.interieur or nil
	owner.sniperRail = plan and plan.rail or nil
	owner.sniperBody = nil
	if s.sniper then owner.sniperBody = body end
	owner.sniperFrom = s.sniper and (owner.sniperPerch or s.fenetre or at_) or nil
	local f = owner.sniperWindow
	owner.sniperCover = f and run.armed and run.elapsed >= f.apres and run.elapsed < f.apres + f.duree and f or nil
	model.splashes = run.bite and { run.bite } or nil
	local boards = run.chapter.planches
	model.boards = boards and run.mem.scene > boards.apres and boards or nil
	local soldier = s.soldat and zoneOf(s).soldat
	model.people = soldier and { { x = soldier.x, y = soldier.y, hurt = true,
		angle = math.atan2(py - soldier.y, px - soldier.x) } } or nil
end

-- Première sortie de la planque : aucun infecté n'apparaît à moins de CALM px de la porte, le
-- temps de voir Steve se poster et de réagir (scripts/safe_zone.lua, spawnZombieAt).
campaign.CALM = 520

local function calmExit(owner)
	local plan = run.chapter.toit
	local door = plan and zoneOf(run.chapter.scenes[1])
	owner.sdCalm = door and door.y and run.mem.scene <= 2 and { x = plan.toiture.x1, y = door.y, r = campaign.CALM } or nil
end

--- Met en place la scène courante. `saved` : ce que la sauvegarde en disait.
local function enter(owner, saved, respiration)
	local s = scene()
	safely('abords', calmExit, owner)
	local D = difficulty
	local level = D.niveauDepuisJeu(game and game.difficulty and game.difficulty.id)
	local chosen = progress.level(run.index, level)
	run.spec = progress.adjust(D.scene(s.id, { niveau = chosen, morts = D.morts(run.mem.etat, s.id) }), chosen, level)
	run.file = saved and saved.file or D.file(run.spec, run.rng)
	run.sleepers = saved and saved.sleepers or false
	run.got, run.count, run.grab, run.aimed = {}, 0, 0, nil
	run.grabbed, run.stuck = nil, 0
	for i in pairs(saved and saved.got or {}) do run.got[i], run.count = true, run.count + 1 end
	run.held, run.elapsed, run.group = saved and saved.held or 0, 0, 0
	run.armed, run.bossStarted, run.bossSkipped, run.doorPassed = not s.tenir, false, false, false
	run.shots, run.arrived, run.woken, run.planks = 0, false, false, nil
	run.fin, run.etapes, run.left = nil, {}, nil
	run.shut, run.knocks = false, s.coups
	local floored -- le compte à rebours a été remonté au plancher
	run.burnt, run.burning, run.pile = saved and saved.brule or false, nil, nil
	if s.compte then
		-- reprise (sauvegarde ou mort) : au moins de quoi finir le trajet
		local kept = saved and saved.left or run.mem.left
		run.left = kept and math.min(s.compte, math.max(campaign.COUNT_FLOOR, kept)) or s.compte
		floored = kept and kept < campaign.COUNT_FLOOR
	end
	-- le badge du soldat se prend au chapitre 2 (c2s5, obligatoire pour finir le chapitre) ; les
	-- clés ne passent pas d'une carte à l'autre : on le rend ici, dès la première scène si le
	-- chapitre précédent est terminé, toujours à partir de la deuxième (reprise, rejeu)
	if run.chapter.badge and (run.mem.scene > 1 or (run.index > 1 and progress.completed(run.index - 1))) then
		giveKey(run.chapter.badge)
	end
	run.pause = run.spec.pause
	run.wait = (respiration or 0) + run.spec.pause * 0.5
	run.distance, run.on, run.bite, run.trail = nil, nil, nil, {}
	if saved and saved.bitten then run.mem.bite = { x = saved.bitten.x, y = saved.bitten.y } end
	if (saved and saved.bitten) or s.suit then
		-- mordu : Steve suit. Sans morsure en mémoire, à l'entrée de l'étape.
		run.mem.bite = run.mem.bite or (zoneOf(s).route or {})[1]
		run.doorPassed, run.bite = true, run.mem.bite
	end
	run.helpName = nil
	setHelp(s.porte and run.doorPassed and (s.id .. '_mordu') or s.id)
	-- un siège étale ses arrivées sur toute sa durée
	if s.tenir and #run.file > 0 then
		local groups = math.max(1, #run.file / ((run.spec.groupe[1] + run.spec.groupe[2]) / 2))
		run.pause = math.max(run.pause, s.tenir * 0.85 / groups)
		run.wait = 5
	end
	if s.attente then run.wait = s.attente end
	owner.features.infection = s.infection == true and not (owner.sdRemoved or {}).infection
	owner.features.rising = s.rising == true and not (owner.sdRemoved or {}).rising
	run.checkpoint = (s.pr and not saved and not s.tenir) and campaign.CHECKPOINT_WAIT or nil
	sayAll(s.debut)
	if floored then say('c3s6_reprise', false, true) end
	dlog('scène ' .. s.id .. ' (' .. run.spec.niveau .. ', morts ' .. D.morts(run.mem.etat, s.id) .. ')')
end

local function succeed(owner)
	local s = scene()
	difficulty.reussite(run.mem.etat, s.id)
	safely('bilan', report.commit, run.attempt)
	bosses.morts[s.id] = nil
	sayAll(s.fin)
	for _, d in ipairs(run.zones.verrous or {}) do
		if d.apres == run.mem.scene then game_ui.notify(tr('ds_sd_ouvert', 'The way is open')) break end
	end
	if s.boss then
		boss.reset(owner)
		if owner.director and owner.director.inerte then owner.director = nil end
	end
	run.mem.left = nil
	if run.mem.scene >= #run.chapter.scenes then
		run.done, run.help = campaign.END_WAIT, nil
		run.view:stop()
		if run.arrow then safely('flèche', run.arrow.sync, run.arrow, false) end
		dlog('chapitre terminé')
		return
	end
	run.mem.scene = run.mem.scene + 1
	enter(owner, nil, run.spec.respiration)
	if scene().courant and not s.courant then
		game_ui.notify(tr('ds_sd_courant', 'Power is back: the lights are on'))
	end
	-- les antiviraux de la quarantaine ralentissent l'infection sans la guérir (coherence_v11
	-- point 4) : le frein commence à la scène qui suit c2s4, annoncé une seule fois ; Steve a
	-- sa moitié des cachets (intro3_1)
	if (scene().freine or run.chapter.freine) and not (s.freine or run.chapter.freine) then
		game_ui.notify(tr('ds_sd_freine', 'Antivirals in the bag. They slow it down, they don\'t cure it.'))
	end
end

--- La suite : chapitre suivant s'il est livré, sinon la victoire du jeu.
local function finishChapter()
	local nextChapter = campaign.CHAPITRES[run.index + 1]
	-- progression hors des sauvegardes du jeu : le chapitre suivant et le matériel emporté
	safely('progression', function()
		progress.done(run.index, nextChapter and nextChapter.livre and run.index + 1 or nil,
			getPlayerActor(), run.mem.bilan)
	end)
	memory[run.chapter.map] = nil
	if nextChapter and nextChapter.livre then
		-- Comme la sortie d'un niveau du jeu : le matériel est gardé (level_change.lua), puis
		-- loadMap(carte) seule (world/scoreboard_state.lua ; true en second veut dire
		-- « recommencer »). Hors de l'image en cours : le monde n'est pas détruit au milieu
		-- de sa mise à jour.
		local function go()
			safely('matériel', function() game.savePlayerPersistentData() end)
			safely('chapitre suivant', game.loadMap, nextChapter.map)
		end
		if not (timer and timer.simple and pcall(timer.simple, 0.1, go)) then go() end
	else
		if nextChapter then game_ui.notify(tr('ds_sd_to_be_continued', 'To be continued')) end
		safely('fin de niveau', function() game.finishLevel() end)
	end
end

--- Le bilan du chapitre, dans la fenêtre du jeu, puis la suite. Sans fenêtre : la suite.
local function conclude(owner)
	local mine = run
	if mine.report then return end
	local function proceed()
		finishChapter()
		campaign.stop(owner)
	end
	local free, can = pcall(bonus_window.canOpen)
	if free and not can then return end -- une autre fenêtre : à l'image suivante
	report.commit(mine.attempt)
	local nextChapter = campaign.CHAPITRES[mine.index + 1]
	local level = difficulty.niveauDepuisJeu(game and game.difficulty and game.difficulty.id)
	local window = safely('bilan', report.open, mine.index, mine.mem.bilan, progress.level(mine.index, level),
		nextChapter and nextChapter.livre and mine.index + 1 or nil, function()
			safely('bilan', owner.holdGame, owner, false)
			if run == mine then proceed() end -- pas si la partie s'arrête fenêtre ouverte
		end)
	if not window then return proceed() end
	if run == mine then
		mine.report = window
		safely('bilan', owner.holdGame, owner, true)
	end
end

local function collect(s, index)
	local points = pointsOf(s)
	if not points or run.got[index] then return end
	run.got[index], run.count, run.grab, run.on = true, run.count + 1, 0, nil
	sayAll((s.prises or {})[run.count])
	-- un indice posé sur la prise même (registre, caisse) se lit en la prenant
	local clue = s.indice and #s.indice == 0 and zoneOf(s).indice
	if clue and near(points[index].x, points[index].y, clue.x, clue.y, 40) then say(s.indice.key) end
	game_ui.notify(tr('ds_sd_objective', 'Objective'), objectiveText(s))
	if run.count >= #points and (s.issue or s.puis or s.vers) then setHelp(s.id .. '_sortie') end
end

--- La grille que Steve ouvre : il y est mordu.
local function stepBite(s, px, py)
	local z = zoneOf(s)
	if not (s.porte and z.door) or run.doorPassed then return end
	local d = z.door
	if not near(px, py, d.x, d.y, 80) then return end
	run.doorPassed, run.bite = true, { x = d.x, y = d.y }
	run.mem.bite = run.bite
	sayAll(s.porte)
	-- pas de notification « Steve est mordu ! » : la morsure se dit dans les répliques
	-- (c1s6_5, c1s6_6) et ne se révèle qu'à la planque (épilogue bite_1) — coherence_v11 point 15
	run.checkpoint = campaign.CHECKPOINT_WAIT
	setHelp(s.id .. '_mordu')
end

local function stepGoal(owner, s, dt, px, py)
	local z = zoneOf(s)
	local reached = z.x ~= nil and near(px, py, z.x, z.y, z.r or 96)
	local points = pointsOf(s)
	if points then
		-- à clouer, à activer : un cercle plus large, et un pas de côté n'efface pas le travail fait
		local on, best = nil, (s.duree and campaign.TAKE_RADIUS or campaign.GRAB_RADIUS) ^ 2
		for i, p in ipairs(s.manuel and {} or points) do
			local d = (px - p.x) ^ 2 + (py - p.y) ^ 2
			if not run.got[i] and (not s.ordre or i == run.count + 1) and d <= best then on, best = i, d end -- le plus proche
		end
		if on then
			run.grab = run.grabbed == on and run.grab + dt or dt
			run.grabbed = on
		elseif s.duree then
			run.grab = math.max(0, run.grab - dt)
		else
			run.grab, run.grabbed = 0, nil
		end
		run.on = on
		if on and run.grab >= (s.duree or campaign.GRAB_TIME) then collect(s, on) end
		if run.count < #points then return false end
		if s.puis then return reached end
		if s.vers then
			local l = (z.lieux or {})[s.vers]
			return l ~= nil and near(px, py, l.x, l.y, l.r)
		end
		if s.sortie then return px >= s.sortie.x0 end
		return true
	end
	if s.tenir then
		if inHoldArea(s, px, py) then
			if not run.armed then
				run.armed = true
				if s.calme then run.wait = s.calme end -- la maison est calme à l'arrivée
				sayAll(s.debut_dedans)
				setHelp(s.id .. '_dedans')
				run.checkpoint = s.pr and campaign.CHECKPOINT_WAIT or nil
			end
			run.held = run.held + dt
		end
		return run.held >= s.tenir
	end
	stepBite(s, px, py)
	if s.porte then return run.doorPassed end -- Steve ouvre la grille
	if s.badge and not hasKey(run.chapter.badge) then return false end
	if s.badge and run.helpName == s.id then setHelp(s.id .. '_grille') end
	if s.boss then
		-- Au combat à l'entrée de l'arène (la maternité, le quai) ; sans arène connue,
		-- dès que la sauvegarde est faite.
		local arena = z.arene or (z.boss and run.zones.floors and run.zones.floors.levels[levelAt(z.boss.x, z.boss.y)])
		local ready = not run.checkpoint
		if arena then ready = inside(px, py, arena) end
		if not run.bossStarted and ready and not bosses.termine(s.id) then
			run.checkpoint = nil -- jamais de sauvegarde en plein combat
			startBoss(owner, s)
		end
		return reached and (run.bossSkipped or bosses.termine(s.id))
	end
	return reached
end

--- Le repli des chapitres `repli` : resté STUCK_TIME près de ce qu'il faut atteindre sans que la
-- condition se déclenche (meuble, angle de mur, porte), l'étape le tient pour fait. Jamais bloqué.
local function stepStuck(s, dt, px, py)
	if not run.chapter.repli or s.tenir or s.boss then return false end
	local points, z = pointsOf(s), zoneOf(s)
	local at_, reach, index
	if points and run.count < #points then
		for i, p in ipairs(points) do
			if not run.got[i] and (not s.ordre or i == run.count + 1) and near(px, py, p.x, p.y, campaign.STUCK_REACH) then
				at_, reach, index = p, campaign.STUCK_REACH, i
			end
		end
	elseif s.porte then
		at_, reach = z.door, 2 * campaign.STUCK_REACH
	elseif not points and z.x then
		at_, reach = z, math.max(2 * (z.r or 96), campaign.STUCK_REACH)
	end
	if not (at_ and near(px, py, at_.x, at_.y, reach)) then
		run.stuck = math.max(0, run.stuck - dt)
		return false
	end
	run.stuck = run.stuck + dt
	if run.stuck < campaign.STUCK_TIME then return false end
	run.stuck = 0
	dlog('repli : ' .. s.id)
	if index then
		collect(s, index)
		return false -- la scène se conclut à l'image suivante
	end
	if s.porte then
		stepBite(s, z.door.x, z.door.y)
		return false
	end
	return true
end

--- Indice facultatif : à portée, la touche Interagir le lit.
local function stepClue(s, px, py)
	run.readable = nil
	local clue = s.indice
	if not clue or run.mem.dites[clue.key] then return end
	local places = #clue > 0 and clue or zoneOf(s).indices or { zoneOf(s).indice }
	for _, p in ipairs(places) do
		if near(px, py, p.x, p.y, campaign.READ_RADIUS) then run.readable = clue.key end
	end
end

--- Le retour : un point de reprise à chaque grand lieu.
local function stepStages(s, px, py)
	for i, p in ipairs(zoneOf(s).etapes or s.etapes or {}) do
		if not run.etapes[i] and near(px, py, p.x, p.y, p.r) then
			run.etapes[i], run.checkpoint = true, campaign.CHECKPOINT_WAIT
		end
	end
end

local function stepCheckpoint(owner, dt, px, py)
	if not run.checkpoint then return end
	run.checkpoint = run.checkpoint - dt
	if run.checkpoint <= 0 then
		run.checkpoint = nil
		dlog('point de reprise abandonné : jamais au calme')
		return
	end
	if game.savingGame or not bonus_window.canOpen() then return end
	for _, z in ipairs(owner.zombies or {}) do
		if not owner:isDormantZombie(z) then
			local x, y = z.actor:getCenter()
			if x and near(px, py, x, y, campaign.CALM_RADIUS) then return end
		end
	end
	run.checkpoint = nil
	radio.checkpoint()
end

local function doorAt(owner, at_)
	for _, o in ipairs(owner.currentWorldObj and owner.currentWorldObj.objects or {}) do
		if o.class == 'door' or o.class == 'keycard_door' then
			local ok, x, y = pcall(o.getCenter, o)
			if ok and x and near(x, y, at_.x, at_.y, 48) then return o end
		end
	end
end

local function doorOpen(door)
	for _, method in ipairs({ 'isOpened', 'getOpened' }) do
		if door and door[method] then
			local ok, open = pcall(door[method], door)
			if ok and open then return true end
		end
	end
	return false
end

local function gateDoor(owner, k, at_)
	run.doors = run.doors or {}
	local door = run.doors[k]
	if door == nil then
		door = doorAt(owner, at_) or false
		run.doors[k] = door
		if not door then dlog('porte ' .. k .. ' introuvable') end
	end
	return door or nil
end

local function setGate(door, open)
	if not door then return end
	if open then
		if door.locked then safely('porte', door.setLocked, door, false) end
		return
	end
	-- sinon la porte du trajet cède : coup de pied, balle dans la serrure ou crochetage (door.lua)
	door.unbreakableWhenLocked, door.noLockpicking, door.lockBroken = true, true, false
	local moving = false
	if door.isMoving then moving = safely('porte', door.isMoving, door) and true or false end
	if moving or doorOpen(door) then
		if door.startClosing then safely('porte', door.startClosing, door) end
	elseif not door.locked then
		safely('porte', door.setLocked, door, true)
	end
end

--- Le joueur a-t-il franchi cette porte du trajet ? Juste derrière elle, dans son ouverture.
local function beyond(d, px, py)
	local depth = (px - d.x) * d.dx + (py - d.y) * d.dy
	local side = math.abs((px - d.x) * d.dy - (py - d.y) * d.dx)
	return depth > campaign.PASSED_CLEAR and depth <= campaign.PASSED_REACH and side <= campaign.PASSED_REACH / 2
end

--- Les portes du trajet (zones.verrous), recalculées à chaque image : ouverte une fois passée la
-- scène `apres`, refermée et verrouillée dès que Sean est de l'autre côté. Au chargement, les
-- portes des étapes anciennes sont fermées, sauf s'il se trouve encore devant : jamais enfermé.
local function stepVerrous(owner, px, py)
	-- d.reste : la porte d'un cul-de-sac, on revient par là : une fois ouverte elle le reste
	local list = run.zones.verrous
	if not list then return end
	local n = run.mem.scene
	if not run.passed then
		run.passed = {}
		for i, d in ipairs(list) do
			local before = near(px, py, d.x, d.y, 300) and (px - d.x) * d.dx + (py - d.y) * d.dy < 0
			if not d.reste and d.apres < n - 1 and not before then run.passed[i] = true end
		end
	end
	local owned, state = {}, {}
	for i, d in ipairs(list) do
		if not d.reste and n > d.apres and not run.passed[i] and beyond(d, px, py) then
			run.passed[i], run.shut = true, true
		end
		local open = n > d.apres and not run.passed[i]
		setGate(gateDoor(owner, 'v' .. i, d), open)
		owned['v' .. i], state[i] = open or nil, open and '1' or '0'
	end
	-- la flèche ne passe pas par une porte fermée (zones.guide.doors)
	run.view.owned, run.view.state = owned, table.concat(state)
end

--- Les portes qui se referment derrière Sean (zones.fermantes) : fermées tant qu'il est au-delà,
-- rendues dès qu'il n'y est plus (mort, rechargement) : jamais enfermé du mauvais côté. `tant` :
-- la porte d'une arène, le temps du combat seulement.
local function stepShuts(owner, px, py)
	run.closed = run.closed or {}
	for i, d in ipairs(run.zones.fermantes or {}) do
		-- apres : pas avant que cette scène soit passée (ce qu'elle demande est derrière la porte)
		local shut = inside(px, py, d.dedans) and (not d.apres or run.mem.scene > d.apres)
		if shut and d.tant then
			shut = scene().id == d.tant and run.bossStarted and not run.bossSkipped and not bosses.termine(d.tant)
		end
		if shut then
			run.closed[i] = true
			setGate(gateDoor(owner, 'f' .. i, d), false)
		elseif run.closed[i] then
			run.closed[i] = nil
			setGate(gateDoor(owner, 'f' .. i, d), true)
		end
	end
end

--- Plus de campagne (panne) : toutes les portes s'ouvrent, on ne reste jamais enfermé.
local function unlockGates(owner, zones)
	for i, d in ipairs(zones and zones.fermantes or {}) do
		if run and run.closed and run.closed[i] then safely('porte', setGate, doorAt(owner, d), true) end
	end
	for _, d in ipairs(zones and zones.verrous or {}) do
		safely('porte', setGate, doorAt(owner, d), true)
	end
end

--- Les coups sur la porte de la boutique, refermée derrière Sean.
local function stepKnocks(s, dt)
	local at_ = run.knocks and zoneOf(s).coups
	if not at_ or run.elapsed < 5 then return end
	run.knock = (run.knock or 0) - dt
	if run.knock <= 0 then
		run.knock, run.knocks = 1.4, run.knocks > 1 and run.knocks - 1 or nil
		pcall(function() sound:playWorld('door_interact_blocked', nil, at_.x, at_.y) end)
	end
end

--- Ce que les scènes changent dans le monde : lumière revenue, infection freinée, tourelle.
local function stepEffects(owner, s, dt)
	if s.courant then run.light = math.min(1, (run.light or 0) + dt / campaign.LIGHT_TIME) else run.light = nil end
	safely('lumière', darkness.setClarity, campaign.LIGHT * (run.light or 0))
	owner.infectionBrake = (s.freine or run.chapter.freine) and campaign.BRAKE or nil
	owner.turretGift = run.chapter.tourelle and { mg = 1 } or nil
end

--- Cocktails en main, ou nil si le jeu ne le dit pas.
local function molotovs()
	local ok, count = pcall(function() return getPlayerActor():getAmmo('molotov') end)
	return ok and tonumber(count) or nil
end

local function facing(px, py, at_)
	local ok, angle = pcall(function() return getPlayerActor():getViewAngle() end)
	if not (ok and tonumber(angle)) then return true end
	local to = math.deg(math.atan2(at_.y - py, at_.x - px))
	return math.abs((to - angle + 180) % 360 - 180) <= 60
end

local function openPile()
	run.burnt, run.burning = true, nil
	if run.pile and run.pile.door then safely('porte', function() run.pile.door:setLocked(false) end) end
end

--- Le tas qui barre la porte : un cocktail lancé vers lui l'enflamme. Jamais bloquant : sans
-- porte trouvée, sans cocktails possibles ou au bout d'un moment, le passage s'ouvre.
local function stepPile(owner, s, dt, px, py)
	local pile = zoneOf(s).tas or s.tas
	if not pile then return end
	if not run.pile then
		local door = doorAt(owner, pile.porte)
		run.pile = { door = door, waited = 0, dry = 0 }
		-- déjà brûlé, déjà passé ou porte introuvable : rien à barrer
		-- passe : le rectangle au-dela de la porte (sans lui, on va d'ouest en est)
		local passed = pile.passe and inside(px, py, pile.passe) or (not pile.passe and px >= pile.porte.x)
		if run.burnt or not door or doorOpen(door) or passed then return openPile() end
		if not boss.giveMolotovs(2) then return openPile() end
		safely('porte', function() door:setLocked(true) end)
		run.pile.count = molotovs()
		game_ui.notify(tr('ds_sd_molotovs', 'Two Molotov cocktails at your belt'))
	end
	if run.burnt then return end
	local state = run.pile
	if run.burning then
		run.burning = run.burning - dt
		if run.burning <= 0 then
			openPile()
			game_ui.notify(tr('ds_sd_tas_brule', 'The pile has burnt: open the door'))
		end
		return
	end
	local count = molotovs()
	local close = near(px, py, pile.x, pile.y, campaign.BURN_REACH)
	if close then state.waited = state.waited + dt end
	if (count and state.count and count < state.count and close and facing(px, py, pile))
		or state.waited >= campaign.BURN_PATIENCE then
		run.burning = campaign.BURN_TIME
		safely('son', function() sound:playWorld('molotov_explode', nil, pile.x, pile.y) end)
		return
	end
	state.count = count
	state.dry = count == 0 and state.dry + dt or 0
	if state.dry >= 6 then
		state.dry = 0
		boss.giveMolotovs(1)
	end
end

-- ===========================================================================
-- La fin (c3s6) : la porte, l'injection, puis la main au joueur, sans objectif
-- ===========================================================================

local function quiet() return not run.line and #run.queue == 0 end

local function startEnding(owner, s, px, py)
	local door = zoneOf(s).door or { x = px, y = py }
	safely('ambiance', ambiance.stop) -- la fin se joue sans ambiance
	run.fin = { phase = 'porte', door = door, knock = 0, t = 0, early = (run.left or 0) >= campaign.EARLY }
	run.checkpoint, run.target, run.distance = nil, nil, nil
	-- Plus de combat : la horde se fige, les plus proches disparaissent.
	owner.sheltered, run.sheltering = true, true
	for i = #(owner.zombies or {}), 1, -1 do
		local npc = owner.zombies[i].actor
		local x, y = npc:getCenter()
		if x and near(px, py, x, y, 900) and npc.remove and pcall(npc.remove, npc) then table.remove(owner.zombies, i) end
	end
	run.view.model = {}
	run.view:hints()
	run.view:overview(nil)
	if run.arrow then
		safely('flèche', run.arrow.sync, run.arrow, false)
		safely('flèche', run.arrow.release, run.arrow)
	end
	say('fin_1')
	setHelp('fin_porte')
	dlog('la fin, ' .. (run.fin.early and 'tôt' or 'tard'))
end

local function touchDoor()
	local fin = run.fin
	local px, py = run.owner:getPlayerPos()
	if not (px and near(px, py, fin.door.x, fin.door.y, campaign.DOOR_REACH)) then return false end
	if fin.phase == 'porte' then
		fin.phase, run.help = 'parle', nil
		sayAll(fin.early and { 'fin_2', 'fin_3', 'fin_4' } or { 'fin_5' })
		return true
	end
	-- la porte est à lui : le jeu l'ouvre, la touche n'est pas retenue
	if fin.phase == 'libre' then fin.touched = fin.touched or fin.t end
	return false
end

local function screen(key, image)
	return bonus_window.canOpen() and intro.show({ { image = image or 'ds_sd_noir', key = 'ds_sd_' .. key } })
end

local function stepEnding(owner, dt)
	local fin = run.fin
	fin.t = fin.t + dt
	if fin.phase ~= 'noir' and fin.phase ~= 'radio' then
		fin.knock = fin.knock - dt
		if fin.knock <= 0 then
			fin.knock = 1.6
			pcall(function() sound:playWorld('door_interact_blocked', nil, fin.door.x, fin.door.y) end)
		end
	end
	if fin.phase == 'parle' and quiet() then
		fin.phase = 'injecte'
		game_ui.notify(tr('ds_sd_fin_injecte', 'Sean turns the key, opens a crack, reaches in. The needle goes in. He closes it.'))
		say('fin_6')
	elseif fin.phase == 'injecte' and quiet() then
		fin.phase, fin.t = 'attente', 0
	elseif fin.phase == 'attente' and fin.t >= campaign.FIN_PAUSE then
		fin.phase = 'rien'
		say('fin_7')
	elseif fin.phase == 'rien' and quiet() then
		if bonus_window.canOpen() then
			screen('fin_8', 'ds_sd_bite')
			fin.phase = 'notice'
		end
	elseif fin.phase == 'notice' and not intro.isShowing() then
		fin.phase, fin.t = 'libre', 0
		giveKey(campaign.STEVE_KEY)
		fin.object = doorAt(owner, fin.door)
		if fin.object then safely('porte', function() fin.object:setLocked(false) end) end
	elseif fin.phase == 'libre' then
		if doorOpen(fin.object) or (fin.touched and fin.t - fin.touched >= 1.2) or fin.t >= campaign.FIN_WAIT then
			fin.phase, fin.t = 'noir', 0
		end
	elseif fin.phase == 'noir' and fin.t >= campaign.BLACK_TIME and bonus_window.canOpen() then
		screen('radio_6')
		fin.phase = 'radio'
	elseif fin.phase == 'radio' and not intro.isShowing() then
		conclude(owner)
	end
end

-- ===========================================================================
-- Sauvegarde
-- ===========================================================================

local function copy(t)
	local out = {}
	for k, v in pairs(t or {}) do out[k] = v end
	return out
end

--- @return la table à écrire dans la sauvegarde, ou nil
function campaign.capture()
	if not run or run.done then return nil end
	return { survie = survie.capture(), map = run.chapter.map, scene = run.mem.scene, morts = copy(run.mem.etat.morts),
		dites = copy(run.mem.dites), file = copy(run.file), sleepers = run.sleepers,
		bilan = copy(run.mem.bilan), got = copy(run.got), brule = run.burnt or nil, held = run.held, left = run.left, toit = run.roof,
		v = campaign.MAP_VERSION, bitten = run.bite and { x = run.bite.x, y = run.bite.y } or nil }
end

--- Une seule fois par lancement : hook.add empile sans remplacer.
function campaign.install()
	safely('dialogues', preloadDialogues)
	safely('dialogues', steve_sniper.preload)
	safely('dialogues', ambiance.preload)
	safely('dialogues', survie.preload)
	if hooked or not (hook and hook.add) then return false end
	hook.add('saveGame', campaign.SAVE_KEY, function(saveTable)
		local ok, data = pcall(campaign.capture)
		saveTable[campaign.SAVE_KEY] = ok and data or nil
		if not ok then fail('sauvegarde', data) end
	end)
	hooked = true
	return true
end

--- FINISHED_LOAD : la sauvegarde qu'on charge.
function campaign.stash(saveData)
	local data = saveData and saveData[campaign.SAVE_KEY]
	pending = type(data) == 'table' and data or nil
end

--- Retour au menu : la partie suivante repart du début.
function campaign.forget()
	pending, memory = nil, {}
	bosses.morts = {}
end

-- ===========================================================================
-- Partie
-- ===========================================================================

local function plain(key) return (key:gsub('%-keyboard$', '')) end

local function interactKey()
	local ok, key = pcall(function() return keyBinding:getCommandKey(keyBinding.COMMANDS.INTERACT) end)
	return plain(ok and type(key) == 'string' and key or 'e')
end

--- Ce que scripts/sourdine_survie.lua voit de la partie.
local function survivalContext()
	return { scene = scene().id, model = run.view.model, keyName = run.keyName, dites = run.mem.dites, say = say }
end

local function keyPress(key)
	if not run or run.done or not bonus_window.canOpen() or type(key) ~= 'string' then return false end
	local s = scene()
	if run.fin then return plain(key) == run.keyName and touchDoor() end
	local forSteve = mod_keys.matches('sniper', key) or mod_keys.matches('sniperFire', key)
	if (s.porte or s.suit or s.blesse) and forSteve then
		game_ui.notify(tr('ds_sd_vide', 'Steve has no rounds left'))
		return true
	end
	if run.chapter.perchoir and (not s.sniper or not onRoof()) and forSteve then
		game_ui.notify('Steve', tr('ds_sniper_noshot', 'Steve has no shot from here'))
		return true
	end
	if plain(key) ~= run.keyName then return false end
	if run.readable then
		say(run.readable)
		run.readable = nil
		return true
	end
	local px, py = run.owner:getPlayerPos()
	local points = pointsOf(s)
	for i, p in ipairs(px and not s.duree and points or {}) do
		if not run.got[i] and (not s.ordre or i == run.count + 1) and near(px, py, p.x, p.y, campaign.TAKE_RADIUS) then
			-- une serrure du chapitre qui a un badge (la grille du chapitre 3) ne s'ouvre qu'avec
			-- ce badge : celui du soldat, pris au chapitre 2
			if s.serrure and run.chapter.badge and not hasKey(run.chapter.badge) then
				game_ui.notify(tr('ds_sd_badge_requis', 'The gate is locked: the soldier\'s badge opens it'))
				return true
			end
			collect(s, i)
			return true
		end
	end
	return survie.key(px, py, survivalContext())
end

local function start(owner, mapID)
	local chapter, index = campaign.chapter(mapID)
	if not chapter then return false end
	pcall(require, 'localization/sourdine')
	pcall(function()
		translation.addBulk('en', { ds_sd_objective = 'Objective', ds_sd_examine = '%s: examine',
			ds_sd_plan = '{M}: map', ds_sd_reste = 'stay here',
			ds_sd_who_radio = 'Radio', ds_sd_who_soldier = 'Soldier', ds_sd_to_be_continued = 'To be continued' })
		translation.addBulk('fr', { ds_sd_objective = 'Objectif', ds_sd_examine = '%s : examiner',
			ds_sd_plan = '{M} : plan', ds_sd_reste = 'restez ici',
			ds_sd_who_radio = 'Radio', ds_sd_who_soldier = 'Soldat', ds_sd_to_be_continued = 'À suivre' })
	end)
	local zones = require(chapter.zones)
	assert(type(zones) == 'table', 'zones illisibles : ' .. chapter.zones)

	local mem = memory[mapID]
	local saved = pending and pending.map == mapID and pending or nil
	pending = nil
	local loadedSurvie = saved and saved.survie -- suit le monde rechargé, même après une mort
	-- sauvegarde d'un ancien trajet : ses numéros de scène ne veulent plus rien dire
	local outdated = saved and chapter.recette and saved.v ~= campaign.MAP_VERSION
	if outdated then saved = nil end
	local died = mem and mem.mort
	if saved and not died then
		mem = { scene = saved.scene, etat = difficulty.nouvelEtat(), dites = copy(saved.dites), toit = saved.toit }
	end
	mem = mem or { scene = 1, etat = difficulty.nouvelEtat(), dites = {} }
	if saved then
		for id, n in pairs(saved.morts or {}) do mem.etat.morts[id] = math.max(n, mem.etat.morts[id] or 0) end
		if saved.scene ~= mem.scene then saved = nil end -- sauvegarde d'une autre scène
	end
	mem.bilan = mem.bilan or report.new(saved and saved.bilan)
	mem.scene = math.max(1, math.min(#chapter.scenes, mem.scene or 1))
	mem.mort = false
	memory[mapID] = mem

	run = { chapter = chapter, index = index, zones = zones, mem = mem, queue = {}, asleep = {}, owner = owner,
		said = {}, clock = 0,
		view = world_view.new(zones.guide or chapter.grille and safely('grille', require, chapter.grille)), trail = {},
		rng = owner.rng or math.random, world = owner.currentWorldObj, keyName = interactKey() }
	run.attempt = report.attempt(mem.bilan)
	-- Chapitre commencé (menu, enchaînement, reprise sans sauvegarde) : le matériel noté à son
	-- début. Une sauvegarde garde le sien.
	if not saved and not owner.resumed then
		safely('matériel', function()
			if progress.restore(index, getPlayerActor()) and owner.syncEconomyFromGame then
				owner:syncEconomyFromGame()
			end
		end)
	end

	-- Reprise sans sauvegarde de cette scène (monde remis à zéro) : au départ de la scène.
	local from = (zoneOf(scene()).route or {})[1]
	if from and (outdated or mem.scene > 1 and (died and not saved or not owner.resumed)) then
		safely('reprise', function() getPlayerActor():setPos(from.x, from.y) end)
	end

	run.handler = {
		handleKeyPress = function(_, key) return safely('touche', keyPress, key) == true end,
		handleKeyRelease = function() return false end,
	}
	safely('touches', function() inputService:addHandler(run.handler, steve_sniper.INPUT_DEPTH - 1) end)
	-- l'introduction illustrée : au vrai début du chapitre seulement
	if chapter.intro and mem.scene == 1 and not saved and not mem.dites.intro then
		run.intro = campaign.INTRO_PATIENCE
	end
	enter(owner, saved)
	survie.start(mapID, loadedSurvie)
	stepRoof(0)
	owner.sniperSupport = scene().sniper == true and onRoof()
	return true
end

--- Au démarrage du mode global sur une carte de la campagne (controller:startGlobalMode).
function campaign.start(owner, mapID)
	campaign.stop(owner)
	local ok, started = pcall(start, owner, mapID)
	if not ok then
		fail('démarrage', started)
		campaign.stop(owner)
		local chapter = campaign.chapter(mapID)
		if chapter and chapter.recette then
			safely('portes', function() unlockGates(owner, require(chapter.zones)) end)
		end
		return false
	end
	return started
end

local function die(owner)
	run.dead = true
	safely('ambiance', ambiance.stop)
	difficulty.mort(run.mem.etat, scene().id)
	run.mem.mort = true
	run.queue, run.line, run.checkpoint, run.help = {}, nil, nil, nil
	run.mem.left = run.left
	run.view:stop()
	owner.playerDead = true
	bosses.update(owner, 0.01) -- il note la mort et rend l'apparition
	boss.reset(owner)
end

local function step(owner, dt)
	run.seen = love.timer.getTime()
	if run.dead then return end
	if owner:isPlayerDead() then return die(owner) end
	local px, py = owner:getPlayerPos()
	if not px then return end
	if run.intro then
		if bonus_window.canOpen() and intro.show(run.chapter.intro) then
			run.intro, run.mem.dites.intro = nil, true
		else
			run.intro = run.intro - dt
			if run.intro <= 0 then run.intro = nil end
		end
		return -- la partie est arrêtée tant que l'écran est là
	end
	if intro.isShowing() then return end
	safely('consigne', announce)
	attachSubtitle()
	run.view:attach()
	stepLines(dt)
	if run.help then
		run.help.left = run.help.left - dt
		if run.help.left <= 0 then run.help = nil end
	end
	if run.done then
		if not run.line and #run.queue == 0 then
			run.done = run.done - dt
			-- la morsure, montrée une fois Sean et Steve rentrés
			if run.done <= 0 and run.chapter.epilogue and not run.shown then
				if not bonus_window.canOpen() then return end
				run.shown = true
				if intro.show(run.chapter.epilogue) then return end
			end
			if run.done <= 0 then conclude(owner) end
		end
		return
	end
	local s = scene()
	run.clock = run.clock + dt
	if run.fin then return stepEnding(owner, dt) end
	if run.left then run.left = math.max(0, run.left - (owner.features.debug and 0 or dt)) end
	stepRoof(dt)
	owner.sniperSupport = s.sniper == true and onRoof()
	owner.features.infection = s.infection == true and not (owner.sdRemoved or {}).infection
	owner.features.rising = s.rising == true and not (owner.sdRemoved or {}).rising
	safely('portes', stepVerrous, owner, px, py)
	safely('portes', stepShuts, owner, px, py)
	safely('portes', stepKnocks, s, dt)
	stepEffects(owner, s, dt)
	safely('tas', stepPile, owner, s, dt, px, py)
	bosses.update(owner, dt)
	if run.armed then run.elapsed = run.elapsed + dt end
	observe(owner)
	safely('bilan', report.step, run.attempt, owner.zombies, dt, px, py)
	for _, rule in ipairs(s.quand or {}) do
		if condition(owner, rule, px, py) then
			for i = 2, #rule do say(rule[i], rule.vite, rule.encore) end
			if rule.limite then -- « il m'en reste cinq » : que ce soit vrai
				local sniper = steve_sniper.getState()
				if sniper and sniper.orders > rule.limite then sniper.orders = rule.limite end
			end
		end
	end
	stepClue(s, px, py)
	safely('flèche', stepArrow, owner, s, dt, px, py)
	safely('repères', paintWorld, owner, s, px, py)
	safely('survie', survie.update, owner, dt, px, py, survivalContext())
	safely('invites', run.view.hints, run.view)
	stepArrivals(owner, s, dt, px, py)
	stepStages(s, px, py)
	safely('ambiance', ambiance.update, dt, { map = run.chapter.map, scenes = run.chapter.scenes, scene = s.id,
		world = owner.currentWorldObj, zones = run.zones, px = px, py = py, night = owner.features.night,
		say = say, line = run.line and run.line.key, who = run.line and speaker(run.line.key) })
	stepCheckpoint(owner, dt, px, py)
	if stepGoal(owner, s, dt, px, py) or stepStuck(s, dt, px, py) then
		if s.finale then
			startEnding(owner, s, px, py)
		else
			succeed(owner)
		end
	end
end

--- À chaque image, après boss.update. Une panne coupe la campagne, jamais le jeu.
function campaign.update(owner, dt)
	if not run or not dt or dt <= 0 or run.failed then return end
	if run.world ~= owner.currentWorldObj then return campaign.stop(owner) end
	local ok, err = pcall(step, owner, dt)
	if not ok then
		fail('mise à jour', err)
		-- la scène est gardée : le rechargement la relance
		if run then
			run.failed = true
			safely('portes', unlockGates, owner, run.zones)
		end
		owner.sniperSupport = nil
	end
end

--- Changement de carte, fin de partie. Idempotent ; la mémoire des scènes reste.
function campaign.stop(owner)
	local old = run
	run = nil
	safely('survie', survie.stop)
	if owner then
		owner.sniperSupport, owner.sniperFrom, owner.sniperPerch, owner.sniperBody = nil, nil, nil, nil
		owner.sniperRail, owner.sdCalm = nil, nil
		owner.sniperWindow, owner.sniperCover, owner.sniperRoofs = nil, nil, nil
		owner.infectionBrake, owner.turretGift = nil, nil
		if old and old.sheltering then owner.sheltered = nil end
	end
	safely('boss', bosses.arreter, owner)
	safely('ambiance', ambiance.stop)
	if not old then return end
	if old.report then safely('bilan', old.report.close, old.report) end
	safely('lumière', darkness.setClarity, 0)
	safely('repères', old.view.stop, old.view)
	if old.arrow then safely('flèche', old.arrow.sync, old.arrow, false) end
	if old.handler then safely('touches', function() inputService:removeHandler(old.handler) end) end
	if owner and owner.director and owner.director.inerte then owner.director = nil end
end

function campaign.getRun() return run end

--- Numéro de la scène en cours (scripts/floors.lua : passages ouverts une fois passée).
function campaign.sceneIndex() return run and run.mem.scene or 0 end

return campaign
