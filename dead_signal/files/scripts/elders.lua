-- DEAD SIGNAL — les vieux infectés (mode zombie). Très colonisés et presque aveugles, ils
-- chassent au bruit : course, tirs, portes enfoncées. Immobile ou accroupi en silence, le
-- joueur n'existe pas pour eux tant qu'ils ne le touchent pas. Ils tâtonnent et s'arrêtent
-- pour écouter. Rien ne les nomme à l'écran : un grand chapeau (planche ds_zombie_elder,
-- scripts/zombie_painter.lua) et une voix à eux (tools/generate_elder_audio.py).
-- Réglages : config.elders ; le joueur peut couper (Options, « chassent au bruit »).
--
-- COMMENT. Ce sont des zombies classiques (mêmes vie, dégâts, score et place dans la vague),
-- marqués z.elder. Calmes, ils restent « aux aguets » (z.senses) et aveugles : ni encerclement,
-- ni coup, ni traque. Quand ils entendent le joueur tout près ou le touchent, la chasse
-- ordinaire reprend (controller:wakeZombie) ; dès qu'il se tait, ils le perdent.
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local species = require('scripts/species')
local settings = require('scripts/settings')
local zombie_types = require('scripts/zombie_types')
local far_sleep = require('scripts/far_sleep')
local game_mods = require('scripts/game_mods')
local audio_director = require('scripts/audio_director')
local log = require('scripts/log')

local elders = {}

local sqrt, sin, cos, atan2, rad, pi = math.sqrt, math.sin, math.cos, math.atan2, math.rad, math.pi

local function cfg() return config.elders end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if ok then return a, b end
end

-- --- La cécité ---------------------------------------------------------------
-- Sur CETTE instance seulement : le jeu ne retient aucun ennemi (goon.addEnemy, lu dans le bytecode), ne voit
-- donc personne. Des fonctions, jamais des champs sauvegardés.
local BLIND = { 'addEnemy', 'getEnemyInSight', 'setEnemyInSight', 'setVisionEnemy' }
local function nothing() return nil end
local saved = setmetatable({}, { __mode = 'k' })

function elders.blind(npc, on, player)
	if on == (saved[npc] ~= nil) then return end
	if on then
		try(npc, 'resetEnemySight')
		try(npc, 'setEnemyInSight', nil)
		try(npc, 'setVisionEnemy', nil)
		if player then try(npc, 'removeEvaluatedEnemy', player) end
		local own = {}
		for _, name in ipairs(BLIND) do
			own[name] = rawget(npc, name)
			npc[name] = nothing
		end
		saved[npc] = own
	else
		local own = saved[npc]
		for _, name in ipairs(BLIND) do npc[name] = own[name] end
		saved[npc] = nil
		try(npc, 'filterEnemies')
	end
end

function elders.isBlind(npc) return saved[npc] ~= nil end

-- --- Qui ----------------------------------------------------------------------

--- Ce zombie appartient-il à une autre mise en scène ?
local function taken(z, npc)
	return z.besieger or z.sewer or z.turretTarget or z.held or z.feign or z.meal or z.boss
		or npc.__dsBoss or npc.__dsNest
end

--- Infecté quelconque : ni personnage nommé ni acteur de scène (même règle que la traque).
local function ordinary(npc)
	if npc.interactDialogue then return false end
	local id = npc.id
	return type(id) ~= 'string' or id:find('^ds_') ~= nil or id:find('_u_%d+$') ~= nil
end

local function candidate(owner, z, npc)
	if z.category ~= 'normal' or npc.__dsSoldier or npc.__dsMaim or npc.__dsDown then return false end
	if taken(z, npc) or z.fallen or z.risen or npc.dead == true or not ordinary(npc) then return false end
	if z.group ~= nil and z.group ~= 'lurker' then return false end -- statue, nid...
	if not z.converted and owner.director and (z.wave or 1) < cfg().minWave then return false end
	return true
end

local function marked(npc)
	return npc.__dsElder or tostring(npc.animVar):match('^ds_zombie_elder') ~= nil
end

local function alive(npc)
	if npc.dead == true then return false end
	return try(npc, 'isDead') ~= true and try(npc, 'isUnconscious') ~= true
end

--- Rend à ce zombie la vue et le comportement ordinaires. Le chapeau reste.
function elders.release(owner, z)
	local npc = z.actor
	z.elder = nil
	if not npc then return end
	elders.blind(npc, false)
	species.move(z)
	species.step(owner, z, nil, not z.senses)
end

--- Fait de ce zombie un ancien. @return true
function elders.adopt(owner, z, px, py)
	local npc = z.actor
	if not (zombie_types.spriteStatus and zombie_types.spriteStatus.elder) then return false end
	species.release(owner, z, not z.senses)
	npc.__dsElder, npc.__dsSoftElder = true, true
	npc.__dsVariant = 'elder'
	zombie_types.applyVisual(npc, 'normal')
	if owner.applyZombieVoice then owner:applyZombieVoice(npc, 'elder') end
	local c = cfg()
	z.elder = { mode = 'listen', t = c.listen[1], look = 0, quiet = 0, wait = 0 }
	if z.dormant then
		owner:attendZombie(z)
	elseif not z.senses then -- arrivé avec la vague : il vient à l'oreille
		owner:calmZombie(z)
		elders.heard(z, px, py)
	end
	z.stalk = nil
	horde_ai.glueRoot(npc) -- ni ronde ni retour au poste
	log.write('[DS] un ancien (vague ' .. tostring(z.wave) .. ')')
	return true
end

local function consider(owner, state, z, px, py)
	local npc = z.actor
	if marked(npc) then -- partie relue, ou rendu par une panne
		z.elderSeen = true
		if not taken(z, npc) then elders.adopt(owner, z, px, py) end
		return
	end
	if not candidate(owner, z, npc) then
		z.elderSeen = true
		return
	end
	-- jamais un changement d'allure sous les yeux d'un joueur aux prises avec lui
	if not z.senses and not z.dormant then
		local x, y = horde_ai.canonicalPlayerPos(npc)
		if not x or (x - px) ^ 2 + (y - py) ^ 2 < cfg().minDistance ^ 2 then
			z.elderSeen = true
			return
		end
	end
	z.elderSeen = true
	state.seen = state.seen + 1
	local c = cfg()
	if state.seen % c.share ~= math.floor(c.share / 2) or state.alive >= c.max then return end
	if elders.adopt(owner, z, px, py) then state.alive = state.alive + 1 end
end

-- --- L'oreille ----------------------------------------------------------------

--- Il a entendu quelque chose là : il y va.
function elders.heard(z, x, y)
	local e = z.elder
	if not e or not x then return end
	e.heard = { x = x, y = y }
end

local function noiseRange(soundType)
	local types = noise and noise.SOUND_TYPES or {}
	local c = cfg()
	if soundType == (types.GUNFIRE or 2) then return c.gun end
	if soundType == (types.GUNFIRE_SUPPRESSED or 13) then return c.suppressed end
	if types.DOORBASH and soundType == types.DOORBASH then return c.loud end
	if types.MELEE and soundType == types.MELEE then return c.loud end
	if types.OBJECTS and soundType == types.OBJECTS then return c.object end
end

--- Bruit du moteur arrivé à ses oreilles (controller:setupDormantHearing). Les pas ne
-- comptent pas ici : elders.update les juge à l'allure et à la posture du joueur.
function elders.hear(owner, z, x, y, soundType, emitter)
	local npc = z.actor
	if not z.elder or type(x) ~= 'number' or type(y) ~= 'number' then return end
	-- les infectés eux-mêmes ne l'attirent pas, sauf le cri d'un hurleur
	local scream = owner.isScream and owner:isScream(emitter)
	if not scream and type(emitter) == 'table' and emitter.__dsSetStateWrapped then return end
	local range = scream and cfg().gun or noiseRange(soundType)
	if not range then return end
	if not scream then range = range * game_mods.noiseMult(soundType) end
	local nx, ny = horde_ai.canonicalPlayerPos(npc)
	if not nx or (nx - x) ^ 2 + (ny - y) ^ 2 > range * range then return end
	if npc.__dsDormant and not far_sleep.stir(owner, z) then return end
	z.elder.quiet = 0
	if z.senses then elders.heard(z, x, y) end
end

--- controller:wakeZombie : seul le contact, ou sa propre oreille, lance sa chasse.
function elders.refuses(owner, z, reason)
	if not z or not z.elder or reason == 'contact' or reason == 'elder' then return false end
	if reason == 'blessure' then z.elder.hurt = true end
	return true
end

--- Allure du joueur : 'run', 'walk' ou nil (immobile, accroupi ou à plat : silence).
function elders.playerNoise(player, speed)
	local c = cfg()
	local stand = try(player, 'getStandState')
	local states = actor and actor.POSITION_STATE
	if stand and states and (stand == states.CROUCH or stand == states.PRONE) then return nil end
	if speed >= c.runSpeed then return 'run' end
	if speed >= c.walkSpeed then return 'walk' end
	return nil
end

--- (entendu, assez près pour se jeter) pour un joueur à d px qui fait `gait`.
local function audible(npc, x, y, d, px, py, player, gait)
	if not gait then return false, false end
	local c = cfg()
	local reach = gait == 'run' and c.hearRun or c.hearWalk
	local lunge = gait == 'run' and c.lungeRun or c.lungeWalk
	if d > reach then return false, false end
	local clear = horde_ai.glueClearLine(npc, x, y, px, py, player) ~= false
	if not clear then reach, lunge = reach * c.muffle, 0 end
	return d <= reach, d <= lunge
end

-- --- La conduite --------------------------------------------------------------

local function between(state, range)
	return range[1] + state.rng() * (range[2] - range[1])
end

local function halt(owner, z, mode, time)
	local e, npc = z.elder, z.actor
	e.mode, e.t = mode, time
	if z.probe then
		z.probe = nil
		horde_ai.glueRestNow(npc)
	end
end

local function walk(owner, z, factor, x, y)
	species.move(z)
	species.step(owner, z, factor, false)
	owner:investigate(z, x, y)
end

--- Une image d'un ancien calme, à la position (x, y).
local function calm(owner, state, z, dt, x, y)
	local e, npc, c = z.elder, z.actor, cfg()
	if e.heard then -- un bruit : il se tourne et y va
		local h = e.heard
		e.heard, e.mode, e.t = nil, 'go', c.walkFor
		e.tx, e.ty, e.fx = h.x, h.y, nil
		e.look = atan2(h.y - y, h.x - x)
		walk(owner, z, c.goStep, h.x, h.y)
		return
	end
	e.t = e.t - dt
	if e.mode == 'go' then
		-- une porte l'arrête : il la frappe (scripts/barricade.lua), sans s'interrompre
		if z.doorGoal or owner.barricade and owner.barricade:isHolding(npc) then
			e.t = c.walkFor
		elseif not z.probe or (e.tx - x) ^ 2 + (e.ty - y) ^ 2 <= 24 ^ 2 then
			halt(owner, z, 'listen', between(state, c.listen))
			audio_director.playAt('ds_elder_listen', npc, nil, true)
		elseif e.t <= 0 then
			-- pas avancé depuis le dernier arrêt : il n'y arrivera pas
			if e.fx and (x - e.fx) ^ 2 + (y - e.fy) ^ 2 < 16 ^ 2 then
				halt(owner, z, 'listen', between(state, c.listen))
			else
				e.fx, e.fy = x, y
				halt(owner, z, 'halt', c.halt)
			end
		end
	elseif e.mode == 'halt' then
		if e.t <= 0 then
			e.mode, e.t = 'go', c.walkFor
			walk(owner, z, c.goStep, e.tx, e.ty)
		end
	elseif e.mode == 'grope' then
		if e.t <= 0 or not z.probe then halt(owner, z, 'listen', between(state, c.listen)) end
	elseif e.t <= 0 then -- 'listen' : puis quelques pas à tâtons
		e.mode, e.t = 'grope', between(state, c.grope)
		for _ = 1, 4 do
			local a, r = state.rng() * 2 * pi, c.gropeRange * (0.5 + 0.5 * state.rng())
			local tx, ty = x + cos(a) * r, y + sin(a) * r
			if species.walkable(tx, ty) and horde_ai.glueClearLine(npc, x, y, tx, ty, nil) ~= false then
				e.look = a
				walk(owner, z, c.calmStep, tx, ty)
				return
			end
		end
		e.mode, e.t = 'listen', between(state, c.listen)
	end
	if e.mode == 'listen' or e.mode == 'halt' then
		-- la tête va d'un côté à l'autre
		species.still(z, e.look + sin(e.t * 2.2) * rad(c.sweep))
	end
end

--- La chasse commence.
local function lunge(owner, z, player)
	local e = z.elder
	species.move(z)
	species.step(owner, z, nil, true)
	elders.blind(z.actor, false)
	if owner:wakeZombie(z, player, 'elder') then
		e.mode, e.quiet, e.heard = 'hunt', 0, nil
		audio_director.playAt('ds_elder_lunge', z.actor, nil, true)
	else
		elders.blind(z.actor, true, player) -- plafond de poursuivants : il reste là
	end
end

local function advance(owner, state, z, dt, px, py, player)
	local e, npc, c = z.elder, z.actor, cfg()
	if taken(z, npc) then return elders.release(owner, z) end
	if z.dormant then return end
	if npc.__dsDown or npc.__dsVaulting or horde_ai.isPhysicalState(horde_ai.stateID(npc)) then return end
	local x, y = horde_ai.canonicalPlayerPos(npc)
	if not x then return end
	local d = sqrt((x - px) ^ 2 + (y - py) ^ 2)
	e.wait = e.wait - dt
	if e.wait <= 0 then
		e.wait = c.hearEvery
		e.heardNow, e.close = audible(npc, x, y, d, px, py, player, state.gait)
		-- entre deux écoutes, on ne le sait pas plus loin
		if e.heardNow then e.lx, e.ly, e.quiet = px, py, 0 end
	end
	if not z.senses then -- il chasse : tant qu'il l'entend ou le touche
		elders.blind(npc, false)
		e.mode = 'hunt'
		if e.heardNow or d <= c.touch then
			e.quiet, e.lx, e.ly = 0, px, py
		else
			e.quiet = e.quiet + dt
			if e.quiet >= c.lose and not npc.__dsDormant then
				owner:calmZombie(z)
				elders.blind(npc, true, player)
				e.mode, e.t = 'listen', 0
				elders.heard(z, e.lx or x, e.ly or y)
			end
		end
		return
	end
	elders.blind(npc, true, player)
	if e.mode == 'hunt' then e.mode, e.t = 'listen', between(state, c.listen) end
	if npc.__dsDormant then return end -- loin de tout : scripts/far_sleep.lua
	if d <= c.touch or e.close then
		e.close = nil
		return lunge(owner, z, player)
	end
	if e.heardNow then
		e.heardNow = nil
		if e.mode ~= 'go' or (e.tx - px) ^ 2 + (e.ty - py) ^ 2 > 48 ^ 2 then elders.heard(z, px, py) end
	end
	if e.hurt then
		e.hurt = nil
		if d <= c.hurtReach then elders.heard(z, px, py) end
	end
	calm(owner, state, z, dt, x, y)
end

local function enabled(owner)
	local c = cfg()
	if not (c and c.enabled and owner.features and owner.features.zombie) then return false end
	if settings.get('ouie') == 'non' then return false end
	local sourdine = package.loaded['scripts/sourdine_campaign']
	return not (sourdine and sourdine.isMap and sourdine.isMap(owner.currentMapID))
end

local function releaseAll(owner)
	for _, z in ipairs(owner.zombies) do
		if z.elder then
			elders.release(owner, z)
			z.elderSeen = nil
		end
	end
	owner.elderState = nil
end

local function step(owner, dt, px, py)
	if not enabled(owner) then
		if owner.elderState then releaseAll(owner) end
		return
	end
	if owner.sheltered or owner:isPlayerDead() then return end
	local state = owner.elderState
	if not state or state.horde ~= owner.horde or state.world ~= owner.currentWorldObj then
		state = { horde = owner.horde, world = owner.currentWorldObj, seen = 0, alive = 0,
			rng = owner.rng or math.random }
		owner.elderState = state
	end
	local ok, scene = pcall(function() return cutscene.state:getCutscene() end)
	if ok and scene then
		state.px = nil
		return
	end
	-- allure du joueur, lissée (un à-coup d'une image ne fait pas de bruit)
	if state.px then
		local v = sqrt((px - state.px) ^ 2 + (py - state.py) ^ 2) / dt
		if v > 600 then v = 0 end -- téléporté
		state.speed = state.speed + (v - state.speed) * math.min(1, dt * 8)
	else
		state.speed = 0
	end
	state.px, state.py = px, py
	local player = getPlayerActor and getPlayerActor() or nil
	state.gait = elders.playerNoise(player, state.speed)
	local n = 0
	for _, z in ipairs(owner.zombies) do
		if z.elder and z.actor and alive(z.actor) then n = n + 1 end
	end
	state.alive = n
	for _, z in ipairs(owner.zombies) do
		local npc = z.actor
		-- déjà vu et ordinaire (presque tous) : rien à demander au jeu
		if npc and (z.elder or not z.elderSeen) and alive(npc) then
			if z.elder then
				advance(owner, state, z, dt, px, py, player)
			elseif not z.elderSeen then
				consider(owner, state, z, px, py)
			end
		end
	end
end

--- (px, py) : le joueur. Appelé par controller:updateHorde, avant hunt.update.
function elders.update(owner, dt, px, py)
	if not dt or dt <= 0 or not px or owner.eldersFailed then return end
	local ok, err = pcall(step, owner, dt, px, py)
	if not ok then
		owner.eldersFailed = true
		pcall(releaseAll, owner)
		log.write('[DS] anciens ERREUR, abandonnés : ' .. tostring(err))
	end
end

return elders
