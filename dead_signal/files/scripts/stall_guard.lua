-- DEAD SIGNAL — garde-fou : un zombie en chasse, immobile près du joueur et sans action.
--
-- Il ne remplace pas les corrections à la source : il remet en route ce qui resterait coincé
-- et écrit dans le debuglog l'état exact du zombie, pour retrouver la cause.
-- Coût : un passage toutes les cfg.every secondes, une distance par zombie ; rien d'autre pour
-- ceux qui sont loin ou qui bougent. L'état vit sur l'entrée (z.stall) : rien à remettre à zéro.
--
-- « Action » : avoir bougé, avoir frappé (le délai de mêlée a changé) ou armer un coup. Sont
-- laissés tranquilles : endormis et aux aguets, corps à terre, hurleur, cracheur, explosif,
-- porte barricadée, tourelle ou mur de la base visés.
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local zombie_anim = require('scripts/zombie_anim')
local log = require('scripts/log')

local stall_guard = {}

stall_guard.cfg = {
	every = 0.5,   -- s entre deux passages
	after = 3,     -- s immobile et sans action avant de le remettre en route
	busy = 10,     -- s : un franchissement (fenêtre) plus long est coincé
	range = 400,   -- px du joueur
	move = 6,      -- px : en deçà il n'a pas bougé
	logs = 60,     -- traces au plus par partie
}

local function dlog(msg) log.write('[DS] fige : ' .. tostring(msg)) end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

--- Occupé sur place par un comportement voulu, sans limite de durée.
local function exempt(owner, z, npc)
	if owner:isDormantZombie(z) then return true end
	if npc.__dsDown then return true end -- à terre ou faux mort (scripts/downed.lua)
	if npc.__dsHold then return true end -- boss immobile exprès (scripts/boss.lua)
	if npc.dead == true or npc.unconscious == true or try(npc, 'isDead') == true
		or try(npc, 'isUnconscious') == true then return true end
	if horde_ai.isPhysicalState(horde_ai.stateID(npc)) then return true end
	for _, name in ipairs({ 'screamer', 'spitter', 'exploder' }) do
		if owner[name] and owner[name]:isBusy(npc) then return true end
	end
	-- un point de passage se rejoint ; une cible à frapper se tient
	if z.turretTarget and not z.turretTarget.waypoint then return true end
	return owner.barricade ~= nil and owner.barricade.isHolding ~= nil
		and owner.barricade:isHolding(npc) == true
end

--- Tout ce qui peut retenir un PNJ, sur une ligne.
local function describe(owner, z, npc, x, y, d)
	local st = zombie_anim.stateOf(npc) or {}
	local path = try(npc, 'getPath')
	local tx, ty = try(npc, 'getTargetPos')
	local record = owner.horde and owner.horde.zombies and owner.horde.zombies[npc]
	local parts = { tostring(z.category), 'etat=' .. tostring(horde_ai.stateID(npc)),
		string.format('pos=%.0f,%.0f joueur=%.0f', x, y, d) }
	for _, pair in ipairs({
		{ 'dort', npc.__dsDormant }, { 'aguets', npc.__dsSenses }, { 'fenetre', npc.__dsVaulting },
		{ 'amputation', npc.__dsMaim }, { 'eveille', record and record.awake },
		{ 'canUsePath', npc.canUsePath }, { 'delaiChemin', npc.pathUseDelay },
		{ 'bloque', npc.pathBlocked }, { 'blocage', npc.pathBlockTime },
		{ 'chemin', type(path) == 'table' and #path or 'aucun' },
		{ 'cible', tostring(tx) .. ',' .. tostring(ty) }, { 'statique', npc.bodyStatic },
		{ 'vitesse', npc.moveSpeed }, { 'delaiCoup', npc.meleeCooldown },
		{ 'elan', st.windup }, { 'bond', st.lunger }, { 'sonne', st.stun }, { 'saut', st.vault },
		{ 'occupe', owner.isZombieBusy and owner:isZombieBusy(z) or false },
		{ 'contact', npc.__dsAtContact }, { 'tourelle', z.turretTarget ~= nil },
		{ 'butPerdu', z.goalX ~= nil },
	}) do
		parts[#parts + 1] = pair[1] .. '=' .. tostring(pair[2])
	end
	return table.concat(parts, ' ')
end

--- Lève tous les verrous connus et redemande un chemin vers le joueur.
local function restart(owner, z, npc, attempt, px, py)
	npc.__dsDormant, npc.__dsSenses, npc.__dsDirectChase = false, false, nil
	if owner.horde then owner.horde:hearStimulus(npc, px, py, math.huge, owner.gameTime or 0) end
	zombie_anim.release(npc)
	try(npc, 'setTargetViewAngleOverride', nil)
	try(npc, 'setPathUseDelay', 0)
	-- un délai de coup aberrant ne s'écoulerait jamais
	if (tonumber(npc.meleeCooldown) or 0) > 5 then npc.meleeCooldown = 0 end
	if (tonumber(npc.moveSpeed) or 1) <= 0 and owner.setZombiePace then
		owner:setZombiePace(npc, z.category, z.wave, true)
	end
	horde_ai.glueUnblock(npc, attempt)
	try(npc, 'cancelPathfind')
	try(npc, 'setTargetPos', nil, nil)
	z.aimX, z.aimY = nil, nil
	z.directUntil = (owner.gameTime or 0) + 2
	if owner.reassertDirectChase then owner:reassertDirectChase(z, px, py, true) end
end

local function check(owner, z, npc, px, py, elapsed)
	local cfg = stall_guard.cfg
	local x, y = try(npc, 'getCenter')
	if not x then z.stall = nil return end
	local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
	if d > cfg.range or exempt(owner, z, npc) then z.stall = nil return end
	local st = zombie_anim.stateOf(npc)
	local cooldown = npc.meleeCooldown
	local s = z.stall
	if not s or s.npc ~= npc then
		z.stall = { npc = npc, x = x, y = y, cooldown = cooldown, still = 0, tries = 0 }
		return
	end
	local acted = (x - s.x) ^ 2 + (y - s.y) ^ 2 >= cfg.move ^ 2 or cooldown ~= s.cooldown
		or st and (st.windup or st.swipe or st.leap) and true
	s.cooldown = cooldown
	if acted then
		s.x, s.y, s.still, s.tries = x, y, 0, 0
		return
	end
	s.still = s.still + elapsed
	-- Un franchissement se déplace par à-coups et finit seul : on lui laisse plus de temps.
	local limit = owner.isZombieBusy and owner:isZombieBusy(z) and cfg.busy or cfg.after
	if s.still < limit then return end
	s.still, s.tries = 0, s.tries + 1
	if owner.stallLogs < cfg.logs then
		owner.stallLogs = owner.stallLogs + 1
		dlog('essai ' .. s.tries .. ' ' .. describe(owner, z, npc, x, y, d))
	end
	restart(owner, z, npc, s.tries, px, py)
end

--- Une image de jeu, après la chasse. dt = 0 (pause) ne change rien.
function stall_guard.update(owner, dt)
	if config.stallGuard == false or owner.stallFailed or not dt or dt <= 0 then return end
	owner.stallWait = (owner.stallWait or 0) + dt
	if owner.stallWait < stall_guard.cfg.every then return end
	local elapsed = owner.stallWait
	owner.stallWait = 0
	local ok, err = pcall(function()
		owner.stallLogs = owner.stallLogs or 0
		local px, py = owner:getPlayerPos()
		if not px or owner.sheltered or owner.playerDead then return end
		for _, z in ipairs(owner.zombies or {}) do
			if z.actor then check(owner, z, z.actor, px, py, elapsed) end
		end
	end)
	if not ok then
		owner.stallFailed = true
		dlog('ERREUR, garde-fou abandonne : ' .. tostring(err))
	end
end

return stall_guard
