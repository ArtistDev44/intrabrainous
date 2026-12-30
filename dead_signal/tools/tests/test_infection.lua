-- Mutator Infection : contamination, irréversibilité, affichage, câblage.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end

local infection = require('scripts/infection')
local infection_hud = require('scripts/infection_hud')
local hud_overlay = require('scripts/hud_overlay')
local horde_ai = require('scripts/horde_ai')
local config = require('scripts/config')
local controller = require('scripts/controller')
local spitter = require('scripts/spitter')
local bootstrap = require('scripts/bootstrap')

local DT = 0.1
local function options(over)
	local out = {}
	for key, value in pairs(config.infection) do out[key] = value end
	for key, value in pairs(over or {}) do out[key] = value end
	return out
end

-- Joueur : mêmes règles que player_controller.lua:2071 et 2095, actor.lua:618.
local function newPlayer(over)
	local class = {
		getHealth = function(self) return self.health end,
		getMaxHealth = function(self) return self.maxHealth end,
		isDead = function(self) return self.dead == true end,
		getCenter = function(self) return self.x, self.y end,
		updateMoveSpeed = function(self) self.topSpeed = 100 * self.slowdown end,
		changeHealth = function(self, amount)
			self.health = math.max(0, self.health + amount)
			if self.health <= 0 then self.dead = true end
		end,
		addHealthRegen = function(self, amount, clamp, force)
			if not force and not self.regen then return 0 end
			local applied = amount
			if clamp then applied = math.min(amount, math.max(0, self.maxHealth - self.health)) end
			self:changeHealth(applied)
			return amount - applied, applied
		end,
	}
	class.__index = class
	local player = setmetatable({ health = 60, maxHealth = 100, slowdown = 0.9, x = 1000, y = 1000 }, class)
	for key, value in pairs(over or {}) do player[key] = value end
	return player, class
end

local function newSession(over, deps)
	local env = { messages = {}, sounds = {}, noises = {}, logs = {}, cards = {} }
	env.player, env.class = newPlayer()
	local base = { log = function(msg) env.logs[#env.logs + 1] = msg end,
		hud = { message = function(text) env.messages[#env.messages + 1] = text end,
			infection = function(view) env.view = view end,
			infectionCard = function(card) env.cards[#env.cards + 1] = card or false end },
		horde = horde_ai,
		audio = { playAt = function(name, who)
			env.sounds[#env.sounds + 1] = name
			T.assertEqual(who, env.player, 'le son suit le joueur')
		end },
		noise = { SOUND_TYPES = { FOLEY = 3 }, emit = function(_, x, y, radius, who, kind)
			env.noises[#env.noises + 1] = { x = x, y = y, radius = radius, who = who, kind = kind }
		end } }
	for key, value in pairs(deps or {}) do base[key] = value end
	env.session = infection.start(options(over), base)
	function env.run(seconds, frozen)
		for _ = 1, math.floor(seconds / DT + 0.5) do env.session:update(DT, env.player, frozen) end
	end
	function env.said(fragment)
		local n = 0
		for _, text in ipairs(env.messages) do if text:find(fragment, 1, true) then n = n + 1 end end
		return n
	end
	return env
end

--- Coups espacés jusqu'à la contraction ; @return leur nombre.
local function untilInfected(model, amount)
	for n = 1, 100 do
		local counted, contracted = model:hit(amount)
		T.assertTrue(counted)
		if contracted then return n end
		model:update(model.options.hitDelay + 0.1)
	end
	return nil
end

-- --- La maladie --------------------------------------------------------------

T.test('réglages : config complète, valeurs absurdes bornées', function()
	for key in pairs(infection.DEFAULTS) do
		T.assertTrue(type(config.infection[key]) == 'number', 'config.infection.' .. key)
	end
	for key in pairs(config.infection) do
		T.assertTrue(infection.DEFAULTS[key] ~= nil, 'reglage inconnu ' .. key)
	end
	local cfg = infection.sanitize({ drainFloor = 0, slow = 0, scratch = 'x', growth = 0 / 0, onset = 0 })
	T.assertTrue(cfg.drainFloor > 0, 'l infection seule ne tue jamais')
	T.assertEqual(cfg.slow, 0.5)
	T.assertEqual(cfg.scratch, infection.DEFAULTS.scratch)
	T.assertEqual(cfg.growth, infection.DEFAULTS.growth)
	T.assertTrue(cfg.onset > 0, 'contractée : niveau jamais nul')
end)

T.test('contamination : bien plus d un coup pour être infecté', function()
	T.assertEqual(untilInfected(infection.new(options()), config.infection.scratch), 12)
	T.assertEqual(untilInfected(infection.new(options()), config.infection.scratchTank), 7)
	T.assertEqual(untilInfected(infection.new(options()), config.infection.acid), 20)
	local m = infection.new(options())
	m:hit(9)
	T.assertFalse((m:hit(9)), 'entouré : les coups simultanés ne se cumulent pas')
	T.assertEqual(m.level, 0)
	T.assertEqual(m.exposure, 9)
end)

T.test('contamination : retombe au calme, tant qu on n est pas infecté', function()
	local m = infection.new(options())
	m:hit(30)
	m:update(config.infection.calmDelay)
	T.assertEqual(m.exposure, 30)
	for _ = 1, 600 do m:update(DT) end
	T.assertNear(m.exposure, 30 - config.infection.calmDecay, 0.05)
	for _ = 1, 6000 do m:update(DT) end
	T.assertEqual(m.exposure, 0)
	T.assertEqual(m:view(), nil)
end)

T.test('infecté : jamais de retour en arrière, progression lente, coups en plus', function()
	local m = infection.new(options())
	untilInfected(m, 9)
	T.assertEqual(m.level, config.infection.onset)
	m:update(0)
	T.assertEqual(m.level, config.infection.onset)
	local before = m.level
	for _ = 1, 6000 do
		m:update(DT)
		T.assertTrue(m.level >= before)
		before = m.level
	end
	T.assertNear(m.level, config.infection.onset + 10 * config.infection.growth, 0.05)
	T.assertTrue((100 - config.infection.onset) / config.infection.growth > 45, 'plus de 45 minutes sans coup')
	m:update(config.infection.hitDelay)
	before = m.level
	m:hit(9)
	T.assertNear(m.level, before + 9 * config.infection.worsen, 1e-9)
	T.assertEqual(m.cure, nil, 'aucun soin dans le modèle')
	for _ = 1, 200 do m:update(3) m:hit(16) end
	T.assertEqual(m.level, 100)
end)

T.test('paliers : un effet après l autre, annoncés une fois', function()
	local m = infection.new(options({ growth = 0 }))
	local function reach(level)
		m.level = level
		local started = m:update(DT)
		return table.concat(started, ',')
	end
	T.assertEqual(reach(24), '')
	T.assertEqual(reach(25), 'groan')
	T.assertEqual(m:slowMultiplier(), 1)
	T.assertEqual(m:blurAmount(), 0)
	T.assertEqual(reach(50), 'blur')
	T.assertTrue(m:blurAmount() > 0 and m:blurAmount() < config.infection.blur)
	T.assertEqual(reach(48), '')
	T.assertEqual(reach(51), '', 'pas d annonce répétée autour du seuil')
	T.assertEqual(reach(75), 'slow')
	T.assertEqual(m:slowMultiplier(), config.infection.slow)
	T.assertEqual(reach(100), 'drain')
	T.assertNear(m:blurAmount(), config.infection.blur, 1e-9)
	reach(10)
	T.assertEqual(reach(60), 'groan,blur', 'de nouveau annoncés après le banc d essai')
end)

T.test('seuil au-dessus de 100 : effet désactivé, absent de la jauge', function()
	local m = infection.new(options({ slowAt = 101 }))
	m.level = 100
	m:update(DT)
	T.assertEqual(m:slowMultiplier(), 1)
	T.assertEqual(#m:view().marks, 2)
	T.assertEqual(m:view().effect, 'drain')
end)

-- --- Aucun remède -----------------------------------------------------------

T.test('bandage et trousse : les plaies guérissent, pas l infection', function()
	local env = newSession({ growth = 0 })
	env.run(DT)
	env.session.model.level = 60
	local left, applied = env.player:addHealthRegen(10, true, true)
	T.assertEqual(applied, 10)
	T.assertEqual(left, 0)
	env.run(1)
	T.assertEqual(env.session.model.level, 60)
	T.assertEqual(rawget(env.player, 'addHealthRegen'), nil, 'les soins du jeu ne sont pas enveloppés')
	T.assertEqual(env.session.onHealed, nil)
	T.assertEqual(env.session.takeDose, nil)
	T.assertEqual(env.session.onKill, nil, 'plus aucune dose sur les morts')
end)

T.test('annonces : plaie contaminée, contamination élevée, puis aucun remède', function()
	local env = newSession({ growth = 0 })
	env.session:onScratch('normal')
	T.assertEqual(env.said('Contaminated wound'), 1)
	T.assertEqual(env.said('You are infected'), 0)
	T.assertEqual(#env.cards, 0)
	env.run(3)
	T.assertTrue(env.view.exposed)
	for _ = 1, 11 do
		env.session:onScratch('normal')
		env.run(3)
	end
	T.assertEqual(env.said('High contamination'), 1)
	T.assertEqual(env.said('You are infected'), 1)
	T.assertEqual(#env.cards, 1, 'une seule fiche')
	T.assertEqual(env.cards[1].title, 'INFECTED')
	T.assertTrue(env.cards[1].lines[1]:find('No cure', 1, true) ~= nil)
	env.session:onScratch('normal')
	T.assertEqual(#env.cards, 1)
	T.assertEqual(env.said('You are infected'), 1)
	T.assertFalse(env.view.exposed == true)
end)

T.test('armure : la griffure contamine moins, le crachat autant', function()
	local env = newSession({ growth = 0 })
	env.session:onScratch('normal', 0.55)
	T.assertNear(env.session.model.exposure, config.infection.scratch * 0.55, 1e-9)
	env.run(3)
	env.session:onScratch('tank', 0.5)
	T.assertNear(env.session.model.exposure, config.infection.scratch * 0.55 + config.infection.scratchTank * 0.5, 1e-9)
	env = newSession({ growth = 0 })
	env.session:onAcid()
	T.assertEqual(env.session.model.exposure, config.infection.acid)
end)

T.test('griffure d un zombie du mod : le contrôleur transmet ce que l armure laisse passer', function()
	local zombie, onHit, got = {}, nil, nil
	local player = { onHitMelee = function() end,
		getArmor = function() return { id = 'kevlar', health = 450, durability = 450 } end }
	local saved = { getPlayerActor, horde_ai.glueWrapPlayerMeleeHit, controller.zombies, controller.infection, controller.horde }
	_G.getPlayerActor = function() return player end
	horde_ai.glueWrapPlayerMeleeHit = function(_, fn) onHit = fn end
	controller.zombies = { { actor = zombie, category = 'normal' } }
	controller.infection = { onScratch = function(_, category, passed) got = { category, passed } end }
	local ok, err = pcall(function()
		controller:ensureHorde()
		onHit(zombie)
	end)
	_G.getPlayerActor, horde_ai.glueWrapPlayerMeleeHit = saved[1], saved[2]
	controller.zombies, controller.infection, controller.horde = saved[3], saved[4], saved[5]
	T.assertTrue(ok, tostring(err))
	T.assertEqual(got[1], 'normal')
	T.assertNear(got[2], 1 - config.armorGuard.kinds.kevlar.new, 1e-9)
end)

-- --- Effets sur le joueur ----------------------------------------------------

T.test('gémissement : son du mod et petit bruit, à intervalle régulier', function()
	local env = newSession({ growth = 0 })
	env.session.model.level = 20
	env.run(60)
	T.assertEqual(#env.noises, 0)
	env.session.model.level = 30
	env.run(60)
	T.assertTrue(#env.noises >= 2 and #env.noises <= 3, 'gemissements=' .. #env.noises)
	T.assertEqual(env.noises[1].radius, config.infection.groanNoise)
	T.assertEqual(env.noises[1].kind, 3)
	T.assertEqual(env.noises[1].who, env.player)
	T.assertEqual(env.sounds[1], infection.GROAN_SOUND)
end)

T.test('100 % : perte lente, arrêt au plancher, jamais la mort', function()
	local env = newSession()
	env.player.health = 100
	env.session.model.level = 100
	env.run(20)
	T.assertTrue(env.player.health >= 89 and env.player.health <= 91, 'sante=' .. env.player.health)
	env.run(600)
	T.assertEqual(env.player.health, 25)
	T.assertFalse(env.player:isDead())
	env.player.health = 10
	env.run(60)
	T.assertEqual(env.player.health, 10, 'déjà sous le plancher : intact')
end)

T.test('god mode du jeu : la fièvre ne retire pas de santé', function()
	local env = newSession()
	env.player.health = 100
	env.session.model.level = 100
	_G.GOD_MODE = true
	env.run(60)
	_G.GOD_MODE = nil
	T.assertEqual(env.player.health, 100)
end)

T.test('ralentissement : se multiplie avec celui de la horde, chacun se retire', function()
	local env = newSession({ growth = 0 })
	local player = env.player
	player.updateGearNoise = function(self) self.slowdown = 0.8 end
	horde_ai.glueSetPlayerSlow(player, 0.5)
	env.session.model.level = 80
	env.run(DT)
	T.assertNear(player.slowdown, 0.9 * 0.5 * 0.88, 1e-9)
	horde_ai.glueSetPlayerSlow(player, 1)
	T.assertNear(player.slowdown, 0.9 * 0.88, 1e-9)
	player:updateGearNoise()
	T.assertNear(player.slowdown, 0.8 * 0.88, 1e-9, 'changement d arme')
	horde_ai.glueSetPlayerSlow(player, 0.5)
	env.session:stop()
	T.assertNear(player.slowdown, 0.8 * 0.5, 1e-9, 'la horde garde le sien')
	horde_ai.glueSetPlayerSlow(player, 1)
	T.assertNear(player.slowdown, 0.8, 1e-9, 'valeur du jeu retrouvée')
	T.assertNear(player.topSpeed, 80, 1e-9)
end)

T.test('pause et cinématique : tout est figé, la jauge s efface', function()
	local env = newSession()
	env.session.model.level = 100
	env.run(1)
	T.assertTrue(env.view ~= nil)
	local health = env.player.health
	env.run(120, true)
	T.assertEqual(env.player.health, health)
	T.assertEqual(#env.noises, 0)
	T.assertEqual(env.view, nil)
	for _ = 1, 100 do env.session:update(0, env.player, false) end
	T.assertEqual(env.player.health, health)
end)

T.test('arrêt : joueur rendu tel quel, idempotent', function()
	local env = newSession()
	env.session.model.level = 90
	env.run(DT)
	env.session:stop()
	env.session:stop()
	T.assertNear(env.player.slowdown, 0.9, 1e-9)
	T.assertEqual(env.view, nil)
	T.assertEqual(env.cards[#env.cards], false)
	local level = env.session.model.level
	env.session:onScratch('normal')
	env.run(5)
	T.assertEqual(env.session.model.level, level)
end)

T.test('nouveau joueur sur la même carte : ancien rendu, nouveau ralenti', function()
	local env = newSession({ growth = 0 })
	env.session.model.level = 80
	env.run(DT)
	local old = env.player
	env.player = newPlayer()
	env.run(DT)
	T.assertNear(old.slowdown, 0.9, 1e-9)
	T.assertNear(env.player.slowdown, 0.9 * config.infection.slow, 1e-9)
end)

T.test('panne : l infection se coupe seule', function()
	local env = newSession()
	env.session.hud.message = function() error('hud casse') end
	env.session:onScratch()
	T.assertFalse(env.session.active)
	T.assertEqual(#env.logs, 1)
	T.assertTrue(env.logs[1]:find('hud casse', 1, true) ~= nil)
end)

-- --- Affichage ---------------------------------------------------------------

local function newOverlay(over)
	local env = { now = 10, prints = {}, rects = {}, meshes = 0, veils = {}, logs = {} }
	local font = { getHeight = function() return 18 end, getWidth = function(_, s) return #s * 9 end }
	local g = { getWidth = function() return 1920 end, getHeight = function() return 1080 end,
		setColor = function(_, _, _, a) env.alpha = a end, setFont = function() end,
		print = function(text, x, y) env.prints[#env.prints + 1] = { text = text, x = x, y = y } end,
		rectangle = function(_, x, y, w, h) env.rects[#env.rects + 1] = { x = x, y = y, w = w, h = h } end,
		draw = function() env.veils[#env.veils + 1] = env.alpha end,
		newMesh = function(vertices, mode)
			if env.noMesh then error('newMesh absent') end
			T.assertEqual(mode, 'strip')
			T.assertEqual(#vertices[1], 8)
			env.meshes = env.meshes + 1
			return {}
		end }
	env.overlay = hud_overlay.new({ love = { graphics = g, timer = { getTime = function() return env.now end } },
		layerRenderer = { addLayer = function() end }, game = {}, fonts = { get = function() return font end },
		translate = function(_, fallback) return fallback end,
		print = function(msg) env.logs[#env.logs + 1] = msg end })
	env.overlay:configure(over)
	env.overlay:apply()
	function env.run(seconds)
		for _ = 1, math.floor(seconds * 60 + 0.5) do
			env.now = env.now + 1 / 60
			env.prints, env.rects, env.veils = {}, {}, {}
			env.overlay:tick(nil, 1 / 60)
			env.overlay:drawFrame()
		end
	end
	function env.find(text)
		for i = #env.prints, 1, -1 do if env.prints[i].text == text then return env.prints[i] end end
	end
	return env
end

local function view(level)
	local m = infection.new(options())
	m.level = level
	return m:view()
end

T.test('jauge : absente si sain, à sa place sinon', function()
	local env = newOverlay()
	env.run(1)
	T.assertEqual(env.find('INFECTION'), nil)
	env.overlay:setInfection(view(10))
	env.run(1)
	local alone = env.find('INFECTION')
	T.assertTrue(alone ~= nil)
	T.assertEqual(alone.y, math.floor(1080 * hud_overlay.LAYOUT.batteryY))
	T.assertEqual(env.find('PAIN'), nil)
	env.overlay:setInfection(view(80))
	env.run(1)
	local sick = env.find('INFECTION')
	T.assertTrue(sick.y + 18 + 2 <= 1080, 'dans l écran')
	T.assertEqual(sick.x, alone.x)
	T.assertTrue(env.find('EXHAUSTED') ~= nil, 'un mot accompagne la couleur')
	env.overlay:setInfection(nil)
	env.run(1)
	T.assertEqual(env.find('INFECTION'), nil)
end)

T.test('voile : seulement au palier, immobile en effets réduits', function()
	local env = newOverlay()
	env.overlay:setInfection(view(40))
	env.run(1)
	T.assertEqual(#env.veils, 0)
	env.overlay:setInfection(view(100))
	env.run(1)
	T.assertEqual(#env.veils, 1)
	T.assertEqual(env.meshes, 1)
	local low, high = 1000, 0
	for _ = 1, 40 do
		env.run(0.1)
		low, high = math.min(low, env.veils[1]), math.max(high, env.veils[1])
	end
	T.assertTrue(high <= 255 * config.infection.blur + 0.01)
	T.assertTrue(high - low > 5, 'respiration')
	T.assertEqual(env.meshes, 1, 'maillage gardé')
	env = newOverlay({ reducedMotion = true })
	env.overlay:setInfection(view(100))
	env.run(0.1)
	local first = env.veils[1]
	env.run(1.3)
	T.assertEqual(env.veils[1], first)
end)

T.test('voile impossible : l infection disparaît du HUD, le reste continue', function()
	local env = newOverlay()
	env.noMesh = true
	env.overlay:setInfection(view(100))
	env.run(1)
	T.assertTrue(env.overlay:isApplied())
	T.assertEqual(#env.logs, 1)
	env.overlay:restore()
	T.assertEqual(env.overlay:getState().infectionFailed, nil, 'nouvel essai à la partie suivante')
end)

T.test('maillage : centre transparent, coins couverts', function()
	local vertices = infection_hud.veilVertices(8)
	T.assertEqual(#vertices, 18)
	for i, v in ipairs(vertices) do T.assertEqual(v[8], i % 2 == 1 and 0 or 1) end
	T.assertTrue(infection_hud.VEIL_OUTER * math.cos(math.pi / 48) > math.sqrt(2))
end)

-- --- Contrôleur et menu --------------------------------------------------------

local function wire(mapID)
	local player = newPlayer()
	player.onHitMelee = function() end
	_G.game = { worldObject = {} }
	_G.getPlayerActor = function() return player end
	_G.sound = { play = function() end }
	_G.noise = { SOUND_TYPES = { FOLEY = 3 }, emit = function() end }
	controller.zombies = {}
	controller:teardownMode()
	controller.currentWorldObj, controller.currentMapID = game.worldObject, mapID or 'x'
	controller.mode = 'global'
	controller:applyFeature('infection', true)
	return player
end

T.test('contrôleur : griffure de zombie, crachat et morts transmis', function()
	local player = wire()
	local zombie, guard = {}, {}
	controller.zombies = { { actor = zombie, category = 'normal' } }
	controller:ensureHorde()
	player:onHitMelee(zombie, 5)
	controller:updateInfection(DT)
	T.assertEqual(controller.infection.model.level, 0, 'aucune partie avant la première image')
	player:onHitMelee(guard, 5)
	T.assertEqual(controller.infection.model.exposure, 0, 'un humain ne contamine pas')
	player:onHitMelee(zombie, 5)
	T.assertEqual(controller.infection.model.exposure, config.infection.scratch)
	controller:updateInfection(2)
	local original, deps = spitter.get, nil
	spitter.get = function(_, given)
		deps = given
		return { reset = function() end, isApplied = function() return true end, update = function() end,
			restore = function() end }
	end
	controller.spitter = nil
	controller:updateSpitters(DT)
	spitter.get = original
	controller:updateInfection(3)
	local before = controller.infection.model.exposure
	deps.onHit()
	T.assertNear(controller.infection.model.exposure, before + config.infection.acid, 1e-9)
	controller:notifyZombieKilled({ category = 'normal' })
	controller:teardownMode()
end)

T.test('contrôleur : mort, mutator décoché et changement de carte remettent à zéro', function()
	for _, case in ipairs({ 'mort', 'decoche', 'carte' }) do
		local player = wire()
		controller:updateInfection(DT)
		local run = controller.infection
		run.model.level = 90
		controller:updateInfection(DT)
		T.assertNear(player.slowdown, 0.9 * config.infection.slow, 1e-9)
		if case == 'mort' then
			player.dead = true
			controller:updateInfection(DT)
		elseif case == 'decoche' then
			controller:applyFeature('infection', false)
			controller:updateInfection(DT)
		else
			controller:teardownMode()
		end
		T.assertEqual(controller.infection, nil, case)
		T.assertFalse(run.active, case)
		T.assertNear(player.slowdown, 0.9, 1e-9, case)
	end
	controller:applyFeature('infection', false)
end)

T.test('ANTIDOTE : le choix du menu est conservé', function()
	wire('antidote')
	controller:updateInfection(DT)
	controller:teardownMode()
	controller:syncMapFeatures('antidote')
	T.assertTrue(controller.features.infection)
	T.assertTrue(controller.features.zombie)
	controller:setFeature('infection', false)
	controller:syncMapFeatures('x')
	T.assertFalse(controller.features.infection)
	T.assertFalse(controller.features.zombie)
end)

T.test('menu : décoché par défaut, active Zombie, se combine avec les autres', function()
	local features, mutators = {}, {}
	local stub = { start = function() end, stop = function() end,
		setFeature = function(_, name, enabled) features[name] = enabled end }
	local api = bootstrap.new({
		game = { registerDifficultyMutators = function(data) mutators[data.id] = data end },
		maps = {}, events = {}, translation = {}, _T = function(_, fallback) return fallback end,
		print = function() end,
		require = function(name) return name == 'scripts/controller' and stub or {} end,
	})
	api.start()
	T.assertFalse(api.isActive())
	mutators.infection:apply()
	T.assertTrue(features.infection and features.zombie)
	T.assertFalse(features.waves)
	mutators.waves:apply()
	mutators.night:apply()
	T.assertTrue(features.waves and features.night and features.infection)
	mutators.escape:apply()
	T.assertTrue(features.escape and features.infection and features.zombie)
	T.assertFalse(features.waves, 'Fuite remplace toujours Vagues')
	mutators.escape:remove()
	mutators.infection:remove()
	T.assertFalse(features.infection or features.zombie)
	T.assertTrue(features.waves and features.night)
end)

T.test('partie reprise : même infection, même contamination', function()
	local session = infection.start(options())
	session.model.level = 42
	local level, exposure = session:saved()
	T.assertEqual(infection.start(options(), { level = level, exposure = exposure }).model.level, 42)
	session.model.level, session.model.exposure = 0, 63
	level, exposure = session:saved()
	local resumed = infection.start(options(), { level = level, exposure = exposure })
	T.assertEqual(resumed.model.level, 0)
	T.assertEqual(resumed.model.exposure, 63)
	local fresh = infection.start(options())
	T.assertEqual(fresh.model.level, 0)
	T.assertEqual(fresh.model.exposure, 0)
	-- Une valeur abîmée ne donne rien d'impossible.
	T.assertEqual(infection.start(options(), { level = 900 }).model.level, 100)
	T.assertEqual(infection.start(options(), { exposure = 900 }).model.exposure, 99)
end)

T.test('textes : tous présents en français et en anglais, mêmes valeurs insérées', function()
	local texts = {}
	local languages = { 'en', 'fr', 'ger', 'spa', 'ptbr', 'pl', 'ru', 'tr', 'cns', 'cn', 'jp', 'kr' }
	local known = {}
	for _, language in ipairs(languages) do known[language] = {} end
	_G.translation = { defaultTexts = known, addBulk = function(lang, list)
		texts[lang] = texts[lang] or {}
		for key, value in pairs(list) do texts[lang][key] = value end
	end }
	package.loaded['localization/fr'], package.loaded['localization/en'] = nil, nil
	package.loaded['localization/infection'] = nil
	require('localization/infection')
	require('localization/fr')
	require('localization/en')
	local keys = { 'ds_infection_alert', 'ds_infection_label', 'ds_infection_label_exposed',
		'ds_infection_hint', 'ds_infection_hint_exposed', 'ds_infection_word_groan',
		'ds_infection_word_blur', 'ds_infection_word_slow', 'ds_infection_word_drain' }
	local shown = { infection.CARD.title }
	for _, info in ipairs(infection.CARD) do shown[#shown + 1] = info end
	for _, info in pairs(infection.MESSAGES) do shown[#shown + 1] = info end
	for _, info in ipairs(shown) do
		T.assertEqual(texts.en[info[1]], info[2], info[1])
		keys[#keys + 1] = info[1]
	end
	for _, language in ipairs(languages) do
		for _, key in ipairs(keys) do
			T.assertTrue(texts[language][key] ~= nil, language .. ' ' .. key)
		end
	end
	for _, language in ipairs({ 'en', 'fr' }) do
		T.assertTrue(texts[language].ds_mutator_infection_description ~= nil, language)
	end
end)

T.test('menu : « aucun remède » décrit dans les douze langues', function()
	local seen = {}
	local api = bootstrap.new({
		game = { registerDifficultyMutators = function() end },
		maps = {}, events = {}, _T = function(_, fallback) return fallback end,
		translation = { addBulk = function(language, list)
			seen[language] = list.ds_mutator_infection_description or seen[language]
		end },
		print = function() end, require = function() return {} end,
	})
	api.start()
	for _, language in ipairs({ 'en', 'fr', 'ger', 'spa', 'ptbr', 'pl', 'ru', 'tr', 'cns', 'cn', 'jp', 'kr' }) do
		T.assertTrue(seen[language] ~= nil, language)
	end
end)

-- --- Alerte, rappel et blessure ----------------------------------------------

T.test('jauge de contamination : avant l infection, sans voile', function()
	local env = newOverlay()
	local m = infection.new(options())
	m:hit(70)
	T.assertTrue(m:view().danger)
	env.overlay:setInfection(m:view())
	env.run(1)
	T.assertTrue(env.find('CONTAMINATION') ~= nil)
	T.assertTrue(env.find('Fades if you avoid hits') ~= nil)
	T.assertEqual(env.find('INFECTION'), nil)
	T.assertEqual(#env.veils, 0)
end)

T.test('fiche et rappel : à gauche, hors du centre, et effacés ensuite', function()
	local env = newOverlay()
	env.overlay:setInfection(view(10))
	env.overlay:setCard({ title = 'INFECTED', lines = { 'a', 'b', 'c', 'd' } }, 2)
	env.run(1)
	local title, last, gauge = env.find('INFECTED'), env.find('d'), env.find('INFECTION')
	T.assertTrue(env.find('No cure') ~= nil, 'rappel sur la jauge')
	T.assertTrue(title.x < 1920 * 0.1 and last.y < 1080 * 0.6, 'loin du joueur et des munitions')
	T.assertTrue(last.y + 18 < gauge.y)
	env.run(3)
	T.assertEqual(env.find('INFECTED'), nil)
	T.assertTrue(env.find('No cure') ~= nil)
end)

T.test('blessure : liseré bref à la place du voile du jeu, jeu rendu à l arrêt', function()
	local hurt_view = require('scripts/hurt_view')
	local env = newOverlay()
	env.run(0.1)
	local effect = { intensity = 0 }
	effect.addIntensity = function(self) self.intensity = 1 end
	local original = effect.addIntensity
	local player = { hurtEffectState = effect }
	T.assertTrue(hurt_view.update(player, function() return env.overlay:hurt() end))
	effect:addIntensity(30)
	T.assertEqual(effect.intensity, 0, 'ni rouge ni noir du jeu')
	env.run(0.1)
	T.assertEqual(#env.veils, 1)
	T.assertTrue(env.veils[1] <= 255 * hud_overlay.HURT_ALPHA + 0.01)
	env.run(2)
	T.assertEqual(#env.veils, 0, 'fondu terminé')
	env.overlay:restore()
	effect:addIntensity(30)
	T.assertEqual(effect.intensity, 1, 'liseré impossible : effet du jeu')
	hurt_view.stop()
	T.assertEqual(effect.addIntensity, original)
	config.hurtView.replaceGameEffect = false
	T.assertFalse(hurt_view.update(player, function() return true end))
	T.assertEqual(effect.addIntensity, original)
	config.hurtView.replaceGameEffect = true
end)

T.test('liseré : le centre de l écran n est jamais couvert', function()
	for _, v in ipairs(infection_hud.frameVertices(hud_overlay.HURT_BORDER)) do
		local edge = math.max(math.abs(v[1]), math.abs(v[2]))
		T.assertTrue(edge >= 0.8)
		T.assertEqual(v[8], edge == 1 and 1 or 0)
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
