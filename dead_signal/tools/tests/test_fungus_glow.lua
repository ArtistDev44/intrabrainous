-- La lueur dans le noir (scripts/fungus_glow.lua) : placement, regard, masque noir.
--   luajit test_fungus_glow.lua   (depuis tools/tests)
package.path = package.path .. ';../../files/?.lua;./?.lua'
package.loaded['scripts/log'] = { write = function() end, noteError = function() end }
local glow = require('scripts/fungus_glow')
local darkness = require('scripts/darkness')
local config = require('scripts/config')

local passed, failed = 0, 0
local function test(name, run)
	local ok, err = pcall(run)
	if ok then passed = passed + 1 else failed = failed + 1 print('ÉCHEC ' .. name .. ' : ' .. tostring(err)) end
end

-- deux salles et une porte de trois cases dans la cloison
local function map(seed)
	local W, H = 90, 60
	local function wall(i, j) return i <= 1 or j <= 1 or i >= W or j >= H or (i == 45 and (j < 29 or j > 31)) end
	return { width = W, height = H, tile = 16, seed = seed, wall = wall, floor = function() return 'in' end }
end
local points = { { x = 5 * 16, y = 30 * 16 }, { x = 85 * 16, y = 30 * 16 } }

test('chaque dessin tient dans son cadre ; le halo reste sous le seuil du marquage', function()
	for v = 1, glow.VARIANTS do
		local core, halo = 0, 0
		glow.paint(v, function(x, y, _, a)
			assert(x >= 0 and y >= 0 and x < glow.SIZE and y < glow.SIZE)
			if a >= 0.3 * 255 then core = core + 1 else halo = halo + 1 assert(a < 64) end
		end)
		assert(core > 10 and halo > 50)
	end
end)

test('placement stable, rare, au pied d\'un mur, loin des objets', function()
	local m = map(4)
	m.avoid = { { x = 45 * 16, y = 28 * 16, r = 24 } }
	local list, again = glow.plan(m, points), glow.plan(m, points)
	assert(#list > 0 and #list <= 40 and #again == #list)
	for i, d in ipairs(list) do
		assert(d.x == again[i].x and d.y == again[i].y and d.design == again[i].design)
		assert(not m.wall(math.floor(d.gx / 16) + 1, math.floor(d.gy / 16) + 1), 'dans le mur')
		assert((d.x - 45 * 16) ^ 2 + (d.y - 28 * 16) ^ 2 >= 28 * 28, 'sur un objet')
		for j = i + 1, #list do
			assert((d.x - list[j].x) ^ 2 + (d.y - list[j].y) ^ 2 >= 300 ^ 2, 'trop serrées')
		end
	end
end)

test('la porte sur la route a sa lueur ; rien hors route et hors passage', function()
	local list = glow.plan(map(4), points)
	local door = false
	for _, d in ipairs(list) do
		assert(d.score >= 1)
		door = door or (d.score == 3 and math.abs(d.x - 44.5 * 16) <= 32 and math.abs(d.y - 29.5 * 16) <= 40)
	end
	assert(door, 'pas de repère à la porte')
	for _, d in ipairs(glow.plan(map(4), nil)) do assert(d.score == 1) end
end)

test('les repères des cartes du mod', function()
	for _, id in ipairs({ 'antidote', 'sourdine_1', 'sourdine_2', 'sourdine_3' }) do
		assert(#glow.waypoints(id, { x = 0, y = 0 }) > 3, id)
	end
	assert(glow.waypoints('inconnue', { x = 0, y = 0 }) == nil)
end)

test('le regard : dans le cône et devant le mur seulement', function()
	local state = { castX = 100, castY = 100, reach = {}, fanStep = 0.05, fanStart = -0.5,
		uniforms = { u_cone = { 0, 0.8 } }, options = { wallReveal = 18 } }
	for i = 1, 21 do state.reach[i] = 218 end
	local dark = { getState = function() return state end }
	assert(glow.seen(dark, 250, 100))
	assert(not glow.seen(dark, 310, 100), 'derrière le mur')
	assert(not glow.seen(dark, -50, 100), 'dans le dos')
end)

test('le masque noir reçoit les lueurs, puis les oublie', function()
	local dark = darkness.new({})
	dark:setGlow({ { 1, 2, 0.7 } })
	assert(#dark:getState().glow == 1)
	dark:setGlow({})
	assert(dark:getState().glow == nil)
	assert(darkness.SHADER_GLSL:find('u_glow', 1, true))
end)

test('coupé par la configuration', function()
	config.fungusGlow.enabled = false
	assert(glow.enabled() == false and glow.new():apply({}) == false)
	config.fungusGlow.enabled = true
end)

print(string.format('test_fungus_glow : %d réussis, %d échecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
