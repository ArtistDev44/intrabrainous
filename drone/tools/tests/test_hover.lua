-- Vol stationnaire : le personnage reprend, le drone attire, se vide, se perd, revient.
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
dofile((arg[0]:match('(.*/)') or './') .. 'harness.lua')

local function setup()
	local controller, p, w = H.setup()
	H.run(controller, 0.1)
	controller.keyPress('n')
	controller.keyPress('h')
	return controller, p, w, controller.session()
end

local controller, p, w, d = setup()
H.eq(d.status, 'hover', 'H en vol : stationnaire')
H.eq(p.state.id, 'player_main_state', 'personnage rendu')
H.eq(p.avatar.cur[2], 'aim', 'tablette rangee')
H.check(not controller.keyPress('a'), 'les touches reviennent au jeu')
local before = d.battery
H.run(controller, 2)
H.check(d.battery < before - 1.5, 'batterie consommee')
controller.keyPress('h') -- a portee, N le rangerait
H.eq(d.status, 'flying', 'H a portee : reprendre')
H.eq(p.avatar.cur[2], 'mine_place', 'tablette reprise')

controller, p, w, d = setup()
local z = H.npc(d.x + 200, d.y, 'ds_zombie_normal') z.viewAngle = 0
H.run(controller, 1.2)
H.check(z.sight and z.sight[1] == d.x and z.sight[2] == d.y, 'attire vers le drone, pas vers le joueur')
H.eq(z.turned, 180, 'tourne vers le drone')
local chaser = H.npc(d.x + 100, d.y) chaser.alert = npcAlertnessStates.STATES.COMBAT
H.run(controller, 1.2)
H.check(not chaser.sight and not chaser.turned, 'en chasse : inchange')

controller, p, w, d = setup()
local guard = H.npc(d.x + 100, d.y) guard.viewAngle = math.pi guard.gun = { magSize = 10 }
math.randomseed(1)
H.run(controller, 20)
H.eq(d.status, 'destroyed', 'abattu en stationnaire')
H.eq(controller.state.notice and controller.state.notice.key or 'shot', 'shot', 'annonce')

controller, p, w, d = setup() d.battery = 1 H.run(controller, 1.5)
H.eq(d.status, 'fallen', 'batterie vide : tombe')
controller, p, w, d = setup() p.x = d.x + H.config.range + 50 H.run(controller, 4)
H.eq(d.status, 'fallen', 'hors de portee')

controller, p, w, d = setup()
p.x, p.y = 100, 100
H.check(controller.keyPress('h'), 'H : rappel')
H.check(d.route, 'trajet')
H.run(controller, 3)
H.eq(d.status, 'stowed', 'revenu')
H.check(not controller.keyPress('h'), 'H rendue au jeu ensuite')

-- Un mur : le drone le contourne ; enferme, il reste en place.
controller, p, w, d = setup()
for ty = 0, H.H - 3 do H.wall(15, ty, 1) end
p.x, p.y, d.x, d.y = 100, 100, 400, 100
controller.keyPress('h')
H.run(controller, 10)
H.eq(d.status, 'stowed', 'contourne le mur')
controller, p, w, d = setup()
for ty = 0, H.H - 1 do H.wall(15, ty, 1) end
p.x, p.y, d.x, d.y = 100, 100, 400, 100
controller.keyPress('h')
H.eq(d.route, nil, 'aucun passage')
H.eq(d.status, 'hover', 'reste en l air')

controller, p, w, d = setup()
H.eq(controller.save().status, 'landed', 'sauvegarde : pose')
H.newWorld() H.run(controller, 0.1)
H.eq(controller.session().status, 'stowed', 'nouvelle mission : range')

H.done('stationnaire')
