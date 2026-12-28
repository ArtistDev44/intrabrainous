-- Mutator Debug : immortalité, traversée des murs, restauration.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')

local slows = {}
package.loaded['scripts/horde_ai'] = {
	glueSetInfectionSlow = function(_, v) slows[#slows + 1] = v return true end,
}
local debug_mode = require('scripts/debug_mode')

local class = {}
class.__index = class
function class:takeDamage(n) self.health = self.health - n end
function class:changeHealth(n) self.health = self.health + n end
function class:die() self.dead = true end
function class:isDead() return self.dead == true end

local function fixture(mask)
	local f = { category = 5, mask = mask or 77, group = -2 }
	function f:getFilterData() return self.category, self.mask, self.group end
	function f:setFilterData(c, m, g) self.category, self.mask, self.group = c, m, g end
	return f
end

local function world(x, y)
	local body = { x = x or 100, y = y or 100 }
	function body:getPosition() return self.x, self.y end
	function body:setPosition(px, py) self.x, self.y = px, py end
	function body:setLinearVelocity() end
	local player = setmetatable({ health = 100, body = body, fixture = fixture() }, class)
	_G.getPlayerActor = function() return player end
	_G.game = { worldObject = { getFloorTileGrid = function()
		return { getSize = function() return 50, 40 end, getTileSize = function() return 20, 20 end }
	end } }
	return player, { features = { debug = true } }
end

T.test('immortel : coups, santé, mort ; les soins passent', function()
	local p, owner = world()
	debug_mode.update(owner)
	p:takeDamage(500)
	p:changeHealth(-500)
	p:die()
	T.assertEqual(p.health, 100)
	T.assertFalse(p:isDead())
	p:changeHealth(10)
	T.assertEqual(p.health, 110)
	debug_mode.stop()
end)

T.test('traverse les murs puis rend exactement le joueur', function()
	local p, owner = world()
	debug_mode.update(owner)
	T.assertEqual(p.fixture.mask, 0)
	T.assertEqual(p.fixture.category, 5, 'les rayons voient toujours le joueur')
	p.fixture:setFilterData(5, 33, -2) -- le jeu repose un filtre
	debug_mode.update(owner)
	T.assertEqual(p.fixture.mask, 0)
	debug_mode.stop()
	debug_mode.stop()
	T.assertEqual(p.fixture.mask, 33)
	T.assertEqual(p.fixture.group, -2)
	for _, name in ipairs({ 'takeDamage', 'changeHealth', 'die' }) do
		T.assertEqual(rawget(p, name), nil, name)
	end
	p:takeDamage(1)
	T.assertEqual(p.health, 99)
end)

T.test('mutator retiré : tout est rendu à l image suivante', function()
	local p, owner = world()
	debug_mode.update(owner)
	owner.features.debug = false
	debug_mode.update(owner)
	T.assertEqual(p.fixture.mask, 77)
	T.assertEqual(rawget(p, 'die'), nil)
end)

T.test('méthode enveloppée depuis par un autre : la nôtre relaie au jeu', function()
	local p, owner = world()
	debug_mode.update(owner)
	local ours = p.takeDamage
	p.takeDamage = function(self, n) return ours(self, n) end
	debug_mode.stop()
	p:takeDamage(3)
	T.assertEqual(p.health, 97)
end)

T.test('reste dans la carte', function()
	local p, owner = world(-300, 5000)
	debug_mode.update(owner)
	T.assertEqual(p.body.x, 20)
	T.assertEqual(p.body.y, 780)
	debug_mode.stop()
end)

T.test('infection en pause : ni griffure ni progression, rendue ensuite', function()
	local _, owner = world()
	local session = { slow = 0.8, hits = 0 }
	function session:onScratch() self.hits = self.hits + 1 end
	function session:onAcid() self.hits = self.hits + 1 end
	function session:update(_, _, frozen) self.frozen = frozen end
	owner.infection = session
	debug_mode.update(owner)
	session:onScratch()
	session:onAcid()
	session:update(1, nil, false)
	T.assertEqual(session.hits, 0)
	T.assertTrue(session.frozen)
	T.assertEqual(session.slow, 1)
	T.assertEqual(slows[#slows], 1)
	debug_mode.stop()
	session:onScratch()
	session:update(1, nil, false)
	T.assertEqual(session.hits, 1)
	T.assertFalse(session.frozen)
	T.assertEqual(rawget(session, 'onScratch') ~= nil, true)
end)

T.run()
