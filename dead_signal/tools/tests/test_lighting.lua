-- DEAD SIGNAL — tests unitaires du module AUTONOME lighting (blackout / FOW / NVG).
-- Mocks fidèles aux API réelles prouvées par désassemblage (voir en-tête de
-- files/scripts/lighting.lua pour les références). Aucun moteur requis.
-- Couvre : apply complet, ordre blackout→NVG, exclusions nvgBuffer/lightSource/
-- lightSourceFog, wrapper addActiveBuffer/createFlash, FOW chemin joueur /
-- chemin manuel / préexistant / indisponible (repli sans faux succès), NVG
-- ajouté par défaut, capability préexistante préservée, capability gérée par
-- GED conservée, maintain (relight lampe sans toucher nvgBuffer, intervalle),
-- APIs NVG absentes (repli journalisé), restore complet et idempotent,
-- enabled=false no-op, ré-apply idempotent.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local lighting = require('scripts/lighting')

-- ---------------------------------------------------------------------------
-- Kit de mocks
-- ---------------------------------------------------------------------------
local function makeColor(r, g, b, a)
	return { r, g, b, a, r = r, g = g, b = b, a = a }
end

local function isBlack(c)
	return c ~= nil and c.r == 0 and c.g == 0 and c.b == 0
end

local function isTransparent(c)
	return c ~= nil and (c.a == 0 or c[4] == 0)
end

local function mockBuffer(name, seq)
	local b = {
		name = name,
		castColor = makeColor(1, 1, 1, 1),
		setCastColorCalls = 0,
	}
	function b:setCastColor(c)
		self.castColor = c
		self.setCastColorCalls = self.setCastColorCalls + 1
		if seq then seq[#seq + 1] = 'setCastColor:' .. name end
	end
	function b:getCastColor() return self.castColor end
	function b:disableVisibilityGrid() self.visibilityGridDisabled = true end
	function b:setRange(v) self.range = v end
	function b:setFOV(v) self.fov = v end
	function b:setOwner(o) self.owner = o end
	function b:setPhysicsWorld(w) self.physicsWorld = w end
	function b:setHeightValue(h) self.heightValue = h end
	function b:setHideOwner(v) self.hideOwner = v end
	function b:setConeFalloff(v) self.coneFalloff = v end
	function b:setRenderLight(v) self.renderLight = v end
	function b:setMainShader(a, b2) self.mainShader = { a, b2 } end
	function b:initObstacleSkipBuffer() self.obstacleSkip = true end
	function b:getShadowMap()
		return { getDimensions = function() return 640, 360 end }
	end
	function b:makeRenderable() self.renderable = true end
	return b
end

local function makeEnv(opts)
	opts = opts or {}
	local seq = {}
	local env = { seq = seq, logs = {} }

	-- fogOfWarRenderer (radiosity.lua.txt main chunk pc 84 : table créée à l'init,
	-- méthodes setFOW proto 101 / setupFOWBuffers proto 108)
	local fogOfWarRenderer = { fowShadowData = nil, fowBuffer = nil, fowBufferPong = nil, fowPadData = nil }
	function fogOfWarRenderer:setFOW(buf)
		-- proto 101 : fowShadowData = buffer ; fowPadData = buffer.padData ;
		-- fowBuffer = buffer:getShadowMap()
		self.fowShadowData = buf
		self.fowPadData = (buf ~= nil) and buf.padData or nil
		self.fowBuffer = (buf ~= nil and type(buf.getShadowMap) == 'function')
			and buf:getShadowMap() or nil
	end
	-- radiosity (API prouvée : radiosity.lua.txt pc 235/259/262/286/375/378/127/130)
	local radiosity = {
		skyIntensity = 1.0,
		envColor = makeColor(0.4, 0.4, 0.5, 1),
		backgroundColor = makeColor(0.1, 0.1, 0.2, 1),
		calls = {},
		flushCount = 0,
		fowBuffer = nil,          -- compat : champ historique utilisé par les tests
		fowProxyBuffer = nil,     -- proto 220 pc 30 (setupFogOfWar)
		fogOfWarRenderer = fogOfWarRenderer,
	}
	function radiosity:setSkyIntensity(v) self.skyIntensity = v; self.calls[#self.calls + 1] = 'setSkyIntensity' end
	function radiosity:getEnvironmentColor() return self.envColor end
	function radiosity:setEnvironmentColor(c) self.envColor = c; self.calls[#self.calls + 1] = 'setEnvironmentColor' end
	function radiosity:setBackgroundLight(c) self.backgroundColor = c; self.calls[#self.calls + 1] = 'setBackgroundLight' end
	function radiosity:flushLightData(full) self.flushCount = self.flushCount + 1 end
	function radiosity:removeLightData(obj) self.calls[#self.calls + 1] = 'removeLightData' end
	function radiosity:setupFogOfWar(buf)
		-- proto 220 : setFOW(buf) si buf truthy ; fowProxyBuffer = newCanvas ;
		-- setupActorShaders ; addNotifyBufferFOW x5 ; setupFOWBuffers ;
		-- priorityRenderer:add
		self.calls[#self.calls + 1] = 'setupFogOfWar'
		if buf ~= nil then self.fogOfWarRenderer:setFOW(buf) end
		self.fowBuffer = buf -- compat tests existants
		self.fowProxyBuffer = { id = 'fowProxy' }
		-- proto 108 setupFOWBuffers : ne crée fowBufferPong QUE si fowBuffer est
		-- posé, et appelle notifyFOWShaders (envoi des uniforms aux shaders)
		if self.fogOfWarRenderer.fowBuffer ~= nil then
			self.fogOfWarRenderer.fowBufferPong = { id = 'fowPong' }
		end
		-- Simulation d'une chaîne INCOMPLÈTE (régression surexposition blanche) :
		-- la passe additive fowMaskRender tournerait non masquée.
		if opts.fowChainBroken == 'proxy' then self.fowProxyBuffer = nil end
		if opts.fowChainBroken == 'buffer' then self.fogOfWarRenderer.fowBuffer = nil end
		if opts.fowChainBroken == 'pong' then self.fogOfWarRenderer.fowBufferPong = nil end
	end
	function radiosity:removeFogOfWar()
		-- proto 246 : priorityRenderer:remove + release puis nil de fowProxyBuffer
		self.calls[#self.calls + 1] = 'removeFogOfWar'
		self.fowProxyBuffer = nil
		self.fowBuffer = nil -- compat
	end
	-- Correctif blackout/blanc : map de shafts + lightmap CPU (protos 803/910/1002)
	radiosity.directIllumination = { [1] = 1 }   -- shaft présent au chargement
	radiosity.combinedData = { { r = 200, g = 200, b = 200 } } -- lightmap brillante
	function radiosity:resetDirectIllumination()
		-- protos 910/914 : table.clear(directIllumination) + clearArray(intersects)
		self.calls[#self.calls + 1] = 'resetDirectIllumination'
		self.directIllumination = {}
	end
	function radiosity:applyLightData(obj, opType)
		-- proto 1002 : sendLightUpdate ; ici on simule l'application OVERRIDE
		-- (handler onEnvLightColorChanged) qui COPIE la lightData dans combinedData
		self.calls[#self.calls + 1] = 'applyLightData:' .. tostring(opType)
		if opType == 'OVERRIDE' and obj ~= nil and obj.lightData ~= nil then
			for i, d in ipairs(obj.lightData) do
				self.combinedData[i] = { r = d.r, g = d.g, b = d.b }
			end
		end
	end
	env.radiosity = radiosity

	-- render
	local render = { calls = {}, bloom = 1, setBloomCalls = {} }
	function render:setupActorShaders() self.calls[#self.calls + 1] = 'setupActorShaders' end
	function render:getBloom() return self.bloom end
	function render:setBloom(v)
		self.bloom = v
		self.setBloomCalls[#self.setBloomCalls + 1] = v
		self.calls[#self.calls + 1] = 'setBloom:' .. tostring(v)
	end
	env.render = render

	-- shaders
	local actorHueShiftFOW = { sends = {} }
	function actorHueShiftFOW:send(name, val)
		self.sends[#self.sends + 1] = { name = name, val = val }
	end
	-- computeExposure (bloom.lua.txt : uniforms exposureMin/exposureMax/mixSpeed,
	-- pattern send prouvé par setExposureBounds proto 132)
	local computeExposure = { sends = {} }
	function computeExposure:send(name, val)
		self.sends[#self.sends + 1] = { name = name, val = val }
		seq[#seq + 1] = 'computeExposure:send:' .. tostring(name)
	end
	env.shaders = {
		actorHueShiftFOW = actorHueShiftFOW,
		computeExposure = computeExposure,
		shadowmapDepthRenderNoConeFOW = { id = 'noConeFOW' },
		shadowmapDepthRenderNoConeFOWTiled = { id = 'noConeFOWTiled' },
	}
	env.computeExposure = computeExposure

	-- shadowMapping
	local sm = {
		TYPES = { FOGOFWAR = 'FOGOFWAR', NVG = 'NVG', PLAYER = 'PLAYER' },
		activeBuffers = {},
		calls = {},
		createdFowBuffers = {},
	}
	function sm:addActiveBuffer(buf)
		self.activeBuffers[#self.activeBuffers + 1] = buf
		self.calls[#self.calls + 1] = 'addActiveBuffer'
	end
	function sm:removeBuffer(buf) self.calls[#self.calls + 1] = 'removeBuffer' end
	function sm:stopRenderingBuffer(buf) self.calls[#self.calls + 1] = 'stopRenderingBuffer' end
	function sm:destroyStrongBuffer(buf) self.calls[#self.calls + 1] = 'destroyStrongBuffer' end
	if opts.manualFOW ~= false then
		function sm:createFogOfWarBuffer(w, h, t)
			local b = mockBuffer('fowManual', seq)
			b.w = w
			b.h = h
			b.type = t
			self.createdFowBuffers[#self.createdFowBuffers + 1] = b
			return b
		end
	end
	env.shadowMapping = sm

	-- joueur (instance) — fidèle aux protos player_controller.lua
	local player = {
		nvgActive = (opts.nvgActive == true),
		capabilities = {},
		weapons = {},
		physics = { id = 'phys' },
		flashlightHeight = 12,
		fogOfWarPad = 0.2,
		angleRotation = 0,
		nvgBuffer = mockBuffer('nvg', seq),
		lightSource = mockBuffer('view', seq),
		lightSourceFog = nil,
		addCapabilityCalls = 0,
		removeCapabilityCalls = 0,
		enableNVGCalls = 0,
		disableNVGCalls = 0,
		attemptNightvisionCalls = 0,
		destroyFOWConeCalls = 0,
		setupFogOfWarBufferCalls = 0,
		fogOfWarAtMethodCall = nil,
	}
	if opts.preexistingCapability then player.capabilities.NVG = true end
	if opts.gedWeapon then player.weapons[opts.gedWeapon] = true end
	function player:hasCapability(cap) return self.capabilities[cap] == true end
	function player:addCapability(cap)
		self.capabilities[cap] = true
		self.addCapabilityCalls = self.addCapabilityCalls + 1
		seq[#seq + 1] = 'addCapability'
	end
	function player:removeCapability(cap)
		self.capabilities[cap] = nil
		self.removeCapabilityCalls = self.removeCapabilityCalls + 1
		seq[#seq + 1] = 'removeCapability'
	end
	function player:getNVGActive() return self.nvgActive end
	function player:enableNVG(quiet)
		self.nvgActive = true
		self.enableNVGCalls = self.enableNVGCalls + 1
		self.lastQuiet = quiet
		seq[#seq + 1] = 'enableNVG'
	end
	function player:disableNVG(quiet)
		self.nvgActive = false
		self.disableNVGCalls = self.disableNVGCalls + 1
		seq[#seq + 1] = 'disableNVG'
	end
	function player:attemptNightvision()
		self.attemptNightvisionCalls = self.attemptNightvisionCalls + 1
		self.nvgActive = true
		seq[#seq + 1] = 'attemptNightvision'
	end
	function player:hasWeapon(id) return self.weapons[id] == true end
	function player:getViewConeColor() return makeColor(0.5, 0.5, 0.5, 1) end
	if opts.playerMethodFOW ~= false then
		-- Fidèle au proto 1278 : lit game.fogOfWar et retourne si faux.
		function player:setupFogOfWarBuffer()
			self.setupFogOfWarBufferCalls = self.setupFogOfWarBufferCalls + 1
			self.fogOfWarAtMethodCall = env.game.fogOfWar
			if env.game.fogOfWar ~= true then return end
			self.lightSourceFog = mockBuffer('fowPlayer', seq)
			env.radiosity:setupFogOfWar(self.lightSourceFog)
			env.shaders.actorHueShiftFOW:send('fogOfWar', self.lightSourceFog:getShadowMap())
			seq[#seq + 1] = 'setupFogOfWarBuffer'
			if opts.playerMethodFOWFailAfterSetup then
				error('échec simulé APRÈS setupFogOfWar (setup partiel)')
			end
		end
	end
	function player:destroyFOWCone()
		self.destroyFOWConeCalls = self.destroyFOWConeCalls + 1
		if self.lightSourceFog ~= nil then
			env.shadowMapping:removeBuffer(self.lightSourceFog)
			env.shadowMapping:stopRenderingBuffer(self.lightSourceFog)
		end
		self.lightSourceFog = nil
		seq[#seq + 1] = 'destroyFOWCone'
	end
	if opts.nvgAPI == false then
		player.hasCapability = nil
		player.addCapability = nil
		player.removeCapability = nil
		player.getNVGActive = nil
		player.enableNVG = nil
		player.disableNVG = nil
		player.attemptNightvision = nil
	end
	-- hurtEffectState (champ prouvé : player_controller + GED nvg_behavior) ;
	-- updateExposureBounds proto 103 renvoie les bornes selon nvgActive.
	player.hurtEffectState = { updateExposureBoundsCalls = 0 }
	function player.hurtEffectState:updateExposureBounds()
		self.updateExposureBoundsCalls = self.updateExposureBoundsCalls + 1
		seq[#seq + 1] = 'updateExposureBounds'
	end
	env.player = player

	-- classe playerActor (globale MODENV) — la capacité est utilisée par sa
	-- VALEUR comme clé (bitmask vanilla) ; ici des strings pour la lisibilité.
	env.playerActorClass = { CAPABILITIES = { NVG = 'NVG', LOCKPICK = 'LOCKPICK' } }
	if opts.noCapabilityClass then env.playerActorClass = {} end

	-- environment_light
	local envLight = {
		ambientLightLevel = 0.8,
		ambientLightLevelInner = 0.6,
		lightIntensityDay = 1.0,
		lightIntensity = 0.9,
		computeActive = true,
		enabled = true,
		-- Correctif blackout/blanc : couleur SOURCE du env light (protos 129/1177)
		castColor = makeColor(200, 200, 200, 255),   -- brillant d'origine
		skyColor = makeColor(120, 140, 200, 255),    -- champ prouvé (proto 1177)
		setLightColorCalls = 0,
		updateLightDataColorCalls = 0,
		-- lightData initiale BRILLANTE (état après computeLight au chargement)
		lightData = { { length = 65535, directIllum = true, r = 200, g = 200, b = 200 } },
		lightDataLength = 1,
	}
	function envLight:setAmbientLightLevel(v) self.ambientLightLevel = v end
	function envLight:setAmbientLightLevelInner(v) self.ambientLightLevelInner = v end
	function envLight:setLightIntensityDay(v) self.lightIntensityDay = v end
	function envLight:setLightIntensity(v) self.lightIntensity = v end
	function envLight:setComputeActive(v) self.computeActive = v end
	function envLight:getEnabled() return self.enabled end
	function envLight:setEnabled(v) self.enabled = v end
	-- proto 1177 : castColor:unpack() + skyColor:unpack() × vibrant (6 retours)
	function envLight:getLightColors()
		local r, g, b = self.castColor.r, self.castColor.g, self.castColor.b
		local sr, sg, sb = self.skyColor.r, self.skyColor.g, self.skyColor.b
		return r, g, b, sr, sg, sb
	end
	-- proto 129 : pose castColor ET radiosity.envColor (setter vanilla atomique)
	function envLight:setLightColor(c)
		self.castColor = c
		self.setLightColorCalls = self.setLightColorCalls + 1
		env.radiosity:setEnvironmentColor(c)
	end
	-- proto 1275 : recolore chaque texel = length × getLightColors() × lightIntensity
	function envLight:updateLightDataColor()
		self.updateLightDataColorCalls = self.updateLightDataColorCalls + 1
		local r, g, b, sr, sg, sb = self:getLightColors()
		local li = self.lightIntensity
		for i = 1, self.lightDataLength do
			local d = self.lightData[i]
			local len = d.length / 65535
			if d.directIllum then
				d.r = math.floor(len * r * li + 0.5)
				d.g = math.floor(len * g * li + 0.5)
				d.b = math.floor(len * b * li + 0.5)
			else
				d.r = math.floor(len * sr * li + 0.5)
				d.g = math.floor(len * sg * li + 0.5)
				d.b = math.floor(len * sb * li + 0.5)
			end
		end
	end
	env.envLight = envLight

	-- objets du world
	local caster = { LIGHT_SOURCE = true, enabled = true, setEnabledCalls = 0 }
	function caster:setEnabled(v) self.enabled = v; self.setEnabledCalls = self.setEnabledCalls + 1 end
	function caster:getEnabled() return self.enabled end
	local lamp = { LAMP = true, enabled = true, setEnabledCalls = 0, caster = caster,
		lightFlash = { disabled = false } }
	function lamp:setEnabled(v)
		self.enabled = v
		self.setEnabledCalls = self.setEnabledCalls + 1
		seq[#seq + 1] = 'lampSetEnabled:' .. tostring(v)
	end
	function lamp:getEnabled() return self.enabled end
	function lamp:getLightCaster() return self.caster end
	function lamp.lightFlash:disableFlashing() self.disabled = true end
	local emitter = { LIGHT_SOURCE = true, enabled = true, setEnabledCalls = 0 }
	function emitter:setEnabled(v) self.enabled = v; self.setEnabledCalls = self.setEnabledCalls + 1 end
	function emitter:getEnabled() return self.enabled end
	local flash = { class = 'flash', color = makeColor(1, 0.9, 0.6, 1), renderingDisabled = false }
	function flash:setColor(c) self.color = c end
	function flash:disableRendering() self.renderingDisabled = true end
	function flash:enableRendering() self.renderingDisabled = false end
	local fireObj = { lightCaster = mockBuffer('fire', seq) }
	local world = { objects = { lamp, emitter, flash, fireObj } }
	function world:getObjects() return self.objects end
	function world:getEnvLight() return envLight end
	env.world = world
	env.lamp = lamp
	env.emitter = emitter
	env.caster = caster
	env.flash = flash
	env.fireObj = fireObj

	-- game
	local game = { fogOfWar = false, worldObject = world, playerActor = player, flashesCreated = 0 }
	function game:createFlash()
		self.flashesCreated = self.flashesCreated + 1
		local f = { class = 'flash', color = makeColor(1, 1, 1, 1) }
		function f:setColor(c) self.color = c end
		function f:disableRendering() self.renderingDisabled = true end
		return f
	end
	env.game = game

	-- buffers actifs préexistants : équipements joueur + un buffer « rogue »
	local rogue = mockBuffer('rogue', seq)
	env.rogue = rogue
	sm.activeBuffers = { player.nvgBuffer, player.lightSource, rogue }

	-- deps injectées
	env.deps = {
		game = game,
		render = render,
		radiosity = radiosity,
		shadowMapping = sm,
		shaders = env.shaders,
		playerActor = env.playerActorClass,
		getPlayerActor = function() return player end,
		world = world,
		color = makeColor,
		camera = { scaleX = 1, scaleY = 1 },
		getScreenWidth = function() return 1920 end,
		getScreenHeight = function() return 1080 end,
		log = function(msg) env.logs[#env.logs + 1] = msg end,
	}
	return env
end

local function firstIndex(seq, prefix)
	for i, v in ipairs(seq) do
		if type(v) == 'string' and v:sub(1, #prefix) == prefix then return i end
	end
	return nil
end

local function containsCall(calls, name)
	for _, c in ipairs(calls) do
		if c == name then return true end
	end
	return false
end

local function hasLogContaining(logs, needle)
	for _, l in ipairs(logs) do
		if type(l) == 'string' and l:find(needle, 1, true) then return true end
	end
	return false
end

local function fullApply(env, extra)
	local options = { enabled = true, deps = env.deps }
	if extra then
		for k, v in pairs(extra) do options[k] = v end
	end
	return lighting.apply(options)
end

-- ---------------------------------------------------------------------------
-- Tests
-- ---------------------------------------------------------------------------
T.test('enabled=false (ou absent) : no-op complet, aucune API touchée', function()
	lighting._reset()
	local env = makeEnv()
	local r = lighting.apply({ enabled = false, deps = env.deps })
	T.assertEqual(r.applied, false)
	T.assertEqual(r.noop, true)
	T.assertEqual(r.ok, true)
	T.assertEqual(env.game.fogOfWar, false)
	T.assertEqual(env.lamp.setEnabledCalls, 0)
	T.assertEqual(env.emitter.setEnabledCalls, 0)
	T.assertEqual(#env.radiosity.calls, 0)
	T.assertEqual(env.player.addCapabilityCalls, 0)
	T.assertEqual(env.player.nvgActive, false)
	-- enabled absent = opt-in explicite requis : no-op aussi
	local r2 = lighting.apply({ deps = env.deps })
	T.assertEqual(r2.applied, false)
	T.assertEqual(r2.noop, true)
	T.assertEqual(env.lamp.setEnabledCalls, 0)
end)

T.test('enabled=false sur module actif : restaure par sécurité (documenté)', function()
	lighting._reset()
	local env = makeEnv()
	local r1 = fullApply(env)
	T.assertEqual(r1.applied, true)
	T.assertEqual(env.lamp.enabled, false)
	local r2 = lighting.apply({ enabled = false, deps = env.deps })
	T.assertEqual(r2.applied, false)
	T.assertEqual(r2.noop, true)
	T.assertEqual(env.lamp.enabled, true, 'la lampe doit être rallumée par la restauration')
	T.assertEqual(env.game.fogOfWar, false)
	T.assertEqual(lighting.isApplied(), false)
end)

T.test('apply complet : blackout réel sur toutes les familles de sources', function()
	lighting._reset()
	local env = makeEnv()
	local r = fullApply(env)
	T.assertEqual(r.ok, true)
	T.assertEqual(r.applied, true)
	T.assertEqual(r.blackout.applied, true)
	-- lampes + casters + émetteurs
	T.assertEqual(env.lamp.enabled, false)
	T.assertEqual(env.caster.enabled, false)
	T.assertEqual(env.emitter.enabled, false)
	T.assertEqual(env.lamp.lightFlash.disabled, true)
	-- environment_light
	T.assertEqual(env.envLight.ambientLightLevel, 0)
	T.assertEqual(env.envLight.ambientLightLevelInner, 0)
	T.assertEqual(env.envLight.lightIntensityDay, 0)
	T.assertEqual(env.envLight.lightIntensity, 0)
	T.assertEqual(env.envLight.computeActive, false)
	T.assertEqual(env.envLight.enabled, false)
	-- globales radiosity
	T.assertEqual(env.radiosity.skyIntensity, 0)
	T.assertTrue(isBlack(env.radiosity.envColor), 'envColor doit être noire')
	T.assertTrue(isBlack(env.radiosity.backgroundColor), 'backgroundColor doit être noire')
	T.assertTrue(env.radiosity.flushCount >= 1, 'flushLightData attendu au 1er apply')
	T.assertTrue(containsCall(env.radiosity.calls, 'removeLightData'))
	-- flash sprite + buffer possédé par un objet (fire_spreading.lightCaster)
	T.assertTrue(isTransparent(env.flash.color), 'flash doit être transparent')
	T.assertEqual(env.flash.renderingDisabled, true)
	T.assertTrue(isBlack(env.fireObj.lightCaster.castColor), 'buffer fire doit être noirci')
end)

T.test('apply : FOW fidèle via player:setupFogOfWarBuffer (flag posé AVANT l appel)', function()
	lighting._reset()
	local env = makeEnv()
	local r = fullApply(env)
	T.assertEqual(r.fogOfWar.applied, true)
	T.assertEqual(r.fogOfWar.mode, 'player')
	T.assertEqual(env.game.fogOfWar, true)
	T.assertEqual(env.player.fogOfWarAtMethodCall, true,
		'game.fogOfWar doit être true AVANT l appel de setupFogOfWarBuffer')
	T.assertEqual(env.player.setupFogOfWarBufferCalls, 1)
	T.assertTrue(env.player.lightSourceFog ~= nil, 'lightSourceFog doit être créé')
	T.assertEqual(env.radiosity.fowBuffer, env.player.lightSourceFog)
	T.assertTrue(containsCall(env.render.calls, 'setupActorShaders'))
	T.assertTrue(#env.shaders.actorHueShiftFOW.sends >= 1, 'uniform fogOfWar doit être envoyé')
	T.assertEqual(env.shaders.actorHueShiftFOW.sends[1].name, 'fogOfWar')
end)

T.test('apply : ordre blackout AVANT activation NVG', function()
	lighting._reset()
	local env = makeEnv()
	fullApply(env)
	local lampIdx = firstIndex(env.seq, 'lampSetEnabled:false')
	local nvgIdx = firstIndex(env.seq, 'attemptNightvision') or firstIndex(env.seq, 'enableNVG')
	T.assertTrue(lampIdx ~= nil, 'extinction lampe attendue dans la séquence')
	T.assertTrue(nvgIdx ~= nil, 'activation NVG attendue dans la séquence')
	T.assertTrue(lampIdx < nvgIdx, 'le blackout doit précéder l activation NVG')
end)

T.test('apply : nvgBuffer / lightSource / lightSourceFog EXCLUS du blackout', function()
	lighting._reset()
	local env = makeEnv()
	-- buffer FOW préexistant placé dans activeBuffers pour tester l exclusion
	local fowPre = mockBuffer('fowPre', env.seq)
	env.player.lightSourceFog = fowPre
	env.game.fogOfWar = true -- FOW préexistant (mutator vanilla)
	table.insert(env.shadowMapping.activeBuffers, fowPre)
	local r = fullApply(env)
	T.assertEqual(r.ok, true)
	local st = lighting.getState()
	-- le buffer rogue est noirci ET gardé
	T.assertTrue(isBlack(env.rogue.castColor), 'rogue doit être noirci')
	T.assertEqual(st.savedBufferSet[env.rogue], true)
	T.assertEqual(st.guardedBufferSet[env.rogue], true)
	-- les équipements joueur ne sont NI noircis NI gardés
	T.assertFalse(isBlack(env.player.nvgBuffer.castColor), 'nvgBuffer ne doit pas être noirci')
	T.assertEqual(env.player.nvgBuffer.setCastColorCalls, 0)
	T.assertEqual(st.savedBufferSet[env.player.nvgBuffer], nil)
	T.assertEqual(st.guardedBufferSet[env.player.nvgBuffer], nil)
	T.assertFalse(isBlack(env.player.lightSource.castColor), 'lightSource ne doit pas être noirci')
	T.assertEqual(st.savedBufferSet[env.player.lightSource], nil)
	T.assertFalse(isBlack(fowPre.castColor), 'lightSourceFog ne doit pas être noirci')
	T.assertEqual(st.savedBufferSet[fowPre], nil)
end)

T.test('wrapper addActiveBuffer : bloque les nouvelles lumières, laisse passer l équipement joueur ; createFlash neutralisé', function()
	lighting._reset()
	local env = makeEnv()
	local origAdd = env.shadowMapping.addActiveBuffer
	local origCreateFlash = env.game.createFlash
	fullApply(env)
	local before = #env.shadowMapping.activeBuffers
	local rogue2 = mockBuffer('rogue2', env.seq)
	env.shadowMapping:addActiveBuffer(rogue2)
	T.assertEqual(#env.shadowMapping.activeBuffers, before,
		'addActiveBuffer(rogue) doit être bloqué pendant le blackout')
	env.shadowMapping:addActiveBuffer(env.player.nvgBuffer)
	T.assertEqual(#env.shadowMapping.activeBuffers, before + 1,
		'addActiveBuffer(nvgBuffer) doit passer (équipement joueur)')
	-- createFlash neutralisé pendant le blackout
	local f = env.game:createFlash()
	T.assertTrue(isTransparent(f.color), 'flash créé pendant le blackout doit être neutralisé')
	T.assertEqual(f.renderingDisabled, true)
	-- après restore : wrappers retirés, comportement normal
	lighting.restore()
	T.assertEqual(rawget(env.shadowMapping, 'addActiveBuffer'), origAdd)
	T.assertEqual(rawget(env.game, 'createFlash'), origCreateFlash)
	local before2 = #env.shadowMapping.activeBuffers
	env.shadowMapping:addActiveBuffer(rogue2)
	T.assertEqual(#env.shadowMapping.activeBuffers, before2 + 1,
		'addActiveBuffer doit fonctionner normalement après restore')
	local f2 = env.game:createFlash()
	T.assertFalse(isTransparent(f2.color), 'flash normal après restore')
end)

T.test('FOW chemin manuel de repli (méthode joueur absente)', function()
	lighting._reset()
	local env = makeEnv({ playerMethodFOW = false })
	local r = fullApply(env)
	T.assertEqual(r.fogOfWar.applied, true)
	T.assertEqual(r.fogOfWar.mode, 'manual')
	T.assertEqual(r.ok, true)
	T.assertEqual(#env.shadowMapping.createdFowBuffers, 1)
	local buf = env.shadowMapping.createdFowBuffers[1]
	T.assertEqual(buf.type, 'FOGOFWAR')
	T.assertEqual(buf.fov, 360)
	T.assertEqual(buf.renderLight, false, 'setRenderLight(false) fidèle au proto 1278')
	T.assertEqual(buf.owner, env.player)
	T.assertEqual(buf.hideOwner, true)
	T.assertEqual(buf.coneFalloff, 0.7)
	T.assertEqual(buf.obstacleSkip, true)
	T.assertEqual(env.player.lightSourceFog, buf)
	T.assertEqual(env.radiosity.fowBuffer, buf)
	T.assertEqual(env.game.fogOfWar, true)
	T.assertTrue(#env.shaders.actorHueShiftFOW.sends >= 1)
end)

T.test('FOW indisponible : repli blackout seul, flag NON laissé à true, ok=false (pas de faux succès)', function()
	lighting._reset()
	local env = makeEnv({ playerMethodFOW = false, manualFOW = false })
	local r = fullApply(env)
	T.assertEqual(r.fogOfWar.applied, false)
	T.assertEqual(r.ok, false, 'ok doit être false si une fonction demandée échoue')
	T.assertEqual(r.blackout.applied, true, 'le blackout reste appliqué (repli)')
	T.assertEqual(env.game.fogOfWar, false,
		'game.fogOfWar ne doit PAS rester à true sans buffer (acteurs invisibles partout)')
	T.assertTrue(#r.fallbacks >= 1, 'un repli doit être journalisé')
	T.assertTrue(hasLogContaining(r.fallbacks, 'fogOfWar') or hasLogContaining(env.logs, 'fogOfWar'))
	-- restore ne plante pas après un apply partiel
	local rr = lighting.restore()
	T.assertEqual(rr.restored, true)
end)

T.test('FOW préexistant (mutator vanilla) : préservé, jamais démonté', function()
	lighting._reset()
	local env = makeEnv()
	env.game.fogOfWar = true
	env.player.lightSourceFog = mockBuffer('fowPre', env.seq)
	env.radiosity.fowBuffer = env.player.lightSourceFog
	local r = fullApply(env)
	T.assertEqual(r.fogOfWar.applied, true)
	T.assertEqual(r.fogOfWar.mode, 'preexisting')
	T.assertEqual(env.player.setupFogOfWarBufferCalls, 0,
		'ne doit pas rappeler setupFogOfWarBuffer si le FOW existait déjà')
	local rr = lighting.restore()
	T.assertEqual(rr.restored, true)
	T.assertEqual(env.game.fogOfWar, true, 'le flag préexistant doit être conservé')
	T.assertTrue(env.player.lightSourceFog ~= nil, 'le buffer préexistant ne doit pas être détruit')
	T.assertEqual(env.player.destroyFOWConeCalls, 0)
	T.assertFalse(containsCall(env.radiosity.calls, 'removeFogOfWar'))
end)

T.test('NVG vanilla par défaut : capability ajoutée si absente, activation vérifiée', function()
	lighting._reset()
	local env = makeEnv()
	local r = fullApply(env)
	T.assertEqual(r.nvg.applied, true)
	T.assertEqual(r.nvg.capabilityAdded, true)
	T.assertEqual(r.nvg.enabledByUs, true)
	T.assertEqual(r.nvg.verified, true)
	T.assertEqual(env.player.addCapabilityCalls, 1)
	T.assertEqual(env.player.capabilities.NVG, true)
	T.assertEqual(env.player.nvgActive, true)
	T.assertTrue(env.player.attemptNightvisionCalls + env.player.enableNVGCalls >= 1)
	-- restore : ce que le module a ajouté est retiré
	local rr = lighting.restore()
	T.assertEqual(rr.restored, true)
	T.assertEqual(env.player.disableNVGCalls, 1)
	T.assertEqual(env.player.nvgActive, false)
	T.assertEqual(env.player.removeCapabilityCalls, 1)
	T.assertEqual(env.player.capabilities.NVG, nil)
end)

T.test('capability NVG préexistante : jamais ré-ajoutée, jamais retirée', function()
	lighting._reset()
	local env = makeEnv({ preexistingCapability = true })
	local r = fullApply(env)
	T.assertEqual(r.nvg.applied, true)
	T.assertEqual(r.nvg.capabilityAdded, false)
	T.assertEqual(env.player.addCapabilityCalls, 0, 'ne doit pas ré-ajouter une capability existante')
	T.assertEqual(env.player.nvgActive, true, 'le NVG doit quand même être activé')
	lighting.restore()
	T.assertEqual(env.player.removeCapabilityCalls, 0,
		'ne doit pas retirer une capability préexistante')
	T.assertEqual(env.player.capabilities.NVG, true)
	T.assertEqual(env.player.disableNVGCalls, 1, 'le NVG allumé par nous est éteint')
end)

T.test('NVG déjà actif avant apply : laissé tel quel à la restore', function()
	lighting._reset()
	local env = makeEnv({ preexistingCapability = true, nvgActive = true })
	local r = fullApply(env)
	T.assertEqual(r.nvg.applied, true)
	T.assertEqual(r.nvg.enabledByUs, false)
	lighting.restore()
	T.assertEqual(env.player.disableNVGCalls, 0, 'ne doit pas éteindre un NVG préexistant')
	T.assertEqual(env.player.nvgActive, true)
	T.assertEqual(env.player.removeCapabilityCalls, 0)
end)

T.test('capability ajoutée par nous mais arme GED portée : conservée à la restore', function()
	lighting._reset()
	local env = makeEnv({ gedWeapon = 'nvb' })
	local r = fullApply(env)
	T.assertEqual(r.nvg.capabilityAdded, true)
	T.assertEqual(env.player.addCapabilityCalls, 1)
	local rr = lighting.restore()
	T.assertEqual(rr.nvg.capabilityPreserved, true)
	T.assertEqual(env.player.removeCapabilityCalls, 0,
		'ne doit pas retirer une capability gérée par GED (arme nvb portée)')
	T.assertEqual(env.player.capabilities.NVG, true)
	T.assertTrue(hasLogContaining(env.logs, 'capability conservée'))
	T.assertEqual(env.player.disableNVGCalls, 1, 'le NVG allumé par nous reste éteint')
end)

T.test('maintain : rallume une lampe sans jamais toucher nvgBuffer ; intervalle respecté', function()
	lighting._reset()
	local env = makeEnv()
	fullApply(env, { maintainInterval = 0.5 })
	-- le jeu rallume la lampe et ajoute un nouveau buffer dynamic
	env.lamp.enabled = true
	env.lamp.setEnabledCalls = 0
	local rogue2 = mockBuffer('rogue2', env.seq)
	table.insert(env.shadowMapping.activeBuffers, rogue2)
	local nvgCallsBefore = env.player.nvgBuffer.setCastColorCalls
	-- en dessous de l intervalle : rien ne se passe
	local r1 = lighting.maintain(0.1)
	T.assertEqual(r1.skipped, true)
	T.assertEqual(env.lamp.enabled, true, 'pas de maintenance avant l intervalle')
	-- à l intervalle : la lampe est ré-éteinte, le nouveau buffer neutralisé
	local r2 = lighting.maintain(0.5)
	T.assertEqual(r2.active, true)
	T.assertEqual(r2.skipped, false)
	T.assertEqual(env.lamp.enabled, false, 'la lampe rallumée doit être ré-éteinte')
	T.assertTrue(env.lamp.setEnabledCalls >= 1)
	T.assertTrue(isBlack(rogue2.castColor), 'le nouveau buffer doit être neutralisé')
	T.assertTrue(r2.neutralized >= 1, 'au moins une nouvelle source neutralisée')
	-- nvgBuffer jamais touché
	T.assertFalse(isBlack(env.player.nvgBuffer.castColor))
	T.assertEqual(env.player.nvgBuffer.setCastColorCalls, nvgCallsBefore)
	-- maintain sans apply : inactif
	lighting.restore()
	local r3 = lighting.maintain(10)
	T.assertEqual(r3.active, false)
end)

T.test('APIs NVG absentes : repli journalisé, ok=false, pas de faux succès, restore sûr', function()
	lighting._reset()
	local env = makeEnv({ nvgAPI = false })
	local r = fullApply(env)
	T.assertEqual(r.nvg.applied, false)
	T.assertEqual(r.ok, false)
	T.assertEqual(r.blackout.applied, true)
	T.assertEqual(r.fogOfWar.applied, true)
	T.assertTrue(#r.fallbacks >= 1)
	T.assertTrue(hasLogContaining(env.logs, 'NVG'))
	T.assertEqual(env.player.capabilities.NVG, nil)
	local rr = lighting.restore()
	T.assertEqual(rr.restored, true)
	T.assertEqual(#rr.errors, 0, 'restore sans APIs NVG ne doit pas produire d erreur')
end)

T.test('restore complet : lumières, globales, FOW, wrappers, gardes — puis idempotent', function()
	lighting._reset()
	local env = makeEnv()
	local origAdd = env.shadowMapping.addActiveBuffer
	local origRogueSetCast = env.rogue.setCastColor
	local r = fullApply(env)
	T.assertEqual(r.ok, true)
	local fowBuffer = env.player.lightSourceFog
	local rr = lighting.restore()
	T.assertEqual(rr.restored, true)
	T.assertEqual(rr.ok, true)
	-- lumières restaurées
	T.assertEqual(env.lamp.enabled, true)
	T.assertEqual(env.caster.enabled, true)
	T.assertEqual(env.emitter.enabled, true)
	T.assertEqual(env.envLight.ambientLightLevel, 0.8)
	T.assertEqual(env.envLight.computeActive, true)
	T.assertEqual(env.envLight.enabled, true)
	T.assertEqual(env.radiosity.skyIntensity, 1.0)
	T.assertFalse(isBlack(env.radiosity.envColor), 'envColor restaurée')
	T.assertFalse(isBlack(env.radiosity.backgroundColor))
	T.assertFalse(isTransparent(env.flash.color), 'couleur du flash restaurée')
	T.assertEqual(env.flash.renderingDisabled, false)
	T.assertFalse(isBlack(env.rogue.castColor), 'couleur du buffer rogue restaurée')
	T.assertFalse(isBlack(env.fireObj.lightCaster.castColor))
	-- FOW démonté (créé par nous)
	T.assertEqual(env.game.fogOfWar, false)
	T.assertEqual(env.player.lightSourceFog, nil)
	T.assertEqual(env.player.destroyFOWConeCalls, 1)
	T.assertTrue(containsCall(env.radiosity.calls, 'removeFogOfWar'))
	T.assertEqual(env.radiosity.fowBuffer, nil)
	T.assertTrue(containsCall(env.render.calls, 'setupActorShaders'))
	-- wrappers et gardes retirés
	T.assertEqual(rawget(env.shadowMapping, 'addActiveBuffer'), origAdd)
	local st = lighting.getState()
	T.assertEqual(#st.wrappers, 0)
	T.assertEqual(#st.guardedBuffers, 0)
	T.assertEqual(rawget(env.rogue, 'setCastColor'), origRogueSetCast,
		'la garde doit être retirée et la méthode d origine restaurée')
	T.assertEqual(lighting.isApplied(), false)
	-- idempotence : second restore = no-op sans erreur
	local rr2 = lighting.restore()
	T.assertEqual(rr2.restored, false)
	T.assertEqual(rr2.idle, true)
	T.assertEqual(rr2.ok, true)
	T.assertEqual(#rr2.errors, 0)
	-- restore sur module jamais appliqué
	lighting._reset()
	local rr3 = lighting.restore()
	T.assertEqual(rr3.restored, false)
	T.assertEqual(rr3.idle, true)
end)

T.test('ré-apply idempotent : pas de duplication des sauvegardes', function()
	lighting._reset()
	local env = makeEnv()
	local r1 = fullApply(env)
	T.assertEqual(r1.ok, true)
	local count1 = #lighting.getState().savedEmitters + #lighting.getState().savedLamps
	local r2 = fullApply(env)
	T.assertEqual(r2.ok, true)
	local st = lighting.getState()
	local count2 = #st.savedEmitters + #st.savedLamps
	T.assertEqual(count2, count1, 'le ré-apply ne doit pas dupliquer les entrées sauvées')
	T.assertEqual(env.lamp.enabled, false)
	lighting.restore()
	T.assertEqual(env.lamp.enabled, true)
end)

T.test('joueur absent au apply puis présent au maintain : exclusions nvgBuffer toujours valides', function()
	lighting._reset()
	local env = makeEnv()
	-- joueur introuvable au moment du apply (MAP_LOADED précoce)
	local playerRef = nil
	env.deps.getPlayerActor = function() return playerRef end
	env.game.playerActor = nil
	local r = fullApply(env, { maintainInterval = 0.5 })
	T.assertEqual(r.blackout.applied, true)
	T.assertEqual(r.nvg.applied, false, 'NVG impossible sans joueur : repli journalisé')
	T.assertEqual(r.ok, false)
	T.assertEqual(lighting.getState().player, nil)
	-- le joueur apparaît avant la maintenance
	playerRef = env.player
	env.game.playerActor = env.player
	env.lamp.enabled = true -- le jeu rallume une lampe
	local r2 = lighting.maintain(0.5)
	T.assertEqual(r2.active, true)
	T.assertEqual(env.lamp.enabled, false, 'la lampe est ré-éteinte au maintain')
	T.assertFalse(isBlack(env.player.nvgBuffer.castColor),
		'nvgBuffer doit rester exclu même si le joueur est apparu après apply')
	T.assertEqual(env.player.nvgBuffer.setCastColorCalls, 0)
	lighting.restore()
end)

T.test('B1 : 100 ticks de maintain (200 s simulées) — wrappers et profondeur constants, restore puis réapply sans doublon', function()
	lighting._reset()
	local env = makeEnv()
	local sm = env.shadowMapping
	-- Original instrumenté : compte les appels et sonde la profondeur de pile
	-- au moment où l'original est atteint (debug dispo dans le process de test).
	local baseAdd = sm.addActiveBuffer
	local origAddCalls = 0
	local depthAtOriginal = nil
	sm.addActiveBuffer = function(self, buf)
		origAddCalls = origAddCalls + 1
		local level, n = 2, 0
		while debug.getinfo(level, 'f') ~= nil do n = n + 1; level = level + 1 end
		depthAtOriginal = n
		return baseAdd(self, buf)
	end
	local origAddInstrumented = sm.addActiveBuffer
	local origCreate = env.game.createFlash

	local r = fullApply(env)
	T.assertEqual(r.ok, true)
	local st = lighting.getState()
	T.assertEqual(#st.wrappers, 2, 'apply installe exactement 2 wrappers')
	local wrapperAdd1 = rawget(sm, 'addActiveBuffer')
	local wrapperCreate1 = rawget(env.game, 'createFlash')
	T.assertTrue(wrapperAdd1 ~= origAddInstrumented, 'addActiveBuffer enveloppé')
	T.assertTrue(wrapperCreate1 ~= origCreate, 'createFlash enveloppé')
	T.assertEqual(st.wrapperAddActiveBuffer, wrapperAdd1, 'marqueur wrapperAddActiveBuffer exposé')
	T.assertEqual(st.wrapperCreateFlash, wrapperCreate1, 'marqueur wrapperCreateFlash exposé')
	-- Sonde appelée TOUJOURS depuis le même site (le test) pour comparer les profondeurs.
	local function probe()
		local before = origAddCalls
		sm:addActiveBuffer(env.player.nvgBuffer) -- buffer exclu → pass-through
		T.assertEqual(origAddCalls, before + 1, 'pass-through appelé exactement une fois')
		return depthAtOriginal
	end
	local depth1 = probe()
	-- 100 ticks de maintain = 200 s simulées (maintainInterval = 2 s par défaut).
	for _ = 1, 100 do
		lighting.maintain(2.0)
	end
	st = lighting.getState()
	T.assertEqual(#st.wrappers, 2, 'nombre de wrappers CONSTANT après 100 ticks (pas d empilement O(N))')
	T.assertEqual(rawget(sm, 'addActiveBuffer'), wrapperAdd1, 'identité du wrapper addActiveBuffer constante')
	T.assertEqual(rawget(env.game, 'createFlash'), wrapperCreate1, 'identité du wrapper createFlash constante')
	local depth2 = probe()
	T.assertEqual(depth2, depth1, 'profondeur d appel CONSTANTE après 100 ticks')
	-- restore complet : originaux restaurés, bookkeeping vidé
	local rr = lighting.restore()
	T.assertEqual(rr.restored, true)
	T.assertEqual(rawget(sm, 'addActiveBuffer'), origAddInstrumented, 'original addActiveBuffer restauré')
	T.assertEqual(rawget(env.game, 'createFlash'), origCreate, 'original createFlash restauré')
	T.assertEqual(#lighting.getState().wrappers, 0)
	T.assertEqual(lighting.getState().wrapperAddActiveBuffer, nil)
	-- ré-apply : exactement 2 wrappers (pas de doublon), maintain ne ré-empile pas
	local r2 = fullApply(env)
	T.assertEqual(r2.ok, true)
	T.assertEqual(#lighting.getState().wrappers, 2, 'réapply installe exactement 2 wrappers')
	lighting.maintain(2.0)
	T.assertEqual(#lighting.getState().wrappers, 2, 'maintain après réapply ne ré-empile pas')
	lighting.restore()
	T.assertEqual(rawget(sm, 'addActiveBuffer'), origAddInstrumented)
	T.assertEqual(rawget(env.game, 'createFlash'), origCreate)
end)

T.test('R1 : enableNVG direct en premier — pas de double-toggle différé (useNVGState)', function()
	lighting._reset()
	local env = makeEnv()
	-- Mock fidèle au différé vanilla : attemptNightvision empile useNVGState dont
	-- le toggle arrive PLUS TARD (fireDeferred simule le timeout de l'état).
	env.player.attemptNightvision = function(self)
		self.attemptNightvisionCalls = self.attemptNightvisionCalls + 1
		self.pendingDeferredToggle = true -- n'active PAS immédiatement
	end
	env.player.fireDeferred = function(self)
		if self.pendingDeferredToggle then
			self.pendingDeferredToggle = false
			self.nvgActive = not self.nvgActive -- _attemptNightvision toggle
		end
	end
	local r = fullApply(env)
	T.assertEqual(r.nvg.applied, true)
	T.assertEqual(r.nvg.verified, true)
	T.assertEqual(env.player.enableNVGCalls, 1, 'enableNVG direct appelé en premier')
	T.assertEqual(env.player.attemptNightvisionCalls, 0,
		'attemptNightvision NON appelé si enableNVG présent (aucun state empilé)')
	T.assertEqual(env.player.nvgActive, true)
	-- Le différé vanilla se déclenche plus tard : sans state empilé, rien ne bouge.
	env.player:fireDeferred()
	T.assertEqual(env.player.nvgActive, true, 'pas de on→off différé après verified=true')
	lighting.restore()
end)

T.test('R1 repli : enableNVG absent → attemptNightvision différé, AUCUN faux verified', function()
	lighting._reset()
	local env = makeEnv()
	env.player.enableNVG = nil
	env.player.attemptNightvision = function(self)
		self.attemptNightvisionCalls = self.attemptNightvisionCalls + 1
		self.pendingDeferredToggle = true
	end
	env.player.fireDeferred = function(self)
		if self.pendingDeferredToggle then
			self.pendingDeferredToggle = false
			self.nvgActive = not self.nvgActive
		end
	end
	local r = fullApply(env)
	T.assertEqual(r.nvg.applied, false, 'activation différée non vérifiée → applied=false (honnête)')
	T.assertEqual(r.nvg.verified, false, 'jamais de faux verified sur un différé')
	T.assertTrue(r.nvg.error ~= nil and r.nvg.error:find('différée', 1, true) ~= nil)
	T.assertEqual(r.ok, false)
	T.assertEqual(env.player.attemptNightvisionCalls, 1)
	-- Le différé se déclenche ensuite : le NVG s'active, mais nous n'avons prétendu
	-- aucun succès (et restore ne force pas disableNVG — limite documentée).
	env.player:fireDeferred()
	T.assertEqual(env.player.nvgActive, true)
	T.assertEqual(r.nvg.verified, false)
	lighting.restore()
end)

-- Fidèle à nvg_behavior.lua : une vérification après chaque chargement ou reset,
-- puis plus rien tant que les lunettes ne changent pas.
local function gedWithoutGoggles(env)
	env.game.__gedNVGBase = { createNVG = function() end } -- marqueur prouvé (nvg_base.lua)
	env.cone = {}
	for _, name in ipairs({ 'nightvision', 'nightvisionHurt' }) do
		env.shaders[name] = { sendIfPresent = function(_, key, value)
			if key == 'coneAngle' then env.cone[name] = value end
		end }
	end
	return function() -- premier player:update après l'évènement
		if env.player:hasCapability('NVG') then
			env.player:disableNVG(true)
			env.player:removeCapability('NVG')
		end
	end
end

T.test('R2 : GED actif SANS lunettes → vision nocturne allumée, puis remise après son retrait', function()
	lighting._reset()
	local env = makeEnv()
	local gedRefresh = gedWithoutGoggles(env)
	local r = fullApply(env)
	T.assertEqual(r.nvg.gedActive, true)
	T.assertEqual(r.nvg.verified, true)
	T.assertEqual(env.cone.nightvision, 360, 'le shader GED couvre tout le champ')
	T.assertEqual(env.cone.nightvisionHurt, 360)
	gedRefresh()
	T.assertEqual(env.player.nvgActive, false)
	env.cone = {}
	for _ = 1, 60 do lighting.maintain(1 / 60) end
	T.assertEqual(env.player.nvgActive, true, 'remise en moins d une seconde')
	T.assertEqual(env.cone.nightvision, 360)
	T.assertEqual(env.player.enableNVGCalls, 2)
	for _ = 1, 300 do lighting.maintain(1 / 60) end
	T.assertEqual(env.player.enableNVGCalls, 2, 'rien à refaire ensuite')
	lighting.restore()
	T.assertEqual(env.player.nvgActive, false)
	T.assertEqual(env.player:hasCapability('NVG'), false)
end)

T.test('R2 : capability déjà dans la sauvegarde puis retirée par GED → remise', function()
	lighting._reset()
	local env = makeEnv({ preexistingCapability = true })
	local gedRefresh = gedWithoutGoggles(env)
	fullApply(env)
	gedRefresh()
	for _ = 1, 60 do lighting.maintain(1 / 60) end
	T.assertEqual(env.player.nvgActive, true)
	lighting.restore()
end)

T.test('NVG coupée par le joueur : jamais rallumée de force', function()
	lighting._reset()
	local env = makeEnv()
	fullApply(env)
	env.player:disableNVG()
	for _ = 1, 300 do lighting.maintain(1 / 60) end
	T.assertEqual(env.player.nvgActive, false)
	T.assertEqual(env.player.enableNVGCalls, 1)
	lighting.restore()
end)

T.test('R2 : GED actif AVEC lunettes (API playerHasNVG) → capability gérée par GED, DS n y touche pas', function()
	lighting._reset()
	local env = makeEnv()
	env.game.__gedNVGCompat = {} -- second marqueur prouvé (nvg_compat.lua)
	env.player.playerHasNVG = function(self) return { id = 'nvb', coneAngle = 40 } end -- API réelle GED
	local r = fullApply(env)
	T.assertEqual(r.nvg.applied, true)
	T.assertEqual(r.nvg.verified, true)
	T.assertEqual(r.nvg.gedActive, true)
	T.assertEqual(r.nvg.gedManaged, true)
	T.assertEqual(env.player.addCapabilityCalls, 0, 'DS n ajoute pas la capability (GED la gère)')
	T.assertEqual(env.player.enableNVGCalls, 1, 'activation directe vérifiable autorisée')
	T.assertEqual(env.player.nvgActive, true)
	local rr = lighting.restore()
	T.assertEqual(env.player.removeCapabilityCalls, 0, 'ne retire jamais la capability de GED')
	T.assertEqual(env.player.disableNVGCalls, 1, 'le NVG allumé par DS est éteint à la restore')
end)

T.test('R2 repli : lunettes détectées via hasWeapon (nvb/nvq) si playerHasNVG absent', function()
	lighting._reset()
	local env = makeEnv({ gedWeapon = 'nvq' })
	env.game.__gedNVGBase = {}
	-- pas de playerHasNVG → repli hasWeapon ('nvq' portée)
	local r = fullApply(env)
	T.assertEqual(r.nvg.gedActive, true)
	T.assertEqual(r.nvg.gedManaged, true)
	T.assertEqual(r.nvg.applied, true)
	T.assertEqual(env.player.addCapabilityCalls, 0)
	lighting.restore()
	T.assertEqual(env.player.removeCapabilityCalls, 0)
end)

-- ---------------------------------------------------------------------------
-- Correctif « surexposition blanche » (bloqueur playtest) : vérification de la
-- chaîne FOW (fowProxyBuffer + fogOfWarRenderer.fowBuffer + fowBufferPong).
-- Sans chaîne complète, la passe additive fowMaskRender de radiosity.draw
-- (gatée uniquement par game.fogOfWar) ajoute de la lumière NON masquée.
-- ---------------------------------------------------------------------------
T.test('Correctif blanc : chaîne FOW incomplète (pong absent) → apply refuse, teardown complet, flag restauré, ok=false', function()
	lighting._reset()
	local env = makeEnv({ fowChainBroken = 'pong' })
	local r = fullApply(env)
	T.assertEqual(r.fogOfWar.applied, false, 'FOW ne doit pas être déclaré appliqué')
	T.assertEqual(r.ok, false, 'ok doit être false (pas de faux succès)')
	T.assertEqual(env.game.fogOfWar, false,
		'le flag ne doit PAS rester à true avec une chaîne cassée')
	T.assertTrue(containsCall(env.radiosity.calls, 'removeFogOfWar'),
		'teardown complet : removeFogOfWar doit être appelé')
	T.assertTrue(hasLogContaining(env.logs, 'chaîne FOW incomplète'),
		'le repli doit être journalisé honnêtement')
	T.assertEqual(r.blackout.applied, true, 'le blackout reste appliqué (repli)')
	T.assertEqual(r.nvg.applied, true, 'le NVG reste appliqué (repli)')
	-- restore reste sûr et idempotent après ce repli
	local rr = lighting.restore()
	T.assertEqual(rr.ok, true)
	local rr2 = lighting.restore()
	T.assertEqual(rr2.idle, true)
end)

T.test('Correctif blanc : chaîne incomplète (proxy absent) → même teardown strict', function()
	lighting._reset()
	local env = makeEnv({ fowChainBroken = 'proxy' })
	local r = fullApply(env)
	T.assertEqual(r.fogOfWar.applied, false)
	T.assertEqual(env.game.fogOfWar, false)
	T.assertTrue(containsCall(env.radiosity.calls, 'removeFogOfWar'))
end)

T.test('Correctif blanc : setup partiel (méthode joueur échoue APRÈS setupFogOfWar) → removeFogOfWar AVANT le repli manuel', function()
	lighting._reset()
	local env = makeEnv({ playerMethodFOWFailAfterSetup = true })
	local r = fullApply(env)
	local calls = env.radiosity.calls
	local setups = {}
	for i, c in ipairs(calls) do
		if c == 'setupFogOfWar' then setups[#setups + 1] = i end
	end
	local firstRemove = firstIndex(calls, 'removeFogOfWar')
	T.assertEqual(#setups, 2,
		'deux setupFogOfWar : méthode joueur (partiel) puis repli manuel')
	T.assertTrue(firstRemove ~= nil,
		'removeFogOfWar doit nettoyer le setup partiel avant le repli')
	T.assertTrue(firstRemove < setups[2],
		'removeFogOfWar doit PRÉCÉDER le setupFogOfWar du repli manuel')
	T.assertEqual(r.fogOfWar.applied, true, 'le repli manuel doit réussir (chaîne saine)')
	T.assertEqual(r.fogOfWar.mode, 'manual')
	T.assertEqual(env.game.fogOfWar, true)
end)

T.test('Correctif blanc : maintain détecte une chaîne cassée → ré-application échoue → teardown + failed (pas de flap)', function()
	lighting._reset()
	local env = makeEnv()
	local r0 = fullApply(env)
	T.assertEqual(r0.fogOfWar.applied, true)
	-- Casse de la chaîne + toute ré-application laisse pong nil :
	env.radiosity.fogOfWarRenderer.fowBufferPong = nil
	local origSetup = env.radiosity.setupFogOfWar
	env.radiosity.setupFogOfWar = function(self, buf)
		origSetup(self, buf)
		self.fogOfWarRenderer.fowBufferPong = nil -- jamais guérissable
	end
	env.player.setupFogOfWarBuffer = function() error('méthode joueur cassée') end
	local r1 = lighting.maintain(2.0)
	T.assertEqual(r1.fowTornDown, true, 'le maintain doit teasdr le FOW cassé')
	T.assertEqual(env.game.fogOfWar, false, 'flag restauré après teardown')
	T.assertTrue(containsCall(env.radiosity.calls, 'removeFogOfWar'))
	local setupsAfter = 0
	for _, c in ipairs(env.radiosity.calls) do
		if c == 'setupFogOfWar' then setupsAfter = setupsAfter + 1 end
	end
	-- Plus aucune tentative aux maintains suivants (marqueur failed) :
	lighting.maintain(2.0)
	lighting.maintain(2.0)
	local setupsFinal = 0
	for _, c in ipairs(env.radiosity.calls) do
		if c == 'setupFogOfWar' then setupsFinal = setupsFinal + 1 end
	end
	T.assertEqual(setupsFinal, setupsAfter, 'pas de flap : plus de ré-application')
	T.assertEqual(env.game.fogOfWar, false, 'le flag reste restauré')
	-- le blackout continue de fonctionner pendant ce temps
	T.assertEqual(lighting.isApplied(), true)
end)

T.test('Correctif blanc : maintain GUÉRIT une chaîne cassée si la ré-application réussit', function()
	lighting._reset()
	local env = makeEnv()
	local r0 = fullApply(env)
	T.assertEqual(r0.fogOfWar.applied, true)
	env.radiosity.fogOfWarRenderer.fowBufferPong = nil -- casse ponctuelle
	local r1 = lighting.maintain(2.0)
	T.assertEqual(r1.fowReapplied, true, 'la ré-application doit réparer la chaîne')
	T.assertTrue(env.radiosity.fogOfWarRenderer.fowBufferPong ~= nil,
		'fowBufferPong doit être recréé')
	T.assertEqual(env.game.fogOfWar, true)
	T.assertEqual(lighting.getState().fow.verified, true)
end)

-- ---------------------------------------------------------------------------
-- Correctif BLACKOUT « zones blanches » (A/B parent : blackout seul suffisant
-- et nécessaire). Reproduit le MÉCANISME additif : le env light garde sa
-- couleur source (castColor/skyColor) et sa lightData brillante ; un
-- applyLightData(OVERRIDE) ultérieur du jeu (handler onEnvLightColorChanged)
-- rallume alors toute la lightmap. Le correctif éteint la couleur source via
-- le setter vanilla setLightColor (proto 129), recolore la lightData à zéro
-- (proto 1275) et clear la map de shafts (resetDirectIllumination, 910/914).
-- ---------------------------------------------------------------------------
T.test('Correctif blackout/blanc : couleur source env light éteinte + lightData recolorée à zéro + shafts clearés — un OVERRIDE ultérieur ne rallume RIEN', function()
	lighting._reset()
	local env = makeEnv()
	-- config A/B du parent : blackout seul
	local r = fullApply(env, { fogOfWar = false, nvg = false })
	T.assertEqual(r.blackout.applied, true)
	-- 1) la couleur SOURCE est éteinte par le setter vanilla (proto 129)
	T.assertTrue(env.envLight.setLightColorCalls >= 1,
		'setLightColor (proto 129) doit être appelé')
	T.assertTrue(isBlack(env.envLight.castColor), 'castColor doit être noir')
	T.assertTrue(isBlack(env.envLight.skyColor), 'skyColor doit être noir')
	T.assertTrue(isBlack(env.radiosity.envColor), 'radiosity.envColor doit être noir')
	-- 2) la lightData est recolorée à zéro (proto 1275, × lightIntensity = 0)
	T.assertTrue(env.envLight.updateLightDataColorCalls >= 1,
		'updateLightDataColor doit être appelé après extinction')
	T.assertEqual(env.envLight.lightData[1].r, 0, 'lightData recolorée à zéro')
	T.assertEqual(env.envLight.lightData[1].g, 0)
	T.assertEqual(env.envLight.lightData[1].b, 0)
	-- 3) la map de shafts est clearée (protos 910/914)
	T.assertTrue(containsCall(env.radiosity.calls, 'resetDirectIllumination'))
	T.assertEqual(next(env.radiosity.directIllumination), nil,
		'directIllumination doit être vide')
	-- 4) MÉCANISME ADDITIF REPRODUIT : le jeu ré-applique le env light
	--    (handler onEnvLightColorChanged : updateLightDataColor puis
	--    applyLightData OVERRIDE). Avant correctif, cela recopait
	--    (200,200,200) dans toute la lightmap → blanc surexposé.
	env.envLight:updateLightDataColor()
	env.radiosity:applyLightData(env.envLight, 'OVERRIDE')
	local c = env.radiosity.combinedData[1]
	T.assertTrue(c.r <= 1 and c.g <= 1 and c.b <= 1,
		'un OVERRIDE ultérieur ne doit PAS rallumer la lightmap (reçu '
		.. tostring(c.r) .. ',' .. tostring(c.g) .. ',' .. tostring(c.b) .. ')')
	-- 5) un caster qui repousse sa shaft map entre deux maintains est re-clearé
	env.radiosity.directIllumination = { [1] = 1 }
	lighting.maintain(2.0)
	T.assertEqual(next(env.radiosity.directIllumination), nil,
		'maintain doit re-clearer directIllumination (applyBlackout rejoue)')
	T.assertTrue(isBlack(env.envLight.castColor),
		'maintain doit re-noircir castColor (repousse possible)')
end)

T.test('Correctif blackout/blanc : restore rend castColor/skyColor/lightIntensity et recolore la lightData', function()
	lighting._reset()
	local env = makeEnv()
	local r = fullApply(env, { fogOfWar = false, nvg = false })
	T.assertEqual(r.blackout.applied, true)
	T.assertTrue(isBlack(env.envLight.castColor))
	local rr = lighting.restore()
	T.assertEqual(rr.ok, true)
	-- couleurs source restaurées (proto 129 via setLightColor)
	T.assertEqual(env.envLight.castColor.r, 200, 'castColor restauré')
	T.assertEqual(env.envLight.skyColor.r, 120, 'skyColor restauré')
	T.assertEqual(env.envLight.lightIntensity, 0.9, 'lightIntensity restauré')
	-- lightData recolrée avec les valeurs d'origine (proto 1275)
	T.assertTrue(env.envLight.lightData[1].r > 100,
		'lightData doit être recolrée brillante à la restore (reçu '
		.. tostring(env.envLight.lightData[1].r) .. ')')
	-- idempotent
	local rr2 = lighting.restore()
	T.assertEqual(rr2.idle, true)
end)

-- ---------------------------------------------------------------------------
-- Amortissement rendu pendant le blackout (correctif « zones blanches » v2) :
-- plancher d'exposition remonté (computeExposure:send) + bloom coupé
-- (render.setBloom) — APIs prouvées, réversibles, ordre après le bloc NVG.
-- ---------------------------------------------------------------------------
local function ceSends(env, name)
	local out = {}
	for _, s in ipairs(env.computeExposure.sends) do
		if s.name == name then out[#out + 1] = s.val end
	end
	return out
end

T.test('Taming : apply blackout pince exposition (min 3.0/max 6.0) et coupe le bloom, après le bloc NVG', function()
	lighting._reset()
	local env = makeEnv()
	local r = fullApply(env, { fogOfWar = false, nvg = true })
	T.assertEqual(r.blackout.applied, true)
	T.assertEqual(r.nvg.applied, true)
	local mins = ceSends(env, 'exposureMin')
	local maxs = ceSends(env, 'exposureMax')
	T.assertEqual(#mins >= 1, true, 'exposureMin doit être envoyé')
	T.assertEqual(mins[#mins], 3.0, 'plancher exposition = 3.0')
	T.assertEqual(maxs[#maxs], 6.0, 'plafond exposition = 6.0')
	T.assertEqual(env.render.bloom, false, 'bloom coupé pendant le blackout')
	T.assertEqual(env.render.setBloomCalls[#env.render.setBloomCalls], false)
	T.assertEqual(r.taming.exposurePinned, true)
	T.assertEqual(r.taming.bloomDisabled, true)
	-- ORDRE : le pincement doit suivre enableNVG (qui ré-écrit les bornes)
	local iEnable = firstIndex(env.seq, 'enableNVG')
	local iPin = firstIndex(env.seq, 'computeExposure:send:exposureMin')
	T.assertTrue(iEnable ~= nil and iPin ~= nil and iPin > iEnable,
		'le pincement exposition doit suivre enableNVG')
end)

T.test('Taming : maintain ré-applique le pincement et la coupure bloom', function()
	lighting._reset()
	local env = makeEnv()
	fullApply(env, { fogOfWar = false, nvg = false })
	local n1 = #env.computeExposure.sends
	env.render.bloom = true -- le jeu rallume le bloom entre deux ticks
	local r = lighting.maintain(2.0)
	T.assertEqual(#env.computeExposure.sends > n1, true, 'maintain doit re-pincer')
	T.assertEqual(env.render.bloom, false, 'maintain doit re-couper le bloom')
	T.assertEqual(r.taming.exposurePinned, true)
end)

T.test('Taming : restore rend exposition (updateExposureBounds vanilla) et bloom sauvegardé, idempotent', function()
	lighting._reset()
	local env = makeEnv()
	fullApply(env, { fogOfWar = false, nvg = true })
	T.assertEqual(env.render.bloom, false)
	local rr = lighting.restore()
	T.assertEqual(rr.ok, true)
	T.assertEqual(env.player.hurtEffectState.updateExposureBoundsCalls >= 1, true,
		'restore doit passer par updateExposureBounds (proto 103)')
	T.assertEqual(env.render.bloom, 1, 'bloom restauré à sa valeur sauvegardée')
	T.assertEqual(lighting.getState().taming.exposurePinned, false)
	local rr2 = lighting.restore()
	T.assertEqual(rr2.idle, true, 'second restore idle (pas de double untame)')
end)

T.test('Taming : options tameExposure=false / tameBloom=false désactivent chaque volet', function()
	lighting._reset()
	local env = makeEnv()
	local r = fullApply(env, { fogOfWar = false, nvg = false,
		tameExposure = false, tameBloom = false })
	T.assertEqual(#env.computeExposure.sends, 0, 'aucun send exposition si désactivé')
	T.assertEqual(#env.render.setBloomCalls, 0, 'aucun setBloom si désactivé')
	-- apply rapporte honnêtement l'état (table) : les deux flags doivent être false
	T.assertEqual(r.taming.exposurePinned, false)
	T.assertEqual(r.taming.bloomDisabled, false)
end)

T.test('Taming : enabled=false reste un no-op total (aucun send, aucun setBloom)', function()
	lighting._reset()
	local env = makeEnv()
	local r = fullApply(env, { enabled = false })
	T.assertEqual(r.noop, true)
	T.assertEqual(#env.computeExposure.sends, 0)
	T.assertEqual(#env.render.setBloomCalls, 0)
end)

T.test('une lumière éteinte n est pas retirée deux fois (le moteur soustrairait à nouveau)', function()
	lighting._reset()
	local env = makeEnv()
	fullApply(env, { maintainInterval = 0.5 })
	local function removals()
		local n = 0
		for _, call in ipairs(env.radiosity.calls) do
			if call == 'removeLightData' then n = n + 1 end
		end
		return n
	end
	local applied = removals()
	for _ = 1, 5 do lighting.maintain(0.5) end
	T.assertEqual(removals(), applied, 'aucun nouveau retrait')
	env.emitter.enabled = true -- le jeu la rallume
	lighting.maintain(0.5)
	lighting.maintain(0.5)
	T.assertEqual(env.emitter.enabled, false)
	T.assertEqual(removals(), applied + 1, 'un seul retrait par allumage')
	lighting.restore()
end)

T.test('grande carte : le maintain balaie par tranches et atteint tous les objets', function()
	lighting._reset()
	local env = makeEnv()
	fullApply(env, { maintainInterval = 2.0 })
	for i = #env.world.objects + 1, 1500 do env.world.objects[i] = { class = 'map_decor' } end
	local late = { LIGHT_SOURCE = true, enabled = true }
	function late:setEnabled(v) self.enabled = v end
	env.world.objects[#env.world.objects + 1] = late
	lighting.maintain(2.0)
	T.assertEqual(late.enabled, true, 'pas tout en une image')
	for _ = 1, 5 do lighting.maintain(1 / 60) end
	T.assertEqual(late.enabled, false)
	lighting.restore()
end)

T.test('feu : la lumière chaude garde ses couleurs en vision nocturne, même après recompilation', function()
	lighting._reset()
	local env = makeEnv()
	local code = { 'uniform float a;\n\tvec4 performNVG(vec4 sampled, vec2 uv, vec2 pc) {\n\t\t'
		.. 'return vec4(max(vec3(0.0), vec3(combined, combined, combined))'
		.. ' * nvgColorMult * nvgColorScalar * strength, sampled.a);\n\t}' }
	local patched = lighting.glareCode(code)
	T.assertTrue(patched ~= nil)
	T.assertTrue(patched[1]:find('uniform float dsFireKeep = 0.0;', 1, true) ~= nil)
	T.assertTrue(patched[1]:find('mix(dsGlow, min(dsNormal', 1, true) ~= nil)

	local function fakeShader()
		local sent = {}
		return { sent = sent, sendIfPresent = function(_, key, value) sent[key] = value end }
	end
	local recompiled = 0
	local entry = { shaderName = 'nightvision', code = code,
		onCompile = function() recompiled = recompiled + 1 end }
	env.render = env.render or {}
	env.render.compileableShaders = { entry }
	env.render._compileShader = function() return fakeShader() end
	lighting._setDeps({ render = env.render, shaders = env.shaders,
		playerActor = env.playerActorClass, events = { fire = function() end } })

	T.assertTrue(lighting.softenGlare({ knee = 0.55, slope = 0.12 }))
	T.assertEqual(env.shaders.nightvision.sent.dsFireKeep, 1)
	-- Le jeu recompile (changement de résolution) : entry.onCompile(shader).
	local fresh = fakeShader()
	entry.onCompile(fresh)
	T.assertEqual(recompiled, 2, 'le rappel du jeu reste appelé')
	T.assertEqual(fresh.sent.dsFireKeep, 1)
	T.assertEqual(fresh.sent.dsGlareKnee, 0.55)

	lighting.softenGlare(nil)
	T.assertEqual(env.shaders.nightvision.sent.dsFireKeep, 0, 'hors mode zombie : image du jeu')
	lighting._reset()
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
