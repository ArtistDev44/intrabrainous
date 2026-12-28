-- DEAD SIGNAL — intégrer au décor ce que le mod dessine dans le monde.
--
-- Le jeu compose l'image à game.MAIN_FRAMEBUFFER_PRIORITY : tout ce qui est dessiné AVANT reçoit
-- la lumière des lampes, la vision nocturne (teinte, grain, lignes) et l'exposition ; ce qui est
-- dessiné APRÈS arrive à l'écran en couleurs propres, comme un autocollant. Le mod dessine donc
-- avant. Deux cas à part :
--   emissive : ce qui éclaire de lui-même (flammes, trait d'un danger) est marqué dans
--     game.skipLightBuffer, le tampon dont le jeu se sert pour ne pas éclairer les toits : lisible
--     dans le noir, et passé en vision nocturne comme le reste ;
--   overlay : les repères qui doivent se voir à travers le noir (scripts/darkness.lua) restent
--     après la composition, mais prennent la teinte et le grain de la vision nocturne.
local world_layer = {}

-- Profondeurs du jeu (game/spritebatches.lua, objects/door.lua) : sols 1, murs 19, cadavres 20,2,
-- jambes 20,3, portes 30, torses (joueur compris) 45,4, toits 69. Rien de ce qui est posé au sol
-- ou au mur ne dépasse les jambes, rien de ce qui est sur une porte ne dépasse les torses.
world_layer.LEGS, world_layer.TORSO = 20.3, 45.4
world_layer.FLOOR = 2.7    -- objets posés : sur les sols et leurs décalques
world_layer.GROUND = 19.7  -- marques et effets au sol : sur les tuiles de mur, sous les corps
world_layer.PEOPLE = 19.8  -- figurants peints par le mod
world_layer.BODY = 20.27   -- sur un corps au sol (scripts/floor_layer.lua : 20,25)
world_layer.DOOR = 30.5    -- sur une porte : planches, fissures
world_layer.PLAYER_RADIUS = 14

local function player()
	local ok, x, y = pcall(function() return game.playerActor:getCenter() end)
	if ok and type(x) == 'number' then return x, y end
end

--- Le joueur est-il à moins de `radius` de (x, y) ? Un repère dessiné sur le noir (donc sur
-- tout) s'efface alors, ou passe au sol.
function world_layer.near(x, y, radius)
	local px, py = player()
	return px ~= nil and (px - x) ^ 2 + (py - y) ^ 2 <= radius * radius
end

--- Enregistre une couche par entrée { depth, part } : draw(part). Tout ou rien.
-- @return les objets posés, dans l'ordre des entrées
function world_layer.attach(renderer, layers, draw)
	local objects = {}
	for i, layer in ipairs(layers) do
		local part = layer[2]
		local object = { draw = function() draw(part) end }
		local ok, err = pcall(renderer.add, renderer, object, layer[1])
		if not ok then
			world_layer.detach(renderer, objects)
			error(err, 0)
		end
		objects[i] = object
	end
	return objects
end

function world_layer.detach(renderer, objects)
	for _, object in ipairs(objects or {}) do pcall(renderer.remove, renderer, object) end
end

local function goggles()
	local ok, on = pcall(function() return game.playerActor:getNVGActive() end)
	return ok and on == true
end

-- Pendant le marquage, couleur et mélange sont figés : seul le canal rouge compte, et la forme.
local pens = setmetatable({}, { __mode = 'k' })
local function pen(g)
	local p = pens[g]
	if not p then
		p = setmetatable({ setColor = function() end, setBlendMode = function() end }, { __index = g })
		pens[g] = p
	end
	return p
end

--- Marque dans le tampon « ne pas éclairer » ce que draw(crayon) trace : le même code de dessin
-- que le signal. draw ne doit tracer que son cœur opaque (un voile y deviendrait un aplat en
-- plein noir). under : le signal est au sol, les personnages sont dessinés après lui ; le
-- marquage est alors effacé sous le joueur, qui sinon resterait en pleine couleur.
function world_layer.emissive(g, draw, under)
	local target = game and game.skipLightBuffer
	if not (target and g.setCanvas and g.getCanvas) then return false end
	local canvas, shader = g.getCanvas(), g.getShader and g.getShader()
	g.setCanvas(target)
	if g.setShader then g.setShader() end
	g.setColor(255, 0, 0, 255)
	local ok, err = pcall(draw, pen(g))
	if under then
		local px, py = player()
		if px then
			g.setColor(0, 0, 0, 255)
			g.circle('fill', px, py, world_layer.PLAYER_RADIUS, 20)
		end
	end
	g.setCanvas(canvas)
	if g.setShader then g.setShader(shader) end
	g.setColor(255, 255, 255, 255)
	-- le jeu n'efface ce tampon que si quelque chose y a été dessiné
	if render then render.roofDrawn = true end
	if not ok then error(err, 0) end
	return true
end

-- Teinte, bruit et lignes de la vision nocturne du jeu (game/shaders/desaturate_vignette.lua).
world_layer.NVG_GLSL = [[
	extern float u_time;

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen)
		{
			vec4 c = Texel(tex, uv) * color;
			float l = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
			vec2 cell = ceil(love_PixelCoord.xy / 3.0) / love_ScreenSize.xy * 3.0 + u_time;
			float n = fract(sin(mod(dot(cell, vec2(12.9898, 78.233)), 3.14)) * 43758.5453);
			float line = 1.0 - min(1.0, floor(mod(love_PixelCoord.y + 0.5, 6.0) / 3.0)) * 0.2;
			float v = min(1.0, (0.10 + l * 1.05) * (0.7 + 0.5 * n)) * line;
			return vec4(vec3(145.0 / 255.0, 1.0, 196.0 / 255.0) * v, c.a);
		}
	#endif
]]

local shaders_by_graphics = setmetatable({}, { __mode = 'k' })

--- Exécute draw() ; lunettes allumées, ses couleurs passent dans celles de la vision nocturne.
function world_layer.overlay(g, draw)
	if not (goggles() and g.newShader and g.setShader) then return draw() end
	local tint = shaders_by_graphics[g]
	if tint == nil then
		local ok, made = pcall(g.newShader, world_layer.NVG_GLSL)
		tint = ok and made or false
		shaders_by_graphics[g] = tint
	end
	if not tint then return draw() end
	local shader = g.getShader and g.getShader()
	pcall(tint.send, tint, 'u_time', love.timer.getTime() % 10)
	g.setShader(tint)
	local ok, err = pcall(draw)
	g.setShader(shader)
	if not ok then error(err, 0) end
end

return world_layer
