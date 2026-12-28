-- DEAD SIGNAL — batterie des lunettes de vision nocturne (logique pure).
--
-- Allumées, les lunettes vident la batterie ; éteintes, elles la rechargent
-- lentement. À zéro elles se coupent et il faut attendre `restart` pour les
-- rallumer. Ce module ne connaît ni le jeu ni l'écran : il reçoit l'état des
-- lunettes et rend l'action à faire. Le contrôleur agit sur le joueur.
--
-- Une seule batterie pour toutes les lunettes, y compris celles du mod « Green
-- Eyed Devil » : seul compte le fait que la vision nocturne soit allumée.
local nvg_battery = {}

nvg_battery.DEFAULTS = {
	enabled = true,
	drainTime = 45,      -- s d'usage pour vider une batterie pleine
	rechargeTime = 120,  -- s, lunettes éteintes, pour la remplir
	low = 0.25,          -- alerte
	flicker = 0.15,      -- scintillement au-dessous
	restart = 0.15,      -- charge exigée après une coupure à zéro
	flickerEvery = 2.2,  -- s entre deux scintillements
	flickerTime = 0.14,  -- s
	flickerDepth = 0.6,  -- 0 = aucun, 1 = aussi sombre que lunettes éteintes
}
nvg_battery.LIMITS = {
	drainTime = { 1, 36000 }, rechargeTime = { 1, 36000 }, low = { 0, 1 },
	flicker = { 0, 1 }, restart = { 0, 1 }, flickerEvery = { 0.5, 60 },
	flickerTime = { 0.02, 0.4 }, flickerDepth = { 0, 1 },
}

local function sanitize(options)
	local out = {}
	for key, value in pairs(nvg_battery.DEFAULTS) do
		local wanted = options and options[key]
		local limit = nvg_battery.LIMITS[key]
		if limit then
			local number = tonumber(wanted)
			if not number or number ~= number then number = value end
			out[key] = math.max(limit[1], math.min(limit[2], number))
		elseif wanted ~= nil then
			out[key] = wanted
		else
			out[key] = value
		end
	end
	return out
end

local battery = {}
battery.__index = battery

function nvg_battery.new(options)
	local self = setmetatable({ options = sanitize(options) }, battery)
	self:reset()
	return self
end

--- Batterie pleine : début de partie et « Recommencer ».
function battery:reset()
	self.level = 1
	self.on = false
	self.locked = false      -- coupée à zéro, pas encore assez rechargée
	self.warned = false
	self.beforeScene = nil   -- état des lunettes au début d'une cinématique
	self.flickerClock = 0
end

--- Nombre à garder dans une sauvegarde : la charge, négative ou nulle si les
-- lunettes sont coupées en attendant `restart`.
function battery:saved() return self.locked and -self.level or self.level end

--- Reprend un nombre rendu par saved(). nil ou illisible : batterie pleine.
function battery:restore(value)
	if type(value) ~= 'number' or value ~= value or math.abs(value) > 1 then return end
	self.level, self.locked = math.abs(value), value <= 0
	self.warned = self.level <= self.options.low
end

--- Avance d'une image. dt = 0 (pause) et active = nil (joueur mort ou illisible)
-- ne changent rien, une cinématique non plus.
-- Retourne l'action à faire, ou nil :
--   'empty'   vide : couper les lunettes
--   'refused' rallumées trop tôt : les couper aussitôt
--   'low'     prévenir le joueur, une fois par décharge
--   'resume'  la cinématique les a coupées : les rallumer
function battery:update(dt, active, scene)
	dt = tonumber(dt) or 0
	if dt <= 0 or active == nil then return nil end
	if scene then
		if self.beforeScene == nil then self.beforeScene = active or self.on end
		return nil
	end
	local o = self.options
	local resume = self.beforeScene and not active and not self.locked
	self.beforeScene = nil
	if resume then return 'resume' end
	if active and self.locked then
		self.on = false
		return 'refused'
	end
	self.on = active
	if not active then
		self.flickerClock = 0
		self.level = math.min(1, self.level + dt / o.rechargeTime)
		if self.level >= o.restart then self.locked = false end
		-- Marge : pas d'alerte répétée en jouant autour du seuil.
		if self.level >= math.min(1, o.low + 0.05) then self.warned = false end
		return nil
	end
	self.level = math.max(0, self.level - dt / o.drainTime)
	if self.level <= 0 then
		self.on, self.locked, self.warned = false, true, true
		return 'empty'
	end
	if self.level < o.flicker then
		self.flickerClock = self.flickerClock + dt
	else
		self.flickerClock = 0
	end
	if self.level <= o.low and not self.warned then
		self.warned = true
		return 'low'
	end
	return nil
end

--- Assombrissement passager, de 0 à flickerDepth. Moins d'un par seconde.
function battery:flicker()
	local o = self.options
	if not self.on or self.flickerClock <= 0 then return 0 end
	local phase = self.flickerClock % o.flickerEvery
	if phase >= o.flickerTime then return 0 end
	return o.flickerDepth * (1 - math.abs(2 * phase / o.flickerTime - 1))
end

--- Valeurs de la jauge.
function battery:view()
	return {
		level = self.level, on = self.on, locked = self.locked,
		low = self.level <= self.options.low, restart = self.options.restart,
	}
end

return nvg_battery
