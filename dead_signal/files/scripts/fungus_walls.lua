-- DEAD SIGNAL — où poussent les grandes colonies et les morts pris au mur (scripts/fungus_art.lua),
-- et comment les dessiner sans rien payer hors écran.
--
-- Décor seul : aucune collision, rien à viser, rien dans les sauvegardes, aucun effet sur les
-- vagues. Placement tiré de la carte chargée et de son identifiant (stable), le long des murs
-- pleins (ni fenêtres, ni murets, ni buissons), jamais près d'une porte, d'un objet à
-- ramasser ou d'un objectif, et seulement là où la pièce reste large devant. La part posée au
-- sol passe sous les personnages ; celle qui monte sur le mur aussi (ils sont à ~20).
local art = require('scripts/fungus_art')
local kit = require('scripts/fungus_kit')
local breath = require('scripts/fungus_breath')

local walls = {}

walls.FLOOR_PRIORITY = 2.53
walls.WALL_PRIORITY = 19.53
walls.SECTOR = 384 -- px : un lot de dessin par secteur, ignoré s'il est hors écran

local floor, ceil, sqrt, abs, max, min = math.floor, math.ceil, math.sqrt, math.abs, math.max, math.min

local function hash(x, y, salt, seed)
	local n = math.sin(x * 127.1 + y * 311.7 + salt * 74.7 + seed * 0.013) * 43758.5453123
	return n - floor(n)
end

-- --- ce qu'on évite ----------------------------------------------------------

-- Portes, butin, objectifs, mobilier qu'on utilise : aucune colonie autour.
local KEEP_CLEAR = { 'door', 'pickup', 'keycard', 'interact', 'closet', 'vending', 'extraction',
	'player_spawn', 'switch', 'breaker', 'vent', 'objective', 'weapon', 'armor', 'bandage',
	'sitable', 'security', 'dumpster', 'climb', 'ladder', 'stair' }
-- Meubles et décor : une grande image peut passer dessous, pas un mort (on ne le verrait pas).
local FURNITURE = { map_obstacle = true, map_obstacle_aim = true, map_obstacle_visblocker = true,
	map_decor = true, map_decor_fade = true, burning_barrel = true, floor_lamp = true }

--- Points à éviter d'une carte : { x, y, r, hard }, et le point d'apparition.
function walls.avoid(world)
	local out, spawn = {}, nil
	for _, object in ipairs(world and world.objects or {}) do
		local class = tostring(object.class or '')
		local hard = false
		for _, word in ipairs(KEEP_CLEAR) do
			if class:find(word, 1, true) then hard = true break end
		end
		if hard or FURNITURE[class] then
			local x, y
			if not class:find('door', 1, true) and object.getCenter then
				local ok, a, b = pcall(object.getCenter, object)
				if ok then x, y = a, b end
			end
			x, y = tonumber(x) or tonumber(object.x), tonumber(y) or tonumber(object.y)
			if x and y then
				out[#out + 1] = { x = x, y = y, hard = hard, r = hard and 24 or 8 }
				if class == 'player_spawn' then spawn = spawn or { x = x, y = y } end
			end
		end
	end
	return out, spawn
end

--- Le mur d'une case est-il un mur plein et haut ? registry : walls.registeredByID du jeu.
function walls.isTall(data)
	if not data then return false end
	local name = (tostring(data.name) .. ' ' .. tostring(data.quadName or data.quad or '')):lower()
	if name:find('window', 1, true) or name:find('bush', 1, true) or name:find('fence', 1, true)
		or name:find('chain', 1, true) or name:find('glass', 1, true) then return false end
	return (tonumber(data.virtualHeight) or 500) >= 300
end

-- --- placement ---------------------------------------------------------------

-- côté du mur (dx, dy) et angle qui met le haut de l'image contre lui
local SIDES = { { 0, -1, 0 }, { 1, 0, math.pi / 2 }, { 0, 1, math.pi }, { -1, 0, -math.pi / 2 } }
-- angles : coin (dx, dy) et rotation (murs du dessin : en haut et à gauche)
local CORNERS = { { -1, -1, 0 }, { 1, -1, math.pi / 2 }, { 1, 1, math.pi }, { -1, 1, -math.pi / 2 } }

-- demi-longueur de mur exigée (cases, marge comprise), demi-largeur et profondeur du dégagement
local NEEDS = {
	body = { span = 3, half = 2, depth = 3, cu = 40, v0 = -14, v1 = 46 },
	colony = { span = 3, half = 2, depth = 3, cu = 38, v0 = -14, v1 = 44 },
	patch = { span = 2, half = 1, depth = 2, cu = 22, v0 = -12, v1 = 24 },
}

--- Liste des colonies d'une carte. Fonction pure.
-- @param map { width, height, tile, seed, floor(x, y), wall(x, y), tall(x, y),
--              avoid = { { x, y, r, hard } }, spawn = { x, y } }
-- @param cfg config.fungus
-- @return liste de { family, design, tint, x, y, angle }, dans l'ordre de dessin
function walls.plan(map, cfg)
	cfg = cfg or {}
	local density = cfg.density or 1
	local bodies = cfg.bodies == false and 0 or (cfg.bodyDensity or 1)
	if density <= 0 then return {} end
	local tile, seed = map.tile or 16, (map.seed or 0) + 9029
	local W, H = map.width, map.height
	local tall = map.tall or map.wall
	local function inside(x, y) return x >= 1 and y >= 1 and x <= W and y <= H end
	local function solid(x, y) return inside(x, y) and map.wall(x, y) and tall(x, y) end
	local function open(x, y) return inside(x, y) and not map.wall(x, y) and map.floor(x, y) ~= nil end

	-- progression : clairsemé autour du départ, envahi au loin, avec des foyers
	local function level(x, y)
		local far = 1
		if map.spawn then
			local dx, dy = (x - 0.5) * tile - map.spawn.x, (y - 0.5) * tile - map.spawn.y
			far = min(1, sqrt(dx * dx + dy * dy) / (70 * tile))
		end
		local cx, cy = floor(x / 22), floor(y / 22)
		local fx, fy = x / 22 - cx, y / 22 - cy
		local function at(i, j) return hash(cx + i, cy + j, 7, seed) end
		local top = at(0, 0) + (at(1, 0) - at(0, 0)) * fx
		local bottom = at(0, 1) + (at(1, 1) - at(0, 1)) * fx
		local noise = top + (bottom - top) * fy
		return max(0.12, min(1, (0.5 + 0.5 * far) * (0.35 + 1.3 * noise)))
	end

	-- les points à éviter, rangés par maille
	local grid = {}
	local function key(i, j) return j * 4096 + i end
	for _, p in ipairs(map.avoid or {}) do
		local k = key(floor(p.x / 128), floor(p.y / 128))
		grid[k] = grid[k] or {}
		grid[k][#grid[k] + 1] = p
	end
	--- Rien à protéger dans le rectangle monde ? furniture : les meubles comptent aussi.
	local function clear(x0, y0, x1, y1, furniture)
		for j = floor((y0 - 32) / 128), floor((y1 + 32) / 128) do
			for i = floor((x0 - 32) / 128), floor((x1 + 32) / 128) do
				for _, p in ipairs(grid[key(i, j)] or {}) do
					if p.hard or furniture then
						if p.x > x0 - p.r and p.x < x1 + p.r and p.y > y0 - p.r and p.y < y1 + p.r then return false end
					end
				end
			end
		end
		return true
	end

	local spots = {}
	for y = 1, H do
		for x = 1, W do
			if open(x, y) then
				for i, side in ipairs(SIDES) do
					if solid(x + side[1], y + side[2]) then
						spots[#spots + 1] = { x, y, i, hash(x, y, 20 + i, seed) }
					end
				end
			end
		end
	end
	table.sort(spots, function(a, b)
		if a[4] ~= b[4] then return a[4] < b[4] end
		return a[2] * 100000 + a[1] * 8 + a[3] < b[2] * 100000 + b[1] * 8 + b[3]
	end)

	local function fits(spot, need)
		local x, y, side = spot[1], spot[2], SIDES[spot[3]]
		local dx, dy = side[1], side[2]
		local tx, ty = -dy, dx
		for i = -need.span, need.span do
			local cx, cy = x + tx * i, y + ty * i
			if not (solid(cx + dx, cy + dy) and open(cx, cy)) then return false end
		end
		for r = 1, need.depth do
			for i = -need.half, need.half do
				if not open(x + tx * i - dx * r, y + ty * i - dy * r) then return false end
			end
		end
		return true
	end
	local function place(spot)
		local side = SIDES[spot[3]]
		return (spot[1] - 0.5 + side[1] * 0.5) * tile, (spot[2] - 0.5 + side[2] * 0.5) * tile
	end
	local function unhindered(spot, need, furniture)
		local side = SIDES[spot[3]]
		local ex, ey = place(spot)
		local nx, ny = -side[1], -side[2] -- vers le sol
		local tx, ty = abs(ny), abs(nx)
		local ax, ay = ex - tx * need.cu + nx * need.v0, ey - ty * need.cu + ny * need.v0
		local bx, by = ex + tx * need.cu + nx * need.v1, ey + ty * need.cu + ny * need.v1
		return clear(min(ax, bx), min(ay, by), max(ax, bx), max(ay, by), furniture)
	end

	-- voisinage : les centres déjà pris, par maille
	local taken = {}
	local function near(x, y, radius, kind)
		local r = ceil(radius / 128)
		local ci, cj = floor(x / 128), floor(y / 128)
		for j = cj - r, cj + r do
			for i = ci - r, ci + r do
				for _, q in ipairs(taken[key(i, j)] or {}) do
					if (not kind or q.family == kind) and (q.x - x) ^ 2 + (q.y - y) ^ 2 < radius * radius then
						return true
					end
				end
			end
		end
		return false
	end
	local out = { patch = {}, colony = {}, nook = {}, body = {} }
	local count = { patch = 0, colony = 0, nook = 0, body = 0 }
	local function take(family, x, y, angle, design, tint)
		local item = { family = family, x = x, y = y, angle = angle, design = design, tint = tint }
		out[family][#out[family] + 1] = item
		count[family] = count[family] + 1
		local k = key(floor(x / 128), floor(y / 128))
		taken[k] = taken[k] or {}
		taken[k][#taken[k] + 1] = item
	end
	local function pick(spot, salt, n) return 1 + floor(hash(spot[1], spot[2], salt, seed) * n) end

	-- 1. les morts, d'abord : ils prennent les beaux pans de mur
	local first = floor(hash(1, 2, 3, seed) * #art.BODIES)
	for _, spot in ipairs(spots) do
		if count.body >= (cfg.maxBodies or 200) then break end
		local l = level(spot[1], spot[2])
		local ex, ey = place(spot)
		if hash(spot[1], spot[2], 31, seed) < (0.25 + 0.75 * l) * bodies
			and not near(ex, ey, (19 - 8 * l) * tile / max(0.5, bodies), 'body')
			and fits(spot, NEEDS.body) and unhindered(spot, NEEDS.body, true) then
			-- les dessins à la suite : deux voisins ne se ressemblent pas
			local design = (first + count.body * 5) % #art.BODIES + 1
			take('body', ex, ey, SIDES[spot[3]][3], design, art.BODIES[design][3])
		end
	end
	-- 2. les grandes colonies, puis les moyennes là où la place manque
	for _, family in ipairs({ 'colony', 'patch' }) do
		local need = NEEDS[family]
		for _, spot in ipairs(spots) do
			if count.colony + count.patch >= (cfg.maxColonies or 1400) then break end
			local l = level(spot[1], spot[2])
			local ex, ey = place(spot)
			local gap = (family == 'colony' and 9.5 - 5 * l or 7.5 - 3.5 * l) * tile / max(0.5, density)
			if hash(spot[1], spot[2], 41, seed) < (0.2 + 0.8 * l) * density
				and not near(ex, ey, gap) and not near(ex, ey, 5 * tile, 'body')
				and fits(spot, need) and unhindered(spot, need) then
				take(family, ex, ey, SIDES[spot[3]][3], pick(spot, 43, art.FAMILIES[family][3]),
					1 + floor(hash(floor(spot[1] / 12), floor(spot[2] / 12), 45, seed) * 3))
			end
		end
	end
	-- 3. les angles
	for y = 1, H do
		for x = 1, W do
			if count.nook >= (cfg.maxNooks or 350) then break end
			if open(x, y) then
				for i, corner in ipairs(CORNERS) do
					local dx, dy = corner[1], corner[2]
					if solid(x + dx, y) and solid(x, y + dy)
						and hash(x, y, 50 + i, seed) < (0.2 + 0.65 * level(x, y)) * density then
						local good = true
						for k = 0, 2 do
							good = good and solid(x + dx, y - dy * k) and solid(x - dx * k, y + dy)
							for m = 0, 2 do good = good and open(x - dx * k, y - dy * m) end
						end
						local ex, ey = (x - 0.5 + dx * 0.5) * tile, (y - 0.5 + dy * 0.5) * tile
						local ox, oy = ex - dx * 40, ey - dy * 40
						if good and not near(ex - dx * 20, ey - dy * 20, 3.5 * tile)
							and clear(min(ex, ox), min(ey, oy), max(ex, ox), max(ey, oy)) then
							take('nook', ex, ey, corner[3], 1 + floor(hash(x, y, 55, seed) * art.FAMILIES.nook[3]),
								1 + floor(hash(floor(x / 12), floor(y / 12), 45, seed) * 3))
						end
					end
				end
			end
		end
	end
	local list = {}
	for _, family in ipairs({ 'patch', 'colony', 'nook', 'body' }) do
		for _, item in ipairs(out[family]) do list[#list + 1] = item end
	end
	return list
end

-- --- dessin ------------------------------------------------------------------

local PAD, COLUMNS = 2, 12

--- Rectangles de la planche : [family][design][tint] = { x, y, w, h }, et sa taille.
-- Les corps n'ont qu'une teinte : la leur.
function walls.layout()
	local rects, x, y, row, width = {}, 0, 0, 0, 0
	for _, family in ipairs(art.ORDER) do
		local size = art.FAMILIES[family]
		rects[family] = {}
		for design = 1, size[3] do
			rects[family][design] = {}
			for tint = 1, 3 do
				if family ~= 'body' or tint == art.BODIES[design][3] then
					if x + size[1] + PAD > (size[1] + PAD) * COLUMNS then x, y, row = 0, y + row, 0 end
					rects[family][design][tint] = { x + 1, y + 1, size[1], size[2] }
					x, row = x + size[1] + PAD, max(row, size[2] + PAD)
					width = max(width, x)
				end
			end
		end
	end
	return rects, width + 1, y + row + 1
end

-- Découpe d'une image : ce qui est sur le mur et ce qui est au sol, avec le point d'ancrage.
-- { x, y, w, h (dans l'image), couche }
local function parts(family)
	local w, h = art.FAMILIES[family][1], art.FAMILIES[family][2]
	local e = art.WALL
	if family == 'nook' then
		return e, { { 0, 0, w, e, 2 }, { 0, e, e, h - e, 2 }, { e, e, w - e, h - e, 1 } }
	end
	return w / 2, { { 0, 0, w, e, 2 }, { 0, e, w, h - e, 1 } }
end
walls.parts = parts

local image

local function sheet(engine)
	if image then return image end
	local rects, w, h = walls.layout()
	local data = engine.image.newImageData(w, h)
	for family, designs in pairs(rects) do
		for design, tints in pairs(designs) do
			for tint, r in pairs(tints) do
				art.paint(family, design, tint, function(x, y, c, a)
					kit.put(data, r[1] + x, r[2] + y, c[1], c[2], c[3], a)
				end)
			end
		end
	end
	image = engine.graphics.newImage(data)
	image:setFilter('nearest', 'nearest')
	return image
end

local SPORE = { 236, 210, 150 }

--- Cuit les lots d'une liste de walls.plan. Rend les deux couches { object, priority, batch }.
-- deps : love, camera (la caméra du jeu par défaut), time.
function walls.bake(list, deps)
	deps = deps or {}
	local engine = deps.love or love
	local g, texture = engine.graphics, sheet(engine)
	local rects, tw, th = walls.layout()
	local S = walls.SECTOR
	local sectors, bodies, quads = { {}, {} }, {}, {}
	local function sectorKey(i, j) return j * 4096 + i end
	for _, d in ipairs(list) do
		local rect = rects[d.family][d.design][d.tint]
		local ox, pieces = parts(d.family)
		local k = sectorKey(floor(d.x / S), floor(d.y / S))
		for n, p in ipairs(pieces) do
			local quadKey = d.family .. d.design .. ':' .. d.tint .. ':' .. n
			quads[quadKey] = quads[quadKey] or g.newQuad(rect[1] + p[1], rect[2] + p[2], p[3], p[4], tw, th)
			local layer = sectors[p[5]]
			layer[k] = layer[k] or {}
			layer[k][#layer[k] + 1] = { quads[quadKey], d.x, d.y, d.angle, 1, 1, ox - p[1], art.WALL - p[2],
				still = d.family == 'body', owner = d }
		end
		if d.family == 'body' then
			local a = d.angle
			bodies[#bodies + 1] = { owner = d, x = d.x - math.sin(a) * 12, y = d.y + math.cos(a) * 12,
				phase = (#bodies * 0.37) % 1 }
		end
	end

	local function view()
		local cam = deps.camera or camera -- la caméra du jeu
		if not (cam and cam.getViewBox) then return nil end
		local ok, x, y, w, h = pcall(cam.getViewBox, cam)
		if ok and type(x) == 'number' and type(w) == 'number' then return x, y, w, h end
		return nil
	end
	local function clock()
		if deps.time then return deps.time() end
		return engine.timer and engine.timer.getTime() or 0
	end

	local layers = {}
	for n = 1, 2 do
		local batches = {}
		for k, entries in pairs(sectors[n]) do
			local batch = g.newSpriteBatch(texture, #entries, 'static')
			for _, e in ipairs(entries) do
				if batch.setColor then
					if e.still then batch:setColor(1, 1, 254 / 255, 1) else batch:setColor(1, 1, 1, 1) end
				end
				local id = batch:add(e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8])
				e.owner.sprites = e.owner.sprites or {} -- pour fungus_field.remove
				-- lot, rang, image, puis x, y, angle et origine (scripts/colony_fire.lua)
				e.owner.sprites[#e.owner.sprites + 1] = { batch, id, e[1], e[2], e[3], e[4], e[7], e[8] }
			end
			batches[k] = batch
		end
		local layer = { batches = batches, priority = n == 1 and walls.FLOOR_PRIORITY or walls.WALL_PRIORITY,
			drawn = 0 }
		layer.batch = { release = function()
			for _, batch in pairs(batches) do
				if batch.release then pcall(batch.release, batch) end
			end
		end }
		layer.object = { draw = function()
			local shader = g.getShader()
			if shader then g.setShader() end
			g.setColor(255, 255, 255, 255)
			local x, y, w, h = view()
			local drawn = 0
			local live = breath.use(engine, texture, deps.time and deps.time())
			if x then
				-- une image dépasse de son ancrage de 80 px au plus
				for j = floor((y - 80) / S), floor((y + h + 80) / S) do
					for i = floor((x - 80) / S), floor((x + w + 80) / S) do
						local batch = batches[sectorKey(i, j)]
						if batch then g.draw(batch, 0, 0) drawn = drawn + 1 end
					end
				end
			else
				for _, batch in pairs(batches) do g.draw(batch, 0, 0) drawn = drawn + 1 end
			end
			layer.drawn = drawn
			if live then g.setShader() end
			-- spores qui montent lentement autour des morts, à l'écran seulement
			if n == 2 and x then
				local t = clock()
				for _, b in ipairs(bodies) do
					if not b.owner.removed and b.x > x - 30 and b.x < x + w + 30 and b.y > y - 30 and b.y < y + h + 30 then
						for i = 1, 4 do
							local age = (t * 0.11 + i * 0.27 + b.phase) % 1
							g.setColor(SPORE[1], SPORE[2], SPORE[3], 170 * math.sin(age * math.pi))
							g.rectangle('fill', floor(b.x + math.sin(i * 2.4 + t * 0.5) * (8 + i * 4)),
								floor(b.y + math.cos(i * 1.7 + b.phase * 6) * 12 - age * 10), 1, 1)
						end
					end
				end
				g.setColor(255, 255, 255, 255)
			end
			if shader then g.setShader(shader) end
		end }
		layers[n] = layer
	end
	return layers
end

return walls
