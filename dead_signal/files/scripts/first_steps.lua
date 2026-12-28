-- DEAD SIGNAL — le début guidé du « Ravitaillement éloigné » : quatre étapes validées par ce que
-- fait le joueur (sortir et ramasser, revenir, poser une tourelle, défendre l'émetteur).
--
-- Proposé une seule fois (réglage « guide » de scripts/settings.lua, relançable dans Options),
-- passable à tout moment (Retour arrière / Select). Rien ne bloque : quelques lignes sous le
-- bloc de droite (scripts/hud_overlay.lua). La première nuit attend la fin de la troisième
-- étape, LIMIT secondes au plus. Une panne retire le guide : la nuit reprend son cours.
local audio_director = require('scripts/audio_director')
local base = require('scripts/base')
local bonus_window = require('scripts/bonus_window')
local config = require('scripts/config')
local hud_overlay = require('scripts/hud_overlay')
local log = require('scripts/log')
local mod_keys = require('scripts/mod_keys')
local settings = require('scripts/settings')
local turrets = require('scripts/turrets')
local wave_director = require('scripts/wave_director')

local first_steps = {}

first_steps.LIMIT = 300  -- s de jeu : au-delà, la nuit n'attend plus
first_steps.FLOOR = 30   -- s gardées au compte à rebours (plus que farDays.dusk : pas d'alerte)
first_steps.SKIP = 'backspace'
first_steps.SKIP_PAD = 'back'
first_steps.INPUT_DEPTH = 388

local function dlog(msg) log.write('[guide] ' .. tostring(msg)) end

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and value then return value end
	end
	return default
end

local function say(key, default, ...)
	local ok, text = pcall(string.format, tr(key, default), ...)
	return ok and text or string.format(default, ...)
end

local function present(o) return o ~= nil and o._isValid ~= false end

--- Ce qui attend encore dans les caches, et la réserve du joueur.
local function holdings(owner)
	local items = 0
	for _, spot in ipairs(owner.scavenge and owner.scavenge.spots or {}) do
		if spot.stash then items = items + 1 end
		if present(spot.weapon) then items = items + 1 end
		for _, box in pairs(spot.boxes or {}) do
			if present(box) then items = items + 1 end
		end
	end
	local ammo, player = 0, getPlayerActor and getPlayerActor() or nil
	for _, id in ipairs({ config.ammo.pistolAmmoID, config.ammo.shotgunAmmoID }) do
		local ok, n = pcall(function() return player:getAmmo(id) end)
		ammo = ammo + (ok and tonumber(n) or 0)
	end
	return items, ammo
end

local function keyboard()
	local ok, yes = pcall(function() return inputService:isKeyboard() end)
	return not ok or yes ~= false
end

--- Les lignes affichées à droite.
function first_steps.lines(owner)
	local g = owner.firstSteps
	if not g then return {} end
	local pad = not keyboard()
	local function key(id, padName) return pad and padName or mod_keys.label(id) end
	local what, why
	if g.step == 1 then
		what = tr('ds_guide1_loot', 'Head out and pick something up')
		why = tr('ds_guide1_loot_why', 'Explore by day, the farther the better')
	elseif g.step == 2 then
		what = tr('ds_guide1_back', 'Go back to the outpost')
		why = tr('ds_guide1_back_why', 'At night you defend it')
	elseif g.step == 3 then
		local t, kits = turrets.getState(), 0
		for _, n in pairs(t and t.stock or {}) do kits = kits + n end
		local place = key('place', tr('ds_guide1_pad_up', 'D-pad up'))
		if kits > 0 then
			what = say('ds_guide1_turret', 'Deploy a turret: %s twice', place)
			why = tr('ds_guide1_turret_why', 'Stand on a ground mark')
		else
			what = say('ds_guide1_kit', 'Buy a kit at the bench: %s, then %s', place, key('buy', 'A'))
		end
	else
		what = tr('ds_guide1_defend', 'Defend the transmitter tonight')
		why = tr('ds_guide1_defend_why', 'If it falls, the game is lost')
	end
	local lines = {
		{ text = say('ds_guide1_title', 'FIRST STEPS %d/4', g.step), color = 'accent', role = 'sub', gap = true },
		{ text = what },
	}
	if why then lines[#lines + 1] = { text = why, color = 'dim' } end
	if g.holding then lines[#lines + 1] = { text = tr('ds_guide1_wait', 'Night waits for you'), color = 'dim' } end
	lines[#lines + 1] = { text = say('ds_guide1_skip', '%s: skip the guide',
		pad and tr('ds_guide1_pad_back', 'Select') or tr('ds_guide1_key_back', 'Backspace')), color = 'dim' }
	return lines
end

--- Retire le guide. Idempotent.
function first_steps.stop(owner)
	local g = owner.firstSteps
	owner.firstSteps = nil
	if not g then return end
	hud_overlay.setPanel('guide', nil)
	if g.handler then pcall(function() inputService:removeHandler(g.handler) end) end
end

--- @return vrai si la touche a servi
function first_steps.skip(owner)
	if not owner.firstSteps or not bonus_window.canOpen() then return false end
	dlog('passé à l’étape ' .. owner.firstSteps.step)
	first_steps.stop(owner)
	return true
end

local function start(owner, t)
	pcall(require, 'localization/night')
	local g = { director = owner.director, step = 1, time = 0, turrets = #t.list }
	g.items, g.ammo = holdings(owner)
	owner.firstSteps = g
	settings.set('guide', 'fait')
	local function guardedSkip()
		local ok, used = pcall(first_steps.skip, owner)
		return ok and used
	end
	g.handler = {
		handleKeyPress = function(_, key) return key == first_steps.SKIP and guardedSkip() end,
		handleKeyRelease = function() return false end,
		onJoyPress = function(_, button) return button == first_steps.SKIP_PAD and guardedSkip() end,
	}
	local ok, err = pcall(function() inputService:addHandler(g.handler, first_steps.INPUT_DEPTH) end)
	if not ok then dlog('touches : ' .. tostring(err)) end
	hud_overlay.setPanel('guide', function() return first_steps.lines(owner) end)
end

local function advance(g, step)
	g.step = step
	pcall(audio_director.play, 'ds_ui_confirm')
end

local function step(owner, dt)
	local d, g = owner.director, owner.firstSteps
	if g and g.director ~= d then
		first_steps.stop(owner)
		g = nil
	end
	local t = turrets.getState()
	if not g then
		-- Une seule décision par partie, à sa première préparation.
		if owner.firstStepsSeen == d or not (owner.scavenge and t and t.base) then return end
		owner.firstStepsSeen = d
		if owner.resumed or d.wave ~= 0 or d.state ~= wave_director.STATE.PREPARATION
			or settings.get('guide') ~= 'propose' then return end
		return start(owner, t)
	end
	if owner.playerDead or not (t and t.base) then return first_steps.stop(owner) end
	g.time = g.time + dt
	local px, py = owner:getPlayerPos()
	if px then
		local inside = base.inside(t.base, px, py)
		if g.step == 1 then
			local items, ammo = holdings(owner)
			if not inside and (items < g.items or ammo > g.ammo) then advance(g, 2) end
			g.items, g.ammo = items, ammo
		elseif g.step == 2 and inside then
			advance(g, 3)
		elseif g.step == 3 and #t.list > g.turrets then
			advance(g, 4)
		end
	end
	g.holding = g.step < 4 and g.time < first_steps.LIMIT and d.wave == 0
		and d.state == wave_director.STATE.PREPARATION and (d.timer or 0) <= first_steps.FLOOR
	if g.holding then d.timer = first_steps.FLOOR end
end

function first_steps.update(owner, dt)
	local ok, err = pcall(function()
		if not owner.director then return first_steps.stop(owner) end
		step(owner, dt)
	end)
	if not ok then
		dlog('ERREUR, guide retiré : ' .. tostring(err))
		pcall(first_steps.stop, owner)
	end
end

function first_steps.onEvent(owner, ev)
	local g = owner.firstSteps
	if not g then return end
	if ev.type == 'wave_start' then
		g.step, g.holding = 4, false
	elseif ev.type == 'wave_end' then
		first_steps.stop(owner)
	end
end

return first_steps
