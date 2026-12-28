-- DRONE : la roue des capacités. Maintenir la touche, pointer un secteur, relâcher.
-- Ici : le secteur visé et le dessin ; l'ouverture et le choix sont dans controller.lua.
local config = require('scripts/config')
local rules = require('scripts/rules')
local texts = require('localization/texts')
local icons = require('scripts/wheel_icons')

local wheel = {
	TAP = 0.25, -- plus court et sans choix : capacité précédente
	DELAY = 0.12, -- un appui bref n'affiche rien
}

local COUNT = #config.actions
local STEP = 2 * math.pi / COUNT

--- now : l'instant de l'ouverture.
function wheel.new(source, button, now)
	return { source = source, button = button, t0 = now, seen = now, pick = nil }
end

--- Le secteur dans la direction (x, y) : 1 en haut, puis dans le sens des aiguilles.
function wheel.sector(x, y)
	local angle = math.atan2(y, x) + math.pi / 2
	return math.floor(angle / STEP + 0.5) % COUNT + 1
end

local function unit(H) return math.max(1, math.floor(H / 540 + 0.5)) end

--- Souris : rien tant qu'elle n'a pas bougé (un appui bref ne choisit pas au hasard), puis
-- le secteur vu du centre de l'écran ; revenue au centre, aucun choix.
function wheel.mouse(w, mx, my, W, H)
	local u = unit(H)
	if not w.sx then w.sx, w.sy = mx, my end
	if not w.moved then
		if (mx - w.sx) ^ 2 + (my - w.sy) ^ 2 < (10 * u) ^ 2 then return end
		w.moved = true
	end
	local x, y = mx - W / 2, my - H / 2
	w.pick = x * x + y * y >= (30 * u) ^ 2 and wheel.sector(x, y) or nil
end

--- Manette : le stick le plus poussé des deux ; relâché, le dernier choix reste.
function wheel.stick(w, rx, ry, lx, ly)
	local x, y = rx, ry
	if lx * lx + ly * ly > x * x + y * y then x, y = lx, ly end
	if x * x + y * y >= 0.25 then w.pick = wheel.sector(x, y) end
end

-- Dessin ---------------------------------------------------------------------
-- Anneau à secteurs et fiche de la capacité visée. Toutes les mesures sont données pour
-- un écran de 1080 lignes puis multipliées par S = H / 1080. Couleurs de 0 à 255.

local ACCENT, TEXT, DIM = { 128, 214, 140 }, { 216, 212, 201 }, { 154, 150, 140 }
local LIGHT, MID, DARK = { 206, 248, 206 }, { 74, 150, 98 }, { 36, 84, 60 }
local GREY, INK, PANEL = { 92, 92, 88 }, { 6, 10, 10 }, { 10, 16, 17 }
local DANGER = { 196, 100, 84 }

local INNER, OUTER, GROWTH, GAP, SEGMENTS = 150, 330, 16, 5, 10
local RADIUS = 242 -- centre du contenu d'un secteur

local function color(g, c, a) g.setColor(c[1], c[2], c[3], a or 255) end

local fonts_ = {}
--- Pixellari à la taille voulue ; à défaut, la police reçue de l'écran du drone.
local function font(size, fallback)
	local f = fonts_[size]
	if f == nil then
		local ok, made = pcall(function()
			local object = love.graphics.newFont('fonts/Pixellari.ttf', size)
			object:setFilter('nearest', 'nearest')
			return object
		end)
		f = ok and made or false
		fonts_[size] = f
	end
	return f or fallback
end

local function widthOf(f, str, size)
	if f and f.getWidth then return f:getWidth(str) end
	return #str * size / 2
end

--- La police de la taille voulue, réduite tant que le texte dépasse max.
local function fit(S, fallback, str, size, max)
	local px = math.max(10, math.floor(size * S + 0.5))
	local f = font(px, fallback)
	while px > 10 and widthOf(f, str, px) > max do
		px = px - 1
		f = font(px, fallback)
	end
	return f, px, widthOf(f, str, px)
end

local function polar(cx, cy, r, a) return cx + math.cos(a) * r, cy + math.sin(a) * r end

--- Secteur d'anneau, jour de largeur constante. Le moteur ne remplit que des polygones
-- convexes : le fond est posé par tranches, puis le contour d'un seul trait.
local function sector(g, cx, cy, a0, a1, r0, r1, gap, fill, alpha, edge, width)
	local outer, inner = {}, {}
	for k = 0, SEGMENTS do
		local t = k / SEGMENTS
		local e0, e1 = gap / r0, gap / r1
		outer[k] = { polar(cx, cy, r1, a0 + e1 + (a1 - a0 - 2 * e1) * t) }
		inner[k] = { polar(cx, cy, r0, a0 + e0 + (a1 - a0 - 2 * e0) * t) }
	end
	color(g, fill, alpha)
	for k = 1, SEGMENTS do
		local a, b, c, d = outer[k - 1], outer[k], inner[k], inner[k - 1]
		g.polygon('fill', a[1], a[2], b[1], b[2], c[1], c[2], d[1], d[2])
	end
	local path = {}
	local function add(p) path[#path + 1], path[#path + 2] = p[1], p[2] end
	for k = 0, SEGMENTS do add(outer[k]) end
	for k = SEGMENTS, 0, -1 do add(inner[k]) end
	add(outer[0])
	g.setLineWidth(width)
	color(g, edge)
	g.line(path)
end

local function arc(g, cx, cy, r, a0, a1, width)
	local path = {}
	for k = 0, 2 * SEGMENTS do
		local x, y = polar(cx, cy, r, a0 + (a1 - a0) * k / (2 * SEGMENTS))
		path[#path + 1], path[#path + 2] = x, y
	end
	g.setLineWidth(width)
	g.line(path)
end

--- Panneau à coins coupés.
local function box(g, x0, y0, x1, y1, cut, alpha, edge, width)
	local points = { x0 + cut, y0, x1 - cut, y0, x1, y0 + cut, x1, y1 - cut, x1 - cut, y1,
		x0 + cut, y1, x0, y1 - cut, x0, y0 + cut }
	color(g, INK, alpha)
	g.polygon('fill', points)
	if not edge then return end
	points[#points + 1], points[#points + 2] = x0 + cut, y0
	g.setLineWidth(width)
	color(g, edge)
	g.line(points)
end

--- Texte centré verticalement sur y.
local function text(write, g, f, px, str, x, y, c, align)
	local h = f and f.getHeight and f:getHeight() or px
	write(g, str, x, y - h / 2, c, f, align or 'center')
end

--- Une case par unité de réserve, groupées par coût d'un usage.
local function pips(g, cx, y, left, max, cost, S)
	local size = math.max(4, math.floor(10 * S + 0.5))
	local gap = math.max(2, math.floor(4 * S + 0.5))
	local groups = cost > 1 and math.floor(max / cost) - 1 or 0
	local x = math.floor(cx - (max * size + (max - 1 + groups) * gap) / 2)
	for i = 1, max do
		local full = i <= left
		color(g, full and LIGHT or DANGER)
		g.rectangle('fill', x, y, size, size)
		color(g, full and ACCENT or INK)
		g.rectangle('fill', x + 1, y + 1, size - 2, size - 2)
		x = x + size + gap + (cost > 1 and i % cost == 0 and gap or 0)
	end
end

--- La réserve d'une capacité : reste, maximum, coût, vide (pas de quoi l'utiliser).
local function stock(d, name)
	local left, max = rules.left(d, name)
	local cost = math.max(1, config.cost[name] or 1)
	return left, max, cost, left ~= nil and left < cost
end

local function format(key, value)
	local ok, str = pcall(string.format, texts.get(key), value)
	return ok and str or texts.get(key)
end

local function countLabel(d, name)
	local left, max, _, empty = stock(d, name)
	if not left then return texts.get('MODDRONE_WHEEL_NOLIMIT') end
	local reserve = config.reserve[name]
	local str = left .. ' / ' .. max .. ' ' .. texts.get('MODDRONE_WHEEL_' .. reserve:upper())
	if empty then
		return texts.get(left > 0 and 'MODDRONE_WHEEL_SHORT' or 'MODDRONE_WHEEL_EMPTY') .. '  (' .. str .. ')'
	end
	for other, pool in pairs(config.reserve) do
		if pool == reserve and other ~= name then
			return str .. '  (' .. format('MODDRONE_WHEEL_SHARED', texts.get('MODDRONE_' .. other:upper())) .. ')'
		end
	end
	return str
end

--- Ce qu'il faut relâcher : la touche réellement attribuée, ou le bouton de la manette.
function wheel.hint(w)
	if w.source == 'pad' then
		return format('MODDRONE_WHEEL_HINT_PAD', w.button == 'leftshoulder' and 'LB' or 'RB')
	end
	local ok, key = pcall(function() return keyBinding:getShortCommandKey('mod_drone_wheel') end)
	return format('MODDRONE_WHEEL_HINT_KEY', ok and type(key) == 'string' and key or 'T')
end

local function content(g, W, H, w, d, f16, write)
	local S = H / 1080
	local cx, cy = math.floor(W / 2), math.floor(H / 2)
	local line = math.max(1, math.floor(2 * S + 0.5))
	local scale = math.max(1, math.floor(3 * S + 0.5))
	local half = STEP / 2
	for i, name in ipairs(config.actions) do
		local angle = (i - 1) * STEP - math.pi / 2
		local left, max, cost, empty = stock(d, name)
		local picked = w.pick == i
		sector(g, cx, cy, angle - half, angle + half, INNER * S,
			(OUTER + (picked and GROWTH or 0)) * S, GAP * S,
			picked and DARK or PANEL, picked and 235 or empty and 165 or 200,
			picked and ACCENT or empty and DANGER or DARK, picked and 2 * line or line)
		local x, y = polar(cx, cy, (RADIUS + (picked and 8 or 0)) * S, angle)
		icons.draw(g, name, x, y - 22 * S, scale, empty)
		local label = texts.get('MODDRONE_' .. name:upper())
		local f, px = fit(S, f16, label, 20, 150 * S)
		text(write, g, f, px, label, x, y + 30 * S, picked and LIGHT or empty and GREY or TEXT)
		if empty or not left then
			local note = texts.get(not left and 'MODDRONE_WHEEL_UNLIMITED'
				or left > 0 and 'MODDRONE_WHEEL_SHORT' or 'MODDRONE_WHEEL_EMPTY')
			f, px = fit(S, f16, note, 16, 140 * S)
			text(write, g, f, px, note, x, y + 52 * S, empty and DANGER or MID)
		else
			pips(g, x, math.floor(y + 46 * S), left, max, cost, S)
		end
		if i == d.action then -- la capacité en cours
			color(g, ACCENT)
			arc(g, cx, cy, (INNER - 10) * S, angle - half + 0.06, angle + half - 0.06,
				math.max(2, math.floor(5 * S + 0.5)))
		end
		if picked then -- la flèche vers le choix
			color(g, LIGHT)
			local tx, ty = polar(cx, cy, (INNER - 8) * S, angle)
			local ax, ay = polar(cx, cy, (INNER - 34) * S, angle - 0.11)
			local bx, by = polar(cx, cy, (INNER - 34) * S, angle + 0.11)
			g.polygon('fill', tx, ty, ax, ay, bx, by)
		end
	end

	-- La fiche : la capacité visée, sinon celle en cours.
	local name = config.actions[w.pick or d.action]
	box(g, cx - 370 * S, cy + 368 * S, cx + 370 * S, cy + 464 * S, 10 * S, 232,
		w.pick and ACCENT or DARK, line)
	local count = countLabel(d, name)
	local f, px, used = fit(S, f16, count, 20, 450 * S)
	text(write, g, f, px, count, cx + 348 * S, cy + 392 * S, TEXT, 'right')
	local label = texts.get('MODDRONE_' .. name:upper())
	f, px = fit(S, f16, label, 32, 680 * S - used)
	text(write, g, f, px, label, cx - 348 * S, cy + 392 * S, ACCENT, 'left')
	local info = texts.get('MODDRONE_INFO_' .. name:upper())
	f, px = fit(S, f16, info, 20, 710 * S)
	text(write, g, f, px, info, cx, cy + 436 * S, TEXT)

	local hint = wheel.hint(w)
	f, px, used = fit(S, f16, hint, 16, 900 * S)
	box(g, cx - used / 2 - 16 * S, cy + 483 * S, cx + used / 2 + 16 * S, cy + 513 * S, 6 * S, 205)
	text(write, g, f, px, hint, cx, cy + 498 * S, DIM)
end

local broken = false

--- Une panne de dessin ne coûte que l'image de la roue : elle reste utilisable et le
-- reste de l'écran du drone aussi.
function wheel.draw(g, W, H, u, w, d, f16, write)
	if broken or (not w.pick and love.timer.getTime() - w.t0 < wheel.DELAY) then return end
	-- Bords francs : un contour lissé laisserait des coutures entre les tranches.
	local had, style = pcall(function() return g.getLineStyle() end)
	pcall(function() g.setLineStyle('rough') end)
	local ok, err = pcall(content, g, W, H, w, d, f16, write)
	if had and style then pcall(function() g.setLineStyle(style) end) end
	g.setLineWidth(1)
	g.setColor(255, 255, 255, 255)
	if not ok then
		broken = true
		print('[DRONE] roue non dessinée : ' .. tostring(err))
	end
end

return wheel
