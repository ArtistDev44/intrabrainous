-- DEAD SIGNAL — interface verte en mode Zombie.
--
-- Les bleus et les rouges de l'interface deviennent verts par un shader posé le
-- temps du dessin, sans jamais changer les couleurs du jeu : images de planche,
-- textes, couleurs copiées dans des éléments déjà créés, tout passe par là, et
-- restaurer consiste à ne plus poser le shader.
--   - le menu principal (game/main_menu/renderer.lua), la partie
--     (game/main_renderer.lua) et le chargement appellent gui.performDrawing par
--     la table `gui`, que les mods partagent (game/steam_envinit.lua) ;
--   - love.graphics est la même table pour le jeu et le mod : pendant le dessin,
--     setShader() rend notre shader au lieu d'aucun (un élément qui pose le sien
--     ne le fait pas perdre aux suivants) ;
--   - le HUD du mod (couches à part) passe par ui_tint.draw ;
--   - le curseur de la souris est un curseur matériel, fabriqué à partir des images
--     du jeu (game/render.lua setupCursor -> doCursorFromFile) : on le refait avec
--     le shader posé, puis sans lui pour rendre l'original ;
--   - la ligne de visée se dessine dans le monde (game/visual/aim_line_renderer.lua,
--     table playerActor.aimLineRenderer). Le viseur est un élément gui, déjà couvert.
--
-- Deux déclencheurs indépendants :
--   ui_tint.apply() / ui_tint.restore() : l'extension « mode zombie », à chaud ;
--   ui_tint.watch(fn) : une condition lue à chaque dessin (scripts/controller.lua).
--
-- Bleu -> vert émeraude, à luminosité égale (contrastes du jeu conservés).
-- Rouge -> vert citron, plus clair : un danger reste distinct. Gris, blanc,
-- jaune, orange et verts ne bougent pas.
--
-- Une exception : la flèche de direction du jeu (ui_tint.KEEP) garde son rouge, sinon
-- elle devenait un triangle vert. Le shader la reconnaît à sa place dans la planche.
local ui_tint = {}

ui_tint.KEEP = 'move_direction_indicator'

ui_tint.SHADER_GLSL = [[
uniform vec4 dsKeep; // place de la flèche du jeu dans sa planche : u0, v0, u1, v1

vec3 ds_rgb(float h, float s, float v) {
    vec3 k = clamp(abs(mod(h / 60.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
    return v * mix(vec3(1.0), k, s);
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec4 p = Texel(tex, uv) * color;
    float v = max(p.r, max(p.g, p.b));
    float d = v - min(p.r, min(p.g, p.b));
    if (d <= 0.0) return p;
    float s = d / v;
    float h = (p.r >= v) ? mod((p.g - p.b) / d, 6.0)
        : (p.g >= v) ? (p.b - p.r) / d + 2.0 : (p.r - p.g) / d + 4.0;
    h *= 60.0;
    float hue;
    float gain = 1.0;
    if (h >= 320.0 && uv.x > dsKeep.x && uv.y > dsKeep.y && uv.x < dsKeep.z && uv.y < dsKeep.w) return p;
    if (h >= 160.0 && h <= 285.0) {
        hue = 125.0 + (h - 160.0) / 125.0 * 25.0;
    } else if (h >= 320.0 || h <= 18.0) {
        float a = h > 180.0 ? h - 360.0 : h;
        hue = 70.0 + (a + 40.0) / 58.0 * 15.0;
        gain = 1.6;
    } else {
        return p;
    }
    vec3 luma = vec3(0.2126, 0.7152, 0.0722);
    vec3 green = ds_rgb(hue, s, v);
    green *= min(1.0, gain * dot(p.rgb, luma) / dot(green, luma));
    return vec4(mix(p.rgb, green, smoothstep(0.08, 0.18, s)), p.a);
}
]]

local state = { forced = false, watched = nil, drawing = false }

local function graphics()
	return (state.love or love).graphics
end

local function shader()
	if state.shader or state.failed then return state.shader end
	local ok, made = pcall(function()
		local g = graphics()
		assert(g.newShader and g.setShader and g.getShader, 'shaders indisponibles')
		return g.newShader(ui_tint.SHADER_GLSL)
	end)
	if ok and made then
		state.shader = made
	else
		state.failed = true
		if state.log then state.log('interface verte impossible : ' .. tostring(made)) end
	end
	return state.shader
end

function ui_tint.isActive()
	if state.forced then return true end
	if not state.watched then return false end
	local ok, active = pcall(state.watched)
	return ok and active == true
end

--- Refait les curseurs du jeu, verts ou d'origine. Peut tomber en plein dessin :
-- push('all') rend au jeu sa toile, sa couleur, son mode de fusion et son shader.
local function makeCursor(tint)
	state.cursorTinted = tint ~= nil
	if not tint then return state.setupCursor(state.render) end
	local g = graphics()
	g.push('all')
	g.origin()
	g.setShader(tint)
	local ok, err = pcall(state.setupCursor, state.render)
	g.pop()
	if not ok and state.log then state.log('curseur vert impossible : ' .. tostring(err)) end
end

--- Suit l'état à chaud. Avant le premier curseur du jeu, rien à refaire.
local function syncCursor(active)
	if not (state.render and state.render.cursorIdle) then return end
	local tint = active and shader() or nil
	if (tint ~= nil) ~= (state.cursorTinted == true) then makeCursor(tint) end
end

--- Après un plantage du dessin : les éléments dont l'image est introuvable ou absente.
-- @return « classe=image … », vide si aucun
function ui_tint.missingImages(root, quads)
	local found, seen = {}, {}
	for _, element in pairs(root and root.allCreatedElements or {}) do
		local name = type(element) == 'table' and element.quad
		local background = type(element) == 'table' and tostring(element.class):match('^MainMenuBackground')
		if (type(name) == 'string' and not (quads and quads[name])) or (background and name == nil) then
			local entry = tostring(element.class) .. '=' .. tostring(name)
			if not seen[entry] then
				seen[entry] = true
				found[#found + 1] = entry
			end
		end
	end
	return table.concat(found, ' ')
end

--- Note ce relevé dans mod_settings.cfg (dead_signal.plantage), sans jamais masquer l'erreur.
local function noteCrash(err)
	pcall(function()
		local found = ui_tint.missingImages(state.root or gui, quadLoader and quadLoader.allQuads)
		require('scripts/run_report').writeCrashNote((found ~= '' and found or 'aucun element') .. ' | ' .. tostring(err))
	end)
end

--- Indique au shader où est la flèche du jeu, dès que sa planche est chargée.
local function keepArrow(tint)
	if state.kept == tint then return end
	local q = quadLoader and quadLoader.allQuads and quadLoader.allQuads[ui_tint.KEEP]
	local x, y, w, h, W, H
	if q then
		x, y, w, h = tonumber(q.x), tonumber(q.y), tonumber(q.w), tonumber(q.h)
		W, H = tonumber(q.imgW), tonumber(q.imgH)
	end
	if not (x and y and w and h and W and H) then return end
	state.kept = tint -- une seule tentative : un jeu différent ne doit pas coûter à chaque image
	local ok, err = pcall(tint.send, tint, 'dsKeep', { x / W, y / H, (x + w) / W, (y + h) / H })
	if not ok and state.log then state.log('flèche du jeu teintée avec le reste : ' .. tostring(err)) end
end

--- Dessine en vert si le mode le demande ; sinon tel quel.
function ui_tint.draw(fn, ...)
	if state.drawing then return fn(...) end
	local active = ui_tint.isActive()
	syncCursor(active)
	local tint = active and shader()
	if not tint then return fn(...) end
	keepArrow(tint)
	local g = graphics()
	local set, previous = g.setShader, g.getShader()
	local function keep(other) return set(other or tint) end
	g.setShader = keep
	set(previous or tint)
	state.drawing = true
	local ok, err = pcall(fn, ...)
	state.drawing = false
	if g.setShader == keep then g.setShader = set end
	set(previous)
	if not ok then
		noteCrash(err)
		error(err, 0)
	end
end

--- Curseur : le jeu le refait aussi à chaque changement de résolution.
local function hookCursor(target)
	if not (target and target.setupCursor) or state.render == target then return end
	local original = target.setupCursor
	state.render, state.setupCursor = target, original
	state.cursorWrapper = function() makeCursor(ui_tint.isActive() and shader() or nil) end
	target.setupCursor = state.cursorWrapper
end

local function hookAimLine(aim)
	if not (aim and aim.draw) or state.aim == aim then return end
	local original = aim.draw
	state.aim, state.aimDraw = aim, original
	state.aimWrapper = function(...) return ui_tint.draw(original, ...) end
	aim.draw = state.aimWrapper
end

--- Enveloppe une seule fois les dessins du jeu ; inerte tant que rien n'est actif.
-- @param options gui, love, render, aim, log : injectables pour les tests.
local function hook(options)
	options = options or {}
	state.love = options.love or state.love
	state.log = options.log or state.log
	hookCursor(options.render or render)
	hookAimLine(options.aim or (playerActor and playerActor.aimLineRenderer))
	local root = options.gui or gui
	if not (root and root.performDrawing) then return false end
	if state.root ~= root then
		local original = root.performDrawing
		state.root, state.original = root, original
		state.wrapper = function(...) return ui_tint.draw(original, ...) end
		root.performDrawing = state.wrapper
	end
	return true
end

--- Extension activée : interface verte partout, menu principal compris.
function ui_tint.apply(options)
	state.forced = true
	local hooked = hook(options)
	syncCursor(true)
	return hooked
end

--- Extension désactivée. Une partie avec le mutator Zombie reste verte.
function ui_tint.restore()
	state.forced = false
	syncCursor(ui_tint.isActive())
end

--- Condition automatique (nil pour la retirer).
function ui_tint.watch(condition, options)
	state.watched = condition
	if condition then return hook(options) end
	return true
end

--- Rend au jeu sa fonction d'origine et oublie tout (tests).
function ui_tint.remove()
	state.forced, state.watched = false, nil
	syncCursor(false)
	if state.render and state.render.setupCursor == state.cursorWrapper then
		state.render.setupCursor = state.setupCursor
		state.render = nil
	end
	if state.aim and state.aim.draw == state.aimWrapper then
		state.aim.draw = state.aimDraw
		state.aim = nil
	end
	if state.root and state.root.performDrawing == state.wrapper then
		state.root.performDrawing = state.original
		state.root = nil
	end
	state.shader, state.kept, state.failed, state.love, state.log = nil, nil, false, nil, nil
end

return ui_tint
