-- DEAD SIGNAL — chaque espèce chasse à sa façon (mode zombie). Réglages : config.species.
--
--   classique  marche lente, arrive de plusieurs côtés, s'engouffre derrière un tank
--   soldat     avance, s'arrête pour écouter (regard vers une porte proche), fouille
--   coureur    guette immobile, puis charge par à-coups en contournant
--   tank       droit devant, hors encerclement, ne lâche pas la piste
--   cracheur   garde ses distances, se décale, recule quand on approche
--   explosif   approche au pas derrière les autres, puis se jette
--   hurleur    reste en retrait (scripts/screamer.lua), fuit si on vient sur lui
--   rampant    attend à plat, puis se jette
--
-- Ni dégâts ni vies : seulement le pas (npc.__dsStep, controller:setZombiePace), l'arrêt
-- (npc.__dsStill, lu par controller:isZombieBusy) et le point visé (z.styleGoal, lu par
-- controller:reassertDirectChase). Les boss gardent leurs propres capacités
-- (scripts/boss.lua) ; les tirs et les mèches restent à spitter.lua et exploder.lua.
-- L'approche avant d'avoir vu le joueur : scripts/hunt.lua.
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')

local species = {}

local atan2, cos, sin, sqrt, rad, deg = math.atan2, math.cos, math.sin, math.sqrt, math.rad, math.deg

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if ok then return a, b end
end

--- Case praticable ? (remplaçable par les tests)
function species.walkable(x, y)
	local ok, walkable = pcall(function() return require('scripts/global_mode').isWalkable(x, y) end)
	return not ok or walkable ~= false
end

function species.kindOf(z)
	local npc = z.actor
	if npc.__dsMaim == 'crawl' then return 'crawler' end
	if z.category == 'normal' and (npc.__dsSoldier or npc.__dsVariant == 'soldier') then
		return 'soldier'
	end
	return z.category
end

-- --- Allure et posture (partagées avec scripts/hunt.lua) -------------------------

--- Multiplie le pas de ce zombie (nil ou 1 : le sien).
function species.step(owner, z, factor, hunting)
	local npc = z.actor
	if factor == 1 then factor = nil end
	if npc.__dsStep == factor then return end
	npc.__dsStep = factor
	if owner.setZombiePace then owner:setZombiePace(npc, z.category, z.wave, hunting) end
end

--- Immobile exprès, tourné de ce côté (radians). Le délai s'éteint seul : une panne ne
-- laisse personne figé.
function species.still(z, angle)
	local npc = z.actor
	npc.__dsStill, npc.__dsHold = true, true -- __dsHold : stall_guard ne le relance pas
	try(npc, 'setPathUseDelay', 0.3)
	if angle then
		try(npc, 'setTargetViewAngleOverride', deg(angle) % 360)
		try(npc, 'forceViewAngle')
	end
end

function species.move(z)
	local npc = z.actor
	if not npc.__dsStill then return end
	npc.__dsStill, npc.__dsHold = nil, nil
	try(npc, 'setPathUseDelay', 0)
	try(npc, 'setTargetViewAngleOverride', nil)
end

--- Rend à ce zombie l'allure ordinaire. Sans effet s'il n'avait rien reçu d'ici.
function species.release(owner, z, hunting)
	z.style, z.styleGoal = nil, nil
	if not z.actor then return end
	species.move(z)
	species.step(owner, z, nil, hunting)
end

--- Combien ce poursuivant s'obstine après avoir perdu le joueur.
function species.stubborn(z)
	local c = config.species
	return c and c.enabled and z.category == 'tank' and c.tank.stubborn or 1
end

-- --- Points visés ----------------------------------------------------------------

--- Ce point, s'il est praticable et sans mur depuis (fx, fy).
local function reachable(ctx, x, y, fx, fy)
	if species.walkable(x, y)
		and horde_ai.glueClearLine(ctx.npc, fx, fy, x, y, ctx.player) ~= false then
		return { x = x, y = y }
	end
end

--- À `radius` du joueur, décalé de `turn` degrés par rapport à sa place actuelle.
local function flank(ctx, turn, radius)
	local a = atan2(ctx.y - ctx.py, ctx.x - ctx.px) + rad(turn)
	return reachable(ctx, ctx.px + cos(a) * radius, ctx.py + sin(a) * radius, ctx.px, ctx.py)
end

--- À l'écart du joueur, `length` px plus loin ; nil s'il est acculé.
local function away(ctx, length)
	local base = atan2(ctx.y - ctx.py, ctx.x - ctx.px)
	for _, turn in ipairs({ 0, 45, -45, 90, -90 }) do
		local a = base + rad(turn * ctx.st.side)
		local spot = reachable(ctx, ctx.x + cos(a) * length, ctx.y + sin(a) * length, ctx.x, ctx.y)
		if spot then return spot end
	end
end

local function toPlayer(ctx) return atan2(ctx.py - ctx.y, ctx.px - ctx.x) end

local function phase(st, name, time) st.phase, st.t = name, time end

-- --- Espèces ---------------------------------------------------------------------

local STYLE = {}

function STYLE.normal(owner, z, ctx, c)
	species.step(owner, z, c.step, true)
	-- de près, l'encerclement de la horde prend le relais
	if ctx.d <= c.flankFrom then return end
	for _, tank in ipairs(ctx.tanks) do
		if tank.d < ctx.d - 40 and (tank.x - ctx.x) ^ 2 + (tank.y - ctx.y) ^ 2 <= c.follow ^ 2 then
			z.styleGoal = { x = tank.x, y = tank.y } -- dans la brèche
			return
		end
	end
	z.styleGoal = flank(ctx, c.turn * ctx.st.side, ctx.d * 0.6)
end

function STYLE.soldier(owner, z, ctx, c)
	species.step(owner, z, c.step, true)
	local st = ctx.st
	if not ctx.sees or ctx.d <= c.near then return species.move(z) end
	if st.phase == 'listen' then
		species.still(z, st.look + sin(st.t * 5) * rad(c.sweep))
		if st.t <= 0 then
			species.move(z)
			phase(st, 'advance', c.advance)
		end
	elseif st.phase ~= 'advance' then
		phase(st, 'advance', c.advance)
	elseif st.t <= 0 then
		phase(st, 'listen', c.listen)
		st.look = toPlayer(ctx)
		for _, door in ipairs(owner.species.doors) do
			if (door.x - ctx.x) ^ 2 + (door.y - ctx.y) ^ 2 <= c.doorRange ^ 2 then
				st.look = atan2(door.y - ctx.y, door.x - ctx.x)
				break
			end
		end
	end
end

function STYLE.sprinter(owner, z, ctx, c)
	local st = ctx.st
	if not ctx.sees or ctx.d <= c.near or ctx.d > c.far then
		species.move(z)
		species.step(owner, z, nil, true)
		st.phase = nil
		return
	end
	if st.phase == 'charge' and st.t > 0 then
		z.styleGoal = flank(ctx, c.turn * st.side, ctx.d * 0.45)
		return
	end
	if st.phase == 'lurk' and st.t <= 0 then
		phase(st, 'charge', c.charge)
		st.side = -st.side
		species.move(z)
		species.step(owner, z, c.burst, true)
		return
	end
	if st.phase ~= 'lurk' then phase(st, 'lurk', c.lurk) end
	species.step(owner, z, nil, true)
	species.still(z, toPlayer(ctx))
end

function STYLE.tank(owner, z, ctx, c)
	species.step(owner, z, c.step, true)
	z.directUntil = (owner.gameTime or 0) + 0.5 -- hors encerclement : tout droit
	z.aimX, z.aimY = nil, nil
end

--- Recule, puis (cracheur) se décale à bonne distance.
function STYLE.spitter(owner, z, ctx, c)
	local st = ctx.st
	if not ctx.sees then return end
	if ctx.d < c.keepMin then
		z.styleGoal = away(ctx, c.back)
	elseif ctx.d <= c.keepMax then
		if st.t <= 0 then
			st.side, st.t = -st.side, c.shift
		end
		z.styleGoal = flank(ctx, c.turn * st.side, ctx.d)
	end
end

function STYLE.screamer(owner, z, ctx, c)
	if ctx.sees and ctx.d < c.flee then
		species.step(owner, z, c.step, true)
		z.styleGoal = away(ctx, c.back)
	else
		species.step(owner, z, nil, true)
	end
end

function STYLE.exploder(owner, z, ctx, c)
	if ctx.d <= c.dash then
		species.step(owner, z, c.burst, true)
		return
	end
	species.step(owner, z, c.step, true)
	-- collé au plus proche de ceux qui le précèdent
	local best, range = nil, c.group * c.group
	for _, other in ipairs(ctx.others) do
		if other.z ~= z and other.z.category ~= 'exploder' and other.d < ctx.d then
			local d2 = (other.x - ctx.x) ^ 2 + (other.y - ctx.y) ^ 2
			if d2 <= range then best, range = other, d2 end
		end
	end
	if best then z.styleGoal = { x = best.x, y = best.y } end
end

function STYLE.crawler(owner, z, ctx, c)
	local st = ctx.st
	if st.phase == 'pounce' then
		if st.t <= 0 then
			phase(st, 'creep', c.creep)
			species.step(owner, z, nil, true)
		end
		return
	end
	if st.phase == 'creep' and st.t > 0 then return end
	if not ctx.sees or ctx.d > c.far then
		species.move(z)
		st.phase = nil
		return
	end
	if st.phase ~= 'ambush' then phase(st, 'ambush', c.wait) end
	if ctx.d <= c.near or st.t <= 0 then
		species.move(z)
		phase(st, 'pounce', c.pounce)
		species.step(owner, z, c.burst, true)
	else
		species.still(z, toPlayer(ctx))
	end
end

-- --- Boucle ----------------------------------------------------------------------

local function controllable(owner, z)
	local npc = z.actor
	if not npc or z.dormant or z.senses or z.boss or npc.__dsBoss or z.besieger or z.sewer
		or z.turretTarget or z.doorGoal or z.held or z.debugFrozen or z.elder then return false end
	if npc.__dsDown or npc.__dsVaulting or npc.__dsNest or npc.dead == true then return false end
	if horde_ai.isPhysicalState(horde_ai.stateID(npc)) then return false end
	-- tir, mèche, cri en cours : à leur module
	if not npc.__dsStill and owner.isZombieBusy and owner:isZombieBusy(z) then return false end
	return true
end

local function active(owner)
	local c = config.species
	if not (c and c.enabled and owner.features and owner.features.zombie) then return false end
	if owner.sheltered then return false end
	local sourdine = package.loaded['scripts/sourdine_campaign']
	return c.sourdine or not (sourdine and sourdine.isMap and sourdine.isMap(owner.currentMapID))
end

local function doorsOf(owner)
	local list = {}
	for _, o in ipairs(owner.currentWorldObj and owner.currentWorldObj.objects or {}) do
		if tostring(o.class):find('door', 1, true) and tonumber(o.x) and tonumber(o.y) then
			list[#list + 1] = { x = o.x, y = o.y }
		end
	end
	return list
end

--- Fouille de la dernière position connue : le soldat autour, le tank vers le joueur.
local function search(z, ctx, c)
	if ctx.sees then ctx.st.sweeps = 0 return end
	if not z.goalX or (z.goalX - ctx.x) ^ 2 + (z.goalY - ctx.y) ^ 2 > 60 ^ 2 then return end
	local st = ctx.st
	if (st.sweeps or 0) >= c.searches then return end
	st.sweeps = (st.sweeps or 0) + 1
	if ctx.kind == 'tank' then
		z.goalX, z.goalY = ctx.px, ctx.py
		return
	end
	for turn = 0, 3 do
		local a = (st.sweeps + turn) * 2.2
		local x, y = z.goalX + cos(a) * c.searchRadius, z.goalY + sin(a) * c.searchRadius
		if species.walkable(x, y) then
			z.goalX, z.goalY = x, y
			return
		end
	end
end

local function stateOf(owner)
	local state = owner.species
	if not state or state.horde ~= owner.horde or state.world ~= owner.currentWorldObj then
		state = { horde = owner.horde, world = owner.currentWorldObj, doors = doorsOf(owner), seq = 0 }
		owner.species = state
	end
	return state
end

--- (px, py) : le joueur. Appelé par controller:updateHorde, après le suivi à vue.
function species.update(owner, dt, px, py)
	if not dt or dt <= 0 or not px then return end
	if not active(owner) then
		for _, z in ipairs(owner.zombies) do
			if z.style then species.release(owner, z, true) end
		end
		return
	end
	local c, now = config.species, owner.gameTime or 0
	local state = stateOf(owner)
	local player = getPlayerActor and getPlayerActor() or nil
	local chasing, tanks = {}, {}
	for _, z in ipairs(owner.zombies) do
		if controllable(owner, z) then
			local x, y = horde_ai.canonicalPlayerPos(z.actor)
			if x then
				local entry = { z = z, x = x, y = y, d = sqrt((x - px) ^ 2 + (y - py) ^ 2) }
				chasing[#chasing + 1] = entry
				if z.category == 'tank' then tanks[#tanks + 1] = entry end
			end
		elseif z.style then
			species.release(owner, z, not z.senses)
		end
	end
	for _, entry in ipairs(chasing) do
		local z, npc = entry.z, entry.z.actor
		local kind = species.kindOf(z)
		local style, settings = STYLE[kind], c[kind]
		if style and settings then
			local st = z.style
			if not st or st.kind ~= kind then
				state.seq = state.seq + 1
				st = { kind = kind, side = state.seq % 2 == 0 and 1 or -1, t = 0, look = 0,
					health = tonumber(npc.health), seen = 0 }
				z.style = st
			end
			st.t = st.t - dt
			if now >= st.seen then
				st.seen = now + c.sightEvery
				st.sees = z.sees ~= false
					and horde_ai.glueClearLine(npc, entry.x, entry.y, px, py, player) ~= false
			end
			local health = tonumber(npc.health)
			if health and st.health and health < st.health then st.angry = now + c.hitRush end
			st.health = health
			z.styleGoal = nil
			local ctx = { npc = npc, player = player, st = st, kind = kind, sees = st.sees, x = entry.x,
				y = entry.y, d = entry.d, px = px, py = py, tanks = tanks, others = chasing }
			if settings.searches then search(z, ctx, settings) end
			-- touché, ou le joueur sur lui : plus de ruse, il fonce
			if kind ~= 'tank' and kind ~= 'spitter' and kind ~= 'screamer'
				and (now < (st.angry or 0) or entry.d <= c.contact) then
				species.move(z)
				species.step(owner, z, nil, true)
				st.phase = nil
			else
				style(owner, z, ctx, settings)
			end
		end
	end
end

return species
