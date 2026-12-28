-- La horde qui converge vers le centre de sécurité (scripts/armory_siege.lua) : marche vers la
-- porte, porte close aux infectés, rien qui frappe le joueur, relâchés à son départ.
-- La marche elle-même (chemins du jeu) ne se vérifie qu'en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local env
_G.print = function() end
package.loaded['scripts/antidote_alert'] = { releases = function() return true end }
package.loaded['scripts/hud'] = { message = function(msg) env.said[#env.said + 1] = msg end }
package.loaded['scripts/log'] = { write = function(msg) env.log[#env.log + 1] = msg end }
package.loaded['localization/siege'] = true
package.loaded['scripts/horde_ai'] = {
	canonicalPlayerPos = function(a) return a.x, a.y end,
	stateID = function(a) return a.state end,
	isPhysicalState = function(id) return id == 'goon_combat_tripped' end,
	gluePathWatch = function() return false end,
	glueSetDestCached = function(a, x, y) a.dest = { x, y } end,
	glueCalm = function(a) a.calmed, a.__dsSenses = true, true end,
}
local siege = require('scripts/antidote_data').siege
package.loaded['scripts/antidote'] = { isMap = function(id) return id == 'antidote' end,
	idOf = function(a) return a.id end,
	reserves = function() return {} end }
local armory_siege = require('scripts/armory_siege')

local function zombie(id, category, x, y)
	local npc = { id = id, x = x, y = y, state = 'goon_idle', __dsSenses = true }
	function npc:isDead() return self.dead == true end
	function npc:setStartPos(px, py) self.x, self.y = px, py end
	function npc:getStateObject(name) return { id = name } end
	function npc:setState(s) self.state = s.id end
	function npc:canPerformMelee() return true end
	function npc:canMelee() return true end
	function npc:performMelee() self.hits = (self.hits or 0) + 1 end
	function npc:scanForDoorInPath() return env.door end
	function npc:shouldInitDoorTask() return true end
	return { actor = npc, converted = true, senses = true, category = category }
end

local function newRun(played)
	env = { played = played or {}, said = {}, log = {}, sounds = 0, x = 1784, y = 2088 }
	local door = { class = 'keycard_door', key = 'blindage' }
	function door:verifyKeycard(who) return not who.PLAYER end -- le jeu : tout sauf le joueur passe
	function door:getCanBash() return true end
	function door:interactDoor() env.opened = true end
	function door:interactDoorBash() env.opened = true end
	env.door = door
	_G.game = { worldObject = { objects = { door } } }
	_G.cutscene = { state = { getCutscene = function() return env.scene end },
		hasPlayedCutsceneID = function(_, id) return env.played[id] end }
	_G.sound = { playWorld = function() env.sounds = env.sounds + 1 end }
	_G._T = nil
	-- Le jeu : au début d'une scène les PNJ sortent de la liste active, et hors du champ de
	-- vision (porte close) ils ne sont pas dessinés.
	env.active, env.seen = {}, {}
	function _G.game.worldObject:addActiveNPC(npc) env.active[npc] = true end
	local player = { getCenter = function() return env.x, env.y end }
	function player:forceObjectLOS(npc) env.seen[npc] = true end
	function player:unforceObjectLOS(npc) env.seen[npc] = nil end
	_G.getPlayerActor = function() return player end
	env.owner = { currentMapID = 'antidote', gameTime = 0, zombies = {
		zombie('a', 'normal', 1900, 1600), zombie('b', 'tank', 1700, 1500),
		zombie('c', 'exploder', 1800, 1500), zombie('d', 'normal', 100, 100) },
		setZombiePace = function() end }
end

local function run(seconds)
	for _ = 1, math.floor(seconds * 10 + 0.5) do
		env.owner.gameTime = env.owner.gameTime + 0.1
		armory_siege.update(env.owner, 0.1)
	end
end

local function z(i) return env.owner.zombies[i] end

T.test('avant la scène, personne ne bouge, mais la porte refuse déjà les infectés', function()
	newRun()
	run(5)
	T.assertEqual(z(1).actor.dest, nil)
	T.assertFalse(env.door:verifyKeycard({}), 'un infecte ne passe pas')
	T.assertFalse(env.door:getCanBash({}))
	env.door:interactDoor({})
	env.door:interactDoorBash({})
	T.assertFalse(env.opened == true)
end)

T.test('la scène les pose dans la cour et les envoie à la porte, sans les rendre dangereux', function()
	newRun()
	env.scene = { configID = 'ds_securite' }
	run(1)
	for _, i in ipairs({ 1, 2 }) do
		T.assertTrue(z(i).besieger)
		T.assertTrue(z(i).senses, 'toujours « aux aguets » : ni coup ni crachat')
		T.assertEqual(z(i).actor.state, 'goon_alert')
		T.assertTrue(z(i).actor.y < siege.door[2], 'dehors, au nord de la porte')
		T.assertEqual(z(i).actor:scanForDoorInPath(), nil)
		T.assertFalse(z(i).actor:shouldInitDoorTask(env.door))
	end
	T.assertFalse(z(3).besieger == true, 'pas d explosif')
	T.assertFalse(z(4).besieger == true, 'loin de la cour')
	T.assertTrue(#env.said == 1)
end)

T.test('les derniers partent du fond de la cour et marchent vers une place dehors', function()
	newRun({ ds_securite = true })
	env.owner.zombies = {}
	for i = 1, 14 do env.owner.zombies[i] = zombie(string.format('g%02d', i), 'normal', 1900, 1500) end
	run(1)
	local npc = z(14).actor
	T.assertTrue(npc.y < siege.door[2] - 150, 'part de loin')
	T.assertTrue(npc.dest[2] < siege.door[2], 'place dehors, au nord de la porte')
end)

T.test('arrivés, ils frappent la porte ; on l entend ; le départ aux égouts les relâche', function()
	newRun({ ds_securite = true })
	run(1)
	local npc = z(1).actor
	run(5)
	T.assertTrue((npc.hits or 0) > 0)
	T.assertTrue(env.sounds > 0)
	env.x, env.y = 1848, 4712
	run(1)
	T.assertFalse(z(1).besieger == true)
	T.assertTrue(npc.calmed)
	local before = env.sounds
	run(10)
	T.assertEqual(env.sounds, before)
end)

T.test('un assiégeant blessé redevient un zombie ordinaire ; partie reprise ailleurs : rien', function()
	newRun({ ds_securite = true })
	run(1)
	z(1).senses = nil
	run(1)
	T.assertFalse(z(1).besieger == true)
	T.assertTrue(z(2).besieger)
	newRun({ ds_securite = true })
	env.x, env.y = 1848, 4712
	run(5)
	T.assertFalse(z(1).besieger == true)
	T.assertEqual(z(1).actor.y, 1600)
end)

-- La caméra de la scène (recit.cinematiques) : de Sean à la cour, l'approche, la porte, à
-- 64 px/s, avec les attentes. Vue prise plus petite que celle du jeu (640 x 360 px).
local HALF_W, HALF_H, PAN = 260, 150, 64

local function timeline()
	local shots, from = {}, { env.x, env.y }
	for i, to in ipairs(siege.camera) do
		local travel = math.sqrt((to[1] - from[1]) ^ 2 + (to[2] - from[2]) ^ 2) / PAN
		shots[i] = { from = from, to = to, travel = travel, hold = i == 3 and 1.5 or 2.5 }
		from = to
	end
	return shots
end

local function inView(cx, cy)
	local n = 0
	for _, entry in ipairs(env.owner.zombies) do
		local npc = entry.actor
		if env.seen[npc] and env.active[npc] and math.abs(npc.x - cx) <= HALF_W and math.abs(npc.y - cy) <= HALF_H then
			n = n + 1
		end
	end
	return n
end

local function horde(count, released)
	env.owner.zombies = {}
	for i = 1, count do
		if i <= count * released then
			env.owner.zombies[#env.owner.zombies + 1] = zombie(string.format('goon_%02d', i), 'normal', 1900, 1500)
		end
	end
end

--- Joue la scène. speed : marche des assiégeants vers leur place (0 : figés).
local function watch(speed, released, resumeAt)
	newRun()
	env.x, env.y = 1800, 1950
	horde(14, released)
	env.scene = { configID = 'ds_securite' }
	local shots, time = timeline(), 0
	for index, shot in ipairs(shots) do
		for step = 1, math.ceil((shot.travel + shot.hold) * 10) do
			local t = shot.travel > 0 and math.min(1, step / 10 / shot.travel) or 1
			run(0.1)
			time = time + 0.1
			if resumeAt and time >= resumeAt then
				resumeAt, env.owner.siege, env.seen, env.active = nil, nil, {}, {}
				run(0.1)
			end
			for _, entry in ipairs(env.owner.zombies) do
				local npc = entry.actor
				if npc.dest and env.active[npc] then
					local dx, dy = npc.dest[1] - npc.x, npc.dest[2] - npc.y
					local gap = math.sqrt(dx * dx + dy * dy)
					local move = math.min(1, gap > 0 and speed * 0.1 / gap or 0)
					npc.x, npc.y = npc.x + dx * move, npc.y + dy * move
				end
			end
			-- Le premier panoramique part de Sean : la horde n'est exigée qu'une fois dans la cour.
			if index > 1 or t >= 0.5 then
				local x = shot.from[1] + (shot.to[1] - shot.from[1]) * t
				local y = shot.from[2] + (shot.to[2] - shot.from[2]) * t
				local n = inView(x, y)
				T.assertTrue(n >= 3, string.format('vue %d, %.1f s, vitesse %d : %d infectes', index, time, speed, n))
			end
		end
	end
	local hits = 0
	for _, entry in ipairs(env.owner.zombies) do hits = hits + (entry.actor.hits or 0) end
	T.assertTrue(hits > 0, 'la porte est frappee pendant la scene')
end

T.test('chaque vue montre des infectés actifs, figés ou en marche, même en difficulté douce', function()
	for _, speed in ipairs({ 0, 45, 120 }) do
		for _, released in ipairs({ 1, 0.6 }) do watch(speed, released) end
	end
end)

T.test('partie reprise pendant la scène : les vues restent peuplées', function()
	watch(45, 1, 6)
end)

T.test('scène passée : ils restent à la porte et ne se voient plus à travers elle', function()
	newRun()
	horde(14, 1)
	env.scene = { configID = 'ds_securite' }
	run(0.2)
	env.scene, env.played.ds_securite = nil, true
	run(1)
	local at = 0
	for _, entry in ipairs(env.owner.zombies) do
		T.assertEqual(env.seen[entry.actor], nil)
		T.assertTrue(entry.besieger)
		if (entry.actor.x - siege.door[1]) ^ 2 + (entry.actor.y - siege.door[2]) ^ 2 <= armory_siege.REACH ^ 2 then at = at + 1 end
	end
	T.assertTrue(at >= 3)
	run(3)
	T.assertTrue(env.sounds > 0)
end)

T.test('partie reprise après la scène : la horde est posée devant la porte, pas dans sa réserve', function()
	newRun({ ds_securite = true })
	horde(14, 1)
	for _, entry in ipairs(env.owner.zombies) do entry.actor.x, entry.actor.y = 1900, 1600 end
	run(1)
	for _, entry in ipairs(env.owner.zombies) do T.assertEqual(env.seen[entry.actor], nil) end
	T.assertTrue(env.owner.zombies[1].actor.y > siege.door[2] - 64)
end)

T.test('une panne relâche la horde sans toucher à la partie', function()
	newRun({ ds_securite = true })
	run(1)
	_G.getPlayerActor = function() error('panne') end
	run(1)
	T.assertFalse(z(1).besieger == true)
	T.assertTrue(env.owner.siege.failed)
end)

T.run()
