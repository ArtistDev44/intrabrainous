-- Tests du cycle de vie du controleur avec mocks moteur (aucun jeu lance).
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local controller = require('scripts/controller')
local config = require('scripts/config')
local zombie_types = require('scripts/zombie_types')
local audio_director = require('scripts/audio_director')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
audio_director.tankLayerPlaying = false
audio_director.play = function() return true end

-- Les tests de dispatch ne souhaitent pas instancier de vraies classes/hook.
zombie_types.register = function() end
local actualInstallUpdateHook = controller.installUpdateHook
local actualTeardownMode = controller.teardownMode
controller.installUpdateHook = function() end
local actualStartGlobalMode = controller.startGlobalMode
local actualStartQuarantineMode = controller.startQuarantineMode
local actualOnMapLoaded = controller.onMapLoaded

local function resetController()
	controller.mode = nil
	controller.modeActive = false
	controller.currentWorldObj = nil
	controller.currentMapID = nil
	controller.director = nil
	controller.economy = nil
	controller.zombies = {}
	controller.globalState = nil
	controller.rng = nil
	controller.rngState = nil
	controller.playerDead = false
	controller.restartPending = false
	controller.gameTime = 0
	controller.aiTracker = nil
	controller.drops = nil
	controller.deathEffects = nil
	controller.activeExplosionDepth = nil
	controller.features = { zombie = false, waves = false }
	audio_director.tankLayerPlaying = false
end

T.test('onMapLoaded : dedup meme world puis reset sur nouveau world et dispatch global', function()
	resetController()
	controller.features = { zombie = false, waves = true }
	controller.startQuarantineMode = function(self)
		self.mode = 'quarantine'
		self.director = { wave = 1, score = 0 }
	end
	controller.startGlobalMode = function(self, mapID)
		self.mode = 'global'
		self.globalState = { mapID = mapID }
	end

	local world1 = { getMapID = function() return 'quarantine' end }
	local world2 = { getMapID = function() return 'quarantine' end }
	local world3 = { getMapID = function() return 'campaign_map' end }
	_G.game = { worldObject = world1 }

	controller:onMapLoaded()
	T.assertEqual(controller.mode, 'quarantine')
	T.assertEqual(controller.modeActive, true)
	T.assertEqual(controller.currentWorldObj, world1)

	-- Un second evenement pour le meme world ne doit rien reinitialiser.
	controller.director.score = 999
	controller:onMapLoaded()
	T.assertEqual(controller.director.score, 999)

	-- Un nouveau world doit abandonner tous les etats de l'ancien.
	controller.economy = { stale = true }
	controller.zombies = { { category = 'normal' } }
	_G.game.worldObject = world2
	controller:onMapLoaded()
	T.assertEqual(controller.currentWorldObj, world2)
	T.assertEqual(controller.director.score, 0)
	T.assertEqual(controller.economy, nil)
	T.assertEqual(#controller.zombies, 0)

	_G.game.worldObject = world3
	controller.features = { zombie = true, waves = false }
	controller:onMapLoaded()
	T.assertEqual(controller.mode, 'global')
	T.assertEqual(controller.globalState.mapID, 'campaign_map')
end)

T.test('mode global sans joueur : initialisation refusee et retry autorise', function()
	resetController()
	controller.features = { zombie = true, waves = false }
	controller.startGlobalMode = actualStartGlobalMode
	_G.getPlayerActor = function() return nil end
	local world = { getMapID = function() return 'campaign_map' end }
	_G.game = { worldObject = world }
	controller:onMapLoaded()
	T.assertEqual(controller.mode, nil)
	T.assertEqual(controller.modeActive, false)
	T.assertEqual(controller.globalState, nil)
end)

T.test('Zombie et Vagues sans aucun point d apparition : Zombie continue seul', function()
	resetController()
	controller.features = { zombie = true, waves = true }
	controller.startGlobalMode = function(self)
		self.mode, self.globalState = 'global', { cfg = {} }
		return true
	end
	controller.startQuarantineMode = actualStartQuarantineMode
	local saved = { controller.ensureHorde, controller.collectSpawnPoints,
		controller.collectDynamicSpawnPoints, controller.updateGlobal }
	controller.ensureHorde = function() end
	controller.collectSpawnPoints = function(self) self.spawnPoints = {} end
	controller.collectDynamicSpawnPoints = function() return 0 end
	local driven = 0
	controller.updateGlobal = function() driven = driven + 1 end
	_G.getPlayerActor = function() return {} end
	_G.game = { worldObject = { getMapID = function() return 'campaign_map' end } }
	controller:onMapLoaded()
	T.assertEqual(controller.director, nil, 'pas de vagues')
	T.assertEqual(controller.mode, 'global')
	T.assertTrue(controller.modeActive)
	controller:update(0.1)
	T.assertEqual(driven, 1, 'les zombies convertis restent pilotés')

	-- Vagues seul : rien n'a commencé, un prochain chargement peut réessayer.
	controller.features = { zombie = false, waves = true }
	_G.game = { worldObject = { getMapID = function() return 'campaign_map' end } }
	controller:onMapLoaded()
	T.assertEqual(controller.mode, nil)
	T.assertFalse(controller.modeActive)
	controller.ensureHorde, controller.collectSpawnPoints,
		controller.collectDynamicSpawnPoints, controller.updateGlobal = unpack(saved)
end)

T.test('restartRun : ancien etat conserve jusqu au nouveau world puis reset', function()
	resetController()
	controller.features = { zombie = false, waves = true }
	controller.startQuarantineMode = function(self)
		self.mode = 'quarantine'
		self.director = { wave = 1, score = 0 }
	end
	controller.mode = 'quarantine'
	controller.modeActive = true
	controller.currentWorldObj = { old = true }
	controller.currentMapID = 'quarantine'
	controller.director = { score = 500 }
	controller.economy = { stale = true }
	controller.zombies = { { category = 'tank' } }
	controller.rngState = 123
	controller.playerDead = true
	local calledMap, calledRestart
	local loadCalls = 0
	_G.game = {
		loadMap = function(mapID, isRestarting)
			loadCalls = loadCalls + 1
			calledMap, calledRestart = mapID, isRestarting
		end,
	}
	T.assertTrue(controller:restartRun())
	T.assertEqual(calledMap, config.mapID)
	T.assertEqual(calledRestart, true)
	T.assertEqual(controller.restartPending, true)
	T.assertFalse(controller:restartRun(), 'double-clic refuse pendant le reload')
	T.assertEqual(loadCalls, 1, 'un seul loadMap malgre deux callbacks')
	T.assertEqual(controller.playerDead, true, 'pas de second game over pendant le reload')
	T.assertEqual(controller.director.score, 500, 'ancien etat conserve avant le nouveau world')
	-- Le nouveau world declenche le teardown et une run entierement neuve.
	_G.game.worldObject = { getMapID = function() return 'quarantine' end }
	actualOnMapLoaded(controller)
	T.assertEqual(controller.restartPending, false)
	T.assertEqual(controller.playerDead, false)
	T.assertEqual(controller.director.score, 0)
	T.assertEqual(controller.economy, nil)
	T.assertEqual(controller.rngState ~= 123, true)
	T.assertEqual(#controller.zombies, 0)
end)

T.test('restartRun : Waves sur une autre map recharge cette map', function()
	resetController()
	controller.currentMapID = 'iv2_map6'
	controller.playerDead = true
	local calledMap, calledRestart = nil, nil
	_G.game = {
		loadMap = function(mapID, isRestarting)
			calledMap, calledRestart = mapID, isRestarting
		end,
	}
	T.assertTrue(controller:restartRun())
	T.assertEqual(calledMap, 'iv2_map6')
	T.assertEqual(calledRestart, true)
end)

T.test('restartRun : une partie sur quarantine_usine redemarre sur quarantine_usine', function()
	-- Point critique de la coexistence des deux maps QUARANTAINE : Recommencer doit
	-- recharger la map COURANTE (restartRun utilise self.currentMapID), jamais
	-- l'ancienne map historique par defaut.
	resetController()
	controller.currentMapID = config.mapIDUsine   -- 'quarantine_usine'
	controller.playerDead = true
	local calledMap, calledRestart = nil, nil
	_G.game = {
		loadMap = function(mapID, isRestarting)
			calledMap, calledRestart = mapID, isRestarting
		end,
	}
	T.assertTrue(controller:restartRun())
	T.assertEqual(calledMap, 'quarantine_usine')
	T.assertEqual(calledRestart, true)
	T.assertTrue(calledMap ~= config.mapID, 'pas de retour force sur l ancienne map')
end)

T.test('restartRun : echec de reload journalise sans perdre GAME_OVER', function()
	resetController()
	controller.mode = 'quarantine'
	controller.modeActive = true
	controller.director = { score = 500 }
	controller.playerDead = true
	_G.game = { loadMap = function() error('mock reload failed') end }
	T.assertFalse(controller:restartRun())
	T.assertEqual(controller.restartPending, false)
	T.assertEqual(controller.playerDead, true)
	T.assertEqual(controller.director.score, 500)
	T.assertEqual(controller.mode, 'quarantine')
end)

T.test('pruneZombies : une mort sans evenement DIED est comptée une seule fois', function()
	resetController()
	local notifiedCategory, notifiedScore, forgotten = nil, nil, false
	controller.director = {
		notifyKilled = function(self, category, score)
			notifiedCategory, notifiedScore = category, score
		end,
	}
	controller.aiTracker = { forget = function() forgotten = true end }
	local deadActor = { isDead = function() return true end }
	local liveActor = { isDead = function() return false end }
	controller.zombies = {
		{ actor = deadActor, category = 'normal' },
		{ actor = liveActor, category = 'tank' },
	}
	controller:pruneZombies()
	T.assertEqual(notifiedCategory, 'normal')
	T.assertEqual(notifiedScore, config.zombies.normal.score)
	T.assertEqual(forgotten, true)
	T.assertEqual(#controller.zombies, 1)
	T.assertEqual(controller.zombies[1].actor, liveActor)
	-- Un second passage ne compte pas deux fois la meme mort.
	notifiedCategory = nil
	controller:pruneZombies()
	T.assertEqual(notifiedCategory, nil)
end)

T.test('startQuarantineMode : aucun point ne demarre pas une vague impossible', function()
	resetController()
	controller.startQuarantineMode = actualStartQuarantineMode
	controller.collectSpawnPoints = function(self) self.spawnPoints = {} end
	_G.getPlayerActor = function() return {} end
	controller.mode = 'quarantine'
	local ok = controller:startQuarantineMode()
	T.assertEqual(ok, false)
	T.assertEqual(controller.mode, nil)
	T.assertEqual(controller.modeActive, false)
	T.assertEqual(controller.director, nil)
end)

T.test('startQuarantineMode : sans joueur, refus retryable sans mode actif', function()
	resetController()
	controller.startQuarantineMode = actualStartQuarantineMode
	_G.getPlayerActor = function() return nil end
	local collectCalled = false
	controller.collectSpawnPoints = function() collectCalled = true end
	local ok = controller:startQuarantineMode()
	T.assertFalse(ok)
	T.assertFalse(collectCalled, 'aucun etat de run ne doit etre initialise sans joueur')
	T.assertEqual(controller.mode, nil)
	T.assertEqual(controller.modeActive, false)
end)

T.test('DIED : le tracker anti-blocage oublie aussi l acteur retire', function()
	resetController()
	_G.game = { EVENTS = { MAP_LOADED = 'map', FINISHED_LOAD = 'finished' } }
	_G.actor = { EVENTS = { DIED = 'died' } }
	local forgotten, notified = false, false
	controller.aiTracker = { forget = function() forgotten = true end }
	controller.director = { wave = 1, notifyKilled = function() notified = true end }
	local deadActor = {}
	controller.zombies = { { actor = deadActor, category = 'normal', wave = 1 } }
	controller:handleEvent('died', deadActor)
	T.assertEqual(forgotten, true)
	T.assertEqual(notified, true)
	T.assertEqual(#controller.zombies, 0)
end)

T.test('evenements : MAP_LOADED initialise, FINISHED_LOAD ne initialise pas tot', function()
	resetController()
	_G.game = { EVENTS = { MAP_LOADED = 'map', FINISHED_LOAD = 'finished' } }
	local calls = 0
	controller.onMapLoaded = function() calls = calls + 1 end
	controller:handleEvent('map')
	controller:handleEvent('finished')
	T.assertEqual(calls, 1)
	controller.onMapLoaded = actualOnMapLoaded
end)

T.test('teardownMode : une nouvelle partie invalide les conversions précédentes', function()
	resetController()
	_G.game = {}
	local global_mode = require('scripts/global_mode')
	local npc = {}
	global_mode.markConverted(npc, 'tank')
	T.assertTrue(global_mode.isConverted(npc))
	controller:teardownMode()
	T.assertFalse(global_mode.isConverted(npc))
	T.assertEqual(global_mode.knownCategory(npc), 'tank')
end)

T.test('allure : contrôlée une fois par seconde dans les deux modes de jeu', function()
	resetController()
	local seen = {}
	local original = zombie_types.maintainLook
	zombie_types.maintainLook = function(npc, category) seen[#seen + 1] = category end
	controller.looksTimer = 0
	controller.zombies = { { actor = {}, category = 'tank' }, { actor = {}, category = 'normal' } }
	controller:updateZombieLooks(0.6)
	T.assertEqual(#seen, 0)
	controller:updateZombieLooks(0.6)
	T.assertTableEqual(seen, { 'tank', 'normal' })
	zombie_types.maintainLook = original
	-- branché dans la boucle du mode global ET dans celle des vagues
	local file = assert(io.open('../../files/scripts/controller.lua'))
	local _, calls = file:read('*a'):gsub('self:updateZombieLooks%(dt%)', '')
	file:close()
	T.assertEqual(calls, 2)
end)

T.test('evenements : RESET_STARTED nettoie puis RESET_FINISHED recrée la run', function()
	resetController()
	_G.game = { EVENTS = { RESET_STARTED = 'reset_start', RESET_FINISHED = 'reset_finish' } }
	local teardownCalls, mapCalls = 0, 0
	controller.teardownMode = function() teardownCalls = teardownCalls + 1 end
	controller.onMapLoaded = function() mapCalls = mapCalls + 1 end
	controller:handleEvent('reset_start')
	T.assertEqual(teardownCalls, 1)
	T.assertEqual(mapCalls, 0)
	controller:handleEvent('reset_finish')
	T.assertEqual(teardownCalls, 1)
	T.assertEqual(mapCalls, 1)
end)

T.test('temps de jeu : dt zero fige anti-blocage et dt positif avance', function()
	resetController()
	controller.gameTime = 12
	local nowSeen = nil
	controller.aiTracker = {
		update = function(self, id, x, y, now) nowSeen = now end,
	}
	controller.zombies = {
		-- hors de portee de contact : au contact, l'immobilite est normale
		{ actor = { getCenter = function() return 300, 300 end }, category = 'normal' },
	}
	_G.getPlayerActor = function()
		return { getCenter = function() return 0, 0 end }
	end
	controller:updateStuckZombies()
	T.assertEqual(nowSeen, 12)
	controller:update(0)
	controller:updateStuckZombies()
	T.assertEqual(nowSeen, 12)
	controller:update(1)
	controller:updateStuckZombies()
	T.assertEqual(nowSeen, 13)
end)

T.test('compte rendu : image, mort, coups reçus, zombies tués et fin de partie', function()
	resetController()
	local run_report = require('scripts/run_report')
	local seen, saved = {}, {}
	for _, name in ipairs({ 'update', 'finish', 'close', 'kill', 'hurt' }) do
		saved[name] = run_report[name]
		run_report[name] = function(...) seen[#seen + 1] = { name, ... } end
	end
	local savedUpdate = controller.update
	local ok, err = pcall(function()
		local function last(name, value)
			local call = seen[#seen] or {}
			T.assertEqual(call[1], name)
			if value ~= nil then T.assertEqual(call[2], value) end
		end
		_G.game = { updateDynamicObjects = function() return 'a' end }
		controller.update = function() end
		actualInstallUpdateHook(controller)
		T.assertEqual(_G.game.updateDynamicObjects(0.1), 'a')
		last('update', controller)
		T.assertTrue(seen[#seen][3].bands ~= nil, 'relevé de fluidité transmis')
		controller:removeUpdateHook()
		controller:notifyZombieKilled({ category = 'normal' })
		last('kill')
		local zombie, onHit = {}, nil
		local player = { onHitMelee = function() end }
		_G.getPlayerActor = function() return player end
		local horde_ai = require('scripts/horde_ai')
		local wrap = horde_ai.glueWrapPlayerMeleeHit
		horde_ai.glueWrapPlayerMeleeHit = function(_, fn) onHit = fn end
		controller.zombies = { { actor = zombie, category = 'tank' } }
		controller:ensureHorde()
		horde_ai.glueWrapPlayerMeleeHit = wrap
		onHit(zombie)
		last('hurt', 'tank')
		local count = #seen
		onHit({}) -- pas un zombie du mod
		T.assertEqual(#seen, count)
		controller:onPlayerDeath()
		last('finish', 'mort')
		actualTeardownMode(controller)
		for _, call in ipairs(seen) do count = call[1] == 'close' and 'close' or count end
		T.assertEqual(count, 'close')
	end)
	controller.update = savedUpdate
	for name, fn in pairs(saved) do run_report[name] = fn end
	if not ok then error(err, 0) end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
