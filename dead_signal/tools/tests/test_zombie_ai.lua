-- DEAD SIGNAL — tests unitaires de zombie_ai (logique pure, sans moteur)
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local za = require('scripts/zombie_ai')

local function newTracker()
	return za.new({ checkInterval = 1.0, minProgress = 8,
		stuckTimeUnblock = 8, unblockRepeat = 4, stuckTimeSignal = 15, visibleRadius = 700 })
end

T.test('ennemi qui progresse ne declare jamais de blocage', function()
	local tr = newTracker()
	local now = 0
	tr:update('a', 0, 0, now, false)
	for i = 1, 30 do
		now = now + 1
		-- deplacement de 20 px a chaque seconde (>= minProgress)
		local action = tr:update('a', i * 20, 0, now, false)
		T.assertEqual(action, nil)
	end
end)

T.test('blocage : unblock a 8 s puis toutes les 4 s, essais numerotes', function()
	local tr = newTracker()
	tr:update('a', 0, 0, 0, false)
	local times, attempts = {}, {}
	for now = 1, 20 do
		local action, attempt = tr:update('a', 0, 0, now, false)  -- immobile
		if action == 'unblock' then
			times[#times + 1] = now
			attempts[#attempts + 1] = attempt
		end
	end
	-- Un seul essai laissait le zombie fige pour toujours s'il echouait.
	T.assertTableEqual(times, { 8, 12, 16, 20 })
	T.assertTableEqual(attempts, { 1, 2, 3, 4 })
end)

T.test('blocage 15 s hors vision : aucun signal ni reposition', function()
	local tr = newTracker()
	tr:update('a', 0, 0, 0, false)
	local actions = {}
	local now = 0
	for i = 1, 20 do
		now = now + 1
		local action = tr:update('a', 0, 0, now, false)
		if action then actions[#actions + 1] = action end
	end
	-- Seule action possible : unblock, repete. Jamais de reposition.
	T.assertEqual(#actions, 4)
	for _, action in ipairs(actions) do T.assertEqual(action, 'unblock') end
end)

T.test('blocage 15 s VISIBLE : jamais de teleportation, signal stuck_visible', function()
	local tr = newTracker()
	tr:update('a', 0, 0, 0, true)   -- visible des le depart
	local repositions = 0
	local signals = 0
	local now = 0
	for i = 1, 20 do
		now = now + 1
		local action = tr:update('a', 0, 0, now, true)
		if action == 'reposition' then repositions = repositions + 1 end
		if action == 'stuck_visible' then signals = signals + 1 end
	end
	T.assertEqual(repositions, 0)
	T.assertTrue(signals >= 1)
end)

T.test('reprise de progression reinitialise le compteur de blocage', function()
	local tr = newTracker()
	tr:update('a', 0, 0, 0, false)
	local now = 0
	-- 7 s immobile
	for i = 1, 7 do now = now + 1; tr:update('a', 0, 0, now, false) end
	-- puis progression de 50 px
	now = now + 1
	T.assertEqual(tr:update('a', 50, 0, now, false), nil)
	-- 7 s immobile a nouveau : pas encore d'unblock (compteur remis a zero)
	local unblocks = 0
	for i = 1, 7 do
		now = now + 1
		if tr:update('a', 50, 0, now, false) == 'unblock' then unblocks = unblocks + 1 end
	end
	T.assertEqual(unblocks, 0)
	-- la 8e seconde immobile declare l'unblock
	now = now + 1
	T.assertEqual(tr:update('a', 50, 0, now, false), 'unblock')
end)

T.test('forget et reset', function()
	local tr = newTracker()
	tr:update('a', 0, 0, 0, false)
	tr:update('b', 0, 0, 0, false)
	T.assertEqual(tr:count(), 2)
	tr:forget('a')
	T.assertEqual(tr:count(), 1)
	tr:reset()
	T.assertEqual(tr:count(), 0)
end)

T.test('deplacement sous le seuil minProgress compte comme immobile', function()
	local tr = newTracker()
	tr:update('a', 0, 0, 0, false)
	local now = 0
	-- deplacement de 5 px/s (< minProgress=8) pendant 8 s -> unblock
	local unblockAt = nil
	for i = 1, 10 do
		now = now + 1
		if tr:update('a', i * 5, 0, now, false) == 'unblock' then
			unblockAt = now
			break
		end
	end
	T.assertEqual(unblockAt, 8)
end)

T.test('deplacement qui s eloigne du joueur compte comme progression, sans reposition', function()
	local tr = newTracker()
	tr:update('a', 10, 0, 0, false)
	-- Le tracker ne connait pas la position du joueur et ne doit jamais en
	-- deduce une destination alternative : ici le zombie s'eloigne de (0,0).
	local actions = 0
	for i = 1, 20 do
		local action = tr:update('a', 10 + i * 20, 0, i, false)
		if action then actions = actions + 1 end
	end
	T.assertEqual(actions, 0)
end)

T.test('episode immobile : unblock espace, aucun cycle de teleportation', function()
	local tr = newTracker()
	tr:update('a', 0, 0, 0, false)
	local now = 0
	local unblocks, repositions = 0, 0
	for i = 1, 30 do
		now = now + 1
		local a = tr:update('a', 0, 0, now, false)
		if a == 'unblock' then unblocks = unblocks + 1 end
		if a == 'reposition' then repositions = repositions + 1 end
	end
	T.assertEqual(unblocks, 6, 't = 8, 12, 16, 20, 24, 28')
	T.assertEqual(repositions, 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
