-- Touche « Weapon #7 » (scripts/weapon_seven.lua). Le faux registre reprend
-- engine/key_binding : assignKey, clearKey (false), attemptBind, save / load des touches.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
package.loaded['scripts/log'] = { write = function() end }
local seven = require('scripts/weapon_seven')

local slots, selected
local function install(saved, translated)
	slots, selected = {}, nil
	keyBinding = { assignedKeys = {}, commandToKey = {}, commandNames = {},
		commandNameOrder = { 'weapon5', 'weapon6', 'slomo' }, callbacks = {},
		COMMANDS = {}, DEFAULT_KEYS = {} }
	local kb = keyBinding
	function kb:addCommandName(id, name)
		if not self.commandNames[id] then table.insert(self.commandNameOrder, id) end
		self.commandNames[id] = name
	end
	function kb:getCommandKey(id) return self.commandToKey[id] end
	function kb:clearKey(key)
		local command = self.assignedKeys[key]
		self.assignedKeys[key] = false
		if command then self.commandToKey[command] = false end
	end
	function kb:attemptBind(key, id)
		if self.commandToKey[id] then self:clearKey(self.commandToKey[id]) end
		self.assignedKeys[key], self.commandToKey[id] = id, key
	end
	function kb:assignCallbackToCommand(id, fn) self.callbacks[id] = fn end
	for key, command in pairs(saved or {}) do
		if command == false then kb.assignedKeys[key] = false else kb:attemptBind(key, command) end
	end
	_T = function(_, default) return translated or default end
	playerActor = { mapCommandToWeapon = function(command, slot) slots[command] = slot end }
	game = { playerActor = { attemptSelectWeapon = function(_, c) selected = slots[c] end } }
end

T.test('sous Weapon #6, touche 7, septième case, une seule fois', function()
	install()
	T.assertTrue(seven.install())
	T.assertTrue(seven.install())
	T.assertEqual(table.concat(keyBinding.commandNameOrder, ' '), 'weapon5 weapon6 weapon7 slomo')
	T.assertEqual(keyBinding:getCommandKey('weapon7'), '7')
	T.assertEqual(keyBinding.DEFAULT_KEYS.weapon7, '7')
	T.assertEqual(keyBinding.commandNames.weapon7, 'Weapon #7')
	keyBinding.callbacks.weapon7('weapon7')
	T.assertEqual(selected, 7)
end)

T.test('choix enregistré conservé : autre touche, ou touche libérée', function()
	install({ p = 'weapon7', ['7'] = false })
	seven.install()
	T.assertEqual(keyBinding:getCommandKey('weapon7'), 'p')
	install({ ['7'] = false })
	seven.install()
	T.assertEqual(keyBinding:getCommandKey('weapon7'), nil)
end)

T.test('la touche 7 prise par le joueur n’est pas volée', function()
	install({ ['7'] = 'slomo' })
	seven.install()
	T.assertEqual(keyBinding.assignedKeys['7'], 'slomo')
end)

T.test('libellé dans la langue du jeu', function()
	for six, seventh in pairs({ ['Arme #6'] = 'Arme #7', ['6号武器'] = '7号武器',
		['Waffe Nr. 6'] = 'Waffe Nr. 7' }) do
		install(nil, six)
		T.assertEqual(seven.label(), seventh)
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
