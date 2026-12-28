-- DEAD SIGNAL — peintre de la tenue du joueur.
--
-- Redessine une image du personnage à silhouette égale en survivant de l'épidémie :
-- tenue usée et rapiécée, sac à dos avec couverture roulée, protection de fortune à
-- l'épaule, bandage à un bras, visage couvert d'un foulard. La couverture roulée, très
-- claire, est le repère en vision nocturne : aucun infecté n'en porte.
-- Trois styles (painter.STYLES) ; painter.DEFAULT choisit celui du jeu.
-- Aucune image n'est livrée avec le mod : celles du jeu sont lues chez le joueur et
-- repeintes en mémoire. Fonction pure (octets -> octets), essayée hors du jeu par
-- tools/player_outfit.py.
local pixels = require('scripts/pixels')

local painter = {}
painter.DEFAULT = 'rodeur'
painter.ORDER = { 'rodeur', 'secouriste', 'ferrailleur' }

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local function rgb(r, g, b) return (r * 256 + g) * 256 + b end

-- Familles de couleurs du jeu : { couleur, nuance }, de la plus sombre (0) à la plus claire.
local SKIN = { { rgb(196, 158, 115), 3 }, { rgb(180, 118, 89), 2 }, { rgb(155, 71, 79), 1 }, { rgb(97, 44, 68), 0 },
	{ rgb(197, 136, 86), 2 }, { rgb(149, 103, 70), 1 }, { rgb(141, 64, 58), 1 }, { rgb(101, 42, 54), 0 } }
local HEAD = {
	sean = { { rgb(85, 51, 51), 1 }, { rgb(58, 36, 37), 0 }, { rgb(71, 46, 46), 0 }, { rgb(66, 36, 36), 0 } },
	steve = {},
	-- Steve tête nue (`plyhair_*`, prologues) : les cheveux tiennent lieu de couvre-chef.
	hair = { { rgb(121, 74, 42), 1 }, { rgb(45, 25, 21), 0 }, { rgb(77, 47, 35), 0 }, { rgb(163, 117, 82), 1 } },
}
local CAP = { { rgb(38, 113, 109), 0 }, { rgb(89, 171, 144), 1 } } -- Steve : bonnet et plis clairs
local CLOTH = { { rgb(25, 20, 28), 0 }, { rgb(35, 42, 64), 1 }, { rgb(55, 61, 84), 2 }, { rgb(75, 81, 115), 3 },
	{ rgb(117, 123, 150), 4 }, { rgb(86, 92, 120), 4 }, { rgb(40, 44, 60), 1 }, { rgb(30, 25, 33), 0 },
	{ rgb(19, 19, 22), 0 } }
local PANTS = { { rgb(30, 50, 60), 1 }, { rgb(44, 66, 103), 2 }, { rgb(16, 12, 24), 0 } }
local BOOTS = { { rgb(101, 71, 57), 1 }, { rgb(103, 67, 53), 1 }, { rgb(167, 107, 46), 2 }, { rgb(115, 58, 30), 0 },
	{ rgb(112, 50, 20), 0 } }
local SEAM = rgb(25, 20, 28)

-- Couleurs des styles, de la plus sombre à la plus claire (indice = nuance + 1).
local function colors(...)
	local list = { ... }
	for i, c in ipairs(list) do list[i] = rgb(c[1], c[2], c[3]) end
	return list
end

local painter_styles = {
	-- Rôdeur : bandana rouille, veste olive, couverture écrue, panneau routier à l'épaule.
	rodeur = {
		coat = colors({ 27, 26, 18 }, { 58, 60, 37 }, { 85, 87, 52 }, { 113, 112, 68 }, { 146, 140, 90 }),
		sleeve = colors({ 40, 40, 27 }, { 68, 68, 43 }, { 96, 94, 59 }, { 124, 118, 76 }),
		trouser = colors({ 27, 23, 19 }, { 66, 55, 41 }, { 94, 80, 58 }),
		boot = colors({ 18, 14, 12 }, { 48, 35, 26 }, { 82, 62, 44 }),
		glove = colors({ 24, 17, 13 }, { 56, 39, 27 }, { 86, 62, 42 }, { 112, 84, 58 }),
		head = colors({ 70, 24, 20 }, { 122, 40, 28 }, { 165, 59, 36 }, { 204, 88, 48 }),
		face = colors({ 82, 72, 56 }, { 138, 124, 96 }),
		lens = colors({ 110, 150, 150 }, { 190, 226, 216 }),
		roll = colors({ 132, 120, 92 }, { 196, 184, 148 }, { 238, 230, 196 }),
		pack = colors({ 38, 24, 16 }, { 84, 53, 31 }, { 124, 82, 46 }),
		pad = colors({ 116, 82, 20 }, { 222, 166, 36 }, { 250, 210, 84 }),
		bandage = colors({ 160, 148, 130 }, { 228, 221, 204 }),
		patch = rgb(142, 104, 62),
	},
	-- Secouriste : capuche gris-bleu, sac blanc à croix rouge, deux bras bandés.
	secouriste = {
		coat = colors({ 22, 28, 34 }, { 49, 62, 72 }, { 72, 90, 101 }, { 97, 118, 128 }, { 128, 148, 154 }),
		sleeve = colors({ 34, 42, 50 }, { 56, 70, 81 }, { 82, 100, 111 }, { 108, 128, 138 }),
		trouser = colors({ 19, 21, 25 }, { 45, 49, 57 }, { 67, 72, 82 }),
		boot = colors({ 14, 14, 15 }, { 33, 34, 37 }, { 60, 62, 66 }),
		glove = colors({ 26, 48, 62 }, { 48, 88, 108 }, { 74, 124, 144 }, { 104, 156, 172 }),
		head = colors({ 40, 50, 60 }, { 70, 86, 98 }, { 104, 124, 136 }, { 142, 160, 168 }),
		face = colors({ 150, 156, 160 }, { 222, 226, 224 }),
		lens = colors({ 40, 46, 52 }, { 90, 100, 108 }),
		roll = colors({ 150, 154, 150 }, { 212, 214, 206 }, { 246, 246, 238 }),
		pack = colors({ 130, 134, 132 }, { 200, 202, 196 }, { 232, 232, 224 }),
		pad = nil,
		bandage = colors({ 166, 160, 148 }, { 236, 232, 220 }),
		bothArms = true, cross = rgb(204, 36, 40),
		patch = rgb(150, 160, 164),
	},
	-- Ferrailleur : casque de chantier orange, deux épaulières en tôle, sac ficelé.
	ferrailleur = {
		coat = colors({ 24, 19, 18 }, { 56, 42, 37 }, { 82, 61, 51 }, { 108, 82, 66 }, { 138, 108, 86 }),
		sleeve = colors({ 36, 29, 26 }, { 62, 48, 41 }, { 88, 69, 57 }, { 114, 92, 75 }),
		trouser = colors({ 19, 19, 20 }, { 44, 45, 48 }, { 68, 70, 74 }),
		boot = colors({ 16, 14, 13 }, { 38, 31, 26 }, { 64, 53, 42 }),
		glove = colors({ 17, 15, 15 }, { 36, 31, 29 }, { 57, 49, 44 }, { 78, 68, 60 }),
		head = colors({ 120, 54, 10 }, { 186, 92, 14 }, { 234, 128, 22 }, { 255, 176, 60 }),
		face = colors({ 30, 31, 33 }, { 60, 62, 66 }),
		lens = colors({ 214, 126, 34 }, { 250, 192, 92 }),
		roll = colors({ 70, 78, 80 }, { 118, 130, 132 }, { 176, 188, 186 }),
		pack = colors({ 27, 36, 28 }, { 55, 72, 53 }, { 82, 104, 76 }),
		pad = colors({ 74, 81, 84 }, { 142, 150, 148 }, { 200, 206, 198 }),
		bandage = colors({ 118, 111, 95 }, { 172, 164, 140 }),
		bothPads = true,
		patch = rgb(156, 150, 130),
	},
}
local SHADOW = rgb(20, 16, 14)
painter.STYLES = painter_styles

-- Mêmes teintes que le bois de ces armes : on n'y touche pas aux bottes.
local WOODEN = { '_870_', '_auto5_', '_ak_', '_sawedoff_', '_katana_' }

local HEADGEAR, BODY, FLESH, LEGS, SHOE = 1, 2, 3, 4, 5

local function shades(list)
	local map = {}
	for _, entry in ipairs(list) do map[entry[1]] = entry[2] end
	return map
end
local skin, cap, cloth, pants, boots = shades(SKIN), shades(CAP), shades(CLOTH), shades(PANTS), shades(BOOTS)

-- Quelques images du jeu dérivent d'un cran : on ramène à la référence, à 4 près.
local references, nearest = {}, {}
for _, kind in ipairs({ 'sean', 'steve', 'hair' }) do
	local list, exact = {}, {}
	for _, family in ipairs({ SKIN, HEAD[kind], CLOTH, PANTS, BOOTS, CAP }) do
		for _, entry in ipairs(family) do
			list[#list + 1] = entry[1]
			exact[entry[1]] = entry[1]
		end
	end
	references[kind], nearest[kind] = list, exact
end

local function reference(color, kind)
	local known = nearest[kind][color]
	if known then return known end
	local r, g, b = floor(color / 65536), floor(color / 256) % 256, color % 256
	known = color
	for _, c in ipairs(references[kind]) do
		if max(abs(floor(c / 65536) - r), abs(floor(c / 256) % 256 - g), abs(c % 256 - b)) <= 4 then
			known = c
			break
		end
	end
	nearest[kind][color] = known
	return known
end

local function tone(color) return cloth[color] or (3 + cap[color]) end

-- Tableaux de travail, réutilisés d'une image à l'autre. Une bordure vide d'un pixel
-- évite de tester les bords : indice = (y + 1) * (w + 2) + x + 1.
local src, family, out, mark, dist, queue = {}, {}, {}, {}, {}, {}

--- Groupes de pixels voisins (huit directions) où family == wanted.
local function groups(wanted, first, last, around)
	local list = {}
	for i = first, last do mark[i] = false end
	for i = first, last do
		if family[i] == wanted and not mark[i] then
			local group, head = { i }, 1
			mark[i] = true
			while head <= #group do
				local at = group[head]
				head = head + 1
				for k = 1, 8 do
					local n = at + around[k]
					if family[n] == wanted and not mark[n] then
						mark[n] = true
						group[#group + 1] = n
					end
				end
			end
			list[#list + 1] = group
		end
	end
	return list
end

--- Bonnet de Steve : même teinte que les plis de son haut ; on garde le disque
-- autour du reflet clair le mieux entouré.
local function findCap(first, last, W)
	local all, light = {}, {}
	for i = first, last do
		local shade = src[i] and cap[src[i]]
		if shade then
			all[#all + 1] = i
			if shade == 1 then light[#light + 1] = i end
		end
	end
	if #all == 0 then return end
	if #light == 0 then light = all end
	local best, most = nil, -1
	for _, k in ipairs(light) do
		local kx, ky, count = k % W, floor(k / W), 0
		for _, n in ipairs(all) do
			if abs(n % W - kx) <= 2 and abs(floor(n / W) - ky) <= 2 then count = count + 1 end
		end
		if count > most then best, most = k, count end
	end
	local bx, by = best % W, floor(best / W)
	for i = first, last do
		local c = src[i]
		if c and (i % W - bx) ^ 2 + (floor(i / W) - by) ^ 2 <= 10 and (cap[c] or pants[c] or cloth[c]) then
			family[i] = HEADGEAR
		end
	end
end

--- Les mêmes bruns servent aux chaussures : la tête est le plus grand groupe.
local function sortShoes(first, last, W, around)
	local list = groups(HEADGEAR, first, last, around)
	local head = list[1]
	for _, group in ipairs(list) do if #group > #head then head = group end end
	local moved = {}
	for _, group in ipairs(list) do
		local touches, gap = false, math.huge
		for _, k in ipairs(group) do
			for n = 1, 8 do
				local c = src[k + around[n]]
				if c and boots[c] then touches = true break end
			end
			if touches then break end
		end
		if group ~= head and not touches then
			for _, a in ipairs(group) do
				for _, b in ipairs(head) do
					gap = min(gap, max(abs(a % W - b % W), abs(floor(a / W) - floor(b / W))))
				end
			end
		end
		if (group ~= head and (touches or gap > 5)) or (touches and #group < 9) then moved[#moved + 1] = group end
	end
	for _, group in ipairs(moved) do
		for _, k in ipairs(group) do family[k] = SHOE end
	end
end

--- Visage : peau collée à la tête, en petit groupe -> foulard et lunettes.
local function paintFace(list, W, around, style)
	for index, group in ipairs(list) do
		local close = 0
		for _, k in ipairs(group) do
			for n = 1, 8 do
				if family[k + around[n]] == HEADGEAR then close = close + 1 break end
			end
		end
		if #group <= 14 and close >= max(1, #group * 0.3) then
			list[index] = false
			local left, right, top = math.huge, -math.huge, math.huge
			for _, k in ipairs(group) do
				left, right, top = min(left, k % W), max(right, k % W), min(top, floor(k / W))
			end
			for _, k in ipairs(group) do
				out[k] = style.face[skin[src[k]] >= 2 and 2 or 1]
				if floor(k / W) == top and skin[src[k]] >= 2 then
					out[k] = style.lens[k % W < (left + right) / 2 and 2 or 1]
				end
			end
		end
	end
end

--- Bras : distance depuis l'épaule ; mitaine au bout, bandage ou brassard à l'avant-bras.
local function paintArm(group, around, W, center, style)
	local count, sum = 0, 0
	for _, k in ipairs(group) do dist[k], sum = false, sum + k % W end
	for _, k in ipairs(group) do
		for n = 1, 8 do
			local at = k + around[n]
			if family[at] == BODY and src[at] ~= SEAM then
				dist[k], count = 1, count + 1
				queue[count] = k
				break
			end
		end
	end
	if count == 0 then dist[group[1]], queue[1], count = 1, group[1], 1 end
	local head, reach = 1, 1
	while head <= count do
		local at = queue[head]
		head = head + 1
		for n = 1, 8 do
			local next = at + around[n]
			-- Un groupe est complet : tout voisin de peau hors visage en fait partie.
			if dist[next] == false then
				dist[next], count = dist[at] + 1, count + 1
				reach = max(reach, dist[next])
				queue[count] = next
			end
		end
	end
	local hand = reach >= 6 and reach - 3 or max(1, reach - 2)
	local wrapped = style.bothArms or sum / #group >= center
	for _, k in ipairs(group) do
		local shade, d = skin[src[k]], dist[k] or 1
		if d > hand then out[k] = style.glove[shade + 1]
		elseif d >= hand - 4 and reach >= 4 then
			-- Bandage : tours clairs séparés d'un pli ; sinon manchette de cuir.
			if wrapped then out[k] = style.bandage[((hand - d) % 3 == 2 or shade == 0) and 1 or 2]
			else out[k] = style.glove[shade + 1] end
		else out[k] = style.sleeve[shade + 1] end
	end
	for _, k in ipairs(group) do dist[k] = nil end
end

--- Tête : boîte englobante et direction du dos (+1 = vers le bas de l'image). Debout,
-- le personnage regarde vers le haut ; couché, le dos va de la tête vers les jambes.
local function headBox(first, last, W)
	local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
	local legs, legsY = 0, 0
	for i = first, last do
		if family[i] == HEADGEAR then
			local x, y = i % W, floor(i / W)
			x0, x1, y0, y1 = min(x0, x), max(x1, x), min(y0, y), max(y1, y)
		elseif family[i] == LEGS then
			legs, legsY = legs + 1, legsY + floor(i / W)
		end
	end
	if x1 < x0 then return nil end
	local box = { x0 = x0, x1 = x1, y0 = y0, y1 = y1, cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, back = 1, from = 1.5 }
	if legs > 20 then
		box.back = legsY / legs < box.cy and -1 or 1
		box.from = (y1 - y0) / 2 + 0.5
	end
	return box
end

--- Bandana, capuche ou casque, avec une arête claire en haut à gauche.
local function paintHead(first, last, W, box, headShades, style)
	for i = first, last do
		if family[i] == HEADGEAR then
			local shade = headShades[src[i]] or (cap[src[i]] and 1 or 0)
			local lit = i % W <= box.cx and floor(i / W) <= box.cy
			out[i] = style.head[lit and (shade ~= 0 and 4 or 3) or min(3, shade + 2)]
		end
	end
end

--- Sac à dos, couverture roulée, bretelles, épaulières et pièces cousues. Tout est placé
-- par rapport à la tête, pour rester fixe d'une image d'animation à la suivante. Seuls le
-- corps et le couvre-chef sont recouverts : armes, mains et sang restent ceux du jeu.
local function paintGear(first, last, W, around, box, style)
	local cx = floor(box.cx)
	for i = first, last do
		local kind = family[i]
		if kind == BODY or kind == HEADGEAR then
			local x, y = i % W, floor(i / W)
			local dx, v = x - cx, (y - box.cy) * box.back - box.from
			local side = abs(x - box.cx)
			local edge = false
			for n = 1, 4 do
				if not src[i + around[n]] then edge = true break end
			end
			local color
			if v >= 0 and v < 2 and side <= 6 then -- couverture roulée
				color = style.roll[v >= 1 and 2 or 3]
				if side >= 2.5 and side < 3.5 then color = style.pack[1]
				elseif side > 5 or edge then color = style.roll[1] end
			elseif v >= 2 and v < 7 and side <= 4.5 then -- sac
				color = style.pack[v < 3 and 1 or (dx <= 0 and v < 5) and 3 or 2]
				if edge or side > 3.5 then color = style.pack[1] end
				if style.cross and ((side < 1 and v >= 3 and v < 6) or (side < 2 and v >= 4 and v < 5)) then
					color = style.cross
				end
			elseif kind == BODY and v < 0 and v >= -6 and side >= 4 and side < 5 then
				color = v >= -3 and v < -2 and style.roll[2] or SHADOW -- bretelles et boucle
			elseif kind == BODY and style.pad and side >= 6 and v < 1 and v >= -5
				and (style.bothPads or dx < 0) then
				color = style.pad[edge and 1 or (dx + floor(v)) % 3 == 0 and 1 or v < -3 and 3 or 2]
			elseif kind == BODY and not edge and tone(src[i]) >= 1
				and (dx * 5 + floor(v) * 3) % 17 < 2 then
				color = style.patch
			end
			if color then out[i] = color end
		end
	end
end

local headMaps = { sean = shades(HEAD.sean), steve = shades(HEAD.steve), hair = shades(HEAD.hair) }

--- Morceau { w, h, bytes } (pixels.crop) d'une image du jeu -> octets habillés.
-- @param kind 'sean' | 'steve'
-- @param name nom de l'image dans le jeu
-- @param styleID clé de painter.STYLES (défaut : painter.DEFAULT)
function painter.paint(piece, kind, name, styleID)
	local style = painter_styles[styleID or painter.DEFAULT] or painter_styles[painter.DEFAULT]
	local w, h = piece.w, piece.h
	local W = w + 2
	local size, first, last = W * (h + 2), W + 1, W * (h + 1) - 2
	local around = { 1, -1, W, -W, W + 1, 1 - W, W - 1, -W - 1 }
	if name:sub(1, 8) == 'plyhair_' then kind = 'hair' end
	local heads = headMaps[kind]
	for i = 0, size - 1 do src[i], family[i], out[i] = false, 0, false end
	local get = pixels.get
	for y = 0, h - 1 do
		local row = (y + 1) * W + 1
		for x = 0, w - 1 do
			local r, g, b, a = get(piece, x, y)
			if a > 0 then src[row + x] = reference(rgb(r, g, b), kind) end
		end
	end
	if kind == 'steve' and not name:find('legs', 1, true) then findCap(first, last, W) end
	local capped, head, flesh = false, false, false
	for i = first, last do
		local c = src[i]
		if family[i] == HEADGEAR then capped, head = true, true
		elseif c then
			if heads[c] then family[i], head = HEADGEAR, true
			elseif cap[c] then family[i] = BODY
			elseif skin[c] then family[i], flesh = FLESH, true
			elseif cloth[c] then family[i] = BODY
			elseif pants[c] then family[i] = LEGS
			elseif boots[c] then family[i] = SHOE end
		end
	end
	if head and not capped then sortShoes(first, last, W, around) end
	local box = head and headBox(first, last, W) or nil
	if flesh then
		local list = groups(FLESH, first, last, around)
		if head then paintFace(list, W, around, style) end
		for _, group in ipairs(list) do
			if group then paintArm(group, around, W, box and box.cx or W / 2, style) end
		end
	end
	if box then paintHead(first, last, W, box, heads, style) end
	local wooden = false
	for _, weapon in ipairs(WOODEN) do wooden = wooden or name:find(weapon, 1, true) ~= nil end
	for i = first, last do
		local kindOf = family[i]
		if kindOf == BODY then out[i] = style.coat[tone(src[i]) + 1]
		elseif kindOf == LEGS then out[i] = style.trouser[pants[src[i]] + 1]
		elseif kindOf == SHOE and not wooden then out[i] = style.boot[(boots[src[i]] or 0) + 1] end
	end
	if box then paintGear(first, last, W, around, box, style) end
	local cells, n, pack = {}, 0, pixels.pack
	for y = 0, h - 1 do
		local row = (y + 1) * W + 1
		for x = 0, w - 1 do
			local r, g, b, a = get(piece, x, y)
			local c = out[row + x]
			n = n + 1
			if c then cells[n] = pack(floor(c / 65536), floor(c / 256) % 256, c % 256, a)
			else cells[n] = pack(r, g, b, a) end
		end
	end
	return pixels.join(cells, n)
end

return painter
