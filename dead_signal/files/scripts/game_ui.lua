-- DEAD SIGNAL — parler et prévenir avec les éléments du jeu, sans panneau maison.
--
-- speak() : le petit cadre à portrait des appels du jeu (dialogue_mobile.lua), comme
-- scripts/radio.lua sur ANTIDOTE. notify() : la notification d'événement du HUD du jeu.
--
-- API (désassemblage, _reference/api_dump/game) :
--   dialogueHandler.registerQuestion(data)            dialogue_handler.lua:271 (point)
--   dialogueHandler:addCharacterName(id, clé, texte)  :1058
--   dialogueHandler:addMobileDialogue(id)             :1018 (rien en cinématique ou mort)
--   dialogueHandler:isMobileDialogueActive()          :700
--   game.createHUDEventNotifier(haut, bas, quad)      hud_event_notifier.lua:126, qui
--     mesure la largeur des deux textes et compte les lignes de celui du bas.
-- La sauvegarde du jeu garde le dialogue affiché et le reconstruit par son identifiant
-- (dialogue_handler.lua:1127 et 1161) : register() doit donc avoir lieu au lancement.
local game_ui = {}

local log = require('scripts/log')

game_ui.ICON = 'hud_pickup_key' -- quad du jeu, celui du trousseau (scripts/hud.lua)
game_ui.WRAP = 46               -- caractères par ligne d'une notification

-- « protag » est le nom de Steve pour le jeu, « protag2 » celui de Sean (recit.py d'ANTIDOTE).
game_ui.WHO = {
	steve = { nameID = 'protag', image = 'portrait_steve2', hurt = 'portrait_steve3' },
	sean = { nameID = 'protag2', image = 'portrait_sean' },
	radio = { nameID = 'ds_sd_radio', image = 'portrait_news_reporter', key = 'ds_sd_who_radio', name = 'Radio' },
	soldier = { nameID = 'ds_sd_soldier', image = 'portrait_kidnappers_victim', key = 'ds_sd_who_soldier',
		name = 'Soldier' },
}

local named, reported = {}, {}

local function fail(what, err)
	local msg = what .. ' ERREUR : ' .. tostring(err)
	if not reported[msg] then
		reported[msg] = true
		pcall(log.write, '[ui] ' .. msg)
	end
end

--- Déclare (ou met à jour) une réplique. @return vrai si le jeu la connaît
function game_ui.register(id, who, text, hurt)
	local ok, done = pcall(function()
		if not (dialogueHandler and dialogueHandler.registerQuestion) then return false end
		local c = game_ui.WHO[who] or game_ui.WHO.sean
		if c.key and not named[c.nameID] and dialogueHandler.addCharacterName then
			dialogueHandler:addCharacterName(c.nameID, c.key, c.name)
			named[c.nameID] = true
		end
		local image = hurt and c.hurt or c.image
		local question = dialogueHandler.registeredQuestionsByID and dialogueHandler.registeredQuestionsByID[id]
		if question then
			question.text, question.image, question.nameID = text, image, c.nameID
		else
			dialogueHandler.registerQuestion({ id = id, text = text, image = image, nameID = c.nameID,
				answers = { 'generic_continue' }, oneTime = false })
		end
		return true
	end)
	if not ok then fail('dialogue ' .. tostring(id), done) end
	return ok and done == true
end

--- @return vrai si le cadre du jeu a pris la réplique ; faux : à montrer autrement
function game_ui.speak(id, who, text, hurt)
	if not game_ui.register(id, who, text, hurt) then return false end
	local ok, taken = pcall(function() return dialogueHandler:addMobileDialogue(id) end)
	if not ok then fail('parole ' .. tostring(id), taken) end
	return ok and taken and true or false
end

--- Une réplique est-elle à l'écran ?
function game_ui.talking()
	local ok, active = pcall(function() return dialogueHandler:isMobileDialogueActive() end)
	return ok and active and true or false
end

--- Coupe les lignes aux espaces (les accents comptent double : sans importance ici).
function game_ui.wrap(text, width)
	local lines, line = {}, ''
	for word in tostring(text):gmatch('%S+') do
		if line ~= '' and #line + #word + 1 > (width or game_ui.WRAP) then
			lines[#lines + 1], line = line, word
		else
			line = line == '' and word or line .. ' ' .. word
		end
	end
	lines[#lines + 1] = line
	return table.concat(lines, '\n')
end

--- La notification du HUD du jeu ; à défaut, le message du mod.
function game_ui.notify(title, body)
	-- Mode Zombie : pas d'encart à icône, le message discret du mod.
	local asked, quiet = pcall(function()
		local hud = require('scripts/hud')
		if not (hud.isZombie and hud.isZombie()) then return false end
		hud.message(body and (tostring(title) .. ' — ' .. game_ui.wrap(body)) or game_ui.wrap(title), 5)
		return true
	end)
	if asked and quiet then return true end
	local ok = pcall(function()
		game.createHUDEventNotifier(tostring(title), body and game_ui.wrap(body) or '', game_ui.ICON)
	end)
	if ok then return true end
	local shown, err = pcall(function()
		require('scripts/hud').message(body and (title .. ' — ' .. body) or title, 4)
	end)
	if not shown then fail('notification', err) end
	return shown
end

return game_ui
