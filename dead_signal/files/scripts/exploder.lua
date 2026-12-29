-- DEAD SIGNAL — zombie « explosif » : il faut l'abattre de loin.
--
-- Il court vers le joueur. À portée et en vue, il s'arrête, gonfle, et son sac de spores
-- grince et se fend (la « mèche », fuseTime) : le temps de le désamorcer au corps à corps,
-- sinon il éclate. Touché par une balle, à n'importe quelle distance, il fait de même en
-- shotFuse secondes. Rien d'autre à l'écran, ni cercle ni compte à rebours : le corps qui
-- enfle, le sac qui bat, le son, et quelques spores qui tombent au sol jusqu'où portera le
-- souffle. L'explosion blesse le joueur et les autres zombies ; un mur en protège. Elle ne
-- montre ni feu ni fumée : spores et champignons (scripts/spore_burst.lua, lancé par
-- death_effects).
--
-- CE QUI LE FAIT EXPLOSER OU NON
--   balle, carreau, couteau LANCÉ, tourelle
--                                   -> il s'arrête et éclate après shotFuse, avec score et
--                                      butin. La balle ne le tue pas avant ; les suivantes ne
--                                      changent rien ; une mèche déjà allumée est raccourcie
--   feu, explosion                  -> explosion (mortel : aussitôt ; mèche allumée :
--                                      aussitôt, même sans le tuer)
--   mèche arrivée au bout           -> explosion, sans butin ni score
--   mêlée : poing, crosse, katana, lame en main, coup de pied, porte
--                                   -> désamorcé : mortel à tout moment, ou un
--                                      seul coup qui touche pendant la mèche
--   étranglé, égorgé, assommé sans projectile (tranquillisant...)
--                                   -> désamorcé
--   assommé par un projectile       -> il tombe, la mèche brûle au sol
--
-- La nature du coup : la mêlée du jeu passe par victim:onHitMelee (actor
-- _performMelee, src 1709), y compris le katana, dont les dégâts sont de type
-- BULLET. Les balles de caoutchouc sont de type MELEE mais ont un projectile
-- (inflictor:getFirer).
--
-- Module AUTONOME : l'appelant fournit zombies, joueur et callbacks ; ce module
-- ne lit ni config.lua ni controller.lua.
--
-- INTERFACE
--   exploder.new(cfg, deps) / exploder.get(cfg, deps) (singleton)
--   api:apply() / restore() / isApplied()   enregistrement du rendu
--   api:update(dt, ctx)       ctx = { zombies, player, world, damageMult, healthMult }
--   api:onDeath(z, x, y, depth)  à appeler pour TOUTE mort d'explosif ; sans effet
--                             au second appel. Retourne 'blast' | 'fuse' |
--                             'defused' | 'spent' (déjà réglé)
--   api:isBusy(actor)         true dès que la mèche brûle
--   api:reset() / configure(cfg, callbacks) / getState()
--   deps.explode(entry, blastCfg) -> bool   (death_effects.explode)
--   deps.isEnemy(actor) -> bool             faux : épargné (allié, civil)
--   deps.swell(actor, facteur)              gonflement du corps, 1 = normal
--   deps.onFuse(x, y, actor, secondes), deps.onBurst(x, y, actor)
--   deps.onStop(actor)                      mèche éteinte ou coupée court : son à taire
--   deps.onDisarm(x, y, actor, meche_allumee)   une fois par explosif
--
-- API MOTEUR, prouvées par désassemblage (_reference/api_dump/) :
--   EXPLOSION  grenade_base:explode (src 71) -> frag_grenade:performBlast (src 41)
--     -> game.dealExplosionDamage (game src 2395) : distance entre le centre de
--     l'explosion et getPos() de la cible, puis runGenericRaycastNoObject avec le
--     masque WALL + OBJECT (grenade_base, pc 58-73). Un mur ou un meuble haut
--     protège donc ; les autres zombies, non.
--   MORT  goon:die(attaquant, inflicteur) (goon src 2525) met la mort en FILE
--     (world:addNPCDeathQueue src 1041) ; DIED part plus tard, de goon:_die. Les
--     deux arguments peuvent être nil : cutscenes/actions/kill_npc (src 5).
--   DISCRÉTION  goon:backChoke (src 1937) et goon:backKill (src 1951) placent la
--     victime dans l'état 'goon_subdued' ou 'goon_receive_throat_cut'. L'objet
--     état est rangé dans actor.stateMap[id] (actor:getStateObject src 894) :
--     comparer actor.state à ces deux objets suffit, sans rien instancier.
--   IMMOBILISER, ORIENTER, RAYCAST, RENDU : mêmes appels que scripts/spitter.lua,
--     où ils sont justifiés.
local config = require('scripts/config')
local world_layer = require('scripts/world_layer')
local exploder = {}

local log = require('scripts/log')

exploder.CATEGORY = 'exploder'
exploder.BASE_PRIORITY = 1000000
exploder.PRIORITY_OFFSET = -0.42  -- avant la composition : lumière et vision nocturne du jeu

exploder.DEFAULTS = {
	-- mèche
	triggerRange = 70,       -- px : distance d'allumage, avec vue dégagée
	fuseTime = 3.6,          -- s entre l'arrêt et l'explosion
	shotFuse = 2.0,          -- s entre une balle et l'explosion
	losRetry = 0.15,         -- s entre deux tests de vue ratés
	-- explosion
	radius = 130,            -- px
	fullRadius = 35,         -- px : dégâts maximaux en deçà (le contact)
	playerPercent = 0.45,    -- part de la santé MAX du joueur au contact
	playerEdgePercent = 0.08,-- et au bord du rayon
	playerCap = 0.65,        -- plafond d'une explosion, difficulté comprise
	burstCap = 0.80,         -- plafond de plusieurs explosions rapprochées...
	burstWindow = 1.0,       -- ...pendant ce temps (s)
	zombieDamage = 120,      -- PV perdus par les zombies proches, vague 1
	zombieEdgeDamage = 25,
	armorPenetration = 2,    -- comme la grenade du jeu
	noiseRadius = 900,
	-- réactions en chaîne
	chainDelay = 0.12,       -- s avant l'explosion d'une victime
	maxChainDepth = 3,       -- au-delà, la victime meurt sans exploser
	maxQueue = 12,           -- explosions en attente
	maxPerFrame = 1,
	-- signal
	swell = 0.40,            -- gonflement maximal du corps (+40 %)
}

-- Couleurs 0-255, dessinées après la vision nocturne : la matière fongique, ocre et rouille
-- (le vert-jaune reste à l'acide du cracheur).
exploder.COLORS = {
	sac = { 186, 138, 80 },      -- membrane gonflée
	rim = { 92, 56, 34 },        -- pli et lèvres de la fente
	spore = { 238, 226, 186 },   -- spores qui fuient
	ooze = { 56, 104, 28 },      -- le sang vert dans la fente
	hot = { 226, 72, 36 },       -- le sac enflammé, à chaque battement, de plus en plus vif
	safe = { 170, 220, 235 },    -- désamorçage : un froid, à l'opposé de la mèche
}
exploder.PUFF_TIME = 0.7
exploder.DUST = 130 -- grains au sol quand la mèche arrive au bout

-- États du jeu pendant une exécution discrète.
local SILENT_STATES = { 'goon_subdued', 'goon_receive_throat_cut' }

local function finite(v)
	return type(v) == 'number' and v == v and v > -math.huge and v < math.huge
end

local function merge(target, source)
	for k, v in pairs(source or {}) do target[k] = v end
	return target
end

--- Appel de méthode protégé : nil si la méthode manque ou échoue.
local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function centerOf(object)
	local x, y = try(object, 'getCenter')
	if not (finite(x) and finite(y)) then x, y = try(object, 'getPos') end
	if finite(x) and finite(y) then return x, y end
	return nil, nil
end

local function isDead(object) return try(object, 'isDead') == true end
local function isKnockedOut(object) return try(object, 'isUnconscious') == true end

--- 1 au contact (jusqu'à fullRadius), 0 au bord du rayon, linéaire entre les deux.
function exploder.falloff(distance, fullRadius, radius)
	if not finite(distance) then return 0 end
	if distance <= fullRadius then return 1 end
	if distance >= radius then return 0 end
	return 1 - (distance - fullRadius) / (radius - fullRadius)
end

--- Dégâts au joueur : part de sa santé max, dégressive et plafonnée. Ni la difficulté (mult) ni le
--- facteur des zombies (factor) ne montent les plafonds : seul, il ne tue pas à pleine santé.
-- @param already dégâts déjà reçus d'explosifs dans la fenêtre burstWindow
function exploder.playerDamage(cfg, maxHealth, distance, mult, already, factor)
	factor = factor or 1
	if not finite(maxHealth) or maxHealth <= 0 then maxHealth = 100 end
	local share = cfg.playerEdgePercent + (cfg.playerPercent - cfg.playerEdgePercent)
		* exploder.falloff(distance, cfg.fullRadius, cfg.radius)
	share = math.min(share * (finite(mult) and mult or 1) * factor, cfg.playerCap)
	local left = math.max(0, cfg.burstCap * maxHealth - (already or 0))
	return math.floor(math.min(share * maxHealth, left) + 0.5)
end

--- PV retirés à un autre zombie. `mult` suit la santé de la vague.
function exploder.zombieDamage(cfg, distance, mult)
	local base = cfg.zombieEdgeDamage + (cfg.zombieDamage - cfg.zombieEdgeDamage)
		* exploder.falloff(distance, cfg.fullRadius, cfg.radius)
	return math.floor(base * (finite(mult) and mult or 1) + 0.5)
end

--- Le joueur l'étrangle-t-il ou l'égorge-t-il en ce moment ?
function exploder.isSilentlyHeld(npc)
	local map, current = npc and npc.stateMap, npc and npc.state
	if type(map) ~= 'table' or current == nil then return false end
	for _, id in ipairs(SILENT_STATES) do
		if map[id] == current then return true end
	end
	return false
end

--- Nature d'un coup reçu hors de onHitMelee : 'melee' (sans projectile) ou 'shot'.
function exploder.hitKind(types, damageType, attacker, inflictor)
	types = types or {}
	if damageType == nil or (damageType ~= types.MELEE and damageType ~= types.LETHAL) then
		return 'shot'
	end
	if inflictor ~= nil and inflictor ~= attacker and type(inflictor) == 'table'
		and type(inflictor.getFirer) == 'function' then
		return 'shot'       -- balle de caoutchouc
	end
	return 'melee'
end

--- Crée une instance indépendante (deps injectables pour les tests).
function exploder.new(cfg, deps)
	deps = merge({}, deps)
	cfg = merge(merge({}, exploder.DEFAULTS), cfg)

	local state = {
		applied = false, failed = false, renderer = nil, object = nil,
		time = 0,
		-- [acteur] = { fuse = temps restant, total, from = avancée au départ, held, spentAt,
		--   retry, x, y, shot = balle reçue, credited = l'explosion revient au joueur }
		entries = {},
		ground = {},        -- mèches des assommés : { fuse, total, from, x, y, actor }
		blasts = {},        -- explosions en attente : { x, y, depth, delay, actor }
		puffs = {},         -- signaux de désamorçage : { x, y, left }
		playerHits = {},    -- { time, amount } dans burstWindow
		totalFuses = 0, totalBlasts = 0, totalDefused = 0, lastError = nil,
	}
	local api = {}
	local context = {}      -- dernier ctx reçu, lu par les dégâts

	local function report(msg)
		if msg == state.lastError then return end
		state.lastError = msg
		pcall(deps.log or log.write, '[DS] explosif : ' .. tostring(msg))
	end

	local function notify(name, ...)
		if type(deps[name]) ~= 'function' then return end
		local ok, err = pcall(deps[name], ...)
		if not ok then report(name .. ' a échoué : ' .. tostring(err)) end
	end

	local function detach()
		world_layer.detach(state.renderer, state.objects)
		state.object, state.objects, state.renderer, state.applied = nil, nil, nil, false
	end

	local function inCutscene()
		local cutsceneAPI = deps.cutscene or cutscene
		return try(cutsceneAPI and cutsceneAPI.state, 'getCutscene') and true or false
	end

	-- -----------------------------------------------------------------------
	-- Explosion
	-- -----------------------------------------------------------------------

	local function recentPlayerDamage()
		local sum = 0
		for i = #state.playerHits, 1, -1 do
			local hit = state.playerHits[i]
			if state.time - hit.time > cfg.burstWindow then
				table.remove(state.playerHits, i)
			else
				sum = sum + hit.amount
			end
		end
		return sum
	end

	--- Dégâts d'une cible, appelés par death_effects pour chaque victime.
	-- nil : valeur du jeu (lampes, vitres) ; false : épargnée.
	local function damageFor(target, distance)
		if not target.ACTOR then return nil end
		if target == context.player or target.PLAYER then
			local difficulty = (deps.game or game or {}).difficulty or {}
			local amount = exploder.playerDamage(cfg, try(target, 'getMaxHealth'), distance,
				(tonumber(context.damageMult) or 1)
					* (difficulty.realPlayerDamage or difficulty.damageMult or 1),
				recentPlayerDamage(), config.zombieDamageFactor)
			if amount <= 0 then return false end
			state.playerHits[#state.playerHits + 1] = { time = state.time, amount = amount }
			-- playerActor:onHitExplosion (src 5113) remultiplie par damageMult : sans
			-- cette division, le plafond ne tenait pas en difficulté élevée.
			local engineMult = tonumber(difficulty.damageMult) or 1
			return engineMult > 0 and amount / engineMult or amount
		end
		if deps.isEnemy then
			local ok, enemy = pcall(deps.isEnemy, target)
			if ok and not enemy then return false end
		end
		return exploder.zombieDamage(cfg, distance, context.healthMult)
	end

	local function queueBlast(x, y, depth, actor)
		depth = tonumber(depth) or 0
		if not (finite(x) and finite(y)) then return false end
		if depth > cfg.maxChainDepth or #state.blasts >= cfg.maxQueue then return false end
		state.blasts[#state.blasts + 1] = {
			x = x, y = y, depth = depth, actor = actor,
			delay = depth > 0 and cfg.chainDelay or 0,
		}
		return true
	end

	local function updateBlasts(dt)
		for _, blast in ipairs(state.blasts) do blast.delay = blast.delay - dt end
		local budget, i = cfg.maxPerFrame, 1
		while budget > 0 and i <= #state.blasts do
			if state.blasts[i].delay > 0 then
				i = i + 1
			else
				-- Retirée AVANT d'exploser : une victime peut s'ajouter à la file.
				local blast = table.remove(state.blasts, i)
				budget = budget - 1
				local ok, done = pcall(deps.explode or function() return false end, {
					category = exploder.CATEGORY, x = blast.x, y = blast.y, depth = blast.depth,
				}, {
					damage = cfg.zombieDamage, minDamage = cfg.zombieEdgeDamage,
					radius = cfg.radius, armorPenetration = cfg.armorPenetration,
					noiseRadius = cfg.noiseRadius, damageFor = damageFor,
				})
				if ok and done then
					state.totalBlasts = state.totalBlasts + 1
					notify('onBurst', blast.x, blast.y, blast.actor)
				else
					report('explosion refusée : ' .. tostring(done))
				end
			end
		end
	end

	-- -----------------------------------------------------------------------
	-- Mèche
	-- -----------------------------------------------------------------------

	local function entryFor(npc)
		local entry = state.entries[npc]
		if not entry then
			entry = { retry = 0 }
			state.entries[npc] = entry
		end
		return entry
	end

	local function setSwell(npc, factor)
		if deps.swell then pcall(deps.swell, npc, factor) end
	end

	--- Rend au zombie sa taille et sa course.
	local function release(npc, entry)
		if not entry.fuse then return end
		entry.fuse, entry.credited, npc.__dsBursting = nil, nil, nil
		notify('onStop', npc)
		setSwell(npc, 1)
		if not isDead(npc) and not isKnockedOut(npc) then try(npc, 'setPathUseDelay', 0) end
	end

	--- Avancée de la préparation, de 0 à 1. Une balle raccourcit la mèche sans faire reculer le corps.
	local function progressOf(entry)
		local from, total = entry.from or 0, entry.total or cfg.fuseTime
		return math.max(0, math.min(1, from + (1 - from) * (1 - entry.fuse / total)))
	end

	--- Signal de désamorçage, une fois par explosif.
	local function disarmed(z, x, y, npc, lit)
		if z.disarmNotified or not (finite(x) and finite(y)) then return end
		z.disarmNotified = true
		state.puffs[#state.puffs + 1] = { x = x, y = y, left = exploder.PUFF_TIME }
		notify('onDisarm', x, y, npc, lit)
	end

	--- Coup reçu par un explosif vivant, AVANT que le jeu ne l'applique.
	-- @return true si c'est une balle qui le fait se préparer : elle ne le tue pas
	local function noteHit(z, npc, kind, instant)
		z.lastHit = kind
		local entry = state.entries[npc]
		if not entry then return false end
		if kind == 'shot' then
			entry.disarmedAt = nil
			if instant then
				if entry.fuse then entry.burst = true end
				return false
			end
			-- hors partie (module remis à zéro), une balle reste une balle
			if entry.held or entry.spentAt or not context.player then return false end
			entry.shot = true
			return true
		elseif entry.fuse then
			release(npc, entry)
			entry.disarmedAt = state.time
			local x, y = centerOf(npc)
			disarmed(z, x or entry.x, y or entry.y, npc, true)
		end
		return false
	end

	--- Enveloppe les coups reçus par ce zombie, une seule fois.
	local function watch(z, npc)
		npc.__dsExploderZ = z
		if npc.__dsExploderWatch then return end
		local take, melee = npc.takeDamage, npc.onHitMelee
		if type(take) ~= 'function' then return end
		npc.__dsExploderWatch = true
		local inMelee = false
		if type(melee) == 'function' then
			npc.onHitMelee = function(self, ...)
				inMelee = true
				local ok, a = pcall(melee, self, ...)
				inMelee = false
				if not ok then error(a, 0) end
				return a
			end
		end
		npc.takeDamage = function(self, amount, damageType, attacker, inflictor, ...)
			-- appelé en plein calcul physique : jamais d'erreur vers le jeu
			local ok, spared = pcall(function()
				if (tonumber(self.health) or 1) <= 0 or (tonumber(amount) or 0) <= 0 then return false end
				local actorAPI = deps.actor or actor
				local types = actorAPI and actorAPI.DAMAGE_TYPE or {}
				local kind = inMelee and 'melee' or exploder.hitKind(types, damageType, attacker, inflictor)
				return noteHit(self.__dsExploderZ, self, kind, damageType ~= nil
					and (damageType == types.EXPLOSION or damageType == types.FIRE))
			end)
			if not ok then report('coup illisible : ' .. tostring(spared)) end
			if ok and spared then
				-- il va éclater : la balle ne le couche pas avant l'heure. Un point de moins, pour que
				-- ce qui surveille sa santé le sache blessé (réveil d'un endormi : controller:updateHorde)
				self.health = math.max(1, (tonumber(self.health) or 1) - 1)
				return
			end
			return take(self, amount, damageType, attacker, inflictor, ...)
		end
	end

	--- Arrêt, regard vers le joueur, gonflement.
	local function hold(npc, entry, px, py)
		try(npc, 'setPathUseDelay', math.max(0, entry.fuse) + 0.1)
		if px then
			local dy, dx = py - entry.y, px - entry.x
			try(npc, 'setTargetViewAngleOverride', math.directiontodeg
				and math.directiontodeg(dy, dx) or math.deg(math.atan2(dy, dx)) % 360)
		end
		local progress = progressOf(entry)
		entry.progress = progress -- lu par scripts/zombie_anim.lua
		setSwell(npc, 1 + cfg.swell * progress
			+ 0.05 * math.sin(progress * progress * 60) * progress)
	end

	--- Voie libre entre les deux points ? nil si le lancer est impossible.
	local function clearLine(player, x1, y1, x2, y2, height, worldObj)
		local worldAPI = deps.world or world
		local mask = worldAPI and worldAPI.BITMASK_WORLD
			or worldObj and worldObj.BITMASK_WORLD
		if not mask or type(player.runGenericRaycastNoObject) ~= 'function' then
			report('raycast indisponible')
			return nil
		end
		local ok, hit = pcall(player.runGenericRaycastNoObject, player,
			x1, y1, x2, y2, height, 0, mask)
		if not ok or type(hit) ~= 'table' then
			report('raycast en échec : ' .. tostring(hit))
			return nil
		end
		local clear = hit.fixture == nil
		try(hit, 'reset')
		return clear
	end

	local function light(npc, entry, time, px, py)
		entry.fuse, entry.total, entry.from = time, time, 0
		npc.__dsBursting = true -- les tourelles et Steve ne gâchent plus rien sur lui
		state.totalFuses = state.totalFuses + 1
		hold(npc, entry, px, py)
		notify('onFuse', entry.x, entry.y, npc, time)
	end

	local function tryLight(npc, entry, px, py, ctx)
		local dx, dy = px - entry.x, py - entry.y
		if dx * dx + dy * dy > cfg.triggerRange * cfg.triggerRange then return end
		if entry.retry > 0 then return end
		if not clearLine(ctx.player, entry.x, entry.y, px, py,
			try(npc, 'getVirtualHeight') or 0, ctx.world) then
			entry.retry = cfg.losRetry
			return
		end
		light(npc, entry, cfg.fuseTime, px, py)
	end

	--- Balle reçue : il s'arrête et se prépare shotFuse secondes. Déjà en préparation, il ne lui
	--- en reste pas davantage ; les balles suivantes n'y changent rien.
	local function lightByShot(npc, entry, px, py)
		entry.shot, entry.credited = nil, true
		if not entry.fuse then
			light(npc, entry, cfg.shotFuse, px, py)
		elseif entry.fuse > cfg.shotFuse then
			entry.from, entry.total, entry.fuse = progressOf(entry), cfg.shotFuse, cfg.shotFuse
			notify('onStop', npc) -- le son reprend, calé sur la nouvelle fin
			notify('onFuse', entry.x, entry.y, npc, entry.fuse)
		end
	end

	--- Bout de la mèche : l'explosion part, le zombie meurt avec elle. Si une balle l'a
	--- provoquée, le joueur l'a voulu : score et butin gardés.
	local function detonate(z, npc, entry, player)
		local killer = entry.credited and player or nil
		entry.fuse, entry.spentAt, entry.credited = nil, state.time, nil
		if not killer then z.selfDestruct = true end
		queueBlast(entry.x, entry.y, 0, npc)
		local ok, err = pcall(function() npc:die(killer, nil) end)
		if not ok then report('die() a échoué : ' .. tostring(err)) end
	end

	local function updateExploder(z, npc, entry, dt, ctx, px, py)
		watch(z, npc)
		if entry.disarmedAt then
			-- Touché en mêlée pendant la mèche et encore debout : il s'effondre.
			if state.time - entry.disarmedAt <= 1 then
				try(npc, 'die', ctx.player)
				return
			end
			entry.disarmedAt = nil  -- le moteur a refusé : il redevient dangereux
		end
		if entry.spentAt then
			-- Mort en file. Toujours debout après une seconde : il a survécu, il
			-- redevient un explosif ordinaire plutôt qu'un zombie figé.
			if state.time - entry.spentAt <= 1 then return end
			entry.spentAt, z.selfDestruct, npc.__dsBursting = nil, nil, nil
			setSwell(npc, 1)
		end
		local x, y = centerOf(npc)
		if not x then return release(npc, entry) end
		entry.x, entry.y = x, y
		entry.retry = math.max(0, entry.retry - dt)
		entry.held = exploder.isSilentlyHeld(npc)
		if entry.held then
			release(npc, entry)     -- saisi : la mèche s'éteint
			entry.shot, entry.burst = nil, nil
			return
		end
		if entry.shot then lightByShot(npc, entry, px, py) end
		if entry.burst and entry.fuse then
			-- Pris dans une autre explosion ou dans le feu pendant la mèche : elle part tout de suite.
			entry.burst, entry.credited = nil, true
			notify('onStop', npc)
			setSwell(npc, 1)
			detonate(z, npc, entry, ctx.player)
		elseif entry.fuse then
			entry.fuse = entry.fuse - dt
			if entry.fuse <= 0 then return detonate(z, npc, entry, ctx.player) end
			hold(npc, entry, px, py)
		elseif px and z.dormant ~= true and not z.senses then
			tryLight(npc, entry, px, py, ctx)
		end
	end

	local function updateGround(dt)
		for i = #state.ground, 1, -1 do
			local body = state.ground[i]
			body.fuse = body.fuse - dt
			if body.fuse <= 0 then
				table.remove(state.ground, i)
				queueBlast(body.x, body.y, 0, body.actor)
			end
		end
	end

	--- Avance d'une frame de jeu. dt = 0 (pause) ne change rien ; une cinématique
	-- suspend les mèches.
	function api:update(dt, ctx)
		if not finite(dt) or dt <= 0 or not ctx then return end
		if state.failed and state.object then detach() end
		local player = ctx.player
		if not player or inCutscene() then return end
		context = ctx
		state.time = state.time + dt
		local px, py = centerOf(player)
		if isDead(player) or isKnockedOut(player)
			or try(try(player, 'getState'), 'getPreventFireAOE') == true then
			px, py = nil, nil       -- mort ou en conduit : aucune nouvelle mèche
		end
		local listed = {}
		for _, z in ipairs(ctx.zombies or {}) do
			local npc = z.actor
			if npc and z.category == exploder.CATEGORY then
				listed[npc] = true
				-- À terre : l'entrée est gardée, onDeath() décidera.
				if not isDead(npc) and not isKnockedOut(npc) then
					updateExploder(z, npc, entryFor(npc), dt, ctx, px, py)
				end
			end
		end
		for npc, entry in pairs(state.entries) do
			if not listed[npc] then
				release(npc, entry)
				state.entries[npc] = nil
			end
		end
		for i = #state.puffs, 1, -1 do
			state.puffs[i].left = state.puffs[i].left - dt
			if state.puffs[i].left <= 0 then table.remove(state.puffs, i) end
		end
		updateGround(dt)
		updateBlasts(dt)
	end

	--- Décide du sort d'un explosif qui vient de mourir.
	function api:onDeath(z, x, y, depth)
		if not z or z.exploderSettled then return 'spent' end
		z.exploderSettled = true
		local npc = z.actor
		local entry = npc and state.entries[npc] or {}
		local fuse, spent = entry.fuse, entry.spentAt
		if npc then
			setSwell(npc, 1)
			state.entries[npc] = nil
		end
		if spent then return 'spent' end
		if not (finite(x) and finite(y)) then x, y = centerOf(npc) end
		if not x then x, y = entry.x, entry.y end
		-- Saisi, achevé en mêlée, ou assommé sans projectile : aucune explosion.
		if entry.held or z.lastHit == 'melee' or (z.knockedOutAt and z.lastHit ~= 'shot') then
			state.totalDefused = state.totalDefused + 1
			disarmed(z, x, y, npc, fuse ~= nil)
			return 'defused'
		end
		if z.knockedOutAt and finite(x) then
			-- couché par une balle (caoutchouc) : le même délai que debout
			state.ground[#state.ground + 1] = {
				x = x, y = y, actor = npc, fuse = fuse or cfg.shotFuse,
				total = fuse and entry.total or cfg.shotFuse, from = fuse and entry.from or 0,
			}
			if not fuse then
				state.totalFuses = state.totalFuses + 1
				notify('onFuse', x, y, npc, cfg.shotFuse)
			end
			return 'fuse'
		end
		if fuse then notify('onStop', npc) end -- abattu en pleine mèche
		return queueBlast(x, y, depth, npc) and 'blast' or 'spent'
	end

	--- Mèche allumée ou mort imminente : ni redirigé, ni en train de frapper.
	function api:isBusy(npc)
		local entry = npc ~= nil and state.entries[npc] or nil
		return entry ~= nil and (entry.fuse ~= nil or entry.spentAt ~= nil)
	end

	-- -----------------------------------------------------------------------
	-- Rendu (coordonnées monde)
	-- -----------------------------------------------------------------------

	local function disc(g, color, alpha, x, y, radius)
		g.setColor(color[1], color[2], color[3], 255 * alpha)
		g.circle('fill', x, y, radius, 24)
	end

	local TEAR = { 0, -1.6, 0.4, -0.5, 1.7, -0.3, 0 } -- une déchirure, pas un zigzag

	--- La fente du sac : une ligne brisée qui s'allonge et s'écarte, le sang vert au fond.
	local function drawSlit(g, x, y, half, gape)
		local c, top, low = exploder.COLORS, {}, {}
		for i = 0, 6 do
			local t = i / 6
			local px = x - half + 2 * half * t
			local py = y + TEAR[i + 1]
			local open = gape * math.sin(math.pi * t)
			top[#top + 1], top[#top + 2] = px, py - open
			low[#low + 1], low[#low + 2] = px, py + open
		end
		for i = 2, 6 do -- le fond : des traits verticaux entre les deux lèvres
			g.setColor(c.ooze[1], c.ooze[2], c.ooze[3], 255)
			g.setLineWidth(math.max(3.5, half / 3 + 0.5)) -- assez large pour que les traits se rejoignent
			g.line(top[2 * i - 1], top[2 * i], low[2 * i - 1], low[2 * i])
		end
		g.setColor(c.spore[1], c.spore[2], c.spore[3], 255)
		g.setLineWidth(1)
		g.line(top)
		g.line(low)
	end

	local function sacRadius(progress) return 4 + 8 * progress end

	--- Le sac gonfle, bat de plus en plus vite et de plus en plus vif, puis se fend.
	--- which : 'dust' (spores tombées au sol), 'sac' (sur le corps), nil : les deux.
	local function drawFuse(g, x, y, progress, which)
		local c = exploder.COLORS
		local beat = math.sin(progress * (18 + 34 * progress))
		local r = sacRadius(progress) + 1.2 * beat * progress
		g.setBlendMode('alpha', 'alphamultiply')
		if which ~= 'sac' then
			-- la poussière gagne peu à peu tout ce que le souffle atteindra : ni trait, ni cercle
			g.setColor(c.spore[1], c.spore[2], c.spore[3], 255 * 0.5)
			for i = 1, exploder.DUST do
				local far = (i / exploder.DUST) ^ 0.4 -- un peu plus serrés au bord : on voit où il s'arrête
				if far <= progress * 1.15 then
					local a = i * 2.39996
					g.rectangle('fill', math.floor(x + math.cos(a) * far * cfg.radius),
						math.floor(y + math.sin(a) * far * cfg.radius), i % 2 + 1, i % 3 == 0 and 2 or 1)
				end
			end
		end
		if which == 'dust' then return end
		-- il rougit jusqu'au bout ; le battement s'y ajoute
		local heat = math.max(0, math.min(1, 0.9 * progress + 0.3 * beat * (0.3 + 0.7 * progress)))
		local skin = { c.sac[1] + (c.hot[1] - c.sac[1]) * heat, c.sac[2] + (c.hot[2] - c.sac[2]) * heat,
			c.sac[3] + (c.hot[3] - c.sac[3]) * heat }
		disc(g, c.rim, 0.95, x, y, r + 1.5)
		disc(g, skin, 1, x, y, r)
		for i = 1, 5 do -- cloques et jeunes chapeaux sur la membrane
			local a = i * 2.4
			local cx, cy = x + math.cos(a) * r * 0.85, y + math.sin(a) * r * 0.85
			local size = (i % 2 == 0 and 2.6 or 1.8) * (0.4 + 0.8 * progress)
			disc(g, c.rim, 1, cx, cy, size + 0.8)
			disc(g, c.spore, 0.9, cx - 0.4, cy - 0.4, size * 0.7)
		end
		if progress > 0.3 then
			local split = (progress - 0.3) / 0.7
			drawSlit(g, x, y, r * (0.45 + 0.65 * split), 0.3 + 3.4 * split * split)
		end
		-- quelques spores qui fuient, de plus en plus loin
		g.setColor(c.spore[1], c.spore[2], c.spore[3], 255 * (0.55 + 0.4 * progress))
		local clock = progress * cfg.fuseTime
		for i = 1, math.floor(3 + 13 * progress * progress) do
			local t = (clock * (1.1 + (i % 5) * 0.22) + i * 0.37) % 1
			local a = i * 2.39996
			local d = r * 0.5 + t * (10 + 20 * progress)
			local size = i % 4 == 0 and 2 or 1
			g.rectangle('fill', x + math.cos(a) * d, y + math.sin(a) * d - 5 * t, size, size)
		end
	end

	--- Désamorcé : le sac se vide d'un souffle froid, quelques grains qui retombent.
	local function drawPuff(g, puff)
		local c, t = exploder.COLORS.safe, puff.left / exploder.PUFF_TIME
		g.setBlendMode('alpha', 'alphamultiply')
		g.setColor(c[1], c[2], c[3], 255 * t)
		for i = 1, 9 do
			local a, d = i * 2.39996, 4 + (1 - t) * (6 + i)
			g.rectangle('fill', puff.x + math.cos(a) * d, puff.y + math.sin(a) * d, 2, 2)
		end
	end

	--- Dessin d'une image, appelé par priorityRenderer. Ne modifie jamais la
	-- liste de rendu : une erreur désactive le dessin, update() fera le retrait.
	--- part : 'ground' (spores tombées), 'body' (sacs des corps au sol), 'air' (sacs des
	-- porteurs debout, désamorçages), nil : tout.
	function api:drawFrame(part)
		if not state.applied or state.failed then return false end
		local g, drawn = (deps.love or love).graphics, false
		local shader, blend, alphaMode, width = nil, 'alpha', 'alphamultiply', 1
		local ok, err = pcall(function()
			local function begin()
				if drawn then return end
				drawn = true
				if g.getShader then shader = g.getShader() end
				if g.getBlendMode then blend, alphaMode = g.getBlendMode() end
				if g.getLineWidth then width = g.getLineWidth() end
				g.setShader()
			end
			-- dans le noir, le sac seul luit
			local function fuse(x, y, entry, which)
				begin()
				local progress = progressOf(entry)
				drawFuse(g, x, y, progress, which)
				if which ~= 'sac' then return end
				-- en vision nocturne tout est déjà amplifié : un trait non éclairé y vire au blanc
				local okNvg, nvg = pcall(function() return require('scripts/lighting').nvgActive() end)
				if okNvg and nvg then return end
				world_layer.emissive(g, function(pen)
					pen.circle('fill', x, y, sacRadius(progress), 16)
				end)
			end
			for _, entry in pairs(state.entries) do
				if entry.fuse then
					if part ~= 'air' and part ~= 'body' then fuse(entry.x, entry.y, entry, 'dust') end
					if part ~= 'ground' and part ~= 'body' then fuse(entry.x, entry.y, entry, 'sac') end
				end
			end
			for _, body in ipairs(state.ground) do
				if part ~= 'air' and part ~= 'body' then fuse(body.x, body.y, body, 'dust') end
				if part ~= 'ground' and part ~= 'air' then fuse(body.x, body.y, body, 'sac') end
			end
			if part ~= 'ground' and part ~= 'body' then
				for _, puff in ipairs(state.puffs) do
					begin()
					drawPuff(g, puff)
				end
			end
		end)
		if drawn then
			pcall(g.setColor, 255, 255, 255, 255)
			pcall(g.setBlendMode, blend, alphaMode)
			pcall(g.setLineWidth, width)
			if shader then pcall(g.setShader, shader) else pcall(g.setShader) end
		end
		if not ok then
			state.failed = true
			report('dessin impossible : ' .. tostring(err))
			return false
		end
		return drawn
	end

	-- -----------------------------------------------------------------------
	-- Cycle de vie
	-- -----------------------------------------------------------------------

	--- Enregistre le rendu. Sans lui l'explosif reste jouable : le gonflement et le
	-- sifflement ne dépendent pas de ce dessin. Idempotent.
	function api:apply()
		if state.failed then return false end
		if state.applied then return true end
		local renderer = deps.priorityRenderer or priorityRenderer
		if not (renderer and renderer.add and renderer.remove) then
			report('priorityRenderer absent')
			return false
		end
		local gameAPI = deps.game or game
		local base = gameAPI and tonumber(gameAPI.MAIN_FRAMEBUFFER_PRIORITY)
			or exploder.BASE_PRIORITY
		local ok, objects = pcall(world_layer.attach, renderer, {
			{ base + exploder.PRIORITY_OFFSET, 'air' }, { world_layer.GROUND, 'ground' },
			{ world_layer.BODY, 'body' } }, function(part) api:drawFrame(part) end)
		local err = objects
		if not ok then
			report('priorityRenderer:add a échoué : ' .. tostring(err))
			return false
		end
		state.renderer, state.objects, state.object, state.applied = renderer, objects, objects[1], true
		return true
	end

	--- Oublie mèches et explosions en attente ; le rendu reste enregistré.
	function api:reset()
		for npc, entry in pairs(state.entries) do release(npc, entry) end
		state.entries, state.ground, state.blasts, state.playerHits = {}, {}, {}, {}
		state.puffs = {}
		state.time = 0
		state.totalFuses, state.totalBlasts, state.totalDefused = 0, 0, 0
		context = {}
	end

	--- Remise à zéro complète et retrait du rendu. Idempotent.
	function api:restore()
		api:reset()
		detach()
		state.failed, state.lastError = false, nil
		return true
	end

	--- Complète la configuration et/ou les callbacks (utile au singleton).
	function api:configure(newCfg, callbacks)
		merge(cfg, newCfg)
		merge(deps, callbacks)
	end

	function api:isApplied() return state.applied and not state.failed end
	function api:getState() return state end

	return api
end

-- Singleton paresseux ; des arguments ultérieurs complètent ses réglages.
local default = nil
function exploder.get(cfg, deps)
	if not default then
		default = exploder.new(cfg, deps)
	elseif cfg or deps then
		default:configure(cfg, deps)
	end
	return default
end

return exploder
