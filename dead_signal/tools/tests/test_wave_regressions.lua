-- DEAD SIGNAL — tests de regression du directeur de vagues
-- Bug utilisateur : « les zombies ne spawnent plus après la première vague ».
--
-- Causes racine couvertes ici (logique pure de wave_director.lua) :
--  RC1 — Blocage en tete de file : notifySpawnFailed remettait l'ennemi en
--        TETE de file alors que la boucle de spawn consomme en tete. Un spawn
--        en echec repete etait retente en boucle et TOUT ce qui attendait
--        derriere lui ne spawnait jamais (vague 2 figee, file pleine).
--  RC2 — Fuite de comptage : alive est incremente a l'EMISSION de l'evenement
--        spawn ; si le controleur perd l'evenement (exception avalee par le
--        pcall du hook), personne ne decremente -> alive fantome, plafond
--        atteint sans evenements spawn ou vague jamais terminee. Mitigation :
--        wave_director:syncAlive(counts), a appeler par le controleur.
--  RC3 — Desynchronisation alive / aliveByCategory : les decrements bornes
--        independants pouvaient faire deriver le total (garde de notifyKilled
--        qui bloque alors le decremente definitivement). Desormais alive est
--        reanalyse depuis les categories a chaque modification.
--
-- Execution : luajit test_wave_regressions.lua (depuis tools/tests/)
-- ou via run_tests.sh. Aucun acces a l'API du jeu requis.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local config = require('scripts/config')
local wd = require('scripts/wave_director')

local cfg = config.waves
local STATE = wd.STATE

local function sumCategories(d)
	local sum = 0
	for _, category in ipairs(wd.CATEGORIES) do
		sum = sum + (d.aliveByCategory[category] or 0)
	end
	return sum
end

--- Mock fidele du controleur : traite les evenements du directeur comme
-- controller:update (spawn reussi, ou notifySpawnFailed si le spawn echoue),
-- simule un joueur qui abat un zombie toutes les killInterval secondes
-- (notifyKilled), et peut perdre des evenements spawn (exception avalee par
-- le pcall du hook de update : ni spawn reel, ni notifySpawnFailed).
-- @param d directeur (deja started)
-- @param opts failCategory/failFromWave : categorie dont tout spawn echoue ;
--        loseEventRate : proportion d'evenements spawn perdus ;
--        stopPredicate(d, stats) : arret anticipe ; maxSeconds ; killInterval
-- @return stats {spawnsByWave, waveStarts, waveEnds, lostEvents, failedSpawns, ...}
local function simulateWithController(d, opts)
	opts = opts or {}
	local maxSeconds = opts.maxSeconds or 600
	local dt = 0.05
	local killInterval = opts.killInterval or 1.5
	local failCategory = opts.failCategory
	local failFromWave = opts.failFromWave or 1
	local loseEventRate = opts.loseEventRate or 0
	local loseRng = T.makeRng(opts.loseSeed or 12345)
	local zombies = {}   -- mock de controller.zombies : {category, wave}
	local stats = {
		spawnsByWave = {}, waveStarts = {}, waveEnds = {},
		lostEvents = 0, failedSpawns = 0,
	}
	local t = 0
	local killTimer = 0
	while t < maxSeconds do
		local evs = d:update(dt, opts.pointCount or 4)
		for _, e in ipairs(evs) do
			if e.type == 'wave_start' then
				stats.waveStarts[#stats.waveStarts + 1] = e.wave
			elseif e.type == 'spawn' then
				if loseRng() < loseEventRate then
					-- evenement PERDU : le directeur a compte le vivant,
					-- le controleur ne spawne rien et ne notifie rien.
					stats.lostEvents = stats.lostEvents + 1
				elseif e.category == failCategory and e.wave >= failFromWave then
					stats.failedSpawns = stats.failedSpawns + 1
					d:notifySpawnFailed(e.category)
				else
					zombies[#zombies + 1] = { category = e.category, wave = e.wave }
					stats.spawnsByWave[e.wave] = (stats.spawnsByWave[e.wave] or 0) + 1
				end
			elseif e.type == 'wave_end' then
				stats.waveEnds[#stats.waveEnds + 1] = e.wave
			end
		end
		-- joueur simule : abat un zombie vivant toutes les killInterval s
		killTimer = killTimer + dt
		if killTimer >= killInterval and #zombies > 0 then
			killTimer = 0
			local z = table.remove(zombies, 1)
			d:notifyKilled(z.category, 100)
		end
		if opts.stopPredicate and opts.stopPredicate(d, stats) then break end
		t = t + dt
	end
	stats.zombiesLeft = #zombies
	stats.t = t
	return stats
end

-- ---------------------------------------------------------------------------
-- R1 — Sequence complete demandee : vague 1 terminee -> intermission ->
-- vague 2 -> spawns, avec files d'attente, ennemis vivants, notifications de
-- mort, puis redemarrage (start) et nouveau cycle complet.
-- ---------------------------------------------------------------------------
T.test('R1 cycle de bout en bout : vague 1 -> intermission -> vague 2 -> spawns -> redemarrage', function()
	local d = wd.new(cfg, T.makeRng(7))
	d:start()
	T.assertEqual(d.state, STATE.PREPARATION)
	-- --- run 1 : jusqu'a des spawns de la vague 2 ---
	local stats = simulateWithController(d, {
		stopPredicate = function(dd, st) return (st.spawnsByWave[2] or 0) >= 3 end,
		maxSeconds = 400,
	})
	T.assertEqual(#stats.waveStarts, 2, 'deux wave_start (vagues 1 et 2)')
	T.assertEqual(stats.waveStarts[1], 1)
	T.assertEqual(stats.waveStarts[2], 2)
	T.assertTrue((stats.spawnsByWave[1] or 0) > 0, 'la vague 1 a spawne')
	T.assertTrue((stats.spawnsByWave[2] or 0) >= 3, 'la vague 2 spawn des ennemis')
	T.assertTrue(#stats.waveEnds >= 1, 'la vague 1 s est terminee (wave_end)')
	T.assertEqual(stats.waveEnds[1], 1, 'wave_end de la vague 1')
	T.assertTrue(d.wavesCompleted >= 1, 'wavesCompleted incremente')
	T.assertEqual(d.wave, 2, 'directeur en vague 2')
	-- files d'attente et ennemis vivants coherents a l'arret
	T.assertEqual(d.alive, sumCategories(d), 'invariant alive == somme categories')
	T.assertEqual(d.alive, stats.zombiesLeft, 'vivants directeur == vivants reels du mock')
	T.assertTrue(d.totalKills.normal + d.totalKills.sprinter + d.totalKills.tank > 0,
		'notifications de mort comptabilisees')
	-- --- redemarrage : une nouvelle run complete doit rejouer le cycle ---
	d:start()
	T.assertEqual(d.state, STATE.PREPARATION)
	T.assertEqual(d.wave, 0)
	T.assertEqual(#d.queue, 0, 'file vide apres redemarrage')
	T.assertEqual(d.alive, 0, 'aucun vivant apres redemarrage')
	local stats2 = simulateWithController(d, {
		stopPredicate = function(dd, st) return (st.spawnsByWave[2] or 0) >= 3 end,
		maxSeconds = 400,
	})
	T.assertTrue((stats2.spawnsByWave[1] or 0) > 0, 'run 2 : la vague 1 spawn')
	T.assertTrue((stats2.spawnsByWave[2] or 0) >= 3, 'run 2 : la vague 2 spawn')
	T.assertTrue(#stats2.waveEnds >= 1, 'run 2 : la vague 1 se termine')
end)

-- ---------------------------------------------------------------------------
-- R2 — REGRESSION RC1 : un spawn en echec repete ne doit pas figer la file.
-- File mixte construite a la main : le sprinter en tete echoue TOUJOURS.
-- Sur l'ancien code (reinsertion en tete), les deux normaux ne spawnaient
-- JAMAIS ; le directeur retentait le sprinter en boucle infinie.
-- ---------------------------------------------------------------------------
T.test('R2 REGRESSION blocage tete de file : echec repete d un spawn ne fige pas la file', function()
	local d = wd.new(cfg, T.makeRng(42))
	d:start()
	d:update(cfg.preparationTime, 4) -- termine la preparation (vague 1)
	-- etat manuel : vague 2 en SPAWNING, file mixte, sprinter en tete
	d.wave = 2
	d.state = STATE.SPAWNING
	d.waveActive = true
	d.queue = { 'sprinter', 'normal', 'normal' }
	d.alive = 0
	d.aliveByCategory = { normal = 0, sprinter = 0, tank = 0 }
	d.spawnTimer = 0
	d.endTimer = 0
	-- mock controleur : TOUT spawn sprinter echoue (spawnZombie -> nil)
	local spawnedNormals = 0
	local sprinterRetries = 0
	local t = 0
	while t < 30 do
		local evs = d:update(0.05, 4)
		for _, e in ipairs(evs) do
			if e.type == 'spawn' then
				if e.category == 'sprinter' then
					sprinterRetries = sprinterRetries + 1
					d:notifySpawnFailed(e.category)
				else
					spawnedNormals = spawnedNormals + 1
					d:notifyKilled(e.category, 0) -- joueur tue aussitot
				end
			end
		end
		t = t + 0.05
	end
	T.assertTrue(sprinterRetries > 0, 'le sprinter en echec a bien ete retente')
	T.assertEqual(spawnedNormals, 2,
		'les normaux derriere le sprinter en echec doivent spawner (anc. code : 0)')
	T.assertEqual(d.alive, sumCategories(d), 'invariant alive == somme categories')
end)

-- ---------------------------------------------------------------------------
-- R3 — REGRESSION RC1 en conditions reelles : simulation complete ou TOUT
-- spawn sprinter echoue a partir de la vague 2 (classe inutilisable cote
-- controleur, point invalide persistant, etc.). La vague 1 (13 normaux) se
-- déroule normalement ; la vague 2 doit quand meme spawner ses normaux.
-- Sur l'ancien code, des qu'un sprinter arrivait en tete de file, plus
-- rien ne spawnait (vague 2 figee, file pleine) — symptome utilisateur.
-- ---------------------------------------------------------------------------
T.test('R3 REGRESSION vague 2 figee : echec permanent des sprinters ne bloque pas les normaux', function()
	local d = wd.new(cfg, T.makeRng(7))
	d:start()
	local stats = simulateWithController(d, {
		failCategory = 'sprinter',
		failFromWave = 2,
		stopPredicate = function(dd, st)
			return (st.spawnsByWave[2] or 0) >= 5 and st.failedSpawns >= 1
		end,
		maxSeconds = 300,
	})
	T.assertTrue((stats.spawnsByWave[1] or 0) > 0, 'la vague 1 a spawne normalement')
	T.assertTrue(#stats.waveEnds >= 1, 'la vague 1 s est terminee')
	T.assertTrue(stats.failedSpawns > 0, 'des spawns sprinter ont echoue (scenario acté)')
	T.assertTrue((stats.spawnsByWave[2] or 0) >= 5,
		'les autres ennemis de la vague 2 spawnent malgre les sprinters en echec (anc. code : 0)')
end)

-- ---------------------------------------------------------------------------
-- R4 — REGRESSION RC2 : fuite de comptage sur evenements spawn perdus.
-- Le directeur compte le vivant a l'emission ; si le controleur perd
-- l'evenement, le compteur derive au-dessus de la realite et la vague reste
-- figee en COMBAT (alive fantome > 0 pour toujours). syncAlive retablit la
-- progression. Sur l'ancien code : pas de syncAlive (methode absente) et
-- compteur qui derive definitivement.
-- ---------------------------------------------------------------------------
T.test('R4 REGRESSION fuite de comptage : syncAlive retablit la progression de la vague', function()
	local d = wd.new(cfg, T.makeRng(7))
	d:start()
	d:update(cfg.preparationTime, 4) -- wave_start 1
	-- phase 1 : evenements spawn PERDUS (exception avalee cote controleur)
	local lost = 0
	local t = 0
	while t < 30 and lost < 5 do
		local evs = d:update(0.05, 4)
		for _, e in ipairs(evs) do
			if e.type == 'spawn' then lost = lost + 1 end -- ni spawn, ni notification
		end
		t = t + 0.05
	end
	T.assertTrue(lost > 0, 'au moins un evenement perdu simule')
	T.assertTrue(d.alive > 0, 'le compteur a derive au-dessus de la realite (0 vivant reel)')
	T.assertEqual(d.alive, lost, 'autant de vivants fantomes que d evenements perdus')
	-- sans reconciliation la vague resterait figee : verifions que le director
	-- ne progresse pas tout seul (comportement documente, d'ou syncAlive)
	local before = d.wavesCompleted
	for i = 1, 100 do d:update(0.1, 4) end
	T.assertEqual(d.wavesCompleted, before, 'sans syncAlive la vague ne se termine pas')
	-- phase 2 : le controleur reconcilie avec les comptes REELS (liste vide)
	d:syncAlive({ normal = 0, sprinter = 0, tank = 0 })
	T.assertEqual(d.alive, 0, 'compteur realigne sur la realite')
	T.assertEqual(sumCategories(d), 0)
	-- phase 3 : la vague peut maintenant se terminer et la suivante spawner
	local stats = simulateWithController(d, {
		stopPredicate = function(dd, st) return (st.spawnsByWave[2] or 0) >= 1 end,
		maxSeconds = 200,
	})
	T.assertTrue(#stats.waveEnds >= 1, 'wave_end emis apres reconciliation')
	T.assertTrue((stats.spawnsByWave[2] or 0) >= 1, 'la vague 2 spawn apres reconciliation')
	-- syncAlive est sans effet en GAME_OVER et tolere les entrees invalides
	d:gameOver()
	d:syncAlive({ normal = 99, sprinter = 99, tank = 99 })
	T.assertEqual(d.alive, 0, 'syncAlive ignore en GAME_OVER')
	d:start()
	d:syncAlive('invalide')
	T.assertEqual(d.alive, 0, 'syncAlive tolere un argument invalide')
end)

-- ---------------------------------------------------------------------------
-- R5 — REGRESSION RC3 : invariant structurel alive == somme(aliveByCategory).
-- Partie A : scenario deterministe minimal — un notifySpawnFailed pour une
-- categorie a zero alors qu'une autre categorie compte des vivants. Sur
-- l'ancien code, le decrement borne independant du total (alive = max(0,
-- alive-1)) desynchronisait le total de la somme des categories ; la garde de
-- notifyKilled pouvait ensuite bloquer tout decremente definitif (vague
-- jamais terminee ou plafond jamais atteint). Desormais le total est
-- reanalyse depuis les categories : il ne peut plus deriver.
-- Partie B : fuzz deterministe large en filet de securite.
-- ---------------------------------------------------------------------------
T.test('R5 REGRESSION invariant alive == somme categories sous notifications mixtes', function()
	-- --- partie A : scenario minimal deterministe ---
	local d = wd.new(cfg, T.makeRng(11))
	d:start()
	d.wave = 1
	d.state = STATE.SPAWNING
	d.waveActive = true
	d.alive = 1
	d.aliveByCategory = { normal = 0, sprinter = 0, tank = 1 } -- 1 tank vivant
	d.queue = { 'normal' }
	-- echec de spawn d'une categorie a zero : le total ne doit PAS bouger
	-- (ancien code : alive passait a 0 alors que le tank comptait toujours)
	d:notifySpawnFailed('normal')
	T.assertEqual(d.alive, sumCategories(d),
		'total desynchronise de la somme des categories (anc. code : 0 ~= 1)')
	T.assertEqual(d.alive, 1, 'le tank vivant reste compte')
	T.assertEqual(d.aliveByCategory.tank, 1)
	-- une mort notifiee pour une categorie a zero ne doit pas non plus deriver
	d:notifyKilled('normal', 0)
	T.assertEqual(d.alive, sumCategories(d))
	T.assertEqual(d.alive, 1, 'la garde de categorie a zero preserve le total')
	-- --- partie B : fuzz deterministe large ---
	local rng = T.makeRng(1)
	local d2 = wd.new(cfg, rng)
	d2:start()
	local cats = { 'normal', 'sprinter', 'tank' }
	local function pick()
		return cats[1 + math.floor(rng() * 3)]
	end
	for i = 1, 400 do
		local op = rng()
		if op < 0.4 then
			d2:update(0.1, 4)
		elseif op < 0.7 then
			d2:notifyKilled(pick(), 0)
		else
			d2:notifySpawnFailed(pick())
		end
		T.assertEqual(d2.alive, sumCategories(d2), 'invariant viole au pas ' .. i)
		T.assertTrue(d2.alive >= 0, 'alive negatif au pas ' .. i)
		for _, c in ipairs(cats) do
			T.assertTrue((d2.aliveByCategory[c] or 0) >= 0,
				'compteur negatif ' .. c .. ' au pas ' .. i)
		end
	end
end)

-- ---------------------------------------------------------------------------
-- R6 — Redemarrage apres GAME_OVER en pleine vague 2 : plus aucun evenement,
-- puis start() rejoue un cycle complet avec spawns.
-- ---------------------------------------------------------------------------
T.test('R6 redemarrage apres GAME_OVER en pleine vague : cycle complet rejouable', function()
	local d = wd.new(cfg, T.makeRng(31))
	d:start()
	-- jouer jusqu'a la vague 2 en cours de spawn
	local stats = simulateWithController(d, {
		stopPredicate = function(dd, st) return dd.wave == 2 and dd.state == STATE.SPAWNING end,
		maxSeconds = 300,
	})
	T.assertEqual(d.wave, 2, 'en vague 2 avant la mort')
	-- mort du joueur : GAME_OVER -> plus aucun evenement
	d:gameOver()
	T.assertEqual(d.state, STATE.GAME_OVER)
	for i = 1, 50 do
		T.assertEqual(#d:update(0.1, 4), 0, 'aucun evenement apres GAME_OVER')
	end
	-- redemarrage
	d:start()
	T.assertEqual(d.state, STATE.PREPARATION)
	T.assertEqual(d.wave, 0)
	T.assertEqual(d.wavesCompleted, 0)
	T.assertEqual(d.score, 0)
	local stats2 = simulateWithController(d, {
		stopPredicate = function(dd, st) return (st.spawnsByWave[2] or 0) >= 2 end,
		maxSeconds = 400,
	})
	T.assertTrue((stats2.spawnsByWave[1] or 0) > 0, 'apres redemarrage : vague 1 spawn')
	T.assertTrue((stats2.spawnsByWave[2] or 0) >= 2, 'apres redemarrage : vague 2 spawn')
	T.assertTrue(#stats2.waveEnds >= 1, 'apres redemarrage : wave_end emis')
end)

-- ---------------------------------------------------------------------------
-- R7 — Determinisme par graine PRESERVE, y compris avec des echecs de spawn :
-- meme graine => meme sequence d'evenements spawn (categories et points).
-- ---------------------------------------------------------------------------
T.test('R7 determinisme preserve avec echecs de spawn : meme graine -> meme sequence', function()
	local function simulate(seed)
		local d = wd.new(cfg, T.makeRng(seed))
		d:start()
		local failRng = T.makeRng(seed * 7 + 1)
		local seq = {}
		local zombies = 0
		local killTimer = 0
		for i = 1, 4000 do
			local evs = d:update(0.05, 4)
			for _, e in ipairs(evs) do
				if e.type == 'spawn' then
					seq[#seq + 1] = e.wave .. ':' .. e.category .. ':' .. tostring(e.point)
					if failRng() < 0.3 then
						d:notifySpawnFailed(e.category)
					else
						zombies = zombies + 1
					end
				end
			end
			killTimer = killTimer + 0.05
			if killTimer >= 1.5 and zombies > 0 then
				killTimer = 0
				zombies = zombies - 1
				local cat = 'normal'
				if d.aliveByCategory.tank > 0 then cat = 'tank'
				elseif d.aliveByCategory.sprinter > 0 then cat = 'sprinter' end
				d:notifyKilled(cat, 0)
			end
		end
		return table.concat(seq, ',')
	end
	T.assertEqual(simulate(99), simulate(99), 'meme graine => meme sequence')
	T.assertEqual(simulate(123), simulate(123), 'meme graine => meme sequence (bis)')
end)

-- ---------------------------------------------------------------------------
-- R8 — Vagues infinies et plafonds PRESERVES avec 25 % d'echecs de spawn
-- aleatoires : le plafond de vivants n'est jamais depasse et la progression
-- continue (pas de double increment de vague, pas de blocage).
-- ---------------------------------------------------------------------------
T.test('R8 vagues infinies et plafonds preserves avec echecs de spawn mixtes', function()
	local d = wd.new(cfg, T.makeRng(5))
	d:start()
	local failRng = T.makeRng(777)
	local zombies = 0
	local t = 0
	local waveStarts = {}
	while d.wave < 12 and t < 3000 do
		local evs = d:update(0.05, 4)
		for _, e in ipairs(evs) do
			if e.type == 'wave_start' then
				waveStarts[#waveStarts + 1] = e.wave
			elseif e.type == 'spawn' then
				T.assertTrue(d.alive <= wd.maxAliveForWave(cfg, d.wave),
					'plafond depasse vague ' .. d.wave .. ' : ' .. d.alive)
				if failRng() < 0.25 then
					d:notifySpawnFailed(e.category)
				else
					zombies = zombies + 1
				end
			end
		end
		-- joueur simule : abat tout des que possible
		while zombies > 0 and d.alive > 0 do
			local cat = 'normal'
			if d.aliveByCategory.tank > 0 then cat = 'tank'
			elseif d.aliveByCategory.sprinter > 0 then cat = 'sprinter' end
			d:notifyKilled(cat, 0)
			zombies = zombies - 1
		end
		t = t + 0.05
	end
	T.assertEqual(d.wave, 12, 'atteint la vague 12 malgre 25 % d echecs (t=' .. string.format('%.1f', t) .. ')')
	T.assertEqual(#waveStarts, 12, 'un wave_start par vague')
	for i = 1, 12 do
		T.assertEqual(waveStarts[i], i, 'pas de double increment : vague ' .. i .. ' dans l ordre')
	end
	T.assertEqual(d.alive, sumCategories(d), 'invariant alive == somme categories')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
