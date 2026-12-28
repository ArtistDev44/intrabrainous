-- DEAD SIGNAL — ce que disent Sean et Steve pendant la partie, sur ANTIDOTE seulement.
--
-- Deux sortes de répliques, dites au calme seulement (aucun zombie en chasse) :
--   les remarques de Sean sur ce qui l'attend, une par étape du chemin, dites près d'elle ;
--   les appels de Steve à la radio.
-- Le dialogue est celui des appels du jeu (dialogue_mobile.lua) : un petit cadre avec
-- portrait, en haut à gauche, qui avance seul. Une cinématique, elle, cacherait le HUD,
-- ferait disparaître la flèche de guidage et arrêterait le joueur (cutscene.lua, start).
-- Les étapes sont des scènes du jeu muettes (tools/map_antidote/recit.py) : elles
-- finissent d'elles-mêmes en une image, et le jeu retient qu'elles sont passées.
-- Toute scène qui démarre ferme pourtant le petit cadre (cutscene.lua:390) : pour les
-- étapes seulement, keepTalking l'en empêche, et la phrase en cours continue.
-- Le jeu retient et sauvegarde aussi les dialogues déjà joués (dialogue_handler.lua,
-- addMobileDialogue et save) : rien n'est ajouté à une sauvegarde.
-- Textes et lieux : tools/map_antidote/recit.py, écrits dans la carte et antidote_data.lua.
local radio = {}

local antidote = require('scripts/antidote')
local bonus_window = require('scripts/bonus_window')
local config = require('scripts/config')
local intro = require('scripts/intro')
local log = require('scripts/log')

radio.FOUND = 'ds_antidote' -- scène après laquelle Steve ne répond plus
radio.CURED = 'ds_soin'     -- scène de fin : après elle, plus rien à dire
radio.PERIOD = 0.25         -- s entre deux contrôles
-- Notée parmi les scènes passées, que le jeu sauvegarde : la sauvegarde de l'antidote est faite.
radio.SAVED = 'ds_antidote_sauve'
radio.MUTE = {} -- étapes sans remarque : elles ne coupent pas la parole non plus

--- @param data antidote_data : radio (appels, back = après l'antidote) et thoughts (remarques,
-- scene = étape passée), dans l'ordre du chemin. Chacun : id = premier dialogue, x0, y0,
-- x1, y1 = lieu (px).
function radio.new(data)
	return setmetatable({ calls = data.radio, thoughts = data.thoughts,
		calm = config.radio.thoughtCalm }, -- rien ne chasse au départ
		{ __index = radio })
end

local gameStart -- cutscene.state.start du jeu, tant que le nôtre est posé

--- Une étape qui passe ne coupe plus la parole. Déclencheurs (cutscene_trigger.lua:124)
-- et objectifs (objective_task.lua, cutsceneOnFinish) démarrent leur scène par
-- cutscene.state:start (cutscene_state.lua:88), qui ferme le cadre avant de revenir :
-- removeMobileDialogues n'est donc neutralisé que pendant cet appel.
local function keepTalking(thoughts)
	if gameStart then return end
	local steps, start = {}, cutscene.state.start
	for _, thought in ipairs(thoughts) do steps[thought.scene] = true end
	for _, id in ipairs(radio.MUTE) do steps[id] = true end
	gameStart = start
	cutscene.state.start = function(state, id)
		if not steps[id] then return start(state, id) end
		local remove = dialogueHandler.removeMobileDialogues
		dialogueHandler.removeMobileDialogues = function() end
		local ok, err = pcall(start, state, id)
		dialogueHandler.removeMobileDialogues = remove
		if not ok then error(err, 0) end
	end
end

--- Rend au jeu son démarrage de scène, en quittant la carte (controller:teardownMode).
function radio.stop()
	if gameStart then cutscene.state.start, gameStart = gameStart, nil end
end

--- Le joueur est-il à `range` px au plus du lieu de cette parole ? 0 = dedans.
local function near(line, px, py, range)
	return math.max(line.x0 - px, 0, px - line.x1) ^ 2 + math.max(line.y0 - py, 0, py - line.y1) ^ 2 <= range ^ 2
end

--- Un zombie éveillé chasse le joueur, assez près pour le gêner. Les endormis et les
-- zombies aux aguets, non : ni un zombie coincé à l'autre bout de la carte.
function radio.hunted(owner, px, py)
	for _, z in ipairs(owner.zombies) do
		if z.actor and not owner:isDormantZombie(z) then
			local x, y = z.actor:getCenter()
			if (x - px) ^ 2 + (y - py) ^ 2 <= config.radio.hunt ^ 2 then return true end
		end
	end
	return false
end

--- Dernier lieu d'appel atteint. Un appel manqué est abandonné dès que le suivant est joué.
function radio:reached(px, py, found)
	for i = #self.calls, 1, -1 do
		local call = self.calls[i]
		if dialogueHandler:getDialoguePlayed(call.id) then return nil end
		if (call.back == true) == found and near(call, px, py, 0) then return call end
	end
end

--- Remarque à faire : celle de la dernière étape passée, si elle n'a pas été dite.
-- Une étape dépassée pendant un combat n'est plus commentée : ce serait trop tard.
function radio:thought()
	for i = #self.thoughts, 1, -1 do
		local thought = self.thoughts[i]
		if cutscene:hasPlayedCutsceneID(thought.scene) then
			return not dialogueHandler:getDialoguePlayed(thought.id) and thought or nil
		end
	end
end

--- L'unique sauvegarde automatique d'ANTIDOTE, à la prise de l'antidote : le même appel que
-- la fin d'une cinématique du jeu (cutscene.lua:732). Celle du début de niveau est coupée
-- par bootstrap.lua. Fait au calme, jamais en plein combat.
function radio.checkpoint()
	local ok, err = pcall(function()
		local name = _T('CUTSCENE_SAVE_NAME', '${MAPNAME} - Start')
			:gsub('%${MAPNAME}', (tostring(game.worldObject:getSavePrefix()):gsub('%%', '%%%%')))
		game.beginSaving(game.getSaveFileName(name), false, nil, true)
	end)
	if not ok then log.write('[DS] sauvegarde ERREUR : ' .. tostring(err)) end
end

function radio:step(owner, elapsed)
	local player = getPlayerActor()
	local px, py = owner:getPlayerPos()
	-- L'écran d'introduction s'ouvre dès que canOpen répond oui (intro.update passe avant
	-- nous dans controller.lua) : Sean ne parle donc jamais avant lui.
	if not px or owner:isPlayerDead() or game.savingGame or intro.isOpen() or not bonus_window.canOpen()
		or cutscene:hasPlayedCutsceneID(radio.CURED) then return end
	-- Le silence après la horde des égouts (scripts/sewer_finale.lua) : personne ne parle.
	local talking = dialogueHandler:isMobileDialogueActive() or (owner.sewerFinale and owner.sewerFinale.quiet)
	if self.onAir and not talking then
		self.onAir = false
		sound:play('radio_off', player)
	end
	local found = cutscene:hasPlayedCutsceneID(radio.FOUND) and true or false
	local call = self:reached(px, py, found) or self.due
	if call and (call.back == true) ~= found then call = nil end
	self.due = call
	self.calm = radio.hunted(owner, px, py) and 0 or self.calm + elapsed
	-- La sauvegarde d'abord, quelles que soient les remarques en attente.
	if found and not cutscene:hasPlayedCutsceneID(radio.SAVED) then
		if talking or self.calm < config.radio.thoughtCalm then return end
		cutscene:addPlayedCutsceneID(radio.SAVED)
		radio.checkpoint()
		return -- la partie s'enregistre en fin d'image : Sean parle au contrôle d'après
	end
	-- Sean d'abord : sa remarque dit où aller. L'appel de Steve attend son tour.
	local thought = self:thought()
	if thought then
		if talking or self.calm < config.radio.thoughtCalm then return end
		if near(thought, px, py, config.radio.range) then
			dialogueHandler:addMobileDialogue(thought.id)
			return
		end
	end
	if not call or talking or self.calm < config.radio.calm or not near(call, px, py, config.radio.range) then return end
	self.due = nil
	if dialogueHandler:addMobileDialogue(call.id) then
		self.onAir = true
		sound:play('radio_on', player)
	end
end

--- Un contrôle, sous pcall : une panne coupe la radio, jamais la partie.
local function check(owner, elapsed)
	if not owner.radio.run then
		local data = require('scripts/antidote_data')
		keepTalking(data.thoughts)
		owner.radio.run = radio.new(data)
	end
	owner.radio.run:step(owner, elapsed)
end

--- Une image de jeu. owner : le contrôleur, qui oublie owner.radio à chaque chargement.
function radio.update(owner, dt)
	if not (config.radio.enabled and antidote.isMap(owner.currentMapID)) then return end
	owner.radio = owner.radio or { elapsed = 0 }
	local state = owner.radio
	state.elapsed = state.elapsed + dt
	if state.failed or state.elapsed < radio.PERIOD then return end
	local ok, err = pcall(check, owner, state.elapsed)
	state.elapsed = 0
	if not ok then
		state.failed = true
		radio.stop()
		log.write('[DS] radio ERREUR, abandonnée : ' .. tostring(err))
	end
end

return radio
