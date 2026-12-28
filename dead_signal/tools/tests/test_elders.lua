-- Les vieux infectés (scripts/elders.lua) : presque aveugles, ils chassent au bruit.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
_G.actor = { POSITION_STATE = { STAND = 1, CROUCH = 2, PRONE = 3 } }
_G.noise = { SOUND_TYPES = { GUNFIRE = 2, GUNFIRE_SUPPRESSED = 13, FOOTSTEP = 1, DOORBASH = 10 },
	GUNFIRE_NOISES = { [2] = true, [13] = true } }
local controller = require('scripts/controller')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local settings = require('scripts/settings')
local species = require('scripts/species')
local elders = require('scripts/elders')
local zombie_types = require('scripts/zombie_types')
local C = config.elders

local player, wall, scene
horde_ai.glueClearLine = function() return not wall end
horde_ai.glueSetDestCached = function(npc, x, y) npc.destX, npc.destY = x, y return true end
species.walkable = function() return true end
zombie_types.applyVisual = function(npc, category) npc.look = zombie_types.variantFor(npc, category) return true end
_G.cutscene = { state = { getCutscene = function() return scene end } }

local function reset()
	player = { x = 0, y = 0, stand = 1 }
	function player:getCenter() return self.x, self.y end
	function player:getStandState() return self.stand end
	_G.getPlayerActor = function() return player end
	controller.zombies, controller.horde, controller.hordeSeq = {}, nil, 0
	controller.hordeSlowApplied, controller.gameTime, controller.alert = 1, 0, nil
	controller.elderState, controller.eldersFailed = nil, nil
	controller.currentMapID = 'iv2_map3'
	controller.director, controller.screamer, controller.spitter, controller.exploder = nil, nil, nil, nil
	controller.currentWorldObj, controller.mode = nil, 'global'
	controller.features = { zombie = true }
	controller.sheltered, controller.playerDead = false, false
	controller.rng = T.makeRng(4)
	wall, scene = false, nil
	settings.reset()
	zombie_types.spriteStatus.elder = true
	C.share, C.max = 1, 3
end

local function add(x, y, category)
	local npc = { x = x, y = y, health = 100, states = {}, filtered = 0 }
	function npc:getCenter() return self.x, self.y end
	function npc:setPathUseDelay() end
	function npc:setTargetViewAngleOverride(v) self.look_ = v end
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
	function npc:addEnemy() self.enemy = true end
	function npc:removeEvaluatedEnemy() self.enemy = false end
	function npc:filterEnemies() self.filtered = self.filtered + 1 end
	function npc:getEnemyInSight() return player end
	npc.state = npc:getStateObject('goon_idle')
	local z = { actor = npc, category = category or 'normal', wave = 0, converted = true }
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, z.category, x, y, true)
	controller:attendZombie(z)
	return z, npc
end

local function play(seconds, move)
	for _ = 1, math.floor(seconds / 0.1 + 0.5) do
		controller.gameTime = controller.gameTime + 0.1
		if move then player.x = player.x + move * 0.1 end
		elders.update(controller, 0.1, player.x, player.y)
	end
end

local function elder(x, y)
	local z, npc = add(x, y)
	play(0.1)
	return z, npc
end

T.test('seuls des infectés ordinaires, rarement, et jamais plus de trois', function()
	reset()
	C.share = 4
	local tank = add(500, 0, 'tank')
	local soldier, s = add(520, 0)
	s.__dsSoldier = true
	local boss = add(540, 0)
	boss.boss = true
	local statue = add(560, 0)
	statue.group = 'statue'
	for i = 1, 40 do add(600 + i * 10, 0) end
	play(0.2)
	local n = 0
	for _, z in ipairs(controller.zombies) do if z.elder then n = n + 1 end end
	T.assertEqual(n, 3)
	for _, z in ipairs({ tank, soldier, boss, statue }) do T.assertTrue(z.elder == nil) end
end)

T.test('même catégorie (score et vague inchangés), son allure à lui', function()
	reset()
	local z, npc = elder(300, 0)
	T.assertTrue(z.elder ~= nil)
	T.assertEqual(z.category, 'normal')
	T.assertEqual(npc.look, 'elder')
	T.assertEqual(npc.__dsVariant, 'elder')
end)

T.test('sans sa planche, personne ne devient ancien', function()
	reset()
	zombie_types.spriteStatus.elder = nil
	T.assertTrue(elder(300, 0).elder == nil)
end)

T.test('aveugle : immobile, même proche, le joueur n\'existe pas', function()
	reset()
	local z, npc = elder(40, 0)
	play(4)
	T.assertTrue(z.senses == true, 'il ne chasse pas')
	T.assertTrue(npc.getEnemyInSight() == nil)
	T.assertEqual(controller:onDetected(z, 'vue'), 'hold')
	T.assertTrue(z.senses == true)
end)

T.test('accroupi il peut bouger tout près ; debout, ses pas s\'entendent', function()
	reset()
	local z = elder(80, 0)
	player.stand = 2
	play(1, 30)
	T.assertTrue(z.senses == true, 'accroupi : silence')
	reset()
	z = elder(70, 0)
	play(0.8, 30)
	T.assertTrue(z.senses == nil, 'marche à côté de lui : il se jette')
end)

T.test('la course l\'attire de loin, sans qu\'il sache tout', function()
	reset()
	local z = elder(300, 0)
	play(0.6, -90)
	T.assertTrue(z.senses == true)
	T.assertTrue(z.probe ~= nil, 'il va vers le bruit')
end)

T.test('au contact, même immobile ; puis le silence le perd', function()
	reset()
	local z, npc = elder(15, 0)
	play(0.5)
	T.assertTrue(z.senses == nil, 'contact')
	T.assertTrue(npc.getEnemyInSight() == player, 'en chasse il retrouve ses yeux')
	npc.x = 60
	play(C.lose + 0.5)
	T.assertTrue(z.senses == true, 'perdu')
	T.assertTrue(npc.getEnemyInSight() == nil)
end)

T.test('tir et porte enfoncée : il va voir ; silencieux lointain : rien', function()
	reset()
	local z = elder(600, 0)
	elders.hear(controller, z, 0, 0, 13, player)
	T.assertTrue(z.elder.heard == nil, 'silencieux à 600 px')
	elders.hear(controller, z, 0, 0, 1, player)
	T.assertTrue(z.elder.heard == nil, 'les pas sont jugés ailleurs')
	elders.hear(controller, z, 0, 0, 2, player)
	play(0.1)
	T.assertEqual(z.probe.x, 0)
	T.assertTrue(z.senses == true, 'il va au bruit, pas sur le joueur')
	elders.hear(controller, z, 500, 50, 10, player)
	play(0.1)
	T.assertEqual(z.probe.x, 500)
end)

T.test('blessé ou prévenu, il ne devine pas où est le joueur', function()
	reset()
	local z = elder(400, 0)
	T.assertTrue(controller:wakeZombie(z, player, 'blessure') == false)
	T.assertTrue(controller:wakeZombie(z, player, 'alerte') == false)
	T.assertTrue(z.senses == true)
end)

T.test('en route il s\'arrête pour écouter, puis tâtonne', function()
	reset()
	local z, npc = elder(800, 0)
	elders.hear(controller, z, 100, 0, 2, player)
	local modes = {}
	for _ = 1, 150 do
		play(0.1)
		if z.elder.mode == 'go' then npc.x = math.max(100, npc.x - 10) end -- il avance
		modes[z.elder.mode] = true
		if z.elder.mode == 'halt' then T.assertTrue(npc.__dsStill == true and z.probe == nil) end
	end
	T.assertTrue(modes.go and modes.halt and modes.listen and modes.grope)
end)

T.test('bloqué en route, il renonce et tâtonne sur place', function()
	reset()
	local z = elder(800, 0)
	elders.hear(controller, z, 100, 0, 2, player)
	play(C.walkFor * 2 + C.halt + 0.5)
	T.assertTrue(z.elder.mode == 'listen' or z.elder.mode == 'grope')
end)

T.test('l\'option du joueur les rend ordinaires', function()
	reset()
	local z, npc = elder(300, 0)
	settings.set('ouie', 'non')
	play(0.2)
	T.assertTrue(z.elder == nil)
	T.assertTrue(npc.getEnemyInSight() == player)
end)

os.exit(T.run() and 0 or 1)
