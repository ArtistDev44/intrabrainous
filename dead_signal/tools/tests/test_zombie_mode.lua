-- Le « mode zombie » du menu principal : état gardé, bouton, fond, musique, activation.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local zombie_state = require('scripts/zombie_state')
local zombie_menu = require('scripts/zombie_menu')
local bootstrap = require('scripts/bootstrap')

local function storage(initial)
	local s = { value = initial, writes = 0 }
	s.read = function() return s.value end
	s.write = function(v) s.value, s.writes = v, s.writes + 1 end
	return s
end

T.test('état : éteint par défaut, gardé, abonnés prévenus une fois par changement', function()
	local disk = storage(nil)
	zombie_state.reset({ storage = disk })
	T.assertFalse(zombie_state.isActive())
	local heard = {}
	zombie_state.onChange(function(on) heard[#heard + 1] = on end)
	T.assertFalse(zombie_state.setActive(false))
	T.assertEqual(disk.writes, 0)
	T.assertTrue(zombie_state.toggle())
	T.assertEqual(#heard, 1)
	T.assertTrue(heard[1])
	zombie_state.reset({ storage = disk }) -- lancement suivant
	T.assertTrue(zombie_state.isActive())
end)

T.test('état : disque illisible ou refusé, le jeu continue', function()
	zombie_state.reset({ storage = { read = function() error('cassé') end, write = function() error('plein') end } })
	T.assertFalse(zombie_state.isActive())
	T.assertTrue(zombie_state.setActive(true))
	T.assertTrue(zombie_state.isActive())
end)

-- Un menu principal réduit à ce que zombie_menu touche.
local function fakeMenu()
	local f = { classes = {}, creators = {}, played = {}, synced = {}, built = {} }
	-- Comme dans le jeu : pas de scrW ni scrH pour un mod, seulement les fonctions.
	scrW, scrH = nil, nil
	screenW, screenH = 1280, 720
	getScreenWidth = function() return screenW end
	getScreenHeight = function() return screenH end
	quadLoader = { allQuads = {} }
	local function element(class)
		local e = { class = class, w = 1356, h = 792 }
		for _, m in ipairs({ 'setSize', 'setFont', 'addDepth', 'setParallax', 'setPos', 'setParallaxSpeed', 'kill' }) do
			e[m] = function() end
		end
		e.setText = function(self, text) self.text = text end
		e.setQuad = function(self, quad) self.quad = quad end
		return e
	end
	f.gui = {
		mouseKeys = { LEFT = 1 },
		register = function(name, class) f.classes[name] = class end,
		create = function(name) return element(name) end,
	}
	local menu = { buttonWidth = 200, buttonHeight = 22, menuElements = {}, bgElements = {}, menuCreators = {} }
	menu.createOptionsButton = function() end
	menu.menuCreators = { { function() end }, { menu.createOptionsButton } }
	menu.addMenuCreator = function(self, fn, offset) table.insert(self.menuCreators, { fn, offset }) end
	menu.addBackgroundElement = function(self, e) table.insert(self.bgElements, e) end
	menu.setBackgroundColor = function() end
	menu.mainMenuBackgroundBuilders = { base = function(self)
		local e = element('base')
		e.quad = 'art_mainmenu_bg'
		self:addBackgroundElement(e)
	end }
	menu.createMainMenuBackground = function(self) self.mainMenuBackgroundBuilders.base(self) end
	f.menu = menu
	f.music = {
		PLAYLISTS = { MAINMENU = 1, mainmenu = 1 }, PLAYLIST_TYPE = { CALM = 1, SUSPICION = 2, ALERT = 3, ALERT_SUSTAIN = 4, COMBAT = 5 },
		-- Comme le jeu (music_playback_shared.lua) : un numéro par nom ; le fil musique plante sur autre chose.
		registerPlaylist = function(_, p) f.registered = p; f.music.PLAYLISTS[p.name] = 7 end,
		setPlaylistCollection = function(_, id)
			assert(type(id) == 'number', 'numéro de liste attendu, reçu ' .. tostring(id))
			f.played[#f.played + 1] = id
		end,
		setPlaylist = function() end,
	}
	f.options = {
		mainMenu = menu, gui = f.gui, state = zombie_state, music = f.music, modDirectory = 'C:/x/mods/ds/files',
		sync = function(on) f.synced[#f.synced + 1] = on end,
		painter = function() return { load = function(story) quadLoader.allQuads[story[1].image] = { w = 678, h = 396 } end } end,
		color = function() return {} end, _T = function(_, fallback) return fallback end,
	}
	--- Ce que fait mainMenu.create : les boutons, le fond, puis la musique.
	f.create = function()
		menu.menuElements, menu.bgElements = {}, {}
		for _, creator in ipairs(menu.menuCreators) do creator[1](menu, creator, {}) end
		menu:createMainMenuBackground()
		f.music:setPlaylistCollection(f.music.PLAYLISTS.MAINMENU)
	end
	f.click = function() f.classes[zombie_menu.BUTTON].onClick(nil, 0, 0, 1) end
	return f
end

T.test('menu : bouton avant Options ; le clic change fond, musique et libellé, puis les rend', function()
	zombie_state.reset({ storage = storage(false) })
	local f = fakeMenu()
	T.assertTrue(zombie_menu.install(f.options) ~= false)
	T.assertEqual(f.menu.menuCreators[3][1], f.menu.createOptionsButton)
	f.create()
	local button = f.menu.menuElements[1][1]
	T.assertEqual(button.text, 'Zombie mode')
	T.assertEqual(f.menu.bgElements[1].quad, 'art_mainmenu_bg')
	T.assertEqual(f.played[#f.played], 1)
	T.assertEqual(f.registered, nil, 'éteint : aucune liste de lecture')

	f.click()
	T.assertTrue(zombie_state.isActive())
	T.assertTrue(f.synced[#f.synced])
	T.assertEqual(button.text, 'Back to normal game')
	T.assertEqual(#f.menu.bgElements, 1)
	T.assertEqual(f.menu.bgElements[1].quad, zombie_menu.IMAGE)
	T.assertEqual(f.played[#f.played], 7)
	T.assertEqual(f.registered.contents[1][1], 'mods/ds/files/music/ds_ambience_calm.ogg')

	f.click()
	T.assertFalse(f.synced[#f.synced])
	T.assertEqual(button.text, 'Zombie mode')
	T.assertEqual(f.menu.bgElements[1].quad, 'art_mainmenu_bg')
	T.assertEqual(f.played[#f.played], 1)
end)

T.test('menu : le décor couvre les écrans plus larges ou plus hauts que lui', function()
	for _, screen in ipairs({ { 1280, 720 }, { 1920, 1200 }, { 2560, 1080 }, { 5120, 1440 } }) do
		local f = fakeMenu()
		f.options.state.reset({ storage = storage(true) })
		zombie_menu.install(f.options)
		screenW, screenH = screen[1], screen[2]
		local unit = math.min(screenW / 1280, screenH / 720)
		local create = f.gui.create
		f.gui.create = function(name)
			local e = create(name)
			e.setSize = function(self, w, h) self.w, self.h = w * unit, h * unit end
			e.setPos = function(self, x, y) self.x, self.y = x, y end
			return e
		end
		quadLoader.allQuads[zombie_menu.IMAGE] = { w = 864, h = 480 }
		f.options.painter = function() return { load = function() end } end
		f.create()
		local image = f.menu.bgElements[1]
		local slack = zombie_menu.PARALLAX
		T.assertTrue(image.x <= -slack and image.x + image.w >= screenW + slack, 'largeur ' .. screenW)
		T.assertTrue(image.y <= -slack and image.y + image.h >= screenH + slack, 'hauteur ' .. screenH)
	end
end)

T.test('menu : mode gardé allumé, le premier menu est déjà zombie ; image en panne, fond du jeu', function()
	zombie_state.reset({ storage = storage(true) })
	local f = fakeMenu()
	zombie_menu.install(f.options)
	f.create()
	T.assertTrue(f.synced[1])
	T.assertEqual(f.menu.bgElements[1].quad, zombie_menu.IMAGE)
	T.assertEqual(f.played[#f.played], 7)
	f.options.painter = function() return { load = function() end } end
	quadLoader.allQuads = {}
	f.create()
	T.assertEqual(f.menu.bgElements[1].quad, 'art_mainmenu_bg')
end)

local function makeBootstrap()
	local f = { starts = 0, stops = 0, features = {}, mutators = {}, noted = {}, world = nil }
	local modules = {
		['scripts/config'] = {}, ['localization/fr'] = true, ['localization/en'] = true,
		['maps/quarantine_localization'] = true, ['maps/antidote_localization'] = true,
		['scripts/controller'] = {
			start = function() f.starts = f.starts + 1 end, stop = function() f.stops = f.stops + 1 end,
			setFeature = function(_, name, on) f.features[name] = on end,
		},
		['scripts/ui_tint'] = { apply = function() f.tint = true end, restore = function() f.tint = false end },
		['scripts/guide'] = false,
	}
	local game = { DIFFICULTY_MUTATORS = {}, EVENTS = { MAP_LOADED = 'loaded' } }
	game.registerDifficultyMutators = function(m)
		f.mutators[m.id] = m
		table.insert(game.DIFFICULTY_MUTATORS, m)
	end
	game.playthrough = { addDifficultyMutator = function(_, m) f.noted[#f.noted + 1] = m.id end }
	f.game = game
	f.api = bootstrap.new({
		game = game, print = function() end,
		require = function(name) if modules[name] == nil then error('module inattendu: ' .. name) end return modules[name] end,
		maps = { registerModMap = function() end },
		events = { addDirectReceiver = function(_, receiver, list) if list[1] == 'loaded' then f.receiver = receiver end end },
	})
	f.api:start()
	return f
end

T.test('Zombie : retiré du menu des modificateurs, toujours enregistré pour les sauvegardes', function()
	local f = makeBootstrap()
	T.assertTrue(f.mutators.zombie ~= nil)
	for _, m in ipairs(f.game.DIFFICULTY_MUTATORS) do T.assertTrue(m.id ~= 'zombie') end
	T.assertEqual(#f.game.DIFFICULTY_MUTATORS, 8)
end)

T.test('mode : allume Zombie et le vert sans case ; les autres cases ne l éteignent pas', function()
	local f = makeBootstrap()
	f.api.setExtension(false)
	T.assertEqual(f.starts, 0)
	T.assertEqual(f.tint, nil, 'jamais allumé : rien n est lu')
	T.assertTrue(f.api.setExtension(true))
	T.assertEqual(f.starts, 1)
	T.assertTrue(f.features.zombie)
	T.assertTrue(f.tint)
	T.assertFalse(f.features.waves)
	f.mutators.waves.apply()
	f.mutators.waves.remove()
	T.assertTrue(f.features.zombie)
	T.assertEqual(f.stops, 0)
	f.api.setExtension(false)
	T.assertFalse(f.features.zombie)
	T.assertFalse(f.tint)
	T.assertEqual(f.stops, 1)
end)

T.test('sauvegarde : une ancienne case Zombie rejoue le mode, mode du menu éteint', function()
	local f = makeBootstrap()
	f.mutators.zombie.apply()
	T.assertTrue(f.features.zombie)
	f.mutators.zombie.remove()
	T.assertFalse(f.api.isActive())
end)

T.test('partie jouée en mode zombie : le mutator y est noté, pas sinon', function()
	local f = makeBootstrap()
	f.game.worldObject = { getMapID = function() return 'iv2_map3' end }
	f.receiver:handleEvent()
	T.assertEqual(#f.noted, 0)
	f.api.setExtension(true)
	f.receiver:handleEvent()
	T.assertEqual(f.noted[1], 'zombie')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
