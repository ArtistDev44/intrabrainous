-- DEAD SIGNAL — le sang sur la visière : un infecté abattu près de vous éclabousse le verre.
--
-- Vert, fin et translucide : on voit la scène au travers, la couleur s'amasse au bord et au bas
-- des gouttes. Les grosses coulent sur le verre — la goutte s'alourdit, démarre, accroche, repart,
-- et laisse derrière elle un filet qui serpente. Net quelques secondes, puis s'efface. En pixels.
-- Rien ne se pose là où un morceau du verre manque : la tache s'arrête net au bord, le rebord en
-- garde sur sa tranche, et la goutte qui y arrive le longe en descendant (scripts/visor_flow.lua).
-- La liste est tenue par scripts/gasmask.lua, le dessin appelé par scripts/gasmask_view.lua.
local config = require('scripts/config')
local pixels = require('scripts/pixels')
local flow = require('scripts/visor_flow')

local visor_blood = {}

visor_blood.W, visor_blood.H = 96, 96 -- cases ; une case = 3 px d'écran en 1080p
visor_blood.MAX = 30
-- Les taches : le film, son bord, son bas, son reflet.
visor_blood.POOL = {
	film = { 104, 148, 48, 72 }, rim = { 66, 104, 30, 165 }, low = { 48, 80, 22, 205 }, shine = { 214, 236, 180, 215 },
}
-- Les coulures : bord, cœur, ce qui déborde sur la tranche du verre, reflet de la goutte.
visor_blood.INK = {
	edge = { 58, 92, 26, 120 }, core = { 96, 138, 44, 105 }, hang = { 44, 72, 20, 205 }, shine = { 214, 236, 180, 220 },
}

local sin, cos, floor, min, max, pi = math.sin, math.cos, math.floor, math.min, math.max, math.pi

local function cfg()
	local c = config.gasmask or {}
	return c.blood or {}
end

local function random(seed)
	local v = (seed % 2147483646) + 1
	return function()
		v = (v * 48271) % 2147483647
		return v / 2147483647
	end
end

--- Opacité d'une éclaboussure selon son âge : franche, puis elle sèche et disparaît.
function visor_blood.alpha(age)
	local hold, fade = cfg().hold or 4, cfg().fade or 9
	if age <= hold then return 1 end
	return max(0, 1 - (age - hold) / fade)
end

--- Les grosses et petites gouttes d'une éclaboussure, en cases depuis son centre.
-- Tirées de sa graine : l'image et les coulures partent des mêmes endroits.
function visor_blood.drops(splat)
	local rng = random(splat.seed * 7 + 3)
	local ax, ay = cos(splat.angle), sin(splat.angle)
	local drops = {}
	for n = 1, 16 do
		local along, side = (rng() - 0.4) * 56, (rng() - 0.5) * 40
		drops[n] = { x = ax * along - ay * side, y = ay * along + ax * side,
			r = (n <= 3 and 2.6 + rng() * 2.2 or 0.7 + rng() * rng() * 2.4) * splat.size }
	end
	return drops
end

--- Où en est la goutte, en cases : immobile le temps de s'alourdir, puis elle file et
-- ralentit, en accrochant le verre par à-coups. Ne remonte jamais.
function visor_blood.run(drip, age)
	local p = min(1, max(0, (age - drip.wait) / drip.time))
	local eased = 1 - (1 - p) * (1 - p)
	-- les à-coups : pente toujours positive (0.045 × 18 < 1)
	eased = eased + 0.045 * (sin(eased * 18 + drip.phase) - sin(drip.phase)) * (1 - eased)
	return drip.length * max(0, min(1, eased))
end

--- L'écart d'une goutte qui serpente, à cette ligne de sa course.
function visor_blood.sway(drip, row)
	return floor(sin(row * 0.17 + drip.phase) * 0.9 + sin(row * 0.06 + drip.phase * 2) * 1.6
		- sin(drip.phase) * 0.9 - sin(drip.phase * 2) * 1.6 + 0.5)
end

--- Projette le sang d'un mort sur le verre : une gerbe de petites éclaboussures dispersées,
-- jamais une seule tache. @param list éclaboussures en place
-- angle : direction du mort vu du joueur ; near : 0 (loin) à 1 (contre lui)
function visor_blood.add(list, angle, near, now, rng)
	rng = rng or math.random
	local count = 3 + floor(near * 3 + rng() * 2)
	for i = 1, count do
		local a = angle + (rng() - 0.5) * 2.1
		local r = 0.42 + rng() * 0.52 -- le milieu du verre reste lisible
		local splat = { x = cos(a) * r, y = sin(a) * r, angle = a + (rng() - 0.5) * 0.5,
			born = now - rng() * 0.4, size = 0.45 + 0.25 * near + rng() * 0.3,
			seed = floor(rng() * 100000) + 1, drips = {} }
		-- les grosses gouttes coulent : la première toujours, les deux autres souvent
		local drops = visor_blood.drops(splat)
		for n = 1, 3 do
			if n == 1 and i % 2 == 1 or rng() < 0.3 + 0.3 * near then
				splat.drips[#splat.drips + 1] = { x = drops[n].x, y = drops[n].y,
					width = drops[n].r > 2.2 and 3 or 2,
					length = 16 + floor(rng() * 46 * (0.5 + near * 0.5)), time = 2.5 + rng() * 4,
					wait = 0.15 + rng() * 1.6, phase = rng() * 6.3 }
			end
		end
		list[#list + 1] = splat
	end
	while #list > visor_blood.MAX do table.remove(list, 1) end
end

--- Oublie les éclaboussures effacées.
function visor_blood.prune(list, now)
	for i = #list, 1, -1 do
		if visor_blood.alpha(now - list[i].born) <= 0 then table.remove(list, i) end
	end
end

--- Les taches d'une éclaboussure : les gouttes, de petites tout contre les grosses, et un semis
-- fin dans le sens du jet. En cases ; k : étirement le long de l'angle a.
local function pools(splat)
	local rng, out = random(splat.seed * 5 + 11), {}
	local cx, cy = visor_blood.W / 2, visor_blood.H / 2
	local ax, ay = cos(splat.angle), sin(splat.angle)
	for n, d in ipairs(visor_blood.drops(splat)) do
		local x, y, r = cx + d.x, cy + d.y, d.r * 1.6
		out[#out + 1] = { x = x, y = y, r = r, a = splat.angle + (rng() - 0.5) * 0.6, k = 1 + rng() * 0.5 }
		if n <= 4 then
			for _ = 1, 3 do
				local a, far = rng() * 2 * pi, r * (1.1 + rng() * 0.9)
				out[#out + 1] = { x = x + cos(a) * far, y = y + sin(a) * far, r = r * (0.3 + rng() * 0.35), a = 0, k = 1 }
			end
		end
	end
	for _ = 1, 60 do
		local along, side = (rng() - 0.45) * 92, (rng() - 0.5) * (rng() + 0.2) * 74
		out[#out + 1] = { x = cx + ax * along - ay * side, y = cy + ay * along + ax * side,
			r = 0.65 + rng() * rng() * 1.1, a = 0, k = 1 }
	end
	return out
end

--- L'épaisseur par case : des gouttes bombées, qui se fondent quand elles se touchent.
local function thickness(splat)
	local W, H, thick = visor_blood.W, visor_blood.H, {}
	for _, b in ipairs(pools(splat)) do
		local reach, c, s = math.ceil(b.r * 1.9), cos(b.a), sin(b.a)
		local size = b.r * b.r * 3.2
		for dy = -reach, reach do
			for dx = -reach, reach do
				local x, y = floor(b.x + dx), floor(b.y + dy)
				if x >= 0 and y >= 0 and x < W and y < H then
					local ox, oy = x - b.x, y - b.y
					local u, v = (ox * c + oy * s) / b.k, oy * c - ox * s
					local q = (u * u + v * v) / size
					if q < 1 then
						local at = y * W + x
						thick[at] = (thick[at] or 0) + (1 - q) ^ 3
					end
				end
			end
		end
	end
	return thick
end

--- @return octets RVBA de W × H, la tache au centre.
function visor_blood.bytes(splat)
	local W, H = visor_blood.W, visor_blood.H
	local thick, tones = thickness(splat), visor_blood.POOL
	local function bare(k) return (thick[k] or 0) < 0.28 end
	local function ink(tone, alpha) return pixels.pack(tone[1], tone[2], tone[3], floor(alpha or tone[4])) end
	local none, low, rim, shine = pixels.pack(0, 0, 0, 0), ink(tones.low), ink(tones.rim), ink(tones.shine)
	local parts = {}
	for k = 0, W * H - 1 do
		local out = none
		if not bare(k) then
			-- la couleur s'amasse au bas de la tache, puis sur son bord ; le reste laisse voir
			if bare(k + W) or bare(k + 2 * W) then out = low
			elseif bare(k - 1) or bare(k + 1) or bare(k - W) then out = rim
			elseif bare(k - 2) and bare(k - 2 * W) and thick[k] > 0.45 then out = shine
			else out = ink(tones.film, tones.film[4] + 26 * min(1, thick[k]) + 0.5) end
		end
		parts[k + 1] = out
	end
	return table.concat(parts)
end

local images = setmetatable({}, { __mode = 'k' }) -- [éclaboussure] = image

--- Ce que devient une éclaboussure sur CE verre : ses coulures et la tranche salie du rebord.
-- @param solid carte de visor_flow.map ; (cx, cy) : la case du centre de la tache
function visor_blood.layout(splat, solid, cx, cy)
	local rng = random(splat.seed * 13 + 5)
	local layout, seen = { runs = {}, coat = {} }, {}
	local function run(drip, x, y)
		local path, hangs = flow.path(solid, x, y, drip.length + 1, function(row) return visor_blood.sway(drip, row) end)
		-- au rebord, elle va jusqu'en bas de la pente : c'est là qu'elle s'amasse
		if #path > 1 or hangs then layout.runs[#layout.runs + 1] = { drip = drip, path = path, hangs = hangs } end
	end
	for _, d in ipairs(splat.drips) do run(d, cx + floor(d.x + 0.5), cy + floor(d.y + 0.5)) end
	for n, d in ipairs(visor_blood.drops(splat)) do
		local x, y = cx + floor(d.x + 0.5), cy + floor(d.y + 0.5)
		local reach = floor(flow.SMEAR + d.r + 0.5)
		local near = false
		for k = 0, 7 do
			local a = k * pi / 4
			near = near or not solid(x + floor(cos(a) * reach + 0.5), y + floor(sin(a) * reach + 0.5))
		end
		if near then
			local cells = flow.smear(solid, x, y, reach, rng)
			for _, c in ipairs(cells) do
				local key = c.y * 4096 + c.x
				if not seen[key] then
					seen[key] = true
					layout.coat[#layout.coat + 1] = c
				end
			end
			-- ce que le rebord a pris coule à son tour
			if cells[1] and #layout.runs < 6 then
				run({ width = 2, length = 45 + floor(rng() * 55), time = 3 + rng() * 4, wait = 0.3 + rng() * 1.8,
					phase = rng() * 6.3 }, cells[1].x, cells[1].y)
			end
		end
	end
	return layout
end

--- Le milieu de la case : un point carré de la taille d'une case s'y dessine.
local function push(list, x, y)
	list[#list + 1] = x + 0.5
	list[#list + 1] = y + 0.5
end

--- Les cases couvertes par la coulure jusqu'à son pas n, ajoutées au fur et à mesure.
local function spread(run, n, solid)
	local drip = run.drip
	run.edge, run.core, run.hang, run.done = run.edge or {}, run.core or {}, run.hang or {}, run.done or 0
	for i = run.done + 1, min(n, #run.path) do
		local c = run.path[i]
		push(run.core, c.x, c.y)
		if not solid(c.x, c.y + 1) then -- posée sur le rebord : elle s'y épaissit et déborde
			if solid(c.x, c.y - 1) then push(run.edge, c.x, c.y - 1) end
			push(run.hang, c.x, c.y + 1)
		else
			local wide = drip.width - ((sin(i * 0.31 + drip.phase * 3) > 0.25 and i > 3) and 1 or 0)
			for k = 1, wide - 1 do
				if solid(c.x + k, c.y) then push(run.edge, c.x + k, c.y) else break end
			end
		end
		run.done = i
	end
end

-- Un seul tracé par couleur : case par case, trente taches en feraient des milliers.
local function dots(g, list, ink, alpha)
	if #list == 0 then return end
	g.setColor(ink[1], ink[2], ink[3], ink[4] * alpha)
	g.points(list)
end

--- Une coulure au pas n : le filet, et la goutte bombée au bout, ou pendue au rebord. En cases.
local function drawRun(g, run, n, solid, still, alpha)
	spread(run, n, solid)
	local ink = visor_blood.INK
	dots(g, run.hang, ink.hang, alpha)
	dots(g, run.edge, ink.edge, alpha)
	dots(g, run.core, ink.core, alpha)
	local c = run.path[min(n, #run.path)]
	if not c or n < 2 and not run.hangs then return end
	local function box(tone, x, y, w, h)
		g.setColor(tone[1], tone[2], tone[3], min(255, tone[4] * 1.12) * alpha)
		g.rectangle('fill', x, y, w, h)
	end
	local w = run.drip.width
	if n >= #run.path and run.hangs then -- au plus bas du rebord : elle s'amasse et pend
		local full = floor(min(3, still * 0.8))
		box(ink.edge, c.x - 2, c.y - 1, 5, 1)
		box(ink.edge, c.x - 2, c.y, 5, 2)
		box(ink.edge, c.x - 1, c.y + 2, 3, full)
		box(ink.hang, c.x, c.y + 2 + full, 1, 1)
		box(ink.core, c.x - 1, c.y, 3, 1 + full)
	elseif not solid(c.x, c.y + 1) then -- elle glisse sur le rebord, aplatie
		box(ink.edge, c.x - 2, c.y - 1, 5, 2)
		box(ink.hang, c.x - 1, c.y + 1, 3, 1)
		box(ink.core, c.x - 1, c.y - 1, 3, 1)
	else
		box(ink.edge, c.x, c.y - 1, w, 1)         -- le col
		box(ink.edge, c.x - 1, c.y, w + 2, 3)     -- le ventre
		box(ink.hang, c.x, c.y + 3, w, 1)         -- le dessous, qui pend
		box(ink.core, c.x, c.y, w, 2)
	end
	box(ink.shine, c.x - (run.hangs and 1 or 0), c.y, 1, 1)
end

local whole = flow.map(nil)
local laid = setmetatable({}, { __mode = 'k' }) -- [éclaboussure] = { solid, layout }

--- Dessine la liste sur le verre. @param reduced mouvements réduits : coulures immobiles
-- @param solid carte du verre qui tient (visor_flow.map), nil : entier
-- spot(x, y, w, h) : la place de l'image à découper au bord du verre ; spot() : plus de découpe
function visor_blood.draw(g, list, w, h, now, reduced, solid, spot)
	local cell = max(1, h / flow.ROWS)
	local half, fresh = visor_blood.W / 2, 2
	solid = solid or whole
	local size = g.getPointSize and g.getPointSize() or 1
	g.setPointSize(cell)
	for _, s in ipairs(list or {}) do
		local alpha = visor_blood.alpha(now - s.born)
		if alpha > 0 then
			local image = images[s]
			if not image then
				image = love.graphics.newImage(pixels.toData(love, visor_blood.W, visor_blood.H, visor_blood.bytes(s)))
				if image.setFilter then image:setFilter('nearest', 'nearest') end
				images[s] = image
			end
			-- calé sur les cases du verre : la tache s'arrête au même endroit que les coulures
			local cx, cy = floor((s.x + 1) * w / 2 / cell), floor((s.y + 1) * flow.ROWS / 2)
			local known = laid[s]
			-- un coup change le verre de toutes les taches à la fois : deux par image, pas plus
			if not known or known.solid ~= solid and fresh > 0 then
				if known then fresh = fresh - 1 end
				known = { solid = solid, layout = visor_blood.layout(s, solid, cx, cy) }
				laid[s] = known
			end
			if spot then
				spot((cx - half) * cell / w, (cy - half) * cell / h, visor_blood.W * cell / w, visor_blood.H * cell / h)
			end
			g.setColor(255, 255, 255, 255 * alpha)
			g.draw(image, cx * cell, cy * cell, 0, cell, cell, half, half)
			if spot then spot() end
			g.push()
			g.scale(cell, cell)
			if not known.coat then
				known.coat, known.under = {}, {}
				for _, c in ipairs(known.layout.coat) do
					push(known.coat, c.x, c.y)
					if not solid(c.x, c.y + 1) then push(known.under, c.x, c.y + 1) end
				end
			end
			dots(g, known.under, visor_blood.INK.hang, alpha)
			dots(g, known.coat, visor_blood.INK.edge, alpha)
			for _, run in ipairs(known.layout.runs) do
				local d, age = run.drip, now - s.born
				local at = reduced and d.length or visor_blood.run(d, age)
				-- arrivée au plus bas, elle attend et grossit
				local still = reduced and 4 or max(0, age - d.wait - d.time * 0.6)
				if age >= d.wait or reduced then drawRun(g, run, 1 + floor(at), known.solid, still, alpha) end
			end
			g.pop()
		end
	end
	g.setPointSize(size)
	g.setColor(255, 255, 255, 255)
end

return visor_blood
