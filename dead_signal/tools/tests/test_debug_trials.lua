-- Menu d'essais du mode Debug : touche, entrées, refus expliqués, gel, compteur.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')

local messages, window, logged, now = {}, nil, {}, 0
package.loaded['scripts/hud'] = { message = function(m) messages[#messages + 1] = m end }
package.loaded['scripts/log'] = { write = function(m) logged[#logged + 1] = m end }
package.loaded['scripts/bonus_window'] = {
	canOpen = function() return not (window and not window.closed) end,
	open = function(o)
		window = { o = o }
		function window:close() if not self.closed then self.closed = true o.onClosed() end end
		return window
	end,
}
local stunned = {}
package.loaded['scripts/zombie_anim'] = { stun = function(npc, s) stunned[npc] = s end,
	clearLine = function() return true end }

local fake_gui = require('fake_key_prompt')
_G.gui, _G.playerActor = fake_gui.gui, { UI_PROMPTS_DEPTH = 150 }
local handler
_G.inputService = { addHandler = function(_, h) handler = h end,
	removeHandler = function(_, h) if handler == h then handler = nil end end }
_G.love = { timer = { getTime = function() return now end },
	graphics = { getWidth = function() return 1920 end, getHeight = function() return 1080 end } }
_G.game = { worldObject = {}, addHUDElement = function() end }
_G.keyBinding = { assignedKeys = {} }

local trials = require('scripts/debug_trials')

local function owner(zombie)
	local npc = { getCenter = function() return 10, 20 end, isDead = function() return false end,
		setPos = function(self, x, y) self.at = x end, setVelocity = function() end }
	return { features = { zombie = zombie ~= false, debug = true }, modeActive = true,
		zombies = { { actor = npc }, { actor = npc, dormant = true } }, holdGame = function() end }, npc
end

local function open(o)
	T.assertTrue(handler.handleKeyPress(nil, 'delete'))
	trials.update(o, 0.02)
	return window.o
end

local function has(labels, text)
	for _, l in ipairs(labels) do if l:find(text, 1, true) then return true end end
	return false
end

T.test('menu : huit entrées au plus, le drone seulement si le mod est là', function()
	trials.stop()
	local o = owner()
	trials.update(o, 0.02)
	local menu = open(o)
	T.assertEqual(#menu.labels, 7)
	T.assertFalse(has(menu.labels, '[D]'))
	window:close()
	game.modDrone = { crashTest = function() return false, 'equip' end }
	menu = open(o)
	T.assertEqual(#menu.labels, 8)
	T.assertTrue(menu.onKey('d'))
	trials.update(o, 0.02)
	T.assertTrue(messages[#messages]:find('equip the drone') ~= nil)
	game.modDrone = nil
end)

T.test('hors mode Zombie : la touche reste au jeu', function()
	trials.stop()
	local o = owner(false)
	trials.update(o, 0.02)
	T.assertFalse(handler.handleKeyPress(nil, 'delete'))
end)

T.test('vague sans directeur : dit impossible', function()
	trials.stop()
	local o = owner()
	trials.update(o, 0.02)
	open(o).onKey('h')
	trials.update(o, 0.02)
	T.assertTrue(messages[#messages]:find('Waves') ~= nil)
end)

T.test('figer puis libérer ; l arrêt libère et rend la touche', function()
	trials.stop()
	local o, npc = owner()
	trials.update(o, 0.02)
	open(o).onKey('g')
	trials.update(o, 0.02)
	T.assertEqual(stunned[npc], 0.3)
	T.assertEqual(npc.at, 10)
	T.assertTrue(o.zombies[1].debugFrozen ~= nil)
	trials.stop()
	T.assertEqual(o.zombies[1].debugFrozen, nil)
	T.assertEqual(stunned[npc], nil)
	T.assertEqual(handler, nil)
	T.assertEqual(#fake_gui.live(), 0)
end)

T.test('compteur : moyenne, pire image, zombies actifs, journal toutes les 5 s', function()
	trials.stop()
	logged = {}
	local o = owner()
	trials.update(o, 0.02)
	for i = 1, 260 do
		now = now + (i == 100 and 0.1 or 0.02)
		trials.update(o, 0.02)
	end
	local fps = trials.getState().fps
	T.assertNear(fps.average, 49.2, 1)
	T.assertNear(fps.worst, 100, 0.5)
	T.assertEqual(fps.zombies, 1)
	T.assertEqual(#logged, 1)
	T.assertTrue(logged[1]:find('images/s') ~= nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
