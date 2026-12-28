-- DEAD SIGNAL — vagues spéciales du mutator Vagues.
--
-- Une vague sur `every` est tirée au sort avec la graine de la partie, jamais
-- deux fois la même d'affilée, et annoncée pendant la préparation :
--   rush    que des sprinters, moins nombreux qu'une vague ordinaire
--   fog     brouillard épais : la vue s'arrête à quelques pas
--   silent  aucun grognement
--   static  parasites dans les lunettes (Vision nocturne seulement)
--   tanks   plusieurs tanks ensemble (vagues avancées seulement)
--
-- Première partie : tirage et composition, sans le jeu (testables seuls). Le
-- directeur appelle prepare() ; ses propres tirages ne changent pas, donc une
-- même graine donne les mêmes vagues ordinaires avec ou sans ce module.
-- Seconde partie : effets, posés sur le contrôleur (owner). Tout passe par
-- ambient_overlay.setFog et darkness.setStatic, qui n'écrivent rien dans le jeu.
-- Une erreur arrête les vagues spéciales de la partie, rien d'autre.
local special_waves = {}

local wave_director = require('scripts/wave_director')
local config = require('scripts/config')
local log = require('scripts/log')
local hud = require('scripts/hud')
local ambient_overlay = require('scripts/ambient_overlay')
local darkness = require('scripts/darkness')

-- Ordre fixe : le tirage doit donner le même résultat à graine égale.
special_waves.KINDS = { 'rush', 'fog', 'silent', 'static', 'tanks' }

local TEXTS = {
	rush = { 'ds_special_rush', 'Rush', 'ds_special_rush_hint', 'Sprinters only' },
	fog = { 'ds_special_fog', 'Thick fog', 'ds_special_fog_hint', 'You will not see them coming' },
	silent = { 'ds_special_silent', 'Silent wave', 'ds_special_silent_hint', 'No growl will warn you' },
	static = { 'ds_special_static', 'Goggle interference', 'ds_special_static_hint', 'Your night vision will be scrambled' },
	tanks = { 'ds_special_tanks', 'Tank pack', 'ds_special_tanks_hint', 'Save your ammo' },
}

local function dlog(msg) log.write('[vagues speciales] ' .. tostring(msg)) end

local function tr(key, default) return _T and _T(key, default) or default end

local function clamp(value, low, high, default)
	value = tonumber(value)
	if not value or value ~= value then value = default end
	return math.max(low, math.min(high, value))
end

-- --- Tirage et composition -------------------------------------------------
local special = {}
special.__index = special

--- @param cfg config.specialWaves
-- @param rng tirage à part, propre à ce module
-- @param allowed fonction(kind) -> false si la vague n'a pas de sens maintenant
function special_waves.new(cfg, rng, allowed)
	return setmetatable({ cfg = cfg or {}, rng = rng or math.random,
		allowed = allowed, last = nil }, special)
end

--- Vague spéciale numéro `wave`, ou nil : vague ordinaire.
function special:pick(wave)
	local every = math.floor(tonumber(self.cfg.every) or 0)
	if self.cfg.enabled == false or every < 1 or wave % every ~= 0 then return nil end
	if self.skip and self.skip(wave) then return nil end -- vague d'un boss
	local kinds = self.cfg.kinds or {}
	local candidates = {}
	for _, kind in ipairs(special_waves.KINDS) do
		if kinds[kind] ~= false and kind ~= self.last
			and (kind ~= 'tanks' or wave >= ((self.cfg.tanks or {}).minWave or 10))
			and not (self.allowed and self.allowed(kind) == false) then
			candidates[#candidates + 1] = kind
		end
	end
	if #candidates == 0 then return nil end
	local index = math.min(#candidates, 1 + math.floor(self.rng() * #candidates))
	self.last = candidates[index]
	return self.last
end

local function fill(list, category, count)
	for _ = 1, count do list[#list + 1] = category end
	return list
end

--- Ruée : que des sprinters, une part du budget de la vague, plafonnée.
function special_waves.composeRush(cfg, waves, wave)
	local rush = cfg.rush or {}
	local budget = wave_director.budgetForWave(waves, wave) * clamp(rush.budget, 0.1, 1, 0.6)
	local count = math.min(clamp(rush.max, 1, 180, 36), math.floor(budget / waves.costSprinter))
	return fill({}, 'sprinter', math.max(waves.groupMin or 2, count))
end

--- Meute : des tanks qui arrivent ensemble, et des zombies normaux autour.
-- @return nombre de tanks, liste des normaux
function special_waves.composePack(cfg, waves, wave)
	local pack = cfg.tanks or {}
	local budget = math.floor(wave_director.budgetForWave(waves, wave) * clamp(pack.budget, 0.1, 1, 0.6))
	local count = math.floor(clamp(pack.count, 1, 30, 3)
		+ math.max(0, wave - (pack.minWave or 10)) / clamp(pack.slope, 1, 1000, 5))
	count = math.max(1, math.min(count, clamp(pack.max, 1, 30, 5), math.floor(budget / waves.costTank)))
	return count, fill({}, 'normal', math.max(0, math.floor((budget - count * waves.costTank) / waves.costNormal)))
end

--- Appelé par le directeur, qui a déjà composé la vague ordinaire. Rend le nom
-- de la vague spéciale (ou nil) et les trois groupes : vague, rôdeurs, statues.
function special:prepare(waves, wave, arriving, lurkers, statues)
	local ok, kind, a, l, s = pcall(function()
		local chosen = self:pick(wave)
		if chosen == 'rush' then
			return chosen, wave_director.splitWave(waves,
				special_waves.composeRush(self.cfg, waves, wave))
		elseif chosen == 'tanks' then
			local tanks, others = special_waves.composePack(self.cfg, waves, wave)
			local group, lurking, still = wave_director.splitWave(waves, others)
			-- Les tanks se suivent, derrière un premier groupe ; aucun ne dort.
			local at = math.min(#group, waves.groupMax or 4) + 1
			for _ = 1, tanks do table.insert(group, at, 'tank') end
			return chosen, group, lurking, still
		end
		return chosen, arriving, lurkers, statues
	end)
	if ok then return kind, a, l, s end
	self.cfg = { enabled = false }
	dlog('tirage ERREUR, vagues ordinaires ensuite : ' .. tostring(kind))
	return nil, arriving, lurkers, statues
end

-- --- Effets, posés sur le contrôleur ---------------------------------------
-- owner.special = { kind = vague en cours, next = vague annoncée ou à annoncer,
--   announced, fog = dosage 0..1, static = dosage 0..1 }

--- Le jeu peut-il montrer cette vague maintenant ?
local function allowedFor(owner)
	return function(kind)
		if kind == 'fog' then
			return (config.ambientOverlay or {}).enabled ~= false
		elseif kind == 'static' then
			return owner.features.night == true and (config.darkness or {}).enabled == true
		end
		return true
	end
end

--- Nouvelle partie : branche le tirage sur le directeur.
function special_waves.attach(owner, seed)
	special_waves.reset(owner)
	local cfg = config.specialWaves
	if not (cfg and cfg.enabled) then return false end
	owner.special = { fog = 0, static = 0 }
	owner.director.special = special_waves.new(cfg,
		owner.makeRng((seed * 31 + 17) % 2147483647), allowedFor(owner))
	return true
end

--- Retour immédiat à la normale : mort, redémarrage, changement de carte,
-- mutator décoché. Idempotent.
function special_waves.reset(owner)
	if not owner.special then return end
	owner.special = nil
	ambient_overlay.setFog(nil)
	darkness.setStatic(0)
end

function special_waves.isSilent(owner)
	return owner.special ~= nil and owner.special.kind == 'silent'
end

--- Le calque des nuages est-il requis, même sans le mutator Zombie ?
function special_waves.needsFog(owner)
	local state = owner.special
	return state ~= nil and (state.kind == 'fog' or state.fog > 0)
end

function special_waves.name(kind)
	local text = TEXTS[kind]
	return text and tr(text[1], text[2]) or nil
end

--- Titre et conseil : « NOM — conseil » (hud_overlay.splitMessage).
local function announce(owner, state)
	state.announced = true
	local text = TEXTS[state.next]
	dlog('annonce : ' .. state.next)
	hud.message(tr(text[1], text[2]) .. ' — ' .. tr(text[3], text[4]), 5, nil, { danger = true })
end

local function approach(value, target, step)
	if value < target then return math.min(target, value + step) end
	return math.max(target, value - step)
end

local function guarded(owner, what, fn, ...)
	local ok, err = pcall(fn, ...)
	if ok then return end
	dlog(what .. ' ERREUR, arret des vagues speciales : ' .. tostring(err))
	if owner.director then owner.director.special = nil end
	special_waves.reset(owner)
end

--- Événements du directeur. Le message de début nomme la vague spéciale.
function special_waves.onEvent(owner, ev)
	local state = owner.special
	if not state then return end
	guarded(owner, 'evenement ' .. tostring(ev.type), function()
		if ev.type == 'sleepers' then
			state.next, state.announced = ev.special, false
		elseif ev.type == 'wave_start' then
			state.kind, state.next = ev.special, nil
			if state.kind then dlog('debut : ' .. state.kind .. ' (vague ' .. ev.wave .. ')') end
		elseif ev.type == 'wave_end' then
			state.kind = nil
		end
	end)
end

--- Message de début de vague, ou nil : message ordinaire.
function special_waves.startText(ev)
	local name = special_waves.name(ev.special)
	if not name then return nil end
	return string.format(tr('ds_msg_wave_start', 'Wave %d'), ev.wave) .. ' — ' .. name
end

--- À chaque image, avant les calques. dt = 0 en pause : rien n'avance.
function special_waves.update(owner, dt)
	local state = owner.special
	if not state then return end
	guarded(owner, 'effets', function()
		local cfg = config.specialWaves
		local director = owner.director
		if state.next and not state.announced and director
			and (director.timer or 0) <= (cfg.announceTime or 10) then
			announce(owner, state)
		end
		local fog = cfg.fog or {}
		local before = state.fog
		state.fog = approach(before, state.kind == 'fog' and 1 or 0,
			dt / clamp(fog.fade, 0.1, 60, 3))
		if state.fog > 0 then
			local x, y = owner:getPlayerPos()
			ambient_overlay.setFog({ level = state.fog, x = x, y = y, near = fog.near,
				far = fog.far, alphaMax = fog.alphaMax, alphaFloor = fog.alphaFloor,
				light = fog.light, fromZero = owner.features.zombie ~= true })
		elseif before > 0 then
			ambient_overlay.setFog(nil)
		end
		local noise = cfg.static or {}
		before = state.static
		state.static = approach(before, state.kind == 'static' and 1 or 0, dt / 0.5)
		if state.static > 0 or before > 0 then
			local overlay = config.hud and config.hud.overlay or {}
			-- Lunettes éteintes : aucun parasite, c'est le moyen d'y échapper.
			darkness.setStatic(owner.gogglesOn and state.static * clamp(noise.strength, 0, 1, 0.75) or 0,
				overlay.reducedMotion == true)
		end
	end)
end

return special_waves
