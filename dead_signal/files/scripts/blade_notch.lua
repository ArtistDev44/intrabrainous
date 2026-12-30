-- DEAD SIGNAL — la lame ébréchée du katana, dessinée dans la main de Sean.
--
-- Les images sont celles du mod « Katana », lues chez le joueur et déjà habillées par
-- scripts/player_outfit.lua : rien n'en est copié. La lame s'y reconnaît à son acier gris, sa
-- garde à son rouge ; les brèches se placent à la même distance de la garde sur chaque image,
-- elles suivent donc le geste. La tenue qui déborde sur la lame (l'épaulière, sur la pointe) y est
-- effacée du même coup.
local pixels = require('scripts/pixels')

local blade_notch = {}

local floor, sqrt, abs = math.floor, math.sqrt, math.abs

-- Par état : brèches { place (part de la longueur, depuis la garde), demi-largeur en pixels },
-- pointe cassée, acier terni.
blade_notch.STAGES = {
	[0] = { notches = {}, tip = 1, dull = 1 },
	{ notches = { { 0.7, 0.8 } }, tip = 1, dull = 0.95 },
	{ notches = { { 0.45, 0.8 }, { 0.75, 1.3 } }, tip = 0.96, dull = 0.88 },
	{ notches = { { 0.34, 0.8 }, { 0.56, 1.6 }, { 0.78, 1.3 } }, tip = 0.88, dull = 0.8 },
}

local function steel(r, g, b, a)
	return a == 255 and r >= 100 and r <= 165 and abs(r - g) <= 3 and abs(g - b) <= 4
end

local function guard(r, g, b, a) return a == 255 and r >= 95 and g < 30 and b < 30 end

-- Le contour de la lame ; celui de Sean est violacé ou noir.
local function outline(r, g, b, a) return a == 255 and r >= 15 and r <= 26 and abs(r - g) <= 1 and abs(g - b) <= 3 end

--- La lame d'une image : garde, direction, longueur et cases d'acier. nil sans lame.
function blade_notch.find(piece)
	local gx, gy, n, cells = 0, 0, 0, {}
	for y = 0, piece.h - 1 do
		for x = 0, piece.w - 1 do
			local r, g, b, a = pixels.get(piece, x, y)
			if guard(r, g, b, a) then gx, gy, n = gx + x, gy + y, n + 1
			elseif steel(r, g, b, a) then cells[#cells + 1] = { x = x, y = y, r = r, g = g, b = b } end
		end
	end
	if n == 0 or #cells < 8 then return nil end
	gx, gy = gx / n, gy / n
	local tip, far = nil, 0
	for _, c in ipairs(cells) do
		local d = sqrt((c.x - gx) ^ 2 + (c.y - gy) ^ 2)
		if d > far then tip, far = c, d end
	end
	return { x = gx, y = gy, ux = (tip.x - gx) / far, uy = (tip.y - gy) / far, far = far, cells = cells }
end

--- @param piece l'image d'origine, @param painted la même habillée, en octets
-- @param stage 0 (neuve) à 3 @return les octets, lame comprise
function blade_notch.apply(piece, painted, stage)
	local look = blade_notch.STAGES[stage]
	local lame = look and blade_notch.find(piece)
	if not lame then return painted end
	local w, h, change = piece.w, piece.h, {}
	local none = pixels.pack(0, 0, 0, 0)
	-- le long de la lame, en pixels depuis la garde, puis l'écart à son axe (tranchant : positif)
	local function place(x, y)
		local dx, dy = x - lame.x, y - lame.y
		return dx * lame.ux + dy * lame.uy, dy * lame.ux - dx * lame.uy
	end
	local function bitten(along)
		for _, notch in ipairs(look.notches) do
			if abs(along - notch[1] * lame.far) <= notch[2] then return true end
		end
		return false
	end
	local cut = look.tip * lame.far + 0.5
	for _, c in ipairs(lame.cells) do
		local along = place(c.x, c.y)
		local shade = look.dull * (bitten(along) and 0.62 or 1)
		local warm = stage > 0 and 1 or 0
		change[c.y * w + c.x] = along > cut and none or pixels.pack(floor(c.r * shade),
			floor(c.g * shade * (1 - 0.03 * warm)), floor(c.b * shade * (1 - 0.08 * warm)), 255)
	end
	-- le contour : ouvert du côté du tranchant à chaque brèche, et parti avec la pointe
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local along, side = place(x, y)
			if not change[y * w + x] and along > 0.2 * lame.far and abs(side) <= 2.4
				and outline(pixels.get(piece, x, y)) then
				local open = stage > 0 and along > cut + 0.6 or side > 0 and bitten(along)
				change[y * w + x] = open and none or pixels.pack(pixels.get(piece, x, y))
			end
		end
	end
	local parts = {}
	for i = 0, w * h - 1 do parts[i + 1] = change[i] or painted:sub(i * 4 + 1, i * 4 + 4) end
	return table.concat(parts)
end

return blade_notch
