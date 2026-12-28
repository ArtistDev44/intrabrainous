local H = require('harness')
local c = H.config
local controller, p, w = H.setup()
local state = controller.state
local function drone() return state.drone end

-- entrer, sortir
H.run(controller, 0.1)
H.check(controller.keyPress('n'), 'N consomme')
H.eq(drone().status, 'flying', 'en vol')
H.eq(p.state.id, 'player_viewing_camera', 'Dead Signal verra une camera')
local e = { p.state:getExposurePosition() }
H.check(#e == 4 and e[1] <= 1 and e[4] <= 1, 'exposition : quatre fractions d ecran pour le shader')
H.check(p.state.camX == nil, 'la vue repart du drone, pas du coin de la carte')
H.eq(p.state:save().id, 'player_main_state', 'sauvegarde sans etat du mod')
H.check(controller.keyPress('r'), 'recharger sans effet en vol')
H.check(not controller.keyPress('w'), 'direction laissee au jeu')
H.check(not controller.keyPress('escape'), 'echap laisse au jeu')
H.held.d = true H.run(controller, 1) H.held.d = false
H.check(drone().x > 420 and p.x == 320, 'le drone vole, Sean reste')
H.check(math.abs(drone().battery - 119) < 0.1, 'batterie')
controller.keyPress('n')
H.eq(drone().status, 'landed', 'pose')
H.eq(p.state.id, 'player_main_state', 'retour a Sean')
H.eq(p:getStateObject('mod_drone_view').id, 'mod_drone_view', 'id rendu')
H.check(H.cameraLeft, 'sortie de camera du jeu appelee')
-- reprendre
H.check(not controller.keyPress('e'), 'trop loin pour ramasser')
p.x, p.y = drone().x, drone().y
H.check(controller.keyPress('e'), 'ramasse')
H.eq(drone().status, 'stowed', 'range')

-- refus
p.weapons.mod_drone = nil
H.check(not controller.keyPress('n'), 'non equipe : touche laissee')
p.weapons.mod_drone = {}
H.scene = true controller.keyPress('n') H.eq(drone().status, 'stowed', 'pas en cinematique') H.scene = nil
p.state = { id = 'player_grabbing_body' } controller.keyPress('n')
H.eq(drone().status, 'stowed', 'pas les mains prises')
p:returnToNormal()
H.advance(1)
H.check(not controller.keyPress('n'), 'en pause : rien')
H.run(controller, 0.1)

-- autre etat de depart (carte particuliere), jamais le mannequin
p.startState = 'player_other' p.state = { id = 'player_other' }
H.check(controller.keyPress('n') and drone().status == 'flying', 'etat de depart du personnage')
p:returnToNormal() drone().status = 'stowed'
p.startState = 'player_dummy' p.state = { id = 'player_dummy' } controller.keyPress('n')
H.eq(drone().status, 'stowed', 'pas depuis le mannequin')
p.startState = nil p:returnToNormal()

-- N demandee par un autre mod : J
local boot, texts = require('scripts/bootstrap'), require('localization/texts')
keyBinding.assignedKeys.n, keyBinding.bound[controller.COMMAND] = nil, nil
keyBinding.DEFAULT_KEYS = { toSpecial = 'n' }
boot.bindKey(controller, texts)
H.eq(keyBinding.bound[controller.COMMAND], 'j', 'touche de repli')
keyBinding.assignedKeys.j, keyBinding.bound[controller.COMMAND] = nil, nil
keyBinding.DEFAULT_KEYS = {}
boot.bindKey(controller, texts)

-- degat : retour force
controller.keyPress('n') p:returnToNormal()
H.eq(drone().status, 'landed', 'un degat pose le drone')
drone().status = 'stowed'

-- batterie
controller.keyPress('n') drone().battery = 0.5 H.run(controller, 1)
H.eq(drone().status, 'fallen', 'batterie vide : tombe')
H.eq(p.state.id, 'player_main_state', 'retour')
p.x = drone().x - 100
H.check(controller.keyPress('n') and drone().status == 'fallen', 'pas de redecollage')
p.x, p.y = drone().x, drone().y controller.pickUp()
H.check(drone().battery >= 0.2 * c.battery - 1e-9, '20 % au ramassage')

-- portee
p.x, p.y = 320, 240 drone().battery = 120
controller.keyPress('n') p.x = drone().x + c.range + 50
H.run(controller, 2.5) H.eq(drone().status, 'flying', 'delai de 3 s')
H.run(controller, 1) H.eq(drone().status, 'fallen', 'signal perdu')

-- molette, chiffres, manette
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
controller.wheel(-1) H.eq(drone().action, 2, 'molette')
controller.keyPress('4') H.eq(drone().action, 4, 'touche 4')
controller.padPress('rightshoulder') H.check(state.wheel, 'epaule : ouvre la roue')
controller.padRelease('rightshoulder') H.eq(drone().action, 2, 'epaule, appui bref : capacite precedente')
controller.select(4) controller.wheel(-1) controller.wheel(-1) controller.wheel(-1) controller.wheel(-1)
H.eq(drone().action, 1, 'la molette fait le tour des sept capacites')
controller.padPress('b') H.eq(drone().status, 'landed', 'B revient')

-- attaque synchronisee au curseur : deux infectes et un humain
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
local x, y = drone().x, drone().y
local z = H.npc(x + 100, y, 'ds_zombie_normal') z.viewAngle = 0
local x2 = H.npc(x, y + 110, 'ds_zombie_exploder') x2.viewAngle = math.pi / 2
local guard = H.npc(x - 120, y + 10, 'goon') guard.viewAngle = math.pi
controller.keyPress('3')
for _, n in ipairs({ z, x2, guard }) do
	H.mouseX, H.mouseY = n.x, n.y
	H.run(controller, 0.1)
	H.eq(state.hover, n, 'survol')
	controller.mouseClick(2)
end
H.eq(#drone().targets, 3, 'trois cibles')
controller.mouseClick(2) H.eq(#drone().targets, 2, 'second clic : retiree')
controller.mouseClick(2)
controller.mouseClick(1)
H.run(controller, 0.2) H.eq(drone().ammo, 6, 'armement')
H.run(controller, 0.4)
H.eq(drone().electro, 0, 'trois decharges')
H.eq(drone().ammo, 6, 'les cartouches ne servent pas a l electrocution')
H.check(z.dead and x2.dead and guard.ko and not guard.dead, 'frappes : tues et assomme')
H.eq(x2.taken[1].kind, 'melee', 'explosif : melee, donc desamorce')
H.check(x2.taken[1].by == p and x2.taken[1].inflictor == nil, 'attaquant Sean, sans projectile')

-- tank immobilise sans degat
local tank = H.npc(x + 90, y - 60, 'ds_zombie_tank')
H.run(controller, 3)
drone().electro = 1
H.mouseX, H.mouseY = tank.x, tank.y H.run(controller, 0.1)
controller.mouseClick(2) controller.mouseClick(1) H.run(controller, 0.6)
H.check(#tank.taken == 0 and tank.held, 'tank immobilise')

-- bombe : tue, abime le tank, Sean protege par les murs
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
x, y = drone().x, drone().y
z = H.npc(x + 100, y, 'ds_zombie_sprinter') tank = H.npc(x + 110, y + 20, 'ds_zombie_tank')
p.x, p.y = x + 60, y + 60
controller.keyPress('4')
H.mouseX, H.mouseY = z.x, z.y H.run(controller, 0.1)
controller.mouseClick(2) controller.mouseClick(1) H.run(controller, 1.6)
H.check(z.dead and not tank.dead and tank.taken[1].amount == 100, 'bombe')
H.eq(p.taken, 50, 'Sean dans le rayon')
H.eq(drone().ammo, 4, 'deux cartouches')
H.run(controller, 6)
controller.mouseClick(1) H.run(controller, 1.2)
H.eq(drone().status, 'destroyed', 'bombe sous le drone : detruit')
H.check(not controller.enter(), 'un seul drone par partie')

-- distraction : attire les calmes, pas les chasseurs
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
local calm = H.npc(drone().x + 300, drone().y, 'ds_zombie_normal')
local hunter = H.npc(drone().x + 310, drone().y, 'ds_zombie_normal') hunter.alert = 4
controller.keyPress('2') controller.mouseClick(1) H.run(controller, 0.2)
H.check(calm.sight and calm.suspicion > 0, 'attire')
H.check(not hunter.sight and hunter.suspicion == 0, 'chasseur inchange')
H.eq(drone().ammo, 5, 'une cartouche')
H.run(controller, 9) H.eq(state.beacon, nil, 'balise eteinte apres 8 s')

-- reperage puis perte au contact
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
local foe = H.npc(drone().x + 60, drone().y, 'ds_zombie_normal') foe.viewAngle = math.pi
H.run(controller, 1) H.eq(drone().status, 'flying', 'pas encore')
H.run(controller, 0.7) H.eq(state.word, 'spotted', 'repere en 1,5 s')
p.x = drone().x - 200 -- joueur loin : le coup du jeu peut servir d elan
foe.x = drone().x + 20 H.run(controller, 0.4)
H.eq(drone().status, 'flying', 'elan : le temps de fuir')
H.run(controller, 0.5)
H.eq(drone().status, 'destroyed', 'coup d un infecte : detruit')
H.eq(state.notice.key, 'shot', 'message')
H.eq(#controller.spotted(), 1, 'ennemi memorise 15 s')
H.check(foe.swung, 'elan de Dead Signal demande')
H.check(not controller.enter(), 'plus de drone pour la mission')
H.advance(16) H.eq(#controller.spotted(), 0, 'puis oublie')
p.x, p.y = drone().x, drone().y
H.check(not controller.pickUp(), 'pas de ramassage')
local battery0 = drone().battery H.run(controller, 2)
H.eq(drone().battery, battery0, 'pas de recharge')
local kept = controller.save()
controller.reset() controller.load(kept) H.run(controller, 0.1)
H.eq(drone().status, 'destroyed', 'reprise : toujours detruit')

-- fuir pendant l'elan
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
foe = H.npc(drone().x + 20, drone().y, 'ds_zombie_normal') foe.viewAngle = math.pi
H.run(controller, 0.3) H.held.a = true H.run(controller, 1) H.held.a = false
H.eq(drone().status, 'flying', 'hors de portee a temps')
H.eq(next(state.attacks), nil, 'elan abandonne')

-- garde arme : reaction, premier tir a cote, puis touche
local random = math.random
math.random = function(a, b) if a then return random(a, b) end return 0 end
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
local gunman = H.npc(drone().x + 150, drone().y) gunman.viewAngle = math.pi
gunman.gun = { magSize = 30, fireSound = 'ak_fire' }
local bystander = H.npc(drone().x - 300, drone().y)
H.run(controller, 0.7)
H.check(drone().status == 'flying' and #H.sounds > 0 and not gunman.fired, 'temps de reaction')
H.run(controller, 0.4)
H.eq(drone().status, 'flying', 'premier tir : a cote')
local heard = false for _, n in ipairs(H.sounds) do heard = heard or n == 'ak_fire' end
H.check(heard, 'tir sonore')
H.check(bystander.alerted and gunman.alerted, 'alerte autour du drone')
H.eq(bystander.sight[1], drone().x, 'fouille la ou le drone a ete vu')
H.check(bystander.sight[2] == drone().y and drone().y ~= p.y, 'jamais la position du joueur')
H.run(controller, 1)
H.eq(drone().status, 'destroyed', 'tir au but : detruit')
H.eq(p.taken, 0, 'le joueur n est pas touche')

-- cracheur : jet a distance ; l'alerte ne touche pas les zombies qui courent au joueur
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
local spitter = H.npc(drone().x + 180, drone().y, 'ds_zombie_spitter') spitter.viewAngle = math.pi
local runner = H.npc(drone().x - 200, drone().y, 'ds_zombie_normal') runner.__dsSenses = false
H.run(controller, 1)
H.check(drone().status == 'flying' and #state.spits == 1, 'jet en vol')
H.run(controller, 1)
H.eq(drone().status, 'destroyed', 'jet : detruit')
H.check(not runner.alerted and not runner.sight, 'zombie en chasse laisse tel quel')

-- boss : allonge plus grande
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
local boss = H.npc(drone().x + 55, drone().y, 'ds_zombie_boss_boucher') boss.viewAngle = math.pi
H.run(controller, 1.2)
H.eq(drone().status, 'destroyed', 'boss')
math.random = random

-- briser une vitre et entrer
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
for row = 0, H.H - 1 do H.wall(10, row, 1) end
drone().x, drone().y = 150, 104 H.wall(10, 6, 8) state.map = nil
local listener = H.npc(400, 100, 'ds_zombie_normal')
local battery = drone().battery
H.check(controller.keyPress('e') and H.broken, 'vitre brisee')
H.eq(H.grid:getWallID(6 * H.W + 10), 9, 'mur change')
H.check(math.abs(battery - drone().battery - 5) < 1e-6 and drone().ammo == 6, '5 s de batterie, pas de cartouche')
H.check(listener.sight, 'le bruit alerte')
H.held.d = true H.run(controller, 1) H.held.d = false
H.check(drone().x > 200, 'a l interieur')

-- sauvegarde et rechargement
controller.keyPress('n') drone().ammo = 2
local saved = controller.save()
controller.reset() controller.load(saved) H.run(controller, 0.1)
H.check(drone().ammo == 2 and drone().status == 'landed', 'relu avec la partie')
controller.hardReset() H.run(controller, 0.1)
H.eq(drone().ammo, 6, 'nouvelle partie')
-- commandes : clic droit choisit et retire, clic gauche elimine ; au clavier de meme
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
local mark = H.npc(drone().x + 80, drone().y, 'ds_zombie_normal') mark.viewAngle = 0
controller.keyPress('3') H.mouseX, H.mouseY = mark.x, mark.y H.run(controller, 0.1)
controller.mouseClick(2) H.eq(#drone().targets, 1, 'clic droit : choisie')
controller.mouseClick(2) H.eq(#drone().targets, 0, 'clic droit : retiree')
controller.mouseClick(1) H.run(controller, 0.6) H.check(not mark.dead, 'clic gauche sans cible : rien')
controller.mouseClick(2) controller.mouseClick(1)
H.check(state.zap, 'arc amorce des l ordre')
H.run(controller, 0.6)
H.check(mark.dead and state.zap and state.zap.cords[1] == mark, 'arcs vers la cible foudroyee')
H.held.d = true H.run(controller, 1.5) H.held.d = false
H.check(state.zap and state.zap.cord <= 0, 'gresillement qui suit le drone apres le tir')
H.run(controller, 3) H.eq(state.zap, nil, 'puis fini')

-- manette : gachette gauche vise, droite attaque, stick gauche enfonce = silencieux
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
mark = H.npc(drone().x + 80, drone().y, 'ds_zombie_normal') mark.viewAngle = 0
local trigger, pressed = {}, {}
love.joystick.getJoysticks = function() return { {
	getGamepadAxis = function(_, a) return trigger[a] or 0 end,
	isGamepadDown = function(_, b) return pressed[b] == true end } } end
controller.keyPress('3') H.mouseX, H.mouseY = mark.x, mark.y H.run(controller, 0.1)
trigger.triggerleft = 1 H.run(controller, 0.5)
H.eq(#drone().targets, 1, 'gachette gauche : choisie, une seule fois')
H.check(not state.silent, 'gachette gauche : plus de vol silencieux')
trigger.triggerleft = 0 trigger.triggerright = 1 H.run(controller, 0.6)
H.check(mark.dead, 'gachette droite : attaque')
trigger.triggerright = 0 trigger.leftx = 0.4 H.run(controller, 0.1)
H.check(state.silent and not state.fast, 'stick a peine pousse : silencieux')
trigger.leftx = 1 H.run(controller, 0.1) H.check(not state.silent and not state.fast, 'stick pousse : normal')
pressed.leftstick = true H.run(controller, 0.1) H.check(state.fast, 'stick enfonce : rapide')
love.joystick.getJoysticks = function() return {} end

-- abattu en vol : explosion, la vue reste un instant dessus, aucun degat
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
mark = H.npc(drone().x + 60, drone().y, 'ds_zombie_normal') mark.viewAngle = math.pi
p.x = drone().x - 200
H.run(controller, 1.7) mark.x = drone().x + 20 H.run(controller, 1.0)
H.eq(drone().status, 'destroyed', 'abattu')
H.check(state.crash and p.state.id == 'player_viewing_camera', 'vue sur l explosion')
local boomed = false for _, e in ipairs(state.effects) do boomed = boomed or e.kind == 'blast' end
H.check(boomed, 'sans le moteur du jeu : souffle dessine')
H.check(controller.mouseClick(1) and controller.keyPress('r'), 'commandes ignorees pendant l explosion')
H.check(#mark.taken == 0 and p.taken == 0, 'aucun degat')
H.run(controller, 1.2)
H.check(not state.crash and p.state.id == 'player_main_state', 'retour au personnage')
-- drone au sol : N a cote le recupere, plus loin il decolle ; la touche stationnaire
-- le fait redecoller sur place ; les obstacles sont dits
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
H.run(controller, 0.1) controller.keyPress('n')
p.x, p.y = drone().x, drone().y
H.check(controller.ground() and controller.ground().fly, 'a portee, peut redecoller')
H.check(controller.keyPress('h') and drone().status == 'flying', 'touche stationnaire : redecolle')
controller.keyPress('n') controller.keyPress('n')
H.eq(drone().status, 'stowed', 'N a cote : recupere')
controller.keyPress('n') controller.keyPress('n') p.x = drone().x - 100
H.eq(controller.ground(), nil, 'hors de portee : pas d invite')
H.check(not controller.keyPress('h'), 'touche stationnaire laissee au jeu')
controller.keyPress('n') H.eq(drone().status, 'flying', 'N loin : pilote')
controller.keyPress('n')
p.x, p.y = drone().x, drone().y
p:setState({ id = 'occupe' })
H.eq(controller.ground().why, 'busy', 'mains occupees')
controller.keyPress('n')
H.check(drone().status == 'landed' and state.notice.key == 'busy', 'raison affichee')
-- le jeu retire tous les etats (redemarrage, chargement, menu) : en vol et en stationnaire
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
local view = p.state
H.check(pcall(view.onLeave, view, nil), 'etat retire en vol sans erreur')
H.eq(drone().status, 'landed', 'le drone est pose')
p.state = p:getStateObject('player_main_state')
controller.keyPress('n') controller.keyPress('n') controller.hover()
H.check(pcall(view.onLeave, view, nil) and drone().status == 'hover', 'retire en stationnaire')
controller.reset() H.check(pcall(view.onLeave, view, nil), 'apres la remise a zero')
-- lancement : la tablette d'abord, puis le drone, puis la vue ; interrompu, rien ne reste
controller, p, w = H.setup() H.run(controller, 0.1)
c.launchTime, c.stowTime = 1.1, 0.6
H.check(controller.keyPress('n'), 'N lance')
H.check(state.launch and drone().status == 'stowed' and p.state.id == 'player_main_state', 'pas encore en vol')
H.eq(p.avatar.cur[2], 'mine_place', 'tablette en main')
H.run(controller, 0.6) H.check(state.launch and state.launch.spun, 'le drone s eleve')
H.run(controller, 0.6)
H.check(drone().status == 'flying' and p.state.id == 'player_viewing_camera' and not state.launch, 'vue au drone en 1,2 s')
controller.hover()
-- a portee, en l'air : la touche stationnaire reprend le pilotage, N le range
p.x, p.y = drone().x + 10, drone().y
H.check(controller.ground() and controller.ground().fly, 'a portee en vol stationnaire')
H.check(controller.keyPress('h') and drone().status == 'flying', 'H a portee : reprendre')
controller.hover()
H.check(controller.keyPress('n') and state.stow, 'N a portee : recuperation')
H.run(controller, 0.7)
H.check(drone().status == 'stowed' and not state.stow and p.avatar.cur[2] == 'aim', 'range, tablette posee')
-- interruptions
for i, cut in ipairs({ function() p.taken = p.taken + 1 end, function() p.dead = true end,
	function() H.scene = {} end, function() p.x = p.x + 60 end, function() controller.keyPress('n') end }) do
	controller, p, w = H.setup() H.scene = nil
	H.run(controller, 0.1) controller.keyPress('n') H.run(controller, 0.3)
	cut() H.run(controller, 1.5)
	H.check(not state.launch and drone().status == 'stowed' and p.state.id == 'player_main_state', 'lancement interrompu ' .. i)
	H.check(p.dead or p.avatar.cur[2] ~= 'mine_place', 'tablette rendue ' .. i)
end
H.scene = nil
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
H.newWorld() H.run(controller, 1.5)
H.check(not state.launch and drone().status == 'stowed', 'changement de carte pendant le lancement')
c.launchTime, c.stowTime = 0, 0
-- le tireur : en joue, son vrai tir, a cote quand il rate ; jamais avec quelqu'un dans l'axe
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
p.x, p.y = drone().x, drone().y - 300
local man = H.npc(drone().x + 150, drone().y) man.viewAngle = math.pi
local fired, angles, anim = 0, {}, nil
man.gun = { magSize = 10, mag = 10, applyFireCooldown = function(self) self.cooled = true end }
man.aimAnimation, man.avatar = 'aim_ak', { setAnimation = function(_, id) anim = id end }
function man:getCanFireWeapon() return true end
function man:fireWeapon() fired = fired + 1 angles[fired] = self:getViewAngle() end
function man:goToAimAnimation() anim = 'repos' end
H.run(controller, 0.3)
H.check(anim == 'aim_ak' and man.said == 'swear_startled', 'il met en joue et reagit')
H.run(controller, 1)
H.check(fired >= 1 and man.gun.cooled, 'vrai tir du jeu')
H.check(angles[1] and math.abs(angles[1] - 180) >= 4.9, 'premier tir a cote')
H.check(math.abs(man:getViewAngle() - 180) < 0.1, 'orientation rendue')
H.check(state.alerted[man], 'marque d alerte')
man.x = man.x + 2000 H.run(controller, 0.2)
H.check(anim == 'repos' and not state.attacks[man], 'arme baissee hors de portee')
controller, p, w = H.setup() H.run(controller, 0.1) controller.keyPress('n')
p.x, p.y = drone().x - 100, drone().y
man = H.npc(drone().x + 150, drone().y) man.viewAngle = math.pi man.gun = { magSize = 10, mag = 10 }
fired = 0 function man:fireWeapon() fired = fired + 1 end
H.run(controller, 3)
H.check(fired == 0 and p.taken == 0 and drone().status == 'destroyed', 'joueur dans l axe : aucune balle reelle')
-- essai du menu Debug (game.modDrone) : décolle puis est abattu ; détruit, il est remis à neuf
controller, p, w = H.setup() state = controller.state H.run(controller, 0.1)
for turn = 1, 2 do
	H.check(controller.crashTest(), 'essai accepte')
	H.eq(state.drone.status, 'flying', 'en vol')
	H.run(controller, 3)
	H.eq(state.drone.status, 'destroyed', 'abattu')
end
p.weapons.mod_drone = nil
local ok, why = controller.crashTest()
H.check(not ok and why == 'equip', 'non equipe : dit pourquoi')
H.done('controleur')
