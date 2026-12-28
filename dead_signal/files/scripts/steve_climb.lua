-- DEAD SIGNAL — Steve quitte la planque pour son toit : il marche jusqu'au point d'accès, monte,
-- puis reste à son poste. Calcul seul ; le dessin est dans scripts/sourdine_world.lua.
-- plan : { chemin = { {x, y}, ... } (le dernier : le pied du mur), poste = {x, y} }, en px monde.
local steve_climb = {}

steve_climb.SPEED = 72  -- px/s
steve_climb.CLIMB = 2.2 -- s de montée

local function length(a, b) return math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2) end

--- @return { x, y, angle, pose = 'marche'|'monte'|'toit', t } après `t` s de trajet
function steve_climb.at(plan, t)
	local path, left = plan.chemin, t * steve_climb.SPEED
	for i = 1, #path - 1 do
		local a, b = path[i], path[i + 1]
		local d = length(a, b)
		if left < d then
			local k = left / d
			return { x = a.x + (b.x - a.x) * k, y = a.y + (b.y - a.y) * k,
				angle = math.atan2(b.y - a.y, b.x - a.x), pose = 'marche', t = t }
		end
		left = left - d
	end
	local foot, top = path[#path], plan.poste
	local k = left / steve_climb.SPEED / steve_climb.CLIMB
	local angle = math.atan2(top.y - foot.y, top.x - foot.x)
	if k < 1 then
		return { x = foot.x + (top.x - foot.x) * k, y = foot.y + (top.y - foot.y) * k,
			angle = angle, pose = 'monte', k = k, t = t }
	end
	return { x = top.x, y = top.y, angle = angle, pose = 'toit', t = t }
end

return steve_climb
