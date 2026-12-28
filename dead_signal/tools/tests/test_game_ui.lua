-- L'affichage de SOURDINE par les éléments du jeu : dialogue à portrait (scripts/game_ui.lua),
-- répliques déclarées au lancement, Steve dessiné avec les images du jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
package.loaded['scripts/log'] = { write = function() end, noteError = function() end }
_G.translation = { defaultTexts = { en = true, fr = true }, addBulk = function() end }
_G._T = function(_, default) return default end

local ui = require('scripts/game_ui')

T.test('sans le dialogue du jeu : repli, jamais d’erreur', function()
	_G.dialogueHandler = nil
	T.assertFalse(ui.speak('x', 'steve', 'a'))
	T.assertFalse(ui.talking())
end)

local shown = {}
local function fakeDialogue()
	shown = {}
	_G.dialogueHandler = { registeredQuestionsByID = {}, names = {},
		registerQuestion = function(q) dialogueHandler.registeredQuestionsByID[q.id] = q end,
		addCharacterName = function(self, id) self.names[id] = true end,
		addMobileDialogue = function(_, id) shown[#shown + 1] = id return {} end }
end

T.test('réplique avec le portrait de Steve, puis blessé', function()
	fakeDialogue()
	T.assertTrue(ui.speak('a', 'steve', 'Salut'))
	local q = dialogueHandler.registeredQuestionsByID.a
	T.assertEqual(q.image, 'portrait_steve2')
	T.assertEqual(q.nameID, 'protag')
	ui.speak('a', 'steve', 'Aïe', true)
	T.assertEqual(q.image, 'portrait_steve3')
	T.assertEqual(q.text, 'Aïe')
	ui.speak('r', 'radio', 'Ici')
	T.assertTrue(dialogueHandler.names.ds_sd_radio)
end)

T.test('les répliques de la campagne sont déclarées au lancement', function()
	fakeDialogue()
	require('scripts/sourdine_campaign').install()
	local all = dialogueHandler.registeredQuestionsByID
	T.assertTrue(all.ds_sd_c1s1_1 ~= nil)
	T.assertTrue(all.ds_sd_radio_1 ~= nil)
	T.assertTrue(all.ds_sniper_say_order ~= nil)
	T.assertEqual(all.ds_sd_aide_c1s1, nil)
	T.assertEqual(all.ds_sd_obj_c1s1, nil)
end)

T.test('notification du jeu, texte coupé', function()
	local got
	_G.game = { createHUDEventNotifier = function(top, bottom) got = { top, bottom } end }
	T.assertTrue(ui.notify('Objectif', string.rep('mot ', 30)))
	T.assertTrue(got[2]:find('\n') ~= nil)
end)

T.test('Steve dessiné avec les images du jeu, silhouette sans elles', function()
	local images, polygons = {}, 0
	_G.love = { timer = { getTime = function() return 1 end }, graphics = setmetatable({
		draw = function(_, quad) images[#images + 1] = quad end,
		polygon = function() polygons = polygons + 1 end,
		getLineWidth = function() return 1 end }, { __index = function() return function() end end }) }
	local world = require('scripts/sourdine_world')
	local view = setmetatable({ model = { steve = { x = 0, y = 0, angle = 0 } } }, world)
	_G.quadLoader = { allQuads = {} }
	view:draw()
	T.assertEqual(#images, 0)
	T.assertTrue(polygons > 0)
	for i = 1, 12 do quadLoader.allQuads['player_m4_idle_breathe_' .. i] = { quad = 'q', texture = 't', w = 20, h = 36 } end
	view:draw()
	T.assertEqual(images[1], 'q')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
