-- DEAD SIGNAL — tests de regression de l'enregistrement world des zombies
-- (bug v0.4.0 : crash au quit + IA muette).
--
-- Contexte (diagnostic par desassemblage, v1.4.12HF3) :
--   - goon.makeActive = worldObject:addNPC(self)  (goon.lua line 5108)
--   - world:addNPC fait table.insert(self.npcs, npc) PUIS
--     table.insert(self.npcsByClass[npc:getClassID()], npc)
--     (world.lua proto child355 line 964)
--   - world.npcsByClass n'a de sous-liste que pour les classes de
--     actor.mapListable a l'init du world (world.lua ~12820) ; registerNew
--     n'y ajoute une classe que si MAP_PLACEABLE est truthy
--     (actor.lua proto child282 line 200).
--   - Sans sous-liste : addNPC plante APRES l'insertion dans self.npcs ;
--     si l'erreur est avalee (pcall silencieux), le zombie reste dans
--     world.npcs sans jamais atteindre activeNPCs (IA jamais mise a jour)
--     et removeNPC plante au quit (table.removeObject(nil, npc) ->
--     ipairs(nil), extratable.lua line 67).
--
-- Ces tests verifient le filet de securite zombie_types.ensureWorldNPCLists
-- et le flag MAP_PLACEABLE des classes enregistrees.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')

-- Mocks des globals moteur AVANT de charger zombie_types (qui ne touche
-- aux globals qu'a l'appel, pas au chargement).
_G.game = nil
_G.actor = nil

local zt = require('scripts/zombie_types')
local config = require('scripts/config')

local function mockNpc(classID)
	return {
		getClassID = function(self) return classID end,
	}
end

T.test('ensureWorldNPCLists cree la sous-liste npcsByClass manquante', function()
	local world = { npcs = {}, fighterNPCs = {}, npcsByClass = {} }
	_G.game = { worldObject = world }
	local npc = mockNpc(42)
	T.assertEqual(zt.ensureWorldNPCLists(npc), true)
	T.assertEqual(type(world.npcsByClass[42]), 'table')
	T.assertEqual(type(world.activeNPCs), 'table')
end)

T.test('ensureWorldNPCLists est idempotente (ne remplace pas la sous-liste)', function()
	local world = { npcs = {}, fighterNPCs = {}, npcsByClass = {} }
	_G.game = { worldObject = world }
	local npc = mockNpc(42)
	zt.ensureWorldNPCLists(npc)
	local sub = world.npcsByClass[42]
	sub[#sub + 1] = 'sentinelle'
	zt.ensureWorldNPCLists(npc)
	T.assertEqual(world.npcsByClass[42], sub)
	T.assertEqual(world.npcsByClass[42][1], 'sentinelle')
end)

T.test('ensureWorldNPCLists ne touche pas aux sous-listes existantes', function()
	local existing = { 'a', 'b' }
	local world = { npcs = { 1 }, fighterNPCs = { 2 }, activeNPCs = { 3 },
		npcsByClass = { [7] = existing } }
	_G.game = { worldObject = world }
	T.assertEqual(zt.ensureWorldNPCLists(mockNpc(7)), true)
	T.assertEqual(world.npcsByClass[7], existing)
	T.assertEqual(#world.npcs, 1)
	T.assertEqual(#world.activeNPCs, 1)
end)

T.test('ensureWorldNPCLists sans world : false, pas de crash', function()
	_G.game = { worldObject = nil }
	T.assertEqual(zt.ensureWorldNPCLists(mockNpc(42)), false)
	_G.game = nil
	T.assertEqual(zt.ensureWorldNPCLists(mockNpc(42)), false)
end)

T.test('ensureWorldNPCLists avec getClassID nil : false, pas de crash', function()
	local world = { npcs = {}, fighterNPCs = {}, npcsByClass = {} }
	_G.game = { worldObject = world }
	T.assertEqual(zt.ensureWorldNPCLists(mockNpc(nil)), false)
	T.assertEqual(world.npcsByClass[nil], nil)
end)

T.test('ensureWorldNPCLists resiste a un getClassID qui leve une erreur', function()
	local world = { npcs = {}, fighterNPCs = {}, npcsByClass = {} }
	_G.game = { worldObject = world }
	local npc = { getClassID = function() error('boom') end }
	T.assertEqual(zt.ensureWorldNPCLists(npc), false)
end)

T.test('les classes zombie sont MAP_PLACEABLE (enregistrement canonique)', function()
	-- makeClass n'est pas exporte ; on verifie via la config + le code
	-- source : le flag doit etre true dans zombie_types.lua pour que
	-- actor.registerNew ajoute les classes a actor.mapListable.
	local f = io.open('../../files/scripts/zombie_types.lua', 'r')
	T.assertTrue(f ~= nil, 'zombie_types.lua illisible')
	local src = f:read('*a')
	f:close()
	T.assertTrue(src:find('MAP_PLACEABLE = true', 1, true) ~= nil,
		'MAP_PLACEABLE = true absent de zombie_types.lua')
	T.assertTrue(src:find('MAP_PLACEABLE = false', 1, true) == nil,
		'MAP_PLACEABLE = false encore present dans zombie_types.lua')
end)

T.test('les classes zombie ont des class ids distincts dans la config', function()
	local seen = {}
	for _, cat in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }) do
		local c = config.zombies[cat]
		T.assertEqual(type(c), 'table')
		T.assertEqual(type(c.class), 'string')
		T.assertTrue(not seen[c.class], 'class dupliquee : ' .. c.class)
		seen[c.class] = true
	end
end)

-- Enregistre les classes avec une API minimale et rend leurs identifiants.
local function registeredClasses(spitterConfig, exploderConfig, screamerConfig)
	local oldSpitter, oldFlag = config.zombies.spitter, zt.registered
	local oldExploder, oldScreamer = config.zombies.exploder, config.zombies.screamer
	local oldActor = _G.actor
	local ids = {}
	config.zombies.spitter, config.zombies.exploder = spitterConfig, exploderConfig
	config.zombies.screamer = screamerConfig
	zt.registered = false
	_G.actor = { registerNew = function(def, base)
		T.assertEqual(base, 'goon')
		T.assertTrue(def.MAP_PLACEABLE)
		ids[#ids + 1] = def.class
	end }
	local ok, err = pcall(zt.register)
	local done = zt.registered
	config.zombies.spitter, zt.registered = oldSpitter, oldFlag
	config.zombies.exploder, config.zombies.screamer = oldExploder, oldScreamer
	_G.actor = oldActor
	if not ok then error(err) end
	T.assertTrue(done, 'register doit aller au bout')
	return ids
end

T.test('register : spitter, exploder et screamer sont enregistrés quand leur configuration existe', function()
	T.assertTableEqual(registeredClasses({ class = 'ds_zombie_spitter' },
		{ class = 'ds_zombie_exploder' }, { class = 'ds_zombie_screamer' }),
		{ 'ds_zombie_normal', 'ds_zombie_sprinter', 'ds_zombie_tank', 'ds_zombie_spitter',
			'ds_zombie_exploder', 'ds_zombie_screamer' })
end)

T.test('register : sans leur configuration, les trois autres classes restent', function()
	T.assertTableEqual(registeredClasses(nil),
		{ 'ds_zombie_normal', 'ds_zombie_sprinter', 'ds_zombie_tank' })
end)

T.test('ensureWorldNPCListsForWorld couvre aussi les cadavres hors suivi du mod', function()
	local living, dead = mockNpc(42), mockNpc(42)
	local world = { npcs = { living, dead }, npcsByClass = {} }
	T.assertEqual(zt.ensureWorldNPCListsForWorld(world), 2)
	T.assertEqual(type(world.npcsByClass[42]), 'table')
end)

T.test('protectWorldRemoval crée la liste avant removeNPC vanilla, une seule enveloppe', function()
	local npc = mockNpc(99)
	local world = { npcs = { npc }, npcsByClass = {} }
	local called, listTypeAtCall = 0, nil
	function world:removeNPC(target)
		called = called + 1
		listTypeAtCall = type(self.npcsByClass[target:getClassID()])
		return 'removed'
	end
	T.assertTrue(zt.protectWorldRemoval(world))
	local wrapped = world.removeNPC
	T.assertTrue(zt.protectWorldRemoval(world), 'idempotent')
	T.assertEqual(world.removeNPC, wrapped, 'pas de double enveloppe')
	T.assertEqual(world:removeNPC(npc), 'removed')
	T.assertEqual(called, 1)
	T.assertEqual(listTypeAtCall, 'table', 'la liste existe AVANT le vanilla')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
