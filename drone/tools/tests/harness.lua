-- Faux jeu pour les tests hors jeu : grille, portes, ennemis, joueur, moteur.
package.path = DRONE_FILES .. '/?.lua;' .. package.path

H = { passed = 0, failed = 0 }
function H.check(cond, label)
	if cond then H.passed = H.passed + 1 else H.failed = H.failed + 1 io.write('  ECHEC ' .. label .. '\n') end
end
function H.eq(a, b, label) H.check(a == b, label .. ' (' .. tostring(a) .. ' ~= ' .. tostring(b) .. ')') end
function H.done(name)
	print(string.format('%s : %d ok, %d echecs', name, H.passed, H.failed))
	os.exit(H.failed == 0 and 0 or 1)
end

local config = require('scripts/config')
-- Sans les animations de lancement et de rangement, testées à part.
config.launchTime, config.stowTime = 0, 0
local clock = 100
H.sounds, H.binds, H.handlers, H.receivers = {}, {}, {}, {}
local held = {}
H.held = held

love = {
	timer = { getTime = function() return clock end },
	-- isDown lit les lettres de la disposition, isScancodeDown les positions (les touches
	-- du jeu) : en azerty les deux diffèrent, un mauvais appel ne voit rien.
	keyboard = { isDown = function(k) return held['lettre:' .. k] == true end,
		isScancodeDown = function(k) return held[k] == true end },
	mouse = { isDown = function(b) return held[b] == true end, getPosition = function() return 640, 360 end },
	joystick = { getJoysticks = function() return {} end },
	graphics = {},
}
function H.advance(t) clock = clock + t end

-- Murs : 40 x 30 cases de 16 px ; les ids sont ceux de game/world/walls.lua.
walls = { registeredByID = {
	[1] = { id = 1, virtualHeight = 500 }, [8] = { id = 8, window = true, breakID = 9, virtualHeight = 85 },
	[9] = { id = 9, window = true, virtualHeight = 85 }, [17] = { id = 17, virtualHeight = 100 },
	[21] = { id = 21, virtualHeight = 400 }, [28] = { id = 28, virtualHeight = 0 },
	[29] = { id = 29, virtualHeight = 60 }, [30] = { id = 30, virtualHeight = 60 },
} }
H.W, H.H = 40, 30
H.cells = {}
function H.wall(tx, ty, id) H.cells[ty * H.W + tx] = id end
for _, w in pairs(walls.registeredByID) do
	function w.breakGlass(def, data, hit)
		H.broken = { x = hit.x, y = hit.y }
		H.cells[data.index] = def.breakID
	end
end

H.grid = {
	getTileSize = function() return 16 end,
	getSize = function() return H.W, H.H end,
	worldToIndex = function(_, x, y) return math.floor(y / 16) * H.W + math.floor(x / 16) end,
	getWallID = function(_, i) return H.cells[i] or 0 end,
}

npcAlertnessStates = { STATES = { IDLE = 1, COMBAT = 4 } }
actor = { DAMAGE_TYPE = { MELEE = 'melee', BULLET = 'bullet' } }

function H.npc(x, y, class)
	local n = { x = x, y = y, class = class or 'goon', viewAngle = 0, alert = 1, suspicion = 0,
		maxHealth = 200, taken = {} }
	function n:getCenter() return self.x, self.y end
	function n:isDead() return self.dead == true end
	function n:isUnconscious() return self.ko == true end
	function n:isEnemy() return true end
	function n:getViewAngleRad() return self.viewAngle end
	function n:getAlertnessStateID() return self.alert end
	function n:setSightPos(sx, sy) self.sight = { sx, sy } end
	function n:getState()
		return { goToAlert = function() n.alerted = true end, setCanSearch = function() end }
	end
	function n:getWeapon() return self.gun end
	function n:performMelee() self.swung = true end
	function n:setTargetViewAngleOverride(a) self.turned, self.viewAngle = a, math.rad(a) end
	function n:getViewAngle() return math.deg(self.viewAngle) end
	function n:setViewAngle(a) self.viewAngle = math.rad(a) end
	function n:attemptTalk(line) self.said = line end
	function n:changeSuspicion(v) self.suspicion = self.suspicion + v end
	function n:setPathUseDelay(s) self.held = s end
	function n:setVelocity() end
	function n:knockUnconscious() self.ko = true end
	function n:takeDamage(amount, kind, by, inflictor)
		self.taken[#self.taken + 1] = { amount = amount, kind = kind, by = by, inflictor = inflictor }
		if amount >= self.maxHealth then self.dead = true end
	end
	table.insert(H.world.npcs, n)
	return n
end

-- États de l'acteur, comme game/actors/states/npc_states.lua.
npcStates = { registeredByID = {
	player_main_state = { id = 'player_main_state' },
} }
local main = npcStates.registeredByID.player_main_state
main.mtindex = { __index = main }
function main:onLeave() end
function main:save() return { id = self.id, kickQueued = false } end
function main:update() end
function npcStates:registerNew(data, base)
	assert(not self.registeredByID[data.id], 'id en double')
	self.registeredByID[data.id] = data
	data.mtindex = { __index = data }
	if base then
		data.baseClass = self.registeredByID[base]
		setmetatable(data, data.baseClass.mtindex)
	end
end
npcStates:registerNew({ id = 'player_viewing_camera', onLeave = function() H.cameraLeft = true end,
	init = function(s) s.camX, s.camY = 0, 0 end,
	onEntered = function(s) s:initHUDElements() end,
	save = function() error('la camera sauvegarde sa camera') end }, 'player_main_state')

-- Avatar, comme game/player/player_avatar.lua : une animation par section (jambes, torse),
-- setAnimation(nom, vitesse, type) ne fait rien si le nom joue déjà.
playerAvatar = { SECTIONS = { LEGS = 1, TORSO = 2 }, ANIM_MINE_PLACE = 'mine_place',
	LAYER_COLLECTIONS_BY_ID = { mine_place = {}, aim = {}, death = {} } }
tdas = { ANIMATION_TYPES = { LOOP = 1 } }
local function newAvatar()
	local av = { drawOffX = 0, drawOffY = 0, cur = { 'stand', 'aim' }, speed = { 1, 1 } }
	function av:getCurAnim(section) return self.cur[section] end
	function av:setAnimation(name, speed)
		if not name then return end
		assert(playerAvatar.LAYER_COLLECTIONS_BY_ID[name], 'animation inconnue')
		if self.cur[2] == name then return end
		self.cur[2], self.speed[2] = name, speed or 1
	end
	function av:setAnimSpeed(speed, section) self.speed[section] = speed end
	return av
end

local function newPlayer()
	local p = { PLAYER = true, x = 320, y = 240, weapons = {}, states = {}, dead = false, taken = 0,
		animVar = 'sean', avatar = newAvatar() }
	-- game/actor.lua et player_controller.lua.
	function p:goToAimAnimation() self.avatar:setAnimation('aim', 1, tdas.ANIMATION_TYPES.LOOP) end
	function p:getDrawPosition() return self.x, self.y end
	function p:getAngleRotation() return 90 end
	function p:getCenter() return self.x, self.y end
	function p:getStateObject(id)
		if not self.states[id] then
			local s = setmetatable({ actor = self }, npcStates.registeredByID[id].mtindex)
			if s.init then s:init() end
			self.states[id] = s
		end
		return self.states[id]
	end
	function p:setState(s)
		local old = self.state
		self.state = s
		if old and old.onLeave then old:onLeave(s) end
		if s.onEntered then s:onEntered(old) end
	end
	function p:getState() return self.state end
	function p:returnToNormal() self:setState(self:getStateObject('player_main_state')) end
	function p:getWeaponByID(id) return self.weapons[id] end
	function p:getCameraEnabled() return false end
	function p:setLOSVitals() end
	function p:updateViewData() end
	function p:updatePrevCameraPos() end
	function p:getMaxHealth() return 100 end
	function p:getHealth() return 100 - self.taken end
	function p:takeDamage(a) self.taken = self.taken + a end
	p:returnToNormal()
	return p
end

function H.newWorld()
	H.world = { npcs = {}, objects = {}, mapID = 'test', overrides = {} }
	local w = H.world
	function w:getNPCs() return self.npcs end
	function w:getObjectsByClass(class)
		local list
		for _, o in ipairs(self.objects) do
			if o.class == class then list = list or {} list[#list + 1] = o end
		end
		return list
	end
	function w:getFloorTileGrid() return H.grid end
	function w:getMapID() return self.mapID end
	function w:setWeaponOverride(id, v) self.overrides[id] = v end
	function w:getPhysics()
		return { queryBoundingBox = function(_, x1, y1, x2, y2, cb)
			local i = H.grid:worldToIndex((x1 + x2) / 2, (y1 + y2) / 2)
			local def = walls.registeredByID[H.cells[i]]
			if def then cb({ getUserData = function() return { index = i, getWall = function() return def end } end }) end
		end }
	end
	game.worldObject = w
	return w
end

playerActor = { EVENTS = { FIRED_WEAPON = 'fired' } }
game = { EVENTS = { RESET_STARTED = 'reset', RETURNED_TO_MAIN_MENU = 'menu' } }
getPlayerActor = function() return H.player end
cutscene = { state = { getCutscene = function() return H.scene end } }
camera = { mousePosition = function() return H.mouseX or 0, H.mouseY or 0 end,
	getViewBox = function() return 0, 0, 640, 360 end }
sound = { VOLUME_TYPES = { EFFECTS = 2 },
	play = function(_, n) H.sounds[#H.sounds + 1] = n end,
	playWorld = function(_, n) H.sounds[#H.sounds + 1] = n end }
register = { newSoundData = function(def) H.registered = H.registered or {} H.registered[def.name] = def end }
_T = function(_, default) return default end
translation = { addBulk = function() end }

-- Touches, comme engine/key_binding : les commandes sauvegardées sont là avant les mods.
keyBinding = { COMMANDS = {}, DEFAULT_KEYS = {}, assignedKeys = {}, bound = {}, names = {} }
for command, key in pairs({ UP = 'w', DOWN = 's', LEFT = 'a', RIGHT = 'd', SPRINT = 'lshift', PRONE = 'lctrl',
	INTERACT = 'e', FIRE = 1, AIM = 2, WEAPON1 = '1-keyboard', WEAPON2 = '2-keyboard',
	WEAPON3 = '3-keyboard', WEAPON4 = '4-keyboard', WEAPON5 = '5-keyboard', WEAPON6 = '6-keyboard', RELOAD = 'r' }) do
	-- (les commandes du drone s'ajoutent par bootstrap.bindKey)
	keyBinding.COMMANDS[command] = command
	keyBinding.bound[command] = key
	keyBinding.assignedKeys[key] = command
end
function keyBinding:addCommandName(c, n) self.names[c] = n end
function keyBinding:getCommandKey(c) return self.bound[c] end
function keyBinding:getShortCommandKey(c) return tostring(self.bound[c]):upper() end
function keyBinding:attemptBind(key, c)
	local old = self.bound[c]
	if old then self.assignedKeys[old] = nil end
	self.bound[c], self.assignedKeys[key] = key, c
end

inputService = { addHandler = function(_, h, d) H.handlers[#H.handlers + 1] = { h, d } end,
	isKeyboard = function() return true end }
events = { addDirectReceiver = function(_, r, list) H.receivers[#H.receivers + 1] = { r, list } end }

--- Monde neuf, joueur équipé, contrôleur remis à zéro.
function H.setup()
	H.cells, H.sounds, H.scene, H.broken = {}, {}, nil, nil
	for k in pairs(held) do held[k] = nil end
	H.newWorld()
	H.player = newPlayer()
	H.player.weapons.mod_drone = {}
	local controller = require('scripts/controller')
	require('scripts/state').register()
	controller.hardReset()
	require('scripts/bootstrap').bindKey(controller, require('localization/texts'))
	return controller, H.player, H.world
end

--- Fait tourner le jeu `seconds` secondes par images de 1/30 s.
function H.run(controller, seconds)
	for _ = 1, math.floor(seconds * 30 + 0.5) do
		clock = clock + 1 / 30
		controller.update(1 / 30)
	end
end
H.config = config
return H
