-- Mutator Debug sur QUARANTAINE : vagues, moments, menu, boss, pas de record.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')

local messages, windows, held, mornings, summoned = {}, {}, {}, {}, {}
local free = true
package.loaded['scripts/hud'] = { message = function(m) messages[#messages + 1] = m end }
package.loaded['scripts/bonus_window'] = {
	canOpen = function() return free end,
	open = function(o)
		local w = { o = o }
		function w:close() if not self.closed then self.closed = true o.onClosed() end end
		function w:pick(label)
			for i, text in ipairs(o.labels) do
				if text == label then self:close() return o.onPick(i) end
			end
			error('entrée absente : ' .. label)
		end
		windows[#windows + 1] = w
		return w
	end,
}
package.loaded['scripts/far_days'] = {
	debugMorning = function(_, wave) mornings[#mornings + 1] = wave end,
	debugObjective = function() return nil end,
	debugComplete = function() return false end,
}
package.loaded['scripts/boss'] = {
	text = function(def) return def.id end,
	summon = function(_, id) summoned[#summoned + 1] = id return true end,
	giveMolotovs = function() end,
}

local handler
_G.inputService = {
	addHandler = function(_, h) handler = h end,
	removeHandler = function(_, h) if handler == h then handler = nil end end,
}
_G.layerRenderer = { addLayer = function() end }
_G.translation = { addBulk = function() end }
_G.love = { timer = { getTime = function() return 0 end } }
_G.game = { worldObject = {}, addHUDElement = function() end }

local config = require('scripts/config')
local wave_director = require('scripts/wave_director')
local debug_waves = require('scripts/debug_waves')

local function owner(far)
	local d = wave_director.new(config.waves, function() return 0.5 end)
	d:start()
	local removed = {}
	local function zombie(converted)
		return { converted = converted, actor = { remove = function(a) removed[#removed + 1] = a end } }
	end
	local o = { director = d, currentMapID = config.mapID, scavenge = far and {} or nil,
		zombies = { zombie(), zombie(true), zombie() }, removed = removed, sleeperQueue = { 1 },
		holdGame = function(_, v) held[#held + 1] = v end }
	debug_waves.stop()
	debug_waves.update(o)
	return o, d
end

local function press(o, key)
	local used = handler.handleKeyPress(nil, key)
	debug_waves.update(o)
	return used
end

local fake_gui = require('fake_key_prompt')
gui, playerActor = fake_gui.gui, { UI_PROMPTS_DEPTH = 150 }
love.graphics = love.graphics or {}
love.graphics.getWidth, love.graphics.getHeight = function() return 1920 end, function() return 1080 end

T.test('vague suivante puis précédente : terrain vidé, directeur replacé', function()
	local o, d = owner()
	T.assertTrue(press(o, 'pagedown'))
	T.assertEqual(d.wave, 0, 'départ : la vague 1 se prépare')
	T.assertEqual(#o.removed, 2)
	T.assertEqual(#o.zombies, 1, 'l ennemi de la carte reste')
	T.assertEqual(#o.sleeperQueue, 0)
	T.assertTrue(d.debugged)
	local started
	for _ = 1, 5 do
		for _, ev in ipairs(d:update(1, 4)) do
			if ev.type == 'wave_start' then started = ev.wave end
		end
	end
	T.assertEqual(started, 1)
	press(o, 'pagedown')
	T.assertEqual(debug_waves.current(d), 2)
	press(o, 'pageup')
	T.assertEqual(debug_waves.current(d), 1)
	press(o, 'pageup')
	T.assertEqual(debug_waves.current(d), 1, 'jamais sous la vague 1')
end)

T.test('Fin : jour, soir, nuit, puis jour, avec et sans Ravitaillement éloigné', function()
	for _, far in ipairs({ false, true }) do
		local o, d = owner(far)
		if far then d.timer = config.farDays.firstDay end -- posé par far_days en jeu
		local seen = { debug_waves.moment(o) }
		press(o, 'end') seen[2] = debug_waves.moment(o)
		press(o, 'end')
		d:update(2, 4) d:update(0, 4)
		seen[3] = debug_waves.moment(o)
		press(o, 'end') seen[4] = debug_waves.moment(o)
		T.assertEqual(table.concat(seen, ' '), 'day dusk night day', tostring(far))
		T.assertEqual(d.timer, far and config.farDays.firstDay or config.waves.preparationTime)
	end
	T.assertTrue(#mornings > 0)
end)

T.test('menu : vague au choix, boss, fenêtre refermée et jeu rendu', function()
	local o, d = owner(true)
	press(o, 'home')
	local menu = windows[#windows]
	T.assertTrue(#menu.o.labels <= 9)
	menu:pick('Choose a wave...')
	debug_waves.update(o)
	windows[#windows]:pick('+10')
	debug_waves.update(o)
	windows[#windows]:pick('Start wave 11')
	debug_waves.update(o)
	T.assertEqual(d.wave, 10)
	press(o, 'home')
	windows[#windows]:pick('Summon a boss...')
	debug_waves.update(o)
	local list = require('scripts/boss_data').list
	T.assertEqual(#windows[#windows].o.labels, #list + 1)
	T.assertEqual(#list, 3)
	windows[#windows]:pick(list[3].id)
	debug_waves.update(o)
	T.assertEqual(summoned[#summoned], list[3].id)
	T.assertEqual(held[#held], false)
end)

T.test('touches ignorées sous une autre fenêtre ; arrêt : touches rendues ; ailleurs : rien', function()
	local o = owner()
	free = false
	T.assertFalse(handler.handleKeyPress(nil, 'pagedown'))
	free = true
	T.assertFalse(handler.handleKeyPress(nil, 't'))
	press(o, 'home')
	debug_waves.stop()
	debug_waves.stop()
	T.assertEqual(handler, nil)
	T.assertTrue(windows[#windows].closed)
	o.currentMapID = 'autre'
	debug_waves.update(o)
	T.assertEqual(handler, nil)
end)

T.test('les touches sont des invites du jeu, retirées avec le mode', function()
	local o = owner()
	debug_waves.update(o)
	local keys = {}
	for _, e in ipairs(fake_gui.live()) do if e.binding then keys[#keys + 1] = e.binding end end
	T.assertEqual(table.concat(keys, ' '), 'PGUP PGDN END HOME')
	debug_waves.stop()
	T.assertEqual(#fake_gui.live(), 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
