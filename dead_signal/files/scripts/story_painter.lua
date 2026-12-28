-- DEAD SIGNAL — les tableaux de l'introduction d'ANTIDOTE, dans la continuité de ceux du jeu.
--
-- Chaque image part d'un tableau d'Intravenous 2 lu dans les fichiers du joueur (récits de
-- la campagne, menu principal), assemblé et retouché en mémoire. Rien n'en est livré, et la
-- couleur de tout pixel ajouté est prise dans les palettes de ces deux planches.
--   ds_story_city  : la baie vitrée d'une fin, la nuit, la ville en feu ;
--   ds_story_home  : la planque, le fusil et les munitions, trois semaines cochées au mur ;
--   ds_story_bite  : Steve, le bras bandé, les veines noires qui remontent vers l'épaule ;
--   ds_story_leave : Sean sort armé de la planque, les infectés au fond de la ruelle.
-- La fin (scripts/ending.lua) :
--   ds_end_rest  : la planque au matin, le bras de Steve sous un pansement propre ;
--   ds_end_dawn  : l'aube sur la ville, Steve debout près de Sean, les hélicoptères des secours.
--
-- Plein écran : chaque page est posée, centrée et en bas, sur une toile de 864 x 480 que le
-- décor prolonge. À l'échelle 2 elle couvre le 16:9, le 16:10, le 4:3 et le 21:9 : plus de
-- bord déchiré ni d'aplat autour du tableau.
--
-- Les retouches visent des pixels précis : un tableau changé par une mise à jour du jeu est
-- refusé (somme de contrôle), et la page garde son texte sans image.
--
-- API du jeu, prouvée dans _reference/api_dump :
--   game/textures.lua (codes 80 et 85) : les deux planches sont découpées au lancement ;
--   engine/quad_loader.lua:37 load(nom, texture, x, y, w, h), tables allQuads (x, y, w, h)
--     et allQuadsByObjects ;
--   engine/filecache.lua : 35 newImage range l'image sous l'argument reçu, 61 getImageID,
--     102 removeImage. engine/gui.lua:2268 colle un numéro au nom de la texture : il faut
--     donc un texte, d'où le changement de clé dans register().
--
-- Hors du jeu : tools/story_art.py.
local painter = {}
local pixels = require('scripts/pixels')
local log = require('scripts/log')
local floor, max, min, abs, sqrt, cos, sin = math.floor, math.max, math.min, math.abs, math.sqrt, math.cos, math.sin
local byte = string.byte

-- Un tableau en mémoire : { w, h, [y * w + x] = 0xRRVVBB }, transparent = VOID.
local VOID = -1

-- Hasard semé : la même image à chaque partie.
local seed = 1
local function sow(n) seed = n * 7919 % 2147483647 + 1 end
--- Entier de a à b.
local function random(a, b)
	seed = seed * 48271 % 2147483647
	return a + seed % (b - a + 1)
end
--- Nombre de 0 à 1.
local function chance() seed = seed * 48271 % 2147483647 return seed / 2147483647 end

--- Bruit lissé de 0 à 1 : étiré par ses arguments, il donne la touche du pinceau.
local GRID = {}
do
	local s = 1234567
	for i = 0, 4095 do s = s * 48271 % 2147483647 GRID[i] = s / 2147483647 end
end
local function noise(x, y)
	local ix, iy = floor(x), floor(y)
	local fx, fy = x - ix, y - iy
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	local a = (iy % 64) * 64
	local b = ((iy + 1) % 64) * 64
	local c, d = ix % 64, (ix + 1) % 64
	local top = GRID[a + c] + (GRID[a + d] - GRID[a + c]) * fx
	local low = GRID[b + c] + (GRID[b + d] - GRID[b + c]) * fx
	return top + (low - top) * fy
end

--- Morceau de planche -> tableau, et sa somme de contrôle.
local function decode(piece)
	local p, sum, bytes = { w = piece.w, h = piece.h }, 0, piece.bytes
	for i = 0, piece.w * piece.h - 1 do
		local r, g, b, a = byte(bytes, i * 4 + 1, i * 4 + 4)
		local c = a > 0 and (r * 256 + g) * 256 + b or VOID
		p[i], sum = c, (sum * 31 + c + 1) % 2147483647
	end
	return p, sum
end

local function encode(p)
	local out, pack = {}, pixels.pack
	for i = 0, p.w * p.h - 1 do
		local c = p[i]
		out[i + 1] = c < 0 and pack(0, 0, 0, 0) or pack(floor(c / 65536), floor(c / 256) % 256, c % 256, 255)
	end
	return pixels.join(out, p.w * p.h)
end

local function get(p, x, y)
	if x < 0 or y < 0 or x >= p.w or y >= p.h then return VOID end
	return p[y * p.w + x]
end
local function put(p, x, y, c)
	if x >= 0 and y >= 0 and x < p.w and y < p.h then p[y * p.w + x] = c end
end

local function set(list)
	local s = {}
	for _, c in ipairs(list) do s[c] = true end
	return s
end

--- Teinte d'une rampe, du sombre (t = 0) au clair (t = 1).
local function tone(ramp, t)
	local i = floor(t * #ramp) + 1
	return ramp[i < 1 and 1 or i > #ramp and #ramp or i]
end

--- Un trait d'un point à l'autre : `dab(x, y, t)` pose chaque touche.
local function stroke(x0, y0, x1, y1, dab)
	local n = max(abs(x1 - x0), abs(y1 - y0), 1)
	for i = 0, n do
		local t = i / n
		dab(floor(x0 + (x1 - x0) * t + 0.5), floor(y0 + (y1 - y0) * t + 0.5), t)
	end
end

-- ================================================================== PLEIN ÉCRAN
painter.W, painter.H = 864, 480

--- Toile pleine avec le tableau posé au milieu, en bas. `ox, oy` : où tombe son coin.
local function canvas(p)
	local q = { w = painter.W, h = painter.H }
	q.ox, q.oy = floor((q.w - p.w) / 2), q.h - p.h
	for i = 0, q.w * q.h - 1 do q[i] = VOID end
	for y = 0, p.h - 1 do
		for x = 0, p.w - 1 do q[(y + q.oy) * q.w + x + q.ox] = p[y * p.w + x] end
	end
	return q
end
--- Une touche aux coordonnées du tableau (négatives : dans le prolongement).
local function dot(q, x, y, c) put(q, x + q.ox, y + q.oy, c) end

-- ======================================================================= VILLE
local function inside(poly, x, y)
	local hit, j = false, #poly
	for i = 1, #poly do
		local a, b = poly[i], poly[j]
		if (a[2] > y) ~= (b[2] > y) and x < (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2]) + a[1] then hit = not hit end
		j = i
	end
	return hit
end

--- Recouvre l'intérieur d'un contour avec des pixels du même tableau, pris `from(x)` à côté.
local function patch(p, src, poly, from)
	local x0, x1, y0, y1 = p.w, 0, p.h, 0
	for _, q in ipairs(poly) do
		x0, x1, y0, y1 = min(x0, q[1]), max(x1, q[1]), min(y0, q[2]), max(y1, q[2])
	end
	for y = y0, y1 do
		for x = x0, x1 do
			if inside(poly, x + 0.5, y + 0.5) then
				local sx = from(x, y)
				if sx then p[y * p.w + x] = src[y * p.w + sx] end
			end
		end
	end
end

-- Couleurs du tableau : le ciel, puis la ville et sa clarté de 0 à 1.
local SKY = set({ 0xb3b8b7, 0xa4acae, 0xc9bbb1 })
local TOWN = { [0xe1d4c1] = 1, [0xdabfa7] = 0.8, [0xc7b097] = 0.6, [0xab9a81] = 0.35, [0x8e8f80] = 0.2, [0x757663] = 0.1, [0x593e36] = 0 }
-- toits en feu : x, taille des flammes, hauteur et largeur de la fumée (0 = sans fumée)
local FIRES = { { 113, 11, 0.95, 9 }, { 363, 20, 1.1, 14 }, { 590, 14, 0.9, 11 }, { 308, 6, 0.55, 6 }, { 47, 6, 0.6, 6 },
	{ 496, 8, 0.7, 7 }, { 170, 4, 0, 0 }, { 398, 4, 0, 0 }, { 655, 6, 0.5, 6 } }
local SKY_RAMP = { 0x0a080d, 0x0f0a0a, 0x160d0f, 0x1a0d0f, 0x1d0b0f, 0x270d0d, 0x290c12, 0x351212, 0x410f0d, 0x511018, 0x561712, 0x632119, 0x752a21, 0x8a3827 }
local TOWN_RAMP = { 0x0a080d, 0x0e0e16, 0x161018, 0x1c141e, 0x25171e, 0x2c1e23, 0x3a2727, 0x4d312c, 0x613f31, 0x6f3e2b, 0x824d1b, 0xc97d52, 0xdd9d69 }
local SMOKE = { 0x0a080d, 0x100a11, 0x161018, 0x1c141e, 0x281e23, 0x342224, 0x442e2e, 0x593e36, 0x7c4a47 }

-- montants des vitres et bords peints, puis sol : de jour -> de nuit (le sol, en part de sa rampe)
local FRAME = { [0x757663] = 0x4d312c, [0x406264] = 0x342224, [0x85a399] = 0x613f31, [0x212626] = 0x161018, [0x140f19] = 0x0a080d,
	[0x708093] = 0x2c1d1e, [0x3b5263] = 0x1c121b, [0x213641] = 0x140f19, [0x212833] = 0x100a11, [0x27414c] = 0x181013, [0x2f4d54] = 0x22171b,
	[0x687868] = 0x2f2127, [0x8e8f80] = 0x2c1d1e, [0xa4acae] = 0x342224, [0xb3b8b7] = 0x342224, [0xab9a81] = 0x2c1d1e, [0xc7b097] = 0x2c1d1e,
	[0xdabfa7] = 0x342224, [0x1f1b20] = 0x16131c, [0x2b2d30] = 0x161018 }
local FLOOR = { [0x406264] = 1, [0x2f4d54] = 0.72, [0x27414c] = 0.5, [0x213641] = 0.34, [0x212833] = 0.2, [0x1b1a28] = 0.12, [0x140f19] = 0.05 }
local FLOOR_RAMP = { 0x0a080d, 0x100a11, 0x160d0f, 0x1a0d0f, 0x1d0b0f, 0x270d0d, 0x290c12, 0x351212, 0x410f0d, 0x471818, 0x561712, 0x632119 }
-- Sean : le liseré froid de la chemise et des mains devient la lueur des feux
local SEAN = { [0x524d5e] = 0x9b6352, [0x412b3a] = 0x561712, [0x291720] = 0x270d0d, [0x4e4f49] = 0x4d312c, [0x3f3a38] = 0x342224, [0x574d4e] = 0x815a54,
	[0x2c282b] = 0x211c20, [0x94725d] = 0xc97d52, [0x9c8175] = 0xdd9d69, [0xb79780] = 0xebc28a, [0x795a4b] = 0x9b6352, [0x140f19] = 0x100a11, [0x1b1a28] = 0x0e0e16 }

-- La baie des deux fins, prolongée : des rideaux de chaque côté, les poutres du plafond et le
-- parquet ciré qui continue vers nous.
local NIGHT_BAY = { cloth = { 0x0a080d, 0x0f0a0a, 0x100a11, 0x161018, 0x1c141e, 0x22171b }, edge = 0x4d312c, gap = 0x0a080d }
local DAWN_BAY = { cloth = { 0x140f19, 0x21181e, 0x2c1d1e, 0x3a2727, 0x3b2d34, 0x4d312c }, edge = 0xc97d52, gap = 0x21181e }

function painter.bay(p, look)
	local q = canvas(p)
	for y = -q.oy, p.h - 1 do
		for x = -q.ox, q.w - q.ox - 1 do
			local c
			local side = x < 24 or x >= 674
			if y >= 362 or (y >= 250 and (x < 34 or x >= 664)) then
				-- le parquet : son reflet, replié depuis l'intérieur
				local sx = x < 34 and 68 - x or x >= 664 and 1327 - x or x
				local sy = y >= 362 and 723 - y or y
				c = get(p, sx, sy)
				if c < 0 or noise(sx / 9, y / 2) < (y - 362) / 40 then c = 0x0a080d end
			elseif y < 14 then
				c = tone(look.cloth, 0.25 + (noise(x / 40, y / 2) - 0.5) * 0.3)
				if y == 12 or y == 13 then c = look.edge elseif y % 22 == 0 or (x + 30) % 170 < 3 then c = 0x0a080d end
			elseif side and y < 250 then
				local inner = x < 24 and 23 - x or x - 674
				local fold = sin(x / 3.4 + noise(x / 9, y / 60) * 5 + (x < 24 and 0 or 2))
				c = tone(look.cloth, 0.46 + 0.36 * fold + (noise(x / 3, y / 9) - 0.5) * 0.18 - min(0.25, inner / 260))
				if inner == 0 then c = look.edge elseif inner < 3 then c = 0x0a080d end
			elseif get(p, x, y) < 0 then
				c = look.gap
			end
			if c then dot(q, x, y, c) end
		end
	end
	return q
end

--- Le bureau, l'écran et l'homme assis disparaissent sous la ville et le sol.
local function emptyOffice(p)
	local w, h = p.w, p.h
	local src = {}
	for i = 0, w * h - 1 do src[i] = p[i] end
	patch(p, src, { { 393, 168 }, { 415, 168 }, { 415, 212 }, { 393, 212 } }, function(x) return x - 100 end)
	patch(p, src, { { 345, 197 }, { 492, 197 }, { 492, 250 }, { 345, 250 } }, function(x)
		return x < 434 and x - 247 or x < 460 and x - 346 or x - 173 end)
	patch(p, src, { { 464, 250 }, { 464, 218 }, { 505, 214 }, { 536, 194 }, { 572, 163 }, { 624, 160 }, { 624, 250 } }, function(x)
		return x < 516 and x - 173 or x < 555 and x - 225 or x < 607 and x - 265 or x < 613 and x - 519 or x - 330 end)
	patch(p, src, { { 340, 249 }, { 660, 249 }, { 660, 366 }, { 340, 366 } }, function(x, y)
		local seam = floor(noise(y / 3, 7) * 14)
		return x < 372 + seam and x - 48 or x < 545 + seam and x - 347 or x < 640 + seam and x - 519 end)

	for i = 241 * w, 249 * w - 1 do if p[i] == 0x212626 then p[i] = 0x140f19 end end -- seuil d'une seule teinte
end

--- 1 = ciel, 2 = ville, derrière les vitres.
local function outside(p)
	local w, h = p.w, p.h
	local kind = {}
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = y * w + x
			local c = p[i]
			if SKY[c] and y < 240 then kind[i] = 1
			elseif TOWN[c] and y > 100 and y < 240 and x > 24 and x < 672 and p[60 * w + x] ~= 0x757663 then kind[i] = 2 end
		end
	end
	return kind
end

function painter.city(p)
	local w, h = p.w, p.h
	-- 1. la pièce vidée
	emptyOffice(p)

	-- 2. la nuit : chaque ton du tableau garde sa place dans une gamme plus sombre, chauffée par les feux
	local kind = outside(p)
	for _, f in ipairs(FIRES) do
		local y = 60
		while y < 235 and kind[y * w + f[1]] ~= 2 do y = y + 1 end
		f.y = y
	end
	local function glow(x, y, spread)
		local sum = 0
		for _, f in ipairs(FIRES) do
			local dx, dy = (x - f[1]) / 1.3, y - f.y
			sum = sum + f[2] * f[2] / (dx * dx + dy * dy + spread)
		end
		return sum
	end
	local out = {}
	for y = 0, 240 do
		for x = 0, w - 1 do
			local i = y * w + x
			local k = kind[i]
			if k == 1 then
				local t = 0.1 + 0.46 * (y / 185) ^ 1.7 + min(0.4, glow(x, y, 700) * 0.6) + (noise(x / 26, y / 2.6) - 0.5) * 0.12
				if p[i] == 0xc9bbb1 then t = t + 0.09 elseif p[i] == 0xa4acae then t = t - 0.05 end
				out[i] = tone(SKY_RAMP, t)
			elseif k == 2 then
				local g = min(0.7, glow(x, y, 160) * 0.4)
				out[i] = tone(TOWN_RAMP, TOWN[p[i]] * (0.26 + 0.55 * g) + 0.02 + g * 0.28 + (noise(x / 5, y / 3) - 0.5) * 0.06)
			end
		end
	end
	-- montants, sol et bords peints
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = y * w + x
			local c = p[i]
			if out[i] then p[i] = out[i]
			elseif c >= 0 and not (x > 207 and x < 281 and y > 97 and y < 300 and not FRAME[c]) then
				if y > 248 and FLOOR[c] then
					local g = 0
					for _, f in ipairs(FIRES) do g = g + f[2] / (14 + abs(x - f[1]) * 1.1) end
					p[i] = tone(FLOOR_RAMP, FLOOR[c] * (0.34 + 0.32 * min(1, g * 0.6) * (1 - (y - 250) / 170)) + (noise(x / 9, y / 1.6) - 0.5) * 0.07)
				else
					p[i] = FRAME[c] or TOWN[c] and 0x4d312c or c
				end
			elseif c >= 0 then
				p[i] = SEAN[c] or c
			end
		end
	end
	-- le pistolet silencieux, noir sur noir la nuit : un pixel de plus et une arête éclairée
	for y = 211, 247 do
		local x = y < 234 and 269 or 268
		put(p, x - 1, y, 0x0e0e16)
		put(p, x, y, 0x18181e)
		put(p, x + 1, y, y % 7 < 4 and 0x613f31 or 0x4d312c)
	end

	-- 3. fumées : des bouffées rondes, éclairées par-dessous, poussées par le vent
	local function puff(cx, cy, r, light)
		for y = floor(cy - r), floor(cy + r) do
			for x = floor(cx - r * 1.25), floor(cx + r * 1.25) do
				local i = y * w + x
				if x > 0 and x < w and y > 11 and kind[i] == 1 then
					local dx, dy = (x - cx) / (r * 1.25), (y - cy) / r
					local d = sqrt(dx * dx + dy * dy) + (noise(x / 4.5, y / 2.2) - 0.5) * 0.5
					if d < 0.92 then
						p[i] = tone(SMOKE, light + (dy * 0.55 - dx * 0.25) * 0.28 + (noise(x / 6, y / 2) - 0.5) * 0.14)
					end
				end
			end
		end
	end
	for n, f in ipairs(FIRES) do
		if f[3] > 0 then
			sow(n)
			local top = f.y * f[3]
			local steps = floor(top / 5)
			for k = steps, 0, -1 do
				local t = k / steps
				local lean = 62 * t ^ 1.5
				local r = f[4] * (0.45 + 1.5 * t ^ 0.8)
				local x = f[1] + lean + (chance() - 0.5) * r
				puff(x, f.y - 4 - top * t, r * (0.75 + chance() * 0.5), 0.62 * (1 - t) ^ 2.2 + 0.08 + chance() * 0.1)
			end
		end
	end
	-- 4. flammes
	local FLAME = { 0x752a21, 0x9c4a0d, 0xc97d52, 0xdd9d69, 0xebc28a, 0xfff0d2 }
	for n, f in ipairs(FIRES) do
		sow(100 + n)
		local size = f[2]
		for tongue = 1, 3 + floor(size / 2) do
			local x0 = f[1] + (chance() - 0.5) * size * 1.25
			local tall = size * (0.5 + chance() * 0.9) * (1 - abs(x0 - f[1]) / size * 0.5)
			local wide = 1 + size * 0.17
			for y = 0, floor(tall) do
				local t = y / tall
				local half = wide * (1 - t) ^ 0.8 * (0.8 + 0.4 * noise(y / 2, tongue))
				local cx = x0 + sqrt(y) * 0.8 + (noise(y / 3, tongue * 9) - 0.5) * 3
				for x = floor(cx - half), floor(cx + half) do
					local i = (f.y + 1 - y) * w + x
					if kind[i] then
						local heat = (1 - t) * (1 - abs(x - cx) / (half + 0.6))
						p[i] = tone(FLAME, 0.12 + heat * 1.1)
					end
				end
			end
		end
	end
	return painter.bay(p, NIGHT_BAY)
end

-- ======================================================================= DÉPART
local STEEL = { 0x0e0e16, 0x18171d, 0x1f1f25, 0x2a2730, 0x2a2730, 0x363d44, 0x484a52, 0x5a5e60, 0x6b7071 }
local WOOD = { 0x18171d, 0x21181e, 0x30271b, 0x433224, 0x573e33, 0x604038, 0x6d553f, 0x815a54, 0x9b6352 }
local WALL = { 0x18171d, 0x1f1f25, 0x2a2730, 0x2a2730, 0x3b2d34, 0x3b2d34, 0x4f3131 }
local INSIDE = { 0x141525, 0x1f1d29, 0x231e32, 0x2e2a42, 0x383445, 0x4a2f4a, 0x624961, 0x8b5457, 0xc97d52 }

-- Un infecté à contre-jour : des membres effilés posés sur un squelette de 100 unités de haut.
-- { x1, y1, r1, x2, y2, r2 }, y vers le haut depuis les pieds.
local WALKERS = {
	-- tête tombée sur l'épaule, un bras devant, jambe traînée
	{ { 7, 91, 5, 9, 94.5, 5.2 }, { 1, 80, 3.4, 6, 90, 2.6 }, { -6, 76, 5.4, 6, 75, 5.4 }, { 0, 74, 8.8, -2, 50, 8.4 }, { -7, 47, 6, 5, 45, 5.6 }, { -9, 76, 4.4, -15, 58, 3.2 }, { -15, 58, 3.2, -21, 41, 2.4 }, { -21, 41, 2.6, -23, 35, 2.2 },
		{ 9, 75, 4.4, 18, 63, 3.2 }, { 18, 63, 3, 31, 58, 2.3 }, { 31, 58, 2.4, 36, 55, 1.8 }, { -7, 50, 6.4, -10, 26, 4.4 }, { -10, 26, 4.2, -9, 3, 3.2 }, { -9, 2, 2.6, -15, 1, 2 },
		{ 2, 50, 6.4, 8, 27, 4.4 }, { 8, 27, 4.2, 17, 5, 3 }, { 17, 3, 2.4, 21, 1, 2 } },
	-- voûté, bras ballants
	{ { -14, 84, 5, -16, 88, 5.2 }, { -4, 79, 4, -12, 84, 2.8 }, { -9, 74, 5.6, 4, 75, 5.6 }, { -2, 74, 9, 2, 50, 8.2 }, { -4, 46, 6, 6, 47, 5.6 }, { -12, 74, 4.4, -19, 56, 3.2 }, { -19, 56, 3.2, -20, 36, 2.4 }, { 6, 74, 4.4, 13, 55, 3.2 }, { 13, 55, 3.2, 12, 35, 2.5 },
		{ -4, 49, 6.2, -9, 25, 4.4 }, { -9, 25, 4.2, -14, 3, 3 }, { -14, 2, 2.6, -20, 1, 2 }, { 5, 49, 6.2, 9, 26, 4.4 }, { 9, 26, 4.2, 9, 3, 3.1 }, { 9, 2, 2.6, 4, 1, 2 } },
	-- de face, une épaule arrachée, tête penchée
	{ { -6, 90, 5, -8, 93.5, 5.2 }, { 0, 80, 3.4, -5, 89, 2.6 }, { -8, 77, 5.4, 7, 72, 5 }, { 0, 74, 9, 1, 50, 8.6 }, { -6, 45, 6, 7, 47, 5.8 }, { -11, 75, 4.6, -20, 60, 3.4 }, { -20, 60, 3, -27, 45, 2.3 }, { -27, 45, 2.3, -31, 41, 1.7 }, { 10, 71, 4, 14, 52, 3.1 }, { 14, 52, 3, 17, 33, 2.4 },
		{ -5, 50, 6.4, -8, 26, 4.5 }, { -8, 26, 4.2, -5, 3, 3.1 }, { -5, 2, 2.6, -10, 1, 2 }, { 6, 50, 6.4, 11, 27, 4.5 }, { 11, 27, 4.2, 14, 3, 3.1 }, { 14, 2, 2.6, 19, 1, 2 } },
}
-- pieds (x, y), silhouette, sens ; la taille suit la fuite du tableau (horizon vers y = 226)
local CROWD = { { 391, 262, 3, -1 }, { 466, 264, 1, 1 }, { 408, 273, 2, 1 }, { 431, 277, 3, 1 }, { 372, 281, 1, -1 }, { 480, 283, 2, -1 }, { 448, 299, 1, -1 } }

local CLOTH = { 0x0e0e16, 0x0e0e16, 0x18171d, 0x1f1f25, 0x21181e, 0x2a2730, 0x3b2d34, 0x3b2d34 }
local function walker(p, foot, height, shape, side, lamp)
	local k = height / 100
	local fx, fy = foot[1], foot[2]
	local body = {}
	local x0, x1 = floor(fx - 45 * k), floor(fx + 45 * k)
	local y0 = floor(fy - 104 * k)
	-- ombre portée vers nous
	for y = -floor(3 * k), floor(34 * k) do
		for x = x0, x1 do
			local d = abs(x - fx - (fx - lamp[1]) * y / 160) / (13 * k + y * 0.2) + (noise(x / 7, (fy + y) / 1.5) - 0.5) * 0.9
			local c = get(p, x, fy + y)
			if d < 1 - y / (56 * k) and c >= 0 then
				put(p, x, fy + y, y < 7 * k and 0x2a2730 or (c == 0x9b6352 or c == 0x815a54) and 0x4f3131 or 0x3b2d34)
			end
		end
	end
	for y = y0, fy do
		for x = x0, x1 do
			local ux, uy = (x - fx) / k * side, (fy - y) / k
			for i = 1, #shape do
				local m = shape[i]
				local dx, dy = m[4] - m[1], m[5] - m[2]
				local t = max(0, min(1, ((ux - m[1]) * dx + (uy - m[2]) * dy) / (dx * dx + dy * dy)))
				local ox, oy = ux - m[1] - dx * t, uy - m[2] - dy * t
				local r = m[3] + (m[6] - m[3]) * t + (i > 3 and 0.5 + (noise(x / 1.7 + fx, y / 2.3) - 0.45) * 2.8 or (noise(x / 1.4 + fx, y / 1.4) - 0.4) * 2.4)
				if ox * ox + oy * oy < r * r then body[y * p.w + x] = true break end
			end
		end
	end
	for i in pairs(body) do
		local x, y = i % p.w, floor(i / p.w)
		local toward = x < lamp[1] and 1 or -1
		local c
		if not body[i + toward] then c = y < fy - 45 * k and 0xc97d52 or 0x815a54
		elseif not body[i - p.w] then c = y < fy - 60 * k and 0x9b6352 or 0x4f3131
		else c = tone(CLOTH, noise(x / 2.8 + fx, y / 6) * 0.6 + (300 - fy) / 85) end
		p[i] = c
	end
end

local HINGE, FREE = 215, 96 -- bords du battant ouvert

-- LA PORTE, sa perspective (le dessin du battant reste le même) :
--   0 = l'ancienne ;
--   1 à 3 = ouverte sur la rue, devant Sean (table AJAR) : entrebâillée (choisie), grande porte,
--           ou gonds de son côté avec l'embrasure ouverte.
painter.DOOR = 1

-- la hanche et la main gauche, un ton plus haut : elles se perdaient dans le noir de l'embrasure
local HIP = { [0x18181e] = 0x272228, [0x272228] = 0x4f3131, [0x2b2831] = 0x4f3131, [0x191b25] = 0x2a2730, [0x4a2f4a] = 0x704346, [0x302237] = 0x4a2f4a, [0x68434c] = 0x8b5457 }
local function span(u) return 32 + 26 * u, 520 - 70 * u end
-- acier, traverses, planches boulonnées, verrou : (u, v) du battant, u = 1 aux gonds
local function leaf(u, v, x, y, grain)
	local top, bottom = span(u)
	local c = tone(STEEL, 0.2 + 0.14 * u + 0.1 * (1 - abs(v - 0.3)) + grain * 0.42)
	if u < 0.06 or u > 0.95 or v < 0.022 then
		c = tone(STEEL, 0.66 + grain * 0.35)
	elseif u < 0.075 or v < 0.03 then c = 0x0e0e16 end
	-- planches
	for n, place in ipairs({ 0.115, 0.33, 0.62 }) do
		local tilt = place + (n == 2 and -0.012 or 0.01) * (u - 0.5) * 2
		local d = (v - tilt) / 0.034
		if d > -1 and d < 1.35 and u > 0.1 and u < 0.93 then
			if d > 1 then c = 0x0e0e16
			else
				c = tone(WOOD, 0.34 + 0.3 * u + (noise(x / 16 + n * 7, y / 1.3 - u * 9) - 0.5) * 0.65 - (d < -0.8 and -0.2 or d > 0.8 and 0.2 or 0))
				if u < 0.115 or u > 0.92 then c = 0x21181e end
				for _, b in ipairs({ 0.17, 0.86 }) do
					local bx, by = FREE + b * (HINGE - FREE), top + tilt * (bottom - top)
					local r = (x - bx) ^ 2 + (y - by) ^ 2
					if r < 7 then c = (x < bx and y < by) and 0xa2aaad or r > 4 and 0x0e0e16 or 0x5a5e60 end
				end
			end
		end
	end
	-- verrou à barre
	local d = (v - 0.47) / 0.012
	if u > 0.02 and u < 0.62 and d > -1 and d < 1.6 then
		c = d > 1 and 0x0e0e16 or d < -0.4 and 0x9b877d or tone(STEEL, 0.75 + grain * 0.3)
	end
	if abs(v - 0.47) < 0.026 and ((u > 0.12 and u < 0.2) or (u > 0.46 and u < 0.54)) then
		c = v < 0.45 and 0x7c8282 or tone(STEEL, 0.5 + grain * 0.4)
	end
	if u > 0.3 and u < 0.345 and v > 0.47 and v < 0.515 then c = u < 0.315 and 0x7c8282 or 0x363d44 end
	return c
end

-- Le mur de droite, au-delà du tableau, et ce que la rue a gardé.
local SIDE = { 0x18171d, 0x1f1f25, 0x2a2730, 0x2a2730, 0x3b2d34, 0x3b2d34, 0x4f3131 }
local BRIM = set({ 0x071b22, 0x101917 }) -- le bord du tableau du menu

--- La ruelle prolongée en hauteur, à droite et vers nous.
local function widen(q, p)
	local w, h = p.w, p.h
	for y = -q.oy, h - 1 do
		for x = 224, q.w - q.ox - 1 do
			local c
			local grain = noise(x / 24, y / 7) * 0.7 + noise(x / 9 + 9, y / 2.4) * 0.3 - 0.5
			if x >= 652 then
				if y > 322 then
					c = get(p, 1303 - x, min(y, 372)) -- le sol, replié
				else
					c = tone(SIDE, 0.4 + grain * 0.7 - max(0, x - 700) / 500)
					if (y + 200) % 19 == 0 or (x + floor((y + 200) / 19) % 2 * 19) % 38 == 0 and noise(x / 6, y / 6) > 0.3 then c = 0x18171d end
				end
			elseif y < 18 then
				-- les façades montent : leurs montants continuent, une corniche, puis la nuit
				c = get(p, x, 19 + (18 - y) % 7)
				if y < -30 + noise(x / 30, 1) * 12 then c = tone(SIDE, 0.12 + grain * 0.4) end
				if y > -12 and y < -7 then c = y == -12 and 0x3b2d34 or 0x18171d end
			elseif y > 376 then
				c = get(p, x, 752 - y)
			end
			if c then
				if c < 0 or BRIM[c] then c = 0x18171d end
				dot(q, x, y, c)
			end
		end
	end
end

local function street(q)
	-- tuyau de descente, qui couvre la couture du mur
	for y = -q.oy, 330 do
		for x = 650, 662 do
			local ring = (y + 100) % 74 < 5
			dot(q, x, y, (x == 650 or x == 662) and 0x0e0e16 or ring and 0x7c8282 or x < 654 and 0x5a5e60 or x < 658 and 0x484a52 or 0x2a2730)
		end
	end
	-- câbles tendus d'un mur à l'autre
	for n, line in ipairs({ { 262, 40, 436, 66, 17 }, { 420, 34, 652, 58, 26 }, { 262, 66, 390, 44, 12 } }) do
		for i = 0, 400 do
			local t = i / 400
			local x = floor(line[1] + (line[3] - line[1]) * t)
			local y = floor(line[2] + (line[4] - line[2]) * t + sin(t * 3.14159) * line[5])
			dot(q, x, y, 0x0e0e16)
			if n == 2 then dot(q, x, y + 1, 0x18171d) end
		end
	end
	-- barbelés en haut du mur de droite
	for i = 0, 400 do
		local t = i / 400
		local cx, cy = 522 + 128 * t, 77 - 40 * t
		local a = i * 0.39
		dot(q, floor(cx + cos(a) * 6), floor(cy + sin(a) * 7), sin(a) < 0 and 0x7c8282 or 0x363d44)
		if i % 17 == 0 then for k = -2, 2 do dot(q, floor(cx) + k, floor(cy) - 8 + abs(k), 0x9b877d) end end
	end
	-- papiers et douilles au sol
	sow(12)
	for _ = 1, 30 do
		local x, y = random(300, 560), random(322, 388)
		local long = random(3, 4) + floor((y - 320) / 14)
		for k = 0, long do
			dot(q, x + k, y, k < 2 and 0x8e8f80 or 0xab9a81)
			if k > 0 then dot(q, x + k, y + 1, 0x6d553f) end
		end
	end
	for _ = 1, 40 do
		local x, y = random(290, 520), random(330, 394)
		dot(q, x, y, 0xc97d52) dot(q, x + 1, y, 0x824d1b) dot(q, x, y + 1, 0x18171d)
	end
end

-- ================================================================ PERSPECTIVE DE LA PORTE
-- Les fuyantes de la ruelle (linteaux des volets, haut du mur de droite, glissière) se
-- rejoignent vers (200, 210) : c'est l'oeil. F est la focale en pixels. Un mur de face à
-- `s` pixels par mètre est à la profondeur F / s ; X et Y (vers le bas) sont en mètres.
local EYE = { x = 200, y = 210, f = 500 }

--- Une ouverture : bords à l'écran sur le plan du mur, son échelle, l'épaisseur du mur.
local function opening(left, right, top, floorY, scale, deep)
	return { s = scale, D = EYE.f / scale, deep = deep,
		xl = (left - EYE.x) / scale, xr = (right - EYE.x) / scale, yt = (top - EYE.y) / scale, yf = (floorY - EYE.y) / scale }
end
--- Profondeur à laquelle le rayon (k, m) quitte le tube de l'ouverture, et par quelle face.
local function exit(o, k, m)
	local zx = k < 0 and o.xl / k or k > 0 and o.xr / k or 1e9
	local zy = m < 0 and o.yt / m or m > 0 and o.yf / m or 1e9
	if zx < zy then return zx, k < 0 and 'left' or 'right' end
	return zy, m < 0 and 'top' or 'floor'
end
--- Battant : gonds en (hx, hz), parti dans la direction `deg` (0 = vers la droite,
-- positif = vers le fond). `back` : de combien la face arrière est reculée.
local function hung(o, hx, hz, deg, width)
	local a = deg * 3.14159265 / 180
	return { o = o, hx = hx, hz = hz, dx = cos(a), dz = sin(a), w = width }
end
local function cast(l, k, m, back)
	-- la face arrière : le même plan poussé à l'opposé de l'oeil
	local nx, nz = -l.dz, l.dx
	if nx * l.hx + nz * l.hz < 0 then nx, nz = -nx, -nz end
	local hx, hz = l.hx + nx * back, l.hz + nz * back
	local den = k * l.dz - l.dx
	if abs(den) < 1e-6 then return end
	local t = (hx - k * hz) / den
	local z = hz + t * l.dz
	local v = (m * z - l.o.yt) / (l.o.yf - l.o.yt)
	if t >= 0 and t <= l.w and v >= 0 and v <= 1 and z > 0.4 then return t, v, z end
end

--- Le battant dessiné sur son plan : même dessin que l'actuel, déformé par la perspective.
-- `lit` : d'où vient la clarté, 1 = le chant libre accroche la lampe de la rue.
--- La tranche du bout libre, quand elle nous fait face : elle donne son épaisseur au battant.
local function edge(l, k, m)
	local ex, ez = l.hx + l.dx * l.w, l.hz + l.dz * l.w
	local nx, nz = -l.dz, l.dx
	if nx * l.hx + nz * l.hz < 0 then nx, nz = -nx, -nz end
	if l.dx * ex + l.dz * ez >= 0 then return end
	local den = k * nz - nx
	if abs(den) < 1e-6 then return end
	local s = (ex - k * ez) / den
	local z = ez + s * nz
	local v = (m * z - l.o.yt) / (l.o.yf - l.o.yt)
	if s >= 0 and s <= 0.075 and v >= 0 and v <= 1 then return s / 0.075 end
end

local function paintLeaf(q, l, lit)
	for Y = 0, q.h - 1 do
		local y = Y - q.oy
		local m = (y + 0.5 - EYE.y) / EYE.f
		for X = 0, q.w - 1 do
			local x = X - q.ox
			local k = (x + 0.5 - EYE.x) / EYE.f
			do
				local c
				-- l'épaisseur d'abord, la face par-dessus
				for step = 4, 1, -1 do
					local t = cast(l, k, m, step * 0.018)
					if t then c = t > l.w - 0.05 and 0x363d44 or 0x0e0e16 end
				end
				local t, v = cast(l, k, m, 0)
				if t then
					local u = 1 - t / l.w
					local top, bottom = span(u)
					local xf, yf = FREE + u * (HINGE - FREE), top + v * (bottom - top)
					local grain = noise(xf / 5, yf / 26) * 0.6 + noise(xf / 11 + 5, yf / 5) * 0.4 - 0.5
					c = leaf(u, v, floor(xf), floor(yf), grain)
					-- la lumière de la rue sur le chant, l'ombre au creux des gonds et au sol
					if u < 0.025 then c = lit and 0x815a54 or 0x5a5e60 end
					if (u > 0.9 and noise(x / 1.1, y / 1.3) < (u - 0.9) * 8) or (v > 0.9 and noise(x / 1.2, y / 1.1) < (v - 0.9) * 8) then c = 0x0e0e16 end
					if v < 0.006 then c = 0x9b877d end
					-- les gonds, sur la tranche
					if t < 0.07 and ((v > 0.1 and v < 0.15) or (v > 0.46 and v < 0.51) or (v > 0.82 and v < 0.87)) then
						c = t < 0.02 and 0x0e0e16 or t < 0.045 and 0x7c8282 or 0x363d44
					end
				end
				local side = edge(l, k, m)
				if side then
					c = (side < 0.2 and (lit and 0x9b6352 or 0x5a5e60)) or side > 0.8 and 0x0e0e16 or 0x363d44
				end
				-- ombre de contact sur ce que le battant recouvre
				if not c and cast(l, k - 4 / EYE.f, m, 0) and noise(x / 1.3, y / 1.2) > 0.42 then c = 0x0e0e16 end
				if not c and m > 0 then
					-- son ombre au sol, qui le pose
					local _, low = cast(l, k, m - 6 / EYE.f, 0)
					if low and low > 0.85 and noise(x / 1.3, y / 1.1) > 0.3 then c = 0x0e0e16 end
				end
				if c then put(q, X, Y, c) end
			end
		end
	end
end

local function parpaing(x, y, shade)
	local grain = noise(x / 24, y / 7) * 0.7 + noise(x / 9 + 9, y / 2.4) * 0.3 - 0.5
	local c = tone(WALL, 0.36 + grain * 0.8 + (max(x, 0) - 90) / 700 - max(0, y - 250) / 600 - shade)
	local row = floor((y + 97) / 23)
	if ((y + 97) % 23 == 0 or (x + row % 2 * 21) % 42 == 0) and noise(x / 6, y / 6) > 0.36 then c = 0x18171d end
	return c
end

-- Les faces du tube : la gauche reçoit la lampe de la rue, la droite et le dessous du
-- linteau sont dans l'ombre.
local REVEAL = { left = { 0x4d312c, 0x613f31, 0x815a54 }, right = { 0x0e0e16, 0x18171d, 0x1f1f25 },
	top = { 0x0e0e16, 0x0e0e16, 0x18171d }, floor = { 0x3b2d34, 0x4f3131, 0x704346 } }

--- La façade percée d'une porte : mur, chambranle d'acier, tableaux, seuil et intérieur.
-- `light(k, m, Z)` ou nil : ombre portée sur le mur.
local function facade(q, o, shadowed)
	local f = EYE.f
	for y = -q.oy, q.h - q.oy - 1 do
		local m = (y + 0.5 - EYE.y) / f
		for x = -q.ox, 282 do
			local k = (x + 0.5 - EYE.x) / f
			local X, Y = k * o.D, m * o.D
			local c
			if X > o.xl and X < o.xr and Y > o.yt and Y < o.yf then
				local z, face = exit(o, k, m)
				local grain = noise(x / 6, y / 5) - 0.5
				if z < o.D + o.deep then
					local into = (z - o.D) / o.deep
					c = tone(REVEAL[face], 0.8 - into * 0.7 + grain * 0.35)
					if into < 0.08 then c = face == 'left' and 0x9b6352 or 0x0e0e16 end
				else
					-- la pièce : son plancher puis le mur du fond, sous la lampe violette
					local zf = m > 0 and o.yf / m or 1e9
					local back = o.D + 2.2
					if zf < back then
						local board = (k * zf * 5) % 1 < 0.08
						c = board and 0x0e0e16 or tone({ 0x140f19, 0x18171d, 0x21181e, 0x30271b, 0x433224 }, 0.95 - (zf - o.D) / 2 + grain * 0.3)
					else
						local lx, ly = k * back - (o.xl * o.s + 22) / EYE.f * back, m * back - (o.yt + 0.45) -- visible près du montant gauche
						local glow = max(0, 1 - sqrt(lx * lx + ly * ly) / 1.3)
						c = tone(INSIDE, glow * 0.45 + grain * 0.1 - 0.08)
						-- un escalier monte vers la droite, ses nez de marche prennent la lampe
						local bx, by = k * back - o.xl, o.yf - m * back
						local step = floor(bx / 0.24)
						local top = 0.2 * (step + 1)
						if by < top then
							c = top - by < 0.035 and tone({ 0x3b2d34, 0x4f3131, 0x704346 }, 0.3 + glow) or by % 0.2 < 0.02 and 0x0a080d or 0x140f19
						end
						-- l'ampoule
						local d = lx * lx + ly * ly
						if d < 0.0022 then c = 0xfff0d2 elseif d < 0.007 then c = 0xebc28a elseif d < 0.018 and (x + y) % 2 == 0 then c = 0x8b5457 end
						if abs(lx) < 0.012 and ly < -0.08 then c = 0x0a080d end
					end
				end
			else
				if Y > o.yf then
					-- le trottoir mouillé, au pied du mur
					c = tone({ 0x18171d, 0x21181e, 0x2c1e23, 0x3a2727, 0x4d312c }, 0.45 + (noise(x / 9, y / 1.6) - 0.5) * 0.7 + (x - 120) / 600)
				else
					c = parpaing(x, y, (shadowed and shadowed(X, Y) and 0.14 + 0.1 * noise(x / 5, y / 4) or 0) + (Y > o.yf - 0.05 and 0.3 or 0))
				end
				-- l'angle du bâtiment : son arête prend la lampe
				if x > 278 and Y <= o.yf then c = x == 282 and 0x0e0e16 or parpaing(x, y, -0.22) end
				-- chambranle : deux arêtes, la claire côté rue, et son ombre sur le mur
				local ex = max((o.xl - X) * o.s, (X - o.xr) * o.s, 0)
				local ey = max((o.yt - Y) * o.s, 0)
				local e = max(ex, ey)
				if e < 9 and Y <= o.yf and X > o.xl - 9 / o.s and X < o.xr + 9 / o.s and Y > o.yt - 9 / o.s then
					local grain = noise(x / 3, y / 9) - 0.5
					c = e < 1.2 and 0x0e0e16 or e < 3 and (X > o.xr and 0x9b877d or 0x6b7071) or tone(STEEL, (X > o.xr and 0.6 or 0.42) + grain * 0.25)
					if e > 7.8 then c = 0x0e0e16 end
					if e > 4 and e < 6 and (y + floor(x / 1)) % 41 < 3 then c = 0x9b877d end
				end
			end
			-- le seuil de béton : une marche, son dessus vu d'en haut puis sa face
			local zt = m > 0 and o.yf / m or 1e9
			if zt > o.D - 0.22 and zt <= o.D and k * zt > o.xl - 0.1 and k * zt < o.xr + 0.1 then
				c = tone({ 0x484a52, 0x5a5050, 0x6a6461, 0x847b70 }, 0.3 + (k * zt - o.xl) / (o.xr - o.xl) * 0.55 + (noise(x / 4, y / 2) - 0.5) * 0.3)
				if zt < o.D - 0.19 then c = 0xab9a81 end
			else
				local zn = o.D - 0.22
				if m * zn > o.yf and m * zn < o.yf + 0.09 and k * zn > o.xl - 0.1 and k * zn < o.xr + 0.1 then
					c = tone({ 0x21181e, 0x2a2730, 0x3b2d34 }, 0.5 + (noise(x / 4, y / 2) - 0.5) * 0.5)
					if m * zn > o.yf + 0.075 then c = 0x0e0e16 end
				end
			end
			if c then dot(q, x, y, c) end
		end
	end
end

local function drawSean(q, sean)
	for y = 0, sean.h - 1 do
		for x = 0, sean.w - 1 do
			local c = sean[y * sean.w + x]
			if c >= 0 then
				local up, left, right = get(sean, x, y - 1), get(sean, x - 1, y), get(sean, x + 1, y)
				if x < 36 and x > 0 and y > 40 and y < 90 and up < 0 then c = 0x624961 -- la lampe violette, derrière lui
				elseif x < 40 and x > 0 and y < 60 and left < 0 then c = 0x4a2f4a
				elseif y > 100 and x < sean.w - 1 and right < 0 then c = noise(x / 3, y / 7) > 0.42 and 0x9b6352 or 0x704346 -- la rue
				elseif y > 215 and x > 0 and left < 0 then c = 0x573e33
				elseif y > 160 and x < 92 then c = HIP[c] or c end
				dot(q, 212 + x, 99 + y, c)
			end
		end
	end
end

-- La porte ouverte sur la rue, devant Sean : son battant cache le côté gauche que le tableau
-- du jeu coupe net. Trois façons de le cacher ; le visage et l'arme restent dégagés.
-- `opening` : voir plus haut ; `hinge` : montant des gonds ; `angle` : 0 = vers la droite,
-- -90 = droit sur nous ; `width` en mètres.
local AJAR = {
	{ opening = { 146, 264, 84, 378, 130, 0.42 }, hinge = 'xl', angle = -56, width = 0.98 }, -- entrebâillée : le dos seul
	{ opening = { 112, 264, 84, 378, 130, 0.42 }, hinge = 'xl', angle = -42, width = 1.2 },  -- grande porte, battant bien visible
	{ opening = { 100, 232, 84, 378, 130, 0.42 }, hinge = 'xr', angle = -118, width = 0.95 }, -- gonds côté Sean, embrasure ouverte
}

local function ajar(q, sean, way)
	local o = opening(unpack(way.opening))
	local door = hung(o, o[way.hinge], o.D - 0.02, way.angle, way.width)
	-- la lampe de la rue vient de la droite et de devant : l'ombre du battant part à gauche
	local lx, ly = -0.55, 0.3
	facade(q, o, function(X, Y)
		local s = ((X - door.hx) * door.dz - (o.D - door.hz) * door.dx) / (lx * door.dz - door.dx)
		if s <= 0 then return end
		local t = (X - s * lx - door.hx) / door.dx
		local v = (Y - s * ly - o.yt) / (o.yf - o.yt)
		return t >= 0 and t <= door.w * 1.04 and v >= 0 and v <= 1
	end)
	drawSean(q, sean)
	paintLeaf(q, door, true)
end

function painter.leave(p, piece)
	local h = p.h
	local sean = piece('art_mainmenu_sean')

	-- 1. les infectés, du plus loin au plus proche
	for _, one in ipairs(CROWD) do
		walker(p, one, (one[2] - 226) / 0.65, WALKERS[one[3]], one[4], { 440, 150 })
	end
	local q = canvas(p)
	widen(q, p)
	street(q)

	-- 2. la porte : une autre perspective, ou l'actuelle
	if AJAR[painter.DOOR] then
		ajar(q, sean, AJAR[painter.DOOR])
		return q
	end

	-- 2. la façade, l'embrasure et la lumière de la planque
	for y = -q.oy, h - 1 do
		for x = -q.ox, 270 do
			local c
			local grain = noise(x / 24, y / 7) * 0.7 + noise(x / 9 + 9, y / 2.4) * 0.3 - 0.5
			if x >= HINGE and x < 262 and y >= 62 then
				-- intérieur : la lampe violette de la planque
				c = tone(INSIDE, 0.52 - abs(y - 118) / 190 - (x - HINGE) / 150 + grain * 0.5)
			elseif x >= HINGE - 4 and y >= 50 and x < 270 and (y < 62 or x >= 262) then
				c = tone(STEEL, (y == 61 or x == 262) and 0.1 or (y < 52 or x > 268) and 0.62 or 0.36 + grain * 0.3)
			elseif x < 236 + (y > -90 and y < 50 and floor((noise(x / 9, y / 4) - 0.5) * 16) or 0) then
				c = tone(WALL, 0.36 + grain * 0.8 + (max(x, 0) - 90) / 700 - max(0, y - 250) / 600)
				-- parpaings : des joints à peine marqués
				local row = floor((y + 97) / 23)
				if ((y + 97) % 23 == 0 or (x + row % 2 * 21) % 42 == 0) and noise(x / 6, y / 6) > 0.36 then c = 0x18171d end
			end
			if c then dot(q, x, y, c) end
		end
	end

	-- 3. Sean
	drawSean(q, sean)

	-- 4. le battant, ouvert vers nous
	for x = FREE - 7, HINGE do
		local u = (x - FREE) / (HINGE - FREE)
		local top, bottom = span(u)
		for y = floor(top), h - 1 do
			local v = (y - top) / (bottom - top)
			local grain = noise(x / 5, y / 26) * 0.6 + noise(x / 11 + 5, y / 5) * 0.4 - 0.5
			local c
			if u < 0 then -- chant du battant
				c = tone(STEEL, x == FREE - 7 and 0.15 or 0.5 + grain * 0.4)
			else
				c = leaf(u, v, x, y, grain)
			end
			if c then dot(q, x, y, c) end
		end
	end
	-- gonds
	for _, y0 in ipairs({ 92, 196, 318 }) do
		for y = y0, y0 + 17 do
			for x = HINGE - 3, HINGE + 4 do
				dot(q, x, y, (x == HINGE + 4 or y == y0 + 17) and 0x0e0e16 or x < HINGE and 0x7c8282 or x < HINGE + 2 and 0x5a5e60 or 0x363d44)
			end
		end
	end
	return q
end

-- ======================================================================= MENU
--- Teinte d'un pixel déplacée hors des bleus et des rouges, que l'interface verte du mode
-- zombie (scripts/ui_tint.lua) repeindrait : sa luminosité et sa saturation restent. Les
-- rouges (peau, lampe) vont à l'orangé, les bleus au vert sombre.
local function spare(c)
	local r, g, b = floor(c / 65536), floor(c / 256) % 256, c % 256
	local v, low = max(r, g, b), min(r, g, b)
	local d = v - low
	if d == 0 then return c end
	local h = (v == r and (g - b) / d % 6 or v == g and (b - r) / d + 2 or (r - g) / d + 4) * 60
	if h >= 159 and h <= 286 then h = 150
	elseif h >= 285 or h <= 19 then h = 22
	else return c end
	local function channel(n)
		local k = (n + h / 60) % 6
		return floor(v - d * max(0, min(1, k, 4 - k)) + 0.5)
	end
	return channel(5) * 65536 + channel(3) * 256 + channel(1)
end

function painter.menu(p, piece)
	p = painter.leave(p, piece)
	for i = 0, p.w * p.h - 1 do
		if p[i] >= 0 then p[i] = spare(p[i]) end
	end
	return p
end

-- ======================================================================= PLANQUE
local DARK = { 0x0a080d, 0x151328, 0x151328, 0x151328, 0x1b1727, 0x232036 }

--- La planque prolongée : le mur de parpaings dans l'ombre, une fenêtre condamnée qui laisse
-- passer la lueur des incendies, une étagère de vivres.
function painter.den(p)
	local q = canvas(p)
	for y = -q.oy, p.h - 1 do
		for x = -q.ox, q.w - q.ox - 1 do
			if get(p, x, y) < 0 then
				local far = max(0, sqrt(((x - 320) / 470) ^ 2 + ((y - 170) / 330) ^ 2) - 0.72)
				local c = tone(DARK, 0.56 + (noise(x / 14, y / 9) - 0.5) * 0.55 - far * 0.9)
				local row = floor((y + 200) / 21)
				if ((y + 200) % 21 == 0 or (x + 200 + row % 2 * 20) % 40 == 0) and noise(x / 8, y / 8) > 0.34 then c = 0x0a080d end
				dot(q, x, y, c)
			end
		end
	end
	-- la fenêtre condamnée
	for y = 8, 74 do
		for x = 8, 82 do
			local c
			if x < 12 or x > 78 or y < 12 or y > 70 then c = (x == 8 or y == 8) and 0x57505e or 0x232036
			else
				c = tone({ 0x0a080d, 0x161018, 0x25171e, 0x351212, 0x561712, 0x752a21 }, (y - 12) / 70 + (noise(x / 11, y / 5) - 0.5) * 0.5)
				if abs(x - 45) < 2 then c = 0x232036 end
			end
			dot(q, x, y, c)
		end
	end
	for n, board in ipairs({ { 3, 24, 88, 15 }, { 4, 42, 87, 48 }, { 2, 68, 86, 57 } }) do
		for x = board[1], board[3] do
			local mid = floor(board[2] + (board[4] - board[2]) * (x - board[1]) / (board[3] - board[1]))
			for y = mid - 5, mid + 5 do
				local c = tone(WOOD, 0.42 + (noise(x / 14 + n * 5, y / 1.4) - 0.5) * 0.5)
				if y == mid - 5 then c = 0x815a54 elseif y == mid + 5 then c = 0x0a080d end
				if (x - board[1] == 6 or board[3] - x == 6) and abs(y - mid) < 2 then c = 0xa2aaad end
				dot(q, x, y, c)
			end
		end
	end
	-- l'étagère de vivres
	local tins = { 0x5a5e60, 0x6d553f, 0x484a52, 0x573e33 }
	for n = 0, 4 do
		local x0, tall = 562 + n * 14, 14 + (n * 7) % 9
		for y = 92 - tall, 91 do
			for x = x0, x0 + 9 do
				local c = tins[n % 4 + 1]
				if x == x0 + 9 or y == 92 - tall then c = 0x0a080d elseif x == x0 + 1 then c = 0x8e8f80
				elseif y > 98 - tall and y < 104 - tall then c = 0xab9a81 end
				dot(q, x, y, c)
			end
		end
	end
	for x = 554, 638 do
		for y = 92, 97 do dot(q, x, y, y == 92 and 0x815a54 or y > 95 and 0x0a080d or 0x433224) end
		if x == 562 or x == 630 then for y = 98, 108 do dot(q, x, y, 0x21181e) dot(q, x + 1, y, 0x0a080d) end end
	end
	return q
end

function painter.home(p, piece)
	local w = p.w
	-- le bureau est le même dans les deux tableaux : le fusil et les munitions s'y reposent au pixel près
	local armed = piece('art_hideout_2_alpha')
	for y = 236, 363 do
		-- bord gauche de l'ordinateur : les chargeurs passent dessous
		local edge = y < 262 and 226 or y < 278 and 226 + floor((y - 262) * 1.07) or 244
		for x = 50, y < 286 and edge or 97 do p[y * w + x] = armed[y * w + x] end
	end
	-- trois semaines comptées à la craie : quatre paquets de cinq et un jour
	sow(21)
	local function chalk(x, y)
		if chance() < 0.9 then put(p, x, y, chance() < 0.6 and 0x847b70 or 0x6a6461) end
		if chance() < 0.5 then put(p, x + 1, y, 0x57505e) end
	end
	for day = 0, 20 do
		local pack, n = floor(day / 5), day % 5
		local x = 100 + pack % 3 * 25 + random(0, 1)
		local y = 124 + floor(pack / 3) * 24 + random(0, 2)
		if n < 4 then stroke(x + n * 4, y, x + n * 4 + random(-1, 1), y + 14 + random(0, 2), chalk)
		else stroke(x - 3, y + 12, x + 15, y + 3, chalk) end
	end
	return painter.den(p)
end

-- ======================================================================= MORSURE
local SKIN = { [0xd4a590] = 1, [0xad7070] = 0.8, [0x79505c] = 0.6, [0x543b4b] = 0.4, [0x352337] = 0.2, [0x181426] = 0 }
local SICK = { [0xd4a590] = 0xad7070, [0xad7070] = 0x79505c, [0x79505c] = 0x543b4b, [0x543b4b] = 0x352337 }
local LINEN = { 0x443a48, 0x5a5050, 0x6a6461, 0x847b70, 0xab9a81, 0xc7b097, 0xdbc4ae, 0xe6d9c6 }
local VEINS = {
	{ { 181, 188 }, { 182, 176 }, { 175, 163 }, { 166, 152 }, { 157, 141 }, { 146, 131 } },
	{ { 186, 188 }, { 184, 172 }, { 178, 156 }, { 169, 145 }, { 160, 137 }, { 151, 130 } },
	{ { 176, 188 }, { 173, 178 } }, { { 180, 220 }, { 176, 230 }, { 168, 238 } }, { { 176, 220 }, { 172, 229 }, { 158, 232 } },
	{ { 175, 163 }, { 165, 160 }, { 157, 153 }, { 150, 143 } }, { { 181, 155 }, { 176, 148 }, { 167, 136 } }, { { 166, 152 }, { 158, 153 } },
}

--- Les tours de tissu sur le bras de Steve (art_hideout_alpha). `wounded` : la tache de sang.
local function bandage(p, skin, wounded)
	local w = p.w
	for y = 180, 226 do
		local left, right
		for x = 162, 191 do
			if skin[y * w + x] then left = left or x right = x end
		end
		if left then
			for x = left - 1, right + 1 do
				local s = y + 0.34 * (x - 176)
				if s > 189 and s < 219 then
					local u = (x - left) / (right - left)
					local fold = (s + noise(x / 7, y / 9) * 2.4) % 6.2
					local t = 0.12 + u * 0.72 + (noise(x / 5, y / 2) - 0.5) * 0.22 + (fold < 1.1 and -0.3 or fold < 2.4 and 0.12 or 0)
					local c = tone(LINEN, max(0, t))
					if wounded then
						local dx, dy = (x - 179) / 7.5, (y - 205) / 9.5
						local wound = sqrt(dx * dx + dy * dy) + (noise(x / 2.4, y / 2.4) - 0.5) * 0.7
						if wound < 0.42 then c = 0x1a0609 elseif wound < 0.72 then c = 0x511018 elseif wound < 1 then c = fold < 1.1 and 0x511018 or 0x740c0c end
					end
					p[y * w + x] = c
				end
			end
		end
	end
end

local function armSkin(p)
	local skin = {}
	for y = 124, 262 do
		for x = 134, 191 do
			local c = p[y * p.w + x]
			if SKIN[c] then skin[y * p.w + x] = c end
		end
	end
	return skin
end

function painter.bite(p)
	local w = p.w
	local skin = armSkin(p)
	-- la peau grisée autour de la morsure
	for i, c in pairs(skin) do
		local x, y = i % w, floor(i / w)
		if x > 160 and abs(y - 204) + (noise(x / 4, y / 3) - 0.5) * 22 < 34 then p[i] = SICK[c] or c end
	end
	-- les veines noires qui remontent vers l'épaule
	sow(4)
	local function vein(x, y, thick)
		local i = y * w + x
		if skin[i] then p[i] = 0x0a080d end
		for _, j in ipairs({ i - 1, i + 1 }) do
			if skin[j] and p[j] ~= 0x0a080d then p[j] = thick and 0x161018 or SICK[p[j]] or p[j] end
		end
	end
	for _, path in ipairs(VEINS) do
		for k = 1, #path - 1 do
			local a, b = path[k], path[k + 1]
			local mx, my = (a[1] + b[1]) / 2 + random(-3, 3), (a[2] + b[2]) / 2 + random(-2, 2)
			stroke(a[1], a[2], mx, my, function(x, y) vein(x, y, k < 3) end)
			stroke(mx, my, b[1], b[2], function(x, y) vein(x, y, k < 3) end)
			for _ = 1, 2 do -- ramifications
				local ox, oy = mx, my
				local dx = random(0, 1) * 2 - 1
				for _ = 1, random(4, 9) do
					ox, oy = ox + dx * random(0, 1), oy - random(0, 1)
					vein(floor(ox), floor(oy))
				end
			end
		end
	end
	-- le bandage : tours de tissu dans les tons des feuilles punaisées
	bandage(p, skin, true)
	stroke(183, 212, 181, 232, function(x, y, t) -- le sang coule sous le bandage
		if y > 211 and (t < 0.8 or y % 2 == 0) then put(p, x, y, 0x740c0c) put(p, x + 1, y, 0x511018) end
	end)
	return painter.den(p)
end

-- ======================================================================= FIN : LE MATIN
-- un rai de soleil sur le mur de la planque : chaque ton du mur a son ton chaud
local SUN = { [0x1b1727] = 0x2c1d1e, [0x232036] = 0x3a2727, [0x352e42] = 0x4d312c, [0x423641] = 0x613f31, [0x443a48] = 0x6d553f,
	[0x5a5050] = 0x9b6352, [0x57505e] = 0x815a54, [0x6a6461] = 0xab9a81, [0x847b70] = 0xc7b097, [0x8a7d72] = 0xc7b097,
	[0x8e8f80] = 0xdabfa7, [0xab9a81] = 0xdabfa7, [0xc7b097] = 0xe6d9c6, [0xdbc4ae] = 0xfff0d2 }

function painter.rest(p)
	local w = p.w
	for y = 40, 330 do
		for x = 60, 600 do
			local i = y * w + x
			-- ni Steve, ni Sean et sa chaise
			if SUN[p[i]] and not (x < 196 and y > 80) and not (x > 352 and x < 548 and y > 168) then
				-- deux carreaux d'une fenêtre haute, à droite, qui tombent en biais
				local s = x + 0.62 * y + (noise(x / 9, y / 9) - 0.5) * 12
				if (s > 346 and s < 402) or (s > 416 and s < 462) then p[i] = SUN[p[i]] end
			end
		end
	end
	bandage(p, armSkin(p), false) -- un pansement propre : ni sang, ni veines noires
	-- la seringue vide, posée devant l'ordinateur
	for x = 268, 292 do
		put(p, x, 282, x < 272 and 0xa2aaad or x > 286 and 0x7c8282 or 0xe6d9c6)
		put(p, x, 283, x < 272 and 0x5a5e60 or x > 286 and 0x363d44 or 0x8e8f80)
		put(p, x, 284, 0x1f1b20)
	end
	for y = 280, 285 do put(p, 272, y, 0x7c8282) put(p, 293, y, 0x363d44) end
	stroke(261, 282, 267, 282, function(x, y) put(p, x, y, 0xa2aaad) end)
	return painter.den(p)
end

-- ======================================================================= FIN : L'AUBE
local DAWN_SKY = { 0x383445, 0x443a48, 0x624961, 0x624961, 0x704346, 0x8b5457, 0x9b6352, 0xc97d52, 0xc97d52, 0xdd9d69, 0xdd9d69, 0xebc28a, 0xebc28a, 0xfff0d2 }
local DAWN_TOWN = { 0x2c1e23, 0x3b2d34, 0x4a2f4a, 0x624961, 0x704346, 0x8b5457, 0x9b6352, 0xc97d52, 0xdd9d69, 0xebc28a }
local DAWN_FRAME = { [0x757663] = 0x9b6352, [0x406264] = 0x4f3131, [0x85a399] = 0xc97d52, [0x212626] = 0x21181e, [0x140f19] = 0x140f19,
	[0x708093] = 0x704346, [0x3b5263] = 0x4a2f4a, [0x213641] = 0x2c1d1e, [0x212833] = 0x21181e, [0x27414c] = 0x3a2727, [0x2f4d54] = 0x3b2d34,
	[0x687868] = 0x815a54 }
local DAWN_FLOOR = { 0x140f19, 0x1a0d0f, 0x2c1d1e, 0x3a2727, 0x4d312c, 0x573e33, 0x6d553f, 0x815a54, 0x9b6352 }
local SUNRISE = { x = 470, y = 168 } -- le soleil, dans la vitre à droite des deux hommes

--- Un hélicoptère au loin, vu de côté, nez à gauche.
local function chopper(p, kind, cx, cy, k)
	local function dab(x, y, c)
		local X, Y = floor(cx + x * k + 0.5), floor(cy + y * k + 0.5)
		if kind[Y * p.w + X] then put(p, X, Y, c or 0x21181e) end
	end
	for y = -5, 5, 0.5 do
		for x = -10, 8, 0.5 do
			if (x + 1) ^ 2 / 81 + y * y / 25 < 1 then dab(x, y, y < -1 and x < -4 and 0x704346 or nil) end
		end
	end
	for x = 6, 27, 0.5 do dab(x, -1) if x < 20 then dab(x, 0) end end  -- poutre de queue
	for y = -6, 3, 0.5 do dab(27, y) end                               -- rotor de queue
	for x = -20, 19, 0.5 do dab(x, -8) end                             -- rotor
	for y = -7, -5, 0.5 do dab(-1, y) end
	for x = -8, 5, 0.5 do dab(x, 8) end                                -- patins
	for y = 5, 7, 0.5 do dab(-5, y) dab(2, y) end
end

--- Steve debout (art_ending_bad) : tête nue, un pansement propre au bras.
local function steve(p, piece, dx)
	local bad = piece('art_ending_bad')
	local w = bad.w
	local body = {}
	for y = 96, 299 do
		for x = 196, 254 do
			local c = bad[y * w + x]
			local back
			if y >= 236 and y < 262 then
				-- le seuil court d'un bord à l'autre : ce qui n'est pas lui, à sa hauteur, est Steve
				back = c == bad[y * w + 150] or c == bad[y * w + 190]
			elseif y < 236 then
				back = SKY[c] or TOWN[c] or c == 0x757663 or c == 0x406264
			else
				back = c == 0x406264 or c == 0x2f4d54 or c == 0x27414c or c == 0x213641 or y > 293 and c == 0x212833
			end
			if c >= 0 and not back then body[y * w + x] = c end
		end
	end
	-- son reflet sur le sol ciré, comme celui de Sean
	for i in pairs(body) do
		local x, y = i % w, floor(i / w)
		local ry = 594 - y
		if y > 232 and ry > 297 and ry < 372 and noise(x / 6, ry / 2) > 0.18 + (ry - 297) / 170 then put(p, x + dx, ry, 0x1a0d0f) end
	end
	for i, c in pairs(body) do
		local x, y = i % w, floor(i / w)
		-- la cagoule tombe : cheveux courts, puis le visage de profil
		if y < 128 and x > 214 and x < 250 then
			if y < 106 or x < 230 - floor((y - 106) / 5) then c = noise(x / 2, y / 2) > 0.55 and 0x30271b or 0x21181e
			else
				c = (x > 238 or y > 122) and 0x815a54 or 0x9b6352
				if y == 111 and x > 235 and x < 240 then c = 0x21181e end  -- sourcil
				if y == 113 and x == 237 then c = 0x140f19 end             -- œil
				if y > 118 and noise(x / 1.3, y / 1.3) > 0.55 then c = 0x573e33 end -- barbe de trois jours
			end
		end
		-- le pansement, en travers du biceps
		local s = y + 0.3 * (x - 216)
		if x > 207 and x < 229 and s > 143 and s < 156 and (bad[i] == c) and (function()
			local r, g = floor(c / 65536), floor(c / 256) % 256
			return r > 80 and r > g + 12
		end)() then
			c = tone(LINEN, 0.45 + (x - 207) / 40 - (floor(s) % 4 == 0 and 0.25 or 0))
		end
		-- liseré du soleil, du côté de la vitre éclairée
		if not body[i + 1] and y < 230 and x > 212 then c = 0xc97d52 end
		put(p, x + dx, y, y > 230 and DAWN_FRAME[c] or c)
	end
end

function painter.dawn(p, piece)
	local w, h = p.w, p.h
	emptyOffice(p)
	local kind = outside(p)
	-- Sean : hors des vitres, pour que le soleil ne le repeigne pas
	local out = {}
	for y = 0, 240 do
		for x = 0, w - 1 do
			local i = y * w + x
			local dx, dy = x - SUNRISE.x, (y - SUNRISE.y) * 1.5
			local d = sqrt(dx * dx + dy * dy)
			local glow = max(0, 1 - d / 210)
			if kind[i] == 1 then
				local t = 0.08 + 0.66 * (y / 190) ^ 1.5 + 0.34 * glow * glow + (noise(x / 26, y / 2.6) - 0.5) * 0.09
				if p[i] == 0xc9bbb1 then t = t + 0.16 elseif p[i] == 0xa4acae then t = t - 0.08 end
				out[i] = d < 22 and 0xfff0d2 or d < 28 and 0xebc28a or tone(DAWN_SKY, t)
			elseif kind[i] == 2 then
				local lit = TOWN[p[i]]
				out[i] = tone(DAWN_TOWN, lit * (0.42 + 0.5 * glow) + 0.08 + (y < 215 and 0.06 or 0))
			end
		end
	end
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = y * w + x
			local c = p[i]
			if out[i] then p[i] = out[i]
			elseif c >= 0 and not (x > 207 and x < 281 and y > 97 and y < 300 and not DAWN_FRAME[c]) then
				if y > 248 and FLOOR[c] then
					local beam = max(0, 1 - abs(x - SUNRISE.x - (x - 340) * (y - 250) / 420) / (38 + (y - 250) * 0.5))
					p[i] = tone(DAWN_FLOOR, FLOOR[c] * 0.55 + 0.04 + 0.42 * beam * (1 - (y - 250) / 190) + (noise(x / 9, y / 1.6) - 0.5) * 0.07)
				else
					p[i] = DAWN_FRAME[c] or c
				end
			end
		end
	end
	-- les secours
	chopper(p, kind, 372, 64, 1.4)
	chopper(p, kind, 562, 102, 0.9)
	chopper(p, kind, 640, 80, 0.55)
	steve(p, piece, -52)
	return painter.bay(p, DAWN_BAY)
end

-- ---------------------------------------------------------------------------
-- Des planches du jeu à l'écran
-- ---------------------------------------------------------------------------
-- Tableaux du jeu utilisés : planche, taille et somme de contrôle attendues.
local SOURCES = {
	art_ending_bad = { sheet = 'bs_cutscene_art', w = 698, h = 383, sum = 2113910692 },
	art_ending_worst = { sheet = 'bs_cutscene_art', w = 698, h = 383, sum = 1271431064 },
	art_hideout_alpha = { sheet = 'bs_cutscene_art', w = 640, h = 364, sum = 2011093115 },
	art_hideout_2_alpha = { sheet = 'bs_cutscene_art', w = 640, h = 364, sum = 532697887 },
	art_hideout_3_alpha = { sheet = 'bs_cutscene_art', w = 640, h = 364, sum = 2062299279 },
	art_mainmenu_bg = { sheet = 'bs_main_menu', w = 678, h = 396, sum = 292539883 },
	art_mainmenu_sean = { sheet = 'bs_main_menu', w = 128, h = 302, sum = 757162761 },
}
-- Autour du tableau, la couleur de ses bords. `textRight` : le texte du récit à droite, pour
-- ne pas couvrir Sean et son arme (champ alignTextToRight de narration_background.lua:157).
local HIDEOUT = { 15, 20, 27 } -- celle de la campagne (campaigns/intravenous_2_narration.lua)
painter.PAGES = {
	ds_story_city = { from = 'art_ending_worst', paint = painter.city, background = { 10, 8, 13 } },
	ds_story_home = { from = 'art_hideout_3_alpha', paint = painter.home, background = HIDEOUT },
	ds_story_bite = { from = 'art_hideout_alpha', paint = painter.bite, background = HIDEOUT },
	ds_story_leave = { from = 'art_mainmenu_bg', paint = painter.leave, background = { 7, 27, 34 }, textRight = true },
	-- le fond du menu principal en mode zombie (scripts/zombie_menu.lua) : il reste en mémoire
	-- quand le récit rend les siennes
	ds_menu_zombie = { from = 'art_mainmenu_bg', paint = painter.menu, background = { 9, 26, 20 }, keep = true },
	-- la fin heureuse (scripts/ending.lua)
	ds_end_rest = { from = 'art_hideout_alpha', paint = painter.rest, background = HIDEOUT },
	ds_end_dawn = { from = 'art_ending_worst', paint = painter.dawn, background = { 20, 15, 25 }, textRight = true },
}

--- Peint une image. Aucun appel au jeu : sert aussi aux aperçus.
-- @param api love ; @param quads nom -> { x, y, w, h } ; @param sheets planches déjà lues,
-- complétées ici, à fermer par l'appelant. @return largeur, hauteur, octets RVBA
function painter.paint(api, quads, sheets, image)
	local function piece(name)
		local want, q = SOURCES[name], quads[name]
		if not q or q.w ~= want.w or q.h ~= want.h then error(name .. ' : absent ou de taille inattendue', 0) end
		sheets[want.sheet] = sheets[want.sheet] or pixels.gameSheet(api, want.sheet)
		local p, sum = decode(pixels.crop(api, sheets[want.sheet], q.x, q.y, q.w, q.h))
		if sum ~= want.sum then error(name .. ' : modifié par le jeu (somme ' .. sum .. ')', 0) end
		return p
	end
	local page = painter.PAGES[image]
	local p = page.paint(piece(page.from), piece)
	return p.w, p.h, encode(p)
end

local loaded = {} -- images données au jeu : nom -> Image

--- Donne à l'interface du jeu une image peinte, sous le nom `name`.
local function register(name, w, h, bytes)
	local data = pixels.toData(love, w, h, bytes)
	local image = cache.newImage(data, 'linear', 'nearest')
	loaded[name] = image
	cache.cachedTextures[data], cache.cachedTextures[name] = nil, image
	cache.texturePaths[image], cache.texturePathsByID[cache.getImageID(image)] = name, name
	cache.cachedTexturesList[#cache.cachedTexturesList] = nil
	data:release()
	quadLoader:load(name, name, 0, 0, w, h)
end

--- Peint les images du récit. Celle qui échoue manque seule.
function painter.load(story)
	local sheets, started = {}, love.timer.getTime()
	for _, line in ipairs(story) do
		if painter.PAGES[line.image] and not loaded[line.image] then
			local ok, err = pcall(function() register(line.image, painter.paint(love, quadLoader.allQuads, sheets, line.image)) end)
			if not ok then log.write('[tableaux] ' .. line.image .. ' ERREUR : ' .. tostring(err)) end
		end
	end
	for _, sheet in pairs(sheets) do pixels.close(sheet) end
	log.write(('[tableaux] peints en %.2f s'):format(love.timer.getTime() - started))
end

--- Rend la mémoire. À n'appeler qu'une fois l'écran détruit : il relit ses images à chaque tracé.
function painter.forget()
	for name, image in pairs(loaded) do
		if not (painter.PAGES[name] and painter.PAGES[name].keep) then
			loaded[name] = nil
			local ok, err = pcall(function()
				local quad = quadLoader.allQuads[name]
				if quad then quadLoader.allQuads[name], quadLoader.allQuadsByObjects[quad.quad] = nil, nil end
				cache.texturePathsByID[cache.getImageID(image)] = nil
				cache.removeImage(name)
				cache.texturePaths[image], cache.textureDimensions[image] = nil, nil
				image:release()
			end)
			if not ok then log.write('[tableaux] ' .. name .. ' ERREUR : ' .. tostring(err)) end
		end
	end
end

return painter
