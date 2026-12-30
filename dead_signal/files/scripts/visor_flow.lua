-- DEAD SIGNAL — le chemin du sang sur le verre brisé de la visière.
--
-- Le sang ne tient que sur le verre. Là où un morceau manque, ou pend si décroché qu'il se lit
-- comme un trou (textures/visor/ds_hold_R_P.png, tools/generate_visor_glass.py), rien ne se pose.
-- Une goutte qui arrive au bord suit le rebord vers le bas, comme sur une vitre cassée, et
-- s'amasse à son point le plus bas, où elle pend.
--
-- Tout est en cases : une case = 3 px d'écran en 1080p, 640 × 360 cases pour l'écran.
local visor_flow = {}

visor_flow.COLS, visor_flow.ROWS = 640, 360
visor_flow.SEEK = 70   -- cases : jusqu'où une goutte cherche la pente le long du rebord
visor_flow.SMEAR = 9   -- cases : autour d'une tache, le rebord en garde sur sa tranche

local floor, abs = math.floor, math.abs

--- La carte de ce qui tient. @param bytes RVBA de 640 × 360, l'alpha dit le verre ; nil : entier
-- mirror : -1, verre retourné de gauche à droite ; cols : cases dans la largeur de l'écran
function visor_flow.map(bytes, mirror, cols)
	local W, H = visor_flow.COLS, visor_flow.ROWS
	cols = cols or W
	local byte = string.byte
	return function(x, y)
		if x < 0 or y < 0 or x >= cols or y >= H then return true end
		if not bytes then return true end
		local col = floor((x + 0.5) * W / cols)
		if mirror and mirror < 0 then col = W - 1 - col end
		return byte(bytes, (y * W + col) * 4 + 4) > 127
	end
end

--- Le verre s'arrête-t-il à côté de cette case ?
local function rim(solid, x, y)
	return not (solid(x, y + 1) and solid(x - 1, y) and solid(x + 1, y) and solid(x, y - 1))
end
visor_flow.rim = rim

-- De quel côté le rebord descend-il ? Le plus proche ; nil : c'est son point le plus bas.
local function downhill(solid, x, y, side)
	local best, bestAt
	for _, dir in ipairs({ side, -side }) do
		for k = 1, visor_flow.SEEK do
			if not solid(x + dir * k, y) then break end
			if solid(x + dir * k, y + 1) then
				if not best or k < bestAt then best, bestAt = dir, k end
				break
			end
		end
	end
	return best
end

--- Le trajet d'une goutte. @param length cases à parcourir ; sway(ligne) : écart en serpentant
-- @return liste de { x, y, rim } depuis le départ, et true si elle s'arrête en pendant au rebord
function visor_flow.path(solid, x, y, length, sway)
	local path = {}
	if not solid(x, y) then return path, false end
	path[1] = { x = x, y = y, rim = rim(solid, x, y) }
	local dir, row, drift = nil, 0, 0
	while #path < length and y < visor_flow.ROWS do
		if solid(x, y + 1) then
			dir, y, row = nil, y + 1, row + 1
			local wanted = sway and sway(row) or 0
			local step = wanted > drift and 1 or wanted < drift and -1 or 0
			drift = wanted
			if step ~= 0 and solid(x + step, y) and not rim(solid, x, y) then x = x + step end
		else
			dir = dir or downhill(solid, x, y, sway and sway(row + 7) < 0 and -1 or 1)
			if not dir then return path, true end
			x = x + dir
		end
		path[#path + 1] = { x = x, y = y, rim = rim(solid, x, y) }
	end
	return path, false
end

--- La tranche du verre salie autour de (x, y) : cases du rebord à moins de `radius`, une partie
-- seulement (rng). @return liste de { x, y }, la plus basse en premier
function visor_flow.smear(solid, x, y, radius, rng)
	local cells = {}
	for dy = -radius, radius do
		for dx = -radius, radius do
			if dx * dx + dy * dy <= radius * radius and solid(x + dx, y + dy) and rim(solid, x + dx, y + dy)
				and rng() < 1.15 - math.sqrt(dx * dx + dy * dy) / radius then
				cells[#cells + 1] = { x = x + dx, y = y + dy }
			end
		end
	end
	table.sort(cells, function(a, b) return a.y > b.y or a.y == b.y and abs(a.x - x) < abs(b.x - x) end)
	return cells
end

return visor_flow
