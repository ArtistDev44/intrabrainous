-- Explosif : mèche, explosion, murs, chaînes, neutralisations discrètes, rendu,
-- puis câblage du contrôleur (morts comptées une seule fois).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local exploder = require('scripts/exploder')
local death_effects = require('scripts/death_effects')
local config = require('scripts/config')
-- valeurs de base : le facteur de dégâts des zombies est testé à part (test_zombie_damage.lua)
config.zombieDamageFactor = 1
local controller = require('scripts/controller')
local audio_director = require('scripts/audio_director')
local global_mode = require('scripts/global_mode')
local wave_director = require('scripts/wave_director')
local zombie_types = require('scripts/zombie_types')
local hud = require('scripts/hud')

local DT = 1 / 60

--- Faux moteur : mêmes contrats que les dumps cités dans scripts/exploder.lua
-- (mort en file, DIED différé, dégâts par game.dealExplosionDamage et murs).
local function engine(options)
	options = options or {}
	local env = { walls = {}, actors = {}, deaths = {}, died = {}, blasts = {}, lamps = {} }

	local function blocked(x1, y1, x2, y2)
		for _, wall in ipairs(env.walls) do
			if x1 ~= x2 then
				local t = (wall.x - x1) / (x2 - x1)
				local y = y1 + (y2 - y1) * t
				if t >= 0 and t <= 1 and y >= wall.y1 and y <= wall.y2 then return true end
			end
		end
		return false
	end
	local hit = { reset = function(self) self.fixture = nil end }

	local function newActor(x, y, health)
		local a = { ACTOR = true, x = x, y = y, health = health, maxHealth = health,
			dead = false, unconscious = false, stateMap = {}, taken = {} }
		function a:getCenter() return self.x, self.y end
		a.getPos = a.getCenter
		function a:isDead() return self.dead end
		function a:isUnconscious() return self.unconscious end
		function a:getMaxHealth() return self.maxHealth end
		function a:getVirtualHeight() return 190 end
		-- goon.takeDamage : la mêlée fatale assomme, le reste tue ; actor onHitMelee.
		function a:takeDamage(amount, damageType, attacker)
			if self.health <= 0 then return end
			self.health = self.health - amount
			if self.health > 0 then return end
			if damageType == 3 then self.unconscious = true else self:die(attacker) end
		end
		function a:onHitMelee(attacker, amount, damageType) self:takeDamage(amount, damageType, attacker) end
		function a:runGenericRaycastNoObject(x1, y1, x2, y2)
			env.rays = (env.rays or 0) + 1
			hit.fixture = blocked(x1, y1, x2, y2) and {} or nil
			return hit
		end
		function a:onHitExplosion(blast, damage)
			self.taken[#self.taken + 1] = damage
			if self.health <= 0 then return end
			self.health = math.max(0, self.health - damage)
			if self.health == 0 then self:die(blast.thrower, blast) end
		end
		-- goon:die : jamais immédiat, une file ignorée au second appel.
		function a:die(attacker)
			if self.IN_DEATH_QUEUE then return end
			self.IN_DEATH_QUEUE = true
			env.deaths[#env.deaths + 1] = { actor = self, attacker = attacker }
		end
		env.actors[#env.actors + 1] = a
		return a
	end

	local player = newActor(0, 0, options.playerHealth or 100)
	player.PLAYER = true
	function player:getState()
		return { getPreventFireAOE = function() return env.inVent == true end }
	end
	env.player = player

	function env.zombie(x, y, category, health)
		local npc = newActor(x, y, health or 49)
		npc.FIGHTER, npc.delay, npc.swell = true, 0, 1
		function npc:setPathUseDelay(v) self.delay = v end
		function npc:setTargetViewAngleOverride(v) self.view = v end
		return { actor = npc, category = category or 'exploder' }
	end

	local grenade = {}
	grenade.__index = grenade
	for _, name in ipairs({ 'setThrowPosition', 'assignID', 'onPlacedIntoMap', 'setDepth',
		'setZ', 'setVirtualHeight', 'setUsePhysObjectAngle' }) do
		grenade[name] = function() end
	end
	function grenade:setPos(x, y) self.x, self.y = x, y end
	function grenade:setThrower(v) self.thrower = v end
	function grenade:calculateDamage(distance)
		return math.min(self.damage, math.max(self.minDamage,
			self.damage * (1 - distance / self.blastRange) + self.damageAdd))
	end
	function grenade:onBlast(target, distance)
		if not target.ACTOR then
			target.broken = self:calculateDamage(distance)
		elseif not target:isDead() then
			target:onHitExplosion(self, self:calculateDamage(distance))
		end
	end
	function grenade:_explode()
		env.blasts[#env.blasts + 1] = { x = self.x, y = self.y, at = env.time, noise = self.blastNoise }
		for _, list in ipairs({ env.actors, env.lamps }) do
			for _, target in ipairs(list) do
				local dx, dy = target.x - self.x, target.y - self.y
				local distance = math.sqrt(dx * dx + dy * dy)
				if distance <= self.blastRange
					and not blocked(self.x, self.y, target.x, target.y) then
					self:onBlast(target, distance)
				end
			end
		end
	end
	env.objects = { create = function(id)
		T.assertEqual(id, 'frag_grenade')
		return setmetatable({}, grenade)
	end }
	env.game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000, difficulty = {}, playerActor = player,
		addDynamicObject = function() end }
	env.renderer = { objects = {} }
	function env.renderer:add(object, priority) self.objects[object] = priority end
	function env.renderer:remove(object) self.objects[object] = nil end
	env.time = 0

	--- world:doNPCDeathCheck : vide la file, puis DIED.
	function env.processDeaths()
		local queue = env.deaths
		env.deaths = {}
		for _, death in ipairs(queue) do
			death.actor.dead, death.actor.unconscious = true, false
			death.actor.IN_DEATH_QUEUE = false
			env.died[#env.died + 1] = death
			if env.onDied then env.onDied(death.actor, death.attacker) end
		end
	end
	return env
end

--- Module seul, relié au faux moteur comme le fait le contrôleur.
local function harness(cfg, options)
	local env = engine(options)
	env.zombies, env.events, env.logs = {}, {}, {}
	env.effects = death_effects.new({}, function() return 0 end)
	local settings = {}
	for k, v in pairs(config.exploder) do settings[k] = v end
	-- chronologie des essais ; les valeurs du mod sont vérifiées à part
	settings.fuseTime, settings.shotFuse = 0.9, 0.8
	for k, v in pairs(cfg or {}) do settings[k] = v end
	env.api = exploder.new(settings, {
		game = env.game, world = { BITMASK_WORLD = 3 }, priorityRenderer = env.renderer,
		cutscene = { state = { getCutscene = function() return env.cutscene end } },
		log = function(msg) env.logs[#env.logs + 1] = msg end,
		swell = function(npc, factor) npc.swell = factor end,
		isEnemy = function(target) return target.FIGHTER == true end,
		explode = function(entry, blastCfg)
			blastCfg.onVictim = function(target)
				death_effects.markVictim(env.effects, target, entry.depth)
			end
			return death_effects.explode(entry, blastCfg,
				{ objects = env.objects, game = env.game, player = env.player })
		end,
		onFuse = function(x, y, npc)
			env.events[#env.events + 1] = { 'fuse', x, y, npc, at = env.time }
		end,
		onBurst = function(x, y, npc)
			env.events[#env.events + 1] = { 'burst', x, y, npc, at = env.time }
		end,
	})
	T.assertTrue(env.api:apply())
	env.onDied = function(actor)
		for i, z in ipairs(env.zombies) do
			if z.actor == actor then
				table.remove(env.zombies, i)
				if z.category == 'exploder' then
					z.fate = env.api:onDeath(z, nil, nil,
						death_effects.deathDepth(env.effects, actor))
				end
				break
			end
		end
	end
	function env.add(x, y, category, health)
		local z = env.zombie(x, y, category, health)
		env.zombies[#env.zombies + 1] = z
		return z
	end
	function env.step(seconds, dt)
		dt = dt or DT
		for _ = 1, math.max(1, math.floor(seconds / dt + 0.5)) do
			env.time = env.time + dt
			env.processDeaths()
			env.api:update(dt, { zombies = env.zombies, player = env.player,
				damageMult = env.damageMult, healthMult = env.healthMult })
		end
	end
	return env
end

local function kinds(env)
	local out = {}
	for _, e in ipairs(env.events) do out[#out + 1] = e[1] end
	return table.concat(out, ',')
end

-- ---------------------------------------------------------------------------
-- Mèche
-- ---------------------------------------------------------------------------

T.test('mèche : au-delà de 70 px il court, à portée il s arrête et explose 0,9 s après', function()
	local env = harness()
	local z = env.add(90, 0)
	env.step(1)
	T.assertEqual(kinds(env), '')
	T.assertFalse(env.api:isBusy(z.actor))
	z.actor.x = 65
	env.step(DT)
	T.assertEqual(kinds(env), 'fuse')
	T.assertTrue(env.api:isBusy(z.actor))
	T.assertTrue(z.actor.delay > 0.9, 'immobile pendant toute la mèche')
	T.assertNear(z.actor.view, 180, 1e-6, 'tourné vers le joueur')
	local lit = env.events[1].at
	env.step(0.85)
	T.assertEqual(kinds(env), 'fuse', 'pas encore')
	T.assertTrue(z.actor.swell > 1.15, 'le corps gonfle : ' .. z.actor.swell)
	env.step(0.1)
	T.assertEqual(kinds(env), 'fuse,burst')
	T.assertNear(env.events[2].at - lit, 0.9, 0.03)
	env.step(1)
	T.assertEqual(#env.blasts, 1, 'une seule explosion')
	T.assertEqual(#env.died, 1, 'et une seule mort')
	T.assertEqual(env.died[1].attacker, nil, 'sans attaquant')
	T.assertEqual(z.fate, 'spent')
	T.assertTrue(z.selfDestruct)
	T.assertEqual(#env.zombies, 0, 'il ne retient pas la vague')
end)

T.test('mèche : une fois allumée elle ne s éteint plus, fuir reste possible', function()
	local env = harness()
	env.add(65, 0)
	env.step(DT)
	-- 80 px/s vers la gauche pendant la mèche : sorti du rayon.
	for _ = 1, 60 do
		env.player.x = env.player.x - 80 * DT
		env.step(DT)
	end
	T.assertEqual(#env.blasts, 1)
	T.assertEqual(#env.player.taken, 0, 'hors du rayon')
end)

T.test('mèche : ni à travers un mur, ni endormi, ni aux aguets, ni joueur mort ou en conduit', function()
	local env = harness()
	env.walls = { { x = 30, y1 = -50, y2 = 50 } }
	env.add(60, 0)
	env.step(1)
	T.assertTrue(env.rays <= 8, 'raycasts espacés : ' .. env.rays)
	T.assertEqual(kinds(env), '')
	for _, setup in ipairs({
		function(e, z) z.dormant = true end,
		function(e, z) z.senses = true end,
		function(e) e.player.dead = true end,
		function(e) e.inVent = true end,
		function(e) e.cutscene = {} end,
		function(e, z) z.category = 'normal' end,
	}) do
		local e = harness()
		setup(e, e.add(50, 0))
		e.step(1.5)
		T.assertEqual(kinds(e), '')
		T.assertEqual(#e.blasts, 0)
	end
end)

T.test('mèche : suspendue par une cinématique et par la pause', function()
	local env = harness()
	env.add(50, 0)
	env.step(0.5)
	env.cutscene = {}
	env.step(2)
	env.api:update(0, { zombies = env.zombies, player = env.player })
	T.assertEqual(#env.blasts, 0)
	env.cutscene = nil
	env.step(0.5)
	T.assertEqual(#env.blasts, 1)
end)

T.test('mèche : si le moteur refuse la mort, il n est jamais figé pour toujours', function()
	local env = harness()
	local z = env.add(60, 0, 'exploder', 100000)
	z.actor.die = function() error('refus') end
	env.step(1)
	T.assertEqual(#env.blasts, 1)
	T.assertTrue(env.api:isBusy(z.actor))
	env.player.x = -500
	env.step(1.2)
	T.assertFalse(env.api:isBusy(z.actor), 'il reprend sa course')
	T.assertEqual(z.actor.swell, 1)
	T.assertEqual(z.selfDestruct, nil)
end)

-- ---------------------------------------------------------------------------
-- Mort
-- ---------------------------------------------------------------------------

T.test('abattu de loin : explosion immédiate, joueur indemne', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(0.1)
	z.actor:die(env.player)
	env.step(DT * 2)
	T.assertEqual(kinds(env), 'burst')
	T.assertEqual(z.fate, 'blast')
	T.assertEqual(z.selfDestruct, nil, 'score et butin gardés')
	T.assertEqual(#env.player.taken, 0)
	T.assertEqual(env.api:onDeath(z), 'spent', 'second appel sans effet')
	env.step(1)
	T.assertEqual(#env.blasts, 1)
end)

T.test('endormi abattu ou touché pendant sa mèche : explosion immédiate aussi', function()
	local env = harness()
	local z = env.add(300, 0)
	z.dormant = true
	z.actor:die(env.player)
	env.step(DT)
	T.assertEqual(#env.blasts, 1)
	local e = harness()
	local lit = e.add(60, 0)
	e.step(0.3)
	lit.actor:die(e.player)
	e.step(DT * 2)
	T.assertEqual(#e.blasts, 1)
	T.assertEqual(lit.actor.swell, 1, 'le cadavre reprend sa taille')
	e.step(2)
	T.assertEqual(#e.blasts, 1)
end)

T.test('égorgé ou étranglé avant la mèche : désamorcé', function()
	for _, id in ipairs({ 'goon_receive_throat_cut', 'goon_subdued' }) do
		local env = harness()
		local z = env.add(20, 0)
		z.dormant = true
		z.actor.stateMap[id] = {}
		z.actor.state = z.actor.stateMap[id]
		env.step(0.5)
		if id == 'goon_subdued' then z.actor.unconscious, z.knockedOutAt = true, 1 end
		z.actor:die(env.player)
		z.actor.state = {}
		env.step(2)
		T.assertEqual(z.fate, 'defused', id)
		T.assertEqual(#env.blasts, 0)
		T.assertEqual(kinds(env), '')
	end
end)

T.test('saisi mais relâché, il redevient dangereux ; saisi pendant la mèche, elle s éteint', function()
	local env = harness()
	local z = env.add(300, 0)
	z.actor.stateMap.goon_subdued = {}
	z.actor.state = z.actor.stateMap.goon_subdued
	env.step(0.2)
	z.actor.state = {}
	env.step(0.1)
	z.actor:die(env.player)
	env.step(0.1)
	T.assertEqual(z.fate, 'blast')
	local e = harness()
	local late = e.add(50, 0)
	e.step(0.3)
	late.actor.stateMap.goon_subdued = {}
	late.actor.state = late.actor.stateMap.goon_subdued
	e.step(1)
	T.assertEqual(#e.blasts, 0)
	T.assertFalse(e.api:isBusy(late.actor))
end)

T.test('assommé par un projectile : la mèche brûle au sol, le temps de reculer', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(0.1)
	env.player.x = 270
	z.actor:takeDamage(1, 1, env.player)
	z.actor.unconscious, z.knockedOutAt = true, 1
	z.actor:die(env.player)
	env.step(0.5)
	T.assertEqual(z.fate, 'fuse')
	T.assertEqual(kinds(env), 'fuse')
	env.player.x = 100
	env.step(0.6)
	T.assertEqual(kinds(env), 'fuse,burst')
	T.assertEqual(#env.player.taken, 0)
	-- Mèche déjà entamée : seul le reste brûle.
	local e = harness()
	local lit = e.add(60, 0)
	e.step(0.5)
	lit.lastHit = 'shot'
	lit.actor.unconscious, lit.knockedOutAt = true, 1
	lit.actor:die(e.player)
	e.step(0.45)
	T.assertEqual(kinds(e), 'fuse,burst')
end)

-- ---------------------------------------------------------------------------
-- Désamorçage
-- ---------------------------------------------------------------------------

local TYPES = { BULLET = 1, EXPLOSION = 2, MELEE = 3, LETHAL = 4, FIRE = 6 }
_G.actor = { DAMAGE_TYPE = TYPES }

T.test('mèche du mod : 3,6 s à portée, 2 s une fois touché ; dégâts et rayon inchangés', function()
	local cfg = config.exploder
	T.assertEqual(cfg.fuseTime, 3.6)
	T.assertEqual(cfg.shotFuse, 2)
	T.assertEqual(exploder.DEFAULTS.shotFuse, cfg.shotFuse, 'repli identique')
	T.assertEqual(exploder.DEFAULTS.fuseTime, cfg.fuseTime, 'repli identique')
	T.assertEqual(cfg.radius, 130)
	T.assertEqual(cfg.playerCap, 0.80)
	local env = harness({ fuseTime = cfg.fuseTime })
	env.add(60, 0)
	env.step(3.5)
	T.assertEqual(kinds(env), 'fuse', 'encore en préparation à 3,5 s')
	env.step(0.2)
	T.assertEqual(kinds(env), 'fuse,burst')
	T.assertNear(env.events[2].at - env.events[1].at, 3.6, 0.05)
	for _, down in ipairs({ false, true }) do -- debout, puis assommé au sol par un projectile
		local e = harness({ fuseTime = cfg.fuseTime, shotFuse = cfg.shotFuse })
		local z = e.add(300, 0)
		e.step(0.1)
		z.actor:takeDamage(500, TYPES.BULLET, e.player, {})
		if down then
			z.actor.unconscious, z.knockedOutAt = true, 1
			z.actor:die(e.player)
		end
		e.step(1.9)
		T.assertEqual(kinds(e), 'fuse', 'encore en préparation à 1,9 s')
		e.step(0.3)
		T.assertEqual(kinds(e), 'fuse,burst')
		T.assertNear(e.events[2].at - e.events[1].at, 2, 0.05)
		T.assertEqual(#e.blasts, 1)
	end
end)

T.test('mèche du mod : le corps enfle tout du long, sans palier ni reprise', function()
	local env = harness({ fuseTime = config.exploder.fuseTime })
	local z, sums, frames = env.add(60, 0), {}, 0
	env.step(DT)
	for part = 1, 6 do -- moyenne par tranche de 0,58 s : le tremblement s'y annule
		local sum = 0
		for _ = 1, 35 do env.step(DT) sum, frames = sum + z.actor.swell, frames + 1 end
		sums[part] = sum / 35
		if part > 1 then
			T.assertTrue(sums[part] > sums[part - 1] + 0.03, 'tranche ' .. part .. ' : ' .. sums[part])
		end
	end
	T.assertEqual(#env.blasts, 0)
end)

T.test('mèche coupée court : son arrêté, une seule fois ; allée au bout, elle finit seule', function()
	local stopped
	local function lit()
		local env = harness()
		stopped = 0
		env.api:configure(nil, { onStop = function() stopped = stopped + 1 end })
		local z = env.add(60, 0)
		env.step(0.3)
		return env, z
	end
	local env, z = lit()
	z.actor:takeDamage(1, TYPES.EXPLOSION, env.player) -- souffle : il éclate tout de suite
	env.step(0.1)
	T.assertEqual(#env.blasts, 1)
	T.assertEqual(stopped, 1)
	env, z = lit()
	z.lastHit = 'shot'
	z.actor:die(env.player)
	env.step(0.1)
	T.assertEqual(stopped, 1)
	env = lit()
	env.step(1)
	T.assertEqual(#env.blasts, 1)
	T.assertEqual(stopped, 0)
end)

T.test('nature du coup : projectile ou corps à corps', function()
	local who, proj = {}, { getFirer = function() end }
	T.assertEqual(exploder.hitKind(TYPES, TYPES.BULLET, who, {}), 'shot')
	T.assertEqual(exploder.hitKind(TYPES, TYPES.EXPLOSION, who), 'shot')
	T.assertEqual(exploder.hitKind(TYPES, TYPES.FIRE, who), 'shot')
	T.assertEqual(exploder.hitKind(TYPES, TYPES.MELEE, who, who), 'melee', 'coup de pied')
	T.assertEqual(exploder.hitKind(TYPES, TYPES.MELEE, who), 'melee', 'porte')
	T.assertEqual(exploder.hitKind(TYPES, TYPES.MELEE, who, proj), 'shot', 'caoutchouc')
end)

-- katana : mêlée de type BULLET ; la distinction vient de onHitMelee.
T.test('mêlée pendant la mèche : désamorcé, mort ou non, katana compris', function()
	for _, case in ipairs({ { 500, TYPES.MELEE }, { 5, TYPES.MELEE }, { 500, TYPES.BULLET },
		{ 5, TYPES.BULLET }, { 500, TYPES.LETHAL } }) do
		local env = harness()
		local told = {}
		env.api:configure(nil, { onDisarm = function(_, _, _, lit) told[#told + 1] = lit end })
		local z = env.add(30, 0)
		env.step(0.3)
		T.assertTrue(env.api:isBusy(z.actor))
		z.actor:onHitMelee(env.player, case[1], case[2])
		T.assertFalse(env.api:isBusy(z.actor), 'la pulsation s arrête aussitôt')
		T.assertEqual(z.actor.swell, 1)
		if z.actor.unconscious then z.knockedOutAt = 1; z.actor:die(env.player) end
		env.step(2)
		T.assertEqual(z.fate, 'defused')
		T.assertEqual(#env.blasts, 0)
		T.assertEqual(#env.zombies, 0)
		T.assertEqual(#told, 1)
		T.assertTrue(told[1])
		T.assertEqual(z.selfDestruct, nil)
	end
end)

T.test('mêlée fatale pendant la ruée : aucune explosion', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(0.1)
	z.actor:onHitMelee(env.player, 500, TYPES.BULLET)
	env.step(1)
	T.assertEqual(z.fate, 'defused')
	T.assertEqual(#env.blasts, 0)
end)

T.test('touché de loin, même mortellement : il s arrête, se prépare, puis éclate', function()
	for _, amount in ipairs({ 5, 500 }) do
		local env = harness()
		local z = env.add(300, 0)
		env.step(0.1)
		z.actor:takeDamage(amount, TYPES.BULLET, env.player, {})
		env.step(DT * 2)
		T.assertFalse(z.actor.dead, 'la balle ne le couche pas avant l heure')
		T.assertEqual(z.actor.health, 48, 'un point : ce qui surveille sa santé le sait blessé')
		T.assertTrue(env.api:isBusy(z.actor), 'il s arrête')
		T.assertTrue(z.actor.__dsBursting, 'les tourelles le laissent')
		T.assertEqual(kinds(env), 'fuse')
		env.step(0.6)
		T.assertEqual(kinds(env), 'fuse', 'il se prépare encore')
		T.assertTrue(z.actor.swell > 1.15, 'il enfle : ' .. z.actor.swell)
		env.step(0.3)
		T.assertEqual(kinds(env), 'fuse,burst')
		T.assertEqual(#env.blasts, 1)
		T.assertEqual(#env.died, 1)
		T.assertEqual(env.died[1].attacker, env.player, 'mort au crédit du joueur')
		T.assertEqual(z.selfDestruct, nil, 'score et butin gardés')
		env.step(2)
		T.assertEqual(#env.blasts, 1)
	end
end)

T.test('rafale : les balles suivantes ne changent rien au délai', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(0.1)
	for _ = 1, 7 do
		z.actor:takeDamage(31, TYPES.BULLET, env.player, {})
		env.step(0.1)
		T.assertEqual(#env.blasts, 0)
	end
	env.step(0.2)
	T.assertEqual(kinds(env), 'fuse,burst')
	T.assertNear(env.events[2].at - env.events[1].at, 0.8, 0.03)
end)

T.test('touché pendant sa mèche : elle est raccourcie, le corps ne dégonfle pas', function()
	local env = harness({ fuseTime = 3.6, shotFuse = 2 })
	local z = env.add(60, 0)
	env.step(1)
	local before = z.actor.__dsExploderZ and env.api:getState().entries[z.actor].progress
	z.actor:takeDamage(500, TYPES.BULLET, env.player, {})
	env.step(DT)
	local after = env.api:getState().entries[z.actor].progress
	T.assertTrue(after >= before, before .. ' puis ' .. after)
	env.step(1.9)
	T.assertEqual(#env.blasts, 0)
	env.step(0.15)
	T.assertEqual(#env.blasts, 1, '2 s après le coup')
	-- mèche presque au bout : une balle ne la rallonge pas
	local e = harness({ fuseTime = 3.6, shotFuse = 2 })
	local late = e.add(60, 0)
	e.step(3)
	late.actor:takeDamage(500, TYPES.BULLET, e.player, {})
	e.step(0.7)
	T.assertEqual(#e.blasts, 1)
end)

T.test('explosion ou feu pendant la préparation : il éclate aussitôt', function()
	for _, kind in ipairs({ TYPES.EXPLOSION, TYPES.FIRE }) do
		local env = harness()
		local z = env.add(300, 0)
		env.step(0.1)
		z.actor:takeDamage(5, TYPES.BULLET, env.player, {})
		env.step(0.2)
		z.actor:takeDamage(1, kind, env.player, {})
		env.step(DT * 3)
		T.assertEqual(#env.blasts, 1)
	end
end)

T.test('mêlée pendant la préparation d un blessé : désamorcé', function()
	local env = harness()
	local z = env.add(30, 0)
	env.step(DT)
	z.actor:takeDamage(5, TYPES.BULLET, env.player, {})
	env.step(0.2)
	z.actor:onHitMelee(env.player, 500, TYPES.MELEE)
	env.step(2)
	T.assertEqual(#env.blasts, 0)
end)

T.test('endormi touché par une balle : il se prépare aussi', function()
	local env = harness()
	local z = env.add(300, 0)
	z.dormant = true
	env.step(0.1)
	z.actor:takeDamage(500, TYPES.BULLET, env.player, {})
	z.dormant = false -- le contrôleur le réveille : sa santé a baissé
	env.step(1)
	T.assertEqual(kinds(env), 'fuse,burst')
end)

T.test('module remis à zéro : une balle redevient une balle', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(0.1)
	env.api:reset()
	z.actor:takeDamage(500, TYPES.BULLET, env.player, {})
	T.assertTrue(z.actor.health <= 0, 'dégâts reçus')
end)

T.test('blessé en mêlée puis abattu : il explose', function()
	local env = harness()
	local z = env.add(300, 0)
	env.step(0.1)
	z.actor:onHitMelee(env.player, 5, TYPES.MELEE)
	z.actor:takeDamage(500, TYPES.BULLET, env.player, {})
	env.step(1)
	T.assertEqual(#env.blasts, 1)
end)

T.test('assommé sans projectile (tranquillisant) : désamorcé', function()
	local env = harness()
	local z = env.add(60, 0)
	env.step(0.3)
	z.actor.unconscious, z.knockedOutAt = true, 1
	z.actor:die(env.player)
	env.step(2)
	T.assertEqual(z.fate, 'defused')
	T.assertEqual(#env.blasts, 0)
end)

-- ---------------------------------------------------------------------------
-- Dégâts
-- ---------------------------------------------------------------------------

T.test('dégâts au joueur : 76,5 % au contact, dégressifs, jamais mortels à pleine santé', function()
	local cfg = config.exploder
	T.assertEqual(exploder.playerDamage(cfg, 100, 0), 77)
	T.assertEqual(exploder.playerDamage(cfg, 100, 35), 77)
	T.assertEqual(exploder.playerDamage(cfg, 200, 0), 153, 'part de la santé max')
	T.assertEqual(exploder.playerDamage(cfg, 100, 130), 14)
	local last = 78
	for d = 0, 130, 5 do
		local amount = exploder.playerDamage(cfg, 100, d)
		T.assertTrue(amount <= last and amount >= 14, 'dégressif à ' .. d)
		last = amount
	end
	T.assertEqual(exploder.playerDamage(cfg, 100, 0, 10), 80, 'plafond, même en très difficile')
	T.assertEqual(exploder.playerDamage(cfg, 100, 0, 1, 60), 20, 'rafale : le reste du plafond')
	T.assertEqual(exploder.playerDamage(cfg, 100, 0, 1, 80), 0)
	T.assertEqual(exploder.playerDamage(cfg, nil, 0), 77, 'santé max inconnue : 100')
end)

T.test('trois explosifs collés au joueur ne le tuent pas à pleine santé', function()
	local env = harness()
	env.damageMult = 1.25
	env.add(30, 0)
	env.add(-30, 0)
	env.add(0, 30)
	env.step(2)
	T.assertEqual(#env.blasts, 3)
	T.assertTrue(env.player.health >= 20, 'santé restante : ' .. env.player.health)
	T.assertEqual(#env.zombies, 0)
end)

T.test('murs : protègent le joueur et les zombies', function()
	local env = harness()
	env.add(100, 0)
	local sheltered = env.add(100, 60, 'normal', 70)
	env.walls = { { x = 50, y1 = -100, y2 = 100 } }
	env.player.x = 20
	env.zombies[1].actor:die(env.player)
	env.step(0.1)
	T.assertEqual(#env.blasts, 1)
	T.assertEqual(#env.player.taken, 0)
	T.assertEqual(#sheltered.actor.taken, 1, 'même côté du mur : touché')
end)

T.test('intérêt tactique : les zombies proches meurent, les autres sont blessés', function()
	local env = harness()
	local z = env.add(400, 0)
	local near, far = env.add(400, 40, 'normal', 70), env.add(400, 100, 'normal', 70)
	local tank = env.add(430, 0, 'tank', 315)
	local out = env.add(400, 140, 'normal', 70)
	local civilian = env.zombie(410, 0, 'normal', 70).actor
	civilian.FIGHTER = false
	local lamp = { x = 420, y = 0, GRENADE_BREAKABLE = true }
	env.lamps[1] = lamp
	z.actor:die(env.player)
	env.step(0.1)
	T.assertTrue(near.actor.dead)
	T.assertTrue(far.actor.health > 0 and far.actor.health < 70)
	T.assertTrue(tank.actor.health > 150 and tank.actor.health < 315)
	T.assertEqual(out.actor.health, 70)
	T.assertEqual(#civilian.taken, 0, 'civils et alliés épargnés')
	T.assertTrue(lamp.broken > 0, 'les lampes gardent le calcul du jeu')
	T.assertEqual(env.blasts[1].noise, 900)
	-- La santé des vagues avancées ne rend pas l'explosion inutile.
	T.assertEqual(exploder.zombieDamage(config.exploder, 0, 1.5), 180)
end)

T.test('réaction en chaîne : une victime explose après un court délai, chacun une fois', function()
	local env = harness({ maxChainDepth = 10 })
	for i = 0, 5 do env.add(400 + i * 50, 0) end
	env.zombies[1].actor:die(env.player)
	env.step(3)
	T.assertEqual(#env.blasts, 6)
	T.assertEqual(#env.died, 6)
	for i = 2, 6 do
		T.assertTrue(env.blasts[i].at >= env.blasts[1].at)
	end
	T.assertTrue(env.blasts[6].at - env.blasts[1].at >= 0.2, 'étalée dans le temps')
end)

T.test('réaction en chaîne : bornée en profondeur, en file et par image', function()
	local env = harness({ maxChainDepth = 1, zombieDamage = 60, radius = 60, fullRadius = 50 })
	for i = 0, 5 do env.add(400 + i * 50, 0) end
	env.zombies[1].actor:die(env.player)
	env.step(3)
	T.assertEqual(#env.blasts, 2, 'profondeurs 0 et 1 seulement')
	T.assertEqual(#env.died, 3, 'la suivante meurt sans exploser')
	local many = harness({ maxQueue = 4 })
	for i = 1, 10 do
		many.add(400 + i * 300, 0).actor:die(many.player)
	end
	many.step(DT)
	T.assertEqual(#many.blasts, 1, 'une explosion par image')
	many.step(1)
	T.assertEqual(#many.blasts, 4)
	T.assertEqual(#many.zombies, 0)
end)

T.test('profondeur : portée par la victime, la mort du moteur étant différée', function()
	local state = death_effects.new({}, function() return 0 end)
	local killed, wounded = { health = 0 }, { health = 12 }
	T.assertTrue(death_effects.markVictim(state, killed, 0))
	T.assertFalse(death_effects.markVictim(state, wounded, 0))
	T.assertEqual(death_effects.deathDepth(state, killed), 1)
	T.assertEqual(death_effects.deathDepth(state, wounded), 0, 'mort ordinaire plus tard')
	T.assertEqual(death_effects.deathDepth(state, wounded, 1), 2, 'explosion en cours')
	T.assertEqual(death_effects.deathDepth(nil, killed), 0)
end)

-- ---------------------------------------------------------------------------
-- Rendu
-- ---------------------------------------------------------------------------

local function graphics(calls)
	local g = {}
	for _, name in ipairs({ 'setColor', 'setBlendMode', 'setLineWidth', 'setShader', 'line', 'rectangle' }) do
		g[name] = function(...) calls[#calls + 1] = { name, ... } end
	end
	g.circle = function(mode, x, y, radius)
		if calls.broken then error('dessin') end
		calls[#calls + 1] = { 'circle', mode, x, y, radius }
	end
	g.getBlendMode = function() return 'alpha', 'premultiplied' end
	g.getLineWidth = function() return 7 end
	g.getShader = function() return 'ombre' end
	return g
end

T.test('rendu : le corps et quelques spores, aucun cercle ni trait autour ; état restitué', function()
	local env = harness({ fuseTime = config.exploder.fuseTime })
	local calls = {}
	env.api:configure(nil, { love = { graphics = graphics(calls) } })
	T.assertFalse(env.api:drawFrame())
	T.assertEqual(#calls, 0)
	local object = env.api:getState().object
	T.assertNear(env.renderer.objects[object], 999999.58)
	env.add(60, 0)
	local first, last
	for _ = 1, 7 do
		env.step(0.5)
		for i = #calls, 1, -1 do calls[i] = nil end
		for _, layer in ipairs(env.api:getState().objects) do layer:draw() end
		local sac, dust, far = 0, 0, 0
		for _, call in ipairs(calls) do
			if call[1] == 'circle' then
				T.assertEqual(call[2], 'fill', 'ni cercle du souffle, ni compte à rebours')
				T.assertTrue(call[5] < 16, 'rien de plus grand que le sac : ' .. call[5])
				sac = math.max(sac, call[5])
			elseif call[1] == 'rectangle' then
				T.assertTrue(call[5] <= 2 and call[6] <= 2, 'des grains')
				dust, far = dust + 1, math.max(far, math.sqrt((call[3] - 60) ^ 2 + call[4] ^ 2))
			end
		end
		T.assertTrue(far <= config.exploder.radius + 2, 'jamais au-delà du souffle')
		last = { sac = sac, dust = dust, far = far }
		first = first or last
	end
	T.assertTrue(last.sac > first.sac + 4, 'le sac enfle')
	T.assertTrue(last.dust > first.dust * 3, 'les spores s accumulent')
	T.assertTrue(last.far > config.exploder.radius * 0.9, 'à la fin elles montrent où va le souffle')
	T.assertEqual(calls[#calls][2], 'ombre', 'shader rendu')
	T.assertEqual(calls[#calls - 1][2], 7, 'épaisseur de trait rendue')
end)

T.test('rendu en panne : retiré hors du dessin, l explosif reste actif', function()
	local env = harness()
	local calls = { broken = true }
	env.api:configure(nil, { love = { graphics = graphics(calls) } })
	env.add(60, 0)
	env.step(0.3)
	T.assertFalse(env.api:drawFrame())
	T.assertTrue(next(env.renderer.objects) ~= nil, 'liste intacte pendant le dessin')
	env.step(1)
	T.assertEqual(next(env.renderer.objects), nil)
	T.assertEqual(#env.blasts, 1)
	T.assertTrue(env.api:restore())
	T.assertTrue(env.api:apply())
end)

T.test('reset : mèches et explosions oubliées, tailles rendues', function()
	local env = harness()
	local z = env.add(60, 0)
	env.step(0.5)
	env.api:reset()
	T.assertEqual(z.actor.swell, 1)
	T.assertEqual(z.actor.delay, 0)
	T.assertFalse(env.api:isBusy(z.actor))
	env.zombies[1] = nil
	env.step(1)
	T.assertEqual(#env.blasts, 0)
end)

-- ---------------------------------------------------------------------------
-- Vagues, conversion et apparence
-- ---------------------------------------------------------------------------

T.test('vagues : aucun avant la 6e, puis 1 ou 2, et le dernier ferme la vague', function()
	local cfg = config.waves
	for wave = 1, 100 do
		local list = wave_director.composeWave(cfg, wave, T.makeRng(wave))
		local n = 0
		for i, c in ipairs(list) do
			if c == 'exploder' then
				n = n + 1
				T.assertTrue(i > #list * 0.7, 'vague ' .. wave .. ' : au rang ' .. i .. ' sur ' .. #list)
			end
		end
		if wave < 6 then T.assertEqual(n, 0, 'vague ' .. wave)
		else
			T.assertTrue(n >= 1 and n <= 2, 'vague ' .. wave .. ' : ' .. n)
			T.assertEqual(list[#list], 'exploder')
		end
	end
end)

T.test('missions : deux explosifs au plus, loin du départ et éloignés l un de l autre', function()
	T.assertEqual(config.global.weights.exploder or 0, 0, 'plus de tirage au hasard')
	local cfg, points = config.global.lateExploders, {}
	for i = 1, 60 do points[i] = { x = i * 50, y = (i % 5) * 40, key = 'g' .. i } end
	local picked, n = global_mode.lateExploders(points, 0, 0, cfg)
	T.assertEqual(n, 2)
	local kept = {}
	for _, p in ipairs(points) do if picked[p.key] then kept[#kept + 1] = p end end
	T.assertEqual(#kept, 2)
	for _, p in ipairs(kept) do T.assertTrue(p.x >= 0.6 * 3000, 'dans le dernier tiers : ' .. p.x) end
	T.assertTrue(math.abs(kept[1].x - kept[2].x) >= 380)
	local _, few = global_mode.lateExploders({ points[1], points[2] }, 0, 0, cfg)
	T.assertEqual(few, 0, 'petite carte : aucun')
	local _, none = global_mode.lateExploders(points, nil, nil, cfg)
	T.assertEqual(none, 0, 'départ inconnu : aucun')
end)

T.test('un explosif déjà placé est reconnu', function()
	T.assertEqual(global_mode.knownCategory({ animVar = 'ds_zombie_exploder' }), 'exploder')
end)

T.test('classe : vitesse entre classique et sprinter, fragile, textes FR et EN', function()
	local z = config.zombies
	T.assertTrue(z.exploder.speedMult > z.normal.speedMult)
	T.assertTrue(z.exploder.speedMult < z.sprinter.speedMult)
	T.assertTrue(z.exploder.healthMult < z.normal.healthMult)
	for _, lang in ipairs({ 'fr', 'en' }) do
		local file = assert(io.open('../../files/localization/' .. lang .. '.lua'))
		local text = file:read('*a')
		file:close()
		for _, key in ipairs({ 'ds_msg_exploder_intro', 'ds_cat_exploder',
			'ds_gameover_kills_exploder' }) do
			T.assertTrue(text:find(key .. ' = "', 1, true) ~= nil, lang .. ' : ' .. key)
		end
	end
end)

T.test('gonflement : multiplié à l échelle de la classe, accepté par verifyVisual', function()
	local avatar = { rScaleX = 1, rScaleY = 1 }
	function avatar:setRenderScale(x, y) self.rScaleX, self.rScaleY = x, y end
	local npc = { avatar = avatar }
	local oldStatus = zombie_types.spriteStatus
	zombie_types.spriteStatus = { exploder = true }
	npc.setAnimVariant = function(self, name) self.animVar = name end
	zombie_types.applyVisual(npc, 'exploder')
	T.assertNear(avatar.rScaleX, 1.18, 1e-9)
	T.assertTrue(zombie_types.setSwell(npc, 1.25))
	T.assertNear(avatar.rScaleY, 1.18 * 1.25, 1e-9)
	T.assertTrue(zombie_types.verifyVisual(npc, 'exploder'), 'gonflé : allure correcte')
	avatar:setRenderScale(-1, 1)
	T.assertNear(avatar.rScaleX, -1.18 * 1.25, 1e-9)
	T.assertTrue(zombie_types.setSwell(npc, 1))
	T.assertNear(avatar.rScaleX, -1.18, 1e-9)
	T.assertFalse(zombie_types.setSwell({}, 1.2), 'sans avatar : ignoré')
	zombie_types.spriteStatus = oldStatus
end)

-- ---------------------------------------------------------------------------
-- Câblage du contrôleur
-- ---------------------------------------------------------------------------

local function wired()
	local env = engine()
	env.sounds, env.kills, env.drops = {}, {}, 0
	audio_director.playAt = function(name) env.sounds[#env.sounds + 1] = name end
	audio_director.play = function(name) env.sounds[#env.sounds + 1] = name end
	_G.getPlayerActor = function() return env.player end
	_G.game = env.game
	_G.objects = env.objects
	_G.world = { BITMASK_WORLD = 3 }
	_G.cutscene = nil
	_G.priorityRenderer = env.renderer
	_G.actor = { EVENTS = { DIED = 'died' }, RELATIONSHIP_BITVALUES = { PLAYER = 1, NPC_ENEMY = 2 } }
	env.game.EVENTS = { RESET_STARTED = 1, RESET_FINISHED = 2, MAP_LOADED = 3, FINISHED_LOAD = 4 }
	exploder.get():restore()
	controller.exploder, controller.exploderRetry = nil, 0
	controller.spitter = nil
	controller.currentWorldObj = {}
	controller.zombies = {}
	controller.horde, controller.aiTracker = nil, nil
	controller.gameTime = 0
	controller.activeExplosionDepth = nil
	controller.deathEffects = death_effects.new(config.fx.explosions, function() return 0 end)
	controller.director = { wave = 2, score = 0, totalKills = {},
		notifyKilled = function(_, category, score)
			env.kills[#env.kills + 1] = { category = category, score = score }
		end }
	controller.drops = { rollZombieDrop = function() env.drops = env.drops + 1 return nil end }
	env.onDied = function(npc) controller:handleEvent('died', npc) end
	function env.add(x, y, category, health)
		local z = env.zombie(x, y, category, health)
		z.wave = 2
		controller.zombies[#controller.zombies + 1] = z
		return z
	end
	function env.step(seconds)
		for _ = 1, math.max(1, math.floor(seconds / DT + 0.5)) do
			env.time = env.time + DT
			controller.gameTime = env.time
			env.processDeaths()
			controller:pruneZombies()
			controller:updateExploders(DT)
			controller:updateDeathEffects()
		end
	end
	function env.heard(name)
		local n = 0
		for _, s in ipairs(env.sounds) do if s == name then n = n + 1 end end
		return n
	end
	return env
end

T.test('contrôleur : abattu, il compte une fois, avec score et butin', function()
	local env = wired()
	local z = env.add(300, 0)
	env.step(0.1)
	z.actor:die(env.player)
	env.step(0.5)
	T.assertEqual(#env.kills, 1)
	T.assertEqual(env.kills[1].score, config.zombies.exploder.score)
	T.assertEqual(env.drops, 1)
	T.assertEqual(#env.blasts, 1)
	T.assertEqual(env.heard('ds_exploder_burst'), 1)
	T.assertEqual(env.heard('ds_external_death_exploder'), 0, 'couvert par l explosion')
	T.assertEqual(#controller.zombies, 0)
end)

T.test('contrôleur : touché de loin, il prépare 2 s avec son propre son, puis compte une fois', function()
	local env = wired()
	local z = env.add(300, 0)
	env.step(0.1)
	z.actor:takeDamage(500, TYPES.BULLET, env.player, {})
	env.step(0.1)
	T.assertEqual(env.heard('ds_exploder_shot'), 1)
	T.assertEqual(env.heard('ds_exploder_fuse'), 0, 'pas le son long')
	T.assertEqual(#env.kills, 0)
	env.step(config.exploder.shotFuse + 0.3)
	T.assertEqual(#env.kills, 1)
	T.assertEqual(env.kills[1].score, config.zombies.exploder.score)
	T.assertEqual(env.drops, 1)
	T.assertEqual(#env.blasts, 1)
end)

T.test('contrôleur : parti tout seul, il compte pour la vague mais sans score ni butin', function()
	local env = wired()
	local z = env.add(60, 0)
	env.step(DT)
	T.assertEqual(env.heard('ds_exploder_fuse'), 1)
	T.assertTrue(controller:isZombieBusy(z), 'ni redirigé ni en train de frapper')
	env.step(config.exploder.fuseTime + 0.3)
	T.assertEqual(#env.kills, 1)
	T.assertEqual(env.kills[1].score, 0)
	T.assertEqual(env.drops, 0)
	T.assertTrue(env.player.health < 100 and env.player.health >= 35)
	T.assertEqual(#controller.zombies, 0)
end)

T.test('contrôleur : mort vue par prune seulement (DIED manquant), même résultat', function()
	local env = wired()
	env.onDied = nil
	local z = env.add(300, 0)
	env.step(0.1)
	z.actor:die(env.player)
	env.step(0.5)
	T.assertEqual(#env.kills, 1)
	T.assertEqual(#env.blasts, 1)
	T.assertEqual(#controller.zombies, 0)
	controller:handleEvent('died', z.actor)
	T.assertEqual(#env.kills, 1, 'un DIED tardif ne recompte pas')
end)

T.test('contrôleur : coup de mêlée pendant la mèche, désamorcé avec score et butin', function()
	local env = wired()
	local told = 0
	hud.message = function() told = told + 1 end
	controller.introShown = {}
	local z = env.add(30, 0)
	env.step(0.3)
	z.actor:onHitMelee(env.player, 500, 3)
	env.step(2)
	T.assertEqual(#env.blasts, 0)
	T.assertEqual(#env.kills, 1)
	T.assertEqual(env.kills[1].score, config.zombies.exploder.score)
	T.assertEqual(env.drops, 1)
	T.assertEqual(env.heard('ds_empty_click'), 1)
	T.assertEqual(env.heard('ds_external_death_exploder'), 1)
	T.assertEqual(told, 1)
	T.assertEqual(#controller.zombies, 0)
end)

T.test('contrôleur : chaîne d explosifs et de classiques, chaque mort comptée une fois', function()
	local env = wired()
	for i = 0, 2 do env.add(400 + i * 60, 0) end
	for i = 0, 2 do env.add(400 + i * 60, 40, 'normal', 70) end
	controller.zombies[1].actor:die(env.player)
	env.step(2)
	T.assertEqual(#env.blasts, 3)
	T.assertEqual(#env.kills, 6)
	T.assertEqual(#controller.zombies, 0)
end)

T.test('contrôleur : une chaîne de tanks reste bornée malgré la mort différée', function()
	local env = wired()
	for i = 0, 5 do env.add(400 + i * 90, 0, 'tank', 5) end
	controller.zombies[1].actor:die(env.player)
	env.step(2)
	T.assertEqual(#env.blasts, 2, 'maxChainDepth = 1')
	T.assertEqual(#env.kills, 3)
end)

T.test('contrôleur : la mort du joueur et la fin de partie éteignent les mèches', function()
	local env = wired()
	hud.restoreOverlay = function() end
	hud.gameOver = function() end
	audio_director.setTankLayer = function() end
	env.add(60, 0)
	env.step(0.3)
	controller.playerDead = false
	controller.director.gameOver = function() end
	controller:onPlayerDeath()
	T.assertEqual(next(controller.exploder:getState().entries), nil)
	controller.director = nil
	controller:teardownMode()
	T.assertEqual(controller.exploder, nil)
	T.assertEqual(next(env.renderer.objects), nil)
end)

os.exit(T.run() and 0 or 1)
