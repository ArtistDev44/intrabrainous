-- DEAD SIGNAL — SOURDINE : ce qui survit à la fermeture du jeu, et la difficulté par chapitre.
--
-- Tout passe par les préférences de mods (mod_settings.cfg, scripts/run_report.lua) : chapitres
-- atteints, matériel au début d'un chapitre, dernier bilan. Aucune sauvegarde du jeu n'est lue
-- ni écrite ici. Illisible ou non enregistrable : la campagne continue sans mémoire.
--
-- Matériel gardé : armes, chargeurs et réserves. Les accessoires d'arme ne le sont pas.
-- API : weapons:instantiate, player:addWeapon (scripts/boss_loot.lua) ; weapon:setMag
-- (_reference/api_dump/game/cutscenes/actions/create_weapon_action.lua).
local progress = {}

local difficulty = require('scripts/sourdine_difficulty')
local equipment = require('scripts/equipment')
local config = require('scripts/config')
local settings = require('scripts/settings')
local log = require('scripts/log')

-- un réglage par chapitre (scripts/settings.lua) ; « jeu » : la difficulté de la partie
progress.SETTINGS = { 'sourdineun', 'sourdinedeux', 'sourdinetrois' }
local LEVELS = { facile = 'facile', normal = 'normal', difficile = 'dur' }

local storage

local gameStorage = {
	read = function(key) return require('scripts/run_report').readCampaign(key) end,
	write = function(key, value) require('scripts/run_report').writeCampaign(key, value) end,
}

local function dlog(msg) pcall(log.write, '[sourdine] ' .. tostring(msg)) end

--- Pour les tests : deps.storage { read(clé), write(clé, valeur) }.
function progress.reset(deps) storage = deps and deps.storage or nil end

local function read(key)
	local ok, value = pcall((storage or gameStorage).read, key)
	if ok and type(value) == 'string' then return value end
	if not ok then dlog('progression illisible : ' .. tostring(value)) end
end

local function write(key, value)
	local ok, err = pcall((storage or gameStorage).write, key, value)
	if not ok then dlog('progression non enregistrée : ' .. tostring(err)) end
	return ok
end

--- Niveau d'arrivées du chapitre : son réglage, sinon celui de la partie.
function progress.level(index, gameLevel)
	local id = progress.SETTINGS[index]
	return id and LEVELS[settings.get(id)] or gameLevel
end

--- La santé : le jeu applique déjà la sienne (spec.santeSansNiveau), on ne corrige que l'écart.
function progress.adjust(spec, level, gameLevel)
	local chosen, game_ = difficulty.NIVEAUX[level], difficulty.NIVEAUX[gameLevel]
	if spec and chosen and game_ then
		spec.santeSansNiveau = spec.santeSansNiveau * chosen.sante / game_.sante
	end
	return spec
end

--- Chapitre le plus avancé atteint (1 : aucun terminé).
function progress.reached()
	return tonumber(read('atteint') or '') or 1
end

local function weaponIDs()
	local list = { 'frag' }
	for _, id in ipairs(equipment.FIREARMS) do list[#list + 1] = id end
	for _, id in ipairs(equipment.GADGETS) do
		if id ~= 'molotov' then list[#list + 1] = id end
	end
	list[#list + 1] = 'molotov'
	return list
end

local function count(player, ammo)
	local ok, n = pcall(player.getAmmo, player, ammo)
	return ok and tonumber(n) or nil
end

--- Le matériel en une ligne : « arme:chargeur,...|munition:réserve,... ».
function progress.snapshot(player)
	local held, ammo, seen = {}, {}, {}
	local function reserve(id)
		if type(id) ~= 'string' or seen[id] then return end
		seen[id] = true
		local n = count(player, id)
		if n then ammo[#ammo + 1] = id .. ':' .. math.max(0, math.floor(n)) end
	end
	for _, id in ipairs(weaponIDs()) do
		local ok, weapon = pcall(player.getWeaponByID, player, id)
		if ok and weapon then
			held[#held + 1] = id .. ':' .. math.max(0, math.floor(tonumber(weapon.mag) or 0))
			reserve(weapon.ammoType or id)
		end
	end
	reserve(config.ammo.pistolAmmoID)
	reserve(config.ammo.shotgunAmmoID)
	return table.concat(held, ',') .. '|' .. table.concat(ammo, ',')
end

--- Rend le matériel noté au début du chapitre. @return vrai s'il y en avait
function progress.restore(index, player)
	local text = read('materiel' .. tostring(index))
	local held, ammo = (text or ''):match('^([^|]*)|(.*)$')
	if not (held and player) then return false end
	for id, mag in held:gmatch('([^:,]+):(%d+)') do
		local ok, err = pcall(function()
			local weapon = player:getWeaponByID(id)
			if not weapon then
				weapon = weapons:instantiate(id)
				if weapon.setOwner then weapon:setOwner(player) end
				player:addWeapon(weapon, false, nil, nil, true)
			end
			if weapon.setMag then weapon:setMag(tonumber(mag)) end
		end)
		if not ok then dlog('arme ' .. id .. ' non rendue : ' .. tostring(err)) end
	end
	for id, n in ammo:gmatch('([^:,]+):(%d+)') do
		local ok, err = pcall(player.setAmmo, player, id, tonumber(n))
		if not ok then dlog('réserve ' .. id .. ' non rendue : ' .. tostring(err)) end
	end
	return true
end

--- Vrai si le chapitre `index` a été terminé une fois (le suivant atteint, pour les anciennes
-- progressions qui ne le notaient pas).
function progress.completed(index)
	return read('fini' .. index) == '1' or progress.reached() > index
end

--- Modificateurs que le joueur peut retirer en rejouant ce chapitre : aucun tant qu'il n'est
-- pas terminé. La vision de nuit ne concerne que les chapitres de nuit.
function progress.removable(index)
	if not progress.completed(index) then return {} end
	return index > 1 and { 'night', 'infection', 'rising' } or { 'infection', 'rising' }
end

--- Chapitre `index` terminé, le suivant (`nextIndex`, nil à la fin du jeu) est atteint.
function progress.done(index, nextIndex, player, bilan)
	if bilan then
		write('bilan' .. index, string.format('%d:%d:%d', bilan.temps or 0, bilan.tirs or 0, bilan.evites or 0))
	end
	write('fini' .. index, '1')
	if not nextIndex then return end
	if nextIndex > progress.reached() then write('atteint', tostring(nextIndex)) end
	if player then
		local ok, text = pcall(progress.snapshot, player)
		if ok then write('materiel' .. nextIndex, text) else dlog('matériel illisible : ' .. tostring(text)) end
	end
end

return progress
