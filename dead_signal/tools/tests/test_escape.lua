-- Mode Fuite : choix de la sortie, compte à rebours, horde, réussite, câblage.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local config = require('scripts/config')
local escape = require('scripts/escape')
local escape_time = require('scripts/escape_time')
local escape_hud = require('scripts/escape_hud')
local wave_director = require('scripts/wave_director')

-- sortie seule : les étapes sont dans test_escape_steps.lua, la route dans test_breakthrough.lua
config.escape.steps.max = 0
config.escape.route.enabled = false

local CHAR = { ['.'] = 0, ['#'] = 2, ['+'] = 3, ['~'] = 5, ['w'] = 6 }

local function with(base, changes)
	local copy = {}
	for k, v in pairs(base) do copy[k] = v end
	for k, v in pairs(changes or {}) do copy[k] = v end
	return copy
end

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
	return {
		objects = objects or {}, states = states, stride = stride,
		getPathfindingGrid = function() return states end,
		getFloorTileGrid = function() return tiles end,
	}
end

local function door(world, gx, gy, fields)
	return with({ class = 'door', DOOR = true,
		getPFGridUpdateIndexes = function() return { gy * world.stride + gx } end }, fields)
end

--- Porte du jeu : deux tuiles de large, ici dans un mur vertical.
local function wideDoor(world, gx, gy, fields)
	return with(door(world, gx, gy, fields), { getPFGridUpdateIndexes = function()
		return { gy * world.stride + gx, (gy + 1) * world.stride + gx }
	end })
end

--- Porte à carte, règle de keycard_door.lua:8. Jamais de `locked` dans les cartes du jeu.
local function keycardDoor(world, gx, gy, key)
	return wideDoor(world, gx, gy, { class = 'keycard_door', key = key,
		verifyKeycard = function(self, actor, silent)
			T.assertTrue(silent, 'sinon le jeu fait parler le joueur')
			if not actor.PLAYER then return true end
			return self.opened or self.lockBroken or not self.key or actor:hasKey(self.key) == true
		end })
end

local function playerWith(key)
	return { PLAYER = true, hasKey = function(_, wanted) return wanted == key end }
end

local function area(class, x1, y1, x2, y2)
	return { class = class,
		getCenter = function() return (x1 + x2) / 2, (y1 + y2) / 2 end,
		getDimensions = function() return x2 - x1, y2 - y1 end }
end

local function open(w, h)
	local rows = {}
	for y = 1, h do rows[y] = string.rep('.', w) end
	return rows
end

--- Centre en px d'une tuile.
local function at(gx, gy) return (gx - 0.5) * 16, (gy - 0.5) * 16 end

local function find(world, px, py, options)
	options = options or {}
	return escape.findExit({ world = world, px = px, py = py, rng = options.rng or T.makeRng(3),
		cfg = with(config.escape, options.cfg), getPath = options.getPath, log = options.log,
		player = options.player, recent = options.recent, allowed = options.allowed })
end

-- ---------------------------------------------------------------------------
-- Trajet
-- ---------------------------------------------------------------------------

T.test('flood : distances à pied, angles de mur et portes', function()
	local world = makeWorld({
		'.....',
		'.##..',
		'.#...',
		'.#+##',
		'.#...',
	})
	local grid = escape.readGrid(world)
	T.assertEqual(grid.stride, 6)
	grid.blocked = {}
	local field = escape.flood(grid, 1, 1)
	local function d(x, y) return field.dist[y * 6 + x] end
	T.assertEqual(d(1, 1), 0)
	T.assertEqual(d(1, 5), 20, 'quatre tuiles tout droit')
	T.assertEqual(d(4, 2), 20, 'pas de diagonale contre un angle de mur (17)')
	T.assertTrue(d(3, 5) ~= nil, 'une porte ordinaire se traverse')
	T.assertEqual(d(2, 2), nil)
	grid.blocked[4 * 6 + 3] = true
	T.assertEqual(escape.flood(grid, 1, 1).dist[5 * 6 + 3], nil, 'porte interdite : pièce fermée')
end)

T.test('flood : un mur ne s escalade que si on le demande', function()
	local grid = escape.readGrid(makeWorld({ '..~..', '..~..' }))
	T.assertEqual(escape.flood(grid, 1, 1).dist[6 + 5], nil)
	grid.climb = true
	T.assertTrue(escape.flood(grid, 1, 1).dist[6 + 5] ~= nil)
end)

T.test('sortie : loin, dégagée, confirmée par la recherche du jeu', function()
	local world = makeWorld(open(120, 60))
	local px, py = at(5, 5)
	local asked = 0
	for seed = 1, 20 do
		local exit = find(world, px, py, { rng = T.makeRng(seed), getPath = function(gx, gy, gx2, gy2)
			asked = asked + 1
			T.assertEqual(gx, 5)
			T.assertEqual(gy, 5)
			return { gy * world.stride + gx, gy2 * world.stride + gx2 }
		end })
		T.assertEqual(exit.source, 'game')
		T.assertTrue(exit.length >= config.escape.pathMin)
		local d = math.sqrt((exit.x - px) ^ 2 + (exit.y - py) ^ 2)
		T.assertTrue(d >= config.escape.straightMin)
		T.assertTrue(exit.length >= d - 1, 'le trajet ne peut pas être plus court que la ligne droite')
	end
	T.assertEqual(asked, 20, 'le premier lieu suffit')
end)

T.test('sortie : replis si la recherche du jeu manque, échoue ou renonce', function()
	local world = makeWorld(open(120, 60))
	local px, py = at(5, 5)
	T.assertEqual(find(world, px, py).source, 'grid')
	local calls, logged = 0, nil
	local exit = find(world, px, py, { getPath = function() calls = calls + 1 return false end })
	T.assertEqual(exit.source, 'grid')
	T.assertEqual(calls, config.escape.tries, 'nombre de recherches borné')
	exit = find(world, px, py, { getPath = function() error('casse') end, log = function(m) logged = m end })
	T.assertEqual(exit.source, 'grid')
	T.assertTrue(logged:find('casse') ~= nil)
end)

T.test('sortie : jamais derrière une porte verrouillée quand le reste suffit', function()
	local rows = open(160, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 90) .. ((y == 20 or y == 21) and '+' or '#') .. rows[y]:sub(92) end
	local world = makeWorld(rows)
	world.objects = { wideDoor(world, 91, 20, { locked = true }) }
	local px, py = at(4, 20)
	for seed = 1, 20 do
		-- La recherche du jeu traverse la porte : son avis ne doit pas suffire.
		local exit = find(world, px, py, { rng = T.makeRng(seed), getPath = function(gx, gy)
			return { gy * world.stride + gx, 20 * world.stride + 91 }
		end })
		T.assertTrue(exit.x < 90 * 16, 'sortie du côté accessible')
		T.assertEqual(exit.source, 'grid')
	end
	world.objects[1].opened = true
	local crossed = false
	for seed = 1, 20 do crossed = crossed or find(world, px, py, { rng = T.makeRng(seed) }).x > 91 * 16 end
	T.assertTrue(crossed, 'porte ouverte : l autre côté redevient possible')
end)

T.test('porte à carte : fermée sans la carte, ouverte avec, jamais enfoncée', function()
	local rows = open(160, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 90) .. ((y == 20 or y == 21) and '+' or '#') .. rows[y]:sub(92) end
	local world = makeWorld(rows)
	world.objects = { keycardDoor(world, 91, 20, 'acces') }
	local px, py = at(4, 20)
	local function crossed(player)
		local any = false
		for seed = 1, 20 do
			any = any or find(world, px, py, { rng = T.makeRng(seed), player = player }).x > 91 * 16
		end
		return any
	end
	T.assertFalse(crossed(playerWith(nil)), 'sans carte')
	T.assertFalse(crossed(playerWith('labo')), 'mauvaise carte')
	T.assertFalse(crossed(nil), 'joueur illisible : fermée')
	T.assertTrue(crossed(playerWith('acces')), 'avec la carte')
	world.objects[1].opened = true
	T.assertTrue(crossed(playerWith(nil)), 'déjà ouverte')
	-- Enfermé derrière elle : aucune sortie, même en forçant.
	rows = open(120, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 10) .. ((y == 20 or y == 21) and '+' or '#') .. rows[y]:sub(12) end
	world = makeWorld(rows)
	world.objects = { keycardDoor(world, 11, 20, 'acces') }
	T.assertEqual(find(world, px, py, { player = playerWith(nil) }), nil)
	-- La horde n'arrive pas non plus de l'autre côté.
	for _, p in ipairs(escape.hordePoints(world, px, py, { x = 5000, y = 0 }, config.escape, playerWith(nil))) do
		T.assertTrue(p.x < 11 * 16)
	end
end)

T.test('passages : deux tuiles d abord, une seule seulement faute de mieux', function()
	local rows = open(160, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 90) .. (y == 20 and '.' or '#') .. rows[y]:sub(92) end
	local px, py = at(4, 20)
	for seed = 1, 20 do
		T.assertTrue(find(makeWorld(rows), px, py, { rng = T.makeRng(seed) }).x < 90 * 16)
	end
	rows = open(120, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 10) .. (y == 20 and '.' or '#') .. rows[y]:sub(12) end
	T.assertEqual(find(makeWorld(rows), px, py).source, 'grid', 'seule issue : on la prend')
	-- Joueur collé à un mur, sur une tuile sans carré libre autour.
	rows = open(120, 40)
	rows[1] = '.' .. string.rep('#', 119)
	T.assertTrue(find(makeWorld(rows), at(1, 1)) ~= nil)
end)

T.test('trajet de la sortie : points depuis le joueur, murs comptés', function()
	local world = makeWorld(open(120, 60))
	local px, py = at(5, 5)
	local function check(exit)
		local points = exit.points
		T.assertTrue(#points >= 2)
		T.assertNear(points[1].x, px, 17)
		T.assertNear(points[1].y, py, 17)
		T.assertNear(points[#points].x, exit.x, 0.01)
		T.assertNear(points[#points].y, exit.y, 0.01)
		return points
	end
	local exit = find(world, px, py)
	local points, length = check(exit), 0
	for i = 2, #points do
		length = length + math.sqrt((points[i].x - points[i - 1].x) ^ 2 + (points[i].y - points[i - 1].y) ^ 2)
	end
	T.assertNear(length, exit.length, 30)
	T.assertEqual(exit.climbs, 0)
	-- Le jeu peut rendre son chemin dans l'autre sens.
	for _, backwards in ipairs({ false, true }) do
		exit = find(world, px, py, { getPath = function(gx, gy, gx2, gy2)
			local path = { gy * world.stride + gx, 6 * world.stride + 6, gy2 * world.stride + gx2 }
			if backwards then path[1], path[3] = path[3], path[1] end
			return path
		end })
		T.assertEqual(exit.source, 'game')
		T.assertEqual(#check(exit), 3)
	end
	local rows = open(120, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 10) .. '~' .. rows[y]:sub(12, 20) .. '~' .. rows[y]:sub(22) end
	exit = find(makeWorld(rows), px, py)
	T.assertEqual(exit.source, 'force')
	T.assertEqual(exit.climbs, 2)
	check(exit)
end)

T.test('parties de suite : sorties différentes et écartées, mémoire bornée', function()
	local world = makeWorld(open(200, 120))
	local px, py = at(5, 60)
	local previous = {}
	for game = 1, 12 do
		local exit = find(world, px, py, { rng = T.makeRng(game), recent = escape.recentExits('suite') })
		for i = math.max(1, #previous - config.escape.exitMemory + 1), #previous do
			local d = math.sqrt((exit.x - previous[i].x) ^ 2 + (exit.y - previous[i].y) ^ 2)
			T.assertTrue(d >= config.escape.exitGap / 2, 'partie ' .. game .. ' : ' .. d)
		end
		previous[#previous + 1] = exit
		escape.remember('suite', exit, config.escape.exitMemory)
		T.assertTrue(#escape.recentExits('suite') <= config.escape.exitMemory)
	end
	T.assertEqual(escape.recentExits('suite')[1].x, previous[12].x, 'la plus récente d abord')
	T.assertEqual(#escape.recentExits('autre carte'), 0)
	-- Carte trop petite pour l'écart : la sortie la plus ancienne revient, jamais d'échec.
	local small = makeWorld(open(60, 20))
	for game = 1, 8 do
		local exit = find(small, 40, 152, { rng = T.makeRng(game), recent = escape.recentExits('petite') })
		T.assertTrue(exit ~= nil, 'partie ' .. game)
		escape.remember('petite', exit, config.escape.exitMemory)
	end
end)

T.test('lieux refusés par la carte : jamais choisis, même en forçant', function()
	local px, py = at(5, 5)
	local world = makeWorld(open(120, 60))
	for seed = 1, 20 do
		T.assertTrue(find(world, px, py, { rng = T.makeRng(seed), allowed = function(x) return x < 1500 end }).x < 1500)
	end
	T.assertEqual(find(world, px, py, { allowed = function() return false end }), nil)
end)

T.test('sortie : départ enfermé, on enfonce ou on escalade, jamais une porte scellée', function()
	local rows = open(120, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 10) .. (y == 20 and '+' or '#') .. rows[y]:sub(12) end
	local px, py = at(4, 20)
	local world = makeWorld(rows)
	world.objects = { door(world, 11, 20, { locked = true }) }
	T.assertEqual(find(world, px, py).source, 'force')
	for _, fields in ipairs({ { locked = true, unbreakableWhenLocked = true },
		{ class = 'keycard_door', locked = true }, { class = 'door_elevator' }, { class = 'door_inoperable' } }) do
		world.objects = { door(world, 11, 20, fields) }
		local exit, reason = find(world, px, py)
		T.assertEqual(exit, nil, tostring(fields.class))
		T.assertEqual(reason, 'aucun lieu assez loin')
	end
	rows[20] = rows[20]:gsub('%+', '~')
	T.assertEqual(find(makeWorld(rows), px, py).source, 'force', 'mur à escalader')
end)

T.test('sortie : à l écart des zones qui terminent un niveau, repaire refusé', function()
	for class in pairs(escape.LEVEL_END_CLASSES) do
		local world = makeWorld(open(120, 60), { area(class, 1500, 400, 1700, 600) })
		local px, py = at(5, 5)
		local margin = config.escape.levelEndMargin
		for seed = 1, 30 do
			local exit = find(world, px, py, { rng = T.makeRng(seed) })
			T.assertFalse(exit.x > 1500 - margin and exit.x < 1700 + margin
				and exit.y > 400 - margin and exit.y < 600 + margin, class)
		end
	end
	local world = makeWorld(open(120, 60), { { class = 'hideout_door' } })
	local exit, reason = find(world, at(5, 5))
	T.assertEqual(exit, nil)
	T.assertEqual(reason, 'repaire')
	T.assertEqual(select(2, find({}, 0, 0)), 'grille absente')
	T.assertEqual(find(makeWorld(open(12, 12)), at(5, 5)), nil, 'pièce minuscule')
end)

T.test('zones de fin : seules les zones actives coupent le trajet', function()
	local px, py = at(5, 20)
	for class, state in pairs({ level_switch = {}, level_return = {}, extraction_area = { enabled = true } }) do
		local world = makeWorld(open(160, 40), { with(area(class, 800, 0, 830, 640), state) })
		for seed = 1, 10 do T.assertTrue(find(world, px, py, { rng = T.makeRng(seed) }).x < 800, class) end
	end
	for _, class in ipairs({ 'extraction_area', 'extraction_area_npc' }) do
		local world = makeWorld(open(160, 40), { area(class, 800, 0, 830, 640) })
		local crossed = false
		for seed = 1, 10 do crossed = crossed or find(world, px, py, { rng = T.makeRng(seed) }).x > 830 end
		T.assertTrue(crossed, class .. ' inerte')
	end
	-- Départ collé à une zone active (iv2_map12_side) : pas emmuré pour autant.
	local world = makeWorld(open(120, 40), { area('level_switch', px + 6, 200, px + 100, 420) })
	T.assertTrue(find(world, px, py) ~= nil)
end)

T.test('sortie : un mur invisible arrête le joueur, même absent de la grille du jeu', function()
	local px, py = at(5, 20)
	for class in pairs(escape.INVISIBLE_WALLS) do
		local world = makeWorld(open(160, 40), { area(class, 1440, 0, 1450, 640) })
		for seed = 1, 20 do
			local exit = find(world, px, py, { rng = T.makeRng(seed), getPath = function(gx, gy, gx2, gy2)
				return { gy * world.stride + gx, gy2 * world.stride + gx2 }
			end })
			T.assertTrue(exit.x < 1440, class)
		end
	end
	local world = makeWorld(open(120, 60), { area('invisible_wall', 0, 0, 400, 400) })
	T.assertTrue(find(world, at(5, 5)) ~= nil, 'départ dans la zone : on peut en sortir')
end)

T.test('sol : ni sortie ni horde dans le vide autour du décor, sauf carte sans sol', function()
	local world = makeWorld(open(160, 60))
	local tiles = world.getFloorTileGrid()
	local function id(index) return index % world.stride > 100 and 0 or 893 end
	tiles.getTileValue = function(_, index) return id(index) end
	local px, py = at(5, 5)
	for seed = 1, 20 do
		T.assertTrue(find(world, px, py, { rng = T.makeRng(seed) }).x <= 100 * 16)
	end
	for _, p in ipairs(escape.hordePoints(world, px, py, { x = 0, y = 0 }, config.escape)) do
		T.assertTrue(p.x <= 100 * 16)
	end
	id = function() return 100 end
	T.assertTrue(find(world, px, py) ~= nil)
	T.assertTrue(#escape.hordePoints(world, px, py, { x = 0, y = 0 }, config.escape) > 0)
end)

T.test('points de la horde : reliés au joueur, loin de la sortie', function()
	local rows = open(100, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 60) .. '#' .. rows[y]:sub(62) end
	local px, py = at(5, 20)
	local exit = { x = 600, y = 320 }
	local points = escape.hordePoints(makeWorld(rows), px, py, exit, config.escape)
	T.assertTrue(#points > 50)
	for _, p in ipairs(points) do
		T.assertTrue(p.x < 60 * 16, 'zone fermée au joueur')
		T.assertTrue(math.sqrt((p.x - exit.x) ^ 2 + (p.y - exit.y) ^ 2) >= config.escape.exitClearance)
	end
	T.assertEqual(#escape.hordePoints({}, px, py, exit, config.escape), 0)
end)

T.test('points de la horde : trajet borné, et la zone d où elle peut sortir', function()
	-- Une rivière coupe la carte ; un seul pont, très loin.
	local rows = open(300, 60)
	rows[30] = string.rep('#', 295) .. '.....'
	local px, py = at(5, 20)
	local far = { x = 5000, y = 0 }
	local points = escape.hordePoints(makeWorld(rows), px, py, far, config.escape)
	T.assertTrue(#points > 50)
	for _, p in ipairs(points) do T.assertTrue(p.y < 30 * 16, 'pas sur l autre rive') end
	-- Cour qui ne s'ouvre que par une tuile : la horde naît dedans, quitte à être proche.
	rows = open(120, 40)
	for y = 1, 40 do rows[y] = rows[y]:sub(1, 26) .. (y == 20 and '.' or '#') .. rows[y]:sub(28) end
	for _, p in ipairs(escape.hordePoints(makeWorld(rows), px, py, far, config.escape)) do
		T.assertTrue(p.x < 27 * 16)
	end
end)

-- ---------------------------------------------------------------------------
-- Déroulé
-- ---------------------------------------------------------------------------

local function started(options)
	options = options or {}
	local run = escape.new(with(config.escape, options.cfg), config.waves, T.makeRng(options.seed or 5))
	run:setExit({ x = 5000, y = 0, length = 1800, source = 'game' }, options.seconds or 60)
	return run
end

T.test('compte à rebours : délai donné, sinon calculé, toujours faisable', function()
	local run = started()
	T.assertEqual(run.total, 60)
	T.assertEqual(run.timer, 60)
	-- Même calcul sans délai imposé ; la course du joueur fait 90 px/s.
	for length = config.escape.pathFloor, config.escape.pathMax, 100 do
		local seconds = run:setExit({ x = 0, y = 0, length = length })
		T.assertEqual(seconds, (escape_time.compute(config.escape.time, { length = length })))
		T.assertTrue(seconds > length / 90 * 1.2, 'trajet ' .. length)
	end
	T.assertEqual(escape.formatTime(65), '1:05')
	T.assertEqual(escape.formatTime(0.2), '0:01')
	T.assertEqual(escape.formatTime(-3), '0:00')
end)

T.test('alertes à 60, 30 et 10 s, une fois chacune, puis la horde', function()
	local run = started({ seconds = 87 })
	local seen, horde = {}, 0
	for _ = 1, 100 * 20 do
		for _, ev in ipairs(run:update(0.05, 0, 0, 0)) do
			if ev.type == 'alert' then seen[#seen + 1] = ev.seconds end
			if ev.type == 'horde' then horde = horde + 1 end
			T.assertFalse(ev.type == 'spawn' and horde == 0, 'aucun zombie avant la fin')
		end
	end
	T.assertEqual(table.concat(seen, ','), '60,30,10')
	T.assertEqual(horde, 1)
	T.assertEqual(run.phase, escape.PHASE.HORDE)
end)

T.test('pause : dt nul, rien n avance', function()
	local run = started()
	run:update(1, 0, 0, 0)
	local timer, elapsed = run.timer, run.elapsed
	for _ = 1, 100 do T.assertEqual(#run:update(0, 5000, 0, 0), 0) end
	T.assertEqual(run.timer, timer)
	T.assertEqual(run.elapsed, elapsed)
	T.assertEqual(run.hold, 0)
	T.assertFalse(run:wantsPoints(0))
	T.assertFalse(escape.new(config.escape, config.waves):wantsExit(0))
end)

T.test('sortie : 2 s sur place, remises à zéro si on s éloigne, ouverte pendant la horde', function()
	for _, horde in ipairs({ false, true }) do
		local run = started()
		if horde then run:update(200, 0, 0, 30) end
		T.assertEqual(run.phase, horde and escape.PHASE.HORDE or escape.PHASE.COUNTDOWN)
		run:update(1.5, 5000, 0, 30)
		run:update(0.1, 5100, 0, 30)
		run:update(1.5, 5010, 0, 30)
		T.assertTrue(run:isRunning(), 'le temps ne se cumule pas entre deux passages')
		local ev = run:update(0.6, 5010, 0, 30)[1]
		T.assertEqual(ev.type, 'escaped')
		T.assertFalse(run:isRunning())
		T.assertEqual(run:hudState(), nil)
		T.assertEqual(#run:update(1, 5010, 0, 0), 0, 'réussite annoncée une seule fois')
		run:playerDied()
		T.assertEqual(run.phase, escape.PHASE.ESCAPED)
	end
end)

--- Déroule la horde ; tue `kills` zombies par seconde. Rend les tailles de groupe.
local function simulate(run, seconds, killEvery)
	local alive, peak, spawned, groups, last, sinceKill, t = 0, 0, {}, {}, -99, 0, 0
	run:update(500, 0, 0, 0)
	for _ = 1, seconds * 20 do
		t = t + 0.05
		sinceKill = sinceKill + 0.05
		if killEvery and sinceKill >= killEvery and alive > 0 then alive, sinceKill = alive - 1, 0 end
		for _, ev in ipairs(run:update(0.05, 0, 0, alive)) do
			alive = alive + 1
			spawned[ev.category] = (spawned[ev.category] or 0) + 1
			if t - last > 1 then groups[#groups + 1] = 0 end
			groups[#groups] = groups[#groups] + 1
			last = t
			T.assertTrue(alive <= run:aliveCap() and alive <= config.waves.maxAliveCap, 'plafond')
			peak = math.max(peak, alive)
		end
	end
	return groups, spawned, peak, alive
end

T.test('horde : sans fin, par petits groupes, sous le plafond, remplacée', function()
	local run = started()
	local groups, _, peak = simulate(run, 60)
	T.assertTrue(peak >= run:aliveCap() - config.waves.groupMin, 'la carte se remplit : ' .. peak)
	for i, size in ipairs(groups) do
		T.assertTrue(size <= config.waves.groupMax, 'groupe ' .. i .. ' de ' .. size)
	end
	local total = 0
	groups = simulate(started({ seed = 9 }), 600, 0.8)
	for _, size in ipairs(groups) do total = total + size end
	T.assertTrue(total > 300, 'dix minutes sans tarir : ' .. total)
end)

T.test('horde : composition des vagues, une classe future y entre toute seule', function()
	local original = wave_director.composeWave
	local asked = {}
	wave_director.composeWave = function(cfg, wave)
		T.assertEqual(cfg, config.waves)
		asked[#asked + 1] = wave
		return { 'exploder', 'normal' }
	end
	local ok, err = pcall(function()
		local _, spawned = simulate(started(), 30, 0.5)
		T.assertTrue(spawned.exploder > 0 and spawned.normal > 0)
		T.assertEqual(asked[1], config.escape.hordeWave)
		T.assertEqual(asked[2], config.escape.hordeWave + 1)
	end)
	wave_director.composeWave = original
	T.assertTrue(ok, err)
	local _, spawned = simulate(started(), 900, 0.4)
	for category in pairs(spawned) do T.assertTrue(config.zombies[category] ~= nil, category) end
	T.assertTrue(spawned.normal > 0 and spawned.tank > 0, 'la vraie composition est variée')
end)

T.test('horde : apparition refusée, le zombie revient sans être perdu', function()
	local run = started()
	run:update(500, 0, 0, 0)
	local ev = run:update(0.05, 0, 0, 0)[1]
	T.assertEqual(ev.type, 'spawn')
	local left, queued = run.horde.groupLeft, #run.horde.queue
	run:spawnFailed(ev.category)
	T.assertEqual(run.horde.groupLeft, left + 1)
	T.assertEqual(#run.horde.queue, queued + 1)
	T.assertEqual(#run:update(0.05, 0, 0, 0), 0, 'pas de nouvel essai à chaque image')
	T.assertEqual(run:update(config.escape.spawnRetry, 0, 0, 0)[1].type, 'spawn')
end)

T.test('point d arrivée : loin et hors de vue, commun au groupe, repli sur petite carte', function()
	local run = started()
	run.points = { { x = 100, y = 0 }, { x = 700, y = 0 }, { x = 800, y = 0 } }
	local function sees(p) return p.x == 700 end
	for _ = 1, 20 do
		run.horde.spot = nil
		T.assertEqual(run:hordeSpot(0, 0, sees).x, 800)
	end
	T.assertEqual(run:hordeSpot(0, 0, sees), run.horde.spot)
	run.points, run.horde.spot = { { x = 100, y = 0 }, { x = 300, y = 0 } }, nil
	T.assertEqual(run:hordeSpot(0, 0), nil, 'trop près : refusé d abord')
	local spot
	for _ = 1, config.escape.spawnMisses + 1 do spot = spot or run:hordeSpot(0, 0) end
	T.assertEqual(spot.x, 300, 'puis le plus éloigné')
	run.points, run.horde.spot = {}, nil
	T.assertEqual(run:hordeSpot(0, 0), nil)
end)

T.test('recherche : espacée, puis au ralenti si le départ est clos', function()
	local run = escape.new(config.escape, config.waves, T.makeRng(1))
	local searches, warnings = 0, 0
	T.assertTrue(run:isActive())
	for _ = 1, 99 * 20 do
		if run:wantsExit(0.05) then
			searches = searches + 1
			if run:searchFailed(false) then warnings = warnings + 1 end
		end
	end
	T.assertEqual(searches, config.escape.searchMax + 6)
	T.assertEqual(warnings, 1, 'un seul message')
	T.assertEqual(run.phase, escape.PHASE.SEARCH)
	T.assertFalse(run:isActive(), 'sans sortie, la mort et la flèche restent celles du jeu')
	T.assertEqual(run:hudState(), nil)
	T.assertFalse(run:searchFailed(true))
	T.assertEqual(run.phase, escape.PHASE.UNAVAILABLE)
end)

-- ---------------------------------------------------------------------------
-- Affichage
-- ---------------------------------------------------------------------------

--- hud_overlay réel avec un faux moteur ; rend les textes et formes dessinés.
local function drawOverlay(model)
	local out = { prints = {}, shapes = {} }
	local now, font = 100, nil
	local g = { setBlendMode = function() end, setColor = function() end,
		getWidth = function() return 1920 end, getHeight = function() return 1080 end,
		getFont = function() return font end, setFont = function(f) font = f end,
		newImage = function() error('sans image') end, newQuad = function() end, draw = function() end,
		setLineWidth = function() end, getLineWidth = function() return 1 end }
	function g.print(text, x, y) out.prints[text] = { x = x, y = y } end
	for _, name in ipairs({ 'polygon', 'circle', 'rectangle' }) do
		g[name] = function(mode, a, b, c)
			out.shapes[name] = (out.shapes[name] or 0) + 1
			if name == 'rectangle' then out.bar = c end
		end
	end
	local layers = { list = {} }
	function layers:addLayer(l) self.list[#self.list + 1] = l end
	function layers:removeLayer() end
	local overlay = require('scripts/hud_overlay').new({
		love = { graphics = g, timer = { getTime = function() return now end } },
		layerRenderer = layers, game = { hudHidden = false },
		fonts = { get = function() return { getHeight = function() return 20 end,
			getWidth = function(_, s) return #s * 10 end } end },
		translate = function(_, default) return default end, print = function(m) out.log = m end,
	})
	overlay:configure()
	T.assertTrue(overlay:apply(), tostring(out.log))
	for _ = 1, 60 do
		now = now + 1 / 60
		overlay:tick(model, 1 / 60)
		out.prints, out.shapes = {}, {}
		for _, l in ipairs(layers.list) do l.draw(l) end
	end
	return out
end

T.test('HUD : compte à rebours et distance en haut au centre, aucune flèche dessinée', function()
	local run = started()
	run:update(0.5, 1800, 0, 0)
	local model = { kind = 'global', state = 'global', alive = 3, tanks = 0, crates = 0,
		combat = false, escape = run:hudState() }
	local out = drawOverlay(model)
	T.assertTrue(out.prints['HORDE ARRIVES IN'] ~= nil, tostring(out.log))
	local timer = out.prints['1:00']
	T.assertTrue(timer ~= nil and timer.y < 1080 * 0.2)
	T.assertNear(timer.x + 20, 960, 4)
	T.assertTrue(out.prints['EXIT 100 M'] ~= nil)
	T.assertEqual(out.shapes.polygon, nil, 'la flèche est celle du jeu')
	T.assertEqual(out.shapes.circle, nil)
	run:update(1, 5000, 0, 0)
	model.escape = run:hudState()
	out = drawOverlay(model)
	T.assertTrue(out.prints['HOLD YOUR POSITION'] ~= nil)
	T.assertNear(out.bar, 1920 * escape_hud.LAYOUT.barWidth / 2, 1, 'barre à moitié')
	run:update(200, 0, 0, 0)
	model.escape = run:hudState()
	out = drawOverlay(model)
	T.assertTrue(out.prints['THE HORDE IS HERE'] ~= nil)
	model.escape = nil
	out = drawOverlay(model)
	T.assertEqual(out.prints['THE HORDE IS HERE'], nil, 'sans Fuite, rien ne change')
end)

T.test('textes : mêmes clés ds_escape_* en français et en anglais, toutes définies', function()
	local texts = {}
	_G.translation = { addBulk = function(lang, bulk) texts[lang] = bulk end }
	dofile('../../files/localization/fr.lua')
	dofile('../../files/localization/en.lua')
	_G.translation = nil
	local count = 0
	for key, value in pairs(texts.fr) do
		if key:find('^ds_escape_') or key:find('^ds_mutator_escape_') then
			count = count + 1
			T.assertTrue(texts.en[key] ~= nil, key)
			T.assertEqual(select(2, value:gsub('%%[sd]', '')), select(2, texts.en[key]:gsub('%%[sd]', '')), key)
		end
	end
	T.assertEqual(count, 29)
	for _, name in ipairs({ 'controller', 'hud', 'escape_hud', 'escape_steps' }) do
		local source = io.open('../../files/scripts/' .. name .. '.lua'):read('*a')
		for key in source:gmatch("'(ds_escape_[%w_]+)'") do
			T.assertTrue(texts.fr[key] ~= nil, name .. ' : ' .. key)
		end
	end
end)

-- ---------------------------------------------------------------------------
-- Câblage du contrôleur
-- ---------------------------------------------------------------------------

local controller = require('scripts/controller')
local hud = require('scripts/hud')
local audio_director = require('scripts/audio_director')

local function wired()
	local f = { messages = {}, spawns = {}, sounds = {}, forbidden = 0, halts = {}, loads = 0,
		px = 72, py = 72, global = 0 }
	_G.print = function() end
	local function forbidden() f.forbidden = f.forbidden + 1 end
	_G.game = {
		worldObject = makeWorld(open(120, 60)),
		getPath = function(gx, gy, gx2, gy2) return { gy * 121 + gx, gy2 * 121 + gx2 } end,
		loadMap = function(id, restarting) f.loads = f.loads + 1 f.loaded = id end,
		finishLevel = forbidden, savePlayerPersistentData = forbidden,
		createPopup = function(_, title, text, _, _, _, last)
			local p = { buttons = {}, title = title, text = text }
			for _, name in ipairs({ 'setAnimated', 'setAlphaTarget', 'bringUp', 'center' }) do
				p[name] = function() end
			end
			function p:addButton(_, label, callback) self.buttons[#self.buttons + 1] = { label, callback } end
			-- gui : kill() appelle onKill (engine/gui).
			function p:kill() if not self.dead then self.dead = true if self.onKill then self:onKill() end end end
			f.popup = p
			return p
		end,
	}
	_G.frameController = { push = function(_, p) f.pushed = p end }
	_G.cutscene = { state = { getCutscene = function() return f.scene end },
		hasPlayedCutsceneID = function(_, id) return f.played and f.played[id] end }
	f.arrow = {}
	controller.exitArrow = { sync = function(_, active, exit)
		f.arrow = { active = active, x = exit and exit.x, y = exit and exit.y }
	end }
	_G.mainMenu = { setIngameMenuCreated = function(token, state)
		T.assertTrue(token ~= _G.mainMenu, 'le vrai menu pause garde son état')
		f.halts[#f.halts + 1] = state
	end }
	_G.getPlayerActor = function() return { id = 'player' } end
	_G._T = function(_, default) return default end
	hud.message = function(text) f.messages[#f.messages + 1] = text end
	audio_director.play = function(name) f.sounds[#f.sounds + 1] = name end
	controller.mode, controller.director = 'global', nil
	controller.zombies, controller.playerDead, controller.restartPending = {}, false, false
	controller.escape, controller.escapePopup, controller.escapeHeld = nil, nil, nil
	controller.currentMapID = 'map42'
	controller.rng = T.makeRng(11)
	controller.givePlayerLoadout = function() f.loadout = true end
	controller.equipPlayerLoadout = function() end
	controller.getPlayerPos = function() return f.px, f.py end
	controller.isPlayerDead = function() return f.dead == true end
	controller.playerSeesPoint = function() return false end
	controller.spawnZombieAt = function(self, category, x, y, opts)
		if f.refuse then return nil end
		f.spawns[#f.spawns + 1] = { category = category, x = x, y = y, opts = opts }
		local entry = { category = category }
		self.zombies[#self.zombies + 1] = entry
		return entry
	end
	controller.isDormantZombie = function() return false end
	function f.step(seconds)
		for _ = 1, math.floor(seconds * 20 + 0.5) do
			if controller.escape then controller:updateEscape(0.05) end
		end
	end
	return f
end

T.test('partie : sortie annoncée, horde lancée loin, aucun niveau validé', function()
	local f = wired()
	T.assertTrue(controller:startEscape('map42'))
	T.assertTrue(f.loadout)
	T.assertEqual(controller:hudModel().escape, nil, 'rien à l écran avant la sortie')
	f.step(1.2)
	local run = controller.escape
	T.assertEqual(run.phase, escape.PHASE.COUNTDOWN)
	T.assertTrue(f.messages[1]:find(escape.formatTime(run.total), 1, true) ~= nil)
	T.assertTrue(controller:hudModel().escape ~= nil)
	f.step(run.total - 1)
	T.assertEqual(#f.spawns, 0, 'aucune apparition pendant le compte à rebours')
	f.step(30)
	T.assertTrue(#f.spawns >= 6, 'horde : ' .. #f.spawns)
	for _, s in ipairs(f.spawns) do
		T.assertTrue(math.sqrt((s.x - f.px) ^ 2 + (s.y - f.py) ^ 2) >= config.escape.spawnMin)
		T.assertFalse(s.opts.dormant == true, 'la horde connaît la position du joueur')
		T.assertTrue(s.opts.wave >= config.escape.hordeWave)
	end
	f.step(300)
	T.assertTrue(#controller.zombies <= run:aliveCap()
		and #controller.zombies > run:aliveCap() - config.waves.groupMin, 'plafond de vivants')
	controller:notifyZombieKilled({ category = 'normal' })
	f.px, f.py = run.exit.x, run.exit.y
	f.step(2.2)
	T.assertEqual(run.phase, escape.PHASE.ESCAPED)
	T.assertEqual(f.pushed, f.popup)
	T.assertEqual(f.popup.title, 'BREAKTHROUGH')
	T.assertTrue(f.popup.text:find('Zombies killed : 1', 1, true) ~= nil)
	T.assertEqual(f.halts[1], true, 'jeu figé derrière l écran')
	T.assertEqual(f.forbidden, 0, 'ni fin de niveau, ni sauvegarde')
end)

local function reachExit(f)
	controller:startEscape('map42')
	f.step(1.2)
	f.px, f.py = controller.escape.exit.x, controller.escape.exit.y
	f.step(2.2)
end

T.test('délai idéal : trajet, zombies vivants en chemin, batterie et difficulté du jeu', function()
	wired()
	local function zombie(category, x, y, dead)
		return { category = category, actor = {
			isDead = function() return dead == true end, getCenter = function() return x, y end } }
	end
	local exit = { x = 2700, y = 0, length = 2700, climbs = 0, points = { { 0, 0 }, { 2700, 0 } } }
	escape_time.skill = 1
	_G.game.difficulty = { id = 'easy' } -- « Normal » dans les menus
	local base, parts = controller:idealEscapeTime(exit)
	T.assertEqual(base, (escape_time.compute(config.escape.time, { length = 2700, difficulty = 'normal' })))
	T.assertEqual(parts.zombies, 0)
	controller.zombies = { zombie('normal', 500, 40), zombie('tank', 900, 0), zombie('tank', 900, 0, true),
		zombie('normal', 500, 900), { category = 'normal' } }
	local more, detail = controller:idealEscapeTime(exit)
	T.assertNear(detail.zombies, 4, 1e-6, 'ni les morts, ni les éloignés, ni une entrée sans acteur')
	T.assertTrue(more > base)
	_G.game.difficulty.id = 'easy_real'
	local easy = controller:idealEscapeTime(exit)
	_G.game.difficulty.id = 'normal' -- « Difficile » dans les menus
	T.assertTrue(easy > more and controller:idealEscapeTime(exit) < more)
	_G.game.difficulty.id = 'inconnue'
	T.assertEqual((controller:idealEscapeTime(exit)), more)
	local features, battery = controller.features, controller.battery
	controller.features = { night = true }
	controller.battery = { level = 1 }
	local full = controller:idealEscapeTime(exit)
	controller.battery.level = 0.1
	local low = controller:idealEscapeTime(exit)
	controller.features, controller.battery = features, battery
	T.assertTrue(low > full and full > more, 'batterie presque vide : plus de temps')
	_G.game.difficulty = nil
end)

T.test('délai idéal : suit le rythme du joueur d une partie à l autre', function()
	local f = wired()
	escape_time.skill = 1
	reachExit(f) -- arrivé en quelques secondes
	local fast = escape_time.skill
	T.assertTrue(fast < 1, 'plus rapide que prévu')
	controller:endEscape()
	f = wired()
	controller:startEscape('map42')
	f.step(20)
	f.dead = true
	f.step(1)
	T.assertTrue(escape_time.skill > fast, 'mort en chemin : plus de temps ensuite')
	escape_time.skill = 1
	controller:endEscape()
	controller:learnEscapePace(10) -- sans partie : sans effet
	T.assertEqual(escape_time.skill, 1)
end)

T.test('écran de réussite : rester relâche le jeu une seule fois', function()
	local f = wired()
	reachExit(f)
	local popup = f.popup
	T.assertEqual(popup.buttons[2][1], 'Stay on the map')
	popup.buttons[2][2]()
	T.assertEqual(table.concat({ tostring(f.halts[1]), tostring(f.halts[2]) }, ','), 'true,false')
	popup:onKill()
	T.assertEqual(#f.halts, 2)
	local spawns = #f.spawns
	f.step(200)
	T.assertEqual(#f.spawns, spawns, 'plus de horde après la réussite')
	f.dead = true
	f.step(1)
	T.assertFalse(controller.playerDead, 'la mort redevient celle du jeu')
	T.assertEqual(f.forbidden, 0)
end)

T.test('écran de réussite : rejouer recharge la carte, un refus garde l écran', function()
	local f = wired()
	reachExit(f)
	_G.game.loadMap = function() error('refus') end
	f.popup.buttons[1][2]()
	T.assertFalse(f.popup.dead == true)
	T.assertEqual(#f.halts, 1, 'toujours figé')
	_G.game.loadMap = function(id) f.loaded = id end
	f.popup.buttons[1][2]()
	T.assertEqual(f.loaded, 'map42')
	T.assertTrue(f.popup.dead)
	T.assertFalse(controller.escapeHeld, 'le rechargement a déjà effacé les pauses')
	T.assertEqual(f.forbidden, 0)
end)

T.test('écran impossible : le jeu ne reste pas figé', function()
	local f = wired()
	_G.game.createPopup = nil
	reachExit(f)
	T.assertEqual(f.halts[#f.halts], false)
	T.assertEqual(f.messages[#f.messages], 'BREAKTHROUGH')
end)

T.test('mort : écran avec temps, tués et distance ; recommencer repart de zéro', function()
	local f = wired()
	local shown
	local original = hud.gameOver
	hud.gameOver = function(stats, restart) shown = { stats = stats, restart = restart } end
	controller:startEscape('map42')
	f.step(20)
	f.dead = true
	f.step(1)
	hud.gameOver = original
	T.assertTrue(controller.playerDead)
	T.assertEqual(controller.escape.phase, escape.PHASE.DEAD)
	local text = hud.statsText(shown.stats)
	T.assertTrue(text:find('Time : 0:18', 1, true) ~= nil or text:find('Time : 0:19', 1, true) ~= nil, text)
	T.assertTrue(text:find('Distance to the exit : %d+ m') ~= nil, text)
	T.assertTrue(shown.restart())
	T.assertEqual(f.loads, 1)
	local old = controller.escape
	controller:endEscape()
	T.assertEqual(controller.escape, nil)
	controller.playerDead, f.dead = false, false
	controller:startEscape('map42')
	T.assertTrue(controller.escape ~= old)
	T.assertEqual(controller.escape.kills, 0)
	T.assertEqual(controller.escape.phase, escape.PHASE.SEARCH)
end)

T.test('départ clos : message, mort du jeu, puis sortie dès qu une porte s ouvre', function()
	local f = wired()
	local rows = open(120, 60)
	for y = 1, 60 do rows[y] = rows[y]:sub(1, 10) .. (y == 5 and '+' or '#') .. rows[y]:sub(12) end
	rows[10] = string.rep('#', 120)
	_G.game.worldObject = makeWorld(rows)
	local gate = door(_G.game.worldObject, 11, 5, { class = 'door_elevator' })
	_G.game.worldObject.objects = { gate }
	controller:startEscape('map42')
	f.step(12)
	T.assertEqual(#f.messages, 1)
	T.assertEqual(f.messages[1], 'No exit can be reached from here yet')
	f.dead = true
	f.step(1)
	T.assertFalse(controller.playerDead)
	f.dead = false
	_G.game.worldObject.objects = {}
	f.step(20)
	T.assertEqual(controller.escape.phase, escape.PHASE.COUNTDOWN)
	_G.game.worldObject.objects = { { class = 'hideout_door' } }
	controller:startEscape('map42')
	f.step(3)
	T.assertEqual(controller.escape.phase, escape.PHASE.UNAVAILABLE)
	T.assertEqual(#f.messages, 2, 'repaire : silencieux')
end)

T.test('cinématique : tout est figé, y compris la recherche', function()
	local f = wired()
	f.scene = {}
	controller:startEscape('map42')
	f.step(10)
	T.assertEqual(controller.escape.phase, escape.PHASE.SEARCH)
	f.scene = nil
	f.step(1.2)
	local timer = controller.escape.timer
	f.scene = {}
	f.step(10)
	T.assertEqual(controller.escape.timer, timer)
end)

T.test('changement de map pendant l écran : tout est refermé', function()
	local f = wired()
	reachExit(f)
	controller:endEscape()
	T.assertTrue(f.popup.dead)
	T.assertEqual(controller.escapePopup, nil)
	T.assertEqual(f.halts[#f.halts], false)
	local count = #f.halts
	controller:endEscape()
	T.assertEqual(#f.halts, count, 'aucun appel en trop')
	local source = io.open('../../files/scripts/controller.lua'):read('*a')
	T.assertTrue(source:match('function controller:teardownMode%(%).-\nend'):find('self:endEscape()', 1, true) ~= nil)
end)

T.test('jamais avec les vagues, ni sans le mode global', function()
	wired()
	controller.director = {}
	T.assertFalse(controller:startEscape('map42'))
	controller.director, controller.mode = nil, nil
	T.assertFalse(controller:startEscape('map42'))
	T.assertEqual(controller.escape, nil)
end)

T.test('flèche : vers la sortie pendant le mode, rendue au jeu dès qu il s arrête', function()
	local f = wired()
	controller:startEscape('map42')
	f.step(0.1)
	T.assertTrue(f.arrow.active, 'celles du jeu sont masquées dès la recherche')
	T.assertEqual(f.arrow.x, nil)
	f.step(1.2)
	local exit = controller.escape.exit
	T.assertEqual(f.arrow.x, exit.x)
	T.assertEqual(f.arrow.y, exit.y)
	f.scene = {}
	f.step(1)
	T.assertTrue(f.arrow.active, 'une cinématique ne la rend pas au jeu')
	f.scene = nil
	f.px, f.py = exit.x, exit.y
	f.step(2.2)
	T.assertFalse(f.arrow.active, 'réussite')
	f = wired()
	controller:startEscape('map42')
	f.step(2)
	f.dead = true
	f.step(0.1)
	T.assertFalse(f.arrow.active, 'mort')
	f = wired()
	controller:startEscape('map42')
	f.step(2)
	controller:endEscape()
	T.assertFalse(f.arrow.active, 'carte quittée, case décochée ou panne')
end)

T.test('deux parties sur la même carte : la sortie change', function()
	local exits = {}
	for game = 1, 3 do
		local f = wired()
		controller.rng = T.makeRng(11) -- même tirage : seule la mémoire les sépare
		controller.currentMapID = 'rejouee'
		controller:startEscape('rejouee')
		f.step(1.2)
		exits[game] = controller.escape.exit
		for i = 1, game - 1 do
			local d = math.sqrt((exits[i].x - exits[game].x) ^ 2 + (exits[i].y - exits[game].y) ^ 2)
			T.assertTrue(d >= config.escape.exitGap / 2, d)
		end
	end
end)

T.test('plafond : les ennemis placés sur la carte n empêchent pas la horde', function()
	local f = wired()
	for _ = 1, 78 do
		controller.zombies[#controller.zombies + 1] = { converted = true, actor = { isDead = function() return false end } }
	end
	controller:startEscape('map42')
	f.step(1.2)
	local run = controller.escape
	f.step(run.total + 400)
	T.assertTrue(#f.spawns <= run:aliveCap())
	T.assertTrue(#f.spawns > run:aliveCap() - config.waves.groupMin, 'horde : ' .. #f.spawns)
end)

--- ANTIDOTE : vraie grille de la carte (antidote_data.lua), décor ouvert, départ dans la cabane.
local function onAntidote()
	local f = wired()
	controller.currentMapID = 'antidote'
	_G.game.worldObject = makeWorld(open(220, 190))
	f.px, f.py, f.played = 260, 2516, {}
	T.assertTrue(controller:startEscape('antidote'))
	return f
end

T.test('ANTIDOTE : la recherche attend l introduction, puis sa fin', function()
	local f = onAntidote()
	T.assertEqual(f.loadout, nil, 'équipement réglé par needsLoadout, pas par Fuite')
	f.step(5)
	T.assertEqual(controller.escape.searches, 0)
	T.assertTrue(f.arrow.active, 'la flèche de l histoire se tait déjà')
	f.played.ds_intro, f.scene = true, {}
	f.step(30)
	T.assertEqual(controller.escape.searches, 0)
	f.scene = nil
	f.step(1.2)
	local run = controller.escape
	T.assertEqual(run.phase, escape.PHASE.COUNTDOWN)
	T.assertNear(run.timer, run.total, 0.3, 'le compte à rebours part après la scène')
	f.scene = {}
	local timer = run.timer
	f.step(20)
	T.assertEqual(run.timer, timer, 'une scène de l histoire le fige')
	T.assertEqual(f.arrow.x, run.exit.x)
end)

T.test('ANTIDOTE : sauvegarde reprise, nouvelle sortie sans attendre ; introduction absente, attente bornée', function()
	local f = onAntidote()
	f.played.ds_intro = true
	f.step(1.2)
	T.assertEqual(controller.escape.phase, escape.PHASE.COUNTDOWN)
	T.assertEqual(f.loadout, nil)
	f = onAntidote()
	f.step(config.escape.sceneWait - 0.5)
	T.assertEqual(controller.escape.searches, 0)
	f.step(2)
	T.assertEqual(controller.escape.phase, escape.PHASE.COUNTDOWN)
end)

T.test('erreur dans Fuite : le mode s arrête, les zombies continuent', function()
	local f = wired()
	controller:startEscape('map42')
	controller.escape.update = function() error('casse') end
	local names = { 'updateGlobal', 'updateLighting', 'updateDarkness' }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = controller[name] end
	controller.updateGlobal = function() f.global = f.global + 1 end
	for _ = 1, 40 do
		local source = controller.escape
		pcall(controller.update, controller, 0.05)
		if source and not controller.escape then break end
	end
	T.assertEqual(controller.escape, nil)
	T.assertTrue(f.global > 0)
	for _, name in ipairs(names) do controller[name] = saved[name] end
end)

T.test('le mode n appelle aucune fonction de fin de niveau ou de sauvegarde', function()
	local text = ''
	for _, name in ipairs({ 'escape', 'escape_hud', 'exit_arrow' }) do
		text = text .. io.open('../../files/scripts/' .. name .. '.lua'):read('*a')
	end
	local source = io.open('../../files/scripts/controller.lua'):read('*a')
	local section = source:match('%-%- MODE FUITE.-\nfunction controller:giveBlade')
	T.assertTrue(section ~= nil and #section > 2000)
	text = (text .. section):gsub('%-%-[^\n]*', '')
	for _, name in ipairs({ 'finishLevel', 'finish_level', 'savePlayerPersistentData', 'level_change',
		'changeLevel', 'trigger%(', 'saveGame' }) do
		T.assertEqual(text:find(name), nil, name)
	end
end)

T.test('Percée : poches pendant le compte à rebours, puis la horde par derrière', function()
	local f = wired()
	local breakthrough = require('scripts/breakthrough')
	local downed = config.downed.enabled
	config.escape.route.enabled, config.downed.enabled = true, false
	controller.spawnZombieAt = function(self, category, x, y, opts)
		local entry = { category = category, dormant = opts.dormant, x = x, y = y, actor = {
			isDead = function() return false end, getCenter = function() return x, y end,
			setCanUsePath = function() end } }
		f.spawns[#f.spawns + 1] = { x = x, y = y, opts = opts }
		self.zombies[#self.zombies + 1] = entry
		return entry
	end
	local attend, wake, dormant = controller.attendZombie, controller.wakeZombie, controller.isDormantZombie
	controller.attendZombie = function(_, z) z.senses = true return true end
	controller.wakeZombie = function(_, z) z.dormant, z.senses = false, nil return true end
	controller.isDormantZombie = function(_, z) return z.dormant == true or z.senses == true end
	local ok, err = pcall(function()
		controller:startEscape('map42')
		f.step(1.2)
		local run = controller.escape
		T.assertTrue(run.breach ~= nil and getmetatable(run.breach) == breakthrough)
		T.assertTrue(run.timeParts.zombies > 0, 'les poches prévues sont comptées')
		f.step(3)
		local pockets = #f.spawns
		T.assertTrue(pockets > 0, 'poches posées')
		f.px, f.py = run.breach.path[1].x, run.breach.path[1].y
		f.step(run.total)
		T.assertEqual(run.phase, escape.PHASE.HORDE)
		local before = #f.spawns
		f.step(20)
		T.assertTrue(#f.spawns > before, 'la horde arrive malgré les dormeurs')
		T.assertTrue(#controller.zombies <= config.waves.maxAliveCap, #controller.zombies)
		T.assertEqual(f.forbidden, 0)
	end)
	controller.attendZombie, controller.wakeZombie, controller.isDormantZombie = attend, wake, dormant
	config.escape.route.enabled, config.downed.enabled = false, downed
	controller:endEscape()
	T.assertTrue(ok, err)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
