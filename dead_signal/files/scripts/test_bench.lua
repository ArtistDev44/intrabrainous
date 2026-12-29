-- DEAD SIGNAL — banc d'essai : met en place une situation sur la carte en cours.
--
-- Jamais chargé dans la version livrée : controller.start ne le requiert qu'avec
-- config.debug, ou si le jeu est lancé avec --debug. F3 ouvre la liste, F2 note
-- « bon » et F4 « problème » dans le compte rendu (scripts/run_report.lua), avec le
-- nom de la situation. Chaque action répond à l'écran, même quand elle est impossible.
--
-- Les situations appellent les fonctions du mod ; aucune règle n'est recopiée ici.
--
-- API MOTEUR, prouvées par désassemblage (_reference/api_dump/) :
--   Touches libres : key_binds.lua n'affecte ni F2, ni F3, ni F4 ; input_handler.lua
--     (src 13) ne lit F2 que dans l'éditeur de carte, même avec --debug. Vérifié sur
--     le vrai code dans tools/tests/test_real_bench_keys.lua.
--   inputService:addHandler(gestionnaire, profondeur) (input_service src 65) : le plus
--     profond d'abord. Celui-ci passe après la fenêtre (bonus_window.INPUT_DEPTH).
--   playerActor:setPos(x, y) (player_controller src 5369) déplace aussi le corps physique.
--   actor.takeDamage (actor src 1962) retire la santé par self:changeHealth(-dégâts) :
--     neutraliser cette seule méthode garde tous les effets d'un coup, sans la mort.
--   actor:getFreeAmmo / giveAmmo (actor src 1017, 1034), arme.ammoType.
local test_bench = {}

local config = require('scripts/config')
local log = require('scripts/log')
local hud = require('scripts/hud')
local barricade = require('scripts/barricade')
local bonus_window = require('scripts/bonus_window')
local global_mode = require('scripts/global_mode')
local lighting = require('scripts/lighting')
local radio = require('scripts/radio')
local run_report = require('scripts/run_report')
local special_waves = require('scripts/special_waves')
local wave_director = require('scripts/wave_director')

test_bench.INPUT_DEPTH = 400
test_bench.OPEN_KEY, test_bench.GOOD_KEY, test_bench.BAD_KEY = 'f3', 'f2', 'f4'
local SPACING = 40        -- px entre deux zombies posés
local HOLD_TIME = 12      -- s : minuterie d'une vague retenue

local STATE = wave_director.STATE
local PHASE = require('scripts/escape').PHASE

-- Partie en cours : { owner, handler, page, window, queue, last, invulnerable, hold, force }
local bench = nil

local function dlog(msg) log.write('[banc] ' .. tostring(msg)) end
local function tr(key, default) return _T and _T(key, default) or default end
local function player() return getPlayerActor and getPlayerActor() or nil end

local function say(title, detail, danger)
	hud.message(title .. ' — ' .. detail, 5, nil, { danger = danger == true })
end

-- ---------------------------------------------------------------------------
-- Emplacements
-- ---------------------------------------------------------------------------
local function apart(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

--- Endroits libres, accessibles à pied, triés par écart à la distance voulue.
local function placesAround(owner, wanted, near, far)
	local px, py = owner:getPlayerPos()
	local here, list = { x = px, y = py }, {}
	for _, point in ipairs(px and global_mode.reachablePoints(px, py) or {}) do
		local d = apart(point, here)
		if d >= near and d <= far then
			list[#list + 1] = { x = point.x, y = point.y, gap = math.abs(d - wanted) }
		end
	end
	table.sort(list, function(a, b) return a.gap < b.gap end)
	return list, px, py
end

--- Un endroit à découvert si possible : la situation doit se voir.
local function onePlace(owner)
	local list, px, py = placesAround(owner, 260, 160, 700)
	for i = 1, math.min(#list, 60) do
		if owner:playerSeesPoint(player(), px, py, list[i]) then return list[i] end
	end
	return list[1]
end

--- `count` endroits serrés autour d'un même point.
local function groupPlaces(owner, count)
	local list = placesAround(owner, 450, 220, 1400)
	local center, chosen = list[1], {}
	if not center then return chosen end
	for _, point in ipairs(list) do point.gap = apart(point, center) end
	table.sort(list, function(a, b) return a.gap < b.gap end)
	for _, point in ipairs(list) do
		local free = true
		for _, other in ipairs(chosen) do
			if apart(point, other) < SPACING then free = false break end
		end
		if free then chosen[#chosen + 1] = point end
		if #chosen >= count then break end
	end
	return chosen
end

local function movePlayer(owner, x, y)
	local body = player()
	local px, py = owner:getPlayerPos()
	local ox, oy = body:getPos()
	body:setPos(x + ox - px, y + oy - py)
end

--- Pose le joueur sur le sol libre dont la distance à ce point est la plus proche de `wanted`.
local function nextTo(owner, x, y, wanted)
	local target, best = { x = x, y = y }, nil
	for _, point in ipairs(global_mode.reachablePoints(x, y) or {}) do
		local gap = math.abs(apart(point, target) - wanted)
		if not best or gap < best.gap then best = { x = point.x, y = point.y, gap = gap } end
	end
	best = best or target
	movePlayer(owner, best.x, best.y)
end

-- ---------------------------------------------------------------------------
-- Situations : fonction(owner, situation) -> vrai, détail facultatif ;
-- ou faux, raison à afficher
-- ---------------------------------------------------------------------------
local function needs(name)
	return false, string.format(tr('ds_bench_needs', 'Needs the %s modifier'), name)
end
local function needsZombies() return needs(tr('ds_bench_zombie_or_waves', 'Zombie or Waves')) end
local function needsWaves() return needs(tr('ds_mutator_waves_name', 'Waves')) end
local function noPlace() return false, tr('ds_bench_no_place', 'No free spot near you') end

local function enqueue(owner, category, places, wanted)
	if #places == 0 then return noPlace() end
	bench.queue = { wanted = wanted, placed = 0, title = bench.last }
	for i, place in ipairs(places) do
		bench.queue[i] = { category = category, x = place.x, y = place.y }
	end
	return true
end

local function hunted(owner) return owner.director ~= nil or owner.mode == 'global' end

local function single(owner, situation)
	if not hunted(owner) then return needsZombies() end
	if situation.category == 'screamer' and owner:screamersFull() then
		return false, tr('ds_bench_screamers', 'Too many screamers alive')
	end
	return enqueue(owner, situation.category, { onePlace(owner) }, 1)
end

local function crowd(owner, situation)
	if not hunted(owner) then return needsZombies() end
	return enqueue(owner, 'normal', groupPlaces(owner, situation.count), situation.count)
end

--- Porte ordinaire la plus proche, avec de la place des deux côtés. Loin, le joueur
-- est déplacé devant elle.
local BEHIND = { { 80, 0 }, { 80, 30 }, { 80, -30 }, { 115, 0 }, { 115, 30 }, { 115, -30 } }
local function door(owner)
	if not owner.features.zombie then return needs(tr('ds_mutator_zombie_name', 'Zombie')) end
	local px, py = owner:getPlayerPos()
	local reachable = px and global_mode.reachablePoints(px, py) or {}
	local best = nil
	for _, object in ipairs(game.worldObject.objects or {}) do
		if barricade.isEligible(object) and barricade.isShut(object) then
			local angle = object.body:getAngle()
			local ux, uy = math.cos(angle), math.sin(angle)
			for side = -1, 1, 2 do
				local nx, ny = -uy * side, ux * side
				local front = { x = object.x - nx * 90, y = object.y - ny * 90, places = {} }
				front.d = apart(front, { x = px, y = py })
				if not best or front.d < best.d then
					for _, offset in ipairs(BEHIND) do
						local x = object.x + nx * offset[1] + ux * offset[2]
						local y = object.y + ny * offset[1] + uy * offset[2]
						if #front.places < 3 and global_mode.isWalkable(x, y) then
							front.places[#front.places + 1] = { x = x, y = y }
						end
					end
					local reached = false
					for _, point in ipairs(#front.places == 3 and reachable or {}) do
						if apart(point, front) < 24 then reached = true break end
					end
					if reached then best = front end
				end
			end
		end
	end
	if not best then return false, tr('ds_bench_no_door', 'No suitable closed door on this map') end
	if best.d > 220 then movePlayer(owner, best.x, best.y) end
	return enqueue(owner, 'normal', best.places, 3)
end

--- La vague en cours se termine par la vraie fin de vague, puis la suivante est
-- celle demandée : stepWave() la confie au vrai directeur.
local function specialWave(owner, situation)
	local director = owner.director
	if not director then return needsWaves() end
	if not (owner.special and director.special) then
		return false, tr('ds_bench_special_off', 'Special waves are turned off')
	end
	if director.special.allowed and director.special.allowed(situation.kind) == false then
		return needs(tr('ds_mutator_night_name', 'Night vision'))
	end
	if bench.force then return false, tr('ds_bench_busy', 'A special wave is already on its way') end
	if director.state == STATE.SPAWNING or director.state == STATE.COMBAT then
		for _, z in ipairs(owner.zombies) do
			if owner:isCurrentWaveZombie(z) then z.ambient = true end
		end
		director.queue = {}
		director.endTimer = director.cfg.endDelay or 0
	end
	bench.force = { kind = situation.kind }
	return true, tr('ds_bench_wave_soon', 'It starts in a few seconds')
end

local function bonusWindow(owner)
	if not (owner.director and owner.bonus) then return needsWaves() end
	owner.bonus.pending = 0
	return true
end

local function supply(owner)
	if not owner.drops then return needsWaves() end
	if not owner:spawnSupplyDrop() then return false, tr('ds_bench_supply_full', 'Too many crates on the ground') end
	return true
end

local function holdWaves(owner)
	if not owner.director then return needsWaves() end
	bench.hold = not bench.hold
	return true, bench.hold and tr('ds_bench_on', 'On') or tr('ds_bench_off', 'Off')
end

local function infect(owner, situation)
	local session = owner.infection
	if not session then return needs(tr('ds_mutator_infection_name', 'Infection')) end
	session.model:reset()
	session.model.level = situation.level
	return true
end

local function drain(owner, situation)
	if not (owner.features.night and (config.battery or {}).enabled) then
		return needs(tr('ds_mutator_night_name', 'Night vision'))
	end
	if not owner.battery then
		return false, tr('ds_bench_goggles', 'Turn your goggles on once first')
	end
	owner.battery:reset()
	owner.battery.level = situation.level
	if not lighting.nvgActive() then lighting.setNVG(true) end
	return true
end

--- Le joueur est posé au bon endroit ; l'action elle-même suit ses vraies règles.
local function escapeTo(owner, wantStep)
	local run = owner.escape
	if not run then return needs(tr('ds_mutator_escape_name', 'Breakthrough')) end
	if not run:isRunning() then
		return false, run.phase == PHASE.SEARCH and tr('ds_bench_search', 'The exit is still being searched')
			or tr('ds_bench_no_exit', 'No exit in this run')
	end
	local step = run:step()
	if wantStep and not step then return false, tr('ds_bench_no_step', 'Every step is done: choose the exit') end
	if not wantStep and step then return false, tr('ds_bench_step_first', 'A step remains: choose the step first') end
	local target = run:target()
	movePlayer(owner, target.x, target.y)
	return true, tr('ds_bench_stay', 'Stay here')
end

local function fillAmmo(owner)
	local body = player()
	for _, weapon in ipairs(body:getWeapons() or {}) do
		local id = weapon.ammoType
		if id and id ~= 'unused' then
			local free = tonumber(body:getFreeAmmo(id)) or 0
			if free > 0 then body:giveAmmo(id, free) end
		end
	end
	owner:syncEconomyFromGame()
	return true
end

local function heal()
	local body = player()
	body:changeHealth(math.max(0, body:getMaxHealth() - body:getHealth()))
	return true
end

local function setInvulnerable(active)
	local state = bench.invulnerable
	if state then
		if rawget(state.body, 'changeHealth') == state.wrapper then state.body.changeHealth = state.own end
		bench.invulnerable = nil
	end
	if not active then return end
	local body = player()
	local original, own = body.changeHealth, rawget(body, 'changeHealth')
	local function wrapper(self, amount, ...)
		if (tonumber(amount) or 0) < 0 then return end
		return original(self, amount, ...)
	end
	body.changeHealth = wrapper
	bench.invulnerable = { body = body, own = own, wrapper = wrapper }
end

local function invulnerable()
	setInvulnerable(not bench.invulnerable)
	return true, bench.invulnerable and tr('ds_bench_on', 'On') or tr('ds_bench_off', 'Off')
end

local function killAll(owner)
	local list = {}
	for i, z in ipairs(owner.zombies) do list[i] = z.actor end
	for _, body in ipairs(owner.rising and owner.rising.bodies or {}) do list[#list + 1] = body.npc end
	if #list == 0 then return false, tr('ds_bench_nobody', 'No zombie alive') end
	for _, npc in ipairs(list) do
		local ok, err = pcall(npc.die, npc, player())
		if not ok then dlog('mort ERREUR : ' .. tostring(err)) end
	end
	return true
end

--- Le corps au sol le plus proche se relève ; sans corps, le zombie le plus proche tombe d'abord.
-- Sur ANTIDOTE, ce peut être un corps de la carte : le joueur est posé à côté.
local function rise(owner)
	if not owner.rising then return needs(tr('ds_mutator_rising_name', 'Rising Dead')) end
	local kind = owner.rising:forceNearest()
	if not kind then return false, tr('ds_bench_nobody', 'No zombie alive') end
	if kind == 'carte' then
		local bodies = owner.rising.bodies
		local x, y = bodies[#bodies].npc:getCenter()
		nextTo(owner, x, y, 90)
	end
	return true
end

--- ANTIDOTE : pose le joueur au lieu du prochain appel de Steve, qui garde ses règles
-- (scripts/radio.lua), sauf l'attente des cinématiques.
local function radioCall(owner)
	if not (owner.radio and owner.radio.run) then
		return false, tr('ds_bench_antidote', 'On the ANTIDOTE map only')
	end
	local found = cutscene:hasPlayedCutsceneID(radio.FOUND) and true or false
	for _, call in ipairs(owner.radio.run.calls) do
		if (call.back == true) == found and not dialogueHandler:getDialoguePlayed(call.id) then
			nextTo(owner, (call.x0 + call.x1) / 2, (call.y0 + call.y1) / 2, 0)
			-- Les cinématiques sautées en route passeraient pour « à venir » et retiendraient l'appel.
			owner.radio.run.scenes = {}
			return true, tr('ds_bench_calm', 'It starts once no zombie is chasing you')
		end
	end
	return false, tr('ds_bench_no_call', 'Every call was already played')
end

local function checkbox(name)
	return function() return bench[name] and '[x] ' or '[ ] ' end
end

--- Neuf situations par page au plus : une touche chacune.
test_bench.PAGES = {
	{ key = 'ds_bench_page_zombies', title = 'Zombies',
		{ key = 'ds_bench_normal', name = 'One normal zombie', run = single, category = 'normal' },
		{ key = 'ds_bench_sprinter', name = 'One sprinter', run = single, category = 'sprinter' },
		{ key = 'ds_bench_tank', name = 'One tank', run = single, category = 'tank' },
		{ key = 'ds_bench_spitter', name = 'One thrower', run = single, category = 'spitter' },
		{ key = 'ds_bench_exploder', name = 'One exploder', run = single, category = 'exploder' },
		{ key = 'ds_bench_screamer', name = 'One screamer', run = single, category = 'screamer' },
		{ key = 'ds_bench_group', name = 'Group of 10', run = crowd, count = 10 },
		{ key = 'ds_bench_crowd', name = 'Crowd of 30', run = crowd, count = 30 },
		{ key = 'ds_bench_door', name = 'Closed door, three zombies behind', run = door },
	},
	{ key = 'ds_bench_page_waves', title = 'Waves',
		{ key = 'ds_bench_rush', name = 'Special wave: rush', run = specialWave, kind = 'rush' },
		{ key = 'ds_bench_fog', name = 'Special wave: fog', run = specialWave, kind = 'fog' },
		{ key = 'ds_bench_silent', name = 'Special wave: silent', run = specialWave, kind = 'silent' },
		{ key = 'ds_bench_static', name = 'Special wave: goggle static', run = specialWave, kind = 'static' },
		{ key = 'ds_bench_tanks', name = 'Special wave: tanks', run = specialWave, kind = 'tanks' },
		{ key = 'ds_bench_bonus', name = 'Bonus window', run = bonusWindow },
		{ key = 'ds_bench_supply', name = 'Supply drop', run = supply },
		{ key = 'ds_bench_hold', name = 'Hold the next wave', run = holdWaves, prefix = checkbox('hold') },
	},
	{ key = 'ds_bench_page_states', title = 'Infection, battery, Breakthrough, radio',
		{ key = 'ds_bench_infection_25', name = 'Infection at 25 %', run = infect, level = 25 },
		{ key = 'ds_bench_infection_50', name = 'Infection at 50 %', run = infect, level = 50 },
		{ key = 'ds_bench_infection_75', name = 'Infection at 75 %', run = infect, level = 75 },
		{ key = 'ds_bench_infection_100', name = 'Infection at 100 %', run = infect, level = 100 },
		{ key = 'ds_bench_battery_20', name = 'Goggle battery at 20 %', run = drain, level = 0.2 },
		{ key = 'ds_bench_battery_0', name = 'Goggle battery at 0 %', run = drain, level = 0 },
		{ key = 'ds_bench_step', name = 'Breakthrough: go to the step', run = function(o) return escapeTo(o, true) end },
		{ key = 'ds_bench_exit', name = 'Breakthrough: go to the exit', run = function(o) return escapeTo(o, false) end },
		{ key = 'ds_bench_radio', name = 'Antidote: next radio call', run = radioCall },
	},
	{ key = 'ds_bench_page_help', title = 'Player',
		{ key = 'ds_bench_ammo', name = 'Full ammo', run = fillAmmo },
		{ key = 'ds_bench_health', name = 'Full health', run = heal },
		{ key = 'ds_bench_invulnerable', name = 'Invulnerable player', run = invulnerable, prefix = checkbox('invulnerable') },
		{ key = 'ds_bench_kill', name = 'Kill every zombie', run = killAll },
		{ key = 'ds_bench_rise', name = 'A dead zombie gets back up', run = rise },
	},
}

-- ---------------------------------------------------------------------------
-- Choix et réponse
-- ---------------------------------------------------------------------------
local function choose(owner, situation)
	local name = tr(situation.key, situation.name)
	local before = bench.last
	bench.last = name
	local ok, done, detail = pcall(situation.run, owner, situation)
	if not ok then
		dlog(name .. ' ERREUR : ' .. tostring(done))
		done, detail = false, tr('ds_bench_error', 'It failed: see the report')
	end
	if done then
		dlog('situation : ' .. name)
		say(name, detail or tr('ds_bench_done', 'F2 if it works, F4 if it does not'))
	else
		bench.last = before
		say(name, detail, true)
	end
end

local function answer(good)
	local owner = bench.owner
	if not bench.last then
		return say(tr('ds_bench_title', 'TEST BENCH'), tr('ds_bench_nothing', 'Choose a situation first (F3)'), true)
	end
	local detail = string.format('vague %s, %d zombies',
		tostring(owner.director and owner.director.wave or '-'), #owner.zombies)
	local kept = run_report.answer(bench.last, good, detail)
	local verdict = good and tr('ds_bench_good', 'Noted: works') or tr('ds_bench_bad', 'Noted: problem')
	say(verdict, kept and bench.last or tr('ds_bench_lost', 'Not saved: the report is off'), not good or not kept)
end

-- ---------------------------------------------------------------------------
-- Fenêtre
-- ---------------------------------------------------------------------------
--- Ouverte par update(), comme la fenêtre de bonus ; les touches ne font que la demander.
local function open(owner, index)
	local page = test_bench.PAGES[index]
	local labels = {}
	for i, situation in ipairs(page) do
		labels[i] = (situation.prefix and situation.prefix() or '') .. tr(situation.key, situation.name)
	end
	local mine = bench
	local function turn(by)
		mine.window:close()
		mine.page = (index - 1 + by) % #test_bench.PAGES + 1
	end
	mine.window = bonus_window.open({
		labels = labels,
		title = string.format('%s %d/%d - %s', tr('ds_bench_title', 'TEST BENCH'), index,
			#test_bench.PAGES, tr(page.key, page.title)),
		hint = tr('ds_bench_keys', 'Number pad, or arrows and Enter. Left and right: other pages. Escape: close.'),
		onPick = function(choice) mine.choice = page[choice] end,
		onClosed = function()
			mine.window = nil
			owner:holdGame(false)
		end,
		onKey = function(key)
			if key == 'left' then turn(-1)
			elseif key == 'right' then turn(1)
			elseif key == 'escape' or key == test_bench.OPEN_KEY then mine.window:close()
			else return false end
			return true
		end,
	})
	if mine.window then owner:holdGame(true) else dlog('fenetre impossible') end
end

local function onKeyPress(_, key)
	if not bench then return false end
	if key == test_bench.OPEN_KEY then
		if bonus_window.canOpen() then bench.page = 1 end
	elseif key == test_bench.GOOD_KEY or key == test_bench.BAD_KEY then
		answer(key == test_bench.GOOD_KEY)
	else
		return false
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Vie du banc
-- ---------------------------------------------------------------------------
local function start(owner)
	bench = { owner = owner, world = owner.currentWorldObj, handler = {
		handleKeyPress = function(self, key)
			local ok, used = pcall(onKeyPress, self, key)
			if not ok then dlog('touche ERREUR : ' .. tostring(used)) end
			return ok and used
		end,
		handleKeyRelease = function() return false end,
	} }
	inputService:addHandler(bench.handler, test_bench.INPUT_DEPTH)
	say(tr('ds_bench_title', 'TEST BENCH'), tr('ds_bench_ready', 'F3: choose a situation'))
end

--- Fin de partie : touches, fenêtre et santé rendues au jeu. Idempotent.
function test_bench.stop()
	if not bench then return end
	if bench.window then bench.window:close() end
	pcall(setInvulnerable, false)
	pcall(inputService.removeHandler, inputService, bench.handler)
	bench = nil
end

--- Un zombie par image, comme les endormis : trente d'un coup figeraient le jeu.
local function stepQueue(owner)
	local queue = bench.queue
	if not queue then return end
	local item = table.remove(queue, 1)
	if item then
		local entry = owner:spawnZombieAt(item.category, item.x, item.y)
		if entry then
			entry.ambient = true -- hors de la vague : sa mort ne la fait pas avancer
			queue.placed = queue.placed + 1
		end
		return
	end
	bench.queue = nil
	if queue.placed < queue.wanted then
		say(queue.title, string.format(tr('ds_bench_placed', 'Only %d of %d placed'), queue.placed, queue.wanted), true)
	end
end

local function stepWave(owner)
	local director, force = owner.director, bench.force
	if not director then return end
	local waiting = director.state == STATE.PREPARATION or director.state == STATE.INTERMISSION
	if force and not waiting and (force.special or director.state == STATE.GAME_OVER) then
		if director.special == force.special then director.special = force.original end
		bench.force = nil
	elseif force and waiting and not force.special then
		local cfg = director.special and director.special.cfg or config.specialWaves
		local kinds, tanks = {}, setmetatable({}, { __index = cfg.tanks or {} })
		for _, kind in ipairs(special_waves.KINDS) do kinds[kind] = kind == force.kind end
		tanks.minWave = math.min((cfg.tanks or {}).minWave or 10, director.wave + 1)
		force.original = director.special
		force.special = special_waves.new(setmetatable({ every = 1, kinds = kinds, tanks = tanks },
			{ __index = cfg }), owner.rng)
		director.special, director.plan, director.timer = force.special, nil, 5
		if owner.bonus then owner.bonus.pending = nil end -- pas de fenêtre avant elle
	elseif bench.hold and waiting and not force then
		director.timer = math.max(director.timer, HOLD_TIME)
	end
end

local function step(owner)
	if not owner.modeActive then return end
	if not bench then start(owner) end
	if bench.choice then
		local situation = bench.choice
		bench.choice = nil
		choose(owner, situation)
	end
	stepQueue(owner)
	stepWave(owner)
	if bench.page and bonus_window.canOpen() then
		local page = bench.page
		bench.page = nil
		open(owner, page)
	end
end

--- À chaque image de la partie, après le mod.
function test_bench.update(owner)
	local ok, err = pcall(step, owner)
	if ok then return end
	dlog('ERREUR : ' .. tostring(err))
	if bench then bench.queue, bench.force, bench.page = nil, nil, nil end
end

function test_bench.current() return bench end

return test_bench
