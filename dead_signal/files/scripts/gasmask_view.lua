-- DEAD SIGNAL — la visière vue de l'intérieur : bords flous et sombres, verre fêlé puis crevé
-- selon l'usure du masque (l'air), sang rouge selon la seule vie perdue (les soins le font
-- reculer), masques posés au sol, silhouettes hallucinées et aberration (scripts/gasmask.lua).
--
-- Dessin, désassemblage d'Intravenous 2 :
--   priorityRenderer:add(objet, profondeur) : sous le HUD du jeu, caméra posée (monde). La
--     visière est au-dessus du noir de la vision (scripts/darkness.lua), les masques au sol
--     dessous ;
--   game.mainFrameBuffer:draw (game/game.lua:1450-1542) copie l'image du monde à l'écran et
--     finit par love.graphics.setCanvas() sans argument. Le temps de cet appel, ce retour à
--     l'écran va dans une toile à nous, recopiée avec le décalage rouge / bleu sur les bords.
--     Rien du verre ne se dessine là : le noir de la vision (+ 5,5) passerait par-dessus.
--   love.graphics est la table du jeu ; couleurs en 0-255.
local log = require('scripts/log')
local view_cull = require('scripts/view_cull')
local world_layer = require('scripts/world_layer')
local ground_art = require('scripts/ground_art')
local pixels = require('scripts/pixels')
local visor_blood = require('scripts/visor_blood')
local signs = require('scripts/visor_signs') -- morsure, infection, lunettes
local visor_spores = require('scripts/visor_spores') -- grains des champignons sur le verre

local view = {}

view.W, view.H = 480, 270  -- la visière, agrandie en gros pixels (x4 en 1080p, comme le jeu)
view.CLEAR = 0.58          -- rayon (part des demi-côtés) où aucune fissure n'entre

local model, drawers, shader, canvas, hooked, textures = nil, nil, nil, nil, nil, nil
local failed = {}

local function fail(what, err)
	if failed[what] then return end
	failed[what] = true
	log.write('[masque] ' .. what .. ' ERREUR : ' .. tostring(err))
end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function smooth(a, b, v)
	local t = clamp((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

local function tr(key, default)
	if _T then
		local ok, v = pcall(_T, key, default)
		if ok and type(v) == 'string' then return v end
	end
	return default
end

local function random(seed)
	local state = seed % 2147483646 + 1
	return function()
		state = state * 48271 % 2147483647
		return state / 2147483647
	end
end

--- Rayon « visière » : 1 sur le bord d'un rectangle aux coins très arrondis.
function view.radius(u, v) return (math.abs(u) ^ 4 + math.abs(v) ^ 4) ^ 0.25 end

-- --- Les textures, calculées une fois -------------------------------------------------

local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }

local function bake(w, h, color, alphaAt)
	local parts = {}
	for y = 0, h - 1 do
		local v = (y + 0.5) / h * 2 - 1
		for x = 0, w - 1 do
			local u = (x + 0.5) / w * 2 - 1
			local a, own = alphaAt(u, v, x, y)
			local c = own or color
			-- tramage : des paliers nets, à la manière des images du jeu
			if a < 250 then a = math.floor(a / 24 + (BAYER[(y % 4) * 4 + x % 4 + 1] + 0.5) / 16) * 24 end
			parts[#parts + 1] = pixels.pack(c[1], c[2], c[3], clamp(a, 0, 255))
		end
	end
	return table.concat(parts)
end

--- Les bords et les coins du verre, noyés dans le noir : un bord irrégulier, pas un ovale.
function view.vignetteAlpha(u, v)
	local r = view.radius(u, v)
	if r < 0.7 then return 0 end
	local n = math.sin(u * 9.1 + math.sin(v * 7.3) * 1.7) * 0.5 + math.sin(v * 11.7 - u * 4.3) * 0.3
		+ math.sin((u + v) * 23.0) * 0.2
	return 232 * smooth(0.76, 1.16, r + 0.06 * n)
end

--- Sans masque : l'air toxique en nappes au bord, plus épaisses en bas.
function view.fogAlpha(u, v, x, y)
	local n = math.sin(x * 0.11 + math.sin(y * 0.07) * 2) + math.sin(y * 0.13 + x * 0.05) + math.sin((x + y) * 0.031) * 1.5
	local low = 1 - smooth(0, 0.55, math.sqrt((u * 0.8) ^ 2 + (v - 1.05) ^ 2))
	local edge = smooth(0.7, 1.15, view.radius(u, v))
	return clamp((edge * 0.7 + low * 0.9) * (150 + 35 * n), 0, 200)
end

local function loadTextures()
	if textures or failed.textures then return textures end
	local ok, err = pcall(function()
		local made = {}
		for name, spec in pairs({ vignette = { { 3, 5, 4 }, view.vignetteAlpha },
			fog = { { 176, 190, 180 }, view.fogAlpha } }) do
			local data = pixels.toData(love, view.W, view.H, bake(view.W, view.H, spec[1], spec[2]))
			made[name] = love.graphics.newImage(data)
			if made[name].setFilter then made[name]:setFilter('nearest', 'nearest') end
		end
		textures = made
	end)
	if not ok then fail('textures', err) end
	return textures
end

-- --- L'usure du masque et la vie perdue ------------------------------------------------
-- Deux valeurs distinctes (0..1) : le verre suit le masque, le sang rouge suit la vie.

view.LEVELS = 20     -- paliers d'images du verre : un tous les 5 %
view.RED_LEVELS = 10 -- paliers du sang (en fondu), tous calculés au départ de la mission
view.HOLE_AT = 0.48  -- à la moitié du masque, il est ouvert
view.HOLE_CLEAR = 0.5 -- rayon où aucune brèche n'entre
view.GLASS_PX = 18   -- px à l'écran (en 1080p) : le plus grand décalage d'un éclat

--- Part de vie perdue.
function view.damage(m)
	if not m or not m.health then return 0 end
	return clamp(1 - m.health, 0, 1)
end

--- Usure du verre ; 1 pour un masque détruit ou absent : la visière éclatée.
function view.wear(m)
	if not m or not m.integrity then return 0 end
	return clamp(1 - m.integrity, 0, 1)
end

--- Palier d'image : 0 intact, 1 dès le premier coup.
function view.level(amount)
	if amount <= 0.01 then return 0 end
	return math.max(1, math.floor(amount * view.LEVELS + 0.5))
end

--- Ce qui reste de vivacité après le dernier coup : 1 à l'impact, 0 ensuite.
function view.freshness(m)
	local c = m.cfg and m.cfg.crack or {}
	if not m.hitAt or not m.time then return 0 end
	return clamp(1 - (m.time - m.hitAt) / (c.fade or 2.5), 0, 1)
end

-- --- Les fêlures -----------------------------------------------------------------------

-- Un seul réseau : le premier impact sur un côté, les autres naissent au bout des fêlures qui en
-- partent. Chaque point porte l'usure à laquelle il apparaît : les coups prolongent, ramifient
-- et élargissent ce qui existe, sans rien déplacer.
--        angle depuis le premier, naissance, parent, brèche à partir de…, sa taille
local NODES = {
	{ 0, 0.02, nil, view.HOLE_AT, 0.27 },
	{ 0.95, 0.14, 1 },
	{ -1.0, 0.24, 1, 0.6, 0.15 },
	{ 2.15, 0.36, 2, 0.72, 0.15 },
	{ -2.2, 0.46, 3 },
	{ math.pi, 0.58, 4, 0.82, 0.14 },
}

local networks = {}

local function build(seed)
	local segments, shards, impacts = {}, {}, {}
	local rng = random(seed * 131 + 7919)
	local function free(x, y) return view.radius(x, y) >= view.CLEAR and math.abs(x) <= 1 and math.abs(y) <= 1 end
	local function ring(angle, r)
		local c, s = math.cos(angle), math.sin(angle)
		local k = r / math.max(view.radius(c, s), 0.001)
		return clamp(c * k, -0.99, 0.99), clamp(s * k, -0.99, 0.99)
	end
	local function add(x1, y1, x2, y2, birth, force, kind)
		segments[#segments + 1] = { x1, y1, x2, y2, birth = birth, force = force, kind = kind }
	end
	local first = (seed % 2 == 0 and math.pi or 0) + (rng() - 0.5) * 0.25
	for i, n in ipairs(NODES) do
		local angle = first + n[1] * (seed % 4 < 2 and 1 or -1) + (rng() - 0.5) * 0.2
		local r = 0.93 - rng() * 0.17
		local x, y = ring(angle, r)
		local node = { x, y, angle = angle, r = r, birth = n[2], holeAt = n[4], holeSize = n[5], paths = {}, teeth = {} }
		impacts[i] = node
		-- les bords d'une brèche éventuelle : irréguliers, les mêmes à toute taille
		local corners = {}
		for k = 1, 9 do corners[k] = { (k + (rng() - 0.5) * 0.9) / 9 * 2 * math.pi, 0.7 + rng() * 0.6 } end
		for k, a in ipairs(corners) do -- chaque côté est lui-même ébréché
			local b = corners[k % 9 + 1]
			local turn = (b[1] - a[1]) % (2 * math.pi)
			node.teeth[#node.teeth + 1] = a
			for j = 1, 3 do
				local t = (j + (rng() - 0.5) * 0.7) / 4
				node.teeth[#node.teeth + 1] = { a[1] + turn * t, (a[2] + (b[2] - a[2]) * t) * (0.86 + rng() * 0.28) }
			end
		end
		local parent = n[3] and impacts[n[3]]
		if parent then -- la fêlure maîtresse, du parent jusqu'ici : elle avance avec les coups
			local px, py = parent[1], parent[2]
			local turn = (node.angle - parent.angle + math.pi) % (2 * math.pi) - math.pi
			for k = 1, 10 do
				local t = k / 10
				local nx, ny = x, y
				if k < 10 then
					local out = (rng() - 0.5) * 0.11
					nx, ny = ring(parent.angle + turn * (t + (rng() - 0.5) * 0.07), parent.r + (r - parent.r) * t + out)
				end
				local born = parent.birth + (node.birth - parent.birth) * t
				add(px, py, nx, ny, born, 0.35, 'trunk')
				if k % 3 == 1 then -- des fourches, vers le bord ou vers l'intérieur
					local fa, bx, by = math.atan2(ny - py, (nx - px) * 1.8) + (rng() < 0.5 and -1 or 1) * (0.8 + rng() * 0.6), nx, ny
					for j = 1, 4 do
						fa = fa + (rng() - 0.5) * 0.8
						local mx, my = bx + math.cos(fa) * 0.03, by + math.sin(fa) * 0.05
						if not free(mx, my) then break end
						add(bx, by, mx, my, born + 0.1 + j * 0.09, 0.5, 'branch')
						bx, by = mx, my
					end
				end
				px, py = nx, ny
			end
		end
		for ray = 1, 6 do
			local a = (ray + (rng() - 0.5) * 0.7) / 6 * 2 * math.pi
			local long = ray == 1 or ray == 4
			local cx, cy, path = x, y, {}
			for part = 1, long and 8 or 5 do
				a = a + (rng() - 0.5) * 0.45
				local step = 0.035 + rng() * 0.04
				local nx, ny = cx + math.cos(a) * step * 0.56, cy + math.sin(a) * step
				if not free(nx, ny) then break end
				local birth = node.birth + (part - 1) * 0.085 + rng() * 0.03
				add(cx, cy, nx, ny, birth, 1 - 0.07 * part, 'ray')
				cx, cy = nx, ny
				path[#path + 1] = { nx, ny }
				if rng() < 0.3 then -- une ramification, plus tard
					local ba, bx, by = a + (rng() < 0.5 and -1 or 1) * (0.7 + rng() * 0.5), cx, cy
					local born = birth + 0.16 + rng() * 0.2
					for j = 1, 3 do
						ba = ba + (rng() - 0.5) * 0.5
						local mx, my = bx + math.cos(ba) * 0.022, by + math.sin(ba) * 0.038
						if not free(mx, my) then break end
						add(bx, by, mx, my, born + (j - 1) * 0.07, 0.55, 'branch')
						bx, by = mx, my
					end
				end
			end
			node.paths[ray] = path
		end
		for k = 1, 4 do -- la toile : des cordes d'un rayon au suivant
			for ray = 1, 6 do
				local a, b = node.paths[ray][k], node.paths[ray % 6 + 1][k]
				if rng() < 0.55 and a and b then
					local born = node.birth + 0.08 * k + rng() * 0.3
					add(a[1], a[2], b[1], b[2], born, 0.5, 'chord')
					local c = node.paths[ray][k - 1]
					if c and rng() < 0.4 then shards[#shards + 1] = { c[1], c[2], a[1], a[2], b[1], b[2], birth = born } end
				end
			end
		end
	end
	return { segments = segments, shards = shards, impacts = impacts }
end

local function network(seed)
	if networks.seed ~= seed then networks = { seed = seed, net = build(seed) } end
	return networks.net
end

--- Largeur d'une fêlure (en cases) : elle s'élargit avec l'usure.
local function width(s, wear)
	local age = wear - s.birth
	if s.kind == 'branch' or s.kind == 'chord' then return age > 0.35 and 2 or 1 end
	if s.kind == 'trunk' then return age > 0.4 and 2 or 1 end
	return (age > 0.5 and 3) or (age > 0.2 and 2) or 1
end

--- Ce qui est apparu à cette usure : segments {x1, y1, x2, y2} en coordonnées -1..1, éclats
-- (triangles) et impacts. Rien n'entre dans la zone centrale.
function view.cracks(seed, wear)
	local segments, shards, impacts = {}, {}, {}
	if wear <= 0.01 then return segments, shards, impacts end
	local net = network(seed)
	for _, list in ipairs({ { net.segments, segments }, { net.shards, shards }, { net.impacts, impacts } }) do
		for _, item in ipairs(list[1]) do
			if item.birth <= math.max(wear, 0.02) then list[2][#list[2] + 1] = item end
		end
	end
	return segments, shards, impacts
end

-- --- Les brèches -----------------------------------------------------------------------

--- Polygones des morceaux de verre tombés, en coordonnées -1..1.
function view.holes(seed, wear)
	local holes = {}
	for _, node in ipairs(network(seed).impacts) do
		if node.holeAt and wear >= node.holeAt then
			local R = view.H * (node.holeSize + 0.16 * (wear - node.holeAt))
			-- masque détruit : un trou béant
			if wear >= 1 then R = R * (node.holeAt == view.HOLE_AT and 1.6 or 1.08) end
			local points = {}
			for k, t in ipairs(node.teeth) do
				points[k] = { node[1] + math.cos(t[1]) * R * t[2] * 2 / view.W * 1.15,
					node[2] + math.sin(t[1]) * R * t[2] * 2 / view.H }
			end
			holes[#holes + 1] = points
		end
	end
	return holes
end

--- Cases (W x H) tombées : [y * W + x] = true. Jamais au centre.
function view.holeMask(seed, wear, W, H)
	W, H = W or view.W, H or view.H
	local mask = {}
	for _, points in ipairs(view.holes(seed, wear)) do
		for y = 0, H - 1 do
			local v = (y + 0.5) / H * 2 - 1
			local cuts = {}
			for k, a in ipairs(points) do
				local b = points[k % #points + 1]
				if (a[2] > v) ~= (b[2] > v) then cuts[#cuts + 1] = a[1] + (v - a[2]) / (b[2] - a[2]) * (b[1] - a[1]) end
			end
			table.sort(cuts)
			for k = 1, #cuts - 1, 2 do
				local from = math.max(0, math.ceil((cuts[k] + 1) * W / 2 - 0.5))
				local to = math.min(W - 1, math.floor((cuts[k + 1] + 1) * W / 2 - 0.5))
				for x = from, to do
					if view.radius((x + 0.5) / W * 2 - 1, v) >= view.HOLE_CLEAR then mask[y * W + x] = true end
				end
			end
		end
	end
	return mask
end

-- --- Le verre brisé, comme un miroir ---------------------------------------------------

--- Autour de chaque impact, des facettes qui montrent l'image chacune décalée ; le long des
-- fêlures et des bords de brèche, les deux lèvres glissent en sens contraire. Image view.W x
-- view.H : r, v = décalage (128 : aucun), b = clarté, a = 0 là où le verre manque (l'image passe
-- telle quelle). Le centre reste intact.
-- @return octets rgba
function view.glassBytes(seed, wear)
	local W, H = view.W, view.H
	local segments, _, impacts = view.cracks(seed, wear)
	local dx, dy, light, force = {}, {}, {}, {}
	local function set(k, x, y, l)
		local m = x * x + y * y
		if m > (force[k] or 0) then force[k], dx[k], dy[k], light[k] = m, x, y, l end
	end
	for i, it in ipairs(impacts) do
		local rng = random(seed * 977 + i * 104729)
		local ox, oy = (it[1] + 1) * W / 2, (it[2] + 1) * H / 2
		local reach = H * (0.06 + 0.13 * clamp((wear - it.birth) * 1.6, 0, 1))
		-- les facettes : bornées par la direction des rayons
		local edges = {}
		for _, path in ipairs(it.paths) do
			if path[1] then edges[#edges + 1] = math.atan2((path[1][2] + 1) * H / 2 - oy, (path[1][1] + 1) * W / 2 - ox) end
		end
		table.sort(edges)
		local facets = {}
		for f = 0, 6 do
			facets[f] = {}
			for ring = 1, 2 do
				local a, m = rng() * 6.283, (0.4 + 0.6 * rng()) * (ring == 1 and 1 or 0.65)
				facets[f][ring] = { math.cos(a) * m, math.sin(a) * m, (rng() - 0.5) * (ring == 1 and 1 or 0.6) }
			end
		end
		for y = math.max(0, math.floor(oy - reach)), math.min(H - 1, math.ceil(oy + reach)) do
			for x = math.max(0, math.floor(ox - reach)), math.min(W - 1, math.ceil(ox + reach)) do
				local px, py = x + 0.5 - ox, y + 0.5 - oy
				local d = math.sqrt(px * px + py * py)
				local angle = math.atan2(py, px)
				local f = 0
				while f < #edges and angle >= edges[f + 1] do f = f + 1 end
				if f == #edges then f = 0 end
				-- le bord du disque suit la facette : des éclats, pas un rond
				local limit = reach * (0.62 + 0.38 * ((f * 37 % 11) / 10))
				if d < limit then
					local facet = facets[f][d < limit * 0.5 and 1 or 2]
					set(y * W + x, facet[1], facet[2], facet[3])
				end
			end
		end
	end
	-- une arête : l'image est coupée de part et d'autre
	local function edge(x1, y1, x2, y2, band, strength)
		local vx, vy = x2 - x1, y2 - y1
		local len2 = vx * vx + vy * vy
		if len2 <= 0.5 then return end
		local len = math.sqrt(len2)
		for y = math.max(0, math.floor(math.min(y1, y2) - band)), math.min(H - 1, math.ceil(math.max(y1, y2) + band)) do
			for x = math.max(0, math.floor(math.min(x1, x2) - band)), math.min(W - 1, math.ceil(math.max(x1, x2) + band)) do
				local px, py = x + 0.5 - x1, y + 0.5 - y1
				local t = (px * vx + py * vy) / len2
				if t >= 0 and t <= 1 then
					local off = (vx * py - vy * px) / len -- côté et distance
					if math.abs(off) < band then
						local k = (off < 0 and -1 or 1) * strength * (1 - math.abs(off) / band)
						set(y * W + x, vx / len * k, vy / len * k, k * 0.6)
					end
				end
			end
		end
	end
	local function px(x) return (x + 1) * W / 2 end
	local function py(y) return (y + 1) * H / 2 end
	for _, s in ipairs(segments) do
		if s.kind == 'trunk' or s.kind == 'ray' then
			edge(px(s[1]), py(s[2]), px(s[3]), py(s[4]), 1 + 2.6 * width(s, wear), 0.7)
		end
	end
	for _, points in ipairs(view.holes(seed, wear)) do
		for k, a in ipairs(points) do
			local b = points[k % #points + 1]
			edge(px(a[1]), py(a[2]), px(b[1]), py(b[2]), 9, 1)
		end
	end
	local gone = view.holeMask(seed, wear)
	local parts = {}
	for y = 0, H - 1 do
		local v = (y + 0.5) / H * 2 - 1
		for x = 0, W - 1 do
			local k, u = y * W + x, (x + 0.5) / W * 2 - 1
			if gone[k] then
				parts[#parts + 1] = pixels.pack(128, 128, 128, 0)
			elseif dx[k] and view.radius(u, v) >= view.CLEAR then -- rien au centre
				parts[#parts + 1] = pixels.pack(128 + math.floor(dx[k] * 127), 128 + math.floor(dy[k] * 127),
					128 + math.floor(clamp(light[k], -1, 1) * 127), 255)
			else
				parts[#parts + 1] = pixels.pack(128, 128, 128, 255)
			end
		end
	end
	return table.concat(parts)
end

--- Les dernières images calculées, par palier : revenir en arrière ne recalcule pas.
local function cached(cache, key, make)
	for _, e in ipairs(cache) do
		if e.key == key then return e.image end
	end
	local image = make()
	if image.setFilter then image:setFilter('nearest', 'nearest') end
	table.insert(cache, 1, { key = key, image = image })
	cache[7] = nil
	return image
end

local function upload(w, h, bytes)
	return love.graphics.newImage(pixels.toData(love, w, h, bytes))
end

local glassCache, crackCache, redCache, vignetteCache = {}, {}, {}, {}

local function glassFor(seed, level)
	return cached(glassCache, seed .. ':' .. level, function()
		return upload(view.W, view.H, view.glassBytes(seed, level / view.LEVELS))
	end)
end

view.BLUR_PX = 11 -- px à l'écran (en 1080p) : le flou dans les coins

--- Force du flou des bords : le verre du masque, ou ce qu'il en reste.
function view.blur(m)
	if not m or m.hidden or not m.integrity then return 0 end
	return math.max(0, (m.cfg and m.cfg.blur) or 1)
end

--- Force de la déformation du verre et palier : 0 masque intact.
function view.glass(m)
	if not m or m.hidden then return 0, 0 end
	local strength = (m.cfg and m.cfg.glass) or 1
	local level = view.level(view.wear(m))
	if strength <= 0 or level == 0 then return 0, 0 end
	-- un sursaut au coup, sans jamais disparaître
	return strength * (0.8 + 0.2 * view.freshness(m)), level
end

-- --- Le sang rouge : la vie qui s'en va ------------------------------------------------

local function hash(x, y) return (math.sin(x * 127.1 + y * 311.7) * 43758.5453) % 1 end

local function noise(x, y)
	local ix, iy = math.floor(x), math.floor(y)
	local fx, fy = x - ix, y - iy
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	local top = hash(ix, iy) + (hash(ix + 1, iy) - hash(ix, iy)) * fx
	local bottom = hash(ix, iy + 1) + (hash(ix + 1, iy + 1) - hash(ix, iy + 1)) * fx
	return top + (bottom - top) * fy
end

--- Hauteurs (part de l'écran) prises en haut et en bas sur les côtés.
function view.redReach(damage)
	if damage <= 0.01 then return 0, 0 end
	return 0.07 + 0.33 * damage, damage > 0.7 and 0.5 * (damage - 0.66) or 0
end

-- Le grain du sang ne dépend pas de la blessure : calculé une fois par case.
local grain = {}

local function grainAt(x, y)
	local k = y * view.W + x
	local c = grain[k]
	if not c then
		local seed = x > view.W / 2 and 41 or 0
		-- un bord organique : lobes et déchirures ; éclaboussures ; teinte du caillot
		c = { (noise(x / 34 + seed, y / 34) - 0.5) * 1.1 + (noise(x / 11, y / 11 + seed) - 0.5) * 0.55
			+ (noise(x / 4, y / 4) - 0.5) * 0.25, noise(x / 3 + 7, y / 3) > 0.86, noise(x / 30 + 3, y / 18 + 11) * 0.75 + noise(x / 7, y / 7 + 5) * 0.25 }
		grain[k] = c
	end
	return c
end

--- Opacité (0..255), épaisseur (0..1) et teinte du sang à la case x, y de l'image view.W x view.H.
function view.redAt(x, y, damage)
	local W, H = view.W, view.H
	local high, low = view.redReach(damage)
	if high <= 0 then return 0, 0 end
	local side = math.min(x, W - 1 - x)
	local function pool(reach, depth)
		if reach <= 0 then return 9 end
		local r = reach * H
		local a, b = side / (r * 1.9), depth / r
		local c, d = side / (r * 0.42), depth / (r * 2.2) -- la coulée du côté
		return math.sqrt(math.min(a * a + b * b, c * c + d * d))
	end
	local q = math.min(pool(high, y), pool(low, H - 1 - y))
	if q > 2 then return 0, 0 end
	local c = grainAt(x, y)
	q = q + c[1]
	local thick = smooth(1.15, 0.35, q)
	local a = smooth(1.2, 0.55, q) * (185 + 65 * damage)
	if a < 40 and q < 1.35 and c[2] then a = 150 + 60 * damage end
	-- le centre reste jouable, même mourant
	a = a * smooth(0.36, 0.66, view.radius((x + 0.5) / W * 2 - 1, (y + 0.5) / H * 2 - 1))
	return a, thick, c[3]
end

-- caillots presque noirs au plus épais, rouge sombre qui accroche un peu ailleurs
local CLOTS = { { 50, 1, 3 }, { 60, 2, 4 }, { 72, 3, 5 }, { 84, 4, 6 }, { 98, 6, 7 } }

function view.redBytes(damage)
	return bake(view.W, view.H, CLOTS[1], function(_, _, x, y)
		local a, thick, tone = view.redAt(x, y, damage)
		if a <= 0 then return 0 end
		return a, CLOTS[1 + math.floor(clamp(tone * 1.3 - 0.25 - thick * 0.25, 0, 1) * 4)]
	end)
end

local function redImage(level)
	local image = redCache[level]
	if not image then
		image = upload(view.W, view.H, view.redBytes(level / view.RED_LEVELS))
		if image.setFilter then image:setFilter('nearest', 'nearest') end
		redCache[level] = image
	end
	return image
end

--- Tous les paliers d'un coup, à la pose des couches : aucun à-coup quand on est touché.
local function prepareRed()
	local ok, err = pcall(function()
		for level = 1, view.RED_LEVELS do redImage(level) end
	end)
	if not ok then fail('red', err) end
end

local function drawRed(g, m, w, h)
	local wound = m.wound or view.damage(m)
	if wound <= 0.01 or failed.red then return end
	local ok, err = pcall(function()
		local beat = 1
		if wound > 0.7 and not m.reduced then beat = 0.86 + 0.14 * math.abs(math.sin(m.time * 3.6)) end
		local f = wound * view.RED_LEVELS
		local step = math.floor(f)
		-- deux paliers en fondu : le sang avance et recule sans à-coup
		for _, pass in ipairs({ { math.max(step, 1), step == 0 and f or 1 }, { step + 1, step == 0 and 0 or f - step } }) do
			local level, alpha = pass[1], pass[2]
			if alpha > 0.01 and level <= view.RED_LEVELS then
				local image = redImage(level)
				g.setColor(255, 255, 255, 255 * alpha * beat)
				g.draw(image, 0, 0, 0, w / view.W, h / view.H)
			end
		end
	end)
	if not ok then fail('red', err) end
end

-- --- Dessin --------------------------------------------------------------------------

-- Le masque tombé à terre, vu de dessus comme le reste du jeu : caoutchouc olive, deux verres
-- ronds éteints, la cartouche à bande jaune de côté, les sangles défaites.
-- Couleurs mates, contour sombre, une ombre au sol : un objet du décor, pas une icône.
local MASK_PIXELS = {
	'..sss.............',
	'.s...s............',
	'.s....ooooo.......',
	'..s..ohhhhho......',
	'...sohhhrrrro.....',
	'....ohrrlrrrrdo...',
	'....olllolrlllo...',
	'....olGwLollGGlo..',
	'....olGGLollLLlo..',
	'....orlllrlrlldo..',
	'.....orrrmmrrddo..',
	'...s..orrmmmddoooo',
	'..s...odddmmooahao',
	'.s.....ooooobayyyo',
	'.s...........obbao',
	'..ss..........ooo.',
}
local MASK_COLORS = {
	o = { 13, 15, 11 }, s = { 66, 56, 40 }, h = { 106, 110, 80 }, r = { 76, 82, 58 }, d = { 48, 53, 39 },
	l = { 26, 30, 25 }, L = { 34, 52, 50 }, G = { 60, 90, 84 }, w = { 138, 158, 146 },
	m = { 36, 39, 32 }, a = { 112, 108, 92 }, b = { 68, 66, 56 }, y = { 150, 122, 56 },
}
view.MASK_PIXELS = MASK_PIXELS

-- Peint une fois en image : case par case, chaque pixel était un tracé à lui seul, soit des
-- milliers par image de jeu pour tous les masques et filtres d'une carte.
local arts = setmetatable({}, { __mode = 'k' }) -- [g] = { [pixels] = image ou false }

--- (x, y) : coin haut gauche du dessin. Sans love.image (essais), case par case.
local function drawArt(g, rows, colors, x, y)
	local cache = arts[g]
	if not cache then cache = {} arts[g] = cache end
	local image = cache[rows]
	if image == nil then
		local ok, made = pcall(function()
			local data = love.image.newImageData(#rows[1], #rows)
			for row, line in ipairs(rows) do
				for col = 1, #line do
					local c = colors[line:sub(col, col)]
					-- ImageData:setPixel lit 0-1 (seul setColor est en 0-255 dans le jeu) : au-delà
					-- de 1, tout sortait blanc
					if c then data:setPixel(col - 1, row - 1, c[1] / 255, c[2] / 255, c[3] / 255, 1) end
				end
			end
			local image = g.newImage(data)
			image:setFilter('nearest', 'nearest')
			return image
		end)
		image = ok and made or false
		cache[rows] = image
	end
	if image then
		g.setColor(255, 255, 255, 255)
		g.draw(image, x, y)
		return
	end
	for row, line in ipairs(rows) do
		for col = 1, #line do
			local c = colors[line:sub(col, col)]
			if c then
				g.setColor(c[1], c[2], c[3], 255)
				g.rectangle('fill', x + col - 1, y + row - 1, 1, 1)
			end
		end
	end
end

--- Le reflet d'un verre ou de l'acier : un pixel, de loin en loin. Sans halo, et éclairé comme
-- le reste : dans le noir il ne se voit pas.
local function glint(g, x, y, pulse)
	if pulse <= 0.9 then return end
	local a = 255 * (pulse - 0.9) / 0.1
	g.setColor(196, 206, 188, a)
	g.rectangle('fill', x, y, 1, 1)
	g.setColor(196, 206, 188, a * 0.45)
	g.rectangle('fill', x + 1, y + 1, 1, 1)
end

--- Un masque tombé, au pixel du monde, dans la pose tirée de sa place.
function view.drawMask(g, x, y, pulse)
	x, y = math.floor(x), math.floor(y)
	local angle, mirror = ground_art.pose(x, y, 0.6)
	ground_art.draw(g, MASK_PIXELS, MASK_COLORS, x, y, angle, mirror)
	glint(g, x - 2, y - 1, pulse)
	g.setColor(255, 255, 255, 255)
end

local function drawFigures(g, m)
	local quads = quadLoader and quadLoader.allQuads
	local sprite = quads and (quads.ds_zombie_normal_pose_bang_3 or quads.ds_zombie_normal_unarmed_idle_1)
	for _, f in ipairs(m.figures or {}) do
		local alpha = math.sin(math.pi * clamp(f.age / f.life, 0, 1)) * (110 + 100 * m.exposure)
		local angle = math.atan2(m.py - f.y, m.px - f.x) + math.pi / 2
		local jitter = m.reduced and 0 or math.sin(m.time * 23 + f.x) * 1.5
		-- trois passes décalées : rouge, cyan, puis la forme sombre
		for _, pass in ipairs({ { -3, 190, 40, 40, 0.55 }, { 3, 40, 170, 180, 0.55 }, { 0, 34, 42, 30, 1 } }) do
			local x = f.x + pass[1] * (0.6 + m.exposure) + jitter
			g.setColor(pass[2], pass[3], pass[4], alpha * pass[5])
			if sprite then
				g.draw(sprite.texture, sprite.quad, x, f.y, angle, 1, 1, sprite.w / 2, sprite.h / 2)
			else
				g.circle('fill', x, f.y, 11, 16)
				g.circle('fill', x + math.sin(angle) * 7, f.y - math.cos(angle) * 7, 6, 12)
			end
		end
	end
end

-- Le repère vers un masque ou un filtre : un masque à gaz vu de face, debout, qui fait le tour
-- de Sean du côté visé ; deux points d'os devant lui disent le sens.
local POINTER_PIXELS = {
	'....ooooooo....',
	'..oohhhhhhhoo..',
	'.ohhhrrrrrhhho.',
	'.orooorrroooro.',
	'orowGGorowGGoro',
	'oroGGLoroGGLoro',
	'.orooommmooorro',
	'..odrommmordo..',
	'...oooaaaooo...',
	'...obyyyyybo...',
	'...obaaaaabo...',
	'....ooooooo....',
}
POINTER_PIXELS[7] = '.orooommmoooro.'
do -- un liseré clair d'un pixel tout autour : lisible dans le noir
	local function solid(x, y)
		local c = (POINTER_PIXELS[y] or ''):sub(x, x)
		return x >= 1 and c ~= '' and c ~= '.'
	end
	local rows = {}
	for y = 0, #POINTER_PIXELS + 1 do
		local row = {}
		for x = 0, #POINTER_PIXELS[1] + 1 do
			local c = solid(x, y) and POINTER_PIXELS[y]:sub(x, x)
			if not c then
				c = (solid(x - 1, y) or solid(x + 1, y) or solid(x, y - 1) or solid(x, y + 1)) and 'k' or '.'
			end
			row[#row + 1] = c
		end
		rows[#rows + 1] = table.concat(row)
	end
	POINTER_PIXELS = rows
end
local POINTER_COLORS = {
	k = { 222, 214, 190 }, o = { 11, 13, 10 }, h = { 142, 140, 124 }, r = { 100, 100, 90 },
	d = { 66, 66, 60 }, w = { 236, 248, 246 }, G = { 126, 176, 190 }, L = { 62, 100, 116 },
	m = { 38, 40, 36 }, a = { 160, 156, 138 }, b = { 100, 96, 82 }, y = { 222, 170, 52 },
}
view.POINTER_PIXELS = POINTER_PIXELS
view.POINTER_RADIUS = 52

local function drawArrow(g, m)
	local a = m.arrow
	if not a or a.distance < 60 then return end
	local angle = math.atan2(a.y - m.py, a.x - m.px)
	local c, s = math.cos(angle), math.sin(angle)
	local x = math.floor(m.px + c * view.POINTER_RADIUS + 0.5)
	local y = math.floor(m.py + s * view.POINTER_RADIUS + 0.5)
	drawArt(g, POINTER_PIXELS, POINTER_COLORS, x - 8, y - 7)
	local step = m.reduced and 0 or (math.sin(m.time * 5) + 1)
	for i, size in ipairs({ 3, 2 }) do
		local d = 9 + i * 4 + step
		local px = math.floor(x + c * d - size / 2 + 0.5)
		local py = math.floor(y + s * d - size / 2 + 0.5)
		g.setColor(11, 13, 10, 230)
		g.rectangle('fill', px - 1, py - 1, size + 2, size + 2)
		g.setColor(222, 214, 190, 255)
		g.rectangle('fill', px, py, size, size)
	end
	g.setColor(255, 255, 255, 255)
end

local function drawVisor(g, m, w, h)
	local tex = loadTextures()
	if not tex then return end
	local opacity = (m.cfg and m.cfg.visorOpacity) or 1
	local sx, sy = w / view.W, h / view.H
	-- les bords sombres du verre, même brisé ; sans masque qui protège, l'air toxique au bord
	g.setColor(255, 255, 255, 255 * opacity)
	local vignette, level = tex.vignette, view.level(view.wear(m))
	if level / view.LEVELS >= view.HOLE_AT then -- pas de bord sombre dans la brèche
		local ok, image = pcall(cached, vignetteCache, (m.seed or 1) .. ':' .. level, function()
			local gone = view.holeMask(m.seed or 1, level / view.LEVELS)
			return upload(view.W, view.H, bake(view.W, view.H, { 3, 5, 4 }, function(u, v, x, y)
				return gone[y * view.W + x] and 0 or view.vignetteAlpha(u, v)
			end))
		end)
		if ok then vignette = image else fail('vignette', image) end
	end
	g.draw(vignette, 0, 0, 0, sx, sy)
	if m.integrity > 0 then
		-- filtre encrassé : la buée gagne les bords, au rythme d'un souffle lourd
		local clog = m.clog or 0
		if clog > 0 then
			local puff = m.reduced and 1 or 0.8 + 0.2 * math.sin(m.time * 2.4)
			g.setColor(255, 255, 255, 190 * clog * puff)
			g.draw(tex.fog, 0, 0, 0, sx, sy)
		end
	else
		local pulse = m.reduced and 0.6 or 0.5 + 0.2 * math.sin(m.time * 5)
		g.setColor(150, 180, 60, 255 * pulse)
		g.draw(tex.fog, 0, 0, 0, sx, sy)
	end
end

view.CRACK_W, view.CRACK_H = 640, 360 -- grain des fêlures : 3 px d'écran en 1080p

--- Les fêlures en pixels : une arête claire d'une case, son ombre à côté.
-- @return octets RVBA de CRACK_W × CRACK_H
function view.crackBytes(seed, wear)
	local W, H = view.CRACK_W, view.CRACK_H
	local cells = {} -- [index] = { r, g, b, a }
	local light, dark, facet = { 226, 240, 236 }, { 2, 6, 8 }, { 214, 236, 232 }
	local function put(x, y, color, a)
		if x < 0 or y < 0 or x >= W or y >= H then return end
		local k = y * W + x
		local old = cells[k]
		if not old or old[2] < a then cells[k] = { color, a } end
	end
	local function line(x1, y1, x2, y2, color, a, dx, dy)
		local steps = math.max(1, math.ceil(math.max(math.abs(x2 - x1), math.abs(y2 - y1))))
		for n = 0, steps do
			put(math.floor(x1 + (x2 - x1) * n / steps) + dx, math.floor(y1 + (y2 - y1) * n / steps) + dy, color, a)
		end
	end
	local segments, shards = view.cracks(seed, wear)
	local gone = view.holeMask(seed, wear, W, H)
	local function px(x) return (x + 1) * W / 2 end
	local function py(y) return (y + 1) * H / 2 end
	for _, t in ipairs(shards) do -- les éclats accrochent la lumière
		local ax, ay, bx, by, cx, cy = px(t[1]), py(t[2]), px(t[3]), py(t[4]), px(t[5]), py(t[6])
		local area = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay)
		if math.abs(area) > 1 then
			for y = math.floor(math.min(ay, by, cy)), math.ceil(math.max(ay, by, cy)) do
				for x = math.floor(math.min(ax, bx, cx)), math.ceil(math.max(ax, bx, cx)) do
					local u = ((x - ax) * (cy - ay) - (cx - ax) * (y - ay)) / area
					local v = ((bx - ax) * (y - ay) - (x - ax) * (by - ay)) / area
					if u >= 0 and v >= 0 and u + v <= 1 then put(x, y, facet, 22) end
				end
			end
		end
	end
	for _, s in ipairs(segments) do
		local x1, y1, x2, y2 = px(s[1]), py(s[2]), px(s[3]), py(s[4])
		local thick = width(s, wear)
		-- plus discrètes vers le centre : on doit y voir
		local near = 0.45 + 0.55 * smooth(view.CLEAR, 0.8, view.radius((s[1] + s[3]) / 2, (s[2] + s[4]) / 2))
		-- une arête n'accroche pas la lumière partout pareil
		local a = math.floor((90 + 150 * s.force) * near * (0.7 + 0.3 * math.abs(math.sin((s[1] * 37 + s[2] * 53) * 2.1))))
		line(x1, y1, x2, y2, light, a, 0, 0)
		if thick > 1 then line(x1, y1, x2, y2, light, math.floor(a * 0.8), 0, 1) end
		if thick > 2 then line(x1, y1, x2, y2, facet, math.floor(a * 0.6), 1, 0) end
		line(x1, y1, x2, y2, dark, math.floor(a * 0.8), thick > 2 and 2 or 1, thick > 1 and 2 or 1)
	end
	-- dans la brèche, plus rien : ni fêlure ni éclat
	for k in pairs(gone) do cells[k] = nil end
	-- autour de la cassure, le verre est broyé ; au bord, des éclats tiennent encore ; la
	-- tranche accroche la lumière par endroits, et des fêlures partent de ses angles
	for n, points in ipairs(view.holes(seed, wear)) do
		local rng = random(seed * 389 + n * 911)
		local cx, cy = 0, 0
		for _, a in ipairs(points) do cx, cy = cx + px(a[1]) / #points, cy + py(a[2]) / #points end
		for k, a in ipairs(points) do
			local b = points[k % #points + 1]
			if view.radius((a[1] + b[1]) / 2, (a[2] + b[2]) / 2) >= view.HOLE_CLEAR then
				local x1, y1, x2, y2 = px(a[1]), py(a[2]), px(b[1]), py(b[2])
				local mx, my = (x1 + x2) / 2, (y1 + y2) / 2
				local ox, oy = mx - cx, my - cy
				local len = math.max(1, math.sqrt(ox * ox + oy * oy))
				ox, oy = ox / len, oy / len -- vers le verre qui reste
				for _ = 1, 26 do -- broyat
					local t, far = rng(), rng()
					local x = math.floor(x1 + (x2 - x1) * t + ox * far * far * 16)
					local y = math.floor(y1 + (y2 - y1) * t + oy * far * far * 16)
					local grey = rng() < 0.6 and facet or dark
					local a2 = math.floor((1 - far) * 150)
					if not gone[math.floor(y / H * view.H) * view.W + math.floor(x / W * view.W)] then
						put(x, y, grey, a2)
						if rng() < 0.3 then put(x + 1, y, grey, a2) end
					end
				end
				if rng() < 0.3 then -- un éclat encore accroché
					local tip = 10 + rng() * 22
					local tx, ty = mx - ox * tip + (rng() - 0.5) * 10, my - oy * tip + (rng() - 0.5) * 10
					for f = 0, 1, 0.04 do
						line(x1 + (tx - x1) * f, y1 + (ty - y1) * f, x2 + (tx - x2) * f, y2 + (ty - y2) * f, facet, 46, 0, 0)
					end
					line(x1, y1, tx, ty, light, 190, 0, 0)
					line(tx, ty, x2, y2, facet, 120, 0, 0)
				end
				line(x1, y1, x2, y2, dark, 225, math.floor(ox * 2 + 0.5), math.floor(oy * 2 + 0.5))
				line(x1, y1, x2, y2, dark, 225, math.floor(ox + 0.5), math.floor(oy + 0.5))
				-- l'épaisseur du verre : une ombre portée dans le trou, l'ouverture saute aux yeux
				for o = 1, 6 do
					line(x1, y1, x2, y2, dark, 190 - o * 26, -math.floor(ox * o + 0.5), -math.floor(oy * o + 0.5))
				end
				local glint = math.floor(150 + 105 * rng())
				line(x1, y1, x2, y2, light, glint, 0, 0)
				line(x1, y1, x2, y2, light, math.floor(glint * 0.6), math.floor(ox + 0.5), math.floor(oy + 0.5))
				if glint > 190 then line(x1, y1, x2, y2, light, glint - 60, -math.floor(ox + 0.5), -math.floor(oy + 0.5)) end
				if k % 4 == 1 then
					local angle, x, y = math.atan2(oy, ox) + (rng() - 0.5) * 0.8, x1, y1
					for step = 1, 5 do
						angle = angle + (rng() - 0.5) * 0.7
						local nx, ny = x + math.cos(angle) * 12, y + math.sin(angle) * 12
						if view.radius(nx / W * 2 - 1, ny / H * 2 - 1) < view.CLEAR
							or gone[math.floor(ny / H * view.H) * view.W + math.floor(nx / W * view.W)] then break end
						line(x, y, nx, ny, light, 200 - step * 28, 0, 0)
						x, y = nx, ny
					end
				end
			end
		end
	end
	local empty, parts = pixels.pack(0, 0, 0, 0), {}
	for k = 0, W * H - 1 do
		local c = cells[k]
		parts[k + 1] = c and pixels.pack(c[1][1], c[1][2], c[1][3], c[2]) or empty
	end
	return table.concat(parts)
end

--- Opacité des fêlures : éclatantes à l'impact, puis nettes : elles disent l'état du masque.
function view.crackAlpha(m)
	local c = m.cfg and m.cfg.crack or {}
	local rest, peak = c.rest or 0.8, c.peak or 1
	return rest + (peak - rest) * view.freshness(m)
end

local function drawCracks(g, m, w, h)
	local level = view.level(view.wear(m))
	if level == 0 or failed.cracks then return end
	local ok, image = pcall(cached, crackCache, (m.seed or 1) .. ':' .. level, function()
		return upload(view.CRACK_W, view.CRACK_H, view.crackBytes(m.seed or 1, level / view.LEVELS))
	end)
	if not ok then return fail('cracks', image) end
	g.setColor(255, 255, 255, 255 * view.crackAlpha(m))
	g.draw(image, 0, 0, 0, w / view.CRACK_W, h / view.CRACK_H)
end

local function outlined(g, text, x, y, color, alpha)
	g.setColor(6, 8, 8, alpha or 235)
	for _, o in ipairs({ { -2, 0 }, { 2, 0 }, { 0, -2 }, { 0, 2 } }) do g.print(text, x + o[1], y + o[2]) end
	g.setColor(color[1], color[2], color[3], alpha or 255)
	g.print(text, x, y)
end

--- Le carton d'entrée : où l'on est, et ce qu'il faut garder.
local function drawTitle(g, m, w, h)
	local age = m.time
	if age > 6 then return end
	local big, small = fonts and fonts.get and fonts.get('pixellari30'), fonts and fonts.get and fonts.get('pixellari18')
	if not (big and small) then return end
	local alpha = 255 * math.min(clamp(age / 0.8, 0, 1), clamp((6 - age) / 1.2, 0, 1))
	local title = tr('ds_mask_title', 'CONTAMINATED ZONE')
	local line = tr('ds_mask_subtitle', 'The air is toxic. Keep your filter.')
	local y = math.floor(h * 0.22) -- sous la bannière d'objectif du jeu (« Kill everyone »)
	g.setFont(big)
	outlined(g, title, math.floor((w - big:getWidth(title)) / 2), y, { 222, 204, 120 }, alpha)
	g.setColor(222, 204, 120, alpha * 0.6)
	g.rectangle('fill', (w - big:getWidth(title)) / 2, y + big:getHeight() + 4, big:getWidth(title), 2)
	g.setFont(small)
	outlined(g, line, math.floor((w - small:getWidth(line)) / 2), y + big:getHeight() + 12, { 188, 190, 180 }, alpha)
end

--- Les lunettes et le verre sont devant les yeux : lumière verte (ambre quand elles faiblissent)
-- sur ce qui est posé sur le verre.
view.TINT_GLSL = [[
	extern vec3 u_light;

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen)
		{
			vec4 c = Texel(tex, uv) * color;
			float light = dot(c.rgb, vec3(0.299, 0.587, 0.114));
			// assez pour s'accorder à la vision nocturne, pas assez pour que le sang rouge verdisse
			return vec4(mix(c.rgb, c.rgb * u_light + light * u_light * 0.25, 0.55), c.a);
		}
	#endif
]]

--- Le tube des lunettes, par-dessus le noir du jeu : grain, champ resserré et son liseré.
view.TUBE_GLSL = [[
	extern vec4 u_tube; // rayon du champ, virage à l'ambre, grain, temps

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen)
		{
			vec2 at = screen / love_ScreenSize.xy;
			vec2 q = at * 2.0 - vec2(1.0);
			float far = length(q);
			// les deux mots en bas au centre restent lisibles
			float keep = smoothstep(1.0, 1.4, pow(q.x / 0.22, 2.0) + pow((q.y - 0.95) / 0.12, 2.0));
			float tick = floor(u_tube.w * 14.0);
			vec2 cell = mod(floor(screen / 3.0) + vec2(tick * 17.0, tick * 31.0), 289.0);
			float speck = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
			float amount = abs(speck) * u_tube.z * (0.3 + 0.7 * smoothstep(0.35, 1.1, far));
			vec3 tone = mix(vec3(0.6, 1.0, 0.65), vec3(1.0, 0.82, 0.45), u_tube.y);
			vec3 rgb = speck > 0.0 ? tone * 0.8 : vec3(0.0);
			float alpha = amount;
			float outside = 0.95 * smoothstep(u_tube.x - 0.1, u_tube.x + 0.02, far) * keep;
			rgb = mix(rgb, vec3(0.0), outside);
			alpha = max(alpha, outside);
			// le liseré du tube : on voit où finit le champ, même dans le noir
			float ring = max(0.0, 1.0 - abs(far - (u_tube.x - 0.08)) / 0.035) * keep;
			vec3 glow = mix(vec3(0.16, 0.6, 0.24), vec3(0.85, 0.52, 0.08), u_tube.y);
			rgb = mix(rgb, glow, ring);
			alpha = max(alpha, ring * 0.24);
			return vec4(rgb, alpha);
		}
	#endif
]]

local overlays = {} -- shaders posés par-dessus le noir ; false : refusé par la carte

local function overlay(g, name, source)
	if overlays[name] == nil then
		local ok, made = pcall(g.newShader, source)
		overlays[name] = ok and made or false
		if not ok then fail(name, made) end
	end
	return overlays[name] or nil
end

--- La lumière des lunettes sur le verre ; nil : éteintes.
local function goggleLight()
	local field, tint = signs.tube()
	if field <= 0 then
		local ok, on = pcall(function() return require('scripts/lighting').nvgActive() end)
		if not (ok and on) then return nil end
		tint = 0
	end
	return { 0.62 + 0.38 * tint, 1 - 0.16 * tint, 0.68 - 0.24 * tint }, field
end

local function lit(g, light, draw)
	local tint = light and g.newShader and overlay(g, 'teinte', view.TINT_GLSL)
	if not tint then return draw() end
	tint:send('u_light', light)
	g.setShader(tint)
	local ok, err = pcall(draw)
	g.setShader()
	if not ok then error(err, 0) end
end

--- Tout ce qui est posé sur le verre ou devant lui, après la déformation de l'image :
-- sang vert, sang rouge, fêlures, carton d'entrée. Coordonnées de l'écran.
function view.drawScreen(g, m)
	if not m or m.hidden then return end
	local previousFont = g.getFont and g.getFont()
	g.push()
	g.origin()
	local w, h = g.getWidth(), g.getHeight()
	lit(g, goggleLight(), function()
		if m.integrity > 0 then
			visor_spores.draw(g, m.spores, w, h, m.reduced)
			visor_blood.draw(g, m.blood, w, h, m.time, m.reduced)
		end
		drawRed(g, m, w, h) -- la vie : avec ou sans masque
		signs.draw(g, m.signs, w, h) -- souffle et traces des infectés, veines
		drawCracks(g, m, w, h)
	end)
	signs.drawDiode(g, w, h) -- la diode des lunettes, avec ou sans masque
	drawTitle(g, m, w, h)
	g.pop()
	g.setColor(255, 255, 255, 255)
	if previousFont then g.setFont(previousFont) end
end

local function drawTube(g, m, w, h)
	local field, tint, _, grain = signs.tube()
	local shade = field > 0 and g.newShader and overlay(g, 'tube', view.TUBE_GLSL)
	if not shade then return end
	shade:send('u_tube', { field, tint, grain, (m.signs and m.signs.reduced) and 0 or (m.time or 0) % 600 })
	g.setShader(shade)
	g.setColor(255, 255, 255, 255)
	g.rectangle('fill', 0, 0, w, h)
	g.setShader()
end

--- La couche du dessus, caméra posée : silhouettes et repère du masque dans le monde, puis à
-- l'écran les lunettes, le verre et tout ce qui est posé dessus. base + 20 : après le noir
-- (scripts/darkness.lua, + 5,5) et la vision nocturne ; les menus et textes du jeu restent au-dessus.
function view.draw(g, m)
	if not m or m.hidden then return end
	drawFigures(g, m)
	drawArrow(g, m)
	g.push()
	g.origin()
	local w, h = g.getWidth(), g.getHeight()
	drawTube(g, m, w, h)
	lit(g, goggleLight(), function() drawVisor(g, m, w, h) end)
	g.pop()
	g.setColor(255, 255, 255, 255)
	view.drawScreen(g, m)
end

-- La cartouche de rechange : la même que celle du masque, debout (couvercle d'acier percé, vu
-- d'un peu au-dessus) ou couchée sur le flanc.
local FILTER_PIXELS = {
	'..ooooooo..',
	'.oaaaaaaao.',
	'oaahahahabo',
	'oahahahahbo',
	'obahahahbbo',
	'oobbbbbbboo',
	'ohrrrrrrrdo',
	'ohyyyyyyqqo',
	'ohrrrrrrddo',
	'.orrrrrddo.',
	'..ooooooo..',
}
local FILTER_LYING = {
	'..oooooooooo..',
	'.oaaohhhhhhho.',
	'oahhaorryyrrro',
	'oahahorryyrrdo',
	'oahhborryyrrdo',
	'obhhbordqqrddo',
	'.obboddqqdddo.',
	'..oooooooooo..',
}
local FILTER_COLORS = {
	o = { 13, 15, 11 }, a = { 126, 122, 106 }, b = { 82, 80, 68 }, h = { 104, 108, 80 },
	r = { 82, 88, 62 }, d = { 52, 57, 41 }, y = { 160, 132, 58 }, q = { 108, 88, 40 },
}
-- les trous du couvercle, plus sombres que l'acier : même lettre que le reflet du corps couché
local LID_COLORS = {}
for k, v in pairs(FILTER_COLORS) do LID_COLORS[k] = v end
LID_COLORS.h = { 34, 35, 29 }
view.FILTER_PIXELS = FILTER_PIXELS

--- Un filtre au sol, au pixel du monde.
function view.drawFilter(g, x, y, pulse)
	x, y = math.floor(x), math.floor(y)
	local angle, mirror, roll = ground_art.pose(x, y, 1.3)
	if roll < 0.55 then
		ground_art.draw(g, FILTER_LYING, FILTER_COLORS, x, y, angle, mirror)
	else
		ground_art.draw(g, FILTER_PIXELS, LID_COLORS, x, y, angle * 0.12, mirror)
	end
	glint(g, x - 2, y - 3, pulse)
	g.setColor(255, 255, 255, 255)
end

--- Les masques et les filtres au sol.
function view.drawGround(g, m)
	if not m then return end
	local pulse = m.reduced and 0.5 or 0.5 + 0.5 * math.sin(m.time * 3)
	-- à l'écran seulement : le dessin tient dans 16 px autour de son point
	local x0, y0, x1, y1 = view_cull.rect(32)
	for _, spot in ipairs(m.spots or {}) do
		if spot.x > x0 and spot.x < x1 and spot.y > y0 and spot.y < y1 then view.drawMask(g, spot.x, spot.y, pulse) end
	end
	for _, spot in ipairs(m.filters or {}) do
		if spot.x > x0 and spot.x < x1 and spot.y > y0 and spot.y < y1 then view.drawFilter(g, spot.x, spot.y, pulse) end
	end
	g.setColor(255, 255, 255, 255)
end

-- --- Aberration chromatique -----------------------------------------------------------

view.SHADER_GLSL = [[
	extern float u_shift;
	extern float u_wave;
	extern float u_time;
	extern Image u_glass;
	extern float u_glassOn;
	extern vec2 u_amp;
	extern vec2 u_blur;
	extern float u_grade;
	extern float u_lift;
	extern vec4 u_press; // le verre qui plie : point, force, largeur / hauteur
	extern vec4 u_tube;  // lunettes : allumées (> 0), virage, traîne
	extern Image u_ghost;

	#ifdef PIXEL
		vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen)
		{
			// le verre manque : l'image nue, à l'air libre
			if (u_glassOn > 0.5 && Texel(u_glass, uv).a < 0.5) return vec4(Texel(tex, uv).rgb, 1.0);
			vec2 d = uv - vec2(0.5);
			float edge = smoothstep(0.18, 0.62, length(d));
			// les deux mots en bas au centre ne bougent pas
			vec2 q = uv * 2.0 - vec2(1.0);
			float keep = smoothstep(1.0, 1.4, pow(q.x / 0.22, 2.0) + pow((q.y - 0.95) / 0.12, 2.0));
			vec2 p = uv + vec2(sin(uv.y * 17.0 + u_time * 2.7), cos(uv.x * 13.0 + u_time * 2.1)) * u_wave * edge;
			vec2 off = d * u_shift * edge * keep;
			// un choc ou une mâchoire contre le verre : il s'enfonce, l'image gonfle en ce point
			vec2 push = (uv - u_press.xy) * vec2(u_press.w, 1.0);
			float bulge = u_press.z * max(0.0, 1.0 - dot(push, push) / 0.16);
			p += (u_press.xy - uv) * bulge * bulge * 0.3;
			// le verre brisé : chaque éclat montre l'image un peu à côté
			vec3 piece = (Texel(u_glass, uv).rgb - vec3(128.0 / 255.0)) * u_glassOn * keep;
			p += piece.rg * 2.0 * u_amp;
			// dans un éclat, l'image est en gros pixels et reste nette au milieu du flou
			float shard = length(piece.rg);
			if (shard > 0.04) {
				vec2 cell = max(u_amp * 0.26, vec2(0.0005));
				p = (floor(p / cell) + vec2(0.5)) * cell;
			}
			// le bord d'un éclat accroche une frange de couleur
			off += piece.rg * u_amp * 0.06;
			vec3 c = vec3(Texel(tex, p + off).r, Texel(tex, p).g, Texel(tex, p - off).b);
			// les bords et les coins du verre, flous : deux couronnes de prises autour du point
			vec2 g = uv * 2.0 - vec2(1.0);
			float soft = smoothstep(0.7, 1.12, pow(pow(abs(g.x), 4.0) + pow(abs(g.y), 4.0), 0.25)) * keep;
			soft *= clamp(1.0 - shard * 5.0, 0.0, 1.0);
			if (soft > 0.01) {
				vec3 sum = c;
				for (int i = 0; i < 8; i++) {
					float a = float(i) * 0.785398;
					vec2 r = vec2(cos(a), sin(a)) * u_blur * soft;
					sum += Texel(tex, p + r).rgb;
					sum += Texel(tex, p + vec2(r.x * 0.924 - r.y * u_blur.x / u_blur.y * 0.383,
						r.y * 0.924 + r.x * u_blur.y / u_blur.x * 0.383) * 0.5).rgb;
				}
				c = sum / 17.0;
			}
			// air vicié : couleurs un peu éteintes, tirées vers le froid
			float lum = dot(c, vec3(0.299, 0.587, 0.114));
			c = mix(c, vec3(lum) * vec3(0.92, 1.0, 1.07), u_grade);
			// le noir relevé : les infectés restent lisibles sous le masque
			c = pow(c, vec3(1.0 / (1.0 + u_lift)));
			c *= 1.0 + bulge * (1.0 - bulge) * 0.5;
			if (u_tube.x > 0.0) {
				// lunettes : la traîne et le virage à l'ambre (le champ et le grain sont posés après le noir)
				c = mix(c, Texel(u_ghost, p).rgb, u_tube.z);
				float light = dot(c, vec3(0.299, 0.587, 0.114));
				c = mix(c, light * vec3(1.25, 0.88, 0.38), u_tube.y);
			}
			return vec4(c * (1.0 + piece.b * 0.35), 1.0);
		}
	#endif
]]

--- Force du décalage et de l'ondulation ; 0 tant que le masque tient.
function view.aberration(m)
	if not m or m.hidden or (m.cfg and m.cfg.aberration == 0) then return 0, 0 end
	local max = (m.cfg and m.cfg.aberration) or 0.012
	local shift = max * clamp((m.exposure - 0.15) / 0.85, 0, 1)
	if m.exposure > 0 and m.flash > 0 then shift = shift + max * 0.5 * m.flash / 0.35 end
	local wave = 0
	if not m.reduced then wave = 0.006 * clamp((m.exposure - 0.55) / 0.45, 0, 1) end
	return shift, wave
end

local function composite(original, self, ...)
	local shift, wave = view.aberration(model)
	local strength, level = view.glass(model)
	if failed.glass then strength = 0 end
	local soft = view.blur(model)
	local field, tint, trail = 0, 0, 0
	local pushX, pushY, push = 0.5, 0.5, 0
	if model and not model.hidden then
		field, tint, trail = signs.tube()
		pushX, pushY, push = signs.press(model.signs)
	end
	if (shift <= 0 and strength <= 0 and soft <= 0 and field <= 0 and push <= 0) or failed.aberration then
		return original(self, ...)
	end
	local g = love.graphics
	local ready, err = pcall(function()
		shader = shader or g.newShader(view.SHADER_GLSL)
		local w, h = g.getWidth(), g.getHeight()
		if not canvas or canvas.w ~= w or canvas.h ~= h then
			canvas = { w = w, h = h, object = g.newCanvas(w, h) }
		end
	end)
	if not ready then
		fail('aberration', err)
		return original(self, ...)
	end
	local glass
	if strength > 0 then
		local ok, image = pcall(glassFor, model.seed or 1, level)
		if ok then glass = image else fail('glass', image) end
	end
	-- la traîne : une image gardée de côté, renouvelée dix fois par seconde
	if trail > 0 then
		if not canvas.other then
			local ok, other = pcall(g.newCanvas, canvas.w, canvas.h)
			if ok then canvas.other, canvas.swapAt = other, model.time end
		elseif model.time - canvas.swapAt > 0.1 or model.time < canvas.swapAt then
			canvas.object, canvas.other, canvas.swapAt, canvas.ghost = canvas.other, canvas.object, model.time, true
		end
	else
		canvas.ghost = false
	end
	local set = g.setCanvas
	local function redirect(target, ...)
		if target == nil then return set(canvas.object) end
		return set(target, ...)
	end
	g.setCanvas = redirect
	local ok, why = pcall(original, self, ...)
	g.setCanvas = set
	set()
	if not ok then error(why, 0) end
	local drawn, problem = pcall(function()
		g.push()
		g.origin()
		g.setColor(255, 255, 255, 255)
		g.setBlendMode('replace', 'premultiplied')
		shader:send('u_shift', shift)
		shader:send('u_wave', wave)
		shader:send('u_time', model.time)
		shader:send('u_glassOn', glass and 1 or 0)
		local blur = view.BLUR_PX * soft * canvas.h / 1080
		shader:send('u_blur', { math.max(blur, 0.001) / canvas.w, math.max(blur, 0.001) / canvas.h })
		shader:send('u_grade', soft > 0 and ((model.cfg and model.cfg.grade) or 0.18) or 0)
		shader:send('u_lift', soft > 0 and ((model.cfg and model.cfg.lift) or 0.16) or 0)
		if glass then
			local px = view.GLASS_PX * strength * canvas.h / 1080
			shader:send('u_glass', glass)
			shader:send('u_amp', { px / canvas.w, px / canvas.h })
		end
		shader:send('u_press', { pushX, pushY, push, canvas.w / canvas.h })
		shader:send('u_tube', { field, tint, canvas.ghost and trail or 0, 0 })
		shader:send('u_ghost', canvas.ghost and canvas.other or canvas.object)
		g.setShader(shader)
		g.draw(canvas.object, 0, 0)
		g.setShader()
		g.setBlendMode('alpha', 'alphamultiply')
		g.pop()
	end)
	if not drawn then
		fail('aberration', problem)
		pcall(function() g.setShader() g.setBlendMode('replace', 'premultiplied') g.draw(canvas.object, 0, 0)
			g.setBlendMode('alpha', 'alphamultiply') end)
	end
end

local function unhook()
	local h = hooked
	hooked = nil
	if h and h.target.draw == h.ours then h.target.draw = h.original end
end

local function hookFrame()
	local target = game and game.mainFrameBuffer
	if not (target and target.draw and love and love.graphics and love.graphics.newShader) then return end
	if hooked and hooked.target == target then return end
	unhook()
	local h = { target = target, original = target.draw }
	h.ours = function(self, ...)
		composite(h.original, self, ...)
	end
	target.draw = h.ours
	hooked = h
end

-- --- Branchement -----------------------------------------------------------------------

local woundNow, woundAt = nil, nil

--- La blessure montrée suit la vie : vite quand elle baisse, en douceur quand on se soigne.
function view.set(m)
	model = m
	if not m or m.hidden or not m.time or not m.health then return end
	local target, dt = view.damage(m), woundAt and m.time - woundAt
	if not woundNow or not dt or dt < 0 or dt > 1 then
		woundNow = target
	else
		woundNow = woundNow + (target - woundNow) * clamp(dt * (target > woundNow and 8 or 1.6), 0, 1)
		if math.abs(target - woundNow) < 0.004 then woundNow = target end
	end
	woundAt, m.wound = m.time, woundNow
end

--- À appeler hors dessin : pose les deux couches et l'enveloppe de l'image.
function view.attach()
	hookFrame()
	if drawers or not (priorityRenderer and priorityRenderer.add and love and love.graphics) then return end
	local base = (game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY)) or 1000000
	local function layer(fn, what)
		return { draw = function()
			if failed[what] then return end
			local ok, err = pcall(fn, love.graphics, model)
			if not ok then fail(what, err) end
		end }
	end
	if love.image then
		prepareRed()
		signs.prepare()
	end
	local made = { layer(view.drawGround, 'masques au sol'), layer(view.draw, 'visière') }
	local ok, err = pcall(function()
		priorityRenderer:add(made[1], world_layer.FLOOR) -- décor : éclairé par le jeu
		priorityRenderer:add(made[2], base + 20)
	end)
	if ok then drawers = made else fail('couches', err) end
end

function view.stop()
	model = nil
	woundNow, woundAt = nil, nil
	glassCache, crackCache, redCache, vignetteCache = {}, {}, {}, {}
	unhook()
	if drawers then
		for _, d in ipairs(drawers) do pcall(priorityRenderer.remove, priorityRenderer, d) end
		drawers = nil
	end
	canvas = nil
end

return view
