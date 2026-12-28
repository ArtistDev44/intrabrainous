-- Bonus entre les vagues : tirage, effets, sauvegarde intacte, fenêtre, jeu jamais figé.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
local clock = 1000
_G.love = { timer = { getTime = function() return clock end }, keyboard = {} }
_G.actor = { EVENTS = { DIED = 'died' } }
_G.game = { EVENTS = { MAP_LOADED = 'map', FINISHED_LOAD = 'finished',
	RESET_STARTED = 'reset', RESET_FINISHED = 'reset_end' } }

local config = require('scripts/config')
local wave_bonus = require('scripts/wave_bonus')
local bonus_window = require('scripts/bonus_window')
local nvg_battery = require('scripts/nvg_battery')
local hud = require('scripts/hud')
local log = require('scripts/log')
local controller = require('scripts/controller')

local logs, messages = {}, {}
log.write = function(msg) logs[#logs + 1] = msg end
hud.message = function(text) messages[#messages + 1] = text end

local function logged(text) return table.concat(logs, '\n'):find(text, 1, true) ~= nil end

-- --- Joueur du jeu, d'après les dumps ----------------------------------------------
local Player = {}
Player.__index = Player
function Player:getMaxHealth() return self.maxHealth end
function Player:setMaxHealth(v) self.maxHealth = v end
function Player:getHealth() return self.health end
function Player:setHealth(v) self.health = v end
function Player:changeHealth(d) self.health = math.max(0, self.health + d) end
function Player:getHealthPotential() return self.health + self.healthRegen end
function Player:getFootstepNoiseMultiplier() return self.gearNoise end
function Player:getMeleeDamage(target)
	if self.weapon and self.weapon.meleeDamage then return self.weapon.meleeDamage, 'lethal' end
	return target == 'back' and 60 or 40, 'blunt'
end
function Player:getWeapons() return self.weapons end
function Player:getFreeAmmo(id) return self.limit[id] - self.ammo[id] end
function Player:giveAmmo(id, n) self.ammo[id] = self.ammo[id] + n end
function Player:saveEquipment(data) data.health = self.health end
function Player:saveInterLevelData(data)
	data.health, data.healthRegen = self.health, self.healthRegen
	data.gearNoise = nil
end
function Player:save()
	local data = {}
	self:saveInterLevelData(data)
	return data
end

local Weapon = {}
Weapon.__index = Weapon
function Weapon:_setupReloadLength(data) return data * self.reloadSpeedMultiplier end

local function newWeapon(owner)
	return setmetatable({ reloadSpeedMultiplier = 1, owner = owner }, Weapon)
end

local function newPlayer()
	local p = setmetatable({ PLAYER = true, maxHealth = 105, health = 105, healthRegen = 0,
		gearNoise = 0.8, ammo = { ['9x19MM'] = 51, ['12G'] = 0 }, limit = { ['9x19MM'] = 51, ['12G'] = 25 } },
		Player)
	p.weapons = { newWeapon(p) }
	return p
end

--- Interface du jeu. holds : pauses demandées ; o.fail : méthode qui échoue.
local function newGame(o)
	o = o or {}
	local f = { holds = {}, held = false, frames = 0, handlers = {}, keyboard = true, popups = {} }
	local function maybe(name) if o.fail == name then error('panne ' .. name) end end
	_G.game.createPopup = function(_, title, text)
		maybe('createPopup')
		local p = { buttons = {}, title = title, text = text, isVisible = o.hidden ~= true }
		for _, name in ipairs({ 'setAnimated', 'setAlphaTarget', 'bringUp', 'center' }) do
			p[name] = function() maybe(name) end
		end
		-- close_button.lua:13 : le bouton ferme la fenêtre, sauf skipKillOnClick.
		function p:addButton(_, label, callback)
			maybe('addButton')
			local b = { text = label }
			function b.setText(_, value) b.text = value end
			function b.setSkipKillOnClick(_, value) b.skip = value end
			function b.click()
				if p.dead then return end
				if not b.skip then p:kill() end
				callback(b)
			end
			self.buttons[#self.buttons + 1] = b
			return b
		end
		function p:kill()
			if self.dead then return end
			maybe('kill')
			self.dead = true
			if self.pushed then f.frames = f.frames - 1 end
			if self.onKill then self:onKill() end
		end
		f.popup = p
		f.popups[#f.popups + 1] = p
		return p
	end
	_G.frameController = {
		push = function(_, p) maybe('push') p.pushed = true f.frames = f.frames + 1 end,
		getFrameCount = function() return f.frames end,
	}
	_G.dialogueHandler = { isActive = function() return f.dialogue == true end }
	_G.cutscene = { state = { getCutscene = function() return f.scene end } }
	_G.mainMenu = { getIngameMenuCreated = function() return f.menu end,
		setIngameMenuCreated = function(_, state) f.holds[#f.holds + 1] = state f.held = state end }
	_G.inputService = {
		isKeyboard = function() return f.keyboard end,
		addHandler = function(_, h, depth) maybe('addHandler') T.assertTrue(depth > 100) f.handlers[1] = h end,
		removeHandler = function(_, h) if f.handlers[1] == h then f.handlers[1] = nil end end,
	}
	function f.key(key) return f.handlers[1] and f.handlers[1]:handleKeyPress(key) end
	function f.pad(button) return f.handlers[1] and f.handlers[1]:onJoyPress(button) end
	return f
end

local function newOwner(features)
	messages, logs, clock = {}, {}, 1000
	local player = newPlayer()
	_G.getPlayerActor = function() return player end
	local owner = { features = features or { zombie = true, waves = true, night = true },
		makeRng = function(seed) return T.makeRng(seed) end, holdGame = controller.holdGame,
		battery = nvg_battery.new(config.battery), shotgunGiven = true,
		syncEconomyFromGame = function(self) self.synced = true end }
	T.assertTrue(wave_bonus.attach(owner, 42))
	return owner, player
end

-- --- Tirage --------------------------------------------------------------------
T.test('tirage : trois bonus différents, même graine = même choix', function()
	for seed = 1, 50 do
		local a, b = wave_bonus.new(config.bonus, T.makeRng(seed)), wave_bonus.new(config.bonus, T.makeRng(seed))
		for _ = 1, 5 do
			local x, y, seen = a:draw(), b:draw(), {}
			T.assertEqual(#x, 3)
			for i, def in ipairs(x) do
				T.assertEqual(def.id, y[i].id)
				T.assertFalse(seen[def.id] == true)
				seen[def.id] = true
			end
		end
	end
end)

T.test('plafond : un bonus au maximum n est plus proposé, les immédiats restent', function()
	local state = wave_bonus.new(config.bonus, T.makeRng(1))
	for _, def in ipairs(wave_bonus.LIST) do
		for _ = 1, 10 do state:take(def.id) end
		T.assertEqual(state:count(def.id), def.instant and 0 or config.bonus.list[def.id].max)
	end
	for _ = 1, 20 do
		local ids = {}
		for _, def in ipairs(state:draw()) do ids[#ids + 1] = def.id end
		table.sort(ids)
		T.assertTableEqual(ids, { 'ammo', 'heal' })
	end
	T.assertEqual(#state:draw(function() return false end), 0)
end)

local function offered(owner, player)
	-- Même filtre que la fenêtre : on lit ses boutons sur beaucoup de tirages.
	local f, seen = newGame(), {}
	for _ = 1, 60 do
		wave_bonus.onEvent(owner, { type = 'wave_end', wave = 1 })
		wave_bonus.update(owner, 2)
		if not f.popup or f.popup.dead then break end
		for _, b in ipairs(f.popup.buttons) do seen[b.text:match('%d%. (.-) :')] = true end
		f.popup:kill()
	end
	T.assertFalse(f.held)
	return seen
end

T.test('choix utiles seulement : lunettes sans Vision nocturne, soin et munitions sans besoin', function()
	local seen = offered(newOwner({ waves = true, night = false }))
	T.assertFalse(seen['Longer battery'] or seen['Fast charge'] or false)
	T.assertTrue(seen['Quick hands'] and seen['Tougher'] and seen['Soft steps'] and seen['Strong arm'])
	T.assertEqual(seen['First aid'], nil, 'pleine santé')
	local owner, player = newOwner()
	player.health, player.ammo['12G'] = 40, 25
	seen = offered(owner)
	T.assertTrue(seen['Longer battery'] and seen['Fast charge'] and seen['First aid'])
	T.assertEqual(seen['Ammunition'], nil, 'réserves pleines')
	owner, player = newOwner()
	T.assertTrue(offered(owner)['Ammunition'])
end)

-- --- Effets --------------------------------------------------------------------
T.test('effets cumulés, puis valeurs d origine à la remise à zéro', function()
	local owner, player = newOwner()
	for _, id in ipairs({ 'battery', 'recharge', 'reload', 'quiet', 'melee' }) do
		T.assertTrue(wave_bonus.give(owner, id) and wave_bonus.give(owner, id), id)
	end
	T.assertNear(owner.battery.options.drainTime, config.battery.drainTime * 1.5, 1e-6)
	T.assertNear(owner.battery.options.rechargeTime, config.battery.rechargeTime / 1.7, 1e-6)
	T.assertNear(player.weapons[1]:_setupReloadLength(2), 2 * 0.76, 1e-6)
	T.assertNear(player:getFootstepNoiseMultiplier(), 0.8 * 0.6, 1e-6)
	local damage, kind = player:getMeleeDamage('back')
	T.assertNear(damage, 90, 1e-6)
	T.assertEqual(kind, 'blunt', 'type de dégâts gardé')
	player.weapon = { meleeDamage = 100 }
	T.assertNear((player:getMeleeDamage()), 150, 1e-6, 'lame comprise')
	-- Arme ramassée et batterie recréée plus tard : le bonus suit.
	player.weapons[2] = newWeapon(player)
	owner.battery = nvg_battery.new(config.battery)
	wave_bonus.update(owner, 1.1)
	T.assertNear(player.weapons[2]:_setupReloadLength(1), 0.76, 1e-6)
	T.assertNear(owner.battery.options.drainTime, config.battery.drainTime * 1.5, 1e-6)
	player.weapons[2].owner = {}
	T.assertEqual(player.weapons[2]:_setupReloadLength(1), 1, 'arme passée à un autre')
	wave_bonus.reset(owner)
	T.assertEqual(owner.bonus, nil)
	T.assertEqual(owner.battery.options.drainTime, config.battery.drainTime)
	T.assertEqual(owner.battery.options.rechargeTime, config.battery.rechargeTime)
	for _, name in ipairs({ 'getFootstepNoiseMultiplier', 'getMeleeDamage' }) do
		T.assertEqual(rawget(player, name), nil, name)
	end
	T.assertEqual(rawget(player.weapons[1], '_setupReloadLength'), nil)
	T.assertEqual(player:getFootstepNoiseMultiplier(), 0.8)
end)

T.test('fonction remplacée par un autre mod : la nôtre devient neutre, la sienne reste', function()
	local owner, player = newOwner()
	wave_bonus.give(owner, 'quiet')
	local ours = player.getFootstepNoiseMultiplier
	local theirs = function(self) return ours(self) end
	player.getFootstepNoiseMultiplier = theirs
	wave_bonus.reset(owner)
	T.assertEqual(player.getFootstepNoiseMultiplier, theirs)
	T.assertEqual(player:getFootstepNoiseMultiplier(), 0.8)
end)

T.test('santé max : la sauvegarde ne reçoit jamais plus que le maximum d origine', function()
	local owner, player = newOwner()
	for _ = 1, 5 do wave_bonus.give(owner, 'maxHealth') end
	T.assertEqual(player.maxHealth, 150, 'trois fois au plus')
	T.assertEqual(player.health, 150)
	T.assertEqual(player:save().health, 105)
	local equipment = {}
	player:saveEquipment(equipment)
	T.assertEqual(equipment.health, 105)
	player.health, player.healthRegen = 100, 40
	local data = player:save()
	T.assertEqual(data.health, 100)
	T.assertEqual(data.healthRegen, 5)
	player.health, player.healthRegen = 130, 0
	wave_bonus.reset(owner)
	T.assertEqual(player.maxHealth, 105)
	T.assertEqual(player.health, 105)
	T.assertEqual(rawget(player, 'saveInterLevelData'), nil)
	T.assertEqual(rawget(player, 'saveEquipment'), nil)
end)

T.test('mort avec des bonus : le joueur ne ressuscite pas', function()
	local owner, player = newOwner()
	wave_bonus.give(owner, 'maxHealth')
	player.health = 0
	wave_bonus.reset(owner)
	T.assertEqual(player.health, 0)
	T.assertEqual(player.maxHealth, 105)
end)

T.test('soin et munitions : jamais au-delà du plein', function()
	local owner, player = newOwner()
	player.health, player.healthRegen = 80, 10
	T.assertTrue(wave_bonus.give(owner, 'heal'))
	T.assertEqual(player.health, 95, 'la régénération en attente compte')
	player.ammo['9x19MM'] = 3
	T.assertTrue(wave_bonus.give(owner, 'ammo'))
	T.assertTableEqual({ player.ammo['9x19MM'], player.ammo['12G'] }, { 51, 25 })
	T.assertTrue(owner.synced)
	owner.shotgunGiven, player.ammo['12G'] = false, 0
	wave_bonus.give(owner, 'ammo')
	T.assertEqual(player.ammo['12G'], 0, 'pas encore de fusil')
end)

T.test('API absente : bonus non compté, erreur au journal', function()
	local owner, player = newOwner()
	player.getMeleeDamage = false
	T.assertFalse(wave_bonus.give(owner, 'melee'))
	T.assertEqual(owner.bonus:count('melee'), 0)
	T.assertTrue(logged('getMeleeDamage absent'))
	T.assertEqual(#messages, 0)
	-- Sans la protection de la sauvegarde, la santé max ne bouge pas.
	player.saveEquipment = false
	T.assertFalse(wave_bonus.give(owner, 'maxHealth'))
	T.assertEqual(player.maxHealth, 105)
end)

-- --- Fenêtre ---------------------------------------------------------------------
local function openWindow(o, features)
	local f = newGame(o)
	local owner, player = newOwner(features)
	f.owner, f.player = owner, player
	wave_bonus.onEvent(owner, { type = 'wave_end', wave = 3 })
	wave_bonus.update(owner, 0.5)
	T.assertEqual(f.popup, nil, 'délai')
	wave_bonus.update(owner, 0.6)
	return f
end

local function chosen(f)
	local n = 0
	for _, c in pairs(f.owner.bonus.counts) do n = n + c end
	return n
end

T.test('fenêtre : trois boutons, jeu figé, clic = bonus, message et jeu relancé', function()
	local f = openWindow()
	T.assertEqual(f.popup.title, 'CHOOSE A BONUS')
	T.assertEqual(#f.popup.buttons, 3)
	T.assertTrue(f.held)
	T.assertEqual(f.popup.buttons[1].text:sub(1, 5), '> 1. ')
	f.popup.buttons[2].click()
	T.assertFalse(f.popup.dead == true, 'clic de combat ignoré à l ouverture')
	T.assertTrue(f.held)
	clock = clock + 1
	f.popup.buttons[2].click()
	T.assertTrue(f.popup.dead)
	T.assertFalse(f.held)
	T.assertEqual(f.handlers[1], nil)
	T.assertEqual(#messages, 1)
	T.assertTrue(messages[1]:find(' — ', 1, true) ~= nil)
	f.popup.buttons[1].click()
	T.assertEqual(#messages, 1, 'un seul choix')
	T.assertTableEqual(f.holds, { true, false })
	wave_bonus.update(f.owner, 5)
	T.assertEqual(#f.popups, 1, 'une fenêtre par vague')
end)

T.test('clavier : chiffres, pavé, flèches et Entrée ; « a » reste un déplacement', function()
	for key, index in pairs({ ['1'] = 1, ['2'] = 2, kp3 = 3 }) do
		local f = openWindow()
		clock = clock + 1
		local label = f.popup.buttons[index].text:gsub('^> ', ''):match('%d%. (.-) :')
		T.assertTrue(f.key(key))
		T.assertFalse(f.held)
		T.assertEqual(messages[1]:match('^(.-) — '), label)
	end
	local f = openWindow()
	clock = clock + 1
	T.assertFalse(f.key('a'))
	T.assertFalse(f.key('escape'), 'Échap reste au jeu, qui ferme la fenêtre')
	f.key('up')
	T.assertEqual(f.popup.buttons[3].text:sub(1, 2), '> ')
	T.assertEqual(f.popup.buttons[1].text:sub(1, 2), '1.')
	f.key('down') f.key('down')
	T.assertEqual(f.popup.buttons[2].text:sub(1, 2), '> ')
	T.assertTrue(f.key('return'))
	T.assertEqual(#messages, 1)
	T.assertFalse(f.held)
end)

-- Sous Proton, la touche « é » d'un clavier AZERTY n'arrive pas au jeu : la consigne
-- ne doit pas promettre « 2 » tout court.
T.test('clavier AZERTY : la consigne promet le pavé numérique, et kp2 choisit', function()
	local f = openWindow()
	clock = clock + 1
	T.assertTrue(f.popup.text:find('Number pad: 1, 2 or 3', 1, true) ~= nil)
	T.assertTrue(f.key('kp2'))
	T.assertEqual(#messages, 1)
end)

T.test('clavier AZERTY : la rangée du haut est lue par position', function()
	local f = openWindow()
	clock = clock + 1
	_G.love.keyboard.isScancodeDown = function(code) return code == '2' end
	T.assertTrue(f.key('é'))
	_G.love.keyboard.isScancodeDown = nil
	T.assertEqual(#messages, 1)
	T.assertFalse(f.held)
end)

T.test('manette : croix et A, les autres boutons ne font rien', function()
	local f = newGame()
	f.keyboard = false
	f.owner = newOwner()
	wave_bonus.onEvent(f.owner, { type = 'wave_end', wave = 3 })
	wave_bonus.update(f.owner, 2)
	T.assertTrue(f.popup.text:find('D-pad', 1, true) ~= nil)
	clock = clock + 1
	T.assertTrue(f.pad('b') and f.pad('start'))
	T.assertTrue(f.held)
	f.pad('dpdown')
	T.assertEqual(f.popup.buttons[2].text:sub(1, 2), '> ')
	f.pad('a')
	T.assertEqual(#messages, 1)
	T.assertFalse(f.held)
end)

T.test('fermée par le jeu (Échap) : jeu relancé, aucun bonus', function()
	local f = openWindow()
	f.popup:kill()
	T.assertFalse(f.held)
	T.assertEqual(chosen(f), 0)
	T.assertEqual(#messages, 0)
	T.assertEqual(f.handlers[1], nil)
	T.assertEqual(f.owner.bonus.window, nil)
end)

T.test('chaque panne de la fenêtre laisse le jeu en marche', function()
	for _, name in ipairs({ 'createPopup', 'setAnimated', 'setAlphaTarget', 'bringUp', 'addButton',
		'center', 'push', 'addHandler' }) do
		local f = openWindow({ fail = name })
		T.assertFalse(f.held, name)
		T.assertTrue(f.popup == nil or f.popup.dead, name .. ' : fenêtre retirée')
		T.assertTrue(logged('panne ' .. name), name .. ' au journal')
		T.assertTrue(f.owner.bonus ~= nil, 'la partie continue')
	end
	local f = openWindow({ hidden = true })
	T.assertFalse(f.held, 'fenêtre cachée derrière un dialogue')
	-- kill() en panne au moment du choix : la main est rendue quand même.
	f = openWindow({ fail = 'kill' })
	T.assertTrue(f.held)
	clock = clock + 1
	f.popup.buttons[1].click()
	T.assertFalse(f.held)
	-- Pause impossible : la fenêtre marche, le jeu continue derrière.
	f = newGame()
	_G.mainMenu.setIngameMenuCreated = function() error('pause absente') end
	f.owner = newOwner()
	wave_bonus.onEvent(f.owner, { type = 'wave_end', wave = 3 })
	wave_bonus.update(f.owner, 2)
	clock = clock + 1
	f.popup.buttons[1].click()
	T.assertEqual(#messages, 1)
end)

T.test('attend la fin d un dialogue, d une cinématique ou d une pause ; oublié si la vague repart', function()
	for _, what in ipairs({ 'dialogue', 'scene', 'menu' }) do
		local f = newGame()
		local owner = newOwner()
		f[what] = true
		wave_bonus.onEvent(owner, { type = 'wave_end', wave = 1 })
		wave_bonus.update(owner, 5)
		T.assertEqual(f.popup, nil, what)
		f[what] = false
		wave_bonus.update(owner, 0.1)
		T.assertTrue(f.popup ~= nil, what)
		f.popup:kill()
	end
	local f = newGame()
	local owner = newOwner()
	f.dialogue = true
	wave_bonus.onEvent(owner, { type = 'wave_end', wave = 1 })
	wave_bonus.update(owner, 5)
	wave_bonus.onEvent(owner, { type = 'wave_start', wave = 2 })
	f.dialogue = false
	wave_bonus.update(owner, 5)
	T.assertEqual(f.popup, nil)
end)

-- world.lua:3435 finishLevel : fondu d'environ 1 s sans fenêtre, pendant lequel
-- updateDynamicObjects tourne encore, puis le tableau des scores s'ouvre.
T.test('niveau réussi : pas de fenêtre pendant le fondu, sous le tableau des scores', function()
	local f = newGame()
	local owner = newOwner()
	local finished = true
	game.worldObject = { getLevelFinished = function() return finished end }
	wave_bonus.onEvent(owner, { type = 'wave_end', wave = 1 })
	wave_bonus.update(owner, 5)
	T.assertEqual(f.popup, nil)
	finished = false
	wave_bonus.update(owner, 0.1)
	T.assertTrue(f.popup ~= nil, 'niveau en cours : la fenêtre s ouvre')
	f.popup:kill()
end)

T.test('remise à zéro pendant le choix : fenêtre fermée, jeu relancé, rien de donné', function()
	local f = openWindow()
	wave_bonus.reset(f.owner)
	T.assertTrue(f.popup.dead)
	T.assertFalse(f.held)
	T.assertEqual(#messages, 0)
	wave_bonus.reset(f.owner)
	wave_bonus.update(f.owner, 5)
	wave_bonus.onEvent(f.owner, { type = 'wave_end', wave = 4 })
	T.assertEqual(#f.popups, 1)
end)

T.test('contrôleur : mort, changement de carte et nouvelle partie effacent les bonus', function()
	newGame()
	local _, player = newOwner()
	hud.gameOver = function() end
	for _, how in ipairs({ 'onPlayerDeath', 'teardownMode' }) do
		controller.features = { waves = true, night = true }
		controller.battery = nvg_battery.new(config.battery)
		controller.playerDead, controller.director = false, nil
		controller.gameTime, controller.runStartTime = 10, 0
		wave_bonus.attach(controller, 9)
		wave_bonus.give(controller, 'maxHealth')
		wave_bonus.give(controller, 'battery')
		T.assertEqual(player.maxHealth, 120)
		T.assertTrue(controller.battery.options.drainTime > config.battery.drainTime)
		pcall(controller[how], controller)
		T.assertEqual(controller.bonus, nil, how)
		T.assertEqual(player.maxHealth, 105, how)
	end
	wave_bonus.attach(controller, 9)
	T.assertEqual(controller.bonus:count('maxHealth'), 0)
	wave_bonus.reset(controller)
end)

T.test('contrôleur : la boucle réelle ouvre la fenêtre après la vague, une seule fois', function()
	local f = newGame()
	newOwner()
	for _, name in ipairs({ 'dbg', 'showStatusLine', 'neutralizeSlomo', 'syncEconomyFromGame', 'pruneZombies',
		'driveChase', 'updateZombieMelee', 'updateDeathEffects', 'updateStuckZombies', 'updateHud',
		'updateDarkness', 'updateSpitters', 'updateExploders', 'updateZombieLooks', 'updateHorde',
		'updateSleeperPlacement', 'spawnSupplyDrop', 'updateAmbientOverlay', 'updateZombieEffects' }) do
		controller[name] = function() end
	end
	controller.isPlayerDead = function() return false end
	controller.features, controller.mode = { waves = true }, 'quarantine'
	controller.playerDead, controller.drops, controller.economy = false, nil, nil
	controller.zombies, controller.spawnPoints = {}, {}
	local events = { { type = 'wave_end', wave = 3 }, { type = 'intermission_start' } }
	controller.director = { wave = 3, score = 0, aliveByCategory = {},
		update = function() local out = events events = {} return out end }
	wave_bonus.attach(controller, 9)
	controller:update(0.1)
	T.assertEqual(f.popup, nil)
	for _ = 1, 30 do if not f.held then controller:update(0.1) end end
	T.assertTrue(f.held and #f.popups == 1)
	clock = clock + 1
	f.key('1')
	T.assertFalse(f.held)
	for _ = 1, 30 do controller:update(0.1) end
	T.assertEqual(#f.popups, 1)
	wave_bonus.reset(controller)
	controller.director = nil
end)

-- --- Textes ----------------------------------------------------------------------
T.test('textes : mêmes clés en français et en anglais, boutons assez courts', function()
	local texts = {}
	_G.translation = { addBulk = function(lang, bulk) texts[lang] = bulk end }
	dofile('../../files/localization/fr.lua')
	dofile('../../files/localization/en.lua')
	local special_waves = require('scripts/special_waves')
	for lang, bulk in pairs(texts) do
		for key in pairs(bulk) do
			if key:find('^ds_bonus_') or key:find('^ds_special_') then
				T.assertTrue(texts.fr[key] and texts.en[key], key)
			end
		end
		for _, kind in ipairs(special_waves.KINDS) do
			T.assertTrue(bulk['ds_special_' .. kind] and bulk['ds_special_' .. kind .. '_hint'], kind)
		end
		_G._T = function(key, default) return bulk[key] or default end
		local state = wave_bonus.new(config.bonus, T.makeRng(1))
		for _, def in ipairs(wave_bonus.LIST) do
			T.assertTrue(bulk['ds_bonus_' .. def.id] and bulk['ds_bonus_' .. def.id .. '_effect'], def.id)
			local label = state:windowLabel(def)
			T.assertTrue(label:find('%d', 1, true) == nil, label)
			local _, letters = label:gsub('[^\128-\191]', '')
			T.assertTrue(letters <= 52, lang .. ' trop long : ' .. label)
		end
		T.assertTrue(state:label(wave_bonus.BY_ID.quiet, ' — '):find('20 %', 1, true) ~= nil)
	end
	_G._T = nil
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
