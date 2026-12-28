-- La traque des missions (hunt.lua) et la façon de chasser de chaque espèce (species.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
local controller = require('scripts/controller')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local settings = require('scripts/settings')
local species = require('scripts/species')
local hunt = require('scripts/hunt')
local H, S = config.hunt, config.species

local player, wall, scene
horde_ai.glueClearLine = function() return not wall end
horde_ai.glueSetDestCached = function(npc, x, y) npc.destX, npc.destY = x, y return true end
species.walkable = function() return true end
_G.cutscene = { state = { getCutscene = function() return scene end } }

local function reset(mapID)
	player = { x = 0, y = 0 }
	function player:getCenter() return self.x, self.y end
	_G.getPlayerActor = function() return player end
	controller.zombies, controller.horde, controller.hordeSeq = {}, nil, 0
	controller.hordeSlowApplied, controller.gameTime, controller.alert = 1, 0, nil
	controller.hunt, controller.species, controller.huntFailed = nil, nil, nil
	controller.currentMapID = mapID or 'iv2_map3'
	controller.director, controller.screamer, controller.spitter, controller.exploder = nil, nil, nil, nil
	controller.currentWorldObj, controller.mode = nil, 'global'
	controller.features = { zombie = true }
	controller.sheltered, controller.playerDead = false, false
	controller.rng = T.makeRng(4)
	wall, scene = false, nil
	settings.reset()
end

local function add(x, y, category)
	local npc = { x = x, y = y, health = 100, states = {} }
	function npc:getCenter() return self.x, self.y end
	function npc:setPathUseDelay(v) self.pathUseDelay = v end
	function npc:setTargetViewAngleOverride(v) self.look = v end
	function npc:setDestPos() end
	function npc:getStateObject(id)
		if not self.states[id] then
			local state = { id = id }
			function state:goToAlert() return npc:setState(npc:getStateObject('goon_alert')) end
			self.states[id] = state
		end
		return self.states[id]
	end
	function npc:setState(state) self.state = state return true end
	function npc:getState() return self.state end
	function npc:isDead() return false end
	npc.state = npc:getStateObject('goon_idle')
	local z = { actor = npc, category = category or 'normal', wave = 0, converted = true }
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, z.category, x, y, true)
	controller:attendZombie(z)
	return z, npc
end

local function play(seconds)
	for _ = 1, math.floor(seconds / 0.1 + 0.5) do
		controller.gameTime = controller.gameTime + 0.1
		hunt.update(controller, 0.1, player.x, player.y)
		species.update(controller, 0.1, player.x, player.y)
	end
end

--- En chasse, sans passer par le réveil du jeu.
local function chase(z)
	z.senses, z.tracks, z.sees = nil, true, true
	return z
end

local function dist(x, y) return math.sqrt((x - player.x) ^ 2 + (y - player.y) ^ 2) end

T.test('missions : campagne et ANTIDOTE, pas SOURDINE ; une mission peut être retirée', function()
	T.assertTrue(hunt.allowed('iv2_map3'))
	T.assertTrue(hunt.allowed('antidote'))
	T.assertTrue(hunt.allowed('iv1_5'))
	T.assertFalse(hunt.allowed('sourdine_1'))
	T.assertFalse(hunt.allowed('iv2_hideout'))
	T.assertFalse(hunt.allowed('quarantine'))
	T.assertFalse(hunt.allowed('iv2_merc_intro'))
	H.missions.iv2_map3 = false
	T.assertFalse(hunt.allowed('iv2_map3'))
	H.missions.iv2_map3 = true
end)

T.test('début de mission : personne ne bouge pendant le délai de grâce', function()
	reset()
	local z = add(600, 0)
	play(H.grace - 1)
	T.assertEqual(hunt.count(controller), 0)
	T.assertEqual(z.probe, nil)
end)

T.test('proche et aux aguets : il vient au pas vers une position approximative, sans apparaître', function()
	reset()
	local z, npc = add(600, 0)
	play(H.grace + 1)
	T.assertEqual(hunt.count(controller), 1)
	T.assertTrue(z.senses, 'il ne sait pas où est le joueur')
	T.assertTrue(z.probe ~= nil)
	local off = dist(z.probe.x, z.probe.y)
	T.assertTrue(off > 0 and off <= H.fuzz, tostring(off))
	T.assertEqual(npc.WALK_SPEED, 35 * config.zombies.normal.speedMult)
	T.assertEqual(npc.x, 600, 'jamais déplacé')
	T.assertEqual(#controller.zombies, 1)
end)

T.test('au-delà de la portée, endormi, ou option coupée : rien ; ni sur SOURDINE', function()
	reset()
	add(H.range + 100, 0)
	local sleeper = add(300, 0)
	sleeper.dormant, sleeper.senses = true, nil
	play(H.grace + 2)
	T.assertEqual(hunt.count(controller), 0)
	reset()
	add(600, 0)
	settings.set('traque', 'non')
	play(H.grace + 2)
	T.assertEqual(hunt.count(controller), 0)
	reset('sourdine_1')
	add(600, 0)
	play(H.grace + 2)
	T.assertEqual(hunt.count(controller), 0)
end)

T.test('personnage de scène, assiégeant, réserve : laissés tranquilles', function()
	reset()
	local _, named = add(500, 0)
	named.id = 'guard_captain'
	add(520, 0).held = true
	add(540, 0).besieger = true
	local _, boss = add(560, 0, 'tank')
	boss.__dsBoss = 'boucher'
	play(H.grace + 2)
	T.assertEqual(hunt.count(controller), 0)
end)

T.test('petits groupes, plafond et pauses', function()
	reset()
	for i = 1, 12 do add(600 + i * 10, 0) end
	play(H.grace + 1)
	local first = hunt.count(controller)
	T.assertTrue(first >= H.groupMin and first <= H.groupMax, tostring(first))
	play(H.groupPause / 2)
	T.assertEqual(hunt.count(controller), first, 'pause entre deux groupes')
	for _ = 1, 8 do
		play(H.groupPause)
		T.assertTrue(hunt.count(controller) <= H.maxActive)
	end
end)

T.test('cinématique : tout s\'arrête, puis un répit', function()
	reset()
	local z = add(600, 0)
	play(H.grace + 1)
	scene = {}
	play(1)
	T.assertEqual(hunt.count(controller), 0)
	T.assertEqual(z.probe, nil)
	scene = nil
	play(H.afterScene - 2)
	T.assertEqual(hunt.count(controller), 0)
end)

T.test('porte close qu\'il n\'ouvre pas : il renonce et ne repart pas tout de suite', function()
	reset()
	add(600, 0)
	play(H.grace + 1)
	play(H.giveUp + 1)
	T.assertEqual(hunt.count(controller), 0)
end)

T.test('approches différentes : le coureur guette, le cracheur et le hurleur restent au loin', function()
	reset()
	local run, npc = add(700, 0, 'sprinter')
	play(H.grace + 1)
	T.assertTrue(npc.__dsStill, 'il guette avant de bondir')
	T.assertEqual(run.probe, nil)
	play(H.species.sprinter.halt)
	T.assertEqual(npc.__dsStep, H.species.sprinter.step)
	for _, kind in ipairs({ 'spitter', 'screamer' }) do
		reset()
		local z, far = add(H.species[kind].standoff - 20, 0, kind)
		play(H.grace + 1)
		T.assertTrue(far.__dsStill, kind)
		T.assertEqual(z.probe, nil, kind)
	end
end)

T.test('un bruit prend le pas sur la traque', function()
	reset()
	local z = add(600, 0)
	play(H.grace + 1)
	T.assertTrue(z.stalk ~= nil)
	controller:investigate(z, 100, 100)
	T.assertEqual(z.stalk, nil)
end)

-- --- Les espèces en chasse -----------------------------------------------------

T.test('classiques : au pas lent, de deux côtés différents', function()
	reset()
	local a, na = add(600, 0)
	local b = add(600, 10)
	chase(a) chase(b)
	play(0.5)
	T.assertEqual(na.__dsStep, S.normal.step)
	T.assertTrue(a.styleGoal.y * b.styleGoal.y < 0, 'ils encerclent')
end)

T.test('classique derrière un tank : il s\'engouffre à sa suite ; le tank va tout droit', function()
	reset()
	local tank = chase(add(400, 0, 'tank'))
	local z = chase(add(520, 0))
	play(0.5)
	T.assertEqual(tank.styleGoal, nil)
	T.assertTrue(tank.directUntil > controller.gameTime)
	T.assertEqual(z.styleGoal.x, 400)
	T.assertTrue(species.stubborn(tank) > 1 and species.stubborn(z) == 1)
end)

T.test('soldat : avance puis s\'arrête pour écouter', function()
	reset()
	local z, npc = add(500, 0)
	npc.__dsSoldier = true
	chase(z)
	play(S.soldier.advance + 0.4)
	T.assertTrue(npc.__dsStill)
	T.assertTrue(controller:isZombieBusy(z))
	play(S.soldier.listen)
	T.assertEqual(npc.__dsStill, nil)
end)

T.test('coureur : guette immobile puis charge de biais ; au contact, plus de ruse', function()
	reset()
	local z, npc = add(400, 0, 'sprinter')
	chase(z)
	play(0.3)
	T.assertTrue(npc.__dsStill)
	play(S.sprinter.lurk)
	T.assertEqual(npc.__dsStill, nil)
	T.assertEqual(npc.__dsStep, S.sprinter.burst)
	T.assertTrue(math.abs(z.styleGoal.y) > 50)
	npc.x = S.contact - 10
	play(0.3)
	T.assertEqual(npc.__dsStill, nil)
	T.assertEqual(z.styleGoal, nil)
end)

T.test('touché pendant qu\'il guette : il fonce', function()
	reset()
	local z, npc = add(400, 0, 'sprinter')
	chase(z)
	play(0.3)
	npc.health = 60
	play(0.2)
	T.assertEqual(npc.__dsStill, nil)
	T.assertEqual(npc.__dsStep, nil)
end)

T.test('cracheur : recule quand on approche, se décale à bonne distance', function()
	reset()
	local z = chase(add(100, 0, 'spitter'))
	play(0.3)
	T.assertTrue(z.styleGoal.x > 100, 'il s\'éloigne')
	z.actor.x = 260
	play(0.5)
	T.assertTrue(math.abs(z.styleGoal.y) > 30, 'il se replace de côté')
end)

T.test('explosif : au pas derrière les autres, puis se jette', function()
	reset()
	local lead = chase(add(360, 40))
	local z, npc = add(450, 40, 'exploder')
	chase(z)
	play(0.3)
	T.assertEqual(npc.__dsStep, S.exploder.step)
	T.assertEqual(z.styleGoal.x, lead.actor.x)
	npc.x = 150
	play(0.3)
	T.assertEqual(npc.__dsStep, S.exploder.burst)
	T.assertEqual(z.styleGoal, nil)
end)

T.test('hurleur : il fuit celui qui vient sur lui', function()
	reset()
	local z = chase(add(120, 0, 'screamer'))
	play(0.3)
	T.assertTrue(z.styleGoal.x > 120)
end)

T.test('rampant : à plat à l\'affût, puis il se jette', function()
	reset()
	local z, npc = add(300, 0)
	npc.__dsMaim = 'crawl'
	chase(z)
	play(0.3)
	T.assertTrue(npc.__dsStill)
	npc.x = S.crawler.near - 5
	play(0.3)
	T.assertEqual(npc.__dsStill, nil)
	T.assertEqual(npc.__dsStep, S.crawler.burst)
end)

T.test('boss et module coupé : rien ne change ; hors mode zombie, tout est rendu', function()
	reset()
	local z, npc = add(400, 0, 'tank')
	npc.__dsBoss, z.boss = 'boucher', 'boucher'
	chase(z)
	play(1)
	T.assertEqual(npc.__dsStep, nil)
	T.assertEqual(z.directUntil, nil)
	local run, other = add(400, 50, 'sprinter')
	chase(run)
	play(0.3)
	T.assertTrue(other.__dsStill)
	controller.features = {}
	play(0.1)
	T.assertEqual(other.__dsStill, nil)
	T.assertEqual(run.style, nil)
end)

os.exit(T.run() and 0 or 1)
