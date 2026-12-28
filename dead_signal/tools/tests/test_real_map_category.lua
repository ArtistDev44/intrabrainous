-- DEAD SIGNAL — le groupe « Zombie » de « Load map » avec le VRAI code du jeu.
--
-- Réels ici : game/main_menu/main_menu.lua (openMapLoadDialog, createMapListCategory,
-- createCampaignLevelCategory), game/maps.lua (groupes), engine/events.lua, et le mod
-- Workshop « Realism Difficulty » (3646493502) s'il est installé : il remplace
-- openMapLoadDialog en entier, après le chargement du nôtre. Imités : les éléments
-- d'interface, qui ne notent que l'ordre et le titre des groupes.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/main_menu/main_menu.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
local REALISM = os.getenv('HOME') .. '/.steam/steam/steamapps/workshop/content/2608270/3646493502/main.lua'
local bootstrap = require('scripts/bootstrap')
_T = function(_, fallback) return fallback end

-- Tout global absent devient un objet inerte, nul en calcul.
local meta = {}
local function inert() return setmetatable({}, meta) end
function meta.__index(t, key)
	local value = inert()
	rawset(t, key, value)
	return value
end
function meta.__call() return nil end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div' }) do meta[op] = function() return 0 end end
function meta.__unm() return 0 end
function meta.__concat() return '' end

local function load(path, env)
	local chunk = assert(loadfile(path))
	setfenv(chunk, env)
	chunk()
end

local function game(finished, realism)
	local titles = {} -- groupes dans l'ordre d'ajout à la liste
	local env = setmetatable({ pairs = pairs, ipairs = ipairs, select = select, type = type,
		table = table, math = math, string = string, unpack = unpack, tostring = tostring,
		tonumber = tonumber, next = next, pcall = pcall, error = error, assert = assert,
		setmetatable = setmetatable, rawget = rawget, rawset = rawset, print = function() end,
		DEBUG_MODE = false }, { __index = function(t, key)
			local value = inert()
			rawset(t, key, value)
			return value
		end })
	env._G = env
	env.require = function() return inert() end
	env._T = function(_, fallback) return fallback end
	env._S = function(v) return v end
	env._US = env._S

	env.gui = { mouseKeys = inert(), SIDES = inert(), create = function(kind)
		local element = setmetatable({ kind = kind, w = 0, h = 0, x = 0, y = 0, localX = 0, localY = 0 }, meta)
		element.setText = function(self, text) self.text = text end
		element.addItem = function(_, item)
			if rawget(item, 'kind') == 'Category' then titles[#titles + 1] = rawget(item, 'text') end
		end
		return element
	end }

	load(ROOT .. 'engine/events.lua', env)
	load(ROOT .. 'game/maps.lua', env)
	load(ROOT .. 'game/main_menu/main_menu.lua', env)
	local events, maps, menu = env.events, env.maps, env.mainMenu

	local campaigns = { { id = 'iv1', name = 'iv1' }, { id = 'iv2', name = 'iv2' } }
	env.game.listedCampaigns = finished and campaigns or {}
	env.game.getHasFinishedCampaign = function() return true end
	env.game.getMaps = function() return {} end
	env.game.DIFFICULTY_SETTINGS = {}
	env.game.EVENTS = { POST_MODS_LOADED = events:new(), MAP_LOADED = events:new(),
		RETURNED_TO_MAIN_MENU = events:new(), MAP_SELECTED = events:new(),
		CAMPAIGN_SELECTED = events:new(), MUTATOR_CHANGED = events:new() }
	-- Les groupes de niveaux d'une campagne n'ont pas d'intérêt ici : titre seul.
	menu.createCampaignLevelCategory = function(_, data) titles[#titles + 1] = data.id end
	menu._fillLevels = function() end

	-- Nos deux cartes, enregistrées comme le ferait registerModMap.
	local mapsAPI = setmetatable({ registerModMap = function(_, _, file)
		local id = file:gsub('%.gdsmap$', '')
		local data = dofile('../../files/maps/' .. id .. '.lua')
		data.levelListed = true
		data.getID = function(self) return self.id end
		maps.registered[#maps.registered + 1] = data
		maps.registeredByID[data.id] = data
		maps.registeredModMaps[#maps.registeredModMaps + 1] = data
	end }, { __index = maps, __newindex = maps })

	local mode = { on = true }
	local zombieState = { isActive = function() return mode.on end }
	local api = bootstrap.new({ maps = mapsAPI, mainMenu = menu, events = events, game = env.game,
		print = function() end, _T = env._T, translation = { add = function() end },
		require = function(name) return name == 'scripts/zombie_state' and zombieState or {} end })
	api:start()

	-- Les mods du Workshop sont chargés après les mods locaux, puis game.lua prévient.
	if realism then
		env.mainMenu = menu
		pcall(load, REALISM, env)
	end
	maps.registeredByID.penthouse = { id = 'penthouse', levelListed = true,
		getID = function() return 'penthouse' end }
	maps:registerCategory('autre', 'autre_key', 'Autre', { 'penthouse' })
	maps:buildCategoryLevelDatas()

	local function open()
		for i = #titles, 1, -1 do titles[i] = nil end
		menu:openMapLoadDialog()
		return table.concat(titles, ' | ')
	end
	return env, menu, mode, open, events
end

local function scenario(finished, realism, replace)
	local env, menu, mode, open, events = game(finished, realism)
	local before = menu.openMapLoadDialog
	if replace then
		-- Un mod chargé après le nôtre pose sa propre méthode (ici celle d'origine).
		local clean = {}
		load(ROOT .. 'game/main_menu/main_menu.lua', setmetatable(clean, { __index = function(_, key)
			if key == 'require' then return function() return inert() end end
			return env[key]
		end }))
		menu.openMapLoadDialog = clean.mainMenu.openMapLoadDialog
		before = menu.openMapLoadDialog
	end
	events:fire(env.game.EVENTS.POST_MODS_LOADED)
	T.assertTrue(menu.openMapLoadDialog ~= before, 'habillage posé après les mods')
	return mode, open
end

local CAMPAIGNS = 'Zombie | iv1 | iv2 | Autre | Miscellaneous'

T.test('jeu réel : « Zombie » au-dessus des campagnes terminées et des autres groupes', function()
	for _, finished in ipairs({ true, false }) do
		local mode, open = scenario(finished, false)
		local on = finished and CAMPAIGNS or 'Zombie | Autre | Miscellaneous'
		T.assertEqual(open(), on)
		T.assertEqual(open(), on)
		mode.on = false
		T.assertTrue(not open():find('Zombie'), 'mode éteint : pas de groupe')
	end
end)

T.test('jeu réel : openMapLoadDialog remplacée par un mod chargé après le nôtre', function()
	local _, open = scenario(true, false, true)
	T.assertEqual(open(), CAMPAIGNS)
end)

local realism = io.open(REALISM, 'rb')
if realism then
	realism:close()
	T.test('jeu réel et « Realism Difficulty » installé : « Zombie » tout en haut', function()
		local _, open = scenario(true, true)
		T.assertEqual(open(), CAMPAIGNS)
	end)
end

T.run()
os.exit(T.failCount == 0 and 0 or 1)
