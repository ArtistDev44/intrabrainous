-- DEAD SIGNAL — bonus entre les vagues du mutator Vagues.
--
-- Après une vague, le joueur choisit un bonus parmi trois tirés au sort
-- (scripts/bonus_window.lua). Les bonus se cumulent jusqu'à un plafond et durent
-- jusqu'à la fin de la partie : mort, redémarrage, changement de carte ou
-- mutator décoché les effacent.
--
-- Rien n'est écrit dans la sauvegarde du joueur :
--   player_controller.lua:7482 (saveInterLevelData), 7722 (save) et 7471
--   (saveEquipment) recopient des champs choisis un par un. Les bonus ne
--   changent aucun de ces champs, sauf `health` et `healthRegen` quand la santé
--   maximale a grandi : la copie sauvegardée est ramenée au maximum d'origine.
--   maxHealth n'est jamais sauvegardé.
--
-- API du jeu, prouvée dans _reference/api_dump/game :
--   actor.lua:653 setMaxHealth(v), 658 getMaxHealth, 633 getHealth ;
--   player_controller.lua:1645 setHealth, 2071 changeHealth(delta), 2128 getHealthPotential
--     (santé + régénération en attente, plafonnée par maxHealth, 2095) ;
--   player_controller.lua:2181 getFootstepNoiseMultiplier, lu par
--     actor.lua:1421 playFootstep pour la portée du bruit de pas ;
--   player_controller.lua:2674 getMeleeDamage(cible) -> dégâts, type, lu par
--     actor.lua:1709 _performMelee (arme en main comprise) ;
--   weapons/weapon.lua:6008 _setupReloadLength(durée) -> durée, lu par tous les
--     calculs de rechargement (6412, tube_reload_weapon_base, pistol_reload_…),
--     et l'animation suit (6484 : vitesse = 1 / fullReloadTimeStart) ;
--   actor.lua:1017 getFreeAmmo(id), 1034 giveAmmo(id, n) ;
--   player_controller.lua:5975 getWeapons.
-- La batterie des lunettes est celle du mod (scripts/nvg_battery.lua).
local wave_bonus = {}

local config = require('scripts/config')
local log = require('scripts/log')
local hud = require('scripts/hud')
local bonus_window = require('scripts/bonus_window')

local function dlog(msg) log.write('[bonus] ' .. tostring(msg)) end

local function tr(key, default) return _T and _T(key, default) or default end

-- Ordre fixe : le tirage doit donner le même résultat à graine égale.
-- night : Vision nocturne exigée. instant : effet immédiat, sans cumul.
-- name, effect : { clé de texte, texte anglais }.
wave_bonus.LIST = {
	{ id = 'battery', night = true, name = { 'ds_bonus_battery', 'Longer battery' },
		effect = { 'ds_bonus_battery_effect', '+%d %% goggle time' } },
	{ id = 'recharge', night = true, name = { 'ds_bonus_recharge', 'Fast charge' },
		effect = { 'ds_bonus_recharge_effect', 'battery refills %d %% faster' } },
	{ id = 'reload', name = { 'ds_bonus_reload', 'Quick hands' },
		effect = { 'ds_bonus_reload_effect', 'reloading takes %d %% less time' } },
	{ id = 'maxHealth', name = { 'ds_bonus_maxHealth', 'Tougher' },
		effect = { 'ds_bonus_maxHealth_effect', '+%d maximum health' } },
	{ id = 'quiet', name = { 'ds_bonus_quiet', 'Soft steps' },
		effect = { 'ds_bonus_quiet_effect', '%d %% less footstep noise' } },
	{ id = 'melee', name = { 'ds_bonus_melee', 'Strong arm' },
		effect = { 'ds_bonus_melee_effect', '+%d %% melee damage' } },
	{ id = 'heal', instant = true, name = { 'ds_bonus_heal', 'First aid' },
		effect = { 'ds_bonus_heal_effect', '+%d health' } },
	{ id = 'ammo', instant = true, name = { 'ds_bonus_ammo', 'Ammunition' },
		effect = { 'ds_bonus_ammo_effect', 'reserves filled' } },
}
wave_bonus.BY_ID = {}
for _, def in ipairs(wave_bonus.LIST) do wave_bonus.BY_ID[def.id] = def end

-- --- Tirage et cumul, sans le jeu --------------------------------------------
local run = {}
run.__index = run

function wave_bonus.new(cfg, rng)
	return setmetatable({ cfg = cfg or {}, rng = rng or math.random, counts = {},
		wraps = {}, active = true }, run)
end

function run:settings(id) return (self.cfg.list or {})[id] or {} end
function run:count(id) return self.counts[id] or 0 end
function run:step(id) return tonumber(self:settings(id).step) or 0 end
function run:max(id) return math.max(1, math.floor(tonumber(self:settings(id).max) or 1)) end
--- Effet cumulé, dans l'unité de `step`. 0 dès que la partie est finie.
function run:total(id)
	return self.active and self:count(id) * self:step(id) or 0
end

--- Tire jusqu'à `choices` bonus différents parmi ceux que `usable(def)` accepte.
-- Un bonus au plafond n'est plus proposé.
function run:draw(usable)
	local pool = {}
	for _, def in ipairs(wave_bonus.LIST) do
		if self:settings(def.id).enabled ~= false
			and (def.instant or self:count(def.id) < self:max(def.id))
			and (not usable or usable(def)) then
			pool[#pool + 1] = def
		end
	end
	local picked = {}
	local wanted = math.max(1, math.min(3, math.floor(tonumber(self.cfg.choices) or 3)))
	while #picked < wanted and #pool > 0 do
		local index = math.min(#pool, 1 + math.floor(self.rng() * #pool))
		picked[#picked + 1] = table.remove(pool, index)
	end
	return picked
end

function run:take(id)
	local def = wave_bonus.BY_ID[id]
	if not def.instant then self.counts[id] = math.min(self:max(id), self:count(id) + 1) end
end

--- « Nom : effet (1/3) » pour la fenêtre, « NOM — effet » pour le message.
function run:label(def, separator)
	local value = self:step(def.id)
	if value < 1 then value = math.floor(value * 100 + 0.5) end
	local effect = tr(def.effect[1], def.effect[2])
	local ok, text = pcall(string.format, effect, value)
	return tr(def.name[1], def.name[2]) .. (separator or ' : ') .. (ok and text or effect)
end

function run:windowLabel(def)
	local text = self:label(def)
	if def.instant then return text end
	return string.format('%s (%d/%d)', text, self:count(def.id) + 1, self:max(def.id))
end

-- --- Effets sur le joueur ------------------------------------------------------
--- Pose notre fonction sur UN objet (jamais sur la classe). unwrap() rend
-- l'objet comme avant ; si un autre mod a remplacé notre fonction entre-temps,
-- on n'y touche pas et `active` la rend neutre.
local function wrap(state, object, name, make)
	local original = object[name]
	if type(original) ~= 'function' then error(name .. ' absent') end
	local entry = { object = object, name = name, previous = rawget(object, name),
		ours = make(original) }
	rawset(object, name, entry.ours)
	state.wraps[#state.wraps + 1] = entry
end

local function unwrapAll(state)
	for i = #state.wraps, 1, -1 do
		local entry = state.wraps[i]
		if rawget(entry.object, entry.name) == entry.ours then
			rawset(entry.object, entry.name, entry.previous)
		end
	end
	state.wraps = {}
end

local function wrapPlayer(state, player, name, make)
	state.wrapped = state.wrapped or {}
	if state.wrapped[name] then return end
	wrap(state, player, name, make)
	state.wrapped[name] = true
end

--- Armes du joueur, y compris celles ramassées après le choix.
local function wrapWeapons(state, player)
	state.weapons = state.weapons or setmetatable({}, { __mode = 'k' })
	for _, weapon in pairs(player:getWeapons() or {}) do
		if not state.weapons[weapon] then
			state.weapons[weapon] = true
			wrap(state, weapon, '_setupReloadLength', function(original)
				return function(self, data)
					local length = original(self, data)
					if type(length) ~= 'number' or not (self.owner and self.owner.PLAYER) then
						return length
					end
					return length * (1 - state:total('reload'))
				end
			end)
		end
	end
end

local function applyBattery(state, battery)
	local options, base = battery and battery.options, config.battery
	if not options or not base then return end
	options.drainTime = base.drainTime * (1 + state:total('battery'))
	options.rechargeTime = base.rechargeTime / (1 + state:total('recharge'))
end

--- Réserves des armes du mod : { id de munition, place libre }.
local function freeAmmo(owner, player)
	local cfg, list = config.ammo, {}
	local ids = { cfg.pistolAmmoID }
	if owner.shotgunGiven then ids[2] = cfg.shotgunAmmoID end
	for _, id in ipairs(ids) do
		local free = tonumber(player:getFreeAmmo(id)) or 0
		if free > 0 then list[#list + 1] = { id = id, free = free } end
	end
	return list
end

local function missingHealth(player)
	return player:getMaxHealth() - player:getHealthPotential()
end

local EFFECTS = {}

function EFFECTS.battery(state, owner) applyBattery(state, owner.battery) end
EFFECTS.recharge = EFFECTS.battery

function EFFECTS.reload(state, _, player) wrapWeapons(state, player) end

function EFFECTS.quiet(state, _, player)
	wrapPlayer(state, player, 'getFootstepNoiseMultiplier', function(original)
		return function(self, ...) return original(self, ...) * (1 - state:total('quiet')) end
	end)
end

local function scaleFirst(factor, value, ...)
	return type(value) == 'number' and value * factor or value, ...
end

function EFFECTS.melee(state, _, player)
	wrapPlayer(state, player, 'getMeleeDamage', function(original)
		return function(self, ...)
			return scaleFirst(1 + state:total('melee'), original(self, ...))
		end
	end)
end

--- La santé gagnée en plus du maximum d'origine ne part jamais en sauvegarde.
local function clampSaved(state)
	return function(original)
		return function(self, data, ...)
			local result = original(self, data, ...)
			local limit = state.baseMaxHealth
			if state.active and type(data) == 'table' and limit then
				if type(data.health) == 'number' then data.health = math.min(data.health, limit) end
				if type(data.healthRegen) == 'number' then
					data.healthRegen = math.max(0, math.min(data.healthRegen, limit - (data.health or 0)))
				end
			end
			return result
		end
	end
end

function EFFECTS.maxHealth(state, _, player)
	-- La protection de la sauvegarde d'abord : si elle manque, pas de bonus.
	wrapPlayer(state, player, 'saveInterLevelData', clampSaved(state))
	wrapPlayer(state, player, 'saveEquipment', clampSaved(state))
	state.baseMaxHealth = state.baseMaxHealth or player:getMaxHealth()
	player:setMaxHealth(state.baseMaxHealth + state:total('maxHealth'))
	player:changeHealth(math.max(0, math.min(state:step('maxHealth'), missingHealth(player))))
end

function EFFECTS.heal(state, _, player)
	player:changeHealth(math.max(0, math.min(state:step('heal'), missingHealth(player))))
end

function EFFECTS.ammo(_, owner, player)
	for _, item in ipairs(freeAmmo(owner, player)) do player:giveAmmo(item.id, item.free) end
	owner:syncEconomyFromGame()
end

-- --- Déroulement sur le contrôleur -------------------------------------------
-- owner.bonus = tirage en cours ; pending = secondes avant la fenêtre.

--- Bonus utile maintenant ? Une lecture impossible l'écarte, sans plus.
local function usableFor(owner, player)
	return function(def)
		if def.night then
			return owner.features.night == true and (config.battery or {}).enabled == true
				and (config.lighting or {}).enabled ~= false
		end
		local ok, useful = pcall(function()
			if def.id == 'heal' then return missingHealth(player) >= 10 end
			if def.id == 'ammo' then return #freeAmmo(owner, player) > 0 end
			return true
		end)
		if not ok then dlog(def.id .. ' ecarte : ' .. tostring(useful)) end
		return ok and useful
	end
end

function wave_bonus.attach(owner, seed)
	wave_bonus.reset(owner)
	if not (config.bonus and config.bonus.enabled) then return false end
	owner.bonus = wave_bonus.new(config.bonus, owner.makeRng((seed * 53 + 29) % 2147483647))
	return true
end

--- Ferme la fenêtre sans rien donner et rend au joueur ses valeurs d'origine.
function wave_bonus.reset(owner)
	local state = owner.bonus
	owner.bonus = nil
	if not state then return end
	state.active = false
	if state.window then state.window:close() end
	local ok, err = pcall(function()
		unwrapAll(state)
		applyBattery(state, owner.battery) -- total() vaut 0 : réglages d'origine
		local player, limit = state.player, state.baseMaxHealth
		if player and limit then
			player:setMaxHealth(limit)
			if player:getHealth() > limit then player:setHealth(limit) end
		end
	end)
	if not ok then dlog('remise a zero ERREUR : ' .. tostring(err)) end
end

function wave_bonus.onEvent(owner, ev)
	local state = owner.bonus
	if not state then return end
	if ev.type == 'wave_end' then
		local every = math.max(1, math.floor(tonumber(state.cfg.every) or 1))
		if ev.wave % every == 0 then state.pending = tonumber(state.cfg.delay) or 1 end
	elseif ev.type == 'wave_start' and state.pending then
		state.pending = nil
		dlog('vague suivante deja la : choix passe')
	end
end

--- Applique le bonus choisi. Un échec le dit au journal et ne compte pas.
function wave_bonus.give(owner, id)
	local state, player = owner.bonus, getPlayerActor and getPlayerActor() or nil
	if not state or not player then return false end
	local before = state:count(id)
	state.player = player
	state:take(id)
	local ok, err = pcall(EFFECTS[id], state, owner, player)
	if not ok then
		state.counts[id] = before
		dlog(id .. ' ERREUR, bonus non donne : ' .. tostring(err))
		return false
	end
	dlog('choisi : ' .. id .. ' (' .. state:count(id) .. ')')
	hud.message(state:label(wave_bonus.BY_ID[id], ' — '), 4)
	return true
end

local function open(owner, state)
	state.pending = nil
	local player = getPlayerActor and getPlayerActor() or nil
	if not player then return end
	local choices = state:draw(usableFor(owner, player))
	if #choices == 0 then return dlog('aucun bonus utile') end
	local labels = {}
	for i, def in ipairs(choices) do labels[i] = state:windowLabel(def) end
	local window
	window = bonus_window.open({
		labels = labels, guard = state.cfg.guard,
		onPick = function(index) wave_bonus.give(owner, choices[index].id) end,
		onClosed = function()
			state.window = nil
			owner:holdGame(false)
		end,
	})
	if not window then return dlog('fenetre impossible, choix passe') end
	state.window = window
	owner:holdGame(true)
end

--- À chaque image de la partie. La fenêtre attend qu'aucune autre ne soit
-- ouverte : cachée derrière un dialogue, elle figerait le jeu pour rien.
function wave_bonus.update(owner, dt)
	local state = owner.bonus
	if not state then return end
	local ok, err = pcall(function()
		if state.pending then
			state.pending = state.pending - dt
			if state.pending <= 0 and not owner.reportPending and bonus_window.canOpen() then open(owner, state) end
		end
		state.clock = (state.clock or 0) - dt
		if state.clock <= 0 then
			state.clock = 1
			if state:count('battery') + state:count('recharge') > 0 then
				applyBattery(state, owner.battery)
			end
			if state:count('reload') > 0 and state.player then wrapWeapons(state, state.player) end
		end
	end)
	if ok then return end
	dlog('ERREUR, arret des bonus : ' .. tostring(err))
	wave_bonus.reset(owner)
	owner:holdGame(false)
end

return wave_bonus
