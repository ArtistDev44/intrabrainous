-- DEAD SIGNAL — lumières d'ambiance par zone (scripts/zone_mood.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local zone_mood = require('scripts/zone_mood')
local config = require('scripts/config')
-- coupées par défaut (illisibles en jeu), toujours testées
config.zoneMood.red.enabled, config.zoneMood.beams.enabled = true, true

-- Faux moteur : retient les modes de mélange et ce qui est posé dans priorityRenderer.
local function engine()
	local seen = { blends = {}, objects = {}, draws = 0, batchColorOff = false }
	local g = setmetatable({
		getShader = function() end,
		setBlendMode = function(mode) seen.blends[mode] = true end,
		draw = function() seen.draws = seen.draws + 1 end,
		newImage = function() return { setFilter = function() end, release = function() end } end,
		newSpriteBatch = function()
			return { clear = function() end, add = function() end, release = function() end,
				setColor = function(_, r) if not r then seen.batchColorOff = true end end }
		end,
	}, { __index = function() return function() end end })
	local renderer = {}
	function renderer:add(object, depth) seen.objects[object] = depth end
	function renderer:remove(object) seen.objects[object] = nil end
	local map = { width = 80, height = 60, tile = 16, seed = 7,
		floor = function() return 'out' end, wall = function() return false end }
	local mood = zone_mood.new({
		love = { graphics = g, image = { newImageData = function() return { setPixel = function() end } end } },
		priorityRenderer = renderer, game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000 },
		readWorld = function() return map end, floors = {},
		camera = { getViewBox = function() return 0, 0, 640, 360 end },
		cutscene = { state = { getCutscene = function() end } },
		getPlayer = function() return { x = 320, y = 180 } end,
	})
	return mood, seen
end

local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

local function crowd(n, x, y)
	local out = {}
	for i = 1, n do out[i] = { actor = { x = x + i * 10, y = y } } end
	return out
end

T.test('attroupements : seuil, centre et nombre maximal', function()
	local points = {}
	for i = 1, 5 do points[#points + 1] = { x = 100 + i, y = 100 } end
	for i = 1, 3 do points[#points + 1] = { x = 900 + i, y = 100 } end
	local found = zone_mood.clusters(points, 130, 4, 3)
	T.assertTrue(#found == 1 and found[1].count == 5)
	T.assertTrue(math.abs(found[1].x - 103) < 0.01)
	T.assertTrue(#zone_mood.clusters(points, 130, 3, 1) == 1)
end)

T.test('faisceaux : toujours aux mêmes endroits, jamais dans un mur', function()
	local cfg = config.zoneMood.beams
	local map = { width = 200, height = 200, tile = 16, seed = 7,
		floor = function() return 'out' end, wall = function() return false end }
	local total = 0
	for cx = 0, 9 do
		local a, b = zone_mood.beamAt(map, cfg, cx, 2), zone_mood.beamAt(map, cfg, cx, 2)
		T.assertTrue((a == nil) == (b == nil))
		if a then total = total + 1 T.assertTrue(a.x == b.x and a.y == b.y) end
	end
	T.assertTrue(total > 0 and total < 10)
	map.wall = function() return true end
	T.assertTrue(zone_mood.beamAt(map, cfg, 0, 0) == nil)
end)

T.test('mode zombie : posé sous le noir, ne fait qu’éclaircir, retiré ensuite', function()
	local mood, seen = engine()
	local owner = { features = { zombie = true }, currentWorldObj = {}, zombies = crowd(6, 300, 200) }
	for _ = 1, 90 do mood:update(owner, 1 / 30) end
	T.assertTrue(count(seen.objects) == 1)
	for _, depth in pairs(seen.objects) do T.assertTrue(depth > 1000000 and depth < 1000005.5) end
	T.assertTrue(#mood:getState().zones == 1 and mood:getState().zones[1].level == 1)
	T.assertTrue(mood:draw() and seen.draws > 0)
	T.assertTrue(seen.blends.screen and seen.blends.add and not seen.blends.multiply)
	T.assertTrue(not seen.batchColorOff, 'spores sans leurs couleurs')
	owner.features.zombie = false
	mood:update(owner, 1 / 30)
	T.assertTrue(count(seen.objects) == 0 and mood:getState().world == nil)
end)

T.test('lueur gardée puis éteinte quand l’attroupement disparaît', function()
	local mood = engine()
	local owner = { features = { zombie = true }, currentWorldObj = {}, zombies = crowd(6, 300, 200) }
	for _ = 1, 90 do mood:update(owner, 1 / 30) end
	owner.zombies = {}
	for _ = 1, 60 do mood:update(owner, 0.1) end
	T.assertTrue(#mood:getState().zones == 1)
	for _ = 1, 80 do mood:update(owner, 0.1) end
	T.assertTrue(#mood:getState().zones == 0)
end)

T.test('désactivé, ou hors mode zombie : rien', function()
	local mood, seen = engine()
	local saved = config.zoneMood.enabled
	config.zoneMood.enabled = false
	mood:update({ features = { zombie = true }, currentWorldObj = {}, zombies = {} }, 0.1)
	config.zoneMood.enabled = saved
	mood:update({ features = {}, currentWorldObj = {}, zombies = {} }, 0.1)
	T.assertTrue(count(seen.objects) == 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
