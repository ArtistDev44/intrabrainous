-- DEAD SIGNAL — directeur de vagues (logique pure, sans API jeu)
-- Machine a etats : PREPARATION -> SPAWNING -> COMBAT -> INTERMISSION -> SPAWNING
--                   \-> GAME_OVER (depuis n'importe quel etat)
-- Whole module est testable avec un RNG injecte (determinisme par graine).
local wave_director = {}
wave_director.__index = wave_director

wave_director.STATE = {
	PREPARATION = 'preparation',
	SPAWNING = 'spawning',
	COMBAT = 'combat',
	INTERMISSION = 'intermission',
	GAME_OVER = 'game_over',
}

local STATE = wave_director.STATE

--- Catégories d'ennemis gérées par le directeur (source unique de vérité).
local CATEGORIES = { 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }
wave_director.CATEGORIES = CATEGORIES

--- Table de compteurs neuve, une entrée à zéro par catégorie.
function wave_director.newCounts()
	local counts = {}
	for _, category in ipairs(CATEGORIES) do counts[category] = 0 end
	return counts
end

--- Réanalyse le compteur global de vivants depuis les compteurs par catégorie.
-- INVARIANT structurel : alive == somme(aliveByCategory). Tous les points qui
-- modifient les vivants (spawn, mort, échec de spawn, réconciliation) passent
-- par ici : un décrément borné sur une catégorie ne peut plus désynchroniser
-- le total, ce qui bloquait la fin de vague ou le plafond de spawns.
local function recomputeAlive(self)
	local sum = 0
	for _, category in ipairs(CATEGORIES) do
		sum = sum + (self.aliveByCategory[category] or 0)
	end
	self.alive = sum
end

--- Une copie de `cfg` avec les valeurs de `over` à la place (config.supplies.waves).
function wave_director.merged(cfg, over)
	local out = {}
	for key, value in pairs(cfg) do out[key] = value end
	for key, value in pairs(over or {}) do out[key] = value end
	return out
end

--- Cree un directeur.
-- @param cfg table de configuration (config.waves)
-- @param rng fonction() -> nombre dans [0,1) (injectee pour le determinisme)
function wave_director.new(cfg, rng)
	local self = setmetatable({}, wave_director)
	self.cfg = cfg
	self.rng = rng or math.random
	self.state = STATE.PREPARATION
	self.wave = 0
	self.timer = cfg.preparationTime
	self.queue = {}          -- categories en attente d'apparition
	self.alive = 0           -- zombies vivants de la vague courante
	self.aliveByCategory = wave_director.newCounts()
	self.others = 0          -- vivants hors vague courante : endormis et survivants
	self.plan = nil          -- composition de la prochaine vague, déjà répartie
	self.special = nil       -- tirage des vagues spéciales (scripts/special_waves.lua)
	self.stallTimer = 0      -- secondes sans kill ni apparition
	self.spawnTimer = 0
	self.spawnQueue = {}     -- file d'evenements de spawn consommes par le controleur
	self.waveActive = false
	self.endTimer = 0
	self.totalKills = wave_director.newCounts()
	self.score = 0
	self.wavesCompleted = 0
	self.lastSpawnPoint = 0
	self.spawnPointRepeat = 0
	self.groupLeft = 0       -- ennemis du groupe en cours encore à faire arriver
	self.groupPoint = nil    -- point d'apparition commun au groupe
	-- Direction de la vague courante. Elle est tiree dans beginWave, dans un
	-- ordre RNG fixe, puis transportee par l'evenement wave_start.
	self.waveDirectional = false
	self.waveAngle = nil
	return self
end

--- Budget entier de la vague : min(budgetBase + budgetSlope * vague, budgetCap)
function wave_director.budgetForWave(cfg, wave)
	local budget = math.floor(math.min(cfg.budgetBase + cfg.budgetSlope * wave, cfg.budgetCap))
	-- cfg.countScale : le réglage « Nombre de zombies » (posé par le contrôleur).
	if cfg.countScale then budget = math.floor(budget * cfg.countScale() + 0.5) end
	return budget
end

--- Plafond d'ennemis vivants : min(maxAliveBase + vague, maxAliveCap)
function wave_director.maxAliveForWave(cfg, wave)
	local alive = cfg.maxAliveBase + wave
	-- cfg.aliveScale : le même réglage, pour le nombre présent en même temps.
	if cfg.aliveScale then alive = math.floor(alive * cfg.aliveScale() + 0.5) end
	return math.min(alive, cfg.maxAliveCap)
end

--- Pause entre deux groupes : max(groupIntervalMin, base - slope * vague)
function wave_director.groupIntervalForWave(cfg, wave)
	return math.max(cfg.groupIntervalMin, cfg.groupIntervalBase - cfg.groupIntervalSlope * wave)
end

--- Taille du prochain groupe : groupMin à groupMax, sans laisser un ennemi seul
-- en fin de file quand le groupe peut encore l'accueillir.
function wave_director.groupSize(cfg, queued, rng)
	local low = math.max(1, cfg.groupMin or 2)
	local high = math.max(low, cfg.groupMax or low)
	local size = math.min(high, low + math.floor(rng() * (high - low + 1)))
	if queued - size == 1 then size = size < high and size + 1 or size - 1 end
	return math.max(1, math.min(size, queued))
end

--- Multiplicateurs de la vague
function wave_director.healthMultForWave(cfg, wave)
	return math.min(1 + cfg.healthMultSlope * (wave - 1), cfg.healthMultCap)
end

function wave_director.speedMultForWave(cfg, wave)
	return math.min(1 + cfg.speedMultSlope * (wave - 1), cfg.speedMultCap)
end

function wave_director.damageMultForWave(cfg, wave)
	return math.min(1 + cfg.damageMultSlope * (wave - 1), cfg.damageMultCap)
end

--- Composition deterministe de la vague.
-- Retourne une liste de categories ('normal'|'sprinter'|'tank'|'spitter'|'exploder'|'screamer').
-- Regles : sprinters des la vague 1 (au moins 2, part plafonnee a 45%) ; tanks des la vague 4 (cible plafonnee a 4) ;
-- cracheurs des la vague 1 (au moins 1, environ 12 % du budget, plafonnes) ;
-- explosifs a partir de exploderIntroWave (peu nombreux, toujours en fin de vague) ;
-- hurleurs des la vague 3 (1 ou 2).
-- Aucune contrainte ne produit jamais un budget negatif.
function wave_director.composeWave(cfg, wave, rng)
	rng = rng or math.random
	local budget = wave_director.budgetForWave(cfg, wave)
	local composition = {}
	local remaining = budget

	-- --- Tanks (vague >= tankIntroWave) ---
	local tankCount = 0
	if wave >= cfg.tankIntroWave then
		local target = math.min(
			cfg.tankCountBase + math.floor((wave - cfg.tankIntroWave) / cfg.tankCountSlopeDiv),
			cfg.tankCountCap)
		-- dans la limite du budget disponible
		tankCount = math.min(target, math.floor(remaining / cfg.costTank))
		for i = 1, tankCount do
			composition[#composition + 1] = 'tank'
			remaining = remaining - cfg.costTank
		end
	end

	-- --- Classes spéciales : au moins un, une part du budget, un plafond ---
	local function addSpecial(category, introWave, cost, minCount, share, cap)
		if not introWave or wave < introWave then return end
		cost = cost or 1
		local target = math.max(minCount or 1, math.floor(budget * (share or 0) / cost))
		target = math.min(target, cap or target, math.floor(remaining / cost))
		for _ = 1, target do
			composition[#composition + 1] = category
			remaining = remaining - cost
		end
	end
	addSpecial('spitter', cfg.spitterIntroWave, cfg.costSpitter,
		cfg.spitterMinCount, cfg.spitterShare, cfg.spitterCountCap)
	addSpecial('exploder', cfg.exploderIntroWave, cfg.costExploder,
		cfg.exploderMinCount, cfg.exploderShare, cfg.exploderCountCap)
	addSpecial('screamer', cfg.screamerIntroWave, cfg.costScreamer,
		cfg.screamerMinCount, cfg.screamerShare, cfg.screamerCountCap)

	-- --- Sprinters (vague >= sprinterIntroWave) ---
	local sprinterCount = 0
	if wave >= cfg.sprinterIntroWave and remaining > 0 then
		local share = math.min(cfg.sprinterShareBase + cfg.sprinterShareSlope * wave,
			cfg.sprinterShareCap)
		-- part du budget RESTANT apres les tanks
		sprinterCount = math.floor(remaining * share / cfg.costSprinter)
		-- au moins sprinterMinCount des l'introduction (si le budget le permet)
		if wave == cfg.sprinterIntroWave then
			sprinterCount = math.max(sprinterCount,
				math.min(cfg.sprinterMinCount, math.floor(remaining / cfg.costSprinter)))
		end
		sprinterCount = math.min(sprinterCount, math.floor(remaining / cfg.costSprinter))
		for i = 1, sprinterCount do
			composition[#composition + 1] = 'sprinter'
			remaining = remaining - cfg.costSprinter
		end
	end

	-- --- Normaux : le reste du budget ---
	local normalCount = math.floor(remaining / cfg.costNormal)
	for i = 1, normalCount do
		composition[#composition + 1] = 'normal'
		remaining = remaining - cfg.costNormal
	end

	-- Melange deterministe (Fisher-Yates avec le RNG injecte)
	for i = #composition, 2, -1 do
		local j = 1 + math.floor(rng() * i)
		if j > i then j = i end
		composition[i], composition[j] = composition[j], composition[i]
	end

	return wave_director.explodersLast(composition)
end

--- Les explosifs, les plus dangereux, arrivent en fin de vague : le dernier ferme la marche, les
-- autres se répartissent dans le dernier quart (jamais en paquet). Sans tirage.
function wave_director.explodersLast(composition)
	local others, count = {}, 0
	for _, category in ipairs(composition) do
		if category == 'exploder' then count = count + 1 else others[#others + 1] = category end
	end
	local n = #others
	for i = 1, count do -- de la fin vers le début : les places déjà prises ne bougent pas
		table.insert(others, 1 + math.floor(n * (1 - 0.25 * (i - 1) / count)), 'exploder')
	end
	return others
end

--- Repartit une composition en trois groupes : vague, rôdeurs, statues.
-- Chaque groupe endormi reçoit floor(n * sleeperShare), borné par la même part
-- du plafond absolu maxAliveCap ; le reste de la division et le surplus vont à
-- la vague. La vague garde toujours au moins un exemplaire de chaque catégorie
-- présente, pour que l'introduction d'un nouvel ennemi arrive sur le joueur.
-- Aucun tirage : la composition est déjà mélangée.
-- @return vague, rôdeurs, statues (listes de catégories)
function wave_director.splitWave(cfg, composition)
	local share = math.max(0, math.min(1 / 3, tonumber(cfg.sleeperShare) or 0))
	-- epsilon : 39 * (1/3) vaut 12.999... selon l'arrondi flottant.
	local size = math.min(
		math.floor(#composition * share + 1e-6),
		math.floor(cfg.maxAliveCap * share + 1e-6))
	local left = {}
	for _, category in ipairs(composition) do
		left[category] = (left[category] or 0) + 1
	end
	local arriving, lurkers, statues = {}, {}, {}
	for _, category in ipairs(composition) do
		-- un explosif ne dort pas : il arrive avec la fin de la vague
		if category ~= 'exploder' and left[category] > 1 and (#lurkers < size or #statues < size) then
			left[category] = left[category] - 1
			local group = #lurkers <= #statues and lurkers or statues
			group[#group + 1] = category
		else
			arriving[#arriving + 1] = category
		end
	end
	-- Trop peu de doublons pour remplir les deux groupes : tailles égales.
	if #lurkers > #statues then
		arriving[#arriving + 1] = table.remove(lurkers)
	end
	return arriving, lurkers, statues
end

--- Demarre une nouvelle run (vague 0 en preparation).
-- Le RNG injecte est conserve pour les tests deterministes ; le controleur
-- cree un nouveau directeur et une nouvelle graine a chaque chargement de map.
function wave_director:start()
	self.state = STATE.PREPARATION
	self.wave = 0
	self.timer = self.cfg.preparationTime
	self.queue = {}
	self.spawnQueue = {}
	self.alive = 0
	self.aliveByCategory = wave_director.newCounts()
	self.others = 0
	self.plan = nil
	self.stallTimer = 0
	self.waveActive = false
	self.spawnTimer = 0
	self.endTimer = 0
	self.totalKills = wave_director.newCounts()
	self.score = 0
	self.wavesCompleted = 0
	self.lastSpawnPoint = 0
	self.spawnPointRepeat = 0
	self.groupLeft, self.groupPoint = 0, nil
	self.waveDirectional = false
	self.waveAngle = nil
end

--- Mutator Debug : se place avant la vague `wave`, qui commencera dans `timer` secondes.
-- File et vivants oubliés (le contrôleur a vidé le terrain) ; score et kills gardés.
function wave_director:jumpTo(wave, timer)
	self.wave = wave - 1
	self.state = wave == 1 and STATE.PREPARATION or STATE.INTERMISSION
	self.timer = timer
	self.queue, self.spawnQueue, self.plan = {}, {}, nil
	self.alive, self.others = 0, 0
	self.aliveByCategory = wave_director.newCounts()
	self.stallTimer, self.spawnTimer, self.endTimer = 0, 0, 0
	self.groupLeft, self.groupPoint = 0, nil
	self.waveActive = false
	self.wavesCompleted = wave - 1
end

--- Passe a l'etat GAME_OVER (arret des apparitions).
function wave_director:gameOver()
	self.state = STATE.GAME_OVER
	self.queue = {}
	self.plan = nil
	self.waveActive = false
end

--- Compose la prochaine vague pendant la pause, pour que le contrôleur place
-- les deux groupes endormis avant qu'elle ne commence.
-- @return l'événement 'sleepers' (tailles cibles des groupes, non des ajouts)
function wave_director:prepareWave()
	local wave = self.wave + 1
	local composition = wave_director.composeWave(self.cfg, wave, self.rng)
	local arriving, lurkers, statues = wave_director.splitWave(self.cfg, composition)
	local special = nil
	if self.special then
		special, arriving, lurkers, statues =
			self.special:prepare(self.cfg, wave, arriving, lurkers, statues)
	end
	self.plan = { wave = wave, queue = arriving, special = special }
	return { type = 'sleepers', wave = wave, lurkers = lurkers, statues = statues,
		special = special }
end

--- Rend à la vague un ennemi qui n'a pas pu être placé endormi.
function wave_director:returnToWave(category)
	local queue = self.plan and self.plan.queue or self.queue
	queue[#queue + 1] = category
end

--- Compose et enfile la vague suivante, passe en SPAWNING.
-- Les survivants de la vague précédente quittent les compteurs de la vague et
-- rejoignent `others` : ils occupent une place, mais ne bloquent pas la fin.
function wave_director:beginWave()
	self.wave = self.wave + 1
	if self.plan and self.plan.wave == self.wave then
		self.queue = self.plan.queue
	else
		self.queue = wave_director.composeWave(self.cfg, self.wave, self.rng)
	end
	self.plan = nil
	-- Deux tirages dans un ordre invariant : ne pas conditionner le second au
	-- resultat du premier, sinon la graine ne reproduit plus la meme vague
	-- lorsque directionalChance change.
	local chance = tonumber(self.cfg.directionalChance) or 0
	chance = math.max(0, math.min(1, chance))
	self.waveDirectional = self.rng() < chance
	self.waveAngle = self.rng() * 2 * math.pi
	self.others = self.others + self.alive
	self.alive = 0
	self.aliveByCategory = wave_director.newCounts()
	self.stallTimer = 0
	self.spawnTimer = 0
	self.groupLeft, self.groupPoint = 0, nil
	self.endTimer = 0
	self.state = STATE.SPAWNING
	self.waveActive = true
	return self.wave
end

--- Choix d'un point d'apparition : evite de repeter le meme point trop souvent.
-- @param pointCount nombre de points valides
-- @return index du point (1-based)
function wave_director:chooseSpawnPoint(pointCount)
	if pointCount <= 0 then return nil end
	local idx = 1 + math.floor(self.rng() * pointCount)
	if idx > pointCount then idx = pointCount end
	-- eviter de repeter le meme point 3 fois de suite
	if idx == self.lastSpawnPoint then
		self.spawnPointRepeat = self.spawnPointRepeat + 1
		if self.spawnPointRepeat >= 2 and pointCount > 1 then
			idx = (idx % pointCount) + 1
			self.spawnPointRepeat = 0
		end
	else
		self.spawnPointRepeat = 0
	end
	self.lastSpawnPoint = idx
	return idx
end

--- Reste-t-il une place pour un ennemi de la vague ?
-- Deux plafonds : maxAliveForWave pour les zombies de la vague, maxAliveCap
-- pour tous les vivants suivis. waveRoomMin garantit toutefois quelques
-- places : une map pleine d'endormis ou de survivants ne doit jamais empêcher
-- la vague d'arriver.
function wave_director:hasSpawnRoom()
	if self.alive >= wave_director.maxAliveForWave(self.cfg, self.wave) then return false end
	local total = self.alive + self.others
	if total < self.cfg.maxAliveCap then return true end
	local reserve = self.cfg.waveRoomMin or 0
	return self.alive < reserve and total < self.cfg.maxAliveCap + reserve
end

--- Remet à zéro l'attente sans kill (kill quelconque, apparition réussie).
function wave_director:noteActivity()
	self.stallTimer = 0
end

--- Repousse le prochain groupe : un autre groupe vient d'être lancé ailleurs.
-- Sans effet sur un groupe en train d'arriver.
function wave_director:holdNextGroup(seconds)
	if self.state == STATE.SPAWNING and self.groupLeft <= 0 then
		self.spawnTimer = math.max(self.spawnTimer, seconds)
	end
end

--- Avance l'attente sans kill. @return true quand stallTimeout est atteint.
local function isStalled(self, dt)
	local limit = tonumber(self.cfg.stallTimeout) or 0
	if limit <= 0 then return false end
	-- Une frame figée (chargement, fenêtre en arrière-plan) compte 1 s au plus.
	self.stallTimer = self.stallTimer + math.min(dt, 1)
	return self.stallTimer >= limit
end

--- Clôt la vague. Les survivants éventuels restent vivants et comptés.
local function finishWave(self, events, timeout)
	self.wavesCompleted = (self.wavesCompleted or 0) + 1
	events[#events + 1] = {
		type = 'wave_end', wave = self.wave, timeout = timeout,
		survivors = self.alive, dropped = #self.queue,
	}
	self.queue = {}
	self.state = STATE.INTERMISSION
	self.timer = self.cfg.intermissionTime
	self.endTimer = 0
	self.stallTimer = 0
	self.waveActive = false
	events[#events + 1] = { type = 'intermission_start' }
end

--- Avance la machine a etats.
-- @param dt secondes ecoulees
-- @param pointCount nombre de points d'apparition valides (pour chooseSpawnPoint)
-- @return liste d'evenements : {type='spawn', category=..., point=..., wave=...},
--         {type='wave_start', wave=..., directional=..., angle=..., special=...},
--         {type='sleepers', wave=..., lurkers={...}, statues={...}, special=...},
--         {type='wave_end', wave=..., timeout=..., survivors=..., dropped=...},
--         {type='intermission_start'}, {type='game_over'}
function wave_director:update(dt, pointCount)
	local events = {}
	if self.state == STATE.GAME_OVER then
		return events
	end

	if self.state == STATE.PREPARATION or self.state == STATE.INTERMISSION then
		if not self.plan then events[#events + 1] = self:prepareWave() end
		self.timer = self.timer - dt
		if self.timer <= 0 then
			local special = self.plan and self.plan.special
			local w = self:beginWave()
			events[#events + 1] = {
				type = 'wave_start', wave = w, special = special,
				directional = self.waveDirectional,
				angle = self.waveAngle,
			}
		end
		return events
	end

	if self.state == STATE.SPAWNING then
		-- Sans point valide et avec une file non vide, on conserve les ennemis
		-- sans consommation de RNG ni boucle de spawn/failure a chaque frame.
		-- Une file DEJA vide doit pouvoir passer a COMBAT meme sans point.
		if pointCount <= 0 and #self.queue > 0 then
			-- Ne pas effacer un backoff en cours : les timers n'avancent que
			-- lorsque des points sont de nouveau disponibles.
			return events
		end
		-- apparition tant que la file n'est pas vide et le plafond n'est pas atteint
		local pause = wave_director.groupIntervalForWave(self.cfg, self.wave)
		-- on ne fait défiler le timer que si un spawn est possible : sinon il
		-- accumulerait du négatif pendant le plafond et provoquerait une rafale
		-- d'apparitions des qu'un ennemi meurt.
		if #self.queue > 0 then
			if self:hasSpawnRoom() then
				self.spawnTimer = self.spawnTimer - dt
			end
			-- Plafond occupé ou apparitions toutes refusées, et aucun kill : la
			-- vague ne doit pas rester figée non plus avant l'état COMBAT.
			if isStalled(self, dt) then
				finishWave(self, events, true)
				return events
			end
		end
		self.stallBefore = self.stallTimer
		self.tickSpawns, self.tickFailures = 0, 0
		while #self.queue > 0 and self:hasSpawnRoom() and self.spawnTimer <= 0 do
			-- Un groupe entier arrive du même point ; le suivant attend `pause`.
			if self.groupLeft <= 0 or not self.groupPoint then
				self.groupLeft = wave_director.groupSize(self.cfg, #self.queue, self.rng)
				self.groupPoint = self:chooseSpawnPoint(pointCount)
			end
			local category = table.remove(self.queue, 1)
			local point = math.min(self.groupPoint, pointCount)
			self.groupLeft = self.groupLeft - 1
			self.aliveByCategory[category] = (self.aliveByCategory[category] or 0) + 1
			recomputeAlive(self)
			self.tickSpawns = self.tickSpawns + 1
			self.stallTimer = 0
			-- Repart de zéro : une frame longue ne fait jamais arriver deux groupes.
			self.spawnTimer = self.groupLeft > 0 and (self.cfg.groupMemberDelay or 0) or pause
			events[#events + 1] = {
				type = 'spawn', category = category, point = point, wave = self.wave,
			}
		end
		-- file vide et tout est apparu -> COMBAT
		if #self.queue == 0 then
			self.state = STATE.COMBAT
		end
		return events
	end

	if self.state == STATE.COMBAT then
		-- Un spawn refuse apres la transition COMBAT remet la file en etat
		-- SPAWNING. Ne jamais terminer une vague avec des ennemis en attente.
		if #self.queue > 0 then
			self.state = STATE.SPAWNING
			self.spawnTimer = 0
			self.endTimer = 0
			return events
		end
		-- fin de vague : file vide et aucun vivant ; attente endDelay puis intermission
		if self.alive <= 0 then
			self.endTimer = self.endTimer + dt
			if self.endTimer >= self.cfg.endDelay then
				finishWave(self, events, false)
			end
		else
			self.endTimer = 0
			-- Filet de sécurité : sans kill pendant stallTimeout, la phase
			-- suivante démarre et les survivants continuent leur chasse.
			if isStalled(self, dt) then
				finishWave(self, events, true)
			end
		end
		return events
	end

	return events
end

--- Notifie la mort d'un zombie de la vague courante.
-- Le total de vivants est réanalysé depuis les catégories : une notification
-- en double ou pour une catégorie déjà à zéro ne peut plus laisser le total
-- dériver (vague qui ne se terminait jamais ou plafond jamais atteint).
function wave_director:notifyKilled(category, scoreValue)
	if self.aliveByCategory[category] and self.aliveByCategory[category] > 0 then
		self.aliveByCategory[category] = self.aliveByCategory[category] - 1
		recomputeAlive(self)
	end
	self.totalKills[category] = (self.totalKills[category] or 0) + 1
	self:noteActivity()
	if scoreValue then
		self.score = self.score + scoreValue
	end
end

--- Notifie qu'un spawn a echoue (point invalide) : remit en file.
-- Si la file venait de se vider et que l'etat etait deja passe a COMBAT,
-- on revient explicitement a SPAWNING pour retenter au lieu de perdre l'ennemi.
--
-- L'ennemi est remit en QUEUE de file et non en tete : la boucle de spawn
-- consomme en tete (table.remove(self.queue, 1)). Une reinsertion en tete
-- cree un BLOCAGE EN TETE DE FILE : un spawn qui echoue de facon repetee
-- (categorie dont la classe est inutilisable, point invalide persistant,
-- evenement perdu cote controleur) etait retente en boucle et TOUT ce qui
-- attendait derriere lui ne spawnait jamais — vague suivante figee avec la
-- file pleine. En queue, les autres ennemis continuent d'apparaitre pendant
-- que celui-ci attend son tour ; le backoff spawnRetryDelay limite le debit
-- des retentatives.
function wave_director:notifySpawnFailed(category)
	if self.aliveByCategory[category] then
		self.aliveByCategory[category] = math.max(0, self.aliveByCategory[category] - 1)
	end
	recomputeAlive(self)
	-- Une apparition refusée n'est pas une activité : si tout le lot a échoué,
	-- l'attente sans kill reprend où elle en était.
	self.tickFailures = (self.tickFailures or 0) + 1
	if self.tickFailures >= (self.tickSpawns or 0) then
		self.stallTimer = math.max(self.stallTimer, self.stallBefore or 0)
	end
	self.queue[#self.queue + 1] = category
	self.groupLeft = self.groupLeft + 1 -- sa place dans le groupe reste à prendre
	if self.waveActive and self.state ~= STATE.GAME_OVER then
		self.state = STATE.SPAWNING
		self.spawnTimer = self.cfg.spawnRetryDelay or 0
		self.endTimer = 0
	end
end

--- Réconcilie les compteurs de vivants avec la realite observee par le
-- controleur. Le directeur compte un vivant des l'EMISSION de l'evenement
-- spawn ; si le controleur perd cet evenement (exception avalee par le pcall
-- du hook de update, avant notifySpawnFailed), personne ne decremente et le
-- compteur derive : plafond atteint sans evenements spawn, ou vague qui ne
-- se termine jamais en COMBAT. Le controleur appelle cette methode apres sa
-- boucle de traitement des evenements et son nettoyage des morts, avec les
-- comptes REELS de sa liste de zombies (aucun evenement spawn n'est alors "en
-- vol"). Sans effet en GAME_OVER.
-- @param counts table {normal=n, sprinter=n, ...} — vivants de la vague courante
-- @param others nombre de vivants hors vague (endormis, survivants), 0 par défaut
function wave_director:syncAlive(counts, others)
	if self.state == STATE.GAME_OVER then return end
	if type(counts) ~= 'table' then return end
	self.others = math.max(0, math.floor(tonumber(others) or 0))
	for _, category in ipairs(CATEGORIES) do
		local n = tonumber(counts[category]) or 0
		self.aliveByCategory[category] = math.max(0, math.floor(n))
	end
	recomputeAlive(self)
end

--- Compteurs pour le HUD.
function wave_director:getHUDState()
	return {
		state = self.state,
		wave = self.wave,
		alive = self.alive,
		queued = #self.queue,
		tanksAlive = self.aliveByCategory.tank or 0,
		score = self.score,
		wavesCompleted = self.wavesCompleted or 0,
		timer = self.timer,
		kills = self.totalKills,
	}
end

return wave_director
