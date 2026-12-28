-- Campagne SOURDINE (scripts/sourdine_campaign.lua) : le chapitre 1 de bout en bout avec les vraies
-- zones de la carte, la reprise après mort et après sauvegarde. Le jeu est simulé.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local texts = {}
_G.translation = { addBulk = function(language, t)
	texts[language] = texts[language] or {}
	for k, v in pairs(t) do texts[language][k] = v end
end, defaultTexts = { en = {}, fr = {} } }
_G._T = function(key, default) return texts.fr and texts.fr[key] or default end

local saves, finished, loaded = 0, 0, {}
_G.game = { difficulty = { id = 'throwback' }, finishLevel = function() finished = finished + 1 end,
	savePlayerPersistentData = function() end,
	loadMap = function(id, restart) assert(restart == nil) loaded[#loaded + 1] = id end }
local player = { x = 0, y = 0, keys = {}, setPos = function(self, x, y) self.x, self.y = x, y end,
	hasKey = function(self, id) return self.keys[id] == true end,
	addKey = function(self, id) self.keys[id] = true end }
_G.getPlayerActor = function() return player end

local sniper = {}
package.loaded['scripts/steve_sniper'] = { INPUT_DEPTH = 389, getState = function() return sniper.state end,
	underRoof = function(x, y, rects)
		for _, r in ipairs(rects or {}) do
			if x >= r.x0 and x <= r.x1 and y >= r.y0 and y <= r.y1 then return true end
		end
		return false
	end }
package.loaded['scripts/radio'] = { checkpoint = function() saves = saves + 1 end }
package.loaded['scripts/bonus_window'] = { canOpen = function() return true end }
package.loaded['scripts/hud'] = { message = function() end }
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/global_mode'] = { isWalkable = function() return true end }
-- écrans et repères : le chemin réel est simulé par test_sourdine_parcours.lua
local screens, showing = {}, false
package.loaded['scripts/intro'] = { show = function(lines) screens[#screens + 1] = lines return true end,
	isShowing = function() return showing end }
package.loaded['scripts/sourdine_art'] = { INTRO = { { image = 'x', key = 'ds_sd_intro_1' } },
	BITE = { { image = 'y', key = 'ds_sd_bite_1' } } }
package.loaded['scripts/mod_keys'] = { label = function() return 'I' end, bound = function() return nil end,
	name = tostring, matches = function(_, key) return key == 'i' end }
package.loaded['scripts/sourdine_world'] = { new = function()
	WORLD_VIEW = { model = {}, attach = function() end, stop = function() end, overview = function() end,
		route = function(_, _, _, target) return target.x, target.y, 1 end }
	return WORLD_VIEW
end }
local handler
_G.inputService = { addHandler = function(_, h) handler = h end, removeHandler = function() handler = nil end }

local campaign = require('scripts/sourdine_campaign')
local zones = require('scripts/sourdine_zones_1')

--- Portes du trajet simulées : celles de la carte (zones.verrous).
local function newDoor(at_)
	return { class = 'door', locked = false, opened = false, at = at_,
		getCenter = function() return at_.x, at_.y end, isOpened = function(o) return o.opened end,
		setLocked = function(o, v) o.locked = v end, startClosing = function(o) o.opened = false end }
end

local function mapDoors(owner)
	local gates, objects = {}, {}
	for k, g in ipairs(zones.verrous) do gates[k] = newDoor(g) objects[#objects + 1] = gates[k] end
	owner.currentWorldObj.objects = objects
	return gates
end

local function newOwner(resumed)
	local owner = { zombies = {}, features = {}, currentWorldObj = {}, resumed = resumed, spawned = {},
		rng = T.makeRng(7), dead = false }
	owner.gates = mapDoors(owner)
	function owner:getPlayerPos() return player.x, player.y end
	function owner:isPlayerDead() return self.dead end
	function owner:isDormantZombie(z) return z.dormant == true end
	function owner:playerSeesPoint() return false end
	function owner:spawnZombieAt(category, x, y, opts)
		local z = { category = category, dormant = opts.dormant, opts = opts,
			actor = { getCenter = function() return x, y end } }
		self.zombies[#self.zombies + 1] = z
		self.spawned[#self.spawned + 1] = z
		return z
	end
	return owner
end

local function tick(owner, seconds)
	for _ = 1, math.floor(seconds * 10 + 0.5) do campaign.update(owner, 0.1) end
end

local function go(owner, x, y, seconds)
	player.x, player.y = x, y
	tick(owner, seconds or 0.2)
end

local function sceneID()
	local run = campaign.getRun()
	return run and run.chapter.scenes[run.mem.scene].id
end

local START = zones.c1s1.route[1]

local function fresh(resumed)
	screens = {}
	campaign.stop()
	campaign.forget()
	saves, finished, loaded, sniper.state = 0, 0, {}, nil
	player.x, player.y = START.x, START.y
	player.keys = {}
	local owner = newOwner(resumed)
	T.assertTrue(campaign.start(owner, 'sourdine_1'), 'démarrage')
	return owner
end

local ORDER = {}
for i, s in ipairs(campaign.CHAPITRES[1].scenes) do ORDER[i] = s.id end

--- Remplit le but de la scène en cours : la scène suivante commence.
local function goal(owner)
	local id = sceneID()
	local s, z = campaign.CHAPITRES[1].scenes[campaign.getRun().mem.scene], zones[id]
	owner.zombies = {}
	if id == 'c1s6' then
		go(owner, z.door.x + 40, z.door.y, 0.4)
	elseif s.prendre then
		for _, p in ipairs(z.points) do go(owner, p.x, p.y, (s.duree or 0) + 1) end
		if s.vers then go(owner, z.lieux[s.vers].x, z.lieux[s.vers].y, 0.3) end
	else
		go(owner, z.x, z.y, 0.3)
	end
end

local function side(d, depth) return d.x + d.dx * depth, d.y + d.dy * depth end

--- Le but, puis les portes qu'il ouvre : franchies, elles se referment derrière.
local function complete(owner)
	local id = sceneID()
	local k = campaign.getRun().mem.scene
	goal(owner)
	if k == #ORDER then return end
	T.assertEqual(sceneID(), ORDER[k + 1], id .. ' : but atteint')
	for i, d in ipairs(zones.verrous) do
		if d.apres == k then
			local x, y = side(d, -40)
			go(owner, x, y)
			T.assertFalse(owner.gates[i].locked, id .. ' : porte ' .. i .. ' ouverte devant')
			owner.gates[i].opened = true
			x, y = side(d, 60)
			go(owner, x, y)
			if d.reste then
				T.assertFalse(owner.gates[i].locked, id .. ' : porte ' .. i .. ' reste ouverte')
			else
				T.assertTrue(owner.gates[i].locked and not owner.gates[i].opened, id .. ' : porte ' .. i .. ' refermée')
			end
		end
	end
end

local function upTo(owner, id)
	while sceneID() ~= id do complete(owner) end
end

T.test('mutators imposés par chapitre ; les autres cartes ne sont pas touchées', function()
	local f = campaign.features('sourdine_1')
	T.assertTrue(f.zombie)
	T.assertFalse(f.waves or f.scavenge or f.escape or f.night or f.infection or f.rising)
	T.assertTrue(campaign.features('sourdine_2').night)
	T.assertEqual(campaign.features('antidote'), nil)
	local controller = require('scripts/controller')
	controller.features = { zombie = false, waves = true, night = true }
	controller:syncMapFeatures('sourdine_1')
	T.assertTrue(controller.features.zombie)
	T.assertFalse(controller.features.waves or controller.features.night)
	controller:setFeature('night', true)
	T.assertFalse(controller.features.night, 'imposée')
	controller:syncMapFeatures('iv2_map3')
	T.assertTrue(controller.features.waves and controller.features.night, 'choix du menu rendus')
end)

T.test("un chapitre terminé laisse retirer ses modificateurs, pas avant", function()
	local progress = require('scripts/sourdine_progress')
	local stored = {}
	progress.reset({ storage = { read = function(k) return stored[k] end,
		write = function(k, v) stored[k] = v end } })
	local asked = { night = false, infection = false, rising = true }
	T.assertEqual(next(campaign.removed('sourdine_2', asked)), nil)
	progress.done(2, 3, nil, nil)
	local removed = campaign.removed('sourdine_2', asked)
	T.assertTrue(removed.night and removed.infection and not removed.rising, 'décochés retirés')
	T.assertTrue(campaign.features('sourdine_2', removed).night == false, 'sans vision de nuit')
	progress.done(3, nil, nil, nil)
	T.assertTrue(progress.completed(3), 'le dernier chapitre aussi')
	progress.reset()
end)

T.test('toute réplique citée par une scène a son texte, et les zones du chapitre 1 existent', function()
	require('localization/sourdine')
	local function check(keys, id)
		for _, key in ipairs(keys or {}) do
			T.assertTrue(texts.fr['ds_sd_' .. key] ~= nil, id .. ' : ' .. key)
		end
	end
	for _, chapter in ipairs(campaign.CHAPITRES) do
		for _, s in ipairs(chapter.scenes) do
			check({ 'obj_' .. s.id }, s.id)
			for _, field in ipairs({ 'debut', 'fin', 'porte', 'debut_dedans', 'arrive', 'palier', 'vaincu' }) do
				check(s[field], s.id)
			end
			for _, list in ipairs(s.prises or {}) do check(list, s.id) end
			for _, rule in ipairs(s.quand or {}) do check({ unpack(rule, 2) }, s.id) end
			if s.indice then check({ s.indice.key }, s.id) end
		end
	end
	for _, s in ipairs(campaign.CHAPITRES[1].scenes) do T.assertTrue(zones[s.id] ~= nil, s.id) end
end)

T.test('chapitre 1 : treize étapes, chaque porte attend son but et se referme derrière', function()
	local owner = fresh(false)
	T.assertEqual(#ORDER, 13)
	T.assertEqual(#zones.verrous, 12)
	T.assertEqual(sceneID(), 'c1s1')
	for k = 1, 12 do
		tick(owner, 0.2)
		for i, d in ipairs(zones.verrous) do
			if d.apres >= k then T.assertTrue(owner.gates[i].locked, ORDER[k] .. ' : porte ' .. i .. ' verrouillée') end
		end
		-- à la deuxième scène, Steve monte encore : pas de tir avant qu'il soit sur le toit
		if k == 2 then
			T.assertFalse(owner.sniperSupport == true, 'tir pendant la montée')
			for _ = 1, 300 do tick(owner, 0.2) end
		end
		T.assertEqual(owner.sniperSupport == true, campaign.CHAPITRES[1].scenes[k].sniper == true, ORDER[k] .. ' tir')
		complete(owner)
	end
	T.assertEqual(sceneID(), 'c1s6c')
	-- les trois gestes dans l'ordre : le troisième ne se prend pas en premier
	local points = zones.c1s6c.points
	go(owner, points[3].x, points[3].y, 1)
	T.assertEqual(campaign.getRun().count, 0)
	complete(owner)
	tick(owner, 200)
	T.assertEqual(#screens, 2, 'introduction puis morsure')
	T.assertEqual(loaded[1], 'sourdine_2', 'le chapitre suivant')
	T.assertEqual(finished, 0)
	T.assertEqual(campaign.getRun(), nil)
	T.assertTrue(saves >= 4, 'points de reprise : ' .. saves)
end)

T.test('sprinteurs à la rue du sud seulement', function()
	local difficulty = require('scripts/sourdine_difficulty')
	for _, id in ipairs(ORDER) do
		T.assertEqual(difficulty.scene(id).effectifs.sprinter > 0, id == 'c1s6b', id)
		for _, p in ipairs(zones[id].spawns) do T.assertEqual(p.kind == 'sprinter', id == 'c1s6b', id) end
	end
end)

T.test('porte ouverte : revenir en arrière ne la referme pas devant le joueur', function()
	local owner = fresh(false)
	goal(owner)
	local d = zones.verrous[1]
	local x, y = side(d, -40)
	go(owner, x, y, 0.3)
	go(owner, START.x, START.y, 1)
	T.assertFalse(owner.gates[1].locked)
	go(owner, x, y, 0.3)
	T.assertFalse(owner.gates[1].locked)
	-- à l'autre bout de la carte, sans l'avoir passée : toujours ouverte
	go(owner, zones.c1s4.x, zones.c1s4.y, 0.3)
	T.assertFalse(owner.gates[1].locked)
end)

T.test('repli : resté près du but sans que la condition se déclenche, l étape passe quand même', function()
	local owner = fresh(false)
	-- un sac inatteignable (80 px à côté) finit dans le sac
	local p = zones.c1s1.points[1]
	go(owner, p.x + 80, p.y, campaign.STUCK_TIME - 5)
	T.assertEqual(campaign.getRun().count, 0)
	go(owner, p.x + 80, p.y, 6)
	T.assertEqual(campaign.getRun().count, 1)
	upTo(owner, 'c1s1b')
	local z = zones.c1s1b
	go(owner, z.x + z.r + 40, z.y, campaign.STUCK_TIME + 1)
	T.assertEqual(sceneID(), 'c1s2')
end)

T.test('clouer : un pas de côté n efface pas le travail fait', function()
	local owner = fresh(false)
	upTo(owner, 'c1s5')
	local p = zones.c1s5.points[1]
	go(owner, p.x, p.y, 2)
	go(owner, p.x + 90, p.y, 0.5)
	go(owner, p.x, p.y, 2)
	T.assertEqual(sceneID(), 'c1s6')
end)

T.test('mort à chaque étape : reprise au départ de l étape, porte fermée derrière, finissable', function()
	for k = 1, 13 do
		local owner = fresh(false)
		upTo(owner, ORDER[k])
		owner.dead = true
		tick(owner, 1)
		campaign.stop(owner)
		player.x, player.y = START.x, START.y
		local again = newOwner(false) -- monde rechargé : portes de la carte
		campaign.start(again, 'sourdine_1')
		tick(again, 0.3)
		T.assertEqual(sceneID(), ORDER[k])
		if k > 1 then
			T.assertEqual(player.x, zones[ORDER[k]].route[1].x, ORDER[k])
			T.assertEqual(player.y, zones[ORDER[k]].route[1].y, ORDER[k])
		end
		for i, d in ipairs(zones.verrous) do
			if d.apres < k - 1 and not d.reste then T.assertTrue(again.gates[i].locked, ORDER[k] .. ' : porte ' .. i .. ' derrière') end
			if d.apres >= k then T.assertTrue(again.gates[i].locked, ORDER[k] .. ' : porte ' .. i .. ' devant') end
		end
		complete(again)
	end
end)

T.test('sauvegarde à chaque étape : la porte qui vient de s ouvrir le reste', function()
	for k = 1, 12 do
		for _, done in ipairs({ false, true }) do
			local owner = fresh(false)
			upTo(owner, ORDER[k])
			if done then goal(owner) else tick(owner, 0.3) end
			local n = done and k + 1 or k
			local x, y = player.x, player.y
			local data = campaign.capture()
			T.assertEqual(data.scene, n)
			campaign.stop(owner)
			campaign.forget()
			campaign.stash({ ds_sourdine = data })
			local again = newOwner(true)
			campaign.start(again, 'sourdine_1')
			tick(again, 0.3)
			T.assertEqual(sceneID(), ORDER[n])
			T.assertEqual(player.x, x, 'la position est celle de la sauvegarde')
			T.assertEqual(player.y, y)
			if done then
				for i, d in ipairs(zones.verrous) do
					if d.apres == k then T.assertFalse(again.gates[i].locked, ORDER[k] .. ' : porte ouverte') end
				end
			end
		end
	end
end)

T.test('sauvegarde d un ancien trajet : le chapitre recommence au camp', function()
	campaign.stop()
	campaign.forget()
	campaign.stash({ ds_sourdine = { map = 'sourdine_1', scene = 5, dites = {} } })
	player.x, player.y = 1500, 1000
	campaign.start(newOwner(true), 'sourdine_1')
	T.assertEqual(sceneID(), 'c1s1')
	T.assertEqual(player.x, START.x)
end)

T.test('indice : la touche Interagir près du lieu, une seule fois', function()
	local owner = fresh(false)
	upTo(owner, 'c1s2b')
	T.assertFalse(handler:handleKeyPress('e'))
	local p = zones.c1s2b.indices[1]
	go(owner, p.x, p.y)
	T.assertTrue(handler:handleKeyPress('e'))
	T.assertTrue(campaign.getRun().mem.dites.indice_c1s2)
	tick(owner, 0.2)
	T.assertFalse(handler:handleKeyPress('e'))
end)

T.test('Interagir prend à côté sans attendre ; la porte s ouvre au dernier objet', function()
	local owner = fresh(false)
	tick(owner, 0.3)
	T.assertEqual(#screens, 1, 'introduction')
	T.assertTrue(campaign.getRun().help.text ~= nil)
	local points = zones.c1s1.points
	go(owner, points[1].x + 40, points[1].y, 0.1)
	T.assertTrue(handler:handleKeyPress('e'))
	T.assertEqual(campaign.getRun().count, 1)
	go(owner, points[2].x, points[2].y, 1)
	go(owner, points[3].x, points[3].y, 1)
	T.assertEqual(sceneID(), 'c1s1b')
end)

T.test('la maison : une porte à clouer, sans siège', function()
	local owner = fresh(false)
	upTo(owner, 'c1s5')
	local from = zones.c1s5.route[1]
	go(owner, from.x, from.y)
	local before = #owner.spawned
	tick(owner, 120)
	T.assertEqual(#owner.spawned, before, 'aucune arrivée')
	local p = zones.c1s5.points[1]
	go(owner, p.x, p.y, 1)
	T.assertEqual(sceneID(), 'c1s5', 'clouer prend du temps')
	go(owner, p.x, p.y, 3)
	T.assertEqual(sceneID(), 'c1s6')
	T.assertTrue(campaign.getRun().view.model.boards ~= nil, 'les planches se voient')
end)

T.test('mordu à la grille ; Steve suit sans balles jusqu au quai', function()
	local owner = fresh(false)
	upTo(owner, 'c1s6')
	local run = campaign.getRun()
	T.assertEqual(run.bite, nil)
	T.assertTrue(handler:handleKeyPress('i'), 'Steve n est plus à sa lunette')
	complete(owner)
	tick(owner, 20)
	T.assertTrue(run.bite ~= nil and run.mem.dites.c1s6_4)
	T.assertTrue(handler:handleKeyPress('i'))
	T.assertTrue(campaign.capture().bitten ~= nil)
	T.assertTrue(run.view.model.steve ~= nil and run.view.model.steve.hurt)
	-- la grille franchie est refermée derrière Sean
	T.assertTrue(run.mem.dites.c1s6_9 and run.mem.dites.c1s6_10)
end)

T.test('boss : directeur inerte le temps du combat, scène jamais bloquée', function()
	local bosses = require('scripts/sourdine_bosses')
	local launch, done = bosses.lancer, bosses.termine
	local finishedBoss = false
	bosses.lancer = function(_, _, opts) opts.surEvenement('arrive') return true end
	bosses.termine = function() return finishedBoss end
	package.loaded['scripts/sourdine_zones_2'] = { c2s6 = { x = 100, y = 100, r = 50 } }
	local chapter = campaign.CHAPITRES[2]
	local scenes = chapter.scenes
	chapter.scenes = { scenes[6] }
	campaign.forget()
	local owner = newOwner(false)
	player.x, player.y = 100, 100
	campaign.start(owner, 'sourdine_2')
	tick(owner, 1)
	T.assertTrue(owner.director.inerte)
	T.assertTrue(campaign.getRun().mem.dites.c2s6_1)
	T.assertEqual(sceneID(), 'c2s6')
	finishedBoss = true
	tick(owner, 0.2)
	T.assertEqual(owner.director, nil)
	chapter.scenes = scenes
	bosses.lancer, bosses.termine = launch, done
	campaign.stop(owner)
end)

T.test('une panne ne fait pas planter le jeu', function()
	local owner = fresh(false)
	owner.getPlayerPos = function() error('boum') end
	tick(owner, 1)
	T.assertTrue(campaign.getRun().failed)
	for k = 1, 12 do T.assertFalse(owner.gates[k].locked, 'panne : porte ' .. k .. ' ouverte') end
	campaign.stop(owner)
	T.assertFalse(campaign.start(owner, 'iv2_map3'))
end)

T.test('courant, médicament, tas à brûler et tourelle offerte se voient', function()
	local darkness = require('scripts/darkness')
	local realClarity, clarity = darkness.setClarity, nil
	darkness.setClarity = function(v) clarity = v end
	local ammo, door = 0, { class = 'door', locked = false, opened = false,
		getCenter = function() local d = require('scripts/sourdine_zones_2').c2s6.tas.porte return d.x + 8, d.y + 8 end, isOpened = function(o) return o.opened end,
		setLocked = function(o, v) o.locked = v end }
	player.getAmmo = function() return ammo end
	player.getViewAngle = function() return 0 end
	player.getMaxHealth = function() return 100 end
	local boss = require('scripts/boss')
	local realGive = boss.giveMolotovs
	boss.giveMolotovs = function(n) ammo = math.max(ammo, n) return true end

	showing = false
	package.loaded['scripts/sourdine_zones_2'] = nil -- remplacées par un test précédent
	campaign.stop()
	campaign.forget()
	local function at(scene)
		campaign.stash({ ds_sourdine = { map = 'sourdine_2', scene = scene, v = campaign.MAP_VERSION,
			dites = { intro = true } } })
		local owner = newOwner(true)
		owner.currentWorldObj.objects = { door }
		T.assertTrue(campaign.start(owner, 'sourdine_2'))
		return owner
	end

	local z2 = require('scripts/sourdine_zones_2')
	local tableau, medicaments, tas = z2.c2s3.points[1], z2.c2s4.points[1], z2.c2s6.tas
	local owner = at(3)
	go(owner, tableau.x - 90, tableau.y, 3)
	T.assertEqual(clarity, 0, 'noir avant le tableau')
	go(owner, tableau.x, tableau.y, 7)
	T.assertEqual(sceneID(), 'c2s4')
	go(owner, tableau.x - 90, tableau.y, 3)
	T.assertEqual(clarity, campaign.LIGHT, 'la lumière revient')
	T.assertEqual(owner.infectionBrake, nil)
	local model = { exposure = 40, calm = 3 }
	owner.infection = { model = model }
	go(owner, medicaments.x, medicaments.y, 1)
	T.assertEqual(sceneID(), 'c2s5')
	T.assertEqual(model.exposure, 40, 'les antiviraux ne guérissent pas')
	T.assertEqual(model.calm, 3, 'ils n effacent rien')
	T.assertEqual(owner.infectionBrake, campaign.BRAKE, 'ils ralentissent l infection')
	campaign.stop(owner)
	T.assertEqual(clarity, 0)

	owner = at(6)
	go(owner, tas.x, tas.y, 0.5)
	T.assertTrue(door.locked, 'la porte est barrée')
	T.assertEqual(ammo, 2)
	T.assertFalse(campaign.getRun().burnt)
	ammo = 1
	go(owner, tas.x, tas.y, campaign.BURN_TIME + 1)
	T.assertFalse(door.locked, 'le tas brûlé ouvre')
	T.assertTrue(campaign.capture().brule)
	campaign.stop(owner)

	door.locked = false
	owner = at(6)
	go(owner, tas.x, tas.y, campaign.BURN_PATIENCE + campaign.BURN_TIME + 1)
	T.assertFalse(door.locked, 'jamais bloqué, même sans lancer')
	campaign.stop(owner)

	owner = newOwner(false)
	T.assertTrue(campaign.start(owner, 'sourdine_3'))
	go(owner, 3200, 736, 10)
	T.assertEqual(owner.turretGift.mg, 1)
	local turrets = require('scripts/turrets')
	T.assertTrue(require('scripts/config').turrets.enabled)
	owner.modeActive, owner.mode, owner.currentMapID = true, 'zombie', 'sourdine_3'
	T.assertTrue(turrets.wanted(owner))
	campaign.stop(owner)
	T.assertEqual(owner.turretGift, nil)

	darkness.setClarity, boss.giveMolotovs = realClarity, realGive
	player.getAmmo, player.getViewAngle = nil, nil
end)

T.test('fin de chapitre : le bilan dans la fenêtre du jeu, puis la suite', function()
	local window, closed, held
	local bonus = package.loaded['scripts/bonus_window']
	bonus.open = function(o)
		window = o
		return { close = function() if not closed then closed = true o.onClosed() end end }
	end
	local owner = fresh()
	function owner:holdGame(v) held = v end
	upTo(owner, 'c1s6c')
	tick(owner, 0.2)
	complete(owner)
	tick(owner, 300) -- le temps d'écouler toute la file de répliques du chapitre
	T.assertTrue(window, 'bilan affiché')
	T.assertTrue(held, 'partie arrêtée')
	T.assertEqual(#loaded, 0, 'la suite attend le bouton')
	window.onClosed()
	T.assertFalse(held)
	T.assertEqual(loaded[1], 'sourdine_2')
	T.assertEqual(campaign.getRun(), nil)
	bonus.open = nil
end)

T.test('Steve monte sur le toit : on le voit marcher ; la toiture n apparaît que dehors', function()
	local owner = fresh()
	complete(owner)
	local plan = campaign.CHAPITRES[1].toit
	local walked, climbed, roofed = false, false, false
	go(owner, 600, 1250, 0.1)
	for _ = 1, 400 do
		tick(owner, 0.1)
		local m = WORLD_VIEW.model.steve
		walked = walked or (m and m.pose == 'marche') or false
		climbed = climbed or (m and m.pose == 'monte') or false
		roofed = roofed or WORLD_VIEW.model.roof ~= nil
	end
	T.assertTrue(walked and climbed, 'trajet invisible')
	T.assertFalse(roofed, 'pas de toit vu de la planque')
	T.assertEqual(WORLD_VIEW.model.steve, nil, 'monté : plus rien à voir de dedans')
	T.assertTrue(owner.sniperSupport)
	T.assertEqual(owner.sniperPerch, plan.bord)
	T.assertEqual(owner.sniperBody, false)
	go(owner, 870, 1096, 0.2) -- la porte franchie : la toiture arrive en fondu, Steve s'avance
	local roof = WORLD_VIEW.model.roof
	T.assertTrue(roof.alpha > 0 and roof.alpha < 1, 'fondu')
	T.assertEqual(roof.steve.pose, 'marche')
	local from = roof.steve.x
	go(owner, 1100, 1100, 0.5)
	T.assertTrue(WORLD_VIEW.model.roof.steve.x > from, 'il avance vers le bord')
	go(owner, 1100, 1100, 3)
	roof = WORLD_VIEW.model.roof
	T.assertEqual(roof.alpha, 1)
	T.assertEqual(roof.steve.pose, 'toit')
	T.assertTrue(math.abs(roof.steve.x - plan.bord.x) < 1 and math.abs(roof.steve.y - plan.bord.y) < 1)
	T.assertTrue(owner.sniperBody == roof.steve)
	go(owner, 600, 1250, 1) -- rentré : tout s'efface
	T.assertEqual(WORLD_VIEW.model.roof, nil)
	T.assertEqual(WORLD_VIEW.model.steve, nil)
	T.assertEqual(owner.sniperBody, false)
	go(owner, 870, 1096, 0.1) -- ressorti : il refait les derniers pas, pas tout le toit
	local again = WORLD_VIEW.model.roof.steve
	T.assertEqual(again.pose, 'marche')
	T.assertTrue(plan.bord.x - again.x < 30)
end)

T.test('chapitre 3, le retour : une reprise rend au moins deux minutes, et Steve le dit', function()
	local function retour(left)
		campaign.stop()
		campaign.forget()
		campaign.stash({ ds_sourdine = { map = 'sourdine_3', scene = 6, v = campaign.MAP_VERSION, left = left } })
		local owner = newOwner(true)
		T.assertTrue(campaign.start(owner, 'sourdine_3'))
		local run = campaign.getRun()
		local dite = run.mem.dites.c3s6_reprise == true
		return run.left, dite
	end
	local left, dite = retour(30)
	T.assertEqual(left, campaign.COUNT_FLOOR)
	T.assertTrue(dite, 'Steve annonce le plancher')
	left, dite = retour(200)
	T.assertEqual(left, 200)
	T.assertFalse(dite)
	campaign.stop()
end)

T.test('chapitre 3 : la grille ne s ouvre qu avec le badge du soldat, pris au chapitre 2', function()
	local progress = require('scripts/sourdine_progress')
	-- chapitre 2 pas terminé dans cette progression : le badge n est pas encore rendu
	progress.reset({ storage = { read = function() return nil end, write = function() end } })
	campaign.stop()
	campaign.forget()
	player.keys = {}
	campaign.stash({ ds_sourdine = { map = 'sourdine_3', scene = 1, v = campaign.MAP_VERSION, dites = { intro = true } } })
	local owner = newOwner(true)
	T.assertTrue(campaign.start(owner, 'sourdine_3'))
	local z = require('scripts/sourdine_zones_3').c3s1
	go(owner, z.door.x, z.door.y + 20, 0.3)
	T.assertTrue(handler:handleKeyPress('e'), 'la touche est prise en compte')
	T.assertEqual(campaign.getRun().count, 0, 'sans le badge, la grille ne s ouvre pas')
	T.assertEqual(sceneID(), 'c3s1')
	player:addKey('badge_soldat')
	T.assertTrue(handler:handleKeyPress('e'))
	T.assertEqual(campaign.getRun().count, 1, 'avec le badge, la grille s ouvre')
	tick(owner, 0.3)
	T.assertEqual(sceneID(), 'c3s2')
	campaign.stop(owner)
	-- chapitre 2 terminé : la campagne rend le badge dès la première scène du chapitre 3
	-- (les clés ne passent pas d'une carte à l'autre, c2s5 est obligatoire pour finir le 2)
	progress.reset({ storage = { read = function(k) return k == 'fini2' and '1' or nil end, write = function() end } })
	campaign.stop()
	campaign.forget()
	player.keys = {}
	campaign.stash({ ds_sourdine = { map = 'sourdine_3', scene = 1, v = campaign.MAP_VERSION, dites = { intro = true } } })
	owner = newOwner(true)
	T.assertTrue(campaign.start(owner, 'sourdine_3'))
	T.assertTrue(player:hasKey('badge_soldat'), 'le badge du chapitre 2 est rendu au chapitre 3')
	campaign.stop(owner)
	progress.reset()
end)

T.test('toute réplique est déclarée au lancement : une sauvegarde peut en contenir une en cours', function()
	-- le jeu reconstruit le dialogue affiché par son identifiant (dialogue_handler.lua:1161) ;
	-- un identifiant inconnu plante le chargement
	local declared = {}
	_G.dialogueHandler = { registerQuestion = function(data) declared[data.id] = true end,
		addCharacterName = function() end }
	campaign.install()
	_G.dialogueHandler = nil
	local missing = {}
	local function check(keys)
		for _, key in ipairs(keys or {}) do
			if not declared['ds_sd_' .. key] then missing[#missing + 1] = key end
		end
	end
	for _, chapter in ipairs(campaign.CHAPITRES) do
		for _, s in ipairs(chapter.scenes) do
			for _, field in ipairs({ 'debut', 'fin', 'porte', 'debut_dedans', 'arrive', 'palier', 'vaincu' }) do
				check(s[field])
			end
			for _, list in ipairs(s.prises or {}) do check(list) end
			for _, rule in ipairs(s.quand or {}) do check({ unpack(rule, 2) }) end
			if s.indice then check({ s.indice.key }) end
		end
	end
	check({ 'c3s6_reprise', 'fin_1', 'fin_2', 'fin_3', 'fin_4', 'fin_5', 'fin_6', 'fin_7' })
	T.assertEqual(table.concat(missing, ' '), '')
end)

T.run()
