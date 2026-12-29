-- DEAD SIGNAL — portes qui résistent, avec le VRAI code du jeu (bytecode extrait).
--
-- Réels ici : objects/door et keycard_door, actors/goon (update, usePath,
-- scanForDoorInPath, bashDoor...), actor.performMelee, l'état goon_alert, les
-- tâches interact_door et bash_door. Imités : le moteur physique (corps, rayon,
-- collision avec le panneau), le chemin (une ligne droite) et le monde.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local barricade = require('scripts/barricade')
local open_doors = require('scripts/open_doors')
local zombie_types = require('scripts/zombie_types')
local horde_ai = require('scripts/horde_ai')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/objects/door.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
package.path = package.path .. ';' .. ROOT .. '?.lua'

-- ---------------------------------------------------------------------------
-- Environnement : tout global absent devient un objet inerte, nul en calcul
-- ---------------------------------------------------------------------------
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return nil end
local function number(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow' }) do meta[op] = number end
function meta.__unm() return 0 end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end

local realRequire = require
_G.require = function(name)
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD = true
_G._T = function(key, fallback) return fallback or key end
_G.npcAlertnessStates = {
	STATES = { IDLE = 1, SUSPICION = 2, SUSPICIOUS = 2, ALERT = 3, COMBAT = 4 },
}
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/classify', 'game/entity',
	'game/objects/objects', 'game/objects/map_object', 'game/objects/generic_object', 'game/objects/map_decor',
	'game/noise', 'game/actors/states/npc_states', 'game/actors/states/state',
	'game/actors/states/base_goon_state', 'game/actors/states/idle',
	'game/actors/states/suspicion', 'game/actors/states/alert',
	'game/actor', 'game/actors/states/tasks/state_task', 'game/objects/door',
	'game/objects/keycard_door' }) do
	realRequire(name)
	if name == 'game/objects/objects' then
		-- Classes non chargées ici : un identifiant de remplacement par nom.
		local getClassID = objects.getClassID
		objects.create = function() return inert('trace de porte') end -- broken_door_memory
		objects.getClassID = function(class) return getClassID(class) or 'absente.' .. tostring(class) end
	end
end
local DOOR = objects.getClassData('door')
local KEYCARD = objects.getClassData('keycard_door')
local GOON = actor.getClassData('goon')
-- Les états sont chargés avant les portes : leurs réactions au contact portent
-- l'identifiant de remplacement, à remettre au vrai.
for _, id in ipairs({ 'goon_idle', 'goon_suspicion', 'goon_alert' }) do
	local handlers = npcStates:instantiate(id).objectCollisionHandlers
	for _, class in ipairs({ 'door', 'keycard_door' }) do
		local handler = rawget(handlers, 'absente.' .. class)
		if handler then handlers[objects.getClassID(class)] = handler end
	end
end

-- ---------------------------------------------------------------------------
-- Monde imité : un couloir le long de x, une porte en travers à x = 100
-- ---------------------------------------------------------------------------
local DT = 1 / 60
local sounds, forcedMoves

local function makeBody()
	local body = { angle = 0, x = 0, y = 0, active = true }
	function body:getAngle() return self.angle end
	function body:setAngle(a) self.angle = a end
	function body:getPosition() return self.x, self.y end
	function body:setPosition(x, y) self.x, self.y = x, y end
	function body:setActive(on) self.active = on end
	function body:getType() return 'static' end
	return setmetatable(body, { __index = function() return function() end end })
end

local function makeDoor(class)
	local door = setmetatable({}, (class or DOOR).mtindex)
	for k, v in pairs({ touchers = {}, opened = false, moving = false, bashing = false,
		bashPrepare = false, bashes = 0, doorHealth = 250, lockHealth = 100, angle = math.pi / 2,
		initX = 100, initY = 0, x = 100, y = 0, _isValid = true, bumpClose = false, id = 50 }) do
		door[k] = v
	end
	door.setOpener = DOOR.setOpener
	door.body, door.bashSBody = makeBody(), makeBody()
	door.bashSBody.active = false
	door.fixture = { getUserData = function() return door end }
	door.setPos = function(self, x, y) self.x, self.y = x, y end
	door.getPos = function(self) return self.x, self.y end
	door.setQuad, door.queueSpriteUpdate = function() end, function() end
	door.updatePathfindingGrid, door.setupBestPFGridListMatch = function() end, function() end
	door.setSuspicious, door.hasActorsNearby = function() end, function() return true end
	door.resetLockpicker, door.queueSound = function() end, function() end
	door.enableInteraction, door.disableInteraction = function() end, function() end
	door.processQueuedSound = function() return false end
	door.makeGibs = function() return true end
	door.remove = function(self) self._isValid = false end
	door:setOpenRotation(90)
	door:setClosedRotation(90)
	door.openRotation = 90
	door.jointX, door.jointY = 100, -24
	door:setPivot(math.pi / 2)
	return door
end

--- Distance d'un point au panneau tel que son corps physique est placé.
local function panel(door, x, y) return barricade.distanceTo(door, x, y) end

local function crosses(door, x1, y1, x2, y2)
	for i = 0, 40 do
		if panel(door, x1 + (x2 - x1) * i / 40, y1 + (y2 - y1) * i / 40) < 2 then return true end
	end
	return false
end

local function makeWorld(door)
	sounds, forcedMoves = {}, 0
	local world = { door = door, npcs = {} }
	sound.playWorld = function(_, name, _, x, y) sounds[#sounds + 1] = { name = name, x = x, y = y } end
	game.levelTime = 0
	game.addDynamicObject = function(object) world.dynamic = object end
	game.playerActor = inert('joueur')
	game.worldObject.getActorQuadTree = function() return { query = function()
		local list = {}
		for i, npc in ipairs(world.npcs) do list[i] = npc end
		return list
	end } end
	game.worldObject.resolvePhysicsMethod = function(_, object, method) method(object) end
	walls.prepareMeleeRay, walls.revertRayMode = function() end, function() end
	noise.emit = function(_, x, y, radius) world.lastNoise = radius end
	return world
end

local function makeZombie(world, x, category, dormant)
	local door = world.door
	local npc = setmetatable({}, GOON.mtindex)
	for k, v in pairs({ x = x, y = 0, viewAngle = 0, viewAngleRad = 0, moveNX = 0, moveNY = 0,
		moveSpeed = 80, topSpeedMult = 1, moveDirX = 0, moveDirY = 0, dt = 0, doorScanTime = 0,
		canUsePath = true, pathBlocked = false, pathBlockTime = 0, pathUseDelay = 0, pathDirection = 1,
		pathIdx = 1, pathLookLerp = 0, pathLookCurX = 300, pathLookCurY = 0, meleeCooldown = 0,
		pathLookPrevX = 300, pathLookPrevY = 0, pathLookX = 300, pathLookY = 0,
		meleeDamageDelay = 0, melee = false, dead = false, unconscious = false, _isValid = true,
		lastOpenDoorTimes = 0, lastOpenDoorTime = 0, oldViewAngle = 0, turnSpeed = 400,
		noiseTime = 0, lowConfidenceTimeout = 0, noiseReactCooldown = 0, playerTouchDuration = 0,
		stateTime = 0, sightTime = 0, hearTime = 0, bulletFearTime = 0, gasDamageDelay = 1e9,
		convoDelay = 0, poiVisitUpdateTime = -1e9, flybyFearCooldown = 0, reducedRangeTimeout = 1e9,
		nearbyHits = 0, touchingPlayer = false, tripAttemptQueued = false, sightCheckReset = false,
		avoidingObjects = false, moveDuration = false, weapon = false, lightSource = false,
		noiseReactTime = false, targetViewAng = false, viewAngOverride = false, velOffsetX = false,
		pathGridIdx = false, health = 70, id = 100 + #world.npcs }) do
		npc[k] = v
	end
	npc.moveDuration, npc.weapon, npc.lightSource, npc.noiseReactTime = nil, nil, nil, nil
	npc.targetViewAng, npc.viewAngOverride, npc.velOffsetX = nil, nil, nil
	npc.curAvoidObjects, npc.rangedCollisionsResolve = {}, {}
	npc.disabledCollisionsMap = {}
	npc.body = makeBody()
	npc.body.x = x
	npc.body.getVelocityLength = function() return 0 end
	npc.quadtree = { insert = function() end, query = function() return {} end }
	npc.renderTree, npc.aimableQuadTree = npc.quadtree, npc.quadtree
	npc.avatar = inert('avatar')
	npc.animations = {}
	npc.setAnimation = function(self, anim) self.animations[#self.animations + 1] = anim end
	npc.getCenter = function(self) return self.x, self.y end
	npc.getPos = npc.getCenter
	npc.setPos = function(self, nx, ny)
		forcedMoves = forcedMoves + 1
		self.x, self.y, self.body.x, self.body.y = nx, ny, nx, ny
	end
	npc.getSkillSublevelBoost = function(_, _, values) return type(values) == 'table' and values[1] or values end
	npc.getSkillLevel = function() return 1 end
	npc.meleeTiming = { strike = { 0.9 }, damage = { 0.2 }, playback = { 1 }, block = { 0.5 } }
	npc.getMeleeSwingSound = function() return 'melee_swing' end
	npc.meleeAnimation = 'bras'
	npc.getMeleeDamage = function() return 5, 5 end
	npc.unarmedMeleeAnimations = { 'bras_gauche', 'bras_droit' }
	for _, name in ipairs({ 'updateBodyTree', 'setUpdated', 'advanceLightCooldown', 'processAOE',
		'processResolveCollision', 'removeResolveCollision', 'removePendingCollisionCheck', 'updateTalkText', 'advanceTalkCooldown', 'recoverAcceleration',
		'adjustAcceleration', 'applyObstacleVectorField', 'setSightPos', 'attemptTalk' }) do
		npc[name] = function() end
	end
	npc.isResolvingCollision = function() return true end
	npc.getPathTile = function() return 1 end
	npc.getTileIndex = function() return 1 end
	npc.getApproachingTile = function() return true end
	-- Chemin : des cases de 16 px en ligne droite.
	npc.adjustPathCoords = function(_, node) return node, 0 end
	npc.getPathIndexCoords = function(self, i) return self.path[i], 0 end
	npc.setupCellCoordinates = function(self)
		self.realPathX, self.realPathY = self.path[self.pathIdx], 0
		self.pathGridIdx = self.path[self.pathIdx]
	end
	npc.resetCellCoordinates = function(self) self.realPathX, self.realPathY, self.pathGridIdx = nil, nil, nil end
	npc.clearPathLook, npc.unreserveDestinationCoordinates = function() end, function() end
	npc.onNextWalkCell = npc.setupCellCoordinates
	npc.onFinishedWalking = function(self) self.arrived = true end
	npc.setPath = function(self, path)
		self.path = path
		self.pathIdx = 1
		if path then self:setupCellCoordinates() else self:resetCellCoordinates() end
	end
	npc.setTargetPos = function() end
	npc.replan = function(self)
		local path = {}
		for step = math.floor(self.x / 16) + 1, 18 do path[#path + 1] = step * 16 end
		self:setPath(#path > 0 and path or nil)
	end
	npc.runGenericRaycastNoObject = function(_, x1, y1, x2, y2)
		local hit = { reset = function() end, fraction = 1 }
		if door._isValid and crosses(door, x1, y1, x2, y2) then hit.fixture, hit.fraction = door.fixture, 0.5 end
		return hit
	end
	npc.getDistanceTowardsCenter = function(self, object) return math.abs(object.x - self.x) end
	npc.move = function(self, vx, vy) self.vx, self.vy = vx, vy end
	npc.state = npcStates:instantiate('goon_alert')
	npc.state.actor, npc.state.avatar = npc, npc.avatar
	npc.state.scaleBackFaceVelocity = function(_, vx, vy) return vx, vy end
	npc.getState = function(self) return self.state end
	npc.getStateObject = function(self) return self.state end
	zombie_types.replaceKick(npc)
	world.npcs[#world.npcs + 1] = npc
	npc:replan()
	return { actor = npc, category = category or 'normal', senses = dormant or nil }
end

--- Une image : le module, puis chaque zombie, puis la porte et la physique.
local function step(world, module, members, ctx)
	game.levelTime = game.levelTime + DT
	if module then
		ctx = ctx or {}
		ctx.zombies = members
		module:update(DT, ctx)
	end
	for _, npc in ipairs(world.npcs) do
		if not npc.dead then
			npc.vx, npc.vy = 0, 0
			npc:update(DT)
			npc.state:updateTasks(DT)
			if not npc.path and not npc.state.tasksPresent and npc.x < 280 then npc:replan() end
			local nx = npc.x + npc.vx * DT
			local free = not world.door._isValid or not world.door.body.active
				or npc.disabledCollisionsMap[world.door.fixture]
				or panel(world.door, nx, npc.y) >= 12 or panel(world.door, nx, npc.y) > panel(world.door, npc.x, npc.y)
			if free then npc.x, npc.body.x, npc.touchesDoor = nx, nx, false
			elseif npc.path and not npc.touchesDoor then
				-- Début de contact Box2D : le vrai goon.onCollide (5377), puis
				-- objectCollisionHandlers de l'état (alert.lua, 46).
				npc.touchesDoor = true
				npc:onCollide(world.door.fixture, inert('contact'))
			end
		end
	end
	if world.door._isValid and (world.door.moving or world.dynamic) then world.door:update(DT) end
end

local function newModule(overrides)
	local selector = { attemptInteract = function() return false end,
		getCanInteract = function() return true end, doorController = {} }
	-- la règle « 3 coups au plus » a ses propres essais : ailleurs, coups comptés un par un
	local cfg = { killsPerPlank = 6, maxBlows = 1e9, blows = {} }
	for k, v in pairs(overrides or {}) do cfg[k] = v end
	local module = barricade.new(cfg, { log = function() end, objectSelector = selector,
		priorityRenderer = { add = function() end, remove = function() end },
		gui = { create = function() return inert('aide') end } })
	return module, selector
end

local function count(name)
	local n = 0
	for _, s in ipairs(sounds) do if s.name == name then n = n + 1 end end
	return n
end

local function runUntil(world, module, members, limit, done)
	local t = 0
	while t < limit do
		step(world, module, members)
		t = t + DT
		if done() then return t end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Tests
-- ---------------------------------------------------------------------------
T.test('témoin : sans le module, le jeu ouvre la porte et le zombie passe', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local t = runUntil(world, nil, nil, 15, function() return z.actor.x > 200 end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertTrue(t < 8, 'passage en ' .. t .. ' s')
	T.assertEqual(count('door_bash'), 0, 'le jeu ouvre sans enfoncer')
end)

T.test('la porte retient, est frappée avec les bras, cède et laisse passer', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local module = newModule()
	local hits = nil
	local t = runUntil(world, module, { z }, 40, function()
		if door.bashes > 0 and not hits then hits = count('door_bash') end
		return z.actor.x > 200
	end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertTrue(t > 9 and t < 18, 'porte tenue ' .. t .. ' s')
	T.assertEqual(door.bashes, 1, 'un seul enfoncement')
	T.assertTrue(door.opened, 'la porte est ouverte')
	T.assertTrue(hits >= 12, hits .. ' impacts entendus')
	T.assertEqual(forcedMoves, 0, 'aucun setPos')
	T.assertTrue(#z.actor.animations >= 12, 'une animation par coup')
	for _, anim in ipairs(z.actor.animations) do T.assertEqual(anim, 'bras') end
	T.assertTrue(sounds[1].name ~= nil)
	for _, s in ipairs(sounds) do
		if s.name == 'door_bash' then T.assertNear(s.x, 100, 25, 'son à la porte') end
	end
end)

T.test('toucher le battant ne l\'ouvre pas : planches et porte tiennent', function()
	-- Vu en jeu le 24/12/2026 : le jeu ouvre aussi une porte au contact, sans passer
	-- par scanForDoorInPath ; trois planches cédaient en deux secondes.
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 60)
	z.actor.scanForDoorInPath = function() return nil end -- seul le contact reste
	local module, selector = newModule()
	step(world, module, { z })
	selector.doorController.currentDoor = door
	T.assertTrue(selector:attemptInteract({ PLAYER = true }), 'planche posée')
	for _ = 1, 4 / DT do
		z.actor.touchesDoor = false
		step(world, module, { z })
	end
	T.assertFalse(door.opened or door.moving or door.bashing, 'porte toujours fermée')
	T.assertFalse(z.actor.state:hasTask('interact_door'), 'aucune ouverture demandée')
	T.assertTrue(count('door_bash') >= 2, 'le contact compte comme un assaut')
end)

T.test('plusieurs zombies cumulent, tous passent ensuite', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local members = { makeZombie(world, 60), makeZombie(world, 40), makeZombie(world, 20) }
	local module = newModule()
	local opened = nil
	local t = runUntil(world, module, members, 40, function()
		opened = opened or (door.bashes > 0 and game.levelTime)
		for _, z in ipairs(members) do if z.actor.x <= 200 then return false end end
		return true
	end)
	T.assertTrue(t ~= nil, 'un zombie est resté derrière')
	T.assertTrue(opened < 7, 'cédée en ' .. tostring(opened) .. ' s à trois')
	T.assertEqual(forcedMoves, 0)
end)

T.test('un tank enfonce bien plus vite qu\'un sprinter', function()
	local times = {}
	for _, category in ipairs({ 'tank', 'sprinter' }) do
		local door = makeDoor()
		local world = makeWorld(door)
		local z = makeZombie(world, 70, category)
		times[category] = runUntil(world, newModule(), { z }, 60, function() return door.bashes > 0 end)
	end
	T.assertTrue(times.tank < 5, 'tank ' .. tostring(times.tank))
	T.assertTrue(times.sprinter > 4 * times.tank, 'sprinter ' .. tostring(times.sprinter))
end)

T.test('module coupé pendant l\'assaut : le jeu ouvre tout de suite', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local module = newModule()
	runUntil(world, module, { z }, 5, function() return false end)
	T.assertTrue(z.actor.x < 100 and not door.opened, 'la porte retient encore')
	module:reset()
	local t = runUntil(world, nil, nil, 6, function() return z.actor.x > 200 end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
end)

T.test('débloqueur du mod pendant l\'assaut : la porte retient toujours, puis cède', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local module = newModule()
	runUntil(world, module, { z }, 5, function() return false end)
	T.assertTrue(module:isHolding(z.actor), 'signalé comme retenu, donc pas bloqué')
	horde_ai.glueUnblock(z.actor, 1)
	z.actor:setPath(nil)
	local t = runUntil(world, module, { z }, 30, function() return z.actor.x > 200 end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertEqual(door.bashes, 1)
	T.assertFalse(module:isHolding(z.actor), 'plus rien ne le retient')
end)

T.test('zombie incapable de frapper : il force la porte de l\'épaule', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	z.actor.canPerformMelee = function() return false end
	local t = runUntil(world, newModule(), { z }, 60, function() return z.actor.x > 200 end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertEqual(door.bashes, 1, 'enfoncée, jamais ouverte')
	T.assertFalse(z.actor.state:hasTask('interact_door'))
end)

local function inState(z, id)
	local npc = z.actor
	npc.state = npcStates:instantiate(id)
	npc.state.actor, npc.state.avatar = npc, npc.avatar
	npc.state.scaleBackFaceVelocity = function(_, vx, vy) return vx, vy end
	return z
end

T.test('un zombie calme au repos frappe la porte, sans jamais l\'ouvrir', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20, 'normal', true)
	z.actor.state.id = 'goon_idle' -- le vrai état de repos demande un poste que le couloir n'a pas
	local module = newModule()
	local t = runUntil(world, module, { z }, 30, function()
		T.assertFalse(z.actor.state:hasTask('interact_door'), 'aucune ouverture')
		return z.actor.x > 200
	end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertTrue(module:getState().strikes >= 8)
	T.assertEqual(door.bashes, 1, 'elle a cédé sous les coups')
end)

T.test('un zombie qui doute frappe la porte jusqu\'à ce qu\'elle cède', function()
	for _, id in ipairs({ 'goon_suspicion', 'goon_alert' }) do
		local door = makeDoor()
		local world = makeWorld(door)
		local z = inState(makeZombie(world, 20, 'normal', true), id)
		local module = newModule()
		T.assertTrue(runUntil(world, module, { z }, 20,
			function() return module:getState().bursts > 0 end) ~= nil,
			id .. ' : ' .. module:getState().strikes .. ' coups, x = ' .. z.actor.x)
	end
end)

T.test('porte à carte et porte verrouillée : dans ANTIDOTE et SOURDINE elles ne cèdent jamais', function()
	for name, door in pairs({ carte = makeDoor(KEYCARD), verrou = makeDoor() }) do
		door.locked = name == 'verrou'
		local world = makeWorld(door)
		local z = makeZombie(world, 20)
		local module = newModule()
		for _ = 1, 45 * 60 do step(world, module, { z }, { story = true, sealed = true, mapID = 'antidote' }) end
		T.assertTrue(module:getState().strikes > 30, name .. ' : frappée ' .. module:getState().strikes)
		T.assertEqual(door.bashes, 0, name)
		T.assertTrue(z.actor.x < door.x, name .. ' : toujours derrière')
	end
end)

T.test('réglage livré : trois coups, puis le vrai battant s ouvre et le zombie passe', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local module = newModule({ maxBlows = barricade.DEFAULTS.maxBlows })
	local t = runUntil(world, module, { z }, 12, function() return z.actor.x > 200 end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertEqual(module:getState().strikes, 3)
	T.assertEqual(door.bashes, 1)
end)

T.test('campagne : une porte simplement verrouillée cède (iv2_map15, vidéo du 29/12/2026)', function()
	-- réglages de door_u_5 et door_u_1 dans la carte du jeu
	for _, id in ipairs({ 'door_u_5', 'door_u_1' }) do
		local door = makeDoor()
		door.id, door.key, door.locked = id, '', true
		door.unbreakableWhenLocked, door.lockBroken = false, false
		local world = makeWorld(door)
		local z = makeZombie(world, 20)
		local module = newModule({ maxBlows = barricade.DEFAULTS.maxBlows })
		local t
		for i = 1, 15 * 60 do
			step(world, module, { z }, { story = true, stayOut = true, mapID = 'iv2_map15' })
			if z.actor.x > 200 then t = i / 60 break end
		end
		T.assertTrue(t ~= nil, id .. ' : bloqué en x = ' .. z.actor.x .. ', ' .. module:getState().strikes .. ' coups')
		T.assertFalse(door.locked, 'verrou sauté')
	end
end)

T.test('campagne : clé, carte, blindage, histoire : aucune n est incassable (vidéo du 29/12/2026, 22 h 13)', function()
	for name, fields in pairs({ cle = { key = 'office' }, blindee = { unbreakableWhenLocked = true },
		crochetage = { noLockpicking = true }, carte = { class = KEYCARD }, nommee = { id = 'jacob_door' },
		objectif = { id = 'door_u_5', mapID = 'iv2_prologue_4' } }) do
		local door = makeDoor(fields.class)
		door.id, door.key, door.locked = 'door_u_9', '', true
		for k, v in pairs(fields) do if k ~= 'class' then door[k] = v end end
		local world = makeWorld(door)
		local z = makeZombie(world, 20)
		local module = newModule({ maxBlows = barricade.DEFAULTS.maxBlows })
		local mapID, t = fields.mapID or 'iv2_map15', nil
		open_doors.free(mapID, door)
		for i = 1, 15 * 60 do
			step(world, module, { z }, { story = true, stayOut = true, mapID = mapID })
			if z.actor.x > 200 then t = i / 60 break end
		end
		T.assertTrue(t ~= nil, name .. ' : bloqué en x = ' .. z.actor.x .. ', '
			.. module:getState().strikes .. ' coups')
		-- celles qu'une scène ou un objectif cherche restent dans le monde
		if name == 'nommee' or name == 'objectif' then T.assertTrue(door._isValid, name) end
	end
end)

T.test('joueur sans carte ni clé : toutes s ouvrent, et plus rien ne les reverrouille', function()
	local player = { PLAYER = true, hasKey = function() return false end }
	for name, fields in pairs({ carte = { class = KEYCARD, key = 'warehouse' }, cle = { key = 'office' },
		verrou = {}, blindee = { unbreakableWhenLocked = true, noLockpicking = true } }) do
		local door = makeDoor(fields.class)
		door.id, door.locked = 'door_u_9', not fields.class
		for k, v in pairs(fields) do if k ~= 'class' then door[k] = v end end
		local before = door:getCanOpen(player) and (not door.verifyKeycard or door:verifyKeycard(player, true))
		T.assertFalse(before and true or false, name .. ' : fermée dans le jeu')
		T.assertTrue(open_doors.free('iv2_map15', door), name)
		door:setLocked(true)
		T.assertTrue(door:getCanOpen(player) and (not door.verifyKeycard or door:verifyKeycard(player, true)), name)
		T.assertFalse(door:getShouldPreventBashOpen(player) and true or false, name .. ' : coup de pied')
		T.assertFalse(door.unbreakable, name)
		T.assertEqual(barricade.isEligible(door), fields.class == nil, name .. ' : on peut y clouer une planche')
	end
	T.assertTrue(open_doors.keeps('antidote') and open_doors.keeps('sourdine_1'))
	T.assertFalse(open_doors.keeps('iv2_map10_side_1') or open_doors.keeps('quarantine'))
	local door = makeDoor()
	door.locked = true
	T.assertEqual(open_doors.apply({ objects = { door, {} } }, 'antidote'), 0)
	T.assertTrue(door.locked, 'une carte par étage : ANTIDOTE garde les siennes')
	T.assertEqual(open_doors.apply({ objects = { door, {} } }, 'iv2_map15'), 1)
	T.assertFalse(door.locked)
end)

T.test('porte qui s ouvre vers le zombie : retirée par la vraie classe, il passe à pied', function()
	local door = makeDoor()
	door.remove = nil -- le vrai door:remove, avec les arbres qu'init aurait posés
	local tree = { remove = function() end, insert = function() end }
	door.doorTree, door.shadowsQuadtree = tree, tree
	door.removeSpritebatches = function() end
	door.bashSBody.destroy, door.bashSBody.release = function() end, function() end
	door.openRotation = 180
	local world = makeWorld(door)
	local z = makeZombie(world, 20, 'tank')
	local module = newModule()
	local t = runUntil(world, module, { z }, 30, function() return module:getState().breaches > 0 end)
	T.assertTrue(t ~= nil, 'brisée')
	T.assertTrue(door.isValid == nil or door:isValid() == false or door._isValid == false, 'retirée')
	door._isValid = false -- le monde imité ne la voit plus
	z.actor:replan()
	T.assertTrue(runUntil(world, module, { z }, 5, function() return z.actor.x > 200 end) ~= nil,
		'bloqué en x = ' .. z.actor.x)
	T.assertEqual(forcedMoves, 0, 'aucune téléportation')
end)

T.test('barricade : posée par le joueur, elle tient plus longtemps puis disparaît', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, -200)
	local module, selector = newModule()
	step(world, module, { z })
	selector.doorController.currentDoor = door
	T.assertTrue(selector:attemptInteract({ PLAYER = true }), 'planche posée')
	T.assertEqual(module:planksOn(door), 1)
	z.actor.x, z.actor.body.x = 20, 20
	z.actor:replan()
	local t = runUntil(world, module, { z }, 45, function() return door.bashes > 0 end)
	T.assertTrue(t ~= nil and t > 16, 'tenue ' .. tostring(t) .. ' s')
	T.assertEqual(module:planksOn(door), 0)
	T.assertTrue(count('door_break') >= 1, 'planche brisée')
	local passed = runUntil(world, module, { z }, 5, function() return z.actor.x > 200 end)
	T.assertTrue(passed ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
end)

T.test('le joueur rouvre sa barricade et reprend ses planches', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local module, selector = newModule()
	step(world, module, {})
	selector.doorController.currentDoor = door
	local player = { PLAYER = true, getPos = function() return 120, 0 end }
	setmetatable(player, { __index = function() return function() end end })
	T.assertTrue(selector:attemptInteract(player))
	T.assertEqual(module:getState().planks, 3)
	T.assertTrue(door:getCanOpen(player), 'le jeu propose toujours d\'ouvrir')
	T.assertEqual(door:interactDoor(player), true)
	for _ = 1, 120 do step(world, module, {}) end
	T.assertTrue(door.opened, 'porte ouverte')
	T.assertEqual(module:planksOn(door), 0)
	T.assertEqual(module:getState().planks, 4, 'planche rendue')
end)

T.test('touche Interagir : le vrai objectSelector du jeu laisse poser une planche', function()
	realRequire('game/object_selector')
	local door = makeDoor()
	local world = makeWorld(door)
	local module = barricade.new({}, { log = function() end, objectSelector = objectSelector,
		priorityRenderer = { add = function() end, remove = function() end },
		gui = { create = function() return inert('aide') end } })
	local original = objectSelector.attemptInteract
	local player = { PLAYER = true, allowed = true, getInputState = function(self) return self.allowed end }
	step(world, module, {})
	T.assertTrue(objectSelector.attemptInteract ~= original)
	T.assertFalse(objectSelector:attemptInteract(player), 'aucune porte : touche laissée au jeu')
	objectSelector.doorController.currentDoor = door
	T.assertFalse(objectSelector:attemptInteract(player, 2), 'interaction secondaire laissée au jeu')
	T.assertEqual(module:planksOn(door), 0)
	T.assertTrue(objectSelector:attemptInteract(player))
	T.assertEqual(module:planksOn(door), 1)
	player.allowed = false
	for _ = 1, 60 do step(world, module, {}) end
	T.assertFalse(objectSelector:attemptInteract(player) or false, 'commandes coupées')
	T.assertEqual(module:planksOn(door), 1)
	module:reset()
	T.assertTrue(objectSelector.attemptInteract == original, 'touche rendue au jeu')
end)

T.test('troisième enfoncement : la porte est détruite, personne n\'est retenu', function()
	local door = makeDoor()
	door.bashes = 2
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local t = runUntil(world, newModule(), { z }, 30, function() return z.actor.x > 200 end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertFalse(door._isValid, 'porte détruite')
end)

T.test('battant enfoncé par les zombies : il blesse le joueur du montant réglé', function()
	-- Le capteur du battant (bash_sensor_data.onCollide) appelle door.onBashed
	-- pendant tout le mouvement, bien après l'appel à bashDoor.
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local module = newModule()
	local lost = {}
	local player = { ACTOR = true, PLAYER = true, isDead = function() return false end,
		getPos = function() return 125, 0 end,
		takeDamage = function(_, amount) lost[#lost + 1] = amount end }
	local vanilla = door.bashDamage
	local t = runUntil(world, module, { z }, 40, function()
		if door.bashing then door:onBashed(player) end
		return z.actor.x > 200
	end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertTrue(#lost > 0, 'le battant doit croiser le joueur')
	for _, amount in ipairs(lost) do T.assertEqual(amount, barricade.DEFAULTS.burstDamage) end
	T.assertFalse(door.moving)
	T.assertEqual(door.bashDamage, vanilla, 'mouvement fini : coup de pied du joueur inchangé')
	T.assertEqual(rawget(door, 'bashDamageNPC'), nil)
end)

-- Plantage du 24/12/2026 22-09-09, vu en jeu : la porte enfoncée par un zombie n'a pas
-- d'auteur (goon.bashDoor, 1725, ne remplit pas door.opener). Le battant touche un autre
-- ennemi, et base_goon_state.attemptTripMelee (419) lit `attacker:getSprintMelee()`.
local function bystander()
	return { ACTOR = true, NPC = true, hits = 0, getPos = function() return 125, 0 end,
		isDead = function() return false end,
		takeDamage = function(self, _, _, attacker)
			attacker:getSprintMelee()
			self.hits = self.hits + 1
		end }
end

T.test('battant enfoncé par les zombies : un autre zombie sur le passage ne fait plus planter', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z, other, touched = makeZombie(world, 20), bystander(), 0
	local t = runUntil(world, newModule(), { z }, 40, function()
		if door.bashing then
			door:onBashed(other)
			touched = touched + 1
		end
		return z.actor.x > 200
	end)
	T.assertTrue(t ~= nil, 'zombie bloqué en x = ' .. z.actor.x)
	T.assertTrue(touched > 0, 'le battant doit croiser le zombie')
	T.assertEqual(other.hits, 0)
end)

T.test('porte rendue au jeu : le zombie qui l\'enfonce lui-même ne fait pas planter non plus', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z, other = makeZombie(world, 20), bystander()
	step(world, newModule(), { z })
	z.actor:bashDoor(door)
	T.assertTrue(door.bashing)
	door:onBashed(other)
	T.assertEqual(other.hits, 0)
end)

T.test('coup de pied du joueur : le battant blesse toujours un zombie', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z, other = makeZombie(world, 20), bystander()
	step(world, newModule(), { z })
	z.actor:bashDoor(door)
	local player = { PLAYER = true, getSprintMelee = function() return false end }
	door:setOpener(player)
	door:onBashed(other)
	T.assertEqual(other.hits, 1)
end)

T.test('module arrêté pendant que le battant tourne : la porte reprend ses valeurs', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local module = newModule()
	T.assertTrue(runUntil(world, module, { z }, 40, function() return door.bashing end) ~= nil)
	module:reset()
	T.assertEqual(rawget(door, 'bashDamage'), nil)
	T.assertEqual(rawget(door, 'bashDamageNPC'), nil)
end)

T.test('battant refermé en plein mouvement : la porte reprend quand même ses valeurs', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 20)
	local module = newModule()
	T.assertTrue(runUntil(world, module, { z }, 40, function() return door.bashing end) ~= nil)
	-- Refermée d'une image à l'autre : jamais vue ouverte et immobile.
	door.bashing, door.moving, door.opened = false, false, false
	z.actor.dead = true
	for _ = 1, 600 do module:update(1 / 60, { zombies = {} }) end
	T.assertEqual(rawget(door, 'bashDamage'), nil)
	T.assertEqual(rawget(door, 'bashDamageNPC'), nil)
end)

-- ---------------------------------------------------------------------------
-- Regard : vraies fonctions de goon (setTargetViewAngle, Override, setViewAngle)
-- ---------------------------------------------------------------------------
local function look(npc)
	npc.setDrawAngle = npc.setDrawAngle or function() end
	return (tonumber(npc.targetViewAng) or tonumber(npc.viewAngle) or 0) % 360
end

T.test('pendant tout l\'assaut il regarde la porte, quoi qu\'on lui demande', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 60)
	local npc = z.actor
	local module = newModule()
	runUntil(world, module, { z }, 3, function() return module:getState().strikes > 0 end)
	T.assertTrue(module:getState().strikes > 0)
	for i = 1, 4 / DT do
		step(world, module, { z })
		-- regard autour, bruit, chemin, mêlée vers le joueur : tous passent par là
		npc:setTargetViewAngle(180)
		npc:setTargetViewAngleOverride(90)
		npc:setTargetViewAngle(270)
		T.assertNear(look(npc), 0, 1, 'image ' .. i)
		if door.bashes > 0 then break end
	end
	runUntil(world, module, { z }, 40, function() return door.bashes > 0 end)
	step(world, module, { z })
	npc:setTargetViewAngle(180)
	T.assertNear(look(npc), 180, 1, 'porte cédée : il regarde où il veut')
end)

T.test('module remis à zéro pendant l\'assaut : le regard est libéré', function()
	local door = makeDoor()
	local world = makeWorld(door)
	local z = makeZombie(world, 70)
	local module = newModule()
	runUntil(world, module, { z }, 3, function() return module:getState().strikes > 0 end)
	module:reset()
	z.actor:setTargetViewAngle(180)
	T.assertNear(look(z.actor), 180, 1)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
