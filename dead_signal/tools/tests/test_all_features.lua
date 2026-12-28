-- Toutes les nouveautés dans une même partie : vrais modules, vraie boucle du
-- contrôleur, moteur du jeu imité. Aucune ligne d'erreur ne doit sortir au journal.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local clock = 1000
_G.print = function() end
_G._T = function(_, fallback) return fallback end
_G.love = { timer = { getTime = function() return clock end }, keyboard = {} }
_G.actor = { EVENTS = { DIED = 'died' }, DAMAGE_TYPE = { FIRE = 1 } }

local config = require('scripts/config')
local log = require('scripts/log')
local controller = require('scripts/controller')
local wave_director = require('scripts/wave_director')
local special_waves = require('scripts/special_waves')
local wave_bonus = require('scripts/wave_bonus')
local nvg_battery = require('scripts/nvg_battery')
local infection = require('scripts/infection')
local global_mode = require('scripts/global_mode')
local audio_director = require('scripts/audio_director')
local ambient_overlay = require('scripts/ambient_overlay')
local darkness = require('scripts/darkness')
local hud = require('scripts/hud')
local escape = require('scripts/escape')
local exit_arrow = require('scripts/exit_arrow')

local logs, env = {}, nil
log.write = function(message) logs[#logs + 1] = tostring(message) end

local function errors()
	local found = {}
	for _, line in ipairs(logs) do
		local low = line:lower()
		if low:find('erreur', 1, true) or low:find('impossible', 1, true) or low:find('attempt to', 1, true)
			or low:find('refus', 1, true) or low:find('absent', 1, true) or line:find('échoué', 1, true) then
			found[#found + 1] = line
		end
	end
	return table.concat(found, '\n')
end

local function count(text)
	local n = 0
	for _, line in ipairs(logs) do if line:find(text, 1, true) then n = n + 1 end end
	return n
end

local function newPlayer()
	local class = {}
	class.__index = class
	function class:getCenter() return self.x, self.y end
	function class:getPos() return self.x, self.y end
	function class:isDead() return self.health <= 0 end
	function class:isUnconscious() return false end
	function class:getHealth() return self.health end
	function class:setHealth(v) self.health = v end
	function class:getMaxHealth() return self.maxHealth end
	function class:setMaxHealth(v) self.maxHealth = v end
	function class:changeHealth(d) self.health = math.max(0, math.min(self.maxHealth, self.health + d)) end
	function class:getHealthPotential() return self.health end
	function class:addHealthRegen(amount) self:changeHealth(amount) return 0, amount end
	function class:updateMoveSpeed() self.topSpeed = 100 * self.slowdown end
	function class:getFootstepNoiseMultiplier() return 1 end
	function class:getMeleeDamage() return 40, 'blunt' end
	function class:getWeapons() return self.weapons end
	function class:getFreeAmmo() return 10 end
	function class:giveAmmo() end
	function class:saveInterLevelData() end
	function class:saveEquipment() end
	function class:takeDamage(amount) self:changeHealth(-amount) end
	function class:getVirtualHeight() return 0 end
	function class:runGenericRaycastNoObject() return { fixture = nil, reset = function() end } end
	return setmetatable({ PLAYER = true, x = 0, y = 0, health = 100, maxHealth = 100, slowdown = 1,
		topSpeed = 100, weapons = { { _setupReloadLength = function(_, v) return v end } } }, class)
end

local function newZombie(category, x, y)
	local npc = { x = x, y = y, health = 70 }
	function npc:getCenter() return self.x, self.y end
	function npc:getPos() return self.x, self.y end
	function npc:isValid() return true end
	function npc:isDead() return self.dead == true end
	function npc:isUnconscious() return self.unconscious == true end
	function npc:knockUnconscious() self.unconscious = true end
	function npc:awaken() self.unconscious = false end
	function npc:setHealth(v) self.health = v end
	function npc:getMaxHealth() return 70 end
	function npc:createBlood() end
	function npc:getVirtualHeight() return 0 end
	function npc:canPerformMelee() return category ~= 'screamer' end
	function npc:canMelee() return true end
	function npc:performMelee() end
	function npc:scanForDoorInPath() return nil end
	function npc:setPathUseDelay(v) self.pathUseDelay = v end
	function npc:setTargetViewAngleOverride() end
	function npc:die() self.dead = true end
	return { actor = npc, category = category }
end

local function start(features)
	logs, env = {}, { sounds = {}, noises = 0, popups = 0, views = {}, messages = {} }
	local player = newPlayer()
	env.player = player
	_G.getPlayerActor = function() return player end
	local world = { objects = {}, getMapID = function() return 'map' end }
	_G.world = { BITMASK_WORLD = 1 }
	_G.game = { EVENTS = {}, worldObject = world, difficulty = { id = 'easy' },
		MAIN_FRAMEBUFFER_PRIORITY = 1000000, addHUDElement = function() end,
		createPopup = function()
			env.popups = env.popups + 1
			local popup = { buttons = {} }
			for _, name in ipairs({ 'setAnimated', 'setAlphaTarget', 'bringUp', 'center' }) do
				popup[name] = function() end
			end
			function popup:addButton(_, _, callback)
				self.buttons[#self.buttons + 1] = { callback = callback, setText = function() end,
					setSkipKillOnClick = function() end }
				return self.buttons[#self.buttons]
			end
			function popup:kill()
				if not self.dead then
					self.dead = true
					if self.onKill then self:onKill() end
				end
			end
			env.popup = popup
			return popup
		end }
	_G.frameController = { push = function() end, getFrameCount = function() return 0 end }
	_G.dialogueHandler = { isActive = function() return false end }
	_G.cutscene = { state = { getCutscene = function() return nil end } }
	_G.mainMenu = { getIngameMenuCreated = function() return false end,
		setIngameMenuCreated = function(_, state) env.held = state end }
	_G.inputService = { isKeyboard = function() return true end, addHandler = function() end,
		removeHandler = function() end }
	_G.objectSelector = { doorController = {}, getCanInteract = function() return true end,
		attemptInteract = function() return false end }
	_G.priorityRenderer = { add = function() end, remove = function() end }
	_G.keyBinding = { COMMANDS = { INTERACT = 'interact' } }
	_G.playerActor = { UI_PROMPTS_DEPTH = 5 }
	_G.sound = { play = function(_, name) env.sounds[#env.sounds + 1] = name end, playWorld = function() end }
	_G.noise = { SOUND_TYPES = { FOLEY = 3, PERSON = 8, GUNFIRE = 1 }, rayRadiusMultiplier = 0.5,
		emit = function() env.noises = env.noises + 1 end }
	_G.objects = { create = function()
		local o = { interactionList = { { interact = function() end } } }
		for _, name in ipairs({ 'setPos', 'assignID', 'setQuad', 'onPlacedIntoMap', '_explode' }) do o[name] = function() end end
		function o:remove() self._isValid = false end
		return o
	end }
	for _, name in ipairs({ 'dbg', 'showStatusLine', 'neutralizeSlomo', 'syncEconomyFromGame',
		'driveChase', 'updateZombieMelee', 'updateDeathEffects', 'updateHud', 'updateDarkness', 'updateLighting',
		'updateZombieLooks', 'updateSleeperPlacement', 'planSleepers', 'spawnSupplyDrop', 'giveShotgun',
		'updateAmbientOverlay', 'updateZombieEffects', 'updateHorde', 'restoreAmbientOverlay',
		'restoreDarkness', 'updateStuckZombies' }) do
		controller[name] = function() end
	end
	global_mode.update = function() end
	global_mode.reachablePoints = function()
		return { { x = 700, y = 0 }, { x = 0, y = 900 }, { x = 400, y = 0 }, { x = 5000, y = 0 } }
	end
	audio_director.play, audio_director.playAt = function() end, function() end
	audio_director.setTankLayer, audio_director.update, audio_director.hush = function() end, function() end, function() end
	ambient_overlay.setFog = function(options) env.fog = options end
	darkness.setGoggles = function() end
	darkness.setStatic = function(level) env.static = level end
	darkness.inCutscene = function() return false end
	hud.message = function(text) env.messages[#env.messages + 1] = text end
	hud.waveMessage, hud.gameOver, hud.battery, hud.ammoAlert = function() end, function() end, function() end, function() end
	hud.infection = function(view) env.view = view end
	hud.restoreOverlay = function() end
	controller.getPlayerPos = function() return player.x, player.y end
	-- Un combat continu : les zombies vont au joueur, le griffent, puis meurent.
	controller.spawnZombie = function(self, category)
		if category == 'screamer' and self:screamersFull() then category = 'normal' end
		local z = newZombie(category, 300, 0)
		z.wave, z.age = self.director and self.director.wave, 0
		self.zombies[#self.zombies + 1] = z
		return z
	end
	controller.features = features
	controller.mode, controller.currentMapID = 'quarantine', 'map'
	controller.currentWorldObj = world
	controller.zombies, controller.spawnPoints = {}, { { x = 600, y = 0 } }
	controller.runStartTime = 0
	controller.introShown, controller.drops, controller.economy = {}, nil, nil
	controller.playerDead, controller.gameTime, controller.syncTimer = false, 0, 0
	controller.rngState, controller.makeRng = 5, T.makeRng
	controller.battery = features.night and nvg_battery.new(config.battery) or nil
	controller.escape, controller.infection, controller.infectionFailed = nil, nil, nil
	controller.director = nil
	return player
end

local seen
local function step(dt)
	clock = clock + dt
	controller:update(dt)
	local player = env.player
	for i = #controller.zombies, 1, -1 do
		local z = controller.zombies[i]
		z.age = z.age + dt
		z.actor.x = math.max(20, z.actor.x - 60 * dt)
		if z.age > 7 then
			-- Lame du joueur : la mort peut n'être qu'une chute (mutator rising).
			z.age, z.actor.health, z.actor.lastDamageType = 0, 0, 4
			z.actor:die()
			if z.actor.dead then
				table.remove(controller.zombies, i)
				controller:notifyZombieKilled(z)
			end
		elseif z.actor.x <= 20 and controller.infection and z.category ~= 'screamer' then
			controller.infection:onScratch(z.category)
		end
	end
	if controller.special and controller.special.kind then seen[controller.special.kind] = true end
	-- Le joueur choisit toujours le premier bonus, une fois la garde passée.
	if env.popup and not env.popup.dead then
		clock = clock + 1
		env.popup.buttons[1].callback()
	end
	player.health = math.max(40, player.health)
end

local function sixteenWaves(rising)
	seen = {}
	local player = start({ zombie = true, waves = true, night = true, infection = true, escape = false,
		rising = rising })
	controller.director = wave_director.new(config.waves, T.makeRng(5))
	controller.director:start()
	special_waves.attach(controller, 5)
	wave_bonus.attach(controller, 5)
	local frames = 0
	while controller.director.wave < 16 and frames < 60000 do
		step(0.1)
		frames = frames + 1
	end
	T.assertEqual(errors(), '')
	T.assertEqual(controller.director.wave, 16, 'les vagues continuent')
	T.assertTrue(env.popups >= 14, 'un choix par vague : ' .. env.popups)
	T.assertFalse(env.held, 'jeu jamais laissé en pause')
	local kinds = 0
	for _ in pairs(seen) do kinds = kinds + 1 end
	T.assertTrue(kinds >= 2, 'vagues spéciales vues : ' .. kinds)
	T.assertTrue(count('un hurleur a crie') > 0, 'des hurleurs ont crié')
	T.assertTrue(env.view ~= nil, 'jauge d infection')
	T.assertTrue(controller.barricade:getState().active, 'portes suivies')
	T.assertEqual(controller.barricade:getState().planks, config.barricade.maxPlanks)
	T.assertTrue(player.maxHealth >= 100)
	T.assertEqual(count('(releve)') > 10, rising, 'zombies relevés')

	pcall(controller.teardownMode, controller)
	T.assertEqual(errors(), '')
	for _, name in ipairs({ 'infection', 'barricade', 'screamer', 'special', 'bonus', 'rising' }) do
		T.assertEqual(controller[name], nil, name .. ' retiré')
	end
	T.assertEqual(player.maxHealth, 100, 'santé maximale rendue')
	T.assertEqual(player.slowdown, 1, 'vitesse rendue')
	T.assertEqual(rawget(player, 'addHealthRegen'), nil)
	T.assertEqual(rawget(player, 'getMeleeDamage'), nil)
end
T.test('Zombie, Vagues, Vision nocturne et Infection : seize vagues sans une erreur', function() sixteenWaves(false) end)
T.test('Morts qui se relèvent en plus : seize vagues sans une erreur', function() sixteenWaves(true) end)

T.test('mort en pleine vague spéciale : tout revient, sans erreur', function()
	seen = {}
	local player = start({ zombie = true, waves = true, night = true, infection = true, escape = false })
	controller.director = wave_director.new(config.waves, T.makeRng(9))
	controller.director:start()
	special_waves.attach(controller, 9)
	wave_bonus.attach(controller, 9)
	controller.director.special.pick = function() return 'fog' end
	for _ = 1, 220 do step(0.1) end -- 15 s de préparation, puis la vague
	T.assertTrue(env.fog ~= nil and env.fog.level > 0, 'brouillard, vague ' .. controller.director.wave)
	player.health = 0
	clock = clock + 0.1
	controller:update(0.1)
	T.assertTrue(controller.playerDead, 'mort vue')
	T.assertEqual(env.fog, nil)
	T.assertEqual(controller.special, nil)
	T.assertEqual(controller.bonus, nil)
	controller:update(0.1)
	T.assertEqual(controller.infection, nil)
	T.assertEqual(errors(), '')
	pcall(controller.teardownMode, controller)
end)

local function escapeSteps(rising)
	seen = {}
	local player = start({ zombie = true, waves = false, night = true, infection = true, escape = true,
		rising = rising })
	controller.mode, controller.globalState = 'global', { cfg = {} }
	controller.collectDynamicSpawnPoints = function() end
	-- Lieux trouvés d'avance : la recherche a ses propres tests (test_escape_steps).
	local findExit, places = escape.findExit, { { 1500, 0 }, { 1500, 1500 }, { 3000, 1500 } }
	escape.findExit = function(e)
		local place = table.remove(places, 1)
		if not place then return nil, 'plus de lieu' end
		return { x = place[1], y = place[2], length = 1500, climbs = 0, source = 'grid', reach = 5000,
			points = { { x = e.px, y = e.py }, { x = place[1], y = place[2] } } }
	end
	escape.hordePoints = function() return { { x = 600, y = 0 } } end
	exit_arrow.new = function() return { sync = function(_, active, target) env.target = active and target end,
		restore = function() end, reset = function() end } end
	local escaped = 0
	controller.onEscaped = function() escaped = escaped + 1 end
	controller.exitArrow = nil
	controller.rng = function() return 0.99 end -- deux étapes
	controller.escape = escape.new(config.escape, config.waves, controller.rng)
	for _ = 1, 60 do step(0.1) end
	local run = controller.escape
	T.assertTrue(run ~= nil and run:isRunning(), 'compte à rebours lancé')
	T.assertTrue(run:step() ~= nil, 'une étape d abord')
	local order = { run:step().kind }
	for _ = 1, 3 do
		local target = run:target()
		player.x, player.y = target.x, target.y
		for _ = 1, 80 do if escaped == 0 then step(0.1) end end
		if run:step() then order[#order + 1] = run:step().kind end
	end
	escape.findExit = findExit
	T.assertEqual(errors(), '')
	T.assertEqual(#order, 2)
	T.assertTrue(order[1] ~= order[2], 'jamais deux fois la même')
	T.assertEqual(escaped, 1, 'sortie validée après les étapes')
	T.assertTrue(env.noises > 0, 'le courant fait du bruit')
	T.assertEqual(env.popups, 0, 'pas de bonus sans Vagues')
	pcall(controller.teardownMode, controller)
	T.assertEqual(errors(), '')
	T.assertEqual(player.slowdown, 1)
end
T.test('Fuite en étapes avec Infection : horde, étapes, sortie, réussite', function() escapeSteps(false) end)
T.test('Fuite en étapes, Infection et Morts qui se relèvent', function() escapeSteps(true) end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
