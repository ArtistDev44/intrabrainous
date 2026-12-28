-- DEAD SIGNAL — ANTIDOTE : les munitions et le rechargement de Sean pendant la horde des égouts.
--
-- Les munitions sont comptées : une bande (sewer_gun.MAG) et une réserve, dans les compteurs du
-- jeu. À chaque accalmie de scripts/sewer_horde.lua ('lull'), Sean recharge tout seul, comme à
-- la touche : weapon:reload() joue le geste du jeu, ses sons et prend dans la réserve. La boîte
-- à munitions, la bande et la progression sont dessinées en plus. La horde attend la fin du
-- geste (sewer_horde.hold), au plus `hold` secondes. Aucune commande n'est retirée : changer
-- d'arme ou frapper annule comme d'habitude, et l'attente s'arrête.
-- Bande vide hors accalmie : rechargement automatique aussi. Plus rien du tout : une bande de
-- secours, autant de fois qu'il le faut.
local antidote = require('scripts/antidote')
local world_layer = require('scripts/world_layer')
local hud = require('scripts/hud')
local sewer_gun = require('scripts/sewer_gun')
local sewer_horde = require('scripts/sewer_horde')
local sewer_march = require('scripts/sewer_march')
local log = require('scripts/log')

local reload = {}

reload.LOADED = 'ds_mg_loaded' -- munitions déjà données ; sauvegardé avec les scènes passées
reload.cfg = {
	total = 6400,          -- cartouches, bande comprise, pour les 282 infectés
	totalFallback = 4500,  -- AK-47
	delay = 0.8,           -- s après le dernier mort avant le geste
	retry = 0.25,          -- s entre deux essais refusés (tir en cours)
	hold = 12,             -- s au plus que la horde attend
	dry = 0.4,             -- s bande vide avant de recharger en plein combat
	empty = 1.5,           -- s sans aucune cartouche avant la bande de secours
	emergency = 300,
}
reload.PRIORITY = -0.35    -- avant la composition ; l'anneau marqué lumineux reste lisible de nuit

local view = nil           -- { player, weapon } : le dessin du rechargement
local renderObject

local function dlog(msg) log.write('[Recharge] ' .. tostring(msg)) end

local function say(key, text)
	local ok, err = pcall(function() hud.message(_T(key, text), 3) end)
	if not ok then dlog('message : ' .. tostring(err)) end
end

--- L'arme de la séquence que Sean porte, réglages posés (sewer_gun.apply).
local function carried(player)
	local weapon = player:getWeaponByID(sewer_gun.pick(sewer_march.GUN)) or player:getWeaponByID(sewer_march.GUN)
	return weapon and weapon.dsMG and weapon or nil
end

--- Capacité de transport portée à `count` ; l'ajout est noté, rendu au soin (sewer_march).
local function room(player, count)
	if not (player.getAmmoLimit and player.changeAmmoLimit) then return end
	local extra = count - (player:getAmmoLimit(sewer_march.AMMO) or 0)
	if extra <= 0 then return end
	player:changeAmmoLimit(sewer_march.AMMO, extra)
	if player.setFact then
		player:setFact(sewer_march.LIMIT, (player:getFact(sewer_march.LIMIT) or 0) + extra)
	end
end

local function reserve(player) return player:getAmmo(sewer_march.AMMO) or 0 end

--- Une fois par partie : bande pleine et réserve de la séquence.
local function load(player, weapon)
	cutscene:addPlayedCutsceneID(reload.LOADED)
	local total = weapon.id == sewer_gun.ID and reload.cfg.total or reload.cfg.totalFallback
	weapon.mag = weapon.magSize
	local missing = total - weapon.mag - reserve(player)
	room(player, total - weapon.mag)
	if missing > 0 then player:giveAmmo(sewer_march.AMMO, missing) end
	dlog('munitions : ' .. weapon.mag .. ' + ' .. reserve(player))
end

--- Le geste de la touche de rechargement. Vrai s'il a commencé.
local function start(player, weapon)
	if not (player.state and player.state.id == 'player_main_state') then return false end
	weapon:reload()
	return weapon.reloading == true
end

-- --- Dessin ------------------------------------------------------------------

function reload.progress(weapon)
	local whole = weapon.fullReloadTimeStart or sewer_gun.RELOAD
	return math.max(0, math.min(1, 1 - (weapon.fullReloadTime or 0) / whole))
end

--- Boîte à munitions au pied de Sean, bande qui monte à l'arme, anneau de progression.
function reload.draw()
	if not view or not view.weapon.reloading or view.player.dead then return end
	local ok, scene = pcall(function() return cutscene.state:getCutscene() end)
	if ok and scene then return end
	local g = love.graphics
	local t = reload.progress(view.weapon)
	local x, y = view.player:getCenter()
	local angle = math.rad(view.player:getViewAngle())
	local fx, fy = math.cos(angle), math.sin(angle)
	local sx, sy = -fy, fx
	local bx, by = x + sx * 20 + fx * 4, y + sy * 20 + fy * 4
	local shader = g.getShader and g.getShader()
	g.setShader()
	g.setBlendMode('alpha', 'alphamultiply')
	local width = g.getLineWidth and g.getLineWidth()
	-- La boîte, couvercle ouvert.
	g.setColor(20, 24, 14, 255)
	g.rectangle('fill', bx - 8, by - 6, 16, 12)
	g.setColor(92, 104, 52, 255)
	g.rectangle('fill', bx - 7, by - 5, 14, 10)
	g.setColor(140, 156, 80, 255)
	g.rectangle('fill', bx - 7, by - 9, 14, 3)
	g.setColor(225, 200, 90, 255)
	g.rectangle('fill', bx - 4, by - 1, 8, 2)
	-- La bande : les maillons sortent de la boîte et montent dans l'arme.
	local gx, gy = x + fx * 14, y + fy * 14
	local cx, cy = (bx + gx) / 2 + fx * 10, (by + gy) / 2 + fy * 10
	local fed = math.min(1, math.max(0, (t - 0.2) / 0.6))
	for i = 0, math.floor(fed * 9) do
		local u = i / 9
		local px = (1 - u) ^ 2 * bx + 2 * (1 - u) * u * cx + u ^ 2 * gx
		local py = (1 - u) ^ 2 * by + 2 * (1 - u) * u * cy + u ^ 2 * gy
		g.setColor(30, 24, 8, 255)
		g.circle('fill', px, py, 2.6)
		g.setColor(230, 185, 70, 255)
		g.circle('fill', px, py, 1.7)
	end
	g.setLineWidth(3)
	g.setColor(0, 0, 0, 170)
	g.circle('line', x, y, 26)
	g.setColor(130, 235, 110, 255)
	local points = {}
	for i = 0, math.max(1, math.floor(t * 32)) do
		local a = -math.pi / 2 + 2 * math.pi * t * i / math.max(1, math.floor(t * 32))
		points[#points + 1] = x + math.cos(a) * 26
		points[#points + 1] = y + math.sin(a) * 26
	end
	g.line(points)
	world_layer.emissive(g, function(pen) pen.line(points) end)
	g.setLineWidth(width or 1)
	g.setColor(255, 255, 255, 255)
	if shader then g.setShader(shader) end
end

local function attach()
	renderObject = renderObject or { draw = function()
		if reload.drawFailed then return end
		local ok, err = pcall(reload.draw)
		if not ok then
			reload.drawFailed = true
			dlog('dessin impossible : ' .. tostring(err))
		end
	end }
	local base = tonumber(game and game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	priorityRenderer:add(renderObject, base + reload.PRIORITY) -- sans effet s'il y est déjà
end

-- --- Déroulement ---------------------------------------------------------------

sewer_horde.listen(function(event, _, owner)
	local state = owner.sewerReload
	if event == 'lull' then
		state = state or {}
		owner.sewerReload = state
		state.want, state.age, state.wait, state.told = true, 0, 0, false
	elseif event == 'end' and state then
		state.want = false
	end
end)

--- La horde attend-elle encore le geste ?
function sewer_horde.hold(owner)
	local state = owner.sewerReload
	return state ~= nil and state.want == true and state.age < reload.cfg.hold
end

local function step(owner, state, dt)
	local player = getPlayerActor()
	if not player or player:isDead() or cutscene:hasPlayedCutsceneID(sewer_march.CURED) then
		state.want, view = false, nil
		return
	end
	if cutscene.state:getCutscene() then return end
	local weapon = sewer_march.armed() and carried(player)
	if not weapon then
		state.want, view = false, nil
		return
	end
	local cfg = reload.cfg
	if not cutscene:hasPlayedCutsceneID(reload.LOADED) then load(player, weapon) end
	view = { player = player, weapon = weapon }
	attach()
	local held = player.getWeapon and player:getWeapon() == weapon
	local rounds, mag = reserve(player), weapon.mag or 0
	-- Secours : jamais bloqué sans munitions.
	if mag <= 0 and rounds <= 0 then
		state.empty = (state.empty or 0) + dt
		if state.empty >= cfg.empty then
			state.empty = 0
			room(player, cfg.emergency)
			player:giveAmmo(sewer_march.AMMO, cfg.emergency)
			say('ds_sewer_last_belt', 'Out of ammo: Sean pulls out a spare belt')
		end
		return
	end
	state.empty = 0
	state.wait = math.max(0, (state.wait or 0) - dt)
	if state.want then
		state.age = state.age + dt
		-- Arme changée par le joueur, bande pleine ou rien à mettre : plus rien à attendre.
		if not weapon.reloading and (not held or mag >= weapon.magSize or rounds <= 0 or state.age >= cfg.hold) then
			state.want = false
		elseif not weapon.reloading and state.age >= cfg.delay and state.wait <= 0 then
			state.wait = cfg.retry
			if start(player, weapon) and not state.told then
				state.told = true
				say('ds_sewer_reload', 'They pull back: Sean reloads')
			end
		end
	elseif mag <= 0 and held and not weapon.reloading then
		state.dry = (state.dry or 0) + dt
		if state.dry >= cfg.dry and state.wait <= 0 then
			state.wait, state.dry = cfg.retry, 0
			start(player, weapon)
		end
	else
		state.dry = 0
	end
end

--- Une image de jeu, après sewer_horde.update. Une panne abandonne : la horde n'attend plus.
function reload.update(owner, dt)
	if not antidote.isMap(owner.currentMapID) then return end
	local state = owner.sewerReload
	if state and state.failed then return end
	local ok, err = pcall(function()
		if not state then
			if not sewer_march.armed() then return end
			state = {}
			owner.sewerReload = state
		end
		step(owner, state, dt)
	end)
	if not ok and state then
		state.failed, state.want, view = true, false, nil
		dlog('ERREUR, abandonné : ' .. tostring(err))
	end
end

function reload.stop(owner)
	owner.sewerReload, view = nil, nil
	if renderObject then pcall(priorityRenderer.remove, priorityRenderer, renderObject) end
end

return reload
