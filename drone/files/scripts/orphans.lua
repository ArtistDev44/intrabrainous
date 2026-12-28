-- DRONE : une partie faite avec un autre mod (l'arbalète de Dead Signal) puis
-- reprise sans lui. Une arme au sol ou en poche devient un SF19 (weapons:instantiate), mais
-- son nom resté dans les listes d'équipement fait planter le jeu : changement de niveau
-- (playthrough_record : registeredByID[id].carriesOverLevels) et menu d'équipement
-- (getData(id).selectableMods). On l'en retire tant que l'arme n'existe pas ; l'achat reste
-- noté, l'arme revient si le mod est réactivé.
local orphans = {}
orphans.ID = 'ds_crossbow'

--- Sélection du menu : une case par rang, puis munitions et accessoires rangés par arme.
local function cleanLoadout(loadout, id)
	if type(loadout) ~= 'table' then return end
	for slot, weapon in pairs(loadout) do
		if weapon == id then loadout[slot] = nil end
	end
	for _, key in ipairs({ 'ammo', 'mods' }) do
		if type(loadout[key]) == 'table' then loadout[key][id] = nil end
	end
end

--- Sans effet quand le mod est là : quel que soit l'ordre de chargement, on regarde au
-- moment de la partie.
function orphans.clean()
	local id = orphans.ID
	if not (weapons and weapons.registeredByID) or weapons.registeredByID[id] then return false end
	local playthrough = game.playthrough
	local last = playthrough and playthrough.lastLevelLoadout
	local carried = last and last.weapons
	for i = #(carried or {}), 1, -1 do
		if carried[i].id == id then table.remove(carried, i) end
	end
	cleanLoadout(game.levelStartData and game.levelStartData.loadout, id)
	cleanLoadout(game.worldObject and game.worldObject.savedLoadout, id)
	cleanLoadout(loadoutSelectionMenu and loadoutSelectionMenu.savedLoadout, id)
	return true
end

local receiver = {}
function receiver:handleEvent()
	local ok, err = pcall(orphans.clean)
	if not ok then print('[DRONE] arme d’un mod absent : ' .. tostring(err)) end
end

--- Partie relue (FINISHED_LOAD) ou niveau chargé (MAP_LOADED).
function orphans.install()
	events:addDirectReceiver(receiver, { game.EVENTS.FINISHED_LOAD, game.EVENTS.MAP_LOADED },
		'handleEvent')
end

return orphans
