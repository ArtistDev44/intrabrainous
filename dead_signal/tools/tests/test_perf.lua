-- Performances : rien n'est dessiné hors de l'écran, et la sonde note ses relevés.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G._T = function(_, fallback) return fallback end

local view_cull = require('scripts/view_cull')
local view = require('scripts/gasmask_view')
local perf = require('scripts/perf_probe')

T.test('sans caméra, tout est visible ; avec, la vue élargie de la marge', function()
	local x0, _, x1 = view_cull.rect(10, {})
	T.assertEqual(x0, -math.huge)
	T.assertEqual(x1, math.huge)
	local a, b, c, d = view_cull.rect(10, { getViewBox = function() return 100, 200, 640, 360 end })
	T.assertEqual(a .. ',' .. b .. ',' .. c .. ',' .. d, '90,190,750,570')
end)

T.test('masques et filtres : seuls ceux de l’écran sont tracés', function()
	local drawn = 0
	local g = setmetatable({ ellipse = function() drawn = drawn + 1 end },
		{ __index = function() return function() end end })
	_G.camera = { getViewBox = function() return 0, 0, 640, 360 end }
	view.drawGround(g, { time = 0, reduced = true, spots = { { x = 100, y = 100 }, { x = 3000, y = 100 } },
		filters = { { x = 2000, y = 2000 } } })
	_G.camera = nil
	T.assertEqual(drawn, 1) -- l'ombre du seul masque visible
end)

T.test('la sonde relève le jeu, le mod et ses parties toutes les 10 s', function()
	perf.reset()
	local now, lines = 0, {}
	local controller = { updateHorde = function() now = now + 0.002 end }
	perf.install(controller, function() return nil end, function() return now end,
		function(text) lines[#lines + 1] = text end)
	for _ = 1, 700 do
		now = now + 1 / 60
		perf.frame(function() now = now + 0.001 end, function() controller:updateHorde() end, 1 / 60)
	end
	T.assertTrue(lines[1] and lines[1]:find('maj jeu 1.0 ; mod 2.0', 1, true), lines[1])
	T.assertTrue(table.concat(lines, ' '):find('updateHorde 2.00', 1, true))
	for _, line in ipairs(perf.lines) do T.assertTrue(#line <= 160) end
	perf.reset()
end)

T.run()
