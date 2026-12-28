-- DEAD SIGNAL — le mycélium qui écoute (mode zombie).
--
-- Quelques grandes colonies étalent sur le sol un tapis de filaments. Debout, y marcher fait un
-- bruit humide ; y rester un instant, ou y courir, alerte les infectés voisins par leur oreille
-- du jeu (npc:onHearSound), et un frémissement court le long d'un filament jusqu'à chacun.
-- Accroupi, à plat ou presque immobile : rien.
--
-- Ce qui écoute est exactement ce qui est dessiné (les cases du tapis). Un tapis n'est posé que
-- s'il laisse un passage sec autour de lui ; jamais dans une planque ni près du départ. La
-- colonie brûlée (fungus_field.remove : item.removed) emporte son tapis.
--
--   mycelium.load(map, items, safe)  -- par scripts/fungus.lua, après fungus_field.load
--   mycelium.clear()
--   mycelium.update(owner, dt)       -- par le contrôleur, avant slumber.update
--   mycelium.plan(map, items, safe, cfg) -> tapis (calcul seul)
--
-- Dessiné au sol, sous les corps et le joueur : lumière, obscurité et vision nocturne du jeu
-- s'appliquent. Réglages : config.mycelium et Options > « Mycélium qui écoute ».
local config = require('scripts/config')
local log = require('scripts/log')
local world_layer = require('scripts/world_layer')
local view_cull = require('scripts/view_cull')
local safe_zone = require('scripts/safe_zone')

local mycelium = {}

local floor, ceil, sqrt, sin, cos, max, min, abs, pi =
	math.floor, math.ceil, math.sqrt, math.sin, math.cos, math.max, math.min, math.abs, math.pi

local RANK = { body = 1, colony = 2, nook = 3, patch = 4 }
local TAU = 2 * pi

local state -- { tile, stride, list, cells = { [clé] = tapis } }
local layer -- { renderer, objects }

local function cfg() return config.mycelium or {} end
local function dlog(msg) log.write('[DS] mycélium : ' .. tostring(msg)) end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

function mycelium.enabled()
	if cfg().enabled == false then return false end
	local ok, value = pcall(function() return require('scripts/settings').get('mycelium') end)
	return not (ok and value == 'non')
end

local function dice(seed)
	local n = floor(seed) % 2147483646 + 1
	return function()
		n = (n * 48271) % 2147483647
		return n / 2147483647
	end
end

-- ---------------------------------------------------------------------------
-- Les places
-- ---------------------------------------------------------------------------

local function center(item)
	local c, s = cos(item.angle or 0), sin(item.angle or 0)
	if item.family == 'nook' then
		return item.x + (c - s) * 17, item.y + (s + c) * 17
	end
	return item.x - s * 26, item.y + c * 26
end

local function open(map, i, j)
	return i >= 1 and j >= 1 and i <= map.width and j <= map.height
		and not map.wall(i, j) and (not map.floor or map.floor(i, j)) and true or false
end

local function sees(map, ax, ay, bx, by)
	local tile = map.tile
	local n = ceil(sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) / 4)
	for k = 0, n do
		local t = n == 0 and 0 or k / n
		if not open(map, floor((ax + (bx - ax) * t) / tile) + 1, floor((ay + (by - ay) * t) / tile) + 1) then
			return false
		end
	end
	return true
end

local function key(i, j) return j * 65536 + i end

--- Contourner reste possible : retirer le disque (élargi) ne coupe en deux aucune zone de la
-- fenêtre autour de lui ; retirer les seules cases du tapis non plus.
local function dryLane(map, x, y, r, cells)
	local tile = map.tile
	local span = ceil((r + 48) / tile)
	local ci, cj = floor(x / tile) + 1, floor(y / tile) + 1
	local side = span * 2 + 1
	local function label(blocked)
		local out, n = {}, 0
		for v = 0, side - 1 do
			for u = 0, side - 1 do
				local i, j = ci - span + u, cj - span + v
				if not out[v * side + u] and open(map, i, j) and not blocked(i, j) then
					n = n + 1
					out[v * side + u] = n
					local queue = { u, v }
					local head = 1
					while head <= #queue do
						local a, b = queue[head], queue[head + 1]
						head = head + 2
						for d = 1, 4 do
							local p = a + (d == 1 and 1 or d == 2 and -1 or 0)
							local q = b + (d == 3 and 1 or d == 4 and -1 or 0)
							local k = q * side + p
							if p >= 0 and q >= 0 and p < side and q < side and not out[k]
								and open(map, ci - span + p, cj - span + q)
								and not blocked(ci - span + p, cj - span + q) then
								out[k] = n
								queue[#queue + 1], queue[#queue + 2] = p, q
							end
						end
					end
				end
			end
		end
		return out
	end
	local whole = label(function() return false end)
	local dry = label(function(i, j)
		return ((i - 0.5) * tile - x) ^ 2 + ((j - 0.5) * tile - y) ^ 2 <= (r + 8) ^ 2
	end)
	local covered = {}
	for _, cell in ipairs(cells) do covered[key(cell[1], cell[2])] = true end
	local exact = label(function(i, j) return covered[key(i, j)] end)
	local function joined(parts)
		local owner = {}
		for k, part in pairs(parts) do
			local w = whole[k]
			if owner[w] and owner[w] ~= part then return false end
			owner[w] = part
		end
		return next(parts) ~= nil
	end
	return joined(dry) and joined(exact)
end

--- Cases du tapis : au sol, à r px du centre au plus, vues de lui.
local function cellsOf(map, x, y, r)
	local tile, out = map.tile, {}
	local wide = r + tile * 0.6 -- un peu plus que le disque : le bord dessiné reste rond
	for j = floor((y - wide) / tile) + 1, floor((y + wide) / tile) + 1 do
		for i = floor((x - wide) / tile) + 1, floor((x + wide) / tile) + 1 do
			local cx, cy = (i - 0.5) * tile, (j - 0.5) * tile
			if (cx - x) ^ 2 + (cy - y) ^ 2 <= wide * wide and open(map, i, j) and sees(map, x, y, cx, cy) then
				out[#out + 1] = { i, j }
			end
		end
	end
	return out
end

--- @param map comme fungus.plan, avec spawn facultatif ; items : liste de walls.plan
-- @return liste de tapis { x, y, r, cells = { {i, j} }, item, seed }
function mycelium.plan(map, items, safe, c)
	c = c or cfg()
	local candidates = {}
	for n, item in ipairs(items or {}) do
		if RANK[item.family] then
			-- ordre : les morts d'abord, puis un tirage stable tiré de la place
			local roll = (floor(item.x) * 7919 + floor(item.y) * 104729) % 65521
			candidates[#candidates + 1] = { item = item, order = RANK[item.family] * 65536 + roll, n = n }
		end
	end
	table.sort(candidates, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		return a.n < b.n
	end)
	local out, spacing, spawn = {}, c.spacing or 260, map.spawn
	for _, candidate in ipairs(candidates) do
		if #out >= (c.max or 60) then break end
		local item = candidate.item
		local x, y = center(item)
		local far = not (spawn and (spawn.x - x) ^ 2 + (spawn.y - y) ^ 2 < (c.spawnGap or 320) ^ 2)
		for _, other in ipairs(far and out or {}) do
			if (other.x - x) ^ 2 + (other.y - y) ^ 2 < spacing * spacing then far = false break end
		end
		if far and open(map, floor(x / map.tile) + 1, floor(y / map.tile) + 1) then
			for _, r in ipairs(c.radii or { 46, 38, 32 }) do
				if not safe_zone.contains(safe, x, y, safe_zone.MARGIN + r) then
					local cells = cellsOf(map, x, y, r)
					if #cells >= (c.minCells or 14) and dryLane(map, x, y, r, cells) then
						out[#out + 1] = { x = x, y = y, r = r, cells = cells, item = item,
							seed = floor(x) * 31 + floor(y) * 17 }
						break
					end
				end
			end
		end
	end
	return out
end

--- Les pixels d'un tapis : { x, y, ton, alpha, côté }. Des filaments partis du cœur, leurs
-- branches, un voile humide dessous et des perles aux nœuds. Rien hors des cases.
function mycelium.threads(carpet, tile, inside)
	local roll = dice(carpet.seed + 5)
	local out = {}
	local function put(x, y, tone, alpha, size)
		x, y = floor(x), floor(y)
		size = size or 1
		if inside(floor(x / tile) + 1, floor(y / tile) + 1)
			and inside(floor((x + size - 1) / tile) + 1, floor((y + size - 1) / tile) + 1) then
			out[#out + 1] = { x, y, tone, alpha, size }
		end
	end
	local r = carpet.r
	-- bord en lobes, jamais un cercle ni un carré
	local lobes, turn = 3 + floor(roll() * 3), roll() * TAU
	local function edge(a) return r * (0.86 + 0.14 * sin(a * lobes + turn)) end
	-- le voile : une tache aux bords effrangés, en deux épaisseurs
	for y = -r, r - 1, 3 do
		for x = -r, r - 1, 3 do
			local d = sqrt(x * x + y * y) / edge(math.atan2(y, x))
			if d < 1 and roll() < 1.15 - d * d then
				put(carpet.x + x, carpet.y + y, 'damp', d < 0.55 and 88 or 52, 3)
			end
		end
	end
	local function strand(x, y, heading, length, alpha, branch)
		for step = 1, length do
			heading = heading + (roll() - 0.5) * 0.8
			x, y = x + cos(heading), y + sin(heading)
			local dx, dy = x - carpet.x, y - carpet.y
			if dx * dx + dy * dy > edge(math.atan2(dy, dx)) ^ 2 then return end
			put(x + 1, y + 1, 'shadow', 120)
			put(x, y, 'thread', alpha)
			if branch and step % 9 == 0 then
				put(x - 1, y - 1, 'pearl', 235, 2)
				strand(x, y, heading + (roll() < 0.5 and -1.2 or 1.2), floor(length * 0.45), alpha - 45, false)
			end
		end
	end
	local arms = 11
	for k = 1, arms do
		strand(carpet.x, carpet.y, k * TAU / arms + (roll() - 0.5) * 0.5, floor(r * (1 + roll() * 0.25)), 205, true)
	end
	-- la toile : des ponts entre les bras
	for k = 1, 16 do
		local a, d = roll() * TAU, r * (0.3 + roll() * 0.55)
		strand(carpet.x + cos(a) * d, carpet.y + sin(a) * d, a + pi / 2, floor(8 + roll() * 12), 130, false)
	end
	return out
end

-- ---------------------------------------------------------------------------
-- Chargement
-- ---------------------------------------------------------------------------

function mycelium.clear()
	if layer then world_layer.detach(layer.renderer, layer.objects) end
	layer = nil
	for _, carpet in ipairs(state and state.list or {}) do
		if carpet.batch and carpet.batch.release then pcall(carpet.batch.release, carpet.batch) end
	end
	state = nil
end

function mycelium.load(map, items, safe)
	mycelium.clear()
	if cfg().enabled == false then return end
	local list = mycelium.plan(map, items, safe)
	state = { tile = map.tile, list = list, cells = {}, fx = {}, clock = 0, on = 0,
		step = 0, cooldown = 0 }
	for _, carpet in ipairs(list) do
		carpet.set = {}
		for _, cell in ipairs(carpet.cells) do
			carpet.set[key(cell[1], cell[2])] = true
			state.cells[key(cell[1], cell[2])] = carpet
		end
	end
	dlog(#list .. ' tapis qui écoutent')
end

--- Le tapis sous ce point, ou nil.
function mycelium.at(x, y)
	if not state then return nil end
	local carpet = state.cells[key(floor(x / state.tile) + 1, floor(y / state.tile) + 1)]
	if carpet and not (carpet.item and carpet.item.removed)
		and (x - carpet.x) ^ 2 + (y - carpet.y) ^ 2 <= carpet.r * carpet.r then return carpet end
	return nil
end

-- ---------------------------------------------------------------------------
-- L'oreille
-- ---------------------------------------------------------------------------

local function posture(player)
	local stand = try(player, 'getStandState')
	local states = actor and actor.POSITION_STATE
	return stand ~= nil and states ~= nil and (stand == states.CROUCH or stand == states.PRONE)
end

--- 'run', 'walk' ou nil (accroupi, à plat, immobile ou à pas feutrés : silence).
function mycelium.gait(player, speed)
	local c = cfg()
	if posture(player) then return nil end
	if speed >= (c.runSpeed or 60) then return 'run' end
	if speed >= (c.walkSpeed or 14) then return 'walk' end
	return nil
end

local function clearLine(ax, ay, bx, by)
	return require('scripts/zombie_anim').clearLine(ax, ay, bx, by)
end

--- Les infectés que ce pas peut alerter, du plus proche au plus loin.
local function neighbours(owner, px, py, gait)
	local c, found = cfg(), {}
	local reach = gait == 'run' and (c.hearRun or 220) or (c.hearWalk or 130)
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		-- seulement ceux qui ne savent pas où est le joueur ; les statues sont sourdes
		if npc and (z.senses or (z.dormant and (npc.__dsNest or z.group == 'lurker')))
			and not (npc.__dsDown or npc.dead or npc.IN_DEATH_QUEUE or npc._isValid == false) then
			local x, y = try(npc, 'getCenter')
			if x then
				local d = sqrt((x - px) ^ 2 + (y - py) ^ 2)
				-- à travers un mur, le filament porte moitié moins loin
				if d <= reach and (d <= reach * (c.muffle or 0.5) or clearLine(px, py, x, y)) then
					found[#found + 1] = { z = z, x = x, y = y, d = d }
				end
			end
		end
	end
	table.sort(found, function(a, b) return a.d < b.d end)
	return found
end

--- Fait entendre (px, py) à cet infecté. @return true s'il a réagi
local function tell(owner, z, px, py, gait)
	local npc, c = z.actor, cfg()
	local st = npc.__dsNest
	if st and z.dormant then -- endormi dans le décor : il s'agite (grogne, puis se lève)
		st.agite = min(1, (st.agite or 0) + (gait == 'run' and (c.stirRun or 1) or (c.stirWalk or 0.6)))
		return true
	end
	if z.dormant then -- rôdeur : il va voir, à la cadence des arrivées
		if gait ~= 'run' or not owner:admitLurker() then return false end
		owner:attendZombie(z)
		owner:investigate(z, px, py)
		return true
	end
	if z.elder then
		require('scripts/elders').heard(z, px, py)
		return true
	end
	if type(npc.onHearSound) ~= 'function' then return false end
	local types = noise and noise.SOUND_TYPES or {}
	local before = npc.__dsHeard
	npc:onHearSound(px, py, gait == 'run' and (c.hearRun or 220) or (c.hearWalk or 130),
		types.PERSON or 8, getPlayerActor and getPlayerActor() or nil)
	return npc.__dsHeard ~= before
end

local function sound(name, x, y, volume)
	local ok, audio = pcall(require, 'scripts/audio_director')
	if ok and audio.play then pcall(audio.play, name, x, y, nil, volume) end
end

--- Le chemin du frémissement : du pied du joueur à l'infecté, en zigzag doux.
local function path(ax, ay, bx, by, seed)
	local roll = dice(seed)
	local dx, dy = bx - ax, by - ay
	local d = max(1, sqrt(dx * dx + dy * dy))
	local nx, ny = -dy / d, dx / d
	local out, wave, phase = {}, 4 + roll() * 4, roll() * TAU
	for k = 0, floor(d) do
		local t = k / d
		local off = sin(t * d / 17 + phase) * wave * sin(t * pi) + (roll() - 0.5) * 1.6
		out[#out + 1] = { ax + dx * t + nx * off, ay + dy * t + ny * off }
	end
	return out
end

local function ripple(x, y, carpet, kind)
	local fx = state.fx
	if #fx > 12 then table.remove(fx, 1) end
	fx[#fx + 1] = { kind = kind, x = x, y = y, carpet = carpet, t = 0,
		life = kind == 'alert' and 0.8 or 0.45 }
end

--- Le bruit sur le tapis atteint ses voisins. @return combien ont réagi
function mycelium.alert(owner, px, py, gait, carpet)
	local c, woke = cfg(), 0
	for _, found in ipairs(neighbours(owner, px, py, gait)) do
		if woke >= (c.maxWoken or 3) then break end
		local ok, heard = pcall(tell, owner, found.z, px, py, gait)
		if not ok then
			dlog('écoute : ' .. tostring(heard))
		elseif heard then
			woke = woke + 1
			state.fx[#state.fx + 1] = { kind = 'run', t = 0, life = found.d / (c.pulseSpeed or 380) + 0.7,
				path = path(px, py, found.x, found.y, carpet.seed + woke * 977 + floor(state.clock * 10)) }
		end
	end
	ripple(px, py, carpet, 'alert')
	sound('ds_myc_alert', px, py)
	if woke > 0 then dlog(woke .. ' alerté(s), allure ' .. gait) end
	return woke
end

local function listen(owner, dt, player, px, py, speed)
	local c = cfg()
	local carpet = mycelium.at(px, py)
	local gait = carpet and mycelium.gait(player, speed) or nil
	state.cooldown = max(0, state.cooldown - dt)
	if not gait then
		state.on = max(0, state.on - dt * (c.forget or 1))
		state.step = 0
		return
	end
	state.step = state.step - dt
	if state.step <= 0 then -- chaque pas : un bruit mouillé et un frisson sous le pied
		state.step = gait == 'run' and 0.27 or 0.45
		ripple(px, py, carpet, 'step')
		sound('ds_myc_squelch_' .. math.random(1, 3), px, py, gait == 'run' and 1 or 0.75)
	end
	-- le premier pas avertit ; insister alerte
	state.on = state.on + dt * (gait == 'run' and (c.runWeight or 3) or 1)
	if state.on >= (c.grace or 0.6) and state.cooldown <= 0 and not safe_zone.calm(owner, px, py) then
		state.on, state.cooldown = 0, c.cooldown or 2.5
		mycelium.alert(owner, px, py, gait, carpet)
	end
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

-- au-dessus des petites pousses (fungus.FLOOR_PRIORITY), sous les grandes colonies et leurs morts
mycelium.PRIORITY = 2.525

mycelium.TONES = {
	damp = { 58, 66, 52 }, shadow = { 30, 28, 26 }, thread = { 196, 198, 170 }, pearl = { 226, 236, 196 },
}

local pixel

--- Peint un tapis à sa première apparition ; ne garde que les filaments et les perles.
local function bake(g, carpet)
	local set = carpet.set
	local points = mycelium.threads(carpet, state.tile, function(i, j) return set[key(i, j)] end)
	if not pixel then
		local data = love.image.newImageData(1, 1)
		data:setPixel(0, 0, 1, 1, 1, 1)
		pixel = g.newImage(data)
		pixel:setFilter('nearest', 'nearest')
	end
	local batch = g.newSpriteBatch(pixel, max(1, #points), 'static')
	local lit, pearls = {}, {}
	for _, p in ipairs(points) do
		if p[3] == 'thread' then lit[#lit + 1], lit[#lit + 2] = p[1], p[2]
		elseif p[3] == 'pearl' then pearls[#pearls + 1], pearls[#pearls + 2] = p[1], p[2] end
		local tone = mycelium.TONES[p[3]]
		batch:setColor(tone[1] / 255, tone[2] / 255, tone[3] / 255, p[4] / 255) -- SpriteBatch : 0-1
		batch:add(p[1], p[2], 0, p[5], p[5])
	end
	carpet.batch, carpet.lit, carpet.pearls = batch, lit, pearls
end

--- Les frissons et les frémissements en cours : des pixels clairs.
local function drawFx(g, fx)
	local u = fx.t / fx.life
	if fx.kind ~= 'run' and not fx.carpet.lit then return end
	if fx.kind == 'run' then
		local points = fx.path
		local head = fx.t * (cfg().pulseSpeed or 380)
		local fade = min(1, (fx.life - fx.t) / 0.4)
		for k = 1, min(#points, floor(head)) do
			local p, behind = points[k], head - k
			if behind < 26 then -- la bosse qui court
				local lit = 1 - behind / 26
				g.setColor(236, 246, 200, 255 * fade)
				g.rectangle('fill', floor(p[1]), floor(p[2]), lit > 0.55 and 3 or 2, lit > 0.55 and 3 or 2)
			elseif k % 5 ~= 0 then
				g.setColor(196, 198, 170, 150 * fade)
				g.rectangle('fill', floor(p[1]), floor(p[2]), 1, 1)
			end
		end
		return
	end
	-- un anneau qui parcourt les filaments du tapis
	local alert = fx.kind == 'alert'
	local reach = alert and fx.carpet.r * 2 or 22
	local radius = u * reach
	g.setColor(236, 246, 200, 255 * (1 - u * u))
	for _, points in ipairs({ fx.carpet.lit, fx.carpet.pearls }) do
		for k = 1, #points, 2 do
			local x, y = points[k], points[k + 1]
			if abs(sqrt((x - fx.x) ^ 2 + (y - fx.y) ^ 2) - radius) < (alert and 4 or 2.5) then
				g.rectangle('fill', x, y - (alert and 1 or 0), 1, alert and 2 or 1)
			end
		end
	end
end

--- @param part 'carpet' | 'fx' | nil (les deux)
function mycelium.draw(g, part)
	if not state or not mycelium.enabled() then return end
	g = g or love.graphics
	local x0, y0, x1, y1 = view_cull.rect(64)
	local shader = g.getShader and g.getShader()
	if shader then g.setShader() end
	for _, carpet in ipairs(part ~= 'fx' and state.list or {}) do
		if carpet.x > x0 and carpet.x < x1 and carpet.y > y0 and carpet.y < y1
			and not (carpet.item and carpet.item.removed) then
			if not carpet.batch then bake(g, carpet) end
			g.setColor(255, 255, 255, 255)
			g.draw(carpet.batch, 0, 0)
			-- une lueur passe de perle en perle : il est vivant
			local pearls = carpet.pearls
			for k = 1, #pearls, 2 do
				local x, y = pearls[k], pearls[k + 1]
				local beat = sin(state.clock * 2.2 - sqrt((x - carpet.x) ^ 2 + (y - carpet.y) ^ 2) / 9)
				if beat > 0.8 then
					g.setColor(248, 255, 220, 255 * (beat - 0.8) * 5)
					g.rectangle('fill', x, y, 2, 2)
				end
			end
		end
	end
	for _, fx in ipairs(part ~= 'carpet' and state.fx or {}) do drawFx(g, fx) end
	g.setColor(255, 255, 255, 255)
	if shader then g.setShader(shader) end
end

local function attach()
	local target = priorityRenderer
	if not (target and target.add and target.remove) then return end
	if layer and layer.renderer == target then
		if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[layer.objects[1]] ~= nil then return end
		world_layer.detach(target, layer.objects)
	end
	layer = { renderer = target,
		objects = world_layer.attach(target, { { mycelium.PRIORITY, 'carpet' }, { world_layer.FLOOR, 'fx' } },
			function(part) mycelium.draw(nil, part) end) }
end

-- ---------------------------------------------------------------------------
-- Cycle
-- ---------------------------------------------------------------------------

local function step(owner, dt)
	state.clock = state.clock + dt
	for i = #state.fx, 1, -1 do
		local fx = state.fx[i]
		fx.t = fx.t + dt
		if fx.t >= fx.life then table.remove(state.fx, i) end
	end
	attach()
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py
	if player and owner.getPlayerPos then px, py = owner:getPlayerPos() end
	local speed = px and state.px and sqrt((px - state.px) ^ 2 + (py - state.py) ^ 2) / dt or 0
	if speed > 600 then speed = 0 end -- déplacement par script
	state.px, state.py = px, py
	if px and not (owner.playerDead or owner.sheltered) then listen(owner, dt, player, px, py, speed) end
end

function mycelium.update(owner, dt)
	if not state or state.failed or not dt or dt <= 0 then return end
	if not (owner.features and owner.features.zombie) or not mycelium.enabled() then return end
	local ok, err = pcall(step, owner, dt)
	if not ok then
		state.failed = true
		dlog('ERREUR, abandonné : ' .. tostring(err))
	end
end

--- Essais.
function mycelium.getState() return state end

return mycelium
