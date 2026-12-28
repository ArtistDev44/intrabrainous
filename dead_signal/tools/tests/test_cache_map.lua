-- Vue du ciel des caches (scripts/cache_map.lua) : touches, clic sans tir, chemin, panne sans
-- conséquence. Le moteur est simulé d'après les signatures relevées dans le bytecode.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local now = 10
local noop = function() end
local function quiet() return setmetatable({}, { __index = function() return noop end }) end
local graphics = quiet()
graphics.getWidth = function() return 1920 end
graphics.getHeight = function() return 1080 end
graphics.getLineWidth = function() return 1 end
graphics.newImage = function() return { setFilter = noop, release = noop } end
graphics.newMesh = function() return { setVertexMap = noop, setTexture = noop, setVertices = noop, release = noop } end
local mouse = { 0, 0 }
_G.love = {
	timer = { getTime = function() return now end },
	image = { newImageData = function(w, h)
		return { setPixel = function(_, x, y) assert(x >= 0 and y >= 0 and x < w and y < h) end }
	end },
	mouse = { getPosition = function() return mouse[1], mouse[2] end },
	keyboard = { -- AZERTY : la touche marquée M a le scancode « ; »
		getScancodeFromKey = function(k) return k == 'm' and ';' or k end,
		getKeyFromScancode = function(s) return s == ';' and 'm' or s end,
	},
	graphics = graphics,
}

-- Une grille 40 x 30 de cases de 16 px, un mur vertical percé en bas.
local W, H, STRIDE = 40, 30, 41
local tiles, walk = {}, {}
for y = 1, H do
	for x = 1, W do
		local wall = x == 20 and y < 25
		tiles[y * STRIDE + x] = { id = 1, wallID = wall and 1 or 0, roofObstructed = false }
		walk[y * STRIDE + x] = wall and 2 or 0
	end
end
local grid = {
	tiles = tiles,
	getSize = function() return W, H end,
	getTileSize = function() return 16, 16 end,
	getTileIndex = function(_, x, y) return y * STRIDE + x end,
	worldToGrid = function(_, x, y) return math.floor(x / 16) + 1, math.floor(y / 16) + 1 end,
}
local world = { getFloorTileGrid = function() return grid end, getPathfindingGrid = function() return walk end,
	getNPCs = function() return {} end }

local handlers, hud_elements = {}, {}
_G.inputService = {
	addHandler = function(_, h, depth) handlers[h] = depth end,
	removeHandler = function(_, h) handlers[h] = nil end,
}
local layer, object
_G.layerRenderer = { addLayer = function(_, l) layer = l end }
_G.priorityRenderer = { add = function(_, o) object = o end, remove = noop }
_G.camera = { x = 0, y = 0, scaleX = 2, isSet = false, set = noop, unset = noop }
_G.keyBinding = { assignedKeys = { 'fire', 'aim' }, getShortKeyDisplay = function(_, b) return b == 1 and 'LMB' or 'RMB' end }
_G.gui = { create = function(class)
	assert(class == 'HUDKeyPrompt')
	local p = { w = 120, h = 30, x = 0, y = 0, alive = true }
	function p:setBinding(b) self.binding = b end
	function p:setText(t) self.text = t end
	p.addDepth, p.setShowKey, p.setGlobalAlpha = noop, noop, noop
	p.updateWidth, p.updateTextPos, p.queueSpriteUpdate, p.centerOnObject = noop, noop, noop, noop
	function p:setPos(x, y) self.x, self.y = x, y end
	function p:getPos() return self.x, self.y end
	function p:kill() self.alive = false end
	function p:isValid() return self.alive end
	hud_elements[#hud_elements + 1] = p
	return p
end }
_G.game = { worldObject = world, addHUDElement = noop, MAIN_FRAMEBUFFER_PRIORITY = 0 }
local state_id = 'player_main_state'
local player = { getCenter = function() return 80, 80 end, getState = function() return { id = state_id } end,
	getHealth = function() return 100 end }
_G.getPlayerActor = function() return player end
_G.playerActor = { UI_PROMPTS_DEPTH = 5 }
_G.fonts = { get = function() return { getWidth = function() return 40 end, getHeight = function() return 18 end } end }

package.loaded['scripts/global_mode'] = { resolvePlayerBit = function() return 1 end }
package.loaded['scripts/turrets'] = { basePosition = function() return nil end }
local cache_map = require('scripts/cache_map')

local function owner()
	return { currentWorldObj = world, modeActive = true, currentMapID = 'quarantine',
		scavenge = { spots = { { x = 500, y = 80, tier = 3, weapon = { isValid = function() return true end } } } } }
end
local function alive()
	local n = 0
	for _, p in ipairs(hud_elements) do if p.alive then n = n + 1 end end
	return n
end
local function run(o, frames)
	for _ = 1, frames or 20 do
		now = now + 0.11
		cache_map.update(o)
	end
end
local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

T.test('logique : points de cache, voile troué, flèches espacées', function()
	T.assertEqual(cache_map.hit({ { x = 0, y = 0 }, { x = 30, y = 0 } }, 28, 0, 24), 2)
	T.assertEqual(cache_map.hit({ { x = 0, y = 0 } }, 100, 0, 24), nil)
	local holes = { { x = 100, y = 900, w = 50, h = 30 }, { x = 200, y = 900, w = 50, h = 30 } }
	local area = 0
	for _, r in ipairs(cache_map.veil(1000, 1000, holes)) do area = area + r[3] * r[4] end
	T.assertEqual(area, 1000 * 1000 - 2 * 50 * 30)
	local arrows = cache_map.arrows({ 0, 0, 100, 0, 100, 100 }, 40, 160, 40)
	T.assertEqual(#arrows, 4)
	T.assertNear(arrows[4].y, 60, 1e-6)
end)

T.test('le chemin contourne le mur au lieu de le traverser', function()
	local function open(x, y) return x >= 1 and y >= 1 and x <= W and y <= H and walk[y * STRIDE + x] == 0 end
	local route = cache_map.newRoute(open, STRIDE, 32, 6)
	while not cache_map.stepRoute(route, 50) do end
	local path = cache_map.path(route, 6, 6)
	local lowest = 0
	for _, i in ipairs(path) do
		T.assertEqual(walk[i], 0)
		lowest = math.max(lowest, math.floor(i / STRIDE))
	end
	T.assertTrue(lowest >= 25, 'passe par la brèche du bas')
end)

T.test('M (scancode AZERTY) ouvre, le clic choisit sans atteindre le jeu, flèches, annulation', function()
	local o = owner()
	run(o, 5)
	local s = cache_map.getState()
	T.assertEqual(s.key, ';')
	T.assertEqual(s.label, 'M')
	T.assertEqual(alive(), 1, 'invite d’annonce')
	T.assertEqual(count(handlers), 1)
	T.assertFalse(cache_map.handler:handleMouseClick(1, 0, 0), 'carte fermée : le clic est au jeu')
	T.assertTrue(cache_map.handler:handleKeyPress(';'))
	T.assertTrue(s.open)
	T.assertEqual(alive(), 3, 'fermer, choisir, annuler')
	T.assertTrue(cache_map.handler:handleMouseClick(1, 5, 5), 'carte ouverte : le clic ne tire jamais')
	T.assertFalse(cache_map.handler:handleKeyPress('w'), 'le déplacement passe')
	-- Une image dessinée place les caches à l'écran ; puis on clique dessus.
	s.screen, s.unit = { { x = 900, y = 500 } }, 1
	cache_map.handler:handleMouseClick(1, 902, 501)
	T.assertEqual(s.target, 1)
	T.assertTrue(cache_map.handler:handleKeyPress(';'))
	T.assertFalse(s.open)
	T.assertEqual(alive(), 0)
	run(o)
	T.assertTrue(s.walked, 'suit le chemin praticable')
	T.assertTrue(#s.trail > 3)
	cache_map.handler:handleKeyPress(';')
	cache_map.handler:handleMouseClick(2, 0, 0)
	T.assertEqual(s.target, nil)
	T.assertTrue(s.open)
	T.assertTrue(cache_map.handler:handleKeyPress('escape'))
	cache_map.stop()
	T.assertEqual(count(handlers), 0)
	T.assertEqual(alive(), 0)
end)

T.test('arrivée, cache vidée, drone piloté', function()
	local o = owner()
	run(o, 3)
	local s = cache_map.getState()
	cache_map.handler:handleKeyPress(';')
	s.screen, s.unit = { { x = 10, y = 10 } }, 1
	cache_map.handler:handleMouseClick(1, 10, 10)
	o.scavenge.spots[1].x = 120
	run(o, 3)
	T.assertTrue(s.arrived)
	state_id = 'player_viewing_camera'
	run(o, 1)
	T.assertFalse(s.open, 'la carte se ferme en vol')
	T.assertFalse(cache_map.handler:handleKeyPress(';'), 'et ne s’ouvre pas')
	state_id = 'player_main_state'
	o.scavenge.spots[1].weapon.isValid = function() return false end
	o.scavenge.spots[1].weapon._isValid = false
	run(o, 3)
	T.assertEqual(s.target, nil, 'arme prise : plus de flèches')
	cache_map.stop()
end)

T.test('dessine la carte ouverte puis les flèches sans erreur', function()
	local o = owner()
	run(o, 3)
	local s = cache_map.getState()
	cache_map.handler:handleKeyPress(';')
	layer.draw()
	mouse[1], mouse[2] = s.screen[1].x, s.screen[1].y
	run(o, 3)
	layer.draw() -- survol : quartier éclairé
	T.assertEqual(s.hover, 1)
	T.assertTrue(cache_map.handler:handleMouseClick(1, mouse[1], mouse[2]))
	layer.draw()
	cache_map.handler:handleKeyPress(';')
	run(o, 3)
	object.draw()
	layer.draw()
	o.scavenge.spots[1].x = 100
	run(o, 2)
	object.draw()
	T.assertFalse(s.broken == true)
	cache_map.stop()
end)

T.test('mutator Mini-carte seul : repère libre, chemin, effacé à l’arrivée', function()
	local o = owner()
	o.scavenge, o.features = nil, { minimap = true }
	run(o, 3)
	local s = cache_map.getState()
	T.assertTrue(cache_map.handler:handleKeyPress(';'))
	layer.draw()
	local v = s.view
	cache_map.handler:handleMouseClick(1, v.ox + 30 * v.s, v.oy + 5 * v.s)
	T.assertNear(s.point.x, 480, 1e-6)
	layer.draw()
	cache_map.handler:handleKeyPress(';')
	run(o, 10)
	T.assertTrue(#s.trail > 3)
	object.draw()
	s.point.x, s.point.y = 90, 80
	run(o, 40)
	T.assertEqual(s.point, nil)
	cache_map.stop()
end)

T.test('ANTIDOTE : touche J, étage de Sean seul', function()
	package.loaded['scripts/antidote_data'] = { floors = { levels = { { x0 = 0, y0 = 0, x1 = 160, y1 = 160 } } } }
	local o = owner()
	o.scavenge, o.features = nil, { minimap = true }
	o.currentMapID = require('scripts/antidote').MAP_ID
	run(o, 5)
	local s = cache_map.getState()
	T.assertEqual(s.label, 'J')
	T.assertEqual(s.box.x1, 10)
	cache_map.stop()
end)

T.test('absente sans caches ni mutator ; une panne la retire sans erreur', function()
	local o = owner()
	o.scavenge = nil
	run(o, 2)
	T.assertEqual(cache_map.getState(), nil)
	o = owner()
	run(o, 3)
	graphics.getFont = function() error('pilote') end
	cache_map.handler:handleKeyPress(';')
	for h in pairs(handlers) do T.assertTrue(h == cache_map.handler) end
	local saved = world.getNPCs
	world.getNPCs = function() error('monde') end
	run(o, 3)
	world.getNPCs, graphics.getFont = saved, nil
	T.assertFalse(cache_map.handler:handleMouseClick(1, 0, 0), 'en panne, le jeu garde la main')
	T.assertEqual(alive(), 0)
	cache_map.stop()
end)

os.exit(T.run() and 0 or 1)
