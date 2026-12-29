-- DEAD SIGNAL — categories de zombies et integration visuelle/comportementale.
--
-- Les six classes (normal, sprinter, tank, spitter, exploder, screamer) héritent du
-- vrai acteur `goon` (IA, pathfinding, physique).
-- Les statistiques et protections sont appliquées sur les instances ou sur des
-- copies de tables ; les enregistrements additifs (classes, variations, sang)
-- n'écrasent aucune configuration vanilla existante.
local zombie_types = {}

local config = require('scripts/config')
local asset_paths = require('scripts/asset_paths')
local zombie_painter = require('scripts/zombie_painter')
-- Journal du mod (bufferisé + horodaté dans log.buffer, canal fichier/debug).
-- N'ÉCRIT JAMAIS sur le HUD : seul hud.message (controller.lua, derrière
-- config.debug) affiche à l'écran. Repli sur print si le module est absent,
-- protégé pour ne jamais faire échouer le chargement du module.
local log = nil
pcall(function() log = require('scripts/log') end)

zombie_types.modDirectory = nil

--- Memorise le dossier lu via maps:getData pendant le boot. Appele uniquement
-- lors de l'activation du mutator, avant tout parsing de spritesheet.
function zombie_types.setModDirectory(directory)
	zombie_types.modDirectory = directory
end

local function assetPath(path)
	return asset_paths.resolve(zombie_types.modDirectory, path)
end

-- Log boot/enregistrement uniquement (jamais par frame ni par spawn) : au plus
-- quelques lignes à l'activation du mutator → aucun spam. Via log.write (buffer
-- log.buffer consultable par le debug HUD) si dispo, sinon print (avalé par le
-- sandbox MODENV). Dans les DEUX cas rien n'atteint le HUD.
local function dlog(msg)
	if log and log.write then
		pcall(log.write, msg) -- log.write préfixe '[DS]' + horodate + bufferise
	elseif print then
		pcall(print, '[DS] ' .. tostring(msg))
	end
end

-- IDs de teinte de peau enregistrés sur la classe goon (les couleurs vanilla
-- occupent les IDs 1-5). Le repli HSV reste utile si une spritesheet ne peut
-- pas être chargée par le moteur.
zombie_types.skinID = { normal = nil, sprinter = nil, tank = nil, spitter = nil }
-- crawler est une VARIANTE VISUELLE de 'normal' (même classe, même peau) : pas
-- de skin dédié. DÉSACTIVÉE depuis le 2026-12-24 : la sheet crawler legacy
-- (art de l'approche full-body abandonnée) est retirée du contrat ; un vrai
-- rampant exige un travail IA/state-machine (anims prone + jambes masquées),
-- pas seulement des frames. spriteStatus.crawler reste false en pratique.
-- spriteStatus suit les sheets réellement enregistrées.
zombie_types.spriteStatus = { normal = false, sprinter = false, tank = false,
	spitter = false, crawler = false }
zombie_types.spritesRegistered = false
zombie_types.bloodTypeID = 'ds_green_blood'
-- variétés : trois formes de flaque et deux traînées (images ds_blood_*, tools/zombie_sprites.py)
zombie_types.poolIDs = { 'ds_green_blood', 'ds_green_blood_b', 'ds_green_blood_c' }
zombie_types.trailIDs = { 'ds_green_trail', 'ds_green_drag' }
zombie_types.dripID = 'ds_green_drip' -- ce qu'un infecté sème en marchant : quelques gouttes

local BLOOD_SHAPES = {
	ds_green_blood = 'ds_blood_green_', ds_green_blood_b = 'ds_blood_b_',
	ds_green_blood_c = 'ds_blood_c_', ds_green_trail = 'ds_blood_trail_',
	ds_green_drag = 'ds_blood_drag_', ds_green_drip = 'ds_blood_drip_',
}

--- La flaque à poser pour ce qu'on demande : une traînée reste une traînée.
function zombie_types.poolType(requested)
	if requested == zombie_types.dripID then return requested end
	local list = (requested == 'ds_green_trail' or requested == 'ds_green_drag') and zombie_types.trailIDs
		or zombie_types.poolIDs
	return list[math.random(#list)]
end
zombie_types.bloodRegistered = false
zombie_types.expLevelID = nil

-- APPROCHE VISUELLE ACTIVE : planches PEINTES EN MÉMOIRE au chargement. Le mod
-- ne livre que des planches vides et leur mise en page .txt ;
-- scripts/zombie_painter.lua lit chez le joueur les frames player_* et bandit1_*
-- du jeu, les recolore, donne à chaque classe sa SILHOUETTE et sa clarté (la
-- vision nocturne supprime la teinte, voir RENDER_SCALE), puis remplit la
-- texture vide. Comme les dimensions et les ancres sont celles du vanilla, le
-- moteur rotate TORSO et LEGS exactement comme sur ses propres frames : pas de
-- membres dissociés.
--
-- Repli si l'enregistrement des sheets échoue : humanoïdes VANILLA teintés
-- via goon.registerSkinColor + npc:setSkinColor (voie ci-dessous). LIMITES
-- RÉELLES de cette voie teinte (shader actor_hueshift.lua.txt) : setSkinColor
-- ne recolore QUE les pixels dont hue/sat correspondent à une carnation de
-- référence (tan rgb(196,158,115) à ±0.3/0.45±0.1 ; ton sombre rgb(97,44,68)
-- à ±0.1) — vêtements et silhouette restent vanilla, d'où des SKIN_COLORS
-- franches en repli. Mettre ce flag à false force le repli teinte.
zombie_types.useCustomSprites = true

-- CRAWLER (rampant) — POURQUOI IL RESTE DÉSACTIVÉ (investigation sur les sources
-- moteur _reference/api_dump, round4). Un rampant lisible exige DEUX choses que ce
-- module (enregistrement visuel + applyVisual) ne peut pas faire seul :
--   (a) JOUER une animation prone/crawl. Les anims prone vanilla sont enregistrées
--       sur la section TORSO SEULE via actor.genericRegisterActorAnimation(animID,
--       playerAvatar.SECTIONS.TORSO, nbFrames, 'prefix_', ...) — voir
--       game/player/animations/prone.lua et game/actors/animations/goon_knockdowns.lua.
--   (b) SUPPRIMER les jambes. Mécanismes observés : actor.makeAnimDisableLegs(...)
--       à l'enregistrement (ajoute playerAvatar.SECTIONS.LEGS à la liste
--       disableLayer d'une layer-collection, actor_animation_setup.lua) et/ou
--       npc.avatar:setSectionState(playerAvatar.SECTIONS.LEGS, ...) à l'exécution —
--       appelé par la STATE MACHINE du goon (onHitTaser, handleKnockoutAnimation
--       dans game/actors/goon.lua), pas par un module visuel.
-- Or applyVisual ne dispose que de setSkinColor / setAnimVariant : setAnimVariant
-- échange les frames de TOUTES les anims mais ne change NI l'état d'animation NI la
-- suppression des jambes (jambes dessinées ssi sectionStates[LEGS] truthy, avec
-- rotation indépendante getDrawVelocityAngle()-90 vs torse getAngleRotation() —
-- player_avatar.draw). Aucune variation vanilla prone n'existe (toutes debout ; la
-- sheet goons ne contient que des frames death one-shot). Un crawler « single-layer »
-- via setAnimVariant (jambes transparent) resterait à DEVINER (ancrage/offset prone,
-- ombre et collision restées debout, écrasement par la state machine, couverture de
-- toutes les anims) → non implémenté.
-- POUR UN VRAI CRAWLER : côté IA/state (controller.lua / horde_ai.lua / zombie_ai.lua,
-- hors de ce module), enregistrer une anim prone TORSO-only + makeAnimDisableLegs,
-- puis dans l'état de rampage jouer cette anim ET appeler setSectionState(LEGS, ...).
-- Ce module fournirait alors seulement les frames/teinte. En l'état, le crawler custom
-- (variante 'crawler', variantFor) demeure dormant tant que useCustomSprites=false.

-- Teintes HSV (h:0-360, s:0-100, v:0-100) enregistrées via goon.registerSkinColor
-- (goon.lua child548 : appel DOT (nom,h,s,v), insère {nom,{h/360,s/100,v/100}}
-- dans goon.skinColors ; vanilla en enregistre 5, IDs 1-5, nos IDs sont 6+).
-- Sémantique shader (actor_hueshift.lua) : hue des pixels « peau » REMPLACÉ par
-- h/360, saturation/valeur MULTIPLIÉES par s/100 et v/100 (×boost luminosité ≤2).
-- Les valeurs doivent donc être FRANCES pour rester lisibles à distance de jeu :
-- l'ancienne pallidité (s=12..40) était quasi invisible sur un visage déjà sombre.
-- skip = r+g+b == 0 désactive le shader (défaut vanilla (0,0,0)) : nos sommes
-- h/360+s/100+v/100 sont toutes > 1, donc toujours actives.
local SKIN_COLORS = {
	normal   = { 'DS Zombie Normal',   105, 75, 55 }, -- vert maladif, visage mi-sombre
	sprinter = { 'DS Zombie Sprinter',  55, 65, 85 }, -- jaune maladif vif (frais, rapide)
	tank     = { 'DS Zombie Tank',     140, 90, 35 }, -- vert profond très sombre (masse)
	spitter  = { 'DS Zombie Spitter',   80, 95, 100 }, -- vert acide vif (cracheur)
	exploder = { 'DS Zombie Exploder',  18, 95, 90 }, -- orange brûlé (explosif)
	screamer = { 'DS Zombie Screamer', 345, 55, 95 }, -- rose livide (hurleur)
}
-- Exposée pour inspection console / tests (vérification de la normalisation HSV).
zombie_types.SKIN_COLORS = SKIN_COLORS

local CATEGORIES = { 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }

-- Échelle de rendu par classe : la TAILLE est, avec la silhouette et la clarté,
-- ce qui reste lisible en vision nocturne. Doit rester égale à RENDER_SCALE de
-- tools/zombie_sprites.py (mesures de lisibilité ; recoupé par test).
-- PREUVES (_reference/api_dump) :
--   avatar:setRenderScale(x, y) pose rScaleX/rScaleY (game/visual/avatar.lua.txt
--   child48 l.1341-1348) et rééchelonne les anims courantes
--   (game/player/player_avatar.lua.txt child42 l.1402-1425) ; chaque nouvelle
--   anim relit rScaleX/rScaleY (l.927-1009) ; torse et jambes sont dessinés au
--   même point, chacun autour de son ancre : ils restent alignés.
-- PUREMENT VISUEL : hitbox, collisions et portée de mêlée ne changent pas.
zombie_types.RENDER_SCALE = { normal = 1, sprinter = 0.92, tank = 1.35, spitter = 1.08,
	exploder = 1.18, screamer = 1 }

-- Sheets de sprites à enregistrer, mappées sur le vrai mechanism
-- registerGoonVariation + setAnimVariant ; ce ne sont PAS des classes acteur
-- supplémentaires. 2026-12-24 : 'crawler' RETIRÉ de la liste (variante
-- dormante, voir spriteStatus) — sa sheet legacy ne respecte plus le contrat
-- dérivé vanilla et est préservée hors du mod (diagnostics/legacy_crawler_preserved/).
-- 'soldier' n'est pas une classe : c'est l'allure des zombies classiques militaires
-- d'ANTIDOTE (npc.__dsSoldier, posé par antidote.markSoldier).
local SPRITE_VARIANTS = { 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer',
	'soldier', 'boss_couveuse', 'boss_blinde', 'boss_ecorche' }

-- Un boss (npc.__dsBoss, posé par scripts/boss.lua) a sa planche et sa taille.
local function scaleFor(npc, category)
	local boss = npc and npc.__dsBoss
	if boss then
		local def = require('scripts/boss_data').byID[boss]
		if def then return def.scale end
	end
	return zombie_types.RENDER_SCALE[category or 'normal'] or 1
end

-- Proportion déterministe de zombies 'normal' qui rampent : 1 sur N (compteur
-- de spawn, PAS de hasard → reproductible et testable). Mémoïsé par instance
-- dans npc.__dsVariant pour qu'un même zombie garde sa variante à chaque
-- applyVisual. Modifiable pour les tests ; repli gracieux si la sheet crawler
-- n'a pas pu être enregistrée (spriteStatus.crawler false).
zombie_types.crawlerEveryN = 4
local crawlerSeq = 0

--- Réinitialise le compteur de variantes (utilisé par les tests).
function zombie_types.resetVariantSeq()
	crawlerSeq = 0
end

-- Niveau d'expérience additif, hérité de GREEN pour conserver toutes les
-- valeurs non liées à la peur. Il est enregistré seulement à l'activation du
-- mutator ; les niveaux vanilla ne sont jamais écrasés.
local DS_EXP_CONFIG = {
	displayed = false,
	runAwayBase = 0,
	runAwayChanceIncrease = 0,
	confidenceRunAway = 0,
	fearFromDamage = 0,
	fearDeath = 0,
	fearToMaxScalar = 0,
	fearBulletLand = 0,
	fearBulletFlyby = 0,
	startleDuration = 0,
	startleRange = 0,
	deathCoverChance = 0,
	combatStartle = { minSightTime = math.huge, minDist = 0, startleDist = 0 },
}

local function copyTable(value, seen)
	if type(value) ~= 'table' then return value end
	seen = seen or {}
	if seen[value] then return seen[value] end
	local result = {}
	seen[value] = result
	for k, v in pairs(value) do
		result[copyTable(k, seen)] = copyTable(v, seen)
	end
	-- Conserver mtindex/__index : getReactionTimeConfig et l'héritage des
	-- configurations d'expérience en dépendent. La métatable reste partagée
	-- en lecture, seule la table de configuration est copiée.
	local mt = getmetatable(value)
	if type(mt) == 'table' then setmetatable(result, mt) end
	return result
end

--- Enregistre les teintes de peau des categories sur la classe goon.
-- API observée dans les mods et le bytecode : registerSkinColor(nom, h, s, v)
-- en appel DOT, puis npc:setSkinColor(id) sur l'instance.
function zombie_types.registerSkins()
	local goonClass = actor and actor.registeredByID and actor.registeredByID['goon']
	if not (goonClass and goonClass.registerSkinColor and goonClass.skinColors) then
		dlog('teinte HSV INDISPONIBLE (goon.registerSkinColor/skinColors absents) — zombies vanilla non teintés')
		return false
	end
	local registered = 0
	for _, category in ipairs(CATEGORIES) do
		local def = SKIN_COLORS[category]
		if not zombie_types.skinID[category] then
			-- On vérifie que l'insertion a réellement eu lieu (avant/après),
			-- pas seulement que l'appel n'a pas levé d'erreur.
			local before = #goonClass.skinColors
			local ok = pcall(function()
				goonClass.registerSkinColor(def[1], def[2], def[3], def[4])
			end)
			local after = #goonClass.skinColors
			if ok and after > before then
				zombie_types.skinID[category] = after
				registered = registered + 1
			else
				dlog('échec teinte ' .. category .. ' (ok=' .. tostring(ok)
					.. ', skinColors ' .. before .. '->' .. after .. ')')
			end
		end
	end
	dlog('teintes HSV : normal=' .. tostring(zombie_types.skinID.normal)
		.. ' sprinter=' .. tostring(zombie_types.skinID.sprinter)
		.. ' tank=' .. tostring(zombie_types.skinID.tank)
		.. ' spitter=' .. tostring(zombie_types.skinID.spitter)
		.. ' exploder=' .. tostring(zombie_types.skinID.exploder)
		.. ' screamer=' .. tostring(zombie_types.skinID.screamer)
		.. ' (' .. registered .. ' enregistrée(s))')
	return registered > 0 or zombie_types.skinID.normal ~= nil
end

--- Ajoute le niveau DS_ZOMBIE sans modifier les configurations GREEN/PLAYER.
-- addExperienceLevel(id, cfg, inheritEnum) est un appel DOT prouvé par goon.lua.
function zombie_types.registerExperienceLevel()
	if zombie_types.expLevelID ~= nil then return true end
	local goonClass = actor and actor.registeredByID and actor.registeredByID['goon']
	if not (goonClass and goonClass.addExperienceLevel
		and goonClass.EXPERIENCE_LEVELS and goonClass.EXPERIENCE_CONFIG) then
		return false
	end
	local ok = pcall(function()
		if goonClass.EXPERIENCE_LEVELS.DS_ZOMBIE == nil then
			goonClass.addExperienceLevel('DS_ZOMBIE', copyTable(DS_EXP_CONFIG),
				goonClass.EXPERIENCE_LEVELS.GREEN)
		end
	end)
	if ok and goonClass.EXPERIENCE_LEVELS.DS_ZOMBIE ~= nil then
		zombie_types.expLevelID = goonClass.EXPERIENCE_LEVELS.DS_ZOMBIE
		return true
	end
	dlog('niveau DS_ZOMBIE non enregistré ; repli sur copie expConfig')
	return false
end

--- Applique le niveau additif avant les stats de spawn. setExperienceLevel
-- recalculate aussi les expConfig mis en cache dans chaque état du goon.
function zombie_types.applyExperienceLevel(npc)
	if not npc then return false end
	local ok = false
	if zombie_types.expLevelID ~= nil and npc.setExperienceLevel then
		ok = pcall(function() npc:setExperienceLevel(zombie_types.expLevelID) end)
	end
	-- Même si le niveau additif est indisponible, la copie ci-dessous couvre
	-- l'acteur ET les états (les lectures de fuite sont dans les deux).
	return zombie_types.applyAntiFlee(npc) or ok
end

--- Charge les sprites et déclare les variations uniquement quand le runtime
-- du mutator est actif. Les appels et l'ordre reproduisent le mod Workshop
-- 3528994644 (parse -> registerActorSpritesheet -> registerGoonVariation).
-- Le PNG livré est transparent : chaque planche est d'abord peinte en mémoire,
-- puis versée dans la texture que le jeu vient de charger. Si une étape échoue
-- (planche du jeu absente ou changée, API absente), la variation n'est PAS
-- enregistrée : le repli est la teinte HSV, jamais un zombie invisible.
function zombie_types.registerSprites()
	-- Accès globals directs : dans le sandbox du jeu ils résolvent MODENV ;
	-- rawget(_G, ...) ne serait pas fiable dans tous les chargeurs.
	local parser = spritesheetParser
	local renderAPI = render
	local actorAPI = actor
	local quadLoaderAPI = quadLoader
	local registeredAPI = registered
	local loveAPI = love
	if not (parser and parser.parse and renderAPI and renderAPI.registerActorSpritesheet
		and actorAPI and actorAPI.registerGoonVariation
		and quadLoaderAPI and quadLoaderAPI.allQuads
		and registeredAPI and registeredAPI.animationImages
		and loveAPI and loveAPI.image and loveAPI.image.newImageData) then
		dlog('sprites zombie non enregistrés : API sprites incomplète (repli HSV)')
		return false
	end

	local function quadExists(name)
		local ok, result = pcall(function()
			if quadLoaderAPI.getQuadStructure then
				local structure = quadLoaderAPI:getQuadStructure(name)
				-- getQuadStructure peut renvoyer une table de metadonnees sans
				-- quad : ce n'est pas une frame utilisable par le moteur.
				return structure and structure.quad ~= nil and structure.quad or nil
			end
			return quadLoaderAPI:load(name)
		end)
		return ok and result ~= nil
	end

	-- setupQuadVariants réécrit image.baseSpriteName en retirant le préfixe
	-- d'acteur après la PREMIERE variation. Les appels suivants voient donc
	-- `unarmed_idle_` au lieu de `player_unarmed_idle_`. On repère le marqueur
	-- d'animation plutôt qu'un préfixe fixe : les deux formes sont acceptées et
	-- le suffixe conserve son underscore final pour la concaténation des frames.
	-- Les gestes subis (chute, étranglement, assis, réveil, corps porté) en font
	-- partie : non couverts, ils rendaient au zombie son allure humaine.
	local MARKERS = { 'unarmed_', 'legs_', 'death_', 'knockdown_',
		'consciousness_', 'receive_', 'idle_sit_', 'picked_up_' }
	local function animationSuffix(name)
		if type(name) ~= 'string' then return nil end
		for _, marker in ipairs(MARKERS) do
			local first = name:find(marker, 1, true)
			if first then return name:sub(first) end
		end
		return nil
	end

	-- Ne passe à registerGoonVariation que les animations dont TOUTES les
	-- frames custom existent. Sinon la fonction moteur créerait des tableaux
	-- avec des trous nil pour les armes non dessinées, puis planterait au
	-- setupQuadVariants. La liste globale est restaurée dans tous les cas ;
	-- les animations non couvertes retombent sur leurs quads vanilla. Cette
	-- limite concerne notamment les états/armes non dessinés et les préfixes
	-- dont les dimensions partagées ne sont pas compatibles : ne pas les
	-- déclarer comme couvertes dans la documentation.
	local function safeAnimations(variant)
		local safe = {}
		local images = registeredAPI.animationImages
		for _, entry in ipairs(actorAPI.goonAnimations or {}) do
			local animID = entry[1]
			local image = images[animID]
			local baseName = image and image.baseSpriteName
			local suffix = animationSuffix(baseName)
			-- 2026-12-24 (retour utilisateur playtest) : les animations de mort
			-- SONT désormais incluses dans la variation custom. Auparavant elles
			-- étaient exclues car l'ancienne art procédural « full-body » produisait
			-- des corps en planche (playtest death_report.png) — les cadavres
			-- redevenaient des humanoïdes vanilla « normaux ». Les frames de mort
			-- sont maintenant DÉRIVÉES DES FRAMES VANILLA (mêmes dims, mêmes
			-- ancres, recolorées zombie) : elles s'animent comme le vanilla et
			-- gardent l'apparence zombie du cadavre. Le filtre de complétude
			-- ci-dessous reste la seule garde (anims aux frames manquantes =
			-- repli vanilla de l'anim concernée).
			if suffix then
				local customBase = variant .. '_' .. suffix
				local complete = true
				if #image == 1 then
					complete = quadExists(customBase)
				else
					for _, frame in ipairs(image) do
						if type(frame.frameIndex) ~= 'number'
							or not quadExists(customBase .. tostring(frame.frameIndex)) then
							complete = false
							break
						end
					end
				end
				if complete then safe[#safe + 1] = entry end
			end
		end
		return safe
	end

	-- Peinture. Les images source ne sont lues qu'une fois pour les six classes, et
	-- une texture remplie le reste jusqu'à la fermeture du jeu : rien n'est repeint
	-- quand la partie est relancée.
	local quads = quadLoaderAPI.allQuads
	local sources, readError
	local function paintSheet(category)
		if zombie_painter.isFilled(quads, category) then return nil end
		if not sources and not readError then
			local ok, result = pcall(zombie_painter.read, loveAPI, quads)
			if ok then sources = result else readError = result end
		end
		if readError then error(readError, 0) end
		return zombie_painter.sheet(loveAPI, sources, category)
	end
	local function now()
		return loveAPI.timer and loveAPI.timer.getTime and loveAPI.timer.getTime() or 0
	end

	local allOk, started, painted = true, now(), 0
	-- les allures colonisées (champignons) viennent après les planches de base
	local fungus = (require('scripts/config').fungus or {}).zombies ~= false
	zombie_painter.fungus = fungus
	local names = { unpack(SPRITE_VARIANTS) }
	for _, name in ipairs(fungus and zombie_painter.FUNGUS_SHEETS or {}) do names[#names + 1] = name end
	-- les vieux infectés (scripts/elders.lua) : leur chapeau, même sans champignons
	if (require('scripts/config').elders or {}).enabled then names[#names + 1] = zombie_painter.ELDER end
	for _, category in ipairs(names) do
		if not zombie_types.spriteStatus[category] then
			local variant = 'ds_zombie_' .. category
			local base = assetPath('textures/zombies/' .. variant)
			local originalAnimations = actorAPI.goonAnimations
			local ok, err = pcall(function()
				local sheet = paintSheet(category)
				parser:parse(base, nil, nil, 'linear', 'nearest')
				renderAPI:registerActorSpritesheet(base .. '.png')
				if sheet then
					zombie_painter.fill(quads, category, sheet)
					painted = painted + 1
				end
				if not (actorAPI.goonVariationsMap and actorAPI.goonVariationsMap[variant]) then
					local safe = safeAnimations(variant)
					if #safe == 0 then error('aucune frame custom complète') end
					actorAPI.goonAnimations = safe
					actorAPI.registerGoonVariation(variant, variant)
					-- Filet de sécurité : garantir que les JAMBES utilisent AUSSI
					-- cette variation. Sans cela setAnimVariant calcule
					-- legVar = torsoLegVar[var] or defaultLegVar, et defaultLegVar
					-- vaut 'bandit1' → jambes vanilla grises sur un torse custom
					-- (rendu en « segments » déconnectés).
					if actorAPI.torsoLegVar then
						actorAPI.torsoLegVar[variant] = variant
					end
					zombie_types.lastCoverage = zombie_types.lastCoverage or {}
					zombie_types.lastCoverage[variant] = #safe
				end
			end)
			actorAPI.goonAnimations = originalAnimations
			if ok then
				zombie_types.spriteStatus[category] = true
				local cov = (zombie_types.lastCoverage or {})[variant]
				dlog('variation sprite enregistrée : ' .. variant
					.. (cov and (' (' .. cov .. ' anims couvertes, torso+jambes)') or ''))
			else
				-- La variante rampante est optionnelle : son échec ne fait pas
				-- échouer l'enregistrement des classes principales.
				if category ~= 'crawler' and category ~= 'soldier' and category ~= 'elder' and not category:match('^boss_')
					and not category:match('_f%d$') then
					allOk = false
				end
				dlog('ÉCHEC sprites ' .. category .. ' (repli HSV) — cause : ' .. tostring(err))
			end
		end
	end
	if painted > 0 then
		dlog(string.format('%d planches de zombies peintes en %.2f s', painted, now() - started))
	end
	zombie_types.spritesRegistered = zombie_types.spriteStatus.normal
		and zombie_types.spriteStatus.sprinter and zombie_types.spriteStatus.tank
		and zombie_types.spriteStatus.spitter
	return allOk
end

-- Sang vert, au-delà des flaques : gerbe d'impact des balles (wall_impact, lu dans les
-- champs impactEffectBlood[Big] par actor:getImpactEffectType) et débris d'un coup au corps
-- (actor.gibs, découpés par défaut dans les images de sang rouge).
zombie_types.impactType, zombie_types.impactBigType = 'ds_green', 'ds_green_big'

local function registerImpacts()
	local class = objects and objects.registeredByID and objects.registeredByID['wall_impact']
	if not (class and class.addVariant and class.variantsByType) then return false end
	local function add(prefix, kind)
		if class.variantsByType[kind] then return end
		local frames = { type = kind }
		for i = 1, 6 do frames[i] = prefix .. i end
		class:addVariant(frames)
	end
	add('ds_hit_green_', zombie_types.impactType)
	add('ds_hitbig_green_', zombie_types.impactBigType)
	return true
end

local function gibLists()
	if zombie_types.gibLists then return zombie_types.gibLists end
	if not (gibGenerator and gibGenerator.generateHitParticles) then return nil end
	local lists = {}
	for i = 1, 3 do
		local ok, list = pcall(gibGenerator.generateHitParticles, gibGenerator, 'ds_gib_blood_' .. i)
		if ok and type(list) == 'table' then lists[#lists + 1] = list end
	end
	if #lists == 0 then return nil end
	zombie_types.gibLists = lists
	return lists
end

local function noBlood() return 0 end

--- Tout ce que le jeu tire de CE zombie est vert. Sean et les humains ne sont pas touchés.
function zombie_types.greenBlood(npc)
	if not npc or not zombie_types.bloodRegistered then return false end
	if zombie_types.impactsRegistered then
		npc.impactEffectBlood = zombie_types.impactType
		npc.impactEffectBloodBig = zombie_types.impactBigType
	end
	npc.gibs = gibLists() or npc.gibs
	-- un cadavre porté goutte en rouge (blood_droplet) : le sien ne goutte pas
	npc.getBlood = noBlood
	return true
end

--- Enregistre une vraie variété de blood_splatter verte. Le type utilise les
-- quads du parsing ds_decals ; actor:createBlood(type, dx, dy) crée ensuite
-- l'objet réel du jeu et retourne le splat pour permettre son plafonnement.
function zombie_types.registerBlood()
	if zombie_types.bloodRegistered then return true end
	local parser = spritesheetParser
	local objectsAPI = objects
	local class = objectsAPI and objectsAPI.registeredByID
		and objectsAPI.registeredByID['blood_splatter']
	if not (parser and parser.parse and class and class.registerType) then
		dlog('sang vert non enregistré : API blood_splatter absente')
		return false
	end
	local ok = pcall(function()
		parser:parse(assetPath('textures/effects/ds_decals'), nil, nil, 'linear', 'nearest')
		for _, list in ipairs({ zombie_types.poolIDs, zombie_types.trailIDs, { zombie_types.dripID } }) do
			for _, id in ipairs(list) do
				if not (class.typesByID and class.typesByID[id]) then
					local quads = {}
					for i = 1, 4 do quads[i] = BLOOD_SHAPES[id] .. i end
					class:registerType({ id = id, progSpeed = 1.0, quads = quads })
				end
			end
		end
	end)
	zombie_types.bloodRegistered = ok and class.typesByID
		and class.typesByID[zombie_types.bloodTypeID] ~= nil or false
	if not zombie_types.bloodRegistered then
		dlog('échec enregistrement du sang vert (repli sang vanilla)')
	else
		local done, result = pcall(registerImpacts)
		zombie_types.impactsRegistered = done and result or false
		if not zombie_types.impactsRegistered then dlog('gerbes d\'impact vertes non enregistrées') end
	end
	return zombie_types.bloodRegistered
end

--- Enregistre les classes et les assets à la demande du runtime activé.
function zombie_types.register()
	if zombie_types.registered then return end

	local function makeClass(cfg, name)
		local t = {
			class = cfg.class,
			name = name,
			-- Indispensable à world:addNPC / npcsByClass (voir ensureWorldNPCLists).
			MAP_PLACEABLE = true,
			MAP_REMOVABLE = true,
			maxHealth = 70,
			startHealth = 70,
		}
		-- Une sauvegarde ne doit rien devoir au mod : world:load fait
		-- actor.new(classe) puis setExperienceLevel(expLevel), et plante sur une
		-- classe ou un niveau inconnus (mod retiré, ou pas encore démarré). Le
		-- zombie s'écrit donc comme le goon dont il hérite ; animVar garde sa
		-- catégorie, que global_mode relit. getClass ne sert en jeu qu'à la
		-- sauvegarde (world.lua:4926).
		t.getClass = function() return 'goon' end
		t.save = function(self)
			local goon = actor.registeredByID['goon']
			local data = goon.save(self)
			data.expLevel = goon.EXPERIENCE_LEVELS.GREEN
			-- Une teinte du mod (repli de applySkin) n'existe plus une fois le mod retiré :
			-- goon.skinColors[id] vaudrait nil au chargement. Relue avec le mod, elle est reposée.
			for _, id in pairs(zombie_types.skinID) do
				if data.skinColorID == id then data.skinColorID = nil end
			end
			return data
		end
		t.load = function(self, ...)
			actor.registeredByID['goon'].load(self, ...)
			zombie_types.applyExperienceLevel(self)
		end
		-- Un zombie rechargé garde son nom (ds_zombie_normal_3) mais n'est plus
		-- compté dans sa classe : passer les noms déjà pris.
		t.assignID = function(self)
			local counts = actor.INSTANTIATED_OBJECTS
			while game.getObjectByID(self.class .. '_' .. counts[self.class]) do
				counts[self.class] = counts[self.class] + 1
			end
			actor.registeredByID['goon'].assignID(self)
		end
		return t
	end

	actor.registerNew(makeClass(config.zombies.normal, 'Zombie'), 'goon')
	actor.registerNew(makeClass(config.zombies.sprinter, 'Sprinter'), 'goon')
	actor.registerNew(makeClass(config.zombies.tank, 'Tank'), 'goon')
	-- Cracheur, explosif et hurleur dépendent de blocs de configuration ajoutés après
	-- coup : sans eux, les autres classes doivent continuer à s'enregistrer.
	for _, def in ipairs({ { 'spitter', 'Spitter' }, { 'exploder', 'Exploder' },
		{ 'screamer', 'Screamer' } }) do
		local category, name = def[1], def[2]
		local cfg = config.zombies[category]
		if type(cfg) == 'table' and cfg.class then
			actor.registerNew(makeClass(cfg, name), 'goon')
		else
			dlog('classe ' .. category .. ' non enregistrée : config.zombies.'
				.. category .. ' absent')
		end
	end
	-- Teintes HSV : toujours enregistrées (c'est l'approche visuelle par défaut).
	zombie_types.registerSkins()
	zombie_types.registerExperienceLevel()
	-- Sheets custom : uniquement en opt-in (useCustomSprites), car elles
	-- dissocient les membres en jeu (rotation indépendante des layers).
	if zombie_types.useCustomSprites then
		zombie_types.registerSprites()
	end
	zombie_types.registerBlood()
	require('scripts/maim').install() -- un amputé sauvegardé le reste au chargement
	require('scripts/corpse_rot').install() -- un mort colonisé aussi
	require('scripts/vision_guard').install() -- singleEnemy réaligné après tout retrait d'ennemi
	zombie_types.registered = true
end

--- Applique la teinte de peau de repli à une instance après makeActive.
-- Durci pour le chemin global (conversion en place d'un NPC déjà actif) :
-- (1) si l'ID de la catégorie est absent parce que l'enregistrement au boot a
--     échoué (API pas encore prête), on RETENTE registerSkins ici — idempotent
--     par catégorie — plutôt que de laisser le NPC vanilla silencieusement ;
-- (2) l'absence de setSkinColor (classe non-goon) est un échec franc journalisé,
--     plus un faux succès silencieux ;
-- (3) une erreur de setSkinColor (ID invalide : goon.lua child540 fait
--     goon.skinColors[id][2] et lève sur nil AVANT de poser la couleur) est
--     journalisée avec l'ID et la catégorie.
-- Retourne true uniquement si l'appel a réellement eu lieu sans erreur.
function zombie_types.applySkin(npc, category)
	if not npc then return false end
	category = category or 'normal'
	local id = zombie_types.skinID[category]
	if not id then
		zombie_types.registerSkins() -- repli paresseux, idempotent par catégorie
		id = zombie_types.skinID[category]
	end
	if not id then return false end
	if not npc.setSkinColor then
		dlog('applySkin : setSkinColor absent sur ce NPC (classe non-goon ?) — ' .. category)
		return false
	end
	local ok, err = pcall(function() npc:setSkinColor(id) end)
	if not ok then
		dlog('applySkin : setSkinColor(' .. tostring(id) .. ') échoue (' .. category
			.. ') : ' .. tostring(err))
		return false
	end
	return true
end

--- Choisit la variante de sprites d'une instance, de façon DÉTERMINISTE.
-- 'sprinter'/'tank'/'spitter'/'exploder'/'screamer' gardent leur propre variation. Pour 'normal', 1 zombie sur
-- crawlerEveryN rampe (variante 'crawler') si la sheet est enregistrée ; le
-- choix est mémoïsé dans npc.__dsVariant pour rester stable entre les appels.
-- Sans instance (npc nil) on retourne 'normal' sans faire avancer le compteur.
local fungusSeq = 0

--- Planche colonisée de CE zombie : une des trois allures, la même toute sa vie (et après un
--- chargement, relue dans son animVar). Sans planche peinte : celle de la classe.
function zombie_types.fungusLook(npc, variant)
	local index = npc.__dsFungus or tonumber(tostring(npc.animVar):match('_f(%d)$'))
	if not index then
		fungusSeq = fungusSeq + 1
		index = fungusSeq % 3 + 1
	end
	npc.__dsFungus = index
	local name = variant .. '_f' .. index
	return zombie_types.spriteStatus[name] and name or variant
end

-- Retourne le suffixe de variante ('normal'|'sprinter'|'tank'|'spitter'|'exploder'|'screamer'|'crawler').
function zombie_types.variantFor(npc, category)
	category = category or 'normal'
	if npc and npc.__dsBoss then return 'boss_' .. npc.__dsBoss end
	if category ~= 'normal' then
		return category
	end
	if not npc then
		return 'normal'
	end
	-- animVar : un soldat relu d'une sauvegarde
	if npc.__dsSoldier or tostring(npc.animVar):match('^ds_zombie_soldier') then
		npc.__dsSoldier = true
		npc.__dsVariant = zombie_types.spriteStatus.soldier and 'soldier' or 'normal'
		return npc.__dsVariant
	end
	-- un vieil infecté (scripts/elders.lua), aussi relu d'une sauvegarde
	if npc.__dsElder or tostring(npc.animVar):match('^ds_zombie_elder') then
		npc.__dsElder = true
		npc.__dsVariant = zombie_types.spriteStatus.elder and 'elder' or 'normal'
		return npc.__dsVariant
	end
	if npc.__dsVariant then
		return npc.__dsVariant
	end
	local variant = 'normal'
	if zombie_types.spriteStatus.crawler then
		crawlerSeq = crawlerSeq + 1
		local everyN = zombie_types.crawlerEveryN
		if type(everyN) == 'number' and everyN >= 1
			and crawlerSeq % everyN == 0 then
			variant = 'crawler'
		end
	end
	npc.__dsVariant = variant
	return variant
end

--- Donne à l'instance la taille de sa classe (voir RENDER_SCALE).
-- Un simple appel ne suffit pas : le moteur remet l'échelle à (1, 1) ou
-- (±1, 1) — miroir aléatoire des anims de mort (game/actors/goon.lua.txt
-- l.16580, 16605, 16633, 16654), sortie de l'état mort (states/dead.lua.txt
-- l.80), fin de geste (game/actor.lua.txt l.3161), dialogue
-- (dialogue.lua.txt l.667, 689). Le cadavre d'un tank rétrécirait donc à
-- l'instant de sa mort. On enveloppe setRenderScale sur CETTE instance
-- d'avatar : la valeur demandée par le moteur est multipliée par l'échelle de
-- la classe, le miroir est conservé. L'avatar est une table propre à l'acteur
-- (playerAvatar.new, player_avatar.lua.txt child44 l.1451-1465) : la classe
-- partagée et les autres acteurs ne sont pas touchés.
-- Idempotent. Retourne true si l'échelle de la classe est en place.
function zombie_types.applyRenderScale(npc, category)
	local scale = scaleFor(npc, category)
	local ok, applied = pcall(function()
		local avatar = npc.avatar
		if type(avatar) ~= 'table' or type(avatar.setRenderScale) ~= 'function' then
			return false
		end
		if not avatar.__dsRenderScale then
			if scale == 1 then return true end -- taille vanilla : rien à envelopper
			local original = avatar.setRenderScale
			avatar.setRenderScale = function(self, x, y)
				local s = (self.__dsRenderScale or 1) * (self.__dsSwell or 1)
				return original(self, (x or 1) * s, (y or 1) * s)
			end
		end
		avatar.__dsRenderScale = scale
		local mirrored = type(avatar.rScaleX) == 'number' and avatar.rScaleX < 0
		avatar:setRenderScale(mirrored and -1 or 1, 1)
		return true
	end)
	if not ok then
		dlog('échelle de rendu refusée (' .. tostring(category) .. ') : ' .. tostring(applied))
	end
	return ok and applied == true
end

--- Gonfle le corps d'un zombie (mèche de l'explosif) : facteur multiplié à
-- l'échelle de sa classe, 1 pour la rendre. Purement visuel, comme elle.
function zombie_types.setSwell(npc, factor)
	local avatar = npc and npc.avatar
	if type(avatar) ~= 'table' or not avatar.__dsRenderScale then return false end
	if (avatar.__dsSwell or 1) == factor then return true end
	avatar.__dsSwell = factor
	return (pcall(function()
		local mirrored = type(avatar.rScaleX) == 'number' and avatar.rScaleX < 0
		avatar:setRenderScale(mirrored and -1 or 1, 1)
	end))
end

--- Applique l'aspect visuel d'un zombie. PAR DÉFAUT (useCustomSprites=false) :
-- humanoïde VANILLA déjà chargé + teinte HSV via npc:setSkinColor (API réelle,
-- couleur de vertex uniforme sur tout l'avatar → silhouette cohérente, aucun
-- membre dissocié). C'est le correctif des « vers/segments » des playtests.
-- Si useCustomSprites=true : voie sheets custom (setAnimVariant via variantFor,
-- avec variante rampante 'crawler'), repli sur la teinte. Ne JAMAIS combiner
-- setAnimVariant custom ET setSkinColor : la teinte recorrèle les PNG custom.
function zombie_types.applyVisual(npc, category)
	if not npc then return false end
	category = category or 'normal'
	-- La taille vaut pour les deux voies (sheets custom et repli teinté) ; son
	-- échec n'empêche pas l'habillage, verifyVisual le signale.
	zombie_types.applyRenderScale(npc, category)
	if zombie_types.useCustomSprites then
		local variant = zombie_types.variantFor(npc, category)
		local function tryVariant(v)
			if zombie_types.spriteStatus[v] and npc.setAnimVariant then
				local ok = pcall(function()
					npc:setAnimVariant('ds_zombie_' .. zombie_types.fungusLook(npc, v))
				end)
				if ok then return true end
			end
			return false
		end
		if tryVariant(variant) then return true end
		if variant ~= category and tryVariant(category) then return true end
	end
	-- Voie par défaut : humanoïde vanilla + teinte de la catégorie.
	return zombie_types.applySkin(npc, category)
end

--- Vérifie par RELECTURE que le visuel de la catégorie est réellement posé sur
-- l'instance. Indispensable sur le chemin global : le NPC converti est déjà
-- actif, et un setSkinColor avorté (ID invalide) posait skinColorID AVANT de
-- lever l'erreur (goon.lua child540 pc 0 puis pc 3-4) — l'état à moitié appliqué
-- était avalé par le pcall sans aucun signal. Relecture des deux champs :
--   voie teinte (défaut) : npc.skinColorID == skinID[cat] ET npc.skinColor table ;
--   voie custom (opt-in)  : npc.animVar == 'ds_zombie_'..variante (actor.lua
--                          child278 : setAnimVariant pose self.animVar).
-- Dans les deux voies, l'échelle de la classe est relue sur l'avatar quand
-- rScaleX/rScaleY sont lisibles (valeur absolue : la mort peut mettre en miroir).
-- Retourne true si le visuel attendu est confirmé, false sinon — l'appelant
-- (global_mode.convertNPC, controller:spawnZombieAt) journalise alors fort.
function zombie_types.verifyVisual(npc, category)
	if not npc then return false end
	category = category or 'normal'
	local avatar = npc.avatar
	if type(avatar) == 'table' and type(avatar.rScaleX) == 'number'
		and type(avatar.rScaleY) == 'number' then
		local scale = scaleFor(npc, category) * (avatar.__dsSwell or 1)
		if math.abs(math.abs(avatar.rScaleX) - scale) > 0.001
			or math.abs(math.abs(avatar.rScaleY) - scale) > 0.001 then
			return false
		end
	end
	if zombie_types.useCustomSprites then
		-- __dsVariant ne concerne que 'normal' (voir variantFor).
		local variant = category == 'normal' and npc.__dsVariant or category
		if npc.__dsBoss then variant = 'boss_' .. npc.__dsBoss end
		if zombie_types.spriteStatus[variant] then
			local look = tostring(npc.animVar)
			return look == 'ds_zombie_' .. variant
				or look:match('^ds_zombie_' .. variant .. '_f%d$') ~= nil
		end
		-- repli teinte si la variante n'a pas pu être appliquée
	end
	local id = zombie_types.skinID[category]
	if not id then return false end
	if npc.skinColorID ~= id then return false end
	return type(npc.skinColor) == 'table'
end

local MAX_LOOK_RETRIES = 5

--- Rend son allure à un zombie vivant s'il l'a perdue : arme reprise ou variante
-- remplacée par le jeu (script de map, réveil, rechargement). Sans effet, donc
-- sans coût, quand tout est en place. Après MAX_LOOK_RETRIES échecs d'affilée
-- on n'insiste plus, pour ne pas remplir le journal.
-- @return true si le zombie a l'allure de sa classe à la sortie.
function zombie_types.maintainLook(npc, category)
	if not npc then return false end
	if npc.isDead then
		local ok, dead = pcall(npc.isDead, npc)
		if ok and dead then return true end
	end
	if npc.weapon and npc.removeWeapon then
		local ok, err = pcall(npc.removeWeapon, npc)
		if ok then
			if npc.verifyUnarmed then pcall(npc.verifyUnarmed, npc) end
		else
			dlog('arme reprise non retiree : ' .. tostring(err))
		end
	end
	zombie_types.disableFlashlight(npc)
	if zombie_types.verifyVisual(npc, category) then
		npc.__dsLookRetries = nil
		return true
	end
	local retries = npc.__dsLookRetries or 0
	if retries >= MAX_LOOK_RETRIES then return false end
	npc.__dsLookRetries = retries + 1
	zombie_types.applyVisual(npc, category)
	return zombie_types.verifyVisual(npc, category)
end

--- Un zombie ne porte pas de lampe torche. items/flashlight.lua (handleState,
-- ligne 104) l'allume dès que canTurnOn() l'accepte, c'est-à-dire dans le noir.
-- On éteint l'objet et on refuse le rallumage, sur cette instance seulement.
-- Un redémarrage de niveau peut recréer l'objet : maintainLook repasse ici.
local function extinguish(light)
	if type(light) ~= 'table' or not light.FLASHLIGHT then return false end
	if not rawget(light, '__dsDisabled') then
		light.canTurnOn = function() return false end
		light.__dsDisabled = true
	end
	if light.used and light.turnOff then
		local ok, err = pcall(light.turnOff, light)
		if not ok then dlog('lampe non eteinte : ' .. tostring(err)) end
	end
	return true
end

function zombie_types.disableFlashlight(npc)
	if not npc then return false end
	local found = extinguish(npc.flashlight)
	-- npc.flashlight n'est rempli qu'à l'usage ; l'objet attend dans npc.items.
	if type(npc.items) == 'table' then
		for i = 1, #npc.items do
			found = extinguish(npc.items[i]) or found
		end
	end
	return found
end

--- Copie expConfig avant de le modifier. Dans le jeu, expConfig pointe vers
-- goon.EXPERIENCE_CONFIG[expLevel] : modifier la table d'origine changerait
-- tous les goons vanilla. Les champs de fuite sont lus dans expConfig, pas
-- dans les champs homonymes de l'instance.
function zombie_types.applyAntiFlee(npc)
	if not npc or type(npc.expConfig) ~= 'table' then return false end
	local cfg
	if npc.expConfig.__dsZombieConfig then
		cfg = npc.expConfig
	else
		cfg = copyTable(npc.expConfig)
		cfg.runAwayBase = 0
		cfg.runAwayChanceIncrease = 0
		cfg.confidenceRunAway = 0
		cfg.fearFromDamage = 0
		cfg.fearDeath = 0
		cfg.fearToMaxScalar = 0
		cfg.fearBulletLand = 0
		cfg.fearBulletFlyby = 0
		cfg.startleDuration = 0
		cfg.startleRange = 0
		-- combat.lua indexe directement expConfig.combatStartle.minSightTime :
		-- il faut donc conserver une table. Une valeur infinie neutralise le
		-- startle sans provoquer d'erreur ni modifier la table partagée.
		local startle = type(cfg.combatStartle) == 'table'
			and copyTable(cfg.combatStartle) or {}
		startle.minSightTime = math.huge
		startle.minDist = 0
		startle.startleDist = 0
		cfg.combatStartle = startle
		cfg.__dsZombieConfig = true
		npc.expConfig = cfg
	end
	-- Les états mettent en cache expConfig lors de init/setExperienceLevel.
	-- Répercuter la copie sur chaque état est indispensable : modifier seulement
	-- npc.expConfig laisserait le combat et le startle lire l'ancienne table.
	for _, state in pairs(npc.states or {}) do
		if type(state) == 'table' then state.expConfig = cfg end
	end
	-- Compatibilité avec d'anciennes versions du mod ; ces champs ne sont pas
	-- la source de vérité du moteur, expConfig ci-dessus l'est.
	npc.runAwayBase = 0
	npc.runAwayChanceIncrease = 0
	npc.confidenceRunAway = 0
	npc.fearFromDamage = 0
	npc.fearDeath = 0
	npc.startleDuration = 0
	return true
end

--- Neutralise les transitions de fuite sur l'instance d'état du zombie.
-- Un goon sans arme appelle goToFear dans verifyWeaponPresence ; le rediriger
-- vers goToAlert conserve la chasse au lieu de laisser le zombie fuir.
function zombie_types.protectState(npc, state)
	if not state then return false end
	if npc and type(npc.expConfig) == 'table' and npc.expConfig.__dsZombieConfig then
		state.expConfig = npc.expConfig
	end
	if state.__dsZombieProtected then return true end
	state.__dsZombieProtected = true
	state.goToFear = function(stateSelf)
		-- Un dormant ne doit pas être réveillé par verifyWeaponPresence tant
		-- que ni le bruit ni la vision ne l'ont réellement éveillé.
		if npc and npc.__dsDormant then return false end
		if npc and npc.isDead then
			local ok, dead = pcall(npc.isDead, npc)
			if ok and dead then return false end
		end
		if stateSelf and stateSelf.goToAlert then
			local ok, result = pcall(stateSelf.goToAlert, stateSelf)
			if ok then return result end
		end
		return false
	end
	state.goToRunFromGrenade = function()
		return false
	end
	return true
end

--- Un zombie ne donne pas de coups de pied. Le jeu n'en montre qu'un, contre les
-- portes (objects/door.lua:1797, avatar.ANIM_KICK_DOOR) : il devient un coup de bras,
-- gauche ou droit, qui rend lui-même la posture normale (actor_unarmed.lua).
function zombie_types.replaceKick(npc)
	if type(npc.setAnimation) ~= 'function' or npc.__dsNoKick then return false end
	local setAnimation, left = npc.setAnimation, false
	npc.__dsNoKick = true
	npc.setAnimation = function(self, anim, ...)
		local kick, strikes = self.avatar and self.avatar.ANIM_KICK_DOOR, self.unarmedMeleeAnimations
		if anim ~= nil and anim == kick and type(strikes) == 'table' then
			left = not left
			anim = strikes[left and 2 or 1] or strikes[1] or anim
		end
		return setAnimation(self, anim, ...)
	end
	return true
end

--- Installe les protections comportementales et les sons de mêlée sur une
-- instance. Le wrapper getState couvre les transitions futures sans toucher
-- aux états partagés des autres NPC.
function zombie_types.applyBehavior(npc, category)
	if not npc then return false end
	-- Le jeu laisse PLAYER_INTERACT à vrai sur un ennemi neuf (entity.lua) : « Porter » et
	-- « Achever » étaient proposés sur un zombie debout qui attaque, et l'achevaient.
	-- goon.makeUninteractable (2328) le règle ; tomber le rend de nouveau (makeFallen, 2288).
	if npc.makeUninteractable and not npc.unconscious and not npc.dead then
		npc:makeUninteractable()
	end
	zombie_types.applyAntiFlee(npc)
	local function protectResult(self, state)
		if self.expConfig and not self.expConfig.__dsZombieConfig then
			zombie_types.applyAntiFlee(self)
		end
		zombie_types.protectState(self, state)
		return state
	end
	-- getState retourne l'état courant ; getStateObject instancie un nouvel
	-- état à la demande (actor.lua 894-906). Les deux chemins doivent être
	-- couverts, sinon une transition future peut restaurer la fuite vanilla.
	if npc.getState and not npc.__dsGetStateWrapped then
		local originalGetState = npc.getState
		npc.getState = function(self, ...)
			return protectResult(self, originalGetState(self, ...))
		end
		npc.__dsGetStateWrapped = true
	end
	if npc.getStateObject and not npc.__dsGetStateObjectWrapped then
		local originalGetStateObject = npc.getStateObject
		npc.getStateObject = function(self, ...)
			return protectResult(self, originalGetStateObject(self, ...))
		end
		npc.__dsGetStateObjectWrapped = true
	end
	if npc.getState then
		local ok, state = pcall(npc.getState, npc)
		if ok then zombie_types.protectState(npc, state) end
	end
	-- NE PAS brancher des noms custom tant que le conteneur audio n'est pas
	-- confirmé chargé : _performMelee appelle sound:playWorld SANS pcall et
	-- déréférence soundObj. Un enregistrement asynchrone en échec crashait donc
	-- le jeu au premier coup. Nil laisse les replis vanilla melee_swing /
	-- melee_hit_elbow de actor.lua, qui sont des sons réels et sûrs.
	npc.meleeSwingSound = nil
	npc.meleeImpactSound = nil
	-- Au réveil et après une chute, le goon ramasse l'arme la plus proche
	-- (states/waking_up.lua:22, tripped_get_up.lua:73, fear.lua) et reprend ses
	-- animations armées, donc humaines. Un zombie n'en trouve jamais.
	npc.grabNearbyWeapon = function() return false end
	npc.attemptFindNearbyWeapon = function() return nil end
	zombie_types.replaceKick(npc)
	zombie_types.disableFlashlight(npc)
	return true
end

--- Retourne la table de configuration d'une categorie.
function zombie_types.getConfig(category)
	return config.zombies[category]
end

--- Nom de classe acteur pour une categorie.
function zombie_types.classFor(category)
	local c = config.zombies[category]
	return c and c.class or nil
end

--- Filet de securite d'enregistrement world pour une instance zombie.
-- world:addNPC insère dans world.npcs puis world.npcsByClass[classID]. Si la
-- classe a été enregistrée après l'init du world, la sous-liste peut manquer.
function zombie_types.ensureWorldNPCLists(npc, world)
	local ok, ready = pcall(function()
		world = world or (game and game.worldObject)
		if not world then return false end
		world.npcs = world.npcs or {}
		world.activeNPCs = world.activeNPCs or {}
		world.fighterNPCs = world.fighterNPCs or {}
		world.npcsByClass = world.npcsByClass or {}
		local cid = npc:getClassID()
		if cid == nil then return false end
		if world.npcsByClass[cid] == nil then
			world.npcsByClass[cid] = {}
		end
		return true
	end)
	return ok and ready == true
end

--- Donne au world en cours les listes des classes du mod. Il les tire de
-- actor.mapListable à sa création, donc avant l'inscription quand le mod démarre
-- pendant un chargement : addNPC planterait sur un zombie de sauvegarde.
function zombie_types.ensureClassLists(world)
	local lists = world and world.npcsByClass
	if type(lists) ~= 'table' then return false end
	for _, cfg in pairs(config.zombies) do
		local class = type(cfg) == 'table' and cfg.class and actor.registeredByID[cfg.class]
		local id = class and class.classCounter
		if id and not lists[id] then lists[id] = {} end
	end
	return true
end

--- Garantit les sous-listes de TOUS les NPC encore présents dans le world,
-- y compris les cadavres déjà sortis de controller.zombies. Utilisé au
-- teardown et avant l'enveloppe de suppression ci-dessous.
function zombie_types.ensureWorldNPCListsForWorld(world)
	world = world or (game and game.worldObject)
	if not world then return 0 end
	local npcs = world.npcs
	if not npcs and world.getNPCs then
		local ok, result = pcall(world.getNPCs, world)
		if ok then npcs = result end
	end
	if type(npcs) ~= 'table' then return 0 end
	local count = 0
	for _, npc in ipairs(npcs) do
		if zombie_types.ensureWorldNPCLists(npc, world) then
			count = count + 1
		end
	end
	return count
end

--- Crash de sortie observé : world:removeNPC fait
-- table.removeObject(world.npcsByClass[npc:getClassID()], npc). Si makeActive
-- a inséré le NPC dans world.npcs puis échoué avant la création de la
-- sous-liste, ipairs(nil) plante au quit. On enveloppe UNIQUEMENT l'instance
-- du world courant : chaque suppression crée d'abord la liste manquante,
-- puis appelle la méthode vanilla d'origine avec ses arguments/retours.
function zombie_types.protectWorldRemoval(world)
	world = world or (game and game.worldObject)
	if not world then return false end
	zombie_types.ensureWorldNPCListsForWorld(world)
	if world.__dsRemovalProtected then return true end
	local original = world.removeNPC
	if type(original) ~= 'function' then return false end
	world.__dsOriginalRemoveNPC = original
	world.removeNPC = function(self, npc, ...)
		zombie_types.ensureWorldNPCLists(npc, self)
		return original(self, npc, ...)
	end
	world.__dsRemovalProtected = true
	return true
end

return zombie_types
