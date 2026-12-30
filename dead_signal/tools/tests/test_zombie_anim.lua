-- DEAD SIGNAL — animations des zombies : poses dessinées, réveil, annonces, élan avant le coup.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
package.loaded['scripts/audio_director'] = { playAt = function() end }
local anim = require('scripts/zombie_anim')
local data = require('scripts/zombie_painter_data')
anim.random = function() return 0 end -- tirage du bond toujours gagné, sauf mention
-- distances courtes des essais ci-dessous ; celles du jeu sont essayées à la fin
local real = {}
for _, key in ipairs({ 'lungeFrom', 'lungeRange', 'lungeMax', 'minTravel' }) do real[key] = anim.cfg[key] end
anim.cfg.lungeFrom, anim.cfg.lungeRange, anim.cfg.lungeMax, anim.cfg.minTravel = 36, 72, 56, 0

local VARIANT = 'ds_zombie_normal'
local quads = {}
for _, def in ipairs(data.POSES) do
	local w, h = def[2]:match('(%d+)x(%d+)')
	for i = 1, def[3] do
		local name = VARIANT .. '_' .. def[1] .. '_' .. i
		quads[name] = { quad = def[1] .. '_' .. i, w = tonumber(w), h = tonumber(h) }
	end
end

-- Zombie imité : avatar qui note ce qu'on lui fait dessiner.
local function zombie(variant)
	local drawn = {}
	local torso = { images = { baseSpriteName = 'unarmed_walk_' }, curFrame = 'jeu', origOffX = 12,
		origOffY = 6, curRenderFrame = 1, frameAmount = 14 }
	function torso:drawAnimation(x, y, rot) drawn[#drawn + 1] = { self.curFrame, self.origOffX, x, y, rot } end
	local npc = { animVar = variant or VARIANT, avatar = {}, strikes = 0, meleeCooldown = 0,
		updated = 0, id = 'goon_alert' }
	function npc.avatar:advanceAnimations(x, y, rot, anims)
		if anims[1].pickFrame then anims[1]:pickFrame() end
		anims[1]:drawAnimation(x, y, rot)
	end
	function npc:isDead() return self.dead == true end
	function npc:isUnconscious() return false end
	function npc:getCenter() return 0, 0 end
	function npc:setUpdated() self.updated = self.updated + 1 end
	function npc:getState() return { id = self.id } end
	function npc:canPerformMelee() return self.meleeCooldown <= 0 end
	function npc:performMelee()
		self.strikes, self.meleeCooldown, self.meleeDamageDelay = self.strikes + 1, 1.0, 0.2
		return true
	end
	local function draw(rot)
		for i = #drawn, 1, -1 do drawn[i] = nil end
		npc.avatar:advanceAnimations(100, 100, rot or 0, { torso })
		return drawn[#drawn], drawn
	end
	return npc, draw, torso
end

local function owner(z, extra)
	local o = { zombies = { z }, isDormantZombie = function(_, e) return e.dormant == true or e.senses == true end,
		getPlayerPos = function() return 0, 100 end }
	for k, v in pairs(extra or {}) do o[k] = v end
	return o
end

local function run(o, seconds)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do anim.update(o, 0.05) end
end

T.test('marche : la pose boiteuse recouvre l\'image du jeu, qui est rendue intacte', function()
	anim.reset({ quads = quads })
	local npc, draw, torso = zombie()
	anim.update(owner({ actor = npc, category = 'normal' }), 0.05)
	local last, calls = draw()
	T.assertEqual(#calls, 2)
	T.assertTrue(last[1]:find('pose_gait'), last[1])
	T.assertEqual(last[2], 18)
	T.assertEqual(torso.curFrame, 'jeu')
	T.assertEqual(torso.origOffX, 12)
end)

T.test('trois démarches différentes dans la horde', function()
	anim.reset({ quads = quads })
	local seen, count = {}, 0
	for _ = 1, 6 do
		local npc = zombie()
		local st = anim.attach(npc, 'normal')
		if not seen[st.variant] then seen[st.variant], count = true, count + 1 end
	end
	T.assertEqual(count, 3)
end)

T.test('mort, chute ou coup du jeu : image du jeu gardée', function()
	anim.reset({ quads = quads })
	local npc, draw, torso = zombie()
	anim.update(owner({ actor = npc, category = 'normal' }), 0.05)
	torso.images = { baseSpriteName = 'death_1_' }
	local _, calls = draw()
	T.assertEqual(#calls, 1)
	torso.images = { baseSpriteName = 'unarmed_walk_' }
	npc.dead = true
	anim.update(owner({ actor = npc, category = 'normal' }), 0.05)
	_, calls = draw()
	T.assertEqual(#calls, 1)
end)

-- Marcheur à 40 px : le bond part, et le joueur resté là est touché à la retombée.
local function near(npc, category, px, py)
	local o = owner({ actor = npc, category = category or 'normal' })
	o.px, o.py = px or 0, py or 34 -- sous lungeFrom : le bond ne part pas tout seul
	o.getPlayerPos = function(self) return self.px, self.py end
	npc.x, npc.y = 0, 0
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(x, y) self.x, self.y = x, y end
	anim.update(o, 0.05)
	return o
end

T.test('élan : le coup attend les bras levés puis le plongeon, la cadence ne change pas', function()
	anim.reset({ quads = quads })
	local npc, draw = zombie()
	local o = near(npc)
	T.assertTrue(npc:performMelee())
	T.assertEqual(npc.strikes, 0)
	T.assertEqual(npc:performMelee(), false)
	T.assertEqual(draw()[1], 'pose_wind_1')
	run(o, 0.3)
	T.assertEqual(draw()[1], 'pose_wind_3')
	T.assertEqual(npc.y, 0, 'sur place pendant l\'élan')
	run(o, 0.3)
	T.assertTrue(draw()[1]:find('pose_dive'), 'en plein bond')
	T.assertEqual(npc.strikes, 0)
	run(o, anim.cfg.leap - 0.03)
	T.assertEqual(npc.strikes, 1)
	T.assertNear(npc.y, 34 - anim.cfg.lungeStop, 0.01) -- 34 px, moins lungeStop
	T.assertNear(npc.meleeCooldown, 1.0 - anim.cfg.windup - anim.cfg.leap, 0.001)
end)

T.test('bond : jamais de recul, image du jeu rendue après', function()
	anim.reset({ quads = quads })
	local npc, draw, torso = zombie()
	local o = near(npc)
	torso.images = { baseSpriteName = 'unarmed_melee_' }
	npc:performMelee()
	for _ = 1, 9 do
		run(o, 0.05)
		local image = draw(0)
		-- rot 0 : l'avant est en -y ; au plus le tremblement
		T.assertTrue(image[4] <= 100.01, 'corps rejeté en arrière : ' .. image[4])
		T.assertTrue(image[1]:find('pose_wind'), image[1])
	end
	run(o, 1)
	local _, calls = draw(0)
	T.assertEqual(#calls, 1)
end)

T.test('bond : s\'écarter l\'esquive ; à terre ensuite, il ne frappe pas', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	local o = near(npc)
	npc:performMelee()
	run(o, anim.stateOf(npc).windup - anim.cfg.lock / 2) -- la visée est figée
	o.px = 30 -- un pas de côté
	run(o, anim.cfg.lock + anim.cfg.leap)
	T.assertEqual(npc.strikes, 0, 'esquivé')
	T.assertNear(npc.x, 0, 0.01) -- il n'a pas suivi le joueur
	T.assertNear(npc.y, 34 - anim.cfg.lungeStop, 0.01) -- 34 px, moins lungeStop
	T.assertEqual(npc:performMelee(), false, 'à terre')
	T.assertTrue(anim.locked(npc))
	run(o, 0.5)
	T.assertTrue(not anim.locked(npc))
end)

T.test('bond : un marcheur en chasse se jette de loin ; ni tank ni boss', function()
	for _, case in ipairs({ { 'normal', true }, { 'sprinter', true }, { 'tank', false }, { 'spitter', false } }) do
		anim.reset({ quads = quads })
		local npc = zombie()
		near(npc, case[1], 0, 60)
		T.assertEqual(anim.locked(npc), case[2], case[1])
		npc:performMelee()
		T.assertEqual(anim.stateOf(npc).lunger == true, case[2], case[1])
	end
end)

T.test('silence pendant une morsure : les élans tombent et rien ne part', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	local o = near(npc)
	npc:performMelee()
	anim.quiet(0.5)
	T.assertEqual(npc:performMelee(), false)
	run(o, 0.4)
	T.assertEqual(npc.strikes, 0)
end)

T.test('garde-fou et reprise : plus d\'élan, de bond, de sonnerie ni de saut retenus', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	local o = near(npc)
	npc:performMelee()
	anim.stun(npc, 99, 0, 0)
	anim.vaultPose(npc, 'leap')
	anim.stun(npc, 99, 0, 0)
	T.assertTrue(anim.locked(npc))
	anim.release(npc)
	T.assertFalse(anim.locked(npc))
	run(o, 0.6)
	T.assertTrue(npc:performMelee(), 'il peut de nouveau frapper')
end)

T.test('élan : cadence courte, élan raccourci et cadence gardée ; boss plus long', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	npc.meleeTiming = { strike = { 0.65 }, damage = { 0.2 } }
	local st = anim.attach(npc, 'sprinter')
	npc:performMelee()
	-- 0,4 s de bras levés, plus le délai du jeu : le choc suit la détente, à la même date
	T.assertNear(st.windupSpan, 0.4 + 0.2 - anim.cfg.impact, 0.001)
	run(near(npc), 0.6)
	T.assertEqual(npc.strikes, 1)
	T.assertNear(npc.meleeDamageDelay, anim.cfg.impact, 0.001)
	local boss = zombie()
	boss.__dsBoss = true
	local b = anim.attach(boss, 'tank')
	boss:performMelee()
	T.assertNear(b.windupSpan, anim.cfg.bossWindup, 0.001)
end)

T.test('élan : grognement enregistré et arc au sol, retiré à la fin', function()
	anim.reset({ quads = quads })
	anim.cfg.marks = true -- arc au sol, désactivé par défaut
	local heard, lines, object = {}, 0, nil
	local old = { love, priorityRenderer, package.loaded['scripts/audio_director'] }
	package.loaded['scripts/audio_director'] = { playAt = function(name) heard[#heard + 1] = name end }
	_G.priorityRenderer = { add = function(_, o) object = o end, remove = function() object = nil end }
	_G.love = { graphics = { getColor = function() return 255, 255, 255, 255 end,
		getLineWidth = function() return 1 end, setLineWidth = function() end, setColor = function() end,
		line = function() lines = lines + 1 end } }
	local npc = zombie()
	local o = owner({ actor = npc, category = 'tank' })
	anim.update(o, 0.05)
	npc:performMelee()
	anim.update(o, 0.05)
	T.assertEqual(heard[1], 'ds_external_growl_tank')
	object.draw()
	T.assertEqual(lines, 2)
	run(o, 1)
	lines = 0
	object.draw()
	T.assertEqual(lines, 0)
	npc.meleeCooldown = 0
	npc:performMelee()
	anim.update(o, 0.05)
	o.zombies = {} -- abattu et retiré de la horde en plein élan
	anim.update(o, 0.05)
	object.draw()
	T.assertEqual(lines, 0)
	anim.reset()
	anim.cfg.marks = false
	T.assertEqual(object, nil)
	_G.love, _G.priorityRenderer, package.loaded['scripts/audio_director'] = old[1], old[2], old[3]
end)

T.test('élan : zombie créé après la boucle, relevé, ou amputé', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	local close = owner({ actor = zombie(), category = 'normal' })
	close.getPlayerPos = function() return 0, 40 end
	anim.update(close, 0.05)
	T.assertTrue(anim.prepare(npc, 'normal'))
	npc:performMelee()
	T.assertEqual(npc.strikes, 0, 'converti ou apparu : élan dès la première image')
	-- relevé entre deux images : l'élan joue aussi
	local up = zombie()
	local o = owner({ actor = up, category = 'normal' })
	up.dead = true
	anim.update(o, 0.05)
	up.dead = false
	up:performMelee()
	T.assertEqual(up.strikes, 0)
	-- amputé : pas d'enveloppe de dessin, mais l'élan
	local maimed = zombie()
	maimed.__dsMaim = 'armL'
	local original = maimed.avatar.advanceAnimations
	o = owner({ actor = maimed, category = 'normal' })
	o.getPlayerPos = function() return 0, 40 end
	anim.update(o, 0.05)
	T.assertTrue(maimed.avatar.advanceAnimations == original)
	maimed:performMelee()
	T.assertEqual(maimed.strikes, 0)
	run(o, 0.75)
	T.assertEqual(maimed.strikes, 1)
end)

T.test('élan : un zombie abattu ne frappe plus ; mode arrêté, coup du jeu rendu', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	local o = owner({ actor = npc, category = 'normal' })
	anim.update(o, 0.05)
	npc:performMelee()
	npc.dead = true
	run(o, 1)
	T.assertEqual(npc.strikes, 0)
	npc.dead = false
	anim.update(o, 0.05)
	anim.reset()
	npc:performMelee()
	T.assertEqual(npc.strikes, 1)
end)

T.test('porte ou tourelle : coup immédiat', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	anim.update(owner({ actor = npc, category = 'normal' }), 0.05)
	npc:performMelee('immediate')
	T.assertEqual(npc.strikes, 1)
end)

T.test('planche sans poses : ni dessin enveloppé ni coup retardé', function()
	anim.reset({ quads = {} })
	local npc = zombie()
	T.assertEqual(anim.attach(npc, 'normal'), nil)
	npc:performMelee()
	T.assertEqual(npc.strikes, 1)
end)

T.test('réveil : ni sursaut ni temps d\'arrêt, la démarche tout de suite', function()
	anim.reset({ quads = quads })
	local npc, draw = zombie()
	local z = { actor = npc, category = 'normal', dormant = true }
	local o = owner(z)
	anim.update(o, 0.05)
	draw(0)
	z.dormant = false
	anim.update(o, 0.05)
	T.assertTrue(draw(0)[1]:find('pose_gait'), draw(0)[1])
	T.assertTrue(not anim.locked(npc))
end)

T.test('explosif : il tremble de plus en plus fort à mesure qu il va éclater', function()
	local function reach(left)
		anim.reset({ quads = quads })
		local npc, draw = zombie()
		local entry = { fuse = 3.6 }
		local o = owner({ actor = npc, category = 'exploder' },
			{ exploder = { getState = function() return { entries = { [npc] = entry } } end } })
		anim.update(o, 0.05)
		entry.fuse = left
		local most = 0
		for _ = 1, 40 do
			anim.update(o, 0.017)
			most = math.max(most, math.abs(draw()[3] - 100))
		end
		return most
	end
	local early, late = reach(3.4), reach(0.1)
	T.assertTrue(early < 0.8, 'à peine au début : ' .. early)
	T.assertTrue(late > 1.6 and late < 2.1, 'nettement à la fin : ' .. late)
end)

T.test('explosif touché par une balle : il tremble selon son avancement, pas selon le temps restant', function()
	local function most(progress)
		anim.reset({ quads = quads })
		local npc, draw = zombie()
		local entry = { fuse = 2, progress = progress }
		local o = owner({ actor = npc, category = 'exploder' },
			{ exploder = { getState = function() return { entries = { [npc] = entry } } end } })
		local far = 0
		for _ = 1, 40 do
			anim.update(o, 0.017)
			far = math.max(far, math.abs(draw()[3] - 100))
		end
		return far
	end
	T.assertTrue(most(0.05) < 0.8)
	T.assertTrue(most(0.95) > 1.6, 'mèche déjà avancée : il ne se calme pas')
end)

T.test('annonces : cracheur, explosif et hurleur avant leur action', function()
	local function module(field, npc, entry)
		local state = { [field] = { [npc] = entry } }
		return { getState = function() return state end }
	end
	anim.reset({ quads = quads })
	local npc, draw = zombie()
	local entry = { windup = 0.6 }
	local o = owner({ actor = npc, category = 'spitter' }, { spitter = module('spitters', npc, entry) })
	anim.update(o, 0.05)
	T.assertEqual(draw()[1], 'pose_tell_1')
	entry.windup = 0.05
	anim.update(o, 0.05)
	T.assertEqual(draw()[1], 'pose_tell_3')
	entry.windup = nil
	anim.update(o, 0.05)
	T.assertEqual(draw()[1], 'pose_tell_4') -- le lâcher
	run(o, 0.5)
	T.assertTrue(draw()[1]:find('pose_gait'))

	anim.reset({ quads = quads })
	npc, draw = zombie()
	entry = { fuse = 1.0 }
	o = owner({ actor = npc, category = 'exploder' }, { exploder = module('entries', npc, entry) })
	anim.update(o, 0.05)
	T.assertTrue(draw()[1]:find('pose_tell'))
	entry.fuse = 0.1
	anim.update(o, 0.05)
	T.assertEqual(draw()[1], 'pose_tell_4')

	anim.reset({ quads = quads })
	npc, draw = zombie()
	entry = { windup = 1.0 }
	o = owner({ actor = npc, category = 'screamer' }, { screamer = module('entries', npc, entry) })
	anim.update(o, 0.05)
	T.assertEqual(draw()[1], 'pose_tell_1')
	entry.windup, entry.scream = nil, 0.1
	anim.update(o, 0.05)
	T.assertTrue(draw()[1] == 'pose_tell_3' or draw()[1] == 'pose_tell_4')
end)

T.test('lanceur : sa pose remplace l\'image du jeu, manchot tant que le bras manque', function()
	anim.reset({ quads = quads })
	local npc, draw, torso = zombie()
	local entry, arm, shot = { windup = 0.6 }, nil, 'arm'
	local module = { getState = function() return { spitters = { [npc] = entry } } end,
		armState = function() return arm, shot end }
	local o = owner({ actor = npc, category = 'spitter' }, { spitter = module })
	local function shown()
		anim.update(o, 0.05)
		local last, calls = draw()
		T.assertEqual(#calls, 1, 'les bras du jeu ne sont pas dessinés dessous')
		T.assertEqual(torso.curFrame, 'jeu')
		return last[1]
	end
	T.assertEqual(shown(), 'pose_fung_1')
	entry.windup = 0.05
	T.advancing(torso)
	T.assertEqual(shown(), 'pose_fung_3', 'image du jeu qui change')
	-- le geste du bras impose ses propres temps
	for pose = 1, 3 do
		entry.windup, entry.tell = 1.6 - pose * 0.4, pose
		T.assertEqual(shown(), 'pose_fung_' .. pose)
	end
	entry.windup, entry.tell = 0.05, 3
	T.assertEqual(shown(), 'pose_fung_3')
	entry.windup, entry.tell, arm = nil, nil, 'gone'
	T.assertEqual(shown(), 'pose_fung_4')
	run(o, 0.5)
	T.assertTrue(shown():find('pose_maim_1[0-3]'), 'marche sans bras droit')
	entry.windup, shot = 0.6, 'bunch'
	T.assertEqual(shown(), 'pose_fung_8')
	entry.windup = nil
	run(o, 0.5)
	arm = 2
	T.assertEqual(shown(), 'pose_fung_12')
end)

T.test('annonces : un boss qui s\'apprête à agir', function()
	anim.reset({ quads = quads })
	local npc, draw = zombie()
	local z = { actor = npc, category = 'tank' }
	local b = { z = z, phase = 'crouch', t = 0.8 }
	anim.update(owner(z, { boss = { active = { b } } }), 0.05)
	T.assertTrue(draw()[1]:find('pose_tell'))
end)

T.test('repos : lent et continu ; la tête passe par le milieu, ni spasme ni pas de côté', function()
	anim.reset({ quads = quads })
	local npc, draw, torso = zombie()
	torso.images = { baseSpriteName = 'unarmed_idle_' }
	npc.id = 'goon_idle'
	local o = owner({ actor = npc, category = 'normal' })
	local seen, turns, changes, previous, rot = {}, {}, {}, nil, nil
	for i = 1, 800 do
		anim.update(o, 0.05)
		local last = draw(0)
		local name = last[1]
		seen[name], turns[math.floor(last[5] * 100)] = true, true
		T.assertNear(last[3], 100, 0.001)
		T.assertNear(last[4], 100, 0.001)
		if rot then T.assertTrue(math.abs(last[5] - rot) < 0.012, 'à-coup de rotation') end
		rot = last[5]
		if previous and name ~= previous then
			changes[#changes + 1] = { i, previous }
			if name == 'pose_idle_5' then T.assertTrue(previous == 'pose_idle_3', previous) end
			if name == 'pose_idle_6' then T.assertTrue(previous == 'pose_idle_4', previous) end
		end
		previous = name
	end
	T.assertTrue(seen.pose_idle_1 and seen.pose_idle_2 and seen.pose_idle_5 and seen.pose_idle_6)
	-- une tête tournée reste au moins 0,3 s (la respiration peut finir juste avant qu'elle parte)
	for i = 2, #changes do
		local shown = changes[i][2]
		if shown ~= 'pose_idle_1' and shown ~= 'pose_idle_2' then
			T.assertTrue(changes[i][1] - changes[i - 1][1] >= 6, 'image qui clignote : ' .. shown)
		end
	end
	T.assertTrue(#changes < 50, 'trop de changements en 40 s : ' .. #changes)
	local count = 0
	for _ in pairs(turns) do count = count + 1 end
	T.assertTrue(count > 5, 'balancement')
	T.assertTrue(npc.updated > 0 and npc.updated <= 410, 'dessins demandés : ' .. npc.updated)
end)

T.test('porte : bras armés puis abattus à deux mains, aussi devant le coup du jeu', function()
	anim.reset({ quads = quads })
	local npc, draw, torso = zombie()
	torso.images = { baseSpriteName = 'unarmed_melee_' }
	local state = { time = 10, live = {} }
	local o = owner({ actor = npc, category = 'normal' }, { barricade = { getState = function() return state end } })
	anim.update(o, 0.05)
	local _, calls = draw()
	T.assertEqual(#calls, 1, 'coup du jeu sans élan en cours : image du jeu')
	local entry = { npc = npc, landAt = 10.15 }
	state.live = { { attackers = { [npc] = entry } } }
	local function at(t) state.time = t anim.update(o, 0.05) return draw()[1] end
	T.assertEqual(at(10.05), 'pose_bang_1')
	T.assertEqual(at(10.2), 'pose_bang_3')
	entry.landAt = nil
	T.assertEqual(at(10.4), 'pose_bang_2')
	T.assertEqual(at(10.9), 'pose_bang_1')
	T.assertEqual(at(12), 'jeu')
	entry.landAt = 12.1
	at(12.15)
	state.live = {} -- porte cédée
	T.assertEqual(at(12.2), 'jeu')
end)

T.test('épaule contre une porte, coup sur place : l\'image avance vite, jamais d\'un bond', function()
	local dt = 1 / 112
	-- @return le plus grand déplacement de l'image du corps entre deux images de jeu, et en tout
	local function follow(o, draw, seconds, each)
		local worst, low, high, last = 0, math.huge, -math.huge, nil
		for i = 1, math.floor(seconds / dt) do
			if each then each(i * dt) end
			anim.update(o, dt)
			local _, calls = draw()
			local y = calls[1][4]
			if last then worst = math.max(worst, math.abs(y - last)) end
			last, low, high = y, math.min(low, y), math.max(high, y)
		end
		return worst, high - low
	end
	anim.reset({ quads = quads })
	local npc, draw = zombie()
	local door = { x = 0, y = 40, width = 48, body = { getAngle = function() return 0 end } }
	local entry = { npc = npc, landAt = 10.6, heavy = true }
	local state = { time = 10, live = { { door = door, attackers = { [npc] = entry } } } }
	local o = owner({ actor = npc, category = 'normal' }, { barricade = { getState = function() return state end } })
	local worst, reach = follow(o, draw, 1.4, function(t) state.time = 10 + t end)
	T.assertTrue(worst < 4.5, 'épaule : ' .. worst .. ' px en une image')
	T.assertTrue(reach > 18, 'l\'élan garde son ampleur : ' .. reach)
	anim.reset({ quads = quads })
	npc, draw = zombie()
	o = near(npc, 'tank')
	npc:performMelee()
	worst, reach = follow(o, draw, 1.5)
	T.assertTrue(worst < 4.5, 'coup : ' .. worst .. ' px en une image')
	T.assertTrue(reach > 6, 'coup : ' .. reach)
end)

T.test('porte : élan du dessin vers la porte, sans entrer dans le panneau', function()
	for _, case in ipairs({ { gap = 30, hit = 7 }, { gap = 19, hit = 3 }, { gap = 12, hit = 0 } }) do
		anim.reset({ quads = quads })
		local npc, draw = zombie()
		local x, y = npc:getCenter()
		-- porte horizontale au sud du zombie
		local door = { x = x, y = y + case.gap, width = 48, body = { getAngle = function() return 0 end } }
		local entry = { npc = npc, landAt = 10 }
		local state = { time = 9.9, live = { { door = door, attackers = { [npc] = entry } } } }
		local o = owner({ actor = npc, category = 'normal' },
			{ barricade = { getState = function() return state end } })
		local function at(t) state.time = t anim.update(o, 0.05) local _, calls = draw() return calls[1] end
		local back = at(9.95)
		entry.landAt = nil
		local rest, slam = at(10.3), at(10.05)
		T.assertTrue(math.abs((rest[4] - back[4]) - 4) < 0.01, 'retrait bras armés')
		T.assertTrue(math.abs((slam[4] - rest[4]) - case.hit) < 1.01, 'élan borné à ' .. case.gap .. ' px')
	end
end)

T.test('festin : un zombie calme près d\'un mort, jusqu\'à ce qu\'il repère le joueur', function()
	anim.reset({ quads = quads })
	local npc, draw, torso = zombie()
	torso.images = { baseSpriteName = 'unarmed_idle_' }
	npc.id = 'goon_idle'
	local z = { actor = npc, category = 'normal', senses = true }
	local body = { class = 'map_decor', quad = 'merc_death_1_15', getCenter = function() return 30, 0 end }
	local o = owner(z, { currentWorldObj = { objects = { body } } })
	run(o, 1)
	local last = draw(0)
	T.assertTrue(last[1]:find('pose_feast'), last[1])
	T.assertNear(last[5], math.pi / 2, 0.001) -- tourné vers le mort
	T.assertNear(last[3], 100, 0.001) -- le dessin reste sur l'acteur, qui est la cible des tirs
	T.assertNear(last[4], 100, 0.001)
	z.senses = nil -- il a vu le joueur
	anim.update(o, 0.05)
	T.assertTrue(not anim.locked(npc), 'dérangé en plein repas : il se jette aussitôt')
	T.assertTrue(npc:performMelee() ~= false)
	T.assertTrue(not draw(0)[1]:find('pose_feast'), draw(0)[1])
end)

T.test('festin : centre du dessin = centre de l\'acteur, c\'est l\'acteur qui approche', function()
	anim.reset({ quads = quads })
	local npc, draw, torso = zombie()
	torso.images = { baseSpriteName = 'unarmed_idle_' }
	npc.id, npc.x, npc.y = 'goon_idle', 0, 0
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(x, y) self.x, self.y = x, y end
	function npc:setVelocity() end
	local o = owner({ actor = npc, category = 'normal', dormant = true },
		{ trip = { corpses = { { x = 30, y = 0 } } } })
	for _ = 1, 60 do
		anim.update(o, 0.05)
		local last = draw(0)
		T.assertNear(last[3], 100, 0.001)
		T.assertNear(last[4], 100, 0.001)
	end
	T.assertTrue(anim.stateOf(npc).feast, 'approcher n\'interrompt pas le repas')
	T.assertNear(npc.x, 11, 0.2) -- à 19 px du mort
	T.assertNear(npc.y, 0, 0.001)
	-- un mur entre lui et sa place : il mange d'où il est
	local clear = anim.clearLine
	anim.clearLine = function() return false end
	npc.x = 0
	anim.reset({ quads = quads })
	run(o, 2)
	anim.clearLine = clear
	T.assertEqual(npc.x, 0)
end)

T.test('festin : mort tombé en jeu ; ni trop loin ni en marchant', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	npc.id = 'goon_idle'
	local corpses = { { x = 200, y = 0 } }
	local o = owner({ actor = npc, category = 'normal', dormant = true }, { trip = { corpses = corpses } })
	run(o, 1)
	T.assertEqual(anim.stateOf(npc).feast, nil, 'trop loin')
	corpses[#corpses + 1] = { x = 0, y = 20 }
	run(o, 1)
	T.assertTrue(anim.stateOf(npc).feast)
	local x = 0
	npc.getCenter = function() x = x + 3 return x, 0 end
	anim.update(o, 0.05)
	T.assertEqual(anim.stateOf(npc).feast, nil, 'il marche')
end)

T.test('bond : jamais deux fois de suite, le coup suivant est sur place', function()
	anim.reset({ quads = quads })
	local npc = zombie()
	local o = owner({ actor = npc, category = 'normal' }, { getPlayerPos = function() return 0, 30 end })
	anim.update(o, 0.05)
	local lunged = {}
	for i = 1, 4 do
		npc.meleeCooldown = 0
		T.assertTrue(npc:performMelee())
		lunged[i] = anim.stateOf(npc).lunger and 'bond' or 'place'
		run(o, 8) -- bien au-delà de la recharge
	end
	T.assertEqual(table.concat(lunged, ' '), 'bond place bond place')
end)

T.test('bond : une attaque parmi d\'autres, avec recharge, et pas toute la horde ensemble', function()
	anim.reset({ quads = quads })
	anim.random = function() return 0.99 end
	local npc = zombie()
	local o = owner({ actor = npc, category = 'normal' }, { getPlayerPos = function() return 0, 30 end })
	anim.update(o, 0.05)
	T.assertTrue(npc:performMelee())
	T.assertTrue(not anim.stateOf(npc).lunger, 'tirage perdu : sur place')
	anim.reset({ quads = quads })
	anim.random = function() return 0 end
	local a, b = zombie(), zombie()
	local both = { zombies = { { actor = a, category = 'normal' }, { actor = b, category = 'normal' } },
		isDormantZombie = o.isDormantZombie, getPlayerPos = o.getPlayerPos }
	anim.update(both, 0.05)
	a:performMelee()
	b:performMelee()
	T.assertTrue(anim.stateOf(a).lunger)
	T.assertTrue(not anim.stateOf(b).lunger, 'collé au premier bond : sur place')
	run(both, 2) -- après l'écart de la horde
	b.meleeCooldown = 0
	b:performMelee()
	T.assertTrue(anim.stateOf(b).lunger)
end)

T.test('balle reçue debout : recul en trois images, puis la démarche', function()
	anim.reset({ quads = quads })
	local npc, draw = zombie()
	local o = owner({ actor = npc, category = 'normal' })
	anim.update(o, 0.05)
	draw(0)
	anim.stun(npc, 0.8, 0, 0)
	anim.update(o, 0.05)
	T.assertEqual(draw()[1], 'pose_hit_1')
	run(o, 0.1)
	T.assertEqual(draw()[1], 'pose_hit_2')
	run(o, 0.2)
	T.assertEqual(draw()[1], 'pose_hit_3')
	run(o, 0.2)
	T.assertTrue(draw()[1]:find('pose_gait'), draw()[1])
end)

T.test('bond aux distances du jeu : il parcourt du chemin et suit le joueur qui recule', function()
	local saved = {}
	for key, value in pairs(real) do saved[key], anim.cfg[key] = anim.cfg[key], value end
	anim.reset({ quads = quads })
	local npc = zombie()
	local o = near(npc, 'normal', 0, 34) -- au contact : coup sur place, pas de bond
	npc:performMelee()
	T.assertTrue(not anim.stateOf(npc).lunger)
	anim.reset({ quads = quads })
	npc = zombie()
	o = near(npc, 'normal', 0, 70)
	npc:performMelee()
	T.assertTrue(anim.stateOf(npc).lunger)
	o.py = 110 -- le joueur recule pendant l'élan
	local last, moved = 0, 0
	for _ = 1, 40 do
		run(o, 0.05)
		if npc.y - last > 0.5 then moved = moved + 1 end
		last = npc.y
	end
	T.assertNear(npc.y, 110 - anim.cfg.lungeStop, 0.01)
	T.assertTrue(moved >= 4, 'un mouvement continu : ' .. moved)
	for key, value in pairs(saved) do anim.cfg[key] = value end
end)

T.test('porte attaquée : le dessin est coupé au milieu du battant', function()
	local anim = require('scripts/zombie_anim')
	local function door(angle) return { x = 200, y = 100, body = { getAngle = function() return angle end } } end
	local axis, at, side = anim.doorClip(door(math.pi / 2), 180, 100)
	T.assertEqual(axis, 'x') T.assertEqual(at, 200) T.assertEqual(side, -1)
	axis, at, side = anim.doorClip(door(0), 200, 130)
	T.assertEqual(axis, 'y') T.assertEqual(at, 100) T.assertEqual(side, 1)
	T.assertEqual(anim.doorClip(door(0.7), 180, 100), nil)
	T.assertEqual(anim.doorClip(door(0), 900, 100), nil)
end)

T.run()
