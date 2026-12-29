-- DEAD SIGNAL — l'air des colonies sur le masque (mode zombie). Près des grosses colonies
-- (scripts/fungus_field.lua), le filtre s'use plus vite, le souffle s'alourdit et des grains de
-- spores se collent au verre ; en s'éloignant ils glissent et tombent. Sans texte ni jauge.
--
--   visor_spores.update(mask, dt, px, py)  pose mask.haze (0..1, lu par Mask:foul et par
--                                          gasmask_audio) et mask.spores (les grains)
--   visor_spores.draw(g, grains, w, h, reduced)  sur le verre, par gasmask_view.drawScreen
--
-- Sans masque qui protège : rien ici (on étouffe déjà). Réglages : config.fungusAir et le
-- réglage « spores » des Options.
local config = require('scripts/config')
local field = require('scripts/fungus_field')

local spores = {}

spores.COUNT = 300
local FALL = 1.3   -- s : la chute d'un grain
local APPEAR = 0.35

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local function cfg() return config.fungusAir or {} end

function spores.enabled()
	if cfg().enabled == false then return false end
	local ok, value = pcall(function() return require('scripts/settings').get('spores') end)
	return not (ok and value == 'non')
end

local function approach(value, target, up, down)
	if target > value then return min(target, value + up) end
	return max(target, value - down)
end

local function hash(i, salt)
	local n = math.sin(i * 127.1 + salt * 311.7) * 43758.5453
	return n - floor(n)
end

-- Les places sur le verre (parts de l'écran) : des paquets vers les bords et les coins, le
-- centre reste net. Un dépôt épais, des grumeaux et de la poussière autour.
-- at : la quantité de spores à partir de laquelle le grain se colle.
local places
local function layout()
	if places then return places end
	places = {}
	local i, clusters = 0, 0
	while #places < spores.COUNT do
		i = i + 1
		local x, y = hash(i, 1), hash(i, 2)
		local u, v = x * 2 - 1, y * 2 - 1
		local edge = (u ^ 4 + v ^ 4) ^ 0.25
		if edge > 0.66 and hash(i, 3) < (edge - 0.6) * 2.2 then
			clusters = clusters + 1
			-- les paquets des bords d'abord
			local at = min(0.86, max(0.02, hash(i, 5) * 0.65 + max(0, 0.98 - edge) * 0.7))
			local function add(px, py, shape, extra, salt)
				if #places >= spores.COUNT then return end
				places[#places + 1] = { x = px, y = py, shape = shape, at = min(0.98, at + extra),
					drift = hash(salt, 6) * 2 - 1 }
			end
			if clusters % 3 ~= 0 then add(x, y, 1 + floor(hash(i, 4) * 3), 0, i) end
			for n = 1, 7 do
				local salt = i * 31 + n
				local a, r = hash(salt, 7) * 6.2832, 0.008 + 0.045 * hash(salt, 8) ^ 1.5
				add(x + math.cos(a) * r * 0.6, y + math.sin(a) * r, n <= 2 and 4 + floor(hash(salt, 9) * 3)
					or 7 + floor(hash(salt, 9) * 3), 0.02 + 0.1 * hash(salt, 10), salt)
			end
		end
	end
	return places
end

function spores.newGrains() return { level = 0, stuck = {}, falling = {}, clock = 0 } end

--- Avance les grains : `target` = spores autour (0..1).
function spores.step(grains, target, dt)
	local c = cfg()
	grains.clock = grains.clock + dt
	grains.level = approach(grains.level, target, target * dt / (c.stick or 7), dt / (c.shed or 9))
	local wanted = grains.level * (c.grains or 1)
	for i, p in ipairs(layout()) do
		if p.at < wanted then
			if not grains.stuck[i] then
				grains.stuck[i], grains.falling[i] = grains.clock, nil
			end
		elseif grains.stuck[i] then
			grains.stuck[i], grains.falling[i] = nil, grains.clock
		end
	end
	for i, since in pairs(grains.falling) do
		if grains.clock - since >= FALL then grains.falling[i] = nil end
	end
end

function spores.update(mask, dt, px, py)
	if not mask then return end
	if not spores.enabled() or not mask:protecting() then
		mask.haze, mask.spores = 0, nil
		return
	end
	local c = cfg()
	local around = field.airborne(px, py)
	mask.haze = approach(mask.haze or 0, around, dt / (c.rise or 1.5), dt / (c.fall or 2.5))
	mask.spores = mask.spores or spores.newGrains()
	-- dans le nuage d'un nid aussi, les grains se collent (son usure du filtre reste à lui)
	spores.step(mask.spores, max(around, (mask.spored or 0) > 0 and 0.7 or 0), dt)
end

-- --- dessin ------------------------------------------------------------------

-- Les dépôts sont peints : un cœur épais et granuleux, un pourtour troué. 1-3 : dépôts,
-- 4-6 : grumeaux, 7-9 : poussière. La lumière vient d'en haut à gauche.
local SIZES = { 8, 7, 6, 3.2, 2.8, 2.4, 1.2, 1, 0.8 }
local INK = {
	light = { 196, 180, 126 }, mid = { 140, 124, 76 }, dark = { 96, 86, 52 }, under = { 38, 34, 20 },
}
local CELL = 18

--- Les pixels d'une forme : put(x, y, encre, alpha). Fonction pure.
function spores.paint(n, put)
	local r = SIZES[n]
	local c = CELL / 2
	local function inside(x, y)
		local dx, dy = x + 0.5 - c, y + 0.5 - c
		local bump = 1 + 0.35 * math.sin(math.atan2(dy, dx) * 3 + n * 2.1) + 0.25 * (hash(x + y * 31, n) - 0.5)
		return math.sqrt(dx * dx + (dy * 1.15) ^ 2) / (r * max(0.6, bump))
	end
	for y = 0, CELL - 1 do
		for x = 0, CELL - 1 do
			local d = inside(x, y)
			local grit = hash(x * 7 + y * 53, n + 20)
			if d <= 1 then
				if r < 1.5 then
					put(x, y, grit > 0.5 and 'light' or 'mid', 200)
				elseif d < 0.55 or grit > (d - 0.55) * 1.9 then -- pourtour troué
					local lit = inside(x - 1, y - 1) > 0.75
					local ink = lit and grit > 0.35 and 'light' or (grit > 0.72 and 'light' or (grit < 0.3 and 'dark' or 'mid'))
					put(x, y, ink, floor(235 - 110 * d))
				end
			elseif r >= 1.5 and inside(x - 1, y - 1) <= 0.9 then
				put(x, y, 'under', 120) -- son ombre sur le verre
			elseif r > 3 and d < 1.7 and grit > 0.93 then
				put(x, y, 'mid', 130) -- éclaboussé de poussière
			end
		end
	end
end

local atlases = setmetatable({}, { __mode = 'k' }) -- par moteur graphique ; false : indisponible

local function atlas(g)
	local made = atlases[g]
	if made ~= nil then return made end
	local ok, result = pcall(function()
		local count = #SIZES
		local data = love.image.newImageData(CELL * count, CELL)
		local quads = {}
		for n = 1, count do
			spores.paint(n, function(x, y, ink, a)
				local c = INK[ink]
				data:setPixel((n - 1) * CELL + x, y, c[1] / 255, c[2] / 255, c[3] / 255, a / 255)
			end)
			quads[n] = g.newQuad((n - 1) * CELL, 0, CELL, CELL, CELL * count, CELL)
		end
		local image = g.newImage(data)
		image:setFilter('nearest', 'nearest')
		return { image = image, quads = quads }
	end)
	atlases[g] = ok and result or false
	return atlases[g]
end

--- L'image des grains, faite d'avance (gasmask_view.preload).
function spores.prepare(g) atlas(g) end

--- Les grains collés au verre, et ceux qui tombent.
function spores.draw(g, grains, w, h, reduced)
	if not grains or (not next(grains.stuck) and not next(grains.falling)) then return end
	local art = atlas(g)
	if not art then return end
	local list, scale = layout(), max(1, floor(w / 640 + 0.5))
	local now = grains.clock
	for i, since in pairs(grains.stuck) do
		local p = list[i]
		g.setColor(255, 255, 255, 190 * min(1, (now - since) / APPEAR + 0.15))
		g.draw(art.image, art.quads[p.shape], floor(p.x * w / scale) * scale, floor(p.y * h / scale) * scale, 0, scale, scale, CELL / 2, CELL / 2)
	end
	for i, since in pairs(grains.falling) do
		local p, age = list[i], (now - since) / FALL
		local x, y = p.x * w, p.y * h
		if not reduced then -- il se détache : glisse puis tombe
			x, y = x + p.drift * 14 * scale * age, y + (40 + 25 * abs(p.drift)) * scale * age * age
		end
		g.setColor(255, 255, 255, 190 * max(0, 1 - age))
		g.draw(art.image, art.quads[p.shape], floor(x / scale) * scale, floor(y / scale) * scale, 0, scale, scale, CELL / 2, CELL / 2)
	end
	g.setColor(255, 255, 255, 255)
end

return spores
