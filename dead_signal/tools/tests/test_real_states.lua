-- DEAD SIGNAL — bruits délivrés aux VRAIS états du jeu (bytecode extrait).
--
-- Les autres tests imitent les états du goon : ils ne pouvaient pas montrer que
-- alert.onHearSound renvoie le bruit à actor:getState() quand le sursaut est
-- refusé, d'où un dépassement de pile en jeu (24/12/2026, iv2_map16).
-- Ici, idle, suspicion, alert et look_around sont ceux du jeu ; seuls l'acteur
-- et le monde sont imités. Sans _reference/game_extracted (jamais distribué),
-- le test s'annonce ignoré et réussit.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local horde_ai = require('scripts/horde_ai')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/actors/states/alert.lua', 'rb')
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
-- Classes d'objets : un identifiant par nom, comme dans le jeu.
_G.objects = setmetatable({}, { __index = function(t, key)
	local value = function(name) return 'objects.' .. key .. '.' .. tostring(name) end
	rawset(t, key, value)
	return value
end })
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'game/noise',
	'game/actors/states/npc_states', 'game/actors/states/state',
	'game/actors/states/base_goon_state', 'game/actors/states/idle',
	'game/actors/states/suspicion', 'game/actors/states/alert',
	'game/actors/states/look_around', 'game/actors/states/startled_combat' }) do
	realRequire(name)
end

local SOUND = noise.SOUND_TYPES
local PLAYER = { PLAYER = true, id = 7, class = { PLAYER = true, ACTOR = true } }
function PLAYER:getPos() return self.x, 0 end
function PLAYER:getOfflimits() return nil end
game.getObjectByID = function(id) return id == 7 and PLAYER or nil end

-- ---------------------------------------------------------------------------
-- Acteur imité, états réels
-- ---------------------------------------------------------------------------
local function makeNPC(spotted, bait)
	local npc = inert('npc')
	npc.stateMap = {}
	npc.ALERT_STATE, npc.IDLE_STATE = 'goon_alert', 'goon_idle'
	npc.SUSPICION_STATE = 'goon_suspicion'
	npc.suspicion, npc.suspicionThreshold = 0, 100
	npc.setStates = 0
	npc.grid = inert('grid')
	npc.grid.worldToGrid = function(_, x, y) return math.floor(x / 16), math.floor(y / 16) end
	npc.getPos = function() return 0, 0 end
	local display = inert('display')
	npc.getInfoDisplay = function() return display end
	npc.getHearPos = function(self) return rawget(self, 'hx'), rawget(self, 'hy') end
	npc.setHearPos = function(self, x, y) rawset(self, 'hx', x) rawset(self, 'hy', y) end
	npc.setDestPos = function(self, x, y) rawset(self, 'dx', x) rawset(self, 'dy', y) end
	npc.getTargetPos = function() return nil end
	npc.getStress = function() return 0 end
	npc.getSuspicion = function(self) return self.suspicion end
	npc.changeSuspicion = function() end
	npc.getPlayerBaitPosDistance = function() return bait or 9999 end
	npc.getEnemy = function() return true end
	npc.isDead = function() return false end
	npc.isUnconscious = function() return false end
	npc.getState = function(self) return rawget(self, 'state') end
	npc.getAlertnessStateID = function(self) return self.state.alertnessStateID end
	npc.getStateObject = function(self, id)
		if not rawget(self.stateMap, id) then
			assert(npcStates.registeredByID[id], 'état inconnu ' .. tostring(id))
			local state = npcStates:instantiate(id)
			state.actor, state.avatar = self, inert('avatar')
			state.killzonePrevention = inert('killzone')
			-- Le pire cas : même calme, il sursaute à une porte enfoncée.
			state.expConfig = { doorbashStressCombat = -1, gunfireStressCombat = 50 }
			self.stateMap[id] = state
		end
		return self.stateMap[id]
	end
	npc.setState = function(self, state)
		self.setStates = self.setStates + 1
		rawset(self, 'state', state)
		return true
	end
	rawset(npc, 'state', npc:getStateObject('goon_idle'))
	npc.__dsDormant, npc.__dsSenses = false, true
	npc.__dsSetStateWrapped = false
	npc.__dsOnDetect = function(self)
		if not spotted then return false end
		self.__dsSenses = false
		return true
	end
	return npc
end

local function hear(npc, kind, distance)
	PLAYER.x = distance -- le bruit vient de l'endroit où il se trouve
	local state = npc:getState()
	state:onHearSound(distance, 0, 400, kind, { id = 7, class = PLAYER.class })
end

local STATES = { 'goon_idle', 'goon_suspicion', 'goon_alert', 'goon_look_around' }
local function eachCase(run)
	for _, id in ipairs(STATES) do
		for name, kind in pairs(SOUND) do
			for _, distance in ipairs({ 10, 390 }) do
				run(id, name, kind, distance)
			end
		end
	end
end

T.test('sans le mod : le vrai code sait traiter ces bruits', function()
	local npc = makeNPC(false)
	npc:setState(npc:getStateObject('goon_alert'))
	hear(npc, SOUND.FOOTSTEP, 390)
	T.assertEqual(npc.dx, 24, 'il va vers le bruit')
end)

T.test('aux aguets : aucun bruit ne boucle, le zombie va vers le bruit', function()
	eachCase(function(id, name, kind, distance)
		local label = id .. ' / ' .. name .. ' / ' .. distance
		local npc = makeNPC(false)
		horde_ai.glueSimplify(npc)
		npc:setState(npc:getStateObject(id))
		local ok, err = pcall(hear, npc, kind, distance)
		T.assertTrue(ok, label .. ' : ' .. tostring(err))
		T.assertEqual(npc.dx, math.floor(distance / 16), label)
		T.assertTrue(npc.setStates < 6, label)
		T.assertEqual(npc.__dsSenses, true, label)
	end)
end)

T.test('leurre tout proche : un bruit comme un autre', function()
	for _, id in ipairs(STATES) do
		local npc = makeNPC(false, 0)
		horde_ai.glueSimplify(npc)
		npc:setState(npc:getStateObject(id))
		local ok, err = pcall(hear, npc, SOUND.OBJECTS, 390)
		T.assertTrue(ok, id .. ' : ' .. tostring(err))
		T.assertEqual(npc.dx, 24, id)
	end
end)

T.test('repéré sur un bruit : la chasse commence, sans boucle', function()
	eachCase(function(id, name, kind, distance)
		local npc = makeNPC(true)
		horde_ai.glueSimplify(npc)
		npc:setState(npc:getStateObject(id))
		local ok, err = pcall(hear, npc, kind, distance)
		T.assertTrue(ok, id .. ' / ' .. name .. ' : ' .. tostring(err))
	end)
end)

--- Hurleur : un zombie, pas le joueur.
local SCREAMER = { id = 8, class = { ACTOR = true, ENEMY = true } }
function SCREAMER:getPos() return 390, 0 end

T.test('cri d un hurleur : chaque état va vers lui, sans boucle ni alerte magique', function()
	local byID = game.getObjectByID
	game.getObjectByID = function(id) return id == 8 and SCREAMER or byID(id) end
	for _, id in ipairs(STATES) do
		local npc = makeNPC(false)
		horde_ai.glueSimplify(npc)
		npc:setState(npc:getStateObject(id))
		local ok, err = pcall(function()
			npc:getState():onHearSound(390, 0, 400, SOUND.PERSON, { id = 8, class = SCREAMER.class })
		end)
		T.assertTrue(ok, id .. ' : ' .. tostring(err))
		T.assertEqual(npc.dx, 24, id)
		T.assertTrue(npc.setStates < 6, id)
		T.assertEqual(npc.__dsSenses, true, id)
	end
	game.getObjectByID = byID
end)

T.test('vrai noise:emit : les auditeurs sont cherchés à la distance réglée', function()
	local config = require('scripts/config')
	local screamer = require('scripts/screamer')
	local reach, kind = nil, nil
	local oldTree, oldEmit = noise.recipientQuadTree, noise.emit
	noise.recipientQuadTree = { execute = function(_, x) reach = 1000 - x end }
	noise.emit = function(self, x, y, radius, emitter, soundType, travel)
		kind = soundType
		return oldEmit(self, x, y, radius, emitter, soundType, travel)
	end
	local npc = makeNPC(false)
	npc.getCenter = function() return 1000, 0 end
	npc.canEmitNoise = function() return true end
	npc.PLAYER = false
	local player = { getCenter = function() return 900, 0 end,
		runGenericRaycastNoObject = function() return {} end }
	local cfg = {}
	for k, v in pairs(config.screamer) do cfg[k] = v end
	cfg.firstDelay = 0
	local failures = {}
	local api = screamer.new(cfg, { log = function(m) failures[#failures + 1] = m end,
		isDisabled = function() return false end, world = { BITMASK_WORLD = 1 },
		cutscene = { state = {} } })
	npc.pathUseDelay = 0
	for _ = 1, 80 do
		api:update(1 / 60, { zombies = { { actor = npc, category = 'screamer' } }, player = player })
	end
	noise.recipientQuadTree, noise.emit = oldTree, oldEmit
	T.assertEqual(#failures, 0, tostring(failures[1]))
	T.assertEqual(reach, config.screamer.noiseRange)
	T.assertEqual(kind, SOUND.PERSON)
end)

T.test('en chasse : un bruit resté en attente est sans effet', function()
	for name, kind in pairs(SOUND) do
		local npc = makeNPC(false)
		horde_ai.glueSimplify(npc)
		npc.__dsSenses = false
		npc:setState(npc:getStateObject('goon_alert'))
		local ok, err = pcall(hear, npc, kind, 10)
		T.assertTrue(ok, name .. ' : ' .. tostring(err))
		T.assertEqual(rawget(npc, 'dx'), nil, name)
	end
end)

T.test('retour après la mort : un zombie reprend son état sauvegardé, même refusé en jeu', function()
	for _, id in ipairs({ 'goon_alert', 'goon_look_around', 'goon_suspicion' }) do
		local npc = makeNPC(false)
		horde_ai.glueSimplify(npc)
		npc.__dsDormant = true
		local saved = npc:getStateObject(id)
		rawset(npc, 'state', nil)
		rawset(npc, 'reseting', true)
		npc:setState(saved, true)
		T.assertEqual(npc:getState(), saved, id .. ' : sans état, le jeu plante')
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
