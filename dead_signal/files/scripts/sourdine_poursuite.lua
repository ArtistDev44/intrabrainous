-- DEAD SIGNAL — SOURDINE : poursuite scriptée (le tunnel du retour, chapitre 3).
--
-- Déclaration (scripts/sourdine_survie_data.lua) :
--   { scene = 'c3s6', depart = {x, y, r}, fin = {x, y, r}, chemin = { {x, y}, ... } (dans le sens de
--     la fuite, commençant bien avant le départ), total, vivants }
-- Les poursuivants apparaissent sur le chemin, toujours derrière le joueur et jamais près de lui. À
-- l'arrivée, ceux qui sont loin disparaissent. Sans déclaration, rien.
local log = require('scripts/log')

local M = {}

M.cfg = { recul = 440, mini = 300, delai = 2.5, rythme = 1.6, vivants = 8, total = 30,
	disparait = 220, duree = 180 }

local run -- { data, state = 'attente'|'active'|'finie', progress, wait, sent, time, list }

local function near(ax, ay, bx, by, r) return (ax - bx) ^ 2 + (ay - by) ^ 2 <= r * r end

--- Abscisse (px) du point du chemin le plus proche de (x, y).
function M.along(path, x, y)
	local best, at, walked = math.huge, 0, 0
	for i = 1, #path - 1 do
		local a, b = path[i], path[i + 1]
		local dx, dy = b.x - a.x, b.y - a.y
		local len = math.sqrt(dx * dx + dy * dy)
		local t = len > 0 and math.max(0, math.min(1, ((x - a.x) * dx + (y - a.y) * dy) / (len * len))) or 0
		local d = (x - a.x - dx * t) ^ 2 + (y - a.y - dy * t) ^ 2
		if d < best then best, at = d, walked + t * len end
		walked = walked + len
	end
	return at
end

--- Point du chemin à l'abscisse `s`.
function M.pointAt(path, s)
	for i = 1, #path - 1 do
		local a, b = path[i], path[i + 1]
		local len = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
		if s <= len and len > 0 then
			local t = math.max(0, s / len)
			return a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t
		end
		s = s - len
	end
	return path[#path].x, path[#path].y
end

--- @param saved 'active' ou 'finie' d'une sauvegarde rechargée
function M.start(data, saved)
	run = data and data.chemin and #data.chemin > 1 and {
		data = data, state = saved == 'finie' and 'finie' or saved == 'active' and 'active' or 'attente',
		progress = 0, wait = M.cfg.delai, sent = 0, time = 0, list = {},
	} or nil
end

local function option(name) return run.data[name] or M.cfg[name] end

local function present(owner)
	local alive = {}
	for _, z in ipairs(owner.zombies or {}) do alive[z] = true end
	local n = 0
	for i = #run.list, 1, -1 do
		if alive[run.list[i]] then n = n + 1 else table.remove(run.list, i) end
	end
	return n
end

local function finish(owner, px, py)
	run.state = 'finie'
	for i = #(owner.zombies or {}), 1, -1 do
		local z = owner.zombies[i]
		for _, mine in ipairs(run.list) do
			if z == mine then
				local ok, x, y = pcall(function() return z.actor:getCenter() end)
				if ok and x and not near(px, py, x, y, M.cfg.disparait) and z.actor.remove
					and pcall(z.actor.remove, z.actor) then
					table.remove(owner.zombies, i)
				end
				break
			end
		end
	end
	run.list = {}
end

--- @param event appelé avec 'depart' puis 'fin'
function M.update(owner, dt, px, py, scene, event)
	if not run or run.state == 'finie' or owner.sheltered then return end
	local data = run.data
	if data.scene and scene ~= data.scene then return end
	if run.state == 'attente' then
		local d = data.depart
		if not (d and near(px, py, d.x, d.y, d.r)) then return end
		run.state = 'active'
		if event then event('depart') end
	end
	local f = data.fin
	run.time = run.time + dt
	if f and near(px, py, f.x, f.y, f.r) then
		finish(owner, px, py)
		if event then event('fin') end
		return
	end
	-- la progression ne recule jamais : revenir en arrière ne fait pas reculer la meute
	run.progress = math.max(run.progress, M.along(data.chemin, px, py))
	run.wait = run.wait - dt
	if run.wait > 0 or run.sent >= option('total') or run.time > option('duree') then return end
	if present(owner) >= option('vivants') then return end
	local x, y = M.pointAt(data.chemin, math.max(0, run.progress - option('recul')))
	if near(px, py, x, y, M.cfg.mini) then return end
	run.wait = option('rythme')
	local ok, entry = pcall(owner.spawnZombieAt, owner, run.sent % 3 == 2 and 'normal' or 'sprinter', x, y,
		{ wave = 1 })
	if ok and entry then
		run.sent = run.sent + 1
		run.list[#run.list + 1] = entry
	elseif not ok then
		log.write('[sourdine] poursuite : ' .. tostring(entry))
	end
end

function M.state() return run and run.state ~= 'attente' and run.state or nil end
function M.getRun() return run end
function M.stop() run = nil end

return M
