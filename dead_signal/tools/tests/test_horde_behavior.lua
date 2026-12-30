-- DEAD SIGNAL — comportement simple des zombies éveillés et vagues figées.
--
-- Le faux goon ci-dessous reproduit les pièges relevés dans les dumps :
--   goon_combat_tripped.update : corps statique après 0,3 s, relevé à 1,3 s ;
--   seul goon_combat_tripped_get_up.onLeave rend le corps dynamique ;
--   goon_combat_tripped_get_up.goToAlert refuse toujours ;
--   base_goon_state.goToCombat sans arme -> goToFear ;
--   handleDestPosApproach ne demande rien si destPos == targetPos ;
--   goon.takeDamage : mêlée fatale -> inconscient, jamais isDead.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local controller = require('scripts/controller')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local wd = require('scripts/wave_director')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(key, fallback) return fallback end
config.debug = false

-- ---------------------------------------------------------------------------
-- Faux goon : classes d'états partagées, une instance d'état par acteur
-- ---------------------------------------------------------------------------
local base = {}
function base:setAlways(value) self.always = value end
function base:setCanSearch() end
function base:updateTasks() return false end
function base:onEntered() end
function base:onLeave() end
function base:update() end
function base:go(id) self.actor:setState(self.actor:getStateObject(id)) return true end
function base:goToAlert() return self:go('goon_alert') end
function base:goToFear() return self:go('goon_fear') end
function base:goToCombat() return self:goToFear() end
function base:goToIdle() return self:go('goon_idle') end
function base:onHearSound() end
function base:goToStartle()
	self.actor.display:displayStartled()
	return self:go('goon_startled_combat')
end
function base:goToLookAround() return self:go('goon_look_around') end
function base:goToSuspicion() return self:go('goon_suspicion') end
function base:handleDestPosApproach()
	local npc = self.actor
	if npc.destX == nil then return end
	if npc.destX == npc.targetX and npc.destY == npc.targetY then return end
	npc.targetX, npc.targetY = npc.destX, npc.destY
	npc.path = { { npc.destX, npc.destY } }
	npc.pathRequests = npc.pathRequests + 1
	self.pathHold = 0.4
end

local classes = {}
local function class(id, methods)
	methods.id = id
	classes[id] = setmetatable(methods, { __index = base })
end
class('goon_idle', {
	update = function(self) self.actor.vanillaScans = self.actor.vanillaScans + 1 end,
	-- idle.lua:2264 : un bruit donne un soupçon dirigé vers le BRUIT.
	onHearSound = function(self, x, y)
		self:goToSuspicion()
		self.actor:setDestPos(self.actor.grid:worldToGrid(x, y))
	end,
	-- idle.lua:2171 : joueur vu de près, ou jauge de détection pleine.
	onSightHitPlayer = function(self, target)
		self.actor:setEnemyInSight(true, target)
		self:goToCombat()
	end,
	handlePlayerCollision = function(self) return self:goToStartle() end,
})
class('goon_alert', {
	update = function(self)
		self.actor.vanillaScans = self.actor.vanillaScans + 1
		self:handleDestPosApproach()
	end,
	onFinishedWalking = function(self) return self:goToLookAround() end,
	handlePlayerCollision = function(self)
		self.actor.path = nil
		return self:goToStartle()
	end,
	onBulletFlyby = function(self) return self:goToStartle() end,
	onSeenBlood = function(self) return self:goToSuspicion() end,
})
class('goon_combat_tripped', {
	onEntered = function(self) self.time = 0 end,
	update = function(self, dt)
		self.time = self.time + dt
		if self.time >= 0.3 then self.actor:makeStatic() end
		if self.time >= 1.3 then self:go('goon_combat_tripped_get_up') end
	end,
})
class('goon_combat_tripped_get_up', {
	onEntered = function(self) self.getUpTime = 0.5 end,
	onLeave = function(self) self.actor:makeDynamic() end,
	goToAlert = function() return false end,
	update = function(self, dt)
		self.getUpTime = self.getUpTime - dt
		if self.getUpTime <= 0 then self:goToCombat() end
	end,
})
class('goon_flashbanged', { goToAlert = function() return false end })
class('goon_suspicion', {
	update = function(self) self:handleDestPosApproach() end,
	onFinishedWalking = function(self) return self:goToLookAround() end,
})
class('goon_look_around', {
	onEntered = function(self) self.time = 0 end,
	update = function(self, dt)
		self.time = self.time + dt
		if self.time >= 1 then self:goToIdle() end
	end,
})
for _, id in ipairs({ 'goon_fear', 'goon_startled_combat', 'goon_combat',
	'goon_conversation' }) do
	class(id, {})
end

local function makeGoon(x, y)
	local npc = {
		x = x, y = y, ALERT_STATE = 'goon_alert', IDLE_STATE = 'goon_idle',
		stateMap = {}, vanillaScans = 0, pathRequests = 0, health = 100, icons = 0,
		canUsePath = true, bodyStatic = false, history = {}, speed = 120, deaths = 0,
	}
	npc.display = { displayStartled = function() npc.icons = npc.icons + 1 end }
	function npc:getInfoDisplay() return self.display end
	npc.grid = {
		worldToGrid = function(_, wx, wy) return math.ceil(wx / 16), math.ceil(wy / 16) end,
	}
	function npc:getStateObject(id)
		if not self.stateMap[id] then
			self.stateMap[id] = setmetatable({ actor = self }, { __index = classes[id] })
		end
		return self.stateMap[id]
	end
	function npc:getState() return self.state end
	function npc:setState(state)
		if self.state then self.state:onLeave() end
		self.state = state
		self.history[#self.history + 1] = state.id
		state:onEntered()
		return true
	end
	function npc:onHearSound(...) return self.state:onHearSound(...) end
	function npc:setEnemyInSight(value) self.enemyInSight = value end
	function npc:getEnemyInSight() return self.enemyInSight end
	function npc:resetEnemySight() self.enemyInSight = false end
	function npc:runVerifiedRaycast() return not self.blind end
	function npc:makeStatic() self.bodyStatic = true end
	function npc:makeDynamic() self.bodyStatic = false end
	function npc:getCenter() return self.x, self.y end
	function npc:setCanUsePath(v) self.canUsePath = v end
	function npc:setDestPos(gx, gy) self.destX, self.destY = gx, gy end
	function npc:setTargetPos(gx, gy) self.targetX, self.targetY = gx, gy end
	function npc:getTargetPos() return self.targetX, self.targetY end
	function npc:getPath() return self.path end
	function npc:setPath(path) self.path = path end
	function npc:getPathID() return self.pathID end
	function npc:cancelPathfind() self.pathID = nil end
	function npc:isDead() return self.dead == true end
	function npc:isUnconscious() return self.unconscious == true end
	function npc:die()
		self.deaths = self.deaths + 1
		if not self.ignoreDie then self.dead = true end
	end
	--- goon.update : l'état, puis le déplacement le long du chemin.
	function npc:tick(dt)
		self.state:update(dt)
		if not self.path or not self.canUsePath or self.bodyStatic then return end
		local tx, ty = self.path[1][1] * 16 - 8, self.path[1][2] * 16 - 8
		local dx, dy = tx - self.x, ty - self.y
		local d = math.sqrt(dx * dx + dy * dy)
		local step = self.speed * dt
		if d <= step then
			self.x, self.y, self.path = tx, ty, nil
			self.state:onFinishedWalking()
		else
			self.x, self.y = self.x + dx / d * step, self.y + dy / d * step
		end
	end
	npc.state = npc:getStateObject('goon_idle')
	return npc
end

local player
local function reset()
	player = { x = 0, y = 0 }
	function player:getCenter() return self.x, self.y end
	_G.getPlayerActor = function() return player end
	controller.zombies = {}
	controller.horde = nil
	controller.hordeSeq = 0
	controller.hordeSlowApplied = 1
	controller.gameTime = 0
	controller.chaseTimer = 0
	controller.aiTracker = require('scripts/zombie_ai').new(config.ai)
	controller.director = wd.new(config.waves, T.makeRng(3))
	controller.director:start()
	controller.director.wave = 1
	controller.director.state = wd.STATE.COMBAT
	controller.mode = 'quarantine'
	controller.surround, controller.surroundTimer = nil, 0
	controller.chaseCursor, controller.sightCursor = 0, 0
	controller.lurkerNext, controller.lurkerLeft = 0, 0
	controller.dbg = function() end
end

local function addZombie(x, y, fields)
	local npc = makeGoon(x, y)
	local z = { actor = npc, category = 'normal', wave = 1 }
	for k, v in pairs(fields or {}) do z[k] = v end
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, 'normal', x, y, not z.dormant)
	if not z.dormant then controller:activateZombieHunt(npc, player, true) end
	return npc, z
end

--- Boucle de jeu réduite, dans l'ordre de controller:update.
local function play(seconds, each)
	local dt = 0.05
	for _ = 1, math.floor(seconds / dt + 0.5) do
		controller.gameTime = controller.gameTime + dt
		controller:pruneZombies()
		controller.chaseTimer = controller.chaseTimer + dt
		if controller.chaseTimer >= config.ai.chaseInterval then
			controller.chaseTimer = 0
			controller:driveChase()
		end
		controller:updateHorde(dt)
		controller:updateStuckZombies()
		for _, z in ipairs(controller.zombies) do z.actor:tick(dt) end
		if each then each() end
	end
end

local function distance(npc)
	return math.sqrt((npc.x - player.x) ^ 2 + (npc.y - player.y) ^ 2)
end

-- ---------------------------------------------------------------------------
-- Zombie figé après une balle
-- ---------------------------------------------------------------------------
T.test('témoin : alerte forcée pendant une chute = corps statique, zombie figé à vie', function()
	-- Sans horde_ai : séquence exacte de l'ancien activateZombieHunt.
	local npc = makeGoon(800, 0)
	npc:setState(npc:getStateObject('goon_combat_tripped'))
	for _ = 1, 10 do npc:tick(0.05) end
	T.assertTrue(npc.state:goToAlert())
	npc:setDestPos(0, 0)
	for _ = 1, 200 do npc:tick(0.05) end
	T.assertEqual(npc.state.id, 'goon_alert')
	T.assertEqual(npc.x, 800, 'état et chemin corrects, mais aucun mouvement')
end)

T.test('touché par balle : chute, relevé, puis chasse, quel que soit l instant', function()
	for offset = 0, 9 do
		reset()
		local npc = addZombie(1500, 0)
		play(1 + offset * 0.05)
		local before = distance(npc)
		npc:setState(npc:getStateObject('goon_combat_tripped'))
		play(1)
		T.assertEqual(npc.state.id, 'goon_combat_tripped', 'la chute va à son terme')
		play(3)
		T.assertEqual(npc.state.id, 'goon_alert')
		T.assertFalse(npc.bodyStatic)
		T.assertTrue(distance(npc) < before - 150, 'il court de nouveau (décalage ' .. offset .. ')')
	end
end)

T.test('zombie déjà figé (corps statique en alerte) : réparé par driveChase', function()
	reset()
	local npc = addZombie(1500, 0)
	npc:makeStatic()
	play(2)
	T.assertFalse(npc.bodyStatic)
	T.assertTrue(npc.x < 1400)
end)

T.test('étourdissement sans fin : rompu après physicalStateMax', function()
	reset()
	local npc = addZombie(1500, 0)
	npc:setState(npc:getStateObject('goon_flashbanged'))
	play(config.ai.physicalStateMax - 1)
	T.assertEqual(npc.state.id, 'goon_flashbanged')
	play(3)
	T.assertEqual(npc.state.id, 'goon_alert')
	T.assertTrue(npc.x < 1500)
end)

-- ---------------------------------------------------------------------------
-- Chemin perdu
-- ---------------------------------------------------------------------------
T.test('chemin perdu, joueur immobile : nouveau chemin sans attendre', function()
	reset()
	local npc = addZombie(1500, 0)
	play(1)
	npc.path = nil -- bousculade, échec de calcul ou recherche périmée
	local before = npc.x
	play(1.5)
	T.assertTrue(npc.path ~= nil)
	T.assertTrue(npc.x < before - 60)
end)

T.test('recherche de chemin en file : attendue, puis annulée si elle ne vient pas', function()
	reset()
	local npc = addZombie(1500, 0)
	npc.path, npc.pathID = nil, 7
	T.assertFalse(horde_ai.gluePathWatch(npc, 10, 0.5, 3))
	T.assertFalse(horde_ai.gluePathWatch(npc, 12, 0.5, 3), 'encore en file')
	T.assertEqual(npc.pathID, 7)
	T.assertTrue(horde_ai.gluePathWatch(npc, 13.1, 0.5, 3))
	T.assertEqual(npc.pathID, nil)
end)

T.test('au contact : aucun nouveau chemin demandé en boucle', function()
	reset()
	local npc = addZombie(20, 0)
	play(1)
	local before = npc.pathRequests
	play(5)
	T.assertTrue(npc.pathRequests - before <= 1, 'demandes : ' .. (npc.pathRequests - before))
end)

T.test('destination décalée par le moteur (cellule bouchée) : décalage respecté', function()
	reset()
	local npc = addZombie(1500, 0)
	controller:updateHorde(0)
	npc.targetX, npc.targetY = npc.destX, npc.destY
	controller:updateHorde(0)
	npc.path = { { 1, 1 } }
	npc.targetX = npc.destX + 1 -- destPosHandler.adjust
	local writes = 0
	npc.setDestPos = function() writes = writes + 1 end
	for _ = 1, 5 do controller:updateHorde(0) end
	T.assertEqual(writes, 0, 'réécrire la destination annulerait le décalage')
end)

-- ---------------------------------------------------------------------------
-- Ni surprise, ni enquête, ni peur
-- ---------------------------------------------------------------------------
T.test('collision, balle, sang : aucun changement d état, aucune icône, aucun arrêt', function()
	reset()
	local npc = addZombie(600, 0)
	play(0.5)
	local transitions = #npc.history
	npc.state:handlePlayerCollision()
	npc.state:onBulletFlyby()
	npc.state:onSeenBlood()
	npc.state:goToStartle()
	npc.state:goToFear()
	npc.state:goToCombat()
	npc.display:displayStartled()
	T.assertEqual(#npc.history, transitions)
	T.assertEqual(npc.state.id, 'goon_alert')
	T.assertEqual(npc.icons, 0)
	T.assertTrue(npc.path ~= nil)
end)

T.test('transition mentale imposée par le moteur : redirigée vers l alerte', function()
	reset()
	local npc = addZombie(600, 0)
	npc:setState(npc:getStateObject('goon_combat_tripped'))
	npc:setState(npc:getStateObject('goon_fear'))
	T.assertEqual(npc.state.id, 'goon_alert')
end)

T.test('un éveillé n exécute jamais les fouilles vanilla et atteint le joueur', function()
	reset()
	local npc = addZombie(1200, 300)
	local scans = npc.vanillaScans
	local still, last = 0, distance(npc)
	play(12, function()
		local d = distance(npc)
		if d > 40 and d >= last then still = still + 1 end
		last = d
	end)
	T.assertEqual(npc.vanillaScans, scans)
	T.assertTrue(distance(npc) <= 40)
	T.assertEqual(still, 0, 'aucune frame sans avancer avant le contact')
end)

T.test('les classes partagées et un goon non zombie restent intacts', function()
	reset()
	local update, collide, fear = classes.goon_alert.update,
		classes.goon_alert.handlePlayerCollision, base.goToFear
	addZombie(600, 0)
	T.assertEqual(classes.goon_alert.update, update)
	T.assertEqual(classes.goon_alert.handlePlayerCollision, collide)
	T.assertEqual(base.goToFear, fear)
	local other = makeGoon(0, 0)
	other:setState(other:getStateObject('goon_alert'))
	other.state:handlePlayerCollision()
	T.assertEqual(other.state.id, 'goon_startled_combat')
	T.assertEqual(other.icons, 1)
end)

T.test('zombie occupé : ni redirigé ni débloqué', function()
	reset()
	local npc = addZombie(600, 0)
	controller.isZombieBusy = function(_, z) return z.actor == npc end
	npc.setDestPos = function() error('destination écrite pendant l action') end
	npc.setMoveDir = function() error('pas de côté pendant l action') end
	npc.path = nil
	local ok, err = pcall(play, 12)
	controller.isZombieBusy = function() return false end
	T.assertTrue(ok, tostring(err))
end)

-- ---------------------------------------------------------------------------
-- Fin de vague
-- ---------------------------------------------------------------------------
T.test('assommé en mêlée : achevé, compté une fois, la vague se termine', function()
	reset()
	local npc = addZombie(600, 0)
	controller:pruneZombies()
	T.assertEqual(controller.director.alive, 1)
	npc.unconscious = true
	play(0.5)
	T.assertEqual(npc.deaths, 1)
	T.assertEqual(#controller.zombies, 0)
	T.assertEqual(controller.director.alive, 0)
	T.assertEqual(controller.director.totalKills.normal, 1)
	T.assertEqual(controller.director.score, config.zombies.normal.score)
end)

T.test('assommé que die() n achève pas : retiré après une seconde', function()
	reset()
	local npc = addZombie(600, 0)
	npc.unconscious, npc.ignoreDie = true, true
	play(0.5)
	T.assertEqual(#controller.zombies, 1)
	play(1)
	T.assertEqual(npc.deaths, 1, 'die() appelé une seule fois')
	T.assertEqual(#controller.zombies, 0)
	T.assertEqual(controller.director.totalKills.normal, 1)
end)

-- ---------------------------------------------------------------------------
-- Ennemis de la map : aux aguets, puis en chasse à vue
-- ---------------------------------------------------------------------------
local function addConverted(x, y, category)
	local npc = makeGoon(x, y)
	local z = { actor = npc, category = category or 'normal', wave = 0, converted = true }
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, z.category, x, y, true)
	controller:attendZombie(z)
	return npc, z
end

T.test('aux aguets : ne vient jamais de lui-même vers le joueur', function()
	reset()
	local npc, z = addConverted(300, 0)
	play(20)
	T.assertEqual(npc.x, 300)
	T.assertEqual(npc.destX, nil)
	T.assertEqual(npc.state.id, 'goon_idle')
	T.assertEqual(#npc.history, 0)
	T.assertTrue(npc.vanillaScans > 0, 'l IA du jeu continue de tourner')
	T.assertTrue(controller:isDormantZombie(z), 'ni coup ni crachat')
end)

T.test('bruit : il part aussitôt à l endroit du bruit, puis reprend son repos', function()
	reset()
	local npc, z = addConverted(600, 0)
	npc:onHearSound(300, 300, 900, 1, player, 0)
	T.assertEqual(npc.state.id, 'goon_alert', 'en marche, sans soupçon')
	play(0.5)
	T.assertTrue(npc.x < 590, 'déjà parti : ' .. npc.x)
	local nearest = math.huge
	play(12, function() nearest = math.min(nearest, distance(npc)) end)
	T.assertTrue(math.abs(npc.x - 300) < 16 and math.abs(npc.y - 300) < 16)
	T.assertTrue(nearest > 380, 'il n est pas allé vers le joueur')
	T.assertEqual(npc.state.id, 'goon_idle')
	T.assertEqual(z.senses, true)
end)

T.test('bruit hors de sa zone ou fait par un autre zombie : aucune réaction', function()
	reset()
	-- Un converti garde l'ancienne zone (hearZoneOther, 700 px) même en mode
	-- zombie : le placement de référence suit cette zone, pas hearZone (2500).
	local npc = addConverted((config.horde.hearZoneOther or config.horde.hearZone) + 100, 0)
	local other = addConverted(900, 0)
	npc:onHearSound(0, 0, 3000, 2, player, 0)
	npc:onHearSound(850, 0, 3000, 1, other, 0)
	T.assertEqual(npc.state.id, 'goon_idle')
	npc:onHearSound(500, 0, 3000, 2, player, 0)
	T.assertEqual(npc.state.id, 'goon_alert')
end)

T.test('vu : la chasse commence à l image même, sans jauge ni surprise', function()
	reset()
	local npc, z = addConverted(300, 0)
	npc:setEnemyInSight(true)
	play(0.1)
	T.assertEqual(z.senses, nil)
	T.assertEqual(npc.state.id, 'goon_alert')
	T.assertEqual(npc.icons, 0)
end)

T.test('en route vers un bruit, il regarde toujours et chasse ce qu il voit', function()
	reset()
	local npc, z = addConverted(600, 0)
	npc:onHearSound(300, 300, 900, 1, player, 0)
	npc.state.checkVisionEnemies = function(self) self.actor:setEnemyInSight(true) end
	play(0.2)
	T.assertEqual(z.senses, nil)
end)

T.test('en route vers un coup de feu, le joueur devant lui : il l attaque, même dans le noir', function()
	reset()
	-- le tir est parti d'ici, puis le joueur s'est décalé ; la vue du jeu ne le montre jamais
	local npc, z = addConverted(600, 0)
	function npc:getViewAngleRad() return math.pi end
	npc:onHearSound(0, 200, 900, 2, player, 0)
	T.assertTrue(z.probe ~= nil, 'trop loin pour le voir : il va au bruit')
	play(8)
	T.assertEqual(z.senses, nil, 'il a lâché le bruit')
	T.assertTrue(distance(npc) < 40, 'il est sur le joueur : ' .. distance(npc))
end)

T.test('le même, un mur entre eux ou le joueur dans son dos : il continue vers le bruit', function()
	reset()
	local npc, z = addConverted(300, 0)
	npc.blind = true
	npc:onHearSound(600, 0, 900, 2, player, 0)
	play(1)
	T.assertEqual(z.senses, true)
	npc.blind = false
	function npc:getViewAngleRad() return 0 end -- il s'éloigne, le joueur derrière
	play(1)
	T.assertEqual(z.senses, true)
	T.assertTrue(npc.x > 300)
end)

T.test('un coup de feu tiré sous ses yeux : il attaque le tireur aussitôt', function()
	reset()
	local npc, z = addConverted(300, 0)
	function npc:getViewAngleRad() return 0 end -- de dos : il se retourne au bruit
	npc:onHearSound(0, 0, 900, 2, player, 0)
	T.assertEqual(z.senses, nil)
	T.assertEqual(z.probe, nil)
end)

T.test('piste perdue, puis le joueur repasse devant lui : il repart en chasse', function()
	reset()
	local npc, z = addConverted(300, 0)
	npc.state:onSightHitPlayer(player)
	controller:calmZombie(z)
	npc.enemyInSight = false
	npc.getViewAngleRad = function() return math.pi end
	T.assertEqual(z.senses, true)
	play(0.3)
	T.assertEqual(z.senses, nil)
	-- au calme depuis longtemps, à son poste : l'infiltration reste celle du jeu
	local calm, zc = addConverted(200, 0)
	calm.getViewAngleRad = function() return math.pi end
	play(2)
	T.assertEqual(zc.senses, true)
end)

T.test('en chasse, un tir ailleurs ne change pas sa destination', function()
	reset()
	local npc, z = addConverted(400, 0)
	npc.state:onSightHitPlayer(player)
	z.converted, z.tracks = nil, nil -- zombie de vague : il recevait le bruit du jeu
	play(0.5)
	local suspicion = 0
	npc.state.onHearSound = function() suspicion = suspicion + 1 end
	npc:onHearSound(900, 900, 2500, 2, player, 0)
	T.assertEqual(suspicion, 0)
	play(6)
	T.assertTrue(distance(npc) < 40)
end)

T.test('arrivé sans rien voir : repos immédiat, jamais de regard autour', function()
	reset()
	local npc = addConverted(600, 0)
	npc:onHearSound(500, 0, 900, 1, player, 0)
	play(8)
	for _, id in ipairs(npc.history) do
		T.assertTrue(id ~= 'goon_look_around' and id ~= 'goon_suspicion', id)
	end
	T.assertEqual(npc.state.id, 'goon_idle')
end)

T.test('un état de doute ou de regard autour ne dure pas une image de plus', function()
	reset()
	local npc = addConverted(300, 0)
	for _, id in ipairs({ 'goon_suspicion', 'goon_look_around' }) do
		npc:setState(npc:getStateObject(id))
		play(0.1)
		T.assertEqual(npc.state.id, 'goon_idle', id)
	end
end)

T.test('détection : seul celui qui voit le joueur chasse', function()
	reset()
	local seer, z = addConverted(400, 0)
	local other, zOther = addConverted(420, 40)
	seer.state:onSightHitPlayer(player)
	T.assertEqual(z.senses, nil)
	T.assertEqual(seer.state.id, 'goon_alert')
	play(5)
	T.assertTrue(distance(seer) < 40, 'il court sur le joueur')
	T.assertEqual(other.state.id, 'goon_idle')
	T.assertEqual(zOther.senses, true)
	T.assertEqual(other.x, 420)
end)

T.test('contact : touché par le joueur, il attaque', function()
	reset()
	local npc, z = addConverted(20, 0)
	npc.state:handlePlayerCollision(player)
	T.assertEqual(z.senses, nil)
	T.assertEqual(npc.icons, 0)
end)

T.test('coup de feu proche sans voir : il fouille, sans être informé', function()
	reset()
	local npc, z = addConverted(200, 0)
	npc:setDestPos(npc.grid:worldToGrid(100, 200)) -- idle.lua:2304 : position du tir
	T.assertEqual(npc.state:goToStartle(), false)
	T.assertEqual(npc.state.id, 'goon_alert')
	T.assertEqual(npc.state.always, nil)
	npc.state:setAlways(true)
	T.assertEqual(npc.state.always, false, 'l alerte ne devient jamais définitive')
	T.assertEqual(z.senses, true)
	play(8)
	T.assertTrue(math.abs(npc.x - 100) < 16 and math.abs(npc.y - 200) < 16)
	T.assertEqual(npc.state.id, 'goon_idle')
end)

T.test('perdu de vue : dernière position connue, fouille, puis calme', function()
	reset()
	local npc, z = addConverted(400, 0)
	npc.state:onSightHitPlayer(player)
	play(1)
	npc.blind = true
	npc.enemyInSight = false
	play(1.5)
	player.x, player.y = -900, 0
	play(6)
	T.assertTrue(distance(npc) > 800, 'il ne suit pas un joueur qu il ne voit plus')
	T.assertEqual(z.senses, true)
	T.assertEqual(npc.state.id, 'goon_idle')
	T.assertEqual(npc.WALK_SPEED, 35, 'il marche de nouveau')
	npc.blind = false
	npc.state:onSightHitPlayer(player)
	T.assertEqual(z.senses, nil, 'il peut le repérer de nouveau')
end)

T.test('piste perdue : un bruit du joueur la relance', function()
	reset()
	local npc, z = addConverted(600, 0)
	npc.state:onSightHitPlayer(player)
	npc.blind = true
	play(1.5)
	T.assertTrue(z.goalX ~= nil)
	player.x, player.y = npc.x, 400
	npc:onHearSound(player.x, player.y, 900, 1, player, 0)
	T.assertEqual(z.goalY, 400)
	T.assertEqual(z.senses, nil)
end)

T.test('blessé : il attaque, seul', function()
	reset()
	local npc, z = addConverted(500, 0)
	local _, other = addConverted(520, 0)
	play(0.2)
	npc.health = 60
	play(0.1)
	T.assertEqual(z.senses, nil)
	T.assertEqual(other.senses, true)
end)

T.test('aux aguets : marche ; en chasse : course, sprinter 1,33 fois plus rapide', function()
	reset()
	local npc, z = addConverted(300, 0, 'sprinter')
	T.assertNear(npc.WALK_SPEED, 35 * 1.33)
	T.assertNear(npc.ALERT_SPEED, 43 * 1.33)
	controller:wakeZombie(z, player, 'vue')
	T.assertNear(npc.WALK_SPEED, 80 * 1.33)
	T.assertNear(npc.ALERT_SPEED, 80 * 1.33)
end)

T.test('aux aguets : ni discussion, ni combat armé, ni appel aux alliés', function()
	reset()
	local npc, z = addConverted(300, 0)
	npc:setState(npc:getStateObject('goon_conversation'))
	T.assertEqual(npc.state.id, 'goon_idle')
	npc:setState(npc:getStateObject('goon_combat'))
	T.assertEqual(npc.state.id, 'goon_alert', 'sans voir le joueur : il cherche')
	T.assertEqual(z.senses, true)
	T.assertEqual(npc.CAN_BE_QUERIED, false)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
