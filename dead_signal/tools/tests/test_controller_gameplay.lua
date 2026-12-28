-- Tests mocks des regles gameplay integree au controleur (aucun jeu lance).
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local controller = require('scripts/controller')
local config = require('scripts/config')
-- zombies posés près du joueur : leur silence de proximité est testé à part (test_zombie_damage.lua)
config.audio.voiceHush = nil
-- valeurs de base : le facteur de dégâts des zombies est testé à part (test_zombie_damage.lua)
config.zombieDamageFactor = 1
local ammo_economy = require('scripts/ammo_economy')
local supply_drops = require('scripts/supply_drops')
local hud = require('scripts/hud')
local audio_director = require('scripts/audio_director')
local zombie_types = require('scripts/zombie_types')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(key, fallback) return fallback end
audio_director.play = function() return true end
audio_director.tankLayerPlaying = false

local messages = {}
local deathStats = nil
local originalGetPlayerPos = controller.getPlayerPos
local originalSpawnZombieAt = controller.spawnZombieAt
hud.message = function(text)
	messages[#messages + 1] = tostring(text)
	return true
end
hud.gameOver = function(stats)
	deathStats = stats
	return true
end

local function resetController()
	controller.economy = nil
	controller.playerWeapon = nil
	controller.shotgunWeapon = nil
	controller.shotgunGiven = false
	controller.drops = nil
	controller.director = nil
	controller.playerDead = false
	controller.gameTime = 0
	controller.runStartTime = 0
	controller.rngState = nil
	controller.mode = 'quarantine'
	controller.zombies = {}
	_G.game = _G.game or {}
	_G.game.difficulty = nil
	messages = {}
	deathStats = nil
	audio_director.tankLayerPlaying = false
end

local function isPool(id)
	for _, known in ipairs(require('scripts/zombie_types').poolIDs) do
		if id == known then return true end
	end
	return false
end

T.test('applyZombieStats : la difficulte modifie vraiment les degats', function()
	resetController()
	_G.getPlayerActor = function()
		return { getMaxHealth = function() return 100 end }
	end
	-- ids du jeu : « Easy », « Normal », « Hard » ; « True » est multiplié par le jeu
	-- Classe normal alignée sur le goon vanilla : damagePercent 0.19 -> 19 PV sur
	-- 100 PV (20 PV sur le joueur vanilla de 105 PV), cadence 0,5 s.
	local expected = { easy_real = 13, easy = 19, normal = 24, ['true'] = 19, custom = 19 }
	for difficulty, damage in pairs(expected) do
		_G.game.difficulty = { id = difficulty }
		local npc = { meleeTiming = { playback = { 1, 1, 1 } } }
		controller:applyZombieStats(npc, 'normal', 1)
		T.assertEqual(npc.meleeDamage, damage, 'degats en ' .. difficulty)
	end
	_G.game.difficulty = nil
end)

T.test('applyZombieStats : les phases melee sont scalees sans modifier la classe', function()
	resetController()
	_G.getPlayerActor = function()
		return { getMaxHealth = function() return 100 end }
	end
	local shared = {
		damage = { 0.2 }, strike = { 0.5 }, block = { 0.6 },
		playback = { 1.2 }, damageMult = { 1 },
	}
	local npc = { meleeTiming = shared }
	-- tank : attackInterval 0.9 contre un strike vanilla de 0.5 -> ratio 1.8
	controller:applyZombieStats(npc, 'tank', 1)
	T.assertTrue(npc.meleeTiming ~= shared)
	T.assertNear(npc.meleeTiming.strike[1], 0.9, 0.00001)
	T.assertNear(npc.meleeTiming.damage[1], 0.36, 0.00001)
	T.assertNear(npc.meleeTiming.block[1], 1.08, 0.00001)
	T.assertNear(npc.meleeTiming.playback[1], 2 / 3, 0.00001)
	T.assertEqual(npc.meleeCooldown, 0)
	T.assertEqual(shared.strike[1], 0.5, 'la table partagee du jeu doit rester intacte')
	T.assertEqual(shared.damage[1], 0.2)
	T.assertEqual(shared.playback[1], 1.2)
	-- normal : aligne sur le goon vanilla, attackInterval 0.5 = strike vanilla ;
	-- ratio 1, les phases restent donc celles du jeu
	local vanilla = { meleeTiming = {
		damage = { 0.2 }, strike = { 0.5 }, block = { 0.6 },
		playback = { 1.2 }, damageMult = { 1 },
	} }
	controller:applyZombieStats(vanilla, 'normal', 1)
	T.assertNear(vanilla.meleeTiming.strike[1], 0.5, 0.00001)
	T.assertNear(vanilla.meleeTiming.damage[1], 0.2, 0.00001)
	T.assertNear(vanilla.meleeTiming.block[1], 0.6, 0.00001)
	T.assertNear(vanilla.meleeTiming.playback[1], 1.2, 0.00001)
end)

T.test('applyZombieStats : degats et cadence verrouilles par classe (alignement vanilla)', function()
	resetController()
	-- Vague 1, difficulte « Normal » (preset easy, meleeMult 1), sans bonus de
	-- vague. Cible : le goon vanilla frappe a 20 PV toutes les 0,5 s ; les autres
	-- classes sont augementees dans la meme proportion (~x1.4 en degats, cadences
	-- divisees par 2) en gardant leurs identites : tank le plus fort et lent,
	-- sprinter rapide mais moins fort, spitter/exploder intermediaires.
	local expected = {
		-- classe     coup a 100 PV, coup a 105 PV (joueur vanilla), cadence (s)
		normal   = { 19, 20, 0.5 },
		sprinter = { 12, 13, 0.33 },
		tank     = { 60, 63, 0.9 },
		spitter  = { 14, 15, 0.6 },
		exploder = { 12, 13, 0.6 },
	}
	for category, want in pairs(expected) do
		for i, playerMax in ipairs({ 100, 105 }) do
			_G.getPlayerActor = function()
				return { getMaxHealth = function() return playerMax end }
			end
			local npc = { meleeTiming = {
				damage = { 0.2 }, strike = { 0.5 }, block = { 0.6 }, playback = { 1.2 },
			} }
			controller:applyZombieStats(npc, category, 1)
			T.assertEqual(npc.meleeDamage, want[i], category .. ' a ' .. playerMax .. ' PV')
			T.assertEqual(npc.__dsFullDamage, want[i], category .. ' plein a ' .. playerMax .. ' PV')
			T.assertNear(npc.meleeTiming.strike[1], want[3], 0.00001, category .. ' cadence')
		end
	end
	-- Le hurleur ne frappe pas : attacks = false et canPerformMelee neutralise.
	_G.getPlayerActor = function() return { getMaxHealth = function() return 105 end } end
	local npc = { meleeTiming = { strike = { 0.5 } } }
	controller:applyZombieStats(npc, 'screamer', 1)
	T.assertEqual(config.zombies.screamer.attacks, false)
	T.assertFalse(npc.canPerformMelee(), 'le hurleur ne frappe jamais')
end)

T.test('PV par classe : la crosse (40 PV) prend environ un tiers de la vie', function()
	resetController()
	-- Vague 1, difficulte « Normal » (healthMult 1), sans bonus : 70 PV de base
	-- acteur x healthMult de classe (formule partagee avec le spawn, controleur:
	-- zombieMaxHealth). Crosse vanilla : 40 PV, 60 par derriere (player_controller).
	local expected = {
		-- classe     PV vague 1, coups de crosse (40), coups par derriere (60)
		normal   = { 105, 3, 2 },
		sprinter = { 80, 2, 2 },
		tank     = { 315, 8, 6 },
		spitter  = { 105, 3, 2 },
		exploder = { 100, 3, 2 },
		screamer = { 75, 2, 2 },
	}
	for category, want in pairs(expected) do
		local hp = controller:zombieMaxHealth(category, 1)
		T.assertEqual(hp, want[1], category .. ' PV vague 1')
		T.assertEqual(math.ceil(hp / 40), want[2], category .. ' : coups de crosse')
		T.assertEqual(math.ceil(hp / 60), want[3], category .. ' : coups par derriere')
	end
	-- Identites verrouillees : tank inchange et de loin le plus resistant ;
	-- majorite en 3 coups, fragiles (sprinter, screamer) en 2.
	T.assertEqual(config.zombies.tank.healthMult, 4.50)
	T.assertEqual(config.zombies.normal.healthMult, 1.50)
	T.assertTrue(config.zombies.screamer.healthMult < config.zombies.sprinter.healthMult,
		'le hurleur reste le plus fragile')
	-- La formule suit la vague et le multiplicateur sante des scenarios (SOURDINE).
	T.assertEqual(controller:zombieMaxHealth('normal', 5), 120, 'vague 5 : x1.14')
	T.assertEqual(controller:zombieMaxHealth('normal', 1, 0.5), 53, 'sante = 0.5')
end)

T.test('decouplage par mode : hors quarantaine et convertis gardent les valeurs d origine', function()
	-- Verrouillage des reglages « Other » : valeurs d'origine exactes pour
	-- ANTIDOTE, SOURDINE, Fuite, cartes globales et convertis.
	local originals = {
		normal   = { healthMultOther = 1.00, damagePercentOther = 0.136, attackIntervalOther = 1.0 },
		sprinter = { healthMultOther = 0.55, damagePercentOther = 0.085, attackIntervalOther = 0.65 },
		tank     = { healthMultOther = 4.50, damagePercentOther = 0.425, attackIntervalOther = 1.8 },
		spitter  = { healthMultOther = 0.85, damagePercentOther = 0.102, attackIntervalOther = 1.2 },
		exploder = { healthMultOther = 0.70, damagePercentOther = 0.085, attackIntervalOther = 1.2 },
		screamer = { healthMultOther = 0.50, damagePercentOther = 0,     attackIntervalOther = 1.2 },
	}
	for category, fields in pairs(originals) do
		for key, want in pairs(fields) do
			T.assertEqual(config.zombies[category][key], want, category .. '.' .. key)
		end
	end
	-- Comportement hors quarantaine (mode 'global' ou sans mode) : degats,
	-- cadence et PV d'origine pour chaque classe qui frappe.
	local expectedOriginal = {
		-- classe     coup a 100 PV, cadence (s), PV vague 1
		normal   = { 14, 1.0, 70 },
		sprinter = { 9, 0.65, 39 },
		tank     = { 43, 1.8, 315 },
		spitter  = { 10, 1.2, 60 },
		exploder = { 9, 1.2, 49 },
	}
	local function checkOriginal(mode, label)
		resetController()
		controller.mode = mode
		_G.getPlayerActor = function() return { getMaxHealth = function() return 100 end } end
		for category, want in pairs(expectedOriginal) do
			local npc = { meleeTiming = {
				damage = { 0.2 }, strike = { 0.5 }, block = { 0.6 }, playback = { 1.2 },
			} }
			controller:applyZombieStats(npc, category, 1)
			T.assertEqual(npc.meleeDamage, want[1], category .. ' degats ' .. label)
			T.assertNear(npc.meleeTiming.strike[1], want[2], 0.00001, category .. ' cadence ' .. label)
			T.assertEqual(controller:zombieMaxHealth(category, 1), want[3], category .. ' PV ' .. label)
		end
	end
	checkOriginal('global', 'mode global')
	checkOriginal(nil, 'sans mode')
	-- Un converti garde les valeurs d'origine MEME sur la map de quarantaine.
	resetController() -- mode = 'quarantine'
	_G.getPlayerActor = function() return { getMaxHealth = function() return 100 end } end
	local converted = { converted = true }
	local npc = { meleeTiming = {
		damage = { 0.2 }, strike = { 0.5 }, block = { 0.6 }, playback = { 1.2 },
	} }
	controller:applyZombieStats(npc, 'normal', 1, converted)
	T.assertEqual(npc.meleeDamage, 14, 'converti en quarantaine : degats d origine')
	T.assertNear(npc.meleeTiming.strike[1], 1.0, 0.00001, 'converti en quarantaine : cadence d origine')
	T.assertEqual(controller:zombieMaxHealth('normal', 1, nil, converted), 70,
		'converti en quarantaine : PV d origine')
	-- Rappel : le mode zombie garde bien les NOUVELLES valeurs.
	local npc2 = { meleeTiming = {
		damage = { 0.2 }, strike = { 0.5 }, block = { 0.6 }, playback = { 1.2 },
	} }
	controller:applyZombieStats(npc2, 'normal', 1)
	T.assertEqual(npc2.meleeDamage, 19, 'quarantaine : nouvelles valeurs conservees')
	T.assertNear(npc2.meleeTiming.strike[1], 0.5, 0.00001, 'quarantaine : cadence 0.5 s')
	T.assertEqual(controller:zombieMaxHealth('normal', 1), 105, 'quarantaine : PV nouveaux conserves')
end)

local function makeMeleeNpc(x, y, range)
	local npc = {
		x = x, y = y, meleeRange = range, queryRange = range,
		attacks = 0, canPerform = true, meleeReady = true,
		dead = false, cooldown = 0,
	}
	function npc:getMeleePosition() return self.x, self.y end
	function npc:getMeleeQueryRange() return nil, nil, self.queryRange end
	function npc:getCenter() return self.x, self.y end
	function npc:isDead() return self.dead end
	function npc:setTargetViewAngleOverride(angle) self.angle = angle end
	function npc:forceViewAngle() self.forced = true end
	function npc:canPerformMelee() return self.canPerform and self.cooldown <= 0 end
	function npc:canMelee() return self.meleeReady end
	function npc:performMelee()
		self.attacks = self.attacks + 1
		self.cooldown = 1
		return true
	end
	return npc
end

local function setMeleePlayer(x, y)
	local player = {}
	function player:getPos() return x, y end
	function player:getCenter() return x, y end
	_G.getPlayerActor = function() return player end
end

T.test('updateZombieMelee : portee, orientation 90 degres et absence de double coup', function()
	resetController()
	setMeleePlayer(0, 50)
	local npc = makeMeleeNpc(0, 0, 60)
	controller.zombies = { { actor = npc, category = 'normal' } }
	T.assertEqual(controller:updateZombieMelee(), 1)
	T.assertEqual(npc.attacks, 1)
	T.assertNear(npc.angle, 90, 0.00001)
	T.assertTrue(npc.forced)
	-- Le vrai canPerformMelee pose le cooldown ; le second appel ne doit rien faire.
	T.assertEqual(controller:updateZombieMelee(), 0)
	T.assertEqual(npc.attacks, 1)
end)

T.test('updateZombieMelee : hors portee et range du query refusent le coup', function()
	resetController()
	setMeleePlayer(0, 100)
	local npc = makeMeleeNpc(0, 0, 33)
	controller.zombies = { { actor = npc, category = 'normal' } }
	T.assertEqual(controller:updateZombieMelee(), 0)
	T.assertEqual(npc.attacks, 0)
	T.assertEqual(npc.angle, nil)
	-- Le troisieme retour de getMeleeQueryRange prime sur meleeRange.
	setMeleePlayer(0, 50)
	npc.meleeRange = 100
	npc.queryRange = 20
	T.assertEqual(controller:updateZombieMelee(), 0)
	npc.queryRange = 60
	T.assertEqual(controller:updateZombieMelee(), 1)
end)

T.test('updateZombieMelee : contact immédiat sans doublon ni coup sur un mort', function()
	resetController()
	setMeleePlayer(0, 20)
	local npc = makeMeleeNpc(0, 0, 33)
	controller.zombies = { { actor = npc, category = 'normal' } }
	local oldImmediate = config.horde.immediateContact
	config.horde.immediateContact = true
	npc.cooldown = 1
	local onCooldown = controller:updateZombieMelee()
	npc.cooldown = 0
	npc.meleeReady = false
	local immediate = controller:updateZombieMelee()
	npc.cooldown = 0
	npc.meleeReady = true
	npc.canPerform = false
	local refused = controller:updateZombieMelee()
	npc.canPerform = true
	npc.dead = true
	local dead = controller:updateZombieMelee()
	config.horde.immediateContact = oldImmediate
	T.assertEqual(onCooldown, 0, 'le cooldown moteur reste obligatoire')
	T.assertEqual(immediate, 1, 'à portée, ne pas attendre l animation')
	T.assertEqual(refused, 0, 'canPerformMelee=false refuse toujours')
	T.assertEqual(dead, 0)
	T.assertEqual(npc.attacks, 1, 'un seul coup réel malgré les appels suivants')
end)

T.test('updateZombieMelee : immediateContact=false conserve le garde animation', function()
	resetController()
	setMeleePlayer(0, 20)
	local npc = makeMeleeNpc(0, 0, 33)
	controller.zombies = { { actor = npc, category = 'normal' } }
	local oldImmediate = config.horde.immediateContact
	config.horde.immediateContact = false
	npc.meleeReady = false
	local blocked = controller:updateZombieMelee()
	npc.meleeReady = true
	local allowed = controller:updateZombieMelee()
	config.horde.immediateContact = oldImmediate
	T.assertEqual(blocked, 0)
	T.assertEqual(allowed, 1)
	T.assertEqual(npc.attacks, 1)
end)

T.test('activateZombieHunt : alerte, canSearch et vraie destination de pathfinding', function()
	resetController()
	local alertCalls, always, canSearch, canUsePath = 0, nil, nil, nil
	local destX, destY, destCalls = nil, nil, 0
	local state = { id = 'idle' }
	function state:goToAlert()
		alertCalls = alertCalls + 1
		self.id = 'goon_alert'
		return true
	end
	function state:setAlways(value) always = value end
	function state:setCanSearch(value) canSearch = value end
	local npc = { grid = {} }
	function npc.grid:worldToGrid(x, y) return x / 16, y / 16 end
	function npc:getState() return state end
	function npc:setCanUsePath(value) canUsePath = value end
	function npc:setDestPos(x, y)
		destX, destY = x, y
		destCalls = destCalls + 1
	end
	local px, py = -123, -456 -- getPos volontairement divergent
	local cx, cy = 123, 456   -- getCenter est la cible canonique
	local player = {
		getPos = function() return px, py end,
		getCenter = function() return cx, cy end,
	}
	T.assertTrue(controller:activateZombieHunt(npc, player, true))
	T.assertEqual(alertCalls, 1)
	T.assertEqual(always, true)
	T.assertEqual(canSearch, true)
	T.assertEqual(canUsePath, true)
	T.assertNear(destX, 123 / 16, 0.00001, 'destination en coordonnées de grille')
	T.assertNear(destY, 456 / 16, 0.00001)
	T.assertEqual(destCalls, 1)
	-- Le pilotage périodique dans la même cellule ne contourne pas le cache.
	T.assertTrue(controller:activateZombieHunt(npc, player, false))
	T.assertEqual(destCalls, 1)
	T.assertEqual(alertCalls, 1)
	-- Une fois en alerte, le pilotage périodique ne réinitialise pas l'état,
	-- mais met bien la destination à jour lorsque la CELLULE change.
	px, py = -200, -300
	cx, cy = 200, 300
	T.assertTrue(controller:activateZombieHunt(npc, player, false))
	T.assertEqual(alertCalls, 1)
	T.assertNear(destX, 200 / 16, 0.00001)
	T.assertNear(destY, 300 / 16, 0.00001)
	T.assertEqual(destCalls, 2, 'changement de cellule : écriture immédiate')
	-- Sans grille, ne jamais revenir à des pixels pris pour des indices.
	npc.grid = nil
	destX, destY = nil, nil
	T.assertTrue(controller:activateZombieHunt(npc, player, false))
	T.assertEqual(destX, nil)
	T.assertEqual(destY, nil)
	T.assertEqual(destCalls, 2)
end)

T.test('giveShotgun : instance reelle 5+1, reserve 25 et modele synchronise', function()
	resetController()
	controller.economy = ammo_economy.new(config.ammo)
	controller.economy:reset()
	local reserves = { ['9x19MM'] = 36, ['12G'] = 0 }
	local player = {}
	function player:addWeapon(w) self.current = w end
	function player:giveAmmo(id, amount)
		reserves[id] = (reserves[id] or 0) + amount
	end
	function player:getAmmo(id) return reserves[id] or 0 end
	function player:getWeapon() return self.current end
	_G.getPlayerActor = function() return player end
	local shotgun = {
		id = config.ammo.shotgunWeaponID,
		magSize = 5,
		chamberAmount = 1,
		mag = 6,
		maxAmmo = 25,
		setOwner = function() end,
	}
	_G.weapons = {
		instantiate = function(self, id)
			T.assertEqual(id, config.ammo.shotgunWeaponID)
			return shotgun
		end,
	}
	controller:giveShotgun()
	T.assertEqual(controller.shotgunGiven, true)
	local model = controller.economy.weapons[config.ammo.shotgunWeaponID]
	T.assertTrue(model ~= nil)
	T.assertEqual(model.magSize, 5)
	T.assertEqual(model.chamberAmount, 1)
	T.assertEqual(model.mag, 6)
	T.assertEqual(ammo_economy.capacity(model), 6)
	T.assertEqual(model.reserveCap, 25)
	T.assertEqual(controller.economy:getReserve(config.ammo.shotgunAmmoID), 6)
	T.assertEqual(controller.economy.activeWeapon, config.ammo.shotgunWeaponID)
	T.assertTrue(messages[#messages]:find('6 loaded + 6 reserve', 1, true) ~= nil)
end)

-- player_controller.lua:3157 addWeapon range l'arme sans chercher un double, et
-- postLoad (7692) rend les armes d'une sauvegarde.
T.test('giveShotgun : le fusil déjà au sac (sauvegarde, campagne) n est pas doublé', function()
	resetController()
	controller.economy = ammo_economy.new(config.ammo)
	controller.economy:reset()
	local owned = { id = config.ammo.shotgunWeaponID, magSize = 5, chamberAmount = 1, mag = 2, maxAmmo = 25 }
	local bag, reserve = { owned }, 3
	_G.getPlayerActor = function() return {
		getWeaponByID = function(_, id)
			for _, w in ipairs(bag) do if w.id == id then return w end end
		end,
		addWeapon = function(_, w) bag[#bag + 1] = w end,
		giveAmmo = function(_, _, amount) reserve = reserve + amount end,
		getAmmo = function() return reserve end,
		getWeapon = function() return owned end,
	} end
	_G.weapons = { instantiate = function(_, id) return { id = id, mag = 6, setOwner = function() end } end }
	controller:giveShotgun()
	T.assertEqual(#bag, 1, 'un seul Remington')
	T.assertEqual(controller.shotgunWeapon, owned)
	T.assertTrue(controller.shotgunGiven)
	T.assertEqual(reserve, 3 + config.ammo.shotgunStartReserve, 'les cartouches sont données')
	T.assertEqual(controller.economy.weapons[owned.id].mag, 2, 'chargeur réel, pas un plein inventé')
end)

T.test('syncEconomyFromGame : P320 total 17+1 et arme active', function()
	resetController()
	controller.economy = ammo_economy.new(config.ammo)
	controller.economy:reset()
	local pistol = {
		id = config.ammo.pistolWeaponID,
		magSize = 17,
		chamberAmount = 1,
		mag = 18,
		maxAmmo = 51,
	}
	controller.playerWeapon = pistol
	local player = {
		getAmmo = function(self, id)
			if id == config.ammo.pistolAmmoID then return 36 end
			return 0
		end,
		getWeapon = function() return pistol end,
	}
	_G.getPlayerActor = function() return player end
	controller:syncEconomyFromGame()
	local model = controller.economy.weapons[config.ammo.pistolWeaponID]
	T.assertEqual(model.mag, 18)
	T.assertEqual(ammo_economy.capacity(model), 18)
	T.assertEqual(model.reserveCap, 51)
	T.assertEqual(controller.economy:totalActive(), 54)
	T.assertEqual(controller.economy.activeWeapon, config.ammo.pistolWeaponID)
end)

T.test('spawnSupplyDrop : un largage avec 9x19MM et 12G apres deblocage', function()
	resetController()
	controller.drops = supply_drops.new(config.ammo, T.makeRng(42))
	controller.shotgunGiven = true
	controller.getPlayerPos = function() return 1000, 1000 end
	controller:spawnSupplyDrop()
	T.assertEqual(controller.drops:count(), 2)
	local found = {}
	for _, drop in pairs(controller.drops.drops) do
		found[drop.ammoID] = drop.amount
	end
	T.assertEqual(found[config.ammo.pistolAmmoID], config.ammo.intermissionPistolDrop)
	T.assertEqual(found[config.ammo.shotgunAmmoID], config.ammo.intermissionShotgunDrop)
	T.assertEqual(#messages, 1)
end)

-- Grille du jeu réduite à une salle de 24 x 14 tuiles : mur plein en colonne 17,
-- porte en colonne 10 (mêmes fonctions que test_horde_groups.lua).
local function roomWorld()
	local width, height = 24, 14
	local stride, states = width + 1, {}
	for gy = 1, height do
		for gx = 1, width do
			local state = (gx == 1 or gy == 1 or gx == width or gy == height) and 2 or 0
			if gx == 10 then state = gy == 6 and 3 or 2 end
			if gx == 17 then state = 2 end
			states[gy * stride + gx] = tostring(state)
		end
	end
	local grid = {}
	function grid:getSize() return width, height end
	function grid:getTileSize() return 16, 16 end
	function grid:getTileIndex(gx, gy) return gy * stride + gx end
	function grid:worldToGrid(x, y) return math.ceil(x / 16), math.ceil(y / 16) end
	return { getPathfindingGrid = function() return states end,
		getFloorTileGrid = function() return grid end }
end

T.test('ravitaillement : toujours sur une tuile rejointe à pied, jamais dans un mur', function()
	resetController()
	local savedGame = rawget(_G, 'game')
	_G.game = { worldObject = roomWorld() }
	local px, py = 5 * 16 - 8, 6 * 16 - 8
	controller.getPlayerPos = function() return px, py end
	controller.shotgunGiven = true
	local places, far, rng = {}, 0, T.makeRng(7)
	for _ = 1, 200 do
		controller.drops = supply_drops.new(config.ammo, rng)
		controller:spawnSupplyDrop()
		T.assertEqual(controller.drops:count(), 2, 'pistolet et fusil')
		local first
		for _, drop in pairs(controller.drops.drops) do
			local gx, gy = math.ceil(drop.x / 16), math.ceil(drop.y / 16)
			T.assertTrue(gx > 1 and gx < 17 and gx ~= 10 and gy > 1 and gy < 14,
				'dans un mur ou la pièce close : tuile ' .. gx .. ',' .. gy)
			local dist = math.sqrt((drop.x - px) ^ 2 + (drop.y - py) ^ 2)
			T.assertTrue(dist <= config.ammo.supplyMaxDistance, 'trop loin : ' .. dist)
			if dist >= config.ammo.supplyMinDistance then far = far + 1 end
			first = first or drop
			T.assertTrue(math.abs(first.x - drop.x) < 24 and first.y == drop.y, 'un seul largage')
			places[gx .. ',' .. gy] = true
		end
	end
	T.assertEqual(far, 400, 'la distance minimale est tenue quand la place existe')
	local different = 0
	for _ in pairs(places) do different = different + 1 end
	T.assertTrue(different > 10, 'positions variées : ' .. different)
	_G.game = savedGame
end)

T.test('ravitaillement : aucune tuile à bonne distance, il tombe aux pieds du joueur', function()
	resetController()
	local savedGame = rawget(_G, 'game')
	controller.getPlayerPos = function() return 1000, 1000 end
	for _, world in ipairs({ false, roomWorld() }) do
		_G.game = { worldObject = world or nil }
		controller.drops = supply_drops.new(config.ammo, T.makeRng(7))
		controller:spawnSupplyDrop()
		T.assertEqual(controller.drops:count(), 1, 'ravitaillement jamais perdu')
		for _, drop in pairs(controller.drops.drops) do
			T.assertTrue(math.abs(drop.x - 1000) < 24 and drop.y == 1000, 'sous les pieds du joueur')
		end
	end
	_G.game = savedGame
end)

T.test('onPlayerDeath : vagues terminees et temps de jeu sans pause', function()
	resetController()
	controller.director = {
		wavesCompleted = 3,
		score = 200,
		totalKills = { normal = 2, sprinter = 1, tank = 0 },
		gameOver = function() end,
	}
	controller.gameTime = 65
	controller.runStartTime = 5
	controller.rngState = 42
	controller:onPlayerDeath()
	T.assertTrue(deathStats ~= nil)
	T.assertEqual(deathStats.waves, 3)
	T.assertEqual(deathStats.score, 200)
	T.assertEqual(deathStats.timeText, '1:00')
	T.assertEqual(deathStats.seed, 42)
end)

T.test('spawnZombie : marqueur trop proche saute et maxSpawnAttempts strict', function()
	resetController()
	controller.spawnPoints = {
		{ x = 100, y = 0 },
		{ x = 600, y = 0 },
		{ x = 700, y = 0 },
	}
	controller.getPlayerPos = function() return 0, 0 end
	local spawnCalls = {}
	controller.spawnZombieAt = function(self, category, x, y)
		spawnCalls[#spawnCalls + 1] = { category = category, x = x, y = y }
		return spawnCalls[#spawnCalls]
	end
	local oldMax = config.spawn.maxSpawnAttempts
	config.spawn.maxSpawnAttempts = 12
	local entry = controller:spawnZombie('normal', 1)
	T.assertTrue(entry ~= nil)
	T.assertEqual(entry.x, 600, 'le marqueur a 100 px ne doit pas etre utilise')
	T.assertEqual(#spawnCalls, 1)

	-- Avec un seul essai, le premier point trop proche fait echouer la demande
	-- sans atteindre le second marqueur pourtant valide.
	spawnCalls = {}
	config.spawn.maxSpawnAttempts = 1
	local refused = controller:spawnZombie('normal', 1)
	config.spawn.maxSpawnAttempts = oldMax
	controller.getPlayerPos = originalGetPlayerPos
	controller.spawnZombieAt = originalSpawnZombieAt
	T.assertEqual(refused, nil)
	T.assertEqual(#spawnCalls, 0)
end)

T.test('spawnZombie : position joueur inconnue interdit tout spawn', function()
	resetController()
	controller.spawnPoints = { { x = 1000, y = 0 } }
	controller.getPlayerPos = function() return nil, nil end
	local called = false
	controller.spawnZombieAt = function() called = true end
	local entry = controller:spawnZombie('normal', 1)
	controller.getPlayerPos = originalGetPlayerPos
	controller.spawnZombieAt = originalSpawnZombieAt
	T.assertEqual(entry, nil)
	T.assertFalse(called)
end)

T.test('updateStuckZombies : action reposition hereditee sans setPos, cible joueur reaffirmee', function()
	resetController()
	controller.horde = nil
	controller.hordeSeq = 0
	controller.gameTime = 16
	local player = { slowdown = 1 }
	function player:getPos() return -500, -600 end
	function player:getCenter() return 120, 240 end
	_G.getPlayerActor = function() return player end
	local setPosCalls, cancelCalls, dest = 0, 0, nil
	local npc = { grid = {} }
	function npc.grid:worldToGrid(x, y) return x / 16, y / 16 end
	function npc:getCenter() return 10, 10 end
	function npc:setPos() setPosCalls = setPosCalls + 1 end
	function npc:cancelPathfind() cancelCalls = cancelCalls + 1 end
	function npc:setCanUsePath() end
	function npc:setDestPos(x, y) dest = { x, y } end
	local entry = { actor = npc, category = 'normal', wave = 1 }
	controller.zombies = { entry }
	controller:registerHordeZombie(npc, 'normal', 10, 10, true)
	controller.aiTracker = { update = function() return 'reposition' end }
	controller:updateStuckZombies()
	T.assertEqual(setPosCalls, 0, 'jamais de teleportation de recuperation')
	T.assertEqual(cancelCalls, 0, 'une action inconnue ne relance pas le pathfinding')
	T.assertEqual(dest[1], 120 / 16)
	T.assertEqual(dest[2], 240 / 16)
	controller.aiTracker.update = function() return 'unblock' end
	controller:updateStuckZombies()
	T.assertEqual(setPosCalls, 0)
	T.assertEqual(cancelCalls, 1)
	T.assertEqual(dest[1], 120 / 16, 'destination canonique dans la meme frame')
	T.assertEqual(dest[2], 240 / 16)
	controller.aiTracker = nil
	controller.getPlayerPos = originalGetPlayerPos
end)

T.test('spawnZombie : la horde directionnelle choisit le cote le plus proche', function()
	resetController()
	controller.spawnPoints = {
		{ x = 100, y = 0 },       -- trop proche : exclu
		{ x = 600, y = 0 },       -- est
		{ x = 0, y = 600 },       -- sud, cible de l'angle pi/2
		{ x = -600, y = 0 },      -- ouest
	}
	controller.getPlayerPos = function() return 0, 0 end
	local calls = {}
	local originalAt = controller.spawnZombieAt
	local oldMax = config.spawn.maxSpawnAttempts
	config.spawn.maxSpawnAttempts = 12
	controller.spawnZombieAt = function(self, category, x, y)
		calls[#calls + 1] = { category = category, x = x, y = y }
		return calls[#calls]
	end
	local ok, err = pcall(function()
		local entry = controller:spawnZombie('normal', 1, {
			directional = true, angle = math.pi / 2,
		})
		T.assertTrue(entry ~= nil)
		T.assertEqual(#calls, 1)
		T.assertEqual(calls[1].x, 0)
		T.assertEqual(calls[1].y, 600)
		-- Le meme angle modulo 2*pi doit donner le meme choix.
		calls = {}
		controller:spawnZombie('normal', 1, {
			directional = true, angle = math.pi / 2 + 2 * math.pi,
		})
		T.assertEqual(calls[1].x, 0)
		T.assertEqual(calls[1].y, 600)
	end)
	controller.spawnZombieAt = originalAt
	controller.getPlayerPos = originalGetPlayerPos
	config.spawn.maxSpawnAttempts = oldMax
	if not ok then error(err) end
end)

T.test('spawnZombie : le mode directionnel respecte le plafond d essais', function()
	resetController()
	controller.spawnPoints = {
		{ x = 600, y = 0 },
		{ x = 0, y = 600 },
	}
	controller.getPlayerPos = function() return 0, 0 end
	local calls = 0
	local originalAt = controller.spawnZombieAt
	local oldMax = config.spawn.maxSpawnAttempts
	config.spawn.maxSpawnAttempts = 1
	controller.spawnZombieAt = function() calls = calls + 1; return nil end
	local ok, err = pcall(function()
		local entry = controller:spawnZombie('normal', 1, {
			directional = true, angle = math.pi / 2,
		})
		T.assertEqual(entry, nil)
		T.assertEqual(calls, 1, 'un seul marqueur tente malgre le repli disponible')
	end)
	controller.spawnZombieAt = originalAt
	controller.getPlayerPos = originalGetPlayerPos
	config.spawn.maxSpawnAttempts = oldMax
	if not ok then error(err) end
end)

T.test('sang vert : le plafond supprime le plus ancien sans fuite de references', function()
	resetController()
	controller.bloodSplats = {}
	local oldCap = config.fx.maxBloodSplats
	local oldRegistered = zombie_types.bloodRegistered
	local oldType = zombie_types.bloodTypeID
	config.fx.maxBloodSplats = 2
	zombie_types.bloodRegistered = true
	zombie_types.bloodTypeID = 'ds_green_blood'
	local removed = 0
	local created = {}
	local function originalCreateBlood(npc, bloodType, dx, dy)
		local splat = { bloodType = bloodType, dx = dx, dy = dy }
		function splat:remove() removed = removed + 1 end
		created[#created + 1] = splat
		return splat
	end
	local ok, err = pcall(function()
		local first = controller:createZombieBlood({}, originalCreateBlood, nil, 1, 2)
		local second = controller:createZombieBlood({}, originalCreateBlood, nil, 3, 4)
		local third = controller:createZombieBlood({}, originalCreateBlood, nil, 5, 6)
		T.assertTrue(first ~= nil and second ~= nil and third ~= nil)
		T.assertEqual(#controller.bloodSplats, 2)
		T.assertEqual(removed, 1)
		T.assertTrue(isPool(created[1].bloodType), 'une des flaques vertes : ' .. tostring(created[1].bloodType))
		T.assertEqual(controller.bloodSplats[1], second)
		T.assertEqual(controller.bloodSplats[2], third)
		config.fx.maxBloodSplats = 0
		T.assertEqual(controller:createZombieBlood({}, originalCreateBlood), nil)
		T.assertEqual(#created, 3, 'aucun splat cree quand le plafond est zero')
	end)
	config.fx.maxBloodSplats = oldCap
	zombie_types.bloodRegistered = oldRegistered
	zombie_types.bloodTypeID = oldType
	controller.bloodSplats = {}
	if not ok then error(err) end
end)

T.test('grognements : refusé faute de place, un zombie garde son tour', function()
	resetController()
	local oldPlayAt, oldDistance = audio_director.playAt, audio_director.audibleDistance
	local answer, asked = 'busy', 0
	audio_director.playAt = function()
		asked = asked + 1
		return true, nil, false, answer
	end
	audio_director.audibleDistance = function() return 10 end
	controller.zombies = { { actor = {}, category = 'normal', voiceTimer = 0 } }
	controller.voiceGate = 0
	local ok, err = pcall(function()
		controller:updateVoices(0.01)
		T.assertTrue(controller.zombies[1].voiceTimer <= 0, 'il attend une place')
		controller:updateVoices(config.audio.voiceGap)
		T.assertEqual(asked, 2)
		answer = nil
		controller:updateVoices(config.audio.voiceGap)
		T.assertTrue(controller.zombies[1].voiceTimer > 1, 'il a grogné')
	end)
	audio_director.playAt, audio_director.audibleDistance = oldPlayAt, oldDistance
	controller.zombies = {}
	if not ok then error(err, 0) end
end)

T.test('grognements : entre deux voix, aucune distance calculée', function()
	resetController()
	local oldPlayAt, oldDistance = audio_director.playAt, audio_director.audibleDistance
	local measured, played = 0, 0
	audio_director.playAt = function() played = played + 1 end
	audio_director.audibleDistance = function() measured = measured + 1 return 10 end
	controller.zombies = {}
	for i = 1, 30 do
		controller.zombies[i] = { actor = {}, category = 'normal', voiceTimer = 0 }
	end
	controller.voiceGate = 0
	local ok, err = pcall(function()
		controller:updateVoices(0.01)
		T.assertEqual(played, 1)
		T.assertEqual(measured, 30, 'chacun est mesuré pour trouver le plus proche')
		for _ = 1, 10 do controller:updateVoices(0.01) end
		T.assertEqual(played, 1, 'voiceGap pas encore écoulé')
		T.assertEqual(measured, 30, 'personne ne peut grogner : rien à mesurer')
		controller:updateVoices(config.audio.voiceGap)
		T.assertEqual(played, 2, 'le tour suivant arrive à l heure')
	end)
	audio_director.playAt, audio_director.audibleDistance = oldPlayAt, oldDistance
	controller.zombies = {}
	if not ok then error(err, 0) end
end)

T.test('grognements : le plus proche d abord, jamais en choeur, muets hors de portée', function()
	resetController()
	local oldPlayAt, oldSpatial, oldCamera = audio_director.playAt, audio_director.spatial, _G.camera
	local heard = {}
	audio_director.playAt = function(name, npc, volume)
		heard[#heard + 1] = { name = name, npc = npc, volume = volume, at = controller.gameTime }
	end
	audio_director.spatial = {}
	for _, names in pairs(audio_director.voiceVariants) do
		for _, name in ipairs(names) do audio_director.spatial[name] = { reach = 1000 } end
	end
	_G.camera = { getCenter = function() return 0, 0 end }
	local function zombie(x, category, fields)
		local z = { actor = { getCenter = function() return x, 0 end }, category = category }
		for k, v in pairs(fields or {}) do z[k] = v end
		return z
	end
	local ok, err = pcall(function()
		controller.voiceGate, controller.gameTime = 0, 0
		controller.zombies = {
			zombie(5000, 'normal', { voiceTimer = 0 }),
			zombie(600, 'tank', { voiceTimer = 0 }),
			zombie(100, 'sprinter', { voiceTimer = 0 }),
			zombie(300, 'spitter', { voiceTimer = 0, senses = true }),
			zombie(900, 'normal', { voiceTimer = 0 }),
			zombie(400, 'exploder', { voiceTimer = 0 }),
			zombie(450, 'screamer', { voiceTimer = 0 }),
		}
		controller:updateVoices(0.01)
		T.assertEqual(#heard, 1, 'un seul grognement à la fois')
		T.assertEqual(heard[1].npc, controller.zombies[3].actor)
		for _ = 1, 600 do
			controller.gameTime = controller.gameTime + 0.05
			controller:updateVoices(0.05)
		end
		local names, last = {}, -1
		for _, h in ipairs(heard) do
			T.assertTrue(h.npc ~= controller.zombies[1].actor, 'hors de portée')
			T.assertTrue(h.at == 0 or h.at - last >= config.audio.voiceGap - 0.051)
			last = h.at
			names[h.name] = (names[h.name] or 0) + 1
			if h.npc == controller.zombies[4].actor then
				T.assertEqual(h.volume, config.audio.calmVoiceVolume, 'calme : moins fort')
			else
				T.assertEqual(h.volume, nil)
			end
		end
		-- 30 s : chaque espèce a sa propre voix et s'est fait entendre.
		for _, name in ipairs({ 'ds_external_moan_normal', 'ds_external_growl_sprinter',
			'ds_external_moan_tank', 'ds_external_gargle_spitter',
			'ds_external_wheeze_exploder', 'ds_external_whimper_screamer' }) do
			T.assertTrue((names[name] or 0) >= 2, name .. ' : ' .. tostring(names[name]))
		end
	end)
	audio_director.playAt, audio_director.spatial, _G.camera = oldPlayAt, oldSpatial, oldCamera
	controller.zombies = {}
	if not ok then error(err, 0) end
end)

T.test('updateZombieEffects : grognement et trace de sang sont réellement déclenchés', function()
	resetController()
	controller.bloodSplats = {}
	local oldCap = config.fx.maxBloodSplats
	local oldRegistered = zombie_types.bloodRegistered
	local oldPlay = audio_director.play
	local oldFailed = audio_director.failed
	audio_director.failed = {}
	config.fx.maxBloodSplats = 8
	config.fx.bloodInterval = 1.0
	config.fx.bloodMoveThreshold = 4
	zombie_types.bloodRegistered = true
	local sounds = {}
	audio_director.play = function(name, x, y)
		sounds[#sounds + 1] = { name = name, x = x, y = y }
		return true
	end
	local bloodCalls = {}
	local npc = {
		getCenter = function() return 10, 0 end,
		createBlood = function(self, bloodType, dx, dy)
			bloodCalls[#bloodCalls + 1] = { bloodType = bloodType, dx = dx, dy = dy }
			local splat = {}
			function splat:remove() end
			return splat
		end,
	}
	controller.zombies = {
		{ actor = npc, category = 'normal', lastEffectX = 0, lastEffectY = 0,
			voiceTimer = 0, bloodTimer = 0 },
	}
	local ok, err = pcall(function()
		controller:updateZombieEffects(1.1)
		T.assertEqual(#bloodCalls, 1)
		T.assertTrue(isPool(bloodCalls[1].bloodType), 'une des flaques vertes : ' .. tostring(bloodCalls[1].bloodType))
		T.assertEqual(#controller.bloodSplats, 1)
		T.assertTrue(#sounds >= 1)
		T.assertEqual(sounds[1].name, 'ds_external_moan_normal')
		T.assertEqual(sounds[1].x, 10)
		local count = #bloodCalls
		controller:updateZombieEffects(0)
		T.assertEqual(#bloodCalls, count, 'dt zero ne doit rien déclencher')
		-- Si la source externe est refusée par le moteur, la voix synthétisée
		-- reste utilisée au lieu de laisser un zombie muet.
		audio_director.failed = {
			ds_external_moan_normal = 'mock refusal',
			ds_external_groan_normal = 'mock refusal',
			ds_external_growl_normal = 'mock refusal',
			ds_external_snarl_normal = 'mock refusal',
			ds_external_rattle_normal = 'mock refusal',
		}
		sounds = {}
		controller.zombies[1].voiceTimer = 0
		controller.voiceGate = 0
		controller:updateZombieEffects(0.1)
		T.assertEqual(sounds[1].name, 'ds_growl_normal')
	end)
	audio_director.play = oldPlay
	audio_director.failed = oldFailed
	config.fx.maxBloodSplats = oldCap
	zombie_types.bloodRegistered = oldRegistered
	controller.zombies = {}
	controller.bloodSplats = {}
	if not ok then error(err) end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
