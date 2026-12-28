-- DRONE : les indications de touches, avec l'invite du jeu (HUDKeyPrompt, celle de
-- « Ouvrir » et « Passer ») : même habillage, icônes de manette, changement de périphérique.
-- Un élément par indication, tué dès qu'elle ne sert plus, et tous au changement de carte,
-- à la mort et au menu.
local controller = require('scripts/controller')
local texts = require('localization/texts')
local config = require('scripts/config')
local prompts = {}
local OWN = { hack = 'MODDRONE_USE_HACK', perch = 'MODDRONE_PERCH_HERE', molotov = 'MODDRONE_USE_MOLOTOV' }
local live, broken = {}, false

local function alive(element)
	local ok, valid = pcall(function() return element:isValid() end)
	return not ok or valid ~= false
end

local function kill(id)
	local entry = live[id]
	live[id] = nil
	if entry and alive(entry.element) then pcall(function() entry.element:kill() end) end
end

function prompts.clear()
	for id in pairs(live) do kill(id) end
end

--- false : le jeu ne fournit pas ses invites, le mod écrit les touches lui-même.
function prompts.available() return not broken end

function prompts.get(id) return live[id] and live[id].element end

local function keyName(command)
	local ok, name = pcall(function()
		return keyBinding:getShortCommandKey(keyBinding.COMMANDS[command] or command)
	end)
	return ok and type(name) == 'string' and name
		or (command == controller.HOVER and 'H' or command == controller.WHEEL and 'T' or 'N')
end

--- Ce qu'il faut montrer maintenant. command : touche du jeu ; key : touche du mod.
local function wanted()
	local list = {}
	local state = controller.state
	local d, p = state.drone, getPlayerActor()
	if not d or not p or state.world ~= game.worldObject or state.crash
		or controller.inScene() or not controller.equipped(p) then return list end
	local function add(entry) list[#list + 1] = entry end
	if d.status == 'flying' then
		add({ id = 'back', key = controller.COMMAND, joy = 'b', text = 'MODDRONE_BACK' })
		add({ id = 'fast', command = 'SPRINT', text = 'MODDRONE_FAST' })
		-- Le texte suit la capacité choisie.
		local action = config.actions[d.action]
		local leave = action == 'perch' and 'MODDRONE_PERCH_HERE'
			or action == 'electro' and #d.targets > 0 and d.electro > 0 and 'MODDRONE_ARM' or 'MODDRONE_LEAVE'
		add({ id = 'leave', key = controller.HOVER, joy = 'y', text = leave })
		if not OWN[action] then add({ id = 'aim', command = 'AIM', text = 'MODDRONE_AIM' }) end
		add({ id = 'fire', command = 'FIRE', text = OWN[action] or 'MODDRONE_FIRE' })
		add({ id = 'wheel', key = controller.WHEEL, joy = 'rightshoulder', text = 'MODDRONE_WHEEL' })
	elseif state.launch or state.stow then
		return list
	elseif d.status == 'hover' and not controller.ground() then
		add({ id = 'pilot', key = controller.COMMAND, joy = 'rightstick', text = 'MODDRONE_PILOT' })
		add({ id = 'recall', key = controller.HOVER, joy = 'y', text = d.route and 'MODDRONE_STOP' or 'MODDRONE_RECALL' })
	else
		local near = controller.ground()
		if near and not near.why then
			local at = { x = near.drone.x, y = near.drone.y }
			add({ id = 'pickup', key = controller.COMMAND, joy = 'a', text = 'MODDRONE_PICKUP', at = at, row = 0 })
			if near.fly then
				add({ id = 'takeoff', key = controller.HOVER, joy = 'y',
					text = d.status == 'hover' and 'MODDRONE_PILOT_NEAR' or 'MODDRONE_TAKEOFF', at = at, row = 1 })
			end
		end
	end
	return list
end

local function place(entry, spec, index, total)
	local element = entry.element
	local w, h = tonumber(element.w) or 0, tonumber(element.h) or 0
	if spec.at then
		-- Centrée sous le drone ; les décalages sont en unités d'interface.
		local unit = _S(100) / 100
		entry.at.x, entry.at.y = spec.at.x, spec.at.y
		local x, y = -w * 0.5 / unit, 26 + spec.row * (h / unit + 4)
		if entry.x ~= x or entry.y ~= y then
			entry.x, entry.y = x, y
			element:setCenterObject(entry.at, x, y)
		end
		return
	end
	-- À droite de l'écran, empilées au-dessus des cartouches.
	local W, H = love.graphics.getWidth(), love.graphics.getHeight()
	local x, y = math.floor(W - _S(20) - w), math.floor(H - _S(70) - (total - index + 1) * (h + _S(4)))
	if entry.sx ~= x or entry.sy ~= y then
		entry.sx, entry.sy = x, y
		element:setPos(x, y)
	end
end

local function show(spec, index, total)
	local entry = live[spec.id]
	if entry and not alive(entry.element) then live[spec.id], entry = nil, nil end
	if not entry then
		local element = gui.create('HUDKeyPrompt')
		entry = { element = element, at = {} }
		live[spec.id] = entry -- d'abord : une panne plus bas doit pouvoir le tuer
		if spec.command then element:setCommand(keyBinding.COMMANDS[spec.command]) end
		pcall(function() element:addDepth(game.playerActor.UI_PROMPTS_DEPTH) end)
		game.addHUDElement(element)
	end
	if spec.key then
		local key = keyName(spec.key)
		if entry.key ~= key or entry.joy ~= spec.joy then
			entry.key, entry.joy = key, spec.joy
			entry.element:setBinding(key, spec.joy)
		end
	end
	local text = texts.get(spec.text)
	if entry.text ~= text then
		entry.text = text
		entry.element:setText(text)
	end
	place(entry, spec, index, total)
end

--- À chaque image de jeu.
function prompts.sync()
	if broken then return end
	local ok, err = pcall(function()
		local list, keep = wanted(), {}
		for i, spec in ipairs(list) do
			keep[spec.id] = true
			show(spec, i, #list)
		end
		for id in pairs(live) do
			if not keep[id] then kill(id) end
		end
	end)
	if not ok then
		broken = true
		prompts.clear()
		print('[DRONE] invites du jeu indisponibles : ' .. tostring(err))
	end
end

return prompts
