-- DEAD SIGNAL — le sang sur la visière : un infecté abattu près de vous éclabousse le verre.
--
-- Vert, épais, comme du sang : des gerbes de gouttes, et les grosses coulent sur le verre —
-- la goutte s'alourdit, démarre, accroche, repart, et laisse derrière elle un filet qui
-- serpente. Net quelques secondes, puis s'efface. Dessin en pixels.
-- La liste est tenue par scripts/gasmask.lua, le dessin appelé par scripts/gasmask_view.lua.
local config = require('scripts/config')
local pixels = require('scripts/pixels')

local visor_blood = {}

visor_blood.W, visor_blood.H = 96, 96 -- cases ; une case = 3 px d'écran en 1080p
visor_blood.MAX = 30
visor_blood.COLOR = { 96, 158, 42 } -- le sang vert des infectés, dense

local sin, cos, sqrt, floor, min, max, pi = math.sin, math.cos, math.sqrt, math.floor, math.min, math.max, math.pi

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

--- Le filet derrière la goutte : tronçons { x, y, w, h } en cases depuis son départ, et la
-- place de la goutte. Il serpente un peu et s'amincit par endroits.
function visor_blood.trail(drip, run)
	local function sway(row)
		return floor(sin(row * 0.17 + drip.phase) * 0.9 + sin(row * 0.06 + drip.phase * 2) * 1.6
			- sin(drip.phase) * 0.9 - sin(drip.phase * 2) * 1.6 + 0.5)
	end
	local parts, last = {}, nil
	for row = 0, floor(run) - 1 do
		local x = sway(row)
		local w = drip.width - ((sin(row * 0.31 + drip.phase * 3) > 0.25 and row > 3) and 1 or 0)
		if last and last.x == x and last.w == w then
			last.h = last.h + 1
		else
			last = { x = x, y = row, w = w, h = 1 }
			parts[#parts + 1] = last
		end
	end
	return parts, sway(floor(run)), floor(run)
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

--- @return octets RVBA de W × H, la tache au centre.
function visor_blood.bytes(splat)
	local W, H = visor_blood.W, visor_blood.H
	local rng = random(splat.seed)
	local thick = {} -- épaisseur de sang par case, 0..1
	local function put(x, y, v)
		x, y = floor(x + 0.5), floor(y + 0.5)
		if x < 0 or y < 0 or x >= W or y >= H then return end
		local k = y * W + x
		if (thick[k] or 0) < v then thick[k] = v end
	end
	local function drop(x, y, rx, ry, angle, v)
		local c, s, reach = cos(angle), sin(angle), math.ceil(max(rx, ry))
		for dy = -reach, reach do
			for dx = -reach, reach do
				local u, w = dx * c + dy * s, -dx * s + dy * c
				local d = (u / rx) ^ 2 + (w / ry) ^ 2
				if d <= 1 then put(x + dx, y + dy, v * (1 - 0.45 * d)) end
			end
		end
	end
	local cx, cy = W / 2, H / 2
	local ax, ay = cos(splat.angle), sin(splat.angle)
	-- des gouttes écrasées, petites et inégales, semées dans le sens du jet
	for n, d in ipairs(visor_blood.drops(splat)) do
		local px, py, r = cx + d.x, cy + d.y, d.r
		local a = splat.angle + (rng() - 0.5) * 0.7
		local k1 = rng() * 6.3
		local reach = math.ceil(r * 2)
		local c, s = cos(a), sin(a)
		for dy = -reach, reach do
			for dx = -reach, reach do
				local u, w = dx * c + dy * s, -dx * s + dy * c
				local edge = r * (1 + 0.22 * sin(3 * math.atan2(w, u) + k1))
				local d = sqrt((u / 1.35) ^ 2 + w ^ 2)
				if d <= edge then put(px + dx, py + dy, 0.62 - 0.22 * (d / edge) ^ 2 + 0.16 * rng()) end
			end
		end
		if n <= 6 then -- une queue fine, du côté d'où elle arrive
			for t = 1, floor(r * (2 + rng() * 3)) do
				if rng() < 0.75 then put(px - c * (r + t), py - s * (r + t), 0.45 - t * 0.02) end
			end
		end
	end
	for _ = 1, 190 do -- la brume
		local along, side = (rng() - 0.45) * 84, (rng() - 0.5) * (rng() - 0.5) * 120
		put(cx + ax * along - ay * side, cy + ay * along + ax * side, 0.2 + rng() * 0.4)
	end
	local empty, parts = pixels.pack(0, 0, 0, 0), {}
	local tone = visor_blood.COLOR
	for k = 0, W * H - 1 do
		local v = thick[k]
		if v then
			local x, y = k % W, floor(k / W)
			v = max(0.1, min(1, v + 0.12 * sin(x * 0.8 + sin(y * 0.5)) * sin(y * 0.7)))
			-- épais : presque opaque là où il s'amasse, et plus sombre
			local shade = 1.3 - 0.75 * v
			local r, gr, b = floor(tone[1] * shade), floor(tone[2] * shade), floor(tone[3] * shade)
			local a = floor(70 + 165 * v)
			-- le bord sèche en premier ; la lumière prend le haut des gouttes
			local bare = not thick[k - 1] or not thick[k + 1] or not thick[k + W]
			if bare and v > 0.45 then r, gr, b, a = floor(tone[1] * 0.55), floor(tone[2] * 0.55), floor(tone[3] * 0.55), 225 end
			if v > 0.55 and not thick[k - W] and not thick[k - 1] then r, gr, b, a = 186, 224, 134, 225 end
			parts[k + 1] = pixels.pack(min(255, r), min(255, gr), min(255, b), a)
		else
			parts[k + 1] = empty
		end
	end
	return table.concat(parts)
end

local images = setmetatable({}, { __mode = 'k' }) -- [éclaboussure] = image

--- Une coulure : le filet (bord sombre, cœur plus clair) et la goutte bombée au bout.
function visor_blood.drawDrip(g, drip, left, top, cell, run, alpha)
	if run < 1 then return end
	local tone = visor_blood.COLOR
	local parts, x, y = visor_blood.trail(drip, run)
	local function box(k, a, bx, by, w, h)
		g.setColor(tone[1] * k, tone[2] * k, tone[3] * k, a * alpha)
		g.rectangle('fill', left + bx * cell, top + by * cell, w * cell, h * cell)
	end
	for _, p in ipairs(parts) do
		box(0.55, 205, p.x, p.y, p.w, p.h)
		if p.w > 1 then box(1, 190, p.x, p.y, 1, p.h) end
	end
	local w = drip.width
	box(0.5, 235, x, y - 1, w, 1)         -- le col
	box(0.6, 240, x - 1, y, w + 2, 3)     -- le ventre
	box(0.45, 240, x, y + 3, w, 1)        -- le dessous, qui pend
	box(1, 235, x, y, w, 2)
	g.setColor(196, 232, 148, 230 * alpha) -- le reflet
	g.rectangle('fill', left + x * cell, top + y * cell, cell, cell)
end

--- Dessine la liste sur le verre. @param reduced mouvements réduits : coulures immobiles
function visor_blood.draw(g, list, w, h, now, reduced)
	local cell = max(1, h / 360)
	for _, s in ipairs(list or {}) do
		local alpha = visor_blood.alpha(now - s.born)
		if alpha > 0 then
			local image = images[s]
			if not image then
				image = love.graphics.newImage(pixels.toData(love, visor_blood.W, visor_blood.H, visor_blood.bytes(s)))
				if image.setFilter then image:setFilter('nearest', 'nearest') end
				images[s] = image
			end
			local x, y = floor((s.x + 1) * w / 2), floor((s.y + 1) * h / 2)
			g.setColor(255, 255, 255, 255 * alpha)
			g.draw(image, x, y, 0, cell, cell, visor_blood.W / 2, visor_blood.H / 2)
			for _, d in ipairs(s.drips) do
				visor_blood.drawDrip(g, d, x + floor(d.x + 0.5) * cell, y + floor(d.y + 0.5) * cell, cell,
					reduced and d.length or visor_blood.run(d, now - s.born), alpha)
			end
		end
	end
	g.setColor(255, 255, 255, 255)
end

return visor_blood
