-- Carte ANTIDOTE : règles imposées par la carte, classes d'ennemis, personnages protégés.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
local antidote = require('scripts/antidote')
local global_mode = require('scripts/global_mode')
local controller = require('scripts/controller')
local config = require('scripts/config')

T.test('classe des ennemis : lue dans la table générée, seulement sur la carte', function()
	local data = require('scripts/antidote_data').categories
	local count = 0
	for id, category in pairs(data) do
		count = count + 1
		T.assertTrue(config.zombies[category] ~= nil, id .. ' : classe inconnue ' .. tostring(category))
	end
	T.assertTrue(count >= 50, 'ennemis placés : ' .. count)
	T.assertEqual(antidote.categoryOf({ id = 'goon_u_1' }, 'antidote'), data.goon_u_1)
	T.assertEqual(antidote.categoryOf({ id = 'goon_u_1' }, 'iv2_map3'), nil)
	T.assertEqual(antidote.categoryOf({ id = 'inconnu' }, 'antidote'), nil)
end)

T.test('Steve et Sean ne sont jamais transformés en zombies', function()
	for _, npc in ipairs({ { id = 'steve', class = 'steve_dummy', FIGHTER = true }, { class = 'sean', FIGHTER = true }, { class = 'steve_follower', FIGHTER = true } }) do
		T.assertFalse(global_mode.shouldConvert(npc, { convertCivilians = true }, nil))
	end
	T.assertTrue(global_mode.shouldConvert({ class = 'goon', id = 'goon_u_1', FIGHTER = true }, {}, nil))
end)

T.test('équipement de départ : au début, ou sans arme à feu, jamais au rechargement', function()
	local seen, owned = false, {}
	local env = {
		cutscene = { hasPlayedCutsceneID = function(self, id) return id == 'ds_intro' and seen or nil end },
		player = { getWeaponByID = function(self, id) return owned[id] end },
		weaponIDs = { 'p320', 'remington_870' },
	}
	T.assertTrue(antidote.needsLoadout(env), 'début du niveau')
	seen = true
	T.assertTrue(antidote.needsLoadout(env), 'plus aucune arme à feu')
	owned.remington_870 = {}
	T.assertFalse(antidote.needsLoadout(env), 'sauvegarde avec le fusil')
	owned = { p320 = {} }
	T.assertFalse(antidote.needsLoadout(env), 'sauvegarde avec le pistolet')
	env.cutscene = nil
	T.assertTrue(antidote.needsLoadout(env), 'API absente : on équipe')
end)

T.test('la carte impose Zombie sans Vagues, puis rend les choix du menu', function()
	controller.features = { zombie = false, waves = true, night = false }
	controller.menuFeatures = nil
	controller:syncMapFeatures('antidote')
	T.assertTrue(controller.features.zombie)
	T.assertFalse(controller.features.waves)
	-- mutators poussés par le menu pendant la carte : retenus, pas appliqués
	controller:setFeature('waves', true)
	controller:setFeature('zombie', false)
	T.assertTrue(controller.features.zombie)
	T.assertFalse(controller.features.waves)
	controller:setFeature('night', true)
	T.assertTrue(controller.features.night, 'Vision nocturne reste au choix')
	controller:syncMapFeatures('antidote') -- recommencer le niveau
	T.assertTrue(controller.features.zombie)
	T.assertFalse(controller.features.waves)
	controller:syncMapFeatures('iv2_map3')
	T.assertFalse(controller.features.zombie)
	T.assertTrue(controller.features.waves)
	T.assertTrue(controller.features.night)
	T.assertEqual(controller.menuFeatures, nil)
end)

T.test('Fuite reste au choix du joueur, sans rien laisser sur la carte suivante', function()
	controller.features = { zombie = false, waves = false, night = false, escape = true }
	controller.menuFeatures = nil
	controller:syncMapFeatures('antidote')
	T.assertTrue(controller.features.escape)
	controller:setFeature('escape', false)
	T.assertFalse(controller.features.escape, 'décochée sur place')
	T.assertTrue(controller.features.zombie, 'Zombie reste imposé')
	controller:syncMapFeatures('iv2_map3')
	T.assertFalse(controller.features.escape)
	T.assertFalse(controller.features.zombie)
	-- cochée sur place ; le bootstrap pousse alors Zombie avec elle
	controller:syncMapFeatures('antidote')
	T.assertFalse(controller.features.escape)
	controller:setFeature('zombie', true)
	controller:setFeature('waves', false)
	controller:setFeature('escape', true)
	T.assertTrue(controller.features.escape)
	controller:syncMapFeatures('iv2_map3')
	T.assertTrue(controller.features.escape and controller.features.zombie)
	T.assertEqual(controller.menuFeatures, nil)
end)

T.test('sortie de Fuite : jamais derrière une porte à carte, ni sur un déclencheur', function()
	local guide = require('scripts/guide')
	local data = require('scripts/antidote_data').guide
	local plan = guide.new(data)
	local cabin = data.stages[#data.stages]
	T.assertEqual(cabin.scene, 'ds_soin', 'la dernière étape est dans la cabane')
	local all = {}
	for _, door in ipairs(data.doors) do all[door[1]] = true end
	local free, full = plan:field(cabin.cx, cabin.cy, {}), plan:field(cabin.cx, cabin.cy, all)
	local trigger = { class = 'cutscene_trigger', getCenter = function() return 3200, 1880 end,
		getDimensions = function() return 192, 48 end }
	local allowed = antidote.exitFilter({ objects = { trigger, { class = 'door' } } })
	local kept, closed, margin = 0, 0, antidote.TRIGGER_MARGIN
	for i in pairs(full) do
		local x, y = (i % plan.w + 0.5) * plan.cell, (math.floor(i / plan.w) + 0.5) * plan.cell
		local ok = allowed(x, y)
		if ok then
			kept = kept + 1
			T.assertTrue(free[i] ~= nil, 'accessible seulement avec une carte')
			T.assertFalse(math.abs(x - 3200) < 96 + margin and math.abs(y - 1880) < 24 + margin, 'déclencheur')
		end
		if not free[i] then closed = closed + 1 end
	end
	T.assertTrue(kept > 20000, 'lieux possibles : ' .. kept)
	T.assertTrue(closed > 2000, 'zones fermées écartées : ' .. closed)
	T.assertFalse(allowed(140, 148), 'salle de l antidote')
	T.assertFalse(allowed(3440, 5), 'hors du décor')
end)

T.test('ambiance : réglée au démarrage de la carte, jamais sur une autre', function()
	local saved = { antidote.setAmbience, antidote.needsLoadout, global_mode.start, controller.giveBlade,
		_G.getPlayerActor, _G.game }
	local set = nil
	antidote.setAmbience = function(world, _, level) set = { world, level } end
	antidote.needsLoadout = function() return false end
	global_mode.start, controller.giveBlade = function() end, function() end
	_G.getPlayerActor = function() return {} end
	_G.game = { worldObject = {} }
	controller:startGlobalMode('iv2_map3')
	T.assertEqual(set, nil)
	controller:startGlobalMode('antidote')
	T.assertEqual(set[1], game.worldObject)
	T.assertEqual(set[2], config.audio.ambience)
	antidote.setAmbience, antidote.needsLoadout, global_mode.start, controller.giveBlade = saved[1], saved[2], saved[3], saved[4]
	_G.getPlayerActor, _G.game = saved[5], saved[6]
end)

T.test('radio : suivie sur ANTIDOTE, oubliée à chaque chargement, une panne laisse vivre la partie', function()
	local saved = { controller.updateGlobal, _G.getPlayerActor, _G.game }
	local driven = 0
	controller.updateGlobal = function() driven = driven + 1 end
	_G.getPlayerActor = function() return nil end
	_G.game = {}
	controller.features = { zombie = true }
	controller.mode, controller.currentMapID, controller.radio = 'global', 'iv2_map3', nil
	controller:update(1)
	T.assertEqual(controller.radio, nil, 'autre carte')
	controller.currentMapID = 'antidote'
	_G.getPlayerActor = function() error('panne') end
	controller:update(1)
	T.assertTrue(controller.radio.failed)
	T.assertEqual(driven, 2, 'les zombies restent pilotés')
	_G.getPlayerActor = function() return nil end
	controller:teardownMode()
	T.assertEqual(controller.radio, nil)
	controller.updateGlobal, _G.getPlayerActor, _G.game = saved[1], saved[2], saved[3]
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
