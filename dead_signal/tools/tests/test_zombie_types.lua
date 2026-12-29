-- Tests mocks des comportements et enregistrements conditionnels des zombies.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
_G.print = function() end
_G.actor = nil
_G.spritesheetParser = nil
_G.render = nil
_G.quadLoader = nil
_G.registered = nil
_G.objects = nil

local zt = require('scripts/zombie_types')
local zombie_painter = require('scripts/zombie_painter')

local function restoreGlobals(saved)
	for name, value in pairs(saved) do _G[name] = value end
end

local function saveGlobals(names)
	local saved = {}
	for _, name in ipairs(names) do saved[name] = _G[name] end
	return saved
end

-- Exécute fn avec zombie_types.useCustomSprites forcé (restauré ensuite).
-- false = voie par défaut (humanoïde vanilla + teinte setSkinColor) ;
-- true = voie sheets custom (setAnimVariant).
local function withCustomSprites(flag, fn)
	local old = zt.useCustomSprites
	zt.useCustomSprites = flag
	local ok, err = pcall(fn)
	zt.useCustomSprites = old
	if not ok then error(err) end
end

T.test('applyAntiFlee copie actor et états sans modifier la config partagee', function()
	local shared = {
		runAwayBase = 1,
		runAwayChanceIncrease = 2,
		confidenceRunAway = 3,
		fearFromDamage = 4,
		fearDeath = 5,
		fearToMaxScalar = 6,
		fearBulletLand = 7,
		fearBulletFlyby = 8,
		startleDuration = 9,
		startleRange = 10,
		combatStartle = { minSightTime = 2, minDist = 3, startleDist = 4 },
	}
	local stateA = { expConfig = shared }
	local stateB = { expConfig = shared }
	local npc = { expConfig = shared, states = { a = stateA, b = stateB } }
	T.assertTrue(zt.applyAntiFlee(npc))
	T.assertTrue(npc.expConfig ~= shared)
	T.assertTrue(npc.expConfig.combatStartle ~= shared.combatStartle)
	T.assertEqual(npc.expConfig.runAwayBase, 0)
	T.assertEqual(npc.expConfig.fearFromDamage, 0)
	T.assertEqual(npc.expConfig.combatStartle.minSightTime, math.huge)
	T.assertEqual(stateA.expConfig, npc.expConfig)
	T.assertEqual(stateB.expConfig, npc.expConfig)
	T.assertEqual(shared.runAwayBase, 1)
	T.assertEqual(shared.combatStartle.minSightTime, 2)
	local copy = npc.expConfig
	T.assertTrue(zt.applyAntiFlee(npc))
	T.assertEqual(npc.expConfig, copy, 'la copie doit être idempotente')
end)

T.test('applyBehavior protege les états et garde les sons melee vanilla sûrs', function()
	local shared = { runAwayBase = 1, combatStartle = { minSightTime = 1 } }
	local current = {
		expConfig = shared,
		goToAlert = function(self) self.alerted = true; return 'alert' end,
		goToFear = function() error('fuite vanilla appelee') end,
	}
	local npc = {
		expConfig = shared,
		meleeSwingSound = 'ds_attack_old',
		meleeImpactSound = 'ds_impact_old',
		states = { current = current },
		currentState = current,
		getState = function(self) return self.currentState end,
		getStateObject = function(self)
			local state = { expConfig = shared }
			self.lastCreatedState = state
			return state
		end,
	}
	T.assertTrue(zt.applyBehavior(npc, 'sprinter'))
	T.assertEqual(npc.meleeSwingSound, nil,
		'un soundObj custom non chargé ne doit jamais atteindre _performMelee')
	T.assertEqual(npc.meleeImpactSound, nil)
	local state = npc:getState()
	T.assertEqual(state, current)
	T.assertEqual(state.expConfig, npc.expConfig)
	T.assertEqual(state.goToFear(state), 'alert')
	T.assertTrue(state.alerted)
	local future = { expConfig = shared }
	npc.currentState = future
	local protected = npc:getState()
	T.assertEqual(protected, future)
	T.assertEqual(protected.expConfig, npc.expConfig)
	T.assertTrue(protected.__dsZombieProtected)
	local created = npc:getStateObject('combat')
	T.assertEqual(created, npc.lastCreatedState)
	T.assertEqual(created.expConfig, npc.expConfig)
	T.assertTrue(created.__dsZombieProtected,
		'getStateObject doit protéger les états créés plus tard')
	npc.isDead = function() return true end
	T.assertEqual(protected.goToFear(protected), false, 'un zombie mort ne doit pas revenir en alerte')
end)

T.test('registerBlood enregistre les quatre quads olive via la vraie classe', function()
	local saved = saveGlobals({ 'spritesheetParser', 'objects' })
	local oldRegistered = zt.bloodRegistered
	local parsed = nil
	local class = { typesByID = {} }
	function class:registerType(def) self.typesByID[def.id] = def end
	_G.spritesheetParser = { parse = function(self, path) parsed = path end }
	_G.objects = { registeredByID = { blood_splatter = class } }
	zt.bloodRegistered = false
	local ok, err = pcall(function()
		T.assertTrue(zt.registerBlood())
		T.assertEqual(parsed, 'textures/effects/ds_decals')
		local def = class.typesByID[zt.bloodTypeID]
		T.assertTrue(def ~= nil)
		T.assertEqual(#def.quads, 4)
		T.assertEqual(def.quads[1], 'ds_blood_green_1')
		T.assertEqual(def.quads[4], 'ds_blood_green_4')
	end)
	zt.bloodRegistered = oldRegistered
	restoreGlobals(saved)
	if not ok then error(err) end
end)

T.test('registerSprites filtre les frames incomplètes, inclut death_* dérivées et restaure la liste', function()
	local saved = saveGlobals({ 'spritesheetParser', 'render', 'actor', 'quadLoader', 'registered' })
	local oldStatus = zt.spriteStatus
	local oldRegisteredFlag = zt.spritesRegistered
	local oldDirectory = zt.modDirectory
	zt.setModDirectory('mock-mod-dir')
	zt.spriteStatus = { normal = false, sprinter = false, tank = false,
		spitter = false, exploder = false, screamer = false, crawler = false }
	zt.spritesRegistered = false
	local order = {}
	local loadedVariants = {}
	local variations = {}
	local sheets = {}
	local originalAnimations = {
		{ 'idle' }, { 'legs' }, { 'death' }, { 'armed' }, { 'incomplete' }, { 'mono' },
		{ 'getup' }, { 'choked' }, { 'sitting' },
	}
	local images = {
		idle = {
			baseSpriteName = 'player_unarmed_idle_',
			[1] = { frameIndex = 1 }, [2] = { frameIndex = 2 },
		},
		legs = {
			baseSpriteName = 'player_legs_walk_',
			[1] = { frameIndex = 1 }, [2] = { frameIndex = 2 },
		},
		-- Frames custom de mort complètes : depuis le 2026-12-24 elles sont
		-- INCLUES dans la variation (frames dérivées vanilla = géométrie
		-- vanilla recolorée zombie ; l'ancienne exclusion visait l'art
		-- procédural « corps en planche », abandonné).
		death = {
			baseSpriteName = 'player_death_1_',
			[1] = { frameIndex = 5 }, [2] = { frameIndex = 15 },
		},
		armed = {
			baseSpriteName = 'bandit1_m4_reload_',
			[1] = { frameIndex = 1 },
		},
		incomplete = {
			baseSpriteName = 'player_unarmed_walk_',
			[1] = { frameIndex = 1 }, [2] = { frameIndex = 2 },
		},
		mono = {
			baseSpriteName = 'player_legs_walk_8',
			[1] = { frameIndex = 8 },
		},
		-- Gestes subis : sans eux un zombie renversé redevient humain.
		getup = {
			baseSpriteName = 'bandit1_knockdown_side_',
			[1] = { frameIndex = 7 }, [2] = { frameIndex = 15 },
		},
		choked = {
			baseSpriteName = 'bandit1_receive_choke_26',
			[1] = { frameIndex = 1 },
		},
		sitting = {
			baseSpriteName = 'motor_idle_sit_breathe_',
			[1] = { frameIndex = 1 }, [2] = { frameIndex = 12 },
		},
	}
	local actorMock = {
		goonAnimations = originalAnimations,
		goonVariationsMap = {},
		goonVariations = {},
		torsoLegVar = {},
	}
	function actorMock.registerGoonVariation(variant, negVariant)
		order[#order + 1] = 'variation:' .. variant
		local ids = {}
		for _, entry in ipairs(actorMock.goonAnimations) do
			ids[#ids + 1] = entry[1]
			-- Comportement réel de setupQuadVariants : la première variation
			-- réécrit les baseSpriteName partagés en retirant le préfixe acteur.
			local image = images[entry[1]]
			if image and image.baseSpriteName then
				local base = image.baseSpriteName
				for _, prefix in ipairs({ 'player_', 'bandit1_', 'plyhair_', 'ped1_', 'motor_' }) do
					if base:sub(1, #prefix) == prefix then
						image.baseSpriteName = base:sub(#prefix + 1)
						break
					end
				end
			end
		end
		variations[variant] = { ids = ids, negVariant = negVariant }
		actorMock.goonVariationsMap[variant] = { variant }
		-- NOTE : on ne définit PAS torsoLegVar ici (contrairement au vrai moteur).
		-- Le test vérifie que le code DU MOD le définit défensivement, sinon
		-- setAnimVariant retomberait sur defaultLegVar='bandit1' (jambes grises).
	end
	-- Les noms custom sont ceux produits par le remapping moteur. Le quad
	-- "mono" est volontairement une métadonnée sans .quad : il doit être rejeté.
	local quadOwners = {}
	for _, category in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer', 'crawler' }) do
		local variant = 'ds_zombie_' .. category
		for _, name in ipairs({
			variant .. '_unarmed_idle_1', variant .. '_unarmed_idle_2',
			variant .. '_legs_walk_1', variant .. '_legs_walk_2',
			variant .. '_unarmed_walk_1',
			variant .. '_death_1_5', variant .. '_death_1_15',
			variant .. '_knockdown_side_7', variant .. '_knockdown_side_15',
			variant .. '_receive_choke_26',
			variant .. '_idle_sit_breathe_1', variant .. '_idle_sit_breathe_12',
		}) do quadOwners[name] = variant end
		quadOwners[variant .. '_legs_walk_8'] = variant
	end
	_G.spritesheetParser = {
		parse = function(self, base)
			local variant = base:match('([^/]+)$')
			loadedVariants[variant] = true
			order[#order + 1] = 'parse:' .. variant
		end,
	}
	_G.render = {
		registerActorSpritesheet = function(self, path)
			sheets[#sheets + 1] = path
			order[#order + 1] = 'sheet:' .. path
		end,
	}
	_G.quadLoader = {
		allQuads = {},
		getQuadStructure = function(self, name)
			local owner = quadOwners[name]
			if not owner or not loadedVariants[owner] then return nil end
			if name:find('_legs_walk_8$', 1) then return { texture = 'metadata-only' } end
			return { quad = { name = name } }
		end,
	}
	_G.registered = { animationImages = images }
	_G.actor = actorMock
	-- La peinture elle-même est testée dans test_zombie_painter.lua.
	local oldLove, oldPainter = _G.love, {}
	_G.love = { image = { newImageData = function() end } }
	for name, stub in pairs({ isFilled = function() return false end, read = function() return {} end,
		sheet = function(_, _, category) return category end,
		fill = function(_, category, sheet)
			T.assertEqual(sheet, category)
			order[#order + 1] = 'remplit:ds_zombie_' .. category
		end }) do
		oldPainter[name], zombie_painter[name] = zombie_painter[name], stub
	end
	local ok, err = pcall(function()
		T.assertTrue(zt.registerSprites())
		T.assertEqual(actorMock.goonAnimations, originalAnimations)
		-- 25 sheets : une par classe, le soldat infecté et les trois boss, puis les deux autres
		-- allures colonisées (champignons) des sept premières. La variante crawler est retirée du
		-- contrat (sheet legacy préservée dans diagnostics/legacy_crawler_preserved/).
		T.assertEqual(#sheets, 25) -- et celle des vieux infectés
		T.assertTrue(zt.spritesRegistered, 'les 6 classes sont enregistrées')
		T.assertFalse(zt.spriteStatus.crawler, 'le crawler reste désactivé')
		T.assertEqual(sheets[1], 'mock-mod-dir/textures/zombies/ds_zombie_normal.png')
		for _, category in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }) do
			local variant = 'ds_zombie_' .. category
			local variation = variations[variant]
			T.assertTrue(variation ~= nil, 'variation absente ' .. variant)
			T.assertEqual(variation.negVariant, variant)
			-- 'death' est présente dans goonAnimations ET ses quads custom
			-- existent : depuis le 2026-12-24 les frames de mort DÉRIVÉES
			-- vanilla sont incluses (le cadavre garde l'apparence zombie ;
			-- l'exclusion historique visait l'art procédural « planche »
			-- abandonné). 'armed'/'incomplete'/'mono' restent filtrées.
			T.assertTableEqual(variation.ids, { 'idle', 'legs', 'death',
				'getup', 'choked', 'sitting' })
			T.assertTrue(zt.spriteStatus[category])
			-- Les JAMBES doivent utiliser la même variation (défini défensivement
			-- par le mod, car le mock ne le fait pas) : sinon repli 'bandit1' gris.
			T.assertEqual(actorMock.torsoLegVar[variant], variant,
				'torsoLegVar manquant pour ' .. variant .. ' → jambes vanilla grises')
		end
		T.assertEqual(order[1], 'parse:ds_zombie_normal')
		T.assertEqual(order[2], 'sheet:mock-mod-dir/textures/zombies/ds_zombie_normal.png')
		T.assertEqual(order[3], 'remplit:ds_zombie_normal', 'jamais de variation sur une planche vide')
		T.assertEqual(order[4], 'variation:ds_zombie_normal')
	end)
	_G.love = oldLove
	for name, original in pairs(oldPainter) do zombie_painter[name] = original end
	zt.spriteStatus = oldStatus
	zt.spritesRegistered = oldRegisteredFlag
	zt.setModDirectory(oldDirectory)
	restoreGlobals(saved)
	if not ok then error(err) end
end)

T.test('champignons : une allure par individu, gardée après un chargement', function()
	local status = zt.spriteStatus
	zt.spriteStatus = { normal = true, normal_f2 = true, normal_f3 = true }
	local npc, seen = {}, {}
	local look = zt.fungusLook(npc, 'normal')
	T.assertEqual(zt.fungusLook(npc, 'normal'), look)
	T.assertEqual(zt.fungusLook({ animVar = 'ds_zombie_normal_f3' }, 'normal'), 'normal_f3')
	for _ = 1, 6 do seen[zt.fungusLook({}, 'normal')] = true end
	T.assertTrue(seen.normal and seen.normal_f2 and seen.normal_f3, 'les trois allures sortent')
	T.assertEqual(zt.fungusLook({ __dsFungus = 2 }, 'tank'), 'tank', 'planche absente : la classe')
	zt.spriteStatus = status
end)

T.test('soldat : allure du zombie classique marqué, classe inchangée', function()
	local status = zt.spriteStatus
	zt.spriteStatus = { normal = true, soldier = true }
	T.assertEqual(zt.variantFor({ __dsSoldier = true }, 'normal'), 'soldier')
	T.assertEqual(zt.variantFor({ animVar = 'ds_zombie_soldier' }, 'normal'), 'soldier', 'sauvegarde')
	T.assertEqual(zt.variantFor({ __dsSoldier = true }, 'tank'), 'tank')
	T.assertEqual(zt.variantFor({}, 'normal'), 'normal')
	zt.spriteStatus = { normal = true }
	T.assertEqual(zt.variantFor({ __dsSoldier = true }, 'normal'), 'normal', 'planche absente')
	zt.spriteStatus = status
end)

T.test('applyVisual DÉFAUT : humanoïde vanilla + teinte setSkinColor (pas de setAnimVariant)', function()
	local oldSkinID = zt.skinID
	zt.skinID = { normal = 7, sprinter = nil, tank = nil }
	local variant, skin = nil, nil
	local npc = {
		setAnimVariant = function(self, name) variant = name end,
		setSkinColor = function(self, id) skin = id end,
	}
	withCustomSprites(false, function()
		T.assertTrue(zt.applyVisual(npc, 'normal'))
		T.assertEqual(skin, 7, 'la teinte de la catégorie doit être appliquée')
		T.assertEqual(variant, nil,
			'par défaut on ne doit PAS appliquer de variation custom (dissociation)')
	end)
	zt.skinID = oldSkinID
end)

T.test('registerSkins + applySkin : chaîne de teinte HSV complète (API goon réelle mockée)', function()
	-- Mocke la classe goon telle que observée dans le bytecode :
	-- goon.registerSkinColor(nom, h, s, v) en appel DOT insère {nom,{h/360,s/100,v/100}}
	-- dans goon.skinColors ; npc:setSkinColor(id) applique skinColors[id][2].
	local saved = saveGlobals({ 'actor' })
	local goonClass = { skinColors = { { 'vanilla_bandit', { 0, 0, 0 } } } } -- 1 teinte vanilla existante
	function goonClass.registerSkinColor(name, h, s, v)
		table.insert(goonClass.skinColors, { name, { h / 360, s / 100, v / 100 } })
	end
	_G.actor = { registeredByID = { goon = goonClass } }
	local oldSkinID = zt.skinID
	zt.skinID = { normal = nil, sprinter = nil, tank = nil, crawler = nil }
	local ok, err = pcall(function()
		T.assertTrue(zt.registerSkins(), 'registerSkins doit réussir avec l API goon')
		-- 1 teinte vanilla déjà présente → le 1er enregistrement custom prend l'index 2.
		T.assertEqual(zt.skinID.normal, 2, 'skinID.normal doit pointer sur la 1re teinte custom')
		T.assertTrue(zt.skinID.sprinter ~= nil and zt.skinID.tank ~= nil
			and zt.skinID.spitter ~= nil and zt.skinID.exploder ~= nil
			and zt.skinID.screamer ~= nil,
			'toutes les catégories doivent être enregistrées')
		-- applySkin appelle setSkinColor avec le bon id.
		local applied = nil
		local npc = { setSkinColor = function(self, id) applied = id end }
		T.assertTrue(zt.applySkin(npc, 'normal'))
		T.assertEqual(applied, zt.skinID.normal, 'applySkin doit passer le skinID de la catégorie')
		-- La couleur stockée est bien le HSV normalisé de la catégorie.
		local stored = goonClass.skinColors[zt.skinID.normal]
		local def = zt.SKIN_COLORS and zt.SKIN_COLORS.normal
		if def then
			T.assertEqual(stored[1], def[1], 'nom de la teinte')
			T.assertEqual(stored[2][1], def[2] / 360, 'teinte h normalisée /360')
			T.assertEqual(stored[2][2], def[3] / 100, 'saturation normalisée /100')
			T.assertEqual(stored[2][3], def[4] / 100, 'valeur normalisée /100')
		end
	end)
	zt.skinID = oldSkinID
	restoreGlobals(saved)
	if not ok then error(err) end
end)

T.test('registerSkins : repli gracieux si API absente ou insertion silencieuse', function()
	local saved = saveGlobals({ 'actor' })
	local oldSkinID = zt.skinID
	local ok, err = pcall(function()
		-- Cas 1 : classe goon présente mais SANS registerSkinColor → false, pas de skinID.
		_G.actor = { registeredByID = { goon = { skinColors = {} } } }
		zt.skinID = { normal = nil, sprinter = nil, tank = nil }
		T.assertFalse(zt.registerSkins(), 'API absente → registerSkins doit retourner false')
		T.assertEqual(zt.skinID.normal, nil, 'aucun skinID ne doit être fixé si API absente')

		-- Cas 2 : registerSkinColor présent mais n'insère RIEN (échec silencieux).
		local goonClass = { skinColors = { { 'vanilla', { 0, 0, 0 } } } }
		function goonClass.registerSkinColor(name, h, s, v) end -- no-op silencieux
		_G.actor = { registeredByID = { goon = goonClass } }
		zt.skinID = { normal = nil, sprinter = nil, tank = nil }
		T.assertFalse(zt.registerSkins(), 'insertion silencieuse → false (garde avant/après)')
		T.assertEqual(zt.skinID.normal, nil,
			'skinID ne doit pas pointer sur une couleur existante si rien ne fut inséré')
		T.assertEqual(#goonClass.skinColors, 1, 'la table skinColors ne doit pas avoir grandi')
	end)
	zt.skinID = oldSkinID
	restoreGlobals(saved)
	if not ok then error(err) end
end)

T.test('pas de spam : voie par-spawn sans ré-enregistrement, registerSkins idempotent', function()
	-- Garantit que applyVisual (appelé à CHAQUE spawn) ne ré-enregistre aucune teinte
	-- et ne journalise rien, et que registerSkins (boot) ne crée pas de doublon si
	-- rappelé. C'est la propriété « pas de spam HUD/log » mesurable.
	local saved = saveGlobals({ 'actor' })
	local goonClass = { skinColors = { { 'vanilla', { 0, 0, 0 } } } }
	local regCalls = 0
	function goonClass.registerSkinColor(name, h, s, v)
		regCalls = regCalls + 1
		table.insert(goonClass.skinColors, { name, { h / 360, s / 100, v / 100 } })
	end
	_G.actor = { registeredByID = { goon = goonClass } }
	local oldSkinID = zt.skinID
	local oldFlag = zt.useCustomSprites
	zt.skinID = { normal = nil, sprinter = nil, tank = nil }
	zt.useCustomSprites = false -- voie par défaut (teinte)
	local ok, err = pcall(function()
		T.assertTrue(zt.registerSkins())
		local colsAfterBoot = #goonClass.skinColors
		local regAfterBoot = regCalls
		T.assertTrue(colsAfterBoot > 1, 'des teintes ont été enregistrées au boot')
		-- Simule 50 spawns : applyVisual ne doit RIEN ré-enregistrer.
		for _ = 1, 50 do
			local npc = { setSkinColor = function(self, id) end }
			zt.applyVisual(npc, 'normal')
		end
		T.assertEqual(#goonClass.skinColors, colsAfterBoot,
			'applyVisual (par spawn) ne doit pas ré-enregistrer de teinte')
		T.assertEqual(regCalls, regAfterBoot,
			'registerSkinColor ne doit pas être rappelée à chaque spawn')
		-- registerSkins idempotent : un 2e appel ne crée aucun doublon.
		zt.registerSkins()
		T.assertEqual(#goonClass.skinColors, colsAfterBoot,
			'registerSkins idempotent : pas de teinte en double')
		T.assertEqual(regCalls, regAfterBoot,
			'registerSkins ne rappelle pas registerSkinColor si déjà enregistré')
	end)
	zt.skinID = oldSkinID
	zt.useCustomSprites = oldFlag
	restoreGlobals(saved)
	if not ok then error(err) end
end)

T.test('applyVisual custom (opt-in) : setAnimVariant primaire, teinte en repli', function()
	local oldStatus = zt.spriteStatus
	local oldSkinID = zt.skinID
	zt.spriteStatus = { normal = true, sprinter = false, tank = false }
	zt.skinID = { normal = 7, sprinter = nil, tank = nil }
	local variant, skin = nil, nil
	local npc = {
		setAnimVariant = function(self, name) variant = name end,
		setSkinColor = function(self, id) skin = id end,
	}
	withCustomSprites(true, function()
		local ok, err = pcall(function()
			T.assertTrue(zt.applyVisual(npc, 'normal'))
			T.assertEqual(variant, 'ds_zombie_normal')
			T.assertEqual(skin, nil, 'pas de HSV par-dessus une variation réussie')
			zt.spriteStatus.normal = false
			T.assertTrue(zt.applyVisual(npc, 'normal'))
			T.assertEqual(skin, 7, 'le repli HSV reste disponible si la variation échoue')
		end)
		if not ok then error(err) end
	end)
	zt.spriteStatus = oldStatus
	zt.skinID = oldSkinID
end)

-- ---------------------------------------------------------------------------
-- Variante rampante (crawler) : repartition DETERMINISTE via variantFor.
-- ---------------------------------------------------------------------------

local function withCrawlerConfig(status, everyN, fn)
	local oldStatus = zt.spriteStatus
	local oldEveryN = zt.crawlerEveryN
	zt.spriteStatus = status
	zt.crawlerEveryN = everyN
	zt.resetVariantSeq()
	local ok, err = pcall(fn)
	zt.spriteStatus = oldStatus
	zt.crawlerEveryN = oldEveryN
	zt.resetVariantSeq()
	if not ok then error(err) end
end

T.test('variantFor : 1 zombie normal sur N rampe, de facon deterministe', function()
	withCrawlerConfig({ normal = true, crawler = true }, 4, function()
		local got = {}
		for _ = 1, 8 do
			got[#got + 1] = zt.variantFor({}, 'normal')
		end
		T.assertTableEqual(got, { 'normal', 'normal', 'normal', 'crawler',
			'normal', 'normal', 'normal', 'crawler' })
	end)
end)

T.test('variantFor memoise par instance sans faire avancer le compteur', function()
	withCrawlerConfig({ normal = true, crawler = true }, 2, function()
		local npcA = {}
		T.assertEqual(zt.variantFor(npcA, 'normal'), 'normal') -- seq 1
		T.assertEqual(zt.variantFor(npcA, 'normal'), 'normal', 'memoise')
		T.assertEqual(zt.variantFor(npcA, 'normal'), 'normal', 'toujours memoise')
		local npcB = {}
		T.assertEqual(zt.variantFor(npcB, 'normal'), 'crawler', 'seq 2 -> crawler')
		T.assertEqual(zt.variantFor(npcA, 'normal'), 'normal',
			'npcA ne doit pas avoir bascule en crawler')
	end)
end)

T.test('variantFor : sprinter/tank gardent leur variante sans consommer le compteur', function()
	withCrawlerConfig({ normal = true, crawler = true }, 1, function()
		T.assertEqual(zt.variantFor({}, 'sprinter'), 'sprinter')
		T.assertEqual(zt.variantFor({}, 'tank'), 'tank')
		-- everyN=1 : le PREMIER normal doit etre crawler, preuve que sprinter/
		-- tank n'ont pas avance le compteur.
		T.assertEqual(zt.variantFor({}, 'normal'), 'crawler')
	end)
end)

T.test('variantFor : repli sur normal si la sheet crawler est absente', function()
	withCrawlerConfig({ normal = true, crawler = false }, 1, function()
		T.assertEqual(zt.variantFor({}, 'normal'), 'normal')
		T.assertEqual(zt.variantFor({}, 'normal'), 'normal')
	end)
end)

T.test('variantFor sans instance retourne normal (ne fait pas avancer le compteur)', function()
	withCrawlerConfig({ normal = true, crawler = true }, 1, function()
		T.assertEqual(zt.variantFor(nil, 'normal'), 'normal')
		T.assertEqual(zt.variantFor(nil, 'normal'), 'normal')
		-- le compteur n'a pas avance : le premier vrai normal est crawler (N=1)
		T.assertEqual(zt.variantFor({}, 'normal'), 'crawler')
	end)
end)

T.test('applyVisual assigne la variante rampante aux zombies designes', function()
	local oldStatus = zt.spriteStatus
	local oldSkinID = zt.skinID
	local oldEveryN = zt.crawlerEveryN
	local oldUCS = zt.useCustomSprites
	zt.spriteStatus = { normal = true, crawler = true }
	zt.skinID = { normal = 7 }
	zt.crawlerEveryN = 2
	zt.useCustomSprites = true -- voie custom pour tester la variante rampante
	zt.resetVariantSeq()
	local function mockNpc()
		return {
			setAnimVariant = function(self, name) self.variant = name end,
			setSkinColor = function(self, id) self.skin = id end,
		}
	end
	local ok, err = pcall(function()
		local npcA, npcB = mockNpc(), mockNpc()
		T.assertTrue(zt.applyVisual(npcA, 'normal'))
		T.assertEqual(npcA.variant, 'ds_zombie_normal', 'seq 1 -> normal')
		T.assertEqual(npcA.skin, nil)
		T.assertTrue(zt.applyVisual(npcB, 'normal'))
		T.assertEqual(npcB.variant, 'ds_zombie_crawler', 'seq 2 -> crawler')
		T.assertEqual(npcB.skin, nil, 'pas de HSV par-dessus une variation')
	end)
	zt.spriteStatus = oldStatus
	zt.skinID = oldSkinID
	zt.crawlerEveryN = oldEveryN
	zt.useCustomSprites = oldUCS
	zt.resetVariantSeq()
	if not ok then error(err) end
end)

T.test('applyVisual : repli crawler -> variante de base -> teinte HSV', function()
	local oldStatus = zt.spriteStatus
	local oldSkinID = zt.skinID
	local oldEveryN = zt.crawlerEveryN
	local oldUCS = zt.useCustomSprites
	zt.spriteStatus = { normal = true, crawler = true }
	zt.skinID = { normal = 7 }
	zt.crawlerEveryN = 1 -- le premier normal est crawler
	zt.useCustomSprites = true -- voie custom
	zt.resetVariantSeq()
	local ok, err = pcall(function()
		-- setAnimVariant echoue pour crawler mais reussit pour normal.
		local npc = {
			setAnimVariant = function(self, name)
				if name == 'ds_zombie_crawler' then error('crawler indispo') end
				self.variant = name
			end,
			setSkinColor = function(self, id) self.skin = id end,
		}
		T.assertTrue(zt.applyVisual(npc, 'normal'))
		T.assertEqual(npc.variant, 'ds_zombie_normal',
			'repli sur la variante de base quand crawler echoue')
		T.assertEqual(npc.skin, nil)
		-- Si TOUTES les variations echouent, repli sur la teinte HSV.
		local npc2 = {
			setAnimVariant = function() error('aucune variation') end,
			setSkinColor = function(self, id) self.skin = id end,
		}
		T.assertTrue(zt.applyVisual(npc2, 'normal'))
		T.assertEqual(npc2.skin, 7, 'repli HSV en dernier ressort')
	end)
	zt.spriteStatus = oldStatus
	zt.skinID = oldSkinID
	zt.crawlerEveryN = oldEveryN
	zt.useCustomSprites = oldUCS
	zt.resetVariantSeq()
	if not ok then error(err) end
end)

T.test('applyBehavior : jamais de coup de pied, les portes sont frappées avec les bras', function()
	local played = {}
	local class = { unarmedMeleeAnimations = { 21, 22 }, getState = function() return nil end,
		setAnimation = function(_, anim, speed, kind, reset) played[#played + 1] = { anim, speed, kind, reset } return 'couches' end }
	class.__index = class
	local function new() return setmetatable({ avatar = { ANIM_KICK_DOOR = 9 } }, class) end
	local npc, human = new(), new()
	zt.applyBehavior(npc, 'normal')
	zt.applyBehavior(npc, 'normal') -- une seule fois, même après une reconversion
	T.assertEqual(npc:setAnimation(9, 1.6, 'once', true), 'couches')
	npc:setAnimation(9, 1.6, 'once', true)
	npc:setAnimation(5, 1, 'loop')
	T.assertEqual(played[1][1], 22)
	T.assertEqual(played[2][1], 21)
	T.assertEqual(played[1][2], 1.6)
	T.assertEqual(played[1][4], true)
	T.assertEqual(played[3][1], 5, 'les autres gestes ne changent pas')
	T.assertEqual(#played, 3)
	human:setAnimation(9)
	T.assertEqual(played[4][1], 9, 'les humains du jeu gardent leur geste')
end)

T.test('applyBehavior : un zombie ne ramasse jamais une arme à son réveil', function()
	local npc = {
		grabNearbyWeapon = function() error('ramassage vanilla appelé') end,
		attemptFindNearbyWeapon = function() return { 'arme' } end,
	}
	T.assertTrue(zt.applyBehavior(npc, 'normal'))
	T.assertEqual(npc:grabNearbyWeapon(120), false)
	T.assertEqual(npc:attemptFindNearbyWeapon(120), nil)
end)

local function lookNPC()
	local npc = { animVar = 'ds_zombie_tank', applied = 0, removed = 0, unarmed = 0 }
	function npc:setAnimVariant(v) self.animVar = v; self.applied = self.applied + 1 end
	function npc:removeWeapon() self.weapon = nil; self.removed = self.removed + 1 end
	function npc:verifyUnarmed() self.unarmed = self.unarmed + 1 end
	return npc
end

local function withTankSprites(fn)
	local oldStatus = zt.spriteStatus
	zt.spriteStatus = { normal = true, tank = true }
	local ok, err = pcall(withCustomSprites, true, fn)
	zt.spriteStatus = oldStatus
	if not ok then error(err) end
end

T.test('maintainLook : arme et apparence humaine corrigées, sinon aucun appel', function()
	withTankSprites(function()
		local npc = lookNPC()
		T.assertTrue(zt.maintainLook(npc, 'tank'))
		T.assertEqual(npc.applied + npc.removed, 0, 'rien à faire : aucun appel moteur')
		npc.weapon, npc.animVar = {}, 'bandit3'
		T.assertTrue(zt.maintainLook(npc, 'tank'))
		T.assertEqual(npc.weapon, nil)
		T.assertEqual(npc.unarmed, 1, 'les animations repassent à mains nues')
		T.assertEqual(npc.animVar, 'ds_zombie_tank')
		-- un cadavre garde ce qu'il a
		npc.animVar, npc.isDead = 'bandit3', function() return true end
		zt.maintainLook(npc, 'tank')
		T.assertEqual(npc.animVar, 'bandit3')
	end)
end)

T.test('maintainLook : abandonne après cinq refus du moteur', function()
	withTankSprites(function()
		local npc = lookNPC()
		npc.animVar = 'bandit1'
		function npc:setAnimVariant() self.applied = self.applied + 1 end
		for _ = 1, 9 do T.assertFalse(zt.maintainLook(npc, 'tank')) end
		T.assertEqual(npc.applied, 5)
	end)
end)

T.test('verifyVisual : la variante mémorisée ne vaut que pour la classe normal', function()
	withTankSprites(function()
		local npc = lookNPC()
		npc.__dsVariant = 'normal'
		T.assertTrue(zt.verifyVisual(npc, 'tank'))
		T.assertFalse(zt.verifyVisual(npc, 'normal'))
	end)
end)

-- items/flashlight.lua : handleState allume la lampe quand canTurnOn() l'accepte.
local function fakeFlashlight(used)
	local light = { FLASHLIGHT = true, used = used or false, offCalls = 0 }
	function light:canTurnOn() return true end
	function light:turnOn() self.used = true end
	function light:turnOff()
		if not self.used then return end
		self.used = false
		self.offCalls = self.offCalls + 1
	end
	function light:handleState()
		if not self.used and self:canTurnOn() then self:turnOn() end
	end
	return light
end

T.test('un zombie eteint sa lampe torche et ne la rallume pas', function()
	local npc = { flashlight = fakeFlashlight(true) }
	zt.applyBehavior(npc, 'normal')
	T.assertFalse(npc.flashlight.used)
	npc.flashlight:handleState()
	T.assertFalse(npc.flashlight.used, 'rallumee dans le noir')
	T.assertEqual(npc.flashlight.offCalls, 1)
end)

T.test('lampe recreee au redemarrage : eteinte par maintainLook', function()
	local npc = { flashlight = fakeFlashlight(false) }
	zt.applyBehavior(npc, 'normal')
	npc.flashlight = fakeFlashlight(true)
	zt.maintainLook(npc, 'normal')
	T.assertFalse(npc.flashlight.used)
	npc.flashlight:handleState()
	T.assertFalse(npc.flashlight.used)
end)

T.test('lampe jamais utilisee : trouvee dans les objets, les autres sont intacts', function()
	local light = fakeFlashlight(false)
	local radio = { used = true, canTurnOn = function() return true end }
	local npc = { items = { radio, light } }
	T.assertTrue(zt.applyBehavior(npc, 'normal'))
	light:handleState()
	T.assertFalse(light.used)
	T.assertTrue(radio.used)
	T.assertTrue(radio.canTurnOn())
end)

T.test('lampe : sans objet ou en erreur, la conversion continue', function()
	T.assertFalse(zt.disableFlashlight({}))
	T.assertFalse(zt.disableFlashlight(nil))
	local light = fakeFlashlight(true)
	light.turnOff = function() error('boum') end
	T.assertTrue(zt.applyBehavior({ flashlight = light }, 'normal'))
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
