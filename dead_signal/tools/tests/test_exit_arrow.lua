-- Flèche de Fuite : celle du jeu, en vert, vers la sortie ; les autres se taisent puis reviennent.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local exit_arrow = require('scripts/exit_arrow')

--- Fausse interface, mêmes règles que engine/gui.lua, hud_controller.lua et
-- gui/hud/move_position_indicator.lua (décompilés).
local function engine()
	local e = { logs = {}, shaders = 0 }
	local gui = { spriteBatches = {}, all = {} }
	local class = { class = exit_arrow.CLASS, isVisible = true, spriteBatches = gui.spriteBatches }
	class.__index = class
	function class:canShow() return true end
	function class:show() if not self.isVisible and self:canShow() then self.isVisible = true end end
	function class:hide() self.isVisible = false end
	function class:setHandler(handler) self.handler = handler end
	function class:setSize(w, h) self.w, self.h = w, h end
	function class:updatePosition() self.px, self.py = self.handler:getPos() end
	function class:updateSprites()
		local byDepth = self.spriteBatches[7] or {}
		self.spriteBatches[7] = byDepth
		byDepth[0.5] = byDepth[0.5] or { setShader = function(batch, shader) batch.shader = shader end }
		self.marker = self.handler:getShowMarker()
	end
	function class:kill()
		if self._killPanel then return end
		self._killPanel = true
		self:hide()
		local list = e.game.hudController.elements
		for i = #list, 1, -1 do if list[i] == self then table.remove(list, i) end end
	end
	function gui.create(name)
		T.assertEqual(name, 'MovePositionIndicator')
		if e.broken then error('interface cassée') end
		local element = setmetatable({}, class)
		gui.all[#gui.all + 1] = element
		return element
	end
	--- engine/gui.lua:471 : le jeu quitte la carte.
	function gui.removeAllUIElements()
		for _, element in ipairs(gui.all) do element:kill() end
		gui.all = {}
		for key, byDepth in pairs(gui.spriteBatches) do
			for depth, batch in pairs(byDepth) do batch.removed, byDepth[depth] = true, nil end
			gui.spriteBatches[key] = nil
		end
	end
	local hud = { elements = {} }
	function hud:hide() e.game.hudHidden = true for _, x in ipairs(self.elements) do x:hide() end end
	function hud:show() e.game.hudHidden = false for _, x in ipairs(self.elements) do x:show() end end
	e.gui, e.hud = gui, hud
	e.game = { hudController = hud, hudHidden = false, addHUDElement = function(element)
		if e.game.hudHidden then element:hide() end
		hud.elements[#hud.elements + 1] = element
	end }
	--- Flèche d'objectif du jeu (world/move_position_indicator.lua:503).
	function e.objective(x, y)
		local element = gui.create('MovePositionIndicator')
		element:setHandler({ getPos = function() return x, y end, getShowMarker = function() return true end })
		e.game.addHUDElement(element)
		return element
	end
	function e.visible()
		local list = {}
		for _, x in ipairs(hud.elements) do if x.isVisible and x.class == exit_arrow.CLASS then list[#list + 1] = x end end
		return list
	end
	function e.draw() for _, x in ipairs(e.visible()) do x:updatePosition() x:updateSprites() end end
	e.arrow = exit_arrow.new({ game = e.game, gui = gui, log = function(m) e.logs[#e.logs + 1] = m end,
		love = { graphics = { newShader = function(code)
			if e.noShader then error('shader refusé') end
			T.assertEqual(code, exit_arrow.SHADER_GLSL)
			e.shaders = e.shaders + 1
			return 'vert'
		end } } })
	return e
end

T.test('une seule flèche visible, vers la sortie, avec la marque au sol du jeu', function()
	local e = engine()
	local objective = e.objective(10, 20)
	e.arrow:sync(true, nil)
	T.assertEqual(#e.visible(), 0, 'pendant la recherche, aucune')
	for _ = 1, 5 do e.arrow:sync(true, { x = 300, y = 400 }) end
	local seen = e.visible()
	T.assertEqual(#seen, 1)
	T.assertTrue(seen[1] ~= objective)
	e.draw()
	T.assertEqual(seen[1].px, 300)
	T.assertEqual(seen[1].py, 400)
	T.assertFalse(seen[1].marker, 'pas de cercle barré au sol')
	e.arrow:sync(true, { x = 500, y = 600 })
	e.draw()
	T.assertEqual(seen[1].px, 500, 'nouvelle sortie, même élément')
	T.assertEqual(#e.gui.all, 2)
end)

T.test('un objectif ajouté ou remontré par le HUD pendant le mode reste masqué', function()
	local e = engine()
	local first = e.objective(1, 1)
	local other = setmetatable({ class = 'HUDAmmoDisplay' }, getmetatable(first))
	e.game.addHUDElement(other)
	e.arrow:sync(true, { x = 300, y = 400 })
	T.assertTrue(other.isVisible, 'les autres éléments du HUD ne bougent pas')
	local second = e.objective(2, 2)
	e.arrow:sync(true, { x = 300, y = 400 })
	T.assertFalse(second.isVisible)
	e.hud:hide() -- cinématique
	T.assertEqual(#e.visible(), 0)
	e.arrow:sync(true, { x = 300, y = 400 })
	e.hud:show()
	T.assertEqual(#e.visible(), 1, 'même pas une image avec deux flèches')
	T.assertFalse(first.isVisible)
end)

T.test('fin du mode : le jeu retrouve ses flèches, et la nôtre disparaît', function()
	local e = engine()
	local objective = e.objective(10, 20)
	e.arrow:sync(true, { x = 300, y = 400 })
	e.arrow:sync(false)
	local seen = e.visible()
	T.assertEqual(#seen, 1)
	T.assertEqual(seen[1], objective)
	T.assertEqual(rawget(objective, 'canShow'), nil)
	e.draw()
	T.assertEqual(objective.px, 10, 'l objectif n a pas changé')
	T.assertEqual(#e.hud.elements, 1)
	e.arrow:sync(false)
	-- Fin pendant une cinématique : le jeu la remontre lui-même ensuite.
	e.arrow:sync(true, { x = 300, y = 400 })
	e.hud:hide()
	e.arrow:sync(false)
	T.assertEqual(#e.visible(), 0)
	e.hud:show()
	T.assertEqual(e.visible()[1], objective)
end)

T.test('vert pour la sortie, rouge du jeu pour tout le reste', function()
	local e = engine()
	local objective = e.objective(10, 20)
	e.draw()
	e.arrow:sync(true, { x = 300, y = 400 })
	e.draw()
	local mine = e.visible()[1]
	T.assertEqual(mine.spriteBatches[7][0.5].shader, 'vert')
	T.assertTrue(mine.spriteBatches ~= e.gui.spriteBatches)
	T.assertEqual(e.gui.spriteBatches[7][0.5].shader, nil, 'lot partagé par l interface : intact')
	T.assertEqual(e.shaders, 1)
	e.arrow:sync(false)
	e.draw()
	T.assertEqual(objective.spriteBatches[7][0.5].shader, nil)
	-- Sans shader : flèche rouge, jamais d'erreur.
	e = engine()
	e.noShader = true
	e.arrow:sync(true, { x = 300, y = 400 })
	e.draw()
	e.draw()
	T.assertEqual(#e.logs, 1)
	T.assertEqual(#e.visible(), 1)
	T.assertEqual(e.visible()[1].spriteBatches[7][0.5].shader, nil)
end)

T.test('carte quittée : le jeu détruit nos lots avec les siens, la partie suivante repart', function()
	local e = engine()
	e.objective(10, 20)
	e.arrow:sync(true, { x = 300, y = 400 })
	e.draw()
	local batch = e.visible()[1].spriteBatches[7][0.5]
	e.gui.removeAllUIElements()
	T.assertTrue(batch.removed, 'inscrit dans gui.spriteBatches')
	e.arrow:sync(false)
	T.assertEqual(#e.visible(), 0)
	local objective = e.objective(1, 2)
	e.arrow:sync(true, { x = 30, y = 40 })
	e.draw()
	T.assertEqual(#e.visible(), 1)
	T.assertTrue(e.visible()[1].spriteBatches[7][0.5] ~= batch)
	-- Interface reconstruite en pleine partie (changement de résolution).
	e.gui.removeAllUIElements()
	objective = e.objective(1, 2)
	e.arrow:sync(true, { x = 30, y = 40 })
	T.assertEqual(#e.visible(), 1)
	T.assertTrue(e.visible()[1] ~= objective)
end)

T.test('panne : le jeu garde ses flèches, une seule ligne au journal', function()
	local e = engine()
	local objective = e.objective(10, 20)
	e.broken = true
	for _ = 1, 20 do e.arrow:sync(true, { x = 300, y = 400 }) end
	T.assertEqual(#e.logs, 1)
	T.assertEqual(e.visible()[1], objective)
	e.arrow:sync(false)
	e.broken = false
	e.arrow:sync(true, { x = 300, y = 400 })
	T.assertTrue(e.visible()[1] ~= objective, 'nouvel essai à la partie suivante')
	-- HUD absent : rien ne casse.
	exit_arrow.new({ game = {}, gui = e.gui }):sync(true, nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
