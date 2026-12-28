-- Colonne d'armes (scripts/weapon_column.lua). Le faux HUD reprend le moteur : _SH lit
-- scaling._bsHudScale à chaque appel, les cases s'empilent au-dessus de hudFrame avec _SH(4)
-- d'écart et la marge getPromptOffset (hud_weapon_selection.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
package.loaded['scripts/log'] = { write = function() end }
local column = require('scripts/weapon_column')

local function install(scale, height)
	scaling = { _bsHudScale = scale }
	function _SH(v) return scaling._bsHudScale * v end
	function getScreenHeight() return height end
	local bottom = height - _SH(147) -- panneau de santé de la capture : 815 sur 1080
	playerActor = {}
	function playerActor:createWeaponSelection()
		self.weaponSelectionElements = {}
		for i = 1, #self.weapons do
			local element = { h = _SH(54) }
			function element:updateSprites() self.drawn = _SH(54) end
			function element:getPromptOffset() return _SH(2) end
			self.weaponSelectionElements[i] = element
		end
		self:updateWeaponSelection(true)
	end
	function playerActor:updateWeaponSelection(visualOnly)
		if visualOnly then return end
		local y = bottom
		for i = #self.weaponSelectionElements, 1, -1 do
			local element = self.weaponSelectionElements[i]
			y = y - _SH(4) - element.h
			element.y = y
			y = y - element:getPromptOffset()
		end
	end
	return bottom
end

local function column_of(count)
	local bottom = scaling._bsHudScale
	local player = setmetatable({ weapons = {} }, { __index = playerActor })
	for i = 1, count do player.weapons[i] = i end
	local frame = getScreenHeight() - bottom * 147
	player.hudFrame = { getPos = function() return 0, frame end }
	player:createWeaponSelection()
	player:updateWeaponSelection()
	return player.weaponSelectionElements
end

for _, screen in ipairs({ { 0.9, 540 }, { 1.2, 720 }, { 1.8, 1080 }, { 2.4, 1440 }, { 3.6, 2160 } }) do
	local scale, height = screen[1], screen[2]
	T.test(height .. 'p : 7 à 11 cases tiennent sous la marge, 6 ne changent pas', function()
		install(scale, height)
		T.assertTrue(column.install())
		local six = column_of(6)
		T.assertNear(six[1].h, scale * 54, 1e-6)
		for count = 7, 11 do
			local elements = column_of(count)
			local banner = column.BANNER * elements[1].h / 54
			T.assertTrue(elements[1].y - banner >= height * column.MARGIN - 1e-6, count .. ' cases')
			elements[1]:updateSprites()
			T.assertNear(elements[1].drawn, elements[1].h, 1e-6, 'images à la même échelle')
		end
		T.assertNear(scaling._bsHudScale, scale, 1e-9, 'échelle rendue')
	end)
end

T.test('une erreur du jeu rend l’échelle', function()
	install(1.8, 1080)
	T.assertFalse(pcall(column.scaled, 0.5, function() error('refus') end))
	T.assertNear(scaling._bsHudScale, 1.8, 1e-9)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
