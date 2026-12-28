-- DEAD SIGNAL — interface de lecture des champignons : où est la matière, et ce qu'elle met
-- dans l'air. Les champignons sont la source de l'air toxique. Ne dessine rien.
--
--   local field = require('scripts/fungus_field')
--   field.ready()               -> vrai quand la carte est chargée (mode zombie, décor posé)
--   field.density(x, y)         -> 0..1 : spores dans l'air (grandes colonies ET nids)
--   field.airborne(x, y)        -> 0..1 : les grandes colonies seules (le masque : les nids
--                                  ont déjà leur propre effet, scripts/fungal_nests.lua)
--   field.onMat(x, y)           -> vrai sur un tapis ou des filaments au sol
--   field.nearColonies(x, y, r) -> liste, de la plus proche à la plus loin, des colonies dont
--                                  le bord est à r px au plus :
--       { id, x, y,             -- centre au sol, px monde
--         size,                 -- rayon de l'emprise, px
--         type,                 -- 'body' | 'colony' | 'nook' | 'patch' | 'nest'
--         body }                -- type 'body' : { x, y, design, angle } du mort au mur ; sinon nil
--   field.pieces(x, y, r)       -> petites pousses (sol, tranche des murs) à r px au plus
--   field.burnPiece(piece)      -> vrai : la pousse n'est plus un tapis (le feu la dessine)
--   field.sees(x0, y0, x1, y1)  -> vrai si aucun mur ne sépare les deux points
--   field.item(id)              -> la colonie de walls.plan (ses images : .sprites)
--   field.stamp()               -> jeton qui change à chaque carte chargée
--   field.remove(id)            -> vrai si la colonie a été retirée : plus dessinée, plus de
--                                  spores ni de tapis (un nid, id négatif, éclate). Pour le feu.
--
-- Coordonnées en px monde. Aucun coût par image : tout est calculé au chargement ; density,
-- airborne et onMat lisent une table, nearColonies ne visite que les mailles voisines.
-- Ce module ne sauvegarde rien : scripts/colony_fire.lua rejoue au chargement ce qui a brûlé.
--
-- Alimenté par scripts/fungus.lua : load(map, ground, colonies) et clear().
local config = require('scripts/config')

local field = {}

field.CELL = 16    -- px : maille de la densité
field.BUCKET = 128 -- px : maille de recherche

local floor, sqrt, sin, cos, max, min, huge = math.floor, math.sqrt, math.sin, math.cos, math.max, math.min, math.huge

-- poids : part de spores au centre ; reach : portée en px. Les petites pousses n'émettent rien.
local EMIT = {
	body = { weight = 1.0, reach = 96 },
	colony = { weight = 0.7, reach = 80 },
	nook = { weight = 0.45, reach = 64 },
	patch = { weight = 0.25, reach = 48 },
}

local state = nil

local function key(i, j) return j * 65536 + i end

local function tuning()
	local c = config.fungusAir or {}
	return c.from or 0.4, c.full or 1.2
end

--- Centre au sol et rayon d'une grande colonie, d'après sa famille et la taille de son dessin.
local function footprint(item)
	local ok, art = pcall(require, 'scripts/fungus_art')
	local size = ok and art.FAMILIES[item.family] or { 48, 40 }
	local wall = ok and art.WALL or 16
	local c, s = cos(item.angle), sin(item.angle)
	if item.family == 'nook' then -- l'ancre est dans l'angle : vers la diagonale
		local d = (size[1] - wall) * 0.3
		return item.x + (c - s) * d, item.y + (s + c) * d, size[1] * 0.32
	end
	local d = (size[2] - wall) * 0.4 -- l'ancre est au pied du mur, la normale vers le sol
	return item.x - s * d, item.y + c * d, size[1] * 0.34
end

local function open(map, x, y)
	local t = map.tile
	local i, j = floor(x / t) + 1, floor(y / t) + 1
	local k = key(i, j)
	local value = state.walls[k]
	if value == nil then
		value = not (i >= 1 and j >= 1 and i <= map.width and j <= map.height and map.wall(i, j))
		state.walls[k] = value
	end
	return value
end

--- Les mailles qu'une colonie enfume : celles qu'elle voit, sans traverser un mur.
local function spread(map, entry)
	local e = EMIT[entry.type]
	if not e then return end
	local C, out, n = field.CELL, {}, 0
	for j = floor((entry.y - e.reach) / C), floor((entry.y + e.reach) / C) do
		for i = floor((entry.x - e.reach) / C), floor((entry.x + e.reach) / C) do
			local x, y = (i + 0.5) * C, (j + 0.5) * C
			local d = sqrt((x - entry.x) ^ 2 + (y - entry.y) ^ 2)
			if d < e.reach then
				local seen = open(map, x, y)
				for k = 1, floor(d / 8) do
					if not seen then break end
					local t = k * 8 / d
					seen = open(map, x + (entry.x - x) * t, y + (entry.y - y) * t)
				end
				if seen then
					local share = e.weight * (1 - (d / e.reach) ^ 2)
					local k = key(i, j)
					state.air[k] = (state.air[k] or 0) + share
					out[n + 1], out[n + 2], n = k, share, n + 2
				end
			end
		end
	end
	entry.cells = out
end

local function bucket(grid, x, y)
	local k = key(floor(x / field.BUCKET), floor(y / field.BUCKET))
	grid[k] = grid[k] or {}
	return grid[k]
end

local function addMat(x, y, r, owner)
	local list = bucket(state.mats, x, y)
	list[#list + 1] = { x = x, y = y, r = r, owner = owner }
end

--- @param map comme fungus.plan : { width, height, tile, wall(x, y) }
-- @param ground liste du sol de fungus.plan ; items liste de walls.plan (gardée : remove la marque)
-- @param crowns pousses sur la tranche des murs (fungus.plan), pour le feu seulement
function field.load(map, ground, items, crowns)
	state = { air = {}, walls = {}, mats = {}, grid = {}, list = {}, pieces = {}, map = map }
	for id, item in ipairs(items or {}) do
		local x, y, size = footprint(item)
		local entry = { id = id, x = x, y = y, size = size, type = item.family, item = item }
		if item.family == 'body' then
			entry.body = { x = item.x - sin(item.angle) * 12, y = item.y + cos(item.angle) * 12,
				design = item.design, angle = item.angle }
		end
		state.list[id] = entry
		local cell = bucket(state.grid, x, y)
		cell[#cell + 1] = entry
		spread(map, entry)
		addMat(x, y, size * 0.8, entry)
	end
	local radius = { mat = 13, foot = 9, corner = 10 }
	local function addPiece(d)
		local cell = bucket(state.pieces, d.x, d.y)
		cell[#cell + 1] = d
	end
	for _, d in ipairs(ground or {}) do
		addMat(d.x, d.y, radius[d.family] or 10, d)
		addPiece(d)
	end
	for _, d in ipairs(crowns or {}) do addPiece(d) end
	state.walls = {}
end

function field.clear() state = nil end

function field.ready() return state ~= nil end

--- Somme brute des colonies en ce point (maille la plus proche).
local function raw(x, y)
	if not state then return 0 end
	return state.air[key(floor(x / field.CELL), floor(y / field.CELL))] or 0
end

local function level(sum)
	local from, full = tuning()
	if sum <= from then return 0 end
	return min(1, (sum - from) / max(0.01, full - from))
end

function field.airborne(x, y) return level(raw(x, y)) end

local function livingNests()
	local nests = package.loaded['scripts/fungal_nests']
	local run = nests and nests.getState and nests.getState()
	return run and run.list, nests, run
end

function field.density(x, y)
	local value = field.airborne(x, y)
	local list, _, run = livingNests()
	local radius = run and run.cfg and run.cfg.radius or 48
	for _, nest in ipairs(list or {}) do
		if nest.state == 'alive' then
			local d = sqrt((nest.x - x) ^ 2 + (nest.y - y) ^ 2)
			if d < radius * 1.5 then value = max(value, min(1, (radius * 1.5 - d) / (radius * 0.75))) end
		end
	end
	return value
end

--- Parcourt les éléments d'une grille dont la maille peut toucher le disque.
local function around(grid, x, y, reach, visit)
	local B = field.BUCKET
	for j = floor((y - reach) / B), floor((y + reach) / B) do
		for i = floor((x - reach) / B), floor((x + reach) / B) do
			local cell = grid[key(i, j)]
			for n = 1, cell and #cell or 0 do
				if visit(cell[n]) then return true end
			end
		end
	end
	return false
end

function field.onMat(x, y)
	if not state then return false end
	return around(state.mats, x, y, 40, function(m)
		local o = m.owner -- détruit, ou en train de brûler (scripts/colony_fire.lua)
		if o and (o.removed or o.item and o.item.burning) then return false end
		return (m.x - x) ^ 2 + (m.y - y) ^ 2 <= m.r * m.r
	end)
end

function field.nearColonies(x, y, r)
	r = r or 0
	local out, far = {}, {}
	local function add(entry, d)
		out[#out + 1] = entry
		far[entry] = d
	end
	if state then
		around(state.grid, x, y, r + 40, function(e)
			local d = sqrt((e.x - x) ^ 2 + (e.y - y) ^ 2) - e.size
			if not e.removed and d <= r then
				add({ id = e.id, x = e.x, y = e.y, size = e.size, type = e.type, body = e.body }, d)
			end
		end)
	end
	for i, nest in ipairs(livingNests() or {}) do
		local d = sqrt((nest.x - x) ^ 2 + (nest.y - y) ^ 2) - 24
		if nest.state == 'alive' and d <= r then
			add({ id = -i, x = nest.x, y = nest.y, size = 24, type = 'nest' }, d)
		end
	end
	table.sort(out, function(a, b) return (far[a] or huge) < (far[b] or huge) end)
	return out
end

function field.stamp() return state end

function field.idOf(item)
	for id, entry in pairs(state and state.list or {}) do
		if entry.item == item then return id, entry end
	end
end

function field.sees(x0, y0, x1, y1)
	if not state then return false end
	local d = sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
	-- le point d'arrivée peut être sur la case du mur (pousses de la tranche)
	for k = 1, floor(d / 8) - 1 do
		local t = k * 8 / d
		if not open(state.map, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t) then return false end
	end
	return true
end

--- La grande colonie de ce numéro, telle que walls.plan l'a posée (images comprises).
function field.item(id)
	local entry = state and state.list[id]
	return entry and entry.item
end

function field.pieces(x, y, r)
	local out = {}
	if state then
		around(state.pieces, x, y, r, function(d)
			if not d.removed and (d.x - x) ^ 2 + (d.y - y) ^ 2 <= r * r then out[#out + 1] = d end
		end)
	end
	return out
end

function field.burnPiece(d)
	if not d or d.removed then return false end
	d.removed = true
	return true
end

function field.remove(id)
	if type(id) ~= 'number' then return false end
	if id < 0 then
		local list, nests = livingNests()
		local nest = list and list[-id]
		return nest ~= nil and nests.damage(nest, huge) == true
	end
	local entry = state and state.list[id]
	if not entry or entry.removed then return false end
	entry.removed = true
	local cells = entry.cells or {}
	for i = 1, #cells, 2 do
		local left = state.air[cells[i]] - cells[i + 1]
		state.air[cells[i]] = left > 1e-6 and left or nil
	end
	-- le dessin : ses images dans les lots fixes (scripts/fungus_walls.lua, walls.bake)
	entry.item.removed = true
	for _, s in ipairs(entry.item.sprites or {}) do
		pcall(s[1].set, s[1], s[2], s[3], 0, 0, 0, 0, 0)
	end
	return true
end

return field
