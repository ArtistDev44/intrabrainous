-- Verifie que le popup GAME_OVER ne se ferme que sur un restart accepte.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local hud = require('scripts/hud')

_G.print = function() end
_G._T = function(key, fallback) return fallback end

local STATS = {
	waves = 2,
	score = 300,
	timeText = '1:00',
	kills = { normal = 2, sprinter = 1, tank = 0 },
	seed = 42,
}

local function mockPopup()
	local popup = { killCalls = 0, callback = nil }
	function popup:setAnimated() end
	function popup:setAlphaTarget() end
	function popup:bringUp() end
	function popup:center() end
	function popup:addButton(font, text, callback)
		self.callback = callback
	end
	function popup:kill()
		self.killCalls = self.killCalls + 1
	end
	_G.game = {
		createPopup = function()
			return popup
		end,
	}
	_G.frameController = { push = function() end }
	return popup
end

T.test('gameOver : total puis noms des seuls types tués', function()
	T.assertEqual(hud.killsText(STATS.kills), 'Éliminations : 3\nNormaux 2, Sprinters 1')
	T.assertEqual(hud.killsText({}), 'Éliminations : 0')
	T.assertTrue(hud.statsText(STATS):find('Sprinters 1\nGraine du run : 42', 1, true) ~= nil)
	T.assertTrue(hud.statsText({}):find('Éliminations : 0', 1, true) ~= nil)
end)

T.test('gameOver : restart refuse laisse le popup et les stats ouverts', function()
	local popup = mockPopup()
	T.assertTrue(hud.gameOver(STATS, function() return false end))
	T.assertTrue(popup.callback ~= nil)
	popup.callback()
	T.assertEqual(popup.killCalls, 0)
end)

T.test('gameOver : restart accepte ferme le popup une fois', function()
	local popup = mockPopup()
	T.assertTrue(hud.gameOver(STATS, function() return true end))
	popup.callback()
	T.assertEqual(popup.killCalls, 1)
end)

T.test('gameOver : erreur du callback ne ferme pas le popup', function()
	local popup = mockPopup()
	T.assertTrue(hud.gameOver(STATS, function() error('mock restart failed') end))
	popup.callback()
	T.assertEqual(popup.killCalls, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
