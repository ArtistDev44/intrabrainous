-- DEAD SIGNAL — mutator Infection : les griffures contaminent, rien ne guérit.
--
-- Première partie : la maladie elle-même, sans jeu ni écran (infection.new).
-- Seconde partie : une partie en cours (infection.start), qui agit sur le joueur.
-- Le contrôleur ne fait que transmettre les coups et le temps. En cas de panne,
-- la partie se coupe seule et rend tout au joueur.
--
-- Deux temps. « exposure » (contamination) monte coup après coup et retombe au
-- calme : on n'est pas encore malade. À 100, l'infection est contractée et
-- « level » ne fait plus que monter jusqu'à la fin : ni bandage, ni trousse, ni
-- antidote n'y touchent (ils soignent les blessures comme d'habitude).
--
-- API du jeu, prouvées dans _reference/api_dump/game :
--   player:changeHealth(montant) (player_controller.lua:2071, appelé ainsi par
--     regenerateHealth:2132) ; à 0 il tue (actor.lua:618), d'où le plancher.
--   'player_groan' (player_controller.lua:4522) n'est enregistré nulle part et rien
--     n'appelle cette fonction du jeu : sound:play plante sur ce nom
--     (soundchannel.lua:297). Le gémissement est donc un son du mod.
--   noise:emit(x, y, rayon, acteur, type) (noise.lua:283) ; la trousse de soin
--     fait un bruit FOLEY de 250 (medkit.lua:115).
--
-- Rien n'est ajouté à la sauvegarde : player:save (player_controller.lua:7722 et
-- 7482) énumère ses champs, dont ni slowdown ni les nôtres.
local infection = {}

infection.DEFAULTS = {
	-- Contamination, en points sur 100, avant d'être infecté.
	scratch = 9, scratchTank = 16, acid = 5, hitDelay = 2.5,
	calmDelay = 20, calmDecay = 4, riskAt = 60,
	-- Infection contractée : irréversible.
	onset = 1, growth = 1.5, worsen = 0.25,
	groanAt = 25, blurAt = 50, slowAt = 75,
	groanEvery = 24, groanNoise = 180, blur = 0.3, slow = 0.88,
	drainEvery = 2, drainShare = 0.01, drainFloor = 0.25,
}
local LIMITS = {
	hitDelay = { 0, 60 }, growth = { 0, 600 }, groanEvery = { 4, 600 },
	calmDelay = { 0, 600 }, calmDecay = { 0, 600 }, riskAt = { 1, 1000 },
	-- Jamais zéro : un niveau nul veut dire « pas infecté ».
	onset = { 0.1, 50 }, worsen = { 0, 2 },
	groanNoise = { 0, 2000 }, blur = { 0, 1 }, slow = { 0.5, 1 },
	drainEvery = { 0.2, 600 }, drainShare = { 0, 0.2 },
	-- Jamais zéro : l'infection affaiblit, elle ne tue pas à elle seule.
	drainFloor = { 0.05, 1 },
	-- Un seuil au-dessus de 100 désactive son effet.
	groanAt = { 1, 1000 }, blurAt = { 1, 1000 }, slowAt = { 1, 1000 },
}

function infection.sanitize(options)
	local out = {}
	for key, value in pairs(infection.DEFAULTS) do
		local number = tonumber(options and options[key])
		if not number or number ~= number then number = value end
		local limit = LIMITS[key] or { 0, 100 }
		out[key] = math.max(limit[1], math.min(limit[2], number))
	end
	return out
end

-- Effets du plus léger au plus grave ; ils s'ajoutent.
infection.EFFECTS = { 'groan', 'blur', 'slow', 'drain' }

local model = {}
model.__index = model

function infection.new(options)
	local self = setmetatable({ options = infection.sanitize(options) }, model)
	local cfg = self.options
	self.at = { groan = cfg.groanAt, blur = cfg.blurAt, slow = cfg.slowAt, drain = 100 }
	self:reset()
	return self
end

function model:reset()
	self.level = 0          -- infection contractée : 0 = non, puis jusqu'à 100
	self.exposure = 0       -- contamination avant l'infection, 0 à 100
	self.calm = 0           -- s sans coup
	self.hitWait = 0
	self.groanWait = self.options.groanEvery
	self.drainWait = self.options.drainEvery
	self.told = {}          -- effets déjà annoncés
end

function model:has(effect) return self.level >= self.at[effect] end

--- Griffure ou acide. Une mêlée de zombies ne compte qu'un coup par hitDelay.
-- Infecté, le coup n'ajoute qu'une petite part (worsen) au mal.
-- @return true si le coup compte, puis true s'il fait contracter l'infection
function model:hit(amount)
	amount = tonumber(amount) or 0
	if amount <= 0 or self.hitWait > 0 then return false, false end
	local cfg = self.options
	amount = amount * (self.brake or 1) -- médicament (campagne SOURDINE)
	self.hitWait = cfg.hitDelay
	if self.level > 0 then
		self.level = math.min(100, self.level + amount * cfg.worsen)
		return true, false
	end
	self.calm = 0
	self.exposure = math.min(100, self.exposure + amount)
	if self.exposure < 100 then return true, false end
	self.exposure, self.level = 0, cfg.onset
	return true, true
end

--- Avance de dt secondes de jeu (0 en pause).
-- @return effets qui commencent, true s'il faut gémir, true s'il faut perdre
--         un peu de santé
function model:update(dt)
	dt = math.max(0, tonumber(dt) or 0)
	local cfg, started, groan, drain = self.options, {}, false, false
	if dt == 0 then return started, groan, drain end
	self.hitWait = math.max(0, self.hitWait - dt)
	if self.level > 0 then
		self.level = math.min(100, self.level + cfg.growth * (self.brake or 1) * dt / 60)
	elseif self.exposure > 0 then
		self.calm = self.calm + dt
		if self.calm > cfg.calmDelay then
			self.exposure = math.max(0, self.exposure - cfg.calmDecay * dt / 60)
		end
	end
	for _, effect in ipairs(infection.EFFECTS) do
		if self:has(effect) then
			if not self.told[effect] then
				self.told[effect] = true
				started[#started + 1] = effect
			end
		elseif self.level < self.at[effect] - 5 then
			self.told[effect] = nil -- marge : pas d'annonce répétée autour du seuil
		end
	end
	if self:has('groan') then
		self.groanWait = self.groanWait - dt
		if self.groanWait <= 0 then
			groan, self.groanWait = true, cfg.groanEvery
		end
	else
		self.groanWait = math.min(self.groanWait, cfg.groanEvery / 2)
	end
	if self:has('drain') then
		self.drainWait = self.drainWait - dt
		if self.drainWait <= 0 then
			drain, self.drainWait = true, cfg.drainEvery
		end
	else
		self.drainWait = cfg.drainEvery
	end
	return started, groan, drain
end

function model:slowMultiplier() return self:has('slow') and self.options.slow or 1 end

--- Trouble de la vue, 0 à 1 : léger au seuil, complet à 100 %.
function model:blurAmount()
	if not self:has('blur') then return 0 end
	local span = math.max(1, 100 - self.at.blur)
	return self.options.blur * (0.5 + 0.5 * math.min(1, (self.level - self.at.blur) / span))
end

--- Pour la jauge, ou nil quand il n'y a rien à montrer.
function model:view()
	if self.level <= 0 then
		if self.exposure <= 0 then return nil end
		return { level = self.exposure / 100, exposed = true, blur = 0, marks = {}, slowed = self.brake ~= nil,
			danger = self.exposure >= self.options.riskAt }
	end
	local view = { level = self.level / 100, blur = self:blurAmount(), marks = {}, slowed = self.brake ~= nil }
	for _, effect in ipairs(infection.EFFECTS) do
		if self:has(effect) then view.effect = effect end
		if self.at[effect] < 100 then view.marks[#view.marks + 1] = self.at[effect] / 100 end
	end
	view.danger = view.effect == 'slow' or view.effect == 'drain'
	return view
end

-- ---------------------------------------------------------------------------
-- Partie en cours
-- ---------------------------------------------------------------------------

-- { clé, texte anglais, durée, alerte }
infection.MESSAGES = {
	exposed = { 'ds_infection_msg_exposed', 'Contaminated wound — Too many scratches will infect you', 4, true },
	risk = { 'ds_infection_msg_risk', 'High contamination — Stay away from the infected', 4, true },
	first = { 'ds_infection_alert', 'You are infected — There is no cure', 5, true },
	groan = { 'ds_infection_msg_groan', 'Infection: pain — You groan, and zombies nearby can hear you', 4, true },
	blur = { 'ds_infection_msg_blur', 'Infection: blurred vision — It cannot be stopped', 4, true },
	slow = { 'ds_infection_msg_slow', 'Infection: exhausted — You run slower', 4, true },
	drain = { 'ds_infection_msg_drain', 'Critical infection — You are losing health', 5, true },
}
infection.CARD_TIME = 12 -- s : la fiche, affichée à la contamination
infection.CARD = {
	title = { 'ds_infection_card_title', 'INFECTED' },
	{ 'ds_infection_card_what', 'No cure: it only gets worse.' },
	{ 'ds_infection_card_risk', 'Groans that draw zombies, blur, fatigue.' },
	{ 'ds_infection_card_wounds', 'Bandages and medkits only heal wounds.' },
	{ 'ds_infection_card_speed', 'Every new scratch speeds it up.' },
}
infection.GROAN_SOUND = 'ds_external_groan_normal' -- audio_director.lua

local session = {}
session.__index = session

--- @param deps { log, level et exposure d'une partie reprise, et pour les tests :
--               hud, horde, audio, noise, translate }
function infection.start(options, deps)
	deps = deps or {}
	local loaded, why = pcall(require, 'localization/infection')
	local self = setmetatable({}, session)
	self.model = infection.new(options)
	self.active = true
	self.deps = deps
	self.log = deps.log or function() end
	self.biteOnly = deps.biteOnly == true -- campagne SOURDINE : textes de morsure
	if not loaded then self.log('infection, textes anglais seulement : ' .. tostring(why)) end
	self.hud = deps.hud or require('scripts/hud')
	self.horde = deps.horde or require('scripts/horde_ai')
	self.audio = deps.audio or require('scripts/audio_director')
	self.slow = 1
	-- Partie reprise : même infection, même contamination.
	local model = self.model
	if deps.level then model.level = math.max(0, math.min(100, deps.level)) end
	if deps.exposure and model.level <= 0 then
		model.exposure = math.max(0, math.min(99, deps.exposure))
	end
	return self
end

--- Les deux nombres à garder dans une sauvegarde.
function session:saved() return self.model.level, self.model.exposure end

--- Appel protégé : une panne arrête l'infection, pas le reste du mod.
local function guarded(name)
	return function(self, ...)
		if not self.active then return nil end
		local ok, err = pcall(self[name], self, ...)
		if not ok then
			self.log('infection ERREUR, arrêtée : ' .. tostring(err))
			self:stop()
			return nil
		end
		return err
	end
end

--- Textes qui parlent de griffures : leur version « morsure » (localization/sourdine.lua).
local BITE_TEXTS = {
	ds_infection_msg_exposed = 'Bitten — Another bite may infect you',
	ds_infection_card_speed = 'Every new bite speeds it up.',
}

local function worded(self, info)
	local text = self.biteOnly and BITE_TEXTS[info[1]]
	if not text then return info[1], info[2] end
	return info[1] .. '_bite', text
end

function session:say(name)
	local info = infection.MESSAGES[name]
	local translate = self.deps.translate or _T
	local key, fallback = worded(self, info)
	local text = translate and translate(key, fallback) or fallback
	self.hud.message(text, info[3], nil, { danger = info[4] == true })
end

--- Fiche à gauche de l'écran : ce qui arrive.
function session:explain()
	if not self.hud.infectionCard then return end
	local translate = self.deps.translate or _T
	local function tr(info)
		local key, fallback = worded(self, info)
		return translate and translate(key, fallback) or fallback
	end
	local card = { title = tr(infection.CARD.title), lines = {} }
	for i, info in ipairs(infection.CARD) do card.lines[i] = tr(info) end
	self.hud.infectionCard(card, infection.CARD_TIME)
end

function session:clearCard()
	if self.hud.infectionCard then self.hud.infectionCard(nil) end
end

function session:detach()
	if self.player and self.slow ~= 1 then
		pcall(self.horde.glueSetInfectionSlow, self.player, 1)
	end
	self.player, self.slow = nil, 1
end

--- Rend tout au joueur. Idempotent : mort, fin de partie, autre carte, mutator
-- décoché, panne.
function session:stop()
	if not self.active then return end
	self.active = false
	local ok, err = pcall(self.detach, self)
	if not ok then self.log('infection, arrêt incomplet : ' .. tostring(err)) end
	pcall(self.hud.infection, nil)
	pcall(self.clearCard, self)
end

function session:_hit(amount)
	local model = self.model
	local before = model.exposure
	local counted, contracted = model:hit(amount)
	if contracted then
		self:say('first')
		self:explain()
	elseif counted and model.level <= 0 then
		local risk = model.options.riskAt
		if before < risk and model.exposure >= risk then
			self:say('risk')
		elseif before <= 0 then
			self:say('exposed')
		end
	end
	return counted
end
local hit = guarded('_hit')

--- Griffure ou morsure. @param passed part que l'armure laisse passer (scripts/armor_guard.lua)
function session:onScratch(category, passed)
	local cfg = self.model.options
	return hit(self, (category == 'tank' and cfg.scratchTank or cfg.scratch) * (tonumber(passed) or 1))
end

function session:onAcid() return hit(self, self.model.options.acid) end

-- --- Effets sur le joueur ---------------------------------------------------

function session:groan(player, x, y)
	self.audio.playAt(infection.GROAN_SOUND, player)
	local cfg, api = self.model.options, self.deps.noise or noise
	if cfg.groanNoise > 0 then
		api:emit(x, y, cfg.groanNoise, player, api.SOUND_TYPES.FOLEY)
	end
end

--- Perte lente, jamais sous le plancher : l'infection seule ne tue pas.
function session:drain(player)
	-- Pas de _G dans le bac à sable des mods : l'indexer coupait toute l'infection au niveau 100.
	if GOD_MODE == true then return end -- « god mode » du jeu (game/difficulty.lua), s'il est visible
	local cfg = self.model.options
	local health, max = player:getHealth(), player:getMaxHealth()
	local room = health - max * cfg.drainFloor
	if room <= 0 then return end
	player:changeHealth(-math.min(room, math.max(1, math.floor(max * cfg.drainShare + 0.5))))
end

function session:_update(dt, player, frozen)
	if dt <= 0 or not player then return end
	if player ~= self.player then
		self:detach() -- l'ancien personnage retrouve sa course
		self.player = player
	end
	-- Cinématique : la maladie attend, et rien ne gêne la scène.
	if frozen then
		self.hud.infection(nil)
		return
	end
	local x, y = self.horde.canonicalPlayerPos(player)
	local started, groan, drain = self.model:update(dt)
	-- Plusieurs seuils franchis d'un coup : seul le plus grave est annoncé.
	if #started > 0 then self:say(started[#started]) end
	if groan and x then self:groan(player, x, y) end
	if drain then self:drain(player) end
	local slow = self.model:slowMultiplier()
	if slow ~= self.slow then
		if self.horde.glueSetInfectionSlow(player, slow) then self.slow = slow end
	end
	self.hud.infection(self.model:view())
end
session.update = guarded('_update')

return infection
