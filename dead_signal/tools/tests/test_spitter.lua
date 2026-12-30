-- Cracheur : préparation, esquive, murs, dégâts, annulations et rendu.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
-- valeurs de base : le facteur de dégâts des zombies est testé à part (test_zombie_damage.lua)
require('scripts/config').zombieDamageFactor = 1
local spitter = require('scripts/spitter')

local DT = 1 / 60

--- Faux moteur reproduisant les contrats relevés dans les dumps.
local function harness(options)
	options = options or {}
	local env = { walls = {}, rays = {}, logs = {}, events = {}, circles = {}, damage = {},
		zombies = {}, damageMult = options.damageMult, cutscene = nil }

	-- Mur vertical x = wall.x entre y1 et y2 ; résultat PARTAGÉ comme hitData.
	local hit = {}
	function hit:reset() self.fixture, self.x, self.y = nil, nil, nil end
	local player = { x = 200, y = 0, health = 100, maxHealth = options.maxHealth or 100 }
	function player:getCenter() return self.x, self.y end
	function player:isDead() return self.health <= 0 end
	function player:getMaxHealth() return self.maxHealth end
	function player:getState()
		return { getPreventFireAOE = function() return env.inVent == true end }
	end
	function player:runGenericRaycastNoObject(x1, y1, x2, y2, height, angle, mask)
		if env.rayError then error('raycast casse') end
		env.rays[#env.rays + 1] = { height = height, angle = angle, mask = mask }
		hit.fixture, hit.x, hit.y = nil, x2, y2
		local best = math.huge
		for _, wall in ipairs(env.walls) do
			if x1 ~= x2 then
				local t = (wall.x - x1) / (x2 - x1)
				local y = y1 + (y2 - y1) * t
				if t >= 0 and t <= 1 and t < best and y >= wall.y1 and y <= wall.y2 then
					best = t
					hit.fixture, hit.x, hit.y = {}, wall.x, y
				end
			end
		end
		return hit
	end
	function player:calculateImpactAngle(object) self.impactFrom = { object:getPos() } end
	function player:takeDamage(damage, damageType, attacker, inflictor, regen)
		env.damage[#env.damage + 1] = { damage = damage, type = damageType,
			attacker = attacker, inflictor = inflictor, regen = regen }
		self.health = math.max(0, self.health - damage)
		-- playerActor:_die appelle l'inflicteur sans garde.
		if self.health == 0 and inflictor then inflictor:onKilledActor(self) end
	end
	env.player = player

	-- Même contrat que engine/priority_renderer.lua : [0] = nombre, borne figée.
	local renderer = { renderOrder = { [0] = 0 }, priorities = {} }
	function renderer:add(object, priority)
		self.renderOrder[0] = self.renderOrder[0] + 1
		self.renderOrder[self.renderOrder[0]] = { object = object }
		self.priorities[object] = priority
	end
	function renderer:remove(object)
		for i = 1, self.renderOrder[0] do
			if self.renderOrder[i].object == object then
				table.remove(self.renderOrder, i)
				self.renderOrder[0] = self.renderOrder[0] - 1
				return
			end
		end
	end
	function renderer:draw()
		for i = 1, self.renderOrder[0] do
			local object = self.renderOrder[i].object
			object.draw(object)
		end
	end
	env.renderer = renderer

	local g = { blend = 'screen', alphaMode = 'premultiplied', shader = 'shader du jeu' }
	function g.setColor(r, green, b, a) g.color = { r, green, b, a } end
	function g.getBlendMode() return g.blend, g.alphaMode end
	function g.setBlendMode(mode, alphaMode) g.blend, g.alphaMode = mode, alphaMode end
	function g.getShader() return g.shader end
	function g.setShader(shader) g.shader = shader end
	function g.circle(mode, x, y, radius)
		if env.failDraw then error('circle casse') end
		env.circles[#env.circles + 1] = { x = x, y = y, radius = radius,
			color = g.color, blend = g.blend, shader = g.shader }
	end
	function g.rectangle()
		if env.failDraw then error('rectangle casse') end
	end
	env.graphics = g

	local function recorder(name)
		return function(...) env.events[#env.events + 1] = { name = name, args = { ... } } end
	end
	env.api = spitter.new(options.cfg, {
		log = function(msg) env.logs[#env.logs + 1] = msg end,
		love = { graphics = g },
		priorityRenderer = not options.noRenderer and renderer or {},
		world = { BITMASK_WORLD = 257, BITMASK_SOLID = 263 },
		actor = { DAMAGE_TYPE = { BULLET = 1, EXPLOSION = 2, MELEE = 3, LETHAL = 4, WINDOW = 5, FIRE = 6 } },
		game = { difficulty = options.difficulty or { damageMult = 1, realPlayerDamage = 1 } },
		cutscene = { state = { getCutscene = function() return env.cutscene end } },
		onSpit = recorder('spit'), onTear = recorder('tear'), onHit = recorder('hit'), onSplash = recorder('splash'),
	})

	--- Goon dont _update réécrit canUsePath depuis pathUseDelay (goon.lua dump 6563).
	function env.spawn(x, y, extra)
		local npc = { x = x, y = y, pathUseDelay = 0, canUsePath = true, dead = false }
		function npc:getCenter() return self.x, self.y end
		function npc:isDead() return self.dead end
		function npc:isUnconscious() return self.unconscious == true end
		function npc:getState() return self.state end
		function npc:getVirtualHeight() return 40 end
		function npc:setPathUseDelay(delay)
			self.pathUseDelay = delay
			self.canUsePath = delay <= 0
		end
		function npc:setTargetViewAngleOverride(angle) self.view = angle end
		function npc:engineUpdate(dt) self:setPathUseDelay(math.max(self.pathUseDelay - dt, 0)) end
		local z = { actor = npc, category = 'spitter' }
		for k, v in pairs(extra or {}) do z[k] = v end
		env.zombies[#env.zombies + 1] = z
		return npc, z
	end

	function env.step(dt)
		dt = dt or DT
		for _, z in ipairs(env.zombies) do
			if dt > 0 and not z.actor.dead then z.actor:engineUpdate(dt) end
		end
		env.api:update(dt, { zombies = env.zombies, player = player, world = {},
			damageMult = env.damageMult })
		env.circles = {}
		renderer:draw()
	end
	function env.run(seconds, dt)
		for _ = 1, math.floor(seconds / (dt or DT) + 0.5) do env.step(dt) end
	end
	--- Avance jusqu'à ce que cond() soit vrai ; retourne la durée ou échoue.
	function env.waitFor(cond, limit, label)
		local elapsed = 0
		while not cond() do
			if elapsed > (limit or 5) then T.fail('jamais atteint : ' .. label) end
			env.step()
			elapsed = elapsed + DT
		end
		return elapsed
	end
	function env.count(name)
		local n, last = 0, nil
		for _, e in ipairs(env.events) do
			if e.name == name then n, last = n + 1, e.args end
		end
		return n, last
	end
	function env.waitWindup(npc)
		return env.waitFor(function() return env.api:isBusy(npc) end, 5, 'préparation')
	end
	if not options.noApply then env.api:apply() end
	return env
end

-- ---------------------------------------------------------------------------
-- Fonctions pures
-- ---------------------------------------------------------------------------

T.test('dégâts : 10 % de la santé max, multiplicateurs, minimum 1', function()
	T.assertEqual(spitter.damageFor(100, 0.10, 1, 1), 10)
	T.assertEqual(spitter.damageFor(100, 0.10, 1.5, 0.67), 10)
	T.assertEqual(spitter.damageFor(150, 0.10, 2, nil), 30)
	T.assertEqual(spitter.damageFor(5, 0.10, 1, 1), 1)
	T.assertEqual(spitter.damageFor(100, 0.10, 0, 1), 0)
	T.assertEqual(spitter.damageFor(100, 0.10, 0 / 0, 1), 0)
end)

T.test('segment : contact au passage, rien derrière un mur', function()
	T.assertTrue(spitter.segmentHit(0, 0, 100, 0, 50, 10, 16) ~= nil)
	T.assertTrue(spitter.segmentHit(0, 0, 100, 0, 50, 17, 16) == nil)
	T.assertTrue(spitter.segmentHit(0, 0, 100, 0, 110, 0, 16) ~= nil)
	T.assertTrue(spitter.segmentHit(0, 0, 100, 0, 110, 0, 16, true) == nil)
	T.assertTrue(spitter.segmentHit(5, 5, 5, 5, 5, 5, 16) ~= nil, 'segment nul')
end)

-- ---------------------------------------------------------------------------
-- Séquence de tir
-- ---------------------------------------------------------------------------

T.test('séquence : arrêt 1,6 s pour le bras, tir, reprise de la course, joueur touché', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	env.waitWindup(npc)
	T.assertEqual(env.count('spit'), 0)
	local frames = 0
	while env.api:isBusy(npc) do
		npc:engineUpdate(DT)
		T.assertFalse(npc.canUsePath, 'le moteur ne doit pas relancer le chemin')
		T.assertNear(npc.view, 0, 1e-6)
		env.step()
		frames = frames + 1
	end
	T.assertNear(frames * DT, spitter.DEFAULTS.armWindup, 2.5 * DT)
	T.assertEqual(env.count('spit'), 1)
	T.assertTrue(npc.canUsePath, 'la course reprend dès le tir')
	T.assertEqual(npc.pathUseDelay, 0)
	-- 200 px, moins la bouche et le corps du joueur, à 210 px/s.
	local flight = env.waitFor(function() return env.count('hit') == 1 end, 2, 'impact')
	T.assertNear(flight, (200 - 13 - 16) / 210, 0.06)
	T.assertEqual(#env.damage, 1)
	T.assertEqual(env.player.health, 90)
	T.assertEqual(#env.api:getState().projectiles, 0)
	local _, args = env.count('splash')
	T.assertEqual(args[3], 'player')
end)

T.test('takeDamage : type FIRE, attaquant, inflicteur nil, angle depuis le tir', function()
	local env = harness({ damageMult = 1.5, difficulty = { damageMult = 1, realPlayerDamage = 0.5 },
		maxHealth = 200 })
	local npc = env.spawn(0, 0)
	env.waitFor(function() return #env.damage == 1 end, 5, 'dégâts')
	local d = env.damage[1]
	T.assertEqual(d.damage, 15)
	T.assertEqual(d.type, 6)
	T.assertEqual(d.attacker, npc)
	T.assertEqual(d.inflictor, nil)
	T.assertEqual(d.regen, nil)
	T.assertEqual(env.player.impactFrom[1], 0)
	local _, args = env.count('hit')
	T.assertEqual(args[4], 15)
end)

T.test('coup mortel : un seul, puis plus aucun tir', function()
	local env = harness()
	env.player.health = 5
	env.spawn(0, 0)
	env.spawn(0, 40)
	env.spawn(0, -40)
	env.run(8)
	T.assertEqual(#env.damage, 1)
	T.assertTrue(env.player:isDead())
	T.assertTrue(env.count('spit') <= 3)
end)

T.test('esquive : la visée se fige, un pas de côté suffit', function()
	local env = harness()
	env.spawn(0, 0)
	env.waitFor(function() return env.count('spit') == 1 end, 5, 'tir')
	env.player.y = 40
	env.run(2)
	T.assertEqual(#env.damage, 0)
	local _, args = env.count('splash')
	T.assertEqual(args[3], 'range')
end)

--- Un joueur qui bouge dès que la visée est figée n'est pas suivi.
T.test('visée : suit le joueur puis se fige 0,35 s avant le jet du bras', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	env.waitWindup(npc)
	env.player.x, env.player.y = 0, 200
	env.run(1.2)
	T.assertNear(npc.view, 90, 1e-6)
	env.run(0.08)
	env.player.x, env.player.y = -200, 0
	env.waitFor(function() return env.count('spit') == 1 end, 1, 'tir')
	local shot = env.api:getState().projectiles[1]
	T.assertNear(shot.dirX, 0, 1e-6)
	T.assertNear(shot.dirY, 1, 1e-6)
end)

T.test('cadence : environ 2,6 s, décalée d\'un zombie à l\'autre', function()
	local env = harness()
	env.player.health = 1e6
	local shots, starts, busy = {}, {}, {}
	for i = 1, 5 do env.spawn(0, i * 10) end
	for _ = 1, 60 * 20 do
		env.step()
		for i, z in ipairs(env.zombies) do
			local now = env.api:isBusy(z.actor)
			local t = env.api:getState().time
			if now and not busy[i] then starts[#starts + 1] = t end
			if busy[i] and not now then
				shots[i] = shots[i] or {}
				table.insert(shots[i], t)
			end
			busy[i] = now
		end
	end
	for i = 1, 5 do
		T.assertTrue(#shots[i] >= 4, 'zombie ' .. i .. ' tire plusieurs fois')
		for k = 2, #shots[i] do
			local period = shots[i][k] - shots[i][k - 1]
			-- jamais plus vite qu'avant (0,6 s de préparation), bras ou grappe
			T.assertTrue(period >= 2.6 + 0.6 - 0.05 and period <= 2.6 + 0.7 + 1.6 + 1.3,
				'période ' .. period)
		end
	end
	for k = 2, #starts do
		T.assertTrue(starts[k] - starts[k - 1] >= 0.25 - 1e-6, 'départs trop proches')
	end
end)

-- ---------------------------------------------------------------------------
-- Conditions de tir
-- ---------------------------------------------------------------------------

T.test('portée : ni au contact ni trop loin, autres catégories ignorées', function()
	local env = harness()
	local near = env.spawn(170, 0)
	local far = env.spawn(-130, 0)
	local normal = env.spawn(0, 0, { category = 'normal' })
	env.run(4)
	T.assertEqual(env.count('spit'), 0)
	for _, npc in ipairs({ near, far, normal }) do
		T.assertFalse(env.api:isBusy(npc))
		T.assertEqual(npc.view, nil)
	end
end)

T.test('mur : pas de tir sans ligne de vue, raycast sur murs et objets', function()
	local env = harness()
	env.walls[1] = { x = 100, y1 = -500, y2 = 500 }
	local npc = env.spawn(0, 0)
	env.run(4)
	T.assertEqual(env.count('spit'), 0)
	T.assertTrue(#env.rays < 4 / 0.2 + 2, 'raycasts limités : ' .. #env.rays)
	T.assertEqual(env.rays[1].mask, 257)
	T.assertEqual(env.rays[1].height, 40)
	T.assertEqual(env.rays[1].angle, 0)
	env.walls = {}
	env.waitWindup(npc)
end)

T.test('mur : le projectile s\'y écrase, même à très bas FPS', function()
	for _, dt in ipairs({ DT, 0.4 }) do
		local env = harness()
		env.spawn(0, 0)
		env.waitFor(function() return env.count('spit') == 1 end, 5, 'tir')
		env.walls[1] = { x = 120, y1 = -500, y2 = 500 }
		env.run(2, dt)
		T.assertEqual(#env.damage, 0)
		local n, args = env.count('splash')
		T.assertEqual(n, 1)
		T.assertEqual(args[3], 'wall')
		T.assertNear(args[1], 120, 1e-6)
	end
end)

T.test('bas FPS : le projectile ne traverse pas le joueur', function()
	local env = harness()
	env.spawn(0, 0)
	env.run(8, 0.35)
	T.assertTrue(#env.damage >= 1)
end)

T.test('raycast en erreur : aucun tir, aucune exception, un seul message', function()
	local env = harness()
	env.rayError = true
	env.spawn(0, 0)
	env.run(3)
	T.assertEqual(env.count('spit'), 0)
	T.assertEqual(#env.logs, 1)
end)

T.test('dormant : jamais de tir, puis tir une fois éveillé', function()
	local env = harness()
	local npc, entry = env.spawn(0, 0, { dormant = true })
	env.run(5)
	T.assertEqual(env.count('spit'), 0)
	T.assertEqual(npc.view, nil)
	entry.dormant = nil
	env.waitWindup(npc)
end)

T.test('mort, inconscience ou retrait pendant la préparation : tir annulé', function()
	local cases = {
		dead = function(npc) npc.dead = true end,
		unconscious = function(npc) npc.unconscious = true end,
		dormant = function(_, env) env.zombies[1].dormant = true end,
		removed = function(_, env) env.zombies = {} end,
	}
	for name, change in pairs(cases) do
		local env = harness()
		local npc = env.spawn(0, 0)
		env.waitWindup(npc)
		env.run(0.3)
		change(npc, env)
		env.step()
		T.assertFalse(env.api:isBusy(npc), name)
		if name == 'removed' then T.assertTrue(npc.canUsePath, 'course rendue') end
		env.run(3)
		T.assertEqual(env.count('spit'), 0, name)
	end
end)

T.test('conduit et cinématique : ni tir ni dégâts', function()
	for _, block in ipairs({ 'inVent', 'cutscene' }) do
		local env = harness()
		env.spawn(0, 0)
		env.waitFor(function() return env.count('spit') == 1 end, 5, 'tir')
		env[block] = true
		env.run(5)
		T.assertEqual(#env.damage, 0, block)
		T.assertEqual(env.count('spit'), 1, block)
	end
end)

T.test('porte : un délai de chemin du moteur n\'est pas écrasé', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	npc.engineUpdate = function(self) self:setPathUseDelay(1.5) end
	env.run(4)
	T.assertEqual(env.count('spit'), 0)
	T.assertEqual(npc.pathUseDelay, 1.5)
end)

T.test('plafond : tirs en vol et en préparation bornés', function()
	local env = harness({ cfg = { maxProjectiles = 3, minGap = 0, cooldownSpread = 0, speed = 20 } })
	for i = 1, 10 do env.spawn(0, i * 5) end
	local most = 0
	for _ = 1, 60 * 10 do
		env.step()
		local n = #env.api:getState().projectiles
		for _, z in ipairs(env.zombies) do
			if env.api:isBusy(z.actor) then n = n + 1 end
		end
		most = math.max(most, n)
	end
	T.assertEqual(most, 3)
end)

T.test('pause : dt = 0 fige préparation, projectile et éclaboussure', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	env.waitWindup(npc)
	local entry = env.api:getState().spitters[npc]
	local windup = entry.windup
	for _ = 1, 200 do env.step(0) end
	T.assertEqual(entry.windup, windup)
	env.waitFor(function() return #env.api:getState().projectiles == 1 end, 2, 'tir')
	local shot = env.api:getState().projectiles[1]
	local x, time = shot.x, env.api:getState().time
	for _ = 1, 200 do env.step(0) end
	T.assertEqual(shot.x, x)
	T.assertEqual(env.api:getState().time, time)
	env.waitFor(function() return #env.api:getState().splashes == 1 end, 3, 'impact')
	local age = env.api:getState().splashes[1].age
	for _ = 1, 200 do env.step(0) end
	T.assertEqual(env.api:getState().splashes[1].age, age)
	env.run(2.6) -- le bras reste au sol restTime avant de disparaître
	T.assertEqual(#env.api:getState().splashes, 0)
	-- Cracheur prêt : la pause ne doit pas non plus lancer une préparation.
	env.player.x = 2000
	env.run(5)
	env.player.x = 200
	env.step(0)
	T.assertFalse(env.api:isBusy(npc))
	env.step()
	T.assertTrue(env.api:isBusy(npc))
end)

-- ---------------------------------------------------------------------------
-- Rendu et cycle de vie
-- ---------------------------------------------------------------------------

T.test('rendu : annonce qui mène à la main, puis projectile en coordonnées monde', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	T.assertEqual(#env.circles, 0)
	env.waitWindup(npc)
	env.run(1.3) -- visée figée : l'éclat à 13 px devant lui
	T.assertNear(env.circles[#env.circles].x, 13, 1e-6)
	env.waitFor(function() return #env.api:getState().projectiles == 1 end, 1, 'tir')
	local shot = env.api:getState().projectiles[1]
	T.assertTrue(shot.x >= 13, 'le tir part de la bouche, pas du centre')
	local found = false
	for _, c in ipairs(env.circles) do found = found or math.abs(c.x - shot.x) < 1e-6 end
	T.assertTrue(found, 'halo du projectile')
end)

T.test('rendu : priorité 999999.57, couleur, shader et mélange restaurés', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	T.assertEqual(env.renderer.priorities[env.api:getState().object], 999999.57)
	env.waitWindup(npc)
	env.run(0.6) -- il s'arrache le bras : le sang gicle
	T.assertTrue(#env.circles > 0)
	T.assertEqual(env.circles[1].shader, nil, 'dessin sans le shader du jeu')
	T.assertEqual(env.graphics.shader, 'shader du jeu')
	T.assertEqual(env.graphics.blend, 'screen')
	T.assertEqual(env.graphics.alphaMode, 'premultiplied')
	T.assertTableEqual(env.graphics.color, { 255, 255, 255, 255 })
end)

T.test('erreur de dessin : état restauré, retrait hors rendu, crachats coupés', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	env.renderer:add({ draw = function() env.afterDrawn = true end }, 950000)
	env.waitWindup(npc)
	env.failDraw, env.afterDrawn = true, false
	env.waitFor(function() return env.api:getState().failed end, 1, 'dessin en erreur')
	T.assertTrue(env.afterDrawn, 'les objets suivants sont dessinés')
	T.assertEqual(env.renderer.renderOrder[0], 3, 'aucun retrait pendant le rendu')
	T.assertEqual(env.graphics.shader, 'shader du jeu')
	T.assertEqual(env.graphics.blend, 'screen')
	T.assertFalse(env.api:isApplied())
	env.step()
	T.assertEqual(env.renderer.renderOrder[0], 1)
	T.assertFalse(env.api:isBusy(npc))
	T.assertTrue(npc.canUsePath)
	env.run(5)
	T.assertEqual(env.count('spit'), 0)
	T.assertFalse(env.api:apply(), 'pas de nouvel essai avant restore')
	T.assertEqual(#env.logs, 1)
	env.failDraw = false
	env.api:restore()
	T.assertTrue(env.api:apply())
	env.waitWindup(npc)
end)

T.test('sans rendu possible : apply échoue et personne ne tire', function()
	local env = harness({ noRenderer = true })
	T.assertFalse(env.api:isApplied())
	env.spawn(0, 0)
	env.run(5)
	T.assertEqual(env.count('spit'), 0)
end)

T.test('cycle de vie : apply et restore idempotents, reset garde le rendu', function()
	local env = harness()
	T.assertTrue(env.api:apply())
	T.assertEqual(env.renderer.renderOrder[0], 2) -- le sol et l'air
	local npc = env.spawn(0, 0)
	env.waitWindup(npc)
	env.api:reset()
	T.assertTrue(env.api:isApplied())
	T.assertFalse(env.api:isBusy(npc))
	T.assertTrue(npc.canUsePath, 'le zombie n\'est pas laissé figé')
	env.waitFor(function() return #env.api:getState().projectiles == 1 end, 5, 'tir')
	env.api:restore()
	env.api:restore()
	T.assertEqual(env.renderer.renderOrder[0], 0)
	T.assertEqual(#env.api:getState().projectiles, 0)
	T.assertFalse(env.api:isApplied())
	T.assertTrue(env.api:apply())
end)

T.test('joueur absent ou contexte vide : aucune erreur', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	env.waitWindup(npc)
	env.api:update(DT, { zombies = env.zombies })
	T.assertFalse(env.api:isBusy(npc))
	env.api:update(DT, nil)
	env.api:update(nil, {})
	env.api:update(DT, { player = env.player })
	T.assertFalse(env.api:isBusy(nil))
end)

T.test('callback en erreur : le tir continue', function()
	local env = harness()
	env.api:configure(nil, { onSpit = function() error('son casse') end })
	env.spawn(0, 0)
	env.waitFor(function() return #env.damage == 1 end, 5, 'dégâts')
	T.assertEqual(#env.logs, 1)
end)

T.test('singleton : même instance, réglages complétés', function()
	local first = spitter.get()
	T.assertEqual(spitter.get({ cooldown = 9 }, { onSpit = function() end }), first)
	T.assertEqual(spitter.DEFAULTS.cooldown, 2.6, 'les valeurs par défaut restent intactes')
end)

-- ---------------------------------------------------------------------------
-- Les deux lancers
-- ---------------------------------------------------------------------------

--- Attend le prochain départ et rend le projectile.
local function nextShot(env)
	local before = env.api:getState().totalSpits
	env.waitFor(function() return env.api:getState().totalSpits > before end, 12, 'tir')
	local shots = env.api:getState().projectiles
	return shots[#shots]
end

T.test('bras et grappe alternent ; manchot, puis le bras repousse', function()
	local env = harness()
	env.player.health = 1e6
	local npc = env.spawn(0, 0)
	T.assertEqual(nextShot(env).kind, 'arm')
	T.assertEqual(env.api:armState(npc), 'gone')
	env.run(3.3)
	T.assertEqual(env.api:armState(npc), 1, 'les champignons repoussent')
	T.assertEqual(nextShot(env).kind, 'bunch')
	env.run(2)
	T.assertEqual(env.api:armState(npc), nil, 'bras refait avant le lancer suivant')
	T.assertEqual(nextShot(env).kind, 'arm')
end)

T.test('bras : il le saisit, l\'arrache, le brandit ; chaque pose dure, le bruit tombe sur l\'arrachement', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	env.waitWindup(npc)
	local entry = env.api:getState().spitters[npc]
	local spent, at, torn = {}, 0, nil
	while env.api:isBusy(npc) do
		spent[entry.tell] = (spent[entry.tell] or 0) + DT
		if not torn and env.count('tear') == 1 then torn = at end
		env.step()
		at = at + DT
	end
	T.assertEqual(#spent, 3)
	for pose = 1, 3 do T.assertTrue(spent[pose] >= 0.4, 'pose ' .. pose .. ' : ' .. spent[pose]) end
	T.assertTrue(spent[3] >= spitter.DEFAULTS.armLock + 0.25, 'brandi avant que la visée se fige')
	T.assertNear(torn + spitter.DEFAULTS.tearLead, spent[1], 0.05, 'le craquement au changement de pose')
	T.assertEqual(entry.tell, nil)
	T.assertEqual(env.count('tear'), 1)
end)

T.test('bras : joueur caché avant l\'arrachement, il renonce et repart ; après, il lance', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	env.waitWindup(npc)
	env.run(0.2)
	env.walls[1] = { x = 100, y1 = -500, y2 = 500 }
	env.run(0.2)
	T.assertFalse(env.api:isBusy(npc))
	T.assertTrue(npc.canUsePath, 'la course reprend')
	T.assertEqual(env.api:armState(npc), nil, 'il a gardé son bras')
	env.run(2)
	T.assertEqual(env.count('spit') + env.count('tear'), 0)
	env.walls = {}
	env.waitWindup(npc)
	env.run(0.6)
	env.walls[1] = { x = 100, y1 = -500, y2 = 500 }
	env.waitFor(function() return env.count('spit') == 1 end, 2, 'tir')
	T.assertEqual(env.api:getState().projectiles[1].kind, 'arm')
end)

T.test('bras : une balle qui le lui prend ou une grenade éclair arrête le geste', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	env.waitWindup(npc)
	npc.__dsMaim = 'armR'
	env.run(0.5)
	T.assertFalse(env.api:isBusy(npc))
	npc.__dsMaim = nil
	env.waitWindup(npc)
	env.run(1)
	npc.state = { id = 'goon_flashbanged', time = 2 }
	env.step()
	T.assertFalse(env.api:isBusy(npc))
	T.assertTrue(npc.canUsePath, 'pas laissé figé')
	env.run(3)
	T.assertEqual(env.count('spit'), 0)
	npc.state = { id = 'goon_alert' }
	env.waitWindup(npc)
end)

T.test('un zombie amputé ne jette que des grappes', function()
	local env = harness()
	local npc = env.spawn(0, 0)
	npc.__dsMaim = 'armL'
	T.assertEqual(nextShot(env).kind, 'bunch')
	T.assertEqual(env.api:armState(npc), nil)
end)

--- Une grappe qui manque le joueur et s'étale contre un mur.
local function carpet(options)
	local env = harness(options)
	local npc = env.spawn(0, 0)
	npc.__dsMaim = 'armL'
	env.walls = { { x = 260, y1 = -100, y2 = 100 } }
	env.waitWindup(npc)
	env.run(0.75)
	env.player.y = 60
	env.waitFor(function() return #env.api:getState().splashes == 1 end, 3, 'impact')
	npc.dead = true
	return env, env.api:getState().carpets[1]
end

T.test('tapis de la grappe : toxique au même rayon, une seule blessure par lancer', function()
	local env, c = carpet()
	env.run(0.5)
	T.assertEqual(#env.damage, 0, 'à côté : rien')
	env.player.x, env.player.y = c.x - 10, c.y
	env.run(1)
	T.assertEqual(#env.damage, 1)
	T.assertEqual(env.damage[1].damage, 10)
	env.run(3)
	T.assertEqual(#env.api:getState().carpets, 0, 'il se fane')
end)

T.test('tapis : pas avant d\'être étalé ; carpetTime nul : aucun tapis', function()
	local env, c = carpet()
	env.player.x, env.player.y = c.x - 10, c.y
	env.step()
	T.assertEqual(#env.damage, 0)
	env = carpet({ cfg = { carpetTime = 0 } })
	T.assertEqual(#env.api:getState().carpets, 0)
end)

T.test('le bras ne laisse pas de zone', function()
	local env = harness()
	env.spawn(0, 0)
	env.walls = { { x = 260, y1 = -100, y2 = 100 } }
	env.waitFor(function() return #env.api:getState().projectiles == 1 end, 3, 'tir')
	env.player.y = 60
	env.waitFor(function() return #env.api:getState().splashes == 1 end, 3, 'impact')
	T.assertEqual(#env.api:getState().carpets, 0)
end)

os.exit(T.run() and 0 or 1)
