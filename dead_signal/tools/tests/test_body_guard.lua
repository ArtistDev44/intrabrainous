-- Protection contre les positions invalides (scripts/body_guard.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local guard = require('scripts/body_guard')
local NAN = 0 / 0

local function newBody(x, y)
	local b = { x = x, y = y, vx = 5, vy = 5, angle = 0 }
	function b:getPosition() return self.x, self.y end
	function b:setPosition(nx, ny) self.x, self.y = nx, ny end
	function b:setLinearVelocity(vx, vy) self.vx, self.vy = vx, vy end
	function b:setAngularVelocity(v) self.spin = v end
	function b:getAngle() return self.angle end
	function b:setAngle(a) self.angle = a end
	return b
end

-- Comme goon.update puis scanForDoorInPath : lit le corps, puis plante sur NaN.
local class = { moves = 0 }
class.__index = class
function class:update(dt)
	self.dt = dt
	self.x, self.y = self.body:getPosition()
	if self.x ~= self.x or self.y ~= self.y then error('Box2D assertion failed') end
	self.updated = (self.updated or 0) + 1
	return 'fait'
end
function class:move(x, y) self.moves = self.moves + 1 self.lastX, self.lastY = x, y return true end

local function newZombie(x, y)
	return setmetatable({ body = newBody(x, y), acceleration = 0.5, topSpeedMult = 0.8, class = 'z' }, class)
end

T.test('sans protection, le modèle plante comme le jeu', function()
	local z = newZombie(10, 20)
	z.body.x = NAN
	T.assertFalse((pcall(z.update, z, 0.016)))
end)

T.test('corps invalide : replacé à sa dernière position avant la lecture du jeu', function()
	local lines = {}
	guard.reset(function(text) lines[#lines + 1] = text end)
	local z = newZombie(10, 20)
	T.assertTrue(guard.attach(z))
	T.assertEqual(z:update(0.016), 'fait')
	z.body.x, z.body.y = 14, 25
	z:update(0.016)
	z.body.x, z.body.y, z.body.angle, z.acceleration = NAN, NAN, NAN, NAN
	T.assertEqual(z:update(0.016), 'fait')
	T.assertEqual(z.x, 14)
	T.assertEqual(z.y, 25)
	T.assertEqual(z.body.vx, 0)
	T.assertEqual(z.body.angle, 0)
	T.assertEqual(z.acceleration, 1)
	T.assertEqual(z.topSpeedMult, 0.8, 'valeur saine conservée')
	T.assertEqual(guard.repairs, 1)
	T.assertEqual(#lines, 1)
	z.body.x = math.huge
	z:update(0.016)
	T.assertEqual(z.x, 14)
end)

T.test('poussée invalide : jamais transmise ; poussée normale : intacte', function()
	guard.reset(nil)
	local z = newZombie(0, 0)
	guard.attach(z)
	T.assertTrue(z:move(3, 4))
	T.assertEqual(z.lastX, 3)
	z.topSpeedMult = NAN
	z:move(NAN, 1) z:move(1, math.huge) z:move(nil, 1)
	T.assertEqual(z.moves, 1)
	T.assertEqual(guard.refused, 3)
	T.assertEqual(z.topSpeedMult, 1)
end)

T.test('recherche de porte : résultat transmis, erreur du moteur sans arrêt du jeu', function()
	local lines = {}
	guard.reset(function(text) lines[#lines + 1] = text end)
	local z, door = newZombie(0, 0), {}
	z.scanForDoorInPath = function(self) if self.broken then error('Box2D assertion failed') end return door end
	guard.attach(z)
	T.assertEqual(z:scanForDoorInPath(), door)
	z.broken = true
	T.assertEqual(z:scanForDoorInPath(), nil)
	T.assertTrue(lines[1]:find('Box2D assertion failed', 1, true) ~= nil)
end)

T.test('une seule protection par zombie, corps absent toléré, journal borné', function()
	local lines = 0
	guard.reset(function() lines = lines + 1 end)
	local z = newZombie(1, 1)
	T.assertTrue(guard.attach(z))
	T.assertFalse(guard.attach(z))
	T.assertFalse(guard.attach(nil))
	T.assertFalse(guard.attach({}))
	T.assertTrue(guard.check({}))
	T.assertTrue(guard.check(nil))
	for _ = 1, 50 do z:move(NAN, NAN) end
	T.assertEqual(lines, guard.MAX_REPORTS)
	-- invalide avant toute bonne position : pas d'erreur du module
	local lost = newZombie(NAN, NAN)
	T.assertTrue(guard.attach(lost))
	T.assertFalse(guard.check(lost))
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
