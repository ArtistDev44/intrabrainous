-- La rage de l'adrénaline (scripts/rage_view.lua) : lumière, teinte, infectés hors champ,
-- lunettes, secousses, retrait. Le rendu lui-même ne se vérifie qu'en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
package.loaded['scripts/log'] = { noteError = function(msg) error(msg) end, write = function() end }

local env
local function setup()
	env = { objects = {}, calls = {}, recoil = 0 }
	local function note(name) return function(...) env.calls[#env.calls + 1] = { name, ... } end end
	local canvas = { getDimensions = function() return 640, 360 end }
	_G.love = { graphics = { getCanvas = function() return 'scene' end, setCanvas = note('setCanvas'),
		newShader = function() return { send = note('send') } end, push = note('push'), pop = note('pop'),
		origin = note('origin'), setBlendMode = note('setBlendMode'), setColor = note('setColor'),
		setShader = note('setShader'), rectangle = note('rectangle'), line = note('line'),
		circle = note('circle'), translate = note('translate'), rotate = note('rotate'),
		setLineWidth = note('setLineWidth'), getLineWidth = function() return 1 end } }
	_G.priorityRenderer = {
		add = function(_, object, priority) env.objects[object] = priority end,
		remove = function(_, object) env.objects[object] = nil end }
	_G.camera = { getViewBox = function() return 0, 0, 640, 360 end,
		addRecoil = function(_, x, y) env.recoil = math.max(env.recoil, math.abs(x), math.abs(y)) end }
	_G.radiosity = { getRenderBuffer = function() return canvas end }
	_G.render = { setupActorShaders = note('setupActorShaders') }
	local npc = { alpha = 0 }
	function npc:getLOSOverride() return self.override end
	function npc:setLOSOverride(v) self.override = v end
	function npc:increaseRenderAlpha() self.alpha = 1 end
	function npc:enterVisibilityRange() self.entered = (self.entered or 0) + 1 end
	env.npc = npc
	_G.game = { MAIN_FRAMEBUFFER_PRIORITY = 1000, fogOfWar = true,
		worldObject = { getNPCs = function() return { npc } end } }
	env.player = { nvg = true, getNVGActive = function(p) return p.nvg end,
		disableNVG = function(p) p.nvg = false end, enableNVG = function(p) p.nvg = true end,
		getCenter = function() return 10, 20 end, getViewAngle = function() return 90 end }
	_G.getPlayerActor = function() return env.player end
end

setup()
local rage_view = require('scripts/rage_view')

local function draw()
	local list = {}
	for object, priority in pairs(env.objects) do list[#list + 1] = { object, priority } end
	table.sort(list, function(a, b) return a[2] < b[2] end)
	for _, entry in ipairs(list) do entry[1]:draw() end
	return list
end

local function count(name)
	local n = 0
	for _, call in ipairs(env.calls) do if call[1] == name then n = n + 1 end end
	return n
end

T.test('plein effet : lumière avant la composition, rouge profond, tout se voit', function()
	setup()
	for _ = 1, 10 do rage_view.update(0.1, 1) end
	local list = draw()
	T.assertEqual(#list, 2)
	T.assertTrue(list[1][2] < 1000, 'lumière sous la composition finale')
	T.assertTrue(list[2][2] > 1005.5, 'teinte au-dessus du masque noir')
	local blends = {}
	for _, call in ipairs(env.calls) do if call[1] == 'setBlendMode' then blends[call[2]] = true end end
	T.assertTrue(blends.lighten and blends.screen and blends.multiply)
	local colors = {}
	for _, call in ipairs(env.calls) do
		if call[1] == 'setBlendMode' then colors.mode = call[2]
		elseif call[1] == 'setColor' and colors.mode and not colors[colors.mode] then
			colors[colors.mode] = { call[2], call[3], call[4] }
		end
	end
	local red, tint = colors.screen, colors.multiply
	T.assertTrue(red[1] > 0 and red[2] == 0 and red[3] == 0, 'rouge relevé seul')
	T.assertEqual(tint[1], 255, 'le rouge n\'est pas retiré')
	T.assertTrue(tint[2] > 0 and tint[2] < 80 and tint[3] > 0 and tint[3] < 80, 'rouge profond, rien de noir')
	T.assertFalse(env.player.nvg, 'lunettes retirées')
	T.assertTrue(env.npc.override)
	T.assertEqual(env.npc.alpha, 1)
	T.assertEqual(env.npc.entered, 1, 'une seule fois')
	T.assertFalse(game.fogOfWar)
	rage_view.stop()
	T.assertEqual(next(env.objects), nil)
	T.assertEqual(env.npc.override, false)
	T.assertTrue(game.fogOfWar)
	T.assertTrue(env.player.nvg, 'lunettes rendues')
end)

T.test('niveau nul : tout est rendu ; le moteur vide son rendu : les dessins sont reposés', function()
	setup()
	rage_view.update(0.1, 0.5)
	T.assertTrue(next(env.objects) ~= nil)
	_G.priorityRenderer = { activeRenderMap = {}, add = _G.priorityRenderer.add, remove = _G.priorityRenderer.remove }
	rage_view.update(0.1, 0.5)
	T.assertTrue(next(env.objects) ~= nil)
	rage_view.update(0.1, 0)
	T.assertEqual(next(env.objects), nil)
end)

T.test('secousse : monte puis retombe, faible en mouvements réduits, rien en pause', function()
	setup()
	rage_view.stop()
	rage_view.shake(0, 0.5)
	T.assertEqual(env.recoil, 0)
	for _ = 1, 100 do rage_view.shake(0.05, 0.5, true) end
	T.assertTrue(env.recoil > 0 and env.recoil <= rage_view.SHAKE_REDUCED)
	env.recoil = 0
	rage_view.shake(0.05, 1)
	T.assertEqual(env.recoil, 0)
end)

os.exit(T.run() and 0 or 1)
