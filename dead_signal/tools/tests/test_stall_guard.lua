-- DEAD SIGNAL — garde-fou des zombies figés (scripts/stall_guard.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local traces = {}
package.loaded['scripts/log'] = { write = function(m) traces[#traces + 1] = m end }
local anim = {} -- [npc] = état d'animation imité
package.loaded['scripts/zombie_anim'] = {
	stateOf = function(npc) return anim[npc] end,
	release = function(npc) anim[npc] = {} end,
}
local guard = require('scripts/stall_guard')

local function zombie(x)
	local npc = { x = x or 40, y = 0, state = 'goon_alert', meleeCooldown = 0, moveSpeed = 80,
		pathUseDelay = 0, paths = 0 }
	function npc:getCenter() return self.x, self.y end
	function npc:getState() return { id = self.state } end
	function npc:getStateObject(id) return { id = id } end
	function npc:setState(s) self.state = s.id end
	function npc:isDead() return self.dead == true end
	function npc:setPathUseDelay(v) self.pathUseDelay = v end
	function npc:cancelPathfind() end
	function npc:setTargetPos() self.paths = self.paths + 1 end
	return npc
end

local function scene(npc)
	npc = npc or zombie()
	traces, anim = {}, {}
	local z = { actor = npc, category = 'normal' }
	local woken = {}
	local owner = { zombies = { z }, gameTime = 0, px = 0, chased = 0,
		horde = { zombies = { [npc] = { awake = false } },
			hearStimulus = function(self, id) self.zombies[id].awake = true end } }
	function owner:getPlayerPos() return self.px, 0 end
	function owner:isDormantZombie(e) return e.dormant == true or e.senses == true end
	function owner:isZombieBusy() return self.busy == true end
	function owner:reassertDirectChase(_, _, _, force) if force then self.chased = self.chased + 1 end end
	return owner, npc, z
end

local function play(owner, seconds, each)
	for _ = 1, math.floor(seconds / 0.1 + 0.5) do
		if each then each() end
		owner.gameTime = owner.gameTime + 0.1
		guard.update(owner, 0.1)
	end
	T.assertFalse(owner.stallFailed, traces[#traces])
end

T.test('figé devant le joueur : remis en route une fois, avec la trace de son état', function()
	local owner, npc = scene()
	play(owner, 2.5)
	T.assertEqual(owner.chased, 0, 'pas avant le délai')
	play(owner, 2)
	T.assertEqual(owner.chased, 1)
	T.assertEqual(#traces, 1)
	T.assertTrue(traces[1]:find('etat=goon_alert', 1, true) and traces[1]:find('eveille=false', 1, true))
	T.assertTrue(npc.paths >= 1)
end)

T.test('chaque verrou oublié est levé : sommeil, horde, élan, sonnerie, saut, délais', function()
	local owner, npc = scene()
	npc.__dsDormant, npc.__dsSenses, npc.__dsDirectChase = true, true, {}
	npc.pathUseDelay, npc.meleeCooldown = 999, 999
	anim[npc] = { stun = 99, lunger = true, vault = 'leap' }
	play(owner, 4)
	T.assertFalse(npc.__dsDormant)
	T.assertFalse(npc.__dsSenses)
	T.assertTrue(owner.horde.zombies[npc].awake)
	T.assertEqual(npc.pathUseDelay, 0)
	T.assertEqual(npc.meleeCooldown, 0)
	T.assertEqual(anim[npc].stun, nil)
	T.assertEqual(anim[npc].lunger, nil)
end)

T.test('état abandonné en route (changement d\'état) : retour à la chasse', function()
	local owner, npc = scene()
	npc.state = 'goon_look_around'
	play(owner, 4)
	T.assertEqual(npc.state, 'goon_alert')
end)

T.test('il bouge, frappe ou arme un coup : on n\'y touche pas', function()
	local owner, npc = scene()
	play(owner, 8, function() npc.x = npc.x == 40 and 50 or 40 end)
	T.assertEqual(owner.chased, 0)
	owner, npc = scene()
	play(owner, 8, function() npc.meleeCooldown = (npc.meleeCooldown + 0.1) % 1.2 end)
	T.assertEqual(owner.chased, 0)
	owner, npc = scene()
	anim[npc] = { windup = 0.3 }
	play(owner, 8)
	T.assertEqual(owner.chased, 0)
end)

T.test('immobilité voulue, loin, mort, à terre, pause : on n\'y touche pas', function()
	for name, set in pairs({
		endormi = function(_, _, z) z.dormant = true end,
		aguets = function(_, _, z) z.senses = true end,
		loin = function(o) o.px = 2000 end,
		mort = function(_, n) n.dead = true end,
		aTerre = function(_, n) n.state = 'goon_combat_tripped' end,
		hurleur = function(o) o.screamer = { isBusy = function() return true end } end,
		porte = function(o) o.barricade = { isHolding = function() return true end } end,
		tourelle = function(_, _, z) z.turretTarget = { x = 0, y = 0 } end,
		mortDuJoueur = function(o) o.playerDead = true end,
		abri = function(o) o.sheltered = true end,
	}) do
		local owner, npc, z = scene()
		set(owner, npc, z)
		play(owner, 8)
		T.assertEqual(owner.chased, 0, name)
	end
	local owner = scene()
	for _ = 1, 100 do guard.update(owner, 0) end
	T.assertEqual(owner.chased, 0)
end)

T.test('après chaque interruption (dégât, éloignement, abri, reprise), il repart', function()
	for name, pair in pairs({
		degat = { function(_, n) n.state = 'goon_dizzy' end, function(_, n) n.state = 'goon_alert' end },
		eloignement = { function(o) o.px = 2000 end, function(o) o.px = 0 end },
		abri = { function(o) o.sheltered = true end, function(o) o.sheltered = false end },
		reprise = { function(_, _, z) z.stall = nil end, function() end },
	}) do
		local owner, npc, z = scene()
		play(owner, 2)
		pair[1](owner, npc, z)
		play(owner, 1)
		pair[2](owner, npc, z)
		play(owner, 5)
		T.assertTrue(owner.chased >= 1, name)
	end
end)

T.test('franchissement : on lui laisse le temps, pas toute la partie', function()
	local owner = scene()
	owner.busy = true
	play(owner, 8)
	T.assertEqual(owner.chased, 0)
	play(owner, 4)
	T.assertEqual(owner.chased, 1)
end)

T.test('traces bornées', function()
	local owner = scene()
	play(owner, 600)
	T.assertEqual(#traces, guard.cfg.logs)
end)

T.run()
