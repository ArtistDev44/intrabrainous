-- DRONE : les règles, sans rien du jeu (tout est testable hors du jeu).
-- status : 'stowed' (avec Sean) | 'flying' | 'hover' (en l'air, non piloté) | 'landed' | 'fallen' | 'destroyed'
local config = require('scripts/config')
local rules = {}

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

function rules.new()
	return { status = 'stowed', x = 0, y = 0, battery = config.battery, ammo = config.ammo,
		electro = config.electro, hack = config.hack, molotov = config.molotov,
		action = 1, targets = {}, cooldowns = {}, warned = {}, gauge = 0 }
end

function rules.action(d) return config.actions[d.action] end

--- Ce qu'il reste à une capacité, et ce qu'elle a au départ ; nil si elle ne coûte rien.
function rules.left(d, name)
	local reserve = config.reserve[name or rules.action(d)]
	if reserve then return d[reserve], config[reserve] end
end

local function take(d, name)
	local reserve = config.reserve[name]
	d[reserve] = d[reserve] - config.cost[name]
end

--- Le cocktail est emporté : le drone est lent et bruyant.
function rules.loaded(d) return rules.action(d) == 'molotov' and d.molotov > 0 end

function rules.canTakeOff(d, px, py)
	if d.status == 'destroyed' then return false, 'destroyed' end
	if d.status == 'fallen' then return false, 'fallen' end
	if d.battery <= 0 then return false, 'battery' end
	if d.status == 'landed' and px then
		if (d.x - px) ^ 2 + (d.y - py) ^ 2 > config.range ^ 2 then return false, 'range' end
	end
	return true
end

--- Vide la batterie. Rend les alertes franchies et true quand elle est à plat.
function rules.drain(d, dt, silent, factor)
	local before = d.battery
	d.battery = math.max(0, d.battery - dt * (silent and config.silentDrain or 1) * (factor or 1))
	local warned
	for _, level in ipairs(config.batteryWarnings) do
		if before > level and d.battery <= level then warned = level end
	end
	return warned, d.battery <= 0
end

function rules.recharge(d, dt)
	if d.status ~= 'stowed' then return end
	d.battery = math.min(config.battery, d.battery + dt * config.battery / config.rechargeTime)
end

function rules.pickUp(d)
	if d.status ~= 'landed' and d.status ~= 'fallen' then return false end
	if d.status == 'fallen' then
		d.battery = math.max(d.battery, config.battery * config.recoveredBattery)
	end
	d.status, d.gauge = 'stowed', 0
	return true
end

--- Signal en barres (0 à 4) et true si le drone est hors de portée.
function rules.signal(distance)
	if distance > config.range then return 0, true end
	if distance > config.weakRange then return 1, false end
	if distance > config.weakRange * 0.75 then return 2, false end
	if distance > config.weakRange * 0.5 then return 3, false end
	return 4, false
end

--- Délai hors portée. true quand le signal est perdu.
function rules.outOfRange(d, dt, outside)
	if not outside then d.outside = nil return false end
	d.outside = (d.outside or 0) + dt
	return d.outside >= config.signalGrace
end

function rules.tickCooldowns(d, dt)
	for name, left in pairs(d.cooldowns) do
		d.cooldowns[name] = left > dt and left - dt or nil
	end
end

-- Cibles -------------------------------------------------------------------

function rules.offensive(name) return name == 'electro' or name == 'bomb' end

function rules.maxTargets(d)
	local name = rules.action(d)
	if not rules.offensive(name) then name = 'electro' end
	return math.floor(rules.left(d, name) / config.cost[name])
end

function rules.indexOf(d, actor)
	for i, target in ipairs(d.targets) do
		if target.actor == actor then return i end
	end
end

--- Clic sur un ennemi : le choisit ou le retire. 'added' | 'removed' | 'full' | nil
function rules.toggleTarget(d, actor)
	if not rules.offensive(rules.action(d)) or not actor then return nil end
	local i = rules.indexOf(d, actor)
	if i then table.remove(d.targets, i) return 'removed' end
	if #d.targets >= rules.maxTargets(d) then return 'full' end
	d.targets[#d.targets + 1] = { actor = actor, lost = 0 }
	return 'added'
end

--- Retire les dernières cibles choisies que les cartouches ne couvrent plus.
function rules.trim(d)
	if not rules.offensive(rules.action(d)) then return end
	while #d.targets > rules.maxTargets(d) do table.remove(d.targets) end
end

function rules.select(d, index)
	local n = #config.actions
	d.action = (index - 1) % n + 1
	rules.trim(d)
end

--- Met les cibles à jour. look(actor) -> alive, visible, distance au drone.
function rules.prune(d, dt, look)
	for i = #d.targets, 1, -1 do
		local target = d.targets[i]
		local alive, visible, distance = look(target.actor)
		target.lost = visible and 0 or target.lost + dt
		target.ready = alive and visible and distance <= config.attackRange or false
		if not alive or target.lost > config.lostKeep then table.remove(d.targets, i) end
	end
end

function rules.readyTargets(d)
	local list = {}
	for _, target in ipairs(d.targets) do
		if target.ready then list[#list + 1] = target end
	end
	return list
end

--- Cartouches que prendrait l'attaque maintenant (pastilles rouges).
function rules.plannedCost(d)
	local name = rules.action(d)
	if not rules.offensive(name) then return 0 end
	return #rules.readyTargets(d) * config.cost[name]
end

--- L'ordre (clic gauche) : ce qui va se passer, sans rien dépenser encore.
-- 'distract' | 'drop' (bombe sous le drone) | 'strike' | 'hack' | 'perch' | 'molotov'
-- | nil, raison
function rules.order(d)
	local name = rules.action(d)
	if name == 'spot' then return nil, 'spot' end
	if name == 'perch' then return 'perch' end
	if d.pending then return nil, 'busy' end
	if d.cooldowns[name] then return nil, 'cooldown' end
	if rules.left(d, name) < config.cost[name] then return nil, 'ammo' end
	if name == 'distract' or name == 'hack' or name == 'molotov' then return name end
	if #d.targets == 0 then
		if name == 'bomb' then return 'drop' end
		return nil, 'target'
	end
	if #rules.readyTargets(d) == 0 then return nil, 'target' end
	d.pending = { action = name, left = config.syncDelay }
	return 'strike'
end

--- Fait avancer l'attaque armée. Au moment de la frappe, rend l'action et la liste des
-- acteurs touchés tous ensemble, et compte leurs cartouches.
function rules.strike(d, dt)
	local pending = d.pending
	if not pending then return nil end
	pending.left = pending.left - dt
	if pending.left > 0 then return nil end
	d.pending = nil
	local hit, cost = {}, config.cost[pending.action]
	for _, target in ipairs(rules.readyTargets(d)) do
		if rules.left(d, pending.action) < cost then break end
		take(d, pending.action)
		hit[#hit + 1] = target.actor
	end
	if #hit == 0 then return nil end
	d.targets = {}
	d.cooldowns[pending.action] = config.cooldown[pending.action]
	return pending.action, hit
end

--- Une seule dépense (distraction, bombe lâchée, piratage, cocktail).
function rules.spend(d, name)
	if rules.left(d, name) < config.cost[name] then return false end
	take(d, name)
	d.cooldowns[name] = config.cooldown[name]
	return true
end

-- Discrétion ---------------------------------------------------------------

function rules.mode(gait) return gait == 'fast' and 'fast' or gait and 'silent' or 'normal' end

--- Jauge de repérage. `watched` : un ennemi voit le drone. Rend le mot à afficher.
function rules.detect(d, dt, watched, heard, silent)
	local mode = rules.mode(silent)
	if watched then
		d.gauge = clamp(d.gauge + dt / config.detectTime[mode], 0, 1)
		d.calm = nil
	else
		d.gauge = clamp(d.gauge - dt / config.detectDecay, 0, 1)
	end
	if d.message then
		d.message.left = d.message.left - dt
		if d.message.left <= 0 then d.message = nil end
	end
	local function say(key)
		d.message = { key = key, left = config.messageTime }
	end
	if d.gauge >= 1 then
		d.spotted = true
	elseif d.spotted and not watched then
		d.spotted = false
		say('searching')
		d.calm = 'wait'
	end
	if heard and not d.heard and not d.spotted then say('heard') d.calm = 'wait' end
	d.heard = heard
	if d.calm == 'wait' and d.gauge <= 0 and not heard and not d.message then
		d.calm = nil
		say('calm')
	end
	if d.spotted then return 'spotted' end
	return d.message and d.message.key
end

-- Sauvegarde ----------------------------------------------------------------

function rules.snapshot(d, mapID)
	if not d then return nil end
	return { status = (d.status == 'flying' or d.status == 'hover') and 'landed' or d.status, x = d.x, y = d.y,
		battery = d.battery, ammo = d.ammo, electro = d.electro, hack = d.hack, molotov = d.molotov,
		action = d.action, map = mapID }
end

function rules.restore(saved, mapID)
	local d = rules.new()
	if type(saved) ~= 'table' then return d end
	d.battery = clamp(tonumber(saved.battery) or d.battery, 0, config.battery)
	-- Une sauvegarde d'avant ces capacités les trouve pleines.
	for _, key in ipairs({ 'ammo', 'electro', 'hack', 'molotov' }) do
		d[key] = clamp(math.floor(tonumber(saved[key]) or d[key]), 0, config[key])
	end
	d.action = clamp(math.floor(tonumber(saved.action) or 1), 1, #config.actions)
	if saved.status == 'destroyed' then
		-- Détruit pour la mission : la suivante en fournit un autre.
		if saved.map == mapID then d.status = 'destroyed' end
	elseif saved.map == mapID and (saved.status == 'landed' or saved.status == 'fallen') then
		d.status, d.x, d.y = saved.status, tonumber(saved.x) or 0, tonumber(saved.y) or 0
	end
	return d
end

return rules
