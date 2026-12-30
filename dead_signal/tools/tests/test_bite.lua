-- DEAD SIGNAL — la morsure dans le dos (scripts/bite.lua) : déclenchement, verrou, réussite,
-- échec, et toutes les sorties. Les noms des méthodes du joueur sont vérifiés dans le
-- bytecode du jeu ; ici il est imité.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local sounds, anim = {}, { quietCalls = 0, stuns = {} }
package.loaded['scripts/audio_director'] = { playAt = function(name) sounds[#sounds + 1] = name end }
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/horde_ai'] = {
	stateID = function(npc) return npc.id end,
	isPhysicalState = function(id) return id == 'goon_tripped' end,
	stopDistance = function() return 31 end,
}
package.loaded['scripts/intro'] = { isOpen = function() return false end }
local menu = false
package.loaded['scripts/bonus_window'] = { canOpen = function() return not menu end }
package.loaded['scripts/zombie_anim'] = {
	quadOf = function() return { quad = 'q', texture = 't', w = 48, h = 48 } end,
	prepare = function() return true end,
	clearLine = function() return true end,
	quiet = function() anim.quietCalls = anim.quietCalls + 1 end,
	show = function() end,
	stun = function(npc, s, x, y)
		anim.stuns[npc] = s
		if s and x then npc.x, npc.y = x, y end
	end,
}
local config = require('scripts/config')
-- valeurs de base : le facteur de dégâts des zombies est testé à part (test_zombie_damage.lua)
config.zombieDamageFactor = 1
local cfg = config.bite
local bite = require('scripts/bite')

local elements, handlers, held = {}, {}, {}
gui = { create = function()
	local e = { valid = true }
	function e:setCommand(c) self.command = c end
	function e:setText(t) self.text = t end
	function e:addDepth() end
	function e:setCenterObject(o) self.object = o end
	function e:isValid() return self.valid end
	function e:kill() self.valid = false end
	elements[#elements + 1] = e
	return e
end }
game = { addHUDElement = function() end, MAIN_FRAMEBUFFER_PRIORITY = 1000000 }
playerActor = { UI_PROMPTS_DEPTH = 150, MOVE_STATE = { FORWARD = 1, BACK = 2, LEFT = 3, RIGHT = 4 } }
keyBinding = { COMMANDS = { MELEE = 'melee', UP = 'up', DOWN = 'down', LEFT = 'left', RIGHT = 'right' } }
function keyBinding:getCommandKey() return 'c' end
function keyBinding:isCommandDown(c) return held[c] == true end
inputService = {
	addHandler = function(_, h) handlers[h] = true end,
	removeHandler = function(_, h) handlers[h] = nil end,
}
local scene = false
cutscene = { state = { getCutscene = function() return scene or nil end } }
love = { timer = { getTime = function() return 0 end } }

local player, world

local function newPlayer()
	local p = { x = 0, y = 0, health = 105, input = true, moves = {}, angle = 0, calls = {} }
	p.state = { id = 'player_main_state', actor = p }
	function p.state:handleMovement() end
	function p:getCenter() return self.x, self.y end
	function p:getDrawPosition() return self.x, self.y end
	function p:getViewAngle() return self.angle end
	function p:setAngleRotation(a) self.angle = a end
	function p:getHealth() return self.health end
	function p:changeHealth(n) self.health = self.health + n end
	function p:isDead() return self.dead == true end
	function p:getInputState() return self.input end
	function p:setInputState(b) self.input = b end
	function p:setVelocity(x, y) self.velocity = { x, y } end
	function p:resetMoveState() self.moves = {} end
	function p:addMoveState(s) if self.input then self.moves[s] = true end end
	for _, name in ipairs({ 'cancelWeaponSelection', 'cancelMeleeAttack', 'attemptCancelReload', 'leaveAimMode',
		'stopShooting' }) do
		p[name] = function(self) self.calls[name] = true end
	end
	return p
end

local function zombie(x, y)
	local npc = { x = x, y = y, animVar = 'ds_zombie_normal', id = 'goon_alert', avatar = {}, drawnAt = nil }
	function npc.avatar:advanceAnimations(dx, dy) npc.drawnAt = { dx, dy } end
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(px, py) self.x, self.y = px, py end
	function npc:setUpdated() end
	function npc:isDead() return self.dead == true end
	function npc:isUnconscious() return false end
	return npc
end

-- Regard vers +x : derrière = x négatifs.
local function setup(x, category)
	bite.reset()
	scene, menu, held, elements, sounds = false, false, {}, {}, {}
	player, world = newPlayer(), {}
	getPlayerActor = function() return player end
	local z = { actor = zombie(x or -50, 0), category = category or 'normal' }
	local owner = { mode = 'zombie', zombies = { z }, currentWorldObj = world, features = {},
		infection = { scratches = 0 }, boss = { active = {} } }
	function owner.infection:onScratch(_, passed)
		self.scratches, self.passed = self.scratches + 1, passed
	end
	return owner, z, z.actor
end

local function run(owner, seconds)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do bite.update(owner, 0.05) end
end

local function handler() return next(handlers) end
local function key(k) return handler().handleKeyPress(handler(), k) end

-- jusqu'à la prise : fin du délai de grâce, 0,8 s dans le dos, annonce et saut
local function toGrab(owner)
	local s
	for _ = 1, 600 do
		bite.update(owner, 0.05)
		s = bite.getState()
		if s and s.phase == 'grab' then break end
	end
	T.assertTrue(s and s.phase == 'grab', 'pas de prise')
	return s
end

local function freeAgain()
	T.assertTrue(bite.getState() == nil, 'prise encore là')
	T.assertTrue(player.input, 'commandes non rendues')
	T.assertTrue(rawget(player.state, 'handleMovement') ~= nil)
	for _, e in ipairs(elements) do T.assertFalse(e.valid, 'invite restée') end
end

T.test('déclenchement : dans le dos, après la grâce ; jamais devant, ni un tank', function()
	local owner = setup()
	run(owner, cfg.grace - 0.5)
	T.assertTrue(bite.getState() == nil, 'pendant la grâce')
	toGrab(owner)
	for _, case in ipairs({ { 50, 'normal' }, { -50, 'tank' }, { -50, 'spitter' }, { -(cfg.maxDist + 1), 'normal' }, { -20, 'normal' } }) do
		owner = setup(case[1], case[2])
		run(owner, cfg.grace + 3)
		T.assertTrue(bite.getState() == nil, case[1] .. ' ' .. case[2])
	end
	owner = setup()
	owner.zombies[1].actor.__dsMaim = 'armL'
	run(owner, cfg.grace + 3)
	T.assertTrue(bite.getState() == nil, 'un amputé ne mord pas')
end)

T.test('s\'éloigner pendant l\'annonce annule', function()
	local owner = setup()
	run(owner, cfg.grace + cfg.dwell + 0.1)
	T.assertEqual(bite.getState().phase, 'warn')
	T.assertTrue(player.input, 'l\'annonce ne bloque rien')
	player.x = cfg.cancelMove + 1
	run(owner, 0.1)
	T.assertTrue(bite.getState() == nil)
end)

T.test('la prise : tout est coupé, le zombie n\'est plus dessiné, l\'invite du jeu', function()
	local owner, _, npc = setup()
	local own = rawget(player.state, 'handleMovement')
	toGrab(owner)
	T.assertFalse(player.input)
	for name in pairs({ cancelWeaponSelection = 1, cancelMeleeAttack = 1, attemptCancelReload = 1, leaveAimMode = 1, stopShooting = 1 }) do
		T.assertTrue(player.calls[name], name)
	end
	T.assertTrue(rawget(player.state, 'handleMovement') ~= own)
	player.angle = 90
	run(owner, 0.05)
	T.assertEqual(player.angle, 0, 'le regard est tenu')
	npc.avatar:advanceAnimations(10, 20)
	T.assertTrue(npc.drawnAt[1] > 1000, 'zombie dessiné à sa place')
	T.assertEqual(elements[1].command, 'melee')
	T.assertEqual(elements[1].text, 'SHOVE')
	for _, k in ipairs({ 'r', 'e', 'tab', 'x', 'f5', 'f9', 'space', 'w', 't', 'h', 'n' }) do
		T.assertTrue(key(k), k .. ' non avalée')
	end
	T.assertTrue(handler().handleMouseClick(handler(), 1))
	T.assertTrue(handler().handleMouseWheel(handler(), 1))
	T.assertTrue(handler().onJoyPress(handler(), {}, 'a'))
	T.assertFalse(handler().handleKeyRelease(handler(), 'w'))
	T.assertFalse(key('escape'))
end)

T.test('un seul appui pendant la charge : jeté à son arrivée, sans verrou ni morsure', function()
	local owner, _, npc = setup()
	run(owner, cfg.grace + cfg.dwell + 0.1)
	T.assertEqual(bite.getState().phase, 'warn')
	T.assertEqual(elements[1].text, 'SHOVE', 'l invite dès la charge')
	T.assertFalse(key('r'), 'les autres touches passent')
	T.assertTrue(key('c'))
	T.assertTrue(bite.getState() ~= nil, 'le bond reste à voir')
	run(owner, cfg.warn + cfg.leap)
	freeAgain()
	T.assertEqual(player.health, 105)
	T.assertEqual(anim.stuns[npc], cfg.stun)
	T.assertTrue(npc.x < -20, 'repoussé')
end)

T.test('juste après le contact : un appui le jette encore ; plus tard, non', function()
	local owner, _, npc = setup()
	local own = rawget(player.state, 'handleMovement')
	toGrab(owner)
	held.up = true
	handler().onJoyPress(handler(), {}, 'x')
	freeAgain()
	T.assertTrue(rawget(player.state, 'handleMovement') == own)
	T.assertEqual(player.health, 105)
	T.assertTrue(player.moves[1], 'la marche tenue reprend')
	npc.avatar:advanceAnimations(10, 20)
	T.assertEqual(npc.drawnAt[1], 10, 'il est redessiné')
	T.assertFalse(key('r'), 'les touches repassent au jeu')
	owner = setup()
	toGrab(owner)
	run(owner, cfg.late + 0.05)
	key('c')
	T.assertTrue(bite.getState() ~= nil, 'trop tard')
	T.assertFalse(elements[#elements].valid, 'plus d invite')
end)

T.test('échec : 30 points en tout, infection, il lâche', function()
	local owner, _, npc = setup()
	toGrab(owner)
	run(owner, cfg.duration + 0.1)
	freeAgain()
	T.assertEqual(player.health, 105 - 30)
	T.assertEqual(owner.infection.scratches, 1)
	T.assertEqual(anim.stuns[npc], cfg.pause)
	run(owner, 10)
	T.assertTrue(bite.getState() == nil, 'pas deux morsures d\'affilée')
end)

local function wear(id, durability, health)
	local worn = { id = id, durability = durability, health = health or durability }
	function worn:onBreak() player.armor = nil end
	player.armor = worn
	function player:getArmor() return self.armor end
	events = { fire = function() end }
	armor = { EVENTS = {} }
	return worn
end

T.test('armure : moins de dégâts et de contamination, et elle s\'use à chaque coup de dents', function()
	local owner = setup()
	local worn = wear('kevlar', 450)
	toGrab(owner)
	run(owner, cfg.duration + 0.1)
	freeAgain()
	T.assertTrue(player.health > 105 - 30 * 0.6 and player.health < 105 - 30 * 0.5, 'vie ' .. player.health)
	T.assertEqual(worn.health, 450 - 30)
	T.assertEqual(owner.infection.scratches, 1)
	T.assertTrue(owner.infection.passed > 0.55 and owner.infection.passed < 0.6, tostring(owner.infection.passed))
end)

T.test('armure brisée pendant la morsure : la suite mord à nu', function()
	local owner = setup()
	wear('kevlar', 450, 1)
	toGrab(owner)
	run(owner, cfg.duration + 0.1)
	freeAgain()
	T.assertTrue(player.armor == nil)
	T.assertTrue(player.health > 105 - 30 and player.health < 105 - 22)
	T.assertEqual(owner.infection.passed, 1)
end)

T.test('la morsure ne tue pas, avec ou sans armure', function()
	local owner = setup()
	player.health = 12
	toGrab(owner)
	run(owner, cfg.duration + 0.1)
	T.assertEqual(player.health, cfg.floor)
	owner = setup()
	player.health = 12
	wear('plate', 250)
	toGrab(owner)
	run(owner, cfg.duration + 0.1)
	T.assertEqual(player.health, cfg.floor)
end)

T.test('aucun autre zombie ne la coupe : ni coup lancé, ni explosion, ni renversement', function()
	local owner, _, npc = setup()
	local hits, hurtNpc = 0, {}
	function player:onHitMelee(_, damage) self.health = self.health - damage end
	function player:takeDamage(damage) self.health = self.health - damage hits = hits + 1 end
	function npc:takeDamage(_, _, attacker) hurtNpc[#hurtNpc + 1] = attacker end
	local ownHit, ownTake = player.onHitMelee, player.takeDamage
	toGrab(owner)
	local before = player.health
	player:onHitMelee({}, 40)       -- coup déjà lancé par un autre au moment de la prise
	player:takeDamage(500, 'fire', {}) -- crachat, boss, explosion
	npc:takeDamage(500, 'blast', {})   -- souffle d'un explosif sur le mordeur
	npc.id = 'goon_tripped'
	run(owner, 0.2)
	T.assertTrue(bite.getState() ~= nil, 'prise coupée')
	T.assertEqual(player.health, before)
	T.assertEqual(#hurtNpc, 0)
	npc:takeDamage(1, 'bullet', player) -- la tourelle du joueur, elle, l'atteint
	T.assertEqual(#hurtNpc, 1)
	npc.id = 'goon_alert'
	bite.press() bite.press() bite.press()
	freeAgain()
	player:takeDamage(10)
	T.assertEqual(hits, 0, 'juste après : encore protégé')
	run(owner, cfg.quiet + 0.1)
	T.assertTrue(rawget(player, 'takeDamage') == ownTake and rawget(player, 'onHitMelee') == ownHit)
	player:takeDamage(10)
	T.assertEqual(hits, 1)
end)

T.test('mordeur abattu, ou mode arrêté : le bouclier tombe', function()
	local owner, _, npc = setup()
	function player:takeDamage(damage) self.health = self.health - damage end
	local own = player.takeDamage
	toGrab(owner)
	npc.dead = true
	run(owner, cfg.quiet + 0.2)
	freeAgain()
	T.assertTrue(rawget(player, 'takeDamage') == own)
	owner = setup()
	function player:takeDamage() end
	own = player.takeDamage
	toGrab(owner)
	bite.reset()
	T.assertTrue(rawget(player, 'takeDamage') == own)
end)

T.test('toutes les sorties rendent la main', function()
	for name, what in pairs({
		mort = function() player.dead = true end,
		etat = function() player.state = { id = 'autre' } end,
		zombie = function(_, npc) npc.dead = true end,
		carte = function(owner) owner.currentWorldObj = {} end,
		mode = function(owner) owner.mode = nil end,
		abri = function(owner) owner.sheltered = true end,
		panne = function(owner) player.getViewAngle = function() return 'x' end player.setVelocity = nil
			owner.zombies = nil package.loaded['scripts/zombie_anim'].stun = function() error('boum') end end,
		demontage = function() bite.reset() end,
	}) do
		local stun = package.loaded['scripts/zombie_anim'].stun
		local owner, _, npc = setup()
		local state = toGrab(owner).object
		local own = player.state
		what(owner, npc)
		run(owner, 0.1)
		if name == 'panne' then run(owner, 3) end
		package.loaded['scripts/zombie_anim'].stun = stun
		T.assertTrue(bite.getState() == nil, name)
		if name ~= 'mort' then T.assertTrue(player.input, name .. ' : commandes') end
		T.assertTrue(state == own, name)
		for _, e in ipairs(elements) do T.assertFalse(e.valid, name .. ' : invite') end
		npc.avatar:advanceAnimations(10, 20)
		T.assertEqual(npc.drawnAt[1], 10, name .. ' : zombie redessiné')
	end
end)

T.test('cinématique : la main est rendue après elle, pas pendant', function()
	local owner = setup()
	toGrab(owner)
	scene = true
	run(owner, 0.1)
	T.assertTrue(bite.getState() == nil)
	T.assertFalse(player.input)
	scene = false
	run(owner, 0.1)
	T.assertTrue(player.input)
end)

T.test('durée maximale : même si la durée normale était réglée trop longue', function()
	local owner = setup()
	local duration = cfg.duration
	cfg.duration = 60
	toGrab(owner)
	run(owner, cfg.hardMax + 0.1)
	cfg.duration = duration
	freeAgain()
end)

T.test('menu ouvert : ses touches passent ; reset retire le gestionnaire', function()
	local owner = setup()
	toGrab(owner)
	menu = true
	T.assertFalse(key('c'))
	T.assertFalse(handler().handleMouseClick(handler(), 1))
	menu = false
	bite.reset()
	T.assertTrue(next(handlers) == nil)
	T.assertTrue(player.input)
end)

T.test('jamais hors de l\'état normal : drone piloté, commandes coupées, abri', function()
	for name, what in pairs({
		drone = function() player.state.id = 'player_viewing_camera' end,
		coupe = function() player.input = false end,
		menu = function() menu = true end,
	}) do
		local owner = setup()
		what()
		run(owner, cfg.grace + 3)
		T.assertTrue(bite.getState() == nil, name)
	end
end)

T.test('mode Debug : la touche pose un zombie dans le dos et le fait mordre', function()
	local owner, _, npc = setup(200)
	run(owner, 0.1)
	T.assertFalse(key(cfg.debugKey), 'sans le mode Debug, rien')
	owner.features.debug = true
	T.assertTrue(key(cfg.debugKey))
	T.assertNear(npc.x, -45, 0.01)
	run(owner, cfg.warn + cfg.leap + 0.1)
	T.assertEqual(bite.getState().phase, 'grab')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
