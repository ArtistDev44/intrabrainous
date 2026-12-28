-- DEAD SIGNAL — les planques : aucune matière fongique (pousses, colonies, corps au mur, nids,
-- spores) ni apparition d'infectés. Rectangles en px monde, par carte. Calcul seul.
local safe_zone = {}

safe_zone.MARGIN = 48 -- px : la plus large des colonies ne déborde pas dans la planque

safe_zone.RECTS = {
	sourdine_1 = { { x0 = 0, y0 = 848, x1 = 848, y1 = 1632 } },
	sourdine_2 = { { x0 = 0, y0 = 4304, x1 = 864, y1 = 4992 } },
	sourdine_3 = { { x0 = 0, y0 = 5440, x1 = 960, y1 = 6304 } },
	-- ANTIDOTE : la cabane de Steve (tools/map_antidote/carte_antidote.py)
	antidote = { { x0 = 0, y0 = 3056, x1 = 352, y1 = 3424 } },
}

--- @return les rectangles de la carte, ou nil
function safe_zone.rects(mapID) return mapID and safe_zone.RECTS[mapID] or nil end

--- Le point est-il dans un de ces rectangles, élargis de `margin` ?
function safe_zone.contains(rects, x, y, margin)
	local m = margin or 0
	for _, r in ipairs(rects or {}) do
		if x >= r.x0 - m and x <= r.x1 + m and y >= r.y0 - m and y <= r.y1 + m then return true end
	end
	return false
end

--- La liste (éléments { x, y }) sans ce qui tombe dans une planque.
function safe_zone.strip(list, rects)
	if not rects then return list end
	local out = {}
	for _, item in ipairs(list) do
		if not safe_zone.contains(rects, item.x, item.y, safe_zone.MARGIN) then out[#out + 1] = item end
	end
	return out
end

--- Faut-il refuser une apparition ici ? La planque, et le rayon de calme owner.sdCalm.
function safe_zone.calm(owner, x, y)
	if safe_zone.contains(safe_zone.rects(owner.currentMapID), x, y) then return true end
	local c = owner.sdCalm
	return c ~= nil and (x - c.x) ^ 2 + (y - c.y) ^ 2 < c.r * c.r
end

return safe_zone
