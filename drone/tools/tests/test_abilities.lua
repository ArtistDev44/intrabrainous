-- Les capacités ajoutées au drone : piratage, accroche, électrocution armée, cocktail.
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
package.path = DRONE_FILES .. '/../tools/tests/?.lua;' .. package.path
require('harness')
local c = H.config
local rules = require('scripts/rules')
local abilities = require('scripts/abilities')
weapons = { TYPES = { GADGET = 'gadget' } }

local controller, p, w, state
local function drone() return state.drone end
local function setup(action)
	controller, p, w = H.setup()
	state = controller.state
	H.run(controller, 0.1) controller.keyPress('n')
	if action then controller.select(action) end
end
local ELECTRO, HACK, PERCH, MOLOTOV = 3, 5, 6, 7

local function lamp(x, y, class)
	local o = { class = class or 'ceiling_lamp', x = x, y = y, powered = true, enabled = true, lightCaster = {} }
	function o:getCenter() return self.x, self.y end
	function o:disrupt() self.disrupted, self.disruptTime = true, 15 end
	function o:setDisruptTime(t) self.disruptTime = t end
	table.insert(w.objects, o)
	state.devices = nil
	return o
end

-- choix au clavier : 5, 6 (touches d'arme du jeu) et 7
setup()
controller.keyPress('5') H.eq(drone().action, HACK, 'touche 5')
controller.keyPress('6') H.eq(drone().action, PERCH, 'touche 6')
controller.keyPress('7') H.eq(drone().action, MOLOTOV, 'touche 7')
keyBinding.assignedKeys['7'] = 'autre' controller.select(1)
controller.keyPress('7') H.eq(drone().action, 1, '7 prise par une commande : laissee')
keyBinding.assignedKeys['7'] = nil

-- piratage : viser, rester a 3 m 2 s
setup(HACK)
local light = lamp(drone().x + 60, drone().y)
H.mouseX, H.mouseY = 0, 0 H.run(controller, 0.1) controller.mouseClick(1)
H.check(not state.hacking and state.notice.key == 'device', 'rien sous le curseur')
H.mouseX, H.mouseY = light.x, light.y H.run(controller, 0.1) controller.mouseClick(1)
H.check(state.hacking, 'piratage commence')
H.run(controller, 1.5) H.check(not light.disrupted and drone().hack == 3, 'pas avant 2 s')
H.run(controller, 0.7)
H.check(light.disrupted and light.disruptTime == 20 and drone().hack == 2 and not state.hacking, 'lampe coupee 20 s')
H.run(controller, 1.2) controller.mouseClick(1)
H.check(not state.hacking and state.notice.key == 'deviceoff' and drone().hack == 2, 'deja en panne : refus')
local cam = lamp(drone().x + 70, drone().y + 20, 'security_camera') cam.lightCaster, cam.powered = nil, nil
state.devices = nil
H.mouseX, H.mouseY = cam.x, cam.y H.run(controller, 0.1) controller.mouseClick(1)
H.run(controller, 1) H.held.a = true H.run(controller, 1.2) H.held.a = false
H.check(not cam.disrupted and drone().hack == 2 and not state.hacking, 'eloigne avant la fin : rien de depense')
H.eq(state.notice.key, 'hacklost', 'annonce')
local far = lamp(drone().x + 200, drone().y)
H.mouseX, H.mouseY = far.x, far.y H.run(controller, 0.1) controller.mouseClick(1)
H.check(not state.hacking and state.notice.key == 'far', 'trop loin')
for _, field in ipairs({ 'broken', 'off', 'unpowered' }) do
	local o = lamp(drone().x, drone().y)
	if field == 'broken' then o.broken = true elseif field == 'off' then o.enabled = false else o.powered = false end
	H.check(not abilities.usable(o), 'refusee : ' .. field)
end
-- le jeu plante dans disrupt : ni plantage, ni charge
w.objects = {}
local bad = lamp(drone().x + 40, drone().y) function bad:disrupt() error('moteur') end
drone().hack = 2 state.devices = nil
H.mouseX, H.mouseY = bad.x, bad.y H.run(controller, 0.1) controller.mouseClick(1)
H.check(pcall(H.run, controller, 2.3), 'appareil defaillant : pas de plantage')
H.eq(drone().hack, 2, 'charge gardee')

-- accroche : un mur a 1 m au plus
setup(PERCH)
controller.mouseClick(1)
H.check(drone().status == 'flying' and state.notice.key == 'nowall', 'pas de mur : refus au clic')
for row = 0, H.H - 1 do H.wall(24, row, 1) end
state.map = nil
drone().x, drone().y = 360, 240
controller.mouseClick(1)
H.check(drone().status == 'hover' and drone().perch and p.state.id == 'player_main_state', 'accroche, personnage rendu')
H.check(drone().x > 370 and drone().x <= 384 - c.radius, 'contre le mur')
H.run(controller, 1.1) -- le temps de s'accrocher
local close = H.npc(drone().x - 20, drone().y, 'ds_zombie_normal') close.viewAngle = 0
H.run(controller, 3)
H.check(drone().status == 'hover' and not next(state.attacks), 'aucun coup ne l atteint')
H.check(not close.sight or close.viewAngle == 0, 'muet')
local spotted = controller.spotted()
H.eq(#spotted, 1, 'marque l ennemi a 12 m')
close.x = 600 H.run(controller, 2) H.eq(#controller.spotted(), 1, 'garde 2 s apres l avoir perdu')
H.run(controller, 1.5) H.eq(#controller.spotted(), 0, 'oublie apres 3 s')
local b0 = drone().battery H.run(controller, 10)
H.check(math.abs(b0 - drone().battery - 10 * c.perchDrain) < 0.2, 'batterie : 10 min')
w.npcs = {}
local gunman = H.npc(drone().x - 150, drone().y) gunman.viewAngle = 0 gunman.gun = { magSize = 10 }
H.run(controller, 5) H.check(drone().status == 'hover' and not next(state.attacks), 'tireur a plus de 2 m : rien')
gunman.x = drone().x - 50
H.run(controller, 1.8) H.check(drone().status == 'hover', 'a 2 m : 2 s de reaction')
math.randomseed(3) H.run(controller, 10)
H.eq(drone().status, 'destroyed', 'a 2 m il peut l abattre')
-- la touche stationnaire accroche aussi ; la reprise en main decroche
setup(PERCH)
for row = 0, H.H - 1 do H.wall(24, row, 1) end
state.map = nil drone().x, drone().y = 360, 240
controller.keyPress('h') H.check(drone().perch, 'H pres du mur : accroche')
p.x = 100 controller.keyPress('h') H.check(drone().route and not drone().perch, 'rappel : decroche')
controller.keyPress('n') H.check(drone().status == 'flying' and not drone().perch, 'repris')
setup(PERCH) controller.keyPress('h')
H.check(drone().status == 'hover' and not drone().perch, 'H sans mur : stationnaire ordinaire')

-- electrocution armee : des cibles, le stationnaire, puis le tir du personnage
local gun = { type = 'rifle', magSize = 30 }
local function arm(gap)
	setup(ELECTRO)
	local foe = H.npc(drone().x + gap, drone().y, 'ds_zombie_normal') foe.viewAngle = 0
	H.mouseX, H.mouseY = foe.x, foe.y H.run(controller, 0.1) controller.mouseClick(2)
	controller.keyPress('h')
	return foe
end
local foe = arm(100)
H.check(drone().sync and drone().sync[1] == foe and state.notice.key == 'armed', 'arme')
controller.onShot({ type = 'gadget', magSize = 0 }) controller.onShot({ type = 'gadget', magSize = 2 })
H.run(controller, 1) H.check(not foe.dead and drone().electro == 3, 'un gadget ne declenche pas')
controller.onShot(gun) H.run(controller, 0.2) H.check(not foe.dead, 'pas avant 0,3 s')
H.run(controller, 0.3)
H.check(foe.dead and drone().electro == 2 and not drone().sync and state.zap, 'decharge au tir')
H.eq(foe.taken[1].kind, 'melee', 'memes effets que l electrocution')
controller.onShot(gun) H.run(controller, 0.5) H.eq(drone().electro, 2, 'desarme apres la frappe')
foe = arm(100) foe.x = drone().x + 260
controller.onShot(gun) H.run(controller, 0.5)
H.check(not foe.dead and drone().electro == 3 and drone().sync, 'hors de portee : rien, reste arme')
foe.x = drone().x + 100 for row = 0, H.H - 1 do H.wall(22, row, 1) end state.map = nil
controller.onShot(gun) H.run(controller, 0.5)
H.check(not foe.dead and drone().electro == 3, 'derriere un mur : rien')
foe.dead = true H.run(controller, 0.1)
H.check(not drone().sync and state.notice.key == 'disarmed', 'cible morte : desarme')
-- discret et gourmand tant qu'il est arme
foe = arm(150) foe.viewAngle = math.pi
local b1 = drone().battery H.run(controller, 2)
H.check(not foe.sight, 'arme : pas entendu a 150 px')
H.check(math.abs(b1 - drone().battery - 2 * c.syncDrain) < 0.2, 'arme : batterie 1,5 fois plus vite')
p.x, p.y = drone().x, drone().y controller.keyPress('n') H.run(controller, 0.1)
H.check(drone().status == 'stowed' and not drone().sync, 'recupere : desarme')
-- sans cible choisie, ou avec une autre capacite : stationnaire ordinaire
setup(ELECTRO) controller.keyPress('h') H.check(not drone().sync and state.notice.key == 'hover', 'rien d arme')

-- cocktail : 2 en reserve, lent et bruyant tant qu'il est emporte
local lit = {}
local real = abilities.ignite
abilities.ignite = function(x, y, who) lit[#lit + 1] = { x, y, who } return true end
setup()
H.held.d = true local x0 = drone().x H.run(controller, 1) local light1 = drone().x - x0
controller.select(MOLOTOV) x0 = drone().x H.run(controller, 1) local heavy = drone().x - x0 H.held.d = false
H.check(math.abs(light1 - c.speed) < 6 and math.abs(heavy - c.heavy.speed) < 6, 'alourdi')
local ear = H.npc(drone().x - 200, drone().y, 'ds_zombie_normal') ear.viewAngle = 0
H.run(controller, 1.2) H.check(ear.sight, 'entendu a 6 m : bruyant')
w.npcs = {}
controller.mouseClick(1)
H.check(drone().molotov == 1 and #state.cocktails == 1 and #lit == 0, 'largue')
H.run(controller, 0.6) H.check(#lit == 1 and lit[1][3] == p and drone().ammo == 6, 'feu apres 0,5 s')
controller.mouseClick(1) H.eq(drone().molotov, 1, 'delai de 5 s')
H.run(controller, 5) controller.mouseClick(1) H.run(controller, 1)
H.check(drone().molotov == 0 and #lit == 2, 'deux cocktails')
H.run(controller, 5) controller.mouseClick(1) H.check(state.notice.key == 'ammo' and #lit == 2, 'plus de cocktail')
drone().x = 200
H.held.d = true x0 = drone().x H.run(controller, 1) H.held.d = false
H.check(math.abs(drone().x - x0 - c.speed) < 6, 'vide : de nouveau leger')
abilities.ignite = function() return false end
drone().molotov = 1 controller.mouseClick(1) H.run(controller, 0.6)
H.check(drone().molotov == 1 and state.notice.key == 'nofire', 'refus du jeu : cocktail rendu')
abilities.ignite = real
-- objects.create absent ou en panne : pas de plantage
setup(MOLOTOV) controller.mouseClick(1)
H.check(pcall(H.run, controller, 0.6) and drone().molotov == 2, 'moteur sans feu : pas de plantage')

-- sauvegarde : charges et capacite
setup(HACK) drone().hack, drone().electro, drone().molotov = 1, 2, 0
local saved = controller.save() controller.reset() controller.load(saved) H.run(controller, 0.1)
H.check(drone().hack == 1 and drone().electro == 2 and drone().molotov == 0 and drone().action == HACK, 'relu')

-- Le vrai code du jeu (bytecode de _reference) ------------------------------------
local ROOT = DRONE_FILES .. '/../../_reference/game_extracted/'
if not io.open(ROOT .. 'game/objects/molotov_thrown.lua', 'rb') then
	print('  (jeu extrait absent : vrai code non verifie)')
	H.done('capacites')
end

-- signal de tir : le vrai gestionnaire d'evenements, abonne comme le mod le fait
pcall(dofile, ROOT .. 'engine/events.lua') -- finit sur un réglage d'écran absent, après tout défini
H.check(events.fire and events.addDirectReceiver, 'vrai engine/events charge')
playerActor = { EVENTS = { FIRED_WEAPON = events:new() } }
game.EVENTS = { RESET_STARTED = events:new(), RETURNED_TO_MAIN_MENU = events:new() }
local bootstrap = require('scripts/bootstrap')
package.loaded['scripts/state'] = { register = function() end }
package.loaded['scripts/gadget'] = { install = function() return true end }
package.loaded['scripts/sounds'].register = function() end
package.loaded['scripts/draw'] = {}
game.updateDynamicObjects = function() end
local say = print print = function() end
bootstrap.start()
print = say
foe = arm(100)
events:fire(playerActor.EVENTS.FIRED_WEAPON, gun)
H.run(controller, 0.5)
H.check(foe.dead, 'vrai signal de tir : decharge')

-- objets du jeu : le reste du moteur ne fait que noter les appels
local mt = {}
local function stub() return setmetatable({}, mt) end
mt.__index = function(t, k) if type(k) == 'number' then return nil end local v = stub() rawset(t, k, v) return v end
mt.__call = function() return stub() end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow', '__unm' }) do mt[op] = function() return 0 end end
mt.__concat = function() return '' end
mt.__lt = function() return false end
mt.__le = function() return false end
setmetatable(_G, { __index = function(_, k) local v = stub() rawset(_G, k, v) return v end })
table.categorize = table.categorize or function() end
local classes = {}
objects = {
	registerNew = function(data, base)
		data.mtindex = { __index = data }
		if base then data.baseClass = classes[base] or stub() setmetatable(data, classes[base] and classes[base].mtindex or mt) end
		classes[data.class] = data
	end,
	getClassData = function(n) return classes[n] end,
	registerPrefab = function() end,
}
local white = setmetatable({}, mt)
color = setmetatable({}, { __call = function() return white end, __index = function() return white end })
_T = function(_, default) return default end
local keep = require
require = function(n) local ok, m = pcall(keep, n) return ok and m or stub() end
game, sound, noise = stub(), stub(), stub()
local function load(name)
	local ok, err = pcall(dofile, ROOT .. 'game/objects/' .. name .. '.lua')
	H.check(classes[name], name .. ' charge : ' .. tostring(err))
	return classes[name]
end

for _, name in ipairs({ 'ceiling_lamp', 'floor_lamp', 'security_camera' }) do
	local class = load(name)
	local o = setmetatable({ class = name, powered = true, enabled = true, lightCaster = stub(),
		lightBuffer = stub(), booth = false, broken = false, disrupted = false }, class.mtindex)
	if name == 'security_camera' then o.lightCaster, o.powered, o.enabled = nil, nil, nil end
	local ran = abilities.hack(o)
	H.check(ran and o.disrupted == true, name .. ' : vraie panne')
	H.eq(o.disruptTime, c.hackDuration, name .. ' : 20 s')
	H.check(not abilities.usable(o), name .. ' : pas deux fois')
	o.disrupted, o.broken = false, true
	H.check(not abilities.hack(o), name .. ' : cassee, rien')
end

-- le cocktail du mod fait les memes appels, dans le meme ordre, que la bouteille du jeu
local trace
local function note(s) trace[#trace + 1] = s end
local function newFire()
	local f = {}
	for _, m in ipairs({ 'makeRoot', 'setAttacker', 'setPos', 'assignID', 'onSpread', 'onPlacedIntoMap', 'startSpreading' }) do
		f[m] = function() note(m) end
	end
	function f:getSpreadStartPos(x, y) note('getSpreadStartPos') return x, y end
	return f
end
objects.create = function(n) note('create ' .. n) return newFire() end
sound = { playWorld = function(_, n) note('sound ' .. n) end }
noise = { SOUND_TYPES = { GUNFIRE = 2 }, emit = function(_, _, _, radius, _, kind) note('noise ' .. radius .. ' ' .. kind) end }
game = { difficulty = { gunNoiseMultiplier = 1 } }
local molotov = load('molotov_thrown')
local bottle = setmetatable({ thrower = {}, explodeSpreadableClass = molotov.explodeSpreadableClass,
	exploded = false, collContactNormals = false, blastNoise = molotov.blastNoise }, molotov.mtindex)
function bottle:getCenter() return 100, 100 end
trace = {}
local ok, err = pcall(molotov.resolveExplosion, bottle)
H.check(ok, 'vraie explosion : ' .. tostring(err))
local vanilla = table.concat(trace, ', ')
trace = {}
H.check(abilities.ignite(100, 100, {}), 'cocktail allume')
H.eq(table.concat(trace, ', '), vanilla, 'memes appels que le jeu')

-- les méthodes appelées existent dans la vraie classe du feu ou ses parents
local fireSource = assert(io.open(DRONE_FILES .. '/../../_reference/api_dump/game/objects/fire_spreading.lua.txt')):read('*a')
for _, m in ipairs({ 'getSpreadStartPos', 'setPos', 'onPlacedIntoMap', 'startSpreading', 'onSpread', 'setAttacker' }) do
	H.check(fireSource:find("'" .. m .. "'", 1, true), 'fire_spreading.' .. m)
end
local worldSource = assert(io.open(DRONE_FILES .. '/../../_reference/api_dump/game/world/world.lua.txt')):read('*a')
H.check(worldSource:find("'getObjectsByClass'", 1, true), 'world.getObjectsByClass')
H.done('capacites')
