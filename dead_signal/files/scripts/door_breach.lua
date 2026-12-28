-- DEAD SIGNAL — porte brisée par un zombie (scripts/barricade.lua décide, ce module montre).
--
-- QUAND : la porte ne peut pas s'ouvrir pour lui. Battant déjà ouvert, tourné vers lui, qui lui
-- barre le passage (le jeu la refermerait ; un zombie n'a pas ce geste) ; porte fermée dont le
-- sens d'ouverture donne de son côté ; enfoncement du jeu resté sans effet. Elle est alors
-- retirée (door:remove, comme goon.bashDoor au troisième enfoncement : pas, vue, balles et
-- chemins libres), ses morceaux volent puis restent au sol.
--
-- AVANT : le battant tremble (door:getDrawPosition, door.lua:1382, enveloppé le temps de la
-- secousse), se fend par trois paliers et crache des éclats à chaque coup. L'élan et le recul
-- du corps sont ceux du martelage (scripts/zombie_anim.lua).
--
-- IMAGES : les morceaux sont ceux de ds_doors (tools/generate_broken_doors.py) ; fissures,
-- éclats et poussière sont tracés ici. Rien n'est tiré des images du jeu.
--
-- SAUVEGARDE : les portes brisées sont notées dans la sauvegarde du jeu (clé KEY, comme
-- scripts/base_save.lua) et retirées à nouveau au chargement.
local log = require('scripts/log')
local broken_doors = require('scripts/broken_doors')

local door_breach = {}

door_breach.KEY = 'ds_breached_doors'
door_breach.FLIGHT = 0.42        -- s : vol des morceaux
door_breach.DUST = 1.3           -- s : la poussière retombe
door_breach.DEBRIS_PRIORITY = 2.6 -- sur les sols, sous les murs et personnages
door_breach.FX_OFFSET = 5.45     -- au-dessus des planches, sous le noir (+5.5)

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

--- Porte d'histoire qu'on ne détruit jamais : ouverte ou fermée par une cinématique,
-- nommée, ou liée à un dialogue.
function door_breach.protected(mapID, door)
	if door.interactDialogue then return true end
	local id = door.id
	if type(id) ~= 'string' then return false end
	return broken_doors.KEEP[mapID] == id or not id:find('^door_u_%d+$')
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

local function puff(x, y, nx, ny, count, speed)
	for _ = 1, count do
		local a = math.atan2(ny, nx) + (rand() - 0.5) * 2.2
		local v = speed * (0.3 + rand() * 0.7)
		state.dust[#state.dust + 1] = { x = x + (rand() - 0.5) * 20, y = y + (rand() - 0.5) * 8,
			vx = math.cos(a) * v, vy = math.sin(a) * v, born = state.time,
			life = door_breach.DUST * (0.5 + rand() * 0.5), size = 3 + rand() * 4 }
	end
end

local function chips(x, y, nx, ny, count, speed, mat)
	for _ = 1, count do
		local a = math.atan2(ny, nx) + (rand() - 0.5) * 1.8
		-- partis de l'autre face, le long du battant (±20 px)
		local along = (rand() - 0.5) * 40
		state.chips[#state.chips + 1] = { x = x - ny * along + nx * 5, y = y + nx * along + ny * 5,
			dx = math.cos(a) * speed * (0.3 + rand()), dy = math.sin(a) * speed * (0.3 + rand()),
			born = state.time, angle = rand() * 6.3, spin = (rand() - 0.5) * 16,
			length = 2 + rand(0, 3), tone = 3 + rand(0, 2), material = mat }
	end
	-- les plus anciens éclats disparaissent
	while #state.chips > 220 do table.remove(state.chips, 1) end
end

--- Un coup porte. `ratio` = résistance restante (1 intacte), (nx, ny) vers l'autre côté.
-- @return vrai si la porte vient de se fendre d'un palier de plus
function door_breach.hit(door, ratio, nx, ny, heavy)
	local crack = state.cracks[door] or { stage = 0 }
	state.cracks[door] = crack
	local stage = math.max(0, math.min(3, math.floor((1 - ratio) * 4)))
	local split = stage > crack.stage
	crack.stage = math.max(crack.stage, stage)
	door_breach.shake(door, nx, ny, heavy and 3.5 or 1.8, heavy and 0.34 or 0.18)
	-- les éclats sautent de l'autre côté, la poussière tombe du cadre des deux
	local mat = material(door)
	if split or heavy then
		chips(door.x, door.y, nx, ny, split and 5 or 3, 16, mat)
		puff(door.x, door.y, -nx, -ny, 5, 16)
	else
		puff(door.x, door.y, -nx, -ny, 2, 10)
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
	local sprites = broken_doors.sprites({ { x = entry.x, y = entry.y, angle = entry.angle,
		side = entry.side, material = entry.material, variant = 2 + roll % 2, roll = roll } })
	for i, s in ipairs(sprites) do
		local jamb = s.name:find('_jamb', 1, true) ~= nil
		s.born = fly and not jamb and state.time or -100
		s.fromX, s.fromY = entry.x + ((i % 3) - 1) * 12 * math.cos(entry.angle),
			entry.y + ((i % 3) - 1) * 12 * math.sin(entry.angle)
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
		side = side, material = material(door) }
	if not remove(door) then return false end
	if type(entry.id) == 'string' then state.broken[entry.id] = entry end
	scatter(entry, true)
	local nx, ny = -math.sin(entry.angle) * side, math.cos(entry.angle) * side
	chips(entry.x, entry.y, nx, ny, 18, 36, entry.material)
	puff(entry.x, entry.y, nx, ny, 26, 55)
	puff(entry.x, entry.y, -nx, -ny, 8, 20)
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
			local fade = (s.ends - now) / s.length
			local wave = math.sin((s.ends - now) * 75) * s.power * fade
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

--- Éclats en vol (flying) ou retombés : en vol par-dessus les personnages, ensuite au sol.
local function drawChips(g, flying)
	for _, c in ipairs(state.chips) do
		local t = math.max(0, math.min(1, (state.time - c.born) / door_breach.FLIGHT))
		if (t < 1) == flying then
			local k = ease(t)
			local tones = TONES[c.material]
			g.push()
			g.translate(math.floor(c.x + c.dx * k), math.floor(c.y + c.dy * k))
			g.rotate(c.angle + c.spin * k)
			color(g, tones[1]) g.rectangle('fill', -c.length / 2, 0, c.length, 2)
			color(g, tones[c.tone]) g.rectangle('fill', -c.length / 2, -1, c.length, 1)
			g.pop()
		end
	end
end

--- Restes au sol (et leur vol). Sous les personnages.
function door_breach.drawDebris(g, quads)
	g.setColor(255, 255, 255, 255)
	for _, s in ipairs(state.debris) do
		local q = quads[s.name]
		if q and q.quad and q.texture then
			local t = math.max(0, math.min(1, (state.time - s.born) / door_breach.FLIGHT))
			local k = ease(t)
			local _, _, w, h = q.quad:getViewport()
			local lift = 1 + 0.35 * math.sin(t * math.pi) -- il passe en l'air : plus grand
			g.draw(q.texture, q.quad, s.fromX + (s.x - s.fromX) * k, s.fromY + (s.y - s.fromY) * k,
				s.angle + s.spin * (1 - k), lift, lift * s.flip, s.ox or w / 2, h / 2)
		end
	end
	drawChips(g, false)
	g.setColor(255, 255, 255, 255)
end

local function drawCracks(g, door, stage)
	local tones = TONES[material(door)]
	local s = state.shakes[door]
	g.push()
	g.translate(math.floor(door.x + (s and s.x or 0) + 0.5), math.floor(door.y + (s and s.y or 0) + 0.5))
	g.rotate(door.body:getAngle())
	for level = 1, stage do
		for _, line in ipairs(door_breach.CRACKS[level]) do
			for i = 1, #line - 3, 2 do
				local x1, y1, x2, y2 = line[i], line[i + 1], line[i + 2], line[i + 3]
				local n = math.max(math.abs(x2 - x1), math.abs(y2 - y1), 1)
				for j = 0, n do
					local x = math.floor(x1 + (x2 - x1) * j / n + 0.5)
					local y = math.floor(y1 + (y2 - y1) * j / n + 0.5)
					color(g, tones[1]) g.rectangle('fill', x, y, 1, 1)
					color(g, tones[5]) g.rectangle('fill', x + 1, y, 1, 1)
				end
			end
		end
	end
	if stage >= 3 then -- un jour s'ouvre au milieu, bordé de bois à vif
		color(g, tones[5]) g.rectangle('fill', -1, -2, 6, 5)
		color(g, tones[1]) g.rectangle('fill', 0, -1, 4, 3)
	end
	g.pop()
end

--- Fissures, éclats et poussière, par-dessus les personnages.
function door_breach.drawEffects(g)
	local now = state.time
	for door, crack in pairs(state.cracks) do
		if crack.stage > 0 and door.body and (not door.isValid or door:isValid()) then
			drawCracks(g, door, crack.stage)
		end
	end
	drawChips(g, true)
	for _, d in ipairs(state.dust) do
		local t = (now - d.born) / d.life
		if t >= 0 and t < 1 then
			local k = ease(t)
			local size = math.floor(d.size * (0.7 + 1.1 * k))
			local x, y = math.floor(d.x + d.vx * k - size / 2), math.floor(d.y + d.vy * k - size / 2)
			local alpha = 120 * (1 - t)
			-- un pâté en croix, plutôt qu'un carré
			g.setColor(150, 138, 122, alpha)
			g.rectangle('fill', x + 2, y, size - 2, size + 2)
			g.rectangle('fill', x, y + 2, 2, size - 2)
			g.rectangle('fill', x + size, y + 2, 2, size - 2)
		end
	end
	g.setColor(255, 255, 255, 255)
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
		{ guarded(door_breach.drawEffects),
			(game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000) + door_breach.FX_OFFSET },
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
	state = fresh()
end

--- Une seule fois par lancement : hook.add empile sans remplacer.
function door_breach.install(mapOf)
	if hooked or not (hook and hook.add) then return false end
	hook.add('saveGame', door_breach.KEY, function(saveTable)
		local ok, err = pcall(function()
			local list = {}
			for _, e in pairs(state.broken) do
				list[#list + 1] = { id = e.id, x = e.x, y = e.y, angle = e.angle, side = e.side,
					material = e.material }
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
