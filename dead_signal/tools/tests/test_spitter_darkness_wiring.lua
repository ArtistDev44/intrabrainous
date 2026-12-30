-- Câblage contrôleur -> spitter et darkness (vrais modules, moteur simulé) :
-- pose, réparation, retrait, immobilité du cracheur qui vise et réglages.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local controller = require('scripts/controller')
local config = require('scripts/config')
-- valeurs de base : le facteur de dégâts des zombies est testé à part (test_zombie_damage.lua)
config.zombieDamageFactor = 1
local audio_director = require('scripts/audio_director')
local darkness = require('scripts/darkness')
local spitter = require('scripts/spitter')
local horde_ai = require('scripts/horde_ai')
local hud = require('scripts/hud')
local wave_director = require('scripts/wave_director')

local renderer, player, sounds, dark

local function reset(features)
	renderer = { objects = {}, count = 0 }
	function renderer:add(object, priority)
		if self.broken then error('renderer indisponible') end
		if not self.objects[object] then self.count = self.count + 1 end
		self.objects[object] = priority
	end
	function renderer:remove(object)
		if self.objects[object] then self.count = self.count - 1 end
		self.objects[object] = nil
	end
	sounds = {}
	audio_director.playAt = function(name) sounds[#sounds + 1] = name end
	audio_director.play = function(name) sounds[#sounds + 1] = name end
	audio_director.setTankLayer = function() end
	horde_ai.glueSetPlayerSlow = function() end
	hud.restoreOverlay = function() end
	hud.gameOver = function() end

	player = { x = 200, y = 0, damage = {} }
	function player:getCenter() return self.x, self.y end
	function player:getPos() return self.x, self.y end
	function player:getMaxHealth() return 100 end
	function player:isDead() return false end
	function player:takeDamage(amount, kind, attacker, inflictor)
		self.damage[#self.damage + 1] = { amount = amount, kind = kind,
			attacker = attacker, inflictor = inflictor }
	end
	function player:runGenericRaycastNoObject() return { reset = function() end } end

	_G.priorityRenderer = renderer
	_G.getPlayerActor = function() return player end
	_G.world = { BITMASK_WORLD = 3 }
	_G.actor = { DAMAGE_TYPE = { FIRE = 7 } }
	_G.game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000, difficulty = {}, worldObject = {} }

	-- Module du noir remplacé : son rendu a ses propres tests.
	dark = { applies = 0, restores = 0, alive = true, ok = true }
	darkness.apply = function(cfg)
		dark.applies, dark.cfg = dark.applies + 1, cfg
		return dark.ok
	end
	darkness.tick = function() return dark.alive end
	darkness.restore = function() dark.restores = dark.restores + 1 end

	spitter.get():restore()
	controller.features = features or { zombie = true, waves = true, night = true }
	controller.currentWorldObj = _G.game.worldObject
	controller.spitter, controller.spitterRetry = nil, 0
	controller.darknessApplied, controller.darknessRetry = false, 0
	controller.playerDead = false
	controller.gameTime = 0
	controller.director = { wave = 1, score = 0, gameOver = function() end }
	controller.zombies = {}
	controller.horde = nil
	config.darkness.enabled = true
end

local function newSpitter(x, dormant)
	local npc = { x = x, y = 0, delay = 0, pathUseDelay = 0 }
	function npc:getCenter() return self.x, self.y end
	function npc:getPos() return self.x, self.y end
	function npc:getVirtualHeight() return 190 end
	function npc:setPathUseDelay(v) self.delay = v end
	function npc:setTargetViewAngleOverride(v) self.view = v end
	function npc:isDead() return false end
	function npc:isUnconscious() return false end
	local z = { actor = npc, category = 'spitter', dormant = dormant }
	controller.zombies[#controller.zombies + 1] = z
	return z
end

local function run(seconds)
	for _ = 1, math.floor(seconds * 60 + 0.5) do controller:updateSpitters(1 / 60) end
end

T.test('noir : posé une fois avec les réglages de config, puis entretenu', function()
	reset()
	for _ = 1, 120 do controller:updateDarkness(1 / 60) end
	T.assertEqual(dark.applies, 1)
	T.assertTrue(dark.cfg == config.darkness)
	T.assertTrue(controller.darknessApplied)
	T.assertEqual(dark.restores, 0)
end)

T.test('Vision nocturne seule : noir posé, ennemis et partie intacts', function()
	reset({ night = true })
	controller.modeActive, controller.mode, controller.director = false, nil, nil
	local started = {}
	local oldGlobal, oldWaves = controller.startGlobalMode, controller.startQuarantineMode
	local oldHook, oldTeardown = controller.installUpdateHook, controller.teardownMode
	controller.startGlobalMode = function() started[#started + 1] = 'zombie' end
	controller.startQuarantineMode = function() started[#started + 1] = 'waves' end
	controller.installUpdateHook = function() started.hook = true end
	controller.teardownMode = function() end
	local ok, err = pcall(function()
		controller:onMapLoaded()
		T.assertEqual(#started, 0, 'ni conversion ni vagues')
		T.assertEqual(started.hook, true)
		T.assertEqual(controller.mode, 'night')
		T.assertTrue(controller.modeActive)
		T.assertTrue(controller.darknessApplied)
		controller:update(0.1)
		T.assertTrue(controller.darknessApplied)
	end)
	controller.startGlobalMode, controller.startQuarantineMode = oldGlobal, oldWaves
	controller.installUpdateHook, controller.teardownMode = oldHook, oldTeardown
	if not ok then error(err, 0) end
end)

T.test('noir : posé dès le chargement, avant le premier update', function()
	local source = io.open(package.path:match('^(.-)%?') .. 'scripts/controller.lua') or io.open('../../files/scripts/controller.lua')
	local text = source:read('*a')
	source:close()
	local body = text:match('function controller:onMapLoaded%(%).-\nend\n')
	local clouds = body:find('self:applyAmbientOverlay()', 1, true)
	local mask = body:find('self:updateDarkness(0)', 1, true)
	T.assertTrue(clouds ~= nil and mask ~= nil and mask > clouds)
	reset()
	controller.darknessRetry = 0
	controller:updateDarkness(0)
	T.assertTrue(controller.darknessApplied, 'un dt nul suffit')
end)

T.test('noir : jamais sans le mutator Vision nocturne, sans partie ou si désactivé', function()
	reset({ zombie = false, waves = true })
	controller:updateDarkness(1)
	reset()
	controller.currentWorldObj = nil
	controller:updateDarkness(1)
	T.assertEqual(dark.applies, 0)
	reset()
	config.darkness.enabled = false
	controller:updateDarkness(1)
	T.assertEqual(dark.applies, 0)
	config.darkness.enabled = true
end)

T.test('noir : mutator Vision nocturne coupé en partie, le masque est retiré', function()
	reset()
	controller:updateDarkness(0.1)
	controller.features.night = false
	controller:updateDarkness(0.1)
	T.assertEqual(dark.restores, 1)
	T.assertFalse(controller.darknessApplied)
end)

T.test('noir : en panne, la vue est ouverte puis reposée au plus une fois par seconde', function()
	reset()
	controller:updateDarkness(0.1)
	dark.alive, dark.ok = false, false
	for _ = 1, 180 do controller:updateDarkness(1 / 60) end
	T.assertTrue(dark.restores >= 1)
	T.assertFalse(controller.darknessApplied)
	T.assertTrue(dark.applies >= 3 and dark.applies <= 5, 'tentatives : ' .. dark.applies)
end)

T.test('cracheur : tire, blesse le joueur et joue ses sons', function()
	reset()
	newSpitter(0)
	run(4)
	T.assertTrue(#player.damage >= 1, 'aucun dégât reçu')
	T.assertEqual(player.damage[1].amount, 17)
	T.assertEqual(player.damage[1].kind, 7)
	T.assertEqual(player.damage[1].inflictor, nil)
	T.assertEqual(sounds[1], 'ds_external_retch_spitter')
	T.assertEqual(sounds[2], 'ds_fung_rip')
	T.assertEqual(sounds[3], 'ds_fung_whoosh')
	T.assertEqual(sounds[4], 'ds_fung_thud')
end)

T.test('cracheur : dessiné avant la composition du jeu (lumière, vision nocturne)', function()
	reset()
	run(0.1)
	local priority = nil
	for _, value in pairs(renderer.objects) do priority = math.max(priority or 0, value) end
	T.assertEqual(renderer.count, 2) -- le sol et l'air
	T.assertTrue(priority > 999999 and priority < 1000000, tostring(priority))
end)

T.test('cracheur : occupé pendant la visée seulement, jamais pour un autre zombie', function()
	reset()
	local z = newSpitter(0)
	local other = { actor = {}, category = 'normal' }
	T.assertFalse(controller:isZombieBusy(z), 'faux avant toute partie')
	local busy = 0
	for _ = 1, 240 do
		controller:updateSpitters(1 / 60)
		if controller:isZombieBusy(z) then busy = busy + 1 end
		T.assertFalse(controller:isZombieBusy(other))
	end
	T.assertTrue(busy >= 90 and busy <= 110, 'images occupées : ' .. busy)
end)

T.test('cracheur endormi : aucun tir', function()
	reset()
	newSpitter(0, true)
	run(5)
	T.assertEqual(#player.damage, 0)
	T.assertEqual(#sounds, 0)
end)

T.test('cracheur : dégâts multipliés par la vague et la difficulté', function()
	reset()
	controller.director.wave = 11
	newSpitter(0)
	run(4)
	local expected = 17 * wave_director.damageMultForWave(config.waves, 11)
	T.assertEqual(player.damage[1].amount, math.floor(expected + 0.5))
end)

T.test('cracheur : rendu indisponible, aucun tir invisible, reprise ensuite', function()
	reset()
	newSpitter(0)
	renderer.broken = true
	run(3)
	T.assertEqual(#player.damage, 0)
	renderer.broken = false
	run(5)
	T.assertTrue(#player.damage >= 1)
end)

T.test('mort du joueur : les crachats en vol disparaissent', function()
	reset()
	newSpitter(0)
	for _ = 1, 240 do
		controller:updateSpitters(1 / 60)
		if #controller.spitter:getState().projectiles > 0 then break end
	end
	T.assertEqual(#controller.spitter:getState().projectiles, 1)
	controller:onPlayerDeath()
	T.assertEqual(#controller.spitter:getState().projectiles, 0)
end)

T.test('fin de partie : noir et crachats retirés, sans doublon à la suivante', function()
	reset()
	controller:updateDarkness(0.1)
	run(0.1)
	T.assertEqual(renderer.count, 2)
	controller:teardownMode()
	T.assertEqual(renderer.count, 0)
	T.assertEqual(dark.restores, 1)
	T.assertEqual(controller.spitter, nil)
	controller.currentWorldObj = {}
	run(0.1)
	T.assertEqual(renderer.count, 2)
end)

T.test('réglages livrés : noir, nuages et vision nocturne actifs, debug coupé', function()
	T.assertEqual(config.darkness.enabled, true)
	T.assertEqual(config.ambientOverlay.enabled, true)
	T.assertEqual(config.lighting.enabled, true)
	T.assertEqual(config.lighting.nvg, true)
	T.assertEqual(config.lighting.blackout, false)
	T.assertEqual(config.lighting.fogOfWar, false)
	T.assertEqual(config.debug, false)
	T.assertEqual(config.hud.debugOnScreen, false)
	for key in pairs(config.darkness) do
		T.assertTrue(darkness.DEFAULTS[key] ~= nil, 'réglage inconnu : darkness.' .. key)
	end
	for key in pairs(config.spitter) do
		T.assertTrue(spitter.DEFAULTS[key] ~= nil, 'réglage inconnu : spitter.' .. key)
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
