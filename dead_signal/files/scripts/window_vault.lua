-- DEAD SIGNAL — par la fenêtre : en chasse ou attiré par un bruit, quand le plus court
-- chemin passe par une porte fermée à marteler, ou quand une vitre fait nettement plus court
-- que contourner, le zombie va à la fenêtre, la brise et plonge à travers.
--
-- Ce que fait le jeu (_reference/api_dump/game/world/walls.lua.txt) :
--   une vitre est un mur bas (85) de la grille des sols, registeredByID[id].window ;
--   def:breakGlass(obstacle, impact, émetteur) la remplace par def.breakID (son, éclats,
--   bruit de l'émetteur). Même brisée, elle arrête les corps et la recherche de chemin :
--   les zombies ne l'escaladent pas. D'où le saut, à la main (setPos, comme le plongeon).
--   Vitres retenues : celles dont le cadre brisé est escaladable (canClimb). Sont donc
--   exclues les vitres « _wu » (infranchissables) et les barreaux (29, pas une vitre).
--
-- Rien n'est calculé à chaque image : un examen toutes les cfg.tick secondes, les zombies à
-- tour de rôle, et cfg.searches recherches de chemin (grille bornée) au plus par examen.
local config = require('scripts/config')
local escape = require('scripts/escape')
local horde_ai = require('scripts/horde_ai')
local zombie_anim = require('scripts/zombie_anim')
local log = require('scripts/log')

local window_vault = {}

local floor, min, max, sqrt, atan2, deg = math.floor, math.min, math.max, math.sqrt, math.atan2, math.deg
local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local BROKEN_QUADS = { wall_window_broken = true, eg_wall_inactive_broken = true,
	eg_wall_active_broken = true }
local NO_FLOOR = { [0] = true, [100] = true }

local clock, tickIn = 0, 0
local records = setmetatable({}, { __mode = 'k' }) -- [npc] = pas avant cet instant
local cursor = 0                                   -- tour de rôle
local vaults = {}                                  -- [npc] = franchissement en cours
local cache                                        -- par monde : grille, vitres, portes

local function dlog(msg) log.write('[DS] fenetre : ' .. tostring(msg)) end

--- Détail des décisions, dans le debuglog, avec le modificateur Debug seulement.
local function trace(fmt, ...)
	local debug_mode = package.loaded['scripts/debug_mode']
	if debug_mode and debug_mode.isActive and debug_mode.isActive() then
		dlog(string.format(fmt, ...))
	end
end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function dist(x1, y1, x2, y2) return sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) end

-- ---------------------------------------------------------------------------
-- La carte
-- ---------------------------------------------------------------------------

--- Vitre à briser ('glass'), cadre déjà brisé ('open'), ou nil : on n'y passe pas.
function window_vault.frameKind(registry, id)
	local def = id and registry and registry[id]
	if not def then return nil end
	if def.window then
		local after = def.breakID and registry[def.breakID]
		return after and after.canClimb and 'glass' or nil
	end
	return def.canClimb and BROKEN_QUADS[def.quad] and 'open' or nil
end

local function registry()
	local ok, list = pcall(function() return walls.registeredByID end)
	return ok and list or nil
end

--- Grille du monde, cases à vitre (relevées une fois par monde) et portes.
local function survey(world)
	if cache and cache.world == world then return cache end
	local grid = escape.readGrid(world)
	local reg = registry()
	if not (grid and reg and grid.tiles.getWallID) then return nil end
	cache = { world = world, grid = grid, registry = reg, frames = {}, doors = {}, walls = {} }
	for gy = 1, grid.height do
		for gx = 1, grid.width do
			local id = grid.tiles:getWallID(gy * grid.stride + gx)
			if id and id ~= 0 and window_vault.frameKind(reg, id) then
				cache.frames[#cache.frames + 1] = { gx, gy }
			end
		end
	end
	for _, object in ipairs(world.objects or {}) do
		if object.DOOR then cache.doors[#cache.doors + 1] = object
		elseif escape.INVISIBLE_WALLS[object.class] then
			local x, y = try(object, 'getCenter')
			local w, h = try(object, 'getDimensions')
			if x and w then
				cache.walls[#cache.walls + 1] = { x - w / 2, y - h / 2, x + w / 2, y + h / 2 }
			end
		end
	end
	return cache
end

--- Prédicats de la grille, portes dans leur état du moment ; allDoors : toutes comptées
-- comme franchissables (le chemin du jeu, qui les enfonce).
local function reader(c, allDoors)
	local grid = c.grid
	local tile, stride, tiles = grid.tile, grid.stride, grid.tiles
	local passable = {}
	for _, door in ipairs(c.doors) do
		if door.opened or allDoors then
			for _, index in ipairs(try(door, 'getPFGridUpdateIndexes') or {}) do
				passable[index] = true
			end
		end
	end
	local r = { tile = tile }
	function r.cell(x, y) return floor(x / tile) + 1, floor(y / tile) + 1 end
	function r.center(gx, gy) return (gx - 0.5) * tile, (gy - 0.5) * tile end
	function r.wall(gx, gy)
		if gx < 1 or gy < 1 or gx > grid.width or gy > grid.height then return nil end
		return tiles:getWallID(gy * stride + gx) or 0
	end
	local known = {} -- une grille ne change pas pendant un examen
	local function measure(gx, gy)
		if r.wall(gx, gy) ~= 0 then return false end
		local index = gy * stride + gx
		local state = tonumber(grid.states[index])
		if not (state == 0 or state == 1 or passable[index]) then return false end
		if tiles.getTileValue and NO_FLOOR[tiles:getTileValue(index)] then return false end
		local x, y = r.center(gx, gy)
		for _, box in ipairs(c.walls) do
			if x > box[1] and x < box[3] and y > box[2] and y < box[4] then return false end
		end
		return true
	end
	function r.open(gx, gy)
		local index = gy * stride + gx
		local open = known[index]
		if open == nil then
			open = measure(gx, gy)
			known[index] = open
		end
		return open
	end
	--- Un corps de 30 px tient-il dans cette case ? (deux cases libres de côté si elles
	-- sont petites, comme la recherche de chemin du jeu)
	function r.roomy(gx, gy)
		if not r.open(gx, gy) then return false end
		if tile >= 30 then return true end
		for _, sx in ipairs({ -1, 1 }) do
			for _, sy in ipairs({ -1, 1 }) do
				if r.open(gx + sx, gy) and r.open(gx, gy + sy) and r.open(gx + sx, gy + sy) then
					return true
				end
			end
		end
		return false
	end
	function r.openAt(x, y) return r.open(r.cell(x, y)) end
	return r
end

--- Distances à pied (en cases) depuis ce point, jusqu'à `limit`. Avec un but (tx, ty),
-- la recherche s'arrête dès qu'elle le touche.
local function reach(r, stride, x, y, limit, tx, ty)
	local sx, sy = r.cell(x, y)
	local gx0, gy0
	if tx then gx0, gy0 = r.cell(tx, ty) end
	local seen, queue = {}, {}
	local function visit(gx, gy, steps)
		local index = gy * stride + gx
		if seen[index] or not r.roomy(gx, gy) then return end
		seen[index] = steps
		queue[#queue + 1] = { gx, gy, steps }
	end
	for dx = -1, 1 do
		for dy = -1, 1 do visit(sx + dx, sy + dy, 0) end
	end
	local head = 1
	while queue[head] do
		local at = queue[head]
		head = head + 1
		if gx0 and math.abs(at[1] - gx0) <= 1 and math.abs(at[2] - gy0) <= 1 then break end
		if at[3] < limit then
			for _, d in ipairs(DIRS) do visit(at[1] + d[1], at[2] + d[2], at[3] + 1) end
		end
	end
	return seen
end

local function touches(r, stride, seen, x, y)
	local gx, gy = r.cell(x, y)
	for dx = -1, 1 do
		for dy = -1, 1 do
			if seen[(gy + dy) * stride + gx + dx] then return true end
		end
	end
	return false
end

--- Traversée de la vitre de la case (gx, gy) dans la direction d : points de départ et
-- d'arrivée, cases traversées. nil si un mur plein, un meuble, le vide ou une porte gêne.
local function crossing(c, r, gx, gy, d)
	local dx, dy, cfg = d[1], d[2], config.window
	if window_vault.frameKind(c.registry, r.wall(gx - dx, gy - dy)) then return nil end
	local cells = {}
	local x, y = gx, gy
	while window_vault.frameKind(c.registry, r.wall(x, y)) do
		cells[#cells + 1] = { x, y }
		if #cells > cfg.thick then return nil end
		x, y = x + dx, y + dy
	end
	if #cells == 0 then return nil end
	local half = r.tile / 2
	local ax, ay = r.center(gx, gy)
	ax, ay = ax - dx * (half + cfg.land), ay - dy * (half + cfg.land)
	local bx, by = r.center(x - dx, y - dy)
	bx, by = bx + dx * (half + cfg.land), by + dy * (half + cfg.land)
	-- la place d'un corps de chaque côté, et rien entre le point et le mur
	for _, p in ipairs({ { ax, ay, dx, dy }, { bx, by, -dx, -dy } }) do
		for _, side in ipairs({ -6, 0, 6 }) do
			local px, py = p[1] - p[4] * side, p[2] + p[3] * side
			if not r.openAt(px, py) or not r.openAt(px + p[3] * 10, py + p[4] * 10) then return nil end
		end
	end
	if not r.roomy(r.cell(ax, ay)) or not r.roomy(r.cell(bx, by)) then return nil end
	return { ax = ax, ay = ay, bx = bx, by = by, dx = dx, dy = dy, cells = cells,
		key = cells[1][2] * c.grid.stride + cells[1][1] }
end

--- Longueur à pied (px, en horizontales et verticales) jusqu'à la cible, ou nil.
local function walkTo(r, stride, x, y, tx, ty, limit)
	local seen = reach(r, stride, x, y, floor(limit / r.tile), tx, ty)
	local gx, gy = r.cell(tx, ty)
	local best
	for dx = -1, 1 do
		for dy = -1, 1 do
			local steps = seen[(gy + dy) * stride + gx + dx]
			if steps and (not best or steps < best) then best = steps end
		end
	end
	return best and best * r.tile
end

--- La fenêtre par laquelle un zombie en (zx, zy) doit passer pour rejoindre (tx, ty), ou
-- nil : cible trop loin, aucune vitre, ou autant aller à pied. @return way, raison
function window_vault.find(world, zx, zy, tx, ty)
	local cfg = config.window
	if dist(zx, zy, tx, ty) > cfg.target then return nil, 'cible trop loin' end
	local c = survey(world)
	if not c or #c.frames == 0 then return nil, 'aucune vitre' end
	local r, stride = reader(c), c.grid.stride
	local near = {}
	for _, cell in ipairs(c.frames) do
		local x, y = r.center(cell[1], cell[2])
		if dist(zx, zy, x, y) <= cfg.walk then near[#near + 1] = cell end
	end
	if #near == 0 then return nil, 'aucune vitre proche' end
	local ways = {}
	for _, cell in ipairs(near) do
		for _, d in ipairs(DIRS) do
			local way = crossing(c, r, cell[1], cell[2], d)
			if way then
				way.score = dist(zx, zy, way.ax, way.ay) + dist(way.bx, way.by, tx, ty)
				-- de son côté de la vitre, et vers la cible
				if (way.ax - zx) ^ 2 + (way.ay - zy) ^ 2 <= cfg.walk ^ 2 then ways[#ways + 1] = way end
			end
		end
	end
	if #ways == 0 then return nil, 'aucune vitre praticable' end
	table.sort(ways, function(a, b) return a.score < b.score end)

	local mine = reach(r, stride, zx, zy, floor(cfg.walk / r.tile))
	local all = reader(c, true)
	local walk = walkTo(r, stride, zx, zy, tx, ty, cfg.search)
	local bash = walkTo(all, stride, zx, zy, tx, ty, cfg.search)
	-- le plus court chemin passe par une porte fermée : la fenêtre gagne, quelle qu'en soit
	-- la longueur
	local door = bash ~= nil and (walk == nil or walk > bash + cfg.detour)
	local best, bestTotal, tried = nil, nil, 0
	for _, way in ipairs(ways) do
		local gx, gy = r.cell(way.ax, way.ay)
		local steps = mine[gy * stride + gx]
		if steps then
			tried = tried + 1
			local past = walkTo(r, stride, way.bx, way.by, tx, ty, cfg.search)
			local cross = dist(way.ax, way.ay, way.bx, way.by)
			local total = past and steps * r.tile + cross + past
			if not total and door then
				-- encore une porte après la vitre : seulement si cela reste plus court
				past = walkTo(all, stride, way.bx, way.by, tx, ty, cfg.search)
				total = past and steps * r.tile + cross + past
				if total and total > bash + cfg.after then total = nil end
			end
			if total and (door or not walk or total + cfg.gain <= walk)
				and (not bestTotal or total < bestTotal) then
				best, bestTotal = way, total
			end
			if tried >= cfg.tries then break end
		end
	end
	if not best then
		return nil, tried == 0 and 'vitre inaccessible' or 'à pied aussi court'
	end
	best.why = door and 'porte fermee sur le chemin' or walk and 'plus court' or 'seul passage'
	best.total, best.walk = bestTotal, walk
	return best
end

--- Brise les cases encore vitrées, par la méthode du jeu (éclats, son, bruit du zombie).
function window_vault.smash(world, npc, way)
	local c = survey(world)
	if not c then return false end
	local r = reader(c)
	for _, cell in ipairs(way.cells) do
		local id = r.wall(cell[1], cell[2])
		if window_vault.frameKind(c.registry, id) == 'glass' then
			local def, data = c.registry[id], nil
			local x, y = r.center(cell[1], cell[2])
			local ok, err = pcall(function()
				world:getPhysics():queryBoundingBox(x - 2, y - 2, x + 2, y + 2, function(fixture)
					local found = fixture:getUserData()
					if type(found) == 'table' and found.getWall then
						local wall = found:getWall()
						if wall == def or (type(wall) == 'table' and wall.id == id) or wall == id then
							data = found
							return false
						end
					end
					return true
				end)
				if data then
					def:breakGlass(data, { x = x, y = y, xNormal = -way.dx * 0.5, yNormal = -way.dy * 0.5 }, npc)
				end
			end)
			if not ok or r.wall(cell[1], cell[2]) == id then
				dlog('vitre non brisee : ' .. tostring(err or 'obstacle introuvable'))
				return false
			end
		end
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Le franchissement
-- ---------------------------------------------------------------------------

function window_vault.isBusy(npc)
	local v = vaults[npc]
	return v ~= nil and v.phase ~= 'follow'
end

local function place(npc, x, y)
	try(npc, 'setPos', x, y)
	try(npc, 'setVelocity', 0, 0)
end

local function unfit(npc)
	return npc.__dsBoss or npc.__dsDown or npc.__dsMaim == 'crawl' or npc.__dsMaim == 'head'
		or try(npc, 'isDead') or try(npc, 'isUnconscious')
		or horde_ai.isPhysicalState(horde_ai.stateID(npc))
end

local function finish(npc, v)
	vaults[npc] = nil
	npc.__dsVaulting = nil
	zombie_anim.vaultPose(npc, nil)
	try(npc, 'setTargetViewAngleOverride', nil)
	-- destination et chemin d'avant la fenêtre : à redemander
	npc.__dsDirectChase = nil
	try(npc, 'setTargetPos', nil, nil)
	records[npc] = clock + config.window.cooldown
end

--- Abandon, quelle qu'en soit la cause : jamais laissé dans le mur. Il glisse jusqu'au bord le
--- plus proche (scripts/pace.lua) ; `now` : il y est posé (scripts/downed.lua le fait glisser, ou
--- le mode s'arrête).
local function abort(npc, v, reason, now)
	if v.phase == 'leap' then
		local way, early = v.way, v.t < config.window.leap / 2
		local tx, ty = early and way.ax or way.bx, early and way.ay or way.by
		if now or not require('scripts/pace').glide(npc, tx, ty) then place(npc, tx, ty) end
	end
	dlog('abandon (' .. reason .. ', ' .. v.phase .. ')')
	finish(npc, v)
end

local function start(z, way, noise)
	local npc = z.actor
	vaults[npc] = { z = z, way = way, phase = 'approach', t = 0, noise = noise,
		x = 0, y = 0, moved = 0 }
	npc.__dsVaulting = true
	horde_ai.glueWalk(npc)
	horde_ai.glueSetDestCached(npc, way.ax, way.ay, true)
	try(npc, 'setUpdated', true)
	trace('%s vers la vitre %.0f,%.0f : %s (%.0f px, a pied %s)', tostring(z.category), way.ax,
		way.ay, way.why or '?', way.total or 0, way.walk and floor(way.walk) or 'impossible')
end

local function face(npc, way)
	try(npc, 'setTargetViewAngleOverride', deg(atan2(way.dy, way.dx)) % 360)
	try(npc, 'forceViewAngle')
end

local function drive(owner, npc, v, dt, px, py)
	local cfg, way = config.window, v.way
	if unfit(npc) then return abort(npc, v, 'hors de combat') end
	try(npc, 'setUpdated', true)
	v.t = v.t + dt
	local x, y = horde_ai.canonicalPlayerPos(npc)
	if not x then return abort(npc, v, 'sans position') end

	if v.phase == 'approach' then
		if v.noise and not v.z.senses then v.noise = nil end -- il a vu le joueur
		-- Chasseur qui a perdu le joueur en route : il fouille, il ne va plus à la fenêtre.
		if not v.noise and v.z.senses then return abort(npc, v, 'joueur perdu') end
		if v.t > cfg.approach then return abort(npc, v, 'trop long') end
		if not v.noise and px and dist(x, y, px, py) < 44 and zombie_anim.clearLine(x, y, px, py) then
			return abort(npc, v, 'joueur au contact')
		end
		if dist(x, y, v.x, v.y) > 4 then v.x, v.y, v.moved = x, y, v.t end
		local left = dist(x, y, way.ax, way.ay)
		if left <= cfg.arrive or (left <= 2 * cfg.arrive and v.t - v.moved > 1) then
			v.phase, v.t, v.fx, v.fy = 'smash', 0, x, y
			try(npc, 'setPath', nil)
		else
			horde_ai.glueSetDestCached(npc, way.ax, way.ay)
		end
	elseif v.phase == 'smash' then
		local p = min(1, v.t / (cfg.smash * 0.4))
		place(npc, v.fx + (way.ax - v.fx) * p, v.fy + (way.ay - v.fy) * p)
		face(npc, way)
		zombie_anim.vaultPose(npc, 'smash', cfg.smash - v.t)
		if not v.broke and v.t >= cfg.smash / 2 then
			v.broke = window_vault.smash(v.world, npc, way)
			if not v.broke then return abort(npc, v, 'vitre intacte') end
		end
		if v.t >= cfg.smash then v.phase, v.t = 'leap', 0 end
	elseif v.phase == 'leap' then
		local p = min(1, v.t / cfg.leap)
		place(npc, way.ax + (way.bx - way.ax) * p, way.ay + (way.by - way.ay) * p)
		face(npc, way)
		zombie_anim.vaultPose(npc, 'leap')
		if p >= 1 then v.phase, v.t = 'down', 0 end
	elseif v.phase == 'down' then
		place(npc, way.bx, way.by)
		zombie_anim.vaultPose(npc, 'leap')
		if v.t >= cfg.down then
			if v.noise and v.z.senses then
				-- aux aguets : il continue jusqu'au bruit
				v.phase, v.t = 'follow', 0
				zombie_anim.vaultPose(npc, nil)
				try(npc, 'setTargetViewAngleOverride', nil)
				npc.__dsDirectChase = nil
				try(npc, 'setTargetPos', nil, nil)
				horde_ai.glueWalk(npc)
				horde_ai.glueSetDestCached(npc, v.noise.x, v.noise.y, true)
			else
				finish(npc, v)
			end
		end
	else -- follow
		if not v.z.senses then return finish(npc, v) end
		if v.t >= cfg.follow or dist(x, y, v.noise.x, v.noise.y) <= 32 then
			finish(npc, v)
			horde_ai.glueCalm(npc)
		else
			horde_ai.glueSetDestCached(npc, v.noise.x, v.noise.y)
		end
	end
end

--- Examine les zombies à tour de rôle ; au plus cfg.searches recherches par examen.
local function examine(owner, world, px, py)
	local cfg = config.window
	if owner.sheltered then return end -- à l'abri : personne n'entre
	local c = survey(world)
	if not c or #c.frames == 0 then return end
	local busy, taken = 0, {}
	for _, v in pairs(vaults) do
		if v.phase ~= 'follow' then busy, taken[v.way.key] = busy + 1, true end
	end
	if busy >= cfg.atOnce then return end
	local zombies = owner.zombies or {}
	local searched = 0
	for i = 1, #zombies do
		local index = (cursor + i - 1) % #zombies + 1
		local z = zombies[index]
		local npc = z.actor
		if npc and not vaults[npc] and clock >= (records[npc] or 0) and not z.dormant
			and not z.turretTarget and z.category ~= 'tank' then
			local noise, tx, ty
			if z.senses then
				local heard = npc.__dsHeard
				if heard and (owner.gameTime or 0) - heard.at <= cfg.heard then
					noise, tx, ty = heard, heard.x, heard.y
				end
			else
				tx, ty = z.goalX or px, z.goalY or py
			end
			local x, y = horde_ai.canonicalPlayerPos(npc)
			if tx and x and (noise or dist(x, y, px, py) > 44) and dist(x, y, tx, ty) > 32
				and dist(x, y, tx, ty) <= cfg.target and not unfit(npc)
				-- même en train de marteler une porte : la fenêtre gagne
				and not (owner.isZombieBusy and owner:isZombieBusy(z)) then
				records[npc] = clock + cfg.retry
				local way, why = window_vault.find(world, x, y, tx, ty)
				if way and not taken[way.key] then
					start(z, way, noise)
					vaults[npc].world = world
					busy, taken[way.key] = busy + 1, true
				elseif why ~= 'aucune vitre proche' then
					trace('%s en %.0f,%.0f : pas de vitre (%s)', tostring(z.category), x, y,
						why or 'deja prise')
				end
				if why ~= 'aucune vitre proche' then searched = searched + 1 end
				if searched >= cfg.searches or busy >= cfg.atOnce then
					cursor = index
					return
				end
			end
		end
	end
end

--- @param px, py le joueur
function window_vault.update(owner, dt, px, py)
	if window_vault.failed or not config.window.enabled then return end
	local world = game and game.worldObject
	if not world then return end
	local ok, err = pcall(function()
		clock = clock + dt
		for npc, v in pairs(vaults) do
			if v.world ~= world then vaults[npc] = nil
			else drive(owner, npc, v, dt, px, py) end
		end
		tickIn = tickIn - dt
		if tickIn <= 0 then
			tickIn = config.window.tick
			examine(owner, world, px, py)
		end
	end)
	if not ok then
		window_vault.failed = true
		window_vault.reset(true)
		dlog('ERREUR, abandonne : ' .. tostring(err))
	end
end

--- Franchissement en cours de ce zombie (essais).
--- Abandonne le saut en cours (le zombie s'effondre) : il est posé d'un côté de la fenêtre.
function window_vault.release(npc)
	if vaults[npc] then abort(npc, vaults[npc], 'à terre', true) end
end

function window_vault.stateOf(npc) return vaults[npc] end

function window_vault.reset(keepFailed)
	for npc, v in pairs(vaults) do pcall(abort, npc, v, 'arret', true) end
	vaults = {}
	records = setmetatable({}, { __mode = 'k' })
	cache, clock, tickIn, cursor = nil, 0, 0, 0
	if not keepFailed then window_vault.failed = nil end
end

-- La lecture de la grille, aussi pour les essais du mode Debug.
window_vault.survey, window_vault.reader, window_vault.reach = survey, reader, reach

return window_vault
