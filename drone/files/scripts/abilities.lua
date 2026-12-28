-- DRONE : les appels au jeu des capacités : piratage d'une lampe ou d'une caméra, accroche
-- à un mur, cocktail Molotov. Tout est protégé : un refus du moteur rend false ou nil.
--   lampes   : objects/ceiling_lamp.lua (et floor_lamp), la panne du disrupteur
--   caméras  : objects/security_camera.lua, la même panne
--   cocktail : objects/molotov_thrown.lua, resolveExplosion, pas à pas
local config = require('scripts/config')
local abilities = {}

abilities.LAMPS = { ceiling_lamp = true, floor_lamp = true }
abilities.CAMERAS = { security_camera = true }

local function log(msg) print('[DRONE] ' .. tostring(msg)) end

function abilities.center(object)
	local ok, x, y = pcall(object.getCenter, object)
	if not (ok and x and y) then x, y = object.x, object.y end
	return x, y
end

local function collect(w, class, list)
	local ok, found = pcall(function() return w:getObjectsByClass(class) end)
	if ok and found then
		for i = 1, #found do list[#list + 1] = found[i] end
	end
end

--- Les lampes et caméras de la carte.
function abilities.devices(w)
	local list = {}
	for class in pairs(abilities.LAMPS) do collect(w, class, list) end
	for class in pairs(abilities.CAMERAS) do collect(w, class, list) end
	return list
end

--- En état de tomber en panne : sinon le jeu ignorerait l'ordre.
function abilities.usable(object)
	if object.broken or object.disrupted then return false end
	if abilities.LAMPS[object.class] then
		return object.powered ~= false and object.enabled ~= false and object.lightCaster ~= nil
	end
	return true
end

--- L'appareil sous le curseur, ou nil.
function abilities.find(list, x, y)
	local found, best = nil, config.hackPick
	for i = 1, #list do
		local ox, oy = abilities.center(list[i])
		if ox then
			local gap = math.sqrt((ox - x) ^ 2 + (oy - y) ^ 2)
			if gap <= best then found, best = list[i], gap end
		end
	end
	return found
end

--- La panne du jeu (15 s), portée à 20 s. false : l'appareil n'est pas tombé en panne.
function abilities.hack(object)
	if not abilities.usable(object) then return false end
	local ok, err = pcall(function()
		object:disrupt()
		if object.disrupted then object:setDisruptTime(config.hackDuration) end
	end)
	if not ok then log('piratage : ' .. tostring(err)) end
	return object.disrupted == true
end

--- Le point d'accroche : au pied du mur plein le plus proche (1 m au plus), ou nil.
function abilities.wallSpot(m, x, y)
	local best, angle
	for i = 0, 15 do
		local a = i / 16 * 2 * math.pi
		local seen = m.ray(x, y, a, config.perchReach + 9)
		-- m.ray s'arrête 8 px après le point d'impact.
		if seen < config.perchReach + 8 and (not best or seen < best) then best, angle = seen, a end
	end
	if not best then return nil end
	local step = math.max(0, best - 8 - config.radius)
	return m.move(x, y, math.cos(angle) * step, math.sin(angle) * step, config.radius)
end

--- Le feu du cocktail Molotov au point donné, comme à l'impact de la bouteille du jeu.
function abilities.ignite(x, y, attacker)
	local fire
	local ok, err = pcall(function()
		fire = objects.create('fire_spreading')
		fire:makeRoot()
		fire:setAttacker(attacker)
		local sx, sy = fire:getSpreadStartPos(x, y)
		x, y = sx or x, sy or y
		fire:setPos(x, y)
		fire:assignID()
		fire:onSpread(fire)
		fire:onPlacedIntoMap()
		fire:startSpreading()
	end)
	if not ok then
		log('cocktail : ' .. tostring(err))
		return false
	end
	pcall(function() sound:playWorld('molotov_explode', nil, x, y) end)
	-- Le bruit part du feu lui-même (un objet de la carte), jamais du personnage.
	local heard, why = pcall(function()
		noise:emit(x, y, 1500 * game.difficulty.gunNoiseMultiplier, fire, noise.SOUND_TYPES.GUNFIRE)
	end)
	if not heard then log('bruit du cocktail : ' .. tostring(why)) end
	return true
end

--- Un tir d'arme à feu ? Les gadgets (trousse, mine, grenades) envoient le même signal.
function abilities.firearm(weapon)
	local ok, yes = pcall(function()
		return weapon.type ~= weapons.TYPES.GADGET and (tonumber(weapon.magSize) or 0) > 0
	end)
	return ok and yes == true
end

return abilities
