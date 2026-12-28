-- DEAD SIGNAL — tests de progression des vagues (non-régression « arrêt après
-- la vague 1 » + configurations x3 + robustesse des compteurs).
--
-- DIAGNOSTIC DOCUMENTÉ (passe lecture seule, captures playtest_final_build) :
-- les « arrêts après la première vague » observés en jeu sont des MORTS DU
-- JOUEUR en vague 1 (écran « YOU ARE DEAD — Waves survived : 0 », captures
-- 21_contact_or_death.png 0:55 seed 172274 et round2_13_after_shots.png 0:42
-- seed 116458) suivies d'un restart. onPlayerDeath -> director:gameOver() ->
-- plus aucun événement. Ce n'est PAS un arrêt du directeur : ce fichier
-- verrouille la progression chez un joueur qui tue (P1) et documente
-- séparément le Game Over/restart (P9).
--
-- Le mock ci-dessous réplique à l'identique la logique de controller.lua :
--   controller:update (director:update -> événements -> spawn/notifySpawnFailed)
--   handleEvent DIED (notifyZombieKilled + retrait de la liste)
--   pruneZombies (détection dead + notifyZombieKilled + syncAlive)
--   isCurrentWaveZombie / notifyZombieKilled (ambient / converted exclus)
--   planSleepers (deux groupes endormis complétés à leur taille cible)
-- Exécution : luajit test_wave_progression.lua (depuis tools/tests/).
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local config = require('scripts/config')
local wd = require('scripts/wave_director')

local STATE = wd.STATE
local CATS = wd.CATEGORIES
local cfg = config.waves

-- ---------------------------------------------------------------------------
-- Mock contrôleur fidèle (logique pure, aucun accès à l'API du jeu)
-- ---------------------------------------------------------------------------
local Controller = {}
Controller.__index = Controller

function Controller.new(seed, opts)
	opts = opts or {}
	local self = setmetatable({}, Controller)
	self.rng = T.makeRng(seed)
	self.director = wd.new(cfg, self.rng)
	self.director:start()
	-- Quatre marqueurs et un départ d'essai : distances 687-1203 px
	-- (> minDistance 500).
	self.spawnPoints = {
		{ x = 40, y = 264 }, { x = 376, y = 520 },
		{ x = 952, y = 1096 }, { x = 40, y = 808 },
	}
	self.playerX, self.playerY = 328, 1432
	self.minDist = config.spawn.minDistanceFromPlayer or 500
	self.zombies = {}          -- entrées {actor, category, wave, ambient, converted, dead}
	self.actorSeq = 0
	self.gameTime = 0
	self.playerDead = false
	self.killTimer = 0
	self.stats = {
		waveStarts = {}, waveEnds = {}, spawnsByWave = {},
		diedReceived = 0, diedMissed = 0, pruneNotifies = 0,
		spawnFailures = 0, maxQueueSeen = 0, maxAliveSeen = 0,
		invariantViolations = 0, negativeCounters = 0, ceilingViolations = 0,
	}
	self.opts = {
		killInterval = opts.killInterval or 1.5,
		diedDelivery = opts.diedDelivery,        -- nil = DIED toujours reçu
		spawnFailRate = opts.spawnFailRate or 0,
		failRng = T.makeRng(seed * 31 + 7),
		diedRng = T.makeRng(seed * 17 + 3),
		convertedPerWave = opts.convertedPerWave or 0,
		playerDeathAt = opts.playerDeathAt,      -- nil = joueur immortel
		maxSeconds = opts.maxSeconds or 3600,
	}
	return self
end

function Controller:addEntry(category, wave, flags)
	self.actorSeq = self.actorSeq + 1
	local e = {
		actor = self.actorSeq, category = category, wave = wave,
		ambient = flags and flags.ambient or nil,
		converted = flags and flags.converted or nil,
		dormant = flags and flags.dormant or nil,
		group = flags and flags.group or nil,
		dead = false,
	}
	self.zombies[#self.zombies + 1] = e
	return e
end

-- copie conforme de controller:isCurrentWaveZombie
function Controller:isCurrentWaveZombie(z)
	return z ~= nil and not z.converted and not z.ambient
		and self.director ~= nil and z.wave == self.director.wave
end

-- copie conforme de controller:notifyZombieKilled
function Controller:notifyZombieKilled(z)
	if not self.director or not z then return end
	local zcfg = config.zombies[z.category]
	if self:isCurrentWaveZombie(z) then
		self.director:notifyKilled(z.category, zcfg and zcfg.score or 0)
		return
	end
	if not z.converted then
		self.director.totalKills[z.category] = (self.director.totalKills[z.category] or 0) + 1
		self.director.score = (self.director.score or 0) + (zcfg and zcfg.score or 0)
	end
	self.director:noteActivity()
end

-- copie conforme de controller:planSleepers, placement immédiat
function Controller:planSleepers(ev)
	local have = { lurker = 0, statue = 0 }
	for _, z in ipairs(self.zombies) do
		if z.dormant and have[z.group] then have[z.group] = have[z.group] + 1 end
	end
	local room = cfg.maxAliveCap - #self.zombies
	for _, group in ipairs({ 'lurker', 'statue' }) do
		local list = group == 'lurker' and ev.lurkers or ev.statues
		for i = have[group] + 1, #list do
			if room > 0 then
				room = room - 1
				self:addEntry(list[i], ev.wave, { ambient = true, dormant = true, group = group })
			else
				self.director:returnToWave(list[i])
			end
		end
	end
end

-- copie conforme du bloc DIED de controller:handleEvent
function Controller:onDied(actorId)
	for i, z in ipairs(self.zombies) do
		if z.actor == actorId then
			self:notifyZombieKilled(z)
			self.stats.diedReceived = self.stats.diedReceived + 1
			table.remove(self.zombies, i)
			return true
		end
	end
	return false
end

-- copie conforme de controller:pruneZombies (avec syncAlive)
function Controller:pruneZombies()
	local alive = {}
	for _, z in ipairs(self.zombies) do
		if not z.dead then
			alive[#alive + 1] = z
		else
			-- DIED manquant : filet de sécurité du prune
			self:notifyZombieKilled(z)
			self.stats.pruneNotifies = self.stats.pruneNotifies + 1
		end
	end
	self.zombies = alive
	if self.director and self.director.syncAlive then
		local counts, others = wd.newCounts(), 0
		for _, z in ipairs(alive) do
			if self:isCurrentWaveZombie(z) then
				counts[z.category] = (counts[z.category] or 0) + 1
			elseif not z.converted then
				others = others + 1
			end
		end
		self.director:syncAlive(counts, others)
	end
end

-- copie conforme du traitement des événements dans controller:update
function Controller:processEvents(events)
	for _, ev in ipairs(events) do
		if ev.type == 'sleepers' then
			self:planSleepers(ev)
		elseif ev.type == 'wave_start' then
			self.stats.waveStarts[#self.stats.waveStarts + 1] = ev.wave
			for i = 1, self.opts.convertedPerWave do
				self:addEntry('normal', 0, { converted = true })
			end
		elseif ev.type == 'spawn' then
			-- spawnZombie : vérification de distance réelle du marqueur
			local point = self.spawnPoints[ev.point]
			local okDist = false
			if point then
				local dx, dy = point.x - self.playerX, point.y - self.playerY
				okDist = (dx * dx + dy * dy) >= self.minDist * self.minDist
			end
			local fail = self.opts.failRng() < self.opts.spawnFailRate
			if not point or not okDist or fail then
				self.stats.spawnFailures = self.stats.spawnFailures + 1
				self.director:notifySpawnFailed(ev.category)
			else
				-- spawnZombieAt : wave lue sur le directeur AU MOMENT du spawn
				local wave = self.director and self.director.wave or 1
				if wave < 1 then wave = 1 end
				self:addEntry(ev.category, wave)
				self.stats.spawnsByWave[ev.wave] = (self.stats.spawnsByWave[ev.wave] or 0) + 1
			end
		elseif ev.type == 'wave_end' then
			self.stats.waveEnds[#self.stats.waveEnds + 1] = ev.wave
		end
	end
	if #self.director.queue > self.stats.maxQueueSeen then
		self.stats.maxQueueSeen = #self.director.queue
	end
	if self.director.alive > self.stats.maxAliveSeen then
		self.stats.maxAliveSeen = self.director.alive
	end
end

-- invariants vérifiés JUSTE APRÈS pruneZombies (comme controller:update).
-- Après le prune, toutes les entrées restantes sont vivantes.
function Controller:checkInvariants()
	local d = self.director
	local sum = 0
	for _, c in ipairs(CATS) do
		local n = d.aliveByCategory[c] or 0
		if n < 0 then self.stats.negativeCounters = self.stats.negativeCounters + 1 end
		sum = sum + n
	end
	if d.alive ~= sum then self.stats.invariantViolations = self.stats.invariantViolations + 1 end
	if d.alive < 0 then self.stats.negativeCounters = self.stats.negativeCounters + 1 end
	local real = 0
	for _, z in ipairs(self.zombies) do
		if self:isCurrentWaveZombie(z) then real = real + 1 end
	end
	if d.state ~= STATE.GAME_OVER and d.alive ~= real then
		self.stats.invariantViolations = self.stats.invariantViolations + 1
	end
	if d.alive > wd.maxAliveForWave(cfg, d.wave)
		or d.alive + d.others > cfg.maxAliveCap + cfg.waveRoomMin then
		self.stats.ceilingViolations = self.stats.ceilingViolations + 1
	end
end

-- joueur simulé : abat une entrée vivante (vague courante d'abord)
function Controller:playerKill()
	local pick = nil
	for _, z in ipairs(self.zombies) do
		if not z.dead and self:isCurrentWaveZombie(z) then pick = z break end
	end
	if not pick then
		for _, z in ipairs(self.zombies) do
			if not z.dead then pick = z break end
		end
	end
	if not pick then return false end
	pick.dead = true
	local deliver = true
	if self.opts.diedDelivery ~= nil then
		deliver = self.opts.diedRng() < self.opts.diedDelivery
	end
	if deliver then
		self:onDied(pick.actor)
	else
		self.stats.diedMissed = self.stats.diedMissed + 1
		-- l'entrée reste avec dead=true : le prune la détectera au pas suivant
	end
	return true
end

function Controller:step(dt)
	self.gameTime = self.gameTime + dt
	if not self.playerDead and self.opts.playerDeathAt
		and self.gameTime >= self.opts.playerDeathAt then
		self.playerDead = true
		self.director:gameOver()   -- onPlayerDeath
	end
	if self.playerDead then return end
	local events = self.director:update(dt, #self.spawnPoints)
	self:processEvents(events)
	self:pruneZombies()
	self:checkInvariants()
	self.killTimer = self.killTimer + dt
	if self.killTimer >= self.opts.killInterval then
		self.killTimer = 0
		self:playerKill()
	end
end

function Controller:run()
	local dt = 0.05
	local t = 0
	while t < self.opts.maxSeconds and not self.playerDead do
		self:step(dt)
		t = t + dt
	end
	return self.stats
end

local function sumKills(d)
	local n = 0
	for _, c in ipairs(CATS) do n = n + d.totalKills[c] end
	return n
end

local function countOf(comp, cat)
	local n = 0
	for _, c in ipairs(comp) do if c == cat then n = n + 1 end end
	return n
end

local function costOf(comp)
	local cost = 0
	for _, c in ipairs(comp) do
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

-- ---------------------------------------------------------------------------
-- P1 — NON-RÉGRESSION « pas d'arrêt après la vague 1 chez un joueur qui tue »
-- ---------------------------------------------------------------------------
T.test('P1 progression : un joueur qui tue enchaîne au moins 10 vagues sans arrêt', function()
	local c = Controller.new(7, { killInterval = 1.5, maxSeconds = 3600 })
	local st = c:run()
	local d = c.director
	T.assertTrue(#st.waveStarts >= 10, 'au moins 10 wave_start (obtenu ' .. #st.waveStarts .. ')')
	local ordered = true
	for i = 1, #st.waveStarts do
		if st.waveStarts[i] ~= i then ordered = false end
	end
	T.assertTrue(ordered, 'wave_start dans l ordre 1,2,3,...')
	T.assertTrue(#st.waveEnds >= 9, 'au moins 9 wave_end (obtenu ' .. #st.waveEnds .. ')')
	T.assertEqual(st.waveEnds[1], 1, 'la vague 1 se termine (wave_end 1)')
	T.assertEqual(st.invariantViolations, 0, 'invariant alive==somme==réel tenu')
	T.assertEqual(st.negativeCounters, 0, 'aucun compteur négatif')
	T.assertEqual(st.ceilingViolations, 0, 'plafond de vivants jamais dépassé')
	T.assertTrue(sumKills(d) > 0, 'kills comptabilisés')
	T.assertTrue(d.wavesCompleted >= 9, 'wavesCompleted >= 9 (obtenu ' .. d.wavesCompleted .. ')')
end)

-- ---------------------------------------------------------------------------
-- P2 — Compositions : coût exact, file bornée
-- ---------------------------------------------------------------------------
T.test('P2 compositions : vague 1 = 19 zombies, coût == budget, file bornée', function()
	T.assertEqual(#wd.composeWave(cfg, 1, T.makeRng(42)), 19)
	-- coût == budget et aucun coût négatif sur 1..120, file bornée par le cap
	for w = 1, 120 do
		local comp = wd.composeWave(cfg, w, T.makeRng(w * 7 + 3))
		local cost = costOf(comp)
		T.assertEqual(cost, wd.budgetForWave(cfg, w), 'coût == budget vague ' .. w)
		T.assertTrue(cost >= 0, 'coût négatif vague ' .. w)
		T.assertTrue(#comp <= cfg.budgetCap, 'file au-delà du cap vague ' .. w)
	end
	T.assertEqual(cfg.budgetCap, 180, 'cap de file')
end)

-- ---------------------------------------------------------------------------
-- P3 — Introductions : sprinters dès la vague 1, tanks vague 4
-- ---------------------------------------------------------------------------
T.test('P3 introductions : sprinters >= 2 dès la vague 1, tanks à partir de la vague 4', function()
	local comp1 = wd.composeWave(cfg, 1, T.makeRng(42))
	T.assertTrue(countOf(comp1, 'sprinter') >= cfg.sprinterMinCount)
	T.assertEqual(countOf(comp1, 'tank'), 0)
	local comp2 = wd.composeWave(cfg, 2, T.makeRng(42))
	T.assertTrue(countOf(comp2, 'sprinter') >= cfg.sprinterMinCount,
		'vague 2 : >= ' .. cfg.sprinterMinCount .. ' sprinters')
	T.assertEqual(countOf(comp2, 'tank'), 0, 'vague 2 : pas de tank')
	local comp3 = wd.composeWave(cfg, 3, T.makeRng(42))
	T.assertEqual(countOf(comp3, 'tank'), 0, 'vague 3 : pas de tank')
	local comp4 = wd.composeWave(cfg, 4, T.makeRng(42))
	T.assertTrue(countOf(comp4, 'tank') >= 1, 'vague 4 : >= 1 tank')
	T.assertEqual(cfg.sprinterIntroWave, 1)
	T.assertEqual(cfg.tankIntroWave, 4)
end)

-- ---------------------------------------------------------------------------
-- P4 — Crescendo déterministe (formules pures, monotones)
-- ---------------------------------------------------------------------------
T.test('P4 crescendo déterministe : budget/plafond croissants, pause décroissante', function()
	for w = 1, 119 do
		T.assertTrue(wd.budgetForWave(cfg, w + 1) >= wd.budgetForWave(cfg, w),
			'budget non croissant vague ' .. w)
		T.assertTrue(wd.maxAliveForWave(cfg, w + 1) >= wd.maxAliveForWave(cfg, w),
			'plafond non croissant vague ' .. w)
		T.assertTrue(wd.groupIntervalForWave(cfg, w + 1) <= wd.groupIntervalForWave(cfg, w),
			'pause non décroissante vague ' .. w)
	end
end)

-- ---------------------------------------------------------------------------
-- P5 — Déterminisme de graine avec la configuration livrée
-- ---------------------------------------------------------------------------
T.test('P5 déterminisme : même graine => même séquence de spawns (config livrée)', function()
	local function simulate(seed)
		local c = Controller.new(seed, { killInterval = 1.5, maxSeconds = 600 })
		local seq = {}
		local dt = 0.05
		local t = 0
		while t < 600 do
			c.gameTime = c.gameTime + dt
			local events = c.director:update(dt, #c.spawnPoints)
			for _, ev in ipairs(events) do
				if ev.type == 'spawn' then
					seq[#seq + 1] = ev.wave .. ':' .. ev.category .. ':' .. tostring(ev.point)
				end
			end
			c:processEvents(events)
			c:pruneZombies()
			c.killTimer = c.killTimer + dt
			if c.killTimer >= 1.5 then c.killTimer = 0 c:playerKill() end
			t = t + dt
		end
		return table.concat(seq, ',')
	end
	T.assertEqual(simulate(99), simulate(99), 'même graine => même séquence')
	T.assertTrue(simulate(99) ~= simulate(100), 'graine différente => séquence différente')
end)

-- ---------------------------------------------------------------------------
-- P6 — DIED perdus : le filet pruneZombies termine quand même les vagues
-- ---------------------------------------------------------------------------
T.test('P6 DIED perdus (100 % prune) : les vagues se terminent, invariant tenu', function()
	local c = Controller.new(11, { killInterval = 1.2, diedDelivery = 0, maxSeconds = 3600 })
	local st = c:run()
	T.assertTrue(#st.waveStarts >= 10, 'au moins 10 wave_start (obtenu ' .. #st.waveStarts .. ')')
	T.assertTrue(st.pruneNotifies > 0, 'le prune a notifié des morts (' .. st.pruneNotifies .. ')')
	T.assertTrue(st.diedMissed > 0, 'des DIED ont été perdus (' .. st.diedMissed .. ')')
	T.assertTrue(#st.waveEnds >= 9, 'les vagues se terminent via le filet (' .. #st.waveEnds .. ')')
	T.assertEqual(st.invariantViolations, 0, 'invariant tenu malgré DIED perdus')
	T.assertEqual(st.negativeCounters, 0)
end)

-- ---------------------------------------------------------------------------
-- P7 — Ambient / convertis : hors compte de vague
-- ---------------------------------------------------------------------------
T.test('P7 ambient/convertis : leurs morts ne faussent pas les compteurs de vague', function()
	local c = Controller.new(5, {
		killInterval = math.huge, convertedPerWave = 3, maxSeconds = 60,
	})
	local t = 0
	while t < 60 and not (c.director.wave == 1 and c.director.alive >= 3) do
		c:step(0.05)
		t = t + 0.05
	end
	local d = c.director
	T.assertTrue(d.wave == 1 and d.alive >= 3, 'vague 1 en cours avec des vivants')
	local aliveBefore = d.alive
	local killsBefore = sumKills(d)
	local killedAmbient, killedConverted = 0, 0
	for _, z in ipairs(c.zombies) do
		if z.ambient and not z.dead and killedAmbient < 2 then
			z.dead = true c:onDied(z.actor) killedAmbient = killedAmbient + 1
		elseif z.converted and not z.dead and killedConverted < 1 then
			z.dead = true c:onDied(z.actor) killedConverted = killedConverted + 1
		end
	end
	c:pruneZombies()
	T.assertEqual(killedAmbient, 2, '2 dormants ambient tués via DIED')
	T.assertEqual(killedConverted, 1, '1 NPC converti tué via DIED')
	T.assertEqual(d.alive, aliveBefore, 'alive inchangé par les kills ambient/convertis')
	T.assertEqual(sumKills(d), killsBefore + killedAmbient,
		'seuls les ambient comptent en totalKills (convertis exclus)')
	local real = 0
	for _, z in ipairs(c.zombies) do
		if c:isCurrentWaveZombie(z) then real = real + 1 end
	end
	T.assertEqual(d.alive, real, 'alive == réel')
	-- la vague 1 doit pouvoir se terminer normalement ensuite
	c.opts.killInterval = 0.5
	c.opts.maxSeconds = 600
	local st = c:run()
	T.assertTrue(#st.waveEnds >= 1, 'la vague 1 se termine malgré les kills ambient/convertis')
	T.assertEqual(st.invariantViolations, 0)
end)

-- ---------------------------------------------------------------------------
-- P8 — Échecs de spawn : la progression continue, aucun ennemi perdu
-- ---------------------------------------------------------------------------
T.test('P8 échecs de spawn 25 % : progression >= 10 vagues, plafond respecté', function()
	local c = Controller.new(5, { killInterval = 1.0, spawnFailRate = 0.25, maxSeconds = 3600 })
	local st = c:run()
	T.assertTrue(st.spawnFailures > 0, 'des spawns ont échoué (' .. st.spawnFailures .. ')')
	T.assertTrue(#st.waveStarts >= 10, 'progression jusqu à la vague ' .. #st.waveStarts)
	T.assertEqual(st.invariantViolations, 0, 'invariant tenu')
	T.assertEqual(st.ceilingViolations, 0, 'plafond jamais dépassé')
	T.assertEqual(st.negativeCounters, 0)
	T.assertTrue(st.maxQueueSeen <= cfg.budgetCap, 'file bornée (' .. st.maxQueueSeen .. ')')
end)

-- ---------------------------------------------------------------------------
-- P9 — ARRÊT OBSERVÉ DOCUMENTÉ (ce n est pas un bug du directeur)
-- ---------------------------------------------------------------------------
T.test('P9a joueur qui ne tue rien : les vagues s enchaînent, les survivants restent comptés', function()
	-- Ancien comportement : vague 1 figée pour toujours, faute de kill. C est
	-- le symptôme signalé en jeu (« après la vague, plus aucun ennemi »).
	local c = Controller.new(172274, { killInterval = math.huge, maxSeconds = 600 })
	local st = c:run()
	local d = c.director
	T.assertTrue(d.wave >= 5, 'les vagues avancent sans kill (vague ' .. d.wave .. ')')
	T.assertEqual(sumKills(d), 0)
	T.assertEqual(#c.zombies, d.alive + d.others, 'chaque survivant est compté une fois')
	T.assertTrue(#c.zombies <= cfg.maxAliveCap + cfg.waveRoomMin,
		'plafond absolu respecté (' .. #c.zombies .. ')')
	T.assertEqual(st.invariantViolations, 0, 'invariant tenu')
	T.assertEqual(st.ceilingViolations, 0, 'plafonds tenus')
end)

T.test('P9b mort du joueur en vague 1 : GAME_OVER (zéro événement) puis restart rejouable', function()
	-- Documente la cause réelle des « arrêts » observés : onPlayerDeath ->
	-- director:gameOver(). L écran de stats affiche alors « Waves survived: 0 ».
	local c = Controller.new(116458, {
		killInterval = math.huge, playerDeathAt = 42, maxSeconds = 200,
	})
	local st = c:run()
	T.assertTrue(c.playerDead, 'joueur mort à t=42s')
	T.assertEqual(c.director.state, STATE.GAME_OVER, 'directeur en GAME_OVER')
	local eventsAfter = 0
	for i = 1, 100 do eventsAfter = eventsAfter + #c.director:update(0.1, 4) end
	T.assertEqual(eventsAfter, 0, 'aucun événement après GAME_OVER (les vagues s arrêtent LÀ)')
	T.assertEqual(#st.waveEnds, 0, 'aucune vague terminée')
	T.assertEqual(c.director.wavesCompleted, 0, '« Waves survived : 0 » (captures 0:42/0:55)')
	-- restart : teardown + nouveau directeur (onMapLoaded -> startQuarantineMode)
	local c2 = Controller.new(999, { killInterval = 1.5, maxSeconds = 600 })
	local st2 = c2:run()
	T.assertTrue(#st2.waveStarts >= 2, 'après restart : vague 1 PUIS vague 2 démarrent')
	T.assertEqual(st2.waveStarts[1], 1)
	T.assertEqual(st2.waveStarts[2], 2)
	T.assertTrue(#st2.waveEnds >= 1, 'après restart : la vague 1 se termine')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
