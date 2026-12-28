-- DEAD SIGNAL — peintre des zombies.
--
-- Le mod ne livre aucune image tirée du jeu : ses planches de zombies sont vides
-- (transparentes). Au chargement, ce module lit chez le joueur les images `player_*` et
-- `bandit1_*` du jeu, les recolore, leur donne la silhouette de leur classe, puis remplit
-- la texture vide. Mêmes dimensions et mêmes ancres que le jeu : le moteur fait tourner
-- torse et jambes exactement comme sur ses propres images.
--
-- SIX CLASSES, SIX SILHOUETTES. La vision nocturne du jeu rend une image monochrome : une
-- teinte n'y distingue rien. Les classes diffèrent donc par la forme et la clarté :
--   normal   : crâne dégarni, dos déchiré (côtes à nu), bras tendus ;
--   sprinter : maigre, pâle partout, haillons troués, longs bras fins ;
--   tank     : massif, très sombre, bras épais, plaques d'os claires ;
--   spitter  : gorge et poches dorsales gonflées très claires, bras ballants ;
--   exploder : corps rond et calciné, bras en croix, un seul gros cœur incandescent ;
--   screamer : étroit et rouge sombre, visage blanc percé d'une bouche noire, longs bras
--              blancs rejetés en arrière.
-- tools/zombie_sprites.py fait tourner ce même fichier hors du jeu (atelier.py) pour les
-- aperçus et les mesures de lisibilité ; un test en verrouille les seuils.
--
-- Le dessin est pur (octets -> octets) et déterministe : aucun hasard non semé.
local painter = {}

local data = require('scripts/zombie_painter_data')
local pixels = require('scripts/pixels')

local floor, ceil, sqrt, abs = math.floor, math.ceil, math.sqrt, math.abs
local max, min, huge = math.max, math.min, math.huge
local byte = string.byte

painter.CATEGORIES = { 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }
-- Planches à peindre : les six classes, et le soldat infecté, variante d'allure du zombie
-- classique (mêmes statistiques) pour les lieux militaires d'ANTIDOTE.
painter.VARIANTS = { 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer', 'soldier' }

-- Les sept boss du Ravitaillement éloigné (scripts/boss_data.lua) : chacun part de la
-- silhouette d'une classe (BASES), prend sa palette (data.RECOLOR) et ses attributs
-- (drawBoss). Retirer un boss : sa ligne ici, dans BASES, RECOLOR et boss_data.
painter.BOSSES = { 'boss_boucher', 'boss_couveuse', 'boss_sonneur', 'boss_blinde',
	'boss_ecorche', 'boss_goule', 'boss_brumeux' }
painter.BASES = { boss_boucher = 'tank', boss_couveuse = 'spitter', boss_sonneur = 'screamer',
	boss_blinde = 'tank', boss_ecorche = 'sprinter', boss_goule = 'screamer',
	boss_brumeux = 'exploder' }
-- Boss qui gardent les détails de leur classe de base sous leurs attributs.
local BASE_FEATURES = { boss_couveuse = true, boss_sonneur = true }

-- Matière d'un pixel ; 0 = vide.
local SKIN, JACKET, SHIRT, PANTS, BOOTS, DARK, BLOOD, WHITE = 1, 2, 3, 4, 5, 6, 7, 8
local SAC, BONE, EMBER, MAW, RAG = 9, 10, 11, 12, 13
local MATTER = { skin = SKIN, jacket = JACKET, shirt = SHIRT, pants = PANTS, boots = BOOTS,
	dark = DARK, blood = BLOOD, white = WHITE }

local function pack(color) return (color[1] * 256 + color[2]) * 256 + color[3] end
local function unpackColor(c) return floor(c / 65536), floor(c / 256) % 256, c % 256 end

-- Couleurs posées par les classes.
painter.COLORS = {
	BONE_BRIGHT = { 236, 230, 206 }, -- plaque d'os : le point clair du tank
	BONE_SHADE = { 138, 130, 106 },  -- base de la plaque (volume)
	ACID_CORE = { 246, 255, 196 },   -- cœur de poche acide, presque blanc
	ACID = { 168, 202, 88 },         -- membrane gonflée
	ACID_RIM = { 58, 74, 28 },       -- pli sombre autour de la poche
	RAG_SHADE = { 112, 108, 92 },    -- ombre des haillons du sprinter
	EMBER_CORE = { 255, 238, 178 },  -- cœur incandescent, presque blanc
	EMBER = { 255, 132, 32 },        -- braise
	EMBER_RIM = { 112, 30, 10 },     -- croûte rougie autour du cœur
	CRACK = { 236, 96, 22 },         -- fissures de la peau
	CRATER = { 22, 12, 9 },          -- cœur vidé d'un explosif mort
	MAW = { 246, 234, 238 },         -- visage exsangue du hurleur
	MAW_SHADE = { 128, 84, 98 },     -- sa bordure
	MAW_HOLE = { 14, 3, 6 },         -- bouche grande ouverte et orbites
	PALE_ARM = { 196, 206, 184 },    -- ses bras rejetés en arrière
	RIB = { 222, 216, 190 },         -- côtes à nu du zombie classique
	FLESH = { 70, 34, 30 },          -- chair ouverte entre les côtes
	GORE = { 168, 38, 34 },          -- morceau arraché à un cadavre (chair humaine)
	ICHOR = { 78, 146, 32 },         -- sang de zombie, vert
	ICHOR_DARK = { 36, 80, 22 },     -- le même, épais
	ICHOR_LIGHT = { 140, 208, 62 },  -- et son reflet mouillé
	MEAT = { 128, 92, 66 },          -- chair d'un zombie à nu
	MEAT_DARK = { 76, 54, 44 },
	BONE_LIT = { 232, 224, 196 },    -- os qui dépasse d'un moignon
	BONE_SHADE = { 166, 154, 128 },
	NERVE = { 184, 176, 108 },       -- viscères
	HAIR = { 70, 64, 52 },
	BOOT = { 48, 42, 42 },
	BOOT_LIT = { 86, 76, 70 },
	EYE = { 214, 222, 120 },
}
local C = {}
for name, color in pairs(painter.COLORS) do C[name] = pack(color) end

-- Chair et contour du jeu, recolorés pour dessiner les membres.
local ARM_SKIN, ARM_SKIN_DARK = pack({ 180, 118, 89 }), pack({ 149, 103, 70 })
local ARM_OUTLINE = pack({ 30, 25, 33 })
-- Balancement des bras selon le numéro de l'image.
local SWAY = { [0] = 0, 1, 0, -1 }

-- (u, v) dans le repère du corps : trois côtes d'un seul côté du dos.
local RIBS = { { 1.6, 2.4 }, { 2.6, 2.4 }, { 3.6, 2.8 }, { 1.6, 4.4 }, { 2.6, 4.4 }, { 3.6, 4.6 } }
local RIB_GAPS = { { 1.6, 3.4 }, { 2.6, 3.4 }, { 3.6, 3.7 }, { 0.8, 3.4 }, { 4.4, 3.8 } }

-- Silhouettes. trunkU / trunkV : largeur et profondeur du tronc ; peel : couches retirées
-- aux membres ; fatten : épaissis d'un pixel ; le reste en pixels, dans le repère du corps.
local SHAPES = {
	sprinter = { trunkU = 0.70, trunkV = 0.66, armU = 5.0, elbowU = 6.4, handU = 4.2, peel = true },
	tank = { trunkU = 1.42, trunkV = 1.22, armU = 9.0, handU = 8.4, armW = 4, fist = 2.6, fatten = true,
		-- plaques d'os d'une épaule : écart à la tête, recul, rayon
		plates = { { 5.0, 0.4, 1.0 }, { 8.2, 0.4, 1.5 }, { 11.4, 1.4, 1.0 } },
		platesLying = { { 3.4, 1.8, 1.0 }, { 6.4, 2.2, 1.4 } },
		spine = { 3.6, 5.6 }, spineLying = { 5.0, 7.5, 10.0 }, spineShort = { 5.0, 10.0 } },
	spitter = { trunkU = 0.74, trunkV = 1.0, hangU = 7.2,
		-- poches u, v, demi-largeur, demi-profondeur ; v < 0 = devant. La gorge et la bosse
		-- vont jusqu'à leur 5e nombre si l'image a la place : elles pompent avec la course.
		sacs = { { -0.3, 5.7, 1.8, 1.8, 8.0 }, { -4.2, 3.3, 2.6, 2.6 }, { 3.6, 4.1, 2.0, 2.0 },
			{ 5.4, 0.2, 1.1, 1.1 }, { 0.0, -3.7, 4.0, 2.3, -5.4 } },
		sacsLying = { { -2.6, 4.0, 2.5, 2.5 }, { 2.6, 6.4, 2.0, 2.0 }, { -0.8, 10.0, 3.2, 2.8 },
			{ 0.0, 0.2, 2.6, 1.6 } } },
	exploder = { trunkU = 1.12, trunkV = 1.40, armU = 6.0, handU = 11.2, armW = 2,
		core = { 0.0, 3.4, 3.4 }, coreLying = { 0.0, 6.0, 3.5 }, -- u, v, rayon : dans le dos
		-- fissures u0, v0, u1, v1, du cœur vers les bords
		cracks = { { -3.2, 1.8, -6.6, -0.6 }, { 3.2, 1.8, 6.6, -0.6 },
			{ -3.2, 5.2, -5.6, 7.0 }, { 3.2, 5.2, 5.6, 7.0 } },
		cracksLying = { { -3.0, 4.0, -5.4, 1.4 }, { 3.0, 4.0, 5.4, 1.4 },
			{ -1.6, 9.4, -3.2, 13.0 }, { 1.6, 9.4, 3.2, 13.0 } } },
	screamer = { trunkU = 0.72, trunkV = 0.90, armU = 5.0, handU = 10.0, handV = 6.0,
		-- visage, tête renversée : v du centre, demi-largeur, demi-profondeur
		face = { -0.2, 3.9, 4.5 }, faceLying = { -4.0, 3.7, 4.4 },
		faceHeadless = { 3.8, 3.3, 3.8 } }, -- death_2 : tête détruite
}

-- Bras remplacés par ceux de la classe. Ailleurs (coup, ramassage, chute) le geste du jeu
-- est gardé, aminci ou épaissi.
local STANDING = { unarmed_idle = true, unarmed_walk = true, unarmed_run = true }
local LEGS_ONLY = { legs_walk = true, legs_kick = true }
-- Corps couché sur le ventre ou le flanc : on voit les cheveux, pas le visage.
local FACE_DOWN = { knockdown_forward = true, knockdown_side = true, picked_up = true }
local BARE_BACK = { idle_sit_down1 = true, idle_sit_down2 = true, consciousness = true }
-- Reflet du crâne vu de dessus : son centre est celui de la tête, corps redressé.
local SCALP, SCALP_MIN = pack({ 217, 184, 136 }), 7
local SHADOW = pack({ 8, 7, 19 })
local VEST_DARK, VEST = pack({ 54, 54, 40 }), pack({ 89, 99, 67 })
local NECK = 4.5        -- du centre de la tête au cou, en pixels
local LYING_MIN = 10    -- distance cou-bassin à partir de laquelle le corps est allongé

--- Arrondi au plus proche ; la moitié exacte va au pair.
local function round(x)
	local low = floor(x)
	local rest = x - low
	if rest > 0.5 or (rest == 0.5 and low % 2 == 1) then return low + 1 end
	return low
end

local function distance(dx, dy) return sqrt(dx * dx + dy * dy) end

-- ---------------------------------------------------------------------------
-- Liste des images et mise en page (la même que les fichiers .txt)
-- ---------------------------------------------------------------------------

local MAX_WIDTH, PAD = 512, 1
local frameList

--- Images d'une planche, dans l'ordre : { name, group, index, source, x, y, w, h, … }.
-- La planche fait frames.w × frames.h ; x et y y sont comptés depuis 0.
function painter.frames()
	if frameList then return frameList end
	local list = { w = 0, h = 0 }
	local x, y, rowHeight = PAD, PAD, 0
	for _, def in ipairs(data.GROUPS) do
		local group, prefix, dims = def[1], def[2], def[3]
		local lying, dead = data.GESTURE_LYING[group] or {}, data.DEATH_BODY[group]
		local index = 0
		for fw, fh in dims:gmatch('(%d+)x(%d+)') do
			fw, fh, index = tonumber(fw), tonumber(fh), index + 1
			if x > PAD and x + fw + PAD > MAX_WIDTH then
				x, y, rowHeight = PAD, y + rowHeight + PAD, 0
			end
			local name = group .. '_' .. index
			local frame = { name = name, group = group, index = index, source = prefix .. name,
				x = x, y = y, w = fw, h = fh, gesture = prefix == 'bandit1_', dead = dead ~= nil,
				standing = STANDING[group], legsOnly = LEGS_ONLY[group], stretch = 1 }
			frame.upright = not frame.gesture and not frame.dead
			-- Corps repéré à la main : cou puis bassin.
			local head = lying[index]
			frame.head = head
			if head then
				local dx, dy = head[3] - head[1], head[4] - head[2]
				local k = NECK / distance(dx, dy)
				frame.body = { head[1] + dx * k, head[2] + dy * k, head[3], head[4] }
			else
				frame.body = dead and dead[index]
			end
			if frame.body then
				local b = frame.body
				local length = distance(b[3] - b[1], b[4] - b[2])
				frame.lying = frame.gesture or length > LYING_MIN
				-- tronc vu en raccourci : les détails se resserrent
				if frame.gesture then frame.stretch = min(1, max(0.45, length / 13)) end
			end
			list[#list + 1] = frame
			x, rowHeight = x + fw + PAD, max(rowHeight, fh)
			list.w = max(list.w, x + PAD)
		end
	end
	-- Les poses, après toutes les images du jeu : leurs bases sont déjà préparées.
	local byName = {}
	for i, frame in ipairs(list) do byName[frame.name] = i end
	for _, def in ipairs(data.POSES) do
		local group, fw, fh = def[1], def[2]:match('(%d+)x(%d+)')
		group, fw, fh = def[1], tonumber(fw), tonumber(fh)
		for index = 1, def[3] do
			if x > PAD and x + fw + PAD > MAX_WIDTH then
				x, y, rowHeight = PAD, y + rowHeight + PAD, 0
			end
			local base = group == 'pose_drag' and byName['legs_walk_' .. (2 * ((index - 1) % 7) + 1)]
				or byName.unarmed_idle_1
			list[#list + 1] = { name = group .. '_' .. index, group = group, index = index,
				source = list[base].source, base = base, pose = true, x = x, y = y, w = fw, h = fh }
			x, rowHeight = x + fw + PAD, max(rowHeight, fh)
			list.w = max(list.w, x + PAD)
		end
	end
	list.h = y + rowHeight + PAD
	frameList = list
	return list
end

-- ---------------------------------------------------------------------------
-- Couleurs
-- ---------------------------------------------------------------------------

local function classTable(source)
	local map = {}
	for name, colors in pairs(source) do
		for _, color in ipairs(colors) do map[pack(color)] = MATTER[name] end
	end
	return map
end
local sourceClasses, gestureClasses = classTable(data.SOURCE_CLASSES), classTable(data.GESTURE_CLASSES)

--- Matière d'une couleur du jeu. Second résultat : vrai si elle n'est dans aucune table
-- (devinée d'après sa teinte, par exemple après une mise à jour du jeu).
local function classify(color, gesture)
	local known = gesture and gestureClasses[color] or sourceClasses[color]
	if known then return known, false end
	local r, g, b = unpackColor(color)
	r, g, b = r / 255, g / 255, b / 255
	local v, low = max(r, g, b), min(r, g, b)
	local s, hue = 0, 0
	if v > low then
		local range = v - low
		s = range / v
		local rc, gc, bc = (v - r) / range, (v - g) / range, (v - b) / range
		hue = r == v and bc - gc or g == v and 2 + rc - bc or 4 + gc - rc
		hue = hue / 6 % 1 * 360
	end
	if v < 0.16 then return DARK, true end
	if s < 0.12 then return v > 0.9 and WHITE or DARK, true end
	if hue >= 330 or hue < 12 then return s > 0.6 and BLOOD or JACKET, true end
	if hue < 45 then return v > 0.45 and SKIN or BOOTS, true end
	if hue < 70 then return BOOTS, true end
	if hue >= 150 and hue < 200 then return v > 0.35 and SHIRT or PANTS, true end
	return PANTS, true
end

--- Teinte et saturation imposées, clarté du pixel gardée (× facteur, + clarté ajoutée).
local function shift(color, target)
	local r, g, b = unpackColor(color)
	local v = min(1, max(0, max(r, g, b) / 255 * target[3] + target[4]))
	local s, sector = target[2], target[1] % 360 / 360 * 6
	local i = floor(sector)
	local f = sector - i
	local p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
	i = i % 6
	if i == 0 then r, g, b = v, t, p
	elseif i == 1 then r, g, b = q, v, p
	elseif i == 2 then r, g, b = p, v, t
	elseif i == 3 then r, g, b = p, q, v
	elseif i == 4 then r, g, b = t, p, v
	else r, g, b = v, p, q end
	return (round(r * 255) * 256 + round(g * 255)) * 256 + round(b * 255)
end

local bloodMap = {}
for _, entry in ipairs(data.BLOOD_MAP) do bloodMap[pack(entry[1])] = pack(data.BLOOD[entry[2]]) end
local BLOOD_FRESH = pack(data.BLOOD.fresh)
-- Sang semé : olive dominant, accent rouge. { couleur, poids }
local BLOOD_RAMP = { { BLOOD_FRESH, 35 }, { pack(data.BLOOD.dark), 25 },
	{ pack(data.BLOOD.brown), 28 }, { pack(data.BLOOD.rust), 12 } }
local BLOOD_RAMP_TOTAL = 100
-- Tissus et chair reçoivent du sang, jamais les contours ni les dents.
local BLOOD_WEIGHTS = { [SKIN] = 3, [JACKET] = 2, [SHIRT] = 2, [PANTS] = 1 }

local kits = {}
--- Réglages d'une classe, avec ses couleurs déjà calculées.
local function kitOf(category)
	local kit = kits[category]
	if kit then return kit end
	local cfg = data.RECOLOR[category]
	if not cfg then error('classe de zombie inconnue : ' .. tostring(category), 0) end
	local targets = {}
	for name, matter in pairs(MATTER) do targets[matter] = cfg[name] end
	local base = painter.BASES[category]
	kit = { category = category, base = base, shape = SHAPES[base or category], blood = cfg.blood,
		widen = cfg.widen, socket = pack(cfg.socket), memo = {} }
	function kit.recolor(color, matter)
		local key = color * 16 + matter
		local result = kit.memo[key]
		if not result then
			if matter == BLOOD then result = bloodMap[color] or BLOOD_FRESH
			elseif matter == WHITE then result = kit.socket
			else result = shift(color, targets[matter]) end
			kit.memo[key] = result
		end
		return result
	end
	kit.skin = kit.recolor(ARM_SKIN, SKIN)
	kit.skinDark = kit.recolor(ARM_SKIN_DARK, SKIN)
	kit.outline = kit.recolor(ARM_OUTLINE, DARK)
	kits[category] = kit
	return kit
end

--- Couleur { r, v, b } d'une couleur du jeu sur une classe (contrôles hors du jeu).
function painter.recolor(color, category, matter)
	return { unpackColor(kitOf(category).recolor(pack(color), MATTER[matter])) }
end

-- ---------------------------------------------------------------------------
-- Hasard semé : tout reste sous 2^53, donc exact et identique partout
-- ---------------------------------------------------------------------------

local MODULUS, FACTOR = 2147483647, 48271
local seed = 1

local function random(total)
	seed = seed * FACTOR % MODULUS
	return seed % total
end

local function sow(text)
	seed = 7
	for i = 1, #text do seed = (seed * FACTOR + byte(text, i) + 1) % MODULUS end
	if seed == 0 then seed = 1 end
	for _ = 1, 3 do random(1) end
end

local function rampColor()
	local rest = random(BLOOD_RAMP_TOTAL)
	for _, entry in ipairs(BLOOD_RAMP) do
		rest = rest - entry[2]
		if rest < 0 then return entry[1] end
	end
end

-- ---------------------------------------------------------------------------
-- Image en cours. Elle est bordée d'une case vide (W = w + 2) : les quatre voisins d'une
-- case, i - W, i + W, i - 1 et i + 1, existent toujours. La case (x, y) est y * W + x + O.
-- Les tableaux servent d'une image à l'autre : rien n'est alloué par pixel.
-- ---------------------------------------------------------------------------

local w, h, W, N, O = 0, 0, 0, 0, 0
local rgb, cls = {}, {}                 -- couleur et matière
local warped, warpedCls = {}, {}        -- tronc élargi ou resserré, puis échangé avec rgb, cls
local layer, layerCls = {}, {}          -- bras du jeu ramenés contre le tronc
local arm, face, trunk = {}, {}, {}
local mask, scratch, guard = {}, {}, {}
local stack, found, best = {}, {}, {}   -- parcours des composantes
local NOTHING = {}                      -- rien à protéger

-- Repère du corps : tête (ou cou s'il est allongé) et axe unitaire des épaules (UX, UY).
-- u va le long des épaules, v de l'avant vers l'arrière (ou du cou vers le bassin).
local HX, HY, UX, UY = 0, 0, 1, 0

local function resize(width, height)
	w, h = width, height
	W, O = w + 2, w + 4
	N = W * (h + 2)
end

local function clear(m) for i = 1, N do m[i] = false end end

local function at(u, v) return HX + u * UX - v * UY, HY + u * UY + v * UX end

local function touches(m, i) return m[i - W] or m[i + W] or m[i - 1] or m[i + 1] end

--- Bord d'une forme : une case pleine qui touche le vide (le bord de l'image compte).
local function isEdge(m, i) return not (m[i - W] and m[i + W] and m[i - 1] and m[i + 1]) end

--- Composantes d'un masque (4 voisins), qu'il vide au passage. visit(cases, nombre).
local function eachComponent(m, visit)
	for start = 1, N do
		if m[start] then
			local top, count = 1, 0
			stack[1], m[start] = start, false
			while top > 0 do
				local i = stack[top]
				top, count = top - 1, count + 1
				found[count] = i
				if m[i + W] then m[i + W] = false top = top + 1 stack[top] = i + W end
				if m[i - W] then m[i - W] = false top = top + 1 stack[top] = i - W end
				if m[i + 1] then m[i + 1] = false top = top + 1 stack[top] = i + 1 end
				if m[i - 1] then m[i - 1] = false top = top + 1 stack[top] = i - 1 end
			end
			visit(found, count)
		end
	end
end

local bestCount = 0
local function keepBiggest(_, count)
	if count > bestCount then
		best, found, bestCount = found, best, count
	end
end
--- Nombre de cases de la plus grande composante, rangées dans `best`.
local function biggest(m)
	bestCount = 0
	eachComponent(m, keepBiggest)
	return bestCount
end

--- Remplit `arm` (manches, peau reliée aux manches, contour voisin) et `face` (plus grande
-- zone de peau NON reliée aux manches). Rend : y a-t-il des manches ?, cases du visage.
local function splitArms()
	local top, sleeves = 0, false
	for i = 1, N do
		local sleeve = cls[i] == JACKET
		arm[i], face[i] = sleeve, false
		sleeves = sleeves or sleeve
	end
	for i = 1, N do
		if cls[i] == SKIN and (cls[i - W] == JACKET or cls[i + W] == JACKET
			or cls[i - 1] == JACKET or cls[i + 1] == JACKET) then
			top = top + 1
			stack[top] = i
		end
	end
	while top > 0 do
		local i = stack[top]
		top = top - 1
		if not arm[i] then
			arm[i] = true
			if cls[i + W] == SKIN then top = top + 1 stack[top] = i + W end
			if cls[i - W] == SKIN then top = top + 1 stack[top] = i - W end
			if cls[i + 1] == SKIN then top = top + 1 stack[top] = i + 1 end
			if cls[i - 1] == SKIN then top = top + 1 stack[top] = i - 1 end
		end
	end
	for i = 1, N do mask[i] = cls[i] == SKIN and not arm[i] end
	local faceCount = biggest(mask)
	for k = 1, faceCount do face[best[k]] = true end
	for i = 1, N do mask[i] = cls[i] == DARK and touches(arm, i) end
	for i = 1, N do if mask[i] then arm[i] = true end end
	return sleeves, faceCount
end

local function setTrunk() for i = 1, N do trunk[i] = cls[i] ~= 0 and not arm[i] end end

--- Place le repère du corps d'après `trunk`. Faux si la tête est introuvable.
local function setBody(frame)
	local b = frame.body
	if b then
		local length = distance(b[3] - b[1], b[4] - b[2])
		HX, HY, UX, UY = b[1], b[2], (b[4] - b[2]) / length, -(b[3] - b[1]) / length
		return true
	end
	-- la tête vue de dessus : la plus grande zone de couleur « chemise »
	for i = 1, N do mask[i] = trunk[i] and cls[i] == SHIRT end
	local count = biggest(mask)
	if count < 8 then return false end
	local sumX, sumY = 0, 0
	for k = 1, count do
		local p = best[k] - 1
		sumX, sumY = sumX + p % W - 1, sumY + floor(p / W) - 1
	end
	HX, HY, UX, UY = sumX / count, sumY / count, 1, 0
	-- une jambe visible fausserait l'axe
	if not frame.upright or frame.group == 'legs_finish_off' then return true end
	-- axe principal du tronc ; sommes entières, donc exactes
	local n, sx, sy, sxx, syy, sxy = 0, 0, 0, 0, 0, 0
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			if trunk[y * W + x + O] then
				n, sx, sy = n + 1, sx + x, sy + y
				sxx, syy, sxy = sxx + x * x, syy + y * y, sxy + x * y
			end
		end
	end
	local angle = 0.5 * math.atan2(2 * (n * sxy - sx * sy), (n * sxx - sx * sx) - (n * syy - sy * sy))
	local limit = math.rad(40)
	angle = max(-limit, min(limit, angle))
	UX, UY = math.cos(angle), math.sin(angle)
	return true
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

--- Peint les cases d'un masque, sauf celles protégées.
local function put(m, color, matter, protect)
	for i = 1, N do
		if m[i] and not protect[i] then rgb[i], cls[i] = color, matter end
	end
end

--- Contour d'un pixel autour d'un masque, dans l'image.
local function outlineAround(m, color, protect)
	for y = 0, h - 1 do
		local first = y * W + O
		for i = first, first + w - 1 do
			if not m[i] and not protect[i] and touches(m, i) then rgb[i], cls[i] = color, DARK end
		end
	end
end

--- Ellipse pleine de demi-axes rx (le long de ux, uy) et ry. Marque `m` s'il est donné,
-- sinon peint directement.
local function disc(m, color, matter, protect, cx, cy, rx, ry, ux, uy)
	local reach = max(rx, ry) + 1
	for y = max(0, floor(cy - reach)), min(h - 1, ceil(cy + reach)) do
		for x = max(0, floor(cx - reach)), min(w - 1, ceil(cx + reach)) do
			local dx, dy = x - cx, y - cy
			local a, b = (dx * ux + dy * uy) / rx, (-dx * uy + dy * ux) / ry
			if a * a + b * b <= 1 then
				local i = y * W + x + O
				if m then m[i] = true
				elseif not protect[i] then rgb[i], cls[i] = color, matter end
			end
		end
	end
end

--- Membre droit : pinceau carré `width` le long de la ligne (x0, y0) -> (x1, y1).
local function limb(m, x0, y0, x1, y1, width)
	x0, y0, x1, y1 = round(x0), round(y0), round(x1), round(y1)
	local low = floor((width - 1) / 2)
	local dx, dy = abs(x1 - x0), -abs(y1 - y0)
	local stepX, stepY = x0 < x1 and 1 or -1, y0 < y1 and 1 or -1
	local err, x, y = dx + dy, x0, y0
	while true do
		for py = max(0, y - low), min(h, y - low + width) - 1 do
			for px = max(0, x - low), min(w, x - low + width) - 1 do m[py * W + px + O] = true end
		end
		if x == x1 and y == y1 then return end
		local twice = 2 * err
		if twice >= dy then err, x = err + dy, x + stepX end
		if twice <= dx then err, y = err + dx, y + stepY end
	end
end

--- Sang semé sur des pixels existants seulement : jamais hors de la silhouette.
local function sowBlood(frame, kit)
	sow('ds-zombie-blood:' .. kit.category .. ':' .. frame.name)
	local count, total = 0, 0
	for i = 1, N do
		local weight = BLOOD_WEIGHTS[cls[i]]
		if weight then count, total = count + 1, total + weight stack[count] = i end
	end
	if count == 0 then return end
	local chosen, spots = {}, {}
	local function stain(i)
		chosen[i], spots[#spots + 1] = true, i
		rgb[i] = rampColor()
	end
	for _ = 1, min(kit.blood, count) do
		local rest = random(total)
		for k = 1, count do
			local i = stack[k]
			rest = rest - BLOOD_WEIGHTS[cls[i]]
			if rest < 0 then
				if not chosen[i] then stain(i) end
				break
			end
		end
	end
	-- plaies élargies d'un pixel voisin
	for k = 1, min(kit.widen, #spots) do
		local i = spots[k]
		for _, next in ipairs({ i + 1, i + W, i - 1, i - W }) do
			if BLOOD_WEIGHTS[cls[next]] and not chosen[next] then
				stain(next)
				break
			end
		end
	end
end

--- Orbites : les deux pixels de peau du haut du visage, au centre.
local function darkenSockets(frame, kit)
	if not frame.upright then return end
	local top, bottom, left, right = huge, -huge, huge, -huge
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			if cls[y * W + x + O] ~= 0 then
				top, bottom, left, right = min(top, y), max(bottom, y), min(left, x), max(right, x)
			end
		end
	end
	if top == huge then return end
	local center, halfBand = (left + right) / 2, 0.5 * (right - left + 1) / 2
	for y = top, min(h - 1, floor(top + 0.35 * (bottom - top + 1))) do
		local first, second
		for x = left, right do
			local gap = abs(x - center)
			if cls[y * W + x + O] == SKIN and gap <= halfBand then
				if not first or gap < abs(first - center) then first, second = x, first
				elseif not second or gap < abs(second - center) then second = x end
			end
		end
		if first then
			rgb[y * W + first + O] = kit.socket
			if second then rgb[y * W + second + O] = kit.socket end
			return
		end
	end
end

-- ---------------------------------------------------------------------------
-- Zombie classique : bras tendus vers l'avant (haut de l'image), dos déchiré
-- ---------------------------------------------------------------------------

--- Efface les bras du jeu qui balancent. Rend le cadre du tronc et le milieu de la tête,
-- ou nil s'il n'y a pas de bras.
local function eraseArms()
	local sleeves, faceCount = splitArms()
	if not sleeves then return nil end
	for i = 1, N do if arm[i] then rgb[i], cls[i] = 0, 0 end end
	local left, right, top, bottom = huge, -huge, huge, -huge
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			if cls[y * W + x + O] ~= 0 then
				left, right, top, bottom = min(left, x), max(right, x), min(top, y), max(bottom, y)
			end
		end
	end
	if left == huge then return nil end
	local middle = (left + right) / 2
	if faceCount > 0 then
		local sum = 0
		for i = 1, N do if face[i] then sum = sum + (i - 1) % W - 1 end end
		middle = sum / faceCount
	end
	return left, right, top, bottom, middle
end

--- Deux bras des épaules vers les mains, devant le visage ; le droit plus bas et écarté.
local function armsForward(frame, kit, left, right, top, bottom, middle, sleeve)
	local shoulderY = min(bottom, top + max(2, round((bottom - top + 1) * 0.5)))
	for side = -1, 1, 2 do
		local sway = SWAY[(frame.index - 1 + (side < 0 and 0 or 2)) % 4]
		local handY = max(1, min(1 + sway + (side > 0 and 1 or 0), h - 2))
		-- épaule descendue si besoin : un bras garde au moins 6 px
		local y = min(bottom, max(shoulderY, handY + 6))
		local x = side < 0 and left + 1 or right - 1
		local handX = side < 0 and floor(middle) - 2 or ceil(middle) + 3
		handX = max(1, min(handX, w - 2))
		clear(mask)
		limb(mask, x - 1, y - 1, handX - 1, handY - 1, 2)
		limb(mask, handX, handY, handX, handY, 3) -- poing
		for i = 1, N do if face[i] then mask[i] = false end end
		outlineAround(mask, kit.outline, face)
		put(mask, kit.skin, SKIN, NOTHING)
		if sleeve then -- manche jusqu'au poignet : seule la main reste nue
			clear(mask)
			limb(mask, x - 1, y - 1, (x + 2 * handX) / 3 - 1, (y + 2 * handY) / 3 - 1, 2)
			for i = 1, N do if face[i] then mask[i] = false end end
			put(mask, sleeve, JACKET, NOTHING)
		end
	end
end

--- Côtes claires sur chair sombre, posées sur le vêtement seulement.
local function tearBack(frame)
	if frame.legsOnly then return end
	splitArms()
	setTrunk()
	if not setBody(frame) then return end
	local function dab(points, color, matter)
		for _, point in ipairs(points) do
			local x, y = at(point[1], point[2])
			x, y = round(x), round(y)
			if x >= 0 and x < w and y >= 0 and y < h then
				local i = y * W + x + O
				local on = cls[i]
				if not face[i] and (on == JACKET or on == SHIRT or on == DARK) then
					rgb[i], cls[i] = color, matter
				end
			end
		end
	end
	dab(RIB_GAPS, C.FLESH, BLOOD)
	dab(RIBS, C.RIB, BONE)
end

local function drawNormal(frame, kit)
	local left, right, top, bottom, middle
	if frame.standing then left, right, top, bottom, middle = eraseArms() end
	if left then
		darkenSockets(frame, kit)
		if not frame.noArms then armsForward(frame, kit, left, right, top, bottom, middle) end
		sowBlood(frame, kit)
	else
		sowBlood(frame, kit)
		darkenSockets(frame, kit)
	end
	tearBack(frame)
end

-- ---------------------------------------------------------------------------
-- Les cinq autres classes : silhouette retouchée DANS l'image du jeu
-- ---------------------------------------------------------------------------

--- Amincit un masque d'un pixel sans le rompre : retire les pixels de bord dont les
-- voisins forment un seul groupe et qui ne sont pas des extrémités.
local function peel(m)
	local ring = { -W, 1 - W, 1, W + 1, W, W - 1, -1, -W - 1 }
	for _, side in ipairs({ -W, W, -1, 1 }) do
		local count = 0
		for i = 1, N do
			if m[i] and not m[i + side] then count = count + 1 stack[count] = i end
		end
		for k = 1, count do
			local i = stack[k]
			local around, crossings, previous = 0, 0, m[i + ring[8]]
			for r = 1, 8 do
				local here = m[i + ring[r]]
				if here then
					around = around + 1
					if not previous then crossings = crossings + 1 end
				end
				previous = here
			end
			if crossings == 1 and around >= 3 then m[i] = false end
		end
	end
end

--- Épaissit la silhouette d'un pixel vers l'extérieur, dans l'image : l'ancien contour
-- prend la couleur de son voisin intérieur, le nouveau est sombre.
local function fatten(outline)
	for i = 1, N do mask[i] = cls[i] ~= 0 and cls[i] ~= BLOOD and cls[i] ~= WHITE end
	for i = 1, N do scratch[i] = mask[i] and isEdge(mask, i) end
	for i = 1, N do
		if scratch[i] then
			local inside = mask[i + 1] and not scratch[i + 1] and i + 1
				or mask[i - 1] and not scratch[i - 1] and i - 1
				or mask[i + W] and not scratch[i + W] and i + W
				or mask[i - W] and not scratch[i - W] and i - W
			if inside then rgb[i] = rgb[inside] end
		end
	end
	outlineAround(mask, outline, NOTHING)
end

--- Distance de la tête au bord de l'image dans la direction (dx, dy).
local function room(dx, dy)
	local reach = huge
	if abs(dx) > 1e-6 then reach = min(reach, (dx > 0 and w - 1 - HX or -HX) / dx) end
	if abs(dy) > 1e-6 then reach = min(reach, (dy > 0 and h - 1 - HY or -HY) / dy) end
	return max(0, reach)
end

--- Un élargissement est borné à la place disponible : le contour reste arrondi.
local function bounded(k, extent, dx, dy)
	if k <= 1 then return k end
	return max(1, min(k, room(dx, dy) / max(1, extent)))
end

--- Élargit ou resserre le tronc autour de la tête, qui garde sa taille : c'est le
-- contraste tête / épaules qui dit « maigre » ou « massif ».
local function warpTrunk(ku, kv)
	local uMin, uMax, vMin, vMax = huge, -huge, huge, -huge
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			if trunk[y * W + x + O] then
				local dx, dy = x - HX, y - HY
				local u, v = dx * UX + dy * UY, -dx * UY + dy * UX
				uMin, uMax, vMin, vMax = min(uMin, u), max(uMax, u), min(vMin, v), max(vMax, v)
			end
		end
	end
	local uFront, uBack = bounded(ku, uMax, UX, UY), bounded(ku, -uMin, -UX, -UY)
	local vFront, vBack = bounded(kv, vMax, -UY, UX), bounded(kv, -vMin, UY, -UX)
	for i = 1, N do warped[i], warpedCls[i] = 0, 0 end
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local dx, dy = x - HX, y - HY
			local fromX, fromY = x, y
			if dx * dx + dy * dy > 3.3 * 3.3 then
				local a, b = dx * UX + dy * UY, -dx * UY + dy * UX
				a = a / (a > 0 and uFront or uBack)
				b = b / (b > 0 and vFront or vBack)
				fromX, fromY = round(HX + a * UX - b * UY), round(HY + a * UY + b * UX)
			end
			if fromX >= 0 and fromX < w and fromY >= 0 and fromY < h then
				local from = fromY * W + fromX + O
				if trunk[from] then
					local i = y * W + x + O
					warped[i], warpedCls[i] = rgb[from], cls[from]
				end
			end
		end
	end
	rgb, warped, cls, warpedCls = warped, rgb, warpedCls, cls
end

local armShift = 0
local function moveArm(cells, count)
	local n, sumX, sumY = 0, 0, 0
	for pass = 1, 2 do -- point d'attache au tronc, sinon le bras entier
		for k = 1, count do
			local i = cells[k]
			if pass == 2 or trunk[i] or touches(trunk, i) then
				n, sumX, sumY = n + 1, sumX + (i - 1) % W - 1, sumY + floor((i - 1) / W) - 1
			end
		end
		if n > 0 then break end
	end
	local moved = armShift * ((sumX / n - HX) * UX + (sumY / n - HY) * UY)
	local dx, dy = round(moved * UX), round(moved * UY)
	for k = 1, count do
		local i = cells[k]
		local x, y = (i - 1) % W - 1 + dx, floor((i - 1) / W) - 1 + dy
		if x >= 0 and x < w and y >= 0 and y < h then
			local to = y * W + x + O
			layer[to], layerCls[to] = rgb[i], cls[i]
		end
	end
end
--- Calque des bras du jeu, chacun ramené contre le tronc resserré : sans cela l'épaule
-- amincie laisserait un vide.
local function shiftArms(ku)
	armShift = min(0, ku - 1)
	for i = 1, N do layer[i], layerCls[i], scratch[i] = 0, 0, arm[i] end
	eachComponent(scratch, moveArm)
end

--- Bras de la classe, debout, en marche et en course. Le visage n'est jamais recouvert.
local function shapeArms(frame, kit)
	local category, shape = kit.base or kit.category, kit.shape
	local function draw(color)
		outlineAround(mask, kit.outline, face)
		put(mask, color, SKIN, face)
	end
	for side = -1, 1, 2 do
		local sway = SWAY[(frame.index - 1 + (side < 0 and 0 or 2)) % 4]
		local handY = max(0, sway) + (side > 0 and 1 or 0) -- bord avant = haut
		clear(mask)
		if category == 'spitter' then
			-- ballant : court, collé au flanc, main molle vers l'arrière
			local x0, y0 = at(side * shape.hangU, -0.5 + 0.5 * sway)
			local x1, y1 = at(side * (shape.hangU + 0.6), 3.6 + 0.5 * sway)
			limb(mask, x0, y0, x1, y1, 2)
			draw(kit.skinDark)
			disc(nil, kit.skin, SKIN, face, x1, y1, 1.2, 1.2, 1, 0)
		elseif category == 'exploder' then
			-- repoussés par le ventre : en croix, ils battent d'avant en arrière
			local x0, y0 = at(side * shape.armU, 0.8)
			local x1, y1 = at(side * shape.handU, -0.6 - 1.2 * sway * side)
			limb(mask, x0, y0, x1, y1, shape.armW)
			draw(kit.skinDark)
			disc(nil, kit.skin, SKIN, face, x1, y1, 1.3, 1.3, 1, 0)
		elseif category == 'screamer' then
			-- rejetés en arrière, doigts écartés : le corps se tend, bouche ouverte
			local x0, y0 = at(side * shape.armU, 0.6)
			local x1, y1 = at(side * shape.handU, shape.handV + 0.8 * sway)
			limb(mask, x0, y0, x1, y1, 1)
			local tipX, tipY = at(side * shape.handU, shape.handV + 0.8 * sway + 1.6)
			limb(mask, x1, y1, tipX, tipY, 1)
			tipX, tipY = at(side * (shape.handU + 1.6), shape.handV + 0.8 * sway)
			limb(mask, x1, y1, tipX, tipY, 1)
			draw(C.PALE_ARM)
		elseif category == 'tank' then
			local r = shape.fist
			local x0, y0 = at(side * shape.armU, 1.5)
			local x1, y1 = max(r, min(w - 1 - r, HX + side * shape.handU)), handY + r
			limb(mask, x0, y0, x1, y1, shape.armW)
			disc(mask, 0, 0, face, x1, y1, r + 0.3, r + 0.3, 1, 0)
			draw(kit.skinDark)
			for i = 1, N do scratch[i] = mask[i] and not isEdge(mask, i) end
			put(scratch, kit.skin, SKIN, face)
		else
			-- sprinter : os et peau, coude écarté, doigts en éventail
			local x0, y0 = at(side * shape.armU, 1.5)
			local x1, y1 = HX + side * shape.handU, handY + 1
			local elbowX, elbowY = HX + side * shape.elbowU, (y0 + y1) / 2
			limb(mask, x0, y0, elbowX, elbowY, 1)
			limb(mask, elbowX, elbowY, x1, y1, 1)
			local fistX, fistY = round(x1), round(y1)
			for dx = -1, 1, 2 do
				if fistX + dx >= 0 and fistX + dx < w and fistY >= 1 and fistY <= h then
					mask[(fistY - 1) * W + fistX + dx + O] = true
				end
			end
			-- l'ombre d'un seul côté donne le volume sans épaissir
			for y = max(0, fistY + 1), h - 1 do
				local first = y * W + O
				for i = first, first + w - 1 do
					if mask[i - side] and not mask[i] and not face[i] then
						rgb[i], cls[i] = C.RAG_SHADE, RAG
					end
				end
			end
			put(mask, kit.skin, SKIN, face)
		end
	end
end

--- Poche acide : pli sombre, membrane gonflée, cœur presque blanc.
local function drawSac(cx, cy, rx, ry)
	disc(nil, C.ACID_RIM, SAC, guard, cx, cy, rx + 0.9, ry + 0.9, UX, UY)
	disc(nil, C.ACID, SAC, guard, cx, cy, rx, ry, UX, UY)
	disc(nil, C.ACID_CORE, SAC, guard, cx - 0.3, cy - 0.3, max(0.8, rx * 0.62), max(0.8, ry * 0.62), UX, UY)
end

--- Détails de la classe, posés dans le repère du corps : ils suivent la torsion du buste
-- au lieu de clignoter d'une image à l'autre.
local function drawFeatures(frame, kit)
	local category, shape, lying = kit.base or kit.category, kit.shape, frame.lying
	local stretch = frame.stretch
	-- Corps allongé : rien hors de la silhouette. Cracheur, explosif : le visage dépasse.
	local overFace = category == 'spitter' or category == 'exploder'
	for i = 1, N do guard[i] = lying and cls[i] == 0 or overFace and face[i] end
	local function on(u, v) return at(u, v * stretch) end

	if category == 'tank' then
		for side = -1, 1, 2 do
			for _, plate in ipairs(lying and shape.platesLying or shape.plates) do
				local r = plate[3]
				local x, y = on(side * plate[1], plate[2])
				-- sillon sombre : les plaques se lisent une par une
				disc(nil, kit.outline, DARK, guard, x, y + 0.4, r + 1, r + 1, 1, 0)
				disc(nil, C.BONE_SHADE, BONE, guard, x, y + 0.9, r, r, 1, 0)
				disc(nil, C.BONE_BRIGHT, BONE, guard, x, y, r, r, 1, 0)
			end
		end
		-- en raccourci, une vertèbre de moins : elles se souderaient en barre
		local spine = lying and (stretch > 0.9 and shape.spineLying or shape.spineShort) or shape.spine
		for _, v in ipairs(spine) do
			for du = -0.5, 0.5 do
				local x, y = on(du, v)
				disc(nil, C.BONE_BRIGHT, BONE, guard, x, y, 0.6, 0.6, 1, 0)
			end
		end
	elseif category == 'spitter' then
		for _, sac in ipairs(lying and shape.sacsLying or shape.sacs) do
			local v, ry, far = sac[2], sac[4], sac[5]
			if far then
				local sign = far > 0 and 1 or -1
				v = sign * max(abs(v), min(abs(far), room(-UY * sign, UX * sign) - ry))
			end
			local x, y = on(sac[1], v)
			drawSac(x, y, sac[3], ry)
		end
	elseif category == 'exploder' then
		-- fissures d'abord, sur le corps seulement : le cœur les recouvre
		for _, crack in ipairs(lying and shape.cracksLying or shape.cracks) do
			clear(mask)
			local x0, y0 = on(crack[1], crack[2])
			local x1, y1 = on(crack[3], crack[4])
			limb(mask, x0, y0, x1, y1, 1)
			for i = 1, N do mask[i] = mask[i] and cls[i] ~= 0 end
			put(mask, frame.dead and C.EMBER_RIM or C.CRACK, EMBER, guard)
		end
		local core = lying and shape.coreLying or shape.core
		local r = core[3]
		local x, y = on(core[1], core[2])
		if frame.dead then -- il a sauté : un trou noir bordé de braises, plus rien ne brille
			disc(nil, C.CRACK, EMBER, guard, x, y, r + 1, r + 1, 1, 0)
			disc(nil, C.CRATER, EMBER, guard, x, y, r + 0.2, r + 0.2, 1, 0)
		else
			disc(nil, C.EMBER_RIM, EMBER, guard, x, y, r + 1, r + 1, 1, 0)
			disc(nil, C.EMBER, EMBER, guard, x, y, r, r, 1, 0)
			disc(nil, C.EMBER_CORE, EMBER, guard, x, y, r * 0.66, r * 0.66, 1, 0)
		end
	elseif category == 'screamer' then
		local head = lying and (frame.group == 'death_2' and shape.faceHeadless or shape.faceLying)
			or shape.face
		local v, rx, ry = head[1], head[2], head[3]
		local x, y = on(0, v)
		disc(nil, C.MAW_SHADE, MAW, guard, x, y, rx + 0.8, ry + 0.8, UX, UY)
		disc(nil, C.MAW, MAW, guard, x, y, rx, ry, UX, UY)
		x, y = on(0, v - 1.2)
		disc(nil, C.MAW_HOLE, MAW, guard, x, y, 2.2, 2.4, UX, UY)
		for side = -1, 1, 2 do
			x, y = on(side * 1.7, v + 2.5)
			disc(nil, C.MAW_HOLE, MAW, guard, x, y, 0.6, 0.6, 1, 0)
		end
	else
		-- sprinter : entailles au bord et accrocs sombres, toujours au même endroit du corps
		for i = 1, N do mask[i] = cls[i] ~= 0 end
		for i = 1, N do scratch[i] = mask[i] and isEdge(mask, i) end
		local function cell(u, v)
			local x, y = on(u, v)
			x, y = round(x), round(y)
			return x >= 0 and x < w and y >= 0 and y < h and y * W + x + O or nil
		end
		for _, cut in ipairs({ { -4.8, 2.4 }, { 4.6, 3.4 }, { 1.6, 5.4 }, { -2.2, 4.8 } }) do
			local i = cell(cut[1], cut[2])
			if i and scratch[i] then rgb[i], cls[i] = 0, 0 end
		end
		for _, tear in ipairs({ { -3.6, 1.0 }, { 3.4, 1.8 }, { -0.4, 4.0 }, { 1.2, 4.6 } }) do
			local i = cell(tear[1], tear[2])
			if i and cls[i] ~= 0 then rgb[i], cls[i] = C.RAG_SHADE, RAG end
		end
	end
end

local drawBoss -- défini plus bas, avec les outils de l'équipement des soldats

local function drawShaped(frame, kit)
	local shape = kit.shape
	local hasBody = false
	if frame.legsOnly then
		clear(face)
	else
		splitArms()
		setTrunk()
		hasBody = setBody(frame)
	end
	if not hasBody or frame.lying then
		-- jambes seules, corps allongé : on amincit ou on épaissit l'existant
		if shape.peel then
			for i = 1, N do mask[i] = cls[i] ~= 0 and cls[i] ~= BLOOD and cls[i] ~= WHITE scratch[i] = mask[i] end
			peel(mask)
			for i = 1, N do if scratch[i] and not mask[i] then rgb[i], cls[i] = 0, 0 end end
		end
	else
		-- éclaboussures et éclats projetés loin du corps : laissés en place
		local loose = {}
		for y = 0, h - 1 do
			for x = 0, w - 1 do
				local i = y * W + x + O
				if (cls[i] == BLOOD or cls[i] == WHITE) and abs(-(x - HX) * UY + (y - HY) * UX) > 6 then
					loose[#loose + 1] = { i, rgb[i], cls[i] }
					trunk[i] = false
				end
			end
		end
		shiftArms(shape.trunkU)
		warpTrunk(shape.trunkU, shape.trunkV)
		if (kit.base or kit.category) ~= 'sprinter' then
			for i = 1, N do
				if cls[i] ~= 0 and not face[i] and (cls[i - W] == 0 or cls[i + W] == 0
					or cls[i - 1] == 0 or cls[i + 1] == 0) then
					rgb[i], cls[i] = kit.outline, DARK
				end
			end
		end
		if frame.upright then
			-- orbites : la rangée du haut du visage
			local first
			for i = 1, N do
				if face[i] then
					local row = floor((i - 1) / W)
					first = first or row
					if row > first then break end
					if cls[i] ~= 0 then rgb[i] = kit.socket end
				end
			end
		end
		if frame.standing then
			if not frame.noArms then shapeArms(frame, kit) end
		else
			for i = 1, N do mask[i] = layerCls[i] ~= 0 end
			if shape.peel then peel(mask) end
			for i = 1, N do if mask[i] then rgb[i], cls[i] = layer[i], layerCls[i] end end
		end
		for _, spot in ipairs(loose) do rgb[spot[1]], cls[spot[1]] = spot[2], spot[3] end
	end
	if shape.fatten and not frame.standing then fatten(kit.outline) end
	if hasBody and (not kit.base or BASE_FEATURES[kit.category]) then drawFeatures(frame, kit) end
	sowBlood(frame, kit)
	if hasBody and kit.base then drawBoss(frame, kit) end -- après le sang : attributs nets
end

-- ---------------------------------------------------------------------------
-- Soldats : treillis camouflé, casque à lunettes, porte-plaques tan, sac à dos.
-- La vision nocturne supprime la teinte : le casque et le porte-plaques sont CLAIRS sur
-- un treillis sombre, et la silhouette se lit sans la couleur. Aucun drapeau ni insigne.
-- ---------------------------------------------------------------------------

local GEAR = {}
for name, color in pairs({
	helmet = { 184, 160, 114 }, helmetLight = { 216, 196, 150 }, helmetShade = { 132, 112, 78 },
	goggles = { 28, 30, 36 }, glint = { 150, 196, 206 },
	vest = { 170, 138, 92 }, vestLight = { 194, 164, 116 }, pouch = { 118, 94, 62 },
	pack = { 128, 118, 76 }, packLight = { 158, 146, 98 }, packShade = { 78, 72, 48 },
	seam = { 30, 25, 22 },
}) do GEAR[name] = pack(color) end

-- Quatre teintes de treillis : fond, taches sombres, brunes, claires.
local CAMO = {
	green = { pack({ 92, 100, 62 }), pack({ 54, 70, 44 }), pack({ 100, 76, 50 }), pack({ 146, 134, 94 }) },
	brown = { pack({ 128, 110, 74 }), pack({ 76, 82, 50 }), pack({ 92, 64, 44 }), pack({ 170, 152, 110 }) },
}
-- Tirage des taches : le fond domine.
local CAMO_MIX = { 1, 2, 1, 3, 2, 1, 4, 1, 2, 3, 1 }

--- Tissu camouflé à la place des pixels de vêtement. Les taches sont repérées sur le
-- corps (u, v), pas sur l'image : elles ne fourmillent pas pendant la marche. La clarté
-- du pixel du jeu est gardée, donc son modelé.
local function camouflage(camo)
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = y * W + x + O
			local matter = cls[i]
			if matter == JACKET or matter == SHIRT or matter == PANTS then
				local dx, dy = x - HX, y - HY
				local u, v = dx * UX + dy * UY, -dx * UY + dy * UX
				local a, b = floor((u + 0.55 * v + 64) / 2.3), floor((v - 0.45 * u + 64) / 2.1)
				local tone = camo[CAMO_MIX[(a * 7 + b * 13 + a * b * 3) % #CAMO_MIX + 1]]
				local r, g, bb = unpackColor(rgb[i])
				local light = max(r, g, bb) / (matter == JACKET and 130 or matter == SHIRT and 140 or 75)
				light = max(0.72, min(1.15, light))
				r, g, bb = unpackColor(tone)
				rgb[i] = (min(255, round(r * light)) * 256 + min(255, round(g * light))) * 256
					+ min(255, round(bb * light))
			end
		end
	end
end

--- Rectangle aux coins cassés dans le repère du corps, cerné d'un trait sombre s'il est
-- demandé.
local function plate(u0, v0, u1, v1, color, edge)
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local dx, dy = x - HX, y - HY
			local u, v = dx * UX + dy * UY, -dx * UY + dy * UX
			local i = y * W + x + O
			local corner = edge and min(u - u0, u1 - u) + min(v - v0, v1 - v) < 0.8
			if u >= u0 and u <= u1 and v >= v0 and v <= v1 and not corner then
				rgb[i], cls[i] = color, RAG
			elseif edge and u >= u0 - 1 and u <= u1 + 1 and v >= v0 - 1 and v <= v1 + 1
				and min(u - u0, u1 - u) + min(v - v0, v1 - v) >= -1.2 then
				rgb[i], cls[i] = edge, DARK
			end
		end
	end
end

local function dome(u, v, r)
	local x, y = at(u, v)
	disc(nil, GEAR.seam, DARK, NOTHING, x, y, r + 0.9, r + 0.9, 1, 0)
	disc(nil, GEAR.helmetShade, RAG, NOTHING, x, y, r, r, 1, 0)
	disc(nil, GEAR.helmet, RAG, NOTHING, x - 0.3, y - 0.3, r - 0.7, r - 0.7, 1, 0)
	disc(nil, GEAR.helmetLight, RAG, NOTHING, x - 0.8, y - 0.8, r * 0.4, r * 0.4, 1, 0)
end

--- Lunettes relevées sur l'avant du casque : bandeau sombre, deux reflets.
local function goggles(u, v)
	plate(u - 2.8, v - 0.5, u + 2.8, v + 0.5, GEAR.goggles)
	plate(u - 1.8, v - 0.5, u - 1, v + 0.1, GEAR.glint)
	plate(u + 1, v - 0.5, u + 1.8, v + 0.1, GEAR.glint)
end

--- Sac à dos : rabat clair, deux sangles.
local function backpack(u, v0, v1)
	plate(-u, v0, u, v1, GEAR.pack, GEAR.seam)
	plate(-u + 1, v0 + 0.3, u - 1, v0 + 1.4, GEAR.packLight)
	plate(-2, v0 + 1.4, -1.2, v1, GEAR.packShade)
	plate(1.2, v0 + 1.4, 2, v1, GEAR.packShade)
end

--- Porte-plaques vu de face : bretelles, plaque tan, trois poches à chargeurs.
local function carrier(v0, v1)
	for side = -1, 1, 2 do
		plate(side * 2.8 - 0.8, v0 - 1.8, side * 2.8 + 0.8, v0 + 1, GEAR.vest)
	end
	plate(-3.6, v0, 3.6, v1, GEAR.vest, GEAR.seam)
	plate(-2.4, v0 + 0.6, 2.4, v0 + 1.6, GEAR.vestLight)
	for u = -2.4, 2.5, 2.4 do plate(u - 0.7, v1 - 3, u + 0.7, v1 - 0.8, GEAR.pouch) end
end

--- Équipement d'un soldat debout, de l'arrière vers l'avant : sac, épaulières du
-- porte-plaques, casque. Le casque laisse voir les épaules et le sac.
local function standingGear(upright)
	backpack(3.8, 2.8, 6.4)
	for side = -1, 1, 2 do
		plate(side * 5.2 - 1, -1, side * 5.2 + 1, 2.4, GEAR.vest, GEAR.seam)
	end
	dome(0, -0.9, 3.2)
	if upright then goggles(0, -2.9) end
end

--- Équipement d'un corps couché. Sur le ventre on voit le sac, sur le dos la plaque.
local function lyingGear(frame, faceDown)
	local s = frame.stretch
	if faceDown then
		backpack(3.8, 1.2 * s, 9.5 * s)
	else
		carrier(1.2 * s, 9.5 * s)
	end
	if frame.group == 'death_2' then -- tête détruite : le casque a roulé à côté
		local u = -9
		local x = at(u, 1)
		if x < 4 or x >= w - 4 then u = 9 end
		dome(u, 1, 3.2)
		goggles(u, -0.4)
	else
		local v = faceDown and -4.6 or -5.8
		dome(0, v, faceDown and 3.8 or 3.3)
		goggles(0, v + 1.4)
	end
end

local function drawSoldier(frame, kit)
	local left, right, top, bottom, middle
	if frame.standing then left, right, top, bottom, middle = eraseArms() end
	if left then
		darkenSockets(frame, kit)
		if not frame.noArms then
			armsForward(frame, kit, left, right, top, bottom, middle, CAMO.green[1])
		end
	end
	local hasBody = false
	if frame.legsOnly then
		HX, HY, UX, UY = 0, 0, 1, 0
	else
		splitArms()
		setTrunk()
		hasBody = setBody(frame)
		if not hasBody then HX, HY, UX, UY = 0, 0, 1, 0 end
	end
	camouflage(CAMO.green)
	sowBlood(frame, kit)
	if not hasBody then return end
	if frame.lying then lyingGear(frame, FACE_DOWN[frame.group])
	else standingGear(frame.upright) end
end

-- ---------------------------------------------------------------------------
-- Attributs des boss, dans le repère du corps (u : épaules, v : avant -> arrière).
-- La vision nocturne supprime la teinte : chaque boss se reconnaît à la forme et à la
-- place de ce qui est CLAIR sur lui.
-- ---------------------------------------------------------------------------

local B = {}
for name, color in pairs({
	leather = { 122, 62, 44 }, leatherDark = { 70, 32, 26 }, strap = { 214, 196, 164 },
	steel = { 150, 160, 172 }, steelLight = { 226, 234, 240 }, steelDark = { 74, 82, 96 },
	hot = { 255, 150, 40 }, hotCore = { 255, 240, 190 },
	egg = { 214, 120, 132 }, eggLight = { 252, 212, 206 }, embryo = { 96, 20, 36 },
	bone = { 236, 228, 200 }, boneShade = { 150, 140, 112 },
	brass = { 204, 160, 62 }, brassLight = { 250, 222, 130 }, iron = { 52, 50, 56 },
	flesh = { 168, 40, 36 }, fleshLight = { 226, 96, 78 },
	vein = { 30, 22, 40 }, bile = { 120, 236, 110 }, bileCore = { 224, 255, 214 },
	cap = { 186, 172, 74 }, capLight = { 236, 226, 140 }, capDark = { 96, 84, 30 },
}) do B[name] = pack(color) end

local BOSS_DRAW = {}

function BOSS_DRAW.boss_boucher(dot, line, on, frame)
	-- tablier de cuir barré de sangles claires, échine en feu dans le dos, crochet
	for v = 0.4, 3.0, 0.7 do line(-4.6, v, 4.6, v, B.leather, 2) end
	line(-4.8, -0.2, 4.8, 3.4, B.strap, 1)
	line(4.8, -0.2, -4.8, 3.4, B.strap, 1)
	for v = 4.0, 7.6, 1.8 do
		dot(0, v, 1.5, B.leatherDark) dot(0, v, 1.0, frame.dead and B.leatherDark or B.hot)
		if not frame.dead then dot(0, v, 0.4, B.hotCore) end
	end
	line(7.6, 2.0, 9.6, -3.2, B.iron, 2)
	line(9.6, -3.2, 7.4, -4.6, B.steelLight, 1)
end

function BOSS_DRAW.boss_couveuse(dot, line, on, frame)
	for _, egg in ipairs({ { -5.2, 4.6, 2.4 }, { 5.0, 4.4, 2.2 }, { 0, 6.6, 2.8 },
		{ -2.6, 8.8, 1.8 }, { 2.8, 8.6, 1.9 }, { 7.2, 1.2, 1.4 }, { -7.0, 1.4, 1.5 } }) do
		local u, v, r = egg[1], egg[2], egg[3]
		dot(u, v, r + 0.8, B.embryo) dot(u, v, r, B.egg)
		dot(u - 0.5, v - 0.5, r * 0.55, B.eggLight)
		if not frame.dead then dot(u + 0.3, v + 0.4, 0.6, B.embryo) end
	end
end

function BOSS_DRAW.boss_sonneur(dot, line, on, frame)
	-- couronne d'os autour de la tête, chaîne en travers des épaules, cloche dans le dos
	for _, spike in ipairs({ { -5.6, -2.2 }, { -4.0, -5.0 }, { 0, -6.4 }, { 4.0, -5.0 }, { 5.6, -2.2 } }) do
		line(spike[1] * 0.6, spike[2] * 0.6, spike[1] * 1.25, spike[2] * 1.2, B.bone, 1)
		dot(spike[1] * 1.25, spike[2] * 1.2, 0.8, B.bone)
	end
	for u = -7, 7, 2 do
		dot(u, 2.2 + (u % 4 == 1 and 0.5 or -0.3), 1.1, B.iron)
		dot(u, 2.2 + (u % 4 == 1 and 0.5 or -0.3), 0.5, B.steelLight)
	end
	dot(0, 6.4, 3.4, B.iron) dot(0, 6.4, 2.7, B.brass) dot(-0.7, 5.7, 1.3, B.brassLight)
	dot(0, 7.0, 0.7, B.iron)
end

function BOSS_DRAW.boss_blinde(dot, line, on, frame)
	-- carapace anti-émeute : épaulières, dossière rayée, casque à visière
	for side = -1, 1, 2 do
		dot(side * 7.2, 1.0, 3.3, B.steelDark) dot(side * 7.2, 0.8, 2.6, B.steel)
		dot(side * 7.2 - 0.6, 0.2, 1.1, B.steelLight)
		line(side * 5.6, 3.4, side * 9.0, 3.4, B.steelDark, 1)
	end
	for v = 3.0, 7.4, 0.7 do line(-4.4, v, 4.4, v, B.steel, 2) end
	line(-4.4, 2.6, 4.4, 2.6, B.steelDark, 1)
	line(-4.4, 5.2, 4.4, 5.2, B.steelDark, 1)
	line(-3.4, 4.0, 3.4, 4.0, B.steelLight, 1)
	line(-3.4, 6.6, 3.4, 6.6, B.steelLight, 1)
	if frame.group ~= 'death_2' then
		dot(0, -0.6, 4.0, B.steelDark) dot(0, -0.6, 3.2, B.steel)
		line(-2.6, -3.0, 2.6, -3.0, B.steelLight, 2)
		dot(-1.0, -1.4, 0.9, B.steelLight)
	end
end

function BOSS_DRAW.boss_ecorche(dot, line, on, frame)
	-- chair à vif, lames d'os aux avant-bras, échine blanche saillante
	for side = -1, 1, 2 do
		line(side * 1.4, 0.6, side * 5.4, 2.6, B.flesh, 2)
		line(side * 1.4, 3.0, side * 4.6, 5.0, B.flesh, 2)
		line(side * 1.6, 1.0, side * 5.0, 2.6, B.fleshLight, 1)
		if frame.standing then
			line(side * 5.6, 0.6, side * 8.2, -3.6, B.boneShade, 2)
			line(side * 8.2, -3.6, side * 6.8, -8.6, B.bone, 1)
			line(side * 7.4, -4.6, side * 9.6, -6.4, B.bone, 1)
		end
	end
	for v = 1.2, 8.4, 1.8 do
		line(-1.5, v - 0.5, 1.5, v - 0.5, B.boneShade, 1)
		dot(0, v, 0.8, B.bone)
	end
end

function BOSS_DRAW.boss_goule(dot, line, on, frame)
	-- veines noires rayonnant de nodules verts qui battent : ils la recousent
	for _, vein in ipairs({ { -6.8, -0.6 }, { 6.8, -0.4 }, { -5.0, 7.6 }, { 5.2, 7.4 }, { 0, 9.0 } }) do
		line(0, 3.6, vein[1], vein[2], B.vein, 1)
	end
	for _, node in ipairs({ { 0, 3.6, 2.6 }, { -5.4, 1.0, 1.4 }, { 5.6, 1.4, 1.3 }, { -3.0, 7.2, 1.2 },
		{ 3.4, 7.0, 1.2 } }) do
		local u, v, r = node[1], node[2], node[3]
		dot(u, v, r + 0.8, B.vein)
		if not frame.dead then
			dot(u, v, r, B.bile) dot(u - 0.3, v - 0.3, r * 0.55, B.bileCore)
		end
	end
end

function BOSS_DRAW.boss_brumeux(dot, line, on, frame)
	-- chapeaux de champignons sur le dos et les épaules, percés de pores clairs
	for _, cap in ipairs({ { -5.4, 1.6, 3.0 }, { 5.6, 2.2, 2.6 }, { -1.2, 5.8, 3.8 },
		{ 3.8, 7.4, 2.2 }, { -4.6, 7.8, 1.9 }, { 7.6, -1.4, 1.5 } }) do
		local u, v, r = cap[1], cap[2], cap[3]
		dot(u, v, r + 0.8, B.capDark) dot(u, v, r, B.cap)
		dot(u - 0.5, v - 0.6, r * 0.5, B.capLight)
		dot(u + r * 0.35, v + r * 0.3, 0.5, B.capDark)
		dot(u - r * 0.4, v + r * 0.4, 0.5, B.capDark)
	end
end

drawBoss = function(frame, kit)
	local stretch, lying = frame.stretch, frame.lying
	local protect = {}
	if lying then for i = 1, N do protect[i] = cls[i] == 0 end end
	local function on(u, v) return at(u, v * stretch) end
	local function dot(u, v, r, color)
		local x, y = on(u, v)
		disc(nil, color, RAG, protect, x, y, r, r, 1, 0)
	end
	local function line(u0, v0, u1, v1, color, width)
		local x0, y0 = on(u0, v0)
		local x1, y1 = on(u1, v1)
		clear(mask)
		limb(mask, x0, y0, x1, y1, width)
		put(mask, color, RAG, protect)
	end
	BOSS_DRAW[kit.category](dot, line, on, frame)
end

-- ---------------------------------------------------------------------------
-- Soldats morts du décor : le cadavre du jeu (player_death_*), habillé en soldat. Mêmes
-- dimensions que les corps `merc_death_*` de la carte, qu'ils remplacent (world_art.lua).
-- ---------------------------------------------------------------------------

painter.CORPSE_POSES = { '1_15', '2_13', '3_8', '4_16' }
painter.CORPSE_CAMOS = { 'green', 'brown' }
local corpseList

--- Images de la planche textures/world/ds_soldiers : { name, group, source, x, y, w, h }.
function painter.corpseFrames()
	if corpseList then return corpseList end
	local bySource = {}
	for _, frame in ipairs(painter.frames()) do
		if not frame.pose then bySource[frame.source] = frame end
	end
	local list, x, height = { w = 0, h = 0 }, PAD, 0
	for _, camo in ipairs(painter.CORPSE_CAMOS) do
		for _, pose in ipairs(painter.CORPSE_POSES) do
			local from = bySource['player_death_' .. pose]
			list[#list + 1] = { name = 'ds_soldier_' .. camo .. '_death_' .. pose, camo = camo,
				group = from.group, source = from.source, body = from.body, lying = true,
				stretch = 1, dead = true, x = x, y = PAD, w = from.w, h = from.h }
			x, height = x + from.w + PAD, max(height, from.h)
		end
	end
	list.w, list.h = x, height + 2 * PAD
	corpseList = list
	return list
end

--- Peint la planche des soldats morts -> octets RVBA. `crop(frame)` rend le morceau de
-- l'image du jeu frame.source. Peau et sang gardent les couleurs du jeu.
function painter.corpses(crop)
	local frames = painter.corpseFrames()
	local empty, boots = pixels.pack(0, 0, 0, 0), pack({ 112, 86, 58 })
	local cells = {}
	for i = 1, frames.w * frames.h do cells[i] = empty end
	for _, frame in ipairs(frames) do
		local piece = crop(frame)
		if piece.w ~= frame.w or piece.h ~= frame.h then
			error('image du jeu d\'une autre taille : ' .. frame.source, 0)
		end
		resize(frame.w, frame.h)
		for i = 1, N do rgb[i], cls[i] = 0, 0 end
		for y = 0, h - 1 do
			for x = 0, w - 1 do
				local r, g, b, a = pixels.get(piece, x, y)
				if a >= 128 then
					local color, i = (r * 256 + g) * 256 + b, y * W + x + O
					local matter = classify(color, false)
					rgb[i], cls[i] = matter == BOOTS and boots or color, matter
				end
			end
		end
		splitArms()
		setTrunk()
		setBody(frame)
		camouflage(CAMO[frame.camo])
		lyingGear(frame, frame.group == 'death_4')
		for y = 0, h - 1 do
			local out = (frame.y + y) * frames.w + frame.x + 1
			for x = 0, w - 1 do
				local i = y * W + x + O
				if cls[i] ~= 0 then
					local r, g, b = unpackColor(rgb[i])
					cells[out + x] = pixels.pack(r, g, b, 255)
				end
			end
		end
	end
	return pixels.join(cells, frames.w * frames.h)
end

-- ---------------------------------------------------------------------------
-- Images source
-- ---------------------------------------------------------------------------

--- Donne au personnage des gestes subis la tête et le haut du zombie debout, en couleurs
-- source : chauve et torse nu sous un gilet, il redevenait un ennemi ordinaire en tombant.
-- Bras, jambes et contour inchangés. `colors` : couleur ou false, ligne par ligne.
-- Rend le centre de la tête { x, y }.
local function dress(frame, colors)
	local headX, headY, hipX, hipY
	if frame.head then
		headX, headY, hipX, hipY = unpack(frame.head)
	else
		local count, sumX, sumY = 0, 0, 0
		for k = 1, frame.w * frame.h do
			if colors[k] == SCALP then
				count, sumX, sumY = count + 1, sumX + (k - 1) % frame.w, sumY + floor((k - 1) / frame.w)
			end
		end
		if count < SCALP_MIN then error('tête introuvable : ' .. frame.source, 0) end
		headX, headY = sumX / count, sumY / count
		hipX, hipY = headX, headY
	end
	local lying, down = headX ~= hipX or headY ~= hipY, hipY >= headY and 1 or -1
	local faceDown = FACE_DOWN[frame.group]
	local head = not lying and data.HEAD_UPRIGHT or faceDown and data.HEAD_FACE_DOWN or data.HEAD_FACE_UP
	local length, belly = abs(hipY - headY) - NECK, data.BELLY_FROM[frame.name] or 0.5
	for k = 1, frame.w * frame.h do
		local color = colors[k]
		if color then
			local matter = classify(color, true)
			local flesh = matter == SKIN or matter == JACKET
			local dx, dy = (k - 1) % frame.w - headX, floor((k - 1) / frame.w) - headY
			local a, b = dx / 4.6, dy / 5.6
			if a * a + b * b <= 1 and (flesh or color == SHADOW) then
				-- couché : la ligne 4 est au centre de la tête, on lit vers le cou
				local col = floor(dx + 4)
				local row = lying and round(4 - dy * down) or round(dy + 5)
				local ink = head[row + 1] and col >= 0 and col < 8 and head[row + 1]:sub(col + 1, col + 1)
				colors[k] = pack(data.HEAD_INK[ink] or data.HEAD_INK.D)
			elseif flesh and not faceDown
				and abs(dx - (lying and (hipX - headX) * (dy / (hipY - headY)) or 0)) <= 4.6 then
				-- poitrine et ventre nus -> tissu ; les bras sont plus écartés
				local v = dy * down - NECK
				local bare
				if lying then bare = belly <= v and v <= length + 2
				else bare = dy < -5 and BARE_BACK[frame.group] end
				if bare then colors[k] = floor(color / 65536) > 185 and VEST or VEST_DARK end
			end
		end
	end
	return { headX, headY }
end

--- Prépare toutes les images source. `crop(frame)` rend le morceau { w, h, bytes } de
-- l'image du jeu frame.source. Résultat à passer à paint(), pour les six classes.
function painter.prepare(crop)
	local sources, colors = { unknown = {} }, {}
	for index, frame in ipairs(painter.frames()) do
		if frame.pose then break end -- composées à partir des images précédentes
		local piece = crop(frame)
		if piece.w ~= frame.w or piece.h ~= frame.h then
			error('image du jeu d\'une autre taille : ' .. frame.source, 0)
		end
		for y = 0, frame.h - 1 do
			for x = 0, frame.w - 1 do
				local r, g, b, a = pixels.get(piece, x, y)
				colors[y * frame.w + x + 1] = a >= 128 and (r * 256 + g) * 256 + b
			end
		end
		local source = { colors = {}, matters = {}, head = frame.gesture and dress(frame, colors) }
		for k = 1, frame.w * frame.h do
			local color, matter, guessed = colors[k], 0, false
			if color then matter, guessed = classify(color, frame.gesture) end
			if guessed then sources.unknown[color] = frame.source end
			source.colors[k], source.matters[k] = color or 0, matter
		end
		sources[index] = source
	end
	return sources
end

-- ---------------------------------------------------------------------------
-- Poses d'animation : le corps de la classe, sans ses bras, recomposé dans une image plus
-- grande avec la tête, les bras et les poches placés pour le geste. Repère (u, v) : u > 0
-- vers la droite du zombie, v < 0 vers l'avant.
-- ---------------------------------------------------------------------------

--- Charge une image source et l'habille comme sur la planche.
local function render(frame, source, kit)
	resize(frame.w, frame.h)
	for i = 1, N do rgb[i], cls[i] = 0, 0 end
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local k, i = y * w + x + 1, y * W + x + O
			local matter = source.matters[k]
			if matter ~= 0 then rgb[i], cls[i] = kit.recolor(source.colors[k], matter), matter end
		end
	end
	if kit.category == 'soldier' then drawSoldier(frame, kit)
	elseif kit.shape then drawShaped(frame, kit) else drawNormal(frame, kit) end
end

--- Pixels de l'image en cours, en liste { x, y, couleur, matière }.
local function grab()
	local list = {}
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = y * W + x + O
			if cls[i] ~= 0 then list[#list + 1] = { x, y, rgb[i], cls[i] } end
		end
	end
	return list
end

local function paste(list, dx, dy, keep)
	for _, p in ipairs(list) do
		local x, y = p[1] + dx, p[2] + dy
		if x >= 0 and x < w and y >= 0 and y < h and (not keep or keep(p[1], p[2])) then
			local i = y * W + x + O
			rgb[i], cls[i] = p[3], p[4]
		end
	end
end

--- Épaules, repos des mains et allure des bras de chaque classe.
local LIMBS = {
	normal = { shoulder = 5.5, rest = { 3.0, -9.0 }, width = 2, fist = 1.3 },
	sprinter = { shoulder = 5.0, rest = { 4.5, -10.0 }, width = 1, fist = 0.8, fingers = true },
	tank = { shoulder = 9.0, rest = { 8.6, -9.0 }, width = 4, fist = 2.7 },
	spitter = { shoulder = 7.0, rest = { 8.0, 3.5 }, width = 2, fist = 1.3 },
	exploder = { shoulder = 6.5, rest = { 11.5, -0.5 }, width = 2, fist = 1.4 },
	screamer = { shoulder = 5.0, rest = { 10.0, 6.0 }, width = 1, fist = 0.8, fingers = true },
}

--- Bras de l'épaule à la main (u, v), dans le style de la classe.
local function poseArm(kit, side, u, v, bend)
	local category = kit.base or kit.category
	local style = LIMBS[category] or LIMBS.normal
	local x0, y0 = at(side * style.shoulder, 1.2)
	local x1, y1 = at(side * u, v)
	x1, y1 = max(1, min(w - 2, x1)), max(1, min(h - 2, y1))
	local color = category == 'screamer' and C.PALE_ARM
		or (category == 'normal' or category == 'sprinter' or category == 'soldier') and kit.skin
		or kit.skinDark
	clear(mask)
	local elbowX, elbowY = (x0 + x1) / 2 + side * (bend or 1.8), (y0 + y1) / 2
	limb(mask, x0, y0, elbowX, elbowY, style.width)
	limb(mask, elbowX, elbowY, x1, y1, style.width)
	if style.fingers then
		for _, finger in ipairs({ { -1.6, -1.2 }, { 0, -1.8 }, { 1.6, -1.2 } }) do
			limb(mask, x1, y1, x1 + finger[1], y1 + (v > 1 and -finger[2] or finger[2]), 1)
		end
	end
	disc(mask, 0, 0, NOTHING, x1, y1, style.fist, style.fist, 1, 0)
	for i = 1, N do if guard[i] then mask[i] = false end end
	outlineAround(mask, kit.outline, guard)
	put(mask, color, SKIN, guard)
	if category == 'soldier' then -- manche jusqu'au poignet
		clear(mask)
		limb(mask, x0, y0, elbowX, elbowY, 2)
		limb(mask, elbowX, elbowY, (elbowX + 2 * x1) / 3, (elbowY + 2 * y1) / 3, 2)
		put(mask, CAMO.green[1], JACKET, guard)
	else
		disc(nil, kit.skin, SKIN, guard, x1, y1, style.fist * 0.7, style.fist * 0.7, 1, 0)
	end
end

--- Découpe la tête et la repose décalée de (du, dv) ; `guard` la protège ensuite des bras.
local function moveHead(kit, du, dv)
	local r = (kit.base or kit.category) == 'screamer' and 5.0 or 4.0
	if kit.category == 'soldier' then r = 4.4 end
	local head, fill = {}, nil
	local bx, by = at(0, r + 1.5)
	bx, by = round(bx), round(by)
	if bx >= 0 and bx < w and by >= 0 and by < h then
		local c = cls[by * W + bx + O] -- jamais une couleur claire : elle ferait un croissant
		if c == JACKET or c == SHIRT or c == DARK then fill = rgb[by * W + bx + O] end
	end
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = y * W + x + O
			local c = cls[i] -- braises, poches et plaques restent sur le corps
			if c ~= 0 and c ~= EMBER and c ~= SAC and c ~= BONE
				and (x - HX) * (x - HX) + (y - HY) * (y - HY) <= r * r then
				head[#head + 1] = { x, y, rgb[i], cls[i] }
				rgb[i], cls[i] = fill or kit.outline, DARK
			end
		end
	end
	local ax, ay = at(du, dv)
	local dx, dy = round(ax - HX), round(ay - HY)
	clear(mask)
	for _, p in ipairs(head) do
		local x, y = p[1] + dx, p[2] + dy
		if x >= 0 and x < w and y >= 0 and y < h then mask[y * W + x + O] = true end
	end
	outlineAround(mask, kit.outline, NOTHING)
	paste(head, dx, dy)
	for i = 1, N do guard[i] = mask[i] end
	return HX + dx, HY + dy
end

--- Braise de l'explosif, de rayon r.
local function ember(r)
	local x, y = at(0, 4.0)
	disc(nil, C.EMBER_RIM, EMBER, guard, x, y, r + 1, r + 1, 1, 0)
	disc(nil, C.EMBER, EMBER, guard, x, y, r, r, 1, 0)
	disc(nil, C.EMBER_CORE, EMBER, guard, x, y, r * 0.66, r * 0.66, 1, 0)
end

--- Réglages d'une pose : bras gauche et droit { u, v }, tête, recul du corps.
local function poseOf(frame, kit)
	local category = kit.base or kit.category
	local style = LIMBS[category] or LIMBS.normal
	local s, ru, rv = style.shoulder, style.rest[1], style.rest[2]
	local group, i = frame.group, frame.index
	if group == 'pose_gait' then
		local variant, beat = floor((i - 1) / 4), (i - 1) % 4
		local swing = SWAY[beat]
		local hang, reach = { s + 2.0, 6.5 + swing }, { ru, rv - swing }
		if variant == 0 then
			return { left = hang, right = reach, du = -2.8, dv = -0.5 + 0.5 * swing, body = { -abs(swing), 0 } }
		elseif variant == 1 then
			return { left = reach, right = hang, du = 2.8, dv = -0.5 - 0.5 * swing, body = { abs(swing), 0 } }
		end
		return { left = { s + 2.5, 1.0 + 2 * swing }, right = { s + 2.5, 1.0 - 2 * swing },
			du = 2.0 * swing, dv = -2.0 + abs(swing), body = { 0, 0 } }
	elseif group == 'pose_wake' then
		if i == 1 then
			return { left = { s + 7.0, -3.0 }, right = { s + 7.0, -3.0 }, du = 0, dv = 2.5, body = { 0, 1 } }
		end
		local turn = i == 2 and -1 or 1
		return { left = { s + 3.0, 0.0 }, right = { s + 3.0, 0.0 }, du = 3.2 * turn, dv = -1.0, body = { 0, 0 } }
	elseif group == 'pose_wind' then
		-- bras en croix, pinces ouvertes, puis les deux griffes devant : le corps ne recule pas
		if i == 1 then
			return { left = { s + 10.0, 2.0 }, right = { s + 10.0, 2.0 }, du = 0, dv = -1.0, body = { 0, 0 } }
		elseif i == 2 then
			return { left = { s + 9.0, -9.0 }, right = { s + 9.0, -9.0 }, du = 0, dv = -1.5, body = { 0, -1 } }
		end
		return { left = { 3.0, -14.0 }, right = { 3.0, -14.0 }, du = 0, dv = -3.5, body = { 0, -2 } }
	end
	if group == 'pose_idle' then
		-- un bras pend plus bas que l'autre ; d'une image à la suivante, rien ne saute
		local left, right = { s + 2.0, 3.0 }, { s + 2.0, 2.0 }
		if i <= 2 then
			return { left = left, right = right, du = 0, dv = i == 1 and 0 or -1.0, body = { 0, 0 } }
		end
		local turn = (i == 3 or i == 5) and -1 or 1
		return { left = left, right = right, du = (i <= 4 and 1.4 or 2.8) * turn, dv = -0.5, body = { 0, 0 } }
	elseif group == 'pose_bang' then
		if i == 1 then
			return { left = { s + 5.0, 0.0 }, right = { s + 5.0, 0.0 }, du = 0, dv = 2.0, body = { 0, 3 } }
		elseif i == 2 then
			return { left = { s + 2.5, -7.0 }, right = { s + 2.5, -7.0 }, du = 0, dv = 0, body = { 0, 0 } }
		end
		return { left = { 2.5, -13.0 }, right = { 2.5, -13.0 }, du = 0, dv = -3.0, body = { 0, -3 } }
	end
	-- annonce d'un spécial : paliers 1 à 3, puis le lâcher (4)
	local k = min(i, 3)
	if category == 'spitter' then
		if i == 4 then
			return { left = { s + 1, 7 }, right = { s + 1, 7 }, du = 0, dv = -4.0, body = { 0, -2 } }
		end
		return { left = { s + 1 + k, 4 - k }, right = { s + 1 + k, 4 - k }, du = 0, dv = k, body = { 0, k - 1 } }
	elseif category == 'exploder' then
		return { left = { ru + 0.5 * k, rv - 1.5 * k }, right = { ru + 0.5 * k, rv - 1.5 * k },
			du = 0, dv = 0.5 * k, body = { 0, 0 } }
	elseif category == 'screamer' then
		local shake = i == 4 and 1 or 0
		return { left = { s + 3 + 2 * k + shake, 9 - k }, right = { s + 3 + 2 * k - shake, 9 - k },
			du = shake, dv = 1.0 + 1.5 * k, body = { 0, k } }
	end
	return { left = { s + 1 + 2 * k, 2 - 2 * k }, right = { s + 1 + 2 * k, 2 - 2 * k },
		du = 0, dv = 0.7 * k, body = { 0, k } }
end

--- Jambes dont une traîne : sa moitié reste au repos, en arrière, l'autre marche.
local function composeDrag(frame, kit, sources, frames)
	local rest
	for i, other in ipairs(frames) do
		if other.name == 'legs_walk_1' then rest = i break end
	end
	local function halfOf(index, frameOf)
		render(frameOf, sources[index], kit)
		return grab(), floor(frame.w / 2 - frameOf.w / 2), floor(frame.h / 2 - frameOf.h / 2), frameOf.w / 2
	end
	local moving, mx, my, mid = halfOf(frame.base, frames[frame.base])
	local still, sx, sy, smid = halfOf(rest, frames[rest])
	resize(frame.w, frame.h)
	for i = 1, N do rgb[i], cls[i] = 0, 0 end
	local left = frame.index <= 7
	paste(still, sx, sy + 4, function(x) return (x < smid) == left end)
	paste(moving, mx, my, function(x) return (x < mid) ~= left end)
end

-- ---------------------------------------------------------------------------
-- Amputés et rampants (scripts/maim.lua) : mêmes tête, torse et bras que les poses, plus ce
-- que le moteur ne sait pas dessiner : moignons, corps couché, taille arrachée, membres.
-- ---------------------------------------------------------------------------

local function clothColor(kit, source, matter)
	if kit.category == 'soldier' then return CAMO.green[1] end
	return kit.recolor(pack(source), matter)
end

--- Dessins au pixel des morceaux et des moignons (vus de dessus). Une lettre par pixel :
-- O contour ; l s S peau ; a c C veste ; p q Q pantalon ; k K botte ; B b os ; m M chair ;
-- H g G sang ; n viscères ; h cheveux ; e oeil.
local ARM_ART = {
	"........................",
	"........................",
	"........................",
	"........................",
	".......OOOO.............",
	".....OOaaaaOO...........",
	"...O.OaaaccccOO.........",
	"..OaOaaccccccclOO..O.O..",
	"..GaacccccCCCslllOOlOlO.",
	".gmmgcccCCCCssssllllslOO",
	"BBbMmgcCCCOOSSssssssOOlO",
	"bbBmMmGCOO..OOSSsssslllO",
	".gmMMgCO......OOSSssOOO.",
	"GHgmgcCO........OSOSslO.",
	".g.GOCOO.........O.OOsO.",
	"..G..O................O.",
	"..g.....................",
}
local LEG_ART = {
	"........................",
	"........................",
	"........................",
	".....OOOO...............",
	"....OppppOO.............",
	"..O.OpppppqOO...........",
	".OpOppppppqqpOO.........",
	"..qpGqqqqqqpppppOO......",
	".gmmgqqqqqQQqpppppOOOO..",
	"GHmBBbgqQQQQqqppppqOKKO.",
	".gbbBbmqQQOOQQqqqqqOKhKO",
	".HmMMmgQOO..OOQQqqQOKhKO",
	"GgmMmgQO......OOQQOOkkKO",
	".GgqGQqO........OOOkkkkO",
	"..gOQOO..........OOkkkOO",
	"..G.O.............OOOO..",
	"..g.....................",
}
local HEAD_ART = {
	"........................",
	"........................",
	"........................",
	"........................",
	"........................",
	"........................",
	"..........OOOOOO........",
	"........OOhhhhSlOO......",
	".......OhhhhhhSsllO.....",
	".....GOhhhShhsSOOslO....",
	"...GgmhhhhhhhsSSOesSO...",
	"..HgBbMhhhhhhsSsssOMO...",
	".GgBBmMShhhhhssSsOMBO...",
	"..gbmMMhhhhhsSSOeOMMO...",
	"..GgmmSShhhShSsOOsOO....",
	".g..GOSSShhSShsSSO......",
	"..g...OOSSSSSSSOO.......",
	"........OOOOOOO.........",
}
local SHOULDER_ART = {
	"..O.O.....",
	".OcOGO....",
	"OcGggGO...",
	".GgmmHgOBO",
	"OGgMbBBBBb",
	".GgmMbbbOO",
	"OcGgmmHG..",
	".OcOGgGH.g",
	"...O..g...",
}
local NECK_ART = {
	"....G.g....",
	"..GgGHgG...",
	".GHmmmmgG..",
	".gmMbBbMHg.",
	"GgmbBBBbmgG",
	".HmMbBbMmg.",
	"GgmmMbMmmHG",
	".GgmmmmmgG.",
	"..GgHgGgG.g",
	"g..G.g.G...",
	"......g....",
}
local WAIST_ART = {
	"..O.OO.O.OO.O...",
	".OcOccOcOccOcO..",
	"OGgGHgGgGHgGgGO.",
	".gmmmMbBbMmmmgG.",
	"GgmMMbBBBbMMmHg.",
	".GgmmMbbbMmmgG..",
	"..GgmHnnmgHnHgG.",
	".g.GhnnhHhnnhG..",
	"...GhnHgGhnHG.g.",
	"..g.GhhG.GhnG...",
	".....GG..GgG....",
	"..........g.....",
}
local TRAIL_ART = {
	"........gGGg............",
	"......gggggGGg..........",
	".....GgggMMgggG.........",
	"....GggmMMMmgggG........",
	"....GggMnnMmggGG........",
	"...GGggmMnnMgggGG.......",
	"..g.GgggmMMnnggG..g.....",
	".....GggGgmMnggG........",
	"......GgggGGgggG........",
	".....GgGggGggGgGG.g.....",
	"....GggGggGggGgG........",
	"...g.GgGgGggGgG.........",
	"......GgGgGggGG.........",
	".......GgGggGgG.........",
	"......GGgGggGgG.........",
	".....Gg.GggGgGG.g.......",
	"........GgG.GgG.........",
	".........GgG.gG.........",
	"....g...GgHG.G..........",
	"........GggG.GgG........",
	".........GG..GHG........",
	"..........g...G.........",
	".......GgG..............",
	"........G......g........",
	"...........GG...........",
	"...........gH...........",
	"............G...........",
	".......g................",
	"..........GgG...........",
	"...........G............",
	"........................",
	"............g...........",
}

local function shade(color, factor)
	local r, g, b = unpackColor(color)
	return pack({ min(255, floor(r * factor)), min(255, floor(g * factor)), min(255, floor(b * factor)) })
end

local function inks(kit)
	local cloth = clothColor(kit, { 97, 44, 68 }, JACKET)
	local pants = clothColor(kit, { 30, 50, 60 }, PANTS)
	return {
		O = { kit.outline, DARK },
		l = { shade(kit.skin, 1.2), SKIN }, s = { kit.skin, SKIN }, S = { shade(kit.skin, 0.7), SKIN },
		a = { shade(cloth, 1.3), JACKET }, c = { cloth, JACKET }, C = { shade(cloth, 0.65), JACKET },
		p = { shade(pants, 1.3), PANTS }, q = { pants, PANTS }, Q = { shade(pants, 0.68), PANTS },
		k = { C.BOOT, BOOTS }, K = { C.BOOT_LIT, BOOTS },
		B = { C.BONE_LIT, BONE }, b = { C.BONE_SHADE, BONE },
		m = { C.MEAT, BLOOD }, M = { C.MEAT_DARK, BLOOD },
		H = { C.ICHOR_LIGHT, BLOOD }, g = { C.ICHOR, BLOOD }, G = { C.ICHOR_DARK, BLOOD },
		n = { C.NERVE, BLOOD }, h = { C.HAIR, DARK }, e = { C.EYE, WHITE },
	}
end

local function dot(x, y, color, matter)
	if x < 0 or y < 0 or x >= w or y >= h then return end
	local i = y * W + x + O
	rgb[i], cls[i] = color, matter
end

--- Pose un dessin centré en (cx, cy) ; mirror : retourné de gauche à droite.
local function stamp(kit, art, cx, cy, mirror)
	local ink = inks(kit)
	local width = #art[1]
	local x0, y0 = floor(cx - width / 2 + 0.5), floor(cy - #art / 2 + 0.5)
	for row, line in ipairs(art) do
		for col = 1, width do
			local c = ink[line:sub(col, col)]
			if c then dot(x0 + (mirror and width - col or col - 1), y0 + row - 1, c[1], c[2]) end
		end
	end
end

--- Flaque sous un cadavre : bord festonné, sombre, coeur épais et reflets.
local function puddle(cx, cy, rx, ry)
	for y = floor(cy - ry - 3), floor(cy + ry + 3) do
		for x = floor(cx - rx - 3), floor(cx + rx + 3) do
			local dx, dy = (x - cx) / rx, (y - cy) / ry
			local angle = math.atan2(dy, dx)
			local edge = 1 + 0.16 * math.sin(angle * 5 + 1.3) + 0.11 * math.sin(angle * 9 + 4.0)
			local d = sqrt(dx * dx + dy * dy) / edge
			if d <= 1 then
				local color = d > 0.84 and C.ICHOR_DARK or C.ICHOR
				if d < 0.5 and dx + dy > -0.1 then color = C.ICHOR_DARK end
				if d > 0.62 and d < 0.8 and dx + dy < -0.55 then color = C.ICHOR_LIGHT end
				dot(x, y, color, BLOOD)
			end
		end
	end
end

--- Épaule arrachée : manche déchirée, chair et os.
local function shoulderStump(kit, side)
	local style = LIMBS[kit.base or kit.category] or LIMBS.normal
	local x, y = at(side * (style.shoulder + 0.5), 1.2)
	stamp(kit, SHOULDER_ART, x + side * 1.5, y + 0.5, side < 0)
end

local function stroke(x0, y0, x1, y1, width, color, matter, outline)
	clear(mask)
	limb(mask, x0, y0, x1, y1, width)
	for i = 1, N do if guard[i] then mask[i] = false end end
	outlineAround(mask, outline, guard)
	put(mask, color, matter, guard)
end

--- Réglages d'un corps couché ou amputé : bras { u, v } (false : arraché), tête, corps.
local function maimPose(kit, group, i)
	local style = LIMBS[kit.base or kit.category] or LIMBS.normal
	local s = style.shoulder
	if group == 'pose_crawl' then
		local far, back, mid, wide = { 4.0, -13.0 }, { s + 3.5, -1.0 }, { s + 3.0, -8.0 }, { s + 4.0, -5.0 }
		local p = ({
			{ left = far, right = back, du = -1, sway = -1 },
			{ left = mid, right = wide, du = 0, sway = 0 },
			{ left = back, right = far, du = 1, sway = 1 },
			{ left = wide, right = mid, du = 0, sway = 0 },
			{ left = wide, right = wide, du = 0, sway = 0 },
			{ left = { s + 4.5, -4.0 }, right = { s + 3.0, -6.0 }, du = 2, sway = 0 },
			{ left = { s + 6.0, -9.0 }, right = { s + 6.0, -9.0 }, du = 0, sway = 0 },
			{ left = { 2.5, -13.0 }, right = { 2.5, -13.0 }, du = 0, sway = 0, dv = -2 },
			{ left = { s + 6.0, -9.0 }, right = { s + 4.0, 5.0 }, du = 3.5, sway = 0, pool = true },
			{ left = { s + 7.0, -3.0 }, right = { s + 2.0, 7.0 }, du = -3.0, sway = 1, pool = true },
		})[i]
		p.prone, p.legs = true, false
		return p
	end
	if i == 28 then
		return { prone = true, legs = true, headless = true, pool = true, du = 0, sway = 0,
			left = { s + 6.0, -8.0 }, right = { s + 5.0, 4.0 } }
	end
	local lost, k = floor((i - 1) / 9), (i - 1) % 9 + 1 -- 0 gauche, 1 droit, 2 les deux
	local p
	if k <= 4 then
		local swing = SWAY[k - 1]
		p = { left = { s + 1.5, -8.0 + 2 * swing }, right = { s + 1.5, -8.0 - 2 * swing },
			du = 1.5 * swing + (lost == 0 and -1.5 or lost == 1 and 1.5 or 0), dv = -0.5,
			sway = lost == 0 and 1 or lost == 1 and -1 or swing }
	elseif k <= 6 then
		p = { left = { s + 2.5, 3.0 }, right = { s + 2.5, 3.0 }, du = k == 5 and -2.5 or 2.5,
			dv = 0, sway = k == 5 and -1 or 1 }
	elseif k <= 8 then
		p = k == 7 and { left = { s + 8.0, -3.0 }, right = { s + 8.0, -3.0 }, du = 0, dv = 3, sway = 0, push = 4 }
			or { left = { 2.5, -13.0 }, right = { 2.5, -13.0 }, du = 0, dv = lost == 2 and -6 or -3, sway = 0,
				push = lost == 2 and -4 or -3 }
	else
		p = { prone = true, legs = true, pool = true, du = 3.5, sway = 0,
			left = { s + 6.0, -8.0 }, right = { s + 5.0, 4.0 } }
	end
	if lost ~= 1 then p.left = false end
	if lost ~= 0 then p.right = false end
	return p
end

local function composeMaim(frame, kit, sources, frames)
	local base = {}
	for key, value in pairs(frames[frame.base]) do base[key] = value end
	base.noArms = true
	render(base, sources[frame.base], kit)
	local body, hx, hy, ux, uy = grab(), HX, HY, UX, UY
	local pose = maimPose(kit, frame.group, frame.index)
	local cloth = clothColor(kit, { 97, 44, 68 }, JACKET)
	local pants = clothColor(kit, { 30, 50, 60 }, PANTS)
	resize(frame.w, frame.h)
	for i = 1, N do rgb[i], cls[i], guard[i] = 0, 0, false end
	local ox = floor((frame.w - base.w) / 2) + pose.sway
	local oy = floor((frame.h - base.h) / 2) + (pose.push or 0)
	if pose.prone then oy = floor(frame.h / 2 - 9 - hy + 0.5) end
	HX, HY, UX, UY = hx + ox, hy + oy, ux, uy
	if pose.prone then
		if pose.pool then
			local x, y = at(pose.headless and 0 or 2.0, pose.headless and -3.0 or 4.0)
			puddle(x, y, 10.0, 8.0)
		end
		if pose.legs then
			for side = -1, 1, 2 do
				local x0, y0 = at(side * 2.5, 9.0)
				local x1, y1 = at(side * 5.0, 21.0)
				stroke(x0, y0, x1, y1, 3, pants, PANTS, kit.outline)
				disc(nil, kit.outline, DARK, guard, x1, y1 + 1, 2.0, 2.0, 1, 0)
			end
		end
		-- le dos, des épaules à la taille
		local x0, y0 = at(0, 3.0)
		local x1, y1 = at(-pose.sway * 1.5, 11.0)
		stroke(x0, y0, x1, y1, 7, cloth, JACKET, kit.outline)
		if not pose.legs then -- taille arrachée : chair, colonne, entrailles
			stroke(x1, y1 + 4, x1 + 2 - 3 * pose.sway, y1 + 10, 1, C.NERVE, BLOOD, C.ICHOR_DARK)
			stamp(kit, WAIST_ART, x1, y1 + 4)
		end
	end
	paste(body, ox, oy)
	local headX, headY
	if pose.headless then
		for y = 0, h - 1 do
			for x = 0, w - 1 do
				local i = y * W + x + O
				if (x - HX) * (x - HX) + (y - HY) * (y - HY) <= 18 then rgb[i], cls[i] = cloth, JACKET end
			end
		end
		stamp(kit, NECK_ART, HX, HY - 1.5)
		-- ce qui a giclé vers l'avant
		for _, d in ipairs({ { 1, -8 }, { 2, -8 }, { 1, -9 }, { -3, -10 }, { 4, -11 }, { -1, -13 }, { 3, -6 } }) do
			dot(floor(HX + d[1]), floor(HY + d[2]), d[2] % 2 == 0 and C.ICHOR or C.ICHOR_DARK, BLOOD)
		end
	else
		headX, headY = moveHead(kit, pose.du, pose.dv or -1.0)
	end
	for i = 1, N do guard[i] = guard[i] or cls[i] == BONE end
	if pose.left then poseArm(kit, -1, pose.left[1], pose.left[2]) else shoulderStump(kit, -1) end
	if pose.right then poseArm(kit, 1, pose.right[1], pose.right[2]) else shoulderStump(kit, 1) end
	if headX and not pose.left and not pose.right and not pose.prone then
		disc(nil, C.GORE, BLOOD, NOTHING, headX, headY - 3.0, 1.2, 0.9, 1, 0) -- il ne lui reste que les dents
	end
end

--- Traînée qui remplace les jambes, et membres au sol.
local function composePiece(frame, kit)
	resize(frame.w, frame.h)
	for i = 1, N do rgb[i], cls[i], guard[i] = 0, 0, false end
	if frame.group == 'pose_stump' then return stamp(kit, TRAIL_ART, frame.w / 2, frame.h / 2) end
	local art = ({ ARM_ART, LEG_ART, HEAD_ART })[frame.index]
	stamp(kit, art, frame.w / 2, frame.h / 2)
end

--- Griffes claires au bout des doigts, lisibles en vision nocturne ; à la détente,
-- trois traînées courbes de chaque côté, de la main armée jusqu'au point frappé.
local function claws(pose, swipe)
	for side = -1, 1, 2 do
		local u, v = (side < 0 and pose.left or pose.right)[1], (side < 0 and pose.left or pose.right)[2]
		if swipe then
			for n = 0, 2 do
				clear(mask)
				-- courbe de Bézier : départ au large, ventre vers l'avant, arrivée à la main
				local u0, v0, um, vm = 13.0 + 2.5 * n, -3.0 + 2.0 * n, 11.0 + 2.0 * n, -17.0 + 2.5 * n
				local u1, v1 = u + 1.5 * n, v - 1.0 + 2.0 * n
				local px, py
				for k = 0, 6 do
					local q = k / 6
					local a, b, c = (1 - q) * (1 - q), 2 * q * (1 - q), q * q
					local x, y = at(side * (a * u0 + b * um + c * u1), a * v0 + b * vm + c * v1)
					if px then limb(mask, px, py, x, y, 1) end
					px, py = x, y
				end
				put(mask, C.RIB, BONE, NOTHING)
			end
		end
		for _, tip in ipairs({ { -1.8, -1.6 }, { 0, -2.6 }, { 1.8, -1.6 } }) do
			local x, y = at(side * u + tip[1], v + tip[2])
			x, y = max(1, min(w - 2, x)), max(1, min(h - 2, y))
			disc(nil, C.RIB, BONE, NOTHING, x, y, 0.8, 0.8, 1, 0)
		end
	end
end

--- Membre de vêtement (jambe) : contour puis étoffe, par-dessus tout sauf `guard`.
local function cloth(x0, y0, x1, y1, width, color, matter, outline)
	stroke(x0, y0, x1, y1, width, color, matter, outline)
end

local function boot(x, y, kit)
	disc(nil, kit.outline, DARK, guard, x, y, 2.6, 2.6, 1, 0)
	disc(nil, C.BOOT_LIT, BOOTS, guard, x, y, 1.5, 1.5, 1, 0)
end

--- Plongeon : bras loin devant, tête basse, jambes tendues derrière.
local function composeDive(frame, kit, body, hx, hy, ux, uy, base)
	local pants = clothColor(kit, { 30, 50, 60 }, PANTS)
	resize(frame.w, frame.h)
	for i = 1, N do rgb[i], cls[i], guard[i] = 0, 0, false end
	local ox, oy = floor((frame.w - base.w) / 2), floor((frame.h - base.h) / 2) - 4
	HX, HY, UX, UY = hx + ox, hy + oy, ux, uy
	for side = -1, 1, 2 do
		local x0, y0 = at(side * 3.0, 6.0)
		local x1, y1 = at(side * 5.0, 18.0)
		cloth(x0, y0, x1, y1, 3, pants, PANTS, kit.outline)
		boot(x1, y1 + 1, kit)
	end
	paste(body, ox, oy)
	moveHead(kit, 0, -5.0)
	for i = 1, N do guard[i] = guard[i] or cls[i] == BONE end
	poseArm(kit, -1, 3.5, -17.0)
	poseArm(kit, 1, 3.5, -17.0)
	claws({ left = { 3.5, -17.0 }, right = { 3.5, -17.0 } }, false)
end

--- La prise : le zombie accroché au dos du joueur, dessiné PAR-DESSUS lui. Centre de l'image
-- = le joueur, tourné vers le haut. Jambes autour de la taille, bras passés par-dessus les
-- épaules et refermés sur la poitrine, tête dans le cou. Quatre temps : serre, mord,
-- secoue, mord.
local GRAB_BEATS = {
	{ du = 6.5, dv = 3.5, squeeze = 0, blood = false },
	{ du = 4.5, dv = 1.5, squeeze = 1, blood = true },
	{ du = 7.5, dv = 4.5, squeeze = 0, blood = false },
	{ du = 4.5, dv = 1.0, squeeze = 1, blood = true },
}
local RED, RED_DARK = pack({ 196, 28, 24 }), pack({ 112, 10, 12 }) -- le sang du JOUEUR

local function composeGrab(frame, kit, body, hx, hy, ux, uy)
	local beat = GRAB_BEATS[frame.index]
	local q = beat.squeeze
	-- étoffes éclaircies : le zombie se détache du joueur, aussi en vision nocturne
	local pants = shade(clothColor(kit, { 30, 50, 60 }, PANTS), 1.7)
	local sleeve = shade(clothColor(kit, { 97, 44, 68 }, JACKET), 1.45)
	resize(frame.w, frame.h)
	for i = 1, N do rgb[i], cls[i], guard[i] = 0, 0, false end
	local cx, cy = floor(frame.w / 2), floor(frame.h / 2)
	-- le dos du zombie dépasse derrière celui du joueur
	local ox, oy = floor(cx - hx + 0.5), floor(cy + 13 - hy + 0.5) -- au pixel : sinon rien ne s'écrit
	paste(body, ox, oy)
	-- jambes : des hanches, par les flancs, chevilles croisées devant le ventre
	for side = -1, 1, 2 do
		local hipX, hipY = cx + side * 5, cy + 16
		local kneeX, kneeY = cx + side * (15 - q), cy + 8
		local footX, footY = cx + side * (7 - q), cy
		cloth(hipX, hipY, kneeX, kneeY, 3, pants, PANTS, kit.outline)
		cloth(kneeX, kneeY, footX, footY, 3, pants, PANTS, kit.outline)
		boot(footX, footY, kit)
	end
	-- la tête dans le cou, par-dessus l'épaule droite
	HX, HY, UX, UY = hx + ox, hy + oy, 1, 0
	local headX, headY = moveHead(kit, beat.du, cy + beat.dv - (hy + oy))
	disc(nil, sleeve, JACKET, guard, cx, cy + 13, 4.5, 3.5, 1, 0) -- le dos, à la place de la tête partie
	-- bras : par-dessus les épaules, mains refermées sur la poitrine
	for side = -1, 1, 2 do
		local x0, y0 = cx + side * 8, cy + 12
		local x1, y1 = cx + side * (12 - q), cy + 1
		local x2, y2 = cx + side * (2 - q), cy - 7 + (side + 1)
		cloth(x0, y0, x1, y1, 3, sleeve, JACKET, kit.outline)
		cloth(x1, y1, x2, y2, 2, kit.skin, SKIN, kit.outline)
		disc(nil, kit.skin, SKIN, guard, x2, y2, 1.8, 1.8, 1, 0)
		for _, tip in ipairs({ { -1, -2 }, { 0, -3 }, { 1, -2 } }) do
			dot(floor(x2 - side * 1.5 + tip[1]), floor(y2 + tip[2] + 1), C.RIB, BONE)
		end
	end
	if beat.blood then
		for _, d in ipairs({ { -3, 1 }, { -4, 2 }, { -3, 2 }, { -2, 3 }, { -5, 0 }, { -6, -2 }, { -1, 4 },
			{ -4, 4 }, { -3, 5 }, { -7, 3 }, { 3, -4 }, { 4, -6 } }) do
			dot(floor(headX + d[1]), floor(headY + d[2]), (d[1] + d[2]) % 2 == 0 and RED or RED_DARK, BLOOD)
		end
	end
end

--- Festin : À GENOUX, dos voûté, tête dans le corps (vers le haut de l'image), coudes
-- écartés. 1 penché, 5 tête plongée, 2 et 3 une main arrache en tirant tout le buste en
-- arrière, 4 buste relevé, il mâche. Lambeaux et plaie : scripts/feast_art.lua.
-- { buste dx, dy ; tête du, dv ; main gauche u, v ; main droite u, v }
local FEAST_BEATS = {
	{ 0, 0, 0, -7.0, 4.5, -11.0, 4.5, -11.0 },
	{ -1, 1, -2.5, -5.5, 10.0, -2.0, 3.5, -12.0 },
	{ 1, 1, 2.5, -5.5, 3.5, -12.0, 10.0, -2.0 },
	{ 0, 1, 1.5, -2.5, 5.0, -10.0, 5.0, -10.0 },
	{ 0, -1, -0.5, -8.0, 6.0, -8.0, 6.0, -8.0 },
}

local function composeFeast(frame, kit, body, hx, hy, ux, uy, base)
	local beat = FEAST_BEATS[frame.index]
	local pants = clothColor(kit, { 30, 50, 60 }, PANTS)
	local cloth_ = clothColor(kit, { 97, 44, 68 }, JACKET)
	resize(frame.w, frame.h)
	for i = 1, N do rgb[i], cls[i], guard[i] = 0, 0, false end
	local ox, oy = floor((frame.w - base.w) / 2) + beat[1], floor((frame.h - base.h) / 2) + beat[2]
	HX, HY, UX, UY = hx + ox, hy + oy, ux, uy
	-- jambes repliées : genoux écartés sur les flancs, semelles en arrière
	for side = -1, 1, 2 do
		local x0, y0 = at(side * 3.0, 5.0)
		local x1, y1 = at(side * 10.0, 3.0)
		local x2, y2 = at(side * 6.0, 11.0 - beat[2] * 0.5)
		cloth(x0, y0, x1, y1, 4, pants, PANTS, kit.outline)
		cloth(x1, y1, x2, y2, 3, shade(pants, 0.75), PANTS, kit.outline)
		boot(x2, y2, kit)
	end
	paste(body, ox, oy)
	local headX, headY = moveHead(kit, beat[3], beat[4])
	for i = 1, N do guard[i] = guard[i] or cls[i] == BONE end
	-- le dos voûté : une bosse éclairée et l'échine, des reins à la nuque
	local bx, by = at(0, 3.5)
	disc(nil, kit.outline, DARK, guard, bx, by, 6.6, 5.6, 1, 0)
	disc(nil, shade(cloth_, 0.8), JACKET, guard, bx, by, 5.6, 4.6, 1, 0)
	disc(nil, shade(cloth_, 1.25), JACKET, guard, bx - 0.5, by - 0.8, 3.6, 2.6, 1, 0)
	stroke(bx, by, headX, headY, 5, shade(cloth_, 1.1), JACKET, kit.outline) -- encolure tendue
	for k = 0, 3 do
		local x, y = at(beat[3] * k * 0.08, 6.0 - 2.2 * k)
		x, y = floor(x + 0.5), floor(y + 0.5)
		if not guard[y * W + x + O] then dot(x, y, shade(kit.skin, 0.8), SKIN) end
	end
	for i = 1, N do guard[i] = cls[i] == BONE end
	-- la tête reste devant les bras
	local r = (kit.base or kit.category) == 'screamer' and 4.5 or 3.6
	disc(guard, 0, 0, NOTHING, headX, headY, r, r, 1, 0)
	poseArm(kit, -1, beat[5], beat[6], 6.0)
	poseArm(kit, 1, beat[7], beat[8], 6.0)
	for i = 1, N do guard[i] = false end
	for side = -1, 1, 2 do -- mains rouges
		local x, y = at(side * abs(beat[side < 0 and 5 or 7]), beat[side < 0 and 6 or 8])
		x, y = max(1, min(w - 3, floor(x))), max(1, min(h - 3, floor(y)))
		dot(x, y, C.GORE, BLOOD)
		dot(x + 1, y, C.GORE, BLOOD)
		dot(x, y - 1, C.GORE, BLOOD)
	end
	disc(nil, C.GORE, BLOOD, NOTHING, headX, headY - 3.2, 1.4, 1.0, 1, 0) -- gueule
end

local function composePose(frame, kit, sources, frames)
	if frame.group == 'pose_drag' then return composeDrag(frame, kit, sources, frames) end
	if frame.group == 'pose_crawl' or frame.group == 'pose_maim' then
		return composeMaim(frame, kit, sources, frames)
	end
	if frame.group == 'pose_stump' or frame.group == 'pose_limb' then
		return composePiece(frame, kit)
	end
	local base = {}
	for key, value in pairs(frames[frame.base]) do base[key] = value end
	base.noArms = true
	render(base, sources[frame.base], kit)
	local body, hx, hy, ux, uy = grab(), HX, HY, UX, UY
	if frame.group == 'pose_dive' then return composeDive(frame, kit, body, hx, hy, ux, uy, base) end
	if frame.group == 'pose_grab' then return composeGrab(frame, kit, body, hx, hy, ux, uy) end
	if frame.group == 'pose_feast' then return composeFeast(frame, kit, body, hx, hy, ux, uy, base) end
	local pose = poseOf(frame, kit)
	resize(frame.w, frame.h)
	for i = 1, N do rgb[i], cls[i], guard[i] = 0, 0, false end
	local ox, oy = floor((frame.w - base.w) / 2) + pose.body[1], floor((frame.h - base.h) / 2) + pose.body[2]
	paste(body, ox, oy)
	HX, HY, UX, UY = hx + ox, hy + oy, ux, uy
	local headX, headY = moveHead(kit, pose.du, pose.dv)
	for i = 1, N do guard[i] = guard[i] or cls[i] == BONE end -- les plaques du tank restent
	poseArm(kit, -1, pose.left[1], pose.left[2])
	poseArm(kit, 1, pose.right[1], pose.right[2])
	local category = kit.base or kit.category
	if frame.group == 'pose_wind' then
		claws(pose, frame.index == 3)
	elseif frame.group == 'pose_tell' then
		local k = min(frame.index, 3)
		if category == 'spitter' then
			for i = 1, N do guard[i] = false end
			if frame.index < 4 then
				drawSac(headX, headY - 4.5, 1.2 + 1.1 * k, 1.0 + 1.0 * k) -- gorge
				for side = -1, 1, 2 do
					local x, y = at(side * 5.5, 4.5)
					drawSac(x, y, 1.6 + 0.8 * k, 1.6 + 0.8 * k)
				end
			else
				drawSac(headX, headY - 6.0, 1.6, 2.6)
			end
		elseif category == 'exploder' then
			ember(frame.index == 4 and 7.5 or 1.5 + 1.8 * k)
		elseif category == 'screamer' then
			disc(nil, C.MAW_HOLE, MAW, NOTHING, headX, headY - 1.0, 1.4 + 0.6 * k, 1.6 + 0.8 * k, 1, 0)
		end
	end
end

--- Peint la planche entière d'une classe -> octets RVBA (frames().w × frames().h).
function painter.paint(sources, category)
	-- la planche « normal » sert aussi aux corps du décor : peinte une fois
	if category == 'normal' and sources.normalBytes then return sources.normalBytes end
	local kit, frames = kitOf(category), painter.frames()
	local packed = {}
	-- le même tableau sert à toutes les planches
	local cells, empty = sources.cells or {}, pixels.pack(0, 0, 0, 0)
	sources.cells = cells
	for i = 1, frames.w * frames.h do cells[i] = empty end
	for index, frame in ipairs(frames) do
		if frame.pose then composePose(frame, kit, sources, frames)
		else render(frame, sources[index], kit) end
		local count = 0
		for y = 0, h - 1 do
			local out = (frame.y + y) * frames.w + frame.x + 1
			for x = 0, w - 1 do
				local i = y * W + x + O
				if cls[i] ~= 0 then
					local color = rgb[i]
					local text = packed[color]
					if not text then
						local r, g, b = unpackColor(color)
						text = pixels.pack(r, g, b, 255)
						packed[color] = text
					end
					cells[out + x], count = text, count + 1
				end
			end
		end
		if count == 0 then error('image peinte vide : ' .. frame.name, 0) end
	end
	local bytes = pixels.join(cells, frames.w * frames.h)
	if category == 'normal' then sources.normalBytes = bytes end
	return bytes
end

-- ---------------------------------------------------------------------------
-- Dans le jeu. `api` = love, `quads` = quadLoader.allQuads : nom -> { texture, x, y, w, h,
-- imgW, imgH… } (engine/quad_loader.lua:37 ; x et y y sont des textes). Toute anomalie lève
-- une erreur : l'appelant garde alors la teinte de repli, jamais un zombie invisible.
-- ---------------------------------------------------------------------------

local function spriteName(category, frame) return 'ds_zombie_' .. category .. '_' .. frame.name end

local function quadOf(quads, name, frame)
	local quad = quads[name]
	if not quad then error('image absente : ' .. name, 0) end
	if tonumber(quad.w) ~= frame.w or tonumber(quad.h) ~= frame.h then
		error('image d\'une autre taille : ' .. name, 0)
	end
	return quad
end

--- Lit les images source dans les fichiers du jeu, aux places que le jeu leur connaît.
function painter.read(api, quads)
	-- Les corps du décor (horror_bodies) lisent les mêmes images : une seule lecture par partie.
	-- Gardées sur un quad du jeu, comme dsPainted : elles survivent au rechargement du module.
	local keep = quadOf(quads, painter.frames()[1].source, painter.frames()[1])
	if keep.dsSources then return keep.dsSources end
	local places = {}
	for index, frame in ipairs(painter.frames()) do
		if not frame.pose then places[index] = quadOf(quads, frame.source, frame) end
	end
	local sheet = pixels.gameSheet(api, data.SHEET)
	local ok, result = pcall(function()
		if sheet.data:getWidth() ~= places[1].imgW or sheet.data:getHeight() ~= places[1].imgH then
			error('planche du jeu d\'une autre taille que sa texture', 0)
		end
		local index = 0
		return painter.prepare(function(frame)
			index = index + 1
			local quad = places[index]
			return pixels.crop(api, sheet, tonumber(quad.x), tonumber(quad.y), frame.w, frame.h)
		end)
	end)
	pixels.close(sheet)
	if not ok then error(result, 0) end
	keep.dsSources = result
	return result
end

--- Remplit la planche vide des soldats morts, déjà chargée par le jeu, à partir des
-- cadavres du jeu. Sans effet si elle est déjà peinte. Toute anomalie lève une erreur.
function painter.paintCorpses(api, quads)
	local frames = painter.corpseFrames()
	local first = quads[frames[1].name]
	if first and first.dsPainted then return end
	local texture
	for _, frame in ipairs(frames) do
		local quad = quadOf(quads, frame.name, frame)
		texture = texture or quad.texture
		if tonumber(quad.x) ~= frame.x or tonumber(quad.y) ~= frame.y or quad.texture ~= texture then
			error('mise en page différente de celle du peintre : ' .. frame.name, 0)
		end
	end
	if not (texture and texture.replacePixels) then error('replacePixels absent', 0) end
	local places = {}
	for _, frame in ipairs(frames) do places[frame.source] = quadOf(quads, frame.source, frame) end
	local sheet = pixels.gameSheet(api, data.SHEET)
	local ok, bytes = pcall(painter.corpses, function(frame)
		local quad = places[frame.source]
		return pixels.crop(api, sheet, tonumber(quad.x), tonumber(quad.y), frame.w, frame.h)
	end)
	pixels.close(sheet)
	if not ok then error(bytes, 0) end
	texture:replacePixels(pixels.toData(api, frames.w, frames.h, bytes), 1, 1, 0, 0, true)
	quads[frames[1].name].dsPainted = true
end

--- Planche peinte d'une classe, en ImageData.
function painter.sheet(api, sources, category)
	local frames, bytes = painter.frames(), painter.paint(sources, category)
	local sheet = pixels.toData(api, frames.w, frames.h, bytes)
	if sheet:getString() ~= bytes then error('image en mémoire différente des octets peints', 0) end
	return sheet
end

--- La texture de cette classe a-t-elle déjà été remplie depuis le lancement du jeu ? La
-- marque est posée sur le quad, que le jeu garde avec sa texture jusqu'à sa fermeture.
function painter.isFilled(quads, category)
	local quad = quads[spriteName(category, painter.frames()[1])]
	return quad ~= nil and quad.dsPainted == true
end

--- Remplit la texture vide chargée par le jeu. La planche est posée d'un seul coup : LÖVE
-- garde alors nos pixels et les remet lui-même s'il recrée ses textures (plein écran).
function painter.fill(quads, category, sheet)
	local texture, first
	for _, frame in ipairs(painter.frames()) do
		local name = spriteName(category, frame)
		local quad = quadOf(quads, name, frame)
		first, texture = first or quad, texture or quad.texture
		if tonumber(quad.x) ~= frame.x or tonumber(quad.y) ~= frame.y or quad.texture ~= texture then
			error('mise en page différente de celle du peintre : ' .. name, 0)
		end
	end
	if not (texture and texture.replacePixels) then error('replacePixels absent', 0) end
	texture:replacePixels(sheet, 1, 1, 0, 0, true)
	first.dsPainted = true
end

return painter
