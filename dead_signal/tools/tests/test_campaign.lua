-- DEAD SIGNAL — missions de campagne en mode zombie : portes cassées (broken_doors),
-- infectés supplémentaires et rondes coupées (campaign, horde_ai.glueRoot).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local campaign = require('scripts/campaign')
local broken_doors = require('scripts/broken_doors')
local horde_ai = require('scripts/horde_ai')

local function door(x, extra)
	local d = { x = x, y = 100, initX = x, initY = 100, closedRotation = 0, openRotation = 90,
		quad = 'Door_wood_1', key = '', locked = false }
	for k, v in pairs(extra or {}) do d[k] = v end
	return d
end

local function map()
	local data = {}
	for i = 1, 20 do data['door_u_' .. i] = door(i * 100) end
	data.door_u_1 = door(100, { locked = true })
	data.door_u_2 = door(200, { key = 'armory' })
	data.door_u_3 = door(300, { unbreakable = true })
	data.door_u_12 = door(1200)
	data.keycard_door_u_1 = door(3000, { keycard = true })
	data.door_garage_u_1 = door(3200)
	data.jacob_door = door(3400)
	return data
end

T.test("seules les missions de campagne sont concernées", function()
	for _, id in ipairs({ 'iv1_2', 'iv1_intro', 'iv2_map3', 'iv2_map18_1_gideon_1' }) do
		T.assertTrue(campaign.isMission(id), id)
	end
	for _, id in ipairs({ 'iv1_hideout', 'iv1_hideout2', 'iv2_hideout', 'antidote', 'quarantine', 'x_iv1_2' }) do
		T.assertFalse(campaign.isMission(id), id)
	end
end)

T.test("portes : environ 70 %, jamais celles de la mission, choix stable", function()
	local plan = broken_doors.plan('iv2_map3', map())
	T.assertEqual(#plan, 14) -- 70 % des 20 portes simples
	local seen = {}
	for _, d in ipairs(plan) do seen[d.id] = true end
	for _, id in ipairs({ 'door_u_1', 'door_u_2', 'door_u_3', 'door_u_12', 'keycard_door_u_1',
		'door_garage_u_1', 'jacob_door' }) do
		T.assertFalse(seen[id], id)
	end
	local again = broken_doors.plan('iv2_map3', map())
	for i, d in ipairs(plan) do
		T.assertEqual(again[i].id, d.id)
		T.assertEqual(again[i].variant, d.variant)
	end
end)

T.test("portes : retirées par le jeu, restes retrouvés après un rechargement", function()
	local data = map()
	data.goon_u_1 = { x = 0, y = 0 }
	local function world()
		local w = { mapObjectDataBySMI = data, objects = {} }
		for id, d in pairs(data) do
			if id:find('door', 1, true) then
				w.objects[#w.objects + 1] = { class = id:find('^keycard') and 'keycard_door' or 'door',
					id = id, x = d.x, y = d.y, width = 48,
					remove = function(self)
						for i, o in ipairs(w.objects) do if o == self then table.remove(w.objects, i) end end
					end }
			end
		end
		function w:getObjects() return self.objects end
		return w
	end
	local first, second = world(), world()
	local total = #first.objects
	T.assertEqual(broken_doors.apply(first, 'iv2_map3'), 14)
	T.assertEqual(#first.objects, total - 14)
	T.assertEqual(broken_doors.apply(second, 'iv2_map3'), 14)
	T.assertEqual(broken_doors.apply(world(), 'antidote'), 0)
	data.goon_u_1 = nil
	T.assertEqual(broken_doors.apply(world(), 'iv2_map3'), 0, 'carte sans ennemi')
	broken_doors.restore()
end)

T.test("restes : des images de la planche, autour de l\'embrasure", function()
	local names = {}
	for line in io.lines('../../files/textures/world/ds_doors.txt') do
		names[line:match('^(%S+)')] = true
	end
	local sprites = broken_doors.sprites(broken_doors.plan('iv2_map3', map()))
	T.assertTrue(#sprites > 40)
	for _, s in ipairs(sprites) do
		T.assertTrue(names[s.name], s.name)
		T.assertTrue(math.abs(s.y - 100) < 48 and s.x % 100 < 101, s.name)
	end
end)

T.test("infectés en plus : autant que de convertis, plafonnés", function()
	T.assertEqual(campaign.extraCount(0), 0)
	T.assertEqual(campaign.extraCount(23), 23)
	T.assertEqual(campaign.extraCount(59), campaign.EXTRA_MAX)
end)

T.test("places : loin du joueur, hors de vue, espacées", function()
	local points = {}
	for x = 0, 4000, 32 do points[#points + 1] = { x = x, y = 0 } end
	local seed = 0
	local function rng() seed = (seed + 0.618) % 1 return seed end
	local function sees(p) return p.x > 3000 end
	local spots = campaign.pickSpots(points, 20, rng, { { x = 0, y = 0 } }, { { x = 1500, y = 0 } }, sees)
	T.assertEqual(#spots, 20)
	for i, p in ipairs(spots) do
		T.assertTrue(p.x >= campaign.MIN_DISTANCE and p.x <= 3000)
		T.assertTrue(math.abs(p.x - 1500) >= campaign.SPACING)
		for j = 1, i - 1 do T.assertTrue(math.abs(p.x - spots[j].x) >= campaign.SPACING) end
	end
	-- petite carte : repli sur la distance courte, jamais en deçà
	local small = {}
	for x = 0, 640, 32 do small[#small + 1] = { x = x, y = 0 } end
	local near = campaign.pickSpots(small, 9, rng, { { x = 0, y = 0 } }, {}, nil)
	T.assertTrue(#near > 0 and #near < 9)
	for _, p in ipairs(near) do T.assertTrue(p.x >= campaign.NEAR_DISTANCE) end
end)

T.test("une porte à clé ferme la zone qu\'elle garde", function()
	local barriers = campaign.barriers(map())
	T.assertTrue(campaign.blocks(barriers, 200, 100), 'porte à clé')
	T.assertTrue(campaign.blocks(barriers, 3000, 108), 'porte à carte')
	T.assertFalse(campaign.blocks(barriers, 500, 100), 'porte simple')
	T.assertFalse(campaign.blocks(barriers, 100, 100), 'porte simple verrouillée : crochetable')
end)

T.test("plus de ronde ni de retour au poste", function()
	local cleared
	local npc = {
		x = 10, y = 20,
		getActivePatrolRoute = function() return 'ronde' end,
		getStartPos = function() return 900, 900 end,
		setPath = function() cleared = true end,
	}
	T.assertTrue(horde_ai.glueRoot(npc))
	T.assertEqual(npc:getActivePatrolRoute(), nil)
	T.assertEqual(npc:getBestAlertPatrolRoute(), nil)
	local x, y = npc:getStartPos()
	T.assertEqual(x, 10)
	T.assertEqual(y, 20)
	T.assertEqual(npc:getStartPosDist(), 0)
	T.assertTrue(cleared)
	T.assertFalse(horde_ai.glueRoot(npc), 'une seule fois')
end)

T.run()
