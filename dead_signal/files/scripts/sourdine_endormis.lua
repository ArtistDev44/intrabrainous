-- DEAD SIGNAL — SOURDINE : infectés endormis à contourner (le métro du chapitre 2).
--
-- Ils n'entendent que par ce module : groupe 'statue' (sourd au bruit du jeu) et vue suspendue
-- (z.nextSight). Marcher passe, courir les agite puis les réveille, un tir les réveille de loin ;
-- un réveil agite les voisins. La blessure les réveille toujours (controller:updateHorde).
-- Sans effet tant qu'aucun dormeur n'est déclaré.
local log = require('scripts/log')

local M = {}

M.cfg = {
	contact = 26,        -- px : on lui marche dessus
	course = 110,        -- px/s : au-delà, le pas s'entend
	rayonCourse = 220,   -- px
	rayonTir = 640,      -- px
	monte = 0.9,         -- agitation par seconde de course à portée
	calme = 0.35,        -- agitation perdue par seconde de silence
	alerte = 0.45,       -- il grogne : avertissement
	voisin = 90,         -- px : un réveil agite les autres
	secousse = 0.6,
	adopte = 24,         -- px : sauvegarde rechargée, le même dormeur
}

local run -- { points, liste = { {z, agite, prevenu} }, x, y, balles }

local function dlog(msg) log.write('[sourdine] ' .. tostring(msg)) end

local function near(ax, ay, bx, by, r) return (ax - bx) ^ 2 + (ay - by) ^ 2 <= r * r end

local function center(z)
	local ok, x, y = pcall(function() return z.actor:getCenter() end)
	if ok then return x, y end
end

--- Cartouches dans l'arme en main, ou nil.
local function loaded()
	local ok, n = pcall(function()
		local p = getPlayerActor()
		local w = p.getWeapon and p:getWeapon() or p.weapon
		if type(w.mag) == 'number' then return w.mag end
		return w:getMagRemainder()
	end)
	return ok and tonumber(n) or nil
end

local function asleep(z)
	z.dormant, z.senses, z.group = true, nil, 'statue'
	z.actor.__dsDormant = true
	if z.actor.setCanUsePath then pcall(z.actor.setCanUsePath, z.actor, false) end
end

--- @param points liste { x, y, angle, category } ; @param posed déjà posés dans la sauvegarde rechargée
function M.start(points, posed)
	run = points and #points > 0 and { points = points, liste = {}, posed = posed or false } or nil
end

local function place(owner)
	for _, p in ipairs(run.points) do
		local z
		for _, other in ipairs(owner.zombies or {}) do
			local x, y = center(other)
			if x and near(x, y, p.x, p.y, M.cfg.adopte) then z = other break end
		end
		if not z and not run.posed then
			local ok, entry = pcall(owner.spawnZombieAt, owner, p.category or 'normal', p.x, p.y,
				{ wave = 1, dormant = true, group = 'statue', angle = p.angle })
			if ok then z = entry else dlog('dormeur impossible : ' .. tostring(entry)) end
		end
		if z then
			asleep(z)
			run.liste[#run.liste + 1] = { z = z, agite = 0 }
		end
	end
	run.posed, run.placed = true, true
end

local function wake(owner, run, one)
	local x, y = center(one.z)
	local ok, woke = pcall(owner.wakeZombie, owner, one.z, nil, 'bruit')
	if not (ok and woke) then return end
	one.gone = true
	for _, other in ipairs(run.liste) do
		local ox, oy = center(other.z)
		if not other.gone and x and ox and near(x, y, ox, oy, M.cfg.voisin) then
			other.agite = math.min(0.95, other.agite + M.cfg.secousse)
		end
	end
end

--- Un groupe à part, posé par son auteur (Percée, scripts/breakthrough.lua).
function M.crowd() return { liste = {} } end

function M.doze(crowd, z, now)
	if z.actor then
		asleep(z)
		z.nextSight = (now or 0) + 1
		crowd.liste[#crowd.liste + 1] = { z = z, agite = 0 }
	end
end

--- Une image d'un groupe. @param warn appelé quand un dormeur remue
function M.tick(run, owner, dt, px, py, warn)
	local speed = run.x and dt > 0 and math.sqrt((px - run.x) ^ 2 + (py - run.y) ^ 2) / dt or 0
	if speed > 2000 then speed = 0 end -- déplacement par script
	run.x, run.y = px, py
	local balles = loaded()
	local shot = balles and run.balles and balles < run.balles
	run.balles = balles
	local now = owner.gameTime or 0
	for i = #run.liste, 1, -1 do
		local one = run.liste[i]
		if one.gone or not one.z.dormant then
			table.remove(run.liste, i)
		else
			one.z.nextSight = now + 1 -- les yeux fermés
			local x, y = center(one.z)
			if x then
				local noisy = speed > M.cfg.course and near(px, py, x, y, M.cfg.rayonCourse)
				if noisy then one.agite = one.agite + M.cfg.monte * dt
				else one.agite = math.max(0, one.agite - M.cfg.calme * dt) end
				if near(px, py, x, y, M.cfg.contact) or (shot and near(px, py, x, y, M.cfg.rayonTir)) then
					one.agite = 1
				end
				if one.agite >= 1 then
					wake(owner, run, one)
				elseif one.agite >= M.cfg.alerte and not one.prevenu then
					one.prevenu = true
					pcall(function() sound:playWorld('door_interact_blocked', nil, x, y) end)
					if warn then warn() end
				elseif one.agite < M.cfg.alerte / 2 then
					one.prevenu = nil
				end
			end
		end
	end
end

--- @param warn appelé quand un dormeur remue
function M.update(owner, dt, px, py, warn)
	if not run or owner.sheltered then return end
	if not run.placed then place(owner) end
	M.tick(run, owner, dt, px, py, warn)
end

function M.posed() return run and run.posed or nil end
function M.getRun() return run end
function M.stop() run = nil end

return M
