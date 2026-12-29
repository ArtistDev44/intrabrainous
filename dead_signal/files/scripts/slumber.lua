-- DEAD SIGNAL — infectés endormis dans le décor, pris dans le mycélium (mode zombie).
--
-- Assis sur un banc ou un canapé, adossés à un mur, recroquevillés à son pied. Ils respirent
-- et tressaillent : ce ne sont pas des cadavres. Le bruit (tir, course), la lampe torche
-- braquée sur eux ou le contact les agitent ; ils grognent, frémissent, puis se lèvent. Une
-- blessure les réveille toujours (controller:updateHorde). Marcher sans lumière passe.
--
-- Ni les statues et rôdeurs des vagues (debout), ni les faux morts (couchés, fake_dead.lua),
-- ni les dormeurs du métro (sourdine_endormis.lua) : la campagne SOURDINE n'en a pas.
--
-- PLACEMENT à l'exécution, les cartes ne sont pas touchées, et DÉTERMINISTE : la même carte
-- donne les mêmes places (tri par une empreinte de la carte et de la position). Chacun
-- n'apparaît que loin du joueur et hors de sa vue. Contre un mur plat ou sur un siège,
-- avec de quoi passer devant : ils ne barrent ni un couloir ni une porte.
-- Hors vague et hors plafond, comme les ennemis d'une carte (z.converted).
--
-- LE DESSIN : les images « pose_slump » de leur planche (zombie_painter.lua), à la place du
-- torse ; les jambes du jeu sortent du champ. La zone de tir suit (crawl_hitbox.lua).
-- Réglages : config.slumber et Options > « Infectés endormis ». Rien n'est sauvegardé.
local slumber = {}

local config = require('scripts/config')
local log = require('scripts/log')
local zombie_anim = require('scripts/zombie_anim')
local pace = require('scripts/pace')
local global_mode = require('scripts/global_mode')
local settings = require('scripts/settings')
local spread = require('scripts/spread')

local floor, ceil, max, min, sin, cos, sqrt, abs, pi =
	math.floor, math.ceil, math.max, math.min, math.sin, math.cos, math.sqrt, math.abs, math.pi
local FAR = 100000 -- px : les jambes du jeu sont dessinées hors champ
local GROUP = 'nid'
-- siège : quad du décor posé par la carte (le dossier est en haut de l'image à l'angle 0)
local SEATS = { '^park_bench_%d+$', '^chair_waiting_room$', '^[Ss]ofa_%dx1_%d+$' }
-- forme : 1 adossé, 2 assis sur un siège, 3 recroquevillé
local KINDS = { wall = 1, seat = 2, curl = 3 }

local state -- { world, map, spots, scan, chosen, clock, wait, nextWake, pool }
local drawn = setmetatable({}, { __mode = 'k' }) -- [npc] = { wrapper, own }

local function cfg() return config.slumber end
local function dlog(msg) log.write('[DS] dormeur : ' .. tostring(msg)) end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function isGone(npc)
	return npc.dead == true or npc.IN_DEATH_QUEUE == true or npc._isValid == false
end

--- Empreinte stable d'un texte, puis d'un point : le même ordre à chaque partie.
local function hash(text, x, y)
	local h = 7
	for i = 1, #text do h = (h * 48271 + text:byte(i) + 1) % 2147483647 end
	h = (h * 48271 + floor(x) + 1) % 2147483647
	h = (h * 48271 + floor(y) + 1) % 2147483647
	return (h * 48271) % 2147483647
end

--- Combien en poser, selon le réglage du joueur.
function slumber.wanted()
	local c = cfg()
	if not (c and c.enabled) then return 0 end
	return floor(c.total * settings.scale('slumber') + 0.5)
end

local function active(owner)
	if not (owner.mode and owner.features and owner.features.zombie) or owner.sheltered
		or owner.playerDead then return false end
	local sourdine = package.loaded['scripts/sourdine_campaign']
	return not (sourdine and sourdine.isMap and sourdine.isMap(owner.currentMapID))
end

-- ---------------------------------------------------------------------------
-- Les places
-- ---------------------------------------------------------------------------

local function isSeat(quad)
	quad = tostring(quad)
	for _, pattern in ipairs(SEATS) do
		if quad:find(pattern) then return true end
	end
	return false
end

local function order(a, b)
	if a.key ~= b.key then return a.key < b.key end
	if a.x ~= b.x then return a.x < b.x end
	return a.y < b.y
end

--- Range selon order(), par petits paquets d'empreintes voisines : d'un bloc, les cases
-- d'ANTIDOTE prenaient près d'une demi-seconde. Les empreintes vont de 0 à 2147483646.
local function sorted(list)
	local packs, out = {}, {}
	local count = max(1, ceil(#list / 64))
	for i, p in ipairs(list) do
		local k = floor(p.key / 2147483647 * count) + 1
		packs[k] = packs[k] or {}
		packs[k][#packs[k] + 1] = p
		if i % 500 == 0 then spread.pause() end
	end
	for k = 1, count do
		if packs[k] then
			table.sort(packs[k], order)
			for _, p in ipairs(packs[k]) do out[#out + 1] = p end
			spread.pause()
		end
	end
	return out
end

--- Lit le décor et les cases accessibles. Les sièges d'abord, puis le reste, chacun dans
-- l'ordre de son empreinte.
local function survey(owner, px, py)
	local map = tostring(owner.currentMapID)
	local seats, floors, doors = {}, {}, {}
	for i, object in ipairs(owner.currentWorldObj and owner.currentWorldObj.objects or {}) do
		if i % 100 == 0 then spread.pause() end
		local seat = isSeat(object.quad)
		if seat or tostring(object.class):find('door', 1, true) then
			local x, y = try(object, 'getCenter')
			if x and seat then
				seats[#seats + 1] = { x = x, y = y, seat = true, angle = tonumber(object.angle) or 0,
					key = hash(map, x, y) }
			elseif x then
				doors[#doors + 1] = { x, y }
			end
		end
	end
	for i, p in ipairs(global_mode.reachablePoints(px, py) or {}) do
		floors[#floors + 1] = { x = p.x, y = p.y, key = hash(map, p.x, p.y) }
		if i % 200 == 0 then spread.pause() end
	end
	-- au plus la moitié sur des sièges
	local spots = {}
	for _, s in ipairs(sorted(seats)) do spots[#spots + 1] = s end
	for _, s in ipairs(sorted(floors)) do spots[#spots + 1] = s end
	return spots, doors
end

local function clear(ax, ay, bx, by) return zombie_anim.clearLine(ax, ay, bx, by) end

local function farFrom(list, x, y, gap)
	for _, p in ipairs(list) do
		if ((p.x or p[1]) - x) ^ 2 + ((p.y or p[2]) - y) ^ 2 < gap * gap then return false end
	end
	return true
end

--- De quoi passer devant : la vue libre jusqu'à cfg.passage de l'appui, sur toute la largeur.
local function roomy(x, y, fx, fy, depth)
	for side = -1, 1 do
		local sx, sy = x - fy * side * 16, y + fx * side * 16
		if not clear(x, y, sx, sy) or not clear(sx, sy, sx + fx * depth, sy + fy * depth) then return false end
	end
	return true
end

--- Sur un siège : le bassin un peu devant le centre, les jambes dans le vide devant.
local function seatSpot(candidate)
	local c = cfg()
	local facing = candidate.angle + pi / 2
	local fx, fy = cos(facing), sin(facing)
	local x, y = candidate.x + fx * c.seatOffset, candidate.y + fy * c.seatOffset
	local ex, ey = candidate.x + fx * c.seatExit, candidate.y + fy * c.seatExit
	if not global_mode.isWalkable(ex, ey) or not clear(ex, ey, ex + fx * c.passage / 2, ey + fy * c.passage / 2) then
		return nil
	end
	return { x = x, y = y, exit = { ex, ey }, facing = facing, kind = KINDS.seat }
end

--- Contre le mur le plus proche de cette case, ou nil.
local function wallSpot(candidate)
	local c = cfg()
	local x, y = candidate.x, candidate.y
	local first = candidate.key % 4
	for turn = 0, 3 do
		local side = (first + turn) % 4
		local dx, dy = ({ 1, 0, -1, 0 })[side + 1], ({ 0, 1, 0, -1 })[side + 1]
		if not clear(x, y, x + dx * c.reach, y + dy * c.reach) then
			local free, hit = 0, c.reach
			for _ = 1, 6 do
				local mid = (free + hit) / 2
				if clear(x, y, x + dx * mid, y + dy * mid) then free = mid else hit = mid end
			end
			local sx, sy = x + dx * (hit - c.wall), y + dy * (hit - c.wall)
			-- un mur plat : de part et d'autre aussi, jamais le montant d'une ouverture
			local flat = true
			for edge = -1, 1, 2 do
				local ex, ey = sx - dy * edge * 14, sy + dx * edge * 14
				if clear(ex, ey, ex + dx * (c.wall + 6), ey + dy * (c.wall + 6)) then flat = false end
			end
			if flat and global_mode.isWalkable(sx, sy) and roomy(sx, sy, -dx, -dy, c.passage - c.wall) then
				return { x = sx, y = sy, exit = { sx, sy }, facing = math.atan2(-dy, -dx),
					kind = candidate.key % 7 < 3 and KINDS.curl or KINDS.wall }
			end
		end
	end
end

--- Les amas fongiques déjà posés (scripts/fungal_nests.lua) : pas de dormeur dans leurs spores.
local function nestsList()
	local nests = package.loaded['scripts/fungal_nests']
	local run = nests and nests.getState and nests.getState()
	return run and run.list or {}
end

--- Examine quelques candidates de plus, jusqu'à avoir assez de places.
local function choose(wanted)
	local c = cfg()
	local seats = 0
	for _, s in ipairs(state.chosen) do
		if s.kind == KINDS.seat then seats = seats + 1 end
	end
	local budget = c.scanPerFrame
	while #state.chosen < wanted and budget > 0 and state.scan < #state.spots do
		state.scan = state.scan + 1
		local candidate = state.spots[state.scan]
		if (not candidate.seat or seats < ceil(wanted / 2))
			and farFrom(state.chosen, candidate.x, candidate.y, c.spacing)
			and farFrom(state.doors, candidate.x, candidate.y, c.doorGap)
			and farFrom(nestsList(), candidate.x, candidate.y, c.nestGap) then
			budget = budget - 1
			local spot = candidate.seat and seatSpot(candidate) or not candidate.seat and wallSpot(candidate)
			if spot then
				state.chosen[#state.chosen + 1] = spot
				if candidate.seat then seats = seats + 1 end
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

--- Image de ce dormeur : l'expiration, puis l'inspiration, chacun à son rythme.
function slumber.poseName(st, t)
	local period = cfg().breath * (st.stir and 0.3 or 1)
	local inhale = ((t or 0) / period + st.seed) % 1 < 0.45
	return 'pose_slump_' .. ((st.kind - 1) * 2 + (inhale and 2 or 1))
end

local function isLegs(anim)
	local images = anim and anim.images
	return images ~= nil and tostring(images.baseSpriteName):find('legs', 1, true) ~= nil
end

local function wrapDraw(npc)
	local avatar = npc.avatar
	if drawn[npc] or type(avatar) ~= 'table' or type(avatar.advanceAnimations) ~= 'function' then return end
	local original = avatar.advanceAnimations
	local entry = { own = rawget(avatar, 'advanceAnimations') }
	entry.wrapper = function(self, x, y, rot, anims, section, reverse)
		local st = npc.__dsNest
		local anim = anims and anims[1]
		-- à terre (downed.lua) ou mort : leur dessin à eux
		if not st or not anim or npc.__dsDown or isGone(npc) then
			return original(self, x, y, rot, anims, section, reverse)
		end
		local quad = zombie_anim.quadOf(npc.animVar or '', slumber.poseName(st, state and state.clock))
		if not (quad and quad.quad) then return original(self, x, y, rot, anims, section, reverse) end
		if isLegs(anim) then return original(self, x + FAR, y + FAR, rot, anims, section, reverse) end
		zombie_anim.settle(anim)
		local frame, ox, oy = anim.curFrame, anim.origOffX, anim.origOffY
		anim.curFrame, anim.origOffX, anim.origOffY = quad.quad, (tonumber(quad.w) or 48) / 2,
			(tonumber(quad.h) or 48) / 2
		local ok, err = pcall(original, self, x, y, rot + (st.twitch or 0), { anim }, section, reverse)
		anim.curFrame, anim.origOffX, anim.origOffY = frame, ox, oy
		if not ok then dlog('dessin : ' .. tostring(err)) end
	end
	drawn[npc] = entry
	avatar.advanceAnimations = entry.wrapper
end

-- ---------------------------------------------------------------------------
-- Endormir, réveiller
-- ---------------------------------------------------------------------------

local function isGunfire(soundType)
	local gunfire = noise and noise.GUNFIRE_NOISES
	if type(gunfire) == 'table' then return gunfire[soundType] == true end
	return soundType == 2
end

--- Un tir qu'il entend l'agite d'un coup (un silencieux porte moins loin).
local function listen(npc)
	if rawget(npc, '__dsNestEar') then return end
	local hear = npc.onHearSound
	if type(hear) ~= 'function' then return end
	npc.__dsNestEar = true
	npc.onHearSound = function(self, x, y, radius, soundType, ...)
		local st = self.__dsNest
		if st and type(x) == 'number' and isGunfire(soundType) then
			local nx, ny = try(self, 'getCenter')
			local reach = min(tonumber(radius) or cfg().shotRange, cfg().shotRange)
			if nx and (nx - x) ^ 2 + (ny - y) ^ 2 <= reach * reach then st.startled = true end
		end
		return hear(self, x, y, radius, soundType, ...)
	end
end

--- Endort ce zombie à cette place. @return son état, ou nil s'il n'a pas les images
function slumber.put(owner, z, spot)
	local npc = z.actor
	if not zombie_anim.quadOf(npc.animVar or '', 'pose_slump_1') then return nil end
	z.dormant, z.senses, z.group = true, nil, GROUP
	-- ennemi de la carte : hors vague, hors plafond ; le scan global ne le reprend pas
	global_mode.markConverted(npc, z.category)
	z.converted, z.ambient = true, nil
	npc.__dsDormant = true
	try(npc, 'setCanUsePath', false)
	local st = { z = z, spot = spot, kind = spot.kind, agite = 0, seed = (hash('dort', spot.x, spot.y) % 1000) / 1000 }
	npc.__dsNest = st
	npc.meleeQueue = false
	listen(npc)
	wrapDraw(npc)
	try(npc, 'setUpdated', true)
	return st
end

local function scale(npc, stretch)
	local avatar = npc.avatar
	if type(avatar) ~= 'table' or type(avatar.setRenderScale) ~= 'function' then return end
	local mirrored = (tonumber(avatar.rScaleX) or 1) < 0 and -1 or 1
	pcall(avatar.setRenderScale, avatar, mirrored * stretch, 2 - stretch)
end

--- Rend le zombie au jeu (réveillé, blessé, mort).
local function release(npc)
	npc.__dsNest = nil
	if not isGone(npc) then scale(npc, 1) end
	try(npc, 'setTargetViewAngleOverride', nil)
	try(npc, 'setUpdated', true)
end

--- Il se lève : hors du siège, et un temps avant de pouvoir frapper.
local function rose(st)
	local npc = st.z.actor
	release(npc)
	if isGone(npc) then return end
	try(npc, 'setCanUsePath', true)
	local exit = st.spot.exit
	if exit and not npc.__dsDown then
		-- assis, il glisse jusqu'à sa place debout au lieu d'y apparaître (scripts/pace.lua)
		local x, y = try(npc, 'getCenter')
		if not (x and (x - exit[1]) ^ 2 + (y - exit[2]) ^ 2 > 1 and pace.slide(npc, exit[1], exit[2])) then
			try(npc, 'setPos', exit[1], exit[2])
		end
	end
	if type(npc.meleeCooldown) == 'number' then npc.meleeCooldown = max(npc.meleeCooldown, cfg().grace) end
end

local function sound(npc, volume)
	local ok, audio = pcall(require, 'scripts/audio_director')
	if ok and audio.playAt then pcall(audio.playAt, cfg().sound, npc, volume) end
end

--- La lampe torche allumée du joueur est-elle braquée sur ce point ?
local function lit(player, px, py, x, y, d)
	local c = cfg()
	local lamp = player and player.flashlight
	if type(lamp) ~= 'table' or not lamp.used or lamp.disrupted or d > c.lampRange then return false end
	local view = tonumber(try(player, 'getViewAngle'))
	if not view then return false end
	local off = (math.atan2(y - py, x - px) - math.rad(view) + pi) % (2 * pi) - pi
	return abs(off) <= math.rad(c.lampCone)
end

--- Ce qu'il entend et voit à travers ses paupières pendant cette image.
local function stimulate(st, dt, player, px, py, speed)
	local c = cfg()
	local x, y = st.spot.x, st.spot.y
	local d = sqrt((x - px) ^ 2 + (y - py) ^ 2)
	local gain = 0
	if st.startled or d <= c.contact and clear(px, py, x, y) then
		st.agite = 1
		return
	elseif speed > c.run and d <= c.runRange and clear(px, py, x, y) then
		gain = c.runRate
	end
	if lit(player, px, py, x, y, d) and clear(px, py, x, y) then gain = gain + c.lampRate end
	if gain > 0 then st.agite = min(1, st.agite + gain * dt)
	else st.agite = max(0, st.agite - c.calm * dt) end
end

--- Une image d'un dormeur. @return false s'il n'est plus à suivre
local function advance(owner, st, dt, player, px, py, speed)
	local c = cfg()
	local z, npc = st.z, st.z.actor
	if isGone(npc) then release(npc) return false end
	-- blessé, amputé ou réveillé par le jeu
	if not z.dormant or npc.__dsDown or npc.__dsMaim then
		if z.dormant and owner.wakeZombie then pcall(owner.wakeZombie, owner, z, nil, 'blessure') end
		rose(st)
		return false
	end
	z.nextSight = (owner.gameTime or 0) + 1 -- les yeux fermés
	try(npc, 'setPos', st.spot.x, st.spot.y)
	try(npc, 'setVelocity', 0, 0)
	try(npc, 'setTargetViewAngleOverride', math.deg(st.spot.facing) % 360)
	try(npc, 'forceViewAngle')
	if px then stimulate(st, dt, player, px, py, speed) end
	if st.stir then
		st.stir = st.stir - dt
		st.twitch = sin(state.clock * 37) * 0.09
		scale(npc, 1)
		if st.stir <= 0 then
			local ok, woke = pcall(owner.wakeZombie, owner, z, nil, 'bruit')
			if ok and woke then rose(st) return false end
			-- refusé (plafond de poursuivants d'ANTIDOTE) : il se rendort
			st.stir, st.agite, st.warned = nil, 0, nil
		end
	else
		local t = state.clock + st.seed * 7
		-- la poitrine se soulève, et un tressaillement de loin en loin
		scale(npc, 1 + max(0, sin(t * 2 * pi / c.breath)) * c.swell)
		st.twitch = t % c.twitchEvery < 0.25 and sin(t * 40) * 0.07 or nil
		if st.agite >= c.alert and not st.warned then
			st.warned = true
			sound(npc, 0.5)
		elseif st.agite < c.alert / 2 then
			st.warned = nil
		end
		-- un seul réveil à la fois (la cadence de scripts/pace.lua)
		if st.agite >= 1 and state.clock >= state.nextWake then
			state.nextWake = state.clock + c.between
			st.stir = c.stir
			sound(npc, 1)
		end
	end
	try(npc, 'setUpdated', true)
	return true
end

-- ---------------------------------------------------------------------------
-- Cycle de vie
-- ---------------------------------------------------------------------------

--- Fait apparaître, loin et hors de vue, une place choisie et encore vide.
local function populate(owner, player, px, py)
	local c = cfg()
	for _, spot in ipairs(state.chosen) do
		if not spot.done then
			local d = sqrt((spot.x - px) ^ 2 + (spot.y - py) ^ 2)
			if d >= c.spawnMin and not (owner.playerSeesPoint and owner:playerSeesPoint(player, px, py, spot)) then
				spot.done = true
				local z
				-- partie rechargée : le même, resté à sa place, est repris
				for _, other in ipairs(owner.zombies or {}) do
					local x, y = try(other.actor, 'getCenter')
					if x and other.converted and other.category == 'normal' and not other.group and other.senses
						and (x - spot.x) ^ 2 + (y - spot.y) ^ 2 <= c.adopt ^ 2 then
						z = other
						break
					end
				end
				z = z or owner:spawnZombieAt('normal', spot.x, spot.y,
					{ dormant = true, group = GROUP, angle = math.deg(spot.facing) })
				local st = z and slumber.put(owner, z, spot)
				if st then
					state.list[#state.list + 1] = st
					dlog('posé en ' .. floor(spot.x) .. ',' .. floor(spot.y))
				end
				return -- un à la fois
			end
		end
	end
end

local function step(owner, dt)
	local wanted = slumber.wanted()
	if not state or state.world ~= owner.currentWorldObj then
		if wanted == 0 then return end
		state = { world = owner.currentWorldObj, chosen = {}, list = {}, scan = 0, clock = 0,
			wait = cfg().delay, nextWake = 0 }
	end
	state.clock = state.clock + dt
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py
	if player and owner.getPlayerPos then px, py = owner:getPlayerPos() end
	local speed = px and state.px and sqrt((px - state.px) ^ 2 + (py - state.py) ^ 2) / dt or 0
	if speed > 2000 then speed = 0 end -- déplacement par script
	state.px, state.py = px, py
	for i = #state.list, 1, -1 do
		if not advance(owner, state.list[i], dt, player, px, py, speed) then table.remove(state.list, i) end
	end
	if not px then return end
	state.wait = state.wait - dt
	if state.wait > 0 then return end
	if not state.spots then
		local this = state
		this.survey = this.survey or spread.new(function() this.spots, this.doors = survey(owner, px, py) end)
		if spread.step(this.survey) then this.survey = nil end
		return
	end
	choose(wanted)
	state.wait = cfg().every
	if #state.list < wanted then populate(owner, player, px, py) end
end

function slumber.update(owner, dt)
	local c = cfg()
	if not (c and c.enabled) or not dt or dt <= 0 or not active(owner) then return end
	if state and state.failed then return end
	local ok, err = pcall(step, owner, dt)
	if not ok then
		dlog('ERREUR, abandonné : ' .. tostring(err))
		-- personne ne reste figé
		for _, st in ipairs(state and state.list or {}) do
			pcall(function()
				owner:wakeZombie(st.z, nil, 'panne')
				rose(st)
			end)
		end
		state = { world = owner.currentWorldObj, failed = true, list = {} }
	end
end

--- Dormeurs encore endormis.
function slumber.count() return state and #state.list or 0 end

function slumber.reset()
	for _, st in ipairs(state and state.list or {}) do
		if st.z.actor then pcall(release, st.z.actor) end
	end
	for npc, entry in pairs(drawn) do
		local avatar = npc.avatar
		if type(avatar) == 'table' and rawget(avatar, 'advanceAnimations') == entry.wrapper then
			rawset(avatar, 'advanceAnimations', entry.own)
			drawn[npc] = nil
		end
	end
	state = nil
end

--- Essais.
function slumber.getState() return state end

return slumber
