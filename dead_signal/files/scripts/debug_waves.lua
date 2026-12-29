-- DEAD SIGNAL — mutator « Debug » sur QUARANTAINE (Vagues et « Ravitaillement éloigné ») :
-- changer de phase.
--
--   Page suivante / Page précédente : vague suivante / précédente, lancée aussitôt.
--   Fin : jour -> soir -> nuit (la vague) -> jour.
--   Début (« Origine ») : menu — vague au choix, jour suivant, les trois boss, objectif
--   extérieur, ferraille, kits, munitions.
--
-- Le terrain est vidé à chaque changement de phase, sans kill ni récompense, puis le
-- directeur est replacé (wave_director:jumpTo) : la suite (endormis, vague spéciale, boss,
-- fusil, directions d'attaque) se déroule comme en jeu.
--
-- Rien n'est sauvegardé. Une partie où l'on a sauté n'enregistre pas de record (director.debugged).
-- Les ennemis de la carte convertis (z.converted) ne sont pas retirés.
local debug_waves = {}

local config = require('scripts/config')
local log = require('scripts/log')
local wave_director = require('scripts/wave_director')

debug_waves.NEXT, debug_waves.PREVIOUS = 'pagedown', 'pageup'
debug_waves.MOMENT, debug_waves.MENU = 'end', 'home'
debug_waves.INPUT_DEPTH = 390
debug_waves.START = 1.5   -- s avant la vague : le temps d'annoncer les directions
debug_waves.DUSK = 5      -- s restantes « au soir », sans « Ravitaillement éloigné »
debug_waves.SCRAP = 100
debug_waves.STEPS = { -10, -5, -1, 1, 5, 10 }

local state = nil -- { owner, world, handler, pending, menu, wave, window }

local function dlog(msg) log.write('[Debug] ' .. tostring(msg)) end
local function tr(key, default) return _T and _T(key, default) or default end

local function say(text)
	require('scripts/hud').message(text, 3)
end

local function inWave(d)
	return d.state == wave_director.STATE.SPAWNING or d.state == wave_director.STATE.COMBAT
end

--- Numéro de la vague en cours, ou de celle qui se prépare.
function debug_waves.current(d)
	return inWave(d) and d.wave or d.wave + 1
end

--- « Jour 3 », « Soir 3 » ou « Nuit 3 ».
local function duskSeconds(owner)
	return owner.scavenge and config.farDays.dusk or debug_waves.DUSK
end

function debug_waves.moment(owner)
	local d = owner.director
	if inWave(d) then return 'night' end
	return (d.timer or 0) > duskSeconds(owner) and 'day' or 'dusk'
end

local MOMENTS = {
	day = { 'ds_dbg_day', 'Day %d' }, dusk = { 'ds_dbg_dusk', 'Dusk %d' },
	night = { 'ds_dbg_night', 'Night %d (wave)' },
}

local function phaseName(owner)
	local text = MOMENTS[debug_waves.moment(owner)]
	return string.format(tr(text[1], text[2]), debug_waves.current(owner.director))
end

-- ---------------------------------------------------------------------------
-- Changer de phase
-- ---------------------------------------------------------------------------

--- Retire les zombies du mod : ni mort, ni kill, ni butin.
function debug_waves.clearField(owner)
	-- Crachats, mèches et cris en cours d'abord, tant que leurs auteurs existent.
	for _, name in ipairs({ 'spitter', 'exploder', 'screamer' }) do
		if owner[name] then pcall(owner[name].reset, owner[name]) end
	end
	if owner.rising then pcall(owner.rising.stop, owner.rising) end
	owner.rising = nil
	local kept = {}
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		if z.converted then
			kept[#kept + 1] = z
		elseif npc then
			if owner.horde then owner.horde:forget(npc) end
			if owner.aiTracker then owner.aiTracker:forget(npc) end
			local ok, err = pcall(function() npc:remove() end)
			if not ok then dlog('zombie non retiré : ' .. tostring(err)) end
		end
	end
	owner.zombies = kept
	owner.sleeperQueue, owner.reachable, owner.surround = {}, nil, nil
	if owner.boss then owner.boss.active, owner.boss.pending = {}, nil end
	if owner.special then
		owner.special.kind, owner.special.next, owner.special.announced = nil, nil, false
	end
	if owner.bonus then owner.bonus.pending = nil end
end

--- @param moment 'day' | 'dusk' | 'night'
function debug_waves.goTo(owner, wave, moment)
	local d, far = owner.director, owner.scavenge ~= nil
	wave = math.max(1, math.floor(wave))
	local timer
	if moment == 'night' then
		timer = debug_waves.START
	elseif moment == 'dusk' then
		timer = duskSeconds(owner) / 2
	elseif wave == 1 then
		timer = far and config.farDays.firstDay or config.waves.preparationTime
	else
		timer = far and config.farDays.day or config.waves.intermissionTime
	end
	debug_waves.clearField(owner)
	d:jumpTo(wave, timer)
	d.debugged = true
	owner.waveDirectional, owner.waveAngle = false, nil
	if far then require('scripts/far_days').debugMorning(owner, wave) end
	dlog('phase : ' .. moment .. ', vague ' .. wave)
end

local function step(owner, delta)
	local d = owner.director
	-- précédente : depuis la préparation de la vague n, c'est la n - 1
	local wave = delta > 0 and d.wave + 1 or debug_waves.current(d) - 1
	debug_waves.goTo(owner, wave, 'night')
	say(string.format(tr('ds_dbg_wave', 'Wave %d'), math.max(1, wave)))
end

local function cycle(owner)
	local moment, wave = debug_waves.moment(owner), debug_waves.current(owner.director)
	local nextMoment = moment == 'day' and 'dusk' or moment == 'dusk' and 'night' or 'day'
	debug_waves.goTo(owner, wave, nextMoment)
	say(phaseName(owner))
end

-- ---------------------------------------------------------------------------
-- Actions du menu
-- ---------------------------------------------------------------------------

local function addKits(owner)
	local turrets = require('scripts/turrets')
	local t = turrets.getState()
	if not t then return end
	for _, kind in ipairs(turrets.KINDS) do t.stock[kind] = t.stock[kind] + 1 end
	say(tr('ds_dbg_kits_done', 'One turret kit of each kind'))
end

local function addScrap()
	local total = require('scripts/turrets').addScrap(debug_waves.SCRAP)
	if total then say(string.format(tr('ds_turret_scrap', 'SCRAP %d'), total)) end
end

local function refill(owner)
	local player = getPlayerActor()
	local ids = { config.ammo.pistolAmmoID }
	if owner.shotgunGiven then ids[2] = config.ammo.shotgunAmmoID end
	for _, id in ipairs(ids) do
		local free = tonumber(player:getFreeAmmo(id)) or 0
		if free > 0 then player:giveAmmo(id, free) end
	end
	require('scripts/boss').giveMolotovs(2)
	owner:syncEconomyFromGame()
	say(tr('ds_dbg_ammo_done', 'Ammunition and Molotovs refilled'))
end

local function summon(owner, id)
	owner.director.debugged = true
	if require('scripts/boss').summon(owner, id) then
		say(tr('ds_dbg_boss_done', 'Boss on its way'))
	end
end

local function goToObjective(owner)
	local far_days = require('scripts/far_days')
	local o = far_days.debugObjective(owner)
	if not o then return say(tr('ds_dbg_no_objective', 'No outside objective available yet')) end
	local player = getPlayerActor()
	local x = o.x + config.farDays.radius + 16 -- juste hors du cercle : le travail attend
	player:setPos(x, o.y)
	camera:clearCameraApproachActions()
	camera:setPosition(x, o.y, true, true)
end

local function completeObjective(owner)
	if not require('scripts/far_days').debugComplete(owner) then
		say(tr('ds_dbg_no_objective', 'No outside objective available yet'))
	end
end

--- Les entrées d'une page du menu : { texte, action(owner) } ou { texte, page = nom }.
function debug_waves.entries(owner, page)
	local list = {}
	local function add(label, action, nextPage) list[#list + 1] = { label = label, run = action, page = nextPage } end
	if page == 'wave' then
		local wave = state.wave
		for _, delta in ipairs(debug_waves.STEPS) do
			add(string.format('%+d', delta), function() state.wave = math.max(1, state.wave + delta) end, 'wave')
		end
		add(string.format(tr('ds_dbg_start', 'Start wave %d'), wave),
			function(o) debug_waves.goTo(o, wave, 'night') end)
		add(string.format(tr('ds_dbg_goday', 'Go to day %d'), wave),
			function(o) debug_waves.goTo(o, wave, 'day') say(phaseName(o)) end)
		add(tr('ds_dbg_back', 'Back'), nil, 'main')
	elseif page == 'boss' then
		local boss = require('scripts/boss')
		for _, def in ipairs(require('scripts/boss_data').list) do
			add(boss.text(def, 'name'), function(o) summon(o, def.id) end)
		end
		add(tr('ds_dbg_back', 'Back'), nil, 'main')
	else
		add(tr('ds_dbg_choose', 'Choose a wave...'),
			function(o) state.wave = debug_waves.current(o.director) end, 'wave')
		add(tr('ds_dbg_nextday', 'Next day'), function(o)
			debug_waves.goTo(o, debug_waves.current(o.director) + 1, 'day')
			say(phaseName(o))
		end)
		add(tr('ds_dbg_boss', 'Summon a boss...'), nil, 'boss')
		if owner.scavenge then
			add(tr('ds_dbg_objective', 'Go to the outside objective (next one)'), goToObjective)
			add(tr('ds_dbg_complete', 'Complete the objective'), completeObjective)
		end
		add(string.format(tr('ds_dbg_scrap', '+%d scrap'), debug_waves.SCRAP), addScrap)
		add(tr('ds_dbg_kits', '+1 turret kit of each kind'), addKits)
		add(tr('ds_dbg_ammo', 'Refill ammunition and Molotovs'), refill)
		add(tr('ds_dbg_close', 'Close'), function() end)
	end
	return list
end

local function openMenu(owner, page)
	local bonus_window = require('scripts/bonus_window')
	local entries, labels = debug_waves.entries(owner, page), {}
	for i, entry in ipairs(entries) do labels[i] = entry.label end
	local title = 'DEBUG — ' .. (page == 'wave'
		and string.format(tr('ds_dbg_wave', 'Wave %d'), state.wave) or phaseName(owner))
	local mine = state
	local window = bonus_window.open({
		labels = labels, title = title, guard = 0,
		hint = tr('ds_dbg_menu_hint', 'Arrows and Enter, or click.'),
		onPick = function(index)
			local entry = entries[index]
			-- Tout se fait à la prochaine image, une fois la fenêtre fermée et le jeu reparti.
			mine.pending = function(o)
				if entry.run then entry.run(o) end
				if entry.page then mine.menu = entry.page end
			end
		end,
		onClosed = function()
			mine.window = nil
			mine.owner:holdGame(false)
		end,
	})
	if not window then return end
	state.window = window
	owner:holdGame(true)
end

-- ---------------------------------------------------------------------------
-- Aide à l'écran, touches, vie
-- ---------------------------------------------------------------------------
-- L'invite du jeu, en bas à gauche. Les touches ne sont montrées que si elles sont prises.
local invites = require('scripts/key_prompts').new('phases')

local function help(owner)
	local director = owner.director
	if owner.playerDead or not director or director.state == wave_director.STATE.GAME_OVER
		or not require('scripts/bonus_window').canOpen() then return invites:show({}) end
	invites:show({ { screen = 'left', rows = {
		{ false, 'DEBUG  ' .. phaseName(owner) },
		{ 'PGUP', tr('ds_dbg_prev', 'Previous wave') },
		{ 'PGDN', tr('ds_dbg_next', 'Next wave') },
		{ 'END', tr('ds_dbg_moment', 'Day / dusk / night') },
		{ 'HOME', tr('ds_dbg_menu', 'Menu') },
	} } })
end

local ACTIONS = {
	[debug_waves.NEXT] = function(o) step(o, 1) end,
	[debug_waves.PREVIOUS] = function(o) step(o, -1) end,
	[debug_waves.MOMENT] = cycle,
	[debug_waves.MENU] = function() state.menu = 'main' end,
}

local function start(owner)
	state = { owner = owner, world = game.worldObject, wave = 1 }
	state.handler = {
		handleKeyPress = function(_, key)
			local action = ACTIONS[key]
			if not (action and state) then return false end
			-- Menu de pause, dialogue ou autre fenêtre : la touche n'est pas prise.
			local ok, free = pcall(require('scripts/bonus_window').canOpen)
			if not (ok and free) then return false end
			state.pending = action -- à la prochaine image de jeu
			return true
		end,
		handleKeyRelease = function() return false end,
	}
	inputService:addHandler(state.handler, debug_waves.INPUT_DEPTH)
end

--- Fin du mode Debug ou de la partie : touches et fenêtre rendues. Idempotent.
function debug_waves.stop()
	local old = state
	state = nil
	invites:clear()
	if not old then return end
	pcall(function() inputService:removeHandler(old.handler) end)
	if old.window then pcall(old.window.close, old.window) end
end

--- Vagues sur les deux maps QUARANTAINE, ou « Ravitaillement éloigné » (comme les tourelles).
function debug_waves.wanted(owner)
	return owner.director ~= nil and (config.isQuarantineMap(owner.currentMapID) or owner.scavenge ~= nil)
end

--- Une image, mode Debug actif. Une panne ne touche ni à la partie ni à l'immortalité.
function debug_waves.update(owner)
	if not debug_waves.wanted(owner) then return debug_waves.stop() end
	local ok, err = pcall(function()
		if state and (state.owner ~= owner or state.world ~= game.worldObject) then debug_waves.stop() end
		if not state then start(owner) end
		local shown, why = pcall(help, owner)
		if not shown and why ~= debug_waves.helpError then
			debug_waves.helpError = why
			dlog('aide ERREUR : ' .. tostring(why))
		end
		if owner.playerDead or owner.director.state == wave_director.STATE.GAME_OVER then
			state.pending, state.menu = nil, nil
			return
		end
		local action = state.pending
		state.pending = nil
		if action then action(owner) end
		if state and state.menu and require('scripts/bonus_window').canOpen() then
			local page = state.menu
			state.menu = nil
			openMenu(owner, page)
		end
	end)
	if not ok and err ~= debug_waves.lastError then
		debug_waves.lastError = err
		dlog('phases ERREUR : ' .. tostring(err))
	end
end

return debug_waves
