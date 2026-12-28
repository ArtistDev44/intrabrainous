-- DRONE : marques des cibles, proposition A « coins numérotés ». Tout le choix visuel est
-- ici : remplacer ce fichier suffit pour passer à la proposition B ou C.
-- marks.draw(g, font, liste, u) ; liste = { x, y (écran), kind, index } avec kind =
-- 'hover' | 'selected' | 'faded' (hors de portée ou masquée) | 'strike' ; u = échelle.
local marks = {}

marks.RED = { 226, 62, 52 }

local function corners(g, x, y, r, size, width, alpha)
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			local cx, cy = x + sx * r, y + sy * r
			g.setLineWidth(width + 2)
			g.setColor(8, 8, 10, alpha)
			g.line(cx - sx * size, cy, cx, cy, cx, cy - sy * size)
			g.setLineWidth(width)
			g.setColor(marks.RED[1], marks.RED[2], marks.RED[3], alpha)
			g.line(cx - sx * size, cy, cx, cy, cx, cy - sy * size)
		end
	end
end

function marks.draw(g, font, list, u)
	for _, mark in ipairs(list) do
		local x, y = mark.x, mark.y
		if mark.kind == 'hover' then
			corners(g, x, y, 17 * u, 5 * u, u, 200)
		elseif mark.kind == 'strike' then
			corners(g, x, y, 10 * u, 8 * u, 2 * u, 255)
			g.setColor(255, 226, 220, 255)
			g.circle('fill', x, y, 5 * u)
		else
			local alpha = mark.kind == 'faded' and 100 or 255
			corners(g, x, y, 14 * u, 8 * u, 2 * u, alpha)
			if mark.index and font then
				local label = tostring(mark.index)
				local tx, ty = math.floor(x - font:getWidth(label) / 2), math.floor(y - 30 * u)
				g.setFont(font)
				g.setColor(8, 8, 10, alpha)
				for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
					g.print(label, tx + o[1], ty + o[2])
				end
				g.setColor(marks.RED[1], marks.RED[2], marks.RED[3], alpha)
				g.print(label, tx, ty)
			end
		end
	end
	g.setLineWidth(1)
end

return marks
