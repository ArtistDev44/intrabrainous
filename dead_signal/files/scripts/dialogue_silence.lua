-- DEAD SIGNAL — en mode zombie, les dialogues du jeu d'origine sont lus à la place du
-- joueur, sans rien à l'écran : ni boîte, ni appel radio, ni bulle, ni son.
--
-- Rien n'est annulé. Chaque dialogue suit le chemin qu'il suivrait si le joueur le
-- lisait, avec les mêmes rappels et les mêmes événements, car des cartes de campagne
-- attendent sa fin (porte, objectif, fin de niveau). Seuls l'affichage et le son manquent.
-- Les dialogues du mod (identifiants « ds_ ») restent tels quels.
--
-- API du jeu (_reference/api_dump/game/, lignes du code source) :
--   dialogueHandler : addDialogue (928) et addMobileDialogue (1018) rangent le dialogue
--     puis appellent attemptStartDialogue (794) ou attemptStartMobileDialogue (843), les
--     seuls à créer l'interface. Ce sont les deux fonctions remplacées.
--   dialogue (dialogue.lua) : setQuestionData (268 ; 3e argument : sans interface),
--     onPickAnswer (599 ; mobile 87), onFinish (654), onDialogueBoxFadedOut (583).
--     Ses fonctions qui touchent à la boîte de texte (finish, 591) ne sont pas appelées.
--   finishDialogue (955) et onFinishDialogue (875) : ordre des événements repris ici.
--   cutscenes/actions/dialogue_action.lua : la cinématique attend CLOSED, STARTED_MOBILE
--     ou, par section, ANSWER_PICKED : une seule réplique est donc lue par pas.
--   talkText.registeredByID[id].getCanDisplay (106) : faux, actor:attemptTalk (actor.lua,
--     2147) n'affiche pas la bulle ; la cinématique « texte parlé » continue quand même.
local silence = {}

local log = require('scripts/log')
local zombie_talk = require('scripts/zombie_talk')
local hud = require('scripts/hud')

silence.STEP = 0.05     -- s entre deux répliques : la cinématique a le temps de suivre
silence.RESCAN = 1      -- s entre deux recherches de nouvelles familles de phrases
silence.MAX_STEPS = 300 -- répliques : au-delà, un menu tourne en rond, on ferme

local state -- nil : rien de remplacé

local function dlog(msg) log.write('[DS] dialogues : ' .. tostring(msg)) end

--- Appel protégé : une erreur d'un rappel du jeu ne doit pas bloquer la suite.
local function try(label, fn, ...)
	local ok, a = pcall(fn, ...)
	if ok then return a end
	dlog(label .. ' ERREUR : ' .. tostring(a))
end

--- Appelle object:name(...) s'il existe.
local function call(object, name, ...)
	if object and object[name] then return try(name, object[name], object, ...) end
end

local function fire(name, ...)
	local event = dialogueHandler.EVENTS and dialogueHandler.EVENTS[name]
	if event then try(name, events.fire, events, event, ...) end
end

--- Dialogue du mod (ANTIDOTE) : on n'y touche pas.
function silence.isOurs(id)
	return type(id) == 'string' and id:sub(1, 3) == 'ds_'
end

local function original(dialogueObject)
	if not dialogueObject then return false end
	local data = dialogueObject.initialQuestionData
	return not silence.isOurs(data and data.id)
end

-- ---------------------------------------------------------------------------
-- Lecture d'une réplique
-- ---------------------------------------------------------------------------

--- La réponse qu'un joueur donnerait : la première proposée pas encore choisie (les
-- menus reviennent au début), sinon la première qui ferme le dialogue.
local function pickAnswer(obj, question)
	local ids = call(question, 'getAnswers', obj)
	if not ids or #ids == 0 then return nil end
	local registry = dialogueHandler.registeredAnswersByID or {}
	for _, id in ipairs(ids) do
		if not (obj.pickedAnswers and obj.pickedAnswers[id]) and registry[id] then return id, registry[id] end
	end
	for _, id in ipairs(ids) do
		if registry[id] and call(registry[id], 'canEndDialogue', obj) then return id, registry[id] end
	end
end

--- Passe à la réplique suivante. @return false quand le dialogue est fini
local function advance(obj, mobile)
	local question = obj.questionData
	if not question then return false end
	local questionID = question.id
	call(question, 'onAdvanced')
	local answerID, answer = pickAnswer(obj, question)
	local nextID
	if answer then
		if mobile then call(answer, 'onPick', obj, questionID) end
		nextID = call(answer, 'getNextQuestion', obj)
	end
	nextID = nextID or call(question, 'getNextQuestion', obj) or question.nextID
	if answer and not mobile then call(answer, 'onPick', obj, questionID) end
	local nextQuestion = nextID and dialogueHandler.registeredQuestionsByID[nextID]
	local ends = answer and not mobile and call(answer, 'canEndDialogue', obj)
	local goesOn = true
	if nextQuestion and not ends then
		call(obj, 'setQuestionData', nextQuestion, answerID, not mobile or nil)
	elseif not ends and answer and answer.returnToBeginning then
		call(obj, 'setQuestionData', obj.initialQuestionData, nil, not mobile or nil)
	else
		goesOn = false
	end
	if answer then
		call(answer, 'postPickAnswer', questionID)
		if obj.pickedAnswers then obj.pickedAnswers[answerID] = true end
		if not mobile then fire('ANSWER_PICKED', obj, questionID) end
	end
	return goesOn
end

-- ---------------------------------------------------------------------------
-- Les deux files du jeu : dialogues plein écran et appels en coin d'écran
-- ---------------------------------------------------------------------------

local KINDS = {
	modal = { list = 'currentDialogueObjects', current = 'currentDialogue', index = 'currentIndex' },
	mobile = { list = 'currentMobileDialogues', current = 'currentMobileDialogue',
		index = 'currentMobileIndex', mobile = true },
}

--- Fin d'un dialogue, dans l'ordre du jeu.
local function close(kind, obj)
	local list = dialogueHandler[kind.list]
	obj.finished = true
	call(obj, 'clearLastGesture')
	if kind.mobile then
		call(obj, 'onFinish')
		fire('FINISHED_MOBILE', obj)
	else
		fire('FINISHED', obj)
		call(obj, 'onDialogueBoxFadedOut')
		call(obj, 'onFinish')
	end
	for i = #list, 1, -1 do
		if list[i] == obj then table.remove(list, i) end
	end
	dialogueHandler[kind.current] = nil
	if #list == 0 then fire(kind.mobile and 'CLOSED_MOBILE' or 'CLOSED') end
	-- un rappel a pu en ouvrir un autre : postFinish vient après, comme dans le jeu
	if not kind.mobile then call(call(obj, 'getQuestion'), 'postFinish') end
	-- un dialogue du mod attendait derrière : le jeu l'affiche normalement
	if list[1] and not original(list[1]) then
		local start = kind.mobile and 'attemptStartMobileDialogue' or 'attemptStartDialogue'
		call(dialogueHandler, start)
	end
end

--- Un pas sur une file. `run` : ce qu'on lit en ce moment.
local function step(kind, run, dt)
	local list = dialogueHandler[kind.list]
	if not list then return end
	local obj = run.obj
	if obj and dialogueHandler[kind.current] ~= obj then
		run.obj, obj = nil, nil -- le jeu a tout remis à zéro (cinématique passée, chargement)
	end
	if not obj then
		local head = list[1]
		-- un dialogue déjà à l'écran (index posé) reste au joueur
		if dialogueHandler[kind.current] or dialogueHandler[kind.index] or not original(head) then return end
		run.obj, run.wait, run.count, run.done = head, silence.STEP, 0, false
		dialogueHandler[kind.current] = head
		-- la file des appels a déjà sa première réplique (dialogue_mobile.lua, init)
		if kind.mobile then
			fire('STARTED_MOBILE', head)
		else
			head._handleGesture = function() end -- ni geste ni mouvement de caméra
			call(head, 'setQuestionData', head.initialQuestionData, nil, true)
		end
		return
	end
	run.wait = run.wait - dt
	if run.wait > 0 then return end
	run.wait = silence.STEP
	if run.done or run.count >= silence.MAX_STEPS then
		run.obj = nil
		close(kind, obj)
		return
	end
	run.count = run.count + 1
	run.done = not advance(obj, kind.mobile)
end

-- ---------------------------------------------------------------------------
-- Bulles au-dessus des personnages
-- ---------------------------------------------------------------------------

--- Phrases du mod : les siennes, et les familles que zombie_talk remplace.
local function ownLine(family, id)
	return silence.isOurs(id) or zombie_talk.replaced(family)
end

local function muteFamilies()
	if not talkText then return end
	for id, family in pairs(talkText.registeredByID or {}) do
		if not state.families[family] then
			local previous = rawget(family, 'getCanDisplay')
			local display = family.getCanDisplay
			state.families[family] = { previous = previous }
			family.getCanDisplay = function(bubble, actor)
				if ownLine(family, id) and display then return display(bubble, actor) end
				return false
			end
		end
	end
end

--- Ferme la bulle du jeu déjà ouverte (sauvegarde chargée).
local function hush(actor)
	local bubble = actor and actor.isTalking and actor:isTalking() and actor.talkTextObject
	local family = bubble and talkText.registeredByID[bubble.id]
	if family and not ownLine(family, bubble.id) then actor:removeTalkText() end
end

-- ---------------------------------------------------------------------------
-- Activation
-- ---------------------------------------------------------------------------

local function replace(name, kind)
	local previous = dialogueHandler[name]
	if type(previous) ~= 'function' then return end
	state.hooks[name] = previous
	dialogueHandler[name] = function(handler, ...)
		local list = handler[kind.list]
		if not handler[kind.index] and list and original(list[1]) then return false end
		return previous(handler, ...)
	end
end

-- Un bandage refusé s'explique par une réplique du jeu (objects/bandage.lua) : le mod dit
-- la raison à sa place, sinon rien ne se passe et le joueur ne sait pas pourquoi.
silence.REFUSALS = {
	bandages_max_health = { 'ds_heal_full', 'You are not hurt' },
	bandages_max_health_potential = { 'ds_heal_pending', 'Your bandages are still working' },
	bandages_max_heal_count = { 'ds_heal_limit', 'Bandages no longer help: find a medkit' },
}

local function explainRefusals()
	local previous = dialogueHandler.addMobileDialogue
	if type(previous) ~= 'function' then return end
	state.hooks.addMobileDialogue = previous
	dialogueHandler.addMobileDialogue = function(handler, id, ...)
		local reason = silence.REFUSALS[id]
		if not reason then return previous(handler, id, ...) end
		local ok, text = pcall(_T, reason[1], reason[2])
		try('refus de bandage', hud.message, ok and text or reason[2], 2.5)
	end
end

--- Fait taire le jeu. Sans effet si c'est déjà fait.
function silence.start()
	if state or not dialogueHandler then return false end
	state = { hooks = {}, families = {}, modal = {}, mobile = {}, rescan = silence.RESCAN }
	replace('attemptStartDialogue', KINDS.modal)
	replace('attemptStartMobileDialogue', KINDS.mobile)
	explainRefusals()
	try('bulles', muteFamilies)
	try('bulles ouvertes', function()
		if not talkText then return end
		hush(getPlayerActor())
		for _, npc in ipairs(game.worldObject:getNPCs()) do hush(npc) end
	end)
	return true
end

--- Rend au jeu ses dialogues.
function silence.stop()
	if not state then return end
	for name, previous in pairs(state.hooks) do dialogueHandler[name] = previous end
	for family, saved in pairs(state.families) do family.getCanDisplay = saved.previous end
	for key, kind in pairs(KINDS) do
		local obj = state[key].obj
		if obj and dialogueHandler[kind.current] == obj then dialogueHandler[kind.current] = nil end
	end
	state = nil
end

--- Une image de jeu. `zombie` : le mode zombie est-il effectif ?
function silence.update(zombie, dt)
	if not zombie then return silence.stop() end
	silence.start()
	if not state then return end
	try('plein écran', step, KINDS.modal, state.modal, dt)
	try('appel', step, KINDS.mobile, state.mobile, dt)
	state.rescan = state.rescan - dt
	if state.rescan <= 0 then
		state.rescan = silence.RESCAN
		try('bulles', muteFamilies)
	end
end

return silence
