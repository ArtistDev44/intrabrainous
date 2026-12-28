-- DEAD SIGNAL — décor militaire (scripts/world_art.lua) avec le VRAI code du jeu.
--
-- Réels ici : quad_loader, spritesheet_parser, map_obstacle, map_decor, invisible_wall_seethrough,
-- bullet, world (catégories physiques). Imités : l'image, le moteur physique, l'affichage.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local ROOT, MOD = '../../../_reference/game_extracted/', '../../files'
local probe = io.open(ROOT .. 'game/objects/map_obstacle.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
local world_art = require('scripts/world_art')
local log = require('scripts/log')
package.path = package.path .. ';' .. ROOT .. '?.lua'

-- Environnement : tout global absent devient un objet inerte, nul en calcul (comme test_map_repairs.lua).
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	if key ~= nil then rawset(t, key, value) end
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
_G.bit = realRequire('bit')

-- Le disque : comme cache.newImage et love.filesystem.read, une image absente est une erreur.
local images, worldImages = 0, 0
cache.newImage = function(path)
	local file = assert(io.open(path, 'rb'), 'Could not open file ' .. path)
	file:close()
	images = images + 1
	if path:find('ds_world', 1, true) then worldImages = worldImages + 1 end
	local image = inert('image ' .. path)
	image.getDimensions = function() return 512, 394 end
	image.getWidth, image.getHeight = function() return 512 end, function() return 394 end
	return image
end
cache.getImageID = function() return 1 end
love.filesystem.read = function(path)
	local file = assert(io.open(path, 'rb'))
	local text = file:read('*a')
	file:close()
	return text
end
love.graphics.newQuad = function(x, y, w, h) return { x = x, y = y, w = w, h = h, getViewport = function() return x, y, w, h end } end
mapEditor.isActive = function() return false end

for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/classify', 'engine/quad_loader', 'engine/spritesheet_parser' }) do
	realRequire(name)
end
for _, name in ipairs({ 'bs_objects', 'bs_effects' }) do -- comme game/textures.lua
	spritesheetParser:parse(ROOT .. 'textures/spritesheets/' .. name)
end
pcall(realRequire, 'game/world/world') -- s'arrête à ses dernières lignes, faute de modules : ses catégories sont là
for _, name in ipairs({ 'game/entity', 'game/objects/objects', 'game/objects/map_object', 'game/objects/generic_object', 'game/objects/map_decor',
	'game/objects/map_obstacle', 'game/objects/invisible_wall', 'game/objects/invisible_wall_seethrough', 'game/objects/buffer_object', 'game/objects/bullet' }) do
	realRequire(name)
end

local function makeBody(_, w, h)
	local body = { angle = 0, x = 0, y = 0, w = w, h = h }
	function body:getAngle() return self.angle end
	function body:setAngle(a) self.angle = a end
	function body:getPosition() return self.x, self.y end
	function body:setPosition(x, y) self.x, self.y = x, y end
	return setmetatable(body, { __index = function() return function() end end })
end
game.initObstruction = function(...) return makeBody(...), inert('forme'), makeBody(...) end
spriteBatchController.newSpriteBatch = function() return inert('lot'), inert('conteneur') end
game.worldObject.getPhysics = function() return inert('physique') end
game.worldObject.createLightObstacle = function() return makeBody(), inert('forme'), makeBody() end

local logged = {}
log.write = function(text) logged[#logged + 1] = text end
--- Un de ces messages a-t-il été noté ? Les soldats morts écrivent aussi les leurs.
local function said(text)
	for i = #logged, 1, -1 do
		if logged[i]:find(text, 1, true) then return true end
	end
	return false
end

--- Objet du jeu créé puis posé comme à l'ouverture d'une carte.
local function place(class, data)
	local object = setmetatable({}, objects.getClassData(class).mtindex)
	object:init()
	object:load(data)
	object:onPlacedIntoMap()
	return object, object.body
end
local function tank(angle)
	local w, h = 90, 172
	return { id = 'map_obstacle_u_1', SMI = 1, quad = 'ds_tank', x = 1000 - w / 2, y = 600 - h / 2, z = 0,
		w = w, h = h, angle = angle, depth = 50, virtualHeight = 230 }
end

T.test('planche absente : notée, sans erreur ; le vrai obstacle prend l image de secours', function()
	T.assertFalse(world_art.load('dossier/inexistant'))
	T.assertTrue(said('ERREUR planche ds_world'), tostring(logged[#logged]))
	local object = place('map_obstacle', tank(0))
	T.assertEqual(object.quad, 'missing_object_quad')
	T.assertEqual(object.hitboxW, 32, 'collision réduite à celle de l image de secours')
end)

T.test('planche présente : toutes les images et toutes les boîtes, lues une seule fois', function()
	worldImages = 0
	T.assertTrue(world_art.load(MOD), tostring(logged[#logged]))
	T.assertTrue(world_art.load(MOD))
	T.assertEqual(worldImages, 1, 'planche du décor lue une seule fois')
	local sizes = objects.registeredByID.map_obstacle.sizeOverride
	T.assertEqual(sizes.Car_1[1], 42, 'les boîtes du jeu restent')
	for quad, box in pairs(world_art.BOXES) do
		local found = quadLoader.allQuads[quad]
		T.assertTrue(found ~= nil, quad)
		T.assertTrue(box[1] <= found.w and box[2] <= found.h, quad .. ' : boîte plus grande que son image')
		T.assertEqual(sizes[quad], box, quad)
	end
end)

T.test('métro : la planche ds_metro et les boîtes de ses obstacles', function()
	T.assertTrue(world_art.load(MOD), tostring(logged[#logged]))
	local sizes = objects.registeredByID.map_obstacle.sizeOverride
	for quad, box in pairs(world_art.METRO_BOXES) do
		local found = quadLoader.allQuads[quad]
		T.assertTrue(found ~= nil, quad)
		T.assertTrue(box[1] <= found.w and box[2] <= found.h, quad .. ' : boîte plus grande que son image')
		T.assertEqual(sizes[quad], box, quad)
	end
end)

T.test('horreur : la planche ds_horror et les boîtes de ses obstacles', function()
	T.assertTrue(world_art.load(MOD), tostring(logged[#logged]))
	local sizes = objects.registeredByID.map_obstacle.sizeOverride
	local count = 0
	for quad, box in pairs(world_art.HORROR_BOXES) do
		local found = quadLoader.allQuads[quad]
		T.assertTrue(found ~= nil, quad)
		T.assertTrue(box[1] <= found.w and box[2] <= found.h, quad .. ' : boîte plus grande que son image')
		T.assertEqual(sizes[quad], box, quad)
		count = count + 1
	end
	T.assertTrue(count > 20, 'boîtes : ' .. count)
	T.assertTrue(quadLoader.allQuads.ds_h_msg_open ~= nil, 'trace à plat')
	T.assertEqual(sizes.ds_h_msg_open, nil)
end)

T.test('pendant main.lua : la planche se lit depuis le dossier courant du mod', function()
	-- Le jeu fait de files/ le dossier courant : « textures/... » passe, « mods/... » non.
	local saved, tank, newImage, read = {}, quadLoader.allQuads.ds_tank, cache.newImage, love.filesystem.read
	quadLoader.allQuads.ds_tank = nil
	local function current(path)
		saved[#saved + 1] = path
		assert(path:sub(1, 9) == 'textures/', 'Could not open file ' .. path)
		return MOD .. '/' .. path
	end
	cache.newImage = function(path, ...) return newImage(current(path), ...) end
	love.filesystem.read = function(path) return read(current(path)) end
	local ok = world_art.load('S:/jeu/mods/dead_signal/files/')
	cache.newImage, love.filesystem.read = newImage, read
	T.assertTrue(ok, tostring(logged[#logged]))
	T.assertTrue(quadLoader.allQuads.ds_tank ~= nil)
	T.assertEqual(saved[1], 'textures/world/ds_world.png')
end)

T.test('filet : les objets sans image sont notés, aucun n est retiré', function()
	local world = { objects = { { id = 'a', quad = 'missing_object_quad' }, { id = 'b', quad = 'ds_tank' } } }
	T.assertEqual(world_art.audit(world), 1)
	T.assertEqual(#world.objects, 2)
	T.assertTrue(said('1 objets sans image (a)'), tostring(logged[#logged]))
end)

T.test('collision d un char : sa boîte, au centre de l image, tournée avec lui', function()
	for _, angle in ipairs({ 0, math.pi / 2, 0.4 }) do
		local object, body = place('map_obstacle', tank(angle))
		T.assertEqual(object.quad, 'ds_tank')
		T.assertEqual(body.w, 90)
		T.assertEqual(body.h, 172)
		T.assertNear(body.x, 1000, 1e-6)
		T.assertNear(body.y, 600, 1e-6)
		T.assertNear(body.angle, angle, 1e-9)
		local x, y, _, _, drawn = object:getDrawPosition()
		T.assertNear(x, 1000, 1e-6, 'image')
		T.assertNear(y, 600, 1e-6, 'image')
		T.assertNear(drawn, angle, 1e-6, 'image')
	end
end)

T.test('barbelés debout : on ne passe pas, la vue et les balles passent', function()
	local wall, body = place('invisible_wall_seethrough', { id = 'm', SMI = 2, x = 100, y = 200, z = 0, w = 48, h = 18, angle = 0, virtualHeight = 1 })
	local category, mask = wall.P_CATEGORY, wall.P_MASK
	local categories = world.PHYS_CATEGORIES
	T.assertTrue(bit.band(mask, categories.PLAYER) ~= 0, 'arrête le joueur')
	T.assertTrue(bit.band(mask, categories.NPC) ~= 0, 'arrête les ennemis')
	T.assertEqual(bit.band(category, world.BITMASK_SOLID), 0, 'lignes de vue')
	T.assertEqual(bit.band(category, objects.getClassData('bullet').IMPACTS_WITH), 0, 'balles')
	T.assertTrue(wall.addWorldObstacle, 'compté dans la grille des chemins')
	T.assertEqual(wall:getObstructedTileType(), world.PATHFIND_TILE_STATE.OBSTRUCTED)
	T.assertEqual(body.w, 48)
	T.assertNear(body.x, 124, 1e-6)
	T.assertNear(body.y, 209, 1e-6)
end)

T.run()
