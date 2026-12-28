-- DEAD SIGNAL — configuration centrale de l'equilibrage
-- Toutes les valeurs de game design sont ici ; le reste du code ne contient
-- pas de valeurs d'equilibrage dispersees.
local config = {}

config.modVersion = '0.10.0'
config.mapID = 'quarantine'
-- Seconde map QUARANTAINE, ajoutée le 27/12/2026 à côté de l'historique (décision utilisateur :
-- les deux coexistent) : recette sur la carte DLC iv1_5 « Repurposed Factory ».
config.mapIDUsine = 'quarantine_usine'
--- Les deux maps QUARANTAINE partagent le mode « quarantine » (vagues, avant-poste, festin,
--- réparations…) ; les comportements propres à la carte historique restent clé sur config.mapID.
function config.isQuarantineMap(mapID)
	return mapID == config.mapID or mapID == config.mapIDUsine
end
-- Lignes de debug (print du jeu). Sous Proton elles ne sont visibles nulle part,
-- même avec --debug : pour les lire, activer aussi config.hud.debugOnScreen.
-- Ouvre aussi le banc d'essai (F3, scripts/test_bench.lua), comme --debug.
config.debug = false

-- --- Compte rendu de partie (scripts/run_report.lua) -----------------------
-- Les dernières parties sont résumées dans mod_settings.cfg, le fichier du jeu
-- pour les préférences de mods. dead_signal/tools/rapport.py les affiche.
config.report = {
	enabled = true,
	period = 60,               -- s entre deux écritures en jeu
	slowPeriod = 300,          -- s, si la dernière écriture a duré plus que slowCost
	slowCost = 0.004,          -- s
	keepRuns = 10,             -- parties gardées (10 au plus)
}

-- --- Directeur de vagues -------------------------------------------------
config.waves = {
	preparationTime = 15,      -- secondes avant la vague 1
	intermissionTime = 20,     -- secondes entre les vagues
	endDelay = 2,              -- attente avant l'intermission (sons/effets)
	stallTimeout = 45,         -- s sans aucun kill ni apparition : la phase suivante
	                          -- démarre quand même, les survivants restent en chasse
	                          -- (0 = désactivé)
	-- Répartition : le directeur partage la composition en trois groupes
	-- (wave_director.splitWave) — sleeperShare pour CHACUN des deux groupes
	-- endormis ; puis controller:planSleepers rééquilibre les statues à
	-- statueShare de TOUTE la composition (mode zombie : 1 statue sur 7 de
	-- tous les zombies, les statues en trop rejoignent la vague et arrivent
	-- en chasse). Le surplus du plafond va au groupe de vague (voir config.horde).
	sleeperShare = 1 / 3,      -- part de CHACUN des deux groupes endormis (0 = aucun)
	statueShare = 1 / 7,       -- part des statues dans TOUTE la composition
	                           -- après rééquilibrage (1 zombie sur 7 ; 0 = aucune)
	waveRoomMin = 4,           -- places toujours garanties à la vague, même si les
	                          -- endormis et les survivants remplissent le plafond
	maxAliveBase = 15,         -- min(15 + vague, 30) ennemis de la vague à la fois
	maxAliveCap = 30,          -- plafond de tous les vivants suivis
	-- Arrivée par petits groupes espacés : 2 à 4 ennemis du même côté, puis une
	-- pause. La pause raccourcit avec les vagues, sans passer sous le minimum.
	groupMin = 2,
	groupMax = 4,
	groupIntervalBase = 9,     -- s : max(5, 9 - 0.4 * vague) entre deux groupes
	groupIntervalMin = 5,
	groupIntervalSlope = 0.4,
	groupMemberDelay = 0.6,    -- s entre deux ennemis du même groupe
	spawnRetryDelay = 0.25,     -- backoff apres un point de spawn refuse
	budgetBase = 15,           -- min(15 + 4.5 * vague, 180), arrondi en dessous
	budgetSlope = 4.5,         -- (moitié de la première version 0.7.0)
	budgetCap = 180,           -- le surplus reste en file bornee, pas en simultanes
	-- Direction de la horde tirée une fois par vague. Le contrôleur choisit
	-- ensuite le marqueur dont le cap depuis le joueur est le plus proche.
	directionalChance = 0.82,   -- 18 % de vagues dispersées (exceptions)
	costNormal = 1,
	costSprinter = 1,
	costTank = 4,
	costSpitter = 1,
	costExploder = 1,
	costScreamer = 1,
	healthMultSlope = 0.035,   -- min(1 + 0.035 * (vague-1), 1.75)
	healthMultCap = 1.75,
	speedMultSlope = 0.01,     -- min(1 + 0.01 * (vague-1), 1.15)
	speedMultCap = 1.15,
	damageMultSlope = 0.02,    -- min(1 + 0.02 * (vague-1), 1.50)
	damageMultCap = 1.50,
	sprinterIntroWave = 1,     -- des sprinters dès la vague 1
	sprinterMinCount = 2,      -- au moins 2 sprinters des l'introduction
	sprinterShareBase = 0.20,  -- part = min(0.20 + 0.03 * vague, 0.45)
	sprinterShareSlope = 0.03,
	sprinterShareCap = 0.45,
	tankIntroWave = 4,         -- tanks a partir de la vague 4
	tankCountBase = 1,         -- min(1 + floor((vague-4)/6), 2)
	tankCountSlopeDiv = 6,
	tankCountCap = 2,
	spitterIntroWave = 1,      -- des cracheurs dès la vague 1
	spitterMinCount = 1,       -- au moins un par vague dès l'introduction
	spitterShare = 0.12,       -- 12 % du budget de la vague...
	spitterCountCap = 5,       -- ...sans jamais dépasser ce nombre
	exploderIntroWave = 2,     -- des explosifs dès la vague 2
	exploderMinCount = 1,      -- au moins un par vague dès l'introduction
	exploderShare = 0.08,      -- 8 % du budget de la vague...
	exploderCountCap = 3,      -- ...sans jamais dépasser ce nombre
	screamerIntroWave = 3,     -- des hurleurs dès la vague 3
	screamerMinCount = 1,      -- au moins un par vague dès l'introduction
	screamerShare = 0.04,      -- 4 % du budget de la vague...
	screamerCountCap = 2,      -- ...deux au plus (voir config.screamer.maxAlive)
}

-- --- Categories de zombies (multiplicateurs relatifs au Normal) ----------
-- Les champs simples (healthMult, damagePercent, attackInterval) sont ceux du
-- MODE ZOMBIE (quarantaine). Les champs « <champ>Other » portent les valeurs
-- d'origine, utilisees hors mode zombie (ANTIDOTE, SOURDINE, Fuite, cartes
-- globales) et pour les zombies convertis : la bascule est decidee par
-- controller:zombieCombatIsVanilla(z), sur le meme pattern que l'ouie
-- (hearZone / hearZoneOther).
config.zombies = {
	normal = {
		class = 'ds_zombie_normal',
		healthMult = 1.50,       -- 105 PV vague 1 : 3 coups de crosse (40 PV), ~1/3 de vie
		speedMult = 1.00,
		damagePercent = 0.19,     -- 19 % de la sante max : 20 PV sur un joueur
		-- vanilla de 105 PV, comme le goon de base (meleeDamage = 20, actor.lua) ;
		-- 19 PV sur un joueur a 100 PV
		attackInterval = 0.5,      -- cadence du goon vanilla (meleeTiming.strike = 0.5)
		healthMultOther = 1.00,    -- valeurs d'origine hors mode zombie / convertis
		damagePercentOther = 0.136,
		attackIntervalOther = 1.0,
		meleeRange = 33,         -- portee de base acteur (actor.lua)
		staggerMult = 1.00,
		dropChance = 0.30,      -- horde x3 : plus de drops pour tenir les munitions
		dropMin = 4,
		dropMax = 6,
		score = 100,
	},
	sprinter = {
		class = 'ds_zombie_sprinter',
		healthMult = 1.14,       -- 80 PV : classe fragile assumée, 2 coups de crosse
		-- 2.0 / 1.5 : jugés 1,5 fois trop rapides en jeu (107 px/s contre 80
		-- pour un normal).
		speedMult = 1.33,
		damagePercent = 0.12,     -- frappe moins fort que le normal (13 PV sur 105)
		attackInterval = 0.33,     -- ...mais plus vite que lui (0,33 s contre 0,5 s)
		healthMultOther = 0.55,
		damagePercentOther = 0.085,
		attackIntervalOther = 0.65,
		meleeRange = 33,
		staggerMult = 1.20,
		dropChance = 0.20,      -- horde x3 (quantites inchangees dans un premier temps)
		dropMin = 3,
		dropMax = 5,
		score = 150,
	},
	tank = {
		class = 'ds_zombie_tank',
		healthMult = 4.50,
		speedMult = 0.45,
		damagePercent = 0.60,     -- de loin le plus fort : 63 PV sur un joueur de 105
		attackInterval = 0.9,      -- ...et le plus lent (0,9 s contre 0,5 s au normal)
		healthMultOther = 4.50,    -- tank : identique dans les deux modes
		damagePercentOther = 0.425,
		attackIntervalOther = 1.8,
		meleeRange = 42,         -- portee legerement superieure (design)
		staggerMult = 0.15,
		dropChance = 1.0,
		dropMin = 8,
		dropMax = 10,
		score = 400,
	},
	spitter = {
		class = 'ds_zombie_spitter',
		healthMult = 1.50,       -- 105 PV : 3 coups de crosse comme le normal
		speedMult = 0.90,
		damagePercent = 0.14,     -- intermediaire : 15 PV sur un joueur de 105 PV
		attackInterval = 0.6,
		healthMultOther = 0.85,
		damagePercentOther = 0.102,
		attackIntervalOther = 1.2,
		meleeRange = 33,
		staggerMult = 1.0,
		dropChance = 0.35,
		dropMin = 4,
		dropMax = 6,
		score = 200,
	},
	-- Explosif : plus rapide qu'un classique, plus lent qu'un sprinter, fragile.
	-- Il n'arrive presque jamais au corps à corps : sa mèche s'allume avant.
	exploder = {
		class = 'ds_zombie_exploder',
		healthMult = 1.43,       -- 100 PV : 3 coups de crosse (mort à la mêlée = désamorçage)
		speedMult = 1.15,
		damagePercent = 0.12,     -- intermediaire : 13 PV sur un joueur de 105 PV
		attackInterval = 0.6,
		healthMultOther = 0.70,
		damagePercentOther = 0.085,
		attackIntervalOther = 1.2,
		meleeRange = 33,
		staggerMult = 1.0,
		dropChance = 0.50,
		dropMin = 4,
		dropMax = 6,
		score = 250,
	},
	-- Hurleur : le plus fragile. Il ne frappe jamais, il appelle les autres.
	screamer = {
		class = 'ds_zombie_screamer',
		attacks = false,         -- aucun coup, même au contact
		healthMult = 1.07,       -- 75 PV : cible prioritaire fragile, 2 coups de crosse
		speedMult = 1.05,
		damagePercent = 0,
		attackInterval = 1.2,
		healthMultOther = 0.50,
		damagePercentOther = 0,
		attackIntervalOther = 1.2,
		meleeRange = 33,
		staggerMult = 1.2,
		dropChance = 0.50,
		dropMin = 4,
		dropMax = 6,
		score = 250,
	},
}

--- Valeur effective d'un reglage de combat de classe (« healthMult »,
-- « damagePercent », « attackInterval »). vanilla = true (mode zombie, voir
-- controller:zombieCombatIsVanilla) : le champ simple ; sinon le champ
-- « <cle>Other » (valeurs d'origine), avec repli sur le champ simple si absent.
function config.zombieCombatValue(zcfg, key, vanilla)
	if not zcfg then return nil end
	if vanilla then return zcfg[key] end
	local other = zcfg[key .. 'Other']
	if other ~= nil then return other end
	return zcfg[key]
end

-- --- Crachat du cracheur (scripts/spitter.lua) ------------------------------
config.spitter = {
	minRange = 60,          -- px : plus près, il griffe
	maxRange = 320,         -- px : portée de déclenchement, avec vue dégagée
	windup = 0.6,           -- s de préparation visible, zombie arrêté
	aimLock = 0.15,         -- s avant le tir : la visée ne suit plus le joueur
	cooldown = 2.6,         -- s entre deux tirs d'un même zombie
	cooldownSpread = 0.7,   -- s : décalage propre à chaque zombie
	firstDelay = 0.5,       -- s avant le premier tir
	minGap = 0.25,          -- s entre deux tirs, tous zombies confondus
	speed = 260,            -- px/s : esquivable
	maxFlight = 420,        -- px parcourus avant de retomber
	hitRadius = 16,         -- px
	maxProjectiles = 12,
	damagePercent = 0.17,   -- part de la santé max du joueur par crachat
}

-- --- Hurleur : préparation et cri (scripts/screamer.lua) --------------------
-- S'il voit le joueur, il s'arrête, inspire, puis hurle. Ceux qui entendent
-- viennent voir d'où vient le cri. Le tuer, l'assommer ou l'étrangler pendant
-- la préparation annule le cri.
config.screamer = {
	maxAlive = 2,           -- vivants à la fois (hors ennemis convertis de la carte)
	viewRange = 420,        -- px : distance maximale pour crier, avec vue dégagée
	windup = 1.0,           -- s de préparation, à l'arrêt : le temps de l'abattre
	screamTime = 1.6,       -- s de cri, toujours à l'arrêt
	cooldown = 14,          -- s entre deux cris d'un même hurleur
	cooldownSpread = 3,     -- s : décalage propre à chaque hurleur
	interruptDelay = 3,     -- s avant de réessayer après une interruption
	minGap = 4,             -- s entre deux préparations, tous hurleurs confondus
	noiseRange = 700,       -- px : LE CRI PORTE jusque-là (comme horde.hearZone)...
	wallTravel = 0.6,       -- ...et à cette part de la distance derrière des murs
	standoff = 170,         -- px : il voit le joueur, il n'approche pas davantage
}

-- --- Explosif : mèche et explosion (scripts/exploder.lua) --------------------
-- Abattu, il explose aussitôt ; à triggerRange, il s'arrête et explose après
-- fuseTime, sauf désamorçage sans arme à feu (mêlée, katana, égorgement...).
config.exploder = {
	triggerRange = 70,        -- px : distance d'allumage, avec vue dégagée
	fuseTime = 1.6,           -- s : le temps de le frapper, ou de sortir du rayon
	radius = 130,             -- px ; murs et meubles hauts protègent
	fullRadius = 35,          -- px : dégâts maximaux en deçà (contact)
	playerPercent = 0.765,    -- part de la santé max du joueur au contact...
	playerEdgePercent = 0.136,-- ...et au bord du rayon
	playerCap = 0.80,         -- plafond d'une explosion, difficulté comprise
	burstCap = 0.80,          -- plafond de plusieurs explosions en burstWindow :
	burstWindow = 1.0,        -- s ; à pleine santé, elles ne tuent jamais
	zombieDamage = 120,       -- PV perdus par les autres zombies (vague 1)
	zombieEdgeDamage = 25,
	noiseRadius = 900,        -- px : réveille les endormis qui l'entendent
	chainDelay = 0.12,        -- s entre deux explosions d'une réaction en chaîne
	maxChainDepth = 3,        -- au-delà, la victime meurt sans exploser
	maxQueue = 12,
	maxPerFrame = 1,
}

-- --- IA zombies : détection de blocage sans reposition -------------------
-- Un zombie éveillé, debout et loin du joueur qui n'avance plus est débloqué
-- après stuckTimeUnblock, puis toutes les unblockRepeat secondes tant qu'il
-- reste immobile. Jamais de setPos ni de destination autre que le joueur.
-- visibleRadius est un proxy de visibilité basé sur la distance.
config.ai = {
	checkInterval = 1.0,
	minProgress = 8,
	stuckTimeUnblock = 4,
	unblockRepeat = 4,
	stuckTimeSignal = 15,
	visibleRadius = 700,
	chaseInterval = 0.5,   -- s entre deux rafraichissements vision/alerte de driveChase
	pathRetryDelay = 0.5,  -- s sans chemin avant d'en redemander un
	pathPendingMax = 3.0,  -- s d'attente d'une recherche en file avant de l'annuler
	physicalStateMax = 8,  -- s : une chute ou un étourdissement plus long est rompu
	-- 2026-12-24 (retour utilisateur playtest) : les zombies doivent TOUJOURS
	-- courir et charger. alwaysRun porte toutes les vitesses de déplacement à la
	-- vitesse de course (l'état goon_alert marche sinon à ALERT_SPEED=43).
	alwaysRun = true,
	-- L'ancienne option combatState a été retirée : base_goon_state.goToCombat
	-- renvoie tout acteur SANS ARME vers goToFear, un zombie ne peut donc
	-- jamais entrer en goon_combat.
}

-- --- Portes qui résistent et barricades (scripts/barricade.lua) -------------
-- Avec Zombie, durée mesurée avec le code du jeu : une porte intacte tient 11 s
-- contre un classique seul, 19 s contre un sprinter, 2,5 s contre un tank (dégâts par
-- coup, à la cadence attackInterval de la classe). Avec trois planches : 35 s, 40 s
-- (maxHold) et 10 s. Classiques à plusieurs, tous au contact (simulation sans
-- collisions entre zombies) : 4 s à deux, 2,4 s à trois, 1,4 s à cinq ; avec trois
-- planches : 13 s, 7,5 s et 3,4 s.
config.barricade = {
	enabled = true,
	doorPoints = 120,      -- résistance d'une porte intacte...
	-- ...multipliée (comme le délai maximal) selon sa sécurité : coulissante, verrou ou clé,
	-- carte, garage, indestructible pour le joueur
	security = { sliding = 2, locked = 2.5, keycard = 3.5, garage = 4, reinforced = 5 },
	bashedFactor = 0.6,    -- ...et ce qu'il en reste après chaque enfoncement
	damage = { normal = 10, sprinter = 4, tank = 60, spitter = 8, exploder = 8,
		screamer = 0 },    -- 0 : ne frappe que seul devant une porte sans planche (loneDamage)
	crowdBonus = 0.25,     -- à plusieurs : +25 % par coup et par autre zombie à la porte...
	crowdMax = 2,          -- ...plafonné au double (cinq zombies)
	plankPoints = 80,      -- résistance d'une planche
	maxPerDoor = 3,
	startPlanks = 4,       -- planches au départ ; maxPlanks au plus sur soi
	maxPlanks = 8,
	planksPerWave = 2,     -- à chaque vague, dès la deuxième
	killsPerPlank = 6,     -- sans vagues : une planche tous les 6 zombies abattus
	maxHold = 40,          -- s : la porte cède toujours avant la relance de vague (45 s)
	noStrikeMax = 5,       -- s sans aucun coup possible : un coup d'épaule
	burstDamage = 20,      -- PV perdus par qui est collé à la porte quand elle cède
}

-- --- Economy de munitions ------------------------------------------------
-- Les valeurs reelles des armes (magSize, maxAmmo, damage...) sont lues dans
-- weapons.registeredByID au runtime par le controleur ; les valeurs ci-dessous
-- sont des objectifs de design calibres sur les armes reelles du jeu 1.4.12HF3 :
--   p320          : damage 31 (24 a longue portee), magSize 17, maxAmmo 51,
--                   ammoOnGive 34, ammoType '9x19MM' (game/weapons/p320.lua)
--   remington_870 : ammoType '12G', type PRIMARY (game/weapons/remington_870.lua)
-- Un goon de base a 70 PV : 3 impacts de p320 (31 dmg) le tuent.
-- Tourelles de QUARANTAINE (scripts/turrets.lua). Distances en pixels, angles en degrés.
config.turrets = {
	enabled = true,
	startScrap = 10,
	startKits = { mg = 1 },
	price = { mg = 8, blast = 12, scan = 6 },   -- ferraille par kit
	killScrap = { normal = 2, sprinter = 2, spitter = 3, exploder = 3, screamer = 3, tank = 8 },
	waveScrap = 5,                              -- vague nettoyée
	maxTurrets = 4,
	maxLevel = 3,
	kinds = {
		mg = { hp = 60, range = 260, arc = 70, damage = 7, interval = 0.22 },
		blast = { hp = 70, range = 230, arc = 90, damage = 45, interval = 2.5, radius = 60 },
		scan = { hp = 40, range = 420, arc = 120, damage = 0, interval = 0.5 },
	},
	levelHp = 20,       -- par niveau au-dessus du premier
	levelDamage = 0.35, -- +35 % par niveau
	levelRange = 30,
	levelArc = 10,
	markedRange = 1.2,  -- portée contre un infecté repéré
	reach = 40,         -- distance pour réorienter ou améliorer
	benchReach = 56,
	placeDistance = 30,
	minSpacing = 36,
	benchDistance = 160, benchMin = 96, benchMax = 320, -- établi, depuis le départ
	wreckTime = 8,      -- s
	repairPrice = 4,    -- remettre une tourelle à neuf
	-- La base du « Ravitaillement éloigné » (scripts/base.lua).
	base = {
		half = 264,          -- demi-côté de la grande enceinte (+50 %)
		middleHalf = 176,    -- ligne du milieu, angles fermés par la carte (achetée en troisième)
		innerHalf = 64,      -- demi-côté du dernier rempart, autour de l'émetteur (acheté en deuxième)
		linePrice = { 120, 220 }, -- ferraille pour élever la deuxième ligne, puis la troisième
		doorOpen = 80,       -- la porte s'efface à cette distance du joueur (dessin)
		gapDetour = 128,     -- une brèche à moins de ce long du tronçon visé est empruntée
		wallHp = { 480, 800, 1200 }, -- cf. config.supplies.structureDamage
		wallPrice = { 100, 200 }, -- ferraille pour passer au niveau 2, puis 3
		repairPrice = 40,    -- à l'établi : toutes les barrières (jusqu'à 36 tronçons)
		wallRepairPrice = 3, -- sur place : un tronçon
		wallReach = 40,
		standOff = 18,       -- du milieu du tronçon à l'infecté qui le frappe
		storePrice = { 15 },     -- agrandir les réserves
		capacity = { grenade = { 3, 5 }, ammo = { 5, 8 }, med = { 2, 3 }, molotov = { 3, 5 } },
		startStock = { grenade = 2, ammo = 4, med = 1, molotov = 2 },
		supplyPrice = { grenade = 6, ammo = 5, med = 6, molotov = 10 }, -- racheter une unité à un poste vide
		ammoPistol = 48, ammoShotgun = 16,
		medShare = 0.4,          -- part de la santé maximale rendue
		stationReach = 40,
		padSnap = 40,
	},
	zombie = {
		damage = { normal = 10, sprinter = 8, tank = 40, spitter = 8, exploder = 15, screamer = 0 },
		defaultDamage = 10,
		strikeInterval = 1.0, -- s entre deux coups d'un même infecté
		reach = 34,
		playerNear = 130,     -- plus près, toujours le joueur
		playerSight = 320,    -- jusqu'ici, le joueur s'il est visible
		aggro = 220,          -- une tourelle plus loin est ignorée
		think = 0.25,         -- s entre deux choix de cible
	},
}

-- L'émetteur au centre de l'avant-poste (scripts/base.lua, turrets.lua). La nuit, les vagues
-- marchent sur lui. Elles ne s'en prennent au joueur que s'il est à moins de playerNear sans
-- barricade entre eux, ou pendant provokeTime après avoir été blessées par lui (à moins de
-- provokeRange). Les gardes des objectifs de jour (hors vague) chassent le joueur.
config.emitter = {
	hp = 1500,            -- six classiques au contact (dégâts triplés) : 8 s
	loseOnDestroy = true, -- détruit : partie perdue (écran de fin)
	size = 24,            -- côté de son corps, px
	reach = 44,           -- portée des coups, du centre
	damaged = 0.5,        -- en dessous : abîmé (dessin, voyant rouge)
	repairPrice = 20, repairAmount = 500, repairReach = 52,
	playerNear = 110, provokeTime = 5, provokeRange = 360,
	turretNear = 70,      -- une tourelle sur le chemin est frappée
	alarmEvery = 9,       -- s entre deux alertes « émetteur attaqué »
	pulseEvery = 3.2,     -- s entre deux battements sonores
	wallReach = 30,       -- portée des coups contre un tronçon
	bossDamage = 40,      -- coup d'un boss (tronçon, émetteur, tourelle)
}

-- « For Supplies » avec sa base (scripts/base.lua) : des vagues bien plus nombreuses, qui
-- frappent fort sur les protections. Hors de ce mode, rien ne change.
-- Courbe réglée avec tools/simulateur_equilibrage.lua : première nuit plus douce, puis montée.
config.supplies = {
	waves = {
		-- vague 1 = 35 infectés, vague 5 = 85, vague 10 = 147 (450 au plus)
		budgetBase = 22.5, budgetSlope = 12.5, budgetCap = 450,
		-- un colosse de plus toutes les deux vagues à partir de la 4, dix au plus
		spitterCountCap = 12, exploderCountCap = 8, tankCountBase = 2, tankCountCap = 10,
		tankCountSlopeDiv = 2,
		-- Pour la fluidité, 36 vivants au plus : le reste arrive par flots.
		maxAliveBase = 18, maxAliveCap = 36, sleeperShare = 0, statueShare = 0,
		groupMin = 4, groupMax = 8, groupMemberDelay = 0.25,
		groupIntervalBase = 6, groupIntervalMin = 2, groupIntervalSlope = 0.4,
		preparationTime = 30, intermissionTime = 35,
	},
	structureDamage = 3, -- sur les tronçons, les portes et l'émetteur
	turretDamage = 1.5,  -- sur les tourelles
	startScrap = 60,
	startKits = { mg = 1 },
	-- Une tourelle vaut un tour : une nuit rapporte environ 100 (vague 1) à 250 (vague 5), les
	-- caches une soixantaine. La mitrailleuse se paie dès le premier jour avec les caches.
	price = { mg = 110, blast = 160, scan = 60 },
	kitsPerWave = 1,     -- et l'établi n'en vend qu'une par vague
	repairPrice = 30,    -- remettre une tourelle à neuf
	killScrap = { normal = 1, sprinter = 1, spitter = 2, exploder = 2, screamer = 2, tank = 5 },
	waveScrap = 25,
	-- L'impulsion de l'émetteur : U à côté de lui, une fois par vague, les infectés proches titubent.
	pulse = { radius = 220, stun = 4 },
	maxTurrets = { 6, 9, 12 }, -- avec une, deux, trois lignes
}

config.ammo = {
	pistolWeaponID = 'p320',
	pistolAmmoID = '9x19MM',
	magSize = 17,              -- chargeur reel du p320 (17) ; chambre : +1
	chamberAmount = 1,         -- capacite totale chargee : 17 + 1 = 18
	startReserve = 51,             -- maximum reel : maxAmmo=51 du dump P320
	                                -- (game/weapons/p320.lua) — pas de reserve infinie
	reserveCap = 51,           -- maxAmmo reel du p320 (pas 96)
	lowAmmoAlert = 6,              -- alerte sous 6 cartouches totales
	shotgunUnlockWave = 2,         -- fusil a pompe des la vague 2 (accompagne le x3)
	shotgunWeaponID = 'remington_870',
	shotgunAmmoID = '12G',
	shotgunMagSize = 5,        -- tube reel du Remington 870
	shotgunChamberAmount = 1,  -- total charge : 5 + 1 = 6 cartouches
	shotgunReserveCap = 25,    -- maxAmmo reel du Remington 870
	shotgunStartReserve = 6,
	intermissionPistolDrop = 24,   -- ravitaillement par intermission (horde x3)
	intermissionShotgunDrop = 6,
	dropLifetime = 45,             -- disparition des drops au sol
	dropBlinkTime = 5,             -- clignotement avant disparition
	maxDropsOnGround = 24,         -- plafond de drops logiques au sol (horde x3)
	supplyMinDistance = 120,       -- largage autour du joueur (px)
	supplyMaxDistance = 260,
	pickupRadius = 48,             -- ramassage logique de proximite (px)
}

-- --- Divers ---------------------------------------------------------------
-- --- Vue du ciel des caches (scripts/cache_map.lua), avec le Ravitaillement éloigné ---
config.cacheMap = { enabled = true }

-- --- Caches lointaines (scripts/scavenge.lua) -------------------------------
-- from / to : part de la plus longue distance à pied depuis le départ.
config.scavenge = {
	spacing = 160,             -- px entre deux caches, et depuis le départ
	samples = 300,             -- tuiles examinées par palier et par cache
	doorRadius = 32,           -- px autour d'une porte verrouillée
	pistolBox = 17,            -- cartouches d'une boîte pour le pistolet
	guardTrigger = 220,        -- px : les gardes sortent quand le joueur approche
	guardMin = 96,             -- px entre un garde et la cache
	guardMax = 230,
	-- Carte à quartiers (scripts/places.lua) : par palier, ce que la spécialité du lieu ajoute
	-- aux caches. Armes : postes militaires et réserves seulement ; boîtes : palier + extra,
	-- une seule ailleurs.
	stash = {
		reach = 28,                          -- px : on ramasse en passant dessus
		scrap = { 8, 15, 25 },
		med = { 0.25, 0.35, 0.5 },           -- part de la santé maximale
		molotov = { 1, 1, 2 },
		frag = { 1, 1, 2 },
		planks = { 1, 2, 3 },
		armsExtraBoxes = 2,
		kitEvery = 3,                        -- la cache de pièces la plus lointaine : un kit
	},
	tiers = {
		{ from = 0.25, to = 0.5, count = 4, boxes = 1, guards = 0, guardKinds = {},
			weapons = { 'sf19', 'sawn_off_shotgun', 'sw457s' } },
		{ from = 0.5, to = 0.75, count = 4, boxes = 2, guards = 2, guardKinds = { 'normal', 'sprinter' },
			weapons = { 'remington_870', 'mp5', 'ds_crossbow', 'mini_uzi', 'ump40' } },
		{ from = 0.78, to = 1, count = 4, boxes = 3, guards = 3, guardKinds = { 'tank', 'sprinter', 'normal' },
			weapons = { 'ar15', 'ak47', 'hk417', 'm1014' } },
	},
}

config.spawn = {
	minDistanceFromPlayer = 500,   -- distance minimale d'apparition (px)
	maxSpawnAttempts = 12,
	-- Grande carte : au-delà, un arrivant mettrait trop longtemps à venir. Ignorée
	-- quand moins de trois repères sont assez près.
	maxDistanceFromPlayer = 1500,
}

-- --- Mode Zombie sur toutes les maps --------------------------------------
-- Le mutator Zombie convertit les ennemis existants et les renforts en
-- zombies sans armes et applique la playlist du mod. Le flux aléatoire et les
-- caisses à embuscade sont désactivés : seules les apparitions du mutator
-- Waves créent de nouveaux zombies. Les deux mutators restent cumulables.
config.global = {
	enabled = true,
	-- Conversion des ennemis préplacés puis scan des renforts apparus ensuite.
	-- Les alliés (relation PLAYER) et les civils restent intacts par défaut.
	convertExistingNPCs = true,
	convertCivilians = false,
	convertScanInterval = 0.25,  -- s : un renfort reste armé et humain jusque-là
	-- Le flux aléatoire et les embuscades appartenaient à l'ancien mode global.
	-- Ils sont désactivés : seules les apparitions du mutator Waves restent.
	continuousSpawns = false,
	spawnInterval = 2.5,           -- conservé pour compatibilité des tests purs
	spawnBackoffPerFailure = 0.05, -- allonge l'intervalle après les échecs PF
	spawnBackoffCap = 4,           -- multiplicateur maximal de cet intervalle
	spawnBatchMin = 1,
	spawnBatchMax = 2,
	maxAlive = 14,                 -- plafond d'ennemis vivants (mode global)
	minSpawnDist = 600,            -- distance min d'apparition (px)
	maxSpawnDist = 1400,           -- distance max d'apparition (px)
	pfScanRadius = 6,              -- rayon de scan getBestPFPoint (tuiles)
	-- repartition des categories (poids relatives)
	weights = { normal = 6, sprinter = 3, tank = 1, spitter = 1, exploder = 1, screamer = 0.5 },
	-- caisses d'armement a risque
	crates = {
		enabled = false,           -- plus d'embuscades hors mutator Waves
		count = 3,
		minDist = 700,             -- distance du point de depart joueur (px)
		maxDist = 1600,
		pistolAmmo = 34,           -- contenu : cartouches 9x19MM
		shotgunAmmo = 12,          -- contenu alterne : cartouches 12G
		ambushMin = 3,             -- embuscade au contact de la caisse
		ambushMax = 6,
		ambushSpawnRadius = 350,   -- rayon d'apparition de l'embuscade (px)
		alertRadius = 500,         -- zombies alertes par le bruit (px)
		triggerRadius = 70,        -- proximite joueur declenchant l'embuscade
	},
	maxGroundDrops = 24,           -- plafond de drops de mort visibles au sol (horde x3)
	-- lame immediate : le katana du mod « Katana » (Workshop 3489887638), troisième arme.
	-- Sans ce mod, le throwing_knife (« stab » + lancer), seule lame du jeu.
	katanaWeaponID = 'katana',
	bladeWeaponID = 'throwing_knife',
	bladeImmediate = true,         -- disponible des le chargement du niveau
}

-- Les zombies suivent la difficulté choisie dans le jeu (game.difficulty.id).
-- Le jeu applique déjà sa part : « True » frappe 1,5 fois plus fort, « Retro »
-- 0,75 fois, et crachats comme explosions suivent ses deux multiplicateurs.
-- meleeMult ne porte que le complément pour les coups au corps à corps.
-- healthMult : solidité des zombies ; dropMult : butin.
config.difficulty = {
	easy_real = { meleeMult = 0.7, healthMult = 0.8, dropMult = 1.5 },    -- « Easy »
	easy = { meleeMult = 1.0, healthMult = 1.0, dropMult = 1.0 },         -- « Normal », par défaut
	normal = { meleeMult = 1.25, healthMult = 1.15, dropMult = 0.85 },    -- « Hard »
	['true'] = { meleeMult = 1.0, healthMult = 1.3, dropMult = 0.75 },    -- « True »
	throwback = { meleeMult = 1.0, healthMult = 1.0, dropMult = 1.0 },    -- « Retro »
}
config.defaultDifficulty = 'easy'  -- aussi pour une difficulté personnalisée

-- --- Audio -----------------------------------------------------------------
config.audio = {
	-- Sons des zombies : le volume dépend de la distance au JOUEUR, la direction
	-- de la position à l'écran. L'écran montre environ 640 x 360 px (zoom 3).
	voiceVolume = 0.5,          -- VOLUME GÉNÉRAL : 0 = muets, 1 = deux fois plus fort
	voiceNear = 40,             -- px : volume maximal jusqu'à cette distance
	voiceRange = { normal = 700, sprinter = 800, tank = 1000, spitter = 750,
		exploder = 800, screamer = 800, step = 450 }, -- px : silence au-delà (step = bruits de pas)
	voiceCurve = 1.5,           -- 1 = baisse régulière, plus = baisse plus vite
	-- Les infectés se taisent en approchant : grognements muets à moins de quiet px, entiers
	-- à partir de full. De près, il ne reste que leurs pas (et les cris d'attaque).
	voiceHush = { quiet = 150, full = 300 },
	footstepFactor = 0.5,       -- volume des pas des infectés (1 = celui du jeu)
	maxVoices = 4,              -- grognements en même temps, les plus proches (pas : idem)
	voiceTotal = 1.3,           -- tous les zombies ensemble : 1.3 fois un seul au contact
	-- Derrière un mur ou une porte fermée : volume et aigus conservés (1 = tout).
	wall = { volume = 0.55, treble = 0.25, interval = 0.2 },
	-- Signaux de danger de l'explosif, hors volume général : plein volume jusqu'à
	-- near, bien au-delà du rayon de l'explosion, puis baisse jusqu'à range.
	alert = { volume = 1, fuse = { near = 200, range = 800 },
		burst = { near = 250, range = 1300 },
		-- hurleur : inspiration et cri, moins forts que ceux de l'explosif
		inhale = { volume = 0.6, near = 200, range = 800 },
		scream = { volume = 0.7, near = 250, range = 1400 } },
	tankLayerVolume = 0,        -- couche grave au contact d'un Tank : 0, il approche sans bruit
	tankLayerRange = 1200,      -- px : elle s'efface avec la distance du plus proche
	-- Grognements/cri de fond et pas, en secondes, par instance. Les champs
	-- meleeSwingSound/ImpactSound custom restent nil : repli vanilla sûr après
	-- le crash soundObj, les voix du mod restant jouées via audio_director.
	voiceIntervals = { normal = 5.0, sprinter = 3.5, tank = 6.0, spitter = 4.5,
		exploder = 4.0, screamer = 4.5 },
	voiceJitter = 0.4,          -- intervalle tiré à +/- 40 %, jamais en choeur
	voiceGap = 0.3,             -- s minimum entre deux grognements, tous zombies
	calmVoiceFactor = 2,        -- un zombie calme grogne deux fois moins souvent
	calmVoiceVolume = 0.65,     -- et moins fort
	moveSoundIntervals = { sprinter = 1.8, tank = 2.2 },
	-- ANTIDOTE : grillons, eau, ventilation, groupes électrogènes, réfrigérateurs.
	ambience = 0.7,             -- 0 = coupés, 1 = volume prévu par le jeu
}

-- --- La horde des égouts, sur ANTIDOTE (scripts/sewer_horde.lua) -----------
-- Le double des 141 infectés que la carte pose dans les égouts. `alive` borne le
-- coût à l'image (le reste attend en réserve), `every` le débit des renforts.
config.sewerHorde = {
	enabled = true,
	waves = { -- tanks, exploders : nombre par vague ; sprinters : part du reste
		{ size = 27, alive = 18, every = 0.35, sprinters = 0.2 },
		{ size = 40, alive = 24, every = 0.28, sprinters = 0.3, exploders = 1 },
		{ size = 53, alive = 30, every = 0.22, sprinters = 0.4, exploders = 2, tanks = 1 },
		-- breath : une accalmie au milieu de la vague.
		{ size = 70, alive = 36, every = 0.18, sprinters = 0.45, exploders = 3, tanks = 2, breath = true },
		-- Le sommet : `surge` = débit jusqu'à ce que la galerie soit pleine, une fois.
		{ size = 92, alive = 40, every = 0.14, surge = 0.06, sprinters = 0.55, exploders = 3, tanks = 3, breath = true },
	},
	damage = 0.5,           -- part des coups ordinaires : ils sont très nombreux
	tankPace = 1.8,         -- les colosses courent aussi
	firstDelay = 3,         -- s avant les premiers renforts
	pause = 7,              -- s entre deux vagues : le temps de recharger
	breath = 7,             -- s d'accalmie au milieu d'une grande vague
	lastPause = 10,         -- s avant la dernière : le calme avant
	lastTailTime = 10,      -- tailTime de la dernière vague : la fin ne traîne pas
	leftover = 3,           -- rescapés qu'on ramène ou achève : une accalmie n'en garde aucun
	minDistance = 360,      -- px de Sean, au moins (et toujours hors de l'écran)
	maxDistance = 1400,
	viewMargin = 48,        -- px autour de l'écran
	blindDistance = 560,    -- px : distance exigée si la vue est illisible
	tries = 40,             -- cases essayées par apparition
	retry = 0.25,           -- s après un essai sans case libre
	stuckTime = 10,         -- s sans se rapprocher, hors de l'écran : reposé ailleurs
	closeRange = 80,        -- px : au contact, il n'est pas coincé
	maxMoves = 3,           -- puis il meurt
	tailTime = 12,          -- s sans mort en fin de vague : les derniers sont ramenés, puis achevés
	maxBodies = 140,        -- corps gardés ; au-delà, retirés hors de l'écran
	hardBodies = 200,       -- jamais plus, même à vue
}

-- --- Sean et Steve pendant la partie, sur ANTIDOTE (scripts/radio.lua) ------
config.radio = {
	enabled = true,
	calm = 3,                -- s sans aucun zombie en chasse avant de recevoir un appel
	thoughtCalm = 1.5,       -- s de calme avant une remarque de Sean
	hunt = 640,              -- px : plus loin, un zombie éveillé ne fait taire personne
	range = 900,             -- px : plus loin de son lieu, une phrase ne se dit plus
}

-- --- Le temps de Steve, sur ANTIDOTE (scripts/steve_timer.lua) --------------
config.steve = {
	enabled = true,
	minutes = 20,            -- pour rapporter l'antidote, à compter de sa prise ; coupé avec Fuite
	urgent = 120,            -- s restantes : le compte passe au rouge et bat
	reload = 180,            -- s rendues, une fois par partie, à une sauvegarde qui a moins
}

-- --- Cris pendant les combats de zombies (scripts/zombie_talk.lua) ----------
config.talk = {
	enabled = true,
	first = 6,               -- s après le chargement
	gap = 18,                -- s au moins entre deux cris du joueur
	range = 420,             -- px : zombies éveillés comptés autour du joueur
	horde = 6,               -- zombies à portée : « ils sont trop nombreux », une fois par assaut
	fought = 4,              -- zombies tués et coups reçus : en dessous, ce n'était pas un combat
	calm = 2.5,              -- s sans aucun zombie éveillé avant de dire « c'était le dernier »
}

-- --- Effets de sang et limites de nettoyage ---------------------------------
config.fx = {
	maxBloodSplats = 64,          -- plafond strict des splats créés par le mod
	bloodInterval = 1.1,          -- une trace seulement si le zombie a bougé
	bloodMoveThreshold = 4,       -- px entre deux traces
	bloodOffset = 3,              -- décalage maximal de la trace (px)
	explosions = {
		-- Choix de game design : une explosion sur trois serait trop peu
		-- lisible/injuste sur les petits. Un Tank sur trois, jamais Normal/Sprinter.
		chances = { normal = 0, sprinter = 0, tank = 1 / 3 },
		damage = 60,               -- dégâts au centre, décroissants avec la distance
		minDamage = 14,
		radius = 110,              -- pixels monde, bien plus court qu'une frag vanilla
		armorPenetration = 0,
		noiseRadius = 900,
		maxQueue = 8,              -- plafond strict des explosions en attente
		maxPerFrame = 1,           -- étale le coût et évite les récursions DIED
		maxChainDepth = 1,         -- une réaction en chaîne, pas une boucle infinie
	},
}

-- --- Horde : endormis, chasse, encerclement et ralentissement ---------------
-- Deux groupes dorment sur la map (parts dans config.waves : sleeperShare pour
-- les rôdeurs, statueShare pour les statues — mode zombie : 1 statue sur 7 de
-- tous les zombies) :
--   rôdeur (lurker) : immobile tant que le joueur n'est pas REPÉRÉ, c'est-à-dire
--     vu par n'importe quel zombie ; tous les rôdeurs foncent alors ensemble. Un
--     rôdeur qui entend un tir du joueur se réveille aussi, mais seul ;
--   statue : sourde, immobile jusqu'à voir ELLE-MÊME le joueur (même si d'autres
--     l'ont détecté : onPlayerSpotted ne la réveille pas), le toucher presque
--     ou être blessée.
config.horde = {
	enabled = true,
	sightRange = 420,            -- px : portée de vue d'un zombie
	-- MODE ZOMBIE (quarantine) : vision 360°, on ne passe plus dans leur dos.
	-- Découpage par mode comme pour l'ouïe (hearZone/hearZoneOther) :
	-- controller:zombieSightIsVanilla décide, un converti garde l'ancien
	-- comportement même sur la map de quarantaine. Le cône vanilla du goon
	-- (160°) des zombies passés aux aguets est élargi par npc:setFOV
	-- (controller:attendZombie). « Ennemis toujours en alerte » garde son 360°
	-- partout ; un zombie penché sur un corps garde son cône réduit (feast).
	sightFov = 360,              -- degrés : mode zombie — cône de vue des endormis
	sightFovOther = 120,         -- degrés : autres modes (ANTIDOTE, SOURDINE,
	                             -- Fuite, cartes globales) et zombies convertis
	touchRange = 40,             -- px : « presque au contact », cône ignoré
	sightInterval = 0.25,        -- s entre deux lancers de rayon du même zombie
	sightChecksPerFrame = 4,     -- budget de base de lancers de rayon de vue par frame
	-- À 360° le cône ne filtre plus : le budget devient adaptatif —
	-- max(sightChecksPerFrame, min(zombies dus, sightChecksMaxPerFrame)) — pour
	-- que chacun soit servi dans son sightInterval même à horde dense ou à
	-- faible fps, sans dégrader la détection. Plafond dur borné le coût/frame.
	sightChecksMaxPerFrame = 8,  -- plafond dur du budget adaptatif par frame
	-- Ennemis de la map convertis et rôdeurs alertés : sens du jeu (bruit,
	-- lumière, soupçon, fouille), puis chasse tant qu'ils voient le joueur.
	-- MODE ZOMBIE (quarantine) : ouïe alignée sur les ennemis de base, jusqu'au
	-- bruit du P320 vanilla (noiseRadius = 2500, weapons/p320.lua) ; les bruits
	-- des autres zombies ne sont plus vetoés, et un zombie déjà éveillé reprend
	-- la réception vanilla onHearSound (controller:hearsNoise, setupDormantHearing).
	hearZone = 2500,             -- px : mode zombie — un bruit plus lointain est ignoré
	hearZoneOther = 700,         -- px : autres modes (ANTIDOTE, SOURDINE, Fuite,
	                             -- cartes globales) et zombies convertis — inchangé
	-- ANTIDOTE pose environ 250 infectés : loin du joueur, ils dorment sans rien
	-- coûter, et se remettent aux aguets bien avant qu'il puisse les voir.
	far = {
		wake = 1000,             -- px : aux aguets en deçà
		sleep = 1200,            -- px : endormis au-delà (l'écart évite les va-et-vient)
		awakeMax = 70,           -- infectés actifs à la fois, ceux en chasse compris
		interval = 0.5,          -- s entre deux passages
		stirred = 10,            -- s : attiré par un bruit, il ne se rendort pas aussitôt
	},
	chaseSightRange = 900,       -- px : au-delà, le poursuivant perd le joueur
	loseGrace = 1.0,             -- s : il devine encore la position après la perte
	loseTimeout = 12,            -- s sans le revoir : il abandonne et se calme
	sleeperMinDistance = 450,    -- px : distance minimale au joueur au placement
	sleeperMaxDistance = 1600,   -- px : au-delà, un endormi ne serait jamais croisé
	sleeperSpacing = 64,         -- px : écart minimal entre deux endormis
	sleeperCandidates = 14,      -- emplacements comparés pour chaque endormi
	sleeperRetries = 4,          -- échecs avant de rendre l'ennemi à la vague
	maxPathWritesPerFrame = 10,  -- destinations réécrites au plus par frame
	-- Encerclement : à courte distance, les zombies se répartissent autour du
	-- joueur au lieu d'arriver tous du même côté.
	surround = {
		enabled = true,
		radius = 220,            -- px : au-delà, ligne droite vers le joueur
		leaveFactor = 1.25,      -- hystérésis : sortie du groupe à radius * facteur
		minCount = 3,            -- en dessous, ligne droite
		maxSlots = 12,           -- directions distinctes ; les autres foncent droit
		commitRange = 48,        -- px : à cette distance, droit sur le joueur
		-- Spirale : le point visé est tourné de maxTurn au plus et ramené à
		-- approachFactor de la distance restante. Plus le facteur approche de 1,
		-- plus le zombie contourne avant d'attaquer (0.92 et 45 degrés : environ
		-- 130 degrés entre 220 px et le contact ; 0.6 : à peine 50 degrés).
		approachFactor = 0.92,
		approachMax = 150,       -- px : point visé jamais plus loin du joueur
		maxTurn = 45,
		tolerance = 20,          -- degrés : direction atteinte, droit sur le joueur
		interval = 0.25,         -- s entre deux recalculs
		blockedTime = 2.0,       -- s de ligne droite imposée après un blocage
	},
	hearRadius = 600,            -- repli si le moteur ne fournit pas le rayon
	playerStimulusRadius = 120,  -- bruit placé près du joueur = stimulus joueur
	contactRange = 36,           -- distance de contact du gate de frappe (px)
	immediateContact = true,     -- ne pas attendre l'animation si à portée
	slowDuration = 3.0,          -- durée d'une pile par zombie impactant
	slowPerStack = 0.15,         -- -15 % de vitesse par source différente
	slowMax = 0.6,               -- cumul plafonné à -60 %
	slowMinMultiplier = 0.25,
}

-- --- Alerte sur la carte ANTIDOTE (scripts/antidote_alert.lua) --------------
-- Les infectés restent à leur poste. Une entrée par difficulté du jeu :
--   chasers         poursuivants à la fois (blessure et contact passent toujours)
--   near / quiet    px : départ quand le joueur passe là, en courant / en marchant
--   nearDelay       s passées à cette distance avant de partir
--   sight           px : vue franche dans le cône ; sightDelay : s avant de partir
--   spread          voisins de la même pièce entraînés ; spreadRadius en px
--   investigators   curieux attirés par le bruit à la fois
--   gunshot, suppressed, loud (mêlée, porte), other, scream : portées en px
--   reserveShare    part des hordes en réserve qui sort
do
	local function level(chasers, near, quiet, nearDelay, sight, sightDelay, spread, spreadRadius,
			investigators, gunshot, suppressed, loud, other, scream, reserveShare)
		return { chasers = chasers, near = near, quiet = quiet, nearDelay = nearDelay, sight = sight,
			sightDelay = sightDelay, spread = spread, spreadRadius = spreadRadius,
			investigators = investigators, gunshot = gunshot, suppressed = suppressed, loud = loud,
			other = other, scream = scream, reserveShare = reserveShare }
	end
	config.antidoteAlert = {
		easy_real = level(3, 80, 40, 0, 180, 0, 1, 80, 2, 260, 96, 140, 96, 300, 0.5),
		easy = level(4, 96, 48, 0, 220, 0, 1, 96, 3, 320, 120, 170, 120, 360, 0.65),
		normal = level(6, 112, 56, 0, 260, 0, 2, 128, 4, 400, 150, 210, 150, 440, 0.8),
		['true'] = level(7, 120, 64, 0, 280, 0, 3, 144, 5, 480, 180, 240, 170, 520, 1),
		throwback = level(4, 96, 48, 0, 220, 0, 1, 96, 3, 320, 120, 170, 120, 360, 0.65),
		fov = 120,             -- degrés : cône de vue
		quietSpeed = 45,       -- px/s : en deçà le joueur est discret (marche 30, course 90)
		quietDelay = 1.2,      -- s : discret, tout près, avant qu'il ne se retourne
		touch = 40,            -- px : à cette distance, le plafond ne retient plus
		interval = 0.2,        -- s entre deux passages
		spreadDelay = 0,       -- s avant que les voisins ne réagissent
		muffle = 0.5,          -- à travers un mur, part de la portée qui reste
		investigateTime = 10,  -- s pendant lesquelles un curieux garde sa place
		loseTimeout = 8,       -- s sans revoir le joueur avant de reprendre son poste
	}
end

-- --- HUD / messages ---------------------------------------------------------
-- messageMode : 'notifier' (toast HUD non modal, signature reelle observee :
--   createHUDEventNotifier(top, bottom, quad, son)) | 'popup' (modal) | 'log'.
-- notifierQuad : quad d'icone enregistre du jeu (bs_ui.txt). Un quad invalide
--   fait planter la boucle de dessin de facon asynchrone.
config.hud = {
	-- 'overlay' : HUD contextuel du mod (scripts/hud_overlay.lua). Le notifier
	-- vanilla reste le repli automatique si la couche n'est pas affichable.
	messageMode = 'overlay',
	-- Options d'accessibilité du HUD contextuel :
	overlay = {
		alwaysVisible = false,  -- true : vague/ennemis affichés en permanence
		reducedMotion = false,  -- true : apparition immédiate, aucun fondu
		largeText = false,      -- true : textes agrandis
	},
	-- Les lignes de debug vont au journal ; true les affiche aussi à l'écran.
	debugOnScreen = false,
	-- --- repli notifier uniquement ---
	-- quad prouve par le keychain vanilla (meme fonction) : 'hud_pickup_key'.
	-- ATTENTION : appel en DOT obligatoire (game.createHUDEventNotifier(a,b,c,d)),
	-- un appel en deux-points decale les args et fait planter la boucle de dessin.
	notifierQuad = 'hud_pickup_key',
	-- ligne de statut periodique du repli (secondes ; 0 = desactive)
	statusInterval = 10,
}

-- --- Nuages toxiques (scripts/ambient_overlay.lua) --------------------------
-- Shader animé, figé en pause. Dessiné après la vision nocturne pour rester
-- visible, et sous le noir : on ne voit les nuages que dans le champ de vision.
-- Avec le mutator Zombie seulement.
config.ambientOverlay = {
	enabled = true,
}

-- --- Noir complet hors du champ de vision (scripts/darkness.lua) ------------
-- Tout est noir sauf un cône devant le joueur, coupé par les murs, et un petit
-- disque autour de lui. Avec le mutator Vision nocturne seulement.
config.darkness = {
	enabled = true,
	halfAngle = 46,      -- degrés : demi-ouverture du cône
	angleSoft = 16,      -- degrés : fondu sur les côtés
	range = 430,         -- px : portée
	rangeSoft = 150,     -- px : fondu au bout
	bodyRadius = 36,     -- px : disque autour du joueur
	bodySoft = 29,       -- px : fondu autour du disque
	wallReveal = 18,     -- px : épaisseur de mur visible
	wallSoft = 34,       -- px : fondu derrière un mur
	rays = 96,           -- rayons de l'éventail (coût)
	-- Lunettes éteintes : part de lumière gardée, près du joueur puis au bout du
	-- cône. Ces valeurs en laissent 13 % en moyenne : un zombie se devine à peine.
	-- Monter offNear ou offFar éclaircit ; 1 et 1 = même image que lunettes allumées.
	offNear = 0.30,
	offFar = 0.04,
	offCurve = 0.7,      -- plus petit = s'assombrit plus vite près du joueur
	offFade = 0.3,       -- s : fondu quand on les éteint
}

-- --- Batterie des lunettes (scripts/nvg_battery.lua) ------------------------
-- Les lunettes se vident allumées et se rechargent éteintes. Le joueur les
-- allume et les éteint avec la touche du jeu. Une seule batterie, même avec les
-- lunettes du mod « Green Eyed Devil ». enabled = false : usage illimité.
config.battery = {
	enabled = true,
	drainTime = 60,      -- s d'usage pour vider une batterie pleine
	rechargeTime = 60 / 1.8, -- s (33), éteintes, pour la remplir
	low = 0.25,          -- alerte sous 25 %
	flicker = 0.15,      -- scintillement sous 15 %
	restart = 0.15,      -- charge exigée pour rallumer après une coupure à 0 %
	flickerEvery = 2.2,  -- s entre deux scintillements
	flickerTime = 0.14,  -- s
	flickerDepth = 0.6,  -- 0 = aucun scintillement
}

-- --- Vision nocturne (scripts/lighting.lua) ---------------------------------
-- Active la vision nocturne du jeu au début de la partie ; le joueur garde sa
-- touche pour la couper. Avec le mutator Vision nocturne seulement.
-- blackout et fogOfWar restent coupés : éteindre les lampes du jeu créait de
-- grandes zones blanches. C'est config.darkness qui fait le noir.
config.lighting = {
	enabled = true,
	blackout = false,
	fogOfWar = false,
	nvg = true,
	maintainInterval = 2.0,       -- s entre deux vérifications
	nvgReassert = false,          -- true : rallumée si le joueur la coupe (sans batterie)
	nvgStart = 0.28,              -- luminosité au moment d'allumer, 0 = noir du jeu, max 0,7
	-- Fortes lumières (lampadaire, phare) vues en vision nocturne : au-dessus de
	-- knee, elles sont comprimées. slope plus petit = plus sombre. knee 0 = image du jeu.
	-- peak : plafond jamais dépassé (avant le bloom du jeu). 0 = sans plafond.
	nvgGlare = { knee = 0.8, slope = 0.25, peak = 1.6 },
	-- Mode zombie SANS le modificateur Vision nocturne : les lunettes sont celles du jeu
	-- (cartes de nuit). Compression plus forte, sinon une lampe proche blanchit tout l'écran.
	zombieGlare = { knee = 0.55, slope = 0.12, peak = 1.2 },
	-- Lunettes du mod « Green Eyed Devil » : ne pas retirer leur vision nocturne.
	preserveCapabilityIfHasWeapon = { 'nvb', 'nvq' },
}

--- --- Boss (scripts/boss.lua, fiches dans scripts/boss_data.lua) --------------
-- Avec le mutator Ravitaillement éloigné : vagues 5, 15, 25…
config.bosses = {
	enabled = true,
	first = 5,             -- première vague à boss
	every = 10,            -- puis toutes les `every` vagues (5 : deux fois plus souvent)
	anyWaves = false,      -- true : aussi en Vagues sans Ravitaillement éloigné
	disabled = {},         -- ex. { goule = true } : espèce jamais tirée
	healthMult = 1.0,      -- santé de tous les boss
	bulletMult = 0.10,     -- balles (tourelles comprises) : très résistants
	fireMult = 6,          -- feu : leur faiblesse
	burnSeconds = 7,       -- secondes de flammes, au minimum, pour en consumer un
	explosionMult = 0.6,
	meleeMult = 0.10,
	molotovs = 2,          -- donnés à l'approche d'un boss (le jeu en porte 2 au plus)
	resupply = 30,         -- s sans Molotov devant un boss avant d'en recevoir un
	-- Butin sur le cadavre (scripts/boss_loot.lua). ammo : balles (un quart en cartouches avec
	-- le fusil) ; med : part de la santé max ; kit : une tourelle ; rare : chance d'une arbalète.
	loot = {
		reach = 48, search = 1.6,
		boucher = { scrap = 30, ammo = 40, med = 0.6, rare = 0.15 },
		couveuse = { scrap = 30, med = 1, molotov = 2, kit = 'scan', rare = 0.1 },
		sonneur = { scrap = 35, ammo = 30, kit = 'blast', rare = 0.15 },
		blinde = { scrap = 50, ammo = 50, kit = 'mg', rare = 0.15 },
		ecorche = { scrap = 30, med = 0.5, frag = 2, rare = 0.35 },
		goule = { scrap = 30, med = 1, ammo = 30, rare = 0.15 },
		brumeux = { scrap = 30, molotov = 2, ammo = 30, rare = 0.15 },
	},
}

--- --- Retours à l'impact (scripts/feedback.lua) -----------------------------
config.feedback = {
	enabled = true,
	hitSounds = true,      -- un son mat quand le joueur touche un zombie
	hitVolume = 0.8,
	hitEvery = 0.07,       -- s au plus entre deux sons (tir automatique)
	killSound = true,      -- choc sourd quand un zombie tombe
	killVolume = 0.7,
	shake = true,          -- vue secouée aux explosions (jamais avec reducedMotion)
	shakeForce = 10,       -- px à l'épicentre
	shakeRange = 420,      -- px : au-delà, rien
	shakeTime = 0.35,      -- s
	-- Éclair des explosions (confort). Le jeu : 1000 px, opacité 75.
	flashSize = 260,       -- px au plus
	flashAlpha = 30,       -- opacité au plus, de 0 à 255
}

-- --- Vagues spéciales (scripts/special_waves.lua) ---------------------------
-- Avec le mutator Vagues. Tirées au sort, jamais deux fois la même d'affilée.
config.specialWaves = {
	enabled = true,
	every = 5,             -- une vague sur 5 (0 = jamais)
	announceTime = 10,     -- s : annonce avant le début de la vague
	kinds = { rush = true, fog = true, silent = true, static = true, tanks = true },
	-- Ruée : que des sprinters. Part du budget de la vague, puis plafond.
	rush = { budget = 0.6, max = 36 },
	-- Meute : 3 tanks à partir de la vague 10, un de plus toutes les 5 vagues.
	tanks = { minWave = 10, count = 3, slope = 5, max = 5, budget = 0.6 },
	-- Brouillard : dégagé jusqu'à near, épais à partir de far (px).
	fog = { near = 70, far = 210, alphaFloor = 0.7, alphaMax = 0.9,
		light = 0.3,       -- teinte : 1 = aussi clair que les nuages (éblouit)
		fade = 3 },        -- s pour tomber et se lever
	-- Parasites des lunettes, avec Vision nocturne : 1 = au plus fort.
	static = { strength = 0.75 },
}

-- --- Bonus entre les vagues (scripts/wave_bonus.lua) ------------------------
-- step : effet d'un choix ; max : nombre de fois où il se cumule.
config.bonus = {
	enabled = true,
	every = 1,             -- après chaque vague
	choices = 3,           -- 1 à 3
	delay = 1,             -- s entre la fin de la vague et la fenêtre
	guard = 0.5,           -- s : clics et touches ignorés à l'ouverture
	list = {
		battery = { step = 0.25, max = 3 },   -- autonomie des lunettes
		recharge = { step = 0.35, max = 3 },  -- vitesse de recharge des lunettes
		reload = { step = 0.12, max = 3 },    -- durée de rechargement en moins
		maxHealth = { step = 15, max = 3 },   -- points de vie (105 au départ)
		quiet = { step = 0.2, max = 3 },      -- bruit de pas en moins
		melee = { step = 0.25, max = 3 },     -- dégâts de mêlée en plus
		heal = { step = 50 },
		ammo = {},
	},
}

-- --- Mode Fuite (scripts/escape.lua) ----------------------------------------
-- Atteindre une sortie avant la horde. Avec le mutator Fuite seulement.
-- La composition, les groupes et le plafond de vivants viennent de config.waves.
config.escape = {
	enabled = true,
	-- Sortie : longueurs de trajet à pied, en px (16 px par tuile).
	pathMin = 1100,          -- plus court, la sortie est trop facile
	pathMax = 4200,
	pathFloor = 400,         -- petite carte : minimum accepté faute de mieux
	straightMin = 500,       -- distance à vol d'oiseau minimale
	farShare = 0.75,         -- parmi les lieux à au moins 75 % du trajet le plus long
	room = 2,                -- tuiles libres exigées autour de la sortie
	levelEndMargin = 240,    -- distance aux zones qui terminent un niveau
	exitMemory = 4,          -- dernières sorties évitées sur la même carte (session en cours)
	exitGap = 640,           -- px entre elles et la nouvelle, si la carte le permet
	tries = 3,               -- lieux soumis à la recherche de chemin du jeu (jusqu'à 0,1 s chacun)
	searchDelay = 1,         -- s de jeu avant de chercher
	searchRetry = 2,         -- s entre deux essais
	searchMax = 5,           -- essais avant de prévenir le joueur
	searchSlow = 15,         -- s entre deux essais ensuite
	sceneWait = 10,          -- s : carte à histoire, attente maximale de l'introduction
	-- Étapes avant l'ouverture de la sortie (scripts/escape_steps.lua). max = 0 : aucune.
	-- Leur nombre est tiré au sort ; moins si la carte n'a pas la place.
	steps = {
		min = 1, max = 2,
		kinds = { 'power', 'key' },            -- retirer un type l'enlève du tirage
		power = { time = 6, radius = 64,       -- s à passer sur place, px autour du lieu
			noise = 700, noiseEvery = 1.5 },   -- portée du bruit (px), toutes les 1,5 s
		key = { time = 0, radius = 40 },       -- ramassée en arrivant dessus
		pathMin = 600, pathMax = 1800,         -- px à pied jusqu'à l'étape suivante
		straightMin = 300, farShare = 0.5,     -- mêmes règles que pour la sortie
		exitMin = 800, exitMax = 3000,         -- px à pied de la dernière étape à la sortie
		gap = 400,                             -- px entre le départ, les étapes et la sortie
		smallMap = 1500,                       -- aucun lieu plus loin que ça : une seule étape
		tries = 2,                             -- recherches de chemin du jeu par tronçon
	},
	-- Délai idéal : calculé pour chaque sortie par scripts/escape_time.lua, qui
	-- décrit tous les réglages. Pour essayer : tools/escape_time.lua --tableau.
	time = {
		pace = 0.9,          -- part de la vitesse de course tenue sur un vrai trajet
		margin = { easy = 0.45, normal = 0.2, hard = 0.05 }, -- temps en plus
		min = 30, max = 240, -- s
		adapt = 0.5,         -- 0 = ignore vos parties ; 1 = suit seulement la dernière
	},
	alerts = { 60, 30, 10 }, -- s restantes
	urgentTime = 30,         -- s : le compte à rebours passe en rouge
	-- Arrivée.
	exitRadius = 48,         -- px
	holdTime = 2,            -- s à tenir dans la zone
	pixelsPerMetre = 32,     -- affichage des distances
	-- Horde.
	hordeWave = 4,           -- vague de départ ; +1 à chaque file épuisée
	groupInterval = 3,       -- s entre deux groupes
	spawnRetry = 0.4,        -- s après une apparition refusée
	spawnMin = 500,          -- px du joueur
	spawnMax = 1100,
	hordePathMax = 2400,     -- px à pied : plus loin, la horde mettrait trop longtemps
	spawnTries = 24,
	spawnMisses = 5,         -- échecs avant d'accepter un point plus proche
	pointsRefresh = 10,      -- s entre deux relevés des lieux d'arrivée
	exitClearance = 260,     -- px : aucun zombie n'apparaît plus près de la sortie
}

-- Blessure : true remplace le voile rouge et le fondu au noir du jeu par un
-- liseré rouge sur les bords (scripts/hurt_view.lua) ; false = effet du jeu.
config.hurtView = { replaceGameEffect = true }

-- ---------------------------------------------------------------------------
-- Dégâts des zombies au joueur, dans toutes les difficultés : coups, crachats, explosions,
-- morsures et boss. Les valeurs des sections sont celles d'avant ce facteur.
config.zombieDamageFactor = 2

-- Mutator Infection (scripts/infection.lua). Niveaux en %, de 0 à 100.
-- D'abord la contamination monte coup après coup ; à 100 l'infection est contractée
-- et plus rien ne la guérit ni ne la fait reculer.
-- ---------------------------------------------------------------------------
config.infection = {
	scratch = 9,             -- contamination par griffure : 12 coups pour être infecté
	scratchTank = 16,        -- tank : 7 coups
	acid = 5,                -- crachat : 20
	hitDelay = 2.5,          -- s : une mêlée ne compte qu'un coup sur ce délai
	calmDelay = 20,          -- s sans coup avant que la contamination retombe
	calmDecay = 4,           -- points perdus par minute de calme
	riskAt = 60,             -- alerte « contamination élevée »
	onset = 1,               -- niveau au moment où l'infection est contractée
	growth = 1.5,            -- progression par minute : environ une heure jusqu'à 100 %
	worsen = 0.25,           -- infecté, part d'un nouveau coup ajoutée au niveau
	groanAt = 25,            -- gémissements de douleur
	groanEvery = 24,         -- s entre deux
	groanNoise = 180,        -- rayon du bruit (trousse de soin du jeu : 250) ; 0 = inaudible des zombies
	blurAt = 50,             -- bords de l'écran voilés
	blur = 0.3,              -- opacité du voile à 100 % ; 0 = aucun
	slowAt = 75,             -- course plus lente
	slow = 0.88,             -- vitesse gardée ; se multiplie avec l'encerclement
	drainEvery = 2,          -- à 100 % : s entre deux pertes de santé
	drainShare = 0.01,       -- part de la santé max perdue à chaque fois
	drainFloor = 0.25,       -- plancher : l'infection seule ne tue jamais
}

-- ---------------------------------------------------------------------------
-- Mutator Morts qui se relèvent (scripts/rising.lua).
-- ---------------------------------------------------------------------------
config.rising = {
	chance = 0.25,           -- part des zombies tués par balle, lame ou coup qui se relèveront
	delayMin = 8,            -- s au sol avant de se relever
	delayMax = 20,
	warning = 2.5,           -- s de tressaillements et de râle avant de se relever
	health = 0.5,            -- part de la santé maximale au réveil
	bodyHealth = 10,         -- points de vie du corps au sol : une balle suffit
	maxBodies = 8,           -- corps en attente en même temps ; au-delà, on meurt vraiment
	-- Carte ANTIDOTE : corps du décor qui se relèvent quand on vient les fouiller.
	mapBodiesMin = 3,
	mapBodiesMax = 4,
	mapRange = 56,           -- px du corps
}

-- ---------------------------------------------------------------------------
-- Zombies qui trébuchent en courant (scripts/trip.lua). Toujours actif.
-- ---------------------------------------------------------------------------
config.trip = {
	-- Probabilité par seconde de course. Les catégories absentes ne tombent jamais.
	chance = { sprinter = 0.012, normal = 0.003 },
	corpseMult = 4,          -- multiplicateur près d'un mort
	corpseRange = 40,        -- px
	corpsesKept = 40,        -- derniers morts retenus
	cooldown = 12,           -- s de répit après qu'un zombie s'est relevé
	again = 45,              -- s avant que le même retombe
	minSpeed = 55,           -- px/s : il court (normal 80, sprinter 107)
	minDistance = 80,        -- px du joueur : au contact, il frappe
	maxDistance = 900,       -- px : au-delà, personne ne le verrait
	interval = 0.5,          -- s entre deux mesures
}

-- ---------------------------------------------------------------------------
-- Mini-carte en haut à gauche (mutator « Mini-carte », scripts/minimap.lua).
-- ---------------------------------------------------------------------------
config.minimap = {
	size = 0.22,     -- diamètre du radar, en hauteurs d'écran
	margin = 0.025,  -- du bord haut et gauche, en hauteurs d'écran
	radius = 45,     -- tuiles (16 px) montrées autour du joueur (rayon)
}

-- ---------------------------------------------------------------------------
-- Jours et nuits du « Ravitaillement éloigné » (scripts/far_days.lua). Durées en
-- secondes, distances en pixels, couleurs { r, g, b, opacité } sur 255.
-- ---------------------------------------------------------------------------
config.farDays = {
	enabled = true,
	firstDay = 180,       -- le premier jour, avant la nuit 1
	day = 200,           -- les jours suivants (à la place de waves.intermissionTime)
	dusk = 20,           -- le soir tombe et l'alerte sonne à la fin du jour
	dawn = 4,            -- lever du jour
	dayLight = { 255, 214, 150, 34 },  -- lumière chaude ajoutée le jour (0 = aucune)
	nightShade = { 8, 12, 40, 90 },    -- voile bleu la nuit, sans le mutator Vision nocturne
	twoFrom = 4,         -- à partir de cette nuit, deux côtés attaquent
	group = 5,           -- infectés d'affilée d'un même côté, quand il y en a deux
	-- Objectifs dehors : on les fait en restant dans le cercle.
	outer = 0.68,        -- part du chemin vers le bord de la carte, depuis la base
	radius = 64,
	work = { generator = 12, radio = 18, beacon = 8 }, -- s à passer sur place
	scrap = { generator = 15, radio = 8, beacon = 5 }, -- ferraille gagnée
	guards = 4,          -- infectés attirés par le bruit
	guardKinds = { 'normal', 'sprinter', 'normal', 'normal' },
	guardMin = 160, guardMax = 320,
}

-- Démembrements et rampants (scripts/maim.lua). Chances par coup : tête, bras, jambes.
config.maim = {
	bladeID = 'katana',
	born = 1 / 14,           -- zombies classiques nés rampants
	crawlSpeed = 0.35,       -- part de la vitesse d'un rampant
	oneArm = 0.65, noArm = 0.4, -- dégâts avec un bras, sans bras
	heavy = 0.3,             -- part de la santé : coup lourd d'une arme ordinaire
	arms = { normal = true, sprinter = true, tank = true },
	legs = { normal = true, sprinter = true },
	lethal = {
		blade = { head = 0.55, arm = 0.35, legs = 0.1 },
		shotgun = { head = 0.4, arm = 0.35, legs = 0.25 },
		minigun = { head = 0.2, arm = 0.3, legs = 0.2 },
		blast = { head = 0.2, arm = 0.35, legs = 0.45 },
		gun = { head = 0.18, arm = 0.1 },
	},
	wounded = {
		blade = { arm = 0.55, legs = 0.15 },
		shotgun = { arm = 0.12, legs = 0.07 },  -- par plomb
		minigun = { arm = 0.08, legs = 0.05 },  -- par balle
		blast = { arm = 0.35, legs = 0.5 },
		gun = { arm = 0.14, legs = 0.1 },       -- coup lourd seulement
	},
	maxLimbs = 30,           -- membres au sol ; au-delà, le plus ancien disparaît
	maxShards = 40,          -- éclats d'une tête, même règle
	maxSprays = 8,           -- giclées en cours en même temps
	flight = 0.3,            -- s : durée de la chute d'un membre arraché
	bloodBudget = 200,       -- taches posées par carte (amputations et traînées)
	trailStep = 45, trailPools = 8, -- px entre deux taches d'un rampant, et leur nombre
	armTrail = 3,            -- taches laissées par un manchot qui marche
}

-- Le plongeon des marcheurs et des sprinteurs : une attaque parmi d'autres (le reste du
-- temps, le coup sur place, annoncé, sans recul). Jamais deux fois de suite.
config.lunge = {
	lungeChance = 0.35,   -- à chaque attaque possible
	lungeRecharge = 6,    -- s avant que le même zombie rebondisse
	lungeAtOnce = 2,      -- bonds en même temps, toute la horde
	lungeGap = 1.2,       -- s entre deux bonds de la horde
	lungeRetry = 1.5,     -- s avant un nouveau tirage de loin, après un refus
}

-- Porte fermée sur le chemin, ou vitre nettement plus courte : ils plongent par la fenêtre
-- (scripts/window_vault.lua).
config.window = {
	enabled = true,
	tick = 0.2,             -- s entre deux examens ; rien n'est calculé à chaque image
	searches = 1,           -- recherches de chemin au plus par examen
	tries = 3,              -- vitres comparées par recherche
	walk = 480,             -- px de marche au plus jusqu'à la fenêtre
	search = 960,           -- px de marche au plus pour comparer les chemins
	target = 600,           -- px : cible plus loin, rien
	detour = 48,            -- px : au-delà, le chemin court passe par la porte fermée
	after = 640,            -- px : vitre puis autre porte, au plus ce détour sur le chemin du jeu
	gain = 32,              -- px épargnés au moins quand aucune porte ne gêne
	thick = 3,              -- cases de vitre traversées au plus (épaisseur du mur)
	land = 18,              -- px : départ et arrivée à cette distance du mur (corps : 15)
	arrive = 20,            -- px du point de départ
	approach = 8,           -- s au plus pour l'atteindre
	smash = 0.5,            -- s : bras levés, la vitre casse à mi-temps
	leap = 0.45,            -- s : le plongeon
	down = 0.35,            -- s à la réception
	follow = 8,             -- s : un zombie aux aguets finit d'aller au bruit
	heard = 20,             -- s : un bruit plus vieux n'est plus suivi
	atOnce = 3,             -- franchissements en même temps
	retry = 1,              -- s avant un nouvel examen du même zombie
	cooldown = 5,           -- s après un franchissement
}

-- La morsure dans le dos (scripts/bite.lua). Distances en px, durées en s.
config.bite = {
	enabled = true,
	minDist = 28, maxDist = 90, -- zombie derrière le joueur…
	behind = 100,            -- … à plus de ces degrés du regard…
	dwell = 0.4,             -- … depuis tout ce temps
	warn = 0.35, leap = 0.15, -- annonce, puis le saut ; s'éloigner de cancelMove l'annule
	cancelMove = 30,
	duration = 1.6,          -- pour appuyer presses fois sur le coup au corps à corps
	presses = 3,
	ticks = { 0.4, 0.8, 1.2 }, tick = 8, fail = 6, -- dégâts : 30 sur 105 au pire
	floor = 5,               -- la morsure ne descend jamais sous ces points de vie
	hardMax = 2.5,           -- au-delà, la prise lâche quoi qu'il arrive
	latch = 7,               -- px : le zombie accroché se tient derrière le joueur
	shove = 34, stun = 1.5,  -- réussite : repoussé, sonné
	pause = 0.8,             -- échec : il lâche et souffle
	quiet = 0.5,             -- aucun autre coup pendant la prise ni juste après
	grace = 8,               -- pas de morsure au début d'une mission
	every = 15, perMission = 12,
	infectOnFail = true,     -- l'infection ne monte que si l'invite est ratée
	arc = 26,                -- px : arc du temps autour du joueur
	promptX = -34, promptY = 34, -- invite sous le joueur, unités de l'interface
	debugKey = 'insert',     -- mode Debug : poser un zombie dans le dos et le faire mordre
}

return config
