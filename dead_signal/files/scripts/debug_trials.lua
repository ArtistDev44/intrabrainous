-- DEAD SIGNAL — mutator « Debug » : menu d'essais et compteur de fluidité.
--
-- Suppr (F6 si le joueur a attribué Suppr dans le jeu) ouvre le menu, sur toute carte en mode
-- Zombie ; puis une touche par essai (lettres à la même place en AZERTY et en QWERTY), ou les
-- chiffres, les flèches et Entrée de la fenêtre. Chaque essai dit à l'écran ce qu'on doit voir,
-- ou pourquoi il est impossible ici. Les essais appellent les règles du mod
-- (window_vault.find, bite.force...), aucune n'est recopiée.
--
-- Drone abattu : le mod Drone, s'il est là, publie game.modDrone (la table `game` est la seule
-- chose que deux mods partagent). Sans lui, l'entrée n'existe pas.
--
-- Feu : les mêmes appels que la chute d'un cocktail du jeu (objects/molotov_thrown.lua :
-- fire_spreading, makeRoot, setAttacker, getSpreadStartPos, onSpread, startSpreading).
--
-- Compteur : images par seconde et pire image des 5 dernières secondes, zombies actifs ; écrit
-- au journal toutes les 5 s.
local debug_trials = {}

local config = require('scripts/config')
local log = require('scripts/log')

debug_trials.KEY, debug_trials.SPARE_KEY = 'delete', 'f6'
debug_trials.INPUT_DEPTH = 390
debug_trials.WINDOW = 5      -- s mesurées
debug_trials.GAP = 1         -- s : au-delà, pause ou chargement ; image ignorée
debug_trials.SHOW = 6        -- s : durée du texte d'un essai
debug_trials.BOTTOM = 0.47   -- bas des invites, au-dessus de celles des phases et séquences
debug_trials.FIRE = 100      -- px entre le joueur et le feu

local state = nil -- { owner, world, handler, pending, ask, window, frozen, bite, boss, fps }

local function dlog(msg) log.write('[Debug] ' .. tostring(msg)) end
local function tr(key, default) return _T and _T(key, default) or default end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function say(text, danger)
	dlog('essai : ' .. text)
	require('scripts/hud').message(text, debug_trials.SHOW, nil, { danger = danger == true })
end

local function cannot(key, default)
	say(tr('ds_trial_cannot', 'Not possible here') .. ' : ' .. tr(key, default), true)
end

-- ---------------------------------------------------------------------------
-- Places
-- ---------------------------------------------------------------------------
local function dist(x1, y1, x2, y2) return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) end

local function walkable(x, y) return require('scripts/global_mode').isWalkable(x, y) end

local function movePlayer(owner, x, y)
	local player = getPlayerActor()
	local px, py = owner:getPlayerPos()
	local ox, oy = player:getPos()
	player:setPos(x + ox - px, y + oy - py)
	if camera then
		camera:clearCameraApproachActions()
		camera:setPosition(x, y, true, true)
	end
end

--- Le sol libre et accessible dont l'écart au joueur est le plus proche de `wanted`.
local function spot(owner, wanted)
	local px, py = owner:getPlayerPos()
	local best, gap
	for _, p in ipairs(px and require('scripts/global_mode').reachablePoints(px, py) or {}) do
		local off = math.abs(dist(p.x, p.y, px, py) - wanted)
		if not gap or off < gap then best, gap = p, off end
	end
	return best
end

--- @return nombre de zombies posés ; hors de la vague : leur mort ne la fait pas avancer
local function spawn(owner, category, places)
	local placed = 0
	for _, p in ipairs(places) do
		local entry = owner:spawnZombieAt(category, p.x, p.y)
		if entry then
			entry.ambient = true
			placed = placed + 1
		end
	end
	return placed
end

--- Des places côte à côte : la première, puis de part et d'autre si le sol le permet.
local function abreast(x, y, sx, sy, gap, count)
	local list = { { x = x, y = y } }
	for _, side in ipairs({ 1, -1, 2, -2 }) do
		local px, py = x + sx * side * gap, y + sy * side * gap
		if #list < count and walkable(px, py) then list[#list + 1] = { x = px, y = py } end
	end
	return list
end

-- ---------------------------------------------------------------------------
-- Essais
-- ---------------------------------------------------------------------------
local function thaw(owner)
	state.frozen = nil
	local anim = require('scripts/zombie_anim')
	for _, z in ipairs(owner.zombies or {}) do
		if z.debugFrozen then
			anim.stun(z.actor, nil)
			z.debugFrozen = nil
		end
	end
end

--- Zombies figés : tenus sur place à chaque image, les nouveaux aussi.
local function hold(owner)
	local anim = require('scripts/zombie_anim')
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		if npc then
			if not z.debugFrozen then
				local x, y = try(npc, 'getCenter')
				if x then z.debugFrozen = { x = x, y = y } end
			end
			local at = z.debugFrozen
			if at then
				anim.stun(npc, 0.3, at.x, at.y)
				try(npc, 'setPos', at.x, at.y)
				try(npc, 'setVelocity', 0, 0)
			end
		end
	end
end

local function freeze(owner)
	if state.frozen then
		thaw(owner)
		return say(tr('ds_trial_thaw', 'Zombies free again: they move and attack'))
	end
	state.frozen = true
	hold(owner)
	say(tr('ds_trial_frozen', 'Zombies frozen: they stay put and do not strike. Press G again to free them'))
end

local BITE_SEEN = 'A zombie jumps on your back: press melee 3 times to throw it off'

local function bite(owner)
	thaw(owner)
	if not config.bite.enabled then return cannot('ds_trial_no_bite', 'the bite is turned off') end
	local module = require('scripts/bite')
	if module.getState() then return cannot('ds_trial_biting', 'a bite is already under way') end
	if module.force(owner) then return say(tr('ds_trial_bite', BITE_SEEN)) end
	local place = spot(owner, 80)
	if not place or spawn(owner, 'normal', { place }) == 0 then
		return cannot('ds_trial_no_place', 'no free spot near you')
	end
	state.bite = 2 -- s : le temps qu'il soit prêt à mordre
end

local function retryBite(owner, dt)
	state.bite = state.bite - dt
	if require('scripts/bite').force(owner) then
		state.bite = nil
		say(tr('ds_trial_bite', BITE_SEEN))
	elseif state.bite <= 0 then
		state.bite = nil
		cannot('ds_trial_bite_no', 'no zombie could reach your back: move to an open spot and try again')
	end
end

--- Une vitre que window_vault choisit, près d'une porte fermée si possible.
local function windowSetup(owner, world)
	local window_vault = require('scripts/window_vault')
	local c = window_vault.survey(world)
	if not c or #c.frames == 0 then return nil, 0 end
	local r = window_vault.reader(c)
	local px, py = owner:getPlayerPos()
	local list = {}
	for _, cell in ipairs(c.frames) do
		local x, y = r.center(cell[1], cell[2])
		local door = false
		for _, object in ipairs(c.doors) do
			if not object.opened and object.x and dist(object.x, object.y, x, y) <= 200 then
				door = true
				break
			end
		end
		list[#list + 1] = { x = x, y = y, door = door, d = dist(x, y, px, py) }
	end
	table.sort(list, function(a, b)
		if a.door ~= b.door then return a.door end
		return a.d < b.d
	end)
	local found, tries = nil, 0
	for _, frame in ipairs(list) do
		for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
			local zx, zy = frame.x - d[1] * 70, frame.y - d[2] * 70
			local tx, ty = frame.x + d[1] * 90, frame.y + d[2] * 90
			if walkable(zx, zy) and walkable(tx, ty) then
				local way = window_vault.find(world, zx, zy, tx, ty)
				tries = tries + 1
				if way then
					local setup = { zx = zx, zy = zy, tx = tx, ty = ty, sx = -d[2], sy = d[1],
						door = way.why == 'porte fermee sur le chemin' }
					if setup.door then return setup end
					found = found or setup
				end
				if tries >= 40 then return found, #list end
			end
		end
	end
	return found, #list
end

local function window(owner)
	thaw(owner)
	if not config.window.enabled then return cannot('ds_trial_no_vault', 'turned off in the settings') end
	local setup, count = windowSetup(owner, game.worldObject)
	if not setup then
		if count == 0 then return cannot('ds_trial_no_window', 'no window on this map') end
		return cannot('ds_trial_no_window_way', 'no window can be jumped through on this map')
	end
	movePlayer(owner, setup.tx, setup.ty)
	if spawn(owner, 'normal', abreast(setup.zx, setup.zy, setup.sx, setup.sy, 24, 2)) == 0 then
		return cannot('ds_trial_no_place', 'no free spot near you')
	end
	if setup.door then
		say(tr('ds_trial_window_door', 'Closed door and window: the zombie breaks the glass and dives through'))
	else
		say(tr('ds_trial_window', 'A zombie breaks the glass and dives through the window'))
	end
end

local function ignite(x, y)
	local fire
	local ok, err = pcall(function()
		fire = objects.create('fire_spreading')
		fire:makeRoot()
		fire:setAttacker(getPlayerActor())
		local sx, sy = fire:getSpreadStartPos(x, y)
		x, y = sx or x, sy or y
		fire:setPos(x, y)
		fire:assignID()
		fire:onSpread(fire)
		fire:onPlacedIntoMap()
		fire:startSpreading()
	end)
	if not ok then
		dlog('feu ERREUR : ' .. tostring(err))
		return false
	end
	pcall(function() sound:playWorld('molotov_explode', nil, x, y) end)
	return true
end

local function fire(owner)
	thaw(owner)
	local anim = require('scripts/zombie_anim')
	local px, py = owner:getPlayerPos()
	local view = math.rad(tonumber(try(getPlayerActor(), 'getViewAngle')) or 0)
	for _, turn in ipairs({ 0, 0.8, -0.8, 1.6, -1.6, 3.14 }) do
		local vx, vy = math.cos(view + turn), math.sin(view + turn)
		local x, y = px + vx * debug_trials.FIRE, py + vy * debug_trials.FIRE
		if walkable(x, y) and anim.clearLine(px, py, x, y) then
			if not ignite(x, y) then return cannot('ds_trial_no_fire', 'the game refused the fire (see the log)') end
			local bx, by = px + vx * 200, py + vy * 200
			if walkable(bx, by) then spawn(owner, 'normal', abreast(bx, by, -vy, vx, 30, 3)) end
			require('scripts/boss').giveMolotovs(2)
			return say(tr('ds_trial_fire', 'Fire spreads in front of you; zombies crossing it burn. 2 Molotovs given'))
		end
	end
	cannot('ds_trial_no_place', 'no free spot near you')
end

local function drone()
	local mod = game.modDrone
	if not mod then return cannot('ds_trial_no_drone', 'the Drone mod is not loaded') end
	local ok, done, why = pcall(mod.crashTest)
	if ok and done then
		return say(tr('ds_trial_drone', 'The drone takes off, then is shot down: explosion, then static'))
	end
	if not ok then dlog('drone ERREUR : ' .. tostring(done)) end
	if why == 'equip' then return cannot('ds_trial_drone_equip', 'equip the drone first') end
	cannot('ds_trial_drone_busy', 'you cannot fly the drone right now')
end

--- Vague « For Supplies » (config.supplies.waves, bien plus nombreuse), lancée aussitôt.
local function wave(owner)
	thaw(owner)
	local director = owner.director
	if not director then return cannot('ds_trial_no_waves', 'needs the Waves modifier') end
	local wave_director = require('scripts/wave_director')
	if director.cfg.budgetSlope ~= config.supplies.waves.budgetSlope then
		director.cfg = wave_director.merged(director.cfg, config.supplies.waves)
	end
	local debug_waves = require('scripts/debug_waves')
	local n = debug_waves.current(director)
	debug_waves.goTo(owner, n, 'night')
	say(string.format(tr('ds_trial_wave', 'Big wave %d starts: %d infected, %d alive at most. Watch the counter'),
		n, wave_director.budgetForWave(director.cfg, n), wave_director.maxAliveForWave(director.cfg, n)))
end

local function boss(owner)
	thaw(owner)
	if not owner.director then return cannot('ds_trial_no_waves', 'needs the Waves modifier') end
	local module, list = require('scripts/boss'), require('scripts/boss_data').list
	state.boss = (state.boss or 0) % #list + 1
	owner.director.debugged = true
	if not module.summon(owner, list[state.boss].id) then
		return cannot('ds_trial_no_boss', 'no boss can arrive')
	end
	say(module.text(list[state.boss], 'name') .. ' — ' .. tr('ds_trial_boss',
		'arrives from a wave entry point, with 2 Molotovs for you. Again: the next boss'))
end

local function explosive(owner)
	thaw(owner)
	if not require('scripts/zombie_types').classFor('exploder') then
		return cannot('ds_trial_no_exploder', 'the exploder is not available')
	end
	local place = spot(owner, 240)
	if not place or spawn(owner, 'exploder', { place }) == 0 then
		return cannot('ds_trial_no_place', 'no free spot near you')
	end
	say(tr('ds_trial_explosive', 'An exploder runs at you, swells and bursts into spores'))
end

--- key : lettres à la même place en AZERTY et en QWERTY. Neuf au plus (la fenêtre).
debug_trials.TRIALS = {
	{ key = 'b', label = 'ds_trial_l_bite', default = 'Bite', run = bite },
	{ key = 'f', label = 'ds_trial_l_window', default = 'Windows', run = window },
	{ key = 'c', label = 'ds_trial_l_fire', default = 'Fire', run = fire },
	{ key = 'd', label = 'ds_trial_l_drone', default = 'Drone shot down', run = drone,
		available = function() return game.modDrone ~= nil end },
	{ key = 'h', label = 'ds_trial_l_wave', default = 'Big wave now', run = wave },
	{ key = 'k', label = 'ds_trial_l_boss', default = 'Boss', run = boss },
	{ key = 'x', label = 'ds_trial_l_explosive', default = 'Exploder', run = explosive },
	{ key = 'g', label = 'ds_trial_l_freeze', default = 'Freeze / free zombies', run = freeze },
}

-- ---------------------------------------------------------------------------
-- Menu
-- ---------------------------------------------------------------------------
local function openMenu(owner)
	local trials, labels = {}, {}
	for _, trial in ipairs(debug_trials.TRIALS) do
		if not trial.available or trial.available() then
			trials[#trials + 1] = trial
			labels[#labels + 1] = '[' .. trial.key:upper() .. '] ' .. tr(trial.label, trial.default)
		end
	end
	local mine = state
	local function choose(trial) mine.pending = trial.run end -- à l'image suivante, jeu reparti
	mine.window = require('scripts/bonus_window').open({
		labels = labels, title = 'DEBUG — ' .. tr('ds_trial_title', 'Trials'), guard = 0,
		hint = tr('ds_trial_hint', 'Press the letter of a trial (or arrows and Enter). Escape: close.'),
		onPick = function(index) choose(trials[index]) end,
		onClosed = function()
			mine.window, mine.fps.last = nil, nil
			mine.owner:holdGame(false)
		end,
		onKey = function(key)
			if key == 'escape' or key == mine.menuKey then
				mine.window:close()
				return true
			end
			for _, trial in ipairs(trials) do
				if key == trial.key then
					mine.window:close()
					choose(trial)
					return true
				end
			end
			return false
		end,
	})
	if mine.window then owner:holdGame(true) end
end

-- ---------------------------------------------------------------------------
-- Compteur
-- ---------------------------------------------------------------------------
local function activeZombies(owner)
	local count = 0
	for _, z in ipairs(owner.zombies or {}) do
		if not z.dormant and z.actor and try(z.actor, 'isDead') ~= true then count = count + 1 end
	end
	return count
end

--- Une tranche par seconde, les WINDOW dernières gardées : quelques additions par image.
local function measure(owner)
	local fps, now = state.fps, love.timer.getTime()
	local gap = fps.last and now - fps.last
	fps.last = now
	if not gap or gap <= 0 or gap > debug_trials.GAP then return end
	local bucket = fps.bucket
	bucket.frames, bucket.time = bucket.frames + 1, bucket.time + gap
	if gap > bucket.worst then bucket.worst = gap end
	if bucket.time < 1 then return end
	local list = fps.buckets
	list[#list + 1] = bucket
	if #list > debug_trials.WINDOW then table.remove(list, 1) end
	fps.bucket = { frames = 0, time = 0, worst = 0 }
	local frames, time, worst = 0, 0, 0
	for _, b in ipairs(list) do
		frames, time = frames + b.frames, time + b.time
		worst = math.max(worst, b.worst)
	end
	fps.average, fps.worst, fps.zombies = frames / time, worst * 1000, activeZombies(owner)
	fps.text = string.format(tr('ds_trial_fps', '%.0f fps  worst %.0f ms  %d zombies'),
		fps.average, fps.worst, fps.zombies)
	fps.seconds = fps.seconds + 1
	if fps.seconds >= debug_trials.WINDOW then
		fps.seconds = 0
		dlog(string.format('fluidite 5 s : %.0f images/s, pire %.0f ms, %d zombies actifs',
			fps.average, fps.worst, fps.zombies))
	end
end

-- ---------------------------------------------------------------------------
-- Touches, invites, vie
-- ---------------------------------------------------------------------------
local invites = require('scripts/key_prompts').new('essais')

local function zombieGame(owner)
	return owner.features.zombie == true and owner.modeActive == true
end

local function help(owner)
	if not require('scripts/bonus_window').canOpen() then return invites:show({}) end
	local rows = {}
	if zombieGame(owner) then
		rows[#rows + 1] = { state.menuKey == 'delete' and 'DEL' or state.menuKey:upper(),
			tr('ds_trial_open', 'Trials') }
	end
	if state.fps.text then rows[#rows + 1] = { false, state.fps.text } end
	if #rows == 0 then return invites:show({}) end
	invites:show({ { screen = 'left', bottom = debug_trials.BOTTOM, rows = rows } })
end

local function menuKey()
	local taken = keyBinding and keyBinding.assignedKeys and keyBinding.assignedKeys[debug_trials.KEY]
	return taken and debug_trials.SPARE_KEY or debug_trials.KEY
end

local function start(owner)
	state = { owner = owner, world = game.worldObject, menuKey = menuKey(),
		fps = { buckets = {}, bucket = { frames = 0, time = 0, worst = 0 }, seconds = 0 } }
	state.handler = {
		handleKeyPress = function(_, key)
			if not (state and key == state.menuKey and zombieGame(state.owner)) then return false end
			local ok, free = pcall(require('scripts/bonus_window').canOpen)
			if not (ok and free) then return false end
			state.ask = true
			return true
		end,
		handleKeyRelease = function() return false end,
	}
	inputService:addHandler(state.handler, debug_trials.INPUT_DEPTH)
end

--- Fin du mode Debug ou de la partie : touche, fenêtre et zombies rendus. Idempotent.
function debug_trials.stop()
	local old = state
	if not old then return end
	pcall(thaw, old.owner)
	state = nil
	invites:clear()
	pcall(function() inputService:removeHandler(old.handler) end)
	if old.window then pcall(old.window.close, old.window) end
end

local function guarded(what, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		dlog(what .. ' ERREUR : ' .. tostring(err))
		return false
	end
	return true
end

--- Une image, mode Debug actif. @param dt s de jeu
function debug_trials.update(owner, dt)
	if not (inputService and game and owner.features) then return end
	if state and (state.owner ~= owner or state.world ~= game.worldObject) then debug_trials.stop() end
	if not state then start(owner) end
	guarded('compteur', measure, owner)
	if not state.helpFailed then state.helpFailed = not guarded('aide essais', help, owner) end
	if not zombieGame(owner) then
		state.ask, state.pending, state.bite = nil, nil, nil
		return
	end
	local trial = state.pending
	state.pending = nil
	if trial then
		if not guarded('essai', trial, owner) then
			cannot('ds_trial_error', 'the trial failed (see the log)')
		end
	end
	if state.bite then guarded('morsure', retryBite, owner, dt or 0) end
	if state.frozen then guarded('gel', hold, owner) end
	if state.ask and require('scripts/bonus_window').canOpen() then
		state.ask = nil
		guarded('menu', openMenu, owner)
	end
end

function debug_trials.getState() return state end

return debug_trials
