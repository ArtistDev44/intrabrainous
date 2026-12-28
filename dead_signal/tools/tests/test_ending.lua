-- DEAD SIGNAL — la fin heureuse d'ANTIDOTE (scripts/ending.lua) : la victoire est retenue
-- le temps de l'écran, puis rendue telle quelle ; dans tous les cas la mission se termine.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local screen = { open = false, showing = false, works = true, shown = nil }
package.loaded['scripts/intro'] = {
	show = function(lines)
		if not screen.works then return false end
		screen.open, screen.showing, screen.shown = true, true, lines
		return true
	end,
	isOpen = function() return screen.open end,
	isShowing = function() return screen.showing end,
}
local free, hushed = true, 0
package.loaded['scripts/bonus_window'] = { canOpen = function() return free end }
package.loaded['scripts/sewer_story'] = { hush = function() hushed = hushed + 1 end }
package.loaded['scripts/log'] = { write = function() end }
local LINES = { { image = 'ds_end_rest', key = 'ds_fin_1' } }
package.loaded['scripts/antidote_data'] = { ending = LINES }

local played, dead, calls = {}, false, {}
_G.cutscene = { hasPlayedCutsceneID = function(_, id) return played[id] end }
_G.getPlayerActor = function() return { isDead = function() return dead end } end
_G.game = { worldObject = {}, finishLevel = function(...) calls[#calls + 1] = { n = select('#', ...), ... } end }
local ending = require('scripts/ending')

local function start(soin)
	screen.open, screen.showing, screen.works, screen.shown = false, false, true, nil
	free, dead, hushed, calls = true, false, 0, {}
	played = { ds_soin = soin }
	ending.stop()
	ending.prepare({})
end
--- La sortie du jeu : extraction_trigger.lua appelle game.finishLevel(isReturn, true, levelName).
local function extract() game.finishLevel(false, true, nil) end

T.test('avant le soin, la fin de niveau passe sans rien retenir', function()
	start(false)
	extract()
	T.assertEqual(#calls, 1)
	T.assertEqual(ending.isPending(), false)
end)

T.test('après le soin : écran de fin, puis la victoire du jeu avec les mêmes arguments, une fois', function()
	start(true)
	extract()
	extract()
	T.assertEqual(#calls, 0)
	ending.update(nil, 0.1)
	T.assertEqual(screen.shown, LINES)
	T.assertEqual(hushed, 1)
	ending.update(nil, 0.1)
	T.assertEqual(#calls, 0)
	screen.open, screen.showing = false, false
	ending.update(nil, 0.1)
	ending.update(nil, 0.1)
	T.assertEqual(#calls, 1)
	T.assertEqual(calls[1].n, 3)
	T.assertEqual(calls[1][1], false)
	T.assertEqual(calls[1][2], true)
end)

T.test('écran impossible à ouvrir : la victoire vient quand même', function()
	start(true)
	screen.works = false
	extract()
	ending.update(nil, 0.1)
	T.assertEqual(#calls, 1)
end)

T.test('autre chose à l\'écran trop longtemps : la victoire vient sans la fin', function()
	start(true)
	free = false
	extract()
	ending.update(nil, 1)
	T.assertEqual(#calls, 0)
	ending.update(nil, ending.PATIENCE)
	T.assertEqual(#calls, 1)
	T.assertEqual(screen.shown, nil)
end)

T.test('un fondu qui ne finit pas ne retient pas la victoire', function()
	start(true)
	extract()
	ending.update(nil, 0.1)
	screen.open = false
	ending.update(nil, ending.FADE + 1)
	T.assertEqual(#calls, 1)
end)

T.test('mort avant l\'écran, ou partie quittée : rien n\'est rendu', function()
	start(true)
	extract()
	dead = true
	ending.update(nil, 0.1)
	T.assertEqual(#calls, 0)
	T.assertEqual(ending.isPending(), false)
	start(true)
	extract()
	ending.stop()
	ending.update(nil, 0.1)
	T.assertEqual(#calls, 0)
end)

T.test('une autre carte n\'est pas retenue', function()
	start(true)
	game.worldObject = {}
	extract()
	T.assertEqual(#calls, 1)
end)

T.run()
