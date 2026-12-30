-- DEAD SIGNAL — ce que l'armure du jeu arrête d'une morsure. Réglages : config.armorGuard.
--
-- Dans le jeu, seules les balles et les explosions passent par l'armure : playerActor:onHitMelee
-- (player_controller src 4060) va droit à takeDamage. Ici :
--   morsure (scripts/bite.lua)                 dégâts et contamination réduits, l'armure s'use ;
--   griffure (controller, player:onHitMelee)   contamination réduite ; dégâts du jeu, sans usure.
-- Le crachat n'est pas concerné. Rien n'est affiché de plus : le jeu montre déjà l'usure.
--
-- API du jeu (armor.lua) : player:getArmor() ; objet { id, health, durability, owner, onBreak }.
--   L'usure suit modulateDamage (src 344) : health baisse des dégâts bruts multipliés par
--   game.difficulty:getArmorDegradeMultiplier(), puis événement DAMAGED (armure), ou onBreak()
--   et BROKEN (armure, porteur). onBreak retire l'armure ; plaque et kevlar : le kevlar reste.
local config = require('scripts/config')
local log = require('scripts/log')

local armor_guard = {}

local max, min = math.max, math.min

local function clamp(v, lo, hi) return max(lo, min(hi, v)) end

local function armorOf(player)
	if not player or type(player.getArmor) ~= 'function' then return nil end
	local ok, worn = pcall(player.getArmor, player)
	return ok and type(worn) == 'table' and worn or nil
end

--- Part d'une morsure arrêtée par l'armure portée, 0 (aucune armure) à config.armorGuard.max.
function armor_guard.share(player)
	local cfg = config.armorGuard
	if not (cfg and cfg.enabled) then return 0 end
	local worn = armorOf(player)
	if not worn then return 0 end
	local ok, share = pcall(function()
		local range = cfg.kinds[worn.id] or cfg.other
		local state = clamp(worn.health / worn.durability, 0, 1)
		return clamp(range.worn + (range.new - range.worn) * state, 0, cfg.max)
	end)
	-- share == share : une durabilité nulle donnerait « nan »
	return ok and share == share and share or 0
end

--- Ce qui passe : 1 sans armure.
function armor_guard.factor(player) return 1 - armor_guard.share(player) end

--- L'armure encaisse comme une balle de ces dégâts bruts.
local function wear(player, raw)
	local worn = armorOf(player)
	if not worn or type(worn.health) ~= 'number' then return end
	local okMult, mult = pcall(function() return game.difficulty:getArmorDegradeMultiplier() end)
	worn.health = worn.health - raw * (okMult and tonumber(mult) or 1)
	if worn.health > 0 then return events:fire(armor.EVENTS.DAMAGED, worn) end
	local owner = worn.owner or player
	worn:onBreak()
	events:fire(armor.EVENTS.BROKEN, worn, owner)
end

--- Un coup de dents : use l'armure et rend les dégâts qui passent.
function armor_guard.bite(player, raw)
	local cfg = config.armorGuard
	if not (cfg and cfg.enabled) then return raw end
	local left = raw * armor_guard.factor(player) -- l'état d'avant ce coup, comme dans le jeu
	local ok, err = pcall(wear, player, raw)
	if not ok then log.write('[armure] usure : ' .. tostring(err)) end
	return left
end

return armor_guard
