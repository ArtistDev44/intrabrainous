-- Les invites de touches : celles du jeu, créées une fois, tuées quand elles ne servent
-- plus, au menu et à la mort. Le vrai élément est vérifié à part (test_boom.lua).
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
package.path = DRONE_FILES .. '/../tools/tests/?.lua;' .. package.path
require('harness')

local made = {}
gui = { create = function(class)
	local e = { class = class, w = 100, h = 24, valid = true, texts = 0 }
	function e:isValid() return self.valid end
	function e:kill() self.valid = false end
	function e:setCommand(c) self.command = c end
	function e:setBinding(k, j) self.key, self.joy = k, j end
	function e:setText(t) self.text, self.texts = t, self.texts + 1 end
	function e:setPos(x, y) self.x, self.y = x, y end
	function e:setCenterObject(o) self.object = o end
	function e:addDepth() end
	made[#made + 1] = e
	return e
end }
_S = function(v) return v end

local controller, p = H.setup()
game.addHUDElement = function() end
love.graphics.getWidth, love.graphics.getHeight = function() return 1280 end, function() return 720 end
local prompts = require('scripts/prompts')
controller.hints = prompts.sync

local function live() local n = 0 for _, e in ipairs(made) do if e.valid then n = n + 1 end end return n end

H.run(controller, 0.1)
H.eq(live(), 0, 'drone range : aucune invite')
controller.keyPress('n') H.run(controller, 0.5)
H.eq(live(), 6, 'en vol : revenir, vol rapide, stationnaire, viser, eliminer, roue')
H.check(prompts.get('wheel').key == 'T' and prompts.get('wheel').joy == 'rightshoulder', 'roue : T ou RB')
H.eq(#made, 6, 'creees une seule fois')
H.check(prompts.get('back').key == 'N' and prompts.get('leave').key == 'H', 'vraies touches')
H.check(prompts.get('aim').command == 'AIM' and prompts.get('fire').command == 'FIRE', 'commandes du jeu')
H.eq(prompts.get('back').texts, 1, 'texte pose une fois')
controller.keyPress('n') H.run(controller, 0.1)
p.x, p.y = controller.state.drone.x, controller.state.drone.y H.run(controller, 0.1)
H.eq(live(), 2, 'au sol a portee : recuperer, redecoller')
H.check(prompts.get('pickup').object.x == controller.state.drone.x, 'pres du drone')
p.x = p.x + 200 H.run(controller, 0.1)
H.eq(live(), 0, 'on s eloigne : retirees')
p.x = p.x - 200 H.run(controller, 0.1)
controller.reset()
H.eq(live(), 0, 'menu ou nouvelle carte : aucune ne reste')
H.run(controller, 0.1) controller.keyPress('n') H.run(controller, 0.1)
p.dead = true H.run(controller, 0.1)
H.eq(live(), 0, 'mort : aucune')
H.done('invites')
