-- DEAD SIGNAL — cartes à l'abandon (scripts/decay.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local decay = require('scripts/decay')

-- Noms et matières relevés dans floors.registered du jeu.
T.test('nature des sols', function()
	T.assertTrue(decay.kind('road asphalt') == 'out')
	T.assertTrue(decay.kind('sidewalk3 tile') == 'out')
	T.assertTrue(decay.kind('roof_1 tile') == 'out')
	T.assertTrue(decay.kind('carpet1 carpet') == 'in')
	T.assertTrue(decay.kind('wood_hor wood') == 'in')
	T.assertTrue(decay.kind('road asphalt', true) == 'in')
	T.assertTrue(decay.kind('no_tile tile') == nil)
	T.assertTrue(decay.kind('water_anim asphalt') == nil)
	T.assertTrue(decay.kind(nil) == nil)
end)

-- Carte témoin : dehors, avec un bâtiment de 20x20 cases (murs au bord) au milieu.
local function sample()
	local function border(x, y)
		return x >= 20 and x <= 41 and y >= 20 and y <= 41 and (x == 20 or x == 41 or y == 20 or y == 41)
	end
	return { width = 60, height = 60, tile = 16, seed = decay.seed('temoin'), wall = border,
		floor = function(x, y)
			if x == 1 then return nil end
			return x > 20 and x < 41 and y > 20 and y < 41 and 'in' or 'out'
		end }
end

local PLANTS = { tuft = true, weeds = true, ivy = true, root = true, moss = true, leaf = true }
local DAMP = { mould = true, damp = true, peel = true }

T.test('végétation dehors, moisissure dedans, rien sur le vide ni les murs', function()
	local map = sample()
	local ground, walls = decay.plan(map)
	local seen = {}
	for _, d in ipairs(ground) do
		local x, y = math.floor(d.x / 16) + 1, math.floor(d.y / 16) + 1
		local inside = d.x > 20 * 16 and d.x < 40 * 16 and d.y > 20 * 16 and d.y < 40 * 16
		if PLANTS[d.family] then T.assertFalse(inside, d.family) end
		if DAMP[d.family] then T.assertTrue(inside, d.family) end
		T.assertTrue(x > 1 and y >= 1 and x <= 60 and y <= 60, 'hors carte')
		T.assertFalse(map.wall(x, y), 'sur un mur')
		T.assertTrue(d.variant >= 1 and d.variant <= decay.FAMILIES[d.family][1])
		seen[d.family] = true
	end
	for _, family in ipairs({ 'tuft', 'ivy', 'moss', 'mould', 'peel', 'crack', 'grime' }) do
		T.assertTrue(seen[family], family)
	end
	T.assertTrue(#walls > 10)
	for _, d in ipairs(walls) do
		T.assertTrue(map.wall(math.floor(d.x / 16) + 1, math.floor(d.y / 16) + 1))
	end
	-- Lisibilité : bien moins d'un décalque par case.
	T.assertTrue(#ground < 60 * 60 * 0.4, tostring(#ground))
end)

T.test('placement stable, différent d une carte à l autre', function()
	local function sign(map)
		local out = {}
		for _, d in ipairs((decay.plan(map))) do out[#out + 1] = d.family .. d.variant .. ':' .. d.x .. ',' .. d.y end
		return table.concat(out, ';')
	end
	T.assertTrue(sign(sample()) == sign(sample()))
	local other = sample()
	other.seed = decay.seed('autre')
	T.assertTrue(sign(sample()) ~= sign(other))
end)

-- Monde imité : grille 30x30, avec une case de bordure comme le jeu.
local function fakeGame()
	local tiles = {}
	for i = 0, 2000 do tiles[i] = { id = 1, wallID = 0, roofObstructed = false } end
	for x = 1, 30 do tiles[31 * 10 + x].wallID = 3 end
	local grid = { tiles = tiles }
	function grid:getSize() return 30, 30 end
	function grid:getTileSize() return 16, 16 end
	function grid:getTileIndex(x, y) return (y - 1) * 31 + x end
	local world = { getFloorTileGrid = function() return grid end, getMapID = function() return 'essai' end }
	local renderer = { activeRenderMap = {}, order = {} }
	function renderer:add(object, priority) self.activeRenderMap[object] = priority end
	function renderer:remove(object) self.activeRenderMap[object] = nil end
	local batches = {}
	local graphics = { getShader = function() end, setShader = function() end, setColor = function() end,
		draw = function() end,
		newSpriteBatch = function()
			local batch = { n = 0 }
			batch.alphas = {}
			function batch:setColor(r, g, b, a)
				T.assertTrue(r == 1 and g == 1 and b == 1 and a > 0 and a <= 1, 'couleur de lot en 0-1')
				self.alphas[#self.alphas + 1] = a
			end
			function batch:add() self.n = self.n + 1 end
			batches[#batches + 1] = batch
			return batch
		end }
	local quads = setmetatable({}, { __index = function() return { texture = 'planche', quad = 'q' } end })
	return world, renderer, batches, { love = { graphics = graphics }, priorityRenderer = renderer,
		quadLoader = { allQuads = quads },
		floors = { registeredByID = { { name = 'road', surfaceType = 'asphalt' } } } }
end

local function count(map) local n = 0 for _ in pairs(map) do n = n + 1 end return n end

T.test('cuit une fois, se repose après un vidage, se retire proprement', function()
	local world, renderer, batches, deps = fakeGame()
	local d = decay.new(deps)
	T.assertTrue(d:apply(world))
	T.assertTrue(d:apply(world))
	T.assertTrue(#batches == 2 and batches[1].n > 0 and batches[2].n > 0)
	T.assertTrue(count(renderer.activeRenderMap) == 2)
	for object, priority in pairs(renderer.activeRenderMap) do
		T.assertTrue(priority == decay.FLOOR_PRIORITY or priority == decay.WALL_PRIORITY)
		object.draw()
	end
	-- les flaques et taches restent translucides : une opacité par décalque posé
	for _, batch in ipairs(batches) do T.assertEqual(#batch.alphas, batch.n) end
	T.assertTrue(math.min(unpack(batches[1].alphas)) < 1)
	renderer.activeRenderMap = {}
	d:apply(world)
	T.assertTrue(count(renderer.activeRenderMap) == 2 and #batches == 2)
	d:restore()
	T.assertTrue(count(renderer.activeRenderMap) == 0)
end)

T.test('planche absente : rien n est posé, pas de nouvel essai', function()
	local world, renderer, batches, deps = fakeGame()
	deps.quadLoader = { allQuads = {} }
	local d = decay.new(deps)
	T.assertFalse(d:apply(world))
	T.assertFalse(d:apply(world))
	T.assertTrue(#batches == 0 and count(renderer.activeRenderMap) == 0)
end)

T.test('la planche livrée porte chaque variante à la taille attendue', function()
	local found = {}
	for line in io.lines('../../files/textures/world/ds_decay.txt') do
		local name, w, h = line:match('^(%S+) = %d+ %d+ (%d+) (%d+)')
		found[name] = w .. 'x' .. h
	end
	for family, info in pairs(decay.FAMILIES) do
		for i = 1, info[1] do
			T.assertTrue(found['ds_' .. family .. '_' .. i] == info[2] .. 'x' .. info[3], family .. i)
		end
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
