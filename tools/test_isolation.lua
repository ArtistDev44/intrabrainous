-- Chaque mod SEUL, puis les deux dans les deux ordres, dans un bac à sable fidèle au
-- chargeur du jeu (game/steam_envinit.lua, game/steam.lua) : chaque mod a son environnement,
-- limité à MODENV ; require relit le fichier dans le dossier du mod et, s'il n'y est pas,
-- rend nil (le jeu ne lève rien : c'est l'indexation suivante qui plante).
-- usage : luajit tools/test_isolation.lua [racine] ; lancé par les deux run_tests.sh.
local ROOT = arg[1] or '.'
package.path = ROOT .. '/_reference/luajit-src/src/?.lua;' .. package.path

local MODS = { 'drone', 'dead_signal' }
local passed, failed = 0, 0
local function check(cond, label)
	if cond then passed = passed + 1 else failed = failed + 1 io.write('  ECHEC ' .. label .. '\n') end
end

local function files(dir)
	local list = {}
	for path in io.popen('find "' .. dir .. '" -name "*.lua" | sort'):lines() do list[#list + 1] = path end
	return list
end

-- MODENV : la liste du jeu, rien d'autre (ni io, os, debug, _G, loadstring, collectgarbage).
local LUA = { 'string', 'math', 'assert', 'error', 'getmetatable', 'ipairs', 'next', 'pcall', 'print',
	'rawequal', 'rawget', 'rawlen', 'rawset', 'select', 'setmetatable', 'tonumber', 'tostring', 'type',
	'xpcall', 'pairs', 'unpack', 'coroutine', 'table', 'utf8', 'bit' }
local ENGINE = {}
for name in ([[QuadTree _S _SH _T _US _format actor ammo armor avatar bitser blastWaveEffect cache camera
collision color configLoader conversations coroutineManager cullingTester customDifficulty cutscene
developer dialogue dialogueHandler difficulty entity events floorTileGrid floorTileGridRenderer floors
fonts frameBuffer frameController game gameStateService getFrameTime getGameFrameTime getPlayerActor
getScreenHeight getScreenSize getScreenWidth gibGenerator gui hook inputService interactionController
items joystickHandler json keyBinding layerRenderer loadoutSelectionMenu love mainMenu mapEditor maps
mouseVisibilityHandler musicPlayback musicPlaylist noise npcAlertnessStates npcStates objectBuffer
objectGrid objectGridRenderer objectSelector objective objectiveHandler objects obstructionGrid
outlineShader particleEffects particleSystem pathfinderThread pf playerActor playerAvatar
priorityRenderer quadLoader radioController radiosity register registered render resolutionHandler
scaling scripts shaders shadowMapping sound sounds spriteBatchController spriteDataContainer spritesheetParser
statusEffects talkText tdas tileGrid tileGridVisibilityHandler timer tipController translation util
walls weapons world]]):gmatch('%S+') do ENGINE[name] = true end

-- 1. Statique : les globales et les require écrits dans les sources. --------------------

-- Lectures gardées (le code teste nil avant usage) : absentes en jeu comme ici.
local GUARDED = { collectgarbage = true, GOD_MODE = true, scrW = true, scrH = true }
local known = {}
for _, n in ipairs(LUA) do known[n] = true end

local bc = require('jit.bc')
for _, mod in ipairs(MODS) do
	local base = ROOT .. '/' .. mod .. '/files/'
	local missing, globals = {}, {}
	-- package n'existe en jeu que si le main.lua du mod le fournit (vérifié à l'exécution).
	local shim = io.open(base .. 'main.lua'):read('*a'):find('\npackage = { loaded = modules }', 1, true)
	for _, path in ipairs(files(base)) do
		local chunk, err = loadfile(path)
		check(chunk, path .. ' : ' .. tostring(err))
		local out = { write = function(_, ...)
			for name in table.concat({ ... }):gmatch('GGET[^\n]-; "([%w_]+)"') do
				if not (known[name] or ENGINE[name] or GUARDED[name] or name == 'require' or (name == 'package' and shim)) then
					globals[#globals + 1] = name .. ' (' .. path:sub(#base + 1) .. ')'
				end
			end
		end, close = function() end, flush = function() end }
		if chunk then bc.dump(chunk, out, true) end
		local source = io.open(path):read('*a'):gsub('%-%-[^\n]*', '')
		for _, pattern in ipairs({ "require%s*%(?%s*'([%w_/]+)'", "safeRequire%s*%(%s*'([%w_/]+)'" }) do
			for name in source:gmatch(pattern) do
				local f = io.open(base .. name .. '.lua')
				if f then f:close() else missing[#missing + 1] = name .. ' (' .. path:sub(#base + 1) .. ')' end
			end
		end
	end
	check(#missing == 0, mod .. ' : require hors du mod : ' .. table.concat(missing, ', '))
	check(#globals == 0, mod .. ' : globales absentes du bac à sable : ' .. table.concat(globals, ', '))
end

-- 2. Exécution. -------------------------------------------------------------------------

--- Objet du moteur : tout champ existe, tout appel réussit et ne rend rien.
local function stub(fields)
	local object = fields or {}
	return setmetatable(object, {
		__index = function(t, key)
			if type(key) ~= 'string' or key:sub(1, 2) == '__' then return nil end
			local child = stub()
			rawset(t, key, child)
			return child
		end,
		__call = function() end,
	})
end

local function engine()
	local E = { printed = {}, receivers = {}, handlers = {}, mutators = {}, maps = {} }
	for name in pairs(ENGINE) do E[name] = stub() end

	-- Armes : le registre du jeu, sans Katana, Minigun ni arsenal du Workshop.
	local weapons = stub({ registeredByID = {}, registered = {},
		TYPES = { PRIMARY = 1, SECONDARY = 2, GADGET = 3 }, CATEGORIES = { MISC = 1 },
		STAT_IDS = { NOISECHANGE = { id = 'a' }, SLOWDOWN = { id = 'b' } },
		NOISE_CHANGE = { MISC = 0 }, SLOWDOWN_CHANGE = { MISC = 0 }, MELEE = { BASE = {} } })
	for _, id in ipairs({ 'base_weapon', 'gadget_base', 'sf19', 'noisemaker', 'tranqrifle', 'tazer' }) do
		weapons.registeredByID[id] = { id = id, firemodes = {}, worldScale = 1, keyType = 1,
			config = { player = { animations = {} } }, selectableMods = {} }
	end
	function weapons:register(data, base)
		setmetatable(data, { __index = base and self.registeredByID[base] })
		self.registeredByID[data.id] = data
		self.registered[#self.registered + 1] = data
	end
	E.weapons = weapons

	E.game = stub({ EVENTS = setmetatable({}, { __index = function(_, k) return k end }),
		DIFFICULTY_MUTATORS = {}, MAIN_FRAMEBUFFER_PRIORITY = 1000, 
		updateDynamicObjects = function() end })
	E.game.worldObject = stub({ getNPCs = function() return {} end })
	E.game.registerDifficultyMutators = function(m)
		E.mutators[#E.mutators + 1] = m
		table.insert(E.game.DIFFICULTY_MUTATORS, m)
	end
	local campaign = { list = { {}, {}, {} } }
	function campaign:getLoadoutWeaponList() return self.list end
	function campaign:addLoadoutWeapon(t, id) table.insert(self.list[t], id) end
	function campaign:addLockedWeapon() end
	E.game.getCampaignData = function() return campaign end
	E.events = { fire = function() end, addDirectReceiver = function(_, r, list)
		E.receivers[#E.receivers + 1] = { r, list }
	end }
	E.inputService = { isKeyboard = function() return true end,
		addHandler = function(_, h, d) E.handlers[#E.handlers + 1] = { h, d } end, removeHandler = function() end }
	E.keyBinding = stub({ COMMANDS = {}, DEFAULT_KEYS = {}, assignedKeys = {}, bound = {} })
	E.keyBinding.addCommandName = function() end
	E.keyBinding.getCommandKey = function(self, c) return self.bound[c] end
	E.keyBinding.getShortCommandKey = function(self, c) return tostring(self.bound[c]) end
	E.keyBinding.isCommandDown = function() return false end
	E.keyBinding.attemptBind = function(self, k, c) self.bound[c], self.assignedKeys[k] = k, c end
	E.maps = { registerModMap = function() end, registerNew = function() end, registerCategory = function() end,
		registeredMapCategories = {},
		getData = function() return { modDirectory = ROOT .. '/dead_signal/files' } end }
	E._T = function(_, default) return default or '' end
	E._format = function(s) return s end
	E._S = function(v) return v end
	E.translation = { addBulk = function() end }
	E.getPlayerActor = function() return nil end
	E.playerActor = stub({ EVENTS = { FIRED_WEAPON = 'fired' } })
	E.cutscene = { state = { getCutscene = function() return nil end } }
	E.love = stub({ timer = { getTime = function() return 1 end } })
	E.love.graphics.getWidth = function() return 1280 end
	E.love.graphics.getHeight = function() return 720 end
	return E
end

--- Charge <mod>/files/main.lua comme game/steam.lua le fait.
local function load(E, mod)
	local base = ROOT .. '/' .. mod .. '/files/'
	local env = {}
	for _, n in ipairs(LUA) do env[n] = _G[n] end
	env.bit = require('bit')
	env.print = function(...)
		local parts = {}
		for i = 1, select('#', ...) do parts[i] = tostring((select(i, ...))) end
		E.printed[#E.printed + 1] = table.concat(parts, ' ')
	end
	for name in pairs(ENGINE) do env[name] = E[name] end
	local missing = {}
	env.require = function(name)
		local chunk, err = loadfile(base .. name .. '.lua')
		if not chunk then
			if io.open(base .. name .. '.lua') then error(err) end
			missing[#missing + 1] = name
			return nil
		end
		setfenv(chunk, env)
		return chunk()
	end
	local main = assert(loadfile(base .. 'main.lua'))
	setfenv(main, env)
	local ok, err = pcall(main)
	check(ok, mod .. ' : main.lua : ' .. tostring(err))
	return { env = env, missing = missing, base = base, name = mod }
end

local function complaints(E)
	local list = {}
	for _, line in ipairs(E.printed) do
		if line:find('ERREUR') or line:find('attempt to') or line:find('désactivé') then
			list[#list + 1] = line
		end
	end
	return list
end

local function fire(E, label)
	for _, entry in ipairs(E.receivers) do
		for _, event in ipairs(entry[2]) do
			local ok, err = pcall(entry[1].handleEvent, entry[1], event)
			check(ok, label .. ' : événement ' .. tostring(event) .. ' : ' .. tostring(err))
		end
	end
end

local KEYS = { 'n', 'h', 'm', 'j', 'k', 't', 'y', 'u', 'e', 'c', 'escape', 'return', 'up', '1', 'f3' }

local function input(E, label)
	for _, entry in ipairs(E.handlers) do
		for _, key in ipairs(KEYS) do
			for _, method in ipairs({ 'handleKeyPress', 'handleKeyRelease' }) do
				local fn = entry[1][method]
				if fn then
					local ok, err = pcall(fn, entry[1], key)
					check(ok, label .. ' : touche ' .. key .. ' : ' .. tostring(err))
				end
			end
		end
	end
end

local function frame(E, label)
	local ok, err = pcall(E.game.updateDynamicObjects, 1 / 30)
	check(ok, label .. ' : image : ' .. tostring(err))
end

local ORDERS = { { 'drone' }, { 'dead_signal' }, { 'drone', 'dead_signal' }, { 'dead_signal', 'drone' } }
for _, order in ipairs(ORDERS) do
	local label = table.concat(order, ' puis ')
	local E, loaded = engine(), {}
	for _, mod in ipairs(order) do loaded[#loaded + 1] = load(E, mod) end
	fire(E, label)
	input(E, label)
	frame(E, label)
	-- Cases de Dead Signal cochées puis décochées.
	for _, mutator in ipairs(E.mutators) do
		for _, step in ipairs({ 'apply', 'postLoad' }) do
			local ok, err = pcall(mutator[step])
			check(ok, label .. ' : ' .. mutator.id .. '.' .. step .. ' : ' .. tostring(err))
		end
	end
	fire(E, label)
	input(E, label)
	frame(E, label)
	for _, mutator in ipairs(E.mutators) do
		local ok, err = pcall(mutator.remove)
		check(ok, label .. ' : ' .. mutator.id .. '.remove : ' .. tostring(err))
	end
	-- Menu d'équipement et sauvegarde des armes des mods.
	local menu = E.loadoutSelectionMenu
	if rawget(menu, 'createLoadoutMenu') then
		local ok, err = pcall(menu.createLoadoutMenu, menu)
		check(ok, label .. ' : menu d’équipement : ' .. tostring(err))
	end
	for _, id in ipairs({ 'mod_drone', 'ds_crossbow' }) do
		local data = E.weapons.registeredByID[id]
		if data then
			local weapon = setmetatable({ owner = { PLAYER = true }, mods = {} }, { __index = data })
			local ok, saved = pcall(weapon.save, weapon)
			check(ok, label .. ' : sauvegarde ' .. id .. ' : ' .. tostring(saved))
			if ok then
				-- Relue sans le mod, l'arme devient un SF19 : aucune munition ne doit y être.
				check(saved.ammoType == nil, label .. ' : ' .. id .. ' sauvegardée sans munition')
				check(pcall(weapon.load, weapon, saved), label .. ' : relecture ' .. id)
			end
		end
	end
	-- Tous les scripts se chargent avec les seuls fichiers de leur mod.
	for _, mod in ipairs(loaded) do
		for _, path in ipairs(files(mod.base)) do
			local name = path:sub(#mod.base + 1, -5)
			if name ~= 'main' then
				local ok, err = pcall(mod.env.require, name)
				check(ok, label .. ' : require ' .. mod.name .. '/' .. name .. ' : ' .. tostring(err))
			end
		end
		if mod.env.package then
			check(mod.env.package.loaded['scripts/config'] == mod.env.require('scripts/config'),
				label .. ' : ' .. mod.name .. ' : package.loaded est le cache de require')
		end
		check(#mod.missing == 0, label .. ' : ' .. mod.name .. ' demande des fichiers absents : '
			.. table.concat(mod.missing, ', '))
	end
	local errors = complaints(E)
	check(#errors == 0, label .. ' : journal :\n    ' .. table.concat(errors, '\n    ', 1, math.min(#errors, 12)))
end

-- 3. Partie faite avec l'autre mod : son arme quitte les listes, sinon elle reste. -----

for mod, absent in pairs({ drone = 'ds_crossbow', dead_signal = 'mod_drone' }) do
	for _, both in ipairs({ false, true }) do
		local E = engine()
		load(E, mod)
		if both then load(E, mod == 'drone' and 'dead_signal' or 'drone') end
		local function loadout() return { absent, 'sf19', ammo = { [absent] = 'x' }, mods = { [absent] = {} } } end
		E.game.playthrough = { lastLevelLoadout = { weapons = { { id = 'sf19' }, { id = absent } } } }
		E.game.levelStartData = { loadout = loadout() }
		E.loadoutSelectionMenu.savedLoadout = loadout()
		fire(E, mod)
		local carried, saved = E.game.playthrough.lastLevelLoadout.weapons, E.loadoutSelectionMenu.savedLoadout
		local label = mod .. (both and ' avec' or ' sans') .. ' l’autre mod : ' .. absent
		check(#carried == (both and 2 or 1), label .. ' dans l’équipement emporté')
		for _, l in ipairs({ saved, E.game.levelStartData.loadout }) do
			check((l[1] == absent) == both and l[2] == 'sf19', label .. ' dans la sélection')
			check((l.ammo[absent] ~= nil) == both and (l.mods[absent] ~= nil) == both, label .. ' munitions')
		end
		check(#complaints(E) == 0, label .. ' : journal ' .. tostring(complaints(E)[1]))
	end
end

print(string.format('isolation des mods : %d ok, %d echecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
