-- SOURDINE : dormeurs à contourner et poursuite scriptée (prêts à déclarer, chapitres 2 et 3).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.sound = { playWorld = function() end }
package.loaded['scripts/log'] = { write = function() end }
local weapon = { mag = 12 }
_G.getPlayerActor = function() return { getWeapon = function() return weapon end } end

local endormis = require('scripts/sourdine_endormis')
local poursuite = require('scripts/sourdine_poursuite')

local function world()
	local owner = { zombies = {}, gameTime = 0, spawned = {} }
	function owner:spawnZombieAt(category, x, y, opts)
		local npc = { x = x, y = y, getCenter = function(self) return self.x, self.y end,
			remove = function() end }
		local entry = { actor = npc, category = category, dormant = opts.dormant, group = opts.group }
		self.zombies[#self.zombies + 1] = entry
		self.spawned[#self.spawned + 1] = entry
		return entry
	end
	function owner:wakeZombie(z) if not z.dormant then return false end z.dormant = false return true end
	return owner
end

local function walk(owner, x0, x1, speed, y, warn)
	for x = x0, x1, speed * 0.1 do endormis.update(owner, 0.1, x, y, warn) end
end

T.test('dormeurs : posés sourds et les yeux fermés ; marcher à côté passe', function()
	local owner = world()
	endormis.start({ { x = 500, y = 100 } })
	walk(owner, 100, 900, 70, 160)
	local z = owner.zombies[1]
	T.assertTrue(z.dormant)
	T.assertEqual(z.group, 'statue')
	T.assertTrue(z.nextSight > owner.gameTime)
end)

T.test('dormeurs : courir près d eux avertit puis réveille', function()
	local owner, warned = world(), 0
	endormis.start({ { x = 500, y = 100 } })
	walk(owner, 100, 900, 150, 160, function() warned = warned + 1 end)
	T.assertEqual(warned, 1)
	T.assertFalse(owner.zombies[1].dormant)
end)

T.test('dormeurs : un tir réveille de loin, le contact aussi', function()
	local owner = world()
	endormis.start({ { x = 500, y = 100 }, { x = 2000, y = 100 } })
	weapon.mag = 12
	endormis.update(owner, 0.1, 100, 100)
	weapon.mag = 11
	endormis.update(owner, 0.1, 100, 100)
	T.assertFalse(owner.zombies[1].dormant)
	T.assertTrue(owner.zombies[2].dormant, 'trop loin du tir')
	endormis.update(owner, 0.1, 2000, 110)
	T.assertFalse(owner.zombies[2].dormant)
end)

T.test('dormeurs : sauvegarde rechargée, ni doublon ni résurrection', function()
	local owner = world()
	owner:spawnZombieAt('normal', 505, 100, {}) -- rendu par le jeu, converti
	endormis.start({ { x = 500, y = 100 }, { x = 2000, y = 100 } }, true)
	endormis.update(owner, 0.1, 100, 900)
	T.assertEqual(#owner.zombies, 1)
	T.assertTrue(owner.zombies[1].dormant)
end)

T.test('sans déclaration, rien ne bouge', function()
	local owner = world()
	endormis.start(nil)
	poursuite.start(nil)
	endormis.update(owner, 1, 0, 0)
	poursuite.update(owner, 1, 0, 0, 'c3s6')
	T.assertEqual(#owner.zombies, 0)
end)

local TUNNEL = { scene = 'c3s6', depart = { x = 800, y = 0, r = 100 }, fin = { x = 3000, y = 0, r = 100 },
	chemin = { { x = 0, y = 0 }, { x = 1500, y = 0 }, { x = 3000, y = 0 } }, total = 12, vivants = 5 }

local function flee(owner, from, to, events, scene)
	for x = from, to, 8 do
		local before = #owner.spawned
		poursuite.update(owner, 0.1, x, 0, scene or 'c3s6', function(e) events[#events + 1] = e end)
		for i = before + 1, #owner.spawned do
			local sx = owner.spawned[i].actor.x
			T.assertTrue(x - sx >= poursuite.cfg.mini, 'apparu trop près ou devant : ' .. sx .. ' / ' .. x)
		end
	end
end

T.test('poursuite : au départ de la scène seulement, toujours derrière, plafonnée, finie à l arrivée', function()
	local owner, events = world(), {}
	poursuite.start(TUNNEL)
	flee(owner, 0, 3000, events, 'c3s5')
	T.assertEqual(#owner.spawned, 0)
	flee(owner, 0, 3000, events)
	T.assertEqual(table.concat(events, ','), 'depart,fin')
	T.assertTrue(#owner.spawned > 0 and #owner.spawned <= 5, 'plafond des vivants : ' .. #owner.spawned)
	T.assertEqual(poursuite.state(), 'finie')
	local n = #owner.spawned
	flee(owner, 800, 2000, events)
	T.assertEqual(#owner.spawned, n)
end)

T.test('poursuite : reprise au milieu du tunnel, et finie reste finie', function()
	local owner, events = world(), {}
	poursuite.start(TUNNEL, 'active')
	flee(owner, 2000, 2400, events)
	T.assertTrue(#owner.spawned > 0)
	owner = world()
	poursuite.start(TUNNEL, 'finie')
	flee(owner, 0, 3000, events)
	T.assertEqual(#owner.spawned, 0)
end)

T.run()
if T.failCount > 0 then os.exit(1) end
