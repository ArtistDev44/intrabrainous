-- DEAD SIGNAL — tests unitaires du directeur de vagues (logique pure)
-- Exécution : luajit test_wave_director.lua (depuis tools/tests/)
-- ou via run_tests.sh. Aucun accès à l'API du jeu requis.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local config = require('scripts/config')
local wd = require('scripts/wave_director')

local cfg = config.waves
local STATE = wd.STATE

-- ---------------------------------------------------------------------------
-- Formules de progression
-- ---------------------------------------------------------------------------

T.test('budget vague 1 = 19', function()
	T.assertEqual(wd.budgetForWave(cfg, 1), 19)
end)

T.test('budget vagues 2/4/10/20/100 = 24/33/60/105/180', function()
	T.assertEqual(wd.budgetForWave(cfg, 2), 24)
	T.assertEqual(wd.budgetForWave(cfg, 4), 33)
	T.assertEqual(wd.budgetForWave(cfg, 10), 60)
	T.assertEqual(wd.budgetForWave(cfg, 20), 105)
	T.assertEqual(wd.budgetForWave(cfg, 100), 180)  -- plafond
end)

T.test('plafond vivants min(15+vague,30)', function()
	T.assertEqual(wd.maxAliveForWave(cfg, 1), 16)
	T.assertEqual(wd.maxAliveForWave(cfg, 4), 19)
	T.assertEqual(wd.maxAliveForWave(cfg, 10), 25)
	T.assertEqual(wd.maxAliveForWave(cfg, 20), 30)
	T.assertEqual(wd.maxAliveForWave(cfg, 100), 30)
end)

T.test('pause entre groupes max(5, 9-0.4*vague)', function()
	T.assertNear(wd.groupIntervalForWave(cfg, 1), 8.6)
	T.assertNear(wd.groupIntervalForWave(cfg, 10), 5)
	T.assertNear(wd.groupIntervalForWave(cfg, 100), 5)
end)

T.test('taille de groupe : 2 à 4, jamais un ennemi laissé seul', function()
	local rng = T.makeRng(8)
	local seen = {}
	for _ = 1, 200 do seen[wd.groupSize(cfg, 100, rng)] = true end
	T.assertTrue(seen[2] and seen[3] and seen[4])
	T.assertEqual(seen[1] or seen[5], nil)
	for queued = 2, 40 do
		for _ = 1, 20 do
			local size = wd.groupSize(cfg, queued, rng)
			T.assertTrue(size >= 2 and size <= 4 and size <= queued)
			T.assertTrue(queued - size ~= 1, 'un seul reste sur ' .. queued)
		end
	end
	T.assertEqual(wd.groupSize(cfg, 1, rng), 1)
end)

T.test('multiplicateurs : 1.0 vague 1, plafonds vague 100', function()
	T.assertNear(wd.healthMultForWave(cfg, 1), 1.0)
	T.assertNear(wd.speedMultForWave(cfg, 1), 1.0)
	T.assertNear(wd.damageMultForWave(cfg, 1), 1.0)
	T.assertNear(wd.healthMultForWave(cfg, 100), 1.75)
	T.assertNear(wd.speedMultForWave(cfg, 100), 1.15)
	T.assertNear(wd.damageMultForWave(cfg, 100), 1.50)
	T.assertNear(wd.healthMultForWave(cfg, 20), 1 + 0.035 * 19)
end)

-- ---------------------------------------------------------------------------
-- Composition des vagues
-- ---------------------------------------------------------------------------

local function costOf(composition)
	local cost = 0
	for _, c in ipairs(composition) do
		if c == 'normal' then cost = cost + cfg.costNormal
		elseif c == 'sprinter' then cost = cost + cfg.costSprinter
		elseif c == 'tank' then cost = cost + cfg.costTank
		elseif c == 'spitter' then cost = cost + cfg.costSpitter
		elseif c == 'exploder' then cost = cost + cfg.costExploder
		elseif c == 'screamer' then cost = cost + cfg.costScreamer
		else T.fail('categorie inconnue : ' .. tostring(c)) end
	end
	return cost
end

local function countOf(composition, category)
	local n = 0
	for _, c in ipairs(composition) do
		if c == category then n = n + 1 end
	end
	return n
end

T.test('vague 1 : 19 zombies de trois classes, sans tank', function()
	local comp = wd.composeWave(cfg, 1, T.makeRng(42))
	T.assertEqual(#comp, 19)
	T.assertEqual(countOf(comp, 'normal'), 14)
	T.assertEqual(countOf(comp, 'sprinter'), 3)
	T.assertEqual(countOf(comp, 'spitter'), 2)
	T.assertEqual(countOf(comp, 'tank'), 0)
	T.assertEqual(countOf(comp, 'exploder'), 0)
	T.assertEqual(countOf(comp, 'screamer'), 0)
end)

T.test('hurleurs : aucun avant la vague 3, puis un ou deux, jamais plus', function()
	local most = 0
	for wave = 1, 100 do
		local n = countOf(wd.composeWave(cfg, wave, T.makeRng(wave)), 'screamer')
		if wave < 3 then T.assertEqual(n, 0, 'vague ' .. wave) else T.assertTrue(n >= 1 and n <= 2, 'vague ' .. wave .. ' : ' .. n) end
		most = math.max(most, n)
	end
	T.assertEqual(most, 2)
end)

T.test('vague 2 : au moins 2 sprinters, pas de tank, cout = budget', function()
	local comp = wd.composeWave(cfg, 2, T.makeRng(42))
	T.assertTrue(countOf(comp, 'sprinter') >= 2, 'il faut >= 2 sprinters')
	T.assertEqual(countOf(comp, 'tank'), 0)
	T.assertEqual(costOf(comp), wd.budgetForWave(cfg, 2))
end)

T.test('vague 4 : au moins 1 tank, cout = budget', function()
	local comp = wd.composeWave(cfg, 4, T.makeRng(42))
	T.assertTrue(countOf(comp, 'tank') >= 1, 'il faut >= 1 tank')
	T.assertEqual(costOf(comp), wd.budgetForWave(cfg, 4))
end)

T.test('vagues 10/20/100 : cout exact, tanks <= 2, comptes non negatifs', function()
	for _, wave in ipairs({ 10, 20, 100 }) do
		local comp = wd.composeWave(cfg, wave, T.makeRng(wave))
		T.assertEqual(costOf(comp), wd.budgetForWave(cfg, wave),
			'cout vague ' .. wave)
		T.assertTrue(countOf(comp, 'tank') <= 2, 'tanks <= 2 vague ' .. wave)
		T.assertTrue(countOf(comp, 'normal') >= 0)
		T.assertTrue(countOf(comp, 'sprinter') >= 0)
	end
end)

T.test('vagues 1..100 : jamais de cout negatif ni superieur au budget', function()
	for wave = 1, 100 do
		local comp = wd.composeWave(cfg, wave, T.makeRng(wave * 7 + 1))
		local cost = costOf(comp)
		T.assertTrue(cost >= 0, 'cout negatif vague ' .. wave)
		T.assertTrue(cost <= wd.budgetForWave(cfg, wave),
			'cout > budget vague ' .. wave .. ' : ' .. cost)
		T.assertTrue(#comp >= 0)
	end
end)

T.test('part sprinters plafonnee a 45% du budget restant', function()
	-- vague 100 : budget 180, 2 tanks (8 pts) => restant 172, sprinters <= floor(172*0.45)=77
	local comp = wd.composeWave(cfg, 100, T.makeRng(5))
	local tanks = countOf(comp, 'tank')
	local remaining = wd.budgetForWave(cfg, 100) - tanks * cfg.costTank
	local maxSprinters = math.floor(remaining * cfg.sprinterShareCap / cfg.costSprinter)
	T.assertTrue(countOf(comp, 'sprinter') <= maxSprinters,
		'sprinters ' .. countOf(comp, 'sprinter') .. ' > ' .. maxSprinters)
end)

T.test('determinisme : meme graine => meme composition', function()
	local a = wd.composeWave(cfg, 10, T.makeRng(123))
	local b = wd.composeWave(cfg, 10, T.makeRng(123))
	T.assertTableEqual(a, b)
end)

-- ---------------------------------------------------------------------------
-- Machine a etats
-- ---------------------------------------------------------------------------

local function newDirector(seed, overrides)
	local c = cfg
	if overrides then
		c = {}
		for k, v in pairs(cfg) do c[k] = v end
		for k, v in pairs(overrides) do c[k] = v end
	end
	local d = wd.new(c, T.makeRng(seed or 1))
	d:start()
	return d
end

--- Categorie d'un zombie encore vivant de la vague, tanks d'abord.
local function livingCategory(d)
	for _, cat in ipairs(wd.CATEGORIES) do
		if (d.aliveByCategory[cat] or 0) > 0 then return cat end
	end
	return nil
end

--- Fait avancer le directeur jusqu'a ce qu'un predicat soit vrai ou timeout.
-- playerSim : si vrai, simule un joueur qui abat un zombie toutes les
-- ~1.5 s de temps de jeu (indispensable : sans kills la file ne se vide
-- jamais quand le plafond est atteint — c'est le design survie).
local function advanceUntil(d, pred, maxSeconds, pointCount, playerSim)
	local t = 0
	local dt = 0.05
	local events = {}
	local killTimer = 0
	while t < maxSeconds do
		local evs = d:update(dt, pointCount or 4)
		for _, e in ipairs(evs) do events[#events + 1] = e end
		if playerSim and d.alive > 0 then
			killTimer = killTimer + dt
			if killTimer >= 1.5 then
				killTimer = 0
				d:notifyKilled(livingCategory(d), 100)
			end
		end
		if pred(d, events) then return events, t end
		t = t + dt
	end
	return events, nil
end

T.test('cycle complet vague 1 : preparation -> spawn -> combat -> fin -> intermission', function()
	local d = newDirector(7)
	T.assertEqual(d.state, STATE.PREPARATION)
	-- pendant la preparation : aucun spawn, seulement le plan des endormis
	local evs = d:update(1.0, 4)
	T.assertEqual(#evs, 1)
	T.assertEqual(evs[1].type, 'sleepers')
	T.assertEqual(#d:update(1.0, 4), 0, 'le plan n est emis qu une fois')
	T.assertEqual(d.state, STATE.PREPARATION)
	-- fin de preparation -> wave_start 1
	local events = advanceUntil(d, function(dd, ev)
		for _, e in ipairs(ev) do if e.type == 'wave_start' then return true end end
		return false
	end, 20)
	T.assertEqual(d.wave, 1)
	T.assertEqual(d.state, STATE.SPAWNING)
	-- laisser tout munculer (joueur simulé qui abat au fur et à mesure)
	advanceUntil(d, function(dd) return dd.state == STATE.COMBAT end, 120, 4, true)
	T.assertEqual(d.state, STATE.COMBAT)
	T.assertEqual(#d.queue, 0)
	local aliveAtCombat = d.alive
	T.assertTrue(aliveAtCombat >= 0, 'compteur vivants coherent en COMBAT')
	T.assertTrue(d.totalKills.normal + d.totalKills.sprinter + d.totalKills.tank > 0,
		'le joueur simulé a abattu des zombies')
	-- tuer tout le monde -> wave_end apres endDelay
	for category, count in pairs(d.aliveByCategory) do
		for _ = 1, count do d:notifyKilled(category, 100) end
	end
	T.assertEqual(d.alive, 0)
	local sawWaveEnd = false
	local sawIntermission = false
	advanceUntil(d, function(dd, ev)
		for _, e in ipairs(ev) do
			if e.type == 'wave_end' then sawWaveEnd = true end
			if e.type == 'intermission_start' then sawIntermission = true end
		end
		return sawWaveEnd and sawIntermission
	end, 10)
	T.assertTrue(sawWaveEnd, 'wave_end emis')
	T.assertTrue(sawIntermission, 'intermission_start emis')
	T.assertEqual(d.wavesCompleted, 1)
	T.assertEqual(d.state, STATE.INTERMISSION)
	-- intermission -> vague 2
	advanceUntil(d, function(dd, ev)
		for _, e in ipairs(ev) do if e.type == 'wave_start' and e.wave == 2 then return true end end
		return false
	end, 30)
	T.assertEqual(d.wave, 2)
end)

T.test('pas de double increment de vague (meme avec gros dt)', function()
	local d = newDirector(3)
	-- gros dt d'un coup : ne doit passer qu'a la vague 1
	d:update(1000, 4)
	T.assertEqual(d.wave, 1)
	-- pendant le spawning, meme avec dt enorme, la vague ne change pas
	d:update(1000, 4)
	T.assertEqual(d.wave, 1)
end)

T.test('fin de vague impossible tant que des ennemis vivent', function()
	local d = newDirector(11)
	advanceUntil(d, function(dd) return dd.state == STATE.COMBAT end, 120, 4, true)
	T.assertEqual(d.state, STATE.COMBAT)
	-- s'il reste des vivants, pas de wave_end meme apres longtemps ;
	-- s'il n'en reste plus, le wave_end arrive apres endDelay (cas nominal)
	if d.alive > 0 then
		local events = {}
		for i = 1, 200 do
			local evs = d:update(0.1, 4)
			for _, e in ipairs(evs) do events[#events + 1] = e end
		end
		for _, e in ipairs(events) do
			T.assertTrue(e.type ~= 'wave_end', 'wave_end premature')
		end
		T.assertEqual(d.state, STATE.COMBAT)
	end
end)

T.test('GAME_OVER depuis nimporte quel etat : plus aucun evenement', function()
	for _, setup in ipairs({ 'preparation', 'spawning', 'combat' }) do
		local d = newDirector(5)
		if setup == 'spawning' then
			advanceUntil(d, function(dd) return dd.state == STATE.SPAWNING end, 20)
		elseif setup == 'combat' then
			advanceUntil(d, function(dd) return dd.state == STATE.COMBAT end, 120, 4, true)
		end
		d:gameOver()
		T.assertEqual(d.state, STATE.GAME_OVER)
		for i = 1, 100 do
			local evs = d:update(0.5, 4)
			T.assertEqual(#evs, 0, 'aucun evenement apres GAME_OVER (' .. setup .. ')')
		end
		T.assertEqual(#d.queue, 0)
	end
end)

T.test('notifySpawnFailed remet en file et decremente', function()
	local d = newDirector(9)
	advanceUntil(d, function(dd) return dd.state == STATE.SPAWNING end, 20)
	-- consommer un spawn
	local evs = d:update(0.01, 4)
	local spawned = 0
	for _, e in ipairs(evs) do if e.type == 'spawn' then spawned = spawned + 1 end end
	T.assertTrue(spawned >= 1, 'au moins un spawn initial')
	local aliveBefore = d.alive
	local queueBefore = #d.queue
	d:notifySpawnFailed('normal')
	T.assertEqual(d.alive, aliveBefore - 1)
	T.assertEqual(#d.queue, queueBefore + 1)
	T.assertEqual(d.spawnTimer, cfg.spawnRetryDelay, 'backoff apres un spawn refuse')
	-- Regression blocage en tete de file : l'ennemi en echec est remit en QUEUE
	-- de file (pas en tete), sinon un echec repete fige toute la file derriere
	-- lui. File mixte pour distinguer tete et queue.
	d.queue = { 'sprinter', 'tank' }
	d.aliveByCategory = { normal = 1, sprinter = 0, tank = 0 }
	d.alive = 1
	d:notifySpawnFailed('normal')
	T.assertEqual(#d.queue, 3)
	T.assertEqual(d.queue[1], 'sprinter', 'la tete de file ne change pas')
	T.assertEqual(d.queue[2], 'tank')
	T.assertEqual(d.queue[3], 'normal', 'ennemi en echec remit en queue de file')
	T.assertEqual(d.alive, 0, 'total reanalyse depuis les categories')
end)

T.test('chooseSpawnPoint : indices valides et anti-repetition', function()
	local d = newDirector(13)
	local counts = { 0, 0, 0, 0 }
	local lastThree = {}
	for i = 1, 200 do
		local idx = d:chooseSpawnPoint(4)
		T.assertTrue(idx >= 1 and idx <= 4, 'index hors limites')
		counts[idx] = counts[idx] + 1
		lastThree[#lastThree + 1] = idx
		if #lastThree > 3 then table.remove(lastThree, 1) end
		if #lastThree == 3 then
			T.assertFalse(lastThree[1] == lastThree[2] and lastThree[2] == lastThree[3],
				'3 memes points de suite')
		end
	end
	for i = 1, 4 do
		T.assertTrue(counts[i] > 0, 'point ' .. i .. ' jamais utilise')
	end
	T.assertEqual(d:chooseSpawnPoint(0), nil)
end)

T.test('pas de rafale apres blocage au plafond (fix spawnTimer)', function()
	-- sans tiers endormis ni delai : seul le plafond retient la file
	local d = newDirector(17, { sleeperShare = 0, stallTimeout = 0 })
	advanceUntil(d, function(dd) return dd.state == STATE.SPAWNING end, 20)
	-- remplir jusqu'au plafond
	advanceUntil(d, function(dd)
		return dd.alive >= wd.maxAliveForWave(cfg, dd.wave)
	end, 60)
	local maxAlive = wd.maxAliveForWave(cfg, d.wave)
	T.assertEqual(d.alive, maxAlive)
	-- rester bloque 60 secondes au plafond
	for i = 1, 600 do d:update(0.1, 4) end
	T.assertEqual(d.alive, maxAlive)
	-- tuer UN ennemi : au plus 1 spawn au update suivant (pas de rafale)
	d:notifyKilled('normal', 0)
	local evs = d:update(0.1, 4)
	local spawns = 0
	for _, e in ipairs(evs) do if e.type == 'spawn' then spawns = spawns + 1 end end
	T.assertTrue(spawns <= 1, 'rafale de ' .. spawns .. ' spawns apres deblocage')
end)

T.test('arrivées : groupes de 2 à 4 du même point, séparés par la pause', function()
	for _, wave in ipairs({ 1, 4, 12, 30 }) do
		-- plafond hors de cause : on mesure seulement la cadence
		local d = newDirector(wave, { sleeperShare = 0, stallTimeout = 0,
			maxAliveBase = 500, maxAliveCap = 500 })
		d.wave = wave - 1
		local total = 0
		local groups, now, last = {}, 0, -math.huge
		advanceUntil(d, function(dd) return dd.state == STATE.SPAWNING end, 30)
		while d.state == STATE.SPAWNING and now < 600 do
			now = now + 0.05
			for _, e in ipairs(d:update(0.05, 6)) do
				if e.type == 'spawn' then
					total = total + 1
					local pause = now - last
					if pause > cfg.groupMemberDelay + 0.1 then
						groups[#groups + 1] = { n = 0, point = e.point, pause = pause }
					end
					local g = groups[#groups]
					g.n = g.n + 1
					T.assertEqual(e.point, g.point, 'un groupe arrive du même côté')
					last = now
				end
			end
		end
		T.assertTrue(#groups >= 2)
		for i, g in ipairs(groups) do
			T.assertTrue(g.n >= 2 and g.n <= 4, 'vague ' .. wave .. ' groupe ' .. i .. ' de ' .. g.n)
			if i > 1 then
				T.assertTrue(g.pause >= wd.groupIntervalForWave(cfg, wave) - 0.06)
			end
		end
		T.assertEqual(total, d.alive, 'tous arrivés, aucun perdu')
	end
end)

T.test('holdNextGroup : repousse le groupe suivant, jamais celui qui arrive', function()
	local d = newDirector(4, { sleeperShare = 0 })
	advanceUntil(d, function(dd) return dd.state == STATE.SPAWNING end, 30)
	d:update(0.05, 4)
	T.assertTrue(d.groupLeft > 0)
	local before = d.spawnTimer
	d:holdNextGroup(20)
	T.assertEqual(d.spawnTimer, before)
	advanceUntil(d, function(dd) return dd.groupLeft == 0 end, 30)
	d:holdNextGroup(20)
	T.assertNear(d.spawnTimer, 20)
	d:holdNextGroup(3)
	T.assertNear(d.spawnTimer, 20)
end)

T.test('pause : update(0) ne fait avancer aucun timer', function()
	local d = newDirector(19)
	local timerBefore = d.timer
	d:update(0, 4)
	T.assertEqual(d.timer, timerBefore)
	T.assertEqual(d.state, STATE.PREPARATION)
end)

T.test('10 vagues completes simulees : ordre, plafonds, terminaison', function()
	local d = newDirector(23)
	local wavesSeen = {}
	local t = 0
	local dt = 0.05
	local guard = 0
	local killTimer = 0
	while d.wave < 10 and guard < 400000 do
		guard = guard + 1
		local evs = d:update(dt, 4)
		t = t + dt
		for _, e in ipairs(evs) do
			if e.type == 'wave_start' then
				wavesSeen[#wavesSeen + 1] = e.wave
			end
			if e.type == 'spawn' then
				T.assertTrue(d.alive <= wd.maxAliveForWave(cfg, d.wave),
					'plafond depasse vague ' .. d.wave)
			end
		end
		-- joueur simulé : abat un zombie toutes les ~1.5 s, en permanence
		if d.alive > 0 then
			killTimer = killTimer + dt
			if killTimer >= 1.5 then
				killTimer = 0
				d:notifyKilled(livingCategory(d), 100)
			end
		end
	end
	T.assertEqual(d.wave, 10, 'doit atteindre la vague 10 (guard=' .. guard .. ')')
	T.assertEqual(#wavesSeen, 10)
	for i = 1, 10 do
		T.assertEqual(wavesSeen[i], i, 'vague ' .. i .. ' dans l ordre')
	end
end)

T.test('determinisme complet : meme graine => meme sequence de spawns', function()
	local function simulate(seed)
		local d = wd.new(cfg, T.makeRng(seed))
		d:start()
		local seq = {}
		local killTimer = 0
		for i = 1, 4000 do
			local evs = d:update(0.05, 4)
			for _, e in ipairs(evs) do
				if e.type == 'spawn' then
					seq[#seq + 1] = e.wave .. ':' .. e.category .. ':' .. tostring(e.point)
				end
			end
			if d.alive > 0 then
				killTimer = killTimer + 0.05
				if killTimer >= 1.5 then
					killTimer = 0
					d:notifyKilled('normal', 0)
				end
			end
		end
		return table.concat(seq, ',')
	end
	T.assertEqual(simulate(99), simulate(99))
end)

T.test('start : reset complet du score, des kills, de la file et des compteurs', function()
	local d = newDirector(101)
	d.wave = 7
	d.score = 500
	d.wavesCompleted = 4
	d.totalKills.normal = 3
	d.queue = { 'tank' }
	d.lastSpawnPoint = 4
	d.spawnPointRepeat = 2
	d:start()
	T.assertEqual(d.wave, 0)
	T.assertEqual(d.score, 0)
	T.assertEqual(d.wavesCompleted, 0)
	T.assertEqual(d.totalKills.normal, 0)
	T.assertEqual(d.totalKills.sprinter, 0)
	T.assertEqual(d.totalKills.tank, 0)
	T.assertEqual(#d.queue, 0)
	T.assertEqual(#d.spawnQueue, 0)
	T.assertEqual(d.lastSpawnPoint, 0)
	T.assertEqual(d.spawnPointRepeat, 0)
	T.assertEqual(d.state, STATE.PREPARATION)
end)

T.test('aucun point valide : file conservee, aucun spawn ni fin de vague', function()
	local d = newDirector(102)
	local initial = d:update(1000, 0)
	T.assertEqual(#initial, 2)
	T.assertEqual(initial[1].type, 'sleepers')
	T.assertEqual(initial[2].type, 'wave_start')
	T.assertTrue(#d.queue > 0)
	local queued = #d.queue
	for i = 1, 100 do
		local evs = d:update(0.1, 0)
		T.assertEqual(#evs, 0)
	end
	T.assertEqual(#d.queue, queued)
	T.assertEqual(d.alive, 0)
	T.assertEqual(d.state, STATE.SPAWNING)
end)

T.test('dernier spawn refuse : retour SPAWNING et ennemi conserve', function()
	local d = newDirector(103)
	d:update(1000, 4) -- termine la preparation
	d.queue = { 'normal' }
	d.alive = 0
	d.aliveByCategory = { normal = 0, sprinter = 0, tank = 0 }
	d.state = STATE.SPAWNING
	d.spawnTimer = 0
	local evs = d:update(0.01, 4)
	T.assertEqual(#evs, 1)
	T.assertEqual(evs[1].type, 'spawn')
	T.assertEqual(#d.queue, 0)
	T.assertEqual(d.state, STATE.COMBAT)
	d:notifySpawnFailed('normal')
	T.assertEqual(d.state, STATE.SPAWNING)
	T.assertEqual(#d.queue, 1)
	T.assertEqual(d.queue[1], 'normal')
	T.assertEqual(d.alive, 0)
	-- Tant qu'aucun point n'est disponible, impossible de terminer la vague
	-- et le backoff n'est pas efface silencieusement.
	local waiting = d:update(100, 0)
	T.assertEqual(#waiting, 0)
	T.assertEqual(d.state, STATE.SPAWNING)
	T.assertEqual(#d.queue, 1)
	T.assertEqual(d.spawnTimer, cfg.spawnRetryDelay)
	-- Le point redevient valide : pas de retry avant la fin du backoff.
	local early = d:update(cfg.spawnRetryDelay * 0.5, 4)
	T.assertEqual(#early, 0)
	T.assertEqual(#d.queue, 1)
	-- Apres le delai, l'ennemi est retente, pas supprime.
	local retry = d:update(cfg.spawnRetryDelay, 4)
	T.assertEqual(#retry, 1)
	T.assertEqual(retry[1].type, 'spawn')
	T.assertEqual(retry[1].category, 'normal')
end)

T.test('COMBAT avec file non vide : retour SPAWNING sans wave_end', function()
	local d = newDirector(104)
	d.wave = 1
	d.waveActive = true
	d.state = STATE.COMBAT
	d.queue = { 'sprinter' }
	d.alive = 0
	d.endTimer = cfg.endDelay
	local evs = d:update(100, 4)
	T.assertEqual(#evs, 0)
	T.assertEqual(d.state, STATE.SPAWNING)
	T.assertEqual(#d.queue, 1)
	T.assertEqual(d.endTimer, 0)
end)

T.test('file vide sans point : transition COMBAT et fin de vague non bloquees', function()
	local d = newDirector(105)
	d.wave = 1
	d.waveActive = true
	d.state = STATE.SPAWNING
	d.queue = {}
	d.alive = 0
	d.aliveByCategory = { normal = 0, sprinter = 0, tank = 0 }
	local empty = d:update(0, 0)
	T.assertEqual(#empty, 0)
	T.assertEqual(d.state, STATE.COMBAT)
	local events = d:update(cfg.endDelay, 0)
	T.assertEqual(d.state, STATE.INTERMISSION)
	T.assertEqual(#events, 2)
	T.assertEqual(events[1].type, 'wave_end')
	T.assertEqual(events[2].type, 'intermission_start')
end)

T.test('wave_start : direction et angle deterministes, tirages dans un ordre fixe', function()
	local function runWithChance(chance)
		local c = {}
		for k, v in pairs(cfg) do c[k] = v end
		c.directionalChance = chance
		-- RNG constant : composeWave reste valide et les deux tirages de
		-- direction valent tous deux 0.5, quel que soit le resultat du premier.
		local d = wd.new(c, function() return 0.5 end)
		d:start()
		local events = d:update(c.preparationTime, 4)
		T.assertEqual(#events, 2)
		T.assertEqual(events[2].type, 'wave_start')
		return events[2], d
	end
	local dispersed = runWithChance(0)
	T.assertEqual(dispersed.directional, false)
	T.assertNear(dispersed.angle, math.pi)
	local directional, d = runWithChance(1)
	T.assertEqual(directional.directional, true)
	T.assertNear(directional.angle, math.pi)
	T.assertEqual(d.waveDirectional, true)
	T.assertNear(d.waveAngle, math.pi)
	d:start()
	T.assertEqual(d.waveDirectional, false)
	T.assertEqual(d.waveAngle, nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
