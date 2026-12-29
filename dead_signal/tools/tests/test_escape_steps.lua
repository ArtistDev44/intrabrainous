-- Mode Fuite : étapes avant la sortie (scripts/escape_steps.lua), lieux, déroulé, câblage.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local config = require('scripts/config')
local escape = require('scripts/escape')
local escape_steps = require('scripts/escape_steps')
local escape_time = require('scripts/escape_time')
local escape_hud = require('scripts/escape_hud')

local STEPS = config.escape.steps
-- Étapes à l'écart du trajet (midway = false) ; l'étape à mi-parcours et la route sont
-- dans test_breakthrough.lua.
STEPS.midway, STEPS.min, STEPS.max, STEPS.kinds = false, 1, 2, { 'power', 'key' }
config.escape.route.enabled = false
local CHAR = { ['.'] = 0, ['#'] = 2, ['+'] = 3, ['~'] = 5 }

local function with(base, changes) return setmetatable(changes or {}, { __index = base }) end

local function gapOf(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

--- Faux monde : une chaîne par ligne de tuiles, mêmes index que tilegrid.lua:93.
local function makeWorld(rows, objects)
	local w, h = #rows[1], #rows
	local stride, states = w + 1, {}
	for y = 1, h do
		for x = 1, w do states[y * stride + x] = CHAR[rows[y]:sub(x, x)] end
	end
	local tiles = {}
	function tiles:getSize() return w, h end
	function tiles:getTileSize() return 16, 16 end
	function tiles:getTileIndex(x, y) return y * stride + x end
	function tiles:worldToGrid(x, y) return math.ceil(x / 16), math.ceil(y / 16) end
	return { objects = objects or {}, stride = stride,
		getPathfindingGrid = function() return states end,
		getFloorTileGrid = function() return tiles end }
end

local function open(w, h)
	local rows = {}
	for y = 1, h do rows[y] = string.rep('.', w) end
	return rows
end

local function box(class, x, y, w, h)
	return { class = class, getCenter = function() return x, y end, getDimensions = function() return w, h end }
end

--- Cherche tout le parcours. @return parcours|nil, raison, nombre d'images
local function route(world, options)
	options = options or {}
	local lines = {}
	local plan = escape_steps.plan({ world = world, cfg = options.cfg or config.escape, player = options.player,
		rng = T.makeRng(options.seed or 1), recent = options.recent, allowed = options.allowed,
		log = function(line) lines[#lines + 1] = line end })
	for image = 1, 30 do
		local found, why = plan:advance(options.px or 72, options.py or 72)
		if found or why then return found, why, image, lines end
	end
	T.fail('recherche sans fin')
end

local function forced(count) return with(config.escape, { steps = with(STEPS, { min = count, max = count }) }) end

-- ---------------------------------------------------------------------------
-- Tirage et lieux
-- ---------------------------------------------------------------------------

T.test('tirage : une ou deux étapes, jamais deux du même type, ordre variable', function()
	local seen, first = {}, {}
	for seed = 1, 200 do
		local kinds = escape_steps.draw(STEPS, T.makeRng(seed * 7919))
		seen[#kinds] = (seen[#kinds] or 0) + 1
		first[kinds[1]] = true
		T.assertTrue(#kinds < 2 or kinds[1] ~= kinds[2])
	end
	T.assertTrue(seen[1] > 40 and seen[2] > 40 and not seen[0] and not seen[3])
	T.assertTrue(first.power and first.key)
end)

T.test('tirage : réglages du joueur respectés, valeurs inconnues ignorées', function()
	local rng = T.makeRng(3)
	T.assertEqual(#escape_steps.draw(with(STEPS, { max = 9, min = 9 }), rng), 2, 'deux types, donc deux étapes')
	T.assertEqual(escape_steps.draw(with(STEPS, { kinds = { 'key', 'autre', 'key' }, min = 2 }), rng)[2], nil)
	local function never() error('tirage inutile') end
	T.assertEqual(#escape_steps.draw(with(STEPS, { max = 0 }), never), 0)
	T.assertEqual(#escape_steps.draw(nil, never), 0)
	T.assertEqual(#escape_steps.draw(false, never), 0)
end)

T.test('parcours : un tronçon par image, lieux séparés, chacun part du précédent', function()
	local world = makeWorld(open(150, 90))
	for seed = 1, 15 do
		local found, _, images = route(world, { seed = seed, cfg = forced(2) })
		T.assertEqual(#found.steps, 2)
		T.assertEqual(images, 3)
		local places = { { x = 72, y = 72 }, found.steps[1], found.steps[2], found.exit }
		for i = 2, 4 do
			for j = 1, i - 1 do T.assertTrue(gapOf(places[i], places[j]) >= STEPS.gap) end
			local points = places[i].points
			T.assertTrue(gapOf(points[1], places[i - 1]) < 40, 'départ du tronçon')
			T.assertTrue(gapOf(points[#points], places[i]) < 1, 'arrivée du tronçon')
		end
		for i = 1, 2 do
			T.assertTrue(found.steps[i].length >= STEPS.pathMin and found.steps[i].length <= STEPS.pathMax)
		end
		T.assertTrue(found.exit.length >= STEPS.exitMin and found.exit.length <= STEPS.exitMax)
		T.assertEqual(found.exit.kind, nil)
	end
end)

T.test('petite carte : une seule étape ; minuscule : aucune, et la sortie reste', function()
	local found = route(makeWorld(open(75, 40)), { cfg = forced(2) })
	T.assertEqual(#found.steps, 1)
	T.assertTrue(found.exit ~= nil)
	found = route(makeWorld(open(34, 16)), { cfg = forced(2) })
	T.assertEqual(#found.steps, 0)
	T.assertTrue(found.exit ~= nil, 'le mode se joue quand même')
	local none, why = route(makeWorld(open(12, 12)), { cfg = forced(2) })
	T.assertEqual(none, nil)
	T.assertEqual(why, 'aucun lieu assez loin')
	none, why = route(makeWorld(open(150, 90), { { class = 'hideout_door' } }))
	T.assertEqual(why, 'repaire')
end)

T.test('lieux : jamais derrière une porte à carte, une porte verrouillée ou un refus de la carte', function()
	local rows = open(150, 90)
	for y = 1, 90 do rows[y] = rows[y]:sub(1, 90) .. ((y == 40 or y == 41) and '+' or '#') .. rows[y]:sub(92) end
	local world = makeWorld(rows)
	local gate = { class = 'keycard_door', DOOR = true, key = 'labo',
		getPFGridUpdateIndexes = function() return { 40 * world.stride + 91, 41 * world.stride + 91 } end,
		verifyKeycard = function(self, actor) return actor.card == self.key end }
	world.objects = { gate }
	local crossed = false
	for seed = 1, 12 do
		local found = route(world, { seed = seed, cfg = forced(2), player = {} })
		for _, place in ipairs({ found.steps[1], found.steps[2], found.exit }) do T.assertTrue(place.x < 90 * 16) end
		found = route(world, { seed = seed, cfg = forced(2), player = { card = 'labo' } })
		for _, place in ipairs({ found.steps[1], found.steps[2], found.exit }) do crossed = crossed or place.x > 91 * 16 end
		gate.class, gate.verifyKeycard, gate.locked = 'door', nil, true
		found = route(world, { seed = seed, cfg = forced(2), player = {} })
		for _, place in ipairs({ found.steps[1], found.steps[2], found.exit }) do T.assertTrue(place.x < 90 * 16) end
		gate.class, gate.locked = 'keycard_door', nil
		gate.verifyKeycard = function(self, actor) return actor.card == self.key end
		found = route(world, { seed = seed, cfg = forced(2), player = {}, allowed = function(_, y) return y < 700 end })
		for _, place in ipairs({ found.steps[1], found.steps[2] or found.exit, found.exit }) do T.assertTrue(place.y < 700) end
	end
	T.assertTrue(crossed, 'avec la carte, l autre côté sert aussi')
end)

T.test('lieux : jamais sur un déclencheur ni près d une zone de fin de niveau', function()
	local world = makeWorld(open(150, 90), {
		box('cutscene_trigger', 1000, 700, 700, 500), box('script_trigger', 1900, 300, 400, 300),
		box('trigger_area', 600, 1200, 200, 200), box('extraction_area', 2000, 1100, 100, 100),
		{ class = 'dialogue_trigger' } })
	for seed = 1, 40 do
		for _, step in ipairs(route(world, { seed = seed, cfg = forced(2) }).steps) do
			for i = 1, 3 do
				local x, y = world.objects[i]:getCenter()
				local w, h = world.objects[i]:getDimensions()
				T.assertTrue(math.abs(step.x - x) > w / 2 + STEPS.power.radius - 1
					or math.abs(step.y - y) > h / 2 + STEPS.power.radius - 1, 'dans un déclencheur')
			end
			T.assertTrue(math.abs(step.x - 2000) > 50 + config.escape.levelEndMargin
				or math.abs(step.y - 1100) > 50 + config.escape.levelEndMargin, 'fin de niveau')
		end
	end
end)

T.test('impasse : une étape sans sortie ensuite est abandonnée, jamais la partie', function()
	local world = makeWorld(open(150, 90))
	local findExit = escape.findExit
	escape.findExit = function(env)
		if env.cfg.pathMin == STEPS.exitMin then return nil, 'aucun lieu assez loin' end
		return findExit(env)
	end
	local found = route(world, { cfg = forced(2) })
	T.assertEqual(#found.steps, 0)
	T.assertTrue(found.exit ~= nil)
	escape.findExit = function(env)
		if env.cfg.pathMin ~= config.escape.pathMin then error('casse') end
		return findExit(env)
	end
	local _, lines
	found, _, _, lines = route(world, { cfg = forced(2) })
	escape.findExit = findExit
	T.assertEqual(#found.steps, 0, 'une panne des étapes laisse la sortie')
	T.assertTrue(table.concat(lines, ' '):find('casse', 1, true) ~= nil, 'et va au journal')
end)

T.test('à pied d abord ; murs à escalader seulement si la sortie en a besoin', function()
	local rows = open(150, 90)
	for y = 1, 90 do rows[y] = rows[y]:sub(1, 80) .. '~' .. rows[y]:sub(82) end
	for seed = 1, 10 do
		local found = route(makeWorld(rows), { seed = seed, cfg = forced(2) })
		for _, place in ipairs({ found.steps[1], found.steps[2] or found.exit, found.exit }) do
			T.assertEqual(place.climbs, 0)
		end
	end
	rows = open(150, 90)
	for y = 1, 29 do rows[y] = rows[y]:sub(1, 12) .. '~' .. rows[y]:sub(14) end
	rows[30] = string.rep('~', 13) .. rows[30]:sub(14)
	local found = route(makeWorld(rows), { cfg = forced(2) })
	T.assertTrue(#found.steps >= 1, 'départ clos : des étapes de l autre côté')
	T.assertTrue(found.steps[1].climbs >= 1)
end)

T.test('parties de suite : étapes et sortie changent, même mémoire que les sorties', function()
	local world, recents, played = makeWorld(open(150, 90)), 'carte des étapes', {}
	for game = 1, 4 do
		local found = route(world, { cfg = forced(2), recent = escape.recentExits(recents) }) -- même tirage
		for _, place in ipairs({ found.steps[1], found.steps[2], found.exit }) do
			for _, old in ipairs(played) do
				if (old.kind == nil) == (place.kind == nil) and old.game == game - 1 then
					T.assertTrue(gapOf(old, place) >= config.escape.exitGap / 2, 'même lieu que la partie d avant')
				end
			end
		end
		for _, place in ipairs({ found.steps[1], found.steps[2], found.exit }) do
			escape.remember(recents, place, 12)
			played[#played + 1] = { x = place.x, y = place.y, kind = place.kind, game = game }
		end
	end
	T.assertEqual(#escape.recentExits(recents), 12)
	T.assertEqual(escape.recentExits(recents)[1].kind, nil)
	T.assertTrue(escape.recentExits(recents)[2].kind ~= nil)
end)

T.test('joueur déplacé pendant la recherche : elle repart de sa place', function()
	local plan = escape_steps.plan({ world = makeWorld(open(150, 90)), cfg = forced(2), rng = T.makeRng(1) })
	plan:advance(72, 72)
	local found
	for _ = 1, 10 do found = found or plan:advance(2300, 1300) end
	T.assertTrue(gapOf(found.steps[1].points[1], { x = 2300, y = 1300 }) < 40)
end)

-- ---------------------------------------------------------------------------
-- Déroulé
-- ---------------------------------------------------------------------------

local function started(kinds, seconds)
	local run = escape.new(config.escape, config.waves, T.makeRng(5))
	local stops = {}
	for i, kind in ipairs(kinds) do stops[i] = { kind = kind, x = i * 1000, y = 0, length = 1000 } end
	run.steps = escape_steps.new(STEPS, stops)
	run:setExit({ x = 5000, y = 0, length = 1800 }, seconds or 60)
	return run
end

--- Avance de `seconds`, rend les événements par type.
local function play(run, seconds, x, dt)
	local out = {}
	dt = dt or 0.05
	for _ = 1, math.floor(seconds / dt + 0.5) do
		for _, ev in ipairs(run:update(dt, x, 0, 0)) do
			out[ev.type] = out[ev.type] or {}
			table.insert(out[ev.type], ev)
		end
	end
	return out
end

T.test('courant : quelques secondes sur place, bruit régulier, une pause si on s éloigne', function()
	local run = started({ 'power', 'key' })
	T.assertEqual(run:target().kind, 'power')
	T.assertEqual(play(run, 1, 1000 + STEPS.power.radius + 5).step_noise, nil, 'trop loin')
	local events = play(run, 3, 1010)
	T.assertEqual(#events.step_start, 1)
	T.assertEqual(#events.step_noise, 2)
	T.assertEqual(events.step_noise[1].radius, STEPS.power.noise)
	T.assertEqual(events.step_noise[1].x, 1010, 'le bruit vient du joueur')
	T.assertNear(run:hudState().hold, 0.5, 0.02)
	play(run, 5, 1200)
	T.assertEqual(run:hudState().hold, 0)
	T.assertEqual(run:target().kind, 'power')
	events = play(run, STEPS.power.time - 3 + 0.1, 1000)
	T.assertEqual(#events.step_done, 1, 'ce qui était fait n est pas perdu')
	T.assertEqual(events.step_done[1].next, 'key')
	T.assertEqual(events.step_start, nil)
	T.assertEqual(run:target().kind, 'key')
	T.assertEqual(run:hudState().step, 'key')
	T.assertNear(run:hudState().distance, 1000, 1)
	run:update(0, 2000, 0, 0)
	T.assertEqual(run:target().kind, 'key', 'en pause, rien ne se ramasse')
end)

T.test('clé : ramassée en passant dessus, puis la sortie s ouvre', function()
	local run = started({ 'key' })
	T.assertEqual(play(run, 5, 5000).escaped, nil, 'sortie fermée tant que l étape reste à faire')
	T.assertEqual(run.phase, escape.PHASE.COUNTDOWN)
	T.assertEqual(run:hudState().hold, 0)
	local events = run:update(0.05, 2000 - 1000, 0, 0)
	T.assertEqual(events[1].type, 'step_done')
	T.assertEqual(events[1].next, nil)
	T.assertEqual(run:target(), run.exit)
	T.assertEqual(run:hudState().step, nil)
	T.assertNear(run:hudState().distance, 4000, 1)
	T.assertEqual(#play(run, 2.1, 5000).escaped, 1)
end)

T.test('à zéro : la horde arrive même sans les étapes, qui restent faisables', function()
	local run = started({ 'power', 'key' }, 10)
	run.points = { { x = 700, y = 0 }, { x = 1700, y = 0 } }
	local events = play(run, 30, 100)
	T.assertEqual(#events.horde, 1)
	T.assertTrue(#events.spawn > 3)
	T.assertEqual(run:step().kind, 'power')
	T.assertEqual(play(run, 5, 5000).escaped, nil)
	T.assertEqual(#play(run, STEPS.power.time + 0.1, 1000).step_done, 1)
	T.assertEqual(#play(run, 0.1, 2000).step_done, 1)
	T.assertEqual(#play(run, 2.1, 5000).escaped, 1)
	T.assertTrue(run:stats().horde)
end)

T.test('étape et alerte dans la même image : aucune des deux n est perdue', function()
	local run = started({ 'key' }, 30.02)
	local types = {}
	for _, ev in ipairs(run:update(0.05, 1000, 0, 0)) do types[ev.type] = true end
	T.assertTrue(types.step_done and types.alert)
end)

T.test('panne d une étape : elle s arrête seule et la sortie s ouvre', function()
	local run = started({ 'power' })
	run.steps.update = function() error('casse') end
	local events = run:update(0.05, 100, 0, 0)
	T.assertEqual(events[1].type, 'step_failed')
	T.assertEqual(run:target(), run.exit)
	T.assertEqual(#play(run, 2.1, 5000).escaped, 1)
end)

T.test('écran de mort : distance jusqu à la sortie, pas jusqu à l étape', function()
	local run = started({ 'key' })
	run:update(0.05, 1000 + 320, 0, 0)
	T.assertEqual(run:stats().metres, math.floor((5000 - 1320) / config.escape.pixelsPerMetre + 0.5))
end)

T.test('HUD : une ligne courte par étape, sous le compte à rebours', function()
	local function lines(model)
		return escape_hud.lines(model, function(_, default) return default end, string.upper, escape.formatTime)
	end
	local out = lines({ phase = 'countdown', timer = 65, step = 'power', distance = 1440, metre = 32, hold = 0 })
	T.assertEqual(#out, 3)
	T.assertEqual(out[3].text, 'RESTORE THE POWER 45 M')
	T.assertEqual(lines({ phase = 'horde', timer = 0, step = 'key', distance = 320, metre = 32 })[2].text, 'FIND THE KEY 10 M')
	T.assertEqual(lines({ phase = 'countdown', timer = 5, distance = 320, metre = 32 })[3].text, 'EXIT 10 M')
	T.assertEqual(lines({ phase = 'countdown', timer = 5, step = 'power', distance = 9, hold = 0.4 })[3].bar, 0.4)
end)

-- ---------------------------------------------------------------------------
-- Câblage du contrôleur
-- ---------------------------------------------------------------------------

local controller = require('scripts/controller')
local hud = require('scripts/hud')
local audio_director = require('scripts/audio_director')

local function wired(steps)
	local f = { messages = {}, noises = {}, sounds = {}, log = {}, px = 72, py = 72, halts = 0, player = { id = 'player' } }
	_G.print = function(line) f.log[#f.log + 1] = tostring(line) end
	_G.game = { worldObject = makeWorld(open(150, 90)),
		createPopup = function() error('sans écran') end, loadMap = function(id) f.loaded = id end }
	_G.cutscene = { state = { getCutscene = function() return f.scene end },
		hasPlayedCutsceneID = function() return f.played end }
	_G.mainMenu = { setIngameMenuCreated = function() f.halts = f.halts + 1 end }
	_G.noise = { SOUND_TYPES = { GUNFIRE = 2 }, GUNFIRE_NOISES = { [2] = true },
		emit = function(_, x, y, radius, emitter, kind)
			f.noises[#f.noises + 1] = { x = x, y = y, radius = radius, emitter = emitter, kind = kind }
		end }
	_G.sound = { playWorld = function(_, name, parent, x, y)
		T.assertEqual(parent, nil)
		f.sounds[#f.sounds + 1] = { name = name, x = x, y = y }
	end }
	_G.getPlayerActor = function() return f.player end
	_G._T = function(_, default) return default end
	hud.message = function(text) f.messages[#f.messages + 1] = text end
	audio_director.play = function() end
	controller.exitArrow = { sync = function(_, active, target) f.arrow = active and target or nil end }
	controller.mode, controller.director, controller.zombies = 'global', nil, {}
	controller.playerDead, controller.restartPending = false, false
	controller.escape, controller.escapePopup, controller.escapeHeld = nil, nil, nil
	controller.currentMapID = 'etapes'
	controller.rng = T.makeRng(11)
	controller.givePlayerLoadout, controller.equipPlayerLoadout = function() end, function() end
	controller.getPlayerPos = function() return f.px, f.py end
	controller.isPlayerDead = function() return f.dead == true end
	controller.playerSeesPoint = function() return false end
	controller.spawnZombieAt = function(self, category)
		local entry = { category = category }
		self.zombies[#self.zombies + 1] = entry
		return entry
	end
	controller.isDormantZombie = function() return false end
	STEPS.min, STEPS.max = steps or 2, steps or 2
	escape_time.skill = 1
	function f.step(seconds)
		for _ = 1, math.floor(seconds * 20 + 0.5) do
			if controller.escape then controller:updateEscape(0.05) end
		end
	end
	function f.go(place, seconds)
		f.px, f.py = place.x, place.y
		f.step(seconds)
	end
	return f
end

local function begin(steps, map)
	local f = wired(steps)
	controller.currentMapID = map or 'etapes'
	T.assertTrue(controller:startEscape(controller.currentMapID))
	f.step(1.4)
	return f, controller.escape
end

T.test('partie : la flèche montre l étape, la suivante, puis la sortie', function()
	local f, run = begin(2)
	local stops = run.steps.stops
	T.assertEqual(run.phase, escape.PHASE.COUNTDOWN)
	T.assertEqual(f.arrow, stops[1])
	T.assertTrue(f.messages[1]:find(escape.formatTime(run.total), 1, true) ~= nil, f.messages[1])
	T.assertTrue(f.messages[1]:find(escape_hud.STEP_TEXT[stops[1].kind][2], 1, true) ~= nil)
	T.assertEqual(controller:hudModel().escape.step, stops[1].kind)
	f.go(stops[1], STEPS.power.time + 0.2)
	T.assertEqual(f.arrow, stops[2])
	f.go(stops[2], STEPS.power.time + 0.2)
	T.assertEqual(f.arrow, run.exit)
	T.assertEqual(f.messages[#f.messages]:match('the exit is open') and 1, 1)
	f.go(run.exit, 2.2)
	T.assertEqual(run.phase, escape.PHASE.ESCAPED)
	T.assertEqual(f.arrow, nil)
end)

T.test('courant : bruit de tir émis par le joueur, sons du jeu', function()
	local f, run = begin(2)
	local power
	for _, stop in ipairs(run.steps.stops) do
		if stop.kind == 'power' then power = stop end
		f.go(stop, STEPS.power.time + 0.2)
	end
	T.assertEqual(#f.noises, math.ceil(STEPS.power.time / STEPS.power.noiseEvery))
	local n = f.noises[1]
	T.assertEqual(n.emitter, f.player)
	T.assertEqual(n.kind, 2)
	T.assertEqual(n.radius, STEPS.power.noise)
	T.assertEqual(n.x, power.x)
	local names = {}
	for _, s in ipairs(f.sounds) do names[s.name] = (names[s.name] or 0) + 1 end
	T.assertEqual(names.taser_mine_fire, #f.noises)
	T.assertEqual(names.interact_breaker_box, 1)
	T.assertEqual(names.interact_keys_pickup, 1)
end)

T.test('son ou bruit du jeu en panne : au journal, l étape continue', function()
	local f, run = begin(2)
	_G.noise.emit = function() error('bruit casse') end
	_G.sound = nil
	for _, stop in ipairs(run.steps.stops) do f.go(stop, STEPS.power.time + 0.2) end
	T.assertEqual(run:step(), nil)
	local text = table.concat(f.log, '\n')
	T.assertTrue(text:find('bruit casse', 1, true) ~= nil and text:find('son de l etape', 1, true) ~= nil)
end)

T.test('délai : somme des tronçons et temps de l action, zombies comptés sur tout le parcours', function()
	local _, run = begin(2)
	local stops, parts = run.steps.stops, run.timeParts
	T.assertNear(parts.length, stops[1].length + stops[2].length + run.exit.length, 0.01)
	T.assertEqual(parts.actions, STEPS.power.time + STEPS.key.time)
	local mid = stops[1].points[math.floor(#stops[1].points / 2)]
	controller.zombies = { { category = 'tank', actor = { isDead = function() return false end,
		getCenter = function() return mid.x, mid.y end } } }
	local _, more = controller:idealEscapeTime(run.exit, stops)
	T.assertNear(more.zombies, escape_time.DEFAULTS.threat.tank, 1e-6, 'tank sur le premier tronçon')
	local _, alone = controller:idealEscapeTime(run.exit)
	T.assertNear(alone.length, run.exit.length, 0.01)
	T.assertEqual(alone.actions, 0)
end)

T.test('horde pendant une étape : message sans promesse de sortie ouverte', function()
	local f, run = begin(1)
	f.step(run.total + 5)
	T.assertEqual(run.phase, escape.PHASE.HORDE)
	T.assertEqual(f.messages[#f.messages], 'The horde is coming — keep following the arrow')
	T.assertEqual(f.arrow, run:step())
	T.assertTrue(#controller.zombies > 0)
end)

T.test('cinématique : recherche, étape et bruit figés', function()
	local f = wired(2)
	controller:startEscape('etapes')
	while not controller.escape.plan do f.step(0.05) end
	f.scene = {}
	f.step(5)
	T.assertEqual(controller.escape.phase, escape.PHASE.SEARCH)
	f.scene = nil
	f.step(0.2)
	local run = controller.escape
	T.assertEqual(run.phase, escape.PHASE.COUNTDOWN, 'elle reprend où elle en était')
	T.assertEqual(run.plan, nil)
	f.scene = {}
	f.go(run:step(), 20)
	T.assertEqual(run.steps.index, 1)
	T.assertEqual(run.steps.progress, 0)
	T.assertEqual(#f.noises, 0)
	T.assertEqual(f.arrow, run:step(), 'la flèche reste la nôtre')
end)

T.test('mort, redémarrage, changement de carte : rien ne survit de la partie d avant', function()
	local f, run = begin(2)
	f.go(run:step(), STEPS.power.time + 0.2)
	T.assertEqual(run.steps.index, 2)
	local gameOver = hud.gameOver
	hud.gameOver = function() end
	f.dead = true
	f.step(0.1)
	hud.gameOver = gameOver
	T.assertEqual(run.phase, escape.PHASE.DEAD)
	T.assertEqual(f.arrow, nil)
	local old = run.steps.stops
	controller:endEscape()
	T.assertEqual(controller.escape, nil)
	f, run = begin(2)
	T.assertEqual(run.steps.index, 1)
	T.assertTrue(gapOf(run.steps.stops[1], old[1]) >= config.escape.exitGap / 2, 'une autre place')
	f, run = begin(2, 'autre carte')
	T.assertEqual(run.steps.index, 1)
	controller:endEscape()
	T.assertEqual(f.arrow, nil)
	f, run = begin(0)
	T.assertEqual(run.steps, nil, 'étapes coupées : la sortie seule, comme avant')
	T.assertEqual(f.arrow, run.exit)
	T.assertTrue(f.messages[1]:find('Get to the exit', 1, true) ~= nil)
end)

T.test('rythme du joueur : les secondes passées sur place ne comptent pas', function()
	local _, run = begin(2)
	local parts = run.timeParts
	controller:learnEscapePace(parts.estimate)
	T.assertNear(escape_time.skill, 1, 1e-6)
	controller:learnEscapePace((parts.estimate - parts.actions) * 0.8 + parts.actions)
	T.assertNear(escape_time.skill, 0.9, 1e-6)
	escape_time.skill = 1
end)

T.test('ANTIDOTE : étapes hors du bunker et des scènes, nouvelles après une sauvegarde reprise', function()
	local antidote = require('scripts/antidote')
	local previous
	for _ = 1, 2 do
		local f = wired(2)
		controller.currentMapID = 'antidote'
		-- carte 500 x 500 ; départ dans le centre commercial (player_spawn), une scène à côté
		_G.game.worldObject = makeWorld(open(500, 500), { box('cutscene_trigger', 2140, 7048, 300, 200) })
		f.px, f.py, f.played = 1400, 7048, true
		T.assertTrue(controller:startEscape('antidote'))
		f.step(1.4)
		local run = controller.escape
		local accepts = antidote.exitFilter(_G.game.worldObject)
		for _, place in ipairs({ run.steps.stops[1], run.steps.stops[2], run.exit }) do
			T.assertTrue(accepts(place.x, place.y), place.x .. ',' .. place.y)
		end
		if previous then T.assertTrue(gapOf(previous, run.steps.stops[1]) >= config.escape.exitGap / 2) end
		previous = run.steps.stops[1]
	end
end)

T.test('le module ne termine ni ne sauvegarde rien, et ne dessine rien', function()
	local text = io.open('../../files/scripts/escape_steps.lua'):read('*a'):gsub('%-%-[^\n]*', '')
	for _, name in ipairs({ 'finishLevel', 'savePlayerPersistentData', 'changeLevel', 'saveGame', 'graphics', 'spriteBatch' }) do
		T.assertEqual(text:find(name), nil, name)
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
