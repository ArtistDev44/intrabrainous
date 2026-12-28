-- Régression : main.lua appelle pcall(controller.start), SANS argument.
-- Le test utilise donc exactement la même convention et un _G.self explicitement
-- nil. Avant le correctif, controller.start() échouait sur self:installUpdateHook.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local controller = require('scripts/controller')

_G.print = function() end
_G.self = nil
_G.love = { timer = { getTime = function() return 1000 end } }

T.test('controller.start : appel DOT sans argument installe hook et receivers', function()
	local registrations = {}
	local originalCalls = {}
	local updateCalls = {}
	local originalUpdate = function(dt)
		originalCalls[#originalCalls + 1] = dt
		return 'original-a', 'original-b'
	end

	_G.game = {
		EVENTS = {
			MAP_LOADED = 'map_loaded', FINISHED_LOAD = 'finished_load',
			RESET_STARTED = 'reset_started', RESET_FINISHED = 'reset_finished',
		},
		updateDynamicObjects = originalUpdate,
	}
	_G.actor = { EVENTS = { DIED = 'actor_died' } }
	_G.events = {
		addDirectReceiver = function(self, receiver, eventList, handlerName)
			registrations[#registrations + 1] = {
				receiver = receiver,
				eventList = eventList,
				handlerName = handlerName,
			}
		end,
	}

	controller.hooked = false
	controller.update = function(self, dt)
		updateCalls[#updateCalls + 1] = dt
	end

	-- Même appel que files/main.lua : aucun self passé en argument.
	local ok, err = pcall(controller.start)
	T.assertTrue(ok, 'controller.start a échoué : ' .. tostring(err))
	T.assertTrue(controller.hooked, 'le hook frame n est pas installé')
	T.assertTrue(game.updateDynamicObjects ~= originalUpdate,
		'game.updateDynamicObjects n a pas été wrappé')
	T.assertEqual(#registrations, 2, 'deux abonnements aux événements attendus')

	local mapSubscription = registrations[1]
	T.assertEqual(mapSubscription.receiver, controller.eventReceiver)
	T.assertEqual(mapSubscription.handlerName, 'handleEvent')
	T.assertEqual(#mapSubscription.eventList, 4)
	T.assertEqual(mapSubscription.eventList[1], 'map_loaded')
	T.assertEqual(mapSubscription.eventList[2], 'finished_load')
	T.assertEqual(mapSubscription.eventList[3], 'reset_started')
	T.assertEqual(mapSubscription.eventList[4], 'reset_finished')

	local deathSubscription = registrations[2]
	T.assertEqual(deathSubscription.receiver, controller.eventReceiver)
	T.assertEqual(deathSubscription.handlerName, 'handleEvent')
	T.assertEqual(#deathSubscription.eventList, 1)
	T.assertEqual(deathSubscription.eventList[1], 'actor_died')

	-- Le wrapper appelle bien le moteur puis la logique du mod avec le même dt.
	local a, b = game.updateDynamicObjects(0.25)
	T.assertEqual(a, 'original-a')
	T.assertEqual(b, 'original-b')
	T.assertEqual(#originalCalls, 1)
	T.assertEqual(originalCalls[1], 0.25)
	T.assertEqual(#updateCalls, 1)
	T.assertEqual(updateCalls[1], 0.25)
end)

T.test('controller.stop : le hook d un autre mod, posé après le nôtre, reste en place', function()
	local calls = {}
	local function vanilla(dt) calls[#calls + 1] = 'jeu' return dt, 'b' end
	game.updateDynamicObjects = vanilla
	events.removeDirectReceiver = function() end
	controller.hooked, controller.started = false, false
	controller.update = function() calls[#calls + 1] = 'ds' end
	local teardown = controller.teardownMode
	controller.teardownMode = function() end
	controller.start()
	local ours = game.updateDynamicObjects
	local other = function(...) calls[#calls + 1] = 'autre' return ours(...) end
	game.updateDynamicObjects = other

	controller.stop()
	T.assertEqual(game.updateDynamicObjects, other, 'hook de l autre mod effacé')
	local a, b = game.updateDynamicObjects(0.5)
	T.assertEqual(table.concat(calls, ' '), 'autre jeu', 'le nôtre ne fait plus rien')
	T.assertEqual(a, 0.5)
	T.assertEqual(b, 'b')

	calls = {}
	controller.start()
	game.updateDynamicObjects(0.5)
	T.assertEqual(table.concat(calls, ' '), 'autre jeu ds', 'une seule mise à jour par image')

	-- Seul sur la fonction : le jeu retrouve la sienne.
	controller.stop()
	game.updateDynamicObjects = vanilla
	controller.start()
	controller.stop()
	T.assertEqual(game.updateDynamicObjects, vanilla)
	controller.teardownMode = teardown
end)

T.test('résolution changée : la tenue du joueur est reposée, et l écoute s arrête avec le mod', function()
	local outfit = require('scripts/player_outfit')
	local heard, dropped, steps = {}, {}, {}
	events.addDirectReceiver = function(_, _, list) for _, id in ipairs(list) do heard[id] = true end end
	events.removeDirectReceiver = function(_, _, list) for _, id in ipairs(list) do dropped[id] = true end end
	_G.resolutionHandler = { EVENTS = { POST_RES_CHANGE = 'post_res' } }
	local teardown, forget, sync = controller.teardownMode, outfit.forget, controller.syncPlayerOutfit
	controller.teardownMode = function() end
	outfit.forget = function() steps[#steps + 1] = 'oubli' end
	controller.syncPlayerOutfit = function() steps[#steps + 1] = 'tenue' end
	controller.started = false
	controller.start()
	T.assertTrue(heard.post_res)
	controller.eventReceiver:handleEvent('post_res')
	T.assertEqual(table.concat(steps, ' '), 'oubli tenue')
	controller.stop()
	T.assertTrue(dropped.post_res)
	controller.teardownMode, outfit.forget, controller.syncPlayerOutfit = teardown, forget, sync
	_G.resolutionHandler = nil
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
