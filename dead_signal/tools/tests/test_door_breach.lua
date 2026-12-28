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
	env.module = barricade.new(nil, {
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

T.test('histoire : verrou ou carte ne cèdent jamais ; cinématique ou nommée jamais détruite', function()
	for _, fields in ipairs({ { locked = true }, { class = 'keycard_door' }, { key = 'k' } }) do
		newEnv()
		local door = newDoor(fields)
		local z = newZombie(door, 'tank')
		run(60, { z }, { story = true, mapID = 'iv1_2', doors = { door } })
		T.assertFalse(door.removed == true or door.opened or z.actor.bashed == true)
	end
	for _, id in ipairs({ 'door_u_96', 'jacob_door' }) do
		newEnv()
		local door = newDoor({ id = id })
		local z = newZombie(door, 'tank')
		run(20, { z }, { story = true, mapID = 'iv1_2' })
		T.assertFalse(door.removed == true)
		T.assertTrue(door.opened, 'enfoncée par le jeu, comme avant')
	end
	newEnv()
	local plain = newDoor()
	T.assertTrue(run(20, { newZombie(plain, 'tank') }, { story = true, mapID = 'iv1_2' }, gone(plain)) ~= nil)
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

T.run()
