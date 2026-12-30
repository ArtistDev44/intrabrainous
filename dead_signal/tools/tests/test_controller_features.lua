-- Tests du dispatch des features Zombie/Waves et des points de vague dynamiques.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local controller = require('scripts/controller')
local config = require('scripts/config')
local global_mode = require('scripts/global_mode')
local zombie_types = require('scripts/zombie_types')
local originalStartQuarantineMode = controller.startQuarantineMode
local originalGivePlayerLoadout = controller.givePlayerLoadout
local originalGiveBlade = controller.giveBlade
local originalOnMapLoaded = controller.onMapLoaded

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G.getPlayerActor = function() return { id = 'player' } end
_G.game = {
	worldObject = { getMapID = function() return 'map42' end },
	updateDynamicObjects = function() end,
}

local function reset()
	controller.mode = nil
	controller.modeActive = false
	controller.currentWorldObj = nil
	controller.currentMapID = nil
	controller.globalState = nil
	controller.director = nil
	controller.zombies = {}
	controller.spawnPoints = {}
	controller.features = { zombie = false, waves = false, katana = false }
	controller.rng = T.makeRng(42)
	controller.gameTime = 0
	controller.started = true
end

T.test('setFeature : seules les quatre features connues sont acceptées', function()
	reset()
	T.assertTrue(controller:setFeature('zombie', true))
	T.assertTrue(controller:setFeature('waves', true))
	T.assertTrue(controller:setFeature('night', true))
	T.assertEqual(controller.features.night, true)
	T.assertTrue(controller:setFeature('escape', true))
	T.assertEqual(controller.features.escape, true)
	T.assertFalse(controller:setFeature('other', true))
	T.assertEqual(controller.features.zombie, true)
	T.assertEqual(controller.features.waves, true)
	T.assertEqual(controller.features.other, nil)
end)

T.test('onMapLoaded : Zombie + Waves sont cumulatifs sur une autre map', function()
	reset()
	controller.features = { zombie = true, waves = true }
	local calls = {}
	controller.teardownMode = function(self)
		self.mode = nil
		self.director = nil
		self.globalState = nil
	end
	controller.installUpdateHook = function() end
	zombie_types.register = function() end
	controller.startGlobalMode = function(self, mapID)
		calls[#calls + 1] = 'zombie:' .. tostring(mapID)
		self.mode = 'global'
		self.globalState = { cfg = { convertExistingNPCs = true } }
		return true
	end
	controller.startQuarantineMode = function(self, mapID)
		calls[#calls + 1] = 'waves:' .. tostring(mapID)
		self.director = {}
		return true
	end
	controller:onMapLoaded()
	T.assertEqual(#calls, 2)
	T.assertEqual(calls[1], 'zombie:map42')
	T.assertEqual(calls[2], 'waves:map42')
	T.assertTrue(controller.modeActive)
end)

T.test('onMapLoaded : Waves seul ne appelle jamais la conversion globale', function()
	reset()
	controller.features = { zombie = false, waves = true }
	local globalCalls, waveCalls = 0, 0
	controller.teardownMode = function(self) self.mode = nil end
	controller.installUpdateHook = function() end
	zombie_types.register = function() end
	controller.startGlobalMode = function() globalCalls = globalCalls + 1 end
	controller.startQuarantineMode = function(self, mapID)
		waveCalls = waveCalls + 1
		T.assertEqual(mapID, 'map42')
		self.director = {}
		self.mode = 'global'
		return true
	end
	controller:onMapLoaded()
	T.assertEqual(globalCalls, 0)
	T.assertEqual(waveCalls, 1)
	T.assertTrue(controller.modeActive)
end)

T.test('onMapLoaded : aucune feature ne charge les assets ni un mode', function()
	reset()
	local registerCalls = 0
	zombie_types.register = function() registerCalls = registerCalls + 1 end
	controller.teardownMode = function(self) self.mode = nil end
	controller:onMapLoaded()
	T.assertEqual(registerCalls, 0)
	T.assertFalse(controller.modeActive)
	T.assertEqual(controller.mode, nil)
end)

T.test('collectDynamicSpawnPoints : huit directions valides et dédupliquées', function()
	reset()
	controller.getPlayerPos = function() return 0, 0 end
	local originalFind = global_mode.findPFPoint
	global_mode.findPFPoint = function(px, py, cx, cy) return { x = cx, y = cy } end
	local count = controller:collectDynamicSpawnPoints()
	T.assertEqual(count, 8)
	T.assertEqual(#controller.spawnPoints, 8)
	for _, point in ipairs(controller.spawnPoints) do
		local distance = math.sqrt(point.x * point.x + point.y * point.y)
		T.assertTrue(distance >= (config.spawn.minDistanceFromPlayer or 500))
	end
	-- Si le pathfinding snap tout au même endroit, un seul point est conservé.
	global_mode.findPFPoint = function() return { x = 600, y = 0 } end
	count = controller:collectDynamicSpawnPoints()
	T.assertEqual(count, 1)
	global_mode.findPFPoint = originalFind
end)

T.test('startQuarantineMode autre map : état global sans conversion si Waves seul', function()
	reset()
	controller.startQuarantineMode = originalStartQuarantineMode
	controller.features = { zombie = false, waves = true }
	controller.currentMapID = 'map42'
	controller.collectSpawnPoints = function(self)
		self.spawnPoints = { { x = 600, y = 0, id = 'mock' } }
	end
	controller.givePlayerLoadout = function() end
	controller.giveBlade = function() end
	controller.neutralizeSlomo = function() end
	controller.dbg = function() end
	controller.debugAudioInfo = function() end
	global_mode.applyAmbiance = function() return true end
	T.assertTrue(controller:startQuarantineMode('map42'))
	T.assertEqual(controller.mode, 'global')
	T.assertTrue(controller.director ~= nil)
	T.assertTrue(controller.globalState ~= nil)
	T.assertEqual(controller.globalState.cfg.convertExistingNPCs, false)
	T.assertEqual(controller.globalState.cfg.continuousSpawns, false)
	T.assertEqual(controller.globalState.cfg.crates.enabled, false)
end)

T.test('onFeaturesChanged : differe les worlds partiels puis recharge le world courant', function()
	reset()
	local oldWorld = { isFinishingLoad = function() return false end }
	controller.currentWorldObj = oldWorld
	controller.modeActive = true
	controller.mode = 'global'
	local teardownCalls, mapCalls = 0, 0
	controller.teardownMode = function() teardownCalls = teardownCalls + 1 end
	controller.onMapLoaded = function() mapCalls = mapCalls + 1 end
	-- Nouveau world pendant initWorld : même un joueur déjà visible ne suffit pas.
	_G.game.worldObject = { isFinishingLoad = function() return false end }
	controller:onFeaturesChanged()
	T.assertEqual(teardownCalls, 0)
	T.assertEqual(mapCalls, 0)
	-- Même world mais finishingLoad encore actif : differential également.
	_G.game.worldObject = oldWorld
	oldWorld.isFinishingLoad = function() return true end
	controller:onFeaturesChanged()
	T.assertEqual(teardownCalls, 0)
	-- World courant finalisé : un seul cycle teardown + dispatch.
	oldWorld.isFinishingLoad = function() return false end
	controller:onFeaturesChanged()
	T.assertEqual(teardownCalls, 1)
	T.assertEqual(mapCalls, 1)
end)

T.test('givePlayerLoadout : réutilise le P320 restauré et fixe la réserve sans doublon', function()
	reset()
	controller.givePlayerLoadout = originalGivePlayerLoadout
	controller.playerWeaponGiven = false
	controller.playerWeapon = nil
	controller.economy = nil
	local existing = { magSize = 17, chamberAmount = 1, maxAmmo = 51, mag = 17 }
	local setAmmoID, setAmmoAmount = nil, nil
	local player = {
		getWeaponByID = function(self, id)
			T.assertEqual(id, 'p320')
			return existing
		end,
		setAmmo = function(self, id, amount)
			setAmmoID, setAmmoAmount = id, amount
		end,
	}
	_G.getPlayerActor = function() return player end
	_G.weapons = { instantiate = function() error('double instantiation interdite') end }
	controller.syncEconomyFromGame = function() end
	local loadoutResult = controller:givePlayerLoadout()
	T.assertTrue(loadoutResult, 'result=' .. tostring(loadoutResult)
		.. ' weapon=' .. tostring(controller.playerWeapon)
		.. ' setAmmo=' .. tostring(setAmmoAmount))
	T.assertEqual(controller.playerWeapon, existing)
	T.assertEqual(setAmmoID, '9x19MM')
	T.assertEqual(setAmmoAmount, config.ammo.startReserve, 'reserve fixee au depart configure (51)')
	T.assertTrue(controller.playerWeaponGiven)
end)

T.test('givePlayerLoadout : partie reprise, les munitions du joueur ne bougent pas', function()
	for _, case in ipairs({ { resumed = true, own = true, ammo = 60 }, { resumed = true, own = true, ammo = 5 },
		{ resumed = true, own = false, ammo = 5, expected = config.ammo.startReserve },
		{ resumed = false, own = true, ammo = 60, expected = config.ammo.startReserve } }) do
		reset()
		controller.givePlayerLoadout = originalGivePlayerLoadout
		controller.playerWeaponGiven, controller.playerWeapon, controller.economy = false, nil, nil
		controller.resumed = case.resumed
		local gun = { magSize = 17, chamberAmount = 1, maxAmmo = 51, mag = 9 }
		local player = { ammo = case.ammo,
			getWeaponByID = function() return case.own and gun or nil end,
			addWeapon = function() end,
			setAmmo = function(self, _, amount) self.ammo = amount end }
		_G.getPlayerActor = function() return player end
		_G.weapons = { instantiate = function() return gun end }
		controller.syncEconomyFromGame = function() end
		T.assertTrue(controller:givePlayerLoadout())
		T.assertEqual(player.ammo, case.expected or case.ammo)
		T.assertEqual(gun.mag, 9)
	end
	controller.resumed = false
end)

T.test('choix au menu sans pistolet : ni P320 en plus, ni cartouches à la reprise', function()
	for _, id in ipairs({ 'remington_870', 'ds_crossbow' }) do
		reset()
		controller.givePlayerLoadout = originalGivePlayerLoadout
		controller.playerWeaponGiven, controller.playerWeapon, controller.economy = false, nil, nil
		controller.shotgunGiven, controller.shotgunWeapon = false, nil
		controller.resumed, controller.currentMapID = true, 'antidote'
		local gun = { id = id, magSize = 5, chamberAmount = 1, maxAmmo = 25, mag = 3 }
		local player = {
			getWeaponByID = function(_, wanted) return wanted == id and gun or nil end,
			addWeapon = function() error('arme ajoutée') end,
			setAmmo = function() error('réserve modifiée') end,
			giveAmmo = function() error('munitions ajoutées') end,
			getAmmo = function() return 10 end,
		}
		local savedPlayer = _G.getPlayerActor
		_G.getPlayerActor = function() return player end
		controller.syncEconomyFromGame = function() end
		T.assertTrue(controller:givePlayerLoadout())
		T.assertEqual(controller.playerWeapon, nil)
		if id == 'remington_870' then
			T.assertTrue(controller.shotgunGiven, 'le fusil ne doit pas être redonné')
			controller:giveShotgun()
		end
		-- Et à la validation du menu, l'arbalète seule n'appelle pas le P320.
		controller.resumed, controller.playerWeaponGiven = false, false
		controller.bladeGiven = false
		player.setAmmo = function() end
		controller:adoptLoadout()
		T.assertTrue(controller.playerWeaponGiven or id == 'ds_crossbow')
		T.assertEqual(controller.playerWeapon, nil)
		_G.getPlayerActor = savedPlayer
	end
	controller.currentMapID, controller.shotgunGiven, controller.shotgunWeapon = nil, false, nil
end)

T.test('givePlayerLoadout : un second appel ne redemande même pas le joueur', function()
	reset()
	controller.givePlayerLoadout = originalGivePlayerLoadout
	controller.playerWeaponGiven = true
	_G.getPlayerActor = function() error('double dotation interdite') end
	controller:givePlayerLoadout()
	T.assertTrue(controller.playerWeaponGiven)
	controller.playerWeaponGiven = false
	_G.getPlayerActor = function() return { id = 'player' } end
end)

T.test('equipPlayerLoadout : le P320 est réellement sélectionné après la lame', function()
	reset()
	local weapon = { id = 'p320' }
	local equipped, equipSelf = nil, nil
	local player = {
		_equipWeapon = function(self, value)
			equipSelf, equipped = self, value
		end,
	}
	_G.getPlayerActor = function() return player end
	controller.playerWeapon = weapon
	T.assertTrue(controller:equipPlayerLoadout())
	T.assertEqual(equipSelf, player)
	T.assertEqual(equipped, weapon)
	controller.playerWeapon = nil
	T.assertFalse(controller:equipPlayerLoadout(), 'aucune arme à équiper')
end)

T.test('giveBlade : donnée une fois, jamais en double après une reprise de sauvegarde', function()
	reset()
	controller.giveBlade = originalGiveBlade
	local bag, savedWeapons = {}, _G.weapons
	_G.weapons = { instantiate = function(_, id) return { id = id } end }
	_G.getPlayerActor = function() return {
		getWeaponByID = function(_, id) for _, w in ipairs(bag) do if w.id == id then return w end end end,
		addWeapon = function(_, w) bag[#bag + 1] = w end,
	} end
	controller.bladeGiven, controller.bladeWeapon = nil, nil
	controller.features = { zombie = true, waves = true, katana = false }
	controller:giveBlade()
	controller.bladeTimer = 0
	controller:keepBlade(1)
	T.assertEqual(#bag, 0, 'modificateur Katana éteint : aucune lame, même en mode zombie')
	controller.features.katana = true
	controller:giveBlade()
	T.assertEqual(#bag, 1)
	controller.bladeGiven, controller.bladeWeapon = nil, nil
	controller:giveBlade()
	T.assertEqual(#bag, 1, 'la lame de la sauvegarde suffit')
	T.assertEqual(controller.bladeWeapon, bag[1])
	_G.weapons = savedWeapons
end)

T.test('Katana : hors du mode zombie, il ne donne rien et n\'accroche rien', function()
	reset()
	controller.giveBlade = originalGiveBlade
	controller.features = { zombie = false, waves = false, night = false, minimap = false, katana = true }
	local savedWeapons, savedPlayer, savedWorld = _G.weapons, _G.getPlayerActor, _G.game.worldObject
	local savedMap, savedTeardown, savedHook = controller.onMapLoaded, controller.teardownMode, controller.installUpdateHook
	controller.onMapLoaded, controller.teardownMode = originalOnMapLoaded, function() end
	local bag, hooks = {}, 0
	controller.installUpdateHook = function() hooks = hooks + 1 end
	_G.weapons = { registeredByID = { katana = {} }, instantiate = function(_, id) return { id = id } end }
	_G.getPlayerActor = function() return {
		getWeaponByID = function(_, id) for _, w in ipairs(bag) do if w.id == id then return w end end end,
		addWeapon = function(_, w) bag[#bag + 1] = w end,
	} end
	_G.game.worldObject = { getMapID = function() return 'iv2_map3' end }
	controller.bladeGiven, controller.bladeWeapon, controller.mode, controller.modeActive = false, nil, nil, false
	controller:onMapLoaded()
	T.assertEqual(controller.mode, nil)
	T.assertEqual(hooks, 0)
	for _, other in ipairs({ 'minimap', 'night' }) do -- un autre modificateur ne le donne pas non plus
		controller.features = { zombie = false, waves = false, katana = true, [other] = true }
		controller:giveBlade()
		controller.bladeTimer = 0
		controller:keepBlade(1)
	end
	T.assertEqual(#bag, 0)
	controller.features = { zombie = true, katana = true }
	controller.bladeTimer = 0
	controller:keepBlade(1)
	T.assertEqual(bag[1] and bag[1].id, 'katana', 'en mode zombie')
	bag[1] = nil -- le menu d'équipement de la campagne retire toutes les armes
	controller.bladeTimer = 0
	controller:keepBlade(1)
	T.assertEqual(bag[1] and bag[1].id, 'katana', 'il revient')
	controller.onMapLoaded, controller.teardownMode, controller.installUpdateHook = savedMap, savedTeardown, savedHook
	_G.weapons, _G.getPlayerActor, _G.game.worldObject = savedWeapons, savedPlayer, savedWorld
end)

T.test('armes du mod : le joueur en est propriétaire avant de les recevoir', function()
	-- Sans propriétaire, la caméra du jeu plante (214383:2834, 2026-12-23).
	reset()
	controller.givePlayerLoadout, controller.giveBlade = originalGivePlayerLoadout, originalGiveBlade
	local bag, savedWeapons, savedPlayer = {}, _G.weapons, _G.getPlayerActor
	_G.weapons = { instantiate = function(_, id)
		return { id = id, setOwner = function(self, owner) self.owner = owner end }
	end }
	local player = { getWeaponByID = function() end, setAmmo = function() end, giveAmmo = function() end }
	function player:addWeapon(weapon)
		T.assertEqual(weapon.owner, self, tostring(weapon.id) .. ' sans propriétaire')
		bag[#bag + 1] = weapon
	end
	_G.getPlayerActor = function() return player end
	controller.playerWeaponGiven, controller.shotgunGiven, controller.bladeGiven = false, false, false
	controller.features.katana, controller.features.zombie = true, true
	controller:givePlayerLoadout()
	controller:giveShotgun()
	controller:giveBlade()
	T.assertEqual(#bag, 3)
	_G.weapons, _G.getPlayerActor = savedWeapons, savedPlayer
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
