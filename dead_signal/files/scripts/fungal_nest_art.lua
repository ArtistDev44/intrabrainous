-- DEAD SIGNAL — le dessin des nids fongiques (scripts/fungal_nests.lua) : un amas de corps
-- colonisés, affalés contre un mur, couvert de chapeaux et de sacs à spores.
--
-- Pixel art peint au chargement, avec les formes et la palette communes (scripts/fungus_kit.lua).
-- Le mur est en haut de l'image ; le jeu la tourne. Fonctions pures, sans écran.
-- Images d'un nid : 4 de respiration (les sacs gonflent), 5 d'éclatement, puis la dépouille.
local kit = require('scripts/fungus_kit')

local art = {}

art.WIDTH, art.HEIGHT = 48, 32
art.VARIANTS = 3
art.FRAMES = { idle = 4, burst = 5, husk = 1 }
art.ORDER = { 'idle', 'burst', 'husk' }
art.COLUMNS = 10

-- Zone de tir et de mêlée, en pixels autour du centre de l'image : elle suit le dessin de l'amas
-- (les filaments au sol n'en font pas partie).
art.HIT = { u = 0, v = -1, ru = 21, rv = 12 }

local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min

local function dice(seed)
	local n = seed % 2147483646 + 1
	return function(low, high)
		n = (n * 48271) % 2147483647
		return low + n % (high - low + 1)
	end
end

local function mix(a, b, t)
	return { floor(a[1] + (b[1] - a[1]) * t + 0.5), floor(a[2] + (b[2] - a[2]) * t + 0.5),
		floor(a[3] + (b[3] - a[3]) * t + 0.5) }
end

--- Les teintes du nid : la palette commune, et les chairs éteintes qu'on en tire.
function art.colors(variant)
	local c = {}
	for name in pairs(kit.PALETTE) do c[name] = kit.color(name, variant) end
	local black = { 10, 12, 8 }
	c.line = mix(c.shadow, black, 0.55)
	c.flesh = mix(c.thread, c.shadow, 0.30)
	c.fleshDark = mix(c.thread, c.shadow, 0.62)
	c.fleshLight = mix(c.thread, c.pale, 0.22)
	c.cloth = mix(c.shadow, c.rim, 0.45)
	c.clothLight = mix(c.shadow, c.rim, 0.82)
	c.hole = mix(c.shadow, black, 0.35)
	return c
end

-- Les trois amas, chacun de deux morts qu'on reconnaît : une tête, un torse (capsule), des
-- membres coudés (épaule ou hanche, coude ou genou, main ou pied). Par-dessus : les sacs
-- { x, y, rayon, rang d'éclatement } et quelques chapeaux { forme, x, y }.
local PILES = {
	{
		bodies = {
			{ head = { 15, 7 }, torso = { 17, 12, 20, 17 }, worn = 1, -- assis contre le mur
				arms = { { 13, 11, 7, 14, 5, 21 }, { 22, 11, 28, 15, 31, 21 } },
				legs = { { 18, 19, 12, 23, 10, 28 }, { 23, 19, 28, 24, 26, 29 } } },
			{ head = { 41, 18 }, torso = { 37, 13, 32, 9 }, worn = 2, -- couché le long du mur
				arms = { { 37, 16, 39, 23, 33, 26 } },
				legs = { { 30, 9, 24, 6, 17, 5 }, { 30, 12, 27, 18, 20, 19 } } },
		},
		sacs = { { 28, 7, 4, 1 }, { 8, 9, 4, 3 }, { 35, 21, 3, 2 }, { 18, 17, 2, 4 } },
		caps = { { 'mid', 41, 7 }, { 'bud', 5, 15 }, { 'bud', 16, 26 } },
	},
	{
		bodies = {
			{ head = { 9, 20 }, torso = { 15, 16, 20, 11 }, worn = 2, -- à plat ventre
				arms = { { 12, 14, 5, 13, 3, 7 }, { 19, 18, 18, 24, 12, 27 } },
				legs = { { 22, 9, 28, 6, 36, 5 }, { 23, 12, 29, 15, 33, 10 } } },
			{ head = { 37, 9 }, torso = { 35, 14, 33, 19 }, worn = 1,
				arms = { { 39, 13, 43, 18, 42, 24 }, { 31, 13, 26, 18, 27, 23 } },
				legs = { { 34, 21, 39, 25, 44, 26 }, { 31, 21, 25, 27, 19, 28 } } },
		},
		sacs = { { 26, 16, 4, 2 }, { 44, 9, 3, 1 }, { 17, 6, 4, 3 }, { 37, 21, 2, 4 } },
		caps = { { 'mid', 6, 9 }, { 'bud', 29, 9 }, { 'bud', 41, 15 } },
	},
	{
		bodies = {
			{ head = { 11, 10 }, torso = { 17, 11, 25, 12 }, worn = 1, -- en travers, l'un sur l'autre
				arms = { { 16, 15, 12, 21, 5, 22 }, { 17, 8, 12, 4, 6, 6 } },
				legs = { { 28, 11, 35, 8, 43, 8 }, { 27, 14, 34, 17, 40, 13 } } },
			{ head = { 29, 23 }, torso = { 26, 20, 23, 16 }, worn = 2,
				arms = { { 30, 19, 37, 22, 43, 20 }, { 22, 20, 18, 26, 21, 29 } },
				legs = { { 21, 13, 17, 7, 22, 4 }, { 25, 13, 30, 6, 36, 4 } } },
		},
		sacs = { { 33, 12, 4, 1 }, { 8, 17, 3, 2 }, { 18, 16, 4, 3 }, { 39, 25, 2, 4 } },
		caps = { { 'mid', 42, 5 }, { 'bud', 15, 5 }, { 'bud', 7, 26 } },
	},
}

-- polypores de chaque amas : { x, haut, demi-largeur, profondeur }
local SHELVES = {
	{ { 13, 2, 5, 4 }, { 35, 2, 6, 4 }, { 36, 19, 4, 3 } },
	{ { 25, 2, 6, 4 }, { 38, 4, 4, 3 }, { 10, 6, 4, 3 } },
	{ { 34, 2, 6, 4 }, { 21, 1, 5, 3 }, { 9, 19, 4, 3 } },
}

--- Peint une image. put(x, y, couleur, alpha).
-- @param kind 'idle' | 'burst' | 'husk' ; frame 1..art.FRAMES[kind]
function art.paint(variant, kind, frame, put)
	local pile = PILES[variant]
	local c = art.colors(min(variant, 2)) -- la teinte cendrée est celle des morts : pas d'un nid vivant
	local W, H = art.WIDTH, art.HEIGHT
	local husk = kind == 'husk'
	-- la matière passe au gris une fois morte
	if husk then
		local grey = art.colors(3)
		for name, color in pairs(grey) do c[name] = mix(color, grey.line, name == 'pale' and 0.45 or 0.22) end
	end
	local px = {} -- [index] = { couleur, alpha } : composé en mémoire, posé à la fin
	local function set(x, y, color, alpha)
		x, y = floor(x), floor(y)
		if x >= 0 and y >= 0 and x < W and y < H then px[y * W + x] = { color, alpha or 255 } end
	end
	local roll = dice(variant * 7919)

	-- la nappe de mycélium au sol : en lobes, au pied du mur, puis des filaments
	local lobes = { { 24, 6, 18, 10 }, { 10, 12, 10, 9 }, { 37, 13, 10, 10 }, { 21, 19, 13, 10 } }
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local d = 9
			for _, l in ipairs(lobes) do d = min(d, ((x - l[1]) / l[3]) ^ 2 + ((y - l[2]) / l[4]) ^ 2) end
			d = d + roll(0, 100) / 260
			if d < 0.85 then
				if roll(1, 3) > 1 then set(x, y, roll(1, 4) == 1 and c.shadow or c.hole, 160) end
			elseif d < 1.35 and roll(1, 3) == 1 then set(x, y, c.shadow, 130) end
		end
	end
	for _ = 1, 12 do
		local x, y = roll(9, 38), roll(9, 20)
		local sx = x < 24 and -1 or 1
		for _ = 1, roll(7, 14) do
			local r = roll(1, 10)
			if r <= 4 then x = x + sx elseif r <= 7 then y = y + 1 elseif r <= 8 then x = x - sx else x, y = x + sx, y + 1 end
			set(x, y, c.thread, 170)
		end
	end

	-- une pièce de corps : un masque, cerné d'un trait sombre, éclairé d'en haut à gauche
	local function solid(inside, base, light, dark, x0, y0, x1, y1)
		for y = floor(y0) - 1, floor(y1) + 2 do
			for x = floor(x0) - 1, floor(x1) + 2 do
				if inside(x, y) then
					local color = base
					if not inside(x + 1, y + 1) then color = dark
					elseif not inside(x - 1, y - 1) then color = light end
					set(x, y, color)
				elseif inside(x - 1, y) or inside(x + 1, y) or inside(x, y - 1) or inside(x, y + 1) then
					set(x, y, c.line)
				end
			end
		end
	end
	-- capsule qui s'affine de r0 à r1
	local function capsule(ax, ay, bx, by, r0, r1, base, light, dark)
		local vx, vy = bx - ax, by - ay
		local len = max(1, vx * vx + vy * vy)
		solid(function(x, y)
			local t = max(0, min(1, ((x - ax) * vx + (y - ay) * vy) / len))
			local r = r0 + (r1 - r0) * t
			return (x - ax - vx * t) ^ 2 + (y - ay - vy * t) ^ 2 <= r * r
		end, base, light, dark, min(ax, bx) - r0, min(ay, by) - r0, max(ax, bx) + r0, max(ay, by) + r0)
	end
	local skin, skinLight, skinDark = c.fleshLight, mix(c.fleshLight, c.pale, 0.45), c.fleshDark
	local WORN = { { c.cloth, c.clothLight, c.shadow }, { c.fleshDark, c.flesh, c.shadow } }

	for _, b in ipairs(pile.bodies) do
		local cloth = WORN[b.worn]
		local t = b.torso
		for _, l in ipairs(b.legs) do
			capsule(l[1], l[2], l[3], l[4], 2.6, 2, cloth[1], cloth[2], cloth[3])
			capsule(l[3], l[4], l[5], l[6], 2, 1.5, cloth[1], cloth[2], cloth[3])
			capsule(l[5], l[6], l[5] + (l[5] - l[3]) * 0.22, l[6] + (l[6] - l[4]) * 0.22, 1.7, 1.7,
				c.hole, c.cloth, c.line) -- la chaussure
		end
		capsule(t[1], t[2], t[3], t[4], 5, 3.7, cloth[1], cloth[2], cloth[3])
		-- la veste ouverte sur les côtes
		local mx, my = floor((t[1] + t[3]) / 2), floor((t[2] + t[4]) / 2)
		for k = -1, 2, 2 do
			for i = -1, 1 do
				set(mx + i * 2 - 1, my + k + abs(i), c.fleshLight)
				set(mx + i * 2 - 1, my + k + abs(i) + 1, c.line)
			end
		end
		for _, a in ipairs(b.arms) do
			capsule(a[1], a[2], a[3], a[4], 2, 1.7, cloth[1], cloth[2], cloth[3])
			capsule(a[3], a[4], a[5], a[6], 1.4, 1.2, skin, skinLight, skinDark)
			-- la main ouverte : trois doigts
			local dx, dy = a[5] - a[3], a[6] - a[4]
			local len = max(1, sqrt(dx * dx + dy * dy))
			dx, dy = dx / len, dy / len
			for i = -1, 1 do set(a[5] + dx * 2 - dy * i * 1.4 + 0.5, a[6] + dy * 2 + dx * i * 1.4 + 0.5, skinLight) end
		end
		local hx, hy = b.head[1], b.head[2]
		capsule(hx, hy, hx + 0.01, hy, 4.1, 4.1, skin, skinLight, skinDark)
		-- paupières creuses et bouche entrouverte
		for _, p in ipairs({ { -2, -1 }, { -1, -1 }, { 1, -1 }, { 2, -1 }, { 0, 2 }, { 1, 2 } }) do
			set(hx + p[1], hy + p[2], c.line)
		end
		set(hx - 1, hy, c.fleshDark) set(hx + 1, hy, c.fleshDark)
	end

	-- le mycélium les coud ensemble
	local function strand(x0, y0, x1, y1, sag)
		local n = max(1, abs(x1 - x0), abs(y1 - y0))
		for s = 0, n do
			local t = s / n
			if roll(1, 7) > 1 then
				set(x0 + (x1 - x0) * t + 0.5, y0 + (y1 - y0) * t + math.sin(t * 3.14) * sag + 0.5, c.thread)
			end
		end
	end
	for _, sac in ipairs(pile.sacs) do
		for k = 0, 3 do
			local a = k * 1.7 + sac[4]
			strand(sac[1], sac[2], floor(sac[1] + math.cos(a) * (sac[3] + 6)),
				floor(sac[2] + math.sin(a) * (sac[3] + 5)), k % 2 * 4 - 2)
		end
	end

	-- polypores en console contre le mur et chapeaux bombés : morts, un sur deux tombe
	local tones = kit.tones(min(variant, 2))
	if husk then tones.glint, tones.pale, tones.light = c.pale, c.pale, c.cap end
	for k, key in ipairs({ 'shadow', 'rim', 'cap', 'thread' }) do
		if husk then tones[key] = c[key] end
	end
	if husk then tones.mid = c.rim end
	for i, s in ipairs(SHELVES[variant]) do
		if not husk or i % 2 == 1 then kit.shelf(set, tones, s[1], s[2], s[3], s[4], i * 2 + variant) end
	end
	for i, cap in ipairs(pile.caps) do
		if not husk or i % 2 == 1 then kit.dome(set, tones, cap[2], cap[3], cap[1] == 'mid' and 3 or 2) end
	end

	-- sacs à spores : des poches bosselées qui gonflent avec la respiration, puis crèvent
	local breathe = { 0, 0.5, 1, 0.45 }
	for _, sac in ipairs(pile.sacs) do
		local x, y, r, rank = sac[1], sac[2], sac[3], sac[4]
		local burst = husk or kind == 'burst' and frame > rank
		if burst then
			-- la poche crevée : un trou et une collerette en lambeaux
			for yy = -r - 1, r + 1 do
				for xx = -r - 1, r + 1 do
					local d = sqrt(xx * xx + yy * yy * 1.4)
					if d <= r - 1.4 then set(x + xx, y + yy, c.hole)
					elseif d <= r + 0.2 and roll(1, 4) > 1 then set(x + xx, y + yy, husk and c.shadow or c.rim) end
				end
			end
			if not husk and frame == rank + 1 then
				for k = 0, 9 do
					local a = k * 0.63 + rank
					local far = r + 2 + k % 3
					set(x + math.cos(a) * far, y + math.sin(a) * far, c.pale)
					set(x + math.cos(a) * (far - 1), y + math.sin(a) * (far - 1), c.cap, 180)
				end
			end
		else
			local swell = r + (kind == 'idle' and breathe[frame] * (1 - (rank - 1) * 0.15)
				or (frame == rank and 1.5 or 0.3))
			local bx, by = x + r * 0.7, y + r * 0.45
			local function inside(qx, qy)
				return (qx - x) ^ 2 + (qy - y) ^ 2 <= swell * swell
					or (qx - bx) ^ 2 + (qy - by) ^ 2 <= (swell * 0.6) ^ 2
					or (qx - x + r * 0.8) ^ 2 + (qy - y + r * 0.55) ^ 2 <= (swell * 0.45) ^ 2
			end
			solid(inside, c.cap, c.pale, c.rim, x - swell - 2, y - swell - 2, x + swell + 3, y + swell + 3)
			-- reflet, veines ; le bec par où sortent les spores
			set(x - 1, y - floor(r / 2), c.pale) set(x - 2, y - floor(r / 2) + 1, c.pale)
			for i = 1, r do
				set(x - i + 1, y + floor(i * 0.7), c.rim)
				set(x + floor(i * 0.6), y - i + 2, c.thread)
			end
			set(x + 1, y, c.hole) set(x + 2, y, c.shadow) set(x + 1, y - 1, c.pale)
		end
	end

	for index, p in pairs(px) do put(index % W, floor(index / W), p[1], p[2]) end
end

--- Rang d'une image dans la planche (0..n-1).
function art.index(variant, kind, frame)
	local per, before = 0, 0
	for _, name in ipairs(art.ORDER) do
		if name == kind then before = per end
		per = per + art.FRAMES[name]
	end
	return (variant - 1) * per + before + frame - 1
end

function art.rect(variant, kind, frame)
	local i = art.index(variant, kind, frame)
	return i % art.COLUMNS * (art.WIDTH + 2) + 1, floor(i / art.COLUMNS) * (art.HEIGHT + 2) + 1,
		art.WIDTH, art.HEIGHT
end

function art.sheetSize()
	local per = 0
	for _, name in ipairs(art.ORDER) do per = per + art.FRAMES[name] end
	return art.COLUMNS * (art.WIDTH + 2), math.ceil(per * art.VARIANTS / art.COLUMNS) * (art.HEIGHT + 2)
end

return art
