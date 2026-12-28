-- DEAD SIGNAL — l'avant-poste au centre des cartes qui n'ont pas été faites pour lui (scripts/base_site.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
love = { timer = { getTime = function() return 0 end },
	graphics = { getWidth = function() return 1920 end, getHeight = function() return 1080 end } }
local base = require('scripts/base')
local base_site = require('scripts/base_site')

--- Une carte de `size` px de côté ; walls : rectangles { x0, y0, x1, y1 } pleins.
local function world(size, walls)
	return function(x, y)
		if x < 0 or y < 0 or x >= size or y >= size then return false end
		for _, w in ipairs(walls or {}) do
			if x >= w[1] and y >= w[2] and x < w[3] and y < w[4] then return false end
		end
		return true
	end
end

local function points(size, walkable)
	local list = {}
	for x = 24, size - 24, 16 do
		for y = 24, size - 24, 16 do
			if walkable(x, y) then list[#list + 1] = { x = x, y = y } end
		end
	end
	return list
end

local function stations()
	local list = {}
	for _, s in ipairs(base.STATIONS) do list[#list + 1] = { s[2], s[3] } end
	return list
end

local function choose(size, walls)
	local walkable = base_site.cache(world(size, walls))
	local x, y, fit = base_site.choose(points(size, walkable), walkable, stations(), base.PADS)
	return x, y, fit, walkable
end

T.test('carte vide : la base au centre', function()
	local x, y = choose(1600)
	T.assertTrue(math.abs(x - 800) <= 32 and math.abs(y - 800) <= 32, x .. ',' .. y)
end)

T.test('un bloc plein au centre : juste à côté, émetteur et postes libres', function()
	local x, y, fit, walkable = choose(1600, { { 736, 736, 864, 864 } })
	T.assertTrue(walkable(x, y))
	T.assertTrue(math.abs(x - 800) <= 200 and math.abs(y - 800) <= 200, x .. ',' .. y)
	for _, s in ipairs(base.new(x, y, walkable, fit).stations) do
		T.assertTrue(walkable(s.x, s.y), s.kind .. ' dans un mur')
	end
end)

T.test('au centre d une pièce ouverte : la base est dedans', function()
	-- Quatre murs de 16 px à 320 px du centre, une porte de 96 px par côté.
	local walls = {}
	for _, at in ipairs({ 640, 1264 }) do
		walls[#walls + 1] = { 640, at, 912, at + 16 }
		walls[#walls + 1] = { 1008, at, 1280, at + 16 }
		walls[#walls + 1] = { at, 640, at + 16, 912 }
		walls[#walls + 1] = { at, 1008, at + 16, 1280 }
	end
	local x, y = choose(1920, walls)
	T.assertTrue(x > 656 and x < 1264 and y > 656 and y < 1264, x .. ',' .. y)
end)

T.test('un tronçon qui enfermerait un bout de carte devient une porte', function()
	-- Couloir horizontal : la barricade ouest le couperait entièrement.
	local walkable = base_site.cache(world(1600, { { 0, 0, 1600, 544 }, { 0, 1056, 1600, 1600 } }))
	local fit = base_site.fit(800, 800, walkable)
	local b = base.new(800, 800, walkable, fit)
	for _, side in ipairs({ 'w', 'e' }) do
		local door = false
		for _, s in ipairs(b.segments) do door = door or s.side == side and s.door end
		T.assertTrue(door, 'pas de porte côté ' .. side)
	end
end)

T.test('nulle part où tenir : rien, la base reste au départ', function()
	T.assertTrue(choose(160) == nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
