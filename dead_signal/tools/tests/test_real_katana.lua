-- DEAD SIGNAL — les règles du katana (scripts/katana.lua), avec le VRAI coup de mêlée du jeu et le
-- VRAI mod « Katana ».
--
-- Réels : actor (performMelee, updateMelee, _performMelee, file d'attente, getMeleeDamage),
-- weapon, et katana.lua du Workshop, lu chez le joueur. Imités : la cible, le son, l'image.
-- Sans le code extrait du jeu ou sans le mod, le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local MOD = (os.getenv('HOME') or '') .. '/.steam/steam/steamapps/workshop/content/2608270/3489887638/'
for _, path in ipairs({ ROOT .. 'game/actor.lua', MOD .. 'katana.lua' }) do
	local probe = io.open(path, 'rb')
	if not probe then
		print('0 tests, ignoré : absent, ' .. path)
		os.exit(0)
	end
	probe:close()
end

local say = print
local config = require('scripts/config')
local katana = require('scripts/katana')
local horde_ai = require('scripts/horde_ai')
local maim = require('scripts/maim')
package.path = package.path .. ';' .. ROOT .. '?.lua'
_G.print = function() end

-- --- Environnement : tout global absent devient un objet inerte ------------------------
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
_G.require = function(name)
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD, _G.registered = true, {}
_G._T = function(key, fallback) return fallback or key end
setmetatable(_G, { __index = function(_, key)
	if key == 'quadLoader' or key == 'priorityRenderer' then return nil end
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
_G.objects = setmetatable({}, { __index = function(t, key)
	local value = function(name) return 'objects.' .. key .. '.' .. tostring(name) end
	rawset(t, key, value)
	return value
end })
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/anim', 'game/visual/actor_anim',
	'game/player/player_avatar', 'game/noise' }) do realRequire(name) end
_G.objects = nil
for _, name in ipairs({ 'engine/classify', 'game/hitdata', 'game/entity', 'game/objects/objects',
	'game/objects/map_object', 'game/objects/generic_object', 'game/actor' }) do pcall(realRequire, name) end

-- Le mod Katana tel quel : son fichier s'inscrit auprès de `weapons`, ici sur la vraie classe d'arme.
chained = true
_G.quadLoader = inert('images')
pcall(realRequire, 'game/weapons/weapon') -- le catalogue s'arrête en route : la classe de base est déjà posée
local base = assert(rawget(weapons.registeredByID, 'base_weapon'))
_G.quadLoader = nil
local MODDED
weapons.register = function(_, def) MODDED = def end
assert(loadfile(MOD .. 'katana.lua'))()
katanaHitSoundsTable = { 'katana_hit_1', 'katana_hit_2', 'katana_hit_3', 'katana_hit_4' }

-- --- Sean, sa lame, une cible -------------------------------------------------------------
local clock, heard, hits, swings, owner, sean, sword, avatar
local noop = function() end
sound.manager = { pitch = 1 }
sound.playWorld = noop
sound.play = function(_, name)
	local c = { name = name, pitch = 1, at = clock }
	c.setPitch = function(self, p) self.pitch = p end
	c.setFilter = function(self, f) self.filter = f end
	heard[#heard + 1] = c
	return c, true
end
noise.emit, noise.SOUND_TYPES = noop, { MELEE = 1 }
_G.getPlayerActor = function() return sean end

local function makeSword()
	local w = setmetatable({ keyType = 'ds_blade' }, { __index = function(_, key)
		local v = MODDED[key]
		if v ~= nil then return v end
		return rawget(base, key)
	end })
	w.weaponBlock, w._meleeTiming, w.owner = 0, MODDED.meleeTiming, sean
	return w
end

local function scene(fact)
	clock, heard, hits, swings = 0, {}, {}, {}
	katana.stop()
	katana.failed = nil
	katana.rng = function(a, b) return a and 1 or 0.99 end -- jamais coincée, sauf demande
	avatar = { curAnimObjs = { [playerAvatar.SECTIONS.TORSO] = { { speed = 3.5 } } } }
	function avatar:setAnimSpeed(speed, section) self.curAnimObjs[section][1].speed = speed end
	sean = setmetatable({ x = 0, y = 0, meleeRange = 30, meleeCooldown = 0, meleeDamageDelay = 0, slowdown = 1,
		melee = false, meleeQueue = false, meleeAnimation = true, facts = {}, avatar = avatar, weapons = {} },
		{ __index = actor.mtindex and actor.mtindex.__index or actor })
	sean.getSkillLevel = function() return 1 end
	sean.getSkillSublevelBoost = function(_, _, list) return type(list) == 'table' and list[2] or list end
	sean.getMeleeAnimation, sean.updateMoveSpeed = noop, noop
	sean.setAnimation = function(_, _, speed)
		swings[#swings + 1] = { at = clock, speed = speed }
		avatar.curAnimObjs[playerAvatar.SECTIONS.TORSO] = { { speed = speed } }
	end
	sean.body = { getVelocityLength = function() return 0 end }
	sean.state = { onMeleeFinish = noop, onMeleeCancelled = noop }
	sean.setFact = function(self, k, v) self.facts[k] = v end
	sean.getViewAngleRad = function() return 0 end
	sean.runGenericRaycastNoObject = function() return {} end -- rien devant lui
	sean.findMeleeAttackTarget = function(self) return self.target, nil, 0, 0 end
	sword = makeSword()
	sean.weapon, sean.weapons[1] = sword, sword
	owner = { features = { zombie = true, katana = true }, modeActive = true, currentWorldObj = {}, zombies = {} }
	function owner:findZombieEntry(npc) for _, z in ipairs(self.zombies) do if z.actor == npc then return z end end end
	function owner:keptFact() return fact end
	_G.weapons.registeredByID = { katana = MODDED }
	katana.update(owner, 0)
end

local function enemy(category, boss)
	local npc = { ACTOR = true, health = 1e9 }
	function npc:onHitMelee(_, damage) hits[#hits + 1] = { at = clock, damage = damage } end
	owner.zombies[#owner.zombies + 1] = { actor = npc, category = category or 'normal', boss = boss }
	return npc
end

local function run(seconds)
	for _ = 1, math.floor(seconds * 100 + 0.5) do
		clock = clock + 0.01
		sean:updateMelee(0.01)
		sword.weaponBlock = math.max(0, sword.weaponBlock - 0.01)
		if sword.update then sword:update(0.01) end
		katana.update(owner, 0.01)
	end
end

--- Le clic, comme player_state.handleMelee : un coup, ou la file d'attente pendant un coup.
local function click()
	sean.attemptMelee = function(self)
		if self:canMelee() then self:performMelee() elseif self.melee then self.meleeQueue = true end
	end
	sword:onLeftClick()
end

local function mash(seconds)
	for _ = 1, math.floor(seconds / 0.1 + 0.5) do click() run(0.1) end
end

local function near(a, b, tolerance, why)
	T.assertTrue(math.abs(a - b) <= tolerance, (why or '') .. ' : ' .. tostring(a) .. ' au lieu de ' .. tostring(b))
end

-- ---------------------------------------------------------------------------
T.test('le mod Katana : 80 dégâts, un coup tous les 0,35 s sans nos règles', function()
	scene()
	T.assertEqual(MODDED.meleeDamage, 80)
	owner.features.zombie = false
	katana.update(owner, 0.01)
	T.assertEqual(katana.getState(), nil)
	mash(2.1)
	T.assertTrue(#swings >= 5, 'coups : ' .. #swings)
end)

T.test('cadence : 0,8 s entre deux coups, 2 s une fois essoufflé, au clic frénétique', function()
	scene()
	mash(7)
	T.assertTrue(#swings >= 6, 'coups : ' .. #swings)
	for i = 2, 4 do near(swings[i].at - swings[i - 1].at, 0.8, 0.05, 'coup ' .. i) end
	for i = 5, #swings do near(swings[i].at - swings[i - 1].at, 2, 0.05, 'coup ' .. i) end
	-- le geste ralentit avec l'essoufflement
	for i = 1, 4 do near(swings[i].speed, 3.5, 0.01, 'vitesse ' .. i) end
	T.assertTrue(swings[5].speed < 2.1, 'geste lent')
	T.assertTrue(katana.effort() > 0.5)
end)

T.test('souffle : 4 s sans frapper et tout revient ; 3 s ne suffisent pas', function()
	scene()
	for _ = 1, 4 do click() run(0.85) end
	T.assertEqual(#swings, 4)
	T.assertTrue(katana.effort() > 0)
	run(4)
	T.assertEqual(katana.effort(), 0)
	local before = #swings
	click() run(0.85) click() run(0.1)
	T.assertEqual(#swings, before + 2, 'de nouveau à 0,8 s')
	near(swings[#swings].speed, 3.5, 0.01)
	scene()
	for _ = 1, 4 do click() run(0.85) end
	run(2.1) -- 2,95 s après le dernier coup
	T.assertTrue(katana.effort() > 0)
	click() run(0.1)
	T.assertTrue(swings[5].speed < 2.1, 'toujours essoufflé')
end)

T.test('un clic juste avant l\'heure part à l\'heure ; bien trop tôt, il est perdu', function()
	scene()
	click() run(0.6)
	click() run(0.4)
	T.assertEqual(#swings, 2)
	near(swings[2].at, 0.8, 0.03)
	scene()
	click() run(0.38)
	click() run(1)
	T.assertEqual(#swings, 1)
end)

T.test('usure : 80 dégâts neuve, 45 après 40 coups portés ; un coup dans le vide n\'use rien', function()
	scene()
	mash(1)
	T.assertEqual(sword.meleeDamage, 80, 'dans le vide')
	run(4)
	sean.target = enemy()
	for _ = 1, 45 do click() run(4.1) end
	T.assertEqual(#hits, 45)
	T.assertEqual(hits[1].damage, 80)
	T.assertTrue(hits[21].damage >= 62 and hits[21].damage <= 63, 'à mi-usure : ' .. hits[21].damage)
	T.assertEqual(hits[41].damage, 45)
	T.assertEqual(hits[45].damage, 45, 'jamais moins')
	for i = 2, 45 do T.assertTrue(hits[i].damage <= hits[i - 1].damage) end
	T.assertEqual(katana.stage(), 3)
	T.assertTrue(math.abs(katana.edge() - 0.1) < 0.001, 'elle ne tranche presque plus')
end)

T.test('un tank, le Blindé ou un mur l\'usent deux fois plus', function()
	for _, hard in ipairs({ { 'tank' }, { 'normal', 'blinde' }, false }) do
		scene()
		sean.target = hard and enemy(hard[1], hard[2]) or { onHitMelee = noop }
		for _ = 1, 20 do click() run(4.1) end
		T.assertEqual(sword.meleeDamage, 45, hard and hard[1] or 'mur')
	end
end)

T.test('son : une lame usée frappe plus grave et sans aigus', function()
	local function impact(fact)
		scene(fact)
		sean.target = enemy()
		click() run(0.4)
		for _, c in ipairs(heard) do if c.name:find('^katana_hit_%d') then return c end end
	end
	local new, old = impact(0), impact(40)
	T.assertEqual(new.pitch, 1)
	T.assertEqual(new.filter, nil)
	T.assertTrue(old.pitch < 0.8)
	T.assertTrue(old.filter and old.filter.highgain < 0.3)
end)

T.test('lame neuve toutes les 5 vagues ; sur une partie reprise, l\'usure est gardée', function()
	scene(30)
	T.assertTrue(sword.meleeDamage < 60)
	T.assertEqual(sean.facts[katana.FACT], 30)
	T.assertFalse(katana.waveEnded(4))
	T.assertTrue(sword.meleeDamage < 60)
	T.assertTrue(katana.waveEnded(5))
	T.assertEqual(sword.meleeDamage, 80)
	T.assertEqual(katana.stage(), 0)
	run(0.02)
	T.assertEqual(sean.facts[katana.FACT], 0)
	-- le menu d'équipement retire l'arme puis la rend : même usure
	sean.target = enemy()
	click() run(0.4)
	local worn = sword.meleeDamage
	T.assertTrue(worn < 80)
	sean.weapons[1] = nil
	run(0.05)
	T.assertEqual(sword.meleeDamage, 80, 'rendue à son mod')
	sword = makeSword()
	sean.weapon, sean.weapons[1] = sword, sword
	run(0.05)
	T.assertEqual(sword.meleeDamage, worn)
	owner.currentWorldObj = {} -- autre mission
	run(0.05)
	T.assertEqual(katana.getState().state.wear, 30, 'seul le fait de la sauvegarde compte')
end)

T.test('lame coincée : tank et Blindé, 1 s sans frapper ni changer d\'arme, presque sur place', function()
	for _, kind in ipairs({ { 'tank' }, { 'normal', 'blinde' } }) do
		scene()
		katana.rng = function(a) return a and 1 or 0.1 end
		sean.target = enemy(kind[1], kind[2])
		click() run(0.25)
		local run_ = katana.getState()
		T.assertTrue(run_.stuck ~= nil)
		T.assertTrue(sean.slowdown < 0.35)
		T.assertEqual(avatar.curAnimObjs[playerAvatar.SECTIONS.TORSO][1].speed, 0, 'le geste reste figé')
		T.assertTrue(sword.weaponBlock > 0.9)
		local before = #swings
		for _ = 1, 8 do click() run(0.1) end
		T.assertEqual(#swings, before)
		sean.target = nil
		run(0.25)
		T.assertEqual(run_.stuck, nil)
		T.assertEqual(sean.slowdown, 1)
		T.assertTrue(avatar.curAnimObjs[playerAvatar.SECTIONS.TORSO][1].speed > 0)
		click() run(0.1)
		T.assertEqual(#swings, before + 1, 'il refrappe')
	end
end)

T.test('lame coincée : jamais sur un infecté ordinaire ni un mur, et le corps qui tombe la rend', function()
	scene()
	katana.rng = function(a) return a and 1 or 0 end
	sean.target = enemy('sprinter')
	click() run(0.3)
	T.assertEqual(katana.getState().stuck, nil)
	run(4)
	sean.target = { onHitMelee = noop }
	click() run(0.3)
	T.assertEqual(katana.getState().stuck, nil)
	run(4)
	local tank = enemy('tank')
	tank.dead = true
	sean.target = tank
	click() run(0.3)
	T.assertEqual(katana.getState().stuck, nil, 'tué sur le coup')
	run(4)
	tank.dead = nil
	click() run(0.3)
	T.assertTrue(katana.getState().stuck ~= nil)
	tank.dead = true
	run(0.02)
	T.assertEqual(katana.getState().stuck, nil)
	T.assertEqual(sean.slowdown, 1)
	-- la chance est bien de 15 %
	local n, seed = 0, T.makeRng(7)
	katana.rng = function(a) return a and 1 or seed() end
	tank.dead = nil
	for _ = 1, 400 do
		katana.getState().state.wear = 0
		click() run(0.3)
		if katana.getState().stuck then n = n + 1 end
		run(3.9)
	end
	T.assertTrue(n >= 40 and n <= 80, 'coincée ' .. n .. ' fois sur 400')
end)

T.test('la portée du coup ne reste plus allongée quand on clique deux fois de suite', function()
	scene()
	click() run(0.05) click() run(0.05) click()
	run(3)
	T.assertEqual(sean.meleeRange, 30)
end)

T.test('sortie du mode zombie en pleine lame coincée : tout est rendu', function()
	scene(20)
	katana.rng = function(a) return a and 1 or 0 end
	sean.target = enemy('tank')
	click() run(0.25)
	T.assertTrue(katana.getState().stuck ~= nil)
	katana.stop()
	T.assertEqual(sean.slowdown, 1)
	T.assertEqual(rawget(sword, 'meleeDamage'), nil)
	T.assertEqual(sword.meleeDamage, 80)
	T.assertEqual(katana.effort(), 0)
	T.assertEqual(katana.edge(), 1)
	T.assertEqual(katana.stage(), 0)
end)

T.test('un katana choisi au menu comme arme principale garde le jeu de son mod', function()
	scene()
	katana.stop()
	sword.keyType = nil
	run(0.05)
	T.assertEqual(katana.getState(), nil)
end)

_G.print = say
T.run()
os.exit(T.failCount == 0 and 0 or 1)
