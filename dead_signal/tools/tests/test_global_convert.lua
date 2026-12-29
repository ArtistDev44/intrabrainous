-- DEAD SIGNAL — tests de la conversion globale des ennemis vanilla (global_mode)
-- Couvre le chantier « tous les ennemis, preplaces ET apparus en cours de
-- partie, convertis en zombies sans toucher aux allies/neutres » :
--   - fonctions pures : hasBit, resolvePlayerBit, isAlly, shouldConvert
--     (protection ABSOLUE des allies), markConverted/isConverted,
--     trackedActorSet, stepScan (timer du scan periodique) ;
--   - colle avec mocks : listEnemyNPCs (getNPCs / repli getFighterNPCs),
--     convertExistingEnemies (ciblage, gardes, idempotence, stats, sante de
--     categorie via convertNPC), scanForNewEnemies (ennemis apparus apres le
--     chargement, sans doublon avec les zombies spawnés par le mod),
--     update() (declenchement du scan par convertScanInterval), start()
--     (journalisation allies preserves).
-- Rappels APIs prouvees par desassemblage (_reference/api_dump) :
--   world:getNPCs() world.lua:1156 ; world:getFighterNPCs() world.lua:1160 ;
--   world:addNPC alimente fighterNPCs si npc.FIGHTER (world.lua:964) ;
--   goon FIGHTER=true (goon.lua:84), pedestrian/follower false bien que
--   heritant de goon ; actor.RELATIONSHIP_BITVALUES={PLAYER=1,NPC_ENEMY=2}
--   (actor.lua:177) ; passesEnemyFilter = band(masks) == 0 (actor.lua:416).
package.path = package.path .. ';../../files/?.lua;./?.lua'

_G.print = function() end -- log.write appelle print ; sortie gardee pour T.run

local T = require('test_harness')
local gm = require('scripts/global_mode')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local log = require('scripts/log')

local PLAYER_BIT = 1   -- actor.RELATIONSHIP_BITVALUES.PLAYER (actor.lua:177)
local ENEMY_BIT = 2    -- actor.RELATIONSHIP_BITVALUES.NPC_ENEMY

-- ---------------------------------------------------------------------------
-- Fabriques de mocks
-- ---------------------------------------------------------------------------

--- NPC mock minimal : les méthodes optionnelles sont absentes par defaut,
-- comme un acteur nu ; convertNPC doit rester defensif dans tous les cas.
local function newMockNPC(overrides)
	local npc = {
		FIGHTER = true,
		relationshipBitmask = ENEMY_BIT,
		weapon = {},
		removeWeaponCalls = 0,
	}
	function npc:removeWeapon()
		self.removeWeaponCalls = self.removeWeaponCalls + 1
		self.weapon = nil
	end
	if overrides then
		for k, v in pairs(overrides) do npc[k] = v end
	end
	return npc
end

--- Controleur mock : les hooks que convertNPC delegue au controleur.
local function newMockController(overrides)
	local c = {
		zombies = {},
		rng = T.makeRng(4242),
		statsCalls = {},
		voiceCalls = {},
		bloodCalls = {},
	}
	function c:applyZombieStats(npc, category, wave)
		self.statsCalls[#self.statsCalls + 1] = { npc = npc, category = category, wave = wave }
	end
	function c:applyZombieVoice(npc, category)
		self.voiceCalls[#self.voiceCalls + 1] = { npc = npc, category = category }
	end
	function c:wrapZombieBlood(npc)
		self.bloodCalls[#self.bloodCalls + 1] = npc
		return true
	end
	function c:dbg() end
	if overrides then
		for k, v in pairs(overrides) do c[k] = v end
	end
	return c
end

-- ---------------------------------------------------------------------------
-- hasBit / resolvePlayerBit / isAlly (pures)
-- ---------------------------------------------------------------------------

T.test('hasBit : bit a bit sans lib bit', function()
	T.assertFalse(gm.hasBit(0, 1))
	T.assertTrue(gm.hasBit(1, 1))
	T.assertFalse(gm.hasBit(2, 1))
	T.assertTrue(gm.hasBit(3, 1))
	T.assertTrue(gm.hasBit(2, 2))
	T.assertFalse(gm.hasBit(1, 2))
	T.assertTrue(gm.hasBit(3, 2))
	T.assertTrue(gm.hasBit(5, 4))
	T.assertFalse(gm.hasBit(5, 2))
	-- entrees invalides
	T.assertFalse(gm.hasBit(nil, 1))
	T.assertFalse(gm.hasBit(1, nil))
	T.assertFalse(gm.hasBit('x', 1))
	T.assertFalse(gm.hasBit(1, 0))
	T.assertFalse(gm.hasBit(1, -2))
end)

T.test('resolvePlayerBit : repli 1 hors jeu, lecture API injectee', function()
	-- sans API et sans global actor (tests) -> repli documente 1
	T.assertEqual(gm.resolvePlayerBit(), PLAYER_BIT)
	T.assertEqual(gm.resolvePlayerBit({}), PLAYER_BIT)
	T.assertEqual(gm.resolvePlayerBit({ RELATIONSHIP_BITVALUES = {} }), PLAYER_BIT)
	T.assertEqual(gm.resolvePlayerBit({ RELATIONSHIP_BITVALUES = { PLAYER = 'x' } }), PLAYER_BIT)
	T.assertEqual(gm.resolvePlayerBit({ RELATIONSHIP_BITVALUES = { PLAYER = 4 } }), 4)
	-- global actor du jeu (MODENV) lu quand present
	local oldActor = _G.actor
	_G.actor = { RELATIONSHIP_BITVALUES = { PLAYER = 8, NPC_ENEMY = 2 } }
	T.assertEqual(gm.resolvePlayerBit(), 8)
	_G.actor = oldActor
	T.assertEqual(gm.resolvePlayerBit(), PLAYER_BIT)
end)

T.test('isAlly : intersection avec la faction PLAYER uniquement', function()
	T.assertFalse(gm.isAlly(nil, PLAYER_BIT))
	T.assertFalse(gm.isAlly({}, PLAYER_BIT))                       -- mask absent
	T.assertFalse(gm.isAlly({ relationshipBitmask = 'x' }, PLAYER_BIT))
	T.assertTrue(gm.isAlly({ relationshipBitmask = 1 }, PLAYER_BIT))  -- PLAYER
	T.assertFalse(gm.isAlly({ relationshipBitmask = 2 }, PLAYER_BIT)) -- NPC_ENEMY
	T.assertTrue(gm.isAlly({ relationshipBitmask = 3 }, PLAYER_BIT))  -- les deux bits
	T.assertFalse(gm.isAlly({ relationshipBitmask = 0 }, PLAYER_BIT))
	-- playerBit injectable : meme mask, autre faction de reference
	T.assertTrue(gm.isAlly({ relationshipBitmask = 2 }, 2))
	T.assertFalse(gm.isAlly({ relationshipBitmask = 2 }, 4))
end)

T.test('shouldConvert : protection ABSOLUE des allies, meme en convertCivilians', function()
	local allyGoon = { FIGHTER = true, relationshipBitmask = PLAYER_BIT }
	T.assertFalse(gm.shouldConvert(allyGoon, {}, PLAYER_BIT),
		'allie (goon de classe mais faction PLAYER) ne doit jamais etre converti')
	T.assertFalse(gm.shouldConvert(allyGoon, { convertCivilians = true }, PLAYER_BIT),
		'convertCivilians ne doit PAS lever la protection des allies')
	-- ennemi vanilla : FIGHTER + faction NPC_ENEMY
	T.assertTrue(gm.shouldConvert({ FIGHTER = true, relationshipBitmask = ENEMY_BIT }, {}, PLAYER_BIT))
	-- civil/neutre : FIGHTER=false, faction NPC_ENEMY (pedestrian.lua:11/121)
	T.assertFalse(gm.shouldConvert({ FIGHTER = false, relationshipBitmask = ENEMY_BIT }, {}, PLAYER_BIT))
	T.assertTrue(gm.shouldConvert({ FIGHTER = false, relationshipBitmask = ENEMY_BIT },
		{ convertCivilians = true }, PLAYER_BIT))
	-- follower allie : FIGHTER=false ET faction PLAYER
	T.assertFalse(gm.shouldConvert({ FIGHTER = false, relationshipBitmask = PLAYER_BIT },
		{ convertCivilians = true }, PLAYER_BIT))
	-- compat mocks nus (sans mask) : comportement historique conserve
	T.assertTrue(gm.shouldConvert({ FIGHTER = true }, {}))
	T.assertFalse(gm.shouldConvert({ FIGHTER = false }, {}))
	T.assertFalse(gm.shouldConvert(nil, { convertCivilians = true }))
end)

T.test('markConverted / isConverted : marque d instance idempotente', function()
	T.assertFalse(gm.isConverted(nil))
	T.assertFalse(gm.isConverted({}))
	local npc = {}
	gm.markConverted(npc, 'tank')
	T.assertTrue(gm.isConverted(npc))
	T.assertEqual(npc.__dsConvertedCategory, 'tank')
	gm.markConverted(nil, 'normal') -- ne doit pas planter
end)

T.test('trackedActorSet : membres du controleur, nil-safe', function()
	T.assertEqual(next(gm.trackedActorSet(nil)), nil)
	T.assertEqual(next(gm.trackedActorSet({})), nil)
	local a, b = {}, {}
	local set = gm.trackedActorSet({ zombies = {
		{ actor = a, category = 'normal' },
		{ category = 'tank' }, -- entree sans acteur ignoree
		{ actor = b, category = 'sprinter' },
	} })
	T.assertTrue(set[a] == true)
	T.assertTrue(set[b] == true)
	T.assertEqual(set[{}], nil)
end)

T.test('stepScan : defaut 1.0 s, declenchement puis reset du timer', function()
	local st = { scanTimer = 0 }
	T.assertFalse(gm.stepScan(st, 0.5, nil))   -- defaut 1.0
	T.assertFalse(gm.stepScan(st, 0.4, nil))   -- 0.9 cumule
	T.assertTrue(gm.stepScan(st, 0.2, nil))    -- 1.1 -> du
	T.assertEqual(st.scanTimer, 0, 'le timer doit etre remis a zero apres une passe')
	T.assertFalse(gm.stepScan(st, 0.9, nil))   -- il faut re-atteindre 1.0
	T.assertTrue(gm.stepScan(st, 0.1, nil))
end)

T.test('stepScan : intervalle 0 ou negatif desactive, dt nil toleré', function()
	local st = { scanTimer = 0 }
	for i = 1, 10 do
		T.assertFalse(gm.stepScan(st, 1.0, 0))
		T.assertFalse(gm.stepScan(st, 1.0, -3))
	end
	T.assertEqual(st.scanTimer, 0, 'un scan desactive ne doit pas accumuler')
	local st2 = {}
	T.assertFalse(gm.stepScan(st2, nil, 0.5))
	T.assertEqual(st2.scanTimer, 0)
	T.assertTrue(gm.stepScan(st2, 0.5, 0.5))
end)

-- ---------------------------------------------------------------------------
-- listEnemyNPCs (colle)
-- ---------------------------------------------------------------------------

T.test('listEnemyNPCs : getNPCs primaire, repli getFighterNPCs, absences -> nil', function()
	local oldGame = _G.game
	local listA = { { id = 'a' } }
	local listB = { { id = 'b' } }
	-- primaire : getNPCs
	_G.game = { worldObject = {
		getNPCs = function() return listA end,
		getFighterNPCs = function() return listB end,
	} }
	T.assertEqual(gm.listEnemyNPCs(), listA)
	-- repli : getFighterNPCs seul
	_G.game = { worldObject = { getFighterNPCs = function() return listB end } }
	T.assertEqual(gm.listEnemyNPCs(), listB)
	-- aucune API -> nil
	_G.game = { worldObject = {} }
	T.assertEqual(gm.listEnemyNPCs(), nil)
	-- pas de world -> nil
	_G.game = nil
	T.assertEqual(gm.listEnemyNPCs(), nil)
	-- API qui plante -> pcall -> nil, sans propager
	_G.game = { worldObject = { getNPCs = function() error('mock world failing') end } }
	T.assertEqual(gm.listEnemyNPCs(), nil)
	_G.game = oldGame
end)

-- ---------------------------------------------------------------------------
-- convertExistingEnemies (colle + mocks)
-- ---------------------------------------------------------------------------

T.test('convertExistingEnemies : ciblage complet enemies/allies/civils/morts/DEJA trackes', function()
	local player = { id = 'player' }
	local enemy = newMockNPC({ id = 'enemy' })
	local ally = newMockNPC({ id = 'ally', relationshipBitmask = PLAYER_BIT })
	local civilian = newMockNPC({ id = 'civilian', FIGHTER = false })
	local dead = newMockNPC({ id = 'dead', isDead = function() return true end })
	local alreadyConverted = newMockNPC({ id = 'alreadyConverted' })
	gm.markConverted(alreadyConverted, 'normal')
	local alreadyTracked = newMockNPC({ id = 'alreadyTracked' })
	local controller = newMockController()
	controller.zombies = { { actor = alreadyTracked, category = 'normal' } }

	local stats = gm.convertExistingEnemies(controller, {
		npcs = { player, enemy, ally, civilian, dead, alreadyConverted, alreadyTracked },
		player = player,
	})
	T.assertEqual(stats.total, 7)
	T.assertEqual(stats.converted, 1, 'seul l ennemi vanilla doit etre converti')
	T.assertEqual(stats.skippedAllies, 1)
	T.assertEqual(stats.skippedCivilians, 1)
	T.assertEqual(stats.skippedDead, 1)
	T.assertEqual(stats.skippedTracked, 2, 'marque d instance + membership controller.zombies')
	T.assertEqual(stats.failed, 0)
	-- l'ennemi est converti EN PLACE : desarme, marque, tracke
	T.assertEqual(enemy.removeWeaponCalls, 1)
	T.assertEqual(enemy.weapon, nil)
	T.assertTrue(gm.isConverted(enemy))
	T.assertEqual(#controller.zombies, 2)
	T.assertEqual(controller.zombies[2].actor, enemy)
	T.assertEqual(controller.zombies[2].converted, true)
	T.assertEqual(controller.zombies[2].wave, 0)
	-- les preserves ne sont PAS touchés (pas de desarmement)
	T.assertEqual(ally.removeWeaponCalls, 0, 'un allie ne doit jamais etre desarme')
	T.assertEqual(civilian.removeWeaponCalls, 0)
	T.assertEqual(dead.removeWeaponCalls, 0)
	T.assertEqual(alreadyConverted.removeWeaponCalls, 0)
	T.assertEqual(alreadyTracked.removeWeaponCalls, 0, 'pas de double conversion d un zombie tracke')
end)

T.test('convertExistingEnemies : idempotent — une seconde passe ne convertit rien', function()
	local enemy = newMockNPC({ id = 'enemy' })
	local controller = newMockController()
	local opts = { npcs = { enemy }, player = { id = 'player' } }
	local s1 = gm.convertExistingEnemies(controller, opts)
	T.assertEqual(s1.converted, 1)
	local s2 = gm.convertExistingEnemies(controller, opts)
	T.assertEqual(s2.converted, 0)
	T.assertEqual(s2.skippedTracked, 1)
	T.assertEqual(#controller.zombies, 1, 'aucune entree dupliquee dans controller.zombies')
	T.assertEqual(enemy.removeWeaponCalls, 1, 'une seule conversion reelle')
end)

T.test('convertExistingEnemies : convertCivilians convertit les civils, JAMAIS les allies', function()
	local oldFlag = config.global.convertCivilians
	config.global.convertCivilians = true
	local civilian = newMockNPC({ id = 'civilian', FIGHTER = false })
	local ally = newMockNPC({ id = 'ally', FIGHTER = false, relationshipBitmask = PLAYER_BIT })
	local controller = newMockController()
	local stats = gm.convertExistingEnemies(controller, {
		npcs = { civilian, ally }, player = { id = 'player' },
	})
	config.global.convertCivilians = oldFlag
	T.assertEqual(stats.converted, 1)
	T.assertEqual(stats.skippedAllies, 1)
	T.assertEqual(civilian.removeWeaponCalls, 1)
	T.assertEqual(ally.removeWeaponCalls, 0, 'allie preserve meme en convertCivilians')
end)

T.test('convertExistingEnemies : echec de desarmement isole, erreur par NPC contenue', function()
	local good = newMockNPC({ id = 'good' })
	local refuse = newMockNPC({ id = 'refuse' })
	function refuse:removeWeapon() error('mock desarmement refuse') end
	local explosive = setmetatable({ id = 'explosive' }, {
		__index = function() error('mock __index explosif') end,
	})
	local controller = newMockController()
	log.clear()
	local stats = gm.convertExistingEnemies(controller, {
		npcs = { good, refuse, explosive }, player = { id = 'player' },
	})
	local logs = log.getBuffer()
	T.assertEqual(stats.converted, 1, 'le NPC sain est converti malgre les voisins fautifs')
	T.assertEqual(stats.failed, 2, 'desarmement refuse + erreur dans la boucle')
	T.assertEqual(#controller.zombies, 1)
	T.assertTrue(string.find(logs, 'conversion NPC interrompue', 1, true) ~= nil,
		'erreur de boucle non journalisee : ' .. logs)
	T.assertFalse(gm.isConverted(refuse), 'un echec de desarmement ne marque pas le NPC')
end)

T.test('convertExistingEnemies : liste illisible -> stats zeros, pas de plantage', function()
	local oldGame = _G.game
	_G.game = nil
	local controller = newMockController()
	local stats = gm.convertExistingEnemies(controller, {})
	_G.game = oldGame
	T.assertEqual(stats.converted, 0)
	T.assertEqual(stats.total, 0)
	T.assertEqual(#controller.zombies, 0)
end)

-- ---------------------------------------------------------------------------
-- convertNPC : sante de categorie (nouvelle etape)
-- ---------------------------------------------------------------------------

T.test('convertNPC : sante mises a l echelle par categorie, basepresente preservee', function()
	local function hpMock(maxHp)
		local npc = newMockNPC({})
		npc.getMaxHealth = function() return maxHp end
		npc.setMaxHealth = function(self, v) self.maxHealthSet = v end
		npc.setHealth = function(self, v) self.healthSet = v end
		return npc
	end
	-- tank x4.5 sur un elite a 100 PV -> 450 (la base REELLE est preservee)
	local tank = hpMock(100)
	T.assertTrue(gm.convertNPC(newMockController(), tank, 'tank'))
	T.assertEqual(tank.maxHealthSet, 450)
	T.assertEqual(tank.healthSet, 450)
	-- sprinter x0.55 sur 100 PV -> 55 : un CONVERTI garde la valeur d'origine
	-- (healthMultOther), meme si config.zombies.sprinter.healthMult vaut 1.14
	-- pour le mode zombie — voir controller:zombieCombatIsVanilla.
	local sprinter = hpMock(100)
	T.assertTrue(gm.convertNPC(newMockController(), sprinter, 'sprinter'))
	T.assertEqual(sprinter.maxHealthSet, 55)
	-- normal x1.00 (healthMultOther) : la sante vanilla n'est pas retouchee,
	-- meme si le mode zombie utilise healthMult 1.50 pour ses propres zombies.
	local normal = hpMock(100)
	T.assertTrue(gm.convertNPC(newMockController(), normal, 'normal'))
	T.assertEqual(normal.maxHealthSet, nil, 'convertis : healthMultOther 1.00 ne retouche pas la sante')
	-- repli sans getMaxHealth : base documentee 70 -> tank 315
	local bare = newMockNPC({})
	bare.setMaxHealth = function(self, v) self.maxHealthSet = v end
	bare.setHealth = function(self, v) self.healthSet = v end
	T.assertTrue(gm.convertNPC(newMockController(), bare, 'tank'))
	T.assertEqual(bare.maxHealthSet, 315)
	-- getMaxHealth qui plante : repli 70, pas de propagation
	local faulty = newMockNPC({})
	faulty.getMaxHealth = function() error('mock getMaxHealth failing') end
	faulty.setMaxHealth = function(self, v) self.maxHealthSet = v end
	faulty.setHealth = function(self, v) self.healthSet = v end
	T.assertTrue(gm.convertNPC(newMockController(), faulty, 'tank'))
	T.assertEqual(faulty.maxHealthSet, 315)
end)

-- ---------------------------------------------------------------------------
-- Recommencer un niveau : le jeu réutilise les mêmes NPC, remis à neuf
-- ---------------------------------------------------------------------------

T.test('recommencer : le même NPC est reconverti, même classe, santé non empilée', function()
	local npc = newMockNPC({ maxHealth = 100 })
	function npc:getMaxHealth() return self.maxHealth end
	function npc:setMaxHealth(v) self.maxHealth = v end
	function npc:setHealth(v) self.health = v end
	npc.__dsConvertedCategory = 'tank' -- classe d'une partie précédente
	local controller = newMockController()
	for _ = 1, 3 do
		gm.reset(controller)
		controller.zombies = {}
		-- world:reset : arme et santé courante d'origine, maxHealth conservé
		npc.weapon, npc.health = {}, 100
		local stats = gm.convertExistingEnemies(controller, { npcs = { npc }, player = {} })
		T.assertEqual(stats.converted, 1, 'un survivant doit être reconverti')
		T.assertEqual(npc.weapon, nil, 'il perd de nouveau son arme')
		T.assertEqual(controller.zombies[1].category, 'tank')
		T.assertEqual(npc.maxHealth, 450)
		T.assertEqual(npc.health, 450)
		-- dans la même partie, le scan périodique ne le reprend pas
		T.assertEqual(gm.convertExistingEnemies(controller,
			{ npcs = { npc }, player = {} }).converted, 0)
	end
end)

T.test('knownCategory : marque, puis apparence sauvegardée, sinon rien', function()
	T.assertEqual(gm.knownCategory({ __dsConvertedCategory = 'tank', animVar = 'ds_zombie_normal' }), 'tank')
	T.assertEqual(gm.knownCategory({ animVar = 'ds_zombie_spitter' }), 'spitter')
	T.assertEqual(gm.knownCategory({ animVar = 'bandit3' }), nil)
	T.assertEqual(gm.knownCategory({ animVar = 'ds_zombie_inconnu' }), nil)
	T.assertEqual(gm.knownCategory({ __dsConvertedCategory = true }), nil)
end)

-- ---------------------------------------------------------------------------
-- scanForNewEnemies : ennemis apparus APRES le chargement
-- ---------------------------------------------------------------------------

T.test('scanForNewEnemies : convertit les nouveaux, ignore les zombies du mod', function()
	local oldGame = _G.game
	local oldGetPlayer = _G.getPlayerActor
	-- Un zombie DEJA spawne par le mod (classe ds_zombie_* hereditaire de
	-- goon -> FIGHTER=true) traine dans les listes du world : le scan ne doit
	-- ni le reconvertir ni dupliquer son entree.
	local spawnedZombie = newMockNPC({ id = 'spawnedZombie' })
	local newEnemy = newMockNPC({ id = 'newEnemy' })
	local newAlly = newMockNPC({ id = 'newAlly', relationshipBitmask = PLAYER_BIT })
	_G.game = { worldObject = {
		getNPCs = function() return { spawnedZombie, newEnemy, newAlly } end,
	} }
	_G.getPlayerActor = function() return { id = 'player' } end
	local state = gm.new(config.global, T.makeRng(777))
	local controller = newMockController({ globalState = state })
	controller.zombies = { { actor = spawnedZombie, category = 'normal', wave = 1 } }

	local stats = gm.scanForNewEnemies(controller)
	T.assertTrue(stats ~= nil)
	T.assertEqual(stats.converted, 1, 'seul le nouvel ennemi est converti')
	T.assertEqual(stats.skippedTracked, 1, 'le zombie spawne par le mod est ignore')
	T.assertEqual(stats.skippedAllies, 1)
	T.assertEqual(#controller.zombies, 2, 'une seule entree ajoutee')
	T.assertEqual(controller.zombies[2].actor, newEnemy)
	T.assertEqual(spawnedZombie.removeWeaponCalls, 0)
	T.assertEqual(newAlly.removeWeaponCalls, 0)
	-- seconde passe : plus rien a convertir
	local stats2 = gm.scanForNewEnemies(controller)
	T.assertEqual(stats2.converted, 0)
	T.assertEqual(#controller.zombies, 2)
	_G.game = oldGame
	_G.getPlayerActor = oldGetPlayer
end)

T.test('scanForNewEnemies : gardes — pas d etat, conversion desactivee', function()
	local controller = newMockController()
	T.assertEqual(gm.scanForNewEnemies(controller), nil, 'sans globalState, rien a faire')
	local oldFlag = config.global.convertExistingNPCs
	config.global.convertExistingNPCs = false
	local state = gm.new(config.global, T.makeRng(778))
	controller.globalState = state
	T.assertEqual(gm.scanForNewEnemies(controller), nil, 'convertExistingNPCs=false desactive le scan')
	config.global.convertExistingNPCs = oldFlag
end)

-- ---------------------------------------------------------------------------
-- update() : declenchement du scan periodique par convertScanInterval
-- ---------------------------------------------------------------------------

local function newUpdateFixture(scanInterval)
	local cfg = {
		convertExistingNPCs = true,
		convertScanInterval = scanInterval,
		spawnInterval = 9999,      -- neutralise le flux continu pendant le test
		maxAlive = 14,
		spawnBatchMin = 1,
		spawnBatchMax = 1,
		minSpawnDist = 600,
		maxSpawnDist = 1400,
		weights = { normal = 1 },
		crates = { triggerRadius = 70 },
	}
	local state = gm.new(cfg, T.makeRng(779))
	local controller = newMockController({ globalState = state })
	function controller:getPlayerPos() return 100, 100 end
	return controller, state
end

T.test('update : le scan est declenche par l intervalle, puis re-arme', function()
	local controller = newUpdateFixture(0.5)
	local scanCalls = 0
	local oldScan = gm.scanForNewEnemies
	gm.scanForNewEnemies = function() scanCalls = scanCalls + 1 end
	gm.update(controller, 0.3)
	T.assertEqual(scanCalls, 0, '0.3 s < 0.5 s : pas encore')
	gm.update(controller, 0.3)
	T.assertEqual(scanCalls, 1, '0.6 s cumulees : une passe')
	gm.update(controller, 0.2)
	T.assertEqual(scanCalls, 1, 'timer re-arme : 0.2 s < 0.5 s')
	gm.update(controller, 0.3)
	T.assertEqual(scanCalls, 2)
	gm.scanForNewEnemies = oldScan
end)

T.test('update : convertScanInterval absent -> defaut 1.0 s ; 0 -> jamais', function()
	-- absent (config.lua actuelle n'a pas le champ) : defaut documente 1.0 s
	local controller = newUpdateFixture(nil)
	local scanCalls = 0
	local oldScan = gm.scanForNewEnemies
	gm.scanForNewEnemies = function() scanCalls = scanCalls + 1 end
	gm.update(controller, 0.9)
	T.assertEqual(scanCalls, 0)
	gm.update(controller, 0.2)
	T.assertEqual(scanCalls, 1, 'defaut 1.0 s applique quand le champ est absent')
	-- 0 desactive completement
	local controllerOff = newUpdateFixture(0)
	gm.update(controllerOff, 10.0)
	gm.update(controllerOff, 10.0)
	T.assertEqual(scanCalls, 1, 'intervalle 0 : aucune passe supplementaire')
	gm.scanForNewEnemies = oldScan
end)

T.test('update : sans globalState, rien ne plante', function()
	local controller = newMockController()
	function controller:getPlayerPos() return 100, 100 end
	gm.update(controller, 1.0) -- ne doit pas erreur
end)

-- ---------------------------------------------------------------------------
-- Chasse directe dans les chemins du mode global
-- ---------------------------------------------------------------------------

T.test('convertNPC : ni alerte ni chasse, puis mise aux aguets de chaque converti', function()
	local calls = { alert = 0, chase = 0, dest = 0 }
	local npc = newMockNPC({
		getState = function()
			return { id = 'goon_idle', goToAlert = function() calls.alert = calls.alert + 1 return true end }
		end,
		setDestPos = function() calls.dest = calls.dest + 1 end,
	})
	local attended = {}
	local controller = newMockController({
		activateZombieHunt = function() calls.chase = calls.chase + 1 end,
		attendZombie = function(_, z) attended[#attended + 1] = z end,
	})
	local stats = gm.convertExistingEnemies(controller, { npcs = { npc }, player = {} })
	T.assertEqual(stats.converted, 1)
	T.assertEqual(calls.alert + calls.chase + calls.dest, 0, 'il ignore où est le joueur')
	T.assertEqual(#attended, 1)
	T.assertEqual(attended[1].actor, npc)
	T.assertEqual(attended[1].converted, true)
end)

T.test('alertZombiesAround : éveillé redirigé vers le joueur, dormant garde le bruit', function()
	local function makeActor(x)
		local a = { sightCalls = {}, suspicion = 0, grid = {} }
		function a:getCenter() return x, 0 end
		function a.grid:worldToGrid(wx, wy) return wx / 16, wy / 16 end
		function a:setDestPos(gx, gy) self.dest = { gx, gy } end
		function a:setSightPos(sx, sy) self.sightCalls[#self.sightCalls + 1] = { sx, sy } end
		function a:changeSuspicion(n) self.suspicion = self.suspicion + n end
		return a
	end
	local awake, dormant = makeActor(10), makeActor(20)
	local chaseCalls = {}
	local controller = newMockController({
		zombies = { { actor = awake }, { actor = dormant, dormant = true } },
		activateZombieHunt = function(self, target, player)
			chaseCalls[#chaseCalls + 1] = target
			return horde_ai.glueChasePlayer(target, player)
		end,
	})
	local player = {
		getPos = function() return -320, -160 end,
		getCenter = function() return 320, 160 end,
	}
	local oldGetPlayer = _G.getPlayerActor
	_G.getPlayerActor = function() return player end
	gm.alertZombiesAround(controller, 0, 0, 100)
	_G.getPlayerActor = oldGetPlayer
	T.assertEqual(#chaseCalls, 1)
	T.assertEqual(chaseCalls[1], awake)
	T.assertEqual(#awake.sightCalls, 0, 'aucune investigation vers la caisse')
	T.assertEqual(awake.suspicion, 0)
	T.assertEqual(awake.dest[1], 20)
	T.assertEqual(awake.dest[2], 10)
	T.assertEqual(#dormant.sightCalls, 1, 'le dormant peut etre reveille par le bruit')
	T.assertEqual(dormant.sightCalls[1][1], 0)
	T.assertEqual(dormant.sightCalls[1][2], 0)
	T.assertEqual(dormant.suspicion, 2)
	T.assertEqual(dormant.dest, nil)
end)

-- ---------------------------------------------------------------------------
-- start() : journalisation des allies preserves (integration)
-- ---------------------------------------------------------------------------

T.test('start : allie dans la liste preserve et journalise, ennemi converti', function()
	local oldGame = _G.game
	local oldGetPlayer = _G.getPlayerActor
	local oldAmbiance = gm.applyAmbiance
	local oldPlaceCrates = gm.placeCrates
	local hud = require('scripts/hud')
	local oldMessage = hud.message
	local enemy = newMockNPC({ id = 'enemy' })
	local ally = newMockNPC({ id = 'ally', relationshipBitmask = PLAYER_BIT })
	local player = { id = 'player' }
	_G.game = { worldObject = { getNPCs = function() return { enemy, ally } end } }
	_G.getPlayerActor = function() return player end
	gm.applyAmbiance = function() end
	gm.placeCrates = function() end
	hud.message = function() end
	log.clear()
	local controller = newMockController({
		rng = T.makeRng(780),
		aiTracker = {},
		drops = {},
	})
	gm.start(controller, 'campaign_map')
	local logs = log.getBuffer()
	_G.game = oldGame
	_G.getPlayerActor = oldGetPlayer
	gm.applyAmbiance = oldAmbiance
	gm.placeCrates = oldPlaceCrates
	hud.message = oldMessage

	T.assertEqual(#controller.zombies, 1)
	T.assertEqual(controller.zombies[1].actor, enemy)
	T.assertEqual(enemy.removeWeaponCalls, 1)
	T.assertEqual(ally.removeWeaponCalls, 0, 'allie preserve au demarrage')
	T.assertTrue(string.find(logs, 'allies ignores : 1', 1, true) ~= nil,
		'allie preserve non journalise : ' .. logs)
	T.assertTrue(string.find(logs, 'NPC convertis en zombies : 1', 1, true) ~= nil)
end)

-- ---------------------------------------------------------------------------
-- Variétés visibles et personnages d'histoire
-- ---------------------------------------------------------------------------

T.test('shouldConvert : personnage ENEMY=false bati sur le goon (frere, marchand) epargne', function()
	local npc = newMockNPC({ ENEMY = false })
	T.assertTrue(not gm.shouldConvert(npc, { convertCivilians = false }, PLAYER_BIT))
	T.assertTrue(gm.shouldConvert(npc, { convertCivilians = true }, PLAYER_BIT))
	T.assertTrue(gm.shouldConvert(newMockNPC({ ENEMY = true }), {}, PLAYER_BIT))
end)

T.test('nextCategory : carte de 24 ennemis, toutes les varietes, pas de serie de normaux', function()
	for seed = 1, 200 do
		local rng, mix = T.makeRng(seed), {}
		local count, run, longest = {}, 0, 0
		for i = 1, 24 do
			local cat = gm.nextCategory(mix, rng, config.global.weights)
			count[cat] = (count[cat] or 0) + 1
			run = cat == 'normal' and run + 1 or 0
			longest = math.max(longest, run)
		end
		for _, cat in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'screamer' }) do
			T.assertTrue((count[cat] or 0) >= 1, 'graine ' .. seed .. ' sans ' .. cat)
		end
		T.assertEqual(count.exploder, nil, 'les explosifs ne sont pas tires au hasard')
		T.assertTrue(longest <= 2, 'graine ' .. seed .. ' : ' .. longest .. ' normaux de suite')
		T.assertTrue(count.normal >= 11 and count.normal <= 15, 'part des normaux : ' .. count.normal)
	end
end)

--- Trente ennemis en ligne ; le joueur part de x = 0.
local function row(change)
	local npcs = {}
	for i = 1, 30 do
		local npc = newMockNPC({ x = i * 100, y = 0, id = 'goon_u_' .. i })
		function npc:getCenter() return self.x, self.y end
		function npc:getID() return self.id end
		npcs[i] = npc
	end
	if change then change(npcs) end
	return npcs
end

local function exploders(source, npcs)
	local c, out = newMockController(), {}
	function c:getPlayerPos() return 0, 0 end
	gm.convertExistingEnemies(c, { npcs = npcs, player = {}, source = source })
	for _, z in ipairs(c.zombies) do
		if z.category == 'exploder' then out[#out + 1] = z.actor end
	end
	return out
end

T.test('explosifs d\'un niveau : deux au plus, au bout du parcours, jamais un personnage nomme', function()
	local found = exploders('start', row())
	T.assertEqual(#found, 2)
	for _, npc in ipairs(found) do T.assertTrue(npc.x >= 1950, 'au bout : ' .. npc.x) end
	T.assertTrue(math.abs(found[1].x - found[2].x) >= 400)
	for _, npc in ipairs(exploders('start', row(function(npcs) npcs[30].id = 'prisonguard6' end))) do
		T.assertTrue(npc.id ~= 'prisonguard6', 'une scene peut se servir de lui')
	end
	T.assertEqual(#exploders('scan', row()), 0, 'aucun parmi les renforts')
	T.assertEqual(#exploders('start', row(function(npcs)
		npcs[3].animVar = 'ds_zombie_normal' -- partie rechargee : les especes sont deja la
	end)), 0, 'une sauvegarde garde les siens')
end)

T.test('convertExistingEnemies : la repartition continue d\'un scan a l\'autre et repart au reset', function()
	local c = newMockController()
	local seen = {}
	for i = 1, 12 do -- un renfort par scan
		gm.convertExistingEnemies(c, { npcs = { newMockNPC() }, player = {} })
		seen[c.zombies[i].category] = true
	end
	local kinds = 0
	for _ in pairs(seen) do kinds = kinds + 1 end
	T.assertTrue(kinds >= 5, 'varietes vues : ' .. kinds)
	gm.reset(c)
	T.assertTrue(c.categoryMix == nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
