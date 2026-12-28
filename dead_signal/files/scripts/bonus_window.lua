-- DEAD SIGNAL — fenêtre de choix : bonus entre les vagues, et banc d'essai
-- (scripts/test_bench.lua).
--
-- Même méthode que l'écran de réussite de Fuite (scripts/hud.lua) : la fenêtre
-- du jeu, game.createPopup, avec un bouton par bonus. Souris, clavier et manette.
--
-- API du jeu, prouvée dans _reference/api_dump :
--   game/game.lua:4146 createPopup ; game/gui/frame_controller.lua:105 push ;
--   engine/gui.lua:3029 kill() appelle onKill, quelle que soit la cause de la
--     fermeture (Échap : game.lua:4054) ;
--   engine/gui/close_button.lua:9 setSkipKillOnClick : le bouton ne ferme plus la
--     fenêtre lui-même, un clic trop tôt reste donc sans effet ;
--   engine/gui/button.lua:110 setText ;
--   engine/input_service.lua:65 addHandler(gestionnaire, profondeur) : le plus
--     profond passe d'abord (23) et handleKeyPress / onJoyPress rendent true pour
--     garder la touche. Le jeu lui-même s'arrête à 100 (game_saved_indicator).
--     Une fenêtre ne reçoit le clavier que sous la souris (gui.lua:1028).
--   game/main_state.lua:23 : jeu figé, game.updateDynamicObjects n'est plus
--     appelé. Rien ici ne compte donc sur la boucle du mod pour rendre la main.
local bonus_window = {}

local log = require('scripts/log')

bonus_window.INPUT_DEPTH = 500

-- Clavier et manette à part : « a » confirme à la manette, mais déplace au clavier.
local KEYS = { up = -1, down = 1, ['return'] = 'confirm', kpenter = 'confirm' }
local PAD = { dpup = -1, dpdown = 1, a = 'confirm' }

local function dlog(msg) log.write('[fenetre bonus] ' .. tostring(msg)) end

local function tr(key, default) return _T and _T(key, default) or default end

local function now() return love.timer.getTime() end

local function safely(what, fn, ...)
	local ok, result = pcall(fn, ...)
	if not ok then dlog(what .. ' ERREUR : ' .. tostring(result)) end
	return ok and result
end

--- Chiffre de 1 à `last`. Le jeu transmet la position de la touche : « & » donne
-- déjà '1' sur un clavier AZERTY. Mesuré sous Proton (24/12/2026) : « é », « è »,
-- « ç » et « à » n'arrivent jamais au jeu, donc 2, 7, 9 et 0 de la rangée du haut
-- sont muets. La consigne affichée ne promet que le pavé numérique.
local function digitOf(key, last)
	local typed = tonumber(tostring(key):match('^k?p?([1-9])$'))
	if typed then return typed <= last and typed or nil end
	local keyboard = love and love.keyboard
	if not (keyboard and keyboard.isScancodeDown) then return nil end
	for digit = 1, last do
		local ok, down = pcall(keyboard.isScancodeDown, tostring(digit))
		if ok and down then return digit end
	end
	return nil
end

--- Rien d'autre à l'écran : ni fenêtre, ni dialogue, ni cinématique, ni pause, ni
-- niveau réussi. world:finishLevel (world.lua:3435) assombrit l'écran environ 1 s
-- sans ouvrir de fenêtre, puis pose le tableau des scores : par-dessus notre
-- fenêtre, il ne recevrait plus ni clavier ni manette.
function bonus_window.canOpen()
	local world = game.worldObject
	if world and world.getLevelFinished and world:getLevelFinished() then return false end
	return frameController:getFrameCount() == 0
		and not dialogueHandler:isActive()
		and not mainMenu:getIngameMenuCreated()
		and not cutscene.state:getCutscene()
end

--- @param o { labels (9 au plus), guard, onPick(index), onClosed() ; facultatifs :
--   plain (sans numéro), title, hint, onKey(touche) -> vrai si elle a servi, vu avant les autres }
-- onClosed est appelé une seule fois, avant onPick, quelle que soit la cause.
-- @return objet avec close(), ou nil si la fenêtre n'a pas pu s'afficher
function bonus_window.open(o)
	local self = { index = 1, closed = false, openedAt = now() }
	local popup, handler = nil, nil
	local buttons = {}

	local function finish()
		if self.closed then return end
		self.closed = true
		if handler then safely('retrait clavier', inputService.removeHandler, inputService, handler) end
		safely('fermeture', o.onClosed)
	end

	function self:close()
		if popup then safely('kill', popup.kill, popup) end
		finish() -- la main est rendue même si kill a échoué
	end

	local function pick(index)
		-- Un clic ou une touche de combat ne doit pas choisir à la place du joueur.
		if self.closed or not o.labels[index] or now() - self.openedAt < (o.guard or 0) then return end
		self:close()
		safely('choix', o.onPick, index)
	end

	local function refresh()
		for i, button in ipairs(buttons) do
			local text = o.plain and o.labels[i] or i .. '. ' .. o.labels[i]
			button:setText(i == self.index and '> ' .. text .. ' <' or text)
		end
	end

	--- @return true si la touche a servi
	local function act(action)
		if self.closed or not action then return false end
		if action == 'confirm' then
			pick(self.index)
		else
			self.index = (self.index - 1 + action) % #buttons + 1
			refresh()
		end
		return true
	end

	local function pressKey(key)
		if o.onKey and not self.closed and o.onKey(key) then return true end
		if KEYS[key] then return act(KEYS[key]) end
		local digit = digitOf(key, #o.labels)
		if self.closed or not digit then return false end
		pick(digit)
		return true
	end

	local ok, err = pcall(function()
		local pad = not inputService:isKeyboard()
		popup = game.createPopup(620, o.title or tr('ds_bonus_title', 'CHOOSE A BONUS'),
			o.hint or pad and tr('ds_bonus_keys_pad', 'D-pad to choose, A to confirm.')
				or tr('ds_bonus_keys', 'Arrows and Enter, or click. Number pad: 1, 2 or 3.'),
			'pixellari24', 'pixellari20', true, nil)
		if not popup then error('popup nil') end
		local original = popup.onKill
		popup.onKill = function(p, ...)
			finish()
			if original then return original(p, ...) end
		end
		popup:setAnimated(false)
		popup:setAlphaTarget(1)
		popup:bringUp(1000)
		for i in ipairs(o.labels) do
			local button = popup:addButton('pixellari20', o.labels[i], function() pick(i) end)
			button:setSkipKillOnClick(true)
			buttons[i] = button
		end
		refresh()
		popup:center()
		frameController:push(popup)
		if popup.isVisible == false and not self.closed then error('fenetre cachee') end
		handler = {
			handleKeyPress = function(_, key) return safely('touche', pressKey, key) end,
			handleKeyRelease = function() return false end,
			-- Les autres boutons de la manette ne font rien tant que l'écran est là.
			onJoyPress = function(_, button) safely('manette', act, PAD[button]) return not self.closed end,
		}
		inputService:addHandler(handler, bonus_window.INPUT_DEPTH)
	end)
	if not ok then
		dlog('impossible : ' .. tostring(err))
		self:close()
	end
	if self.closed then return nil end
	return self
end

return bonus_window
