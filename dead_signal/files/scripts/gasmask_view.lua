-- DEAD SIGNAL — la visière vue de l'intérieur : bords flous et sombres, verre fêlé puis crevé
-- selon l'usure du masque (l'air), sang rouge selon la seule vie perdue (les soins le font
-- reculer), masques posés au sol, silhouettes hallucinées et aberration (scripts/gasmask.lua).
--
-- Dessin, désassemblage d'Intravenous 2 :
--   priorityRenderer:add(objet, profondeur) : sous le HUD du jeu, caméra posée (monde). La
--     visière est au-dessus du noir de la vision (scripts/darkness.lua), les masques au sol
--     dessous ;
--   game.mainFrameBuffer:draw (game/game.lua:1450-1542) copie l'image du monde à l'écran et
--     finit par love.graphics.setCanvas() sans argument. Le temps de cet appel, ce retour à
--     l'écran va dans une toile à nous, recopiée avec le décalage rouge / bleu sur les bords.
--     Rien du verre ne se dessine là : le noir de la vision (+ 5,5) passerait par-dessus.
--   love.graphics est la table du jeu ; couleurs en 0-255.
local log = require('scripts/log')
local view_cull = require('scripts/view_cull')
local world_layer = require('scripts/world_layer')
local ground_art = require('scripts/ground_art')
local pixels = require('scripts/pixels')
local visor_blood = require('scripts/visor_blood')
local signs = require('scripts/visor_signs') -- morsure, infection, lunettes
local visor_spores = require('scripts/visor_spores') -- grains des champignons sur le verre
local spread = require('scripts/spread')
local swap = require('scripts/gasmask_swap') -- le changement de masque : m.seat, m.bare, m.fade
local asset_paths = require('scripts/asset_paths')

local view = {}

view.W, view.H = 480, 270  -- la visière, agrandie en gros pixels (x4 en 1080p, comme le jeu)

local model, drawers, shader, canvas, hooked, textures = nil, nil, nil, nil, nil, nil
local failed = {}

local function fail(what, err)
	if failed[what] then return end
	failed[what] = true
	log.write('[masque] ' .. what .. ' ERREUR : ' .. tostring(err))
end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function smooth(a, b, v)
	local t = clamp((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

local function tr(key, default)
	if _T then
		local ok, v = pcall(_T, key, default)
		if ok and type(v) == 'string' then return v end
	end
	return default
end

--- Rayon « visière » : 1 sur le bord d'un rectangle aux coins très arrondis.
function view.radius(u, v) return (math.abs(u) ^ 4 + math.abs(v) ^ 4) ^ 0.25 end

-- --- Les textures, calculées une fois -------------------------------------------------

local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }

local function hash(x, y) return (math.sin(x * 127.1 + y * 311.7) * 43758.5453) % 1 end

local function noise(x, y)
	local ix, iy = math.floor(x), math.floor(y)
	local fx, fy = x - ix, y - iy
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	local top = hash(ix, iy) + (hash(ix + 1, iy) - hash(ix, iy)) * fx
	local bottom = hash(ix, iy + 1) + (hash(ix + 1, iy + 1) - hash(ix, iy + 1)) * fx
	return top + (bottom - top) * fy
end

local function bake(w, h, color, alphaAt, step, rowDone)
	step = step or 24
	local parts = {}
	for y = 0, h - 1 do
		local v = (y + 0.5) / h * 2 - 1
		for x = 0, w - 1 do
			local u = (x + 0.5) / w * 2 - 1
			local a, own = alphaAt(u, v, x, y)
			local c = own or color
			-- tramage : des paliers nets, à la manière des images du jeu
			if a < 250 then a = math.floor(a / step + (BAYER[(y % 4) * 4 + x % 4 + 1] + 0.5) / 16) * step end
			parts[#parts + 1] = pixels.pack(c[1], c[2], c[3], clamp(a, 0, 255))
		end
		if rowDone then rowDone() end
	end
	return table.concat(parts)
end

--- Les bords et les coins du verre, noyés dans le noir : un bord irrégulier, pas un ovale.
function view.vignetteAlpha(u, v)
	local r = view.radius(u, v)
	if r < 0.7 then return 0 end
	local n = math.sin(u * 9.1 + math.sin(v * 7.3) * 1.7) * 0.5 + math.sin(v * 11.7 - u * 4.3) * 0.3
		+ math.sin((u + v) * 23.0) * 0.2
	return 232 * smooth(0.76, 1.16, r + 0.06 * n)
end

--- Sans masque : l'air toxique en nappes au bord, plus épaisses en bas.
function view.airAlpha(u, v, x, y)
	local n = math.sin(x * 0.11 + math.sin(y * 0.07) * 2) + math.sin(y * 0.13 + x * 0.05) + math.sin((x + y) * 0.031) * 1.5
	local low = 1 - smooth(0, 0.55, math.sqrt((u * 0.8) ^ 2 + (v - 1.05) ^ 2))
	local edge = smooth(0.7, 1.15, view.radius(u, v))
	return clamp((edge * 0.7 + low * 0.9) * (150 + 35 * n), 0, 200)
end

local function loadTextures()
	if textures or failed.textures then return textures end
	local ok, err = pcall(function()
		local made = {}
		for name, bytes in pairs({ vignette = bake(view.W, view.H, { 3, 5, 4 }, view.vignetteAlpha),
			air = bake(view.W, view.H, { 176, 190, 180 }, view.airAlpha) }) do
			made[name] = love.graphics.newImage(pixels.toData(love, view.W, view.H, bytes))
			if made[name].setFilter then made[name]:setFilter('nearest', 'nearest') end
		end
		textures = made
	end)
	if not ok then fail('textures', err) end
	return textures
end

-- --- L'usure du masque et la vie perdue ------------------------------------------------
-- Deux valeurs distinctes (0..1) : le verre suit le masque, le sang rouge suit la vie.

view.LEVELS = 10     -- paliers d'images du verre : un tous les 10 %, le dernier une fois détruit
view.NETWORKS = 3    -- réseaux de fissures livrés ; chacun sert aussi retourné
view.RED_LEVELS = 10 -- paliers du sang (en fondu), tous calculés au départ de la mission
view.RED_ROWS = 8    -- lignes peintes par image du jeu, au plus : d'un coup, le jeu se figeait 0,9 s
view.RED_TIME = 0.0025 -- s par image, au plus : huit lignes prenaient parfois 10 ms et plus
view.HOLE_LEVEL = 6  -- premier palier où un morceau de verre manque
view.GLASS_PX = 18   -- px à l'écran (en 1080p) : le plus grand décalage d'une plaque (DECALAGE)

--- Part de vie perdue.
function view.damage(m)
	if not m or not m.health then return 0 end
	return clamp(1 - m.health, 0, 1)
end

--- Usure du verre ; 1 pour un masque détruit ou absent : la visière éclatée.
function view.wear(m)
	if not m or not m.integrity then return 0 end
	return clamp(1 - m.integrity, 0, 1)
end

--- Palier d'image : 0 intact, 1 dès le premier coup, view.LEVELS seulement une fois détruit.
function view.level(amount)
	if amount <= 0.01 then return 0 end
	if amount > 0.98 then return view.LEVELS end
	return clamp(math.floor(amount * view.LEVELS + 0.5), 1, view.LEVELS - 1)
end

--- Ce qui reste de vivacité après le dernier coup : 1 à l'impact, 0 ensuite.
function view.freshness(m)
	local c = m.cfg and m.cfg.crack or {}
	if not m.hitAt or not m.time then return 0 end
	return clamp(1 - (m.time - m.hitAt) / (c.fade or 2.5), 0, 1)
end

-- --- Le verre brisé ---------------------------------------------------------------------
-- Peu de fissures, longues, qui découpent la visière en grandes plaques : chacune montre
-- l'image un peu à côté et a sa propre clarté ; avec l'usure des morceaux tombent près des
-- chocs, jamais au centre. Trop fin pour être calculé au moment du coup : les images sont
-- livrées (tools/generate_visor_glass.py), deux par réseau et par palier :
--   ds_glass : r, v = décalage (128 : aucun), b = clarté, a = 0 là où le verre manque ;
--   ds_crack : fissures, verre broyé et tranche des brèches, posés par-dessus.

--- Dossier du mod, donné par le contrôleur : les images se lisent après le démarrage.
function view.setModDirectory(directory) view.directory = directory end

--- Le réseau de fissures d'une partie : son numéro, et 1 ou -1 (retourné, gauche à droite).
function view.pattern(seed)
	seed = math.floor(seed or 1)
	return seed % view.NETWORKS + 1, math.floor(seed / view.NETWORKS) % 2 == 0 and 1 or -1
end

--- Fichier d'une image du verre ; kind : 'glass' ou 'crack'.
function view.glassPath(kind, seed, level)
	return 'textures/visor/ds_' .. kind .. '_' .. view.pattern(seed) .. '_' .. level .. '.png'
end

--- Les dernières images calculées, par palier : revenir en arrière ne recalcule pas.
local function cached(cache, key, make)
	for _, e in ipairs(cache) do
		if e.key == key then return e.image end
	end
	local image = make()
	table.insert(cache, 1, { key = key, image = image })
	cache[4] = nil
	return image
end

local function upload(w, h, bytes)
	return love.graphics.newImage(pixels.toData(love, w, h, bytes))
end

local glassCache, crackCache, redCache = {}, {}, {}

--- Lit une image du verre ; lissée : ses traits sont plus fins que les pixels du jeu.
local function readGlass(kind, seed, level)
	local path = asset_paths.resolve(view.directory, view.glassPath(kind, seed, level))
	local why
	for _, candidate in ipairs({ path, 'intravenous/' .. path }) do
		local ok, image = pcall(love.graphics.newImage, candidate)
		if ok and image then
			if image.setFilter then image:setFilter('linear', 'linear') end
			return image
		end
		why = image
	end
	error(path .. ' : ' .. tostring(why), 0)
end

local function glassFor(seed, level)
	return cached(glassCache, seed .. ':' .. level, function() return readGlass('glass', seed, level) end)
end

local function crackImage(seed, level)
	return cached(crackCache, seed .. ':' .. level, function() return readGlass('crack', seed, level) end)
end

view.BLUR_PX = 11 -- px à l'écran (en 1080p) : le flou dans les coins

--- Force du flou des bords : le verre du masque, ou ce qu'il en reste.
function view.blur(m)
	if not m or m.hidden or m.bare or not m.integrity then return 0 end
	return math.max(0, (m.cfg and m.cfg.blur) or 1) * (m.fade or 1)
end

--- Force de la déformation du verre et palier : 0 masque intact.
function view.glass(m)
	if not m or m.hidden or m.bare then return 0, 0 end
	local strength = ((m.cfg and m.cfg.glass) or 1) * (m.fade or 1)
	local level = view.level(view.wear(m))
	if strength <= 0 or level == 0 then return 0, 0 end
	-- un sursaut au coup, sans jamais disparaître
	return strength * (1 + 0.25 * view.freshness(m)), level
end

-- --- Le sang rouge : la vie qui s'en va ------------------------------------------------

--- Hauteurs (part de l'écran) prises en haut et en bas sur les côtés.
function view.redReach(damage)
	if damage <= 0.01 then return 0, 0 end
	return 0.07 + 0.33 * damage, damage > 0.7 and 0.5 * (damage - 0.66) or 0
end

-- Le grain du sang ne dépend pas de la blessure : calculé une fois par case.
local grain = {}

local function grainAt(x, y)
	local k = y * view.W + x
	local c = grain[k]
	if not c then
		local seed = x > view.W / 2 and 41 or 0
		-- un bord organique : lobes et déchirures ; éclaboussures ; teinte du caillot
		c = { (noise(x / 34 + seed, y / 34) - 0.5) * 1.1 + (noise(x / 11, y / 11 + seed) - 0.5) * 0.55
			+ (noise(x / 4, y / 4) - 0.5) * 0.25, noise(x / 3 + 7, y / 3) > 0.86, noise(x / 30 + 3, y / 18 + 11) * 0.75 + noise(x / 7, y / 7 + 5) * 0.25 }
		grain[k] = c
	end
	return c
end

--- Opacité (0..255), épaisseur (0..1) et teinte du sang à la case x, y de l'image view.W x view.H.
function view.redAt(x, y, damage)
	local W, H = view.W, view.H
	local high, low = view.redReach(damage)
	if high <= 0 then return 0, 0 end
	local side = math.min(x, W - 1 - x)
	local function pool(reach, depth)
		if reach <= 0 then return 9 end
		local r = reach * H
		local a, b = side / (r * 1.9), depth / r
		local c, d = side / (r * 0.42), depth / (r * 2.2) -- la coulée du côté
		return math.sqrt(math.min(a * a + b * b, c * c + d * d))
	end
	local q = math.min(pool(high, y), pool(low, H - 1 - y))
	if q > 2 then return 0, 0 end
	local c = grainAt(x, y)
	q = q + c[1]
	local thick = smooth(1.15, 0.35, q)
	local a = smooth(1.2, 0.55, q) * (185 + 65 * damage)
	if a < 40 and q < 1.35 and c[2] then a = 150 + 60 * damage end
	-- le centre reste jouable, même mourant
	a = a * smooth(0.36, 0.66, view.radius((x + 0.5) / W * 2 - 1, (y + 0.5) / H * 2 - 1))
	return a, thick, c[3]
end

-- caillots presque noirs au plus épais, rouge sombre qui accroche un peu ailleurs
local CLOTS = { { 50, 1, 3 }, { 60, 2, 4 }, { 72, 3, 5 }, { 84, 4, 6 }, { 98, 6, 7 } }

function view.redBytes(damage, rowDone)
	return bake(view.W, view.H, CLOTS[1], function(_, _, x, y)
		local a, thick, tone = view.redAt(x, y, damage)
		if a <= 0 then return 0 end
		return a, CLOTS[1 + math.floor(clamp(tone * 1.3 - 0.25 - thick * 0.25, 0, 1) * 4)]
	end, nil, rowDone)
end

local function redImage(level, rowDone)
	local image = redCache[level]
	if not image then
		image = upload(view.W, view.H, view.redBytes(level / view.RED_LEVELS, rowDone))
		if image.setFilter then image:setFilter('nearest', 'nearest') end
		redCache[level] = image
	end
	return image
end

--- Tous les paliers, quelques lignes par image dès la pose des couches : aucun à-coup, ni au
--- départ, ni quand on est touché. Celui de la blessure en cours passe avant les autres.
local redWork, redUntil = nil, nil
local woundNow, woundAt = nil, nil -- la blessure montrée (view.set)

local function clockNow()
	local timer = love and love.timer
	return timer and timer.getTime and tonumber(timer.getTime()) or 0
end

local function prepareRed()
	if redWork then return end
	local rows = 0
	local function rowDone()
		rows = rows + 1
		if rows >= view.RED_ROWS or redUntil and clockNow() >= redUntil then
			rows = 0
			coroutine.yield()
		end
	end
	redWork = coroutine.create(function()
		for _ = 1, view.RED_LEVELS do
			local wanted = math.max(1, math.ceil((woundNow or 0) * view.RED_LEVELS))
			local level = wanted
			for i = 0, view.RED_LEVELS - 1 do
				level = (wanted + i - 1) % view.RED_LEVELS + 1
				if not redCache[level] then break end
			end
			redImage(level, rowDone)
		end
	end)
end

--- @return vrai quand tout est peint
function view.stepRed()
	if not redWork then return true end
	-- blessé, il faut le voir : le sang n'attend plus les autres préparations
	if spread.busy() and (woundNow or 0) <= 0.01 then return false end
	redUntil = clockNow() + view.RED_TIME
	local ok, err = coroutine.resume(redWork)
	if not ok then fail('red', err) end
	if not ok or coroutine.status(redWork) == 'dead' then redWork = nil end
	return redWork == nil
end

local function drawRed(g, m, w, h)
	local wound = m.wound or view.damage(m)
	if wound <= 0.01 or failed.red then return end
	local ok, err = pcall(function()
		local beat = 1
		if wound > 0.7 and not m.reduced then beat = 0.86 + 0.14 * math.abs(math.sin(m.time * 3.6)) end
		local f = wound * view.RED_LEVELS
		local step = math.floor(f)
		-- deux paliers en fondu : le sang avance et recule sans à-coup
		for _, pass in ipairs({ { math.max(step, 1), step == 0 and f or 1 }, { step + 1, step == 0 and 0 or f - step } }) do
			local level, alpha = pass[1], pass[2]
			if alpha > 0.01 and level <= view.RED_LEVELS then
				local image = redCache[level] or not redWork and redImage(level)
				if image then
					g.setColor(255, 255, 255, 255 * alpha * beat)
					g.draw(image, 0, 0, 0, w / view.W, h / view.H)
				end
			end
		end
	end)
	if not ok then fail('red', err) end
end

-- --- Dessin --------------------------------------------------------------------------

-- Le masque tombé à terre, vu de dessus comme le reste du jeu : caoutchouc olive, deux verres
-- ronds éteints, la cartouche à bande jaune de côté, les sangles défaites.
-- Couleurs mates, contour sombre, une ombre au sol : un objet du décor, pas une icône.
local MASK_PIXELS = {
	'...ss.............',
	'..s..s............',
	'..s...ooooo.......',
	'...s.ohhhhho......',
	'....ohhrrhrrro....',
	'....orlllrllldo...',
	'....olGwLolGwLdo..',
	'....olLLLolLLLdo..',
	'....orlllrlllddo..',
	'.....orrmhhmrddo..',
	'....s.ormaamdoooo.',
	'...s...oddmmooahao',
	'..s.....ooooobyyyo',
	'..s..........obaao',
	'...ss.........ooo.',
}
local MASK_COLORS = {
	o = { 11, 13, 10 }, s = { 72, 60, 42 }, h = { 104, 112, 80 }, r = { 76, 84, 60 }, d = { 50, 56, 42 },
	l = { 22, 26, 22 }, L = { 30, 54, 56 }, G = { 72, 112, 110 }, w = { 170, 206, 196 },
	m = { 34, 38, 32 }, a = { 118, 116, 100 }, b = { 70, 70, 62 }, y = { 168, 138, 52 },
}
view.MASK_PIXELS = MASK_PIXELS

-- Peint une fois en image : case par case, chaque pixel était un tracé à lui seul, soit des
-- milliers par image de jeu pour tous les masques et filtres d'une carte.
local arts = setmetatable({}, { __mode = 'k' }) -- [g] = { [pixels] = image ou false }

--- L'image d'un dessin en cases, peinte au premier appel ; false : impossible.
local function artImage(g, rows, colors)
	local cache = arts[g]
	if not cache then cache = {} arts[g] = cache end
	local image = cache[rows]
	if image == nil then
		local ok, made = pcall(function()
			local data = love.image.newImageData(#rows[1], #rows)
			for row, line in ipairs(rows) do
				for col = 1, #line do
					local c = colors[line:sub(col, col)]
					-- ImageData:setPixel lit 0-1 (seul setColor est en 0-255 dans le jeu) : au-delà
					-- de 1, tout sortait blanc
					if c then data:setPixel(col - 1, row - 1, c[1] / 255, c[2] / 255, c[3] / 255, 1) end
				end
			end
			local image = g.newImage(data)
			image:setFilter('nearest', 'nearest')
			return image
		end)
		image = ok and made or false
		cache[rows] = image
	end
	return image
end

--- (x, y) : coin haut gauche du dessin. Sans love.image (essais), case par case.
local function drawArt(g, rows, colors, x, y)
	local image = artImage(g, rows, colors)
	if image then
		g.setColor(255, 255, 255, 255)
		g.draw(image, x, y)
		return
	end
	for row, line in ipairs(rows) do
		for col = 1, #line do
			local c = colors[line:sub(col, col)]
			if c then
				g.setColor(c[1], c[2], c[3], 255)
				g.rectangle('fill', x + col - 1, y + row - 1, 1, 1)
			end
		end
	end
end

--- Le reflet d'un verre ou de l'acier : un pixel, de loin en loin. Sans halo, et éclairé comme
-- le reste : dans le noir il ne se voit pas.
local function glint(g, x, y, pulse)
	if pulse <= 0.9 then return end
	local a = 255 * (pulse - 0.9) / 0.1
	g.setColor(196, 206, 188, a)
	g.rectangle('fill', x, y, 1, 1)
	g.setColor(196, 206, 188, a * 0.45)
	g.rectangle('fill', x + 1, y + 1, 1, 1)
end

--- Un masque tombé, au pixel du monde. Debout, pour que les deux verres restent ronds ; sa
-- place dit seulement de quel côté il est tombé. Le reflet part du haut du verre.
function view.drawMask(g, x, y, pulse)
	x, y = math.floor(x), math.floor(y)
	local _, mirror = ground_art.pose(x, y)
	-- + 0,5 : quinze rangées, posées sur la grille des pixels
	ground_art.draw(g, MASK_PIXELS, MASK_COLORS, x, y + 0.5, 0, mirror)
	glint(g, mirror and x + 3 or x - 4, y - 3, pulse)
	g.setColor(255, 255, 255, 255)
end

local function drawFigures(g, m)
	local quads = quadLoader and quadLoader.allQuads
	local sprite = quads and (quads.ds_zombie_normal_pose_bang_3 or quads.ds_zombie_normal_unarmed_idle_1)
	for _, f in ipairs(m.figures or {}) do
		local alpha = math.sin(math.pi * clamp(f.age / f.life, 0, 1)) * (110 + 100 * m.exposure)
		local angle = math.atan2(m.py - f.y, m.px - f.x) + math.pi / 2
		local jitter = m.reduced and 0 or math.sin(m.time * 23 + f.x) * 1.5
		-- trois passes décalées : rouge, cyan, puis la forme sombre
		for _, pass in ipairs({ { -3, 190, 40, 40, 0.55 }, { 3, 40, 170, 180, 0.55 }, { 0, 34, 42, 30, 1 } }) do
			local x = f.x + pass[1] * (0.6 + m.exposure) + jitter
			g.setColor(pass[2], pass[3], pass[4], alpha * pass[5])
			if sprite then
				g.draw(sprite.texture, sprite.quad, x, f.y, angle, 1, 1, sprite.w / 2, sprite.h / 2)
			else
				g.circle('fill', x, f.y, 11, 16)
				g.circle('fill', x + math.sin(angle) * 7, f.y - math.cos(angle) * 7, 6, 12)
			end
		end
	end
end

-- Le repère vers un masque ou un filtre : un petit cadran (boîtier jaune
-- olive, fond crème, un masque à gaz dedans), qui fait le tour de Sean du côté visé. Un ergot
-- rouge sur son bord dit le sens. Rien ne bouge.
local POINTER_GLYPH = {
	'..ooooo..',
	'.ohhrrro.',
	'ohrrrrrro',
	'ooorrrooo',
	'owGorowGo',
	'oGLoroGLo',
	'.ooohooo.',
	'.oraaaro.',
	'..oyyqo..',
	'..obbbo..',
	'...ooo...',
}
local POINTER_COLORS = {
	o = { 11, 13, 10 }, h = { 132, 134, 96 }, r = { 94, 101, 70 }, w = { 214, 232, 226 },
	G = { 104, 152, 156 }, L = { 52, 86, 94 }, a = { 156, 152, 134 }, b = { 96, 93, 80 },
	y = { 196, 152, 54 }, q = { 126, 98, 40 }, x = { 176, 52, 40 },
	c = { 206, 196, 164 }, k = { 168, 158, 130 }, -- le fond crème et son bord
	J = { 176, 148, 54 }, j = { 146, 124, 46 }, i = { 112, 96, 40 }, -- le boîtier, éclairé en haut à gauche
}

--- Une grille carrée de côté 2 × half + 1, peinte par paint(dx, dy) depuis son centre.
local function grid(half, paint)
	local rows = {}
	for dy = -half, half do
		local row = {}
		for dx = -half, half do row[#row + 1] = paint(dx, dy) or '.' end
		rows[#rows + 1] = table.concat(row)
	end
	return rows
end

local POINTER_PIXELS = grid(8, function(dx, dy)
	local col, row = dx + 5, dy + 6 -- la case du masque, centré
	local glyph = (POINTER_GLYPH[row] or ''):sub(math.max(col, 0), col)
	if #glyph == 1 and glyph ~= '.' then return glyph end
	local d = math.sqrt(dx * dx + dy * dy)
	if d <= 5.5 then return 'c' end
	if d <= 6.3 then return 'k' end
	if d <= 7.6 then return dx + dy < -2 and 'J' or dx + dy > 2 and 'i' or 'j' end
	if d <= 8.5 then return 'o' end
end)

-- L'ergot, une image par direction : tourner l'image au vol casserait la grille des pixels.
local POINTER_TIPS = {}
local TIP_STEPS = 16
for step = 0, TIP_STEPS - 1 do
	local a = step * 2 * math.pi / TIP_STEPS
	local c, s = math.cos(a), math.sin(a)
	local function inside(dx, dy)
		local along, across = dx * c + dy * s, dy * c - dx * s
		-- base sur le bord du boîtier (7,8), pointe à 12,4 : nette même en biais
		return along >= 7.8 and along <= 12.4 and math.abs(across) <= (12.4 - along) * 0.7 + 0.25
	end
	local function red(dx, dy) -- sans pixel orphelin, détaché par la découpe en biais
		return inside(dx, dy) and (inside(dx - 1, dy) and 1 or 0) + (inside(dx + 1, dy) and 1 or 0)
			+ (inside(dx, dy - 1) and 1 or 0) + (inside(dx, dy + 1) and 1 or 0) >= 1
	end
	POINTER_TIPS[step + 1] = grid(13, function(dx, dy)
		if red(dx, dy) then return 'x' end
		if red(dx - 1, dy) or red(dx + 1, dy) or red(dx, dy - 1) or red(dx, dy + 1) then return 'o' end
	end)
end

view.POINTER_PIXELS = POINTER_PIXELS
view.POINTER_RADIUS = 52

--- Le dessin de l'ergot pour cette direction (radians).
function view.pointerTip(angle)
	return POINTER_TIPS[math.floor(angle / (2 * math.pi) * TIP_STEPS + 0.5) % TIP_STEPS + 1]
end

local function drawArrow(g, m)
	local a = m.arrow
	if not a or a.distance < 60 then return end
	local angle = math.atan2(a.y - m.py, a.x - m.px)
	local x = math.floor(m.px + math.cos(angle) * view.POINTER_RADIUS + 0.5)
	local y = math.floor(m.py + math.sin(angle) * view.POINTER_RADIUS + 0.5)
	for _, rows in ipairs({ POINTER_PIXELS, view.pointerTip(angle) }) do
		local half = (#rows - 1) / 2
		drawArt(g, rows, POINTER_COLORS, x - half, y - half)
	end
	g.setColor(255, 255, 255, 255)
end

--- Le verre troué de ce masque et son sens ; nil : aucun morceau ne manque.
local function holedGlass(m)
	local level = view.level(view.wear(m))
	if level < view.HOLE_LEVEL or failed.glass then return nil end
	local ok, image = pcall(glassFor, m.seed or 1, level)
	if not ok then return fail('glass', image) end
	return image, select(2, view.pattern(m.seed))
end

local function drawVisor(g, m, w, h)
	local tex = loadTextures()
	if not tex then return end
	local opacity = ((m.cfg and m.cfg.visorOpacity) or 1) * (m.fade or 1)
	local sx, sy = w / view.W, h / view.H
	-- les bords sombres du verre, même brisé ; sans masque qui protège, l'air toxique au bord
	if not m.bare then
		swap.apply(g, m.seat, w, h, function()
			g.setColor(255, 255, 255, 255 * opacity)
			g.draw(tex.vignette, 0, 0, 0, sx, sy)
		end)
	end
	local air = m.integrity <= 0 and 1 or m.airLeft or 0
	if air > 0 then
		local pulse = m.reduced and 0.6 or 0.5 + 0.2 * math.sin(m.time * 5)
		g.setColor(150, 180, 60, 255 * pulse * air)
		g.draw(tex.air, 0, 0, 0, sx, sy)
	end
end

--- Opacité des fêlures : éclatantes à l'impact, puis nettes : elles disent l'état du masque.
function view.crackAlpha(m)
	local c = m.cfg and m.cfg.crack or {}
	local rest, peak = c.rest or 0.95, c.peak or 1
	return (rest + (peak - rest) * view.freshness(m)) * (m.fade or 1)
end

local function drawCracks(g, m, w, h)
	local level = view.level(view.wear(m))
	if level == 0 or failed.cracks then return end
	local ok, image = pcall(crackImage, m.seed or 1, level)
	if not ok then return fail('cracks', image) end
	g.setColor(255, 255, 255, 255 * view.crackAlpha(m))
	local _, mirror = view.pattern(m.seed)
	g.draw(image, mirror < 0 and w or 0, 0, 0, mirror * w / image:getWidth(), h / image:getHeight())
end

local function outlined(g, text, x, y, color, alpha)
	g.setColor(6, 8, 8, alpha or 235)
	for _, o in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 } }) do g.print(text, x + o[1], y + o[2]) end
	g.setColor(color[1], color[2], color[3], alpha or 255)
	g.print(text, x, y)
end

--- Le carton d'entrée : où l'on est, et ce qu'il faut garder.
local function drawTitle(g, m, w, h)
	local age = m.time
	if age > 6 then return end
	local big, small = fonts and fonts.get and fonts.get('pixellari30'), fonts and fonts.get and fonts.get('pixellari18')
	if not (big and small) then return end
	local alpha = 255 * math.min(clamp(age / 0.8, 0, 1), clamp((6 - age) / 1.2, 0, 1))
	local title = tr('ds_mask_title', 'CONTAMINATED ZONE')
	local line = tr('ds_mask_subtitle', 'The air is toxic. Keep your filter.')
	local y = math.floor(h * 0.22) -- sous la bannière d'objectif du jeu (« Kill everyone »)
	g.setFont(big)
	outlined(g, title, math.floor((w - big:getWidth(title)) / 2), y, { 222, 204, 120 }, alpha)
	g.setColor(222, 204, 120, alpha * 0.6)
	g.rectangle('fill', (w - big:getWidth(title)) / 2, y + big:getHeight() + 4, big:getWidth(title), 2)
	g.setFont(small)
	outlined(g, line, math.floor((w - small:getWidth(line)) / 2), y + big:getHeight() + 12, { 188, 190, 180 }, alpha)
end

--- Les lunettes et le verre sont devant les yeux : lumière verte (ambre quand elles faiblissent)
-- sur ce qui est posé sur le verre. L'ambre sombre se voit marron : il n'est posé que sur ce qui
-- est clair, le reste garde sa couleur. Le vert bascule à l'ambre entre les virages 0,34 et 0,58.
view.TINT_GLSL = [[
	extern vec3 u_light;
	extern float u_plain;  // 1 : lunettes éteintes, aucune teinte
	extern float u_mirror; // -1 : verre retourné, gauche à droite
	extern Image u_scene;  // l'image du jeu en petit…
	extern float u_lit;    // … éclaire les fissures (1)
	extern Image u_glass;  // le verre…
	extern float u_cut;    // … rien ne se pose dans ses brèches (1)

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen)
		{
			vec4 c = Texel(tex, uv) * color;
			vec2 other = vec2(0.5 + (uv.x - 0.5) * u_mirror, uv.y);
			if (u_cut > 0.5) c.a *= Texel(u_glass, other).a;
			if (c.a <= 0.0) return c;
			if (u_lit > 0.5) {
				// le verre cassé prend la lumière de ce coin de la scène : discret dans le noir
				vec3 sum = vec3(0.0);
				for (int i = 0; i < 12; i++) {
					float a = float(i) * 2.399963;
					float r = 0.012 + 0.0045 * float(i);
					sum += Texel(u_scene, other + vec2(cos(a) * r * 0.5625, sin(a) * r)).rgb;
				}
				float near = dot(sum / 12.0, vec3(0.299, 0.587, 0.114));
				c.rgb *= min(1.15, 0.30 + 1.45 * pow(max(near, 0.0001), 0.62));
			}
			if (u_plain > 0.5) return c;
			float light = dot(c.rgb, vec3(0.299, 0.587, 0.114));
			// assez pour s'accorder à la vision nocturne, pas assez pour que le sang rouge verdisse
			vec3 lit = mix(c.rgb, c.rgb * u_light + light * u_light * 0.25, 0.55);
			// lunettes faibles : de l'ambre sur les clairs seulement
			float low = smoothstep(0.34, 0.58, (u_light.r - 0.62) / 0.38);
			vec3 warm = vec3(1.0, 0.84, 0.44);
			vec3 amber = mix(c.rgb, c.rgb * warm + light * warm * 0.25, 0.55);
			amber = mix(c.rgb, amber, smoothstep(0.55, 0.75, max(amber.r, max(amber.g, amber.b))));
			return vec4(mix(lit, amber, low), c.a);
		}
	#endif
]]

--- Le tube des lunettes, par-dessus le noir du jeu : le grain, jusqu'aux bords de l'écran.
-- u_tube.x (le champ de signs.tube()) ne se dessine plus : ni cercle ni liseré.
view.TUBE_GLSL = [[
	extern vec4 u_tube; // rayon du champ, virage à l'ambre, grain, temps

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen)
		{
			vec2 at = screen / love_ScreenSize.xy;
			vec2 q = at * 2.0 - vec2(1.0);
			float far = length(q);
			float tick = floor(u_tube.w * 14.0);
			vec2 cell = mod(floor(screen / 3.0) + vec2(tick * 17.0, tick * 31.0), 289.0);
			float speck = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
			float amount = abs(speck) * u_tube.z * (0.3 + 0.4 * smoothstep(0.35, 1.1, far));
			// sur le noir, un grain ambre ferait des points marron : il blanchit avec le virage
			vec3 tone = mix(vec3(0.6, 1.0, 0.65), vec3(0.92, 0.92, 0.9), smoothstep(0.34, 0.58, u_tube.y));
			vec3 rgb = speck > 0.0 ? tone * 0.8 : vec3(0.0);
			float alpha = amount;
			return vec4(rgb, alpha);
		}
	#endif
]]

local overlays = {} -- shaders posés par-dessus le noir ; false : refusé par la carte

local function overlay(g, name, source)
	if overlays[name] == nil then
		local ok, made = pcall(g.newShader, source)
		overlays[name] = ok and made or false
		if not ok then fail(name, made) end
	end
	return overlays[name] or nil
end

--- La lumière des lunettes sur le verre ; nil : éteintes.
local function goggleLight()
	local field, tint = signs.tube()
	if field <= 0 then
		local ok, on = pcall(function() return require('scripts/lighting').nvgActive() end)
		if not (ok and on) then return nil end
		tint = 0
	end
	return { 0.62 + 0.38 * tint, 1 - 0.16 * tint, 0.68 - 0.24 * tint }, field
end

-- @param glass verre troué : rien ne se dessine dans ses brèches ; mirror : son sens
-- @param scene image du jeu en petit : elle éclaire ce qui est dessiné
local function lit(g, light, draw, glass, mirror, scene)
	local tint = (light or glass or scene) and g.newShader and overlay(g, 'teinte', view.TINT_GLSL)
	if not tint then return draw() end
	tint:send('u_light', light or { 1, 1, 1 })
	tint:send('u_plain', light and 0 or 1)
	tint:send('u_mirror', mirror or 1)
	tint:send('u_cut', glass and 1 or 0)
	if glass then tint:send('u_glass', glass) end
	tint:send('u_lit', scene and 1 or 0)
	if scene then tint:send('u_scene', scene) end
	g.setShader(tint)
	local ok, err = pcall(draw)
	g.setShader()
	if not ok then error(err, 0) end
end

--- Tout ce qui est posé sur le verre ou devant lui, après la déformation de l'image :
-- sang vert, sang rouge, fêlures, carton d'entrée. Coordonnées de l'écran.
function view.drawScreen(g, m)
	if not m or m.hidden then return end
	local previousFont = g.getFont and g.getFont()
	g.push()
	g.origin()
	local w, h = g.getWidth(), g.getHeight()
	local light = goggleLight()
	lit(g, light, function()
		if m.integrity > 0 and not m.bare and (m.fade or 1) > 0.5 then
			swap.apply(g, m.seat, w, h, function()
				visor_spores.draw(g, m.spores, w, h, m.reduced)
				visor_blood.draw(g, m.blood, w, h, m.time, m.reduced)
			end)
		end
		drawRed(g, m, w, h) -- la vie : avec ou sans masque
		local s = m.signs
		if m.seat and s then -- les mains sur le verre le suivent ; les veines restent dans l'œil
			swap.apply(g, m.seat, w, h, function()
				signs.draw(g, { infection = 0, marks = s.marks, time = s.time, reduced = s.reduced }, w, h)
			end)
			s = { infection = s.infection, marks = {}, time = s.time, reduced = s.reduced }
		end
		signs.draw(g, s, w, h) -- traces des infectés, veines
	end)
	if view.wear(m) > 0.01 and not m.bare then
		local _, mirror = view.pattern(m.seed)
		swap.apply(g, m.seat, w, h, function()
			lit(g, light, function() drawCracks(g, m, w, h) end, nil, mirror, canvas and canvas.scene)
		end)
	end
	drawTitle(g, m, w, h)
	g.pop()
	g.setColor(255, 255, 255, 255)
	if previousFont then g.setFont(previousFont) end
end

local function drawTube(g, m, w, h)
	local field, tint, _, grain = signs.tube()
	local shade = field > 0 and g.newShader and overlay(g, 'tube', view.TUBE_GLSL)
	if not shade then return end
	shade:send('u_tube', { field, tint, grain, (m.signs and m.signs.reduced) and 0 or (m.time or 0) % 600 })
	g.setShader(shade)
	g.setColor(255, 255, 255, 255)
	g.rectangle('fill', 0, 0, w, h)
	g.setShader()
end

--- La couche du dessus, caméra posée : silhouettes et repère du masque dans le monde, puis à
-- l'écran les lunettes, le verre et tout ce qui est posé dessus. base + 20 : après le noir
-- (scripts/darkness.lua, + 5,5) et la vision nocturne ; les menus et textes du jeu restent au-dessus.
function view.draw(g, m)
	if not m or m.hidden then return end
	drawFigures(g, m)
	drawArrow(g, m)
	g.push()
	g.origin()
	local w, h = g.getWidth(), g.getHeight()
	drawTube(g, m, w, h)
	local glass, mirror = holedGlass(m) -- pas de bord sombre dans la brèche
	local light = goggleLight()
	lit(g, light, function() drawVisor(g, m, w, h) end, glass, mirror)
	if m.seat then lit(g, light, function() swap.apply(g, m.seat, w, h, function() swap.drawRim(g, w, h) end) end) end
	g.pop()
	g.setColor(255, 255, 255, 255)
	view.drawScreen(g, m)
end

-- La cartouche de rechange : la même que celle du masque, debout (couvercle d'acier percé, vu
-- d'un peu au-dessus) ou couchée sur le flanc.
local FILTER_PIXELS = {
	'..ooooooo..',
	'.oaaaaaaao.',
	'oaahahahabo',
	'oahahahahbo',
	'obahahahbbo',
	'oobbbbbbboo',
	'ohrrrrrrrdo',
	'ohyyyyyyqqo',
	'ohrrrrrrddo',
	'.orrrrrddo.',
	'..ooooooo..',
}
local FILTER_LYING = {
	'..oooooooooo..',
	'.oaaohhhhhhho.',
	'oahhaorryyrrro',
	'oahahorryyrrdo',
	'oahhborryyrrdo',
	'obhhbordqqrddo',
	'.obboddqqdddo.',
	'..oooooooooo..',
}
local FILTER_COLORS = {
	o = { 13, 15, 11 }, a = { 126, 122, 106 }, b = { 82, 80, 68 }, h = { 104, 108, 80 },
	r = { 82, 88, 62 }, d = { 52, 57, 41 }, y = { 160, 132, 58 }, q = { 108, 88, 40 },
}
-- les trous du couvercle, plus sombres que l'acier : même lettre que le reflet du corps couché
local LID_COLORS = {}
for k, v in pairs(FILTER_COLORS) do LID_COLORS[k] = v end
LID_COLORS.h = { 34, 35, 29 }
view.FILTER_PIXELS = FILTER_PIXELS

--- Un filtre au sol, au pixel du monde.
function view.drawFilter(g, x, y, pulse)
	x, y = math.floor(x), math.floor(y)
	local angle, mirror, roll = ground_art.pose(x, y, 1.3)
	if roll < 0.55 then
		ground_art.draw(g, FILTER_LYING, FILTER_COLORS, x, y, angle, mirror)
	else
		ground_art.draw(g, FILTER_PIXELS, LID_COLORS, x, y, angle * 0.12, mirror)
	end
	glint(g, x - 2, y - 3, pulse)
	g.setColor(255, 255, 255, 255)
end

--- Les masques et les filtres au sol.
function view.drawGround(g, m)
	if not m then return end
	local pulse = m.reduced and 0.5 or 0.5 + 0.5 * math.sin(m.time * 3)
	-- à l'écran seulement : le dessin tient dans 16 px autour de son point
	local x0, y0, x1, y1 = view_cull.rect(32)
	for _, spot in ipairs(m.spots or {}) do
		if spot.x > x0 and spot.x < x1 and spot.y > y0 and spot.y < y1 then view.drawMask(g, spot.x, spot.y, pulse) end
	end
	for _, spot in ipairs(m.filters or {}) do
		if spot.x > x0 and spot.x < x1 and spot.y > y0 and spot.y < y1 then view.drawFilter(g, spot.x, spot.y, pulse) end
	end
	g.setColor(255, 255, 255, 255)
end

-- --- Aberration chromatique -----------------------------------------------------------

view.SHADER_GLSL = [[
	extern float u_shift;
	extern float u_wave;
	extern float u_time;
	extern Image u_glass;
	extern float u_glassOn;
	extern float u_mirror; // -1 : verre retourné, gauche à droite
	extern float u_dirt;   // le verre sali et piqué : ce qu'on voit par une brèche est plus clair
	extern vec2 u_amp;
	extern vec2 u_blur;
	extern float u_grade;
	extern float u_lift;
	extern vec4 u_press; // le verre qui plie : point, force, largeur / hauteur
	extern vec4 u_tube;  // lunettes : allumées (> 0), virage, traîne
	extern Image u_ghost;
	extern vec3 u_moveX; // changement de masque : du point de l'écran à celui de la visière
	extern vec3 u_moveY; // (gasmask_swap.rows) ; à zéro, elle est en place

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen)
		{
			// le verre manque : l'image nue, à l'air libre
			vec4 glass = vec4(vec3(128.0 / 255.0), 1.0);
			vec2 at = uv + vec2(dot(u_moveX, vec3(uv, 1.0)), dot(u_moveY, vec3(uv, 1.0)));
			vec2 g = at * 2.0 - vec2(1.0);
			float rim = pow(pow(abs(g.x), 4.0) + pow(abs(g.y), 4.0), 0.25);
			float on = step(rim, 1.2); // les coins de l'écran sont à 1,19 ; au-delà, hors du masque
			if (u_glassOn > 0.5 && on > 0.5) glass = Texel(u_glass, vec2(0.5 + (at.x - 0.5) * u_mirror, at.y));
			vec3 bare = Texel(tex, uv).rgb;
			if (glass.a < 0.01) return vec4(bare, 1.0);
			vec2 d = uv - vec2(0.5);
			float edge = smoothstep(0.18, 0.62, length(at - vec2(0.5))) * on;
			// les deux mots en bas au centre ne bougent pas
			vec2 q = uv * 2.0 - vec2(1.0);
			float keep = smoothstep(1.0, 1.4, pow(q.x / 0.22, 2.0) + pow((q.y - 0.95) / 0.12, 2.0));
			vec2 p = uv + vec2(sin(uv.y * 17.0 + u_time * 2.7), cos(uv.x * 13.0 + u_time * 2.1)) * u_wave * edge;
			vec2 off = d * u_shift * edge * keep;
			// un choc ou une mâchoire contre le verre : il s'enfonce, l'image gonfle en ce point
			vec2 push = (uv - u_press.xy) * vec2(u_press.w, 1.0);
			float bulge = u_press.z * max(0.0, 1.0 - dot(push, push) / 0.16);
			p += (u_press.xy - uv) * bulge * bulge * 0.3;
			// le verre brisé : chaque plaque montre l'image un peu à côté
			vec3 piece = (glass.rgb - vec3(128.0 / 255.0)) * keep;
			piece.r *= u_mirror;
			p += piece.rg * 2.0 * u_amp;
			// l'épaisseur du verre sépare un peu les couleurs
			off += piece.rg * 0.32 * u_amp;
			vec3 c = vec3(Texel(tex, p + off).r, Texel(tex, p).g, Texel(tex, p - off).b);
			// les bords et les coins du verre, flous : deux couronnes de prises autour du point
			float soft = smoothstep(0.7, 1.12, rim) * keep * on;
			if (soft > 0.01) {
				vec3 sum = c;
				for (int i = 0; i < 8; i++) {
					float a = float(i) * 0.785398;
					vec2 r = vec2(cos(a), sin(a)) * u_blur * soft;
					sum += Texel(tex, p + r).rgb;
					sum += Texel(tex, p + vec2(r.x * 0.924 - r.y * u_blur.x / u_blur.y * 0.383,
						r.y * 0.924 + r.x * u_blur.y / u_blur.x * 0.383) * 0.5).rgb;
				}
				c = sum / 17.0;
			}
			// air vicié : couleurs un peu éteintes, tirées vers le froid
			float lum = dot(c, vec3(0.299, 0.587, 0.114));
			c = mix(c, vec3(lum) * vec3(0.92, 1.0, 1.07), u_grade * on);
			// le noir relevé : les infectés restent lisibles sous le masque
			c = pow(c, vec3(1.0 / (1.0 + u_lift * on)));
			c *= 1.0 + bulge * (1.0 - bulge) * 0.5;
			if (u_tube.x > 0.0) {
				// lunettes : la traîne et le virage à l'ambre (le champ et le grain sont posés après le noir)
				c = mix(c, Texel(u_ghost, p).rgb, u_tube.z);
				// l'ambre sombre se voit marron : les ombres tombent au noir, le reste est relevé
				// en ambre franc. Vert ou ambre, jamais le mélange des deux (olive).
				float light = dot(c, vec3(0.299, 0.587, 0.114));
				float value = min(1.0, smoothstep(0.04, 0.18, light) * (0.62 + 0.8 * light));
				vec3 amber = value * vec3(1.0, 0.70, 0.0);
				// le sang garde son rouge
				float blood = smoothstep(0.45, 0.65, (c.r - max(c.g, c.b)) / max(c.r, 0.001));
				c = mix(c, amber, smoothstep(0.34, 0.58, u_tube.y) * (1.0 - blood));
			}
			// plaque sombre, verre sale : jamais sur l'ambre, qui virerait au marron
			float shade = u_tube.x > 0.0 ? 1.0 - smoothstep(0.34, 0.58, u_tube.y) : 1.0;
			c *= mix(vec3(1.0), vec3(0.86, 0.915, 0.905), u_dirt * shade * on);
			c *= 1.0 + 1.4 * (piece.b > 0.0 ? piece.b : piece.b * shade);
			return vec4(mix(bare, c, glass.a), 1.0);
		}
	#endif
]]

--- Force du décalage et de l'ondulation ; 0 tant que le masque tient.
function view.aberration(m)
	if not m or m.hidden or m.bare or (m.cfg and m.cfg.aberration == 0) then return 0, 0 end
	local max = (m.cfg and m.cfg.aberration) or 0.012
	local shift = max * clamp((m.exposure - 0.15) / 0.85, 0, 1)
	if m.exposure > 0 and m.flash > 0 then shift = shift + max * 0.5 * m.flash / 0.35 end
	local wave = 0
	if not m.reduced then wave = 0.006 * clamp((m.exposure - 0.55) / 0.45, 0, 1) end
	return shift, wave
end

--- Une toile lissée : une plaque décale l'image de moins d'un pixel par endroits.
local function smoothCanvas(g, w, h)
	local made = g.newCanvas(w, h)
	if made.setFilter then made:setFilter('linear', 'linear') end
	return made
end

--- Le shader de composition et la toile à la taille de l'écran.
local function prepareFrame(g)
	shader = shader or g.newShader(view.SHADER_GLSL)
	local w, h = g.getWidth(), g.getHeight()
	if not canvas or canvas.w ~= w or canvas.h ~= h then
		canvas = { w = w, h = h, object = smoothCanvas(g, w, h) }
	end
end

local seated = false -- le shader garde la place d'une visière en mouvement

local function composite(original, self, ...)
	local shift, wave = view.aberration(model)
	local strength, level = view.glass(model)
	if failed.glass then strength = 0 end
	local soft = view.blur(model)
	local field, tint, trail = 0, 0, 0
	local pushX, pushY, push = 0.5, 0.5, 0
	if model and not model.hidden then
		field, tint, trail = signs.tube()
		pushX, pushY, push = signs.press(model.signs)
	end
	if (shift <= 0 and strength <= 0 and soft <= 0 and field <= 0 and push <= 0) or failed.aberration then
		return original(self, ...)
	end
	local g = love.graphics
	local ready, err = pcall(prepareFrame, g)
	if not ready then
		fail('aberration', err)
		return original(self, ...)
	end
	local glass
	if strength > 0 then
		local ok, image = pcall(glassFor, model.seed or 1, level)
		if ok then glass = image else fail('glass', image) end
	end
	-- la traîne : une image gardée de côté, renouvelée dix fois par seconde
	if trail > 0 then
		if not canvas.other then
			local ok, other = pcall(smoothCanvas, g, canvas.w, canvas.h)
			if ok then canvas.other, canvas.swapAt = other, model.time end
		elseif model.time - canvas.swapAt > 0.1 or model.time < canvas.swapAt then
			canvas.object, canvas.other, canvas.swapAt, canvas.ghost = canvas.other, canvas.object, model.time, true
		end
	else
		canvas.ghost = false
	end
	local set = g.setCanvas
	local function redirect(target, ...)
		if target == nil then return set(canvas.object) end
		return set(target, ...)
	end
	g.setCanvas = redirect
	local ok, why = pcall(original, self, ...)
	g.setCanvas = set
	set()
	if not ok then error(why, 0) end
	local drawn, problem = pcall(function()
		g.push()
		g.origin()
		g.setColor(255, 255, 255, 255)
		g.setBlendMode('replace', 'premultiplied')
		shader:send('u_shift', shift)
		shader:send('u_wave', wave)
		shader:send('u_time', model.time)
		shader:send('u_glassOn', glass and 1 or 0)
		shader:send('u_mirror', model and select(2, view.pattern(model.seed)) or 1)
		local blur = view.BLUR_PX * soft * canvas.h / 1080
		shader:send('u_blur', { math.max(blur, 0.001) / canvas.w, math.max(blur, 0.001) / canvas.h })
		-- la teinte froide du verre sale croît avec l'usure (règle « matière & usure »)
		local wear = model and view.wear(model) or 0
		shader:send('u_grade', soft > 0 and ((model.cfg and model.cfg.grade) or 0.18) * (1 + 1.2 * wear) or 0)
		shader:send('u_lift', soft > 0 and ((model.cfg and model.cfg.lift) or 0.16) or 0)
		shader:send('u_dirt', glass and smooth(0.05, 0.9, wear) or 0)
		if glass then
			local px = view.GLASS_PX * strength * canvas.h / 1080
			shader:send('u_glass', glass)
			shader:send('u_amp', { px / canvas.w, px / canvas.h })
		end
		shader:send('u_press', { pushX, pushY, push, canvas.w / canvas.h })
		local seat = model and model.seat
		if seat or seated then
			local x, y = swap.rows(seat, canvas.w, canvas.h)
			shader:send('u_moveX', x)
			shader:send('u_moveY', y)
			seated = seat ~= nil
		end
		shader:send('u_tube', { field, tint, canvas.ghost and trail or 0, 0 })
		shader:send('u_ghost', canvas.ghost and canvas.other or canvas.object)
		g.setShader(shader)
		g.draw(canvas.object, 0, 0)
		g.setShader()
		if glass then -- la même image en petit, pour éclairer les fissures (drawScreen)
			local sw, sh = math.ceil(canvas.w / 8), math.ceil(canvas.h / 8)
			canvas.scene = canvas.scene or smoothCanvas(g, sw, sh)
			set(canvas.scene)
			g.draw(canvas.object, 0, 0, 0, sw / canvas.w, sh / canvas.h)
			set()
		end
		g.setBlendMode('alpha', 'alphamultiply')
		g.pop()
	end)
	if not drawn then
		fail('aberration', problem)
		pcall(function() set() g.setShader() g.setBlendMode('replace', 'premultiplied') g.draw(canvas.object, 0, 0)
			g.setBlendMode('alpha', 'alphamultiply') end)
	end
end

local function unhook()
	local h = hooked
	hooked = nil
	if h and h.target.draw == h.ours then h.target.draw = h.original end
end

local function hookFrame()
	local target = game and game.mainFrameBuffer
	if not (target and target.draw and love and love.graphics and love.graphics.newShader) then return end
	if hooked and hooked.target == target then return end
	unhook()
	local h = { target = target, original = target.draw }
	h.ours = function(self, ...)
		composite(h.original, self, ...)
	end
	target.draw = h.ours
	hooked = h
end

-- --- Branchement -----------------------------------------------------------------------

local warmed -- palier dont les images, et celles du suivant, sont déjà lues

--- Le verre du palier actuel et du suivant, lu d'avance : le coup ne lit rien sur le disque.
local function warmGlass(m)
	local level, seed = view.level(view.wear(m)), m.seed or 1
	warmed = level
	for _, at in ipairs({ level, math.min(level + 1, view.LEVELS) }) do
		for what, make in pairs({ cracks = crackImage, glass = ((m.cfg and m.cfg.glass) or 1) > 0 and glassFor or nil }) do
			if at > 0 and not failed[what] then
				local ok, err = pcall(make, seed, at)
				if not ok then fail(what, err) end
			end
		end
	end
end

--- La blessure montrée suit la vie : vite quand elle baisse, en douceur quand on se soigne.
function view.set(m)
	model = m
	view.stepRed()
	if not m or m.hidden or not m.time or not m.health then return end
	local target, dt = view.damage(m), woundAt and m.time - woundAt
	if not woundNow or not dt or dt < 0 or dt > 1 then
		woundNow = target
	else
		woundNow = woundNow + (target - woundNow) * clamp(dt * (target > woundNow and 8 or 1.6), 0, 1)
		if math.abs(target - woundNow) < 0.004 then woundNow = target end
	end
	woundAt, m.wound = m.time, woundNow
	-- le palier d'après se lit une seconde après le coup, jamais pendant
	if m.swapping then return end -- rien à lire sur le disque pendant le geste
	if warmed and warmed ~= view.level(view.wear(m)) and (not m.hitAt or m.time - m.hitAt > 1) then warmGlass(m) end
end

--- Préchargement, hors dessin : compile les shaders et cuit les images avant que la visière se
-- montre (elle reste masquée en cinématique). Rien ne se dessine. Sans effet la seconde fois,
-- rejouable après view.stop(). La colorimétrie n'a rien à préparer : goggleLight la relit à
-- chaque dessin, seul son shader doit être prêt.
-- @param m l'état du masque : ses fêlures et sa brèche actuelles sont cuites aussi
function view.preload(m)
	local g = love and love.graphics
	if not g then return end
	if g.newShader then
		overlay(g, 'teinte', view.TINT_GLSL)
		overlay(g, 'tube', view.TUBE_GLSL)
		if g.newCanvas and not failed.aberration then
			local ok, err = pcall(prepareFrame, g)
			if not ok then fail('aberration', err) end
		end
	end
	if not love.image then return end
	prepareRed()
	visor_spores.prepare(g)
	swap.prepare(view.vignetteAlpha)
	artImage(g, POINTER_PIXELS, POINTER_COLORS)
	for _, tip in ipairs(POINTER_TIPS) do artImage(g, tip, POINTER_COLORS) end
	if not loadTextures() or not m then return end
	warmGlass(m)
end

--- À appeler hors dessin : pose les deux couches et l'enveloppe de l'image.
function view.attach()
	hookFrame()
	if drawers or not (priorityRenderer and priorityRenderer.add and love and love.graphics) then return end
	local base = (game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY)) or 1000000
	local function layer(fn, what)
		return { draw = function()
			if failed[what] then return end
			local ok, err = pcall(fn, love.graphics, model)
			if not ok then fail(what, err) end
		end }
	end
	view.preload(model) -- une fois par installation : ensuite, les couches sont posées
	local made = { layer(view.drawGround, 'masques au sol'), layer(view.draw, 'visière') }
	local ok, err = pcall(function()
		priorityRenderer:add(made[1], world_layer.FLOOR) -- décor : éclairé par le jeu
		priorityRenderer:add(made[2], base + 20)
	end)
	if ok then drawers = made else fail('couches', err) end
end

function view.stop()
	model = nil
	woundNow, woundAt, warmed = nil, nil, nil
	glassCache, crackCache, redCache, redWork = {}, {}, {}, nil
	unhook()
	if drawers then
		for _, d in ipairs(drawers) do pcall(priorityRenderer.remove, priorityRenderer, d) end
		drawers = nil
	end
	canvas = nil
end

return view
