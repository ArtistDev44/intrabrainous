-- DEAD SIGNAL — portes d'ANTIDOTE et de QUARANTAINE dans les sauvegardes d'avant leur correction.
--
-- Plusieurs portes ont changé de charnière : leur battant ouvert barrait le passage. Une
-- autre a disparu, avec sa cloison. Au chargement, le jeu reprend la charnière de la carte
-- actuelle, mais tourne le battant à l'angle sauvegardé : une porte fermée se retrouve à
-- côté de son cadre, dans le mur. On la remet dans son cadre, et on retire celle que la
-- carte n'a plus. Une porte ouverte ou en mouvement reste telle quelle : elle se referme
-- à sa nouvelle place. Sans effet sur une partie neuve ; rien n'est ajouté à la sauvegarde.
--
-- API du jeu, prouvée dans _reference/api_dump (ligne du code du jeu) :
--   game/world/world.lua:956 getObjects ; 4537 mapObjectDataBySMI : les objets de la carte
--     actuelle, par id. getMapObjectData (4590), lui, répond aussi pour une porte que seule la
--     sauvegarde connaît ;
--   game/objects/door.lua:2407 loadRuntime : angle, charnière et sens viennent de la carte
--     (loadDoorData), _curAng de la sauvegarde ; 2427 postLoad : tourne le battant à _curAng,
--     sinon à l'angle de la carte, puis refait sa place dans la grille de déplacement et
--     dans les ombres ; 1074 : les cases gardées dans pfGridUpdateIndexes ne sont
--     recalculées que si la liste est vide ; 844 remove : retire corps, ombre, obstacle, image ;
--   game/entity.lua:2260 setCanSave, 2170 handleObjectRemove : sans lui, une porte retirée
--     revient à chaque retour à la dernière sauvegarde ;
--   game/shadowmapping/shadowmapping.lua:1724 makeLightsRender, comme door.lua:1274 update.
local map_repairs = {}

local antidote = require('scripts/antidote')
local config = require('scripts/config')
local log = require('scripts/log')

local function repair(world, door)
	if not world.mapObjectDataBySMI[door.id] then
		door:setCanSave(false)
		door:remove()
	elseif door.body and not door.opened and not door.moving
		and math.cos(door.body:getAngle() - door.closedRotationRad) < 0.99 then
		door._curAng, door.pfGridUpdateIndexes = nil, nil
		door:postLoad()
	else
		return false
	end
	local size = door.width
	shadowMapping:makeLightsRender(door.x - size / 2, door.y - size / 2, size, size)
	return true
end

--- À chaque chargement et à chaque retour à la dernière sauvegarde (controller:onMapLoaded).
-- @return nombre de portes corrigées
function map_repairs.apply(world, mapID)
	if not (antidote.isMap(mapID) or config.isQuarantineMap(mapID)) then return 0 end
	local count = 0
	local ok, err = pcall(function()
		local objects = world:getObjects()
		for i = #objects, 1, -1 do -- à rebours : remove() raccourcit la liste
			if objects[i].DOOR and repair(world, objects[i]) then count = count + 1 end
		end
	end)
	if not ok then log.write('[DS] portes de la carte ERREUR : ' .. tostring(err)) end
	if count > 0 then log.write('[DS] portes de la carte corrigees : ' .. count) end
	return count
end

return map_repairs
