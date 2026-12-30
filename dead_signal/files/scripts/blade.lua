-- DEAD SIGNAL — le katana du mod « Katana » (Workshop 3489887638) en arme de plus : le
-- modificateur Katana, éteint par défaut (scripts/bootstrap.lua), en mode zombie seulement. Son
-- souffle et son usure : scripts/katana.lua.
-- Rien n'est copié de ce mod : on demande au jeu l'arme qu'il a enregistrée. Sans lui,
-- blade.ensure rend nil et le mod garde le couteau de lancer.
--
-- Le katana est déclaré « arme principale » : tel quel, il occupe l'unique case
-- principale (player_controller.lua, maxWeapons), le fusil ramassé n'a plus de touche
-- (grabKeyTypeSlot rend math.huge) et une arme au sol le remplace. Notre exemplaire, et
-- lui seul, reçoit donc une case à lui sur la troisième touche d'arme ; les gadgets se
-- décalent d'une touche. Le jeu reconstruit ces tables à chaque chargement et rend une
-- arme sauvegardée sans nos champs : ensure() se rappelle sans risque à tout moment.
local blade = {}

local config = require('scripts/config')
local log = require('scripts/log')

local KEY_TYPE = 'ds_blade'

local function dlog(msg) log.write('[DS] katana : ' .. tostring(msg)) end

local function cannotDrop() return false end

function blade.id()
	return config.global and config.global.katanaWeaponID
end

--- Le mod du katana a-t-il enregistré son arme ?
function blade.available()
	local id = blade.id()
	return id ~= nil and weapons ~= nil and weapons.registeredByID ~= nil
		and weapons.registeredByID[id] ~= nil
end

--- Réserve la première touche des gadgets ; ceux-ci (et le chargeur) avancent d'une.
-- Une seule fois par jeu de tables : la case marque que c'est fait.
local function openSlot(player)
	local slots = player.weaponSlotsByKey
	if slots[KEY_TYPE] then return slots.ds_bladeKey end
	local misc, magload = weapons.KEY_TYPE.MISC, weapons.KEY_TYPE.MAGLOAD
	local first
	local function see(key)
		if key and key < math.huge and (not first or key < first) then first = key end
	end
	for _, key in ipairs(slots[misc] or {}) do see(key) end
	for _, weapon in ipairs(player.weapons) do
		if weapon:getKeyType() == misc then see(weapon:getKey()) end
	end
	first = first or 3
	for _, keyType in ipairs({ misc, magload }) do
		for i, key in ipairs(slots[keyType] or {}) do slots[keyType][i] = key + 1 end
	end
	for _, weapon in ipairs(player.weapons) do
		local keyType, key = weapon:getKeyType(), weapon:getKey()
		if (keyType == misc or keyType == magload) and key and key < math.huge then
			weapon:setKey(key + 1)
		end
	end
	slots[KEY_TYPE], slots.ds_bladeKey = {}, first
	player.weaponsByKey[KEY_TYPE] = player.weaponsByKey[KEY_TYPE] or 0
	return first
end

--- Une arme rendue par une sauvegarde avant le katana a pu rester sans touche.
local function repairKeys(player)
	for _, weapon in ipairs(player.weapons) do
		if weapon.getKey and weapon:getKey() == math.huge then
			local key = player:grabKeyTypeSlot(weapon:getKeyType())
			if key then weapon:setKey(key) end
		end
	end
	table.sort(player.weapons, function(a, b) return a:getKey() < b:getKey() end)
end

local function give(player, id)
	local weapon = player:getWeaponByID(id)
	if weapon and weapon.keyType == KEY_TYPE then return weapon end
	-- Les tables d'emplacements du joueur, sans lesquelles l'arme est donnée telle quelle.
	local slotted = player.weaponSlotsByKey and player.weaponsByKey and player.weapons
		and weapons.KEY_TYPE
	local equipped, holstered = false, false
	if weapon then
		if not slotted then return weapon end
		-- Reprise d'une sauvegarde ou katana choisi au menu : on le change de case.
		equipped = player.weapon == weapon
		holstered = player.holsteredWeapon == id
		player:removeWeapon(weapon, true)
	else
		weapon = weapons:instantiate(id)
		if not weapon then return nil end
	end
	if weapon.setOwner then weapon:setOwner(player) end
	if slotted then
		weapon.overrideKey = openSlot(player)
		weapon.keyType = KEY_TYPE
		weapon.canDrop = cannotDrop
	end
	-- addWeapon note la dernière arme de chaque type : le fusil garde sa place.
	local byType = slotted and player.weaponsByType
	local kind = byType and weapon:getType()
	local previous = byType and byType[kind]
	-- 4e argument : ne pas le mettre en main à la place de l'arme tenue.
	player:addWeapon(weapon, false, nil, true, true)
	if previous then byType[kind] = previous end
	if slotted then
		repairKeys(player)
		if player.clearWeaponSelection then pcall(player.clearWeaponSelection, player) end
		if equipped and player._equipWeapon then player:_equipWeapon(weapon) end
		if holstered then player.holsteredWeapon = id end
	end
	dlog('donné, touche ' .. tostring(weapon.overrideKey))
	return weapon
end

--- Le joueur a-t-il le katana dans sa case ? Le donne sinon.
-- @return l'arme, ou nil si le mod du katana manque ou si le jeu a refusé
function blade.ensure(player)
	if not player or not player.getWeaponByID or not blade.available() then return nil end
	local ok, weapon = pcall(give, player, blade.id())
	if ok then return weapon end
	-- Appelé chaque seconde : une même panne n'est notée qu'une fois.
	if blade.failure ~= tostring(weapon) then
		blade.failure = tostring(weapon)
		dlog('ÉCHEC : ' .. blade.failure)
	end
	return nil
end

--- Le katana tenu en plus des deux armes, ou nil : absent, ou choisi au menu comme arme principale.
function blade.second(player)
	local id = blade.id()
	for _, weapon in ipairs(id and player and player.weapons or {}) do
		if weapon.keyType == KEY_TYPE and weapon.id == id then return weapon end
	end
end

--- Modificateur éteint : rien n'est donné, et un katana choisi au menu reste l'arme principale
-- que son mod a prévue. Deux armes principales à la fois (partie commencée quand le katana
-- était donné d'office, fusil offert par une vague) : la seconde n'aurait pas de touche, le
-- katana lui rend la sienne.
function blade.untangle(player)
	local ok, held = pcall(function() return player:getWeaponByID(blade.id()) end)
	if not (ok and held) or held.keyType == KEY_TYPE or not (weapons and weapons.KEY_TYPE) then return end
	for _, weapon in ipairs(player.weapons or {}) do
		if weapon ~= held and weapon:getKeyType() == weapons.KEY_TYPE.PRIMARY then
			return blade.ensure(player)
		end
	end
end

return blade
