-- DEAD SIGNAL — ne pas dessiner ce qui est hors de l'écran.
-- camera:getViewBox du jeu : coin et taille, en pixels du monde, de ce qui est montré.
local view_cull = {}

--- Bords de la vue, élargis de `margin` (le plus grand débordement du dessin autour de son
-- ancre). Sans caméra lisible : tout est visible. @return x0, y0, x1, y1
function view_cull.rect(margin, cam)
	cam = cam or camera
	if cam and cam.getViewBox then
		local ok, x, y, w, h = pcall(cam.getViewBox, cam)
		if ok and type(x) == 'number' and type(w) == 'number' then
			return x - margin, y - margin, x + w + margin, y + h + margin
		end
	end
	return -math.huge, -math.huge, math.huge, math.huge
end

return view_cull
