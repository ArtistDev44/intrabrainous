-- DEAD SIGNAL — mode zombie : TOUT le décor est sali, rouillé, taché et abîmé.
--
-- Aucune image n'est livrée ni modifiée sur le disque : chaque image des planches de décor
-- (celles du jeu installé chez le joueur, puis celles du mod) est retraitée en mémoire et
-- posée sur la texture déjà chargée (Image:replacePixels, comme zombie_props). Sols, murs,
-- toits, meubles, véhicules, portes, objets : tout ce qui est dessiné avec ces textures
-- change d'un coup, sans rien ajouter au dessin de chaque image. Les pixels d'origine sont
-- reposés à la sortie du mode. La transparence ne change pas (collisions, ombres et
-- silhouettes restent celles du jeu), rien n'entre dans les sauvegardes.
--
-- Les marques sont tirées du nom de l'image : les mêmes d'un chargement à l'autre.
-- Laissés tels quels : personnages et infectés (leurs planches), interface, portraits,
-- illustrations, effets passagers (éclairs, pluie, fumée, sang, impacts) et taches du jeu.
local log = require('scripts/log')
local pixels = require('scripts/pixels')
local zombie_props = require('scripts/zombie_props')

local patina = {}

local floor, min, max, sqrt = math.floor, math.min, math.max, math.sqrt
local byte, char, concat = string.byte, string.char, table.concat

-- Planches retraitées. probe : une image qui désigne la texture ; les planches du jeu sont
-- relues dans ses fichiers, celles du mod dans les siens.
patina.SHEETS = {
	{ name = 'bs_floors_walls', probe = 'asphalt_1' },
	{ name = 'bs_objects', probe = 'toilet' },
	{ name = 'bs_garage_doors', probe = 'garage door_small_frame' },
	{ name = 'bs_object_animations', probe = 'bath_liquid_1' },
	{ name = 'bs_effects', probe = 'door_1_gibs_1' }, -- éclats de porte et portes de placard seulement
	{ name = 'ds_world', probe = 'ds_tank', file = 'textures/world/ds_world.png' },
	{ name = 'ds_metro', probe = 'ds_metro_car', file = 'textures/world/ds_metro.png' },
	{ name = 'ds_horror', probe = 'ds_h_counter', file = 'textures/world/ds_horror.png' },
	{ name = 'ds_planks', probe = 'ds_plank_1', file = 'textures/world/ds_planks.png' },
	{ name = 'ds_turrets', probe = 'ds_turret_bench', file = 'textures/world/ds_turrets.png' },
	{ name = 'ds_doors', probe = 'ds_door_wood_leaf', file = 'textures/world/ds_doors.png' },
}

-- ================================ familles =====================================

-- tone : retrait de couleur puis voile brun ; grime : crasse en nappes ; edge : noir dans les
-- bords ; rust : rouille ; les autres champs : marques pour 1000 pixels opaques.
local PROFILES = {
	-- objets à ramasser : à peine poussiéreux, ils doivent sauter aux yeux
	pickup = { tone = 0.05, grime = 0.09, grain = 4 },
	light = { tone = 0.12, grime = 0.22, grain = 6, edge = 0.1, stain = 0.6 },
	misc = { tone = 0.3, grime = 0.5, grain = 16, edge = 0.3, stain = 2.2, scratch = 1.6 },
	wood = { tone = 0.28, grime = 0.5, grain = 16, edge = 0.34, stain = 1.8, scratch = 3.2,
		gouge = 0.8, blood = 0.5, ooze = 0.25 },
	fabric = { tone = 0.34, grime = 0.55, grain = 18, edge = 0.34, stain = 3, tear = 1.4,
		blood = 0.9, ooze = 0.6 },
	metal = { tone = 0.3, grime = 0.42, grain = 14, edge = 0.34, rust = 0.42, scratch = 2,
		dent = 0.6, blood = 0.3 },
	porcelain = { tone = 0.3, grime = 0.55, grain = 14, edge = 0.4, stain = 3.4, scratch = 1.2,
		blood = 0.7, scale = 0.5 },
	glass = { tone = 0.3, grime = 0.4, grain = 14, edge = 0.25, crack = 1.8, stain = 1 },
	screen = { tone = 0.25, grime = 0.35, grain = 12, edge = 0.25, crack = 2.4, blood = 0.3 },
	vehicle = { tone = 0.34, grime = 0.62, grain = 18, edge = 0.4, rust = 0.26, scratch = 1.6,
		dent = 0.5, crack = 0.35, blood = 0.3, ooze = 0.16 },
	plant = { tone = 0.1, grime = 0.25, grain = 14, wilt = 0.75 },
	door = { tone = 0.3, grime = 0.5, grain = 16, edge = 0.34, stain = 2, scratch = 4, gouge = 1,
		rust = 0.16, blood = 1, ooze = 0.3 },
	-- tuiles : raccord sans couture, pas de grosse tache qui se répéterait
	floor = { tone = 0.28, grime = 0.52, grain = 18, tile = true, speck = 9 },
	road = { tone = 0.18, grime = 0.4, grain = 16, tile = true, speck = 12 },
	grass = { tone = 0.06, grime = 0.3, grain = 18, tile = true, wilt = 0.65, speck = 8 },
	wall = { tone = 0.28, grime = 0.55, grain = 18, tile = true, speck = 12, scratch = 2 },
	roof = { tone = 0.3, grime = 0.6, grain = 18, tile = true, speck = 14, moss = 0.5 },
	water = { tone = 0.1, grime = 0.3, grain = 8, tile = true, fetid = 0.55 },
	liquid = { tone = 0.1, grime = 0.2, grain = 10, fetid = 0.8 },
}
patina.PROFILES = PROFILES

local function any(name, words)
	for i = 1, #words do
		if name:find(words[i]) then return true end
	end
	return false
end

-- Objets à ramasser : armes, munitions, chargeurs, soins, clés, butin, pièces d'objectif.
local PICKUP = { '^world_', '^magazine_', '_pile$', '^%d', '^ml_', '^flare_', '^taser_',
	'^noisemaker_', '^tazermine_', '^tranquilizer_', '^throwing_knife', '^keycard', '^keys$',
	'^pickup_', '^money_', '^aid_kit', '^bandages', '^bottle_of_pills', '^player_inhaler',
	'^badge', '^armor_', '^case_files', '^disk', '^ipad', '^bomb_', '^mobile_phone', '^notepad',
	'^note_', '^backpack', '^casino_chips', '^mine_', '^motion_mine' }
-- Dans l'ordre : la première famille qui reconnaît le nom l'emporte.
local RULES = {
	{ 'vehicle', { '^car_%d', '^car_%d_var', '^car_lift', '^police_car', '^forklift', '^container_crane',
		'^pallet_jack', '^lawn_mower', '^wheelchair' } },
	{ 'door', { 'door', '^closet_' } },
	{ 'screen', { '^monitor', '^tv_?%d', '^tv$', '^display', '^laptop', '^tablet', '^sonogram',
		'^x_rays', '^projector', '^medical_pc', '^industrial_terminal' } },
	{ 'glass', { 'glass', 'window', 'mirror', 'aquarium', '^bottle', '^big_bottle', '^vase',
		'^shower', 'lab_flask' } },
	{ 'plant', { 'plant', '^tree', '^palm', '^bush', '^flowers', '^leafes' } },
	{ 'porcelain', { 'toilet', 'sink', '^bath', '^jacuzzi', '^pool_' } },
	{ 'fabric', { 'sofa', '^bed', '_bed', 'mattress', '^carpet', '^rug', 'chair', 'beanbag', 'towel',
		'^clothes', '^casino_table', '^billiard', 'punching_bag', 'stool', '^boots', '^bra$',
		'^panties', '^ds_h_bunk' } },
	{ 'metal', { 'locker', '^barrel', '_barrel', '^burning_barrel', 'fridge', 'freezer', 'stove',
		'oven', 'dumpster', 'vending', 'server', 'machin', 'boiler', 'radiator', '^washer',
		'dishwasher', '^safe', 'drainage', '^ac_', 'vent', 'roadblock', 'trash_?can', '^streetlight',
		'sign', '^storeshelf_metal', '^lab_', '^treadmill', '^exercise', 'barbell', 'dumbbell',
		'^generator', '^fan$', 'breaker', 'extinguisher', 'railing', '^container', 'toolbox',
		'^tools', '^wrench', '^jack_', '^circuit', '^elevator', '^microwave', '^toaster',
		'^kettle', '^ds_tank', '^ds_metro', '^ds_h_dumpster', '^ds_h_morgue', '^ds_h_gurney' } },
	{ 'wood', { 'table', 'cupboard', 'cabinet', 'shelf', 'shelves', 'desk', 'box', 'wood', 'pallet',
		'closet', 'piano', 'ladder', 'bench', 'stair', 'plank', '^nightstand', '^cardboard',
		'^crate', 'booth', '^ds_h_pew', '^ds_h_altar', '^ds_h_wardrobe' } },
}

local FLOOR_RULES = {
	{ 'water', { '^water', '^pool' } },
	{ 'grass', { '^grass' } },
	{ 'wall', { '^wall', '^eg_wall', '^brick', '^stone', '^marble_outer', '^railing' } },
	{ 'roof', { '^roof' } },
	{ 'road', { '^road', '^asphalt', '^sidewalk', '^concrete', '^dirt' } },
}

--- Famille d'une image d'une planche, ou nil : laissée telle quelle.
function patina.family(sheet, name)
	local low = tostring(name):lower()
	if low:find('^dev_') or low:find('missing_object') or low:find('object_scheme')
		or low == 'generic_quad' then return nil end
	if sheet == 'bs_floors_walls' then
		for _, rule in ipairs(FLOOR_RULES) do
			if any(low, rule[2]) then return rule[1] end
		end
		return 'floor'
	end
	if sheet == 'bs_object_animations' then return 'liquid' end
	if sheet == 'bs_effects' then
		return (low:find('^door_%d_gibs') or low:find('^closet_doors')) and 'door' or nil
	end
	if sheet == 'bs_garage_doors' then return 'door' end
	if sheet == 'ds_doors' or sheet == 'ds_planks' then return 'door' end
	-- tourelles : repères de jeu, à peine salies
	if sheet == 'ds_turrets' then return 'light' end
	if low:find('^lights_') or low:find('^lamp') or low:find('^fire_alarm') then return 'light' end
	if any(low, PICKUP) and not low:find('^money_palette') then return 'pickup' end
	-- débris posés au sol par le jeu : déjà abîmés
	if low:find('^broken_glass') or low:find('^bottle_shard') or low:find('^glass_shard') then return 'light' end
	for _, rule in ipairs(RULES) do
		if any(low, rule[2]) then return rule[1] end
	end
	return 'misc'
end

-- ================================ peinture =====================================

local function seedOf(text)
	local seed = 7
	for i = 1, #text do seed = (seed * 131 + byte(text, i)) % 1000003 end
	return seed
end

local function generator(seed)
	local state = (seed * 48271 + 12345) % 2147483647
	if state == 0 then state = 1 end
	return function()
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end
end

--- Bruit doux sur w × h, maille `cell`. `wrap` : raccordé d'un bord à l'autre (tuiles).
local function noise(rand, w, h, cell, wrap)
	local gw = wrap and max(1, floor(w / cell + 0.5)) or floor(w / cell) + 2
	local gh = wrap and max(1, floor(h / cell + 0.5)) or floor(h / cell) + 2
	local cw, ch = wrap and w / gw or cell, wrap and h / gh or cell
	local grid = {}
	for i = 0, gw * gh - 1 do grid[i] = rand() end
	return function(x, y)
		local u, v = x / cw, y / ch
		local i, j = floor(u), floor(v)
		local fx, fy = u - i, v - j
		local i2, j2 = (i + 1) % gw, (j + 1) % gh
		i, j = i % gw, j % gh
		local a, b = grid[j * gw + i], grid[j * gw + i2]
		local c, d = grid[j2 * gw + i], grid[j2 * gw + i2]
		local top, low = a + (b - a) * fx, c + (d - c) * fx
		return top + (low - top) * fy
	end
end

local DIRT = { 58, 44, 26 }
local DUST = { 126, 112, 84 }
local BLOOD = { { 92, 18, 10 }, { 62, 14, 8 }, { 118, 30, 16 } } -- séché
local OOZE = { { 74, 112, 24 }, { 108, 146, 36 }, { 46, 76, 18 } } -- le vert des infectés
local STAIN = { { 54, 38, 18 }, { 34, 28, 16 }, { 92, 68, 26 }, { 30, 36, 22 } }
local RUST = { { 150, 74, 28 }, { 104, 48, 20 }, { 172, 98, 40 } }

--- Octets RVBA d'une image -> octets retraités. La transparence ne change pas.
function patina.wear(name, family, w, h, bytes)
	local p = PROFILES[family]
	if not p then return bytes end
	local seed = seedOf(name)
	local rand = generator(seed)
	local n = w * h
	local red, green, blue, alpha = {}, {}, {}, {}
	local solid, opaque = {}, 0
	for i = 0, n - 1 do
		local r, g, b, a = byte(bytes, i * 4 + 1, i * 4 + 4)
		red[i], green[i], blue[i], alpha[i] = r, g, b, a
		if a >= 40 then
			opaque = opaque + 1
			solid[opaque] = i
		end
	end
	if opaque == 0 then return bytes end

	local function paint(i, color, amount)
		if alpha[i] < 40 then return end
		red[i] = red[i] + (color[1] - red[i]) * amount
		green[i] = green[i] + (color[2] - green[i]) * amount
		blue[i] = blue[i] + (color[3] - blue[i]) * amount
	end
	local function plot(x, y, color, amount)
		x, y = floor(x + 0.5), floor(y + 0.5)
		if p.tile then x, y = x % w, y % h end
		if x >= 0 and y >= 0 and x < w and y < h then paint(y * w + x, color, amount) end
	end
	local function spot()
		local i = solid[1 + floor(rand() * opaque)]
		return i % w, floor(i / w)
	end
	--- Nombre de marques d'un taux pour 1000 pixels ; au plus `cap`.
	local function count(rate, cap)
		if not rate then return 0 end
		local mean = opaque * rate / 1000
		local whole = floor(mean)
		if rand() < mean - whole then whole = whole + 1 end
		return min(whole, cap or 24)
	end
	--- Tache aux bords déchiquetés, avec ses éclaboussures.
	local function blot(x, y, radius, color, amount, spray)
		local ragged = noise(rand, w, h, 3, p.tile)
		local reach = floor(radius * 1.4) + 1
		for dy = -reach, reach do
			for dx = -reach, reach do
				local px, py = x + dx, y + dy
				local d = sqrt(dx * dx + dy * dy)
				local edge = radius * (0.45 + 1.1 * ragged((px % w), (py % h)))
				if d <= edge then
					plot(px, py, color, amount * (d > edge - 1 and 0.6 or 1))
				end
			end
		end
		for _ = 1, spray or 0 do
			local angle, far = rand() * 6.283, radius * (1.2 + rand() * 1.8)
			local px, py = x + math.cos(angle) * far, y + math.sin(angle) * far
			plot(px, py, color, amount)
			if rand() < 0.4 then plot(px + 1, py, color, amount * 0.8) end
		end
	end
	local function line(x, y, angle, long, color, amount, light, wobble)
		for _ = 1, long do
			plot(x, y, color, amount)
			if light then plot(x + 1, y + 1, light, amount * 0.55) end
			angle = angle + (rand() - 0.5) * (wobble or 0.3)
			x, y = x + math.cos(angle), y + math.sin(angle)
		end
	end

	-- 1. couleur ternie, crasse en nappes, poussière, grain
	local wide = noise(rand, w, h, p.tile and 8 or max(5, min(14, floor(max(w, h) / 4))), p.tile)
	local fine = noise(rand, w, h, p.tile and 4 or 3, p.tile)
	local dusty = noise(rand, w, h, p.tile and 8 or 9, p.tile)
	local tone, grime, grain = p.tone, p.grime, p.grain
	for k = 1, opaque do
		local i = solid[k]
		local x, y = i % w, floor(i / w)
		local r, g, b = red[i], green[i], blue[i]
		local lum = r * 0.3 + g * 0.59 + b * 0.11
		if p.wilt and g > r and g >= b then
			-- feuillage et herbe qui sèchent
			local t = p.wilt * min(1, 0.4 + wide(x, y))
			r, g, b = r + (lum * 1.22 - r) * t, g + (lum * 0.95 - g) * t, b + (lum * 0.5 - b) * t
		end
		if p.fetid then
			local t = p.fetid * (0.6 + 0.4 * wide(x, y))
			r, g, b = r + (46 + lum * 0.2 - r) * t, g + (58 + lum * 0.3 - g) * t, b + (20 + lum * 0.12 - b) * t
		end
		r, g, b = r + (lum * 1.02 - r) * tone, g + (lum * 0.95 - g) * tone, b + (lum * 0.8 - b) * tone
		-- les traits de contour et les vides restent nets
		local keep = lum < 30 and 0.3 or 1
		local patch = (wide(x, y) * 0.65 + fine(x, y) * 0.35 - 0.4) * 2.6
		if patch > 0 then
			local t = min(1, patch) * grime * keep
			r, g, b = r + (DIRT[1] - r) * t, g + (DIRT[2] - g) * t, b + (DIRT[3] - b) * t
		else
			local film = dusty(x, y) - 0.45
			if film > 0 and lum < 190 then
				local t = min(0.4, film * grime * 1.2) * keep
				r, g, b = r + (DUST[1] - r) * t, g + (DUST[2] - g) * t, b + (DUST[3] - b) * t
			end
		end
		local jitter = (rand() - 0.5) * grain * keep
		red[i], green[i], blue[i] = r + jitter, g + jitter, b + jitter * 0.8
	end

	-- 2. noirceur dans les bords (pas sur les tuiles)
	if p.edge then
		local function open(x, y)
			return x < 0 or y < 0 or x >= w or y >= h or alpha[y * w + x] < 40
		end
		for k = 1, opaque do
			local i = solid[k]
			local x, y = i % w, floor(i / w)
			local near = (open(x - 2, y) or open(x + 2, y) or open(x, y - 2) or open(x, y + 2))
			if near then paint(i, DIRT, p.edge * (0.4 + fine(x, y))) end
		end
	end

	-- 3. rouille en plaques, avec coulures
	if p.rust then
		local patches = noise(rand, w, h, 7, p.tile)
		for k = 1, opaque do
			local i = solid[k]
			local x, y = i % w, floor(i / w)
			local v = patches(x, y) * 0.7 + fine(x, y) * 0.3
			-- les grandes images en portent moins, sinon la rouille fait un semis
		local limit = 0.74 - p.rust * (opaque > 3000 and 0.26 or 0.36)
			if v > limit then
				local lum = red[i] * 0.3 + green[i] * 0.59 + blue[i] * 0.11
				if lum >= 26 then
					local color = RUST[v > limit + 0.1 and 2 or (rand() < 0.2 and 3 or 1)]
					local shade = 0.55 + lum / 300
					paint(i, { color[1] * shade, color[2] * shade, color[3] * shade },
						min(0.92, (v - limit) * 9))
				end
			end
		end
		for _ = 1, count(1.2, 14) do
			local x, y = spot()
			line(x, y, math.pi / 2, 3 + floor(rand() * min(10, h / 3)), RUST[2], 0.6, nil, 0.15)
		end
	end

	local small = max(1.5, min(w, h) * 0.5)
	-- 4. tartre, mousse
	for _ = 1, count(p.scale and p.scale * 3, 8) do
		local x, y = spot()
		blot(x, y, min(small * 0.5, 2 + rand() * 3), { 138, 104, 36 }, 0.55, 4)
	end
	for _ = 1, count(p.moss and p.moss * 14, 6) do
		local x, y = spot()
		blot(x, y, 1 + rand() * 2.5, OOZE[3], 0.5, 8)
	end
	-- 5. taches, sang séché, humeurs vertes des infectés
	for _ = 1, count(p.stain, 14) do
		local x, y = spot()
		blot(x, y, min(small * 0.45, 1.5 + rand() * 4), STAIN[1 + floor(rand() * #STAIN)],
			0.42 + rand() * 0.3, 3)
	end
	local function gore(rate, colors)
		local splats = count(rate, 4)
		-- un meuble sur deux ou trois porte une trace franche
		if rate and splats == 0 and opaque >= 250 and rand() < rate * 0.45 then splats = 1 end
		for _ = 1, splats do
			local x, y = spot()
			local color = colors[1 + floor(rand() * #colors)]
			local radius = min(small * 0.42, 2.2 + rand() * 4)
			blot(x, y, radius, color, 0.82, 9)
			if rand() < 0.5 then line(x, y, rand() * 6.283, floor(radius * 3), color, 0.75) end
		end
	end
	gore(p.blood, BLOOD)
	gore(p.ooze, OOZE)

	-- 6. griffures, entailles, accrocs
	for _ = 1, count(p.scratch, 18) do
		local x, y = spot()
		line(x, y, rand() * 6.283, 3 + floor(rand() * 7), { 26, 18, 10 }, 0.6, { 196, 172, 130 })
	end
	for _ = 1, count(p.gouge, 5) do
		local x, y = spot()
		local angle = rand() * 6.283
		for k = 0, 1 do
			line(x + k, y, angle, 3 + floor(rand() * 5), { 20, 12, 8 }, 0.85, { 168, 132, 82 }, 0.6)
		end
	end
	for _ = 1, count(p.tear, 6) do
		local x, y = spot()
		local angle = rand() * 6.283
		line(x, y, angle, 3 + floor(rand() * 6), { 16, 11, 8 }, 0.9, { 206, 196, 168 }, 0.9)
		blot(x, y, 1.2, { 24, 16, 12 }, 0.85, 2)
	end
	-- 7. bosses : un creux sombre, sa lèvre claire
	for _ = 1, count(p.dent, 6) do
		local x, y = spot()
		local radius = min(small * 0.4, 2 + rand() * 3)
		local reach = floor(radius)
		for dy = -reach, reach do
			for dx = -reach, reach do
				local d = sqrt(dx * dx + dy * dy) / radius
				if d <= 1 then
					local slope = (dx + dy) / (radius * 1.414)
					if slope < 0 then plot(x + dx, y + dy, { 8, 6, 4 }, min(0.45, -slope * (0.3 + d)))
					else plot(x + dx, y + dy, { 232, 220, 196 }, min(0.28, slope * d * 0.7)) end
				end
			end
		end
	end
	-- 8. vitres et dalles étoilées
	for _ = 1, count(p.crack, 4) do
		local x, y = spot()
		local rays = 5 + floor(rand() * 4)
		local reach = max(3, floor(min(small * 0.8, 5 + rand() * 9)))
		for k = 1, rays do
			line(x, y, (k + rand() * 0.6) * 6.283 / rays, floor(reach * (0.5 + rand() * 0.6)),
				{ 164, 182, 180 }, 0.55, { 14, 16, 18 }, 0.5)
		end
		blot(x, y, 1.6, { 10, 10, 12 }, 0.9, 3)
	end
	-- 9. tuiles : gravats et mégots au grain près
	for _ = 1, count(p.speck, 60) do
		local x, y = spot()
		local dark = rand() < 0.65
		plot(x, y, dark and { 26, 20, 12 } or { 158, 142, 108 }, 0.6)
		if rand() < 0.4 then plot(x + 1, y, dark and { 40, 30, 18 } or { 112, 96, 66 }, 0.55) end
	end

	local out = {}
	for i = 0, n - 1 do
		local r, g, b = red[i], green[i], blue[i]
		if alpha[i] >= 40 then
			r = r < 0 and 0 or r > 255 and 255 or floor(r)
			g = g < 0 and 0 or g > 255 and 255 or floor(g)
			b = b < 0 and 0 or b > 255 and 255 or floor(b)
		end
		out[i + 1] = char(r, g, b, alpha[i])
	end
	return concat(out)
end

--- Nom qui sert de graine : les images d'une même animation gardent les mêmes marques.
function patina.key(sheet, name)
	if sheet == 'bs_garage_doors' or sheet == 'bs_object_animations' or name:find('^water')
		or name:find('^elevator_door') then
		return (name:gsub('_%d+$', ''))
	end
	return name
end

--- Image retraitée d'une planche : les voitures et billets passent d'abord par zombie_props.
function patina.render(sheet, name, w, h, bytes)
	local family = patina.family(sheet, name)
	if not family then return nil end
	if sheet == 'bs_objects' and zombie_props.kind(name) then
		bytes = zombie_props.wear(name, w, h, bytes)
	end
	return patina.wear(patina.key(sheet, name), family, w, h, bytes)
end

-- ================================ dans le jeu ===================================

local cache = {} -- nom de planche -> { texture, clean, worn }
local painted = {} -- planches actuellement usées

local function release(data)
	if data and data.release then pcall(data.release, data) end
end

--- Pixels d'origine d'une planche.
local function original(api, sheet, paths)
	if not sheet.file then return api.image.newImageData(pixels.GAME_SHEETS .. sheet.name .. '.png') end
	if sheet.name == 'ds_horror' then
		-- les corps peints par horror_bodies font partie de l'image
		local done = require('scripts/horror_bodies').composed
		if done then return pixels.toData(api, done.w, done.h, done.bytes) end
	end
	local failures = {}
	for _, path in ipairs(paths(sheet.file)) do
		local ok, data = pcall(api.image.newImageData, path)
		if ok and data then return data end
		failures[#failures + 1] = tostring(data)
	end
	error(table.concat(failures, ' | '), 0)
end

local function build(api, sheet, texture, entries, paths)
	local clean = original(api, sheet, paths)
	if not clean then error('image d\'origine illisible', 0) end
	local width, height = clean:getWidth(), clean:getHeight()
	-- un autre mod a remplacé la planche : on n'y touche pas
	if tonumber(entries[1].quad.imgW) ~= width or tonumber(entries[1].quad.imgH) ~= height then
		release(clean)
		error('taille inattendue', 0)
	end
	local worn = api.image.newImageData(width, height)
	worn:paste(clean, 0, 0, 0, 0, width, height)
	table.sort(entries, function(a, b) return a.name < b.name end)
	local source, done, total = { data = clean, buffers = {} }, {}, 0
	for _, entry in ipairs(entries) do
		local quad = entry.quad
		local x, y = tonumber(quad.x), tonumber(quad.y)
		local w, h = tonumber(quad.w), tonumber(quad.h)
		local rect = x .. ':' .. y .. ':' .. w .. ':' .. h
		if not done[rect] and w > 0 and h > 0 and x >= 0 and y >= 0 and x + w <= width and y + h <= height
			and patina.family(sheet.name, entry.name) then
			done[rect] = true
			local piece = pixels.crop(api, source, x, y, w, h)
			local data = pixels.toData(api, w, h, patina.render(sheet.name, entry.name, w, h, piece.bytes))
			worn:paste(data, x, y, 0, 0, w, h)
			release(data)
			total = total + 1
		end
	end
	for _, buffer in pairs(source.buffers) do release(buffer) end
	return { texture = texture, clean = clean, worn = worn, count = total }
end

local function put(item, data)
	item.texture:replacePixels(data, 1, 1, 0, 0, true)
end

--- Use toutes les planches chargées. Calculé une fois par session, puis reposé tel quel.
-- Une planche en panne est notée et laissée intacte.
-- @param deps { love, quads, directory, clock } pour les essais
-- @return nombre de planches usées
function patina.apply(deps)
	deps = deps or {}
	local api = deps.love or love
	local quads = deps.quads or (quadLoader and quadLoader.allQuads)
	if not (quads and api and api.image) then return 0 end
	local function paths(file)
		local directory = deps.directory or require('scripts/world_art').directory
		local resolved = require('scripts/asset_paths').resolve(directory, file)
		return { file, resolved, 'intravenous/' .. resolved }
	end
	local wanted, buckets, missing = {}, {}, false
	for _, sheet in ipairs(patina.SHEETS) do
		local probe = quads[sheet.probe]
		local texture = probe and probe.texture
		if texture and texture.replacePixels and not painted[sheet.name] then
			local known = cache[sheet.name]
			if not known or known.texture ~= texture then
				wanted[texture], missing = sheet, true
				buckets[texture] = {}
			end
		end
	end
	if missing then
		for name, quad in pairs(quads) do
			local list = buckets[quad.texture]
			if list then list[#list + 1] = { name = tostring(name), quad = quad } end
		end
	end
	local clock = api.timer and api.timer.getTime
	local start, total, images = clock and clock(), 0, 0
	for _, sheet in ipairs(patina.SHEETS) do
		local probe = quads[sheet.probe]
		local texture = probe and probe.texture
		if texture and texture.replacePixels and not painted[sheet.name] then
			local ok, err = pcall(function()
				local item = cache[sheet.name]
				if not item or item.texture ~= texture then
					if not buckets[texture] then return end
					item = build(api, sheet, texture, buckets[texture], paths)
					cache[sheet.name] = item
					images = images + item.count
				end
				put(item, item.worn)
				painted[sheet.name] = item
				total = total + 1
			end)
			if not ok then log.write('[patine] planche ' .. sheet.name .. ' laissée intacte : ' .. tostring(err)) end
		end
	end
	if total > 0 then
		log.write('[patine] ' .. total .. ' planches usées, ' .. images .. ' images peintes'
			.. (start and (' en ' .. floor((clock() - start) * 1000) .. ' ms') or ''))
	end
	return total
end

--- Repose les pixels d'origine.
function patina.restore()
	for name, item in pairs(painted) do
		local ok, err = pcall(put, item, item.clean)
		if not ok then log.write('[patine] remise en état de ' .. name .. ' : ' .. tostring(err)) end
	end
	painted = {}
end

--- Essais : oublie les images préparées.
function patina.reset() cache, painted = {}, {} end

return patina
