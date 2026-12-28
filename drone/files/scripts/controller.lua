-- DRONE : relie les règles (rules.lua) au jeu : commandes, vol, actions, pertes.
local config = require('scripts/config')
local rules = require('scripts/rules')
local map = require('scripts/map')
local enemies = require('scripts/enemies')
local sounds_ = require('scripts/sounds')
local texts = require('localization/texts')
local threats = require('scripts/threats')
local tablet = require('scripts/tablet')
local boom = require('scripts/boom')
local abilities = require('scripts/abilities')
local wheel = require('scripts/wheel')

local controller = {
	ID = 'mod_drone', STATE = 'mod_drone_view', COMMAND = 'mod_drone_toggle', KEY = 'n',
	HOVER = 'mod_drone_hover', HOVER_KEY = 'h',
	WHEEL = 'mod_drone_wheel', WHEEL_KEY = 't',
	INPUT_DEPTH = 200, -- les plus profonds d'abord : avant game.mainInputHandler (1)
}
local state = {}
controller.state = state

local function log(msg) print('[DRONE] ' .. tostring(msg)) end
local call = enemies.call

local function now() return love.timer.getTime() end

--- Invites de touches à l'écran : branchées par scripts/prompts (chargé après).
function controller.hints() end

local function fresh()
	state.drone, state.world, state.map, state.doors = nil, nil, nil, nil
	state.effects, state.bombs, state.stuns, state.seen = {}, {}, {}, {}
	state.beacon, state.marksUntil, state.static, state.notice = nil, 0, 0, nil
	state.view, state.motor, state.hover, state.silent, state.pad = nil, 0, nil, false, {}
	state.attacks, state.spits, state.alarmIn = {}, {}, 0
	state.alerted = {}
	state.zap, state.crash, state.launch, state.stow = nil, nil, nil, nil
	state.testShot = nil
	state.hacking, state.cocktails, state.perchMarks, state.syncShot = nil, {}, {}, nil
	state.deviceHover = nil
	state.devices = nil
	state.wheel, state.previous, state.scrolledAt = nil, nil, nil
	tablet.forget()
end
fresh()

--- Mort, redémarrage, menu principal. La sauvegarde relue (state.saved) est gardée.
function controller.reset() fresh() controller.hints() end
function controller.hardReset() state.saved = nil fresh() controller.hints() end

local function world() return game and game.worldObject end
local function player() return getPlayerActor and getPlayerActor() end

local function mapID(w) return call(w, 'getMapID') end

--- Cinématique ou dialogue : le joueur n'a plus la main.
local function inCutscene()
	local ok, scene = pcall(function() return cutscene.state:getCutscene() end)
	if ok and scene then return true end
	local talked, talking = pcall(function() return dialogueHandler:isActive() end)
	return talked and talking == true
end

--- Scène ou personnage mort : ni commande, ni attaque, ni écran du drone.
function controller.inScene()
	local p = player()
	return inCutscene() or (p ~= nil and p.dead == true)
end

--- Le jeu tourne-t-il ? Faux en pause et dans les menus (le hook ne bat plus).
function controller.running() return state.lastTick and now() - state.lastTick < 0.25 end

function controller.equipped(p)
	p = p or player()
	return p ~= nil and call(p, 'getWeaponByID', controller.ID) ~= nil
end

--- La seule règle des actions du drone : hors scène, joueur vivant, drone équipé.
local function commandable() return not controller.inScene() and controller.equipped() end

local function session()
	local w = world()
	if not w then return nil end
	if state.world ~= w then
		if state.world then fresh() end
		state.world = w
	end
	if not state.drone then
		state.drone = state.saved and rules.restore(state.saved, mapID(w)) or rules.new()
		state.saved = nil
	end
	return state.drone
end
controller.session = session

function controller.save()
	-- La carte du monde où ce drone a été lu, pas forcément celle d'à présent.
	if state.drone then return rules.snapshot(state.drone, mapID(state.world or world())) end
	return state.saved
end

function controller.load(saved)
	-- Rien de la partie d'avant ne survit : lancement, bombes, vue, tablette.
	tablet.release()
	fresh()
	state.saved = saved
end

local function doors(w)
	if state.doors and now() - state.doorsAt < 2 then return state.doors end
	local list = {}
	for _, object in ipairs(w.objects or {}) do
		if map.DOORS[object.class] and object.x then list[#list + 1] = object end
	end
	state.doors, state.doorsAt = list, now()
	return list
end

local function getMap()
	local w = world()
	if state.map then
		if now() - (state.mapAt or 0) > 1 then
			state.mapAt = now()
			state.map.refresh()
		end
		return state.map
	end
	local g = w:getFloorTileGrid()
	local tile = g:getTileSize()
	state.map = map.new({
		tile = tile,
		size = function() return g:getSize() end,
		getWallID = function(x, y) return g:getWallID(g:worldToIndex(x, y)) end,
		roofed = function(x, y)
			-- La donnée « sous un toit » du jeu (posée au chargement de la carte) ; nil (mur
			-- arrêtant) si elle manque.
			local tiles = g.tiles
			if not tiles then return nil end
			local tile = tiles[g:worldToIndex(x, y)]
			return tonumber(tile.roofID) ~= 0 or (tonumber(tile.wallID) == 0 and tile.roofObstructed == true)
		end,
	}, walls.registeredByID, function() return doors(w) end)
	-- Trace du debuglog : une ligne par obstacle différent, pour comprendre un blocage.
	local told = {}
	state.map.onBlock = function(why)
		if not why then return end
		local key = why.kind .. ':' .. tostring(why.id) .. ':' .. math.floor(why.x / 64) .. ':' .. math.floor(why.y / 64)
		if told[key] then return end
		told[key] = true
		print(string.format('[DRONE] bloque par %s %s (%s) en %d, %d', why.kind, tostring(why.id),
			tostring(why.name), why.x, why.y))
	end
	return state.map
end

local function distance(x1, y1, x2, y2) return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) end

local function notice(key) state.notice = { key = key, left = config.noticeTime } end

local function deny(key)
	sounds_.play('deny')
	if key then notice(key) end
	return false
end

local function fx(kind, data)
	data.kind, data.age = kind, 0
	state.effects[#state.effects + 1] = data
end

--- Attire les ennemis du rayon vers le point (jamais ceux déjà en chasse).
function controller.alert(x, y, radius)
	local w, p = world(), player()
	for _, enemy in ipairs(enemies.list(w, p)) do
		if distance(enemy.x, enemy.y, x, y) <= radius then enemies.lure(enemy.actor, x, y) end
	end
end

--- Le drone a été vu : les ennemis alentour passent en alerte et fouillent l'endroit où
-- il était. Jamais la position du joueur.
function controller.alarm(x, y)
	if state.alarmIn > 0 then return end
	state.alarmIn = config.alarmEvery
	for _, enemy in ipairs(enemies.list(world(), player())) do
		if distance(enemy.x, enemy.y, x, y) <= config.alarmRadius and enemies.alarm(enemy.actor, x, y) then
			if not state.alerted[enemy.actor] then enemies.call(enemy.actor, 'attemptTalk', 'alert_startled', true) end
			state.alerted[enemy.actor] = config.alertMark
		end
	end
end

-- Entrer, sortir, perdre ----------------------------------------------------

local function spawnPoint(px, py)
	local m = getMap()
	for _, o in ipairs({ { 0, -20 }, { 20, 0 }, { -20, 0 }, { 0, 20 } }) do
		local x, y = px + o[1], py + o[2]
		if m.free(x, y, config.radius, true) and m.clearLine(px, py, x, y, true) then return x, y end
	end
	return px, py
end

--- Le cap du personnage en degrés (0 : vers le haut, comme ses images), ou nil.
local function facing(p)
	local ok, angle = pcall(function() return p:getAngleRotation() end)
	if ok and type(angle) == 'number' then return angle end
end

--- Le point à `reach` devant le personnage, tourné de `side` degrés, s'il a la place
-- `radius` et qu'aucun mur ne l'en sépare ; sinon rien.
local function ahead(p, px, py, reach, side, radius)
	local angle = facing(p)
	if not angle then return end
	angle = math.rad(angle + (side or 0))
	local m = getMap()
	local x, y = px + math.sin(angle) * reach, py - math.cos(angle) * reach
	if m.free(x, y, radius or config.radius, true) and m.clearLine(px, py, x, y, true) then return x, y end
end

--- Au lancement, le drone est posé par terre devant le personnage ; si le sol y est pris,
-- à côté, puis derrière. Jamais de l'autre côté d'un mur ou d'une porte.
local function launchPoint(p, px, py)
	for _, reach in ipairs({ config.launchReach, config.launchReach - 8 }) do
		for _, side in ipairs({ 0, 45, -45, 90, -90, 135, -135, 180 }) do
			local x, y = ahead(p, px, py, reach, side, config.launchRoom)
			if x then return x, y end
		end
	end
	return spawnPoint(px, py)
end

local function canLeaveBody(p)
	if inCutscene() or p.dead then return false end
	-- commandes coupées (morsure d'un zombie, scène d'un autre mod) : pas de drone
	if call(p, 'getInputState') == false then return false end
	local current = call(p, 'getState')
	if not current then return false end
	-- Une carte peut donner au joueur (Sean ou Steve) un autre état de départ.
	return current.id == 'player_main_state'
		or (current.id == p.startState and current.id ~= 'player_dummy')
end

local function health(p) return tonumber(call(p, 'getHealth')) or 0 end

--- Début d'une animation au personnage : ce qui l'interrompt est noté.
local function gesture(p, data)
	data.t, data.health = 0, health(p)
	data.px, data.py = p:getCenter()
	return data
end

--- Dégât, mort, cinématique, prise, arme rangée, éloignement : on arrête là.
local function interrupted(p, g)
	if p.dead or inCutscene() or not controller.equipped(p) or not canLeaveBody(p)
		or health(p) < g.health then return true end
	local px, py = p:getCenter()
	return distance(px, py, g.px, g.py) > config.launchCancel
end

local function cancel()
	if not (state.launch or state.stow) then return false end
	state.launch, state.stow = nil, nil
	tablet.release()
	return true
end

--- Décoller. `ready` : l'animation de lancement est jouée, la vue passe au drone.
function controller.enter(ready)
	local p, d = player(), session()
	if not (p and d and controller.equipped(p)) then return false end
	if d.status == 'flying' or not canLeaveBody(p) then return false end
	-- Tir maintenu : le gadget redemande à chaque fois, le lancement en cours continue.
	if not ready and (state.launch or state.stow) then return true end
	local px, py = p:getCenter()
	local ok, why = rules.canTakeOff(d, px, py)
	if not ok then return deny(why) end
	if not ready and config.launchTime > 0 and d.status ~= 'hover' then
		local x, y = d.x, d.y
		if d.status == 'stowed' then x, y = launchPoint(p, px, py) end
		local angle = facing(p)
		state.launch = gesture(p, { x = x, y = y, heading = angle and math.rad(angle) })
		tablet.hold(p)
		sounds_.play('select')
		return true
	end
	local view = p:getStateObject(controller.STATE)
	if not view then return deny() end
	-- Id de la caméra de surveillance : d'autres mods (noir de Dead Signal) savent ainsi
	-- que le regard n'est pas sur Sean. La sauvegarde, elle, voit l'état normal.
	view.id = 'player_viewing_camera'
	if ready then d.x, d.y = ready.x, ready.y
	elseif d.status == 'stowed' then d.x, d.y = spawnPoint(px, py) end
	d.status, d.outside, d.gauge, d.spotted, d.message = 'flying', nil, 0, false, nil
	d.route, d.perch, d.sync = nil, nil, nil
	state.syncShot = nil
	state.view, state.motor, state.static, state.cursorX = view, 0, 0, nil
	p:setState(view)
	tablet.hold(p)
	if not ready then sounds_.play('takeoff', d.x, d.y) end
	return true
end

--- Explosion du jeu au point donné ; sans elle, le souffle dessiné et le son du mod.
local function explosion(x, y)
	local shown, heard = boom.play(x, y)
	if not shown then fx('blast', { x = x, y = y }) end
	if not heard then sounds_.play('blast', x, y) end
end

local function wreck(d)
	state.zap = nil
	explosion(d.x, d.y)
end

local ENDS = { manual = 'landed', damage = 'landed', hover = 'hover', battery = 'fallen',
	signal = 'fallen', shot = 'destroyed', blast = 'destroyed' }

--- Fin du pilotage (ou du vol stationnaire, pour une perte). `left` : le jeu a déjà quitté
-- l'état (dégât, mort, cinématique).
function controller.leave(reason, left)
	local d = state.drone
	if not d then return false end
	local piloted = d.status == 'flying'
	local lost = ENDS[reason] == 'fallen' or ENDS[reason] == 'destroyed'
	if not piloted and not (d.status == 'hover' and lost) then return false end
	d.status = ENDS[reason] or 'landed'
	-- Laissé en l'air avec des cibles d'électrocution : il attend le tir du personnage.
	local sync
	if reason == 'hover' and rules.action(d) == 'electro' and d.electro > 0 and #d.targets > 0 then
		sync = {}
		for i, target in ipairs(d.targets) do sync[i] = target.actor end
	end
	d.targets, d.pending, d.route = {}, nil, nil
	d.sync, d.perch = sync, nil
	state.hacking, state.syncShot = nil, nil
	state.hover = nil
	if reason == 'shot' then wreck(d) end
	if d.status ~= 'hover' then
		-- L'arc amorcé d'un ordre jamais parti ne reste pas.
		if state.zap and #state.zap.cords == 0 then state.zap = nil end
		d.gauge, d.spotted, d.message = 0, false, nil
		threats.clear(state)
		sounds_.play('land', d.x, d.y)
	end
	if piloted then
		state.marksUntil = now() + config.spotMemory
		-- Drone détruit : la vue reste un instant sur l'explosion, le brouillage ensuite.
		if d.status == 'destroyed' and not left then
			state.crash = { left = config.crashTime }
		elseif lost then
			state.static = config.staticTime
			sounds_.play('static')
		end
		tablet.release()
	end
	if d.status ~= 'landed' then notice(sync and 'armed' or reason) end
	local p = player()
	if piloted and not left and not state.crash and p and call(p, 'getState') == state.view then call(p, 'returnToNormal') end
	return true
end

--- Essai (menu Debug de Dead Signal, par game.modDrone) : décolle sans l'animation, puis le
-- drone est abattu. Détruit ou à plat, il est d'abord remis à neuf.
-- @return true, ou false et 'equip' | 'busy'
function controller.crashTest()
	local p, d = player(), session()
	if not (p and d and controller.equipped(p)) then return false, 'equip' end
	if d.status ~= 'flying' then
		if not canLeaveBody(p) then return false, 'busy' end
		if d.status == 'destroyed' or (d.battery or 0) <= 0 then
			state.drone = rules.new()
			d = state.drone
		end
		local x, y = spawnPoint(p:getCenter())
		cancel()
		if not controller.enter({ x = x, y = y }) then return false, 'busy' end
	end
	state.testShot = 1.5
	return true
end

--- Accroche au mur le plus proche : le drone y reste, le personnage reprend la main.
function controller.perch()
	local d = state.drone
	if not (d and d.status == 'flying') then return false end
	local x, y = abilities.wallSpot(getMap(), d.x, d.y)
	if not x then return false end
	controller.leave('hover')
	d.x, d.y = x, y
	d.perch = { left = config.perchTime }
	notice('perching')
	sounds_.play('arm', x, y)
	return true
end

--- Laisser le drone en l'air, sur place, et reprendre le personnage. Avec « accroche »
-- choisie et un mur à portée, il s'y accroche.
function controller.hover()
	local d = state.drone
	if not (d and d.status == 'flying') then return false end
	if rules.action(d) == 'perch' and controller.perch() then return true end
	return controller.leave('hover')
end

--- Fait revenir le drone stationnaire ; une seconde fois : il s'arrête où il est.
function controller.recall()
	local d, p = state.drone, player()
	if not (d and p and d.status == 'hover') or controller.inScene() then return false end
	d.perch = nil
	if d.route then
		d.route = nil
		sounds_.play('select')
		return true
	end
	local px, py = p:getCenter()
	local points = getMap().path(d.x, d.y, px, py, config.radius)
	if not points then return deny('blocked') end
	d.route = { points = points, i = 1, x = px, y = py }
	sounds_.play('select')
	return true
end

function controller.onStateLeft(new)
	if new then return controller.leave('damage', true) end
	-- Tous les états sont retirés : on range sans son ni appel au jeu.
	local d = state.drone
	if d and d.status == 'flying' then d.status, d.targets, d.pending = 'landed', {}, nil end
	if d then d.perch, d.sync = nil, nil end
	state.hacking, state.syncShot = nil, nil
	state.crash, state.zap, state.view, state.hover = nil, nil, nil, nil
	state.launch, state.stow = nil, nil
	state.attacks, state.spits = {}, {}
	tablet.release()
end

--- Drone à portée de main (posé, tombé ou en l'air), ou nil. why : pourquoi on ne peut pas
-- le prendre ; fly : on peut le piloter de là avec la touche stationnaire.
function controller.ground()
	local p, d = player(), state.drone
	if not (p and d and (d.status == 'landed' or d.status == 'fallen' or d.status == 'hover')
		and not (state.launch or state.stow) and controller.equipped(p)) then
		return nil
	end
	local px, py = p:getCenter()
	if distance(px, py, d.x, d.y) > config.pickupRadius then return nil end
	local why
	if not canLeaveBody(p) then why = 'busy'
	elseif not getMap().clearLine(px, py, d.x, d.y, true) then why = 'wall' end
	return { drone = d, why = why, fly = d.status == 'hover' or d.status == 'landed' and d.battery > 0 }
end

local function store(d)
	d.status, d.route, d.gauge, d.spotted, d.message = 'stowed', nil, 0, false, nil
	d.perch, d.sync, state.syncShot = nil, nil, nil
	threats.clear(state)
end

function controller.pickUp()
	local near = controller.ground()
	if not near or near.why then return false end
	local d = near.drone
	sounds_.play('select')
	if d.status ~= 'hover' then
		rules.pickUp(d)
	elseif config.stowTime > 0 then
		local p = player()
		state.stow = gesture(p, { x = d.x, y = d.y })
		d.route, d.perch, d.sync = nil, nil, nil
		threats.clear(state)
		tablet.hold(p)
		sounds_.play('land', d.x, d.y)
	else
		store(d)
	end
	return true
end

--- N : en vol, revenir ; à côté du drone, le récupérer ; sinon décoller.
function controller.toggle()
	if state.drone and state.drone.status == 'flying' then return controller.leave('manual') end
	if cancel() then return true end
	local near = controller.ground()
	if not near then return controller.enter() end
	if near.why then return deny(near.why) end
	return controller.pickUp()
end

--- Touche stationnaire hors pilotage : à portée, piloter le drone posé ou en l'air ; plus
-- loin, rappeler celui qui est en l'air. false : la touche reste au jeu.
local function secondary()
	local d = state.drone
	if not d or state.launch or state.stow then return false end
	local near = controller.ground()
	if near and near.fly then
		if near.why then deny(near.why) else controller.enter() end
		return true
	end
	if d.status == 'hover' then controller.recall() return true end
	return false
end

--- Lancement et rangement, image par image.
local function gestures(d, p, dt)
	local g = state.launch or state.stow
	if not g then return end
	-- Détruit ou tombé pendant le geste (bombe, piles) : il n'y a plus rien à lancer.
	if interrupted(p, g) or d.status == 'destroyed' or d.status == 'fallen' then cancel() return end
	g.t = g.t + dt
	tablet.hold(p)
	if state.launch then
		if g.t >= config.launchDraw and not g.spun then
			g.spun = true
			sounds_.play('takeoff', g.x, g.y)
		end
		if g.t >= config.launchTime then
			state.launch = nil
			if not controller.enter(g) then tablet.release() end
		end
	else
		local k = math.min(1, g.t / config.stowTime)
		local px, py = p:getCenter()
		-- Il descend se poser devant les mains, jamais sur le personnage.
		local tx, ty = ahead(p, px, py, config.launchReach)
		if not tx then tx, ty = px, py end
		d.x, d.y = g.x + (tx - g.x) * k, g.y + (ty - g.y) * k
		if k >= 1 then
			state.stow = nil
			store(d)
			tablet.release()
		end
	end
end

-- Actions en vol -------------------------------------------------------------

--- scroll : un cran de molette.
function controller.select(index, scroll)
	local d = state.drone
	if not d then return end
	local old = d.action
	rules.select(d, index)
	if d.action ~= old then
		-- Plusieurs crans de molette d'affilée comptent pour un seul changement.
		if not (scroll and state.scrolledAt and now() - state.scrolledAt <= 0.6)
			or state.previous == d.action then
			state.previous = old
		end
		state.scrolledAt = scroll and now() or nil
	end
	sounds_.play('select')
end

--- Vivant, visible du drone, à quelle distance.
local function look(npc)
	local d = state.drone
	local x, y = enemies.position(npc)
	if not (x and enemies.alive(npc)) then return false, false, math.huge end
	local gap = distance(x, y, d.x, d.y)
	return true, gap <= config.viewRadius and getMap().clearLine(d.x, d.y, x, y), gap
end

--- Clic droit (Viser) : choisir ou retirer la cible sous le curseur.
--- Le drone est-il piloté et le joueur aux commandes ?
local function piloted()
	local d = state.drone
	return d ~= nil and d.status == 'flying' and not state.crash and commandable()
end

function controller.click()
	local d = state.drone
	if not (piloted() and state.hover) then return end
	local result = rules.toggleTarget(d, state.hover)
	if result == 'full' then deny('ammo') elseif result then sounds_.play('mark') end
end

--- Lampes et caméras de la carte, relues de temps en temps.
local function devices()
	if not state.devices or now() - state.devicesAt > 2 then
		state.devices, state.devicesAt = abilities.devices(world()), now()
	end
	return state.devices
end

local function inHackRange(d, object)
	local x, y = abilities.center(object)
	return x and distance(x, y, d.x, d.y) <= config.hackRadius and getMap().clearLine(d.x, d.y, x, y)
end

local function startHack(d)
	local object = abilities.find(devices(), state.cursorWorldX or d.x, state.cursorWorldY or d.y)
	if not object then return deny('device') end
	if not abilities.usable(object) then return deny('deviceoff') end
	if not inHackRange(d, object) then return deny('far') end
	if state.hacking and state.hacking.object == object then return end
	state.hacking = { object = object, t = 0 }
	sounds_.play('mark')
end

--- Rester à 3 m, sans mur, 2 s. S'éloigner avant ne coûte rien.
local function hackTick(d, dt)
	local hacking = state.hacking
	if not hacking then return end
	if not abilities.usable(hacking.object) or not inHackRange(d, hacking.object) then
		state.hacking = nil
		deny('hacklost')
		return
	end
	hacking.t = hacking.t + dt
	if hacking.t < config.hackTime then return end
	state.hacking = nil
	if rules.left(d, 'hack') < config.cost.hack then return deny('ammo') end
	if not abilities.hack(hacking.object) then return deny('deviceoff') end
	rules.spend(d, 'hack')
	local x, y = abilities.center(hacking.object)
	sounds_.play('zap', x, y)
	fx('ring', { x = x, y = y })
end

--- Clic gauche (Tirer) : la capacité choisie.
function controller.attack()
	local d = state.drone
	-- Sans signal (hors de portée), aucun ordre ne part.
	if not piloted() or d.outside then return end
	rules.prune(d, 0, look) -- une cible choisie à l'instant compte déjà
	local what, why = rules.order(d)
	if what == 'distract' then
		rules.spend(d, 'distract')
		state.beacon = { x = d.x, y = d.y, left = config.beaconTime, pulse = 0 }
	elseif what == 'hack' then
		startHack(d)
	elseif what == 'perch' then
		if not controller.perch() then deny('nowall') end
	elseif what == 'molotov' then
		rules.spend(d, 'molotov')
		state.cocktails[#state.cocktails + 1] = { x = d.x, y = d.y, left = config.cocktailDelay }
		sounds_.play('arm', d.x, d.y)
	elseif what == 'drop' then
		rules.spend(d, 'bomb')
		state.bombs[#state.bombs + 1] = { x = d.x, y = d.y, left = config.bombFuse }
		sounds_.play('arm', d.x, d.y)
	elseif what == 'strike' then
		sounds_.play('arm', d.x, d.y)
		-- L'arc s'amorce dès l'ordre, avant la frappe.
		if rules.action(d) == 'electro' then
			state.zap = { left = config.syncDelay + 0.2, cord = 0, cords = {} }
		end
	elseif why == 'ammo' or why == 'cooldown' or why == 'target' then
		deny(why == 'ammo' and 'ammo' or nil)
	end
end

function controller.breakGlass()
	local d, w = state.drone, world()
	if not (piloted() and w) then return false end
	local m = getMap()
	local glass = m.glassNear(d.x, d.y, config.glassReach)
	if not glass then return false end
	local data
	local ok, err = pcall(function()
		w:getPhysics():queryBoundingBox(glass.x - 2, glass.y - 2, glass.x + 2, glass.y + 2, function(fixture)
			local found = fixture:getUserData()
			if type(found) == 'table' and found.getWall then
				local wall = found:getWall()
				if wall == glass.def or (type(wall) == 'table' and wall.id == glass.id) or wall == glass.id then
					data = found
					return false
				end
			end
			return true
		end)
		if data then
			-- breakGlass(obstacle, impact, émetteur) : sans émetteur, le mod gère le bruit.
			glass.def:breakGlass(data, { x = glass.x, y = glass.y, xNormal = 0, yNormal = 0 }, nil)
		end
	end)
	local _, id = m.wallAt(glass.x, glass.y)
	if not ok or id == glass.id then
		log('vitre non brisée : ' .. tostring(err or 'obstacle introuvable'))
		return deny()
	end
	d.battery = math.max(0, d.battery - config.glassCost)
	fx('glass', { x = glass.x, y = glass.y })
	controller.alert(glass.x, glass.y, config.glassNoise)
	return true
end

local function explode(bomb)
	local d, p, w = state.drone, player(), world()
	local x, y = bomb.x, bomb.y
	if bomb.target and enemies.alive(bomb.target) then
		local ex, ey = enemies.position(bomb.target)
		if ex then x, y = ex, ey end
	end
	local m = getMap()
	local function reached(tx, ty, radius)
		return distance(tx, ty, x, y) <= radius and m.clearLine(x, y, tx, ty, true)
	end
	explosion(x, y)
	local hitDrone = d.status ~= 'stowed' and d.status ~= 'destroyed' and reached(d.x, d.y, config.bombRadius)
	for _, enemy in ipairs(enemies.list(w, p)) do
		if reached(enemy.x, enemy.y, config.bombRadius) then
			-- Un explosif touché saute à son tour : Dead Signal s'en charge.
			if enemies.category(enemy.actor) == 'exploder' and d.status ~= 'stowed'
				and distance(enemy.x, enemy.y, d.x, d.y) <= config.bombRadius then hitDrone = true end
			enemies.blast(enemy.actor, p, config.bombTankShare)
		end
	end
	if hitDrone then
		-- Sous la bombe, une seule boule de feu suffit.
		if distance(d.x, d.y, x, y) >= config.blastMerge then wreck(d) end
		state.zap = nil
		if d.status == 'flying' or d.status == 'hover' then
			controller.leave('blast')
		else
			d.status = 'destroyed' notice('blast')
		end
	end
	if p then
		local px, py = p:getCenter()
		if reached(px, py, config.bombRadius) then
			local max = tonumber(call(p, 'getMaxHealth')) or 100
			pcall(p.takeDamage, p, max * config.bombPlayerShare, actor.DAMAGE_TYPE.BULLET, p, nil)
		end
	end
	controller.alert(x, y, config.bombNoise)
end

local function strike(d, action, hit)
	local p = player()
	for _, npc in ipairs(hit) do
		local x, y = enemies.position(npc)
		if x then
			fx('strike', { x = x, y = y })
			if action == 'electro' then
				if enemies.electrocute(npc, p) == 'stunned' then state.stuns[npc] = config.electroStun end
				sounds_.play('zap', x, y)
				controller.alert(x, y, config.electroNoise)
			else
				state.bombs[#state.bombs + 1] = { x = x, y = y, target = npc, left = config.bombFuse }
			end
		end
	end
	if action == 'electro' and #hit > 0 then
		state.zap = { left = config.electroStun, cord = config.cordTime, cords = hit }
	end
end

-- Commandes ------------------------------------------------------------------

local function keyOf(command)
	local ok, key = pcall(function()
		return keyBinding:getCommandKey(keyBinding.COMMANDS[command] or command)
	end)
	return ok and key or nil
end

local function isMouse(key) return type(key) == 'number' end

local function plain(key) return (tostring(key):gsub('%-keyboard$', '')) end

local function isKey(command, key)
	local bound = keyOf(command)
	return bound ~= nil and not isMouse(bound) and plain(bound) == plain(key)
end

local function held(command)
	local key = keyOf(command)
	if key == nil then return false end
	local ok, down = pcall(function()
		if isMouse(key) then return love.mouse.isDown(key) end
		-- Les touches du jeu sont des positions (scancodes) : ZQSD en azerty.
		return love.keyboard.isScancodeDown(plain(key))
	end)
	return ok and down == true
end

local function pad()
	local ok, stick = pcall(function() return love.joystick.getJoysticks()[1] end)
	return ok and stick or nil
end

local function axis(stick, name)
	local ok, v = pcall(stick.getGamepadAxis, stick, name)
	return ok and math.abs(v) > 0.25 and v or 0
end

local function flying()
	return state.drone and state.drone.status == 'flying' and controller.running()
end

-- Roue des capacités : maintenir, viser, relâcher. Le jeu continue.

--- source : 'key', 'mouse' ou 'pad' ; button : le bouton tenu (souris, manette).
function controller.openWheel(source, button)
	if state.wheel or state.crash or not flying() or not commandable() then return false end
	state.wheel = wheel.new(source, button, now())
	return true
end

--- choose : appliquer le choix (appui bref sans choix : capacité précédente).
function controller.closeWheel(choose)
	local w = state.wheel
	state.wheel = nil
	-- Une pause ou un menu entre-temps : rien n'est choisi.
	if not (w and choose and flying()) or now() - w.seen > 0.25 then return end
	local index = w.pick
	if not index and now() - w.t0 < wheel.TAP then index = state.previous end
	if index and index ~= state.drone.action then controller.select(index) end
end

local function wheelHeld(w)
	if w.source == 'key' then return held(controller.WHEEL) end
	if w.source == 'mouse' then
		local ok, down = pcall(love.mouse.isDown, w.button)
		return ok and down == true
	end
	local ok, down = pcall(function() return pad():isGamepadDown(w.button) end)
	return ok and down == true
end

local function wheelTick()
	local w = state.wheel
	if not w then return end
	if state.crash or not flying() or not commandable() or now() - w.seen > 0.25 then
		return controller.closeWheel(false)
	end
	w.seen = now()
	if w.source == 'pad' or controller.gamepad() then
		local stick = pad()
		if stick then
			wheel.stick(w, axis(stick, 'rightx'), axis(stick, 'righty'), axis(stick, 'leftx'), axis(stick, 'lefty'))
		end
	else
		pcall(function()
			local mx, my = love.mouse.getPosition()
			wheel.mouse(w, mx, my, love.graphics.getWidth(), love.graphics.getHeight())
		end)
	end
	-- Filet : relâchement avalé ailleurs.
	if not wheelHeld(w) then controller.closeWheel(true) end
end

function controller.keyRelease(key)
	local w = state.wheel
	if w and w.source == 'key' and isKey(controller.WHEEL, key) then
		controller.closeWheel(controller.running())
	end
	return false -- un relâchement va toujours au jeu
end

function controller.mouseRelease(button)
	local w = state.wheel
	if w and w.source == 'mouse' and w.button == button then controller.closeWheel(controller.running()) end
	return false
end

function controller.padRelease(button)
	local w = state.wheel
	if w and w.source == 'pad' and w.button == button then controller.closeWheel(controller.running()) end
	return false
end

--- En scène, toutes les touches restent au jeu.
local function silenced()
	if not controller.inScene() then return false end
	controller.closeWheel(false)
	return true
end

function controller.keyPress(key)
	if not controller.running() or silenced() then return false end
	if state.crash then return not (key == 'escape' or tostring(key):match('^f%d+')) end
	if isKey(controller.COMMAND, key) then
		if not (flying() or controller.equipped()) then return false end
		controller.toggle()
		return true
	end
	if not flying() then
		-- La touche ne sert au drone que s'il est resté en l'air ; sinon elle reste au jeu.
		if isKey(controller.HOVER, key) and secondary() then return true end
		return isKey('INTERACT', key) and controller.pickUp() or false
	end
	-- Menu et touches de fonction (sauvegarde rapide...) restent au jeu.
	if key == 'escape' or tostring(key):match('^f%d+') then
		controller.closeWheel(false)
		return false
	end
	-- Sprint : au drone seul (vol rapide), le personnage ne se met pas à courir.
	if isKey('SPRINT', key) then return true end
	for _, command in ipairs({ 'UP', 'DOWN', 'LEFT', 'RIGHT' }) do
		if isKey(command, key) then return false end
	end
	for i = 1, #config.actions do
		-- Le jeu a les touches d'arme 1 à 6 ; au-delà, le chiffre lui-même s'il est libre.
		if isKey('WEAPON' .. i, key) or (i > 6 and plain(key) == tostring(i)
			and not (keyBinding.assignedKeys or {})[key]) then
			controller.closeWheel(false)
			controller.select(i)
			return true
		end
	end
	if isKey(controller.WHEEL, key) then
		controller.openWheel('key')
		return true
	end
	if isKey(controller.HOVER, key) then controller.hover()
	elseif state.wheel then return true -- roue ouverte : ni tir, ni visée, ni vitre
	elseif isKey('AIM', key) then controller.click()
	elseif isKey('FIRE', key) then controller.attack()
	elseif isKey('INTERACT', key) then controller.breakGlass() end
	return true -- recharger, mêlée, lunettes, tourelles, plan... : sans effet en vol
end

function controller.mouseClick(button)
	if silenced() then return false end
	if state.crash and controller.running() then return true end
	if not flying() then
		return controller.running() and keyOf(controller.HOVER) == button and secondary()
	end
	if keyOf(controller.WHEEL) == button then controller.openWheel('mouse', button)
	elseif state.wheel then return true
	elseif keyOf(controller.HOVER) == button then controller.hover()
	elseif keyOf('AIM') == button then controller.click()
	elseif keyOf('FIRE') == button then controller.attack()
	elseif keyOf(controller.COMMAND) == button then controller.toggle()
	elseif keyOf('INTERACT') == button then controller.breakGlass() end
	return true
end

function controller.wheel(direction)
	if not flying() or silenced() then return false end
	local up = (type(direction) == 'number' and direction > 0) or tostring(direction):find('up') ~= nil
	controller.closeWheel(false)
	controller.select(state.drone.action + (up and -1 or 1), true)
	return true
end

function controller.padPress(button)
	if silenced() then return false end
	if not flying() then
		if not controller.running() then return false end
		if button == 'y' then return secondary() end
		return button == 'a' and controller.pickUp() or false
	end
	if button == 'leftshoulder' or button == 'rightshoulder' then
		controller.openWheel('pad', button)
		return true
	end
	if state.wheel and (button == 'a' or button == 'x') then return true end
	if button == 'y' or button == 'b' or button == 'start' or button == 'back' then
		controller.closeWheel(false)
	end
	if button == 'a' then controller.click()
	elseif button == 'x' then controller.breakGlass()
	elseif button == 'y' then controller.hover()
	elseif button == 'b' then controller.leave('manual')
	elseif button == 'start' or button == 'back' then return false end
	return true
end

controller.handler = {
	INPUT_DEPTH = controller.INPUT_DEPTH,
	handleKeyPress = function(_, key) return controller.keyPress(key) end,
	-- Obligatoire : le moteur l'appelle sur tout gestionnaire ajouté. false : le
	-- relâchement va toujours au jeu, sinon une touche de déplacement reste enfoncée.
	handleKeyRelease = function(_, key) return controller.keyRelease(key) end,
	handleMouseRelease = function(_, button) return controller.mouseRelease(button) end,
	onJoyRelease = function(_, a, b) return controller.padRelease(type(a) == 'string' and a or b) end,
	handleMouseClick = function(_, button) return controller.mouseClick(button) end,
	handleMouseWheel = function(_, direction) return controller.wheel(direction) end,
	onJoyPress = function(_, a, b) return controller.padPress(type(a) == 'string' and a or b) end,
}

-- En vol, la touche de la roue passe avant les gestionnaires d'un autre mod qui lisent la
-- même lettre (les tourelles de Dead Signal prennent T à 390). Elle seule : le reste suit
-- l'ordre normal, et au sol la touche reste à qui la veut.
controller.wheelFirst = {
	INPUT_DEPTH = 395,
	handleKeyPress = function(_, key)
		if not (controller.running() and flying() and not state.crash and commandable()
			and isKey(controller.WHEEL, key)) then
			return false
		end
		controller.openWheel('key')
		return true
	end,
	handleKeyRelease = function() return false end, -- le relâchement suit handler
}

-- Manette : stick droit maintenu 0,5 s pour entrer et sortir, gâchette gauche pour viser
-- (choisir la cible), gâchette droite pour attaquer.
local function pollPad(dt)
	local stick = pad()
	if not stick then return end
	if controller.inScene() then
		-- Un bouton tenu pendant la scène ne part pas à sa fin : il faut le relâcher.
		state.pad.hold, state.pad.done, state.pad.aim, state.pad.fire = 0, true, true, true
		return
	end
	local ok, down = pcall(stick.isGamepadDown, stick, 'rightstick')
	if ok and down then
		state.pad.hold = (state.pad.hold or 0) + dt
		if state.pad.hold >= 0.5 and not state.pad.done then
			state.pad.done = true
			controller.toggle()
		end
	else
		state.pad.hold, state.pad.done = 0, false
	end
	local aim = axis(stick, 'triggerleft') > 0.5
	if aim and not state.pad.aim and not state.wheel and state.drone and state.drone.status == 'flying' then
		controller.click()
	end
	state.pad.aim = aim
	local fire = axis(stick, 'triggerright') > 0.5
	if fire and not state.pad.fire and not state.wheel and state.drone and state.drone.status == 'flying' then
		controller.attack()
	end
	state.pad.fire = fire
end

--- Le joueur se sert-il de la manette ?
function controller.gamepad()
	local stick = pad()
	local used = false
	pcall(function() used = stick ~= nil and not inputService:isKeyboard() end)
	return used
end

local function cursor(d, dt)
	local stick = pad()
	if controller.gamepad() then
		state.cursorX = math.max(-240, math.min(240, (state.cursorX or 0) + axis(stick, 'rightx') * 300 * dt))
		state.cursorY = math.max(-160, math.min(160, (state.cursorY or 0) + axis(stick, 'righty') * 300 * dt))
		return d.x + state.cursorX, d.y + state.cursorY
	end
	return camera:mousePosition()
end

-- Image par image ------------------------------------------------------------

local function motor(d, dt, silent)
	state.motor = state.motor - dt
	if state.motor <= 0 then
		state.motor = 0.95
		sounds_.play(silent and 'motor_silent' or 'motor', d.x, d.y)
	end
end

--- Batterie et portée. false : le drone vient d'être perdu.
local function power(d, p, dt, silent, factor)
	local warned, empty = rules.drain(d, dt, silent, factor)
	if warned then sounds_.play('battery') end
	if empty then controller.leave('battery') return false end
	local px, py = p:getCenter()
	local bars, outside = rules.signal(distance(px, py, d.x, d.y))
	state.bars, state.outside = bars, outside
	if rules.outOfRange(d, dt, outside) then controller.leave('signal') return false end
	return true
end

--- Attirer les infectés une fois par seconde suffit ; à chaque image, leur méfiance
-- monterait d'un coup.
local function lureTick(dt)
	state.lureIn = (state.lureIn or 0) - dt
	if state.lureIn > 0 then return false end
	state.lureIn = 1
	return true
end

local function watches(m, d, enemy, gap, reach)
	if gap > reach then return false end
	local off = enemies.facing(enemy.actor, d.x, d.y)
	return off and off <= math.rad(config.enemyFov / 2) and m.clearLine(enemy.x, enemy.y, d.x, d.y, true)
end

local function fly(d, p, dt)
	local m = getMap()
	local dx = (held('RIGHT') and 1 or 0) - (held('LEFT') and 1 or 0)
	local dy = (held('DOWN') and 1 or 0) - (held('UP') and 1 or 0)
	-- Sprint maintenu : vol rapide ; touche « s'allonger » maintenue : vol silencieux.
	local fast, silent = held('SPRINT'), held('PRONE')
	local stick = pad()
	if stick then
		if dx == 0 and dy == 0 then
			dx, dy = axis(stick, 'leftx'), axis(stick, 'lefty')
			-- À la manette : stick à peine poussé, silencieux ; enfoncé, rapide.
			local push = math.sqrt(dx * dx + dy * dy)
			if push > 0 and push < config.padSilent then
				silent, dx, dy = true, dx / config.padSilent, dy / config.padSilent
			end
		end
		local ok, pressed = pcall(stick.isGamepadDown, stick, 'leftstick')
		fast = fast or (ok and pressed == true)
	end
	-- Roue ouverte : le drone reste sur place et le curseur ne bouge pas.
	if state.wheel then dx, dy = 0, 0 end
	local length = math.sqrt(dx * dx + dy * dy)
	if length > 1 then dx, dy = dx / length, dy / length end
	-- Le cocktail emporté alourdit le drone : plus lent, plus bruyant, plus visible.
	local frame = rules.loaded(d) and config.heavy or config
	-- Le sprint l'emporte ; à l'arrêt, il ne coûte et ne s'entend rien de plus.
	fast = fast and (dx ~= 0 or dy ~= 0)
	if fast then silent = false end
	local gait = fast and 'fast' or silent
	local speed = (fast and frame.fastSpeed or silent and frame.silentSpeed or frame.speed) * dt
	d.x, d.y = m.move(d.x, d.y, dx * speed, dy * speed, config.radius)
	state.silent, state.fast = silent, fast
	motor(d, dt, silent)
	if not power(d, p, dt, silent, fast and config.fastDrain or nil) then return end

	local list = enemies.list(world(), p)
	local function sees(x, y) return distance(x, y, d.x, d.y) <= config.viewRadius and m.clearLine(d.x, d.y, x, y) end

	local cx, cy
	if state.wheel then
		cx, cy = state.cursorWorldX or d.x, state.cursorWorldY or d.y
	else
		cx, cy = cursor(d, dt)
	end
	state.cursorWorldX, state.cursorWorldY = cx, cy
	state.hover = nil
	local best = config.pickRadius
	local mode = rules.mode(gait)
	local watched, heard = false, false
	local lure = lureTick(dt)
	for _, enemy in ipairs(list) do
		local seen = sees(enemy.x, enemy.y)
		if seen then
			state.seen[enemy.actor] = true
			local off = distance(enemy.x, enemy.y, cx, cy)
			if off <= best then best, state.hover = off, enemy.actor end
		end
		local gap = distance(enemy.x, enemy.y, d.x, d.y)
		if gap <= frame.hearRadius[mode] then
			heard = true
			if lure then enemies.lure(enemy.actor, d.x, d.y) end
		end
		if watches(m, d, enemy, gap, frame.seeRadius[mode]) then
			watched = true
			if d.spotted and lure then enemies.lure(enemy.actor, d.x, d.y) end
		end
	end

	state.deviceHover = rules.action(d) == 'hack' and abilities.find(devices(), cx, cy) or nil
	hackTick(d, dt)
	rules.prune(d, dt, look)
	local action, hit = rules.strike(d, dt)
	if action then strike(d, action, hit) end

	state.word = rules.detect(d, dt, watched, heard, gait)
	if d.spotted then controller.alarm(d.x, d.y) end
	local lost = threats.update({ state = state, d = d, map = m, list = list, player = p, dt = dt,
		silent = gait, moving = dx ~= 0 or dy ~= 0, fx = fx, sound = sounds_.play,
		alarm = controller.alarm })
	if lost then controller.leave(lost) end
end

--- Retour du drone rappelé, le long du trajet ; le joueur a pu bouger entre-temps.
local function fetch(d, p, dt)
	local m, route = getMap(), d.route
	local px, py = p:getCenter()
	if distance(px, py, d.x, d.y) <= config.pickupRadius and m.clearLine(d.x, d.y, px, py, true) then
		d.status, d.route, d.gauge, d.spotted, d.message = 'stowed', nil, 0, false, nil
		threats.clear(state)
		sounds_.play('select')
		notice('back')
		return
	end
	local target = route.points[route.i]
	-- Trajet fini, joueur parti ailleurs ou porte refermée : on recalcule.
	-- Au plus un calcul par demi-seconde : le parcours d'une grande carte coûte des images.
	route.wait = (route.wait or 0) - dt
	if not target or (route.wait <= 0 and (distance(px, py, route.x, route.y) > 64
		or not m.passable(d.x, d.y, target.x, target.y))) then
		route.wait = 0.5
		local points = m.path(d.x, d.y, px, py, config.radius)
		if not points then
			d.route = nil
			deny('blocked')
			return
		end
		route.points, route.i, route.x, route.y = points, 1, px, py
		target = points[1]
	end
	local step = config.returnSpeed * dt
	local gap = distance(d.x, d.y, target.x, target.y)
	if gap <= step then
		d.x, d.y, route.i = target.x, target.y, route.i + 1
	else
		d.x, d.y = d.x + (target.x - d.x) / gap * step, d.y + (target.y - d.y) / gap * step
	end
end

--- Accroché : muet, immobile, il marque les ennemis qu'il voit à 12 m.
local function markTick(d, m, list, dt)
	for npc, left in pairs(state.perchMarks) do
		state.perchMarks[npc] = left > dt and enemies.alive(npc) and left - dt or nil
	end
	for _, enemy in ipairs(list) do
		if distance(enemy.x, enemy.y, d.x, d.y) <= config.markRadius
			and m.clearLine(d.x, d.y, enemy.x, enemy.y) then
			state.perchMarks[enemy.actor] = config.markKeep
		end
	end
end

--- Cibles armées encore debout ; plus aucune : désarmé.
local function syncTick(d)
	for i = #d.sync, 1, -1 do
		if not enemies.alive(d.sync[i]) then table.remove(d.sync, i) end
	end
	if #d.sync == 0 then
		d.sync, state.syncShot = nil, nil
		notice('disarmed')
	end
end

--- La décharge armée : cibles à 6 m et en vue ; sinon rien, aucune charge dépensée.
local function discharge(d)
	if d.status ~= 'hover' or not d.sync or d.outside or not commandable() then return end
	local m, hit, rest = getMap(), {}, {}
	for _, npc in ipairs(d.sync) do
		local x, y = enemies.position(npc)
		if x and enemies.alive(npc) and distance(x, y, d.x, d.y) <= config.attackRange
			and m.clearLine(d.x, d.y, x, y) and rules.spend(d, 'electro') then
			hit[#hit + 1] = npc
		else
			rest[#rest + 1] = npc
		end
	end
	if #hit == 0 then return end
	d.sync = #rest > 0 and d.electro > 0 and rest or nil
	strike(d, 'electro', hit)
end

--- Le personnage vient de tirer (signal du jeu).
function controller.onShot(weapon)
	local d = state.drone
	if d and d.status == 'hover' and d.sync and not state.syncShot and abilities.firearm(weapon) then
		state.syncShot = config.syncShotDelay
	end
end

--- Drone laissé en l'air : il bourdonne, attire les regards et les pas, et peut être
-- abattu. Les ennemis ne reçoivent que sa position, jamais celle du joueur.
local function hoverTick(d, p, dt)
	-- Accroché au bout d'une seconde ; armé ; ou chargé du cocktail : chacun son profil.
	if d.perch then d.perch.left = d.perch.left - dt end
	local perched = d.perch ~= nil and d.perch.left <= 0
	if d.sync then syncTick(d) end
	local hearReach, seeReach, factor = config.hoverHear, config.hoverSee, 1
	if perched then hearReach, seeReach, factor = 0, config.perchSee, config.perchDrain
	elseif d.sync then hearReach, seeReach, factor = config.syncSee, config.syncSee, config.syncDrain
	elseif rules.loaded(d) then hearReach, seeReach = config.heavy.hoverHear, config.heavy.hoverSee end
	if not perched then motor(d, dt, d.sync ~= nil) end
	if not power(d, p, dt, false, factor) then return end
	if d.route then
		fetch(d, p, dt)
		if d.status ~= 'hover' then return end
	end
	local m = getMap()
	local list = enemies.list(world(), p)
	if perched then markTick(d, m, list, dt) end
	local watched, heard = false, false
	local lure = lureTick(dt)
	for _, enemy in ipairs(list) do
		local gap = distance(enemy.x, enemy.y, d.x, d.y)
		local seen = watches(m, d, enemy, gap, seeReach)
		local hears = gap <= hearReach
		watched, heard = watched or seen or false, heard or hears
		if seen or hears then
			if lure then enemies.lure(enemy.actor, d.x, d.y) end
			if seen or m.clearLine(enemy.x, enemy.y, d.x, d.y, true) then
				enemies.lookAt(enemy.actor, d.x, d.y)
			end
		end
	end
	state.word = rules.detect(d, dt, watched, heard, false)
	if d.spotted then controller.alarm(d.x, d.y) end
	local lost = threats.update({ state = state, d = d, map = m, list = list, player = p, dt = dt,
		silent = false, moving = d.route ~= nil, perched = perched, fx = fx, sound = sounds_.play,
		alarm = controller.alarm })
	if lost then controller.leave(lost) end
end

local function tickWorld(dt)
	local d = state.drone
	local beacon = state.beacon
	if beacon then
		beacon.left, beacon.pulse = beacon.left - dt, beacon.pulse - dt
		if beacon.pulse <= 0 then
			beacon.pulse = config.beaconPulse
			sounds_.play('beacon', beacon.x, beacon.y)
			fx('ring', { x = beacon.x, y = beacon.y })
			controller.alert(beacon.x, beacon.y, config.beaconNoise)
		end
		if beacon.left <= 0 then state.beacon = nil end
	end
	for i = #state.bombs, 1, -1 do
		local bomb = state.bombs[i]
		bomb.left = bomb.left - dt
		if bomb.left <= 0 then
			table.remove(state.bombs, i)
			explode(bomb)
		end
	end
	for i = #state.cocktails, 1, -1 do
		local cocktail = state.cocktails[i]
		cocktail.left = cocktail.left - dt
		if cocktail.left <= 0 then
			table.remove(state.cocktails, i)
			if not abilities.ignite(cocktail.x, cocktail.y, player()) then
				if d then d.molotov = math.min(config.molotov, d.molotov + 1) end
				notice('nofire')
			end
		end
	end
	if state.syncShot then
		state.syncShot = state.syncShot - dt
		if state.syncShot <= 0 then
			state.syncShot = nil
			if d then discharge(d) end
		end
	end
	for npc, left in pairs(state.alerted) do
		state.alerted[npc] = left > dt and enemies.alive(npc) and left - dt or nil
	end
	for npc, left in pairs(state.stuns) do
		if left > dt and enemies.alive(npc) then
			state.stuns[npc] = left - dt
			enemies.hold(npc)
		else
			state.stuns[npc] = nil
		end
	end
	for i = #state.effects, 1, -1 do
		local effect = state.effects[i]
		effect.age = effect.age + dt
		if effect.age > 1.2 then table.remove(state.effects, i) end
	end
	state.static = math.max(0, state.static - dt)
	state.alarmIn = math.max(0, state.alarmIn - dt)
	if state.notice then
		state.notice.left = state.notice.left - dt
		if state.notice.left <= 0 then state.notice = nil end
	end
	local zap = state.zap
	if zap then
		zap.left, zap.cord = zap.left - dt, zap.cord - dt
		if zap.left <= 0 or not d or d.status == 'stowed' or d.status == 'destroyed' then state.zap = nil end
	end
	if d then rules.tickCooldowns(d, dt) rules.recharge(d, dt) end
end

local step

function controller.update(dt)
	step(dt)
	controller.hints()
end

function step(dt)
	dt = tonumber(dt) or 0
	if dt <= 0 then return end
	state.lastTick = now()
	local w, p = world(), player()
	if not (w and p) then return end
	if controller.onTick then controller.onTick() end
	wheelTick()
	local crash = state.crash
	if crash then
		crash.left = crash.left - dt
		local watching = call(p, 'getState') == state.view
		if crash.left <= 0 or not watching or inCutscene() then
			state.crash = nil
			state.static = config.staticTime
			sounds_.play('static')
			if watching then call(p, 'returnToNormal') end
		end
	end
	-- Filet de sécurité : hors pilotage, jamais de tablette en main.
	if tablet.holder() and not (state.launch or state.stow
		or state.drone and state.drone.status == 'flying') then tablet.release() end
	if not controller.equipped(p) then
		local d = state.drone
		cancel()
		if d and d.status == 'flying' then controller.leave('manual') end
		if d and d.status == 'hover' then d.status, d.route = 'landed', nil end
		if d then
			d.perch, d.sync, state.syncShot, state.hover = nil, nil, nil, nil
			threats.clear(state)
		end
		if state.drone or state.saved then session() tickWorld(dt) end
		return
	end
	local d = session()
	pollPad(dt)
	if d.status == 'flying' then
		if controller.inScene() or call(p, 'getState') ~= state.view then
			controller.leave('damage', call(p, 'getState') ~= state.view)
		else
			fly(d, p, dt)
			if d.status == 'flying' then tablet.hold(p) end
		end
	elseif d.status == 'hover' and not inCutscene() and not state.stow then
		hoverTick(d, p, dt)
	end
	if state.testShot then
		state.testShot = state.testShot - dt
		if state.testShot <= 0 or d.status ~= 'flying' then
			state.testShot = nil
			controller.leave('shot')
		end
	end
	gestures(d, p, dt)
	tickWorld(dt)
	-- Un drone posé ou tombé ne reste pas sur un mur, où il serait imprenable.
	if d.status == 'landed' or d.status == 'fallen' then d.x, d.y = getMap().groundSpot(d.x, d.y, config.radius) end
end

--- Ennemis repérés à montrer après le retour au personnage.
function controller.spotted()
	local list = {}
	local d = state.drone
	if d and d.status == 'flying' then return list end
	local function add(npc)
		if enemies.alive(npc) then
			local x, y = enemies.position(npc)
			if x then list[#list + 1] = { x = x, y = y } end
		end
	end
	local recent = now() < state.marksUntil
	if recent then
		for npc in pairs(state.seen) do add(npc) end
	end
	-- Les marques du drone accroché (tant qu'il l'est, et 3 s après avoir perdu l'ennemi).
	if d and d.perch then
		for npc in pairs(state.perchMarks) do
			if not (recent and state.seen[npc]) then add(npc) end
		end
	end
	return list
end

function controller.getMap() return getMap() end

return controller
