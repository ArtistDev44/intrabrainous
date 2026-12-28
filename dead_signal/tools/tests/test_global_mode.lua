-- DEAD SIGNAL — tests unitaires du mode global (logique pure, sans moteur)
-- Couvre : pickCategory (poids, determinisme, robustesse), candidatePoint
-- (bornes de distance, determinisme), planCrateAngles (nombre, repartition,
-- determinisme), ambushSize (bornes, entier, determinisme), stepSpawn
-- (plafond d'enemis vivants, intervalle, taille de lot, pas de position
-- joueur, determinisme complet).
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local gm = require('scripts/global_mode')
local config = require('scripts/config')

local WEIGHTS = { normal = 6, sprinter = 3, tank = 1 }

T.test('pickCategory : retourne toujours une categorie valide', function()
	local rng = T.makeRng(7)
	for i = 1, 200 do
		local c = gm.pickCategory(rng, WEIGHTS)
		T.assertTrue(c == 'normal' or c == 'sprinter' or c == 'tank',
			'categorie invalide: ' .. tostring(c))
	end
end)

T.test('pickCategory : deterministe pour une meme graine', function()
	local r1 = T.makeRng(99)
	local r2 = T.makeRng(99)
	for i = 1, 50 do
		T.assertEqual(gm.pickCategory(r1, WEIGHTS), gm.pickCategory(r2, WEIGHTS))
	end
end)

T.test('pickCategory : repartition approximativement ponderee', function()
	local rng = T.makeRng(1234)
	local counts = { normal = 0, sprinter = 0, tank = 0 }
	local n = 6000
	for i = 1, n do
		local c = gm.pickCategory(rng, WEIGHTS)
		counts[c] = counts[c] + 1
	end
	-- poids 6/3/1 sur 10 -> 60% / 30% / 10% (tolerance large)
	T.assertTrue(counts.normal > n * 0.50 and counts.normal < n * 0.70,
		'normal hors tolerance: ' .. counts.normal)
	T.assertTrue(counts.sprinter > n * 0.20 and counts.sprinter < n * 0.40,
		'sprinter hors tolerance: ' .. counts.sprinter)
	T.assertTrue(counts.tank > n * 0.04 and counts.tank < n * 0.16,
		'tank hors tolerance: ' .. counts.tank)
end)

T.test('pickCategory : poids invalides -> normal par defaut', function()
	local rng = T.makeRng(5)
	T.assertEqual(gm.pickCategory(rng, {}), 'normal')
	T.assertEqual(gm.pickCategory(rng, { normal = 0, sprinter = -1 }), 'normal')
	T.assertEqual(gm.pickCategory(rng, nil), 'normal')
	T.assertEqual(gm.pickCategory(rng, { normal = 'x' }), 'normal')
end)

T.test('pickCategory : un seul poids non nul est toujours choisi', function()
	local rng = T.makeRng(11)
	for i = 1, 20 do
		T.assertEqual(gm.pickCategory(rng, { normal = 0, sprinter = 0, tank = 5 }), 'tank')
	end
end)

T.test('candidatePoint : distance dans les bornes', function()
	local rng = T.makeRng(21)
	for i = 1, 200 do
		local c = gm.candidatePoint(rng, 500, 500, 600, 1400)
		local dx, dy = c.x - 500, c.y - 500
		local d = math.sqrt(dx * dx + dy * dy)
		T.assertTrue(d >= 599.99 and d <= 1400.01,
			'distance hors bornes: ' .. d)
	end
end)

T.test('candidatePoint : deterministe pour une meme graine', function()
	local r1 = T.makeRng(33)
	local r2 = T.makeRng(33)
	for i = 1, 20 do
		local a = gm.candidatePoint(r1, 0, 0, 600, 1400)
		local b = gm.candidatePoint(r2, 0, 0, 600, 1400)
		T.assertEqual(a.x, b.x)
		T.assertEqual(a.y, b.y)
	end
end)

T.test('planCrateAngles : nombre exact et angles distincts', function()
	local rng = T.makeRng(44)
	local angles = gm.planCrateAngles(rng, 3)
	T.assertEqual(#angles, 3)
	-- repartition : ecart angulaire minimal entre angles tries
	local sorted = { angles[1], angles[2], angles[3] }
	table.sort(sorted)
	local twoPi = 2 * math.pi
	local minGap = twoPi
	for i = 1, 3 do
		local a = sorted[i]
		local b = sorted[(i % 3) + 1] + (i == 3 and twoPi or 0)
		local gap = b - a
		if gap < minGap then minGap = gap end
	end
	T.assertTrue(minGap > 1.0, 'angles trop proches: gap=' .. minGap)
end)

T.test('planCrateAngles : count zero ou negatif -> liste vide', function()
	local rng = T.makeRng(45)
	T.assertEqual(#gm.planCrateAngles(rng, 0), 0)
	T.assertEqual(#gm.planCrateAngles(rng, -2), 0)
end)

T.test('planCrateAngles : deterministe', function()
	local r1 = T.makeRng(46)
	local r2 = T.makeRng(46)
	local a1 = gm.planCrateAngles(r1, 4)
	local a2 = gm.planCrateAngles(r2, 4)
	T.assertEqual(#a1, #a2)
	for i = 1, #a1 do T.assertEqual(a1[i], a2[i]) end
end)

T.test('ambushSize : entier dans les bornes', function()
	local rng = T.makeRng(55)
	local cfg = { ambushMin = 3, ambushMax = 6 }
	for i = 1, 200 do
		local n = gm.ambushSize(rng, cfg)
		T.assertEqual(n, math.floor(n))
		T.assertTrue(n >= 3 and n <= 6, 'ambushSize hors bornes: ' .. n)
	end
end)

T.test('ambushSize : min > max est corrige (pas de valeur negative)', function()
	local rng = T.makeRng(56)
	for i = 1, 20 do
		local n = gm.ambushSize(rng, { ambushMin = 5, ambushMax = 2 })
		T.assertEqual(n, 5)
	end
end)

T.test('ambushSize : deterministe', function()
	local r1 = T.makeRng(57)
	local r2 = T.makeRng(57)
	for i = 1, 20 do
		T.assertEqual(gm.ambushSize(r1, { ambushMin = 3, ambushMax = 6 }),
			gm.ambushSize(r2, { ambushMin = 3, ambushMax = 6 }))
	end
end)

T.test('stepSpawn : rien avant l intervalle ecoule', function()
	local rng = T.makeRng(66)
	local st = gm.new({ spawnInterval = 2.5, maxAlive = 14,
		spawnBatchMin = 1, spawnBatchMax = 2, minSpawnDist = 600,
		maxSpawnDist = 1400, weights = WEIGHTS }, rng)
	T.assertEqual(gm.stepSpawn(st, 1.0, 0, 100, 100), nil)
	T.assertEqual(gm.stepSpawn(st, 1.0, 0, 100, 100), nil)
	-- 2.0 s cumulees < 2.5 : toujours rien
	T.assertEqual(gm.stepSpawn(st, 0.4, 0, 100, 100), nil)
	-- 2.4 s cumulees... encore rien ; puis 0.2 -> declenche
	local reqs = gm.stepSpawn(st, 0.2, 0, 100, 100)
	T.assertTrue(reqs ~= nil, 'devrait declencher a 2.6 s cumulees')
end)

T.test('stepSpawn : plafond d enamis vivants respecte', function()
	local rng = T.makeRng(67)
	local st = gm.new({ spawnInterval = 1.0, maxAlive = 14,
		spawnBatchMin = 1, spawnBatchMax = 2, minSpawnDist = 600,
		maxSpawnDist = 1400, weights = WEIGHTS }, rng)
	-- au plafond : jamais de spawn, timer remis a zero
	T.assertEqual(gm.stepSpawn(st, 5.0, 14, 100, 100), nil)
	T.assertEqual(gm.stepSpawn(st, 5.0, 20, 100, 100), nil)
	-- une place libre : lot limite a la place restante
	st.spawnTimer = 1.0
	local reqs = gm.stepSpawn(st, 0.0, 13, 100, 100)
	T.assertTrue(reqs ~= nil and #reqs <= 1, 'lot doit etre limite a 1')
end)

T.test('stepSpawn : taille de lot dans les bornes', function()
	local rng = T.makeRng(68)
	local st = gm.new({ spawnInterval = 1.0, maxAlive = 14,
		spawnBatchMin = 2, spawnBatchMax = 4, minSpawnDist = 600,
		maxSpawnDist = 1400, weights = WEIGHTS }, rng)
	for i = 1, 50 do
		st.spawnTimer = 1.0
		local reqs = gm.stepSpawn(st, 0.0, 0, 100, 100)
		T.assertTrue(reqs ~= nil)
		T.assertTrue(#reqs >= 2 and #reqs <= 4, 'lot hors bornes: ' .. #reqs)
		for _, r in ipairs(reqs) do
			T.assertTrue(r.category == 'normal' or r.category == 'sprinter'
				or r.category == 'tank')
			T.assertTrue(type(r.cand.x) == 'number' and type(r.cand.y) == 'number')
		end
	end
end)

T.test('stepSpawn : sans position joueur, rien ne spawn', function()
	local rng = T.makeRng(69)
	local st = gm.new({ spawnInterval = 1.0, maxAlive = 14,
		spawnBatchMin = 1, spawnBatchMax = 2, minSpawnDist = 600,
		maxSpawnDist = 1400, weights = WEIGHTS }, rng)
	T.assertEqual(gm.stepSpawn(st, 10.0, 0, nil, nil), nil)
	T.assertEqual(gm.stepSpawn(st, 10.0, 0, 100, nil), nil)
end)

T.test('stepSpawn : determinisme complet (meme graine => meme sequence)', function()
	local function run()
		local rng = T.makeRng(777)
		local st = gm.new({ spawnInterval = 1.0, maxAlive = 14,
			spawnBatchMin = 1, spawnBatchMax = 2, minSpawnDist = 600,
			maxSpawnDist = 1400, weights = WEIGHTS }, rng)
		local out = {}
		for i = 1, 10 do
			local reqs = gm.stepSpawn(st, 1.0, 0, 100, 100)
			if reqs then
				for _, r in ipairs(reqs) do
					out[#out + 1] = r.category .. '@' .. math.floor(r.cand.x)
						.. ',' .. math.floor(r.cand.y)
				end
			end
		end
		return table.concat(out, '|')
	end
	T.assertEqual(run(), run())
end)

T.test('shouldConvert : seuls les ennemis (FIGHTER) par defaut', function()
	T.assertEqual(gm.shouldConvert({ FIGHTER = true }, {}), true)
	T.assertEqual(gm.shouldConvert({ FIGHTER = false }, {}), false)
	T.assertEqual(gm.shouldConvert({}, {}), false)
	T.assertEqual(gm.shouldConvert(nil, {}), false)
	-- flag herite de la classe (chaine __index) : present sur l'instance
	T.assertEqual(gm.shouldConvert({ FIGHTER = 1 }, {}), true)
end)

T.test('shouldConvert : convertCivilians=true convertit les civils, jamais les allies', function()
	local cfg = { convertCivilians = true }
	T.assertEqual(gm.shouldConvert({ FIGHTER = false }, cfg), true)
	T.assertEqual(gm.shouldConvert({}, cfg), true)
	T.assertEqual(gm.shouldConvert(nil, cfg), false)
	-- protection ABSOLUE des allies (bitmask intersectant PLAYER=1) :
	-- prime meme sur convertCivilians. Couverture detaillee dans
	-- test_global_convert.lua.
	T.assertEqual(gm.shouldConvert({ FIGHTER = true, relationshipBitmask = 1 }, cfg), false)
	T.assertEqual(gm.shouldConvert({ FIGHTER = false, relationshipBitmask = 1 }, cfg), false)
	T.assertEqual(gm.shouldConvert({ FIGHTER = true, relationshipBitmask = 2 }, cfg), true)
end)

T.test('config.global : coherence des valeurs', function()
	local g = config.global
	T.assertTrue(type(g) == 'table')
	T.assertTrue(g.maxAlive >= 1)
	T.assertTrue(g.spawnInterval > 0)
	T.assertTrue(g.minSpawnDist < g.maxSpawnDist)
	T.assertTrue(g.crates.minDist < g.crates.maxDist)
	T.assertTrue(g.crates.ambushMin <= g.crates.ambushMax)
	T.assertTrue(g.crates.count >= 0)
	T.assertEqual(type(g.bladeWeaponID), 'string')
	-- poids : au moins une categorie positive
	local total = 0
	for _, w in pairs(g.weights) do total = total + (w or 0) end
	T.assertTrue(total > 0)
end)

T.test('ambushSize : respecte les places restantes sous le plafond', function()
	local rng = T.makeRng(900)
	local cfg = { ambushMin = 3, ambushMax = 6 }
	T.assertEqual(gm.ambushSize(rng, cfg, 0), 0)
	T.assertEqual(gm.ambushSize(rng, cfg, -2), 0)
	for room = 1, 20 do
		local n = gm.ambushSize(rng, cfg, room)
		T.assertTrue(n >= 0 and n <= room, 'embuscade au-dessus des places: ' .. n .. '/' .. room)
		if room < 3 then
			T.assertEqual(n, room)
		else
			T.assertTrue(n >= 3 and n <= 6)
		end
	end
end)

local runtimeConfig = require('scripts/config')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local function newMockPickup()
	local obj = { _isValid = true, removeCalls = 0 }
	function obj:setPos() end
	function obj:assignID() end
	function obj:setAmmo() end
	function obj:onPlacedIntoMap() end
	function obj:remove()
		self.removeCalls = self.removeCalls + 1
		self._isValid = false
	end
	return obj
end

T.test('placeDeathDrop : plafond, ramassage et expiration liberent les slots', function()
	local cap = runtimeConfig.global.maxGroundDrops
	local state = gm.new(runtimeConfig.global, T.makeRng(901))
	local controller = { globalState = state }
	local created = 0
	_G.objects = {
		create = function()
			created = created + 1
			return newMockPickup()
		end,
	}
	local first
	for i = 1, cap do
		local obj = gm.placeDeathDrop(controller, i, i, '9x19MM', 3)
		T.assertTrue(obj ~= nil, 'drop refuse avant le plafond: ' .. i)
		if i == 1 then first = obj end
	end
	T.assertEqual(#state.groundDrops, cap)
	T.assertEqual(gm.placeDeathDrop(controller, 99, 99, '9x19MM', 3), nil)
	T.assertEqual(created, cap, 'un drop refuse ne doit pas etre cree')
	-- Ramassage reel : entity:remove() invalide l'objet et libere une place.
	first:remove()
	gm.pruneGroundDrops(state)
	T.assertEqual(#state.groundDrops, cap - 1)
	T.assertTrue(gm.placeDeathDrop(controller, 100, 100, '9x19MM', 3) ~= nil)
	T.assertEqual(#state.groundDrops, cap)
	-- Expiration des drops encore actifs.
	for _, entry in ipairs(state.groundDrops) do entry.timeLeft = 0.01 end
	gm.updateGroundDrops(controller, 0.02)
	T.assertEqual(#state.groundDrops, 0)
end)

T.test('placeDeathDrop : echec de creation sans consommation de slot', function()
	local state = gm.new(runtimeConfig.global, T.makeRng(902))
	local controller = { globalState = state }
	_G.objects = { create = function() error('mock create failed') end }
	T.assertEqual(gm.placeDeathDrop(controller, 0, 0, '9x19MM', 3), nil)
	T.assertEqual(#state.groundDrops, 0)
end)

T.test('placeCrates : aucune caisse fantome si ammo_pickup echoue', function()
	local state = gm.new(runtimeConfig.global, T.makeRng(903))
	local controller = {
		globalState = state,
		rng = T.makeRng(904),
		getPlayerPos = function() return 0, 0 end,
	}
	local originalFind = gm.findPFPoint
	gm.findPFPoint = function() return { x = 100, y = 100 } end
	_G.objects = { create = function() error('mock create failed') end }
	gm.placeCrates(controller)
	gm.findPFPoint = originalFind
	T.assertEqual(#state.crates, 0)
end)

T.test('findPFPoint : centre = bord indexToWorld - demi-tuile reelle', function()
	local oldGame = _G.game
	local seenIndex = nil
	local ftg = {
		-- Les champs ne doivent pas primer sur getTileSize().
		tileWidth = 32,
		tileHeight = 32,
		getTileSize = function() return 16, 20 end,
		indexToWorld = function(self, idx)
			seenIndex = idx
			return 32, 60 -- bords droit/bas de la cellule
		end,
	}
	local world = {
		clampCoordinates = function(self, x, y) return x, y end,
		getBestPFPoint = function() return 42 end,
		getFloorTileGrid = function() return ftg end,
	}
	_G.game = { worldObject = world, WORLD_TILE_WIDTH = 16, WORLD_TILE_HEIGHT = 16 }
	local pt = gm.findPFPoint(0, 0, 100, 100, 6)
	_G.game = oldGame
	T.assertTrue(pt ~= nil)
	T.assertEqual(seenIndex, 42)
	T.assertEqual(pt.x, 24, '32 - 16/2')
	T.assertEqual(pt.y, 50, '60 - 20/2')
end)

T.test('findPFPoint : repli documente sur les tuiles 16 px du jeu', function()
	local oldGame = _G.game
	local ftg = { indexToWorld = function() return 16, 16 end }
	local world = {
		getBestPFPoint = function() return 7 end,
		getFloorTileGrid = function() return ftg end,
	}
	_G.game = { worldObject = world, WORLD_TILE_WIDTH = 16, WORLD_TILE_HEIGHT = 16 }
	local pt = gm.findPFPoint(0, 0, 10, 10)
	_G.game = oldGame
	T.assertTrue(pt ~= nil)
	T.assertEqual(pt.x, 8)
	T.assertEqual(pt.y, 8)
end)

T.test('convertNPC : echec de removeWeapon sans transformation partielle', function()
	local statsCalled = false
	local voiceCalled = false
	local npc = {
		removeWeapon = function() error('mock removeWeapon failed') end,
	}
	local controller = {
		applyZombieStats = function() statsCalled = true end,
		applyZombieVoice = function() voiceCalled = true end,
	}
	T.assertFalse(gm.convertNPC(controller, npc, 'normal'))
	T.assertFalse(statsCalled, 'aucune stat ne doit etre appliquee apres un echec de desarmement')
	T.assertFalse(voiceCalled, 'aucune voix ne doit etre appliquee apres un echec de desarmement')
end)

T.test('convertNPC : echec non critique contenu et NPC desarme toujours trackable', function()
	local voiceCalled = false
	local npc = {
		weapon = {},
		removeWeapon = function(self) self.weapon = nil end,
		getState = function() return nil end,
		changeSuspicion = function() end,
		filterEnemies = function() end,
	}
	local controller = {
		applyZombieStats = function() error('mock stats failed') end,
		applyZombieVoice = function() voiceCalled = true end,
	}
	T.assertTrue(gm.convertNPC(controller, npc, 'normal'))
	T.assertEqual(npc.weapon, nil)
	T.assertTrue(voiceCalled, 'une etape en echec ne doit pas sauter les suivantes')
end)

T.test('start : un NPC fautif ou refuse n interrompt pas les conversions suivantes', function()
	local oldGame = _G.game
	local oldGetPlayer = _G.getPlayerActor
	local oldConvert = gm.convertNPC
	local oldAmbiance = gm.applyAmbiance
	local oldPlaceCrates = gm.placeCrates
	local hud = require('scripts/hud')
	local oldMessage = hud.message
	local log = require('scripts/log')
	local a = { id = 'a', FIGHTER = true }
	local b = { id = 'b', FIGHTER = true }
	local c = { id = 'c', FIGHTER = true }
	local d = { id = 'd', FIGHTER = true }
	local civilian = { id = 'civilian', FIGHTER = false }
	local player = { id = 'player' }
	_G.game = { worldObject = { getNPCs = function()
		return { a, b, c, d, civilian }
	end } }
	_G.getPlayerActor = function() return player end
	gm.convertNPC = function(controller, npc)
		if npc.id == 'b' then error('mock conversion failed') end
		return npc.id ~= 'c' -- c simule un echec de desarmement
	end
	gm.applyAmbiance = function() end
	gm.placeCrates = function() end
	hud.message = function() end
	log.clear()
	local controller = {
		rng = T.makeRng(905),
		rngState = 905,
		zombies = {},
		aiTracker = {},
		drops = {},
		dbg = function() end,
	}
	gm.start(controller, 'campaign_map')
	local logs = log.getBuffer()
	_G.game = oldGame
	_G.getPlayerActor = oldGetPlayer
	gm.convertNPC = oldConvert
	gm.applyAmbiance = oldAmbiance
	gm.placeCrates = oldPlaceCrates
	hud.message = oldMessage

	T.assertEqual(#controller.zombies, 2)
	T.assertEqual(controller.zombies[1].actor, a)
	T.assertEqual(controller.zombies[2].actor, d)
	T.assertTrue(string.find(logs, 'conversion NPC interrompue', 1, true) ~= nil,
		'erreur NPC non journalisee : ' .. logs)
	T.assertTrue(string.find(logs, 'echecs : 2', 1, true) ~= nil,
		'deux echecs attendus (erreur + desarmement refuse)')
end)

T.test('distanceInRange : bornes incluses et entrees invalides refusees', function()
	T.assertTrue(gm.distanceInRange(0, 0, 600, 0, 600, 1400))
	T.assertTrue(gm.distanceInRange(0, 0, 1400, 0, 600, 1400))
	T.assertFalse(gm.distanceInRange(0, 0, 599.99, 0, 600, 1400))
	T.assertFalse(gm.distanceInRange(0, 0, 1400.01, 0, 600, 1400))
	T.assertFalse(gm.distanceInRange(nil, 0, 600, 0, 600, 1400))
end)

T.test('spawnContinuous : distance verifiee apres PF et nouvel essai borne', function()
	local oldFind = gm.findPFPoint
	local oldMax = config.spawn.maxSpawnAttempts
	local points = { { x = 100, y = 0 }, { x = 600, y = 0 } }
	local findCalls = 0
	gm.findPFPoint = function()
		findCalls = findCalls + 1
		return points[findCalls]
	end
	config.spawn.maxSpawnAttempts = 3
	local state = gm.new(runtimeConfig.global, T.makeRng(906))
	local spawned = nil
	local controller = {
		globalState = state,
		spawnZombieAt = function(self, category, x, y)
			spawned = { category = category, x = x, y = y }
			return spawned
		end,
	}
	local entry = gm.spawnContinuous(controller,
		{ category = 'normal', cand = { x = 600, y = 0 } }, 0, 0)
	gm.findPFPoint = oldFind
	config.spawn.maxSpawnAttempts = oldMax
	T.assertTrue(entry ~= nil)
	T.assertEqual(findCalls, 2, 'le premier point PF trop proche doit etre refuse')
	T.assertEqual(spawned.x, 600)
	T.assertEqual(state.spawnFailures, 1, 'total de diagnostic cumulatif')
	T.assertEqual(state.spawnFailureStreak, 0, 'le succes retablit le backoff')
end)

T.test('spawnContinuous : maxDistance post-PF et plafond strict des essais', function()
	local oldFind = gm.findPFPoint
	local oldMax = config.spawn.maxSpawnAttempts
	local findCalls = 0
	local spawnCalls = 0
	gm.findPFPoint = function()
		findCalls = findCalls + 1
		return { x = 1500, y = 0 } -- candidat valide, point PF final trop loin
	end
	config.spawn.maxSpawnAttempts = 2
	local state = gm.new(runtimeConfig.global, T.makeRng(907))
	local controller = {
		globalState = state,
		spawnZombieAt = function() spawnCalls = spawnCalls + 1 end,
	}
	local entry = gm.spawnContinuous(controller,
		{ category = 'tank', cand = { x = 1400, y = 0 } }, 0, 0)
	gm.findPFPoint = oldFind
	config.spawn.maxSpawnAttempts = oldMax
	T.assertEqual(entry, nil)
	T.assertEqual(findCalls, 2, 'maxSpawnAttempts doit etre un plafond strict')
	T.assertEqual(spawnCalls, 0)
	T.assertEqual(state.spawnFailures, 2)
	T.assertEqual(state.spawnFailureStreak, 2)
end)

T.test('stepSpawn : backoff sur serie d echecs avec plafond et reset au succes', function()
	local cfg = {
		spawnInterval = 1.0,
		spawnBackoffPerFailure = 0.05,
		spawnBackoffCap = 4,
		maxAlive = 14,
		spawnBatchMin = 1,
		spawnBatchMax = 1,
		minSpawnDist = 600,
		maxSpawnDist = 1400,
		weights = WEIGHTS,
	}
	local state = gm.new(cfg, T.makeRng(908))
	state.spawnFailureStreak = 20 -- intervalle 1 + 20*0.05 = 2 s
	T.assertEqual(gm.stepSpawn(state, 1.99, 0, 0, 0), nil)
	T.assertTrue(gm.stepSpawn(state, 0.01, 0, 0, 0) ~= nil)

	local capped = gm.new(cfg, T.makeRng(909))
	capped.spawnFailureStreak = 1000 -- plafond x4, donc 4 s
	T.assertEqual(gm.stepSpawn(capped, 3.99, 0, 0, 0), nil)
	T.assertTrue(gm.stepSpawn(capped, 0.01, 0, 0, 0) ~= nil)
end)

T.test('updateGroundDrops : remove en echec sans retry par frame ni slot fantome', function()
	local state = gm.new(runtimeConfig.global, T.makeRng(910))
	local obj = {
		_isValid = true,
		removeCalls = 0,
		remove = function(self)
			self.removeCalls = self.removeCalls + 1
			error('mock remove failed')
		end,
	}
	state.groundDrops = { { obj = obj, timeLeft = 0 } }
	local controller = { globalState = state }
	gm.updateGroundDrops(controller, 1)
	gm.updateGroundDrops(controller, 1)
	gm.updateGroundDrops(controller, 1)
	T.assertEqual(obj.removeCalls, 1, 'une seule tentative de suppression')
	T.assertEqual(#state.groundDrops, 1, 'objet potentiellement visible encore compte')
	T.assertTrue(state.groundDrops[1].removeFailed)
	-- Si le jeu finit par invalider l'objet, le slot est bien liberé.
	obj._isValid = false
	gm.pruneGroundDrops(state)
	T.assertEqual(#state.groundDrops, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
