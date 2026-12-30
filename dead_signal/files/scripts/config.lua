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
-- Sonde de performance (scripts/perf_probe.lua) : true pour noter toutes les 10 s où passe le
-- temps d'une image, au journal et dans mod_settings.cfg (dead_signal.r*_perf*).
config.perf = { probe = false }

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
	exploderIntroWave = 6,     -- les plus dangereux : aucun avant la vague 6, un seul ensuite...
	exploderMinCount = 1,      -- ...et toujours en fin de vague (wave_director.composeWave)
	exploderShare = 0.03,      -- 3 % du budget de la vague...
	exploderCountCap = 2,      -- ...deux au plus (à partir de la vague 12 environ)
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
		dropChance = 0.45,      -- deux balles et un coup au sol par marcheur : plus de drops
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
		dropChance = 0.30,      -- idem : trois balles par sprinter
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

-- --- Lancers du « cracheur » : bras arraché ou polypores (scripts/spitter.lua) ---
config.spitter = {
	minRange = 60,          -- px : plus près, il griffe
	maxRange = 320,         -- px : portée de déclenchement, avec vue dégagée
	windup = 0.85,          -- s de préparation visible de la grappe, zombie arrêté
	aimLock = 0.2,          -- s avant le tir : la visée ne suit plus le joueur
	armWindup = 1.6,        -- s : le bras, geste entier (il le saisit, l'arrache, le brandit, le jette)
	armTear = 0.5,          -- s après le début : il l'arrache
	armRaise = 0.95,        -- s après le début : il le brandit derrière lui
	armLock = 0.35,         -- s avant le tir : visée figée
	cooldown = 2.6,         -- s entre deux tirs d'un même zombie
	cooldownSpread = 0.7,   -- s : décalage propre à chaque zombie
	firstDelay = 0.5,       -- s avant le premier tir
	minGap = 0.25,          -- s entre deux tirs, tous zombies confondus
	speed = 260,            -- px/s : esquivable
	armSpeed = 210,         -- px/s : le bras, plus lent, qu'on voit tournoyer
	maxFlight = 420,        -- px parcourus avant de retomber
	hitRadius = 16,         -- px : impact, et tapis fongique de la grappe
	maxProjectiles = 12,
	damagePercent = 0.17,   -- part de la santé max du joueur par lancer (une fois au plus)
	carpetTime = 2.5,       -- s de tapis toxique laissé par une grappe manquée ; 0 : aucun
	stumpTime = 3.2,        -- s manchot après avoir jeté son bras
	regrowTime = 1.8,       -- s pour que les champignons le refassent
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
}

-- --- Explosif : mèche et explosion (scripts/exploder.lua) --------------------
-- À triggerRange, il s'arrête et explose après fuseTime ; touché par une balle, de
-- n'importe où, après shotFuse. Sauf désamorçage sans arme à feu (mêlée, katana, égorgement...).
-- C'est l'infecté le plus dangereux : peu nombreux, et vers la fin des niveaux (config.global.lateExploders,
-- exploderIntroWave et exploderCountCap des vagues, exploders de la horde des égouts).
config.exploder = {
	triggerRange = 70,        -- px : distance d'allumage, avec vue dégagée
	fuseTime = 3.6,           -- s : le temps de le frapper, ou de sortir du rayon ; le corps, le
	                          -- sac et le son (tools/generate_exploder_audio.py) s'y étalent
	shotFuse = 2.0,           -- s : touché par une balle, il se prépare puis explose (son : ds_exploder_shot)
	radius = 130,             -- px ; murs et meubles hauts protègent
	fullRadius = 35,          -- px : dégâts maximaux en deçà (contact)
	playerPercent = 0.765,    -- part de la santé max du joueur au contact...
	playerEdgePercent = 0.136,-- ...et au bord du rayon
	playerCap = 0.80,         -- plafond d'une explosion, difficulté comprise
	burstCap = 0.80,          -- plafond de plusieurs explosions en burstWindow :
	burstWindow = 1.0,        -- s ; les parts sont doublées (zombieDamageFactor), pas les plafonds :
	                          -- à pleine santé, une explosion ne tue jamais à elle seule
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

-- Vague bloquée par des infectés qui n'avancent plus (scripts/stall_guard.lua) ; false le coupe.
config.stallGuard = true

-- --- Portes qui résistent et barricades (scripts/barricade.lua) -------------
-- Trois coups au plus ouvrent une porte (maxBlows), un seul pour un tank : environ 4 s contre un
-- classique seul. Les planches encaissent en plus. Aucune porte n'est incassable, et aucune ne
-- demande de carte au joueur (scripts/open_doors.lua), sauf dans ANTIDOTE et SOURDINE.
config.barricade = {
	enabled = true,
	doorPoints = 120,      -- résistance d'une porte intacte...
	maxBlows = 3,          -- coups au plus pour ouvrir une porte, quelle qu'elle soit (planches en plus)
	blows = { tank = 1 },  -- un gros l'ouvre du premier coup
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
	breakVolume = 0.5,     -- volume du bruit d'une porte ou d'une planche qui casse (1 = plein)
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
		-- ammo : chargeur ; 150 balles abattent une dizaine de classiques (105 PV), en 33 s de tir
		mg = { hp = 60, range = 260, arc = 70, damage = 7, interval = 0.22, ammo = 150 },
		blast = { hp = 70, range = 230, arc = 90, damage = 45, interval = 2.5, radius = 60, ammo = 12 },
		scan = { hp = 40, range = 420, arc = 120, damage = 0, interval = 0.5 },
	},
	levelHp = 20,       -- par niveau au-dessus du premier
	levelDamage = 0.35, -- +35 % par niveau
	levelRange = 30,
	levelArc = 10,
	levelAmmo = 0.25,   -- +25 % de chargeur par niveau
	markedRange = 1.2,  -- portée contre un infecté repéré
	reach = 40,         -- distance pour réorienter ou améliorer
	benchReach = 56,
	placeDistance = 30,
	minSpacing = 36,
	benchDistance = 160, benchMin = 96, benchMax = 320, -- établi, depuis le départ
	wreckTime = 8,      -- s
	repairPrice = 4,    -- remettre une tourelle à neuf
	reloadPrice = 3,    -- un chargeur entier ; à moitié vide, la moitié (arrondie au-dessus)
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
		spitterCountCap = 12, exploderCountCap = 4, tankCountBase = 2, tankCountCap = 10,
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
	reloadPrice = 6,     -- un chargeur entier ; les dix infectés qu'il abat en rapportent dix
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
	intermissionPistolDrop = 36,   -- ravitaillement par intermission (horde x3)
	intermissionShotgunDrop = 8,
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
	-- (exploder à 0 : les explosifs sont placés à part, en fin de niveau)
	weights = { normal = 7, sprinter = 3, tank = 1, spitter = 1, exploder = 0, screamer = 0.5 },
	-- Explosifs d'une carte : un pour `per` ennemis convertis, `max` au plus, aucun sous `least`
	-- ennemis ; parmi les plus éloignés du départ (au-delà de `from` de la distance du plus
	-- lointain), espacés de `spacing` px.
	lateExploders = { per = 25, least = 8, max = 2, from = 0.65, spacing = 400 },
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
	-- Modificateur Katana (mode zombie) : l'arme du mod « Katana » (Workshop 3489887638), en plus des deux
	-- autres. Sans ce mod, le throwing_knife (« stab » + lancer), seule lame du jeu.
	katanaWeaponID = 'katana',
	bladeWeaponID = 'throwing_knife',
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
		exploder = 4.0, screamer = 4.5, elder = 3.5 },
	voiceJitter = 0.4,          -- intervalle tiré à +/- 40 %, jamais en choeur
	voiceGap = 0.3,             -- s minimum entre deux grognements, tous zombies
	calmVoiceFactor = 2,        -- un zombie calme grogne deux fois moins souvent
	calmVoiceVolume = 0.65,     -- et moins fort
	moveSoundIntervals = { sprinter = 1.8, tank = 2.2 },
	-- ANTIDOTE : grillons, eau, ventilation, groupes électrogènes, réfrigérateurs.
	ambience = 0.7,             -- 0 = coupés, 1 = volume prévu par le jeu
}

-- La musique du mode zombie (scripts/zombie_music.lua), en plus du réglage « musique » du jeu.
config.music = {
	night = { volume = 0.9, fadeIn = 6, fadeOut = 4 },   -- avec Vision nocturne : toujours là
	hunt = { volume = 0.45, fadeIn = 3, fadeOut = 6 },   -- sans elle : quand un infecté vous voit
	chase = {
		every = 0.25,    -- s entre deux regards
		hold = 4,        -- s de tension gardées après la dernière poursuite
		sight = 500,     -- px : un infecté des vagues vous voit de là, sans mur entre vous
		keep = 800,      -- px : la tension reste tant que l'un d'eux est plus près
		rays = 8,        -- lignes de vue par regard, au plus
	},
	deathFade = 2,       -- s : à la mort et à la fin de la mission
}

-- --- La horde des égouts, sur ANTIDOTE (scripts/sewer_horde.lua) -----------
-- Le double des 141 infectés que la carte pose dans les égouts. `alive` borne le
-- coût à l'image (le reste attend en réserve), `every` le débit des renforts.
config.sewerHorde = {
	enabled = true,
	waves = { -- tanks, exploders : nombre par vague ; sprinters : part du reste
		{ size = 27, alive = 18, every = 0.35, sprinters = 0.2 },
		{ size = 40, alive = 24, every = 0.28, sprinters = 0.3 },
		{ size = 53, alive = 30, every = 0.22, sprinters = 0.4, tanks = 1 },
		-- breath : une accalmie au milieu de la vague.
		{ size = 70, alive = 36, every = 0.18, sprinters = 0.45, exploders = 1, tanks = 2, breath = true },
		-- Le sommet : `surge` = débit jusqu'à ce que la galerie soit pleine, une fois.
		{ size = 92, alive = 40, every = 0.14, surge = 0.06, sprinters = 0.55, exploders = 2, tanks = 3, breath = true },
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
	maxBloodSplats = 36,          -- plafond strict des splats créés par le mod
	bloodInterval = 2.4,          -- une goutte seulement si le zombie a bougé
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

-- --- Horde : endormis, chasse et ralentissement ------------------------------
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
	-- bruit du P320 vanilla (noiseRadius = 2500, weapons/p320.lua), bruits des autres
	-- zombies compris (controller:hearsNoise). Un zombie déjà éveillé court vers le
	-- joueur : aucun bruit ne le détourne (setupDormantHearing).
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
	-- En route vers un bruit, ou à peine calmé : il attaque le joueur qu'il a devant lui, même
	-- dans le noir (controller:noticesPlayer), au lieu de finir son trajet.
	alerted = {
		range = 420,             -- px : devant lui, sans mur entre eux
		fov = 200,               -- degrés
		near = 130,              -- px : de tous côtés ; seule portée dans SOURDINE
		every = 0.15,            -- s entre deux regards du même infecté
		wary = 8,                -- s : méfiant après avoir perdu la piste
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
-- --- La façon de chasser de chaque espèce (scripts/species.lua), mode zombie --------
-- Toutes vont droit sur le joueur : seul leur pas change. step / burst : multiplicateurs
-- du pas ; distances en px, durées en s. Ni dégâts ni vies ici.
config.species = {
	enabled = true,
	sourdine = false,        -- SOURDINE garde ses propres poursuites
	contact = 90,            -- px : si près, il fonce
	hitRush = 3,             -- s : touché, il fonce
	sightEvery = 0.3,
	normal = { step = 0.85 },
	soldier = { step = 0.9, searches = 2, searchRadius = 130 },
	tank = { step = 0.9, stubborn = 3, searches = 3 },
	exploder = { step = 0.6, burst = 1.15, dash = 240 },     -- au pas, puis il se jette
	crawler = { creep = 2.5, pounce = 1.2, burst = 2.2 },    -- se traîne par à-coups
}

-- --- Les vieux infectés (scripts/elders.lua), mode zombie ---------------------------
-- Très colonisés, presque aveugles, ils chassent au bruit. Couper partout :
-- enabled = false. Le joueur a aussi son option au menu. Distances en px, durées en s.
config.elders = {
	enabled = true,
	share = 12,              -- un infecté ordinaire sur 12...
	max = 3,                 -- ...et jamais plus de 3 en vie
	minWave = 2,             -- pas dans la première vague
	minDistance = 350,       -- un arrivant plus proche reste ce qu'il est
	calmStep = 0.6,          -- pas à tâtons
	goStep = 1.2,            -- pas vers un bruit
	walkSpeed = 12,          -- px/s : en deçà, le joueur est immobile (marche 30, course 90)
	runSpeed = 60,
	hearRun = 380, lungeRun = 120,   -- course : entendue de..., il se jette à moins de...
	hearWalk = 100, lungeWalk = 55,  -- marche debout ; accroupi : rien
	muffle = 0.5,            -- à travers un mur, part de la portée qui reste
	touch = 22,              -- contact : même immobile
	hearEvery = 0.2,
	lose = 1.5,              -- s de silence : il a perdu le joueur
	gun = 900, suppressed = 260, loud = 480, object = 320, -- tirs, portes et coups, objets
	hurtReach = 250,         -- blessé, il cherche du côté du joueur s'il est à moins de...
	walkFor = 2.2, halt = 1.1,       -- en route vers un bruit : marche, puis écoute
	listen = { 1.6, 3.2 }, grope = { 1.2, 2.6 }, gropeRange = 70,
	sweep = 70,              -- degrés de part et d'autre quand il écoute
}

-- --- La traque (scripts/hunt.lua) -----------------------------------------------
-- Des infectés de la carte viennent vers le joueur sans l'avoir vu. Couper partout :
-- enabled = false. Par mission : missions[identifiant] = true ou false (prime sur les
-- trois valeurs générales). Le joueur a aussi son option au menu.
config.hunt = {
	enabled = true,
	campaign = true,         -- missions de campagne non listées (iv1_*, iv2_*)
	antidote = true,         -- ANTIDOTE
	sourdine = false,        -- SOURDINE : infiltration, personne ne vient
	missions = {
		iv2_map0 = true, iv2_map3 = true, iv2_map6 = true, iv2_map7 = true,
		iv2_map8_1 = true, iv2_map8_2 = true, iv2_map8_side_1 = true,
		iv2_map9_intro = false, iv2_map9 = true, iv2_map9_side_1 = true, iv2_map9_side_2 = true,
		iv2_map10 = true, iv2_map10_side_1 = true, iv2_map11 = true, iv2_map11_side = true,
		iv2_map12 = true, iv2_map12_side = true, iv2_map13 = true, iv2_map13_side = true,
		iv2_map14 = true, iv2_map15 = true, iv2_map16 = true, iv2_map16_side = true,
		iv2_map17 = true, iv2_map17_side = true,
		iv2_map18_1 = true, iv2_map18_2 = true, iv2_map18_3 = true, iv2_map18_4 = true,
		iv2_prologue_1 = true, iv2_prologue_2 = true, iv2_prologue_3 = true,
		iv2_prologue_3_2 = true, iv2_prologue_3_3 = true, iv2_prologue_4 = true,
		iv2_merc_intro = false, iv2_merc_map1 = true, iv2_merc_map2 = true, iv2_merc_outro = false,
	},
	grace = 45,              -- s : début de mission, personne ne bouge
	afterScene = 10,         -- s après une cinématique
	range = 1000,            -- px : seuls les proches partent
	leave = 1.4,             -- au-delà de range * leave, ils renoncent
	maxActive = 5,           -- en route ou en chasse, au plus
	groupMin = 2, groupMax = 3,
	groupRadius = 280,       -- px : un groupe part du même coin
	groupPause = 18,         -- s entre deux départs
	interval = 0.5,
	refresh = 6,             -- s : la position devinée est revue
	fuzz = 160,              -- px : imprécision
	giveUp = 12,             -- s sans avancer : il renonce...
	cooldown = 40,           -- ...et ne repart pas avant (aussi après une chasse)
	-- L'approche de chaque espèce, sans pause. step : pas ; stubborn : ne renonce jamais.
	species = {
		normal = {},
		soldier = { fuzz = 90 },
		sprinter = { step = 1.3 },
		tank = { stubborn = true, fuzz = 40 },
		exploder = { step = 0.75, fuzz = 60 },
	},
}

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
	-- Mode Zombie : ni compteurs ni jauges, les messages en bas et discrets.
	zombie = {
		counters = false,  -- true : infectés, tanks, compteur des égouts
		gauges = false,    -- true : contamination, batterie des lunettes, alerte munitions
		messageY = 0.90,   -- hauteur des messages (part de l'écran)
		hiddenTips = { 'firemodes', 'nvgs' }, -- aides du jeu retirées (tip_controller)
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
	alphaMax = 0.22,   -- nappe la plus dense (0..0.8) : au-delà, les infectés s'y noient
	alphaFloor = 0.02, -- voile entre les nappes
}

-- --- Lumières d'ambiance par zone (scripts/zone_mood.lua) -------------------
-- Mode zombie seulement. Froide dehors, rouge là où les infectés s'entassent et autour d'un
-- boss, faisceaux à spores. Ne fait qu'éclaircir. Couleurs sur 255 : plus haut = plus fort.
config.zoneMood = {
	enabled = true,
	strength = 1,            -- dosage des trois à la fois (0 à 2)
	cold = { enabled = true, color = { 7, 17, 32 } },
	red = {
		enabled = false,       -- la grande lueur rouge ne se comprenait pas
		color = { 84, 10, 6 },
		radius = 180,          -- px de la lueur (boss : un quart de plus)
		cluster = 4,           -- infectés proches à partir desquels l'endroit rougit
		within = 130,          -- px : « proches »
		max = 3,               -- lueurs d'attroupement à la fois
		linger = 8,            -- s gardée après leur départ ou leur mort
		fade = 2.5,            -- s pour s'allumer et s'éteindre
	},
	beams = {
		enabled = false,       -- les bandes en travers de l'écran non plus
		color = { 180, 208, 240 },
		alpha = 0.2,           -- opacité au cœur (0 à 1)
		cell = 250,            -- px : au plus un faisceau par carré de cette taille
		outdoor = 0.42,        -- part des carrés éclairés, dehors
		indoor = 0.12,         -- et dedans (puits de lumière, plus étroits)
		angle = 0.55,          -- radians : inclinaison
		spores = 24,           -- par faisceau
		sporeAlpha = 1,
	},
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
	disabled = {},         -- ex. { ecorche = true } : espèce jamais tirée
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
		couveuse = { scrap = 30, med = 1, molotov = 2, kit = 'scan', rare = 0.1 },
		blinde = { scrap = 50, ammo = 50, kit = 'mg', rare = 0.15 },
		ecorche = { scrap = 30, med = 0.5, frag = 2, rare = 0.35 },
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

-- --- Percée (scripts/escape.lua, scripts/breakthrough.lua) -------------------
-- Aller de A à B par une route peuplée avant que la horde arrive par derrière. Avec le
-- mutator Percée (identifiant « escape ») seulement.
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
	-- Ce qui peuple la route (scripts/breakthrough.lua). enabled = false : route vide.
	route = {
		enabled = true,
		min = 3, max = 4,        -- poches ; moins si le trajet est trop court
		startClear = 450,        -- px de trajet sans poche après le départ
		endClear = 300,          -- et avant la sortie
		spacing = 300,           -- px de trajet au moins par poche
		jitter = 0.2,            -- décalage au hasard, en part de l'écart entre poches
		-- Composition, dans l'ordre du trajet : éveillés, endormis, faux morts.
		-- 21 au plus, sous le plafond de 30 vivants.
		pockets = {
			{ sleep = { 'normal', 'normal', 'normal' }, feign = 1 },
			{ awake = { 'normal' }, sleep = { 'normal', 'normal', 'spitter' }, feign = 1 },
			{ awake = { 'normal' }, sleep = { 'normal', 'normal', 'tank' }, feign = 2 },
			{ awake = { 'sprinter', 'normal' }, sleep = { 'normal', 'normal', 'normal' }, feign = 1 },
		},
		radius = 160,            -- px : étendue d'une poche
		lane = 40,               -- px : ils laissent ce passage sur le trajet, si la place existe
		gap = 40,                -- px entre deux
		spawnAhead = 900,        -- px de trajet : la poche est posée à cette distance
		minPlayer = 420,         -- px du joueur au moins
		tries = 6,               -- lieux testés hors de vue par image
		retry = 0.5,             -- s après un essai manqué
		corridor = 400,          -- px : plus loin du trajet, la progression attend
		behind = 150,            -- px de trajet : la horde arrive au moins aussi loin en arrière
		hotRadius = 400,         -- px : le courant qu'on rétablit réveille jusque-là
		-- Deux caches sur de petits détours : part du trajet et palier (config.scavenge).
		caches = { { at = 0.35, tier = 1 }, { at = 0.7, tier = 2 } },
		detourMin = 130, detourMax = 320, -- px à l'écart du trajet
	},
	-- Étape avant l'ouverture de la sortie (scripts/escape_steps.lua). max = 0 : aucune.
	-- Une au plus : le courant à rétablir sur la route, à mi-parcours.
	steps = {
		min = 0, max = 1,
		midway = 0.5,                          -- part du trajet ; false : étapes à l'écart
		kinds = { 'power' },                   -- 'key' reste disponible
		power = { time = 6, radius = 64,       -- s à passer sur place, px autour du lieu
			noise = 700, noiseEvery = 1.5 },   -- portée du bruit (px), toutes les 1,5 s
		key = { time = 0, radius = 40 },       -- ramassée en arrivant dessus
		-- Réglages des étapes à l'écart (midway = false).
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
		threatMax = 1.5,     -- les zombies ajoutent au plus 150 % du temps de course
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

-- Marqueur de l'ennemi visé en mode Zombie (scripts/target_marker.lua). Les trois propositions
-- sont dessinées dans diagnostics/viseur/.
config.targetMarker = {
	enabled = false,     -- false : l'affichage d'origine du jeu (contour), sans marqueur
	style = 'cercle',    -- 'cercle' (anneau rouge en arcs), 'coins' (coins blancs, croix rouge) ou 'chevrons'
	halfSize = 16,       -- demi-côté autour d'un zombie normal, px du monde (un tank : plus grand)
	thickness = 1.5,     -- épaisseur des traits, px du monde
	shadow = true,       -- ombre sous les traits, pour les sols clairs
	hideOutline = true,  -- retire le contour orangé du jeu sur le zombie visé
}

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
	slow = 0.88,             -- vitesse gardée ; se multiplie avec le ralentissement de la horde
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
-- Résistance et zombies à terre (scripts/downed.lua). Mode zombie.
-- ---------------------------------------------------------------------------
-- Champignons des infectés (scripts/fungus_kit.lua pour les formes et les couleurs).
config.fungus = {
	zombies = true, -- corps colonisés : trois allures par classe, une par individu
	decor = true,   -- colonies au pied et sur la tranche des murs (scripts/fungus.lua)
	breathe = true, -- elles respirent à peine (scripts/fungus_breath.lua) ; aussi dans les Options
	density = 1.0,  -- 0 : presque rien ; 0.5 : discret ; 2 : envahi
	colonies = true, -- grandes colonies sur les pans de mur et les angles (scripts/fungus_walls.lua)
	bodies = true,  -- morts pris dans la colonie, accrochés au mur (décor seul)
	bodyDensity = 1.0, -- leur nombre : 0.5 moitié moins serrés, 2 deux fois plus
	maxColonies = 1400, maxNooks = 350, maxBodies = 200, -- au plus, par carte
	max = 12000,    -- petites pousses au plus par couche (sol, murs)
}

-- La lueur dans le noir (scripts/fungus_glow.lua) : rares touffes luisantes aux passages et le
-- long de la route, repères quand les lunettes sont éteintes. Aussi dans les Options.
config.fungusGlow = {
	enabled = true,
	spacing = 300,   -- px au moins entre deux touffes (plus hors de la route)
	max = 120,       -- par carte, au plus
	strength = 0.75, -- part du noir levée sur une touffe en vue : 0 aucune, 1 toute
}

-- De rares morts au mur encore vivants (scripts/wall_wake.lua). Aussi dans les Options.
config.wallWake = {
	enabled = true,
	chance = 0.05,     -- part des morts au mur (1 sur 20), tirage fixe par carte
	max = 6,           -- au plus, par carte
	range = 112,       -- px : le joueur, qui doit voir le mort, le réveille
	closest = 40,      -- px : pas sous ses pieds
	-- La sortie, dans l'ordre (un tir, un coup ou le joueur à moins de `snap` l'abrège) :
	warning = 1.6,     -- s de frémissement et de craquements (1,2 au moins)
	cracks = 0.9,      -- s : des fissures courent autour de lui
	detach = 1.2,      -- s : la matière cède en trois morceaux, il s'affaisse
	fall = 0.35,       -- s : la chute en avant
	prone = 0.7,       -- s face contre terre
	rise = 1.2,        -- s pour se relever, en trois temps
	stagger = 0.7,     -- s hébété une fois debout
	snap = 30,         -- px : le joueur aussi près, il se dresse d'un coup
	reach = 30,        -- px du mur : où son corps s'affale (moins si le sol manque)
	cooldown = 12,     -- s au moins entre deux réveils
	campaign = false,  -- true : aussi pendant les chapitres de SOURDINE
}

-- L'air autour des colonies (scripts/fungus_field.lua) : les champignons sont la source de
-- l'air toxique. Près des grosses colonies le filtre s'use plus vite, le souffle s'alourdit et
-- des spores se collent au verre. Coupé par enabled = false ou le réglage « spores ».
config.fungusAir = {
	enabled = true,
	from = 0.4,        -- somme des colonies sous laquelle l'air reste sain (une seule : presque rien)
	full = 1.2,        -- somme au-delà de laquelle il est saturé
	wear = 3.5,        -- usure du filtre au cœur d'un foyer : × ça (entre les deux, au prorata)
	breath = 0.7,      -- effort de respiration forcé au cœur (0 à 1)
	rise = 1.5, fall = 2.5, -- s pour que le souffle et l'usure suivent l'entrée, puis la sortie
	stick = 7,         -- s au cœur pour couvrir le verre de grains
	shed = 9,          -- s à l'air sain pour qu'ils tombent tous
	grains = 1,        -- quantité de grains dessinés : 0 aucun, 1 normal
}

-- Le mycélium qui écoute (scripts/mycelium.lua). Mode zombie ; aussi dans les Options.
config.mycelium = {
	enabled = true,
	max = 60,            -- tapis par carte, au plus
	spacing = 260,       -- px entre deux tapis
	radii = { 46, 38, 32 }, -- px : le plus grand qui laisse un passage sec autour
	minCells = 14,       -- cases de sol au moins
	spawnGap = 320,      -- px gardés autour du départ
	walkSpeed = 14,      -- px/s : en deçà, on passe (accroupi : toujours)
	runSpeed = 60,       -- marche 30, course 90
	grace = 0.6,         -- s de marche sur le tapis avant l'alerte (le premier pas avertit)
	runWeight = 3,       -- en courant, ce délai est divisé par ça
	forget = 1,          -- délai regagné par seconde hors du tapis ou accroupi
	cooldown = 2.5,      -- s entre deux alertes
	hearWalk = 130,      -- px : voisins alertés en marchant
	hearRun = 220,       -- px : en courant
	muffle = 0.5,        -- part de la portée à travers un mur
	maxWoken = 3,        -- alertés au plus par alerte
	stirWalk = 0.6,      -- agitation d'un dormeur : il grogne
	stirRun = 1,         -- il se lève
	pulseSpeed = 380,    -- px/s : le frémissement le long du filament
}

-- Le feu contre la colonie (scripts/colony_fire.lua) : Molotov et grenades brûlent nids,
-- colonies et tapis. Coupé par enabled = false ou le réglage « feu ».
config.colonyFire = {
	enabled = true,
	reach = 14,        -- px entre une flamme et le bord de ce qu'elle allume
	burn = 2.6,        -- s de flammes sur une grande colonie
	pieceBurn = 1.4,   -- s sur une petite pousse
	blastRadius = 80,  -- px : portée d'une grenade sur la matière
	maxBurning = 12,   -- grandes colonies en feu à la fois
	maxPieces = 60,    -- petites pousses animées à la fois
	maxAsh = 400, maxSpots = 160, -- plaques de cendres, foyers sauvegardés
	noiseRange = 450,  -- px : le brasier s'entend (0 : muet)
	noiseEvery = 2.0,  -- s
}

config.corpseRot = {
	enabled = true,
	stages = { 45, 90, 150, 220 }, -- s de jeu au sol pour chaque stade (plus ou moins 20 % par corps)
	max = 60,            -- morts colonisés suivis au plus, par carte
	step = 10,           -- px du corps : on marche dessus
	filter = 0.02,       -- part du filtre encrassée par un nuage (jamais de dégâts)
	maxClouds = 3,
	cloudTime = 1.6,     -- s
	every = 0.5,         -- s entre deux relevés des morts
	clearOfLiving = 40,  -- px : s'efface près d'un corps allongé vivant
}

-- Nids fongiques à spores (scripts/fungal_nests.lua). Mode zombie ; enabled = false les retire.
config.nests = {
	enabled = true,
	max = 5,                 -- par carte, au plus
	cellsPer = 1400,         -- un nid pour ce nombre de tuiles accessibles
	radius = 48,             -- px : portée des spores
	hp = 6,                  -- une balle 1, un carreau 2 ; feu et explosion aussi
	meleeDamage = 2,         -- par coup au corps à corps
	fireDamage = 4,          -- par seconde dans les flammes
	foulPerSecond = 0.035,   -- part du filtre encrassée par seconde dans le nuage (~29 s à vide)
	healthPerSecond = 0.01,  -- sans masque qui protège : part de santé par seconde (ne tue pas)
	message = true,          -- une phrase en bas, une seule fois par carte
}

config.downed = {
	enabled = true,
	-- Ceux qui encaissent : la première balle coupe l'attaque, la suivante les effondre.
	-- Tank, spéciaux, boss et rampants meurent comme avant.
	categories = { normal = true, sprinter = true },
	hits = 2,                -- balles (ou coups) pour l'effondrer
	heavy = 2,               -- une balle d'au moins ce multiple de sa santé max l'effondre seule
	stagger = 0.45,          -- s sonné par la première balle
	knockback = 8,           -- px de recul (x staggerMult : le poids)
	grace = 0.15,            -- s : les plombs de la même décharge ne l'achèvent pas
	finishHits = 1,          -- balles à terre pour l'achever (explosion, feu et lame : une seule)
	meleeHits = 2,           -- coups de crosse à terre pour le tuer ; chacun le blesse
	meleeHold = 1.6,         -- s : un coup de crosse le garde au sol au moins ce temps
	timerRing = false,       -- cadran au sol : le temps qu'il reste pour l'achever
	delayMin = 5,            -- s au sol avant de se relever
	delayMax = 8,
	warning = 1.5,           -- s de tremblements et de râle avant de se relever
	getUp = 0.7,             -- s pour se remettre debout (encore achevable)
	riseHealth = 0.5,        -- part de la santé maximale au réveil
	wakeSound = 'ds_external_rattle_normal',
	-- Faux morts (scripts/fake_dead.lua) :
	wakeMin = 70,            -- px du joueur : il se relève entre ces deux distances
	wakeMax = 120,
	noiseRange = 260,        -- px : un tir plus proche le réveille
	feignHits = 2,           -- la première balle le réveille, la seconde l'achève
	fallSplats = 2,          -- éclaboussures quand il s'effondre
	-- Achever au pied un zombie à terre (scripts/stomp.lua), sans munition : l'interaction
	-- « Achever » du jeu, sa touche et son cadre. La touche de mêlée donne un coup de crosse.
	stomp = {
		enabled = true,
		rises = false,       -- vrai : « Morts qui se relèvent » peut aussi relever un zombie écrasé
		splats = 2,          -- éclaboussures à l'impact
		sound = 'ds_impact_normal', volume = 0.6,
		shake = 3, shakeTime = 0.12,          -- px, s : petite secousse
	},
}

--- Couronne de champignons des corps à terre (scripts/downed_fungus.lua) : elle dit qu'ils
--- vivent encore. enabled = false la retire.
config.downedFungus = {
	enabled = true,
	max = 40,      -- corps couronnés au plus ; les morts les plus anciens cèdent la place
	wilt = 1.0,    -- s pour s'affaisser et brunir quand on l'achève
	quiver = 11,   -- frémissements par seconde avant qu'il se relève (pas en mouvement réduit)
}

config.slumber = { -- infectés endormis dans le décor, pris dans le mycélium (scripts/slumber.lua)
	enabled = true,
	total = 6,          -- par carte, au réglage « normal »
	spacing = 320,      -- px entre deux dormeurs
	spawnMin = 420,     -- px : il apparaît au moins à cette distance, hors de vue
	delay = 2,          -- s après le début
	every = 0.2,        -- s entre deux passes de recherche et d'apparition
	scanPerFrame = 12,  -- places examinées par passe
	reach = 48,         -- px : mur cherché autour d'une case
	wall = 16,          -- px du centre du corps au mur
	passage = 88,       -- px libres depuis le mur : on passe devant
	doorGap = 56,       -- px gardés autour d'une porte
	nestGap = 120,      -- px gardés autour d'un amas fongique
	seatOffset = 6,     -- px devant le centre du siège
	seatExit = 26,      -- px : là où il se met debout
	adopt = 24,         -- px : partie rechargée, le même dormeur
	contact = 34,       -- px : on le heurte
	run = 110,          -- px/s : au-delà, le pas s'entend
	runRange = 150,     -- px
	runRate = 0.9,      -- agitation par seconde de course à portée
	shotRange = 420,    -- px : un tir le réveille (silencieux : son propre rayon)
	lampRange = 190,    -- px : lampe torche braquée
	lampCone = 24,      -- degrés de part et d'autre du regard
	lampRate = 0.8,
	calm = 0.35,        -- agitation perdue par seconde de calme
	alert = 0.45,       -- il grogne : avertissement
	stir = 0.8,         -- s de frémissements avant de se lever
	between = 1.5,      -- s entre deux réveils
	grace = 1.2,        -- s debout avant de pouvoir frapper
	breath = 3.2,       -- s par respiration
	swell = 0.035,      -- ampleur de la respiration
	twitchEvery = 6.5,  -- s entre deux tressaillements
	sound = 'ds_external_rattle_normal',
}

-- ---------------------------------------------------------------------------
-- Faux morts posés au sol à l'exécution (scripts/fake_dead.lua). Mode zombie.
-- ---------------------------------------------------------------------------
config.fakeDead = {
	enabled = true,
	count = 3,               -- couchés en même temps, hors de vue et à plus de horde.sleeperMinDistance
	total = 10,              -- par partie
	delay = 3,               -- s après le début
	every = 25,              -- s avant d'en reposer un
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

-- Le katana en seconde arme, modificateur Katana en mode zombie (scripts/katana.lua).
config.katana = {
	combo = 4,           -- coups d'affilée avant d'être essoufflé
	rest = 4,            -- s sans frapper : le souffle revient en entier
	gap = 0.8,           -- s entre deux coups
	windedGap = 2,       -- s entre deux coups, essoufflé
	windedPace = 0.55,   -- vitesse du geste, essoufflé
	early = 0.35,        -- s : un coup demandé juste avant l'heure part à l'heure
	damage = 80,         -- lame neuve (les dégâts du mod « Katana »)
	worn = 45,           -- lame usée
	hits = 40,           -- coups portés pour l'user
	hard = 2,            -- usure d'un coup sur un tank, le Blindé, une porte ou un mur
	edge = 0.1,          -- part des démembrements qui reste à une lame usée
	stuck = 0.15,        -- chance de rester coincée dans un tank ou le Blindé
	stuckTime = 1,       -- s pour la dégager
	stuckWalk = 0.3,     -- part de la vitesse pendant ce temps
	renewWaves = 5,      -- lame neuve toutes les 5 vagues, et à chaque mission
	dull = { pitch = 0.25, treble = 0.75 }, -- le son d'une lame usée : plus grave, sans aigus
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
	lungeStop = 30,       -- px : le bond s'arrête devant le joueur, les corps ne se recouvrent pas
	lungeFrom = 58,       -- px : de plus près, il frappe sur place
	lungeRange = 105,     -- px : …et se jette jusqu'à cette distance
	lungeMax = 80,        -- px parcourus au plus
	minTravel = 24,       -- px : un bond plus court n'a pas lieu
	chase = 40,           -- px de portée en plus pour rattraper un joueur qui recule pendant la charge
	lock = 0.2,           -- s avant la détente où la visée se fige
	leap = 0.32,          -- s : la traversée du bond, assez lente pour être vue (sinon il « se téléporte »)
	-- L'attaque se lit sur le corps, sans rien de dessiné au sol.
	swipe = 0.24,         -- s : la détente puis le retour
	charge = 7,           -- px : recul du corps pendant la charge d\'une prise
	recoil = 4,           -- px : recul du torse pendant l'élan
	thrust = 6,           -- px : avancée à la détente
	marks = false,        -- vrai : arc et couloir au sol, comme avant
}

-- La cadence du combat (scripts/pace.lua). Mode zombie.
config.pace = {
	enabled = true,
	hitRest = 4,          -- s sans aucune attaque après un coup reçu
	minHit = 5,           -- PV perdus d'un coup pour compter comme un coup reçu
	breath = 1.5,         -- s de répit après un assaillant repoussé
	turnGap = 0.5,        -- s entre la fin d'une attaque et celle d'un autre zombie
	specialGap = 7,       -- s entre deux attaques spéciales (morsure, repousser, plongeon)
	gap = 22,             -- px de centre à centre gardés entre un zombie debout et le joueur
	slide = 0.2,          -- s : la glissade d'un zombie jeté en arrière
	glide = 220,          -- px/s : ramené à sa place (sorti d'un siège, d'une fenêtre), sans y sauter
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

-- L'air toxique et le masque à gaz, en mode zombie (scripts/gasmask.lua, gasmask_view.lua).
-- L'« intégrité » du masque va de 1 (neuf) à 0 (détruit). Parts de santé : sur la santé maximale.
config.gasmask = {
	enabled = true,
	start = true,            -- on commence avec un masque
	grace = 20,              -- s sans masque (ou masque détruit) avant d'étouffer
	chokeShare = 0.08,       -- part de santé perdue par seconde ensuite (environ 12 s)
	wearPerDamage = 0.8,     -- un coup qui ôte 25 % de santé ôte 0,2 d'intégrité
	minHit = 0.025,          -- perte de santé plus petite : ce n'est pas un coup (infection)
	hallucinateBelow = 0.75, -- silhouettes et voix, de plus en plus souvent
	trembleBelow = 0.5,      -- la vue et la visée tremblent
	drainBelow = 0.3,        -- la santé baisse…
	drainMin = 0.001,        -- … de cette part par seconde au seuil…
	drainMax = 0.008,        -- … à celle-ci quand le masque va céder
	hallucinations = true,
	visionEvery = 16, visionEveryMin = 3, -- s entre deux hallucinations, au seuil et sans masque
	tremble = true,          -- jamais avec « mouvements réduits »
	trembleForce = 3.5,      -- px
	-- Courir (sprint) avec un masque fêlé consume la réserve d'air.
	airRun = 0.12,           -- part perdue par seconde, × le dégât du masque (à 50 % : 17 s de course)
	airRecover = 0.06,       -- part regagnée par seconde sans courir
	airDrain = 0.02,         -- part de santé perdue par seconde à bout d'air
	crack = {                -- opacité des fêlures (elles suivent l'usure du masque)
		peak = 1,            -- à l'impact…
		rest = 0.95,         -- … puis au repos
		fade = 2.5,          -- s pour passer de l'une à l'autre
	},
	lift = 0.16,             -- noir relevé sous le masque, pour voir les infectés (0 : aucun)
	blood = {                -- sang sur le verre quand un ennemi meurt à portée
		enabled = true,
		range = 280,         -- px du joueur : plus il est près, plus il y en a
		hold = 4, fade = 9,  -- s : net, puis s'efface
	},
	aberration = 0.012,      -- décalage rouge/bleu maximal sur les bords ; 0 = aucun
	glass = 1,               -- plaques de verre décalées et brèches (0 : aucune déformation)
	visorOpacity = 1,        -- bords et coins sombres
	signs = {                -- morsure, infection et lunettes sur le verre (scripts/visor_signs.lua)
		enabled = true, strength = 1,
		shake = true,        -- secousse au choc (jamais en « mouvements réduits » ni « douces »)
	},
	grade = 0.18,            -- air vicié : couleurs éteintes et froides (0 : aucune)
	blur = 1,                -- flou des bords et des coins du verre (0 : aucun)
	hideHud = true,          -- tout le HUD du bas : santé, armure, lumière, bruit, armes, munitions
	pickupRadius = 36,       -- px : portée de l'invite pour prendre un masque…
	swapBelow = 0.95,        -- … dès que le verre porté est entamé
	max = 40,                -- masques posés au départ, au plus
	spacing = 650,           -- px entre deux masques près du matériel et des morts
	gap = 1000,              -- px : les vides sont comblés à cette maille
	startGap = 180,          -- px : aucun aux pieds du joueur
	anchorRadius = 80,       -- px : « à côté » du matériel ou d'un corps
	safety = {               -- un masque reste toujours à portée
		below = 0.5,         -- intégrité sous laquelle on vérifie (et une flèche le montre)
		radius = 900,        -- px : zone où il doit y en avoir un
		minDist = 150, maxDist = 500, -- px : où poser le masque de secours
		every = 30,          -- s entre deux secours tant qu'on porte encore un masque
	},
	-- Le filtre du masque : il s'encrasse, on le change avec l'invite d'interaction du jeu.
	-- Saturé, la réserve d'air ne se refait plus et fond ; à bout d'air, la santé baisse.
	filter = {
		enabled = true,
		life = 360,          -- s au calme avec un masque intact
		runFactor = 2,       -- usure en courant : × ça
		crackFactor = 1.6,   -- usure avec un masque près de céder : × ça (entre les deux, au prorata)
		low = 0.25,          -- sous cette part : voile sur le verre, souffle court, message
		choke = 45,          -- s pour vider l'air une fois saturé (deux fois moins en courant)
		drain = 0.012,       -- part de santé perdue par seconde à bout d'air (environ 80 s)
		swapBelow = 0.8,     -- on peut le changer sous cette part
		pickupRadius = 36,   -- px : portée de l'invite
		max = 60,            -- filtres posés au départ, au plus
		spacing = 500,       -- px entre deux filtres près du matériel et des morts
		gap = 800,           -- px : les vides sont comblés à cette maille
		startGap = 240,      -- px : aucun aux pieds du joueur
		maskGap = 48,        -- px : pas sur un masque
		safety = {           -- un filtre reste toujours à portée
			below = 0.4,     -- part sous laquelle on vérifie (et une flèche le montre)
			radius = 900, minDist = 120, maxDist = 450, every = 30,
		},
	},
}

-- Le son du masque (scripts/gasmask_audio.lua). Le réglage « effets » du jeu s'applique en plus.
config.gasmaskAudio = {
	enabled = true,
	breath = 1,               -- volume de la respiration : 0 = muette
	glass = 1,                -- volume du verre
	periodCalm = 4.4, periodWorst = 1.5,     -- s par inspiration + expiration
	volumeCalm = 0.16, volumeWorst = 0.75,   -- discrète au départ
	shortFrom = 0.3, wheezeFrom = 0.62,      -- effort (0 à 1) : souffle court, puis sifflant
	windUp = 4, windDown = 8,                -- s de sprint pour s'essouffler, puis pour récupérer
}

-- La morsure dans le dos (scripts/bite.lua). Distances en px, durées en s.
config.bite = {
	enabled = true,
	minDist = 28, maxDist = 90, -- zombie derrière le joueur…
	behind = 100,            -- … à plus de ces degrés du regard…
	dwell = 0.4,             -- … depuis tout ce temps
	warn = 0.95, leap = 0.25, -- la charge (invite déjà là), puis la détente
	late = 0.25,             -- s après le contact où l'appui le jette encore
	cancelMove = 60,         -- s'éloigner d'autant pendant la charge l'annule
	duration = 1.6,          -- pour appuyer presses fois sur le coup au corps à corps
	presses = 1,             -- un seul appui, comme pour repousser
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

-- L'armure du jeu contre les morsures et la contamination (scripts/armor_guard.lua). Part
-- arrêtée, armure neuve (new) puis près de céder (worn) ; entre les deux, selon son état.
config.armorGuard = {
	enabled = true,
	kinds = {
		kevlar = { new = 0.45, worn = 0.2 },       -- le tissu enveloppe : les dents glissent
		plate = { new = 0.25, worn = 0.1 },        -- rigide, devant et derrière : le reste est nu
		plate_kevlar = { new = 0.6, worn = 0.45 }, -- quand la plaque cède, le kevlar est neuf
		plate_kevlar_leftover = { new = 0.45, worn = 0.2 },
	},
	other = { new = 0.3, worn = 0.12 },            -- armure d'un autre mod
	max = 0.8,                                     -- aucune armure n'arrête tout
}

-- Repousser un assaut venu de face, et les plongeons de loin (scripts/shove.lua).
-- Touche : le coup au corps à corps (C d'origine) ; manette : X. Distances en px, durées en s.
config.shove = {
	enabled = true,
	cone = 60,               -- de face : à moins de ces degrés du regard
	chance = 0.35,           -- part des coups sur place, de face, qui ouvrent un QTE
	reach = 60,              -- px : pas de QTE pour un coup armé de plus loin
	time = 1.35,             -- s pour appuyer (la charge du zombie dure autant)
	recharge = 8,            -- s sans nouveau QTE après un QTE
	push = 40,               -- px : repoussé à cette distance du joueur
	fallback = 6,            -- s au sol si scripts/downed.lua est absent
	circle = 34, ring = 22,  -- px : cercle rouge et anneau du temps autour du joueur
	promptX = -34, promptY = -46, -- invite au-dessus du joueur, unités de l'interface
	dive = {
		share = 0.35,        -- part des marcheurs et sprinteurs qui savent plonger
		from = 70, range = 130, -- plonge de cette distance à celle-là
		windup = 1.05,       -- s : la charge (cri, visée figée), invite affichée
		leap = 0.3,          -- s : la détente
		down = 0.6,          -- s au sol après avoir touché
		missDown = 1.6,      -- s à terre et vulnérable après un plongeon raté
		chance = 0.5,        -- à chaque examen d'un plongeur à portée
		tick = 0.8,          -- s entre deux examens
		gap = 9,             -- s entre deux plongeons de la horde
		recharge = 16,       -- s avant que le même replonge
		grace = 12,          -- pas de plongeon au début d'une mission
	},
}

-- --- Grenades éclair et de gaz contre les infectés (scripts/grenades.lua) -------------
config.grenades = {
	enabled = true,
	flash = {
		-- s d'étourdissement (4 dans le jeu). Un ancien vit à l'oreille : le fracas le sonne plus.
		time = { normal = 4, sprinter = 4, tank = 2.8, elder = 5, boss = 1.5 },
		rest = 0.6,      -- s avant de pouvoir frapper, une fois remis
		downed = 3,      -- s de plus au sol pour un infecté déjà à terre
		bossRest = 1.5,  -- s sans attaque spéciale du boss après son étourdissement
	},
	gas = {
		dose = { normal = 1, tank = 2.2 },            -- quantité de gaz avant de tomber à genoux
		slow = { normal = 0.45, tank = 0.3, boss = 0.35 }, -- part de vitesse perdue dans le nuage
		linger = 0.8,    -- s : encore gêné après la dernière bouffée
		floor = 2,       -- s : un infecté à terre meurt après sa dernière bouffée
		cough = 1.6, coughGap = 0.35, -- s entre deux quintes du même, et de deux infectés
	},
}

-- --- Steve autonome sur son toit (scripts/steve_sniper.lua) -----------------
config.sniperAuto = {
	enabled = true,
	engage = 420,    -- px de Sean : un infecté réveillé qu'il voit là engage le combat
	quiet = 4,       -- s sans personne : le combat est fini, Steve se tait
	aim = 1.3,       -- s de laser posé avant le coup
	gap = 3.2,       -- s entre deux coups : il aide, il ne nettoie pas la rue
	magazine = 4,
	reload = 8,      -- s
	walk = 58,       -- px/s le long du bord
	slack = 56,      -- px : en deçà, il ne bouge pas pour si peu
}

return config
