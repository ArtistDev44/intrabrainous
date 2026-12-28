-- DEAD SIGNAL — les murs colonisés respirent, à peine : un pixel de gonflement et de
-- frémissement, une teinte qui monte et redescend en quatre à six secondes, décalées d'un pan
-- de mur à l'autre, un peu plus sensibles près du joueur. Les morts pris au mur ne bougent pas.
--
-- Un petit shader posé sur les lots fixes (scripts/fungus.lua, scripts/fungus_walls.lua) :
-- aucun lot reconstruit, rien de calculé par pixel côté processeur. Les lots sont dessinés
-- dans l'image du jeu : lumière, obscurité et vision nocturne s'appliquent après.
-- Coupé par config.fungus.breathe = false ou le réglage « champignons ».
local config = require('scripts/config')

local breath = {}

breath.PERIOD = 40 * math.pi -- les deux rythmes y font un nombre entier de cycles

breath.GLSL = [[
varying vec2 worldPos;
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 vertex_position) {
	worldPos = vertex_position.xy;
	return transform_projection * vertex_position;
}
#endif
#ifdef PIXEL
extern number time;
extern vec2 player;
extern vec2 texel;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 screen_coords) {
	vec2 p = floor(worldPos);
	// les morts pris au mur sont marqués par un bleu à 254 au lieu de 255 : immobiles
	number live = color.b < 0.999 ? 0.0 : 1.0;
	number close = 1.0 - smoothstep(50.0, 160.0, distance(p, player));
	number phase = dot(p, vec2(0.021, 0.017)) + 2.0 * sin(p.x * 0.009 - p.y * 0.013);
	vec2 wave = vec2(sin(time * 1.3 + phase + p.y * 0.33), sin(time * 1.05 + phase * 1.7 + p.x * 0.29));
	// seuls quelques chapeaux et filaments remuent : des taches d'une douzaine de pixels
	number tuft = sin(p.x * 0.23 + 1.7 * sin(p.y * 0.07)) * sin(p.y * 0.19 + 1.3 * sin(p.x * 0.05));
	number moves = step(0.5 - 0.15 * close, tuft) * live;
	vec2 shift = floor(wave * 0.95 * moves + 0.5);
	vec4 c = Texel(tex, tc + shift * texel);
	number swell = sin(time * 1.3 + phase) * (0.05 + 0.025 * close) * live;
	c.rgb *= vec3(1.0 + swell * 1.3, 1.0 + swell, 1.0 + swell * 0.4);
	return c * vec4(color.rgb, color.a);
}
#endif
]]

function breath.enabled()
	if (config.fungus or {}).breathe == false then return false end
	local ok, value = pcall(function() return require('scripts/settings').get('champignons') end)
	return not (ok and value == 'non')
end

local shaders = setmetatable({}, { __mode = 'k' }) -- par moteur ; false : indisponible

--- Pose le shader pour les lots d'une planche. Rend true s'il est posé (à retirer ensuite).
-- time : secondes ; absent, l'horloge du moteur.
function breath.use(engine, texture, time)
	if not breath.enabled() then return false end
	local g = engine.graphics
	local shader = shaders[g]
	if shader == nil then
		local ok, made = pcall(function() return g.newShader(breath.GLSL) end)
		shader = ok and made or false
		shaders[g] = shader
	end
	if not shader then return false end
	local ok = pcall(function()
		local px, py = -1e6, -1e6
		local found, x, y = pcall(function() return game.playerActor:getCenter() end)
		if found and type(x) == 'number' then px, py = x, y end
		time = time or (engine.timer and engine.timer.getTime()) or 0
		shader:send('time', time % breath.PERIOD)
		shader:send('player', { px, py })
		shader:send('texel', { 1 / texture:getWidth(), 1 / texture:getHeight() })
		g.setShader(shader)
	end)
	return ok
end

return breath
