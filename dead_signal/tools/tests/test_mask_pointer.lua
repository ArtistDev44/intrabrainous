-- DEAD SIGNAL — le repère peint au sol vers un masque ou un filtre (scripts/mask_pointer.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local pointer = require('scripts/mask_pointer')
local world_layer = require('scripts/world_layer')

local function pen()
	local g = { drawn = {}, made = 0 }
	g.newImage = function() g.made = g.made + 1 return { id = g.made, setFilter = function() end } end
	g.setColor = function(_, _, _, a) g.alpha = a end
	g.draw = function(image, x, y) g.drawn[#g.drawn + 1] = { image = image, x = x, y = y, alpha = g.alpha } end
	return g
end
love = love or {}
love.image = { newImageData = function(w, h)
	T.assertEqual(w, 33)
	T.assertEqual(h, 33)
	return { setPixel = function(_, x, y, r, v, b, a)
		assert(x >= 0 and x < 33 and y >= 0 and y < 33)
		for _, c in ipairs({ r, v, b, a }) do assert(c >= 0 and c <= 1, 'couleurs entre 0 et 1') end
	end }
end }

local function model(x, y, time, target)
	local m = { px = x, py = y, time = time }
	if target then
		m.arrow = { x = target[1], y = target[2], distance = math.sqrt((target[1] - x) ^ 2 + (target[2] - y) ^ 2) }
	end
	return m
end
local function alive()
	local n, last = 0, nil
	for _, mark in ipairs(pointer.update(model(0, 0, 0))) do if not mark.gone then n, last = n + 1, mark end end
	return n, last
end

T.test('pochoir : la pointe rouge montre l\'objet dans les seize directions', function()
	for i = 0, pointer.STEPS - 1 do
		local angle = i * 2 * math.pi / pointer.STEPS
		local sx, sy, n = 0, 0, 0
		for dy = -16, 16 do
			for dx = -16, 16 do
				if pointer.at(dx, dy, angle) == 'x' then sx, sy, n = sx + dx, sy + dy, n + 1 end
			end
		end
		T.assertTrue(n >= 14, 'pointe lisible')
		local off = (math.atan2(sy, sx) - angle + math.pi) % (2 * math.pi) - math.pi
		T.assertTrue(math.abs(off) < 0.15, 'pointe à ' .. i .. ' : ' .. off)
		local step, shown = pointer.step(angle + 0.1)
		T.assertEqual(step, i + 1)
		T.assertNear(shown, angle)
	end
	T.assertEqual((pointer.step(-math.pi / 2)), (pointer.step(3 * math.pi / 2)))
end)

T.test('pochoir : pas de fond opaque, une peinture usée', function()
	local painted, worn, chipped = 0, 0, 0
	for dy = -10, 10 do
		for dx = -10, 10 do
			if dx * dx + dy * dy <= 100 then
				local kind, paint = pointer.at(dx, dy, 0)
				if kind then painted = painted + 1 end
				if kind and paint < 1 then worn = worn + 1 end
				local d = math.sqrt(dx * dx + dy * dy)
				if d >= 9 and not kind then chipped = chipped + 1 end
			end
		end
	end
	T.assertTrue(painted < 0.55 * math.pi * 100, 'le sol se voit : ' .. painted)
	T.assertTrue(worn > 10 and chipped > 3, worn .. ' passés, ' .. chipped .. ' écaillés')
	T.assertTrue(pointer.PAINT < 1 and pointer.VEIL < 0.4)
end)

T.test('la marque reste à sa place pendant que Sean bouge', function()
	pointer.reset()
	local mark = pointer.update(model(0, 0, 1, { 500, 0 }))[1]
	T.assertEqual(mark.x, pointer.RADIUS)
	T.assertEqual(mark.y, 0)
	for i = 1, 20 do
		local list = pointer.update(model(i, i / 4, 1 + i / 60, { 500, 0 }))
		T.assertEqual(#list, 1)
		T.assertEqual(list[1], mark)
	end
	T.assertEqual(mark.x .. ',' .. mark.y, pointer.RADIUS .. ',0')
end)

T.test('elle s\'efface et une autre apparaît : marchée dessus, dépassée, de côté, autre objet', function()
	for name, case in pairs({
		dessus = { model(40, 0, 2, { 500, 0 }) }, loin = { model(-30, 0, 2, { 500, 0 }) },
		cote = { model(0, 60, 2, { 500, 0 }) }, objet = { model(0, 0, 2, { 0, 500 }) },
	}) do
		pointer.reset()
		local first = pointer.update(model(0, 0, 1, { 500, 0 }))[1]
		local m = case[1]
		local list = pointer.update(m)
		T.assertEqual(#list, 2, name)
		T.assertEqual(first.gone, 2, name)
		T.assertNear(pointer.opacity(first, 2), 1)
		T.assertEqual(pointer.opacity(list[2], 2), 0, 'elle vient en douceur')
		T.assertTrue(pointer.opacity(first, 2.15) < 1 and pointer.opacity(list[2], 2.15) > 0)
		local d = math.sqrt((list[2].x - m.px) ^ 2 + (list[2].y - m.py) ^ 2)
		T.assertTrue(math.abs(d - pointer.RADIUS) <= 1, 'devant lui')
		m.time = 2.4
		T.assertEqual(#pointer.update(m), 1, 'l\'ancienne est partie')
	end
end)

T.test('une course ne sème pas de traînée ; aucune marque sans objet ou l\'objet sous les yeux', function()
	pointer.reset()
	local most = 0
	for i = 0, 240 do most = math.max(most, #pointer.update(model(i * 3, 0, i / 60, { 2000, 0 }))) end
	T.assertTrue(most <= 3, most .. ' marques à la fois')
	local now = 5
	pointer.update(model(720, 0, now, { 780, 0 }))
	T.assertEqual((alive()), 0)
	T.assertEqual(#pointer.update(model(720, 0, now + 1)), 0)
	pointer.update(model(0, 0, 50, { 500, 0 }))
	T.assertEqual(#pointer.update(model(0, 0, 0.5, { 500, 0 })), 1, 'nouvelle partie : horloge remise à zéro')
end)

T.test('peinte au sol puis voilée : même place, même image, deux opacités', function()
	pointer.reset()
	local g = pen()
	pointer.prepare(g)
	T.assertEqual(g.made, pointer.STEPS)
	pointer.paint(g, model(0, 0, 1, { 0, 500 }))
	T.assertEqual(#g.drawn, 0, 'encore invisible')
	local m = model(0, 0, 2, { 0, 500 })
	pointer.paint(g, m)
	pointer.veil(g, m)
	T.assertEqual(#g.drawn, 2)
	local paint, veil = g.drawn[1], g.drawn[2]
	T.assertEqual(paint.image, veil.image)
	T.assertEqual(paint.x .. ',' .. paint.y, veil.x .. ',' .. veil.y)
	T.assertEqual(paint.x, -pointer.HALF)
	T.assertEqual(paint.y, pointer.RADIUS - pointer.HALF)
	T.assertNear(paint.alpha, 255 * pointer.PAINT)
	T.assertNear(veil.alpha, 255 * pointer.VEIL)
	T.assertEqual(g.made, pointer.STEPS, 'rien n\'est peint en pleine partie')
	T.assertEqual(g.alpha, 255)
	m.hidden = true
	pointer.paint(g, m)
	pointer.veil(g, m)
	T.assertEqual(#g.drawn, 2, 'cinématique')
end)

T.test('la peinture passe sous les corps et avant la composition du jeu', function()
	package.loaded['scripts/log'] = { write = function() end }
	local view = require('scripts/gasmask_view')
	local depths = {}
	love.graphics = setmetatable({}, { __index = function() return function() end end })
	love.timer = love.timer or { getTime = function() return 0 end }
	priorityRenderer = { add = function(_, object, depth) depths[#depths + 1] = { object, depth } end, remove = function() end }
	view.set({ px = 0, py = 0, time = 3, integrity = 1, health = 1, hidden = true })
	view.attach()
	local found
	for _, d in ipairs(depths) do if d[2] == world_layer.GROUND then found = d[1] end end
	T.assertTrue(found ~= nil, 'aucune couche au sol')
	T.assertTrue(world_layer.GROUND < world_layer.LEGS)
	pointer.update(model(0, 0, 3, { 500, 0 }))
	view.stop()
	priorityRenderer = nil
	T.assertEqual((alive()), 0, 'rien ne reste d\'une partie à l\'autre')
end)

T.run()
