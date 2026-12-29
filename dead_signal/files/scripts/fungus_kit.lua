-- DEAD SIGNAL — la matière fongique, définie ici et nulle part ailleurs : une famille de formes
-- (le même polypore vu de dessus : bandes concentriques et lèvre claire, en trois tailles) et
-- trois palettes chaudes : ocre et rouille, brun rosé, gris verdâtre. S'en servent les zombies
-- (zombie_painter.lua), le décor (fungus.lua, fungus_art.lua), les nids et le sang
-- (tools/zombie_sprites.py, qui LIT ce fichier : garder la forme des tables PALETTE, ROSE, ASH
-- et SHAPES).
local kit = {}

kit.PALETTE = { -- ocre et rouille
	shadow = { 48, 27, 17 },
	rim = { 132, 68, 32 },
	cap = { 184, 114, 46 },
	pale = { 238, 198, 126 },
	thread = { 176, 126, 56 },
}

kit.ROSE = { -- brun rosé
	shadow = { 46, 25, 24 },
	rim = { 122, 66, 56 },
	cap = { 170, 102, 82 },
	pale = { 228, 182, 154 },
	thread = { 158, 108, 80 },
}

kit.ASH = { -- gris verdâtre
	shadow = { 34, 38, 29 },
	rim = { 90, 94, 62 },
	cap = { 142, 140, 94 },
	pale = { 212, 206, 160 },
	thread = { 136, 134, 80 },
}

kit.PALETTES = { kit.PALETTE, kit.ROSE, kit.ASH }

-- Les consoles des corps à terre (scripts/downed_fungus.lua), de l'ombre à la lèvre : claires
-- et rosées tant que le corps vit, ternes chez le faux mort, brunes une fois mort.
kit.CROWN = {
	live = { { 56, 28, 20 }, { 140, 82, 56 }, { 196, 136, 94 }, { 238, 198, 152 }, { 255, 242, 208 } },
	shut = { { 40, 24, 18 }, { 84, 48, 30 }, { 118, 76, 42 }, { 150, 104, 60 }, { 204, 170, 116 } },
	dry = { { 24, 15, 10 }, { 50, 31, 19 }, { 74, 48, 29 }, { 102, 70, 42 }, { 134, 100, 64 } },
	thread = { 224, 194, 138 }, dryThread = { 46, 32, 22 },
}
kit.VARIANTS = 3

-- r : bande sombre, c : chair, p : lèvre claire.
kit.SHAPES = {
	big = {
		'..ccc..',
		'.crrrc.',
		'crrccrc',
		'crccrrc',
		'pcrrrcp',
		'.pcccp.',
		'..ppp..',
	},
	mid = {
		'.ccc.',
		'crrrc',
		'crccc',
		'pcrcp',
		'.ppp.',
	},
	bud = {
		'.r.',
		'crc',
		'.p.',
	},
}

local floor, sqrt, sin, max, min = math.floor, math.sqrt, math.sin, math.max, math.min

-- --- volumes ------------------------------------------------------------------
-- set(x, y, couleur, alpha) pose un pixel ; c = { deep, shadow, rim, cap, mid, light, pale,
-- glint } donne les tons (couleurs ou clés, selon ce que set attend). Lumière en haut à gauche.

--- Tons complets d'une teinte (1..3), en couleurs 0-255.
function kit.tones(variant)
	local p = kit.PALETTES[variant or 1] or kit.PALETTE
	local function mix(a, b, t)
		return { floor(a[1] + (b[1] - a[1]) * t + 0.5), floor(a[2] + (b[2] - a[2]) * t + 0.5),
			floor(a[3] + (b[3] - a[3]) * t + 0.5) }
	end
	return { shadow = p.shadow, rim = p.rim, cap = p.cap, pale = p.pale, thread = p.thread,
		deep = mix(p.shadow, { 8, 6, 4 }, 0.55), mid = mix(p.rim, p.cap, 0.5),
		light = mix(p.cap, p.pale, 0.5), glint = mix(p.pale, { 255, 246, 220 }, 0.45) }
end

--- Polypore en console, tenu par le haut (cx, top) : ombre portée, dessus bombé à bandes de
-- croissance, lèvre claire, tranche, puis dessous sombre percé de pores.
function kit.shelf(set, c, cx, top, rx, ry, phase)
	rx, ry, phase = floor(rx + 0.5), floor(ry + 0.5), phase or 0
	local th = max(2, min(4, floor(ry / 2.5) + 1))
	local edge, root = {}, {} -- lèvre ondulée ; attache bombée (jamais un bord droit)
	for dx = -rx, rx do
		local u = dx / (rx + 0.6)
		root[dx] = floor(u * u * ry * 0.45 + 0.5)
		edge[dx] = max(root[dx] + 1, floor(ry * sqrt(max(0, 1 - u * u)) + 1.1 * sin(dx * 1.1 + phase) + 0.5))
	end
	for dx = -rx, rx do -- ombre portée sur ce qui est dessous
		for y = root[dx] + 2, edge[dx] + th + 3 do set(cx + dx + 2, top + y, c.deep, y > edge[dx] + th + 1 and 120 or 190) end
	end
	for dx = -rx, rx do
		local e = edge[dx]
		for y = root[dx], e do
			local far = sqrt((dx / (rx + 0.5)) ^ 2 + (y / (ry + 0.5)) ^ 2)
			local color
			if y == e then color = dx < rx * 0.3 and c.glint or c.pale -- la lèvre
			elseif far < 0.28 then color = c.shadow
			elseif far < 0.46 then color = dx < 0 and c.mid or c.rim
			elseif far < 0.56 then color = c.shadow -- sillon
			elseif far < 0.76 then color = dx < -rx * 0.15 and c.light or (dx > rx * 0.45 and c.rim or c.cap)
			elseif far < 0.84 then color = c.rim
			else color = dx < rx * 0.2 and c.pale or c.light end
			if y == root[dx] then color = c.deep end
			set(cx + dx, top + y, color)
		end
		for k = 1, th do -- la tranche, puis le dessous et ses pores
			local color = k == 1 and c.rim or c.shadow
			if k == th and dx % 2 == 0 then color = c.deep end
			if dx == -rx or dx == rx then color = c.deep end
			set(cx + dx, top + e + k, color)
		end
		set(cx + dx, top + e + th + 1, c.deep)
	end
end

--- Chapeau vu de dessus : ombre portée, lamelles sombres sous le bord, dôme éclairé.
function kit.dome(set, c, cx, cy, r)
	local function disc(ox, oy, pick, alpha)
		local n = math.ceil(r)
		for dy = -n, n do
			for dx = -n, n do
				if dx * dx + dy * dy <= r * r + r * 0.6 then
					set(cx + ox + dx, cy + oy + dy, pick(dx, dy), alpha)
				end
			end
		end
	end
	disc(2, 2, function() return c.deep end, 190)
	disc(0, 1, function(dx) return dx % 2 == 0 and c.shadow or c.deep end)
	disc(0, 0, function(dx, dy)
		local lit = (-dx - dy) / max(1, r)
		local border = dx * dx + dy * dy > (r - 0.8) * (r - 0.8)
		if border then return lit > 0.3 and c.light or (lit < -0.3 and c.shadow or c.rim) end
		if lit > 0.55 then return c.pale end
		if lit > 0.05 then return c.light end
		return lit > -0.6 and c.cap or c.mid
	end)
	if r >= 2 then set(cx - floor(r / 2), cy - floor(r / 2), c.glint) end
end

--- Alvéole : un creux noir, sa lèvre éclairée en bas (l'inverse d'un dôme).
function kit.hollow(set, c, cx, cy, r)
	local n = math.ceil(r)
	for dy = -n, n do
		for dx = -n, n do
			local d = sqrt(dx * dx + dy * dy)
			if d <= r + 0.4 then
				local color = c.deep
				if d > r - 0.8 then color = (dx + dy > 1 and c.pale) or (dx + dy < -1 and c.shadow) or c.cap end
				set(cx + dx, cy + dy, color)
			end
		end
	end
end

--- Tapis : un lit sombre et grenu, hérissé de petits chapeaux et creusé d'alvéoles.
-- field(x, y) < 1 dans le tapis ; roll(a, b) entier.
function kit.bed(set, c, w, h, field, roll)
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local f = field(x, y)
			if f < 1 and (f < 0.7 or roll(1, 2) == 1) then
				local k = roll(1, 9)
				set(x, y, k == 1 and c.rim or (k <= 4 and c.shadow or c.deep))
			end
		end
	end
	local row = 0
	for gy = 2, h - 3, 4 do
		row = row + 1
		for gx = 2 + (row % 2) * 3, w - 3, 6 do
			local x, y = gx + roll(-2, 2), gy + roll(-1, 2)
			if field(x, y) < 0.9 then
				local k = roll(1, 10)
				if k <= 3 then kit.dome(set, c, x, y, 2)
				elseif k <= 5 then kit.dome(set, c, x, y, 3)
				elseif k <= 7 then kit.hollow(set, c, x, y, k - 4)
				else kit.dome(set, c, x, y, 1) end
			end
		end
	end
end

--- Nuage de spores : des grains isolés, plus serrés au cœur, jamais d'aplat.
-- set(x, y, alpha) ; dense = part des pixels posés au centre.
function kit.grain(set, size, seed, dense)
	local n = seed * 7919 % 2147483646 + 1
	local function roll()
		n = (n * 48271) % 2147483647
		return n / 2147483647
	end
	local half = size / 2
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local d = sqrt((x + 0.5 - half) ^ 2 + (y + 0.5 - half) ^ 2) / half
			if d < 1 and roll() < (dense or 0.2) * (1 - d * d) then
				local k = roll()
				set(x, y, k < 0.25 and 255 or (k < 0.65 and 190 or 120))
			end
		end
	end
end

-- --- images -------------------------------------------------------------------

--- Pose un pixel donné en 0-255. Le jeu tourne sous LÖVE 11 et n'y convertit que
-- love.graphics.setColor : ImageData:setPixel lit 0-1 (au-delà de 1, tout sort blanc).
function kit.put(data, x, y, r, g, b, a)
	data:setPixel(x, y, r / 255, g / 255, b / 255, (a or 255) / 255)
end

--- Image peinte : paint(set(x, y, couleur, alpha)). `api` = love.
function kit.image(api, w, h, paint)
	local data = api.image.newImageData(w, h)
	paint(function(x, y, c, alpha)
		x, y = floor(x + 0.5), floor(y + 0.5)
		if x >= 0 and y >= 0 and x < w and y < h then kit.put(data, x, y, c[1], c[2], c[3], alpha) end
	end)
	local image = api.graphics.newImage(data)
	image:setFilter('nearest', 'nearest')
	return image
end

--- Nuage de spores blanc, à teinter par setColor.
function kit.cloud(api, size, seed, dense)
	local white = { 255, 255, 255 }
	return kit.image(api, size, size, function(set)
		kit.grain(function(x, y, alpha) set(x, y, white, alpha) end, size, seed, dense)
	end)
end

--- Couleur { r, g, b } d'une clé dans une teinte (1..3).
function kit.color(key, variant)
	return (kit.PALETTES[variant or 1] or kit.PALETTE)[key]
end

local KEYS = { r = 'rim', c = 'cap', p = 'pale' }

--- Pose une forme centrée en (cx, cy) : plot(x, y, clé). L'ombre portée (en bas à droite) sort
--- d'abord, avec la clé 'shadow' : le chapeau se détache ainsi de ce qui le porte.
function kit.stamp(shape, cx, cy, plot)
	local rows = kit.SHAPES[shape]
	local half = floor(#rows / 2)
	for pass = 1, 2 do
		for y, row in ipairs(rows) do
			for x = 1, #row do
				local key = KEYS[row:sub(x, x)]
				if key then
					local px, py = cx + x - 1 - half, cy + y - 1 - half
					if pass == 1 then plot(px + 1, py + 1, 'shadow') else plot(px, py, key) end
				end
			end
		end
	end
end

return kit
