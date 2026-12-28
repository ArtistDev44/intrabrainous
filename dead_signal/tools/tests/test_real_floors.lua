-- Étages du bunker et hordes en réserve contre le VRAI code du jeu (bytecode extrait).
--
-- Réels ici : playerActor.setPos, actor.setPos / setStartPos / save / load, goon.save / load,
-- entity.setPos, camera.setPosition, npc_spawn (trigger, spawnNPC, saveRuntime, loadRuntime).
-- Imités : affichage, corps physiques, monde. Sans _reference/game_extracted (jamais
-- distribué), le test s'annonce ignoré et réussit.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local floors = require('scripts/floors')
local far_sleep = require('scripts/far_sleep')
local data = require('scripts/antidote_data')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/actors/goon.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
package.path = package.path .. ';' .. ROOT .. '?.lua'

-- Tout global absent devient un objet inerte, nul en calcul.
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return inert('appel') end
local function number(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow' }) do meta[op] = number end
function meta.__unm() return 0 end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end

_G.print = function() end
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
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/classify', 'engine/events',
	'game/entity', 'game/npc_alertness_states', 'game/actors/states/npc_states', 'game/actors/states/state',
	'game/player/states/player_state', 'game/actor', 'game/objects/objects', 'game/objects/map_object',
	'game/objects/npc_spawn', 'game/player/player_controller', 'engine/camera' }) do
	realRequire(name)
end
local GOON, PLAYER = actor.getClassData('goon'), playerActor
local SPAWN = objects.getClassData('npc_spawn')

local now = 0
love.timer.getTime = function() return now end
cutscene.state.getCutscene = function() return nil end
translation.defaultTexts = {}
_G.getPlayerActor = function() return game.playerActor end
data.floors = {
	levels = { { x0 = 0, y0 = 0, x1 = 1136, y1 = 1136 }, { x0 = 6816, y0 = 960, x1 = 7952, y1 = 2096 } },
	links = { { name = 'descend', x0 = 100, y0 = 50, x1 = 127, y1 = 130, x = 7304, y = 1528, to = 2, key = 'ds_etage_3', sound = 'escalier' } },
}
data.reserves = { { after = 'ds_antidote', room = { 6900, 6900, 7900, 7300 }, spots = { h1 = { 4192, 2688 } } } }

--- Un acteur de cette classe du jeu, avec un corps imité : seules ses méthodes sont réelles.
local function make(class, x, y, id)
	local a = inert('acteur')
	for _, name in ipairs({ 'setPos', 'setStartPos', 'getStartPos', 'save', 'load', 'setFact', 'getFact', 'setID', 'getID' }) do
		a[name] = class[name]
	end
	a.body = { setPosition = function(self, px, py) self.x, self.y = px, py end }
	a.getCenter = function(self) return self.x, self.y end
	a.isDead = function() return false end
	a.setDead = function() end
	a.id, a.facts, a.talkTextObject, a.USE_PARTITIONING, a.items, a.states, a.stateMap = id, {}, false, false, {}, {}, {}
	a.states = setmetatable({}, nil)
	a:setStartPos(x, y)
	return a
end

-- État du joueur : playerActor.save (player_controller.lua:7727) appelle state:save().
local function walking()
	return { id = 'player_main_state', save = function(self) return { id = self.id } end }
end

T.test('le joueur : setPos du jeu déplace corps et image ; la caméra saute d un coup', function()
	local player = make(PLAYER, 110, 90, 'joueur')
	player.state = walking()
	game.playerActor = player
	local inserted, logged = 0, 0
	player.quadtree = { insert = function() inserted = inserted + 1 end }
	player.renderTree = { insert = function() inserted = inserted + 1 end }
	game.worldObject.logPlayerPosition = function() logged = logged + 1 end
	-- Vraie camera.setPosition, sur un écran de 1920 x 1080 ; ses bornes sont celles de la carte.
	camera._x, camera._y, camera.halfScrWScaled, camera.halfScrHScaled = 0, 0, 960, 540
	camera.centerCoordinates = function(_, x, y) return x - 960, y - 540 end
	camera.clampToBoundaries = function(_, x, y) return x, y end
	camera.setFinalCoordinates = function(self, x, y) self.x, self.y = x, y end
	camera.clearCameraApproachActions = function() end
	local owner = { currentMapID = 'antidote', gameTime = 0, zombies = {} }
	for _ = 1, 20 do now = now + 0.02; floors.update(owner) end
	T.assertEqual(floors.lastError, nil)
	T.assertEqual(player.x, 7304); T.assertEqual(player.y, 1528)
	T.assertEqual(player.body.x, 7304, 'le corps physique suit'); T.assertEqual(player.body.y, 1528)
	T.assertEqual(inserted, 2); T.assertEqual(logged, 1)
	T.assertEqual(camera._x, 7304 - 960); T.assertEqual(camera.targetX, 7304 - 960, 'sans glissade'); T.assertEqual(camera.midX, 7304)
	T.assertEqual(floors.of(player.x, player.y), 2)
end)

T.test('sauvegarder puis recharger à un étage : même place, aucun passage', function()
	local player = game.playerActor
	local saved = player:save()
	T.assertEqual(saved.x, 7304); T.assertEqual(saved.y, 1528); T.assertEqual(saved.state.id, 'player_main_state')
	local again = make(PLAYER, 0, 0, 'joueur')
	again.state = walking()
	actor.load(again, saved) -- playerActor.load appelle d'abord celle-ci (player_controller.lua:7751)
	T.assertEqual(again.x, 7304); T.assertEqual(again.body.y, 1528)
	game.playerActor = again
	local owner = { currentMapID = 'antidote', gameTime = 0, zombies = {} }
	for _ = 1, 100 do now = now + 0.02; floors.update(owner) end
	T.assertEqual(again.x, 7304)
end)

--- Copie sérialisée, comme dans un fichier : tables et valeurs simples seulement.
local function copy(v)
	if type(v) ~= 'table' then return (type(v) ~= 'function' and type(v) ~= 'userdata') and v or nil end
	if getmetatable(v) == meta then return nil end
	local out = {}
	for k, w in pairs(v) do out[k] = copy(w) end
	return out
end

local function sleeper(npc)
	npc.state = { id = 'goon_idle' }
	npc.getState = function(self) return self.state end
	npc.worldToGrid = nil
	return { actor = npc, category = 'normal', converted = true, senses = true }
end
local function sleepOwner(z, scene)
	cutscene.hasPlayedCutsceneID = function(_, id) return scene and id == 'ds_antidote' end
	return { currentMapID = 'antidote', gameTime = 0, zombies = { z }, isDormantZombie = function() return true end }
end

T.test('horde en réserve : close, puis en place ; une sauvegarde retient l un et l autre', function()
	local npc = make(GOON, 7000, 7000, 'h1')
	local z = sleeper(npc)
	far_sleep.update(sleepOwner(z, false), 1, 7304, 1528)
	T.assertTrue(z.held); T.assertTrue(npc.__dsDormant); T.assertEqual(npc.x, 7000)
	local before = copy(npc:save())
	T.assertEqual(before.x, 7000); T.assertEqual(before.id, 'h1')
	-- l'antidote est pris, au fond du bunker : elle rejoint la route, endormie
	far_sleep.update(sleepOwner(z, true), 1, 7304, 1528)
	T.assertEqual(npc.x, 4192); T.assertEqual(npc.body.y, 2688)
	local after = copy(npc:save())
	T.assertEqual(after.x, 4192); T.assertEqual(after.startX, 4192, 'son poste est la route : calmé, il y revient')
	-- rechargée : le jeu la repose là où elle était, sans rien demander au mod
	for _, case in ipairs({ { before, 7000 }, { after, 4192 } }) do
		local again = make(GOON, 0, 0, 'neuf')
		actor.load(again, case[1])
		T.assertEqual(again.x, case[2]); T.assertEqual(again.id, 'h1', 'même identifiant, donc même classe de zombie')
	end
	local again = make(GOON, 0, 0, 'neuf'); actor.load(again, after)
	z = sleeper(again); far_sleep.update(sleepOwner(z, true), 1, 4192, 3000)
	T.assertEqual(again.x, 4192); T.assertFalse(z.held); T.assertFalse(again.__dsDormant, 'le joueur est là : elle est aux aguets')
end)

T.test('npc_spawn du jeu : écarté, il fait apparaître un ennemi déjà en alerte et sans identité stable', function()
	local calls, spawned = {}, 0
	local realNew = actor.new
	actor.new = function(class)
		spawned = spawned + 1
		local state = setmetatable({}, { __index = function(_, name) return function(_, value) calls[name] = value == nil or value; return true end end })
		return setmetatable({}, { __index = function(_, name)
			if name == 'getState' then return function() return state end end
			return function(_, value) calls[name] = value == nil and class or value end
		end })
	end
	local spawn = setmetatable({ npcClass = 'goon', items = {}, triggered = 0, maxTriggers = 1, weapon = '', expLevel = 1 }, { __index = SPAWN })
	spawn.getCenter = function() return 10, 20 end
	T.assertTrue(spawn:trigger(true)); T.assertFalse(spawn:trigger(true), 'une seule fois : triggered est compté, et sauvegardé')
	T.assertEqual(spawned, 1); T.assertEqual(spawn.triggered, 1)
	T.assertTrue(calls.goToAlert, 'il apparaît en alerte'); T.assertEqual(calls.setAlways, true); T.assertEqual(calls.changeSuspicion, 2)
	T.assertTrue(calls.assignID, 'identifiant tiré à l\'apparition : la carte ne peut pas lui donner de classe')
	actor.new = realNew
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
