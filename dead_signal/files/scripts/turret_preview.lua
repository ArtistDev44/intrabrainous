-- DEAD SIGNAL — l'aperçu fantôme d'une tourelle avant de la poser (scripts/turrets.lua).
--
-- Au sol : sa vraie zone (portée, arc ; pour l'explosion, le souffle), coupée par les murs de la
-- carte ; la tourelle en transparence ; trois pictogrammes (balles, éclat, œil). La géométrie
-- n'est recalculée que quand la case, la visée ou le modèle change, et au plus toutes les
-- REFRESH secondes : jamais à chaque image.
local preview = {}

preview.RAYS = 16      -- rayons sur l'arc
preview.STEPS = 3      -- dichotomie d'un rayon coupé : précision de portée / 8
preview.REFRESH = 0.2  -- s
preview.ICONS = { 'mg', 'blast', 'scan' }

local cache = { key = nil, at = -1, points = {} }

--- Longueur libre d'un rayon. `clear(x1, y1, x2, y2)` : rien entre ces deux points.
local function reach(clear, x, y, cos, sin, range)
	if clear(x, y, x + cos * range, y + sin * range) then return range end
	local low, high = 0, range
	for _ = 1, preview.STEPS do
		local mid = (low + high) / 2
		if clear(x, y, x + cos * mid, y + sin * mid) then low = mid else high = mid end
	end
	return low
end

--- Le contour de la zone, { x, y, x, y... } à partir de la tourelle.
function preview.zone(kind, x, y, angle, range, arc, clear, time)
	local key = string.format('%s:%d:%d:%d', kind, math.floor(x / 8), math.floor(y / 8), math.floor(angle / 6))
	if cache.key == key or (cache.key and time - cache.at < preview.REFRESH and time >= cache.at) then
		return cache.points
	end
	cache.key, cache.at = key, time
	local points = { x, y }
	for i = 0, preview.RAYS do
		local a = math.rad(angle - arc / 2 + arc * i / preview.RAYS)
		local cos, sin = math.cos(a), math.sin(a)
		local d = reach(clear, x, y, cos, sin, range)
		points[#points + 1], points[#points + 2] = x + cos * d, y + sin * d
	end
	cache.points = points
	return points
end

function preview.reset() cache.key, cache.at, cache.points = nil, -1, {} end

--- @param spot { kind, x, y, angle, points, radius, range, blocked }
function preview.drawZone(g, spot, color)
	local points = spot.points
	local r, gr, b = color[1], color[2], color[3]
	if spot.blocked then r, gr, b = 225, 70, 55 end
	-- En éventail de triangles : le contour n'est pas convexe quand un mur le coupe.
	g.setColor(r, gr, b, 34)
	for i = 3, #points - 3, 2 do
		g.polygon('fill', points[1], points[2], points[i], points[i + 1], points[i + 2], points[i + 3])
	end
	g.setColor(r, gr, b, 190)
	for i = 1, #points - 1, 2 do
		local j = i + 2 > #points - 1 and 1 or i + 2
		g.line(points[i], points[i + 1], points[j], points[j + 1])
	end
	if spot.radius then -- le souffle, à mi-portée dans l'axe
		local a = math.rad(spot.angle)
		local d = math.min(spot.range * 0.6, math.max(0, spot.range - spot.radius))
		g.circle('line', spot.x + math.cos(a) * d, spot.y + math.sin(a) * d, spot.radius)
	end
end

local function icon(g, kind, x, y)
	if kind == 'mg' then
		for i = -1, 1 do
			g.line(x - 6, y + i * 4, x - 2, y + i * 4)
			g.rectangle('fill', x, y + i * 4 - 1, 5, 2)
		end
	elseif kind == 'blast' then
		for i = 0, 7 do
			local a = i * math.pi / 4
			g.line(x + math.cos(a) * 3, y + math.sin(a) * 3, x + math.cos(a) * 7, y + math.sin(a) * 7)
		end
	else
		g.polygon('line', x - 8, y, x - 3, y - 4, x + 3, y - 4, x + 8, y, x + 3, y + 4, x - 3, y + 4)
		g.rectangle('fill', x - 2, y - 2, 4, 4)
	end
end

--- Les trois pictogrammes sous le fantôme ; le modèle choisi est encadré.
function preview.drawIcons(g, x, y, chosen, color)
	for i, kind in ipairs(preview.ICONS) do
		local cx = x + (i - 2) * 22
		g.setColor(8, 10, 8, 210)
		g.rectangle('fill', cx - 10, y - 10, 20, 20)
		if kind == chosen then
			g.setColor(color[1], color[2], color[3], 255)
			g.rectangle('line', cx - 10, y - 10, 20, 20)
		else
			g.setColor(150, 160, 140, 200)
		end
		icon(g, kind, cx, y)
	end
end

return preview
