-- DEAD SIGNAL — superposition ambiante « nuages toxiques » ANIMÉS (mode zombie).
--
-- API de rendu RÉELLE, prouvée par désassemblage (_reference/api_dump/) :
--   Couche/layer (inchangé) :
--     main.lua proto line 916 (love.draw) : render:onNewFrame() ->
--       layerRenderer:draw() -> setShader() -> render:onFrameFinished() ;
--     engine/layer_renderer.lua : addLayer trié par LAYER_PRIORITY croissant,
--       draw() appelle layer.draw(layer), removeLayer(layer) ;
--     game/main_renderer.lua proto line 8 : le mainRenderer est un layer de
--       LAYER_PRIORITY = -1 dont le draw inclut gui.performDrawing() (HUD) ;
--       => tout layer de priorité > -1 dessine APRÈS le HUD (ex. vanilla :
--       DEBUG_PANEL à 999999999, main.lua lignes 305-318).
--   Shader procédural animé (NOUVEAU) :
--     love.graphics.newShader : game/visual/blast_wave.lua (chaîne unique
--       #ifdef PIXEL + vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen),
--       uniforms « extern float progress = 0.0; »), game/shaders/noise.lua
--       (hash sin + uniform temps « extern float noiseTime = 0.0; » +
--       builtin love_ScreenSize), game/visual/tazer_line.lua, fake_shadows.lua,
--       game/render.lua (nombreux newShader) ;
--     Shader:send : game/render.lua lignes 723/797/881/886/937/982/1067… ;
--     love.graphics.setShader : game/render.lua lignes 630/758/825/905/963… ;
--     game/shaders/noise.lua prouve aussi le format « #pragma language glsl3 »
--       (non utilisé ici : le format blast_wave sans pragma est prouvé et
--       suffit) ; render:addCompileableShader existe (render.lua ligne 278)
--       mais sa signature n'est pas décodée => NON utilisé (pas de devinette).
--     game/steam_envinit.lua lignes 55-60 : MODENV copie love.graphics et
--       love.image PAR RÉFÉRENCE => newShader/setShader/send/newImageData
--       sont accessibles depuis un mod.
--
-- Deux passes (une seule visible à la fois) :
--   PARTIE : objet priorityRenderer, en coordonnées MONDE. Les nuages restent
--     attachés à la carte quand la caméra bouge et passent SOUS le masque de
--     scripts/darkness.lua : hors du cône de vision, le noir reste noir. Posé
--     après game.MAIN_FRAMEBUFFER_PRIORITY (composition finale, game/game.lua
--     ligne 1450) : ni l'exposition ni la vision nocturne ne les délavent.
--   CHARGEMENT : l'ancien layer plein écran, au-dessus de tout, tant que l'écran
--     de chargement est affiché. Il se tait sur l'écran de titre (la carte n'y
--     est pas dessinée) et dès que la passe monde a dessiné dans la même image,
--     sinon il éclaircirait le noir et le HUD.
--
-- Animations : fBm procédural advecté dans DEUX directions + domain warp
-- mutuelle => mouvement continu ET évolution réelle de la forme, fluide
-- (pas un diaporama). u_time est avancé par update(dt) : dt=0 en pause fige
-- l'animation ; tant que le mutator Zombie est inactif, le temps n'avance pas.
--
-- Opacité (miroir numpy dans tools/generate_ambient_clouds.py) :
--   partie     : de ALPHA_FLOOR à ALPHA_MAX, visible mais jamais opaque ;
--   chargement : de LOADING_ALPHA_FLOOR à LOADING_ALPHA_MAX, texte lisible ;
--   repli texture (max 13/255 par passe) : superposée FALLBACK_PASSES fois.
--
-- Interface PRÉSERVÉE pour le câblage parent (controller.lua) :
--   singleton DOT : setModDirectory / setEnabled / setZombieActive / apply
--   (retourne true en succès) / restore / update(dt) / configure / get() ;
--   instance : new(deps), apply, restore, update, configure, drawFrame,
--   drawWorld, setEnabled, setZombieActive, setModDirectory, isApplied,
--   isActive, getState ; LAYER_PRIORITY, WORLD_PRIORITY_OFFSET, TEXTURE_PATH.
-- restore() retire layer et objet monde, réinitialise le shader par défaut
-- (setShader() sans argument) AVANT de libérer shader/quad/texture, et remet le
-- temps à 0 : aucune fuite sur les layers suivants.
local journal = require('scripts/log')

local ambient_overlay = {}

ambient_overlay.LAYER_PRIORITY = 100   -- > -1 (mainRenderer) => après le HUD
ambient_overlay.TEXTURE_PATH = 'textures/effects/ds_ambient_toxic_clouds.png'
ambient_overlay.TEXTURE_W = 1920
ambient_overlay.TEXTURE_H = 1080

-- Passe monde : au-dessus de l'image composée et des balles (+0.1), sous les
-- répliques (+1.1), icônes (+1.2) et contours (+2.5) de game/render.lua.
ambient_overlay.BASE_PRIORITY = 1000000 -- si game.MAIN_FRAMEBUFFER_PRIORITY est illisible
-- Toujours sous le noir de darkness.lua, y compris en cinématique (+1.05).
ambient_overlay.WORLD_PRIORITY_OFFSET = -0.25

-- Constantes du shader (miroir exact dans tools/generate_ambient_clouds.py) :
ambient_overlay.ALPHA_MAX = 0.46
ambient_overlay.ALPHA_FLOOR = 0.05
ambient_overlay.LOADING_ALPHA_MAX = 0.18
ambient_overlay.LOADING_ALPHA_FLOOR = 0.02
-- Teinte des nuages en partie. La passe monde précède la composition du jeu : la lumière
-- et la vision nocturne s'y appliquent, et une pièce noire reste noire.
ambient_overlay.WORLD_LIGHT = 0.7
ambient_overlay.SHADER_SCALE = 3.0      -- chargement : cellules de bruit par hauteur d'écran
ambient_overlay.WORLD_CELL = 150        -- partie : taille d'une cellule, en unités du monde
ambient_overlay.FALLBACK_PASSES = 7     -- 1 - (1 - 0.051)^7 ~= 0.31

-- GLSL procédural original. Format prouvé dans CE jeu (blast_wave.lua) : chaîne
-- unique, helpers + uniforms « extern » hors #ifdef, effect() dans #ifdef PIXEL,
-- pas de vertex shader custom (défaut LÖVE). Miroir numpy : generate_ambient_clouds.py.
ambient_overlay.SHADER_GLSL = [[
	extern float u_time = 0.0;
	extern float u_alphaMax = 0.46;
	extern float u_alphaFloor = 0.05;
	extern vec4 u_rect = vec4(0.0, 0.0, 5.333, 3.0); // zone dessinee, en cellules de bruit
	extern vec4 u_fog = vec4(0.0); // brouillard epais : joueur (xy), rayon degage, rayon plein

	float ds_hash(vec2 p) {
		return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
	}

	float ds_noise(vec2 p) {
		vec2 i = floor(p);
		vec2 f = fract(p);
		vec2 u = f * f * (3.0 - 2.0 * f);
		return mix(mix(ds_hash(i), ds_hash(i + vec2(1.0, 0.0)), u.x),
		           mix(ds_hash(i + vec2(0.0, 1.0)), ds_hash(i + vec2(1.0, 1.0)), u.x), u.y);
	}

	float ds_fbm(vec2 p) {
		float v = 0.0;
		float a = 0.5;
		for (int i = 0; i < 5; i++) {
			v += a * ds_noise(p);
			p = p * 2.03 + vec2(17.3, 9.1);
			a *= 0.5;
		}
		return v;
	}

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
		{
			vec2 p = u_rect.xy + texture_coords * u_rect.zw;
			float t = u_time;
			// advection dans deux directions + domain warp => mouvement + déformation
			vec2 p1 = p + vec2(t * 0.09, t * 0.032);
			float n1 = ds_fbm(p1);
			vec2 p2 = p * 1.7 - vec2(t * 0.055, t * 0.11) + vec2(n1 * 0.8);
			float n2 = ds_fbm(p2);
			float raw = clamp(n1 * 0.65 + n2 * 0.55, 0.0, 1.0);
			float d = smoothstep(0.36, 0.80, raw);
			float a = mix(u_alphaFloor, u_alphaMax, d);
			if (u_fog.w > 0.0) {
				a *= mix(0.2, 1.0, smoothstep(u_fog.z, u_fog.w, length(p - u_fog.xy)));
			}
			vec3 col = mix(vec3(0.376, 0.651, 0.337), vec3(0.690, 0.831, 0.463), d);
			return vec4(col, a) * color;
		}
	#endif
]]

--- Crée une instance indépendante (deps injectables pour les tests).
function ambient_overlay.new(deps)
	deps = deps or {}
	local loveAPI = deps.love or love
	-- Résolu à chaque usage : ne jamais garder une référence périmée.
	local function currentRenderer()
		return deps.layerRenderer or layerRenderer
	end

	--- Vrai si l'écran de chargement est affiché. loadingScreen n'est pas exposé
	-- aux mods (steam_envinit.lua), mais il s'inscrit dans layerRenderer.layers
	-- avec sa loadingBar (loading_screen.lua ligne 9) et en sort ligne 130.
	local function loadingScreenShown()
		local renderer = currentRenderer()
		local layers = renderer and renderer.layers
		if type(layers) ~= 'table' then return false end
		for i = 1, #layers do
			local layer = layers[i]
			if type(layer) == 'table' and layer.loadingBar then return true end
		end
		return false
	end
	local function currentWorldRenderer()
		return deps.priorityRenderer or priorityRenderer
	end
	local function gameAPI() return deps.game or game end
	local function cameraAPI() return deps.camera or camera end
	local requireFn = deps.require or require
	local printFn = deps.print or print

	local state = {
		applied = false,
		enabled = true,        -- option de désactivation dans le module
		zombieActive = nil,     -- override explicite (nil = auto-détection)
		autoActive = false,     -- dernière auto-détection du mutator
		modDirectory = nil,
		texture = nil,
		textureFailed = false,
		shader = nil,
		shaderFailed = false,
		quadImage = nil,        -- quad blanc 2x2 pour dessiner sous le shader
		time = 0,               -- temps shader, avancé par update(dt)
		mode = nil,             -- 'shader' | 'texture' | nil (dernier chemin utilisé)
		lastError = nil,
		lastLog = nil,
		layer = nil,
		worldObject = nil,      -- objet priorityRenderer de la passe monde
		worldRenderer = nil,
		worldFrame = false,     -- la passe monde a tourné depuis le dernier layer
		worldFailed = false,
		alphaMax = ambient_overlay.ALPHA_MAX,
		alphaFloor = ambient_overlay.ALPHA_FLOOR,
		cell = ambient_overlay.WORLD_CELL,
		fog = nil,              -- brouillard épais d'une vague spéciale (setFog)
		fogSent = false,        -- l'uniform u_fog n'est plus à sa valeur neutre
		speed = 1,
		drawCalls = 0,
		worldDrawCalls = 0,
	}
	local api = {}

	local function log(msg)
		if printFn and msg ~= state.lastLog then
			state.lastLog = msg
			journal.noteError('[brume] ' .. tostring(msg))
			pcall(printFn, '[DS][ambient] ' .. tostring(msg))
		end
	end

	local function graphics()
		return loveAPI and loveAPI.graphics or nil
	end

	--- Auto-détection du mutator zombie (lecture seule, protégée).
	local function detectZombieActive()
		local ok, result = pcall(function()
			local bootstrap = requireFn('scripts/bootstrap')
			local inst = bootstrap and rawget(bootstrap, '_default') or nil
			if inst and inst.isFeatureActive then
				return inst.isFeatureActive('zombie') == true
			end
			return false
		end)
		return ok and result == true
	end

	local function refreshAuto()
		if state.zombieActive == nil then
			state.autoActive = detectZombieActive()
		end
	end

	local function computeActive()
		if state.zombieActive ~= nil then
			return state.zombieActive == true
		end
		return state.autoActive == true
	end

	--- Chemin de texture résolu comme les autres assets du mod
	-- (scripts/asset_paths.lua) ; repli sur le préfixe monté 'intravenous/'.
	local function textureCandidates()
		local path = ambient_overlay.TEXTURE_PATH
		local resolved = nil
		local ok, asset_paths = pcall(requireFn, 'scripts/asset_paths')
		if ok and asset_paths and asset_paths.resolve and state.modDirectory then
			local ok2, res = pcall(asset_paths.resolve, state.modDirectory, path)
			if ok2 and type(res) == 'string' then
				resolved = res
			end
		end
		if not resolved and state.modDirectory then
			local normalized = tostring(state.modDirectory):gsub('\\', '/')
			local root = normalized:match('^.*/(mods/.*)$')
				or normalized:match('^(mods/.*)$')
			if root then
				resolved = root:gsub('[/\\]+$', '') .. '/' .. path
			end
		end
		if not resolved then
			return nil  -- dossier du mod inconnu : ne jamais charger les textures vanilla
		end
		return { resolved, 'intravenous/' .. resolved }
	end

	local function ensureTexture()
		if state.texture or state.textureFailed then
			return state.texture
		end
		local g = graphics()
		if not (g and g.newImage) then
			state.textureFailed = true
			state.lastError = 'love.graphics.newImage absent'
			log(state.lastError)
			return nil
		end
		local candidates = textureCandidates()
		if not candidates then
			state.textureFailed = true
			state.lastError = 'dossier du mod inconnu (setModDirectory non appele)'
			log(state.lastError)
			return nil
		end
		for _, path in ipairs(candidates) do
			local ok, tex = pcall(g.newImage, path)
			if ok and tex then
				state.texture = tex
				log('texture de repli chargee : ' .. tostring(path))
				return tex
			end
		end
		state.textureFailed = true
		state.lastError = 'newImage a echoue sur tous les chemins candidats'
		log(state.lastError)
		return nil
	end

	--- Compile le shader procédural + crée le quad blanc 2x2 (love.image exposé
	-- dans MODENV). En cas d'échec : journal honnête + repli texture statique.
	local function ensureShader()
		if state.shader or state.shaderFailed then
			return state.shader
		end
		local g = graphics()
		if not (g and g.newShader and g.setShader) then
			state.shaderFailed = true
			state.lastError = 'love.graphics.newShader/setShader absents — repli texture statique'
			log(state.lastError)
			return nil
		end
		local ok, shader = pcall(g.newShader, ambient_overlay.SHADER_GLSL)
		if not ok or not shader then
			state.shaderFailed = true
			state.lastError = 'compilation shader echouee — repli texture statique : '
				.. tostring(shader)
			log(state.lastError)
			return nil
		end
		local okSend = pcall(function()
			shader:send('u_alphaMax', state.alphaMax)
			shader:send('u_alphaFloor', state.alphaFloor)
		end)
		if not okSend then
			pcall(function() shader:release() end)
			state.shaderFailed = true
			state.lastError = 'envoi des uniforms shader echoue — repli texture statique'
			log(state.lastError)
			return nil
		end
		state.shader = shader
		-- quad blanc 2x2 : drawable plein écran indépendant de la texture de repli.
		-- setPixel lit 0-1 : le jeu ne ramène en 0-255 que love.graphics.setColor.
		local imageAPI = loveAPI and loveAPI.image or nil
		if imageAPI and imageAPI.newImageData and g.newImage then
			pcall(function()
				local data = imageAPI.newImageData(2, 2)
				for y = 0, 1 do
					for x = 0, 1 do
						data:setPixel(x, y, 1, 1, 1, 1)
					end
				end
				state.quadImage = g.newImage(data)
			end)
		end
		log('shader procedural compile (u_time avance par update(dt))')
		return shader
	end

	--- Dessine les nuages sur un rectangle du repère courant. `rect` donne la même
	-- zone en cellules de bruit : c'est lui qui ancre le motif au monde. `fog`
	-- (facultatif) : { center = uniform u_fog, light = teinte 0..1, level = 0..1 }.
	local function drawClouds(g, x, y, w, h, rect, alphaMax, alphaFloor, fog, light)
		local shade = 255 * (fog and fog.light or light or 1)
		-- 1) chemin shader procédural animé (préféré : fluide, temps réel)
		if ensureShader() and state.shader then
			local drawable, dw, dh = state.quadImage, 2, 2
			if not drawable then
				drawable = ensureTexture()
				dw, dh = ambient_overlay.TEXTURE_W, ambient_overlay.TEXTURE_H
			end
			if drawable then
				local ok, err = pcall(function()
					g.setColor(shade, shade, shade, 255)
					if g.setBlendMode then
						g.setBlendMode('alpha', 'alphamultiply')
					end
					g.setShader(state.shader)
					state.shader:send('u_time', state.time)
					state.shader:send('u_rect', rect)
					state.shader:send('u_alphaMax', alphaMax)
					state.shader:send('u_alphaFloor', alphaFloor)
					if fog or state.fogSent then
						state.shader:send('u_fog', fog and fog.center or { 0, 0, 0, 0 })
						state.fogSent = fog ~= nil
					end
					g.draw(drawable, x, y, 0, w / dw, h / dh)
				end)
				-- reset immédiat : aucune fuite de shader sur les layers suivants
				pcall(function() g.setShader() end)
				pcall(function() g.setColor(255, 255, 255, 255) end)
				if ok then
					state.drawCalls = state.drawCalls + 1
					state.mode = 'shader'
					return true
				end
				state.lastError = 'draw shader a echoue (repli texture) : ' .. tostring(err)
				log(state.lastError)
			end
		end

		-- 2) repli texture statique : très transparente, donc superposée
		local tex = ensureTexture()
		if not tex then
			return false
		end
		local ok, err = pcall(function()
			g.setColor(shade, shade, shade, 255)
			if g.setBlendMode then
				g.setBlendMode('alpha', 'alphamultiply')
			end
			for _ = 1, ambient_overlay.FALLBACK_PASSES * (1 + (fog and fog.level or 0)) do
				g.draw(tex, x, y, 0,
					w / ambient_overlay.TEXTURE_W, h / ambient_overlay.TEXTURE_H)
			end
		end)
		pcall(function() g.setColor(255, 255, 255, 255) end)
		if ok then
			state.drawCalls = state.drawCalls + 1
			state.mode = 'texture'
			return true
		end
		state.lastError = 'draw texture a echoue : ' .. tostring(err)
		log(state.lastError)
		return false
	end

	--- Vrai si les nuages doivent être visibles maintenant.
	local function shouldDraw()
		if not (state.applied and state.enabled) then return false end
		refreshAuto()
		return computeActive() -- aucun effet sans mutator zombie actif
	end

	--- Passe CHARGEMENT : plein écran, appelée par layerRenderer (après le HUD).
	function api:drawFrame()
		-- Le mainRenderer (-1) passe avant ce layer : si la passe monde vient de
		-- tourner, on est en partie et ce layer éclaircirait le masque et le HUD.
		local inPlay = state.worldFrame
		state.worldFrame = false
		if inPlay or not shouldDraw() then
			return false
		end
		-- Passe monde indisponible en pleine partie : pas de nuages par-dessus le noir.
		local currentGame = gameAPI()
		if not state.worldObject and currentGame and currentGame.worldObject then
			return false
		end
		if not loadingScreenShown() then return false end
		local g = graphics()
		if not g or not g.draw then
			return false
		end
		local w = g.getWidth and (g.getWidth() or 0) or 0
		local h = g.getHeight and (g.getHeight() or 0) or 0
		if w <= 0 then w = ambient_overlay.TEXTURE_W end
		if h <= 0 then h = ambient_overlay.TEXTURE_H end
		local scale = ambient_overlay.SHADER_SCALE
		return drawClouds(g, 0, 0, w, h, { 0, 0, w / h * scale, scale },
			ambient_overlay.LOADING_ALPHA_MAX, ambient_overlay.LOADING_ALPHA_FLOOR)
	end

	--- Passe PARTIE : appelée par priorityRenderer dans camera:set(), donc en
	-- coordonnées monde. Ne modifie jamais la liste du moteur.
	function api:drawWorld()
		state.worldFrame = true
		if state.worldFailed or not shouldDraw() then
			return false
		end
		local ok, result = pcall(function()
			local x, y, w, h = cameraAPI():getViewBox()
			-- Marge : couvre l'arrondi au pixel et les secousses de caméra.
			x, y, w, h = x - w * 0.1, y - h * 0.1, w * 1.2, h * 1.2
			local cell = state.cell
			local alphaMax, alphaFloor, fog = state.alphaMax, state.alphaFloor, state.fog
			if fog then
				local k, from = fog.level, fog.fromZero and 0 or 1
				alphaMax = alphaMax * from + (fog.alphaMax - alphaMax * from) * k
				alphaFloor = alphaFloor * from + (fog.alphaFloor - alphaFloor * from) * k
				local from_light = ambient_overlay.WORLD_LIGHT
				fog = { level = k, light = from_light + (fog.light - from_light) * k,
					-- Le centre dégagé se resserre avec le dosage, sans saut au début.
					center = { fog.x / cell, fog.y / cell, fog.near / cell,
						(fog.far + (1 - k) * 4 * fog.far) / cell } }
			end
			return drawClouds(graphics(), x, y, w, h,
				{ x / cell, y / cell, w / cell, h / cell }, alphaMax, alphaFloor, fog,
				ambient_overlay.WORLD_LIGHT)
		end)
		if not ok then
			state.worldFailed = true -- retiré au prochain update, hors du rendu
			state.lastError = 'passe monde arretee : ' .. tostring(result)
			log(state.lastError)
			return false
		end
		if result then state.worldDrawCalls = state.worldDrawCalls + 1 end
		return result
	end

	local function detachWorld()
		local renderer, object = state.worldRenderer, state.worldObject
		state.worldRenderer, state.worldObject = nil, nil
		if renderer and object and (type(renderer.activeRenderMap) ~= 'table'
			or renderer.activeRenderMap[object] ~= nil) then
			pcall(renderer.remove, renderer, object)
		end
	end

	--- Pose, répare ou retire l'objet monde. Hors du rendu uniquement.
	local function maintainWorld()
		if state.worldFailed then return detachWorld() end
		local renderer = currentWorldRenderer()
		if not (renderer and renderer.add and renderer.remove) then return end
		local object = state.worldObject
		if object and renderer == state.worldRenderer
			and (type(renderer.activeRenderMap) ~= 'table'
				or renderer.activeRenderMap[object] ~= nil) then
			return
		end
		detachWorld()
		object = { draw = function() api:drawWorld() end }
		local currentGame = gameAPI()
		local base = currentGame and tonumber(currentGame.MAIN_FRAMEBUFFER_PRIORITY)
			or ambient_overlay.BASE_PRIORITY
		local ok, err = pcall(renderer.add, renderer, object,
			base + ambient_overlay.WORLD_PRIORITY_OFFSET)
		if ok then
			state.worldObject, state.worldRenderer = object, renderer
		else
			pcall(renderer.remove, renderer, object)
			state.worldFailed = true
			log('priorityRenderer:add a echoue : ' .. tostring(err))
		end
	end

	--- Enregistre le layer de rendu (API réelle layerRenderer:addLayer).
	function api:apply()
		if state.applied then
			return true
		end
		if not state.enabled then
			state.lastError = 'apply refuse : module desactive (setEnabled(false))'
			log(state.lastError)
			return false
		end
		local renderer = currentRenderer()
		if not (renderer and renderer.addLayer) then
			state.lastError = 'layerRenderer:addLayer absent'
			log(state.lastError)
			return false
		end
		local selfRef = api
		-- La même couche sert à toutes les parties ; addLayer ignore un doublon.
		state.layer = state.layer or {
			LAYER_PRIORITY = ambient_overlay.LAYER_PRIORITY,
			draw = function() selfRef:drawFrame() end,
		}
		local ok, err = pcall(function()
			renderer:addLayer(state.layer)
		end)
		if not ok then
			state.lastError = 'addLayer a echoue : ' .. tostring(err)
			log(state.lastError)
			return false
		end
		state.renderer = renderer
		state.applied = true
		state.worldFailed = false
		maintainWorld()
		log('layer enregistre (chargement : ' .. tostring(ambient_overlay.LAYER_PRIORITY)
			.. ', partie : ' .. (state.worldObject and 'passe monde' or 'indisponible') .. ')')
		return true
	end

	--- Restore complet : reset du shader PAR DÉFAUT avant libération, libération
	-- shader/quad/texture, temps remis à zéro. Idempotent. Le layer reste
	-- enregistré mais inerte : loading_screen.lua:180 charge la map DANS
	-- layerRenderer:draw, dont la boucle (layer_renderer.lua:26) a une longueur
	-- figée. Un removeLayer appelé pendant un rechargement y laissait une couche
	-- nil et plantait le jeu.
	function api:restore()
		local g = graphics()
		if state.shader and g and g.setShader then
			pcall(function() g.setShader() end)  -- shader par défaut d'abord
		end
		if state.shader and state.shader.release then
			pcall(function() state.shader:release() end)
		end
		state.shader = nil
		state.fogSent = false -- un shader neuf repart de la valeur neutre
		state.shaderFailed = false
		if state.quadImage and state.quadImage.release then
			pcall(function() state.quadImage:release() end)
		end
		state.quadImage = nil
		state.time = 0
		state.mode = nil
		state.renderer = nil
		detachWorld()
		state.worldFrame = false
		state.worldFailed = false
		state.applied = false
		if state.texture and state.texture.release then
			pcall(function() state.texture:release() end)
		end
		state.texture = nil
		state.textureFailed = false
		state.zombieActive = nil
		state.autoActive = false
		log('restore : layer inerte, shader reinitialise et libere, texture liberee')
		return true
	end

	--- Ré-enregistre le layer s'il a disparu de la liste du moteur (ou si la
	-- globale layerRenderer a changé). addLayer déduplique : aucun doublon.
	local function ensureRegistered()
		local renderer = currentRenderer()
		if not (state.applied and state.layer and renderer
			and type(renderer.layers) == 'table') then
			return
		end
		for _, layer in ipairs(renderer.layers) do
			if layer == state.layer then return end
		end
		if pcall(function() renderer:addLayer(state.layer) end) then
			state.renderer = renderer
			log('layer absent du moteur : re-enregistre')
		end
	end

	--- Avance le temps du shader UNIQUEMENT si appliqué + enabled + zombie actif.
	-- dt=0 (pause) => l'animation est figée ; inactif => pas d'avance (pas de saut
	-- à la réactivation). Aucune autre animation inventée.
	function api:update(dt)
		refreshAuto()
		local active = computeActive()
		if state.applied and state.enabled and active then
			ensureRegistered()
			maintainWorld()
			state.time = state.time + (tonumber(dt) or 0) * state.speed
		end
		return active
	end

	--- Réglages de la passe monde : { alphaMax, alphaFloor, cell, speed }.
	function api:configure(options)
		options = options or {}
		local function pick(key, low, high)
			local value = tonumber(options[key])
			if value and value == value then
				state[key] = math.max(low, math.min(high, value))
			end
		end
		pick('alphaMax', 0, 0.8)
		pick('alphaFloor', 0, 0.5)
		pick('cell', 20, 2000)
		pick('speed', 0, 10)
		state.alphaFloor = math.min(state.alphaFloor, state.alphaMax)
		return state
	end

	--- Brouillard épais d'une vague spéciale, nil pour revenir aux nuages. Rien
	-- d'autre n'est modifié : les réglages de configure() restent ceux du mod.
	-- options : level (0..1), x, y (joueur), near, far (px), alphaMax, alphaFloor,
	-- light (teinte : plus sombre que les nuages, pour ne pas éblouir), fromZero
	-- (pas de nuages d'ordinaire : Vagues sans Zombie).
	function api:setFog(options)
		if not options or not (tonumber(options.x) and tonumber(options.y)) then
			state.fog = nil
			return
		end
		local function pick(key, low, high, default)
			local value = tonumber(options[key])
			if not value or value ~= value then value = default end
			return math.max(low, math.min(high, value))
		end
		local near = pick('near', 0, 2000, 70)
		state.fog = {
			level = pick('level', 0, 1, 1), x = options.x, y = options.y,
			near = near, far = math.max(near + 1, pick('far', 1, 4000, 210)),
			alphaMax = pick('alphaMax', 0, 0.95, 0.9), alphaFloor = pick('alphaFloor', 0, 0.95, 0.7),
			light = pick('light', 0, 1, 0.3), fromZero = options.fromZero == true,
		}
	end

	function api:setEnabled(enabled)
		state.enabled = enabled == true
		if not state.enabled and state.applied then
			api:restore()  -- enabled=false : aucun layer ne doit rester enregistré
		end
		return state.enabled
	end

	function api:isEnabled()
		return state.enabled
	end

	--- Override explicite de l'état du mutator (nil = retour à l'auto-détection).
	function api:setZombieActive(active)
		if active == nil then
			state.zombieActive = nil
		else
			state.zombieActive = active == true
		end
		return state.zombieActive
	end

	function api:setModDirectory(directory)
		state.modDirectory = directory
	end

	function api:isApplied()
		return state.applied
	end

	function api:isActive()
		return computeActive()
	end

	function api:getState()
		return state
	end

	return api
end

-- Singleton paresseux + raccourcis DOT pour le câblage parent (controller.lua).
local _default = nil

function ambient_overlay.get(deps)
	if not _default then
		_default = ambient_overlay.new(deps)
	end
	return _default
end

function ambient_overlay.apply()
	return ambient_overlay.get():apply()
end

function ambient_overlay.restore()
	return ambient_overlay.get():restore()
end

function ambient_overlay.update(dt)
	return ambient_overlay.get():update(dt)
end

function ambient_overlay.configure(options)
	return ambient_overlay.get():configure(options)
end

function ambient_overlay.setFog(options)
	return ambient_overlay.get():setFog(options)
end

function ambient_overlay.setEnabled(value)
	return ambient_overlay.get():setEnabled(value)
end

function ambient_overlay.setZombieActive(value)
	return ambient_overlay.get():setZombieActive(value)
end

function ambient_overlay.setModDirectory(directory)
	return ambient_overlay.get():setModDirectory(directory)
end

function ambient_overlay.isApplied()
	return ambient_overlay.get():isApplied()
end

function ambient_overlay.isActive()
	return ambient_overlay.get():isActive()
end

return ambient_overlay
