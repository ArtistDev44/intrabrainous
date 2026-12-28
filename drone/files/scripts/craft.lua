-- DRONE : l'appareil vu de dessus, en pixels d'un point de carte, et ses arcs électriques.
-- Tout est dessiné par le code : aucune image du jeu ni fichier de texture.
local config = require('scripts/config')
local enemies = require('scripts/enemies')
local craft = {}

local MOTOR = 8 -- décalage d'un moteur par rapport au centre
local COLORS = {
	o = { 9, 10, 13 }, arm = { 108, 114, 122 }, armHi = { 176, 184, 190 }, armLo = { 62, 66, 76 },
	hull = { 132, 140, 146 }, hullHi = { 214, 220, 222 }, hullLo = { 76, 82, 94 },
	deck = { 56, 60, 68 }, deckHi = { 94, 100, 110 }, stripe = { 204, 122, 64 },
	motor = { 66, 70, 78 }, motorHi = { 188, 194, 200 }, cam = { 34, 36, 44 },
	lens = { 70, 176, 214 }, glint = { 236, 250, 255 },
}

local pixels, silhouette

--- Carlingue orientée vers le haut ; le contour sombre est calculé autour.
local function build()
	local grid = {}
	local function set(x, y, c) grid[(y + 32) * 64 + x + 32] = { x = x, y = y, c = c } end
	local function get(x, y) return grid[(y + 32) * 64 + x + 32] end
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			for i = 3, MOTOR do
				local x, y = sx * i - (sx > 0 and 1 or 0), sy * i - (sy > 0 and 1 or 0)
				set(x, y, sy < 0 and 'armHi' or 'arm')
				set(x + 1, y, 'arm')
				set(x, y + 1, 'armLo')
				set(x + 1, y + 1, 'armLo')
			end
			local mx, my = sx * MOTOR - 1, sy * MOTOR - 1
			for dy = 0, 1 do for dx = 0, 1 do set(mx + dx, my + dy, 'motor') end end
			set(mx, my, 'motorHi')
		end
	end
	-- Coque : éclairée en haut à gauche, ombrée en bas à droite.
	local rows = { [-5] = 2, [-4] = 3, [-3] = 4, [-2] = 4, [-1] = 4, [0] = 4, [1] = 4, [2] = 4, [3] = 3, [4] = 2 }
	for y, half in pairs(rows) do
		for x = -half, half - 1 do
			local c = 'hull'
			if x == -half or y == -5 then c = 'hullHi' elseif x == half - 1 or y == 4 then c = 'hullLo' end
			set(x, y, c)
		end
	end
	for y = -2, 2 do for x = -2, 1 do set(x, y, (y == -2 or x == -2) and 'deckHi' or 'deck') end end
	for x = -2, 1 do set(x, 3, 'stripe') end
	-- Caméra sous le nez.
	for x = -2, 1 do set(x, -7, 'cam') set(x, -6, 'cam') end
	set(-1, -7, 'lens') set(0, -7, 'lens') set(-1, -8, 'cam') set(0, -8, 'cam') set(-1, -7, 'glint')

	local list, edge = {}, {}
	for _, p in pairs(grid) do list[#list + 1] = p end
	for _, p in ipairs(list) do
		for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
			local x, y = p.x + o[1], p.y + o[2]
			if not get(x, y) then
				set(x, y, 'o')
				edge[#edge + 1] = get(x, y)
			end
		end
	end
	for _, p in ipairs(edge) do list[#list + 1] = p end
	-- Les pixels voisins d'une même ligne sont fondus en un seul rectangle : un appel au
	-- moteur par bande au lieu d'un par pixel.
	local function runs(same)
		local out = {}
		for y = -32, 31 do
			local run
			for x = -32, 31 do
				local p = get(x, y)
				if p and run and run.x + run.w == x and (same == nil or p.c == run.c) then
					run.w = run.w + 1
				elseif p then
					run = { x = x, y = y, w = 1, c = p.c }
					out[#out + 1] = run
				else
					run = nil
				end
			end
		end
		return out
	end
	pixels, silhouette = runs(true), runs(nil)
end

local function rgb(g, c, a) g.setColor(c[1], c[2], c[3], a or 255) end

local heading, lastX, lastY = 0, nil, nil

--- Le nez suit le déplacement, en douceur.
local function turn(d)
	if d.heading then
		-- Au lancement, il est posé dans l'axe du personnage.
		heading, lastX, lastY = d.heading, d.x, d.y
		return heading
	end
	if lastX then
		local dx, dy = d.x - lastX, d.y - lastY
		local moved = dx * dx + dy * dy
		if moved > 0.04 and moved < 400 then
			local want = math.atan2(dx, -dy)
			local gap = (want - heading + math.pi) % (2 * math.pi) - math.pi
			heading = heading + gap * 0.2
		end
	end
	lastX, lastY = d.x, d.y
	return heading
end

local function glow(g, x, y, r, c, a)
	g.setBlendMode('add', 'alphamultiply')
	rgb(g, c, a * 0.45)
	g.circle('fill', x, y, r * 2)
	rgb(g, c, a)
	g.circle('fill', x, y, r)
	g.setBlendMode('alpha', 'alphamultiply')
end

local function rotors(g, phase, spinning)
	for i, o in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
		local x, y = o[1] * MOTOR, o[2] * MOTOR
		local turnWay = (i == 1 or i == 4) and 1 or -1
		if spinning then
			g.setColor(198, 214, 222, 24)
			g.circle('fill', x, y, 5)
			g.setColor(214, 230, 238, 60)
			g.circle('line', x, y, 5)
		end
		local base = spinning and phase * turnWay + i or i * 1.9
		for ghost = 0, spinning and 2 or 0 do
			local a = base - ghost * 0.45 * turnWay
			local cx, cy = math.cos(a) * 5, math.sin(a) * 5
			if spinning then
				g.setColor(232, 240, 244, 160 - ghost * 60)
			else
				g.setColor(150, 156, 164, 255)
			end
			g.setLineWidth(1)
			g.line(x - cx, y - cy, x + cx, y + cy)
		end
		g.setLineWidth(1)
		rgb(g, COLORS.motorHi)
		g.rectangle('fill', x - 1, y - 1, 2, 2)
	end
end

--- Le drone : en vol ou stationnaire (hélices, ombre décollée), posé, ou tombé.
-- `rise` (0 à 1) : pendant le lancement et le rangement, hauteur du drone ; `phase` :
-- angle des hélices, qui accélèrent ou ralentissent. `led` : couleur du voyant du nez
-- selon la capacité choisie.
function craft.draw(g, d, t, rise, phase, led)
	if not pixels then build() end
	local airborne = d.status == 'flying' or d.status == 'hover'
	local angle = (airborne or d.heading) and turn(d) or heading
	if d.status == 'fallen' then angle = heading + 0.65 end
	local x, y = math.floor(d.x + 0.5), math.floor(d.y + 0.5)

	-- Ombre portée : loin et pâle en l'air, collée au sol sinon.
	local ox, oy, alpha = 2, 3, 130
	if airborne then
		local up = rise or 1
		ox, oy, alpha = 2 + 7 * up, 3 + 10 * up, 130 - 50 * up
	end
	g.push()
	local shaded, failure = pcall(function()
	g.translate(x + ox, y + oy)
	g.rotate(angle)
	g.setColor(0, 0, 0, alpha)
	for _, p in ipairs(silhouette) do g.rectangle('fill', p.x, p.y, p.w, 1) end
	if airborne then
		g.setColor(0, 0, 0, 34)
		for _, sx in ipairs({ -1, 1 }) do
			for _, sy in ipairs({ -1, 1 }) do g.circle('fill', sx * MOTOR, sy * MOTOR, 5) end
		end
	end
	end)
	g.pop()
	if not shaded then error(failure, 0) end

	g.push()
	local drawn
	drawn, failure = pcall(function()
	g.translate(x, airborne and y + math.floor(math.sin(t * 5) + 0.5) or y)
	-- Encore au sol (hauteur 0), il ne flotte pas.
	if rise == 0 then g.translate(0, -math.floor(math.sin(t * 5) + 0.5)) end
	g.rotate(angle)
	-- Pas de halo au lancement ni au rangement : le drone passe près du personnage.
	if airborne and not rise then glow(g, 0, 0, 8, { 90, 170, 190 }, 26) end
	for _, p in ipairs(pixels) do
		rgb(g, COLORS[p.c])
		g.rectangle('fill', p.x, p.y, p.w, 1)
	end
	rotors(g, phase or t * 31, airborne)
	if airborne then
		local blink = t % 1 < 0.6 and 255 or 90
		glow(g, -MOTOR, -MOTOR, 1, { 96, 255, 140 }, 190)
		glow(g, MOTOR, -MOTOR, 1, { 96, 255, 140 }, 190)
		glow(g, -MOTOR, MOTOR, 1, { 255, 70, 60 }, blink)
		glow(g, MOTOR, MOTOR, 1, { 255, 70, 60 }, blink)
		glow(g, 0, -7, 1, led or { 140, 220, 255 }, led and 230 or 150)
	elseif not d.off and t % 1.6 < 0.2 then
		-- Au sol : un voyant ambre pour le retrouver.
		glow(g, 0, 3, 1, { 255, 180, 60 }, 220)
	end
	end)
	g.pop()
	if not drawn then error(failure, 0) end
	g.setColor(255, 255, 255, 255)
end

-- Électricité ---------------------------------------------------------------

local function bolt(g, x1, y1, x2, y2, spread)
	local dx, dy = x2 - x1, y2 - y1
	local length = math.sqrt(dx * dx + dy * dy)
	local steps = math.max(3, math.floor(length / 14))
	local nx, ny = -dy / math.max(1, length), dx / math.max(1, length)
	local points = { x1, y1 }
	for i = 1, steps - 1 do
		local k, off = i / steps, (math.random() * 2 - 1) * spread
		points[#points + 1] = x1 + dx * k + nx * off
		points[#points + 1] = y1 + dy * k + ny * off
	end
	points[#points + 1], points[#points + 2] = x2, y2
	g.setBlendMode('add', 'alphamultiply')
	g.setLineWidth(3)
	g.setColor(60, 120, 255, 80)
	g.line(points)
	g.setLineWidth(2)
	g.setColor(120, 200, 255, 150)
	g.line(points)
	g.setBlendMode('alpha', 'alphamultiply')
	g.setLineWidth(1)
	g.setColor(240, 250, 255, 255)
	g.line(points)
end

--- Petits arcs et étincelles autour d'un point.
function craft.crackle(g, x, y, radius, arcs)
	for _ = 1, arcs do
		local a, b = math.random() * 2 * math.pi, math.random() * 2 * math.pi
		bolt(g, x + math.cos(a) * radius * 0.4, y + math.sin(a) * radius * 0.4,
			x + math.cos(b) * radius * 1.3, y + math.sin(b) * radius * 1.3, 3)
	end
	for _ = 1, arcs * 3 do
		local a, r = math.random() * 2 * math.pi, radius * (0.7 + math.random())
		g.setColor(190, 230, 255, math.random(150, 255))
		g.rectangle('fill', x + math.cos(a) * r, y + math.sin(a) * r, 1, 1)
	end
	g.setColor(255, 255, 255, 255)
end

--- Électrocution en cours : tout part de la position du drone à cette image.
function craft.zap(g, d, zap)
	glow(g, d.x, d.y, 10, { 70, 140, 255 }, 40 + math.random(0, 30))
	craft.crackle(g, d.x, d.y, 11, zap.cord > 0 and 3 or 2)
	if zap.cord <= 0 then return end
	for _, npc in ipairs(zap.cords) do
		local x, y = enemies.position(npc)
		if x and (x - d.x) ^ 2 + (y - d.y) ^ 2 <= (config.attackRange * 1.5) ^ 2 then
			bolt(g, d.x, d.y, x, y, 7)
		end
	end
	g.setColor(255, 255, 255, 255)
end

return craft
