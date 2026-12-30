-- DEAD SIGNAL — aucun infecté ne change de place d'un coup (« certains ennemis se téléportent »,
-- 30/12/2026). Vrais actor, goon et états du jeu, vrai contrôleur, à 112 images/s.
--
-- Le banc est celui de test_real_grenades.lua (ses premières lignes, jusqu'à la grenade). S'y
-- ajoute un corps imité : force, masse, amortissement, statique ou non. Mesuré : le plus grand
-- pas d'une image de la place dessinée, et le relevé du mod (scripts/jump_watch.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local source = assert(io.open('test_real_grenades.lua', 'rb'))
local text = source:read('*a'):gsub('\r', '')
source:close()
local head = assert(text:match('^(.-)\nlocal FLASH = {'), 'le début de test_real_grenades.lua a changé')
local bench = assert(loadstring(head .. '\nreturn { scene = scene, inert = inert, GOON = GOON, real = realRequire }',
	'banc'))()
local scene, inert, GOON = bench.scene, bench.inert, bench.GOON
local real = bench.real
local controller, config = real('scripts/controller'), real('scripts/config')
local horde_ai, zombie_anim = real('scripts/horde_ai'), real('scripts/zombie_anim')
local bite, downed, pace = real('scripts/bite'), real('scripts/downed'), real('scripts/pace')
local jump_watch, global_mode = real('scripts/jump_watch'), real('scripts/global_mode')

local DT = 1 / 112
-- px en une image : 500 px/s, sous le plus vif des plongeons ; les sauts d'avant : 10 à 44 px
local LIMIT = 500 * DT

local function newBody()
	local b = inert('corps')
	b.x, b.y, b.vx, b.vy, b.fx, b.fy, b.kind = 0, 0, 0, 0, 0, 0, 'dynamic'
	b.getPosition = function(s) return s.x, s.y end
	b.setPosition = function(s, x, y) s.x, s.y = x, y end
	b.getLinearVelocity = function(s) return s.vx, s.vy end
	b.setLinearVelocity = function(s, x, y) s.vx, s.vy = x, y end
	b.applyForce = function(s, x, y) s.fx, s.fy = s.fx + x, s.fy + y end
	b.applyLinearImpulse = function() end
	b.setType = function(s, kind) s.kind = kind end
	b.isDestroyed = function() return false end
	b.step = function(s, dt)
		if s.kind == 'static' then s.vx, s.vy = 0, 0
		else
			s.vx = (s.vx + s.fx / 10 * dt) / (1 + 60 * dt)
			s.vy = (s.vy + s.fy / 10 * dt) / (1 + 60 * dt)
			s.x, s.y = s.x + s.vx * dt, s.y + s.vy * dt
		end
		s.fx, s.fy = 0, 0
	end
	return b
end
actor._initHitbox = function() return newBody(), inert('forme'), inert('fixture') end
GOON.meleeCooldown = 0
GOON.performMelee = function(self) self.meleeCooldown = 0.9 return true end
GOON.canPerformMelee = function(self) return self.meleeCooldown <= 0 end
controller.updateHud, controller.updateEscape = function() end, function() end
global_mode.isWalkable = function() return true end
real('scripts/bonus_window').canOpen = function() return true end
zombie_anim.random = function() return 0.99 end -- ni bond ni plongeon
downed.random = function() return 0.4 end
config.shove.chance, config.shove.dive.chance = 0, 0

local player
--- Un infecté à x, le joueur en 0, tourné vers la gauche (dos à l'infecté) si `back`.
local function put(mode, x, category, back)
	config.bite.enabled = back == true
	config.bite.grace, config.bite.every = 0, 0
	bite.reset()
	local npc, z = scene(mode, category)
	player = getPlayerActor()
	player.x, player.y, player.vx, player.health, player.input = 0, 0, 0, 100, true
	player.state = { id = 'player_main_state' }
	player.getState = function(s) return s.state end
	player.getViewAngle = function() return back and 180 or 0 end
	player.getHealth = function(s) return s.health end
	player.changeHealth = function(s, d) s.health = s.health + d end
	player.getInputState = function(s) return s.input end
	player.setInputState = function(s, on) s.input = on end
	for _, who in ipairs({ player, npc }) do
		who.runGenericRaycastNoObject = function(_, _, _, x2, y2) return { x = x2, y = y2, reset = function() end } end
	end
	npc.performMelee, npc.canPerformMelee, npc.state.handleDestPosApproach = nil, nil, nil
	npc.usePath = function(self)
		local dx, dy = player.x - self.x, player.y - self.y
		local d = math.sqrt(dx * dx + dy * dy)
		if d > 1 then self:move(dx / d * self.moveSpeed, dy / d * self.moveSpeed) end
	end
	npc.path = { 1 }
	npc.setPath = function(self, path) self.path = path end
	npc:setPos(x, 0)
	zombie_anim.drop(npc)
	zombie_anim.prepare(npc, category or 'normal')
	jump_watch.reset()
	return npc, z
end

--- Joue `seconds` secondes. @return le plus grand pas d'une image (px), et le nombre de sauts relevés
local function play(npc, seconds, each)
	local worst, x, y = 0, npc.x, npc.y
	for i = 1, math.floor(seconds / DT + 0.5) do
		if each then each(i * DT, math.abs(i * DT - 0.5) < DT / 2) end -- vrai une fois, à 0,5 s
		player.x = player.x + player.vx * DT
		if not npc.dead then
			npc.meleeCooldown = math.max(0, npc.meleeCooldown - DT)
			pcall(npc.update, npc, DT)
			pcall(function() npc.state:update(DT) end)
		end
		npc.body:step(DT)
		controller:update(DT)
		jump_watch.update(controller, DT)
		worst = math.max(worst, math.sqrt((npc.x - x) ^ 2 + (npc.y - y) ^ 2))
		x, y = npc.x, npc.y
	end
	return worst, select(2, jump_watch.report())
end

local function smooth(worst, jumps, what)
	T.assertTrue(worst <= LIMIT, string.format('%s : %.1f px en une image', what or 'pas', worst))
	T.assertEqual(jumps, 0, 'le relevé du mod')
end

T.test('sur le joueur : il recule en glissant, en chasse comme aux aguets, à tout rythme', function()
	for mode, distance in pairs({ chasse = 31, aguets = config.pace.gap }) do
		local npc = put(mode, 5)
		local worst, jumps = play(npc, 0.4)
		smooth(worst, jumps, mode)
		T.assertTrue(math.abs(npc.x - distance) <= 1.5, mode .. ' : à sa distance, ' .. npc.x)
	end
	local kept = DT
	DT = 1 / 30
	local npc = put('chasse', 5)
	local worst = play(npc, 0.4)
	DT = kept
	T.assertTrue(worst <= 500 / 30, 'à 30 images/s : ' .. worst)
end)

T.test('une seule séparation par zombie : jamais plus vite que celle du contact', function()
	local npc = put('chasse', 5)
	local worst = play(npc, 0.4)
	T.assertTrue(worst <= horde_ai.contactCfg.speed * DT + 0.1, 'px en une image : ' .. worst)
end)

T.test('le joueur le traverse en courant : il est repoussé à cette allure', function()
	local npc = put('chasse', 60)
	local worst, jumps = play(npc, 1.5, function() player.vx = 250 end)
	smooth(worst, jumps)
	T.assertTrue(npc.x - player.x > 20, 'jamais enjambé')
end)

T.test('morsure ratée : il lâche prise en reculant, sans bondir à la fin de sa pause', function()
	local npc = put('chasse', 80, nil, true)
	local grabbed
	local worst, jumps = play(npc, 6, function() grabbed = grabbed or bite.getState() and bite.getState().phase == 'grab' end)
	T.assertTrue(grabbed, 'il a mordu')
	T.assertTrue(player.health < 100 and bite.getState() == nil)
	smooth(worst, jumps)
end)

T.test('morsure repoussée au vol : il tombe d\'où il est', function()
	local npc = put('chasse', 80, nil, true)
	local worst, jumps = play(npc, 3, function()
		if bite.getState() and bite.getState().phase == 'warn' then bite.press() end
	end)
	T.assertTrue(npc.__dsDown ~= nil, 'à terre')
	smooth(worst, jumps)
end)

T.test('à terre, il se relève sous les pieds du joueur', function()
	local npc = put('chasse', 60)
	local fallen
	local worst, jumps = play(npc, 6, function(t, now)
		if now then fallen = downed.drop(npc, 2) end
		player.vx = t > 1 and player.x < npc.x - 2 and 150 or 0
	end)
	T.assertTrue(fallen and npc.__dsDown == nil, 'tombé puis debout')
	smooth(worst, jumps)
end)

-- Ennemi de campagne assis : le jeu le pose à 44 px, devant son siège, dès qu'il est touché.
local function sit()
	local npc, z = put('aguets', 300)
	z.converted = true
	local seat = setmetatable({ getGetUpPos = function() return 256, 0 end, getFaceAngle = function() return math.pi end,
		getInteractionPosition = function() return 300, 0 end, getSittingIdleAnim = function() return 'x' end,
		getGetUpAnimation = function() return 'x' end }, { __index = function() return function() end end })
	local state = npc:getStateObject('goon_idle_sitting')
	state:setObject(seat)
	npc.reseting = true
	npc:setState(state)
	npc.reseting = nil
	T.assertEqual(npc.state.id, 'goon_idle_sitting')
	return npc, z
end

for what, hurt in pairs({
	['aveuglé'] = function(npc) npc.state:onFlashbanged({ x = 0, y = 0, getCenter = function() return 0, 0 end }) end,
	['tué'] = function(npc) npc:die(player) game.worldObject:doNPCDeathCheck() end,
	['assommé'] = function(npc) npc:knockUnconscious() end,
	['blessé'] = function(npc) npc:takeDamage(5, actor.DAMAGE_TYPE and actor.DAMAGE_TYPE.BULLET, player) end,
}) do
	T.test('assis, ' .. what .. ' : il glisse jusque devant son siège', function()
		local npc = sit()
		local worst, jumps = play(npc, 1.6, function(_, now) if now then hurt(npc) end end)
		smooth(worst, jumps)
		if what ~= 'blessé' then T.assertNear(npc.x, 256, 1) end
	end)
end

T.test('assis, envoyé vers une vitre : il se lève au lieu de rester figé dans son siège', function()
	local npc = sit()
	local worst = play(npc, 2.5, function(_, now) if now then horde_ai.glueWalk(npc) end end)
	T.assertTrue(worst <= LIMIT, 'px en une image : ' .. worst)
	T.assertTrue(not npc.bodyStatic, 'libre de marcher')
	T.assertTrue(npc.x <= 256, 'levé, il marche : ' .. npc.x)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
