-- Flèche de guidage : chemin à pied, étapes, adoption du repère du jeu, retrait.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local guide = require('scripts/guide')

-- Deux pièces de 12 x 12 cellules séparées par un mur ; une porte à carte en y = 9..10.
local function plan()
	local rows = {}
	for y = 0, 11 do
		local bits = {}
		for x = 0, 11 do
			local wall = y == 0 or y == 11 or x == 0 or x == 11 or (x == 6 and y ~= 9 and y ~= 10)
			bits[#bits + 1] = wall and 0 or 1
		end
		local row = ''
		for i = 1, 12, 4 do row = row .. ('%x'):format(bits[i] * 8 + bits[i + 1] * 4 + bits[i + 2] * 2 + bits[i + 3]) end
		rows[y + 1] = row
	end
	return { w = 12, h = 12, cell = 8, rows = rows, doors = { { 'clef', 6, 9, 6, 10 } },
		stages = { { key = 'clef', x = 20, y = 76, cx = 2, cy = 9 }, { scene = 'fin', x = 76, y = 20, cx = 9, cy = 2 } } }
end

local function game()
	local g = { keys = {}, scenes = {}, x = 20, y = 20, alive = true, logs = {} }
	local handler = { x = 500, y = 500, time = -1, update = function() return true end }
	g.handler = handler
	g.indicator = { movePositions = { [0] = 0 }, addPosition = function(self, x, y)
		local new = { x = x, y = y, update = function() return true end }
		self.movePositions[#self.movePositions + 1] = new
		g.handler = new
		return new
	end, removePosition = function(self, old)
		for i, v in ipairs(self.movePositions) do if v == old then table.remove(self.movePositions, i) break end end
	end }
	g.service = { states = {}, addState = function(self, s) self.states[#self.states + 1] = s end,
		removeState = function(self, s) for i, v in ipairs(self.states) do if v == s then table.remove(self.states, i) break end end end }
	g.env = { states = g.service, data = plan(), log = function(m) g.logs[#g.logs + 1] = m end,
		player = function() return { getCenter = function() return g.x, g.y end, hasKey = function(_, k) return g.keys[k] end } end,
		scenes = { hasPlayedCutsceneID = function(_, id) return g.scenes[id] end },
		active = function() return g.alive end }
	function g:intro() -- ce que fait l'action mark_position du jeu
		self.indicator.movePositions[1] = handler
		self.service:addState(self.indicator)
	end
	function g:tick(state, n) for _ = 1, n or 30 do state:update(1 / 30) end end
	return g
end

T.test('le champ de distances contourne les murs et respecte les portes à carte', function()
	local g = guide.new(plan())
	local shut = g:field(9, 2, {})
	T.assertFalse(shut[2 * 12 + 2], 'porte fermée : l\'autre pièce est hors d\'atteinte')
	local open = g:field(9, 2, { clef = true })
	T.assertTrue(open[2 * 12 + 2] > 5 * 14, 'le détour par la porte compte')
end)

T.test('tout droit si la voie est libre, sinon vers la porte : jamais à travers le mur', function()
	local g = guide.new(plan())
	local dist = g:field(9, 2, { clef = true })
	local shut = g:closed({ clef = true })
	local path, stair = g:trace(dist, 2 * 12 + 2)
	T.assertFalse(stair)
	local px, py = g:center(2 * 12 + 2)
	local k = g:aim(path, shut, px, py)
	local x, y = g:center(path[k])
	T.assertTrue(k < #path, 'le but est derrière le mur')
	T.assertTrue(g:sight(shut, px, py, x, y, 0))
	T.assertFalse(g:sight(shut, px, py, g:center(2 * 12 + 9)), 'la droite jusqu\'au but traverse le mur')
	T.assertTrue(y > 56, 'vers la porte, en bas')
	local near = g:trace(dist, 3 * 12 + 9)
	T.assertEqual(g:aim(near, shut, g:center(3 * 12 + 9)), #near, 'voie libre : le but lui-même')
end)

T.test('le calcul étalé sur plusieurs images donne le même champ, table reprise comprise', function()
	local g = guide.new(plan())
	local whole, used = g:field(9, 2, { clef = true }), g:field(2, 9, { clef = true })
	local job, images = g:flood(9, 2, { clef = true }, used), 1
	T.assertTrue(job.dist == used, 'la table est reprise, rien ne grandit en pleine partie')
	while not g:spread(job, 5) do images = images + 1 end
	T.assertTrue(images > 5, 'le calcul s\'étale (' .. images .. ' images)')
	for i = 0, 12 * 12 - 1 do T.assertEqual(job.dist[i], whole[i]) end
end)

T.test('la flèche sert dès que le calcul a dépassé le joueur, et vise alors juste', function()
	local before, g = guide.CELLS, game()
	guide.CELLS = 1
	g.keys.clef = true; g:intro(); g.x, g.y = 76, 60 -- étape 2 : le but est dans la pièce du joueur
	local state, images = guide.start(g.env), 0
	repeat g:tick(state, 1); images = images + 1 until g.handler.x < 400 or images > 300
	T.assertTrue(images > 1 and images < 100, 'ni tout de suite, ni après la carte entière : ' .. images)
	g:tick(state, 200)
	T.assertTrue(math.abs(g.handler.x - 76) < 4 and math.abs(g.handler.y - 20) < 8, 'vers le but de la pièce')
	guide.CELLS = before
end)

--- Deux étages séparés, un escalier de (3, 9) vers (9, 9), et un autre pour revenir.
local function floors()
	local data = plan()
	for _, y in ipairs({ 9, 10 }) do data.rows[y + 1] = '7de' end -- mur plein entre les deux pièces
	data.doors, data.links = {}, { { 3, 9, 9, 9 }, { 8, 2, 2, 2 } }
	return data
end

T.test('escaliers : la flèche y mène, puis vise le point de l\'autre côté', function()
	local g = game()
	g.env.data = floors()
	g.env.data.stages[1] = { scene = 'fin', x = 76, y = 44, cx = 9, cy = 5 }
	local seen
	g.env.show = function(v) seen = v end
	local snap = guide.SNAP
	guide.SNAP = 40
	g:intro(); g.x, g.y = 20, 20
	local state = guide.start(g.env); g:tick(state, 60)
	T.assertTrue(g.handler.x < 48 and g.handler.y > 60, 'vers l\'escalier : ' .. g.handler.x .. ', ' .. g.handler.y)
	T.assertEqual(seen.via, 'stairs'); T.assertEqual(seen.id, 'fin')
	g.x, g.y = 76, 76; g:tick(state, 12)
	T.assertEqual(g.handler.x, 76); T.assertEqual(g.handler.y, 44)
	T.assertEqual(seen.via, nil)
	guide.SNAP = snap
end)

T.test('étapes : cartes, scènes, scène plus loin qui dispense d\'une étape', function()
	local stages = { { key = 'a' }, { scene = 'armurerie', skip = 'portail' }, { scene = 's' } }
	local seen = {}
	local function played(id) return seen[id] end
	T.assertEqual(guide.stageIndex(stages, {}, played), 1)
	T.assertEqual(guide.stageIndex(stages, { a = true }, played), 2)
	T.assertEqual(guide.stageIndex(stages, { a = true, portail = true }, played), 2, 'skip nomme une scène, pas une carte')
	seen.portail = 1 -- remonté par l'escalier : l'armurerie n'est plus sur le chemin
	T.assertEqual(guide.stageIndex(stages, { a = true }, played), 3)
	T.assertEqual(guide.stageIndex(stages, {}, played), 1, 'skip ne dispense que de sa propre étape')
	seen.s = 1
	T.assertEqual(guide.stageIndex(stages, { a = true }, played), 4)
end)

T.test('carte du monte-charge oubliée : la flèche y ramène, seul chemin vers les égouts', function()
	local stages = require('scripts/antidote_data').guide.stages
	local keys = { acces = true, quartiers = true, technique = true, labo = true }
	local seen = { ds_antidote = 1 }
	T.assertEqual(stages[guide.stageIndex(stages, keys, function(id) return seen[id] end)].key, 'evacuation')
end)

T.test('adopte le repère posé par l\'introduction, sans en créer un second', function()
	local g = game()
	local state = guide.start(g.env)
	g:tick(state)
	T.assertEqual(#g.indicator.movePositions, 0, 'rien avant la fin de l\'introduction')
	g:intro(); g:tick(state, 60)
	T.assertEqual(#g.indicator.movePositions, 1)
	T.assertFalse(g.handler:getShowMarker(), 'pas de cercle barré au sol')
	T.assertTrue(math.abs(g.handler.x - 20) < 2 and math.abs(g.handler.y - 76) < 2, 'vise la carte')
	T.assertTrue(g.handler:update(1), 'le jeu ne la retire plus en approchant')
	g.x, g.y = 76, 60; g.keys.clef = true; g:tick(state, 60)
	T.assertTrue(math.abs(g.handler.x - 76) < 2 and math.abs(g.handler.y - 20) < 2, 'droit sur le point suivant : ' .. g.handler.x .. ', ' .. g.handler.y)
end)

T.test('progression : scènes, cartes, escaliers, sans retour après un chargement', function()
	local story = require('scripts/antidote_data')
	local points = guide.points(story)
	local floors = require('scripts/floors')
	local seen, keys = {}, {}
	local function played(id) return seen[id] end
	local function nextAt(x, y)
		local saved, here = guide.progress(points, keys, played, x, y, floors.of)
		return (points[math.max(saved, here) + 1] or {}).id
	end
	T.assertEqual(nextAt(1400, 7000), 'carambolage', 'jamais l\'antidote au départ')
	T.assertEqual(nextAt(1676, 6964), 'carambolage', 'près de la sortie des égouts, à l\'aller')
	seen.ds_barrage = 1 -- les précédents sont dépassés
	T.assertEqual(nextAt(6856, 5300), 'pont')
	seen.ds_perimetre, seen.ds_bunker, keys.acces = 1, 1, true
	T.assertEqual(nextAt(1560, 1608), 'quartiers')
	keys.quartiers = true
	T.assertEqual(nextAt(700, 1400), 'etage1')
	T.assertEqual(nextAt(1000, 3400), 'technique', 'au niveau -1')
	keys.technique, keys.labo = true, true
	T.assertEqual(nextAt(1000, 5200), 'etage3')
	T.assertEqual(nextAt(7300, 1500), 'antidote')
	seen.ds_antidote, keys.evacuation = 1, true
	T.assertEqual(nextAt(6940, 1085), 'monte')
	T.assertEqual(nextAt(1784, 2088), 'securite')
	seen.ds_securite = 1
	T.assertEqual(nextAt(1880, 2000), 'egouts')
	seen.ds_retour = 1
	T.assertEqual(nextAt(1888, 7104), 'steve')
	seen.ds_soin = 1
	T.assertEqual(nextAt(801, 6786), nil)
end)

T.test('données générées : d\'un point au suivant, la flèche vise toujours ce qu\'on voit', function()
	local story = require('scripts/antidote_data')
	local g, points = guide.new(story.guide), guide.points(story)
	local keys = { acces = true, quartiers = true, technique = true, labo = true, evacuation = true }
	local shut = g:closed(keys)
	local x, y = 87.5 * 16, 440.5 * 16
	for _, point in ipairs(points) do
		local dist = g:field(point.cx, point.cy, keys)
		local start = g:cellAt(dist, x, y)
		T.assertTrue(start ~= nil, point.id .. ' : pas de chemin')
		local path = g:trace(dist, start)
		for i = 1, #path - 1, 25 do
			local rest = {}
			for n = i, #path do rest[#rest + 1] = path[n] end
			local px, py = g:center(path[i])
			local tx, ty = g:center(rest[g:aim(rest, shut, px, py)])
			T.assertTrue((tx - px) ^ 2 + (ty - py) ^ 2 <= 2 * (guide.REACH + 16) ^ 2, point.id .. ' : visé trop loin')
			T.assertTrue(g:sight(shut, px, py, tx, ty, 0), point.id .. ' : mur entre le joueur et le point visé')
		end
		x, y = point.x, point.y
		if point.link then x, y = point.link.x, point.link.y end
	end
end)

T.test('se retire à la fin de l\'histoire et en changeant de carte', function()
	local g = game(); g:intro()
	local state = guide.start(g.env); g:tick(state)
	g.keys.clef, g.scenes.fin = true, 1; g:tick(state)
	T.assertFalse(g.handler:update(1), 'le jeu retire la flèche')
	T.assertEqual(#g.service.states, 1, 'plus que le gestionnaire du jeu')
	local h = game(); h:intro(); local other = guide.start(h.env); h:tick(other); h.alive = false; h:tick(other, 1)
	T.assertEqual(#h.service.states, 1)
end)

T.test('relancer après un chargement remplace l\'ancien guide', function()
	local g = game(); g:intro()
	guide.start(g.env); local second = guide.start(g.env); g:tick(second)
	T.assertEqual(#g.service.states, 2, 'le jeu + un seul guide'); T.assertEqual(#g.indicator.movePositions, 1)
end)

T.test('une panne retire la flèche sans remonter jusqu\'au jeu', function()
	local g = game(); g:intro()
	g.env.player = function() error('casse') end
	local state = guide.start(g.env); g:tick(state, 2)
	T.assertEqual(#g.service.states, 1); T.assertTrue(g.logs[1]:find('casse') ~= nil)
	T.assertEqual(guide.start({ data = plan() }), nil, 'service absent : pas de flèche')
end)

T.test('données générées : du départ, chaque étape a un chemin avec les cartes en main', function()
	local data = require('scripts/antidote_data').guide
	local g, keys = guide.new(data), {}
	-- quatre étages (BUNKER.md) : une carte de plus (quartiers) ; la carte du monte-charge
	-- après l'antidote ; puis le centre de sécurité et les égouts vers Steve
	local order = {}
	for i, stage in ipairs(data.stages) do order[i] = stage.key or stage.scene end
	T.assertEqual(table.concat(order, ' '), 'acces quartiers technique labo ds_antidote evacuation ds_securite ds_soin')
	local px, py = 87.5 * 16, 440.5 * 16 -- player_spawn, dans le centre commercial
	for i, stage in ipairs(data.stages) do
		local dist = g:field(stage.cx, stage.cy, keys)
		T.assertTrue(g:cellAt(dist, px, py) ~= nil, 'étape ' .. i .. ' : pas de chemin')
		px, py = stage.x, stage.y
		if stage.key then keys[stage.key] = true end
	end
end)

T.test('données générées : jamais plus de travail par image que prévu', function()
	local data = require('scripts/antidote_data').guide
	local g, most, images = guide.new(data), 0, 0
	local stage = data.stages[1]
	local job, done = g:flood(stage.cx, stage.cy, { acces = true, technique = true, labo = true, evacuation = true }), false
	while not done do
		local seen = 0
		for level, list in pairs(job.queue) do if level < job.level + 11 then seen = math.max(seen, #list) end end
		most, images = math.max(most, seen), images + 1
		done = g:spread(job, guide.CELLS)
	end
	T.assertTrue(most < guide.CELLS, 'une file de même distance tient dans le budget : ' .. most)
	T.assertTrue(images < 60 * 3, 'route connue en moins de 3 s : ' .. images .. ' images')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
