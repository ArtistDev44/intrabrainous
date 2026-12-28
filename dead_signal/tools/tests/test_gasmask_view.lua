-- DEAD SIGNAL — la visière (scripts/gasmask_view.lua) : fissures, mots, dessin, aberration.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

package.loaded['scripts/log'] = { write = function() end }
local view = require('scripts/gasmask_view')

local function inside(list, sublist)
	local have = {}
	for _, s in ipairs(list) do have[s] = true end
	for _, s in ipairs(sublist) do T.assertTrue(have[s], 'rien ne disparaît') end
end

T.test('les fêlures s\'aggravent sans bouger et laissent le centre libre', function()
	T.assertEqual(#view.cracks(42, 0), 0)
	local before = {}
	for _, d in ipairs({ 0.05, 0.25, 0.5, 0.7, 1 }) do
		local now = view.cracks(42, d)
		T.assertTrue(#now > #before, tostring(d))
		inside(now, before)
		before = now
	end
	for _, s in ipairs(before) do
		T.assertTrue(view.radius(s[3], s[4]) >= view.CLEAR - 0.03)
	end
	local _, _, one = view.cracks(42, 0.05)
	T.assertEqual(#one, 1, 'un seul impact d\'abord, les autres en partent')
end)

T.test('à la moitié du masque il est ouvert, de plus en plus, jamais au centre', function()
	for seed = 1, 4 do
		T.assertEqual(#view.holes(seed, 0.4), 0)
		local function area(d)
			local n = 0
			for _ in pairs(view.holeMask(seed, d)) do n = n + 1 end
			return n
		end
		local half, low = area(0.5), area(0.9)
		T.assertTrue(half > view.W * view.H * 0.02, 'brèche franche : ' .. half)
		T.assertTrue(low > half * 1.5 and low < view.W * view.H * 0.32, tostring(low))
		local bytes = view.glassBytes(seed, 0.5)
		local clear = 0
		for y = 0, view.H - 1 do
			for x = 0, view.W - 1 do
				if bytes:byte((y * view.W + x) * 4 + 4) == 0 then
					clear = clear + 1
					T.assertTrue(view.radius((x + 0.5) / view.W * 2 - 1, (y + 0.5) / view.H * 2 - 1) >= view.HOLE_CLEAR)
				end
			end
		end
		T.assertEqual(clear, half, 'image non filtrée dans le trou')
	end
end)

T.test('masque détruit : un grand trou béant, le centre reste jouable', function()
	for seed = 1, 4 do
		local function area(d)
			local n = 0
			for _ in pairs(view.holeMask(seed, d)) do n = n + 1 end
			return n
		end
		local gone = area(1)
		T.assertTrue(gone > area(0.95) * 1.25 and gone < view.W * view.H * 0.46, tostring(gone))
		for k in pairs(view.holeMask(seed, 1)) do
			local x, y = k % view.W, math.floor(k / view.W)
			T.assertTrue(view.radius((x + 0.5) / view.W * 2 - 1, (y + 0.5) / view.H * 2 - 1) >= view.HOLE_CLEAR)
		end
	end
end)

T.test('le verre suit le masque, le sang suit la vie, sans se mêler', function()
	local function m(integrity, health) return { integrity = integrity, health = health } end
	T.assertEqual(view.wear(m(1, 0.1)), 0)
	T.assertEqual(view.damage(m(0.1, 1)), 0)
	T.assertEqual(view.wear(m(0, 0.5)), 1, 'sans masque : la visière éclatée')
	T.assertNear(view.damage(m(0, 0.5)), 0.5)
	T.assertEqual((view.glass(m(1, 0.1))), 0)
	T.assertTrue(view.glass(m(0.4, 1)) > 0)
end)

T.test('sang rouge : dès les premiers dégâts en haut sur les côtés, en bas près de la mort', function()
	local function at(x, y, d) return (view.redAt(x, y, d)) end
	local high, low = view.redReach(0)
	T.assertEqual(high + low, 0)
	T.assertTrue(at(2, 2, 0.05) > 60 and at(view.W - 3, 2, 0.05) > 60)
	T.assertEqual(at(2, view.H - 3, 0.5), 0)
	T.assertTrue(at(2, view.H - 3, 0.85) > 60)
	T.assertTrue(view.redReach(0.9) >= 0.21, 'trois fois la capture')
	local function cover(d)
		local n = 0
		for y = 0, view.H - 1, 4 do
			for x = 0, view.W - 1, 4 do
				if at(x, y, d) > 30 then
					n = n + 1
					T.assertTrue(view.radius((x + 0.5) / view.W * 2 - 1, (y + 0.5) / view.H * 2 - 1) > 0.3, 'centre jouable')
				end
			end
		end
		return n
	end
	T.assertTrue(cover(0.25) < cover(0.5) and cover(0.5) < cover(0.9))
end)

T.test('les soins font reculer le sang en douceur', function()
	view.stop()
	local function at(time, health) local m = { time = time, health = health } view.set(m) return m.wound end
	T.assertNear(at(1, 0.4), 0.6)
	local healing = at(1.1, 1)
	T.assertTrue(healing > 0.3 and healing < 0.6)
	for i = 1, 60 do healing = at(1.1 + i * 0.1, 1) end
	T.assertEqual(healing, 0)
	view.stop()
end)

T.test('le verre seul : la buée et le sang ne couvrent pas le centre, aucun contour de masque', function()
	T.assertEqual(view.frameAlpha, nil)
	T.assertEqual(view.vignetteAlpha(0.4, 0.4), 0)
	T.assertTrue(view.vignetteAlpha(1, 1) > 200)
	T.assertEqual(view.blur({ integrity = 0 }), 1)
	T.assertEqual(view.blur({ integrity = 1 }), 1)
	T.assertEqual(view.fogAlpha(0, 0, 160, 90), 0)
end)

T.test('masque intact et pleine vie : aucun effet de vitre, ni reflet ni buée ni poussière ni éclair', function()
	T.assertEqual(view.glareAlpha, nil)
	local calls = {}
	local fake = setmetatable({}, { __index = function(_, name)
		return function() calls[name] = (calls[name] or 0) + 1 end
	end })
	fake.getWidth = function() return 1920 end
	fake.getHeight = function() return 1080 end
	fake.getFont = function() return nil end
	view.drawScreen(fake, { integrity = 1, health = 1, exposure = 0, flash = 0.3, time = 20, seed = 5 })
	T.assertEqual(calls.draw, nil)
	T.assertEqual(calls.rectangle, nil)
end)

T.test('fêlures : éclatantes à l\'impact, puis toujours lisibles', function()
	local m = { time = 10, hitAt = 10, cfg = {} }
	local peak = view.crackAlpha(m)
	m.time = 30
	T.assertTrue(peak > view.crackAlpha(m) and view.crackAlpha(m) >= 0.7)
	T.assertTrue(view.crackAlpha({ time = 3, cfg = {} }) >= 0.7)
end)

T.test('le verre brisé décale l\'image autour des impacts, jamais au centre ni sans masque', function()
	local bytes = view.glassBytes(5, 0.45)
	T.assertEqual(#bytes, view.W * view.H * 4)
	local function at(x, y) local i = (y * view.W + x) * 4 return bytes:byte(i + 1), bytes:byte(i + 2) end
	local moved, centre = 0, 0
	for y = 0, view.H - 1, 3 do
		for x = 0, view.W - 1, 3 do
			local r, gr = at(x, y)
			if r ~= 128 or gr ~= 128 then
				moved = moved + 1
				if view.radius((x + 0.5) / view.W * 2 - 1, (y + 0.5) / view.H * 2 - 1) < view.CLEAR then centre = centre + 1 end
			end
		end
	end
	T.assertTrue(moved > 200)
	T.assertEqual(centre, 0)
	T.assertEqual((view.glass({ integrity = 1 })), 0)
	T.assertTrue(view.glass({ integrity = 0 }) > 0, 'sans masque : visière éclatée')
	T.assertEqual((view.glass({ integrity = 0.4, cfg = { glass = 0 } })), 0)
	T.assertTrue(view.glass({ integrity = 0.4 }) > 0)
end)

T.test('aucune aberration avec un masque sain, de plus en plus ensuite', function()
	local m = { exposure = 0, flash = 0.3, cfg = {} }
	T.assertEqual((view.aberration(m)), 0)
	m.exposure, m.flash = 0.5, 0
	local mid = view.aberration(m)
	m.exposure = 1
	local shift, wave = view.aberration(m)
	T.assertTrue(mid > 0 and shift > mid and wave > 0)
	m.reduced = true
	T.assertEqual(select(2, view.aberration(m)), 0)
end)

-- LÖVE imité : on compte les appels.
local calls, texts, canvasSet
local g = setmetatable({}, { __index = function(_, name)
	return function() calls[name] = (calls[name] or 0) + 1 end
end })
g.getWidth = function() return 1920 end
g.getHeight = function() return 1080 end
g.getFont = function() return nil end
g.print = function(text) texts[text] = true end
g.newImage = function() return { setFilter = function() end } end
g.newShader = function() return { send = function() calls.send = (calls.send or 0) + 1 end } end
g.newCanvas = function() return 'mine' end
g.setCanvas = function(target) canvasSet[#canvasSet + 1] = target or 'screen' end
love = { graphics = g, image = { newImageData = function() return {} end } }
fonts = { get = function() return { getWidth = function() return 100 end, getHeight = function() return 18 end } end }

local function model(integrity)
	return { integrity = integrity, exposure = integrity > 0 and 0.4 or 1, grace = 12, health = 0.3, flash = 0,
		time = 1, seed = 5, px = 0, py = 0, cfg = {}, spots = { { x = 1, y = 2 } },
		figures = { { x = 100, y = 0, age = 0.5, life = 1 } }, arrow = { x = 300, y = 0, distance = 300 } }
end

T.test('la visière se dessine : textures, fissures, mots, silhouettes, flèche', function()
	calls, texts = {}, {}
	view.draw(g, model(0.4))
	T.assertTrue((calls.draw or 0) >= 3, 'textures et image des fêlures')
	T.assertTrue(not texts['30'] and not texts['AIR'], 'aucun instrument à l\'écran')
	T.assertEqual(calls.push, calls.pop)
	calls, texts = {}, {}
	view.draw(g, model(0))
	T.assertTrue(not texts['Find a mask'] and not texts['You are choking'], 'le masque troué le dit')
	T.assertTrue((calls.draw or 0) >= 3, 'bords troués, air toxique et fêlures')
	calls = {}
	view.drawGround(g, model(1))
	T.assertTrue(calls.rectangle > 40 and calls.ellipse == 1) -- le masque en pixels, et son ombre
end)

T.test('l\'image passe par une toile et revient à l\'écran ; tout est rendu à l\'arrêt', function()
	calls, texts, canvasSet = {}, {}, {}
	local original = function() g.setCanvas('mrt') g.setCanvas() end
	game = { MAIN_FRAMEBUFFER_PRIORITY = 100, mainFrameBuffer = { draw = original } }
	local layers = 0
	priorityRenderer = { add = function() layers = layers + 1 end, remove = function() layers = layers - 1 end }
	view.set(model(0.3))
	view.attach()
	view.attach()
	T.assertEqual(layers, 2)
	local set = g.setCanvas
	game.mainFrameBuffer:draw()
	T.assertEqual(table.concat(canvasSet, ','), 'mrt,mine,screen')
	T.assertEqual(g.setCanvas, set)
	T.assertEqual(calls.send, 12) -- aberration (3), verre brisé (3), flou, teinte, noir relevé, pli, tube, rémanence
	canvasSet = {}
	view.set(model(1))
	view.set({ exposure = 0, flash = 0 })
	game.mainFrameBuffer:draw()
	T.assertEqual(table.concat(canvasSet, ','), 'mrt,screen')
	view.stop()
	T.assertEqual(game.mainFrameBuffer.draw, original)
	T.assertEqual(layers, 0)
end)

T.run()
