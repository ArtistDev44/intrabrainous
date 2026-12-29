-- Le tir synchronisé contre le VRAI code du jeu : engine/input_service (ordre des gestionnaires,
-- handleMouseClick) et camera:mousePosition. Imité : game/input_handler (profondeur 1), qui tire
-- au clic gauche. Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
-- DS_SNIPER=<fichier> : rejouer contre une autre version du module (celle installée dans le jeu).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'engine/input_service.lua', 'rb')
if not probe then
	io.write('0 tests, ignoré : code du jeu extrait absent\n')
	os.exit(0)
end
probe:close()

local meta = {}
local function inert() return setmetatable({}, meta) end
meta.__index = function(t, k) local v = inert() rawset(t, k, v) return v end
meta.__call = function() end
local env = setmetatable({}, { __index = function(t, k)
	local v = _G[k]
	if v == nil then v = inert() rawset(t, k, v) end
	return v
end })
env.require = function() return inert() end
env.table = setmetatable({}, { __index = table })
function env.table.find(l, o) for i, v in ipairs(l) do if v == o then return i end end end
function env.table.removeObject(l, o) local i = env.table.find(l, o) if i then table.remove(l, i) end end
for _, path in ipairs({ 'engine/input_service.lua', 'engine/camera.lua' }) do
	setfenv(assert(loadfile(ROOT .. path)), env)()
end
_G.inputService = env.inputService
_G.camera = env.camera
for k, v in pairs({ x = 0, y = 0, scaleX = 2, scaleY = 2, mouseX = 0, mouseY = 0 }) do camera[k] = v end

local fired = 0
inputService:addHandler({
	handleMouseClick = function(_, button) if button == 1 then fired = fired + 1 end return true end,
	handleKeyPress = function() return false end,
}, 1)

local notes = {}
_G.game = { createHUDEventNotifier = function(_, body) notes[#notes + 1] = body end }
_G.dialogueHandler = { registeredQuestionsByID = {},
	registerQuestion = function(q) _G.dialogueHandler.registeredQuestionsByID[q.id] = q end,
	addMobileDialogue = function() return true end }
package.loaded['scripts/log'] = { write = function() end, noteError = function() end }
package.loaded['scripts/bonus_window'] = { canOpen = function() return true end }
_G.actor = { DAMAGE_TYPE = { BULLET = 1 } }
_G.sound = { playWorld = function() end, play = function() end }
_G.priorityRenderer = { add = function() end, remove = function() end }
local player = { getCenter = function() return 0, 0 end }
_G.getPlayerActor = function() return player end

local sniper = os.getenv('DS_SNIPER') and assert(loadfile(os.getenv('DS_SNIPER')))() or require('scripts/steve_sniper')

local function zombie(x, y)
	local npc = { dead = false }
	function npc:getCenter() return x, y end
	function npc:isDead() return self.dead end
	function npc:takeDamage() self.dead = true end
	return { actor = npc }
end

local world = 0
local function start(zombies)
	sniper.stop()
	world, fired, notes = world + 1, 0, {}
	local owner = { mode = 'global', modeActive = true, sniperSupport = true, currentWorldObj = world,
		zombies = zombies, sniperFrom = { x = -500, y = -400 } }
	function owner:isDormantZombie() return false end
	sniper.update(owner, 0.016)
	return owner
end
-- comme main.lua : le curseur est à l'écran, le jeu passe d'abord par inputService
local function cursor(x, y) camera.mouseX, camera.mouseY = x * camera.scaleX, y * camera.scaleY end
local function click(x, y, button) cursor(x, y) inputService:handleMouseClick(button or 1, camera.mouseX, camera.mouseY) end
local function run(owner, t) for _ = 1, math.floor(t / 0.1 + 0.5) do sniper.update(owner, 0.1) end end

local function aimAt(owner, x, y) cursor(x, y) run(owner, 0.2) end
local function press_(key) inputService:handleKeyPress(key) end

T.test('viser marque, le clic reste à l’arme, K abat', function()
	local a, b, c = zombie(100, 100), zombie(300, 100), zombie(500, 100)
	local owner = start({ a, b, c })
	aimAt(owner, 100, 100) aimAt(owner, 300, 100) aimAt(owner, 500, 100)
	click(100, 100)
	T.assertEqual(fired, 1, 'le clic n’est pas retenu')
	T.assertEqual(#sniper.getState().marks, 3)
	cursor(900, 900)
	press_('k')
	run(owner, 2.6)
	T.assertTrue(a.actor.dead and b.actor.dead and c.actor.dead)
end)

T.test('consigne au premier infecté à portée ; ordres gardés d’une scène à l’autre', function()
	local a = zombie(100, 100)
	local owner = start({})
	T.assertEqual(#notes, 0)
	owner.zombies = { a }
	run(owner, 0.2)
	T.assertEqual(#notes, 1)
	aimAt(owner, 100, 100) press_('k')
	run(owner, 3)
	local left = sniper.getState().orders
	owner.sniperSupport = false
	run(owner, 0.1)
	owner.sniperSupport = true
	run(owner, 0.1)
	T.assertEqual(sniper.getState().orders, left)
	T.assertEqual(left, sniper.ORDERS - 1)
end)

-- Les lignes de visée du jeu (game/visual/aim_line), atteintes par celles du joueur.
local beams = {}
local Line = {}
Line.__index = Line
function Line.new(thickness) return setmetatable({ thickness = thickness }, Line) end
function Line:setCoords(x1, y1, x2, y2) self.c = { x1, y1, x2, y2, self.thickness } end
function Line:draw() beams[#beams + 1] = self.c end
player.aimLineRenderer = { line = Line.new(1.5), laserLightLine = Line.new(6) }

local plain = 0
local function graphics()
	_G.love = { graphics = setmetatable({ getLineWidth = function() return 1 end,
		line = function(x1, y1, x2, y2) beams[#beams + 1] = { x1, y1, x2, y2 } end }, { __index = function() return function() end end }) }
	_G.color = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
end
local function beamTo(x, y)
	for _, l in ipairs(beams) do if math.abs(l[3] - x) < 0.01 and math.abs(l[4] - y) < 0.01 then return l end end
end

T.test('laser : les lignes du jeu, depuis le toit, vers la cible marquée', function()
	local a = zombie(100, 100)
	local owner = start({ a })
	graphics()
	cursor(200, 0)
	run(owner, 2)
	beams, plain = {}, 0
	sniper.drawLaser()
	T.assertTrue(#beams > 0, 'aucun trait')
	T.assertEqual(beams[1][1], -500)
	aimAt(owner, 100, 100)
	beams = {}
	sniper.drawLaser()
	T.assertEqual(beamTo(100, 100)[1], -500)
	owner.sniperSupport = false
	run(owner, 0.1)
	T.assertEqual(sniper.getState(), nil)
end)

-- La manette, comme api_dump : joystickHandler (inputActions, actionInputs, setAxisValue,
-- getAxisValue), engine/input_service (onJoyAxis/onJoyPress réels, chargés plus haut) et
-- game/input_handler + input_joystick au fond : tir au-delà de 0,7, relâché sous 0,35.
local pad = { axes = {}, fired = 0, released = 0, actions = {} }
_G.joystickHandler = {
	inputActions = { triggerright = 'fire', triggerleft = 'aim', rightx = 'camx', righty = 'camy',
		back = 'firemode', b = 'reload' },
	actionInputs = { fire = 'triggerright', aim = 'triggerleft', camx = 'rightx', camy = 'righty' },
	setAxisValue = function(_, axis, value) pad.axes[axis] = value end,
	getAxisValue = function(_, axis) return pad.axes[axis] or 0 end,
	removeActiveJoystick = function() end,
	getActionKey = function(self, action) return self.actionInputs[action] end,
	getCommandKey = function(self, button) return self.inputActions[button] end,
	getKeyDisplay = function(_, key) return ({ back = 'Back', b = 'B', triggerright = 'RT' })[key] or key end,
}
env.joystickHandler = _G.joystickHandler
inputService:addHandler({
	onJoyAxis = function(_, axis, value)
		if joystickHandler.inputActions[axis] ~= 'fire' then return end
		if value >= 0.7 then pad.fired = pad.fired + 1 elseif value <= 0.35 then pad.released = pad.released + 1 end
	end,
	onJoyPress = function(_, button)
		local action = joystickHandler.inputActions[button]
		if action then pad.actions[#pad.actions + 1] = action end
	end,
	onJoyRelease = function() end,
}, 1)

local function padStart(zombies)
	local owner = start(zombies)
	pad.axes, pad.fired, pad.released, pad.actions = {}, 0, 0, {}
	camera.mouseX, camera.mouseY = 9999, 9999 -- la souris ne doit jouer aucun rôle
	inputService.setInputType(inputService, inputService.INPUT_TYPES.CONTROLLER)
	return owner
end
local function press(button) inputService:onJoyPress(button) inputService:onJoyRelease(button) end
local function trigger(value, axis) inputService:onJoyAxis(axis or 'triggerright', value) end
local function pull() trigger(0.2) trigger(0.6) trigger(1) trigger(0.9) trigger(0.5) trigger(0) end
local function stick(x, y) inputService:onJoyAxis('rightx', x) inputService:onJoyAxis('righty', y) end

T.test('manette : viser au stick marque, Retour abat, la gâchette reste à l’arme', function()
	local a, b = zombie(200, 0), zombie(0, 200)
	local owner = padStart({ a, b })
	press('back')
	T.assertEqual(table.concat(pad.actions, ','), 'firemode', 'sans marque, le bouton reste au jeu')
	stick(1, 0) run(owner, 0.2)
	stick(0, 1) run(owner, 0.2)
	stick(0, 0)
	T.assertEqual(#sniper.getState().marks, 2)
	pull()
	T.assertTrue(pad.fired > 0)
	pad.actions = {}
	press('back')
	T.assertEqual(#pad.actions, 0)
	run(owner, 2.6)
	T.assertTrue(a.actor.dead and b.actor.dead)
end)

T.test('manette : la consigne nomme les boutons, pas le clavier', function()
	local owner = padStart({ zombie(100, 0) })
	run(owner, 0.2)
	local all = table.concat(notes, ' | ')
	T.assertTrue(all:find('Back', 1, true), all)
	T.assertFalse(all:find('lick', 1, true), all)
	inputService.setInputType(inputService, inputService.INPUT_TYPES.KEYBOARD)
end)

T.test('fenêtre : Steve couvre seul, sans dépenser d’ordre, puis s’arrête', function()
	local a, b, c = zombie(100, 0), zombie(150, 0), zombie(200, 0)
	local owner = start({ a, b, c })
	owner.sniperWindow = { x = 370, y = 10 }
	owner.sniperFrom = owner.sniperWindow
	owner.sniperCover = { tirs = 2 }
	run(owner, 0.5)
	T.assertFalse(a.actor.dead, 'le laser doit se voir avant le tir')
	run(owner, 12)
	T.assertTrue(a.actor.dead and b.actor.dead)
	T.assertFalse(c.actor.dead)
	T.assertEqual(sniper.getState().orders, sniper.ORDERS)
	T.assertTrue(#notes >= 1)
end)

T.test('fenêtre : dessin du laser depuis la fenêtre, couleurs en 0-255', function()
	local a = zombie(100, 0)
	local owner = start({ a })
	owner.sniperWindow = { x = 370, y = 10 }
	owner.sniperFrom = owner.sniperWindow
	owner.sniperCover = { tirs = 2 }
	run(owner, 1.5)
	graphics()
	local rects, reds = 0, 0
	love.graphics.rectangle = function() rects = rects + 1 end
	love.graphics.setColor = function(r) if r > 1 then reds = reds + 1 end end
	beams = {}
	sniper.draw()
	sniper.drawLaser()
	T.assertEqual(beamTo(100, 0)[1], 370)
	T.assertTrue(rects > 0 and reds > 0)
end)

-- La vue, comme game/generic_height_raycast : runGenericRaycastNoObject(x1, y1, x2, y2, hauteur,
-- angle, masque) rend un hit partagé, fixture nil = voie libre. Murs : segments verticaux x = cste.
local walls, roofs = {}, {}
local hit = { reset = function(self) self.fixture = nil end }
function player:getVirtualHeight() return 190 end
function player:runGenericRaycastNoObject(x1, y1, x2, y2, height, angle, mask)
	assert(mask == 3 and height == 190 and angle == 0)
	hit.fixture = nil
	for _, w in ipairs(walls) do
		if (x1 - w.x) * (x2 - w.x) < 0 then
			local y = y1 + (y2 - y1) * (w.x - x1) / (x2 - x1)
			if y >= w.y0 and y <= w.y1 then hit.fixture = w end
		end
	end
	return hit
end
_G.world = { BITMASK_WORLD = 3 }
-- la grille du sol : grid.tiles[grid:worldToIndex(x, y)].roofObstructed
local grid = { worldToIndex = function(_, x, y) return x .. ',' .. y end,
	tiles = setmetatable({}, { __index = function(_, i) return { roofObstructed = roofs[i] == true } end }) }
local function roofGrid() _G.game.worldObject = { getFloorTileGrid = function() return grid end } end
roofGrid()

T.test('mur : rien à travers, ni laser ni tir, vérifié au moment du tir ; la marque attend', function()
	local a = zombie(100, 0)
	local owner = start({ a })
	owner.sniperFrom = { x = 600, y = 0 } -- Steve de l'autre côté de la cible
	walls, roofs = {}, {}
	aimAt(owner, 100, 0)
	T.assertEqual(#sniper.getState().marks, 1)
	press_('k')
	walls = { { x = 300, y0 = -50, y1 = 50 } } -- une porte se ferme après l'ordre
	cursor(900, 900)
	run(owner, 5)
	T.assertFalse(a.actor.dead)
	T.assertEqual(#sniper.getState().marks, 1)
	T.assertEqual(sniper.getState().orders, sniper.ORDERS)
	graphics()
	beams = {}
	sniper.drawLaser()
	T.assertEqual(beamTo(100, 0), nil, 'laser à travers le mur')
	walls = {}
	run(owner, 0.2)
	T.assertTrue(a.actor.dead)
	T.assertEqual(sniper.getState().orders, sniper.ORDERS - 1)
end)

T.test('toit et façade ne bloquent pas ; à l’intérieur, les murs comptent', function()
	local a = zombie(100, 0)
	local owner = start({ a })
	owner.sniperFrom = { x = 600, y = 0 }
	-- la planque (sans tuiles de toit) entre Steve et la cible, ses façades aux bords
	owner.sniperRoofs = { { x0 = 300, y0 = -100, x1 = 450, y1 = 100 } }
	walls = { { x = 302, y0 = -50, y1 = 50 }, { x = 448, y0 = -50, y1 = 50 } }
	aimAt(owner, 100, 0)
	press_('k')
	run(owner, 2.6)
	T.assertTrue(a.actor.dead)
	walls, owner.sniperRoofs = {}, nil
end)

T.test('intérieur : pas de marque sous un toit, ni à travers un mur que Sean voit', function()
	local inside, behind = zombie(0, 100), zombie(100, 0)
	local owner = start({ inside, behind })
	walls, roofs = { { x = 50, y0 = -50, y1 = 50 } }, { ['0,100'] = true }
	aimAt(owner, 0, 100) aimAt(owner, 100, 0)
	T.assertEqual(#sniper.getState().marks, 0)
	walls, roofs = {}, {}
end)

T.test('vue : la fenêtre ne couvre que ce qu’elle voit, même sous un toit à travers la vitre', function()
	local behind, inside = zombie(100, 0), zombie(100, 200)
	local owner = start({ behind, inside })
	-- un mur devant le premier ; le second est sous un toit, la fenêtre le voit par la vitre
	walls, roofs = { { x = 200, y0 = -50, y1 = 50 } }, { ['100,200'] = true }
	owner.sniperWindow = { x = 312, y = 0, vx = 300, vy = 0 }
	owner.sniperFrom = owner.sniperWindow
	owner.sniperCover = { tirs = 5 }
	run(owner, 15)
	T.assertFalse(behind.actor.dead)
	T.assertTrue(inside.actor.dead)
	walls, roofs = {}, {}
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
