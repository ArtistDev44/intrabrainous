-- L'objet « Drone » face au vrai code des armes du jeu (bytecode de _reference) : weapon,
-- gadget_base, medkit et noisemaker sont chargés tels quels, le drone y est enregistré,
-- mis en main, puis chaque méthode et chaque champ que lit une interface sont essayés sur
-- lui et sur la trousse de soin. Sauté si le jeu extrait n'est pas là.
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
local ROOT = DRONE_FILES .. '/../../_reference/game_extracted/'
if not io.open(ROOT .. 'game/weapons/weapon.lua', 'rb') then
	print('armes reelles : jeu extrait absent, test saute')
	os.exit(0)
end

local passed, failed = 0, 0
local realPrint = print
local function check(cond, label)
	if cond then passed = passed + 1 else failed = failed + 1 realPrint('  ECHEC ' .. label) end
end

-- Tout ce qui n'est pas du code d'arme répond à tout.
local mt = {}
local function stub(name) return setmetatable({ __name = name }, mt) end
mt.__index = function(t, k)
	if type(k) == 'number' then return nil end
	local v = stub(tostring(rawget(t, '__name')) .. '.' .. tostring(k))
	rawset(t, k, v)
	return v
end
mt.__call = function(t) return stub(tostring(rawget(t, '__name')) .. '()') end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow', '__unm' }) do
	mt[op] = function() return 0 end
end
mt.__concat = function() return '' end
mt.__lt = function() return false end
mt.__le = function() return false end

package.path = ROOT .. '?.lua;' .. DRONE_FILES .. '/?.lua;' .. package.path
utf8 = stub('utf8')
package.preload.utf8 = function() return utf8 end
setmetatable(_G, { __index = function(_, k) local v = stub(k) rawset(_G, k, v) return v end })
love = stub('love')
print = function() end

local upper, lower = string.upper, string.lower
for _, f in ipairs({ 'engine/extratable', 'engine/extrastring', 'engine/extramath' }) do
	pcall(dofile, ROOT .. f .. '.lua')
end
string.upper, string.lower = upper, lower

local white = setmetatable({ 255, 255, 255, 255, r = 255, g = 255, b = 255, a = 255, __name = 'color' }, mt)
color = setmetatable({}, { __call = function() return white end, __index = function() return white end })
radiosity = setmetatable({ colorToHumanVisibility = function() return white end,
	lengthToVisibility = function() return white end },
	{ __index = function(_, k) return stub(k) end })
_T = function(_, default) return default end
_format = function(s) return s end
_format2 = _format

local loaded = {}
require = function(name)
	if loaded[name] == nil then
		loaded[name] = stub(name)
		local chunk = loadfile(ROOT .. name .. '.lua') or loadfile(DRONE_FILES .. '/' .. name .. '.lua')
		if chunk then
			local ok, value = pcall(chunk)
			if ok and value ~= nil then loaded[name] = value end
		end
	end
	return loaded[name]
end

-- La fin de weapon.register (ombres de tir) demande le moteur graphique : sans objet ici,
-- l'arme est déjà enregistrée. On continue après.
for _, f in ipairs({ 'weapon', 'gadget_base', 'flashbang', 'noisemaker', 'medkit' }) do
	pcall(dofile, ROOT .. 'game/weapons/' .. f .. '.lua')
end
weapons:init()
-- Ombres de tir : purement graphique.
if weapons.registeredByID.base_weapon then
	weapons.registeredByID.base_weapon.setMuzzleflashShadows = function() end
	weapons.registeredByID.base_weapon._setupMuzzleflashShadows = function() end
end
check(weapons.registeredByID.medkit and weapons.registeredByID.noisemaker
	and weapons.registeredByID.gadget_base, 'vraies armes chargees')

loaded['scripts/controller'] = { ID = 'mod_drone', state = {}, enter = function() end, save = function() end,
	load = function() end }
local gadget = require('scripts/gadget')
pcall(weapons.register, weapons, gadget.data(), 'gadget_base')
check(weapons.registeredByID.mod_drone, 'drone enregistre par le vrai weapons.register')

local owner = stub('playerActor')
owner.PLAYER, owner.NPC = true, false

local function held(id)
	local ok, weapon = pcall(weapons.instantiate, weapons, id)
	if not ok then return nil, weapon end
	local done, err = pcall(weapon.setOwner, weapon, owner)
	return weapon, not done and err or nil
end

local medkit, medkitError = held('medkit')
check(medkit and not medkitError, 'trousse en main (reference) ' .. tostring(medkitError))
local drone, droneError = held('mod_drone')
check(drone and not droneError, 'drone mis en main : ' .. tostring(droneError))

-- Plantage du 2026-12-26 (dead_signal.plantage, weapon.lua 5988) : « attempt to index field
-- 'handling' (a nil value) ». La fiche du jeu lit config.player.handling, absent d'un gadget.
if drone then
	local base = weapons.registeredByID.base_weapon
	check(base and not pcall(base.setupVariables, drone),
		'reproduction : la fiche des armes a feu plante sur le drone')
	check(pcall(drone.setupVariables, drone), 'fiche du drone : sans erreur')
end

-- Les noms que lisent les interfaces : tout ce que les listings des menus, du HUD, du
-- joueur et les interfaces des mods installés nomment.
local names = {}
local function harvest(command, pattern)
	local pipe = io.popen(command)
	if not pipe then return end
	for line in pipe:lines() do
		for name in line:gmatch(pattern) do names[name] = true end
	end
	pipe:close()
end
local dump = DRONE_FILES .. '/../../_reference/api_dump/'
harvest("grep -rhE '[.]' '" .. dump .. "game/gui' '" .. dump .. "game/player' '" .. dump
	.. "game/main_menu' '" .. dump .. "game/loadout_selection_menu.lua.txt' '" .. dump
	.. "engine' 2>/dev/null", "%.'([%a_][%w_]*)'")
local workshop = os.getenv('HOME') .. '/.steam/steam/steamapps/workshop/content/2608270'
harvest("grep -rhoE '[.:][A-Za-z_][A-Za-z0-9_]*' '" .. workshop .. "' --include='*.lua' 2>/dev/null",
	"[.:]([%a_][%w_]*)")
local total = 0
for _ in pairs(names) do total = total + 1 end
check(total > 500, 'noms des interfaces releves (' .. total .. ')')

-- Méthodes qui changent le monde plutôt que de le montrer, ou que seul le tir appelle.
local SKIP = { remove = true, setOwner = true, instantiate = true, register = true, load = true,
	init = true, initVisual = true, createThrownObject = true }
if medkit and drone then
	local arg1, arg2 = stub('a'), stub('b')
	local missing, broken = {}, {}
	for name in pairs(names) do
		local reference = medkit[name]
		if reference ~= nil and drone[name] == nil then missing[#missing + 1] = name end
		if type(drone[name]) == 'function' and type(reference) == 'function' and not SKIP[name] then
			local a = held('medkit') or medkit
			local b = held('mod_drone') or drone
			for _, args in ipairs({ {}, { arg1, arg2 }, { 1, 1 } }) do
				if pcall(a[name], a, unpack(args)) then
					local ok, err = pcall(b[name], b, unpack(args))
					if not ok then broken[#broken + 1] = name .. ' (' .. tostring(err) .. ')' break end
				end
			end
		end
	end
	-- Propres à la trousse : ses réglages de soin, et deux apparences facultatives (les autres
	-- gadgets du jeu ne les déclarent pas non plus).
	local MEDICAL = { healthRegen = true, healToTempMult = true, charge = true, useSound = true,
		useNoise = true, useDelay = true, useNoiseDelay = true, soundDelay = true,
		healSpeedOverride = true, getHealing = true, applyHeal = true, getHealProgress = true,
		clearUse = true, updateCombatSpeed = true, onRightClickRelease = true,
		getRunSpeedOverride = true, hudClass = true, crosshairID = true }
	for i = #missing, 1, -1 do
		if MEDICAL[missing[i]] then table.remove(missing, i) end
	end
	table.sort(missing)
	table.sort(broken)
	check(#missing == 0, 'champs que la trousse a et pas le drone : ' .. table.concat(missing, ' '))
	check(#broken == 0, 'methodes qui cassent sur le drone : ' .. table.concat(broken, ' ; '))
end

realPrint(string.format('armes reelles : %d ok, %d echecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
