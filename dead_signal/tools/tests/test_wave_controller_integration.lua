-- Intégration contrôleur <-> directeur : compteurs réels et événements spawn sûrs.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local controller = require('scripts/controller')
local config = require('scripts/config')
local audio_director = require('scripts/audio_director')

-- Capturés avant que prepareUpdate ne stubbe certaines méthodes : le test de
-- chasse directe ci-dessous doit exécuter les vraies updateHorde/updateStuck.
local actualUpdateHorde = controller.updateHorde
local actualUpdateStuckZombies = controller.updateStuckZombies
local actualReassertDirectChase = controller.reassertDirectChase
local actualGetPlayerPos = controller.getPlayerPos
local actualRegisterHordeZombie = controller.registerHordeZombie

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G.actor = { EVENTS = { DIED = 'died' } }
_G.game = { EVENTS = { MAP_LOADED = 'map', FINISHED_LOAD = 'finished' } }

local function actor(dead)
	return {
		isDead = function() return dead end,
		getCenter = function() return 10, 20 end,
	}
end

T.test('pruneZombies : syncAlive exclut convertis, dormants et autres vagues', function()
	local captured = nil
	controller.director = {
		wave = 2,
		notifyKilled = function() end,
		syncAlive = function(self, counts) captured = counts end,
	}
	controller.zombies = {
		{ actor = actor(false), category = 'normal', wave = 2 },
		{ actor = actor(false), category = 'sprinter', wave = 2 },
		{ actor = actor(false), category = 'normal', wave = 0, converted = true },
		{ actor = actor(false), category = 'tank', wave = 0, ambient = true },
		{ actor = actor(true), category = 'normal', wave = 2 },
		{ actor = actor(false), category = 'tank', wave = 1 },
	}
	controller.aiTracker = nil
	controller:pruneZombies()
	T.assertEqual(#controller.zombies, 5)
	T.assertEqual(captured.normal, 1)
	T.assertEqual(captured.sprinter, 1)
	T.assertEqual(captured.tank, 0, 'ni dormant ni ancienne vague ne comptent')
end)

T.test('DIED : un NPC converti ne fausse pas les compteurs de la vague', function()
	local kills = 0
	controller.director = {
		wave = 2,
		notifyKilled = function() kills = kills + 1 end,
	}
	controller.deathEffects = nil
	controller.activeExplosionDepth = nil
	controller.drops = nil
	controller.aiTracker = nil
	audio_director.play = function() return true end
	local converted = actor(true)
	controller.zombies = {
		{ actor = converted, category = 'normal', wave = 0, converted = true },
	}
	controller:handleEvent('died', converted)
	T.assertEqual(kills, 0)
	T.assertEqual(#controller.zombies, 0)

	local current = actor(true)
	controller.zombies = {
		{ actor = current, category = 'normal', wave = 2 },
	}
	controller:handleEvent('died', current)
	T.assertEqual(kills, 1)
end)

local function prepareUpdate(spawnImpl)
	controller.mode = 'quarantine'
	controller.features = { zombie = false, waves = true }
	controller.currentWorldObj = nil
	controller.globalState = nil
	controller.playerDead = false
	controller.gameTime = 0
	controller.runStartTime = 0
	controller.dbgTimer = 0
	controller.statusTimer = 0
	controller.syncTimer = 0
	controller.chaseTimer = 0
	controller.introShown = { sprinter = false, tank = false }
	controller.drops = nil
	controller.economy = nil
	controller.zombies = {}
	controller.spawnPoints = { { x = 600, y = 0 } }
	controller.waveDirectional = false
	controller.waveAngle = nil
	controller.director = {
		wave = 1,
		state = 'spawning',
		queue = {},
		score = 0,
		aliveByCategory = { normal = 0, sprinter = 0, tank = 0 },
		update = function()
			return { { type = 'spawn', category = 'normal', point = 1, wave = 1 } }
		end,
		notifySpawnFailed = function(self, category) self.failed = (self.failed or 0) + 1 end,
	}
	controller.dbg = function() end
	controller.neutralizeSlomo = function() end
	controller.syncEconomyFromGame = function() end
	controller.isPlayerDead = function() return false end
	controller.pruneZombies = function() end
	controller.driveChase = function() end
	controller.updateZombieMelee = function() end
	controller.updateZombieEffects = function() end
	controller.updateDeathEffects = function() end
	controller.updateStuckZombies = function() end
	controller.spawnZombie = spawnImpl
	audio_director.setTankLayer = function() end
end

T.test('DIED dormant : score et kill sans decrement de la vague', function()
	local notified = 0
	controller.director = {
		wave = 2,
		totalKills = { normal = 0, sprinter = 0, tank = 0 },
		score = 0,
		notifyKilled = function() notified = notified + 1 end,
	}
	controller.deathEffects = nil
	controller.activeExplosionDepth = nil
	controller.drops = nil
	controller.aiTracker = nil
	controller.horde = nil
	audio_director.play = function() return true end
	local deadActor = actor(true)
	controller.zombies = {
		{ actor = deadActor, category = 'normal', wave = 1, ambient = true },
	}
	controller:handleEvent('died', deadActor)
	T.assertEqual(notified, 0)
	T.assertEqual(controller.director.totalKills.normal, 1)
	T.assertEqual(controller.director.score, config.zombies.normal.score)
end)

T.test('update spawn : une erreur de création remet exactement un ennemi en file', function()
	prepareUpdate(function() error('mock spawn failure') end)
	controller:update(0.01)
	T.assertEqual(controller.director.failed, 1)
end)

T.test('update spawn : une erreur de notification ne duplique pas un spawn réussi', function()
	local entry = { actor = actor(false), category = 'normal', wave = 1 }
	prepareUpdate(function() return entry end)
	audio_director.play = function() error('mock notification failure') end
	controller:update(0.01)
	T.assertEqual(controller.director.failed, nil)
end)

T.test('update wave_start : fusil débloqué à la vague config.ammo.shotgunUnlockWave (2), pas avant', function()
	-- Emprunte le VRAI chemin controller:update (gestionnaire wave_start) avec
	-- le directeur mocke : la regle lue est bien config.ammo.shotgunUnlockWave.
	local hud = require('scripts/hud')
	T.assertEqual(config.ammo.shotgunUnlockWave, 2, 'calibration : unlock vague 2')
	local given = {}
	local originalGiveShotgun = controller.giveShotgun
	local originalWaveMessage = hud.waveMessage
	local originalPlay = audio_director.play
	_G.getPlayerActor = function() return nil end
	prepareUpdate(function() return nil end)
	controller.giveShotgun = function()
		given[#given + 1] = controller.director.wave
	end
	hud.waveMessage = function() return true end
	audio_director.play = function() return true end
	-- vague 1 : pas de deblocage
	controller.director.wave = 1
	controller.director.update = function()
		return { { type = 'wave_start', wave = 1, directional = false, angle = 0 } }
	end
	controller:update(0.01)
	T.assertEqual(#given, 0, 'pas de fusil a la vague 1')
	-- vague 2 : deblocage
	controller.director.wave = 2
	controller.director.update = function()
		return { { type = 'wave_start', wave = 2, directional = false, angle = 0 } }
	end
	controller:update(0.01)
	T.assertEqual(#given, 1, 'fusil debloque des la vague 2')
	T.assertEqual(given[1], 2)
	controller.giveShotgun = originalGiveShotgun
	hud.waveMessage = originalWaveMessage
	audio_director.play = originalPlay
end)

T.test('update réel : cache de cellule et unblock cancel/target nil/dest sans setPos', function()
	local player = { slowdown = 1, centerX = 320, centerY = 160 }
	function player:getPos() return -999, -888 end -- ne doit jamais devenir la cible
	function player:getCenter() return self.centerX, self.centerY end
	function player:onHitMelee() end
	function player:updateMoveSpeed() end

	prepareUpdate(function() return nil end)
	controller.updateHorde = actualUpdateHorde
	controller.updateStuckZombies = actualUpdateStuckZombies
	controller.reassertDirectChase = actualReassertDirectChase
	controller.getPlayerPos = actualGetPlayerPos
	controller.registerHordeZombie = actualRegisterHordeZombie
	controller.director.update = function() return {} end
	controller.horde = nil
	controller.hordeSlowApplied = 1
	controller.hordeSeq = 0
	controller.chaseTimer = 0 -- driveChase est stubbé : updateHorde doit suffire
	_G.getPlayerActor = function() return player end

	local events, destCalls, gridCalls = {}, {}, {}
	local setPosCalls, cancelCalls, vanillaHearCalls = 0, 0, 0
	local targetNilCalls, targetSetCalls = 0, 0
	local cancelFrames = {}
	local npc = { grid = {}, targetX = nil, targetY = nil, destX = nil, destY = nil }
	function npc:getCenter() return 32, 48 end
	function npc.grid:worldToGrid(x, y)
		gridCalls[#gridCalls + 1] = { x = x, y = y }
		return x / 16, y / 16
	end
	function npc:setDestPos(gx, gy)
		self.destX, self.destY = gx, gy
		local world = gridCalls[#gridCalls]
		destCalls[#destCalls + 1] = {
			gx = gx, gy = gy, worldX = world.x, worldY = world.y,
			frame = controller.gameTime,
		}
		events[#events + 1] = 'dest'
	end
	function npc:getTargetPos() return self.targetX, self.targetY end
	function npc:setTargetPos(gx, gy)
		self.targetX, self.targetY = gx, gy
		if gx == nil and gy == nil then
			targetNilCalls = targetNilCalls + 1
			events[#events + 1] = 'targetNil'
		else
			targetSetCalls = targetSetCalls + 1
			events[#events + 1] = 'targetSet'
		end
	end
	function npc:confirmTarget()
		self.targetX, self.targetY = self.destX, self.destY
	end
	function npc:setPos()
		setPosCalls = setPosCalls + 1
		events[#events + 1] = 'setPos'
	end
	function npc:cancelPathfind()
		cancelCalls = cancelCalls + 1
		cancelFrames[#cancelFrames + 1] = controller.gameTime
		events[#events + 1] = 'cancel'
	end
	function npc:setCanUsePath() end
	function npc:onHearSound()
		vanillaHearCalls = vanillaHearCalls + 1
		events[#events + 1] = 'vanillaHear'
	end

	local entry = { actor = npc, category = 'normal', wave = 1 }
	controller.zombies = { entry }
	entry.hordeSeq = controller:registerHordeZombie(npc, 'normal', 32, 48, true)
	local actions = { 'unblock', 'reposition', 'stuck_visible' }
	local trackerCalls = 0
	controller.aiTracker = {
		update = function()
			trackerCalls = trackerCalls + 1
			return actions[trackerCalls]
		end,
		forget = function() end,
	}

	local function assertDest(call, x, y, gx, gy)
		T.assertEqual(call.worldX, x)
		T.assertEqual(call.worldY, y)
		T.assertEqual(call.gx, gx)
		T.assertEqual(call.gy, gy)
	end

	-- Prime le cache puis simule la confirmation de base_goon_state. L'unblock
	-- suivant aura donc une VRAIE cible confirmée à invalider, pas un nil initial.
	controller:updateHorde(0)
	T.assertEqual(#destCalls, 1)
	assertDest(destCalls[1], 320, 160, 20, 10)
	npc:confirmTarget()

	-- Frame 1 : même cellule confirmée, unblock force exactement une écriture.
	controller:update(0.01)
	T.assertEqual(#destCalls, 2)
	assertDest(destCalls[2], 320, 160, 20, 10)
	T.assertEqual(destCalls[2].frame, controller.gameTime)
	T.assertEqual(setPosCalls, 0)

	-- Frame 2 : action héritée et même cellule, aucune réécriture/téléportation.
	controller:update(0.01)
	T.assertEqual(#destCalls, 2)
	T.assertEqual(setPosCalls, 0)

	-- Frame 3 : franchissement de cellule, appel immédiat malgré stuck_visible.
	player.centerX, player.centerY = 640, 480
	controller:update(0.01)
	T.assertEqual(#destCalls, 3)
	assertDest(destCalls[3], 640, 480, 40, 30)
	T.assertEqual(setPosCalls, 0)

	T.assertEqual(trackerCalls, 3)
	T.assertEqual(cancelCalls, 1, 'seul unblock relance le pathfinding')
	T.assertEqual(targetNilCalls, 1)
	T.assertEqual(vanillaHearCalls, 0)
	local cancelIndex = nil
	for i, event in ipairs(events) do
		T.assertFalse(event == 'targetSet', 'le mod ne fixe jamais targetPos à la cellule')
		if event == 'cancel' then
			cancelIndex = i
			break
		end
	end
	T.assertTrue(cancelIndex ~= nil)
	T.assertEqual(events[cancelIndex + 1], 'targetNil')
	T.assertEqual(events[cancelIndex + 2], 'dest',
		'cancel -> target nil -> destination canonique dans la même frame')
	T.assertEqual(destCalls[2].frame, cancelFrames[1])

	-- Mode zombie : le tir est entendu dans la zone (2500 px) — la réception
	-- vanilla onHearSound s'exécute, mais le mock ne pose pas de destination :
	-- le pilote de chasse continue d'imposer celle du joueur. À cellule
	-- identique la frame suivante n'écrit pas ; un franchissement est immédiat.
	local beforeShot = #destCalls
	npc:onHearSound(999, 999, 900, 4, player, 0)
	T.assertEqual(vanillaHearCalls, 1, 'mode zombie : tir entendu dans la zone (2500 px)')
	T.assertEqual(#destCalls, beforeShot, 'le tir ne remplace pas la destination')
	controller:update(0.01)
	T.assertEqual(#destCalls, beforeShot, 'même cellule après le tir : cache conservé')
	player.centerX = 800
	controller:update(0.01)
	T.assertEqual(#destCalls, beforeShot + 1, 'nouvelle cellule après le tir : appel immédiat')
	assertDest(destCalls[#destCalls], 800, 480, 50, 30)
	T.assertEqual(setPosCalls, 0)
	T.assertEqual(targetSetCalls, 0, 'targetPos n est jamais fixé à la cellule joueur')
end)

-- Un ravitaillement pose 9x19MM et 12G au même point : leurs distances sont égales.
T.test('ramassage : la réserve pleine d une munition ne bloque pas l autre au même endroit', function()
	local cfg = config.ammo
	for _, full in ipairs({ cfg.pistolAmmoID, cfg.shotgunAmmoID }) do
		prepareUpdate(function() return nil end)
		controller.getPlayerPos = function() return 0, 0 end
		audio_director.play = function() return true end
		local given = {}
		_G.getPlayerActor = function() return {
			giveAmmo = function(_, id, amount) given[id] = (given[id] or 0) + amount end,
		} end
		controller.economy = {
			wouldRefusePickup = function(_, id) return id == full end,
			pickup = function() end,
			isLowAmmo = function() return false end, weapons = {},
		}
		controller.drops = require('scripts/supply_drops').new(cfg, T.makeRng(3))
		controller.drops:spawn(10, 0, cfg.pistolAmmoID, 24)
		controller.drops:spawn(10, 0, cfg.shotgunAmmoID, 6)
		for _ = 1, 3 do controller:update(0.016) end
		local other = full == cfg.pistolAmmoID and cfg.shotgunAmmoID or cfg.pistolAmmoID
		T.assertEqual(given[other], other == cfg.pistolAmmoID and 24 or 6, 'pleine : ' .. full)
		T.assertEqual(given[full], nil)
		T.assertEqual(controller.drops:count(), 1, 'le lot refusé reste au sol')
	end
	controller.syncEconomyFromGame, controller.economy, controller.drops = nil, nil, nil
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
