-- DEAD SIGNAL — cadence du combat : répit, un seul assaillant, écart des corps, « Carry ».
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local config = require('scripts/config')
local pace = require('scripts/pace')
local zombie_anim = require('scripts/zombie_anim')

zombie_anim.clearLine = function() return true end

local player = { health = 100 }
function player:getHealth() return self.health end
function player:getCenter() return 0, 0 end
_G.getPlayerActor = function() return player end

local function zombie(x)
	local npc = { x = x or 100, y = 0, meleeRange = 33 }
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	return npc
end

local function world(...)
	pace.reset()
	player.health = 100
	local owner = { mode = 'quarantine', zombies = {} }
	for _, npc in ipairs({ ... }) do owner.zombies[#owner.zombies + 1] = { actor = npc } end
	pace.update(owner, 0.01)
	return owner
end

local function wait(owner, seconds)
	for _ = 1, math.ceil(seconds / 0.05) do pace.update(owner, 0.05) end
end

T.test('un seul assaillant, et un répit après un coup reçu', function()
	local a, b = zombie(), zombie()
	local owner = world(a, b)
	T.assertTrue(pace.claim(a, 1))
	T.assertTrue(not pace.claim(b, 1), 'le second attend')
	pace.drop(a)
	T.assertTrue(pace.claim(b, 1))
	player.health = 80
	pace.update(owner, 0.05)
	T.assertTrue(not pace.claim(a, 1) and not pace.canSpecial(), 'répit')
	wait(owner, config.pace.hitRest + 0.1)
	T.assertTrue(pace.claim(a, 1) and pace.canSpecial())
end)

T.test('deux attaques spéciales ne se suivent pas', function()
	local owner = world()
	pace.startSpecial(1)
	T.assertTrue(not pace.canSpecial())
	pace.endSpecial()
	wait(owner, config.pace.specialGap - 0.5)
	T.assertTrue(not pace.canSpecial())
	wait(owner, 0.6)
	T.assertTrue(pace.canSpecial())
end)

T.test('un corps debout ne recouvre pas le joueur ; un zombie à terre reste en place', function()
	local standing, lying = zombie(5), zombie(5)
	lying.__dsDown = {}
	local owner = world(standing, lying)
	wait(owner, 1)
	T.assertNear(standing.x, config.pace.gap, 0.6)
	T.assertEqual(lying.x, 5)
end)

T.test('« Carry » retiré ; « achever » reste ; à terre, scripts/stomp.lua y répond', function()
	local npc = zombie()
	npc.startGrabbingBody = function() end
	local asked, native = {}, 0
	package.loaded['scripts/stomp'] = { offers = function(_, who) asked[#asked + 1] = who return 'offre' end,
		execute = function(_, who) asked[#asked + 1] = who end }
	npc.finishOff = function() native = native + 1 end
	local finish = { interact = npc.finishOff, actionCheck = function() return true end }
	local shared = { { interact = npc.startGrabbingBody }, finish }
	npc.interactionList = shared
	pace.noCarry(npc)
	T.assertEqual(#npc.interactionList, 1)
	T.assertEqual(#shared, 2, 'la liste du jeu reste intacte')
	T.assertTrue(npc.interactionList[1].actionCheck(npc))
	npc.interactionList[1].interact(npc, 'joueur')
	T.assertEqual(native, 1, 'assommé par le jeu : son geste')
	npc.__dsDown = {}
	T.assertEqual(npc.interactionList[1].actionCheck(npc, 'a'), 'offre')
	npc.interactionList[1].interact(npc, 'b')
	T.assertEqual(table.concat(asked, ' '), 'a b')
	T.assertEqual(native, 1)
	package.loaded['scripts/stomp'] = nil
end)

os.exit(T.run() and 0 or 1)
