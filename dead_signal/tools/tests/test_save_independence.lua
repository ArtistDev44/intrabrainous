-- DEAD SIGNAL — une sauvegarde faite avec le mod se recharge sans lui.
--
-- Réels ici (bytecode extrait) : actor.new, goon.init/save/load, world.saveObjectsData,
-- saveNPCData et addNPC, objects/blood_splatter, le lecteur de musique du jeu.
-- Imités : la physique, la grille, les états du goon. « Sans le mod » : ses
-- inscriptions (classes, niveau, sang, playlist) sont retirées des tables du jeu,
-- comme après une désinstallation ou un redémarrage du jeu.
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
local wave_bonus = require('scripts/wave_bonus')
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
-- Les classes du jeu enchaînent les appels : un appel rend alors un objet inerte.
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
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/classify', 'game/entity',
	'game/npc_alertness_states', 'game/objects/objects', 'game/objects/map_object',
	'game/objects/generic_object', 'game/objects/map_decor', 'game/objects/blood_droplet',
	'game/objects/blood_splatter', 'game/noise', 'game/actors/states/npc_states',
	'game/actors/states/state', 'game/actors/states/base_goon_state', 'game/actor',
	'game/world/world', 'game/music/music_playback_thread_handler' }) do
	-- world.lua s'arrête après ses fonctions, sur une ressource graphique absente.
	pcall(realRequire, name)
end
chained = true
local GOON, BLOOD = actor.registeredByID.goon, objects.registeredByID.blood_splatter
local createObject = objects.create
objects.create = function(class)
	return objects.registeredByID[class] and createObject(class) or inert(class)
end
actor._initHitbox = function() return inert('corps'), inert('forme'), inert('fixture') end
actor.runGenericRaycastNoObject = function(self) return { x = self.x, y = self.y } end
GOON.initGenericStates, GOON.setState = function() end, function() end
GOON.state = inert('etat')
GOON.getState = function(self) return self.state end
GOON.getStateObject = GOON.getState
GOON.verifyUnarmed, GOON.verifyArmed = function() end, function() end
local grid = inert('grille')
grid.getTileSize = function() return 16, 16 end
grid.worldToGrid = function(_, x, y) return math.floor(x / 16), math.floor(y / 16) end
grid.gridToWorld = function(_, x, y) return x * 16, y * 16 end
grid.coordToIndex = function() return 1 end

musicPlayback.sendIn, musicPlayback.sendInWait = function() end, function() end

local player = nil
_G.getPlayerActor = function() return player end
events.addDirectReceiver, events.removeDirectReceiver = function() end, function() end
game.getObjectByID = function(id) return game.objectsByID[id] end
game.addObjectIDLink = function(id, object) game.objectsByID[id] = object end
game.removeObjectIDLink = function(id) game.objectsByID[id] = nil end
game.updateDynamicObjects = function() end

--- Un world tel que world.new le prépare : une liste par classe déjà inscrite.
local function newWorld()
	local world = setmetatable({}, _G.world.mtindex)
	for _, key in ipairs({ 'npcs', 'fighterNPCs', 'npcsByClass', 'activeNPCs', 'activeNPCsRR',
		'objectsToRemove', 'objectsToReset', 'saveObjectDataBySMI', 'mapObjectDataBySMI' }) do world[key] = {} end
	for _, class in ipairs(actor.mapListable) do world.npcsByClass[class:getClassID()] = {} end
	world.getPathfindingGrid = function() return grid end
	world.getFloorTileGrid, world.getObjectGrid = world.getPathfindingGrid, world.getPathfindingGrid
	for name in pairs(_G.world) do
		if name:match('^get%a*QuadTree$') then world[name] = function() return inert('arbre') end end
	end
	world.addActiveNPC = function(self, npc) self.activeNPCs[#self.activeNPCs + 1] = npc end
	world.objectPartitionManager, world.decorQuadTree = inert('partitions'), inert('arbre')
	world.addDecorEntity, world.objects = function() end, {}
	world.addObject = function(self, object) self.objects[#self.objects + 1] = object end
	world.getMapID = function() return 'iv2_map6' end
	game.worldObject, game.objectsByID = world, {}
	actor.INSTANTIATED_OBJECTS = {}
	return world
end

--- Ce que bitser garde : des données, ni fonctions ni objets du moteur.
local function onDisk(value)
	if type(value) ~= 'table' then return type(value) ~= 'function' and value or nil end
	if getmetatable(value) == meta then return nil end
	local copy = {}
	for k, v in pairs(value) do copy[k] = onDisk(v) end
	return copy
end

--- Fait taire le mod : le jeu n'a plus que ses propres tables pendant `fn`.
local registries = { actor.registeredByID, actor.registered, actor.mapListable,
	objects.classIDMap, objects.allCountedClasses, GOON.EXPERIENCE_LEVELS, GOON.EXPERIENCE_CONFIG,
	BLOOD.types, BLOOD.typesByID, musicPlayback.PLAYLISTS, musicPlayback.PLAYLISTS_BY_ID }
local vanilla = {}
for i, registry in ipairs(registries) do
	vanilla[i] = {}
	for k in pairs(registry) do vanilla[i][k] = true end
end
local function withoutMod(fn)
	local removed = {}
	for i, registry in ipairs(registries) do
		removed[i] = {}
		for k, v in pairs(registry) do if not vanilla[i][k] then removed[i][k] = v end end
		for k in pairs(removed[i]) do registry[k] = nil end
	end
	local ok, err = pcall(fn)
	for i, registry in ipairs(registries) do
		for k, v in pairs(removed[i]) do registry[k] = v end
	end
	if not ok then error(err, 0) end
end

local function saveNPCs(world)
	local groups = {}
	world:saveObjectsData(groups, world.npcs, world.saveNPCData)
	return onDisk(groups)
end

--- La boucle de world:load (world.lua:4665, pc 99-131).
local function loadNPCs(world, groups)
	local loaded = {}
	for _, group in ipairs(groups) do
		for _, data in ipairs(group.data) do
			local npc = actor.new(group.class)
			npc:load(data)
			world:addNPC(npc)
			loaded[#loaded + 1] = npc
		end
	end
	return loaded
end

local function spawn(world, category)
	local npc = actor.new(config.zombies[category].class)
	npc:assignID()
	zombie_types.applyExperienceLevel(npc)
	npc.animVar = 'ds_zombie_' .. category
	zombie_types.ensureWorldNPCLists(npc, world)
	world:addNPC(npc)
	return npc
end

-- ---------------------------------------------------------------------------
-- Tests
-- ---------------------------------------------------------------------------
T.test('témoin : un goon du jeu passe par la sauvegarde sans le mod', function()
	local world = newWorld()
	local goon = actor.new('goon')
	goon:assignID()
	world:addNPC(goon)
	local saved = saveNPCs(world)
	withoutMod(function() T.assertEqual(#loadNPCs(newWorld(), saved), 1) end)
end)

T.test('les zombies de la horde se rechargent sans le mod', function()
	zombie_types.register()
	local world = newWorld()
	for _, category in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }) do
		spawn(world, category)
	end
	local saved = saveNPCs(world)
	withoutMod(function()
		local loaded = loadNPCs(newWorld(), saved)
		T.assertEqual(#loaded, 6)
		for _, npc in ipairs(loaded) do T.assertEqual(npc.class, 'goon') end
	end)
end)

T.test('un zombie rechargé garde sa catégorie, et son nom n est pas repris', function()
	local world = newWorld()
	spawn(world, 'tank')
	local saved = saveNPCs(world)
	world = newWorld()
	local tank = loadNPCs(world, saved)[1]
	T.assertEqual(global_mode.knownCategory(tank), 'tank')
	local other = spawn(world, 'tank')
	T.assertTrue(other.id ~= tank.id, 'deux zombies nommés ' .. tostring(tank.id))
	T.assertEqual(game.getObjectByID(tank.id), tank)
end)

T.test('niveau recommencé : le zombie garde son niveau DS_ZOMBIE', function()
	local world = newWorld()
	local npc = spawn(world, 'normal')
	npc:load(saveNPCs(world)[1].data[1])
	T.assertEqual(npc.expLevel, zombie_types.expLevelID)
end)

T.test('jeu relancé : une ancienne sauvegarde (classe et sang du mod) se charge', function()
	-- Écrite avant ce correctif, telle que lue dans une vraie sauvegarde du 24/12.
	local world = newWorld()
	spawn(world, 'sprinter')
	local old = saveNPCs(world)
	old[1].class, old[1].data[1].expLevel = config.zombies.sprinter.class, zombie_types.expLevelID
	-- la première flaque du mod reste le deuxième type ; les autres formes viennent après
	local blood = { type = 2, progress = 1 }
	T.assertTrue(BLOOD.types and BLOOD.types[2] == BLOOD.typesByID[zombie_types.bloodTypeID],
		'sang du mod en deuxième type')

	-- Nouveau processus : rien d'inscrit, un world déjà créé, puis le mutator démarre.
	withoutMod(function()
		zombie_types.registered, zombie_types.bloodRegistered = nil, false
		zombie_types.expLevelID = nil
		world = newWorld()
		controller.started = false
		controller.start()
		-- Le compteur de niveaux du jeu ne se rembobine pas ici ; en jeu il repart.
		old[1].data[1].expLevel = zombie_types.expLevelID
		T.assertEqual(#loadNPCs(world, old), 1)
		createObject('blood_splatter'):_loadSplat(blood)
		controller.stop()
	end)
end)

T.test('le sang vert n est jamais écrit dans la sauvegarde', function()
	local world = newWorld()
	local npc = spawn(world, 'normal')
	T.assertTrue(zombie_types.bloodRegistered)
	controller.bloodSplats = {}
	local splat = controller:createZombieBlood(npc, npc.createBlood, 'death_1_blood', 0, 0)
	T.assertTrue(splat ~= nil, 'un splat est bien créé')
	T.assertTrue(splat.typeIndex >= 2, 'une des flaques du mod')
	local groups = {}
	world:saveObjectsData(groups, { splat }, world.saveObjectData)
	withoutMod(function()
		for _, group in ipairs(groups) do
			for _, data in ipairs(group.data) do
				createObject(group.class):_loadSplat(data)
			end
		end
	end)
	T.assertEqual(#groups, 0)
end)

T.test('la musique du niveau est notée dans la sauvegarde, pas la nôtre', function()
	local levelID = musicPlayback.PLAYLISTS.IV2_10_SIDE
	musicPlayback:registerPlaylist({ name = 'ds_ambience', contents = {} })
	local ours = musicPlayback.PLAYLISTS.ds_ambience
	local sent = {}
	musicPlayback.sendInWait = function(_, _, id) sent[#sent + 1] = id end
	musicPlayback:setPlaylistCollection(levelID)
	T.assertTrue(global_mode.applyAmbiance())
	T.assertEqual(sent[2], ours, 'notre ambiance est bien demandée')
	local saved = onDisk(musicPlayback:save())
	withoutMod(function() musicPlayback:load(saved) end)
	T.assertEqual(saved.playlistID, levelID)
	T.assertEqual(saved.playlistName, 'IV2_10_SIDE')

	-- Reprise d'une ancienne sauvegarde : notre numéro n'est pas réécrit.
	musicPlayback:load({ playlistID = ours, playlistName = 'ds_ambience' })
	global_mode.applyAmbiance()
	withoutMod(function() musicPlayback:load(onDisk(musicPlayback:save())) end)
end)

T.test('Vagues seules : les zombies rechargés sont repris, les ennemis humains non', function()
	local world = newWorld()
	spawn(world, 'spitter')
	local human = actor.new('goon')
	human:assignID()
	world:addNPC(human)
	local saved = saveNPCs(world)
	world = newWorld()
	loadNPCs(world, saved)
	player = inert('joueur')
	controller.features = { waves = true }
	controller.rng = T.makeRng(1)
	controller.zombies, controller.spawnPoints = {}, {}
	local collect, attach = controller.collectSpawnPoints, wave_bonus.attach
	controller.collectSpawnPoints = function(self) self.spawnPoints = { { x = 1, y = 1 } } end
	wave_bonus.attach = function() end
	local ok, err = pcall(controller.startQuarantineMode, controller, 'iv2_map6')
	controller.collectSpawnPoints, wave_bonus.attach, player = collect, attach, nil
	T.assertTrue(ok, tostring(err))
	T.assertEqual(#controller.zombies, 1)
	T.assertEqual(controller.zombies[1].category, 'spitter')
end)

T.run()
