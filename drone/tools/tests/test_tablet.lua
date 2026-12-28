-- Tablette tenue pendant le pilotage : posée, maintenue, rendue dans tous les cas.
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
dofile((arg[0]:match('(.*/)') or './') .. 'harness.lua')

local TORSO = 2
local function setup(who)
	local controller, p, w = H.setup()
	p.animVar = who or 'sean'
	H.run(controller, 0.1)
	controller.keyPress('n')
	return controller, p, w
end
local function cur(p) return p.avatar.cur[TORSO] end

for _, who in ipairs({ 'sean', 'player', 'gideon' }) do
	local controller, p = setup(who)
	H.eq(cur(p), 'mine_place', who .. ' tient la tablette')
	H.eq(p.avatar.speed[TORSO], 0, who .. ' image figee')
	p.avatar:setAnimation('aim') p.avatar.speed[TORSO] = 1
	H.run(controller, 0.1)
	H.eq(cur(p), 'mine_place', who .. ' remise apres le jeu')
	controller.keyPress('n')
	H.eq(cur(p), 'aim', who .. ' retour en visee')
end

local controller, p, w = setup('autre')
H.eq(cur(p), 'aim', 'personnage inconnu : rien')

controller, p = setup() p:returnToNormal() -- degat
H.eq(cur(p), 'aim', 'degat')
controller, p = setup() p.dead = true p.avatar.cur[TORSO] = 'death' p:returnToNormal()
H.eq(cur(p), 'death', 'mort : animation laissee')
controller, p = setup() controller.leave('shot')
H.eq(cur(p), 'aim', 'drone abattu')
controller, p = setup() controller.session().battery = 0.01 H.run(controller, 0.2)
H.eq(cur(p), 'aim', 'batterie vide')
controller, p = setup() H.scene = {} H.run(controller, 0.1)
H.eq(cur(p), 'aim', 'cinematique')
controller, p = setup() p.weapons.mod_drone = nil H.run(controller, 0.1)
H.eq(cur(p), 'aim', 'objet retire')
controller, p = setup() H.newWorld() H.run(controller, 0.1)
H.eq(require('scripts/tablet').holder(), nil, 'changement de mission : oubliee')

-- Aucune panne de la tablette ne touche le pilotage.
controller, p = H.setup() p.avatar = nil H.run(controller, 0.1) controller.keyPress('n')
H.run(controller, 0.1)
H.eq(controller.session().status, 'flying', 'sans avatar')
controller, p = setup() p.goToAimAnimation = function() error('panne') end controller.keyPress('n')
H.eq(controller.session().status, 'landed', 'retour malgre la panne')
H.eq(p.avatar.speed[TORSO], 1, 'secours : animation relancee')

-- Dessin : la pile de transformations est toujours rendue.
local depth, drawn = 0, 0
for _, name in ipairs({ 'translate', 'rotate', 'setColor', 'setBlendMode', 'circle' }) do
	love.graphics[name] = function() end
end
love.graphics.push = function() depth = depth + 1 end
love.graphics.pop = function() depth = depth - 1 end
love.graphics.rectangle = function() drawn = drawn + 1 end
local tablet = require('scripts/tablet')
controller, p = setup()
tablet.draw(love.graphics)
H.check(drawn > 5 and depth == 0, 'tablette dessinee')
love.graphics.rectangle = function() error('panne') end
H.check(not pcall(tablet.draw, love.graphics) and depth == 0, 'pile rendue malgre la panne')

H.done('tablette')
