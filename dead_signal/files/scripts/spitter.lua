-- DEAD SIGNAL — zombie « cracheur » (nom interne) : le Lanceur, qui jette sa propre chair.
--
-- Un lanceur qui voit le joueur s'arrête, arme, lance vers l'endroit visé puis reprend sa
-- course. Deux lancers alternent, chacun avec son annonce, sa traînée et son impact :
--   'arm'    il saisit son bras droit, se l'arrache, le brandit derrière lui (visée figée) et le
--            jette, tournoyant, dans un sillage de sang vert et de spores. Un geste long, à voir
--            venir ; joueur caché ou bras déjà perdu avant l'arrachement : il renonce. Il reste manchot, moignon couvert de champignons, qui finissent
--            par refaire un bras (armState) ;
--   'bunch'  il arrache de son dos une grappe de polypores, qui éclate en nuage de spores et
--            laisse un tapis fongique toxique (là où il retombe sans toucher le joueur).
-- Le projectile est lent, va tout droit et s'écrase sur les murs. Un lancer ne blesse qu'UNE
-- fois, à l'impact ou, pour la grappe, en marchant sur son tapis : mêmes dégâts, portée,
-- cadence et rayon pour les deux. La pose du zombie est celle de scripts/zombie_anim.lua.
--
-- Module AUTONOME : l'appelant fournit la liste des zombies et le joueur, ce
-- module ne lit ni config.lua ni controller.lua (sauf le facteur de dégâts commun).
--
-- INTERFACE
--   spitter.new(cfg, deps) / spitter.get(cfg, deps) (singleton)
--   api:apply() / restore() / isApplied()   enregistrement du rendu
--   api:update(dt, ctx)                      ctx = { zombies, player, world, damageMult }
--   api:isBusy(actor)                        true pendant la préparation du tir
--   api:armState(actor)                      nil (deux bras), 'gone' ou la repousse 1..3
--   api:reset() / configure(cfg, callbacks) / getState()
--   deps.onWindup(x, y, actor, sorte), deps.onTear(x, y, actor) quand le bras va céder,
--   deps.onSpit(x, y, actor, sorte) au départ,
--   deps.onHit(x, y, actor, degats), deps.onRegrow(x, y, actor),
--   deps.onSplash(x, y, raison, sorte) avec raison = 'player' | 'wall' | 'range',
--   deps.onCarpet(x, y) quand un tapis s'étale, deps.armSprite(actor) -> image du bras
--   { texture, quad, w, h } (sans elle, un bras au pixel est dessiné)
-- Tant que apply() n'a pas réussi, aucun cracheur ne tire : une attaque dont le
-- signal visuel ne peut pas être dessiné serait impossible à esquiver.
-- entry.tell (1 saisit, 2 arrache, 3 brandit) donne l'image du bras à scripts/zombie_anim.lua.
--
-- API MOTEUR, prouvées par désassemblage (_reference/api_dump/, « src » = ligne
-- du source d'origine, « dump » = ligne du fichier .lua.txt) :
--   DÉGÂTS  playerActor:takeDamage(degats, type, attaquant, inflicteur, regen)
--     (player_controller src 2035, dump 16804) : ignore un joueur mort ou en
--     GOD_MODE, applique le multiplicateur d'état et difficulty:scalePlayerDamage,
--     puis actor.takeDamage (actor src 1962) -> changeHealth -> die, et enfin
--     l'effet de blessure (hurtEffectState) et la vibration.
--     * L'inflicteur doit rester nil : playerActor:_die appelle sans garde
--       inflicteur:onKilledActor (src 5172, dump 9949-9953). onHitMelee passe nil
--       de la même façon (src 4060).
--     * takeDamage n'applique PAS game.difficulty.damageMult : chaque appelant
--       le fait. Pour un projectile, onHitBullet utilise realPlayerDamage
--       (= playerDamageMult * damageMult ; src 5089, dump 10174).
--     * type FIRE : c'est ainsi que le feu blesse un acteur (fire_spreading
--       src 892) ; BULLET supposerait un passage par l'armure.
--   RAYCAST  acteur:runGenericRaycastNoObject(x1, y1, x2, y2, hauteur, angle, masque)
--     (generic_height_raycast src 143) : hit.fixture nil = voie libre, sinon
--     hit.x / hit.y. Même appel que base_goon_state src 1229 (npc:getVirtualHeight(),
--     0) et player_aim_data src 54 (lancé par le joueur). Masque BITMASK_WORLD
--     (murs + objets) comme actor:createBlood (src 522) : BITMASK_SOLID contient
--     aussi PLAYER et NPC, la horde masquerait alors toujours le joueur.
--     Le résultat est un objet PARTAGÉ : le lire tout de suite, puis hit:reset().
--   IMMOBILISER  goon:setPathUseDelay(secondes) (goon src 5706), la méthode des
--     portes (interact_door_task). setCanUsePath(false) ne tient PAS : goon:_update
--     rappelle setPathUseDelay(max(delai - dt, 0)) à chaque passage (dump 6563),
--     ce qui réécrit canUsePath avant de suivre le chemin (dump 6903). Le délai
--     s'éteint seul : un zombie ne peut pas rester figé par ce module.
--   ORIENTER  goon:setTargetViewAngleOverride(degres) (src 5198), à répéter :
--     goon:_update efface viewAngOverride à chaque passage (dump 7002).
--   CONDUIT  état:getPreventFireAOE() vaut true dans player_vent (src 59) et false
--     ailleurs (states/state src 41) ; le feu épargne ainsi un joueur en conduit.
--   RENDU  main_renderer (src 8) : camera:set(), priorityRenderer:draw(),
--     camera:unset() => coordonnées MONDE. Le tampon principal est composé à la
--     priorité game.MAIN_FRAMEBUFFER_PRIORITY (lumière, vision nocturne, exposition).
--     Le crachat est dessiné juste AVANT ; le projectile, la visée et le liseré du
--     tapis sont aussi marqués lumineux (scripts/world_layer.lua) pour rester
--     lisibles dans le noir. priorityRenderer:draw parcourt une borne FIGÉE (src 66) :
--     ne jamais ajouter ni retirer d'objet pendant un dessin.
local config = require('scripts/config')
local spitter = {}

local log = require('scripts/log')
local kit = require('scripts/fungus_kit')
local horde_ai = require('scripts/horde_ai')
local world_layer = require('scripts/world_layer')

spitter.CATEGORY = 'spitter'
spitter.BASE_PRIORITY = 1000000   -- si game.MAIN_FRAMEBUFFER_PRIORITY est illisible
spitter.PRIORITY_OFFSET = -0.43 -- avant la composition : lumière et vision nocturne du jeu

spitter.DEFAULTS = {
	-- déclenchement
	minRange = 60,           -- px : plus près, le zombie griffe (portée 33 à 42)
	maxRange = 320,          -- px : distance maximale pour commencer un tir
	losRetry = 0.2,          -- s entre deux tests de vue ratés (coût des raycasts)
	-- rythme
	windup = 0.85,           -- s de préparation visible de la grappe, zombie arrêté
	aimLock = 0.2,           -- s avant le tir : la visée ne suit plus le joueur
	armWindup = 1.6,         -- s : le bras, geste entier
	armTear = 0.5,           -- s après le début : il l'arrache…
	armRaise = 0.95,         -- … puis le brandit derrière lui
	armLock = 0.35,          -- s avant le tir : visée figée
	tearLead = 0.18,         -- s : le craquement de ds_fung_rip vient après son début
	cooldown = 2.6,          -- s entre deux tirs d'un même zombie
	cooldownSpread = 0.7,    -- s : décalage propre à chaque zombie, de 0 à cette valeur
	firstDelay = 0.5,        -- s avant le premier tir (décalage en plus)
	minGap = 0.25,           -- s entre deux débuts de préparation, tous zombies
	-- projectile
	speed = 260,             -- px/s : assez lent pour être esquivé
	armSpeed = 210,          -- px/s : le bras, plus lent, qu'on voit tournoyer
	armSpin = 0.075,         -- rad par px parcouru : deux tours et demi par seconde
	maxFlight = 420,         -- px parcourus avant de retomber
	hitRadius = 16,          -- px : rayon du corps du joueur (hitboxW = 32)
	mouthOffset = 13,        -- px entre le centre du zombie et sa bouche
	maxProjectiles = 12,     -- tirs en vol + en préparation
	damagePercent = 0.10,    -- part de la santé MAX du joueur
	-- impact
	splashTime = 0.45,       -- s : gerbe ou nuage de spores
	maxSplashes = 16,
	restTime = 2.5,          -- s : le bras retombé reste au sol (sans danger)
	-- tapis de la grappe : toxique au rayon hitRadius, une seule blessure par lancer
	carpetTime = 2.5,        -- s ; 0 : pas de tapis
	carpetDelay = 0.35,      -- s avant d'être toxique : le temps qu'il s'étale
	-- le bras : manchot pendant stumpTime, puis les champignons le refont
	stumpTime = 3.2,         -- s
	regrowTime = 1.8,        -- s, en trois stades
}

-- Couleurs 0-255, éclairées par le jeu comme le décor. La matière fongique vient de
-- scripts/fungus_kit.lua ; le reste est le sang vert des zombies et la lueur des spores.
spitter.COLORS = {
	ichor = { 78, 146, 32 },
	ichorDark = { 36, 80, 22 },
	ichorLight = { 140, 208, 62 },
	spore = { 214, 196, 112 },    -- poussière de spores
	toxin = { 196, 224, 92 },     -- bord du tapis : la zone qui blesse
	skin = { 120, 138, 92 },
	bone = { 188, 174, 138 },
	rim = { 10, 14, 4 },
}

local GOLDEN = 0.6180339887   -- répartit les décalages sans tirage aléatoire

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

local function isDown(object)
	return try(object, 'isDead') == true or try(object, 'isUnconscious') == true
end

--- Dégâts d'un lancer : fraction de la santé max x multiplicateurs, au moins 1.
function spitter.damageFor(maxHealth, percent, mult, difficultyMult)
	local raw = (maxHealth or 0) * (percent or 0) * (mult or 1) * (difficultyMult or 1)
	if not finite(raw) or raw <= 0 then return 0 end
	return math.max(1, math.floor(raw + 0.5))
end

--- Le segment (x1,y1)-(x2,y2) touche-t-il le disque (cx,cy,r) ? Retourne le point
-- le plus proche. `blocked` : le segment finit sur un mur, un centre situé
-- au-delà de cette extrémité est donc de l'autre côté et reste à l'abri.
function spitter.segmentHit(x1, y1, x2, y2, cx, cy, r, blocked)
	local dx, dy = x2 - x1, y2 - y1
	local len2 = dx * dx + dy * dy
	local t = len2 > 0 and ((cx - x1) * dx + (cy - y1) * dy) / len2 or 0
	if blocked and t > 1 then return nil end
	t = math.max(0, math.min(1, t))
	local px, py = x1 + dx * t, y1 + dy * t
	local ex, ey = cx - px, cy - py
	if ex * ex + ey * ey > r * r then return nil end
	return px, py
end

--- Crée une instance indépendante (deps injectables pour les tests).
function spitter.new(cfg, deps)
	deps = merge({}, deps)
	cfg = merge(merge({}, spitter.DEFAULTS), cfg)

	local state = {
		applied = false, failed = false, renderer = nil, object = nil,
		time = 0, gap = 0, seq = 0,
		spitters = {},      -- [acteur] = { cooldown, offset, windup, x, y, ... }
		projectiles = {}, splashes = {}, carpets = {},
		totalSpits = 0, totalHits = 0, lastError = nil,
	}
	local api = {}

	local function report(msg)
		if msg == state.lastError then return end
		state.lastError = msg
		pcall(deps.log or log.write, '[DS] lanceur : ' .. tostring(msg))
	end

	local function notify(name, ...)
		if type(deps[name]) ~= 'function' then return end
		local ok, err = pcall(deps[name], ...)
		if not ok then report(name .. ' a échoué : ' .. tostring(err)) end
	end

	--- Retire l'objet de rendu (sans effet s'il est absent). Jamais pendant un dessin.
	local function detach()
		world_layer.detach(state.renderer, state.objects)
		state.object, state.objects, state.renderer, state.applied = nil, nil, nil, false
	end

	-- -----------------------------------------------------------------------
	-- Colle moteur
	-- -----------------------------------------------------------------------

	--- Premier obstacle entre deux points. Retourne ok, x, y (x nil = voie libre).
	local function raycast(player, x1, y1, x2, y2, height, worldObj)
		local worldAPI = deps.world or world
		local mask = worldAPI and worldAPI.BITMASK_WORLD
			or worldObj and worldObj.BITMASK_WORLD
		if not mask or type(player.runGenericRaycastNoObject) ~= 'function' then
			report('raycast indisponible')
			return false
		end
		local ok, hit = pcall(player.runGenericRaycastNoObject, player,
			x1, y1, x2, y2, height, 0, mask)
		if not ok or type(hit) ~= 'table' then
			report('raycast en échec : ' .. tostring(hit))
			return false
		end
		local x, y = nil, nil
		if hit.fixture then x, y = hit.x, hit.y end
		try(hit, 'reset')
		return true, x, y
	end

	--- Le joueur peut-il être visé et blessé maintenant ?
	local function isTargetable(player)
		if not player or isDown(player) then return false end
		if try(try(player, 'getState'), 'getPreventFireAOE') == true then return false end
		local cutsceneAPI = deps.cutscene or cutscene
		return not try(cutsceneAPI and cutsceneAPI.state, 'getCutscene')
	end

	local function hurt(player, shot)
		local gameAPI, actorAPI = deps.game or game, deps.actor or actor
		local difficulty = gameAPI and gameAPI.difficulty or {}
		local maxHealth = try(player, 'getMaxHealth')
		if not finite(maxHealth) or maxHealth <= 0 then maxHealth = 100 end
		local damage = spitter.damageFor(maxHealth, cfg.damagePercent,
			(shot.damageMult or 1) * (config.zombieDamageFactor or 1),
			difficulty.realPlayerDamage or difficulty.damageMult)
		if damage <= 0 then return 0 end
		-- Direction de l'impact, comme onHitMelee. Seul getPos est lu : le point
		-- de départ du tir convient, même si le cracheur a disparu entre-temps.
		try(player, 'calculateImpactAngle', {
			getPos = function() return shot.startX, shot.startY end,
		})
		local ok, err = pcall(function()
			player:takeDamage(damage, actorAPI.DAMAGE_TYPE.FIRE, shot.actor, nil)
		end)
		if not ok then
			report('takeDamage a échoué : ' .. tostring(err))
			return 0
		end
		return damage
	end

	-- -----------------------------------------------------------------------
	-- Préparation et tir
	-- -----------------------------------------------------------------------

	--- Met fin à la préparation et rend sa course au zombie.
	local function release(npc, entry)
		if not entry.windup then return end
		entry.windup, entry.tell = nil, nil
		if not isDown(npc) then try(npc, 'setPathUseDelay', 0) end
	end

	local function cancelAll()
		for npc, entry in pairs(state.spitters) do release(npc, entry) end
		state.projectiles, state.splashes, state.carpets = {}, {}, {}
	end

	local function entryFor(npc)
		local entry = state.spitters[npc]
		if not entry then
			state.seq = state.seq + 1
			local offset = (state.seq * GOLDEN) % 1 * cfg.cooldownSpread
			entry = { offset = offset, cooldown = cfg.firstDelay + offset }
			state.spitters[npc] = entry
		end
		return entry
	end

	local function pendingShots()
		local n = #state.projectiles
		for _, entry in pairs(state.spitters) do
			if entry.windup then n = n + 1 end
		end
		return n
	end

	local function aimAt(entry, x, y, tx, ty)
		local dx, dy = tx - x, ty - y
		local length = math.sqrt(dx * dx + dy * dy)
		if length > 0.001 then entry.dirX, entry.dirY = dx / length, dy / length end
	end

	--- nil (deux bras), 'gone', ou le stade 1..3 de la repousse.
	local function armState(entry)
		if not entry.thrownAt then return nil end
		local age = state.time - entry.thrownAt
		if age < cfg.stumpTime then return 'gone' end
		local stage = 1 + math.floor((age - cfg.stumpTime) / math.max(0.001, cfg.regrowTime) * 3)
		if stage > 3 then
			entry.thrownAt = nil
			return nil
		end
		return stage
	end

	--- Le prochain lancer : bras et grappe alternent ; sans bras entier, la grappe.
	local function nextKind(npc, entry)
		if entry.kind == 'arm' or armState(entry) or npc.__dsMaim then return 'bunch' end
		return 'arm'
	end

	--- Arrêt, regard vers la cible et point d'où part le lancer.
	local function hold(npc, entry, x, y)
		-- Marge : le délai ne doit pas expirer juste avant le tir.
		try(npc, 'setPathUseDelay', math.max(0, entry.windup) + 0.1)
		local angle = math.directiontodeg and math.directiontodeg(entry.dirY, entry.dirX)
			or math.deg(math.atan2(entry.dirY, entry.dirX)) % 360
		try(npc, 'setTargetViewAngleOverride', angle)
		entry.x = x + entry.dirX * cfg.mouthOffset
		entry.y = y + entry.dirY * cfg.mouthOffset
	end

	local function tryStart(npc, entry, x, y, px, py, ctx)
		if state.gap > 0 or pendingShots() >= cfg.maxProjectiles then return end
		local dx, dy = px - x, py - y
		local d2 = dx * dx + dy * dy
		if d2 < cfg.minRange * cfg.minRange or d2 > cfg.maxRange * cfg.maxRange then return end
		-- Délai déjà posé par le moteur : le zombie ouvre une porte.
		if (tonumber(npc.pathUseDelay) or 0) > 0 then return end
		local height = try(npc, 'getVirtualHeight') or 0
		local ok, wallX = raycast(ctx.player, x, y, px, py, height, ctx.world)
		if not ok or wallX then
			entry.cooldown = cfg.losRetry
			return
		end
		entry.kind = nextKind(npc, entry)
		local arm = entry.kind == 'arm'
		entry.span, entry.lock = arm and cfg.armWindup or cfg.windup, arm and cfg.armLock or cfg.aimLock
		entry.windup, entry.height, entry.torn = entry.span, height, nil
		entry.tell = arm and 1 or nil
		state.gap = cfg.minGap
		aimAt(entry, x, y, px, py)
		hold(npc, entry, x, y)
		notify('onWindup', x, y, npc, entry.kind)
	end

	local function fire(npc, entry, x, y, damageMult)
		release(npc, entry)
		entry.cooldown = cfg.cooldown + entry.offset
		local kind = entry.kind or 'arm'
		if kind == 'arm' then entry.thrownAt, entry.stage = state.time, nil end
		-- Départ au centre du zombie : le premier raycast couvre aussi le trajet
		-- jusqu'à la bouche, un tir collé à un mur ne le traverse pas.
		state.projectiles[#state.projectiles + 1] = {
			actor = npc, x = x, y = y, startX = x, startY = y,
			dirX = entry.dirX, dirY = entry.dirY, height = entry.height,
			travelled = 0, lead = cfg.mouthOffset, damageMult = damageMult, kind = kind,
			speed = kind == 'arm' and cfg.armSpeed or cfg.speed,
			sprite = nil,
		}
		if kind == 'arm' and type(deps.armSprite) == 'function' then
			local ok, sprite = pcall(deps.armSprite, npc)
			if ok then state.projectiles[#state.projectiles].sprite = sprite end
		end
		state.totalSpits = state.totalSpits + 1
		notify('onSpit', entry.x, entry.y, npc, kind)
	end

	--- Le geste du bras. false : il renonce avant de l'arracher (joueur caché, bras perdu).
	local function armStep(npc, entry, x, y, px, py, ctx)
		local age = entry.span - entry.windup
		if not entry.torn and age >= cfg.armTear - cfg.tearLead then
			local ok, wall = raycast(ctx.player, x, y, px, py, entry.height, ctx.world)
			if not ok or wall or npc.__dsMaim then
				release(npc, entry)
				entry.cooldown, entry.kind = cfg.losRetry, 'bunch' -- le bras reste le prochain
				return false
			end
			entry.torn = true
			notify('onTear', x, y, npc)
		end
		entry.tell = age >= cfg.armRaise and 3 or age >= cfg.armTear and 2 or 1
		return true
	end

	local function updateSpitter(npc, entry, dt, ctx, px, py, damageMult)
		local x, y = centerOf(npc)
		if not x then return release(npc, entry) end
		local arm = armState(entry)
		if type(arm) == 'number' and not entry.stage then
			entry.stage = arm
			notify('onRegrow', x, y, npc)
		end
		-- aveuglé, suffoquant, renversé : le geste s'arrête là
		if horde_ai.isPhysicalState(horde_ai.stateID(npc)) then return release(npc, entry) end
		if not entry.windup then
			entry.cooldown = math.max(0, entry.cooldown - dt)
			if entry.cooldown <= 0 then tryStart(npc, entry, x, y, px, py, ctx) end
			return
		end
		entry.windup = entry.windup - dt
		if entry.kind == 'arm' and not armStep(npc, entry, x, y, px, py, ctx) then return end
		if entry.windup > entry.lock then aimAt(entry, x, y, px, py) end
		hold(npc, entry, x, y)
		if entry.windup <= 0 then fire(npc, entry, x, y, damageMult) end
	end

	-- -----------------------------------------------------------------------
	-- Projectiles et éclaboussures
	-- -----------------------------------------------------------------------

	local function splash(shot, x, y, reason)
		if #state.splashes >= cfg.maxSplashes then table.remove(state.splashes, 1) end
		state.splashes[#state.splashes + 1] = {
			x = x, y = y, age = 0, angle = math.atan2(shot.dirY, shot.dirX),
			kind = shot.kind, sprite = shot.sprite,
			spin = shot.travelled,
		}
		notify('onSplash', x, y, reason, shot.kind)
		-- la grappe qui manque son coup s'étale : il reste dangereux de marcher dessus
		if shot.kind == 'bunch' and reason ~= 'player' and cfg.carpetTime > 0 then
			if #state.carpets >= cfg.maxSplashes then table.remove(state.carpets, 1) end
			state.carpets[#state.carpets + 1] = { x = x, y = y, age = 0, shot = shot }
			notify('onCarpet', x, y)
		end
	end

	local function strike(shot, x, y)
		local damage = hurt(state.player, shot)
		if damage > 0 then
			state.totalHits = state.totalHits + 1
			notify('onHit', x, y, shot.actor, damage)
		end
	end

	--- Avance un projectile. Retourne false quand il doit disparaître.
	local function advance(shot, dt, ctx, px, py)
		local distance = math.min(shot.speed * dt + shot.lead, cfg.maxFlight - shot.travelled)
		shot.lead = 0
		local nx, ny = shot.x + shot.dirX * distance, shot.y + shot.dirY * distance
		local ok, wallX, wallY = raycast(ctx.player, shot.x, shot.y, nx, ny,
			shot.height, ctx.world)
		if not ok then return false end
		if wallX then nx, ny = wallX, wallY end
		local hitX, hitY = nil, nil
		if px then
			hitX, hitY = spitter.segmentHit(shot.x, shot.y, nx, ny, px, py,
				cfg.hitRadius, wallX ~= nil)
		end
		shot.x, shot.y = hitX or nx, hitY or ny
		shot.travelled = shot.travelled + distance
		if hitX then
			splash(shot, hitX, hitY, 'player')
			strike(shot, hitX, hitY)
			return false
		end
		if wallX or shot.travelled >= cfg.maxFlight then
			splash(shot, nx, ny, wallX and 'wall' or 'range')
			return false
		end
		return true
	end

	local function updateProjectiles(dt, ctx, px, py)
		local kept = {}
		for _, shot in ipairs(state.projectiles) do
			-- Relu à chaque tir : le précédent a pu tuer le joueur.
			local targetable = px and isTargetable(ctx.player)
			if advance(shot, dt, ctx, targetable and px or nil, py) then
				kept[#kept + 1] = shot
			end
		end
		state.projectiles = kept
	end

	local function updateSplashes(dt)
		for i = #state.splashes, 1, -1 do
			local s = state.splashes[i]
			s.age = s.age + dt
			local life = s.kind == 'arm' and math.max(cfg.restTime, cfg.splashTime) or cfg.splashTime
			if s.age >= life then table.remove(state.splashes, i) end
		end
	end

	--- Le tapis blesse une fois qui marche dessus, puis s'épuise.
	local function updateCarpets(dt, ctx, px, py)
		for i = #state.carpets, 1, -1 do
			local c = state.carpets[i]
			c.age = c.age + dt
			if c.age >= cfg.carpetTime then
				table.remove(state.carpets, i)
			elseif not c.spent and c.age >= cfg.carpetDelay and px and isTargetable(ctx.player) then
				local dx, dy = px - c.x, py - c.y
				if dx * dx + dy * dy <= cfg.hitRadius * cfg.hitRadius then
					c.spent = true
					-- un mur entre les deux : rien
					local ok, wall = raycast(ctx.player, c.x - c.shot.dirX, c.y - c.shot.dirY, px, py,
						c.shot.height, ctx.world)
					if ok and not wall then strike(c.shot, c.x, c.y) end
				end
			end
		end
	end

	--- Avance d'une frame de jeu. À appeler hors du rendu, une fois par frame,
	-- APRÈS la chasse. dt = 0 (pause) ne change rien.
	function api:update(dt, ctx)
		if not finite(dt) or dt <= 0 or not ctx then return end
		if state.failed and state.object then
			-- Dessin en erreur : le retrait attend d'être hors de la boucle de rendu.
			detach()
			cancelAll()
		end
		if not api:isApplied() then return end
		state.time = state.time + dt
		state.gap = math.max(0, state.gap - dt)
		updateSplashes(dt)

		local player = ctx.player
		state.player = player
		if not player then
			cancelAll()
			return
		end
		local px, py = centerOf(player)
		local canTarget = px ~= nil and isTargetable(player)
		local damageMult = tonumber(ctx.damageMult) or 1
		local seen = {}
		for _, z in ipairs(ctx.zombies or {}) do
			local npc = z.actor
			if npc and z.category == spitter.CATEGORY and not isDown(npc) then
				seen[npc] = true
				local entry = entryFor(npc)
				if canTarget and z.dormant ~= true and not z.senses then
					updateSpitter(npc, entry, dt, ctx, px, py, damageMult)
				else
					release(npc, entry)
				end
			end
		end
		-- Morts, inconscients et zombies retirés de la liste : tir annulé.
		for npc, entry in pairs(state.spitters) do
			if not seen[npc] then
				release(npc, entry)
				state.spitters[npc] = nil
			end
		end
		-- En dernier : un tir qui vient de partir quitte la bouche dès cette frame.
		updateProjectiles(dt, ctx, px, py)
		updateCarpets(dt, ctx, canTarget and px or nil, py)
	end

	--- Le bras de ce zombie : nil (les deux), 'gone' ou le stade de repousse 1..3 ; et la
	-- sorte du lancer en cours ou du dernier ('arm' ou 'bunch').
	function api:armState(npc)
		local entry = npc ~= nil and state.spitters[npc] or nil
		if not entry then return nil end
		return armState(entry), entry.kind
	end

	--- Le zombie prépare-t-il un tir ? L'appelant ne doit alors pas le relancer.
	function api:isBusy(npc)
		local entry = npc ~= nil and state.spitters[npc] or nil
		return entry ~= nil and entry.windup ~= nil
	end

	-- -----------------------------------------------------------------------
	-- Rendu (coordonnées monde)
	-- -----------------------------------------------------------------------

	local function disc(g, color, alpha, x, y, radius)
		g.setColor(color[1], color[2], color[3], 255 * alpha)
		g.circle('fill', x, y, radius, 20)
	end

	local floor, cos, sin = math.floor, math.cos, math.sin

	local function pixel(g, color, alpha, x, y)
		g.setColor(color[1], color[2], color[3], 255 * alpha)
		g.rectangle('fill', floor(x + 0.5), floor(y + 0.5), 1, 1)
	end

	-- Images de la matière (nuage en grains, tapis en relief), peintes au premier besoin ; sans
	-- love.image (essais), les formes simples restent.
	local BED = 56
	local images
	local function matter(g)
		if images == nil then
			images = false
			pcall(function()
				local api = deps.love or love
				if not (g.draw and api.image) then return end
				local beds = {}
				for variant = 1, 2 do
					beds[variant] = kit.image(api, BED, BED, function(set)
						local mid, seed = (BED - 1) / 2, variant * 131
						local function roll(a, b)
							seed = (seed * 48271 + 11) % 2147483647
							return a + seed % (b - a + 1)
						end
						local tones = kit.tones(variant)
						for i = 1, 22 do -- filaments rayonnants
							local turn = i * 2 * math.pi / 22
							for d = 8, BED / 2 - 1 do
								local wobble = turn + sin(d * 0.7 + i) * 0.14
								set(mid + cos(wobble) * d + 1, mid + sin(wobble) * d + 1, tones.deep, 170)
								set(mid + cos(wobble) * d, mid + sin(wobble) * d, tones.thread)
							end
						end
						kit.bed(set, tones, BED, BED, function(x, y)
							local turn = math.atan2(y - mid, x - mid)
							local r = BED * (0.38 + 0.05 * sin(turn * 5 + variant) + 0.03 * sin(turn * 11))
							return ((x - mid) ^ 2 + (y - mid) ^ 2) / (r * r)
						end, roll)
					end)
				end
				images = { cloud = kit.cloud(api, 32, 5, 0.34), beds = beds }
			end)
		end
		return images or nil
	end

	local function cloud(g, color, alpha, x, y, radius, turn)
		local m = matter(g)
		if not m then return disc(g, color, alpha, x, y, radius) end
		g.setColor(color[1], color[2], color[3], 255 * math.min(1, alpha * 2.2))
		g.draw(m.cloud, x, y, turn or 0, radius / 14, radius / 14, 16, 16)
	end

	--- Un chapeau de la famille fongique, au pixel du monde.
	local function cap(g, shape, x, y, alpha, variant)
		x, y = floor(x + 0.5), floor(y + 0.5)
		kit.stamp(shape, x, y, function(px, py, key)
			pixel(g, kit.color(key, variant or 1), alpha, px, py)
		end)
	end

	--- Grappe de polypores arrachée : trois chapeaux, des lambeaux, qui roulent sur eux-mêmes.
	local CLUSTER = { { 'big', 0, 0 }, { 'mid', 3.6, 0.6 }, { 'mid', 3.2, 2.5 }, { 'bud', 3.8, 4.1 },
		{ 'bud', 2.6, 5.2 } }
	local function cluster(g, x, y, turn, scale, alpha)
		local c = spitter.COLORS
		for i = 1, 5 do -- la racine déchirée
			local a, d = turn + 1.6 + (i % 3 - 1) * 0.4, (2 + i) * scale
			pixel(g, i % 2 == 0 and c.ichor or c.ichorDark, alpha, x + cos(a) * d, y + sin(a) * d)
		end
		for i = #CLUSTER, 1, -1 do
			local part = CLUSTER[i]
			local a = turn + part[3]
			cap(g, part[1], x + cos(a) * part[2] * scale, y + sin(a) * part[2] * scale, alpha)
		end
	end

	--- Le bras arraché, à plat : épaule (chair, champignons) à gauche, main à droite.
	local ARM = { { -8, 0, 'ichorDark' }, { -7, -1, 'bone' }, { -7, 1, 'ichor' }, { -6, 0, 'bone' } }
	for u = -5, 6 do
		ARM[#ARM + 1] = { u, -2, 'rim' }
		ARM[#ARM + 1] = { u, -1, 'skin' }
		ARM[#ARM + 1] = { u, 0, 'skin' }
		ARM[#ARM + 1] = { u, 1, 'rim' }
	end
	for _, finger in ipairs({ { 7, -2 }, { 8, -3 }, { 7, 0 }, { 9, 0 }, { 8, 0 }, { 7, 1 }, { 8, 2 } }) do
		ARM[#ARM + 1] = { finger[1], finger[2], 'skin' }
	end
	local function severedArm(g, x, y, turn, sprite, alpha)
		if sprite and sprite.texture and sprite.quad and g.draw then
			g.setColor(255, 255, 255, 255 * alpha)
			g.draw(sprite.texture, sprite.quad, x, y, turn, 1, 1, sprite.w / 2, sprite.h / 2)
		else
			local ca, sa = cos(turn), sin(turn)
			for _, p in ipairs(ARM) do
				pixel(g, spitter.COLORS[p[3]], alpha, x + p[1] * ca - p[2] * sa, y + p[1] * sa + p[2] * ca)
			end
		end
		-- les champignons qui le colonisaient partent avec lui
		cap(g, 'mid', x - cos(turn) * 5, y - sin(turn) * 5, alpha)
		cap(g, 'bud', x + sin(turn) * 3, y - cos(turn) * 3, alpha)
	end

	--- Annonce au-dessus de la pose (scripts/zombie_anim.lua). Bras : le sang gicle de
	-- l'épaule qu'il arrache. Grappe : elle gonfle au-dessus de sa tête, dans les spores.
	-- L'éclat final, commun, annonce que la visée est figée.
	local function drawWindup(g, entry)
		local c = spitter.COLORS
		local progress = math.max(0, math.min(1, 1 - entry.windup / entry.span))
		local locked = entry.windup <= entry.lock
		local cx, cy = entry.x - entry.dirX * cfg.mouthOffset, entry.y - entry.dirY * cfg.mouthOffset
		if entry.kind == 'bunch' then
			local x, y = cx + entry.dirX * 6, cy + entry.dirY * 6
			g.setBlendMode('add', 'alphamultiply')
			cloud(g, c.spore, 0.2 + 0.25 * progress, x, y, 7 + 9 * progress, state.time)
			g.setBlendMode('alpha', 'alphamultiply')
			if progress > 0.3 then cluster(g, x, y, state.time * 1.5, 0.4 + 0.6 * progress, 1) end
			for i = 1, 8 do -- spores aspirées vers la grappe
				local a = i * GOLDEN * 2 * math.pi + state.time
				local d = 5 + 13 * (1 - (progress * 2 + i * GOLDEN) % 1)
				pixel(g, c.spore, 0.9, x + cos(a) * d, y + sin(a) * d)
			end
		else
			local sx, sy = cx - entry.dirY * 7, cy + entry.dirX * 7 -- épaule droite
			if entry.tell and entry.tell > 1 then
				local out = math.atan2(entry.dirX, -entry.dirY)
				for i = 1, 9 do
					local t = (state.time * 2.2 + i * GOLDEN) % 1
					local a = out + ((i * GOLDEN) % 1 - 0.5) * 1.8
					disc(g, i % 3 == 0 and c.ichorLight or c.ichor, 1 - t,
						sx + cos(a) * (2 + 12 * t), sy + sin(a) * (2 + 12 * t), 1.4 * (1 - t * 0.6))
				end
			end
		end
		if locked then
			g.setBlendMode('add', 'alphamultiply')
			disc(g, c.toxin, 0.35, entry.x, entry.y, 6)
			g.setBlendMode('alpha', 'alphamultiply')
			disc(g, c.rim, 0.8, entry.x, entry.y, 2.6)
			disc(g, c.toxin, 1, entry.x, entry.y, 1.6)
		end
	end

	local function drawProjectile(g, shot)
		local c = spitter.COLORS
		local arm = shot.kind ~= 'bunch'
		-- sillage, jamais en arrière du point de départ
		for i = 9, 1, -1 do
			local back = 3 + i * 4
			if back < shot.travelled - cfg.mouthOffset then
				local sway = sin((shot.travelled - back) * 0.14 + i) * (arm and 3.5 or 2)
				local x = shot.x - shot.dirX * back - shot.dirY * sway
				local y = shot.y - shot.dirY * back + shot.dirX * sway
				local fade = 1 - i * 0.09
				if arm and i % 2 == 1 then -- sang vert
					disc(g, c.ichorDark, fade, x, y, 2.6 - i * 0.18)
					disc(g, c.ichorLight, fade, x - 0.5, y - 0.5, 1)
				else                       -- spores
					pixel(g, c.spore, fade, x, y)
					pixel(g, kit.color('pale'), fade, x + sway * 0.6, y - sway * 0.4)
					if not arm then disc(g, c.spore, fade * 0.25, x, y, 3.5) end
				end
			end
		end
		-- halo sombre puis clair : il se détache de toute scène
		g.setBlendMode('add', 'alphamultiply')
		disc(g, c.spore, 0.14, shot.x, shot.y, 14)
		g.setBlendMode('alpha', 'alphamultiply')
		disc(g, c.rim, 0.35, shot.x, shot.y, 8)
		if arm then
			severedArm(g, shot.x, shot.y, shot.travelled * cfg.armSpin, shot.sprite, 1)
		else
			cluster(g, shot.x, shot.y, shot.travelled * 0.06, 1, 1)
		end
	end

	--- Bras : gerbe verte, puis il reste là, inerte. Grappe : nuage de spores qui roule.
	local function drawSplash(g, s)
		local c = spitter.COLORS
		local p = math.max(0, math.min(1, s.age / cfg.splashTime))
		local fade, spread = 1 - p, 1 - (1 - p) * (1 - p)
		if s.kind == 'bunch' then
			for i = 1, 11 do
				local a = s.angle + i * GOLDEN * 2 * math.pi
				local d = (i == 1 and 0 or 5 + (i * GOLDEN) % 1 * 11) * spread
				local x, y = s.x + cos(a) * d, s.y + sin(a) * d
				cloud(g, i % 3 == 0 and kit.color('cap') or c.spore, 0.42 * fade, x, y, 4 + 6 * spread, i)
			end
			for i = 1, 14 do
				local a = s.angle - i * GOLDEN * 2 * math.pi
				local d = (8 + (i * GOLDEN) % 1 * 18) * spread
				pixel(g, kit.color(i % 2 == 0 and 'pale' or 'cap'), fade, s.x + cos(a) * d, s.y + sin(a) * d)
			end
			return
		end
		local rest = math.max(0, math.min(1, (cfg.restTime - s.age) / 0.6))
		severedArm(g, s.x, s.y, (s.spin or 0) * cfg.armSpin, s.sprite, rest)
		if p >= 1 then return end
		for i = 1, 9 do
			local a = s.angle + i * 2 * math.pi / 9
			local reach = (7 + (i * GOLDEN) % 1 * 13) * spread
			disc(g, i % 3 == 0 and c.ichorLight or c.ichor, fade,
				s.x + cos(a) * reach, s.y + sin(a) * reach, 2.6 * (1 - 0.6 * p))
			pixel(g, c.spore, fade, s.x + cos(a + 0.3) * reach * 1.3, s.y + sin(a + 0.3) * reach * 1.3)
		end
	end

	--- Tapis fongique : mycélium et chapeaux dans le rayon qui blesse, cerné d'un liseré
	-- toxique qui bat. Liseré éteint : il a déjà blessé, ou il se fane.
	local function drawCarpet(g, carpet)
		local c = spitter.COLORS
		local r = cfg.hitRadius
		local grow = math.min(1, carpet.age / math.max(0.01, cfg.carpetDelay))
		local fade = math.min(1, (cfg.carpetTime - carpet.age) / 0.5)
		if fade <= 0 then return end
		local variant = carpet.spent and 2 or 1
		local m = matter(g)
		if m then
			local s = r * grow / (BED * 0.43)
			g.setColor(255, 255, 255, 255 * fade)
			g.draw(m.beds[variant], carpet.x, carpet.y, 0, s, s, BED / 2, BED / 2)
		else
			disc(g, c.rim, 0.45 * fade, carpet.x, carpet.y, r * grow)
			disc(g, kit.color('shadow'), 0.55 * fade, carpet.x, carpet.y, r * grow * 0.8)
			for i = 1, 16 do -- filaments
				local a = i * 2 * math.pi / 16
				for d = 2, floor(r * grow), 2 do
					local wobble = a + sin(d * 0.7 + i) * 0.14
					pixel(g, kit.color('thread', variant), fade, carpet.x + cos(wobble) * d,
						carpet.y + sin(wobble) * d)
				end
			end
			for i = 1, 11 do
				local a, d = i * GOLDEN * 2 * math.pi, math.sqrt((i - 0.5) / 11) * (r - 3) * grow
				cap(g, i % 4 == 1 and 'mid' or 'bud', carpet.x + cos(a) * d, carpet.y + sin(a) * d,
					fade, variant)
			end
		end
		if not carpet.spent then
			local beat = 0.6 + 0.4 * sin(state.time * 9)
			g.setBlendMode('add', 'alphamultiply')
			disc(g, c.toxin, 0.07 * fade * beat, carpet.x, carpet.y, r * grow)
			g.setBlendMode('alpha', 'alphamultiply')
			for i = 1, 64 do -- liseré en tirets, deux pixels d'épaisseur
				local a = i * 2 * math.pi / 64 + state.time * 0.6
				if i % 8 < 5 then
					for d = 0, 1 do
						pixel(g, c.toxin, fade * (0.55 + 0.45 * beat), carpet.x + cos(a) * (r * grow - d),
							carpet.y + sin(a) * (r * grow - d))
					end
				end
			end
			for i = 1, 6 do -- spores qui montent
				local t = (state.time * 0.8 + i * GOLDEN) % 1
				local a = i * GOLDEN * 2 * math.pi
				pixel(g, c.spore, fade * (1 - t), carpet.x + cos(a) * r * 0.6,
					carpet.y + sin(a) * r * 0.6 - 9 * t)
			end
		end
	end

	--- Dans le noir : la visée figée, le projectile et le liseré d'un tapis qui blesse.
	local function drawSignals(g, part)
		if part ~= 'ground' then world_layer.emissive(g, function(pen)
			for _, entry in pairs(state.spitters) do
				if entry.windup and entry.windup <= entry.lock then pen.circle('fill', entry.x, entry.y, 2, 12) end
			end
			for _, shot in ipairs(state.projectiles) do pen.circle('fill', shot.x, shot.y, 4, 14) end
		end) end
		if part ~= 'air' then world_layer.emissive(g, function(pen)
			for _, carpet in ipairs(state.carpets) do
				if not carpet.spent and carpet.age < cfg.carpetTime then
					local r = cfg.hitRadius * math.min(1, carpet.age / math.max(0.01, cfg.carpetDelay))
					for i = 1, 64 do
						local a = i * 2 * math.pi / 64 + state.time * 0.6
						if i % 8 < 5 then
							pen.rectangle('fill', floor(carpet.x + cos(a) * r + 0.5), floor(carpet.y + sin(a) * r + 0.5), 1, 1)
						end
					end
				end
			end
		end, true) end
	end

	--- Dessin d'une image, appelé par priorityRenderer. Ne modifie jamais la
	-- liste de rendu : une erreur désactive le dessin, update() fera le retrait.
	--- part : 'ground' (tapis, bras retombés), 'air' (visée, tirs, nuages), nil : tout.
	function api:drawFrame(part)
		if not state.applied or state.failed then return false end
		if #state.projectiles == 0 and #state.splashes == 0 and #state.carpets == 0
			and next(state.spitters) == nil then return false end
		local g = (deps.love or love).graphics
		local shader, blend, alphaMode = nil, 'alpha', 'alphamultiply'
		local ok, err = pcall(function()
			if g.getShader then shader = g.getShader() end
			if g.getBlendMode then blend, alphaMode = g.getBlendMode() end
			g.setShader()
			g.setBlendMode('alpha', 'alphamultiply')
			if part ~= 'air' then
				for _, carpet in ipairs(state.carpets) do drawCarpet(g, carpet) end
			end
			for _, s in ipairs(state.splashes) do
				if not part or (s.kind == 'bunch') == (part == 'air') then drawSplash(g, s) end
			end
			if part ~= 'ground' then
				for _, entry in pairs(state.spitters) do
					if entry.windup then drawWindup(g, entry) end
				end
				for _, shot in ipairs(state.projectiles) do drawProjectile(g, shot) end
			end
			drawSignals(g, part)
		end)
		-- Blanc opaque : état posé par priorityRenderer:draw avant ses objets.
		-- getColor est inutilisable ici : il rend 0-1 alors que setColor lit 0-255
		-- (engine/extralove src 62).
		pcall(g.setColor, 255, 255, 255, 255)
		pcall(g.setBlendMode, blend, alphaMode)
		if shader then pcall(g.setShader, shader) else pcall(g.setShader) end
		if not ok then
			state.failed = true
			report('dessin impossible, lancers désactivés : ' .. tostring(err))
			return false
		end
		return true
	end

	-- -----------------------------------------------------------------------
	-- Cycle de vie
	-- -----------------------------------------------------------------------

	--- Enregistre le rendu. false si priorityRenderer manque ou après une erreur
	-- de dessin (jusqu'au prochain restore()). Idempotent.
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
			or spitter.BASE_PRIORITY
		local ok, objects = pcall(world_layer.attach, renderer, {
			{ base + spitter.PRIORITY_OFFSET, 'air' }, { world_layer.GROUND, 'ground' } },
			function(part) api:drawFrame(part) end)
		local err = objects
		if not ok then
			report('priorityRenderer:add a échoué : ' .. tostring(err))
			return false
		end
		state.renderer, state.objects, state.object, state.applied = renderer, objects, objects[1], true
		return true
	end

	--- Oublie tirs, éclaboussures et zombies ; le rendu reste enregistré.
	function api:reset()
		cancelAll()
		state.spitters = {}
		state.time, state.gap, state.seq = 0, 0, 0
		state.totalSpits, state.totalHits = 0, 0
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
function spitter.get(cfg, deps)
	if not default then
		default = spitter.new(cfg, deps)
	elseif cfg or deps then
		default:configure(cfg, deps)
	end
	return default
end

return spitter
