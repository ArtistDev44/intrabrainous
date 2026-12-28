-- DRONE : branchements au démarrage du jeu, pendant le main.lua (textures et sons s'y
-- chargent). Chaque étape est isolée : un refus est journalisé, le jeu continue.
local bootstrap = {}

local function step(name, fn)
	local ok, err = pcall(fn)
	if not ok then print('[DRONE] ' .. name .. ' : ' .. tostring(err)) end
	return ok
end

--- La touche apparaît dans Options > Commandes ; le jeu la sauvegarde avec les autres.
-- Une touche déjà choisie par le joueur est gardée. N prise ailleurs (Extended Arsenal la
-- demande aussi) : J, puis K.
function bootstrap.bindKey(controller, texts)
	local function bind(command, label, slot, choices)
		keyBinding:addCommandName(command, texts.get(label))
		if keyBinding.COMMANDS then keyBinding.COMMANDS[slot] = command end
		if (keyBinding.assignedKeys or {})[choices[1]] == false then
			if keyBinding.DEFAULT_KEYS then keyBinding.DEFAULT_KEYS[command] = choices[1] end
			return -- retirée par le joueur : respecté
		end
		local claimed = {}
		for other, key in pairs(keyBinding.DEFAULT_KEYS or {}) do
			if other ~= command then claimed[key] = true end
		end
		for _, key in ipairs(choices) do
			if not claimed[key] and (keyBinding.assignedKeys or {})[key] == nil then
				if keyBinding.DEFAULT_KEYS then keyBinding.DEFAULT_KEYS[command] = key end
				if keyBinding:getCommandKey(command) == nil then keyBinding:attemptBind(key, command) end
				return
			end
		end
	end
	bind(controller.COMMAND, 'MODDRONE_KEY', 'MOD_DRONE', { controller.KEY, 'j', 'k' })
	bind(controller.HOVER, 'MODDRONE_KEY_HOVER', 'MOD_DRONE_HOVER', { controller.HOVER_KEY, 'i', 'o' })
	bind(controller.WHEEL, 'MODDRONE_KEY_WHEEL', 'MOD_DRONE_WHEEL', { controller.WHEEL_KEY, 'y', 'u' })
end

--- La logique suit les images de jeu : rien n'avance en pause ni dans les menus.
function bootstrap.hook(controller, draw)
	local original = game.updateDynamicObjects
	local failed
	game.updateDynamicObjects = function(dt, ...)
		local a, b = original(dt, ...)
		local ok, err = pcall(function()
			draw.attach()
			controller.update(dt)
		end)
		if not ok and err ~= failed then
			failed = err
			print('[DRONE] ERREUR en jeu : ' .. tostring(err))
		end
		return a, b
	end
end

function bootstrap.start()
	local texts = require('localization/texts')
	local controller = require('scripts/controller')
	texts.register()
	step('sons', function() require('scripts/sounds').register() end)
	-- Sans l'état de pilotage, l'objet ne doit pas exister.
	if not step('pilotage', function() require('scripts/state').register() end) then return false end
	if not step('objet', function() assert(require('scripts/gadget').install(), 'non enregistré') end) then
		return false
	end
	step('touche', function() bootstrap.bindKey(controller, texts) end)
	-- Menu Debug d'un autre mod : `game` est la seule table partagée entre les mods.
	step('essais', function() game.modDrone = { crashTest = controller.crashTest } end)
	step('commandes', function()
		inputService:addHandler(controller.handler, controller.INPUT_DEPTH)
		inputService:addHandler(controller.wheelFirst, controller.wheelFirst.INPUT_DEPTH)
	end)
	step('aide des touches', function() require('scripts/help_card').install(require('scripts/help_sheet')) end)
	step('boucle', function() bootstrap.hook(controller, require('scripts/draw')) end)
	step('événements', function()
		local receiver = {}
		function receiver:handleEvent(event)
			if event == game.EVENTS.RETURNED_TO_MAIN_MENU then controller.hardReset()
			else controller.reset() end
		end
		bootstrap.receiver = receiver
		local list = { game.EVENTS.RESET_STARTED }
		if game.EVENTS.RETURNED_TO_MAIN_MENU then list[2] = game.EVENTS.RETURNED_TO_MAIN_MENU end
		events:addDirectReceiver(receiver, list, 'handleEvent')
	end)
	-- Partie faite avec Dead Signal puis reprise sans lui.
	step('armes absentes', function() require('scripts/orphans').install() end)
	-- Le tir du personnage (électrocution armée) : le signal que le jeu envoie à chaque coup.
	step('tir', function()
		local listener = {}
		function listener:handleEvent(_, weapon)
			local ok, err = pcall(controller.onShot, weapon)
			if not ok then print('[DRONE] tir : ' .. tostring(err)) end
		end
		bootstrap.shots = listener
		events:addDirectReceiver(listener, { playerActor.EVENTS.FIRED_WEAPON }, 'handleEvent')
	end)
	print('[DRONE] mod chargé, version ' .. require('scripts/config').modVersion)
	return true
end

return bootstrap
