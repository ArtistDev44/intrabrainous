-- Mini-carte (scripts/minimap.lua) : murs depuis la liste du jeu, ennemis, cache, coût.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local calls, images, now = {}, {}, 10
local meshes, uploads = {}, 0
local function record(name) return function(...) calls[#calls + 1] = { name, ... } end end
_G.love = {
	timer = { getTime = function() return now end },
	image = { newImageData = function(w, h)
		local data = { w = w, h = h, pixels = {} }
		function data:setPixel(x, y, r, g, b, a)
			assert(x >= 0 and y >= 0 and x < w and y < h)
			self.pixels[#self.pixels + 1] = { x, y, r, g, b, a }
		end
		return data
	end },
	graphics = setmetatable({
		newImage = function(data) images[#images + 1] = data; return { setFilter = function() end, release = function() end } end,
		getHeight = function() return 1080 end,
		getLineWidth = function() return 1 end,
		newMesh = function(vertices) meshes[#meshes + 1] = vertices
			return { setVertexMap = function() end, setTexture = function() end, release = function() end,
				setVertices = function() uploads = uploads + 1 end } end,
	}, { __index = function(self, name) local f = record(name); rawset(self, name, f); return f end }),
}
local layers = {}
_G.layerRenderer = { addLayer = function(_, layer)
	for _, l in ipairs(layers) do if l == layer then return end end
	layers[#layers + 1] = layer
end }

local minimap = require('scripts/minimap')
local hud_overlay = require('scripts/hud_overlay')

local STRIDE = 501
local wallReads, npcReads = 0, 0
local indexes = { 1 * STRIDE + 1, 500 * STRIDE + 500, 2 * STRIDE + 3 }
local grid = {
	getWallIndexes = function() wallReads = wallReads + 1; return indexes end,
	getSize = function() return 500, 500 end,
	getTileSize = function() return 16, 16 end,
	getTileIndex = function(_, x, y) return y * STRIDE + x end,
}
local function npc(x, y, fields)
	local n = { FIGHTER = true, relationshipBitmask = 2, getCenter = function() return x, y end,
		isDead = function() return false end, isUnconscious = function() return false end }
	for k, v in pairs(fields or {}) do n[k] = v end
	return n
end
local npcs = {
	npc(120, 100), npc(200, 100, { isDead = function() return true end }),
	npc(300, 100, { isUnconscious = function() return true end }),
	npc(100, 140, { relationshipBitmask = 1 }), npc(100, 180, { class = 'steve_dummy' }),
	npc(100, 220, { FIGHTER = false }), npc(90000, 100),
}
local player = { getCenter = function() return 100, 100 end, getViewAngleRad = function() return 0 end }
local world = { getFloorTileGrid = function() return grid end,
	getNPCs = function() npcReads = npcReads + 1; return npcs end }
_G.game = { worldObject = world }
_G.getPlayerActor = function() return player end
local owner = { features = { minimap = true } }

local function count(name)
	local n = 0
	for _, call in ipairs(calls) do if call[1] == name then n = n + 1 end end
	return n
end

T.test('les cases à mur deviennent des pixels, sans déborder', function()
	local cells = minimap.wallCells({ STRIDE + 1, 3 * STRIDE + 7, 0, 600 * STRIDE + 2 }, STRIDE, 500, 500)
	T.assertEqual(#cells, 2)
	T.assertEqual(cells[1][1], 0); T.assertEqual(cells[1][2], 0)
	T.assertEqual(cells[2][1], 6); T.assertEqual(cells[2][2], 2)
end)

T.test('seuls les ennemis en vie comptent', function()
	local out = minimap.enemies(world, player, 1)
	T.assertEqual(#out, 4) -- le proche et le lointain
	T.assertEqual(out[1], 120)
end)

T.test('mutator coché : image de la taille de la carte, peinte une seule fois', function()
	minimap.stop()
	images, wallReads, npcReads, calls = {}, 0, 0, {}
	for _ = 1, 60 do
		now = now + 1 / 60
		minimap.update(owner)
		layers[1]:draw()
	end
	T.assertEqual(#layers, 1)
	T.assertEqual(#images, 1)
	T.assertEqual(images[1].w, 502); T.assertEqual(#images[1].pixels, 3) -- bord vide
	T.assertEqual(#meshes, 1) -- les murs, faits une fois (aucun voile)
	T.assertEqual(uploads, 1) -- joueur immobile : textures recalées une seule fois
	T.assertTrue(wallReads <= 2, 'murs relus une fois par seconde au plus')
	T.assertTrue(npcReads <= 11, 'ennemis relevés dix fois par seconde au plus')
	-- par image : huit contours et les murs ; un ennemi proche, le joueur, le lointain au bord
	T.assertEqual(count('draw'), 540)
	T.assertEqual(count('circle'), 180)
	T.assertTrue(hud_overlay.leftInset > 1080 * 0.22, 'le compteur de vague se range à droite')
end)

T.test('pause, cinématique, HUD caché et mutator décoché : rien', function()
	calls = {}
	now = now + 5 -- plus d'image de jeu : pause ou menu
	layers[1]:draw()
	T.assertEqual(count('draw'), 0)
	T.assertEqual(hud_overlay.leftInset, nil)
	minimap.update(owner)
	game.hudHidden = true; layers[1]:draw(); game.hudHidden = nil
	_G.cutscene = { state = { getCutscene = function() return {} end } }
	layers[1]:draw()
	_G.cutscene = nil
	T.assertEqual(count('draw'), 0)
	local previous = _G.dialogueHandler
	_G.dialogueHandler = { currentMobileIndex = 1 } -- réplique radio à l'écran
	layers[1]:draw()
	T.assertEqual(count('draw'), 0, 'boîte de dialogue : pas de carte')
	_G.dialogueHandler = previous
	owner.features.minimap = false
	minimap.update(owner); layers[1]:draw()
	T.assertEqual(count('draw'), 0)
	owner.features.minimap = true
end)

T.test('murs : couleur en 0-1, setPixel n est pas converti par le jeu', function()
	for _, p in ipairs(images[1].pixels) do
		for i = 3, 6 do T.assertTrue(p[i] > 0 and p[i] < 1) end
	end
end)

T.test('disque : triangles valides, bord transparent', function()
	local vertices, map = minimap.disc(8, 0.5)
	T.assertEqual(#vertices, 17); T.assertEqual(#map, 72)
	for _, i in ipairs(map) do T.assertTrue(vertices[i] ~= nil) end
	T.assertEqual(vertices[17][8], 0)
end)

T.test('à portée : sa place ; au-delà : le bord ; directions et taille du point', function()
	local x, y, near = minimap.place(3, 4, 10, 20)
	T.assertTrue(near); T.assertEqual(x, 3); T.assertEqual(y, 4)
	x, y, near = minimap.place(30, 40, 10, 20)
	T.assertTrue(not near); T.assertEqual(x, 12); T.assertEqual(y, 16)
	T.assertEqual(minimap.sector(1, 0), 0); T.assertEqual(minimap.sector(0, 1), 2)
	T.assertEqual(minimap.sector(0, -1), 6)
	T.assertEqual(minimap.rimRadius(0), 0); T.assertEqual(minimap.rimRadius(4), 2.5)
	T.assertEqual(minimap.rimRadius(14), 3.5); T.assertEqual(minimap.rimRadius(60), 5.5)
end)

T.test('boss, tourelles et base arrivent à la mini-carte', function()
	local boss = require('scripts/boss')
	local big = npc(140, 100, { __dsBoss = 'x' })
	local out = boss.mapPoints({ boss = { active = { { z = { actor = big } } } } }, { 9, 9, 9, 9 })
	T.assertEqual(#out, 2); T.assertEqual(out[1], 140)
	T.assertEqual(#boss.mapPoints({}, out), 0)
	T.assertEqual(#minimap.enemies({ getNPCs = function() return { big } end }, player, 1), 0)
	local turrets = require('scripts/turrets')
	local list = { 1, 2 }
	T.assertEqual(turrets.mapPoints(list), nil); T.assertEqual(#list, 0)
end)

T.test('horde, objectif, boss et base : points unis, ni arc, ni texte, ni tourelle', function()
	local boss, turrets = require('scripts/boss'), require('scripts/turrets')
	local oldBoss, oldTurrets, oldNpcs = boss.mapPoints, turrets.mapPoints, npcs
	local home = { x = 100, y = 9000 }
	boss.mapPoints = function(_, out) out[1], out[2] = 9000, 100 end
	turrets.mapPoints = function(out) out[1], out[2] = 130, 130; return home end
	npcs = {}
	for i = 1, 60 do npcs[i] = npc(100 + i, 100) end
	for i = 1, 20 do npcs[60 + i] = npc(90000, 100) end
	minimap.marks = { attacks = { 0, math.pi / 2 }, objective = { x = 100, y = 9700 } }
	minimap.stop()
	now, calls = now + 1, {}
	minimap.update(owner); layers[1]:draw()
	T.assertEqual(count('circle'), 60 + 1 + 1) -- les proches, le joueur, un seul point au bord
	T.assertEqual(count('arc'), 0); T.assertEqual(count('line'), 0); T.assertEqual(count('print'), 0)
	T.assertEqual(count('rectangle'), 3) -- base lointaine (deux traits) et cœur du boss
	T.assertEqual(count('polygon'), 5)   -- objectif creux (deux traits) et boss
	home.x, home.y = 120, 120 -- base à portée : plus de symbole
	now, calls = now + 1, {}
	minimap.update(owner); layers[1]:draw()
	T.assertEqual(count('rectangle'), 1)
	boss.mapPoints, turrets.mapPoints, npcs = oldBoss, oldTurrets, oldNpcs
	minimap.marks = nil
end)

T.test('API absente : la mini-carte se tait, sans erreur', function()
	minimap.stop()
	_G.game = { worldObject = {} }
	now = now + 1
	minimap.update(owner); layers[1]:draw()
	_G.game = { worldObject = world }
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
