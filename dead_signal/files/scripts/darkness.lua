-- DEAD SIGNAL — obscurité totale hors du champ de vision du joueur (mode zombie).
--
-- Tout est noir pur, sauf un cône devant le joueur, coupé par les murs, et un
-- petit disque autour de son corps. La vision nocturne reste celle du jeu.
-- Lunettes éteintes (setGoggles(false)) : même cône, mais assombri, et d'autant
-- plus que l'on regarde loin.
--
-- API réelle, prouvée par désassemblage (_reference/api_dump/) :
--   Ordre de dessin :
--     game/main_renderer.lua ligne 8 : camera:set() -> worldObject:drawActors()
--       -> priorityRenderer:draw() -> camera:unset() -> gui.performDrawing().
--       Un objet de priorityRenderer est donc sous le HUD, en coordonnées MONDE.
--     engine/priority_renderer.lua : tri croissant (ligne 4), la plus haute
--       priorité est dessinée en dernier, donc au-dessus ; la boucle de draw
--       (ligne 66) fixe son nombre d'objets au départ : ne JAMAIS ajouter ni
--       retirer d'objet pendant un dessin.
--   Pourquoi APRÈS game.MAIN_FRAMEBUFFER_PRIORITY (1000000) :
--     game/game.lua lignes 1450 et 1548 : à cette priorité, le jeu calcule
--       l'exposition, applique bloom et vision nocturne, puis copie l'image à
--       l'écran. Un masque posé avant (900000…) assombrirait la moyenne lue par
--       computeExposure (game/shaders/bloom.lua), qui descendrait à son minimum
--       et brûlerait le cône ; les icônes d'ennemis, tracés et contours (+0.1 à
--       +6, game/render.lua) passeraient en plus par-dessus le noir.
--       Posé après, le masque n'a aucun effet sur l'exposition.
--   Conduits : vent_shaft.lua ligne 482 dessine le conduit et le joueur à +6,
--       puis laisse la caméra désactivée (camera:unset sans camera:set). Le
--       masque passe donc AVANT, et réactive la caméra s'il la trouve coupée :
--       posé après, il partait hors de l'écran et toute la map apparaissait.
--   Cinématiques : la caméra quitte souvent le joueur. Le masque reste, sous les
--       répliques affichées au-dessus des têtes (TALK_TEXT_DEPTH, +1.1).
--   Champ de vision :
--     player_controller.lua : getLOSPos (origine du cône vanilla, suit aussi le
--       regard par une porte entrouverte), getViewAngle = angleRotation, en
--       DEGRÉS, 0 = +x, sens de atan2(dy, dx) (_performLOS ligne 5058).
--   Murs :
--     game/generic_height_raycast.lua ligne 143 : runGenericRaycastNoObject.
--       Avec angTowardsObject = 0, seul un obstacle au moins aussi haut que le
--       joueur arrête le rayon (world.genericResolveHeight + getHeightAngle).
--       Mur 300-500 et porte fermée 300 : arrêté. Fenêtre et muret 85, joueur
--       debout 190 : le regard passe. Porte ouverte : sa forme physique tourne.
--     world.BITMASK_WORLD = WALL + OBJECT : les zombies ne projettent pas
--       d'ombre (BITMASK_SOLID contient NPC et PLAYER).
--
-- Bords doux et stables (« noir trop direct, saccadé ») :
--   - les rayons suivent des angles FIXES du monde : tourner ne déplace plus les
--     points échantillonnés, les bords d'ombre ne grouillent plus ;
--   - le shader mélange la visibilité de 6 rayons voisins (pénombre qui
--     s'élargit avec la distance) ;
--   - la distance affichée rejoint la mesure en REACH_TAU secondes : un coin qui
--     passe d'un rayon à l'autre glisse au lieu de sauter.
--   Regard immobile : un rayon sur STILL_SPREAD est relancé par image (portes).
--
-- Toute panne OUVRE la vue (aucun masque), jamais un écran noir. Les ajouts et
-- retraits d'objet ne se font que dans apply / restore / tick.
local journal = require('scripts/log')

local darkness = {}

darkness.BASE_PRIORITY = 1000000 -- si game.MAIN_FRAMEBUFFER_PRIORITY est illisible
darkness.MAX_FAILURES = 3        -- pannes dans un même monde avant abandon
darkness.REACH_TAU = 0.06        -- s : lissage des distances vues
darkness.STILL_SPREAD = 4        -- regard immobile : 1 rayon sur 4 relancé par image
darkness.MOVE_EPSILON = 0.5      -- px : au-delà, tous les rayons sont relancés
darkness.JUMP = 80               -- px : saut du regard, aucun lissage
darkness.EXPOSURE_KEYS = { 'exposureNVG', 'exposureRegular' }

darkness.DEFAULTS = {
	enabled = true,
	-- Au-dessus des contours (+2.5) et murs surlignés (+5) ; sous le conduit
	-- occupé par le joueur (+6) et le cercle de progression (+10).
	priorityOffset = 5.5,
	cutsceneOffset = 1.05, -- pendant une cinématique : sous les répliques (+1.1)
	halfAngle = 46,     -- demi-ouverture du cône, en degrés (vanilla : 60)
	angleSoft = 16,      -- fondu sur les bords du cône, en degrés
	range = 430,        -- portée, en unités du monde (lumière NVG vanilla : 384)
	rangeSoft = 150,    -- fondu au bout du cône
	bodyRadius = 36,    -- disque autour du joueur (bord extérieur : + bodySoft)
	bodySoft = 29,
	wallReveal = 18,    -- épaisseur de mur visible derrière le point touché
	wallSoft = 34,      -- fondu derrière un mur
	rays = 96,          -- rayons de l'éventail
	opacity = 1,        -- 1 = noir pur
	-- Lunettes éteintes : part de lumière gardée près du joueur et au bout du
	-- cône. offCurve < 1 : la lumière tombe vite puis se stabilise.
	-- 0.30 / 0.04 / 0.7 = 13 % de la lumière en moyenne dans le cône.
	offNear = 0.30,
	offFar = 0.04,
	offCurve = 0.7,
	offFade = 0.3,      -- secondes pour assombrir quand on les éteint
	-- Facultatif : bornes d'exposition { min, max } imposées pendant la partie.
	-- nil = bornes du jeu (NVG 1.4-2.6). Monter le minimum assombrit le cône.
	exposureNVG = nil,
	exposureRegular = nil,
}
darkness.LIMITS = {
	halfAngle = { 5, 180 }, angleSoft = { 0.1, 60 }, range = { 40, 4000 },
	rangeSoft = { 1, 4000 }, bodyRadius = { 0, 400 }, bodySoft = { 0.1, 200 },
	wallReveal = { 0, 200 }, wallSoft = { 0.1, 200 }, rays = { 8, 256 },
	opacity = { 0, 1 }, offNear = { 0, 1 }, offFar = { 0, 1 }, offCurve = { 0.1, 5 },
	offFade = { 0, 5 }, priorityOffset = { 0.01, 1000 }, cutsceneOffset = { 0.01, 1000 },
}

-- Le quad blanc couvre la vue en coordonnées monde : ses coordonnées de texture
-- donnent la position monde sans dépendre de la caméra ni du canvas courant.
-- DS_RAYS est remplacé par le nombre de rayons (taille de tableau constante).
darkness.SHADER_GLSL = [[
	extern vec4 u_view;    // origine et taille de la zone dessinée, monde
	extern vec2 u_eye;     // origine du regard
	extern vec2 u_body;    // centre du joueur
	extern vec3 u_cone;    // direction, demi-ouverture, fondu (radians)
	extern vec2 u_range;   // portée, début du fondu
	extern vec2 u_disc;    // rayon du disque, fin du fondu
	extern float u_wallSoft;
	extern float u_opacity;
	extern vec4 u_dim;     // lunettes éteintes : près, loin, courbe, dosage
	extern vec2 u_static;  // parasites des lunettes : dosage, temps
	extern vec2 u_fan;     // angle du 1er rayon (relatif au regard), pas
	extern float u_reach[DS_RAYS];
	extern float u_glowOn;  // lueurs des champignons : 0 aucune
	extern vec3 u_glow[8];  // centre monde, force

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
		{
			vec2 world = u_view.xy + texture_coords * u_view.zw;
			vec2 delta = world - u_eye;
			float dist = length(delta);
			float side = 0.0;
			if (dist > 0.001) {
				side = atan(delta.y, delta.x) - u_cone.x;
				side = side - 6.28318530718 * floor((side + 3.14159265359) / 6.28318530718);
			}
			float seen = 1.0 - smoothstep(u_cone.y - u_cone.z, u_cone.y, abs(side));
			seen *= 1.0 - smoothstep(u_range.y, u_range.x, dist);
			if (seen > 0.0) { // le noir, majoritaire, ne lit aucun rayon
				float last = float(DS_RAYS - 1);
				float ray = (side - u_fan.x) / u_fan.y;
				float low = floor(ray);
				float open = 0.0; // poids en triangle sur 6 rayons, somme = 3
				for (int k = -2; k <= 3; k++) {
					float at = low + float(k);
					float reach = u_reach[int(clamp(at, 0.0, last))];
					open += (1.0 - abs(ray - at) / 3.0)
						* (1.0 - smoothstep(reach, reach + u_wallSoft, dist));
				}
				seen *= clamp(open / 3.0, 0.0, 1.0);
			}
			float body = 1.0 - smoothstep(u_disc.x, u_disc.y, length(world - u_body));
			float far = pow(clamp(dist / u_range.x, 0.0, 1.0), u_dim.z);
			float light = mix(1.0, mix(u_dim.x, u_dim.y, far), u_dim.w);
			if (u_glowOn > 0.0 && u_dim.w > 0.0 && seen > 0.0) { // épargnées du noir, jamais hors de vue
				for (int k = 0; k < 8; k++) {
					float at = 1.0 - smoothstep(5.0, 15.0, length(world - u_glow[k].xy));
					light = mix(light, 1.0, at * u_glow[k].z);
				}
			}
			if (u_static.x > 0.0) { // toujours plus sombre, jamais plus clair
				vec2 cell = floor(screen_coords / 3.0) + floor(u_static.y * 12.0) * vec2(7.0, 3.0);
				float grain = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
				float band = step(0.8, fract(screen_coords.y * 0.008 - u_static.y * 0.35));
				light *= 1.0 - u_static.x * max(0.6 * grain, 0.85 * band);
			}
			return vec4(0.0, 0.0, 0.0, (1.0 - max(seen, body) * light) * u_opacity);
		}
	#endif
]]

function darkness.shaderSource(rays)
	return (darkness.SHADER_GLSL:gsub('DS_RAYS', tostring(rays)))
end

local function sanitize(options)
	local out = {}
	for key, value in pairs(darkness.DEFAULTS) do out[key] = value end
	for key, value in pairs(options or {}) do
		local limit = darkness.LIMITS[key]
		if limit then
			local number = tonumber(value)
			if number and number == number then
				out[key] = math.max(limit[1], math.min(limit[2], number))
			end
		else
			out[key] = value
		end
	end
	out.rays = math.floor(out.rays)
	return out
end

local function finite(value)
	return type(value) == 'number' and value == value and math.abs(value) < 1e9
end

--- Instance indépendante ; deps injectables pour les tests.
function darkness.new(deps)
	deps = deps or {}
	-- Résolus à chaque usage : une référence gardée peut se périmer.
	local function loveAPI() return deps.love or love end
	local function gameAPI() return deps.game or game end
	local function cameraAPI() return deps.camera or camera end
	local function worldAPI() return deps.world or world end
	local function rendererAPI() return deps.priorityRenderer or priorityRenderer end
	local function cutsceneAPI() return deps.cutscene or cutscene end
	local printFn = deps.print or print

	local state = {
		applied = false, failed = false, failures = 0, failedWorld = nil,
		options = sanitize(nil),
		object = nil, renderer = nil,
		shader = nil, shaderRays = nil, quad = nil,
		reach = {}, open = nil, drawCalls = 0,
		-- Rayons par index d'angle du monde : mesure, génération, affichage.
		cache = { raw = {}, gen = {}, shown = {}, frame = {} },
		castGen = 0, castFrame = 0, castX = nil, castY = nil, castHeight = nil,
		fanStart = 0, fanStep = 1, elapsed = 0, uniforms = {},
		exposure = nil, lastError = nil, cutscene = false,
		-- Lunettes éteintes : dosage courant et visé (0 = image normale).
		dim = 0, dimTarget = 0, flicker = 0,
		-- Parasites (vague spéciale) : dosage, temps, image arrêtée.
		static = 0, staticTime = 0, staticStill = false, staticSent = false,
	}
	local api = {}

	local function log(msg)
		if msg == state.lastError then return end
		state.lastError = msg
		journal.noteError('[obscurite] ' .. tostring(msg))
		pcall(printFn, '[DS][darkness] ' .. tostring(msg))
	end

	local function currentWorld()
		local g = gameAPI()
		return g and g.worldObject or nil
	end

	local function currentPlayer()
		if deps.getPlayer then return deps.getPlayer() end
		local g = gameAPI()
		if g and g.playerActor then return g.playerActor end
		return getPlayerActor and getPlayerActor() or nil
	end

	--- Marque la panne ; l'objet est retiré plus tard, hors du rendu.
	local function fail(msg)
		state.failed = true
		local w = currentWorld()
		if state.failedWorld ~= w then
			state.failedWorld = w
			state.failures = 0
		end
		state.failures = state.failures + 1
		log(msg)
	end

	local function releaseGraphics()
		for _, key in ipairs({ 'shader', 'quad' }) do
			local object = state[key]
			state[key] = nil
			if object and object.release then pcall(object.release, object) end
		end
		state.shaderRays = nil
		state.staticSent, state.glowSent = false, false
	end

	local function ensureGraphics(g)
		if not state.quad then
			local data = loveAPI().image.newImageData(1, 1)
			data:setPixel(0, 0, 1, 1, 1, 1) -- 0-1
			state.quad = g.newImage(data)
		end
		if state.shader and state.shaderRays == state.options.rays then return end
		local old = state.shader
		state.shader = g.newShader(darkness.shaderSource(state.options.rays))
		state.shaderRays = state.options.rays
		state.staticSent, state.glowSent = false, false
		if old and old.release then pcall(old.release, old) end
	end

	--- État vanilla du joueur : { id, VENT }, ou table vide s'il est illisible.
	-- getState() rend l'objet d'état (combat.lua ligne 1587 y lit VENT).
	local function playerState(player)
		if type(player.getState) ~= 'function' then return {} end
		local ok, current = pcall(player.getState, player)
		return ok and type(current) == 'table' and current or {}
	end

	--- Une cinématique est-elle en cours ? (cutscene_state.lua ligne 126)
	local function inCutscene()
		local ok, running = pcall(function() return cutsceneAPI().state:getCutscene() end)
		return ok and running and true or false
	end

	--- Regard du joueur, ou nil + raison quand il n'y a rien à masquer.
	local function readView()
		local player = currentPlayer()
		if not currentWorld() then return nil, 'aucun monde' end
		local cam = cameraAPI()
		local viewX, viewY, viewW, viewH = cam:getViewBox()
		if not (finite(viewX) and finite(viewY) and finite(viewW) and finite(viewH))
			or viewW <= 0 or viewH <= 0 then
			return nil, 'camera illisible'
		end
		-- Marge : couvre l'arrondi au pixel et les secousses de caméra.
		local x, y = viewX - viewW * 0.1, viewY - viewH * 0.1
		local w, h = viewW * 1.2, viewH * 1.2
		local bodyX, bodyY, angle = nil, nil, nil
		if player then bodyX, bodyY, angle = player.x, player.y, player:getViewAngle() end
		if not (finite(bodyX) and finite(bodyY) and finite(angle)) then
			if not inCutscene() then return nil, 'position du joueur illisible' end
			-- Cinématique sans joueur : noir partout, le regard est hors de la vue.
			local far = viewX - 1e5
			return { bodyX = far, bodyY = viewY, eyeX = far, eyeY = viewY, angle = 0,
				blind = true, x = x, y = y, w = w, h = h }
		end
		local vanilla = playerState(player)
		if vanilla.id == 'player_viewing_camera' then return nil, 'camera de surveillance' end
		local eyeX, eyeY = nil, nil
		if type(player.getLOSPos) == 'function' and player.losData then
			eyeX, eyeY = player:getLOSPos()
		end
		if not (finite(eyeX) and finite(eyeY)) then eyeX, eyeY = bodyX, bodyY end
		return {
			player = player, bodyX = bodyX, bodyY = bodyY, eyeX = eyeX, eyeY = eyeY,
			-- Dans un conduit, on ne voit que le conduit et le disque du joueur.
			angle = math.rad(angle), blind = vanilla.VENT == true,
			x = x, y = y, w = w, h = h,
		}
	end

	local function forgetRays()
		local c = state.cache
		c.raw, c.gen, c.shown, c.frame = {}, {}, {}, {}
		state.castX, state.castY, state.castHeight = nil, nil, nil
	end

	--- Distance visible le long de chaque rayon, dans state.reach.
	local function castRays(view)
		local o, reach = state.options, state.reach
		for i = #reach, o.rays + 1, -1 do reach[i] = nil end
		local half = math.rad(o.halfAngle)
		-- Pas entier sur le tour : un angle du monde garde toujours le même index.
		-- L'éventail déborde du cône de 2 à 3 rayons, lus par le fondu du shader.
		local turn = math.max(1, math.floor(math.pi * math.max(1, o.rays - 7) / half))
		local step = 2 * math.pi / turn
		local first = math.floor(view.angle / step - (o.rays - 1) / 2 + 0.5)
		state.fanStep, state.fanStart = step, first * step - view.angle
		local elapsed = state.elapsed
		state.elapsed = 0
		if view.blind then
			for i = 1, o.rays do reach[i] = 0 end
			forgetRays()
			return
		end
		local player = view.player
		local worldClass = worldAPI()
		local mask = worldClass and worldClass.BITMASK_WORLD or nil
		local height = type(player.getVirtualHeight) == 'function'
			and player:getVirtualHeight() or player.virtualHeight
		if not finite(height) then
			for i = 1, o.rays do reach[i] = o.range end
			forgetRays()
			return
		end
		local eyeX, eyeY = view.eyeX, view.eyeY
		local dx = state.castX and eyeX - state.castX or math.huge
		local dy = state.castY and eyeY - state.castY or math.huge
		local far = dx * dx + dy * dy
		if far > darkness.JUMP * darkness.JUMP then forgetRays() end
		if far > darkness.MOVE_EPSILON * darkness.MOVE_EPSILON or height ~= state.castHeight
			or turn ~= state.castTurn or o.range ~= state.castRange then
			state.castGen = state.castGen + 1
			state.castX, state.castY, state.castHeight = eyeX, eyeY, height
			state.castTurn, state.castRange = turn, o.range
		end
		state.castFrame = state.castFrame + 1
		local c, frame, gen = state.cache, state.castFrame, state.castGen
		local blend = 1 - math.exp(-elapsed / darkness.REACH_TAU)
		local spread = darkness.STILL_SPREAD
		for i = 1, o.rays do
			local index = first + i - 1
			local key = index % turn
			local value = c.raw[key]
			if c.gen[key] ~= gen or index % spread == frame % spread then
				local a = index * step
				local hit = player:runGenericRaycastNoObject(eyeX, eyeY,
					eyeX + math.cos(a) * o.range, eyeY + math.sin(a) * o.range,
					height, 0, mask, nil)
				-- Table partagée par le moteur : on copie tout de suite.
				value = o.range
				if hit and hit.fixture then
					local hx, hy = hit.x - eyeX, hit.y - eyeY
					value = math.min(o.range, math.sqrt(hx * hx + hy * hy) + o.wallReveal)
				end
				c.raw[key], c.gen[key] = value, gen
			end
			-- Un rayon qui entre dans l'éventail s'affiche sans lissage.
			local shown = c.frame[key] == frame - 1 and c.shown[key] or value
			shown = shown + (value - shown) * blend
			c.shown[key], c.frame[key] = shown, frame
			reach[i] = shown
		end
	end

	--- Envoi sans table neuve à chaque image.
	local function send(shader, name, a, b, c, d)
		local t = state.uniforms[name]
		if not t then
			t = {}
			state.uniforms[name] = t
		end
		t[1], t[2], t[3], t[4] = a, b, c, d
		shader:send(name, t)
	end

	local function sendUniforms(view)
		local o, s = state.options, state.shader
		send(s, 'u_view', view.x, view.y, view.w, view.h)
		send(s, 'u_eye', view.eyeX, view.eyeY)
		send(s, 'u_body', view.bodyX, view.bodyY)
		send(s, 'u_cone', view.angle, math.rad(o.halfAngle),
			math.rad(math.min(o.angleSoft, o.halfAngle)))
		send(s, 'u_fan', state.fanStart, state.fanStep)
		send(s, 'u_range', o.range, math.max(0, o.range - o.rangeSoft))
		send(s, 'u_disc', o.bodyRadius, o.bodyRadius + o.bodySoft)
		s:send('u_wallSoft', o.wallSoft)
		s:send('u_opacity', o.opacity * (1 - (state.clarity or 0)))
		send(s, 'u_dim', o.offNear, o.offFar, o.offCurve,
			(state.cutscene and state.dim or math.max(state.dim, state.flicker)) * (1 - (state.clarity or 0)))
		if state.static > 0 or state.staticSent then
			send(s, 'u_static', state.static, state.staticTime)
			state.staticSent = state.static > 0
		end
		local glows = state.glow
		if glows or state.glowSent then
			local n = glows and math.min(8, #glows) or 0
			s:send('u_glowOn', n > 0 and 1 or 0)
			if n > 0 then
				local t = {}
				for i = 1, 8 do t[i] = glows[i] or { 0, 0, 0 } end
				s:send('u_glow', unpack(t))
			end
			state.glowSent = n > 0
		end
		s:send('u_reach', unpack(state.reach))
	end

	--- Dessin du masque, appelé par priorityRenderer dans camera:set().
	-- Retourne true si le masque a été posé, sinon false (vue ouverte).
	function api:draw()
		if not state.applied or state.failed or state.options.enabled ~= true
			or (state.clarity or 0) >= 1 then -- plus rien à masquer
			return false
		end
		local ready, view, reason = pcall(readView)
		if not ready then
			fail('lecture du regard : ' .. tostring(view))
			return false
		end
		state.open = reason
		if not view then return false end
		-- Tout est préparé AVANT de toucher à l'état graphique.
		local g = loveAPI() and loveAPI().graphics
		local prepared, err = pcall(function()
			ensureGraphics(g)
			castRays(view)
			sendUniforms(view)
		end)
		if not prepared then
			fail('preparation du masque : ' .. tostring(err))
			return false
		end
		local cam, cameraSet = cameraAPI(), false
		local ok, drawErr = pcall(function()
			-- Un objet dessiné avant nous a pu laisser la caméra désactivée.
			if cam.isSet == false and type(cam.set) == 'function' then
				cam:set()
				cameraSet = true
			end
			g.setColor(255, 255, 255, 255)
			g.setBlendMode('alpha', 'alphamultiply')
			g.setShader(state.shader)
			g.draw(state.quad, view.x, view.y, 0, view.w, view.h)
		end)
		-- État neutre laissé par le jeu à cet endroit (fin de game.lua ligne 1450).
		pcall(function() g.setShader() end)
		pcall(function() g.setBlendMode('alpha', 'alphamultiply') end)
		pcall(function() g.setColor(255, 255, 255, 255) end)
		if cameraSet then pcall(cam.unset, cam) end
		if not ok then
			fail('dessin du masque : ' .. tostring(drawErr))
			return false
		end
		state.drawCalls = state.drawCalls + 1
		return true
	end

	-- --- Exposition (facultative) --------------------------------------------
	-- player_hurt_effect_state.lua ligne 103 : updateExposureBounds() renvoie au
	-- shader self.exposureNVG ou self.exposureRegular selon l'état de la NVG.
	local function restoreExposure()
		local saved = state.exposure
		state.exposure = nil
		if not saved then return end
		pcall(function()
			for key, value in pairs(saved.values) do
				-- On ne défait que nos propres bornes.
				if rawget(saved.owner, key) == value.ours then
					rawset(saved.owner, key, value.previous)
				end
			end
			saved.owner:updateExposureBounds()
		end)
	end

	local function maintainExposure()
		local o = state.options
		if not (o.exposureNVG or o.exposureRegular) then return restoreExposure() end
		local player = currentPlayer()
		local owner = player and player.hurtEffectState or nil
		if state.exposure and state.exposure.owner == owner then return end
		restoreExposure()
		if type(owner) ~= 'table' or type(owner.updateExposureBounds) ~= 'function' then return end
		local saved = { owner = owner, values = {} }
		for _, key in ipairs(darkness.EXPOSURE_KEYS) do
			local bounds = o[key]
			if type(bounds) == 'table' and finite(bounds[1]) and finite(bounds[2])
				and bounds[1] > 0 and bounds[2] >= bounds[1] then
				local ours = { bounds[1], bounds[2] }
				saved.values[key] = { previous = rawget(owner, key), ours = ours }
				rawset(owner, key, ours)
			end
		end
		state.exposure = saved
		local ok, err = pcall(owner.updateExposureBounds, owner)
		if not ok then
			restoreExposure()
			o.exposureNVG, o.exposureRegular = nil, nil
			log('exposition non modifiable : ' .. tostring(err))
		end
	end

	-- --- Cycle de vie ---------------------------------------------------------
	local function priority()
		local g = gameAPI()
		local base = g and tonumber(g.MAIN_FRAMEBUFFER_PRIORITY) or darkness.BASE_PRIORITY
		return base + (state.cutscene and state.options.cutsceneOffset
			or state.options.priorityOffset)
	end

	local function detach()
		local renderer, object = state.renderer, state.object
		state.renderer, state.object = nil, nil
		if renderer and object and (type(renderer.activeRenderMap) ~= 'table'
			or renderer.activeRenderMap[object] ~= nil) then
			pcall(renderer.remove, renderer, object)
		end
	end

	--- Pose le masque. Hors du rendu uniquement. false = vue ouverte.
	function api:apply(options)
		if options then api:configure(options) end
		if state.options.enabled ~= true then return false end
		if state.applied and not state.failed then return true end
		if state.applied then
			detach()
			releaseGraphics()
			state.applied = false
		end
		if state.failures >= darkness.MAX_FAILURES and state.failedWorld == currentWorld() then
			return false -- panne répétée dans ce monde : on laisse la vue ouverte
		end
		local renderer = rendererAPI()
		local l = loveAPI()
		if not (renderer and renderer.add and renderer.remove) then
			log('priorityRenderer indisponible')
			return false
		end
		if not (l and l.graphics and l.graphics.newShader and l.image and l.image.newImageData) then
			log('shaders indisponibles')
			return false
		end
		local object = { draw = function() api:draw() end }
		local ok, err = pcall(renderer.add, renderer, object, priority())
		if not ok then
			pcall(renderer.remove, renderer, object)
			log('priorityRenderer:add : ' .. tostring(err))
			return false
		end
		state.object, state.renderer = object, renderer
		state.applied, state.failed = true, false
		pcall(maintainExposure)
		return true
	end

	--- État des lunettes. nil = inconnu : on garde le dernier état connu, et
	-- une partie commence toujours avec l'image normale.
	-- L'allumage est immédiat (le jeu fait déjà monter l'image des lunettes) ;
	-- l'extinction est fondue. flicker : assombrissement passager, de 0 à 1.
	function api:setGoggles(on, flicker)
		if on ~= nil then state.dimTarget = on and 0 or 1 end
		if on then state.dim = 0 end
		state.flicker = finite(flicker) and math.max(0, math.min(1, flicker)) or 0
	end

	--- Lueurs à épargner (scripts/fungus_glow.lua) : liste de { x, y, force }, ou nil.
	function api:setGlow(list)
		state.glow = list and #list > 0 and list or nil
	end

	--- Voir a travers le noir, de 0 (masque normal) a 1 (plus aucun masque).
	function api:setClarity(level)
		state.clarity = finite(level) and math.max(0, math.min(1, level)) or 0
	end

	--- Parasites dans la vue des lunettes, de 0 (aucun) à 1. still : grain
	-- immobile, pour le réglage « mouvements réduits ».
	function api:setStatic(level, still)
		state.static = finite(level) and math.max(0, math.min(1, level)) or 0
		state.staticStill = still == true
	end

	function api:inCutscene() return inCutscene() end

	--- À appeler à chaque update de partie : réparation et retrait après panne.
	function api:tick(dt)
		if not state.applied then return false end
		if finite(dt) and dt > 0 then state.elapsed = math.min(0.25, state.elapsed + dt) end
		if state.dim < state.dimTarget and finite(dt) and dt > 0 then
			local fade = state.options.offFade
			state.dim = fade > 0 and math.min(state.dimTarget, state.dim + dt / fade)
				or state.dimTarget
		end
		if state.static > 0 and not state.staticStill and finite(dt) then
			state.staticTime = (state.staticTime + dt) % 600
		end
		if state.failed or state.options.enabled ~= true then
			api:restore()
			return false
		end
		local renderer = rendererAPI()
		if renderer ~= state.renderer or (type(renderer.activeRenderMap) == 'table'
			and renderer.activeRenderMap[state.object] == nil) then
			local object = state.object
			detach()
			if not (renderer and pcall(renderer.add, renderer, object, priority())) then
				api:restore()
				return false
			end
			state.object, state.renderer = object, renderer
		end
		local cutsceneNow = inCutscene()
		if cutsceneNow ~= state.cutscene then
			state.cutscene = cutsceneNow
			-- add() sur un objet connu ne fait que le reclasser.
			pcall(renderer.add, renderer, state.object, priority())
		end
		pcall(maintainExposure)
		return true
	end

	--- Retire tout. Idempotent ; ne laisse ni objet, ni shader, ni exposition.
	function api:restore()
		restoreExposure()
		detach()
		releaseGraphics()
		state.applied, state.failed, state.open = false, false, nil
		state.cutscene = false
		state.dim, state.dimTarget, state.flicker = 0, 0, 0
		state.static, state.staticTime = 0, 0
		state.clarity = 0
		state.glow = nil
		state.elapsed = 0
		forgetRays()
		return true
	end

	--- Fusionne des options. Un changement de rayons recompile au dessin suivant.
	function api:configure(options)
		local merged = {}
		for key, value in pairs(state.options) do merged[key] = value end
		for key, value in pairs(options or {}) do merged[key] = value end
		local previous = state.options.priorityOffset
		state.options = sanitize(merged)
		if state.applied and state.options.priorityOffset ~= previous then
			-- add() sur un objet connu ne fait que le reclasser.
			pcall(state.renderer.add, state.renderer, state.object, priority())
		end
		return state.options
	end

	function api:isApplied() return state.applied and not state.failed end
	function api:getState() return state end

	return api
end

local _default = nil
function darkness.get(deps)
	if not _default then _default = darkness.new(deps) end
	return _default
end
function darkness.apply(options) return darkness.get():apply(options) end
function darkness.restore() return darkness.get():restore() end
function darkness.tick(dt) return darkness.get():tick(dt) end
function darkness.configure(options) return darkness.get():configure(options) end
function darkness.setGoggles(on, flicker) return darkness.get():setGoggles(on, flicker) end
function darkness.setGlow(list) return darkness.get():setGlow(list) end
function darkness.setClarity(level) return darkness.get():setClarity(level) end
function darkness.setStatic(level, still) return darkness.get():setStatic(level, still) end
function darkness.inCutscene() return darkness.get():inCutscene() end
function darkness.isApplied() return darkness.get():isApplied() end
function darkness.getState() return darkness.get():getState() end

return darkness
