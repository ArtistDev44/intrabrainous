-- DEAD SIGNAL — boîtes de ravitaillement avec le VRAI code du jeu (bytecode extrait).
--
-- Une boîte peut être ramassée par le jeu (touche d'interaction, ou mutator
-- « autograbammo » de difficulty.lua:755) ET par le mod (en passant dessus). Le
-- compte n'est juste que si une seule des deux voies donne chaque cartouche :
-- actor.giveAmmo / getFreeAmmo (game/actor.lua) et ammo_pickup.pickUp /
-- attemptAutoGrab (game/objects/ammo_pickup.lua) sont donc ceux du jeu.
-- Sans _reference/game_extracted, le test s'annonce ignoré et réussit.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/objects/ammo_pickup.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
local controller = require('scripts/controller')
local config = require('scripts/config')
local global_mode = require('scripts/global_mode')
local supply_drops = require('scripts/supply_drops')
local ammo_economy = require('scripts/ammo_economy')
local audio_director = require('scripts/audio_director')
local hud = require('scripts/hud')
local AMMO = config.ammo
local PISTOL, SHOTGUN = AMMO.pistolAmmoID, AMMO.shotgunAmmoID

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
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__unm' }) do meta[op] = function() return 0 end end

local pickupClass
local env = setmetatable({
	require = function(name) return inert(name) end,
	objects = { registerNew = function(class) pickupClass = class end },
	ammo = {
		getLimitID = function(id) return id end,
		getConfig = function() return {
			getWorldQuad = function() return 'quad' end, getDisplayWorld = function() return '' end,
			onAddAmmo = function() end,
		} end,
	},
	_format2 = function() return '' end, _T = function() return '' end,
}, { __index = function(t, key)
	local value = _G[key]
	if value == nil then value = inert(key) end
	rawset(t, key, value)
	return value
end })
for _, path in ipairs({ 'game/actor.lua', 'game/objects/ammo_pickup.lua' }) do
	setfenv(assert(loadfile(ROOT .. path)), env)()
end

local boxes, player, broken
local function newBox()
	local box = setmetatable({ _isValid = true }, { __index = pickupClass })
	box.setQuad = function() end
	box.setPos = function(self, x, y) self.x, self.y = x, y end
	box.assignID = function(self) self.id = #boxes end
	box.onPlacedIntoMap = function(self)
		self.placed = true
		if broken then error('pose impossible') end
	end
	-- entity.lua:2181 : invalide, et sort de la grille d'interaction.
	box.remove = function(self)
		T.assertTrue(self._isValid, 'jamais retirée deux fois')
		self._isValid = false
	end
	boxes[#boxes + 1] = box
	return box
end
_G.objects = { create = function(class) T.assertEqual(class, 'ammo_pickup') return newBox() end }

local names = { 'getPlayerPos', 'updateAmbientOverlay', 'updateDarkness', 'updateHud', 'updateInfection', 'dbg',
	'neutralizeSlomo', 'isPlayerDead', 'pruneZombies', 'driveChase', 'updateZombieMelee', 'updateZombieEffects',
	'updateDeathEffects', 'updateStuckZombies' }
local px, py, sounds, messages = 0, 0, {}, {}
hud.message = function(text) messages[#messages + 1] = text return true end
audio_director.play = function(name) sounds[#sounds + 1] = name return true end
audio_director.setTankLayer = function() end

--- Partie neuve : réserves pistolet et fusil données, joueur au point (0, 0).
local function start(pistol, shotgun)
	boxes, broken, px, py, sounds, messages = {}, false, 0, 0, {}, {}
	player = setmetatable({
		ammo = { [PISTOL] = pistol, [SHOTGUN] = shotgun },
		ammoLimit = { [PISTOL] = AMMO.reserveCap, [SHOTGUN] = AMMO.shotgunReserveCap },
		ammoTotal = { [PISTOL] = pistol, [SHOTGUN] = shotgun },
		onGotAmmo = function() end, onAmmoFull = function() end, goToTakeState = function() end,
	}, { __index = env.actor })
	player.weapon = { id = AMMO.pistolWeaponID, magSize = 17, chamberAmount = 1, mag = 18, maxAmmo = 51 }
	player.getWeapon = function() return player.weapon end
	_G.getPlayerActor = function() return player end
	_G.game = { worldObject = nil }
	for _, name in ipairs(names) do controller[name] = function() end end
	controller.getPlayerPos = function() return px, py end
	controller.features = { waves = true }
	controller.mode, controller.zombies, controller.globalState = 'quarantine', {}, nil
	controller.playerDead, controller.playerWeapon = false, player.weapon
	controller.shotgunWeapon = { id = AMMO.shotgunWeaponID, magSize = 5, chamberAmount = 1, mag = 6, maxAmmo = 25 }
	controller.shotgunGiven, controller.syncTimer = true, 0
	controller.director = { wave = 2, state = 'intermission', queue = {}, aliveByCategory = {}, score = 0,
		update = function() return {} end }
	controller.economy = ammo_economy.new(AMMO)
	controller.economy:reset()
	controller.economy:addWeapon(AMMO.shotgunWeaponID, 5, SHOTGUN, 25, 6, 1)
	controller:syncEconomyFromGame()
	controller.drops = supply_drops.new(AMMO, T.makeRng(5))
end

local function onGround(id)
	local total = 0
	for _, box in ipairs(boxes) do
		if box._isValid and box.ammoID == id then total = total + box:getAmmoAmount() end
	end
	return total
end

local function run(seconds) for _ = 1, seconds * 10 do controller:update(0.1) end end

--- Largage posé loin du joueur (100, 0).
local function supply()
	px = 100
	controller:spawnSupplyDrop()
	px = 0
	T.assertEqual(#boxes, 2, 'une boîte par munition')
end

T.test('largage : deux boîtes du jeu, côte à côte, rien de donné à distance', function()
	start(10, 2)
	supply()
	T.assertEqual(onGround(PISTOL), 36)
	T.assertEqual(onGround(SHOTGUN), 8)
	T.assertTrue(boxes[1].placed and boxes[2].placed)
	T.assertTrue(math.abs(boxes[1].x - boxes[2].x) >= 8, 'les deux se voient')
	run(3)
	T.assertEqual(player:getAmmo(PISTOL), 10)
	T.assertEqual(controller.drops:count(), 2)
end)

T.test('en passant dessus : chaque cartouche donnée une seule fois', function()
	start(10, 2)
	supply()
	px = 100
	run(3)
	T.assertEqual(player:getAmmo(PISTOL), 46)
	T.assertEqual(player:getAmmo(SHOTGUN), 10)
	T.assertEqual(onGround(PISTOL) + onGround(SHOTGUN), 0)
	T.assertEqual(controller.drops:count(), 0)
	T.assertEqual(controller.economy:getReserve(PISTOL), 46, 'le HUD suit la réserve réelle')
	T.assertTrue(#sounds > 0, 'bruit de ramassage')
end)

T.test('jeu et mod dans la même image, dans les deux ordres : total inchangé', function()
	for _, gameFirst in ipairs({ true, false }) do
		for reserve = 0, AMMO.reserveCap do
			start(reserve, 22)
			supply()
			px = 100
			local before = reserve + 36
			for _ = 1, 30 do
				local function grab()
					for _, box in ipairs(boxes) do if box._isValid then box:attemptAutoGrab(player) end end
				end
				if gameFirst then grab() end
				controller:update(0.1)
				if not gameFirst then grab() end
				T.assertEqual(player:getAmmo(PISTOL) + onGround(PISTOL), before, 'réserve ' .. reserve)
				T.assertEqual(player:getAmmo(SHOTGUN) + onGround(SHOTGUN), 30)
				T.assertTrue(player:getAmmo(PISTOL) <= AMMO.reserveCap and player:getAmmo(SHOTGUN) <= 25)
			end
			T.assertEqual(player:getAmmo(PISTOL), math.min(AMMO.reserveCap, before))
			T.assertEqual(player:getAmmo(SHOTGUN), 25, 'le fusil prend 3 cartouches sur 8')
			T.assertEqual(onGround(SHOTGUN), 5, 'le reste attend dans la boîte')
		end
	end
end)

T.test('touche d interaction du jeu à distance : le mod ne redonne rien', function()
	start(10, 2)
	supply()
	boxes[1]:pickUp(player)
	T.assertEqual(player:getAmmo(PISTOL), 46)
	px = 100
	run(2)
	T.assertEqual(player:getAmmo(PISTOL), 46)
	T.assertEqual(controller.drops:count(), 0)
end)

T.test('réserve pleine : la boîte reste, le joueur est prévenu une seule fois', function()
	start(AMMO.reserveCap, 25)
	supply()
	messages = {}
	px = 100
	run(5)
	local warned = 0
	for _, text in ipairs(messages) do if text == 'Reserve pleine' then warned = warned + 1 end end
	T.assertEqual(warned, 1)
	T.assertEqual(onGround(PISTOL), 36)
	T.assertEqual(player:getAmmo(PISTOL), AMMO.reserveCap)
	player:removeAmmo(PISTOL, 40)
	run(2)
	T.assertEqual(player:getAmmo(PISTOL), AMMO.reserveCap - 40 + 36, 'prise dès qu il y a de la place')
end)

-- Le modèle du mod n'est relu qu'une fois par seconde : entre deux, il peut croire
-- la réserve libre. La boîte ne doit pas pour autant passer par pickup().
T.test('modèle en retard ou ramassage du jeu en panne : la boîte garde ses munitions', function()
	start(AMMO.reserveCap, 25)
	supply()
	controller.economy.reserves[PISTOL], controller.economy.reserves[SHOTGUN] = 0, 0
	px = 100
	controller:update(0.1)
	T.assertEqual(onGround(PISTOL) + onGround(SHOTGUN), 44)
	T.assertEqual(controller.drops:count(), 2, 'lots toujours suivis')
	T.assertEqual(controller.economy:getReserve(PISTOL), 0, 'le modèle n invente rien')
	start(10, 2)
	supply()
	for _, box in ipairs(boxes) do box.attemptAutoGrab = function() error('panne') end end
	px = 100
	run(2)
	T.assertEqual(player:getAmmo(PISTOL), 10, 'rien donné hors de la boîte')
	T.assertEqual(onGround(PISTOL), 36)
end)

T.test('durée de vie : la boîte disparaît avec le lot, puis ne donne plus rien', function()
	start(10, 2)
	supply()
	run(AMMO.dropLifetime + 1)
	T.assertEqual(controller.drops:count(), 0)
	T.assertFalse(boxes[1]._isValid)
	T.assertFalse(boxes[2]._isValid)
	px = 100
	run(1)
	T.assertEqual(player:getAmmo(PISTOL), 10)
end)

T.test('plafond : 24 lots au plus, boîtes comprises', function()
	start(0, 0)
	for i = 1, 20 do
		px = i * 200
		controller:spawnSupplyDrop()
	end
	T.assertEqual(controller.drops:count(), AMMO.maxDropsOnGround)
	T.assertEqual(#boxes, AMMO.maxDropsOnGround, 'pas de boîte sans lot')
end)

T.test('lot d un zombie à côté d une boîte : les deux comptent, sans mélange', function()
	start(0, 0)
	supply()
	controller.drops:spawn(100, 0, PISTOL, 5)
	T.assertEqual(controller.drops:count(), 3)
	px = 100
	run(2)
	T.assertEqual(player:getAmmo(PISTOL), 41)
end)

T.test('pose impossible : la boîte à moitié créée part, le lot reste ramassable une fois', function()
	start(10, 2)
	broken = true
	supply()
	T.assertFalse(boxes[1]._isValid)
	T.assertFalse(boxes[2]._isValid)
	px = 100
	run(2)
	T.assertEqual(player:getAmmo(PISTOL), 46)
	T.assertEqual(player:getAmmo(SHOTGUN), 10)
	T.assertEqual(controller.drops:count(), 0)
end)

T.test('remise à zéro : le mod oublie les boîtes, le jeu les retire', function()
	start(10, 2)
	supply()
	controller.drops:reset()
	px = 100
	run(2)
	T.assertEqual(player:getAmmo(PISTOL), 10, 'rien donné après la remise à zéro')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
