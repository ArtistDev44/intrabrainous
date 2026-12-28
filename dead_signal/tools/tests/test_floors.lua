-- Étages du bunker d'ANTIDOTE : passage, noir, son, titre, poursuivants, pannes.
-- setPos, caméra, sauvegarde et infectés face au vrai code du jeu : test_real_floors.lua.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local floors = require('scripts/floors')
local horde_ai = require('scripts/horde_ai')
local hud_overlay = require('scripts/hud_overlay')
local data = require('scripts/antidote_data')

local env
-- Deux étages éloignés : descendre par (100..127, 50..130), arriver en 5000,90 ; remonter par (5060..5087), arriver en 180,90.
local function newRun(options)
	options = options or {}
	data.floors = {
		levels = { { x0 = 0, y0 = 0, x1 = 1000, y1 = 1000 }, { x0 = 4800, y0 = 0, x1 = 5800, y1 = 1000 } },
		links = {
			{ name = 'descend', x0 = 100, y0 = 50, x1 = 127, y1 = 130, x = 5000, y = 90, to = 2, key = 'ds_etage_1', sound = 'escalier' },
			{ name = 'monte', x0 = 5060, y0 = 50, x1 = 5087, y1 = 130, x = 180, y = 90, to = 1, key = 'ds_etage_0', sound = 'escalier' },
			{ name = 'monte_charge', x0 = 5600, y0 = 50, x1 = 5680, y1 = 130, x = 9000, y = 9000, key = 'ds_armurerie', sound = 'monte_charge' },
		},
	}
	env = { now = 100, sounds = {}, layers = {}, moves = 0, prints = {}, black = 0 }
	local player = { x = options.x or 300, y = options.y or 90, state = { id = 'player_main_state' } }
	function player:getCenter() return self.x, self.y end
	function player:isDead() return self.dead == true end
	function player:setPos(x, y) if env.failMove then error('corps absent') end self.x, self.y = x, y; env.moves = env.moves + 1 end
	env.player = player
	env.owner = { currentMapID = options.map or 'antidote', gameTime = 0, zombies = {}, isZombieBusy = function(_, z) return z.busy == true end }
	local g = {}
	function g.getWidth() return 1920 end
	function g.getHeight() return 1080 end
	function g.getFont() return nil end
	function g.setFont() end
	function g.setBlendMode() end
	function g.setColor(r, _, _, a) env.red, env.alpha = r, a end
	function g.rectangle() env.black = env.alpha / 255 end
	function g.print(text) env.prints[text] = math.max(env.prints[text] or 0, env.alpha) end
	_G.love = { graphics = g, timer = { getTime = function() return env.now end } }
	_G.fonts = { get = function() return { getHeight = function() return 30 end, getWidth = function(_, t) return #t * 10 end } end }
	_G.layerRenderer = { addLayer = function(_, layer)
		for _, l in ipairs(env.layers) do if l == layer then return end end
		env.layers[#env.layers + 1] = layer
	end }
	_G.camera = { clearCameraApproachActions = function() end, setPosition = function(_, x, y, snap, centre)
		env.camera = { x, y, snap, centre } end }
	_G.cutscene = { state = { getCutscene = function() return env.scene end } }
	_G.getPlayerActor = function() return env.player end
	_G.sound = { playWorld = function(_, name) env.sounds[#env.sounds + 1] = name end }
	_G.game = {}
	_G._T = function(_, fallback) return fallback end
	floors.stop(env.owner)
	return env
end

local function play(seconds, each)
	for _ = 1, math.floor(seconds * 50 + 0.5) do
		env.now, env.owner.gameTime = env.now + 0.02, env.owner.gameTime + 0.02
		if each then each() end
		floors.update(env.owner)
		env.black, env.prints = 0, {}
		for _, layer in ipairs(env.layers) do layer:draw() end
	end
end

local function zombie(x, y, fields)
	local npc = { x = x, y = y, state = { id = 'goon_alert' } }
	function npc:getCenter() return self.x, self.y end
	function npc:getState() return self.state end
	function npc:isDead() return self.dead == true end
	function npc:setStartPos(a, b) self.x, self.y, self.post = a, b, { a, b } end
	function npc:setPath(p) self.path = p end
	function npc:setTargetPos() end
	function npc:setDestPos(a, b) self.dest = { a, b } end
	function npc:cancelPathfind() end
	npc.path = 'ancien chemin'
	local z = { actor = npc, category = 'normal', tracks = true, sees = true, lastSeen = env.owner.gameTime }
	for k, v in pairs(fields or {}) do z[k] = v end
	table.insert(env.owner.zombies, z)
	return npc, z
end

T.test('descendre : noir, déplacement une seule fois, caméra recalée, pas sur le métal, nom de l étage', function()
	newRun()
	play(1); T.assertEqual(env.moves, 0)
	env.player.x = 110
	play(0.04); T.assertEqual(env.moves, 0, 'd\'abord le noir')
	play(0.24)
	T.assertEqual(env.moves, 1); T.assertEqual(env.player.x, 5000); T.assertEqual(env.player.y, 90)
	T.assertTrue(env.black > 0.95, 'le saut ne se voit pas : ' .. env.black)
	T.assertTableEqual(env.camera, { 5000, 90, true, true })
	play(0.5); T.assertTrue(env.prints['LEVEL -1'] > 150); T.assertTrue(env.prints['Living quarters'] > 150)
	play(0.3); T.assertEqual(env.black, 0); T.assertEqual(env.sounds[1], 'footstep_metal'); T.assertEqual(#env.sounds, 4)
	play(3); T.assertEqual(env.prints['LEVEL -1'], nil); T.assertEqual(env.moves, 1, 'aucun retour involontaire')
end)

T.test('en gardant la même touche enfoncée, on s éloigne de l escalier dans les deux sens', function()
	newRun()
	env.player.x = 200
	play(4, function() env.player.x = env.player.x - 90 * 0.02 end) -- il court vers l'ouest
	T.assertEqual(env.moves, 1); T.assertTrue(env.player.x < 5000 and env.player.x > 4600)
	env.player.x = 5000
	play(4, function() env.player.x = env.player.x + 90 * 0.02 end)
	T.assertEqual(env.moves, 2); T.assertTrue(env.player.x > 180 and env.player.x < 1000)
end)

T.test('ralenti : le noir dure autant ; le temps de jeu, lui, avance peu', function()
	newRun({ x = 110 })
	for _ = 1, 14 do env.now, env.owner.gameTime = env.now + 0.02, env.owner.gameTime + 0.002; floors.update(env.owner) end
	T.assertEqual(env.moves, 1)
end)

T.test('mort, cinématique, crochetage : pas de passage ; porter un corps ou ramper : passage', function()
	for id, expected in pairs({ player_main_state = 1, player_carrying_body = 1, player_prone = 1,
		player_lockpicking = 0, player_closet = 0, player_climbing_over_wall = 0, player_dead = 0 }) do
		newRun({ x = 110 }); env.player.state = { id = id }; play(1); T.assertEqual(env.moves, expected, id)
	end
	newRun({ x = 110 }); env.scene = {}; play(1); T.assertEqual(env.moves, 0)
	env.scene = nil; play(1); T.assertEqual(env.moves, 1, 'dès la fin de la scène')
	newRun({ x = 110 }); play(0.1); env.player.dead = true; play(1); T.assertEqual(env.moves, 0, 'tué pendant le noir')
	T.assertEqual(env.black, 0, 'et l\'écran d\'échec reste visible')
end)

T.test('en pause pendant le noir : le menu reste visible, puis le passage se finit', function()
	newRun({ x = 110 })
	play(0.1); T.assertTrue(env.black > 0)
	env.now, env.black = env.now + 5, 0
	for _, layer in ipairs(env.layers) do layer:draw() end
	T.assertEqual(env.black, 0)
	play(0.1); T.assertEqual(env.moves, 1)
end)

T.test('rechargé dans la volée ou au milieu d un passage : jamais bloqué', function()
	newRun({ x = 110 }); play(0.1)
	floors.stop(env.owner); env.owner.zombies = {} -- RESET_STARTED
	T.assertEqual(env.owner.floors, nil)
	play(0.5); T.assertEqual(env.moves, 1)
	play(5); T.assertEqual(#env.layers, 1, 'une seule couche de dessin')
end)

T.test('monte-charge : plus long, porte, et on arrive dehors', function()
	newRun({ x = 5650 }); play(0.44); T.assertEqual(env.moves, 0)
	play(0.1); T.assertEqual(env.player.x, 9000); play(1.2); T.assertTrue(env.black > 0.95)
	play(2); T.assertEqual(env.black, 0); T.assertTableEqual(env.sounds, { 'elevator_door_close', 'elevator_door_open' })
	T.assertEqual(floors.of(9000, 9000), nil)
end)

T.test('poursuivants : quatre au plus, les plus proches, entre 1 et 3 s, jamais un tank ni un occupé', function()
	newRun()
	local close = {}
	for i = 1, 6 do close[i] = zombie(160 + i * 20, 90) end
	local tank = zombie(150, 90, { category = 'tank' })
	local busy = zombie(150, 60, { busy = true })
	local far, farZ = zombie(700, 90)
	local lost = zombie(170, 90, { sees = false, lastSeen = -10 })
	local calm = zombie(170, 60, { tracks = false })
	env.player.x = 110
	play(0.3); T.assertEqual(env.moves, 1)
	T.assertNear(farZ.goalX, 113.5, 0.01, 'il court au pied de la volée, pas vers l\'autre étage')
	env.player.x = 4900 -- il s'écarte du palier
	play(0.7); T.assertEqual(close[1].x, 200 - 20, 'personne avant 1 s')
	play(2.6)
	local moved = 0
	for i = 1, 6 do if close[i].x == 5000 then moved = moved + 1 end end
	T.assertEqual(moved, 4); T.assertEqual(close[5].x, 260); T.assertEqual(close[1].path, nil)
	T.assertTableEqual(close[1].post, { 5000, 90 }, 'son poste est désormais à cet étage')
	for _, npc in ipairs({ tank, busy, far, lost, calm }) do T.assertTrue(npc.x < 1000) end
end)

T.test('palier occupé par le joueur : le poursuivant attend ; joueur reparti ou zombie tué : il ne vient pas', function()
	newRun()
	local npc = zombie(180, 90)
	env.player.x = 110; play(3.5); T.assertEqual(npc.x, 180, 'jamais sur le dos du joueur')
	env.player.x = 4900; play(0.2); T.assertEqual(npc.x, 5000)
	newRun(); npc = zombie(180, 90)
	env.player.x = 110; play(0.5); env.player.x = 5070; play(0.5); T.assertEqual(env.moves, 2)
	env.player.x = 400; play(4); T.assertEqual(npc.x, 180)
	newRun(); npc = zombie(180, 90)
	env.player.x = 110; play(0.5); env.player.x = 4900; npc.dead = true; play(4); T.assertEqual(npc.x, 180)
end)

T.test('ailleurs que sur ANTIDOTE, ou sans données : rien', function()
	newRun({ x = 110, map = 'quarantine' }); play(1); T.assertEqual(env.moves, 0)
	newRun({ x = 110 }); data.floors = nil; play(1); T.assertEqual(env.moves, 0); T.assertEqual(floors.of(1, 1), nil)
end)

T.test('une panne d un passage n empêche pas le suivant ; une panne de dessin ne retire que le dessin', function()
	newRun({ x = 110 }); env.failMove = true; play(1); T.assertEqual(env.moves, 0)
	env.failMove = nil; play(1); T.assertEqual(env.moves, 1)
	newRun({ x = 110 }); love.graphics.rectangle = function() error('pas de carte graphique') end
	play(1); T.assertEqual(env.moves, 1)
	for _, layer in ipairs(env.layers) do layer.broken = nil end
end)

T.test('les noms d étages existent dans les 12 langues du jeu', function()
	local codes, seen = { 'en', 'fr', 'ger', 'spa', 'ptbr', 'pl', 'ru', 'tr', 'cns', 'cn', 'jp', 'kr' }, {}
	_G.translation = { defaultTexts = {}, addBulk = function(_, code, texts) seen[code] = texts end }
	for _, code in ipairs(codes) do translation.defaultTexts[code] = {} end
	package.loaded['localization/floors'] = nil
	translation.addBulk = function(code, texts) seen[code] = texts end
	require('localization/floors')
	for _, code in ipairs(codes) do
		for key, title in pairs(floors.TITLES) do
			T.assertTrue(#seen[code][key] > 0 and #seen[code][key .. '_lieu'] > 0, code .. ' ' .. key)
			if code == 'en' then T.assertEqual(seen.en[key], title[1]); T.assertEqual(seen.en[key .. '_lieu'], title[2]) end
		end
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
