-- DEAD SIGNAL — porte brisée (scripts/door_breach.lua et barricade.lua) : quand, comment,
-- passage, portes d'histoire, sauvegarde. Moteur imité.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
local hooks = {}
_G.hook = { add = function(event, _, fn) hooks[event] = fn end }

local barricade = require('scripts/barricade')
local door_breach = require('scripts/door_breach')
local horde_ai = require('scripts/horde_ai')

local sent = {}
horde_ai.glueSetDestCached = function(npc, x, y) sent[npc] = { x, y } return true, true end

local DT = 1 / 60
local env

local function newEnv()
	door_breach.restore()
	sent = {}
	env = { sounds = {} }
	env.module = barricade.new({ maxBlows = 1e9, blows = {} }, { -- coups comptés un à un (voir test_barricade)

		log = function() end,
		sound = { playWorld = function(_, name) env.sounds[name] = (env.sounds[name] or 0) + 1 end },
		priorityRenderer = { add = function() end, remove = function() end },
		objectSelector = { doorController = {}, attemptInteract = function() return false end },
		cutscene = { state = { getCutscene = function() end } },
		game = { addHUDElement = function() end },
	})
	return env.module
end

-- Porte fermée en travers à x = 100 ; openRotation 180 : elle s'ouvre vers x < 100.
local function newDoor(fields)
	local door = { class = 'door', id = 'door_u_7', x = 100, y = 0, width = 48, bashes = 0,
		valid = true, opened = false, moving = false, bashing = false, angle = math.pi / 2,
		openRotation = 180, closedRotation = 90, quad = 'door_wood_1' }
	door.body = { getAngle = function() return door.angle end }
	function door:isValid() return self.valid end
	function door:getDrawPosition() return self.x, self.y, 48, 4, 0 end
	function door:queueSpriteUpdate() self.redraws = (self.redraws or 0) + 1 end
	function door:remove() self.valid, self.removed = false, true end
	for k, v in pairs(fields or {}) do door[k] = v end
	return door
end

local function newZombie(door, category, x)
	local npc = { x = x or 84, y = 0, cooldown = 0, door = door }
	function npc:getCenter() return self.x, self.y end
	function npc:isDead() return false end
	function npc:isUnconscious() return false end
	function npc:scanForDoorInPath() return self.door end
	function npc:canPerformMelee() return self.cooldown <= 0 end
	function npc:canMelee() return not self.melee end
	function npc:performMelee() self.cooldown, self.meleeDamageDelay, self.melee = 0.9, 0.2, true end
	function npc:setTargetViewAngleOverride(a) self.view = a end
	function npc:setTargetViewAngle(a) self.view = a end
	function npc:bashDoor(target)
		self.bashed = true
		target.bashes = target.bashes + 1
		if not self.bashFails then target.opened = not target.opened end
	end
	return { actor = npc, category = category or 'normal' }
end

local function run(seconds, members, ctx, each)
	ctx = ctx or {}
	ctx.zombies = members
	for i = 1, math.floor(seconds / DT + 0.5) do
		env.module:update(DT, ctx)
		for _, z in ipairs(members) do
			local npc = z.actor
			if npc.cooldown > 0 then
				npc.cooldown = npc.cooldown - DT
				if npc.cooldown <= 0 then npc.melee = false end
			end
			if npc.door and npc.door.valid then npc:scanForDoorInPath() end
		end
		if each and each() then return i * DT end
	end
end

local function gone(door) return function() return door.removed end end

T.test('sens d ouverture : vers le zombie ou non', function()
	local door = newDoor()
	T.assertTrue(door_breach.opensToward(door, 80, 0))
	T.assertFalse(door_breach.opensToward(door, 120, 0))
	door.openRotation = 0
	T.assertFalse(door_breach.opensToward(door, 80, 0))
	T.assertTrue(door_breach.opensToward(door, 120, 0))
end)

T.test('porte qui s ouvre vers lui : brisée, pas enfoncée ; il s engouffre à pied', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door)
	local own = door.getDrawPosition
	local shook, stage = false, 0
	local t = run(40, { z }, {}, function()
		if door.getDrawPosition ~= own and not door.removed then
			shook = shook or door:getDrawPosition() ~= 100
		end
		local c = door_breach.getState().cracks[door]
		if c then T.assertTrue(c.stage - stage <= 1) stage = c.stage end
		return door.removed
	end)
	T.assertTrue(t ~= nil and t > 6, 'tenue ' .. tostring(t))
	T.assertFalse(z.actor.bashed == true)
	T.assertTrue(shook, 'la porte tremble')
	T.assertEqual(stage, 3, 'fendue par paliers')
	T.assertTrue(env.sounds.door_break == 1 and env.sounds.door_bash > 3)
	T.assertTrue(#door_breach.getState().debris > 2 and #door_breach.getState().dust > 10)
	T.assertEqual(z.doorGoal.x, 144, 'au-delà de l embrasure')
	T.assertEqual(sent[z.actor][1], 144)
	T.assertEqual(z.actor.x, 84, 'aucune téléportation')
	local views = {}
	run(0.6, { z }, {}, function() views[math.floor(z.actor.view or 0)] = true end)
	local n = 0 for _ in pairs(views) do n = n + 1 end
	T.assertTrue(n > 6, 'il titube : ' .. n)
	run(1, { z })
	T.assertEqual(z.doorGoal, nil)
	T.assertEqual(z.lurch, nil)
	T.assertFalse(env.module:isHolding(z.actor))
end)

T.test('tank : une ou deux charges ; sprinter : plus long ; renforcée : plus long', function()
	local function time(category, fields)
		newEnv()
		local door = newDoor(fields)
		local z = newZombie(door, category)
		local t = run(60, { z }, {}, gone(door))
		return t, env.module:getState().strikes
	end
	local tank, blows = time('tank')
	T.assertTrue(blows <= 2 and tank < 4, blows .. ' coups, ' .. tank)
	local normal, sprinter = time('normal'), time('sprinter')
	T.assertTrue(sprinter > normal * 1.3)
	T.assertTrue(time('normal', { unbreakable = true }) > normal * 2)
end)

T.test('battant ouvert en travers : un chasseur immobile le brise', function()
	newEnv()
	local door = newDoor({ opened = true, openRotation = 0 })
	local z = newZombie(door, 'tank')
	z.actor.door = nil -- le jeu ne la demande pas : ouverte
	local player = { getCenter = function() return 250, 0 end }
	T.assertTrue(run(15, { z }, { player = player, doors = { door } }, gone(door)) ~= nil)
	T.assertEqual(z.doorGoal.x, 144)
end)

T.test('battant ouvert hors du passage, ou zombie calme au repos : intact', function()
	newEnv()
	local door = newDoor({ opened = true, angle = 0, y = 40 })
	local z = newZombie(door, 'tank')
	z.actor.door = nil
	local player = { getCenter = function() return 250, 0 end }
	run(15, { z }, { player = player, doors = { door } })
	T.assertFalse(door.removed == true)
	local across = newDoor({ opened = true })
	z = newZombie(across, 'tank')
	z.senses, z.actor.door = true, nil
	run(15, { z }, { player = player, doors = { across } })
	T.assertFalse(across.removed == true)
end)

T.test('enfoncement du jeu sans effet : brisée au lieu de retenir indéfiniment', function()
	newEnv()
	local door = newDoor({ openRotation = 0 })
	local z = newZombie(door, 'tank')
	z.actor.bashFails = true
	T.assertTrue(run(15, { z }, {}, gone(door)) ~= nil)
end)

T.test('trajet d\'ANTIDOTE et de SOURDINE : verrou et carte tiennent ; ailleurs, tout cède', function()
	for _, fields in ipairs({ { locked = true }, { class = 'keycard_door' }, { key = 'k' } }) do
		newEnv()
		local door = newDoor(fields)
		local z = newZombie(door, 'tank')
		run(60, { z }, { story = true, sealed = true, mapID = 'antidote', doors = { door } })
		T.assertFalse(door.removed == true or door.opened or z.actor.bashed == true)
		newEnv()
		door = newDoor(fields)
		run(20, { newZombie(door, 'tank') }, { story = true, mapID = 'iv1_2', doors = { door } })
		T.assertTrue(door.removed == true or door.opened == true, 'elle a cédé')
	end
end)

T.test('porte d\'une cinématique, ou nommée : ouverte, jamais détruite', function()
	for _, id in ipairs({ 'door_u_96', 'jacob_door' }) do
		newEnv()
		local door = newDoor({ id = id })
		local z = newZombie(door, 'tank')
		run(20, { z }, { story = true, mapID = 'iv1_2' })
		T.assertFalse(door.removed == true)
		T.assertTrue(door.opened, 'enfoncée par le jeu, comme avant')
	end
	-- l'enfoncement du jeu ne lui fait rien : elle s'ouvre comme une porte
	newEnv()
	local stuck = newDoor({ id = 'jacob_door' })
	function stuck:doInteractDoor() self.opened = true end
	local z = newZombie(stuck, 'tank')
	z.actor.bashFails = true
	run(20, { z }, { story = true, mapID = 'iv1_2' })
	T.assertTrue(stuck.opened and not stuck.removed)
	newEnv()
	local plain = newDoor()
	T.assertTrue(run(20, { newZombie(plain, 'tank') }, { story = true, mapID = 'iv1_2' }, gone(plain)) ~= nil)
end)

T.test('porte de garage : son milieu, pas le coin de son cadre', function()
	local garage = newDoor({ class = 'door_garage', id = 'door_garage_u_8', width = 82, x = 811, y = 1237 })
	function garage:getCenter() return 852, 1239.5 end
	local x, y = door_breach.middle(garage)
	T.assertEqual(x, 852)
	T.assertEqual(y, 1239.5)
	T.assertNear(barricade.distanceTo(garage, 872, 1239.5), 20, 1e-6)
	T.assertEqual(door_breach.middle(newDoor()), 100)
	for id, kept in pairs({ keycard_door_u_3 = false, door_garage_u_8 = false, door_sliding_u_1 = false,
		door_u_7 = false, door_u_96 = true, jacob_door = true }) do
		T.assertEqual(door_breach.protected('iv1_2', { id = id }), kept, id)
	end
end)

T.test('sauvegarde : la porte brisée le reste au chargement', function()
	newEnv()
	door_breach.install(function() return 'quarantine' end)
	local door = newDoor()
	run(20, { newZombie(door, 'tank') }, {}, gone(door))
	local save = {}
	hooks.saveGame(save)
	T.assertEqual(save[door_breach.KEY].map, 'quarantine')
	door_breach.restore()
	door_breach.stash(save)
	local fresh = newDoor()
	T.assertEqual(door_breach.apply({ getObjects = function() return { fresh } end }, 'quarantine'), 1)
	T.assertTrue(fresh.removed == true and #door_breach.getState().debris > 2)
	local again = {}
	hooks.saveGame(again)
	T.assertEqual(#again[door_breach.KEY].doors, 1)
end)

T.test('secousse rendue : getDrawPosition revient à la classe', function()
	newEnv()
	local door = newDoor()
	local own = door.getDrawPosition
	door_breach.shake(door, 1, 0, 3, 0.2)
	door_breach.update(0.05)
	door_breach.update(0.5)
	T.assertEqual(door.getDrawPosition, own)
end)

-- --- L'assaut s'arrête avec le dernier qui frappe ------------------------------

local function sturdy()
	newEnv()
	local door = newDoor({ openRotation = 0 }) -- s'ouvre à l'opposé, renforcée pour durer
	door.unbreakable = true
	local z = newZombie(door)
	return door, z, door.getDrawPosition
end

local function struck(door, z)
	local t = run(20, { z }, {}, function() return env.module:getState().strikes >= 4 end)
	T.assertTrue(t ~= nil, 'il frappe')
	z.actor.door = nil -- le jeu ne la redemande plus
end

local function quiet(door, z, own, members)
	run(0.3, members or { z })
	local strikes, bash = env.module:getState().strikes, env.sounds.door_bash
	local impacts = env.sounds.door_body_impact
	run(8, members or { z })
	T.assertEqual(env.module:getState().strikes, strikes, 'plus aucun coup compté')
	T.assertEqual(env.sounds.door_bash, bash, 'plus aucun son')
	T.assertEqual(env.sounds.door_body_impact, impacts)
	T.assertEqual(door.getDrawPosition, own, 'la porte est immobile')
	T.assertTrue(not door.removed and env.sounds.door_break == nil)
end

for name, leave in pairs({
	['parti'] = function(z) z.actor.x = 0 end,
	['parti juste hors de portée'] = function(z) z.actor.x = 55 end,
	['mort'] = function(z) z.actor.isDead = function() return true end end,
	['assommé'] = function(z) z.actor.isUnconscious = function() return true end end,
	['à terre'] = function(z) z.actor.__dsDown = {} end,
	['rendormi'] = function(z) z.actor.__dsDormant = true end,
}) do
	T.test('assaut arrêté net : zombie ' .. name, function()
		local door, z, own = sturdy()
		struck(door, z)
		leave(z)
		quiet(door, z, own)
	end)
end

T.test('assaut arrêté net : zombie retiré de la carte (sommeil lointain)', function()
	local door, z, own = sturdy()
	struck(door, z)
	quiet(door, z, own, {})
end)

T.test('assaut arrêté net : le joueur ouvre la porte', function()
	local door, z, own = sturdy()
	struck(door, z)
	door.opened = true
	z.actor.x = 0
	quiet(door, z, own)
end)

T.test('coup en l air : parti avant qu il porte, rien ne se passe', function()
	local door, z, own = sturdy()
	T.assertTrue(run(5, { z }, {}, function() return z.actor.melee == true end) ~= nil)
	local strikes = env.module:getState().strikes
	z.actor.x, z.actor.door = 0, nil
	run(1, { z })
	T.assertEqual(env.module:getState().strikes, strikes)
end)

T.test('un coup puis plus de demande du jeu : il frappe jusqu à la rupture', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door)
	T.assertTrue(run(20, { z }, {}, function() return env.module:getState().strikes >= 1 end) ~= nil)
	z.actor.door = nil
	run(1, { z })
	z.actor.x = 55 -- recul, bousculade : il revient
	run(3, { z })
	T.assertTrue(z.doorGoal ~= nil and env.module:isHolding(z.actor), 'il reste engagé')
	z.actor.x = z.doorGoal.x
	T.assertTrue(run(40, { z }, {}, gone(door)) ~= nil, 'brisée')
end)

-- --- Quelle porte : le chemin ---------------------------------------------------

local door_route = require('scripts/door_route')

-- Grille 40 x 30 de 16 px ; mur vertical à la colonne 13 (x = 192..208).
local function wall(holes)
	local open = {}
	for _, gy in ipairs(holes or {}) do open[gy] = true end
	return { tile = 16, width = 40, height = 30,
		state = function(gx, gy) return gx == 13 and not open[gy] and 2 or 0 end }
end

local function doorAt(y, fields) -- embrasure de trois cases autour de y
	local door = newDoor({ x = 200, y = y, openRotation = 0 })
	for k, v in pairs(fields or {}) do door[k] = v end
	return door
end

T.test('chemin : la porte qui sépare, jamais la voisine inutile ; passage libre préféré', function()
	-- deux portes voisines ; la cible est dans une pièce fermée derrière la seconde
	local a, b = doorAt(120), doorAt(200)
	local grid = wall({ 7, 8, 9, 12, 13, 14 })
	local box = { tile = 16, width = 40, height = 30, state = function(gx, gy)
		if gx > 13 and gy == 10 then return 2 end -- cloison entre les deux pièces
		return grid.state(gx, gy)
	end }
	local list = { { door = a, cost = 100 }, { door = b, cost = 100 } }
	local route = door_route.find(box, 150, 140, 300, 220, list)
	T.assertTrue(route and route.door == b, 'la bonne porte, pas la plus proche')
	-- un trou dans le mur tout près : il le prend
	route = door_route.find(wall({ 7, 8, 9, 15, 16, 17 }), 180, 230, 300, 240,
		{ { door = a, cost = 300 } })
	T.assertTrue(route and route.door == nil)
	T.assertTrue(route.waypoint.x > 180)
	T.assertEqual(door_route.find(wall(), 150, 140, 300, 220, {}), false, 'aucun passage')
	T.assertEqual(door_route.find(wall({ 7, 8, 9 }), 150, 120, 300, 120,
		{ { door = a, cost = false } }), false, 'porte de mission : un mur')
end)

local function besiege(holes, sturdyDoor)
	newEnv()
	local shape = { holes = holes or { 7, 8, 9 } }
	local grid = { tile = 16, width = 40, height = 30 }
	grid.state = function(gx, gy) return wall(shape.holes).state(gx, gy) end
	env.module = barricade.new({ maxBlows = 1e9, blows = {} }, { -- coups comptés un à un (voir test_barricade)

		log = function() end, grid = grid, clearLine = function() return false end,
		sound = { playWorld = function() end },
		priorityRenderer = { add = function() end, remove = function() end },
		objectSelector = { doorController = {}, attemptInteract = function() return false end },
		cutscene = { state = { getCutscene = function() end } },
		game = { addHUDElement = function() end },
	})
	local door = doorAt(120)
	door.unbreakable = sturdyDoor
	local z = newZombie(door, 'normal', 184)
	z.actor.y = 120
	local ctx = { doors = { door }, player = { getCenter = function() return 300, 120 end } }
	T.assertTrue(run(20, { z }, ctx, function() return env.module:getState().strikes >= 1 end) ~= nil)
	z.actor.door = nil
	return door, z, ctx, shape
end

T.test('pendant l assaut : un chemin plus court s ouvre, il le prend', function()
	local door, z, ctx, shape = besiege(nil, true)
	shape.holes = { 7, 8, 9, 10, 11, 12, 13 } -- la porte voisine vient de tomber
	run(4, { z }, ctx)
	local strikes = env.module:getState().strikes
	run(3, { z }, ctx)
	T.assertEqual(env.module:getState().strikes, strikes, 'il a lâché la porte')
	T.assertFalse(env.module:isHolding(z.actor))
end)

T.test('pendant l assaut : le détour est plus long, il frappe jusqu à la rupture', function()
	local door, z, ctx, shape = besiege()
	shape.holes = { 7, 8, 9, 29 }
	T.assertTrue(run(90, { z }, ctx, function() return door.opened or door.removed end) ~= nil,
		'elle cède')
end)

T.test('la porte touchée ne mène pas à la cible : il ne la frappe pas', function()
	local door, z, ctx = besiege()
	local other = newZombie(door, 'normal', 184)
	other.actor.y = 120
	-- sa cible est de son côté du mur
	ctx.player = { getCenter = function() return 100, 300 end }
	run(3, { other }, ctx)
	T.assertFalse(env.module:isHolding(other.actor))
	T.assertTrue(other.doorGoal == nil or other.doorGoal.x < 192)
end)

-- --- Casse impossible et indécision --------------------------------------------

-- Siège sans porte rencontrée : grille libre, zombie arrêté, aucune demande du jeu.
local function layout(state, fields, at, player)
	newEnv()
	local shape = { state = state }
	local grid = { tile = 16, width = 40, height = 30,
		state = function(gx, gy) return shape.state(gx, gy) end }
	env.module = barricade.new({ maxBlows = 1e9, blows = {} }, { -- coups comptés un à un (voir test_barricade)

		log = function() end, grid = grid, clearLine = function() return false end,
		sound = { playWorld = function() end },
		priorityRenderer = { add = function() end, remove = function() end },
		objectSelector = { doorController = {}, attemptInteract = function() return false end },
		cutscene = { state = { getCutscene = function() end } },
		game = { addHUDElement = function() end },
	})
	local door = doorAt(120, fields)
	door.setLocked = function(self, value) self.locked = value end
	local z = newZombie(nil, 'normal', at[1])
	z.actor.y = at[2]
	local ctx = { doors = { door },
		player = { getCenter = function() return player[1], player[2] end } }
	return door, z, ctx, shape, grid
end

local function reachesAndStrikes(z, ctx)
	run(2.5, { z }, ctx)
	T.assertTrue(z.doorGoal ~= nil, 'envoyé à la porte')
	run(1.5, { z }, ctx)
	T.assertTrue(z.doorGoal ~= nil and z.doorGoal.x < 200, 'et il n\'y renonce pas en route')
	z.actor.x, z.actor.y = z.doorGoal.x, z.doorGoal.y
	run(8, { z }, ctx)
	local strikes = env.module:getState().strikes
	T.assertTrue(strikes > 5, 'il frappe : ' .. strikes)
end

T.test('porte verrouillée sur un détour en U : la cible est du même côté, il la casse quand même', function()
	-- cloison entre le zombie et sa cible ; le seul chemin passe la porte puis revient
	local function state(gx, gy)
		if gy == 14 and gx <= 13 then return 2 end
		if gx == 13 and not (gy >= 7 and gy <= 9 or gy >= 27) then return 2 end
		return 0
	end
	local door, z, ctx, _, grid = layout(state, { locked = true }, { 150, 120 }, { 100, 300 })
	local route = door_route.find(grid, 150, 120, 100, 300, { { door = door, cost = 500 } })
	T.assertTrue(route and route.door == door, 'préalable : le chemin passe par elle')
	reachesAndStrikes(z, ctx)
end)

T.test('porte coulissante fermée sur le seul chemin : un zombie arrêté va la casser', function()
	local door, z, ctx = layout(wall({ 7, 8, 9 }).state, { class = 'door_sliding' },
		{ 120, 120 }, { 300, 120 })
	reachesAndStrikes(z, ctx)
end)

-- Passage libre en bas du mur : un peu moins cher que de casser la porte.
local function detour(holes)
	local rows = { 7, 8, 9 }
	for _, gy in ipairs(holes) do rows[#rows + 1] = gy end
	return wall(rows).state
end

local function committed()
	local door, z, ctx, shape, grid = layout(detour({ 22, 23, 24 }), nil, { 184, 120 }, { 300, 120 })
	z.actor.door = door
	run(0.1, { z }, ctx)
	z.actor.door = nil -- il s'éloigne : le jeu ne lui demande plus la porte
	T.assertTrue(z.doorGoal ~= nil and z.doorGoal.y > 120, 'préalable : il contourne')
	return door, z, ctx, shape, grid
end

T.test('détour choisi : il s\'y tient, sans revenir vers la porte entre deux calculs', function()
	local _, z, ctx = committed()
	for _ = 1, 300 do
		z.actor.y = z.actor.y + 40 * DT -- il marche : on ne le croit pas arrêté
		run(DT, { z }, ctx)
		T.assertTrue(z.doorGoal ~= nil and z.doorGoal.y > 120, 'destination gardée')
	end
end)

T.test('détour choisi : un écart de coût infime ne le fait pas revenir forcer', function()
	local door, z, ctx, _, grid = committed()
	door.bashes = 1 -- un autre l'a entamée : la porte devient à peine moins chère (505 px contre 513)
	local route = door_route.find(grid, 184, 120, 300, 120, { { door = door, cost = 388.8 } })
	T.assertTrue(route and route.door == door, 'préalable : à froid, il casserait')
	local home = z.actor.x
	local function moving(seconds) -- il avance : ni arrêté, ni coincé
		for i = 1, seconds * 2 do
			z.actor.x = home - (i % 2) * 10
			run(0.5, { z }, ctx)
		end
	end
	moving(2)
	z.actor.door = door -- il repasse contre le battant
	moving(4)
	T.assertEqual(env.module:getState().strikes, 0, 'il continue son détour')
	T.assertTrue(z.doorGoal ~= nil and z.doorGoal.y > 120)
end)

T.test('détour choisi mais coincé contre la porte : il la force au lieu de rester collé', function()
	local door, z, ctx = committed()
	run(1, { z }, ctx)
	T.assertEqual(env.module:getState().strikes, 0, 'pas tout de suite')
	local strayed = 0
	local t = run(20, { z }, ctx, function() -- il ne bouge pas : un angle, un corps trop gros
		if env.module:getState().strikes > 0 and env.module:getState().detours[z] then strayed = strayed + 1 end
		return env.module:getState().bursts > 0
	end)
	T.assertTrue(t ~= nil, 'la porte cède')
	T.assertTrue(t < 15, 'sans traîner : ' .. tostring(t)) -- 12 coups avec les réglages de ces tests (3 en jeu)
	T.assertEqual(strayed, 0, 'il ne repart pas en détour entre deux coups')
end)

T.test('un souci de dessin des éclats n\'arrête pas l\'assaut', function()
	newEnv()
	local door = newDoor()
	local hit, update = door_breach.hit, door_breach.update
	door_breach.hit = function() error('image illisible') end
	door_breach.update = function() error('éclats illisibles') end
	local t = run(40, { newZombie(door) }, {}, gone(door))
	door_breach.hit, door_breach.update = hit, update
	T.assertTrue(t ~= nil, 'la porte cède quand même')
	T.assertEqual(env.module:getState().failed, false, 'le module reste en service')
end)

T.test('détour choisi : passage refermé, il revient casser sans traîner', function()
	local door, z, ctx, shape = committed()
	shape.state = detour({})
	run(2, { z }, ctx)
	z.actor.door = door
	run(2, { z }, ctx)
	T.assertTrue(env.module:getState().strikes > 0, 'il frappe')
end)

T.test('détour terminé : cible en accès direct, le jeu reprend la main', function()
	local _, z, ctx = committed()
	ctx.player = { getCenter = function() return 100, 120 end }
	run(2, { z }, ctx)
	T.assertEqual(z.doorGoal, nil)
end)

-- --- L'image de la porte ---------------------------------------------------------

T.test('découpe : les morceaux couvrent l image une fois, moignons compris', function()
	for roll = 0, 20 do
		local seen, stumps = {}, 0
		for _, p in ipairs(door_breach.pieces(48, 8, roll)) do
			if p.stump then stumps = stumps + 1 end
			for _, r in ipairs(p.rows) do
				for u = r[1], r[1] + r[3] - 1 do
					local key = u .. ':' .. r[2]
					T.assertFalse(seen[key] == true, 'pixel pris deux fois ' .. key)
					seen[key] = true
				end
			end
		end
		local n = 0
		for _ in pairs(seen) do n = n + 1 end
		T.assertEqual(n, 48 * 8)
		T.assertEqual(stumps, 2)
	end
end)

T.test('porte du jeu : image abîmée en cours d assaut, débris du jeu, morceaux de son image', function()
	local frame = { getViewport = function() return 0, 0, 48, 8 end }
	quadLoader = { allQuads = { Door_wood_1 = { texture = {}, quad = frame },
		Door_wood_1_broken = { texture = {}, quad = frame } } }
	newEnv()
	local gibs, damaged = 0, false
	local door = newDoor({ quad = 'Door_wood_1', BREAK_MAP = { Door_wood_1 = 'Door_wood_1_broken' } })
	function door:setQuad(q) self.quad = q damaged = q == 'Door_wood_1_broken' end
	function door:makeGibs() gibs = gibs + 1 end
	local t = run(40, { newZombie(door) }, {}, gone(door))
	local debris = door_breach.getState().debris
	quadLoader = nil
	T.assertTrue(t ~= nil)
	T.assertTrue(damaged, 'image abîmée')
	T.assertEqual(gibs, 1)
	T.assertTrue(#debris >= 6 and debris[1].rows ~= nil and debris[1].name == 'Door_wood_1')
end)

T.run()
