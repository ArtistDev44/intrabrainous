-- DEAD SIGNAL — répartition en tiers, repérage du joueur, délai sans kill et
-- cracheurs dans la composition des vagues.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local controller = require('scripts/controller')
local config = require('scripts/config')
local global_mode = require('scripts/global_mode')
local wd = require('scripts/wave_director')

local cfg = config.waves
local STATE = wd.STATE

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(key, fallback) return fallback end
_G.noise = { GUNFIRE_NOISES = { [2] = true, [13] = true } }
_G.world = { BITMASK_WORLD = 'murs' }
config.debug = false

local player, walls, rays

--- Faux zombie : regard en radians, murs décrits par walls[npc].
local function makeNpc(x, y, angle)
	local npc = { x = x, y = y, angle = angle or 0, health = 100, alerts = 0 }
	local state = { id = 'goon_idle' }
	function state:goToAlert()
		self.id = 'goon_alert'
		npc.alerts = npc.alerts + 1
		return true
	end
	npc.grid = { worldToGrid = function(_, wx, wy) return math.ceil(wx / 16), math.ceil(wy / 16) end }
	function npc:getState() return state end
	function npc:getCenter() return self.x, self.y end
	function npc:getViewAngleRad() return self.angle end
	function npc:setFOV(fov, poorFov) self.fovSet = { fov, poorFov } end
	function npc:setDestPos(gx, gy) self.destX, self.destY = gx, gy end
	function npc:isDead() return self.dead == true end
	function npc:onHearSound() self.vanillaHeard = true end
	function npc:runVerifiedRaycast(_, _, _, _, target, mask)
		rays = rays + 1
		T.assertEqual(target, player)
		T.assertEqual(mask, 'murs', 'les autres zombies ne cachent pas le joueur')
		return not walls[self]
	end
	return npc
end

local function reset()
	player = { x = 0, y = 0 }
	function player:getCenter() return self.x, self.y end
	function player:getPos() return self.x, self.y end
	walls, rays = {}, 0
	_G.getPlayerActor = function() return player end
	_G.game = nil
	controller.zombies = {}
	controller.horde = nil
	controller.hordeSeq = 0
	controller.hordeSlowApplied = 1
	controller.gameTime = 0
	controller.mode = 'quarantine'
	controller.rng = T.makeRng(5)
	controller.director = wd.new(cfg, T.makeRng(5))
	controller.director:start()
	controller.sleeperQueue, controller.reachable = {}, nil
	controller.surround, controller.surroundTimer = nil, 0
	controller.chaseCursor, controller.sightCursor = 0, 0
	controller.lurkerNext, controller.lurkerLeft = 0, 0
	controller.spawnPoints = {}
end

local function add(x, y, group, angle, category)
	local npc = makeNpc(x, y, angle)
	local z = {
		actor = npc, category = category or 'normal', wave = controller.director.wave,
		group = group, dormant = group ~= nil or nil, ambient = group ~= nil or nil,
	}
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, z.category, x, y, group == nil)
	return z, npc
end

local function frames(n)
	for _ = 1, n do
		controller.gameTime = controller.gameTime + 0.05
		controller:updateHorde(0.05)
	end
end

local function count(list, category)
	local n = 0
	for _, c in ipairs(list) do if c == category then n = n + 1 end end
	return n
end

-- ---------------------------------------------------------------------------
-- Répartition (split brut du directeur, en tiers — le ratio 1/7 des statues
-- est appliqué ensuite par controller:planSleepers, voir le test dédié)
-- ---------------------------------------------------------------------------
T.test('vague 1 : split du directeur en tiers (19 zombies : 7+6+6), rééquilibré ensuite', function()
	local d = wd.new(cfg, T.makeRng(1))
	d:start()
	local ev = d:update(0, 4)[1]
	T.assertEqual(ev.type, 'sleepers')
	T.assertEqual(ev.wave, 1)
	T.assertEqual(#ev.lurkers, 6)
	T.assertEqual(#ev.statues, 6)
	T.assertEqual(#d.plan.queue, 7)
end)

T.test('vagues 1 à 100 : aucun ennemi perdu, reste à la vague, plafond respecté', function()
	for wave = 1, 100 do
		local comp = wd.composeWave(cfg, wave, T.makeRng(wave))
		local arriving, lurkers, statues = wd.splitWave(cfg, comp)
		T.assertEqual(#arriving + #lurkers + #statues, #comp, 'total vague ' .. wave)
		T.assertEqual(#lurkers, #statues, 'groupes égaux vague ' .. wave)
		T.assertTrue(#arriving >= #lurkers, 'reste à la vague ' .. wave)
		T.assertTrue(#lurkers <= cfg.maxAliveCap / 3, 'plafond vague ' .. wave)
		for _, category in ipairs(wd.CATEGORIES) do
			T.assertEqual(count(arriving, category) + count(lurkers, category)
				+ count(statues, category), count(comp, category))
			if count(comp, category) > 0 then
				T.assertTrue(count(arriving, category) >= 1,
					category .. ' présent dans la vague ' .. wave)
			end
		end
	end
end)

T.test('cracheurs : au moins un dès la vague 1, part plafonnée', function()
	for wave = 1, 100 do
		local n = count(wd.composeWave(cfg, wave, T.makeRng(wave)), 'spitter')
		T.assertTrue(n >= 1, 'vague ' .. wave)
		T.assertTrue(n <= cfg.spitterCountCap, 'plafond vague ' .. wave)
		T.assertTrue(n <= math.max(1, wd.budgetForWave(cfg, wave) * cfg.spitterShare))
	end
	T.assertEqual(count(wd.composeWave(cfg, 2, T.makeRng(2)), 'spitter'), 2, '12 % de 24')
end)

-- ---------------------------------------------------------------------------
-- Ratio « 1 statue sur 7 de tous les zombies » (controller:planSleepers)
-- ---------------------------------------------------------------------------
T.test('ratio 1/7 : une statue sur sept de TOUTE la composition, le reste à la vague', function()
	-- Valeurs verrouillées : mode zombie, découpage par mode comme pour l'ouïe.
	T.assertEqual(cfg.statueShare, 1 / 7, 'statueShare = 1/7')
	T.assertEqual(config.horde.sightFov, 360, 'mode zombie : vision 360°')
	T.assertEqual(config.horde.sightFovOther, 120, 'autres modes : cône historique')
	for wave = 1, 20 do
		reset()
		local d = controller.director
		d.wave = wave - 1
		local ev = d:prepareWave()
		local total = #ev.lurkers + #ev.statues + #d.plan.queue
		local lurkersBefore = #ev.lurkers
		local statuesBefore, queueBefore = #ev.statues, #d.plan.queue
		controller:planSleepers(ev)
		-- Le total est conservé : les statues en trop rejoignent la vague.
		T.assertEqual(#ev.lurkers + #ev.statues + #d.plan.queue, total,
			'total conservé vague ' .. wave)
		T.assertEqual(#ev.lurkers, lurkersBefore, 'rôdeurs inchangés vague ' .. wave)
		-- Cible : floor(total/7), bornée par la même part du plafond maxAliveCap.
		local target = math.min(math.floor(total * cfg.statueShare + 1e-6),
			math.floor(cfg.maxAliveCap * cfg.statueShare + 1e-6))
		T.assertEqual(#ev.statues, math.min(statuesBefore, target),
			'statues = cible 1/7 vague ' .. wave)
		T.assertEqual(#d.plan.queue - queueBefore, statuesBefore - #ev.statues,
			'les statues en trop rejoignent la vague ' .. wave)
	end
end)

T.test('vague suivante : chaque groupe est complété, pas doublé', function()
	reset()
	for i = 1, 9 do add(1000 + i * 50, 0, 'lurker') end
	for i = 1, 13 do add(1000 + i * 50, 900, 'statue') end
	controller:planSleepers({ wave = 2,
		lurkers = { 'normal', 'normal', 'normal', 'normal', 'normal', 'normal', 'normal',
			'normal', 'normal', 'normal', 'normal', 'normal', 'normal' },
		statues = { 'normal', 'normal', 'normal', 'normal', 'normal', 'normal', 'normal',
			'normal', 'normal', 'normal', 'normal', 'normal', 'normal' } })
	T.assertEqual(#controller.sleeperQueue, 4)
	for _, item in ipairs(controller.sleeperQueue) do
		T.assertEqual(item.group, 'lurker')
		T.assertEqual(item.wave, 2)
	end
end)

-- ---------------------------------------------------------------------------
-- Placement
-- ---------------------------------------------------------------------------
local function withPlacement(points, fn)
	local oldPoints, oldSpawn = global_mode.reachablePoints, controller.spawnZombieAt
	local calls = { scans = 0 }
	global_mode.reachablePoints = function()
		calls.scans = calls.scans + 1
		return points
	end
	controller.spawnZombieAt = function(self, category, x, y, opts)
		calls[#calls + 1] = { category = category, x = x, y = y, opts = opts }
		local z = add(x, y, opts.group)
		return z
	end
	local ok, err = pcall(fn, calls)
	global_mode.reachablePoints, controller.spawnZombieAt = oldPoints, oldSpawn
	if not ok then error(err, 0) end
end

local function gridPoints()
	local points = {}
	for x = -1100, 1100, 40 do
		for y = -1100, 1100, 40 do points[#points + 1] = { x = x, y = y } end
	end
	return points
end

T.test('placement : un par frame, loin, hors de vue, jamais empilés', function()
	reset()
	-- Le joueur voit toute la moitié haute de la map (y < 0).
	function player:runGenericRaycastNoObject(_, _, _, y2)
		return { fixture = y2 >= 0 and {} or nil }
	end
	withPlacement(gridPoints(), function(calls)
		controller:planSleepers(controller.director:update(0, 4)[1])
		-- Ratio 1/7 appliqué par planSleepers : vague 1 (19 zombies) -> 6+2.
		T.assertEqual(#controller.sleeperQueue, 8)
		local before = 0
		while #controller.sleeperQueue > 0 do
			controller:updateSleeperPlacement()
			T.assertTrue(#calls - before <= 1, 'un placement par frame au plus')
			before = #calls
		end
		T.assertEqual(calls.scans, 1, 'une seule lecture de la grille')
		T.assertEqual(#calls, 8)
		local groups = { lurker = 0, statue = 0 }
		for i, a in ipairs(calls) do
			groups[a.opts.group] = (groups[a.opts.group] or 0) + 1
			T.assertTrue(a.y >= 0, 'hors de vue du joueur')
			T.assertTrue(a.x ^ 2 + a.y ^ 2 >= config.horde.sleeperMinDistance ^ 2)
			T.assertTrue(a.opts.dormant and a.opts.wave == 1 and a.opts.angle ~= nil)
			for j = i + 1, #calls do
				local b = calls[j]
				T.assertTrue((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 >= config.horde.sleeperSpacing ^ 2)
			end
		end
		T.assertEqual(groups.lurker, 6, 'rôdeurs : part sleeperShare inchangée')
		T.assertEqual(groups.statue, 2, 'statues : floor(19/7) = 2 (ratio 1/7)')
	end)
end)

T.test('placement impossible ou trop tardif : ennemis rendus à la vague', function()
	reset()
	withPlacement({ { x = 50, y = 0 } }, function(calls) -- seul point : trop proche
		controller:planSleepers(controller.director:update(0, 4)[1])
		for _ = 1, 12 * config.horde.sleeperRetries do controller:updateSleeperPlacement() end
		T.assertEqual(#calls, 0)
		T.assertEqual(#controller.sleeperQueue, 0)
		-- Total conservé : 7 arrivants + 4 statues rééquilibrées + 8 endormis.
		T.assertEqual(#controller.director.plan.queue, 19)
	end)
	reset()
	withPlacement(gridPoints(), function()
		controller:planSleepers(controller.director:update(0, 4)[1])
		for _ = 1, 10 do controller:updateSleeperPlacement() end
		controller.director:beginWave()
		controller:updateSleeperPlacement()
		T.assertEqual(#controller.sleeperQueue, 0)
		-- 7 arrivants + 4 statues en trop rendues à la vague par le ratio 1/7.
		T.assertEqual(#controller.director.queue, 11)
	end)
end)

T.test('emplacements accessibles : une pièce close et les portes sont exclues', function()
	reset()
	local width, height = 24, 14
	local stride = width + 1
	local states = {}
	for gy = 1, height do
		for gx = 1, width do
			local border = gx == 1 or gy == 1 or gx == width or gy == height
			local state = border and 2 or 0
			if gx == 10 then state = gy == 6 and 3 or 2 end    -- mur avec une porte
			if gx == 17 then state = 2 end                      -- mur plein
			states[gy * stride + gx] = tostring(state)
		end
	end
	local grid = {}
	function grid:getSize() return width, height end
	function grid:getTileSize() return 16, 16 end
	function grid:getTileIndex(gx, gy) return gy * stride + gx end
	function grid:worldToGrid(x, y) return math.ceil(x / 16), math.ceil(y / 16) end
	function grid:worldToIndex(x, y) return self:getTileIndex(self:worldToGrid(x, y)) end
	_G.game = { worldObject = {
		getPathfindingGrid = function() return states end,
		getFloorTileGrid = function() return grid end,
	} }
	local points = global_mode.reachablePoints(5 * 16 - 8, 6 * 16 - 8)
	local beyondDoor = false
	for _, p in ipairs(points) do
		local gx, gy = grid:worldToGrid(p.x, p.y)
		T.assertTrue(gx < 17, 'pièce close exclue')
		T.assertTrue(states[gy * stride + gx] == '0')
		T.assertTrue(math.abs(gx - 10) > 1, 'ni dans la porte, ni collé au mur')
		if gx > 10 then beyondDoor = true end
	end
	T.assertTrue(beyondDoor, 'la pièce derrière la porte est accessible')
	T.assertTrue(global_mode.isWalkable(5 * 16 - 8, 6 * 16 - 8))
	T.assertFalse(global_mode.isWalkable(17 * 16 - 8, 6 * 16 - 8))
end)

-- ---------------------------------------------------------------------------
-- Repérage
-- ---------------------------------------------------------------------------
T.test('joueur en vue : les rôdeurs foncent par 2 à 4, les plus proches d abord', function()
	reset()
	add(300, 0)
	local lurkers = {}
	for i = 1, 10 do lurkers[i] = add(400 + 200 * (11 - i), 500, 'lurker') end
	local statue = add(1800, 0, 'statue')
	local function awake()
		local n = 0
		for _, z in ipairs(lurkers) do if not z.dormant then n = n + 1 end end
		return n
	end
	frames(1)
	local first = awake()
	T.assertTrue(first >= 2 and first <= 4, 'premier groupe de ' .. first)
	for i, z in ipairs(lurkers) do
		T.assertEqual(not z.dormant, i > 10 - first, 'les plus proches d abord')
		if not z.dormant then
			T.assertEqual(z.actor.alerts, 1)
			T.assertTrue(z.actor.destX ~= nil, 'il court vers le joueur')
		end
	end
	local pause = wd.groupIntervalForWave(cfg, 1)
	frames(math.floor(pause / 0.05) - 5)
	T.assertEqual(awake(), first, 'rien pendant la pause')
	frames(15)
	local second = awake() - first
	T.assertTrue(second >= 2 and second <= 4, 'deuxième groupe de ' .. second)
	frames(math.floor(4 * pause / 0.05))
	T.assertEqual(awake(), 10, 'tous finissent par venir')
	T.assertEqual(statue.dormant, true)
end)

T.test('joueur caché après le premier groupe : les autres rôdeurs restent', function()
	reset()
	local _, witness = add(300, 0)
	for i = 1, 8 do add(2000 + 100 * i, 500, 'lurker') end
	frames(1)
	for _, z in ipairs(controller.zombies) do walls[z.actor] = true end
	T.assertEqual(walls[witness], true)
	frames(600)
	local asleep = 0
	for _, z in ipairs(controller.zombies) do if z.dormant then asleep = asleep + 1 end end
	T.assertTrue(asleep >= 4)
end)

T.test('mur ou distance : le joueur n est pas repéré, les rôdeurs attendent', function()
	reset()
	local _, near = add(300, 0)
	walls[near] = true
	add(config.horde.sightRange + 50, 0)
	local lurker = add(2000, 0, 'lurker')
	frames(40)
	T.assertEqual(lurker.dormant, true)
	T.assertEqual(lurker.actor.destX, nil)
	walls[near] = nil
	frames(10)
	T.assertEqual(lurker.dormant, false)
end)

T.test('statue : ne bouge que si elle voit elle-même le joueur (vision 360°)', function()
	reset()
	-- Mode zombie, vision 360° : une statue voit le joueur dans TOUTES les
	-- directions, y compris dans son dos, dès qu'il est à portée et à découvert.
	local back = add(200, 0, 'statue', 0)          -- regarde à l'opposé du joueur
	frames(2)
	T.assertEqual(back.dormant, false, '360° : le dos ne protège plus')
	-- Derrière un mur, elle ne voit pas et reste immobile.
	reset()
	local hidden, hiddenNpc = add(0, 200, 'statue', -math.pi / 2)
	walls[hiddenNpc] = true
	frames(40)
	T.assertEqual(hidden.dormant, true, 'un mur bloque la vue, même à 360°')
	-- Hors de portée, elle reste immobile.
	reset()
	local far = add(config.horde.sightRange + 50, 0, 'statue', 0)
	frames(40)
	T.assertEqual(far.dormant, true, 'au-delà de sightRange, pas de vue')
	-- Joueur repéré par un TÉMOIN : les rôdeurs foncent, mais les statues qui
	-- ne voient pas le joueur ELLES-MÊMES restent immobiles (mur ou distance).
	reset()
	add(300, 0)                                    -- témoin éveillé, voit le joueur
	local statueWall, statueWallNpc = add(200, 0, 'statue', 0)
	walls[statueWallNpc] = true                     -- elle ne voit pas : mur
	local statueFar = add(2000, 0, 'statue', 0)     -- hors de portée
	local lurker = add(2000, 100, 'lurker')
	frames(2)
	T.assertEqual(lurker.dormant, false, 'le joueur est repéré : les rôdeurs foncent')
	T.assertEqual(statueWall.dormant, true, 'statue sans vue directe : immobile')
	T.assertEqual(statueFar.dormant, true, 'statue hors de portée : immobile')
	frames(40)
	T.assertEqual(statueWall.dormant, true, 'même détectée par un autre, elle ne bouge pas')
	T.assertEqual(statueFar.dormant, true, 'idem hors de portée')
end)

T.test('statue : réveillée presque au contact ou par une blessure (hors vue)', function()
	reset()
	local touched = add(30, 0, 'statue', 0)
	frames(1)
	T.assertEqual(touched.dormant, false)
	reset()
	local hurt, npc = add(900, 0, 'statue', 0)
	frames(2)
	T.assertEqual(hurt.dormant, true)
	npc.health = 80
	frames(1)
	T.assertEqual(hurt.dormant, false)
end)

T.test('vision 360° : découpage par mode — dos exposé en zombie, cône 120° ailleurs', function()
	-- En mode zombie, une statue dos au joueur, à portée et à découvert, voit.
	reset()
	local back = add(200, 0, 'statue', 0) -- regarde à l'opposé du joueur
	frames(2)
	T.assertEqual(back.dormant, false, 'mode zombie : vision 360° (sightFov)')
	-- Hors mode zombie (ANTIDOTE, SOURDINE, Fuite, cartes globales), le cône
	-- historique sightFovOther (120°) s'applique : dos tourné, elle ne voit pas.
	reset()
	controller.mode = 'global'
	local backOther = add(200, 0, 'statue', 0)
	frames(40)
	T.assertEqual(backOther.dormant, true, 'hors mode zombie : cône 120° conservé')
	-- Face au joueur, elle voit dans les deux modes.
	reset()
	controller.mode = 'global'
	local facing = add(-200, 0, 'statue', 0) -- regarde vers le joueur
	frames(2)
	T.assertEqual(facing.dormant, false, 'hors mode zombie : dans le cône, elle voit')
end)

T.test('aux aguets : setFOV(360,360) en mode zombie, cône vanilla conservé ailleurs', function()
	reset()
	local lurker, npc = add(500, 0, 'lurker', 0)
	npc:onHearSound(0, 0, 900, 2, player, 0) -- tir du joueur dans sa zone
	T.assertEqual(lurker.senses, true, 'aux aguets')
	T.assertEqual(npc.fovSet and npc.fovSet[1], 360, 'mode zombie : FOV vanilla élargi à 360°')
	T.assertEqual(npc.fovSet and npc.fovSet[2], 360, 'FOV pauvre élargi aussi')
	-- Hors mode zombie : aucun appel à setFOV, le cône vanilla du goon (160°)
	-- reste tel quel.
	reset()
	controller.mode = 'global'
	local lurker2, npc2 = add(500, 0, 'lurker', 0)
	npc2:onHearSound(0, 0, 900, 2, player, 0)
	T.assertEqual(lurker2.senses, true, 'aux aguets aussi hors mode zombie')
	T.assertEqual(npc2.fovSet, nil, 'hors mode zombie : pas de setFOV')
end)

T.test('tir du joueur : les rôdeurs de la zone vont fouiller, sans savoir où il est', function()
	reset()
	local close, closeNpc = add(500, 0, 'lurker', 0)
	local far, farNpc = add(config.horde.hearZone + 50, 0, 'lurker', 0)
	local statue, statueNpc = add(450, 0, 'statue', 0)
	closeNpc:onHearSound(0, 0, 900, 1, player, 0)  -- pas
	closeNpc:onHearSound(0, 0, 900, 4, player, 0)  -- mêlée
	T.assertEqual(close.dormant, true, 'seuls les tirs comptent')
	statueNpc:onHearSound(0, 0, 900, 2, player, 0)
	T.assertEqual(statue.dormant, true, 'une statue est sourde')
	farNpc:onHearSound(0, 0, 900, 2, player, 0)
	T.assertEqual(far.dormant, true, 'tir hors de sa zone')
	T.assertEqual(statueNpc.vanillaHeard or farNpc.vanillaHeard, nil)
	closeNpc:onHearSound(0, 0, 900, 13, player, 0) -- tir avec silencieux
	T.assertEqual(close.dormant, nil)
	T.assertEqual(close.senses, true, 'aux aguets, pas en chasse')
	T.assertEqual(closeNpc.vanillaHeard, nil, 'sans le délai du jeu')
	T.assertEqual(close.probe.x, 0, 'il va au bruit, tout de suite')
	local awake, sleeping = controller:livingCounts()
	T.assertEqual(awake, 0)
	T.assertEqual(sleeping, 3, 'il ne compte pas encore parmi les vivants de la vague')
end)

T.test('un tir n attire pas plus de 4 rôdeurs à la fois', function()
	reset()
	for i = 1, 12 do
		local _, npc = add(300 + 20 * i, 0, 'lurker', 0)
		npc:onHearSound(0, 0, 900, 2, player, 0)
	end
	local moved = 0
	for _, z in ipairs(controller.zombies) do if z.senses then moved = moved + 1 end end
	T.assertTrue(moved >= 2 and moved <= 4, tostring(moved))
end)

T.test('ouïe mode zombie : zone 2500 px ; en chasse, aucun bruit ne le détourne', function()
	reset()
	-- Valeurs verrouillées : mode zombie aligné sur le bruit du P320 vanilla
	-- (noiseRadius 2500), autres modes sur le comportement historique (700 px).
	T.assertEqual(config.horde.hearZone, 2500, 'mode zombie : bruit du P320 vanilla')
	T.assertEqual(config.horde.hearZoneOther, 700, 'autres modes : inchangé')
	-- Déjà en chasse, il court vers le joueur : le jeu l'enverrait là d'où le coup est parti.
	local awake, awakeNpc = add(2000, 0, nil, 0)
	awakeNpc:onHearSound(0, 0, 2500, 2, player, 0)
	T.assertEqual(awakeNpc.vanillaHeard, nil)
	-- Aux aguets : un tir à 2000 px l'attire, au-delà de la zone il l'ignore.
	local near, nearNpc = add(2000, 0, 'lurker', 0)
	nearNpc:onHearSound(0, 0, 2500, 2, player, 0)
	T.assertEqual(near.probe and near.probe.x, 0)
	local far, farNpc = add(config.horde.hearZone + 50, 0, 'lurker', 0)
	farNpc:onHearSound(0, 0, 2500, 2, player, 0)
	T.assertEqual(far.probe, nil, 'au-delà de hearZone, toujours ignoré')
end)

T.test('ouïe mode zombie : les bruits des autres zombies sont entendus aux aguets', function()
	reset()
	local listener, listenerNpc = add(500, 0, 'lurker', 0)
	listenerNpc:onHearSound(0, 0, 900, 13, player, 0) -- tir : il passe aux aguets
	T.assertEqual(listener.senses, true)
	listenerNpc.vanillaHeard = nil
	local other, otherNpc = add(900, 0, nil, 0)
	otherNpc.__dsSetStateWrapped = true -- marqueur « zombie du mod » (glueSimplify)
	listenerNpc:onHearSound(700, 0, 400, 4, otherNpc, 0) -- mêlée d'un autre zombie
	T.assertEqual(listener.probe.x, 700, 'bruit de zombie entendu en mode zombie')
end)

T.test('ouïe hors mode zombie : zone 700 px et vetos conservés (ANTIDOTE/SOURDINE)', function()
	reset()
	controller.mode = 'global' -- ANTIDOTE, SOURDINE, Fuite, cartes globales
	-- Un éveillé n'entend rien (veto historique), même à 500 px.
	local awake, awakeNpc = add(500, 0, nil, 0)
	awakeNpc:onHearSound(0, 0, 2500, 2, player, 0)
	T.assertEqual(awakeNpc.vanillaHeard, nil, 'hors mode zombie, un éveillé veto tout bruit')
	-- Un aux aguets n'entend pas les bruits des autres zombies (veto historique).
	local listener, listenerNpc = add(500, 0, 'lurker', 0)
	listenerNpc:onHearSound(0, 0, 900, 13, player, 0)
	T.assertEqual(listener.senses, true)
	listenerNpc.vanillaHeard = nil
	local other, otherNpc = add(900, 0, nil, 0)
	otherNpc.__dsSetStateWrapped = true
	listenerNpc:onHearSound(700, 0, 400, 4, otherNpc, 0)
	T.assertEqual(listenerNpc.vanillaHeard, nil, 'bruit de zombie toujours vetoé hors mode zombie')
	-- Et la zone reste 700 px : un tir à 800 px est ignoré.
	local far, farNpc = add(800, 0, 'lurker', 0)
	farNpc:onHearSound(0, 0, 2500, 2, player, 0)
	T.assertEqual(far.dormant, true, 'hors mode zombie, la zone reste hearZoneOther (700 px)')
end)

T.test('lancers de rayon : budget adaptatif borné, chaque zombie servi à son tour', function()
	reset()
	-- 40 statues à portée, toutes DOS au joueur (à 360° le cône ne filtre
	-- plus) et derrière un mur : chaque rayon échoue, personne ne se réveille.
	local seen = {}
	for i = 1, 40 do
		local _, npc = add(200, i, 'statue', 0)
		walls[npc] = true
		local cast = npc.runVerifiedRaycast
		npc.runVerifiedRaycast = function(...)
			seen[npc] = true
			return cast(...)
		end
	end
	local base = config.horde.sightChecksPerFrame
	local cap = config.horde.sightChecksMaxPerFrame
	local firstUsed, frames_ = nil, 0
	while frames_ < 40 do
		frames_ = frames_ + 1
		local before = rays
		controller:updateSight(0, 0)
		local used = rays - before
		T.assertTrue(used <= cap, 'plafond dur par frame respecté (frame ' .. frames_ .. ')')
		if not firstUsed then firstUsed = used end
		local served = 0
		for _ in pairs(seen) do served = served + 1 end
		if served >= 40 then break end
	end
	-- Budget adaptatif : max(base, min(dus, cap)) — avec 40 dus, on dépasse le
	-- budget de base sans jamais franchir le plafond dur, et tous sont servis
	-- à tour de rôle plus vite qu'avec le seul budget de base.
	T.assertTrue(firstUsed > base, 'budget adaptatif au-delà de la base quand 40 sont dus')
	local served = 0
	for _ in pairs(seen) do served = served + 1 end
	T.assertEqual(served, 40, 'tous servis à tour de rôle')
	T.assertTrue(frames_ <= math.ceil(40 / base), 'service accéléré par le budget adaptatif')
	-- Peu de dus : le budget de base suffit, tout est servi dans la même frame.
	reset()
	local few = {}
	for i = 1, 3 do
		local _, npc = add(200, i, 'statue', 0)
		walls[npc] = true
		local cast = npc.runVerifiedRaycast
		npc.runVerifiedRaycast = function(...)
			few[npc] = true
			return cast(...)
		end
	end
	controller:updateSight(0, 0)
	local n = 0
	for _ in pairs(few) do n = n + 1 end
	T.assertEqual(n, 3, 'trois dus : tous servis dans la même frame')
	T.assertTrue(rays <= base, 'budget de base non dépassé avec peu de dus')
end)

-- ---------------------------------------------------------------------------
-- Compteurs et fin de vague
-- ---------------------------------------------------------------------------
T.test('les endormis ne bloquent pas la fin de vague et restent pour la suivante', function()
	reset()
	local d = controller.director
	d.wave, d.state, d.waveActive = 1, STATE.COMBAT, true
	add(3000, 0, 'lurker', 0)
	add(3100, 0, 'statue', 0)
	controller:pruneZombies()
	T.assertEqual(d.alive, 0)
	T.assertEqual(d.others, 2)
	d:update(cfg.endDelay, 4)
	T.assertEqual(d.state, STATE.INTERMISSION)
	T.assertEqual(#controller.zombies, 2)
end)

T.test('HUD : endormis comptés à part, puis en vie dès leur réveil', function()
	reset()
	controller.director.wave = 1
	add(3000, 500)
	local lurker = add(3000, 0, 'lurker', 0)
	add(3100, 0, 'statue', 0, 'tank')
	local model = controller:hudModel()
	T.assertEqual(model.alive, 1)
	T.assertEqual(model.sleeping, 2)
	T.assertEqual(model.tanks, 0)
	controller:wakeZombie(lurker, player, 'test')
	model = controller:hudModel()
	T.assertEqual(model.alive, 2)
	T.assertEqual(model.sleeping, 1)
	controller:pruneZombies()
	T.assertEqual(controller.director.alive, 2, 'le réveillé rejoint la vague en cours')
end)

T.test('45 s sans kill : phase suivante, survivants vivants, comptés et en chasse', function()
	reset()
	local d = controller.director
	d.wave, d.state, d.waveActive = 1, STATE.COMBAT, true
	local stuck = add(3000, 0)
	add(3000, 100)
	local ended, elapsed = nil, 0
	while not ended and elapsed < 100 do
		elapsed = elapsed + 0.5
		for _, e in ipairs(d:update(0.5, 4)) do if e.type == 'wave_end' then ended = e end end
		controller:pruneZombies()
	end
	T.assertNear(elapsed, cfg.stallTimeout, 0.5)
	T.assertEqual(ended.timeout, true)
	T.assertEqual(ended.survivors, 2)
	T.assertEqual(#controller.zombies, 2)
	-- vague 2 : les survivants ne sont plus dans la vague, mais toujours comptés
	while d.wave < 2 do
		d:update(0.5, 4)
		controller:pruneZombies()
	end
	T.assertEqual(d.alive, 0)
	T.assertEqual(d.others, 2)
	T.assertEqual(controller:hudModel().alive, 2)
	frames(1)
	T.assertTrue(stuck.actor.destX ~= nil)
	-- tuer un survivant compte, sans toucher les vivants de la vague 2
	local before = d.alive
	controller:notifyZombieKilled(stuck)
	T.assertEqual(d.alive, before)
	T.assertEqual(d.totalKills.normal, 1)
	T.assertEqual(d.score, config.zombies.normal.score)
end)

T.test('délai : remis à zéro par chaque kill, insensible à une frame figée, désactivable', function()
	local function combat(overrides)
		local c = {}
		for k, v in pairs(cfg) do c[k] = v end
		for k, v in pairs(overrides or {}) do c[k] = v end
		local d = wd.new(c, T.makeRng(1))
		d:start()
		d.wave, d.state, d.waveActive = 1, STATE.COMBAT, true
		d:syncAlive({ normal = 9 }, 0)
		return d
	end
	local d = combat()
	for _ = 1, 5 do
		for _ = 1, 40 do d:update(1, 4) end
		d:notifyKilled('normal', 0)
	end
	T.assertEqual(d.state, STATE.COMBAT)
	d:update(500, 4)
	T.assertEqual(d.state, STATE.COMBAT, 'une frame de 500 s ne vaut pas 45 s de jeu')
	d = combat({ stallTimeout = 0 })
	for _ = 1, 300 do d:update(1, 4) end
	T.assertEqual(d.state, STATE.COMBAT)
end)

T.test('apparitions toutes refusées : la vague se termine aussi par le délai', function()
	local d = wd.new(cfg, T.makeRng(1))
	d:start()
	local ended = false
	for _ = 1, 1000 do
		for _, e in ipairs(d:update(0.1, 4)) do
			if e.type == 'spawn' then d:notifySpawnFailed(e.category) end
			if e.type == 'wave_end' then ended = e.timeout end
		end
		if ended then break end
	end
	T.assertEqual(ended, true)
	T.assertEqual(d.alive, 0)
end)

T.test('map pleine de survivants : la vague garde waveRoomMin places', function()
	local d = wd.new(cfg, T.makeRng(1))
	d:start()
	d:beginWave()
	d:syncAlive({}, cfg.maxAliveCap)
	local spawned = 0
	for _ = 1, 400 do
		for _, e in ipairs(d:update(0.05, 4)) do
			if e.type == 'spawn' then spawned = spawned + 1 end
		end
	end
	T.assertEqual(spawned, cfg.waveRoomMin)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
