-- Champignons : la matière commune (scripts/fungus_kit.lua) et le décor (scripts/fungus.lua).
--   luajit test_fungus.lua   (depuis tools/tests)
package.path = package.path .. ';../../files/?.lua;./?.lua'
package.loaded['scripts/log'] = { write = function() end }
local kit = require('scripts/fungus_kit')
local fungus = require('scripts/fungus')
local config = require('scripts/config')

local passed, failed = 0, 0
local function test(name, run)
	local ok, err = pcall(run)
	if ok then passed = passed + 1 else failed = failed + 1 print('ÉCHEC ' .. name .. ' : ' .. tostring(err)) end
end

local function room(seed)
	local W, H = 40, 30
	local function wall(x, y) return x == 1 or y == 1 or x == W or y == H or (x == 20 and y > 10) end
	return { width = W, height = H, tile = 16, seed = seed, wall = wall,
		floor = function() return 'in' end }
end

test('trois palettes chaudes, chacune complète et en volume', function()
	assert(kit.VARIANTS == 3 and #kit.PALETTES == kit.VARIANTS)
	local function lum(c) return 0.3 * c[1] + 0.59 * c[2] + 0.11 * c[3] end
	for tint = 1, kit.VARIANTS do
		for key in pairs(kit.PALETTE) do assert(kit.color(key, tint), key .. ' ' .. tint) end
		assert(lum(kit.color('shadow', tint)) < lum(kit.color('rim', tint)))
		assert(lum(kit.color('rim', tint)) < lum(kit.color('cap', tint)))
		assert(lum(kit.color('cap', tint)) < lum(kit.color('pale', tint)))
	end
end)

test('chaque image tient dans son cadre et dans la planche', function()
	local w, h = fungus.sheetSize()
	for family, size in pairs(fungus.FAMILIES) do
		for design = 1, size[1] do
			local n = 0
			fungus.paint(family, design, function(x, y)
				assert(x >= 0 and y >= 0 and x < size[2] and y < size[3], family)
				n = n + 1
			end)
			assert(n > 10, family .. ' vide')
			for tint = 1, kit.VARIANTS do
				local x, y, rw, rh = fungus.rect(family, design, tint)
				assert(x + rw <= w and y + rh <= h, 'hors planche')
			end
		end
	end
end)

test('placement stable, et toujours contre un mur', function()
	local map = room(3)
	local ground, walls = fungus.plan(map, 1)
	local again = fungus.plan(map, 1)
	assert(#ground > 10 and #walls > 0 and #again == #ground)
	for i, d in ipairs(ground) do
		assert(d.x == again[i].x and d.design == again[i].design and d.tint == again[i].tint)
		local x, y = math.floor(d.x / 16) + 1, math.floor(d.y / 16) + 1
		local near = false
		for dx = -1, 1 do
			for dy = -1, 1 do near = near or map.wall(x + dx, y + dy) end
		end
		assert(near, 'colonie loin de tout mur, sur le chemin')
	end
	for _, d in ipairs(walls) do
		assert(map.wall(math.floor(d.x / 16) + 1, math.floor(d.y / 16) + 1), 'tranche hors du mur')
	end
end)

test('plafond respecté, et décor coupé par le réglage', function()
	local ground, walls = fungus.plan(room(3), 2, 5)
	assert(#ground <= 5 and #walls <= 5)
	local decor = config.fungus.decor
	config.fungus.decor = false
	assert(fungus.new():apply({}) == false)
	config.fungus.decor = decor
end)

-- --- grandes colonies et morts au mur -----------------------------------------

local art = require('scripts/fungus_art')
local walls = require('scripts/fungus_walls')

local function hall(seed)
	local W, H = 120, 90
	-- enceinte et une cloison percée d'une porte
	local function wall(x, y) return x == 1 or y == 1 or x == W or y == H or (x == 60 and (y < 44 or y > 46)) end
	return { width = W, height = H, tile = 16, seed = seed, wall = wall,
		floor = function() return 'in' end, spawn = { x = 40, y = 40 },
		avoid = { { x = 59.5 * 16, y = 44.5 * 16, r = 24, hard = true }, { x = 30 * 16, y = 24, r = 24, hard = true } } }
end

test('chaque grande image tient dans son cadre, chaque mort a sa place dans la planche', function()
	local rects, w, h = walls.layout()
	for family, size in pairs(art.FAMILIES) do
		for design = 1, size[3] do
			local tint, n = family == 'body' and art.BODIES[design][3] or 1, 0
			art.paint(family, design, tint, function(x, y)
				assert(x >= 0 and y >= 0 and x < size[1] and y < size[2], family)
				n = n + 1
			end)
			assert(n > 150, family .. ' ' .. design .. ' vide')
			local r = rects[family][design][tint]
			assert(r[1] + r[3] <= w and r[2] + r[4] <= h, 'hors planche')
		end
	end
	assert(#art.BODIES == art.FAMILIES.body[3])
	local classes, poses = {}, {}
	for _, b in ipairs(art.BODIES) do classes[b[1]], poses[b[2]] = true, true end
	local nc, np = 0, 0
	for _ in pairs(classes) do nc = nc + 1 end
	for _ in pairs(poses) do np = np + 1 end
	assert(nc >= 6 and np >= 6)
end)

test('placement stable, contre un mur, loin des portes, et morts variés', function()
	local map = hall(5)
	local list, again = walls.plan(map, {}), walls.plan(map, {})
	assert(#list > 20 and #list == #again)
	local designs, dead = {}, 0
	for i, d in ipairs(list) do
		assert(d.x == again[i].x and d.y == again[i].y and d.design == again[i].design)
		local x, y = math.floor(d.x / 16), math.floor(d.y / 16)
		local near = false
		for dx = -1, 1 do
			for dy = -1, 1 do near = near or map.wall(x + dx + 1, y + dy + 1) or map.wall(x + dx, y + dy) end
		end
		assert(near, 'colonie loin de tout mur')
		for _, p in ipairs(map.avoid) do
			assert((d.x - p.x) ^ 2 + (d.y - p.y) ^ 2 > 24 * 24, 'sur une porte ou un objet')
		end
		if d.family == 'body' then dead, designs[d.design] = dead + 1, true end
	end
	local kinds = 0
	for _ in pairs(designs) do kinds = kinds + 1 end
	assert(dead >= 4 and kinds >= 4, dead .. ' morts, ' .. kinds .. ' dessins')
end)

test('couloir étroit : ni grande colonie ni mort', function()
	local map = { width = 80, height = 4, tile = 16, seed = 1, floor = function() return 'in' end,
		wall = function(_, y) return y == 1 or y == 4 end }
	assert(#walls.plan(map, {}) == 0)
end)

test('réglages : sans morts, et densité nulle', function()
	for _, d in ipairs(walls.plan(hall(5), { bodies = false })) do assert(d.family ~= 'body') end
	assert(#walls.plan(hall(5), { density = 0 }) == 0)
end)

test('fenêtres, murets et buissons ne portent rien', function()
	assert(walls.isTall({ name = 'concrete', virtualHeight = 500 }))
	assert(not walls.isTall({ name = 'wall_low', virtualHeight = 85 }))
	assert(not walls.isTall({ name = 'window_tall', virtualHeight = 500 }))
	assert(not walls.isTall({ name = 'bush_1', virtualHeight = 300 }))
	assert(not walls.isTall(nil))
end)

test('hors écran, rien n\'est dessiné', function()
	local draws = 0
	local g = { getShader = function() end, setShader = function() end, setColor = function() end,
		rectangle = function() end, draw = function() draws = draws + 1 end,
		newImage = function() return { setFilter = function() end } end, newQuad = function() return {} end,
		newSpriteBatch = function() return { add = function() end } end }
	local camera = { getViewBox = function() return 100000, 100000, 640, 360 end }
	local layers = walls.bake(walls.plan(hall(5), {}), { camera = camera, time = function() return 0 end,
		love = { graphics = g, image = { newImageData = function() return { setPixel = function() end } end } } })
	for _, layer in ipairs(layers) do layer.object.draw() end
	assert(draws == 0)
	camera.getViewBox = function() return 0, 0, 640, 360 end
	for _, layer in ipairs(layers) do layer.object.draw() end
	assert(draws > 0)
end)

test('setPixel reçoit du 0-1 : le jeu ne convertit que setColor (sinon tout sort blanc)', function()
	local written = 0
	local data = { setPixel = function(_, _, _, r, g, b, a)
		assert(r <= 1 and g <= 1 and b <= 1 and a <= 1, 'couleur en 0-255')
		written = written + 1
	end }
	local love = { graphics = { newImage = function() return { setFilter = function() end } end },
		image = { newImageData = function() return data end } }
	require('scripts/fungus_kit').cloud(love, 32, 1, 0.3)
	local g = love.graphics
	g.newQuad = function() return {} end
	g.newSpriteBatch = function() return { add = function() end } end
	package.loaded['scripts/fungus_walls'] = nil -- planche neuve (elle est gardée en mémoire)
	require('scripts/fungus_walls').bake({}, { love = love })
	assert(written > 1000, written)
end)

print(string.format('%d réussis, %d échecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
