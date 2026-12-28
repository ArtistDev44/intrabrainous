-- DRONE : tous les réglages. 1 m = 32 px de la carte (2 cases de 16 px).
return {
	modVersion = '0.1.0',

	speed = 140,            -- px/s
	silentSpeed = 70,
	fastSpeed = 220,        -- sprint maintenu
	fastDrain = 1.8,        -- et la batterie file
	padSilent = 0.6,        -- manette : stick poussé moins que ça, vol silencieux
	radius = 5,             -- corps du drone : passe une case de 16 px
	viewRadius = 320,       -- 10 m

	battery = 120,          -- secondes de vol normal
	silentDrain = 0.7,
	rechargeTime = 180,     -- vide -> pleine, drone repris par Sean
	batteryWarnings = { 30, 10 },
	recoveredBattery = 0.2, -- minimum au ramassage d'un drone tombé
	glassCost = 5,

	range = 1280,           -- 40 m
	weakRange = 1024,       -- 32 m
	signalGrace = 3,

	-- Les capacités, dans l'ordre de la molette (les 4 premières gardent leur touche).
	actions = { 'spot', 'distract', 'electro', 'bomb', 'hack', 'perch', 'molotov' },
	cost = { spot = 0, distract = 1, electro = 1, bomb = 2, hack = 1, molotov = 1 },
	cooldown = { distract = 1, electro = 3, bomb = 5, hack = 1, molotov = 5 },
	-- Réserve où chaque capacité puise ; repérage et accroche : aucune.
	reserve = { distract = 'ammo', bomb = 'ammo', electro = 'electro', hack = 'hack', molotov = 'molotov' },
	ammo = 6,               -- cartouches : distraction et bombe
	electro = 3,            -- décharges : électrocution, immédiate ou au tir du personnage
	hack = 3,               -- piratages
	molotov = 2,            -- cocktails

	attackRange = 192,      -- 6 m
	syncDelay = 0.4,        -- ordre -> frappe simultanée
	pickRadius = 18,        -- curseur -> cible
	lostKeep = 2,           -- cible masquée gardée 2 s

	beaconTime = 8,
	beaconNoise = 450,
	beaconPulse = 1,

	electroNoise = 200,
	electroStun = 4,        -- tank immobilisé
	cordTime = 1,           -- arcs tendus du drone vers les cibles après la frappe
	crashTime = 1,          -- la vue reste sur l'explosion du drone piloté
	blastMerge = 48,        -- drone à moins : l'explosion de la bombe vaut aussi pour lui
	bombFuse = 1,
	bombRadius = 96,        -- 3 m
	bombNoise = 900,
	bombTankShare = 0.5,
	bombPlayerShare = 0.5,  -- part de la santé max de Sean

	glassReach = 32,
	glassNoise = 480,       -- 15 m

	hearRadius = { fast = 224, normal = 128, silent = 48 },
	seeRadius = { fast = 128, normal = 96, silent = 64 },
	detectTime = { fast = 1, normal = 1.5, silent = 3 },
	detectDecay = 3,
	enemyFov = 120,
	-- Ennemis contre le drone : touché, il est détruit pour la mission.
	shootRange = { fast = 224, normal = 192, silent = 112 },
	shootReaction = { fast = 0.9, normal = 0.9, silent = 1.5 }, -- avant le premier coup, qui rate
	shotDelay = 0.8,
	shotFacing = 6,         -- degrés : ne tire qu'une fois tourné vers le drone
	shotCorridor = 14,      -- degrés autour de l'axe : personne dedans
	swingLead = 0.35,       -- le coup d'un infecté se voit partir avant de porter
	alertMark = 3,          -- s : « ! » au-dessus de ceux qui passent en alerte
	shotHit = 0.45,         -- drone immobile, à bout portant (moitié moins en bout de portée)
	shotHitMoving = 0.2,
	meleeReach = 36,
	meleeWindup = 0.7,
	meleeFov = 200,
	bigReach = 64,          -- tanks et boss
	bigWindup = 0.9,
	leapReach = 128,        -- boss Écorché, qui bondit
	spitRange = 224,
	spitWindup = 0.9,
	spitSpeed = 220,
	spitHit = 10,
	spitRest = 2,
	alarmRadius = 448,      -- 14 m autour du drone aperçu
	alarmEvery = 4,
	messageTime = 2,
	noticeTime = 4,         -- messages d'événement (drone abattu, rappelé...)

	-- Vol stationnaire : le bourdonnement attire de plus loin que le vol piloté.
	hoverHear = 256,        -- 8 m
	hoverSee = 160,         -- 5 m
	returnSpeed = 140,      -- rappel

	pickupRadius = 32,

	-- Piratage d'une lampe ou d'une caméra.
	hackRadius = 96,        -- 3 m
	hackTime = 2,
	hackDuration = 20,
	hackPick = 24,          -- curseur -> appareil

	-- Accroche au mur.
	perchReach = 32,        -- 1 m
	perchTime = 1,
	perchDrain = 0.2,       -- la batterie pleine tient 10 min
	perchSee = 64,          -- 2 m ; aucun bruit, aucun coup de près
	perchShotRange = 64,
	perchShotDelay = 2,
	markRadius = 384,       -- 12 m
	markKeep = 3,

	-- Électrocution armée : lancé en stationnaire avec des cibles choisies, le drone tire
	-- au prochain coup de feu du personnage. Discret, mais la batterie s'use plus vite.
	syncShotDelay = 0.3,
	syncSee = 96,           -- entendu et vu à 3 m
	syncDrain = 1.5,

	-- Cocktail emporté (capacité choisie et au moins un en réserve) : lent et bruyant.
	heavy = { speed = 96, silentSpeed = 48, fastSpeed = 150,
		hearRadius = { fast = 448, normal = 256, silent = 128 },
		seeRadius = { fast = 192, normal = 160, silent = 96 }, hoverHear = 384, hoverSee = 192 },
	cocktailDelay = 0.5,

	-- Seul détail qui change sur le drone : le voyant du nez.
	led = { hack = { 60, 120, 255 }, perch = { 80, 255, 120 }, electro = { 235, 240, 255 },
		molotov = { 255, 150, 40 } },

	launchTime = 1.3,       -- tablette, le drone s'allume au sol, puis monte ; puis la vue
	launchDraw = 0.45,      -- dont la tablette, le drone encore éteint
	launchSpool = 0.35,     -- puis les voyants et les hélices, au sol
	launchReach = 30,       -- px : le drone est posé là, devant le personnage
	launchRoom = 9,         -- px : place qu'il lui faut au sol
	stowTime = 0.6,         -- reprendre en main un drone resté en l'air
	launchCancel = 24,      -- px : s'éloigner annule
	staticTime = 1,
	spotMemory = 15,
}
