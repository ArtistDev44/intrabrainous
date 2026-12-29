-- ANTIDOTE, fluidité : les boucles de chaque image ne traitent que les infectés proches, plus
-- quelques lointains à tour de rôle ; personne n'est oublié. Vrais controller, far_sleep,
-- barricade et global_mode ; seuls les ennemis et la carte sont imités.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
local controller = require('scripts/controller')
local config = require('scripts/config')
local data = require('scripts/antidote_data')
local near_zombies = require('scripts/near_zombies')
local barricade = require('scripts/barricade')
local global_mode = require('scripts/global_mode')
local far = config.horde.far
_G.cutscene = { hasPlayedCutsceneID = function() return false end }
data.reserves, data.floors = nil, nil

local TOTAL, CLOSE = 585, 40 -- comme sur la carte livrée
local player, calls, killed

local function makeGoon(x, y)
	local npc = { x = x, y = y, health = 75, states = {}, visits = 0 }
	function npc:getCenter() calls = calls + 1 return self.x, self.y end
	function npc:isDead() calls = calls + 1 self.visits = self.visits + 1 return self.dead == true end
	function npc:isUnconscious() calls = calls + 1 return false end
	function npc:getStateObject(id)
		self.states[id] = self.states[id] or { id = id, update = function() end }
		return self.states[id]
	end
	function npc:setState(state) self.state = state return true end
	function npc:getState() return self.state end
	npc.state = npc:getStateObject('goon_idle')
	return npc
end

local function reset(total, close)
	player = { x = 0, y = 0 }
	function player:getCenter() return self.x, self.y end
	function player:getMaxHealth() return 100 end
	_G.getPlayerActor = function() return player end
	controller.zombies, controller.horde, controller.hordeSeq = {}, nil, 0
	controller.hordeSlowApplied, controller.gameTime = 1, 0
	near_zombies.forget(controller)
	controller.currentMapID, controller.farFailed, controller.mode = 'antidote', nil, 'global'
	controller.director, controller.screamer, controller.surround, controller.surroundTimer = nil, nil, nil, 0
	controller.chaseCursor, controller.sightCursor, controller.voiceGate = 0, 0, 0
	calls, killed = 0, 0
	controller.notifyZombieKilled = function(_, z) killed = killed + 1 z.dsKilled = true end
	for i = 1, total do
		local x = i <= close and 200 + i * 15 or 3000 + i * 20
		local npc = makeGoon(x, 0)
		local z = { actor = npc, category = 'normal', wave = 0, converted = true }
		controller.zombies[i] = z
		controller:registerHordeZombie(npc, 'normal', x, 0, true)
		controller:attendZombie(z)
	end
end

--- Une image : le début de controller:update, puis les boucles de updateGlobal.
local function frame()
	near_zombies.step(controller)
	controller.gameTime = controller.gameTime + 1 / 60
	controller:pruneZombies()
	controller:updateHorde(1 / 60)
	controller:updateZombieEffects(1 / 60)
	controller:updateStuckZombies()
end
local function frames(n) for _ = 1, n do frame() end end

T.test('585 infectés dont 545 lointains endormis : une image n\'en interroge qu\'une cinquantaine', function()
	reset(TOTAL, CLOSE)
	frames(40) -- far_sleep est passé
	calls = 0
	frames(20)
	local perFrame = calls / 20
	T.assertTrue(perFrame < 6 * CLOSE + 100, 'appels au jeu par image : ' .. perFrame)
	T.assertEqual(#near_zombies.list(controller), CLOSE + math.ceil((TOTAL - CLOSE) / near_zombies.TURN))
	T.assertEqual(#controller.zombies, TOTAL, 'la horde reste entière')
end)

T.test('personne n\'est oublié : chaque lointain repasse à chaque tour', function()
	reset(TOTAL, CLOSE)
	frames(40)
	for _, z in ipairs(controller.zombies) do z.actor.visits = 0 end
	frames(near_zombies.TURN)
	for i, z in ipairs(controller.zombies) do
		T.assertTrue(z.actor.visits >= 1, 'infecté ' .. i .. ' jamais revu')
	end
end)

T.test('un lointain blessé se réveille à l\'image même et rejoint les proches', function()
	reset(TOTAL, CLOSE)
	frames(40)
	local z = controller.zombies[TOTAL]
	T.assertTrue(near_zombies.isAway(z))
	z.actor.health = 40
	frame()
	T.assertFalse(controller:isDormantZombie(z), 'réveillé')
	T.assertFalse(near_zombies.isAway(z))
	near_zombies.step(controller)
	local found = false
	for _, other in ipairs(near_zombies.list(controller)) do found = found or other == z end
	T.assertTrue(found)
end)

T.test('un lointain mort sans que le jeu le dise est compté une fois, en un tour au plus', function()
	reset(TOTAL, CLOSE)
	frames(40)
	controller.zombies[TOTAL].actor.dead = true
	frames(near_zombies.TURN)
	T.assertEqual(killed, 1)
	T.assertEqual(#controller.zombies, TOTAL - 1)
	frames(near_zombies.TURN)
	T.assertEqual(killed, 1)
end)

T.test('étage du bunker : joueur déplacé d\'un coup, les marques tombent aussitôt', function()
	reset(TOTAL, CLOSE)
	frames(40)
	player.x = 3000 + 300 * 20
	near_zombies.step(controller)
	T.assertEqual(#near_zombies.list(controller), TOTAL)
	frames(2)
	local z = controller.zombies[300]
	T.assertFalse(near_zombies.isAway(z)); T.assertFalse(z.actor.__dsDormant)
	T.assertTrue(near_zombies.isAway(controller.zombies[1]), 'ceux du départ sont maintenant loin')
end)

T.test('ailleurs (vagues, autres cartes) : la liste du contrôleur, telle quelle', function()
	reset(30, 0)
	controller.currentMapID = 'quarantine'
	frames(40)
	T.assertEqual(near_zombies.list(controller), controller.zombies)
end)

T.test('la vue du contrôleur ne change que la liste des infectés', function()
	reset(TOTAL, CLOSE)
	frames(40)
	local view = near_zombies.view(controller)
	T.assertEqual(view.zombies, near_zombies.list(controller))
	T.assertEqual(view.currentMapID, 'antidote')
	view.essai = 7
	T.assertEqual(controller.essai, 7)
	controller.essai = nil
end)

T.test('barricades : seules les portes sont gardées parmi les objets de la carte', function()
	local objects = {}
	for i = 1, 10000 do objects[i] = { class = 'decor', x = i, y = 0 } end
	local door = { class = 'door', x = 10, y = 0 }
	objects[5000] = door
	local api = barricade.new({ enabled = true }, { grid = {} })
	T.assertTrue(api:update(1 / 60, { zombies = {}, doors = objects, now = 0 }))
	T.assertEqual(#api:getState().doors, 1)
	T.assertEqual(api:getState().doors[1], door)
	objects[#objects + 1] = { class = 'keycard_door', x = 20, y = 0 } -- porte ajoutée en jeu
	api:update(1 / 60, { zombies = {}, doors = objects, now = 0 })
	T.assertEqual(#api:getState().doors, 2)
end)

T.test('cases accessibles : le parcours étalé rend exactement le même résultat', function()
	local W, H = 60, 50
	local states = {}
	for y = 1, H do
		for x = 1, W do
			local wall = x == 1 or y == 1 or x == W or y == H or (x == 30 and y ~= 25)
			states[y * (W + 1) + x] = wall and 2 or 0
		end
	end
	local tiles = { getSize = function() return W, H end, getTileSize = function() return 32, 32 end,
		getTileIndex = function(_, x, y) return y * (W + 1) + x end,
		worldToGrid = function(_, x, y) return math.floor(x / 32) + 1, math.floor(y / 32) + 1 end }
	local saved = _G.game
	_G.game = { worldObject = { getPathfindingGrid = function() return states end,
		getFloorTileGrid = function() return tiles end } }
	local whole = global_mode.reachablePoints(200, 200)
	local search, steps, points = global_mode.reachStart(200, 200), 0, nil
	repeat points, steps = global_mode.reachStep(search, 100), steps + 1 until points or steps > 1000
	_G.game = saved
	T.assertTrue(steps > 20, 'réparti sur plusieurs images')
	T.assertTrue(#whole > 1000)
	T.assertEqual(#points, #whole)
	for i, p in ipairs(whole) do
		T.assertEqual(points[i].x .. ',' .. points[i].y .. ',' .. points[i].d, p.x .. ',' .. p.y .. ',' .. p.d)
	end
end)

T.run()
