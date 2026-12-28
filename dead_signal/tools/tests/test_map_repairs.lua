-- DEAD SIGNAL — portes des cartes livrées dans une ancienne sauvegarde (scripts/map_repairs.lua),
-- avec le VRAI code des portes du jeu et les vraies cartes.
--
-- Réels ici : objects/door et keycard_door, entity (loadRuntime, saveRuntime, reset, remove), la liste
-- d'objets du monde (world.addObject, removeObject, getMapObjectData). Imités : le moteur
-- physique, les images et la grille. Chargement dans l'ordre de world.lua:4452 et 4665.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/objects/door.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
local map_repairs = require('scripts/map_repairs')
local log = require('scripts/log')
package.path = package.path .. ';' .. ROOT .. '?.lua'

-- Les cartes, décompressées par Python (LuaJIT n'a pas zlib) puis lues par le jeu.
_G.love = { filesystem = {}, math = {}, data = {} }
local bitser = require('engine/bitser')
_G.love = nil
local MAPS = {}
for _, name in ipairs({ 'antidote', 'quarantine' }) do
	local pipe = io.popen(([[python3 -c "import sys, zlib; sys.stdout.buffer.write(zlib.decompress(open('../../files/maps/%s.gdsmap', 'rb').read()))"]]):format(name))
	local doors = {}
	for _, group in ipairs(bitser.loads(pipe:read('*a')).objects) do
		if group.class == 'door' or group.class == 'keycard_door' then
			for _, data in ipairs(group.data) do doors[#doors + 1] = { class = group.class, data = data } end
		end
	end
	pipe:close()
	MAPS[name] = doors
end

-- Environnement : tout global absent devient un objet inerte, nul en calcul.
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
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
mapEditor.isActive = function() return false end
local QUAD = { w = 48, h = 6, quad = inert('quad') }
quadLoader.getQuadStructure = function() return QUAD end
quadLoader.getQuadObjectStructure = quadLoader.getQuadStructure
_G.npcAlertnessStates = { STATES = { IDLE = 1, SUSPICION = 2, SUSPICIOUS = 2, ALERT = 3, COMBAT = 4 } }
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/classify', 'game/entity', 'game/objects/objects',
	'game/objects/map_object', 'game/objects/generic_object', 'game/objects/map_decor', 'game/noise',
	'game/actors/states/npc_states', 'game/actors/states/state', 'game/actors/states/base_goon_state',
	'game/actors/states/idle', 'game/actors/states/suspicion', 'game/actors/states/alert', 'game/actor',
	'game/objects/door', 'game/objects/keycard_door' }) do
	realRequire(name)
	if name == 'game/objects/objects' then
		-- Classes non chargées ici : un identifiant de remplacement par nom.
		local getClassID = objects.getClassID
		objects.getClassID = function(class) return getClassID(class) or 'absente.' .. tostring(class) end
	end
end
pcall(realRequire, 'game/world/world') -- s'arrête à ses dernières lignes, faute de modules : ses fonctions sont là
local WORLD = _G.world
for _, name in ipairs({ 'addObject', 'removeObject', 'getObjects', 'getMapObjectData', 'attemptAddResetableObject' }) do
	T.assertTrue(type(rawget(WORLD, name)) == 'function', name)
end

local function makeBody()
	local body = { angle = 0, x = 0, y = 0 }
	function body:getAngle() return self.angle end
	function body:setAngle(a) self.angle = a end
	function body:getPosition() return self.x, self.y end
	function body:setPosition(x, y) self.x, self.y = x, y end
	function body:getType() return 'static' end
	return setmetatable(body, { __index = function() return function() end end })
end
game.initHitbox = function() return makeBody(), inert('hitbox'), makeBody() end
for _, name in ipairs({ 'newBody', 'newFixture' }) do love.physics[name] = function() return makeBody() end end

local lights, logged, obstacles
shadowMapping.makeLightsRender = function(_, x, y) lights[#lights + 1] = { x, y } end
log.write = function(text) logged[#logged + 1] = text end

-- Un monde avec ses listes d'objets, tenues par le vrai code.
local function makeWorld(mapObjects, saved)
	local w = setmetatable({ objects = {}, objectsByClass = {}, seenSMI = {}, mapObjectDataBySMI = {}, saveObjectDataBySMI = {},
		objectsToReset = {}, objectsToRemove = {}, objectsToCreate = {}, objectsToCreateMap = {} }, { __index = function(_, key)
		for _, name in ipairs({ 'addObject', 'removeObject', 'getObjects', 'getMapObjectData', 'attemptAddResetableObject' }) do
			if key == name then return rawget(WORLD, name) end
		end
		return function() return inert(key) end
	end })
	setmetatable(w.objectsByClass, { __index = function(t, k) local list = {} rawset(t, k, list) return list end })
	w.getPhysics = function() return inert('physique') end
	w.removeObstacle = function() obstacles = obstacles + 1 end
	-- La grille, au plus court : une porte occupe la place où est son battant (world.lua:3088).
	w.updatePathfindingGrid = function(_, _, _, _, _, door) door.cells = door:getPFGridUpdateIndexes() end
	for _, entry in ipairs(mapObjects) do w.mapObjectDataBySMI[entry.data.id] = entry.data end
	for _, entry in ipairs(saved or {}) do w.saveObjectDataBySMI[entry.data.id] = entry.data end
	lights, logged, obstacles = {}, {}, 0
	game.worldObject = w
	return w
end

local function place(w, class, data, runtime)
	local door = setmetatable({}, objects.getClassData(class).mtindex)
	door:init()
	door.buildPFGridIndexLists = function(self) return { self.body:getPosition() } end
	if runtime then door:loadRuntime(data) else door:load(data) end
	door:onPlacedIntoMap()
	door:postLoad()
	return door
end

--- Partie neuve : chaque porte vient de la carte.
local function fresh(mapObjects)
	local w = makeWorld(mapObjects)
	for _, entry in ipairs(mapObjects) do place(w, entry.class, entry.data, false) end
	return w
end

--- Partie rechargée (world.lua:4452) : un objet que la carte connaît la relit, sinon il vient de la sauvegarde.
local function reload(mapObjects, saved)
	local w = makeWorld(mapObjects, saved)
	for _, entry in ipairs(saved) do place(w, entry.class, entry.data, w.mapObjectDataBySMI[entry.data.id] ~= nil) end
	return w
end

local function saveAll(w)
	local list = {}
	for i, door in ipairs(w.objects) do
		if door.canSave ~= false then list[#list + 1] = { class = door.class, data = door:saveRuntime() } end
	end
	return list
end

--- Les mêmes portes avant le changement de charnière : mêmes cadres, battant dans l'autre sens.
local function oldHinges(mapObjects)
	local old = {}
	for i, entry in ipairs(mapObjects) do
		local data = {}
		for k, v in pairs(entry.data) do data[k] = v end
		local flipped = data.closedRotation == -180 and { 0, 90 } or data.closedRotation == 90 and { -90, 0 }
		if flipped then
			data.closedRotation, data.openRotation = flipped[1], flipped[2]
			data.angle = math.rad(data.closedRotation)
		end
		old[i] = { class = entry.class, data = data, flipped = flipped and true or false }
	end
	return old
end

--- Distance entre le milieu du battant et le milieu de son cadre : 0 porte fermée à sa place.
local function offset(door, frame)
	local x, y = door.body:getPosition()
	return math.sqrt((x - frame.initX) ^ 2 + (y - frame.initY) ^ 2)
end
local function byID(w)
	local list = {}
	for _, door in ipairs(w.objects) do list[door.id] = door end
	return list
end
-- Portes à charnière retournée, comptées sur la carte livrée : leur liste exacte est fixée par
-- ds_test_antidote_stable.py (RETOURNEES), elle change avec la disposition des portes.
local COUNT, FLIPPED = {}, {} -- FLIPPED : identifiants des portes ordinaires retournées d'ANTIDOTE
for name, doors in pairs(MAPS) do
	COUNT[name] = 0
	for _, entry in ipairs(oldHinges(doors)) do
		if entry.flipped then
			COUNT[name] = COUNT[name] + 1
			if name == 'antidote' and entry.class == 'door' then FLIPPED[#FLIPPED + 1] = entry.data.id end
		end
	end
end
assert(COUNT.antidote >= 3 and COUNT.quarantine == 4 and #FLIPPED >= 2, 'portes retournées : ' .. COUNT.antidote)

T.test('partie neuve : toutes les portes sont dans leur cadre, rien à corriger', function()
	for name, doors in pairs(MAPS) do
		local w = fresh(doors)
		for _, door in ipairs(w.objects) do T.assertTrue(offset(door, w.mapObjectDataBySMI[door.id]) < 0.01, door.id) end
		T.assertEqual(map_repairs.apply(w, name), 0, name)
		T.assertEqual(#w.objects, #doors)
		T.assertEqual(#logged + #lights, 0)
	end
end)

T.test('ancienne sauvegarde : chaque porte retournée revient dans son cadre, les autres ne bougent pas', function()
	for name, doors in pairs(MAPS) do
		local old = oldHinges(doors)
		local w = reload(doors, saveAll(fresh(old)))
		local list, flipped = byID(w), 0
		for _, entry in ipairs(old) do
			local away = offset(list[entry.data.id], entry.data)
			if entry.flipped then flipped = flipped + 1 end
			-- Ce que fait le jeu seul : la porte retournée se ferme à côté, une largeur de porte plus loin.
			T.assertTrue(entry.flipped and math.abs(away - 48) < 0.01 or away < 0.01, entry.data.id .. ' à ' .. away)
		end
		T.assertEqual(flipped, COUNT[name])
		T.assertEqual(map_repairs.apply(w, name), flipped)
		for _, entry in ipairs(doors) do
			local door = list[entry.data.id]
			T.assertTrue(offset(door, entry.data) < 0.01, entry.data.id)
			T.assertTrue(math.abs(door.x - entry.data.initX) + math.abs(door.y - entry.data.initY) < 0.01, 'position ' .. entry.data.id)
			T.assertTrue(math.cos(door.body:getAngle() - math.rad(entry.data.closedRotation)) > 0.999, 'angle ' .. entry.data.id)
			T.assertTrue(math.abs(door.cells[1] - entry.data.initX) + math.abs(door.cells[2] - entry.data.initY) < 0.01, 'grille ' .. entry.data.id)
		end
		T.assertEqual(#lights, flipped, 'les lampes proches refont leur ombre')
		T.assertEqual(map_repairs.apply(w, name), 0, 'une seule fois')
		-- La partie enregistrée ensuite est saine : le jeu seul la relit bien.
		local again = reload(doors, saveAll(w))
		T.assertEqual(map_repairs.apply(again, name), 0)
	end
end)

T.test('retour à la dernière sauvegarde : le jeu remet l ancien angle, la correction repasse', function()
	local doors = MAPS.antidote
	local saved = saveAll(fresh(oldHinges(doors)))
	local w = reload(doors, saved)
	map_repairs.apply(w, 'antidote')
	for _, door in ipairs(w.objects) do door:reset(w.saveObjectDataBySMI[door.id]) end
	T.assertEqual(map_repairs.apply(w, 'antidote'), COUNT.antidote)
	for _, door in ipairs(w.objects) do
		T.assertTrue(offset(door, w.mapObjectDataBySMI[door.id]) < 0.01, door.id)
		local waiting = rawget(door, '_curAng') -- reset le garde sans le rejouer
		T.assertTrue(not waiting or math.cos(waiting - door.closedRotationRad) > 0.999, 'ancien angle en attente : ' .. door.id)
	end
end)

T.test('porte ouverte ou en mouvement : laissée telle quelle', function()
	local doors = MAPS.antidote
	local saved = saveAll(fresh(oldHinges(doors)))
	for _, entry in ipairs(saved) do
		if entry.data.id == FLIPPED[1] then entry.data.opened, entry.data.curAng = true, math.rad(90) end
		if entry.data.id == FLIPPED[2] then entry.data.moving, entry.data.curAng = true, math.rad(40) end
	end
	local w = reload(doors, saved)
	local list = byID(w)
	local first, second = list[FLIPPED[1]], list[FLIPPED[2]]
	local before = { first.body:getAngle(), second.body:getAngle() }
	T.assertEqual(map_repairs.apply(w, 'antidote'), COUNT.antidote - 2)
	T.assertEqual(first.body:getAngle(), before[1])
	T.assertEqual(second.body:getAngle(), before[2])
	T.assertEqual(first.opened, true)
end)

T.test('porte que la carte n a plus : retirée pour de bon, jamais remise par le jeu', function()
	local doors = MAPS.antidote
	local old = oldHinges(doors)
	-- La carte reconstruite a de nouveau une porte door_u_2 : on prend un identifiant qu'elle n'a pas.
	for _, entry in ipairs(doors) do T.assertTrue(entry.data.id ~= 'door_u_999') end
	local gone = {}
	for k, v in pairs(old[1].data) do gone[k] = v end
	gone.id, gone.SMI, gone.initX, gone.initY, gone.x, gone.y = 'door_u_999', 999999, 312, 2520, 312, 2520
	table.insert(old, 2, { class = 'door', data = gone })
	local w = reload(doors, saveAll(fresh(old)))
	local door = byID(w).door_u_999
	T.assertTrue(door ~= nil and door._isValid, 'le jeu seul la garde')
	T.assertTrue(w:getMapObjectData('door_u_999') ~= nil, 'le jeu la trouve dans la sauvegarde')
	T.assertEqual(map_repairs.apply(w, 'antidote'), COUNT.antidote + 1)
	T.assertEqual(byID(w).door_u_999, nil)
	T.assertEqual(door._isValid, false)
	T.assertEqual(obstacles, 1)
	T.assertEqual(#w.objects, #doors)
	T.assertEqual(#w.objectsToCreate, 0, 'rien à recréer au prochain retour')
	for _, entry in ipairs(saveAll(w)) do T.assertTrue(entry.data.id ~= 'door_u_999') end
end)

T.test('autre carte : aucune porte touchée ; une panne est notée, jamais transmise', function()
	local doors = MAPS.antidote
	local w = reload(doors, saveAll(fresh(oldHinges(doors))))
	T.assertEqual(map_repairs.apply(w, 'iv2_map6'), 0)
	T.assertEqual(#logged, 0)
	w.objects[1].postLoad = function() error('cassé') end
	w.objects[1].body:setAngle(1)
	map_repairs.apply(w, 'antidote')
	T.assertTrue(table.concat(logged):find('ERREUR') ~= nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
