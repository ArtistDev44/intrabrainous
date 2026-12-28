-- DEAD SIGNAL — les corps du décor d'horreur sont les zombies du mod, pas des dessins à part.
--
-- textures/world/ds_horror.png ne contient que le mobilier (dessous) et ds_horror_over.png ce
-- qui recouvre un corps (draps, rideaux, portes), aux mêmes places. Au chargement, les corps
-- sont peints par scripts/zombie_painter sur les images du jeu installé chez le joueur, puis
-- posés au pixel près entre les deux couches. Aucune image tirée du jeu n'est livrée.
-- Les mêmes fonctions tournent hors du jeu (tools/generate_horror_assets.py).
local pixels = require('scripts/pixels')

local horror_bodies = {}

horror_bodies.ATLAS = 'textures/world/ds_horror.png'
horror_bodies.OVER = 'textures/world/ds_horror_over.png'
horror_bodies.CLASS = 'normal'
local PREFIX = 'ds_zombie_' -- pour la lecture seulement : on ne dépend pas de la planche chargée

-- Morceaux d'images de zombie : un bras tendu, les deux, une tête avec ses épaules.
local HAND = { 11, 0, 7, 11 }
local HANDS = { 10, 0, 16, 10 }
local HEAD = { 6, 0, 12, 12 }

-- nom -> couches, dans l'ordre : { image, x, y (coin du morceau tourné, dans l'objet),
-- turn = quarts de tour horaires, crop = { x, y, w, h } dans l'image, dim = assombrissement,
-- front = vrai : par-dessus ds_horror_over }.
horror_bodies.SCENES = {
	ds_h_corpse = { { 'death_1_15', 16, 2 } },
	ds_h_corpse_sitting = { { 'idle_sit_breathe_1', 12, 9, turn = 2 } },
	ds_h_body_pile_1 = {
		{ 'death_2_13', 10, 20, turn = 1 }, { 'death_3_8', 50, 7 },
		{ 'death_4_16', 20, 8, turn = 1 }, { 'death_1_15', 24, 42, turn = 3 },
		{ 'death_3_8', 12, 46, turn = 1, dim = 0.92 }, { 'death_4_16', 58, 27, turn = 3 },
	},
	ds_h_body_pile_2 = {
		{ 'death_3_8', 8, 14, turn = 1 }, { 'death_1_15', 46, 7, turn = 2 },
		{ 'death_4_16', 16, 38, turn = 3 }, { 'death_1_15', 20, 26, turn = 3, dim = 0.85 },
	},
	ds_h_sheeted_bed = { { 'pose_bang_3', 36, 42, turn = 2, crop = HAND, front = true } },
	ds_h_screen = {
		{ 'unarmed_idle_1', 30, 5, turn = 2 },
		{ 'pose_bang_3', 13, 20, turn = 2, crop = HANDS },
	},
	ds_h_wardrobe_ajar = {
		{ 'unarmed_idle_1', 30, 23, turn = 2, crop = HEAD, dim = 0.5 },
		{ 'pose_bang_3', 28, 31, turn = 2, crop = HANDS, front = true },
	},
	ds_h_bodybags = { { 'death_1_15', 65, 7, turn = 2, crop = { 0, 35, 18, 16 } } },
	ds_h_morgue = { { 'death_1_15', 55, 15, crop = { 0, 28, 18, 23 } } },
	ds_h_tarp_body = {
		{ 'death_1_15', 21, 16, turn = 2 },
		{ 'pose_bang_3', 48, 37, turn = 1, crop = HAND },
	},
	ds_h_tarp_stack = { { 'unarmed_idle_1', 49, 32, turn = 2, crop = HEAD, dim = 0.62 } },
	ds_h_dumpster = {
		{ 'unarmed_idle_1', 47, 26, turn = 2, crop = HEAD, dim = 0.65 },
		{ 'pose_bang_3', 48, 33, turn = 2, crop = HANDS, front = true },
	},
	ds_h_plastic_curtain = { { 'unarmed_idle_1', 39, 7, turn = 2 } },
	ds_h_bathtub_curtain = {
		{ 'death_1_15', 13, 13, turn = 2, dim = 0.6 },
		{ 'pose_bang_3', 26, 30, turn = 3, crop = HAND, front = true },
	},
}

--- Un morceau d'image peinte dans le tampon `cells` (w × h cases { r, v, b, a }).
local function stamp(cells, w, h, sheet, sheetW, frame, layer)
	local crop, turn, dim = layer.crop or { 0, 0, frame.w, frame.h }, layer.turn or 0, layer.dim or 1
	local cw, ch = crop[3], crop[4]
	for v = 0, ch - 1 do
		for u = 0, cw - 1 do
			local sx, sy = crop[1] + u, crop[2] + v
			if sx < frame.w and sy < frame.h then
				local i = ((frame.y + sy) * sheetW + frame.x + sx) * 4
				local r, g, b, a = sheet:byte(i + 1, i + 4)
				if a > 0 then
					local x, y = u, v
					if turn == 1 then x, y = ch - 1 - v, u
					elseif turn == 2 then x, y = cw - 1 - u, ch - 1 - v
					elseif turn == 3 then x, y = v, cw - 1 - u end
					x, y = x + layer[2], y + layer[3]
					if x >= 0 and y >= 0 and x < w and y < h then
						cells[y * w + x + 1] = { math.floor(r * dim), math.floor(g * dim), math.floor(b * dim), a }
					end
				end
			end
		end
	end
end

--- Pose la couche de recouvrement (alpha) sur le tampon.
local function cover(cells, w, h, over, atlasW, rect)
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local i = ((rect.y + y) * atlasW + rect.x + x) * 4
			local r, g, b, a = over:byte(i + 1, i + 4)
			if a > 0 then
				local k = y * w + x + 1
				local below = cells[k]
				local s, d = a / 255, below[4] / 255
				local out = s + d * (1 - s)
				local function mix(top, bottom) return math.floor((top * s + bottom * d * (1 - s)) / out + 0.5) end
				cells[k] = { mix(r, below[1]), mix(g, below[2]), mix(b, below[3]), math.floor(out * 255 + 0.5) }
			end
		end
	end
end

--- Octets RVBA de l'atlas complété. `painted` : planche peinte (painter.paint), `frames` :
-- painter.frames(), `places` : nom d'objet -> { x, y, w, h } dans l'atlas.
function horror_bodies.compose(painted, frames, places, under, over, atlasW, atlasH)
	local byName = {}
	for _, frame in ipairs(frames) do byName[frame.name] = frame end
	local rows, width = {}, atlasW * 4
	for y = 0, atlasH - 1 do rows[y] = under:sub(y * width + 1, (y + 1) * width) end
	for name, layers in pairs(horror_bodies.SCENES) do
		local rect = places[name]
		if not rect then error('objet absent de l\'atlas : ' .. name, 0) end
		local w, h, cells = rect.w, rect.h, {}
		for y = 0, h - 1 do
			for x = 0, w - 1 do
				local i = (rect.x + x) * 4
				local r, g, b, a = rows[rect.y + y]:byte(i + 1, i + 4)
				cells[y * w + x + 1] = { r, g, b, a }
			end
		end
		local function bodies(front)
			for _, layer in ipairs(layers) do
				if (layer.front == true) == front then
					local frame = byName[layer[1]]
					if not frame then error('image de zombie absente : ' .. layer[1], 0) end
					stamp(cells, w, h, painted, frames.w, frame, layer)
				end
			end
		end
		bodies(false)
		cover(cells, w, h, over, atlasW, rect)
		bodies(true)
		for y = 0, h - 1 do
			local line = {}
			for x = 0, w - 1 do
				local c = cells[y * w + x + 1]
				line[x + 1] = pixels.pack(c[1], c[2], c[3], c[4])
			end
			local row = rows[rect.y + y]
			rows[rect.y + y] = row:sub(1, rect.x * 4) .. table.concat(line) .. row:sub((rect.x + w) * 4 + 1)
		end
	end
	local out = {}
	for y = 0, atlasH - 1 do out[y + 1] = rows[y] end
	return table.concat(out)
end

--- Lit un fichier image du mod : premier chemin qui répond.
local function read(api, paths, file)
	local failures = {}
	for _, path in ipairs(paths(file)) do
		local ok, data = pcall(api.image.newImageData, path)
		if ok and data then return data end
		failures[#failures + 1] = path .. ' : ' .. tostring(data)
	end
	error(table.concat(failures, ' | '), 0)
end

--- Dans le jeu : remplace la texture ds_horror déjà chargée par l'atlas complété.
-- `quads` = quadLoader.allQuads, `paths(fichier)` -> chemins à essayer. Sans effet si déjà fait.
-- Toute anomalie lève une erreur : le mobilier reste alors affiché sans ses corps.
function horror_bodies.paint(api, quads, paths)
	local painter = require('scripts/zombie_painter')
	local witness = quads.ds_h_corpse
	if not witness then error('atlas ds_horror non chargé', 0) end
	if witness.dsPainted then return end
	local texture = witness.texture
	if not (texture and texture.replacePixels) then error('replacePixels absent', 0) end
	local places = {}
	for name in pairs(horror_bodies.SCENES) do
		local quad = quads[name]
		if not quad or quad.texture ~= texture then error('image absente : ' .. name, 0) end
		places[name] = { x = tonumber(quad.x), y = tonumber(quad.y), w = tonumber(quad.w), h = tonumber(quad.h) }
	end
	local under = read(api, paths, horror_bodies.ATLAS)
	local over = read(api, paths, horror_bodies.OVER)
	local w, h = under:getWidth(), under:getHeight()
	if over:getWidth() ~= w or over:getHeight() ~= h then error('les deux planches diffèrent de taille', 0) end
	local painted = painter.paint(painter.read(api, quads), horror_bodies.CLASS)
	local bytes = horror_bodies.compose(painted, painter.frames(), places, under:getString(), over:getString(), w, h)
	texture:replacePixels(pixels.toData(api, w, h, bytes), 1, 1, 0, 0, true)
	horror_bodies.composed = { w = w, h = h, bytes = bytes } -- scripts/patina part de cette image
	witness.dsPainted = true
end

return horror_bodies
