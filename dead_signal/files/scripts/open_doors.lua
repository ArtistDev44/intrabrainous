-- DEAD SIGNAL — en mode zombie, aucune porte n'arrête le joueur : ni carte, ni clé, ni verrou.
--
-- Et aucune n'est incassable : les infectés les défoncent toutes (scripts/barricade.lua).
-- Les cartes de sécurité restent dans le décor et les objectifs qui les demandent se terminent
-- comme avant, elles ne ferment simplement plus rien.
--
-- API réelle, par désassemblage :
--   door.setLocked (door.lua:537) ne reverrouille plus une porte dont lockBroken est vrai : une
--     scène ou un objectif qui la refermerait à clé n'y peut plus rien.
--   keycard_door.verifyKeycard (8) laisse passer dès que lockBroken est vrai, sans carte.
--   keycard_door.getShouldPreventBashOpen (26) refuse le coup de pied à qui n'a pas la carte.
--   door.takeDoorDamage (418) : unbreakable, jamais détruite ; elle s'ouvre quand même.
--
-- Restent telles quelles : les fausses portes, les ascenseurs et la sortie de la planque, qui ne
-- mènent nulle part. Une porte de garage s'ouvre à sa poignée, comme dans le jeu.
-- ANTIDOTE et SOURDINE gardent leurs portes : une carte par étage, des grilles que le récit
-- ouvre une à une. C'est leur trajet.
local log = require('scripts/log')
local door_breach = require('scripts/door_breach')

local open_doors = {}

open_doors.CLASSES = { door = true, keycard_door = true, door_sliding = true }

local function never() return false end

--- Cette carte garde-t-elle ses portes fermées ?
function open_doors.keeps(mapID)
	return require('scripts/antidote').isMap(mapID) == true
		or require('scripts/sourdine_campaign').isMap(mapID) == true
end

--- Ouvre une porte à tous. @return vrai si elle demandait une clé, une carte ou un outil
function open_doors.free(mapID, door)
	if type(door) ~= 'table' or not open_doors.CLASSES[door.class] then return false end
	local shut = door.locked == true or door.class == 'keycard_door' and not door.lockBroken
	if door.locked and type(door.setLocked) == 'function' then door:setLocked(false) end
	door.locked, door.lockBroken, door.unbreakableWhenLocked = false, true, false
	if door.class == 'keycard_door' then door.getShouldPreventBashOpen = never end
	-- une scène ou un objectif la cherche par son nom : elle s'ouvre, mais ne disparaît pas
	door.unbreakable = door_breach.protected(mapID, door)
	return shut
end

--- Au chargement d'une carte. @return nombre de portes rendues au joueur
function open_doors.apply(world, mapID)
	if not world or open_doors.keeps(mapID) then return 0 end
	local count = 0
	for _, object in ipairs(world.objects or {}) do
		local ok, freed = pcall(open_doors.free, mapID, object)
		if not ok then log.write('portes ouvertes : ' .. tostring(freed))
		elseif freed then count = count + 1 end
	end
	return count
end

return open_doors
