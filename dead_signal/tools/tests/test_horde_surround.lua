-- DEAD SIGNAL — encerclement du joueur par les zombies proches.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local controller = require('scripts/controller')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local global_mode = require('scripts/global_mode')

local S = config.horde.surround
local PLAYER_X, PLAYER_Y = 1000, 1000

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(key, fallback) return fallback end
config.debug = false

--- n zombies serrés du même côté (est), entre 120 et 200 px.
local function pack(n)
	local members = {}
	for i = 1, n do
		local angle = math.rad(-20 + 40 * (i - 1) / math.max(1, n - 1))
		local d = 120 + (i * 37) % 80
		members[i] = { id = 'z' .. i, x = PLAYER_X + math.cos(angle) * d, y = PLAYER_Y + math.sin(angle) * d }
	end
	return members
end

local function assign(members, prev, isOpen)
	return horde_ai.assignSurround(members, PLAYER_X, PLAYER_Y, prev,
		{ minCount = S.minCount, maxSlots = S.maxSlots, isOpen = isOpen })
end

--- Plus grand secteur vide autour du joueur, en degrés.
local function largestGap(angles)
	table.sort(angles)
	local gap = 0
	for i, a in ipairs(angles) do
		local nextAngle = angles[i + 1] or (angles[1] + 2 * math.pi)
		gap = math.max(gap, nextAngle - a)
	end
	return math.deg(gap)
end

local function sidesOf(result, members)
	local sides = {}
	for _, m in ipairs(members) do
		sides[#sides + 1] = result.angles[m.id]
			or (m.id == result.leader and math.atan2(m.y - PLAYER_Y, m.x - PLAYER_X)) or nil
	end
	return sides
end

T.test('un ou deux zombies : pas d encerclement', function()
	T.assertEqual(assign(pack(1)), nil)
	T.assertEqual(assign(pack(2)), nil)
end)

T.test('3, 6 et 12 zombies : angles distincts tout autour, un meneur tout droit', function()
	for _, n in ipairs({ 3, 6, 12 }) do
		local members = pack(n)
		local result = assign(members)
		T.assertEqual(result.angles[result.leader], nil, 'le meneur fonce droit')
		local sides = sidesOf(result, members)
		T.assertEqual(#sides, n)
		T.assertTrue(largestGap(sides) <= 360 / n + 0.01, n .. ' zombies : secteurs égaux')
	end
end)

T.test('au-delà de maxSlots : les zombies en trop foncent droit', function()
	local result = assign(pack(30))
	local n = 0
	for _ in pairs(result.angles) do n = n + 1 end
	T.assertEqual(n, S.maxSlots - 1)
	T.assertEqual(result.waiting, 30 - S.maxSlots)
end)

T.test('trajectoires : l ordre autour du joueur est conservé', function()
	local members = pack(12)
	local result = assign(members)
	local base = result.base
	local order = {}
	for _, m in ipairs(members) do
		if result.angles[m.id] then
			order[#order + 1] = {
				from = (math.atan2(m.y - PLAYER_Y, m.x - PLAYER_X) - base) % (2 * math.pi),
				to = (result.angles[m.id] - base) % (2 * math.pi),
			}
		end
	end
	table.sort(order, function(a, b) return a.from < b.from end)
	for i = 2, #order do T.assertTrue(order[i].to > order[i - 1].to) end
end)

T.test('déjà bien répartis : personne ne change de côté', function()
	local members = {}
	for i = 1, 6 do
		local a = (i - 1) * math.pi / 3
		members[i] = { id = i, x = PLAYER_X + math.cos(a) * (100 + i), y = PLAYER_Y + math.sin(a) * (100 + i) }
	end
	local result = assign(members)
	for i = 2, 6 do
		local a = (i - 1) * math.pi / 3
		T.assertNear(math.cos(result.angles[i] - a), 1, 1e-9)
	end
end)

T.test('stabilité : même répartition d une frame à l autre malgré les déplacements', function()
	local members = pack(8)
	local first = assign(members)
	local result = first
	for frame = 1, 100 do
		for i, m in ipairs(members) do
			m.x, m.y = m.x + math.sin(frame * i) * 3, m.y + math.cos(frame * i) * 3
		end
		result = assign(members, result)
		T.assertEqual(result, first, 'frame ' .. frame)
	end
end)

T.test('mort d un membre : nouvelle répartition sans lui, meneur conservé', function()
	local members = pack(6)
	local first = assign(members)
	local dead = nil
	for i, m in ipairs(members) do if m.id ~= first.leader then dead = i break end end
	local deadId = table.remove(members, dead).id
	local result = assign(members, first)
	T.assertTrue(result ~= first)
	T.assertEqual(result.angles[deadId], nil)
	T.assertEqual(result.leader, first.leader)
	T.assertTrue(largestGap(sidesOf(result, members)) <= 360 / 5 + 21)
end)

T.test('côté bouché : jamais attribué, et réattribué si un mur le ferme ensuite', function()
	local function open(angle) return math.sin(angle) > -0.3 end -- mur au nord
	local members = pack(8)
	local result = assign(members, nil, open)
	for _, angle in pairs(result.angles) do T.assertTrue(open(angle)) end
	T.assertTrue(result.waiting > 0, 'les zombies sans place foncent droit')
	local free = assign(members)
	local closed = assign(members, free, open)
	T.assertTrue(closed ~= free)
	for _, angle in pairs(closed.angles) do T.assertTrue(open(angle)) end
end)

T.test('point d approche : toujours plus près, droit au but à courte distance', function()
	for deg = -180, 180, 15 do
		for dist = 10, 270, 10 do
			local x, y, direct = horde_ai.surroundPoint(PLAYER_X + dist, PLAYER_Y,
				PLAYER_X, PLAYER_Y, math.rad(deg), S)
			local left = math.sqrt((x - PLAYER_X) ^ 2 + (y - PLAYER_Y) ^ 2)
			T.assertTrue(left <= dist * S.approachFactor + 1e-6 or direct)
			T.assertTrue(left <= S.approachMax + 1e-6)
			if dist <= S.commitRange or math.abs(deg) <= S.tolerance then T.assertTrue(direct) end
			if direct then T.assertEqual(left, 0) end
		end
	end
	local x, y, direct = horde_ai.surroundPoint(PLAYER_X + 200, PLAYER_Y, PLAYER_X, PLAYER_Y, nil, S)
	T.assertTrue(direct and x == PLAYER_X and y == PLAYER_Y, 'sans angle : droit sur le joueur')
end)

-- ---------------------------------------------------------------------------
-- Dans le contrôleur
-- ---------------------------------------------------------------------------
local player, open

local function reset()
	player = { x = PLAYER_X, y = PLAYER_Y }
	function player:getCenter() return self.x, self.y end
	_G.getPlayerActor = function() return player end
	open = function() return true end
	controller.zombies = {}
	controller.horde = nil
	controller.hordeSeq = 0
	controller.hordeSlowApplied = 1
	controller.gameTime = 0
	controller.mode = 'quarantine'
	controller.director = { wave = 1, totalKills = {}, score = 0 }
	controller.surround, controller.surroundTimer = nil, 0
	controller.chaseCursor, controller.sightCursor = 0, 0
end

local function add(x, y)
	local npc = { x = x, y = y, writes = 0 }
	npc.grid = { worldToGrid = function(_, wx, wy) return math.ceil(wx / 16), math.ceil(wy / 16) end }
	function npc:getCenter() return self.x, self.y end
	function npc:setDestPos(gx, gy)
		self.gx, self.gy, self.writes = gx, gy, self.writes + 1
	end
	function npc:getTargetPos() return self.gx, self.gy end
	function npc:runVerifiedRaycast(x1, y1) return open(x1, y1) end
	local z = { actor = npc, category = 'normal', wave = 1 }
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, 'normal', x, y, true)
	return z
end

--- Simule les déplacements avec les délais du moteur : un nouveau chemin
-- toutes les 0,4 s au plus (pathHold), sauf si le précédent est terminé.
-- each(z, distance après, déplacement de la frame)
local function play(seconds, each)
	local oldWalkable = global_mode.isWalkable
	global_mode.isWalkable = function(x, y) return open(x, y) end
	local ok, err = pcall(function()
		for _ = 1, seconds / 0.05 do
			controller.gameTime = controller.gameTime + 0.05
			controller:updateHorde(0.05)
			for _, z in ipairs(controller.zombies) do
				local npc = z.actor
				npc.hold = (npc.hold or 0) - 0.05
				if npc.gx and (npc.hold <= 0 or not npc.tx) then
					npc.tx, npc.ty, npc.hold = npc.gx * 16 - 8, npc.gy * 16 - 8, 0.4
				end
				local moved = 0
				local d = math.sqrt((npc.x - player.x) ^ 2 + (npc.y - player.y) ^ 2)
				if npc.tx and d > 30 then
					local dx, dy = npc.tx - npc.x, npc.ty - npc.y
					local left = math.sqrt(dx * dx + dy * dy)
					moved = math.min(left, (npc.speed or 80) * 0.05)
					if left > 0 then
						npc.x, npc.y = npc.x + dx / left * moved, npc.y + dy / left * moved
					end
					if moved >= left then npc.tx = nil end
					d = math.sqrt((npc.x - player.x) ^ 2 + (npc.y - player.y) ^ 2)
				end
				if each then each(z, d, moved) end
			end
		end
	end)
	global_mode.isWalkable = oldWalkable
	if not ok then error(err, 0) end
end

local function finalSides()
	local sides = {}
	for i, z in ipairs(controller.zombies) do
		sides[i] = math.atan2(z.actor.y - player.y, z.actor.x - player.x)
	end
	return sides
end

T.test('huit zombies venus de l est : contact de tous les côtés, sans jamais s arrêter', function()
	for _, speed in ipairs({ 36, 80, 160 }) do -- tank, normal, sprinter
		reset()
		for i = 1, 8 do add(PLAYER_X + 190 + i * 3, PLAYER_Y - 60 + i * 13).actor.speed = speed end
		local idle, arrival, time = 0, {}, 0
		play(900 / speed, function(z, d, moved)
			if z == controller.zombies[1] then time = time + 0.05 end
			if d <= 40 then arrival[z] = arrival[z] or time
			elseif not arrival[z] and moved == 0 then idle = idle + 1 end
		end)
		local first, last = math.huge, 0
		for i, z in ipairs(controller.zombies) do
			T.assertTrue(arrival[z] ~= nil, 'zombie ' .. i .. ' au contact, vitesse ' .. speed)
			first, last = math.min(first, arrival[z]), math.max(last, arrival[z])
		end
		T.assertEqual(idle, 0, 'aucune frame à l arrêt, vitesse ' .. speed)
		T.assertTrue(first <= 200 / speed, 'un zombie fonce droit : ' .. first)
		T.assertTrue(last <= 600 / speed, 'personne ne tourne sans fin : ' .. last)
		local gap = largestGap(finalSides())
		T.assertTrue(gap < 120, 'dos compris, vitesse ' .. speed .. ' : secteur vide ' .. gap)
	end
end)

T.test('témoin : sans encerclement, les huit arrivent du même côté', function()
	reset()
	S.enabled = false
	for i = 1, 8 do add(PLAYER_X + 190 + i * 3, PLAYER_Y - 60 + i * 13) end
	local ok, err = pcall(play, 6)
	S.enabled = true
	T.assertTrue(ok, tostring(err))
	T.assertTrue(largestGap(finalSides()) > 270)
end)

T.test('couloir : charge normale en ligne droite', function()
	reset()
	open = function(_, y) return math.abs(y - PLAYER_Y) <= 20 end
	for i = 1, 6 do add(PLAYER_X + 90 + i * 20, PLAYER_Y - 5 + i) end
	play(5, function(z)
		T.assertTrue(math.abs(z.actor.y - PLAYER_Y) <= 20, 'personne ne vise un mur')
	end)
	for _, z in ipairs(controller.zombies) do
		T.assertTrue(math.abs(z.actor.x - PLAYER_X) <= 40)
	end
end)

T.test('loin, endormi ou occupé : hors de l encerclement', function()
	reset()
	for i = 1, 4 do add(PLAYER_X + 150, PLAYER_Y + i * 10) end
	local far = add(PLAYER_X + S.radius + 100, PLAYER_Y)
	local asleep = add(PLAYER_X + 150, PLAYER_Y - 30)
	asleep.dormant = true
	local busy = add(PLAYER_X + 150, PLAYER_Y - 50)
	controller.isZombieBusy = function(_, z) return z == busy end
	local members = controller:surroundMembers(PLAYER_X, PLAYER_Y)
	controller.isZombieBusy = function() return false end
	T.assertEqual(#members, 4)
	for _, m in ipairs(members) do
		T.assertTrue(m.id ~= far.actor and m.id ~= asleep.actor and m.id ~= busy.actor)
	end
end)

T.test('zombie débloqué : ligne droite imposée pendant blockedTime', function()
	reset()
	for i = 1, 4 do add(PLAYER_X + 150, PLAYER_Y + i * 10) end
	controller.zombies[1].directUntil = S.blockedTime
	T.assertEqual(#controller:surroundMembers(PLAYER_X, PLAYER_Y), 3)
	controller.gameTime = S.blockedTime
	T.assertEqual(#controller:surroundMembers(PLAYER_X, PLAYER_Y), 4)
end)

T.test('60 zombies autour du joueur : destinations par frame plafonnées', function()
	reset()
	for i = 1, 60 do add(PLAYER_X + 80 + i * 2, PLAYER_Y + (i % 12) * 10) end
	local last = 0
	local oldGlue = horde_ai.glueSetDest
	local perFrame = 0
	horde_ai.glueSetDest = function(...)
		perFrame = perFrame + 1
		return oldGlue(...)
	end
	local ok, err = pcall(play, 3, function(z)
		if z == controller.zombies[#controller.zombies] then
			last = math.max(last, perFrame)
			perFrame = 0
		end
	end)
	horde_ai.glueSetDest = oldGlue
	T.assertTrue(ok, tostring(err))
	T.assertTrue(last > 0 and last <= config.horde.maxPathWritesPerFrame, 'max ' .. last)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
