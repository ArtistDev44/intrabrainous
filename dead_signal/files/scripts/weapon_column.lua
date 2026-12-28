-- DEAD SIGNAL — la colonne d'armes du HUD tient dans l'écran à sept cases et plus.
--
-- Le jeu empile les cases au-dessus du panneau de santé, sans limite (player_controller.lua,
-- updateWeaponSelection). Avec le katana (case à lui, scripts/blade.lua), les gadgets et le
-- drone, la septième monte jusqu'au bord. Quand la place manque, et seulement alors, toute la
-- colonne est réduite d'un même facteur : cases, images et écarts.
--
-- Mécanisme, lu dans les dumps : tailles et décalages passent par scaling.bshud (alias _SH),
-- soit scaling._bsHudScale * v. Cette échelle est abaissée le temps des appels de la colonne
-- et de ses cases, puis rendue, erreur comprise. Le reste du HUD n'est pas touché.
local column = {}

local log = require('scripts/log')

-- En unités de l'échelle du HUD : case de 54, écart de 4, marge de getPromptOffset de 2,
-- bandeau de munitions de la case tenue d'environ 18.
column.PITCH = 60
column.BANNER = 18
column.MARGIN = 0.07 -- part de la hauteur d'écran laissée libre en haut
column.MIN = 0.5

-- Méthodes d'une case qui calculent ou dessinent avec _SH (hud_weapon_selection.lua).
local METHODS = { 'updateSprites', 'updateVisuals', 'draw', 'think', 'updatePosition',
	'setupAmmoText', 'adjustPromptPositions', 'getPromptOffset' }

--- Facteur de réduction : 1 tant que les cases tiennent.
-- @param count nombre de cases
-- @param bottom ordonnée du haut du panneau de santé, au-dessus duquel elles s'empilent
function column.factor(count, bottom, screenHeight, unit)
	if count < 1 or unit <= 0 then return 1 end
	local room = bottom - screenHeight * column.MARGIN
	local need = (count * column.PITCH + column.BANNER) * unit
	if room <= 0 or need <= room then return 1 end
	return math.max(column.MIN, room / need)
end

local active = false -- les appels s'emboîtent : un seul abaissement de l'échelle

local function restore(base, ok, ...)
	scaling._bsHudScale, active = base, false
	if not ok then error((...), 0) end
	return ...
end

--- Appelle fn avec l'échelle du HUD multipliée par factor.
function column.scaled(factor, fn, ...)
	if active or not factor or factor >= 1 then return fn(...) end
	local base = scaling and scaling._bsHudScale
	if not base then return fn(...) end
	scaling._bsHudScale, active = base * factor, true
	return restore(base, pcall(fn, ...))
end

local function measure(player)
	local ok, factor = pcall(function()
		local _, bottom = player.hudFrame:getPos(true)
		return column.factor(#player.weapons, bottom, getScreenHeight(), scaling._bsHudScale)
	end)
	return ok and factor or 1
end

local function wrapElement(element, factor)
	if element.dsColumn then return end
	element.dsColumn = factor
	for _, name in ipairs(METHODS) do
		local original = element[name]
		if original then
			element[name] = function(...) return column.scaled(factor, original, ...) end
		end
	end
end

--- La classe du joueur : la globale du jeu, sinon celle du joueur présent.
local function playerClass()
	if playerActor then return playerActor end
	local player = getPlayerActor and getPlayerActor()
	local meta = player and getmetatable(player)
	return meta and meta.__index
end

--- Sans risque à rappeler. @return vrai si la colonne est prise en charge
function column.install()
	local class = playerClass()
	if type(class) ~= 'table' or not scaling then return false end
	if class.dsColumnInstalled then return true end
	local create, update = class.createWeaponSelection, class.updateWeaponSelection
	if not (create and update) then return false end
	class.dsColumnInstalled = true
	class.createWeaponSelection = function(self, ...)
		local factor = measure(self)
		self.dsColumnFactor = factor
		local function after(...)
			if factor < 1 then
				for _, element in ipairs(self.weaponSelectionElements or {}) do
					wrapElement(element, factor)
				end
			end
			return ...
		end
		return after(column.scaled(factor, create, self, ...))
	end
	class.updateWeaponSelection = function(self, ...)
		return column.scaled(self.dsColumnFactor, update, self, ...)
	end
	log.write('[DS] colonne d’armes : ajustée à la hauteur de l’écran')
	return true
end

return column
