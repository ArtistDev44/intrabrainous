-- DEAD SIGNAL — module AUTONOME d'éclairage / fog of war / vision nocturne (NVG).
--
-- Rôle : en mode Zombie (activé UNIQUEMENT par le câblage futur du contrôleur),
-- éteindre toutes les lumières, masquer les acteurs hors visibilité du joueur
-- (fog of war fidèle, plus strict que le mutator vanilla) et activer le NVG
-- vanilla par défaut. Hors mode Zombie : rien ne change.
--
-- AUTONOMIE : ce module ne require AUCUN autre fichier du mod (pas de config.lua,
-- pas de log.lua). Toutes les dépendances sont injectées par l'appelant via
-- options.deps (ou lighting._setDeps pour les tests) ; à défaut elles sont lues
-- paresseusement depuis les globales du sandbox MODENV (lecture directe, jamais
-- rawget(_G, ...) : MODENV ne définit pas _G).
--
-- INTERFACE PUBLIQUE
--   lighting.apply(options)  -> table résultat (voir plus bas)
--   lighting.maintain(dt)    -> table résultat (ré-extinction périodique)
--   lighting.restore()       -> table résultat, IDEMPOTENT
--   lighting.isApplied()     -> bool
--   lighting.getState()      -> état interne (tests / diagnostic)
--   lighting._setDeps(d)     -> remplace les deps (tests)
--   lighting._reset()        -> restore si besoin + remet l'état à zéro (tests)
--
-- options (toutes optionnelles, injectées par l'appelant) :
--   enabled                    bool — false (ou absent) => NO-OP total (opt-in
--                            explicite). Si le module était actif, apply restaure
--                            d'abord par sécurité (documenté).
--   blackout                   bool — défaut true. Extinction des lumières.
--   fogOfWar                   bool — défaut true. FOW fidèle (voir plus bas).
--   nvg                        bool — défaut true. NVG vanilla par défaut.
--   maintainInterval           number — secondes entre deux maintenances (défaut 2.0).
--   nvgReassert                bool — défaut false. Si true, maintain ré-active le
--                            NVG s'il a été coupé (sinon le joueur garde son toggle).
--   preserveCapabilityIfHasWeapon — tableau d'ids d'armes ; si le joueur en porte
--                            une à la restauration, la capability NVG ajoutée par
--                            ce module est CONSERVÉE (défaut { 'nvb', 'nvq' } =
--                            lunettes du mod GED 3538629449, gérées par ce mod).
--   deps                       table — surcharge des globales (tests) : game,
--                            render, radiosity, shadowMapping, shaders, playerActor
--                            (classe), getPlayerActor, world, color, camera,
--                            getScreenWidth, getScreenHeight, scrW, scrH, log.
--
-- Résultat de apply() :
--   { ok=bool, applied=bool, noop=bool?,
--     blackout={requested,applied,error?}, fogOfWar={requested,applied,mode?,error?},
--     nvg={requested,applied,capabilityAdded?,enabledByUs?,verified?,error?},
--     fallbacks={...}, errors={...}, messages={...} }
--   ok == true SEULEMENT si chaque fonctionnalité DEMANDÉE a été appliquée.
--   Aucun faux message de succès : une fonctionnalité indisponible est journalisée
--   dans fallbacks/errors et met ok=false.
--
-- API RÉELLES DU JEU UTILISÉES (preuves : dumps _reference/api_dump, jeu 1.4.12HF3)
--   Blackout :
--     radiosity.setSkyIntensity / setEnvironmentColor / getEnvironmentColor /
--       setBackgroundLight / flushLightData / removeLightData
--       (game/radiosity.lua.txt pc 235/259/262/286/378/375)
--     world:getEnvLight() + champs environment_light (ambientLightLevel,
--       ambientLightLevelInner, lightIntensityDay, lightIntensity, computeActive)
--     world:getObjects() ; flags hérités LIGHT_SOURCE / LAMP ; class 'flash'
--     shadowMapping : activeBuffers, addActiveBuffer, removeBuffer,
--       stopRenderingBuffer (game/shadowmapping/shadowmapping.lua.txt ;
--       addActiveBuffer prouvé par player_controller.lua.txt proto ligne 1670)
--     game:createFlash (game/game.lua.txt)
--   Fog of war (chaîne vanilla complète, mutator 'fogofwar' de game/difficulty.lua.txt
--     protos lignes 1220/1225 : game.fogOfWar = true/false + render:setupActorShaders) :
--     game.fogOfWar (game/game.lua.txt pc 26, défaut false)
--     render:setupActorShaders (game/render.lua.txt proto ligne 1370 : bascule
--       actorSpritebatches sur shaders.actorHueShiftFOW si game.fogOfWar)
--     player:setupFogOfWarBuffer (player_controller.lua.txt proto ligne 1278 :
--       createFogOfWarBuffer 360°, setRenderLight(false), player.lightSourceFog,
--       radiosity:setupFogOfWar, shaders.actorHueShiftFOW:send('fogOfWar', shadowMap))
--     radiosity:setupFogOfWar / removeFogOfWar (radiosity.lua.txt pc 127/130,
--       proto ligne 220)
--     player:destroyFOWCone (player_controller.lua.txt proto ligne 1704)
--     Chemin manuel de repli : séquence exacte du proto ligne 1278 (createFogOfWarBuffer
--       shadowMapping.TYPES.FOGOFWAR, disableVisibilityGrid, setRange, setFOV(360),
--       setOwner, setPhysicsWorld, setHeightValue, setCastColor(getViewConeColor()),
--       setHideOwner(true), setConeFalloff(0.7), setRenderLight(false), setMainShader,
--       initObstacleSkipBuffer, padData, radiosity:setupFogOfWar, actorHueShiftFOW:send)
--   NVG vanilla (SUFFISANT seul — aucune extension requise) :
--     playerActor.CAPABILITIES.NVG (player_controller.lua.txt pc 1388-1400)
--     player:hasCapability / addCapability / removeCapability (prouvés côté mod par
--       le mod GED 3538629449, nvg_behavior.lua)
--     player:attemptNightvision (proto 6375) / _attemptNightvision (proto 6396 :
--       gate dead + capability + state:getAllowNightvision)
--     player:enableNVG(quiet) / disableNVG(quiet) (protos 6410/6430)
--     player:getNVGActive (proto 6406)
--     Cône lumineux : player.nvgBuffer = shadowMapping:createPlayerBuffer(384,384,
--       TYPES.NVG) (proto 1241), activé par enableNVGCone (proto 1670 :
--       shadowMapping:addActiveBuffer(nvgBuffer) + makeRenderable)
--     item vanilla nvg_ply (game/items/nvg_player.lua.txt) — NON touché par ce module
--
-- EXCLUSIONS EXPLICITES DU BLACKOUT (équipements du jeu qui restent visibles) :
--   player.nvgBuffer (cône NVG), player.lightSourceFog (buffer de visibilité FOW,
--   setRenderLight(false)), player.lightSource (cône de vue / lampe torche).
--   Le wrapper shadowMapping.addActiveBuffer laisse passer ces buffers pendant le
--   blackout et bloque les NOUVELLES lumières dynamiques.
--   Si le joueur est introuvable au moment du apply (MAP_LOADED précoce), la passe
--   shadowMapping.activeBuffers est DIFFÉRÉE (journalisée) plutôt que de risquer
--   d'éteindre le cône NVG : maintain() la rejoue dès que le joueur est résolvable.
--
-- ROBUSTESSE (correctifs revue runtime_review) :
--   * B1 : installWrappers est IDEMPOTENT (garde state.wrapperByKey[holder][name]
--     + marqueurs state.wrapperAddActiveBuffer / state.wrapperCreateFlash) :
--     apply + chaque tick de maintain ne ré-empilent JAMAIS de wrapper DS
--     (nombre de wrappers et profondeur d'appel constants — testés sur 100 ticks
--     / 200 s simulées). removeWrappers restaure tout et vide le bookkeeping ;
--     un ré-apply après restore ré-installe exactement un wrapper par méthode.
--   * R1 : activation NVG = enableNVG(true) DIRECT en premier (pattern GED),
--     vérifiable immédiatement par getNVGActive, SANS empiler useNVGState.
--     attemptNightvision seulement en repli si enableNVG est absent — effet
--     DIFFÉRÉ dans ce cas → applied=false / verified=false journalisés au lieu
--     d'un faux succès (évite le double-toggle on→off après verified=true).
--   * R2 : conflit GED 3538629449 détecté par marqueurs PROUVABLES des sources
--     installées (game.__gedNVGBase dans nvg_base.lua, game.__gedNVGCompat dans
--     nvg_compat.lua) + lunettes via l'API réelle playerHasNVG() (nvg_behavior.lua)
--     ou hasWeapon('nvb'/'nvq') (ids prouvés nvb.lua/nvq.lua). GED actif SANS
--     lunettes : updateShaderInventory retire la capability UNE fois, au premier
--     update qui suit MAP_LOADED, RESET_FINISHED ou SHADERS_COMPILED, puis plus
--     rien tant que les lunettes ne changent pas. maintain() la remet donc si
--     elle a disparu (une coupure par le joueur, elle, garde la capability et
--     n'est jamais annulée). Le shader GED n'agit que dans coneAngle, nul sans
--     lunettes : DS l'ouvre à 360 degrés. GED actif AVEC lunettes → capability
--     gérée par GED, DS n'ajoute ni ne retire rien (jamais de removeCapability
--     de GED) ; seule l'activation directe vérifiable est tentée.
--
-- LIMITES DOCUMENTÉES (non traitée volontairement)
--   * radiosity « writeUnlitColor » : ce n'est PAS un champ couleur mais un SHADER
--     (shaders.writeUnlitColor, game/shaders/outline.lua.txt pc 25-27) SANS uniform
--     de couleur ; la teinte des zones non éclairées est passée au moment du draw
--     via love.graphics.setColor dans game/game.lua.txt (proto ligne ~8561).
--     Aucun setter stable n'existe côté mod => NON traité. Conséquence possible :
--     certaines géométries « unlit » peuvent garder une teinte résiduelle ; à
--     évaluer en playtest. Le blackout agit sur les sources, l'ambiance (env light)
--     et les globales radiosity (skyIntensity/envColor/backgroundColor).
--   * fogOfWarBlind (player_state.lua.txt pc 49) : flag « aveugle » vanilla qui vide
--     le masque FOW (écran noir total, radiosity.lua.txt proto ligne 156). NON
--     utilisé en permanence par ce module (serait un blackout écran, pas un FOW).
--   * Les méthodes player:* ci-dessus sont des INTERNES du jeu (prouvées par
--     désassemblage mais non documentées) : tous les appels sont pcall-protégés,
--     avec repli « blackout seul » journalisé et ok=false (pas de faux succès).
--   * Dépendance OPTIONNELLE seulement : Green Eyed Devil — NVGs Modifier,
--     workshopItemID 3538629449 (lunettes en slot gadget nvb/nvq + effet écran
--     limité au cône via shaders.nightvision remplacés). Le NVG VANILLA suffit pour
--     ce module (capability + nvgBuffer + shader) ; GED n'est PAS requis.
--     Politique de cohabitation exacte : voir ROBUSTESSE (R2) plus haut.
--     preserveCapabilityIfHasWeapon évite en outre de retirer une capability
--     ajoutée par DS si une arme listée est portée à la restore.
--   * Si enableNVG est absent et que seul attemptNightvision (effet DIFFÉRÉ via
--     useNVGState) existe, l'activation n'est pas vérifiable : applied=false,
--     verified=false, et restore ne force pas disableNVG (on ne sait pas si le
--     toggle différé a eu lieu) — limite assumée et journalisée.
--
-- CORRECTIF « SUREXPOSITION BLANCHE » (bloqueur playtest, diagnostic dumps) :
--   Symptôme : grandes zones BLANCHES surexposées en Zombie+Waves (captures
--   diagnostics/release_candidate/07..09, 14, 18/19). A/B du parent :
--   enabled=false → blanc DISPARAÎT (capture 24) ; blackout=true seul
--   (nvg=false, fogOfWar=false) → blanc PERSISTE (18/19) ; FOW+NVG+
--   blackout → blanc aussi (07..09). CONCLUSION EMPIRIQUE : le BLACKOUT est
--   suffisant et nécessaire ; NVG/FOW DS ne sont pas nécessaires ; ce n'est
--   pas un mutator vanilla ni l'overlay (actif dans les deux cas).
--   Audit dumps 1.4.12HF3 des signatures : conformes (color(0,0,0,255) =
--   plage 0-255, world.lua.txt pc 20-27 ; setSkyIntensity/setEnvironmentColor
--   = setters de champ ; flushLightData(self,true) = appel vanilla ;
--   removeLightData = proto 1057 ; setCastColor(clr) lightMult défaut 1,
--   proto 483 ; setupFogOfWar(buffer) = proto 1278 ; enableNVG = proto 6410 ;
--   color() = fabrique TABLE {r,g,b,a} + metatable, engine/color.lua proto
--   251, unpackNormalized divise par 255 proto 223).
--   CAUSE RACINE (blackout) : l'extinction du ENV LIGHT était incomplète —
--     * les vraies entrées couleur du env light sont env.castColor et
--       env.skyColor, lues par getLightColors (environment_light.lua.txt
--       proto 1177) utilisé par computeLight (proto 806) et
--       updateLightDataColor (proto 1275) ; le setter vanilla setLightColor
--       (proto 129) pose castColor ET radiosity.envColor. On n'écrivait que
--       radiosity.envColor → castColor/skyColor restaient BRILLANTS.
--     * radiosity.directIllumination (map de shafts poussée par
--       setDirectIlluminationMap — omni_light_caster.lua.txt proto 472,
--       env light compute) n'est clearée NI par removeLightData (proto 1057,
--       simple sendLightUpdate REMOVE) NI par flushLightData (proto 1089,
--       réécrit combinedData) ; resetDirectIllumination (proto 910/914)
--       existe pour cela.
--     * sans updateLightDataColor après extinction, un applyLightData(env,
--       OVERRIDE) ultérieur du jeu (handler onEnvLightColorChanged,
--       radiosity.lua.txt proto 919) ré-applique les couleurs BRILLANTES
--       d'origine → rallumage additif ; avec bloom (render.bloom=1) et
--       tonemap 1-exp(-sample/exposure) au plancher d'exposition, ces zones
--       saturent en blanc pur à arêtes de géométrie (rectangles des
--       captures 18/19 = shafts à travers fenêtres/murs).
--   Correctif blackout : extinguishEnvLight utilise env:setLightColor(noir)
--   (proto 129, repli écriture directe), écrit env.skyColor, appelle
--   env:updateLightDataColor() après mise à zéro de lightIntensity, et
--   radiosity:resetDirectIllumination() ; maintain ré-applique tout cela
--   (applyBlackout) donc re-cleare les shafts repoussés entre deux ticks ;
--   restoreAllBlackout restaure castColor (setLightColor), skyColor et
--   rappelle updateLightDataColor. Vérification chaîne FOW (fowChainStatus,
--   teardownFOWHard) CONSERVÉE comme durcissement indépendant — ce n'est
--   PAS la solution au blanc (A/B).
--   Limite connue : le cône de vue joueur (lightSource) reste Exclu du
--   blackout (équipement de jeu, spec initiale) ; s'il sature à lui seul,
--   le parent pourra le passer en option.
--
-- MODENV : pas de os/io/debug ; print no-op sans --debug. Le journal passe par
-- options.deps.log (fonction) et reste dans state.messages (getState()).

local lighting = {}

-- ---------------------------------------------------------------------------
-- Dépendances injectables (tests / appelant). Défaut : globales MODENV lues
-- paresseusement (deps.x or x — lecture directe, nil si absente, sans erreur).
-- ---------------------------------------------------------------------------
local deps = {}

local function getGame() return deps.game or game end
local function getRender() return deps.render or render end
local function getRadiosity() return deps.radiosity or radiosity end
local function getShadowMapping() return deps.shadowMapping or shadowMapping end
local function getShaders() return deps.shaders or shaders end
local function getCamera() return deps.camera or camera end
local function getColorFactory() return deps.color or color end
local function getPlayerActorClass() return deps.playerActor or playerActor end

local function getScreenW()
	local fn = deps.getScreenWidth or getScreenWidth
	if type(fn) == 'function' then
		local ok, v = pcall(fn)
		if ok then return v end
	end
	return deps.scrW or scrW
end

local function getScreenH()
	local fn = deps.getScreenHeight or getScreenHeight
	if type(fn) == 'function' then
		local ok, v = pcall(fn)
		if ok then return v end
	end
	return deps.scrH or scrH
end

local function resolvePlayer()
	local fn = deps.getPlayerActor or getPlayerActor
	if type(fn) == 'function' then
		local ok, v = pcall(fn)
		if ok and v ~= nil then return v end
	end
	local g = getGame()
	if g ~= nil then return rawget(g, 'playerActor') end
	return nil
end

local function resolveWorld()
	if deps.world ~= nil then return deps.world end
	local g = getGame()
	if g ~= nil then return rawget(g, 'worldObject') end
	return nil
end

-- ---------------------------------------------------------------------------
-- État interne
-- ---------------------------------------------------------------------------
local function freshFowState()
	return {
		saved = false,        -- savedValue a été capturé une fois
		savedValue = nil,     -- valeur de game.fogOfWar avant notre apply
		preexisting = false,  -- FOW déjà actif avant nous (mutator vanilla)
		createdByUs = false,
		mode = nil,           -- 'player' | 'manual' | 'preexisting'
		buffer = nil,
		radiositySetup = false,
		verified = false,     -- chaîne FOW complète vérifiée (proxy+buffer+pong)
		failed = false,       -- chaîne cassée au maintain : ne plus ré-essayer
	}
end

local function freshNvgState()
	return {
		capability = nil,
		capabilityAddedByUs = false,
		enabledByUs = false,
		wasActive = false,
		gedActive = false,   -- R2 : GED 3538629449 détecté actif (marqueurs prouvés)
		gedManaged = false,  -- R2 : lunettes GED équipées → capability gérée par GED
		watched = false,     -- capability tenue par DS (déjà là ou ajoutée)
		watchTimer = 0,      -- s avant la prochaine vérification de la capability
		scene = nil,         -- joueur dont les lunettes survivent aux cinématiques
	}
end

local state = {
	applied = false,
	options = nil,
	blackoutActive = false,   -- flag maître lu par les wrappers et gardes
	player = nil,
	world = nil,
	maintainTimer = 0,
	messages = {},
	savedEmitters = {},
	savedEmitterSet = {},
	savedLamps = {},
	savedLampSet = {},
	savedEnv = nil,
	savedRadiosity = nil,
	savedBuffers = {},
	savedBufferSet = {},
	guardedBuffers = {},
	guardedBufferSet = {},
	savedFlashes = {},
	savedFlashSet = {},
	wrappers = {},
	wrapperByKey = {},            -- B1 : garde idempotente [holder][name] = entry
	wrapperAddActiveBuffer = nil, -- marqueurs exposés (tests / diagnostic)
	wrapperCreateFlash = nil,
	lastBlackEnvColor = nil,
	lastBlackBackgroundColor = nil,
	_blackColor = nil,
	deferredBuffersLogged = false,
	fow = freshFowState(),
	nvg = freshNvgState(),
	-- Amortissement rendu pendant le blackout (correctif « zones blanches ») :
	-- exposurePinned = bornes computeExposure rempincées ; bloomSaved/bloomDisabled
	-- = état du bloom avant/après coupure.
	taming = { exposurePinned = false, bloomSaved = nil, bloomDisabled = false },
}

local function log(msg)
	local line = '[lighting] ' .. tostring(msg)
	state.messages[#state.messages + 1] = line
	local fn = deps.log
	if type(fn) == 'function' then
		pcall(fn, line)
	end
end

-- ---------------------------------------------------------------------------
-- Helpers d'accès prudent (tout est pcall-protégé)
-- ---------------------------------------------------------------------------
local function readField(obj, getterName, fieldName)
	if obj == nil then return nil end
	local getter = obj[getterName]
	if type(getter) == 'function' then
		local ok, v = pcall(getter, obj)
		if ok then return v end
	end
	return obj[fieldName]
end

local function writeField(obj, setterName, fieldName, value)
	if obj == nil then return false end
	local setter = obj[setterName]
	if type(setter) == 'function' then
		local ok = pcall(setter, obj, value)
		if ok then return true end
	end
	local okSet = pcall(function() obj[fieldName] = value end)
	return okSet
end

local function callMethod(obj, name, ...)
	if obj == nil then return false, 'nil obj' end
	local fn = obj[name]
	if type(fn) ~= 'function' then return false, 'no method ' .. tostring(name) end
	local ok, err = pcall(fn, obj, ...)
	return ok, err
end

local function hasFlag(obj, flag)
	if obj == nil then return false end
	local ok, v = pcall(function() return obj[flag] end)
	return ok and (v == true)
end

local function className(obj)
	if obj == nil then return nil end
	local ok, v = pcall(function() return obj.class end)
	if ok then return v end
	return nil
end

local function isBlackoutActive()
	return state.blackoutActive == true
end

-- ---------------------------------------------------------------------------
-- Couleurs de neutralisation
-- ---------------------------------------------------------------------------
local function makeColor(r, g, b, a)
	local colorFn = getColorFactory()
	if type(colorFn) == 'function' then
		local ok, c = pcall(colorFn, r, g, b, a)
		if ok and c ~= nil then return c end
	end
	return { r, g, b, a, r = r, g = g, b = b, a = a }
end

local function blackColor()
	if state._blackColor == nil then
		state._blackColor = makeColor(0, 0, 0, 255)
	end
	return state._blackColor
end

local function transparentColor()
	return makeColor(0, 0, 0, 0)
end

-- ---------------------------------------------------------------------------
-- Exclusions : équipements du joueur qui ne doivent JAMAIS être éteints
-- (identité directe, relue à chaque scan — pas de cache périssable)
-- ---------------------------------------------------------------------------
local function isExcludedBuffer(buffer)
	if buffer == nil then return false end
	local p = state.player
	if p == nil then p = resolvePlayer() end -- joueur apparu après apply
	if p == nil then return false end
	if buffer == rawget(p, 'nvgBuffer') then return true end        -- cône NVG
	if buffer == rawget(p, 'lightSourceFog') then return true end   -- buffer FOW
	if buffer == rawget(p, 'lightSource') then return true end      -- cône de vue / torche
	return false
end

-- ---------------------------------------------------------------------------
-- 1) Émetteurs light_source (flag hérité LIGHT_SOURCE)
-- ---------------------------------------------------------------------------
local function saveEmitter(obj)
	if state.savedEmitterSet[obj] then return end
	local wasEnabled = readField(obj, 'getEnabled', 'enabled')
	state.savedEmitterSet[obj] = true
	state.savedEmitters[#state.savedEmitters + 1] = { obj = obj, wasEnabled = (wasEnabled == true) }
end

-- Une lumière ne se retire qu'une fois par allumage : le moteur soustrait ses
-- valeurs sans vérifier qu'elle est posée (radiosity.removeLightData), et une
-- seconde soustraction fait déborder la case, qui devient pleinement éclairée ou
-- invalide (test_real_light_speed.lua). D'où la lecture de `enabled` avant tout.
local function extinguishEmitter(obj)
	if obj == nil then return end
	local first = not state.savedEmitterSet[obj]
	local on = readField(obj, 'getEnabled', 'enabled')
	saveEmitter(obj)
	if on == false or (on == nil and not first) then return end
	local handled = false
	if type(obj.setEnabled) == 'function' then
		local ok = pcall(obj.setEnabled, obj, false)
		handled = ok
	end
	if not handled then
		callMethod(obj, 'disable')
	end
	local r = getRadiosity()
	if r ~= nil and type(r.removeLightData) == 'function' then
		pcall(r.removeLightData, r, obj)
	end
end

-- ---------------------------------------------------------------------------
-- 2) Contrôleurs de lampes (flag hérité LAMP)
-- ---------------------------------------------------------------------------
local function extinguishLamp(lamp)
	if lamp == nil then return end
	if not state.savedLampSet[lamp] then
		local wasEnabled = readField(lamp, 'getEnabled', 'enabled')
		state.savedLampSet[lamp] = true
		state.savedLamps[#state.savedLamps + 1] = { lamp = lamp, wasEnabled = (wasEnabled == true) }
	end
	if type(lamp.setEnabled) == 'function' and readField(lamp, 'getEnabled', 'enabled') ~= false then
		pcall(lamp.setEnabled, lamp, false)
	end
	local caster = nil
	if type(lamp.getLightCaster) == 'function' then
		local ok, c = pcall(lamp.getLightCaster, lamp)
		if ok then caster = c end
	end
	caster = caster or rawget(lamp, 'lightCaster')
	if caster ~= nil then
		extinguishEmitter(caster)
	end
	local flash = rawget(lamp, 'lightFlash')
	if flash ~= nil and type(flash.disableFlashing) == 'function' then
		pcall(flash.disableFlashing, flash)
	end
end

-- ---------------------------------------------------------------------------
-- 3) environment_light (ambiance) + globales radiosity
-- ---------------------------------------------------------------------------
local function extinguishEnvLight(world)
	if world == nil or type(world.getEnvLight) ~= 'function' then return end
	local ok, env = pcall(world.getEnvLight, world)
	if not ok or env == nil then return end
	if state.savedEnv == nil then
		state.savedEnv = {
			obj = env,
			ambientLightLevel = readField(env, 'getAmbientLightLevel', 'ambientLightLevel'),
			ambientLightLevelInner = readField(env, 'getAmbientLightLevelInner', 'ambientLightLevelInner'),
			lightIntensityDay = readField(env, 'getLightIntensityDay', 'lightIntensityDay'),
			lightIntensity = readField(env, 'getLightIntensity', 'lightIntensity'),
			computeActive = readField(env, 'isComputeActive', 'computeActive'),
			-- Correctif blackout/blanc : les vraies entrées couleur du env light
			-- (lues par getLightColors, proto 1177, utilisé par computeLight proto
			-- 806 et updateLightDataColor proto 1275).
			castColor = readField(env, 'getCastColor', 'castColor'),
			skyColor = readField(env, 'getSkyColor', 'skyColor'),
			wasEnabled = (readField(env, 'getEnabled', 'enabled') == true),
		}
	end
	local envWasOn = readField(env, 'getEnabled', 'enabled')
	writeField(env, 'setAmbientLightLevel', 'ambientLightLevel', 0)
	writeField(env, 'setAmbientLightLevelInner', 'ambientLightLevelInner', 0)
	writeField(env, 'setLightIntensityDay', 'lightIntensityDay', 0)
	writeField(env, 'setLightIntensity', 'lightIntensity', 0)
	writeField(env, 'setComputeActive', 'computeActive', false)
	-- CORRECTIF « blanc » (A/B : blackout seul suffit) : avant, on n'écrivait
	-- que radiosity.envColor via setEnvironmentColor — or la couleur SOURCE du
	-- env light est env.castColor (+ env.skyColor), lue par getLightColors.
	-- Le setter vanilla setLightColor (proto 129) pose les DEUX (castColor +
	-- radiosity.envColor) : on l'utilise, avec repli sur l'écriture directe.
	local black = blackColor()
	if type(env.setLightColor) == 'function' then
		pcall(env.setLightColor, env, black)
	else
		writeField(env, 'setCastColor', 'castColor', black)
		local r0 = getRadiosity()
		if r0 ~= nil and type(r0.setEnvironmentColor) == 'function' then
			pcall(r0.setEnvironmentColor, r0, black)
		end
	end
	writeField(env, 'setSkyColor', 'skyColor', black)
	if type(env.setEnabled) == 'function' then
		pcall(env.setEnabled, env, false)
	end
	local r = getRadiosity()
	-- Une fois par allumage, comme les émetteurs (extinguishEmitter).
	local removeEnv = not state.savedEnv.removed or envWasOn == true
	if removeEnv and r ~= nil and type(r.removeLightData) == 'function' then
		state.savedEnv.removed = true
		pcall(r.removeLightData, r, env)
	end
	-- Recolore la lightData du env light à zéro (proto 1275 : couleurs =
	-- getLightColors() × lightIntensity, désormais 0). Sans cela, un
	-- applyLightData(env, OVERRIDE) ultérieur du jeu (handler
	-- onEnvLightColorChanged) ré-appliquerait les couleurs BRILLANTES
	-- d'origine → rallumage additif → zones blanches surexposées.
	if type(env.updateLightDataColor) == 'function' then
		pcall(env.updateLightDataColor, env)
	end
	-- Efface la map d'illumination directe (shafts de soleil/lampes poussés
	-- par setDirectIlluminationMap) : removeLightData/flushLightData ne la
	-- touchent pas. resetDirectIllumination (proto 910/914) est l'API prouvée.
	if r ~= nil and type(r.resetDirectIllumination) == 'function' then
		pcall(r.resetDirectIllumination, r)
	end
end

-- Retourne true si une globale a réellement changé (flush conditionnel).
-- Capture les globales radiosity AVANT toute extinction : extinguishEnvLight
-- appelle env:setLightColor (proto 129) qui écrit AUSSI radiosity.envColor —
-- si la capture avait lieu après, la valeur d'origine serait perdue (bug de
-- restore). Appelée en tête d'applyBlackout, avant extinguishEnvLight.
local function saveRadiosityGlobals()
	local r = getRadiosity()
	if r == nil or state.savedRadiosity ~= nil then return end
	state.savedRadiosity = {
		skyIntensity = rawget(r, 'skyIntensity'),
		envColor = readField(r, 'getEnvironmentColor', 'envColor'),
		backgroundColor = rawget(r, 'backgroundColor'),
	}
end

local function extinguishRadiosityGlobals()
	local r = getRadiosity()
	if r == nil then return false end
	saveRadiosityGlobals()
	local changed = false
	if rawget(r, 'skyIntensity') ~= 0 then
		writeField(r, 'setSkyIntensity', 'skyIntensity', 0)
		changed = true
	end
	local curEnv = readField(r, 'getEnvironmentColor', 'envColor')
	if curEnv ~= state.lastBlackEnvColor then
		local black = blackColor()
		writeField(r, 'setEnvironmentColor', 'envColor', black)
		state.lastBlackEnvColor = black
		changed = true
	end
	local curBg = rawget(r, 'backgroundColor')
	if curBg ~= state.lastBlackBackgroundColor then
		local black = blackColor()
		writeField(r, 'setBackgroundLight', 'backgroundColor', black)
		state.lastBlackBackgroundColor = black
		changed = true
	end
	return changed
end

local function flushLightmap()
	local r = getRadiosity()
	if r ~= nil and type(r.flushLightData) == 'function' then
		pcall(r.flushLightData, r, true)
	end
end

-- ---------------------------------------------------------------------------
-- Amortissement du rendu PENDANT le blackout (correctif « zones blanches »,
-- A/B parent : blackout seul suffisant et nécessaire). Mécanisme : dans une
-- scène noircie, les seules lumières restantes (cône de vue joueur Exclu par
-- design, shafts repoussés, shader NVG remplacé par GED 3538629449 avec
-- minimumLightLevel=0.3/offconelight=1.7) dépassent le seuil extractLuminance
-- (0.55) → le bloom (bloomStrength 0.65-0.8, blur) se CONCENTRE sur elles →
-- grandes pénombres additives ; le tonemap 1-exp(-sample/exposure) au plancher
-- d'exposition (computeExposure, bloom.lua.txt) les sature en blanc pur →
-- cœur blanc à arêtes dures + pénombre douce, ancré monde (captures 36/37/59).
-- Correctif réversible, APIs prouvées uniquement :
--   * computeExposure:send('exposureMin'/'exposureMax', v) — uniforms prouvés
--     (setExposureBounds, player_hurt_effect_state.lua.txt proto 132) ; on
--     remonte le plancher pour étaler la courbe de tonemap.
--   * render.getBloom/setBloom (render.lua.txt pc 272/275) — bloom coupé
--     pendant le blackout, restauré à la restore.
-- L'ordre compte : enableNVG (proto 6410) ré-écrit les bornes via
-- setExposureBounds {1.4,2.6} → le pincement est appliqué APRÈS le bloc NVG
-- (fin de apply / fin de maintain) et ré-appliqué à chaque maintain.
-- Options injectées (défaut true) : tameExposure, tameBloom.
-- ---------------------------------------------------------------------------
local function tameRenderForBlackout()
	local opts = state.options or {}
	if opts.tameExposure ~= false then
		local sh = getShaders()
		local ce = sh ~= nil and rawget(sh, 'computeExposure') or nil
		if ce ~= nil and type(ce.send) == 'function' then
			local ok1 = pcall(ce.send, ce, 'exposureMin', 3.0)
			local ok2 = pcall(ce.send, ce, 'exposureMax', 6.0)
			if ok1 and ok2 then
				state.taming.exposurePinned = true
			else
				log('taming : send bornes exposition a échoué — non pincé')
			end
		end
	end
	if opts.tameBloom ~= false then
		local r = getRender()
		if r ~= nil and type(r.getBloom) == 'function' and type(r.setBloom) == 'function' then
			if state.taming.bloomSaved == nil then
				local ok, v = pcall(r.getBloom, r)
				if ok then state.taming.bloomSaved = v end
			end
			local ok2 = pcall(r.setBloom, r, false)
			if ok2 then
				state.taming.bloomDisabled = true
			else
				log('taming : setBloom(false) a échoué')
			end
		end
	end
end

local function untameRender()
	-- Restaure l'exposition via le gestionnaire vanilla si accessible
	-- (updateExposureBounds, proto 103 : renvoie exposureNVG {1.4,2.6} ou
	-- exposureRegular {1,10} selon nvgActive) ; sinon les défauts GLSL prouvés
	-- du shader (exposureMin=0.8, exposureMax=10.0, bloom.lua.txt).
	-- NOTE : lecture protected inline (pas readFieldSafe, défini plus bas dans
	-- le fichier — référence locale avant déclaration sinon).
	local p = state.player or resolvePlayer()
	local hes = nil
	if p ~= nil then
		hes = rawget(p, 'hurtEffectState')
		if hes == nil then
			local okH, vH = pcall(function() return p.hurtEffectState end)
			if okH then hes = vH end
		end
	end
	local restored = false
	if hes ~= nil and type(hes.updateExposureBounds) == 'function' then
		local ok = pcall(hes.updateExposureBounds, hes)
		restored = (ok == true)
	end
	if not restored then
		local sh = getShaders()
		local ce = sh ~= nil and rawget(sh, 'computeExposure') or nil
		if ce ~= nil and type(ce.send) == 'function' then
			pcall(ce.send, ce, 'exposureMin', 0.8)
			pcall(ce.send, ce, 'exposureMax', 10.0)
		end
	end
	state.taming.exposurePinned = false
	local r = getRender()
	if r ~= nil and state.taming.bloomDisabled and type(r.setBloom) == 'function' then
		local saved = state.taming.bloomSaved
		pcall(r.setBloom, r, saved == nil and true or saved)
	end
	state.taming.bloomSaved = nil
	state.taming.bloomDisabled = false
end

-- ---------------------------------------------------------------------------
-- 4a) Buffers shadowMapping : noircissement + garde réversible anti-rallumage.
--     Les buffers exclus (nvgBuffer / lightSourceFog / lightSource) sont
--     ignorés ici ET dans le wrapper addActiveBuffer.
-- ---------------------------------------------------------------------------
local function isShadowBuffer(b)
	return type(b) == 'table'
		and type(b.setCastColor) == 'function'
		and type(b.getCastColor) == 'function'
		and not hasFlag(b, 'LIGHT_SOURCE')
end

local function guardBuffer(buffer)
	if buffer == nil or isExcludedBuffer(buffer) or state.guardedBufferSet[buffer] then return end
	local rawOriginal = rawget(buffer, 'setCastColor') -- nil si héritée de la classe
	local original = buffer.setCastColor               -- résolue (peut être héritée)
	if type(original) ~= 'function' then return end
	local wrapper = function(self, color)
		if isBlackoutActive() then
			return original(self, blackColor()) -- forcer le noir pendant le blackout
		end
		return original(self, color)            -- pass-through hors blackout
	end
	rawset(buffer, 'setCastColor', wrapper)
	state.guardedBufferSet[buffer] = true
	state.guardedBuffers[#state.guardedBuffers + 1] = {
		buffer = buffer,
		original = original,
		rawOriginal = rawOriginal,
		wrapper = wrapper,
	}
end

local function unguardBuffers()
	for _, entry in ipairs(state.guardedBuffers) do
		local buffer = entry.buffer
		if buffer ~= nil and rawget(buffer, 'setCastColor') == entry.wrapper then
			-- rawOriginal nil (héritée) → retire l'ombre, la méthode de classe
			-- redevient visible ; sinon restaure le champ raw d'origine.
			rawset(buffer, 'setCastColor', entry.rawOriginal)
		end
	end
	state.guardedBuffers = {}
	state.guardedBufferSet = {}
end

local function neutralizeBuffer(buffer)
	if buffer == nil or isExcludedBuffer(buffer) or state.savedBufferSet[buffer] then return end
	local originalColor = readField(buffer, 'getCastColor', 'castColor')
	state.savedBufferSet[buffer] = true
	state.savedBuffers[#state.savedBuffers + 1] = { buffer = buffer, originalColor = originalColor }
	writeField(buffer, 'setCastColor', 'castColor', blackColor())
	guardBuffer(buffer)
end

local function blackoutActiveBuffers()
	local sm = getShadowMapping()
	if sm == nil then return end
	local list = rawget(sm, 'activeBuffers')
	if type(list) ~= 'table' then return end
	-- Sans joueur résolvable, on ne peut pas distinguer les buffers
	-- d'équipement du joueur (nvgBuffer / lightSource / lightSourceFog) des
	-- lumières dynamiques : on DIFFÈRE cette passe plutôt que de risquer
	-- d'éteindre le cône NVG. maintain() la rejouera dès que le joueur est
	-- connu (state.player re-résolu à chaque maintenance).
	local p = state.player or resolvePlayer()
	if p == nil then
		if not state.deferredBuffersLogged then
			state.deferredBuffersLogged = true
			log('activeBuffers : joueur introuvable — passe différée (rejouée au maintain)')
		end
		return
	end
	state.player = p
	for _, buffer in ipairs(list) do
		if buffer ~= nil and not isExcludedBuffer(buffer) then
			local ok, err = pcall(neutralizeBuffer, buffer)
			if not ok then
				log('buffer ignoré (erreur) : ' .. tostring(err))
			end
		end
	end
end

local function restoreBuffers()
	for _, entry in ipairs(state.savedBuffers) do
		local buffer = entry.buffer
		if buffer ~= nil and entry.originalColor ~= nil then
			writeField(buffer, 'setCastColor', 'castColor', entry.originalColor)
		end
	end
end

-- Buffers possédés par des objets du monde (fire_spreading.lightCaster, etc.)
local function tryGuardOwnedBuffers(obj)
	if obj == nil or hasFlag(obj, 'LIGHT_SOURCE') or hasFlag(obj, 'LAMP') then return end
	for _, field in ipairs({ 'lightCaster', 'buffer', 'shadowBuffer' }) do
		local b = rawget(obj, field)
		if isShadowBuffer(b) and not isExcludedBuffer(b) then
			pcall(neutralizeBuffer, b)
		end
	end
end

-- ---------------------------------------------------------------------------
-- 4b) Sprites de flash (game:createFlash)
-- ---------------------------------------------------------------------------
local function neutralizeFlash(flash)
	if flash == nil or state.savedFlashSet[flash] then return end
	local originalColor = rawget(flash, 'color')
	if originalColor == nil and type(flash.getDrawColor) == 'function' then
		local ok, c = pcall(flash.getDrawColor, flash)
		if ok then originalColor = c end
	end
	state.savedFlashSet[flash] = true
	state.savedFlashes[#state.savedFlashes + 1] = { flash = flash, originalColor = originalColor }
	if type(flash.setColor) == 'function' then
		pcall(flash.setColor, flash, transparentColor())
	else
		pcall(function() flash.color = transparentColor() end)
	end
	if type(flash.disableRendering) == 'function' then
		pcall(flash.disableRendering, flash)
	end
end

local function restoreFlashes()
	for _, entry in ipairs(state.savedFlashes) do
		local flash = entry.flash
		if flash ~= nil and entry.originalColor ~= nil then
			if type(flash.setColor) == 'function' then
				pcall(flash.setColor, flash, entry.originalColor)
			else
				pcall(function() flash.color = entry.originalColor end)
			end
		end
		if flash ~= nil and type(flash.enableRendering) == 'function' then
			pcall(flash.enableRendering, flash)
		end
	end
end

-- ---------------------------------------------------------------------------
-- 4c) Wrappers réversibles sur les APIs globales
-- ---------------------------------------------------------------------------
local function detachWrapperEntry(entry)
	for i = #state.wrappers, 1, -1 do
		if state.wrappers[i] == entry then
			table.remove(state.wrappers, i)
		end
	end
	local byHolder = state.wrapperByKey[entry.holder]
	if byHolder ~= nil then
		byHolder[entry.name] = nil
	end
end

--- Enveloppe holder[name] UNE SEULE fois (garde idempotente B1) : installWrappers
-- est appelé dans apply PUIS à chaque tick de maintain — sans garde, chaque appel
-- ré-emballe la méthode (croissance O(N), +2 wrappers / 2 s, stack overflow
-- possible en endless). Si notre wrapper est déjà en place : no-op. Si un tiers a
-- réécrit la méthode entre-temps, l'ancienne entrée DS est détachée avant de
-- ré-envelopper (removeWrappers ne restaurera pas par-dessus le tiers).
local function wrapGlobal(holder, name, onActive)
	if holder == nil or type(holder[name]) ~= 'function' then return nil end
	local byHolder = state.wrapperByKey[holder]
	local existing = byHolder ~= nil and byHolder[name] or nil
	if existing ~= nil then
		if rawget(holder, name) == existing.wrapper then
			return existing -- déjà enveloppé par NOUS et toujours en place : no-op
		end
		detachWrapperEntry(existing)
	end
	local original = holder[name] -- résolu (peut être hérité)
	local wrapper = function(...)
		if isBlackoutActive() then
			return onActive(original, ...)
		end
		return original(...)
	end
	rawset(holder, name, wrapper)
	local entry = { holder = holder, name = name, original = original, wrapper = wrapper }
	state.wrappers[#state.wrappers + 1] = entry
	if state.wrapperByKey[holder] == nil then state.wrapperByKey[holder] = {} end
	state.wrapperByKey[holder][name] = entry
	return entry
end

local function installWrappers()
	local sm = getShadowMapping()
	if sm ~= nil then
		-- Bloque les NOUVELLES lumières dynamiques pendant le blackout, SAUF les
		-- buffers d'équipement du joueur (nvgBuffer / lightSourceFog / lightSource).
		local entry = wrapGlobal(sm, 'addActiveBuffer', function(original, self, buffer)
			if isExcludedBuffer(buffer) then
				return original(self, buffer)
			end
			return nil
		end)
		if entry ~= nil then state.wrapperAddActiveBuffer = entry.wrapper end
	end
	local g = getGame()
	if g ~= nil then
		local entry = wrapGlobal(g, 'createFlash', function(original, ...)
			local flash = original(...)
			if flash ~= nil then
				pcall(neutralizeFlash, flash)
			end
			return flash
		end)
		if entry ~= nil then state.wrapperCreateFlash = entry.wrapper end
	end
end

local function removeWrappers()
	for i = #state.wrappers, 1, -1 do
		local entry = state.wrappers[i]
		if entry and entry.holder ~= nil and entry.name ~= nil
			and rawget(entry.holder, entry.name) == entry.wrapper then
			rawset(entry.holder, entry.name, entry.original)
		end
		state.wrappers[i] = nil
	end
	-- Bookkeeping complet : un ré-apply après restore ré-installe exactement
	-- un wrapper par méthode (jamais de doublon).
	state.wrapperByKey = {}
	state.wrapperAddActiveBuffer = nil
	state.wrapperCreateFlash = nil
end

-- ---------------------------------------------------------------------------
-- Scan du world
-- ---------------------------------------------------------------------------
local function hasLightFlag(obj, flag) return obj[flag] == true end

local function scanObject(obj)
	local ok, emitter = pcall(hasLightFlag, obj, 'LIGHT_SOURCE')
	if ok and emitter then extinguishEmitter(obj) end
	local okLamp, lamp = pcall(hasLightFlag, obj, 'LAMP')
	if okLamp and lamp then extinguishLamp(obj) end
	if className(obj) == 'flash' then neutralizeFlash(obj) end
	tryGuardOwnedBuffers(obj)
end

-- En partie, la carte est balayée par tranches : ~10 000 objets d'un seul coup
-- toutes les deux secondes se sentaient.
local SCAN_SLICE = 500

local function continueScan(limit)
	local scan = state.scan
	if scan == nil then return end
	local list, i = scan.list, scan.next
	local last = math.min(#list, i + limit - 1)
	while i <= last do
		local obj = list[i]
		if obj ~= nil then
			local ok, err = pcall(scanObject, obj)
			if not ok then log('objet ignoré (erreur) : ' .. tostring(err)) end
		end
		i = i + 1
	end
	scan.next = i
	if i > #list then state.scan = nil end
end

local function scanWorldObjects(world, sliced)
	state.scan = nil
	if world == nil then return end
	local list = nil
	if type(world.getObjects) == 'function' then
		local ok, v = pcall(world.getObjects, world)
		if ok then list = v end
	end
	if list == nil then list = rawget(world, 'objects') end
	if type(list) ~= 'table' then return end
	state.scan = { list = list, next = 1 }
	continueScan(sliced and SCAN_SLICE or math.huge)
end

-- Retourne true si quelque chose a pu être traité (world ou radiosity présent).
local function applyBlackout(world, sliced)
	local handled = false
	-- Capture des globales AVANT extinguishEnvLight (setLightColor écrit aussi
	-- radiosity.envColor — voir saveRadiosityGlobals).
	saveRadiosityGlobals()
	if world ~= nil then
		scanWorldObjects(world, sliced)
		extinguishEnvLight(world)
		handled = true
	end
	local globalsChanged = extinguishRadiosityGlobals()
	blackoutActiveBuffers()
	if getRadiosity() ~= nil then handled = true end
	-- flushLightmap CONDITIONNEL : 1ère application ou globales réellement
	-- modifiées (maintenance fréquente sans coût inutile).
	if (not state.applied) or globalsChanged then
		flushLightmap()
	end
	return handled
end

-- ---------------------------------------------------------------------------
-- Restauration du blackout
-- ---------------------------------------------------------------------------
local function restoreAllBlackout()
	for _, entry in ipairs(state.savedEmitters) do
		local obj = entry.obj
		if obj ~= nil and entry.wasEnabled then
			if type(obj.setEnabled) == 'function' then
				pcall(obj.setEnabled, obj, true)
			else
				callMethod(obj, 'enable')
			end
		end
	end
	for _, entry in ipairs(state.savedLamps) do
		local lamp = entry.lamp
		if lamp ~= nil and entry.wasEnabled and type(lamp.setEnabled) == 'function' then
			pcall(lamp.setEnabled, lamp, true)
		end
	end
	local env = state.savedEnv
	if env ~= nil and env.obj ~= nil then
		local obj = env.obj
		if env.ambientLightLevel ~= nil then
			writeField(obj, 'setAmbientLightLevel', 'ambientLightLevel', env.ambientLightLevel)
		end
		if env.ambientLightLevelInner ~= nil then
			writeField(obj, 'setAmbientLightLevelInner', 'ambientLightLevelInner', env.ambientLightLevelInner)
		end
		if env.lightIntensityDay ~= nil then
			writeField(obj, 'setLightIntensityDay', 'lightIntensityDay', env.lightIntensityDay)
		end
		if env.lightIntensity ~= nil then
			writeField(obj, 'setLightIntensity', 'lightIntensity', env.lightIntensity)
		end
		if env.computeActive ~= nil then
			writeField(obj, 'setComputeActive', 'computeActive', env.computeActive)
		end
		-- Restaure la couleur SOURCE du env light (setLightColor vanilla pose
		-- castColor + radiosity.envColor, proto 129) puis skyColor.
		if env.castColor ~= nil then
			if type(obj.setLightColor) == 'function' then
				pcall(obj.setLightColor, obj, env.castColor)
			else
				writeField(obj, 'setCastColor', 'castColor', env.castColor)
			end
		end
		if env.skyColor ~= nil then
			writeField(obj, 'setSkyColor', 'skyColor', env.skyColor)
		end
		if env.wasEnabled and type(obj.setEnabled) == 'function' then
			pcall(obj.setEnabled, obj, true)
		end
		-- Recolore la lightData avec les valeurs restaurées (proto 1275).
		if type(obj.updateLightDataColor) == 'function' then
			pcall(obj.updateLightDataColor, obj)
		end
	end
	local sr = state.savedRadiosity
	local r = getRadiosity()
	if sr ~= nil and r ~= nil then
		if sr.skyIntensity ~= nil then
			writeField(r, 'setSkyIntensity', 'skyIntensity', sr.skyIntensity)
		end
		if sr.envColor ~= nil then
			writeField(r, 'setEnvironmentColor', 'envColor', sr.envColor)
		end
		if sr.backgroundColor ~= nil then
			writeField(r, 'setBackgroundLight', 'backgroundColor', sr.backgroundColor)
		end
	end
	-- Couleurs des buffers et des flashs (méthodes déjà restaurées par
	-- unguardBuffers, appelé AVANT restoreAllBlackout dans restore()).
	restoreBuffers()
	restoreFlashes()
	-- La restauration des globales rallume l'ambiance : on recompose une fois.
	flushLightmap()
end

local function clearSaved()
	state.savedEmitters = {}
	state.savedEmitterSet = {}
	state.scan = nil
	state.savedLamps = {}
	state.savedLampSet = {}
	state.savedEnv = nil
	state.savedRadiosity = nil
	state.savedBuffers = {}
	state.savedBufferSet = {}
	state.savedFlashes = {}
	state.savedFlashSet = {}
	state.lastBlackEnvColor = nil
	state.lastBlackBackgroundColor = nil
	state._blackColor = nil
	state.deferredBuffersLogged = false
end

local function neutralizedCount()
	return #state.savedEmitters + #state.savedLamps
		+ #state.savedBuffers + #state.savedFlashes
		+ (state.savedEnv and 1 or 0) + (state.savedRadiosity and 1 or 0)
end

-- ---------------------------------------------------------------------------
-- 5) Fog of war fidèle
--    Chaîne vanilla : game.fogOfWar + render:setupActorShaders (mutator
--    'fogofwar', difficulty.lua protos 1220/1225) PUIS creation du buffer de
--    visibilité joueur (setupFogOfWarBuffer, proto 1278) qui branche
--    radiosity:setupFogOfWar + shaders.actorHueShiftFOW. Sans buffer, le flag
--    seul rendrait les acteurs invisibles partout (shader FOW discard si
--    sample 0) : en cas d'échec on RESTAURE le flag et on replie sur le
--    blackout seul, journalisé, ok=false.
--    fogOfWarBlind n'est JAMAIS posé (écran noir total vanilla, non désiré).
-- ---------------------------------------------------------------------------
local function pcallSetupActorShaders()
	local r = getRender()
	if r ~= nil and type(r.setupActorShaders) == 'function' then
		pcall(r.setupActorShaders, r)
	end
end

-- Lecture de champ protégée : rawget d'abord, repli sur un index pcallé
-- (champs éventuellement stockés via metatable). Utilisée pour la
-- vérification de la chaîne FOW et les contrôles d'intégrité.
local function readFieldSafe(obj, field)
	if obj == nil then return nil end
	local v = rawget(obj, field)
	if v ~= nil then return v end
	local ok, v2 = pcall(function() return obj[field] end)
	if ok then return v2 end
	return nil
end

-- Vérification de la chaîne FOW vanilla — champs PROUVÉS par les dumps
-- (radiosity.lua.txt) :
--   * radiosity.fowProxyBuffer       — créé dans setupFogOfWar (proto ligne 220,
--     pc 30). La passe additive de radiosity.draw (pc 290-323 : setCanvas(
--     renderBuffer), shader fowMaskRender, blend 'add', setColor(255,255,255,
--     255), draw(fowProxyBuffer)) est gatée UNIQUEMENT par game.fogOfWar.
--   * fogOfWarRenderer.fowBuffer     — posé par setFOW (proto ligne 101, pc 6) :
--     prouve que setupFogOfWar a reçu le buffer. Sinon le sampler 'fogOfWar'
--     de fowMaskRender n'est JAMAIS envoyé (notifyFOWShaders ne tourne pas) →
--     lecture indéfinie (blanc par défaut) → passe additive NON masquée.
--   * fogOfWarRenderer.fowBufferPong — créé par setupFOWBuffers (proto ligne
--     108) qui appelle notifyFOWShaders : prouve que les shaders ont reçu le
--     masque de visibilité.
-- Sans ces trois maillons, la passe additive ajoute de la lumière non masquée
-- dans la lightmap à chaque frame (et fowProxyBuffer n'est clearé que dans
-- fogOfWarRenderer:draw, qui peut échouer AVANT le clear) → zones BLANCHES
-- surexposées persistantes/croissantes (bloqueur playtest). D'où cette
-- vérification stricte : chaîne incomplète = teardown + repli blackout seul.
local function fowChainStatus()
	local r = getRadiosity()
	local st = { readable = false, proxy = false, buffer = false, pong = false, ok = false }
	if r == nil then return st end
	st.readable = true
	st.proxy = readFieldSafe(r, 'fowProxyBuffer') ~= nil
	local fr = readFieldSafe(r, 'fogOfWarRenderer')
	if fr ~= nil then
		st.buffer = readFieldSafe(fr, 'fowBuffer') ~= nil
		st.pong = readFieldSafe(fr, 'fowBufferPong') ~= nil
	end
	st.ok = st.proxy and st.buffer and st.pong
	return st
end

-- Teardown FOW COMPLET (prouvé) : destroyFOWCone/removeBuffer + removeFogOfWar
-- (proto ligne 246 : priorityRenderer:remove + release puis nil de
-- fowProxyBuffer) + restauration du flag game.fogOfWar + resynchronisation des
-- shaders acteurs. À utiliser dès que la chaîne est incomplète : ne JAMAIS
-- laisser game.fogOfWar=true avec une chaîne cassée.
local function teardownFOWHard(player, reason)
	local res = { tornDown = false, flagRestored = false, errors = {} }
	local g = getGame()
	local r = getRadiosity()
	if player ~= nil and type(player.destroyFOWCone) == 'function' then
		local ok, err = pcall(player.destroyFOWCone, player)
		if ok then res.tornDown = true
		else table.insert(res.errors, 'destroyFOWCone: ' .. tostring(err)) end
	elseif state.fow.buffer ~= nil then
		local sm = getShadowMapping()
		if sm ~= nil then
			if type(sm.removeBuffer) == 'function' then pcall(sm.removeBuffer, sm, state.fow.buffer) end
			if type(sm.stopRenderingBuffer) == 'function' then pcall(sm.stopRenderingBuffer, sm, state.fow.buffer) end
			res.tornDown = true
		end
	end
	-- removeFogOfWar dès que le setup a eu lieu (marqueur radiositySetup) OU
	-- qu'un fowProxyBuffer existe (setup partiel non marqué) : il désenregistre
	-- aussi le renderer du priorityRenderer, pas seulement le proxy.
	if r ~= nil and type(r.removeFogOfWar) == 'function'
		and (state.fow.radiositySetup or readFieldSafe(r, 'fowProxyBuffer') ~= nil) then
		local ok, err = pcall(r.removeFogOfWar, r)
		if ok then res.tornDown = true
		else table.insert(res.errors, 'removeFogOfWar: ' .. tostring(err)) end
	end
	if player ~= nil and state.fow.buffer ~= nil
		and readFieldSafe(player, 'lightSourceFog') == state.fow.buffer then
		rawset(player, 'lightSourceFog', nil)
		pcall(function() player.lightSourceFog = nil end)
	end
	if g ~= nil and state.fow.saved
		and readFieldSafe(g, 'fogOfWar') ~= state.fow.savedValue then
		rawset(g, 'fogOfWar', state.fow.savedValue)
		res.flagRestored = true
	end
	state.fow.createdByUs = false
	state.fow.radiositySetup = false
	state.fow.verified = false
	state.fow.buffer = nil
	state.fow.mode = nil
	pcallSetupActorShaders()
	if reason ~= nil then
		log('FOW : teardown complet — ' .. tostring(reason))
	end
	return res
end

-- Chemin manuel de repli : séquence exacte du proto player_controller.lua
-- ligne 1278 (setupFogOfWarBuffer), utilisée si la méthode joueur est absente.
local function manualFOW(player)
	if player == nil then return false, 'joueur absent' end
	local sm = getShadowMapping()
	if sm == nil or type(sm.createFogOfWarBuffer) ~= 'function' then
		return false, 'shadowMapping.createFogOfWarBuffer absent'
	end
	local r = getRadiosity()
	if r == nil or type(r.setupFogOfWar) ~= 'function' then
		return false, 'radiosity.setupFogOfWar absent'
	end
	local sh = getShaders()
	if sh == nil or sh.actorHueShiftFOW == nil then
		return false, 'shaders.actorHueShiftFOW absent'
	end
	local scrW = getScreenW()
	local scrH = getScreenH()
	if type(scrW) ~= 'number' or type(scrH) ~= 'number' then
		return false, 'dimensions écran absentes'
	end
	if type(player.destroyFOWCone) == 'function' then
		pcall(player.destroyFOWCone, player)
	end
	local cam = getCamera()
	local scaleX = (cam ~= nil and type(cam.scaleX) == 'number') and cam.scaleX or 1
	local scaleY = (cam ~= nil and type(cam.scaleY) == 'number') and cam.scaleY or scaleX
	local pad = rawget(player, 'fogOfWarPad')
	if type(pad) ~= 'number' then pad = 0.2 end
	local padW = scrW * pad / scaleX
	local padH = scrH * pad / scaleX
	local w = scrW / scaleX + padW
	local h = scrH / scaleY + padH
	local TYPES = rawget(sm, 'TYPES') or {}
	local ok, buffer = pcall(sm.createFogOfWarBuffer, sm, w, h, TYPES.FOGOFWAR)
	if not ok or buffer == nil then
		return false, 'createFogOfWarBuffer: ' .. tostring(buffer)
	end
	local function step(name, fn)
		local okStep, errStep = pcall(fn)
		if not okStep then
			log('FOW manuel : étape ' .. name .. ' a échoué : ' .. tostring(errStep))
		end
		return okStep
	end
	step('disableVisibilityGrid', function() return buffer:disableVisibilityGrid() end)
	step('setRange', function() return buffer:setRange(math.max(w, h)) end)
	step('setFOV', function() return buffer:setFOV(360) end)
	step('setOwner', function() return buffer:setOwner(player) end)
	step('setPhysicsWorld', function() return buffer:setPhysicsWorld(rawget(player, 'physics')) end)
	step('setHeightValue', function() return buffer:setHeightValue(rawget(player, 'flashlightHeight')) end)
	step('setCastColor', function() return buffer:setCastColor(player:getViewConeColor()) end)
	step('setHideOwner', function() return buffer:setHideOwner(true) end)
	step('setConeFalloff', function() return buffer:setConeFalloff(0.7) end)
	step('setRenderLight', function() return buffer:setRenderLight(false) end)
	step('setMainShader', function()
		return buffer:setMainShader(sh.shadowmapDepthRenderNoConeFOW, sh.shadowmapDepthRenderNoConeFOWTiled)
	end)
	step('initObstacleSkipBuffer', function() return buffer:initObstacleSkipBuffer() end)
	rawset(buffer, 'debug', true)
	step('padData', function()
		local smap = buffer:getShadowMap()
		local dw, dh = smap:getDimensions()
		rawset(buffer, 'padData', { dw, dh, padW, padH })
		return true
	end)
	rawset(player, 'lightSourceFog', buffer)
	local okSetup, errSetup = pcall(r.setupFogOfWar, r, buffer)
	if not okSetup then
		rawset(player, 'lightSourceFog', nil)
		if type(sm.removeBuffer) == 'function' then pcall(sm.removeBuffer, sm, buffer) end
		if type(sm.stopRenderingBuffer) == 'function' then pcall(sm.stopRenderingBuffer, sm, buffer) end
		return false, 'radiosity.setupFogOfWar: ' .. tostring(errSetup)
	end
	state.fow.radiositySetup = true
	state.fow.buffer = buffer
	pcall(function() sh.actorHueShiftFOW:send('fogOfWar', buffer:getShadowMap()) end)
	return true, 'manual'
end

-- reapply=true : recréation en maintenance (ne re-capture pas savedValue et
-- ignore le raccourci « preexisting »).
local function applyFOW(player, reapply)
	local g = getGame()
	if g == nil then return false, 'game absent' end
	if not state.fow.saved then
		state.fow.savedValue = rawget(g, 'fogOfWar')
		state.fow.saved = true
		state.fow.preexisting = (state.fow.savedValue == true)
			or (player ~= nil and rawget(player, 'lightSourceFog') ~= nil)
	end
	if state.fow.preexisting and not reapply then
		-- FOW déjà actif (mutator vanilla) : on ne démonte rien, on s'assure
		-- juste que les shaders acteurs sont en mode FOW.
		pcallSetupActorShaders()
		state.fow.mode = 'preexisting'
		return true, 'preexisting'
	end
	rawset(g, 'fogOfWar', true) -- la méthode vanilla lit ce flag et retourne si faux
	local mode = nil
	if player ~= nil and type(player.setupFogOfWarBuffer) == 'function' then
		local ok, err = pcall(player.setupFogOfWarBuffer, player)
		if ok and readFieldSafe(player, 'lightSourceFog') ~= nil then
			mode = 'player'
			state.fow.buffer = readFieldSafe(player, 'lightSourceFog')
			-- setupFogOfWarBuffer appelle radiosity:setupFogOfWar en interne
			state.fow.radiositySetup = true
		else
			log('FOW : player:setupFogOfWarBuffer a échoué ou n a pas créé de buffer ('
				.. tostring(err) .. ') — tentative du chemin manuel')
			if type(player.destroyFOWCone) == 'function' then
				pcall(player.destroyFOWCone, player)
			end
			rawset(player, 'lightSourceFog', nil)
			-- Setup PARTIEL possible : la méthode joueur a pu appeler
			-- radiosity:setupFogOfWar (fowProxyBuffer créé, renderer enregistré)
			-- avant d échouer. On démonte la chaîne radiosity AVANT le repli
			-- manuel pour éviter double setup / renderer dupliqué / canvas fuité
			-- (passe additive non masquée → zones blanches surexposées).
			local r = getRadiosity()
			if r ~= nil and type(r.removeFogOfWar) == 'function'
				and readFieldSafe(r, 'fowProxyBuffer') ~= nil then
				pcall(r.removeFogOfWar, r)
				state.fow.radiositySetup = false
				log('FOW : setup partiel détecté (fowProxyBuffer présent) — removeFogOfWar avant repli manuel')
			end
		end
	end
	if mode == nil then
		local okB, errB = manualFOW(player)
		if okB then
			mode = 'manual'
		else
			log('FOW : construction manuelle impossible : ' .. tostring(errB))
		end
	end
	if mode == nil then
		-- Échec complet : NE PAS laisser game.fogOfWar=true sans buffer
		-- (les acteurs deviendraient invisibles partout). Repli blackout seul.
		rawset(g, 'fogOfWar', state.fow.savedValue)
		pcallSetupActorShaders()
		return false, 'indisponible'
	end
	-- CORRECTIF Surexposition Blanche (bloqueur playtest) : on VÉRIFIE la
	-- chaîne FOW complète avant de déclarer le FOW appliqué. La passe additive
	-- fowMaskRender de radiosity.draw est gatée uniquement par game.fogOfWar ;
	-- avec une chaîne incomplète (sampler 'fogOfWar' jamais envoyé, ou
	-- fowProxyBuffer jamais clearé), elle ajoute de la lumière NON masquée à
	-- chaque frame → zones blanches persistantes/croissantes. Chaîne
	-- incomplète → teardown complet + repli blackout seul (ok=false honnête).
	local st = fowChainStatus()
	if not st.ok then
		teardownFOWHard(player, 'chaîne FOW incomplète (proxy=' .. tostring(st.proxy)
			.. ' buffer=' .. tostring(st.buffer) .. ' pong=' .. tostring(st.pong)
			.. ') — repli blackout seul')
		return false, 'chaîne FOW incomplète (proxy=' .. tostring(st.proxy)
			.. ' buffer=' .. tostring(st.buffer) .. ' pong=' .. tostring(st.pong) .. ')'
	end
	state.fow.createdByUs = true
	state.fow.mode = mode
	state.fow.verified = true
	pcallSetupActorShaders()
	return true, mode
end

local function restoreFOW(player)
	local res = { tornDown = false, flagRestored = false, errors = {} }
	local g = getGame()
	if state.fow.createdByUs then
		if player ~= nil and type(player.destroyFOWCone) == 'function' then
			local ok, err = pcall(player.destroyFOWCone, player)
			if ok then res.tornDown = true
			else table.insert(res.errors, 'destroyFOWCone: ' .. tostring(err)) end
		elseif state.fow.buffer ~= nil then
			local sm = getShadowMapping()
			if sm ~= nil then
				if type(sm.removeBuffer) == 'function' then pcall(sm.removeBuffer, sm, state.fow.buffer) end
				if type(sm.stopRenderingBuffer) == 'function' then pcall(sm.stopRenderingBuffer, sm, state.fow.buffer) end
				res.tornDown = true
			end
		end
		-- removeFogOfWar si le setup a eu lieu OU si un fowProxyBuffer existe
		-- encore (setup partiel non marqué) — sinon la passe additive resterait
		-- active avec un proxy fuité.
		local r = getRadiosity()
		if r ~= nil and type(r.removeFogOfWar) == 'function'
			and (state.fow.radiositySetup or readFieldSafe(r, 'fowProxyBuffer') ~= nil) then
			local ok, err = pcall(r.removeFogOfWar, r)
			if not ok then table.insert(res.errors, 'removeFogOfWar: ' .. tostring(err)) end
		end
		if player ~= nil and state.fow.buffer ~= nil
			and readFieldSafe(player, 'lightSourceFog') == state.fow.buffer then
			rawset(player, 'lightSourceFog', nil)
		end
		state.fow.verified = false
	end
	if g ~= nil and state.fow.saved and rawget(g, 'fogOfWar') ~= state.fow.savedValue then
		rawset(g, 'fogOfWar', state.fow.savedValue)
		res.flagRestored = true
	end
	-- Resynchronise les shaders acteurs avec le flag restauré.
	pcallSetupActorShaders()
	return res
end

-- ---------------------------------------------------------------------------
-- 6) NVG vanilla par défaut
--    Capability ajoutée SEULEMENT si absente (jamais retirée si préexistante
--    ou gérée par un autre mod type GED). Activation APRÈS le blackout,
--    protégée, avec vérification honnête (getNVGActive). Suivi de ce que ce
--    module a ajouté pour une restauration chirurgicale.
-- ---------------------------------------------------------------------------
-- ---------------------------------------------------------------------------
-- 4c) Éblouissement de la vision nocturne.
--     performNVG (game/shaders/desaturate_vignette.lua, repris tel quel par GED
--     dans nvg_shader.lua) amplifie la lumière à la puissance 3 environ, et
--     l'exposition NVG est plafonnée à 2,6 : le sol sous un lampadaire vaut
--     plusieurs dizaines de fois le blanc, et le bloom l'étale encore.
--     On comprime ce qui dépasse un seuil, avant le bloom ; le reste de l'image
--     est inchangé. Seuil 0 (valeur par défaut du shader) = image du jeu.
--     Un feu (lumière chaude : bidon, cocktail, fusée) sortait en grand disque
--     vert opaque. dsFireKeep rend à ce qu'il éclaire ses couleurs normales
--     (image de la scène x lumière, plafonnée), sans amplification.
-- ---------------------------------------------------------------------------
local NVG_SHADERS = { 'nightvision', 'nightvisionHurt' }
local GLARE_HEAD = 'vec4 performNVG('
local GLARE_LINE = 'return vec4(max(vec3(0.0), vec3(combined, combined, combined))'
	.. ' * nvgColorMult * nvgColorScalar * strength, sampled.a);'
local GLARE_UNIFORMS = [[uniform float dsGlareKnee = 0.0;
	uniform float dsGlareSlope = 1.0;
	uniform float dsFireKeep = 0.0;
	uniform float dsGlarePeak = 0.0;
	]]
local GLARE_CODE = [[vec3 dsGlow = max(vec3(0.0), vec3(combined, combined, combined)) * nvgColorMult * nvgColorScalar * strength;
		float dsPeak = max(dsGlow.r, max(dsGlow.g, dsGlow.b));
		if (dsGlareKnee > 0.0 && dsPeak > dsGlareKnee) {
			float dsTo = dsGlareKnee + dsGlareSlope * log(1.0 + (dsPeak - dsGlareKnee) / dsGlareSlope);
			// Plafond approché en douceur : le bloom du jeu ne peut plus en faire un voile blanc.
			if (dsGlarePeak > dsGlareKnee) {
				float dsRoom = dsGlarePeak - dsGlareKnee;
				dsTo = dsGlareKnee + dsRoom * (1.0 - exp(-(dsTo - dsGlareKnee) / dsRoom));
			}
			dsGlow *= dsTo / dsPeak;
		}
		#ifdef LIGHTING
		if (dsFireKeep > 0.0) {
			vec3 dsLit = Texel(lightmap, uv).rgb;
			// Chaude : rouge >= vert, et bleu sous 35 à 50 % du rouge.
			float dsFire = dsFireKeep * step(dsLit.g, dsLit.r) * smoothstep(0.15, 0.4, dsLit.r)
				* (1.0 - smoothstep(0.35, 0.5, dsLit.b / max(dsLit.r, 0.0001)));
			// Les images qui émettent (flammes) ne sont pas éclairées une seconde fois.
			vec3 dsNormal = Texel(skipLightBuffer, uv).r > 0.0 ? sampled.rgb : sampled.rgb * dsLit;
			dsGlow = mix(dsGlow, min(dsNormal, vec3(dsGlarePeak > 0.0 ? min(dsGlarePeak, 1.5) : 1.5)), dsFire);
		}
		#endif
		return vec4(dsGlow, sampled.a);]]

local function replaceOnce(text, target, replacement)
	local first, last = text:find(target, 1, true)
	if not first then return nil end
	return text:sub(1, first - 1) .. replacement .. text:sub(last + 1)
end

--- Code d'un shader NVG avec la compression, ou nil si la formule est inconnue.
function lighting.glareCode(code)
	if type(code) ~= 'table' then return nil end
	local out, found = {}, false
	for index, part in pairs(code) do
		out[index] = part
		if type(part) == 'string' and not found then
			local patched = replaceOnce(part, GLARE_LINE, GLARE_CODE)
			patched = patched and replaceOnce(patched, GLARE_HEAD, GLARE_UNIFORMS .. GLARE_HEAD)
			if patched then out[index], found = patched, true end
		end
	end
	return found and out or nil
end

local function sendGlareTo(shader, knee, slope, peak)
	shader:sendIfPresent('dsGlareKnee', knee)
	shader:sendIfPresent('dsGlareSlope', slope)
	shader:sendIfPresent('dsFireKeep', knee > 0 and 1 or 0)
	shader:sendIfPresent('dsGlarePeak', peak or 0)
end

--- Envoie le réglage aux deux shaders. knee 0 = image du jeu.
local function sendGlare(knee, slope, peak)
	state.glareSent = { knee, slope, peak or 0 }
	for _, name in ipairs(NVG_SHADERS) do
		pcall(function() sendGlareTo(getShaders()[name], knee, slope, peak) end)
	end
end

--- Compile les deux shaders NVG avec la compression, une fois par lancement du
-- jeu : le code modifié reste dans render.compileableShaders, donc une
-- recompilation du jeu (options graphiques) la conserve. Rien n'est remplacé
-- tant que les deux n'ont pas compilé.
local function installGlare()
	local r, sh = getRender(), getShaders()
	if state.glareFailed or not r or not sh
		or type(r.compileableShaders) ~= 'table' or type(r._compileShader) ~= 'function' then
		return false
	end
	local jobs = {}
	for _, entry in ipairs(r.compileableShaders) do
		if entry.shaderName == NVG_SHADERS[1] or entry.shaderName == NVG_SHADERS[2] then
			local present = false
			for _, part in pairs(entry.code) do
				present = present or (type(part) == 'string' and part:find('dsGlareKnee', 1, true) ~= nil)
			end
			if not present then
				local code = lighting.glareCode(entry.code)
				if not code then error('formule NVG inconnue dans ' .. entry.shaderName) end
				jobs[#jobs + 1] = { entry = entry, code = code, shader = r:_compileShader(code) }
			end
		end
	end
	if #jobs == 0 then return true end
	for _, job in ipairs(jobs) do
		job.entry.code = job.code
		-- Une recompilation (résolution, options) remet les uniforms à zéro.
		local onCompile = job.entry.onCompile
		job.entry.onCompile = function(shader, ...)
			if onCompile then onCompile(shader, ...) end
			if state.glareSent then pcall(sendGlareTo, shader, unpack(state.glareSent)) end
		end
		if job.entry.onCompile then job.entry.onCompile(job.shader) end
		if r.brightness then job.shader:sendIfPresent('brightness', r.brightness) end
		sh[job.entry.shaderName] = job.shader
	end
	-- Même suite que render.attemptRecompileShader : le jeu puis les autres mods
	-- renvoient leurs réglages aux nouveaux shaders.
	local owner = getPlayerActorClass()
	owner = owner and owner.hurtEffectState or nil
	if owner and type(owner.onRenderChanged) == 'function' then owner:onRenderChanged() end
	local bus = deps.events or events
	if bus and type(bus.fire) == 'function' and r.EVENTS and r.EVENTS.SHADERS_COMPILED then
		bus:fire(r.EVENTS.SHADERS_COMPILED)
	end
	return true
end

local function applyGlare()
	local glare = state.options and state.options.nvgGlare
	local knee = type(glare) == 'table' and tonumber(glare.knee) or 0
	if knee <= 0 then return false end
	local ok, err = pcall(installGlare)
	if not ok then
		state.glareFailed = true
		log('NVG : éblouissement non corrigé : ' .. tostring(err))
		return false
	end
	sendGlare(knee, math.max(0.01, tonumber(glare.slope) or 0.3), tonumber(glare.peak))
	return err
end

--- Anti-éblouissement seul, sans rien allumer : lunettes du jeu en mode zombie.
-- nil rend l'image du jeu.
function lighting.softenGlare(glare)
	if not glare then
		if state.zombieGlare then sendGlare(0, 0.3) end
		state.zombieGlare = nil
		return false
	end
	if state.glareFailed then return false end
	local ok, installed = pcall(installGlare)
	if not ok then
		state.glareFailed = true
		log('NVG : éblouissement non corrigé : ' .. tostring(installed))
		return false
	end
	if not installed then return false end
	state.zombieGlare = true
	sendGlare(tonumber(glare.knee) or 0, math.max(0.01, tonumber(glare.slope) or 0.3),
		tonumber(glare.peak))
	return true
end

local function nvgCapability()
	local cls = getPlayerActorClass()
	if cls ~= nil and cls.CAPABILITIES ~= nil then
		return cls.CAPABILITIES.NVG
	end
	return nil
end

--- R2) Détection de GED 3538629449 par marqueurs PROUVABLES dans les sources
-- installées (aucune API inventée) : nvg_base.lua pose `game.__gedNVGBase` et
-- nvg_compat.lua pose `game.__gedNVGCompat` à chaque chargement de GED.
-- Lunettes équipées : API réelle GED `playerActor:playerHasNVG()` (nvg_behavior.lua,
-- retourne la variante ou nil), repli sur les ids prouvés nvb.lua/nvq.lua via
-- hasWeapon. Retourne { active, goggles, goggleId }.
local function detectGED(player)
	local res = { active = false, goggles = false, goggleId = nil }
	local g = getGame()
	if g == nil then return res end
	if rawget(g, '__gedNVGBase') ~= nil or rawget(g, '__gedNVGCompat') ~= nil then
		res.active = true
	end
	if not res.active or player == nil then return res end
	if type(player.playerHasNVG) == 'function' then
		local ok, variant = pcall(player.playerHasNVG, player)
		if ok and variant ~= nil then
			res.goggles = true
			res.goggleId = (type(variant) == 'table' and variant.id) or tostring(variant)
		end
	elseif type(player.hasWeapon) == 'function' then
		for _, id in ipairs({ 'nvb', 'nvq' }) do
			local ok, has = pcall(player.hasWeapon, player, id)
			if ok and has == true then
				res.goggles = true
				res.goggleId = id
				break
			end
		end
	end
	return res
end

--- Activation NVG (R1) : enableNVG(true) DIRECT en premier (pattern GED) —
-- activation immédiate et vérifiable par getNVGActive, SANS empiler
-- useNVGState (dont le toggle différé pourrait donner on→off après un
-- verified=true). attemptNightvision UNIQUEMENT en repli si enableNVG est
-- absent ; dans ce cas l'effet est différé → aucun faux « verified ».
local function activateNVG(player, res)
	local wasActive = false
	if type(player.getNVGActive) == 'function' then
		local ok, v = pcall(player.getNVGActive, player)
		if ok then wasActive = (v == true) end
	end
	state.nvg.wasActive = wasActive
	if wasActive then
		res.applied = true
		res.verified = true
		return res
	end
	local function readActive()
		if type(player.getNVGActive) ~= 'function' then return nil end
		local ok, v = pcall(player.getNVGActive, player)
		if ok then return (v == true) end
		return nil
	end
	local attempted = nil
	local active = readActive()
	if active == false and type(player.enableNVG) == 'function' then
		local ok, err = pcall(player.enableNVG, player, true)
		if ok then
			attempted = 'enableNVG'
		else
			res.error = 'enableNVG: ' .. tostring(err)
			log('NVG : enableNVG a échoué : ' .. tostring(err))
		end
		active = readActive()
	end
	if active == false and res.error == nil and type(player.enableNVG) ~= 'function'
		and type(player.attemptNightvision) == 'function' then
		-- Repli différé : on ne prétend AUCUN succès vérifié.
		local ok, err = pcall(player.attemptNightvision, player)
		if ok then
			attempted = 'attemptNightvision'
			active = readActive()
			if active == false then
				res.error = 'activation NVG différée via attemptNightvision (enableNVG absent) — non vérifiée'
				log('NVG : ' .. res.error)
				return res
			end
		else
			res.error = 'attemptNightvision: ' .. tostring(err)
			log('NVG : attemptNightvision a échoué : ' .. tostring(err))
		end
	end
	if active == true then
		res.applied = true
		res.verified = true
		res.enabledByUs = true
		state.nvg.enabledByUs = true
	elseif active == nil and attempted ~= nil then
		-- Pas de getter : activation demandée mais non vérifiable — verified=false
		-- journalisé honnêtement (pas de faux succès).
		res.applied = true
		res.verified = false
		res.enabledByUs = true
		state.nvg.enabledByUs = true
		log('NVG : activation demandée via ' .. tostring(attempted)
			.. ' sans getter de vérification (verified=false)')
	elseif res.error == nil then
		res.error = (attempted == nil)
			and 'aucune API d activation NVG disponible (enableNVG/attemptNightvision absentes)'
			or ('NVG non actif après ' .. tostring(attempted))
		log('NVG : ' .. res.error)
	end
	return res
end

--- Rend au jeu sa remise à zéro de début de cinématique.
local function releaseNVGInScenes()
	local held = state.nvg.scene
	state.nvg.scene = nil
	if held and rawget(held.player, 'onCutsceneReseting') == held.ours then
		rawset(held.player, 'onCutsceneReseting', held.previous)
	end
end

--- Laisse les lunettes comme elles sont quand une cinématique commence.
-- playerActor:onCutsceneReseting (player_controller.lua ligne 2858) les coupe,
-- puis arrête le joueur et son tir : seule la coupure est retirée.
local function keepNVGInScenes(player)
	local held = state.nvg.scene
	if held and held.player == player then return end
	releaseNVGInScenes()
	local original = player.onCutsceneReseting
	if type(original) ~= 'function' then return end
	local function ours(self, ...)
		local own = rawget(self, 'disableNVG')
		rawset(self, 'disableNVG', function() end)
		local ok, err = pcall(original, self, ...)
		rawset(self, 'disableNVG', own)
		if not ok then error(err, 0) end
	end
	state.nvg.scene = { player = player, ours = ours,
		previous = rawget(player, 'onCutsceneReseting') }
	rawset(player, 'onCutsceneReseting', ours)
end

--- Les lunettes du jeu restent allumées pendant les scènes, sans le mutator aussi (ANTIDOTE).
-- Sans effet si elles sont éteintes. Rendu par releaseGoggles ou restore.
function lighting.keepGoggles(player)
	if player then keepNVGInScenes(player) end
end
function lighting.releaseGoggles() releaseNVGInScenes() end

local function applyNVG(player)
	local res = { applied = false, capabilityAdded = false, enabledByUs = false,
		verified = false, error = nil, gedActive = false, gedManaged = false }
	if player == nil then
		res.error = 'joueur absent'
		return res
	end
	local cap = nvgCapability()
	if cap == nil then
		res.error = 'playerActor.CAPABILITIES.NVG absent'
		return res
	end
	state.nvg.capability = cap
	keepNVGInScenes(player)
	-- Avant l'activation : elle envoie ses réglages aux shaders en place.
	res.glare = applyGlare()
	-- R2) Conflit GED détecté AVANT toute touche à la capability.
	local ged = detectGED(player)
	if ged.active then
		res.gedActive = true
		state.nvg.gedActive = true
	end
	if ged.active and not ged.goggles then
		-- Sans lunettes, le cône du shader GED est nul : on l'ouvre en entier
		-- (le noir hors du champ de vision est l'affaire de darkness.lua), puis
		-- on suit le chemin vanilla. GED renvoie ses propres valeurs dès qu'il
		-- équipe des lunettes ou charge une map.
		for _, name in ipairs({ 'nightvision', 'nightvisionHurt' }) do
			local ok, err = pcall(function()
				getShaders()[name]:sendIfPresent('coneAngle', 360)
			end)
			if not ok then log('NVG : cône GED ' .. name .. ' : ' .. tostring(err)) end
		end
	elseif ged.active then
		-- Lunettes GED équipées : GED possède la capability (il l'ajoute lui-même).
		-- DS n'ajoute ni ne retire rien ; seule l'activation directe vérifiable
		-- est tentée. Vanilla SANS GED reste le chemin nominal (ci-dessous).
		res.gedManaged = true
		state.nvg.gedManaged = true
		log('NVG : GED 3538629449 actif avec lunettes ' .. tostring(ged.goggleId)
			.. ' — capability gérée par GED, DS n y touche pas')
		return activateNVG(player, res)
	end
	-- Chemin nominal vanilla (sans GED) : capability seulement si absente.
	local has = false
	if type(player.hasCapability) == 'function' then
		local ok, v = pcall(player.hasCapability, player, cap)
		if ok then has = (v == true)
		else res.error = 'hasCapability: ' .. tostring(v) end
	else
		res.error = 'hasCapability absent'
	end
	if not has and res.error == nil then
		if type(player.addCapability) == 'function' then
			local ok, err = pcall(player.addCapability, player, cap)
			if ok then
				res.capabilityAdded = true
				state.nvg.capabilityAddedByUs = true
			else
				res.error = 'addCapability: ' .. tostring(err)
			end
		else
			res.error = 'addCapability absent'
		end
	end
	-- Si l'étape capability a échoué, on n'active pas (le gate vanilla
	-- refuserait de toute façon) : on retourne l'erreur honnête.
	if res.error ~= nil then
		return res
	end
	state.nvg.watched = true
	return activateNVG(player, res)
end

--- Remet la vision nocturne si un autre mod a retiré la capability, ajoutée par
-- nous ou déjà présente dans la sauvegarde. La touche du joueur ne touche pas à la capability : sa
-- coupure volontaire est respectée. Au plus un essai toutes les 0,5 s.
local function watchNVG(dt)
	local nvg = state.nvg
	if not nvg.watched or state.options.nvg == false then return false end
	nvg.watchTimer = nvg.watchTimer - dt
	if nvg.watchTimer > 0 then return false end
	nvg.watchTimer = 0.5
	local player = resolvePlayer()
	if player == nil or type(player.hasCapability) ~= 'function' then return false end
	local ok, has = pcall(player.hasCapability, player, nvg.capability)
	if not ok or has then return false end
	log('NVG : capability retirée par un autre mod — vision nocturne remise')
	state.player = player
	return applyNVG(player).applied
end

--- Lunettes allumées ? nil si le joueur est absent ou illisible.
-- playerActor:getNVGActive, player_controller.lua ligne 6406.
function lighting.nvgActive()
	local player = resolvePlayer()
	if player == nil or type(player.getNVGActive) ~= 'function' then return nil end
	local ok, active = pcall(player.getNVGActive, player)
	if not ok then return nil end
	return active == true
end

--- Allume ou coupe les lunettes comme la touche du jeu, avec ses sons.
-- enableNVG / disableNVG, player_controller.lua lignes 6410 et 6430.
function lighting.setNVG(on)
	local player = resolvePlayer()
	local name = on and 'enableNVG' or 'disableNVG'
	if player == nil or type(player[name]) ~= 'function' then return false end
	local ok, err = pcall(player[name], player)
	if not ok then log('NVG : ' .. name .. ' : ' .. tostring(err)) end
	return ok
end

--- Allumage sans image noire ni éclair. Le jeu repart d'une image noire
-- (shaderStrength 0, montée à 0,7 en 0,7 s) avec l'exposition d'avant.
-- player_hurt_effect_state.lua lignes 151 (enableNVG), 167 (sendNVGData), 85.
function lighting.softenNVGStart(strength)
	local player = resolvePlayer()
	local effect = player and player.hurtEffectState or nil
	strength = tonumber(strength) or 0
	if type(effect) ~= 'table' or strength <= 0 then return false end
	local ok, err = pcall(function()
		if (tonumber(effect.shaderStrength) or 0) < strength then
			effect.shaderStrength = math.min(0.7, strength)
			effect:sendNVGData()
		end
		effect:forceSnapExposure()
	end)
	if not ok then log('NVG : allumage adouci impossible : ' .. tostring(err)) end
	return ok
end

local function restoreNVG(player)
	sendGlare(0, 1)
	releaseNVGInScenes()
	local res = { disabled = false, capabilityRemoved = false,
		capabilityPreserved = false, errors = {} }
	if player == nil then return res end
	if state.nvg.enabledByUs then
		local active = nil
		if type(player.getNVGActive) == 'function' then
			local ok, v = pcall(player.getNVGActive, player)
			if ok then active = (v == true) end
		end
		if (active == true or active == nil) and type(player.disableNVG) == 'function' then
			local ok, err = pcall(player.disableNVG, player, true)
			if ok then res.disabled = true
			else table.insert(res.errors, 'disableNVG: ' .. tostring(err)) end
		end
	end
	if state.nvg.capabilityAddedByUs and state.nvg.capability ~= nil then
		local preserve = { 'nvb', 'nvq' } -- défaut : lunettes GED 3538629449
		if state.options ~= nil and type(state.options.preserveCapabilityIfHasWeapon) == 'table' then
			preserve = state.options.preserveCapabilityIfHasWeapon
		end
		local preserved = false
		if type(player.hasWeapon) == 'function' then
			for _, id in ipairs(preserve) do
				local ok, hasW = pcall(player.hasWeapon, player, id)
				if ok and hasW == true then
					preserved = true
					log('NVG : capability conservée (arme "' .. tostring(id)
						.. '" portée — gérée par un autre mod, ex. GED 3538629449)')
					break
				end
			end
		end
		if preserved then
			res.capabilityPreserved = true
		elseif type(player.removeCapability) == 'function' then
			local ok, err = pcall(player.removeCapability, player, state.nvg.capability)
			if ok then res.capabilityRemoved = true
			else table.insert(res.errors, 'removeCapability: ' .. tostring(err)) end
		end
	end
	return res
end

-- ---------------------------------------------------------------------------
-- API publique
-- ---------------------------------------------------------------------------

--- Applique le mode (blackout + FOW + NVG) selon options.
-- no-op si options.enabled ~= true. Ré-applique proprement si déjà actif.
function lighting.apply(options)
	options = options or {}
	if options.deps ~= nil then deps = options.deps end
	local enabled = (options.enabled == true)
	if not enabled then
		if state.applied then
			-- Sécurité documentée : enabled=false sur un module actif restaure
			-- d'abord (sinon le blackout resterait en place sans câblage).
			local r = lighting.restore()
			r.noop = true
			r.applied = false
			r.ok = true
			log('apply : enabled=false — module restauré (état précédent actif)')
			r.messages = state.messages
			return r
		end
		log('apply : enabled=false (ou absent) — no-op')
		return {
			ok = true, applied = false, noop = true,
			blackout = { requested = false, applied = false },
			fogOfWar = { requested = false, applied = false },
			nvg = { requested = false, applied = false },
			fallbacks = {}, errors = {}, messages = state.messages,
		}
	end
	if state.applied then
		log('apply : déjà actif — restore préalable')
		lighting.restore()
	end
	state.options = options
	state.messages = {}
	state.maintainTimer = 0
	state.player = resolvePlayer()
	state.world = resolveWorld()
	local result = {
		ok = true, applied = false,
		blackout = { requested = (options.blackout ~= false), applied = false },
		fogOfWar = { requested = (options.fogOfWar ~= false), applied = false },
		nvg = { requested = (options.nvg ~= false), applied = false },
		fallbacks = {}, errors = {},
	}
	-- 1) BLACKOUT D'ABORD (le NVG doit être la seule lumière allumée après)
	if result.blackout.requested then
		state.blackoutActive = true
		local ok, err = pcall(function()
			installWrappers()
			result.blackout.applied = (applyBlackout(state.world) == true)
		end)
		if not ok then
			result.blackout.applied = false
			result.blackout.error = tostring(err)
			table.insert(result.errors, 'blackout: ' .. tostring(err))
			log('apply : ERREUR blackout : ' .. tostring(err))
		end
		if not result.blackout.applied then
			state.blackoutActive = false
			removeWrappers()
			unguardBuffers()
			table.insert(result.fallbacks, 'blackout indisponible')
		end
	end
	-- 2) FOG OF WAR fidèle (flag + shaders + buffer de visibilité joueur)
	if result.fogOfWar.requested then
		local ok, mode = applyFOW(state.player, false)
		result.fogOfWar.applied = (ok == true)
		result.fogOfWar.mode = mode
		if not ok then
			result.fogOfWar.error = tostring(mode)
			table.insert(result.fallbacks,
				'fogOfWar indisponible (' .. tostring(mode) .. ') — repli blackout seul')
		end
	end
	-- 3) NVG vanilla par défaut, APRÈS le blackout
	if result.nvg.requested then
		local res = applyNVG(state.player)
		result.nvg.applied = res.applied
		result.nvg.capabilityAdded = res.capabilityAdded
		result.nvg.enabledByUs = res.enabledByUs
		result.nvg.verified = res.verified
		if res.error ~= nil then
			result.nvg.error = res.error
			table.insert(result.fallbacks, 'NVG: ' .. res.error)
			log('NVG indisponible : ' .. res.error)
		end
		result.nvg.gedActive = res.gedActive
		result.nvg.gedManaged = res.gedManaged
	end
	state.applied = result.blackout.applied or result.fogOfWar.applied or result.nvg.applied
	if not result.blackout.requested then
		state.blackoutActive = false
	end
	-- Amortissement rendu APRÈS le bloc NVG (enableNVG ré-écrit les bornes
	-- d'exposition via setExposureBounds) : seulement si le blackout tourne.
	if result.blackout.applied and state.blackoutActive then
		local okT, errT = pcall(tameRenderForBlackout)
		if not okT then log('apply : ERREUR taming : ' .. tostring(errT)) end
		result.taming = { exposurePinned = state.taming.exposurePinned,
			bloomDisabled = state.taming.bloomDisabled }
	end
	result.ok = (not result.blackout.requested or result.blackout.applied)
		and (not result.fogOfWar.requested or result.fogOfWar.applied)
		and (not result.nvg.requested or result.nvg.applied)
	result.applied = state.applied
	log('apply : blackout=' .. tostring(result.blackout.applied)
		.. ' fogOfWar=' .. tostring(result.fogOfWar.applied)
		.. ' (' .. tostring(result.fogOfWar.mode) .. ')'
		.. ' nvg=' .. tostring(result.nvg.applied)
		.. ' ok=' .. tostring(result.ok))
	result.messages = state.messages
	return result
end

--- Maintenance périodique : ré-éteint les lumières rallumées par le jeu,
-- neutralise les NOUVELLES sources, recrée le buffer FOW s'il a disparu.
-- Ne touche JAMAIS aux buffers exclus (nvgBuffer, lightSourceFog, lightSource).
-- Le NVG n'est pas ré-imposé sauf options.nvgReassert=true (défaut false :
-- le joueur garde son toggle manuel).
function lighting.maintain(dt)
	if not state.applied or state.options == nil or state.options.enabled ~= true then
		return { active = false }
	end
	dt = tonumber(dt) or 0
	local rearmed = watchNVG(dt)
	if state.scan ~= nil and state.blackoutActive then
		local ok, err = pcall(continueScan, SCAN_SLICE)
		if not ok then
			state.scan = nil
			log('maintain : ERREUR balayage : ' .. tostring(err))
		end
	end
	local interval = tonumber(state.options.maintainInterval) or 2.0
	state.maintainTimer = (state.maintainTimer or 0) + dt
	if state.maintainTimer < interval then
		return { active = true, skipped = true, neutralized = 0, nvgRearmed = rearmed }
	end
	state.maintainTimer = 0
	-- Une recompilation par le jeu remet le réglage à zéro.
	if state.options.nvg ~= false then applyGlare() end
	local res = { active = true, skipped = false, neutralized = 0,
		fowReapplied = false, nvgReasserted = false, errors = {} }
	-- Le joueur peut être apparu après apply (MAP_LOADED précoce) : on le
	-- re-résout à chaque maintenance pour que les exclusions (nvgBuffer…)
	-- restent valides.
	local freshPlayer = resolvePlayer()
	if freshPlayer ~= nil then state.player = freshPlayer end
	-- Changement de world : re-résoudre joueur/monde et ré-appliquer dessus.
	local world = resolveWorld()
	if world ~= nil and world ~= state.world then
		state.world = world
		state.player = resolvePlayer()
		log('maintain : changement de world détecté — ré-application du blackout')
	end
	local before = neutralizedCount()
	if state.options.blackout ~= false and state.blackoutActive then
		local ok, err = pcall(function()
			installWrappers()
			applyBlackout(state.world, true)
		end)
		if not ok then
			table.insert(res.errors, 'blackout: ' .. tostring(err))
			log('maintain : ERREUR blackout : ' .. tostring(err))
		end
	end
	if state.options.fogOfWar ~= false and state.fow.createdByUs then
		local p = state.player or resolvePlayer()
		-- CORRECTIF Surexposition Blanche : contrôle d'intégrité de la chaîne
		-- FOW à chaque maintenance. Chaîne cassée (proxy/buffer/pong disparus)
		-- ou buffer joueur perdu → UNE tentative de ré-application (applyFOW
		-- revérifie la chaîne) ; si elle échoue → teardown complet + marqueur
		-- failed (plus de tentative jusqu'au prochain apply) : on ne laisse
		-- JAMAIS tourner la passe additive non masquée.
		local st = fowChainStatus()
		local bufferMissing = p ~= nil and readFieldSafe(p, 'lightSourceFog') == nil
		if (not st.ok or bufferMissing) and not state.fow.failed then
			local ok, mode = applyFOW(p, true)
			res.fowReapplied = (ok == true)
			if ok then
				log('maintain : FOW réappliqué (' .. tostring(mode) .. ')')
			else
				table.insert(res.errors, 'fow: ' .. tostring(mode))
				state.fow.failed = true
				teardownFOWHard(p, 'chaîne FOW incomplète au maintain — FOW désactivé jusqu au prochain apply')
				res.fowTornDown = true
			end
		end
	end
	if state.options.nvgReassert == true and state.options.nvg ~= false then
		local p = state.player or resolvePlayer()
		local cap = state.nvg.capability or nvgCapability()
		if p ~= nil and cap ~= nil
			and type(p.hasCapability) == 'function' and type(p.getNVGActive) == 'function' then
			local okHas, has = pcall(p.hasCapability, p, cap)
			local okActive, active = pcall(p.getNVGActive, p)
			if okHas and has == true and okActive and active == false then
				local r2 = applyNVG(p)
				res.nvgReasserted = r2.applied
			end
		end
	end
	res.neutralized = neutralizedCount() - before
	-- Ré-applique l'amortissement en fin de maintain : un nvgReassert a pu
	-- ré-écrire les bornes d'exposition (enableNVG → setExposureBounds).
	if state.blackoutActive then
		local okT, errT = pcall(tameRenderForBlackout)
		if not okT then
			table.insert(res.errors, 'taming: ' .. tostring(errT))
			log('maintain : ERREUR taming : ' .. tostring(errT))
		end
		res.taming = { exposurePinned = state.taming.exposurePinned,
			bloomDisabled = state.taming.bloomDisabled }
	end
	return res
end

--- Restauration complète. IDEMPOTENT : un second appel sans rien à restaurer
-- retourne { restored=false, idle=true } sans erreur.
function lighting.restore()
	local hasSomething = state.applied
		or neutralizedCount() > 0
		or #state.wrappers > 0
		or #state.guardedBuffers > 0
		or state.fow.createdByUs
		or state.nvg.capabilityAddedByUs
		or state.nvg.enabledByUs
	if not hasSomething then
		return { restored = false, idle = true, ok = true, errors = {}, messages = state.messages }
	end
	-- Désactive le blackout AVANT de retirer wrappers/gardes pour que ceux-ci
	-- redeviennent pass-through immédiatement.
	state.blackoutActive = false
	removeWrappers()
	unguardBuffers()
	local result = { restored = true, ok = true, errors = {},
		blackout = {}, fogOfWar = {}, nvg = {} }
	local ok, err = pcall(restoreAllBlackout)
	if not ok then
		table.insert(result.errors, 'blackout: ' .. tostring(err))
		log('restore : ERREUR blackout : ' .. tostring(err))
	end
	local player = state.player or resolvePlayer()
	local fowRes = restoreFOW(player)
	result.fogOfWar = fowRes
	for _, e in ipairs(fowRes.errors) do table.insert(result.errors, 'fow: ' .. e) end
	local nvgRes = restoreNVG(player)
	result.nvg = nvgRes
	for _, e in ipairs(nvgRes.errors) do table.insert(result.errors, 'nvg: ' .. e) end
	-- Restaure l'amortissement APRÈS restoreNVG (disableNVG ré-écrit les bornes
	-- via setExposureBounds) : updateExposureBounds du gestionnaire vanilla ou
	-- défauts GLSL, et bloom restauré à sa valeur sauvegardée.
	local okU, errU = pcall(untameRender)
	if not okU then
		table.insert(result.errors, 'taming: ' .. tostring(errU))
		log('restore : ERREUR untaming : ' .. tostring(errU))
	end
	result.taming = { exposurePinned = state.taming.exposurePinned,
		bloomDisabled = state.taming.bloomDisabled }
	if #result.errors > 0 then result.ok = false end
	clearSaved()
	state.applied = false
	state.options = nil
	state.player = nil
	state.world = nil
	state.maintainTimer = 0
	state.fow = freshFowState()
	state.nvg = freshNvgState()
	state.taming = { exposurePinned = false, bloomSaved = nil, bloomDisabled = false }
	log('restore : effectué (erreurs: ' .. tostring(#result.errors) .. ')')
	result.messages = state.messages
	return result
end

function lighting.isApplied()
	return state.applied == true
end

function lighting.getState()
	return state
end

-- ---------------------------------------------------------------------------
-- Points d'injection pour les tests (hors API de jeu)
-- ---------------------------------------------------------------------------
function lighting._setDeps(d)
	deps = d or {}
end

function lighting._reset()
	-- Restore si quelque chose est actif, puis remise à zéro complète de l'état.
	if state.applied or neutralizedCount() > 0 or #state.wrappers > 0
		or #state.guardedBuffers > 0 or state.fow.createdByUs
		or state.nvg.capabilityAddedByUs or state.nvg.enabledByUs
		or state.taming.exposurePinned or state.taming.bloomDisabled then
		pcall(lighting.restore)
	end
	state.blackoutActive = false
	removeWrappers()
	unguardBuffers()
	clearSaved()
	state.taming = { exposurePinned = false, bloomSaved = nil, bloomDisabled = false }
	state.glareFailed = nil
	state.applied = false
	state.options = nil
	state.player = nil
	state.world = nil
	state.maintainTimer = 0
	state.messages = {}
	state.fow = freshFowState()
	state.nvg = freshNvgState()
end

return lighting
