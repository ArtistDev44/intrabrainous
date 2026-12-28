-- Interface verte : quand le shader est posé, ce qu'il laisse derrière lui.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local function fake()
	local f = { current = nil, seen = {}, compiled = 0 }
	f.love = { graphics = {
		newShader = function() f.compiled = f.compiled + 1 return { name = 'vert' } end,
		setShader = function(s) f.current = s end,
		getShader = function() return f.current end,
	} }
	f.set = f.love.graphics.setShader
	local saved
	f.love.graphics.push = function() saved = f.current end
	f.love.graphics.origin = function() end
	f.love.graphics.pop = function() f.current = saved end
	-- Comme game/render.lua : le curseur est dessiné avec le shader posé.
	f.setupCursor = function(self)
		self.cursorIdle = f.current and f.current.name or 'origine'
		f.cursor = self.cursorIdle
	end
	f.render = { setupCursor = f.setupCursor }
	f.render:setupCursor()
	f.aimDraw = function() f.aimShader = f.current and f.current.name or 'aucun' end
	f.aim = { draw = f.aimDraw }
	f.original = function()
		f.seen[#f.seen + 1] = f.current or false
		-- Un élément qui pose le sien puis le retire.
		f.love.graphics.setShader({ name = 'flou' })
		f.love.graphics.setShader()
		f.seen[#f.seen + 1] = f.current or false
	end
	f.gui = { performDrawing = f.original }
	return f
end

local tint = require('scripts/ui_tint')

local function run(body)
	local f = fake()
	tint.remove()
	body(f, { gui = f.gui, love = f.love, render = f.render, aim = f.aim })
	tint.remove()
end

T.test('inactif : dessin d origine, aucun shader compilé', function()
	run(function(f, options)
		tint.watch(function() return false end, options)
		f.gui.performDrawing()
		T.assertEqual(f.seen[1], false)
		T.assertEqual(f.compiled, 0)
	end)
end)

T.test('apply : vert, y compris après un shader du jeu, puis tout est rendu', function()
	run(function(f, options)
		T.assertTrue(tint.apply(options))
		f.gui.performDrawing()
		T.assertEqual(f.seen[1].name, 'vert')
		T.assertEqual(f.seen[2].name, 'vert', 'setShader() rend le vert')
		T.assertEqual(f.current, nil)
		T.assertTrue(f.love.graphics.setShader == f.set, 'setShader d origine')
	end)
end)

T.test('restore à chaud puis apply de nouveau, sans double enveloppe', function()
	run(function(f, options)
		tint.apply(options)
		tint.restore()
		f.gui.performDrawing()
		T.assertEqual(f.seen[1], false)
		local wrapper = f.gui.performDrawing
		tint.apply(options)
		T.assertTrue(f.gui.performDrawing == wrapper)
		f.gui.performDrawing()
		T.assertEqual(f.seen[3].name, 'vert')
		T.assertEqual(f.compiled, 1)
		tint.remove()
		T.assertTrue(f.gui.performDrawing == f.original)
	end)
end)

T.test('mission : la condition suit la partie ; restore ne la coupe pas', function()
	run(function(f, options)
		local playing = true
		tint.watch(function() return playing end, options)
		tint.restore()
		f.gui.performDrawing()
		T.assertEqual(f.seen[1].name, 'vert')
		playing = false
		f.gui.performDrawing()
		T.assertEqual(f.seen[3], false)
	end)
end)

T.test('erreur pendant le dessin : setShader rendu, erreur transmise', function()
	run(function(f, options)
		tint.apply(options)
		local ok = pcall(tint.draw, function() error('panne') end)
		T.assertEqual(ok, false)
		T.assertTrue(f.love.graphics.setShader == f.set)
		T.assertEqual(f.current, nil)
	end)
end)

T.test('shader refusé : le jeu dessine normalement', function()
	run(function(f, options)
		f.love.graphics.newShader = function() error('GLSL') end
		tint.apply(options)
		f.gui.performDrawing()
		T.assertEqual(f.seen[1], false)
	end)
end)

T.test('curseur : vert à l activation, d origine à l arrêt, sans toucher au shader courant', function()
	run(function(f, options)
		tint.apply(options)
		T.assertEqual(f.cursor, 'vert')
		T.assertEqual(f.current, nil)
		f.render:setupCursor() -- changement de résolution
		T.assertEqual(f.cursor, 'vert')
		tint.restore()
		T.assertEqual(f.cursor, 'origine')
		tint.apply(options)
		tint.remove()
		T.assertEqual(f.cursor, 'origine')
		T.assertTrue(f.render.setupCursor == f.setupCursor)
	end)
end)

T.test('curseur : suit la partie image par image', function()
	run(function(f, options)
		local playing = false
		tint.watch(function() return playing end, options)
		f.gui.performDrawing()
		T.assertEqual(f.cursor, 'origine')
		playing = true
		f.gui.performDrawing()
		T.assertEqual(f.cursor, 'vert')
		tint.watch(nil)
		f.gui.performDrawing()
		T.assertEqual(f.cursor, 'origine')
	end)
end)

T.test('ligne de visée : verte en mode zombie, rendue ensuite', function()
	run(function(f, options)
		tint.apply(options)
		f.aim.draw(f.aim)
		T.assertEqual(f.aimShader, 'vert')
		tint.restore()
		f.aim.draw(f.aim)
		T.assertEqual(f.aimShader, 'aucun')
		tint.remove()
		T.assertTrue(f.aim.draw == f.aimDraw)
	end)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
