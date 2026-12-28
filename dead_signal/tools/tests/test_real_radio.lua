-- DEAD SIGNAL — Sean et Steve pendant la partie (scripts/radio.lua) dans le VRAI moteur de dialogue du jeu.
--
-- Réels ici : la carte livrée et ses dialogues ; dialogue_handler, dialogue et
-- dialogue_mobile ; le petit cadre et son texte qui se déroule (dialogue_box_small,
-- dialogue_box, text_spooler) ; les cinématiques et leur démarrage (cutscene, cutscene_state,
-- cutscene_cleanup_state, cutscene_part et les actions de la carte). Imités :
-- la fenêtre qui porte le cadre, les polices, le joueur et le son, qui note ce qu'on joue.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/dialogue/dialogue_mobile.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
local controller = require('scripts/controller')
local config = require('scripts/config')
local log = require('scripts/log')
local DATA = require('scripts/antidote_data')
local antidote = require('scripts/antidote')
local guide = require('scripts/guide')
local CALLS, THOUGHTS = DATA.radio, DATA.thoughts
package.path = package.path .. ';' .. ROOT .. '?.lua'

-- La carte, décompressée par Python (LuaJIT n'a pas zlib) puis lue par le jeu.
local pipe = io.popen([[python3 -c "import sys, zlib; sys.stdout.buffer.write(zlib.decompress(open('../../files/maps/antidote.gdsmap', 'rb').read()))"]])
local raw = pipe:read('*a')
pipe:close()
_G.love = { filesystem = {}, math = {}, data = {} }
local MAP = require('engine/bitser').loads(raw)
_G.love = nil

local TEXTS = {}
_G.translation = { addBulk = function(lang, list) TEXTS[lang] = list end }
dofile('../../files/maps/antidote_localization.lua')

-- ---------------------------------------------------------------------------
-- Environnement : tout global absent devient un objet inerte, nul en calcul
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
package.preload.utf8 = function() -- celui de LÖVE : ici, une lettre = un octet
	return { codepoint = string.byte, char = string.char }
end
_G.require = function(name)
	if name:find('^game/dialogue/iv2') then return nil end -- dialogues de la campagne
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD, _G.MOD_DIRECTORY, _G.gameHalt = true, false, false
_G._T = function(key, fallback) return TEXTS.fr[key] or fallback or key end
_G._S = function(value) return value end
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
translation.verifyLocalizedText = _T
realRequire('engine/extramath')
realRequire('engine/extratable')
string.wrap = function(text) return text, 1, 20 end
string.withoutspaces = function(text) return (text:gsub('%s', '')) end

-- La fenêtre : le strict nécessaire pour porter le vrai cadre.
local classes = {}
local FONT = { getWidth = function() return 100 end, getHeight = function() return 18 end }
local ELEMENT = { w = 400, h = 110, isValid = function(self) return not self.killed end,
	kill = function(self) self.killed = true end, getPos = function() return 0, 0 end,
	setFont = function(self) self.fontObject = FONT end, _getBestFont = function() return FONT, 40 end }
for _, name in ipairs({ 'init', 'initVisual', 'setSize', 'setHeight', 'setPos', 'setDepth',
	'queueSpriteUpdate', 'show', 'hide', 'setDialogueBox', 'setTargetAlpha', 'setFlyInDistance', 'setBinding', 'setText', 'setKillEvent', 'addDepth' }) do
	ELEMENT[name] = function() end
end
gui.register = function(name, class, base)
	class.baseClass = classes[base] or ELEMENT
	setmetatable(class, { __index = class.baseClass })
	classes[name] = class
end
gui.create = function(name)
	local box = setmetatable({}, { __index = classes[name] or ELEMENT })
	box:init()
	box:initVisual()
	return box
end
gui.getClassTable = function(name) return classes[name] or inert(name) end
mainMenu.getIngameMenuCreated = function() return false end
local windows = 0 -- fenêtres du jeu ouvertes
frameController.getFrameCount = function() return windows end
quadLoader.getQuadStructure = function() return { quad = { getScaledSize = function() return 1, 1 end } } end
for _, name in ipairs({ 'game/gui/text_spooler', 'game/gui/dialogue/dialogue_box',
	'game/gui/dialogue/dialogue_box_small', 'game/dialogue/dialogue_handler', 'game/cutscenes/cutscene' }) do
	realRequire(name)
end
for _, name in ipairs({ 'base_cutscene_action', 'actor_base', 'wait', 'center_camera_on_player', 'face_actor',
	'dialogue_action', 'enable_extraction', 'mark_position_action' }) do
	realRequire('game/cutscenes/actions/' .. name)
end
for _, data in ipairs(MAP.cutscenes) do cutscene:reregister(data) end -- world.lua:4805

-- ---------------------------------------------------------------------------
-- La partie : joueur, cinématiques, zombies, son
-- ---------------------------------------------------------------------------
-- Un point du chemin dans chaque lieu d'appel, en cases (recit.py, RADIO).
local AT = { ds_radio_rue_1 = { 334.5, 355 }, ds_radio_pont_1 = { 200, 180 },
	ds_radio_route_1 = { 304, 168 }, ds_radio_bunker_1 = { 114, 58 } }
local SPAWN = { 50.6, 423.4 } -- le joueur démarre au chevet de Steve
-- Étapes déjà passées en arrivant à chaque lieu.
local function seen(...) return { 'ds_intro', 'ds_carambolage', ... } end
local TO_PONT = { 'ds_centre', 'ds_barrage', 'ds_pont', 'ds_camp' }
local SEEN = { ds_radio_rue_1 = seen(), ds_radio_pont_1 = seen(unpack(TO_PONT)) }
SEEN.ds_radio_route_1 = seen(unpack(TO_PONT))
SEEN.ds_radio_bunker_1 = seen('ds_centre', 'ds_barrage', 'ds_pont', 'ds_camp', 'ds_perimetre')
local FOUND = seen('ds_centre', 'ds_barrage', 'ds_pont', 'ds_camp', 'ds_perimetre', 'ds_bunker', 'ds_niveau3', 'ds_antidote')
local px, py, dead, played, stopped, saves
local player = { PLAYER = true, isDead = function() return dead end,
	getCenter = function() return px, py end, getPos = function() return px, py end }
for _, name in ipairs({ 'clearWeaponSelection', 'resetMoveState', 'getState', 'getWeapon', 'isValid',
	'onCutsceneStarted', 'goToDummyState', 'getViewSetTarget', 'onCutsceneReseting', 'onCutsceneFinished' }) do
	player[name] = function() end
end
_G.getPlayerActor = function() return player end
-- États du jeu en cours : le dernier ajouté est mis à jour, comme gameStateService.
local states = {}
gameStateService.addState = function(_, state) states[#states + 1] = state end
gameStateService.removeState = function(_, state)
	for i = #states, 1, -1 do if states[i] == state then table.remove(states, i) end end
end
local gameStart = cutscene.state.start
objects.getCategoryObjects = function() return {} end
sound.play = function(_, name) played[#played + 1] = name end
-- Tout ce qui arrêterait le joueur ou effacerait la flèche de guidage.
for _, hook in ipairs({ { game, 'hideHUD' }, { game, 'addHUDBlocker' }, { objectSelector, 'addBlocker' },
	{ movePosIndicator, 'reset' }, { player, 'setInputState' }, { player, 'setCameraEnabled' } }) do
	hook[1][hook[2]] = function() stopped = hook[2] end
end

game.getSaveFileName = function(name) return name end
game.worldObject.getSavePrefix = function() return 'ANTIDOTE' end
game.beginSaving = function(name)
	T.assertEqual(dialogueHandler.currentMobileIndex, nil, 'point de sauvegarde avant la parole')
	saves[#saves + 1] = name
end

local function go(x, y) px, py = x * 16, y * 16 end
local AFTER = {} -- scène -> remarque de Sean
for _, thought in ipairs(THOUGHTS) do AFTER[thought.scene] = thought end
--- Une étape passée et déjà commentée.
local function pass(id)
	cutscene:addPlayedCutsceneID(id)
	if AFTER[id] then dialogueHandler:addDialoguePlayed(AFTER[id].id) end
end
local function zombie(x, y, o)
	o = o or {}
	o.actor = { getCenter = function() return x, y end }
	return o
end
local function radioSounds()
	local list = {}
	for _, name in ipairs(played) do if name:find('^radio_') then list[#list + 1] = name end end
	return table.concat(list, ' ')
end

--- Ce que le jeu écrit puis relit : des données, ni fonctions ni objets.
local function onDisk(value)
	if type(value) ~= 'table' then return type(value) ~= 'function' and value or nil end
	if getmetatable(value) == meta then return nil end
	local copy = {}
	for k, v in pairs(value) do copy[k] = onDisk(v) end
	return copy
end
local function save() return { talks = onDisk(dialogueHandler:save()), scenes = onDisk(cutscene:saveRuntime()) } end

local radio = require('scripts/radio')

--- Chargement d'un niveau, neuf ou sauvegardé, dans l'ordre de world.lua:1415.
-- @param scenes étapes déjà passées et commentées ; resumed : partie rechargée d'un fichier
local function load(saved, scenes, resumed)
	dialogueHandler:init()
	dialogueHandler:reset()
	dialogueHandler:removeMapDialogue(MAP.dialogueData)
	dialogueHandler:addMapDialogue(MAP.dialogueData)
	cutscene:loadRuntime(saved and saved.scenes or { playedIDs = {} })
	if saved then dialogueHandler:load(saved.talks) end
	for _, id in ipairs(scenes or {}) do pass(id) end
	controller.radio, controller.resumed, windows, game.savingGame, saves = nil, resumed or false, 0, false, {}
	controller.zombies, controller.currentMapID, controller.playerDead = {}, 'antidote', false
	controller.currentWorldObj = { objects = {} }
	for _, group in ipairs(MAP.objects) do
		for i, data in ipairs(group.class == 'cutscene_trigger' and group.data or {}) do
			controller.currentWorldObj.objects[i] = { class = group.class, cutsceneID = data.cutsceneID,
				getCenter = function() return data.x + data.w / 2, data.y + data.h / 2 end,
				getDimensions = function() return data.w, data.h end }
		end
	end
	game.playerActor = player
	dead, played, stopped, states = false, {}, nil, {}
	cutscene.state.cutscene, cutscene.state.start = nil, gameStart
	radio.stop()
	go(unpack(SPAWN))
end

local fault
log.write = function(text) fault = text end

local lines, shown, full -- répliques affichées en entier, durée d'affichage, cadre complet
--- Une image de jeu.
local function frame()
	_G.frameTime, _G.gameDT = 1 / 60, 1 / 60
	if states[#states] then states[#states]:update(1 / 60) end
	radio.update(controller, 1 / 60)
	if controller.radio and controller.radio.failed then error(fault) end -- jamais avalée
	local talk = dialogueHandler.currentMobileDialogue
	local box = talk and talk.textBox
	if box then
		shown = shown + 1 / 60
		box:think()
		local done = box.spooledText == box.displayText
		if done and not full then lines[#lines + 1] = box.displayText end
		full = done
	end
end
--- Fait tourner le jeu. @return les répliques affichées en entier, et la durée d'affichage
local function run(seconds)
	lines, shown, full = {}, 0, false
	for _ = 1, seconds * 60 do frame() end
	return table.concat(lines, ' / '), shown
end
local function expected(id, lang)
	local list, base = {}, id:sub(1, -2)
	for i = 1, 9 do list[i] = TEXTS[lang or 'fr'][base .. i] end
	return table.concat(list, ' / ')
end

--- Durée prévue à la génération (duree, dans recit.py), en secondes.
function planned(id, lang)
	local total, base = 0, id:sub(1, -2)
	for i = 1, 9 do
		local text = TEXTS[lang][base .. i]
		if text then total = total + #text / 25 + 0.7 * select(2, text:gsub('[.!?] ', '')) + 1.5 end
	end
	return total
end

T.test('aller : quatre appels de Steve, un par lieu, sans arrêter le joueur ni toucher à la flèche', function()
	load(nil, { 'ds_intro' })
	T.assertEqual(run(5), '', 'dans la planque')
	T.assertEqual(#saves, 0)
	for i = 1, 4 do
		local call = CALLS[i]
		for _, id in ipairs(SEEN[call.id]) do pass(id) end
		go(unpack(AT[call.id]))
		played = {}
		local lines, seconds = run(20)
		T.assertEqual(lines, expected(call.id), call.id)
		T.assertEqual(radioSounds(), 'radio_on radio_off')
		T.assertTrue(math.abs(seconds - planned(call.id, 'fr')) < 0.4, call.id .. ' dure ' .. seconds .. ' s')
		T.assertEqual(run(20), '', call.id .. ' : une seule fois')
	end
	T.assertEqual(stopped, nil)
	-- Le dialogue ordinaire du jeu, celui des cinématiques, arrête bien le joueur.
	dialogueHandler:addDialogue('ds_pont_1')
	T.assertTrue(stopped ~= nil)
end)

T.test('en anglais aussi, un appel dure ce que prévoit recit.py', function()
	local french = TEXTS.fr
	TEXTS.fr = TEXTS.en
	local ok, err = pcall(function()
		for _, call in ipairs(CALLS) do
			load(nil, SEEN[call.id])
			go(unpack(AT[call.id]))
			local lines, seconds = run(20)
			T.assertEqual(lines, expected(call.id, 'en'))
			T.assertTrue(math.abs(seconds - planned(call.id, 'en')) < 0.4, call.id .. ' dure ' .. seconds .. ' s')
		end
	end)
	TEXTS.fr = french
	T.assertTrue(ok, err)
end)

T.test('pendant une chasse, l appel attend, puis arrive même un peu plus loin', function()
	load(nil, SEEN.ds_radio_rue_1)
	go(unpack(AT.ds_radio_rue_1))
	local hunter, sleeper, wary = zombie(px, py + 600), zombie(px, py, { dormant = true }), zombie(px, py, { senses = true })
	controller.zombies = { sleeper, wary, hunter }
	T.assertEqual(run(30), '')
	T.assertEqual(#played, 0)
	go(334.5, 344) -- 9 cases après le lieu
	hunter.senses = true -- il a perdu le joueur
	T.assertEqual(run(config.radio.calm - 0.5), '', 'pas dès la fin de la chasse')
	T.assertEqual(run(20), expected('ds_radio_rue_1'))
end)

T.test('pas d appel pendant une cinématique', function()
	load(nil, SEEN.ds_radio_pont_1)
	go(unpack(AT.ds_radio_pont_1))
	cutscene.state:setCutscene({})
	T.assertEqual(run(10), '')
	cutscene.state:setCutscene(nil)
	T.assertEqual(run(20), expected('ds_radio_pont_1'))
end)

T.test('après l antidote, les appels de Steve se taisent', function()
	load(nil, SEEN.ds_radio_bunker_1)
	pass('ds_niveau3')
	pass('ds_antidote')
	for _, call in ipairs(CALLS) do
		go(unpack(AT[call.id]))
		T.assertEqual(run(10), '', call.id)
	end
end)

T.test('un appel en attente est abandonné quand l antidote est trouvé', function()
	load(nil, SEEN.ds_radio_bunker_1)
	go(unpack(AT.ds_radio_bunker_1))
	controller.zombies = { zombie(px, py) }
	run(2)
	controller.zombies = {}
	pass('ds_antidote')
	go(12, 12)
	T.assertEqual(run(20), '')
end)

T.test('sauvegarde : un appel déjà joué ne revient pas, un appel à venir reste à venir', function()
	load(nil, SEEN.ds_radio_pont_1)
	local before = save()
	go(unpack(AT.ds_radio_pont_1))
	T.assertEqual(run(20), expected('ds_radio_pont_1'))
	local after = save()
	load(after)
	go(unpack(AT.ds_radio_pont_1))
	T.assertEqual(run(20), '')
	go(unpack(AT.ds_radio_rue_1))
	T.assertEqual(run(20), '', 'un lieu déjà dépassé reste muet')
	load(before)
	go(unpack(AT.ds_radio_pont_1))
	T.assertEqual(run(20), expected('ds_radio_pont_1'))
end)

T.test('sauvegarde faite pendant un appel : le jeu le reprend, une seule fois', function()
	load(nil, SEEN.ds_radio_pont_1)
	go(unpack(AT.ds_radio_pont_1))
	run(5)
	T.assertTrue(dialogueHandler:isMobileDialogueActive() ~= nil)
	local during = save()
	load(during)
	go(unpack(AT.ds_radio_pont_1))
	local lines = run(20)
	T.assertTrue(#lines > 0 and expected('ds_radio_pont_1'):sub(-#lines) == lines, lines)
	T.assertEqual(run(20), '')
end)

T.test('sauvegarde sans aucune trace de radio : la partie continue', function()
	-- Des étapes passées et leurs répliques notées par le jeu, aucun appel.
	local said = {}
	for _, id in ipairs(SEEN.ds_radio_route_1) do
		for _, thought in ipairs(THOUGHTS) do if thought.scene == id then said[thought.id] = true end end
	end
	load({ talks = { playedDialogue = said, allPlayedDialogue = said },
		scenes = { playedIDs = SEEN.ds_radio_route_1 } }, nil, true)
	go(unpack(AT.ds_radio_route_1))
	T.assertEqual(run(20), expected('ds_radio_route_1'))
	go(unpack(AT.ds_radio_rue_1))
	T.assertEqual(run(20), '')
	T.assertEqual(#saves, 0)
	-- Entre l'introduction et la rue : seule la remarque du départ manque.
	load({ talks = { playedDialogue = {}, allPlayedDialogue = { ds_intro_1 = true } }, scenes = { playedIDs = { 'ds_intro' } } }, nil, true)
	go(100, 440)
	T.assertEqual(run(15), expected('ds_depart_1'))
end)

-- ---------------------------------------------------------------------------
-- Les remarques de Sean
-- ---------------------------------------------------------------------------
local function at(thought) px, py = (thought.x0 + thought.x1) / 2, (thought.y0 + thought.y1) / 2 end

T.test('chaque étape : une remarque, une seule fois, sans arrêter le joueur ; la seule sauvegarde est celle de l antidote', function()
	load()
	local count = 0
	for _, thought in ipairs(THOUGHTS) do
		cutscene:addPlayedCutsceneID(thought.scene)
		at(thought)
		played = {}
		T.assertEqual(run(25), expected(thought.id), thought.id)
		if thought.scene == 'ds_antidote' then count = 1 end
		T.assertEqual(#saves, count, 'sauvegardes après ' .. thought.id)
		T.assertEqual(radioSounds(), '', 'Sean parle tout seul : aucun bruit de radio')
		T.assertEqual(run(5), '')
		T.assertEqual(#saves, count)
	end
	T.assertEqual(saves[1], 'ANTIDOTE - Start')
	T.assertEqual(stopped, nil)
end)

T.test('au départ, Sean parle tout de suite, mais après l écran d introduction', function()
	load()
	cutscene:addPlayedCutsceneID('ds_intro')
	windows = 1 -- le jeu affiche encore quelque chose : intro.lua attend, nous aussi
	T.assertEqual(run(4), '')
	windows = 0
	run(0.7)
	T.assertEqual(#saves, 0, 'aucune sauvegarde au départ')
	T.assertTrue(dialogueHandler:isMobileDialogueActive(), 'moins de 0,7 s après avoir la main')
end)

T.test('un zombie éveillé à moins de 640 px fait taire Sean, plus loin non', function()
	load(nil, { 'ds_intro', 'ds_carambolage' })
	cutscene:addPlayedCutsceneID('ds_centre')
	at(AFTER.ds_centre)
	controller.zombies = { zombie(px + 600, py) }
	T.assertEqual(run(10), '')
	controller.zombies = { zombie(px + 700, py), zombie(px + 100, py, { dormant = true }) }
	T.assertEqual(run(config.radio.thoughtCalm - 0.5), '')
	T.assertEqual(run(20), expected('ds_centre_1'))
end)

T.test('étape dépassée en combattant : sa remarque est abandonnée, la suivante est dite', function()
	load(nil, { 'ds_intro', 'ds_carambolage' })
	cutscene:addPlayedCutsceneID('ds_centre')
	at(AFTER.ds_centre)
	controller.zombies = { zombie(px, py) }
	run(3)
	cutscene:addPlayedCutsceneID('ds_barrage')
	at(AFTER.ds_barrage)
	controller.zombies = {}
	T.assertEqual(run(20), expected('ds_barrage_1'))
	T.assertEqual(run(20), '')
end)

T.test('un combat éloigne de l étape : la remarque est dite 300 px plus loin, plus à 900', function()
	for _, far in ipairs({ 300, config.radio.range + 100 }) do
		load(nil, { 'ds_intro' })
		cutscene:addPlayedCutsceneID('ds_carambolage')
		at(AFTER.ds_carambolage)
		controller.zombies = { zombie(px, py) }
		T.assertEqual(run(10), '')
		controller.zombies = {}
		px = AFTER.ds_carambolage.x1 + far
		T.assertEqual(run(20), far == 300 and expected('ds_carambolage_1') or '')
	end
end)

T.test('trop loin de l étape, la remarque se tait et laisse Steve appeler', function()
	load(nil, { 'ds_intro' })
	cutscene:addPlayedCutsceneID('ds_carambolage')
	go(unpack(AT.ds_radio_rue_1))
	local from = AFTER.ds_carambolage
	T.assertTrue((px - from.x1) ^ 2 + (from.y0 - py) ^ 2 > config.radio.range ^ 2)
	T.assertEqual(run(20), expected('ds_radio_rue_1'))
end)

T.test('étape passée pendant une phrase : elle va jusqu au bout, puis la suivante est dite', function()
	load(nil, { 'ds_intro', 'ds_carambolage', 'ds_centre', 'ds_barrage' })
	run(0.3)
	at(AFTER.ds_pont)
	cutscene.state:start('ds_pont') -- comme cutscene_trigger.lua:124
	T.assertEqual(run(3), '')
	T.assertTrue(dialogueHandler:isMobileDialogueActive())
	at(AFTER.ds_camp)
	cutscene.state:start('ds_camp')
	T.assertTrue(cutscene:hasPlayedCutsceneID('ds_camp'))
	T.assertTrue(dialogueHandler:isMobileDialogueActive(), 'toujours en train de parler')
	T.assertEqual(run(30), expected('ds_pont_1') .. ' / ' .. expected('ds_camp_1'))
	T.assertEqual(cutscene.state:getCutscene(), nil, 'la scène muette est finie')
end)

T.test('au retour, une étape qui passe ne coupe pas la remarque en cours', function()
	load(nil, FOUND)
	cutscene:addPlayedCutsceneID('ds_station')
	at(AFTER.ds_station)
	run(3)
	T.assertTrue(dialogueHandler:isMobileDialogueActive())
	cutscene.state:start('ds_retour')
	T.assertTrue(cutscene:hasPlayedCutsceneID('ds_retour'), 'la flèche passe à la suite')
	T.assertTrue(dialogueHandler:isMobileDialogueActive(), 'toujours en train de parler')
end)

T.test('la scène de fin, elle, coupe la parole', function()
	load(nil, FOUND)
	cutscene:addPlayedCutsceneID('ds_station')
	at(AFTER.ds_station)
	run(5)
	T.assertTrue(dialogueHandler:isMobileDialogueActive())
	cutscene.state:start('ds_soin')
	T.assertFalse(dialogueHandler:isMobileDialogueActive())
end)

T.test('le démarrage des scènes est rendu au jeu, même après une erreur, et n est pris qu une fois', function()
	load(nil, { 'ds_intro' })
	T.assertEqual(cutscene.state.start, gameStart)
	run(1)
	local ours = cutscene.state.start
	T.assertTrue(ours ~= gameStart)
	controller.radio = nil -- nouveau chargement sans démontage
	run(1)
	T.assertEqual(cutscene.state.start, ours)
	-- Une panne du jeu pendant le démarrage remonte telle quelle, et le jeu peut encore couper.
	local remove, new = dialogueHandler.removeMobileDialogues, cutscene.new
	cutscene.new = function() error('scène cassée', 0) end
	local ok, err = pcall(cutscene.state.start, cutscene.state, 'ds_pont')
	cutscene.new = new
	T.assertFalse(ok)
	T.assertEqual(err, 'scène cassée')
	T.assertEqual(dialogueHandler.removeMobileDialogues, remove)
	controller:teardownMode()
	T.assertEqual(cutscene.state.start, gameStart)
	controller:teardownMode()
	T.assertEqual(cutscene.state.start, gameStart)
end)

T.test('la remarque de Sean passe avant l appel de Steve, qui attend son tour', function()
	load(nil, { 'ds_intro', 'ds_carambolage' })
	cutscene:addPlayedCutsceneID('ds_centre')
	go(unpack(AT.ds_radio_rue_1))
	T.assertEqual(run(30), expected('ds_centre_1') .. ' / ' .. expected('ds_radio_rue_1'))
end)

T.test('antidote pris : une sauvegarde au calme, jamais en combat, et jamais deux', function()
	load(nil, { 'ds_intro', 'ds_bunker', 'ds_niveau3' })
	run(10)
	T.assertEqual(#saves, 0, 'rien avant l antidote')
	cutscene:addPlayedCutsceneID('ds_antidote')
	at(AFTER.ds_antidote)
	controller.zombies = { zombie(px, py) }
	run(10)
	T.assertEqual(#saves, 0, 'pas de sauvegarde en plein combat')
	controller.zombies = {}
	T.assertEqual(run(30), expected('ds_antidote_1'))
	T.assertEqual(#saves, 1)
	local written = save() -- écrite en fin d'image, avant le premier mot
	controller.radio = nil -- mort : retour à la sauvegarde sans recharger de fichier (world:reset)
	run(5)
	T.assertEqual(#saves, 1)
	load(written, nil, true)
	T.assertEqual(run(30), '', 'dite et gardée en mémoire du jeu')
	T.assertEqual(#saves, 0, 'la reprise ne réécrit pas')
	load(written, nil, true)
	run(5)
	T.assertEqual(#saves, 0)
end)

T.test('antidote pris en combat puis étape suivante : la sauvegarde a lieu quand même', function()
	load(nil, { 'ds_intro', 'ds_niveau3' })
	cutscene:addPlayedCutsceneID('ds_antidote')
	controller.zombies = { zombie(px, py) }
	run(3)
	cutscene:addPlayedCutsceneID('ds_retour')
	controller.zombies = {}
	run(30)
	T.assertEqual(#saves, 1)
end)

T.test('la carte ne demande aucune sauvegarde de fin de scène (save_on_finish)', function()
	local scenes = 0
	local function walk(value, seen)
		if value == 'save_on_finish' then error('action save_on_finish dans la carte') end
		if type(value) ~= 'table' or seen[value] then return end
		seen[value] = true
		if value.id == 'ds_antidote' and value.parts then scenes = scenes + 1 end
		for k, v in pairs(value) do walk(k, seen) walk(v, seen) end
	end
	walk(MAP, {})
	T.assertTrue(scenes > 0, 'scènes de la carte lues')
end)

T.test('le jeu enregistre déjà : on attend ; une panne de sauvegarde n empêche pas de parler', function()
	load()
	cutscene:addPlayedCutsceneID('ds_antidote')
	at(AFTER.ds_antidote)
	game.savingGame = true
	T.assertEqual(run(3), '')
	T.assertEqual(#saves, 0)
	game.savingGame = false
	local begin = game.beginSaving
	game.beginSaving = function() error('disque plein') end
	fault = nil
	local ok, lines = pcall(run, 30)
	game.beginSaving = begin
	T.assertTrue(ok, lines)
	T.assertEqual(lines, expected('ds_antidote_1'))
	T.assertTrue(fault:find('disque plein') ~= nil)
end)

T.test('Steve soigné : ni appel ni remarque en retard', function()
	load(nil, FOUND)
	cutscene:addPlayedCutsceneID('ds_retour')
	at(AFTER.ds_retour)
	controller.zombies = { zombie(px, py) }
	run(3)
	controller.zombies = {}
	cutscene:addPlayedCutsceneID('ds_soin')
	go(unpack(SPAWN))
	T.assertEqual(run(20), '')
end)

--- Le point que vise le joueur simulé : quelques cellules plus loin sur le chemin praticable
-- (la flèche en jeu ne donne que la direction générale, au joueur de trouver le passage).
local function aim(plan, dist, stage, px, py)
	if (stage.x - px) ^ 2 + (stage.y - py) ^ 2 < 60 ^ 2 then return stage.x, stage.y end
	local start = plan:cellAt(dist, px, py)
	if not start then return px, py end
	local path, stair = plan:trace(dist, start)
	if #path == 1 and not stair then return stage.x, stage.y end
	return plan:center(path[math.min(4, #path)])
end

--- Le trajet entier au pas de course, de la planque à la planque. Chaque
-- étape démarre par le code du jeu, même quand quelqu'un parle. Les escaliers et le monte-charge
-- déplacent le joueur comme scripts/floors.lua : dès qu'il entre dans leur rectangle.
local function race(lang)
	local texts = {} -- une lettre = un octet, comme dans le jeu une lettre = un signe
	for key, text in pairs(TEXTS[lang]) do texts[key] = text:gsub('[\194-\244][\128-\191]+', 'x') end
	TEXTS.fr = texts
	load()
	go(unpack(SPAWN))
	lines, shown, full = {}, 0, false
	local after = {} -- scène -> scène à voir avant (cutsceneRequirement de la carte)
	for _, group in ipairs(MAP.objects) do
		for _, data in ipairs(group.class == 'cutscene_trigger' and group.data or {}) do after[data.cutsceneID] = data.cutsceneRequirement end
	end
	local plan, keys, zones = guide.new(DATA.guide), {}, antidote.sceneZones(controller.currentWorldObj)
	for index, stage in ipairs(DATA.guide.stages) do
		local dist, left = plan:field(stage.cx, stage.cy, keys), 0
		while (stage.x - px) ^ 2 + (stage.y - py) ^ 2 > 12 ^ 2 do
			left = left + 1
			-- le retour traverse toute la carte : un quart d'heure au plus par étape
			T.assertTrue(left < 60 * 900, 'étape ' .. index .. ' sans fin')
			local x, y = aim(plan, dist, stage, px, py)
			local far = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if far > 0 then px, py = px + (x - px) / far * 1.5, py + (y - py) / far * 1.5 end -- 90 px/s
			for _, link in ipairs(DATA.floors.links) do
				if px >= link.x0 and px < link.x1 and py >= link.y0 and py < link.y1
					and (not link.scene or cutscene:hasPlayedCutsceneID(link.scene)) then px, py = link.x, link.y break end
			end
			for _, zone in ipairs(zones) do
				if math.abs(px - zone.x) <= zone.w and math.abs(py - zone.y) <= zone.h and not cutscene:hasPlayedCutsceneID(zone.id)
					and ((after[zone.id] or '') == '' or cutscene:hasPlayedCutsceneID(after[zone.id])) then
					T.assertFalse(zone.id == 'ds_soin' and dialogueHandler:isMobileDialogueActive(), 'coupé par la fin')
					-- ds_securite a des actions de caméra : hors du jeu, elle est seulement notée passée
					if zone.id == 'ds_securite' then cutscene:addPlayedCutsceneID(zone.id)
					else cutscene.state:start(zone.id) end
				end
			end
			frame()
		end
		if stage.key then keys[stage.key] = true end
		if stage.scene and stage.scene ~= 'ds_securite' then cutscene.state:start(stage.scene) end
	end
	local said = ' / ' .. table.concat(lines, ' / ') .. ' / '
	for _, list in ipairs({ THOUGHTS, CALLS }) do
		for _, line in ipairs(list) do
			T.assertTrue(said:find(' / ' .. expected(line.id) .. ' / ', 1, true) ~= nil, line.id .. ' absent ou coupé')
		end
	end
	T.assertEqual(#saves, 1, 'une seule sauvegarde sur tout le trajet')
end

T.test('toute l histoire en courant, sans combat : tout est dit en entier, dans chaque langue', function()
	local french, langs = TEXTS.fr, {}
	for lang in pairs(TEXTS) do langs[#langs + 1] = lang end
	T.assertEqual(#langs, 12)
	for _, lang in ipairs(langs) do
		local ok, err = pcall(race, lang)
		TEXTS.fr = french
		T.assertTrue(ok, lang .. ' : ' .. tostring(err))
	end
end)

T.test('joueur mort, autre carte ou réglage coupé : rien', function()
	local at = AT.ds_radio_route_1
	load(nil, SEEN.ds_radio_route_1)
	go(unpack(at))
	dead = true
	T.assertEqual(run(10), '')
	load(nil, SEEN.ds_radio_route_1)
	controller.currentMapID = 'iv2_map6'
	go(unpack(at))
	T.assertEqual(run(10), '')
	T.assertEqual(controller.radio, nil)
	load(nil, SEEN.ds_radio_route_1)
	go(unpack(at))
	config.radio.enabled = false
	T.assertEqual(run(10), '')
	T.assertEqual(controller.radio, nil)
	config.radio.enabled = true
	T.assertEqual(run(20), expected('ds_radio_route_1'))
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
