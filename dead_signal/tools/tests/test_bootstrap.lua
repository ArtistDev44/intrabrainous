-- Tests du chargement paresseux et des deux features indépendantes.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local bootstrap = require('scripts/bootstrap')

local function makeFixture()
	local f = {
		requires = {},
		mapCalls = 0,
		mapDataCalls = 0,
		recetteCalls = 0,
		recetteArgs = nil,
		mutators = {},
		mutatorRegisterCalls = 0,
		starts = 0,
		stops = 0,
		featureChanges = 0,
		features = {},
		audioRegisters = 0,
		playlistRegisters = 0,
		tankStops = 0,
		audioDirectory = nil,
		controllerDirectory = nil,
		hudDirectory = nil,
		hudIconRegisters = 0,
	}
	local controller = {
		start = function() f.starts = f.starts + 1 end,
		stop = function() f.stops = f.stops + 1 end,
		setModDirectory = function(directory) f.controllerDirectory = directory end,
		setFeature = function(self, name, enabled) f.features[name] = enabled end,
		onFeaturesChanged = function() f.featureChanges = f.featureChanges + 1 end,
	}
	local audio = {
		setModDirectory = function(directory) f.audioDirectory = directory end,
		registerAll = function() f.audioRegisters = f.audioRegisters + 1 end,
		registerPlaylist = function() f.playlistRegisters = f.playlistRegisters + 1 end,
		setTankLayer = function(active)
			if not active then f.tankStops = f.tankStops + 1 end
		end,
	}
	local hud = {
		setModDirectory = function(directory) f.hudDirectory = directory end,
		registerIcons = function() f.hudIconRegisters = f.hudIconRegisters + 1 return true end,
	}
	local modules = {
		['scripts/config'] = { modVersion = 'test' },
		['scripts/hud'] = hud,
		['scripts/controller'] = controller,
		['scripts/audio_director'] = audio,
		['maps/quarantine_localization'] = true,
		['maps/quarantine_usine_localization'] = true,
		['maps/antidote_localization'] = true,
		['localization/fr'] = true,
		['localization/en'] = true,
		-- Deux maps QUARANTAINE depuis le 27/12/2026 : l'historique ('quarantine') est un
		-- .gdsmap enregistre par registerModMap ; la seconde ('quarantine_usine') est une
		-- recette sur iv1_5 dont le descripteur et le moteur sont requis au boot.
		['maps/quarantine'] = { id = 'quarantine', path = 'maps/quarantine', name = 'QUARANTAINE' },
		['maps/quarantine_usine'] = { id = 'quarantine_usine', path = 'maps/quarantine_usine', name = 'QUARANTAINE — USINE' },
		['scripts/sourdine_carte'] = {
			enregistrer = function(recette, id, champs)
				f.recetteCalls = f.recetteCalls + 1
				f.recetteArgs = { recette, id, champs }
			end,
		},
	}
	f.deps = {
		game = {
			registerDifficultyMutators = function(data)
				f.mutatorRegisterCalls = f.mutatorRegisterCalls + 1
				f.mutators[data.id] = data
			end,
		},
		maps = {
			registerModMap = function(self, directory, mapFile)
				f.mapCalls = f.mapCalls + 1
				f.mapDirectory = directory
				f.mapFiles = f.mapFiles or {}
				f.mapFiles[#f.mapFiles + 1] = mapFile
			end,
			getData = function(self, mapID)
				f.mapDataCalls = f.mapDataCalls + 1
				T.assertEqual(mapID, 'quarantine')
				return { modDirectory = 'mock-mod-dir' }
			end,
		},
		translation = { addBulk = function() end },
		_T = function(key, fallback) return fallback end,
		require = function(name)
			f.requires[#f.requires + 1] = name
			if modules[name] == nil then error('module inattendu: ' .. name) end
			return modules[name]
		end,
		print = function() end,
	}
	return f
end

T.test('boot sans mutator : map + huit déclarations, aucun require runtime', function()
	local f = makeFixture()
	local api = bootstrap.new(f.deps)
	api:start()
	api:start()
	-- Coexistence (27/12/2026) : l'historique 'quarantine' passe par registerModMap
	-- (.gdsmap), la seconde map 'quarantine_usine' par sourdine_carte.enregistrer (recette
	-- iv1_5, DLC) ; ANTIDOTE reste un .gdsmap. Valeurs mesurees sur le boot reel.
	T.assertEqual(f.recetteCalls, 1)
	T.assertEqual(f.recetteArgs[1], 'quarantaine_recette')
	T.assertEqual(f.recetteArgs[2], 'quarantine_usine', 'seconde map, id dedie')
	T.assertEqual(f.recetteArgs[3].id, 'quarantine_usine', 'champs = descripteur maps/quarantine_usine')
	T.assertEqual(f.mapCalls, 2, 'quarantine.gdsmap + antidote.gdsmap')
	T.assertEqual(f.mapDirectory, 'maps/')
	T.assertEqual(f.mapFiles[1], 'quarantine.gdsmap')
	T.assertEqual(f.mapFiles[2], 'antidote.gdsmap')
	T.assertEqual(f.mapDataCalls, 1)
	T.assertEqual(api.getState().modDirectory, 'mock-mod-dir')
	T.assertEqual(f.mutatorRegisterCalls, 9, 'un appel DOT par mutator')
	T.assertEqual(f.mutators.debug.display, 'Debug (god mode)')
	T.assertFalse(api.isFeatureActive('debug'), 'décoché par défaut')
	T.assertEqual(f.mutators.rising.display, 'Rising Dead')
	T.assertFalse(api.isFeatureActive('rising'))
	T.assertEqual(f.mutators.escape.display, 'Breakthrough')
	T.assertEqual(f.mutators.escape.requirements, nil)
	T.assertFalse(api.isFeatureActive('escape'))
	T.assertEqual(f.mutators.night.display, 'Night vision')
	T.assertTrue(f.mutators.zombie ~= nil)
	T.assertTrue(f.mutators.waves ~= nil)
	T.assertEqual(f.mutators.zombie.requirements, nil, 'aucune dépendance qui griserait Waves')
	T.assertEqual(f.mutators.waves.requirements, nil)
	T.assertEqual(#f.requires, 6, 'textes des deux QUARANTAINE et d ANTIDOTE, moteur et descripteur de la recette, planche du décor')
	T.assertEqual(f.requires[1], 'maps/quarantine_localization')
	T.assertEqual(f.requires[2], 'maps/quarantine_usine_localization')
	T.assertEqual(f.requires[3], 'maps/antidote_localization')
	T.assertEqual(f.requires[4], 'scripts/sourdine_carte')
	T.assertEqual(f.requires[5], 'maps/quarantine_usine')
	T.assertEqual(f.requires[6], 'scripts/world_art')
	T.assertEqual(f.starts, 0)
	T.assertEqual(f.audioRegisters, 0)
	T.assertEqual(f.audioDirectory, nil)
	T.assertEqual(f.controllerDirectory, nil)
	T.assertFalse(api.isActive())
	T.assertFalse(api.isFeatureActive('zombie'))
	T.assertFalse(api.isFeatureActive('waves'))
	T.assertEqual(f.hudDirectory, nil)
	T.assertEqual(f.hudIconRegisters, 0, 'aucun enregistrement d icones au boot')
	for _, name in ipairs(f.requires) do
		T.assertTrue(name ~= 'scripts/hud', 'hud ne doit pas etre requis au boot')
	end
end)

T.test('ANTIDOTE : démarre le runtime sans mutator, les autres cartes restent vanilla', function()
	local f = makeFixture()
	local receiver, mapID, loads = nil, 'iv2_map3', 0
	f.deps.game.EVENTS = { MAP_LOADED = 'loaded' }
	f.deps.game.worldObject = { getMapID = function() return mapID end }
	f.deps.events = { addDirectReceiver = function(self, r, list, method)
		T.assertEqual(method, 'handleEvent')
		if list[1] == 'loaded' then receiver = r end -- l'autre écoute le menu (test_map_modes.lua)
	end }
	local guides, baseRequire = 0, f.deps.require
	f.deps.require = function(name)
		if name == 'scripts/guide' then return { start = function() guides = guides + 1 end } end
		if name == 'scripts/antidote_data' then return { guide = {} } end
		return baseRequire(name)
	end
	local item, door = { class = 'objective_pickup' }, { class = 'door' }
	f.deps.game.worldObject.objects = { door, item }
	local api = bootstrap.new(f.deps)
	api:start()
	receiver:handleEvent('loaded')
	T.assertEqual(f.starts, 0, 'carte du jeu : rien ne démarre')
	T.assertEqual(#f.requires, 6)
	T.assertEqual(item.nameData, nil, 'objets des autres cartes laissés tels quels')
	T.assertEqual(guides, 0, 'pas de flèche sur les cartes du jeu')
	mapID = 'antidote'
	f.deps.require('scripts/controller').onMapLoaded = function() loads = loads + 1 end
	receiver:handleEvent('loaded')
	T.assertEqual(f.starts, 1)
	T.assertEqual(loads, 1, 'le premier chargement est transmis')
	T.assertEqual(item.nameData.key, 'ds_antidote_item')
	T.assertEqual(guides, 1, 'flèche de guidage lancée')
	T.assertEqual(door.nameData, nil)
	item.nameData = nil
	receiver:handleEvent('loaded')
	T.assertEqual(f.starts, 1, 'le contrôleur écoute déjà')
	T.assertEqual(item.nameData.name, 'Antidote', 'nom reposé à chaque chargement')
	T.assertEqual(loads, 1)
	T.assertEqual(guides, 2, 'flèche reposée à chaque chargement')
	T.assertFalse(api.isActive(), 'aucun mutator coché pour autant')
end)

T.test('ANTIDOTE quittée sans mutator : le runtime s arrête, au menu comme sur une autre carte', function()
	local f = makeFixture()
	local mapID, receiver, listened = 'antidote', nil, {}
	local world = { getMapID = function() return mapID end, objects = {} }
	f.deps.game.EVENTS = { MAP_LOADED = 'loaded', RETURNED_TO_MAIN_MENU = 'menu' }
	f.deps.game.worldObject = world
	f.deps.events = { addDirectReceiver = function(_, r, list)
		if list[1] ~= 'loaded' then return end
		receiver = r
		for _, event in ipairs(list) do listened[event] = true end
	end }
	local baseRequire = f.deps.require
	f.deps.require = function(name)
		if name:find('guide') or name:find('antidote_data') then return nil end
		return baseRequire(name)
	end
	local api = bootstrap.new(f.deps)
	api:start()
	local function fire(event) if listened[event] then receiver:handleEvent(event) end end

	fire('loaded')
	T.assertEqual(f.starts, 1)
	-- game.quitToMainMenu : le world est déjà retiré quand l'événement part.
	f.deps.game.worldObject = nil
	fire('menu')
	T.assertEqual(f.stops, 1, 'nuages sur l écran de chargement suivant')

	-- Sauvegarde de campagne chargée depuis la pause : pas de passage au menu.
	f.deps.game.worldObject = world
	fire('loaded')
	T.assertEqual(f.starts, 2)
	mapID = 'iv2_map3'
	fire('loaded')
	T.assertEqual(f.stops, 2, 'carte du jeu : plus rien du mod')
	fire('loaded')
	T.assertEqual(f.stops, 2)

	-- Un mutator coché garde le runtime : c'est lui qui l'arrêtera.
	f.mutators.night.apply()
	fire('loaded')
	fire('menu')
	T.assertEqual(f.stops, 2)
end)

T.test('ANTIDOTE : pas de sauvegarde de début de niveau ; les autres cartes la gardent', function()
	local f = makeFixture()
	local saved, removed, mapID = 0, {}, 'antidote'
	local saver = {}
	saver.update = function(self, dt)
		T.assertTrue(self == saver)
		T.assertEqual(dt, 0.5)
		saved = saved + 1
	end
	f.deps.game.nextFrameGameSaveState = saver
	f.deps.game.worldObject = { getMapID = function() return mapID end }
	f.deps.gameStateService = { removeState = function(_, state) removed[#removed + 1] = state end }
	bootstrap.new(f.deps):start()
	saver:update(0.5)
	T.assertEqual(saved, 0)
	T.assertEqual(removed[1], saver, 'l état du jeu est retiré sans sauvegarder')
	for _, other in ipairs({ 'quarantine', 'iv2_map6' }) do
		mapID = other
		saver:update(0.5)
	end
	T.assertEqual(saved, 2)
	T.assertEqual(#removed, 1)
end)

T.test('Zombie seul : runtime et conversion, sans feature Waves', function()
	local f = makeFixture()
	local api = bootstrap.new(f.deps)
	api:start()
	f.mutators.zombie.apply(f.mutators.zombie)
	T.assertTrue(api.isActive())
	T.assertTrue(api.isFeatureActive('zombie'))
	T.assertFalse(api.isFeatureActive('waves'))
	T.assertEqual(f.features.zombie, true)
	T.assertEqual(f.features.waves, false)
	T.assertEqual(f.starts, 1)
	T.assertEqual(f.audioRegisters, 1)
	T.assertEqual(f.playlistRegisters, 1)
	-- NB 2026-12-24 : les assertions « hudDirectory / hudIconRegisters » du
	-- chantier ui_texture_rework (icônes HUD DS) ont été retirées d'ici : ce
	-- chantier est mis en quarantaine (non validé en jeu), voir
	-- diagnostics/quarantine_ui_texture_rework/. Le bootstrap de référence ne
	-- câble pas les icônes HUD.
	local count = #f.requires
	f.mutators.zombie.postLoad(f.mutators.zombie)
	f.mutators.zombie.postLoad(f.mutators.zombie)
	T.assertEqual(f.starts, 1)
	T.assertEqual(#f.requires, count)
	T.assertEqual(f.audioRegisters, 1)
end)

T.test('Waves seul : runtime utilisable hors mode Zombie', function()
	local f = makeFixture()
	local api = bootstrap.new(f.deps)
	api:start()
	f.mutators.waves.apply(f.mutators.waves)
	T.assertTrue(api.isActive())
	T.assertFalse(api.isFeatureActive('zombie'))
	T.assertTrue(api.isFeatureActive('waves'))
	T.assertEqual(f.features.zombie, false)
	T.assertEqual(f.features.waves, true)
	T.assertEqual(f.starts, 1)
	T.assertEqual(f.audioRegisters, 1)
end)

T.test('retirer Zombie préserve Waves ; retirer les deux arrête une seule fois', function()
	local f = makeFixture()
	local api = bootstrap.new(f.deps)
	api:start()
	f.mutators.zombie.apply(f.mutators.zombie)
	f.mutators.waves.apply(f.mutators.waves)
	T.assertEqual(f.starts, 1, 'socle partagé, pas un contrôleur par mutator')
	f.mutators.zombie.remove(f.mutators.zombie)
	T.assertTrue(api.isActive())
	T.assertFalse(api.isFeatureActive('zombie'))
	T.assertTrue(api.isFeatureActive('waves'))
	T.assertEqual(f.stops, 0)
	T.assertEqual(f.features.zombie, false)
	T.assertEqual(f.features.waves, true)
	f.mutators.waves.remove(f.mutators.waves)
	T.assertFalse(api.isActive())
	T.assertEqual(f.stops, 1)
	T.assertEqual(f.tankStops, 1)
	local count = #f.requires
	f.mutators.waves.apply(f.mutators.waves)
	T.assertTrue(api.isActive())
	T.assertEqual(f.starts, 2)
	T.assertEqual(#f.requires, count, 'le cache Lua ne est pas rechargé')
	T.assertEqual(f.audioRegisters, 1)
	T.assertEqual(f.playlistRegisters, 1)
end)

T.test('Vision nocturne : indépendante de Zombie et de Waves', function()
	local f = makeFixture()
	local api = bootstrap.new(f.deps)
	api:start()
	f.mutators.night.apply(f.mutators.night)
	T.assertTrue(api.isActive() and api.isFeatureActive('night'))
	T.assertEqual(f.features.night, true)
	T.assertEqual(f.features.zombie, false)
	T.assertEqual(f.features.waves, false)
	T.assertEqual(f.starts, 1)
	f.mutators.zombie.apply(f.mutators.zombie)
	f.mutators.night.remove(f.mutators.night)
	T.assertEqual(f.features.zombie, true)
	T.assertEqual(f.features.night, false)
	T.assertEqual(f.stops, 0, 'Zombie reste actif')
	f.mutators.zombie.remove(f.mutators.zombie)
	T.assertEqual(f.stops, 1)
end)

T.test('Fuite seule : active aussi les zombies, sans vagues', function()
	local f = makeFixture()
	local api = bootstrap.new(f.deps)
	api:start()
	f.mutators.escape.apply(f.mutators.escape)
	T.assertTrue(api.isActive() and api.isFeatureActive('escape'))
	T.assertFalse(api.isFeatureActive('zombie'), 'la case Zombie du menu reste décochée')
	T.assertEqual(f.features.escape, true)
	T.assertEqual(f.features.zombie, true)
	T.assertEqual(f.features.waves, false)
	T.assertEqual(f.features.night, false)
	T.assertEqual(f.starts, 1)
	f.mutators.escape.remove(f.mutators.escape)
	T.assertEqual(f.features.escape, false)
	T.assertEqual(f.features.zombie, false, 'Zombie part avec Fuite')
	T.assertEqual(f.stops, 1)
end)

T.test('Fuite avec Vagues : remplace les vagues, puis les rend', function()
	for _, order in ipairs({ { 'waves', 'escape' }, { 'escape', 'waves' } }) do
		local f = makeFixture()
		local api = bootstrap.new(f.deps)
		api:start()
		for _, id in ipairs(order) do f.mutators[id].apply(f.mutators[id]) end
		T.assertEqual(f.features.waves, false, 'ordre ' .. order[1])
		T.assertEqual(f.features.escape, true)
		T.assertTrue(api.isFeatureActive('waves'), 'le choix du menu est gardé')
		f.mutators.escape.remove(f.mutators.escape)
		T.assertEqual(f.features.waves, true, 'Vagues revient seul')
		T.assertEqual(f.features.zombie, false)
		T.assertEqual(f.stops, 0)
	end
end)

T.test('modDirectory absent : Waves démarre sans enregistrer audio sur des chemins vanilla', function()
	local f = makeFixture()
	f.deps.maps.getData = function() return { modDirectory = nil } end
	local api = bootstrap.new(f.deps)
	api:start()
	f.mutators.waves.apply(f.mutators.waves)
	T.assertTrue(api.isActive())
	T.assertEqual(f.starts, 1)
	T.assertEqual(f.audioRegisters, 0)
	T.assertEqual(f.playlistRegisters, 0)
	T.assertEqual(f.audioDirectory, nil)
	T.assertEqual(f.controllerDirectory, nil)
	T.assertEqual(f.hudDirectory, nil)
	T.assertEqual(f.hudIconRegisters, 0, 'pas d enregistrement sans dossier du mod')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
