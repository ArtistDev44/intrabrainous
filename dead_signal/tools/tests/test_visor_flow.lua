-- DEAD SIGNAL — le trajet du sang sur le verre brisé (scripts/visor_flow.lua, visor_blood.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local flow = require('scripts/visor_flow')
local blood = require('scripts/visor_blood')

--- Une carte dessinée : '#' verre, '.' trou ; du verre partout autour.
local function glass(...)
	local rows = { ... }
	return function(x, y)
		local row = rows[y + 1]
		return not row or x < 0 or x >= #row or row:sub(x + 1, x + 1) == '#'
	end
end
local function follow(path)
	local out = {}
	for _, c in ipairs(path) do out[#out + 1] = c.x .. ',' .. c.y end
	return table.concat(out, ' ')
end

T.test('sur un verre entier, elle descend tout droit', function()
	local path, hangs = flow.path(flow.map(nil), 100, 50, 5)
	T.assertEqual(follow(path), '100,50 100,51 100,52 100,53 100,54')
	T.assertFalse(hangs)
end)

T.test('au bord d\'un trou, elle suit le rebord dans le sens de la pente', function()
	local solid = glass(
		'##########',
		'##########',
		'###.......',
		'#####.....',
		'#######...',
		'##########')
	-- arrivée en (8,1), la pente du rebord descend vers la gauche : elle contourne le trou
	local path = flow.path(solid, 8, 0, 14)
	T.assertEqual(path[2].x .. ',' .. path[2].y, '8,1')
	T.assertTrue(path[2].rim, 'elle touche le rebord')
	for _, c in ipairs(path) do T.assertTrue(solid(c.x, c.y), 'jamais dans le trou') end
	T.assertEqual(path[#path].y > 3, true, 'elle finit plus bas')
end)

T.test('au point le plus bas d\'une dent de verre, elle s\'arrête et pend', function()
	local solid = glass(
		'#########',
		'.#######.',
		'..#####..',
		'...###...',
		'....#....',
		'.........')
	for x = 1, 7 do
		local path, hangs = flow.path(solid, x, 0, 60)
		T.assertEqual(follow({ path[#path] }), '4,4', 'partie de ' .. x)
		T.assertTrue(hangs)
	end
	T.assertEqual(#flow.path(solid, 0, 3, 60), 0, 'partie d\'un trou : rien')
end)

T.test('carte lue à l\'endroit, retournée, et étirée sur un écran plus large', function()
	local bytes = {}
	for y = 0, flow.ROWS - 1 do
		bytes[#bytes + 1] = ('\0\0\0\255'):rep(100) .. ('\0\0\0\0'):rep(flow.COLS - 100)
	end
	bytes = table.concat(bytes)
	local plain, turned, wide = flow.map(bytes), flow.map(bytes, -1), flow.map(bytes, 1, 860)
	T.assertTrue(plain(99, 200) and not plain(100, 200))
	T.assertTrue(turned(540, 200) and not turned(539, 200))
	T.assertTrue(wide(133, 200) and not wide(134, 200))
	T.assertTrue(plain(-1, 0) and plain(0, 400), 'hors de l\'écran : rien ne se voit')
end)

T.test('le rebord garde du sang sur sa tranche, et ce sang coule', function()
	-- le verre s'arrête en biais, de (0, 60) à (640, 220)
	local function solid(x, y) return y < 60 + x / 4 end
	local list, v = {}, 5
	local function rng() v = (v * 48271) % 2147483647 return v / 2147483647 end
	for _ = 1, 4 do blood.add(list, 0, 1, 0, rng) end
	local coat, onRim, cells = 0, 0, 0
	for _, s in ipairs(list) do
		local layout = blood.layout(s, solid, 300, 128)
		coat = coat + #layout.coat
		for _, c in ipairs(layout.coat) do T.assertTrue(solid(c.x, c.y) and not solid(c.x, c.y + 1) or flow.rim(solid, c.x, c.y)) end
		T.assertTrue(#layout.runs <= 6, 'un nombre borné')
		for _, run in ipairs(layout.runs) do
			for _, c in ipairs(run.path) do
				cells = cells + 1
				T.assertTrue(solid(c.x, c.y))
				if c.rim then onRim = onRim + 1 end
			end
		end
	end
	T.assertTrue(coat > 40, coat .. ' cases de rebord salies')
	T.assertTrue(onRim > cells * 0.4, 'le sang longe le rebord : ' .. onRim .. ' cases sur ' .. cells)
end)

T.test('même tache, même verre : même dessin ; rapide', function()
	local function solid(x, y) return (x - 300) ^ 2 + (y - 160) ^ 2 > 900 end
	local splat = { x = 0, y = 0, angle = 1, born = 0, size = 1, seed = 42, drips = {} }
	local a, b = blood.layout(splat, solid, 300, 125), blood.layout(splat, solid, 300, 125)
	T.assertEqual(#a.runs, #b.runs)
	T.assertEqual(follow(a.coat), follow(b.coat))
	local t = os.clock()
	for _ = 1, 100 do blood.layout(splat, solid, 300, 125) end
	T.assertTrue((os.clock() - t) / 100 < 0.004, 'moins de 4 ms par tache, deux par image au plus')
	print(string.format('  %.2f ms par tache', (os.clock() - t) * 10))
end)

T.run()
