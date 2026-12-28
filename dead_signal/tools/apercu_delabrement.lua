-- Pont de tools/apercu_delabrement.py : le code du mod, tel qu'il tourne en jeu.
-- usage : luajit apercu_delabrement.lua patine|carte ENTREE SORTIE   (lancé depuis files/)
package.path = './?.lua;' .. package.path
local mode, input, output = arg[1], arg[2], arg[3]

if mode == 'patine' then
	local patina = require('scripts/patina')
	local list, source = io.open(input .. '.txt', 'r'), io.open(input .. '.raw', 'rb')
	local out = io.open(output, 'wb')
	local spent, count = 0, 0
	for line in list:lines() do
		local sheet, name, w, h = line:match('^([^\t]+)\t([^\t]+)\t(%d+)\t(%d+)$')
		w, h = tonumber(w), tonumber(h)
		local bytes = source:read(w * h * 4)
		local start = os.clock()
		local worn = patina.render(sheet, name, w, h, bytes)
		spent = spent + os.clock() - start
		if worn then count = count + 1 end
		out:write(worn or bytes)
	end
	out:close()
	io.write(string.format('%d %.3f\n', count, spent))
else
	local decay = require('scripts/decay')
	local file = io.open(input, 'r')
	local width, height, seed = file:read('*n', '*n', '*n')
	file:read('*l')
	local floor, wall = file:read('*l'), file:read('*l')
	local kinds = { o = 'out', i = 'in' }
	local map = { width = width, height = height, seed = seed, tile = 16, props = {},
		floor = function(x, y) return kinds[floor:sub((y - 1) * width + x, (y - 1) * width + x)] end,
		wall = function(x, y) return wall:sub((y - 1) * width + x, (y - 1) * width + x) == '1' end }
	local patina = require('scripts/patina')
	for line in file:lines() do
		local class, name, x, y, w, h = line:match('^([^\t]+)\t([^\t]*)\t([%d.-]+)\t([%d.-]+)\t(%d+)\t(%d+)$')
		local family = class == 'door' and 'door' or patina.family('bs_objects', name)
		if family then
			map.props[#map.props + 1] = { family = family, x = tonumber(x), y = tonumber(y),
				w = tonumber(w), h = tonumber(h) }
		end
	end
	local start = os.clock()
	local ground, walls = decay.plan(map)
	local stains, debris = decay.litter(map)
	local spent = os.clock() - start
	local out = io.open(output, 'w')
	local function write(layer, d, name)
		out:write(string.format('%d\t%s\t%.2f\t%.2f\t%.4f\t%.3f\n', layer, name, d.x, d.y, d.angle, d.alpha or 1))
	end
	local function ours(layer, list)
		for _, d in ipairs(list) do
			d.alpha = d.alpha * (decay.ALPHA[d.family] or 1)
			write(layer, d, 'ds_' .. d.family .. '_' .. d.variant)
		end
	end
	ours(1, ground)
	ours(1, stains)
	for _, d in ipairs(debris) do write(2, d, d.quad) end
	ours(3, walls)
	out:close()
	io.write(string.format('%d %d %d %.3f\n', #ground + #stains, #walls, #debris, spent))
end
