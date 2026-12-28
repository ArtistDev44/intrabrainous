-- Intégration controller <-> horde_ai : spawn, réveil, chasse directe et slow mockés.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local controller = require('scripts/controller')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local zombie_types = require('scripts/zombie_types')
local global_mode = require('scripts/global_mode')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(key, fallback) return fallback end
config.debug = false

local function makePlayer(x, y)
	local player = { x = x or 0, y = y or 0, slowdown = 1, damage = 0, moveSpeedCalls = 0 }
	function player:getPos() return self.x, self.y end
	function player:getCenter() return self.x, self.y end
	function player:getMaxHealth() return 100 end
	function player:getWeapon() return nil end
	function player:onHitMelee(attacker, damage) self.damage = self.damage + damage end
	function player:updateMoveSpeed() self.moveSpeedCalls = self.moveSpeedCalls + 1 end
	function player:updateGearNoise() self.slowdown = 1 end
	return player
end

local function reset(player)
	controller.zombies = {}
	controller.horde = nil
	controller.hordeSlowApplied = 1
	controller.chaseTimer = 0
	controller.hordeSeq = 0
	controller.director = { wave = 1, totalKills = { normal = 0, sprinter = 0, tank = 0 }, score = 0 }
	controller.features = { zombie = false, waves = true }
	controller.mode = 'quarantine'
	controller.currentMapID = 'quarantine'
	controller.currentWorldObj = nil
	controller.gameTime = 10
	controller.spawnPoints = {}
	controller.aiTracker = nil
	controller.deathEffects = nil
	controller.activeExplosionDepth = nil
	controller.surround, controller.surroundTimer = nil, 0
	controller.chaseCursor, controller.sightCursor = 0, 0
	_G.getPlayerActor = function() return player end
end

local function makeSpawnNpc(order)
	local npc = { x = 0, y = 0, grid = {}, state = { id = 'idle' } }
	local state = npc.state
	function state:goToAlert()
		order[#order + 1] = 'alert'
		self.id = 'goon_alert'
		return true
	end
	function state:setAlways(value) self.always = value end
	function state:setCanSearch(value) self.canSearch = value end
	function npc.grid:worldToGrid(x, y) return x / 16, y / 16 end
	function npc:getState() return self.state end
	function npc:getClassID() return 42 end
	function npc:assignID() order[#order + 1] = 'assignID' end
	function npc:setPos(x, y) self.x, self.y = x, y order[#order + 1] = 'setPos' end
	function npc:getPos() return self.x, self.y end
	function npc:getCenter() return self.x, self.y end
	function npc:removeWeapon() order[#order + 1] = 'removeWeapon' end
	function npc:verifyUnarmed() end
	function npc:setMaxHealth(value) self.maxHealth = value end
	function npc:setHealth(value) self.health = value end
	function npc:setRelationshipBitmask(value) self.relationship = value end
	function npc:changeSuspicion(value) self.suspicion = value end
	function npc:setConversationDelay(value) end
	function npc:filterEnemies() end
	function npc:onPlacedIntoMap() order[#order + 1] = 'onPlacedIntoMap' end
	function npc:makeActive()
		order[#order + 1] = 'makeActive'
		self.state.id = 'idle' -- postLoad réinitialise l'état : alerte à réappliquer
		self.IN_NPC_LIST = true
		self.IN_ACTIVE_LIST = true
	end
	function npc:setCanUsePath(value) self.canUsePath = value end
	function npc:setVisionEnemy(value) self.visionEnemy = value end
	function npc:setEnemyInSight(value) self.enemyInSight = value end
	function npc:setDestPos(x, y)
		order[#order + 1] = 'dest'
		self.destX, self.destY = x, y
	end
	function npc:isDead() return false end
	function npc:onHearSound() order[#order + 1] = 'vanillaHear' end
	return npc
end

local function makeCacheNpc(x, y)
	local npc = {
		x = x or 0, y = y or 0, grid = {}, destCalls = {}, events = {},
		targetX = nil, targetY = nil, destX = nil, destY = nil,
	}
	function npc:getCenter() return self.x, self.y end
	function npc.grid:worldToGrid(wx, wy)
		return math.floor(wx / 16), math.floor(wy / 16)
	end
	function npc:setDestPos(gx, gy)
		self.destX, self.destY = gx, gy
		self.destCalls[#self.destCalls + 1] = { gx = gx, gy = gy }
	end
	function npc:getTargetPos() return self.targetX, self.targetY end
	function npc:setTargetPos(gx, gy)
		self.targetX, self.targetY = gx, gy
		self.events[#self.events + 1] = { name = 'target', x = gx, y = gy }
	end
	function npc:cancelPathfind()
		self.events[#self.events + 1] = { name = 'cancel' }
	end
	function npc:confirmTarget()
		-- Simule base_goon_state après consommation de la destination.
		self.targetX, self.targetY = self.destX, self.destY
	end
	return npc
end

local function prepareSpawn(npc, order, player)
	reset(player)
	_G.actor = {
		new = function(className) return npc end,
		RELATIONSHIP_BITVALUES = { NPC_ENEMY = 2 },
	}
	_G.game = {
		worldObject = { npcs = {}, activeNPCs = {}, fighterNPCs = {}, npcsByClass = {} },
	}
	zombie_types.applyExperienceLevel = function() end
	zombie_types.applyBehavior = function() return true end
	zombie_types.applyVisual = function() return true end
	controller.applyZombieStats = function(self, target)
		order[#order + 1] = 'stats'
	end
	controller.applyZombieVoice = function() end
	controller.wrapZombieBlood = function() return true end
	controller.dbg = function() end
end

local function lastIndex(order, name, after)
	local found = nil
	for i, value in ipairs(order) do
		if value == name and i > (after or 0) then found = i end
	end
	return found
end

local function countValue(order, name)
	local count = 0
	for _, value in ipairs(order) do
		if value == name then count = count + 1 end
	end
	return count
end

T.test('spawnZombieAt : makeActive puis stats puis alerte puis destination grille', function()
	local order = {}
	local player = makePlayer(0, 0)
	local npc = makeSpawnNpc(order)
	prepareSpawn(npc, order, player)
	local entry = controller:spawnZombieAt('normal', 160, 240)
	T.assertTrue(entry ~= nil)
	local active = lastIndex(order, 'makeActive')
	local stats = lastIndex(order, 'stats')
	local alert = lastIndex(order, 'alert', active)
	local dest = lastIndex(order, 'dest')
	T.assertTrue(active ~= nil and stats ~= nil and alert ~= nil and dest ~= nil)
	T.assertTrue(active < stats, 'les stats doivent être réappliquées après makeActive')
	T.assertTrue(stats < alert, 'makeActive a réinitialisé l état : alerte après stats')
	T.assertTrue(alert < dest, 'la destination suit l alerte')
	T.assertEqual(npc.destX, 0)
	T.assertEqual(npc.destY, 0)
	T.assertTrue(controller.horde:isAwake(npc))
	T.assertEqual(entry.dormant, nil)
	T.assertTrue(npc.__dsHordeHearWrapped,
		'les zombies de vague éveillés ont aussi leur audition branchée')
	local orderBefore = #order
	npc:onHearSound(500, 600, 900, 4, player, 0)
	-- Mode zombie : un éveillé entend le bruit du joueur dans sa zone (2500 px),
	-- la réception vanilla onHearSound s'exécute (avant : veto systématique).
	T.assertTrue(lastIndex(order, 'vanillaHear', orderBefore) ~= nil,
		'mode zombie : bruit entendu dans la zone (réception vanilla rétablie)')
	T.assertEqual(lastIndex(order, 'alert', orderBefore), nil)
	T.assertEqual(lastIndex(order, 'dest', orderBefore), nil,
		'le bruit ne remplace pas la destination du joueur')
	T.assertEqual(npc.destX, 0)
	T.assertEqual(npc.destY, 0)
end)

T.test('dormant : aucun chase initial, réveil unique puis chasse', function()
	local order = {}
	local player = makePlayer(0, 0)
	local npc = makeSpawnNpc(order)
	prepareSpawn(npc, order, player)
	controller.director.wave = 0 -- préparation : stats ramenées à la vague 1
	local entry = controller:spawnZombieAt('normal', 160, 240, { dormant = true })
	T.assertTrue(entry ~= nil)
	T.assertEqual(entry.wave, 1)
	T.assertEqual(entry.ambient, true)
	T.assertEqual(entry.dormant, true)
	T.assertEqual(npc.__dsDormant, true)
	T.assertFalse(controller.horde:isAwake(npc))
	T.assertEqual(lastIndex(order, 'dest'), nil)
	T.assertEqual(lastIndex(order, 'alert'), nil)

	T.assertTrue(controller:wakeZombie(entry, player, 'vue'))
	T.assertEqual(entry.dormant, false)
	T.assertEqual(npc.__dsDormant, false)
	T.assertTrue(controller.horde:isAwake(npc))
	T.assertEqual(lastIndex(order, 'alert') ~= nil, true)
	T.assertEqual(lastIndex(order, 'dest') ~= nil, true)
	local destAfterWake = countValue(order, 'dest')
	controller:updateHorde(0)
	T.assertEqual(countValue(order, 'dest'), destAfterWake,
		'le réveil et updateHorde partagent le cache : pas de double écriture')
	local alerts = 0
	for _, value in ipairs(order) do if value == 'alert' then alerts = alerts + 1 end end
	T.assertFalse(controller:wakeZombie(entry, player, 'vue'))
	npc:onHearSound(0, 0, 600, 2, player, 0)
	local alertsAfter = 0
	for _, value in ipairs(order) do if value == 'alert' then alertsAfter = alertsAfter + 1 end end
	T.assertEqual(alertsAfter, alerts, 'le second bruit ne réveille pas une seconde fois')
	-- Mode zombie : le tir est entendu (réception vanilla dans la zone 2500 px),
	-- sans second réveil ni détour de la chasse.
	T.assertTrue(lastIndex(order, 'vanillaHear') ~= nil,
		'mode zombie : le tir est entendu, sans second réveil')
end)

T.test('audition : erreur du callback sur un éveillé reste vetoée même sans horde', function()
	local order = {}
	local player = makePlayer(0, 0)
	local npc = makeSpawnNpc(order)
	prepareSpawn(npc, order, player)
	local entry = controller:spawnZombieAt('normal', 160, 240)
	T.assertTrue(entry ~= nil)
	npc.__dsHordeOnHeard = function() error('callback auditif cassé') end
	local before = #order
	npc:onHearSound(500, 600, 900, 4, player, 0)
	T.assertEqual(lastIndex(order, 'vanillaHear', before), nil)
	T.assertEqual(lastIndex(order, 'dest', before), nil)
	-- Même si la horde disparaît, la politique d'erreur ne repart pas fail-open.
	controller.horde = nil
	before = #order
	npc:onHearSound(500, 600, 900, 4, player, 0)
	T.assertEqual(lastIndex(order, 'vanillaHear', before), nil)
	T.assertEqual(lastIndex(order, 'dest', before), nil)
end)

T.test('audition : API onHearSound absente ne casse pas le startup du spawn', function()
	local order = {}
	local player = makePlayer(0, 0)
	local npc = makeSpawnNpc(order)
	npc.onHearSound = nil
	prepareSpawn(npc, order, player)
	local entry = controller:spawnZombieAt('normal', 160, 240)
	T.assertTrue(entry ~= nil)
	T.assertFalse(npc.__dsHordeHearWrapped == true)
	T.assertTrue(lastIndex(order, 'dest') ~= nil, 'la chasse directe reste initialisée')
end)

T.test('updateHorde : à trois au plus loin, chacun vise le joueur ; les endormis non', function()
	local player = makePlayer(120, 240)
	reset(player)
	local npcs = {
		makeCacheNpc(120, 340),    -- proches, mais deux seulement
		makeCacheNpc(20, 240),
		makeCacheNpc(5000, 0),     -- très lointain
	}
	for i, npc in ipairs(npcs) do
		controller.zombies[i] = { actor = npc, category = 'normal', wave = 1 }
		controller:registerHordeZombie(npc, 'normal', 0, 0, true)
	end
	local dormant = makeCacheNpc(10, 10)
	controller.zombies[4] = {
		actor = dormant, category = 'normal', wave = 1, dormant = true, group = 'statue',
	}
	controller:registerHordeZombie(dormant, 'normal', 10, 10, false)

	controller:updateHorde(0)
	for i, npc in ipairs(npcs) do
		T.assertEqual(npc.destCalls[1].gx, 7, 'cible X = joueur, zombie ' .. i)
		T.assertEqual(npc.destCalls[1].gy, 15, 'cible Y = joueur, zombie ' .. i)
	end
	player.x, player.y = -500, 800
	controller:updateHorde(0)
	for _, npc in ipairs(npcs) do
		T.assertEqual(#npc.destCalls, 2)
		T.assertEqual(npc.destCalls[2].gx, -32)
		T.assertEqual(npc.destCalls[2].gy, 50)
	end
	-- Un tir entendu par un éveillé ne change ni son état ni sa destination.
	for _, npc in ipairs(npcs) do
		T.assertFalse(controller.horde:hearStimulus(npc, -500, 800, 900, 10))
	end
	controller:updateHorde(0)
	for _, npc in ipairs(npcs) do T.assertEqual(#npc.destCalls, 2) end
	T.assertEqual(#dormant.destCalls, 0, 'un endormi ne reçoit aucune destination')
end)

T.test('updateHorde : 60 zombies, écritures plafonnées par frame et réparties', function()
	local player = makePlayer(0, 0)
	reset(player)
	local npcs = {}
	for i = 1, 60 do
		npcs[i] = makeCacheNpc(1000 + i * 20, 0)
		controller.zombies[i] = { actor = npcs[i], category = 'normal', wave = 1 }
		controller:registerHordeZombie(npcs[i], 'normal', 0, 0, true)
	end
	local function total()
		local n = 0
		for _, npc in ipairs(npcs) do n = n + #npc.destCalls end
		return n
	end
	local limit = config.horde.maxPathWritesPerFrame
	local before = 0
	for _ = 1, math.ceil(60 / limit) do
		controller:updateHorde(0)
		T.assertTrue(total() - before <= limit, 'plafond par frame')
		before = total()
	end
	for i, npc in ipairs(npcs) do
		T.assertEqual(#npc.destCalls, 1, 'zombie ' .. i .. ' servi une fois')
	end
end)

T.test('updateHorde : N frames même cellule = un appel, changement immédiat et getCenter canonique', function()
	local player = makePlayer(-500, -600) -- getPos dans une autre cellule
	player.centerX, player.centerY = 120, 240
	function player:getCenter() return self.centerX, self.centerY end
	reset(player)
	local npc = makeCacheNpc(0, 0)
	controller.zombies = { { actor = npc, category = 'normal', wave = 1 } }
	controller:registerHordeZombie(npc, 'normal', 0, 0, true)

	for _ = 1, 5 do controller:updateHorde(0) end
	T.assertEqual(#npc.destCalls, 1, 'cinq frames sans confirmation : une seule écriture')
	T.assertEqual(npc.destCalls[1].gx, 7)
	T.assertEqual(npc.destCalls[1].gy, 15)

	-- Seul getPos change : aucune nouvelle destination.
	player.x, player.y = 4000, 4000
	controller:updateHorde(0)
	T.assertEqual(#npc.destCalls, 1)
	-- getCenter bouge dans la MÊME cellule : toujours aucun appel.
	player.centerX, player.centerY = 121, 241
	controller:updateHorde(0)
	T.assertEqual(#npc.destCalls, 1)

	-- Confirmation moteur puis franchissement de cellule : appel immédiat.
	npc:confirmTarget()
	controller:updateHorde(0)
	T.assertEqual(#npc.destCalls, 1)
	T.assertTrue(npc.__dsDirectChase.targetConfirmed)
	player.centerX, player.centerY = 136, 240 -- cellule X 7 -> 8
	controller:updateHorde(0)
	T.assertEqual(#npc.destCalls, 2)
	T.assertEqual(npc.destCalls[2].gx, 8)
	T.assertEqual(npc.destCalls[2].gy, 15)
end)

T.test('updateHorde : targetPos=nil après confirmation force une seule réassertion', function()
	local player = makePlayer(320, 160)
	reset(player)
	local npc = makeCacheNpc(0, 0)
	controller.zombies = { { actor = npc, category = 'normal', wave = 1 } }
	controller:registerHordeZombie(npc, 'normal', 0, 0, true)

	controller:updateHorde(0)
	for _ = 1, 3 do controller:updateHorde(0) end
	T.assertEqual(#npc.destCalls, 1, 'targetPos nil avant confirmation : pas de spam')
	npc:confirmTarget()
	controller:updateHorde(0)
	T.assertEqual(#npc.destCalls, 1)
	T.assertTrue(npc.__dsDirectChase.targetConfirmed)

	-- Invalidation externe après confirmation, cellule joueur inchangée.
	npc.targetX, npc.targetY = nil, nil
	controller:updateHorde(0)
	T.assertEqual(#npc.destCalls, 2, 'une réassertion immédiate après invalidation')
	controller:updateHorde(0)
	T.assertEqual(#npc.destCalls, 2, 'pas de spam avant la nouvelle confirmation')
	npc:confirmTarget()
	controller:updateHorde(0)
	T.assertEqual(#npc.destCalls, 2)
	T.assertTrue(npc.__dsDirectChase.targetConfirmed)
end)

T.test('slow : sources différentes cumulent, même source refresh, expiration rend la vitesse', function()
	local player = makePlayer(0, 0)
	reset(player)
	local npc1 = { getCenter = function() return 100, 0 end }
	local npc2 = { getCenter = function() return 0, 100 end }
	controller.zombies = {
		{ actor = npc1, category = 'normal', wave = 1 },
		{ actor = npc2, category = 'normal', wave = 1 },
	}
	controller:registerHordeZombie(npc1, 'normal', 100, 0, true)
	controller:registerHordeZombie(npc2, 'normal', 0, 100, true)
	controller:ensureHorde()
	player:onHitMelee(npc1, 5, 'melee')
	player:onHitMelee(npc2, 5, 'melee')
	player:onHitMelee(npc1, 5, 'melee') -- refresh, pas une troisième pile
	controller:updateHorde(0)
	T.assertEqual(controller.horde:slowStackCount(10), 2)
	T.assertNear(controller.horde:getSlowMultiplier(10), 0.70, 0.00001)
	T.assertNear(player.slowdown, 0.70, 0.00001)
	T.assertEqual(player.damage, 15)
	controller.gameTime = 14 -- durée 3 s : les deux piles ont expiré
	controller:updateHorde(0)
	T.assertEqual(controller.horde:slowStackCount(14), 0)
	T.assertNear(player.slowdown, 1.0, 0.00001)
	T.assertTrue(player.moveSpeedCalls >= 2)
end)

T.test('horde : une image ne fabrique rien par zombie', function()
	local player = makePlayer(0, 0)
	reset(player)
	local grid = {}
	function grid:worldToGrid(x, y) return math.floor(x / 16), math.floor(y / 16) end
	local state = { id = 'goon_alert' }
	local function getState() return state end
	local function getCenter(npc) return npc.x, npc.y end
	local count = 60
	for i = 1, count do
		local npc = { x = 200 + i * 40, y = 0, grid = grid, health = 70,
			getState = getState, getCenter = getCenter, setDestPos = function() end }
		controller.zombies[i] = { actor = npc, category = 'normal', voiceTimer = 1e6 }
		controller:registerHordeZombie(npc, 'normal', npc.x, npc.y, true)
	end
	local z = controller.zombies[1]
	local function perZombie(run)
		for _ = 1, 20 do run() end
		collectgarbage()
		collectgarbage('stop')
		local before = collectgarbage('count')
		for _ = 1, 50 do run() end
		local used = collectgarbage('count') - before
		collectgarbage('restart')
		return used * 1024 / 50 / count
	end
	-- Une fermeture par zombie et par image pèse à elle seule une centaine
	-- d'octets : à 120 images/s, elle fait travailler le ramasse-miettes en continu.
	jit.off()
	local ok, err = pcall(function()
		for name, run in pairs({
			updateHorde = function() controller:updateHorde(1 / 120) end,
			updateZombieEffects = function() controller:updateZombieEffects(1 / 120) end,
			reassertDirectChase = function()
				for _ = 1, count do controller:reassertDirectChase(z, 0, 0) end
			end,
		}) do
			local bytes = perZombie(run)
			T.assertTrue(bytes < 60, string.format('%s : %.0f octets par zombie', name, bytes))
		end
	end)
	jit.on()
	controller.zombies = {}
	if not ok then error(err, 0) end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
