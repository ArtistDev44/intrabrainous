-- Affichage du guidage : contours d'une zone, touche de la carte, dessin sans erreur.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end

local calls, now, scene, handler, layer = {}, 100, nil, nil, nil
local function nop() end
local graphics = setmetatable({ getWidth = function() return 1920 end, getHeight = function() return 1080 end,
	newImage = function() return { setFilter = nop } end,
	print = function(text) calls[#calls + 1] = tostring(text) end }, { __index = function() return nop end })
_G.love = { timer = { getTime = function() return now end }, graphics = graphics,
	image = { newImageData = function() return { setPixel = nop } end } }
_G.fonts = { get = function() return { getWidth = function(_, s) return #s * 8 end, getHeight = function() return 18 end } end }
_G.game = {}
_G.cutscene = { state = { getCutscene = function() return scene end } }
_G.translation = { defaultTexts = {}, addBulk = nop }
_G.keyBinding = { assignedKeys = { m = 'melee' } }
_G.inputService = { addHandler = function(_, h) handler = h end, removeHandler = function() handler = nil end }
_G.layerRenderer = { addLayer = function(_, l) layer = l end }

local guide = require('scripts/guide')
local hud = require('scripts/guide_hud')

local function room()
	local rows = {}
	for y = 0, 15 do rows[y + 1] = (y == 0 or y == 15) and '0000' or (y == 8 and '79fe' or '7ffe') end
	return { w = 16, h = 16, cell = 8, rows = rows, doors = {}, stages = {} }
end

local function printed(text)
	for _, s in ipairs(calls) do if s:find(text, 1, true) then return true end end
	return false
end

T.test('contours : la zone reliée, ses bords, les petits obstacles effacés', function()
	local g = guide.new(room())
	local zone = hud.outline(g, g:freeCell(20, 20))
	local m = hud.MARGIN
	local function at(x, y) return zone.pix[(y + m - 1) * zone.w + x + m - 1] end
	T.assertEqual(at(1, 1), 2, 'bord')
	T.assertEqual(at(3, 3), 1, 'sol')
	T.assertEqual(at(5, 8), 1, 'obstacle de deux cellules refermé')
	T.assertEqual(zone.pix[0], nil, 'dehors')
end)

T.test('ni nom ni distance en coin ; la touche libre ouvre la carte sans chemin', function()
	local g = guide.new(room())
	local show = hud.start({})
	local actor = { getCenter = function() return 20, 20 end, getViewAngleRad = function() return 0 end }
	show({ id = 'pont', name = 'Bridge', x = 100, y = 100, meters = 25 }, g, actor)
	T.assertFalse(handler:handleKeyPress('m'), 'm est prise par le jeu')
	calls = {}; layer:draw()
	T.assertTrue(not printed('BRIDGE') and not printed('25 m') and not printed('Overview'), 'rien en coin, la carte n\'est jamais proposée')
	T.assertFalse(printed('Close'))
	T.assertTrue(handler:handleKeyPress('n'))
	calls = {}; layer:draw()
	T.assertTrue(printed('N  Close') and printed('Bridge'))
	T.assertFalse(layer.broken == true)
	scene, calls = {}, {}; layer:draw()
	T.assertEqual(#calls, 0, 'rien pendant une cinématique')
	scene, now = nil, now + 5
	T.assertFalse(handler:handleKeyPress('n'), 'en pause, la touche reste au jeu')
	show(nil)
	T.assertEqual(handler, nil)
end)

T.test('un autre mode guide : affichage masqué', function()
	local show = hud.start({ hidden = function() return true end })
	show({ id = 'pont', name = 'Bridge', x = 100, y = 100, meters = 25 }, guide.new(room()), {})
	calls = {}; layer:draw()
	T.assertEqual(#calls, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
