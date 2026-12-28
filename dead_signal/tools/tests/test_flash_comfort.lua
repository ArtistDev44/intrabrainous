-- DEAD SIGNAL — l'éclair des explosions est plafonné pendant une partie (scripts/feedback.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local feedback = require('scripts/feedback')

T.test('éclair du jeu : plafonné en partie, rendu au jeu ensuite', function()
	local flashes = {}
	local function create(size, _, col) flashes[#flashes + 1] = { size = size, alpha = select(4, col:unpack()) } end
	color = function(r, g, b, a) return { unpack = function() return r, g, b, a end } end
	game = { createFlash = create }
	local class = {
		performBlast = function() end,
		createExplosionEffect = function(_, x, y) game.createFlash(1000, 0.15, color(255, 46, 0, 75), x, y) end,
	}
	objects = { registeredByID = { frag_grenade = class } }
	feedback.update({ zombies = {} }, 0.016)
	class:createExplosionEffect(0, 0)
	T.assertEqual(flashes[1].size, 260)
	T.assertEqual(flashes[1].alpha, 30)
	T.assertEqual(game.createFlash, create, 'fonction du jeu remise')
	feedback.reset()
	class:createExplosionEffect(0, 0)
	T.assertEqual(flashes[2].size, 1000, 'hors partie : image du jeu')
	T.assertEqual(flashes[2].alpha, 75)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
