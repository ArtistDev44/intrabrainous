-- DEAD SIGNAL — les sons d'ambiance de la carte ANTIDOTE dans le VRAI moteur du jeu.
--
-- Réels ici : la carte livrée, lue par le lecteur du jeu (engine/bitser) ; ses zones de
-- son et ses toits (objects/environment_sound, environment_sound_timed, roof_obstructor) ;
-- environment_controller, l'arbre de recherche, les sons enregistrés par le jeu, son
-- gestionnaire et ses conteneurs. Imités : la caméra, le joueur et la source audio, qui
-- note le volume reçu.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local antidote = require('scripts/antidote')
local config = require('scripts/config')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/objects/environment_sound.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
package.path = package.path .. ';' .. ROOT .. '?.lua'

-- La carte, décompressée par Python (LuaJIT n'a pas zlib) puis lue par le jeu.
local pipe = io.popen([[python3 -c "import sys, zlib; sys.stdout.buffer.write(zlib.decompress(open('../../files/maps/antidote.gdsmap', 'rb').read()))"]])
local raw = pipe:read('*a')
pipe:close()
_G.love = { filesystem = {}, math = {}, data = {} }
local MAP = require('engine/bitser').loads(raw)
_G.love = nil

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
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD, _G.MOD_DIRECTORY = true, false
_G._T = function(key, fallback) return fallback or key end
setmetatable(_G, { __index = function(_, key)
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/classify', 'engine/quadtree',
	'game/entity', 'game/environment_controller', 'game/objects/objects', 'game/objects/map_object',
	'game/objects/environment_object', 'game/objects/environment_noise', 'game/objects/environment_sound',
	'game/objects/environment_sound_timed', 'game/objects/roof_obstructor' }) do
	realRequire(name)
end

-- Sources audio imitées : elles notent leur volume, une boucle joue sans fin.
local pending = {}
cache.newSoundThreaded = function(_, path)
	pending[#pending + 1] = path
	return #pending
end
assert(loadfile(ROOT .. 'engine/soundchannel.lua'))()
assert(loadfile(ROOT .. 'game/sounds/environment.lua'))()
local function source()
	local s = inert('source')
	s.volume, s.playing, s.starts = 0, false, 0
	s.setVolume = function(self, volume) self.volume = volume end
	s.play = function(self) self.playing, self.starts = true, self.starts + 1 return true end
	s.stop = function(self) self.playing = false end
	s.isPlaying = function(self) return self.playing end
	s.getChannelCount = function() return 1 end
	s.getActiveEffects = function() return {} end
	s.clone = source
	return s
end
for id in ipairs(pending) do sound.onSoundLoaded(id, source(), 0) end
for _, kind in pairs(sound.VOLUME_TYPES) do sound[kind] = 1 end

-- Joueur et caméra : un rectangle de 640 x 360 px autour du corps de 30 px.
local px, py = 0, 0
camera.getCenter = function() return px, py end
camera.getSoundOrigin = function() return px - 15, py - 15, px + 15, py + 15 end
camera.scrWScaled, camera.scrHScaled = 640, 360
loadingScreen.isActive = function() return true end

--- Un niveau neuf : les zones de son et les toits de la carte, placés par le jeu.
-- last : ne garder que les zones de son numérotées jusqu'à last (la carte d'avant).
local WIND = 'wind_soft_loop_5'
local dynamic, world
local function level(ambience, last)
	for i = #sound.manager.sounds, 1, -1 do sound.manager:stopSound(sound.manager.sounds[i]) end
	dynamic = {}
	world = inert('world')
	world.objects = {}
	world.getFloorTileGrid = function() return inert('grille') end
	world.tree = QuadTree:new(MAP.width * 16, MAP.height * 16, 0, 0, true)
	world.getEnvironmentQuadTree = function(self) return self.tree end
	world.addObject = function(self, object) self.objects[#self.objects + 1] = object end
	game.worldObject = world
	game.addDynamicObject = function(object) dynamic[object] = true end
	game.removeDynamicObject = function(object) dynamic[object] = nil end
	envController:init()
	envController:setQuadTree(world.tree)
	for _, groups in ipairs({ MAP.objects, MAP.envLightObstructors }) do
		for _, group in ipairs(groups) do
			if group.class:find('^environment_sound') or group.class == 'roof_obstructor' then
				for _, data in ipairs(group.data) do
					if group.class == 'roof_obstructor' or data.SMI <= (last or math.huge) then
						local object = objects.create(group.class)
						object:load(data)
						object:onPlacedIntoMap()
					end
				end
			end
		end
	end
	if ambience then antidote.setAmbience(world, sound, ambience) end
end

--- Le joueur reste en (x, y) cases pendant des secondes : volumes entendus par son.
local DT = 1 / 30
local function listen(x, y, seconds)
	px, py = x * 16, y * 16
	camera.x, camera.y = px - 320, py - 180
	for _ = 1, math.floor((seconds or 4) / DT) do
		envController:update(DT)
		for object in pairs(dynamic) do
			if object:update(DT) == false then dynamic[object] = nil end
		end
		sound.manager:process(DT)
	end
	local heard = {}
	for _, container in ipairs(sound.manager.sounds) do
		local name = container.soundData.name
		if container.soundObj.volume > 0.0001 then
			heard[name] = math.max(heard[name] or 0, container.soundObj.volume)
		end
	end
	return heard
end
local function names(heard)
	local list = {}
	for name in pairs(heard) do list[#list + 1] = name end
	table.sort(list)
	return table.concat(list, ' ')
end

T.test('la carte : chaque zone nomme un son enregistré par le jeu, le bon genre de zone', function()
	local count = 0
	for _, group in ipairs(MAP.objects) do
		if group.class:find('^environment_sound') then
			for _, data in ipairs(group.data) do
				local entry = sound.getSoundData(data.sound)
				T.assertTrue(entry ~= nil, 'inconnu : ' .. tostring(data.sound))
				T.assertEqual(entry.looping, group.class == 'environment_sound', data.sound)
				count = count + 1
			end
		end
	end
	T.assertTrue(count >= 12, 'zones de la carte : ' .. count)
end)

T.test('chaque lieu du chemin a son ambiance, dedans et dehors', function()
	level(config.audio.ambience)
	-- Lieux de la carte reconstruite : tools/map_antidote/carte_antidote.py et antidote/etages.py.
	local places = {
		{ 'planque', 80, 440, 'wind_building_loop' },
		{ 'parking', 113, 435, 'crickets_loop_soft ' .. WIND },
		{ 'ville', 330, 380, WIND },
		{ 'pont, sur le canal', 189, 210, 'water_shore_loop ' .. WIND },
		{ 'route militaire, foret', 300, 170, 'crickets_loop_soft ' .. WIND },
		{ 'bunker, rez-de-chaussee', 55, 90, 'wind_building_loop' },
		{ 'cuisine du -1', 48, 241, 'fridge_loop wind_building_loop' },
		{ 'generateurs du -2', 48, 305, 'generator_loop wind_building_loop' },
		{ 'retour sur le parking', 113, 435, 'crickets_loop_soft ' .. WIND },
	}
	for _, place in ipairs(places) do
		T.assertEqual(names(listen(place[2], place[3])), place[4], place[1])
	end
end)

T.test('niveau -3 : seulement des gouttes, espacées, et rien une fois sorti', function()
	level(config.audio.ambience)
	local function drips()
		local total = 0
		for _, container in ipairs(registered.soundChannels.water_drip) do total = total + container.soundObj.starts end
		return total
	end
	for _, y in ipairs({ 69, 87, 105, 123 }) do -- du nord au sud de l'étage
		listen(461, y, 1)
		local before = drips()
		T.assertEqual(names(listen(461, y, 60)), 'water_drip', 'y = ' .. y)
		local n = drips() - before
		T.assertTrue(n >= 7 and n <= 20, 'gouttes en une minute : ' .. n)
	end
	local outside = drips()
	listen(330, 380, 30)
	T.assertEqual(drips(), outside, 'plus de goutte une fois dehors')
end)

T.test('volume : le jeu applique deux fois celui de la fiche, setAmbience le corrige', function()
	level(nil)
	T.assertNear(listen(113, 435).crickets_loop_soft, 0.4 * 0.4, 0.001)
	level(1)
	T.assertNear(listen(113, 435).crickets_loop_soft, 0.4, 0.001)
	T.assertNear(listen(48, 305).generator_loop, 0.4, 0.02)
	level(config.audio.ambience)
	local wind = listen(113, 435)[WIND]
	T.assertNear(wind, 1, 0.001, 'le vent garde son volume')
	level(0)
	T.assertEqual(listen(113, 435).crickets_loop_soft, nil, 'ambience = 0 : coupés')
end)

T.test('fondu : le son monte et descend sans saut, et s\'efface avec la distance', function()
	level(1)
	local soft = listen(113, 435, 0.4).crickets_loop_soft
	T.assertTrue(soft > 0.05 and soft < 0.25, 'fondu en cours : ' .. tostring(soft))
	listen(113, 435, 2)
	listen(330, 380, 0.5)
	T.assertTrue(listen(330, 380, 0.2).crickets_loop_soft > 0, 'descente en deux secondes')
	T.assertEqual(listen(330, 380, 3).crickets_loop_soft, nil)
	level(1)
	local near = listen(48, 305).generator_loop
	local far = listen(58, 315).generator_loop
	T.assertTrue(far > 0 and far < near * 0.7, near .. ' puis ' .. far)
end)

T.test('discrétion : le bruit ambiant du jeu est celui de la carte d\'avant les ajouts', function()
	local places, before = { { 113, 435 }, { 189, 210 }, { 300, 170 }, { 48, 305 }, { 461, 87 } }, {}
	local wind -- numéro de la zone de vent, la seule qui couvre le bruit du joueur
	for _, group in ipairs(MAP.objects) do
		for _, data in ipairs(group.class == 'environment_sound' and group.data or {}) do
			if data.sound == WIND then wind = data.SMI end
		end
	end
	level(nil, wind)
	T.assertEqual(#world.objects, 1)
	for i, place in ipairs(places) do
		listen(place[1], place[2])
		before[i] = envController:getAmbientNoise(px, py)
	end
	T.assertTrue(before[1] > 40 and before[4] == 0, 'vent dehors, silence dedans')
	level(config.audio.ambience)
	for i, place in ipairs(places) do
		listen(place[1], place[2])
		T.assertEqual(envController:getAmbientNoise(px, py), before[i], place[1] .. ',' .. place[2])
	end
end)

T.test('sauvegarde : le réglage du mod n\'y entre pas', function()
	level(config.audio.ambience)
	for _, zone in ipairs(world.objects) do
		if zone.class == 'environment_sound' then
			for key, value in pairs(zone:save()) do
				T.assertTrue(key ~= 'overallVolume', key .. ' = ' .. tostring(value))
			end
		end
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
