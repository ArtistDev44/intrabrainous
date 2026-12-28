-- La horde des égouts (scripts/sewer_horde.lua) : réserve, vagues, apparitions hors de vue,
-- reprise et mort. Le jeu est imité ; chemins et images réels se vérifient en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local env = {}
-- Couloir de 200 cases, étage 5.
package.loaded['scripts/floors'] = { of = function() return 5 end }
package.loaded['scripts/global_mode'] = {
	reachablePoints = function(_, _, blocked)
		local out = {}
		for x = 0, 199 do
			for y = 0, 2 do
				local px, py = x * 16 + 8, y * 16 + 8
				if not blocked(px, py, 0) then out[#out + 1] = { x = px, y = py } end
			end
		end
		return out
	end,
	distanceInRange = function(px, py, x, y, lo, hi)
		local d = (x - px) ^ 2 + (y - py) ^ 2
		return d >= (lo or 0) ^ 2 and (not hi or d <= hi ^ 2)
	end,
}
package.loaded['scripts/horde_ai'] = {
	canonicalPlayerPos = function(a) return a.x, a.y end,
	glueWake = function(a) a.hunting = true end,
	glueChasePlayer = function() end,
}
package.loaded['scripts/antidote_data'] = { categories = { goon_u_1 = 'normal', goon_u_2 = 'normal' } }
package.loaded['scripts/sewer_march'] = { CURED = 'ds_soin', combatPoint = function() return 100, 24 end }
local config = require('scripts/config')
local horde = require('scripts/sewer_horde')

local function newRun(facts, played)
	env = { facts = facts or {}, played = played or {}, events = {}, ids = 0, maxAlive = 0, seen = 0 }
	local player = {}
	function player:isDead() return env.dead == true end
	function player:getFact(n) return env.facts[n] end
	function player:setFact(n, v) env.facts[n] = v end
	env.player = player
	_G.getPlayerActor = function() return player end
	_G.camera = { getViewBox = function() return -220, -156, 640, 360 end }
	_G.cutscene = { state = { getCutscene = function() end },
		hasPlayedCutsceneID = function(_, id) return env.played[id] end,
		addPlayedCutsceneID = function(_, id) env.played[id] = true end }
	local owner = { zombies = {}, gameTime = 0, rng = math.random }
	function owner:getPlayerPos() return 100, 24 end
	function owner:keptFact(n) return env.facts[n] end
	function owner:setZombiePace() end
	function owner:spawnZombieAt(category, x, y)
		env.ids = env.ids + 1
		if x <= 420 + 48 then env.seen = env.seen + 1 end
		local z = { category = category, actor = { id = 'goon_' .. env.ids, x = x, y = y, meleeDamage = 14,
			setPos = function(a, nx, ny) a.x, a.y = nx, ny end, die = function(a) a.dying = true end,
			remove = function() env.removed = (env.removed or 0) + 1 end } }
		self.zombies[#self.zombies + 1] = z
		return z
	end
	env.owner = owner
	return owner
end

local function kill(owner, i)
	local z = table.remove(owner.zombies, i)
	horde.onKill(owner, z)
end

-- Un tireur : les infectés avancent, meurent au contact.
local function play(owner, seconds, shoot)
	for _ = 1, seconds * 20 do
		owner.gameTime = owner.gameTime + 0.05
		for i = #owner.zombies, 1, -1 do
			local a = owner.zombies[i].actor
			a.x = math.max(120, a.x - 5)
			if shoot and owner.zombies[i].sewer and (a.x <= 200 or a.dying) then kill(owner, i) end
		end
		horde.update(owner, 0.05)
		local s = horde.status(owner)
		if s and s.alive > env.maxAlive then env.maxAlive = s.alive end
	end
end

horde.listen(function(event, info) env.events[#env.events + 1] = { event, info } end)
local function count(name)
	local n, last = 0, nil
	for _, e in ipairs(env.events) do if e[1] == name then n, last = n + 1, e[2] end end
	return n, last
end

local total = 0
for _, w in ipairs(config.sewerHorde.waves) do total = total + w.size end

T.test('deux fois la carte, par vagues, sous le plafond, jamais à vue', function()
	local owner = newRun()
	horde.begin(owner)
	play(owner, 400, true)
	T.assertEqual(total, 282)
	T.assertEqual(env.ids, total)
	T.assertEqual(env.seen, 0)
	T.assertTrue(env.maxAlive <= 40, 'vivants ' .. env.maxAlive)
	T.assertEqual(count('wave_start'), 5)
	T.assertEqual(count('wave_end'), 5)
	T.assertEqual(count('kill'), total)
	local n, info = count('end')
	T.assertEqual(n, 1)
	T.assertEqual(info.reason, 'cleared')
	T.assertTrue(horde.done())
	T.assertTrue((env.removed or 0) >= total - config.sewerHorde.hardBodies - 3, 'retires ' .. tostring(env.removed))
end)

T.test('reprise : morts gardés, vivants repris, déjà finie jamais rejouée', function()
	local owner = newRun()
	horde.begin(owner)
	play(owner, 3, false)
	local alive = #owner.zombies
	for _ = 1, 5 do kill(owner, 1) end
	local saved, facts = owner.zombies, env.facts
	owner = newRun(facts, env.played)
	env.ids = 1000
	for _, z in ipairs(saved) do z.sewer = nil end
	owner.zombies = saved
	horde.begin(owner)
	play(owner, 400, true)
	T.assertEqual(env.ids - 1000, total - alive)
	T.assertEqual(env.facts[horde.FACT], total)
	owner = newRun(env.facts, env.played)
	horde.begin(owner)
	T.assertEqual(horde.status(owner), nil)
end)

T.test('mort de Sean : plus rien n\'arrive, fin signalée une fois', function()
	local owner = newRun()
	horde.begin(owner)
	play(owner, 5, false)
	env.dead = true
	local before = env.ids
	play(owner, 20, false)
	T.assertEqual(env.ids, before)
	local n, info = count('end')
	T.assertEqual(n, 1)
	T.assertEqual(info.reason, 'death')
	T.assertFalse(horde.done())
end)

T.test('un coincé ne bloque pas la fin', function()
	local owner = newRun()
	horde.begin(owner)
	play(owner, 5, false)
	local stuck = owner.zombies[1].actor
	setmetatable(stuck, { __index = function() end })
	for _ = 1, 400 do
		stuck.x = 2000
		play(owner, 1, true)
		if horde.done() then break end
	end
	T.assertTrue(horde.done())
end)

T.test('accalmies : personne debout, deux au milieu des grandes vagues, la suite attend le rechargement', function()
	local owner = newRun()
	local held, alive = 0, 0
	horde.listen(function(event, info, o)
		if event ~= 'lull' or o ~= owner then return end
		for _, z in ipairs(o.zombies) do if z.sewer then alive = alive + 1 end end
		held = 3
	end)
	local hold = horde.hold
	horde.hold = function() held = held - 0.05 return held > 0 end
	horde.begin(owner)
	play(owner, 500, true)
	horde.hold = hold
	local lulls, mid = count('lull'), 0
	for _, e in ipairs(env.events) do if e[1] == 'lull' and e[2].mid then mid = mid + 1 end end
	T.assertEqual(lulls, 6)
	T.assertEqual(mid, 2)
	T.assertEqual(alive, 0)
	T.assertEqual(env.ids, total)
	T.assertTrue(horde.done())
end)

os.exit(T.run() and 0 or 1)
