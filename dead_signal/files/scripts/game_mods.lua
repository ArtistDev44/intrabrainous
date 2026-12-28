-- DEAD SIGNAL — réglages et modificateurs de difficulté du jeu que le mod doit suivre
-- lui-même, faute de passer par le moteur. Lus à chaque appel : rien à remettre à zéro.
-- Sans personnalisation ni modificateur, chaque multiplicateur vaut 1.
local mods = {}

local function read(fn, fallback)
	local ok, value = pcall(fn)
	if ok and value ~= nil then return value end
	return fallback
end

--- Modificateur coché pour la partie en cours (difficulty.lua, playthrough_record.lua).
function mods.has(id)
	return read(function() return game.playthrough:hasDifficultyMutator(id) end, false) == true
end

local function custom()
	return read(function() return game.difficulty.CUSTOM and game.difficulty end, false) or nil
end

--- « Portée de vue des ennemis » : le moteur l'applique à la vue des goons, pas aux
-- distances du mod.
function mods.visionMult()
	return read(function() return tonumber(game.difficulty.enemyVisRangeMult) end, 1)
end

--- « Bruit du joueur » et « bruit des tirs » en difficulté personnalisée, rapportés à ses
-- valeurs de départ (celles de 'normal'). Les portées du mod des difficultés toutes faites
-- sont déjà réglées une par une (config.antidoteAlert).
function mods.noiseMult(soundType)
	local d = custom()
	if not d then return 1 end
	local gun = read(function() return noise.GUNFIRE_NOISES[soundType] == true end,
		soundType == 2 or soundType == 13)
	local key = gun and 'gunNoiseMultiplier' or 'noiseMultiplier'
	local base = read(function() return tonumber(game.getDifficultyByID('normal')[key]) end, 1)
	local value = tonumber(d[key])
	return value and base > 0 and value / base or 1
end

--- « Dégâts reçus » en difficulté personnalisée. Le jeu ne l'applique qu'aux balles, aux
-- crachats et aux explosions, pas aux coups : sans cela le curseur ne changerait presque
-- rien face aux zombies.
function mods.meleeMult()
	local d = custom()
	return d and tonumber(d.playerDamageMult) or 1
end

return mods
