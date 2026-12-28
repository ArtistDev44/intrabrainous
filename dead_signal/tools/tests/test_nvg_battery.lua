-- Batterie des lunettes : logique pure, puis câblage contrôleur -> lunettes du
-- jeu, noir et jauge, avec un joueur simulé d'après player_controller.lua
-- (enableNVG ligne 6410, disableNVG 6430, getNVGActive 6406). Aucun jeu lancé.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end

local nvg_battery = require('scripts/nvg_battery')
local config = require('scripts/config')
-- Les scénarios sont écrits pour une batterie de 3 min, quel que soit le réglage du jeu.
config.battery.drainTime = 180
local controller = require('scripts/controller')
local lighting = require('scripts/lighting')
local darkness = require('scripts/darkness')
local hud = require('scripts/hud')
local hud_overlay = require('scripts/hud_overlay')

local DT = 1 / 60

--- Avance de n secondes ; rend les actions reçues.
local function run(b, seconds, active, scene)
	local events = {}
	for _ = 1, math.floor(seconds / DT + 0.5) do
		local event = b:update(DT, active, scene)
		if event then events[#events + 1] = event end
	end
	return events
end

T.test('pleine au début, vidée en 3 min : une alerte à 25 %, puis coupure', function()
	local b = nvg_battery.new(config.battery)
	T.assertEqual(b.level, 1)
	T.assertTableEqual(run(b, 134, true), {})
	T.assertTableEqual(run(b, 2, true), { 'low' })
	T.assertNear(b.level, 1 - 136 / 180, 0.001)
	local events = run(b, 43, true)
	T.assertEqual(#events, 0)
	T.assertEqual(run(b, 2, true)[1], 'empty')
	T.assertTrue(b.locked)
end)

T.test('à zéro : refusée sous 15 %, rallumable ensuite, sans se vider au refus', function()
	local b = nvg_battery.new(config.battery)
	run(b, 180.1, true)
	b.level = 0
	run(b, 4.5, false)
	T.assertNear(b.level, 4.5 * 1.8 / 60, 0.001)
	local before = b.level
	T.assertEqual(b:update(DT, true), 'refused')
	T.assertEqual(b.level, before)
	run(b, 1, false)
	T.assertEqual(b:update(DT, true), nil)
	T.assertTrue(b.on)
end)

T.test('coupée à temps par le joueur, elle se rallume même sous 15 %', function()
	local b = nvg_battery.new(config.battery)
	run(b, 168, true)
	run(b, 1, false)
	T.assertTrue(b.level < 0.15)
	T.assertEqual(b:update(DT, true), nil)
	T.assertTrue(b.on)
end)

T.test('recharge : 33 s éteinte, jamais au-delà du plein', function()
	local b = nvg_battery.new(config.battery)
	b.level = 0
	run(b, 100 / 6, false)
	T.assertNear(b.level, 0.5, 0.001)
	run(b, 25, false)
	T.assertEqual(b.level, 1)
end)

T.test('pause, cinématique et joueur mort : ni décharge ni recharge', function()
	for _, level in ipairs({ 1, 0.4 }) do
		local b = nvg_battery.new(config.battery)
		b.level = level
		for _ = 1, 300 do b:update(0, true) b:update(0, false) end
		run(b, 5, true, true)
		run(b, 5, false, true)
		run(b, 5, nil)
		T.assertEqual(b.level, level)
	end
end)

T.test('cinématique qui coupe les lunettes : rallumées après, sinon rien', function()
	local b = nvg_battery.new(config.battery)
	run(b, 1, true)
	run(b, 1, true, true)
	run(b, 1, false, true)
	T.assertEqual(b:update(DT, false), 'resume')
	T.assertEqual(b:update(DT, true), nil)
	run(b, 1, false)
	run(b, 1, false, true)
	T.assertEqual(b:update(DT, false), nil, 'déjà éteintes avant : on n y touche pas')
	run(b, 1, true)
	run(b, 1, true, true)
	T.assertEqual(b:update(DT, true), nil, 'restées allumées')
end)

T.test('scintillement : sous 15 % seulement, bref, moins d un par seconde', function()
	local b = nvg_battery.new(config.battery)
	run(b, 148, true)
	T.assertEqual(b:flicker(), 0)
	b.level = 0.14
	local dips, dark, peak, was = 0, 0, 0, false
	for _ = 1, 5 * 60 do
		b:update(DT, true)
		local f = b:flicker()
		peak = math.max(peak, f)
		if f > 0 then dark = dark + DT end
		if f > 0 and not was then dips = dips + 1 end
		was = f > 0
	end
	T.assertTrue(dips >= 2 and dips <= 3, 'éclipses : ' .. dips)
	T.assertTrue(dark < 0.5, 'durée totale : ' .. dark)
	T.assertTrue(peak > 0.3 and peak <= config.battery.flickerDepth)
	b:update(DT, false)
	T.assertEqual(b:flicker(), 0, 'éteintes : rien')
end)

T.test('réglages : valeurs absurdes bornées, clés livrées toutes connues', function()
	local b = nvg_battery.new({ drainTime = 0, rechargeTime = 'x', restart = 9, low = 0 / 0 })
	T.assertEqual(b.options.drainTime, 1)
	T.assertEqual(b.options.rechargeTime, 120)
	T.assertEqual(b.options.restart, 1)
	T.assertEqual(b.options.low, 0.25)
	for key in pairs(config.battery) do
		T.assertTrue(nvg_battery.DEFAULTS[key] ~= nil, 'réglage inconnu : battery.' .. key)
	end
end)

-- --- Câblage ---------------------------------------------------------------
local player, scene, messages, sounds

local function newPlayer()
	local p = { nvgActive = false, caps = {}, dead = false, x = 0, y = 0 }
	p.hurtEffectState = { shaderStrength = 0, snaps = 0, sent = 0,
		sendNVGData = function(s) s.sent = s.shaderStrength end,
		forceSnapExposure = function(s) s.snaps = s.snaps + 1 end }
	function p:getNVGActive() return self.nvgActive end
	function p:enableNVG(silent)
		if self.nvgActive then return end
		self.nvgActive = true
		self.hurtEffectState.shaderStrength = 0
		if not silent then sounds[#sounds + 1] = 'nvg_on' end
	end
	function p:disableNVG(silent)
		if not self.nvgActive then return end
		self.nvgActive = false
		if not silent then sounds[#sounds + 1] = 'nvg_off' end
	end
	-- Début de cinématique, ligne 2858 : lunettes coupées, joueur arrêté.
	function p:onCutsceneReseting()
		self:disableNVG()
		self.stopped = (self.stopped or 0) + 1
		if self.sceneError then error(self.sceneError, 0) end
	end
	-- Touche du jeu : _attemptNightvision, ligne 6396.
	function p:key()
		if self.dead or not self.caps.NVG then return end
		if self.nvgActive then self:disableNVG() else self:enableNVG() end
	end
	function p:hasCapability(c) return self.caps[c] == true end
	function p:addCapability(c) self.caps[c] = true end
	function p:removeCapability(c) self.caps[c] = nil end
	function p:hasWeapon() return false end
	function p:isDead() return self.dead end
	return p
end

local function start(options)
	options = options or {}
	controller:teardownMode()
	lighting._reset()
	player, scene, messages, sounds = newPlayer(), nil, {}, {}
	_G.playerActor = { CAPABILITIES = { NVG = 'NVG' } }
	_G.getPlayerActor = function() return player end
	_G.game = { worldObject = { getMapID = function() return 'map' end }, playerActor = player }
	_G.cutscene = { state = { getCutscene = function() return scene end } }
	_G.layerRenderer = { addLayer = function() end }
	_G.fonts = { get = function() return {} end }
	hud.message = function(text) messages[#messages + 1] = text return true end
	if options.broken then player.enableNVG = function() error('panne') end end
	controller.features = { night = true }
	controller.installUpdateHook = function() end
	controller.started = true
	controller:onMapLoaded()
end

local function play(seconds)
	for _ = 1, math.floor(seconds / DT + 0.5) do controller:update(DT) end
end

T.test('en partie : allumées au début, la touche coupe, assombrit et recharge', function()
	start()
	play(9)
	T.assertTrue(player.nvgActive)
	T.assertNear(controller.battery.level, 1 - 9 / 180, 0.01)
	T.assertEqual(darkness.getState().dimTarget, 0)
	local gauge = hud_overlay.get():getState().battery
	T.assertTrue(gauge.on and not gauge.low, 'jauge présente avec Vision nocturne seule')
	player:key()
	play(6)
	T.assertEqual(darkness.getState().dimTarget, 1)
	T.assertNear(controller.battery.level, 1, 0.01)
	player:key()
	play(1)
	T.assertEqual(darkness.getState().dimTarget, 0)
	T.assertTableEqual(sounds, { 'nvg_off', 'nvg_on' })
end)

T.test('en partie : vide, coupée une fois, refusée puis rendue au joueur', function()
	start()
	play(181)
	T.assertFalse(player.nvgActive)
	T.assertEqual(#messages, 2)
	T.assertTrue(messages[1]:find('Battery low', 1, true) ~= nil)
	T.assertTrue(messages[2]:find('Battery empty', 1, true) ~= nil)
	T.assertTableEqual(sounds, { 'nvg_off' })
	player:key()
	play(DT)
	T.assertFalse(player.nvgActive, 'coupées dans la même image')
	T.assertTrue(messages[3]:find('15 %%') ~= nil, messages[3])
	play(10)
	player:key()
	play(1)
	T.assertTrue(player.nvgActive)
	T.assertEqual(#messages, 3)
end)

T.test('allumage : ni image noire ni ancienne exposition, départ du jeu intact', function()
	start()
	play(1)
	T.assertEqual(player.hurtEffectState.snaps, 0, 'début de partie : montée du jeu')
	player:key()
	play(1)
	player:key()
	play(DT)
	T.assertEqual(player.hurtEffectState.snaps, 1)
	T.assertEqual(player.hurtEffectState.sent, config.lighting.nvgStart)
	play(1)
	T.assertEqual(player.hurtEffectState.snaps, 1, 'une seule fois par allumage')
end)

T.test('cinématique : batterie figée, lunettes coupées par le jeu puis rendues', function()
	start()
	play(3)
	local level = controller.battery.level
	scene = {}
	play(2)
	player:disableNVG(true)
	play(10)
	T.assertEqual(controller.battery.level, level)
	scene = nil
	play(0.1)
	T.assertTrue(player.nvgActive)
end)

T.test('cinématique : lunettes allumées gardées, sans coupure ni bruit', function()
	start()
	play(3)
	local level = controller.battery.level
	for round = 1, 2 do
		player:onCutsceneReseting()
		scene = {}
		T.assertTrue(player.nvgActive, 'allumées dès la première image')
		for _ = 1, 60 do
			play(DT)
			T.assertTrue(player.nvgActive)
			T.assertEqual(darkness.getState().dimTarget, 0)
		end
		T.assertEqual(player.stopped, round, 'le reste de la remise à zéro du jeu a lieu')
		scene = nil
		play(DT)
	end
	T.assertNear(controller.battery.level, level, 0.01)
	T.assertTableEqual(sounds, {})
	T.assertEqual(player.hurtEffectState.snaps, 0, 'aucun rallumage')
	player:key()
	T.assertFalse(player.nvgActive, 'la touche coupe toujours')
end)

T.test('cinématique : lunettes éteintes, elles le restent et la vue reste sombre', function()
	start()
	play(1)
	player:key()
	play(1)
	player:onCutsceneReseting()
	scene = {}
	play(2)
	T.assertFalse(player.nvgActive)
	T.assertEqual(darkness.getState().dimTarget, 1)
	scene = nil
	play(1)
	T.assertFalse(player.nvgActive)
end)

T.test('cinématique : batterie coupée dans les réglages, lunettes gardées aussi', function()
	config.battery.enabled = false
	start()
	play(1)
	player:onCutsceneReseting()
	config.battery.enabled = true
	T.assertTrue(player.nvgActive)
end)

T.test('cinématique : une erreur du jeu reste visible, la coupure est rendue', function()
	start()
	play(1)
	player.sceneError = 'panne du jeu'
	local ok, err = pcall(player.onCutsceneReseting, player)
	T.assertFalse(ok)
	T.assertEqual(err, 'panne du jeu')
	player:disableNVG(true)
	T.assertFalse(player.nvgActive)
end)

T.test('fin du mode : le jeu retrouve sa coupure des cinématiques', function()
	start()
	play(1)
	controller:teardownMode()
	T.assertFalse(player.nvgActive)
	player:enableNVG(true)
	player:onCutsceneReseting()
	T.assertFalse(player.nvgActive)
end)

T.test('lunettes du jeu sans le mutator : gardées en scène sur demande, puis rendues', function()
	start()
	play(1)
	controller:teardownMode()
	local lighting = require('scripts/lighting')
	player:enableNVG(true)
	lighting.keepGoggles(player)
	player:onCutsceneReseting()
	T.assertTrue(player.nvgActive)
	lighting.releaseGoggles()
	player:onCutsceneReseting()
	T.assertFalse(player.nvgActive)
end)

T.test('mort : tout est figé ; Recommencer : batterie pleine et lunettes allumées', function()
	start()
	play(20)
	player.dead = true
	local level = controller.battery.level
	player:disableNVG(true)
	play(5)
	T.assertEqual(controller.battery.level, level)
	T.assertEqual(darkness.getState().dimTarget, 0, 'la vue ne s assombrit pas à la mort')
	player.dead = false
	_G.game.EVENTS = { RESET_STARTED = 'reset1', RESET_FINISHED = 'reset2' }
	controller:handleEvent('reset1')
	T.assertEqual(controller.battery, nil)
	T.assertEqual(hud_overlay.get():getState().battery, nil)
	controller:handleEvent('reset2')
	play(DT)
	T.assertTrue(player.nvgActive)
	T.assertTrue(controller.battery.level > 0.99)
end)

T.test('charge gardée : aller-retour, attente après coupure, valeurs illisibles', function()
	local battery = nvg_battery.new()
	battery.level = 0.4
	local other = nvg_battery.new()
	other:restore(battery:saved())
	T.assertNear(other.level, 0.4, 1e-9)
	T.assertFalse(other.locked)
	battery.level, battery.locked = 0.1, true
	other:restore(battery:saved())
	T.assertNear(other.level, 0.1, 1e-9)
	T.assertTrue(other.locked, 'toujours à recharger')
	T.assertEqual(other:update(DT, true), 'refused')
	battery.level = 0
	other = nvg_battery.new()
	other:restore(battery:saved())
	T.assertTrue(other.locked)
	for _, bad in ipairs({ 0 / 0, 4, 'x', false }) do
		other = nvg_battery.new()
		other:restore(bad)
		T.assertEqual(other.level, 1)
	end
	other:restore(nil)
	T.assertEqual(other.level, 1)
end)

T.test('sauvegarde rechargée : même charge ; Recommencer ou autre niveau : pleine', function()
	start()
	player.facts = {}
	player.setFact = function(self, name, value) self.facts[name] = value end
	player.getFact = function(self, name) return self.facts[name] end
	play(20)
	local level = controller.battery.level
	T.assertNear(player.facts.ds_battery, level, 1e-9)
	_G.game.EVENTS = { RESET_STARTED = 'r1', RESET_FINISHED = 'r2', FINISHED_LOAD = 'load', MAP_LOADED = 'map' }
	local function reload(...)
		player.facts.ds_battery = level
		controller:teardownMode()
		controller.modeActive = false
		for _, event in ipairs({ ... }) do controller:handleEvent(event) end
		play(DT)
		return controller.battery.level
	end
	T.assertNear(reload('load', 'map'), level, 0.01)
	T.assertTrue(reload('map') > 0.99, 'niveau neuf')
	T.assertNear(reload('load', 'map'), level, 0.01)
	T.assertTrue(reload('r1', 'r2') > 0.99, 'Recommencer après une reprise')
end)

T.test('lunettes impossibles à allumer : la vue reste ouverte', function()
	start({ broken = true })
	play(3)
	T.assertFalse(player.nvgActive)
	T.assertEqual(darkness.getState().dimTarget, 0)
	T.assertEqual(controller.battery, nil)
	-- éclairage posé, lunettes pas encore allumées : cinématique du début
	controller.lightingApplied = true
	scene = {}
	play(1)
	T.assertEqual(darkness.getState().dimTarget, 1, 'sombre pendant une cinématique')
	scene = nil
	play(0.1)
	T.assertEqual(darkness.getState().dimTarget, 0, 'vue rouverte ensuite')
end)

T.test('batterie coupée dans les réglages : usage illimité, noir gardé', function()
	config.battery.enabled = false
	start()
	play(60)
	T.assertTrue(player.nvgActive)
	T.assertEqual(controller.battery, nil)
	player:key()
	play(1)
	T.assertEqual(darkness.getState().dimTarget, 1)
	config.battery.enabled = true
end)

T.test('lunettes de Green Eyed Devil : même batterie, capability jamais retirée', function()
	start()
	_G.game.__gedNVGBase = {}
	player.playerHasNVG = function() return { id = 'nvq' } end
	player.hasWeapon = function(_, id) return id == 'nvq' end
	controller:teardownMode()
	controller:onMapLoaded()
	play(181)
	T.assertFalse(player.nvgActive, 'coupées à zéro comme les autres')
	T.assertTrue(player.caps.NVG)
	player:key()
	play(DT)
	T.assertFalse(player.nvgActive)
end)

T.test('sans le mutator : aucune batterie, aucune jauge, joueur intact', function()
	start()
	controller:teardownMode()
	player.nvgActive, player.caps = false, {}
	controller.features = { night = false }
	controller:onMapLoaded()
	play(1)
	T.assertEqual(controller.battery, nil)
	T.assertEqual(hud_overlay.get():getState().battery, nil)
	T.assertEqual(next(player.caps), nil)
	T.assertEqual(darkness.getState().dimTarget, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
