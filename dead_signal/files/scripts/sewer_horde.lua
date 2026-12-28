-- DEAD SIGNAL — ANTIDOTE : la horde des égouts.
--
-- Dès que Sean reprend la main à l'entrée du collecteur (sewer_march.onControl), des vagues de
-- plus en plus denses courent vers lui. Une réserve alimente la horde : jamais plus de
-- `alive` infectés à la fois (config.sewerHorde), quel que soit le total.
--   - Les infectés posés dans la zone de combat (sans porte entre eux et Sean) en font partie.
--   - Les autres apparaissent hors de l'écran, sur une case praticable reliée à Sean.
--   - Un infecté qui n'avance plus, hors de l'écran, est reposé ailleurs ; au bout de trois
--     fois, ou en queue de vague, il meurt : une vague finit toujours.
--
-- SAUVEGARDES. Le jeu garde les infectés vivants. Le mod ne note que le nombre de morts (fait
-- du joueur) et la fin du combat (liste des scènes passées) : la vague en cours s'en déduit.
--
-- INTERFACE pour les étapes suivantes (carnage, musique par vagues, final) :
-- ACCALMIES. Une vague ne finit qu'avec son dernier infecté ; les grandes (`breath`) se
-- coupent à la moitié, une fois vidées. Pendant l'accalmie personne n'est debout : rien
-- n'attaque ni n'avance. La suite attend aussi `sewer_horde.hold(owner)` (le rechargement
-- de scripts/sewer_reload.lua).
--   sewer_horde.listen(function(event, info, owner) end)
--     'start'      { killed, total, waves }          (aussi à la reprise d'une partie)
--     'wave_start' { wave, waves, size, killed, total }
--     'kill'       { wave, killed, total, x, y, actor }
--     'wave_end'   { wave, waves, killed, total }
--     'lull'       { wave, waves, mid, killed, total }  (mid : au milieu d'une vague)
--     'end'        { reason = 'cleared' | 'death' | 'left', killed, total }
--   sewer_horde.status(owner) : { phase, wave, waves, killed, total, alive } ou nil.
--     phase : 'pending', 'pause', 'wave', 'over'.
--   sewer_horde.done() : la horde a été entièrement abattue.
local config = require('scripts/config')
local settings = require('scripts/settings')
local antidote = require('scripts/antidote')
local floors = require('scripts/floors')
local global_mode = require('scripts/global_mode')
local horde_ai = require('scripts/horde_ai')
local sewer_march = require('scripts/sewer_march')
local log = require('scripts/log')

local sewer_horde = {}

sewer_horde.DONE = 'ds_horde_done' -- noté parmi les scènes passées, que le jeu sauvegarde
sewer_horde.FACT = 'ds_horde_dead' -- fait du joueur : infectés de la horde abattus

local listeners = {}

-- Réglage « Nombre de zombies » : lu à l'arrivée dans la mission, gardé jusqu'à la suivante
-- (le compte des morts sauvegardé doit correspondre aux mêmes vagues).
local scaled

local function conf() return scaled or config.sewerHorde end

local function scaleWaves()
	local count, alive = settings.scale('count'), settings.scale('alive')
	scaled = nil
	if count == 1 and alive == 1 then return end
	local copy = {}
	for key, value in pairs(config.sewerHorde) do copy[key] = value end
	copy.waves = {}
	for i, wave in ipairs(config.sewerHorde.waves) do
		local w = {}
		for key, value in pairs(wave) do w[key] = value end
		w.size = math.floor(wave.size * count + 0.5)
		w.alive = math.floor(wave.alive * alive + 0.5)
		copy.waves[i] = w
	end
	scaled = copy
end

--- Remplaçable : vrai tant que l'accalmie doit durer (sewer_reload.lua).
function sewer_horde.hold() return false end

local function dlog(msg) log.write('[Horde egouts] ' .. tostring(msg)) end

function sewer_horde.listen(fn) listeners[#listeners + 1] = fn end

local function emit(owner, event, info)
	for _, fn in ipairs(listeners) do
		local ok, err = pcall(fn, event, info, owner)
		if not ok then dlog('écoute de ' .. event .. ' : ' .. tostring(err)) end
	end
end

function sewer_horde.done() return cutscene:hasPlayedCutsceneID(sewer_horde.DONE) and true or false end

--- Infectés prévus jusqu'à la fin de la vague `wave` (toutes : le total).
local function upTo(cfg, wave)
	local sum = 0
	for i = 1, math.min(wave, #cfg.waves) do sum = sum + cfg.waves[i].size end
	return sum
end

--- Catégorie du n-ième (à partir de 1) d'une vague : parts régulières, sans tirage.
function sewer_horde.category(wave, n)
	local function due(count) return count and math.floor(n * count / wave.size) > math.floor((n - 1) * count / wave.size) end
	if due(wave.tanks) then return 'tank' end
	if due(wave.exploders) then return 'exploder' end
	local share = wave.sprinters or 0
	return math.floor(n * share) > math.floor((n - 1) * share) and 'sprinter' or 'normal'
end

function sewer_horde.status(owner)
	local state = owner.sewerHorde
	if not state then return nil end
	local cfg = conf()
	return { phase = state.phase, wave = state.wave or 0, waves = #cfg.waves,
		killed = state.killed or 0, total = upTo(cfg, #cfg.waves), alive = state.alive or 0 }
end

-- --- Membres -----------------------------------------------------------------

--- Court vers Sean, sans jamais le perdre.
local function enlist(owner, z, player)
	local cfg, npc = conf(), z.actor
	z.sewer = true
	z.dormant, z.senses, z.tracks, z.sees, z.goalX, z.goalY = nil, nil, nil, nil, nil, nil
	npc.__dsDormant, npc.__dsSenses = false, false
	if z.category == 'tank' then npc.__dsPace = cfg.tankPace end
	if not npc.__dsSewerDamage and type(npc.meleeDamage) == 'number' then
		npc.__dsSewerDamage = true
		npc.meleeDamage = math.max(1, math.floor(npc.meleeDamage * cfg.damage + 0.5))
	end
	local x, y = owner:getPlayerPos()
	if owner.horde then owner.horde:hearStimulus(npc, x or 0, y or 0, math.huge, owner.gameTime or 0) end
	owner:setZombiePace(npc, z.category, z.wave, true)
	horde_ai.glueWake(npc, player)
end

--- Membres encore debout.
local function members(owner)
	local list = {}
	for _, z in ipairs(owner.zombies) do
		if z.sewer and not z.counted and z.actor then list[#list + 1] = z end
	end
	return list
end

-- --- Où les faire venir --------------------------------------------------------

local function cellKey(x, y) return math.floor(x / 16) .. ':' .. math.floor(y / 16) end

--- Cases reliées à l'entrée du collecteur, sans passer de porte, sur le même étage.
local function ground(x, y)
	local level = floors.of(x, y)
	local points = global_mode.reachablePoints(x, y, function(px, py, tile)
		return tile == 3 or tile == 4 or floors.of(px, py) ~= level
	end)
	if not points or #points == 0 then return nil end
	local set = {}
	for _, p in ipairs(points) do set[cellKey(p.x, p.y)] = true end
	-- Apparitions à l'écart des murs : les quatre voisines sont praticables aussi.
	local spots = {}
	for _, p in ipairs(points) do
		if set[cellKey(p.x + 16, p.y)] and set[cellKey(p.x - 16, p.y)]
			and set[cellKey(p.x, p.y + 16)] and set[cellKey(p.x, p.y - 16)] then spots[#spots + 1] = p end
	end
	return { set = set, spots = spots, level = level }
end

--- Ce point est-il hors de l'écran ? Sans vue lisible, seule la distance compte.
local function unseen(x, y, px, py)
	local cfg = conf()
	local ok, vx, vy, w, h = pcall(function() return camera:getViewBox() end)
	if ok and type(vx) == 'number' and type(w) == 'number' then
		local m = cfg.viewMargin
		return x < vx - m or y < vy - m or x > vx + w + m or y > vy + h + m
	end
	return not global_mode.distanceInRange(px, py, x, y, 0, cfg.blindDistance)
end

--- Une case hors de vue, ni trop près ni trop loin, sans infecté dessus. Ou nil.
local function findSpot(owner, state, list, px, py)
	local cfg, spots = conf(), state.ground.spots
	if #spots == 0 then return nil end
	local rng = owner.rng or math.random
	for _ = 1, cfg.tries do
		local p = spots[math.min(#spots, 1 + math.floor(rng() * #spots))]
		if global_mode.distanceInRange(px, py, p.x, p.y, cfg.minDistance, cfg.maxDistance)
			and unseen(p.x, p.y, px, py) then
			local free = true
			for _, z in ipairs(list) do
				local x, y = horde_ai.canonicalPlayerPos(z.actor)
				if x and (x - p.x) ^ 2 + (y - p.y) ^ 2 < 24 * 24 then free = false break end
			end
			if free then return p end
		end
	end
	return nil
end

-- --- Déroulement ---------------------------------------------------------------

local function keep(player, killed)
	if player.setFact then player:setFact(sewer_horde.FACT, killed) end
end

local function finish(owner, state, reason)
	state.phase = 'over'
	if reason == 'cleared' then cutscene:addPlayedCutsceneID(sewer_horde.DONE) end
	dlog('fin : ' .. reason .. ', ' .. state.killed .. ' abattus')
	emit(owner, 'end', { reason = reason, killed = state.killed, total = upTo(conf(), #conf().waves) })
end

local function startWave(owner, state, wave)
	local cfg = conf()
	state.phase, state.wave, state.spawnWait, state.lastKill = 'wave', wave, 0, owner.gameTime or 0
	state.surged, state.breathed, state.midwave, state.cut = nil, nil, nil, nil
	dlog('vague ' .. wave .. ' : ' .. cfg.waves[wave].size .. ' infectes')
	emit(owner, 'wave_start', { wave = wave, waves = #cfg.waves, size = cfg.waves[wave].size,
		killed = state.killed, total = upTo(cfg, #cfg.waves) })
end

--- Pause avant la vague `wave`.
local function rest(cfg, wave) return wave == #cfg.waves and cfg.lastPause or cfg.pause end

--- Plus personne debout : le calme.
local function lull(owner, state, pause, mid)
	local cfg = conf()
	state.phase, state.pause, state.midwave = 'pause', pause, mid or nil
	emit(owner, 'lull', { wave = state.wave, waves = #cfg.waves, mid = mid == true,
		killed = state.killed, total = upTo(cfg, #cfg.waves) })
end

--- Infectés à faire venir avant la prochaine coupure : la moitié d'une grande vague, puis tout.
local function goal(cfg, state)
	local wave, target = cfg.waves[state.wave], upTo(cfg, state.wave)
	if wave.breath and not state.breathed then
		local half = upTo(cfg, state.wave - 1) + math.floor(wave.size / 2)
		if state.spawned <= half then return half, true end
	end
	return target, false
end

--- Premier passage : zone, compte repris, infectés déjà là.
local function open(owner, state, player)
	local cfg = conf()
	local x, y = sewer_march.combatPoint()
	state.ground = ground(x, y)
	if not state.ground then return end
	local data = require('scripts/antidote_data').categories
	state.killed = owner:keptFact(sewer_horde.FACT) or 0
	local found = 0
	for _, z in ipairs(owner.zombies) do
		local zx, zy = horde_ai.canonicalPlayerPos(z.actor)
		if zx and not z.counted and floors.of(zx, zy) == state.ground.level then
			-- Posé dans la zone, ou créé par la horde avant la sauvegarde.
			if state.ground.set[cellKey(zx, zy)] or not data[antidote.idOf(z.actor)] then
				enlist(owner, z, player)
				found = found + 1
			end
		end
	end
	state.spawned = state.killed + found
	state.alive = found
	local wave = 1
	while wave < #cfg.waves and state.spawned > upTo(cfg, wave) do wave = wave + 1 end
	state.lastKill = owner.gameTime or 0
	dlog('zone : ' .. #state.ground.spots .. ' cases, ' .. found .. ' infectes deja la, ' .. state.killed .. ' morts')
	emit(owner, 'start', { killed = state.killed, total = upTo(cfg, #cfg.waves), waves = #cfg.waves })
	if found == 0 and state.spawned >= upTo(cfg, wave) then
		-- Sauvegardé entre deux vagues : la suivante après la pause.
		state.wave, state.phase, state.pause = wave, 'pause', rest(cfg, wave + 1)
		if wave >= #cfg.waves then finish(owner, state, 'cleared') end
	elseif state.spawned > 0 then
		-- Ceux déjà là chargent tout de suite, les renforts un peu après.
		startWave(owner, state, wave)
		state.spawnWait = cfg.firstDelay
	else
		state.wave, state.phase, state.pause = 0, 'pause', cfg.firstDelay
	end
end

local function spawn(owner, state, list, player, px, py)
	local cfg, wave = conf(), conf().waves[state.wave]
	local spot = findSpot(owner, state, list, px, py)
	if not spot then return false end
	local n = state.spawned - upTo(cfg, state.wave - 1) + 1
	local z = owner:spawnZombieAt(sewer_horde.category(wave, n), spot.x, spot.y)
	if not z then return false end
	state.spawned = state.spawned + 1
	enlist(owner, z, player)
	list[#list + 1] = z
	return true
end

--- Ceux qui n'avancent plus : reposés hors de vue, puis achevés.
local function unstick(owner, state, list, player, px, py)
	local cfg, now = conf(), owner.gameTime or 0
	local wait = state.wave >= #cfg.waves and cfg.lastTailTime or cfg.tailTime
	local tail = state.spawned >= (state.cut or upTo(cfg, state.wave)) and #list <= cfg.leftover
		and now - state.lastKill >= wait
	for _, z in ipairs(list) do
		local x, y = horde_ai.canonicalPlayerPos(z.actor)
		if x then
			local gap = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if not z.sewerBest or gap < z.sewerBest - 24 or gap <= cfg.closeRange then
				z.sewerBest, z.sewerSince = gap, now
			end
			if tail and now - state.lastKill >= wait * 2 then
				pcall(function() z.actor:die(player) end)
			elseif (tail or now - z.sewerSince >= cfg.stuckTime) and unseen(x, y, px, py) then
				z.sewerMoves = (z.sewerMoves or 0) + 1
				local spot = z.sewerMoves <= cfg.maxMoves and findSpot(owner, state, list, px, py)
				if spot then
					pcall(function()
						if z.actor.cancelPathfind then z.actor:cancelPathfind() end
						z.actor:setPos(spot.x, spot.y)
						if z.actor.setTargetPos then z.actor:setTargetPos(nil, nil) end
					end)
					horde_ai.glueChasePlayer(z.actor, player, true)
					z.sewerBest, z.sewerSince = nil, now
				elseif z.sewerMoves > cfg.maxMoves then
					pcall(function() z.actor:die(player) end)
				end
			end
		end
	end
end

local function removeBody(bodies, i)
	local body = table.remove(bodies, i)
	pcall(function() body:remove() end)
end

--- Les corps au-delà de maxBodies sont retirés, hors de l'écran, les plus anciens d'abord ;
-- au-delà de hardBodies, les plus anciens disparaissent même à vue (Sean tire sans bouger).
local function sweep(state, px, py)
	local bodies, i = state.bodies, 1
	while #bodies > conf().hardBodies do removeBody(bodies, 1) end
	while #bodies > conf().maxBodies and i <= 10 and bodies[i] do
		local body = bodies[i]
		local x, y = horde_ai.canonicalPlayerPos(body)
		if not x or unseen(x, y, px, py) then
			removeBody(bodies, i)
		else
			i = i + 1
		end
	end
end

local function step(owner, state, dt)
	local player = getPlayerActor()
	if not player or state.phase == 'over' then return end
	if player:isDead() then
		if state.killed then finish(owner, state, 'death') end
		return
	end
	-- Abri de l'injection (scripts/shelter.lua) : rien n'arrive.
	if owner.sheltered or cutscene.state:getCutscene() then return end
	if state.phase == 'pending' then
		-- Zone illisible : nouvel essai une seconde plus tard, pas à chaque image.
		state.openWait = (state.openWait or 0) - dt
		if state.openWait <= 0 then
			state.openWait = 1
			open(owner, state, player)
		end
		return
	end
	local cfg = conf()
	local px, py = owner:getPlayerPos()
	if not px then return end
	if floors.of(px, py) ~= state.ground.level or cutscene:hasPlayedCutsceneID(sewer_march.CURED) then
		finish(owner, state, 'left')
		return
	end
	local list = members(owner)
	state.alive = #list
	state.sweepWait = (state.sweepWait or 0) - dt
	if state.sweepWait <= 0 then
		state.sweepWait = 1
		sweep(state, px, py)
		if state.phase == 'wave' then unstick(owner, state, list, player, px, py) end
	end
	if state.phase == 'pause' then
		state.pause = state.pause - dt
		if state.pause <= 0 and not sewer_horde.hold(owner) then
			if state.midwave then
				state.phase, state.midwave, state.breathed = 'wave', nil, true
				state.spawnWait, state.lastKill = 0, owner.gameTime or 0
			else
				startWave(owner, state, state.wave + 1)
			end
		end
		return
	end
	local wave = cfg.waves[state.wave]
	local target, half = goal(cfg, state)
	state.cut = target
	if state.spawned < target then
		state.spawnWait = state.spawnWait - dt
		-- Une apparition au plus par image : actor.new et ses images coûtent.
		if state.spawnWait <= 0 and #list < wave.alive then
			local every = wave.surge and not state.surged and wave.surge or wave.every
			state.spawnWait = spawn(owner, state, list, player, px, py) and every or cfg.retry
			state.alive = #list
			if #list >= wave.alive then state.surged = true end
		end
		return
	end
	if #list > 0 then return end
	if half then
		lull(owner, state, cfg.breath, true)
	else
		local last = state.wave >= #cfg.waves
		emit(owner, 'wave_end', { wave = state.wave, waves = #cfg.waves, killed = state.killed,
			total = upTo(cfg, #cfg.waves) })
		if last then
			finish(owner, state, 'cleared')
		else
			lull(owner, state, rest(cfg, state.wave + 1))
		end
	end
end

--- Une mort (controller:notifyZombieKilled).
function sewer_horde.onKill(owner, z)
	local state = owner.sewerHorde
	if not state or not z or not z.sewer or not state.killed or state.phase == 'over' then return end
	z.sewer = nil
	state.killed = state.killed + 1
	state.lastKill = owner.gameTime or 0
	local player = getPlayerActor()
	if player then keep(player, state.killed) end
	local x, y = horde_ai.canonicalPlayerPos(z.actor)
	-- Un corps qui va se relever (scripts/rising.lua) n'est pas à retirer.
	if not z.counted and not z.fallen then state.bodies[#state.bodies + 1] = z.actor end
	emit(owner, 'kill', { wave = state.wave, killed = state.killed,
		total = upTo(conf(), #conf().waves), x = x, y = y, actor = z.actor })
end

--- Sean reprend la main (sewer_march.onControl).
function sewer_horde.begin(owner)
	local cfg = conf()
	if not (cfg and cfg.enabled) or owner.sewerHorde or sewer_horde.done() then return end
	scaleWaves()
	owner.sewerHorde = { phase = 'pending', bodies = {} }
end

sewer_march.onControl = sewer_horde.begin

--- Une image de jeu. Une panne arrête la horde, sans toucher à la partie.
function sewer_horde.update(owner, dt)
	local state = owner.sewerHorde
	if not state or state.failed then return end
	local ok, err = pcall(step, owner, state, dt)
	if not ok then
		state.failed, state.phase = true, 'over'
		dlog('ERREUR, abandonné : ' .. tostring(err))
	end
end

function sewer_horde.stop(owner) owner.sewerHorde = nil end

return sewer_horde
