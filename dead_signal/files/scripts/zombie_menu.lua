-- DEAD SIGNAL — le bouton « Mode zombie » du menu principal, avec son fond et sa musique.
--
-- API du jeu (_reference/api_dump/game/main_menu) :
--   main_menu.lua, mainMenu.addMenuCreator(méthode, écart) : create() appelle
--     méthode(mainMenu, { méthode, écart }, cadre) pour chaque bouton, puis positionButtons,
--     createMainMenuBackground et la musique PLAYLISTS.MAINMENU ;
--   createOptionsButton & co : bouton MainMenuButton rangé dans menuElements { bouton, écart } ;
--   createMainMenuBackground : le décor vient de mainMenuBackgroundBuilders[nom] ('base', ou
--     celui de la dernière campagne) ; ses éléments vont dans bgElements ;
--   gui/open_credits_button.lua : onClick(self, x, y, touche).
--
-- Le fond est peint chez le joueur à partir des images du menu du jeu (story_painter.lua),
-- rien n'en est livré. La musique est la boucle calme du mod (tools/generate_audio.py), au
-- volume « musique » du joueur.
local asset_paths = require('scripts/asset_paths')

local zombie_menu = {}

zombie_menu.PLAYLIST = 'ds_menu'
zombie_menu.TRACK = 'music/ds_ambience_calm.ogg'
zombie_menu.IMAGE = 'ds_menu_zombie'
zombie_menu.BUTTON = 'DSZombieModeButton'
zombie_menu.BACKGROUND = { 9, 26, 20 }
zombie_menu.PARALLAX = 5

-- { activer, revenir au jeu normal }
zombie_menu.LABELS = {
	en = { 'Zombie mode', 'Back to normal game' },
	fr = { 'Mode zombie', 'Retour au jeu normal' },
	ger = { 'Zombie-Modus', 'Zum normalen Spiel' },
	spa = { 'Modo zombi', 'Volver al juego normal' },
	ptbr = { 'Modo zumbi', 'Voltar ao jogo normal' },
	pl = { 'Tryb zombie', 'Wróć do zwykłej gry' },
	ru = { 'Режим зомби', 'Обычная игра' },
	tr = { 'Zombi modu', 'Normal oyuna dön' },
	cns = { '丧尸模式', '返回普通游戏' },
	cn = { '喪屍模式', '返回一般遊戲' },
	jp = { 'ゾンビモード', '通常ゲームに戻る' },
	kr = { '좀비 모드', '일반 게임으로' },
}

--- Branche le bouton, le fond et la musique. Sans effet si le menu n'offre pas addMenuCreator.
-- @param options mainMenu, gui, state (zombie_state), sync(actif), painter(), modDirectory,
-- translation, _T, music, color, log
function zombie_menu.install(options)
	local menu, ui, state = options.mainMenu, options.gui, options.state
	if not (menu and menu.addMenuCreator and ui and ui.register) then return false end
	local log = options.log or function() end
	local api = {}
	local button, originalPlaylist, playlistReady

	local function safely(what, fn, ...)
		local ok, value = pcall(fn, ...)
		if not ok then log('menu du mode zombie, ' .. what .. ' : ' .. tostring(value)) end
		return ok, value
	end

	if options.translation and options.translation.addBulk then
		for language, text in pairs(zombie_menu.LABELS) do
			pcall(options.translation.addBulk, language, { ds_menu_zombie_on = text[1], ds_menu_zombie_off = text[2] })
		end
	end

	local function label()
		local on = state.isActive()
		local key, fallback = on and 'ds_menu_zombie_off' or 'ds_menu_zombie_on', zombie_menu.LABELS.en[on and 2 or 1]
		local ok, text = pcall(options._T or _T, key, fallback)
		return ok and text or fallback
	end

	-- Le menu lit le nom de sa liste de lecture dans PLAYLISTS.MAINMENU : on le change.
	local function selectPlaylist()
		local music = options.music or musicPlayback
		if not (music and music.PLAYLISTS) then return end
		originalPlaylist = originalPlaylist or music.PLAYLISTS.MAINMENU
		if state.isActive() and not playlistReady and options.modDirectory then
			local PT = music.PLAYLIST_TYPE
			local track = asset_paths.resolve(options.modDirectory, zombie_menu.TRACK)
			music:registerPlaylist({ name = zombie_menu.PLAYLIST, startVolume = 1, snapVolume = 1, volume = 1,
				contents = { [PT.CALM] = { track }, [PT.SUSPICION] = { track }, [PT.ALERT] = { track },
					[PT.ALERT_SUSTAIN] = { track }, [PT.COMBAT] = { track } } })
			playlistReady = true
		end
		-- Le NUMÉRO donné par registerPlaylist, jamais le nom : le fil musique cherche
		-- PLAYLISTS_BY_ID et plante sur un nom (crashlogs 2026-12-26 01-24-30 et 01-26-20).
		local id = music.PLAYLISTS[zombie_menu.PLAYLIST]
		music.PLAYLISTS.MAINMENU = state.isActive() and playlistReady and type(id) == 'number' and id or originalPlaylist
		return music
	end

	local function playMusic()
		local music = selectPlaylist()
		if not music then return end
		-- Une sauvegarde note la dernière liste demandée : jamais la nôtre, inconnue tant
		-- que le mod n'a pas démarré (voir global_mode.applyAmbiance).
		local levelID, levelName = music.curPlaylistID, music.curPlaylistName
		if levelID == music.PLAYLISTS[zombie_menu.PLAYLIST] then levelID, levelName = nil, nil end
		music:setPlaylistCollection(music.PLAYLISTS.MAINMENU)
		music.curPlaylistID, music.curPlaylistName = levelID, levelName
		music:setPlaylist(music.PLAYLIST_TYPE.CALM, true)
	end

	--- Le décor du mod, à la place de celui du jeu. Le logo reste celui du jeu.
	local function scene(self)
		local quad = quadLoader.allQuads[zombie_menu.IMAGE]
		-- Le jeu ne donne pas scrW ni scrH aux mods (game/steam_envinit.lua) : ces fonctions, si.
		local scrW, scrH = getScreenWidth(), getScreenHeight()
		local image = ui.create('MainMenuBackgroundParallax')
		image:setQuad(zombie_menu.IMAGE)
		image:setSize(quad.w * 2, quad.h * 2)
		-- Plein écran : setSize met à l'échelle de l'interface (engine/gui.lua,
		-- applyHorizontalScaling) ; un écran plus large ou plus haut que l'image l'agrandit.
		-- La marge couvre le balancement de la parallaxe.
		local margin = zombie_menu.PARALLAX + 1
		local grow = math.max(1, (scrW + margin * 2) / image.w, (scrH + margin * 2) / image.h)
		if grow > 1 then image:setSize(quad.w * 2 * grow, quad.h * 2 * grow) end
		image:setParallax(zombie_menu.PARALLAX, zombie_menu.PARALLAX)
		image:setPos(scrW * 0.5 - image.w * 0.5, scrH - image.h + margin)
		image:setParallaxSpeed(0)
		self:addBackgroundElement(image)
		local r, g, b = unpack(zombie_menu.BACKGROUND)
		self:setBackgroundColor((options.color or color)(r, g, b, 255))
	end

	local function paint()
		options.painter().load({ { image = zombie_menu.IMAGE } })
		return quadLoader.allQuads[zombie_menu.IMAGE] ~= nil
	end

	local drawBackground = menu.createMainMenuBackground
	menu.createMainMenuBackground = function(self, ...)
		local builders = self.mainMenuBackgroundBuilders
		local wanted = false
		if state.isActive() and builders then
			local ok, painted = safely('image', paint)
			wanted = ok and painted
		end
		if not wanted then return drawBackground(self, ...) end
		-- Quel que soit le décor demandé par la dernière campagne, c'est le nôtre.
		self.mainMenuBackgroundBuilders = setmetatable({}, { __index = function() return scene end })
		local ok, err = pcall(drawBackground, self, ...)
		self.mainMenuBackgroundBuilders = builders
		if not ok then log('menu du mode zombie, décor : ' .. tostring(err)) end
	end

	local function redrawBackground()
		local elements = menu.bgElements
		if not (elements and elements[1]) then return end -- menu absent : create() fera le travail
		for i = #elements, 1, -1 do
			elements[i]:kill()
			elements[i] = nil
		end
		menu:createMainMenuBackground()
	end

	--- L'état a changé : le runtime d'abord, puis ce que le menu montre.
	function api.refresh()
		safely('activation', options.sync, state.isActive())
		safely('musique', playMusic)
		safely('décor', redrawBackground)
		if button then safely('libellé', button.setText, button, label()) end
	end

	ui.register(zombie_menu.BUTTON, {
		onClick = function(_, _, _, key)
			if key == ui.mouseKeys.LEFT then safely('bascule', state.toggle) end
		end,
	}, 'MainMenuButton')

	local function creator(self, entry, frame)
		safely('activation', options.sync, state.isActive())
		safely('musique', selectPlaylist)
		safely('bouton', function()
			local element = ui.create(zombie_menu.BUTTON, frame)
			element:setSize(self.buttonWidth, self.buttonHeight)
			element:setFont('pixellari20')
			element:setText(label())
			element:addDepth(50)
			table.insert(self.menuElements, { element, entry[2] })
			button = element
		end)
	end

	menu:addMenuCreator(creator, 10)
	-- Avant « Options » plutôt qu'après « Quitter ».
	local creators = menu.menuCreators
	for i, entry in ipairs(creators or {}) do
		if entry[1] == menu.createOptionsButton then
			table.insert(creators, i, table.remove(creators))
			break
		end
	end

	state.onChange(api.refresh)
	return api
end

return zombie_menu
