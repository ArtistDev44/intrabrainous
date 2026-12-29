-- Un infecté séparé du joueur par une porte (vidéos du 29/12/2026, iv2_map15 : entrepôt dont la
-- seule issue vers le joueur est une porte verrouillée). Vrais ici : contrôleur, traque,
-- espèces, portes, recherche de chemin du mod. Imités : le corps, le chemin du jeu (une porte
-- verrouillée y est un mur, comme door.setLocked -> addObstacle) et les coups.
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
local barricade = require('scripts/barricade')
local door_route = require('scripts/door_route')
local broken_doors = require('scripts/broken_doors')
local H = config.hunt

local DT, TILE, W, HGT = 1 / 30, 16, 90, 40
local WALL = 40 -- colonne du mur ; la porte y occupe les lignes 19 à 21
local DOOR_X, DOOR_Y = (WALL - 0.5) * TILE, 19.5 * TILE
local player, door, grid, world, detourOpen

local function cell(v) return math.ceil(v / TILE) end

--- Chemin du jeu : tout ce qui est verrouillé et fermé est un mur.
local function gamePath(x, y, tx, ty)
	local list = {}
	if door and not door.gone and not door.opened then
		list[1] = { door = door, cost = not door.locked and 0 or false }
	end
	local route = door_route.find(grid, x, y, tx, ty, list)
	return route or nil
end

local function clear(x, y, tx, ty)
	local n = math.max(1, math.ceil(math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2) / 6))
	for i = 0, n do
		local qx, qy = x + (tx - x) * i / n, y + (ty - y) * i / n
		if grid.state(cell(qx), cell(qy)) == 2 then return false end
		if door and not door.gone and not door.opened and barricade.distanceTo(door, qx, qy) < 4 then
			return false
		end
	end
	return true
end
horde_ai.glueClearLine = function(_, x, y, tx, ty) return clear(x, y, tx, ty) end
horde_ai.glueSetDestCached = function(npc, x, y) npc.dest = { x, y } return true, true end
species.walkable = function(x, y)
	local s = grid.state(cell(x), cell(y))
	return s ~= nil and s ~= 2
end

local function reset(fields, mapID)
	player = { x = 420, y = DOOR_Y }
	function player:getCenter() return self.x, self.y end
	_G.getPlayerActor = function() return player end
	door = { class = 'door', id = 'door_u_1', key = '', x = DOOR_X, y = DOOR_Y, width = 48, bashes = 0,
		opened = false, moving = false, bashing = false, locked = true, closedRotation = 90,
		openRotation = -180, body = { getAngle = function() return math.pi / 2 end } }
	function door:isValid() return not self.gone end
	function door:setLocked(on) self.locked = on end
	function door:remove() self.gone = true end
	for k, v in pairs(fields or {}) do door[k] = v end
	grid = { tile = TILE, width = W, height = HGT, state = function(gx, gy)
		if gx < 1 or gy < 1 or gx > W or gy > HGT then return nil end
		if gx == 1 or gy == 1 or gx == W or gy == HGT then return 2 end
		if gx == WALL and not (gy >= 19 and gy <= 21) and not (detourOpen and gy == HGT - 2) then
			return 2
		end
		return 1
	end }
	detourOpen = false
	local stride = 1000
	world = { objects = { door }, isValid = function() return true end }
	function world:getPathfindingGrid()
		return setmetatable({}, { __index = function(_, i) return grid.state(i % stride, math.floor(i / stride)) end })
	end
	function world:getFloorTileGrid()
		return { getSize = function() return W, HGT end, getTileSize = function() return TILE, TILE end,
			getTileIndex = function(_, x, y) return y * stride + x end }
	end
	_G.game = { worldObject = world }
	_G.cutscene = { state = { getCutscene = function() end } }
	controller.zombies, controller.horde, controller.hordeSeq = {}, nil, 0
	controller.hordeSlowApplied, controller.gameTime, controller.alert = 1, 0, nil
	controller.hunt, controller.species, controller.huntFailed = nil, nil, nil
	controller.elderState, controller.eldersFailed, controller.farFailed = nil, nil, true
	controller.currentMapID = mapID or 'iv2_map15'
	controller.director, controller.screamer, controller.spitter, controller.exploder = nil, nil, nil, nil
	controller.currentWorldObj, controller.mode = world, 'global'
	controller.features = { zombie = true }
	controller.sheltered, controller.playerDead = false, false
	controller.rng = T.makeRng(7)
	config.elders.enabled, config.window.enabled = false, false
	settings.reset()
	if controller.barricade then controller.barricade:reset() end
	controller.barricade = nil
end

local function add(x, y, category)
	local npc = { x = x, y = y, health = 100, states = {}, cooldown = 0, hits = 0, speed = 45 }
	function npc:getCenter() return self.x, self.y end
	function npc:setPathUseDelay(v) self.delay = v end
	function npc:setTargetViewAngleOverride(v) self.look = v end
	function npc:setDestPos() end
	function npc:getPath() return self.route end
	function npc:canPerformMelee() return self.cooldown <= 0 end
	function npc:canMelee() return not self.melee end
	function npc:performMelee()
		self.hits, self.cooldown, self.meleeDamageDelay, self.melee = self.hits + 1, 0.9, 0.2, true
	end
	function npc:bashDoor(target) target.bashes, target.opened = target.bashes + 1, true end
	function npc:scanForDoorInPath()
		if door.gone or door.opened or door.locked then return nil end
		if barricade.distanceTo(door, self.x, self.y) < 34 then return door end
	end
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

local function chase(z)
	z.senses, z.tracks, z.sees, z.lastSeen = nil, true, true, controller.gameTime
	z.actor:setState(z.actor:getStateObject('goon_alert'))
end

--- Joue `seconds`. @return demi-tours de chaque zombie le long de x (24 px au moins),
-- instant où `done` devient vrai
local function play(seconds, done)
	local track = {}
	for _, z in ipairs(controller.zombies) do track[z] = { far = z.actor.x, dir = 0, turns = 0 } end
	for i = 1, math.floor(seconds / DT + 0.5) do
		controller.gameTime = controller.gameTime + DT
		controller:updateBarricades(DT)
		controller:updateHorde(DT)
		for _, z in ipairs(controller.zombies) do
			local npc = z.actor
			npc.cooldown = npc.cooldown - DT
			if npc.cooldown <= 0 then npc.melee = false end
			npc.wait = (npc.wait or 0) - DT
			if npc.wait <= 0 and npc.dest then
				npc.wait = 0.2
				npc.route = gamePath(npc.x, npc.y, npc.dest[1], npc.dest[2])
			end
			local held = npc.scanForDoorInPath ~= nil and npc:scanForDoorInPath() ~= nil
			if npc.route and not npc.__dsStill and not held then
				local w = npc.route.waypoint
				local dx, dy = w.x - npc.x, w.y - npc.y
				local d = math.sqrt(dx * dx + dy * dy)
				local s = math.min(d, npc.speed * DT)
				local nx, ny = npc.x, npc.y
				if d > 0.5 then nx, ny = npc.x + dx / d * s, npc.y + dy / d * s end
				local shut = not door.gone and not door.opened
				if not shut or barricade.distanceTo(door, nx, ny) >= 12
					or barricade.distanceTo(door, nx, ny) > barricade.distanceTo(door, npc.x, npc.y) then
					npc.x, npc.y = nx, ny
				end
			end
			local t = track[z]
			local moved = npc.x - t.far
			if t.dir * moved > 0 then t.far = npc.x
			elseif math.abs(moved) >= 24 then
				if t.dir ~= 0 then t.turns = t.turns + 1 end
				t.dir, t.far = moved > 0 and 1 or -1, npc.x
			end
			t.closest = math.min(t.closest or 1e9, math.abs(npc.x - player.x))
		end
		if done and done() then return track, i * DT end
	end
	return track, nil
end

local EAST = DOOR_X + 150

T.test('chasseur derrière une porte de mission simplement verrouillée : il la défonce et passe', function()
	reset()
	local z, npc = add(EAST, DOOR_Y)
	chase(z)
	local track, t = play(20, function() return npc.x < DOOR_X - 30 end)
	T.assertTrue(t ~= nil, 'encore en x = ' .. npc.x .. ', porte en ' .. DOOR_X .. ', ' .. npc.hits .. ' coups')
	T.assertEqual(track[z].turns, 0, 'demi-tours')
	T.assertTrue(npc.hits >= 1 and npc.hits <= 4, npc.hits .. ' coups')
end)

T.test('traqueur : il vient à la porte, la défonce et entre, sans aller-retour', function()
	for seed = 1, 6 do
		reset()
		controller.rng = T.makeRng(seed)
		local z, npc = add(EAST + 60, DOOR_Y + 60)
		controller.gameTime = H.grace
		local track, t = play(45, function() return npc.x < DOOR_X - 30 end)
		T.assertTrue(t ~= nil, 'graine ' .. seed .. ' : encore en x = ' .. npc.x .. ', ' .. npc.hits .. ' coups')
		T.assertTrue(track[z].turns <= 1, 'graine ' .. seed .. ' : ' .. track[z].turns .. ' demi-tours')
	end
end)

T.test('chaque espèce : le chasseur finit par entrer, le traqueur aussi ou il garde ses distances', function()
	for _, kind in ipairs({ 'normal', 'sprinter', 'tank', 'exploder', 'spitter' }) do
		reset()
		local z, npc = add(EAST, DOOR_Y, kind)
		chase(z)
		local _, t = play(25, function() return npc.x < DOOR_X - 30 or npc.x > EAST + 200 end)
		T.assertTrue(t ~= nil and npc.x < DOOR_X, kind .. ' en chasse : x = ' .. npc.x .. ', ' .. npc.hits .. ' coups')
		if not (H.species[kind] or {}).standoff then
			reset()
			local _, stalker = add(EAST + 60, DOOR_Y + 60, kind)
			controller.gameTime = H.grace
			_, t = play(60, function() return stalker.x < DOOR_X - 30 end)
			T.assertTrue(t ~= nil, kind .. ' en traque : x = ' .. stalker.x .. ', ' .. stalker.hits .. ' coups')
		end
	end
end)

T.test('le joueur bouge derrière le mur : pas plus d hésitation', function()
	for seed = 1, 4 do
		reset()
		controller.rng = T.makeRng(seed)
		player.x = DOOR_X - 50 -- tout près de la porte, comme sur la vidéo
		local z, npc = add(EAST + 60, DOOR_Y + 60)
		controller.gameTime = H.grace
		local turns, inside, t = 0, false, 0
		while t < 40 and not inside do
			player.y = DOOR_Y + 60 * math.sin(t * 0.8)
			local track = play(1, function() return npc.x < DOOR_X - 20 end)
			turns, inside, t = turns + track[z].turns, npc.x < DOOR_X - 20, t + 1
		end
		T.assertTrue(inside, 'graine ' .. seed .. ' : x = ' .. npc.x .. ', ' .. npc.hits .. ' coups')
		T.assertTrue(turns <= 1, 'graine ' .. seed .. ' : ' .. turns .. ' demi-tours')
	end
end)

T.test('à trois sur la même porte : elle cède et tous passent', function()
	reset()
	for i = 1, 3 do chase((add(EAST + 20 * i, DOOR_Y + 30 * (i - 2)))) end
	local _, t = play(25, function()
		for _, z in ipairs(controller.zombies) do if z.actor.x > DOOR_X - 30 then return false end end
		return true
	end)
	T.assertTrue(t ~= nil, 'un infecté est resté dehors')
end)

T.test('un bruit derrière la porte verrouillée : il va la défoncer', function()
	reset()
	settings.set('traque', 'non')
	local z, npc = add(EAST, DOOR_Y)
	npc.__dsHeard = { x = player.x, y = player.y, at = 0 }
	npc:setState(npc:getStateObject('goon_alert'))
	controller:investigate(z, player.x, player.y)
	npc:setState(npc:getStateObject('goon_alert'))
	local _, t = play(25, function() return door.opened or door.gone end)
	T.assertTrue(t ~= nil, 'porte intacte, x = ' .. npc.x .. ', ' .. npc.hits .. ' coups')
end)

T.test('clé, blindée, horaire, nommée, dialogue : aucune ne tient, et il ne fait pas la navette', function()
	for name, fields in pairs({ cle = { key = 'office' }, blindee = { unbreakableWhenLocked = true },
		histoire = { noLockpicking = true }, heure = { lockedDaytime = true }, nommee = { id = 'jacob_door' },
		dialogue = { interactDialogue = 'x' } }) do
		reset(fields)
		local z, npc = add(EAST, DOOR_Y)
		chase(z)
		local track = play(30)
		T.assertTrue(door.opened or door.gone or false, name .. ' : elle a cédé')
		T.assertTrue(track[z].turns <= 1, name .. ' : ' .. track[z].turns .. ' demi-tours')
	end
end)

T.test('porte du trajet d ANTIDOTE : elle tient, il reste dessus, le traqueur ne s y acharne pas', function()
	reset({ key = 'labo' }, 'antidote')
	local z, npc = add(EAST, DOOR_Y)
	chase(z)
	local track = play(30)
	T.assertFalse(door.opened or door.gone or false)
	T.assertTrue(track[z].turns <= 1, track[z].turns .. ' demi-tours')
	T.assertTrue(barricade.distanceTo(door, npc.x, npc.y) < 45, 'il reste sur la porte')
	reset({ key = 'labo' }, 'antidote')
	local s, stalker = add(EAST, DOOR_Y)
	controller.gameTime = H.grace
	track = play(40)
	T.assertEqual(stalker.hits, 0)
	T.assertTrue(track[s].turns <= 1, 'traqueur : ' .. track[s].turns .. ' demi-tours')
end)

T.test('ANTIDOTE et SOURDINE : leurs verrous tiennent le trajet, rien ne change', function()
	for _, mapID in ipairs({ 'antidote', 'sourdine_1' }) do
		reset(nil, mapID)
		local z = add(EAST, DOOR_Y)
		chase(z)
		play(20)
		T.assertFalse(door.opened or door.gone or false, mapID)
	end
end)

T.test('passage libre un peu plus loin et porte qui tient : il contourne sans hésiter', function()
	reset({ key = 'office' })
	detourOpen = true
	local z, npc = add(EAST, DOOR_Y)
	chase(z)
	local track, t = play(40, function() return npc.x < DOOR_X - 30 end)
	T.assertTrue(t ~= nil, 'encore en x = ' .. npc.x .. ' y = ' .. npc.y)
	T.assertTrue(track[z].turns <= 1, track[z].turns .. ' demi-tours')
end)

T.test('portes citées par les objectifs du jeu : ni retirées au chargement, ni détruites', function()
	local door_breach = require('scripts/door_breach')
	T.assertTrue(broken_doors.isKept('iv2_prologue_2', 'door_u_3'))
	T.assertTrue(broken_doors.isKept('iv2_map0', 'door_u_21'))
	T.assertFalse(broken_doors.isKept('iv2_map15', 'door_u_1'))
	T.assertTrue(door_breach.protected('iv2_prologue_3_3', { id = 'door_u_7' }))
	T.assertFalse(broken_doors.isEligible('iv2_prologue_4', 'door_u_5', {}))
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
