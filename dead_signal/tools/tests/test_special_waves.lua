-- Vagues spéciales : tirage, composition, annonce, effets et retour à la normale.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G.actor = { EVENTS = { DIED = 'died' } }
_G.game = { EVENTS = { MAP_LOADED = 'map', FINISHED_LOAD = 'finished',
	RESET_STARTED = 'reset', RESET_FINISHED = 'reset_end' } }

local config = require('scripts/config')
-- zombies posés près du joueur : leur silence de proximité est testé à part (test_zombie_damage.lua)
config.audio.voiceHush = nil
local wave_director = require('scripts/wave_director')
local special_waves = require('scripts/special_waves')
local ambient_overlay = require('scripts/ambient_overlay')
local darkness = require('scripts/darkness')
local hud = require('scripts/hud')
local log = require('scripts/log')
local controller = require('scripts/controller')
local audio_director = require('scripts/audio_director')

local logs, messages = {}, {}
log.write = function(msg) logs[#logs + 1] = msg end
hud.message = function(text, _, _, options)
	messages[#messages + 1] = { text = text, danger = options and options.danger }
end

local function count(list, category)
	local n = 0
	for _, item in ipairs(list) do if item == category then n = n + 1 end end
	return n
end

local function everything() return true end

-- --- Tirage --------------------------------------------------------------------
T.test('tirage : une vague sur cinq, période réglable, zéro = jamais', function()
	local s = special_waves.new(config.specialWaves, T.makeRng(3), everything)
	for wave = 1, 60 do
		T.assertEqual(s:pick(wave) ~= nil, wave % 5 == 0, 'vague ' .. wave)
	end
	local cfg = setmetatable({ every = 3 }, { __index = config.specialWaves })
	s = special_waves.new(cfg, T.makeRng(3), everything)
	T.assertEqual(s:pick(5), nil)
	T.assertTrue(s:pick(6) ~= nil)
	for _, every in ipairs({ 0, -1 }) do
		cfg.every = every
		T.assertEqual(special_waves.new(cfg, T.makeRng(3)):pick(5), nil)
	end
	T.assertEqual(special_waves.new({ enabled = false, every = 5 }, T.makeRng(3)):pick(5), nil)
end)

T.test('tirage : jamais deux fois la même d affilée, même graine = mêmes vagues', function()
	local seen = {}
	for seed = 1, 60 do
		local a = special_waves.new(config.specialWaves, T.makeRng(seed), everything)
		local b = special_waves.new(config.specialWaves, T.makeRng(seed), everything)
		local last = nil
		for wave = 5, 100, 5 do
			local kind = a:pick(wave)
			T.assertEqual(kind, b:pick(wave))
			T.assertTrue(kind ~= last, 'répétée : ' .. tostring(kind))
			if wave < config.specialWaves.tanks.minWave then T.assertTrue(kind ~= 'tanks') end
			last, seen[kind] = kind, true
		end
	end
	for _, kind in ipairs(special_waves.KINDS) do T.assertTrue(seen[kind], kind .. ' jamais tirée') end
end)

T.test('tirage : une vague impossible ou décochée ne sort jamais', function()
	local cfg = { every = 5, kinds = { fog = false }, tanks = { minWave = 10 } }
	for seed = 1, 40 do
		local s = special_waves.new(cfg, T.makeRng(seed), function(kind) return kind ~= 'static' end)
		for wave = 5, 50, 5 do
			local kind = s:pick(wave)
			T.assertTrue(kind == 'rush' or kind == 'silent' or kind == 'tanks', tostring(kind))
		end
	end
	-- Une seule possible : une fois sur deux, la vague reste ordinaire.
	local only = special_waves.new({ every = 5, kinds = { rush = true, fog = false, silent = false,
		static = false, tanks = false } }, T.makeRng(1))
	T.assertEqual(only:pick(5), 'rush')
	T.assertEqual(only:pick(10), nil)
end)

-- --- Composition --------------------------------------------------------------
T.test('ruée : que des sprinters, moins nombreux qu une vague ordinaire', function()
	for wave = 5, 60, 5 do
		local rush = special_waves.composeRush(config.specialWaves, config.waves, wave)
		T.assertEqual(count(rush, 'sprinter'), #rush)
		T.assertTrue(#rush >= config.waves.groupMin and #rush <= config.specialWaves.rush.max)
		T.assertTrue(#rush < #wave_director.composeWave(config.waves, wave, T.makeRng(wave)),
			'vague ' .. wave)
	end
end)

T.test('meute : 3 tanks à la vague 10, 5 au plus, dans le budget', function()
	local previous = 0
	for wave = 10, 60, 5 do
		local tanks, others = special_waves.composePack(config.specialWaves, config.waves, wave)
		T.assertTrue(tanks >= 3 and tanks <= 5 and tanks >= previous)
		T.assertTrue(tanks > config.waves.tankCountCap, 'plus que la vague ordinaire')
		T.assertEqual(count(others, 'normal'), #others)
		T.assertTrue(tanks * config.waves.costTank + #others
			<= wave_director.budgetForWave(config.waves, wave))
		previous = tanks
	end
	T.assertEqual((special_waves.composePack(config.specialWaves, config.waves, 10)), 3)
end)

--- Directeur dont chaque vague spéciale est imposée.
local function directorFor(kind, seed, wave)
	local director = wave_director.new(config.waves, T.makeRng(seed))
	director:start()
	if kind then
		director.special = special_waves.new(config.specialWaves, T.makeRng(seed), everything)
		director.special.pick = function() return kind end
	end
	director.wave = (wave or 10) - 1
	return director
end

T.test('meute : tous les tanks arrivent, à la suite, derrière un premier groupe', function()
	local ev = directorFor('tanks', 4):prepareWave()
	T.assertEqual(ev.special, 'tanks')
	T.assertEqual(count(ev.lurkers, 'tank') + count(ev.statues, 'tank'), 0, 'aucun tank endormi')
	local director = directorFor('tanks', 4)
	director:prepareWave()
	local queue = director.plan.queue
	T.assertEqual(count(queue, 'tank'), 3)
	for i = 5, 7 do T.assertEqual(queue[i], 'tank') end
end)

T.test('directeur : tiers endormis, groupes de 2 à 4 et vagues ordinaires inchangés', function()
	for _, kind in ipairs(special_waves.KINDS) do
		local plain, director = directorFor(nil, 9), directorFor(kind, 9)
		local expected, ev = plain:prepareWave(), director:prepareWave()
		T.assertEqual(ev.special, kind)
		T.assertEqual(#ev.lurkers, #ev.statues)
		if kind ~= 'tanks' then
			local total = #director.plan.queue + 2 * #ev.lurkers
			T.assertEqual(#ev.lurkers, math.min(math.floor(total / 3), config.waves.maxAliveCap / 3), kind)
		end
		if kind ~= 'rush' and kind ~= 'tanks' then
			T.assertTableEqual(director.plan.queue, plain.plan.queue)
			T.assertTableEqual(ev.lurkers, expected.lurkers)
		end
		-- Le tirage principal est au même point : la vague suivante est la même.
		T.assertEqual(director.rng(), plain.rng(), kind)
	end
	local director, sizes, last, size = directorFor('rush', 5), {}, nil, 0
	for _ = 1, 20000 do
		for _, ev in ipairs(director:update(0.05, 6)) do
			if ev.type == 'wave_start' then T.assertEqual(ev.special, 'rush') end
			if ev.type == 'spawn' then
				T.assertEqual(ev.category, 'sprinter')
				if last and director.clock - last > 2 then sizes[#sizes + 1], size = size, 0 end
				last, size = director.clock, size + 1
				director:notifyKilled('sprinter')
			end
			if ev.type == 'wave_end' then sizes[#sizes + 1], director.done = size, true end
		end
		director.clock = (director.clock or 0) + 0.05
		if director.done then break end
	end
	T.assertTrue(#sizes >= 2)
	for _, n in ipairs(sizes) do T.assertTrue(n >= 2 and n <= 4, 'groupe de ' .. n) end
end)

T.test('erreur de tirage : la partie continue en vagues ordinaires, et le journal le dit', function()
	local director = directorFor('rush', 2)
	director.special.pick = function() error('panne') end
	logs = {}
	local ev = director:prepareWave()
	T.assertEqual(ev.special, nil)
	T.assertTrue(#director.plan.queue > 0)
	T.assertTrue(table.concat(logs):find('panne', 1, true) ~= nil)
	T.assertEqual(director.special.cfg.enabled, false)
end)

-- --- Effets --------------------------------------------------------------------
local fog, static = nil, nil
ambient_overlay.setFog = function(options) fog = options end
darkness.setStatic = function(level, still) static = { level = level, still = still } end

local function newOwner(features)
	messages, fog, static = {}, nil, nil
	local owner = {
		features = features or { zombie = true, waves = true, night = true },
		makeRng = function(seed) return T.makeRng(seed) end,
		director = { timer = 20 }, gogglesOn = true,
		getPlayerPos = function() return 30, 40 end,
	}
	T.assertTrue(special_waves.attach(owner, 77))
	return owner
end

local function start(owner, kind)
	special_waves.onEvent(owner, { type = 'sleepers', wave = 10, special = kind })
	special_waves.onEvent(owner, { type = 'wave_start', wave = 10, special = kind })
end

T.test('annonce : pendant la préparation, dix secondes avant, une seule fois', function()
	local owner = newOwner()
	special_waves.onEvent(owner, { type = 'sleepers', wave = 5, special = 'silent' })
	special_waves.update(owner, 0.1)
	T.assertEqual(#messages, 0)
	owner.director.timer = 9.9
	for _ = 1, 5 do special_waves.update(owner, 0.1) end
	T.assertEqual(#messages, 1)
	T.assertEqual(messages[1].text, 'Silent wave — No growl will warn you')
	T.assertTrue(messages[1].danger)
	T.assertFalse(special_waves.isSilent(owner), 'pas encore commencée')
	T.assertEqual(special_waves.startText({ wave = 5, special = 'silent' }), 'Wave 5 — Silent wave')
	T.assertEqual(special_waves.startText({ wave = 6 }), nil)
	special_waves.onEvent(owner, { type = 'sleepers', wave = 6 })
	special_waves.update(owner, 0.1)
	T.assertEqual(#messages, 1, 'vague ordinaire : rien')
end)

T.test('silencieuse : le temps de la vague seulement', function()
	local owner = newOwner()
	start(owner, 'silent')
	T.assertTrue(special_waves.isSilent(owner))
	special_waves.onEvent(owner, { type = 'wave_end', wave = 10 })
	T.assertFalse(special_waves.isSilent(owner))
end)

T.test('brouillard : tombe peu à peu, suit le joueur, puis se lève', function()
	local owner = newOwner()
	T.assertFalse(special_waves.needsFog(owner))
	start(owner, 'fog')
	T.assertTrue(special_waves.needsFog(owner))
	special_waves.update(owner, 0.3)
	T.assertNear(fog.level, 0.1, 1e-6)
	T.assertEqual(fog.x, 30)
	T.assertFalse(fog.fromZero)
	special_waves.update(owner, 0)
	T.assertNear(fog.level, 0.1, 1e-6, 'pause')
	special_waves.update(owner, 5)
	T.assertEqual(fog.level, 1)
	special_waves.onEvent(owner, { type = 'wave_end', wave = 10 })
	special_waves.update(owner, 1)
	T.assertTrue(fog.level < 1 and special_waves.needsFog(owner))
	special_waves.update(owner, 5)
	T.assertEqual(fog, nil)
	T.assertFalse(special_waves.needsFog(owner))
	T.assertTrue(static == nil or static.level == 0)
end)

T.test('parasites : lunettes allumées seulement, et seulement avec Vision nocturne', function()
	local owner = newOwner()
	start(owner, 'static')
	special_waves.update(owner, 1)
	T.assertEqual(static.level, config.specialWaves.static.strength)
	owner.gogglesOn = false
	special_waves.update(owner, 0.1)
	T.assertEqual(static.level, 0)
	owner.gogglesOn = true
	special_waves.onEvent(owner, { type = 'wave_end', wave = 10 })
	special_waves.update(owner, 1)
	T.assertEqual(static.level, 0)
	T.assertTrue(owner.director.special.allowed('static'))
	owner.features.night = false
	T.assertFalse(owner.director.special.allowed('static'))
end)

T.test('mouvements réduits : grain immobile', function()
	local owner, overlay = newOwner(), config.hud.overlay
	local before = overlay.reducedMotion
	overlay.reducedMotion = true
	start(owner, 'static')
	special_waves.update(owner, 1)
	overlay.reducedMotion = before
	T.assertTrue(static.still)
end)

T.test('remise à zéro immédiate, et une panne arrête ce module seul', function()
	for _, kind in ipairs(special_waves.KINDS) do
		local owner = newOwner()
		start(owner, kind)
		special_waves.update(owner, 5)
		special_waves.reset(owner)
		T.assertEqual(owner.special, nil)
		T.assertEqual(fog, nil)
		T.assertEqual(static.level, 0)
		T.assertFalse(special_waves.isSilent(owner) or special_waves.needsFog(owner))
		special_waves.reset(owner)
	end
	local owner = newOwner()
	start(owner, 'fog')
	owner.getPlayerPos = function() error('position illisible') end
	logs = {}
	special_waves.update(owner, 1)
	T.assertEqual(owner.special, nil)
	T.assertEqual(owner.director.special, nil)
	T.assertTrue(table.concat(logs):find('position illisible', 1, true) ~= nil)
	special_waves.update(owner, 1)
end)

-- --- Contrôleur réel --------------------------------------------------------------
local function controllerRun(kind)
	messages, fog, static = {}, nil, { level = 0 }
	for _, name in ipairs({ 'dbg', 'showStatusLine', 'neutralizeSlomo', 'syncEconomyFromGame', 'pruneZombies', 'driveChase',
		'updateZombieMelee', 'updateDeathEffects', 'updateStuckZombies', 'updateHud', 'updateDarkness',
		'updateSpitters', 'updateExploders', 'updateZombieLooks', 'updateHorde', 'planSleepers',
		'updateSleeperPlacement', 'spawnSupplyDrop', 'giveShotgun', 'updateAmbientOverlay' }) do
		controller[name] = function() end
	end
	controller.updateZombieEffects = function(self, dt) self:updateVoices(dt) end
	controller.isPlayerDead = function() return controller.testDead == true end
	controller.getPlayerPos = function() return 0, 0 end
	controller.spawnZombie = function(_, category) return { category = category } end
	audio_director.play, audio_director.setTankLayer = function() end, function() end
	audio_director.update = function() end
	hud.gameOver = function() end
	controller.testDead, controller.playerDead = false, false
	controller.mode, controller.features = 'quarantine', { zombie = true, waves = true }
	controller.zombies, controller.spawnPoints = {}, { { x = 600, y = 0 } }
	controller.introShown, controller.drops, controller.economy = {}, nil, nil
	controller.rngState = 5
	controller.director = wave_director.new(config.waves, T.makeRng(5))
	controller.director:start()
	controller.director.wave = 9
	special_waves.attach(controller, 5)
	controller.bonus = nil
	controller.director.special.pick = function() return kind end
	for _ = 1, 200 do controller:update(0.1) end
end

T.test('contrôleur : annonce, message de début, effet, et mort = tout revient', function()
	controllerRun('fog')
	T.assertEqual(messages[1].text, 'Thick fog — You will not see them coming')
	T.assertEqual(messages[2].text, 'Wave 10 — Thick fog')
	T.assertEqual(fog.level, 1)
	controller.testDead = true
	controller:update(0.1)
	T.assertTrue(controller.playerDead)
	T.assertEqual(controller.special, nil)
	T.assertEqual(fog, nil)
	controller:update(0.1)
	T.assertEqual(fog, nil)
end)

T.test('contrôleur : vague silencieuse, aucun grognement ; vague suivante, ils reviennent', function()
	local played = {}
	audio_director.playAt = function(name) played[#played + 1] = name end
	audio_director.audibleDistance = function() return 100 end
	controllerRun('silent')
	local spoken = {}
	controller.zombies = { { category = 'normal', actor = {}, voiceTimer = 0 } }
	controller:applyZombieVoice(spoken, 'normal')
	controller.isDormantZombie = function() return false end
	controller.voiceGate = 0
	controller:updateVoices(10)
	spoken:attemptTalk('salut')
	T.assertEqual(#played, 0)
	special_waves.onEvent(controller, { type = 'wave_end', wave = 10 })
	controller:updateVoices(10)
	spoken:attemptTalk('salut')
	T.assertEqual(#played, 2)
end)

T.test('contrôleur : changement de carte ou mutator décoché', function()
	controllerRun('static')
	controller.gogglesOn = true
	controller:update(1)
	T.assertTrue(static.level > 0)
	pcall(controller.teardownMode, controller)
	T.assertEqual(controller.special, nil)
	T.assertEqual(static.level, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
