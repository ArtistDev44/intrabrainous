-- Ambiance SOURDINE (scripts/sourdine_ambiance.lua) : données cohérentes, boucles par lieu, alarmes,
-- radios, parasites de Steve, pluie, pannes, incendies, arrêt. Le jeu est simulé.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
T.ok, T.eq = T.assertTrue, T.assertEqual
_G.print = function() end

local texts = {}
_G.translation = { addBulk = function(language, t)
	texts[language] = texts[language] or {}
	for k, v in pairs(t) do texts[language][k] = v end
end, defaultTexts = { en = {}, fr = {} } }
_G._T = function(key, default) return texts.fr and texts.fr[key] or default end

local spoken = {}
package.loaded['scripts/game_ui'] = { register = function(id, who) spoken[id] = who return true end }
package.loaded['scripts/log'] = { write = function(m) error(m) end }
local shots = {}
local audio = { registered = {}, isLoaded = function() return true end, gameFileExists = function() return true end,
	play = function(name) shots[#shots + 1] = name end }
package.loaded['scripts/audio_director'] = audio

local live = {}
local function container(name)
	local c = { name = name, on = true, volume = 1 }
	function c:isPlaying() return self.on end
	function c:setVolumeMult(v) self.volume = v end
	live[#live + 1] = c
	return c
end
_G.sound = { play = function(_, name) return container(name) end,
	playWorld = function(_, name) return container(name) end,
	manager = { stopSound = function(_, c) c.on = false end }, VOLUME_TYPES = { AMBIENT = 3 } }
local function on(name)
	for _, c in ipairs(live) do if c.name == name and c.on then return c end end
end

local drawers = {}
_G.priorityRenderer = { add = function(_, d) drawers[d] = true end, remove = function(_, d) drawers[d] = nil end }
local blend = 'alpha'
_G.love = { timer = { getTime = function() return 3 end }, graphics = {
	getBlendMode = function() return blend end, setBlendMode = function(m) blend = m end,
	setColor = function(r, g, b, a) assert(r <= 255 and (r > 1 or r == 0), 'couleurs 0-255') end,
	newMesh = function(v) return v end, draw = function() end, circle = function() end,
} }

T.test('ambiance SOURDINE', function()
local ambiance = require('scripts/sourdine_ambiance')
local data = require('scripts/sourdine_ambiance_data')
local zones = require('scripts/sourdine_zones_1')

local names = {}
ambiance.registerSounds(function(name, def, copies)
	names[name], audio.registered[name] = { def = def, copies = copies }, true
end, function(name, file) return { name = name, sound = { 'mods/x/files/' .. file } } end,
	function(name, file) return { name = name, looping = true, sound = { 'mods/x/files/' .. file } } end)

-- données : chaque son, réplique, lieu et étape cités existent
ambiance.preload()
local function exists(path) local f = io.open('../../files/' .. path, 'rb') if f then f:close() return true end end
for _, s in ipairs(ambiance.SOUNDS) do
	if s.game then
		T.ok(names[s[1]].def.sound[1] == s[2], 'son du jeu référencé par son chemin : ' .. s[1])
		local f = io.open('../../../_reference/game_extracted/' .. s[2], 'rb')
		T.ok(f ~= nil, 'présent dans le jeu : ' .. s[2])
		if f then f:close() end
	else
		T.ok(exists(s[2]), 'fichier du mod : ' .. s[2])
	end
end
for name, lieu in pairs(data.LIEUX) do
	for son in pairs(lieu.boucles) do T.ok(names[son], name .. ' : boucle ' .. son) end
	for _, son in ipairs(lieu.bruits or {}) do T.ok(names[son], name .. ' : bruit ' .. son) end
end
for map, def in pairs(data.CHAPITRES) do
	for _, z in ipairs(def.zones) do T.ok(data.LIEUX[z.lieu], map .. ' : lieu ' .. z.lieu) end
	for _, e in ipairs(def.evenements or {}) do T.ok(names[e.son], map .. ' : ' .. e.son) end
	for _, list in ipairs({ def.evenements or {}, def.radios or {}, def.appels or {} }) do
		for _, e in ipairs(list) do
			if e.cle then
				for _, lang in ipairs({ 'en', 'fr' }) do T.ok(texts[lang]['ds_sd_' .. e.cle], lang .. ' ' .. e.cle) end
				T.ok(spoken['ds_sd_' .. e.cle], 'déclarée au lancement : ' .. e.cle)
			end
		end
	end
end
for key, text in pairs(texts.fr) do T.ok(#text <= 100, 'réplique courte : ' .. key) end

-- chapitre 1
local scenes = {}
for _, id in ipairs({ 'c1s1', 'c1s1b', 'c1s2', 'c1s2b', 'c1s3', 'c1s3b', 'c1s3c', 'c1s4', 'c1s4b', 'c1s5', 'c1s6',
	'c1s6b', 'c1s6c' }) do scenes[#scenes + 1] = { id = id } end

local rain, lamps = {}, {}
local function lamp(x, y)
	local l = { LAMP = true, on = true }
	function l:getEnabled() return self.on end
	function l:enable() self.on = true end
	function l:disable() self.on = false end
	function l:getCenter() return x, y end
	lamps[#lamps + 1] = l
	return l
end
local street, shop = lamp(2048, 2832), lamp(3360, 640)
local world = { getObjects = function() return lamps end, setRainState = function(_, v) rain[#rain + 1] = v end }
local said = {}
local ctx = { map = 'sourdine_1', scenes = scenes, world = world, zones = zones,
	say = function(key) said[#said + 1] = key end, rng = T.makeRng(3) }
local function run(scene, x, y, seconds)
	ctx.scene, ctx.px, ctx.py = scene, x, y
	for _ = 1, seconds * 10 do ambiance.update(0.1, ctx) end
end
local function heard(key) for _, k in ipairs(said) do if k == key then return true end end end

run('c1s1', 600, 1240, 4)
T.ok(on('ds_amb_batiment') and math.abs(on('ds_amb_batiment').volume - 0.25) < 0.01, 'la planque : son fond monte')
T.eq(#rain, 0, 'pas de pluie au départ')
T.ok(not next(drawers), 'pas de feu au départ')
run('c1s2b', 2496, 1216, 30)
T.ok(on('ds_amb_batiment') == nil, 'en sortant, le fond de la planque se tait')
T.ok(heard('steve_amb_klaxon'), 'fausse alerte commentée par Steve')
T.ok(on('ds_amb_klaxon') == nil, 'l\'alarme s\'arrête après sa durée')
T.ok(#shots > 0, 'des bruits brefs autour de la rue')
run('c1s3b', 3328, 704, 3)
T.ok(on('ds_amb_tableau'), 'la boutique : tableau électrique')
on('ds_amb_tableau').on = false -- le jeu vide ses sons
run('c1s3b', 3328, 704, 2)
T.ok(on('ds_amb_tableau'), 'la boucle repart')
run('c1s4', 2912, 2624, 5)
T.eq(#rain, 1, 'la pluie commence au barrage, une seule fois')
T.ok(rain[1] == true and next(drawers), 'pluie et incendie')
T.ok(on('ds_amb_feu'), 'le feu s\'entend')
T.ok(heard('radio_amb_c1_barrage'), 'poste de l\'armée')
for d in pairs(drawers) do d.draw() end
T.eq(blend, 'alpha', 'le mode de mélange est rendu')
T.ok(street.on, 'le courant tient encore dans la rue du sud')
run('c1s6b', 2048, 2840, 12)
T.ok(not street.on, 'panne du quartier après la morsure')
T.ok(shop.on, 'une lampe hors des zones coupées reste allumée')

-- reprise plus loin (rechargement) : la panne est déjà là, et la nuit du mod n'est pas touchée
street.on = true
ambiance.stop()
for _, c in ipairs(live) do T.ok(not c.on, 'arrêt : ' .. c.name) end
T.ok(not next(drawers), 'arrêt : dessin retiré')
ambiance.stop()
run('c1s6c', 700, 1500, 1)
T.ok(not street.on, 'reprise : le quartier est déjà dans le noir')
ambiance.stop()
street.on, ctx.night = true, true
run('c1s6b', 2048, 2840, 12)
T.ok(street.on, 'de nuit, le mod éteint déjà tout : rien à faire')
ambiance.stop()

-- chapitre 2 : sans zones, les appels et les parasites de Steve seulement
ctx.map, ctx.night, ctx.zones = 'sourdine_2', true, {}
ctx.scenes = { { id = 'c2s1' }, { id = 'c2s2' } }
said, shots = {}, {}
run('c2s2', 100, 100, 80)
T.ok(heard('steve_amb_c2s2') and heard('radio_amb_c2_rumeurs'), 'appels du chapitre 2')
shots = {}
ctx.line, ctx.who = 'steve_amb_c2s2', 'steve'
run('c2s2', 100, 100, 1)
T.eq(shots[1], 'ds_amb_radio_on', 'léger grésillement au stade 2')
T.eq(#shots, 1, 'une fois par réplique')

-- monde sans rien : rien ne casse
ambiance.stop()
_G.sound, _G.priorityRenderer = nil, nil
package.loaded['scripts/log'].write = function() end
ctx.map, ctx.world, ctx.zones, ctx.scenes, ctx.night = 'sourdine_1', {}, zones, scenes, false
run('c1s6b', 2048, 2840, 3)
ambiance.update(0.1, { map = 'autre' })
T.ok(ambiance.getRun() == nil, 'autre carte : arrêt')
end)
T.run()
