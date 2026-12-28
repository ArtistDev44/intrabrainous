-- DRONE : l'explosion de la grenade à fragmentation du jeu (boule de feu, fumée, éclair,
-- ondes de choc, son, trace au sol), demandée au moteur. Elle ne fait que se montrer : ni
-- dégâts, ni éclats, ni bruit pour les ennemis. La classe et ses images sont chargées avec
-- le jeu, qu'on ait une grenade ou non.
local boom = {}

--- false : le jeu n'a pas pu la montrer, à l'appelant d'en dessiner une.
function boom.play(x, y)
	local found, class = pcall(function() return objects.getClassData('frag_grenade') end)
	if not found or type(class) ~= 'table' then return false, false end
	if not pcall(function() class:createExplosionEffect(x, y) end) then return false, false end
	local heard = pcall(function() sound:playWorld(class:getBlastSound(x, y), nil, x, y) end)
	pcall(function() game.createScorchMark(x, y, class.scorchMarks) end)
	return true, heard
end

return boom
