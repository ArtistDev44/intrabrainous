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
	boss.__dsBoss = 'blinde'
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

T.test('en traque, aucune espèce ne s\'arrête pour guetter, même tout près', function()
	for _, kind in ipairs({ 'normal', 'soldier', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer', 'crawler' }) do
		reset()
		local z, npc = add(700, 0, (kind == 'soldier' or kind == 'crawler') and 'normal' or kind)
		npc.__dsSoldier, npc.__dsMaim = kind == 'soldier' or nil, kind == 'crawler' and 'crawl' or nil
		play(H.grace + 1)
		for _, x in ipairs({ 700, 350, 280, 140, 70 }) do
			npc.x = x
			for _ = 1, 40 do
				play(0.1)
				T.assertEqual(npc.__dsStill, nil, kind .. ' à ' .. x)
				T.assertTrue(z.probe ~= nil, kind .. ' à ' .. x .. ' : en marche')
			end
		end
		T.assertEqual(npc.__dsStep, H.species[kind] and H.species[kind].step, kind)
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

T.test('en chasse, chaque espèce a son pas ; aucune ne s\'arrête ni ne vise à côté', function()
	local steps = { normal = S.normal.step, soldier = S.soldier.step, tank = S.tank.step,
		exploder = S.exploder.step }
	for _, kind in ipairs({ 'normal', 'soldier', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer', 'crawler' }) do
		reset()
		local z, npc = add(600, 0, (kind == 'soldier' or kind == 'crawler') and 'normal' or kind)
		npc.__dsSoldier, npc.__dsMaim = kind == 'soldier' or nil, kind == 'crawler' and 'crawl' or nil
		chase(z)
		chase(add(560, 10, 'tank')) -- ni à la suite d'un tank, ni derrière un autre
		for _, x in ipairs({ 600, 400, 300, 200, 120, 60 }) do
			npc.x = x
			for _ = 1, 30 do
				play(0.1)
				T.assertEqual(npc.__dsStill, nil, kind .. ' à ' .. x)
				T.assertFalse(controller:isZombieBusy(z), kind .. ' à ' .. x)
				T.assertEqual(z.styleGoal, nil, kind .. ' à ' .. x)
			end
			if x == 600 and kind ~= 'crawler' then T.assertEqual(npc.__dsStep, steps[kind], kind) end
		end
	end
	T.assertTrue(species.stubborn({ category = 'tank' }) > 1 and species.stubborn({ category = 'normal' }) == 1)
end)

T.test('touché, ou le joueur tout près : le classique fonce ; le tank garde son pas', function()
	reset()
	local z, npc = add(400, 0)
	local _, tank = chase(add(400, 60, 'tank')), controller.zombies[2].actor
	chase(z)
	play(0.3)
	T.assertEqual(npc.__dsStep, S.normal.step)
	npc.health, tank.health = 60, 60
	play(0.2)
	T.assertEqual(npc.__dsStep, nil)
	T.assertEqual(tank.__dsStep, S.tank.step)
	play(S.hitRush + 0.2)
	T.assertEqual(npc.__dsStep, S.normal.step)
	npc.x = S.contact - 10
	play(0.2)
	T.assertEqual(npc.__dsStep, nil)
end)

T.test('explosif : au pas, puis il se jette', function()
	reset()
	local z, npc = add(450, 40, 'exploder')
	chase(z)
	play(0.3)
	T.assertEqual(npc.__dsStep, S.exploder.step)
	npc.x = 150
	play(0.3)
	T.assertEqual(npc.__dsStep, S.exploder.burst)
end)

T.test('rampant : il se traîne par à-coups, sans jamais attendre', function()
	reset()
	local z, npc = add(300, 0)
	npc.__dsMaim = 'crawl'
	chase(z)
	local fast = 0
	for _ = 1, 74 do -- deux cycles
		play(0.1)
		if npc.__dsStep == S.crawler.burst then fast = fast + 0.1 end
	end
	T.assertTrue(math.abs(fast - 2 * S.crawler.pounce) < 0.4, 'à-coups : ' .. fast)
end)

T.test('soldat qui a perdu le joueur : il fouille autour, sans pause', function()
	reset()
	local z, npc = add(500, 0)
	npc.__dsSoldier = true
	chase(z)
	z.sees, z.goalX, z.goalY = false, 500, 0
	play(0.5)
	T.assertTrue(math.abs(math.sqrt((z.goalX - 500) ^ 2 + z.goalY ^ 2) - S.soldier.searchRadius) < 1)
	T.assertEqual(npc.__dsStill, nil)
end)

T.test('boss et module coupé : rien ne change ; hors mode zombie, tout est rendu', function()
	reset()
	local z, npc = add(400, 0, 'tank')
	npc.__dsBoss, z.boss = 'blinde', 'blinde'
	chase(z)
	play(1)
	T.assertEqual(npc.__dsStep, nil)
	local walker, other = add(400, 50)
	chase(walker)
	play(0.3)
	T.assertEqual(other.__dsStep, S.normal.step)
	controller.features = {}
	play(0.1)
	T.assertEqual(other.__dsStep, nil)
	T.assertEqual(walker.style, nil)
end)

os.exit(T.run() and 0 or 1)
