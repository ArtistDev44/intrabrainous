-- DEAD SIGNAL — zombie « hurleur » : il n'attaque pas, il appelle les autres.
--
-- Quand il voit le joueur (vue dégagée), il s'arrête, inspire pendant windup
-- secondes (cercles qui se referment sur sa bouche, corps qui gonfle, plainte
-- qui monte), puis hurle. Le cri est un BRUIT du jeu, émis à sa position : les
-- zombies qui l'entendent viennent voir là, ils n'apprennent pas où est le
-- joueur. Il recharge ensuite et garde ses distances.
--
-- CE QUI L'EMPÊCHE DE CRIER, pendant la préparation :
--   mort ou assommé                 -> cri annulé
--   étranglé, égorgé, à terre, en feu, étourdi (deps.isDisabled) -> cri annulé,
--                                      nouvel essai après interruptDelay
--
-- Module AUTONOME : l'appelant fournit zombies, joueur et callbacks ; ce module
-- ne lit ni config.lua ni controller.lua.
--
-- INTERFACE
--   screamer.new(cfg, deps) / screamer.get(cfg, deps) (singleton)
--   api:apply() / restore() / isApplied()   enregistrement du rendu (facultatif :
--                             sans lui, le son et le gonflement préviennent encore)
--   api:update(dt, ctx)       ctx = { zombies, player, world }
--   api:isBusy(actor)         il prépare, hurle ou garde ses distances
--   api:isEmitting(actor)     vrai pendant l'émission du bruit : le filtre
--                             d'audition du contrôleur laisse passer ce cri-là
--   api:reset() / configure(cfg, callbacks) / getState()
--   deps.isDisabled(actor) -> bool, deps.swell(actor, facteur)
--   deps.onInhale(x, y, actor), deps.onScream(x, y, actor)
--   deps.onStop(actor)        préparation ou cri interrompu : couper le son
--
-- API MOTEUR, prouvées par désassemblage (_reference/api_dump/game) :
--   BRUIT  noise:emit(x, y, rayon, émetteur, type, portée_mini) (noise src 283) :
--     * les auditeurs sont cherchés à rayon * noise.rayRadiusMultiplier (0,5 ;
--       pc 66-78) : la distance d'audition réelle est donc la MOITIÉ du rayon ;
--     * portée_mini (6e argument, pc 55-60) remplace SOUND_TYPE_MIN_TRAVEL[type] :
--       part de cette distance franchie malgré les murs ;
--     * l'émetteur est exclu (firstPassCallback src 226) et doit répondre à
--       canEmitNoise (entity src 253), setNoise, setRealNoise, getVirtualHeight
--       et getFixture : tout acteur convient ;
--     * seul un émetteur PLAYER est modifié par la difficulté et l'ambiance.
--   RÉACTION  type PERSON (8) : idle.onHearSound (src 2264) passe par
--     goToSuspicion puis suspicion.onHearSound (src 165) ; alert (src 541) et
--     look_around (src 393) vont à la position du bruit. Le type n'est ni
--     GUNFIRE, ni MELEE, ni DOORBASH : aucune des réactions en chaîne de ces
--     trois bruits (dépassement de pile corrigé dans horde_ai) n'est possible.
--     OBJECTS serait ignoré quand l'émetteur n'est pas un ennemi (idle pc 78-94).
--   IMMOBILISER, ORIENTER, RAYCAST, RENDU : mêmes appels que scripts/spitter.lua,
--     où ils sont justifiés.
local screamer = {}

local log = require('scripts/log')
local world_layer = require('scripts/world_layer')

screamer.CATEGORY = 'screamer'
screamer.BASE_PRIORITY = 1000000
screamer.DEPTH = require('scripts/world_layer').GROUND -- ses ondes courent au sol

screamer.DEFAULTS = {
	viewRange = 420,         -- px : distance maximale pour se mettre à crier
	windup = 1.0,            -- s de préparation, à l'arrêt
	screamTime = 1.6,        -- s : durée du cri, toujours à l'arrêt
	cooldown = 14,           -- s entre la fin d'un cri et la préparation suivante
	cooldownSpread = 3,      -- s : décalage propre à chaque hurleur
	firstDelay = 0.6,        -- s avant le premier cri
	interruptDelay = 3,      -- s avant de réessayer après une interruption
	minGap = 4,              -- s entre deux préparations, tous hurleurs
	noiseRange = 700,        -- px : distance à laquelle le cri est entendu
	wallTravel = 0.6,        -- part de cette distance franchie malgré les murs
	standoff = 170,          -- px : en vue, il n'approche pas davantage
	retreat = 0,             -- px : en deçà il ne tient pas sa place, il s'éloigne
	standoffLeave = 1.35,    -- il repart au-delà de standoff x cette valeur
	losRetry = 0.2,          -- s entre deux tests de vue (coût des raycasts)
	swell = 0.16,            -- gonflement du corps pendant l'inspiration
	drawRadius = 52,         -- px : taille des ondes dessinées, près de lui seulement
}

-- Couleurs 0-255, dessinées après la vision nocturne. Rose pâle et rouge : ni
-- l'acide du cracheur (vert-jaune), ni la mèche de l'explosif (orange).
screamer.COLORS = {
	wave = { 255, 206, 220 },
	throat = { 236, 58, 96 },
}

-- Saisies silencieuses, si l'appelant ne fournit pas isDisabled.
local HELD_STATES = { 'goon_subdued', 'goon_receive_throat_cut', 'goon_choked' }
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

local function isHeld(npc)
	local map, current = npc.stateMap, npc.state
	if type(map) ~= 'table' or current == nil then return false end
	for _, id in ipairs(HELD_STATES) do
		if map[id] == current then return true end
	end
	return false
end

--- Crée une instance indépendante (deps injectables pour les tests).
function screamer.new(cfg, deps)
	deps = merge({}, deps)
	cfg = merge(merge({}, screamer.DEFAULTS), cfg)

	local state = {
		applied = false, failed = false, renderer = nil, object = nil,
		time = 0, gap = 0, seq = 0,
		-- [acteur] = { cooldown, offset, windup | scream, holding, look, sees, x, y }
		entries = {},
		emitting = nil,     -- hurleur dont le bruit est en cours d'émission
		totalInhales = 0, totalScreams = 0, totalStopped = 0, lastError = nil,
	}
	local api = {}

	local function report(msg)
		if msg == state.lastError then return end
		state.lastError = msg
		pcall(deps.log or log.write, '[DS] hurleur : ' .. tostring(msg))
	end

	local function notify(name, ...)
		if type(deps[name]) ~= 'function' then return end
		local ok, err = pcall(deps[name], ...)
		if not ok then report(name .. ' a échoué : ' .. tostring(err)) end
	end

	local function detach()
		if state.object then
			pcall(state.renderer.remove, state.renderer, state.object)
		end
		state.object, state.renderer, state.applied = nil, nil, false
	end

	local function inCutscene()
		local cutsceneAPI = deps.cutscene or cutscene
		return try(cutsceneAPI and cutsceneAPI.state, 'getCutscene') and true or false
	end

	local function isDisabled(npc)
		if deps.isDisabled then
			local ok, disabled = pcall(deps.isDisabled, npc)
			if ok then return disabled == true end
			report('isDisabled a échoué : ' .. tostring(disabled))
		end
		return isHeld(npc)
	end

	local function setSwell(npc, factor)
		if deps.swell then pcall(deps.swell, npc, factor) end
	end

	-- -----------------------------------------------------------------------
	-- Vue et bruit
	-- -----------------------------------------------------------------------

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

	local function emitNoise(npc, x, y)
		local noiseAPI = deps.noise or noise
		state.emitting = npc
		local ok, err = pcall(function()
			noiseAPI:emit(x, y, cfg.noiseRange / (tonumber(noiseAPI.rayRadiusMultiplier) or 0.5),
				npc, noiseAPI.SOUND_TYPES.PERSON, cfg.wallTravel)
		end)
		state.emitting = nil
		if not ok then report('bruit refusé : ' .. tostring(err)) end
	end

	-- -----------------------------------------------------------------------
	-- Préparation, cri et distance
	-- -----------------------------------------------------------------------

	local function entryFor(npc)
		local entry = state.entries[npc]
		if not entry then
			state.seq = state.seq + 1
			entry = {
				offset = (state.seq * GOLDEN) % 1 * cfg.cooldownSpread,
				cooldown = cfg.firstDelay, look = 0,
			}
			state.entries[npc] = entry
		end
		return entry
	end

	--- Arrête tout et rend au zombie sa taille et sa course.
	local function release(npc, entry)
		local calling = entry.windup ~= nil or entry.scream ~= nil
		if not calling and not entry.holding then return end
		if calling then
			setSwell(npc, 1)
			state.totalStopped = state.totalStopped + 1
			notify('onStop', npc)
		end
		entry.windup, entry.scream, entry.holding = nil, nil, nil
		if not isDown(npc) then try(npc, 'setPathUseDelay', 0) end
	end

	--- Arrêt et regard vers le joueur. Le délai s'éteint seul après 0,3 s : ce
	-- module en panne ne laisse jamais un zombie figé.
	local function stand(npc, entry, px, py)
		try(npc, 'setPathUseDelay', 0.3)
		if not px then return end
		local dy, dx = py - entry.y, px - entry.x
		try(npc, 'setTargetViewAngleOverride', math.directiontodeg
			and math.directiontodeg(dy, dx) or math.deg(math.atan2(dy, dx)) % 360)
	end

	local function inhaleProgress(entry)
		return math.max(0, math.min(1, 1 - entry.windup / cfg.windup))
	end

	--- Avance la préparation puis le cri. Une seule émission de bruit par cri.
	local function advance(npc, entry, dt)
		if entry.windup then
			entry.windup = entry.windup - dt
			local progress = inhaleProgress(entry)
			setSwell(npc, 1 + cfg.swell * progress)
			if entry.windup > 0 then return end
			entry.windup, entry.scream = nil, 0
			state.totalScreams = state.totalScreams + 1
			notify('onScream', entry.x, entry.y, npc)
			emitNoise(npc, entry.x, entry.y)
			return
		end
		entry.scream = entry.scream + dt
		if entry.scream >= cfg.screamTime then
			entry.scream, entry.holding = nil, true
			entry.cooldown = cfg.cooldown + entry.offset
			setSwell(npc, 1)
		else
			setSwell(npc, 1 + 0.04 * math.sin(state.time * 70))
		end
	end

	--- Voit-il le joueur ? Relu toutes les losRetry secondes, à portée seulement.
	local function look(z, npc, entry, dt, ctx, px, py, d2)
		local reach = math.max(cfg.viewRange, cfg.standoff * cfg.standoffLeave)
		if d2 > reach * reach or (z.tracks and not z.sees) then
			entry.sees, entry.look = false, 0
			return
		end
		entry.look = entry.look - dt
		if entry.look > 0 then return end
		entry.look = cfg.losRetry
		entry.sees = clearLine(ctx.player, entry.x, entry.y, px, py,
			try(npc, 'getVirtualHeight') or 0, ctx.world) == true
	end

	local function updateScreamer(z, npc, entry, dt, ctx, px, py)
		local x, y = centerOf(npc)
		if not x then return release(npc, entry) end
		entry.x, entry.y = x, y
		if isDisabled(npc) then
			release(npc, entry)
			entry.cooldown = math.max(entry.cooldown, cfg.interruptDelay)
			return
		end
		if entry.windup or entry.scream then
			advance(npc, entry, dt)
			return stand(npc, entry, px, py)
		end
		entry.cooldown = math.max(0, entry.cooldown - dt)
		if not px or z.dormant == true or z.senses then return release(npc, entry) end
		local dx, dy = px - x, py - y
		local d2 = dx * dx + dy * dy
		look(z, npc, entry, dt, ctx, px, py, d2)
		if not entry.sees then return release(npc, entry) end
		-- Délai déjà posé par le moteur : il ouvre une porte.
		local opening = not entry.holding and (tonumber(npc.pathUseDelay) or 0) > 0
		if entry.cooldown <= 0 and state.gap <= 0 and not opening
			and d2 <= cfg.viewRange * cfg.viewRange then
			entry.windup, entry.holding = cfg.windup, nil
			state.gap = cfg.minGap
			state.totalInhales = state.totalInhales + 1
			notify('onInhale', x, y, npc)
			return stand(npc, entry, px, py)
		end
		-- on vient sur lui : il ne reste pas planté (species.lua l'éloigne)
		if cfg.retreat and d2 < cfg.retreat * cfg.retreat then return release(npc, entry) end
		local limit = entry.holding and cfg.standoff * cfg.standoffLeave or cfg.standoff
		if d2 > limit * limit or opening then return release(npc, entry) end
		entry.holding = true
		stand(npc, entry, px, py)
	end

	--- Avance d'une frame de jeu. dt = 0 (pause) ne change rien ; une cinématique
	-- suspend tout.
	function api:update(dt, ctx)
		if not finite(dt) or dt <= 0 or not ctx then return end
		if state.failed and state.object then detach() end
		local player = ctx.player
		if not player or inCutscene() then return end
		state.time = state.time + dt
		state.gap = math.max(0, state.gap - dt)
		local px, py = centerOf(player)
		if isDown(player)
			or try(try(player, 'getState'), 'getPreventFireAOE') == true then
			px, py = nil, nil       -- mort ou en conduit : aucun nouveau cri
		end
		local listed = {}
		for _, z in ipairs(ctx.zombies or {}) do
			local npc = z.actor
			if npc and z.category == screamer.CATEGORY and not isDown(npc) then
				listed[npc] = true
				updateScreamer(z, npc, entryFor(npc), dt, ctx, px, py)
			end
		end
		-- Morts, assommés et zombies retirés de la liste : cri annulé.
		for npc, entry in pairs(state.entries) do
			if not listed[npc] then
				release(npc, entry)
				state.entries[npc] = nil
			end
		end
	end

	--- Il prépare, hurle ou garde ses distances : ni redirigé, ni placé dans
	-- l'encerclement, ni considéré comme bloqué.
	function api:isBusy(npc)
		local entry = npc ~= nil and state.entries[npc] or nil
		return entry ~= nil
			and (entry.windup ~= nil or entry.scream ~= nil or entry.holding == true)
	end

	function api:isEmitting(npc)
		return npc ~= nil and state.emitting == npc
	end

	-- -----------------------------------------------------------------------
	-- Rendu (coordonnées monde)
	-- -----------------------------------------------------------------------

	local function ring(g, color, alpha, x, y, radius, width)
		if alpha <= 0 or radius < 2 then return end
		g.setColor(color[1], color[2], color[3], 255 * alpha)
		g.setLineWidth(width)
		g.circle('line', x, y, radius, 40)
	end

	--- Inspiration : un petit cercle se resserre sur sa gorge. Discret : le corps fait le reste.
	local function drawInhale(g, entry)
		local c, p = screamer.COLORS, inhaleProgress(entry)
		ring(g, c.throat, 0.25 + 0.35 * p, entry.x, entry.y, 24 - 11 * p, 1)
	end

	--- Cri : deux ondes fines partent de lui et s'effacent tout près.
	local function drawScream(g, entry)
		local c = screamer.COLORS
		local fade = 1 - entry.scream / cfg.screamTime
		for i = 0, 1 do
			local t = (entry.scream * 1.9 + i / 2) % 1
			-- une onde ne part jamais avant le début du cri
			if entry.scream * 1.9 >= t then
				ring(g, c.wave, 0.32 * (1 - t) * fade, entry.x, entry.y, 14 + (cfg.drawRadius - 14) * t, 1)
			end
		end
	end

	--- Dessin d'une image, appelé par priorityRenderer. Ne modifie jamais la
	-- liste de rendu : une erreur désactive le dessin, update() fera le retrait.
	function api:drawFrame()
		if not state.applied or state.failed then return false end
		local g, drawn = (deps.love or love).graphics, false
		local shader, blend, alphaMode, width = nil, 'alpha', 'alphamultiply', 1
		local ok, err = pcall(function()
			for _, entry in pairs(state.entries) do
				if entry.windup or entry.scream then
					if not drawn then
						drawn = true
						if g.getShader then shader = g.getShader() end
						if g.getBlendMode then blend, alphaMode = g.getBlendMode() end
						if g.getLineWidth then width = g.getLineWidth() end
						g.setShader()
						g.setBlendMode('alpha', 'alphamultiply')
					end
					if entry.windup then drawInhale(g, entry) else drawScream(g, entry) end
					world_layer.emissive(g, function(pen)
						if entry.windup then drawInhale(pen, entry) else drawScream(pen, entry) end
					end, true)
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

	--- Enregistre le rendu. Idempotent.
	function api:apply()
		if state.failed then return false end
		if state.applied then return true end
		local renderer = deps.priorityRenderer or priorityRenderer
		if not (renderer and renderer.add and renderer.remove) then
			report('priorityRenderer absent')
			return false
		end
		local object = { draw = function() api:drawFrame() end }
		local ok, err = pcall(renderer.add, renderer, object, screamer.DEPTH)
		if not ok then
			report('priorityRenderer:add a échoué : ' .. tostring(err))
			return false
		end
		state.renderer, state.object, state.applied = renderer, object, true
		return true
	end

	--- Interrompt les cris et oublie les zombies ; le rendu reste enregistré.
	function api:reset()
		for npc, entry in pairs(state.entries) do release(npc, entry) end
		state.entries, state.emitting = {}, nil
		state.time, state.gap, state.seq = 0, 0, 0
		state.totalInhales, state.totalScreams, state.totalStopped = 0, 0, 0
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
function screamer.get(cfg, deps)
	if not default then
		default = screamer.new(cfg, deps)
	elseif cfg or deps then
		default:configure(cfg, deps)
	end
	return default
end

return screamer
