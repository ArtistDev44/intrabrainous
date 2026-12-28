-- DEAD SIGNAL — les jours et les nuits du « Ravitaillement éloigné ».
--
--   - le jour (préparation et pause du directeur de vagues) : on explore ; un objectif sans
--     PNJ attend dans les zones extérieures (générateur, radio, balise) ;
--   - la nuit (une vague) : on défend la base ; les directions d'attaque, annoncées dès le
--     matin, sont celles d'où les infectés arrivent vraiment.
--
-- Le directeur n'est pas modifié : on règle sa minuterie entre deux vagues, et on écrit la
-- direction dans ses événements avant que le contrôleur les lise (onEvent).
-- L'objectif se fait en restant à côté : aucune touche.
--
-- API du jeu (_reference/api_dump/) : camera:getViewBox / set / unset / isSet,
-- priorityRenderer:add / remove (comme scripts/darkness.lua et scripts/turrets.lua) ; les lignes
-- à l'écran passent par scripts/hud_overlay.lua ; le reste par les modules du mod.
local world_layer = require('scripts/world_layer')
local config = require('scripts/config')
local darkness = require('scripts/darkness')
local global_mode = require('scripts/global_mode')
local hud = require('scripts/hud')
local log = require('scripts/log')
local minimap = require('scripts/minimap')
local base_save = require('scripts/base_save')
local turrets = require('scripts/turrets')
local base = require('scripts/base')
local audio_director = require('scripts/audio_director')
local wave_director = require('scripts/wave_director')

local hud_overlay = require('scripts/hud_overlay')
local places = require('scripts/places')

local far_days = {}

far_days.TINT_OFFSET = -0.15  -- avant la composition du jeu : la teinte ne perce pas la vision nocturne
far_days.MARK_OFFSET = 30.65  -- sur le noir et la visière : le repère de l'objectif, entier
far_days.PIXELS_PER_METER = 32
far_days.KINDS = { 'generator', 'radio', 'beacon' }
far_days.DIRECTIONS = {
	{ id = 'n', angle = -math.pi / 2, key = 'ds_dir_north', default = 'north' },
	{ id = 'e', angle = 0, key = 'ds_dir_east', default = 'east' },
	{ id = 's', angle = math.pi / 2, key = 'ds_dir_south', default = 'south' },
	{ id = 'w', angle = math.pi, key = 'ds_dir_west', default = 'west' },
}
local COMPASS = { 'e', 'se', 's', 'sw', 'w', 'nw', 'n', 'ne' }
local COMPASS_TEXT = {
	e = 'east', se = 'south-east', s = 'south', sw = 'south-west',
	w = 'west', nw = 'north-west', n = 'north', ne = 'north-east',
}
local COMPASS_KEY = {
	e = 'ds_dir_east', se = 'ds_dir_se', s = 'ds_dir_south', sw = 'ds_dir_sw',
	w = 'ds_dir_west', nw = 'ds_dir_nw', n = 'ds_dir_north', ne = 'ds_dir_ne',
}
local NAMES = {
	generator = { 'ds_obj_generator', 'Restart the generator' },
	radio = { 'ds_obj_radio', 'Power up the radio' },
	beacon = { 'ds_obj_beacon', 'Light the beacon' },
}
local DONE = {
	generator = { 'ds_obj_generator_done', 'Generator running: barriers and turrets repaired, scrap recovered' },
	radio = { 'ds_obj_radio_done', 'Radio on: supplies dropped, a turret kit recovered' },
	beacon = { 'ds_obj_beacon_done', 'Beacon lit: base stocks refilled' },
}

local state
local complete -- réussite d'un objectif (défini plus bas)

local function cfg() return config.farDays end
local function dlog(msg) log.write('[jours] ' .. tostring(msg)) end

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and value then return value end
	end
	return default
end

local function say(text, duration, danger)
	hud.message(text, duration or 4, nil, danger and { danger = true } or nil)
end

local function play(name) pcall(audio_director.play, name) end

local function distance(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

local function position(object)
	if not object or not object.getCenter then return nil end
	local ok, x, y = pcall(object.getCenter, object)
	if ok and tonumber(x) and tonumber(y) then return x, y end
	return nil
end

-- ---------------------------------------------------------------------------
-- Logique pure
-- ---------------------------------------------------------------------------

local function angleGap(a, b) return math.abs(math.atan2(math.sin(a - b), math.cos(a - b))) end

--- Directions depuis lesquelles un repère d'arrivée existe vraiment, à bonne distance de la base.
function far_days.feasible(spawnPoints, x, y, minDistance, maxDistance)
	local list = {}
	for _, direction in ipairs(far_days.DIRECTIONS) do
		for _, p in ipairs(spawnPoints or {}) do
			local d = distance(x, y, p.x, p.y)
			if d >= minDistance and d <= maxDistance
				and angleGap(math.atan2(p.y - y, p.x - x), direction.angle) <= math.pi / 4 then
				list[#list + 1] = direction
				break
			end
		end
	end
	return list
end

--- `count` directions différentes ; la première change par rapport à la nuit précédente.
function far_days.pickDirections(rng, feasible, count, previous)
	local pool, picked = {}, {}
	for _, direction in ipairs(feasible) do pool[#pool + 1] = direction end
	while #picked < count and #pool > 0 do
		local i = math.min(#pool, 1 + math.floor(rng() * #pool))
		if #picked == 0 and previous and pool[i].id == previous.id and #pool > 1 then
			i = i % #pool + 1
		end
		picked[#picked + 1] = table.remove(pool, i)
	end
	return picked
end

--- Zone extérieure : la part du chemin jusqu'au bord de ce qu'on peut atteindre, depuis la base.
-- @return liste de { x, y, sector = 'n'|'e'|'s'|'w' }
function far_days.outer(points, bx, by, share)
	local minX, maxX, minY, maxY = bx, bx, by, by
	for _, p in ipairs(points) do
		minX, maxX = math.min(minX, p.x), math.max(maxX, p.x)
		minY, maxY = math.min(minY, p.y), math.max(maxY, p.y)
	end
	local list = {}
	for _, p in ipairs(points) do
		local reachX = p.x >= bx and maxX - bx or bx - minX
		local reachY = p.y >= by and maxY - by or by - minY
		local nx = reachX > 0 and (p.x - bx) / reachX or 0
		local ny = reachY > 0 and (p.y - by) / reachY or 0
		if math.max(math.abs(nx), math.abs(ny)) >= share then
			local sector
			if math.abs(nx) >= math.abs(ny) then sector = nx > 0 and 'e' or 'w'
			else sector = ny > 0 and 's' or 'n' end
			list[#list + 1] = { x = p.x, y = p.y, sector = sector }
		end
	end
	return list
end

--- Une tuile dégagée dehors, de préférence dans le secteur demandé, loin des caches.
function far_days.place(rng, points, bx, by, sector, walkable, avoid)
	local c = cfg()
	local outer = far_days.outer(points, bx, by, c.outer)
	local function open(p)
		for dx = -32, 32, 32 do
			for dy = -32, 32, 32 do
				if not walkable(p.x + dx, p.y + dy) then return false end
			end
		end
		for _, other in ipairs(avoid or {}) do
			if distance(p.x, p.y, other.x, other.y) < c.radius + 48 then return false end
		end
		return true
	end
	for _, only in ipairs({ sector or false, false }) do
		local pool = {}
		for _, p in ipairs(outer) do
			if not only or p.sector == only then pool[#pool + 1] = p end
		end
		for _ = 1, math.min(60, #pool) do
			local p = pool[math.min(#pool, 1 + math.floor(rng() * #pool))]
			if open(p) then return { x = p.x, y = p.y, sector = p.sector } end
		end
	end
	return nil
end

--- Le lieu logique d'un objectif sur une carte à quartiers : le point dégagé atteignable le plus
-- proche d'un des repères du genre. @return { x, y, place } ou nil
function far_days.placeAt(rng, map, kind, points, walkable, avoid)
	local anchors = map.objectives[kind] or {}
	if #anchors == 0 then return nil end
	local first = math.min(#anchors, 1 + math.floor(rng() * #anchors))
	for k = 0, #anchors - 1 do
		local anchor = anchors[(first - 1 + k) % #anchors + 1]
		local ax, ay = anchor[2] * 16, anchor[3] * 16
		local best, gap = nil, 192 * 192
		for _, p in ipairs(points) do
			local d = (p.x - ax) ^ 2 + (p.y - ay) ^ 2
			if d < gap then
				local open = true
				for dx = -16, 16, 16 do
					for dy = -16, 16, 16 do open = open and walkable(p.x + dx, p.y + dy) end
				end
				for _, other in ipairs(avoid or {}) do
					if distance(p.x, p.y, other.x, other.y) < cfg().radius + 16 then open = false end
				end
				if open then best, gap = p, d end
			end
		end
		if best then return { x = best.x, y = best.y, place = anchor[1] } end
	end
	return nil
end

--- Part de nuit (0 = plein jour, 1 = pleine nuit).
function far_days.nightLevel(night, timer, sinceDay, firstDay)
	if night then return 1 end
	local c = cfg()
	local dusk = c.dusk > 0 and 1 - (timer or 0) / c.dusk or 0
	local dawn = (not firstDay and c.dawn > 0) and 1 - sinceDay / c.dawn or 0
	return math.max(0, math.min(1, math.max(dusk, dawn)))
end

function far_days.clock(seconds)
	seconds = math.max(0, math.ceil(seconds or 0))
	return string.format('%d:%02d', math.floor(seconds / 60), seconds % 60)
end

local function compass(fromX, fromY, toX, toY)
	local degrees = math.deg(math.atan2(toY - fromY, toX - fromX)) % 360
	local id = COMPASS[math.floor((degrees + 22.5) / 45) % 8 + 1]
	return tr(COMPASS_KEY[id], COMPASS_TEXT[id])
end

local function directionText(list, map)
	local names = {}
	for _, direction in ipairs(list) do
		local name = hud_overlay.upper(tr(direction.key, direction.default))
		local street = map and map.streets[direction.id]
		if street then name = string.format('%s (%s)', tr(street[1], street[2]), name) end
		names[#names + 1] = name
	end
	return table.concat(names, ' + ')
end

-- ---------------------------------------------------------------------------
-- Partie
-- ---------------------------------------------------------------------------

local function rng(owner) return owner.rng or math.random end

local function home(owner)
	local t = turrets.getState()
	if t and t.base then return t.base.x, t.base.y end
	if state.homeX then return state.homeX, state.homeY end
	state.homeX, state.homeY = owner:getPlayerPos()
	return state.homeX, state.homeY
end

local function reachable(owner)
	local points = owner.scavenge and owner.scavenge.reachable
	if points and #points > 0 then return points end
	return nil
end

local function mark()
	local marks = { attacks = {} }
	for _, direction in ipairs(state.directions) do marks.attacks[#marks.attacks + 1] = direction.angle end
	local o = state.objective
	if o and not o.done then marks.objective = { x = o.x, y = o.y } end
	minimap.marks = marks
end

--- Au matin : les directions de la nuit qui vient.
local function planDirections(owner)
	local bx, by = home(owner)
	if not bx or #(owner.spawnPoints or {}) == 0 then return false end
	local spawn = config.spawn
	local feasible = far_days.feasible(owner.spawnPoints, bx, by,
		spawn.minDistanceFromPlayer or 0, spawn.maxDistanceFromPlayer or math.huge)
	local night = owner.director.wave + 1
	local count = night >= cfg().twoFrom and 2 or 1
	state.directions = far_days.pickDirections(rng(owner), feasible, count, state.directions[1])
	if #state.directions > 0 then
		say(string.format(tr('ds_day_attack', 'Tonight they will come from the %s'),
			directionText(state.directions, state.map)), 5, true)
		dlog('nuit ' .. night .. ' : ' .. directionText(state.directions, state.map))
	end
	state.planned = true
	return true
end

--- Un nouvel objectif, si le précédent est fait.
local function planObjective(owner)
	if state.objective and not state.objective.done then
		state.wantObjective = false -- il attend : un nouveau ne vient qu'un matin après sa réussite
		return
	end
	local points, bx, by = reachable(owner), home(owner)
	if not points or not bx then return end
	local kind = far_days.KINDS[state.made % #far_days.KINDS + 1]
	local sector = far_days.DIRECTIONS[(state.sector + state.made) % #far_days.DIRECTIONS + 1].id
	local spot = state.map and far_days.placeAt(rng(owner), state.map, kind, points,
		global_mode.isWalkable, owner.scavenge.spots)
		or far_days.place(rng(owner), points, bx, by, sector, global_mode.isWalkable,
			owner.scavenge.spots)
	state.wantObjective = false
	if not spot then
		dlog('aucune place dehors pour un objectif')
		return
	end
	state.made = state.made + 1
	state.objective = { kind = kind, x = spot.x, y = spot.y, progress = 0, place = spot.place }
	local where = places.byID(state.map, spot.place)
	if where then
		say(string.format(tr('ds_day_objective_at', 'Today: %s — %s'), tr(NAMES[kind][1], NAMES[kind][2]),
			places.name(where)), 6)
	end
	dlog('objectif ' .. kind .. ' @ ' .. math.floor(spot.x) .. ',' .. math.floor(spot.y))
end

--- Mutator Debug : retour au matin d'avant la nuit `wave`.
function far_days.debugMorning(owner, wave)
	if not state or state.owner ~= owner then return end
	state.night, state.dusk, state.planned = false, false, false
	state.firstDay = wave == 1
	state.sinceDay = cfg().dawn -- déjà levé
	state.wantObjective = not state.objective or state.objective.done == true
end

--- Mutator Debug : l'objectif suivant, tout de suite (générateur, radio, balise). @return lui, ou nil
function far_days.debugObjective(owner)
	if not state or state.owner ~= owner or not owner.scavenge then return nil end
	state.objective = nil
	planObjective(owner)
	mark()
	return state.objective
end

--- Mutator Debug : l'objectif en attente est réussi, récompense comprise.
function far_days.debugComplete(owner)
	local o = state and state.owner == owner and state.objective
	if not o or o.done then return false end
	complete(owner, o)
	return true
end

--- Le travail fait du bruit : quelques infectés viennent, hors du compte de la vague.
local function guard(owner, o, px, py)
	o.guarded = true
	local c, near = cfg(), {}
	if #(owner.zombies or {}) + c.guards > config.waves.maxAliveCap then return end
	for _, p in ipairs(reachable(owner) or {}) do
		local d = distance(p.x, p.y, o.x, o.y)
		if d >= c.guardMin and d <= c.guardMax and distance(p.x, p.y, px, py) >= c.guardMin then
			near[#near + 1] = p
		end
	end
	for i = 1, c.guards do
		if #near == 0 then break end
		local p = near[math.min(#near, 1 + math.floor(rng(owner)() * #near))]
		local entry = owner:spawnZombieAt(c.guardKinds[1 + (i - 1) % #c.guardKinds], p.x, p.y)
		if entry then entry.ambient = true end
	end
end

local function reward(owner, kind)
	local c, t = cfg(), turrets.getState()
	if t then t.scrap = t.scrap + (c.scrap[kind] or 0) end
	if kind == 'generator' then
		if t and t.base then
			base.apply(t.base, 'repair')
			local e = t.base.emitter
			if e and e.hp > 0 then e.hp = e.max end
		end
		for _, turret in ipairs(t and t.list or {}) do
			turret.hp = turrets.stats(turret.kind, turret.level).hp
		end
	elseif kind == 'radio' then
		if t then
			local turretKind = turrets.KINDS[math.min(#turrets.KINDS, 1 + math.floor(rng(owner)() * #turrets.KINDS))]
			t.stock[turretKind] = t.stock[turretKind] + 1
		end
		owner:spawnSupplyDrop()
	elseif kind == 'beacon' then
		if t and t.base then
			for item in pairs(config.turrets.base.capacity) do
				t.base.stock[item] = base.capacity(t.base, item)
			end
		else
			owner:spawnSupplyDrop()
		end
	end
end

function complete(owner, o)
	o.done, o.working, o.progress = true, false, 1
	local ok, err = pcall(reward, owner, o.kind)
	if not ok then log.noteError('récompense ' .. o.kind .. ' : ' .. tostring(err)) end
	say(tr(DONE[o.kind][1], DONE[o.kind][2]), 5)
	play('ds_wave_end')
	mark()
end

local function work(owner, dt)
	local o = state.objective
	if not o or o.done or dt <= 0 or owner.playerDead or owner.sheltered or darkness.inCutscene() then
		if o then o.working = false end
		return
	end
	local px, py = owner:getPlayerPos()
	if not px then return end
	o.working = distance(px, py, o.x, o.y) <= cfg().radius
	if not o.working then return end
	if not o.guarded then
		play('ds_ui_confirm')
		local ok, err = pcall(guard, owner, o, px, py)
		if not ok then dlog('gardes : ' .. tostring(err)) end
	end
	o.progress = math.min(1, o.progress + dt / cfg().work[o.kind])
	if o.progress >= 1 then complete(owner, o) end
end

--- Appelé par le contrôleur pour chaque événement du directeur, AVANT qu'il le traite.
function far_days.onEvent(owner, ev)
	if not state or state.owner ~= owner then return end
	if ev.type == 'intermission_start' then
		owner.director.timer = cfg().day
		state.sinceDay, state.firstDay, state.planned, state.wantObjective = 0, false, false, true
		state.dusk, state.night = false, false
		say(tr('ds_day_start', 'Daybreak: explore, then be back at the base before night'), 4)
	elseif ev.type == 'wave_start' then
		state.night, state.spawns = true, 0
		owner.waveOrigin = nil
		local first = state.directions[1]
		if first then
			ev.directional, ev.angle = true, first.angle
			local bx, by = home(owner)
			if state.map and bx then owner.waveOrigin = { x = bx, y = by } end
			say(string.format(tr('ds_day_night_falls', 'Night %d: defend the base — attack from the %s'),
				ev.wave, directionText(state.directions, state.map)), 4, true)
		end
	elseif ev.type == 'spawn' and #state.directions > 0 then
		-- Plusieurs côtés : on change tous les `group` infectés.
		local i = math.floor(state.spawns / cfg().group) % #state.directions + 1
		state.spawns = state.spawns + 1
		owner.waveDirectional, owner.waveAngle = true, state.directions[i].angle
	end
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

local function cutscenePlaying()
	local ok, playing = pcall(function() return cutscene.state:getCutscene() end)
	return ok and playing
end

local function drawTint(g)
	local c, level = cfg(), state.level
	local x, y, w, h = camera:getViewBox()
	if not x then return end
	x, y, w, h = x - w * 0.1, y - h * 0.1, w * 1.2, h * 1.2
	if level < 1 and c.dayLight[4] > 0 then
		g.setBlendMode('add', 'alphamultiply')
		g.setColor(c.dayLight[1], c.dayLight[2], c.dayLight[3], c.dayLight[4] * (1 - level))
		g.rectangle('fill', x, y, w, h)
		g.setBlendMode('alpha', 'alphamultiply')
	end
	-- Avec la vision nocturne, le noir du mod fait déjà la nuit.
	if level > 0 and not state.owner.darknessApplied then
		g.setColor(c.nightShade[1], c.nightShade[2], c.nightShade[3], c.nightShade[4] * level)
		g.rectangle('fill', x, y, w, h)
	end
end

local ICONS = {
	generator = function(g, x, y)
		g.rectangle('fill', x - 9, y - 6, 18, 12)
		g.setColor(20, 20, 22, 255)
		g.polygon('fill', x + 1, y - 5, x - 4, y + 1, x, y + 1)
		g.polygon('fill', x - 1, y + 5, x + 4, y - 1, x, y - 1)
	end,
	radio = function(g, x, y)
		g.rectangle('fill', x - 8, y - 1, 16, 9)
		g.line(x - 4, y - 1, x + 5, y - 11)
		g.circle('line', x + 5, y - 11, 4)
	end,
	beacon = function(g, x, y)
		g.rectangle('fill', x - 3, y - 2, 6, 10)
		g.polygon('fill', x - 7, y - 2, x, y - 13, x + 7, y - 2)
	end,
}

local function drawMark(g)
	local o = state.objective
	if not o or o.done then return end
	local radius, c = cfg().radius, hud_overlay.COLORS.accent
	local pulse = 0.5 + 0.5 * math.sin(state.time * 4)
	g.setColor(c[1], c[2], c[3], 40 + 40 * pulse)
	g.circle('line', o.x, o.y, radius)
	g.setColor(c[1], c[2], c[3], 220)
	ICONS[o.kind](g, o.x, o.y)
	if o.progress > 0 then
		g.setColor(8, 8, 10, 200)
		g.rectangle('fill', o.x - 21, o.y + 14, 42, 5)
		g.setColor(c[1], c[2], c[3], 255)
		g.rectangle('fill', o.x - 20, o.y + 15, 40 * o.progress, 3)
	end
end

--- Une couche du monde. Une erreur coupe le dessin, pas le mode.
function far_days.drawWorld(marks)
	if not state or state.drawFailed or cutscenePlaying() then return end
	local g = love.graphics
	local shader = g.getShader and g.getShader()
	local cameraSet = false
	local ok, err = pcall(function()
		if camera.isSet == false and camera.set then
			camera:set()
			cameraSet = true
		end
		g.setShader()
		g.setBlendMode('alpha', 'alphamultiply')
		if not marks then return drawTint(g) end
		-- le repère passe sur le noir, donc sur tout : le joueur dedans, il reste au sol
		local o = state.objective
		local close = o and world_layer.near(o.x, o.y, cfg().radius + 16)
		if marks == 'floor' then
			if close then drawMark(g) end
		elseif not close then
			world_layer.overlay(g, function() drawMark(g) end)
		end
	end)
	pcall(g.setBlendMode, 'alpha', 'alphamultiply')
	pcall(g.setColor, 255, 255, 255, 255)
	if shader then pcall(g.setShader, shader) end
	if cameraSet then pcall(camera.unset, camera) end
	if not ok then
		state.drawFailed = true
		log.noteError('jour et nuit, dessin : ' .. tostring(err))
	end
end

--- Les lignes du HUD (scripts/hud_overlay.lua) : jour ou nuit, ce qui attaque, d'où, et
-- l'objectif. Elles remplacent le compteur de vague du coin gauche.
function far_days.panelLines()
	local lines = {}
	if not state then return lines end
	local d = state.owner.director
	if not d or d.state == wave_director.STATE.GAME_OVER then return lines end
	local function add(text, color, role) lines[#lines + 1] = { text = text, color = color, role = role } end
	if state.night then
		add(string.format(tr('ds_day_title_night', 'NIGHT %d'), d.wave), 'text', 'sub')
		if state.owner.livingCounts then
			local alive, _, tanks = state.owner:livingCounts()
			add(string.format('%d %s', alive or 0, tr('ds_hud_infected', 'Infected')), 'text')
			if (tanks or 0) > 0 then
				add(string.format('%d %s', tanks, tanks > 1 and tr('ds_hud_tanks', 'Tanks') or tr('ds_cat_tank', 'Tank')),
					'danger')
			end
		end
	else
		add(string.format(tr('ds_day_title_day', 'DAY %d'), d.wave + 1), 'text', 'sub')
		add(string.format(tr('ds_day_in', 'Night in %s'), far_days.clock(d.timer)), 'text')
	end
	if #state.directions > 0 then
		add(string.format(tr('ds_day_from', 'Attack: %s'), directionText(state.directions, state.map)), 'accent')
	end
	local o = state.objective
	if o and not o.done then
		local name = tr(NAMES[o.kind][1], NAMES[o.kind][2])
		local where = places.byID(state.map, o.place)
		if where then name = name .. ' (' .. places.name(where) .. ')' end
		local px, py = state.owner:getPlayerPos()
		if o.working then
			add(string.format('%s : %d %%', name, math.floor(o.progress * 100)), 'accent')
		elseif px then
			add(string.format(tr('ds_day_objective', '%s: %d m %s'), name,
				math.floor(distance(px, py, o.x, o.y) / far_days.PIXELS_PER_METER + 0.5),
				compass(px, py, o.x, o.y)), 'dim')
		end
	end
	return lines
end

local function attachDrawing()
	if state.attached or state.time < (state.attachRetry or 0) then return end
	state.attachRetry = state.time + 1
	local ok, err = pcall(function()
		local priority = tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
		state.objects = state.objects or {
			{ draw = function() far_days.drawWorld(false) end },
			{ draw = function() far_days.drawWorld(true) end },
			{ draw = function() far_days.drawWorld('floor') end },
		}
		priorityRenderer:add(state.objects[1], priority + far_days.TINT_OFFSET)
		priorityRenderer:add(state.objects[2], priority + far_days.MARK_OFFSET)
		priorityRenderer:add(state.objects[3], world_layer.GROUND)
		state.attached = true
	end)
	if not ok then dlog('affichage : ' .. tostring(err)) end
end

-- ---------------------------------------------------------------------------
-- Cycle de vie
-- ---------------------------------------------------------------------------

local function start(owner)
	state = { owner = owner, world = owner.currentWorldObj, director = owner.director,
		directions = {}, made = 0, spawns = 0, time = 0, sinceDay = 0, firstDay = true,
		map = places.of(owner.currentMapID), sector = math.floor(rng(owner)() * 4), level = 0, night = false, wantObjective = true }
	local d = owner.director
	if d.state == wave_director.STATE.PREPARATION and d.wave == 0 then d.timer = cfg().firstDay end
	hud_overlay.setPanel('days', far_days.panelLines)
end

function far_days.stop()
	local old = state
	state = nil
	minimap.marks = nil
	hud_overlay.setPanel('days', nil)
	if not old then return end
	pcall(darkness.setClarity, 0)
	for _, object in ipairs(old.objects or {}) do pcall(function() priorityRenderer:remove(object) end) end
end

function far_days.wanted(owner)
	return cfg().enabled == true and owner.scavenge ~= nil and owner.director ~= nil
		and owner.modeActive == true
end

local function step(owner, dt)
	local d = owner.director
	state.time = state.time + dt
	attachDrawing()
	if d.state == wave_director.STATE.GAME_OVER then
		minimap.marks = nil
		return
	end
	state.night = d.state == wave_director.STATE.SPAWNING or d.state == wave_director.STATE.COMBAT
	if not state.night then
		state.sinceDay = state.sinceDay + dt
		-- Les repères d'arrivée et les tuiles atteignables arrivent après le chargement.
		if not state.planned then planDirections(owner) end
		if state.wantObjective then planObjective(owner) end
		if not state.dusk and (d.timer or 0) <= cfg().dusk and #state.directions > 0 then
			state.dusk = true
			say(string.format(tr('ds_day_dusk', 'Night is falling: get back to the base (%s)'),
				directionText(state.directions, state.map)), 4, true)
		end
	end
	state.level = far_days.nightLevel(state.night, d.timer, state.sinceDay, state.firstDay)
	if owner.features.night then darkness.setClarity(1 - state.level) end
	work(owner, dt)
	mark()
end

--- À chaque image. Une panne coupe le cycle jusqu'à la partie suivante : les vagues continuent.
function far_days.update(owner, dt)
	local ok, err = pcall(function()
		if not far_days.wanted(owner) then return far_days.stop() end
		if owner.farDaysFailed ~= nil and owner.farDaysFailed == owner.director then return end
		if not state or state.owner ~= owner or state.director ~= owner.director then
			far_days.stop()
			start(owner)
			base_save.applyDays(owner, state, far_days.DIRECTIONS)
		end
		step(owner, dt)
	end)
	if not ok then
		log.noteError('jour et nuit : ' .. tostring(err))
		owner.farDaysFailed = owner.director
		pcall(far_days.stop)
	end
end

function far_days.getState() return state end

return far_days
