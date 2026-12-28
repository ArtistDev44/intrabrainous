-- DEAD SIGNAL — zombie « cracheur » : crachat d'acide à distance.
--
-- Un cracheur qui voit le joueur s'arrête, prépare son tir (goutte lumineuse
-- qui grossit à sa bouche), crache vers l'endroit visé puis reprend sa course.
-- Le projectile est lent, va tout droit et s'écrase sur les murs.
--
-- Module AUTONOME : l'appelant fournit la liste des zombies et le joueur, ce
-- module ne lit ni config.lua ni controller.lua.
--
-- INTERFACE
--   spitter.new(cfg, deps) / spitter.get(cfg, deps) (singleton)
--   api:apply() / restore() / isApplied()   enregistrement du rendu
--   api:update(dt, ctx)                      ctx = { zombies, player, world, damageMult }
--   api:isBusy(actor)                        true pendant la préparation du tir
--   api:reset() / configure(cfg, callbacks) / getState()
--   deps.onSpit(x, y, actor), deps.onHit(x, y, actor, degats),
--   deps.onSplash(x, y, raison) avec raison = 'player' | 'wall' | 'range'
-- Tant que apply() n'a pas réussi, aucun cracheur ne tire : une attaque dont le
-- signal visuel ne peut pas être dessiné serait impossible à esquiver.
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
--     camera:unset() => coordonnées MONDE. Le tampon principal est affiché à la
--     priorité game.MAIN_FRAMEBUFFER_PRIORITY (1000000 ; render, dump 28), après
--     exposition et vision nocturne. Le crachat est dessiné juste APRÈS (+0.2,
--     balles vanilla : +0.1) : il garde sa couleur acide sous vision nocturne et
--     reste sous les nuages (+8) et le noir (+9). priorityRenderer:draw parcourt une borne FIGÉE (src 66) :
--     ne jamais ajouter ni retirer d'objet pendant un dessin.
local config = require('scripts/config')
local spitter = {}

local log = require('scripts/log')

spitter.CATEGORY = 'spitter'
spitter.BASE_PRIORITY = 1000000   -- si game.MAIN_FRAMEBUFFER_PRIORITY est illisible
spitter.PRIORITY_OFFSET = 0.2

spitter.DEFAULTS = {
	-- déclenchement
	minRange = 60,           -- px : plus près, le zombie griffe (portée 33 à 42)
	maxRange = 320,          -- px : distance maximale pour commencer un tir
	losRetry = 0.2,          -- s entre deux tests de vue ratés (coût des raycasts)
	-- rythme
	windup = 0.6,            -- s de préparation visible, zombie arrêté
	aimLock = 0.15,          -- s avant le tir : la visée ne suit plus le joueur
	cooldown = 2.6,          -- s entre deux tirs d'un même zombie
	cooldownSpread = 0.7,    -- s : décalage propre à chaque zombie, de 0 à cette valeur
	firstDelay = 0.5,        -- s avant le premier tir (décalage en plus)
	minGap = 0.25,           -- s entre deux débuts de préparation, tous zombies
	-- projectile
	speed = 260,             -- px/s : assez lent pour être esquivé
	maxFlight = 420,         -- px parcourus avant de retomber
	hitRadius = 16,          -- px : rayon du corps du joueur (hitboxW = 32)
	mouthOffset = 13,        -- px entre le centre du zombie et sa bouche
	maxProjectiles = 12,     -- tirs en vol + en préparation
	damagePercent = 0.10,    -- part de la santé MAX du joueur
	-- éclaboussure
	splashTime = 0.45,       -- s
	maxSplashes = 16,
}

-- Couleurs 0-255, dessinées après la vision nocturne : la goutte se détache de la
-- scène verte par son cœur presque blanc, son contour noir et sa pulsation.
spitter.COLORS = {
	core = { 250, 255, 205 },
	body = { 176, 232, 40 },
	halo = { 120, 200, 30 },
	rim = { 10, 18, 4 },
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

--- Dégâts d'un crachat : fraction de la santé max x multiplicateurs, au moins 1.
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
		projectiles = {}, splashes = {},
		totalSpits = 0, totalHits = 0, lastError = nil,
	}
	local api = {}

	local function report(msg)
		if msg == state.lastError then return end
		state.lastError = msg
		pcall(deps.log or log.write, '[DS] cracheur : ' .. tostring(msg))
	end

	local function notify(name, ...)
		if type(deps[name]) ~= 'function' then return end
		local ok, err = pcall(deps[name], ...)
		if not ok then report(name .. ' a échoué : ' .. tostring(err)) end
	end

	--- Retire l'objet de rendu (sans effet s'il est absent). Jamais pendant un dessin.
	local function detach()
		if state.object then
			pcall(state.renderer.remove, state.renderer, state.object)
		end
		state.object, state.renderer, state.applied = nil, nil, false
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
		entry.windup = nil
		if not isDown(npc) then try(npc, 'setPathUseDelay', 0) end
	end

	local function cancelAll()
		for npc, entry in pairs(state.spitters) do release(npc, entry) end
		state.projectiles, state.splashes = {}, {}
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

	--- Arrêt, regard vers la cible et position de la goutte à la bouche.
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
		entry.windup, entry.height = cfg.windup, height
		state.gap = cfg.minGap
		aimAt(entry, x, y, px, py)
		hold(npc, entry, x, y)
	end

	local function fire(npc, entry, x, y, damageMult)
		release(npc, entry)
		entry.cooldown = cfg.cooldown + entry.offset
		-- Départ au centre du zombie : le premier raycast couvre aussi le trajet
		-- jusqu'à la bouche, un tir collé à un mur ne le traverse pas.
		state.projectiles[#state.projectiles + 1] = {
			actor = npc, x = x, y = y, startX = x, startY = y,
			dirX = entry.dirX, dirY = entry.dirY, height = entry.height,
			travelled = 0, lead = cfg.mouthOffset, damageMult = damageMult,
		}
		state.totalSpits = state.totalSpits + 1
		notify('onSpit', entry.x, entry.y, npc)
	end

	local function updateSpitter(npc, entry, dt, ctx, px, py, damageMult)
		local x, y = centerOf(npc)
		if not x then return release(npc, entry) end
		if not entry.windup then
			entry.cooldown = math.max(0, entry.cooldown - dt)
			if entry.cooldown <= 0 then tryStart(npc, entry, x, y, px, py, ctx) end
			return
		end
		entry.windup = entry.windup - dt
		if entry.windup > cfg.aimLock then aimAt(entry, x, y, px, py) end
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
		}
		notify('onSplash', x, y, reason)
	end

	--- Avance un projectile. Retourne false quand il doit disparaître.
	local function advance(shot, dt, ctx, px, py)
		local distance = math.min(cfg.speed * dt + shot.lead, cfg.maxFlight - shot.travelled)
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
			local damage = hurt(ctx.player, shot)
			if damage > 0 then
				state.totalHits = state.totalHits + 1
				notify('onHit', hitX, hitY, shot.actor, damage)
			end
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
			if s.age >= cfg.splashTime then table.remove(state.splashes, i) end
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

	--- Goutte : halo additif, contour sombre, corps acide et cœur très clair.
	local function drawDrop(g, x, y, radius, glow)
		local c = spitter.COLORS
		g.setBlendMode('add', 'alphamultiply')
		disc(g, c.halo, 0.16 * glow, x, y, radius * 3.4)
		disc(g, c.halo, 0.30 * glow, x, y, radius * 2.1)
		g.setBlendMode('alpha', 'alphamultiply')
		disc(g, c.rim, 0.85, x, y, radius + 1.2)
		disc(g, c.body, 1, x, y, radius)
		disc(g, c.core, 1, x, y, radius * 0.55)
	end

	local function drawWindup(g, entry)
		local progress = math.max(0, math.min(1, 1 - entry.windup / cfg.windup))
		-- La pulsation s'accélère ; l'éclat final annonce que la visée est figée.
		local pulse = 1 + 0.14 * math.sin(progress * progress * 40)
		local locked = entry.windup <= cfg.aimLock
		drawDrop(g, entry.x, entry.y, (1.5 + 5.5 * progress) * pulse,
			locked and 1.8 or 0.4 + 0.8 * progress)
	end

	local function drawProjectile(g, shot)
		local c = spitter.COLORS
		-- Traîne de gouttelettes, jamais en arrière de la bouche.
		for i = 4, 1, -1 do
			local back = 4 + i * 5
			if back < shot.travelled - cfg.mouthOffset then
				local sway = math.sin(state.time * 22 + i * 1.7) * 1.6
				disc(g, c.body, 0.75 - i * 0.14,
					shot.x - shot.dirX * back - shot.dirY * sway,
					shot.y - shot.dirY * back + shot.dirX * sway, 4.2 - i * 0.7)
			end
		end
		drawDrop(g, shot.x, shot.y, 5.5 + 0.7 * math.sin(state.time * 26), 1.2)
	end

	local function drawSplash(g, s)
		local c = spitter.COLORS
		local p = math.max(0, math.min(1, s.age / cfg.splashTime))
		local fade, spread = 1 - p, 1 - (1 - p) * (1 - p)
		g.setBlendMode('add', 'alphamultiply')
		disc(g, c.halo, 0.45 * fade, s.x, s.y, 10 + 16 * spread)
		g.setBlendMode('alpha', 'alphamultiply')
		disc(g, c.body, 0.8 * fade, s.x, s.y, 7 * (1 - 0.4 * p))
		for i = 1, 7 do
			local angle = s.angle + i * 2 * math.pi / 7
			local reach = (10 + (i * GOLDEN) % 1 * 14) * spread
			disc(g, i % 2 == 0 and c.core or c.body, fade,
				s.x + math.cos(angle) * reach, s.y + math.sin(angle) * reach,
				2.6 * (1 - 0.6 * p))
		end
	end

	--- Dessin d'une image, appelé par priorityRenderer. Ne modifie jamais la
	-- liste de rendu : une erreur désactive le dessin, update() fera le retrait.
	function api:drawFrame()
		if not state.applied or state.failed then return false end
		if #state.projectiles == 0 and #state.splashes == 0
			and next(state.spitters) == nil then return false end
		local g = (deps.love or love).graphics
		local shader, blend, alphaMode = nil, 'alpha', 'alphamultiply'
		local ok, err = pcall(function()
			if g.getShader then shader = g.getShader() end
			if g.getBlendMode then blend, alphaMode = g.getBlendMode() end
			g.setShader()
			g.setBlendMode('alpha', 'alphamultiply')
			for _, s in ipairs(state.splashes) do drawSplash(g, s) end
			for _, entry in pairs(state.spitters) do
				if entry.windup then drawWindup(g, entry) end
			end
			for _, shot in ipairs(state.projectiles) do drawProjectile(g, shot) end
		end)
		-- Blanc opaque : état posé par priorityRenderer:draw avant ses objets.
		-- getColor est inutilisable ici : il rend 0-1 alors que setColor lit 0-255
		-- (engine/extralove src 62).
		pcall(g.setColor, 255, 255, 255, 255)
		pcall(g.setBlendMode, blend, alphaMode)
		if shader then pcall(g.setShader, shader) else pcall(g.setShader) end
		if not ok then
			state.failed = true
			report('dessin impossible, crachats désactivés : ' .. tostring(err))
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
		local object = { draw = function() api:drawFrame() end }
		local gameAPI = deps.game or game
		local base = gameAPI and tonumber(gameAPI.MAIN_FRAMEBUFFER_PRIORITY)
			or spitter.BASE_PRIORITY
		local ok, err = pcall(renderer.add, renderer, object, base + spitter.PRIORITY_OFFSET)
		if not ok then
			report('priorityRenderer:add a échoué : ' .. tostring(err))
			return false
		end
		state.renderer, state.object, state.applied = renderer, object, true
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
