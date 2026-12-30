-- DEAD SIGNAL — le masque à gaz (scripts/gasmask.lua) : usure, effets, placement, barre de
-- vie masquée puis rendue, mort sans masque. Le jeu est imité.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local messages, sounds = {}, {}
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/hud'] = { message = function(text) messages[#messages + 1] = text end }
package.loaded['scripts/audio_director'] = { play = function(name) sounds[#sounds + 1] = name end }
local points = {}
package.loaded['scripts/global_mode'] = { reachablePoints = function(px, py, blocked)
	local out = {}
	for _, p in ipairs(points) do
		if not (blocked and blocked(p.x, p.y, 1)) then out[#out + 1] = p end
	end
	return out
end }
package.loaded['scripts/scavenge'] = { lockedDoors = function() return {} end,
	blocker = function() return function() return false end end }
local shown, attached, stopped = nil, 0, 0
package.loaded['scripts/gasmask_view'] = { set = function(m) shown = m end,
	attach = function() attached = attached + 1 end, stop = function() stopped = stopped + 1 end }
local scene = false
package.loaded['scripts/intro'] = { isOpen = function() return scene end }

local config = require('scripts/config')
local c = config.gasmask
local gasmask = require('scripts/gasmask')

actor = { DAMAGE_TYPE = { LETHAL = 'lethal' } }
local recoils = 0
camera = { addRecoil = function() recoils = recoils + 1 end }

local function newPlayer()
	local p = { health = 100, max = 100, x = 0, y = 0, facts = {} }
	local bar = { disabledRendering = false }
	function bar:disableRendering() self.disabledRendering = true end
	function bar:enableRendering() self.disabledRendering = false end
	local function element()
		local e = {}
		function e:disableRendering() self.disabledRendering = true end
		function e:enableRendering() self.disabledRendering = false end
		return e
	end
	p.hudFrame = element()
	p.hudFrame.healthDisplay = bar
	p.hudFrame.noiseDisplay, p.hudFrame.lightDisplay, p.hudFrame.weaponHUD = element(), element(), element()
	function p:getHealth() return self.health end
	function p:getMaxHealth() return self.max end
	function p:changeHealth(n) self.health = math.max(0, self.health + n) end
	function p:takeDamage(n, kind) self.health, self.killedBy = math.max(0, self.health - n), kind end
	function p:getViewAngle() return 0 end
	function p:setFact(k, v) self.facts[k] = v end
	return p
end

local player
getPlayerActor = function() return player end

local function newOwner(mode)
	local rng = T.makeRng(7)
	return { features = { zombie = true }, modeActive = true, mode = mode or 'global', rng = rng,
		getPlayerPos = function() return player.x, player.y end,
		isPlayerDead = function() return player.health <= 0 end }
end

local function grid(size, step)
	local out = {}
	for x = 0, size, step do
		for y = 0, size, step do out[#out + 1] = { x = x, y = y, d = math.floor((x + y) / 32) } end
	end
	return out
end

local function fresh(objects)
	gasmask.stop()
	player, messages, sounds, scene, shown = newPlayer(), {}, {}, false, nil
	points = grid(3000, 100)
	game = { worldObject = { objects = objects or {} } }
	return newOwner()
end

local function run(owner, seconds)
	for _ = 1, math.floor(seconds * 10 + 0.5) do gasmask.update(owner, 0.1) end
end

T.test('un coup fissure le masque, une petite perte non', function()
	local m = gasmask.newMask(c, true)
	T.assertFalse(m:hit(0.01), 'infection')
	T.assertEqual(m.integrity, 1)
	T.assertTrue(m:hit(0.25))
	T.assertNear(m.integrity, 1 - 0.25 * c.wearPerDamage)
end)

T.test('crescendo : rien, puis hallucinations, puis santé perdue de plus en plus vite', function()
	local m = gasmask.newMask(c, true)
	T.assertEqual(m:exposure(), 0)
	T.assertEqual(m:step(10), 0)
	m.integrity = 0.6
	T.assertTrue(m:exposure() > 0)
	T.assertEqual(m:drainRate(), 0)
	m.integrity = 0.25
	local slow = m:drainRate()
	m.integrity = 0.05
	T.assertTrue(slow > 0 and m:drainRate() > slow)
end)

T.test('sans masque : le délai de grâce, puis on étouffe', function()
	local m = gasmask.newMask(c, false)
	T.assertEqual(m:drainRate(), 0)
	m:step(c.grace - 1)
	T.assertEqual(m:drainRate(), 0)
	m:step(2)
	T.assertEqual(m:drainRate(), c.chokeShare)
	m:equip()
	T.assertEqual(m.grace, c.grace)
	T.assertEqual(m:drainRate(), 0)
end)

T.test('emplacements : à côté des morts d\'abord, espacés, jamais au départ', function()
	local anchors = gasmask.anchors({ { class = 'ds_h_corpse', x = 1500, y = 1500 },
		{ class = 'ammo_pickup', x = 2500, y = 300 }, { class = 'door', x = 10, y = 10 } })
	T.assertEqual(#anchors, 2)
	local spots = gasmask.plan(c, grid(3000, 40), anchors, { x = 0, y = 0 })
	T.assertTrue(#spots >= 4)
	local near = 0
	for i, s in ipairs(spots) do
		T.assertTrue(s.x ^ 2 + s.y ^ 2 >= c.startGap ^ 2)
		if (s.x - 1500) ^ 2 + (s.y - 1500) ^ 2 <= c.anchorRadius ^ 2 then near = near + 1 end
		for j = i + 1, #spots do
			T.assertTrue((s.x - spots[j].x) ^ 2 + (s.y - spots[j].y) ^ 2 >= c.spacing ^ 2)
		end
	end
	T.assertEqual(near, 1)
end)

T.test('mode zombie : barre de vie masquée, masques posés ; rendue à l\'arrêt', function()
	local owner = fresh()
	run(owner, 1)
	local bar = player.hudFrame.healthDisplay
	T.assertTrue(bar.disabledRendering)
	for _, part in ipairs({ 'noiseDisplay', 'lightDisplay', 'weaponHUD' }) do
		T.assertTrue(player.hudFrame[part].disabledRendering, part)
	end
	T.assertTrue(player.hudFrame.disabledRendering, 'le cadre')
	T.assertTrue(#gasmask.getState().spots > 0)
	T.assertTrue(shown ~= nil and attached > 0)
	T.assertEqual(shown.integrity, 1)
	gasmask.stop()
	T.assertFalse(bar.disabledRendering)
end)

T.test('hors mode zombie : rien n\'est touché', function()
	local owner = fresh()
	owner.features.zombie = false
	run(owner, 1)
	T.assertFalse(player.hudFrame.healthDisplay.disabledRendering)
	T.assertTrue(gasmask.getState() == nil)
end)

T.test('les coups du jeu abîment le masque, lus sur la santé', function()
	local owner = fresh()
	run(owner, 1)
	player.health = player.health - 30
	run(owner, 0.1)
	T.assertNear(shown.integrity, 1 - 0.3 * c.wearPerDamage)
	T.assertNear(player.facts.ds_mask, shown.integrity)
end)

T.test('un masque se prend avec la touche d\'interaction, s\'il vaut mieux que le sien', function()
	local owner = fresh()
	run(owner, 1)
	local state = gasmask.getState()
	local spot = state.spots[1]
	local before = #state.spots
	player.x, player.y = spot.x, spot.y
	run(owner, 0.1)
	T.assertFalse(gasmask.interact(), 'masque intact : rien à proposer')
	state.mask.integrity = 0.3
	run(owner, 0.5)
	T.assertEqual(#state.spots, before, 'en passant dessus, rien ne se passe')
	T.assertEqual(state.offer, spot)
	T.assertTrue(gasmask.interact())
	run(owner, 0.1)
	T.assertEqual(state.mask.integrity, 1)
	T.assertEqual(#state.spots, before - 1)
	gasmask.onEvent(owner, { type = 'intermission_start' })
	player.x, player.y = 0, 0
	gasmask.onEvent(owner, { type = 'intermission_start' })
	T.assertEqual(#state.spots, before, 'reposé à l\'accalmie')
end)

T.test('plus de masque à portée : un secours est posé, même sans case dégagée', function()
	local owner = fresh()
	run(owner, 1)
	local state = gasmask.getState()
	state.spots = {}
	state.mask.integrity = 0
	T.assertTrue(gasmask.ensureNearby(owner))
	local s = state.spots[1]
	local d = math.sqrt(s.x ^ 2 + s.y ^ 2)
	T.assertTrue(d >= c.safety.minDist and d <= c.safety.maxDist, tostring(d))
	T.assertFalse(gasmask.ensureNearby(owner), 'un seul tant qu\'il est là')
	state.spots, points = {}, {}
	T.assertTrue(gasmask.ensureNearby(owner))
end)

T.test('sans masque, on meurt après le délai, par la mort « gaz » du jeu', function()
	local owner = fresh()
	run(owner, 1)
	gasmask.getState().mask.integrity = 0
	points = {}
	gasmask.getState().spots = {}
	player.x = 5000
	gasmask.getState().spots = { { x = 0, y = 9000 } }
	run(owner, c.grace - 1)
	T.assertEqual(player.health, 100)
	T.assertTrue(shown.arrow ~= nil)
	run(owner, 30)
	T.assertEqual(player.health, 0)
	T.assertEqual(player.killedBy, 'lethal')
end)

T.test('cinématique : ni compte à rebours ni perte', function()
	local owner = fresh()
	run(owner, 1)
	gasmask.getState().mask.integrity = 0
	scene = true
	run(owner, 60)
	T.assertEqual(player.health, 100)
	T.assertEqual(gasmask.getState().mask.grace, c.grace)
end)

T.test('masque très abîmé : la visée tremble, voix et silhouettes', function()
	local owner = fresh()
	run(owner, 1)
	gasmask.getState().mask.integrity = 0.1
	player.max, player.health = 10000, 10000
	recoils = 0
	run(owner, 40)
	T.assertTrue(recoils > 0, 'tremblement')
	T.assertTrue(#sounds > 0, 'voix')
	T.assertTrue(player.health < 10000, 'santé')
end)

T.test('reprise d\'une sauvegarde : le masque garde ses fissures', function()
	local owner = fresh()
	owner.keptFact = function(_, name) return name == 'ds_mask' and 0.4 or nil end
	run(owner, 0.2)
	T.assertNear(shown.integrity, 0.4)
end)

T.test('courir avec un masque fêlé consume l\'air ; marcher le refait ; intact, rien', function()
	local m = gasmask.newMask(require('scripts/config').gasmask)
	m:breathe(10, true)
	T.assertEqual(m.air, 1)
	m.integrity = 0.5
	m:breathe(5, true)
	T.assertTrue(m.air < 0.75 and m.air > 0.65)
	m:breathe(20, true)
	T.assertEqual(m.air, 0)
	T.assertTrue(m:drainRate() > 0, 'à bout d\'air, la santé baisse')
	m:breathe(10, false)
	T.assertTrue(m.air > 0.5 and m:drainRate() == 0)
end)

T.test('sang sur le verre : près du mort, hors du centre, puis effacé', function()
	local blood = require('scripts/visor_blood')
	local list = {}
	blood.add(list, 0, 1, 0, function() return 0.5 end)
	T.assertTrue(#list >= 2)
	for _, s in ipairs(list) do T.assertTrue(s.x * s.x + s.y * s.y >= 0.2) end
	T.assertEqual(#blood.bytes(list[1]), blood.W * blood.H * 4)
	local d = list[1].drips[1]
	T.assertTrue(d ~= nil, 'le sang coule')
	local last = 0
	for i = 0, 100 do
		local run = blood.run(d, i * 0.1)
		T.assertTrue(run >= last, 'la goutte ne remonte jamais')
		last = run
	end
	T.assertNear(last, d.length)
	T.assertEqual(blood.run(d, 0), 0)
	T.assertEqual(blood.alpha(1), 1)
	T.assertTrue(blood.alpha(8) > 0 and blood.alpha(8) < 1)
	blood.prune(list, 60)
	T.assertEqual(#list, 0)
end)

T.test('le filtre s\'use avec le temps, plus vite en courant ou masque fêlé', function()
	local f = c.filter
	local m = gasmask.newMask(c, true)
	m:breathe(f.life / 2, false)
	T.assertNear(m.filter, 0.5)
	m:refilter()
	m:breathe(10, true)
	T.assertNear(1 - m.filter, 10 * f.runFactor / f.life)
	m:refilter()
	m.integrity = 0.5
	m:breathe(10, false)
	T.assertNear(1 - m.filter, 10 * (1 + (f.crackFactor - 1) * 0.5) / f.life)
	local none = gasmask.newMask(c, false)
	none:breathe(100, true)
	T.assertEqual(none.filter, 1, 'sans masque')
end)

T.test('filtre saturé : l\'air fond, puis la santé, lentement ; un neuf rend tout', function()
	local f = c.filter
	local m = gasmask.newMask(c, true)
	m.filter = 0
	m:breathe(f.choke / 2, false)
	T.assertNear(m.air, 0.5)
	T.assertEqual(m:drainRate(), 0)
	m:breathe(f.choke, false)
	T.assertEqual(m.air, 0)
	T.assertEqual(m:drainRate(), f.drain)
	m:refilter()
	T.assertEqual(m.air, 1)
	T.assertEqual(m:drainRate(), 0)
end)

T.test('filtres posés, proposés à portée, pris par la touche d\'interaction du jeu', function()
	local asked, killed = 0, 0
	local original = function() asked = asked + 1 return false end
	objectSelector = { attemptInteract = original }
	keyBinding = { COMMANDS = { INTERACT = 'interact' } }
	playerActor = { UI_PROMPTS_DEPTH = 1 }
	local prompt
	gui = { create = function()
		prompt = { setCommand = function(p, c_) p.command = c_ end, setText = function(p, t) p.text = t end,
			addDepth = function() end, setCenterObject = function(p, o) p.at = o end,
			kill = function() killed = killed + 1 end }
		return prompt
	end }
	local owner = fresh()
	game.addHUDElement = function() end
	run(owner, 1)
	local state = gasmask.getState()
	T.assertTrue(#state.filters > 0, 'posés')
	for _, a in ipairs(state.filters) do
		for _, b in ipairs(state.spots) do
			T.assertTrue((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 >= c.filter.maskGap ^ 2, 'pas sur un masque')
		end
	end
	local spot, before = state.filters[1], #state.filters
	player.x, player.y = spot.x + 10, spot.y
	run(owner, 0.2)
	T.assertTrue(prompt == nil, 'filtre neuf : rien à proposer')
	objectSelector:attemptInteract(player)
	T.assertEqual(asked, 1)
	state.mask.filter, state.mask.air = 0.1, 0.4
	run(owner, 0.2)
	T.assertEqual(prompt.command, 'interact')
	T.assertEqual(prompt.at, spot)
	objectSelector:attemptInteract(player, 2)
	T.assertEqual(#state.filters, before, 'molette : au jeu')
	T.assertTrue(objectSelector:attemptInteract(player))
	T.assertEqual(state.mask.filter, 1)
	T.assertEqual(state.mask.air, 1)
	T.assertEqual(prompt.text, 'Change filter')
	T.assertEqual(#state.filters, before - 1)
	-- un masque : la même touche, un autre mot
	for i, words in ipairs({ 'Change mask', 'Put on the mask' }) do
		local at = state.spots[1]
		player.x, player.y = at.x, at.y + 20
		state.mask.integrity = i == 1 and 0.6 or 0
		run(owner, 1.5)
		T.assertEqual(prompt.text, words)
		T.assertEqual(prompt.at, at)
		T.assertTrue(objectSelector:attemptInteract(player))
		run(owner, 0.1)
		T.assertEqual(state.mask.integrity, 1)
	end
	T.assertTrue(killed > 0, 'invite retirée')
	run(owner, 0.1)
	T.assertTrue(player.facts.ds_filter > 0.99, 'gardé par la sauvegarde')
	gasmask.stop()
	T.assertEqual(objectSelector.attemptInteract, original)
	objectSelector, keyBinding, playerActor, gui = nil, nil, nil, nil
end)

T.test('un filtre reste à portée quand le sien s\'épuise ; messages sobres', function()
	local owner = fresh()
	run(owner, 1)
	local state = gasmask.getState()
	state.filters = {}
	T.assertFalse(gasmask.ensureFilter(owner), 'filtre encore bon')
	state.mask.filter = 0.2
	run(owner, 3)
	T.assertEqual(#state.filters, 1)
	T.assertTrue(shown.arrow ~= nil)
	state.mask.filter = 0
	run(owner, 3)
	T.assertEqual(#messages, 2, table.concat(messages, ' / '))
	run(owner, 30)
	T.assertEqual(player.health, 100, 'encore le temps')
	T.assertEqual(#messages, 2, 'pas de rappel')
end)

T.run()
