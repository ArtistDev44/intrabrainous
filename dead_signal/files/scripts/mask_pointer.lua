-- DEAD SIGNAL — le repère vers un masque ou un filtre, peint sur le sol.
--
-- Un pochoir usé comme on en voit sur les dalles d'une zone interdite : un cercle ocre, un masque
-- à deux cartouches, une pointe rouge brique tournée vers l'objet. La peinture est partielle : le
-- carrelage, l'herbe et les fissures se voient au travers et par les éclats.
--
-- Une marque ne suit pas Sean : elle est posée à une place du monde et y reste. Quand Sean s'en
-- éloigne, marche dessus ou change de côté, elle s'efface et une autre apparaît devant lui.
--
-- Deux couches (scripts/world_layer.lua) :
--   peinture : au sol, sous les corps, avant la composition du jeu : lampes, ombres et vision
--     nocturne s'y posent comme sur les dalles ;
--   voile : la même marque, très pâle, après le noir : elle se devine encore dans l'obscurité.
local world_layer = require('scripts/world_layer')

local mask_pointer = {}

mask_pointer.RADIUS = 56          -- px : où la marque est posée, depuis Sean
mask_pointer.NEAR = 28            -- px : plus près, Sean marche dessus
mask_pointer.FAR = 80             -- px : plus loin, elle est derrière lui
mask_pointer.SIDE = math.rad(35)  -- écart entre la marque et la direction de l'objet
mask_pointer.HIDE = 74            -- px : l'objet est là, sous les yeux
mask_pointer.FADE_IN, mask_pointer.FADE_OUT = 0.2, 0.3 -- s
mask_pointer.PAINT, mask_pointer.VEIL = 0.85, 0.28     -- opacités
mask_pointer.STEPS = 16
mask_pointer.HALF = 16            -- px : demi-côté de l'image

mask_pointer.GLYPH = { -- le masque : la coque, deux verres, deux cartouches, la soupape
	'....ppppp....',
	'..ppppppppp..',
	'..p...p...p..',
	'..p...p...p..',
	'..pp.ppp.pp..',
	'...ppppppp...',
	'.pp.ppppp.pp.',
	'pppp.ppp.pppp',
	'pppp.p.p.pppp',
	'.pp..ppp..pp.',
}
mask_pointer.COLORS = {
	p = { 186, 178, 148 }, -- blanc cassé
	r = { 172, 140, 60 },  -- ocre
	x = { 186, 60, 44 },   -- rouge brique
}

local function noise(x, y)
	local v = math.sin(x * 12.9898 + y * 78.233) * 43758.5453
	return v - math.floor(v)
end

local function soft(x, y)
	local ix, iy = math.floor(x), math.floor(y)
	local fx, fy = x - ix, y - iy
	local top = noise(ix, iy) + (noise(ix + 1, iy) - noise(ix, iy)) * fx
	local low = noise(ix, iy + 1) + (noise(ix + 1, iy + 1) - noise(ix, iy + 1)) * fx
	return top + (low - top) * fy
end

--- Ce qui reste de peinture sur ce pixel : 0 écaillé, 0,6 passé, 1 plein. Le cercle s'use plus
-- que le masque et la pointe, qui portent le sens.
local function left(dx, dy, kind)
	local n = 0.65 * soft(dx / 2.6 + 40, dy / 2.6 + 17) + 0.35 * noise(dx + 3, dy + 9)
	if kind ~= 'r' then n = n + 0.1 end
	return n < 0.24 and 0 or n < 0.4 and 0.6 or 1
end

--- Le pixel (dx, dy) de la marque tournée vers `angle`.
-- @return 'p' masque, 'r' cercle, 'x' pointe ou nil ; puis la part de peinture restante
function mask_pointer.at(dx, dy, angle)
	local c, s = math.cos(angle), math.sin(angle)
	local along, across = dx * c + dy * s, dy * c - dx * s
	local d = math.sqrt(dx * dx + dy * dy)
	local row = mask_pointer.GLYPH[dy + 6] or ''
	local kind
	if along >= 10.1 and along <= 15.6 and math.abs(across) <= (15.6 - along) * 0.85 + 0.25 then
		kind = 'x'
	elseif d >= 9 and d < 10.1 then
		kind = 'r'
	elseif dx >= -6 and row:sub(dx + 7, dx + 7) == 'p' then
		kind = 'p'
	end
	local paint = kind and left(dx, dy, kind) or 0
	if paint > 0 then return kind, paint end
end

--- Le rang de l'image pour cette direction (radians), et la direction qu'elle montre.
function mask_pointer.step(angle)
	local i = math.floor(angle / (2 * math.pi) * mask_pointer.STEPS + 0.5) % mask_pointer.STEPS
	return i + 1, i * 2 * math.pi / mask_pointer.STEPS
end

-- Une image par direction : tourner l'image au vol casserait la grille des pixels.
local images = setmetatable({}, { __mode = 'k' }) -- [g] = { image ou false, ... }

local function bake(g, step)
	local half = mask_pointer.HALF
	local angle = (step - 1) * 2 * math.pi / mask_pointer.STEPS
	local data = love.image.newImageData(half * 2 + 1, half * 2 + 1)
	for dy = -half, half do
		for dx = -half, half do
			local kind, paint = mask_pointer.at(dx, dy, angle)
			if kind then
				local c = mask_pointer.COLORS[kind]
				-- ImageData:setPixel lit 0-1, seul setColor est en 0-255 dans le jeu
				data:setPixel(dx + half, dy + half, c[1] / 255, c[2] / 255, c[3] / 255, paint) -- part de peinture : 0-1
			end
		end
	end
	local image = g.newImage(data)
	image:setFilter('nearest', 'nearest')
	return image
end

--- Peint d'avance les 16 images ; sans effet la fois suivante. Une image refusée n'est pas retentée.
function mask_pointer.prepare(g)
	local set = images[g]
	if set then return set end
	set = {}
	images[g] = set
	for step = 1, mask_pointer.STEPS do
		local ok, image = pcall(bake, g, step)
		set[step] = ok and image or false
	end
	return set
end

-- --- Les marques posées ------------------------------------------------------
local marks = {} -- { x, y, step, born, gone } ; la dernière est la bonne tant qu'elle n'a pas de gone

function mask_pointer.reset() marks = {} end

local function bearing(dx, dy, angle)
	return math.abs((math.atan2(dy, dx) - angle + math.pi) % (2 * math.pi) - math.pi)
end

--- Pose, garde ou efface les marques selon la place de Sean et l'objet visé (m.arrow).
-- @return les marques encore visibles, de la plus ancienne à la plus récente
function mask_pointer.update(m)
	local now, a = m.time or 0, m.arrow
	if a and a.distance < mask_pointer.HIDE then a = nil end
	local last = marks[#marks]
	if last and now < last.born then marks, last = {}, nil end -- une autre partie
	if last and last.gone then last = nil end
	local angle = a and math.atan2(a.y - m.py, a.x - m.px)
	if last then
		local dx, dy = last.x - m.px, last.y - m.py
		local d = math.sqrt(dx * dx + dy * dy)
		local kept = a and a.x == last.toX and a.y == last.toY
			and d >= mask_pointer.NEAR and d <= mask_pointer.FAR and bearing(dx, dy, angle) <= mask_pointer.SIDE
		if not kept then last.gone, last = now, nil end
	end
	if a and not last then
		local x = math.floor(m.px + math.cos(angle) * mask_pointer.RADIUS + 0.5)
		local y = math.floor(m.py + math.sin(angle) * mask_pointer.RADIUS + 0.5)
		marks[#marks + 1] = { x = x, y = y, toX = a.x, toY = a.y, born = now,
			step = mask_pointer.step(math.atan2(a.y - y, a.x - x)) }
	end
	for i = #marks, 1, -1 do
		if marks[i].gone and now - marks[i].gone >= mask_pointer.FADE_OUT then table.remove(marks, i) end
	end
	return marks
end

--- L'opacité d'une marque, 0 à 1 : elle vient et s'efface en douceur, même coupée en route.
function mask_pointer.opacity(mark, now)
	local shown = math.min(1, ((mark.gone or now) - mark.born) / mask_pointer.FADE_IN)
	if mark.gone then shown = shown * math.max(0, 1 - (now - mark.gone) / mask_pointer.FADE_OUT) end
	return shown
end

local function stamp(g, m, strength)
	local set, half = mask_pointer.prepare(g), mask_pointer.HALF
	for _, mark in ipairs(marks) do
		local image, shown = set[mark.step], mask_pointer.opacity(mark, m.time or 0)
		if image and shown > 0 then
			g.setColor(255, 255, 255, 255 * strength * shown)
			g.draw(image, mark.x - half, mark.y - half)
		end
	end
	g.setColor(255, 255, 255, 255)
end

--- La peinture, au sol. Met les marques à jour : à dessiner avant le voile.
function mask_pointer.paint(g, m)
	if not m or m.hidden then return end
	if #mask_pointer.update(m) > 0 then stamp(g, m, mask_pointer.PAINT) end
end

--- Le voile, par-dessus le noir.
function mask_pointer.veil(g, m)
	if not m or m.hidden or #marks == 0 then return end
	world_layer.overlay(g, function() stamp(g, m, mask_pointer.VEIL) end)
end

return mask_pointer
