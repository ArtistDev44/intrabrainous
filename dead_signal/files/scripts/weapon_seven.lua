-- DEAD SIGNAL — « Weapon #7 » : la touche de la septième case d'arme.
--
-- Le jeu s'arrête à WEAPON6 alors que le katana et le drone font une septième case. La commande
-- est ajoutée à celles du jeu : listée dans Options > Commandes juste sous « Weapon #6 »,
-- réattribuable et enregistrée par le jeu avec ses autres touches.
--
-- API, lues dans les dumps :
--   engine/key_binding : addCommandName, commandNameOrder (ordre de la liste des réglages),
--     COMMANDS, DEFAULT_KEYS[commande] (« touches par défaut »), assignedKeys (false : touche
--     libérée par le joueur), getCommandKey, attemptBind(touche, commande),
--     assignCallbackToCommand
--   game/key_binds.lua : le rappel de WEAPON1..6 est game.playerActor:attemptSelectWeapon
--   player_controller.lua : playerActor.mapCommandToWeapon(commande, case), sans « : »
-- Les préférences sont lues avant les mods (game.lua) : un choix enregistré est déjà là.
local seven = {}

local log = require('scripts/log')

seven.COMMAND = 'weapon7'
seven.KEY = '7'
seven.SLOT = 7

--- Le libellé du jeu pour la sixième arme, dans sa langue, avec un 7.
function seven.label()
	local six = _T and _T('KEY_BINDING_WEAPON6', 'Weapon #6') or 'Weapon #6'
	local text, count = tostring(six):gsub('6', '7', 1)
	return count == 1 and text or 'Weapon #7'
end

local function place(order)
	for i = #order, 1, -1 do
		if order[i] == seven.COMMAND then table.remove(order, i) end
	end
	for i, command in ipairs(order) do
		if command == 'weapon6' then return table.insert(order, i + 1, seven.COMMAND) end
	end
	table.insert(order, seven.COMMAND)
end

local function select(command)
	local player = game and game.playerActor
	if player and player.attemptSelectWeapon then player:attemptSelectWeapon(command) end
end

--- Sans risque à rappeler. @return vrai si la touche est en place
function seven.install()
	if not (keyBinding and keyBinding.addCommandName and keyBinding.commandNameOrder) then
		return false
	end
	local class = playerActor
	if not class then
		local player = getPlayerActor and getPlayerActor()
		class = player
	end
	if not (class and class.mapCommandToWeapon) then return false end
	local id = seven.COMMAND
	keyBinding:addCommandName(id, seven.label())
	keyBinding.commandNames[id] = seven.label()
	place(keyBinding.commandNameOrder)
	if keyBinding.COMMANDS then keyBinding.COMMANDS.WEAPON7 = id end
	if keyBinding.DEFAULT_KEYS then keyBinding.DEFAULT_KEYS[id] = seven.KEY end
	class.mapCommandToWeapon(id, seven.SLOT)
	keyBinding:assignCallbackToCommand(id, select)
	-- assignedKeys[touche] nil : jamais prise ni libérée par le joueur.
	if not keyBinding:getCommandKey(id) and keyBinding.assignedKeys[seven.KEY] == nil then
		keyBinding:attemptBind(seven.KEY, id)
	end
	log.write('[DS] touche « ' .. seven.label() .. ' » ajoutée')
	return true
end

return seven
