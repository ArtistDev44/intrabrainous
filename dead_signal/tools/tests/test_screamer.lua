-- Hurleur : vue, préparation, cri, annulation, recharge, distance gardée, rendu,
-- puis câblage du contrôleur (qui entend le cri, plafond, sons, remise à zéro).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local screamer = require('scripts/screamer')
local config = require('scripts/config')
local controller = require('scripts/controller')
local audio_director = require('scripts/audio_director')
local global_mode = require('scripts/global_mode')
local horde_ai = require('scripts/horde_ai')
local zombie_types = require('scripts/zombie_types')
local wave_director = require('scripts/wave_director')
local hud = require('scripts/hud')

local DT = 1 / 60
local PERSON = 8

--- Faux moteur : contrats cités dans scripts/screamer.lua.
local function engine()
	local env = { wall = false, emitted = {}, events = {}, logs = {}, zombies = {}, time = 0, rays = 0 }
	local hit = { reset = function(self) self.fixture = nil end }
	local player = { x = 0, y = 0 }
	function player:getCenter() return self.x, self.y end
	player.getPos = player.getCenter
	function player:isDead() return self.dead == true end
	function player:isUnconscious() return false end
	function player:getState() return { getPreventFireAOE = function() return env.inVent == true end } end
	function player:runGenericRaycastNoObject()
		env.rays = env.rays + 1
		hit.fixture = env.wall and {} or nil
		return hit
	end
	env.player = player
	function env.zombie(x, y, category)
		local npc = { x = x, y = y, pathUseDelay = 0, swell = 1, stateMap = { goon_choked = {} } }
		function npc:getCenter() return self.x, self.y end
		npc.getPos = npc.getCenter
		function npc:isDead() return self.dead == true end
		function npc:isUnconscious() return self.unconscious == true end
		function npc:getVirtualHeight() return 190 end
		function npc:setPathUseDelay(v) self.pathUseDelay = v end
		function npc:setTargetViewAngleOverride(v) self.view = v end
		return { actor = npc, category = category or 'screamer' }
	end
	env.noise = { SOUND_TYPES = { PERSON = PERSON }, rayRadiusMultiplier = 0.5 }
	function env.noise:emit(x, y, radius, emitter, kind, travel)
		if env.noiseFails then error('bruit cassé') end
		env.emitted[#env.emitted + 1] = { x = x, y = y, radius = radius, emitter = emitter,
			kind = kind, travel = travel, at = env.time,
			emitting = env.api and env.api:isEmitting(emitter) }
		if env.onNoise then env.onNoise(x, y, radius * 0.5, kind, emitter) end
	end
	env.renderer = { objects = {} }
	function env.renderer:add(object, priority) self.objects[object] = priority end
	function env.renderer:remove(object) self.objects[object] = nil end
	env.game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000 }
	return env
end

--- Le moteur fait décroître pathUseDelay (goon.lua, update).
local function decay(zombies)
	for _, z in ipairs(zombies) do
		z.actor.pathUseDelay = math.max(0, z.actor.pathUseDelay - DT)
	end
end

local function harness(cfg)
	local env = engine()
	local settings = {}
	for k, v in pairs(config.screamer) do settings[k] = v end
	settings.firstDelay = 0
	for k, v in pairs(cfg or {}) do settings[k] = v end
	env.cfg = settings
	local function note(name)
		return function(a, b, c)
			env.events[#env.events + 1] = { name, c or a, at = env.time }
		end
	end
	env.api = screamer.new(settings, {
		game = env.game, world = { BITMASK_WORLD = 3 }, priorityRenderer = env.renderer,
		noise = env.noise, love = env.love,
		cutscene = { state = { getCutscene = function() return env.cutscene end } },
		log = function(msg) env.logs[#env.logs + 1] = msg end,
		swell = function(npc, factor) npc.swell = factor end,
		onInhale = note('inhale'), onScream = note('scream'), onStop = note('stop'),
	})
	T.assertTrue(env.api:apply())
	function env.add(x, y, category)
		local z = env.zombie(x, y, category)
		env.zombies[#env.zombies + 1] = z
		return z
	end
	function env.step(seconds)
		for _ = 1, math.max(1, math.floor(seconds / DT + 0.5)) do
			env.time = env.time + DT
			decay(env.zombies)
			env.api:update(DT, { zombies = env.zombies, player = env.player, world = {} })
		end
	end
	function env.count(name)
		local n = 0
		for _, e in ipairs(env.events) do if e[1] == name then n = n + 1 end end
		return n
	end
	return env
end

-- ---------------------------------------------------------------------------
-- Voir, préparer, hurler
-- ---------------------------------------------------------------------------

T.test('il voit le joueur : arrêt, une seconde de préparation, puis un seul cri', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(DT)
	T.assertEqual(env.count('inhale'), 1)
	T.assertTrue(z.actor.pathUseDelay > 0, 'à l arrêt')
	T.assertNear(z.actor.view, 180, 1e-6, 'tourné vers le joueur')
	T.assertTrue(env.api:isBusy(z.actor))
	env.step(0.9)
	T.assertEqual(#env.emitted, 0, 'le joueur a le temps de réagir')
	T.assertTrue(z.actor.swell > 1.1, 'il gonfle')
	env.step(0.15)
	T.assertEqual(#env.emitted, 1)
	T.assertEqual(env.count('scream'), 1)
	T.assertTrue(z.actor.pathUseDelay > 0, 'toujours à l arrêt pendant le cri')
	env.step(5)
	T.assertEqual(#env.emitted, 1)
	T.assertEqual(z.actor.swell, 1, 'taille rendue')
	T.assertEqual(env.count('stop'), 0, 'cri mené à son terme')
end)

T.test('le bruit : à sa position, type PERSON, portée réglée, reconnu pendant l émission', function()
	local env = harness({ noiseRange = 600, wallTravel = 0.5 })
	local z = env.add(300, 40)
	env.step(1.1)
	local e = env.emitted[1]
	T.assertEqual(e.x, 300)
	T.assertEqual(e.y, 40)
	T.assertEqual(e.emitter, z.actor)
	T.assertEqual(e.kind, PERSON)
	T.assertEqual(e.radius, 1200, 'le moteur entend à la moitié du rayon')
	T.assertEqual(e.travel, 0.5)
	T.assertTrue(e.emitting)
	T.assertFalse(env.api:isEmitting(z.actor), 'plus après')
	T.assertFalse(env.api:isEmitting(nil))
end)

T.test('pas de cri sans vue : mur, distance, conduit, joueur mort', function()
	for _, case in ipairs({ 'wall', 'far', 'vent', 'dead' }) do
		local env = harness()
		env.add(case == 'far' and config.screamer.viewRange + 20 or 200, 0)
		env.wall, env.inVent, env.player.dead = case == 'wall', case == 'vent', case == 'dead'
		env.step(3)
		T.assertEqual(env.count('inhale'), 0, case)
		T.assertFalse(env.api:isBusy(env.zombies[1].actor), case)
	end
end)

T.test('endormi, aux aguets ou piste perdue : il se tait', function()
	for _, flags in ipairs({ { dormant = true }, { senses = true }, { tracks = true, sees = false } }) do
		local env = harness()
		local z = env.add(200, 0)
		for k, v in pairs(flags) do z[k] = v end
		env.step(3)
		T.assertEqual(env.count('inhale'), 0)
	end
	local env = harness()
	local z = env.add(200, 0)
	z.tracks, z.sees = true, true
	env.step(1.1)
	T.assertEqual(#env.emitted, 1, 'converti qui voit le joueur')
end)

T.test('une fois commencé, le joueur caché n arrête pas le cri', function()
	local env = harness()
	env.add(300, 0)
	env.step(0.3)
	env.wall = true
	env.step(1)
	T.assertEqual(#env.emitted, 1)
end)

T.test('il ouvre une porte (délai du moteur) : la préparation attend', function()
	local env = harness()
	local z = env.add(300, 0)
	z.actor.pathUseDelay = 0.5
	env.step(0.4)
	T.assertEqual(env.count('inhale'), 0)
	env.step(0.3)
	T.assertEqual(env.count('inhale'), 1)
end)

-- ---------------------------------------------------------------------------
-- Annuler
-- ---------------------------------------------------------------------------

T.test('tué, assommé ou retiré pendant la préparation : pas de cri, son coupé', function()
	for _, how in ipairs({ 'dead', 'unconscious', 'removed' }) do
		local env = harness()
		local z = env.add(300, 0)
		env.step(0.9)
		if how == 'removed' then env.zombies = {} else z.actor[how] = true end
		env.step(3)
		T.assertEqual(#env.emitted, 0, how)
		T.assertEqual(env.count('stop'), 1, how)
		T.assertEqual(z.actor.swell, 1, how)
		T.assertEqual(next(env.api:getState().entries), nil, how)
	end
end)

T.test('étranglé pendant la préparation : annulé, nouvel essai s il se libère', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(0.5)
	z.actor.state = z.actor.stateMap.goon_choked
	env.step(4)
	T.assertEqual(#env.emitted, 0)
	T.assertEqual(env.count('stop'), 1)
	T.assertFalse(env.api:isBusy(z.actor))
	z.actor.state = nil
	env.step(config.screamer.interruptDelay - 0.2)
	T.assertEqual(env.count('inhale'), 1, 'répit')
	env.step(1.5)
	T.assertEqual(#env.emitted, 1)
end)

T.test('tué pendant le cri : le son s arrête, le bruit est déjà parti', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(1.3)
	T.assertEqual(#env.emitted, 1)
	z.actor.dead = true
	env.step(DT)
	T.assertEqual(env.count('stop'), 1)
end)

T.test('isDisabled de l appelant : même effet, sa panne est au journal', function()
	local env = harness()
	env.add(300, 0)
	env.api:configure(nil, { isDisabled = function() return true end })
	env.step(2)
	T.assertEqual(env.count('inhale'), 0)
	env = harness()
	env.add(300, 0)
	env.api:configure(nil, { isDisabled = function() error('casse') end })
	env.step(1.1)
	T.assertEqual(#env.emitted, 1, 'repli sur les états connus')
	T.assertEqual(#env.logs, 1, 'une seule ligne')
	T.assertTrue(env.logs[1]:find('[DS]', 1, true) ~= nil)
end)

-- ---------------------------------------------------------------------------
-- Recharge et distance
-- ---------------------------------------------------------------------------

T.test('recharge : au moins cooldown entre deux cris', function()
	local env = harness()
	env.add(300, 0)
	env.step(60)
	T.assertTrue(#env.emitted >= 3 and #env.emitted <= 4, tostring(#env.emitted))
	for i = 2, #env.emitted do
		T.assertTrue(env.emitted[i].at - env.emitted[i - 1].at >= config.screamer.cooldown)
	end
end)

T.test('deux hurleurs : jamais ensemble, minGap entre deux préparations', function()
	local env = harness()
	env.add(300, 0)
	env.add(-300, 0)
	env.step(60)
	local last, who = nil, {}
	for _, e in ipairs(env.events) do
		if e[1] == 'inhale' then
			T.assertTrue(not last or e.at - last >= config.screamer.minGap - DT)
			last, who[e[2]] = e.at, true
		end
	end
	T.assertTrue(who[env.zombies[1].actor] and who[env.zombies[2].actor], 'chacun son tour')
end)

T.test('en recharge : il tient sa distance, puis repart quand le joueur s éloigne', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(3)
	T.assertFalse(env.api:isBusy(z.actor), 'trop loin : il se rapproche')
	T.assertEqual(z.actor.pathUseDelay, 0, 'course rendue')
	env.player.x = 300 - config.screamer.standoff + 10
	env.step(0.5)
	T.assertTrue(env.api:isBusy(z.actor))
	T.assertTrue(z.actor.pathUseDelay > 0)
	env.player.x = 300 - config.screamer.standoff - 20
	env.step(0.5)
	T.assertTrue(env.api:isBusy(z.actor), 'petite marge : pas de va-et-vient')
	env.player.x = 0
	env.step(0.5)
	T.assertFalse(env.api:isBusy(z.actor))
	T.assertEqual(z.actor.pathUseDelay, 0)
	env.player.x, env.wall = 300 - 100, true
	env.step(1)
	T.assertFalse(env.api:isBusy(z.actor), 'proche mais caché : il vient voir')
end)

T.test('coût : quelques lancers de rayon par seconde, aucun hors de portée', function()
	local env = harness()
	env.add(300, 0)
	env.step(3)
	env.rays = 0
	env.step(5)
	T.assertTrue(env.rays <= 26, tostring(env.rays))
	env.player.x = -2000
	env.step(0.2)
	env.rays = 0
	env.step(5)
	T.assertEqual(env.rays, 0)
end)

T.test('les autres classes sont ignorées', function()
	local env = harness()
	for _, c in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder' }) do env.add(200, 0, c) end
	env.step(5)
	T.assertEqual(#env.events, 0)
	T.assertEqual(env.rays, 0)
end)

-- ---------------------------------------------------------------------------
-- Pause, cinématique, pannes, remise à zéro
-- ---------------------------------------------------------------------------

T.test('pause et cinématique : rien n avance', function()
	local env = harness()
	env.add(300, 0)
	env.step(0.5)
	local entry = env.api:getState().entries[env.zombies[1].actor]
	local before = entry.windup
	env.api:update(0, { zombies = env.zombies, player = env.player })
	env.cutscene = {}
	env.step(3)
	T.assertEqual(entry.windup, before)
	env.cutscene = nil
	env.step(0.6)
	T.assertEqual(#env.emitted, 1)
end)

T.test('bruit ou son en panne : une ligne au journal, le jeu continue', function()
	local env = harness({ cooldown = 2, cooldownSpread = 0, minGap = 0 })
	env.noiseFails = true
	env.add(300, 0)
	env.api:configure(nil, { onScream = function() end })
	env.step(20)
	T.assertEqual(#env.logs, 1)
	T.assertFalse(env.api:isEmitting(env.zombies[1].actor), 'drapeau rendu malgré la panne')
	T.assertTrue(env.api:getState().totalScreams > 2)
end)

T.test('raycast absent : aucun cri, une ligne au journal', function()
	local env = harness()
	env.player.runGenericRaycastNoObject = nil
	env.add(300, 0)
	env.step(5)
	T.assertEqual(env.count('inhale'), 0)
	T.assertEqual(#env.logs, 1)
end)

T.test('reset et restore : tout est rendu, sans trace', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(0.5)
	env.api:reset()
	T.assertEqual(z.actor.swell, 1)
	T.assertEqual(z.actor.pathUseDelay, 0)
	T.assertEqual(env.count('stop'), 1)
	T.assertEqual(env.api:getState().gap, 0)
	T.assertTrue(env.api:isApplied())
	env.api:restore()
	env.api:restore()
	T.assertFalse(env.api:isApplied())
	T.assertEqual(next(env.renderer.objects), nil)
	T.assertTrue(env.api:apply(), 'réutilisable')
end)

--- Faux love.graphics : note les cercles, refuse un alpha hors bornes.
local function graphics(env)
	local g = { circles = {}, shader = 'nuit', blend = 'add', width = 7 }
	function g.getShader() return g.shader end
	function g.setShader(s) g.shader = s end
	function g.getBlendMode() return g.blend, 'premultiplied' end
	function g.setBlendMode(b) g.blend = b end
	function g.getLineWidth() return g.width end
	function g.setLineWidth(w) g.width = w end
	function g.setColor(r, gr, b, a)
		T.assertTrue(a >= 0 and a <= 255, 'alpha ' .. tostring(a))
		g.alpha = a
	end
	function g.circle(mode, x, y, radius)
		if env.drawFails then error('dessin cassé') end
		g.circles[#g.circles + 1] = { x = x, y = y, radius = radius, alpha = g.alpha }
	end
	env.api:configure(nil, { love = { graphics = g } })
	return g
end

T.test('dessin : visible pendant la préparation et le cri, sinon rien ; état rendu', function()
	local env = harness()
	local g = graphics(env)
	env.add(300, 0)
	T.assertFalse(env.api:drawFrame())
	local seen = 0
	for _ = 1, 150 do
		env.step(DT)
		g.circles = {}
		if env.api:drawFrame() then seen = seen + 1 end
		for _, c in ipairs(g.circles) do
			T.assertEqual(c.x, 300)
			T.assertTrue(c.radius <= screamer.DEFAULTS.drawRadius)
		end
		T.assertEqual(g.shader, 'nuit')
		T.assertEqual(g.blend, 'add')
		T.assertEqual(g.width, 7)
	end
	T.assertTrue(seen > 145, tostring(seen))
	env.step(1)
	T.assertFalse(env.api:drawFrame(), 'plus rien après le cri')
end)

T.test('dessin en panne : retiré de la liste, le cri fonctionne encore', function()
	local env = harness()
	graphics(env)
	env.add(300, 0)
	env.drawFails = true
	env.step(0.2)
	T.assertFalse(env.api:drawFrame())
	T.assertTrue(next(env.renderer.objects) ~= nil, 'jamais retiré pendant le parcours du rendu')
	env.step(1)
	T.assertEqual(next(env.renderer.objects), nil)
	T.assertEqual(#env.emitted, 1)
	T.assertFalse(env.api:apply(), 'pas de nouvel essai en boucle')
end)

-- ---------------------------------------------------------------------------
-- Réglages et conversion
-- ---------------------------------------------------------------------------

T.test('réglages : fragile, sans coup, cri entendu jusqu à la zone d audition', function()
	local z = config.zombies
	for _, other in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder' }) do
		T.assertTrue(z.screamer.healthMult < z[other].healthMult, other)
	end
	T.assertEqual(z.screamer.attacks, false)
	T.assertTrue(config.screamer.noiseRange <= config.horde.hearZone,
		'au-delà, hearsNoise refuserait le cri')
	T.assertTrue(config.screamer.noiseRange <= (config.horde.hearZoneOther or config.horde.hearZone),
		'hors mode zombie, le cri doit rester dans hearZoneOther (700 px)')
	T.assertTrue(config.screamer.maxAlive >= config.waves.screamerCountCap)
	for key in pairs(config.screamer) do
		T.assertTrue(key == 'maxAlive' or screamer.DEFAULTS[key] ~= nil, 'réglage inconnu : ' .. key)
	end
	for _, lang in ipairs({ 'fr', 'en' }) do
		local file = assert(io.open('../../files/localization/' .. lang .. '.lua'))
		local text = file:read('*a')
		file:close()
		for _, key in ipairs({ 'ds_msg_screamer_intro', 'ds_cat_screamer', 'ds_gameover_kills_screamer' }) do
			T.assertTrue(text:find(key .. ' = "', 1, true) ~= nil, lang .. ' : ' .. key)
		end
	end
end)

T.test('horde de Fuite : la première vague envoyée compte déjà un hurleur', function()
	local comp = wave_director.composeWave(config.waves, config.escape.hordeWave, T.makeRng(2))
	local n = 0
	for _, c in ipairs(comp) do if c == 'screamer' then n = n + 1 end end
	T.assertTrue(n >= 1 and n <= 2, tostring(n))
end)

T.test('conversion : rare (environ 4 %), reconnue après un rechargement', function()
	local rng, n = T.makeRng(3), 0
	for _ = 1, 5000 do
		if global_mode.pickCategory(rng, config.global.weights) == 'screamer' then n = n + 1 end
	end
	T.assertTrue(n > 130 and n < 280, tostring(n))
	T.assertEqual(global_mode.knownCategory({ animVar = 'ds_zombie_screamer' }), 'screamer')
end)

-- ---------------------------------------------------------------------------
-- Câblage du contrôleur
-- ---------------------------------------------------------------------------

local function wired()
	screamer.get():restore()
	local env = engine()
	env.sounds, env.hushed, env.kills, env.drops = {}, {}, {}, 0
	audio_director.playAt = function(name) env.sounds[#env.sounds + 1] = name end
	audio_director.play = function(name) env.sounds[#env.sounds + 1] = name end
	audio_director.hush = function(_, kind) env.hushed[kind] = (env.hushed[kind] or 0) + 1 end
	_G.getPlayerActor = function() return env.player end
	_G.game, _G.noise, _G.world = env.game, env.noise, { BITMASK_WORLD = 3 }
	_G.cutscene, _G.priorityRenderer = nil, env.renderer
	_G.actor = { EVENTS = { DIED = 'died' }, RELATIONSHIP_BITVALUES = { PLAYER = 1, NPC_ENEMY = 2 } }
	env.game.EVENTS = { RESET_STARTED = 1, RESET_FINISHED = 2, MAP_LOADED = 3, FINISHED_LOAD = 4 }
	controller.screamer, controller.screamerRetry = nil, 0
	controller.spitter, controller.exploder, controller.aiTracker = nil, nil, nil
	controller.currentWorldObj, controller.zombies, controller.gameTime = {}, {}, 0
	controller.horde = nil
	controller.lurkerLeft, controller.lurkerNext, controller.rng = 0, 0, T.makeRng(5)
	controller.director = { wave = 3, score = 0, totalKills = {}, holdNextGroup = function() end,
		notifyKilled = function(_, category, score)
			env.kills[#env.kills + 1] = { category = category, score = score }
		end }
	controller.drops = { rollZombieDrop = function() env.drops = env.drops + 1 return nil end }
	function env.add(x, y, category, flags)
		local z = env.zombie(x, y, category)
		z.wave = 3
		for k, v in pairs(flags or {}) do z[k] = v end
		z.actor.__dsSetStateWrapped = true -- posé sur tout zombie du mod
		controller.zombies[#controller.zombies + 1] = z
		return z
	end
	function env.step(seconds)
		for _ = 1, math.max(1, math.floor(seconds / DT + 0.5)) do
			env.time = env.time + DT
			controller.gameTime = env.time
			decay(controller.zombies)
			controller:updateScreamers(DT)
		end
	end
	function env.heard(name)
		local n = 0
		for _, s in ipairs(env.sounds) do if s == name then n = n + 1 end end
		return n
	end
	return env
end

--- Un auditeur avec l'enveloppe d'audition réelle du contrôleur ; le jeu
-- (onHearSound d'origine) note ce qui lui parvient.
local function listener(env, x, y, flags)
	local z = env.add(x, y, 'normal', flags)
	z.actor.onHearSound = function(self, nx, ny) self.goes = { nx, ny } end
	controller:setupDormantHearing(z, env.player)
	return z
end

T.test('contrôleur : le cri fait venir les autres vers lui, jamais vers le joueur', function()
	local env = wired()
	local caller = env.add(300, 0)
	local alert = listener(env, 800, 0, { senses = true })
	local lost = listener(env, 700, 0, { tracks = true, sees = false })
	local hunting = listener(env, 500, 0)
	local lurker = listener(env, 600, 0, { dormant = true, group = 'rodeur' })
	local statue = listener(env, 400, 0, { dormant = true, group = 'statue' })
	local far = listener(env, 1500, 0, { senses = true })
	controller.attendZombie = function(_, z) z.dormant, z.senses = nil, true return true end
	env.onNoise = function(x, y, radius, kind, emitter)
		for _, z in ipairs(controller.zombies) do
			if z.actor.onHearSound then z.actor:onHearSound(x, y, radius, kind, emitter) end
		end
	end
	env.step(1.8)
	controller.attendZombie = nil
	T.assertEqual(#env.emitted, 1)
	T.assertEqual(alert.probe.x, 300, 'aux aguets : va à la source du cri')
	T.assertTrue(alert.senses, 'graduel : il ne connaît pas le joueur')
	T.assertEqual(lost.goalX, 300, 'piste relancée vers le cri')
	T.assertFalse(lost.sees)
	T.assertEqual(hunting.actor.goes, nil, 'déjà en chasse : rien ne change')
	T.assertEqual(lurker.probe.x, 300, 'rôdeur endormi : réveillé')
	T.assertTrue(lurker.senses)
	T.assertEqual(statue.actor.goes, nil, 'une statue reste sourde')
	T.assertTrue(statue.dormant)
	T.assertEqual(far.actor.goes, nil, 'hors de portée')
	-- Un autre bruit de zombie reste ignoré.
	alert.probe = nil
	alert.actor:onHearSound(310, 0, 300, 7, caller.actor)
	T.assertEqual(alert.probe, nil)
end)

T.test('contrôleur : sons de préparation et de cri, coupés à la mort ; mort comptée', function()
	local env = wired()
	local z = env.add(300, 0)
	env.step(1)
	T.assertEqual(env.heard('ds_screamer_inhale'), 1)
	T.assertTrue(controller:isZombieBusy(z))
	z.actor.dead = true
	controller:handleEvent('died', z.actor)
	env.step(1)
	T.assertEqual(#env.emitted, 0, 'cri annulé')
	T.assertEqual(env.heard('ds_screamer_scream'), 0)
	T.assertEqual(env.hushed.inhale, 1)
	T.assertEqual(env.heard('ds_external_death_screamer'), 1)
	T.assertEqual(#env.kills, 1)
	T.assertEqual(env.kills[1].category, 'screamer')
	T.assertEqual(env.kills[1].score, config.zombies.screamer.score)
	T.assertEqual(env.drops, 1)
end)

T.test('contrôleur : étranglé selon les vrais états physiques, cri annulé', function()
	local env = wired()
	local z = env.add(300, 0)
	env.step(0.8)
	local old = horde_ai.stateID
	horde_ai.stateID = function() return 'goon_choked' end
	env.step(1)
	horde_ai.stateID = old
	T.assertEqual(#env.emitted, 0)
	T.assertFalse(controller:isZombieBusy(z))
end)

T.test('contrôleur : deux vivants au plus, le suivant arrive en classique', function()
	wired()
	local asked = {}
	local oldClassFor = zombie_types.classFor
	zombie_types.classFor = function(category) asked[#asked + 1] = category return nil end
	local oldConfig = config.zombies.screamer
	config.zombies.screamer = nil -- s'arrête juste après le choix de la classe
	controller.zombies = { { category = 'screamer', converted = true }, { category = 'screamer' } }
	controller:spawnZombieAt('screamer', 0, 0)
	controller.zombies[3] = { category = 'screamer' }
	T.assertTrue(controller:screamersFull())
	controller:spawnZombieAt('screamer', nil, nil)
	config.zombies.screamer, zombie_types.classFor = oldConfig, oldClassFor
	T.assertEqual(asked[1], 'screamer', 'un converti ne compte pas')
	T.assertEqual(asked[2], 'normal')
	controller.zombies = {}
end)

T.test('contrôleur : il ne frappe pas, les autres si', function()
	wired()
	local function stats(category)
		local npc = { canPerformMelee = function() return true end }
		controller:applyZombieStats(npc, category, 3)
		return npc:canPerformMelee()
	end
	T.assertFalse(stats('screamer'))
	T.assertTrue(stats('normal'))
	T.assertTrue(stats('exploder'))
end)

T.test('contrôleur : mort du joueur, fin de partie et nouvelle partie repartent de zéro', function()
	local env = wired()
	hud.restoreOverlay, hud.gameOver = function() end, function() end
	audio_director.setTankLayer = function() end
	local z = env.add(300, 0)
	env.step(0.8)
	controller.playerDead = false
	controller.director.gameOver = function() end
	controller:onPlayerDeath()
	T.assertEqual(next(controller.screamer:getState().entries), nil)
	T.assertEqual(z.actor.pathUseDelay, 0)
	controller.director = nil
	controller:teardownMode()
	T.assertEqual(controller.screamer, nil)
	T.assertFalse(controller:isZombieBusy(z))
	T.assertFalse(controller:isScream(z.actor))
	T.assertEqual(next(env.renderer.objects), nil)
	env = wired()
	env.add(300, 0)
	env.step(1.8)
	T.assertEqual(#env.emitted, 1, 'nouvelle partie : il crie de nouveau')
end)

os.exit(T.run() and 0 or 1)
