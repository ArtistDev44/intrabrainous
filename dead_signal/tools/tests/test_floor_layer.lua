-- DEAD SIGNAL — un corps au sol se dessine sous le joueur.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local floor_layer = require('scripts/floor_layer')

local containers = {}
local function batch(id, depth)
	return { getID = function() return id end, getDepth = function() return depth end,
		getTexture = function() return 'tex' end, getSize = function() return 100 end,
		getUsageHint = function() return 'stream' end, getDrawCallback = function() return 'cb' end,
		getShader = function() return 'sh' end, setDrawCallback = function() end, setShader = function() end }
end
_G.spriteBatchController = { getContainer = function(_, name) return containers[name] end }
_G.render = { initActorSpritebatch = function(_, name, _, _, _, depth)
	containers[name] = batch(name, depth)
	return containers[name]
end }

local function npc(base)
	local anim = { spriteBatch = base, moves = 0 }
	function anim:getRenderSpritebatch() return base end
	function anim:onNewSpriteBatch() self.moves = self.moves + 1 end
	local z = { avatar = { animsBySection = { anim } }, draws = 0 }
	function z:draw() self.draws = self.draws + 1 end
	return z, anim
end

T.test('couché : batch jumeau sous les jambes debout ; relevé : le batch du jeu', function()
	local torso = batch('torso', 45.4)
	local zombie, anim = npc(torso)
	floor_layer.set(zombie, false)
	T.assertEqual(anim.moves, 0)
	floor_layer.set(zombie, true)
	T.assertTrue(anim.spriteBatch:getDepth() < 20.3 and anim.spriteBatch:getDepth() > 20.2)
	floor_layer.set(zombie, true)
	T.assertEqual(anim.moves, 1)
	floor_layer.set(zombie, false)
	T.assertTrue(anim.spriteBatch == torso)
	T.assertEqual(anim.moves, 2)
	T.assertEqual(zombie.draws, 2, 'redessiné à chaque changement de batch')
end)

T.test('déjà au niveau des cadavres : laissé où il est', function()
	local dead = batch('dead', 20.2)
	local zombie, anim = npc(dead)
	floor_layer.set(zombie, true)
	T.assertEqual(anim.moves, 0)
	T.assertTrue(anim:getRenderSpritebatch() == dead)
end)

os.exit(T.run() and 0 or 1)
