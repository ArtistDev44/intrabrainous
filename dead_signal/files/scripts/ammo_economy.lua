-- DEAD SIGNAL — économie de munitions (logique pure, sans API jeu)
--
-- Modèle complet des chargeurs et réserves avec toutes les règles de survie :
--   - aucune munition négative, aucun chargeur au-dessus de sa capacité,
--     aucune réserve au-dessus de son plafond ;
--   - un rechargement ne consomme que les cartouches réellement disponibles
--     (rechargement partiel cohérent) ;
--   - un clic à vide ne consomme rien ;
--   - un ramassage est plafonné au plafond de réserve et refusé (avec raison)
--     quand la réserve est pleine — pas de duplication ;
--   - reset() remet tout à zéro (redémarrage de run).
--
-- Le contrôleur applique les mêmes opérations au jeu via l'API réelle et
-- resynchronise ce modèle depuis l'état réel (player:getAmmo,
-- weapon:getMagRemainder) pour corriger toute dérive. Les tests unitaires
-- (tools/tests/test_ammo_economy.lua) simulent des milliers d'opérations sur
-- ce module seul.
local ammo_economy = {}
ammo_economy.__index = ammo_economy

--- Capacité totale chargée : chargeur/tube + chambre. `mag` dans ce modèle
-- représente ce total, comme `weapon.mag` dans le jeu (et non getMagRemainder,
-- qui exclut la chambre).
function ammo_economy.capacity(w)
	return w.magSize + (w.chamberAmount or 0)
end

--- Crée une économie de munitions.
-- @param cfg table config.ammo (magSize, reserveCap, startReserve, ...)
function ammo_economy.new(cfg)
	local self = setmetatable({}, ammo_economy)
	self.cfg = cfg
	-- armes : { [weaponID] = { magSize, mag, ammoID, reserveCap } }
	self.weapons = {}
	-- réserves par type de munition : { [ammoID] = nombre }
	self.reserves = {}
	-- arme active (pour totalAmmo / HUD)
	self.activeWeapon = nil
	-- journal des refus de ramassage (pour messages HUD)
	self.lastPickupRefused = nil
	return self
end

--- Ajoute une arme au modèle.
-- @param weaponID identifiant (ex 'p320')
-- @param magSize capacité du chargeur/tube hors chambre
-- @param ammoID type de munition (ex '9x19MM')
-- @param reserveCap plafond de réserve pour ce type
-- @param loaded total déjà chargé, chambre comprise (défaut : capacité totale)
-- @param chamberAmount nombre de cartouches en chambre dans la capacité totale
function ammo_economy:addWeapon(weaponID, magSize, ammoID, reserveCap, loaded, chamberAmount)
	assert(type(weaponID) == 'string', 'weaponID requis')
	assert(magSize and magSize > 0, 'magSize > 0 requis')
	assert(ammoID, 'ammoID requis')
	if self.weapons[weaponID] then
		return false, 'weapon_already_present'  -- pas de duplication d'arme
	end
	chamberAmount = chamberAmount or 0
	local capacity = magSize + chamberAmount
	loaded = loaded or capacity
	loaded = math.max(0, math.min(loaded, capacity))
	self.weapons[weaponID] = {
		magSize = magSize,
		chamberAmount = chamberAmount,
		mag = loaded,
		ammoID = ammoID,
		reserveCap = reserveCap or self.cfg.reserveCap,
	}
	if self.reserves[ammoID] == nil then
		self.reserves[ammoID] = 0
	end
	if not self.activeWeapon then
		self.activeWeapon = weaponID
	end
	return true
end

function ammo_economy:removeWeapon(weaponID)
	self.weapons[weaponID] = nil
	if self.activeWeapon == weaponID then
		self.activeWeapon = next(self.weapons)
	end
end

function ammo_economy:setActiveWeapon(weaponID)
	if self.weapons[weaponID] then
		self.activeWeapon = weaponID
		return true
	end
	return false
end

function ammo_economy:getMag(weaponID)
	local w = self.weapons[weaponID or self.activeWeapon]
	return w and w.mag or 0
end

function ammo_economy:getReserve(ammoID)
	return self.reserves[ammoID] or 0
end

--- Total de munitions de l'arme active (chargeur + réserve de son type).
function ammo_economy:totalActive()
	local w = self.weapons[self.activeWeapon]
	if not w then return 0 end
	return w.mag + (self.reserves[w.ammoID] or 0)
end

--- Tir : décrémente le chargeur si possible.
-- @return 'fired' ou 'empty' (clic à vide : aucune consommation)
function ammo_economy:fire(weaponID)
	local w = self.weapons[weaponID or self.activeWeapon]
	if not w then return 'empty' end
	if w.mag <= 0 then
		return 'empty'  -- clic à vide : pas de consommation
	end
	w.mag = w.mag - 1
	return 'fired'
end

--- Rechargement : transfère le maximum possible de la réserve vers le chargeur.
-- Rechargement partiel cohérent si la réserve est insuffisante.
-- @return nombre de cartouches transférées (0 si chargeur plein ou réserve vide)
function ammo_economy:reload(weaponID)
	local w = self.weapons[weaponID or self.activeWeapon]
	if not w then return 0 end
	local missing = ammo_economy.capacity(w) - w.mag
	if missing <= 0 then return 0 end
	local available = self.reserves[w.ammoID] or 0
	local transferred = math.min(missing, available)
	if transferred <= 0 then return 0 end
	w.mag = w.mag + transferred
	self.reserves[w.ammoID] = available - transferred
	return transferred
end

--- Ramassage de munitions : plafonné au plafond de réserve.
-- @return ajouté, refusé — ajouté = cartouches réellement ajoutées ;
--         refusé = true si la réserve était déjà pleine (message HUD "plein")
function ammo_economy:pickup(ammoID, amount)
	assert(amount and amount >= 0, 'amount >= 0 requis')
	local cap = self.cfg.reserveCap
	-- plafond spécifique à l'arme qui utilise ce type, si connue
	for _, w in pairs(self.weapons) do
		if w.ammoID == ammoID and w.reserveCap then
			cap = w.reserveCap
			break
		end
	end
	local current = self.reserves[ammoID] or 0
	if current >= cap then
		self.lastPickupRefused = { ammoID = ammoID, reason = 'full' }
		return 0, true
	end
	local added = math.min(amount, cap - current)
	self.reserves[ammoID] = current + added
	if added < amount then
		self.lastPickupRefused = { ammoID = ammoID, reason = 'partial' }
		return added, false
	end
	self.lastPickupRefused = nil
	return added, false
end

--- Vérifie si un ramassage serait refusé (pour afficher le message avant).
function ammo_economy:wouldRefusePickup(ammoID)
	local cap = self.cfg.reserveCap
	for _, w in pairs(self.weapons) do
		if w.ammoID == ammoID and w.reserveCap then
			cap = w.reserveCap
			break
		end
	end
	return (self.reserves[ammoID] or 0) >= cap
end

--- Alerte munitions basses : total de l'arme active sous le seuil.
function ammo_economy:isLowAmmo()
	return self:totalActive() < self.cfg.lowAmmoAlert
end

--- Resynchronise le modèle depuis l'état réel du jeu (anti-dérive).
-- @param weaponID arme concernée
-- @param realMag chargeur réel lu dans le jeu
-- @param realReserve réserve réelle lue dans le jeu (pour le type de l'arme)
function ammo_economy:syncFromGame(weaponID, realMag, realReserve)
	local w = self.weapons[weaponID]
	if not w then return end
	if realMag ~= nil then
		w.mag = math.max(0, math.min(realMag, ammo_economy.capacity(w)))
	end
	if realReserve ~= nil then
		self.reserves[w.ammoID] = math.max(0, math.min(realReserve, w.reserveCap or self.cfg.reserveCap))
	end
end

--- Remet tout à zéro (redémarrage de run) puis ré-applique le loadout initial.
function ammo_economy:reset()
	self.weapons = {}
	self.reserves = {}
	self.activeWeapon = nil
	self.lastPickupRefused = nil
	-- loadout initial : pistolet chargé au maximum (chargeur + chambre) et
	-- réserve de départ, tous deux plafonnés par les valeurs réelles configurées.
	local cfg = self.cfg
	local chamber = cfg.chamberAmount or 0
	self:addWeapon(cfg.pistolWeaponID, cfg.magSize, cfg.pistolAmmoID,
		cfg.reserveCap, cfg.magSize + chamber, chamber)
	self.reserves[cfg.pistolAmmoID] = math.min(cfg.startReserve, cfg.reserveCap)
end

--- État sérialisable pour le HUD / debug.
function ammo_economy:getState()
	local out = { weapons = {}, reserves = {}, activeWeapon = self.activeWeapon }
	for id, w in pairs(self.weapons) do
		out.weapons[id] = {
			mag = w.mag, magSize = w.magSize, ammoID = w.ammoID,
			chamberAmount = w.chamberAmount or 0, reserveCap = w.reserveCap,
		}
	end
	for id, n in pairs(self.reserves) do
		out.reserves[id] = n
	end
	return out
end

return ammo_economy
