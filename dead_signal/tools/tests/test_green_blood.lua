-- DEAD SIGNAL — tout le sang d'un zombie est vert, celui de Sean et des humains reste rouge.
-- VRAI code du jeu (bytecode extrait) : actor, gib_generator, wall_impact. Seuls le monde,
-- le chargeur d'images et les objets créés sont imités. Sans _reference/game_extracted, sauté.
local DIR = (arg[0]:match('^(.*)/') or '.') .. '/'
local ROOT = DIR .. '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/actor.lua', 'rb')
if not probe then print('SAUTE : code du jeu absent') os.exit(0) end
probe:close()
package.path = DIR .. '../../files/?.lua;' .. DIR .. '?.lua;' .. package.path
local T = require('test_harness')

local meta = {}
local function inert() return setmetatable({}, meta) end
function meta.__index(t, k)
	if type(k) == 'number' then return nil end
	local v = inert() rawset(t, k, v) return v
end
function meta.__call() return inert() end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__unm', '__mod', '__pow' }) do
	meta[op] = function() return 0 end
end
meta.__lt = function() return false end
meta.__le = meta.__lt
meta.__concat = function() return '' end

local env = setmetatable({}, { __index = function(t, k)
	local v = _G[k]
	if v == nil then v = inert() rawset(t, k, v) end
	return v
end })
env._G = env
env.require = function() return inert() end

-- le registre d'objets du jeu : les classes chargées sont les vraies
local classes, created = {}, {}
env.objects = {
	registeredByID = classes,
	registerNew = function(class, base)
		classes[class.class] = class
		if classes[base] then setmetatable(class, { __index = classes[base] }) end
	end,
	create = function(id)
		local o = { id = id }
		for _, m in ipairs({ 'setDepth', 'setPos', 'setOwner', 'assignID', 'onPlacedIntoMap' }) do
			o[m] = function() end
		end
		function o:setType(t) self.type = t end
		created[#created + 1] = o
		return o
	end,
}
-- le chargeur d'images : il connaît les vrais noms des planches du mod
local quads = {}
for line in io.lines(DIR .. '../../files/textures/effects/ds_decals.txt') do
	local name, x, y, w, h = line:match('^(%S+) = (%d+) (%d+) (%d+) (%d+)')
	if name then quads[name] = { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) } end
end
for i = 1, 11 do quads['death_1_blood_' .. i] = { x = 0, y = 0, w = 16, h = 16 } end
env.quadLoader = {
	load = function(_, name, texture, x, y, w, h)
		if texture then quads[name] = { x = x, y = y, w = w, h = h } end
		return name
	end,
	getQuadObjectStructure = function(_, name)
		local q = assert(quads[name], 'image absente : ' .. tostring(name))
		return { texture = 'atlas', x = q.x, y = q.y, w = q.w, h = q.h, imgW = 252, imgH = 386 }
	end,
}

local function load(name)
	local f = assert(loadfile(ROOT .. name .. '.lua'))
	setfenv(f, env)
	return f()
end
-- actor.lua charge d'autres fichiers par require : inertes ici
pcall(load, 'game/actor')
load('game/gib_generator')
load('game/objects/wall_impact')
local actor, gibGenerator, wallImpact = env.actor, env.gibGenerator, classes.wall_impact

_G.objects, _G.gibGenerator, _G.actor = env.objects, gibGenerator, actor
_G.spritesheetParser = { parse = function() end }
classes.blood_splatter = { typesByID = {}, registerType = function(self, d) self.typesByID[d.id] = d end }
local zombie_types = require('scripts/zombie_types')
assert(zombie_types.registerBlood(), 'sang vert non enregistré')

local function body()
	local npc = setmetatable({ x = 0, y = 0 }, { __index = actor })
	function npc:getPos() return 0, 0 end
	function npc:getVirtualHeight() return 0 end
	function npc:runGenericRaycastNoObject() return { x = 0, y = 0 } end
	function npc:getCenter() return 0, 0 end
	return npc
end

local function framesOf(npc, damage)
	local seen = {}
	for _ = 1, 40 do
		local kind = actor.getImpactEffectType(npc, damage)
		for _, variant in ipairs(wallImpact.variantsByType[kind]) do seen[variant[1]:match('^(.-)_%d+')
			or variant[1]] = true end
	end
	return seen
end

T.test('balle : gerbe verte sur un zombie (petite et grosse), rouge sur Sean et les humains', function()
	local zombie, human = body(), body()
	T.assertTrue(zombie_types.greenBlood(zombie))
	for _, damage in ipairs({ 5, 80 }) do
		for _ = 1, 40 do
			local kind = actor.getImpactEffectType(zombie, damage)
			local frames = wallImpact.variantsByType[kind]
			T.assertTrue(#frames > 0)
			for _, list in ipairs(frames) do
				for _, name in ipairs(list) do
					T.assertTrue(name:find('^ds_hit') ~= nil, name)
					T.assertTrue(quads[name] ~= nil, 'image absente ' .. name)
				end
			end
			local red = wallImpact.variantsByType[actor.getImpactEffectType(human, damage)]
			for _, list in ipairs(red) do T.assertTrue(list[1]:find('^impact_blood') ~= nil, list[1]) end
		end
	end
	T.assertEqual(rawget(human, 'impactEffectBlood'), nil)
end)

T.test('balle au corps (actor:onHitBullet) : les débris projetés par un zombie sont découpés dans du vert', function()
	local emitted
	local emit = gibGenerator.emit
	gibGenerator.emit = function(_, list) emitted = list end
	env.game = { difficulty = { damageMult = 1 } }
	local function hit(npc)
		function npc:calculateImpactAngle() end
		function npc:takeDamage() end
		npc.gibConfig = {}
		local bullet = { getDamageType = function() return actor.DAMAGE_TYPE.BULLET end,
			getDamage = function() return 10 end, getFirer = function() end, getWeapon = function() end }
		actor.onHitBullet(npc, bullet, {})
		return emitted
	end
	local red = { { 'death_1_blood_1_gib_1' } }
	local before = actor.gibs
	actor.gibs = red
	local zombie = body()
	zombie_types.greenBlood(zombie)
	for _ = 1, 20 do
		for _, name in ipairs(hit(zombie)) do T.assertTrue(name:find('^ds_gib_blood') ~= nil, name) end
	end
	T.assertTrue(hit(body()) == red[1])
	actor.gibs, gibGenerator.emit = before, emit
end)

T.test('flaques (createBlood) : type vert sur le zombie enveloppé, inchangé sur un humain', function()
	package.loaded['scripts/audio_director'] = package.loaded['scripts/audio_director'] or {}
	local controller = require('scripts/controller')
	local zombie, human = body(), body()
	local owner = setmetatable({ bloodSplats = {} }, { __index = controller })
	created = {}
	T.assertTrue(owner:wrapZombieBlood(zombie))
	zombie:createBlood('death_1_blood', 3, 4)
	local found = false
	for _, id in ipairs(zombie_types.poolIDs) do found = found or created[#created].type == id end
	T.assertTrue(found, 'une des flaques vertes : ' .. tostring(created[#created].type))
	human:createBlood('death_1_blood', 0, 0)
	T.assertEqual(created[#created].type, 'death_1_blood')
	T.assertEqual(zombie:getBlood(), 0) -- porté, il ne goutte pas en rouge
	T.assertEqual(rawget(human, 'getBlood'), nil)
end)

T.test('katana (actor:onHitMelee, dégâts BULLET) : compté comme lame, aucun débris rouge', function()
	local maim = require('scripts/maim')
	local emitted = 0
	local emit = gibGenerator.emit
	gibGenerator.emit = function() emitted = emitted + 1 end
	env.game = { difficulty = { damageMult = 1 }, attackRecord = { changeStat = function() end } }
	local zombie, got = body(), nil
	zombie_types.greenBlood(zombie)
	function zombie:calculateImpactAngle() end
	function zombie:takeDamage(...) got = { n = select('#', ...), ... } end
	local sean = { PLAYER = false, onMeleeHitActor = function() end,
		getWeapon = function() return { id = 'katana' } end }
	-- les arguments de _performMelee : attaquant, dégâts et type de getMeleeDamage
	actor.onHitMelee(zombie, sean, 80, actor.DAMAGE_TYPE.BULLET)
	T.assertEqual(got[2], actor.DAMAGE_TYPE.BULLET)
	T.assertTrue(got[3] == sean)
	T.assertEqual(got[4], nil) -- pas de projectile
	T.assertEqual(maim.kindOf(got[2], got[3], got[4]), 'blade')
	T.assertEqual(emitted, 0)
	gibGenerator.emit = emit
end)

T.test('zombie resté à terre, repris d’une sauvegarde : encore vert', function()
	local maim = require('scripts/maim')
	local real = actor.registeredByID
	actor.registeredByID = { goon = { load = function() end } }
	T.assertTrue(maim.install())
	local corpse = body()
	actor.registeredByID.goon.load(corpse, { dsMaimBorn = true })
	T.assertEqual(corpse.impactEffectBlood, zombie_types.impactType)
	local human = body()
	actor.registeredByID.goon.load(human, {})
	T.assertEqual(rawget(human, 'impactEffectBlood'), nil)
	actor.registeredByID = real
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
