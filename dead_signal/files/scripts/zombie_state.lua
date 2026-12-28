-- DEAD SIGNAL — le « mode zombie » du menu principal : allumé ou non, d'un lancement à l'autre.
--
--   zombie_state.isActive()      -> booléen
--   zombie_state.setActive(v)    -> vrai si l'état a changé (écrit sur disque, puis prévient)
--   zombie_state.toggle()
--   zombie_state.onChange(fn)    -> fn(actif) à chaque changement
--
-- Les mods n'ont ni io ni love.filesystem.write (game/steam_envinit.lua). Leur environnement
-- nomme bien `bitser`, mais le jeu n'a aucune globale de ce nom (engine/init.lua le charge
-- sans la créer) : elle vaut nil. L'état va donc dans les préférences de mods
-- (mod_settings.cfg), par scripts/run_report.lua.
local zombie_state = {}

local storage, log
local active -- nil : pas encore lu
local listeners = {}

local gameStorage = {
	read = function() return require('scripts/run_report').readMode() end,
	write = function(value) require('scripts/run_report').writeMode(value) end,
}

local function warn(message)
	if log then log(message) end
end

--- Pour les tests et le journal : deps.storage { read, write }, deps.log.
-- Oublie l'état lu et les abonnés.
function zombie_state.reset(deps)
	deps = deps or {}
	storage, log, active, listeners = deps.storage, deps.log, nil, {}
end

function zombie_state.isActive()
	if active == nil then
		local ok, value = pcall((storage or gameStorage).read)
		if not ok then warn('mode zombie : état illisible, mode éteint : ' .. tostring(value)) end
		active = ok and value == true
	end
	return active
end

function zombie_state.setActive(value)
	value = value == true
	if value == zombie_state.isActive() then return false end
	active = value
	local ok, err = pcall((storage or gameStorage).write, value)
	if not ok then warn('mode zombie : état non enregistré : ' .. tostring(err)) end
	for _, fn in ipairs(listeners) do
		local heard, why = pcall(fn, value)
		if not heard then warn('mode zombie : abonné en panne : ' .. tostring(why)) end
	end
	return true
end

function zombie_state.toggle()
	return zombie_state.setActive(not zombie_state.isActive())
end

function zombie_state.onChange(fn)
	listeners[#listeners + 1] = fn
end

return zombie_state
