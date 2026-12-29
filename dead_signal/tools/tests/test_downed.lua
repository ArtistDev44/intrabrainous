-- DEAD SIGNAL — résistance, zombies à terre et faux morts.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local config = require('scripts/config')
local zombie_anim = require('scripts/zombie_anim')
local downed = require('scripts/downed')
local fake_dead = require('scripts/fake_dead')
local crawl_hitbox = require('scripts/crawl_hitbox')
local data = require('scripts/zombie_painter_data')

_G.actor = { DAMAGE_TYPE = { BULLET = 1, MELEE = 2, EXPLOSION = 3, LETHAL = 4, FIRE = 5 } }

local VARIANT = 'ds_zombie_normal'
local quads = {}
for _, def in ipairs(data.POSES) do
	local w, h = def[2]:match('(%d+)x(%d+)')
	for i = 1, def[3] do
		local name = def[1] .. '_' .. i
		quads[VARIANT .. '_' .. name] = { quad = name, texture = 'planche', w = tonumber(w), h = tonumber(h) }
	end
end

for group, n in pairs({ death_1 = 15, death_3 = 8 }) do
	for i = 1, n do
		local name = group .. '_' .. i
		quads[VARIANT .. '_' .. name] = { quad = name, texture = 'planche', w = 24, h = 50 }
	end
end

local px, py, clear = 1000, 0, true
zombie_anim.clearLine = function() return clear end

local function zombie(category, x)
	local drawnAt = {}
	local npc = { animVar = VARIANT, avatar = {}, health = 70, maxHealth = 70, x = x or 0, y = 0,
		viewAngle = 90, updates = {}, deaths = 0 }
	function npc.avatar:advanceAnimations(ax, ay, rot, anims)
		for _, a in ipairs(anims) do drawnAt[#drawnAt + 1] = { frame = a.curFrame, x = ax } end
	end
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	function npc:die() if not self.dead then self.dead, self.deaths = true, self.deaths + 1 end end
	function npc:knockUnconscious() self.unconscious = true end
	-- comme actor.takeDamage : health retiré, die() à zéro ; la mêlée fatale assomme (goon.takeDamage)
	function npc:takeDamage(amount, kind)
		if self.health <= 0 then return end
		if kind == actor.DAMAGE_TYPE.MELEE and self.health - amount <= 0 then return self:knockUnconscious() end
		self.health = math.max(0, self.health - amount)
		if self.health <= 0 then self:die() end
	end
	function npc:update() self.updates[#self.updates + 1] = self.unconscious == true end
	function npc:goToTripped() self.tripped = true return true end
	function npc:onHearSound() self.heard = true end
	local function draw(name)
		for i = #drawnAt, 1, -1 do drawnAt[i] = nil end
		npc.avatar:advanceAnimations(0, 0, 0, { { images = { baseSpriteName = name or 'unarmed_walk' },
			curFrame = 'jeu', origOffX = 1, origOffY = 1 } })
		return drawnAt[1]
	end
	return { actor = npc, category = category or 'normal' }, npc, draw
end

local function world(...)
	downed.reset()
	fake_dead.reset()
	zombie_anim.reset({ quads = quads })
	px, py, clear = 1000, 0, true
	downed.random = function() return 0.5 end
	local owner = { zombies = { ... }, woken = {}, mode = 'quarantine', features = { zombie = true }, currentWorldObj = {} }
	function owner:findZombieEntry(npc) for _, z in ipairs(self.zombies) do if z.actor == npc then return z end end end
	function owner:getPlayerPos() return px, py end
	function owner:wakeZombie(z) self.woken[#self.woken + 1] = z end
	downed.update(owner, 0.01)
	return owner
end

local function run(owner, seconds)
	local left = seconds
	while left > 1e-9 do
		downed.update(owner, math.min(0.05, left))
		left = left - 0.05
	end
end

local BULLET = actor.DAMAGE_TYPE.BULLET

T.test('première balle : sonné et vivant, même mortelle ; seconde : à terre ; troisième : mort, une fois', function()
	local z, npc = zombie()
	local owner = world(z)
	npc:takeDamage(80, BULLET)
	T.assertFalse(npc.dead)
	T.assertEqual(npc.health, 1)
	T.assertFalse(downed.isDown(npc))
	npc:takeDamage(30, BULLET)
	T.assertTrue(downed.isDown(npc), 'effondré')
	T.assertFalse(npc.dead)
	T.assertFalse(npc.unconscious, 'ni assommé ni compté mort')
	npc:takeDamage(30, BULLET) -- même décharge
	T.assertFalse(npc.dead)
	run(owner, 0.3)
	npc:takeDamage(10, BULLET)
	T.assertTrue(npc.dead)
	T.assertEqual(npc.deaths, 1)
	T.assertFalse(downed.isDown(npc))
end)

T.test('une balle énorme couche d\'un coup ; explosion, feu et lame tuent debout comme avant', function()
	local a, heavy = zombie()
	local b, blast = zombie()
	local c, blade = zombie()
	local d, fire = zombie()
	world(a, b, c, d)
	heavy:takeDamage(200, BULLET)
	T.assertTrue(downed.isDown(heavy))
	blast:takeDamage(200, actor.DAMAGE_TYPE.EXPLOSION)
	blade:takeDamage(200, actor.DAMAGE_TYPE.LETHAL)
	fire:takeDamage(200, actor.DAMAGE_TYPE.FIRE)
	T.assertTrue(blast.dead and blade.dead and fire.dead)
end)

T.test('coups de crosse : jamais assommé debout ; à terre, le premier blesse, le second tue', function()
	local z, npc = zombie()
	local owner = world(z)
	npc:takeDamage(100, actor.DAMAGE_TYPE.MELEE)
	npc:takeDamage(10, actor.DAMAGE_TYPE.MELEE)
	T.assertFalse(npc.unconscious)
	T.assertTrue(downed.isDown(npc))
	run(owner, 0.3)
	npc:takeDamage(10, actor.DAMAGE_TYPE.MELEE)
	T.assertTrue(downed.isDown(npc))
	run(owner, 0.3)
	npc:takeDamage(10, actor.DAMAGE_TYPE.MELEE)
	T.assertTrue(npc.dead)
	T.assertFalse(npc.unconscious)
end)

T.test('tank, spéciaux, boss, rampant, tourelle : comme avant', function()
	local a, tank = zombie('tank')
	local b, boss = zombie()
	local c, crawler = zombie()
	local d, turret = zombie()
	boss.__dsBoss, crawler.__dsMaim, turret.__dsTurretShot = true, 'crawl', true
	world(a, b, c, d)
	for _, npc in ipairs({ tank, boss, crawler, turret }) do
		npc:takeDamage(100, BULLET)
		T.assertTrue(npc.dead)
	end
end)

T.test('à terre : sans IA, sans trébucher, couché et vivant à l\'image, puis il se relève', function()
	local z, npc, draw = zombie()
	local owner = world(z)
	T.assertEqual(draw().frame, 'jeu')
	T.assertTrue(downed.drop(npc))
	npc:update(0.02)
	T.assertEqual(npc.updates[1], true, 'branche courte du jeu')
	T.assertFalse(npc.unconscious)
	T.assertFalse(npc:goToTripped())
	T.assertTrue(draw().frame:find('death_[13]_') == 1, 'la chute de mort')
	T.assertTrue(draw('unarmed_legs_walk').x > 10000, 'jambes debout hors champ')
	run(owner, 0.8)
	T.assertTrue(draw().frame:find('pose_down_') == 1, 'vivant : il se débat')
	-- delayMin 5, delayMax 8 : 6,5 s ici
	run(owner, 5.5)
	T.assertTrue(downed.isDown(npc))
	run(owner, 0.4)
	T.assertTrue(draw().frame:find('death_') == 1, 'il se relève par la chute, à l\'envers')
	run(owner, 0.8)
	T.assertFalse(downed.isDown(npc))
	T.assertEqual(draw().frame, 'jeu')
	T.assertEqual(npc.health, 70)
	T.assertEqual(#owner.woken, 1)
	npc:update(0.02)
	T.assertEqual(npc.updates[#npc.updates], false)
end)

T.test('durée imposée (QTE) ; refus : mort, boss, explosif, planche non peinte', function()
	local z, npc = zombie()
	local e, exploder = zombie('exploder')
	local owner = world(z, e)
	T.assertTrue(downed.drop(npc, 2))
	run(owner, 2.9)
	T.assertFalse(downed.isDown(npc))
	T.assertFalse(downed.drop(exploder))
	local _, dead = zombie()
	dead.dead = true
	T.assertFalse(downed.drop(dead))
	local _, plain = zombie()
	plain.animVar = 'inconnu'
	T.assertFalse(downed.drop(plain))
end)

T.test('le corps achevé reste couché ; la fin de partie rend le dessin et les coups', function()
	local z, npc, draw = zombie()
	local owner = world(z)
	downed.drop(npc)
	run(owner, 0.3)
	npc:takeDamage(10, BULLET)
	run(owner, 0.6)
	T.assertTrue(draw().frame:find('death_[13]_%d+$') == 1, 'mort : la fin de la chute')
	downed.reset()
	T.assertEqual(draw().frame, 'jeu')
	T.assertEqual(npc.__dsDown, nil)
end)

T.test('achevé à terre : un sursaut de 0,4 s puis le cadavre, sans invite ni retour', function()
	for _, case in ipairs({ { kind = BULLET }, { kind = actor.DAMAGE_TYPE.MELEE },
		{ kind = actor.DAMAGE_TYPE.LETHAL } }) do
		local z, npc, draw = zombie()
		local drawn = 0
		function npc:draw() drawn = drawn + 1 end
		local owner = world(z)
		downed.drop(npc)
		run(owner, 0.8)
		npc.__dsSureKill = true
		npc:takeDamage(10, case.kind)
		T.assertTrue(npc.dead)
		T.assertFalse(downed.isDown(npc), 'ni invite ni zone de tir')
		T.assertEqual(draw().frame, 'pose_jolt_5', 'dès la première image, pas de cadavre avant')
		local seen = {}
		for _ = 1, 30 do
			downed.update(owner, 0.02)
			local frame = draw().frame
			if seen[#seen] ~= frame then seen[#seen + 1] = frame end
		end
		T.assertEqual(table.concat(seen, ' '), 'pose_jolt_5 pose_jolt_6 pose_jolt_7 pose_jolt_8 death_3_8')
		T.assertTrue(seen[#seen] == 'death_3_8', 'le cadavre du jeu')
		T.assertTrue(drawn >= 4, 'redessiné à chaque temps')
		local after = drawn
		run(owner, 1)
		T.assertEqual(drawn, after)
		T.assertEqual(draw().frame, 'death_3_8')
	end
end)

T.test('explosion et feu : la mort d\'avant, sans sursaut', function()
	for _, kind in ipairs({ actor.DAMAGE_TYPE.EXPLOSION, actor.DAMAGE_TYPE.FIRE }) do
		local z, npc, draw = zombie()
		local owner = world(z)
		downed.drop(npc)
		run(owner, 0.8)
		npc:takeDamage(10, kind)
		T.assertTrue(npc.dead)
		T.assertEqual(draw().frame, 'death_3_8')
	end
end)

T.test('rendu au jeu pour « Morts qui se relèvent » : plus à terre, plus de minuterie', function()
	local z, npc = zombie()
	local owner = world(z)
	downed.drop(npc)
	downed.release(npc)
	T.assertFalse(downed.isDown(npc))
	T.assertEqual(npc.__dsDown, nil)
	run(owner, 9)
	T.assertEqual(#owner.woken, 0)
end)

T.test('tout le corps se touche', function()
	local z, npc = zombie()
	world(z)
	local physics = { newCircleShape = function() return { setPoint = function() end } end,
		newFixture = function() return { setUserData = function() end, setFilterData = function() end,
			getShape = function() return { setPoint = function() end } end, destroy = function() end } end }
	npc.body = { getAngle = function() return 0 end }
	npc.fixture = { getUserData = function() return npc end, getFilterData = function() return 1 end }
	npc.getViewAngleRad = function() return 0 end
	downed.drop(npc)
	crawl_hitbox.update(0.02, { z }, physics)
	T.assertEqual(crawl_hitbox.count(npc), 2)
	crawl_hitbox.reset()
end)

-- --- Faux morts ---------------------------------------------------------------

local function feigner(owner, z)
	owner.spawnZombieAt = function() owner.zombies[#owner.zombies + 1] = z return z end
	T.assertTrue(fake_dead.place(owner, 0, 0, 0) == z)
end

T.test('faux mort : hors vague, immobile de loin, se relève quand le joueur approche', function()
	local z, npc = zombie()
	local owner = world()
	feigner(owner, z)
	T.assertTrue(z.converted and downed.isFeigning(npc))
	run(owner, 30)
	T.assertTrue(downed.isFeigning(npc))
	px, clear = 50, false
	run(owner, 0.2)
	T.assertTrue(downed.isFeigning(npc), 'derrière un mur')
	clear = true
	run(owner, 1)
	T.assertFalse(downed.isDown(npc))
	T.assertEqual(npc.health, 70)
end)

T.test('faux mort : la première balle le réveille, la seconde l\'achève ; un tir proche le réveille', function()
	local z, npc = zombie()
	local owner = world()
	feigner(owner, z)
	run(owner, 0.3)
	npc:takeDamage(30, BULLET)
	T.assertFalse(npc.dead)
	T.assertEqual(npc.health, 70)
	T.assertFalse(downed.isFeigning(npc))
	run(owner, 0.3)
	npc:takeDamage(30, BULLET)
	T.assertTrue(npc.dead)
	local other, quiet = zombie()
	feigner(owner, other)
	downed.update(owner, 0.01)
	quiet:onHearSound(900, 0, 100, 2)
	T.assertTrue(downed.isFeigning(quiet), 'trop loin')
	quiet:onHearSound(100, 0, 100, 2)
	T.assertFalse(downed.isFeigning(quiet))
end)

T.test('faux morts : posés loin, plafonnés', function()
	local owner = world()
	owner.reachable = 'vagues'
	owner.findSleeperSpot = function() return { x = 800, y = 0 } end
	owner.spawnZombieAt = function(self)
		local z = zombie()
		self.zombies[#self.zombies + 1] = z
		return z
	end
	for _ = 1, 400 do fake_dead.update(owner, 1) end
	T.assertEqual(fake_dead.count(), config.fakeDead.count)
	T.assertEqual(owner.reachable, 'vagues')
end)

T.test('repoussé : le corps à terre glisse jusqu à sa place', function()
	local z, npc = zombie(nil, 100)
	local owner = world(z)
	T.assertTrue(downed.drop(npc, 3))
	T.assertTrue(downed.push(npc, 140, 0))
	downed.update(owner, 0.05)
	T.assertTrue(npc.x > 100 and npc.x < 140, 'en route')
	for _ = 1, 10 do downed.update(owner, 0.05) end
	T.assertNear(npc.x, 140, 0.01)
end)

T.test('abattu en plein saut de fenêtre : ramené hors du cadre en glissant', function()
	local z, npc = zombie(nil, 100)
	local owner = world(z)
	local saved = package.loaded['scripts/window_vault']
	-- comme window_vault.abort : le corps reposé d'un côté de la vitre
	package.loaded['scripts/window_vault'] = { release = function(n) n:setPos(130, 0) end }
	T.assertTrue(downed.drop(npc, 3))
	package.loaded['scripts/window_vault'] = saved
	downed.update(owner, 0.05)
	T.assertTrue(npc.x > 100 and npc.x < 130, 'en route, pas sauté : ' .. npc.x)
	for _ = 1, 10 do downed.update(owner, 0.05) end
	T.assertNear(npc.x, 130, 0.01)
end)

os.exit(T.run() and 0 or 1)
