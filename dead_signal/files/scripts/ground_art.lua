-- DEAD SIGNAL — les objets du mod posés au sol, dans le style des objets du jeu : pixels, contour
-- sombre, faces éclairées d'en haut à gauche, patine, ombre de contact qui suit la silhouette.
-- Dessinés avant la composition du jeu (scripts/world_layer.lua) : lampes, champ de vision et
-- vision nocturne s'y appliquent comme au reste du décor.
local ground_art = {}

ground_art.SHADOW = { { 1, 2, 70 }, { 0, 1, 110 } } -- dx, dy, alpha

local function noise(x, y)
	local v = math.sin(x * 12.9898 + y * 78.233) * 43758.5453
	return v - math.floor(v)
end

--- Couleur d'une case, patine comprise : taches de crasse et éraflures, fixes d'une image à
-- l'autre. Le contour ('o') reste net.
function ground_art.color(colors, key, col, row)
	local c = colors[key]
	if not c then return nil end
	if key == 'o' then return c[1], c[2], c[3] end
	local n = noise(col, row)
	local k = n < 0.14 and 0.78 or n > 0.93 and 1.16 or 0.96 + 0.08 * noise(row, col)
	return math.min(255, c[1] * k), math.min(255, c[2] * k), math.min(255, c[3] * k)
end

-- Peint une fois en image : case par case, chaque pixel serait un tracé à lui seul.
local images = setmetatable({}, { __mode = 'k' }) -- [g] = { [rows] = image ou false }

local function image(g, rows, colors)
	local cache = images[g]
	if not cache then cache = {} images[g] = cache end
	local made = cache[rows]
	if made == nil then
		local ok, result = pcall(function()
			local data = love.image.newImageData(#rows[1], #rows)
			for row, line in ipairs(rows) do
				for col = 1, #line do
					local r, gr, b = ground_art.color(colors, line:sub(col, col), col, row)
					-- ImageData:setPixel lit 0-1
					if r then data:setPixel(col - 1, row - 1, r / 255, gr / 255, b / 255, 1) end
				end
			end
			local picture = g.newImage(data)
			picture:setFilter('nearest', 'nearest')
			return picture
		end)
		made = ok and result or false
		cache[rows] = made
	end
	return made
end

--- L'objet `rows` centré en (x, y). angle : radians ; mirror : retourné.
function ground_art.draw(g, rows, colors, x, y, angle, mirror)
	local w, h = #rows[1], #rows
	local picture = image(g, rows, colors)
	if picture then
		local ox, oy, sx = w / 2, h / 2, mirror and -1 or 1
		for _, s in ipairs(ground_art.SHADOW) do
			g.setColor(0, 0, 0, s[3])
			g.draw(picture, x + s[1], y + s[2], angle or 0, sx, 1, ox, oy)
		end
		g.setColor(255, 255, 255, 255)
		g.draw(picture, x, y, angle or 0, sx, 1, ox, oy)
		return
	end
	-- sans love.image (essais) : case par case, sans rotation
	local left, top = math.floor(x - w / 2), math.floor(y - h / 2)
	g.setColor(0, 0, 0, 90)
	g.ellipse('fill', x, y + h / 2 - 1, w / 2 - 1, h / 5, 14)
	for row, line in ipairs(rows) do
		for col = 1, #line do
			local r, gr, b = ground_art.color(colors, line:sub(col, col), col, row)
			if r then
				g.setColor(r, gr, b, 255)
				g.rectangle('fill', left + col - 1, top + row - 1, 1, 1)
			end
		end
	end
	g.setColor(255, 255, 255, 255)
end

--- Pose d'un objet tirée de sa place : la même à chaque image et à chaque chargement.
-- @return angle (au plus `spread` radians de part et d'autre), retourné, tirage 0..1
function ground_art.pose(x, y, spread)
	local a, b = noise(math.floor(x), math.floor(y)), noise(math.floor(y) + 7, math.floor(x) + 3)
	return (a - 0.5) * 2 * (spread or 0.5), b > 0.5, noise(math.floor(x) + 11, math.floor(y) + 5)
end

-- La besace du butin d'un boss et le ballot d'une réserve, sa bande à la couleur de la spécialité.
ground_art.SATCHEL = {
	'.....oooo......',
	'....o....o.....',
	'..oooooooooo...',
	'.ohhhhhhhhhhoo.',
	'ohrrrrrrrrrrrdo',
	'ohrtttttttttrdo',
	'orrrrryyrrrrddo',
	'orrrrryyrrrrddo',
	'.odddddddddddo.',
	'..ooooooooooo..',
}
ground_art.BUNDLE = {
	'...oooooooo...',
	'.oohhhhthhhoo.',
	'ohhhhhhtthhhdo',
	'ohrrrrrttrrrdo',
	'orrrrrrttrrrdo',
	'ottttttttttttr',
	'orrrrrrttrrddo',
	'.odddddttdddo.',
	'..oooooooooo..',
}
ground_art.CANVAS = {
	o = { 14, 15, 11 }, h = { 122, 112, 80 }, r = { 94, 86, 60 }, d = { 62, 57, 42 },
	y = { 170, 148, 82 },
}

local tinted = {}

--- La palette de toile avec la bande `t` à la couleur c, ternie vers la toile.
function ground_art.tagged(c)
	local key = c[1] * 65536 + c[2] * 256 + c[3]
	local colors = tinted[key]
	if not colors then
		colors = {}
		for k, v in pairs(ground_art.CANVAS) do colors[k] = v end
		colors.t = { c[1] * 0.55 + 36, c[2] * 0.55 + 32, c[3] * 0.55 + 22 }
		tinted[key] = colors
	end
	return colors
end

--- Un dessin par couleur : le cache d'images est tenu par la table des lignes.
local stripes = {}
function ground_art.bundle(g, c, x, y, angle, mirror)
	local colors = ground_art.tagged(c)
	local rows = stripes[colors]
	if not rows then
		rows = {}
		for i, line in ipairs(ground_art.BUNDLE) do rows[i] = line end
		stripes[colors] = rows
	end
	ground_art.draw(g, rows, colors, x, y, angle, mirror)
end

return ground_art
