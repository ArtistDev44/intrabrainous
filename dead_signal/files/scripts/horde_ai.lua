-- DEAD SIGNAL — IA de horde : réveil, comportement simplifié du goon, chasse et
-- place au contact, attaque et piles de ralentissement du joueur.
--
-- LOGIQUE PURE (testable sans le moteur) : ce module ne connaît ni le jeu
-- ni les acteurs pour sa partie décisnelle. Le contrôleur lui fournit les
-- positions, les stimuli sonores et les temps, et reçoit des décisions.
-- La colle moteur (fonctions glue*) est injectable/mockable : chaque fonction
-- prend ses acteurs en paramètre, protège chaque appel par pcall et ne
-- nécessite aucun global au chargement du module.
--
-- APIs moteur PROUVÉES par disassembly (_reference/tools/luajit_bc.py sur
-- _reference/game_extracted, dumps _reference/api_dump) :
--   - bruit   : noise:emit(x, y, radius, emitter, soundType) → chaque
--               récipiendaire reçoit onHearSound(x, y, radiusEntendu, type,
--               emitter, travel) (game/noise.lua, goon.lua:4664) ;
--   - réveil  : state:goToAlert() + setAlways(true) + setCanSearch(true) +
--               actor:changeSuspicion(2) (npc_spawn.lua, idle.lua:2335) ;
--   - chasse  : actor:setDestPos(gx, gy) en indices de GRILLE
--               (actor.grid:worldToGrid avant — idle.lua:2335, alert.lua:519).
--               setDestPos ne déduplique pas : base_goon_state:handleDestPosApproach
--               compare destPos/targetPos avant addToPathQueue (ligne 314) et
--               path_compute_queue réutilise une recherche active (ligne 119).
--               Le cache de cellule du mod évite les resets offsetIndex/reuseCounter
--               de destPosHandler.set à chaque frame ;
--   - melee   : actor:canPerformMelee() = meleeCooldown <= 0 (actor.lua:1647),
--               actor:canMelee() (actor.lua:1575), actor:performMelee() pose
--               meleeCooldown = timing.strike et meleeDamageDelay = timing.damage
--               (actor.lua:1621), updateMelee(dt) déclenche _performMelee quand
--               le délai expire (actor.lua:1771), _performMelee appelle
--               target:onHitMelee(self, dmg, dmgType, ...) (actor.lua:1709) ;
--   - joueur  : playerActor:onHitMelee(attacker, damage, damageType) appelle
--               takeDamage (player_controller.lua:4060) — hook d'impact réel ;
--               player.slowdown multiplie maxMoveSpeed dans updateMoveSpeed
--               (player_controller.lua:4352) et n'est recalculé que par
--               updateGearNoise (player_controller.lua:1903, RET0).
--
-- APPROXIMATIONS documentées :
--   - l'audition est modélisée par une distance euclidienne au stimulus :
--     le moteur atténue le rayon par raycast de murs (noise.lua wallAffector),
--     la colle ne reproduit pas cette atténuation ;
--   - le contact est modélisé par une distance au centre joueur : le moteur
--     utilise un raycast d'angle meleeAng dans _performMelee, qui reste la
--     autorité finale (les gardes canPerformMelee/canMelee ne sont jamais
--     contournées) ;
--   - le gate d'attaque du module ne fait que dédupliquer : la colle appelle
--     d'abord les gardes moteur, et noteContactAttack n'est appelé qu'après
--     un coup réellement parti — aucun cooldown ne s'ajoute à celui du moteur.
local horde_ai = {}

horde_ai.defaultCfg = {
	-- audition
	hearRadius = 600,          -- px : rayon d'un stimulus dont le rayon est absent
	-- attaque au contact
	contactRange = 36,         -- px : distance de contact (meleeRange moteur = 33)
	attackInterval = 1.0,      -- s : intervalle du gate anti-double (calé sur
	                           --     config.zombies.*.attackInterval à l'intégration)
	-- ralentissement du joueur
	slowDuration = 3.0,        -- s : durée d'une pile de ralentissement
	slowPerStack = 0.15,       -- fraction de vitesse retirée par pile active
	slowMax = 0.6,             -- plafond du cumul (fraction de vitesse retirée)
	slowMinMultiplier = 0.25,  -- plancher de vitesse restante (même si slowMax > 1)
}

local function copyCfg(cfg)
	local self = {}
	for k, v in pairs(horde_ai.defaultCfg) do self[k] = v end
	if cfg then for k, v in pairs(cfg) do self[k] = v end end
	return self
end

--- Crée un suivi de horde. cfg fusionne avec defaultCfg.
function horde_ai.new(cfg)
	local self = copyCfg(cfg)
	self.zombies = {}     -- id -> { x, y, awake, seq, attackInterval, nextAttackAt }
	self.seqCounter = 0   -- ordre d'enregistrement stable (déterminisme des tris)
	self.stacks = {}      -- sourceId -> expiresAt (ralentissement)
	return setmetatable(self, { __index = horde_ai })
end

-- ---------------------------------------------------------------------------
-- Enregistrement des zombies
-- ---------------------------------------------------------------------------

--- Enregistre un zombie (dormant par défaut).
-- @param id identifiant quelconque (table d'acteur en jeu, chaîne en test)
-- @param x, y position monde initiale (px)
-- @param opts table optionnelle : { awake = true, attackInterval = secondes }
-- Si l'id est déjà enregistré, seule sa position est mise à jour (l'état
-- éveillé/dormant et les gates sont conservés).
function horde_ai:register(id, x, y, opts)
	if id == nil then return nil end
	local z = self.zombies[id]
	if z then
		z.x, z.y = x, y
		return z
	end
	self.seqCounter = self.seqCounter + 1
	z = {
		x = x, y = y,
		awake = opts and opts.awake == true or false,
		seq = self.seqCounter,
		attackInterval = opts and tonumber(opts.attackInterval) or nil,
		nextAttackAt = 0,
		awakeAt = nil,
	}
	self.zombies[id] = z
	return z
end

--- Met à jour la position d'un zombie enregistré (pour les distances).
function horde_ai:updatePosition(id, x, y)
	local z = self.zombies[id]
	if not z then return false end
	z.x, z.y = x, y
	return true
end

--- Oublie un zombie (mort, retiré).
-- Les piles de ralentissement déjà posées par ses impacts NE sont pas
-- retirées : l'effet d'un impact continue jusqu'à son expiration.
function horde_ai:forget(id)
	if self.zombies[id] == nil then return false end
	self.zombies[id] = nil
	return true
end

--- Réinitialise tout (nouvelle run) : zombies, gates et piles.
function horde_ai:reset()
	self.zombies = {}
	self.seqCounter = 0
	self.stacks = {}
end

function horde_ai:isAwake(id)
	local z = self.zombies[id]
	return z ~= nil and z.awake == true
end

function horde_ai:awakeCount()
	local n = 0
	for _, z in pairs(self.zombies) do
		if z.awake then n = n + 1 end
	end
	return n
end

function horde_ai:count()
	local n = 0
	for _ in pairs(self.zombies) do n = n + 1 end
	return n
end

-- ---------------------------------------------------------------------------
-- Audition : dormant -> éveillé par stimulus sonore (réveil unique)
-- ---------------------------------------------------------------------------

--- Soumet un stimulus sonore à un zombie.
-- @param sx, sy position du bruit (px)
-- @param radius rayon entendu (px) ; nil -> cfg.hearRadius
-- @param now temps courant (s), mémorisé pour information
-- @return true UNIQUEMENT si cet appel provoque la transition dormant->éveillé.
-- Un zombie déjà éveillé, hors de portée, inconnu, ou un rayon <= 0
-- retournent false. APPROXIMATION : distance euclidienne, sans atténuation
-- murs (le moteur l'applique dans noise:emit avant de délivrer le son).
function horde_ai:hearStimulus(id, sx, sy, radius, now)
	local z = self.zombies[id]
	if not z or z.awake then return false end
	local r = tonumber(radius) or self.hearRadius
	if type(sx) ~= 'number' or type(sy) ~= 'number' or r <= 0 then return false end
	if type(z.x) ~= 'number' or type(z.y) ~= 'number' then return false end
	local dx, dy = sx - z.x, sy - z.y
	if dx * dx + dy * dy > r * r then return false end
	z.awake = true
	z.awakeAt = now
	return true
end

--- Soumet un stimulus à TOUS les zombies enregistrés.
-- @return liste des ids qui vient de s'éveiller (ordre d'enregistrement),
--         vide si aucun réveil.
function horde_ai:hearStimulusAll(sx, sy, radius, now)
	local woke = {}
	-- tri par seq pour un ordre déterministe quelle que soit l'itération pairs
	local order = {}
	for id, z in pairs(self.zombies) do
		order[#order + 1] = { id = id, seq = z.seq }
	end
	table.sort(order, function(a, b) return a.seq < b.seq end)
	for _, e in ipairs(order) do
		if self:hearStimulus(e.id, sx, sy, radius, now) then
			woke[#woke + 1] = e.id
		end
	end
	return woke
end

-- ---------------------------------------------------------------------------
-- Chasse directe : la position ACTUELLE du joueur, individuellement
-- ---------------------------------------------------------------------------

--- Destination de chasse.
-- Tout zombie connu et ÉVEILLÉ reçoit EXACTEMENT la position actuelle du
-- joueur, seul ou à plusieurs ; le pathfinding moteur calcule le chemin.
-- @param px, py position monde actuelle du joueur (px)
-- @return px, py — ou nil si le zombie est inconnu/dormant ou si la position
--         du joueur est invalide.
function horde_ai:chaseTarget(id, px, py)
	local z = self.zombies[id]
	if not z or not z.awake then return nil end
	if type(px) ~= 'number' or type(py) ~= 'number' then return nil end
	return px, py
end

--- Ramène un angle dans [-pi, pi].
local function signedAngle(a)
	return math.atan2(math.sin(a), math.cos(a))
end

-- ---------------------------------------------------------------------------
-- Vue : portée et cône (logique pure), le lancer de rayon est une colle
-- ---------------------------------------------------------------------------

--- Le joueur est-il à portée et dans le cône de vue ?
-- @param angle direction du regard en radians ; nil = regard inconnu : refusé
--        dans un cône, accepté à 360° (un cercle plein n'a pas de direction
--        qui pourrait exclure le joueur)
-- @param opts range, halfFov (radians), touch (distance où le cône est ignoré)
function horde_ai.inSightCone(zx, zy, angle, px, py, opts)
	local dx, dy = px - zx, py - zy
	local d2 = dx * dx + dy * dy
	if d2 <= opts.touch * opts.touch then return true end
	if d2 > opts.range * opts.range then return false end
	if type(angle) ~= 'number' then return (opts.halfFov or 0) >= math.pi - 1e-6 end
	return math.abs(signedAngle(math.atan2(dy, dx) - angle)) <= opts.halfFov
end

-- ---------------------------------------------------------------------------
-- Attaque au contact : gate anti-double SANS attente ajoutée
-- ---------------------------------------------------------------------------

--- Le zombie peut-il frapper MAINTENANT ? (aucun effet de bord)
-- Conditions : connu, éveillé, distance <= contactRange, gate expiré.
-- Le gate est initialisé à 0 : le PREMIER contact est franchi immédiatement
-- (aucune attente injustifiée). La colle moteur reste l'autorité finale
-- (canPerformMelee/canMelee du moteur ne sont jamais contournés).
function horde_ai:canContactAttack(id, dist, now)
	local z = self.zombies[id]
	if not z or not z.awake then return false end
	if type(dist) ~= 'number' or dist > self.contactRange then return false end
	return (tonumber(now) or 0) >= (z.nextAttackAt or 0)
end

--- Consomme le gate après un coup réellement parti (appelé par la colle
-- uniquement après succès de performMelee moteur).
-- @return l'intervalle appliqué (secondes).
function horde_ai:noteContactAttack(id, now)
	local z = self.zombies[id]
	if not z then return 0 end
	local interval = z.attackInterval or self.attackInterval
	z.nextAttackAt = (tonumber(now) or 0) + interval
	return interval
end

--- Commodité : canContactAttack puis noteContactAttack si vrai.
-- @return true si le coup est autorisé MAINTENANT (et le gate consommé).
function horde_ai:tryContactAttack(id, dist, now)
	if not self:canContactAttack(id, dist, now) then return false end
	self:noteContactAttack(id, now)
	return true
end

--- Fixe l'intervalle d'attaque propre à un zombie (par catégorie).
function horde_ai:setAttackInterval(id, interval)
	local z = self.zombies[id]
	if not z then return false end
	z.attackInterval = tonumber(interval)
	return true
end

-- ---------------------------------------------------------------------------
-- Piles de ralentissement du joueur
-- ---------------------------------------------------------------------------

--- Ajoute (ou rafraîchit) la pile d'une source d'impact.
-- Une pile PAR SOURCE : un même zombie qui frappe à nouveau rafraîchit sa
-- pile au lieu de l'empiler ; des zombies DIFFÉRENTS simultanés cumulent.
-- @return le nombre de piles actives après l'ajout.
function horde_ai:addSlowStack(sourceId, now)
	if sourceId ~= nil and self.slowDuration > 0 then
		self.stacks[sourceId] = (tonumber(now) or 0) + self.slowDuration
	end
	return self:slowStackCount(now)
end

--- Retire la pile d'une source (inutile en pratique : expiration naturelle).
function horde_ai:removeSlowStack(sourceId)
	if self.stacks[sourceId] == nil then return false end
	self.stacks[sourceId] = nil
	return true
end

--- Nombre de piles actives à l'instant now (expirées exclues).
function horde_ai:slowStackCount(now)
	local t = tonumber(now) or 0
	local n = 0
	for _, expiresAt in pairs(self.stacks) do
		if expiresAt > t then n = n + 1 end
	end
	return n
end

--- Multiplicateur de vitesse du joueur à l'instant now :
-- max(slowMinMultiplier, 1 - min(slowMax, slowPerStack * pilesActives)).
-- 1.0 quand aucune pile n'est active.
function horde_ai:getSlowMultiplier(now)
	local n = self:slowStackCount(now)
	local raw = self.slowPerStack * n
	if raw > self.slowMax then raw = self.slowMax end
	local mult = 1 - raw
	if mult < self.slowMinMultiplier then mult = self.slowMinMultiplier end
	return mult
end

--- Expire explicitement les piles arrivées à échéance (expiresAt <= now).
-- @return le nombre de piles retirées.
function horde_ai:update(now)
	local t = tonumber(now) or 0
	local removed = 0
	for sourceId, expiresAt in pairs(self.stacks) do
		if expiresAt <= t then
			self.stacks[sourceId] = nil
			removed = removed + 1
		end
	end
	return removed
end

--- Efface toutes les piles (fin de run, mort du joueur).
function horde_ai:clearSlow()
	self.stacks = {}
end

-- ---------------------------------------------------------------------------
-- Colle moteur (injectable / mockable) — APIs prouvées citées en tête de
-- fichier. Chaque fonction protège ses appels par pcall et retourne un
-- booléen de succès ; aucun global n'est requis au chargement.
-- ---------------------------------------------------------------------------

--- Lit une méthode de position sans laisser une erreur moteur casser la chasse.
local function readPlayerMethod(player, name)
	if type(player[name]) ~= 'function' then return nil, nil end
	local ok, x, y = pcall(player[name], player)
	if ok and type(x) == 'number' and type(y) == 'number' then
		return x, y
	end
	return nil, nil
end

--- Position canonique du joueur pour TOUTE la chasse directe.
-- Ordre de repli documenté : getCenter(), puis getPos(), puis les champs x/y.
-- Une méthode absente, en erreur ou retournant des valeurs non numériques
-- passe au repli suivant. Aucune autre API moteur n'est supposée exister.
function horde_ai.canonicalPlayerPos(player)
	if type(player) ~= 'table' then return nil, nil end
	local x, y = readPlayerMethod(player, 'getCenter')
	if x ~= nil then return x, y end
	x, y = readPlayerMethod(player, 'getPos')
	if x ~= nil then return x, y end
	if type(player.x) == 'number' and type(player.y) == 'number' then
		return player.x, player.y
	end
	return nil, nil
end

--- Conversion monde -> CELLULE de grille, sans écrire la destination.
-- API moteur prouvée (idle.lua:2335) : setDestPos attend des indices de grille.
-- Repli sur la grille du sol du world si l'acteur n'expose pas npc.grid.
function horde_ai.worldToGridCell(npc, x, y)
	if not npc or type(x) ~= 'number' or type(y) ~= 'number' then return nil, nil end
	local grid = npc.grid
	if not (grid and grid.worldToGrid) then
		local world = game and game.worldObject
		if not (world and world.getFloorTileGrid) then return nil, nil end
		local found, floor = pcall(world.getFloorTileGrid, world)
		grid = found and floor or nil
		if not (grid and grid.worldToGrid) then return nil, nil end
	end
	local ok, gx, gy = pcall(grid.worldToGrid, grid, x, y)
	if not ok or type(gx) ~= 'number' or type(gy) ~= 'number' then return nil, nil end
	return gx, gy
end

--- Écriture brute d'une destination monde via le pathfinding moteur.
-- `cellX/cellY` sont optionnels : le cache les fournit pour éviter une seconde
-- conversion. setDestPos NE déduplique PAS et destPosHandler.set remet à zéro
-- offsetIndex/reuseCounter ; les appelants répétés doivent donc utiliser la
-- variante cachée ci-dessous. La déduplication du FULL pathfinding appartient
-- à base_goon_state.handleDestPosApproach et à path_compute_queue.
function horde_ai.glueSetDest(npc, x, y, cellX, cellY)
	if not npc or not npc.setDestPos
		or type(x) ~= 'number' or type(y) ~= 'number' then return false end
	local gx, gy = cellX, cellY
	if type(gx) ~= 'number' or type(gy) ~= 'number' then
		gx, gy = horde_ai.worldToGridCell(npc, x, y)
	end
	if type(gx) ~= 'number' or type(gy) ~= 'number' then return false end
	return pcall(function() npc:setDestPos(gx, gy) end)
end

local function readTargetPos(npc)
	if type(npc.getTargetPos) ~= 'function' then return false, nil, nil end
	local ok, tx, ty = pcall(npc.getTargetPos, npc)
	return ok, tx, ty
end

local function directChaseState(npc)
	local state = npc.__dsDirectChase
	if type(state) ~= 'table' then
		state = { gx = nil, gy = nil, targetConfirmed = false, forceNext = true }
		npc.__dsDirectChase = state
	end
	return state
end

--- Réassertion cachée par CELLULE, portée par l'instance du zombie.
-- Écrit setDestPos uniquement si la cellule change, si `force` est vrai, ou si
-- un targetPos précédemment confirmé redevient nil. Avant la première
-- confirmation moteur, targetPos=nil n'est PAS une invalidation : cela évite un
-- appel à chaque frame pendant que base_goon_state consomme la destination.
-- Un targetPos DIFFÉRENT n'est pas une invalidation non plus : quand la cellule
-- du joueur est impraticable, alert.onPathfindFailed décale la destination
-- (destPosHandler.adjust). La réécrire remettait offsetIndex à zéro, donc le
-- décalage n'aboutissait jamais et toute la horde restait sur place.
-- Si getTargetPos est absent ou en erreur, seuls changement de cellule et force
-- sont détectables ; cette limite ne provoque pas de spam.
-- @return true si la destination est posée ou déjà valide dans le cache, puis
--         true si setDestPos a réellement été appelé.
function horde_ai.glueSetDestCached(npc, x, y, force)
	if not npc or not npc.setDestPos
		or type(x) ~= 'number' or type(y) ~= 'number' then return false end
	local gx, gy = horde_ai.worldToGridCell(npc, x, y)
	if type(gx) ~= 'number' or type(gy) ~= 'number' then return false end
	local state = directChaseState(npc)
	if force then state.forceNext = true end

	local readOk, tx, ty = readTargetPos(npc)
	local targetMatches = readOk and tx == gx and ty == gy
	if targetMatches then state.targetConfirmed = true end
	local invalidated = readOk and state.targetConfirmed and tx == nil
	local cellChanged = state.gx ~= gx or state.gy ~= gy
	if not state.forceNext and not cellChanged and not invalidated then
		return true, false
	end

	local ok = horde_ai.glueSetDest(npc, x, y, gx, gy)
	if not ok then
		state.forceNext = true -- nouvel essai à la frame suivante, sans timer
		return false
	end
	state.gx, state.gy = gx, gy
	state.targetConfirmed = targetMatches
	state.forceNext = false
	return true, true
end

--- Réassure la destination de chasse avec la coordonnée canonique joueur.
-- Point commun à glueWake, au contrôleur et aux chemins de mode global.
-- `force` est réservé au réveil/à unblock ; le cache est partagé par instance.
function horde_ai.glueChasePlayer(npc, player, force)
	local x, y = horde_ai.canonicalPlayerPos(player)
	if type(x) ~= 'number' or type(y) ~= 'number' then return false end
	return horde_ai.glueSetDestCached(npc, x, y, force)
end

-- ---------------------------------------------------------------------------
-- Comportement : « aux aguets » (sens du jeu) ou « en chasse »
-- ---------------------------------------------------------------------------
-- npc.__dsSenses vrai : au repos ou en ronde tant qu'il n'a rien perçu. Aucune
-- réaction graduelle : ni soupçon, ni sursaut, ni regard autour, ni icône. Vu, le
-- joueur est chassé dès l'image même (controller:updateSenses) ; un bruit le met
-- aussitôt en marche (controller:investigate) ; arrivé sans rien voir, il reprend
-- son repos. Les réactions humaines (radio, alliés, cadavres...) sont coupées aussi.
-- npc.__dsSenses faux : en chasse, il court vers le joueur, rien d'autre.
-- Toutes les surcharges sont posées sur l'INSTANCE : actor.getStateObject
-- (actor.lua:894) instancie chaque état pour un seul acteur, les tables de
-- classe partagées avec les goons vanilla ne sont jamais touchées.

--- États « mentaux » du goon, tous sans objet pour un zombie. Une transition
-- vers l'un d'eux est remplacée par l'alerte (éveillé) ou refusée (endormi).
-- goon_combat en fait partie : sans arme, son update part aussitôt en peur.
local MENTAL_STATES = {}
for id in ([[
	goon_idle goon_idle_following goon_idle_interacting goon_idle_security_cameras
	goon_idle_sitting goon_idle_sitting_down goon_move_to_interact goon_suspicion
	goon_alert_conversation goon_alert_following goon_alert_move_to_poi
	goon_alert_move_to_route goon_alert_patrolling goon_avoid_fire goon_combat
	goon_combat_camp_closet goon_combat_camp_vent goon_combat_cover
	goon_combat_cover_peek goon_combat_cover_return goon_combat_upgrade_weapon
	goon_conversation goon_fear goon_fear_run_to_cover goon_fear_run_to_weapon
	goon_frustrated goon_investigate_body goon_investigating_camera
	goon_look_around goon_panic_blindfire goon_radio_in goon_run_from_grenade
	goon_scared goon_startled_combat goon_wait_for_grenade
]]):gmatch('%S+') do
	MENTAL_STATES[id] = true
end

--- États subis par le corps : ils vont jusqu'à leur terme. Les interrompre
-- casse la physique : goon_combat_tripped rend le corps statique et seul
-- goon_combat_tripped_get_up.onLeave le rend de nouveau dynamique.
local PHYSICAL_STATES = {}
for id in ([[
	goon_burning goon_choked goon_combat_get_up goon_combat_tripped
	goon_combat_tripped_get_up goon_dead goon_dizzy goon_fear_get_up
	goon_flashbanged goon_frustrated_get_up goon_hit_by_object goon_idle_get_up
	goon_alert_get_up goon_suspicion_get_up goon_investigate_body_get_up
	goon_investigate_camera_get_up goon_receive_throat_cut goon_subdued
	goon_tazed goon_waking_up
]]):gmatch('%S+') do
	PHYSICAL_STATES[id] = true
end

--- États propres aux humains : refusés à un zombie aux aguets.
local HUMAN_STATES = {}
for id in ([[
	goon_idle_following goon_idle_interacting goon_idle_security_cameras
	goon_move_to_interact goon_alert_conversation goon_alert_following
	goon_avoid_fire goon_conversation goon_investigate_body
	goon_investigating_camera goon_radio_in goon_run_from_grenade
	goon_wait_for_grenade
]]):gmatch('%S+') do
	HUMAN_STATES[id] = true
end

--- Temps d'arrêt du goon : doute et regard autour. Un zombie n'y reste pas : la
-- transition est laissée au jeu (il appelle aussitôt des méthodes du nouvel état),
-- mais la première mise à jour le renvoie au repos.
local PAUSE_STATES = { goon_suspicion = true, goon_look_around = true }

--- États où le jeu envoie un goon qui attaque, sursaute ou fuit. Un zombie aux
-- aguets y répond par detect() : la chasse s'il voit le joueur, sinon la fouille.
local ATTACK_STATES = {}
for id in ([[
	goon_combat goon_combat_camp_closet goon_combat_camp_vent goon_combat_cover
	goon_combat_cover_peek goon_combat_cover_return goon_combat_upgrade_weapon
	goon_fear goon_fear_run_to_cover goon_fear_run_to_weapon goon_frustrated
	goon_panic_blindfire goon_scared goon_startled_combat
]]):gmatch('%S+') do
	ATTACK_STATES[id] = true
end

--- Réactions humaines, coupées dans tous les cas : chaque zombie réagit seul.
-- getReactOfflimits : un zombie ne tolère le joueur dans aucune zone.
-- onHearBait passe au combat puis appelle une méthode du seul état combat
-- (base_goon_state.lua:513) : un leurre est ici un bruit comme un autre.
local HUMAN_REACTIONS = {
	'goToInvestigateBody', '_goToInvestigateBody', '_goToInvestigateCamera',
	'goToRunFromGrenade', 'goToAvoidFire', 'onCombatWarned', 'onFearWarned',
	'onSuspicionWarned', 'onSeenBlood', 'onSeeAllyDie', 'onSeeAllyUnconscious',
	'onLampBusted', 'onReactLowVisibility', 'attemptReactVisibility',
	'attemptFindDisabledLamps', 'onGlassStateChanged', 'onSecurityCameraAlert',
	'processDoorStare', 'attemptRequestFollow', 'attemptStartConversation',
	'scanForBodies', 'queryAllies', 'makeNearbyGoonsWait', 'canTalkTo',
	'canBeQueried', 'canQueryAllies', 'canFollow', 'respondToBackup',
	'openRadio', 'closeRadio', 'getReactOfflimits', 'startLightInteractionTask',
	'onHearBait',
	-- Temps morts : coup d'œil vers une balle, le noir ou une porte.
	'onVisibilityChanged', 'onBulletFlyby', 'onBulletLandNearby', 'attemptStare',
}

--- Réactions coupées pendant la chasse seulement : surprise, soupçon, fouille,
-- regards et pas de côté quand deux zombies se frôlent.
local CHASE_SILENCED = {
	'goToSuspicion', 'goToLookAround', 'handleActorCollision',
	-- Un bruit déjà en attente (goon.lua:4664) est délivré après le début de la
	-- chasse, sans repasser par le filtre du contrôleur.
	'onHearSound', 'onHearGunfire', 'onHearMelee', 'onHearDoorbash',
	-- setSightPos / setHearPos (leurre du mod Drone, vitre brisée, caisse) : sans cela
	-- goon_alert repart vers ce point et le cache de cellule ne le voit pas.
	'onSightPosChanged', 'onHearPosChanged',
	-- alert.onSightHitPlayer retire toutes les tâches (porte en cours
	-- d'ouverture) avant de passer au combat : inutile, le joueur est connu.
	'onSightHitPlayer',
}

--- Passages à l'attaque ou au sursaut. Toujours une réponse « faux » : après un
-- goToStartle accepté, idle.lua:2218 appelle une méthode du seul état sursaut.
local ATTACK_REACTIONS = {
	'goToStartle', '_goToStartle', 'goToPanicBlindfire', 'goToFrustration',
	'_goToCombat',
}

--- Bruits forts : la réaction du jeu répond « vrai » dès qu'elle a demandé le
-- sursaut, et l'appelant renvoie alors le bruit à actor:getState()
-- (alert.lua:552, idle.lua:2288). Le sursaut étant refusé, l'état n'a pas
-- changé et se rappelait sans fin (dépassement de pile).
local LOUD_REACTIONS = { 'onHearGunfire', 'onHearMelee', 'onHearDoorbash' }

local SILENCED_ICONS = {
	'displayStartled', 'displaySighting', 'displayStress', 'displayAlert',
	'displayDetection',
}

--- États physiques tenus par le joueur ou mortels : aucune durée maximale.
local HELD_STATES = {
	goon_burning = true, goon_choked = true, goon_dead = true,
	goon_receive_throat_cut = true, goon_subdued = true,
}

local function refuse() return false end

local function silence(target, names)
	if type(target) ~= 'table' then return end
	for _, name in ipairs(names) do
		if type(target[name]) == 'function' then target[name] = refuse end
	end
end

--- Comme silence, mais la fonction du jeu reste active aux aguets.
local function silenceInChase(npc, target, names)
	if type(target) ~= 'table' then return end
	for _, name in ipairs(names) do
		local original = target[name]
		if type(original) == 'function' then
			target[name] = function(...)
				if npc.__dsSenses then return original(...) end
				return false
			end
		end
	end
end

--- « Vrai » seulement si l'état a réellement changé ou si la chasse a commencé.
-- Sinon l'appelant poursuit : le zombie va fouiller à l'endroit du bruit.
local function answerTruthfully(npc, state)
	for _, name in ipairs(LOUD_REACTIONS) do
		local original = state[name]
		if type(original) == 'function' then
			state[name] = function(self, ...)
				local reacted = original(self, ...)
				if not npc.__dsSenses then return reacted end
				return reacted and npc:getState() ~= self or false
			end
		end
	end
end

local function callFlag(npc, name)
	if type(npc[name]) ~= 'function' then return false end
	local ok, value = pcall(npc[name], npc)
	return ok and value == true
end

local function hasPath(npc)
	if type(npc.getPath) ~= 'function' then return false end
	local ok, path = pcall(npc.getPath, npc)
	return ok and type(path) == 'table' and #path > 0
end

--- Identifiant de l'état courant, ou nil.
function horde_ai.stateID(npc)
	if not npc or type(npc.getState) ~= 'function' then return nil end
	local ok, state = pcall(npc.getState, npc)
	return ok and type(state) == 'table' and state.id or nil
end

--- Le zombie subit-il son corps (à terre, en feu, assommé...) ?
function horde_ai.isPhysicalState(id)
	return PHYSICAL_STATES[id] == true
end

--- Un état physique qui devrait finir seul (chute, relevé, étourdissement...).
function horde_ai.isPassingState(id)
	return PHYSICAL_STATES[id] == true and not HELD_STATES[id]
end

--- Aveuglé par une grenade éclair ou en train de suffoquer dans le gaz (états du jeu).
-- Rien ne l'en sort avant la fin : ni bruit (à commencer par celui de la grenade, porté à
-- 900 px), ni ordre de chasse, ni balle. Voir setState dans glueSimplify.
function horde_ai.isStunned(npc)
	local id = horde_ai.stateID(npc)
	if id == 'goon_dizzy' then return true end
	return id == 'goon_flashbanged' and (tonumber(npc:getState().time) or 0) > 0
end

--- Remet le corps debout et mobile. Répare un zombie sorti de
-- goon_combat_tripped sans être passé par l'état de relevé : son corps restait
-- statique, donc immobile à vie malgré un état et un chemin corrects.
local function standUp(npc)
	if npc.makeDynamic then npc:makeDynamic() end
	if npc.setStandState and actor and actor.POSITION_STATE then
		npc:setStandState(actor.POSITION_STATE.STAND)
	end
	if npc.avatar and npc.avatar.setSectionState and playerAvatar and playerAvatar.SECTIONS then
		npc.avatar:setSectionState(playerAvatar.SECTIONS.LEGS, true)
	end
	if npc.playNormalAnimation then npc:playNormalAnimation() end
end

--- Passe un zombie en alerte sans demander l'avis de l'état courant.
-- Plusieurs états neutralisent goToAlert (goon_combat_tripped_get_up:28,
-- goon_flashbanged:77, goon_avoid_fire:135) : y passer laisserait le zombie
-- bloqué, d'où l'écriture directe avec setState.
local function forceAlert(npc)
	if type(npc.getStateObject) ~= 'function' or type(npc.setState) ~= 'function' then
		return false
	end
	local alert = npc:getStateObject(npc.ALERT_STATE or 'goon_alert')
	local current = npc:getState()
	if not alert or current == alert then return false end
	-- Assis : l'animation du jeu le lève et l'écarte du siège. Mis en alerte tel quel, il restait
	-- figé dans son siège (corps statique) jusqu'au garde-fou.
	if type(current) == 'table' and current.id == 'goon_idle_sitting' and current.object
		and type(current.goToAlert) == 'function' then
		current:goToAlert()
		return npc:getState() ~= current
	end
	npc:setState(alert)
	if npc:getState() ~= alert and horde_ai.isStunned(npc) then return false end
	-- « always » empêche tout retour au calme (alert.lua:834).
	if alert.setAlways then alert:setAlways(not npc.__dsSenses) end
	if alert.setCanSearch then alert:setCanSearch(true) end
	return true
end

--- Met en marche (goon_alert) un zombie aux aguets qui va à une fenêtre.
function horde_ai.glueWalk(npc)
	return pcall(function()
		if horde_ai.isStunned(npc) then return end
		if horde_ai.stateID(npc) ~= 'goon_alert' then forceAlert(npc) end
		if npc.setCanUsePath then npc:setCanUsePath(true) end
		local state = npc.getState and npc:getState()
		if state and state.tasksPresent and state.removeAllTasks then state:removeAllTasks(true) end
	end)
end

--- Remplace goToFear. Un goon sans arme y aboutit à la fin de chaque état
-- physique (base_goon_state.goToCombat:1189) : c'est la sortie vers la chasse.
local function leaveState(state, npc)
	if callFlag(npc, 'isDead') or callFlag(npc, 'isUnconscious') then return false end
	if state.id == 'goon_combat_tripped' then return false end
	if type(state.getUpTime) == 'number' and state.getUpTime > 0 then return false end
	if npc.__dsDormant then
		-- Un endormi bousculé retourne à son immobilité, pas à la chasse.
		if not PHYSICAL_STATES[state.id] then return false end
		return npc:setState(npc:getStateObject(npc.IDLE_STATE or 'goon_idle'))
	end
	return forceAlert(npc)
end

--- Un zombie aux aguets passe à l'attaque : npc.__dsOnDetect (contrôleur) lance
-- la chasse si le joueur est réellement visible. Sinon (bruit fort, balle
-- perdue) il part fouiller : la destination déjà posée par le jeu est le bruit.
-- @param reason 'contact' : le joueur le touche, inutile de le voir.
local function detect(npc, reason)
	if callFlag(npc, 'isDead') or callFlag(npc, 'isUnconscious') then return false end
	if type(npc.__dsOnDetect) == 'function' then
		local ok, hunting = pcall(npc.__dsOnDetect, npc, reason)
		if ok and hunting then return false end
	end
	local id = horde_ai.stateID(npc)
	if id ~= 'goon_alert' and not PHYSICAL_STATES[id] then
		-- goToAlert de l'état : un ennemi assis se lève au lieu de glisser.
		local state = npc:getState()
		if type(state.goToAlert) == 'function' then state:goToAlert() else forceAlert(npc) end
	end
	return false
end

--- Mise à jour réduite de goon_alert : porte en cours, sinon suivre la destination.
-- Remplace alert.update (alert.lua:367) et ses fouilles, regards, discussions,
-- demandes d'escorte et attentes. pathHold garde la cadence vanilla des
-- nouveaux calculs de chemin, sans jamais retenir un zombie sans chemin.
local function chaseUpdate(npc)
	return function(state, dt)
		if state.handleAvatarAnimation then state:handleAvatarAnimation() end
		if state.updateTasks and state:updateTasks(dt) then return end
		-- Aux aguets en route : il continue de regarder (alert.update du jeu le faisait là).
		if npc.__dsSenses and state.checkVisionEnemies then
			if npc.getWasInSight then state.wasInSight = npc:getWasInSight() end
			state:checkVisionEnemies()
		end
		local hold = tonumber(state.pathHold) or 0
		if hold > 0 then
			state.pathHold = hold - (tonumber(dt) or 0)
			if hasPath(npc) then return end
		end
		if state.handleDestPosApproach then state:handleDestPosApproach() end
	end
end

--- Assis : aveuglé, électrisé ou tué, le jeu le posait d'un coup devant son siège (44 px,
-- idle_sitting.lua:109, 132 et 137). Il y glisse (scripts/pace.lua).
local SEATED = { goon_idle_sitting = true, goon_idle_sitting_down = true }

local function leaveSeatSmoothly(npc, state)
	for _, name in ipairs({ 'onFlashbanged', 'onHitTaser', '_adjustActorPosition' }) do
		local original = state[name]
		if type(original) == 'function' then
			state[name] = function(...)
				local x, y = npc.x, npc.y
				local answer = original(...)
				local tx, ty = npc.x, npc.y
				if x and tx and math.abs(tx - x) + math.abs(ty - y) > 4 then
					pcall(function()
						npc:setPos(x, y)
						if not require('scripts/pace').glide(npc, tx, ty) then npc:setPos(tx, ty) end
					end)
				end
				return answer
			end
		end
	end
end

local function simplifyState(npc, state)
	if type(state) ~= 'table' or state.__dsSimple then return end
	if state.id == 'goon_dead' or state.id == 'goon_choked' then return end
	state.__dsSimple = true
	if SEATED[state.id] then leaveSeatSmoothly(npc, state) end
	-- zombie_types.protectState poserait un goToFear qui repasse par goToAlert.
	state.__dsZombieProtected = true
	silence(state, HUMAN_REACTIONS)
	answerTruthfully(npc, state)
	silenceInChase(npc, state, CHASE_SILENCED)
	for _, name in ipairs(ATTACK_REACTIONS) do
		if type(state[name]) == 'function' then
			state[name] = function() return npc.__dsSenses and detect(npc) or false end
		end
	end
	local function attack(self)
		if npc.__dsSenses and not npc.__dsDormant then
			local answer = detect(npc)
			-- Fin d'un étourdissement ou d'un relevé sans joueur en vue : detect ne change rien
			-- à un état physique, et le zombie y restait figé jusqu'au garde-fou (8 s).
			if npc.__dsSenses and npc:getState() == self and horde_ai.isPassingState(self.id)
				and self.id ~= 'goon_combat_tripped' and not horde_ai.isStunned(npc)
				and (tonumber(self.getUpTime) or 0) <= 0 and not callFlag(npc, 'isDead')
				and not callFlag(npc, 'isUnconscious') then
				npc:setState(npc:getStateObject(npc.IDLE_STATE or 'goon_idle'))
			end
			return answer
		end
		return leaveState(self, npc)
	end
	state.goToFear, state.goToCombat = attack, attack
	if type(state.handlePlayerCollision) == 'function' then
		state.handlePlayerCollision = function()
			return npc.__dsSenses and detect(npc, 'contact') or false
		end
	end
	if type(state.setAlways) == 'function' then
		-- idle.onHearGunfire (ligne 2304) rend l'alerte définitive après un tir.
		local setAlways = state.setAlways
		state.setAlways = function(self, always)
			return setAlways(self, always and not npc.__dsSenses)
		end
	end
	if PAUSE_STATES[state.id] and type(state.update) == 'function' then
		local original = state.update
		state.update = function(self, dt)
			if not npc.__dsSenses then return original(self, dt) end
			horde_ai.glueRestNow(npc)
		end
	elseif state.id == 'goon_alert' then
		if type(state.update) == 'function' then
			state.update = chaseUpdate(npc)
		end
		if type(state.onFinishedWalking) == 'function' then
			-- Vanilla : fouille sur place puis patrouille. En chasse : nouveau chemin,
			-- sauf au contact, où la prochaine cellule du joueur suffit. Aux aguets,
			-- arrivé sans rien voir : il reprend aussitôt son repos.
			state.onFinishedWalking = function(self)
				if npc.__dsSenses and not npc.__dsVaulting then return horde_ai.glueRestNow(npc) end
				if self.onFinishedWalkingTask then self:onFinishedWalkingTask() end
				if npc.setTargetPos and not npc.__dsAtContact then
					npc:setTargetPos(nil, nil)
				end
			end
		end
	elseif state.id == 'goon_idle' and type(state.update) == 'function' then
		local original = state.update
		state.update = function(self, dt)
			if not npc.__dsDormant then return original(self, dt) end
			-- Endormi : ni vue ni patrouille vanilla, le contrôleur décide.
			if self.handleAvatarAnimation then self:handleAvatarAnimation() end
		end
	end
end

--- En chasse, il vise la case du joueur telle quelle. Le jeu l'aurait décalée : dans
-- base_goon_state.addToPathQueue (285), adjustDestinationCoords (actor_tile_occupancy.lua:131)
-- envoie tout PNJ dont la case est déjà réservée deux cases plus loin, dans un ordre fixe, sans
-- regarder d'où il vient. Dès le deuxième, il passait devant le joueur ou de l'autre côté, puis
-- attendait là sans frapper : à 45 px en diagonale, son coup ne porte pas (meleeRange 33).
-- Aux aguets, la réservation du jeu reste : ils ne vont pas tous écouter au même point.
local FREE_TILES = { adjustDestinationCoords = function(_, gx, gy) return gx, gy end }

local function aimStraight(npc)
	if npc.__dsStraight or type(npc.getTileOccupancy) ~= 'function'
		or type(npc.reserveDestinationIndex) ~= 'function' then return end
	npc.__dsStraight = true
	local occupancy, reserve = npc.getTileOccupancy, npc.reserveDestinationIndex
	npc.getTileOccupancy = function(self)
		if self.__dsSenses then return occupancy(self) end
		return FREE_TILES
	end
	npc.reserveDestinationIndex = function(self, index)
		if self.__dsSenses then return reserve(self, index) end
		if self.unreserveDestinationCoordinates then self:unreserveDestinationCoordinates() end
	end
end

--- Réduit un goon au comportement d'un zombie, par instance et une seule fois.
-- setState est le passage obligé de toutes les transitions (actor.lua:822).
-- @return true si l'enveloppe est en place.
function horde_ai.glueSimplify(npc)
	if type(npc) ~= 'table' then return false end
	npc.CAN_TALK_TO, npc.CAN_BE_QUERIED = false, false
	npc.CAN_QUERY, npc.CAN_FOLLOW = false, false
	aimStraight(npc)
	if type(npc.getInfoDisplay) == 'function' then
		local ok, display = pcall(npc.getInfoDisplay, npc)
		if ok and type(display) == 'table' and not display.__dsSimple then
			display.__dsSimple = true
			silence(display, SILENCED_ICONS)
		end
	end
	if type(npc.setState) ~= 'function' then return false end
	if not npc.__dsSetStateWrapped then
		npc.__dsSetStateWrapped = true
		local original = npc.setState
		npc.setState = function(self, state, ...)
			local id = type(state) == 'table' and state.id or nil
			-- Retour après la mort : goon:reset recharge l'état sauvegardé sur un zombie qui
			-- n'en a plus. Le refuser le laisse sans état et goon:verifyUnarmed fait planter
			-- le jeu (« attempt to index field 'state' », vu en jeu le 25/12).
			if self.reseting then
				simplifyState(self, state)
				return original(self, state, ...)
			end
			-- Aveuglé ou suffoquant : seuls une chute, le feu ou la mort l'interrompent.
			if (id == 'goon_alert' or MENTAL_STATES[id]) and not self.__dsUnstun
				and horde_ai.isStunned(self) then return false end
			if self.__dsSenses and not self.__dsDormant then
				if HUMAN_STATES[id] then return false end
				if ATTACK_STATES[id] then return detect(self) end
			elseif self.__dsDormant then
				if id == 'goon_alert' or (MENTAL_STATES[id] and id ~= 'goon_idle') then
					return false
				end
			elseif MENTAL_STATES[id] then
				if horde_ai.stateID(self) == 'goon_alert' then return false end
				state = self:getStateObject(self.ALERT_STATE or 'goon_alert')
			end
			simplifyState(self, state)
			return original(self, state, ...)
		end
	end
	if type(npc.getState) == 'function' then
		local ok, state = pcall(npc.getState, npc)
		if ok then simplifyState(npc, state) end
	end
	return true
end

--- Zombie d'une mission de campagne : plus de ronde (celles des gardes ouvrent les portes)
-- ni de retour à son poste. Au repos il reste là où il est ; bruit et vue inchangés.
-- Les fonctions sont posées sur l'instance : la sauvegarde du jeu lit les champs, intacts.
function horde_ai.glueRoot(npc)
	if type(npc) ~= 'table' or npc.__dsRooted then return false end
	npc.__dsRooted = true
	local function none() return nil end
	npc.getActivePatrolRoute, npc.getRelaxedPatrolRoute = none, none
	npc.getRelaxedPatrolRouteDay, npc.getBestAlertPatrolRoute = none, none
	npc.getStartPos = function(self) return self.x, self.y end
	npc.getStartPosDist = function() return 0 end
	pcall(function()
		if npc.setPath and not PHYSICAL_STATES[horde_ai.stateID(npc)] then npc:setPath(nil) end
	end)
	return true
end

--- Fin d'une fouille : retour immédiat au repos (ronde ou poste), sans temps mort.
function horde_ai.glueRestNow(npc)
	return pcall(function()
		if horde_ai.isPhysicalState(horde_ai.stateID(npc)) then return end
		if npc.setPath then npc:setPath(nil) end
		local alert = npc:getState()
		if alert and alert.setAlways then alert:setAlways(false) end
		npc:setState(npc:getStateObject(npc.IDLE_STATE or 'goon_idle'))
	end)
end

--- Met un zombie aux aguets. Un ennemi occupé à une tâche humaine (caméras,
-- discussion, interaction) l'abandonne ; assis, debout ou en ronde, il continue.
function horde_ai.glueAttend(npc)
	if type(npc) ~= 'table' then return false end
	npc.__dsDormant, npc.__dsSenses = false, true
	return pcall(function()
		if npc.setCanUsePath then npc:setCanUsePath(true) end
		if HUMAN_STATES[horde_ai.stateID(npc)] then
			npc:setState(npc:getStateObject(npc.IDLE_STATE or 'goon_idle'))
		end
	end)
end

--- Endort un zombie aux aguets, loin du joueur : seul l'état calme s'allège
-- (goon_idle, voir simplifyState). S'il fouille ou se relève, il finit d'abord.
-- glueAttend le réveille. @return true s'il dort
function horde_ai.glueRest(npc)
	if horde_ai.stateID(npc) ~= 'goon_idle' then return false end
	npc.__dsDormant = true
	return true
end

--- Fin de chasse : le zombie a perdu le joueur. Il reprend aussitôt sa ronde ou
-- le chemin de son poste.
function horde_ai.glueCalm(npc)
	if type(npc) ~= 'table' then return false end
	npc.__dsSenses = true
	npc.suspicion = 0 -- au-delà du seuil, idle.lua:1975 refuse le retour au calme
	return pcall(function()
		if npc.resetEnemySight then npc:resetEnemySight() end
		if npc.setTargetViewAngleOverride then npc:setTargetViewAngleOverride(nil) end
		horde_ai.glueRestNow(npc)
	end)
end

--- Vérifie qu'un zombie éveillé est réellement en train de chasser.
-- Appelée périodiquement ; n'interrompt jamais un état physique en cours.
-- @return true si une réparation a eu lieu.
function horde_ai.glueKeepHunting(npc)
	if not npc or npc.__dsDormant or npc.__dsSenses then return false end
	if callFlag(npc, 'isDead') or callFlag(npc, 'isUnconscious') then return false end
	local id = horde_ai.stateID(npc)
	if id == nil or PHYSICAL_STATES[id] then return false end
	local repaired = false
	pcall(function()
		if id ~= 'goon_alert' then repaired = forceAlert(npc) end
		if npc.bodyStatic then
			standUp(npc)
			repaired = true
		end
	end)
	return repaired
end

--- Débloque un zombie immobile : tâche de porte ou état inachevé abandonnés,
-- déplacement réautorisé. À partir du deuxième essai, un pas de côté avec la
-- mécanique de bousculade du moteur (setMoveDir). Jamais de setPos.
-- @param attempt numéro de l'essai pendant ce blocage (1, 2, ...)
function horde_ai.glueUnblock(npc, attempt)
	if not npc then return false end
	return pcall(function()
		local id = horde_ai.stateID(npc)
		if id and id ~= 'goon_alert' and not HELD_STATES[id] then
			npc.__dsUnstun = true -- garde-fou : même un étourdissement sans fin
			pcall(forceAlert, npc)
			npc.__dsUnstun = nil
		end
		if npc.bodyStatic then standUp(npc) end
		local state = npc.getState and npc:getState() or nil
		if state and state.tasksPresent and state.removeAllTasks then
			state:removeAllTasks(true)
		end
		if npc.setCanUsePath then npc:setCanUsePath(true) end
		if npc.setPathBlocked then npc:setPathBlocked(false) end
		if npc.blockPathFor then npc:blockPathFor(0) end
		if (attempt or 1) >= 2 and npc.setMoveDir and npc.getViewAngleRad then
			local side = (attempt % 2 == 0) and 0.5 or -0.5
			local angle = npc:getViewAngleRad() + side * math.pi
			npc:setMoveDir(math.cos(angle), math.sin(angle), 0.35)
		end
	end)
end

--- Redemande un chemin à un zombie qui n'en a plus.
-- base_goon_state.handleDestPosApproach (ligne 314) ne demande rien tant que
-- destPos == targetPos. Un chemin perdu (bousculade, chute, échec de calcul,
-- recherche périmée) ne revenait donc que si le joueur changeait de cellule.
-- Remettre targetPos à nil rend la prochaine demande effective.
-- @param delay secondes sans chemin tolérées ; @param pendingMax attente
--        maximale d'une recherche déjà en file avant de l'annuler
-- @return true si une nouvelle demande est nécessaire
function horde_ai.gluePathWatch(npc, now, delay, pendingMax)
	if not npc or type(npc.getPath) ~= 'function' then return false end
	local watch = directChaseState(npc)
	local state = nil
	if type(npc.getState) == 'function' then
		local ok, current = pcall(npc.getState, npc)
		if ok then state = current end
	end
	if hasPath(npc) or (state and state.tasksPresent) then
		watch.noPathSince = nil
		return false
	end
	watch.noPathSince = watch.noPathSince or now
	local waited = now - watch.noPathSince
	if waited < delay then return false end
	local pending = false
	if type(npc.getPathID) == 'function' then
		local ok, id = pcall(npc.getPathID, npc)
		pending = ok and id ~= nil
	end
	if pending and waited < pendingMax then return false end
	watch.noPathSince = now
	pcall(function()
		if pending and npc.cancelPathfind then npc:cancelPathfind() end
		if npc.setCanUsePath then npc:setCanUsePath(true) end
		if npc.setTargetPos then npc:setTargetPos(nil, nil) end
	end)
	return true
end

--- La ligne entre deux points est-elle libre de murs et d'objets ?
-- entity.runVerifiedRaycast avec le masque BITMASK_WORLD : les autres zombies
-- ne cachent pas le joueur, contrairement au masque SOLID par défaut.
-- @return true / false, ou nil si l'API est absente ou en erreur
function horde_ai.glueClearLine(npc, x1, y1, x2, y2, target)
	if not npc or not target or type(npc.runVerifiedRaycast) ~= 'function' then return nil end
	local ok, clear = pcall(npc.runVerifiedRaycast, npc, x1, y1, x2, y2, target,
		world and world.BITMASK_WORLD or nil, npc)
	if not ok then return nil end
	return clear == true
end

--- Direction du regard d'un zombie en radians, ou nil.
function horde_ai.viewAngle(npc)
	if type(npc.getViewAngleRad) ~= 'function' then return nil end
	local ok, angle = pcall(npc.getViewAngleRad, npc)
	return ok and tonumber(angle) or nil
end

--- Réveille un zombie dormant : passage en état alerte + chasse du joueur.
-- Séquence PROUVÉE (npc_spawn.lua / idle.lua:2335 / contrôleur) :
-- goToAlert, setAlways(true), setCanSearch(true), changeSuspicion(2),
-- setCanUsePath(true), setVisionEnemy/setEnemyInSight(joueur), puis
-- setDestPos sur la position joueur (grille).
-- @return true si le zombie est en état alerte après l'appel.
function horde_ai.glueWake(npc, player)
	if not npc then return false end
	local awake = false
	npc.__dsDormant, npc.__dsSenses = false, false
	pcall(function()
		local st = npc.getState and npc:getState() or nil
		if st and type(st.id) == 'string' and st.id == 'goon_alert' then
			awake = true
		elseif st and PHYSICAL_STATES[st.id] then
			awake = true -- touché en dormant : il chassera une fois relevé
		elseif st and st.goToAlert then
			if st:goToAlert() then awake = true end
		end
		local cur = npc.getState and npc:getState() or nil
		if cur then
			if cur.setAlways then cur:setAlways(true) end
			if cur.setCanSearch then cur:setCanSearch(true) end
		end
		if npc.changeSuspicion then npc:changeSuspicion(2) end
		if npc.setCanUsePath then npc:setCanUsePath(true) end
		if player then
			if npc.setVisionEnemy then npc:setVisionEnemy(player) end
			if npc.setEnemyInSight then npc:setEnemyInSight(player) end
		end
	end)
	if player then
		-- Le réveil force une écriture même si une ancienne cellule est cachée.
		horde_ai.glueChasePlayer(npc, player, true)
	end
	return awake
end

--- Fait frapper un zombie au contact du joueur, SANS attente ajoutée :
-- portée réelle du moteur, orientation vers le joueur, puis les deux gardes
-- moteur (canPerformMelee = cooldown, canMelee = état/animation) avant
-- performMelee. _performMelee appliquera les dégâts au moment strike via
-- target:onHitMelee (actor.lua:1709/1771).
-- @return true si un coup est réellement parti.
function horde_ai.glueContactAttack(npc, player)
	if not npc or not player then return false end
	if not (npc.getMeleePosition and npc.getMeleeQueryRange
		and npc.canPerformMelee and npc.canMelee and npc.performMelee) then
		return false
	end
	local attacked = false
	pcall(function()
		if npc.isDead then
			local ok, dead = pcall(npc.isDead, npc)
			if ok and dead then return end
		end
		if npc.isUnconscious then
			local ok, un = pcall(npc.isUnconscious, npc)
			if ok and un then return end
		end
		local px, py = nil, nil
		if player.getPos then px, py = player:getPos()
		else px, py = player.x, player.y end
		if type(px) ~= 'number' or type(py) ~= 'number' then return end
		local mx, my = npc:getMeleePosition()
		local _, _, queryRange = npc:getMeleeQueryRange()
		local range = tonumber(queryRange) or tonumber(npc.meleeRange) or 33
		if type(mx) ~= 'number' or type(my) ~= 'number' or range <= 0 then return end
		local dx, dy = px - mx, py - my
		if dx * dx + dy * dy > range * range then return end
		-- orientation vers le joueur (pattern prouvé du contrôleur)
		local nx, ny = mx, my
		if npc.getCenter then
			local okC, cx, cy = pcall(npc.getCenter, npc)
			if okC and type(cx) == 'number' and type(cy) == 'number' then
				nx, ny = cx, cy
			end
		end
		local tx, ty = px, py
		if player.getCenter then
			local okC, cx, cy = pcall(player.getCenter, player)
			if okC and type(cx) == 'number' and type(cy) == 'number' then
				tx, ty = cx, cy
			end
		end
		local adx, ady = tx - nx, ty - ny
		local angle
		if math.directiontodeg then
			angle = math.directiontodeg(ady, adx)
		else
			angle = math.deg(math.atan2(ady, adx))
			if angle < 0 then angle = angle + 360 end
		end
		if npc.setTargetViewAngleOverride then
			npc:setTargetViewAngleOverride(angle)
		end
		if npc.forceViewAngle then npc:forceViewAngle() end
		-- gardes moteur : jamais contournées
		if npc:canPerformMelee() and npc:canMelee() then
			local performed = npc:performMelee()
			if performed ~= false then attacked = true end
		end
	end)
	return attacked
end

-- ---------------------------------------------------------------------------
-- Distance au contact : le zombie colle au joueur sans se confondre avec lui
-- ---------------------------------------------------------------------------
-- Les corps (24 px le zombie, 30 px le joueur) sont bien plus petits que les
-- sprites : bras tendus, la frappe dessine jusqu'à 27 px devant le centre
-- (unarmed_melee, 35 px de haut, ancre décalée de 10), fois la taille de la
-- variété. À 27 px de centre à centre, les mains arrivaient au milieu du joueur,
-- et un boss qui bondit est posé exactement sur lui.

horde_ai.contactCfg = {
	reach = 27,      -- px : portée des bras dessinés, à la taille 1
	gap = 4,         -- px : ce que les mains gardent sur le corps du joueur
	playerHalf = 15, -- px : demi-corps du joueur (player_controller, hitbox 30)
	margin = 2,      -- px : sous meleeRange, sinon le coup ne trouve plus sa cible
	speed = 180,     -- px/s : il recule en glissant, jamais d'un bond (6 px par image en faisaient un)
	follow = 320,    -- px/s : plus la vitesse du joueur qui avance sur lui, à concurrence de celle-ci
	crowd = 70,      -- px : à moins du joueur, les corps ne se recouvrent plus...
	overlap = 2,     -- px : ...au-delà de ce frottement
	slide = 90,      -- px/s : pas de côté
	yield = 0.5,     -- part du chevauchement rendue par image : à 1, serrés à plusieurs, ils tremblaient
}

--- Distance de centre à centre à garder : les bras selon la taille, jamais moins
-- que les deux corps côte à côte, jamais hors de portée de frappe.
function horde_ai.stopDistance(meleeRange, scale, hitbox)
	local c = horde_ai.contactCfg
	local wanted = math.max(c.reach * (tonumber(scale) or 1) + c.gap,
		(tonumber(hitbox) or 24) / 2 + c.playerHalf)
	return math.min(wanted, (tonumber(meleeRange) or 33) - c.margin)
end

--- Vitesse d'écartement (px/s) vers (ux, uy) : la sienne, plus celle du joueur qui avance sur lui.
function horde_ai.apartSpeed(ux, uy, pvx, pvy)
	local c = horde_ai.contactCfg
	return c.speed + math.max(0, math.min(c.follow, (pvx or 0) * ux + (pvy or 0) * uy))
end

--- Ce zombie est-il écarté du joueur par controller:updateContactDistance (en chasse, debout,
--- libre de ses mouvements) ? Les autres le sont par scripts/pace.lua : jamais les deux à la fois.
function horde_ai.keepsContact(owner, z)
	local npc = z.actor
	return npc ~= nil and not (owner.isDormantZombie and owner:isDormantZombie(z)) and not npc.__dsSenses
		and not npc.dead and not npc.unconscious and not npc.__dsDown and not npc.__dsVaulting
		and not horde_ai.isPhysicalState(horde_ai.stateID(npc))
end

--- Tenu ou tué par le joueur (égorgement, prise) : le jeu superpose exprès les deux corps.
function horde_ai.isHeld(npc)
	local id = horde_ai.stateID(npc)
	return id ~= nil and id ~= 'goon_burning' and HELD_STATES[id] == true
end

--- Fait reculer un zombie trop près, le long de l'axe joueur → zombie. Seul le
-- zombie bouge (le joueur n'est jamais poussé ni bloqué) et sa vitesse vers le
-- joueur est annulée. `isFree(x, y)` refuse un recul dans un mur.
-- @param dt durée de l'image ; pvx, pvy vitesse du joueur
-- @return true si le corps a été déplacé, et de combien (x, y)
function horde_ai.glueKeepApart(npc, px, py, isFree, dt, pvx, pvy)
	local body = npc and npc.body
	if not (body and px and py) then return false end
	local x, y = body:getPosition()
	local avatar = npc.avatar
	local stop = horde_ai.stopDistance(npc.meleeRange,
		type(avatar) == 'table' and avatar.__dsRenderScale or 1, npc.hitboxW)
	local dx, dy = x - px, y - py
	local dist = math.sqrt(dx * dx + dy * dy)
	-- Négation : une position NaN ne passe pas (voir scripts/body_guard.lua).
	if not (dist < stop - 0.5) then return false end
	local ux, uy = 1, 0
	if dist > 0.001 then ux, uy = dx / dist, dy / dist end
	local move = math.min(stop - dist, horde_ai.apartSpeed(ux, uy, pvx, pvy) * (dt or 1 / 60))
	local nx, ny = x + ux * move, y + uy * move
	if isFree and not isFree(nx, ny) then return false end
	body:setPosition(nx, ny)
	if body.getLinearVelocity and body.setLinearVelocity then
		local vx, vy = body:getLinearVelocity()
		local toward = vx * ux + vy * uy
		if toward < 0 then body:setLinearVelocity(vx - toward * ux, vy - toward * uy) end
	end
	return true, nx - x, ny - y
end

--- Au contact, chacun se fait sa place : deux corps qui se recouvrent glissent le long du
-- cercle autour du joueur, chacun de son côté, juste assez pour être côte à côte. Le jeu coupe la
-- collision entre deux PNJ après 0,5 s de frottement (goon.lua:5570) : allant tous droit au
-- joueur, ils finiraient en un seul point. Personne ne va chercher une place plus loin.
-- @param list acteurs en chasse ; isFree(x, y) refuse un pas dans un mur ; dt durée de l'image
function horde_ai.glueShoulder(list, px, py, isFree, dt)
	local c = horde_ai.contactCfg
	local reach = c.slide * (dt or 1 / 60)
	local near = {}
	for _, npc in ipairs(list) do
		if npc.body and px and py then
			local x, y = npc.body:getPosition()
			local dx, dy = x - px, y - py
			if dx * dx + dy * dy <= c.crowd * c.crowd then
				near[#near + 1] = { body = npc.body, x = x, y = y, angle = math.atan2(dy, dx),
					half = (tonumber(npc.hitboxW) or 24) / 2, push = 0 }
			end
		end
	end
	for i = 1, #near do
		local a = near[i]
		for j = i + 1, #near do
			local b = near[j]
			local dist = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
			local lack = a.half + b.half - c.overlap - dist
			if lack > 0 then
				local side = signedAngle(b.angle - a.angle) < 0 and -1 or 1
				a.push, b.push = a.push - side * lack / 2, b.push + side * lack / 2
			end
		end
	end
	for _, m in ipairs(near) do
		local move = math.max(-reach, math.min(reach, m.push * c.yield))
		if math.abs(move) > 0.05 then
			local ux, uy = -math.sin(m.angle), math.cos(m.angle)
			if not isFree or isFree(m.x + ux * move, m.y + uy * move) then
				m.body:setPosition(m.x + ux * move, m.y + uy * move)
				-- son chemin passe par la case voisine du joueur, la même pour tous ceux de ce côté :
				-- sans cela il l'y ramènerait à chaque image
				if m.body.getLinearVelocity and m.body.setLinearVelocity then
					local vx, vy = m.body:getLinearVelocity()
					local along = vx * ux + vy * uy
					if along * move < 0 then m.body:setLinearVelocity(vx - along * ux, vy - along * uy) end
				end
			end
		end
	end
end

--- Branche un callback sur chaque son que le MOTEUR délivre à ce zombie.
-- Enveloppe par INSTANCE goon:onHearSound (goon.lua:4664, signature prouvée :
-- onHearSound(x, y, radiusEntendu, soundType, emitter, travel)). Le callback
-- reçoit (npc, x, y, radius, soundType, emitter, travel) AVANT le vanilla ;
-- un retour false veto l'appel vanilla. `onCallbackError` est appelé si le
-- callback échoue : son retour false veto également, tout autre retour conserve
-- le vanilla. Sans ce handler, le comportement historique fail-open est conservé
-- pour les appelants génériques. Si le handler lui-même échoue, le wrapper
-- fail-closed (pas de destination de bruit) sans faire échouer le startup.
--
-- Un second appel ne pose pas une seconde enveloppe : il remplace les callbacks
-- stockés sur l'instance et retourne false. Cela évite les closures obsolètes
-- après un réenregistrement, sans inventer d'API moteur. Si onHearSound est
-- absent, false est retourné et le caller doit documenter cette limite.
-- @return true si une nouvelle enveloppe a été posée, false sinon.
function horde_ai.glueWrapHearing(npc, onHeard, onCallbackError)
	if not npc then return false end
	if npc.__dsHordeHearWrapped then
		npc.__dsHordeOnHeard = onHeard
		npc.__dsHordeOnError = onCallbackError
		return false
	end
	local orig = npc.onHearSound
	if type(orig) ~= 'function' then return false end
	npc.__dsHordeHearWrapped = true
	npc.__dsHordeOnHeard = onHeard
	npc.__dsHordeOnError = onCallbackError
	npc.onHearSound = function(nself, x, y, radius, soundType, emitter, travel)
		local callVanilla = true
		local callback = nself.__dsHordeOnHeard
		if callback then
			local ok, result = pcall(callback, nself, x, y, radius, soundType, emitter, travel)
			if not ok then
				local policy = nself.__dsHordeOnError
				if policy then
					local policyOk, policyResult = pcall(policy, nself, x, y, radius, soundType, emitter, travel)
					if not policyOk then
						callVanilla = false
					elseif policyResult == false then
						callVanilla = false
					end
				end
			elseif result == false then
				callVanilla = false
			end
		end
		if not callVanilla then return nil end
		return orig(nself, x, y, radius, soundType, emitter, travel)
	end
	return true
end

--- Branche un callback sur chaque impact de mêlée RÉEL subi par le joueur.
-- Enveloppe par INSTANCE player:onHitMelee (player_controller.lua:4060,
-- signature prouvée : onHitMelee(attacker, damage, damageType)) — même
-- pattern que wrapZombieBlood du contrôleur, sans toucher à la classe.
-- @param onHit fonction(attacker, damage, damageType) appelée AVANT les
--        dégâts (protégée par pcall) ; nil est accepté.
-- @return true si l'enveloppe a été posée (false si déjà posée ou absent).
function horde_ai.glueWrapPlayerMeleeHit(player, onHit)
	if not player or player.__dsHordeHitWrapped then return false end
	local orig = player.onHitMelee
	if type(orig) ~= 'function' then return false end
	player.__dsHordeHitWrapped = true
	player.onHitMelee = function(pself, attacker, damage, damageType, ...)
		if onHit then
			pcall(onHit, attacker, damage, damageType)
		end
		return orig(pself, attacker, damage, damageType, ...)
	end
	return true
end

--- Prépare l'application du ralentissement sur le joueur : capture la base
-- gear courante de player.slowdown et enveloppe updateGearNoise pour
-- réappliquer le multiplicateur après chaque recalcul d'équipement
-- (updateGearNoise recalcule slowdown = 1 - (weaponSlowdownAdd +
-- equipmentSlowdownAdd) * loadbear — player_controller.lua:1903, prouvé ;
-- sans cette enveloppe, changer d'arme effacerait le ralentissement).
-- Idempotent. @return true si le joueur est prêt.
function horde_ai.glueAttachPlayerSlow(player)
	if not player then return false end
	if player.__dsHordeSlow then return true end
	local rec = { base = tonumber(player.slowdown) or 1, mult = 1 }
	player.__dsHordeSlow = rec
	if type(player.updateGearNoise) == 'function' then
		local orig = player.updateGearNoise
		-- updateGearNoise ne retourne rien (RET0 prouvé) : pas de retour à
		-- préserver. Si orig échoue, l'erreur remonte volontairement (visible).
		player.updateGearNoise = function(pself, ...)
			orig(pself, ...)
			local r = pself.__dsHordeSlow
			if r then
				r.base = tonumber(pself.slowdown) or r.base
				pself.slowdown = r.base * r.mult * (r.infection or 1) * (r.blade or 1)
				if pself.updateMoveSpeed then
					pcall(pself.updateMoveSpeed, pself)
				end
			end
		end
	end
	return true
end

--- Applique le multiplicateur de ralentissement au joueur :
-- player.slowdown = baseGear * mult, puis updateMoveSpeed() pour que la
-- vitesse réelle suive (updateMoveSpeed lit slowdown — player_controller.lua:4352).
-- mult est borné à ]0, 1] par sécurité (1 = vitesse de base gear).
-- @return true si appliqué.
function horde_ai.glueSetPlayerSlow(player, mult)
	if not player or type(mult) ~= 'number' then return false end
	if mult ~= mult then return false end -- NaN
	if mult < 0.01 then mult = 0.01 end
	if mult > 1 then mult = 1 end
	horde_ai.glueAttachPlayerSlow(player)
	local rec = player.__dsHordeSlow
	rec.mult = mult
	player.slowdown = rec.base * mult * (rec.infection or 1) * (rec.blade or 1)
	if player.updateMoveSpeed then
		pcall(player.updateMoveSpeed, player)
	end
	return true
end

--- Second facteur, propre au mutator Infection : il se multiplie avec celui de
-- la horde et chacun se retire sans toucher à l'autre ni à la base.
function horde_ai.glueSetInfectionSlow(player, mult)
	mult = tonumber(mult)
	if not player or not mult or mult ~= mult then return false end
	horde_ai.glueAttachPlayerSlow(player)
	local rec = player.__dsHordeSlow
	rec.infection = math.max(0.5, math.min(1, mult))
	return horde_ai.glueSetPlayerSlow(player, rec.mult)
end

--- Troisième facteur : la lame coincée dans un corps (scripts/katana.lua).
function horde_ai.glueSetBladeSlow(player, mult)
	if not player or type(mult) ~= 'number' or not horde_ai.glueAttachPlayerSlow(player) then return false end
	local rec = player.__dsHordeSlow
	rec.blade = math.max(0.05, math.min(1, mult))
	return horde_ai.glueSetPlayerSlow(player, rec.mult)
end

return horde_ai
