-- DEAD SIGNAL — les grandes colonies des murs et les corps pris dedans (dessin seul, sans écran).
--
-- Pixel art original peint au chargement, avec la palette commune (scripts/fungus_kit.lua).
-- Le mur est en haut : les WALL premières lignes tombent sur la case du mur, le reste coule au
-- sol. scripts/fungus.lua pose les images et les tourne contre le mur.
local kit = require('scripts/fungus_kit')

local art = {}

art.WALL = 16
-- largeur, hauteur, dessins
art.FAMILIES = {
	colony = { 80, 64, 6 }, -- grande colonie : un pan de mur et le sol devant
	patch = { 48, 40, 4 },  -- colonie moyenne, pour les couloirs
	nook = { 64, 64, 3 },   -- angle : murs en haut et à gauche
	body = { 80, 64, 14 },  -- un mort pris dans la colonie
}
art.ORDER = { 'colony', 'patch', 'nook', 'body' }

-- Les corps : variété et posture, dans l'ordre des dessins de 'body'.
art.BODIES = { -- variété, posture, teinte de la colonie (celle qui tranche avec ses habits)
	{ 'normal', 'fused', 1 }, { 'soldier', 'cross', 2 }, { 'tank', 'fused', 1 },
	{ 'sprinter', 'lean', 3 }, { 'spitter', 'slumped', 2 }, { 'screamer', 'cross', 2 },
	{ 'normal', 'slumped', 1 }, { 'soldier', 'slumped', 1 }, { 'tank', 'slumped', 3 },
	{ 'screamer', 'swallowed', 1 }, { 'sprinter', 'side', 3 }, { 'normal', 'swallowed', 2 },
	{ 'soldier', 'lean', 2 }, { 'spitter', 'fused', 2 },
}

local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min
local cos, sin, pi = math.cos, math.sin, math.pi

local function dice(seed)
	local n = seed % 2147483646 + 1
	local function roll(low, high)
		n = (n * 48271) % 2147483647
		return low + n % (high - low + 1)
	end
	for _ = 1, 4 do roll(0, 1) end
	return roll
end

local function mix(a, b, t)
	return { floor(a[1] + (b[1] - a[1]) * t + 0.5), floor(a[2] + (b[2] - a[2]) * t + 0.5),
		floor(a[3] + (b[3] - a[3]) * t + 0.5) }
end

local BLACK = { 12, 8, 6 }

local function tones(tint)
	local c = {}
	-- un peu plus sourd que la palette commune : de grandes surfaces, pas des confettis
	for name, color in pairs(kit.PALETTES[tint]) do c[name] = mix(color, { 92, 80, 66 }, 0.18) end
	c.deep = mix(c.shadow, BLACK, 0.55)
	c.mid = mix(c.rim, c.cap, 0.5)
	c.light = mix(c.cap, c.pale, 0.5)
	c.glint = mix(c.pale, { 255, 246, 220 }, 0.45)
	return c
end

-- --- toile -------------------------------------------------------------------

local function canvas(w, h)
	local cv = { w = w, h = h, px = {} }
	--- Pose une couleur, mélangée à ce qui est dessous.
	function cv.set(x, y, color, alpha)
		x, y = floor(x + 0.5), floor(y + 0.5)
		if x < 0 or y < 0 or x >= w or y >= h then return end
		alpha = alpha or 255
		local i = y * w + x
		local under = cv.px[i]
		if under and alpha < 255 then
			local t = alpha / 255
			local c = mix(under, color, t)
			cv.px[i] = { c[1], c[2], c[3], min(255, floor(under[4] + (255 - under[4]) * t)) }
		else
			cv.px[i] = { color[1], color[2], color[3], alpha }
		end
	end
	return cv
end

--- Ellipse pleine ; pick(dx, dy, d) rend la couleur (d : 0 au centre, 1 au bord).
local function ellipse(cv, cx, cy, rx, ry, pick, alpha)
	for y = floor(cy - ry - 1), floor(cy + ry + 1) do
		for x = floor(cx - rx - 1), floor(cx + rx + 1) do
			local dx, dy = (x - cx) / rx, (y - cy) / ry
			local d = dx * dx + dy * dy
			if d <= 1 then
				local color = pick
				if type(pick) == 'function' then color = pick(dx, dy, sqrt(d), x, y) end
				if color then cv.set(x, y, color, alpha) end
			end
		end
	end
end

-- --- matière -----------------------------------------------------------------

--- Un polypore vu de dessus : un éventail tenu par le haut, des arcs concentriques autour
--- de l'attache, une lèvre claire et une ombre portée franche dessous.
local function shelf(cv, c, cx, cy, rx, ry, roll)
	ellipse(cv, cx + 1, cy + 3, rx + 0.5, ry + 0.5, c.deep, 205)
	local phase = roll(0, 60) / 10
	local hue = roll(0, 2)
	local band = hue == 0 and c.cap or (hue == 1 and c.mid or c.rim)
	ellipse(cv, cx, cy, rx, ry, function(dx, dy, d, x, y)
		local a = math.atan2(dy + 0.9, dx)
		local far = sqrt(dx * dx + (dy + 0.9) ^ 2) / 1.9 + sin(a * 9 + phase) * 0.025
		if d > 0.8 and dy > 0.15 then return dx < 0.35 and c.glint or c.pale end
		if d > 0.86 then return dx + dy < 0 and c.light or c.shadow end
		if far > 0.74 then return c.light end
		if far > 0.6 then return c.shadow end
		if far > 0.42 then return (x + floor(phase)) % 4 == 0 and c.light or band end
		if far > 0.3 then return c.rim end
		return c.shadow
	end)
end

--- Polypores empilés en étagères, de haut en bas.
local function stack(cv, c, x, y, count, size, roll)
	for i = 0, count - 1 do
		local r = size - (i % 2) - floor(i / 2)
		if r < 3 then r = 3 end
		shelf(cv, c, x + roll(-3, 3), y + i * floor(size * 0.62), r + 1, max(2, floor(r * 0.62)), roll)
	end
end

--- Filament épais qui rayonne et se ramifie : relief clair dessus, ombre dessous.
local function vein(cv, c, x, y, angle, length, width, roll, depth)
	for step = 1, length do
		angle = angle + (roll(0, 100) - 50) / 170
		x, y = x + cos(angle), y + sin(angle)
		local w = width * (1 - step / (length + 2))
		if w > 1.1 then
			cv.set(x + 1, y + 2, c.deep, 150)
			cv.set(x, y + 1, c.rim)
			cv.set(x + 1, y, c.thread)
			cv.set(x, y, c.light)
			if w > 2 then cv.set(x - 1, y, c.thread) cv.set(x, y - 1, c.thread) end
		else
			cv.set(x + 1, y + 1, c.deep, 120)
			cv.set(x, y, step % 3 == 0 and c.rim or c.thread)
		end
		if depth > 0 and step > 4 and roll(1, 9) == 1 then
			vein(cv, c, x, y, angle + (roll(0, 1) * 2 - 1) * (0.6 + roll(0, 40) / 100),
				floor((length - step) * 0.8) + 4, w * 0.75, roll, depth - 1)
		end
	end
end

--- Tapis en nid d'abeille sur des lobes { x, y, rx, ry } : alvéoles, bord déchiqueté clair.
local function carpet(cv, c, lobes, roll, alpha)
	local step = 6
	local seeds = {}
	local ox, oy = roll(0, 97), roll(0, 89)
	local function seed(i, j)
		local k = i * 131 + j
		if not seeds[k] then
			local r = dice(k * 7919 + ox * 101 + oy)
			seeds[k] = { i * step + r(1, 4), j * step + r(1, 4), r(0, 9) }
		end
		return seeds[k]
	end
	local function field(x, y)
		local d = 9
		for _, l in ipairs(lobes) do
			d = min(d, ((x - l[1]) / l[3]) ^ 2 + ((y - l[2]) / l[4]) ^ 2)
		end
		return d + 0.22 * sin((x + ox) * 0.55) * sin((y + oy) * 0.7) + 0.1 * sin((x + y) * 1.3)
	end
	for y = 0, cv.h - 1 do
		for x = 0, cv.w - 1 do
			local f = field(x, y)
			if f < 1 then
				local i, j = floor(x / step), floor(y / step)
				local best, second, cell = 99, 99, nil
				for a = i - 1, i + 1 do
					for b = j - 1, j + 1 do
						local s = seed(a, b)
						local d = sqrt((x - s[1]) ^ 2 + (y - s[2]) ^ 2)
						if d < best then best, second, cell = d, best, s
						elseif d < second then second = d end
					end
				end
				local color
				if second - best < 0.9 then color = c.deep
				elseif best < 1.2 and cell[3] < 5 then color = c.shadow -- alvéole
				elseif (x - cell[1]) + (y - cell[2]) < -1 then color = cell[3] < 3 and c.cap or c.light
				elseif (x - cell[1]) + (y - cell[2]) > 1.5 then color = c.rim
				else color = cell[3] < 3 and c.mid or c.cap end
				if f > 0.78 and (x + y) % 2 == 0 then color = c.light end
				if not field(x + 1, y + 2) or field(x + 1, y + 2) >= 1 then color = c.light end
				cv.set(x, y, color, alpha)
			elseif f < 1.25 and field(x - 1, y - 2) < 1 then
				cv.set(x, y, c.deep, 130) -- épaisseur : le tapis porte une ombre
			elseif f < 1.6 and roll(1, 7) == 1 then
				cv.set(x, y, c.thread, 170)
			end
		end
	end
end

--- Rosette en réseau : éventail de cordons clairs, à mailles inégales et au bord rongé.
local function rosette(cv, c, cx, cy, rx, ry, roll)
	local phase = roll(0, 60) / 10
	local function edge(dx, dy)
		local a = math.atan2(dy, dx)
		return 0.84 + 0.11 * sin(a * 3 + phase) + 0.07 * sin(a * 8 - phase * 2)
	end
	ellipse(cv, cx + 1, cy + 2, rx, ry, function(dx, dy, d) if d <= edge(dx, dy) then return c.deep end end, 150)
	ellipse(cv, cx, cy, rx, ry, function(dx, dy, d, x, y)
		local e = edge(dx, dy)
		if d > e then return nil end
		if d > e - 0.12 then return dy > 0 and c.pale or c.light end
		-- mailles : deux ondes brouillées, les creux en sombre
		local u = sin(x * 0.95 + sin(y * 0.55 + phase) * 2.1)
		local v = sin(y * 1.05 + sin(x * 0.5 - phase) * 2.3)
		if u * v > 0.22 then return u + v > 0 and c.deep or c.shadow end
		if u * v > 0.08 then return c.rim end
		if u * v < -0.4 then return c.pale end
		return d < 0.3 and c.light or c.cap
	end)
end

--- Sac rond à spores.
local function sac(cv, c, cx, cy, r)
	ellipse(cv, cx + 1, cy + 2, r + 0.5, r, c.deep, 170)
	ellipse(cv, cx, cy, r + 0.4, r + 0.4, function(dx, dy, d)
		if d > 0.82 then return dy > 0.3 and c.shadow or c.rim end
		if dx * dx + dy * dy < 0.12 then return c.deep end
		if d < 0.55 then return c.rim end
		return (dx + dy) < -0.5 and c.pale or ((dx + dy) > 0.6 and c.mid or c.light)
	end)
end

local function spores(cv, c, x, y, rx, ry, count, roll)
	for _ = 1, count do
		cv.set(x + roll(-rx, rx), y + roll(-ry, ry), roll(1, 3) == 1 and c.glint or c.pale, roll(120, 230))
	end
end

--- Voile d'humidité brune : la colonie ne commence pas net.
local function stain(cv, c, lobes, roll)
	for _, l in ipairs(lobes) do
		ellipse(cv, l[1], l[2], l[3], l[4], function(_, _, d, x, y)
			if d > 0.75 and (x + y) % 2 == 0 then return nil end
			return c.shadow
		end, 105)
	end
end

local function radiate(cv, c, x, y, count, length, width, roll, from, to)
	for i = 1, count do
		local a = from + (to - from) * (i - 1) / max(1, count - 1) + (roll(0, 40) - 20) / 100
		vein(cv, c, x, y, a, roll(floor(length * 0.7), length), width, roll, 2)
	end
end

-- --- colonies ----------------------------------------------------------------

local COLONIES = {
	-- 1 : grandes étagères au mur, tapis étalé
	function(cv, c, roll)
		stain(cv, c, { { 40, 18, 36, 17 } }, roll)
		radiate(cv, c, 36, 14, 9, 36, 3.4, roll, -0.5, 3.6)
		carpet(cv, c, { { 30, 22, 20, 12 }, { 48, 28, 17, 14 }, { 56, 42, 9, 9 } }, roll, 245)
		rosette(cv, c, 61, 12, 12, 9, roll)
		stack(cv, c, 28, 4, 5, 9, roll)
		stack(cv, c, 45, 8, 4, 7, roll)
		sac(cv, c, 55, 27, 4) sac(cv, c, 60, 33, 3) sac(cv, c, 17, 17, 3)
		spores(cv, c, 40, 28, 30, 22, 26, roll)
	end,
	-- 2 : éventail en réseau, coulée longue
	function(cv, c, roll)
		stain(cv, c, { { 36, 20, 32, 18 } }, roll)
		radiate(cv, c, 46, 12, 8, 40, 3.4, roll, 0.1, 3.9)
		carpet(cv, c, { { 40, 20, 18, 9 }, { 34, 34, 11, 13 }, { 28, 48, 10, 10 }, { 40, 52, 6, 7 } }, roll, 245)
		rosette(cv, c, 24, 14, 16, 12, roll)
		rosette(cv, c, 58, 22, 9, 8, roll)
		stack(cv, c, 45, 4, 4, 8, roll)
		sac(cv, c, 33, 36, 3) sac(cv, c, 39, 41, 4) sac(cv, c, 68, 12, 3)
		spores(cv, c, 36, 34, 26, 22, 22, roll)
	end,
	-- 3 : grappe de sacs ronds
	function(cv, c, roll)
		stain(cv, c, { { 40, 20, 34, 18 } }, roll)
		radiate(cv, c, 40, 16, 10, 34, 3, roll, -0.6, 3.7)
		carpet(cv, c, { { 40, 24, 26, 12 }, { 24, 34, 10, 10 }, { 58, 30, 12, 10 } }, roll, 240)
		stack(cv, c, 60, 6, 4, 8, roll)
		stack(cv, c, 18, 8, 3, 7, roll)
		for _, s in ipairs({ { 36, 14, 7 }, { 47, 19, 5 }, { 30, 25, 5 }, { 41, 29, 4 }, { 52, 33, 3 },
			{ 24, 16, 3 }, { 34, 37, 3 }, { 50, 8, 4 } }) do
			sac(cv, c, s[1] + roll(-2, 2), s[2] + roll(-1, 1), s[3])
		end
		spores(cv, c, 40, 30, 30, 22, 34, roll)
	end,
	-- 4 : mur d'étagères sur toute la largeur
	function(cv, c, roll)
		stain(cv, c, { { 24, 16, 24, 16 }, { 56, 16, 24, 18 } }, roll)
		radiate(cv, c, 14, 16, 5, 28, 3, roll, 0.4, 3.4)
		radiate(cv, c, 66, 16, 5, 28, 3, roll, -0.3, 2.7)
		carpet(cv, c, { { 22, 22, 17, 10 }, { 44, 20, 20, 9 }, { 62, 25, 13, 12 } }, roll, 245)
		stack(cv, c, 14, 7, 4, 8, roll)
		stack(cv, c, 31, 3, 4, 10, roll)
		stack(cv, c, 52, 5, 5, 9, roll)
		stack(cv, c, 66, 9, 3, 6, roll)
		sac(cv, c, 42, 28, 3) sac(cv, c, 22, 33, 3)
		spores(cv, c, 40, 28, 34, 18, 18, roll)
	end,
	-- 5 : filaments surtout, le mur est pris dans le réseau
	function(cv, c, roll)
		stain(cv, c, { { 40, 16, 28, 16 }, { 52, 34, 14, 14 } }, roll)
		radiate(cv, c, 38, 14, 13, 44, 4, roll, -0.9, 4.0)
		carpet(cv, c, { { 36, 18, 14, 11 }, { 52, 36, 11, 11 } }, roll, 235)
		rosette(cv, c, 36, 12, 11, 10, roll)
		stack(cv, c, 50, 8, 3, 7, roll)
		sac(cv, c, 58, 40, 3) sac(cv, c, 27, 24, 4)
		spores(cv, c, 40, 26, 36, 24, 30, roll)
	end,
	-- 6 : tapis épais qui coule au sol
	function(cv, c, roll)
		stain(cv, c, { { 38, 30, 34, 24 } }, roll)
		radiate(cv, c, 40, 12, 8, 34, 3, roll, 0.2, 2.9)
		carpet(cv, c, { { 36, 18, 28, 11 }, { 44, 32, 24, 14 }, { 56, 46, 14, 11 }, { 24, 44, 10, 9 },
			{ 68, 36, 8, 8 } }, roll, 250)
		stack(cv, c, 26, 3, 3, 8, roll)
		stack(cv, c, 52, 4, 3, 7, roll)
		sac(cv, c, 48, 30, 4) sac(cv, c, 55, 36, 3) sac(cv, c, 30, 40, 3)
		rosette(cv, c, 62, 48, 9, 6, roll)
		spores(cv, c, 42, 40, 30, 22, 24, roll)
	end,
}

local PATCHES = {
	function(cv, c, roll)
		stain(cv, c, { { 24, 15, 20, 12 } }, roll)
		radiate(cv, c, 22, 13, 7, 22, 3, roll, -0.4, 3.5)
		carpet(cv, c, { { 23, 20, 13, 8 }, { 31, 28, 7, 7 } }, roll, 240)
		stack(cv, c, 19, 6, 4, 7, roll)
		sac(cv, c, 33, 18, 3)
	end,
	function(cv, c, roll)
		stain(cv, c, { { 24, 16, 18, 13 } }, roll)
		radiate(cv, c, 26, 12, 6, 22, 3, roll, 0, 3.3)
		carpet(cv, c, { { 24, 21, 14, 9 } }, roll, 240)
		rosette(cv, c, 18, 14, 10, 8, roll)
		stack(cv, c, 32, 5, 3, 6, roll)
	end,
	function(cv, c, roll)
		stain(cv, c, { { 24, 16, 19, 11 } }, roll)
		radiate(cv, c, 24, 16, 7, 20, 3, roll, -0.6, 3.7)
		carpet(cv, c, { { 22, 19, 14, 7 }, { 14, 27, 6, 7 } }, roll, 240)
		sac(cv, c, 23, 12, 5) sac(cv, c, 31, 18, 4) sac(cv, c, 17, 20, 3) sac(cv, c, 27, 26, 2)
		stack(cv, c, 34, 6, 2, 5, roll)
		spores(cv, c, 24, 24, 16, 12, 10, roll)
	end,
	function(cv, c, roll)
		stain(cv, c, { { 24, 17, 18, 14 } }, roll)
		carpet(cv, c, { { 24, 19, 16, 8 }, { 26, 29, 9, 8 } }, roll, 245)
		radiate(cv, c, 24, 10, 6, 18, 2.6, roll, -0.2, 3.4)
		stack(cv, c, 16, 5, 2, 7, roll)
		stack(cv, c, 31, 4, 3, 8, roll)
	end,
}

local function nook(cv, c, roll, design)
	stain(cv, c, { { 20, 20, 30, 30 } }, roll)
	radiate(cv, c, 16, 16, 9, 34, 3.6, roll, 0, pi / 2)
	carpet(cv, c, { { 20, 20, 17, 17 }, { 34, 19, 14, 8 }, { 19, 36, 8, 14 },
		{ 24 + design * 4, 34, 10, 9 } }, roll, 245)
	if design == 2 then rosette(cv, c, 40, 16, 13, 10, roll) else stack(cv, c, 36, 10, 3, 8, roll) end
	stack(cv, c, 15, 10, design == 3 and 3 or 5, 11, roll)
	if design == 3 then rosette(cv, c, 17, 42, 9, 11, roll) else stack(cv, c, 15, 37, 3, 7, roll) end
	sac(cv, c, 31, 29, 4) sac(cv, c, 27, 37, 3) sac(cv, c, 40, 26, 3)
	spores(cv, c, 28, 30, 24, 24, 24, roll)
end

-- --- corps -------------------------------------------------------------------

-- Ce qui fait reconnaître chaque variété : haut, bas, chair, carrure. Des couleurs de mort :
-- la colonie les gagne encore à la peinture.
local CLASSES = {
	normal = { top = { 72, 108, 132 }, legs = { 62, 68, 96 }, skin = { 158, 152, 122 },
		shoes = { 52, 40, 32 }, bulk = 1 },
	soldier = { top = { 96, 106, 58 }, legs = { 86, 84, 54 }, skin = { 156, 142, 112 },
		shoes = { 34, 32, 26 }, bulk = 1.06 },
	tank = { top = { 114, 104, 112 }, legs = { 78, 66, 66 }, skin = { 164, 128, 114 },
		shoes = { 42, 34, 32 }, bulk = 1.42 },
	sprinter = { top = { 162, 46, 44 }, legs = { 112, 36, 40 }, skin = { 160, 148, 120 },
		shoes = { 188, 184, 170 }, bulk = 0.84 },
	spitter = { top = { 92, 108, 62 }, legs = { 68, 72, 52 }, skin = { 134, 154, 86 },
		shoes = { 48, 42, 30 }, bulk = 1.04 },
	screamer = { top = { 142, 132, 148 }, legs = { 106, 94, 112 }, skin = { 198, 188, 180 },
		shoes = { 66, 52, 60 }, bulk = 0.9 },
}

-- Postures tordues, tassées contre le mur (le haut de l'image) : tête, épaules et bassin
-- { x, y } ; bras { côté, coude, main } et jambes { côté, genou, pied }. Une jambe sans pied
-- est avalée.
local POSES = {
	fused = { head = { 45, 9 }, sl = { 32, 18 }, sr = { 48, 15 }, hips = { 39, 29 },
		arms = { { -1, 27, 26, 30, 35 }, { 1, 56, 12, 58, 4 } },
		legs = { { -1, 35, 36, 37, 44 }, { 1, 47, 33 } } },
	cross = { head = { 34, 11 }, sl = { 32, 15 }, sr = { 48, 18 }, hips = { 43, 29 },
		arms = { { -1, 22, 13, 13, 8 }, { 1, 57, 22, 58, 33 } },
		legs = { { -1, 40, 37, 35, 43 }, { 1, 48, 35 } } },
	slumped = { head = { 33, 13 }, sl = { 32, 20 }, sr = { 48, 18 }, hips = { 42, 31 },
		arms = { { -1, 26, 29, 29, 39 }, { 1, 56, 23, 63, 28 } },
		legs = { { -1, 31, 40, 24, 51 }, { 1, 53, 39, 48, 49 } } },
	lean = { head = { 45, 32 }, sl = { 31, 22 }, sr = { 49, 19 }, hips = { 40, 9 },
		arms = { { -1, 27, 31, 30, 42 }, { 1, 56, 24, 54, 33 } },
		legs = {} },
	side = { head = { 17, 19 }, sl = { 27, 28 }, sr = { 28, 14 }, hips = { 44, 20 },
		arms = { { -1, 31, 36, 39, 40 }, { 1, 36, 9, 47, 7 } },
		legs = { { -1, 55, 26, 65, 31 }, { 1, 55, 14 } } },
	swallowed = { head = { 32, 20 }, sl = { 34, 17 }, sr = { 47, 13 }, hips = { 45, 10 },
		arms = { { 1, 53, 27, 55, 40 } }, legs = {} },
}

local function noise(x, y, seed)
	local function at(i, j)
		local n = sin(i * 127.1 + j * 311.7 + seed * 17.3) * 43758.5453
		return n - floor(n)
	end
	local cx, cy = floor(x), floor(y)
	local fx, fy = x - cx, y - cy
	local top = at(cx, cy) + (at(cx + 1, cy) - at(cx, cy)) * fx
	local bottom = at(cx, cy + 1) + (at(cx + 1, cy + 1) - at(cx, cy + 1)) * fx
	return top + (bottom - top) * fy
end

--- Peint un corps sur sa propre toile, pièce par pièce, avec du volume (lumière en haut à
--- gauche) ; la colonie le tache, puis on le pose : ombre portée, bords qui se perdent.
local GROW = 1.16

--- La posture agrandie autour du haut du corps : elle reste collée au mur.
local function grown(pose)
	local p = POSES[pose]
	local function z(q)
		local out = { q[1] }
		for i = (#q % 2 == 1) and 2 or 1, #q, 2 do
			out[i] = 40 + (q[i] - 40) * GROW
			out[i + 1] = 10 + (q[i + 1] - 10) * 1.1
		end
		return out
	end
	local g = { head = z(p.head), sl = z(p.sl), sr = z(p.sr), hips = z(p.hips), arms = {}, legs = {} }
	for i, arm in ipairs(p.arms) do g.arms[i] = z(arm) end
	for i, leg in ipairs(p.legs) do g.legs[i] = z(leg) end
	return g
end

local function corpse(cv, c, class, pose, roll, design)
	local k, p = CLASSES[class], grown(pose)
	local w, h = cv.w, cv.h
	local body, part = {}, {}
	local bulk = k.bulk * GROW
	local id = 0

	local function set(x, y, color)
		x, y = floor(x + 0.5), floor(y + 0.5)
		if x < 0 or y < 0 or x >= w or y >= h then return end
		body[y * w + x], part[y * w + x] = color, id
	end
	local function has(x, y) return body[floor(y + 0.5) * w + floor(x + 0.5)] ~= nil end

	--- Volume entre deux points, de rayon r0 à r1 : 4 tons et les plis du tissu.
	local function limb(x0, y0, x1, y1, r0, r1, color, folds)
		id = id + 1
		local tones4 = { mix(color, BLACK, 0.5), mix(color, BLACK, 0.24), color,
			mix(color, { 236, 222, 186 }, 0.24) }
		local dx, dy = x1 - x0, y1 - y0
		local len2 = max(0.001, dx * dx + dy * dy)
		local R = max(r0, r1)
		for y = floor(min(y0, y1) - R), floor(max(y0, y1) + R) + 1 do
			for x = floor(min(x0, x1) - R), floor(max(x0, x1) + R) + 1 do
				local t = max(0, min(1, ((x - x0) * dx + (y - y0) * dy) / len2))
				local r = r0 + (r1 - r0) * t
				local ex, ey = x - x0 - dx * t, y - y0 - dy * t
				local d = sqrt(ex * ex + ey * ey) / r
				if d <= 1 then
					local nx, ny = ex / r, ey / r
					local light = -nx * 0.6 - ny * 0.7 + sqrt(max(0, 1 - d * d)) * 0.45
					light = light + (noise(x / 2.3, y / 2.3, design) - 0.5) * 0.45
					local n = light > 0.72 and 4 or light > 0.18 and 3 or light > -0.25 and 2 or 1
					if folds and n > 1 and sin((t * sqrt(len2)) * 1.25 + nx * 2.2 + id) > 0.82 then n = n - 1 end
					if d > 0.78 and nx + ny > 0.3 then n = 1 end
					set(x, y, tones4[n])
				end
			end
		end
	end
	local function line(x0, y0, x1, y1, color, only)
		local n = floor(max(abs(x1 - x0), abs(y1 - y0))) + 1
		for i = 0, n do
			local x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n
			if not only or has(x, y) then set(x, y, color) end
		end
	end

	local hx, hy = p.head[1], p.head[2]
	local lx, ly, rx, ry = p.sl[1], p.sl[2], p.sr[1], p.sr[2]
	local sx, sy = (lx + rx) / 2, (ly + ry) / 2
	local px, py = p.hips[1], p.hips[2]
	local thick = GROW * (class == 'tank' and 1.45 or (class == 'sprinter' and 0.85 or 1))

	-- jambes, puis bassin
	for _, leg in ipairs(p.legs) do
		local ax, ay = px + leg[1] * 3 * bulk, py + 1
		limb(ax, ay, leg[2], leg[3], 3.2 * thick, 2.4 * thick, k.legs, true)
		if leg[4] then
			limb(leg[2], leg[3], leg[4], leg[5], 2.4 * thick, 1.8 * thick, k.legs, true)
			limb(leg[4], leg[5], leg[4] + leg[1] * 1.6, leg[5] + 2.2, 2.1, 1.6, k.shoes)
		end
	end
	limb(px - 2.5 * bulk, py, px + 2.5 * bulk, py, 3.6 * bulk, 3.6 * bulk, k.legs, true)
	-- tronc : la taille, la cage, la ligne des épaules de travers
	limb(sx, sy + 1, px, py - 1, 6.4 * bulk, 4.2 * bulk, k.top, true)
	limb(lx, ly, rx, ry, 4.2 * bulk, 4.2 * bulk, k.top, true)
	for _, arm in ipairs(p.arms) do
		local ax, ay = arm[1] < 0 and lx or rx, arm[1] < 0 and ly or ry
		local ex, ey, mx, my = arm[2], arm[3], arm[4], arm[5]
		limb(ax, ay, ex, ey, 2.9 * thick, 2.1 * thick, k.top, true)
		limb(ex, ey, mx, my, 2.0 * thick, 1.25 * thick, class == 'soldier' and k.top or k.skin,
			class == 'soldier')
		-- la main : paume, pouce et doigts recroquevillés, inégaux
		local dx, dy = mx - ex, my - ey
		local n = sqrt(dx * dx + dy * dy)
		dx, dy = dx / n, dy / n
		limb(mx, my, mx + dx * 1.8, my + dy * 1.8, 1.7 * thick, 1.4 * thick, k.skin)
		id = id + 1
		local bend = roll(0, 1) * 2 - 1
		for f, reach in ipairs({ 3, 5, 4 }) do
			local o = (f - 2) * 1.25
			local bx, by = mx + dx * 2.2 - dy * o, my + dy * 2.2 + dx * o
			for i = 0, reach - 1 do
				local curl = i > 1 and (i - 1) * 0.55 * bend or 0
				set(bx + dx * i - dy * curl, by + dy * i + dx * curl,
					i == reach - 1 and mix(k.skin, BLACK, 0.45) or k.skin)
			end
		end
		set(mx + dx + dy * 2.4, my + dy - dx * 2.4, mix(k.skin, BLACK, 0.3))
	end

	-- marques de variété sur le tronc
	local mx, my = (sx + px) / 2, (sy + py) / 2
	if class == 'soldier' then
		limb(sx, sy + 1, mx, my + 2, 4.8, 4, { 62, 70, 40 }, true)
		line(lx + 3, ly - 2, px - 2, py, { 36, 38, 22 }, true)
		line(rx - 3, ry - 2, px + 3, py, { 36, 38, 22 }, true)
		limb(mx - 3, my + 2, mx - 2.5, my + 3, 1.8, 1.8, { 128, 118, 72 })
		limb(mx + 2.5, my + 1, mx + 3, my + 2, 1.8, 1.8, { 128, 118, 72 })
	elseif class == 'sprinter' then
		for _, o in ipairs({ -3, 2 }) do line(sx + o, sy - 1, px + o * 0.8, py + 1, { 214, 208, 196 }, true) end
		for _, arm in ipairs(p.arms) do
			local ax, ay = arm[1] < 0 and lx or rx, arm[1] < 0 and ly or ry
			line(ax, ay, arm[2], arm[3], { 214, 208, 196 }, true)
		end
	elseif class == 'tank' then
		line(lx + 2, ly - 3, px - 3, py, { 56, 40, 34 }, true)
		line(rx - 2, ry - 3, px + 3, py, { 56, 40, 34 }, true)
		limb(lx - 3, ly - 2, lx + 1, ly - 3, 2.8, 2.2, { 196, 178, 142 })
		limb(lx - 5, ly + 2, lx - 4, ly + 3, 1.8, 1.4, { 196, 178, 142 })
	elseif class == 'normal' then
		-- chemise ouverte sur les côtes
		limb(mx + 2, my - 1, mx + 3, my + 3, 2.6, 2, { 104, 44, 36 })
		for i = 0, 2 do line(mx + 1, my - 2 + i * 2, mx + 4, my - 1 + i * 2, { 206, 190, 152 }, true) end
		line(sx - 1, sy - 2, mx - 2, py, mix(k.top, BLACK, 0.45), true)
	elseif class == 'screamer' then
		line(sx - 3, sy + 1, mx - 5, py + 3, { 82, 66, 92 }, true)
		line(sx + 2, sy, mx + 1, py + 2, { 82, 66, 92 }, true)
	end

	-- le cou, puis la tête basculée vers une épaule
	local tilt = max(-0.6, min(0.6, (hx - sx) / 11))
	if pose == 'side' then tilt = -1.25 elseif pose == 'lean' then tilt = -tilt * 0.6 end
	local ux, uy = sin(tilt), -cos(tilt) -- vers le sommet du crâne
	local function at(u, v) return hx - uy * u + ux * v, hy + ux * u + uy * v end
	limb((hx + sx) / 2, (hy + sy) / 2 + 1, hx, hy, 2.6 * thick, 2.6 * thick, mix(k.skin, BLACK, 0.22))
	local r = class == 'tank' and 6 or 5.4
	local skin = class == 'screamer' and { 222, 214, 204 } or k.skin
	local x0, y0 = at(0, 1.2)
	local x1, y1 = at(0, -1.6)
	if class == 'screamer' then
		for _, u in ipairs({ -4, -2.5, 3.5 }) do
			local ax, ay = at(u * 0.8, 2)
			local bx, by = at(u * 1.5, -7 - roll(0, 3))
			limb(ax, ay, bx, by, 1.6, 0.8, { 40, 30, 40 })
		end
	end
	limb(x0, y0, x1, y1, r, r * 0.8, skin)
	id = id + 1
	local function dot(u, v, color)
		local x, y = at(u, v)
		set(x, y, color)
	end
	local socket = { 30, 18, 14 }
	local shade = mix(skin, BLACK, 0.3)
	-- arcade, orbites creuses, nez, mâchoire pendante de travers
	for u = -3, 3 do if u ~= 0 then dot(u, 1.4, shade) end end
	dot(-2, 0.3, socket) dot(-1, 0.3, socket) dot(-2, -0.7, socket)
	dot(2, 0.2, socket) dot(2, -0.6, shade)
	dot(0, -0.6, mix(skin, { 236, 222, 186 }, 0.35)) dot(0.4, -1.5, shade)
	if class == 'screamer' then
		local ax, ay = at(0.3, -2.4)
		local bx, by = at(0.8, -4.2)
		limb(ax, ay, bx, by, 1.8, 1.4, { 34, 6, 6 })
		id = id + 1
		dot(-0.6, -1.8, { 206, 196, 170 }) dot(0.9, -1.8, { 206, 196, 170 })
	else
		for u = -1, 2 do dot(u, -2.6, { 58, 20, 16 }) end
		dot(0, -3.4, { 58, 20, 16 }) dot(1, -3.4, { 188, 174, 138 })
		dot(-1, -2.2, { 188, 174, 138 })
	end
	if class == 'soldier' then
		local ax, ay = at(-1, 3)
		local bx, by = at(1, 3.4)
		limb(ax, ay, bx, by, r + 0.7, r + 0.5, { 100, 108, 58 })
		for u = -5, 5 do dot(u, 1.2 + abs(u) * 0.1, { 46, 52, 28 }) end
		dot(-3, 5, { 162, 166, 104 }) dot(-2, 5.6, { 162, 166, 104 }) dot(-1, 5.8, { 162, 166, 104 })
		dot(3.6, -0.5, { 40, 38, 22 }) dot(3.2, -1.8, { 40, 38, 22 })
	elseif class == 'sprinter' then
		for a = -130, 130, 12 do
			local s, co = sin(a * pi / 180), cos(a * pi / 180)
			local ax, ay = at(s * (r + 0.6), co * (r + 0.4))
			limb(ax, ay, ax, ay, 1.6, 1.6, k.top)
		end
	elseif class == 'normal' then
		for _, s in ipairs({ { -3, 2.8, 2 }, { -0.5, 3.8, 2.2 }, { 2, 3.4, 1.6 }, { -4, 0.6, 1.2 } }) do
			local ax, ay = at(s[1], s[2])
			limb(ax, ay, ax, ay, s[3], s[3], { 70, 46, 28 })
		end
	elseif class == 'tank' then
		dot(1, 4, socket) dot(1.4, 3, socket) dot(2, 2.2, socket)
		dot(-2, 3.6, { 204, 184, 152 }) dot(-1, 3.8, { 204, 184, 152 })
	elseif class == 'spitter' then
		local acid = { 166, 206, 50 }
		limb((hx + sx) / 2 + 2, (hy + sy) / 2 + 2, (hx + sx) / 2 + 2, (hy + sy) / 2 + 3, 3.6, 3.6, acid)
		limb(mx + 3, my + 2, mx + 4, my + 3, 4.4, 4, acid)
		limb(lx - 1, ly + 1, lx - 1, ly + 1, 2.6, 2.6, acid)
		for _, s in ipairs({ { (hx + sx) / 2 + 1, (hy + sy) / 2 }, { mx + 2, my }, { lx - 2, ly } }) do
			set(s[1], s[2], { 232, 250, 164 }) set(s[1] + 1, s[2], { 232, 250, 164 })
		end
		dot(0, -3.6, acid) dot(1, -4.6, acid)
	end

	-- la colonie le gagne : plaques qui tachent chair et habits, croûtes en grain
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = y * w + x
			local q = body[i]
			if q then
				local n = noise(x / 5, y / 5, design * 3 + 1)
				-- plus on s'éloigne de la tête, plus il est pris
				local far = min(1, sqrt((x - hx) ^ 2 + (y - hy) ^ 2) / 30)
				q = mix(q, c.rim, 0.02 + 0.08 * far)
				if n > 0.82 - 0.14 * far and (abs(x - hx) > 5 or abs(y - hy) > 5) then
					local grain = noise(x / 1.4, y / 1.4, design + 9)
					local crust = grain > 0.62 and c.light or grain > 0.36 and c.mid or c.shadow
					q = mix(q, crust, n > 0.85 - 0.14 * far and 0.85 or 0.45)
				end
				body[i] = q
			end
		end
	end

	-- un creux sombre autour de lui (la colonie s'est écartée puis refermée), l'ombre portée,
	-- puis le corps, dont le bord se perd par endroits dans la matière
	local hollow = {}
	for i in pairs(body) do
		local x, y = i % w, floor(i / w)
		for dy = -2, 3 do
			for dx = -2, 3 do
				local j = (y + dy) * w + x + dx
				if not body[j] and dx * dx + dy * dy <= 10 then
					local a = (dx * dx + dy * dy <= 2) and 215 or 140
					if a > (hollow[j] or 0) then hollow[j] = a end
				end
			end
		end
	end
	for j, a in pairs(hollow) do
		local x, y = j % w, floor(j / w)
		if noise(x / 3, y / 3, design + 57) > 0.3 then cv.set(x, y, c.deep, a) end
	end
	local function free(x, y) return x < 0 or y < 0 or x >= w or y >= h or not body[y * w + x] end
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = y * w + x
			local q = body[i]
			if q then
				local edge = free(x - 1, y) or free(x + 1, y) or free(x, y - 1) or free(x, y + 1)
				local n = noise(x / 2.6, y / 2.6, design + 31)
				if edge and n > 0.66 and (abs(x - hx) > 6 or abs(y - hy) > 6) then
					cv.set(x, y, n > 0.76 and c.thread or c.rim) -- le mycélium a passé le bord
				else
					-- séparation des pièces qui se chevauchent
					if (part[i + 1] and part[i + 1] > part[i] + 0) or (part[i + w] and part[i + w] > part[i]) then
						q = mix(q, BLACK, 0.34)
					elseif free(x, y - 1) and free(x - 1, y - 1) then
						q = mix(q, { 244, 228, 190 }, 0.22) -- la lumière accroche son bord haut
					end
					cv.set(x, y, q)
				end
			end
		end
	end
end

--- Godets ourlés : la colonie qui perce la peau et l'étoffe.
local function cups(cv, c, x, y, count, spread, roll)
	for _ = 1, count do
		local cx, cy = x + roll(-spread, spread), y + roll(-spread, spread)
		local r = roll(1, 2)
		cv.set(cx + 1, cy + r + 1, c.deep, 200) cv.set(cx + 2, cy + r, c.deep, 200)
		ellipse(cv, cx, cy, r + 0.4, r + 0.4, function(dx, dy, d)
			if d < 0.45 then return c.deep end
			return dx + dy < 0 and c.pale or c.cap
		end)
	end
end

--- Cordon de mycélium tendu par-dessus le corps.
local function strap(cv, c, x0, y0, x1, y1, roll)
	local n = floor(max(abs(x1 - x0), abs(y1 - y0))) + 1
	local bend = roll(-4, 4)
	for i = 0, n do
		local t = i / n
		local x, y = x0 + (x1 - x0) * t + sin(t * 9) * 0.8, y0 + (y1 - y0) * t + sin(t * pi) * bend
		cv.set(x + 1, y + 1, c.deep, 190)
		cv.set(x, y, (i % 5 == 0) and c.light or c.thread)
		if t < 0.25 or t > 0.75 then cv.set(x, y - 1, c.rim) end
	end
end

local function body(cv, c, roll, design)
	local class, pose = art.BODIES[design][1], art.BODIES[design][2]
	local p = grown(pose)
	local hx, hy = p.head[1], p.head[2]
	local lx, ly, rx, ry = p.sl[1], p.sl[2], p.sr[1], p.sr[2]
	local sx, sy = (lx + rx) / 2, (ly + ry) / 2
	local px, py = p.hips[1], p.hips[2]
	local mirror = design % 2 == 0
	-- derrière : halo sombre, réseau rayonnant, tapis
	stain(cv, c, { { 40, 20, 36, 19 } }, roll)
	radiate(cv, c, sx, sy - 2, 11, 40, 4, roll, -1.3, 4.45)
	if pose == 'slumped' then
		carpet(cv, c, { { 40, 24, 24, 13 }, { 42, 42, 27, 16 }, { 62, 50, 11, 9 }, { 18, 34, 10, 9 } }, roll, 240)
	elseif pose == 'side' then
		carpet(cv, c, { { 40, 20, 34, 11 }, { 30, 34, 16, 9 }, { 60, 30, 14, 9 } }, roll, 240)
	else
		carpet(cv, c, { { 40, 16, 22, 14 }, { 37, 34, 15, 11 }, { 54, 25, 12, 9 }, { 26, 22, 10, 10 } },
			roll, 235)
	end
	if design % 3 == 0 then rosette(cv, c, 66, 14, 11, 10, roll)
	elseif design % 3 == 1 then rosette(cv, c, 13, 16, 11, 10, roll)
	else stack(cv, c, 66, 6, 4, 8, roll) end
	stack(cv, c, mirror and 17 or 63, 24, 3, 7, roll)
	-- le fond s'assombrit derrière lui : il se détache du tapis sans contour dessiné
	ellipse(cv, (sx + px) / 2, (sy + py) / 2, pose == 'side' and 28 or 22, pose == 'side' and 16 or 22,
		function(_, _, d, x, y) if d < 0.8 or (x + y) % 2 == 0 then return c.deep end end, 185)

	if pose ~= 'swallowed' then corpse(cv, c, class, pose, roll, design) end

	-- devant : ce qui pousse DE lui
	local function cap(x, y, r, v) shelf(cv, c, x, y, r, v, roll) end
	local side = mirror and -1 or 1 -- le côté le plus pris
	local bx, by = side < 0 and lx or rx, side < 0 and ly or ry -- l'épaule mangée
	-- l'épaule et le flanc : des chapeaux étagés qui débordent sur le torse
	cap(bx + side * 5, by, 5, 3) cap(bx + side * 4, by + 5, 4, 2.6)
	cups(cv, c, (sx + px) / 2 - side * 3, (sy + py) / 2 + 1, 2, 2, roll)
	-- quelque chose pousse du crâne, à côté du visage
	cap(hx + side * 9, hy - 3, 4, 2.4)
	-- une jambe avalée, l'autre entamée
	for n, leg in ipairs(p.legs) do
		if not leg[4] then
			local kx, ky = leg[2], leg[3]
			carpet(cv, c, { { kx + 1, ky + 3, 6, 5 } }, roll, 255)
			cap(kx, ky + 1, 5, 3)
		elseif n == 1 then
			cups(cv, c, leg[2], leg[3], 2, 1, roll)
		end
	end
	if pose == 'lean' then
		-- les jambes sont restées dans le mur
		carpet(cv, c, { { px, py - 4, 11, 6 } }, roll, 255)
		cap(px - 8, py - 1, 7, 4) cap(px + 8, py - 3, 8, 4) cap(px, py - 6, 9, 4)
	elseif pose == 'swallowed' then
		carpet(cv, c, { { 49, 14, 15, 9 }, { 25, 11, 11, 8 } }, roll, 255)
		stack(cv, c, 57, 6, 3, 8, roll)
		stack(cv, c, 18, 8, 3, 8, roll)
		cap(48, 19, 7, 4) cap(39, 7, 8, 4) cap(23, 28, 6, 3.5) cap(38, 34, 7, 4)
		-- la tête et le bras qui restent
		corpse(cv, c, class, pose, roll, design)
		cap(45, 16, 6, 3.5) cap(36, 29, 6, 3)
		sac(cv, c, 46, 9, 4) sac(cv, c, 22, 17, 4)
	end
	-- cordons passés par-dessus : il est pris dedans
	if pose == 'side' then
		strap(cv, c, 36, 5, 39, 37, roll)
	elseif pose ~= 'swallowed' then
		strap(cv, c, sx - 19, sy - 3, sx + 14, sy + 8, roll)
		strap(cv, c, px - 16, py + 9, px + 10, py + 4, roll)
	end
	-- et des filaments courts qui mordent sur ses bords
	for _ = 1, 4 do
		local a = roll(0, 62) / 10
		local cx, cy = sx + roll(-4, 4), (sy + py) / 2 + roll(-4, 4)
		vein(cv, c, cx + cos(a) * 21, cy + sin(a) * 21, a + pi, roll(5, 8), 1.4, roll, 0)
	end
	sac(cv, c, sx - side * 19, sy + 9, 3)
	sac(cv, c, sx + side * 17, sy + 14, 3)
	spores(cv, c, 40, 32, 32, 26, 20, roll)
end

-- --- entrée ------------------------------------------------------------------

--- Peint une image : put(x, y, couleur, alpha). Fonction pure, stable.
-- @param family 'colony' | 'patch' | 'nook' | 'body' ; design 1..art.FAMILIES[family][3]
-- @param tint 1..3
function art.paint(family, design, tint, put)
	local size = art.FAMILIES[family]
	local cv, c = canvas(size[1], size[2]), tones(tint)
	local roll = dice(design * 6151 + family:byte(1) * 9973 + #family)
	if family == 'colony' then COLONIES[design](cv, c, roll)
	elseif family == 'patch' then PATCHES[design](cv, c, roll)
	elseif family == 'nook' then nook(cv, c, roll, design)
	else body(cv, c, roll, design) end
	-- rien de droit sur les bords : l'image ne doit pas se lire comme un rectangle
	local w, h = cv.w, cv.h
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local q = cv.px[y * w + x]
			if q then
				local edge = min(x, w - 1 - x, h - 1 - y)
				if family == 'nook' then edge = min(w - 1 - x, h - 1 - y) end
				if edge >= 4 or edge > 0 and (x * 7 + y * 11) % 4 < edge then
					put(x, y, q, q[4])
				end
			end
		end
	end
end

return art
