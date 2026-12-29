-- DEAD SIGNAL — portée d'une explosion du mod, avec le VRAI code du jeu.
--
-- Réels ici : frag_grenade et grenade_base (_explode, performBlast, onBlast),
-- game.dealExplosionDamage et l'arbre des acteurs (engine/quadtree). Imités : le
-- rayon (toujours libre), le son, les effets et la lumière. Chaque acteur occupe
-- 32 × 32 px autour de son centre (entity.width, actor.getQuadTreeBox).
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local death_effects = require('scripts/death_effects')
local exploder = require('scripts/exploder')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/objects/frag_grenade.lua', 'rb')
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
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/color', 'engine/classify',
	'engine/quadtree', 'game/entity', 'game/objects/objects', 'game/objects/map_object',
	'game/objects/generic_object', 'game/objects/map_decor', 'game/noise',
	'game/objects/physical_object', 'game/objects/throwable_object', 'game/game',
	'game/actors/states/npc_states', 'game/actors/states/state', 'game/actor',
	'game/objects/grenade_base', 'game/objects/flashbang_thrown', 'game/objects/frag_grenade' }) do
	realRequire(name)
end
local GRENADE = objects.getClassData('frag_grenade')
pcall(realRequire, 'game/player/player_controller') -- s'arrête à ses menus, absents ici
local onHitExplosion = rawget(playerActor, 'onHitExplosion')
local modulateArmorDamage = rawget(playerActor, 'modulateArmorDamage')
assert(onHitExplosion and modulateArmorDamage, 'méthodes du joueur introuvables')

--- Un acteur par place { dx, dy, nom }, autour de l'explosion. `extra` ajoute un
-- acteur déjà fait ; `difficulty` remplace la difficulté.
local function blastAt(distances, cfg, extra, difficulty)
	local tree = QuadTree:new(4000, 4000, 0, 0, true)
	local empty = QuadTree:new(4000, 4000, 0, 0, true)
	local hit = {}
	for _, place in ipairs(distances) do
		local x, y = 2000 + place[1], 2000 + place[2]
		local target = { ACTOR = true, name = place[3], health = 100 }
		function target.getQuadTreeBox() return x - 16, y - 16, 32, 32 end
		function target.getPos() return x, y end
		function target.isValid() return true end
		function target.isDead() return false end
		function target.getCanReceiveBlastDamage() return true end
		function target.getFixture() return nil end
		function target.onHitExplosion(self, _, damage) hit[self.name] = damage end
		tree:insert(target)
	end
	if extra then tree:insert(extra) end
	game.worldObject = {
		getActorQuadTree = function() return tree end,
		getAimableObjectQuadTree = function() return empty end,
		getInteractionQuadTree = function() return empty end,
	}
	game.createShrapnel = function() end
	game.difficulty = difficulty or { gunNoiseMultiplier = 1 }
	local api = { game = { addDynamicObject = function() end }, player = {}, objects = { create = function()
		local grenade = setmetatable({}, GRENADE.mtindex)
		for _, name in ipairs({ 'assignID', 'onPlacedIntoMap', 'setDepth', 'setZ', 'setVirtualHeight',
			'setThrowPosition', 'setThrower', 'setUsePhysObjectAngle', 'onExplode' }) do
			grenade[name] = function() end
		end
		function grenade:setPos(x, y) self.x, self.y = x, y end
		function grenade:getCenter() return self.x, self.y end
		function grenade:runGenericRaycastNoObject() return {} end
		grenade.queriedActors, grenade.queriedLamps = {}, {}
		return grenade
	end } }
	T.assertTrue(death_effects.explode({ x = 2000, y = 2000 }, cfg, api), 'explosion exécutée')
	return hit
end

local PLACES = { { 40, 0, '40' }, { 100, 0, '100' }, { 125, 0, '125' }, { -125, 0, 'gauche' },
	{ 85, 85, 'diagonale 120' }, { 100, 100, 'diagonale 141' }, { 135, 0, '135' }, { 180, 0, '180' } }

T.test('un explosif atteint tout le cercle affiché, et rien au-delà', function()
	local cfg = exploder.DEFAULTS
	local hit = blastAt(PLACES, { radius = cfg.radius, damage = cfg.zombieDamage,
		minDamage = cfg.zombieEdgeDamage,
		damageFor = function(_, distance) return exploder.zombieDamage(cfg, distance, 1) end })
	T.assertTrue(hit['40'] ~= nil, 'à 40 px')
	for _, name in ipairs({ '100', '125', 'gauche', 'diagonale 120' }) do
		T.assertTrue(hit[name] ~= nil, 'épargné à ' .. name .. ' px, dans le cercle de ' .. cfg.radius)
	end
	for _, name in ipairs({ 'diagonale 141', '135', '180' }) do
		T.assertEqual(hit[name], nil, 'touché hors du cercle à ' .. name)
	end
	T.assertTrue(hit['40'] > hit['125'], 'dégâts dégressifs')
end)

T.test('même règle sans calcul de dégâts propre (mort explosive ordinaire)', function()
	local hit = blastAt(PLACES, { radius = 110, damage = 35, minDamage = 8 })
	T.assertTrue(hit['100'] ~= nil, 'épargné à 100 px, dans un rayon de 110')
	T.assertEqual(hit['125'], nil)
	T.assertEqual(hit['diagonale 120'], nil)
	T.assertTrue(hit['40'] > hit['100'])
end)

--- Part de santé perdue par le joueur au contact d'un explosif qui saute.
local function playerLoss(damageMult, playerDamageMult)
	local lost = 0
	local player = { ACTOR = true, PLAYER = true, x = 2000, y = 2000, impactSoundPlayed = 0 }
	player.onHitExplosion, player.modulateArmorDamage = onHitExplosion, modulateArmorDamage
	function player.getQuadTreeBox() return 1984, 1984, 32, 32 end
	function player.getPos() return 2000, 2000 end
	player.getCenter = player.getPos
	function player.isValid() return true end
	function player.isDead() return false end
	function player.getCanReceiveBlastDamage() return true end
	function player.getFixture() return nil end
	function player.getMaxHealth() return 100 end
	function player.takeDamage(_, amount) lost = lost + amount end
	local difficulty = { gunNoiseMultiplier = 1, damageMult = damageMult,
		playerDamageMult = playerDamageMult, realPlayerDamage = damageMult * playerDamageMult }
	local api = exploder.new({}, { game = { difficulty = difficulty }, log = function() end,
		explode = function(entry, cfg)
			blastAt({}, cfg, player, difficulty)
			return true
		end })
	T.assertEqual(api:onDeath({ category = 'exploder', actor = player }, 2000, 2000, 0), 'blast')
	api:update(0.02, { zombies = {}, player = player })
	return lost / 100
end

T.test('dégâts au joueur : la difficulté compte une seule fois, le plafond tient', function()
	local cfg = exploder.DEFAULTS
	local factor = require('scripts/config').zombieDamageFactor -- dégâts doublés, pas le plafond
	local function near(got, share, what)
		T.assertNear(got, math.min(share * factor, cfg.playerCap), 0.011, what)
	end
	near(playerLoss(1, 1), cfg.playerPercent, 'normale')
	near(playerLoss(1, 0.67), cfg.playerPercent * 0.67, 'facile')
	near(playerLoss(0.75, 0.67), cfg.playerPercent * 0.75 * 0.67, 'throwback') -- sous le plafond
	near(playerLoss(1.5, 1), cfg.playerCap, 'true')
	near(playerLoss(2, 1), cfg.playerCap, 'personnalisée, au plus fort')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
