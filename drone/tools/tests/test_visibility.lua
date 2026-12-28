-- Quand le drone est visible et quand il agit : un cas par fuite ; vol rapide et lancement.
local H = require('harness')
local c = H.config
local controller, p, w, state
local rules = require('scripts/rules')
local function drone() return state.drone end
local scene, dialogue = false, false
cutscene = { state = { getCutscene = function() return scene or H.scene end } }
dialogueHandler = { isActive = function() return dialogue end }

local function fresh()
	scene, dialogue = false, false
	controller, p, w = H.setup()
	state = controller.state
	H.run(controller, 0.1)
end
local function fly()
	fresh()
	c.launchTime = 0
	controller.keyPress('n')
	H.run(controller, 0.1)
end
local launchTime, before = 1.3, c.launchTime

-- Cinématique, dialogue, mort : aucune commande ne sert au drone, aucune attaque.
for name, cut in pairs({ cinematique = function() scene = true end, dialogue = function() dialogue = true end,
	mort = function() p.dead = true end }) do
	fly()
	controller.select(3)
	local electro, battery = drone().electro, drone().battery
	cut()
	controller.attack() controller.click()
	H.check(not controller.breakGlass(), name .. ' : pas de vitre')
	for _, key in ipairs({ 'n', 'h', 'e', '3', 't', 'lshift' }) do
		H.check(not controller.keyPress(key), name .. ' : touche ' .. key .. ' au jeu')
	end
	H.check(not controller.mouseClick(1) and not controller.mouseClick(2), name .. ' : souris au jeu')
	H.check(not controller.wheel(1), name .. ' : molette au jeu')
	H.check(not controller.padPress('a') and not controller.padPress('y'), name .. ' : manette au jeu')
	H.check(not controller.wheelFirst.handleKeyPress(nil, 't'), name .. ' : roue refusee')
	H.check(state.beacon == nil and state.wheel == nil and drone().electro == electro, name .. ' : rien ne part')
	H.run(controller, 0.2)
	H.check(drone().status ~= 'flying', name .. ' : le pilotage cesse')
end

-- Gâchette tenue pendant une scène : pas d'attaque à sa fin.
fly()
local trigger = {}
love.joystick.getJoysticks = function() return { {
	getGamepadAxis = function(_, a) return trigger[a] or 0 end, isGamepadDown = function() return false end } } end
controller.select(2) scene = true trigger.triggerright = 1
drone().status = 'hover' H.run(controller, 0.2) scene = false drone().status = 'flying'
state.view = p:getState()
H.run(controller, 0.05)
H.check(state.beacon == nil, 'gachette tenue : rien au retour')
love.joystick.getJoysticks = function() return {} end

-- Sans signal : aucun ordre.
fly() controller.select(2)
drone().outside = 1
controller.attack()
H.eq(state.beacon, nil, 'hors de portee : pas de balise')
drone().outside = nil controller.attack()
H.check(state.beacon, 'revenu : balise')

-- Retiré de l'équipement : ni piles en main, ni attaque armée.
fly() drone().status = 'hover' drone().sync, state.syncShot = { H.npc(drone().x, drone().y, 'ds_zombie_normal') }, 0.1
p.weapons.mod_drone = nil
H.run(controller, 0.5)
H.check(drone().status == 'landed' and not drone().sync and not state.syncShot, 'non equipe : desarme')

-- Décharge armée : pas pendant une cinématique.
fly() controller.select(3)
local mark = H.npc(drone().x + 30, drone().y, 'ds_zombie_normal')
drone().status, drone().sync, state.syncShot = 'hover', { mark }, 0.05
scene = true H.run(controller, 0.3)
H.check(not mark.dead and drone().electro == c.electro, 'cinematique : pas de decharge')

-- Arc amorcé, drone perdu avant la frappe : plus d'arc.
fly() state.zap = { left = 1, cord = 0, cords = {} }
controller.leave('battery')
H.eq(state.zap, nil, 'arc efface')

-- Bombe sous un drone posé qu'on relance : le lancement s'arrête.
fresh() c.launchTime = launchTime
drone().status, drone().x, drone().y, drone().battery = 'landed', 340, 240, 50
H.check(controller.enter() and state.launch, 'relance du drone pose')
drone().status = 'destroyed'
H.run(controller, 0.1)
H.check(not state.launch and drone().status == 'destroyed', 'detruit : plus de lancement')

-- Partie rechargée : rien de la précédente. Sauvegarde : la carte du drone lu.
fresh() c.launchTime = launchTime
controller.enter() state.bombs[1] = { x = 0, y = 0, left = 1 }
controller.load(nil)
H.check(not state.launch and #state.bombs == 0, 'chargement : ni lancement ni bombe')
fresh() H.run(controller, 0.1)
H.world.mapID = 'autre'
game.worldObject = setmetatable({ getMapID = function() return 'nouvelle' end }, { __index = H.world })
H.eq(controller.save().mapID or controller.save().map, 'autre', 'sauvegarde : carte du drone')
game.worldObject = H.world

-- Lancement : éteint au sol devant, puis allumé, puis monte ; rien avant la fin.
fresh() c.launchTime = launchTime
H.check(controller.keyPress('n') and state.launch, 'lancement')
local x, y = state.launch.x, state.launch.y
H.check(x > p.x + 20 and math.abs(y - p.y) < 1, 'pose devant le personnage')
H.sounds = {}
H.run(controller, c.launchDraw - 0.1)
H.check(not state.launch.spun and #H.sounds == 0, 'eteint : ni son de vol ni hélices')
local t = state.launch.t
controller.enter() -- le tir du gadget redemande
H.check(state.launch.t == t, 'le lancement ne repart pas de zero')
controller.attack()
H.check(state.beacon == nil and drone().status == 'stowed', 'pas d attaque avant le vol')
H.run(controller, 1.2)
H.check(drone().status == 'flying' and math.abs(drone().x - x) < 1, 'decolle de la')

-- Sol bouché devant : à côté, jamais derrière le mur.
fresh() c.launchTime = launchTime
for ty = 0, H.H - 1 do H.wall(21, ty, 1) end
controller.keyPress('n')
H.check(state.launch.x < 21 * 16 - 4, 'pas a travers le mur')

-- Vol rapide : Maj maintenue ; plus vite, plus de batterie, plus audible ; le
-- personnage ne court pas (la touche n'est pas laissée au jeu), pas de mur traversé.
local function run(keys)
	fly()
	for _, k in ipairs(keys) do H.held[k] = true end
	local x0, b0 = drone().x, drone().battery
	H.held.d = true H.run(controller, 1) H.held.d = false
	for _, k in ipairs(keys) do H.held[k] = false end
	return drone().x - x0, b0 - drone().battery
end
local normal, used = run({})
local fast, more = run({ 'lshift' })
local slow = run({ 'lctrl' })
H.check(fast > normal * 1.4 and slow < normal * 0.7, 'rapide, normal, silencieux')
H.check(more > used * 1.6, 'le sprint use la batterie')
H.check(controller.keyPress('lshift'), 'Maj prise au jeu en vol')
H.eq(rules.mode('fast'), 'fast', 'allure rapide')
H.check(c.hearRadius.fast > c.hearRadius.normal and c.heavy.hearRadius.fast, 'on l entend de plus loin')
fly() for ty = 0, H.H - 1 do H.wall(24, ty, 1) end
H.held.lshift, H.held.d = true, true H.run(controller, 2) H.held.lshift, H.held.d = false, false
H.check(drone().x < 24 * 16, 'mur tenu a pleine vitesse')

c.launchTime = before
H.done('visibilite')
