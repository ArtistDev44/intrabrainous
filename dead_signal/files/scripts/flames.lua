-- DEAD SIGNAL — flammes et fumée dessinées avec les images du cocktail Molotov du jeu
-- (objects/fire_spreading.lua : molotov_fire_1..6 et molotov_smoke_1..6, une image par 0,1 s).
-- Décor seulement : ni dégâts, ni lumière du moteur. Sans les images, rien n'est dessiné.
local flames = {}

flames.FRAMES = 6
flames.DELAY = 0.1   -- s par image, comme dans le jeu

local function quad(name)
	local quads = quadLoader and quadLoader.allQuads
	local q = quads and quads[name]
	return q and q.quad and q.texture and q or nil
end

local function stamp(g, name, x, y, size, mirror)
	local q = quad(name)
	if not q then return end
	local w, h = tonumber(q.w) or 32, tonumber(q.h) or 32
	local k = size / math.max(w, h)
	g.draw(q.texture, q.quad, x, y, 0, mirror and -k or k, k, w / 2, h / 2)
end

local function image(t, seed)
	return math.floor(t / flames.DELAY + seed * 2.3) % flames.FRAMES + 1
end

--- Un foyer : des langues de feu décalées, serrées autour de (x, y).
-- size : côté d'une langue en px ; spread_x, spread_y : étendue du foyer.
function flames.fire(g, x, y, t, seed, count, size, spread_x, spread_y)
	g.setColor(255, 255, 255, 255)
	for k = 1, count do
		local a = k * 2.4 + seed
		local d = math.sqrt((k - 0.5) / count)
		stamp(g, 'molotov_fire_' .. image(t, k + seed), x + math.cos(a) * d * spread_x,
			y + math.sin(a) * d * spread_y, size * (1.15 - 0.4 * d), k % 2 == 0)
	end
end

--- La fumée du foyer : des bouffées qui montent, grossissent et s'effacent.
function flames.smoke(g, x, y, t, seed, size)
	for k = 1, 3 do
		local up = (t * 0.3 + k / 3 + seed * 0.1) % 1
		g.setColor(255, 255, 255, math.floor(150 * (1 - up) * math.min(1, up * 4)))
		stamp(g, 'molotov_smoke_' .. image(t, k + seed), x + up * 22, y - 8 - up * 46,
			size * (0.8 + up * 0.8), k % 2 == 0)
	end
	g.setColor(255, 255, 255, 255)
end

return flames
