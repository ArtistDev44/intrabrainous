-- DEAD SIGNAL — tests de CÂBLAGE du module lighting dans le contrôleur.
-- Le module scripts/lighting est remplacé par un mock injecté dans
-- package.loaded AVANT le require du contrôleur : on vérifie les appels
-- (apply/maintain/restore), les options passées, les gates (features.night,
-- world chargé, config.lighting.enabled), le retry joueur absent, le restore
-- au teardown/stop, le chemin onFeaturesChanged (teardown+onMapLoaded, sans
-- duplication) et la PRESERVATION des réglages waves/ammo/chase de
-- wave_crescendo. Aucun jeu lancé.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

-- ---------------------------------------------------------------------------
-- Mock du module lighting (injecté avant require('scripts/controller'))
-- ---------------------------------------------------------------------------
local mockLighting = {
	calls = {},
	state = { player = nil, applied = false },
	applyResult = nil,
	playerAppearsOnMaintain = false,
}
local function resetMock()
	mockLighting.calls = {}
	mockLighting.state = { player = nil, applied = false }
	mockLighting.playerAppearsOnMaintain = false
	mockLighting.applyResult = {
		ok = true, applied = true,
		blackout = { requested = true, applied = true },
		fogOfWar = { requested = true, applied = true, mode = 'player' },
		nvg = { requested = true, applied = true, capabilityAdded = true,
			enabledByUs = true, verified = true },
		fallbacks = {}, errors = {}, messages = {},
	}
end
resetMock()
function mockLighting.apply(options)
	mockLighting.calls[#mockLighting.calls + 1] = { fn = 'apply', options = options }
	mockLighting.state.applied = (mockLighting.applyResult.applied == true)
	if mockLighting.applyResult.player ~= nil then
		mockLighting.state.player = mockLighting.applyResult.player
	end
	return mockLighting.applyResult
end
function mockLighting.maintain(dt)
	mockLighting.calls[#mockLighting.calls + 1] = { fn = 'maintain', dt = dt }
	if mockLighting.playerAppearsOnMaintain then
		mockLighting.state.player = { id = 'player' }
		mockLighting.playerAppearsOnMaintain = false
	end
	return { active = true }
end
function mockLighting.restore()
	mockLighting.calls[#mockLighting.calls + 1] = { fn = 'restore' }
	mockLighting.state.applied = false
	mockLighting.state.player = nil
	return { restored = true, ok = true, errors = {} }
end
function mockLighting.isApplied() return mockLighting.state.applied == true end
function mockLighting.getState() return mockLighting.state end
package.loaded['scripts/lighting'] = mockLighting

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local controller = require('scripts/controller')
local config = require('scripts/config')
local zombie_types = require('scripts/zombie_types')
local audio_director = require('scripts/audio_director')
local horde_ai = require('scripts/horde_ai')
local global_mode = require('scripts/global_mode')

local realUpdateLighting = controller.updateLighting

local function countCalls(fn)
	local n = 0
	for _, c in ipairs(mockLighting.calls) do
		if c.fn == fn then n = n + 1 end
	end
	return n
end

local function lastCall(fn)
	for i = #mockLighting.calls, 1, -1 do
		if mockLighting.calls[i].fn == fn then return mockLighting.calls[i] end
	end
	return nil
end

local function resetController()
	resetMock()
	-- Les tests de câblage ci-dessous exercent le chemin ACTIF du module :
	-- on ré-arme enabled=true explicitement. Le défaut LIVRÉ est false
	-- (2026-12-24 : module lighting désactivé — écran blanc en jeu, cause
	-- racine non prouvée) ; il est vérifié séparément dans le dernier test
	-- via un require frais de scripts/config.
	config.lighting.enabled = true
	controller.mode = nil
	controller.modeActive = false
	controller.currentWorldObj = nil
	controller.currentMapID = nil
	controller.director = nil
	controller.economy = nil
	controller.drops = nil
	controller.zombies = {}
	controller.spawnPoints = {}
	controller.globalState = nil
	controller.features = { zombie = false, waves = false }
	controller.lightingApplied = false
	controller.lightingApplyAttempts = 0
	controller.started = true
	controller.gameTime = 0
	controller.removeUpdateHook = function() end
	_G.getPlayerActor = function() return { id = 'player' } end
	_G.game = { worldObject = { getMapID = function() return 'quarantine' end } }
	-- Stubs des dépendances lourdes du contrôleur.
	controller.installUpdateHook = function() end
	zombie_types.register = function() end
	audio_director.setTankLayer = function() end
	horde_ai.glueSetPlayerSlow = function() end
	controller.clearBloodSplats = function() end
	zombie_types.ensureWorldNPCListsForWorld = function() end
	global_mode.reset = function() end
	controller.startGlobalMode = function(self, mapID)
		self.mode = 'global'
		self.globalState = { mapID = mapID }
	end
	controller.startQuarantineMode = function(self, mapID)
		self.mode = 'quarantine'
		self.director = { wave = 1, score = 0 }
	end
end

-- ---------------------------------------------------------------------------
-- Tests
-- ---------------------------------------------------------------------------
T.test('onMapLoaded Vision nocturne : apply appelé une fois avec les options config.lighting + deps.log', function()
	resetController()
	controller.features = { night = true }
	controller:onMapLoaded()
	T.assertEqual(countCalls('apply'), 1)
	local opt = lastCall('apply').options
	T.assertEqual(opt.enabled, true)
	T.assertEqual(opt.blackout, config.lighting.blackout)
	T.assertEqual(opt.fogOfWar, config.lighting.fogOfWar)
	T.assertEqual(opt.nvg, config.lighting.nvg)
	T.assertEqual(opt.maintainInterval, config.lighting.maintainInterval)
	T.assertEqual(opt.nvgReassert, config.lighting.nvgReassert)
	T.assertEqual(type(opt.preserveCapabilityIfHasWeapon), 'table')
	T.assertEqual(opt.preserveCapabilityIfHasWeapon[1], 'nvb')
	T.assertEqual(opt.preserveCapabilityIfHasWeapon[2], 'nvq')
	T.assertEqual(type(opt.deps), 'table')
	T.assertEqual(type(opt.deps.log), 'function', 'deps.log doit être injecté')
	T.assertEqual(controller.lightingApplied, true)
	T.assertEqual(countCalls('restore'), 0, 'pas de restore au premier chargement')
end)

T.test('onMapLoaded sans Vision nocturne (waves seul, ou aucune feature) : AUCUN appel lighting', function()
	resetController()
	controller.features = { zombie = false, waves = true }
	controller:onMapLoaded()
	T.assertEqual(countCalls('apply'), 0)
	T.assertEqual(countCalls('maintain'), 0)
	T.assertEqual(countCalls('restore'), 0)
	resetController()
	controller.features = { zombie = false, waves = false }
	controller:onMapLoaded()
	T.assertEqual(countCalls('apply'), 0)
	T.assertEqual(countCalls('restore'), 0)
end)

T.test('config.lighting.enabled=false : aucun appel même avec le mutator Vision nocturne', function()
	resetController()
	controller.features = { night = true }
	local oldEnabled = config.lighting.enabled
	config.lighting.enabled = false
	controller:onMapLoaded()
	T.assertEqual(countCalls('apply'), 0)
	config.lighting.enabled = oldEnabled
end)

T.test('update : updateLighting appelé seulement si Vision nocturne + world chargé + enabled', function()
	resetController()
	local calls = 0
	controller.updateLighting = function(self, dt) calls = calls + 1 end
	controller.director = nil
	controller.mode = nil
	controller.features = { night = true }
	controller.currentWorldObj = { getMapID = function() return 'quarantine' end }
	controller:update(0.1)
	T.assertEqual(calls, 1)
	-- sans le mutator Vision nocturne : plus rien
	controller.features = { zombie = false, waves = true }
	controller:update(0.1)
	T.assertEqual(calls, 1)
	-- sans world chargé (menu) : plus rien
	controller.features = { night = true }
	controller.currentWorldObj = nil
	controller:update(0.1)
	T.assertEqual(calls, 1)
	-- enabled=false : plus rien
	controller.currentWorldObj = { getMapID = function() return 'quarantine' end }
	local oldEnabled = config.lighting.enabled
	config.lighting.enabled = false
	controller:update(0.1)
	T.assertEqual(calls, 1)
	config.lighting.enabled = oldEnabled
	controller.updateLighting = realUpdateLighting
end)

T.test('updateLighting : retry apply borné à 5 tentatives si échec total', function()
	resetController()
	mockLighting.applyResult.applied = false
	mockLighting.applyResult.ok = false
	mockLighting.applyResult.fallbacks = { 'fogOfWar indisponible' }
	controller.lightingApplied = false
	controller.lightingApplyAttempts = 0
	for _ = 1, 7 do
		controller:updateLighting(0.1)
	end
	T.assertEqual(countCalls('apply'), 5, 'apply borné à 5 tentatives')
	T.assertEqual(controller.lightingApplyAttempts, 7)
	T.assertEqual(controller.lightingApplied, false)
end)

T.test('updateLighting : joueur absent → maintain, ré-apply à son apparition, puis maintain', function()
	resetController()
	-- apply initial sans joueur (MAP_LOADED précoce) : applied=true (blackout),
	-- mais state.player reste nil.
	mockLighting.applyResult.player = nil
	controller:applyLighting()
	T.assertEqual(controller.lightingApplied, true)
	T.assertEqual(mockLighting.state.player, nil)
	T.assertEqual(countCalls('apply'), 1)
	-- tant que le joueur est absent : maintain seulement (pas de restore/apply en boucle)
	controller:updateLighting(0.1)
	T.assertEqual(countCalls('maintain'), 1)
	T.assertEqual(countCalls('apply'), 1)
	controller:updateLighting(0.1)
	T.assertEqual(countCalls('maintain'), 2)
	T.assertEqual(countCalls('apply'), 1)
	-- le joueur apparaît pendant un maintain : un apply complet est rejoué une fois
	mockLighting.playerAppearsOnMaintain = true
	controller:updateLighting(0.1)
	T.assertEqual(countCalls('maintain'), 3)
	T.assertEqual(countCalls('apply'), 2, 'ré-apply unique à l apparition du joueur')
	-- ensuite : maintain uniquement
	controller:updateLighting(0.1)
	T.assertEqual(countCalls('maintain'), 4)
	T.assertEqual(countCalls('apply'), 2)
end)

T.test('teardownMode : restore si lightingApplied, puis idempotent (gate)', function()
	resetController()
	controller.lightingApplied = true
	controller.lightingApplyAttempts = 3
	controller:teardownMode()
	T.assertEqual(countCalls('restore'), 1)
	T.assertEqual(controller.lightingApplied, false)
	T.assertEqual(controller.lightingApplyAttempts, 0)
	controller:teardownMode()
	T.assertEqual(countCalls('restore'), 1, 'second teardown : pas de restore (gate)')
end)

T.test('stop() : restore couvert via teardownMode, sans doublon ; rien sans apply préalable', function()
	resetController()
	_G.events = { removeDirectReceiver = function() end }
	_G.game = {
		worldObject = nil,
		EVENTS = { MAP_LOADED = 'ML', FINISHED_LOAD = 'FL',
			RESET_STARTED = 'RS', RESET_FINISHED = 'RF' },
	}
	_G.actor = { EVENTS = { DIED = 'DIED' } }
	controller.lightingApplied = true
	controller.started = true
	controller.stop()
	T.assertEqual(countCalls('restore'), 1, 'stop → teardownMode → restore (une seule fois)')
	T.assertEqual(controller.started, false)
	-- sans apply préalable : aucun restore
	resetController()
	_G.events = { removeDirectReceiver = function() end }
	_G.game = { worldObject = nil,
		EVENTS = { MAP_LOADED = 'ML', FINISHED_LOAD = 'FL',
			RESET_STARTED = 'RS', RESET_FINISHED = 'RF' } }
	_G.actor = { EVENTS = { DIED = 'DIED' } }
	controller.started = true
	controller.stop()
	T.assertEqual(countCalls('restore'), 0)
end)

T.test('onFeaturesChanged : passe par teardown+onMapLoaded (restore puis apply, sans duplication)', function()
	resetController()
	local world = { getMapID = function() return 'quarantine' end,
		isFinishingLoad = function() return false end }
	_G.game = { worldObject = world }
	controller.features = { night = true }
	controller.modeActive = true
	controller.currentWorldObj = world
	controller.currentMapID = 'quarantine'
	controller.lightingApplied = true -- un apply précédent est actif
	controller:onFeaturesChanged()
	T.assertEqual(countCalls('restore'), 1, 'teardown restore une fois')
	T.assertEqual(countCalls('apply'), 1, 'onMapLoaded ré-applique une fois')
	T.assertEqual(controller.lightingApplied, true)
end)

T.test('préservation des réglages waves/ammo/chase de wave_crescendo + défauts config.lighting', function()
	-- waves (sentinelles)
	T.assertEqual(config.waves.maxAliveBase, 15)
	T.assertEqual(config.waves.maxAliveCap, 30)
	T.assertEqual(config.waves.budgetBase, 15)
	T.assertEqual(config.waves.budgetSlope, 4.5)
	T.assertEqual(config.waves.budgetCap, 180)
	T.assertEqual(config.waves.groupMin, 2)
	T.assertEqual(config.waves.groupMax, 4)
	T.assertEqual(config.waves.preparationTime, 15)
	T.assertEqual(config.waves.intermissionTime, 20)
	T.assertEqual(config.waves.directionalChance, 0.82)
	T.assertEqual(config.waves.costTank, 4)
	T.assertEqual(config.waves.tankIntroWave, 4)
	-- ammo (sentinelles)
	T.assertEqual(config.ammo.pistolWeaponID, 'p320')
	T.assertEqual(config.ammo.startReserve, 51)
	T.assertEqual(config.ammo.reserveCap, 51)
	T.assertEqual(config.ammo.shotgunUnlockWave, 2)
	T.assertEqual(config.ammo.shotgunReserveCap, 25)
	T.assertEqual(config.ammo.intermissionPistolDrop, 36)
	T.assertEqual(config.ammo.maxDropsOnGround, 24)
	T.assertEqual(config.ammo.pickupRadius, 48)
	-- chase / IA (sentinelles)
	T.assertEqual(config.ai.chaseInterval, 0.5)
	T.assertEqual(config.ai.visibleRadius, 700)
	T.assertEqual(config.zombies.normal.dropChance, 0.45)
	T.assertEqual(type(controller.driveChase), 'function')
	T.assertEqual(type(controller.reassertDirectChase), 'function')
	T.assertEqual(type(zombie_types.verifyVisual), 'function')
	T.assertEqual(config.modVersion, '0.10.0')
	-- Défauts LIVRÉS de config.lighting — CHOIX UTILISATEUR 2026-12-24 : vision
	-- nocturne active, mais blackout et fogOfWar coupés (le blackout créait de
	-- grandes zones blanches). Le noir vient de config.darkness.
	-- On recharge une copie fraîche du module pour tester le défaut réel
	-- (resetController ré-arme enabled=true pour les tests de chemin actif).
	package.loaded['scripts/config'] = nil
	local freshConfig = require('scripts/config')
	package.loaded['scripts/config'] = config
	T.assertEqual(freshConfig.lighting.enabled, true)
	T.assertEqual(freshConfig.lighting.blackout, false)
	T.assertEqual(freshConfig.lighting.fogOfWar, false)
	T.assertEqual(freshConfig.lighting.nvg, true)
	T.assertEqual(freshConfig.lighting.maintainInterval, 2.0)
	T.assertEqual(freshConfig.lighting.nvgReassert, false)
	T.assertEqual(freshConfig.lighting.preserveCapabilityIfHasWeapon[1], 'nvb')
	T.assertEqual(freshConfig.lighting.preserveCapabilityIfHasWeapon[2], 'nvq')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
