-- Allures par type (scripts/zombie_gaits.lua).   luajit test_zombie_gaits.lua   (depuis tools/tests)
package.path = package.path .. ';../../files/?.lua;./?.lua'
local gaits = require('scripts/zombie_gaits')
local painter = require('scripts/zombie_painter')

local function flat(p)
	return p and table.concat({ p.left[1], p.left[2], p.right[1], p.right[2], p.du, p.dv, p.body[1], p.body[2] }, ',')
end

assert(gaits.nameOf('ds_zombie_tank_f2') == 'tank' and gaits.nameOf('ds_zombie_boss_ecorche') == 'boss_ecorche')
assert(gaits.pose('normal', 'pose_gait', 1, 5.5) == nil, 'le classique garde les images du peintre')
assert(gaits.pose('tank', 'pose_tell', 1, 5.5) == nil, 'les annonces des spéciaux sont inchangées')

local types = { 'soldier', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }
for _, name in ipairs(painter.BOSSES) do types[#types + 1] = name end
local seen = {}
for _, name in ipairs(types) do
	assert(gaits.MOTION[name], 'cadence absente : ' .. name)
	local all = {}
	for group, count in pairs({ pose_gait = 24, pose_idle = 6, pose_wind = 5, pose_hit = 3 }) do
		for i = 1, count do
			local p = gaits.pose(name, group, i, 5.5)
			assert(p and p.left[2] and p.right[2] and p.body[2], name .. ' ' .. group .. ' ' .. i)
		end
	end
	for i = 1, 8 do all[#all + 1] = flat(gaits.pose(name, 'pose_gait', i, 5.5)) end
	for i = 1, 5 do all[#all + 1] = flat(gaits.pose(name, 'pose_wind', i, 5.5)) end
	local key = table.concat(all, ';')
	assert(not seen[key], name .. ' bouge comme ' .. tostring(seen[key]))
	seen[key] = name
end
print('1 réussis, 0 échecs')
