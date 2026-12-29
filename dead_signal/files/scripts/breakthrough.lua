-- DEAD SIGNAL — Percée (mutator « escape ») : ce qui peuple le trajet de A à B.
--
-- La sortie et son chemin viennent de escape.findExit, le déroulé de escape.lua. Ici :
--   - 3 ou 4 poches d'infectés le long du chemin (endormis, faux morts, quelques éveillés),
--     planifiées au départ, posées hors de vue à mesure que le joueur avance ;
--   - deux caches sur de petits détours (scripts/scavenge.lua) ;
--   - à la fin du délai, la horde par derrière.
-- Aucune poche ne barre la route à dessein : passer en silence, tirer ou contourner.
-- Les endormis suivent les règles de ceux de SOURDINE (scripts/sourdine_endormis.lua) :
-- marcher passe, un tir ou le contact les réveille, et un réveil agite les voisins.
-- Réglages : config.escape.route.
local breakthrough = {}
breakthrough.__index = breakthrough

local config = require('scripts/config')
local log = require('scripts/log')
local escape = require('scripts/escape')
local poursuite = require('scripts/sourdine_poursuite')
local endormis = require('scripts/sourdine_endormis')
local fake_dead = require('scripts/fake_dead')
local scavenge = require('scripts/scavenge')

local along, pointAt = poursuite.along, poursuite.pointAt

local function dlog(msg) log.write('[DS] percee : ' .. tostring(msg)) end

local function near(ax, ay, bx, by, r) return (ax - bx) ^ 2 + (ay - by) ^ 2 <= r * r end

local function lengthOf(path)
	local total = 0
	for i = 1, #path - 1 do
		total = total + math.sqrt((path[i + 1].x - path[i].x) ^ 2 + (path[i + 1].y - path[i].y) ^ 2)
	end
	return total
end

--- Distance d'un point au chemin.
function breakthrough.offRoute(path, x, y)
	local px, py = pointAt(path, along(path, x, y))
	return math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
end

--- Poches du trajet, de A vers B. Un chemin court en a moins.
-- @return liste de { at = abscisse (px), x, y, members = { { kind, category }, ... } }
function breakthrough.plan(cfg, path, rng)
	local pockets = {}
	if not (path and #path > 1) then return pockets end
	local span = lengthOf(path) - cfg.startClear - cfg.endClear
	if span <= 0 then return pockets end
	local wanted = cfg.min + math.floor(rng() * (cfg.max - cfg.min + 1))
	local count = math.min(wanted, #cfg.pockets, 1 + math.floor(span / cfg.spacing))
	local slot = span / count
	for i = 1, count do
		local at = cfg.startClear + slot * (i - 0.5) + slot * cfg.jitter * (2 * rng() - 1)
		local x, y = pointAt(path, at)
		local recipe, members = cfg.pockets[i], {}
		for _, category in ipairs(recipe.awake or {}) do
			members[#members + 1] = { kind = 'awake', category = category }
		end
		for _, category in ipairs(recipe.sleep or {}) do
			members[#members + 1] = { kind = 'sleep', category = category }
		end
		for _ = 1, recipe.feign or 0 do
			members[#members + 1] = { kind = 'feign', category = 'normal' }
		end
		pockets[i] = { at = at, x = x, y = y, members = members }
	end
	return pockets
end

-- ---------------------------------------------------------------------------
-- Sauvegarde du jeu (même méthode que scripts/base_save.lua)
-- ---------------------------------------------------------------------------
-- La partie de Percée repart de zéro après un chargement, mais le jeu, lui, rend les
-- infectés sauvegardés : on ne repeuple pas, et ceux que le mode avait posés doivent
-- garder leur place sous le plafond. La sauvegarde en garde le nombre par classe.
breakthrough.KEY = 'ds_percee'
breakthrough.VERSION = 1

local pending -- lu dans la sauvegarde chargée, pas encore repris
local hooked = false

--- @return la table à écrire, ou nil
function breakthrough.capture(owner)
	if pending then return pending end
	local breach = owner and owner.escape and owner.escape.breach
	if not breach then return nil end
	local mine, alive = {}, {}
	for _, z in ipairs(breach.list) do mine[z] = true end
	for _, z in ipairs(owner.zombies or {}) do
		if mine[z] then alive[z.category] = (alive[z.category] or 0) + 1 end
	end
	return { version = breakthrough.VERSION, map = owner.currentMapID, alive = alive }
end

--- Une seule fois par lancement : hook.add empile sans remplacer.
function breakthrough.install(owner)
	if hooked or not (hook and hook.add) then return false end
	hook.add('saveGame', breakthrough.KEY, function(saveTable)
		local ok, data = pcall(breakthrough.capture, owner)
		saveTable[breakthrough.KEY] = ok and data or nil
		if not ok then log.noteError('sauvegarde de la Percée : ' .. tostring(data)) end
	end)
	hooked = true
	return true
end

--- FINISHED_LOAD : la sauvegarde qu'on charge. Une ancienne n'a pas la clé.
function breakthrough.stash(saveData)
	local data = saveData and saveData[breakthrough.KEY]
	pending = type(data) == 'table' and data.version == breakthrough.VERSION and data or nil
end

--- Partie neuve, redémarrage, retour au menu.
function breakthrough.forget() pending = nil end

--- @param exit sortie de escape.findExit (points = chemin depuis le joueur)
-- @param resumed vrai : partie chargée, les poches sont déjà dans la sauvegarde
function breakthrough.new(cfg, exit, rng, resumed)
	local path = exit and exit.points or {}
	return setmetatable({
		cfg = cfg, rng = rng or math.random, path = path, progress = 0, wait = 0,
		pockets = resumed and {} or breakthrough.plan(cfg, path, rng or math.random),
		crowd = endormis.crowd(), list = {}, stocked = false, horde = false,
	}, breakthrough)
end

--- Un zombie que le mode a posé : il compte au plafond et dans la sauvegarde.
function breakthrough:adopt(z) self.list[#self.list + 1] = z end

--- Reprend parmi les « convertis » rendus par le jeu ceux que le mode avait posés.
function breakthrough:rejoin(owner)
	if not (owner.resumed and pending and pending.map == owner.currentMapID) then return end
	local missing = {}
	for category, n in pairs(pending.alive or {}) do missing[category] = n end
	pending = nil
	for _, z in ipairs(owner.zombies or {}) do
		if z.converted and (missing[z.category] or 0) > 0 then
			missing[z.category] = missing[z.category] - 1
			self:adopt(z)
		end
	end
end

--- Zombies prévus par classe, pour le délai (scripts/escape_time.lua).
function breakthrough:threats()
	local counts = {}
	for _, pocket in ipairs(self.pockets) do
		for _, member in ipairs(pocket.members) do
			counts[member.category] = (counts[member.category] or 0) + 1
		end
	end
	return counts
end

--- Vivants suivis par le mod : ceux de escape:aliveCap, plus les faux morts posés ici,
-- hors des comptes du contrôleur. @return tous, chasseurs
function breakthrough:alive(owner)
	local awake, sleeping = owner:livingCounts()
	local mine, down = {}, 0
	for _, z in ipairs(self.list) do mine[z] = true end
	for _, z in ipairs(owner.zombies or {}) do
		if mine[z] and z.converted then down = down + 1 end
	end
	return awake + sleeping + down + owner:risingBodies(), awake
end

--- Compte à donner à la horde : les dormeurs n'occupent pas ses places tant que le
-- plafond des vivants le permet.
function breakthrough:hordeAlive(owner, cap)
	local total, awake = self:alive(owner)
	return math.max(awake, total - (config.waves.maxAliveCap - cap))
end

--- Lieux d'arrivée de la horde : derrière le joueur seulement. Faute de mieux (au départ
-- ou juste après), les plus proches de A.
function breakthrough:behind(points)
	local at, least = {}, math.huge
	for i, p in ipairs(points) do
		at[i] = along(self.path, p.x, p.y)
		least = math.min(least, at[i])
	end
	local limit = math.max(self.progress - self.cfg.behind, least + self.cfg.behind)
	limit = math.min(limit, math.max(self.progress, least))
	local kept = {}
	for i, p in ipairs(points) do
		if at[i] <= limit then kept[#kept + 1] = p end
	end
	return kept
end

--- Lieu libre d'une poche : à l'écart du trajet si possible, loin du joueur et hors de vue.
function breakthrough:spot(owner, pocket, px, py)
	local cfg = self.cfg
	pocket.spots = pocket.spots
		or escape.around(game.worldObject, pocket.x, pocket.y, cfg.radius, getPlayerActor())
	local used = pocket.used or {}
	pocket.used = used
	local player = getPlayerActor()
	for _, lane in ipairs({ cfg.lane, 0 }) do
		local free = {}
		for _, p in ipairs(pocket.spots) do
			local ok = not near(px, py, p.x, p.y, cfg.minPlayer)
				and (lane == 0 or breakthrough.offRoute(self.path, p.x, p.y) >= lane)
			for _, other in ipairs(ok and used or {}) do
				if near(p.x, p.y, other.x, other.y, cfg.gap) then ok = false break end
			end
			if ok then free[#free + 1] = p end
		end
		for _ = 1, math.min(#free, cfg.tries) do
			local i = math.min(#free, 1 + math.floor(self.rng() * #free))
			local p = table.remove(free, i)
			if not owner:playerSeesPoint(player, px, py, p) then return p end
		end
	end
end

--- Pose un membre d'une poche. @return vrai si un zombie est apparu
function breakthrough:place(owner, member, p)
	local angle = self.rng() * 360
	if member.kind == 'feign' and config.downed.enabled then
		local before = #owner.zombies
		local z = fake_dead.place(owner, p.x, p.y, angle)
		if z then self:adopt(z) return true end
		if #owner.zombies == before then return false end
		-- planche non peinte : il reste un endormi
		z = owner.zombies[#owner.zombies]
		endormis.doze(self.crowd, z, owner.gameTime)
		self:adopt(z)
		return true
	end
	local z = owner:spawnZombieAt(member.category, p.x, p.y,
		{ wave = 1, dormant = true, group = 'statue', angle = angle })
	if not z then return false end
	self:adopt(z)
	if member.kind == 'awake' then
		-- aux aguets : il ne sait pas où est le joueur, il le voit et l'entend
		z.dormant, z.ambient, z.group = nil, nil, nil
		if z.actor then z.actor.__dsDormant = false end
		owner:attendZombie(z)
	else
		endormis.doze(self.crowd, z, owner.gameTime)
	end
	return true
end

--- La première poche à portée, un zombie par image.
function breakthrough:populate(owner, px, py)
	for _, pocket in ipairs(self.pockets) do
		if not pocket.done then
			if self.progress >= pocket.at - self.cfg.minPlayer then
				pocket.done = true -- déjà atteinte : rien ne surgit à côté du joueur
			elseif pocket.at - self.progress > self.cfg.spawnAhead then
				return
			else
				local member = pocket.members[(pocket.placed or 0) + 1]
				if not member then
					pocket.done = true
				elseif self:alive(owner) >= config.waves.maxAliveCap then
					self.wait = self.cfg.retry
					return
				else
					local p = self:spot(owner, pocket, px, py)
					if p and self:place(owner, member, p) then
						pocket.placed = (pocket.placed or 0) + 1
						pocket.used[#pocket.used + 1] = p
					else
						self.wait = self.cfg.retry
					end
					return
				end
			end
		end
	end
end

--- Deux caches, à quelques pas du trajet. Une partie reprise a gardé les siennes.
function breakthrough:stock(owner)
	self.stocked = true
	if owner.resumed then return 0 end
	local cfg, made = self.cfg, 0
	local stash = scavenge.new(config.scavenge, self.rng)
	local total = lengthOf(self.path)
	for i, cache in ipairs(cfg.caches) do
		local x, y = pointAt(self.path, total * cache.at)
		local spots = {}
		for _, p in ipairs(escape.around(game.worldObject, x, y, cfg.detourMax, getPlayerActor())) do
			if breakthrough.offRoute(self.path, p.x, p.y) >= cfg.detourMin then spots[#spots + 1] = p end
		end
		if #spots > 0 then
			local p = spots[math.min(#spots, 1 + math.floor(self.rng() * #spots))]
			local ok, err = pcall(stash.fill, stash, { x = p.x, y = p.y, tier = cache.tier }, i)
			if ok then made = made + 1 else dlog('cache : ' .. tostring(err)) end
		end
	end
	dlog(made .. ' cache(s)')
	return made
end

--- Une image de jeu.
function breakthrough:update(owner, dt, px, py)
	if not (dt > 0) or #self.path < 2 then return end
	-- la progression ne recule jamais ; loin du trajet, elle attend le retour
	if breakthrough.offRoute(self.path, px, py) <= self.cfg.corridor then
		self.progress = math.max(self.progress, along(self.path, px, py))
	end
	if not self.stocked then
		self:rejoin(owner)
		self:stock(owner)
	end
	endormis.tick(self.crowd, owner, dt, px, py)
	self.wait = self.wait - dt
	if self.wait <= 0 then self:populate(owner, px, py) end
end

--- Réveille les dormeurs qui vérifient accept(x, y).
local function rouse(self, owner, accept)
	for _, one in ipairs(self.crowd.liste) do
		local ok, x, y = pcall(function() return one.z.actor:getCenter() end)
		if ok and x and one.z.dormant and accept(x, y) then
			pcall(owner.wakeZombie, owner, one.z, nil, 'bruit')
		end
	end
end

--- Le vacarme d'une étape (courant à rétablir) tire les dormeurs proches.
function breakthrough:noise(owner, x, y)
	rouse(self, owner, function(zx, zy) return near(x, y, zx, zy, self.cfg.hotRadius) end)
end

--- Délai écoulé : les dormeurs laissés derrière se lèvent avec la horde.
function breakthrough:startHorde(owner)
	self.horde = true
	local limit = self.progress - self.cfg.behind
	rouse(self, owner, function(x, y) return along(self.path, x, y) <= limit end)
end

return breakthrough
