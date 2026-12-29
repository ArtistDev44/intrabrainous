-- DEAD SIGNAL — grenades éclair et de gaz sur les infectés, avec les VRAIS états du jeu.
--
-- Réels ici (bytecode extrait) : actor, goon, tous ses états (goon_flashbanged, goon_dizzy...),
-- les effets d'état (« gassed ») et grenade_base / flashbang_thrown / gas_spreading ; côté mod :
-- le contrôleur, horde_ai, zombie_anim, grenades. Imités : physique, chemins, affichage.
-- Le banc est celui de test_real_rising.lua.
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
for _, name in ipairs({ 'engine/classify', 'game/entity', 'game/objects/objects', 'game/objects/map_object',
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

-- ---------------------------------------------------------------------------
-- Le banc : une image de jeu, dans l'ordre du contrôleur
-- ---------------------------------------------------------------------------
realRequire('game/status_effects')
statusEffects:init()
for _, name in ipairs({ 'game/objects/physical_object', 'game/objects/throwable_object',
	'game/objects/map_decor_shadowless',
	'game/objects/spreading_object', 'game/objects/fire_spreading', 'game/objects/gas_spreading' }) do
	pcall(realRequire, name)
end
local horde_ai = require('scripts/horde_ai')
local zombie_anim = require('scripts/zombie_anim')
local GAS = objects.getClassData('gas_spreading')
local DT = 1 / 30
local blows
config.debug = false

local quads = setmetatable({}, { __index = function() return { quad = {}, w = 36, h = 36 } end })

--- Partie d'un seul infecté, à 40 px du joueur. mode : 'dormant', 'aguets' ou 'chasse'.
local function scene(mode, category)
	play(false)
	zombie_anim.reset({ quads = quads })
	controller.boss = nil
	blows = 0
	player.x = 460
	player.getPos = function() return player.x, player.y end
	player.getCenter = player.getPos
	player.isUnconscious = function() return false end
	local npc, z = spawn(category, 500)
	npc.addToPathQueue = function() end
	npc.canPerformMelee, npc.canMelee = function() return true end, function() return true end
	npc.getMeleePosition = function(self) return self.x, self.y end
	npc.getMeleeQueryRange = function() return 0, 0, 60 end
	npc.avatar.advanceAnimations = function() end
	npc.performMelee = function() blows = blows + 1 return true end
	npc.state.handleDestPosApproach = function() end
	npc:getStateObject('goon_alert').handleDestPosApproach = function() end
	if mode == 'dormant' then
		z.dormant, npc.__dsDormant, z.group = true, true, 'statue'
	else
		controller:attendZombie(z)
		if mode == 'chasse' then controller:wakeZombie(z, player, 'essai') end
	end
	return npc, z
end

local function gone(npc) return npc.dead == true or npc.unconscious == true end

local function frames(npc, seconds, each)
	for i = 1, math.floor(seconds / DT + 0.5) do
		controller.gameTime = controller.gameTime + DT
		controller.chaseTimer = (controller.chaseTimer or 0) + DT
		zombie_anim.update(controller, DT)
		if controller.chaseTimer >= 0.5 then
			controller.chaseTimer = 0
			controller:driveChase()
		end
		controller:updateSenses()
		controller:updateZombieMelee()
		if not gone(npc) then npc.state:update(DT) end
		_G.gameDT = DT
		statusEffects:update(DT)
		world:doNPCDeathCheck()
		controller:pruneZombies()
		if each and each(i * DT) then return i * DT end
	end
end

local FLASH = { getCenter = function() return 540, 0 end, getPos = function() return 540, 0 end }

--- La grenade éclate, et son propre bruit (900 px, flashbang_thrown.blastNoise) la suit.
local function flash(npc)
	npc:onFlashbanged(FLASH)
	npc:onHearSound(540, 0, 900, noise.SOUND_TYPES and noise.SOUND_TYPES.FOLEY or 1, player)
end

--- Durée passée dans cet état du jeu, sans coup porté pendant ce temps.
local function stunned(npc, id, limit)
	local spent, inside = 0, 0
	local before = blows
	frames(npc, limit or 10, function()
		if gone(npc) or npc.state.id ~= id then return spent > 0 or not npc.state end
		spent = spent + DT
		inside = blows - before
	end)
	return spent, inside
end

--- Le vrai nuage du jeu, posé sur l'infecté : gas_spreading.doAOE, 10 fois par seconde.
local function breathe(npc, seconds, each)
	local cloud = setmetatable({ burnDistance = 32, gasDamage = 2 }, GAS.mtindex)
	cloud.getCenter = function() return npc.x, npc.y end
	cloud.rootSpread = { increaseKillCounter = function() return 0 end }
	local wait = 0
	return frames(npc, seconds, function(t)
		wait = wait - DT
		if wait <= 0 and not gone(npc) then
			wait = 0.1
			for _ = 1, 4 do cloud:doAOE(npc) end -- quatre cases du nuage à portée
		end
		return each and each(t)
	end)
end

-- ---------------------------------------------------------------------------
-- Grenade éclair
-- ---------------------------------------------------------------------------
for _, mode in ipairs({ 'dormant', 'aguets', 'chasse' }) do
	T.test('éclair, ' .. mode .. ' : étourdi 4 s malgré le bruit, sans frapper, puis il repart', function()
		local npc, z = scene(mode)
		frames(npc, 0.2)
		flash(npc)
		T.assertEqual(npc.state.id, 'goon_flashbanged', 'juste après l\'éclat')
		local spent, hits = stunned(npc, 'goon_flashbanged')
		T.assertNear(spent, 4, 0.2, 'durée')
		T.assertEqual(hits, 0, 'coups portés pendant l\'étourdissement')
		frames(npc, 0.2)
		T.assertEqual(npc.state.id, 'goon_alert', 'ensuite')
		if mode == 'chasse' then
			T.assertEqual(z.senses, nil, 'il chasse toujours')
			frames(npc, 2)
			T.assertTrue(blows > 0, 'il frappe de nouveau')
		else
			T.assertEqual(z.probe and z.probe.x, 540, 'il va fouiller là où la grenade a éclaté')
		end
	end)
end

T.test('éclair : un ordre de chasse, une balle ou un siège ne le réveillent pas', function()
	local npc, z = scene('chasse')
	frames(npc, 0.2)
	flash(npc)
	frames(npc, 1)
	horde_ai.glueWalk(npc)
	npc:setState(npc:getStateObject('goon_alert')) -- scripts/armory_siege.lua, à chaque image
	npc.state:goToCombat()
	horde_ai.glueKeepHunting(npc)
	T.assertEqual(npc.state.id, 'goon_flashbanged')
	T.assertEqual(z.actor, npc)
end)

T.test('éclair : il se voit, et l\'élan en cours tombe', function()
	local npc = scene('chasse')
	frames(npc, 0.3)
	local st = zombie_anim.stateOf(npc)
	T.assertTrue(st.windup ~= nil or st.swipe ~= nil, 'il attaquait')
	flash(npc)
	frames(npc, 0.3)
	T.assertEqual(st.windup, nil)
	T.assertEqual(st.live, true, 'il garde une image du mod')
	T.assertEqual(zombie_anim.torsoPose(st, 'idle', 1, 1), 'pose_hit_2')
	T.assertEqual(npc:performMelee(), false, 'aucun coup, même demandé')
end)

T.test('éclair, tank : plus court ; boss : bref, et jamais au milieu d\'une attaque', function()
	local npc = scene('chasse', 'tank')
	frames(npc, 0.2)
	flash(npc)
	T.assertNear(stunned(npc, 'goon_flashbanged'), config.grenades.flash.time.tank, 0.2)
	local z
	npc, z = scene('chasse', 'tank')
	npc.__dsBoss = 'boucher'
	npc.knockUnconscious, npc.onTranquilized = function() end, function() end -- scripts/boss.lua
	local b = { z = z, phase = 'charge', cooldown = 0 }
	controller.boss = { active = { b } }
	frames(npc, 0.2)
	flash(npc)
	frames(npc, 0.5)
	T.assertEqual(npc.state.id, 'goon_alert', 'pas pendant sa charge')
	b.phase = 'chase'
	frames(npc, 0.1)
	T.assertEqual(npc.state.id, 'goon_flashbanged', 'dès qu\'elle finit')
	T.assertNear(stunned(npc, 'goon_flashbanged'), config.grenades.flash.time.boss, 0.2)
	T.assertTrue(b.cooldown > 1.5, 'pas d\'attaque spéciale au réveil')
	breathe(npc, 12)
	T.assertEqual(npc.state.id, 'goon_alert', 'le gaz ne l\'endort pas')
	T.assertTrue(npc.slowdown > 0, 'mais le ralentit')
	controller.boss = nil
end)

-- ---------------------------------------------------------------------------
-- Gaz
-- ---------------------------------------------------------------------------
for _, mode in ipairs({ 'dormant', 'aguets', 'chasse' }) do
	T.test('gaz, ' .. mode .. ' : il tousse, tombe à genoux, puis est hors de combat', function()
		local npc = scene(mode)
		frames(npc, 0.2)
		local slowed, knees, noisy, hits
		local out = breathe(npc, 12, function(t)
			if gone(npc) then return true end
			if (npc.slowdown or 0) > 0 then slowed = true end
			if npc.state.id == 'goon_dizzy' then
				knees = knees or t
				hits = hits or blows
				T.assertEqual(blows, hits, 'coup porté en suffoquant')
				local st = zombie_anim.stateOf(npc)
				if t - knees > 0.2 then T.assertEqual(st.shock, 'gas', 'il se voit') end
				if not noisy then -- le bruit d'une autre grenade ne le relève pas
					noisy = true
					npc:onHearSound(540, 0, 900, 1, player)
				end
			elseif knees then
				error('relevé en pleine suffocation : ' .. tostring(npc.state.id))
			end
		end)
		T.assertTrue(slowed, 'ralenti dès les premières bouffées')
		T.assertTrue(knees ~= nil, 'à genoux')
		T.assertNear(out - knees, 3, 0.3, 'suffocation')
		frames(npc, 0.2)
		T.assertEqual(npc.dead, true, 'hors de combat')
		T.assertEqual(counted, 1, 'compté une fois')
	end)
end

T.test('gaz : sorti du nuage à temps, il retrouve son allure', function()
	local npc = scene('chasse')
	frames(npc, 0.2)
	breathe(npc, 0.5)
	T.assertTrue(npc.slowdown > 0)
	frames(npc, 1.5)
	T.assertEqual(npc.slowdown or 0, 0)
	T.assertEqual(npc.state.id, 'goon_alert')
end)

T.test('un infecté aux aguets qui se relève d\'une chute ne reste pas figé', function()
	local npc, z = scene('aguets')
	frames(npc, 0.2)
	npc:setState(npc:getStateObject('goon_combat_tripped_get_up'))
	npc.state.getUpTime = 0
	npc.state:goToCombat()
	T.assertEqual(npc.state.id, 'goon_idle')
	T.assertEqual(z.senses, true)
end)

T.test('à terre : l\'éclair l\'y laisse plus longtemps', function()
	local npc = scene('chasse')
	frames(npc, 0.2)
	npc.__dsDown = { left = 2 }
	frames(npc, 0.1)
	flash(npc)
	T.assertEqual(npc.__dsDown.left, 2 + config.grenades.flash.downed)
	T.assertEqual(npc.state.id, 'goon_alert', 'l\'état du jeu ne change pas')
	npc.__dsDown = nil
end)

T.test('à terre dans le nuage : le jeu l\'ignore, le module l\'y fait mourir', function()
	local npc = scene('chasse')
	frames(npc, 0.2)
	npc.__dsDown = { left = 20 }
	local cloud = { class = 'gas_spreading', burnDistance = 32, getGasDamage = function() return 2 end,
		getCenter = function() return npc.x, npc.y end }
	world.getAOEActive = function() return true end
	npc.aoeTree = { query = function() return { cloud, cloud, cloud, cloud } end }
	frames(npc, 3)
	T.assertEqual(gone(npc), false, 'pas tout de suite')
	T.assertTrue(frames(npc, 6, function() return gone(npc) end) ~= nil, 'il finit par y rester')
end)

T.test('rampant : étourdi comme les autres', function()
	local npc = scene('chasse')
	npc.__dsMaim = 'crawl'
	frames(npc, 0.2)
	flash(npc)
	local spent, hits = stunned(npc, 'goon_flashbanged')
	T.assertNear(spent, 4, 0.2)
	T.assertEqual(hits, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
