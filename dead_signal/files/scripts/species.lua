-- DEAD SIGNAL — l'allure de chaque espèce en chasse (mode zombie). Réglages : config.species.
--
-- Toutes vont DROIT sur le joueur et frappent dès qu'il est à portée : ni guet, ni détour, ni
-- distance gardée, ni place choisie autour de lui. Seul le pas les distingue :
--   classique  marche lente
--   soldat     pas régulier ; fouille autour de la dernière position connue
--   coureur    court
--   tank       lent, ne lâche pas la piste
--   cracheur   avance aussi, ne s'arrête que le temps de tirer (scripts/spitter.lua)
--   explosif   approche au pas, puis se jette
--   hurleur    avance aussi, ne s'arrête que pour crier (scripts/screamer.lua)
--   rampant    se traîne par à-coups
--
-- Ni dégâts ni vies : seulement le pas (npc.__dsStep, controller:setZombiePace). L'arrêt
-- (species.still, lu par controller:isZombieBusy) sert à ceux qui ne chassent pas : anciens à
-- l'écoute (scripts/elders.lua), adossés (scripts/wall_wake.lua). Les boss gardent leurs propres
-- capacités (scripts/boss.lua). L'approche avant d'avoir vu le joueur : scripts/hunt.lua.
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')

local species = {}

local cos, sin, sqrt, deg = math.cos, math.sin, math.sqrt, math.deg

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
	z.style = nil
	if not z.actor then return end
	species.move(z)
	species.step(owner, z, nil, hunting)
end

--- Combien ce poursuivant s'obstine après avoir perdu le joueur.
function species.stubborn(z)
	local c = config.species
	return c and c.enabled and z.category == 'tank' and c.tank.stubborn or 1
end

-- --- Le pas de chaque espèce --------------------------------------------------------

--- Multiplicateur du pas, ou nil : le sien.
local function pace(st, kind, d, c)
	if kind == 'exploder' then return d <= c.dash and c.burst or c.step end
	if kind == 'crawler' then
		-- il se traîne, puis se jette un instant, toujours vers le joueur
		if st.t <= 0 then
			st.burst = not st.burst
			st.t = st.burst and c.pounce or c.creep
		end
		return st.burst and c.burst or nil
	end
	return c.step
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

--- Fouille de la dernière position connue : le soldat autour, le tank vers le joueur.
local function search(z, kind, st, x, y, px, py, c)
	if st.sees then st.sweeps = 0 return end
	if not z.goalX or (z.goalX - x) ^ 2 + (z.goalY - y) ^ 2 > 60 ^ 2 then return end
	if (st.sweeps or 0) >= c.searches then return end
	st.sweeps = (st.sweeps or 0) + 1
	if kind == 'tank' then
		z.goalX, z.goalY = px, py
		return
	end
	for turn = 0, 3 do
		local a = (st.sweeps + turn) * 2.2
		local gx, gy = z.goalX + cos(a) * c.searchRadius, z.goalY + sin(a) * c.searchRadius
		if species.walkable(gx, gy) then
			z.goalX, z.goalY = gx, gy
			return
		end
	end
end

--- Une image d'un poursuivant à la position (x, y).
local function advance(owner, z, dt, now, x, y, px, py, player)
	local c, npc, kind = config.species, z.actor, species.kindOf(z)
	local settings = c[kind] or {}
	local st = z.style
	if not st or st.kind ~= kind then
		st = { kind = kind, t = 0, burst = true, health = tonumber(npc.health), seen = 0 }
		z.style = st
	end
	st.t = st.t - dt
	if settings.searches then
		if now >= st.seen then
			st.seen = now + c.sightEvery
			st.sees = z.sees ~= false and horde_ai.glueClearLine(npc, x, y, px, py, player) ~= false
		end
		search(z, kind, st, x, y, px, py, settings)
	end
	local health = tonumber(npc.health)
	if health and st.health and health < st.health then st.angry = now + c.hitRush end
	st.health = health
	local d = sqrt((x - px) ^ 2 + (y - py) ^ 2)
	local step = pace(st, kind, d, settings)
	-- touché, ou le joueur tout près : il fonce
	if kind ~= 'tank' and (now < (st.angry or 0) or d <= c.contact) then step = nil end
	species.step(owner, z, step, true)
end

--- (px, py) : le joueur. Appelé par controller:updateHorde, après le suivi à vue.
function species.update(owner, dt, px, py)
	if not dt or dt <= 0 or not px then return end
	local on, now = active(owner), owner.gameTime or 0
	local player = getPlayerActor and getPlayerActor() or nil
	for _, z in ipairs(owner.zombies) do
		if on and controllable(owner, z) then
			local x, y = horde_ai.canonicalPlayerPos(z.actor)
			if x then advance(owner, z, dt, now, x, y, px, py, player) end
		elseif z.style then
			species.release(owner, z, not (on and z.senses))
		end
	end
end

return species
