-- DEAD SIGNAL — par la fenêtre : porte fermée sur le chemin, ou vitre plus courte.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/audio_director'] = { playAt = function() end }
local poses, calm = {}, 0
package.loaded['scripts/zombie_anim'] = {
	vaultPose = function(npc, phase) poses[#poses + 1] = phase or 'fin' end,
	clearLine = function() return true end,
}
local horde_ai = require('scripts/horde_ai')
horde_ai.glueWalk = function() end
horde_ai.glueSetDestCached = function(npc, x, y) npc.dest = { x, y } end
horde_ai.glueCalm = function() calm = calm + 1 end
local vault = require('scripts/window_vault')

-- Une pièce coupée en deux par un mur (colonne 20) : porte fermée en ligne 10, et une
-- vitre en ligne 20. # mur, F vitre, B barreaux, U vitre infranchissable, D porte.
local T16 = 16
walls = { registeredByID = {
	[1] = {},
	[8] = { window = true, breakID = 18 }, [18] = { canClimb = true, quad = 'wall_window_broken' },
	[10] = { window = true, breakID = 19 }, [19] = { canClimb = false, quad = 'wall_window_broken' },
	[29] = { canClimb = false, quad = 'wall_barred_low' },
} }
local IDS = { ['#'] = 1, F = 8, U = 10, B = 29 }

local function makeWorld(glass, extra)
	local W, H, stride = 40, 30, 42
	local ids, states = {}, {}
	for y = 1, H do
		for x = 1, W do
			local c = '.'
			if x == 1 or y == 1 or x == W or y == H then c = '#' end
			if x == 20 then c = '#' end
			if x == 20 and y >= 9 and y <= 11 then c = 'D' end
			if x == 20 and y >= 19 and y <= 21 then c = glass or 'F' end
			local i = y * stride + x
			ids[i] = IDS[c] or 0
			states[i] = c == '.' and 0 or c == 'D' and 3 or 2
		end
	end
	local tiles = { getSize = function() return W, H end, getTileSize = function() return T16, T16 end,
		getTileIndex = function(_, x, y) return y * stride + x end,
		getWallID = function(_, i) return ids[i] end }
	local door = { DOOR = true, opened = false, x = 19.5 * T16, y = 9.5 * T16,
		getPFGridUpdateIndexes = function()
			return { 9 * stride + 20, 10 * stride + 20, 11 * stride + 20 }
		end }
	local world = { objects = { door }, door = door, broken = 0, ids = ids }
	for _, o in ipairs(extra or {}) do world.objects[#world.objects + 1] = o end
	for _, def in pairs(walls.registeredByID) do
		def.breakGlass = function(self, data, impact, emitter)
			ids[data.index] = self.breakID
			world.broken, world.emitter = world.broken + 1, emitter
		end
	end
	function world:getPathfindingGrid() return states end
	function world:getFloorTileGrid() return tiles end
	function world:getPhysics()
		return { queryBoundingBox = function(_, x1, y1, x2, y2, fn)
			local i = (math.floor((y1 + y2) / 2 / T16) + 1) * stride + math.floor((x1 + x2) / 2 / T16) + 1
			local data = { index = i, getWall = function() return walls.registeredByID[ids[i]] end }
			fn({ getUserData = function() return data end })
		end }
	end
	return world
end

local function zombie(x, y)
	local npc = { x = x, y = y, id = 'goon_alert' }
	function npc:getCenter() return self.x, self.y end
	function npc:getState() return { id = self.id } end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	function npc:isDead() return self.dead == true end
	function npc:setUpdated() end
	return npc
end

-- zombie à gauche de la porte, joueur à droite
local ZX, ZY, PX, PY = 18 * T16, 9.5 * T16, 26 * T16, 10 * T16

local function scene(glass, extra, z)
	vault.reset()
	poses, calm = {}, 0
	game = { worldObject = makeWorld(glass, extra) }
	local npc = zombie(ZX, ZY)
	z = z or {}
	z.actor, z.category = npc, z.category or 'normal'
	local owner = { zombies = { z }, gameTime = 0 }
	return owner, npc, z, game.worldObject
end

--- Fait tourner ; le zombie marche vers sa destination.
local function run(owner, seconds, npc, each)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do
		local v = vault.stateOf(npc)
		if npc.dest and v and (v.phase == 'approach' or v.phase == 'follow') then
			local dx, dy = npc.dest[1] - npc.x, npc.dest[2] - npc.y
			local d = math.sqrt(dx * dx + dy * dy)
			local step = math.min(d, 4)
			if d > 0 then npc.x, npc.y = npc.x + dx / d * step, npc.y + dy / d * step end
		end
		owner.gameTime = owner.gameTime + 0.05
		vault.update(owner, 0.05, PX, PY)
		T.assertTrue(not vault.failed, 'erreur dans le module')
		if each then each() end
	end
end

T.test('porte fermée sur le chemin : il va à la vitre, la brise, plonge et repart', function()
	local owner, npc, _, world = scene()
	local seen = {}
	run(owner, 12, npc, function()
		local v = vault.stateOf(npc)
		if v then seen[v.phase] = true end
		-- jamais dans le mur en dehors du saut
		local gx = math.floor(npc.x / T16) + 1
		if gx == 20 then
			T.assertEqual(v and v.phase, 'leap')
			local gy = math.floor(npc.y / T16) + 1
			T.assertTrue(gy >= 19 and gy <= 21, 'seulement par la vitre')
		end
	end)
	T.assertTrue(seen.approach and seen.smash and seen.leap and seen.down)
	T.assertEqual(world.broken, 1)
	T.assertTrue(world.emitter == npc, 'le bruit est celui du zombie')
	T.assertTrue(npc.x > 20 * T16 + 15, 'de l\'autre côté, hors du mur')
	T.assertTrue(not vault.stateOf(npc) and not npc.__dsVaulting)
	T.assertTrue(not vault.isBusy(npc))
end)

T.test('vitre infranchissable ou barreaux : il reste', function()
	for _, glass in ipairs({ 'U', 'B', '#' }) do
		local owner, npc, _, world = scene(glass)
		run(owner, 10, npc)
		T.assertTrue(not vault.stateOf(npc), glass)
		T.assertEqual(world.broken, 0)
		T.assertEqual(npc.x, ZX)
	end
end)

T.test('porte ouverte, ou mur invisible derrière la vitre : rien', function()
	local owner, npc, _, world = scene()
	world.door.opened = true
	run(owner, 8, npc)
	T.assertEqual(world.broken, 0)
	owner, npc, _, world = scene('F', { { class = 'invisible_wall',
		getCenter = function() return 21 * T16, 19.5 * T16 end,
		getDimensions = function() return 2 * T16, 5 * T16 end } })
	run(owner, 8, npc)
	T.assertEqual(world.broken, 0)
end)

T.test('aux aguets : il suit le bruit entendu, puis se calme', function()
	local owner, npc, _, world = scene(nil, nil, { senses = true })
	npc.__dsHeard = { x = 24 * T16, y = 10 * T16, at = 0 }
	run(owner, 18, npc)
	T.assertEqual(world.broken, 1)
	T.assertEqual(calm, 1)
	T.assertTrue(npc.x > 21 * T16)
end)

T.test('chasseur qui perd le joueur en route : abandon, aucun verrou', function()
	local owner, npc, z = scene()
	for _ = 1, 400 do
		run(owner, 0.05, npc)
		if vault.stateOf(npc) then break end
	end
	T.assertTrue(vault.isBusy(npc))
	z.senses = true
	run(owner, 0.1, npc)
	T.assertTrue(not vault.isBusy(npc) and not npc.__dsVaulting)
end)

T.test('aux aguets sans bruit, endormi, tank ou joueur à l\'abri : rien', function()
	for _, case in ipairs({ { senses = true }, { dormant = true }, { category = 'tank' } }) do
		local owner, npc, _, world = scene(nil, nil, case)
		run(owner, 8, npc)
		T.assertEqual(world.broken, 0)
	end
	local owner, npc, _, world = scene()
	owner.sheltered = true
	run(owner, 8, npc)
	T.assertEqual(world.broken, 0)
end)

T.test('en train de marteler la porte barricadée : la fenêtre gagne aussitôt', function()
	local owner, npc = scene()
	owner.barricade = { isHolding = function() return true end }
	run(owner, 0.3, npc)
	T.assertTrue(vault.isBusy(npc), 'sans attendre d\'être immobile')
end)

T.test('sans porte : la vitre seulement si elle épargne du chemin', function()
	-- une brèche dans le mur en ligne 12 (contour court), ou en ligne 3 loin de la vitre
	for _, case in ipairs({ { gap = { 8, 12 }, broken = 0 }, { gap = { 2, 4 }, broken = 1 } }) do
		local owner, npc, _, world = scene()
		world.door.opened = true
		local states = world:getPathfindingGrid()
		for y = 9, 11 do world.ids[y * 42 + 20], states[y * 42 + 20] = 1, 2 end
		for y = case.gap[1], case.gap[2] do world.ids[y * 42 + 20], states[y * 42 + 20] = 0, 0 end
		npc.y = case.broken == 0 and 10 * T16 or 20 * T16
		local way = vault.find(world, npc.x, npc.y, PX, case.broken == 0 and 10 * T16 or 20 * T16)
		T.assertEqual(way and 1 or 0, case.broken, way and way.why)
	end
end)

T.test('abattu en plein saut, ou mode arrêté : jamais laissé dans le mur', function()
	for _, how in ipairs({ 'mort', 'arret' }) do
		local owner, npc = scene()
		for _ = 1, 400 do
			run(owner, 0.05, npc)
			local v = vault.stateOf(npc)
			if v and v.phase == 'leap' and v.t > 0.2 then break end
		end
		T.assertEqual(vault.stateOf(npc).phase, 'leap')
		if how == 'mort' then
			npc.dead = true
			run(owner, 0.1, npc)
		else
			vault.reset()
		end
		local gx = math.floor(npc.x / T16) + 1
		T.assertTrue(gx ~= 20 and npc.x > 0, how)
		T.assertTrue(not vault.isBusy(npc) and not npc.__dsVaulting)
	end
end)

T.test('interrompu en plein saut : il glisse jusqu\'au bord, sans y être posé d\'un coup', function()
	local pace = require('scripts/pace')
	local anim = package.loaded['scripts/zombie_anim']
	anim.stateOf, anim.shift = function() end, function() end
	for _, how in ipairs({ 'aveuglé', 'mort' }) do
		local owner, npc = scene()
		_G.getPlayerActor = function() return nil end
		for _ = 1, 400 do
			run(owner, 0.05, npc)
			local v = vault.stateOf(npc)
			if v and v.phase == 'leap' and v.t > 0.15 then break end
		end
		T.assertEqual(vault.stateOf(npc).phase, 'leap')
		owner.mode = 'global'
		pace.update(owner, 0.01)
		if how == 'mort' then npc.dead = true else npc.id = 'goon_flashbanged' end
		local worst = 0
		for _ = 1, 40 do
			local x, y = npc.x, npc.y
			vault.update(owner, 0.01, PX, PY)
			pace.update(owner, 0.01)
			worst = math.max(worst, math.sqrt((npc.x - x) ^ 2 + (npc.y - y) ^ 2))
		end
		T.assertTrue(worst > 0 and worst < 4, how .. ' : ' .. worst .. ' px en une image')
		T.assertTrue(math.floor(npc.x / T16) + 1 ~= 20, how .. ' : hors du mur')
		pace.reset()
	end
	_G.getPlayerActor = nil
end)

T.run()
