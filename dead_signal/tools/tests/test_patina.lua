-- DEAD SIGNAL — tout le décor sali en mode zombie (scripts/patina.lua), et détritus (decay).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local patina = require('scripts/patina')
local decay = require('scripts/decay')

T.test('chaque image de décor a une famille', function()
	local cases = {
		{ 'bs_objects', 'Car_1_var2', 'vehicle' }, { 'bs_objects', 'police_car_1', 'vehicle' },
		{ 'bs_objects', 'Door_wood_1', 'door' }, { 'bs_objects', 'sofa_3x_1', 'fabric' },
		{ 'bs_objects', 'locker_1', 'metal' }, { 'bs_objects', 'table_office_1', 'wood' },
		{ 'bs_objects', 'toilet', 'porcelain' }, { 'bs_objects', 'Monitor_flat_1', 'screen' },
		{ 'bs_objects', 'Tree_big', 'plant' }, { 'bs_objects', 'Statue', 'misc' },
		{ 'bs_objects', '9x19mm_box', 'pickup' }, { 'bs_objects', 'world_glock', 'pickup' },
		{ 'bs_objects', 'keycard_1', 'pickup' },
		{ 'bs_floors_walls', 'roof_1_side_1', 'roof' }, { 'bs_floors_walls', 'Wall_High_1111', 'wall' },
		{ 'bs_floors_walls', 'wood_1', 'floor' }, { 'bs_floors_walls', 'asphalt_1', 'road' },
		{ 'bs_floors_walls', 'water_1', 'water' }, { 'bs_floors_walls', 'grass_1', 'grass' },
		{ 'ds_world', 'ds_tank', 'metal' }, { 'bs_garage_doors', 'garage door_small_1', 'door' },
	}
	for _, c in ipairs(cases) do
		T.assertTrue(patina.family(c[1], c[2]) == c[3], c[2] .. ' : ' .. tostring(patina.family(c[1], c[2])))
	end
	T.assertTrue(patina.family('bs_effects', 'muzzleflash_rifle_1') == nil)
	T.assertTrue(patina.family('bs_floors_walls', 'dev_wall_0000') == nil)
end)

local function flat(w, h)
	local out = {}
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			out[#out + 1] = string.char(150, 150, 160, (x < 3 or y < 3) and 0 or 255)
		end
	end
	return table.concat(out)
end

local function changed(a, b)
	local n, total = 0, 0
	for i = 1, #a, 4 do
		T.assertTrue(a:byte(i + 3) == b:byte(i + 3), 'transparence changée')
		if a:byte(i + 3) > 0 then
			total = total + 1
			if math.abs(a:byte(i) - b:byte(i)) + math.abs(a:byte(i + 2) - b:byte(i + 2)) > 24 then n = n + 1 end
		end
	end
	return n / total
end

T.test('nettement sali, transparence intacte, stable, objets à ramasser épargnés', function()
	local bytes = flat(48, 32)
	local worn = patina.render('bs_objects', 'table_office_1', 48, 32, bytes)
	T.assertTrue(worn == patina.render('bs_objects', 'table_office_1', 48, 32, bytes))
	T.assertTrue(changed(bytes, worn) > 0.5, tostring(changed(bytes, worn)))
	local pickup = patina.render('bs_objects', 'aid_kit', 48, 32, bytes)
	T.assertTrue(changed(bytes, pickup) < 0.2, tostring(changed(bytes, pickup)))
	-- les images d'une animation gardent les mêmes marques
	T.assertTrue(patina.key('bs_garage_doors', 'garage door_small_3') == 'garage door_small')
end)

-- Jeu imité : deux planches (une du jeu, une du mod) et des ImageData en octets.
local function fakeGame()
	local function image(w, h, bytes)
		local data = { w = w, h = h, bytes = bytes or string.rep('\200\200\200\255', w * h) }
		function data:getWidth() return self.w end
		function data:getHeight() return self.h end
		function data:getString() return self.bytes end
		function data:paste(source, dx, dy, sx, sy, pw, ph)
			for row = 0, ph - 1 do
				local from = ((sy + row) * source.w + sx) * 4
				local to = ((dy + row) * self.w + dx) * 4
				self.bytes = self.bytes:sub(1, to) .. source.bytes:sub(from + 1, from + pw * 4)
					.. self.bytes:sub(to + pw * 4 + 1)
			end
		end
		return data
	end
	local uploads, reads = {}, {}
	local api = { image = { newImageData = function(a, b, c, d)
		if type(a) == 'string' then
			reads[#reads + 1] = a
			return image(64, 32)
		end
		return image(a, b, type(c) == 'string' and d == nil and c ~= 'rgba8' and c or d)
	end } }
	local function texture(name)
		return { replacePixels = function(_, data) uploads[#uploads + 1] = { name, data.bytes } end }
	end
	local objects, world = texture('objects'), texture('mod')
	local function quad(tex, x) return { texture = tex, x = x, y = 0, w = 32, h = 32, imgW = 64, imgH = 32 } end
	local quads = { toilet = quad(objects, 0), ['Car_1_var1'] = quad(objects, 32),
		ds_tank = quad(world, 0) }
	return { love = api, quads = quads, directory = 'mods/x' }, uploads, reads
end

T.test('planches usées puis rendues à l identique, calculées une seule fois', function()
	patina.reset()
	local deps, uploads, reads = fakeGame()
	local clean = string.rep('\200\200\200\255', 64 * 32)
	T.assertTrue(patina.apply(deps) == 2)
	T.assertTrue(#uploads == 2 and uploads[1][2] ~= clean and uploads[2][2] ~= clean)
	T.assertTrue(patina.apply(deps) == 0 and #uploads == 2)
	patina.restore()
	T.assertTrue(#uploads == 4 and uploads[3][2] == clean and uploads[4][2] == clean)
	local seen = #reads
	T.assertTrue(patina.apply(deps) == 2 and #reads == seen)
	patina.restore()
	patina.restore()
	T.assertTrue(#uploads == 8)
	patina.reset()
end)

T.test('détritus au pied des meubles et véhicules, hors des murs, rien près des objets à ramasser', function()
	local function wall(x) return x == 20 end
	local map = { width = 60, height = 60, tile = 16, seed = 5, wall = wall,
		floor = function() return 'in' end, props = {} }
	for i = 0, 8 do
		for j = 0, 8 do
			map.props[#map.props + 1] = { family = (i % 2 == 0) and 'wood' or 'vehicle',
				x = 60 + i * 96, y = 60 + j * 96, w = 48, h = 32 }
		end
	end
	local stains, debris = decay.litter(map)
	T.assertTrue(#stains > 20 and #debris > 20)
	for _, list in ipairs({ stains, debris }) do
		for _, d in ipairs(list) do T.assertFalse(wall(math.floor(d.x / 16) + 1), 'dans un mur') end
	end
	for _, d in ipairs(stains) do T.assertTrue(decay.FAMILIES[d.family], d.family) end
	map.props = { { family = 'pickup', x = 100, y = 100, w = 48, h = 32 } }
	local a, b = decay.litter(map)
	T.assertTrue(#a == 0 and #b == 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
