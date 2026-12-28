-- DEAD SIGNAL — ce qui se dit pendant les combats (scripts/zombie_talk.lua).
--
-- Réels ici (bytecode extrait) : les 211 familles de phrases du jeu (talk_text), sa
-- traduction (translation) avec les onze langues de localization/, et les bulles des
-- personnages (actor : attemptTalk, updateTalkText, removeTalkText, save, load).
-- Imités : le dessin des bulles, le monde, les zombies, les cinématiques.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/talk_text/talk_text.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
local zombie_talk = require('scripts/zombie_talk')
local config = require('scripts/config')
local log = require('scripts/log')
package.path = package.path .. ';' .. ROOT .. '?.lua'

-- ---------------------------------------------------------------------------
-- Environnement : tout global absent devient un objet inerte, nul en calcul
-- ---------------------------------------------------------------------------
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return nil end
local function number(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow' }) do meta[op] = number end
function meta.__unm() return 0 end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end

local realRequire = require
_G.require = function(name)
	if name:find('^localization/zombie_talk') then return realRequire(name) end
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD = true
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
realRequire('engine/extramath')
realRequire('engine/extratable')
rawset(string, 'utf8', { len = function(s) return select(2, s:gsub('[^\128-\191]', '')) end })

-- Les langues du jeu, puis ses familles de phrases : dans l'ordre de son démarrage.
local LANGUAGES = { 'en', 'fr', 'ger', 'spa', 'ptbr', 'pl', 'ru', 'tr', 'cn', 'cns', 'jp', 'kr' }
love.filesystem.getDirectoryItems = function() return {} end
-- Déclare aussi les langues (localization/load_order). Sa toute dernière étape demande
-- sa langue à Windows (translation.lua:421) : elle échoue ici, tout le reste est en place.
pcall(realRequire, 'engine/translation')
_G._T = translation.get
for _, language in ipairs(LANGUAGES) do
	if language ~= 'en' then realRequire('localization/' .. language) end
end
translation.currentLanguage = 'fr'
package.preload['game/talk_text/talk_text_renderer'] = function() return {} end
realRequire('game/talk_text/talk_text')
local bubbles, spoken = {}, {} -- bulle affichée de chacun ; tout ce qui a été dit
talkText.renderer = {
	addTalker = function(_, who, text)
		bubbles[who] = text
		spoken[#spoken + 1] = { who = who, text = text }
	end,
	removeTalker = function(_, who) bubbles[who] = nil end,
}
pcall(realRequire, 'game/actor')
_G.print = function() end

-- ---------------------------------------------------------------------------
-- Le monde
-- ---------------------------------------------------------------------------
local player, npcs, owner, story, journal
local FAMILY = talkText.registeredByID
local avatar = { save = function() end, load = function() end }

local function person(x)
	return setmetatable({ x = x or 0, y = 0, avatar = avatar, talkCooldowns = {}, talkCooldownsMap = {},
		facts = {}, seen = true,
		setID = function() end, getVisible = function() return true end,
		getInLOS = function(self) return self.seen end,
		getCenter = function(self) return self.x, self.y end,
		setVirtualHeight = function() end, saveItems = function() end, loadItems = function() end,
		setAnimVariant = function() end },
		{ __index = actor })
end

local function zombie(x, category)
	return { actor = person(x), category = category or 'normal' }
end

_G.getPlayerActor = function() return player end
game.worldObject = { getNPCs = function() return npcs end }
cutscene.state = { getCutscene = function() return story == 'scène' and {} or nil end }
dialogueHandler.isActive = function() return story == 'dialogue' end
dialogueHandler.isMobileDialogueActive = function() return story == 'radio' end
log.write = function(line) journal[#journal + 1] = line end

local function test(name, fn)
	T.test(name, function()
		zombie_talk.stop()
		if player and player:isTalking() then player:removeTalkText() end
		translation.currentLanguage = 'fr'
		player, npcs, story, journal, bubbles = person(), {}, nil, {}, {}
		owner = { zombies = {}, isDormantZombie = function(_, z) return z.dormant == true end,
			getPlayerPos = function() return player.x, player.y end, isPlayerDead = function() return false end }
		fn()
		zombie_talk.stop()
	end)
end

--- Fait passer le temps ; rend les phrases dites par le joueur, dans l'ordre.
local function play(seconds, each)
	spoken = {}
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do
		if each then each() end
		zombie_talk.update(owner, 0.05)
		player:updateTalkText(0.05)
	end
	local said = {}
	for _, bubble in ipairs(spoken) do if bubble.who == player then said[#said + 1] = bubble.text end end
	return said
end

local function within(line, group)
	for _, known in ipairs(zombie_talk.lines(group)) do if known == line then return true end end
	return false
end

--- Instantané de toutes les familles du jeu.
local function snapshot()
	local all = {}
	for id, family in pairs(FAMILY) do
		all[id] = { rawget(family, 'text'), rawget(family, 'textLengths'), rawget(family, 'textBuffer'),
			type(family.text) == 'table' and table.concat(family.text, '|') or tostring(family.text) }
	end
	return all
end

-- ---------------------------------------------------------------------------
-- Remplacement
-- ---------------------------------------------------------------------------
test('chaque famille visée existe dans le jeu, et une seule fois', function()
	local seen = {}
	for group, ids in pairs(zombie_talk.GROUPS) do
		for _, id in ipairs(ids) do
			T.assertTrue(rawget(FAMILY, id) ~= nil, group .. ' : ' .. id .. ' inconnue du jeu')
			T.assertFalse(seen[id], id .. ' dans deux groupes')
			seen[id] = true
		end
	end
end)

test('les phrases parlent des zombies, avec la durée de leur longueur', function()
	T.assertTrue(zombie_talk.start())
	for group, ids in pairs(zombie_talk.GROUPS) do
		for _, id in ipairs(ids) do
			T.assertTableEqual(FAMILY[id].text, zombie_talk.lines(group), id)
			T.assertEqual(#FAMILY[id].textLengths, #FAMILY[id].text)
			for i, line in ipairs(FAMILY[id].text) do
				T.assertNear(FAMILY[id].textLengths[i], string.utf8.len(line) * talkText.lengthToDuration)
			end
		end
	end
	T.assertTrue(#journal == 1 and journal[1]:find('familles') ~= nil)
end)

test('un civil qui fuit dit une phrase du mod, affichée par le jeu', function()
	zombie_talk.start()
	local civilian = person()
	T.assertTrue(civilian:attemptTalk('fear_call_for_help_pedestrian'))
	T.assertTrue(within(bubbles[civilian], 'scared'), tostring(bubbles[civilian]))
	T.assertTrue(civilian.talkTextTime > 1)
	civilian:removeTalkText()
end)

test('les autres familles ne changent pas, et tout revient au départ du mode', function()
	local before = snapshot()
	zombie_talk.start()
	local replaced = {}
	for _, ids in pairs(zombie_talk.GROUPS) do for _, id in ipairs(ids) do replaced[id] = true end end
	for id, old in pairs(before) do
		if not replaced[id] then T.assertTrue(rawget(FAMILY[id], 'text') == old[1], id) end
	end
	zombie_talk.say(player, 'fight')
	zombie_talk.start() -- deux fois : ne prend pas nos phrases pour celles du jeu
	zombie_talk.stop()
	for id, now in pairs(snapshot()) do
		for i = 1, 4 do T.assertTrue(now[i] == before[id][i], id .. ' : champ ' .. i) end
	end
	zombie_talk.stop()
end)

test('réglage coupé : rien n est remplacé, rien n est dit', function()
	local before = snapshot()
	config.talk.enabled = false
	local started = zombie_talk.start()
	config.talk.enabled = true
	T.assertFalse(started)
	for id, now in pairs(snapshot()) do T.assertTrue(now[1] == before[id][1], id) end
	owner.zombies = { zombie(50) }
	T.assertEqual(#play(20, function() zombie_talk.onKill(owner) end), 0)
end)

-- ---------------------------------------------------------------------------
-- Langues
-- ---------------------------------------------------------------------------
test('douze langues : mêmes groupes, même nombre de phrases, aucun vide', function()
	zombie_talk.start()
	local reference = {}
	for key in pairs(translation.defaultTexts.en) do
		if key:find('^ds_talk_') then reference[#reference + 1] = key end
	end
	T.assertTrue(#reference > 40)
	for _, language in ipairs(LANGUAGES) do
		local count = 0
		for key, line in pairs(translation.defaultTexts[language]) do
			if key:find('^ds_talk_') then
				count = count + 1
				T.assertTrue(line:find('%S') ~= nil, language .. ' ' .. key .. ' vide')
			end
		end
		T.assertEqual(count, #reference, language)
		for _, key in ipairs(reference) do
			local line = translation.defaultTexts[language][key]
			T.assertTrue(line ~= nil, language .. ' : ' .. key)
			if language ~= 'en' then T.assertTrue(line ~= translation.defaultTexts.en[key], language .. ' non traduit : ' .. key) end
		end
	end
end)

test('chaque groupe a ses phrases, et la langue du jeu décide', function()
	for _, language in ipairs(LANGUAGES) do
		zombie_talk.stop()
		translation.currentLanguage = language
		zombie_talk.start()
		for group in pairs(zombie_talk.GROUPS) do
			T.assertTrue(#zombie_talk.lines(group) > 0, language .. ' ' .. group)
		end
		T.assertEqual(FAMILY.fear_call_for_help.text[1], translation.defaultTexts[language].ds_talk_scared_1)
	end
end)

test('langue inconnue du mod : les phrases sont en anglais', function()
	translation.defaultTexts.xx = {}
	translation.currentLanguage = 'xx'
	zombie_talk.start()
	T.assertEqual(FAMILY.fear_call_for_help.text[1], translation.defaultTexts.en.ds_talk_scared_1)
	translation.defaultTexts.xx = nil
end)

-- ---------------------------------------------------------------------------
-- Sauvegarde
-- ---------------------------------------------------------------------------
--- Enregistre une bulle en cours, puis la recharge dans un personnage neuf.
local function reload(who)
	local data = who:save()
	who:removeTalkText()
	local again = person()
	return again, data
end

test('bulle en cours : la sauvegarde ne contient qu un nom du jeu et un numéro', function()
	zombie_talk.start()
	T.assertTrue(zombie_talk.say(player, 'fight'))
	local data = player:save()
	T.assertEqual(data.talkTextObject.id, zombie_talk.VOICE)
	for key in pairs(data.talkTextObject) do T.assertTrue(key == 'id' or key == 'textIndex', tostring(key)) end
end)

test('rechargée sans le mod : bulle vide au pire, fermée seule', function()
	zombie_talk.start()
	T.assertTrue(zombie_talk.say(player, 'scared'))
	local again, data = reload(player)
	zombie_talk.stop()
	data.talkTextObject.textIndex = 40 -- plus loin que toutes les listes du jeu
	for _, id in ipairs({ zombie_talk.VOICE, 'fear_call_for_help' }) do
		data.talkTextObject.id = id
		again:load(data)
		T.assertTrue(again:isTalking())
		for _ = 1, 400 do again:updateTalkText(0.05) end
		T.assertFalse(again:isTalking(), id)
		T.assertTrue(again:attemptTalk('fear_call_for_help'), 'le personnage reparle')
		again:removeTalkText()
	end
end)

test('rechargée avec le mod : la phrase d un garde ne reste pas affichée', function()
	local guard = person()
	guard:attemptTalk('swear_combat')
	local neutral = person()
	neutral:attemptTalk('door_opened')
	npcs = { guard, neutral }
	zombie_talk.start()
	T.assertFalse(guard:isTalking())
	T.assertTrue(neutral:isTalking(), 'une phrase neutre continue')
	T.assertTrue(guard:attemptTalk('swear_combat'))
	T.assertTrue(within(bubbles[guard], 'guard'))
	guard:removeTalkText()
end)

-- ---------------------------------------------------------------------------
-- Cris du joueur
-- ---------------------------------------------------------------------------
test('les cris ne se répètent pas avant d avoir tous été dits', function()
	zombie_talk.start()
	local seen, total = {}, #zombie_talk.lines('fight')
	for _ = 1, total do
		T.assertTrue(zombie_talk.say(player, 'fight'))
		T.assertFalse(seen[bubbles[player]], tostring(bubbles[player]))
		seen[bubbles[player]] = true
		player:removeTalkText()
		T.assertTrue(zombie_talk.say(player, 'hurt')) -- un autre groupe ne vide pas le tirage
		player:removeTalkText()
	end
end)

test('combat continu : au plus un cri par intervalle', function()
	zombie_talk.start()
	owner.zombies = { zombie(100), zombie(120) }
	local said = play(120, function() zombie_talk.onKill(owner) end)
	T.assertTrue(#said >= 5, 'le joueur parle : ' .. #said)
	T.assertTrue(#said <= math.ceil(120 / config.talk.gap), 'trop bavard : ' .. #said)
	for _, line in ipairs(said) do T.assertTrue(within(line, 'fight'), line) end
end)

test('sans zombie, sans combat : silence', function()
	zombie_talk.start()
	T.assertEqual(#play(120), 0)
	owner.zombies = { zombie(100) } -- éveillé mais jamais combattu
	T.assertEqual(#play(60), 0)
	owner.zombies = { zombie(100, 'tank') }
	owner.zombies[1].dormant = true
	T.assertEqual(#play(60), 0)
end)

test('un tank est annoncé une fois, et seulement quand le joueur le voit', function()
	zombie_talk.start()
	local tank = zombie(200, 'tank')
	tank.actor.seen = false
	owner.zombies = { tank }
	T.assertEqual(#play(30), 0, 'derrière un mur')
	tank.actor.seen = true
	local said = play(90)
	T.assertEqual(#said, 1)
	T.assertTrue(within(said[1], 'big'), said[1])
	owner.zombies[2] = zombie(220, 'tank')
	T.assertEqual(#play(60), 1, 'un autre tank')
end)

test('bulle refusée par le jeu : l annonce n est pas perdue', function()
	zombie_talk.start()
	owner.zombies = { zombie(200, 'tank') }
	player.getVisible = function() return false end
	T.assertEqual(#play(15), 0)
	player.getVisible = function() return true end
	T.assertEqual(#play(10), 1)
end)

test('encerclé : dit une fois par assaut', function()
	zombie_talk.start()
	for i = 1, config.talk.horde do owner.zombies[i] = zombie(100 + i) end
	local said = play(90)
	T.assertEqual(#said, 1)
	T.assertTrue(within(said[1], 'horde'), said[1])
	for _, z in ipairs(owner.zombies) do z.actor.x = 5000 end
	play(5)
	for _, z in ipairs(owner.zombies) do z.actor.x = 100 end
	T.assertEqual(#play(60), 1, 'assaut suivant')
end)

test('« c était le dernier » : après un vrai combat, jamais avec un zombie éveillé', function()
	zombie_talk.start()
	play(config.talk.first + 1)
	zombie_talk.onKill(owner)
	T.assertEqual(#play(60), 0, 'un seul mort, sans bruit')

	for _ = 1, config.talk.fought do zombie_talk.onKill(owner) end
	owner.zombies = { zombie(4000) } -- le reste de la vague arrive
	T.assertEqual(#play(30), 0)
	owner.zombies = {}
	local said = play(60)
	T.assertEqual(#said, 1)
	T.assertTrue(within(said[1], 'clear'), said[1])
end)

test('coup reçu : la phrase de douleur passe avant celle du combat', function()
	zombie_talk.start()
	owner.zombies = { zombie(30) }
	play(config.talk.first + 1)
	zombie_talk.onKill(owner)
	zombie_talk.onHit(owner)
	local said = play(3)
	T.assertEqual(#said, 1)
	T.assertTrue(within(said[1], 'hurt'), said[1])
end)

test('jamais pendant une réplique de l histoire', function()
	zombie_talk.start()
	owner.zombies = { zombie(100), zombie(150, 'tank') }
	for _, kind in ipairs({ 'scène', 'dialogue', 'radio' }) do
		story = kind
		T.assertEqual(#play(20, function() zombie_talk.onKill(owner) end), 0, kind)
	end
	story = nil
	T.assertEqual(#play(3), 1, 'puis la voix revient')
end)

test('vague silencieuse : la voix du joueur ne trahit ni la foule ni le tank', function()
	zombie_talk.start()
	owner.special = { kind = 'silent' }
	for i = 1, config.talk.horde do owner.zombies[i] = zombie(100 + i, 'tank') end
	T.assertEqual(#play(60), 0)
end)

test('panne : notée une fois, la voix se coupe, la partie continue', function()
	zombie_talk.start()
	owner.isDormantZombie = function() error('panne') end
	owner.zombies = { zombie(100) }
	play(30, function() zombie_talk.onKill(owner) end)
	T.assertEqual(#journal, 2)
	T.assertTrue(journal[2]:find('panne') ~= nil)
	T.assertFalse(player:isTalking())
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
