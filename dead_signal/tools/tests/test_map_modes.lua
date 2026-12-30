-- Modes de chaque carte : cases cochées d'avance dans le menu, puis effet en partie.
--
-- Réels ici : scripts/bootstrap.lua, et setFeature / syncMapFeatures du contrôleur.
-- Imité : le menu du jeu, dans l'ordre exact du code désassemblé
-- (_reference/api_dump/game : game.lua:3236, 3245, 3313, 3331, 3549 ; main_menu.lua:576, 820).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local bootstrap = require('scripts/bootstrap')
local controller = require('scripts/controller')

_G.print = function() end
local QUARANTINE, ANTIDOTE, OTHER = 'quarantine', 'antidote', 'iv2_map3'
local IDS = { 'zombie', 'waves', 'scavenge', 'night', 'escape', 'infection', 'rising', 'minimap', 'katana' }

local function newGame()
	local env = { receivers = {}, registered = {}, played = {}, logs = {} }
	local desired, campaign = {}, 'iv2'
	local before = nil
	local game = { EVENTS = { MAP_SELECTED = 1, CAMPAIGN_SELECTED = 2, MAP_LOADED = 3, RETURNED_TO_MAIN_MENU = 4,
		MUTATOR_CHANGED = 5 } }
	env.game = game
	local function fire(event, ...)
		for _, r in ipairs(env.receivers) do
			if r.list[event] then r.object[r.method](r.object, event, ...) end
		end
	end
	local function find(mutator)
		for i, m in ipairs(desired) do if m == mutator then return i end end
	end
	function game.registerDifficultyMutators(data) env.registered[data.id] = data end
	function game.addDesiredDifficultyMutator(mutator)
		if find(mutator) then return false end
		desired[#desired + 1] = mutator
		fire(game.EVENTS.MUTATOR_CHANGED, mutator)
		return true
	end
	function game.hasDesiredDifficultyMutator(mutator) return find(mutator) ~= nil end
	function game.removeDesiredDifficultyMutator(mutator)
		if find(mutator) then
			table.remove(desired, find(mutator))
			fire(game.EVENTS.MUTATOR_CHANGED, mutator)
		end
	end
	local function setCampaign(id) campaign = id fire(game.EVENTS.CAMPAIGN_SELECTED, id) end
	-- campaignFrameOnShow : la fenêtre de campagne revient, avec ses choix d'avant.
	local function showCampaign()
		if not before then return end
		if before.campaign then setCampaign(before.campaign) end
		for _, mutator in ipairs(before.mutators) do game.addDesiredDifficultyMutator(mutator) end
		before = nil
	end
	function env.openList()
		before = { campaign = campaign, mutators = {} }
		for i, m in ipairs(desired) do before.mutators[i] = m end
		setCampaign(nil)
		fire(game.EVENTS.MAP_SELECTED, nil)
		for i = #desired, 1, -1 do desired[i] = nil end
	end
	env.closeList = showCampaign
	function env.choose(id) fire(game.EVENTS.MAP_SELECTED, id) end
	function env.toggle(id)
		local m = env.registered[id]
		if not game.addDesiredDifficultyMutator(m) then game.removeDesiredDifficultyMutator(m) end
	end
	local function setWorld(id) game.worldObject = id and { getMapID = function() return id end, objects = {} } or nil end
	--- Mutators de la partie appliqués, puis carte finie de charger.
	local function play(mapID, mutators)
		for _, m in ipairs(env.played) do m.remove(m) end
		env.played = mutators
		for _, m in ipairs(mutators) do m.apply(m) end
		setWorld(mapID)
		fire(game.EVENTS.MAP_LOADED)
		env.controller:syncMapFeatures(mapID) -- début de controller:onMapLoaded
	end
	function env.launch(id)
		setCampaign(nil) -- game.loadMap
		showCampaign()   -- game.remove détruit la liste
		local mutators = {}
		for i, m in ipairs(desired) do mutators[i] = m end
		for i = #desired, 1, -1 do desired[i] = nil end
		play(id, mutators)
		fire(game.EVENTS.MAP_SELECTED, nil)
	end
	--- Sauvegarde : les mutators notés dans le fichier, sans passer par la liste.
	function env.loadSave(id, ids)
		local mutators = {}
		for i, name in ipairs(ids) do mutators[i] = env.registered[name] end
		play(id, mutators)
	end
	function env.quit()
		for _, m in ipairs(env.played) do m.remove(m) end
		env.played = {}
		setWorld(nil)
		fire(game.EVENTS.RETURNED_TO_MAIN_MENU)
	end
	function env.checked()
		local out = {}
		for _, id in ipairs(IDS) do if find(env.registered[id]) then out[#out + 1] = id end end
		return table.concat(out, ' ')
	end
	function env.active()
		local out = {}
		for _, id in ipairs(IDS) do if env.controller.features[id] then out[#out + 1] = id end end
		return table.concat(out, ' ')
	end

	controller.features = {}
	for _, id in ipairs(IDS) do controller.features[id] = false end
	controller.menuFeatures, controller.started = nil, false
	env.starts, env.stops = 0, 0
	env.controller = setmetatable({
		start = function() env.starts = env.starts + 1 end,
		stop = function() env.stops = env.stops + 1 end,
		setModDirectory = function() end, onFeaturesChanged = function() end, onMapLoaded = function() end,
	}, { __index = controller })
	env.api = bootstrap.new({
		game = game, print = function(msg) env.logs[#env.logs + 1] = msg end,
		_T = function(_, fallback) return fallback end, translation = { addBulk = function() end },
		maps = { registerModMap = function() end, getData = function() return { modDirectory = 'mod' } end },
		events = { addDirectReceiver = function(_, object, list, method)
			local set = {}
			for _, event in ipairs(list) do set[event] = true end
			env.receivers[#env.receivers + 1] = { object = object, list = set, method = method }
		end },
		require = function(name)
			if name == 'scripts/controller' then return env.controller end
			if name == 'scripts/ui_tint' then return { apply = function() end, restore = function() end } end
			if name == 'scripts/guide' then return { start = function() end } end
			if name == 'scripts/antidote_data' then return { guide = {} } end
			-- QUARANTAINE est une recette : bootstrap requiert son descripteur et le moteur
			-- de recette pour l'enregistrer au boot.
			if name == 'maps/quarantine' then return { id = 'quarantine' } end
			if name == 'scripts/sourdine_carte' then return { enregistrer = function() end } end
			return {}
		end,
	}):start()
	return env
end

local function assertNoError(env)
	for _, line in ipairs(env.logs) do T.assertFalse(line:find('ERREUR') or line:find('impossible'), line) end
end

T.test('choisir une de nos cartes coche ses modes ; les autres cartes, aucun', function()
	local env = newGame()
	env.openList()
	T.assertEqual(env.checked(), '')
	env.choose(QUARANTINE)
	T.assertEqual(env.checked(), 'zombie waves scavenge infection rising')
	env.choose(ANTIDOTE)
	T.assertEqual(env.checked(), 'zombie night infection rising')
	env.choose(OTHER)
	T.assertEqual(env.checked(), '', 'rien de laissé aux cartes du jeu')
	env.choose(QUARANTINE)
	env.choose(OTHER)
	env.choose(OTHER)
	T.assertEqual(env.checked(), '')
	T.assertEqual(env.starts, 0, 'choisir ne lance rien')
	assertNoError(env)
end)

T.test('ce que le joueur coche ou décoche lui-même est respecté', function()
	local env = newGame()
	env.openList()
	env.choose(QUARANTINE)
	env.toggle('waves')
	env.choose(QUARANTINE)
	T.assertEqual(env.checked(), 'zombie infection rising', 'deuxième clic sur la même carte ; Ravitaillement suit Vagues')
	env.toggle('minimap')
	env.choose(ANTIDOTE)
	T.assertEqual(env.checked(), 'zombie night infection rising minimap', 'la minicarte, cochée à la main, suit')
	env.choose(OTHER)
	T.assertEqual(env.checked(), 'minimap')
	-- Zombie coché à la main avant : ce n'est pas à nous de le retirer.
	env.toggle('zombie')
	env.choose(QUARANTINE)
	env.choose(OTHER)
	T.assertEqual(env.checked(), 'zombie minimap')
end)

T.test('Ravitaillement éloigné coché à la main reste quand on décoche Vagues', function()
	local env = newGame()
	env.openList()
	env.toggle('scavenge')
	env.choose(QUARANTINE)
	env.toggle('waves')
	T.assertEqual(env.checked(), 'zombie scavenge infection rising')
end)

T.test('refermer la liste rend au menu ses cases d avant', function()
	local env = newGame()
	env.toggle('night') -- cochée pour la campagne
	env.openList()
	env.choose(QUARANTINE)
	T.assertEqual(env.checked(), 'zombie waves scavenge infection rising')
	env.closeList()
	T.assertEqual(env.checked(), 'night')
	env.openList()
	env.choose(QUARANTINE)
	T.assertEqual(env.checked(), 'zombie waves scavenge infection rising', 'la fois suivante aussi')
end)

T.test('lancer QUARANTAINE et ANTIDOTE sans rien toucher : leurs modes sont actifs', function()
	local env = newGame()
	env.openList()
	env.choose(QUARANTINE)
	env.launch(QUARANTINE)
	T.assertEqual(env.active(), 'zombie waves scavenge infection rising')
	T.assertEqual(env.checked(), '')
	env.quit()
	T.assertEqual(env.active(), '')
	T.assertEqual(env.stops, 1)
	env.openList()
	env.choose(ANTIDOTE)
	env.launch(ANTIDOTE)
	T.assertEqual(env.active(), 'zombie night infection rising', 'jamais de vagues')
	env.quit()
	env.controller:syncMapFeatures(OTHER)
	T.assertEqual(env.active(), '')
	env.openList()
	env.choose(OTHER)
	env.launch(OTHER)
	T.assertEqual(env.active(), '', 'carte du jeu : vanilla')
	T.assertFalse(env.api.getState().started)
	assertNoError(env)
end)

-- { carte, cases que le joueur change, modes actifs en partie }
local CASES = {
	{ QUARANTINE, { 'waves' }, 'zombie infection rising' },
	{ QUARANTINE, { 'zombie' }, 'zombie waves scavenge infection rising' },
	{ QUARANTINE, { 'zombie', 'waves' }, 'zombie infection rising' },
	{ QUARANTINE, { 'scavenge' }, 'zombie waves infection rising' },
	{ QUARANTINE, { 'minimap' }, 'zombie waves scavenge infection rising minimap' },
	{ OTHER, { 'minimap' }, 'minimap' },
	{ QUARANTINE, { 'katana' }, 'zombie waves scavenge infection rising katana' },
	{ ANTIDOTE, { 'katana' }, 'zombie night infection rising katana' },
	{ OTHER, { 'katana' }, 'katana' },
	{ QUARANTINE, { 'night' }, 'zombie waves scavenge night infection rising' },
	{ QUARANTINE, { 'escape' }, 'zombie escape infection rising' },
	{ QUARANTINE, { 'infection', 'rising' }, 'zombie waves scavenge' },
	{ QUARANTINE, { 'zombie', 'waves', 'infection' }, 'zombie rising' },
	{ ANTIDOTE, { 'night' }, 'zombie infection rising' },
	{ ANTIDOTE, { 'zombie' }, 'zombie night infection rising' },
	{ ANTIDOTE, { 'zombie', 'night' }, 'zombie infection rising' },
	{ ANTIDOTE, { 'waves' }, 'zombie night infection rising' },
	{ ANTIDOTE, { 'escape' }, 'zombie night escape infection rising' },
	{ ANTIDOTE, { 'infection', 'rising' }, 'zombie night' },
	{ OTHER, { 'zombie', 'waves' }, 'zombie waves' },
	{ OTHER, { 'escape', 'waves' }, 'zombie escape' },
}
T.test('combinaisons choisies par le joueur, puis carte du jeu sans rien', function()
	for _, case in ipairs(CASES) do
		local env = newGame()
		local name = case[1] .. ' ' .. table.concat(case[2], '+')
		env.openList()
		env.choose(case[1])
		for _, id in ipairs(case[2]) do env.toggle(id) end
		env.launch(case[1])
		T.assertEqual(env.active(), case[3], name)
		env.quit()
		env.openList()
		env.choose(OTHER)
		T.assertEqual(env.checked(), '', name)
		env.launch(OTHER)
		T.assertEqual(env.active(), '', name .. ' puis carte du jeu')
		assertNoError(env)
	end
end)

T.test('mode zombie allumé : Infection et Morts qui se relèvent cochées partout, et décochables', function()
	local env = newGame()
	env.api.setExtension(true)
	env.openList()
	env.choose(OTHER)
	T.assertEqual(env.checked(), 'infection rising')
	env.toggle('rising')
	env.closeList()
	env.openList()
	env.choose(OTHER)
	T.assertEqual(env.checked(), 'infection', 'ce qui a été décoché ne revient pas')
end)

T.test('sauvegardes : chacune garde ses modes, même anciennes', function()
	local env = newGame()
	env.loadSave(ANTIDOTE, {}) -- 0.9.1 : aucun mutator coché
	T.assertEqual(env.active(), 'zombie')
	T.assertEqual(env.starts, 1)
	env.loadSave(QUARANTINE, { 'zombie', 'waves' })
	T.assertEqual(env.active(), 'zombie waves')
	env.loadSave(QUARANTINE, {})
	T.assertEqual(env.active(), '', 'QUARANTAINE commencée sans mutator : rien d ajouté')
	env.loadSave(ANTIDOTE, { 'escape' })
	T.assertEqual(env.active(), 'zombie escape')
	env.quit()
	T.assertEqual(env.api.getState().started, false)
	assertNoError(env)
end)

T.test('menu du jeu différent : une erreur est notée, les cases restent au joueur', function()
	local env = newGame()
	env.game.addDesiredDifficultyMutator = nil
	env.openList()
	env.choose(QUARANTINE)
	T.assertEqual(env.checked(), '')
	T.assertTrue(env.logs[#env.logs]:find('ERREUR cases', 1, true) ~= nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
