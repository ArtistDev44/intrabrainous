-- DEAD SIGNAL — le bilan après chaque nuit du « Ravitaillement éloigné » : tués (par vous, par les
-- tourelles), dégâts à l'émetteur et aux barricades, ferraille et butin, boss.
--
-- Les dégâts et les gains sont relevés à chaque image (les baisses de santé, les hausses de
-- ferraille et de réserve) : rien à brancher dans la base ni dans les tourelles, et une
-- réparation faite pendant la nuit n'efface pas les dégâts subis.
--
-- La fenêtre est celle des bonus (scripts/bonus_window.lua) : un bouton, souris, clavier,
-- manette. owner.reportPending fait attendre le choix du bonus : un écran après l'autre.
-- Une panne abandonne le bilan de la nuit, jamais la partie.
local bonus_window = require('scripts/bonus_window')
local boss_data = require('scripts/boss_data')
local config = require('scripts/config')
local log = require('scripts/log')
local turrets = require('scripts/turrets')

local night_report = {}

night_report.DELAY = 0.8 -- s après la fin de la vague ; avant la fenêtre des bonus (config.bonus.delay)
night_report.GUARD = 0.8 -- s : un clic de combat ne ferme pas le bilan

local function dlog(msg) log.write('[bilan] ' .. tostring(msg)) end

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

local function base()
	local t = turrets.getState()
	return t and t.base, t
end

local function reserve(player)
	if not (player and player.getAmmo) then return nil end
	local total = 0
	for _, id in ipairs({ config.ammo.pistolAmmoID, config.ammo.shotgunAmmoID }) do
		local ok, n = pcall(player.getAmmo, player, id)
		total = total + (ok and tonumber(n) or 0)
	end
	return total
end

local function sample(night)
	local b, t = base()
	if not b then return end
	local last = night.last
	local hp = b.emitter.hp
	if last.emitter and hp < last.emitter then night.emitterLost = night.emitterLost + last.emitter - hp end
	last.emitter = hp
	night.emitterHp, night.emitterMax = hp, b.emitter.max
	for _, s in ipairs(b.segments) do
		local before = last.walls[s]
		if before and s.hp < before then
			night.wallDamage = night.wallDamage + before - math.max(0, s.hp)
			if before > 0 and s.hp <= 0 then night.wallsDown = night.wallsDown + 1 end
		end
		last.walls[s] = math.max(0, s.hp)
	end
	if last.scrap and t.scrap > last.scrap then night.scrap = night.scrap + t.scrap - last.scrap end
	last.scrap = t.scrap
	local ammo = reserve(getPlayerActor and getPlayerActor() or nil)
	if ammo and last.ammo and ammo > last.ammo then night.ammo = night.ammo + ammo - last.ammo end
	last.ammo = ammo or last.ammo
end

local function bossName(id)
	local def = boss_data.byID[boss_data.resolve(id)]
	return def and tr('ds_boss_' .. def.id .. '_name', def.name.en) or tostring(id)
end

--- @return titre, lignes du bilan
function night_report.text(night)
	local lines = {}
	local function add(line) lines[#lines + 1] = line end
	add(say('ds_night_kills', 'Infected killed: %d', night.kills))
	add(say('ds_night_by', 'by you %d, by turrets %d', night.kills - night.turretKills, night.turretKills))
	local max = night.emitterMax or config.emitter.hp
	local left = math.ceil(100 * (night.emitterHp or max) / max)
	if night.emitterLost > 0 then
		add(say('ds_night_emitter_hit', 'Transmitter: -%d%% (%d%% left)',
			math.max(1, math.floor(100 * night.emitterLost / max + 0.5)), left))
	else
		add(say('ds_night_emitter_ok', 'Transmitter: untouched (%d%%)', left))
	end
	if night.wallDamage > 0 then
		add(say('ds_night_walls_hit', 'Barriers: %d damage, %d down',
			math.floor(night.wallDamage + 0.5), night.wallsDown))
	else
		add(tr('ds_night_walls_ok', 'Barriers: untouched'))
	end
	add(say('ds_night_scrap', 'Scrap earned: +%d', night.scrap))
	if night.ammo > 0 then add(say('ds_night_ammo', 'Ammo picked up: +%d', night.ammo)) end
	if #night.loot > 0 then add(say('ds_night_boss_loot', 'Boss loot: %s', table.concat(night.loot, ', '))) end
	for _, id in ipairs(night.bossDown) do add(say('ds_night_boss_down', 'Boss killed: %s', bossName(id))) end
	for _, id in ipairs(night.bossAlive or {}) do
		add(say('ds_night_boss_alive', 'Boss still alive: %s', bossName(id)))
	end
	if not night.timeout then add(tr('ds_night_stations', 'Outpost stations restocked')) end
	local title = night.timeout and say('ds_night_over', 'NIGHT %d OVER', night.wave)
		or say('ds_night_held', 'NIGHT %d HELD', night.wave)
	return title, lines
end

--- Ferme et oublie (mort, changement de carte, vague suivante). Idempotent.
function night_report.reset(owner)
	local night = owner.nightReport
	owner.nightReport, owner.reportPending = nil, nil
	if night and night.window then pcall(night.window.close, night.window) end
end

local function guarded(owner, what, body)
	local ok, err = pcall(body)
	if ok then return end
	dlog(what .. ' ERREUR, bilan abandonné : ' .. tostring(err))
	local held = owner.nightReport and owner.nightReport.window
	night_report.reset(owner)
	if held then pcall(owner.holdGame, owner, false) end
end

local function open(owner, night)
	local title, lines = night_report.text(night)
	local pad = inputService and not inputService:isKeyboard()
	local hint = table.concat(lines, '\n') .. '\n\n' .. (pad and tr('ds_night_keys_pad', 'A to continue.')
		or tr('ds_night_keys', 'Enter or click to continue.'))
	local function closed()
		if owner.nightReport ~= night then return owner:holdGame(false) end
		owner.nightReport, owner.reportPending = nil, nil
		owner:holdGame(false)
	end
	local window = bonus_window.open({
		title = title, hint = hint, plain = true, guard = night_report.GUARD,
		labels = { tr('ds_night_continue', 'Continue') },
		onPick = function() end, onClosed = closed,
	})
	if not window then
		dlog('fenêtre impossible, bilan passé')
		return night_report.reset(owner)
	end
	night.window = window
	owner:holdGame(true)
end

--- Événements du directeur de vagues.
function night_report.onEvent(owner, ev)
	if ev.type == 'wave_start' then
		night_report.reset(owner)
		guarded(owner, 'début', function()
			if not (owner.scavenge and base()) then return end
			pcall(require, 'localization/night')
			local night = { wave = ev.wave, kills = 0, turretKills = 0, emitterLost = 0, wallDamage = 0,
				wallsDown = 0, scrap = 0, ammo = 0, loot = {}, bossDown = {}, last = { walls = {} } }
			sample(night)
			owner.nightReport = night
		end)
	elseif ev.type == 'wave_end' and owner.nightReport then
		-- Fermé à la prochaine image : les gains de fin de vague comptent encore.
		owner.nightReport.ending = true
		owner.nightReport.timeout = ev.timeout and true or nil
		owner.reportPending = true
	end
end

function night_report.onKill(owner, z)
	local night = owner.nightReport
	if not (night and not night.ready and z) or z.selfDestruct then return end
	night.kills = night.kills + 1
	local npc = z.actor
	if npc and (npc.__dsTurretShot or npc.__dsKilledByTurret) then night.turretKills = night.turretKills + 1 end
	if z.boss then night.bossDown[#night.bossDown + 1] = z.boss end
end

--- Butin d'un cadavre de boss fouillé pendant la nuit (scripts/boss_loot.lua).
function night_report.loot(owner, got)
	local night = owner.nightReport
	if not (night and not night.ready) then return end
	for _, text in ipairs(got or {}) do night.loot[#night.loot + 1] = text end
end

function night_report.update(owner, dt)
	local night = owner.nightReport
	if not night then return end
	if owner.playerDead then return night_report.reset(owner) end
	guarded(owner, 'mise à jour', function()
		if night.window then return end
		if not night.ready then
			sample(night)
			if not night.ending then return end
			night.ready, night.delay = true, night_report.DELAY
			night.bossAlive = {}
			for _, b in ipairs(owner.boss and owner.boss.active or {}) do
				if b.z and b.z.boss then night.bossAlive[#night.bossAlive + 1] = b.z.boss end
			end
			return
		end
		night.delay = night.delay - dt
		if night.delay <= 0 and bonus_window.canOpen() then open(owner, night) end
	end)
end

return night_report
