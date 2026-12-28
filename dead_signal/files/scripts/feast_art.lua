-- DEAD SIGNAL — le dessin du repas, sous les mangeurs : la mare de sang irrégulière qui grossit
-- SOUS le corps ; PAR-DESSUS lui, le torse ouvert qui tressaute, les lambeaux, les morceaux.
--
-- Images originales, peintes pixel par pixel ici (rien du jeu). feast_art ne connaît que
-- deux gestes, g.image et g.rect : le jeu et tools/apercu_festin.py dessinent la même chose.
local pixels = require('scripts/pixels')

local feast_art = {}

local floor, sin, cos, sqrt, atan2, pi = math.floor, math.sin, math.cos, math.sqrt, math.atan2, math.pi

-- mains { gauche u, v ; droite u, v } de chaque image pose_feast (FEAST_BEATS du peintre)
local HANDS = {
	{ 4.5, -11, 4.5, -11 }, { 10, -2, 3.5, -12 }, { 3.5, -12, 10, -2 }, { 5, -10, 5, -10 }, { 6, -8, 6, -8 },
}
local DARK, MID, FRESH, WET = { 62, 6, 10 }, { 108, 12, 14 }, { 158, 24, 22 }, { 214, 74, 62 }
local MEAT, PINK, BONE = { 132, 26, 30 }, { 204, 104, 104 }, { 226, 212, 178 }

local function hash(x, y, seed)
	local h = (x * 7919 + y * 104729 + seed * 12979) % 65521
	return ((h * h + h * 31 + 17) % 65521) / 65521
end

local function canvas(size, paint)
	local cells = {}
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local c, a = paint(x - size / 2 + 0.5, y - size / 2 + 0.5, x, y)
			cells[#cells + 1] = c and pixels.pack(c[1], c[2], c[3], a or 255) or pixels.pack(0, 0, 0, 0)
		end
	end
	return { w = size, h = size, bytes = pixels.join(cells, #cells) }
end

local function segment(px, py, x0, y0, x1, y1)
	local dx, dy = x1 - x0, y1 - y0
	local t = math.max(0, math.min(1, ((px - x0) * dx + (py - y0) * dy) / (dx * dx + dy * dy)))
	return sqrt((px - x0 - t * dx) ^ 2 + (py - y0 - t * dy) ^ 2), t
end

--- Mare de rayon r : bord en lobes, traînées qui s'amincissent, gouttes, reflets.
local function pool(size, r, seed)
	local trails, drops = {}, {}
	for i = 1, 4 do
		local a = i * 1.63 + hash(i, 3, seed) * 1.2
		local long = r * (1.25 + 0.3 * hash(i, 5, seed))
		trails[i] = { cos(a) * r * 0.5, sin(a) * r * 0.5, cos(a + 0.2) * long, sin(a + 0.2) * long }
	end
	for i = 1, floor(r * 1.4) do
		local a, d = hash(i, 11, seed) * 2 * pi, r * (1.05 + 0.4 * hash(i, 13, seed))
		drops[i] = { cos(a) * d, sin(a) * d, hash(i, 17, seed) < 0.3 and 1.5 or 0.8 }
	end
	return canvas(size, function(x, y, ix, iy)
		local a, d = atan2(y, x), sqrt(x * x + y * y * 1.2)
		local edge = r * (0.86 + 0.17 * sin(a * 3 + seed) + 0.11 * sin(a * 7 + seed * 2.3) + 0.07 * sin(a * 13))
		if d <= edge then
			if d > edge - 1.4 then return DARK, 235 end
			if hash(floor(ix / 3), floor(iy / 2), seed) > 0.88 and y < 0 then return FRESH, 245 end
			if d < edge * 0.55 then return MID, 245 end
			return hash(floor(ix / 4), floor(iy / 4), seed + 1) > 0.6 and MID or DARK, 240
		end
		for _, t in ipairs(trails) do
			local dist, along = segment(x, y, t[1], t[2], t[3], t[4])
			if dist <= 2.6 * (1 - along) + 0.5 then return along < 0.5 and MID or DARK, 225 end
		end
		for _, p in ipairs(drops) do
			if (x - p[1]) ^ 2 + (y - p[2]) ^ 2 <= p[3] * p[3] then return MID, 225 end
		end
	end)
end

--- Torse ouvert, petit pour que le corps reste lisible autour : étoffe déchirée, cavité
-- sombre, deux paires de côtes, une boucle de viscères.
local function wound()
	return canvas(20, function(x, y, ix, iy)
		local a = atan2(y, x)
		local edge = 1 + 0.18 * sin(a * 5 + 1) + 0.14 * sin(a * 11)
		local d = sqrt((x / 5) ^ 2 + (y / 6.5) ^ 2) / edge
		if d > 1.3 then return nil end
		if d > 1 then return hash(ix, iy, 4) > 0.6 and MID or nil end
		if d > 0.76 then return hash(ix, iy, 2) > 0.8 and FRESH or MID end
		if math.abs(x) >= 1.5 and y < 1 and (floor(y - 0.12 * x * x + 9) % 3 == 0) then return BONE end
		local coil = sin(x * 1.3 + sin(y * 1.2) * 1.8)
		if y > 1 and coil > 0.5 then return PINK end
		if y > 1 and coil > -0.2 then return MEAT end
		return DARK
	end)
end

local function bit(kind)
	local art = ({
		{ '.DD..', 'DMMD.', 'DMPMD', '.DMMD', '..DD.' },
		{ '.....', '.DBBD', 'DMBBD', 'DMMD.', '.DD..' },
		{ '..D..', '.DPD.', 'DPPMD', '.DMD.', '.....' },
	})[kind]
	local ink = { D = DARK, M = MEAT, P = PINK, B = BONE }
	return canvas(5, function(_, _, x, y) return ink[art[y + 1]:sub(x + 1, x + 1)] end)
end

--- Toutes les images : nom -> { w, h, bytes }.
function feast_art.paint()
	return {
		pool_1 = pool(64, 9, 2), pool_2 = pool(64, 13, 2), pool_3 = pool(64, 17, 2), pool_4 = pool(64, 20, 2),
		pool_small = pool(32, 8, 5), wound = wound(), bit_1 = bit(1), bit_2 = bit(2), bit_3 = bit(3),
	}
end

--- Lambeau tendu de la plaie à (x1, y1), affaissé de côté, avec un morceau au bout.
local function sinew(g, x0, y0, x1, y1, sag)
	local dx, dy = x1 - x0, y1 - y0
	local length = math.max(1, sqrt(dx * dx + dy * dy))
	local mx, my = (x0 + x1) / 2 - dy / length * sag, (y0 + y1) / 2 + dx / length * sag
	local points = {}
	for i = 0, floor(length) do
		local t = i / math.max(1, floor(length))
		local u = 1 - t
		points[#points + 1] = { floor(u * u * x0 + 2 * u * t * mx + t * t * x1),
			floor(u * u * y0 + 2 * u * t * my + t * t * y1) }
	end
	for _, p in ipairs(points) do g.rect(DARK, p[1] - 1, p[2] - 1, 3, 3) end
	for i, p in ipairs(points) do g.rect(i % 4 == 0 and PINK or FRESH, p[1], p[2], 2, 2) end
	g.rect(DARK, floor(x1) - 2, floor(y1) - 2, 4, 4)
	g.rect(MEAT, floor(x1) - 1, floor(y1) - 1, 2, 2)
end

--- Sous le corps : la mare.
function feast_art.under(g, scene)
	if scene.grow <= 0 then return end
	local name = scene.gore and 'pool_' .. (1 + floor(math.min(0.999, scene.grow) * 4)) or 'pool_small'
	g.image(name, scene.x, scene.y, scene.angle)
end

--- Par-dessus le corps : plaie, lambeaux, morceaux. Rien en « Gore » réduit.
--- @param scene { x, y, angle, grow 0..1, gore (faux : « Gore » réduit), time,
--- eaters = { { x, y, rot, frame } }, bits (tenu ici), pulls (tenu ici) }
function feast_art.over(g, scene)
	local x, y, time = scene.x, scene.y, scene.time
	if not scene.gore then return end
	scene.bits, scene.pulls = scene.bits or {}, scene.pulls or {}
	local jx, jy = 0, 0
	for i, e in ipairs(scene.eaters) do
		local yank = e.frame == 2 or e.frame == 3
		if yank then
			local dx, dy = e.x - x, e.y - y
			local d = math.max(1, sqrt(dx * dx + dy * dy))
			jx, jy = jx + dx / d * 2, jy + dy / d * 2 -- le corps vient avec ce qu'on tire
		end
		-- un arrachage commence : deux morceaux partent
		if yank and scene.pulls[i] ~= e.frame then
			for k = 1, 2 do
				local seed = #scene.bits + i * 5 + k + floor(time * 10)
				local a = e.rot + (e.frame == 2 and pi or 0) + (hash(seed, k, 1) - 0.5) * 2.2
				local far = 13 + 15 * hash(seed, k, 2)
				scene.bits[#scene.bits + 1] = { x = x + cos(a) * far, y = y + sin(a) * far, born = time,
					kind = 1 + seed % 3, angle = a }
			end
			while #scene.bits > 12 do table.remove(scene.bits, 1) end
		end
		scene.pulls[i] = yank and e.frame or nil
	end
	jx, jy = floor(jx + 0.5), floor(jy + 0.5)
	g.image('wound', x + jx, y + jy, scene.angle)
	for _, b in ipairs(scene.bits) do
		local t = math.min(1, (time - b.born) / 0.4)
		local bx, by = x + (b.x - x) * t, y + (b.y - y) * t
		if t < 1 then g.rect(MID, floor(x + (bx - x) * 0.7), floor(y + (by - y) * 0.7), 2, 2) end
		g.image('bit_' .. b.kind, bx, by, b.angle, 1 + sin(t * pi) * 0.7)
	end
	for _, e in ipairs(scene.eaters) do
		local fx, fy, rx, ry = sin(e.rot), -cos(e.rot), cos(e.rot), sin(e.rot)
		local hands = HANDS[e.frame]
		if e.frame == 2 or e.frame == 3 then
			local side = e.frame == 2 and -1 or 1
			local u = side < 0 and hands[1] or hands[3]
			local v = side < 0 and hands[2] or hands[4]
			sinew(g, x + jx, y + jy, e.x + rx * u * side - fx * v, e.y + ry * u * side - fy * v, side * 3)
		elseif e.frame == 4 then -- tête relevée : ça pend de la gueule
			sinew(g, x + jx, y + jy, e.x + fx * 5, e.y + fy * 5, 3)
		end
	end
end

return feast_art
