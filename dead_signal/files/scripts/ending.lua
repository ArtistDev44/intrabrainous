-- DEAD SIGNAL — la fin heureuse d'ANTIDOTE, entre le soin de Steve et l'écran de victoire.
--
-- La carte finit comme avant : la scène ds_soin active la sortie, la sortie appelle
-- game.finishLevel. Cet appel est retenu le temps de montrer l'écran de récit de
-- l'introduction (scripts/intro.lua) avec les tableaux de fin (antidote_data.ending), puis
-- refait avec les mêmes arguments. Écran impossible à ouvrir, panne ou données absentes :
-- l'appel passe quand même, la mission se termine toujours.
--
-- Le compte à rebours de Steve est déjà arrêté (steve_timer.lua, dès la scène ds_soin), et
-- l'écran arrête la partie : ni temps ni infecté ne bouge.
--
-- API du jeu, prouvée dans _reference/api_dump :
--   game/objects/extraction_trigger.lua (trigger) et game/cutscenes/actions/finish_level.lua
--     lisent game.finishLevel au moment de l'appeler : remplacer le champ suffit ;
--   game/game.lua:3070 finishLevel -> worldObject:onFinishLevel, le bilan et la victoire.
local ending = {}

local bonus_window = require('scripts/bonus_window')
local intro = require('scripts/intro')
local log = require('scripts/log')

ending.CURED = 'ds_soin'
ending.PATIENCE = 12 -- s de jeu : au-delà, la victoire vient sans la fin
ending.FADE = 3      -- s : durée laissée au fondu de sortie

local owner = nil   -- le contrôleur, et le monde d'ANTIDOTE pour lequel la fin est armée
local world = nil
local held = nil    -- appel retenu : { args, left, shown }
local done = false  -- la fin de cette partie a été montrée, ou abandonnée
local original, wrapper = nil, nil

local function dlog(msg) log.write('[fin] ' .. tostring(msg)) end

local function cured()
	local ok, seen = pcall(function() return cutscene:hasPlayedCutsceneID(ending.CURED) end)
	return ok and seen and true or false
end

local function lines()
	local ok, data = pcall(require, 'scripts/antidote_data')
	return ok and data.ending or nil
end

--- Refait l'appel du jeu.
local function finish()
	local call = held
	held, done = nil, true
	if call then original(unpack(call.args, 1, call.args.n)) end
end

local function onFinish(...)
	if held then return end -- un second appel pendant la fin : le premier suffit
	local ok, wanted = pcall(function()
		return not done and world ~= nil and game.worldObject == world and cured()
			and lines() ~= nil and #lines() > 0
	end)
	if not (ok and wanted) then return original(...) end
	held = { args = { n = select('#', ...), ... }, left = ending.PATIENCE }
	dlog('victoire retenue')
end

--- Au démarrage d'ANTIDOTE (nouvelle partie ou sauvegarde).
function ending.prepare(controller)
	owner, world, held, done = controller, game.worldObject, nil, false
	-- Une seule fois : reposé par-dessus un autre remplacement, l'appel tournerait en rond.
	if not wrapper and game.finishLevel then
		original = game.finishLevel
		wrapper = onFinish
		game.finishLevel = wrapper
	end
end

--- Une image de jeu : ouvre l'écran dès que rien d'autre n'est affiché, puis rend la victoire.
function ending.update(_, dt)
	local call = held
	if not call then return end
	local ok, err = pcall(function()
		if call.shown then
			-- Partie rendue, un fondu qui ne finit pas ne retient pas la victoire.
			if not intro.isOpen() then call.fade = (call.fade or ending.FADE) - dt end
			if not intro.isShowing() or (call.fade or 1) <= 0 then finish() end
			return
		end
		local player = getPlayerActor()
		-- Mort ou partie rechargée entre-temps : plus de victoire à rendre.
		if not cured() or (player and player:isDead()) then
			held = nil
			return
		end
		call.left = call.left - dt
		if bonus_window.canOpen() then
			call.shown = true
			require('scripts/sewer_story').hush(owner)
			if not intro.show(lines()) then finish() end
		elseif call.left <= 0 then
			dlog('écran abandonné : autre chose est affiché')
			finish()
		end
	end)
	if ok then return end
	dlog('ERREUR, victoire rendue sans la fin : ' .. tostring(err))
	if held == call then
		local passed, failure = pcall(finish)
		if not passed then dlog('victoire ERREUR : ' .. tostring(failure)) end
	end
end

--- Fin de la partie en cours, ou nouveau chargement : rien n'est plus retenu.
function ending.stop()
	owner, world, held, done = nil, nil, nil, false
end

--- La victoire est-elle retenue ?
function ending.isPending() return held ~= nil end

return ending
