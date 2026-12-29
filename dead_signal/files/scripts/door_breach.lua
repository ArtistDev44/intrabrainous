-- DEAD SIGNAL — porte brisée par un zombie (scripts/barricade.lua décide, ce module montre).
--
-- QUAND : la porte ne peut pas s'ouvrir pour lui. Battant déjà ouvert, tourné vers lui, qui lui
-- barre le passage (le jeu la refermerait ; un zombie n'a pas ce geste) ; porte fermée dont le
-- sens d'ouverture donne de son côté ; enfoncement du jeu resté sans effet. Elle est alors
-- retirée (door:remove, comme goon.bashDoor au troisième enfoncement : pas, vue, balles et
-- chemins libres), ses morceaux volent puis restent au sol.
--
-- AVANT : à chaque coup le battant cède d'un coup sec puis rebondit (door:getDrawPosition,
-- door.lua:1382, enveloppé le temps de la secousse), se fend par trois paliers (aux deux derniers
-- avec l'image « abîmée » du jeu, door.BREAK_MAP) et crache des éclats.
--
-- IMAGES : tout vient de l'image de CETTE porte, découpée à l'exécution dans l'atlas du jeu
-- (aucune image copiée) : moignons au cadre, planches aux bouts arrachés, éclats. Les portes en
-- bois lancent en plus les débris du jeu (door:makeGibs). Sans image (tests), ceux de ds_doors.
-- Restes au sol sous les personnages, fissures et vols au niveau des portes : tout est dans
-- l'image que le jeu éclaire ensuite (lumières, champ de vision, noir).
--
-- SAUVEGARDE : les portes brisées sont notées dans la sauvegarde du jeu (clé KEY, comme
-- scripts/base_save.lua) et retirées à nouveau au chargement.
local log = require('scripts/log')
local view_cull = require('scripts/view_cull')
local broken_doors = require('scripts/broken_doors')

local door_breach = {}

door_breach.KEY = 'ds_breached_doors'
door_breach.FLIGHT = 0.42        -- s : vol des morceaux
door_breach.DUST = 1.3           -- s : la poussière retombe
door_breach.DEBRIS_PRIORITY = 2.6 -- sur les sols, sous les murs et personnages
door_breach.FX_PRIORITY = 30.5   -- juste au-dessus des portes (door.depth 30), sous les torses (45,4)
door_breach.QUAKE_RANGE = 320    -- px : au-delà, l'écran ne bouge plus

-- trait, ombre, corps, reflet, cassure (tools/generate_broken_doors.py)
local TONES = {
	wood = { { 43, 28, 41 }, { 125, 66, 35 }, { 180, 141, 83 }, { 210, 171, 112 }, { 240, 216, 168 } },
	office = { { 14, 13, 17 }, { 66, 73, 90 }, { 106, 114, 121 }, { 143, 148, 156 }, { 217, 212, 196 } },
	metal = { { 43, 28, 41 }, { 71, 85, 87 }, { 100, 152, 152 }, { 148, 196, 195 }, { 220, 238, 237 } },
}

-- Fissures dans le repère du battant (x le long, de -24 à 24 ; y en travers, de -4 à 4).
-- Chaque palier ajoute les siennes.
door_breach.CRACKS = {
	{ { -5, -4, -3, -1, -6, 1, -4, 4 }, { 10, -4, 9, -2, 11, 0 } },
	{ { 9, -4, 11, -2, 8, 0, 12, 2, 10, 4 }, { -5, 0, 0, -1, 3, 1 },
		{ -16, 0, -10, -1, -5, 0 } },
	{ { -17, -4, -14, -1, -18, 1, -15, 4 }, { 3, -4, 1, -1, 5, 1, 2, 4 }, { 12, 2, 18, 0, 22, 1 },
		{ 3, 1, 10, 0, 17, -1, 22, -1 } },
}

local state
local function fresh()
	return { time = 0, debris = {}, chips = {}, dust = {}, cracks = {}, shakes = {},
		broken = {}, world = nil }
end
state = fresh()

local rand = math.random

local function dlog(msg) pcall(log.write, 'porte brisée : ' .. tostring(msg)) end

-- ---------------------------------------------------------------------------
-- Géométrie et règles (pures)
-- ---------------------------------------------------------------------------

--- La porte s'ouvre-t-elle vers ce point ? Sens propre de la porte : openRotation
-- par rapport à closedRotation (le même que les restes de scripts/broken_doors.lua).
function door_breach.opensToward(door, x, y)
	local open, closed = tonumber(door.openRotation), tonumber(door.closedRotation)
	if not (open and closed) then return false end
	local swing = math.sin(math.rad(open - closed))
	if math.abs(swing) < 0.5 then return false end
	local angle = math.rad(closed)
	local side = (x - door.x) * -math.sin(angle) + (y - door.y) * math.cos(angle)
	return side * swing > 0
end

--- Milieu du panneau. Porte de garage : (x, y) est le coin du cadre, à une demi-largeur près.
function door_breach.middle(door)
	if door.class == 'door_garage' and type(door.getCenter) == 'function' then
		local x, y = door:getCenter()
		if tonumber(x) and tonumber(y) then return x, y end
	end
	return door.x, door.y
end

--- Porte d'histoire qu'on ne détruit jamais : une cinématique ou un objectif s'en sert, nommée,
-- ou liée à un dialogue. L'éditeur du jeu numérote les autres : door_u_12, keycard_door_u_3...
function door_breach.protected(mapID, door)
	if door.interactDialogue then return true end
	local id = door.id
	if type(id) ~= 'string' then return false end
	return broken_doors.isKept(mapID, id) or not id:find('^[%a_]*door[%a_]*_u_%d+$')
end

local function segmentDistance(px, py, ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	local length = dx * dx + dy * dy
	local t = length > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / length)) or 0
	return math.sqrt((px - ax - dx * t) ^ 2 + (py - ay - dy * t) ^ 2)
end

--- Le battant est-il entre (x, y) et son but (tx, ty), à moins de `range` px devant lui ?
function door_breach.inTheWay(door, x, y, tx, ty, range)
	local angle, half = door.body:getAngle(), (door.width or 48) / 2
	local ux, uy = math.cos(angle) * half, math.sin(angle) * half
	local ax, ay, bx, by = door.x - ux, door.y - uy, door.x + ux, door.y + uy
	local dx, dy = tx - x, ty - y
	local far = math.sqrt(dx * dx + dy * dy)
	if far < 1 then return false end
	local reach = math.min(range, far)
	local ex, ey = x + dx / far * reach, y + dy / far * reach
	local function cross(ox, oy, px, py, qx, qy) return (px - ox) * (qy - oy) - (py - oy) * (qx - ox) end
	if cross(x, y, ex, ey, ax, ay) * cross(x, y, ex, ey, bx, by) < 0
		and cross(ax, ay, bx, by, x, y) * cross(ax, ay, bx, by, ex, ey) < 0 then return true end
	-- un corps a une épaisseur : 12 px de part et d'autre de sa ligne (hors du point de départ)
	local mx, my = x + dx / far * reach * 0.6, y + dy / far * reach * 0.6
	return segmentDistance(mx, my, ax, ay, bx, by) <= 12 or segmentDistance(ex, ey, ax, ay, bx, by) <= 12
end

local function material(door)
	local quad = tostring(door.quad or ''):lower()
	return quad:find('office', 1, true) and 'office' or quad:find('metal', 1, true) and 'metal' or 'wood'
end

-- ---------------------------------------------------------------------------
-- L'image de la porte
-- ---------------------------------------------------------------------------

--- Cadre de l'image `name` dans son atlas : texture, x, y, w, h ; nil si le jeu ne l'a pas.
local function art(name)
	local ok, texture, x, y, w, h = pcall(function()
		local q = quadLoader.allQuads[name]
		return q.texture, q.quad:getViewport()
	end)
	if ok and texture and w then return texture, x, y, w, h end
end

local cache = {}

--- Morceau (u, v, len, high) de l'image `name` : un Quad, gardé.
local function slice(name, u, v, len, high)
	-- clé en nombre : une clé en texte par ligne et par image faisait des centaines d'allocations
	local byName = cache[name]
	if not byName then byName = {} cache[name] = byName end
	local key = ((u * 4096 + v) * 4096 + len) * 64 + high
	local known = byName[key]
	if known == nil then
		local texture, x, y = art(name)
		if not texture then return nil end
		known = { texture, love.graphics.newQuad(x + u, y + v, len, high, texture:getDimensions()) }
		byName[key] = known
	end
	return known[1], known[2]
end

--- Découpe le battant : deux moignons qui restent au cadre, des planches aux bouts arrachés.
-- Chaque ligne de l'image est coupée à un endroit différent : une cassure en dents de scie.
-- @return liste de { rows = { {u, v, len} }, u = centre, v = centre, stump = bool }
function door_breach.pieces(w, h, roll)
	local function jag(cut, v)
		if cut <= 0 or cut >= w then return math.max(0, math.min(w, cut)) end
		local n = (roll + cut * 31 + v * 17 + cut * v * 7) % 7
		return math.max(0, math.min(w, cut + n - 3))
	end
	local cuts = { 0, math.floor(w * 0.11), math.floor(w * 0.37) + roll % 3,
		math.floor(w * 0.62) - roll % 4, math.floor(w * 0.88), w }
	local mid = math.floor(h / 2)
	local out = {}
	local function piece(i, v0, v1, stump)
		local p, lo, hi = { rows = {}, stump = stump }, w, 0
		for v = v0, v1 - 1 do
			local u0, u1 = jag(cuts[i], v), jag(cuts[i + 1], v)
			if u1 > u0 then
				p.rows[#p.rows + 1] = { u0, v, u1 - u0 }
				lo, hi = math.min(lo, u0), math.max(hi, u1)
			end
		end
		if #p.rows == 0 then return end
		p.u, p.v = (lo + hi) / 2, (v0 + v1) / 2
		out[#out + 1] = p
	end
	piece(1, 0, h, true)
	piece(2, 0, h)
	piece(3, 0, mid) -- la planche du milieu se fend en long
	piece(3, mid, h)
	piece(4, 0, h)
	piece(5, 0, h, true)
	return out
end

local function drawRows(g, name, rows, cu, cv)
	for _, r in ipairs(rows) do
		local texture, quad = slice(name, r[1], r[2], r[3], 1)
		if texture then g.draw(texture, quad, r[1] - cu, r[2] - cv) end
	end
end

-- ---------------------------------------------------------------------------
-- Secousse et dégâts
-- ---------------------------------------------------------------------------

local function unshake(door)
	local s = state.shakes[door]
	if not s then return end
	state.shakes[door] = nil
	if door.getDrawPosition == s.wrapper then
		door.getDrawPosition = s.own -- nil : celle de la classe revient
		if door.body and door.queueSpriteUpdate then pcall(door.queueSpriteUpdate, door) end
	end
end

--- Plus personne ne frappe : la porte s'immobilise (les fissures restent).
function door_breach.calm(door) unshake(door) end

--- Le battant tremble `seconds`, de `power` px, dans le sens du coup (nx, ny).
function door_breach.shake(door, nx, ny, power, seconds)
	local s = state.shakes[door]
	if not s then
		local original = door.getDrawPosition
		if type(original) ~= 'function' then return end
		s = { own = rawget(door, 'getDrawPosition') }
		s.wrapper = function(self, ...)
			local x, y, a, b, c = original(self, ...)
			return x + (s.x or 0), y + (s.y or 0), a, b, c
		end
		door.getDrawPosition = s.wrapper
		state.shakes[door] = s
	end
	s.nx, s.ny, s.power, s.length, s.ends = nx, ny, power, seconds, state.time + seconds
end

local DUST_TONES = { wood = { 148, 128, 104 }, office = { 132, 134, 140 }, metal = { 128, 140, 142 } }

local function puff(x, y, nx, ny, count, speed, mat)
	for _ = 1, count do
		local a = math.atan2(ny, nx) + (rand() - 0.5) * 2.2
		local v = speed * (0.3 + rand() * 0.7)
		state.dust[#state.dust + 1] = { x = x + (rand() - 0.5) * 24, y = y + (rand() - 0.5) * 10,
			vx = math.cos(a) * v, vy = math.sin(a) * v, born = state.time, material = mat,
			life = door_breach.DUST * (0.5 + rand() * 0.5), size = 2 + rand() * 2 }
	end
end

--- Éclats arrachés au battant : de petits morceaux de son image.
local function chips(x, y, nx, ny, count, speed, mat, name)
	local _, _, _, w, h = art(name)
	for _ = 1, count do
		local a = math.atan2(ny, nx) + (rand() - 0.5) * 1.8
		local along = (rand() - 0.5) * 40
		local length = 2 + rand(0, 3)
		state.chips[#state.chips + 1] = { x = x - ny * along + nx * 5, y = y + nx * along + ny * 5,
			dx = math.cos(a) * speed * (0.3 + rand()), dy = math.sin(a) * speed * (0.3 + rand()),
			born = state.time, angle = rand() * 6.3, spin = (rand() - 0.5) * 16,
			length = length, tone = 3 + rand(0, 2), material = mat, name = name,
			u = w and rand(2, math.max(2, w - 8)), v = h and rand(1, math.max(1, h - 3)) }
	end
	while #state.chips > 220 do table.remove(state.chips, 1) end
end

--- Aux deux derniers paliers, le battant prend l'image abîmée que le jeu a pour lui.
local function bruise(door)
	local map = door.BREAK_MAP
	local damaged = map and map[door.quad]
	if not damaged or type(door.setQuad) ~= 'function' or not art(damaged) then return end
	local ok, err = pcall(function()
		door.__dsIntactQuad = door.quad
		door:setQuad(damaged)
		if door.queueSpriteUpdate then door:queueSpriteUpdate() end
	end)
	if not ok then dlog('image abîmée : ' .. tostring(err)) end
end

--- Un coup porte. `ratio` = résistance restante (1 intacte), (nx, ny) vers l'autre côté.
-- @return vrai si la porte vient de se fendre d'un palier de plus
function door_breach.hit(door, ratio, nx, ny, heavy)
	local crack = state.cracks[door] or { stage = 0 }
	state.cracks[door] = crack
	local stage = math.max(0, math.min(3, math.floor((1 - ratio) * 4)))
	local split = stage > crack.stage
	crack.stage = math.max(crack.stage, stage)
	if split and stage >= 2 and not door.__dsIntactQuad then bruise(door) end
	door_breach.shake(door, nx, ny, heavy and 4 or 2.2, heavy and 0.36 or 0.22)
	-- les éclats sautent de l'autre côté, la poussière tombe du cadre des deux
	local mat, x, y = material(door), door_breach.middle(door)
	if split or heavy then
		chips(x, y, nx, ny, split and 6 or 3, 16, mat, door.__dsIntactQuad or door.quad)
		puff(x, y, -nx, -ny, 4, 14, mat)
	else
		puff(x, y, -nx, -ny, 2, 9, mat)
	end
	return split
end

-- ---------------------------------------------------------------------------
-- Rupture
-- ---------------------------------------------------------------------------

local function relight(door, x, y)
	if not shadowMapping then return end
	local size = door.width or 48
	pcall(shadowMapping.makeLightsRender, shadowMapping, x - size / 2, y - size / 2, size, size)
end

--- Morceaux qui partent de la porte (x, y, angle) vers `side` (normale du panneau).
local function scatter(entry, fly)
	local roll = broken_doors.hash(tostring(entry.id) .. ':' .. math.floor(entry.x) .. ':' .. math.floor(entry.y))
	local ux, uy = math.cos(entry.angle), math.sin(entry.angle)
	local nx, ny = -uy * entry.side, ux * entry.side
	local _, _, _, w, h = art(entry.quad)
	if w then
		for i, p in ipairs(door_breach.pieces(w, h, roll)) do
			local along = p.u - w / 2
			local s = { name = entry.quad, rows = p.rows, cu = p.u, cv = p.v, stump = p.stump,
				fromX = entry.x + ux * along - uy * (p.v - h / 2),
				fromY = entry.y + uy * along + ux * (p.v - h / 2), angle = entry.angle }
			if p.stump then
				s.x, s.y, s.spin, s.born = s.fromX, s.fromY, 0, -100
			else
				local far = 12 + (roll + i * 37) % 26
				local drift = ((roll + i * 53) % 21) - 10
				s.x = s.fromX + nx * far + ux * drift
				s.y = s.fromY + ny * far + uy * drift
				s.angle = entry.angle + (((roll + i * 29) % 25) - 12) / 10
				s.spin = (i % 2 == 0 and 1 or -1) * (1.2 + (roll + i) % 3 * 0.6)
				s.born = fly and state.time or -100
			end
			state.debris[#state.debris + 1] = s
		end
		return
	end
	local sprites = broken_doors.sprites({ { x = entry.x, y = entry.y, angle = entry.angle,
		side = entry.side, material = entry.material, variant = 2 + roll % 2, roll = roll } })
	for i, s in ipairs(sprites) do
		local jamb = s.name:find('_jamb', 1, true) ~= nil
		s.born = fly and not jamb and state.time or -100
		s.fromX, s.fromY = entry.x + ((i % 3) - 1) * 12 * ux, entry.y + ((i % 3) - 1) * 12 * uy
		s.spin = (i % 2 == 0 and 1 or -1) * (1.4 + (roll + i) % 3 * 0.5)
		state.debris[#state.debris + 1] = s
	end
end

--- Retire la porte du monde. @return vrai si elle est partie
local function remove(door)
	unshake(door)
	state.cracks[door] = nil
	local x, y = door.x, door.y
	if door.lockpicker and door.resetLockpicker then pcall(door.resetLockpicker, door, door.lockpicker) end
	local ok, err = pcall(door.remove, door)
	if not ok then
		dlog('retrait impossible : ' .. tostring(err))
		-- à moitié retirée (plus de corps) : le jeu ne pourrait plus l'enfoncer
		if door.body and not (door.isValid and door:isValid() == false) then return false end
	end
	relight(door, x, y)
	return true
end

--- La porte vole en éclats, poussée vers `side` (1 ou -1, normale du panneau).
function door_breach.smash(door, side)
	if type(door.remove) ~= 'function' or not door.body then return false end
	local entry = { id = door.id, x = door.x, y = door.y, angle = door.body:getAngle(),
		side = side, material = material(door), quad = door.__dsIntactQuad or door.quad }
	-- les débris du jeu lui-même (door.makeGibs, 445) : en bois, comme eux
	if entry.material == 'wood' and door.makeGibs then pcall(door.makeGibs, door) end
	if not remove(door) then return false end
	if type(entry.id) == 'string' then state.broken[entry.id] = entry end
	scatter(entry, true)
	local nx, ny = -math.sin(entry.angle) * side, math.cos(entry.angle) * side
	chips(entry.x, entry.y, nx, ny, 22, 38, entry.material, entry.quad)
	puff(entry.x, entry.y, nx, ny, 16, 46, entry.material)
	puff(entry.x, entry.y, -nx, -ny, 5, 18, entry.material)
	return true
end

-- ---------------------------------------------------------------------------
-- Boucle et dessin (coordonnées monde)
-- ---------------------------------------------------------------------------

function door_breach.update(dt)
	state.time = state.time + dt
	local now = state.time
	for door, s in pairs(state.shakes) do
		if now >= s.ends or not door.body or (door.isValid and door:isValid() == false) then
			unshake(door)
		else
			-- cède d'un coup dans le sens du choc, rebondit, s'amortit
			local t = s.length - (s.ends - now)
			local wave = s.power * math.exp(-t * 13) * math.cos(t * 42)
			s.x, s.y = math.floor(s.nx * wave + 0.5), math.floor(s.ny * wave + 0.5)
			if door.queueSpriteUpdate then pcall(door.queueSpriteUpdate, door) end
		end
	end
	for i = #state.dust, 1, -1 do
		local d = state.dust[i]
		if now - d.born >= d.life then table.remove(state.dust, i) end
	end
end

local function ease(t) return 1 - (1 - t) * (1 - t) end

local function color(g, c, alpha) g.setColor(c[1], c[2], c[3], alpha or 255) end

local function progress(born)
	return math.max(0, math.min(1, (state.time - born) / door_breach.FLIGHT))
end

--- Éclats en vol (flying) ou retombés : en vol au niveau des portes, ensuite au sol.
local function drawChips(g, flying)
	local x0, y0, x1, y1 = view_cull.rect(96) -- un éclat vole à moins de 64 px de son départ
	for _, c in ipairs(state.chips) do
		local t = progress(c.born)
		if (t < 1) == flying and c.x > x0 and c.x < x1 and c.y > y0 and c.y < y1 then
			local k = ease(t)
			g.push()
			g.translate(math.floor(c.x + c.dx * k), math.floor(c.y + c.dy * k))
			g.rotate(c.angle + c.spin * k)
			local texture, quad
			if c.u then texture, quad = slice(c.name, c.u, c.v, c.length, 2) end
			if texture then
				g.setColor(255, 255, 255, 255)
				g.draw(texture, quad, -c.length / 2, -1)
			else
				local tones = TONES[c.material]
				color(g, tones[1]) g.rectangle('fill', -c.length / 2, 0, c.length, 2)
				color(g, tones[c.tone]) g.rectangle('fill', -c.length / 2, -1, c.length, 1)
			end
			g.pop()
		end
	end
end

local function drawPieces(g, quads, flying)
	-- les restes s'accumulent avec les portes brisées : ceux de l'écran seulement (un morceau
	-- s'arrête à moins de 64 px de sa porte)
	local x0, y0, x1, y1 = view_cull.rect(128)
	for _, s in ipairs(state.debris) do
		local t = progress(s.born)
		if (t < 1) == flying and s.x > x0 and s.x < x1 and s.y > y0 and s.y < y1 then
			local k = ease(t)
			local lift = 1 + 0.3 * math.sin(t * math.pi) -- il passe en l'air : plus grand
			local x, y = s.fromX + (s.x - s.fromX) * k, s.fromY + (s.y - s.fromY) * k
			local angle = s.angle + s.spin * (1 - k)
			g.setColor(255, 255, 255, 255)
			if s.rows then
				g.push()
				g.translate(x, y)
				g.rotate(angle)
				g.scale(lift, lift)
				drawRows(g, s.name, s.rows, s.cu, s.cv)
				g.pop()
			else
				local q = quads and quads[s.name]
				if q and q.quad and q.texture then
					local _, _, w, h = q.quad:getViewport()
					g.draw(q.texture, q.quad, x, y, angle, lift, lift * s.flip, s.ox or w / 2, h / 2)
				end
			end
		end
	end
end

--- Restes au sol. Sous les personnages.
function door_breach.drawDebris(g, quads)
	drawPieces(g, quads, false)
	drawChips(g, false)
	g.setColor(255, 255, 255, 255)
end

local function drawCracks(g, door, stage)
	local tones = TONES[material(door)]
	local s = state.shakes[door]
	g.push()
	local x, y = door_breach.middle(door)
	g.translate(math.floor(x + (s and s.x or 0) + 0.5), math.floor(y + (s and s.y or 0) + 0.5))
	g.rotate(door.body:getAngle())
	-- avec l'image abîmée du jeu, elle montre déjà le gros des dégâts : un seul jeu de traits
	local metal = material(door) == 'metal' -- le métal se cabosse, il n'éclate pas
	local worn = door.__dsIntactQuad ~= nil
	for level = 1, worn and 1 or metal and math.min(stage, 2) or stage do
		for _, line in ipairs(door_breach.CRACKS[level]) do
			for i = 1, #line - 3, 2 do
				local x1, y1, x2, y2 = line[i], line[i + 1], line[i + 2], line[i + 3]
				local n = math.max(math.abs(x2 - x1), math.abs(y2 - y1), 1)
				for j = 0, n do
					local x = math.floor(x1 + (x2 - x1) * j / n + 0.5)
					local y = math.max(-3, math.min(2, math.floor(y1 + (y2 - y1) * j / n + 0.5)))
					color(g, tones[1]) g.rectangle('fill', x, y, 1, 1)
					if not (worn or metal) then color(g, tones[5], 90) g.rectangle('fill', x + 1, y, 1, 1) end
				end
			end
		end
	end
	if stage >= 3 and not metal then -- un jour s'ouvre au milieu, bordé de matière à vif
		color(g, tones[5], 170) g.rectangle('fill', -1, -3, 5, 6)
		color(g, tones[1]) g.rectangle('fill', 0, -3, 3, 2)
		g.rectangle('fill', 1, -1, 3, 2)
		g.rectangle('fill', 0, 1, 2, 2)
	end
	g.pop()
end

--- Fissures, morceaux en vol et poussière.
function door_breach.drawEffects(g, quads)
	local now = state.time
	local x0, y0, x1, y1 = view_cull.rect(64)
	for door, crack in pairs(state.cracks) do
		if crack.stage > 0 and door.x > x0 and door.x < x1 and door.y > y0 and door.y < y1 and door.body and (not door.isValid or door:isValid()) then
			drawCracks(g, door, crack.stage)
		end
	end
	drawPieces(g, quads, true)
	drawChips(g, true)
	for _, d in ipairs(state.dust) do
		local t = (now - d.born) / d.life
		if t >= 0 and t < 1 then
			local k = ease(t)
			local size = math.floor(d.size * (0.8 + 1.2 * k))
			local x, y = math.floor(d.x + d.vx * k - size / 2), math.floor(d.y + d.vy * k - size / 2)
			local c = DUST_TONES[d.material] or DUST_TONES.wood
			color(g, c, 65 * (1 - t))
			-- un pâté en croix, plutôt qu'un carré
			g.rectangle('fill', x + 1, y, size, size + 2)
			g.rectangle('fill', x, y + 1, 1, size)
			g.rectangle('fill', x + size + 1, y + 1, 1, size)
		end
	end
	g.setColor(255, 255, 255, 255)
end

--- Petite secousse d'écran selon la distance au joueur (px, py) : scripts/feedback.lua.
function door_breach.quake(x, y, px, py, force, time)
	local feedback = package.loaded['scripts/feedback']
	if not (feedback and feedback.jolt and px and x) then return end
	local felt = feedback.forceAt(math.sqrt((x - px) ^ 2 + (y - py) ^ 2),
		{ shakeRange = door_breach.QUAKE_RANGE, shakeForce = force })
	if felt > 0.3 then feedback.jolt(felt, time) end
end

local objects, renderer, failed

local function guarded(draw)
	return { draw = function()
		if failed then return end
		local g = love.graphics
		local shader = g.getShader()
		if shader then g.setShader() end
		g.push()
		local ok, err = pcall(draw, g)
		g.pop()
		g.setColor(255, 255, 255, 255)
		if shader then g.setShader(shader) end
		if not ok then failed = true dlog('dessin impossible : ' .. tostring(err)) end
	end }
end

--- À chaque image : pose les deux couches (world:reset peut vider le priorityRenderer).
function door_breach.draw()
	if failed or not (next(state.debris) or next(state.chips) or next(state.dust) or next(state.cracks)) then
		return false
	end
	local target = priorityRenderer
	if not (target and target.add and target.remove) then return false end
	objects = objects or {
		{ guarded(function(g) door_breach.drawDebris(g, quadLoader.allQuads) end),
			door_breach.DEBRIS_PRIORITY },
		{ guarded(function(g) door_breach.drawEffects(g, quadLoader.allQuads) end),
			door_breach.FX_PRIORITY },
	}
	for _, o in ipairs(objects) do
		if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[o[1]] == nil then
			local ok, err = pcall(target.add, target, o[1], o[2])
			if not ok then failed = true dlog('priorityRenderer : ' .. tostring(err)) return false end
		end
	end
	renderer = target
	return true
end

-- ---------------------------------------------------------------------------
-- Cycle de vie et sauvegarde
-- ---------------------------------------------------------------------------

local pending
local hooked = false

--- Changement de carte, fin de partie : rien ne reste. Idempotent.
function door_breach.restore()
	for door in pairs(state.shakes) do pcall(unshake, door) end
	if renderer and objects then
		for _, o in ipairs(objects) do pcall(renderer.remove, renderer, o[1]) end
	end
	objects, renderer, failed = nil, nil, nil
	state, cache = fresh(), {}
end

--- Une seule fois par lancement : hook.add empile sans remplacer.
function door_breach.install(mapOf)
	if hooked or not (hook and hook.add) then return false end
	hook.add('saveGame', door_breach.KEY, function(saveTable)
		local ok, err = pcall(function()
			local list = {}
			for _, e in pairs(state.broken) do
				list[#list + 1] = { id = e.id, x = e.x, y = e.y, angle = e.angle, side = e.side,
					material = e.material, quad = e.quad }
			end
			saveTable[door_breach.KEY] = #list > 0 and { map = mapOf(), doors = list } or nil
		end)
		if not ok then saveTable[door_breach.KEY] = nil dlog('sauvegarde : ' .. tostring(err)) end
	end)
	hooked = true
	return true
end

function door_breach.stash(saveData)
	local data = saveData and saveData[door_breach.KEY]
	pending = type(data) == 'table' and data or nil
end

function door_breach.forget() pending = nil end

--- Au chargement d'une sauvegarde : les portes brisées le restent.
-- @return nombre de portes retirées
function door_breach.apply(world, mapID)
	local data = pending
	pending = nil
	if not (data and data.map == mapID and world and world.getObjects) then return 0 end
	local count = 0
	local ok, err = pcall(function()
		local wanted = {}
		for _, e in ipairs(data.doors or {}) do
			wanted[e.id] = e
			state.broken[e.id] = e
			scatter(e, false)
		end
		local list = world:getObjects()
		for i = #list, 1, -1 do
			local door = list[i]
			if door and door.DOOR ~= false and wanted[door.id] and remove(door) then count = count + 1 end
		end
	end)
	if not ok then dlog('chargement : ' .. tostring(err)) end
	return count
end

function door_breach.getState() return state end

return door_breach
