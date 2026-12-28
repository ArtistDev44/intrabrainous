-- DRONE : sons originaux (tools/generate_assets.py). Enregistrés pendant le main.lua, seul
-- moment où les chemins relatifs du mod se résolvent. Aucun son n'est joué en boucle par le
-- moteur : le moteur (1 s) est rejoué par le mod, rien ne peut rester coincé.
local sounds_ = {}

local LIST = {
	mod_drone_motor = { 'drone_motor', 0.28 }, mod_drone_motor_silent = { 'drone_motor', 0.1 },
	mod_drone_takeoff = { 'drone_takeoff', 0.45 }, mod_drone_land = { 'drone_land', 0.4 },
	mod_drone_select = { 'drone_select', 0.4 }, mod_drone_mark = { 'drone_mark', 0.45 },
	mod_drone_deny = { 'drone_deny', 0.45 }, mod_drone_arm = { 'drone_arm', 0.4 },
	mod_drone_beacon = { 'drone_beacon', 0.6 }, mod_drone_zap = { 'drone_zap', 0.7 },
	mod_drone_blast = { 'drone_blast', 1 }, mod_drone_battery = { 'drone_battery', 0.45 },
	mod_drone_static = { 'drone_static', 0.4 },
}
sounds_.LIST = LIST

function sounds_.register()
	local effects
	pcall(function() effects = sound.VOLUME_TYPES.EFFECTS end)
	for name, spec in pairs(LIST) do
		local ok, err = pcall(register.newSoundData, { name = name,
			sound = { 'sounds/' .. spec[1] .. '.ogg' }, soundType = 'static', looping = false,
			volume = spec[2], volumeType = effects, maxDistance = 1200, fadeDistance = 500 }, 2)
		if not ok then print('[DRONE] son ' .. name .. ' : ' .. tostring(err)) end
	end
end

function sounds_.play(name, x, y)
	pcall(function()
		if x then sound:playWorld('mod_drone_' .. name, nil, x, y) else sound:play('mod_drone_' .. name) end
	end)
end

return sounds_
