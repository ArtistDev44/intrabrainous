-- DEAD SIGNAL — mutator « Morts qui se relèvent » sur le vrai goon du jeu.
--
-- Réels ici (bytecode extrait) : actor, goon (dégâts, mort, évanouissement,
-- réveil, sauvegarde), tous les états du goon, la file des morts, les objets de la
-- carte et leur sauvegarde. Imités : la physique, la grille, l'affichage.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/actor.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()

local controller = require('scripts/controller')
local config = require('scripts/config')
local global_mode = require('scripts/global_mode')
local zombie_types = require('scripts/zombie_types')
local audio_director = require('scripts/audio_director')
local antidote = require('scripts/antidote')
local darkness = require('scripts/darkness')
local hud = require('scripts/hud')
package.path = package.path .. ';' .. ROOT .. '?.lua'
_G.print = function() end

-- ---------------------------------------------------------------------------
-- Environnement : tout global absent devient un objet inerte, nul en calcul
-- ---------------------------------------------------------------------------
local meta, chained = {}, false
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return chained and inert('appel') or nil end
local function number(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow' }) do meta[op] = number end
function meta.__unm() return 0 end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end

local realRequire = require
local ffi = realRequire('ffi')
_G.require = function(name)
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD = true
_G._T = function(key, fallback) return fallback or key end
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
love.timer = { getTime = function() return 0 end }
love.thread.newThread = function() return inert('thread') end
love.data.newByteData = function()
	return { getFFIPointer = function() return ffi.new('char[4096]') end }
end
-- Les états rangent des classes d'objets par identifiant : un nom suffit ici.
_G.objects = setmetatable({}, { __index = function(t, key)
	local value = function(name) return 'objects.' .. key .. '.' .. tostring(name) end
	rawset(t, key, value)
	return value
end })
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'game/noise', 'game/npc_alertness_states',
	'game/actors/states/npc_states', 'game/actors/states/state', 'game/actors/states/base_goon_state',
	'game/actors/states/goon_states' }) do realRequire(name) end
_G.objects = nil
for _, name in ipairs({ 'engine/classify', 'game/hitdata', 'game/entity', 'game/objects/objects', 'game/objects/map_object',
	'game/objects/generic_object', 'game/objects/map_decor', 'game/actor', 'game/world/world' }) do
	-- world.lua s'arrête après ses fonctions, sur une ressource graphique absente.
	pcall(realRequire, name)
end
-- Le jeu charge cet état après la classe goon, dont il lit une image.
package.loaded['game/actors/states/waking_up'], npcStates.registeredByID.goon_waking_up = nil, nil
realRequire('game/actors/states/waking_up')
npcAlertnessStates:init()
chained = true

-- Un numéro par événement, comme dans le jeu.
actor.EVENTS = setmetatable({}, { __index = function(_, name) return 'actor.' .. name end })
local GOON, DAMAGE = actor.registeredByID.goon, actor.DAMAGE_TYPE
local createObject = objects.create
objects.create = function(class)
	return objects.registeredByID[class] and createObject(class) or inert(class)
end
actor._initHitbox = function()
	local body = inert('corps')
	body.getLinearVelocity = function() return 0, 0 end
	return body, inert('forme'), inert('fixture')
end
actor.runGenericRaycastNoObject = function(self) return { x = self.x, y = self.y } end
actor.setTalkText = function() end
GOON.getVisionDataObject = function() return inert('vision') end
GOON.hasObstaclesInDirection, GOON.goToDeathAnimation = function() return false end, function() end
GOON.verifyUnarmed, GOON.verifyArmed = function() end, function() end
game.difficulty.scaleActorDamage = function(_, _, amount) return amount end
game.wakingEnemies = false -- option de difficulté du jeu, éteinte par défaut
cutscene.state = { getCutscene = function() return nil end }
local grid = inert('grille')
grid.getTileSize = function() return 16, 16 end
grid.worldToGrid = function(_, x, y) return math.floor(x / 16), math.floor(y / 16) end
grid.gridToWorld = function(_, x, y) return x * 16, y * 16 end
grid.coordToIndex = function() return 1 end
game.getObjectByID = function(id) return game.objectsByID[id] end
game.addObjectIDLink = function(id, object) game.objectsByID[id] = object end
game.removeObjectIDLink = function(id) game.objectsByID[id] = nil end

local world, player, counted, drops, sounds, messages
local function newWorld()
	local w = setmetatable({}, _G.world.mtindex)
	for _, key in ipairs({ 'npcs', 'fighterNPCs', 'npcsByClass', 'activeNPCs', 'activeNPCsRR', 'npcDeathQueue',
		'objectsToRemove', 'objectsToReset',
		'objectsToCreate', 'objectsToCreateMap', 'decorationEntities', 'saveObjectDataBySMI', 'mapObjectDataBySMI' }) do w[key] = {} end
	for _, class in ipairs(actor.mapListable) do w.npcsByClass[class:getClassID()] = {} end
	w.getPathfindingGrid = function() return grid end
	w.getFloorTileGrid, w.getObjectGrid = w.getPathfindingGrid, w.getPathfindingGrid
	for name in pairs(_G.world) do
		if name:match('^get%a*QuadTree$') then w[name] = function() return inert('arbre') end end
	end
	w.addActiveNPC = function(self, npc) self.activeNPCs[#self.activeNPCs + 1] = npc end
	w.objectPartitionManager, w.decorQuadTree = inert('partitions'), inert('arbre')
	w.getKillzonePrevention = function() return inert('repères') end
	w.neutralizedFighters, w.deadFighters = 0, 0
	w.objects, w.getMapID = {}, function() return controller.currentMapID end
	game.worldObject, game.objectsByID = w, {}
	actor.INSTANTIATED_OBJECTS = {}
	return w
end

--- Partie neuve dans le monde donné, comme après un chargement de carte.
local function play(rising, w, mapID)
	controller:teardownMode()
	controller.currentMapID = mapID or 'iv2_map6'
	world = w or newWorld()
	counted, drops, sounds, messages = 0, 0, {}, {}
	player = inert('joueur')
	player.x, player.y, player.PLAYER = 0, 0, true
	player.isDead = function() return false end
	player.getState = function() return nil end
	global_mode.run = (global_mode.run or 0) + 1
	controller.features = { zombie = true, rising = rising }
	controller.mode, controller.currentWorldObj = 'global', world
	controller.zombies, controller.horde, controller.director = {}, nil, nil
	controller.gameTime, controller.rngState, controller.makeRng = 0, 3, T.makeRng
	controller.rng = T.makeRng(1)
	controller.drops = { rollZombieDrop = function() drops = drops + 1 return nil end }
	controller.escape = { noteKill = function() counted = counted + 1 end }
end
_G.getPlayerActor = function() return player end
controller.endEscape = function(self) self.escape = nil end
controller.getPlayerPos = function() return player.x, player.y end
controller.playerSeesPoint = function() return true end
controller.settleExploder = function() return nil end
darkness.inCutscene = function() return false end
audio_director.isLoaded = function() return true end
audio_director.playAt = function(name) sounds[#sounds + 1] = name return true end
hud.message = function(text) messages[#messages + 1] = text end
zombie_types.register()
events.fire = function(_, event, ...)
	if event == actor.EVENTS.DIED then controller:handleEvent(event, ...) end
end

config.rising.chance = 1
local options = {}
for key, value in pairs(config.rising) do options[key] = value end

local function step(dt, times)
	for _ = 1, times or 1 do
		world:doNPCDeathCheck()
		for _, npc in ipairs(world.npcs) do
			if npc.state.id == 'goon_waking_up' then npc.state:update(dt) end
		end
		controller.gameTime = controller.gameTime + dt
		controller:updateRising(dt)
		controller:pruneZombies()
	end
end

local function spawn(category, x)
	local npc = actor.new(config.zombies[category or 'normal'].class)
	npc:assignID()
	zombie_types.applyExperienceLevel(npc)
	npc.animVar = 'ds_zombie_' .. (category or 'normal')
	npc:setPos(x or 500, 0)
	npc:setState(npc:getStateObject('goon_idle'))
	zombie_types.ensureWorldNPCLists(npc, world)
	world:addNPC(npc)
	local z = { actor = npc, category = category or 'normal', wave = 1 }
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, z.category, x or 500, 0, true)
	return npc, z
end

local function shoot(npc) npc:takeDamage(5000, DAMAGE.BULLET, player, player) end
local function hit(npc) npc:takeDamage(5000, DAMAGE.MELEE, player, player) end

local function assertDead(npc, message)
	step(0.1, 3)
	T.assertEqual(npc.dead, true, message)
	T.assertEqual(#controller.zombies, 0, message)
end

-- ---------------------------------------------------------------------------
-- Chute et relèvement
-- ---------------------------------------------------------------------------
T.test('mutator décoché : une balle tue, rien n est enveloppé', function()
	play(false)
	local npc = spawn()
	step(0.1)
	T.assertEqual(npc.__dsRising, nil)
	T.assertEqual(controller.rising, nil)
	shoot(npc)
	assertDead(npc)
	T.assertEqual(counted, 1)
	T.assertEqual(drops, 1)
end)

for name, blow in pairs({ balle = shoot, ['coup de mêlée'] = hit,
	lame = function(npc) npc:takeDamage(5000, DAMAGE.LETHAL, player, player) end }) do
	T.test('tué par ' .. name .. ' : compté une fois, au sol, puis debout et en chasse', function()
		play(true)
		local npc = spawn()
		step(0.1)
		blow(npc)
		T.assertEqual(npc.unconscious, true)
		T.assertEqual(npc.state.id, 'goon_choked')
		step(0.1)
		T.assertEqual(counted, 1, 'compté dès la chute')
		T.assertEqual(drops, 1)
		T.assertEqual(#controller.zombies, 0)
		T.assertEqual(controller:risingBodies(), 1)
		step(0.1, 10 * options.delayMin - 5)
		T.assertEqual(npc.unconscious, true, 'jamais avant ' .. options.delayMin .. ' s')
		step(0.1, 10 * (options.delayMax - options.delayMin) + 10)
		T.assertEqual(npc.unconscious, false)
		T.assertEqual(npc.dead, false)
		step(0.1, 15)
		T.assertEqual(npc.state.id, 'goon_alert', 'il chasse, il ne fuit pas')
		T.assertEqual(npc.health, math.floor(npc:getMaxHealth() * options.health + 0.5))
		T.assertEqual(npc.tripAttemptQueued, false)
		T.assertEqual(#controller.zombies, 1)
		T.assertFalse(controller:isDormantZombie(controller.zombies[1]))
		T.assertEqual(controller:risingBodies(), 0)
		-- Il ne se relève pas une seconde fois, et ne rapporte plus rien.
		blow(npc)
		assertDead(npc)
		T.assertEqual(counted, 1, 'jamais compté deux fois')
		T.assertEqual(drops, 1)
	end)
end

-- Le jeu ne propose que ce qui est dans son arbre d'interaction (entity.enableInteraction).
local function offered(npc)
	npc:enableInteraction()
	return npc.withinInteraction == true
end

T.test('« Porter » et « Achever » : sur un corps, jamais sur un zombie debout', function()
	play(true)
	local npc = spawn('normal')
	T.assertTrue(offered(npc), 'défaut du jeu, vu en partie : proposé sur un vivant')
	zombie_types.applyBehavior(npc, 'normal')
	T.assertFalse(offered(npc), 'debout')
	step(0.1)
	shoot(npc)
	step(0.1, 3)
	T.assertEqual(#controller.rising.bodies, 1, 'au sol, pas mort')
	T.assertTrue(offered(npc), 'au sol')
	zombie_types.applyBehavior(npc, 'normal') -- repris d'une sauvegarde, déjà au sol
	T.assertTrue(offered(npc), 'repris au sol')
	npc:awaken()
	T.assertFalse(offered(npc), 'relevé')
end)

-- Vraie balle du jeu (objects/bullet.lua) tirée par le joueur, debout, sur ce qu'il vise.
for _, name in ipairs({ 'game/objects/buffer_object', 'game/objects/bullet' }) do realRequire(name) end
local BULLET = objects.getClassData('bullet')
local _, trace = debug.getupvalue(BULLET.update, 1) -- relevé d'impact partagé, inerte ici
rawset(trace, 'reset', function(self) self.fixture, self.fraction = false, 1 end)

--- @return true si une balle partie de `distance` px, dans l'axe, touche le zombie
local function bulletHits(npc, distance)
	local x, y = npc:getCenter()
	local edge = x - npc.hitboxW / 2
	local band, category, touched = bit.band, npc.P_CATEGORY, false
	bit.band, npc.P_CATEGORY = function() return 1 end, 1
	local fixture = { isSensor = function() return false end, getUserData = function() return npc end }
	local ball = setmetatable({ x = x - distance, y = y, xNormal = 1, yNormal = 0, speedMult = 1,
		alpha = 1, travDist = 0, worldW = 1e6, worldH = 1e6 }, { __index = BULLET })
	for _, name in ipairs({ 'processFlyby', 'attemptFlybySound', 'queueSpriteUpdate', 'loseMuzzleVelocity' }) do
		ball[name] = function() end
	end
	ball.onHitSurface = function(self) touched, self.done = true, true end
	ball.onHitGround = function(self) self.done = true end
	ball.makeInactive = ball.onHitGround
	-- Comme Box2D : seul le bord d'entrée est rendu, rien si la balle part de l'intérieur.
	ball.physics = { rayCast = function(_, x1, y1, x2, _, callback)
		if x1 < edge and x2 >= edge then callback(fixture, edge, y1, 0, 0, (edge - x1) / (x2 - x1)) end
	end }
	local height = actor.POSITION_STATE_HEIGHT[actor.POSITION_STATE.STAND]
	ball:setBulletHeight(height)
	ball:setSpeed(9000)
	ball:setBulletVerticalAng(math.getHeightAngle(distance, height, npc:getAimZ()))
	ball:setAngle(0)
	for _ = 1, 60 do
		if ball.done then break end
		ball:update(1 / 60)
	end
	bit.band, npc.P_CATEGORY = band, category
	return touched
end

T.test('au sol : la balle qui le vise le touche, de près comme de loin', function()
	play(true)
	local npc = spawn('normal', 50000)
	npc.y = 50000
	for _, distance in ipairs({ 40, 150, 600 }) do T.assertTrue(bulletHits(npc, distance), 'debout') end
	step(0.1)
	shoot(npc)
	step(0.1, 3)
	T.assertEqual(#controller.rising.bodies, 1, 'au sol, pas mort')
	npc:setBulletHeight(actor.POSITION_STATE_HEIGHT[actor.POSITION_STATE.PRONE])
	T.assertFalse(bulletHits(npc, 150), 'défaut du jeu, vu en partie : la balle passe au-dessus')
	step(0.1)
	for _, distance in ipairs({ 40, 80, 150, 300, 600 }) do
		T.assertTrue(bulletHits(npc, distance), 'au sol, à ' .. distance .. ' px')
	end
	hit(npc)
	step(0.1, 3)
	T.assertEqual(npc:getBulletHeight(), 40, 'mort : la hauteur du jeu')
	npc = spawn('normal', 50000)
	step(0.1)
	shoot(npc)
	step(0.1, 3)
	T.assertEqual(npc:getBulletHeight(), 120)
	npc:awaken()
	step(0.1, 3)
	T.assertEqual(npc:getBulletHeight(), 190, 'relevé : la hauteur du jeu')
end)

T.test('au sol : un tir, un coup ou « Achever » le tue pour de bon', function()
	for name, blow in pairs({ tir = function(npc) npc:takeDamage(20, DAMAGE.BULLET, player, player) end,
		coup = function(npc) npc:takeDamage(20, DAMAGE.MELEE, player, player) end,
		achever = function(npc) npc:die(player, player, true) end }) do
		play(true)
		local npc = spawn()
		step(0.1)
		shoot(npc)
		step(0.1, 5)
		T.assertEqual(npc.unconscious, true, name)
		blow(npc)
		step(0.1, 2)
		T.assertEqual(npc.dead, true, name)
		T.assertEqual(controller:risingBodies(), 0, name)
		T.assertEqual(counted, 1, name)
		step(0.5, 60)
		T.assertEqual(npc.dead, true, name)
	end
end)

T.test('décharge de fusil : les autres plombs ne l achèvent pas dans la même image', function()
	play(true)
	local npc = spawn()
	step(0.1)
	for _ = 1, 6 do shoot(npc) end
	step(0.1, 3)
	T.assertEqual(npc.unconscious, true)
	T.assertEqual(npc.health, options.bodyHealth)
	T.assertEqual(counted, 1)
	shoot(npc)
	step(0.1, 2)
	T.assertEqual(npc.dead, true, 'un nouveau tir, si')
end)

T.test('achevé dans la même image que sa chute : compté une fois', function()
	play(true)
	local npc = spawn()
	step(0.1)
	shoot(npc)
	npc:die(player, player, true)
	assertDead(npc)
	T.assertEqual(counted, 1)
	T.assertEqual(drops, 1)
end)

T.test('jamais après une explosion, le feu, un égorgement ou un étranglement', function()
	for name, kill in pairs({
		explosion = function(npc) npc:takeDamage(5000, DAMAGE.EXPLOSION, player, player) end,
		feu = function(npc)
			npc:takeDamage(5000, DAMAGE.FIRE, player, player)
			-- Une fois sur quatre il brûle debout d'abord ; cet état finit par die().
			if npc.state.id == 'goon_burning' then npc:die(player, player) end
		end,
		egorge = function(npc)
			npc:setState(npc:getStateObject('goon_receive_throat_cut'))
			npc:die(player, player)
		end,
		etrangle = function(npc) npc:choke(player, player) end,
	}) do
		play(true)
		local npc = spawn()
		step(0.1)
		kill(npc)
		T.assertEqual(controller:risingBodies(), 0, name)
		assertDead(npc, name)
		T.assertEqual(counted, 1, name)
	end
end)

T.test('jamais un explosif ni un hurleur', function()
	for _, category in ipairs({ 'exploder', 'screamer' }) do
		play(true)
		local npc = spawn(category)
		step(0.1)
		shoot(npc)
		assertDead(npc, category)
	end
end)

T.test('relevé par le jeu avant l heure : il chasse aussi, sans second décompte', function()
	play(true)
	local npc = spawn()
	step(0.1)
	shoot(npc)
	step(0.1)
	npc:awaken()
	step(0.1, 15)
	T.assertEqual(npc.state.id, 'goon_alert')
	T.assertEqual(#controller.zombies, 1)
	T.assertEqual(counted, 1)
end)

T.test('décoché en pleine partie : les corps meurent, comptés une fois', function()
	play(true)
	local settled, fresh = spawn(), spawn(nil, 900)
	step(0.1)
	shoot(settled)
	step(0.1)
	shoot(fresh)
	controller.features.rising = false
	step(0.1, 3)
	T.assertEqual(settled.dead, true)
	T.assertEqual(fresh.dead, true)
	T.assertEqual(counted, 2)
	T.assertEqual(controller.rising, nil)
end)

-- ---------------------------------------------------------------------------
-- Sauvegardes
-- ---------------------------------------------------------------------------
--- Ce que bitser garde : des données, ni fonctions ni objets du moteur.
local function onDisk(value)
	if type(value) ~= 'table' then return type(value) ~= 'function' and value or nil end
	if getmetatable(value) == meta then return nil end
	local copy = {}
	for k, v in pairs(value) do copy[k] = onDisk(v) end
	return copy
end

local function saveNPCs()
	local groups = {}
	world:saveObjectsData(groups, world.npcs, world.saveNPCData)
	return onDisk(groups)
end

local function load(rising, groups)
	play(rising)
	local loaded = {}
	for _, group in ipairs(groups) do
		for _, data in ipairs(group.data) do
			local npc = actor.new(group.class)
			npc:load(data)
			world:addNPC(npc)
			if npc.postLoad then npc:postLoad(data) end
			loaded[#loaded + 1] = npc
		end
	end
	return loaded
end

local function fallen()
	play(true)
	local npc = spawn('tank')
	step(0.1)
	shoot(npc)
	step(0.1, 5)
	T.assertEqual(npc.unconscious, true)
	return npc
end

T.test('sauvegarde, corps au sol : repris avec le mutator, compté une seule fois', function()
	fallen()
	local saved = saveNPCs()
	T.assertEqual(#saved, 1)
	T.assertEqual(saved[1].class, 'goon', 'un goon ordinaire du jeu')
	local npc = load(true, saved)[1]
	T.assertEqual(npc.unconscious, true)
	global_mode.convertExistingEnemies(controller, { npcs = world.npcs })
	T.assertEqual(#controller.zombies, 1)
	step(0.1)
	T.assertEqual(#controller.zombies, 0, 'suivi comme un corps, pas comme un vivant')
	T.assertEqual(#controller.rising.bodies, 1)
	global_mode.convertExistingEnemies(controller, { npcs = world.npcs })
	T.assertEqual(#controller.zombies, 0, 'le scan périodique ne le reprend pas')
	step(0.1, 10 * options.delayMax + 30)
	T.assertEqual(npc.unconscious, false)
	T.assertEqual(npc.state.id, 'goon_alert')
	T.assertEqual(#world.npcs, 1)
	shoot(npc)
	assertDead(npc)
	T.assertEqual(counted, 0, 'déjà compté avant la sauvegarde')
	T.assertEqual(drops, 0)
end)

T.test('sauvegarde, corps au sol : sans le mutator il est mort, sans récompense', function()
	fallen()
	local npc = load(false, saveNPCs())[1]
	global_mode.convertExistingEnemies(controller, { npcs = world.npcs })
	assertDead(npc)
	T.assertEqual(counted, 0)
	T.assertEqual(drops, 0)
end)

T.test('sauvegarde, corps au sol : sans le mod, un ennemi assommé ordinaire', function()
	fallen()
	local saved = saveNPCs()
	for key in pairs(saved[1].data[1]) do
		T.assertFalse(tostring(key):find('^__ds') ~= nil, tostring(key))
	end
	local npc = load(false, saved)[1]
	controller.features = {}
	T.assertEqual(npc.unconscious, true)
	T.assertEqual(npc.state.id, 'goon_choked')
	T.assertEqual(npc.__dsRising, nil)
	for _ = 1, 100 do npc.state:update(10) end
	T.assertEqual(npc.state.id, 'goon_choked', 'aucun délai de réveil laissé dans la sauvegarde')
	T.assertEqual(npc.unconscious, true)
end)

T.test('sauvegarde, déjà relevé : il ne retombe pas et ne rapporte rien', function()
	local npc = fallen()
	step(0.1, 10 * options.delayMax + 30)
	T.assertEqual(npc.unconscious, false)
	local saved = saveNPCs()
	for _, rising in ipairs({ true, false }) do
		local again = load(rising, saved)[1]
		global_mode.convertExistingEnemies(controller, { npcs = world.npcs })
		step(0.1, 2)
		T.assertEqual(#controller.zombies, 1)
		shoot(again)
		assertDead(again, 'mutator ' .. tostring(rising))
		T.assertEqual(counted, 0)
	end
end)

-- ---------------------------------------------------------------------------
-- Corps posés sur la carte ANTIDOTE
-- ---------------------------------------------------------------------------
local function decor(id, x)
	local object = objects.create('map_decor')
	local data = { id = id, SMI = id, x = x, y = 0, quad = 'truck_death_1_1', angle = 1 }
	object.class, object.id, object.SMI, object.quad, object.angle = 'map_decor', id, id, data.quad, 1
	object.x, object.y = x, 0
	object.getCenter = function(self) return self.x, self.y end
	world.mapObjectDataBySMI[id], world.saveObjectDataBySMI[id] = data, data
	world.objectsByClass = world.objectsByClass or {}
	world.objectsByClass[object.classCounter] = world.objectsByClass[object.classCounter] or {}
	world:addObject(object)
	return object
end

T.test('ANTIDOTE : le corps fouillé devient un zombie, jamais les deux, jamais deux fois', function()
	play(true, nil, antidote.MAP_ID)
	for i = 1, 5 do decor(i, 1000 * i) end
	local waking = antidote.wakingBodies
	antidote.wakingBodies = function(w)
		local list = {}
		for i, object in ipairs(w.objects) do list[i] = object end
		return list, 5 - #list
	end
	step(0.1)
	T.assertEqual(#world.npcs, 0, 'le joueur est loin')
	local spots = #controller.rising.plan
	T.assertTrue(spots >= options.mapBodiesMin and spots <= options.mapBodiesMax)
	local spot = controller.rising.plan[1]
	player.x = spot.x - options.mapRange + 5
	step(0.1)
	T.assertEqual(#world.npcs, 1)
	T.assertEqual(#world.objects, 4)
	T.assertEqual(spot.object._isValid, false)
	-- Joueur mort : le jeu recrée ce corps et retire le zombie (world.lua:1795, 1825).
	T.assertEqual(world.objectsToCreate[1][1], spot.object.id)
	T.assertEqual(world.objectsToRemove[1], world.npcs[1])
	local npc = world.npcs[1]
	T.assertEqual(npc.unconscious, true)
	-- Dessiné comme le corps du décor, au tressaillement près.
	T.assertNear(npc:getAngleRotation(), math.deg(spot.object.angle), 8)
	local x, y = npc:getCenter()
	T.assertNear(x, spot.x, 1)
	T.assertNear(y, spot.y, 1)
	-- Sauvegarde ici, puis rechargement : le corps manque sur la carte, le zombie y est.
	npc.animVar = 'ds_zombie_normal' -- les images du mod ne sont pas chargées ici
	local saved = saveNPCs()
	step(0.1, 10 * options.warning - 4)
	T.assertEqual(npc.unconscious, true, 'il prévient d abord')
	T.assertEqual(#sounds, 1, 'un seul râle')
	step(0.1, 20)
	T.assertEqual(npc.state.id, 'goon_alert')
	T.assertEqual(npc.dead, false)
	T.assertEqual(#controller.zombies, 1)
	shoot(npc)
	assertDead(npc)
	T.assertEqual(counted, 0, 'ennemi de la carte : ni score ni munitions')
	T.assertEqual(drops, 0)
	local left = world.objects
	play(true, nil, antidote.MAP_ID)
	world.objects = left
	local data = saved[1].data[1]
	local again = actor.new(saved[1].class)
	again:load(data)
	world:addNPC(again)
	if again.postLoad then again:postLoad(data) end
	global_mode.convertExistingEnemies(controller, { npcs = world.npcs })
	step(0.1, 2)
	T.assertEqual(#world.npcs, 1)
	T.assertEqual(#world.objects, 4)
	T.assertTrue(#controller.rising.plan <= options.mapBodiesMax - 1, 'le corps déjà relevé compte dans le total')
	antidote.wakingBodies = waking
end)

T.test('à terre : le vrai goon propose « Achever » seul, avec la touche du jeu ; debout ou mort, rien', function()
	local downed, stomp = require('scripts/downed'), require('scripts/stomp')
	local pace, bite = require('scripts/pace'), require('scripts/bite')
	local anim = require('scripts/zombie_anim')
	local quadOf, free = anim.quadOf, bite.free
	anim.quadOf = function() return { quad = 'q', w = 48, h = 48 } end
	bite.free = function() return true end
	play(false)
	local tree = {}
	world.getInteractionQuadTree = function()
		return { insert = function(_, o) tree[o] = true end, remove = function(_, o) tree[o] = nil end }
	end
	player.hasInteraction = function() return true end
	player.getPos = function() return player.x, player.y end
	player.getCenter = player.getPos
	local asked
	player.finishOffEnemy = function(self, target)
		asked = target
		self.state = { id = 'player_finishing_enemy_off', target = target }
	end
	local npc = spawn('normal', 20)
	pace.noCarry(npc)
	local function options_()
		local names = {}
		-- le jeu n'examine que les corps de son arbre (object_selector.lua:643)
		if not (tree[npc] and npc:getCanInteract()) then return '' end
		for _, o in ipairs(npc:getInteractOptions(player, true).options) do names[#names + 1] = o.getText(npc) end
		return table.concat(names, ' ')
	end
	local function frame(n)
		for _ = 1, n or 1 do downed.update(controller, 0.05) stomp.update(controller) end
	end
	frame()
	T.assertEqual(options_(), '')
	T.assertEqual(tree[npc], nil)
	T.assertTrue(downed.drop(npc, 1))
	frame(4)
	T.assertTrue(tree[npc], 'dans l arbre des interactions')
	T.assertTrue(npc:getCanInteract() and npc:canPlayerInteract())
	T.assertEqual(options_(), 'Finish off')
	npc:getInteractOptions(player, true).options[1].interact(npc, player)
	T.assertTrue(asked == npc, 'le geste du jeu')
	T.assertEqual(options_(), '')
	player.state = nil -- geste interrompu, puis il se relève
	frame()
	T.assertEqual(options_(), 'Finish off')
	frame(60)
	T.assertFalse(downed.isDown(npc))
	T.assertEqual(options_(), '')
	T.assertEqual(tree[npc], nil)
	downed.drop(npc, 3)
	frame(4)
	T.assertEqual(options_(), 'Finish off')
	npc:onHitMelee(player, 40, DAMAGE.MELEE)
	T.assertFalse(npc.dead or npc.unconscious or npc.IN_DEATH_QUEUE, 'la crosse blesse')
	frame(4)
	npc:onHitMelee(player, 40, DAMAGE.MELEE)
	T.assertTrue(npc.dead or npc.IN_DEATH_QUEUE, 'le second coup tue')
	step(0.1)
	T.assertTrue(npc.dead)
	frame()
	T.assertEqual(options_(), '', 'un cadavre ne propose rien')
	anim.quadOf, bite.free = quadOf, free
	stomp.reset()
	downed.reset()
end)

-- ---------------------------------------------------------------------------
-- Corps au corps avec un rampant : le vrai rayon du jeu, contre des cercles comme Box2D
-- ---------------------------------------------------------------------------
local function circleHit(cx, cy, r, x1, y1, x2, y2)
	local sx, sy, dx, dy = x1 - cx, y1 - cy, x2 - x1, y2 - y1
	local b, c, rr = sx * sx + sy * sy - r * r, sx * dx + sy * dy, dx * dx + dy * dy
	local sigma = c * c - rr * b
	if sigma < 0 or rr < 1e-9 then return nil end
	local a = -(c + math.sqrt(sigma))
	return a >= 0 and a <= rr and a / rr or nil -- parti de l'intérieur : rien, comme Box2D
end

local function duel(distance)
	local crawl_hitbox, anim = require('scripts/crawl_hitbox'), require('scripts/zombie_anim')
	play(false)
	noise.emit = function() end
	local shapes = {}
	local function fixture(owner, r)
		local f = { x = 0, y = 0, r = r, owner = owner }
		f.getUserData, f.setUserData = function() return owner end, function() end
		f.isSensor, f.setSensor = function(self) return self.sensor == true end, function(self, on) self.sensor = on end
		f.getFilterData, f.setFilterData = function() return 4, 0, 0 end, function() end
		f.getShape = function(self) return { setPoint = function(_, x, y) self.x, self.y = x, y end } end
		f.destroy = function(self) self.gone = true end
		shapes[#shapes + 1] = f
		return f
	end
	local tree = {}
	local function fighter(x, look)
		local who = spawn('normal', x)
		local main = fixture(who, 8)
		who.fixture, who.getFixture = main, function() return main end
		who.body = { getAngle = function() return 0 end, getMass = function() return 1 end, setMass = function() end,
			getPosition = function() return who.x, who.y end, setPosition = function() end }
		who.getCenter = function(self) return self.x, self.y end
		who.getMeleePosition = who.getCenter
		who.viewAngle, who.getViewAngle = look, function() return look end
		who.getViewAngleRad = function() return math.rad(look) end
		who.physics = { rayCast = function(_, x1, y1, x2, y2, seen)
			for _, f in ipairs(shapes) do
				local at = not f.gone and circleHit(f.owner.x + f.x, f.owner.y + f.y, f.r, x1, y1, x2, y2)
				if at then seen(f, x1 + (x2 - x1) * at, y1 + (y2 - y1) * at, 0, 0, at) end
			end
		end }
		who.quadtree = { query = function() return { tree[1], tree[2] } end }
		-- entity.lua les prend dans world.lua, chargé après elle ici
		who.resolveHeight, who.P_CATEGORY = _G.world.genericResolveHeight, _G.world.PHYS_CATEGORIES.NPC
		who.getVirtualHeight = function() return 190 end
		assert(type(who.resolveHeight) == 'function' and type(_G.world.BITMASK_SOLID) == 'number')
		tree[#tree + 1] = who
		return who
	end
	local hero, crawler = fighter(0, 0), fighter(distance, 180)
	table.remove(controller.zombies, 1)
	crawler.__dsMaim = 'crawl'
	player = hero
	crawl_hitbox.update(0.02, controller.zombies, { newCircleShape = function() return {} end,
		newFixture = function() return fixture(crawler, crawl_hitbox.RADIUS) end })
	T.assertEqual(crawl_hitbox.count(crawler), 2)
	return hero, crawler, crawl_hitbox, anim
end

T.test('rampant : ses zones de tir n arrêtent ni ses coups, ni ceux du joueur contre lui', function()
	for _, distance in ipairs({ 14, 22, 26, 31 }) do
		local hero, crawler, crawl_hitbox, anim = duel(distance)
		local struck
		hero.onHitMelee = function(_, attacker) struck = attacker end
		crawler:_performMelee()
		T.assertTrue(struck == crawler, 'il blesse le joueur à ' .. distance .. ' px')
		anim.update(controller, 0.02) -- enveloppe la recherche du joueur
		T.assertTrue(hero:findMeleeAttackTarget() == crawler, 'le joueur le touche à ' .. distance .. ' px')
		-- et les zones redeviennent touchables par les balles
		local shot = 0
		hero.physics:rayCast(0, 0, distance, 0, function(f) if f.owner == crawler and not f:isSensor() then shot = shot + 1 end end)
		T.assertTrue(shot >= 1)
		anim.reset()
		crawl_hitbox.reset()
	end
end)

T.test('rampant : il voit le joueur en face de lui, et le joueur peut agir sur lui', function()
	for _, distance in ipairs({ 40, 120, 300 }) do
		local hero, crawler, crawl_hitbox, anim = duel(distance)
		crawler.isWithinView = function() return true end
		local state = crawler:getState()
		T.assertEqual(debug.getinfo(state._checkVision, 'S').linedefined, 532, 'la vraie vue du jeu (state.lua)')
		local seen, clear = state:_checkVision(hero)
		T.assertTrue(seen == hero and clear == true, 'il voit le joueur à ' .. distance .. ' px')
		local hit = hero:runGenericRaycast(0, 0, distance, 0, crawler, _G.world.BITMASK_SOLID, hero)
		T.assertTrue(hit.fixture == crawler:getFixture(), 'le rayon du joueur annonce sa zone d origine')
		T.assertTrue(hit.x < distance - crawl_hitbox.RADIUS, 'arrêté là où le corps commence')
		anim.reset()
		crawl_hitbox.reset()
	end
end)

T.run()
