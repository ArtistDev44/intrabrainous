-- DEAD SIGNAL — mode global (toutes les maps chargees, hors QUARANTAINE)
--
-- Sur n'importe quel niveau charge avec le mod actif :
--   1. TOUS les ennemis vanilla de la map sont convertis en zombies SANS
--      armes, EN PLACE (aucune duplication de NPC) : ceux preplaces au
--      chargement (start -> convertExistingEnemies) ET ceux qui apparaissent
--      ensuite en cours de partie — npc_spawn declenches par triggers ou
--      scripts de map, qui passent tous par goon:makeActive -> world:addNPC
--      (goon.lua:5108 / world.lua:964) — attrapes par le scan periodique
--      de update() (convertScanInterval, defaut 1.0 s, 0 = desactive).
--      Ciblage : flag de classe FIGHTER=true (goon.lua:84 ; pedestrian.lua:11
--      et follower.lua:48 le surchargent a false bien que ces classes
--     heritent de goon). Les ALLIES — bitmask de relation intersectant la
--      faction PLAYER (actor.lua:416 passesEnemyFilter = band == 0, c.-a-d.
--      ennemis ssi factions disjointes ; player_controller.lua:94) — ne sont
--      JAMAIS convertis, meme avec convertCivilians=true. Désarmement par
--      removeWeapon + verifyUnarmed (actor.lua / goon.lua:5118), stats de
--      categorie, etat alerte, grognements, sprites et sang du mod ;
--   2. l'ambiance musicale passe sur la playlist du mod
--      (musicPlayback:setPlaylistCollection + setPlaylist, observe
--      world.lua child29:5538) ;
--   3. un flux continu de zombies apparait sur des points de pathfinding
--      valides (world:getBestPFPoint world.lua:3196 + floorTileGrid:
--      indexToWorld engine/tilegrid.lua:124) ;
--   4. des caisses de munitions REELLES (objects.create('ammo_pickup'),
--      sequence canonique player_controller.lua:12305) sont placees loin
--      du joueur — les approcher declenche une embuscade ;
--   5. une lame est donnee immediatement (fallback katana documente :
--      throwing_knife, seul « blade » du jeu).
--
-- Separation logique pure / colle API : les fonctions plan*? / stepSpawn /
-- stepScan / pickCategory / candidatePoint / ambushSize / shouldConvert /
-- isAlly / hasBit / trackedActorSet sont pures (testables sans moteur) ;
-- les fonctions start/update/convertNPC/convertExistingEnemies/
-- scanForNewEnemies/findPFPoint/placeCrate sont la colle defensive
-- (pcall partout).
local global_mode = {}

local body_guard = require('scripts/body_guard')
local config = require('scripts/config')
local log = require('scripts/log')
local audio_director = require('scripts/audio_director')
local hud = require('scripts/hud')
local zombie_types = require('scripts/zombie_types')
local horde_ai = require('scripts/horde_ai')
local wave_director = require('scripts/wave_director')
local antidote = require('scripts/antidote')
local campaign = require('scripts/campaign')
local spread = require('scripts/spread')
local vision_guard = require('scripts/vision_guard')

local function dlog(msg)
	log.write('[DS] ' .. tostring(msg))
end

local function loc(key, fallback)
	if _T then
		local ok, v = pcall(_T, key, fallback)
		if ok and v then return v end
	end
	return fallback
end

--- Destination directe canonique pour un zombie déjà éveillé. Le contrôleur
-- reste prioritaire ; le helper horde_ai est le repli pour les mocks et les
-- appels isolés, sans introduire de nouvelle API moteur.
local function chasePlayer(controller, npc, player)
	if controller and controller.activateZombieHunt then
		return controller:activateZombieHunt(npc, player, false)
	end
	return horde_ai.glueChasePlayer(npc, player)
end

-- ===========================================================================
-- LOGIQUE PURE (sans moteur) — testee dans test_global_mode.lua
-- ===========================================================================

--- Choix pondere d'une categorie. rng() dans [0,1).
-- Retourne 'normal' par defaut si les poids sont invalides.
function global_mode.pickCategory(rng, weights)
	weights = weights or (config.global and config.global.weights) or { normal = 1 }
	local total = 0
	for _, w in pairs(weights) do
		if type(w) == 'number' and w > 0 then total = total + w end
	end
	if total <= 0 then return 'normal' end
	local roll = rng() * total
	local acc = 0
	-- ordre deterministe : celui de wave_director.CATEGORIES
	for _, cat in ipairs(wave_director.CATEGORIES) do
		local w = weights[cat]
		if type(w) == 'number' and w > 0 then
			acc = acc + w
			if roll < acc then return cat end
		end
	end
	return 'normal'
end

--- Classe des ennemis convertis : répartition régulière (tourniquet pondéré)
-- au lieu d'un tirage indépendant par ennemi. Sur une petite carte, un tirage
-- laissait de longues séries de « normal » et pouvait ne donner aucune des
-- variétés rares. Chaque classe revient ici à sa part des poids, et les classes
-- sont entrelacées ; rng() ne décide que du point de départ.
-- @param mix état de la partie (table vide au premier appel)
function global_mode.nextCategory(mix, rng, weights)
	weights = weights or (config.global and config.global.weights) or { normal = 1 }
	local total, best = 0, nil
	for _, cat in ipairs(wave_director.CATEGORIES) do
		local w = weights[cat]
		if type(w) == 'number' and w > 0 then
			total = total + w
			-- départ à moins d'une demi-part : l'ordre varie, les parts non
			mix[cat] = (mix[cat] or (rng() - 0.5) * w) + w
			if not best or mix[cat] > mix[best] then best = cat end
		end
	end
	if not best then return 'normal' end
	mix[best] = mix[best] - total
	return best
end

--- Les explosifs d'une carte : peu nombreux, et loin du départ, donc vers la fin du niveau.
-- Pure. @param points { { x, y, key }, ... } ennemis à convertir ; (px, py) = départ du joueur
-- @return table { [key] = true }, nombre
function global_mode.lateExploders(points, px, py, cfg)
	local picked, spots = {}, {}
	if not cfg or not px or not py or #points < (cfg.least or 1) then return picked, 0 end
	local count = math.min(cfg.max or 0, math.ceil(#points / math.max(1, cfg.per or 25)))
	local list, far = {}, 0
	for i, p in ipairs(points) do
		local d = math.sqrt((p.x - px) ^ 2 + (p.y - py) ^ 2)
		list[i], far = { p = p, d = d, i = i }, math.max(far, d)
	end
	table.sort(list, function(a, b) if a.d ~= b.d then return a.d > b.d end return a.i < b.i end)
	for _, item in ipairs(list) do
		if #spots >= count or item.d < far * (cfg.from or 0) then break end
		local clear = true
		for _, s in ipairs(spots) do
			if (s.x - item.p.x) ^ 2 + (s.y - item.p.y) ^ 2 < (cfg.spacing or 0) ^ 2 then clear = false break end
		end
		if clear then
			spots[#spots + 1] = item.p
			picked[item.p.key] = true
		end
	end
	return picked, #spots
end

--- bit.band sans la lib bit : true si le bit `bit` (puissance de 2) est pose
-- dans `mask`. Pure et testable ; entrees invalides -> false.
function global_mode.hasBit(mask, bit)
	if type(mask) ~= 'number' or type(bit) ~= 'number' or bit <= 0 then
		return false
	end
	return math.floor(mask / bit) % 2 == 1
end

--- Bit de faction PLAYER, lu sur actor.RELATIONSHIP_BITVALUES (actor.lua:177,
-- {PLAYER=1, NPC_ENEMY=2}) avec repli documente sur 1 hors jeu / API absente.
-- `actorAPI` est injectable pour les tests ; sans argument, lit le global
-- `actor` du jeu (MODENV), nil dans les tests unitaires.
function global_mode.resolvePlayerBit(actorAPI)
	local api = actorAPI
	if api == nil then api = actor end
	if api and api.RELATIONSHIP_BITVALUES then
		local b = api.RELATIONSHIP_BITVALUES.PLAYER
		if type(b) == 'number' and b > 0 then return b end
	end
	return 1
end

--- Un NPC est un ALLIE si son bitmask de relation intersecte la faction
-- PLAYER. Fondement observe : actor.lua:416 passesEnemyFilter(a, b) =
-- bit.band(a.relationshipBitmask, b.relationshipBitmask) == 0 — deux acteurs
-- sont ennemis ssi leurs factions sont DISJOINTES ; player_controller.lua:94
-- pose PLAYER sur l'acteur joueur, follower.lua:16 et steve_intravenous.lua:28
-- sur leurs classes, actor.lua:183 pose NPC_ENEMY par defaut. Protection
-- ABSOLUE : un allie n'est jamais converti, meme avec convertCivilians=true.
-- Un mask absent ou non numerique n'est PAS un allie (compat mocks/tests).
function global_mode.isAlly(npc, playerBit)
	if not npc then return false end
	local mask = npc.relationshipBitmask
	if type(mask) ~= 'number' then return false end
	return global_mode.hasBit(mask, playerBit or global_mode.resolvePlayerBit())
end

--- Decision de ciblage de la conversion (pure, testable).
-- Ordre des gardes :
--   1. npc nil -> false ;
--   2. ALLIE (bitmask intersectant PLAYER) -> false : protection absolue qui
--      prime meme sur convertCivilians (ne jamais toucher aux allies) ;
--   3. cfg.convertCivilians=true -> true (convertit aussi les civils/neutres,
--      mais jamais les allies) ;
--   4. defaut : seuls les ENNEMIS sont convertis — flag de classe FIGHTER=true
--      (goon.lua:84 ; pedestrian.lua:11 / follower.lua:48 le surchargent a
--      false bien que ces classes soient enregistrees avec base 'goon',
--      pedestrian.lua:167 / follower.lua:184 — verifie par desassemblage).
-- `playerBit` est injectable (tests) ; sans lui, resolu via le global actor.
function global_mode.shouldConvert(npc, cfg, playerBit)
	if not npc then return false end
	if global_mode.isAlly(npc, playerBit) or antidote.isProtected(npc) then return false end
	if cfg and cfg.convertCivilians then return true end
	-- Personnages d'histoire bâtis sur le goon (frère, dealer, marchand... de la
	-- campagne d'Intravenous 1) : FIGHTER hérité, mais ENEMY=false et sans la
	-- faction du joueur.
	if npc.ENEMY == false then return false end
	return (npc.FIGHTER and true) or false
end

-- Numéro de partie, incrémenté par reset(). Recommencer un niveau réutilise les
-- MÊMES instances de NPC (world:reset, world.lua:1415) en leur rendant apparence
-- et arme d'origine : une marque d'une partie précédente ne vaut donc plus rien.
global_mode.run = 0

--- Marque d'instance posee sur un NPC converti (champ additif sur
-- l'instance, sans toucher aux classes partagees). Garde-fou idempotent du
-- scan periodique : un NPC deja converti dans CETTE partie n'est jamais
-- reconverti ni duplique dans controller.zombies.
function global_mode.markConverted(npc, category)
	if npc then
		npc.__dsConvertedCategory = category or true
		npc.__dsConvertedRun = global_mode.run
	end
end

--- Indique si un NPC a deja ete converti dans la partie en cours.
function global_mode.isConverted(npc)
	return npc ~= nil and npc.__dsConvertedCategory ~= nil
		and npc.__dsConvertedRun == global_mode.run
end

--- Classe que ce NPC avait deja : dans la partie precedente (marque) ou dans la
-- sauvegarde chargee (animVar est sauvegarde par le jeu, actor.lua:save).
-- Il la garde, pour rester le meme zombie apres une mort ou un chargement.
function global_mode.knownCategory(npc)
	local category = npc.__dsConvertedCategory
	if type(category) ~= 'string' and type(npc.animVar) == 'string' then
		category = npc.animVar:match('^ds_zombie_(%a+)$') -- ou son allure colonisée « _f2 »
			or npc.animVar:match('^ds_zombie_(%a+)_f%d$')
	end
	if category == 'soldier' then -- une allure, pas une classe
		npc.__dsSoldier = true
		category = 'normal'
	elseif category == 'elder' then -- un vieil infecté : classe ordinaire
		npc.__dsElder = true
		category = 'normal'
	end
	if type(category) == 'string' and config.zombies[category] then return category end
	return nil
end

--- Ensemble des acteurs deja trackes par le controleur (zombies appeles par
-- controller:spawnZombieAt + conversions precedemment enregistrees). Indispensable
-- au scan : les classes ds_zombie_* heritent de goon (zombie_types.register ->
-- actor.registerNew(t, 'goon')), donc FIGHTER=true et visibles dans les listes
-- du world — sans ce garde, le scan les « reconvertirait » et dupliquerait
-- leurs entrees dans controller.zombies (double melee/voix/comptage).
function global_mode.trackedActorSet(controller)
	local set = {}
	for _, z in ipairs((controller and controller.zombies) or {}) do
		if z and z.actor then set[z.actor] = true end
	end
	return set
end

--- Timer pur du scan periodique de conversion. Accumule dt dans
-- state.scanTimer et retourne true quand une passe est due (puis remet le
-- timer a zero). interval nil -> defaut documente 1.0 s ; interval <= 0
-- desactive le scan. Pure et testable.
function global_mode.stepScan(state, dt, interval)
	if interval == nil then interval = 1.0 end
	if not (interval > 0) then return false end
	state.scanTimer = (state.scanTimer or 0) + (dt or 0)
	if state.scanTimer < interval then return false end
	state.scanTimer = 0
	return true
end

--- Point candidat pur : position autour du joueur a distance tiree dans
-- [minDist, maxDist], angle uniforme. Retourne {x, y, dist, angle}.
function global_mode.candidatePoint(rng, px, py, minDist, maxDist)
	local angle = rng() * 2 * math.pi
	local dist = minDist + rng() * (maxDist - minDist)
	return {
		x = px + math.cos(angle) * dist,
		y = py + math.sin(angle) * dist,
		dist = dist,
		angle = angle,
	}
end

--- Distance euclidienne dans [minDist, maxDist], bornes incluses.
-- Fonction pure utilisee APRES findPFPoint : le point reellement retenu peut
-- etre deplace par le scan de pathfinding par rapport au candidat tire.
function global_mode.distanceInRange(px, py, x, y, minDist, maxDist)
	if type(px) ~= 'number' or type(py) ~= 'number'
		or type(x) ~= 'number' or type(y) ~= 'number' then
		return false
	end
	local dx, dy = x - px, y - py
	local d2 = dx * dx + dy * dy
	if minDist then
		local lo = math.max(0, minDist)
		if d2 < lo * lo then return false end
	end
	if maxDist then
		local hi = math.max(0, maxDist)
		if d2 > hi * hi then return false end
	end
	return true
end

--- Angles des caisses : repartition deterministe autour du cercle avec un
-- decalage aleatoire global (evite que toutes les caisses soient dans la
-- meme direction). Retourne une liste de `count` angles (radians).
function global_mode.planCrateAngles(rng, count)
	local angles = {}
	if count <= 0 then return angles end
	local offset = rng() * 2 * math.pi
	for i = 1, count do
		angles[#angles + 1] = offset + (i - 1) * (2 * math.pi / count)
	end
	return angles
end

--- Taille d'embuscade : entier dans [cfg.ambushMin, cfg.ambushMax].
-- Si `room` est fourni, la taille est aussi limitee aux places encore libres
-- sous le plafond global ; room <= 0 ne produit aucun spawn.
function global_mode.ambushSize(rng, cfg, room)
	cfg = cfg or (config.global and config.global.crates) or { ambushMin = 3, ambushMax = 6 }
	local lo = math.floor(cfg.ambushMin or 3)
	local hi = math.floor(cfg.ambushMax or 6)
	if hi < lo then hi = lo end
	if room ~= nil then
		room = math.max(0, math.floor(room))
		if room <= 0 then return 0 end
		lo = math.min(lo, room)
		hi = math.min(hi, room)
	end
	return lo + math.floor(rng() * (hi - lo + 1))
end

--- Etat du mode global (pur).
function global_mode.new(cfg, rng)
	cfg = cfg or config.global
	return {
		cfg = cfg,
		rng = rng,
		spawnTimer = 0,
		scanTimer = 0,         -- timer du scan de conversion des nouveaux ennemis
		crates = {},          -- {x, y, ammoID, amount, triggered, collected, obj}
		groundDrops = {},     -- drops visibles actifs : {obj, timeLeft}
		spawnFailures = 0,      -- total cumulatif (diagnostic)
		spawnFailureStreak = 0, -- serie courante, utilisee par le backoff
	}
end

--- Pas de temps pur du spawner. Injecte aliveCount et position joueur.
-- Retourne nil, ou une liste de demandes {category, cand={x,y,...}} a
-- realiser par la colle (scan PF). Ne depasse jamais le plafond.
function global_mode.stepSpawn(state, dt, aliveCount, px, py)
	local cfg = state.cfg
	local out = nil
	if not px or not py then return nil end
	if aliveCount >= (cfg.maxAlive or 14) then
		state.spawnTimer = 0
		return nil
	end
	state.spawnTimer = state.spawnTimer + dt
	local streak = state.spawnFailureStreak or 0
	local backoff = math.max(1, math.min(1 + streak * (cfg.spawnBackoffPerFailure or 0),
		cfg.spawnBackoffCap or 1))
	local interval = (cfg.spawnInterval or 2.5) * backoff
	if state.spawnTimer < interval then return nil end
	state.spawnTimer = 0
	local batch = (cfg.spawnBatchMin or 1)
		+ math.floor(state.rng() * ((cfg.spawnBatchMax or 2) - (cfg.spawnBatchMin or 1) + 1))
	local room = (cfg.maxAlive or 14) - aliveCount
	if batch > room then batch = room end
	if batch <= 0 then return nil end
	out = {}
	for i = 1, batch do
		local cat = global_mode.pickCategory(state.rng, cfg.weights)
		local cand = global_mode.candidatePoint(state.rng, px, py,
			cfg.minSpawnDist or 600, cfg.maxSpawnDist or 1400)
		out[#out + 1] = { category = cat, cand = cand }
	end
	return out
end

-- ===========================================================================
-- COLLE API (defensive)
-- ===========================================================================

--- Trouve un point de pathfinding valide pres de (cx, cy), le plus proche
-- de (px, py). Retourne {x, y} au CENTRE de la tuile, ou nil.
-- APIs et convention observees :
--   world:getBestPFPoint(fromX, fromY, targetX, targetY, radius) -> idx
--     (world.lua:3196 ; usage canonique walls.lua:1813, puis indexToGrid et
--     npc:setDestPos(gx, gy)).
--   engine/tilegrid.lua:120/124 : gridToWorld(gx, gy) = gx*tileWidth,
--     gy*tileHeight ; indexToWorld(idx) applique la meme conversion.
--   worldToGrid (tilegrid.lua:141) utilise ceil(x/tileWidth) borne a 1 :
--     gridToWorld designate donc le bord droit/bas de la cellule, PAS son
--     centre. La conversion canonique en position monde de dest_pos_handler
--     (game/actors/dest_pos_handler.lua:49/74) SOUSTRAIT halfW/halfH.
--   game.lua:54-64 : tuiles 16x16, demi-tuiles 8x8. La taille reelle de la
--     grille reste prioritaire ; 16 n'est qu'un repli de compatibilite.
function global_mode.findPFPoint(px, py, cx, cy, radius)
	local ok, result = pcall(function()
		local world = game and game.worldObject
		if not world then return nil end
		-- borne le candidat dans la map
		local bx, by = cx, cy
		if world.clampCoordinates then
			bx, by = world:clampCoordinates(cx, cy)
		end
		if not world.getBestPFPoint then return nil end
		local idx = world:getBestPFPoint(px, py, bx, by, radius or 6)
		if not idx then return nil end
		local ftg = nil
		if world.getFloorTileGrid then
			ftg = world:getFloorTileGrid()
		elseif world.floorTileGrid then
			ftg = world.floorTileGrid
		end
		if not ftg then return nil end
		local wx, wy = nil, nil
		if ftg.indexToWorld then
			wx, wy = ftg:indexToWorld(idx)
		elseif ftg.indexToGrid and ftg.gridToWorld then
			local gx, gy = ftg:indexToGrid(idx)
			wx, wy = ftg:gridToWorld(gx, gy)
		end
		if not wx or not wy then return nil end
		local tw, th = nil, nil
		if ftg.getTileSize then tw, th = ftg:getTileSize() end
		tw = tw or ftg.tileWidth or (game and game.WORLD_TILE_WIDTH) or 16
		th = th or ftg.tileHeight or (game and game.WORLD_TILE_HEIGHT) or 16
		-- Meme conversion que destPosHandler:_set : bord -> centre de tuile.
		return { x = wx - tw / 2, y = wy - th / 2 }
	end)
	if ok then return result end
	dlog('findPFPoint a echoue: ' .. tostring(result))
	return nil
end

--- États de world.PATHFIND_TILE_STATE (world.lua, dump) franchissables à pied :
-- FREE=0, WALKABLE=1, DOOR=3, GARAGE_DOOR=4. Fenêtres et obstacles exclus.
local CROSSABLE = { [0] = true, [1] = true, [3] = true, [4] = true }

--- Emplacements de la map reliés au joueur à pied, en dehors des portes.
-- getBestPFPoint garantit une tuile praticable, pas une tuile ATTEIGNABLE : un
-- endormi placé dans une pièce close ne rejoindrait jamais le joueur. Le
-- parcours part donc de sa cellule. Coût : un passage par cellule (0,13 s sur ANTIDOTE),
-- à n'appeler qu'une fois par pause entre deux vagues, ou dans un calcul étalé (spread).
-- blocked(x, y, etat), facultatif : tuiles à traiter comme des murs.
-- @return liste de {x=, y=, d=} (centres de tuiles, px ; d = pas depuis le départ) ou nil si
-- l'API est absente
function global_mode.reachablePoints(px, py, blocked)
	local search = global_mode.reachStart(px, py, blocked)
	while search do
		local points, failed = global_mode.reachStep(search, 250)
		if points or failed then return points end
		spread.pause()
	end
end

--- Le même parcours, à étaler sur plusieurs images (0,13 s d'un coup sur ANTIDOTE).
-- @return la recherche à donner à reachStep, ou nil si l'API est absente
function global_mode.reachStart(px, py, blocked)
	local ok, result = pcall(function()
		local world = game and game.worldObject
		if not (world and world.getPathfindingGrid and world.getFloorTileGrid) then return nil end
		local states, grid = world:getPathfindingGrid(), world:getFloorTileGrid()
		if not states or not grid then return nil end
		local width, height = grid:getSize()
		local tw, th = grid:getTileSize()
		-- Index réel d'une tuile : gy * largeur interne + gx (tilegrid.lua:93).
		local stride = grid:getTileIndex(0, 1) - grid:getTileIndex(0, 0)
		width = math.min(width, stride - 1)
		local function stateAt(gx, gy)
			if gx < 1 or gy < 1 or gx > width or gy > height then return nil end
			return tonumber(states[gy * stride + gx])
		end
		local seen, queue = {}, {}
		local function visit(gx, gy, steps)
			local index = gy * stride + gx
			local state = stateAt(gx, gy) or -1
			if seen[index] or not CROSSABLE[state] then return end
			if blocked and blocked((gx - 0.5) * tw, (gy - 0.5) * th, state) then return end
			seen[index] = steps or 0
			queue[#queue + 1] = index
		end
		local sx, sy = grid:worldToGrid(px, py)
		for dx = -1, 1 do
			for dy = -1, 1 do visit(sx + dx, sy + dy) end
		end
		local points, head = {}, 1
		return function(cells)
			while head <= #queue and cells > 0 do
				cells = cells - 1
				local index = queue[head]
				head = head + 1
				local gx = index % stride
				local gy = (index - gx) / stride
				local steps = seen[index] + 1
				visit(gx + 1, gy, steps)
				visit(gx - 1, gy, steps)
				visit(gx, gy + 1, steps)
				visit(gx, gy - 1, steps)
				-- De la place autour : ni collé à un mur, ni dans une embrasure.
				local roomy = true
				for dx = -1, 1 do
					for dy = -1, 1 do
						if (stateAt(gx + dx, gy + dy) or 2) > 1 then roomy = false end
					end
				end
				if roomy then
					points[#points + 1] = { x = (gx - 0.5) * tw, y = (gy - 0.5) * th, d = seen[index] }
				end
			end
			return head > #queue and points or nil
		end
	end)
	if ok then return result end
	dlog('reachablePoints a echoue: ' .. tostring(result))
	return nil
end

--- Avance d'autant de cases. @return les points une fois tout parcouru, nil sinon ; puis
-- vrai si la recherche a échoué
function global_mode.reachStep(search, cells)
	local ok, points = pcall(search, cells)
	if ok then return points end
	dlog('reachablePoints a echoue: ' .. tostring(points))
	return nil, true
end

--- La tuile sous ce point est-elle praticable ? false si l'API est absente.
function global_mode.isWalkable(x, y)
	local ok, walkable = pcall(function()
		local world = game and game.worldObject
		if not (world and world.getPathfindingGrid and world.getFloorTileGrid) then return false end
		local state = tonumber(world:getPathfindingGrid()[world:getFloorTileGrid():worldToIndex(x, y)])
		return state ~= nil and state <= 1
	end)
	return ok and walkable == true
end

--- Cherche un point PF dont la position FINALE respecte les distances.
-- Au plus config.spawn.maxSpawnAttempts candidats sont tries. Le premier
-- peut etre impose (firstCandidate) ; les suivants utilisent le RNG du run.
-- Retourne point, nombreEchecs ; point=nil si aucun candidat ne convient.
function global_mode.findSpawnPoint(controller, px, py, minDist, maxDist, firstCandidate)
	local state = controller.globalState
	local cfg = state and state.cfg or config.global
	local rng = state and state.rng or controller.rng
	if not px or not py or not rng then return nil, 0 end
	local attempts = math.floor(config.spawn.maxSpawnAttempts or 1)
	if attempts <= 0 then return nil, 0 end
	local failures = 0
	for attempt = 1, attempts do
		local cand = firstCandidate
		if attempt > 1 or not cand then
			cand = global_mode.candidatePoint(rng, px, py, minDist, maxDist)
		end
		local pt = global_mode.findPFPoint(px, py, cand.x, cand.y,
			cfg.pfScanRadius or 6)
		if pt and global_mode.distanceInRange(px, py, pt.x, pt.y, minDist, maxDist) then
			return pt, failures
		end
		failures = failures + 1
	end
	return nil, failures
end

--- Convertit un NPC existant en zombie (sans arme), EN PLACE : l'instance
-- vanilla est transformee, aucun nouvel acteur n'est cree (pas de duplication).
-- APIs : npc:removeWeapon() (actor.lua child71:1856 : weapon:remove() puis
-- weapon=nil), npc:verifyUnarmed() (goon.lua child152:5118 : animations a
-- mains nues si ni mort ni inconscient).
-- La marque de conversion (__dsConvertedCategory) n'est PAS pose ici mais par
-- l'appelant convertExistingEnemies apres un retour true — convertNPC reste
-- ainsi utilisable seul et testable avec des mocks nus.
function global_mode.convertNPC(controller, npc, category)
	if not npc then return false end
	local function step(label, fn)
		local ok, err = pcall(fn)
		if not ok then
			dlog('conversion ' .. label .. ' echouee : ' .. tostring(err))
		end
		return ok
	end

	-- 1. Desarmement obligatoire AVANT toute transformation. Si cette etape
	-- echoue, on laisse le NPC dans son etat d'origine et on le ignore : ne
	-- jamais creer un zombie hostile avec arme residuelle, ni le laisser hors
	-- des compteurs apres une conversion partielle.
	if not step('removeWeapon', function() npc:removeWeapon() end) then
		return false
	end
	step('verifyUnarmed', function()
		if npc.verifyUnarmed then npc:verifyUnarmed() end
	end)

	-- 2. Les etapes suivantes sont independantes et journalisees. Un echec
	-- non critique ne doit plus interrompre les NPC suivants ; le NPC desarme
	-- est retourne comme converti afin de rester suivi par le controleur.
	-- Entree minimale pour le decoupage par mode : un CONVERTI garde toujours
	-- les valeurs d'origine (champs « Other » de config.zombies), meme sur la
	-- map de quarantaine — voir controller:zombieCombatIsVanilla.
	local zref = { actor = npc, category = category, converted = true }
	step('stats', function() controller:applyZombieStats(npc, category, 1, zref) end)
	-- 2bis. sante de categorie : met a l'echelle la sante MAX ACTUELLE de
	-- l'instance (preserve les elites vanilla plus endurantes que le goon de
	-- base a 70 PV) par le multiplicateur de la categorie. Vague 1 : le
	-- multiplicateur de vague vaut 1 (wave_director.healthMultForWave).
	-- Convertis = valeurs d'origine (champ « healthMultOther ») : la categorie
	-- 'normal' (1.00) ne touche donc pas a la sante vanilla, meme en quarantaine.
	-- La sante d'origine est retenue sur l'instance : recommencer un niveau ne
	-- remet pas maxHealth a sa valeur vanilla (actor.lua:494), le multiplicateur
	-- s'empilerait a chaque mort du joueur.
	step('health', function()
		local zcfg = config.zombies[category]
		if not zcfg then return end
		local vanilla = false
		if controller.zombieCombatIsVanilla then
			vanilla = controller:zombieCombatIsVanilla(zref)
		end
		local mult = config.zombieCombatValue(zcfg, 'healthMult', vanilla) or 1
		if mult == 1 then return end
		local cur = 70
		if npc.__dsBaseMaxHealth then
			cur = npc.__dsBaseMaxHealth
		elseif npc.getMaxHealth then
			local ok, v = pcall(npc.getMaxHealth, npc)
			if ok and type(v) == 'number' and v > 0 then cur = v end
		end
		npc.__dsBaseMaxHealth = cur
		local hp = math.max(1, math.floor(cur * mult + 0.5))
		if npc.setMaxHealth then npc:setMaxHealth(hp) end
		if npc.setHealth then npc:setHealth(hp) end
	end)
	step('relationship', function() vision_guard.makeHostile(npc) end)
	-- 3. Aucune mise en alerte : le zombie garde sa ronde et les sens du jeu, il
	-- ne chasse le joueur qu'apres l'avoir repere (controller:attendZombie).
	step('filterEnemies', function()
		if npc.filterEnemies then npc:filterEnemies() end
	end)
	-- 4. voix : grognements a la place des dialogues
	step('voice', function() controller:applyZombieVoice(npc, category) end)
	-- 5. sprites custom + teinte de repli, uniquement dans le runtime activé.
	-- Le résultat est VÉRIFIÉ par relecture (verifyVisual) : sur le chemin global
	-- le NPC est déjà actif, et un setSkinColor avorté (ID invalide) laissait
	-- jadis le NPC à l'apparence vanilla sans aucun signal. visualOk est retourné
	-- en 2e valeur pour que convertExistingEnemies compte les échecs visuels.
	local visualOk = false
	step('visual', function()
		zombie_types.applyVisual(npc, category)
		visualOk = zombie_types.verifyVisual(npc, category)
		if not visualOk then
			dlog('conversion visuelle NON confirmée (' .. tostring(category)
				.. ', skinID=' .. tostring(zombie_types.skinID[category]) .. ')')
		end
	end)
	step('behavior', function() zombie_types.applyBehavior(npc, category) end)
	step('blood', function() controller:wrapZombieBlood(npc) end)
	step('body', function() body_guard.attach(npc) end)
	-- converti après la boucle des animations : son élan avant le coup est prêt aussitôt
	step('anim', function() require('scripts/zombie_anim').prepare(npc, category) end)
	return true, visualOk
end

--- Énumère les NPC candidats à la conversion sur le world courant.
-- Source primaire : world:getNPCs() (world.lua:1156 — liste complete, alimentee
-- par world:addNPC world.lua:964 pour TOUT npc fait makeActive, y compris les
-- ennemis apparus en cours de partie via npc_spawn/scripts de map) ; le
-- filtrage ennemi/allie/civil est fait par shouldConvert, point unique de
-- decision. Repli : world:getFighterNPCs() (world.lua:1160 — sous-liste des
-- FIGHTER alimentée par world:addNPC) si getNPCs est absente.
-- Retourne nil si aucune liste n'est lisible (colle defensive).
function global_mode.listEnemyNPCs()
	local ok, result = pcall(function()
		local world = game and game.worldObject
		if not world then return nil end
		if world.getNPCs then
			local npcs = world:getNPCs()
			if npcs then return npcs end
		end
		if world.getFighterNPCs then
			return world:getFighterNPCs()
		end
		return nil
	end)
	if ok then return result end
	dlog('listEnemyNPCs a echoue : ' .. tostring(result))
	return nil
end

--- Au départ d'une carte : quels ennemis deviennent explosifs. Aucun si la carte dit elle-même
-- qui est quoi (ANTIDOTE, SOURDINE) ou si la partie vient d'une sauvegarde.
local function startExploders(controller, npcs, player, playerBit)
	local ok, picked = pcall(function()
		local cfg = config.global.lateExploders
		local points = {}
		for _, npc in ipairs(npcs) do
			if global_mode.knownCategory(npc) or antidote.categoryOf(npc, controller.currentMapID) then return {} end
			-- un ennemi nommé (prisonguard6...) peut servir à une scène ; l'éditeur numérote les autres
			local id = npc.getID and npc:getID() or npc.id
			local named = type(id) == 'string' and not id:find('_u_%d+$')
			if npc ~= player and not named and not global_mode.isAlly(npc, playerBit)
				and global_mode.shouldConvert(npc, config.global, playerBit)
				and not (npc.isDead and npc:isDead()) then
				local x, y
				if npc.getCenter then x, y = npc:getCenter() elseif npc.getPos then x, y = npc:getPos() end
				if x and y then points[#points + 1] = { x = x, y = y, key = npc } end
			end
		end
		local px, py
		if controller.getPlayerPos then px, py = controller:getPlayerPos() end
		return (global_mode.lateExploders(points, px, py, cfg))
	end)
	if not ok then dlog('explosifs du niveau : ' .. tostring(picked)) end
	return ok and picked or {}
end

--- Convertit tous les ennemis vanilla presents sur la map en zombies.
-- Factorise la boucle utilisee au demarrage (ennemis preplaces, appelee par
-- start) et par le scan periodique (ennemis apparus apres le chargement,
-- appelee par scanForNewEnemies). Conversion EN PLACE via convertNPC :
-- l'instance existante est transformee, aucun NPC n'est duplique.
-- Gardes, dans l'ordre : joueur exclude ; deja converti (marque d'instance
-- __dsConvertedCategory) ou deja tracke (controller.zombies — couvre les
-- zombies ds_zombie_* spawnés par le mod, classes hereditaires de goon donc
-- FIGHTER=true) ; ALLIE jamais converti (protection absolue, bitmask
-- intersectant PLAYER) ; civils/neutres ignores sauf convertCivilians=true ;
-- mort ignore (pcall isDead reserve aux vrais candidats). Un pcall PAR NPC :
-- une erreur n'interrompt ni ne corrompt les conversions suivantes.
-- `opts.npcs` / `opts.player` sont injectables (tests) ; sans eux, lecture
-- du world courant et de getPlayerActor().
-- Retourne des stats : {total, converted, skippedTracked, skippedDead,
-- skippedAllies, skippedCivilians, failed}.
function global_mode.convertExistingEnemies(controller, opts)
	opts = opts or {}
	local cfg = config.global
	local stats = {
		total = 0, converted = 0, skippedTracked = 0, skippedDead = 0,
		skippedAllies = 0, skippedCivilians = 0, failed = 0,
		visualUnconfirmed = 0, -- conversions dont le visuel n'a pas été confirmé par relecture
	}
	local npcs = opts.npcs
	if npcs == nil then
		npcs = global_mode.listEnemyNPCs()
	end
	if not npcs then
		dlog('conversion : aucune liste de NPC lisible sur ce world')
		return stats
	end
	local player = opts.player
	if player == nil then
		pcall(function() player = getPlayerActor() end)
	end
	local tracked = global_mode.trackedActorSet(controller)
	local playerBit = global_mode.resolvePlayerBit()
	controller.zombies = controller.zombies or {}
	local late = opts.source == 'start' and startExploders(controller, npcs, player, playerBit) or {}
	for _, npc in ipairs(npcs) do
		local ok, err = pcall(function()
			stats.total = stats.total + 1
			if npc == player then return end
			if global_mode.isConverted(npc) or tracked[npc] then
				stats.skippedTracked = stats.skippedTracked + 1
				return
			end
			if global_mode.isAlly(npc, playerBit) then
				-- Protection absolue : jamais converti, meme en convertCivilians.
				stats.skippedAllies = stats.skippedAllies + 1
				return
			end
			if not global_mode.shouldConvert(npc, cfg, playerBit) then
				stats.skippedCivilians = stats.skippedCivilians + 1
				return
			end
			-- isDead (pcall) ne tourne que pour les vrais candidats : les
			-- civils et deja-trackes sont ecartes avant, sans pcall par frame.
			if npc.isDead then
				local deadOk, dead = pcall(npc.isDead, npc)
				if deadOk and dead then
					stats.skippedDead = stats.skippedDead + 1
					return
				end
			end
			local known = global_mode.knownCategory(npc)
			local cat = known
				or antidote.categoryOf(npc, controller.currentMapID)
				or (late[npc] and 'exploder' or nil)
			if not cat then
				controller.categoryMix = controller.categoryMix or {}
				cat = global_mode.nextCategory(controller.categoryMix, controller.rng, cfg.weights)
			end
			npc.__dsDormant = false -- reste d'une partie précédente
			antidote.markSoldier(npc, controller.currentMapID)
			local converted, visualOk = global_mode.convertNPC(controller, npc, cat)
			if converted then
				global_mode.markConverted(npc, cat)
				tracked[npc] = true
				stats.converted = stats.converted + 1
				if not visualOk then
					stats.visualUnconfirmed = stats.visualUnconfirmed + 1
				end
				local entry = { actor = npc, category = cat, wave = 0, converted = true }
				-- Sauvegardé après sa chute (scripts/rising.lua) : déjà compté, et
				-- `koCounted`, champ du jeu, l'empêche de retomber une seconde fois.
				entry.counted = known and npc.koCounted == true or nil
				entry.saved = entry.counted and npc.unconscious == true or nil
				controller.zombies[#controller.zombies + 1] = entry
				if controller.registerHordeZombie then
					local hx, hy = nil, nil
					pcall(function()
						if npc.getCenter then hx, hy = npc:getCenter()
						elseif npc.getPos then hx, hy = npc:getPos() end
					end)
					entry.hordeSeq = controller:registerHordeZombie(npc, cat, hx, hy, true)
				end
				-- Missions : ni ronde ni retour au poste (renforts compris).
				if campaign.isMission(controller.currentMapID) then horde_ai.glueRoot(npc) end
				if controller.attendZombie then controller:attendZombie(entry) end
			else
				stats.failed = stats.failed + 1
			end
		end)
		if not ok then
			stats.failed = stats.failed + 1
			dlog('conversion NPC interrompue : ' .. tostring(err))
		end
	end
	return stats
end

--- Reprend les zombies d'une sauvegarde ou d'un niveau recommencé quand les
-- Vagues sont seules : le jeu les recrée en goons, qui iraient chercher une arme.
-- Avec Zombie, convertExistingEnemies s'en charge avec les autres ennemis.
function global_mode.adoptSavedZombies(controller)
	local saved = {}
	for _, npc in ipairs(global_mode.listEnemyNPCs() or {}) do
		if global_mode.knownCategory(npc) then saved[#saved + 1] = npc end
	end
	return global_mode.convertExistingEnemies(controller, { npcs = saved })
end

--- Scan periodique : convertit les ennemis apparus APRES le chargement de la
-- map (npc_spawn declenches par triggers, renforts, scripts de map). Tous ces
-- spawns aboutissent a goon:makeActive -> world:addNPC (goon.lua:5108 /
-- world.lua:964), donc ils sont visibles dans les listes du world des la
-- frame suivante. Les NPC deja convertis (marque) ou deja trackes (zombies
-- spawnés par le mod) sont ignores : aucun doublon dans controller.zombies.
-- Sans objet si config.global.convertExistingNPCs est faux.
function global_mode.scanForNewEnemies(controller)
	local state = controller.globalState
	if not state then return nil end -- pas de mode global actif : rien a scanner
	local cfg = state.cfg or config.global
	if not cfg.convertExistingNPCs then return nil end
	local stats = global_mode.convertExistingEnemies(controller, { source = 'scan' })
	if stats.converted > 0 or stats.failed > 0 then
		dlog('scan ennemis : ' .. stats.converted .. ' converti(s), '
			.. stats.skippedTracked .. ' deja trackes, '
			.. stats.skippedAllies .. ' allies preserves, '
			.. stats.failed .. ' echec(s)')
	end
	return stats
end

--- Change l'ambiance musicale sur la playlist du mod.
-- APIs observees (world.lua child29:5538, setupMusicPlaylist) :
--   musicPlayback:setPlaylistCollection(id) puis
--   musicPlayback:setPlaylist(npcAlertnessStates:getHighestState(), true)
-- L'id de la playlist du mod est assigne par registerPlaylist
-- (music_playback_shared.lua child1:115 : PLAYLISTS[name] = id numerique).
--- @param name playlist du mod ; 'ds_ambience' par defaut
function global_mode.applyAmbiance(name)
	name = name or 'ds_ambience'
	local ok, err = pcall(function()
		if not (musicPlayback and musicPlayback.setPlaylistCollection) then
			error('musicPlayback:setPlaylistCollection absent')
		end
		local id = nil
		if musicPlayback.PLAYLISTS then
			id = musicPlayback.PLAYLISTS[name]
		end
		if not id then error('playlist ' .. name .. ' non enregistree') end
		-- La sauvegarde note le numéro de la dernière playlist demandée et plante au
		-- chargement s'il est inconnu (music_playback_thread_handler.lua:97), comme
		-- le nôtre tant que le mod n'a pas démarré. On y laisse celle du niveau.
		local levelID, levelName = musicPlayback.curPlaylistID, musicPlayback.curPlaylistName
		if levelID == id then levelID, levelName = nil, nil end
		musicPlayback:setPlaylistCollection(id)
		musicPlayback.curPlaylistID, musicPlayback.curPlaylistName = levelID, levelName
		local state = nil
		if npcAlertnessStates and npcAlertnessStates.getHighestState then
			state = npcAlertnessStates:getHighestState()
		end
		if state ~= nil and musicPlayback.setPlaylist then
			musicPlayback:setPlaylist(state, true)
		end
	end)
	if ok then
		dlog('ambiance : playlist ' .. name .. ' activee')
	else
		dlog('echec ambiance : ' .. tostring(err))
	end
	return ok
end

--- Cree une vraie caisse de munitions (ammo_pickup) a (x, y).
-- Sequence canonique observee (player_controller.lua ~12305, drop d'excedent) :
--   local o = objects.create('ammo_pickup')  -- DOT, 1 arg
--   o:setPos(x, y) ; o:assignID() ; o:setAmmo(ammoID, amount) ;
--   o:onPlacedIntoMap()
-- AUTOGRABBABLE=true (ammo_pickup.lua:40) ne suffit pas : le jeu ne ramasse seul
-- qu'avec son mutator « autograbammo » (difficulty.lua:755, object_selector.lua:734).
-- Sinon, c'est la touche d'interaction. Rend nil si la caisse n'est pas en place ;
-- elle ne reste alors pas a moitie creee sur la map.
function global_mode.placeCrate(x, y, ammoID, amount)
	local o
	local ok, obj = pcall(function()
		if not (objects and objects.create) then error('objects.create absent') end
		o = objects.create('ammo_pickup')
		if not o then error('create a retourne nil') end
		o:setPos(x, y)
		o:assignID()
		o:setAmmo(ammoID, amount)
		o:onPlacedIntoMap()
		return o
	end)
	if ok and obj then
		dlog('caisse placee @ ' .. math.floor(x) .. ',' .. math.floor(y)
			.. ' (' .. amount .. ' x ' .. tostring(ammoID) .. ')')
		return obj
	end
	dlog('echec placement caisse : ' .. tostring(obj))
	if o then pcall(function() o:remove() end) end
	return nil
end

--- Indique si un objet du world est encore actif. entity:remove() pose
-- `_isValid = false` (entity.lua child30), y compris lors d'un ramassage.
function global_mode.isObjectActive(obj)
	return obj ~= nil and obj._isValid ~= false
end

--- Retire de la liste de suivi les drops deja ramasses ou detruits.
function global_mode.pruneGroundDrops(state)
	if not state or not state.groundDrops then return end
	local active = {}
	for _, entry in ipairs(state.groundDrops) do
		if global_mode.isObjectActive(entry.obj) then
			active[#active + 1] = entry
		end
	end
	state.groundDrops = active
end

--- Fait expirer les drops visibles et libere leur place dans le plafond.
-- Si remove() echoue (ou ne invalide pas l'objet), une seule tentative est
-- journalisee. L'entree reste comptee dans le plafond : la retirer du suivi
-- alors que l'objet peut encore etre visible permettrait un depot illimite.
function global_mode.updateGroundDrops(controller, dt)
	local state = controller.globalState
	if not state then return end
	state.groundDrops = state.groundDrops or {}
	for _, entry in ipairs(state.groundDrops) do
		if global_mode.isObjectActive(entry.obj) and not entry.removeFailed then
			entry.timeLeft = (entry.timeLeft or (config.ammo.dropLifetime or 45)) - dt
			if entry.timeLeft <= 0 then
				local ok, err = pcall(function() entry.obj:remove() end)
				if not ok then
					entry.removeFailed = true
					dlog('echec suppression drop expire : ' .. tostring(err)
						.. ' — slot conserve, pas de retry par frame')
				elseif global_mode.isObjectActive(entry.obj) then
					entry.removeFailed = true
					dlog('suppression drop sans invalidation — slot conserve')
				end
			end
		end
	end
	global_mode.pruneGroundDrops(state)
end

--- Drop de mort realisable en caisse visible, avec plafond au sol.
-- Le compteur suit les objets actifs : un ramassage ou une expiration libere
-- immediatement une place, et un echec de creation ne consomme aucun slot.
function global_mode.placeDeathDrop(controller, x, y, ammoID, amount)
	local state = controller.globalState
	if not state then return nil end
	state.groundDrops = state.groundDrops or {}
	global_mode.pruneGroundDrops(state)
	local cap = config.global.maxGroundDrops or 12
	if #state.groundDrops >= cap then return nil end
	local obj = global_mode.placeCrate(x, y, ammoID, amount)
	if obj then
		state.groundDrops[#state.groundDrops + 1] = {
			obj = obj,
			timeLeft = config.ammo.dropLifetime or 45,
		}
	end
	return obj
end

--- Alerte les zombies autour d'un point (bruit de caisse ouverte).
-- APIs observees : npc:setSightPos(x, y) + npc:changeSuspicion(2)
-- (usage canonique walls.lua:1795-799, window brisee).
function global_mode.alertZombiesAround(controller, x, y, radius)
	local r2 = radius * radius
	local player = getPlayerActor and getPlayerActor() or nil
	for _, z in ipairs(controller.zombies) do
		local a = z.actor
		if a and a.getCenter then
			local ok, zx, zy = pcall(a.getCenter, a)
			if ok and zx and zy then
				local dx, dy = zx - x, zy - y
				if dx * dx + dy * dy <= r2 then
					if z.dormant == true or z.senses then
						-- Dormant ou calme : attire par le bruit de la caisse.
						pcall(function()
							if a.setSightPos then a:setSightPos(x, y) end
							if a.changeSuspicion then a:changeSuspicion(2) end
						end)
					else
						-- Éveillé : ni setSightPos ni suspicion vers le bruit. On
						-- réaffirme seulement la destination canonique du joueur.
						-- Si cette colle échoue, updateHorde réessaiera à la frame
						-- suivante ; jamais de repli fail-open vers (x, y).
						chasePlayer(controller, a, player)
					end
				end
			end
		end
	end
end

--- Embuscade au contact d'une caisse : fait apparaitre des zombies autour
-- et alerte ceux deja presents. Une seule fois par caisse.
function global_mode.triggerAmbush(controller, crate)
	if crate.triggered then return end
	crate.triggered = true
	local cfg = config.global.crates
	local state = controller.globalState
	local rng = state and state.rng or controller.rng
	local room = math.max(0, (config.global.maxAlive or 14) - #controller.zombies)
	local n = global_mode.ambushSize(rng, cfg, room)
	dlog('EMBUSCADE caisse @ ' .. math.floor(crate.x) .. ',' .. math.floor(crate.y)
		.. ' : ' .. n .. ' zombies')
	hud.message(loc('ds_msg_ambush', 'Embuscade !'), 3)
	audio_director.play('ds_spawn_distant', crate.x, crate.y)
	-- apparitions autour de la caisse
	for i = 1, n do
		local ang = (rng and rng() or 0.5) * 2 * math.pi
		local dist = 120 + (rng and rng() or 0.5) * ((cfg.ambushSpawnRadius or 350) - 120)
		local cx = crate.x + math.cos(ang) * dist
		local cy = crate.y + math.sin(ang) * dist
		local pt = global_mode.findPFPoint(crate.x, crate.y, cx, cy,
			config.global.pfScanRadius or 6)
		if pt then
			local cat = global_mode.pickCategory(rng, config.global.weights)
			controller:spawnZombieAt(cat, pt.x, pt.y)
		end
	end
	-- alerte des zombies deja presents (bruit)
	global_mode.alertZombiesAround(controller, crate.x, crate.y, cfg.alertRadius or 500)
end

--- Demarrage du mode global sur une map chargee (colle).
function global_mode.start(controller, mapID)
	local cfg = config.global
	dlog('=== MODE GLOBAL sur map ' .. tostring(mapID) .. ' ===')
	-- etat frais
	controller.globalState = global_mode.new(cfg, controller.rng)
	-- 1. conversion des NPC existants — TOUS les ennemis vanilla preplaces :
	-- CIBLAGE : flag de classe FIGHTER=true (goon.lua:84 ; pedestrian.lua:11
	-- et follower.lua:48 le surchargent a false bien que ces classes heritent
	-- de goon — verifie par desassemblage). Les ALLIES (bitmask de relation
	-- intersectant la faction PLAYER, actor.lua:416) ne sont JAMAIS convertis ;
	-- les civils et NPC de scenario ne le sont pas non plus par defaut (leur
	-- IA n'est pas une IA de chasse et la logique de campagne les concernant
	-- reste intacte). Option config.global.convertCivilians pour convertir
	-- aussi les civils/neutres — jamais les allies. Conversion EN PLACE :
	-- aucun NPC duplique. La boucle est factorisee dans
	-- convertExistingEnemies, reusee par le scan periodique de update() pour
	-- les ennemis apparus en cours de partie.
	if cfg.convertExistingNPCs then
		local stats = global_mode.convertExistingEnemies(controller, { source = 'start' })
		dlog('NPC convertis en zombies : ' .. stats.converted
			.. ' (civils ignores : ' .. stats.skippedCivilians
			.. ', allies ignores : ' .. stats.skippedAllies
			.. ', deja trackes : ' .. stats.skippedTracked
			.. ', morts ignores : ' .. stats.skippedDead
			.. ', echecs : ' .. stats.failed
			.. (stats.visualUnconfirmed > 0
				and (', visuel NON confirme : ' .. stats.visualUnconfirmed) or '')
			.. ')')
		controller:dbg('global_convert', stats.converted .. ' ennemis convertis en zombies', true)
	end
	-- 1bis. missions de campagne : autant d'infectés en plus, une seule fois.
	campaign.populate(controller)
	-- 2. ambiance musicale
	global_mode.applyAmbiance()
	-- 3. caisses d'armement : option historique désactivée par défaut ;
	-- les apparitions sont désormais exclusivement pilotées par Waves.
	if cfg.crates and cfg.crates.enabled then
		global_mode.placeCrates(controller)
	end
	-- 4. tracker anti-blocage + drops (economie de munitions partagee)
	if not controller.aiTracker then
		local zombie_ai = require('scripts/zombie_ai')
		controller.aiTracker = zombie_ai.new(config.ai)
	end
	if not controller.drops then
		local supply_drops = require('scripts/supply_drops')
		controller.drops = supply_drops.new(config.ammo, controller.rng)
	end
	-- 5. message d'entree en mode
	if not (hud.isZombie and hud.isZombie()) then -- mode Zombie : pas d'annonce
		hud.message(loc('ds_msg_global_mode', 'Zombie Mode - Intrabrainous — les infectes rodent'), 4)
	end
end

--- Place les caisses prevues par la configuration.
function global_mode.placeCrates(controller)
	local cfg = config.global.crates
	local state = controller.globalState
	local px, py = controller:getPlayerPos()
	if not px or not py then
		dlog('caisses annulees : position joueur inconnue')
		return
	end
	local angles = global_mode.planCrateAngles(controller.rng, cfg.count or 3)
	local ammoCfg = config.ammo
	for i, ang in ipairs(angles) do
		local dist = (cfg.minDist or 700)
			+ controller.rng() * ((cfg.maxDist or 1600) - (cfg.minDist or 700))
		local cx = px + math.cos(ang) * dist
		local cy = py + math.sin(ang) * dist
		local pt = global_mode.findPFPoint(px, py, cx, cy, config.global.pfScanRadius or 6)
		if pt then
			-- contenu alterne pistolet / fusil a pompe
			local ammoID, amount
			if i % 2 == 1 then
				ammoID, amount = ammoCfg.pistolAmmoID, (cfg.pistolAmmo or 34)
			else
				ammoID, amount = ammoCfg.shotgunAmmoID, (cfg.shotgunAmmo or 12)
			end
			local obj = global_mode.placeCrate(pt.x, pt.y, ammoID, amount)
			if obj then
				state.crates[#state.crates + 1] = {
					x = pt.x, y = pt.y, ammoID = ammoID, amount = amount,
					triggered = false, collected = false, obj = obj,
				}
			else
				dlog('caisse ' .. i .. ' : creation ammo_pickup echouee')
			end
		else
			dlog('caisse ' .. i .. ' : aucun point PF valide trouve')
		end
	end
	dlog('caisses placees : ' .. #state.crates .. '/' .. (cfg.count or 3))
end

--- Realise une demande du flux continu avec essais PF bornes et validation
-- de la distance APRES findPFPoint. Les embuscades de caisses n'utilisent
-- pas cette fonction : elles doivent justement apparaitre pres du joueur.
function global_mode.spawnContinuous(controller, req, px, py)
	local state = controller.globalState
	local cfg = state.cfg
	local pt, failures = global_mode.findSpawnPoint(controller, px, py,
		cfg.minSpawnDist or 600, cfg.maxSpawnDist or 1400, req.cand)
	state.spawnFailures = (state.spawnFailures or 0) + failures
	state.spawnFailureStreak = (state.spawnFailureStreak or 0) + failures
	if not pt then return nil end
	local entry = controller:spawnZombieAt(req.category, pt.x, pt.y)
	if not entry then
		state.spawnFailures = state.spawnFailures + 1
		state.spawnFailureStreak = state.spawnFailureStreak + 1
		return nil
	end
	-- Un succes retablit l'intervalle normal ; le total de diagnostic, lui,
	-- reste cumulatif pour le journal et les tests.
	state.spawnFailureStreak = 0
	return entry
end

--- Mise a jour du mode global (appelee par controller:update).
function global_mode.update(controller, dt)
	local state = controller.globalState
	if not state then return end
	local cfg = state.cfg
	local px, py = controller:getPlayerPos()
	-- 0. expiration et ramassages des drops visibles
	global_mode.updateGroundDrops(controller, dt)
	-- 0bis. scan periodique : convertit les ennemis apparus APRES le
	-- chargement (npc_spawn declenches, scripts de map — tous passent par
	-- world:addNPC). Avant le flux continu pour que les nouvelles conversions
	-- comptent dans le plafond des le meme frame. Intervalle lu sur
	-- cfg.convertScanInterval (defaut documente 1.0 s si absent, 0 = off).
	if global_mode.stepScan(state, dt, cfg.convertScanInterval) then
		global_mode.scanForNewEnemies(controller)
	end
	-- 1. ancien flux continu : strictement optionnel, désactivé en config.
	if cfg.continuousSpawns then
		local requests = global_mode.stepSpawn(state, dt,
			#controller.zombies + (controller.rising and controller.rising:count() or 0), px, py)
		if requests then
			for _, req in ipairs(requests) do
				global_mode.spawnContinuous(controller, req, px, py)
			end
		end
	end
	-- 2. surveillance des caisses : uniquement si l'option est réactivée.
	if cfg.crates and cfg.crates.enabled and px and py then
		local tr2 = ((cfg.crates and cfg.crates.triggerRadius) or 70) ^ 2
		for _, crate in ipairs(state.crates) do
			if not global_mode.isObjectActive(crate.obj) then
				crate.collected = true
			end
			if not crate.triggered and not crate.collected then
				local dx, dy = crate.x - px, crate.y - py
				if dx * dx + dy * dy <= tr2 then
					global_mode.triggerAmbush(controller, crate)
				end
			end
		end
	end
end

--- Remise a zero entre deux chargements de map.
function global_mode.reset(controller)
	global_mode.run = global_mode.run + 1
	controller.globalState = nil
	controller.categoryMix = nil
end

return global_mode
