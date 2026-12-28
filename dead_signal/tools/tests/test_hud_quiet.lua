-- DEAD SIGNAL — scripts/hud_quiet.lua : en mode Zombie, ni aides de tir et de lunettes, ni
-- étiquettes de munitions, ni invite sans touche ; hors de ce mode, rien ne change.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local zombie = false
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/hud'] = { isZombie = function() return zombie end }
local quiet = require('scripts/hud_quiet')

local calls = {}
local function record(name) return function() calls[name] = (calls[name] or 0) + 1 end end
local classes = {
	HUDAmmoPrompt = { displayAmmoChange = record('ammo') },
	HUDAmmoPickup = { onQueueShow = record('pickup') },
	HUDWeaponSelection = { handleTooltipsCreation = record('tooltips'), handleAmmoPromptCreation = record('loaded') },
	HUDKeyPrompt = { setCommand = record('command') },
}
gui = { getClassTable = function(name) return classes[name] end }
keyBinding = { getCommandKey = function(_, command) return command == 'melee' and 'c' or nil end }
tipController = { tipQueue = {}, addTip = function(_, id) calls[id] = (calls[id] or 0) + 1 end }

local function element()
	local e = {}
	function e:disableRendering() self.off = true end
	function e:enableRendering() self.off = false end
	function e:hide() self.hidden = true end
	return e
end

local function use()
	calls = {}
	tipController:addTip('firemodes')
	tipController:addTip('nvgs')
	tipController:addTip('darkness')
	classes.HUDAmmoPrompt.displayAmmoChange(element())
	classes.HUDWeaponSelection.handleTooltipsCreation(element())
	classes.HUDWeaponSelection.handleAmmoPromptCreation(element())
	local unbound, bound = element(), element()
	classes.HUDKeyPrompt.setCommand(unbound, 'drone')
	classes.HUDKeyPrompt.setCommand(bound, 'melee')
	return unbound, bound
end

T.test('hors mode Zombie : tout passe au jeu', function()
	quiet.update()
	quiet.update()
	local unbound = use()
	for _, name in ipairs({ 'firemodes', 'nvgs', 'darkness', 'ammo', 'tooltips', 'loaded' }) do
		T.assertEqual(calls[name], 1, name)
	end
	T.assertFalse(unbound.off == true)
end)

T.test('mode Zombie : les aides et les munitions se taisent, les invites liées restent', function()
	zombie = true
	tipController.tipQueue, tipController.tipID, tipController.tipDuration = { 'nvgs', 'darkness' }, 'firemodes', 9
	quiet.update()
	T.assertEqual(table.concat(tipController.tipQueue, ','), 'darkness')
	T.assertEqual(tipController.tipDuration, 0)
	local unbound, bound = use()
	T.assertEqual(calls.darkness, 1)
	for _, name in ipairs({ 'firemodes', 'nvgs', 'ammo', 'tooltips', 'loaded' }) do
		T.assertEqual(calls[name], nil, name)
	end
	T.assertTrue(unbound.off)
	T.assertFalse(bound.off == true)
	local pickup = element()
	classes.HUDAmmoPickup.onQueueShow(pickup)
	T.assertTrue(pickup.off)
	zombie = false
	classes.HUDAmmoPickup.onQueueShow(pickup)
	T.assertFalse(pickup.off)
end)

T.run()
