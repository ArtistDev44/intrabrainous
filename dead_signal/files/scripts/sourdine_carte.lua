-- DEAD SIGNAL — jouer une carte du jeu, retouchée au chargement, SANS la copier dans le mod.
--
-- MODE D'EMPLOI (un chapitre n'a besoin de rien d'autre que ce bloc)
--
-- 1. Écrire la recette : files/scripts/sourdine_recette_<nom>.lua, qui rend une table de
--    DONNÉES seulement (ni fonction ni require : l'outil Python la relit telle quelle).
--    Exemple complet : sourdine_recette_essai.lua.
--
--      return {
--        source = 'iv2_map12',                          -- carte du jeu (maps/<source>.gdsmap)
--        -- ou un chemin complet contenant un slash, lu tel quel + .gdsmap (ex. une carte de DLC) :
--        source = 'dlc/iv1_campaign_remaster/assets/maps/iv1_5',
--        taille = { 260, 240 }, decalage = { 0, 0 },    -- facultatif : agrandir ; où tombe l'ancien (0,0)
--        fond_lumiere = 0,                              -- ciel des cases ajoutées (0 noir, ~50000 dehors)
--        etapes = { ... },                              -- appliquées DANS L'ORDRE
--        points = { nom = { x, y } },                   -- repères pour le chapitre, en cases
--        routes = { { 'nom', { x, y }, { x, y } } },    -- contrôlées hors jeu, corps de 16 px de rayon
--      }
--
--    Unités : cases de 16 px comptées depuis 0, comme render_map.py et les maquettes.
--    Rectangle = { x0, y0, x1, y1 }, x1 et y1 EXCLUS. Les coordonnées des étapes, points et
--    routes sont celles de la carte FINALE (après décalage).
--
--    Étapes :
--      { 'vider', ennemis = true, objectifs = true, declencheurs = true }
--            ennemis      : tous les PNJ et les npc_spawn ;
--            objectifs    : cinématiques, scènes, objectifs, dialogues, zones de sortie ;
--            declencheurs : tous les *_trigger et les zones de police (house_polygon_area).
--      { 'greffer', 'iv2_hideout', boite, { x, y }, sons = false, sauf = { 'classe' } }
--            la source peut aussi être 'sourdine_recette_N' (carte d'une autre recette, déjà
--            retouchée) ou 'sourdine_brique_*' (données du mod au format d'une carte).
--            le rectangle `boite` de l'autre carte REMPLACE ce qui est en (x, y) : sols, murs,
--            toits, grille sonore, lumière cuite, objets (lampes, interrupteurs, portes,
--            conduits, câbles), identifiants renumérotés. Jamais les PNJ, déclencheurs,
--            points d'apparition, cartes d'accès ; les sons seulement avec sons = true.
--            Les portes greffées sont déverrouillées.
--      { 'sol', rect, tuile }   { 'mur', rect, tuile }   { 'toit', rect, tuile }
--            numéros de _reference/registre.json ; 0 efface (mur 0 = percer).
--      { 'lumiere', rect, valeur }               lumière du ciel uniforme (0 à ~52000)
--      { 'porte', x, y, sens = 'h'|'v', quad = 'Door_wood_1', verrou = false, cle = nil, ouvre = 90 }
--            porte de 3 cases centrée sur la case (x, y) ; perce le mur. 'h' = mur horizontal.
--      { 'objet', classe = 'map_obstacle', quad = '...', x, y, angle = 0, w = , h = , de = 'iv2_mapNN' }
--            x, y = CENTRE en cases, angle en degrés. Copie le premier objet de même classe et
--            quad (de la carte en cours, ou de `de`) ; sinon le premier de la classe. w, h en
--            pixels : obligatoires si le modèle n'en a pas (map_decor, map_decal) ; w = 0, h = 0
--            sont acceptés (0 est vrai en Lua) et posent l'objet exactement en (x*16, y*16).
--            depth facultatif. id = 'position_marker_u_1' : identifiant IMPOSÉ (le compteur de
--            la classe et la numérotation automatique suivent, une collision est refusée) ;
--            sans id, numérotation automatique comme avant.
--      { 'retirer', rect, classes = { 'map_decor' } }   objets (et PNJ) dont le centre est dans
--            rect ; sans `classes` : tout sauf player_spawn. Les références suivent (la poignée
--            d'une porte de garage retirée part avec elle).
--      { 'verrou', rect, true|false }            verrouille ou déverrouille les portes dont le centre
--            est dans rect (celles à carte d'accès ne changent pas).
--      { 'depart', x, y, angle = 0 }             déplace le point de départ du joueur
--
-- 2. Vérifier hors jeu (routes, image) :
--      python3 dead_signal/tools/map_sourdine/recette.py <nom> --image /tmp/x.png
--
-- 3. Brancher le chapitre (dans main.lua, à la place de maps:registerModMap) :
--      local carte = require('scripts/sourdine_carte')
--      carte.enregistrer('sourdine_recette_1', 'sourdine_1', {   -- recette, id de la carte
--          name = _T('sourdine_1_NAME', 'The Supplies'), description = ..., -- champs de maps/sourdine_1.lua
--          preventAchievements = true, showScoreboard = false,
--      })
--    L'id est le nôtre : les fonctions que maps.lua attache à la carte d'origine (police,
--    confiance, scripts de mission, carte suivante) ne s'appliquent donc pas.
--    Dans le script du chapitre : carte.points('sourdine_recette_1').nom -> { x = px, y = px }.
--    Ennemis, objectifs et déclencheurs restent posés par le script du chapitre.
--
-- Pourquoi ça marche : maps:readMap appelle readMapFile de l'entrée, au lancement comme à la
-- reprise d'une sauvegarde ; on rend la table retouchée ET sa forme bitser (sourdine_bitser.lua), que les
-- fils du pathfinding relisent. Le résultat est déterministe (les sauvegardes désignent les
-- objets par SMI) : changer une recette invalide les sauvegardes faites avec l'ancienne.
-- L'équivalent Python (tools/map_sourdine/recette.py) doit rester identique : un test compare.

local carte = {}
local floor, max, sub = math.floor, math.max, string.sub

-- ================================ petits outils ================================

local function copie(v, memo)
	if type(v) ~= 'table' then return v end
	memo = memo or {}
	if memo[v] then return memo[v] end
	local r = {}
	memo[v] = r
	for k, x in pairs(v) do r[k] = copie(x, memo) end
	return r
end

--- Case (depuis 0) d'un indice de la grille du jeu : indice = y * (W + 1) + x, x et y depuis 1.
local function case(i, W)
	local x = i % (W + 1)
	return x - 1, (i - x) / (W + 1) - 1
end

local function indice(x, y, W) return (y + 1) * (W + 1) + x + 1 end

local function dans(r, x, y) return x >= r[1] and x < r[3] and y >= r[2] and y < r[4] end

local function porte(classe) return classe:find('door', 1, true) and not classe:find('garage', 1, true) end

--- Point (px) qui décide si un objet est « dans » un rectangle.
local function centre(classe, d)
	if porte(classe) then return d.x, d.y end
	if d.radius and d.castColor then return d.x + d.radius, d.y + d.radius end
	return d.x + (d.w or 0) / 2, d.y + (d.h or 0) / 2
end

local function objetDans(r, classe, d)
	local x, y = centre(classe, d)
	return dans(r, x / 16, y / 16)
end

--- La lumière d'un objet : la sienne (omni_light_caster) ou celle qu'il porte (lampes, feux).
local function lumiereDe(d)
	local l = d.lightData
	if type(l) ~= 'table' then return nil end
	if l.castColor then return l end
	if d.castColor then return d end
	return nil
end

--- Lumière cuite : triplets (texel, valeur, x) ; texel de 4 px = tx * (H * 4) + ty + 1.
--- Ajoute à `out` les texels de `t` (carte de hauteur H) déplacés de (dx, dy) cases.
--- garde(x, y) reçoit la case D'ORIGINE.
local function texels(t, H, out, nW, nH, dx, dy, garde)
	local th, nth, ntw, n = H * 4, nH * 4, nW * 4, #out
	for k = 1, #t, 3 do
		local i = t[k] - 1
		local ty = i % th
		local tx = (i - ty) / th
		if not garde or garde(floor(tx / 4), floor(ty / 4)) then
			local a, b = tx + dx * 4, ty + dy * 4
			if a >= 0 and a < ntw and b >= 0 and b < nth then
				out[n + 1], out[n + 2], out[n + 3] = a * nth + b + 1, t[k + 1], t[k + 2]
				n = n + 3
			end
		end
	end
	return out
end

local function poserLumiere(l, triplets)
	l.lightData = triplets
	if l.lightDataLength then l.lightDataLength = #triplets / 3 end
end

local CHAMPS_X = { 'x', 'initX', 'startX' }
local CHAMPS_Y = { 'y', 'initY', 'startY' }

local function glisser(t, champs, d)
	for _, k in ipairs(champs) do
		if type(t[k]) == 'number' then t[k] = t[k] + d end
	end
end

--- Déplace un objet de (dx, dy) cases ; sa lumière suit, rognée à la nouvelle carte.
local function deplacer(d, dx, dy, H, nW, nH)
	glisser(d, CHAMPS_X, dx * 16)
	glisser(d, CHAMPS_Y, dy * 16)
	if d.polyPoints then
		for _, p in ipairs(d.polyPoints) do p[1], p[2] = p[1] + dx * 16, p[2] + dy * 16 end
	end
	if d.destPos then
		glisser(d.destPos, { 'x', 'curX' }, dx)
		glisser(d.destPos, { 'y', 'curY' }, dy)
	end
	local l = lumiereDe(d)
	if l then
		if l ~= d then
			glisser(l, CHAMPS_X, dx * 16)
			glisser(l, CHAMPS_Y, dy * 16)
		end
		poserLumiere(l, texels(l.lightData, H, {}, nW, nH, dx, dy))
	end
end

-- ================================ l'état en cours ================================

local COUCHES = { 'tiles', 'walls', 'roofs' }

--- Une couche [{indice, valeur}] en table indice -> valeur.
local function couche(liste)
	local t = {}
	for _, e in ipairs(liste or {}) do t[e[1]] = e[2] end -- un 0 écrit compte : sans entrée, c'est baseTileType
	return t
end

local function enListe(t, W, H)
	local r = {}
	for i = 1, indice(W - 1, H - 1, W) do
		if t[i] then r[#r + 1] = { i, t[i] } end
	end
	return r
end

local function groupe(liste, classe)
	for _, g in ipairs(liste) do
		if g.class == classe then return g end
	end
	local g = { class = classe, data = {} }
	liste[#liste + 1] = g
	return g
end

--- Retire des listes groupées tout ce que `jeter(classe, d)` désigne ; les groupes vidés partent.
local function filtrer(liste, jeter)
	local r = {}
	for _, g in ipairs(liste or {}) do
		local data = {}
		for _, d in ipairs(g.data) do
			if not jeter(g.class, d) then data[#data + 1] = d end
		end
		if #data > 0 then r[#r + 1] = { class = g.class, data = data } end
	end
	return r
end

local function chaqueObjet(m, f)
	for _, nom in ipairs({ 'objects', 'npcs', 'envLightObstructors' }) do
		for _, g in ipairs(m[nom] or {}) do
			for _, d in ipairs(g.data) do f(g.class, d, nom) end
		end
	end
end

--- Agrandit la carte et la décale de (dx, dy) cases.
local function cadrer(etat, nW, nH, dx, dy, fond)
	local m, W, H = etat.m, etat.m.width, etat.m.height
	assert(dx >= 0 and dy >= 0 and nW >= W + dx and nH >= H + dy, 'sourdine_carte : on ne sait qu\'agrandir')
	if nW == W and nH == H and dx == 0 and dy == 0 then return end
	local function reindexer(i)
		local x, y = case(i, W)
		return indice(x + dx, y + dy, nW)
	end
	for _, nom in ipairs(COUCHES) do
		local r = {}
		for i, v in pairs(etat[nom]) do r[reindexer(i)] = v end
		etat[nom] = r
	end

	local son, ancien, n = {}, m.soundEffectGrid, nW * nH - 1
	for i = 1, n do son[2 * i - 1], son[2 * i] = ancien[2 * (W + 2) - 1], ancien[2 * (W + 2)] end
	for i = 1, #ancien / 2 do
		local x, y = case(i, W)
		if x >= 0 and y >= 0 then
			local j = indice(x + dx, y + dy, nW)
			if j <= n then son[2 * j - 1], son[2 * j] = ancien[2 * i - 1], ancien[2 * i] end
		end
	end
	m.soundEffectGrid = son

	local ciel = texels(m.envLight.lightData, H, {}, nW, nH, dx, dy)
	if fond ~= 0 then
		local k = #ciel
		for tx = 0, nW * 4 - 1 do
			for ty = 0, nH * 4 - 1 do
				local x, y = tx / 4 - dx, ty / 4 - dy
				if x < 0 or x >= W or y < 0 or y >= H then
					ciel[k + 1], ciel[k + 2], ciel[k + 3] = tx * nH * 4 + ty + 1, fond, 0
					k = k + 3
				end
			end
		end
	end
	poserLumiere(m.envLight, ciel)

	chaqueObjet(m, function(classe, d)
		deplacer(d, dx, dy, H, nW, nH)
		if d.waterable then
			for k, i in ipairs(d.waterable) do d.waterable[k] = reindexer(i) end
		end
	end)
	for _, nom in ipairs({ 'idlePatrolController', 'alertPatrolController' }) do
		for _, route in ipairs(m[nom] and m[nom].routes or {}) do
			for _, p in ipairs(route.indexes or {}) do p.index = reindexer(p.index) end
			for _, chemin in ipairs(route.paths or {}) do
				for k, i in ipairs(chemin) do chemin[k] = reindexer(i) end
			end
		end
	end
	for _, route in ipairs(m.vents and m.vents.routes or {}) do
		for k, i in ipairs(route.indexes) do route.indexes[k] = reindexer(i) end
	end
	for _, maille in ipairs(m.wires and m.wires.meshes or {}) do
		for _, fil in ipairs(maille.wires) do
			for _, p in ipairs(fil.points) do p[1], p[2] = p[1] + dx * 16, p[2] + dy * 16 end
		end
	end
	if m.camera and m.camera.x then m.camera.x, m.camera.y = m.camera.x + dx * 16, m.camera.y + dy * 16 end
	local function positions(t, vus)
		if type(t) ~= 'table' or vus[t] then return end
		vus[t] = true
		for k, v in pairs(t) do
			if k == 'pos' and type(v) == 'table' and type(v[1]) == 'number' then
				v[1], v[2] = v[1] + dx * 16, v[2] + dy * 16
			else
				positions(v, vus)
			end
		end
	end
	positions(m.cutscenes, {})
	m.width, m.height = nW, nH
end

-- ================================ identifiants ================================

local function suffixe(id) return tonumber(id:match('_(%d+)$') or '') or 0 end

--- Numéro suivant pour un objet de cette classe (compteur du jeu et identifiants présents).
local function numeroter(etat, classe)
	local m = etat.m
	if not etat.suivant[classe] then
		local n = m.objectIDCounter[classe] or 0
		chaqueObjet(m, function(c, d)
			if c == classe and d.id then n = max(n, suffixe(d.id)) end
		end)
		etat.suivant[classe] = n
	end
	local n = etat.suivant[classe] + 1
	etat.suivant[classe] = n
	etat.smi = etat.smi + 1
	local obstructeur = classe == 'roof_obstructor'
	if not obstructeur then m.objectIDCounter[classe] = n end
	return classe .. (obstructeur and '_runtime_' or '_u_') .. n, etat.smi
end

--- Remplace dans `t` les identifiants recopiés ; ceux de la source laissés derrière disparaissent.
local function referencer(t, neufs, connus)
	local listes = {}
	for k, v in pairs(t) do
		if type(v) == 'table' then
			referencer(v, neufs, connus)
		elseif type(v) == 'string' and k ~= 'id' then
			if neufs[v] then
				t[k] = neufs[v]
			elseif connus[v] then
				if type(k) == 'number' then listes[#listes + 1] = k
				elseif k == 'lastOpener' then t[k] = ''
				else t[k] = nil end
			end
		elseif type(v) == 'string' and sub(v, -11) == '_omni_light' and neufs[sub(v, 1, -12)] then
			t[k] = neufs[sub(v, 1, -12)] .. '_omni_light'
		end
	end
	table.sort(listes)
	for i = #listes, 1, -1 do table.remove(t, listes[i]) end
end

--- Enlève objets et PNJ désignés par `jeter`, puis toute référence à eux : une poignée sans
--- sa porte part avec elle, un interrupteur oublie ses lampes.
local function enlever(m, jeter)
	local jetes = {}
	local function noter(classe, d)
		if not jeter(classe, d) then return false end
		if d.id then jetes[d.id] = true end
		return true
	end
	m.objects = filtrer(m.objects, noter)
	m.npcs = filtrer(m.npcs, noter)
	m.objects = filtrer(m.objects, function(_, d) return d.interactObjectID and jetes[d.interactObjectID] and true end)
	chaqueObjet(m, function(_, d) referencer(d, {}, jetes) end)
end

-- ================================ les étapes ================================

local ETAPES = {}

local OBJECTIFS = { extraction_area = true, extraction_area_npc = true, cutscene_activator = true, objective = true,
	cutscene_trigger = true, scene_trigger = true, dialogue_trigger = true } -- sans leur texte, ils plantent

ETAPES.vider = function(etat, e)
	local m = etat.m
	if e.ennemis then m.npcs = {} end
	if e.objectifs then
		m.cutscenes, m.scenes, m.objectiveData, m.dialogueData, m.talkTextData = {}, {}, {}, {}, {}
	end
	m.objects = filtrer(m.objects, function(classe)
		if e.ennemis and classe == 'npc_spawn' then return true end
		if e.objectifs and OBJECTIFS[classe] then return true end
		return e.declencheurs and (classe:find('trigger', 1, true) or classe == 'house_polygon_area') and true
	end)
end

ETAPES.retirer = function(etat, e)
	local r, seulement = e[2], nil
	if e.classes then
		seulement = {}
		for _, c in ipairs(e.classes) do seulement[c] = true end
	end
	local function jeter(classe, d)
		if seulement then
			if not seulement[classe] then return false end
		elseif classe == 'player_spawn' then
			return false
		end
		return objetDans(r, classe, d)
	end
	enlever(etat.m, jeter)
end

local function peindre(nom)
	return function(etat, e)
		local r, v, t, m = e[2], e[3], etat[nom], etat.m
		for y = max(0, r[2]), math.min(m.height, r[4]) - 1 do
			for x = max(0, r[1]), math.min(m.width, r[3]) - 1 do
				t[indice(x, y, m.width)] = v ~= 0 and v or nil
			end
		end
	end
end

ETAPES.sol, ETAPES.mur, ETAPES.toit = peindre('tiles'), peindre('walls'), peindre('roofs')

-- { 'ceindre', rect, tuile } : un mur partout où un sol touche le vide (les morceaux découpés)
ETAPES.ceindre = function(etat, e)
	local r, v, m = e[2], e[3], etat.m
	for y = max(0, r[2]), math.min(m.height, r[4]) - 1 do
		for x = max(0, r[1]), math.min(m.width, r[3]) - 1 do
			local i = indice(x, y, m.width)
			if (etat.tiles[i] or 0) == 0 and (etat.walls[i] or 0) == 0 then
				for dy = -1, 1 do
					for dx = -1, 1 do
						local X, Y = x + dx, y + dy
						if X >= 0 and Y >= 0 and X < m.width and Y < m.height
							and (etat.tiles[indice(X, Y, m.width)] or 0) ~= 0 then etat.walls[i] = v end
					end
				end
			end
		end
	end
end

ETAPES.lumiere = function(etat, e)
	local r, v, m = e[2], e[3], etat.m
	local th = m.height * 4
	local x0, y0 = max(0, r[1]), max(0, r[2])
	local x1, y1 = math.min(m.width, r[3]), math.min(m.height, r[4])
	local rect = { x0, y0, x1, y1 }
	local ciel = texels(m.envLight.lightData, m.height, {}, m.width, m.height, 0, 0, function(x, y)
		return not dans(rect, x, y)
	end)
	if v ~= 0 then
		local k = #ciel
		for tx = x0 * 4, x1 * 4 - 1 do
			for ty = y0 * 4, y1 * 4 - 1 do
				ciel[k + 1], ciel[k + 2], ciel[k + 3] = tx * th + ty + 1, v, 0
				k = k + 3
			end
		end
	end
	poserLumiere(m.envLight, ciel)
end

ETAPES.porte = function(etat, e)
	local m, x, y = etat.m, e[2], e[3]
	local horizontale = (e.sens or 'h') == 'h'
	for k = -1, 1 do
		etat.walls[indice(horizontale and x + k or x, horizontale and y or y + k, m.width)] = nil
	end
	local classe = e.cle and 'keycard_door' or 'door'
	local a = horizontale and 0 or -90
	local px, py = x * 16 + 8, y * 16 + 8
	local id, smi = numeroter(etat, classe)
	local d = {
		id = id, SMI = smi, z = 0, angle = a * math.pi / 180, bashes = 0, closedRotation = a,
		openRotation = a + (e.ouvre or 90), depth = 30, doorHealth = 250, initX = px, initY = py, x = px, y = py,
		key = e.cle or '', lastOpener = '', lockBroken = false, lockHealth = 100, moveSpeed = 360,
		opened = false, quad = e.quad or 'Door_wood_1', targetRotation = 0,
		unbreakableWhenLocked = e.cle and true or false, virtualHeight = 300, inUse = false,
	}
	if not e.cle then d.locked = e.verrou and true or false end -- absent des portes à carte du jeu
	local g = groupe(m.objects, classe)
	g.data[#g.data + 1] = d
end

ETAPES.verrou = function(etat, e)
	local r = e[2]
	chaqueObjet(etat.m, function(classe, d)
		if classe == 'door' and objetDans(r, classe, d) then
			d.locked = e[3] and true or false
			-- condamnée : ni coup de pied, ni balle dans la serrure, ni crochetage
			if e[3] then d.unbreakableWhenLocked, d.noLockpicking = true, true end
		end
	end)
end

ETAPES.depart = function(etat, e)
	for _, g in ipairs(etat.m.objects) do
		if g.class == 'player_spawn' then
			local d = g.data[1]
			d.x, d.y = e[2] * 16, e[3] * 16
			if e.angle then d.startAngle = e.angle end
			return
		end
	end
	error('sourdine_carte : la carte n\'a pas de point de départ')
end

ETAPES.objet = function(etat, e)
	local m, classe = etat.m, e.classe
	local source = e.de and etat.lire(e.de) or m
	local modele, voisin
	for _, g in ipairs(source.objects) do
		if g.class == classe then
			for _, d in ipairs(g.data) do
				voisin = voisin or d
				if d.quad == e.quad then modele = d break end
			end
		end
		if modele then break end
	end
	modele = modele or voisin
	assert(modele, 'sourdine_carte : aucun modèle de classe ' .. tostring(classe))
	local d = copie(modele)
	local w, h = e.w or d.w, e.h or d.h
	assert(w and h, 'sourdine_carte : w et h obligatoires pour ' .. tostring(e.quad))
	if d.w then d.w, d.h = w, h end
	local x, y = e.x or e[2], e.y or e[3]
	local px, py = x * 16 - w / 2, y * 16 - h / 2
	local dx, dy = floor((px - d.x) / 16), floor((py - d.y) / 16)
	deplacer(d, dx, dy, source.height, m.width, m.height) -- la lumière suit, à la case près
	d.x, d.y = px, py
	d.quad = e.quad or d.quad
	d.angle = (e.angle or 0) * math.pi / 180
	d.depth = e.depth or d.depth
	d.interactionObject, d.lamps = nil, nil
	local id, smi
	if e.id ~= nil then
		-- identifiant imposé (ex. position_marker_u_1..N sans trou, lus par collectSpawnPoints) :
		-- collision refusée, compteur de la classe et numérotation automatique alignés dessus
		chaqueObjet(m, function(_, o)
			assert(o.id ~= e.id, 'sourdine_carte : identifiant déjà pris : ' .. tostring(e.id))
		end)
		if not etat.suivant[classe] then
			local n = m.objectIDCounter[classe] or 0
			chaqueObjet(m, function(c, o)
				if c == classe and o.id then n = max(n, suffixe(o.id)) end
			end)
			etat.suivant[classe] = n
		end
		local n = suffixe(e.id)
		if n > etat.suivant[classe] then etat.suivant[classe] = n end
		if classe ~= 'roof_obstructor' and n > (m.objectIDCounter[classe] or 0) then
			m.objectIDCounter[classe] = n
		end
		etat.smi = etat.smi + 1
		id, smi = e.id, etat.smi
	else
		id, smi = numeroter(etat, classe)
	end
	d.id, d.SMI = id, smi
	local l = lumiereDe(d)
	if l and l ~= d then l.id, l.interactionObject = id .. '_omni_light', nil end
	local g = groupe(m.objects, classe)
	g.data[#g.data + 1] = d
end

local EXCLUS = { player_spawn = true, npc_spawn = true, objective = true, keycard = true, keycard_pickup = true,
	cutscene_activator = true, position_marker = true, extraction_area = true, extraction_area_npc = true,
	house_polygon_area = true }

ETAPES.greffer = function(etat, e)
	local m = etat.m
	local src = etat.lire(e[2])
	local b, ox, oy = e[3], e[4][1], e[4][2]
	local dx, dy = ox - b[1], oy - b[2]
	local r = { ox, oy, ox + b[3] - b[1], oy + b[4] - b[2] }
	assert(b[1] >= 0 and b[2] >= 0 and b[3] <= src.width and b[4] <= src.height, 'sourdine_carte : boîte hors de ' .. e[2])
	assert(r[1] >= 0 and r[2] >= 0 and r[3] <= m.width and r[4] <= m.height, 'sourdine_carte : greffe hors de la carte')
	local W, H, sW = m.width, m.height, src.width

	-- cases
	for _, nom in ipairs(COUCHES) do
		local t = etat[nom]
		for y = r[2], r[4] - 1 do
			for x = r[1], r[3] - 1 do t[indice(x, y, W)] = nil end
		end
		for _, c in ipairs(src[nom] or {}) do
			local x, y = case(c[1], sW)
			if dans(b, x, y) then t[indice(x + dx, y + dy, W)] = c[2] end
		end
	end
	local son, autre = m.soundEffectGrid, src.soundEffectGrid
	for y = b[2], b[4] - 1 do
		for x = b[1], b[3] - 1 do
			local i, j = indice(x, y, sW), indice(x + dx, y + dy, W)
			if 2 * i <= #autre and 2 * j <= #son then son[2 * j - 1], son[2 * j] = autre[2 * i - 1], autre[2 * i] end
		end
	end
	local ciel = texels(m.envLight.lightData, H, {}, W, H, 0, 0, function(x, y) return not dans(r, x, y) end)
	texels(src.envLight.lightData, src.height, ciel, W, H, dx, dy, function(x, y) return dans(b, x, y) end)
	poserLumiere(m.envLight, ciel)

	-- ce que la greffe remplace
	local function dedans(classe, d) return classe ~= 'player_spawn' and objetDans(r, classe, d) end
	enlever(m, dedans)
	m.envLightObstructors = filtrer(m.envLightObstructors, function(_, d)
		return d.x >= r[1] * 16 and d.y >= r[2] * 16 and d.x + d.w <= r[3] * 16 and d.y + d.h <= r[4] * 16
	end)

	-- ce qu'elle apporte
	local sauf = {}
	for _, c in ipairs(e.sauf or {}) do sauf[c] = true end
	local connus, neufs, copies = {}, {}, {}
	chaqueObjet(src, function(_, d)
		if d.id then connus[d.id] = true end
	end)
	for _, g in ipairs(src.objects) do
		local classe = g.class
		local exclu = EXCLUS[classe] or sauf[classe] or classe:find('trigger', 1, true)
			or (not e.sons and classe:find('sound', 1, true) and classe ~= 'invisible_wall_sightblock')
		if not exclu then
			local nouvelle = classe == 'hideout_door' and 'door' or classe
			for _, d in ipairs(g.data) do
				if objetDans(b, classe, d) then
					local c = copie(d)
					local id, smi = numeroter(etat, nouvelle)
					neufs[d.id], c.id, c.SMI = id, id, smi
					if porte(classe) then c.locked = false end
					copies[#copies + 1] = { nouvelle, c }
				end
			end
		end
	end
	for _, g in ipairs(src.envLightObstructors or {}) do
		for _, d in ipairs(g.data) do
			local x0, y0 = max(d.x, b[1] * 16), max(d.y, b[2] * 16)
			local x1, y1 = math.min(d.x + d.w, b[3] * 16), math.min(d.y + d.h, b[4] * 16)
			if x1 > x0 and y1 > y0 then
				local c = copie(d)
				c.id, c.SMI = numeroter(etat, g.class)
				c.x, c.y, c.w, c.h = x0 + dx * 16, y0 + dy * 16, x1 - x0, y1 - y0
				m.envLightObstructors = m.envLightObstructors or {}
				local dest = groupe(m.envLightObstructors, g.class)
				dest.data[#dest.data + 1] = c
			end
		end
	end

	-- conduits : seuls ceux entièrement dans la boîte
	local conduits = {}
	for n, route in ipairs(src.vents and src.vents.routes or {}) do
		local indexes, entier = {}, true
		for k, i in ipairs(route.indexes) do
			local x, y = case(i, sW)
			entier = entier and dans(b, x, y)
			indexes[k] = indice(x + dx, y + dy, W)
		end
		if entier then
			m.vents = m.vents or {}
			m.vents.routes = m.vents.routes or {}
			local c = copie(route)
			c.indexes = indexes
			local numero = #m.vents.routes + 1
			if c.index then c.index = numero end
			m.vents.routes[numero] = c
			m.vents.routeCount = numero
			conduits[n] = numero
		end
	end

	for _, paire in ipairs(copies) do
		local classe, c = paire[1], paire[2]
		deplacer(c, dx, dy, src.height, W, H)
		if c.waterable then
			local r2 = {}
			for _, i in ipairs(c.waterable) do
				local x, y = case(i, sW)
				if dans(b, x, y) then r2[#r2 + 1] = indice(x + dx, y + dy, W) end
			end
			c.waterable = r2
		end
		if c.ventShaft then c.ventShaft = conduits[c.ventShaft] end
		referencer(c, neufs, connus)
		-- un conduit coupé par la boîte laisserait une entrée sans issue
		if not (classe == 'vent_entry' and not c.ventShaft) then
			local dest = groupe(m.objects, classe)
			dest.data[#dest.data + 1] = c
		end
	end

	-- câbles décoratifs entièrement dans la boîte
	for _, maille in ipairs(src.wires and src.wires.meshes or {}) do
		local fils = {}
		for _, fil in ipairs(maille.wires) do
			local entier = true
			for _, p in ipairs(fil.points) do entier = entier and dans(b, p[1] / 16, p[2] / 16) end
			if entier then
				local c = copie(fil)
				for _, p in ipairs(c.points) do p[1], p[2] = p[1] + dx * 16, p[2] + dy * 16 end
				fils[#fils + 1] = c
			end
		end
		if #fils > 0 then
			local c = {}
			for k, v in pairs(maille) do c[k] = v end
			c.wires = fils
			m.wires = m.wires or {}
			m.wires.meshes = m.wires.meshes or {}
			m.wires.meshes[#m.wires.meshes + 1] = c
		end
	end
end

-- ================================ la recette ================================

local DOSSIER_MOD = 'scripts/' -- à part : le contrôle d'isolation lit les require('…') tels quels

--- La recette appliquée. `lire(nom)` rend une table NEUVE de la carte du jeu `nom`.
function carte.transformer(recette, lire)
	-- une source peut aussi être à nous : une recette déjà appliquée (les rues du chapitre 1 retraversées)
	-- ou une brique du mod en données (scripts/sourdine_brique_*.lua : le métro)
	local jeu = lire
	lire = function(nom)
		if nom:find('^sourdine_recette_') then return carte.transformer(require(DOSSIER_MOD .. nom), jeu) end
		if nom:find('^sourdine_brique_') then return copie(require(DOSSIER_MOD .. nom)) end
		return jeu(nom)
	end
	local m = lire(recette.source)
	local etat = { m = m, lire = lire, suivant = {} }
	for _, nom in ipairs(COUCHES) do etat[nom] = couche(m[nom]) end
	m.objectIDCounter = m.objectIDCounter or {}
	local smi = m.savedMapIndex or 0
	chaqueObjet(m, function(_, d) smi = max(smi, d.SMI or 0) end)
	etat.smi = smi
	local taille, decalage = recette.taille or { m.width, m.height }, recette.decalage or { 0, 0 }
	cadrer(etat, taille[1], taille[2], decalage[1], decalage[2], recette.fond_lumiere or 0)
	for n, e in ipairs(recette.etapes or {}) do
		local faire = ETAPES[e[1]]
		assert(faire, 'sourdine_carte : étape ' .. n .. ' inconnue : ' .. tostring(e[1]))
		faire(etat, e)
	end
	for _, nom in ipairs(COUCHES) do m[nom] = enListe(etat[nom], m.width, m.height) end
	m.savedMapIndex = etat.smi + 1
	return m
end

-- ================================ en jeu ================================

local function lireJeu(nom)
	local chemin
	if nom:find('/', 1, true) then
		-- chemin complet (ex. dlc/iv1_campaign_remaster/assets/maps/iv1_5, carte de DLC) :
		-- lu tel quel, avec .gdsmap ajouté — game.readMap passe le chemin à love.filesystem.read
		chemin = nom .. '.gdsmap'
	else
		assert(nom:match('^[%w_]+$'), 'sourdine_carte : nom de carte ' .. nom)
		chemin = 'maps/' .. nom .. '.gdsmap'
	end
	-- Crashlog 2026-12-27 20-36-31 : game.readMap (game.lua:442) passe le
	-- résultat de love.filesystem.read directement à love.data.decompress ;
	-- fichier absent → « bad argument #3 to 'decompress' (string expected, got
	-- nil) » qui tue le chargement sans nommer le fichier. On vérifie d'abord
	-- (game.getMapExists lit dans l'environnement jeu, comme le read qui suit)
	-- et on lève une erreur qui nomme la carte source fautive.
	if game.getMapExists and not game.getMapExists(chemin) then
		error(('sourdine_carte : carte source introuvable : %s'):format(chemin), 2)
	end
	local t = game.readMap(chemin)
	return t
end

-- recette -> { table, forme sérialisée } : une reprise après la mort ne refait pas le travail
local faites = {}
local bitser_ecrire = require('scripts/sourdine_bitser')

local DOSSIER = 'scripts/' -- à part : le contrôle d'isolation lit les require('…') tels quels
local function recetteDe(nom) return type(nom) == 'table' and nom or require(DOSSIER .. nom) end

--- Comme game.readMap : la table de la carte et sa forme sérialisée. Une table neuve à chaque appel.
function carte.lire(nom)
	local f = faites[nom]
	if not f then
		local m = carte.transformer(recetteDe(nom), lireJeu)
		f = { m, bitser_ecrire.dumps(m) }
		faites[nom] = f
	end
	return copie(f[1]), f[2]
end

--- Déclare la carte `id` : le jeu la charge comme une autre, la recette s'applique à la lecture.
--- `champs` : ceux d'un descripteur de maps/*.lua (name, description, showScoreboard...).
function carte.enregistrer(recette, id, champs)
	local data = {}
	for k, v in pairs(champs or {}) do data[k] = v end
	data.id, data.path = id, 'maps/' .. id
	data.readMapFile = function() return carte.lire(recette) end
	maps:registerNew(data, true)
	return data
end

--- Les repères de la recette, en pixels : { nom = { x = , y = } }.
function carte.points(nom)
	local r = {}
	for k, p in pairs(recetteDe(nom).points or {}) do r[k] = { x = p[1] * 16, y = p[2] * 16 } end
	return r
end

return carte
