-- DEAD SIGNAL — lire et écrire des images en octets, dans le bac à sable du jeu.
--
-- Le mod ne livre aucune image tirée du jeu : il peint ses zombies et la tenue du
-- joueur au chargement, en mémoire, à partir des planches installées chez le joueur.
-- Les octets (Data:getString) évitent de dépendre de l'échelle des couleurs, que le
-- jeu change (0-255 au lieu de 0-1), et permettent les mêmes essais hors du jeu.
local pixels = {}

pixels.GAME_SHEETS = 'textures/spritesheets/'

local byte, char, concat = string.byte, string.char, table.concat

--- Planche du jeu, lue dans ses propres fichiers. `api` = love. Une planche de
-- 4096x4096 pèse 64 Mo : elle reste dans l'ImageData (hors mémoire Lua), et on
-- n'en sort que de petits morceaux avec crop(). À rendre avec close().
function pixels.gameSheet(api, name)
	return { data = api.image.newImageData(pixels.GAME_SHEETS .. name .. '.png'), buffers = {} }
end

--- Morceau { w, h, bytes } de la planche (RVBA, 4 octets par pixel, ligne par ligne).
function pixels.crop(api, sheet, x, y, w, h)
	local key = w .. 'x' .. h
	local buffer = sheet.buffers[key]
	if not buffer then
		buffer = api.image.newImageData(w, h)
		sheet.buffers[key] = buffer
	end
	buffer:paste(sheet.data, 0, 0, x, y, w, h)
	local bytes = buffer:getString()
	if #bytes ~= w * h * 4 then
		error('format d\'image inattendu : ' .. #bytes .. ' octets pour ' .. key, 0)
	end
	return { w = w, h = h, bytes = bytes }
end

--- Libère la planche sans attendre le ramasse-miettes.
function pixels.close(sheet)
	if sheet and sheet.data and sheet.data.release then pcall(sheet.data.release, sheet.data) end
	if sheet then sheet.data, sheet.buffers = nil, {} end
end

--- Pixel (x, y) d'un morceau, compté depuis 0 : r, v, b, a de 0 à 255.
function pixels.get(piece, x, y)
	local i = (y * piece.w + x) * 4
	return byte(piece.bytes, i + 1, i + 4)
end

--- Octets -> ImageData (LÖVE 11 : w, h, format, octets ; avant : w, h, octets).
function pixels.toData(api, w, h, bytes)
	local ok, data = pcall(api.image.newImageData, w, h, 'rgba8', bytes)
	if ok and data then return data end
	return api.image.newImageData(w, h, bytes)
end

--- Couleur opaque ou non -> 4 octets, gardés en mémoire : les palettes sont petites.
local packed = {}
function pixels.pack(r, g, b, a)
	local key = ((r * 256 + g) * 256 + b) * 256 + a
	local text = packed[key]
	if not text then
		text = char(r, g, b, a)
		packed[key] = text
	end
	return text
end

--- Liste de w*h textes de 4 octets (indices de 1) -> octets.
function pixels.join(cells, n) return concat(cells, '', 1, n) end

return pixels
