-- DEAD SIGNAL — « Achever » avec le VRAI code du jeu (bytecode extrait).
--
-- test_stomp.lua imite l'interaction du jeu : il ne pouvait pas montrer que la touche
-- disparaît dès qu'on vise le corps, ni qu'une carte ou des munitions tombées à côté passent
-- devant lui (29/12/2026 : « l'animation d'élimination n'a pas lieu »).
-- Ici, la liste des choix (objectSelector:update) et la règle de la visée (playerActor et
-- weapon : getCanInteractAimObject) sont celles du jeu ; le décor et les corps sont imités.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré et réussit.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/object_selector.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()

local pace = require('scripts/pace')
local zombie_anim = require('scripts/zombie_anim')
local downed = require('scripts/downed')
local shove = require('scripts/shove')
local bite = require('scripts/bite')
local stomp = require('scripts/stomp')

bite.free = function() return true end
bite.getState = function() return nil end
shove.getState = function() return nil end
zombie_anim.clearLine = function() return true end
zombie_anim.quadOf = function() return { quad = 'q', w = 48, h = 48 } end

-- ---------------------------------------------------------------------------
-- Code du jeu, dans son propre environnement : tout ce qui y manque est inerte
-- ---------------------------------------------------------------------------
local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call(t) return inert(rawget(t, '__name')) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__unm' }) do meta[op] = function() return 0 end end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end

local gameMath = setmetatable({
	radianDifference = function(a, b)
		local d = (a - b) % (2 * math.pi)
		return d > math.pi and d - 2 * math.pi or d
	end,
}, { __index = math })
local env = setmetatable({ require = inert, math = gameMath }, { __index = function(t, key)
	local value = _G[key]
	if value == nil then value = inert(key) end
	rawset(t, key, value)
	return value
end, __newindex = function(t, key, value)
	-- le joueur est une suite d'autres classes du jeu, non chargées : ce qui en vient est inerte
	rawset(t, key, key == 'playerActor' and type(value) == 'table' and setmetatable(value, meta) or value)
end })
env.setmetatable = function(t, mt) return getmetatable(t) == meta and t or setmetatable(t, mt) end
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/extrastring', 'game/player/player_controller', 'game/weapons/weapon', 'game/object_selector' }) do
	-- le catalogue d'armes demande le reste du jeu : la classe de base est déjà posée quand il s'arrête
	pcall(setfenv(assert(loadfile(ROOT .. name .. '.lua')), env))
end

local gameSelector, gamePlayer = env.objectSelector, env.playerActor
local gameWeapon = env.weapons.registeredByID.base_weapon
local PRIORITIES = { VLOW = 0, LOW = 10, MEDIUM = 20, HIGH = 30, VHIGH = 40 } -- game/entity.lua

-- ---------------------------------------------------------------------------
-- Décor : le joueur en (0, 0) regarde vers la droite, rien ne gêne le rayon
-- ---------------------------------------------------------------------------
local player, world, shown
env.walls = { prepareMeleeRay = function() end, revertRayMode = function() end }
_G.getPlayerActor = function() return player end

local function object(x, priority, text)
	return {
		x = x, y = 0, interactPriority = priority,
		getInteractObject = function(self) return self end,
		isValid = function() return true end,
		getCanInteract = function() return true end,
		getObjectQueryPos = function(self) return self.x, self.y end,
		getInteractPriority = function(self) return self.interactPriority end,
		getFixture = function() return nil end,
		getInteractOptions = function(self, by)
			local options = {}
			for _, entry in ipairs(self.interactionList) do
				if not entry.actionCheck or entry.actionCheck(self, by) then options[#options + 1] = entry end
			end
			return { options = options }
		end,
		interactionList = { { getText = function() return text end } },
	}
end

-- le rang d'un ennemi est celui de sa classe : l'instance n'en a pas
local goonClass = { interactPriority = PRIORITIES.VLOW }
goonClass.__index = goonClass

local function zombie(x)
	local npc = object(x, nil, nil)
	npc.animVar, npc.avatar, npc.health, npc.maxHealth = 'v', {}, 70, 70
	npc.finishOff = function(self, by) by:finishOffEnemy(self) end
	npc.startGrabbingBody = function() end
	npc.interactionList = {
		{ interact = npc.startGrabbingBody, actionCheck = function(self) return self.unconscious == true end },
		{ interact = npc.finishOff, actionCheck = function(self) return self.unconscious == true end },
	}
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	function npc:createBlood() end
	function npc:updateBodyInteractionState(on) self.INTERACT = on end
	function npc:die() self.dead = true end
	setmetatable(npc, goonClass)
	pace.noCarry(npc)
	return { actor = npc, category = 'normal' }, npc
end

local owner
local function step(seconds)
	for _ = 1, math.ceil((seconds or 0.02) / 0.02) do
		downed.update(owner, 0.02)
		stomp.update(owner)
	end
end

local function scene(entry, ...)
	stomp.reset()
	downed.reset()
	world = { ... }
	player = {
		state = { id = 'player_main_state' }, aiming = false,
		getCenter = function() return 0, 0 end, getObjectQueryPos = function() return 0, 0 end,
		getViewAngleRad = function() return 0 end, canInteractWithObjects = function() return true end,
		runGenericRaycast = function() return { reset = function() end } end,
		finishOffEnemy = function(self, target) self.state = { id = 'player_finishing_enemy_off', target = target } end,
		-- les deux règles de la visée, telles que le jeu les a écrites
		getCanInteractAimObject = gamePlayer.getCanInteractAimObject,
		getAimObject = function(self) return self.aimObj end,
	}
	player.weapon = { owner = player, getCanInteractAimObject = gameWeapon.getCanInteractAimObject }
	env.game.playerActor = player
	env.game.worldObject = { getPhysics = function() end }
	gamePlayer.INTERACT_RANGE = 50
	gameSelector.blocked = false
	gameSelector.isObjectValid = function() return true end
	gameSelector.quadtree = { query = function() return { unpack(world) } end }
	gameSelector.updateInteractionList = function(_, list) shown = list end
	owner = { zombies = { entry }, mode = 'global' }
	function owner:findZombieEntry(npc) return entry.actor == npc and entry or nil end
	function owner:getPlayerPos() return 0, 0 end
	step()
end

--- Le premier choix de la liste du jeu : celui que montre le cadre et que prend la touche.
local function first()
	shown = {}
	gameSelector:update(player)
	return shown[1]
end

T.test('code du jeu : viser un objet le retire des choix, cesser de viser le rend', function()
	local card = object(30, PRIORITIES.MEDIUM, 'Pick up')
	local z = zombie(400)
	scene(z, card)
	T.assertEqual(first(), card)
	player.aimObj = card
	T.assertEqual(first(), nil, 'la règle qui faisait disparaître « Achever »')
	player.aimObj = nil
	T.assertEqual(first(), card)
end)

T.test('zombie à terre : « Achever » reste proposé quand on le vise, et le geste part', function()
	local z, npc = zombie(30)
	scene(z, npc)
	T.assertEqual(first(), nil, 'debout : rien')
	downed.drop(npc, 20)
	step()
	T.assertEqual(first(), npc)
	player.aiming, player.aimObj = true, npc
	T.assertEqual(first(), npc, 'visé : la touche reste')
	local options = npc:getInteractOptions(player).options
	T.assertEqual(#options, 1)
	options[1].interact(npc, player)
	T.assertEqual(player.state.id, 'player_finishing_enemy_off')
	T.assertEqual(player.state.target, npc)
end)

T.test('corps assommé qui va se relever : visé, il garde sa touche', function()
	local z, npc = zombie(30)
	scene(z, npc)
	npc.unconscious = true
	player.aimObj = npc
	T.assertEqual(first(), npc)
	npc.dead = true
	T.assertEqual(first(), nil, 'mort : la règle du jeu')
end)

T.test('mode Zombie arrêté : la règle du jeu revient', function()
	local z, npc = zombie(30)
	scene(z, npc)
	npc.unconscious = true
	player.aimObj = npc
	T.assertEqual(first(), npc)
	stomp.reset()
	T.assertEqual(first(), nil)
end)

T.test('munitions et carte à côté du corps : « Achever » d\'abord, le butin ensuite', function()
	local z, npc = zombie(30)
	local ammo, card = object(32, PRIORITIES.HIGH, 'Pick up'), object(28, PRIORITIES.MEDIUM, 'Pick up')
	scene(z, ammo, npc, card)
	T.assertEqual(first(), ammo)
	downed.drop(npc, 20)
	step()
	T.assertEqual(first(), npc, 'la touche achève au lieu de ramasser')
	T.assertEqual(shown[2], ammo)
	T.assertEqual(shown[3], card)
	npc:die()
	step()
	T.assertEqual(npc.interactPriority, PRIORITIES.VLOW, 'mort : son rang d\'avant')
	T.assertEqual(rawget(npc, 'interactPriority'), nil)
end)

T.test('relevé : il rend son rang', function()
	local z, npc = zombie(30)
	scene(z, npc)
	downed.drop(npc, 1)
	step()
	T.assertEqual(npc.interactPriority, stomp.PRIORITY)
	step(4)
	T.assertFalse(downed.isDown(npc))
	T.assertEqual(npc.interactPriority, PRIORITIES.VLOW)
end)

os.exit(T.run() and 0 or 1)
