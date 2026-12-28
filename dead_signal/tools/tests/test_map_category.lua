-- Groupe « Zombie » de l'écran « Load map ». La doublure reproduit les
-- contraintes de game/maps.lua et de main_menu.lua : une liste de groupe ne
-- contient que des identifiants (chaînes), le menu plante sans levelDataList,
-- et « Miscellaneous » saute les cartes déjà affichées.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local bootstrap = require('scripts/bootstrap')

_T = function(_, fallback) return fallback end -- les descripteurs s'en servent

local function makeMaps(missing)
	local maps = { registeredByID = {}, registeredModMaps = {},
		registeredMapCategories = {}, registeredMapCategoriesByID = {} }

	function maps:registerNew(data, mod)
		T.assertEqual(type(data.id), 'string')
		T.assertEqual(data.campaignCategoryID, nil, 'le jeu y rangerait la table au lieu de l identifiant')
		data.MAP = true
		data.getID = function(self) return self.id end
		self.registeredByID[data.id] = data
		if mod then self.registeredModMaps[#self.registeredModMaps + 1] = data end
		return data
	end

	function maps:registerModMap(_, file)
		local id = file:gsub('%.gdsmap$', '')
		if missing and missing[id] then return end
		local data = dofile('../../files/maps/' .. id .. '.lua')
		return self:registerNew(data, true)
	end

	function maps:getData(id)
		T.assertEqual(type(id), 'string', 'getData attend un identifiant')
		return self.registeredByID[id]
	end

	function maps:registerCategory(id, key, english, levels)
		T.assertEqual(type(id), 'string')
		T.assertEqual(type(key), 'string')
		T.assertEqual(type(english), 'string')
		if self.registeredMapCategoriesByID[id] then return end
		for _, level in ipairs(levels) do T.assertEqual(type(level), 'string') end
		table.insert(self.registeredMapCategories,
			{ id = id, translationKey = key, englishText = english, levelList = levels })
		self.registeredMapCategoriesByID[id] = levels
	end

	-- Passage du jeu après le chargement des mods.
	function maps:buildCategoryLevelDatas()
		for _, category in ipairs(self.registeredMapCategories) do
			category.levelDataList = {}
			for index, id in ipairs(category.levelList) do
				category.levelDataList[index] = self:getData(id)
			end
		end
	end

	return maps
end

-- Doublure de mainMenu:openMapLoadDialog (main_menu.lua) : campagnes terminées,
-- puis groupes, puis « Miscellaneous », sauf la liste d'une seule campagne.
local function makeMenu(maps)
	local menu = { finished = {} }
	local function fill(self, title, list, seen)
		local shown = {}
		for _, data in ipairs(list) do
			local id = data:getID()
			if not seen[id] and data.levelListed ~= false then
				seen[id] = true
				shown[#shown + 1] = id
			end
		end
		self.groups[#self.groups + 1] = { title = title, maps = table.concat(shown, ',') }
	end
	function menu:createCampaignLevelCategory(campaign, seen)
		fill(self, campaign, {}, seen)
	end
	function menu:createMapListCategory(category, seen)
		if #category.levelDataList > 0 then fill(self, category.englishText, category.levelDataList, seen) end
	end
	function menu:openMapLoadDialog(campaign)
		self.groups = {}
		local seen = {}
		if campaign then
			self:createCampaignLevelCategory(campaign, seen)
			return
		end
		for _, name in ipairs(self.finished) do self:createCampaignLevelCategory(name, seen) end
		for _, category in ipairs(maps.registeredMapCategories) do
			self:createMapListCategory(category, seen)
		end
		fill(self, 'Miscellaneous', maps.registeredModMaps, seen)
	end
	return menu
end

local function start(maps, mode, options)
	local menu = makeMenu(maps)
	local zombieState = { isActive = function() return mode.on end }
	bootstrap.new({ maps = maps, mainMenu = menu, game = {}, print = function() end,
		_T = function(_, fallback) return fallback end, translation = { add = function() end },
		require = function(name)
			if name == 'scripts/zombie_state' then return zombieState end
			-- Coexistence (27/12/2026) : 'quarantine' est un .gdsmap (registerModMap, géré par
			-- makeMaps ci-dessus) ; 'quarantine_usine' est une recette dont bootstrap requiert
			-- le descripteur et le moteur pour l'enregistrer.
			if name == 'maps/quarantine_usine' then return dofile('../../files/maps/quarantine_usine.lua') end
			if name == 'scripts/sourdine_carte' then
				if options and options.sansRecette then error('recette en panne') end
				-- doublure fidele de sourdine_carte.enregistrer (meme contrat que le vrai module)
				return { enregistrer = function(recette, id, champs)
					local data = {}
					for k, v in pairs(champs or {}) do data[k] = v end
					data.id, data.path = id, 'maps/' .. id
					data.readMapFile = function() return nil end
					return maps:registerNew(data, true)
				end }
			end
			return true
		end }):start()
	return menu
end

local function open(menu, campaign)
	menu:openMapLoadDialog(campaign)
	local lines = {}
	for _, group in ipairs(menu.groups) do lines[#lines + 1] = group.title .. ':' .. group.maps end
	return table.concat(lines, ' | ')
end

local function other(maps)
	maps.registeredByID.penthouse = { id = 'penthouse', getID = function() return 'penthouse' end }
	maps.registeredModMaps[1] = maps.registeredByID.penthouse
	maps:registerCategory('autre', 'autre_key', 'Autre', {})
end

local ON = 'Zombie:quarantine,quarantine_usine,antidote | iv1: | iv2: | Miscellaneous:penthouse'
local OFF = 'iv1: | iv2: | Miscellaneous:penthouse'

local function scenario(initial)
	local maps, mode = makeMaps(), { on = initial }
	other(maps)
	local menu = start(maps, mode)
	maps:buildCategoryLevelDatas() -- passage du jeu, après le chargement des mods
	menu.finished = { 'iv1', 'iv2' }
	return maps, mode, menu
end

T.test('mode éteint : ni groupe ni cartes ; allumé : groupe tout en haut ; bascule à chaud', function()
	for _, initial in ipairs({ false, true }) do
		local maps, mode, menu = scenario(initial)
		local campaignGroup, mapGroup = menu.createCampaignLevelCategory, menu.createMapListCategory
		for _, on in ipairs({ initial, not initial, initial, not initial }) do
			mode.on = on
			T.assertEqual(open(menu), on and ON or OFF)
			T.assertEqual(menu.createCampaignLevelCategory, campaignGroup, 'méthode rendue au jeu')
			T.assertEqual(menu.createMapListCategory, mapGroup, 'méthode rendue au jeu')
			-- Sauvegardes : les cartes restent enregistrées.
			T.assertEqual(maps:getData('quarantine').id, 'quarantine')
			T.assertEqual(maps:getData('quarantine_usine').id, 'quarantine_usine')
			T.assertEqual(maps:getData('antidote').id, 'antidote')
		end
	end
end)

T.test('sans campagne terminée, et liste d une seule campagne', function()
	local _, _, menu = scenario(true)
	menu.finished = {}
	T.assertEqual(open(menu), 'Zombie:quarantine,quarantine_usine,antidote | Miscellaneous:penthouse')
	T.assertEqual(open(menu, 'iv1'), 'iv1:')
end)

T.test('une carte absente n est pas listée, aucune carte ne crée aucun groupe', function()
	-- ANTIDOTE absente (plus de .gdsmap) : les deux QUARANTAINE restent listées
	local maps = makeMaps({ antidote = true })
	T.assertEqual(open(start(maps, { on = true })), 'Zombie:quarantine,quarantine_usine | Miscellaneous:')

	-- recette de l'USINE en panne seule : l'historique (.gdsmap) reste listée
	maps = makeMaps({ antidote = true })
	T.assertEqual(open(start(maps, { on = true }, { sansRecette = true })), 'Zombie:quarantine | Miscellaneous:')

	-- tout en panne (ANTIDOTE et QUARANTAINE sans .gdsmap + recette en erreur) : aucun groupe
	maps = makeMaps({ antidote = true, quarantine = true })
	start(maps, { on = true }, { sansRecette = true })
	T.assertEqual(#maps.registeredMapCategories, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
