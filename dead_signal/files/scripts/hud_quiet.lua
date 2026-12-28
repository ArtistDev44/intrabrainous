-- DEAD SIGNAL — en mode Zombie, retire ce que le jeu affiche par-dessus la partie : les aides
-- sur le mode de tir et les lunettes, les étiquettes de munitions et d'arme, les invites sans
-- touche. Rien ne change hors de ce mode : chaque méthode enveloppée rend la main à celle du jeu.
--
-- API du jeu, désassemblage d'Intravenous 2 :
--   tipController:addTip(id) (tip_controller.lua), tipQueue, tipID, tipDuration ; aides
--     'firemodes' (demandée par weapon.lua) et 'nvgs' (lunettes de vision nocturne) ;
--   gui.getClassTable(nom) (engine/gui.lua) : les méthodes posées là valent pour les éléments ;
--   HUDAmmoPrompt:displayAmmoChange (« 5.56x45mm, regular », sous le viseur) ;
--   HUDAmmoPickup:onQueueShow (munitions ramassées) ;
--   HUDWeaponSelection:handleTooltipsCreation (une invite HUDKeyPrompt par aide de l'arme, posée
--     sur l'écran même quand le HUD du bas est masqué) et handleAmmoPromptCreation ;
--   HUDKeyPrompt:setCommand(commande) : sans touche, le jeu écrit « NOT BOUND » ;
--   element:disableRendering() / enableRendering().
local config = require('scripts/config')
local log = require('scripts/log')
local hud = require('scripts/hud')

local quiet = {}

local wrapped = setmetatable({}, { __mode = 'k' })

local function active()
	return hud.isZombie ~= nil and hud.isZombie() == true
end

local function hidden(id)
	local c = config.hud and config.hud.zombie or {}
	for _, tip in ipairs(c.hiddenTips or {}) do
		if tip == id then return true end
	end
	return false
end

local function wrap(target, name, make)
	if type(target) ~= 'table' or type(target[name]) ~= 'function' then return end
	wrapped[target] = wrapped[target] or {}
	if wrapped[target][name] then return end
	wrapped[target][name] = true
	target[name] = make(target[name])
end

local function tips()
	local controller = tipController
	if not controller then return end
	wrap(controller, 'addTip', function(original)
		return function(self, id, ...)
			if active() and hidden(id) then return end
			return original(self, id, ...)
		end
	end)
	if not active() then return end
	-- demandées avant la pose : retirées de la file, ou closes à l'image suivante
	local queue = controller.tipQueue or {}
	for i = #queue, 1, -1 do
		if hidden(queue[i]) then table.remove(queue, i) end
	end
	if controller.tipID and hidden(controller.tipID) then controller.tipDuration = 0 end
end

--- La méthode ne fait rien en mode Zombie.
local function mute(original)
	return function(self, ...)
		if active() then return end
		return original(self, ...)
	end
end

--- Masque l'élément tant que `unwanted`, puis le rend.
local function setHidden(element, unwanted)
	if unwanted and element.disableRendering then
		element:disableRendering()
		element.__dsQuiet = true
	elseif element.__dsQuiet then
		element.__dsQuiet = nil
		element:enableRendering()
	end
end

local function unbound(element, command)
	if element.joystick or not (keyBinding and keyBinding.getCommandKey) then return false end
	return command ~= nil and not keyBinding:getCommandKey(command)
end

local function elements()
	if not (gui and gui.getClassTable) then return end
	wrap(gui.getClassTable('HUDAmmoPrompt'), 'displayAmmoChange', function(original)
		return function(self, ...)
			if active() then
				if self.hide then self:hide() end
				return
			end
			return original(self, ...)
		end
	end)
	wrap(gui.getClassTable('HUDAmmoPickup'), 'onQueueShow', function(original)
		return function(self, ...)
			local result = original(self, ...)
			setHidden(self, active())
			return result
		end
	end)
	local selection = gui.getClassTable('HUDWeaponSelection')
	wrap(selection, 'handleTooltipsCreation', mute)
	wrap(selection, 'handleAmmoPromptCreation', mute)
	wrap(gui.getClassTable('HUDKeyPrompt'), 'setCommand', function(original)
		return function(self, command, ...)
			local result = original(self, command, ...)
			setHidden(self, active() and unbound(self, command))
			return result
		end
	end)
end

local failed = false

function quiet.update()
	if failed then return end
	local ok, err = pcall(function()
		tips()
		elements()
	end)
	if not ok then
		failed = true
		log.write('[hud] retrait des aides du jeu impossible : ' .. tostring(err))
	end
end

return quiet
