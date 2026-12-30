-- DEAD SIGNAL — le geste du changement de masque (scripts/gasmask_swap.lua), avec les vrais
-- gasmask.lua et gasmask_view.lua ; le jeu et LÖVE sont imités.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local heard = {}
package.loaded['scripts/log'] = { write = function(text) heard[#heard + 1] = tostring(text) end }
package.loaded['scripts/hud'] = { message = function() end }
package.loaded['scripts/audio_director'] = { play = function() end, isLoaded = function() return true end,
	gameFileExists = function() return true end }
package.loaded['scripts/global_mode'] = { reachablePoints = function() return {} end }
package.loaded['scripts/scavenge'] = { lockedDoors = function() return {} end,
	blocker = function() return function() return false end end }
local scene = false
package.loaded['scripts/intro'] = { isOpen = function() return scene end }

local made, depth, drawn = 0, 0, {}
local g = setmetatable({}, { __index = function() return function() end end })
g.getWidth, g.getHeight = function() return 1920 end, function() return 1080 end
g.getFont = function() end
g.push = function() depth = depth + 1 end
g.pop = function() depth = depth - 1 end
g.newQuad = function(...) return { ... } end
g.newImage = function(from)
	made = made + 1
	return { from = from, setFilter = function() end, getWidth = function() return 1280 end, getHeight = function() return 720 end }
end
local sent = {}
g.newShader = function() return { send = function(_, key, value) sent[key] = value end } end
g.newCanvas = function() return { setFilter = function() end } end
g.draw = function(image) drawn[#drawn + 1] = type(image.from) == 'string' and image.from:match('ds_%a+') or 'autre' end
love = { graphics = g, image = { newImageData = function()
	return { setPixel = function() end, getString = function() return ('\0\0\0\255'):rep(640 * 360) end }
end } }

local config = require('scripts/config')
local swap = require('scripts/gasmask_swap')
local view = require('scripts/gasmask_view')
local gasmask = require('scripts/gasmask')

tdas = { ANIMATION_TYPES = { PLAYONCE = 'once' } }
local played
sound = { play = function(_, name) played[#played + 1] = { name = name, t = swap.getState() and swap.getState().t or -1 } end,
	manager = { stopSound = function() end } }
game = { MAIN_FRAMEBUFFER_PRIORITY = 100, mainFrameBuffer = { draw = function() g.setCanvas() end }, worldObject = { objects = {} } }
priorityRenderer = { add = function() end, remove = function() end }

local player, owner, shown
getPlayerActor = function() return player end
local set = view.set
view.set = function(m) shown = m return set(m) end

local DT = 1 / 60

local function frame(n, dt)
	for _ = 1, n or 1 do
		gasmask.update(owner, dt or DT)
		if shown then
			drawn = {}
			view.draw(g, shown)
			game.mainFrameBuffer:draw()
		end
	end
end

--- Une partie, un masque à `integrity`, un neuf sous les pieds du joueur.
local function ready(integrity)
	gasmask.stop()
	scene, played, shown = false, {}, nil
	player = { health = 100, facts = {}, moves = {}, blocked = 0, takeItemAnimation = 'take', weapon = {} }
	function player:getHealth() return self.health end
	function player:getMaxHealth() return 100 end
	function player:changeHealth(n) self.health = self.health + n end
	function player:setFact(k, v) self.facts[k] = v end
	function player.weapon:getBusyForReload() return self.busy == true end
	function player.weapon:isFiring() return self.firing == true end
	function player.weapon:blockWeaponFor() player.blocked = player.blocked + 1 end
	player.avatar = { setAnimation = function(_, ...) player.moves[#player.moves + 1] = { ... } end }
	owner = { modeActive = true, mode = 'global', features = { zombie = true }, zombies = {}, rng = function() return 0.4 end,
		getPlayerPos = function() return 0, 0 end }
	frame(60)
	repeat until view.stepRed() -- le sang se peint au départ, sur plusieurs images
	local run = gasmask.getState()
	run.mask.integrity, run.mask.air, run.mask.filter = integrity, 0.5, 0.2
	run.spots, run.planned, run.last = {}, {}, player.health
	frame(2)
	run.spots = { { x = 0, y = 0 } }
	frame() -- l'invite
	played = {}
	return run
end

--- Le joueur appuie sur la touche d'interaction, puis n images passent.
local function take(n)
	T.assertTrue(gasmask.interact(), 'rien à prendre')
	frame(n)
end

local function clock() return swap.getState() and swap.getState().t end

--- Des images jusqu'à la fin du geste ; each() avant chacune.
local function finish(each)
	T.assertTrue(clock() ~= nil, 'pas de geste')
	for _ = 1, 200 do
		if not clock() then return end
		if each then each() end
		frame()
	end
	error('le geste ne finit pas')
end

--- Le point de l'écran u, v (0..1), sur la visière.
local function through(t, u, v)
	local x, y = swap.rows(swap.pose(t), 1920, 1080)
	return u + x[1] * u + x[2] * v + x[3], v + y[1] * u + y[2] * v + y[3]
end

T.test('les temps : elle sort par le haut, visage nu, la neuve descend, touche, rebondit, tient', function()
	T.assertTrue(swap.OFF < swap.ON and swap.ON < swap.SEAT and swap.SEAT < swap.DONE and swap.DONE <= 1.2)
	local start = swap.pose(0)
	T.assertNear(start.y, 0) T.assertNear(start.angle, 0) T.assertNear(start.sx, 1) T.assertNear(start.sy, 1)
	local before = 0
	for t = 0, swap.OFF - 0.001, 0.01 do
		local p = swap.pose(t)
		T.assertTrue(p.y <= before + 1e-9 and p.sy <= 1, 'elle ne redescend pas')
		before = p.y
	end
	for t = swap.OFF, swap.ON - 0.001, 0.01 do T.assertEqual(swap.pose(t), nil, 'visage nu') end
	before = -9
	for t = swap.ON, swap.SEAT - 0.001, 0.01 do
		local p = swap.pose(t)
		T.assertTrue(p.y >= before)
		before = p.y
	end
	local past, back = 0, 0
	for t = swap.SEAT, swap.DONE, 0.005 do
		past, back = math.max(past, swap.pose(t).y), math.min(back, swap.pose(t).y)
	end
	T.assertTrue(past > 0.004 and past < 0.02 and back < 0 and back > -0.01, 'un petit rebond : ' .. past .. ' ' .. back)
	local last = swap.pose(swap.DONE)
	T.assertNear(last.y, 0) T.assertNear(last.sx, 1) T.assertNear(last.sy, 1)
end)

T.test('aucun saut d\'une image à l\'autre au contact ; dehors, elle est entièrement sortie', function()
	local a, b = swap.pose(swap.SEAT - 1e-6), swap.pose(swap.SEAT)
	for _, k in ipairs({ 'y', 'angle', 'sx', 'sy' }) do T.assertTrue(math.abs(a[k] - b[k]) < 1e-3, k) end
	for _, t in ipairs({ swap.OFF - 1e-6, swap.ON }) do
		for u = 0, 1, 0.25 do
			for v = 0, 1, 0.25 do
				local x, y = through(t, u, v)
				local r, gr, bl, alpha = swap.rimAt(math.floor(x * swap.W), math.floor(y * swap.H), view.vignetteAlpha)
				T.assertTrue(y > 1 and alpha == 0, 'rien à l\'écran à ' .. t)
			end
		end
	end
end)

T.test('le danger reste visible : le bord ne passe devant le centre qu\'un instant', function()
	local hidden, longest = 0, 0
	for t = 0, swap.DONE, 0.005 do
		local dark = false
		if swap.pose(t) then
			local x, y = through(t, 0.5, 0.5)
			local cx, cy = math.floor(x * swap.W), math.floor(y * swap.H)
			local alpha = select(4, swap.rimAt(cx, cy, view.vignetteAlpha))
			if cx >= 0 and cx < swap.W and cy >= 0 and cy < swap.H then alpha = view.vignetteAlpha(x * 2 - 1, y * 2 - 1) end
			dark = alpha > 120
		end
		hidden = dark and hidden + 0.005 or 0
		longest = math.max(longest, hidden)
	end
	T.assertTrue(longest > 0 and longest < 0.08, 'caché ' .. longest .. ' s')
end)

T.test('le bord prolonge la vignette sans marche, et ne couvre jamais l\'écran au repos', function()
	for x = 0, swap.W - 1, 7 do
		T.assertEqual(select(4, swap.rimAt(x, 0, view.vignetteAlpha)), 0)
		local inside = view.vignetteAlpha((x + 0.5) / swap.W * 2 - 1, (swap.H - 0.5) / swap.H * 2 - 1)
		local outside = select(4, swap.rimAt(x, swap.H, view.vignetteAlpha))
		T.assertTrue(math.abs(inside - outside) <= 26, 'marche à ' .. x)
	end
	-- là où le shader s'arrête (rayon 1,2), il est opaque : la limite ne se voit pas
	T.assertTrue(select(4, swap.rimAt(swap.W / 2, math.floor((1 + 1.2) / 2 * swap.H), view.vignetteAlpha)) >= 250)
end)

T.test('jamais en passant dessus : il faut la touche d\'interaction', function()
	local run = ready(0.4)
	frame(120)
	T.assertEqual(clock(), nil)
	T.assertEqual(#run.spots, 1)
	T.assertNear(run.mask.integrity, 0.4)
	take()
	T.assertEqual(#run.spots, 0)
	T.assertEqual(clock(), 0)
	run.spots = { { x = 0, y = 0 } }
	run.mask.integrity = 0.3
	frame()
	T.assertFalse(gasmask.interact(), 'un seul geste à la fois')
end)

T.test('un masque pris : l\'ancien sort avec ses fêlures, puis visage nu, puis le neuf ; rien après', function()
	local run = ready(0.4)
	take()
	T.assertEqual(clock(), 0, 'le geste commence')
	T.assertEqual(run.mask.integrity, 1, 'le neuf protège dès la première image')
	T.assertEqual(player.facts.ds_mask, 1, 'et c\'est lui que garde la sauvegarde')
	T.assertNear(shown.integrity, 0.4)
	local images, order, time = made, {}, 0
	finish(function()
		local what = shown.bare and 'nu' or shown.integrity < 1 and 'ancien' or 'neuf'
		if order[#order] ~= what then order[#order + 1] = what end
		T.assertEqual(depth, 0, 'transformations rendues')
		T.assertEqual(made, images, 'aucune image créée ni lue pendant le geste')
		local glass = false
		for _, name in ipairs(drawn) do glass = glass or name == 'ds_crack' end
		T.assertEqual(glass, what == 'ancien', 'fêlures : ' .. what .. ' à ' .. clock())
		if what == 'neuf' then T.assertEqual(#shown.blood, 0, 'verre propre') end
		time = time + DT
	end)
	T.assertEqual(table.concat(order, ' '), 'ancien nu neuf')
	T.assertTrue(time >= swap.DONE - 2 * DT and time <= swap.DONE + 2 * DT, 'durée ' .. time)
	T.assertTrue(shown.seat == nil and shown.bare == nil and shown.fade == nil and not shown.swapping)
	for _, row in ipairs({ sent.u_moveX, sent.u_moveY }) do
		T.assertEqual(table.concat(row, ' '), '0 0 0', 'le shader est remis en place')
	end
end)

T.test('sans masque qui protège : même geste, l\'air toxique s\'efface à mesure que le neuf descend', function()
	ready(0)
	take()
	T.assertEqual(shown.integrity, 0)
	local first, last
	finish(function() first, last = first or shown.airLeft, shown.airLeft end)
	T.assertTrue(first > 0.9 and last == 0)
	T.assertEqual(shown.airLeft, nil)
end)

T.test('les sons : le verre qu\'on décolle, le masque qu\'on enfile, puis la grande bouffée', function()
	ready(0.4)
	take()
	finish()
	local at = {}
	for _, s in ipairs(played) do
		local name = s.name:match('^ds_mask_(%a+)') or s.name
		at[name] = at[name] or s.t
	end
	T.assertEqual(at.creak, 0)
	T.assertTrue(at.equip_kevlar >= swap.DON and at.equip_kevlar < swap.DON + 2 * DT)
	T.assertTrue(at['in'] > swap.SEAT and at['in'] < swap.DONE, 'inspire une fois le masque en place : ' .. tostring(at['in']))
	T.assertEqual(at.out, nil, 'souffle retenu avant')
end)

T.test('un coup pendant le geste : le neuf se plaque aussitôt, fêlé, avec son bruit', function()
	local run = ready(0.4)
	take(10)
	T.assertTrue(clock() < swap.OFF and shown.integrity == 0.4)
	played = {}
	player.health = player.health - 30
	frame()
	T.assertTrue(run.mask.integrity < 1)
	frame()
	T.assertTrue(clock() >= swap.SEAT - swap.SLAM)
	T.assertNear(shown.integrity, run.mask.integrity)
	T.assertTrue(#played > 0 and played[1].name ~= 'ds_mask_in_calme_1', 'on entend le verre')
	frame(math.ceil((swap.DONE - swap.SEAT + swap.SLAM) / DT) + 1)
	T.assertEqual(clock(), nil)
end)

T.test('mort, cinématique, carte quittée : le geste s\'arrête net ; en pause, il attend', function()
	ready(0.4)
	take(12)
	local t = clock()
	gasmask.update(owner, 0)
	T.assertEqual(clock(), t, 'pause')
	scene = true
	frame()
	T.assertEqual(clock(), nil, 'cinématique')
	T.assertTrue(shown.hidden and shown.seat == nil)
	ready(0.4)
	take(12)
	owner.playerDead = true
	frame()
	T.assertEqual(clock(), nil, 'mort')
	ready(0.4)
	take(12)
	T.assertTrue(clock() ~= nil)
	gasmask.stop()
	T.assertEqual(clock(), nil, 'carte quittée')
end)

T.test('vu de dessus : le geste de prise du jeu, une fois, sans bloquer l\'arme ni couper une recharge', function()
	ready(0.4)
	take(3)
	T.assertEqual(#player.moves, 1)
	T.assertEqual(player.moves[1][1], 'take')
	T.assertNear(player.moves[1][2], 1 / swap.DONE)
	T.assertEqual(player.moves[1][3], 'once')
	T.assertEqual(player.blocked, 0)
	for _, busy in ipairs({ function() player.weapon.busy = true end, function() player.weapon.firing = true end,
		function() player.canInteractWithObjects = function() return false end end, function() player.avatar = nil end }) do
		ready(0.4)
		busy()
		take(3)
		T.assertEqual(#player.moves, 0)
		T.assertTrue(clock() ~= nil, 'le geste à l\'écran a lieu quand même')
	end
end)

T.test('« mouvements réduits » : rien ne bouge, l\'un s\'efface puis l\'autre paraît', function()
	local overlay = config.hud.overlay
	local was = overlay.reducedMotion
	overlay.reducedMotion = true
	ready(0.4)
	take()
	T.assertEqual(shown.fade, 1)
	local low = 1
	finish(function()
		T.assertEqual(shown.seat, nil)
		low = math.min(low, shown.fade)
	end)
	T.assertTrue(low < 0.01)
	overlay.reducedMotion = was
end)

T.test('aucune erreur au journal', function()
	for _, line in ipairs(heard) do T.assertFalse(line:find('ERREUR') ~= nil or line:find('erreur') ~= nil, line) end
end)

T.run()
