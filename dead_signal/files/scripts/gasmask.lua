-- DEAD SIGNAL — l'air toxique et le masque à gaz (mode zombie seulement).
--
-- Le joueur commence avec un masque. Les coups reçus le fissurent : il protège de moins en
-- moins (hallucinations, tremblements, puis santé perdue jusqu'à la mort). Détruit ou absent,
-- il reste config.gasmask.grace secondes pour en trouver un. Des masques de rechange sont posés
-- à l'exécution (les cartes ne sont pas touchées), près du matériel et des morts.
-- Le HUD du bas est masqué : le verre (scripts/gasmask_view.lua) dit le masque (fêlures, brèche)
-- et la vie (sang rouge).
--
-- Le filtre (config.gasmask.filter) s'encrasse avec le temps, plus vite en courant ou masque
-- fêlé. Saturé, l'air ne se refait plus : souffle (gasmask_audio), voile sur le verre, puis
-- santé. Des filtres de rechange sont posés comme les masques. Masques et filtres se prennent avec
-- l'invite INTERACT du jeu (objectSelector:attemptInteract, enveloppé comme par boss_loot) :
-- jamais en passant dessus.
--
-- Les coups sont lus sur la santé, image par image : toute source compte (griffes, crachat,
-- explosion, morsure, attaque à repousser) sans accrocher chacune. Les petites pertes (infection,
-- santé temporaire qui retombe) restent sous config.gasmask.minHit.
--
-- API du jeu, désassemblage d'Intravenous 2 :
--   player.hudFrame (hud_frame.lua) : le HUD du bas (healthDisplay, noiseDisplay, weaponHUD…) ;
--   element:disableRendering() / enableRendering() (engine/gui.lua:1961-1977) : masque et empêche
--     show() de la remontrer, puis la rend ;
--   player:changeHealth(n) (player_controller.lua:2071) ; à 0, actor.lua:618 fait mourir ;
--   player:takeDamage(n, actor.DAMAGE_TYPE.LETHAL, attaquant) : la mort par les gaz du jeu
--     (player_controller.lua:1322) ;
--   camera:addRecoil(x, y) (camera_extension.lua) : recul qui revient seul au centre.
local config = require('scripts/config')
local log = require('scripts/log')
local hud = require('scripts/hud')
local audio_director = require('scripts/audio_director')
local global_mode = require('scripts/global_mode')
local scavenge = require('scripts/scavenge')
local spread = require('scripts/spread')
local view = require('scripts/gasmask_view')
local visor_blood = require('scripts/visor_blood')
local gasmask_audio = require('scripts/gasmask_audio')
local signs = require('scripts/visor_signs')
local visor_spores = require('scripts/visor_spores') -- l'air des colonies de champignons
local swap = require('scripts/gasmask_swap') -- le geste du changement de masque

local gasmask = {}

gasmask.FACT = 'ds_mask' -- fait du joueur, gardé par la sauvegarde du jeu
gasmask.FILTER_FACT = 'ds_filter'
gasmask.PROMPT_X, gasmask.PROMPT_Y = -30, 30

local function dlog(msg) log.write('[masque] ' .. tostring(msg)) end
local function cfg() return config.gasmask or {} end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function tr(key, default)
	if _T then
		local ok, v = pcall(_T, key, default)
		if ok and type(v) == 'string' then return v end
	end
	return default
end

local function try(object, name, ...)
	local method = object and object[name]
	if not method then return nil end
	local ok, a, b = pcall(method, object, ...)
	if ok then return a, b end
end

-- --- Le masque (sans jeu ni écran) ----------------------------------------------------

local Mask = {}
Mask.__index = Mask

function gasmask.newMask(c, worn, integrity)
	c = c or cfg()
	local m = setmetatable({ cfg = c, worn = worn ~= false, integrity = 1, grace = c.grace or 20, owed = 0, air = 1, filter = 1 }, Mask)
	if integrity then m.integrity = clamp(integrity, 0, 1) end
	return m
end

function Mask:protecting() return self.worn and self.integrity > 0 end

--- Intégrité vue par les effets : sans masque vaut masque détruit.
function Mask:level() return self:protecting() and self.integrity or 0 end

--- 0 tant que le masque protège tout à fait, 1 sans masque. Le souffle court compte aussi.
function Mask:exposure()
	local from = self.cfg.hallucinateBelow or 0.75
	local breathless = clamp((0.35 - self.air) / 0.35, 0, 1)
	return math.max(clamp((from - self:level()) / from, 0, 1), breathless)
end

--- Les réglages du filtre ; nil : pas de filtre.
function Mask:filterConfig()
	local f = self.cfg.filter
	if f and f.enabled ~= false then return f end
end

--- Plus de filtre : on ne tire plus d'air neuf.
function Mask:saturated()
	return self:filterConfig() ~= nil and self:protecting() and self.filter <= 0
end

--- Le filtre s'encrasse sous un masque porté, plus vite en courant, verre fêlé ou près des
-- colonies (self.haze, scripts/visor_spores.lua).
function Mask:foul(dt, running)
	local f = self:filterConfig()
	if not f or not self:protecting() then return end
	local rate = (running and (f.runFactor or 2) or 1) * (1 + ((f.crackFactor or 1.6) - 1) * (1 - self.integrity))
	local wear = (config.fungusAir or {}).wear or 3.5
	rate = rate * (1 + (wear - 1) * (self.haze or 0))
	self.filter = math.max(0, self.filter - rate * dt / (f.life or 360))
end

--- La réserve d'air : courir avec un masque fêlé la consume, d'autant plus vite qu'il est
-- abîmé ; un filtre saturé la vide même à l'arrêt ; sinon marcher ou s'arrêter la refait.
function Mask:breathe(dt, running)
	self:foul(dt, running)
	if self:saturated() then
		self.air = math.max(0, self.air - (running and 2 or 1) * dt / (self:filterConfig().choke or 45))
	elseif running and self:protecting() and self.integrity < 1 then
		self.air = math.max(0, self.air - (self.cfg.airRun or 0.12) * (1 - self.integrity) * dt)
	else
		self.air = math.min(1, self.air + (self.cfg.airRecover or 0.06) * dt)
	end
end

--- Un filtre neuf rend tout son air.
function Mask:refilter()
	self.filter, self.air, self.owed = 1, 1, 0
end

function Mask:filterStage()
	if not self:filterConfig() or not self:protecting() then return 'fine' end
	if self.filter <= 0 then return 'empty' end
	return self.filter < (self.cfg.filter.low or 0.25) and 'low' or 'fine'
end

--- Un coup : `fraction` = santé perdue sur santé maximale. @return vrai si le masque a encaissé
function Mask:hit(fraction)
	if not self:protecting() or not fraction or fraction < (self.cfg.minHit or 0.025) then return false end
	self.integrity = math.max(0, self.integrity - fraction * (self.cfg.wearPerDamage or 0.8))
	if self.integrity < 0.02 then self.integrity = 0 end
	return true
end

function Mask:equip()
	self.worn, self.integrity, self.grace = true, 1, self.cfg.grace or 20
	self:refilter() -- un masque de rechange vient avec son filtre
	self.spores = nil -- et un verre sans grains
end

--- Part de la santé maximale perdue par seconde.
function Mask:drainRate()
	if not self:protecting() then
		return self.grace > 0 and 0 or (self.cfg.chokeShare or 0.08)
	end
	local below = self.cfg.drainBelow or 0.3
	local empty = 0
	if self.air <= 0 then
		empty = self:saturated() and (self:filterConfig().drain or 0.012) or (self.cfg.airDrain or 0.02)
	end
	if self.integrity >= below then return empty end
	local lo, hi = self.cfg.drainMin or 0.001, self.cfg.drainMax or 0.008
	return math.max(empty, lo + (hi - lo) * (1 - self.integrity / below))
end

--- Avance de dt secondes. @return part de santé maximale à retirer
function Mask:step(dt)
	if not self:protecting() and self.grace > 0 then
		self.grace = math.max(0, self.grace - dt)
		return 0
	end
	return self:drainRate() * dt
end

function Mask:stage()
	local i = self:level()
	if i <= 0 then return 'none' end
	if i < 0.25 then return 'failing' end
	if i < 0.5 then return 'broken' end
	if i < (self.cfg.hallucinateBelow or 0.75) then return 'cracked' end
	return 'fine'
end

-- --- Placement des masques au sol ------------------------------------------------------

local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local ANCHORS = { '^dropped_weapon', '^ammo_pickup', 'medkit', 'bandage', '^ds_h_corpse', '^ds_h_body',
	'^ds_h_morgue', '^ds_h_tarp_body', 'corpse' }

--- Le matériel et les morts de la carte.
function gasmask.anchors(objects, extra)
	local out = {}
	for i, o in ipairs(objects or {}) do
		if i % 100 == 0 then spread.pause() end
		local class = tostring(o.class or '')
		for _, pattern in ipairs(ANCHORS) do
			if class:find(pattern) then
				local x, y = try(o, 'getCenter')
				x, y = x or o.x, y or o.y
				if x and y then out[#out + 1] = { x = x, y = y } end
				break
			end
		end
	end
	for _, spot in ipairs(extra or {}) do out[#out + 1] = { x = spot.x, y = spot.y } end
	return out
end

--- Emplacements : d'abord à côté du matériel et des morts, puis de quoi couvrir les vides.
-- Sans tirage au sort. @param points {x, y, d} atteignables ; d = pas depuis le départ
-- @param avoid emplacements déjà pris (facultatif), tenus à c.maskGap
function gasmask.plan(c, points, anchors, start, avoid)
	local cell = c.anchorRadius or 80
	local buckets = {} -- clés en nombres : une clé en texte par case coûtait une demi-seconde
	local function key(x, y) return y * 65536 + x end
	for _, a in ipairs(anchors or {}) do
		local k = key(math.floor(a.x / cell), math.floor(a.y / cell))
		buckets[k] = buckets[k] or {}
		table.insert(buckets[k], a)
	end
	local function beside(p)
		local cx, cy = math.floor(p.x / cell), math.floor(p.y / cell)
		for dx = -1, 1 do
			for dy = -1, 1 do
				local near = buckets[key(cx + dx, cy + dy)]
				for i = 1, near and #near or 0 do
					local d = dist(p, near[i])
					if d >= 20 and d <= cell then return true end
				end
			end
		end
		return false
	end
	local spots, max = {}, c.max or 40
	-- Un point refusé le reste (les places ne font que s'ajouter) : on écarte d'abord, on ne
	-- trie que le reste.
	local function free(p, gap)
		if start and dist(p, start) < (c.startGap or 180) then return false end
		for i = 1, #spots do
			if dist(p, spots[i]) < gap then return false end
		end
		for i = 1, avoid and #avoid or 0 do
			if dist(p, avoid[i]) < (c.maskGap or 48) then return false end
		end
		return true
	end
	local function nearest(a, b)
		if (a.d or 0) ~= (b.d or 0) then return (a.d or 0) < (b.d or 0) end
		if a.x ~= b.x then return a.x < b.x end
		return a.y < b.y
	end
	-- Les points arrivent déjà du plus proche au plus loin : il ne reste qu'à départager ceux à
	-- même distance, par petits groupes (une liste en désordre est triée d'un bloc).
	local function arrange(list)
		for i = 2, #list do
			if (list[i].d or 0) < (list[i - 1].d or 0) then return table.sort(list, nearest) end
		end
		local from = 1
		while from <= #list do
			local group, d = {}, list[from].d or 0
			local to = from
			while list[to] and (list[to].d or 0) == d do
				group[#group + 1] = list[to]
				to = to + 1
			end
			if #group > 1 then
				table.sort(group, nearest)
				for i, p in ipairs(group) do list[from + i - 1] = p end
				spread.pause()
			end
			from = to
		end
	end
	local function fill(gap, wanted)
		local list = {}
		for i = 1, #points do
			if i % 200 == 0 then spread.pause() end
			local p = points[i]
			if free(p, gap) and (not wanted or wanted(p)) then list[#list + 1] = p end
		end
		arrange(list)
		for i, p in ipairs(list) do
			if i % 200 == 0 then spread.pause() end
			if #spots >= max then return end
			if free(p, gap) then spots[#spots + 1] = { x = p.x, y = p.y } end
		end
	end
	fill(c.spacing or 650, beside)
	if #spots < max then fill(c.gap or 1000) end
	return spots
end

--- Une case pour un masque de secours, parmi les points proches.
function gasmask.pickNear(c, points, px, py, anchors, rng)
	local lo, hi = c.safety.minDist or 150, c.safety.maxDist or 500
	local player, fit, farthest, far = { x = px, y = py }, {}, nil, -1
	for _, p in ipairs(points or {}) do
		local d = dist(p, player)
		if d >= lo and d <= hi then fit[#fit + 1] = p end
		if d > far then farthest, far = p, d end
	end
	if #fit == 0 then return farthest end
	for _, p in ipairs(fit) do
		for _, a in ipairs(anchors or {}) do
			local d = dist(p, a)
			if d >= 20 and d <= (c.anchorRadius or 80) then return p end
		end
	end
	table.sort(fit, function(a, b) return (a.d or 0) < (b.d or 0) end)
	return fit[1 + math.floor((rng or math.random)() * math.max(1, math.floor(#fit / 4)))] or fit[1]
end

-- --- La partie en cours ------------------------------------------------------------------

local run = nil

local function worldObjects()
	return game and game.worldObject and game.worldObject.objects or {}
end

local function reachable(px, py, radius)
	local blocked = scavenge.blocker(scavenge.lockedDoors(worldObjects()), (config.scavenge or {}).doorRadius or 40)
	if not radius then return global_mode.reachablePoints(px, py, blocked) end
	return global_mode.reachablePoints(px, py, function(x, y, state)
		return (x - px) ^ 2 + (y - py) ^ 2 > radius ^ 2 or blocked(x, y, state)
	end)
end

local function cutscenePlaying()
	local ok, playing = pcall(function()
		if require('scripts/intro').isOpen() then return true end
		return cutscene and cutscene.state and cutscene.state:getCutscene() ~= nil
	end)
	return ok and playing == true
end

local function reducedMotion()
	local overlay = config.hud and config.hud.overlay
	return overlay ~= nil and overlay.reducedMotion == true
end

local MESSAGES = {
	cracked = { 'ds_mask_cracked', 'Mask cracked — The air is getting in' },
	broken = { 'ds_mask_broken', 'Mask badly cracked — Find another one' },
	failing = { 'ds_mask_failing', 'Mask about to fail — You are being poisoned' },
	picked = { 'ds_mask_picked', 'Fresh mask' },
	winded = { 'ds_mask_winded', 'Running burns your air — Slow down' },
	filterLow = { 'ds_filter_low', 'Filter clogging — Change it' },
	filterEmpty = { 'ds_filter_empty', 'Filter saturated — You can barely breathe' },
	filterPicked = { 'ds_filter_picked', 'Fresh filter' },
}
local FILTER_ORDER = { fine = 0, low = 1, empty = 2 }
local ORDER = { fine = 0, cracked = 1, broken = 2, failing = 3, none = 4 }

local function say(id, danger)
	hud.message(tr(MESSAGES[id][1], MESSAGES[id][2]), 3, nil, { danger = danger })
end

--- Court-il (sprint du jeu, et il avance vraiment) ?
local function sprinting(player, px, py)
	local from = run.from
	run.from = { x = px, y = py }
	return try(player, 'getSprinting') == true and from ~= nil and dist(from, run.from) > 0.2
end

--- Les ennemis abattus près du joueur éclaboussent le verre.
local function fallen(npc)
	if npc.dead or npc.IN_DEATH_QUEUE or npc._isValid == false then return true end
	return try(npc, 'isDead') == true
end

local function splatter(owner, px, py)
	local c = cfg().blood or {}
	if c.enabled == false then return end
	local range = c.range or 280
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		if npc and not fallen(npc) then
			local x, y = try(npc, 'getCenter')
			if x then
				local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
				run.near[npc] = d <= range and { x = x, y = y } or nil
			end
		end
	end
	for npc, at in pairs(run.near) do
		if fallen(npc) then
			run.near[npc] = nil
			local dx, dy = at.x - px, at.y - py
			local near = 1 - clamp(math.sqrt(dx * dx + dy * dy) / range, 0, 1)
			if run.mask:protecting() then
				visor_blood.add(run.splats, math.atan2(dy, dx), near, run.clock, owner.rng)
			end
		end
	end
	visor_blood.prune(run.splats, run.clock)
end

--- Le HUD du bas de l'écran (hud_frame.lua) : santé, armure, lumière, bruit, allure, armes et
-- munitions. En mode zombie il disparaît en entier.
local HUD_PARTS = { 'healthDisplay', 'armorDisplay', 'lightDisplay', 'noiseDisplay', 'moveSpeed',
	'visiblyArmed', 'chargeDisp', 'weaponHUD' }

local function hideElement(element)
	if type(element) ~= 'table' or not element.disableRendering or element.disabledRendering then return end
	if pcall(element.disableRendering, element) then run.hidden[#run.hidden + 1] = element end
end

--- À chaque image : le jeu en recrée (changement d'arme).
local function hideHud(player)
	if cfg().hideHud == false then return end
	local frame = player.hudFrame
	if not frame then return end
	hideElement(frame)
	for _, name in ipairs(HUD_PARTS) do hideElement(frame[name]) end
	for _, list in ipairs({ frame.weaponHUDs or {}, frame.chargeElements or {} }) do
		for _, element in pairs(list) do hideElement(element) end
	end
end

--- Ne rend que ce qui a été masqué ici : ce que le jeu cachait déjà le reste.
local function showHud()
	for _, element in ipairs(run and run.hidden or {}) do
		pcall(function()
			if not element.isValid or element:isValid() ~= false then element:enableRendering() end
		end)
	end
	if run then run.hidden = {} end
end

local function addSpot(list, x, y)
	list[#list + 1] = { x = x, y = y }
end

local function filterConfig() return run.mask:filterConfig() end

--- Repose les emplacements prévus qui ont été pris, hors des pieds du joueur.
local function refill(list, planned, px, py, gap)
	for _, spot in ipairs(planned or {}) do
		local present = false
		for _, s in ipairs(list) do
			if dist(s, spot) < 1 then present = true break end
		end
		if not present and dist(spot, { x = px, y = py }) > gap then addSpot(list, spot.x, spot.y) end
	end
end

--- Pose les masques et les filtres de départ ; au réapprovisionnement, repose ceux qui ont été pris.
local function scatter(owner)
	local px, py = owner:getPlayerPos()
	local f = filterConfig()
	if not run.planned then
		local points = reachable(px, py) or {}
		run.anchors = gasmask.anchors(worldObjects(), owner.scavenge and owner.scavenge.spots)
		local masks = gasmask.plan(cfg(), points, run.anchors, { x = px, y = py })
		if f then
			local c = { anchorRadius = cfg().anchorRadius, max = f.max, spacing = f.spacing, gap = f.gap,
				startGap = f.startGap, maskGap = f.maskGap }
			run.plannedFilters = gasmask.plan(c, points, run.anchors, { x = px, y = py }, masks)
		end
		run.planned = masks
		dlog(#run.planned .. ' masque(s) et ' .. #(run.plannedFilters or {}) .. ' filtre(s) de rechange, '
			.. #run.anchors .. ' repère(s)')
		px, py = owner:getPlayerPos() -- il a pu avancer pendant le calcul
		if not px then return end
	end
	refill(run.spots, run.planned, px, py, (cfg().pickupRadius or 22) * 3)
	if f then refill(run.filters, run.plannedFilters, px, py, (f.pickupRadius or 36) * 2) end
end

--- Une des pièces de `list` est-elle atteignable dans la zone ?
local function within(list, points, px, py, radius)
	local reach = (cfg().anchorRadius or 80)
	for _, s in ipairs(list) do
		if (s.x - px) ^ 2 + (s.y - py) ^ 2 <= radius ^ 2 then
			if #points == 0 then return true end
			for _, p in ipairs(points) do
				if (p.x - s.x) ^ 2 + (p.y - s.y) ^ 2 <= reach ^ 2 then return true end
			end
		end
	end
	return false
end

--- Où poser un secours.
local function rescueSpot(owner, safety, points, px, py)
	local spot = gasmask.pickNear({ safety = safety, anchorRadius = cfg().anchorRadius }, points, px, py,
		run.anchors, owner.rng)
	if spot then return spot end
	-- Passage étroit, aucune case dégagée : sur les pas du joueur, toujours atteignables.
	for i = #run.trail, 1, -1 do
		spot = run.trail[i]
		if dist(spot, { x = px, y = py }) >= (safety.minDist or 150) then break end
	end
	return spot or { x = px, y = py + 32 }
end

--- Un masque doit toujours être trouvable : s'il n'y en a plus à portée quand on en a besoin,
-- on en pose un (étages, égouts, portes refermées : les emplacements de départ n'y suffisent pas).
function gasmask.ensureNearby(owner)
	local c, mask = cfg(), run.mask
	local safety = c.safety or {}
	local px, py = owner:getPlayerPos()
	if not px then return false end
	local none = not mask:protecting()
	if not none and mask.integrity >= (safety.below or 0.5) then return false end
	-- Un masque de secours à la fois, sauf quand on n'en a plus du tout. Demandé d'abord : le
	-- parcours des cases atteignables, toutes les 2 s, ne servait alors à rien.
	if not none and run.cooldown > 0 then return false end
	local radius = safety.radius or 900
	local points = reachable(px, py, radius) or {}
	if within(run.spots, points, px, py, radius) then return false end
	local spot = rescueSpot(owner, safety, points, px, py)
	addSpot(run.spots, spot.x, spot.y)
	run.cooldown = safety.every or 30
	dlog('masque de secours @ ' .. math.floor(spot.x) .. ',' .. math.floor(spot.y))
	return true
end

--- De même pour le filtre : jamais à court loin de tout.
function gasmask.ensureFilter(owner)
	local mask = run.mask
	local f = mask:filterConfig()
	if not f or not mask:protecting() then return false end
	local safety = f.safety or {}
	local px, py = owner:getPlayerPos()
	if not px or mask.filter >= (safety.below or 0.4) then return false end
	if mask.filter > 0 and run.filterCooldown > 0 then return false end
	local radius = safety.radius or 900
	local points = reachable(px, py, radius) or {}
	if within(run.filters, points, px, py, radius) then return false end
	local spot = rescueSpot(owner, safety, points, px, py)
	addSpot(run.filters, spot.x, spot.y)
	run.filterCooldown = safety.every or 30
	dlog('filtre de secours @ ' .. math.floor(spot.x) .. ',' .. math.floor(spot.y))
	return true
end

local function nearest(px, py, list)
	local best, bestD = nil, nil
	for i, s in ipairs(list or run.spots) do
		local d = math.sqrt((s.x - px) ^ 2 + (s.y - py) ^ 2)
		if not bestD or d < bestD then best, bestD = i, d end
	end
	return best, bestD
end

--- Le masque au sol remplace celui du joueur, avec le geste (gasmask_swap).
local function wearMask(player)
	local mask = run.mask
	swap.begin(mask, run.splats, player, reducedMotion())
	mask:equip()
	run.splats = {} -- un masque neuf est propre
	run.stage, run.filterStage, run.winded = 'fine', 'fine', nil
	run.figures = {}
	say('picked')
end

local function wearFilter()
	run.mask:refilter()
	run.filterStage, run.winded = 'fine', nil
	say('filterPicked')
end

-- --- Changer de masque ou de filtre : l'invite du jeu -------------------------------------

local function clearPrompt()
	local prompt = run and run.prompt
	if not prompt then return end
	run.prompt, run.promptAt = nil, nil
	pcall(function()
		if not prompt.isValid or prompt:isValid() ~= false then prompt:kill() end
	end)
end

local function promptText()
	if not run.offerMask then return tr('ds_filter_change', 'Change filter') end
	if run.mask:protecting() then return tr('ds_mask_change', 'Change mask') end
	return tr('ds_mask_take', 'Put on the mask')
end

local function showPrompt(spot)
	if not spot then return clearPrompt() end
	if not (gui and gui.create and game and game.addHUDElement and keyBinding) then return end
	if run.prompt and run.prompt.isValid and run.prompt:isValid() == false then run.prompt, run.promptAt = nil, nil end
	if not run.prompt then
		local prompt = gui.create('HUDKeyPrompt')
		run.prompt = prompt
		prompt:setCommand(keyBinding.COMMANDS.INTERACT)
		prompt:addDepth(playerActor.UI_PROMPTS_DEPTH)
		game.addHUDElement(prompt)
	end
	local text = promptText()
	if run.promptAt ~= spot or run.promptText ~= text then
		run.promptAt, run.promptText = spot, text
		run.prompt:setText(text)
		run.prompt:setCenterObject(spot, gasmask.PROMPT_X, gasmask.PROMPT_Y)
	end
end

--- La touche d'interaction : le masque ou le filtre proposé est pris.
function gasmask.interact()
	local offer = run and run.offer
	if not offer then return false end
	local list = run.offerMask and run.spots or run.filters
	for i, spot in ipairs(list) do
		if spot == offer then
			table.remove(list, i)
			run.offer = nil
			clearPrompt()
			-- le masque à l'image suivante : le geste et le souffle partent ensemble (step)
			if run.offerMask then run.taken = true else wearFilter() end
			audio_director.play('ds_pickup_ammo')
			return true
		end
	end
	return false
end

--- Avant le jeu, la touche va au masque ou au filtre proposé ; sinon elle reste au jeu.
local function hook()
	local selector = objectSelector
	if not selector or type(selector.attemptInteract) ~= 'function' then return end
	if run.hook and run.hook.selector == selector then return end
	local mine, original = run, selector.attemptInteract
	local ours = function(self, player, index, ...)
		if index == nil and run == mine then
			local ok, used = pcall(gasmask.interact)
			if ok and used then return true end
		end
		return original(self, player, index, ...)
	end
	selector.attemptInteract = ours
	run.hook = { selector = selector, original = original, ours = ours }
end

local function unhook()
	local h = run and run.hook
	-- repris par un autre module entre-temps : le nôtre reste, inerte
	if h and h.selector.attemptInteract == h.ours then h.selector.attemptInteract = h.original end
	if run then run.hook = nil end
end

--- Le masque ou le filtre à portée, s'il vaut mieux que celui du joueur. Le masque d'abord : il
-- vient avec son filtre. Rien pendant le geste.
local function offer(px, py)
	local c, mask = cfg(), run.mask
	local f = mask:filterConfig()
	run.offer, run.offerMask = nil, nil
	if swap.getState() then return nil end
	if not mask:protecting() or mask.integrity < (c.swapBelow or 0.95) then
		local i, d = nearest(px, py)
		if i and d <= (c.pickupRadius or 36) then
			run.offer, run.offerMask = run.spots[i], true
			return run.offer
		end
	end
	if f and mask:protecting() and mask.filter < (f.swapBelow or 0.8) then
		local i, d = nearest(px, py, run.filters)
		if i and d <= (f.pickupRadius or 36) then run.offer = run.filters[i] end
	end
	return run.offer
end

local VOICES = { 'ds_external_moan_normal', 'ds_external_growl_normal', 'ds_external_snarl_sprinter',
	'ds_external_scream_normal', 'ds_external_whimper_screamer', 'ds_external_sob_screamer' }

--- Silhouettes et voix qui n'existent pas, de plus en plus souvent.
local function hallucinate(owner, player, px, py, dt)
	local c, mask = cfg(), run.mask
	local e = mask:exposure()
	for i = #run.figures, 1, -1 do
		local f = run.figures[i]
		f.age = f.age + dt
		if f.age >= f.life or (f.x - px) ^ 2 + (f.y - py) ^ 2 < 60 ^ 2 then table.remove(run.figures, i) end
	end
	if e <= 0 or c.hallucinations == false then run.nextVision = nil return end
	local rng = owner.rng or math.random
	local every = (c.visionEvery or 16) + ((c.visionEveryMin or 3) - (c.visionEvery or 16)) * e
	run.nextVision = math.min(run.nextVision or every * 0.5, every) - dt
	if run.nextVision > 0 then return end
	run.nextVision = every * (0.7 + 0.6 * rng())
	local facing = math.rad(tonumber(try(player, 'getViewAngle')) or 0)
	if rng() < 0.65 then
		for _ = 1, e > 0.7 and 1 + math.floor(rng() * 3) or 1 do
			local a = facing + (rng() - 0.5) * 2.4
			local r = 110 + rng() * 170
			run.figures[#run.figures + 1] = { x = px + math.cos(a) * r, y = py + math.sin(a) * r,
				age = 0, life = 0.7 + rng() * 1.4 }
		end
	end
	if rng() < 0.75 then
		local a, r = rng() * 2 * math.pi, 90 + rng() * 160
		audio_director.play(VOICES[1 + math.floor(rng() * #VOICES)] or VOICES[1],
			px + math.cos(a) * r, py + math.sin(a) * r, nil, 0.5 + 0.5 * e)
	end
end

--- Mains qui tremblent : la vue et la visée partent en petits à-coups.
local function tremble(owner, dt)
	local c, mask = cfg(), run.mask
	local below = c.trembleBelow or 0.5
	local level = mask:level()
	if level >= below or reducedMotion() or c.tremble == false or not (camera and camera.addRecoil) then
		run.shaking = 0
		return
	end
	local strength = 1 - level / below
	local rng = owner.rng or math.random
	run.trembleWait = (run.trembleWait or 1) - dt
	if run.trembleWait <= 0 then
		run.shaking = 0.25 + 0.6 * strength
		run.trembleWait = 1 + (1 - strength) * 4 + rng()
	end
	if run.shaking <= 0 then return end
	run.shaking = run.shaking - dt
	run.beat = (run.beat or 0) - dt
	if run.beat > 0 then return end
	run.beat, run.side = 0.045, -(run.side or 1)
	local force = (c.trembleForce or 3.5) * strength
	camera:addRecoil(run.side * force * (0.5 + rng()), -run.side * force * (rng() - 0.3))
end

local function health(player)
	local value = tonumber(try(player, 'getHealth'))
	local max = tonumber(try(player, 'getMaxHealth'))
	if not value or not max or max <= 0 then return nil end
	return value, max, value + (tonumber(try(player, 'getTempHealth')) or 0)
end

local function drain(player, share, value, max)
	local mask = run.mask
	mask.owed = mask.owed + share * max
	local amount = math.floor(mask.owed)
	if amount < 1 then return 0 end
	mask.owed = mask.owed - amount
	local lethal = actor and actor.DAMAGE_TYPE and actor.DAMAGE_TYPE.LETHAL
	if amount >= value and player.takeDamage then
		player:takeDamage(max * 10, lethal, player, nil)
	else
		player:changeHealth(-math.min(amount, value))
	end
	return amount
end

local function zombieRun(owner)
	return cfg().enabled ~= false and owner.features and owner.features.zombie == true
		and owner.modeActive == true and (owner.mode == 'global' or owner.mode == 'quarantine')
end

local function start(owner, player, total)
	local kept = owner.keptFact and owner:keptFact(gasmask.FACT)
	local filter = owner.keptFact and owner:keptFact(gasmask.FILTER_FACT)
	run = { mask = gasmask.newMask(cfg(), cfg().start ~= false, kept), spots = {}, filters = {}, figures = {},
		filterCooldown = 0,
		trail = {}, hidden = {}, splats = {}, near = setmetatable({}, { __mode = 'k' }), cooldown = 0, check = 0, clock = 0, last = total, shaking = 0, flash = 0,
		seed = math.floor(((owner.rng or math.random)()) * 100000) }
	if filter then run.mask.filter = clamp(filter, 0, 1) end
	run.stage = run.mask:stage()
	run.filterStage = run.mask:filterStage()
	run.delay = 0.5 -- le temps que la carte et ses caches soient en place
	pcall(require, 'localization/gasmask')
end

local function step(owner, dt)
	local player = getPlayerActor and getPlayerActor() or nil
	if not player then return end
	local value, max, total = health(player)
	if not value then return end
	if not run then start(owner, player, total) end
	local c, mask = cfg(), run.mask
	run.clock = run.clock + dt
	hideHud(player)
	local px, py = owner:getPlayerPos()
	if not px then return end
	local dead = owner.playerDead or (owner.isPlayerDead and owner:isPlayerDead()) or value <= 0
	local frozen = dead or cutscenePlaying()

	local lost = (run.last - total) / max
	run.last = total
	if not frozen and mask:hit(lost) then
		run.flash = 0.35
		run.hitAt = run.clock
		run.impacts = (run.impacts or 0) + 1
	end
	run.flash = math.max(0, run.flash - dt)

	if run.delay then
		run.delay = run.delay - dt
		if run.delay <= 0 then
			run.scattering = run.scattering or spread.new(function() scatter(owner) end)
			if spread.step(run.scattering) then run.delay, run.scattering = nil, nil end
		end
	end
	local last = run.trail[#run.trail]
	if not last or dist(last, { x = px, y = py }) >= 120 then
		run.trail[#run.trail + 1] = { x = px, y = py }
		if #run.trail > 12 then table.remove(run.trail, 1) end
	end

	swap.update(dt, frozen)
	if not frozen then
		if run.taken then
			run.taken = nil
			wearMask(player)
		end
		visor_spores.update(mask, dt, px, py) -- avant : l'usure du filtre en dépend
		mask:breathe(dt, sprinting(player, px, py))
		if mask.air < 0.35 and not run.winded and not mask:saturated() then
			run.winded = true
			say('winded', true)
		elseif mask.air > 0.7 then
			run.winded = nil
		end
		splatter(owner, px, py)
		local share = mask:step(dt)
		if share > 0 and drain(player, share, value, max) > 0 then
			local _, _, now = health(player)
			run.last = now or run.last -- la perte due à l'air n'est pas un coup
		end
		run.cooldown = math.max(0, run.cooldown - dt)
		run.check = run.check - dt
		if run.check <= 0 and not run.delay then
			run.check = 2
			gasmask.ensureNearby(owner)
			gasmask.ensureFilter(owner)
		end
		run.filterCooldown = math.max(0, run.filterCooldown - dt)
		hallucinate(owner, player, px, py, dt)
		tremble(owner, dt)
	end

	-- morsure et infection sur le verre ; la peur presse le souffle
	local seen = signs.update(dt, { owner = owner, px = px, py = py, frozen = frozen, reduced = reducedMotion(), mask = mask })
	gasmask_audio.update(dt, mask, player, px, py, frozen or swap.holding()) -- verre et respiration

	local stage = mask:stage()
	-- Sans masque, la visière éclatée le dit (gasmask_view) : pas de texte.
	if not dead and ORDER[stage] > ORDER[run.stage] then
		if stage == 'none' then run.check = 0 else say(stage, true) end -- un secours tout de suite
	end
	run.stage = stage
	local filterStage = mask:filterStage()
	if not dead and FILTER_ORDER[filterStage] > FILTER_ORDER[run.filterStage] then
		say(filterStage == 'empty' and 'filterEmpty' or 'filterLow')
		if filterStage == 'empty' then run.check = 0 end
	end
	run.filterStage = filterStage
	if not frozen then
		hook()
		showPrompt(offer(px, py))
	else
		run.offer = nil
		clearPrompt()
	end
	if player.setFact then pcall(player.setFact, player, gasmask.FILTER_FACT, mask.filter) end
	if player.setFact then pcall(player.setFact, player, gasmask.FACT, mask:level()) end

	local arrow = nil
	if not mask:protecting() or mask.integrity < ((c.safety or {}).below or 0.5) then
		local i, d = nearest(px, py)
		if i then arrow = { x = run.spots[i].x, y = run.spots[i].y, distance = d } end
	end
	local f = mask:filterConfig()
	if not arrow and f and mask:protecting() and mask.filter < ((f.safety or {}).below or 0.4) then
		local i, d = nearest(px, py, run.filters)
		if i then arrow = { x = run.filters[i].x, y = run.filters[i].y, distance = d } end
	end
	view.set(swap.model({
		hidden = frozen, signs = seen, time = run.clock, reduced = reducedMotion(), px = px, py = py,
		air = mask:protecting() and mask.air or 0, blood = run.splats,
		integrity = mask:level(), exposure = mask:exposure(), grace = mask.grace,
		choking = not mask:protecting() and mask.grace <= 0,
		health = clamp((tonumber(try(player, 'getHealth')) or value) / max, 0, 1),
		flash = run.flash, hitAt = run.hitAt, impacts = run.impacts or 0, seed = run.seed,
		spots = run.spots, filters = run.filters, figures = run.figures, arrow = arrow, cfg = c,
		spores = mask.spores,
	}))
	view.attach()
end

--- Spores d'un nid fongique (scripts/fungal_nests.lua) : `share` = part du filtre encrassée en
-- plus, et le souffle se fait lourd. Sans filtre réglé, c'est la réserve d'air qui baisse.
-- @return faux sans masque qui protège : les spores atteignent alors le joueur lui-même
function gasmask.spores(share)
	local mask = run and run.mask
	if not mask or not mask:protecting() or not share or share <= 0 then return false end
	if mask:filterConfig() then
		mask.filter = math.max(0, mask.filter - share)
	else
		mask.air = math.max(0, mask.air - share * 4)
	end
	mask.spored = 0.6 -- s : respiration forcée (gasmask_audio)
	return true
end

function gasmask.update(owner, dt)
	if not dt or dt <= 0 then return end
	if not zombieRun(owner) then
		if run then gasmask.stop() end
		return
	end
	if run and run.failed then return end
	local ok, err = pcall(step, owner, dt)
	if not ok then
		dlog('ERREUR, abandonné : ' .. tostring(err))
		gasmask.stop()
		run = { failed = true }
	end
end

--- Entre deux vagues, les masques pris reviennent à leur place.
function gasmask.onEvent(owner, ev)
	if not (ev and ev.type == 'intermission_start' and run and run.planned) then return end
	local ok, err = pcall(scatter, owner)
	if not ok then dlog('réapprovisionnement : ' .. tostring(err)) end
end

--- Rend la barre de vie et tout le dessin.
function gasmask.stop()
	clearPrompt()
	unhook()
	showHud()
	swap.stop()
	view.stop()
	signs.stop()
	gasmask_audio.stop()
	run = nil
end

function gasmask.getState() return run end

return gasmask
