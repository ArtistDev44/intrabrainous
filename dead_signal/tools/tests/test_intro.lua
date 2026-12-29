-- DEAD SIGNAL — introduction d'ANTIDOTE dans le VRAI écran de récit du jeu.
--
-- Réels ici (bytecode extrait) : gui, NarrationBackground, TextSpooler, HUDKeyPrompt,
-- états, couches, clavier, images du jeu (cache, quads), game.lua (arrêt et reprise de la
-- partie, HUD) et main_state.lua (temps du niveau). Imités : LÖVE, polices, joueur, monde,
-- et la peinture elle-même (vraies images : ds_test_story_painter.py).
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/gui/narration_background.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
local log = require('scripts/log')

-- ---------------------------------------------------------------------------
-- Le jeu : tout global absent devient un objet inerte, nul en calcul
-- ---------------------------------------------------------------------------
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return nil end
local function number(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow' }) do meta[op] = number end
function meta.__unm() return 0 end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end

local realRequire = require
local loaded = { utf8 = { len = function(text) return #text end, offset = function(_, n) return n end,
	char = string.char, codepoint = string.byte } } -- fourni par LÖVE ; textes du test en ASCII
_G.require = function(name)
	if name:sub(1, 8) == 'scripts/' then return realRequire(name) end
	if loaded[name] == nil then
		local chunk = loadfile(ROOT .. name .. '.lua')
		loaded[name] = true
		loaded[name] = chunk and (chunk() or true) or inert(name)
	end
	return loaded[name]
end

local TEXTS = { ds_intro_1 = 'La ville est tombee.', ds_intro_2 = 'Trois jours.', ds_intro_3 = 'La planque.',
	ds_intro_4 = 'Steve : Ils m\'ont mordu.' }
package.loaded['scripts/antidote_data'] = { story = {
	{ image = 'ds_story_city', key = 'ds_intro_1' }, { image = 'ds_story_city', key = 'ds_intro_2' },
	{ image = 'ds_story_bite', key = 'ds_intro_3' }, { image = 'ds_story_leave', key = 'ds_intro_4' } } }
local STORY = package.loaded['scripts/antidote_data'].story
_G._T = function(key, default) return TEXTS[key] or default or key end

local font = setmetatable({ getWidth = function(_, text) return #text * 8 end,
	getWrap = function(_, text) return #text * 8, { text } end }, { __index = function()
	return function() return 20 end -- toutes les hauteurs
end })
local Quad = {} -- le jeu ajoute ses méthodes aux classes de LÖVE (quad_loader.lua)
Quad.__index = Quad
debug.getregistry().Quad = Quad
local canvas = nil -- toile sur laquelle on dessine
local images = 0 -- images confiées à la carte graphique et pas encore rendues
_G.love = setmetatable({
	graphics = setmetatable({
		setCanvas = function(target) canvas = target end,
		getDimensions = function() return 1280, 720 end,
		newImage = function(data)
			assert(type(data) == 'table' and data.bytes, 'une image peinte, pas un fichier')
			images = images + 1
			return setmetatable({ getDimensions = function() return data.w, data.h end,
				release = function() images = images - 1 end }, meta)
		end,
		newQuad = function(x, y, w, h)
			return setmetatable({ getViewport = function() return x, y, w, h end }, Quad)
		end,
		getFont = function() return font end,
	}, meta),
	mouse = setmetatable({ getX = function() return 640 end, getY = function() return 360 end, getPosition = function() return 640, 360 end,
		isDown = function() return false end }, meta),
	keyboard = { isDown = function() return false end },
	system = setmetatable({ getProcessorCount = function() return 2 end }, meta),
	thread = { getChannel = function() return inert('canal') end, newThread = function() return inert('fil') end },
	timer = { getTime = function() return 0 end },
	image = { newImageData = function(w, h, _, bytes) return { w = w, h = h, bytes = bytes, release = function() end } end },
}, meta)
_G.game = {}
_G.MAIN_THREAD, _G.HALT_GAME, _G.DEBUG_MODE, _G.gameHalt = true, false, false, false
_G.bit = package.loaded.bit
_G.frameTime = 1 / 60
_G.getScreenSize = function() return 1280, 720 end
_G.getScreenWidth = function() return 1280 end
_G.getScreenHeight = function() return 720 end
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
_G.fonts = { get = function() return font end }
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/extrastring', 'engine/classify',
	'engine/color', 'engine/scaling', 'engine/events', 'engine/filecache', 'engine/quad_loader',
	'engine/game_state_service', 'engine/layer_renderer', 'engine/input_service', 'engine/gui',
	'game/game', 'game/gui/text_spooler', 'game/gui/narration_background', 'game/gui/hud/hud_key_prompt' }) do
	require(name)
end
resolutionHandler.resolutionRelation = 1280 / 720
scaling.onResolutionChanged(1280, 720)

-- Les lots de dessin restent hors du test : chaque élément note ce qu'il dessine.
local created, sprites = {}, {}
local createElement = gui.create
function gui.create(name, ...)
	local element = createElement(name, ...)
	created[#created + 1], element.introName = element, name
	function element:allocateSprite(_, quad, x, y, _, w, h)
		sprites[quad] = { x, y, w, h }
		return {}, {}
	end
	element.allocateRoundedRectangle = function() return {} end
	element.deallocateSprite, element.deallocateRoundedRectangle = function() end, function() end
	return element
end

-- ---------------------------------------------------------------------------
-- Une partie qui tourne : vrai mainState, une image = états puis couches
-- ---------------------------------------------------------------------------
local intro = require('scripts/intro')
local story_painter = require('scripts/story_painter')
local refused = {} -- tableaux que le peintre refuse
function story_painter.paint(_, _, _, image)
	if refused[image] then error('tableau absent', 0) end
	return 640, image == 'ds_story_leave' and 396 or 360, 'octets'
end
local SCREEN, PROMPT = 'NarrationBackground', 'HUDKeyPrompt'
local player, world, keys, scene

game.mainFrameBufferObject = 'toile du jeu'
game.mainState = require('game/main_state')
game.mainRenderer = { draw = function() gui.performDrawing() end }
game.mainInputHandler = { handleKeyPress = function(_, key) keys[#keys + 1] = key end,
	onJoyPress = function(_, key) keys[#keys + 1] = key end }
game.updateDynamicObjects = function(dt) intro.update(dt) end
frameController.getFrameCount = function() return 0 end
dialogueHandler.isActive = function() return false end
mainMenu.getIngameMenuCreated = function() return false end
cutscene.state = { getCutscene = function() return scene end }
_G.getPlayerActor = function() return player end

local function newWorld()
	local value = inert('monde')
	value.getLevelFinished = function() return false end
	return value
end

local function start(seen)
	intro.stop()
	for i = #created, 1, -1 do
		if created[i]:isValid() then created[i]:kill() end
		created[i] = nil
	end
	for quad in pairs(sprites) do sprites[quad] = nil end
	keys, scene, refused, log.errors = {}, nil, {}, {}
	player = inert('joueur')
	player.input, player.camera = true, true
	player.setInputState = function(self, on) self.input = on end
	player.setCameraEnabled = function(self, on) self.camera = on end
	world = newWorld()
	game.worldObject, game.playerActor, game.levelTime, game.hudHidden = world, player, 0, false
	game.startMainStates()
	game.startInputHandler()
	inputService:setInputType(inputService.INPUT_TYPES.KEYBOARD)
	intro.prepare(world, seen)
end

local function frames(count)
	for _ = 1, count or 1 do
		gameStateService:updateStates(1 / 60)
		layerRenderer:draw()
		assert(canvas == nil, 'toile oubliee')
	end
end

local function last(name)
	for i = #created, 1, -1 do
		if created[i].introName == name then return created[i] end
	end
end

local function count(list, value)
	local n = 0
	for _, item in ipairs(list) do if item == value then n = n + 1 end end
	return n
end

--- Aucune trace des images du récit dans les tables du jeu.
local function assertNoImage(what)
	T.assertEqual(images, 0, what .. ' : images gardees')
	T.assertEqual(#cache.cachedTexturesList, 0, what)
	for _, store in ipairs({ quadLoader.allQuads, quadLoader.allQuadsByObjects, cache.cachedTextures, cache.texturesByID,
		cache.idsByTextures, cache.texturePaths, cache.texturePathsByID, cache.textureDimensions }) do
		T.assertEqual(next(store), nil, what .. ' : table du jeu')
	end
end

--- Le joueur a la main, et il ne reste rien de l'introduction.
local function assertPlayable(what)
	what = what .. ' : '
	T.assertFalse(intro.isOpen(), what .. 'encore ouverte')
	T.assertEqual(count(gameStateService.states, game.mainState), 1, what .. 'partie')
	T.assertEqual(#gameStateService.states, 1, what .. 'etats')
	T.assertEqual(count(layerRenderer.layers, game.mainRenderer), 1, what .. 'rendu')
	T.assertEqual(#layerRenderer.layers, 1, what .. 'couches')
	T.assertEqual(count(inputService.handlers, game.mainInputHandler), 1, what .. 'clavier')
	T.assertEqual(#inputService.handlers, 1, what .. 'gestionnaires')
	T.assertEqual(#game.hudBlockers, 0, what .. 'HUD bloque')
	T.assertFalse(game.hudHidden, what .. 'HUD')
	if player then
		T.assertTrue(player.input, what .. 'joueur')
		T.assertTrue(player.camera, what .. 'camera')
	end
	local before = game.levelTime
	frames(1)
	T.assertTrue(game.levelTime > before, what .. 'temps')
	inputService:handleKeyPress('w')
	T.assertEqual(keys[#keys], 'w', what .. 'touche')
end

--- `owner[name]` échoue une fois.
local function breakOnce(owner, name)
	local original = owner[name]
	owner[name] = function() owner[name] = original error('panne ' .. name) end
end

T.test('pages : textes de la meme image ensemble, tableau pose en bas, texte loin de Sean', function()
	start()
	local pages = intro.pages(STORY)
	T.assertEqual(#pages, 3)
	T.assertTableEqual(pages[1].text, { TEXTS.ds_intro_1, TEXTS.ds_intro_2 })
	T.assertTableEqual(pages[3].text, { TEXTS.ds_intro_4 })
	T.assertEqual(pages[2].background[1].quad, 'ds_story_bite')
	T.assertEqual(pages[2].background[1].align, gui.SIDES.BOTTOM)
	T.assertFalse(pages[1].alignTextToRight or false)
	T.assertTrue(pages[3].alignTextToRight)
end)

T.test('memoire : peint au chargement si l\'introduction doit passer, tout est rendu ensuite', function()
	start(true)
	T.assertEqual(images, 0, 'rien a montrer')
	start()
	T.assertEqual(images, 3)
	intro.prepare(world, false)
	T.assertEqual(images, 3, 'niveau relance avant l\'introduction')
	frames(20)
	inputService:handleKeyPress('escape')
	frames(2)
	T.assertEqual(images, 3, 'le fondu final les montre encore')
	frames(60)
	assertNoImage('fin')
	start()
	frames(5)
	inputService:handleKeyPress('escape')
	frames(2)
	intro.stop()
	T.assertFalse(last(SCREEN):isValid(), 'niveau quitte pendant le fondu')
	assertNoImage('fondu coupe')
	start()
	intro.stop()
	assertNoImage('niveau quitte avant l\'ouverture')
	T.assertEqual(#log.errors, 0)
end)

T.test('ouverture : partie arretee, image plein ecran, temps du niveau fige', function()
	start()
	frames(1)
	T.assertTrue(intro.isOpen())
	local time = game.levelTime
	frames(120)
	T.assertEqual(game.levelTime, time, 'ni zombie ni compte a rebours')
	T.assertEqual(count(layerRenderer.layers, game.mainRenderer), 0)
	T.assertTrue(game.hudHidden)
	T.assertFalse(player.input)
	T.assertFalse(player.camera)
	T.assertTableEqual(sprites.ds_story_city, { 0, 0, 1280, 720 })
	T.assertTableEqual({ last(SCREEN).targetColor:unpack() }, { 10, 8, 13, 255 })
	T.assertTrue(last(PROMPT):isValid())
	T.assertEqual(#log.errors, 0)
end)

T.test('la fin : le meme ecran avec ses textes, partie arretee puis rendue, images rendues', function()
	start(true)
	T.assertTrue(intro.show({ { image = 'ds_end_rest', key = 'ds_intro_1' }, { image = 'ds_end_dawn', key = 'ds_intro_2' } }))
	T.assertTrue(intro.isOpen())
	T.assertTrue(intro.isShowing())
	T.assertEqual(images, 2)
	local time = game.levelTime
	frames(60)
	T.assertEqual(game.levelTime, time, 'ni compte a rebours ni infecte')
	inputService:handleKeyPress('escape')
	T.assertFalse(intro.isOpen())
	T.assertTrue(intro.isShowing(), 'fondu en cours')
	frames(60)
	T.assertFalse(intro.isShowing())
	intro.update(1 / 60)
	assertPlayable('fin')
	assertNoImage('fin')
	T.assertEqual(#log.errors, 0)
end)

T.test('fin normale : une touche par texte, puis fondu et main rendue une seule fois', function()
	start()
	frames(20)
	local screen, seen, starts = last(SCREEN), {}, 0
	local original = game.startMainStates
	game.startMainStates = function() starts = starts + 1 original() end
	for _ = 1, 40 do
		if not intro.isOpen() then break end
		seen[screen.stage] = true
		inputService:handleKeyPress('space')
		frames(20)
	end
	T.assertTrue(seen[1] and seen[2] and seen[3], 'les trois images')
	T.assertEqual(#keys, 0, 'aucune touche pour le jeu')
	frames(60)
	T.assertFalse(screen:isValid(), 'ecran detruit')
	T.assertFalse(last(PROMPT):isValid(), 'invite retiree')
	intro.stop()
	game.startMainStates = original
	T.assertEqual(starts, 1)
	assertPlayable('fin')
	T.assertEqual(#log.errors, 0)
end)

T.test('clic, et bouton de la manette', function()
	start()
	frames(20)
	local screen = last(SCREEN)
	T.assertFalse(screen.spoolDone)
	gui.handleClick(640, 360, 1) -- main.lua:787 puis 810
	gui.handleMouseRelease(640, 360, 1)
	T.assertTrue(screen.spoolDone, 'le texte s\'affiche en entier')
	inputService:setInputType(inputService.INPUT_TYPES.JOYSTICK)
	inputService:onJoyPress('a')
	T.assertFalse(screen.spoolDone, 'texte suivant')
	inputService:onJoyPress('x')
	frames(60)
	assertPlayable('manette')
end)

T.test('Echap passe tout ; X du clavier, non', function()
	start()
	frames(5)
	inputService:handleKeyPress('x')
	T.assertTrue(intro.isOpen())
	inputService:handleKeyPress('escape')
	T.assertFalse(intro.isOpen())
	T.assertEqual(#keys, 0, 'pas de menu pause')
	inputService:handleKeyPress('escape')
	T.assertEqual(keys[1], 'escape', 'pendant le fondu, le jeu a deja la main')
	frames(2)
	T.assertTrue(last(SCREEN):isValid(), 'fondu en cours')
	T.assertFalse(gui.handleClick(640, 360, 1), 'le clic va au jeu')
	frames(60)
	assertPlayable('Echap')
end)

T.test('deux appuis pendant le fondu entre deux images : rien n\'est saute', function()
	start()
	frames(20)
	local screen = last(SCREEN)
	for _ = 1, 10 do
		if screen.advancing then break end
		inputService:handleKeyPress('space')
	end
	T.assertTrue(screen.advancing)
	inputService:handleKeyPress('space')
	inputService:handleKeyPress('space')
	T.assertTrue(intro.isOpen())
	frames(30)
	T.assertEqual(screen.stage, 2)
end)

T.test('jamais deux fois : sauvegarde, introduction passee, mort sur le meme monde', function()
	start(true)
	frames(30)
	T.assertEqual(#created, 0, 'sauvegarde')
	intro.stop()
	intro.prepare(world, false)
	frames(30)
	T.assertEqual(#created, 0, 'mort apres une reprise')
	start()
	frames(5)
	intro.stop()
	intro.prepare(world, false)
	frames(30)
	T.assertFalse(intro.isOpen(), 'mort apres l\'introduction')
	assertPlayable('mort')
	game.worldObject = newWorld()
	intro.prepare(game.worldObject, false)
	frames(1)
	T.assertTrue(intro.isOpen(), 'nouvelle partie')
end)

T.test('attend la fin de la scene du jeu, abandonne apres quelques secondes', function()
	start()
	scene = {}
	frames(10)
	T.assertFalse(intro.isOpen())
	scene = nil
	frames(1)
	T.assertTrue(intro.isOpen())
	start()
	scene = {}
	frames(60 * intro.PATIENCE + 10)
	scene = nil
	frames(10)
	T.assertEqual(#created, 0)
	assertNoImage('abandon')
	assertPlayable('abandon')
end)

T.test('tableau refuse : sa page garde le texte sur fond noir, les autres leur image', function()
	start()
	intro.stop()
	log.errors, refused = {}, { ds_story_city = true }
	intro.prepare(world, false)
	T.assertEqual(images, 2)
	T.assertEqual(#log.errors, 1)
	frames(20)
	T.assertTrue(intro.isOpen())
	T.assertEqual(sprites.ds_story_city, nil)
	local pages = last(SCREEN).cfg
	T.assertEqual(#pages[1].text, 2)
	T.assertTableEqual({ pages[1].backgroundColor:unpack() }, { 0, 0, 0, 255 })
	T.assertEqual(pages[2].background[1].quad, 'ds_story_bite')
	inputService:handleKeyPress('escape')
	frames(60)
	assertPlayable('tableau refuse')
end)

T.test('panne en donnant ou en rendant une image : la partie continue', function()
	for _, step in ipairs({ { cache, 'newImage' }, { quadLoader, 'load' }, { love.timer, 'getTime' } }) do
		start()
		intro.stop()
		log.errors = {}
		breakOnce(step[1], step[2])
		intro.prepare(world, false)
		T.assertEqual(#log.errors, 1, step[2])
		frames(5)
		T.assertTrue(intro.isOpen(), step[2])
		intro.stop()
		T.assertEqual(images, 0, step[2])
		frames(1)
		assertPlayable(step[2])
	end
	start()
	frames(5)
	breakOnce(cache, 'removeImage')
	inputService:handleKeyPress('escape')
	frames(60)
	T.assertEqual(#log.errors, 1)
	assertPlayable('image non rendue')
	-- L'image perdue par cette panne provoquée ne doit pas fausser la suite.
	images = 0
	for _, store in ipairs({ cache.cachedTextures, cache.texturesByID, cache.idsByTextures, cache.texturePaths, cache.textureDimensions }) do
		for key in pairs(store) do store[key] = nil end
	end
end)

T.test('sans texte, ou sans joueur', function()
	start()
	package.loaded['scripts/antidote_data'].story = nil
	frames(5)
	package.loaded['scripts/antidote_data'].story = STORY
	T.assertEqual(#created, 0)
	assertPlayable('sans texte')
	start()
	player, game.playerActor = nil, nil
	frames(5)
	T.assertTrue(intro.isOpen())
	inputService:handleKeyPress('escape')
	frames(60)
	assertPlayable('sans joueur')
end)

T.test('panne a l\'ouverture : la partie continue', function()
	for _, step in ipairs({ { _G, 'color' }, { gui, 'create' }, { _G, 'getScreenSize' }, { game, 'stopMainStates' },
		{ game, 'stopInputHandler' }, { gameStateService, 'addState' }, { layerRenderer, 'addLayer' },
		{ inputService, 'addHandler' }, { game, 'addHUDBlocker' } }) do
		start()
		breakOnce(unpack(step))
		frames(3)
		T.assertFalse(intro.isOpen(), step[2])
		for _, element in ipairs(created) do T.assertFalse(element:isValid(), step[2] .. ' : ecran oublie') end
		T.assertTrue(#log.errors > 0, step[2])
		assertPlayable(step[2])
	end
	start()
	breakOnce(player, 'setCameraEnabled')
	frames(3)
	assertPlayable('camera')
end)

T.test('panne pendant l\'ecran : dessin, element, touche, fermeture', function()
	for _, name in ipairs({ 'think', 'updateSprites', 'draw', 'onKeyPress', 'close' }) do
		start()
		frames(5)
		breakOnce(last(SCREEN), name)
		inputService:handleKeyPress(name == 'close' and 'escape' or 'space')
		frames(3)
		T.assertFalse(last(SCREEN):isValid(), name)
		assertPlayable(name)
	end
	start()
	frames(5)
	last(SCREEN):kill() -- game.remove détruit tous les éléments
	frames(1)
	assertPlayable('ecran detruit par autre chose')
end)

T.test('panne en rendant la main : le reste est rendu quand meme', function()
	for _, step in ipairs({ { 'startInputHandler', game }, { 'removeState', gameStateService },
		{ 'removeLayer', layerRenderer }, { 'removeHandler', inputService }, { 'removeHUDBlocker', game },
		{ 'setInputState' }, { 'setCameraEnabled' } }) do
		start()
		frames(5)
		breakOnce(step[2] or player, step[1])
		inputService:handleKeyPress('escape')
		T.assertFalse(intro.isOpen(), step[1])
		T.assertEqual(count(gameStateService.states, game.mainState), 1, step[1])
		T.assertEqual(player.input, step[1] ~= 'setInputState', step[1])
		T.assertEqual(player.camera, step[1] ~= 'setCameraEnabled', step[1])
	end
	-- Rien de ces pannes provoquées ne doit déborder sur la suite.
	for _, list in ipairs({ gameStateService.states, layerRenderer.layers, inputService.handlers, game.hudBlockers }) do
		for i = #list, 1, -1 do list[i] = nil end
	end
end)

T.test('le controleur ferme l\'ecran en quittant le mode', function()
	local file = assert(io.open('../../files/scripts/controller.lua', 'r'))
	local source = file:read('*a')
	file:close()
	T.assertTrue(source:find('function controller:teardownMode%(%).-\n%s+intro%.stop%(%)') ~= nil)
	T.assertTrue(source:find('function controller:update%(dt%)%s+intro%.update%(dt%)') ~= nil)
	T.assertTrue(source:find('intro.prepare(game.worldObject, self.resumed or antidote.introPlayed(cutscene))', 1, true) ~= nil)
	start()
	frames(5)
	intro.stop()
	T.assertFalse(last(SCREEN):isValid())
	assertNoImage('demontage')
	frames(1)
	assertPlayable('demontage')
end)

T.test('entre le chargement et l\'introduction, la carte est couverte', function()
	local added, drawn, removed = {}, 0, 0
	local previous = priorityRenderer
	priorityRenderer = { add = function(_, o) added[#added + 1] = o end, remove = function() removed = removed + 1 end }
	local g = love.graphics
	local saved = { g.push, g.pop, g.origin, g.rectangle, g.setColor }
	g.push, g.pop, g.origin, g.setColor = function() end, function() end, function() end, function() end
	g.rectangle = function() drawn = drawn + 1 end
	intro.stop()
	intro.prepare({}, false)
	T.assertEqual(#added, 1)
	added[1].draw()
	T.assertEqual(drawn, 1, 'voile dessiné avant l\'écran')
	intro.stop()
	added[1].draw()
	T.assertEqual(drawn, 1, 'plus rien ensuite')
	T.assertEqual(removed, 1)
	g.push, g.pop, g.origin, g.rectangle, g.setColor = unpack(saved)
	priorityRenderer = previous
end)

T.test('le voile ne reste jamais : ecran bloque ou autre chose affiche', function()
	local previous = priorityRenderer
	local covered = 0
	priorityRenderer = { add = function() covered = covered + 1 end, remove = function() covered = covered - 1 end }
	start()
	T.assertEqual(covered, 1)
	scene = {}
	frames(3)
	T.assertEqual(covered, 1, 'scene du niveau, quelques images')
	frames(60 * intro.VEIL_MAX)
	T.assertEqual(covered, 0, 'bloque : voile leve')
	T.assertTrue(intro.isPending(), 'l\'ecran reste attendu')
	scene = nil
	frames(1)
	T.assertTrue(intro.isOpen())
	start()
	frameController.getFrameCount = function() return 1 end
	frames(1)
	T.assertEqual(covered, 0, 'fenetre affichee : voile leve aussitot')
	frameController.getFrameCount = function() return 0 end
	start()
	scene = {}
	intro.update(3)
	T.assertEqual(covered, 1, 'une longue image ne leve pas le voile')
	intro.stop()
	priorityRenderer = previous
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
