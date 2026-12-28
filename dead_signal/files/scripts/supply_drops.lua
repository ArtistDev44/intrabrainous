-- DEAD SIGNAL — largages de ravitaillement (modèle pur + intégration défensive)
--
-- Règles (config.ammo) :
--   - un seul largage de ravitaillement par intermission, position valide
--     partiellement aléatoire ;
--   - drops de zombies selon dropChance/dropMin/dropMax par catégorie ;
--   - disparition après dropLifetime (45 s) avec clignotement pendant
--     dropBlinkTime (5 s) si le moteur le permet ;
--   - plafond maxDropsOnGround ; fusion des ramassages au même endroit ;
--   - jamais de duplication : pickup() retire le drop du modèle.
--
-- Un drop est soit logique (rien à l'écran, donné par pickup), soit une boîte du
-- jeu dans drop.obj (ammo_pickup, global_mode.placeCrate). Le contenu d'une
-- boîte n'appartient qu'à elle : le jeu ou le mod la font ramasser, mais c'est
-- toujours ammo_pickup.pickUp qui donne et qui déduit (ammo_pickup.lua:134).
-- Le modèle ne garde pour elle que la durée de vie et le plafond.
local supply_drops = {}
supply_drops.__index = supply_drops

function supply_drops.new(cfg, rng)
	local self = setmetatable({}, supply_drops)
	self.cfg = cfg
	self.rng = rng or math.random
	self.drops = {}       -- { id = {x, y, ammoID, amount, timeLeft, blinking} }
	self.nextId = 1
	self.totalSpawned = 0
	self.totalExpired = 0
	self.totalPicked = 0
	return self
end

--- Tente de fusionner avec un drop existant au même endroit et même type.
local function tryMerge(self, x, y, ammoID, amount)
	for id, d in pairs(self.drops) do
		if not d.obj and d.ammoID == ammoID
			and math.abs(d.x - x) < 24 and math.abs(d.y - y) < 24 then
			d.amount = d.amount + amount
			d.timeLeft = self.cfg.dropLifetime  -- rafraîchit la durée de vie
			return id
		end
	end
	return nil
end

--- Crée un drop. Retourne l'id, ou nil si le plafond est atteint.
function supply_drops:spawn(x, y, ammoID, amount)
	assert(amount and amount > 0, 'amount > 0 requis')
	local merged = tryMerge(self, x, y, ammoID, amount)
	if merged then
		return merged, true  -- fusionné
	end
	local count = 0
	for _ in pairs(self.drops) do count = count + 1 end
	if count >= self.cfg.maxDropsOnGround then
		return nil, false  -- plafond atteint : pas de duplication, pas de suppression silencieuse
	end
	local id = self.nextId
	self.nextId = self.nextId + 1
	self.drops[id] = {
		x = x, y = y, ammoID = ammoID, amount = amount,
		timeLeft = self.cfg.dropLifetime, blinking = false,
	}
	self.totalSpawned = self.totalSpawned + 1
	return id, false
end

--- La boîte a-t-elle été ramassée ou retirée ? entity:remove() pose
-- `_isValid = false` (entity.lua:2181).
local function emptied(d)
	return d.obj ~= nil and d.obj._isValid == false
end

--- Fait vieillir les drops. Retourne la liste des ids expirés.
function supply_drops:update(dt)
	local expired = {}
	for id, d in pairs(self.drops) do
		if emptied(d) then
			self.drops[id] = nil
			self.totalPicked = self.totalPicked + 1
		end
	end
	for id, d in pairs(self.drops) do
		d.timeLeft = d.timeLeft - dt
		d.blinking = d.timeLeft <= self.cfg.dropBlinkTime
		if d.timeLeft <= 0 then
			expired[#expired + 1] = id
		end
	end
	for _, id in ipairs(expired) do
		local obj = self.drops[id].obj
		if obj then pcall(obj.remove, obj) end
		self.drops[id] = nil
		self.totalExpired = self.totalExpired + 1
	end
	return expired
end

--- Ramasse un drop : retourne {ammoID, amount} et le retire (pas de duplication).
function supply_drops:pickup(id)
	local d = self.drops[id]
	if not d then return nil end
	self.drops[id] = nil
	self.totalPicked = self.totalPicked + 1
	return { ammoID = d.ammoID, amount = d.amount, x = d.x, y = d.y }
end

--- Fait ramasser au joueur les boîtes à portée, par la méthode du jeu : elle
-- s'arrête à la réserve maximale et laisse le reste dans la boîte. Le jeu ne
-- le fait seul qu'avec son mutator « autograbammo » (difficulty.lua:755).
-- Retourne true si des munitions ont changé de mains.
function supply_drops:grabBoxes(player, x, y, radius)
	local taken = false
	for id, d in pairs(self.drops) do
		if d.obj and not emptied(d) and (d.x - x) ^ 2 + (d.y - y) ^ 2 <= radius ^ 2 then
			local before = d.obj:getAmmoAmount()
			d.obj:attemptAutoGrab(player)
			if emptied(d) then
				self.drops[id] = nil
				self.totalPicked = self.totalPicked + 1
				taken = true
			elseif d.obj:getAmmoAmount() < before then
				taken = true
			end
		end
	end
	return taken
end

--- Drop le plus proche d'une position dans un rayon donné (pour ramassage auto).
-- accept(drop), facultatif : ne retient que les drops pour lesquels il est vrai.
function supply_drops:nearest(x, y, radius, accept)
	local best, bestD = nil, radius
	for id, d in pairs(self.drops) do
		local dist = math.sqrt((d.x - x) ^ 2 + (d.y - y) ^ 2)
		if dist <= bestD and (not accept or accept(d)) then
			bestD = dist
			best = id
		end
	end
	return best
end

--- Nombre de drops au sol.
function supply_drops:count()
	local n = 0
	for _ in pairs(self.drops) do n = n + 1 end
	return n
end

--- Tire un drop de zombie selon la catégorie (chance + quantité aléatoires).
-- Retourne nil si pas de drop, sinon {ammoID, amount}.
function supply_drops:rollZombieDrop(category, zcfg, difficultyDropMult)
	local chance = (zcfg.dropChance or 0) * (difficultyDropMult or 1)
	if self.rng() > chance then return nil end
	local lo = zcfg.dropMin or 1
	local hi = zcfg.dropMax or lo
	local amount = lo + math.floor(self.rng() * (hi - lo + 1))
	if amount <= 0 then return nil end
	return { ammoID = self.cfg.pistolAmmoID, amount = amount }
end

--- Contenu d'un largage d'intermission. Un meme largage peut contenir deux
-- types de munitions ; le 12G n'apparait qu'apres le deblocage du fusil.
-- Fonction pure pour verifier les arrondis et les multiplicateurs de difficulte.
function supply_drops.intermissionLoadout(cfg, shotgunUnlocked, difficultyDropMult)
	local mult = tonumber(difficultyDropMult) or 1
	if mult <= 0 then return {} end
	local function scaled(base)
		base = tonumber(base) or 0
		if base <= 0 then return 0 end
		return math.max(1, math.floor(base * mult + 0.5))
	end
	local items = {}
	local pistol = scaled(cfg.intermissionPistolDrop)
	if pistol > 0 then
		items[#items + 1] = { ammoID = cfg.pistolAmmoID, amount = pistol }
	end
	if shotgunUnlocked then
		local shotgun = scaled(cfg.intermissionShotgunDrop)
		if shotgun > 0 then
			items[#items + 1] = { ammoID = cfg.shotgunAmmoID, amount = shotgun }
		end
	end
	return items
end

--- Position de largage d'intermission : autour du joueur, distance aleatoire
-- dans [minDist, maxDist], angle aleatoire (partiellement aléatoire).
-- points : emplacements reliés au joueur à pied (global_mode.reachablePoints).
-- Donnés, ils sont les seuls possibles ; aucun à bonne distance, le largage
-- tombe aux pieds du joueur. Sans eux, l'angle tiré ignore les murs.
function supply_drops:rollSupplyPosition(playerX, playerY, minDist, maxDist, points)
	if points then
		local fit = {}
		for _, point in ipairs(points) do
			local dist = math.sqrt((point.x - playerX) ^ 2 + (point.y - playerY) ^ 2)
			if dist >= minDist and dist <= maxDist then fit[#fit + 1] = point end
		end
		local point = fit[1 + math.floor(self.rng() * #fit)] or fit[#fit]
		if point then return point.x, point.y end
		return playerX, playerY
	end
	local ang = self.rng() * 2 * math.pi
	local dist = minDist + self.rng() * (maxDist - minDist)
	return playerX + math.cos(ang) * dist, playerY + math.sin(ang) * dist
end

--- Remet à zéro (redémarrage).
function supply_drops:reset()
	self.drops = {}
	self.nextId = 1
	self.totalSpawned = 0
	self.totalExpired = 0
	self.totalPicked = 0
end

return supply_drops
