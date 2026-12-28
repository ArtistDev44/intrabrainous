-- DEAD SIGNAL — le sang sur la visière : un infecté abattu près de vous éclabousse le verre.
--
-- Vert et dilué : des gerbes de petites gouttes à demi transparentes et une brume de points,
-- quelques filets qui coulent. Net quelques secondes, puis s'efface. Dessin en pixels.
-- La liste est tenue par scripts/gasmask.lua, le dessin appelé par scripts/gasmask_view.lua.
local config = require('scripts/config')
local pixels = require('scripts/pixels')

local visor_blood = {}

visor_blood.W, visor_blood.H = 96, 96 -- cases ; une case = 3 px d'écran en 1080p
visor_blood.MAX = 30
visor_blood.COLOR = { 112, 176, 54 } -- le sang vert des infectés, éclairci pour le verre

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

--- Projette le sang d'un mort sur le verre : une gerbe de petites éclaboussures dispersées,
-- jamais une seule tache. @param list éclaboussures en place
-- angle : direction du mort vu du joueur ; near : 0 (loin) à 1 (contre lui)
function visor_blood.add(list, angle, near, now, rng)
	rng = rng or math.random
	local count = 3 + floor(near * 3 + rng() * 2)
	for i = 1, count do
		local a = angle + (rng() - 0.5) * 2.1
		local r = 0.42 + rng() * 0.52 -- le milieu du verre reste lisible
		local drips = {}
		if rng() < 0.3 then
			drips[1] = { x = floor((rng() - 0.5) * 30), y = floor((rng() - 0.5) * 24),
				length = 6 + floor(rng() * 22 * (0.5 + near)), speed = 5 + rng() * 11, wait = rng() * 1.2 }
		end
		list[#list + 1] = { x = cos(a) * r, y = sin(a) * r, angle = a + (rng() - 0.5) * 0.5,
			born = now - rng() * 0.4, size = 0.45 + 0.25 * near + rng() * 0.3,
			seed = floor(rng() * 100000) + 1, drips = drips }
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
	local cx, cy, z = W / 2, H / 2, splat.size
	local ax, ay = cos(splat.angle), sin(splat.angle)
	-- des gouttes écrasées, petites et inégales, semées dans le sens du jet
	for n = 1, 16 do
		local along, side = (rng() - 0.4) * 56, (rng() - 0.5) * 40
		local px, py = cx + ax * along - ay * side, cy + ay * along + ax * side
		local r = (n <= 3 and 2.6 + rng() * 2.2 or 0.7 + rng() * rng() * 2.4) * z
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
			-- dilué : on voit au travers ; là où il s'amasse, il fonce
			local shade = 1.3 - 0.75 * v
			local r, gr, b = floor(tone[1] * shade), floor(tone[2] * shade), floor(tone[3] * shade)
			local a = floor(34 + 124 * v)
			-- le bord sèche en premier ; la lumière prend le haut des gouttes
			local bare = not thick[k - 1] or not thick[k + 1] or not thick[k + W]
			if bare and v > 0.45 then r, gr, b, a = floor(tone[1] * 0.55), floor(tone[2] * 0.55), floor(tone[3] * 0.55), 170 end
			if v > 0.55 and not thick[k - W] and not thick[k - 1] then r, gr, b, a = 176, 214, 128, 190 end
			parts[k + 1] = pixels.pack(min(255, r), min(255, gr), min(255, b), a)
		else
			parts[k + 1] = empty
		end
	end
	return table.concat(parts)
end

local images = setmetatable({}, { __mode = 'k' }) -- [éclaboussure] = image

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
				local run = reduced and d.length or min(d.length, max(0, now - s.born - d.wait) * d.speed)
				if run >= 1 then
					local left, top = x + d.x * cell, y + d.y * cell
					local tone = visor_blood.COLOR
					g.setColor(tone[1], tone[2], tone[3], 95 * alpha) -- un filet clair
					g.rectangle('fill', left, top, cell, floor(run) * cell)
					g.setColor(tone[1] * 0.7, tone[2] * 0.7, tone[3] * 0.7, 170 * alpha) -- la goutte au bout
					g.rectangle('fill', left, top + floor(run) * cell, cell, 2 * cell)
				end
			end
		end
	end
	g.setColor(255, 255, 255, 255)
end

return visor_blood
