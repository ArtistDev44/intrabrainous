-- Tests du câblage controller -> ambient_overlay. Les modules lighting et
-- ambient_overlay sont mockés AVANT require(controller) : on vérifie les gates
-- Zombie/Waves, l'option, update, teardown/stop et la réactivation sans doublon.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local mockAmbient = { calls = {}, failApply = false, applied = false }
local function ambientRecord(fn, value)
	mockAmbient.calls[#mockAmbient.calls + 1] = { fn = fn, value = value }
end
function mockAmbient.setModDirectory(value) ambientRecord('setModDirectory', value) end
function mockAmbient.setZombieActive(value)
	ambientRecord('setZombieActive', value)
	mockAmbient.zombieActive = value
end
function mockAmbient.setEnabled(value)
	ambientRecord('setEnabled', value)
	mockAmbient.enabled = value
end
function mockAmbient.apply()
	ambientRecord('apply')
	if mockAmbient.failApply then return false end
	mockAmbient.applied = true
	return true
end
function mockAmbient.restore()
	ambientRecord('restore')
	mockAmbient.applied = false
	return true
end
function mockAmbient.update(dt) ambientRecord('update', dt) end

package.loaded['scripts/ambient_overlay'] = mockAmbient

local mockLighting = { calls = {} }
local function lightingRecord(fn) mockLighting.calls[#mockLighting.calls + 1] = { fn = fn } end
function mockLighting.apply()
	lightingRecord('apply')
	return {
		ok = true, applied = true,
		blackout = { applied = true }, fogOfWar = { applied = true },
		nvg = { applied = true }, fallbacks = {},
	}
end
function mockLighting.maintain() lightingRecord('maintain') end
function mockLighting.restore() lightingRecord('restore') end
function mockLighting.getState() return { player = { id = 'player' } } end
package.loaded['scripts/lighting'] = mockLighting

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local controller = require('scripts/controller')
local config = require('scripts/config')
local zombie_types = require('scripts/zombie_types')
local audio_director = require('scripts/audio_director')
local horde_ai = require('scripts/horde_ai')
local global_mode = require('scripts/global_mode')

local function countCalls(fn)
	local n = 0
	for _, call in ipairs(mockAmbient.calls) do
		if call.fn == fn then n = n + 1 end
	end
	return n
end

local function lastValue(fn)
	for i = #mockAmbient.calls, 1, -1 do
		local call = mockAmbient.calls[i]
		if call.fn == fn then return call.value end
	end
	return nil
end

local function resetController()
	mockAmbient.calls = {}
	mockAmbient.failApply = false
	mockAmbient.applied = false
	mockAmbient.zombieActive = nil
	mockAmbient.enabled = nil
	mockLighting.calls = {}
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
	controller.ambientApplied = false
	controller.started = true
	controller.gameTime = 0
	controller.removeUpdateHook = function() end
	config.ambientOverlay.enabled = true
	config.lighting.enabled = true
	_G.getPlayerActor = function() return { id = 'player' } end
	_G.game = { worldObject = { getMapID = function() return 'quarantine' end } }
	controller.installUpdateHook = function() end
	zombie_types.register = function() end
	zombie_types.protectWorldRemoval = function() end
	zombie_types.setModDirectory = function() end
	zombie_types.ensureWorldNPCListsForWorld = function() end
	audio_director.setTankLayer = function() end
	horde_ai.glueSetPlayerSlow = function() end
	controller.clearBloodSplats = function() end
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

T.test('Zombie + world : apply une fois, option et dossier transmis', function()
	resetController()
	controller.setModDirectory('mods/dead_signal/files/')
	controller.features = { zombie = true, waves = false }
	controller:onMapLoaded()
	T.assertEqual(countCalls('apply'), 1)
	T.assertEqual(countCalls('setModDirectory'), 1)
	T.assertEqual(lastValue('setModDirectory'), 'mods/dead_signal/files/')
	T.assertEqual(lastValue('setEnabled'), true)
	T.assertEqual(lastValue('setZombieActive'), true)
	T.assertTrue(controller.ambientApplied)
	T.assertTrue(controller:applyAmbientOverlay())
	T.assertEqual(countCalls('apply'), 1, 'aucun double layer')
end)

T.test('Waves seul ou aucune feature : aucun layer, update ou restore', function()
	resetController()
	controller.features = { zombie = false, waves = true }
	controller:onMapLoaded()
	controller.director = nil
	controller.mode = nil
	controller:update(0.016)
	controller:teardownMode()
	T.assertEqual(countCalls('apply'), 0)
	T.assertEqual(countCalls('update'), 0)
	T.assertEqual(countCalls('restore'), 0)
	resetController()
	controller:onMapLoaded()
	controller:teardownMode()
	T.assertEqual(countCalls('apply'), 0)
	T.assertEqual(countCalls('restore'), 0)
end)

T.test('config.ambientOverlay.enabled=false : aucun apply même avec Zombie', function()
	resetController()
	config.ambientOverlay.enabled = false
	controller.features = { zombie = true, waves = false }
	controller:onMapLoaded()
	T.assertEqual(countCalls('apply'), 0)
	T.assertFalse(controller.ambientApplied)
end)

T.test('update appelle le module puis restore si option coupée', function()
	resetController()
	controller.features = { zombie = true, waves = false }
	controller:onMapLoaded()
	controller.director = nil
	controller.mode = nil
	controller:update(0.016)
	T.assertEqual(countCalls('update'), 1)
	T.assertEqual(lastValue('update'), 0.016)
	config.ambientOverlay.enabled = false
	controller:update(0.016)
	T.assertEqual(countCalls('restore'), 1)
	T.assertFalse(controller.ambientApplied)
	controller:update(0.016)
	T.assertEqual(countCalls('update'), 1, 'plus aucun update après restore')
end)

T.test('teardown puis stop : restore idempotent sans doublon', function()
	resetController()
	controller.features = { zombie = true, waves = false }
	controller:onMapLoaded()
	controller:teardownMode()
	T.assertEqual(countCalls('restore'), 1)
	controller:stop()
	T.assertEqual(countCalls('restore'), 1)
	T.assertEqual(lastValue('setZombieActive'), false)
end)

T.test('désactivation puis réactivation Zombie : restore puis nouvel apply unique', function()
	resetController()
	controller.features = { zombie = true, waves = false }
	controller:onMapLoaded()
	controller:setFeature('zombie', false)
	T.assertEqual(countCalls('restore'), 1)
	T.assertEqual(lastValue('setZombieActive'), false)
	controller:setFeature('zombie', true)
	T.assertEqual(countCalls('apply'), 1, 'apply attend le prochain world/onMapLoaded')
	controller:teardownMode()
	controller:onMapLoaded()
	T.assertEqual(countCalls('apply'), 2)
	T.assertTrue(controller:applyAmbientOverlay())
	T.assertEqual(countCalls('apply'), 2)
end)

T.test('échec apply : nettoyage immédiat et aucun état actif résiduel', function()
	resetController()
	mockAmbient.failApply = true
	controller.features = { zombie = true, waves = false }
	controller:onMapLoaded()
	T.assertEqual(countCalls('apply'), 1)
	T.assertEqual(countCalls('restore'), 1)
	T.assertFalse(controller.ambientApplied)
end)

T.test('préserve lighting, vagues, ammo et chase', function()
	resetController()
	controller.features = { zombie = true, waves = true, night = true }
	controller:onMapLoaded()
	T.assertEqual(#mockLighting.calls > 0, true)
	T.assertEqual(config.lighting.enabled, true)
	T.assertEqual(config.waves.budgetBase, 15)
	T.assertEqual(config.waves.maxAliveCap, 30)
	T.assertEqual(config.ammo.startReserve, 51)
	T.assertEqual(config.ammo.shotgunUnlockWave, 2)
	T.assertEqual(type(controller.updateAmbientOverlay), 'function')
	T.assertEqual(type(controller.restoreAmbientOverlay), 'function')
end)

T.test('remove/apply du mutator en pleine partie : update réapplique le layer', function()
	resetController()
	controller.features = { zombie = true, waves = false }
	controller:onMapLoaded()
	controller:setFeature('zombie', false)
	controller:setFeature('zombie', true)
	T.assertFalse(controller.ambientApplied)
	controller.director = nil
	controller.mode = nil
	controller:update(0.016)
	T.assertTrue(controller.ambientApplied)
	T.assertEqual(countCalls('apply'), 2)
	controller:update(0.016)
	T.assertEqual(countCalls('apply'), 2, 'pas de réapplication par frame')
end)

T.test('échec apply en update : au plus une tentative par seconde', function()
	resetController()
	mockAmbient.failApply = true
	controller.ambientRetry = nil
	controller.features = { zombie = true, waves = false }
	controller.currentWorldObj = _G.game.worldObject
	for _ = 1, 30 do controller:update(0.016) end
	T.assertEqual(countCalls('apply'), 1)
	T.assertEqual(countCalls('update'), 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
