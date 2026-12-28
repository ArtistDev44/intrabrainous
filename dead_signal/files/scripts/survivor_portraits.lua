-- DEAD SIGNAL — les portraits de Sean et Steve en mode zombie.
--
-- Rien n'est tiré du jeu pour être livré : les portraits sont lus au lancement de la partie
-- dans la planche installée chez le joueur, repeints en mémoire (mêmes visages, palette verte)
-- et recouverts de nos calques (tools/generate_portraits.py). Ils sont réécrits sur place
-- dans la texture du jeu (replacePixels, comme scripts/player_outfit.lua) : dialogues du mod,
-- des cartes, du jeu et des sauvegardes les montrent sans changer un seul identifiant.
-- Quitter le mode zombie remet les pixels d'origine. Toute panne laisse le portrait du jeu.
local survivor = {}

local pixels = require('scripts/pixels')
local asset_paths = require('scripts/asset_paths')
local log = require('scripts/log')
local byte, floor = string.byte, math.floor

survivor.W, survivor.H = 78, 87
survivor.SHEET = 'bs_portraits'
survivor.LAYERS = 'textures/ui/ds_survivor_portraits.png'
-- l'ordre des colonnes de la planche de calques
survivor.NAMES = { 'portrait_sean', 'portrait_sean2', 'portrait_sean3', 'portrait_steve',
	'portrait_steve2', 'portrait_steve3', 'portrait_steve4' }

local BACKGROUND = 0x13141d
-- Les quatorze tons des portraits du jeu -> les nôtres : la lumière violette et cyan devient
-- un contre-jour vert sur une peau chaude. Aucune de ces teintes n'est repeinte par
-- l'interface verte (scripts/ui_tint.lua).
survivor.PALETTE = {
	[BACKGROUND] = 0x0e150f,
	-- ombres : vert profond
	[0x170e3e] = 0x0c2214, [0x180d67] = 0x0f2e19, [0x2a192e] = 0x1a2314, [0x2d195f] = 0x143520,
	[0x41202b] = 0x414622,  -- la chemise : toile olive
	-- peau : olive, puis hâlée
	[0x542d70] = 0x3c4a26, [0x854882] = 0x77703c, [0xbd65a4] = 0xb09656, [0xe790b2] = 0xdfc283,
	-- contre-jour
	[0x09369f] = 0x1d6529, [0x4445bf] = 0x3f7c31, [0x1089c0] = 0x3fa838, [0x1cb9cf] = 0x8ee04c,
}

--- Ton inconnu (planche retouchée par un autre mod) : sa luminosité, sur la même rampe.
local RAMP = { { 0, 0x0e150f }, { 30, 0x143520 }, { 60, 0x3c4a26 }, { 100, 0x77703c }, { 140, 0xb09656 },
	{ 200, 0xdfc283 }, { 256, 0xefd99c } }
function survivor.tone(color)
	local known = survivor.PALETTE[color]
	if known then return known end
	local light = 0.3 * floor(color / 65536) + 0.55 * floor(color / 256 % 256) + 0.15 * (color % 256)
	for i = #RAMP, 1, -1 do
		if light >= RAMP[i][1] then return RAMP[i][2] end
	end
end

-- Matières des ajouts, du plus sombre au plus clair ; les numéros sont ceux de
-- tools/generate_portraits.py.
survivor.MATERIALS = {
	{ 0x222a14, 0x454420, 0x6c6230, 0x978440, 0xc0a75c }, -- 1 chèche
	{ 0x191a0e, 0x2e2813, 0x4a3b1a, 0x6b5424, 0x8f7532 }, -- 2 foulard
	{ 0x0e1c11, 0x152818, 0x1f3720, 0x2b4a26 },           -- 3 capuche
	{ 0x10170c, 0x232a15, 0x3b4120, 0x5b5c2c },           -- 4 sangle
	{ 0x1d6529, 0x3f7c31, 0x3fa838, 0x8ee04c },           -- 5 contre-jour
	{ 0x121d13, 0x16271a, 0x1b3320 },                     -- 6 lueur du fond
}
-- Les échelles de tons du portrait repeint : une retouche monte ou descend sur la sienne.
local LADDERS = {
	{ 0x0c2214, 0x143520, 0x3c4a26, 0x77703c, 0xb09656, 0xdfc283, 0xefd99c }, -- peau
	{ 0x0e150f, 0x1a2314, 0x414622, 0x5e5c30 },                               -- toile
}
for _, ramp in ipairs(survivor.MATERIALS) do LADDERS[#LADDERS + 1] = ramp end
local ALIAS = { [0x0f2e19] = 0x143520, [0x0c2214] = 0x0c2214 }
-- griffure : le même ton que la peau dessous, tiré vers le sang séché
survivor.WOUND = { [0x0c2214] = 0x1c160c, [0x143520] = 0x2c200e, [0x3c4a26] = 0x4c2e14,
	[0x77703c] = 0x6e3c18, [0xb09656] = 0x90501f, [0xdfc283] = 0xb87434, [0xefd99c] = 0xcb8a44 }
-- la touche du vêtement d'origine, reportée sur ce qui le recouvre
local FOLLOW = { [0x13141d] = 0, [0x2a192e] = -1, [0x41202b] = 0 }

--- La couleur `steps` tons plus haut (ou plus bas) sur sa propre échelle.
function survivor.shift(color, steps)
	color = ALIAS[color] or color
	for _, ladder in ipairs(LADDERS) do
		for i, c in ipairs(ladder) do
			if c == color then
				return ladder[math.max(1, math.min(#ladder, i + steps))]
			end
		end
	end
	return color
end

local function material(id, level)
	local ramp = survivor.MATERIALS[id]
	return ramp and ramp[math.max(1, math.min(#ramp, level + 1))]
end

--- Un portrait du jeu + ses trois consignes de peinture -> octets RVBA. Pure, testable.
-- behind ne se pose que sur le fond ; paint pose une matière ; touch décale les tons.
function survivor.compose(piece, behind, paint, touch)
	local out = {}
	for i = 0, piece.w * piece.h - 1 do
		local at = i * 4 + 1
		local r, g, b, a = byte(piece.bytes, at, at + 3)
		local source = r * 65536 + g * 256 + b
		local color = survivor.tone(source)
		if source == BACKGROUND then
			local id, level, _, alpha = byte(behind.bytes, at, at + 3)
			if alpha > 0 then color = material(id, level) or color end
		end
		local id, level, follow, alpha = byte(paint.bytes, at, at + 3)
		if alpha > 0 then
			color = material(id, level + (follow == 1 and FOLLOW[source] or 0)) or color
		end
		local op, steps, _, marked = byte(touch.bytes, at, at + 3)
		if marked > 0 then
			color = survivor.shift(color, steps - 128)
			if op == 2 then color = survivor.WOUND[ALIAS[color] or color] or color end
		end
		out[i + 1] = string.char(floor(color / 65536), floor(color / 256) % 256, color % 256, a)
	end
	return table.concat(out)
end

local state = { applied = false, failed = false }

local function loveAPI() return (survivor._deps or {}).love or love end
local function quads()
	local loader = (survivor._deps or {}).quadLoader or quadLoader
	return loader and loader.allQuads
end

local function dlog(msg) pcall(log.write, '[DS] portraits : ' .. tostring(msg)) end

--- Les portraits chargés, à la taille attendue.
local function targets()
	local all, list = quads() or {}, {}
	for column, name in ipairs(survivor.NAMES) do
		local quad = all[name]
		if quad and quad.texture and quad.w == survivor.W and quad.h == survivor.H then
			list[#list + 1] = { column = column - 1, name = name, texture = quad.texture, x = quad.x, y = quad.y }
		end
	end
	return list
end

local overlay -- notre planche de calques, gardée en mémoire (380 Ko)

--- Lit les calques dans le dossier du mod (chemins : voir scripts/world_art.lua). À appeler
-- pendant main.lua : un mod du Workshop n'y lit ses fichiers que par un chemin relatif.
function survivor.preload(directory)
	if overlay then return true end
	local api = loveAPI()
	local resolved = asset_paths.resolve(directory, survivor.LAYERS)
	local failures = {}
	for _, path in ipairs({ survivor.LAYERS, resolved, 'intravenous/' .. resolved }) do
		local ok, data = pcall(api.image.newImageData, path)
		if ok and data then
			overlay = { data = data, buffers = {} }
			return true
		end
		failures[#failures + 1] = path .. ' : ' .. tostring(data)
	end
	error(table.concat(failures, ' | '), 0)
end

local function put(api, texture, target, bytes, last)
	local data = pixels.toData(api, survivor.W, survivor.H, bytes)
	texture:replacePixels(data, 1, 1, target.x, target.y, last)
	if data.release then data:release() end
end

--- Réécrit chaque portrait. `paint(morceau, cible)` -> octets. Tout est calculé avant la
-- première écriture : une panne de lecture ne touche à rien.
local function rewrite(paint)
	local api, list = loveAPI(), targets()
	if #list == 0 then error('aucun portrait chargé', 0) end
	local sheet = pixels.gameSheet(api, survivor.SHEET)
	local ok, painted = pcall(function()
		local width = list[1].texture.getWidth and list[1].texture:getWidth()
		if width and sheet.data.getWidth and width ~= sheet.data:getWidth() then
			error('planche d\'une autre taille que la texture', 0)
		end
		local result = {}
		for i, t in ipairs(list) do
			result[i] = paint(pixels.crop(api, sheet, t.x, t.y, survivor.W, survivor.H), t)
		end
		return result
	end)
	pixels.close(sheet)
	if not ok then error(painted, 0) end
	for i, t in ipairs(list) do put(api, t.texture, t, painted[i], i == #list) end
	return #list, list[1].texture
end

local function apply(directory)
	local api = loveAPI()
	survivor.preload(directory)
	return rewrite(function(piece, t)
		-- le tampon de crop() resert au morceau suivant : on garde les octets
		local layer = {}
		for row = 0, 2 do
			layer[row] = { bytes = pixels.crop(api, overlay, t.column * survivor.W, row * survivor.H,
				survivor.W, survivor.H).bytes }
		end
		return survivor.compose(piece, layer[0], layer[1], layer[2])
	end)
end

--- Aligne les portraits sur le mode voulu. Sans effet si rien n'a changé.
function survivor.sync(wanted, directory)
	wanted = wanted == true and not state.failed
	if wanted == state.applied then return state.applied end
	if wanted then
		local ok, count, texture = pcall(apply, directory)
		if ok then
			state.applied, state.texture = true, texture
			dlog(count .. ' repeints')
		else
			state.failed = true -- pas de nouvel essai à chaque carte
			dlog('portraits du jeu gardés : ' .. tostring(count))
			pcall(rewrite, function(piece) return piece.bytes end)
		end
	else
		local ok, err = pcall(rewrite, function(piece) return piece.bytes end)
		if not ok then dlog('ÉCHEC restauration : ' .. tostring(err)) end
		state.applied, state.texture = false, nil
	end
	return state.applied
end

function survivor.applied() return state.applied end

--- Le jeu a rechargé ses textures (résolution) : elles ont déjà les pixels d'origine.
function survivor.forget() state.applied, state.texture = false, nil end

function survivor._reset() state.applied, state.failed, state.texture, overlay = false, false, nil, nil end

return survivor
