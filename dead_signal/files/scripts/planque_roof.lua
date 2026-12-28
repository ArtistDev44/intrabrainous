-- DEAD SIGNAL — SOURDINE : la toiture de la planque. La carte du jeu n'en a pas : tant que Sean
-- est dedans, on voit les pièces ; dès qu'il sort, la toiture apparaît en fondu et Steve, s'il est
-- monté, s'avance de la trappe jusqu'au bord et se poste. Rentré, tout s'efface.
-- Image peinte en mémoire (rien n'est livré). Elle est marquée « ne pas éclairer », comme les
-- toits du jeu (world_layer.emissive) : le champ de vision de Sean ne la noircit pas.
local world_layer = require('scripts/world_layer')
local pixels = require('scripts/pixels')

local roof = {}

roof.FADE = 0.45   -- s : apparition et disparition
roof.OUT = 10      -- px passé le mur avant de compter Sean dehors (pas de clignotement à la porte)
roof.SPEED = 62    -- px/s : Steve sur le toit
roof.SHORT = 28    -- px : ce qu'il refait quand Sean ressort
roof.SCALE = 2     -- px monde par pixel peint

local function inside(rects, x, y, margin)
	for _, r in ipairs(rects) do
		if x >= r.x0 - margin and x <= r.x1 + margin and y >= r.y0 - margin and y <= r.y1 + margin then return true end
	end
	return false
end

--- Steve après `t` s sur le toit, parti à `length` px du bord.
function roof.walk(plan, t, length)
	local a, b = plan.entree, plan.bord
	local dx, dy = b.x - a.x, b.y - a.y
	local d = math.sqrt(dx * dx + dy * dy)
	local left = math.max(0, length - t * roof.SPEED)
	return { x = b.x - dx / d * left, y = b.y - dy / d * left, angle = math.atan2(dy, dx),
		pose = left > 0 and 'marche' or 'toit', t = t }
end

--- Une image de scène. state : la mémoire de la campagne (run), dont state.clock avance avec la
-- partie ; present : Steve est monté et son poste dure.
-- @return nil si la toiture n'est pas à l'écran, sinon { x0, y0, x1, y1, alpha, steve }
function roof.step(state, plan, px, py, present)
	local r = state.cover or { alpha = 0, clock = state.clock or 0, out = false }
	state.cover = r
	local dt = math.max(0, math.min(0.1, (state.clock or 0) - r.clock))
	r.clock = state.clock or 0
	-- hystérésis : dehors une fois le mur passé de OUT px, dedans dès qu'on le repasse
	local out = not inside(plan.interieur, px, py, r.out and 0 or roof.OUT)
	r.out = out
	r.alpha = math.max(0, math.min(1, r.alpha + (out and dt or -dt) / roof.FADE))
	if r.alpha <= 0 then
		r.walked = nil
		return nil
	end
	local view = { x0 = plan.toiture.x0, y0 = plan.toiture.y0, x1 = plan.toiture.x1, y1 = plan.toiture.y1,
		alpha = r.alpha }
	if present then
		if not r.walked then
			local a, b = plan.entree, plan.bord
			r.length = r.seen and roof.SHORT or math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
			r.walked = 0
		else
			r.walked = r.walked + dt
		end
		view.steve = roof.walk(plan, r.walked, r.length)
		if view.steve.pose == 'toit' then r.seen = true end
	end
	return view
end

--- Gravier sombre, lés de bitume, acrotère, trappe et aérations : octets RVBA. Fonction pure.
function roof.paint(w, h)
	local cells = {}
	local function set(x, y, r, g, b)
		if x >= 0 and y >= 0 and x < w and y < h then cells[y * w + x + 1] = pixels.pack(r, g, b, 255) end
	end
	local function box(x, y, bw, bh, r, g, b)
		for j = y, y + bh - 1 do
			for i = x, x + bw - 1 do set(i, j, r, g, b) end
		end
	end
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local n = (x * 7919 + y * 104729 + x * y * 31) % 97
			local v = n < 6 and 7 or n < 20 and 3 or n > 90 and -5 or 0
			if y % 48 == 0 then v = v - 8 elseif y % 48 == 1 then v = v + 4 end -- joints des lés
			local patch = ((math.floor(x / 37) * 13 + math.floor(y / 29) * 7) % 5 - 2) * 2
			set(x, y, 40 + v + patch, 43 + v + patch, 44 + v + patch)
		end
	end
	-- acrotère : muret, son arête claire et son ombre portée
	local edge = 5
	box(0, 0, w, edge, 86, 86, 80) box(0, h - edge, w, edge, 70, 70, 66)
	box(0, 0, edge, h, 78, 78, 74) box(w - edge, 0, edge, h, 90, 90, 84)
	box(edge, edge, w - 2 * edge, 3, 22, 24, 26) box(edge, edge, 3, h - 2 * edge, 24, 26, 28)
	box(0, 0, w, 1, 118, 116, 106) box(w - 1, 0, 1, h, 118, 116, 106)
	for x = 24, w - 8, 24 do box(x, 0, 1, edge, 56, 56, 53) box(x, h - edge, 1, edge, 46, 46, 44) end
	for y = 24, h - 8, 24 do box(0, y, edge, 1, 54, 54, 51) box(w - edge, y, edge, 1, 60, 60, 56) end
	local function unit(x, y, bw, bh)
		box(x + 3, y + 3, bw, bh, 24, 26, 28)
		box(x, y, bw, bh, 76, 80, 78)
		box(x + 1, y + 1, bw - 2, bh - 2, 60, 64, 64)
		for j = y + 3, y + bh - 4, 3 do box(x + 3, j, bw - 6, 1, 36, 40, 42) end
	end
	unit(math.floor(w * 0.18), math.floor(h * 0.18), 26, 18)
	unit(math.floor(w * 0.40), math.floor(h * 0.70), 20, 20)
	unit(math.floor(w * 0.62), math.floor(h * 0.12), 14, 14)
	-- la trappe d'où Steve sort, sous son point d'entrée
	local tx, ty = math.floor(w * 0.80), math.floor(h * 0.21)
	box(tx, ty, 18, 18, 92, 72, 48) box(tx + 2, ty + 2, 14, 14, 18, 16, 14)
	box(tx + 2, ty - 6, 14, 6, 104, 82, 54)
	return pixels.join(cells, w * h)
end

local images = setmetatable({}, { __mode = 'k' }) -- [love] = { [taille] = image }

local function image(w, h)
	local per = images[love]
	if not per then per = {} images[love] = per end
	local key = w .. 'x' .. h
	if per[key] == nil then
		local ok, made = pcall(function()
			local out = love.graphics.newImage(pixels.toData(love, w, h, roof.paint(w, h)))
			out:setFilter('nearest', 'nearest')
			return out
		end)
		per[key] = ok and made or false
	end
	return per[key]
end

function roof.draw(g, view)
	local w, h = view.x1 - view.x0, view.y1 - view.y0
	local picture = image(math.floor(w / roof.SCALE), math.floor(h / roof.SCALE))
	g.setColor(255, 255, 255, 255 * view.alpha)
	if picture then
		g.draw(picture, view.x0, view.y0, 0, roof.SCALE, roof.SCALE)
	else
		g.setColor(40, 43, 44, 255 * view.alpha)
		g.rectangle('fill', view.x0, view.y0, w, h)
	end
	-- l'ombre du bâtiment sur la rue, côté est
	g.setColor(0, 0, 0, 80 * view.alpha)
	g.rectangle('fill', view.x1, view.y0 + 6, 7, h)
	if view.alpha >= 0.5 then
		world_layer.emissive(g, function(pen) pen.rectangle('fill', view.x0, view.y0, w, h) end)
	end
	g.setColor(255, 255, 255, 255)
end

return roof
