-- DEAD SIGNAL — tests/test_dialogue_silence.lua
-- Mode zombie : les dialogues du jeu sont lus sans interface, avec les mêmes rappels
-- et les mêmes événements ; ceux du mod restent ; tout est rendu à l'arrêt.
package.path = '../../files/?.lua;' .. package.path

local failed = 0
local function check(name, ok)
	if ok then print('ok   ' .. name) else failed = failed + 1 print('FAIL ' .. name) end
end

local replacedFamilies = {}
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/zombie_talk'] = { replaced = function(f) return replacedFamilies[f] == true end }
local explained = {}
package.loaded['scripts/hud'] = { message = function(text) explained[#explained + 1] = text end }

local journal, fired, shown = {}, {}, {}
local function note(x) journal[#journal + 1] = x end

events = { fire = function(_, ev, obj) fired[#fired + 1] = ev note('event ' .. ev) end }

-- Un dialogueHandler et des objets dialogue réduits à ce que le module utilise.
local questions, answers = {}, {}
local function question(data)
	data.getAnswers = data.getAnswers or function(q) return q.answers end
	data.getNextQuestion = data.getNextQuestion or function(q) return q.nextQuestion end
	for _, k in ipairs({ 'onStart', 'onFinish', 'onAdvanced', 'postFinish', 'onDialogueBoxFadedOut' }) do
		data[k] = data[k] or function() note(k .. ' ' .. data.id) end
	end
	questions[data.id] = data
end
local function answer(data)
	data.getNextQuestion = function(a) return a.question end
	data.canEndDialogue = function(a) return a.endDialogue end
	data.onPick = data.onPick or function() note('pick ' .. data.id) end
	data.postPickAnswer = function() end
	answers[data.id] = data
end
local function object(id)
	local o = { initialQuestionData = questions[id], pickedAnswers = {} }
	o.setQuestionData = function(self, q) self.questionData = q q.onStart() end
	o.onFinish = function(self) self.questionData.onFinish() end
	o.onDialogueBoxFadedOut = function(self) self.questionData.onDialogueBoxFadedOut() end
	o.getQuestion = function(self) return self.questionData end
	o.clearLastGesture = function() end
	return o
end

dialogueHandler = {
	EVENTS = { FINISHED = 'FINISHED', CLOSED = 'CLOSED', ANSWER_PICKED = 'PICKED',
		STARTED_MOBILE = 'STARTED_M', FINISHED_MOBILE = 'FINISHED_M', CLOSED_MOBILE = 'CLOSED_M' },
	currentDialogueObjects = {}, currentMobileDialogues = {},
	registeredQuestionsByID = questions, registeredAnswersByID = answers,
}
-- le jeu : affiche le premier de la file
function dialogueHandler.attemptStartDialogue(h)
	local o = h.currentDialogueObjects[1]
	if not o then return false end
	h.currentIndex, h.currentDialogue = 1, o
	shown[#shown + 1] = o.initialQuestionData.id
	return true
end
function dialogueHandler.attemptStartMobileDialogue(h)
	local o = h.currentMobileDialogues[1]
	if not o then return false end
	h.currentMobileIndex, h.currentMobileDialogue = 1, o
	shown[#shown + 1] = o.initialQuestionData.id
	return true
end
local function add(id)
	local o = object(id)
	table.insert(dialogueHandler.currentDialogueObjects, o)
	if not dialogueHandler.currentDialogue then dialogueHandler:attemptStartDialogue() end
	return o
end
local function addMobile(id)
	local o = object(id)
	o.questionData = o.initialQuestionData
	table.insert(dialogueHandler.currentMobileDialogues, o)
	if not dialogueHandler.currentMobileDialogue then dialogueHandler:attemptStartMobileDialogue() end
	return o
end

-- talkText : familles et héritage comme talk_text.lua
local function family(id)
	local f = { id = id }
	f.mtindex = { __index = f }
	setmetatable(f, { __index = { getCanDisplay = function() return true end } })
	return f
end
talkText = { registeredByID = { swear = family('swear'), ds_line = family('ds_line'), fight = family('fight') } }
replacedFamilies[talkText.registeredByID.fight] = true
local function canShow(id)
	local bubble = setmetatable({}, talkText.registeredByID[id].mtindex)
	return bubble:getCanDisplay({})
end
getPlayerActor = function() return nil end
game = { worldObject = { getNPCs = function() return {} end } }

local silence = require('scripts/dialogue_silence')

local function run(n) for _ = 1, n or 100 do silence.update(true, 0.1) end end
local function has(x) for _, v in ipairs(journal) do if v == x then return true end end return false end
local function count(x) local n = 0 for _, v in ipairs(journal) do if v == x then n = n + 1 end end return n end

question({ id = 'a', answers = { 'go' } })
question({ id = 'b', answers = { 'done' } })
answer({ id = 'go', question = 'b' })
answer({ id = 'done', endDialogue = true })
question({ id = 'choice', answers = { 'spare', 'kill' } })
answer({ id = 'spare', endDialogue = true })
answer({ id = 'kill', endDialogue = true })
question({ id = 'menu', answers = { 'ask', 'bye' } })
question({ id = 'reply', nextQuestion = nil, answers = { 'back' } })
answer({ id = 'ask', question = 'reply' })
answer({ id = 'back', returnToBeginning = true })
answer({ id = 'bye', endDialogue = true })
question({ id = 'm1', nextQuestion = 'm2' })
question({ id = 'm2' })
question({ id = 'loop', nextQuestion = 'loop' })
question({ id = 'boom', onStart = function() error('x') end, onFinish = function() error('y') end })
question({ id = 'ds_soin_1', answers = { 'done' } })

local original = dialogueHandler.attemptStartDialogue
silence.update(false, 0.1)
check('mode normal : rien n\'est remplacé', dialogueHandler.attemptStartDialogue == original
	and canShow('swear'))

silence.start()
add('a')
check('rien à l\'écran à l\'ajout', #shown == 0 and dialogueHandler.currentDialogue == nil)
silence.update(true, 0.1)
check('dialogue en cours connu du jeu', dialogueHandler.currentDialogue ~= nil)
silence.update(true, 0.1)
check('une réplique par pas', count('event PICKED') == 1 and not has('event CLOSED'))
run()
check('rappels de progression', has('onStart a') and has('pick go') and has('onStart b') and has('pick done')
	and has('onFinish b') and has('onDialogueBoxFadedOut b') and has('postFinish b'))
check('événements de fin', has('event FINISHED') and has('event CLOSED'))
check('file vidée', #dialogueHandler.currentDialogueObjects == 0 and not dialogueHandler.currentDialogue
	and #shown == 0)

journal = {}
add('choice') run()
check('choix : la première réponse', has('pick spare') and not has('pick kill') and has('event CLOSED'))

journal = {}
add('menu') run()
check('un menu qui revient au début se termine', has('pick ask') and has('pick back') and has('pick bye')
	and count('pick ask') == 1 and has('event CLOSED'))

journal = {}
add('loop') run(silence.MAX_STEPS + 10)
check('une boucle est fermée', has('event CLOSED'))

journal = {}
add('boom') run()
check('un rappel en erreur ne bloque pas', has('event CLOSED') and #dialogueHandler.currentDialogueObjects == 0)

journal = {}
addMobile('m1') run()
check('appel : lu sans écran', #shown == 0 and has('event STARTED_M') and has('onFinish m2')
	and has('event FINISHED_M') and has('event CLOSED_M') and #dialogueHandler.currentMobileDialogues == 0)

journal = {}
add('ds_soin_1')
check('dialogue du mod affiché', shown[#shown] == 'ds_soin_1')
run()
check('dialogue du mod laissé au joueur', dialogueHandler.currentDialogue ~= nil and not has('pick done'))
dialogueHandler.currentDialogueObjects, dialogueHandler.currentDialogue, dialogueHandler.currentIndex = {}, nil, nil

shown = {}
add('a') silence.update(true, 0.1)
dialogueHandler.currentDialogueObjects, dialogueHandler.currentDialogue = {}, nil -- remise à zéro du jeu
journal = {}
run()
check('remise à zéro : on abandonne', #journal == 0)

check('bulles du jeu muettes', canShow('swear') == false)
check('bulles du mod gardées', canShow('ds_line') == true and canShow('fight') == true)
talkText.registeredByID.map = family('map')
run(20)
check('famille ajoutée après coup muette aussi', canShow('map') == false)

local asked = 0
silence.update(false, 0.1)
dialogueHandler.addMobileDialogue = function() asked = asked + 1 end
local ownAdd = dialogueHandler.addMobileDialogue
silence.update(true, 0.1)
dialogueHandler.addMobileDialogue(dialogueHandler, 'bandages_max_heal_count')
check('bandage refusé : le mod dit pourquoi', #explained == 1 and asked == 0)
dialogueHandler.addMobileDialogue(dialogueHandler, 'autre')
check('les autres appels suivent leur chemin', asked == 1)
silence.update(false, 0.1)
check('rendu à l\'arrêt', dialogueHandler.attemptStartDialogue == original and canShow('swear')
	and rawget(talkText.registeredByID.swear, 'getCanDisplay') == nil)

if failed > 0 then print(failed .. ' echec(s)') os.exit(1) end
print('test_dialogue_silence : OK')
