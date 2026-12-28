-- Le tir synchronisé (scripts/steve_sniper.lua) : marquage automatique, ordre, délai, recharge, limites, trajet.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end

local messages, sounds, handlers, drawers, cursor = {}, {}, 0, 0, { 0, 0 }
package.loaded['scripts/hud'] = { message = function(m) messages[#messages + 1] = m end }
local spoken = {}
_G.dialogueHandler = { registeredQuestionsByID = {},
	registerQuestion = function(q) _G.dialogueHandler.registeredQuestionsByID[q.id] = q end,
	addMobileDialogue = function(_, id) spoken[#spoken + 1] = id return true end }
package.loaded['scripts/log'] = { write = function() end, noteError = function() end }
local canOpen = true
package.loaded['scripts/bonus_window'] = { canOpen = function() return canOpen end }
_G.actor = { DAMAGE_TYPE = { BULLET = 1 } }
_G.camera = { mousePosition = function() return cursor[1], cursor[2] end }
_G.sound = { playWorld = function(_, name) sounds[#sounds + 1] = name end }
_G.inputService = { addHandler = function() handlers = handlers + 1 end,
	removeHandler = function() handlers = handlers - 1 end }
_G.priorityRenderer = { add = function() drawers = drawers + 1 end, remove = function() drawers = drawers - 1 end }
_G.getPlayerActor = function() return { getCenter = function() return 0, -50 end } end

local sniper = require('scripts/steve_sniper')

local function zombie(x, y, dormant)
	local npc = { dead = false }
	function npc:getCenter() return x, y end
	function npc:isDead() return self.dead end
	function npc:takeDamage() self.dead = true end
	return { actor = npc, dormant = dormant }
end

local world = 0
local function game_(zombies)
	sniper.stop()
	messages, sounds, canOpen, world = {}, {}, true, world + 1
	-- sniperSupport = true : le mécanisme est testé comme en campagne (SOURDINE) ;
	-- hors campagne il est coupé depuis le 27/12/2026, voir le test dédié plus bas.
	local owner = { mode = 'quarantine', modeActive = true, sniperSupport = true, currentWorldObj = world, zombies = zombies, woken = {} }
	function owner:isDormantZombie(z) return z.dormant == true end
	function owner:wakeZombie(z) z.dormant = false self.woken[#self.woken + 1] = z end
	sniper.update(owner, 0.016)
	return owner, sniper.getState()
end

local function run(owner, t) for _ = 1, math.floor(t / 0.1 + 0.5) do sniper.update(owner, 0.1) end end
-- viser un point le temps d'une marque, puis lever le viseur
local function at(x, y)
	cursor = { x, y }
	run(sniper.getState().owner, 0.2)
	cursor = { -9000, -9000 }
end
local function fire() return sniper.keyPress('k') end

T.test('viser marque, la marque reste ; l’ordre abat tout après 2,5 s', function()
	local a, b, near, far = zombie(100, 100), zombie(300, 100), zombie(160, 100, true), zombie(900, 900, true)
	local owner, s = game_({ a, b, near, far })
	at(105, 100)
	at(300, 110)
	T.assertEqual(#s.marks, 2)
	run(owner, 3)
	T.assertEqual(#s.marks, 2)
	T.assertFalse(a.actor.dead or b.actor.dead, 'rien ne part sans la touche')
	T.assertTrue(fire())
	run(owner, 2.3)
	T.assertFalse(a.actor.dead or b.actor.dead)
	run(owner, 0.3)
	T.assertTrue(a.actor.dead and b.actor.dead)
	T.assertEqual(s.orders, 8)
	T.assertEqual(#sounds, 2)
	T.assertEqual(#owner.woken, 1)
	T.assertTrue(owner.woken[1] == near)
end)

T.test('trois marques au plus : la plus ancienne cède ; recharge avant le suivant', function()
	local list = { zombie(0, 0), zombie(200, 0), zombie(400, 0), zombie(600, 0) }
	local owner, s = game_(list)
	at(0, 0) at(200, 0) at(400, 0) at(600, 0)
	T.assertEqual(#s.marks, 3)
	T.assertTrue(s.marks[1] == list[2])
	fire()
	run(owner, 2.6)
	T.assertFalse(list[1].actor.dead)
	at(0, 0)
	fire()
	T.assertEqual(s.pending, nil)
	run(owner, 8)
	fire()
	run(owner, 2.6)
	T.assertTrue(list[1].actor.dead)
	T.assertEqual(s.orders, 7)
end)

T.test('boss refusés, morts oubliés, I retire, rien de dépensé', function()
	local boss, a, b = zombie(0, 0), zombie(200, 0), zombie(400, 0)
	boss.actor.__dsBoss = true
	local owner, s = game_({ boss, a, b })
	at(0, 0)
	T.assertEqual(#s.marks, 0)
	at(200, 0) at(400, 0)
	a.actor.dead = true
	run(owner, 0.1)
	T.assertEqual(#s.marks, 1)
	fire()
	T.assertTrue(sniper.keyPress('i'))
	run(owner, 3)
	T.assertFalse(b.actor.dead)
	T.assertEqual(#s.marks, 0)
	T.assertEqual(s.orders, 9)
end)

T.test('neuf ordres au plus', function()
	local list = {}
	for i = 1, 10 do list[i] = zombie(i * 200, 0) end
	local owner, s = game_(list)
	for i = 1, 10 do
		at(i * 200, 0) fire()
		run(owner, 11)
	end
	T.assertEqual(s.orders, 0)
	T.assertTrue(list[9].actor.dead)
	T.assertFalse(list[10].actor.dead)
end)

T.test('pause, dialogue, autre carte, campagne et arrêt', function()
	local a = zombie(0, 0)
	local owner, s = game_({ a })
	canOpen = false
	at(0, 0)
	T.assertEqual(#s.marks, 0)
	T.assertFalse(fire())
	canOpen = true
	T.assertFalse(sniper.keyPress('z'))
	at(0, 0) fire()
	sniper.update(owner, 0)
	T.assertEqual(s.pending, sniper.DELAY)
	-- sortie de campagne : sourdine_campaign remet sniperSupport à nil en quittant ;
	-- sans lui, « autre carte » ne coupe plus depuis que le harnais pose sniperSupport.
	owner.sniperSupport = nil
	owner.mode = 'global'
	sniper.update(owner, 0.1)
	T.assertEqual(sniper.getState(), nil)
	T.assertEqual(handlers, 0)
	T.assertEqual(drawers, 0)
	owner.sniperSupport = true
	T.assertTrue(sniper.enabled(owner))
end)

T.test('hors campagne le tir synchronisé est coupé : retiré de QUARANTAINE', function()
	local owner = { mode = 'quarantine', modeActive = true }
	T.assertFalse(sniper.enabled(owner), 'quarantine sans sniperSupport : coupé')
	owner.sniperSupport = false
	T.assertFalse(sniper.enabled(owner), 'sniperSupport false : coupé')
	owner.sniperSupport = true
	T.assertTrue(sniper.enabled(owner), 'sniperSupport true (campagne) : actif')
	owner.sniperSupport = nil
	owner.mode = 'global'
	T.assertFalse(sniper.enabled(owner), 'autre mode sans sniperSupport : coupé')
	owner.modeActive = nil
	T.assertFalse(sniper.enabled(owner), 'mode inactif : coupé')
end)

T.test('Steve répond dans le dialogue du jeu', function()
	local owner, s = game_({ zombie(0, 0) })
	spoken = {}
	at(0, 0) fire()
	T.assertEqual(spoken[1], 'ds_sniper_say_order')
	T.assertEqual(dialogueHandler.registeredQuestionsByID.ds_sniper_say_order.image, 'portrait_steve2')
end)

-- --- Steve autonome sur son toit, et les infectés à terre ---------------------------

local config = require('scripts/config')

--- Steve à son poste (-200, -50), Sean en (0, -50).
local function roof(zombies)
	local owner, s = game_(zombies)
	owner.sniperPerch = { x = -200, y = -50 }
	owner.sniperFrom = owner.sniperPerch
	owner.sniperRail = { y0 = -150, y1 = 150 }
	cursor = { -9000, -9000 }
	local function step(t)
		for _ = 1, math.floor(t / 0.05 + 0.5) do
			-- comme la campagne : la table de Steve est neuve à chaque image
			owner.sniperBody = { x = -200, y = -50, angle = 0, pose = 'toit' }
			owner.sniperFrom = owner.sniperPerch
			sniper.update(owner, 0.05)
		end
	end
	return owner, s, step
end

T.test('en combat Steve tire seul, à sa cadence, sans dépenser d’ordre ; puis recharge', function()
	local list = {}
	for i = 1, 6 do list[i] = zombie(40 + i * 30, -50) end
	local owner, s, step = roof(list)
	local function dead()
		local n = 0
		for _, z in ipairs(list) do if z.actor.dead then n = n + 1 end end
		return n
	end
	step(1)
	T.assertEqual(dead(), 0, 'le laser se pose avant')
	step(1.5)
	T.assertEqual(dead(), 1)
	T.assertTrue(list[1].actor.dead, 'le plus proche de Sean d’abord')
	step(2)
	T.assertEqual(dead(), 1, 'cadence bornée')
	spoken = {}
	step(12)
	T.assertEqual(dead(), config.sniperAuto.magazine)
	T.assertEqual(spoken[#spoken], 'ds_sniper_say_reload')
	T.assertEqual(s.orders, 9)
	step(config.sniperAuto.reload + 4)
	T.assertTrue(dead() > config.sniperAuto.magazine)
end)

T.test('hors combat Steve se tait et ne tire pas ; il ne réveille pas les dormeurs', function()
	local far, sleeper, next_ = zombie(900, -50), zombie(100, -50, true), zombie(150, -50)
	local owner, s, step = roof({ far, sleeper, next_ })
	spoken = {}
	step(10)
	T.assertFalse(far.actor.dead or sleeper.actor.dead or next_.actor.dead)
	T.assertEqual(#spoken, 0)
	T.assertEqual(#owner.woken, 0)
end)

T.test('à terre : debout d’abord, puis achevé ; jamais un faux mort ni celui que Sean achève', function()
	local down, feign, taken, up = zombie(60, -50), zombie(80, -50), zombie(100, -50), zombie(300, -50)
	down.actor.__dsDown = {}
	feign.actor.__dsDown = { feign = true }
	taken.actor.__dsDown = { finisher = {} }
	local owner, s, step = roof({ down, feign, taken, up })
	step(2.5)
	T.assertTrue(up.actor.dead, 'la menace debout d’abord')
	T.assertFalse(down.actor.dead)
	up.actor.dead = true
	step(6) -- la cadence, puis le laser posé
	T.assertTrue(down.actor.dead, 'puis celui à terre')
	T.assertFalse(feign.actor.dead or taken.actor.dead)
	at(80, -50)
	T.assertEqual(#s.marks, 0, 'un faux mort couché ne se marque pas')
end)

T.test('le canon, le corps et le laser visent le viseur ; rien si Steve n’est pas à l’écran', function()
	local owner, s, step = roof({})
	owner.sniperRail = nil
	for _, to in ipairs({ { 100, -50 }, { -200, 200 }, { -500, -60 }, { -190, -300 }, { 0, 100 } }) do
		cursor = { to[1], to[2] }
		step(1)
		local b = s.beam
		local ux, uy = math.cos(s.angle), math.sin(s.angle)
		-- le faisceau est dans l'axe du canon et passe par le viseur
		T.assertTrue(math.abs((b.x1 - b.x0) * uy - (b.y1 - b.y0) * ux) < 0.01, 'axe du canon')
		T.assertTrue(math.abs((to[1] - b.x0) * uy - (to[2] - b.y0) * ux) < 0.01, 'passe par le viseur')
		T.assertTrue(math.abs(b.x1 - to[1]) < 0.01 and math.abs(b.y1 - to[2]) < 0.01, 'finit dessus')
	end
	local before = s.angle
	cursor = { -200, -400 }
	step(0.05)
	T.assertTrue(math.abs(s.angle - before) <= sniper.TURN * 0.05 + 1e-6, 'il pivote, sans saut')
	owner.sniperBody = false
	sniper.update(owner, 0.05)
	T.assertEqual(s.beam, nil)
end)

T.test('trajet : Steve marche, monte, puis reste à son poste', function()
	local climb = require('scripts/steve_climb')
	local plan = { chemin = { { x = 0, y = 0 }, { x = 144, y = 0 } }, poste = { x = 144, y = -60 } }
	local p = climb.at(plan, 1)
	T.assertEqual(p.pose, 'marche')
	T.assertEqual(p.x, climb.SPEED)
	p = climb.at(plan, 2 + climb.CLIMB / 2)
	T.assertEqual(p.pose, 'monte')
	T.assertTrue(p.y < -20 and p.y > -40)
	p = climb.at(plan, 60)
	T.assertEqual(p.pose, 'toit')
	T.assertEqual(p.y, -60)
end)

T.test('dessin sans erreur ; textes fr et en complets', function()
	local owner, s = game_({ zombie(0, 0) })
	local last
	_G.love = { graphics = setmetatable({ getLineWidth = function() return 1 end,
		setColor = function(r) last = r end }, { __index = function() return function() end end }) }
	at(0, 0) fire()
	sniper.draw()
	T.assertEqual(last, 255)
	local texts = {}
	_G.translation = { defaultTexts = { en = true, fr = true }, addBulk = function(l, t) texts[l] = t end }
	package.loaded['localization/steve_sniper'] = nil
	require('localization/steve_sniper')
	for k in pairs(texts.en) do T.assertTrue(texts.fr[k] ~= nil, k) end
	for k in pairs(texts.fr) do T.assertTrue(texts.en[k] ~= nil, k) end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
