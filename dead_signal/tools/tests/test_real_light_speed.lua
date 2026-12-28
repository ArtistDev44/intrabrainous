-- DEAD SIGNAL — lumière invalide et vitesse des zombies, avec le VRAI code du jeu.
--
-- Réels ici : le calcul des lumières (radiosity_lightmap_updater_thread), la
-- visibilité d'une case (radiosity.getVisibility, entity.getVisibility) et la marche
-- du zombie (goon.moveInDirection, adjustAcceleration, updateTopSpeedMultiplier,
-- move). Imités : le corps physique et les canaux entre fils d'exécution.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local guard = require('scripts/body_guard')
local ffi = require('ffi')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/radiosity_lightmap_updater_thread.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
package.path = package.path .. ';' .. ROOT .. '?.lua'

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
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/classify', 'game/entity',
	'game/objects/objects', 'game/actors/states/npc_states', 'game/actors/states/state',
	'game/actor', 'game/radiosity_c_defs' }) do
	realRequire(name)
end
local GOON = actor.getClassData('goon')
local getVisibility
do
	local defs = radiosity
	pcall(realRequire, 'game/radiosity') -- finit par ses tampons d'image, absents ici
	getVisibility = rawget(radiosity, 'getVisibility')
	assert(getVisibility, 'radiosity.getVisibility du jeu introuvable')
	for key, value in pairs(defs) do if rawget(radiosity, key) == nil then radiosity[key] = value end end
end
-- Le fichier du fil finit par sa boucle d'attente : on en sort au premier message.
love.thread.getChannel = function()
	return setmetatable({}, { __index = function() return function() error('fin du fil') end end })
end
pcall(assert(loadfile(ROOT .. 'game/radiosity_lightmap_updater_thread.lua')), 'entree')
radiosity.getVisibility = getVisibility

local function valid(v) return v == v end

--- Une seule case de lumière et une lampe qui l'éclaire entièrement.
local function makeLamp()
	local cells = ffi.new('texelLuminanceData[4]')
	local lamp = ffi.new('texelDataLarge[1]')
	lamp[0].idx, lamp[0].length = 0, 65535
	radiosity.combinedData, radiosity.doneSlices = cells, 0
	radiosity.size, radiosity.w, radiosity.h = 1, 1, 1
	radiosity.tileW, radiosity.tileH = 1e6, 1e6
	radiosity.getIndex = function() return 0 end
	local address = tonumber(ffi.cast('uintptr_t', lamp))
	-- Message de radiosity.sendLightUpdate : adresse, début, r, v, b, intensité, type, fin
	return cells, function(kind, intensity)
		radiosity:updateLightData({ address, 0, 200, 180, 120, intensity, radiosity.UPDATE_TYPE[kind], 0 })
	end, lamp
end

local function makeZombie()
	local npc = setmetatable({}, GOON.mtindex)
	local body = { x = 100, y = 50, vx = 0, vy = 0 }
	function body:getPosition() return self.x, self.y end
	function body:setPosition(x, y) self.x, self.y = x, y end
	function body:getLinearVelocity() return self.vx, self.vy end
	function body:setLinearVelocity(vx, vy) self.vx, self.vy = vx, vy end
	function body:applyForce(fx, fy) self.vx, self.vy = fx, fy end
	for k, v in pairs({ body = body, x = 100, y = 50, moveSpeed = 80, acceleration = 1, topSpeedMult = 1,
		visOverride = 0, MASS = 1, dampDouble = 1, dt = 1 / 60 }) do npc[k] = v end
	npc.getCenter = function(self) return self.x, self.y end
	npc.update = function(self) self.x, self.y = self.body:getPosition() end
	npc.state = { finalizeVisibility = function(_, value) return value end,
		scaleBackFaceVelocity = function(_, vx, vy) return vx, vy end }
	return npc
end

local function walk(npc, seconds)
	for _ = 1, seconds * 60 do
		npc:update(1 / 60)
		npc:moveInDirection(1, 0, 0)
		npc.body.x = npc.body.x + npc.body.vx / 60
		npc.body.y = npc.body.y + npc.body.vy / 60
	end
end

T.test('lampe allumée : visibilité valide, le zombie marche', function()
	local cells, send = makeLamp()
	send('DELTA', 1)
	T.assertTrue(cells[0].visibility > 0 and cells[0].visibility <= 1)
	local npc = makeZombie()
	guard.reset(nil)
	guard.attach(npc)
	walk(npc, 1)
	T.assertTrue(npc.body.x > 150, 'x = ' .. npc.body.x)
	T.assertEqual(guard.refused, 0)
end)

T.test('lampe éteinte puis baissée : le jeu calcule une visibilité NaN et abîme le corps', function()
	local cells, send = makeLamp()
	send('DELTA', 1)
	send('REMOVE', 1)
	T.assertTrue(valid(cells[0].visibility), 'éteinte : encore valide')
	send('DELTA', 0.5)
	T.assertFalse(valid(cells[0].visibility))
	local npc = makeZombie()
	walk(npc, 0.1)
	T.assertFalse(valid(npc.body.x), 'sans protection : position NaN, cause du plantage')
end)

T.test('même case, zombie protégé : il continue d\'avancer au lieu de rester figé', function()
	local _, send = makeLamp()
	send('DELTA', 1)
	send('REMOVE', 1)
	send('DELTA', 0.5)
	local npc = makeZombie()
	guard.reset(nil)
	guard.attach(npc)
	walk(npc, 1)
	T.assertTrue(valid(npc.body.x))
	T.assertTrue(npc.body.x > 150, 'figé en x = ' .. npc.body.x)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
