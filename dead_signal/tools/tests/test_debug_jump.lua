-- Mutator Debug sur ANTIDOTE : sauts de séquence, avec les vraies données de la carte.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local data = require('scripts/antidote_data')
local stopped = { sewers = 0, timer = 0 }
package.loaded['scripts/sewer_story'] = { stop = function(o) stopped.sewers = stopped.sewers + 1 o.sewers = nil end }
package.loaded['scripts/steve_timer'] = { stop = function(o) stopped.timer = stopped.timer + 1 o.steve = nil end }
package.loaded['scripts/global_mode'] = { applyAmbiance = function() stopped.ambiance = true end }
package.loaded['scripts/intro'] = { isOpen = function() return false end }
local messages = {}
package.loaded['scripts/hud'] = { message = function(m) messages[#messages + 1] = m end }
package.loaded['scripts/floors'] = {
	WALKING = { player_main_state = true },
	of = function(x, y)
		for i, l in ipairs(data.floors.levels) do
			if x >= l.x0 and x < l.x1 and y >= l.y0 and y < l.y1 then return i end
		end
	end,
}
local debug_jump = require('scripts/debug_jump')

local fake_gui = require('fake_key_prompt')

local function env()
	local handlers, scene = {}, {}
	_G.love = { timer = { getTime = function() return 0 end } }
	_G.inputService = {
		addHandler = function(_, h) handlers[#handlers + 1] = h end,
		removeHandler = function(_, h)
			for i = #handlers, 1, -1 do if handlers[i] == h then table.remove(handlers, i) end end
		end,
	}
	_G.layerRenderer = { addLayer = function() end }
	_G.translation = { addBulk = function() end }
	_G.camera = { clearCameraApproachActions = function() end, setPosition = function() end }
	_G.dialogueHandler = { allPlayedDialogue = {}, removeMobileDialogues = function() end }
	_G.cutscene = {
		playedCutsceneIDs = { 'ds_intro' },
		state = { getCutscene = function() return scene.current end },
		hasPlayedCutsceneID = function(self, id)
			for _, v in ipairs(self.playedCutsceneIDs) do if v == id then return true end end
			return false
		end,
		addPlayedCutsceneID = function(self, id)
			if not self:hasPlayedCutsceneID(id) then table.insert(self.playedCutsceneIDs, id) end
		end,
	}
	local trigger = { class = 'cutscene_trigger', cutsceneID = 'ds_securite', triggered = 0 }
	function trigger:setTriggered(v) self.triggered = type(v) == 'boolean' and 1 or v end
	local keys, facts = {}, { ds_steve_back = 50 }
	local player = { keys = keys, facts = facts, x = 0, y = 0, state = { id = 'player_main_state' } }
	function player:getCenter() return self.x, self.y end
	function player:setPos(x, y) self.x, self.y = x, y end
	function player:hasKey(id)
		for i, k in ipairs(self.keys) do if k[1] == id then return i end end
		return false
	end
	function player:addKey(id, quad) table.insert(self.keys, { id, quad }) end
	function player:removeKey(id)
		local i = self:hasKey(id)
		if i then table.remove(self.keys, i) end
	end
	_G.getPlayerActor = function() return player end
	_G.game = { worldObject = { objects = { trigger, { keyID = 'acces', quad = 'q' } } }, addHUDElement = function() end }
	_G.gui, _G.playerActor = fake_gui.gui, { UI_PROMPTS_DEPTH = 150 }
	_G.love.graphics = { getWidth = function() return 1920 end, getHeight = function() return 1080 end }
	debug_jump.stop()
	local owner = { currentMapID = 'antidote', features = { debug = true } }
	local function press(key)
		local used = handlers[#handlers]:handleKeyPress(key)
		debug_jump.update(owner)
		return used
	end
	debug_jump.update(owner)
	return owner, player, press, handlers, trigger, scene, keys, facts
end

local function index(key)
	for i, seq in ipairs(debug_jump.sequences(data)) do
		if seq.key == key then return i, seq end
	end
end

T.test('toutes les séquences des données, dans l ordre, chacune à une place libre hors des escaliers', function()
	local list = debug_jump.sequences(data)
	T.assertTrue(#list >= 16, 'séquences : ' .. #list)
	local plan = require('scripts/guide').new(data.guide)
	for _, seq in ipairs(list) do
		local x, y = debug_jump.freeSpot(plan, data.floors.links, seq.x, seq.y)
		T.assertTrue(plan.free[math.floor(y / 8) * plan.w + math.floor(x / 8)], seq.key .. ' dans un mur')
		T.assertTrue((x - seq.x) ^ 2 + (y - seq.y) ^ 2 < 120 ^ 2, seq.key .. ' trop loin')
		for _, l in ipairs(data.floors.links) do
			T.assertFalse(x >= l.x0 and x < l.x1 and y >= l.y0 and y < l.y1, seq.key .. ' sur un escalier')
		end
	end
end)

T.test('avancer puis reculer jusqu aux bouts : cartes, scènes, déclencheurs, sans sauvegarde', function()
	local owner, p, press, _, trigger, _, saved = env()
	local list = debug_jump.sequences(data)
	for _ = 1, index('ds_seq_armory') - 1 do T.assertTrue(press('pagedown')) end
	for _, id in ipairs(debug_jump.CARDS) do T.assertTrue(p:hasKey(id), id) end
	T.assertEqual(p.keys[1][2], 'q')
	T.assertEqual(#saved, 0, 'la table partagée avec la sauvegarde ne change pas')
	T.assertTrue(cutscene:hasPlayedCutsceneID('ds_antidote'))
	T.assertTrue(cutscene:hasPlayedCutsceneID('ds_antidote_sauve'))
	T.assertFalse(cutscene:hasPlayedCutsceneID('ds_securite'))
	press('pagedown')
	T.assertEqual(trigger.triggered, 1)
	T.assertEqual(owner.farWait, 0)
	for _ = 1, 30 do press('pagedown') end
	T.assertTrue(cutscene:hasPlayedCutsceneID('ds_adrenaline'))
	T.assertFalse(cutscene:hasPlayedCutsceneID('ds_soin'))
	for _ = 1, #list do press('pageup') end
	T.assertEqual(#p.keys, 0)
	T.assertEqual(trigger.triggered, 0)
	T.assertEqual(table.concat(cutscene.playedCutsceneIDs, ' '), 'ds_intro ds_antidote_sauve')
end)

T.test('reculer avant l antidote : répliques à redire, temps de Steve rendu, égouts remis', function()
	local owner, p, press, _, _, _, _, facts = env()
	for _ = 1, index('ds_seq_exit') - 1 do press('pagedown') end
	dialogueHandler.allPlayedDialogue.ds_hallucinations_1 = true
	dialogueHandler.allPlayedDialogue.ds_radio_rue_1 = true
	owner.sewers = { injected = true }
	stopped.ambiance = false
	for _ = 1, index('ds_seq_exit') - index('ds_seq_antidote') do press('pageup') end
	T.assertEqual(dialogueHandler.allPlayedDialogue.ds_hallucinations_1, nil)
	T.assertTrue(dialogueHandler.allPlayedDialogue.ds_radio_rue_1)
	T.assertEqual(owner.sewers, nil)
	T.assertTrue(stopped.ambiance)
	T.assertEqual(p.facts.ds_steve_back, nil)
	T.assertEqual(facts.ds_steve_back, 50)
end)

T.test('on repart d où la partie en est, pas du dernier saut', function()
	local _, p, press = env()
	press('pagedown')
	cutscene:addPlayedCutsceneID('ds_pont')
	press('pagedown')
	T.assertTrue(messages[#messages]:find('Army camp') ~= nil, messages[#messages])
	local _, level = index('ds_seq_level2')
	p.x, p.y = level.x, level.y
	press('pagedown')
	T.assertTrue(messages[#messages]:find('Level %-3') ~= nil, messages[#messages])
end)

T.test('refusé en cinématique ; les autres touches passent ; la touche est rendue', function()
	local _, p, press, handlers, _, scene = env()
	T.assertFalse(press('w'))
	scene.current = {}
	press('pagedown')
	T.assertEqual(p.x, 0)
	debug_jump.stop()
	debug_jump.stop()
	T.assertEqual(#handlers, 0)
end)

T.test('hors d ANTIDOTE : aucune touche', function()
	local owner, _, _, handlers = env()
	owner.currentMapID = 'quarantine'
	debug_jump.update(owner)
	T.assertEqual(#handlers, 0)
end)

T.test('les touches sont des invites du jeu, cachées quand le saut est refusé', function()
	local owner, _, _, _, _, scene = env()
	fake_gui.created = {}
	debug_jump.stop()
	debug_jump.update(owner)
	local shown = {}
	for _, e in ipairs(fake_gui.live()) do if e.binding then shown[#shown + 1] = e.binding end end
	T.assertEqual(table.concat(shown, ' '), 'PGUP PGDN')
	scene.current = {}
	debug_jump.update(owner)
	T.assertEqual(#fake_gui.live(), 0)
	debug_jump.stop()
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
