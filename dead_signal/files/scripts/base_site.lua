-- DEAD SIGNAL — où tenir l'avant-poste sur une carte qui n'a pas été faite pour lui
-- (scripts/base.lua, « Ravitaillement éloigné » hors QUARANTAINE).
--
-- Au centre de la zone que le joueur peut parcourir, dedans comme dehors : l'endroit le plus
-- proche du centre où l'émetteur tient, où chaque poste a une place reliée à lui et où la horde
-- arrive par au moins un côté. Les postes et les emplacements glissent sur la case libre la plus
-- proche, et un tronçon qui enfermerait un bout de carte devient une porte.
--
-- Ne touche à rien du jeu : tout se calcule sur walkable(x, y) (cases de 16 px).
local base_site = {}

local TILE = 16
local REACH = 288      -- px : demi-côté de ce qu'on regarde autour d'un endroit
local TRIES = 900      -- endroits essayés au plus, du plus central au plus lointain
local STATION_SNAP, PAD_SNAP = 48, 40

local function cell(v) return math.floor(v / TILE) end
local function middle(c) return c * TILE + TILE / 2 end
local function key(i, j) return j * 65536 + i end

--- walkable, une seule fois par case.
function base_site.cache(walkable)
	local seen = {}
	return function(x, y)
		local k = key(cell(x), cell(y))
		local v = seen[k]
		if v == nil then
			v = walkable(middle(cell(x)), middle(cell(y))) == true
			seen[k] = v
		end
		return v
	end
end

--- Cases reliées (4 voisins) aux graines, dans la fenêtre [i0, i1] x [j0, j1].
local function flood(free, seeds, i0, j0, i1, j1)
	local seen, queue = {}, {}
	local function visit(i, j)
		if i < i0 or i > i1 or j < j0 or j > j1 then return end
		local k = key(i, j)
		if seen[k] or not free(i, j) then return end
		seen[k] = true
		queue[#queue + 1] = { i, j }
	end
	for _, s in ipairs(seeds) do visit(s[1], s[2]) end
	local head = 1
	while head <= #queue do
		local i, j = queue[head][1], queue[head][2]
		head = head + 1
		visit(i + 1, j)
		visit(i - 1, j)
		visit(i, j + 1)
		visit(i, j - 1)
	end
	return seen, queue
end

--- Case reliée la plus proche de (x, y), à `limit` px au plus.
local function near(seen, x, y, limit)
	if seen[key(cell(x), cell(y))] then return x, y end
	local bx, by, best = nil, nil, limit * limit
	local n = math.ceil(limit / TILE)
	for j = cell(y) - n, cell(y) + n do
		for i = cell(x) - n, cell(x) + n do
			local d = (middle(i) - x) ^ 2 + (middle(j) - y) ^ 2
			if d <= best and seen[key(i, j)] then bx, by, best = middle(i), middle(j), d end
		end
	end
	return bx, by
end

--- Les tronçons qui coupent des cases du reste de la carte deviennent des portes.
local function unseal(walkable, b)
	local half = b.half + 64
	local i0, j0, i1, j1 = cell(b.x - half), cell(b.y - half), cell(b.x + half), cell(b.y + half)
	local function open(i, j) return walkable(middle(i), middle(j)) end
	local border = {}
	for i = i0, i1 do
		border[#border + 1] = { i, j0 }
		border[#border + 1] = { i, j1 }
	end
	for j = j0, j1 do
		border[#border + 1] = { i0, j }
		border[#border + 1] = { i1, j }
	end
	local before, cells = flood(open, border, i0, j0, i1, j1)
	-- Cases où le corps du joueur touche le tronçon.
	local function touched(s)
		local hw, hh = s.half, 6
		if s.axis == 'y' then hw, hh = 6, s.half end
		local list = {}
		for j = cell(s.y - hh - 8), cell(s.y + hh + 8) do
			for i = cell(s.x - hw - 8), cell(s.x + hw + 8) do
				if math.abs(middle(i) - s.x) < hw + 8 and math.abs(middle(j) - s.y) < hh + 8 then
					list[#list + 1] = { i, j }
				end
			end
		end
		return list
	end
	for _ = 1, #b.segments do
		local blocked = {}
		for _, s in ipairs(b.segments) do
			if not s.door then
				for _, c in ipairs(touched(s)) do blocked[key(c[1], c[2])] = true end
			end
		end
		local after = flood(function(i, j) return not blocked[key(i, j)] and open(i, j) end,
			border, i0, j0, i1, j1)
		local lost, count = {}, 0
		for _, c in ipairs(cells) do
			local k = key(c[1], c[2])
			if not after[k] and not blocked[k] then lost[k], count = true, count + 1 end
		end
		if count == 0 then return end
		-- Le tronçon qui borde à la fois le perdu et le reste ; à défaut, un qui borde le perdu.
		local choice, fallback
		for _, s in ipairs(b.segments) do
			if not s.door and not choice then
				local inside, outside = false, false
				for _, c in ipairs(touched(s)) do
					for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
						local k = key(c[1] + d[1], c[2] + d[2])
						inside = inside or lost[k] == true
						outside = outside or after[k] == true
					end
				end
				if inside and outside then choice = s elseif inside then fallback = fallback or s end
			end
		end
		choice = choice or fallback
		if not choice or not before then return end
		choice.door = true
	end
end

--- Ce qu'un avant-poste centré en (cx, cy) a autour de lui.
-- @return { snap(x, y, pad) -> x, y ; unseal(b) ; station(x, y) ; open = part libre ; sides = côtés reliés }
function base_site.fit(cx, cy, walkable)
	local i0, j0, i1, j1 = cell(cx - REACH), cell(cy - REACH), cell(cx + REACH), cell(cy + REACH)
	local seen, cells = flood(function(i, j) return walkable(middle(i), middle(j)) end,
		{ { cell(cx), cell(cy) } }, i0, j0, i1, j1)
	local inner, sides, count = 0, {}, 0
	for _, c in ipairs(cells) do
		local i, j = c[1], c[2]
		if math.abs(middle(i) - cx) < 176 and math.abs(middle(j) - cy) < 176 then inner = inner + 1 end
		for name, on in pairs({ w = i == i0, e = i == i1, n = j == j0, s = j == j1 }) do
			if on and not sides[name] then sides[name], count = true, count + 1 end
		end
	end
	return {
		open = inner / (22 * 22),
		sides = count,
		snap = function(x, y, pad)
			local nx, ny = near(seen, x, y, pad and PAD_SNAP or STATION_SNAP)
			if nx then return nx, ny end
			return x, y
		end,
		reaches = function(x, y, pad) return near(seen, x, y, pad and PAD_SNAP or STATION_SNAP) ~= nil end,
		unseal = function(b) unseal(walkable, b) end,
	}
end

local function emitterClear(walkable, x, y)
	for dy = -24, 24, 16 do
		for dx = -24, 24, 16 do
			if not walkable(x + dx, y + dy) then return false end
		end
	end
	return true
end

-- Du plus exigeant au plus tolérant : emplacements de tourelle, part libre, côtés reliés.
local LEVELS = { { pads = 8, open = 0.45, sides = 2 }, { pads = 4, open = 0.25, sides = 1 } }

--- @param points cases dégagées que le joueur peut atteindre à pied (global_mode.reachablePoints)
-- @param stations, pads listes de décalages depuis le centre : { dx, dy }
-- @return x, y, fit, cx, cy (centre de la zone jouable) ; nil si aucun endroit ne convient
function base_site.choose(points, walkable, stations, pads)
	if not points or #points == 0 then return nil end
	local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
	for _, p in ipairs(points) do
		x0, y0 = math.min(x0, p.x), math.min(y0, p.y)
		x1, y1 = math.max(x1, p.x), math.max(y1, p.y)
	end
	local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
	local order = {}
	for _, p in ipairs(points) do
		-- une case sur deux dans chaque sens : quatre fois moins d'essais
		if cell(p.x) % 2 == 0 and cell(p.y) % 2 == 0 and emitterClear(walkable, p.x, p.y) then
			order[#order + 1] = { x = p.x, y = p.y, d = (p.x - cx) ^ 2 + (p.y - cy) ^ 2 }
		end
	end
	table.sort(order, function(a, b)
		if a.d ~= b.d then return a.d < b.d end
		if a.y ~= b.y then return a.y < b.y end
		return a.x < b.x
	end)
	local fits = {}
	for _, level in ipairs(LEVELS) do
		for n = 1, math.min(#order, TRIES) do
			local p = order[n]
			local fit = fits[n] or base_site.fit(p.x, p.y, walkable)
			fits[n] = fit
			if fit.open >= level.open and fit.sides >= level.sides then
				local good = true
				for _, s in ipairs(stations) do
					good = good and fit.reaches(p.x + s[1], p.y + s[2])
				end
				local free = 0
				for _, s in ipairs(pads) do
					if fit.reaches(p.x + s[1], p.y + s[2], true) then free = free + 1 end
				end
				if good and free >= level.pads then return p.x, p.y, fit, cx, cy end
			end
		end
	end
	return nil
end

return base_site
