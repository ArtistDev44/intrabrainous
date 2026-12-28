-- DEAD SIGNAL — anneaux en pixels du monde, à la manière des images du jeu (pas de cercle lissé).
local ring = {}

local floor, sin, cos, pi, max = math.floor, math.sin, math.cos, math.pi, math.max

--- Arc depuis le haut, dans le sens des aiguilles. @param part 0..1 ; size : côté d'un pixel ;
--- gap : fait des segments (un trou tous les `gap` pas), nil : trait plein.
--- squash : aplatit en hauteur (un cadran posé au sol).
function ring.draw(g, x, y, radius, part, size, gap, squash)
	if part <= 0 then return end
	local steps = max(8, floor(2 * pi * radius / size * 1.15))
	local drawn = {}
	for i = 0, floor(steps * math.min(1, part)) do
		if not (gap and i % gap == gap - 1) then
			local a = -pi / 2 + 2 * pi * i / steps
			local px = floor(x + cos(a) * radius - size / 2 + 0.5)
			local py = floor(y + sin(a) * radius * (squash or 1) - size / 2 + 0.5)
			local key = px * 65536 + py
			if not drawn[key] then
				drawn[key] = true
				g.rectangle('fill', px, py, size, size)
			end
		end
	end
end

return ring
