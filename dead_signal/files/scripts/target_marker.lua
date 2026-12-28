-- DEAD SIGNAL — marqueur de l'ennemi visé, en mode Zombie seulement.
--
-- Le jeu montre l'ennemi visé par un contour orangé (vérifié dans le bytecode) :
--   - game/player/player_controller.lua : tant que le joueur vise, objectSelector:getAimObject()
--     est rangé dans playerActor.aimObj (vidé quand il cesse de viser) et dessiné par
--     outlineShader:addDrawObject(obj, outlineShader.OUTLINE_COLOR_AIM) ;
--   - la prise dans le dos (playerActor.backAttackTarget) emploie la même couleur : elle
--     garde son contour, c'est un autre signal.
-- Ici : pour un zombie, ce contour n'est plus posé et un marqueur le remplace, dessiné dans
-- le monde (priorityRenderer, au-dessus du noir, sous le HUD du jeu) ; il suit le zombie.
-- La visée elle-même (curseur, laser) ne change pas.
local world_layer = require('scripts/world_layer')
local config = require('scripts/config')
local zombie_types = require('scripts/zombie_types')

local target_marker = {}

target_marker.PRIORITY_OFFSET = 31 -- au-dessus du noir (darkness, +5.5) et de la visière (+20)
target_marker.BASE_PRIORITY = 1000000
target_marker.STYLES = { 'coins', 'cercle', 'chevrons' }

local WHITE, RED, SHADOW = { 236, 236, 228 }, { 226, 52, 64 }, { 0, 0, 0 }

local state = { owner = nil, time = 0, target = nil, since = 0, downed = nil, object = nil }

local function settings()
	return config.targetMarker or {}
end

local function player()
	if getPlayerActor then return getPlayerActor() end
	return playerActor
end

-- ---------------------------------------------------------------------------
-- Formes : des polygones convexes autour de (0, 0), en unités du monde. Le dessin
-- du jeu et la planche diagnostics/viseur/ partent de la même liste.

local function add(list, color, alpha, ...)
	list[#list + 1] = { color = color, alpha = alpha, points = { ... } }
end

local function box(list, color, alpha, x, y, w, h)
	add(list, color, alpha, x, y, x + w, y, x + w, y + h, x, y + h)
end

local builders = {}

-- Image de référence : quatre coins blancs et une croix rouge en tirets (sans tiret du haut).
function builders.coins(list, half, t, age, cfg)
	local snap = 1 + 0.4 * math.max(0, 1 - age / 0.12) -- les coins se resserrent à l'acquisition
	local h, len, w = half * snap, half * 0.4, cfg.thickness or 1.5
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			local x, y = sx * h, sy * h
			box(list, WHITE, 255, math.min(x, x - sx * len), math.min(y, y - sy * w), len, w)
			box(list, WHITE, 255, math.min(x, x - sx * w), math.min(y - sy * w, y - sy * len), w, len - w)
		end
	end
	local gap, dash, thick = half * 0.35, half * 0.8, w * 1.5
	box(list, RED, 255, -gap - dash, -thick / 2, dash, thick)
	box(list, RED, 255, gap, -thick / 2, dash, thick)
	box(list, RED, 255, -thick / 2, gap, thick, dash)
end

-- Anneau rouge en quatre arcs qui tourne lentement, point blanc au centre.
function builders.cercle(list, half, t, age, cfg)
	local snap = 1 + 0.4 * math.max(0, 1 - age / 0.12)
	local w = cfg.thickness or 1.5
	local outer = half * 1.15 * snap
	local inner = outer - w * 1.3
	local steps, sweep = 6, math.rad(56)
	for arc = 0, 3 do
		local from = t * 0.9 + arc * math.pi / 2
		for i = 0, steps - 1 do
			local a, b = from + sweep * i / steps, from + sweep * (i + 1) / steps
			add(list, RED, 255,
				math.cos(a) * inner, math.sin(a) * inner, math.cos(a) * outer, math.sin(a) * outer,
				math.cos(b) * outer, math.sin(b) * outer, math.cos(b) * inner, math.sin(b) * inner)
		end
	end
	box(list, WHITE, 255, -w / 2, -w / 2, w, w)
end

-- Quatre pointes rouges tournées vers l'ennemi, qui battent, et un trait blanc dessous.
function builders.chevrons(list, half, t, age, cfg)
	local snap = 1 + 0.4 * math.max(0, 1 - age / 0.12)
	local w = cfg.thickness or 1.5
	local tip = (half * 0.85 + math.sin(t * 6) * 1.2) * snap
	local back, side = tip + half * 0.45, half * 0.28
	add(list, RED, 255, 0, -tip, -side, -back, side, -back)
	add(list, RED, 255, 0, tip, side, back, -side, back)
	add(list, RED, 255, -tip, 0, -back, side, -back, -side)
	add(list, RED, 255, tip, 0, back, -side, back, side)
	box(list, WHITE, 220, -half * 0.6, half * 1.45 * snap, half * 1.2, w)
end

--- Liste { color, alpha, points } du style (inconnu : 'coins'). t : temps qui passe (s),
--- age : temps depuis que cet ennemi est visé (s).
function target_marker.shapes(style, half, t, age)
	local cfg = settings()
	local list = {}
	local build = builders[style] or builders.coins
	build(list, half, t or 0, age or 1, cfg)
	if cfg.shadow ~= false then -- ombre d'une unité : lisible sur les sols clairs
		local all = {}
		for _, s in ipairs(list) do
			local p = {}
			for i, v in ipairs(s.points) do p[i] = v + 0.8 end
			all[#all + 1] = { color = SHADOW, alpha = 140, points = p }
		end
		for _, s in ipairs(list) do all[#all + 1] = s end
		return all
	end
	return list
end

-- ---------------------------------------------------------------------------
-- Cible

local function active()
	local owner, cfg = state.owner, settings()
	return cfg.enabled ~= false and owner ~= nil and owner.currentWorldObj ~= nil
		and owner.features ~= nil and owner.features.zombie == true
end

--- L'entrée du contrôleur pour ce PNJ, ou {} s'il n'est plus suivi mais à terre.
local function zombieEntry(npc)
	for _, z in ipairs(state.owner.zombies or {}) do
		if z.actor == npc then return z end
	end
	if state.downed and state.downed.isDown(npc) then return {} end
end

local function isDead(npc)
	if npc.dead then return true end
	if npc.isDead then return npc:isDead() and true or false end
	return false
end

--- Le zombie visé et son entrée, ou nil.
function target_marker.target()
	if not active() then return end
	local p = player()
	local npc = p and p.aimObj
	if not npc or isDead(npc) or isDead(p) then return end
	local entry = zombieEntry(npc)
	if entry then return npc, entry end
end

-- ---------------------------------------------------------------------------
-- Contour du jeu

--- Vrai si ce contour de visée doit être remplacé par le marqueur.
local function replaces(obj, color)
	local shader = outlineShader
	if not (active() and settings().hideOutline ~= false) then return false end
	if color == nil or color ~= shader.OUTLINE_COLOR_AIM then return false end
	local p = player()
	if p and p.backAttackTarget == obj then return false end
	return zombieEntry(obj) ~= nil
end

local function wrapOutline()
	local shader = outlineShader
	if not (shader and shader.addDrawObject) then return end
	local hook = shader.__dsTargetMarker
	if not hook then
		hook = { original = shader.addDrawObject }
		shader.__dsTargetMarker = hook
		shader.addDrawObject = function(self, obj, color, ...)
			if hook.skip then
				local ok, skip = pcall(hook.skip, obj, color)
				if ok and skip then return end
			end
			return hook.original(self, obj, color, ...)
		end
	end
	hook.skip = replaces
end

-- ---------------------------------------------------------------------------
-- Dessin

function target_marker.draw()
	if game and game.hudHidden then return end
	local npc, entry = target_marker.target()
	if not npc then
		state.target = nil
		return
	end
	if npc ~= state.target then state.target, state.since = npc, state.time end
	local cfg = settings()
	local scale = entry.category and zombie_types.RENDER_SCALE[entry.category] or 1
	local x, y = npc:getPos()
	local g = love.graphics
	local r, gr, b, a = g.getColor()
	for _, s in ipairs(target_marker.shapes(cfg.style, (cfg.halfSize or 16) * scale,
			state.time, state.time - state.since)) do
		g.setColor(s.color[1], s.color[2], s.color[3], s.alpha)
		local p = {}
		for i = 1, #s.points, 2 do p[i], p[i + 1] = x + s.points[i], y + s.points[i + 1] end
		g.polygon('fill', p)
	end
	-- getColor rend du 0-1 et setColor lit du 0-255 : on remet la couleur par setColorRaw.
	if g.setColorRaw then g.setColorRaw(r, gr, b, a) else g.setColor(r, gr, b, a) end
end

--- À chaque image, par le contrôleur.
function target_marker.update(owner, dt)
	state.owner = owner
	state.time = state.time + (dt or 0)
	if state.downed == nil then
		local ok, downed = pcall(require, 'scripts/downed')
		state.downed = ok and type(downed) == 'table' and downed.isDown and downed or false
	end
	if not active() then return end
	wrapOutline()
	-- contour déjà posé avant notre premier passage
	local npc = target_marker.target()
	if npc and outlineShader and outlineShader.getDrawData then
		local data = outlineShader:getDrawData(npc)
		if data and replaces(npc, data[2]) then outlineShader:removeDrawObject(npc) end
	end
	if priorityRenderer and priorityRenderer.add then
		state.object = state.object or { draw = function()
			world_layer.overlay(love.graphics, target_marker.draw)
		end }
		local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or target_marker.BASE_PRIORITY
		priorityRenderer:add(state.object, base + target_marker.PRIORITY_OFFSET) -- sans effet s'il y est
	end
end

--- Fin de partie ou mode coupé : le jeu retrouve son contour.
function target_marker.stop()
	state.owner, state.target = nil, nil
	if state.object and priorityRenderer and priorityRenderer.remove then
		priorityRenderer:remove(state.object)
	end
	state.object = nil
end

return target_marker
