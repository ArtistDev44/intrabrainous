-- DEAD SIGNAL — banc d'essai : jamais actif dans la version livrée, chaque situation
-- appelle la vraie fonction du mod, tout au clavier, et tout est rendu à la fin.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
local clock = 1000
_G.love = { timer = { getTime = function() return clock end }, keyboard = {} }
_G.actor = { EVENTS = { DIED = 'died' }, mapListable = {}, mapListableNonDebug = {} }
actor.getListableActors = function() return actor.mapListableNonDebug end
_G.events = { addDirectReceiver = function() end, removeDirectReceiver = function() end }
_G.game = { EVENTS = { MAP_LOADED = 'map', FINISHED_LOAD = 'finished',
	RESET_STARTED = 'reset', RESET_FINISHED = 'reset_end' }, updateDynamicObjects = function() end }

local config = require('scripts/config')
local controller = require('scripts/controller')
local bonus_window = require('scripts/bonus_window')
local escape = require('scripts/escape')
local global_mode = require('scripts/global_mode')
local hud = require('scripts/hud')
local infection = require('scripts/infection')
local lighting = require('scripts/lighting')
local nvg_battery = require('scripts/nvg_battery')
local run_report = require('scripts/run_report')
local special_waves = require('scripts/special_waves')
local wave_bonus = require('scripts/wave_bonus')
local wave_director = require('scripts/wave_director')
local zombie_types = require('scripts/zombie_types')

zombie_types.register, zombie_types.ensureClassLists = function() end, function() end
local messages, answers = {}, {}
hud.message = function(text) messages[#messages + 1] = text end
run_report.answer = function(...) answers[#answers + 1] = { ... } return true end
local function said(text) return table.concat(messages, '\n'):find(text, 1, true) ~= nil end

--- Clavier et fenêtres du jeu : gestionnaires par profondeur, comme input_service.
local ui
local function newUI()
	ui = { handlers = {}, frames = 0, popups = {} }
	_G.inputService = {
		isKeyboard = function() return true end,
		addHandler = function(_, handler, depth)
			handler.depth = depth
			table.insert(ui.handlers, handler)
			table.sort(ui.handlers, function(a, b) return a.depth > b.depth end)
		end,
		removeHandler = function(_, handler)
			for i, h in ipairs(ui.handlers) do if h == handler then table.remove(ui.handlers, i) return end end
		end,
	}
	_G.game.createPopup = function(_, title, text)
		local p = { title = title, text = text, buttons = {}, isVisible = true }
		for _, name in ipairs({ 'setAnimated', 'setAlphaTarget', 'bringUp', 'center' }) do p[name] = function() end end
		function p:addButton(_, label)
			local b = { text = label, setSkipKillOnClick = function() end }
			function b.setText(_, value) b.text = value end
			self.buttons[#self.buttons + 1] = b
			return b
		end
		function p:kill()
			if self.dead then return end
			self.dead, ui.popup = true, nil
			ui.frames = ui.frames - 1
			if self.onKill then self:onKill() end
		end
		ui.popup = p
		return p
	end
	_G.frameController = { getFrameCount = function() return ui.frames end,
		push = function() ui.frames = ui.frames + 1 end }
	_G.dialogueHandler = { isActive = function() return false end }
	_G.cutscene = { state = { getCutscene = function() return nil end } }
	_G.mainMenu = { getIngameMenuCreated = function() return ui.menu == true end,
		setIngameMenuCreated = function(_, active) ui.held = active end }
end

local function press(key)
	for _, handler in ipairs({ unpack(ui.handlers) }) do
		if handler:handleKeyPress(key) then return true end
	end
	return false
end

local Player = { getPos = function(self) return self.x - 8, self.y - 8 end,
	getCenter = function(self) return self.x, self.y end,
	setPos = function(self, x, y) self.x, self.y = x + 8, y + 8 end,
	getHealth = function(self) return self.health end, getMaxHealth = function() return 100 end,
	changeHealth = function(self, d) self.health = self.health + d end,
	isDead = function(self) return self.health <= 0 end,
	getWeapons = function(self) return self.weapons end,
	getFreeAmmo = function(self, id) return self.limit[id] - self.ammo[id] end,
	giveAmmo = function(self, id, n) self.ammo[id] = self.ammo[id] + n end }
Player.__index = Player

local body, spawned
local originals = {}
for _, name in ipairs({ 'spawnZombieAt', 'spawnSupplyDrop', 'update' }) do originals[name] = controller[name] end

--- Partie en cours, sur une carte vide de 2000 px, joueur au milieu.
local function newRun(features)
	if controller.bench then controller.bench.stop() end
	newUI()
	messages, answers, spawned = {}, {}, {}
	body = setmetatable({ x = 1000, y = 1000, health = 40, limit = { ['9x19MM'] = 51, ['.45'] = 30 },
		ammo = { ['9x19MM'] = 3, ['.45'] = 30 }, weapons = { { ammoType = '9x19MM' }, { ammoType = '.45' },
			{ ammoType = 'unused' }, {} } }, Player)
	_G.getPlayerActor = function() return body end
	controller.features = features or { zombie = true, waves = true }
	controller.mode, controller.modeActive, controller.currentWorldObj = 'global', true, {}
	controller.zombies, controller.director, controller.special = {}, nil, nil
	controller.bonus, controller.escape, controller.infection = nil, nil, nil
	controller.battery, controller.drops, controller.escapeHeld = nil, nil, false
	controller.rng = T.makeRng(7)
	controller.playerSeesPoint = function() return true end
	controller.spawnZombieAt = function(self, category, x, y)
		local entry = { category = category, x = x, y = y, wave = self.director and self.director.wave or 1 }
		entry.actor = { die = function(_, killer) entry.killer = killer end }
		self.zombies[#self.zombies + 1], spawned[#spawned + 1] = entry, entry
		return entry
	end
	global_mode.reachablePoints = function()
		local list = {}
		for x = 40, 1960, 20 do for y = 40, 1960, 20 do list[#list + 1] = { x = x, y = y } end end
		return list
	end
	global_mode.isWalkable = function() return true end
	_G.game.worldObject = { objects = {} }
	if controller.features.waves then
		controller.director = wave_director.new(config.waves, T.makeRng(3))
		controller.director:start()
		special_waves.attach(controller, 5)
		wave_bonus.attach(controller, 5)
	end
	controller.bench.update(controller)
end

local function frame(count)
	for _ = 1, count or 1 do clock = clock + 0.02 controller.bench.update(controller) end
end

--- La suite de touches d'une situation : F3, droite (page - 1) fois, chiffre.
local function pick(key)
	for pageIndex, page in ipairs(controller.bench.PAGES) do
		for i, situation in ipairs(page) do
			if situation.key == key then
				messages = {}
				T.assertTrue(press('f3'))
				frame()
				for _ = 2, pageIndex do T.assertTrue(press('right')) frame() end
				T.assertTrue(ui.popup ~= nil, 'fenêtre ouverte')
				T.assertTrue(ui.held, 'jeu figé')
				T.assertTrue(ui.popup.buttons[i].text:find(situation.name, 1, true) ~= nil, ui.popup.buttons[i].text)
				T.assertTrue(press(tostring(i)))
				T.assertEqual(ui.popup, nil, 'fenêtre fermée')
				T.assertFalse(ui.held, 'jeu relâché')
				frame()
				T.assertTrue(#messages > 0, 'une réponse à l écran')
				return
			end
		end
	end
	error('situation inconnue ' .. key)
end

-- ---------------------------------------------------------------------------
T.test('version livrée : config.debug faux, aucune touche, module jamais chargé', function()
	newUI()
	T.assertEqual(config.debug, false, 'config.debug doit rester false')
	controller.start()
	T.assertEqual(controller.bench, nil)
	T.assertEqual(package.loaded['scripts/test_bench'], nil)
	controller.modeActive = true
	controller.update = function() end
	game.updateDynamicObjects(0.02)
	T.assertEqual(#ui.handlers, 0)
	controller.modeActive = false
	controller.stop()
	-- Un jeu sans ces champs ne passe pas pour un jeu en débogage.
	local list, get = actor.mapListable, actor.getListableActors
	actor.mapListable, actor.getListableActors = nil, function() return nil end
	controller.start()
	T.assertEqual(controller.bench, nil)
	controller.stop()
	actor.mapListable, actor.getListableActors = list, get
end)

T.test('config.debug, ou le jeu lancé avec --debug, active le banc', function()
	config.debug = true
	controller.start()
	T.assertTrue(controller.bench ~= nil)
	controller.stop()
	config.debug = false
	actor.getListableActors = function() return actor.mapListable end
	controller.start()
	T.assertTrue(controller.bench ~= nil)
	newUI()
	controller.modeActive, controller.currentWorldObj = true, {}
	game.updateDynamicObjects(0.02)
	T.assertEqual(#ui.handlers, 1, 'touches installées avec la partie')
	T.assertTrue(said('F3'))
	controller:removeUpdateHook()
	controller.update = originals.update
end)

T.test('fenêtre : quatre pages au plus de neuf lignes, flèches, Entrée, Échap', function()
	newRun()
	local pages = controller.bench.PAGES
	for _, page in ipairs(pages) do T.assertTrue(#page >= 1 and #page <= 9) end
	press('f3')
	frame()
	T.assertTrue(ui.popup.title:find('1/' .. #pages, 1, true) ~= nil, ui.popup.title)
	press('left')
	frame()
	T.assertTrue(ui.popup.title:find(#pages .. '/' .. #pages, 1, true) ~= nil, ui.popup.title)
	press('right')
	frame()
	press('down')
	T.assertTrue(ui.popup.buttons[2].text:find('> 2.', 1, true) ~= nil)
	press('up')
	press('return')
	frame(3)
	T.assertEqual(spawned[1].category, 'normal')
	for _, key in ipairs({ 'escape', 'f3' }) do
		press('f3')
		frame()
		T.assertTrue(ui.held)
		T.assertTrue(press(key), 'touche gardée : le menu du jeu ne s ouvre pas')
		T.assertEqual(ui.popup, nil)
		T.assertFalse(ui.held)
		frame()
		T.assertEqual(ui.popup, nil, 'ne se rouvre pas')
	end
	T.assertFalse(press('w'), 'les touches du jeu passent')
	ui.menu = true
	press('f3')
	ui.menu = false
	frame()
	T.assertEqual(ui.popup, nil, 'rien pendant la pause')
end)

T.test('les six classes, seules, en vue, hors de la vague en cours', function()
	newRun()
	for _, category in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }) do
		spawned, controller.zombies = {}, {}
		pick('ds_bench_' .. category)
		frame(3)
		T.assertEqual(#spawned, 1)
		T.assertEqual(spawned[1].category, category)
		local d = math.sqrt((spawned[1].x - 1000) ^ 2 + (spawned[1].y - 1000) ^ 2)
		T.assertTrue(d >= 160 and d <= 700, 'distance ' .. d)
		T.assertFalse(controller:isCurrentWaveZombie(spawned[1]))
	end
	controller.zombies = {}
	for i = 1, config.screamer.maxAlive do controller.zombies[i] = { category = 'screamer' } end
	spawned = {}
	pick('ds_bench_screamer')
	frame(3)
	T.assertEqual(#spawned, 0)
	T.assertTrue(said('Too many screamers alive'))
end)

T.test('groupe de 10 et foule de 30 : un par image, jamais superposés', function()
	for key, count in pairs({ ds_bench_group = 10, ds_bench_crowd = 30 }) do
		newRun()
		pick(key)
		T.assertTrue(#spawned <= 1)
		frame(count + 2)
		T.assertEqual(#spawned, count)
		for i, a in ipairs(spawned) do
			for j = 1, i - 1 do
				local b = spawned[j]
				T.assertTrue(math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) >= 40)
			end
		end
	end
	newRun()
	global_mode.reachablePoints = function() return { { x = 1300, y = 1000 }, { x = 1500, y = 1000 } } end
	pick('ds_bench_group')
	frame(5)
	T.assertTrue(said('Only 2 of 10 placed'), table.concat(messages, '\n'))
	global_mode.reachablePoints = function() return {} end
	pick('ds_bench_tank')
	T.assertTrue(said('No free spot near you'))
end)

T.test('porte : trois zombies de l autre côté, joueur amené devant, sinon le dire', function()
	newRun()
	pick('ds_bench_door')
	T.assertTrue(said('No suitable closed door'))
	local shape = { getAngle = function() return 0 end }
	game.worldObject.objects = {
		{ class = 'door', body = shape, x = 1100, y = 1000, locked = true },
		{ class = 'door', body = shape, x = 1100, y = 1000, opened = true },
		{ class = 'door', body = shape, x = 1600, y = 1000 },
	}
	pick('ds_bench_door')
	frame(5)
	T.assertEqual(#spawned, 3)
	local side = body.y < 1000 and 1 or -1
	T.assertNear(body.x, 1600, 1)
	T.assertNear(math.abs(body.y - 1000), 90, 1)
	for _, z in ipairs(spawned) do T.assertTrue((z.y - 1000) * side >= 80, 'derrière la porte') end
	controller.features.zombie = false
	pick('ds_bench_door')
	T.assertTrue(said('Needs the Zombie modifier'))
end)

--- Fait tourner le vrai directeur et les vrais événements, sans créer de zombies.
local function direct(seconds)
	local seen = {}
	for _ = 1, seconds / 0.1 do
		for _, ev in ipairs(controller.director:update(0.1, 4)) do
			special_waves.onEvent(controller, ev)
			wave_bonus.onEvent(controller, ev)
			if ev.type == 'wave_start' then
				ev.kind = controller.special and controller.special.kind
				seen[#seen + 1] = ev
			end
			if ev.type == 'spawn' then controller.director:notifyKilled(ev.category, 0) end
		end
		controller.bench.update(controller)
	end
	return seen
end

T.test('chaque vague spéciale part vraiment, puis le tirage ordinaire revient', function()
	for _, kind in ipairs(special_waves.KINDS) do
		newRun({ zombie = true, waves = true, night = true })
		local ordinary = controller.director.special
		pick('ds_bench_' .. kind)
		T.assertTrue(said('It starts in a few seconds'))
		local started = direct(12)
		T.assertEqual(#started, 1, kind)
		T.assertEqual(started[1].special, kind)
		T.assertEqual(started[1].kind, kind)
		T.assertEqual(controller.director.special, ordinary)
	end
end)

T.test('vague spéciale demandée en pleine vague : la vraie fin de vague d abord', function()
	newRun({ zombie = true, waves = true, night = true })
	local director = controller.director
	director.timer = 0
	director:update(0.1, 4)
	T.assertEqual(director.state, wave_director.STATE.SPAWNING)
	local survivor = { category = 'normal', wave = director.wave }
	controller.zombies = { survivor }
	pick('ds_bench_tanks')
	T.assertFalse(controller:isCurrentWaveZombie(survivor), 'survivant hors vague')
	director:syncAlive(wave_director.newCounts(), 1)
	pick('ds_bench_fog')
	T.assertTrue(said('already on its way'))
	local started = direct(12)
	T.assertEqual(started[1].wave, 2)
	T.assertEqual(started[1].special, 'tanks')
	T.assertEqual(director.wavesCompleted, 1)
end)

T.test('retenir la vague suivante, puis la laisser partir', function()
	newRun()
	pick('ds_bench_hold')
	T.assertTrue(said('On'))
	T.assertEqual(#direct(60), 0)
	pick('ds_bench_hold')
	T.assertTrue(said('Off'))
	T.assertEqual(#direct(20), 1)
end)

T.test('fenêtre de bonus et ravitaillement : les vraies fonctions', function()
	newRun()
	pick('ds_bench_bonus')
	T.assertEqual(controller.bonus.pending, 0)
	local drops = 0
	controller.drops = {}
	controller.spawnSupplyDrop = function() drops = drops + 1 return drops == 1 end
	pick('ds_bench_supply')
	T.assertEqual(drops, 1)
	pick('ds_bench_supply')
	T.assertTrue(said('Too many crates'))
	controller.spawnSupplyDrop = originals.spawnSupplyDrop
end)

T.test('infection à 25, 50, 75, 100 % : le vrai modèle, effets annoncés à nouveau', function()
	newRun({ zombie = true, infection = true })
	controller.infection = { model = infection.new(config.infection) }
	local model = controller.infection.model
	local effects = { [25] = 'groan', [50] = 'blur', [75] = 'slow', [100] = 'drain' }
	for _, level in ipairs({ 100, 25, 50, 75 }) do
		pick('ds_bench_infection_' .. level)
		T.assertEqual(model.level, level)
		local started = model:update(0.02)
		T.assertEqual(started[#started], effects[level])
	end
end)

T.test('batterie à 20 % puis vide : la vraie batterie, lunettes allumées', function()
	newRun({ zombie = true, night = true })
	pick('ds_bench_battery_20')
	T.assertTrue(said('goggles on once'))
	controller.battery = nvg_battery.new(config.battery)
	local on = false
	local active, set = lighting.nvgActive, lighting.setNVG
	lighting.nvgActive, lighting.setNVG = function() return on end, function(value) on = value return true end
	controller.battery.locked = true
	pick('ds_bench_battery_20')
	T.assertTrue(on)
	T.assertNear(controller.battery.level, 0.2)
	T.assertTrue(controller.battery:update(0.02, true) ~= 'refused')
	pick('ds_bench_battery_0')
	T.assertEqual(controller.battery:update(0.02, true), 'empty')
	lighting.nvgActive, lighting.setNVG = active, set
end)

T.test('Fuite : étape puis sortie, avec les vraies règles', function()
	newRun({ zombie = true, escape = true })
	local run = escape.new(config.escape, config.waves, T.makeRng(2))
	controller.escape = run
	pick('ds_bench_exit')
	T.assertTrue(said('still being searched'))
	run.steps = require('scripts/escape_steps').new(run.cfg.steps, { { kind = 'power', x = 300, y = 400 } })
	run:setExit({ x = 1500, y = 700, length = 900 }, 60)
	pick('ds_bench_exit')
	T.assertTrue(said('A step remains'))
	pick('ds_bench_step')
	T.assertNear(body.x, 300)
	T.assertNear(body.y, 400)
	for _ = 1, 600 do
		if not run:step() then break end
		run:update(0.1, body.x, body.y, 0)
	end
	T.assertEqual(run:step(), nil, 'étape faite en restant sur place')
	pick('ds_bench_step')
	T.assertTrue(said('Every step is done'))
	pick('ds_bench_exit')
	T.assertNear(body.x, 1500)
	for _ = 1, 100 do run:update(0.1, body.x, body.y, 0) end
	T.assertEqual(run.phase, escape.PHASE.ESCAPED)
end)

T.test('munitions, santé, tuer tous les zombies', function()
	newRun()
	pick('ds_bench_ammo')
	T.assertEqual(body.ammo['9x19MM'], 51)
	T.assertEqual(body.ammo['.45'], 30)
	pick('ds_bench_health')
	T.assertEqual(body.health, 100)
	pick('ds_bench_kill')
	T.assertTrue(said('No zombie alive'))
	pick('ds_bench_group')
	frame(12)
	pick('ds_bench_kill')
	for _, z in ipairs(spawned) do T.assertEqual(z.killer, body) end
end)

T.test('invulnérable : les dégâts ne retirent rien, les soins passent, tout est rendu', function()
	newRun()
	pick('ds_bench_invulnerable')
	body:changeHealth(-30)
	T.assertEqual(body.health, 40)
	body:changeHealth(10)
	T.assertEqual(body.health, 50)
	pick('ds_bench_invulnerable')
	T.assertEqual(rawget(body, 'changeHealth'), nil)
	pick('ds_bench_invulnerable')
	press('f3')
	frame()
	controller.bench.stop()
	T.assertEqual(rawget(body, 'changeHealth'), nil, 'rien ne reste sur le joueur')
	T.assertEqual(#ui.handlers, 0, 'ni touche ni fenêtre')
	T.assertEqual(ui.popup, nil)
	T.assertFalse(ui.held)
	T.assertEqual(controller.bench.current(), nil)
	controller.bench.stop()
end)

T.test('F2 bon, F4 problème, avec le nom de la situation', function()
	newRun()
	press('f2')
	T.assertEqual(#answers, 0)
	T.assertTrue(said('Choose a situation first'))
	pick('ds_bench_tank')
	frame(3)
	T.assertTrue(press('f2'))
	T.assertEqual(answers[1][1], 'One tank')
	T.assertEqual(answers[1][2], true)
	T.assertEqual(answers[1][3], 'vague 0, 1 zombies')
	T.assertTrue(said('Noted: works — One tank'))
	pick('ds_bench_static') -- impossible ici : la situation notée reste la précédente
	T.assertTrue(said('Needs the Night vision modifier'))
	press('f4')
	T.assertEqual(answers[2][1], 'One tank')
	T.assertEqual(answers[2][2], false)
end)

T.test('sans le bon modificateur, chaque situation dit pourquoi', function()
	newRun({ night = false })
	controller.mode = 'night'
	for key, reason in pairs({ ds_bench_normal = 'Zombie or Waves', ds_bench_crowd = 'Zombie or Waves',
		ds_bench_door = 'Zombie', ds_bench_rush = 'Waves', ds_bench_bonus = 'Waves', ds_bench_supply = 'Waves',
		ds_bench_hold = 'Waves', ds_bench_infection_50 = 'Infection', ds_bench_battery_0 = 'Night vision',
		ds_bench_step = 'Breakthrough', ds_bench_exit = 'Breakthrough', ds_bench_rise = 'Rising Dead' }) do
		pick(key)
		T.assertTrue(said('Needs the ' .. reason .. ' modifier'), key .. ' : ' .. table.concat(messages, '\n'))
	end
	T.assertEqual(#spawned, 0)
end)

T.test('un mort se relève : demandé au mutator, et « Tuer tous » achève aussi les corps', function()
	newRun({ zombie = true, rising = true })
	local asked, answer = 0, nil
	local corpse = { die = function(self, killer) self.killer = killer end }
	controller.rising = { bodies = { { npc = corpse } }, forceNearest = function()
		asked = asked + 1
		return answer
	end }
	pick('ds_bench_rise')
	T.assertTrue(said('No zombie alive'))
	answer = 'corps'
	pick('ds_bench_rise')
	T.assertEqual(asked, 2)
	T.assertTrue(said('A dead zombie gets back up'))
	pick('ds_bench_kill')
	T.assertEqual(corpse.killer, body)
	-- Corps de la carte ANTIDOTE, loin : le joueur est posé à côté.
	corpse.getCenter = function() return 1500, 300 end
	answer = 'carte'
	pick('ds_bench_rise')
	local distance = math.sqrt((body.x - 1500) ^ 2 + (body.y - 300) ^ 2)
	T.assertTrue(distance > 70 and distance < 110, 'distance ' .. distance)
	controller.rising = nil
end)

T.test('radio de Steve : posé au lieu du prochain appel, aller puis retour', function()
	newRun({ zombie = true })
	pick('ds_bench_radio')
	T.assertTrue(said('On the ANTIDOTE map only'))
	local played, found = { a = true }, false
	_G.dialogueHandler.getDialoguePlayed = function(_, id) return played[id] end
	_G.cutscene.hasPlayedCutsceneID = function() return found end
	controller.radio = { run = { scenes = { { id = 'ds_place' } }, calls = {
		{ id = 'a', x0 = 0, y0 = 0, x1 = 80, y1 = 80 },
		{ id = 'b', x0 = 300, y0 = 500, x1 = 380, y1 = 580 },
		{ id = 'c', x0 = 1500, y0 = 500, x1 = 1580, y1 = 580, back = true } } } }
	pick('ds_bench_radio')
	T.assertTrue(math.abs(body.x - 340) <= 10 and math.abs(body.y - 540) <= 10, body.x .. ',' .. body.y)
	T.assertEqual(#controller.radio.run.scenes, 0, 'une cinématique sautée ne retient plus l\'appel')
	found = true
	pick('ds_bench_radio')
	T.assertTrue(math.abs(body.x - 1540) <= 10, 'au retour, l\'appel d\'après l\'antidote')
	played.c = true
	pick('ds_bench_radio')
	T.assertTrue(said('Every call was already played'))
	controller.radio = nil
end)

T.test('une situation qui échoue le dit, et le banc continue', function()
	newRun()
	controller.drops = {}
	controller.spawnSupplyDrop = function() error('panne') end
	pick('ds_bench_supply')
	T.assertTrue(said('It failed'))
	controller.spawnSupplyDrop = originals.spawnSupplyDrop
	controller.spawnZombieAt = function() error('panne') end
	pick('ds_bench_tank')
	frame(3)
	T.assertEqual(controller.bench.current().queue, nil)
	pick('ds_bench_health')
	T.assertEqual(body.health, 100)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
