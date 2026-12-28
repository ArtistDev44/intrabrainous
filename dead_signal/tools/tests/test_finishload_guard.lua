-- DEAD SIGNAL — crashlog 2026-12-27 14-18-54 : reproduction hors jeu puis vérification
-- du garde-fou scripts/finishload_guard.lua.
--
-- Ce que le crashlog dit : « 2178:68: attempt to index local 'data' (a nil value) »,
-- trace handler → loadActor (2178:68) → finishLoad (2178:108) → reset (165743:1640)
-- → update (death_restart_state) → updateStates → update. Le chunk 2178 est
-- game/objects/blood_droplet.lua (loadActor line 67, finishLoad line 107), 165743
-- est game/world/world.lua (reset, appel ligne 1640).
--
-- Mécanisme reproduit ici, fidèle aux dumps (_reference/api_dump) :
--   - objects.registerNew (game/objects/objects.lua) : mtindex {__index=classe},
--     setmetatable(classe, baseClass.mtindex), registeredByID[class] = classe ;
--   - objects.create (proto line 173) : setmetatable(new, class.mtindex) + init,
--     JAMAIS load() — donc saveData jamais posé ;
--   - blood_droplet.finishLoad (blood_droplet.lua:107-108) :
--     self.loadActor(self, self.saveData) puis self.saveData = nil ;
--   - blood_droplet.loadActor (:67-68) : indexe data.ply dès la première ligne ;
--   - blood_splatter n'a PAS de finishLoad propre : il hérite de blood_droplet
--     par la chaîne de classes (c'est ce que le mod instancie : feast.lua:208,
--     sewer_carnage.lua:89) ;
--   - world.reset (world.lua:1640) : finishLoad() sur chaque objet du monde.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local guard = require('scripts/finishload_guard')

-- ---- maquette du mécanisme de classes du jeu --------------------------------
local function makeObjects()
	local objects = { registeredByID = {}, registered = {} }
	function objects.registerNew(class, baseName)
		assert(type(class.class) == 'string', 'classe sans nom')
		class.mtindex = { __index = class }
		class.ownClass = class
		local base = baseName and objects.registeredByID[baseName]
		if base then
			setmetatable(class, base.mtindex)
			class.baseClass = base
		else
			setmetatable(class, { __index = {} }) -- entity : finishLoad no-op
		end
		objects.registeredByID[class.class] = class
		objects.registered[#objects.registered + 1] = class
	end
	function objects.create(className)
		local class = objects.registeredByID[className]
		assert(class, 'classe inconnue : ' .. tostring(className))
		local new = setmetatable({}, class.mtindex)
		if new.init then new:init() end
		return new
	end
	return objects
end

--- Les classes du jeu impliquées, avec le code fautif tel quel.
local function makeWorld()
	local objects = makeObjects()
	local entity = { class = 'entity' }
	function entity.finishLoad() end -- entity.lua:2412 : no-op
	objects.registerNew(entity)
	local generic = { class = 'generic_object' }
	objects.registerNew(generic, 'entity')
	local droplet = { class = 'blood_droplet' }
	function droplet.loadActor(self, data)
		-- blood_droplet.lua:67-68 : indexe data dès la première ligne
		if data.ply then self.owner = 'player' else self.owner = data.npc end
	end
	function droplet.load(self, data) self.saveData = data end -- :75 pose saveData
	function droplet.finishLoad(self)
		-- blood_droplet.lua:107-108, SANS test de saveData
		self.loadActor(self, self.saveData)
		self.saveData = nil
	end
	objects.registerNew(droplet, 'generic_object')
	local splatter = { class = 'blood_splatter' } -- pas de finishLoad propre
	objects.registerNew(splatter, 'blood_droplet')
	local world = { objects = {}, objectsAPI = objects }
	function world.reset()
		-- world.lua:1640 : finishLoad() sur chaque objet
		for _, obj in ipairs(world.objects) do obj:finishLoad() end
	end
	return world
end

local function silentPrint() end

-- ---- 1. reproduction du plantage, sans garde-fou ----------------------------
T.test('reproduction : blood_splatter créé en partie plante au reset (crash 14-18-54)', function()
	local world = makeWorld()
	local splat = world.objectsAPI.create('blood_splatter') -- feast.lua:208
	world.objects[#world.objects + 1] = splat
	local ok, err = pcall(world.reset)
	T.assertFalse(ok, 'le reset doit planter sans garde-fou')
	T.assertTrue(tostring(err):find('attempt to index', 1, true) ~= nil,
		'message du crashlog : ' .. tostring(err))
end)

T.test('reproduction : blood_droplet créé en partie plante aussi (porteur de corps vanilla)', function()
	local world = makeWorld()
	world.objects[#world.objects + 1] = world.objectsAPI.create('blood_droplet')
	local ok, err = pcall(world.reset)
	T.assertFalse(ok, 'le reset doit planter sans garde-fou')
	T.assertTrue(tostring(err):find('attempt to index', 1, true) ~= nil)
end)

T.test('reproduction : un finishLoad déjà consommé (saveData nil) plante au 2e reset', function()
	local world = makeWorld()
	local drop = world.objectsAPI.create('blood_droplet')
	drop:load({ ply = true }) -- chargé depuis les données de la carte
	world.objects[#world.objects + 1] = drop
	local ok1, err1 = pcall(world.reset) -- 1er reset : consomme saveData
	T.assertTrue(ok1, '1er reset OK : ' .. tostring(err1))
	local ok2, err = pcall(world.reset) -- 2e reset : saveData déjà nil
	T.assertFalse(ok2, '2e reset doit planter sans garde-fou')
	T.assertTrue(tostring(err):find('attempt to index', 1, true) ~= nil)
end)

-- ---- 2. le garde-fou corrige ------------------------------------------------
T.test('garde-fou : le reset ne plante plus sur les objets créés en partie', function()
	local world = makeWorld()
	T.assertTrue(guard.install(world.objectsAPI, silentPrint), 'installation')
	world.objects[#world.objects + 1] = world.objectsAPI.create('blood_splatter')
	world.objects[#world.objects + 1] = world.objectsAPI.create('blood_droplet')
	local ok, err = pcall(world.reset)
	T.assertTrue(ok, 'reset protégé : ' .. tostring(err))
end)

T.test('garde-fou : le cas normal (saveData présent) est inchangé', function()
	local world = makeWorld()
	guard.install(world.objectsAPI, silentPrint)
	local drop = world.objectsAPI.create('blood_droplet')
	drop:load({ ply = true })
	world.objects[#world.objects + 1] = drop
	local ok, err = pcall(world.reset)
	T.assertTrue(ok, 'reset : ' .. tostring(err))
	T.assertEqual(drop.owner, 'player', 'loadActor a bien reçu les données')
	T.assertEqual(drop.saveData, nil, 'saveData consommé comme avant')
	-- et un 2e reset ne plante plus (saveData déjà consommé)
	local ok2, err2 = pcall(world.reset)
	T.assertTrue(ok2, '2e reset protégé : ' .. tostring(err2))
end)

T.test('garde-fou : blood_splatter hérite bien de la protection (chaîne de classes)', function()
	local world = makeWorld()
	guard.install(world.objectsAPI, silentPrint)
	local splat = world.objectsAPI.create('blood_splatter')
	splat.saveData = { npc = 'goon_u_1' } -- chargé, comme le ferait load()
	world.objects[#world.objects + 1] = splat
	local ok, err = pcall(world.reset)
	T.assertTrue(ok, 'reset : ' .. tostring(err))
	T.assertEqual(splat.owner, 'goon_u_1', 'loadActor hérité appelé avec les données')
end)

T.test('garde-fou : idempotent (double installation sans double enveloppe)', function()
	local world = makeWorld()
	T.assertTrue(guard.install(world.objectsAPI, silentPrint))
	local wrapped = world.objectsAPI.registeredByID['blood_droplet'].finishLoad
	T.assertTrue(guard.install(world.objectsAPI, silentPrint), '2e installation rend true')
	T.assertEqual(world.objectsAPI.registeredByID['blood_droplet'].finishLoad, wrapped,
		'pas de ré-enveloppement')
	-- et le compte d'appels reste exact : un loadActor par finishLoad utile
	local calls = 0
	local drop = world.objectsAPI.create('blood_droplet')
	drop.loadActor = function(self, data) calls = calls + 1 end
	drop:load({ ply = true })
	world.objects[#world.objects + 1] = drop
	pcall(world.reset)
	T.assertEqual(calls, 1, 'un seul loadActor')
end)

T.test('garde-fou : installation dégradée sans erreur (objects absent, classe absente)', function()
	T.assertFalse(guard.install(nil, silentPrint), 'pas de table objects')
	T.assertFalse(guard.install({}, silentPrint), 'pas de registeredByID')
	T.assertFalse(guard.install({ registeredByID = {} }, silentPrint), 'classe absente')
	T.assertFalse(guard.install({ registeredByID = { blood_droplet = {} } }, silentPrint),
		'finishLoad absent')
end)

T.run()
