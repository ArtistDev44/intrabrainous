-- Percée : poches sur le trajet, caches, horde par derrière, délai, point chaud, record.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local config = require('scripts/config')
local escape = require('scripts/escape')
local escape_steps = require('scripts/escape_steps')
local escape_time = require('scripts/escape_time')
local breakthrough = require('scripts/breakthrough')
local scavenge = require('scripts/scavenge')
local fake_dead = require('scripts/fake_dead')

local ROUTE = config.escape.route
_G.print = function() end

local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

--- Trajet droit de A vers B.
local function straightExit(length)
	return { x = 100 + length, y = 480, length = length,
		points = { { x = 100, y = 480 }, { x = 100 + length, y = 480 } } }
end

local function count(pockets)
	local n = 0
	for _, p in ipairs(pockets) do n = n + #p.members end
	return n
end

T.test('plan : trois ou quatre poches entre le départ et la sortie, sous le plafond', function()
	local seen = {}
	for seed = 1, 40 do
		local pockets = breakthrough.plan(ROUTE, straightExit(3000).points, T.makeRng(seed * 104729))
		seen[#pockets] = true
		local before = 0
		for _, p in ipairs(pockets) do
			T.assertTrue(p.at > before, 'dans l ordre du trajet')
			T.assertTrue(p.at >= ROUTE.startClear and p.at <= 3000 - ROUTE.endClear, p.at)
			before = p.at
		end
		T.assertTrue(count(pockets) <= config.waves.maxAliveCap, count(pockets))
		local kinds = {}
		for _, p in ipairs(pockets) do
			for _, m in ipairs(p.members) do
				kinds[m.kind] = (kinds[m.kind] or 0) + 1
				T.assertTrue(config.zombies[m.category] ~= nil, m.category)
			end
		end
		T.assertTrue(kinds.sleep > kinds.awake and kinds.feign > 0, 'endormis, faux morts, quelques éveillés')
	end
	T.assertTrue(seen[3] and seen[4] and not seen[2] and not seen[5])
	T.assertEqual(#breakthrough.plan(ROUTE, straightExit(1100).points, T.makeRng(1)), 2, 'trajet court')
	T.assertEqual(#breakthrough.plan(ROUTE, straightExit(600).points, T.makeRng(1)), 0, 'trop court')
	T.assertEqual(#breakthrough.plan(ROUTE, {}, T.makeRng(1)), 0)
end)

--- Faux monde ouvert : 260 x 60 tuiles de 16 px.
local function makeWorld()
	local w, h = 260, 60
	local stride, states = w + 1, {}
	for y = 1, h do
		for x = 1, w do states[y * stride + x] = 0 end
	end
	local tiles = {}
	function tiles:getSize() return w, h end
	function tiles:getTileSize() return 16, 16 end
	function tiles:getTileIndex(x, y) return y * stride + x end
	function tiles:worldToGrid(x, y) return math.ceil(x / 16), math.ceil(y / 16) end
	return { objects = {}, getPathfindingGrid = function() return states end,
		getFloorTileGrid = function() return tiles end }
end

--- Contrôleur minimal : seulement ce que breakthrough.update appelle.
local function fakeOwner(f)
	local owner = { zombies = {}, gameTime = 0 }
	function owner:livingCounts()
		local awake, sleeping = 0, 0
		for _, z in ipairs(self.zombies) do
			if z.converted then
			elseif z.dormant or z.senses then sleeping = sleeping + 1
			else awake = awake + 1 end
		end
		return awake, sleeping
	end
	function owner:risingBodies() return 0 end
	function owner:playerSeesPoint(_, _, _, p) return f.sees ~= nil and f.sees(p) end
	function owner:spawnZombieAt(category, x, y, opts)
		local actor = { getCenter = function() return x, y end, setCanUsePath = function() end }
		local z = { actor = actor, category = category, x = x, y = y, dormant = opts.dormant,
			group = opts.group }
		self.zombies[#self.zombies + 1] = z
		return z
	end
	function owner:attendZombie(z) z.senses = true return true end
	function owner:wakeZombie(z) z.dormant, z.senses = false, nil f.woken[#f.woken + 1] = z return true end
	return owner
end

local function setup(length, options)
	options = options or {}
	local f = { woken = {}, filled = {}, feigns = 0, sees = options.sees }
	_G.game = { worldObject = makeWorld() }
	_G.getPlayerActor = function() return { getWeapon = function() return { mag = f.mag or 15 } end } end
	_G.sound = { playWorld = function() end }
	f.fill, f.feign = scavenge.fill, fake_dead.place
	scavenge.fill = function(_, spot) f.filled[#f.filled + 1] = spot end
	fake_dead.place = function(owner, x, y)
		f.feigns = f.feigns + 1
		local z = owner:spawnZombieAt('normal', x, y, { dormant = true })
		z.converted, z.dormant = true, true
		return z
	end
	f.owner = fakeOwner(f)
	f.run = breakthrough.new(ROUTE, straightExit(length or 3000), T.makeRng(options.seed or 3))
	function f.walk(x, seconds, y)
		if f.owner.resumed and not f.resumed then
			f.resumed = true
			f.run = breakthrough.new(ROUTE, straightExit(length or 3000), T.makeRng(3), true)
			if f.owner.escape then f.owner.escape.breach = f.run end
		end
		for _ = 1, math.floor((seconds or 1) * 20) do
			f.owner.gameTime = f.owner.gameTime + 0.05
			f.run:update(f.owner, 0.05, x, y or 480)
		end
	end
	function f.restore() scavenge.fill, fake_dead.place = f.fill, f.feign end
	return f
end

T.test('poches : posées au fil de l avancée, loin, hors de vue, sans barrer la route', function()
	local f = setup(3000, { sees = function(p) return p.y > 560 end })
	local ok, err = pcall(function()
		f.walk(100, 3)
		local first = #f.owner.zombies
		T.assertTrue(first > 0 and first < count(f.run.pockets), 'la première portée seulement : ' .. first)
		for x = 100, 3100, 8 do
			local before = #f.owner.zombies
			f.walk(x, 0.2)
			for i = before + 1, #f.owner.zombies do
				local z = f.owner.zombies[i]
				T.assertTrue(dist(z, { x = x, y = 480 }) >= ROUTE.minPlayer, 'trop près')
				T.assertTrue(z.y <= 560, 'à la vue du joueur')
				T.assertTrue(math.abs(z.y - 480) >= ROUTE.lane, 'un passage reste sur le trajet')
			end
		end
		T.assertEqual(#f.owner.zombies, count(f.run.pockets), 'toutes posées')
		T.assertTrue(f.feigns > 0, 'des faux morts')
		local sleeping, awake = 0, 0
		for _, z in ipairs(f.owner.zombies) do
			if z.senses then awake = awake + 1 T.assertTrue(z.dormant == nil and z.group == nil) end
			if z.dormant and not z.converted then sleeping = sleeping + 1 T.assertEqual(z.group, 'statue') end
		end
		T.assertTrue(sleeping > awake and awake > 0, sleeping .. ' / ' .. awake)
	end)
	f.restore()
	T.assertTrue(ok, err)
end)

T.test('poches : le plafond des vivants est respecté, faux morts compris', function()
	local f = setup(3000)
	local ok, err = pcall(function()
		for _ = 1, config.waves.maxAliveCap - 2 do
			f.owner.zombies[#f.owner.zombies + 1] = { category = 'normal' }
		end
		for x = 100, 3100, 16 do f.walk(x, 0.4) end
		local mine = #f.run.list
		T.assertEqual(mine, 2)
		T.assertTrue((f.run:alive(f.owner)) <= config.waves.maxAliveCap)
	end)
	f.restore()
	T.assertTrue(ok, err)
end)

T.test('un tir réveille les dormeurs proches ; marcher passe', function()
	local f = setup(3000)
	local ok, err = pcall(function()
		f.walk(100, 3)
		local z
		for _, one in ipairs(f.run.crowd.liste) do z = z or one.z end
		f.walk(z.x - 300, 1)
		T.assertEqual(#f.woken, 0)
		f.mag = 14
		f.walk(z.x - 300, 0.05)
		T.assertTrue(#f.woken >= 2, 'les voisins aussi : ' .. #f.woken)
	end)
	f.restore()
	T.assertTrue(ok, err)
end)

T.test('caches : deux, sur de petits détours ; aucune à la reprise d une sauvegarde', function()
	local f = setup(3000)
	local ok, err = pcall(function()
		f.walk(100, 1)
		T.assertEqual(#f.filled, #ROUTE.caches)
		for _, spot in ipairs(f.filled) do
			local off = math.abs(spot.y - 480)
			T.assertTrue(off >= ROUTE.detourMin and off <= ROUTE.detourMax, off)
		end
		T.assertEqual(f.filled[1].tier, 1)
		f.filled = {}
		f.owner.resumed = true
		T.assertEqual(f.run:stock(f.owner), 0)
		T.assertEqual(#f.filled, 0)
	end)
	f.restore()
	T.assertTrue(ok, err)
end)

T.test('reprise : ni poche ni cache de plus, et les infectés rendus par le jeu comptent au plafond', function()
	local f = setup(3000)
	local saved
	local ok, err = pcall(function()
		for x = 100, 3100, 16 do f.walk(x, 0.4) end
		local alive = #f.owner.zombies
		f.run:adopt(f.owner:spawnZombieAt('tank', 0, 0, {})) -- un de la horde
		f.owner.zombies[#f.owner.zombies + 1] = { category = 'normal', converted = true } -- ennemi de la carte
		f.owner.currentMapID, f.owner.escape = 'map7', { breach = f.run }
		saved = {}
		saved[breakthrough.KEY] = breakthrough.capture(f.owner)
		f.restore()
		-- Le jeu rend les infectés sauvegardés, le mod les reprend comme « convertis ».
		local g = setup(3000)
		g.owner.resumed, g.owner.currentMapID = true, 'map7'
		for _, z in ipairs(f.owner.zombies) do
			g.owner.zombies[#g.owner.zombies + 1] = { category = z.category, converted = true }
		end
		breakthrough.stash(saved)
		g.owner.escape = { breach = g.run }
		T.assertEqual(breakthrough.capture(g.owner).alive.tank, saved[breakthrough.KEY].alive.tank,
			'resauvegarder avant la reprise ne perd rien')
		local before = #g.owner.zombies
		for x = 100, 3100, 16 do g.walk(x, 0.4) end
		T.assertEqual(#g.owner.zombies, before, 'aucune poche de plus')
		T.assertEqual(#g.filled, 0, 'aucune cache de plus')
		T.assertEqual(next(g.run:threats()), nil, 'rien de prévu dans le délai')
		T.assertEqual((g.run:alive(g.owner)), alive + 1, 'poches et horde au plafond, pas la carte')
		T.assertEqual(g.run:hordeAlive(g.owner, 19), math.max(0, alive + 1 - (config.waves.maxAliveCap - 19)))
		-- ancienne sauvegarde, sans la clé : rien à reprendre, rien de repeuplé
		local h = setup(3000)
		breakthrough.stash({})
		h.owner.resumed, h.owner.currentMapID = true, 'map7'
		h.owner.zombies = { { category = 'normal', converted = true } }
		for x = 100, 3100, 16 do h.walk(x, 0.4) end
		T.assertEqual(#h.owner.zombies, 1)
		T.assertEqual((h.run:alive(h.owner)), 0)
		h.restore()
		g.restore()
	end)
	breakthrough.forget()
	f.restore()
	T.assertTrue(ok, err)
end)

T.test('horde : lieux derrière le joueur seulement, dormeurs dépassés levés', function()
	local f = setup(3000)
	local ok, err = pcall(function()
		local points = {}
		for x = 100, 3100, 100 do points[#points + 1] = { x = x, y = 600 } end
		for _, p in ipairs(f.run:behind(points)) do T.assertTrue(p.x <= 300, 'au départ : près de A') end
		T.assertTrue(#f.run:behind(points) > 0)
		for x = 100, 2100, 16 do f.walk(x, 0.4) end
		local kept = f.run:behind(points)
		T.assertTrue(#kept > 5)
		for _, p in ipairs(kept) do T.assertTrue(p.x <= 2100 - ROUTE.behind, p.x) end
		f.walk(600, 0.05)
		T.assertNear(f.run.progress, 1996, 8, 'revenir ne fait pas reculer')
		f.woken = {}
		f.run:startHorde(f.owner)
		T.assertTrue(#f.woken > 0)
		for _, z in ipairs(f.woken) do T.assertTrue(z.x <= 2100 - ROUTE.behind) end
	end)
	f.restore()
	T.assertTrue(ok, err)
end)

T.test('point chaud : à mi-parcours, sur la route, sans chemin en plus', function()
	local exit = { x = 1000, y = 1000, length = 2000,
		points = { { x = 0, y = 0 }, { x = 1000, y = 0 }, { x = 1000, y = 1000 } } }
	local step = escape_steps.halfway(exit, 0.5, 'power')
	T.assertNear(step.x, 1000, 1e-6)
	T.assertNear(step.y, 0, 1e-6)
	T.assertEqual(config.escape.steps.max, 1)
	T.assertEqual(table.concat(config.escape.steps.kinds, ','), 'power')
	local findExit = escape.findExit
	escape.findExit = function() return exit end
	local ok, err = pcall(function()
		for value, expected in pairs({ [0] = 0, [0.99] = 1 }) do
			local plan = escape_steps.plan({ world = {}, cfg = config.escape, rng = function() return value end })
			local route = plan:advance(0, 0)
			T.assertEqual(route.exit, exit)
			T.assertEqual(#route.steps, expected)
			local legs = escape_steps.trip(config.escape.steps, route.steps, exit)
			for _, leg in ipairs(legs) do T.assertEqual(leg.length, 0) end
		end
	end)
	escape.findExit = findExit
	T.assertTrue(ok, err)
end)

T.test('délai : les poches prévues comptent, et peuvent dépasser le temps de course', function()
	local run = breakthrough.new(ROUTE, straightExit(2000), T.makeRng(2))
	local controller = require('scripts/controller')
	controller.zombies, controller.features, escape_time.skill = {}, {}, 1
	_G.game = {}
	_G.getPlayerActor = function() return {} end
	local exit = straightExit(2000)
	local empty = controller:idealEscapeTime(exit)
	local full, parts = controller:idealEscapeTime(exit, nil, run:threats())
	T.assertTrue(parts.zombies > 0.6 * parts.run or parts.zombies >= 15, parts.zombies)
	T.assertTrue(full > empty + 10, empty .. ' -> ' .. full)
	T.assertTrue(config.escape.time.threatMax > 1)
end)

T.test('record par carte : le meilleur temps, puis le plus de tués', function()
	local run_report = require('scripts/run_report')
	_G.configLoader = { associatedSaving = {}, readFile = function() end,
		associateSaving = function(self, c, f, fn) self.associatedSaving[c .. f] = fn end }
	_G.game = { modSaveList = {}, saveModPreferences = function() end,
		setModSavePreference = function(c, f) _G.game.modSaveList[c] = f end }
	local previous, beaten = run_report.recordTime('map7', 90.6, 4)
	T.assertEqual(previous, nil)
	T.assertTrue(beaten)
	previous, beaten = run_report.recordTime('map7', 100, 20)
	T.assertEqual(previous.time, 90)
	T.assertFalse(beaten)
	previous, beaten = run_report.recordTime('map7', 80, 1)
	T.assertTrue(beaten)
	T.assertEqual(select(1, run_report.recordTime('map7', 80, 0)).kills, 1)
	local hud = require('scripts/hud')
	_G._T = nil
	T.assertTrue(hud.escapeText({ time = 80, kills = 1, record = previous, newRecord = true }):find('1:30', 1, true) ~= nil)
	T.assertTrue(hud.escapeText({ time = 99, kills = 1, record = { time = 80 } }):find('1:20', 1, true) ~= nil)
end)

T.test('crochet de sauvegarde : une clé à part, lue au chargement', function()
	local hooks = {}
	_G.hook = { add = function(event, id, fn) hooks[#hooks + 1] = { event, id, fn } end }
	local owner = { currentMapID = 'm', zombies = {}, escape = { breach = { list = {} } } }
	T.assertTrue(breakthrough.install(owner))
	T.assertFalse(breakthrough.install(owner), 'une seule fois')
	T.assertEqual(hooks[1][1], 'saveGame')
	local saved = {}
	hooks[1][3](saved)
	T.assertEqual(saved[breakthrough.KEY].map, 'm')
	_G.hook = nil
	local source = io.open('../../files/scripts/controller.lua'):read('*a')
	for _, call in ipairs({ 'breakthrough.install(controller)', 'breakthrough.stash(game.saveData)',
		'breakthrough.forget()', 'run.rng, self.resumed)', 'breach:adopt(entry)' }) do
		T.assertTrue(source:find(call, 1, true) ~= nil, call)
	end
end)

T.test('le module ne termine ni ne sauvegarde la partie', function()
	local text = io.open('../../files/scripts/breakthrough.lua'):read('*a'):gsub('%-%-[^\n]*', '')
	for _, name in ipairs({ 'finishLevel', 'savePlayerPersistentData', 'level_change', 'trigger%(', 'game%.save%(' }) do
		T.assertEqual(text:find(name), nil, name)
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
