-- Câblage controller -> HUD contextuel : valeurs, reprise, repli, debug.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end

local controller = require('scripts/controller')
local config = require('scripts/config')
local hud = require('scripts/hud')
local hud_overlay = require('scripts/hud_overlay')
local wave_director = require('scripts/wave_director')

local layers
local notified
local function reset(withFonts)
	layers = { layers = {} }
	function layers:addLayer(layer)
		for _, l in ipairs(self.layers) do if l == layer then return end end
		self.layers[#self.layers + 1] = layer
	end
	function layers:removeLayer(layer)
		for i, l in ipairs(self.layers) do
			if l == layer then table.remove(self.layers, i) return end
		end
	end
	notified = {}
	_G.layerRenderer = layers
	_G.fonts = { get = function() return withFonts ~= false and {} or nil end }
	_G.game = { createHUDEventNotifier = function(text) notified[#notified + 1] = text end }
	hud.restoreOverlay()
	controller.currentWorldObj = {}
	controller.director, controller.mode, controller.globalState = nil, nil, nil
	controller.zombies = {}
	controller.hudRetry, controller.hudTimer, controller.hudValues = 0, 0, nil
end

local function model()
	return hud_overlay.get():getState().model
end

T.test('mode vagues : valeurs du directeur transmises au HUD', function()
	reset()
	controller.director = wave_director.new(config.waves, function() return 0.5 end)
	controller.director:start()
	controller:updateHud(0.016)
	T.assertEqual(#layers.layers, 1)
	T.assertEqual(model().state, 'preparation')
	T.assertEqual(model().countdown, config.waves.preparationTime)
	T.assertFalse(model().combat)
	controller.director:beginWave()
	controller:updateHud(0.2)
	T.assertTrue(model().combat)
	T.assertEqual(model().wave, 1)
	T.assertEqual(model().countdown, nil)
	T.assertEqual(model().queued, #controller.director.queue)
end)

T.test('mode global : infectés, tanks et caisses', function()
	reset()
	controller.mode = 'global'
	controller.zombies = { { category = 'tank' }, { category = 'normal' } }
	controller:updateHud(0.016)
	T.assertEqual(model().kind, 'global')
	T.assertEqual(model().alive, 2)
	T.assertEqual(model().tanks, 1)
	T.assertEqual(model().crates, 0)
end)

T.test('sans world : aucune couche enregistrée', function()
	reset()
	controller.currentWorldObj = nil
	controller:updateHud(0.016)
	T.assertEqual(#layers.layers, 0)
end)

T.test('teardown rend la couche inerte, la frame suivante la réactive', function()
	reset()
	controller:updateHud(0.016)
	T.assertEqual(#layers.layers, 1)
	controller:teardownMode()
	T.assertEqual(#layers.layers, 1, 'jamais retirée : le jeu recharge pendant le dessin')
	T.assertFalse(hud.overlayActive())
	T.assertEqual(controller.hudValues, nil)
	controller:updateHud(0.016)
	T.assertFalse(hud.overlayActive(), 'plus de world : rien à afficher')
	controller.currentWorldObj = {}
	controller:updateHud(0.016)
	T.assertTrue(hud.overlayActive())
	T.assertEqual(#layers.layers, 1, 'jamais de doublon')
end)

T.test('police absente : un essai par seconde et repli notifier', function()
	reset(false)
	local tries, original = 0, hud.applyOverlay
	hud.applyOverlay = function(...) tries = tries + 1 return original(...) end
	for _ = 1, 120 do controller:updateHud(1 / 60) end
	hud.applyOverlay = original
	T.assertTrue(tries >= 2 and tries <= 3, 'essais=' .. tries)
	T.assertFalse(hud.overlayActive())
	hud.message('Vague 1', 3)
	T.assertEqual(notified[1], 'Vague 1')
	hud.ammoAlert(3)
	T.assertEqual(#notified, 2)
end)

T.test('couche active : aucun message ne passe par le notifier vanilla', function()
	reset()
	controller:updateHud(0.016)
	hud.message('Vague 1', 3)
	hud.ammoAlert(3)
	T.assertEqual(#notified, 0)
end)

T.test('debug : journal seulement, sauf option explicite', function()
	reset()
	local shown, original = 0, hud.message
	hud.message = function() shown = shown + 1 return true end
	local debug, onScreen = config.debug, config.hud.debugOnScreen
	config.debug = true
	controller:dbg('a', 'x')
	T.assertEqual(shown, 0)
	config.hud.debugOnScreen = true
	controller:dbg('b', 'x')
	T.assertEqual(shown, 1)
	config.debug, config.hud.debugOnScreen = debug, onScreen
	hud.message = original
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
