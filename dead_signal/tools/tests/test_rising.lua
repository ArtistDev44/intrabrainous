-- Mutator « Morts qui se relèvent » : règles, plafonds, vagues, Fuite, menu, textes.
-- Le vrai goon du jeu et les sauvegardes : test_real_rising.lua.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end

local rising = require('scripts/rising')
local antidote = require('scripts/antidote')
local audio_director = require('scripts/audio_director')
local bootstrap = require('scripts/bootstrap')
local config = require('scripts/config')
local controller = require('scripts/controller')
local darkness = require('scripts/darkness')
local hud = require('scripts/hud')
local wave_director = require('scripts/wave_director')

_G.actor = { DAMAGE_TYPE = { BULLET = 1, EXPLOSION = 2, MELEE = 3, LETHAL = 4 }, EVENTS = { DIED = 'died' } }
_G.game = { EVENTS = {} }
_G.world = {}
local cfg = config.rising
local player, sounds, kills, cutscene
_G.getPlayerActor = function() return player end
audio_director.isLoaded = function() return true end
audio_director.playAt = function(name) sounds[#sounds + 1] = name return true end
darkness.inCutscene = function() return cutscene end
hud.message = function() end
controller.settleExploder = function() return nil end

--- Zombie imité : le jeu n'appelle knockUnconscious que sur un coup de mêlée.
local function newZombie(category, x)
	local npc = { x = x or 500, y = 0, health = 70, viewAngle = 30, angles = 0,
		avatar = { rScaleX = 1, setRenderScale = function(self, sx) self.rScaleX = sx end } }
	function npc:getCenter() return self.x, self.y end
	function npc:isDead() return self.dead == true end
	function npc:isUnconscious() return self.unconscious == true end
	function npc:getMaxHealth() return 70 end
	function npc:setHealth(v) self.health = v end
	function npc:setViewAngle(v) self.viewAngle, self.angles = v, self.angles + 1 end
	function npc:createBlood() end
	function npc:die(_, _, skip)
		self.dead, self.unconscious, self.skip = true, false, skip
		controller:handleEvent(actor.EVENTS.DIED, self)
	end
	function npc:knockUnconscious() self.unconscious = true end
	function npc:awaken() self.unconscious, self.woken = false, (self.woken or 0) + 1 end
	function npc:shoot(kind)
		if self.health <= 0 then return end
		self.health, self.lastDamageType = 0, kind or actor.DAMAGE_TYPE.BULLET
		self:die(player, player)
	end
	local z = { actor = npc, category = category or 'normal',
		wave = controller.director and controller.director.wave or 1 }
	controller.zombies[#controller.zombies + 1] = z
	return npc, z
end

local function start(over, features)
	controller:teardownMode()
	player = { x = 0, y = 0, isDead = function(self) return self.dead == true end,
		getCenter = function(self) return self.x, self.y end,
		getState = function(self) return self.state end }
	sounds, kills, cutscene = {}, 0, false
	config.rising = {}
	for key, value in pairs(cfg) do config.rising[key] = value end
	config.rising.chance = 1
	for key, value in pairs(over or {}) do config.rising[key] = value end
	controller.features = { zombie = true, rising = true }
	for key, value in pairs(features or {}) do controller.features[key] = value end
	controller.mode, controller.currentMapID, controller.currentWorldObj = 'global', 'map', {}
	controller.zombies, controller.horde, controller.director, controller.drops = {}, nil, nil, nil
	controller.gameTime, controller.rngState, controller.makeRng = 0, 7, T.makeRng
	controller.escape = nil
	controller.barricade = { onKill = function() kills = kills + 1 end, restore = function() end }
end

local function step(dt, times)
	for _ = 1, times or 1 do
		controller.gameTime = controller.gameTime + dt
		controller:updateRising(dt)
		controller:pruneZombies()
	end
end

-- ---------------------------------------------------------------------------
-- Règles
-- ---------------------------------------------------------------------------
T.test('réglages : bornés, une valeur absurde ou absente garde le défaut', function()
	local out = rising.sanitize({ chance = 7, delayMin = 30, delayMax = 5, health = 'x', maxBodies = -3 })
	T.assertEqual(out.chance, 1)
	T.assertEqual(out.delayMax, 30)
	T.assertEqual(out.health, rising.DEFAULTS.health)
	T.assertEqual(out.maxBodies, 0)
	for key in pairs(rising.DEFAULTS) do T.assertTrue(cfg[key] ~= nil, key .. ' manque dans config.rising') end
	for key in pairs(cfg) do T.assertTrue(rising.DEFAULTS[key] ~= nil, key .. ' inconnu de rising.lua') end
end)

T.test('environ un sur quatre, et jamais plus de maxBodies en attente', function()
	start({ chance = cfg.chance, maxBodies = 100, delayMin = 600, delayMax = 600 })
	local down = 0
	for round = 1, 100 do
		controller.rngState = round * 1e6
		for _ = 1, 10 do newZombie() end
		step(0.1)
		for i = #controller.zombies, 1, -1 do controller.zombies[i].actor:shoot() end
		down = down + #controller.rising.bodies
		controller.rising:stop(true)
		controller.rising = nil
		step(0.1)
	end
	T.assertTrue(down > 200 and down < 300, 'sur 1000 morts : ' .. down)
	start({ maxBodies = 3 })
	for _ = 1, 10 do newZombie() end
	step(0.1)
	for i = 10, 1, -1 do controller.zombies[i].actor:shoot() end
	T.assertEqual(#controller.rising.bodies, 3)
	step(0.1)
	T.assertEqual(kills, 10, 'chacun est compté, une fois')
end)

T.test('jamais une explosion du mod, ni un explosif qui saute tout seul', function()
	start()
	local npc, z = newZombie()
	step(0.1)
	controller.activeExplosionDepth = 1
	npc:shoot()
	controller.activeExplosionDepth = nil
	T.assertTrue(npc.dead)
	npc, z = newZombie()
	step(0.1)
	z.selfDestruct = true
	npc:shoot()
	T.assertTrue(npc.dead)
end)

T.test('signes avant : complets, discrets, puis le corps reprend sa pose', function()
	start({ delayMin = 5, delayMax = 5 })
	local npc = newZombie()
	step(0.1)
	npc:shoot()
	step(0.1)
	local angles, calls = npc.angles, 0
	while npc.unconscious do
		step(0.1)
		if #sounds > 1 and calls == 0 then calls = controller.gameTime end
		T.assertTrue(math.abs(npc.viewAngle - 30) <= 7 and math.abs(npc.avatar.rScaleX - 1) <= 0.08)
		if #sounds < 2 then T.assertEqual(npc.angles, angles, 'immobile avant le râle') end
	end
	T.assertEqual(#sounds, 2, 'râle de la chute, puis un seul râle étouffé')
	T.assertEqual(sounds[2], rising.SOUND)
	T.assertNear(controller.gameTime - calls, cfg.warning, 0.15)
	T.assertTrue(npc.angles - angles >= 8, 'plusieurs tressaillements')
	T.assertEqual(npc.viewAngle, 30)
	T.assertEqual(npc.avatar.rScaleX, 1)
	T.assertEqual(npc.woken, 1)
end)

T.test('porté ou en train d être achevé : il attend, puis prévient de nouveau', function()
	for _, hold in ipairs({ 'carried', 'body', 'target' }) do
		start({ delayMin = 5, delayMax = 5 })
		local npc = newZombie()
		step(0.1)
		npc:shoot()
		step(0.1, 40)
		T.assertEqual(#sounds, 2, 'il se trahissait déjà')
		if hold == 'carried' then npc.carried = true else player.state = { [hold] = npc } end
		step(0.1, 200)
		T.assertTrue(npc.unconscious, hold)
		T.assertEqual(npc.viewAngle, 30, hold)
		npc.carried, player.state = nil, nil
		step(0.1, math.floor(cfg.warning * 10) - 2)
		T.assertTrue(npc.unconscious, hold .. ' : jamais sans avertissement')
		T.assertEqual(#sounds, 3, hold)
		step(0.1, 4)
		T.assertFalse(npc.unconscious, hold)
	end
end)

T.test('pause, cinématique ou joueur mort : les corps attendent', function()
	start({ delayMin = 5, delayMax = 5 })
	local npc = newZombie()
	step(0.1)
	npc:shoot()
	step(0, 500)
	cutscene = true
	step(0.1, 500)
	cutscene, player.dead = false, true
	step(0.1, 500)
	T.assertTrue(npc.unconscious)
	T.assertEqual(kills, 1, 'compté malgré la pause')
	player.dead = false
	step(0.1, 52)
	T.assertFalse(npc.unconscious)
end)

T.test('hors du jeu : corps jeté dans une benne ou retiré du monde, oublié', function()
	start()
	local thrown, removed = newZombie(), newZombie()
	step(0.1)
	thrown:shoot()
	removed:shoot()
	step(0.1)
	T.assertEqual(controller:risingBodies(), 2)
	thrown.getState = function() return { id = 'goon_inside_dumpster' } end
	removed._isValid = false
	step(0.1)
	T.assertEqual(controller:risingBodies(), 0)
	step(1, 60)
	T.assertEqual(thrown.woken, nil)
end)

T.test('erreur pendant le tirage ou la chute : le zombie meurt normalement', function()
	start()
	local npc = newZombie()
	npc.knockUnconscious = function() error('panne') end
	step(0.1)
	npc:shoot()
	T.assertTrue(npc.dead)
	T.assertEqual(kills, 1)
end)

-- ---------------------------------------------------------------------------
-- Vagues, Fuite, plafonds
-- ---------------------------------------------------------------------------
T.test('Vagues : la vague se termine sans attendre le relevé, score une seule fois', function()
	start(nil, { waves = true })
	local director = wave_director.new(config.waves, T.makeRng(1))
	controller.director = director
	director:start()
	director:prepareWave()
	director:beginWave()
	director.queue, director.groupLeft, director.state = {}, 0, 'combat'
	local npc, z = newZombie()
	step(0.1)
	npc:shoot()
	step(0.1)
	local score = director.score
	T.assertEqual(score, config.zombies.normal.score)
	T.assertEqual(director.alive, 0, 'plus aucun vivant à tuer')
	for _ = 1, 100 do director:update(0.1, 1) end
	T.assertEqual(director.state, 'intermission', 'la vague est finie, le corps toujours au sol')
	T.assertTrue(npc.unconscious)
	T.assertEqual(director.totalKills.normal, 1)
	director:beginWave()
	director.queue, director.state = {}, 'combat'
	step(0.5, 60)
	T.assertEqual(npc.woken, 1)
	T.assertFalse(controller:isCurrentWaveZombie(z), 'relevé : hors de la vague en cours')
	T.assertEqual(director.alive, 0)
	npc:shoot()
	step(0.1, 2)
	T.assertTrue(npc.dead)
	T.assertEqual(director.score, score)
	T.assertEqual(director.totalKills.normal, 1)
	T.assertEqual(kills, 1)
end)

T.test('plafond de zombies : un corps au sol garde sa place, relevé il la reprend', function()
	start(nil, { waves = true })
	local seen
	controller.director = { wave = 1, syncAlive = function(_, _, others) seen = others end,
		notifyKilled = function() end, totalKills = {}, score = 0 }
	local npc = newZombie()
	step(0.1)
	T.assertEqual(seen, 0)
	npc:shoot()
	step(0.1)
	T.assertEqual(seen, 1)
	step(0.5, 60)
	T.assertEqual(seen, 1)
	npc:shoot()
	step(0.1, 2)
	T.assertEqual(seen, 0)
end)

T.test('Fuite : la horde compte les corps qui vont se relever dans son plafond', function()
	start(nil, { escape = true })
	local alive
	controller.playerDead = false
	controller.escape = { phase = 'x', isRunning = function() return true end, isActive = function() return true end,
		noteKill = function() end, wantsExit = function() return false end, wantsPoints = function() return false end,
		update = function(_, _, _, _, count) alive = count return {} end }
	local endEscape = controller.endEscape
	controller.endEscape = function(self) self.escape = nil end
	local first = newZombie()
	newZombie()
	step(0.1)
	first:shoot()
	step(0.1)
	T.assertEqual(#controller.zombies, 1)
	controller:stepEscape(0.1)
	T.assertEqual(alive, 2)
	step(0.5, 60)
	controller:stepEscape(0.1)
	T.assertEqual(alive, 2, 'jamais un de plus une fois relevé')
	controller:teardownMode()
	controller.endEscape = endEscape
end)

-- ---------------------------------------------------------------------------
-- Banc d'essai, carte ANTIDOTE, fin
-- ---------------------------------------------------------------------------
T.test('forceNearest : le plus proche tombe, prévient, se relève ; rien à faire : nil', function()
	start({ chance = 0, delayMin = 20, delayMax = 20 })
	step(0.1)
	T.assertEqual(controller.rising:forceNearest(), nil)
	newZombie('exploder', 50)
	local far, near = newZombie('normal', 900), newZombie('normal', 200)
	step(0.1)
	T.assertEqual(controller.rising:forceNearest(), 'zombie')
	T.assertTrue(near.unconscious)
	T.assertEqual(far.unconscious, nil)
	step(0.1, math.floor(cfg.warning * 10) - 2)
	T.assertTrue(near.unconscious)
	step(0.1, 4)
	T.assertFalse(near.unconscious)
	far.x = 100
	T.assertEqual(controller.rising:forceNearest(), 'zombie')
	controller.rising.bodies[1].left = 15
	T.assertEqual(controller.rising:forceNearest(), 'corps', 'un corps au sol est avancé')
	T.assertEqual(controller.rising.bodies[1].left, cfg.warning)
end)

T.test('ANTIDOTE : trois ou quatre corps, répartis, dans l ordre du trajet, sans doublon', function()
	local waking = antidote.wakingBodies
	local objects, gone = {}, 0
	for i = 1, 26 do objects[i] = { rank = i, getCenter = function() return 1e5 + i, 0 end } end
	antidote.wakingBodies = function() return objects, gone end
	local sizes = {}
	for seed = 1, 60 do
		start()
		controller.currentMapID, controller.rngState = antidote.MAP_ID, seed * 1e6
		step(0.1)
		local plan = controller.rising.plan
		sizes[#plan] = true
		for i = 2, #plan do T.assertTrue(plan[i].object.rank > plan[i - 1].object.rank) end
		T.assertTrue(plan[#plan].object.rank > 13 and plan[1].object.rank < 13, 'du début à la fin')
	end
	T.assertTrue(sizes[3] and sizes[4] and not sizes[2] and not sizes[5])
	for left, wanted in pairs({ [2] = 2, [4] = 0, [9] = 0 }) do
		gone = left
		start({ mapBodiesMin = 4 })
		controller.currentMapID = antidote.MAP_ID
		step(0.1)
		T.assertEqual(#controller.rising.plan, wanted, left .. ' déjà relevés')
	end
	antidote.wakingBodies = function() error('illisible') end
	start()
	controller.currentMapID = antidote.MAP_ID
	step(0.1, 2)
	T.assertEqual(#controller.rising.plan, 0, 'le reste du mutator continue')
	antidote.wakingBodies = waking
	start()
	step(0.1)
	T.assertEqual(#controller.rising.plan, 0, 'autres cartes : aucun corps de décor')
end)

T.test('ANTIDOTE : ni le premier corps, ni un couloir sans issue, ni un corps sans matériel', function()
	-- Grille d'essai de 8 px : une allée ouverte de 40 cases de haut, et au bout de
	-- celle-ci un couloir sans issue de 3 cases.
	local w, open = 300, {}
	for x = 0, 299 do
		for y = 0, 39 do
			if x < 200 or y < 3 then open[y * w + x + 1] = x end
		end
	end
	local saved = package.loaded['scripts/guide']
	package.loaded['scripts/guide'] = { new = function()
		return { w = w, field = function(_, _, _, owned)
			T.assertFalse(owned.evacuation == true, 'jamais par l issue de secours')
			return open
		end, cellAt = function(_, cells, x, y)
			local cell = math.floor(y / 8) * w + math.floor(x / 8) + 1
			return cells[cell] and cell or nil
		end }
	end }
	local world = { objects = {}, mapObjectDataBySMI = {} }
	local function add(class, cx, cy, quad)
		local object = { class = class, quad = quad, getCenter = function() return cx * 8 + 4, cy * 8 + 4 end }
		world.objects[#world.objects + 1] = object
		world.mapObjectDataBySMI[#world.objects] = object
		return object
	end
	local function body(cx, cy, loot)
		if loot then add(loot, cx + 3, cy) end
		return add('map_decor', cx, cy, 'truck_death_3_8')
	end
	body(5, 20, 'ammo_pickup')
	local good, better = body(60, 20, 'bandage'), body(120, 20, 'armor')
	body(90, 20)
	body(290, 1, 'dropped_weapon')
	add('map_decor', 100, 20, 'truck_2')
	local list, gone = antidote.wakingBodies(world)
	T.assertEqual(#list, 2)
	T.assertTrue(list[1] == good and list[2] == better, 'dans l ordre du trajet')
	T.assertEqual(gone, 0)
	world.mapObjectDataBySMI.old = { quad = 'bandit1_death_1_15' }
	T.assertEqual(select(2, antidote.wakingBodies(world)), 1, 'corps déjà relevé, retiré de la carte')
	package.loaded['scripts/guide'] = saved
end)

T.test('retour au menu ou rechargement : tout est oublié, les enveloppes sont inertes', function()
	start({ delayMin = 5, delayMax = 5 })
	local npc, other = newZombie(), newZombie()
	step(0.1)
	npc:shoot()
	step(0.1, 30)
	T.assertTrue(#sounds > 1)
	controller:teardownMode()
	T.assertEqual(controller.rising, nil)
	T.assertEqual(npc.viewAngle, 30)
	T.assertEqual(npc.dead, nil, 'le monde s en va : on ne tue personne')
	other:shoot()
	T.assertTrue(other.dead, 'sans partie, le jeu reprend la main')
end)

T.test('panne en pleine partie : abandonné une fois, les corps meurent, le jeu continue', function()
	start()
	local npc = newZombie()
	step(0.1)
	npc:shoot()
	step(0.1)
	controller.rising.watchMap = function() error('panne') end
	controller.updateGlobal = function() end
	for _, name in ipairs({ 'updateAmbientOverlay', 'updateDarkness', 'updateHud' }) do
		controller[name] = function() end
	end
	audio_director.update = function() end
	controller:update(0.1)
	T.assertTrue(controller.risingFailed)
	T.assertEqual(controller.rising, nil)
	T.assertTrue(npc.dead)
	controller:update(0.1)
	T.assertEqual(controller.rising, nil, 'jamais relancé dans cette partie')
	controller:teardownMode()
	T.assertEqual(controller.risingFailed, nil, 'la partie suivante repart')
end)

T.test('menu : sixième mutator, décoché, active Zombie, se combine avec tous', function()
	local features, mutators = {}, {}
	local stub = { start = function() end, stop = function() end,
		setFeature = function(_, name, enabled) features[name] = enabled end }
	local api = bootstrap.new({
		game = { registerDifficultyMutators = function(data) mutators[data.id] = data end },
		maps = {}, events = {}, translation = {}, _T = function(_, fallback) return fallback end,
		print = function() end,
		require = function(name) return name == 'scripts/controller' and stub or {} end,
	})
	api.start()
	T.assertFalse(api.isActive())
	T.assertFalse(api.isFeatureActive('rising'))
	mutators.rising:apply()
	T.assertTrue(features.rising and features.zombie)
	T.assertFalse(api.isFeatureActive('zombie'), 'la case Zombie du menu reste décochée')
	for _, id in ipairs({ 'waves', 'night', 'infection', 'escape' }) do mutators[id]:apply() end
	T.assertTrue(features.rising and features.night and features.infection and features.escape)
	T.assertFalse(features.waves, 'Fuite remplace toujours Vagues')
	mutators.escape:remove()
	mutators.infection:remove()
	T.assertTrue(features.rising and features.zombie and features.waves)
	mutators.rising:remove()
	T.assertFalse(features.rising or features.zombie)
	T.assertTrue(controller:setFeature('rising', false), 'connu du contrôleur')
end)

T.test('textes : français et anglais, les mêmes dans le menu et en partie', function()
	local texts, boot, shown = {}, {}, {}
	_G.translation = { addBulk = function(lang, list)
		texts[lang] = texts[lang] or {}
		for key, value in pairs(list) do texts[lang][key] = value end
	end }
	package.loaded['localization/fr'], package.loaded['localization/en'] = nil, nil
	require('localization/fr')
	require('localization/en')
	bootstrap.new({
		game = { registerDifficultyMutators = function(data) shown[data.id] = data end }, maps = {}, events = {},
		translation = { addBulk = function(lang, list)
			boot[lang] = boot[lang] or {}
			for key, value in pairs(list) do boot[lang][key] = value end
		end },
		_T = function(_, fallback) return fallback end, print = function() end, require = function() return {} end,
	}).start()
	for _, key in ipairs({ 'ds_mutator_rising_name', 'ds_mutator_rising_description' }) do
		T.assertEqual(boot.fr and boot.fr[key], texts.fr[key], key)
	end
	T.assertEqual(texts.fr.ds_mutator_rising_name, 'Morts qui se relèvent')
	T.assertEqual(texts.en.ds_mutator_rising_name, 'Rising Dead')
	T.assertEqual(shown.rising.display, texts.en.ds_mutator_rising_name)
	T.assertEqual(shown.rising.description, texts.en.ds_mutator_rising_description)
	-- Aucun message quand un mort se relève : le joueur le sait (demande du 26/12).
	local source = assert(io.open('../../files/scripts/rising.lua')):read('*a')
	T.assertEqual(source:find('hud.message', 1, true), nil)
end)

T.run()
