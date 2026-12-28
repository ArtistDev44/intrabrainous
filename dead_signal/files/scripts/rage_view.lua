-- DEAD SIGNAL — la rage de l'adrénaline (scripts/sewer_story.lua) : plus aucun noir, filtre
-- rouge, secousses. Aucune image du jeu : tout est tracé en primitives.
--
-- API du jeu (_reference/api_dump) :
--   Le noir vient de la composition finale : couleur × lightmap, lightmap =
--     radiosity:getRenderBuffer() (game/shaders/contrast.lua, game/radiosity.lua src 1163).
--     Juste avant MAIN_FRAMEBUFFER_PRIORITY, on y écrit un plancher de lumière blanche en mode
--     'lighten' (maximum par canal) : sans accumulation d'une image à l'autre, et le tampon est
--     recalculé par le jeu à l'image suivante. Lampes, ombres et pièces noires disparaissent.
--   Acteurs hors du cône de vue : entity:setLOSOverride / increaseRenderAlpha /
--     enterVisibilityRange (game/entity.lua src 725-749, game/actor.lua).
--   Secousses : camera:addRecoil(x, y), le recul des armes (game/camera_extension.lua src 83),
--     qui retombe tout seul.
--   Lunettes : player:getNVGActive / disableNVG(true) (player_controller.lua src 6406-6430).
--   Brouillard de guerre (mutator du jeu) : game.fogOfWar + render:setupActorShaders.
--
-- Une panne de dessin coupe le dessin, jamais la partie. stop() rend tout, lunettes comprises.
local log = require('scripts/log')

local rage_view = {}

rage_view.FULL_LIGHT = 1.5        -- lumière blanche écrite à plein effet
-- Intensité du rouge à plein effet. TINT : part de rouge, vert, bleu retirée (monter vert et
-- bleu rougit plus, 1 = plus aucun). LIFT : rouge ajouté, pour que l'herbe et les murs virent
-- au rouge vif au lieu de noircir (0 = aucun ; trop haut, les contrastes s'écrasent).
rage_view.TINT = { 0, 0.80, 0.85 }
rage_view.LIFT = 0.24
rage_view.SHAKE = 7               -- px : secousse la plus forte
rage_view.SHAKE_REDUCED = 1.5     -- réglage « mouvements réduits »
rage_view.SHAKE_EVERY = 0.04      -- s
rage_view.GOGGLES_OFF = 0.35      -- à partir de ce niveau, les lunettes sont retirées
rage_view.REVEAL = 0.25           -- à partir de ce niveau, les infectés hors champ se voient
rage_view.REVEAL_EVERY = 0.25     -- s
rage_view.LIGHT_DEPTH = -0.5      -- avant la composition finale
rage_view.TINT_DEPTH = 5.6        -- au-dessus du masque noir (+5.5), sous le HUD

rage_view.SHADER = [[
	extern number u_level;
	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
		{
			return vec4(u_level, u_level, u_level, 1.0);
		}
	#endif
]]

local level, shader = 0, nil
local pulse = 1 -- respiration du rouge (rage_view.breathe)
local objects, broken = nil, false
local revealed, revealWorld, revealTimer, shakeTimer, fow = {}, nil, 0, 0, false
local goggles = nil -- joueur à qui les lunettes ont été retirées

local function fail(what, err)
	broken = true
	log.noteError('[rage] ' .. what .. ' : ' .. tostring(err))
end

--- Plancher de lumière dans la lightmap du jeu.
local function drawLight()
	if level <= 0 then return end
	local g = love.graphics
	local buffer = radiosity and radiosity.getRenderBuffer and radiosity:getRenderBuffer()
	if not buffer then return end
	shader = shader or g.newShader(rage_view.SHADER)
	local previous = { g.getCanvas() }
	g.push()
	g.origin()
	local ok, err = pcall(function()
		g.setCanvas(buffer)
		g.setBlendMode('lighten', 'premultiplied')
		shader:send('u_level', level * rage_view.FULL_LIGHT)
		g.setShader(shader)
		local w, h = buffer:getDimensions()
		g.rectangle('fill', 0, 0, w, h)
	end)
	g.pop()
	g.setShader()
	g.setBlendMode('alpha', 'alphamultiply')
	g.setCanvas(unpack(previous))
	if not ok then error(err) end
end

--- Un dessin en coordonnées monde, caméra remise si un conduit l'a laissée coupée.
local function inWorld(paint)
	local g, restore = love.graphics, false
	if camera.isSet == false and camera.set then
		camera:set()
		restore = true
	end
	local ok, err = pcall(paint, g)
	g.setBlendMode('alpha', 'alphamultiply')
	g.setColor(255, 255, 255, 255)
	if restore then camera:unset() end
	if not ok then error(err) end
end

--- Teinte : le rouge est relevé ('screen') puis vert et bleu sont multipliés. Les contrastes
-- et les détails restent ; rien n'est masqué. Le HUD, dessiné après, n'est pas touché.
local function drawTint()
	if level <= 0 then return end
	inWorld(function(g)
		local x, y, w, h = camera:getViewBox()
		local t = rage_view.TINT
		local red = level * pulse
		local function cover(mode, r, gr, b)
			g.setBlendMode(mode, 'premultiplied')
			g.setColor(255 * r, 255 * gr, 255 * b, 255)
			g.rectangle('fill', x - w * 0.1, y - h * 0.1, w * 1.2, h * 1.2)
		end
		cover('screen', rage_view.LIFT * red, 0, 0)
		cover('multiply', 1 - t[1] * red, 1 - t[2] * red, 1 - t[3] * red)
	end)
end

local PASSES = {
	{ depth = rage_view.LIGHT_DEPTH, draw = drawLight },
	{ depth = rage_view.TINT_DEPTH, draw = drawTint },
}

local function detach()
	for _, object in ipairs(objects or {}) do
		pcall(object.renderer.remove, object.renderer, object)
	end
	objects = nil
end

--- Pose (ou repose) les deux dessins. Hors du rendu uniquement.
local function attach()
	local renderer = priorityRenderer
	if objects then
		local first = objects[1]
		if first.renderer == renderer and (not renderer.activeRenderMap or renderer.activeRenderMap[first]) then
			return
		end
		detach()
	end
	local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	objects = {}
	for _, pass in ipairs(PASSES) do
		local object = { renderer = renderer, draw = function()
			if broken then return end
			local ok, err = pcall(pass.draw)
			if not ok then fail('dessin', err) end
		end }
		renderer:add(object, base + pass.depth)
		objects[#objects + 1] = object
	end
end

local function hideAgain()
	if game and revealWorld == game.worldObject then
		for npc in pairs(revealed) do pcall(npc.setLOSOverride, npc, false) end
	end
	revealed, revealWorld = {}, nil
end

local function reveal()
	local world = game and game.worldObject
	if not (world and world.getNPCs) then return end
	if world ~= revealWorld then revealed, revealWorld = {}, world end
	for _, npc in ipairs(world:getNPCs() or {}) do
		if not revealed[npc] and npc.setLOSOverride and not npc:getLOSOverride() then
			revealed[npc] = true
			npc:setLOSOverride(true)
			npc:increaseRenderAlpha()
			npc:enterVisibilityRange()
		end
	end
end

local function fogOfWar(off)
	if off and game.fogOfWar then
		fow = true
		game.fogOfWar = false
	elseif not off and fow then
		fow = false
		game.fogOfWar = true
	else
		return
	end
	if render and render.setupActorShaders then render:setupActorShaders() end
end

--- Chaque image. newLevel de 0 (jeu normal) à 1.
function rage_view.update(dt, newLevel)
	level = math.max(0, math.min(1, newLevel or 0))
	if level <= 0 then
		if objects or fow or next(revealed) then rage_view.stop() end
		return
	end
	if not broken then
		local ok, err = pcall(attach)
		if not ok then fail('pose', err) end
	end
	local player = getPlayerActor and getPlayerActor() or nil
	if level >= rage_view.GOGGLES_OFF and player and player.getNVGActive and player:getNVGActive() then
		goggles = player
		pcall(player.disableNVG, player, true)
	end
	if level >= rage_view.REVEAL then
		revealTimer = revealTimer - dt
		if revealTimer <= 0 then
			revealTimer = rage_view.REVEAL_EVERY
			local ok, err = pcall(reveal)
			if not ok then log.noteError('[rage] infectés : ' .. tostring(err)) end
		end
		pcall(fogOfWar, true)
	end
end

--- Respiration du rouge (scripts/sewer_mood.lua) : part du filtre gardée, au plus 1. La
-- lumière ne bouge pas : on ne voit jamais moins bien qu'avec le filtre fixe.
function rage_view.breathe(part) pulse = math.max(0, math.min(1, part or 1)) end

--- Secousse croissante puis retombante : progress de 0 à 1 sur la transition.
function rage_view.shake(dt, progress, reduced)
	if dt <= 0 or progress >= 1 then return end
	shakeTimer = shakeTimer - dt
	if shakeTimer > 0 then return end
	shakeTimer = rage_view.SHAKE_EVERY
	local force = (reduced and rage_view.SHAKE_REDUCED or rage_view.SHAKE) * math.sin(math.pi * progress)
	pcall(function()
		camera:addRecoil((math.random() * 2 - 1) * force, (math.random() * 2 - 1) * force)
	end)
end

--- Rend la vue du jeu. Idempotent. Les lunettes retirées se rallument à la touche.
function rage_view.stop()
	level, pulse = 0, 1
	detach()
	if shader and shader.release then pcall(shader.release, shader) end
	shader, broken, revealTimer, shakeTimer = nil, false, 0, 0
	hideAgain()
	pcall(fogOfWar, false)
	local player = goggles
	goggles = nil
	pcall(function()
		if player and player == getPlayerActor() and not (player.isDead and player:isDead())
			and player.enableNVG then
			player:enableNVG(true)
		end
	end)
end

return rage_view
