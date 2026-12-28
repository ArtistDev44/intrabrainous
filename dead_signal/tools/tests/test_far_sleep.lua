-- ANTIDOTE : les infectés loin du joueur dorment, au plus far.awakeMax sont actifs.
-- Vrais controller et horde_ai ; seuls les ennemis et leurs états sont imités.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
local controller = require('scripts/controller')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local data = require('scripts/antidote_data')
local far = config.horde.far
local played = {}
_G.cutscene = { hasPlayedCutsceneID = function(_, id) return played[id] end }
data.reserves, data.floors = nil, nil -- ceux du test, pas ceux de la carte livrée

local player
local function reset(mapID)
	player = { x = 0, y = 0 }
	function player:getCenter() return self.x, self.y end
	function player:getMaxHealth() return 100 end
	_G.getPlayerActor = function() return player end
	controller.zombies, controller.horde, controller.hordeSeq = {}, nil, 0
	controller.hordeSlowApplied, controller.gameTime, controller.farWait = 1, 0, nil
	controller.currentMapID, controller.farFailed = mapID or 'antidote', nil
	played, data.reserves, data.floors = {}, nil, nil
	controller.director, controller.screamer = nil, nil
	controller.surround, controller.surroundTimer = nil, 0
	controller.chaseCursor, controller.sightCursor = 0, 0
	controller.mode = 'global'
end

--- Goon imité : work compte les mises à jour coûteuses de l'état calme (vue, rondes).
local function makeGoon(x, y)
	local npc = { x = x, y = y, health = 75, work = 0, states = {}, heard = 0 }
	function npc:getCenter() return self.x, self.y end
	function npc:setStartPos(sx, sy) self.x, self.y, self.moved = sx, sy, (self.moved or 0) + 1 end
	function npc:getStateObject(id)
		if not self.states[id] then
			local state = { id = id }
			function state:update() if id == 'goon_idle' then npc.work = npc.work + 1 end end
			function state:goToAlert() return npc:setState(npc:getStateObject('goon_alert')) end
			self.states[id] = state
		end
		return self.states[id]
	end
	function npc:setState(state) self.state = state return true end
	function npc:getState() return self.state end
	function npc:isDead() return false end
	function npc:onHearSound() self.heard = self.heard + 1 end
	npc.state = npc:getStateObject('goon_idle')
	return npc
end

local function add(x, y, fields)
	local npc = makeGoon(x, y)
	local z = { actor = npc, category = 'normal', wave = 0, converted = true }
	for k, v in pairs(fields or {}) do z[k] = v end
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, 'normal', x, y, true)
	controller:attendZombie(z)
	return npc, z
end

local function play(seconds)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do
		controller.gameTime = controller.gameTime + 0.05
		controller:updateHorde(0.05)
		for _, z in ipairs(controller.zombies) do z.actor:getState():update(0.05) end
	end
end
local function active()
	local n = 0
	for _, z in ipairs(controller.zombies) do if not z.actor.__dsDormant then n = n + 1 end end
	return n
end

T.test('loin : endormi, plus aucun travail ; à l\'approche : de nouveau aux aguets', function()
	reset()
	local npc, z = add(far.sleep + 200, 0)
	local close = add(300, 0)
	play(1)
	T.assertTrue(npc.__dsDormant); T.assertFalse(close.__dsDormant)
	local before = npc.work
	play(5)
	T.assertEqual(npc.work, before, 'l\'état calme ne calcule plus rien')
	T.assertTrue(z.senses, 'pour le contrôleur, il reste aux aguets')
	player.x = 300 -- à 1 100 px : entre les deux seuils, rien ne change
	play(1); T.assertTrue(npc.__dsDormant)
	player.x = far.sleep + 200 - far.wake + 20
	play(1)
	T.assertFalse(npc.__dsDormant); T.assertTrue(npc.__dsSenses); T.assertTrue(npc.work > before)
	player.x = player.x - 100 -- il recule un peu : pas de va-et-vient
	play(1); T.assertFalse(npc.__dsDormant)
end)

T.test('une foule : jamais plus que le plafond, les plus proches d\'abord, la chasse comptée', function()
	reset()
	for i = 1, 250 do add(200 + (i * 37) % 900, (i * 53) % 400) end
	play(1)
	T.assertEqual(active(), far.awakeMax)
	local worst, best = 0, math.huge
	for _, z in ipairs(controller.zombies) do
		local gap = math.sqrt(z.actor.x ^ 2 + z.actor.y ^ 2)
		if z.actor.__dsDormant then best = math.min(best, gap) else worst = math.max(worst, gap) end
	end
	T.assertTrue(worst <= best, 'aucun endormi plus proche qu\'un éveillé')
	for i = 1, 20 do
		local z = controller.zombies[i]
		controller:wakeZombie(z, player, 'blessure'); z.sees, z.lastSeen = true, 1e9
	end
	play(1)
	local hunting = 0
	for i = 1, 20 do if not controller:isDormantZombie(controller.zombies[i]) then hunting = hunting + 1 end end
	T.assertEqual(hunting, 20, 'on n\'endort jamais un poursuivant')
	T.assertEqual(active(), far.awakeMax)
end)

T.test('plafond rempli par la chasse : les plus proches sous les yeux restent aux aguets, sans plus', function()
	reset()
	for i = 1, far.awakeMax do
		local _, z = add(100 + i, 0)
		controller:wakeZombie(z, player, 'blessure'); z.sees, z.lastSeen = true, 1e9
	end
	for i = 1, 30 do add(200 + i, 0) end
	play(2)
	T.assertEqual(active(), far.awakeMax + require('scripts/far_sleep').NEAR_MIN)
end)

T.test('missions de campagne (deux fois plus d\'infectés) : les lointains dorment aussi', function()
	reset('iv2_map15')
	local npc = add(5000, 0)
	play(2)
	T.assertTrue(npc.__dsDormant)
end)

T.test('QUARANTAINE et les cartes des autres mods : personne ne s\'endort', function()
	for _, map in ipairs({ 'quarantine', 'workshop_map', 'iv2_hideout' }) do
		reset(map)
		local npc = add(5000, 0)
		play(2)
		T.assertFalse(npc.__dsDormant, map)
	end
end)

T.test('avec les Vagues : les infectés de la carte dorment, ceux de la vague restent', function()
	reset()
	controller.director = { wave = 2, totalKills = {}, holdNextGroup = function() end }
	local placed = add(5000, 0)
	local arrived, z = add(5000, 100, { converted = false, wave = 2 })
	controller:wakeZombie(z, player, 'vague')
	play(1)
	T.assertTrue(placed.__dsDormant); T.assertFalse(arrived.__dsDormant)
end)

T.test('au loin, un bruit ne réveille que le cri d\'un hurleur dans sa zone', function()
	reset()
	local npc = add(2000, 0)
	local screamer = add(1700, 0)
	play(1)
	npc:onHearSound(player.x, player.y, 400, 2, player)
	T.assertTrue(npc.__dsDormant, 'tir hors de sa zone'); T.assertEqual(npc:getState().id, 'goon_idle')
	controller.screamer = { isEmitting = function(_, who) return who == screamer end,
		isBusy = function() return false end }
	npc:onHearSound(1700, 0, 700, 1, screamer)
	T.assertFalse(npc.__dsDormant); T.assertEqual(npc:getState().id, 'goon_alert', 'en marche aussitôt')
	play(far.stirred - 2); T.assertFalse(npc.__dsDormant, 'il a le temps d\'aller voir')
	play(4); T.assertTrue(npc.__dsDormant)
end)

T.test('touché de très loin : il chasse', function()
	reset()
	local npc, z = add(1500, 0)
	play(1); T.assertTrue(npc.__dsDormant)
	npc.health = 40
	play(0.1)
	T.assertFalse(npc.__dsDormant); T.assertFalse(controller:isDormantZombie(z))
end)

T.test('occupé à fouiller : il finit avant de dormir', function()
	reset()
	local npc = add(3000, 0)
	npc.state = npc:getStateObject('goon_look_around')
	play(2); T.assertFalse(npc.__dsDormant)
	npc.state = npc:getStateObject('goon_idle')
	play(1); T.assertTrue(npc.__dsDormant)
	T.assertTrue(horde_ai.glueAttend(npc)); T.assertFalse(npc.__dsDormant)
end)

--- Une horde de deux en réserve près de l'origine, attendue à 5 000 px.
local function reserve()
	data.reserves = { { after = 'ds_antidote', room = { -100, -100, 200, 200 },
		spots = { h1 = { 5000, 0 }, h2 = { 5040, 0 } } } }
	local one, two = add(20, 20), add(60, 20)
	one.id, two.id = 'h1', 'h2'
	return one, two
end

T.test('réserve : ni vue ni bruit ne la réveille, même tout contre sa salle', function()
	reset()
	local one = reserve()
	play(2)
	T.assertTrue(one.__dsDormant); T.assertTrue(controller.zombies[1].held); T.assertEqual(one.x, 20)
	one:onHearSound(player.x, player.y, 400, 2, player)
	T.assertTrue(one.__dsDormant); T.assertEqual(one.heard, 0)
	local before = one.work
	play(5); T.assertEqual(one.work, before)
end)

T.test('réserve : scène passée, elle rejoint ses places loin du joueur, puis se réveille à son approche', function()
	reset()
	local one, two = reserve()
	play(1); played.ds_antidote = 1; player.x = 4500 -- trop près des places : on la verrait apparaître
	play(2); T.assertEqual(one.x, 20)
	player.x = 1000
	play(1)
	T.assertEqual(one.x, 5000); T.assertEqual(two.x, 5040); T.assertEqual(one.moved, 1)
	T.assertTrue(one.__dsDormant, 'elle attend endormie'); T.assertFalse(controller.zombies[1].held)
	player.x = 4300
	play(1); T.assertFalse(one.__dsDormant)
	one.x = 4600 -- elle bouge ensuite librement, plus jamais replacée
	play(2); T.assertEqual(one.moved, 1)
end)

T.test('réserve : une partie rechargée se déduit des positions, sans rien de plus dans la sauvegarde', function()
	reset()
	local one, two = reserve()
	played.ds_antidote, player.x, player.y = 1, 9000, 9000
	one.x, one.y = 5000, 0 -- déplacée avant la sauvegarde ; l'autre pas encore
	play(1)
	T.assertEqual(one.moved, nil); T.assertEqual(two.moved, 1)
end)

T.test('autre étage du bunker : endormi et sourd, même tout contre ; réveillé quand le joueur y descend', function()
	reset()
	data.floors = { levels = { { x0 = -400, y0 = -400, x1 = 400, y1 = 400 }, { x0 = 400, y0 = -400, x1 = 1200, y1 = 400 } }, links = {} }
	player.x = 380
	local other, z = add(430, 0)
	local same = add(0, 0)
	play(1)
	T.assertTrue(other.__dsDormant, 'à 50 px, mais à l\'étage du dessous'); T.assertTrue(z.held)
	T.assertFalse(same.__dsDormant)
	other:onHearSound(player.x, player.y, 400, 2, player)
	controller.screamer = { isEmitting = function() return true end, isBusy = function() return false end }
	other:onHearSound(0, 0, 700, 1, same)
	T.assertTrue(other.__dsDormant, 'ni tir ni cri d\'un autre étage'); T.assertEqual(other.heard, 0)
	player.x = 800
	play(1)
	T.assertFalse(other.__dsDormant); T.assertFalse(z.held); T.assertTrue(same.__dsDormant)
	player.x = 1500 -- dehors : aucun étage
	play(1); T.assertTrue(other.__dsDormant)
end)

T.test('une panne laisse les infectés aux aguets et ne se répète pas', function()
	reset()
	reserve()
	local distant = add(5000, 0)
	play(1); T.assertTrue(distant.__dsDormant)
	data.reserves[1].room = nil
	play(1)
	T.assertFalse(distant.__dsDormant, 'personne ne reste figé')
	T.assertTrue(controller.farFailed); T.assertFalse(controller.zombies[1].actor.__dsDormant)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
