-- Le temps de Steve sur ANTIDOTE : décompte, alertes, fin, sauvegardes, affichage.
-- L'écran d'échec et les facts face au vrai code du jeu : test_real_steve.lua.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local steve_timer = require('scripts/steve_timer')
local config = require('scripts/config')
local hud = require('scripts/hud')
local hud_overlay = require('scripts/hud_overlay')
local controller = require('scripts/controller')

_G.print = function() end
local env

local function newPlayer(facts)
	local player = { facts = facts or {}, state = { id = 'player_main_state' }, indicators = 0 }
	function player:setFact(name, value) self.facts[name] = value end
	function player:getFact(name) return self.facts[name] end
	function player:isDead() return self.dead == true end
	return setmetatable(player, { __index = { createGameOverIndicator = function(self)
		self.indicators = self.indicators + 1
	end } })
end

--- Partie sur ANTIDOTE, antidote pris (sauf options.before). facts : ceux d'une sauvegarde.
local function newRun(facts, options)
	options = options or {}
	env = { now = 100, played = { ds_intro = true, ds_antidote = not options.before or nil }, messages = {}, losses = 0, prints = {}, layers = {},
		player = newPlayer(facts), w = options.w or 1920, h = options.h or 1080 }
	env.owner = { currentMapID = 'antidote', features = { escape = false, night = false } }
	local g = {}
	function g.getWidth() return env.w end
	function g.getHeight() return env.h end
	function g.getFont() return env.font end
	function g.setFont(font) env.font = font end
	function g.setBlendMode() end
	function g.setColor(r, _, _, a) env.red, env.alpha = r, a end
	function g.print(text, x, y)
		if env.failPrint then error('police absente') end
		env.prints[#env.prints + 1] = { text = text, x = x, y = y, font = env.font, red = env.red, alpha = env.alpha }
	end
	_G.love = { graphics = g, timer = { getTime = function() return env.now end } }
	-- Les polices du jeu grandissent avec l'écran : engine/scaling.lua, hauteur / 720.
	_G.fonts = { get = function(name)
		local size = tonumber(name:match('%d+$')) * env.h / 720
		return { size = size, getHeight = function() return size end,
			getWidth = function(_, text) return #text * size / 2 end }
	end }
	_G.layerRenderer = { addLayer = function(_, layer)
		for _, l in ipairs(env.layers) do if l == layer then return end end
		env.layers[#env.layers + 1] = layer
	end }
	_G.cutscene = { state = { getCutscene = function() return env.scene end },
		hasPlayedCutsceneID = function(_, id) return env.played[id] end }
	_G.getPlayerActor = function() return env.player end
	_G.gui = { elements = {}, register = function(name, class) gui.elements[name] = class end,
		create = function(name)
			if env.failPanel then error('panneau absent') end
			local element = setmetatable({ setText = function(self, text) self.text = text end },
				{ __index = gui.elements[name] })
			element:setupText()
			return element
		end }
	_G.game = { worldObject = { playerSaveData = { facts = env.player.facts } },
		getObjectByID = function(id) return id == 'steve' and 'Steve' or nil end,
		addHUDElement = function(element) env.panel = element.text end,
		goToGameOverState = function(text, filmed)
			env.losses, env.filmed = env.losses + 1, filmed
			env.player.state = { id = 'player_game_over', DEAD = true }
			env.player:createGameOverIndicator(text)
		end }
	_G._T = function(_, fallback) return fallback end
	hud.message = function(text, _, _, options) env.messages[#env.messages + 1] = { text = text, danger = options and options.danger } end
	steve_timer.stop(env.owner)
	return env
end

--- Images de jeu, dessin compris. Pas de 1/8 s, exact en binaire : les durées tombent juste.
local function play(seconds)
	for _ = 1, seconds * 8 do
		env.now = env.now + 1 / 8
		steve_timer.update(env.owner, 1 / 8)
		env.prints = {}
		for _, layer in ipairs(env.layers) do layer:draw() end
	end
end
local function draw(seconds)
	env.now = env.now + seconds
	env.prints = {}
	for _, layer in ipairs(env.layers) do layer:draw() end
end
local function left() return env.player.facts.ds_steve_back end
--- Alertes seules : l'annonce du départ mise à part.
local function alerts()
	local out = {}
	for _, m in ipairs(env.messages) do
		if m.text ~= steve_timer.START.text then out[#out + 1] = m end
	end
	return out
end
--- Textes affichés, sans leur contour (dessiné avant, en sombre).
local function shown()
	local out = {}
	for _, p in ipairs(env.prints) do if p.red > 50 then out[#out + 1] = p end end
	return out
end
local function screen()
	local out = {}
	for i, p in ipairs(shown()) do out[i] = p.text end
	return table.concat(out, ' ')
end
--- Le jeu écrit la sauvegarde : il garde la table des facts elle-même (actor.lua, save).
local function save() game.worldObject.playerSaveData = { facts = env.player.facts } end
local function reload(options)
	local facts = {} -- comme lu dans un fichier
	for name, value in pairs(game.worldObject.playerSaveData.facts) do facts[name] = value end
	return newRun(facts, options)
end

--- L'objectif « trouver l'antidote » finit : sa scène passe en une image.
local function takeAntidote()
	env.played.ds_antidote, env.scene = true, {}
	play(1 / 8)
	env.scene = nil
end

T.test('aller : aucun compte, aucun message, rien à l écran', function()
	newRun(nil, { before = true })
	play(3000)
	T.assertEqual(left(), nil)
	T.assertEqual(screen(), '')
	T.assertEqual(env.losses + #env.messages, 0)
end)

T.test('antidote pris : 20 minutes, annoncées une fois, sans « + »', function()
	T.assertEqual(config.steve.minutes, 20)
	T.assertEqual(config.steve.antidote, nil)
	newRun(nil, { before = true })
	play(600)
	takeAntidote()
	T.assertEqual(left(), nil, 'rien pendant la scène')
	play(1)
	T.assertEqual(left(), 1199)
	T.assertEqual(screen(), 'STEVE 19:59')
	play(30)
	T.assertEqual(#env.messages, 1)
	T.assertEqual(env.messages[1].text, steve_timer.START.text)
	T.assertTrue(env.messages[1].text:find(config.steve.minutes .. ' minutes', 1, true) ~= nil)
end)

T.test('cinématique : ni décompte ni affichage ; pause et menus : plus d appel, plus d affichage', function()
	newRun()
	play(10)
	env.scene = {}
	play(30)
	T.assertEqual(left(), 1190)
	T.assertEqual(screen(), '')
	env.scene = nil
	play(1)
	T.assertEqual(left(), 1189)
	T.assertEqual(screen(), 'STEVE 19:49')
	draw(0.1)
	T.assertEqual(screen(), 'STEVE 19:49')
	draw(60)
	T.assertEqual(screen(), '', 'le jeu n appelle plus update')
	play(1)
	T.assertEqual(left(), 1188, 'la pause ne coûte rien')
	game.hudHidden = true
	play(1)
	T.assertEqual(screen(), '', 'caché avec le HUD du jeu')
end)

T.test('alertes à 10, 5, 2 et 1 minute, une fois chacune, sans rien arrêter', function()
	newRun()
	play(599)
	T.assertEqual(#alerts(), 0)
	play(1)
	T.assertTrue(alerts()[1].text:find('10 minutes', 1, true) ~= nil)
	play(599)
	T.assertEqual(#alerts(), 4)
	for i, word in ipairs({ '10 min', '5 min', '2 min', '1 min' }) do
		T.assertTrue(alerts()[i].text:find(word, 1, true) ~= nil, word)
		T.assertEqual(alerts()[i].danger, i > 2 or nil)
	end
	T.assertEqual(env.losses, 0)
	T.assertEqual(env.player.state.id, 'player_main_state')
end)

T.test('zéro : une seule défaite, écran du jeu avec notre texte, Steve filmé', function()
	newRun()
	play(1199)
	T.assertEqual(env.losses, 0)
	play(1)
	T.assertEqual(env.losses, 1)
	T.assertEqual(env.panel, 'STEVE DID NOT MAKE IT: MISSION FAILED')
	T.assertEqual(env.player.indicators, 0, 'pas deux écrans')
	T.assertEqual(rawget(env.player, 'createGameOverIndicator'), nil)
	T.assertEqual(env.filmed, 'Steve')
	T.assertEqual(screen(), '')
	env.player.state = { id = 'player_main_state' }
	play(100)
	T.assertEqual(env.losses, 1)
	-- Vision nocturne : hors de la vue du joueur tout est noir, la caméra ne bouge pas.
	newRun()
	env.owner.features.night = true
	play(1200)
	T.assertEqual(env.losses, 1)
	T.assertEqual(env.filmed, nil)
end)

T.test('notre panneau en panne : celui du jeu s affiche', function()
	newRun()
	env.failPanel = true
	play(1200)
	T.assertEqual(env.losses, 1)
	T.assertEqual(env.player.indicators, 1)
end)

T.test('la scène de fin arrête tout, même à une seconde de la limite', function()
	newRun()
	play(1199)
	env.played.ds_soin, env.scene = true, {}
	play(5)
	env.scene = nil
	play(2000)
	T.assertEqual(env.losses, 0)
	T.assertEqual(screen(), '')
	T.assertEqual(left(), 1)
end)

T.test('joueur mort ou mission déjà perdue : le compte s arrête', function()
	newRun()
	play(10)
	env.player.dead = true
	play(2000)
	T.assertEqual(env.losses, 0)
	env.player.dead, env.player.state = false, { id = 'player_game_over', DEAD = true }
	play(2000)
	T.assertEqual(env.losses, 0)
	T.assertEqual(left(), 1190)
end)

T.test('sauvegarde : le temps restant revient, les alertes passées et l annonce non', function()
	newRun()
	play(700)
	save()
	play(100)
	T.assertEqual(game.worldObject.playerSaveData.facts.ds_steve_back, 500, 'la sauvegarde ne bouge plus')
	T.assertEqual(left(), 400)
	reload()
	play(1)
	T.assertEqual(left(), 499)
	T.assertEqual(#env.messages, 0, '10 minutes déjà annoncées')
	T.assertEqual(screen(), 'STEVE 8:19')
	play(200)
	T.assertEqual(#env.messages, 1)
	for name, value in pairs(env.player.facts) do
		T.assertTrue(name:find('^ds_') and type(value) == 'number', 'des nombres seulement')
	end
end)

T.test('sauvegarde automatique faite à la prise, avant le premier compte : 20 minutes', function()
	newRun(nil, { before = true })
	play(60)
	takeAntidote()
	save()
	play(300)
	for _ = 1, 2 do
		local data = game.worldObject.playerSaveData
		reload()
		game.worldObject.playerSaveData = { facts = data.facts }
		play(1)
		T.assertEqual(left(), 1199)
		T.assertEqual(env.messages[1].text, steve_timer.START.text)
	end
end)

T.test('mort puis reprise d avant la prise : le compte disparaît jusqu à la prise', function()
	newRun(nil, { before = true })
	play(10)
	save()
	takeAntidote()
	play(50)
	env.player.dead = true
	reload({ before = true })
	play(100)
	T.assertEqual(left(), nil)
	T.assertEqual(screen(), '')
	takeAntidote()
	play(1)
	T.assertEqual(left(), 1199)
end)

T.test('anciennes sauvegardes : aucune erreur, le compte de l aller est ignoré', function()
	-- Avant la prise : ni compte, ni effet.
	newRun({ ds_steve = 12, ds_steve_grace = 1 }, { before = true })
	play(100)
	T.assertEqual(left(), nil)
	T.assertEqual(env.losses, 0)
	-- Après la prise : tout le temps.
	for _, facts in ipairs({ { ds_steve = 12, ds_steve_antidote = 1, ds_steve_grace = 1 }, { ds_battery = 0.5 },
		{ ds_steve_back = 'abc' }, { ds_steve_back = 0 / 0 }, { ds_steve_back = 1e9 } }) do
		newRun(facts)
		play(1)
		T.assertEqual(left(), 1199)
		T.assertEqual(env.losses, 0)
	end
end)

T.test('sauvegarde à 10 s de la fin : 3 minutes, toujours les mêmes, une fois par partie', function()
	T.assertEqual(config.steve.reload, 180)
	newRun()
	play(1190)
	save()
	for _ = 1, 3 do -- recharger la même sauvegarde n'enlève ni n'ajoute rien
		local data = game.worldObject.playerSaveData
		reload()
		game.worldObject.playerSaveData = { facts = data.facts }
		play(1)
		T.assertEqual(left(), 179)
		T.assertEqual(#env.messages, 0)
	end
	play(119)
	T.assertEqual(#env.messages, 2, '2 et 1 minute')
	-- Une sauvegarde faite ensuite n'en rend plus : recharger ne gagne pas de temps.
	save()
	reload()
	play(1)
	T.assertEqual(left(), 59)
	play(60)
	T.assertEqual(env.losses, 1)
end)

T.test('Fuite : prendre l antidote ne lance rien et n affiche rien', function()
	newRun(nil, { before = true })
	env.owner.features.escape = true
	takeAntidote()
	play(100)
	T.assertEqual(left(), nil)
	T.assertEqual(screen(), '')
	T.assertEqual(#env.messages, 0)
end)

T.test('Fuite cochée, autre carte ou option coupée : aucun compte', function()
	for _, change in ipairs({
		function() env.owner.features.escape = true end,
		function() env.owner.currentMapID = 'quarantine' end,
		function() config.steve.enabled = false end,
	}) do
		newRun()
		change()
		play(2000)
		T.assertEqual(left(), nil)
		T.assertEqual(env.losses + #env.messages + #env.layers, 0)
		config.steve.enabled = true
	end
end)

T.test('panne : le compte s arrête, la partie continue, l affichage disparaît', function()
	newRun()
	play(10)
	env.player.setFact = function() error('facts illisibles') end
	play(2000)
	T.assertEqual(env.losses, 0)
	T.assertEqual(screen(), '')
	-- L'échec du jeu refuse : le joueur garde la main, sans boucle d'erreurs.
	newRun()
	local tries = 0
	game.goToGameOverState = function() tries = tries + 1 error('échec impossible') end
	play(1300)
	T.assertEqual(tries, 1)
	T.assertEqual(rawget(env.player, 'createGameOverIndicator'), nil)
end)

-- ---------------------------------------------------------------------------
-- Affichage
-- ---------------------------------------------------------------------------

--- Zones du reste du HUD, en px : { nom, x0, y0, x1, y1 }.
local function others(w, h)
	local L, s = hud_overlay.LAYOUT, h / 720
	return {
		{ 'compteurs du mod', 0, h * L.clusterY, w * 0.35, h * 0.30 },
		-- dialogue_box_small.lua:45 et dialogue_mobile.lua:66 : 100 px du haut, 400 de large
		{ 'appel radio du jeu', 0, 100 * s, 540 * s, 260 * s },
		{ 'message du mod', 0, h * L.messageY, w, h * 0.42 },
		{ 'arme, batterie, infection', 0, h * 0.60, w * 0.35, h },
		-- generic_text_indicator.lua:69 : centre - 240, avec son conseil au-dessous
		{ 'échec, partie enregistrée', 0, h / 2 - 240 * s, w, h },
	}
end

T.test('en haut au centre, entier, sans toucher au reste du HUD', function()
	for _, size in ipairs({ { 1280, 720 }, { 1920, 1080 }, { 2560, 1440 }, { 3840, 2160 } }) do
		for _, large in ipairs({ false, true }) do
			local w, h = size[1], size[2]
			config.hud.overlay.largeText = large
			newRun(nil, { w = w, h = h })
			play(2)
			local plain = shown()
			T.assertEqual(#plain, 2)
			T.assertNear((plain[1].x + plain[2].x + plain[2].font:getWidth(plain[2].text)) / 2, w / 2,
				12 * h / 720, 'centré')
			config.hud.overlay.largeText = nil
			local x0, y0, x1, y1 = w, h, 0, 0
			for _, p in ipairs(env.prints) do -- contour compris
				x0, y0 = math.min(x0, p.x), math.min(y0, p.y)
				x1 = math.max(x1, p.x + p.font:getWidth(p.text))
				y1 = math.max(y1, p.y + p.font:getHeight())
			end
			T.assertTrue(x0 >= 0 and y0 >= 0 and x1 <= w)
			for _, zone in ipairs(others(w, h)) do
				T.assertTrue(x1 <= zone[2] or x0 >= zone[4] or y1 <= zone[3] or y0 >= zone[5],
					w .. 'x' .. h .. ' : ' .. zone[1])
			end
		end
	end
end)

T.test('sous deux minutes : rouge, et un battement par seconde', function()
	newRun({ ds_steve_back = 181 })
	play(60)
	T.assertEqual(shown()[2].red, hud_overlay.COLORS.text[1])
	play(1.25)
	local seen = {}
	for _ = 1, 8 do
		play(1 / 8)
		T.assertEqual(shown()[2].red, hud_overlay.COLORS.danger[1])
		seen[#seen + 1] = shown()[2].alpha
	end
	table.sort(seen)
	T.assertTrue(seen[1] >= 255 * 0.5, 'toujours lisible')
	T.assertTrue(seen[8] - seen[1] > 60, 'il bat')
	config.hud.overlay.reducedMotion = true
	play(1 / 8)
	T.assertEqual(shown()[2].alpha, 255, 'fixe si le joueur réduit les mouvements')
	config.hud.overlay.reducedMotion = nil
end)

T.test('affichage en panne : retiré, le compte et les messages continuent', function()
	newRun()
	play(1)
	env.failPrint = true
	play(1)
	env.failPrint = false
	play(600)
	T.assertEqual(screen(), '')
	T.assertEqual(#alerts(), 1)
	env.layers[1].broken = nil -- la couche sert à tous les tests
end)

T.test('textes : les douze langues du jeu, complets, en deux lignes', function()
	local texts = {}
	_G.translation = { defaultTexts = {}, addBulk = function(language, list) texts[language] = list end }
	local LANGUAGES = { 'en', 'fr', 'ger', 'spa', 'ptbr', 'pl', 'ru', 'tr', 'cn', 'cns', 'jp', 'kr' }
	for _, language in ipairs(LANGUAGES) do translation.defaultTexts[language] = {} end
	package.loaded['localization/steve_timer'] = nil
	require('localization/steve_timer')
	for _, language in ipairs(LANGUAGES) do
		for key in pairs(texts.en) do
			T.assertTrue((texts[language][key] or '') ~= '', language .. ' ' .. key)
		end
		for _, alert in ipairs(steve_timer.ALERTS) do
			local title, sub = hud_overlay.splitMessage(texts[language][alert.key])
			T.assertTrue(sub ~= nil and #title < 70, language .. ' ' .. alert.key)
			T.assertTrue(sub:find(tostring(alert.at / 60), 1, true) ~= nil, language .. ' ' .. alert.key)
		end
	end
	for _, alert in ipairs(steve_timer.ALERTS) do T.assertEqual(texts.en[alert.key], alert.text) end
	local start = steve_timer.START
	T.assertEqual(texts.en[start.key], start.text)
	for _, language in ipairs(LANGUAGES) do
		local _, sub = hud_overlay.splitMessage(texts[language][start.key])
		T.assertTrue(sub ~= nil and sub:find(tostring(config.steve.minutes), 1, true) ~= nil, language)
	end
	translation.defaultTexts = {}
	package.loaded['localization/steve_timer'] = nil
	require('localization/steve_timer') -- aucune langue connue : aucune erreur
end)

T.test('contrôleur : une image de jeu compte, un nouveau chargement repart de zéro', function()
	newRun()
	local calls, kept = 0, {}
	for _, name in ipairs({ 'update', 'stop' }) do kept[name] = steve_timer[name] end
	steve_timer.update = function(owner, dt)
		T.assertTrue(owner == controller)
		calls = calls + dt
	end
	local stopped = 0
	steve_timer.stop = function() stopped = stopped + 1 end
	local update = controller.updateGlobal
	controller.updateGlobal = function() end
	controller.mode, controller.director, controller.escape = 'global', nil, nil
	controller.currentWorldObj, controller.currentMapID = nil, 'antidote'
	pcall(controller.update, controller, 0.5)
	controller.updateGlobal = update
	pcall(controller.teardownMode, controller)
	for name, fn in pairs(kept) do steve_timer[name] = fn end
	T.assertEqual(calls, 0.5)
	T.assertEqual(stopped, 1)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
