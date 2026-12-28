-- Le temps de Steve contre le VRAI code du jeu (bytecode extrait) : les facts d'un
-- acteur sauvegardé puis remis à sa sauvegarde, et l'écran d'échec de mission.
--
-- Réels ici : actor.save / resetRuntimeData / load / setFact, game.goToGameOverState,
-- playerActor.onGameOver, les états player_dead et player_game_over, gui.register et
-- gui.create, GameOverIndicator. Imités : affichage, physique, monde, personnages.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré et réussit.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local steve_timer = require('scripts/steve_timer')
local config = require('scripts/config')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/game.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
package.path = package.path .. ';' .. ROOT .. '?.lua'

-- Tout global absent devient un objet inerte, nul en calcul.
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return inert('appel') end
local function number(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow' }) do meta[op] = number end
function meta.__unm() return 0 end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end

_G.print = function() end
local realRequire = require
_G.require = function(name)
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD = true
_G._T = function(key, fallback) return fallback or key end
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/classify', 'engine/events',
	'engine/gui', 'game/entity', 'game/npc_alertness_states', 'game/actors/states/npc_states',
	'game/actors/states/state', 'game/player/states/player_state', 'game/player/states/player_dead',
	'game/player/states/player_game_over', 'game/actor', 'game/game', 'game/player/player_controller',
	'game/gui/hud/generic_hud_text', 'game/gui/hud/generic_text_indicator', 'game/gui/hud/game_over_indicator' }) do
	realRequire(name)
end

string.wrap = function(text) return text, 1, 18, 1, 100 end -- engine/extrastring.lua, qui veut le module utf8 de LÖVE

local now = 0
love.timer.getTime = function() return now end
translation.defaultTexts = {}
cutscene.state.getCutscene = function() return nil end
local found = true -- l'antidote est pris, sauf mention contraire
cutscene.hasPlayedCutsceneID = function(_, id) return id == 'ds_intro' or found and id == 'ds_antidote' end

local STATES = npcStates.registeredByID
local hudElements, dummies, steve
game.addHUDElement = function(element) hudElements[#hudElements + 1] = element end
game.setTimescale = function() end
game.getObjectByID = function(id) return id == 'steve' and steve or nil end

--- Joueur du jeu, sans corps ni image : seules ses méthodes utiles ici sont réelles.
local function newPlayer()
	hudElements, dummies = {}, 0
	steve = { isDead = function() return false end, isUnconscious = function() return false end,
		goToDummyState = function() dummies = dummies + 1 end }
	local player = inert('joueur')
	player.dead, player.health, player.facts, player.talkTextObject = false, 100, {}, false
	for _, name in ipairs({ 'setFact', 'getFact', 'save', 'load', 'resetRuntimeData', 'isDead' }) do
		player[name] = actor[name]
	end
	player.state = { id = 'player_main_state' }
	player.states = {}
	player.getStateObject = function(self, id)
		self.states[id] = self.states[id] or setmetatable({ actor = self }, { __index = STATES[id] })
		return self.states[id]
	end
	player.setState = function(self, state) self.state = state end
	player.preEnterGameOverState = function() end
	local class = { onGameOver = playerActor.onGameOver, createGameOverIndicator = playerActor.createGameOverIndicator }
	setmetatable(player, { __index = function(t, key)
		if class[key] then return class[key] end
		return meta.__index(t, key)
	end })
	game.playerActor = player
	_G.getPlayerActor = function() return player end
	game.worldObject = inert('monde')
	game.worldObject.playerSaveData = false
	game.worldObject.getNPCs = function() return { steve } end
	return player
end

local function newOwner(night)
	return { currentMapID = 'antidote', features = { escape = false, night = night == true } }
end

local function play(owner, seconds)
	for _ = 1, seconds * 10 do
		now = now + 0.1
		steve_timer.update(owner, 0.1)
	end
end

T.test('retour à la dernière sauvegarde : le temps de la sauvegarde, pas 20 minutes', function()
	local player, owner = newPlayer(), newOwner()
	play(owner, 100)
	-- world:save (world.lua:5056) garde ce que rend player:save().
	game.worldObject.playerSaveData = player:save()
	T.assertTrue(game.worldObject.playerSaveData.facts == player.facts, 'le jeu partage la table')
	play(owner, 200)
	T.assertNear(player:getFact('ds_steve_back'), 900, 0.01)
	T.assertNear(game.worldObject.playerSaveData.facts.ds_steve_back, 1100, 0.01, 'la sauvegarde ne bouge plus')
	-- world:reset : playerActor:reset vide les facts, puis recharge.
	for _ = 1, 2 do
		steve_timer.stop(owner)
		player:resetRuntimeData()
		player:load(game.worldObject.playerSaveData)
		T.assertNear(player:getFact('ds_steve_back'), 1100, 0.01)
		play(owner, 50)
		T.assertNear(player:getFact('ds_steve_back'), 1050, 0.01)
	end
end)

T.test('antidote : le compte suit la vraie sauvegarde du jeu, dans les deux sens', function()
	local player, owner = newPlayer(), newOwner()
	local function resume(data, taken) -- world:reset : facts et scènes passées reviennent ensemble
		game.worldObject.playerSaveData, found = data, taken
		steve_timer.stop(owner)
		player:resetRuntimeData()
		player:load(data)
	end
	found = false
	play(owner, 100)
	T.assertEqual(player:getFact('ds_steve_back'), nil, 'aller : aucun compte')
	local before = player:save()
	game.worldObject.playerSaveData = before
	found = true
	play(owner, 100)
	local after = player:save()
	game.worldObject.playerSaveData = after
	play(owner, 100)
	resume(after, true)
	play(owner, 100)
	T.assertNear(player:getFact('ds_steve_back'), 1000, 0.01, 'le temps de la sauvegarde')
	resume(before, false)
	play(owner, 100)
	T.assertEqual(player:getFact('ds_steve_back'), nil, 'avant la prise : pas encore')
	found = true
	play(owner, 100)
	T.assertNear(player:getFact('ds_steve_back'), 1100, 0.01)
end)

T.test('temps écoulé : écran d échec du jeu, avec notre texte, une seule fois', function()
	local player, owner = newPlayer(), newOwner()
	play(owner, config.steve.minutes * 60 - 1)
	T.assertEqual(player.state.id, 'player_main_state')
	T.assertEqual(#hudElements, 0)
	play(owner, 5)
	T.assertTrue(player.state == player:getStateObject('player_game_over'), 'état d échec du jeu')
	T.assertTrue(player.state.DEAD, 'la touche recharger revient à la dernière sauvegarde')
	T.assertTrue(player.state:getCameraObject() == steve, 'le jeu filme Steve')
	T.assertEqual(dummies, 1, 'personnages arrêtés')
	T.assertEqual(#hudElements, 1)
	T.assertEqual(hudElements[1].text, 'STEVE DID NOT MAKE IT: MISSION FAILED')
	T.assertEqual(rawget(player, 'createGameOverIndicator'), nil, 'méthode du jeu rendue')
	T.assertTrue(rawget(hudElements[1], 'tipDisplay') ~= nil, 'conseil et touche recharger du jeu')
end)

T.test('Vision nocturne : la caméra reste sur le joueur', function()
	local player, owner = newPlayer(), newOwner(true)
	play(owner, config.steve.minutes * 60 + 1)
	T.assertTrue(player.state:getCameraObject() == player)
	T.assertEqual(#hudElements, 1)
end)

T.test('déjà perdu autrement : le jeu garde son écran, le compte s arrête', function()
	local player, owner = newPlayer(), newOwner()
	play(owner, 10)
	game.goToGameOverState(nil, steve) -- Steve touché : actors/steve_intravenous.lua:114
	T.assertEqual(hudElements[1].text, 'MISSION FAILURE')
	play(owner, 2000)
	T.assertEqual(#hudElements, 1)
	T.assertNear(player:getFact('ds_steve_back'), 1190, 0.01)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
