-- DEAD SIGNAL — ce que la visière, le souffle et les lunettes disent sans jauge, icône ni texte
-- (mode zombie).
--
--   morsure   : le souffle de l'infecté embue le verre du côté d'où il vient ; griffures, traces de
--               doigts et de mâchoire ; le verre plie ; cœur, halètement, grincement.
--   infection : des veines et une buée fongique gagnent le bas et le haut du verre, et y restent.
--   lunettes  : le champ du tube se resserre cran par cran, l'image vire à l'ambre, le grain monte,
--               elle traîne puis se coupe de plus en plus longtemps ; sifflement plus grave, déclics.
--               Éteintes, on les entend se recharger ; leur diode se reflète au bord du verre :
--               rouge clignotant (vide), orange (en charge), vert (pleine).
--
-- Appelé par scripts/gasmask.lua (update, stop), scripts/gasmask_view.lua (draw, drawDiode, press,
-- tube), scripts/controller.lua (struck, battery). Aucun dessin du jeu n'est copié.
--
-- API du jeu : camera:addRecoil(x, y) ; player:getVisibility() (0..1) n'atténue que la diode.
-- Couleurs : setColor en 0-255 ; les images sont faites d'octets (scripts/pixels.lua).
local config = require('scripts/config')
local log = require('scripts/log')
local pixels = require('scripts/pixels')

local signs = {}

local W, H = 480, 270
local sin, cos, atan2, sqrt, floor, abs, min, max, pi =
	math.sin, math.cos, math.atan2, math.sqrt, math.floor, math.abs, math.min, math.max, math.pi

local function clamp(v, lo, hi) return max(lo, min(hi, v)) end
local function smooth(a, b, v)
	local t = clamp((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end
local function radius(u, v) return (abs(u) ^ 4 + abs(v) ^ 4) ^ 0.25 end
local function approach(v, target, rate) return v + clamp(target - v, -rate, rate) end

local function cfg() return (config.gasmask or {}).signs or {} end

local function try(object, name, ...)
	local method = object and object[name]
	if not method then return nil end
	local ok, a, b = pcall(method, object, ...)
	if ok then return a, b end
end

local function random(seed)
	local state = seed % 2147483646 + 1
	return function()
		state = state * 48271 % 2147483647
		return state / 2147483647
	end
end

--- « doux » (Options) : sans secousse, verre qui plie, coupures ni clignotement.
function signs.soft()
	local ok, v = pcall(function() return require('scripts/settings').get('visiere') end)
	return ok and v == 'doux'
end

local function cue(name, volume, pitch, slot)
	pcall(function() require('scripts/gasmask_audio').cue(name, volume, pitch, slot) end)
end
local function hush(slot)
	pcall(function() require('scripts/gasmask_audio').hush(slot) end)
end

-- --- La visière : la menace et l'infection --------------------------------------

local state

local function fresh()
	return { time = 0, marks = {}, fogs = {}, fright = 0, beat = 0, scanWait = 0, threats = {}, ticks = 0,
		phase = nil, infection = 0, hit = 0, hitAngle = 0, hits = {} }
end

local function addMark(kind, angle, life)
	local marks = state.marks
	marks[#marks + 1] = { kind = kind, angle = angle, born = state.time, life = life,
		flip = (#marks + floor(state.time * 7)) % 2 == 0 and 1 or -1 }
	while #marks > 4 do table.remove(marks, 1) end
end

--- Un coup d'un infecté vient de porter (controller, player:onHitMelee).
function signs.struck(attacker)
	if not state then return end
	local x, y = try(attacker, 'getCenter')
	if x then state.hits[#state.hits + 1] = { x = x, y = y } end
end

local function angleTo(px, py, x, y) return atan2(y - py, x - px) end
local function turnTo(a, b) return (b - a + pi) % (2 * pi) - pi end

local function fallen(npc)
	return npc.dead or npc.IN_DEATH_QUEUE or npc._isValid == false or npc.__dsDown
		or try(npc, 'isDead') == true or try(npc, 'isUnconscious') == true
end

--- Les deux infectés les plus pressants à portée de souffle : {angle, near 0..1}.
function signs.scan(owner, px, py)
	local reach, list = cfg().breathRange or 95, {}
	local ok, anim = pcall(require, 'scripts/zombie_anim')
	for _, z in ipairs(owner and owner.zombies or {}) do
		local npc = z.actor
		if npc and not z.dormant then
			local x, y = try(npc, 'getCenter')
			local d = x and sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if d and d < reach and not fallen(npc) then
				local st = ok and anim.stateOf and anim.stateOf(npc)
				local near = 1 - clamp((d - 26) / (reach - 26), 0, 1)
				if st and (st.windup or st.leap) then near = max(near, 0.75) end
				if near > 0.02 then list[#list + 1] = { angle = angleTo(px, py, x, y), near = near } end
			end
		end
	end
	table.sort(list, function(a, b) return a.near > b.near end)
	for i = #list, 2, -1 do -- un second souffle seulement d'un autre côté
		if i > 2 or abs(turnTo(list[1].angle, list[i].angle)) < 1.2 then table.remove(list, i) end
	end
	return list
end

local function moduleState(name)
	local ok, value = pcall(function() return require(name).getState() end)
	return ok and value or nil
end

--- La morsure dans le dos et l'assaut de face en cours : angle, urgence, prise.
local function assault(px, py)
	local b = moduleState('scripts/bite')
	if b and b.npc then
		local x, y = try(b.npc, 'getCenter')
		if x then
			local urge = b.phase == 'grab' and 1 or b.phase == 'leap' and 0.95 or clamp(0.55 + b.t, 0, 0.85)
			return angleTo(px, py, x, y), urge, b
		end
	end
	local s = moduleState('scripts/shove')
	if s and s.npc then
		local x, y = try(s.npc, 'getCenter')
		if x then return angleTo(px, py, x, y), 0.6 + 0.4 * clamp(s.t / max(0.1, s.total), 0, 1) end
	end
end

local function shake(angle, force)
	if camera and camera.addRecoil then pcall(camera.addRecoil, camera, -cos(angle) * force, -sin(angle) * force) end
end

local function threatStep(dt, owner, px, py, calm)
	state.scanWait = state.scanWait - dt
	if state.scanWait <= 0 then
		state.scanWait = 0.08
		state.threats = signs.scan(owner, px, py)
	end
	local angle, urge, b = assault(px, py)
	local wanted = {}
	if angle then wanted[1] = { angle = angle, near = urge } end
	for _, t in ipairs(state.threats) do
		if #wanted < 2 and (not angle or abs(turnTo(angle, t.angle)) > 1.2) then wanted[#wanted + 1] = t end
	end
	for i = 1, 2 do
		local fog, t = state.fogs[i], wanted[i]
		if not fog then fog = { angle = 0, amount = 0 } state.fogs[i] = fog end
		if t then
			if fog.amount < 0.05 then fog.angle = t.angle
			else fog.angle = fog.angle + clamp(turnTo(fog.angle, t.angle), -5 * dt, 5 * dt) end
			fog.amount = approach(fog.amount, t.near, dt * (t.near > fog.amount and 2.6 or 1))
		else
			fog.amount = approach(fog.amount, 0, dt * 0.55) -- la buée s'évapore
		end
	end

	-- la prise : les mains se posent, puis chaque coup de dents
	local phase = b and b.phase or nil
	if phase == 'grab' and state.phase ~= 'grab' then
		addMark('hand', angle - 0.6, 7)
		cue('ds_mask_creak', 0.85)
		state.ticks = 0
		if not calm then shake(angle, 6) end
	end
	state.phase = phase
	if phase == 'grab' then
		state.angle = angle
		if (b.ticks or 0) > state.ticks then
			state.ticks = b.ticks
			addMark('bite', angle + (state.ticks % 2 == 0 and 0.22 or -0.22), 9)
			state.hit, state.hitAngle = 1, angle
			cue('ds_mask_scrape', 0.8)
			cue('ds_mask_creak', 0.6, 1.15, 'creak')
			if not calm then shake(angle, 5) end
		end
	end

	for _, hit in ipairs(state.hits) do
		local a = angleTo(px, py, hit.x, hit.y)
		addMark('claw', a, 6)
		state.hit, state.hitAngle = 1, a
		state.fright = max(state.fright, 0.6)
		cue('ds_mask_scrape', 0.6, 0.9)
		if not calm then shake(a, 4) end
	end
	state.hits = {}

	for i = #state.marks, 1, -1 do
		if state.time - state.marks[i].born >= state.marks[i].life then table.remove(state.marks, i) end
	end
	state.hit = max(0, state.hit - dt * 3)

	-- la peur : halètement (gasmask_audio) et cœur ; retombe en quelques secondes
	local fear = angle and (phase == 'grab' and 0.75 or 0.6) or 0
	state.fright = max(fear, state.fright - dt * 0.09)
	state.beat = state.beat - dt
	if state.fright > 0.2 and state.beat <= 0 then
		cue('ds_mask_heart', clamp(state.fright, 0, 0.8) * (signs.soft() and 0.55 or 1), 1, 'heart')
		state.beat = 1.15 - 0.75 * clamp(state.fright, 0, 0.8)
	end
end

--- Ce que le verre montre (0..1) : la contamination à peine, la maladie nettement.
function signs.infectionShown(model)
	if not model then return 0 end
	if (model.level or 0) > 0 then return 0.3 + 0.7 * clamp(model.level / 100, 0, 1) end
	return 0.28 * clamp((model.exposure or 0) / 100, 0, 1)
end

--- hud_overlay : le liseré vert laisse la place aux veines du verre.
function signs.showsInfection() return state ~= nil and cfg().enabled ~= false end

--- @param ctx { owner, px, py, frozen, reduced, mask }
-- @return le modèle à dessiner, ou nil
function signs.update(dt, ctx)
	if cfg().enabled == false then return nil end
	state = state or fresh()
	state.time = state.time + dt
	state.reduced = ctx.reduced == true
	local calm = state.reduced or signs.soft() or cfg().shake == false
	if ctx.frozen then
		state.hits, state.marks, state.fogs, state.fright, state.hit, state.phase = {}, {}, {}, 0, 0, nil
	else
		threatStep(dt, ctx.owner, ctx.px, ctx.py, calm)
		local sickness = ctx.owner and ctx.owner.infection
		state.infection = approach(state.infection, signs.infectionShown(sickness and sickness.model), dt * 0.15)
	end
	if ctx.mask then ctx.mask.fright = state.fright end
	return state
end

-- --- Les lunettes ---------------------------------------------------------------

-- Six crans, du tube neuf au tube à bout : le champ (rayon, en demi-écrans), le virage à l'ambre,
-- la traîne, le grain, l'assombrissement, et les coupures (toutes les… s, pendant… s).
signs.STAGES = {
	{ from = 0.8, field = 1.40, tint = 0, ghost = 0, grain = 0.05, dim = 0 },
	{ from = 0.6, field = 1.23, tint = 0.14, ghost = 0, grain = 0.10, dim = 0.02 },
	{ from = 0.4, field = 1.08, tint = 0.34, ghost = 0.10, grain = 0.17, dim = 0.05 },
	{ from = 0.2, field = 0.95, tint = 0.58, ghost = 0.22, grain = 0.25, dim = 0.09, every = 9, cut = 0.09 },
	{ from = 0.08, field = 0.84, tint = 0.82, ghost = 0.32, grain = 0.35, dim = 0.15, every = 5, cut = 0.2 },
	{ from = 0, field = 0.75, tint = 1, ghost = 0.42, grain = 0.46, dim = 0.22, every = 2.6, cut = 0.45 },
}

local nvg

local function darkGoggles()
	return { seen = false, on = false, level = 1, stage = 0, field = 1.4, tint = 0, ghost = 0, grain = 0,
		open = 1, surge = 0, offLevel = 1, clock = 0, time = 0, whine = 0, charge = 0, refused = 0,
		later = nil, light = 1, hidden = false, reduced = false }
end
nvg = darkGoggles()

function signs.stage(level)
	for i, s in ipairs(signs.STAGES) do
		if level >= s.from then return i end
	end
	return #signs.STAGES
end

local attachDiode, detachDiode

--- Les tonalités d'un niveau : la hauteur dit la charge.
local function pitchOf(level) return 0.62 + 0.66 * clamp(level, 0, 1) end

local function goggles(dt, view, event, reduced)
	local level = clamp(view.level, 0, 1)
	local was, stage = nvg.seen and nvg.level or level, signs.stage(level)
	local calm = reduced or signs.soft()
	nvg.time = nvg.time + dt
	nvg.refused = max(0, nvg.refused - dt)
	local player = getPlayerActor and getPlayerActor() or nil
	local lit = tonumber(try(player, 'getVisibility'))
	if lit then nvg.light = approach(nvg.light, smooth(0.08, 0.7, lit), dt * 2) end

	if event == 'refused' then -- on essaie trop tôt : la diode répond, avec la note du niveau
		nvg.refused = 0.9
		cue('ds_mask_nvg_beep', 0.6, pitchOf(level), 'beep')
	elseif event == 'empty' then
		cue('ds_mask_nvg_drop', 0.9)
	end

	local dim = 0
	if view.on then
		hush('charge')
		local s = signs.STAGES[stage]
		if not nvg.on then -- allumage : l'iris s'ouvre, le tube siffle à la note de sa charge
			nvg.open, nvg.clock, nvg.whine = 0, 0, 0.5
			nvg.field, nvg.tint, nvg.ghost, nvg.grain = s.field, s.tint, s.ghost, s.grain
			cue('ds_mask_nvg_on', 0.55, pitchOf(level), 'whine')
			nvg.surge = level - nvg.offLevel > 0.25 and 1 or 0 -- rechargé : un sursaut de netteté
			if nvg.surge > 0 then cue('ds_mask_nvg_on', 0.4, pitchOf(level) * 1.5, 'surge') end
		elseif stage > nvg.stage then -- un cran de perdu : un déclic (deux sur la fin)
			cue('ds_mask_nvg_tick', 0.75, 1.2 - 0.09 * stage)
			if stage >= 5 then nvg.later = { 0.16, 1.05 - 0.09 * stage } end
			nvg.clock = 0
		end
		nvg.stage = stage
		nvg.open = min(1, nvg.open + dt / 0.5)
		nvg.surge = max(0, nvg.surge - dt / 1.4)
		nvg.field = approach(nvg.field, s.field, dt * 0.9)
		nvg.tint = approach(nvg.tint, s.tint, dt * 1.2)
		nvg.ghost = approach(nvg.ghost, s.ghost, dt * 0.6)
		nvg.grain = approach(nvg.grain, s.grain, dt * 0.6)
		dim = s.dim * (1 - nvg.surge)
		local depth = tonumber((config.battery or {}).flickerDepth) or 0.6
		if s.every and not calm and depth > 0 then
			local before = nvg.clock
			nvg.clock = nvg.clock + dt
			if nvg.clock % s.every > s.every - s.cut then
				dim = max(dim, depth + 0.05 * (stage - 3))
				if before % s.every <= s.every - s.cut then cue('ds_mask_nvg_drop', 0.25 + 0.1 * (stage - 3), 1.35) end
			end
		end
		if not calm and nvg.open < 1 and stage >= 4 and floor(nvg.open * 9) % 2 == 1 then dim = max(dim, 0.4) end
		nvg.whine = nvg.whine - dt
		if nvg.whine <= 0 then
			nvg.whine = 1.7
			cue('ds_mask_nvg_whine', 0.1 + 0.03 * stage, pitchOf(level), 'whine')
		end
	else
		if nvg.on then
			hush('whine')
			cue('ds_mask_nvg_off', 0.45, pitchOf(level), 'beep')
			nvg.offLevel, nvg.charge = level, 0.3
		end
		-- la recharge s'entend : la note monte, un déclic à chaque quart, deux bips une fois pleines
		if level < 1 and level > was then
			nvg.charge = nvg.charge - dt
			if nvg.charge <= 0 then
				nvg.charge = 1.7
				cue('ds_mask_nvg_charge', 0.14, pitchOf(level), 'charge')
			end
			if floor(level * 4) > floor(was * 4) then cue('ds_mask_nvg_tick', 0.45, 0.8 + 0.6 * level) end
		elseif level >= 1 and was < 1 then
			hush('charge')
			cue('ds_mask_nvg_full', 0.55, 1, 'beep')
		end
	end
	if nvg.later then
		nvg.later[1] = nvg.later[1] - dt
		if nvg.later[1] <= 0 then
			cue('ds_mask_nvg_tick', 0.65, nvg.later[2], 'tick2')
			nvg.later = nil
		end
	end
	nvg.on, nvg.level, nvg.seen, nvg.locked, nvg.restart = view.on, level, true, view.locked, view.restart
	return min(0.75, dim)
end

--- Les lunettes à chaque image. @return assombrissement pour darkness.setGoggles
-- @param event celui de nvg_battery:update ; frozen : mort ou cinématique
function signs.battery(battery, dt, reduced, event, frozen)
	nvg.hidden, nvg.reduced = frozen == true, reduced == true
	if frozen then
		hush('whine')
		hush('charge')
		return 0
	end
	attachDiode()
	return goggles(dt or 0, battery:view(), event, reduced)
end

--- Le tube pour le shader : rayon du champ (0 : éteintes), virage, traîne, grain.
function signs.tube()
	if not (nvg.seen and nvg.on) or nvg.hidden then return 0, 0, 0, 0 end
	local soft = signs.soft() or nvg.reduced
	local open = nvg.open * nvg.open * (3 - 2 * nvg.open)
	local field = (nvg.field + 0.08 * nvg.surge) * (soft and 1 or 0.3 + 0.7 * open)
	return field, nvg.tint, soft and 0 or nvg.ghost, nvg.grain * (soft and 0.55 or 1) * (1 - nvg.surge)
end

--- La diode : couleur et éclat (0..1) ; nil : rien à montrer.
function signs.diode()
	if not nvg.seen or nvg.hidden then return nil end
	local calm = nvg.reduced or signs.soft()
	local color, glow
	if nvg.locked or nvg.level < (nvg.restart or 0.15) then
		color = { 255, 46, 34 }
		-- elle clignote ; « doux » : une pulsation lente
		if calm then glow = 0.75 + 0.25 * sin(nvg.time * 2.2)
		else glow = (nvg.time % 0.9 < 0.5) and 1 or 0.18 end
	elseif nvg.level >= 0.995 then
		color, glow = { 74, 255, 96 }, nvg.on and 0.55 or 0.8
	else
		color, glow = { 255, 158, 28 }, nvg.on and 0.6 or 0.85
	end
	if nvg.refused > 0 then glow = calm and 1 or (floor(nvg.refused / 0.15) % 2 == 0 and 1 or 0.1) end
	return color, glow * (0.6 + 0.4 * nvg.light), nvg.refused > 0 and 1 or 0
end

function signs.stop()
	state = nil
	hush('whine')
	hush('charge')
	nvg = darkGoggles()
	detachDiode()
end

-- --- Les images, faites une fois ------------------------------------------------

local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }

local function step24(a, x, y)
	return clamp(floor(a / 24 + (BAYER[(y % 4) * 4 + x % 4 + 1] + 0.5) / 16) * 24, 0, 255)
end

local function image(w, h, cells)
	local empty, parts = pixels.pack(0, 0, 0, 0), {}
	for k = 0, w * h - 1 do
		local c = cells[k]
		parts[k + 1] = c and pixels.pack(c[1], c[2], c[3], c[4]) or empty
	end
	local made = love.graphics.newImage(pixels.toData(love, w, h, table.concat(parts)))
	if made.setFilter then made:setFilter('nearest', 'nearest') end
	return made
end

local function canvas(w, h)
	local cells = {}
	local function put(x, y, r, g, b, a)
		x, y = floor(x), floor(y)
		if x < 0 or y < 0 or x >= w or y >= h or a <= 0 then return end
		local k = y * w + x
		if not cells[k] or cells[k][4] < a then cells[k] = { r, g, b, min(255, floor(a)) } end
	end
	return cells, put
end

local function noise(x, y)
	local ix, iy = floor(x), floor(y)
	local fx, fy = x - ix, y - iy
	local function hash(a, b) return (sin(a * 127.1 + b * 311.7) * 43758.5453) % 1 end
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	local top = hash(ix, iy) + (hash(ix + 1, iy) - hash(ix, iy)) * fx
	local bottom = hash(ix, iy + 1) + (hash(ix + 1, iy + 1) - hash(ix, iy + 1)) * fx
	return top + (bottom - top) * fy
end

local makers = {}

--- La buée d'un souffle tout contre le verre : un nuage irrégulier et ses gouttelettes.
function makers.fog()
	local cells, put = canvas(96, 96)
	for y = 0, 95 do
		for x = 0, 95 do
			local dx, dy = (x - 48) / 46, (y - 48) / 46
			local d = sqrt(dx * dx + dy * dy) + (noise(x / 13, y / 13) - 0.5) * 0.55 + (noise(x / 5, y / 5) - 0.5) * 0.2
			local a = step24(215 * smooth(1.0, 0.25, d), x, y)
			if a > 0 then put(x, y, 190, 186, 158, a) end
		end
	end
	local rng = random(31)
	for _ = 1, 90 do
		local a, r = rng() * 2 * pi, 14 + rng() * 32
		local x, y = 48 + cos(a) * r, 48 + sin(a) * r
		local k = floor(y) * 96 + floor(x)
		cells[k] = { 232, 234, 218, 205 }
		put(x, y + 1, 70, 66, 50, 150)
	end
	return image(96, 96, cells)
end

--- Une traînée grasse : claire, bordée de crasse.
local function smear(put, x, y, angle, length, width, bend, alpha, rng)
	for i = 0, floor(length) do
		local t = i / length
		local a = angle + bend * t
		x, y = x + cos(a), y + sin(a)
		local w = width * (1 - 0.75 * t) * (0.85 + 0.3 * rng())
		local fade = alpha * (1 - 0.6 * t * t)
		for s = -floor(w / 2), floor(w / 2) do
			local edge = abs(s) / max(1, w / 2)
			local px, py = x - sin(a) * s, y + cos(a) * s
			if rng() > 0.12 + 0.3 * t then
				put(px, py, 196, 186, 158, step24(fade * (0.55 + 0.45 * edge), floor(px), floor(py)))
			end
		end
		put(x - sin(a) * (w / 2 + 1), y + cos(a) * (w / 2 + 1), 34, 24, 16, fade * 0.7)
	end
end

--- Trois ongles qui raclent le verre : épais à l'attaque, effilés au bout.
function makers.claw()
	local cells, put = canvas(120, 80)
	local rng = random(57)
	for i = 0, 2 do
		local x, y = 12 + i * 9 + rng() * 6, 10 + i * 19 + rng() * 4
		local long, start = 84 - i * 11, 0.02 + 0.05 * i
		smear(put, x, y, start, long, 9, 0.75, 165, rng)
		local cx, cy = x, y -- la rayure nette, au cœur de la trace : elle suit la même courbe
		for j = 0, floor(long * 0.8) do
			local a = start + 0.75 * j / long
			cx, cy = cx + cos(a), cy + sin(a)
			if rng() > j / long * 0.6 then
				put(cx, cy, 226, 222, 206, step24(230 - j * 2, floor(cx), floor(cy)))
				if j < long * 0.3 then put(cx, cy + 1, 226, 222, 206, 180) end
				put(cx, cy - 1, 30, 20, 14, 130)
			end
		end
		for _ = 1, 10 do put(x + rng() * 60, y + rng() * 26 - 8, 118, 24, 20, 200) end
	end
	return image(120, 80, cells)
end

--- Une main qui s'agrippe : la paume et quatre doigts gras, qui glissent.
function makers.hand()
	local cells, put = canvas(112, 112)
	local rng = random(91)
	local function stamp(cx, cy, rx, ry, alpha) -- une empreinte : des crêtes, pas un aplat
		for y = -ry, ry do
			for x = -rx, rx do
				local d = (x / rx) ^ 2 + (y / ry) ^ 2 + (noise((cx + x) / 4, (cy + y) / 4) - 0.5) * 0.7
				if d < 1 then
					local ridge = sin(sqrt((x * 1.2) ^ 2 + y * y) * 1.9) > -0.2 and 1 or 0.45
					put(cx + x, cy + y, 190, 178, 148, step24(alpha * ridge * (1 - 0.35 * d), cx + x + 40, cy + y + 40))
				end
			end
		end
	end
	stamp(30, 60, 19, 17, 170)
	stamp(22, 45, 9, 7, 125)
	local fingers = { { 58, 34, -0.4, 40 }, { 66, 48, -0.1, 42 }, { 66, 63, 0.14, 40 }, { 59, 77, 0.42, 32 } }
	for _, f in ipairs(fingers) do
		for k = 0, 2 do stamp(f[1] - 15 + k * 7, floor(f[2] + (k - 2) * sin(f[3]) * 5), 6, 5, 195) end
		smear(put, f[1], f[2], f[3], f[4], 8, 0.3, 160, rng)
	end
	for k = 0, 2 do stamp(28 + k * 6, 34 - k * 6, 5, 5, 175) end -- le pouce
	return image(112, 112, cells)
end

--- Une mâchoire qui râpe le verre : deux arcades de traces inégales, traînées dans le même sens,
-- la bave et la buée de la bouche.
function makers.bite()
	local cells, put = canvas(104, 96)
	local rng = random(133)
	for y = 0, 95 do
		for x = 0, 103 do
			local d = ((x - 52) / 42) ^ 2 + ((y - 46) / 34) ^ 2 + (noise(x / 8, y / 8) - 0.5) * 1.3
			if d < 1 then put(x, y, 160, 154, 122, step24(110 * (1 - d * 0.6), x, y)) end
		end
	end
	for jaw = -1, 1, 2 do
		for i = -4, 4 do
			local x = floor(52 + i * 8.5 + rng() * 3 - 1)
			local y = floor(46 + jaw * (23 - i * i * 0.95) + rng() * 4 - 2)
			local half = abs(i) == 2 and 2 or 3
			local deep = abs(i) == 2 and 4 or 2
			for dx = -half, half do -- l'empreinte : un petit croissant mat
				local bow = floor((dx / half) ^ 2 * 2 + 0.5)
				for t = 0, deep - floor(abs(dx) / half + 0.5) do
					put(x + dx, y - jaw * (t + bow), 204, 196, 164, 205 - t * 30)
				end
				put(x + dx, y + jaw * (1 - bow), 22, 12, 10, 200)
			end
			for _, dx in ipairs({ -1, 1 }) do -- la dent a glissé
				if rng() < 0.8 then
					local long = 6 + rng() * 14
					for t = 3, floor(long) do
						put(x + dx + t * 0.45, y - jaw * t, 188, 180, 150, step24(170 * (1 - t / long) + 30, x + t, y + t))
					end
				end
			end
			if rng() < 0.45 then
				put(x, y + jaw * 2, 112, 20, 18, 220)
				put(x + 1, y + jaw * 3, 112, 20, 18, 180)
			end
		end
	end
	for _ = 1, 8 do -- filets de salive
		local x, y = 20 + rng() * 64, 32 + rng() * 26
		for t = 0, floor(8 + rng() * 26) do put(x + sin(t * 0.2) * 1.5, y + t, 196, 204, 180, 105) end
		put(x, y, 226, 232, 214, 190)
		put(x + 1, y, 226, 232, 214, 150)
	end
	return image(104, 96, cells)
end

--- La diode vue en reflet dans le bord du verre (blanche : teintée au dessin) : son point vif,
-- un halo, et le filet de lumière qui court le long de la courbure.
function makers.diode()
	local cells, put = canvas(64, 24)
	for y = 0, 23 do
		for x = 0, 63 do
			local d = sqrt(((x - 31.5) / 13) ^ 2 + ((y - 11.5) / 9) ^ 2)
			local a = step24(150 * smooth(1.0, 0.15, d), x, y)
			if a > 0 then put(x, y, 255, 255, 255, a) end
		end
	end
	for x = 3, 60 do -- le filet, courbe comme le bord
		local k = (x - 31.5) / 29
		put(x, 9 + floor(k * k * 6 + 0.5), 255, 255, 255, 200 * (1 - k * k))
	end
	for y = 9, 14 do
		for x = 28, 35 do
			local d = ((x - 31.5) / 4) ^ 2 + ((y - 11.5) / 3) ^ 2
			if d <= 1.15 then cells[y * 64 + x] = { 255, 255, 255, 255 } end
		end
	end
	return image(64, 24, cells)
end

--- Son logement : une ombre, pour que la couleur se lise sur un fond clair.
function makers.socket()
	local cells, put = canvas(24, 16)
	for y = 0, 15 do
		for x = 0, 23 do
			local d = sqrt(((x - 11.5) / 11) ^ 2 + ((y - 7.5) / 7) ^ 2)
			put(x, y, 4, 6, 6, step24(235 * smooth(1.05, 0.45, d), x, y))
		end
	end
	return image(24, 16, cells)
end

--- Les veines : un seul réseau, depuis le bas et le haut (le sang rouge tient les côtés) ;
-- chaque trait porte le degré auquel il apparaît.
local veinNet
local function network()
	if veinNet then return veinNet end
	local rng = random(4177)
	local net = {}
	local function free(x, y) return radius(x / W * 2 - 1, clamp(y, 0, H) / H * 2 - 1) >= 0.7 end
	local function grow(x, y, a, birth, width, steps)
		for i = 1, steps do
			a = a + (rng() - 0.5) * 1.1
			local nx, ny = x + cos(a) * 4, y + sin(a) * 4
			if not free(nx, ny) then
				a = a + 1.3 -- elle longe la zone claire au lieu d'y entrer
				nx, ny = x + cos(a) * 4, y + sin(a) * 4
				if not free(nx, ny) then return end
			end
			local born = birth + i * 0.02
			net[#net + 1] = { x, y, nx, ny, birth = born, width = max(1, width - floor(i / 5)) }
			x, y = nx, ny
			if rng() < (width > 1 and 0.26 or 0.08) then
				grow(x, y, a + (rng() < 0.5 and -1 or 1) * (0.6 + rng() * 0.7), born + 0.04, max(1, width - 1),
					3 + floor(rng() * 7))
			end
		end
	end
	local roots = { { 0.2, 1, 0 }, { 0.8, 1, 0.08 }, { 0.5, 1, 0.34 }, { 0.3, 0, 0.26 }, { 0.68, 0, 0.42 },
		{ 0.08, 1, 0.5 }, { 0.93, 0, 0.56 }, { 0.93, 1, 0.62 }, { 0.07, 0, 0.66 } }
	for _, root in ipairs(roots) do
		local x, y = root[1] * W, root[2] * H
		local inward = root[2] == 1 and -pi / 2 or pi / 2
		for k = -1, 1 do grow(x, y, inward + k * 0.9, root[3] + abs(k) * 0.05, 3, 17) end
	end
	veinNet = net
	return net
end

signs.VEIN_LEVELS = 10

function makers.veins(level)
	local amount = level / signs.VEIN_LEVELS
	local cells, put = canvas(W, H)
	for y = 0, H - 1 do -- la buée fongique, au bord
		local v = (y + 0.5) / H * 2 - 1
		for x = 0, W - 1 do
			local u = (x + 0.5) / W * 2 - 1
			local r = radius(u, v)
			if r > 0.68 then
				local m = noise(x / 19, y / 19) * 0.7 + noise(x / 6, y / 6) * 0.3
				local a = 150 * smooth(1.06 - 0.32 * amount, 1.2, r + (m - 0.5) * 0.7)
					* smooth(0.3, 0.95, abs(v)) * (1 - smooth(0.6, 1.05, abs(u))) * (0.4 + 0.6 * amount)
				a = step24(a, x, y)
				if a > 0 then put(x, y, 96, 88, 40, a) end
			end
		end
	end
	local function set(x, y, r, g, b, a)
		x, y = floor(x), floor(y)
		if x >= 0 and y >= 0 and x < W and y < H then cells[y * W + x] = { r, g, b, a } end
	end
	local rng = random(911)
	for _, s in ipairs(network()) do
		local roll = rng()
		if s.birth <= amount then
			local age = amount - s.birth
			local width = max(1, min(s.width, 1 + floor(age * 5)))
			local young = age < 0.08 -- la pointe qui pousse est pâle
			for n = 0, 4 do
				local x, y = s[1] + (s[3] - s[1]) * n / 4, s[2] + (s[4] - s[2]) * n / 4
				for d = -1, width do -- meurtrissure autour du vaisseau
					put(x + d, y - 1, 112, 70, 62, 96)
					put(x - 1, y + d, 112, 70, 62, 96)
					put(x + d, y + width, 112, 70, 62, 96)
					put(x + width, y + d, 112, 70, 62, 96)
				end
				for dx = 0, width - 1 do
					for dy = 0, width - 1 do set(x + dx, y + dy, 66, 18, 40, young and 160 or 226) end
				end
				if width > 2 then set(x, y, 134, 52, 70, 230) end
			end
			if roll < 0.05 and age > 0.12 then -- de rares spores
				set(s[3], s[4], 190, 176, 96, 220)
				set(s[3] + 1, s[4], 150, 134, 60, 180)
			end
		end
	end
	return image(W, H, cells)
end

local textures, broken = {}, false

local function texture(name, key)
	local id = key and name .. key or name
	local found = textures[id]
	if not found then
		found = makers[name](key)
		textures[id] = found
	end
	return found
end

local function fail(what, err)
	broken = true
	log.write('[visière] ' .. what .. ' ERREUR : ' .. tostring(err))
end

--- Tout ce qui peut servir au premier choc, calculé à l'avance.
function signs.prepare()
	if broken then return end
	local ok, err = pcall(function()
		for _, name in ipairs({ 'fog', 'claw', 'hand', 'bite', 'diode', 'socket' }) do texture(name) end
	end)
	if not ok then fail('images', err) end
end

-- --- Dessin ---------------------------------------------------------------------

--- Le point du verre, côté `angle`, au rayon `r` de la visière.
function signs.rim(angle, r, w, h)
	local c, s = cos(angle) / (w / 2), sin(angle) / (h / 2)
	local k = r / radius(c, s)
	local u, v = c * k, s * k
	return (u + 1) * w / 2, (v + 1) * h / 2
end

--- Le verre qui plie : point (0..1 de l'écran) et force (0..1).
function signs.press(m)
	if not m or m.reduced or signs.soft() then return 0.5, 0.5, 0 end
	local force, angle = 0, m.angle or 0
	if m.phase == 'grab' then force = 0.55 + 0.1 * sin(m.time * 9) end
	if m.hit > 0 then force, angle = min(1, force + 0.6 * sin(m.hit * pi)), m.hitAngle end
	if force <= 0 then return 0.5, 0.5, 0 end
	local x, y = signs.rim(angle, 0.86, 1, 1)
	return x, y, force
end

signs.DIODE_U, signs.DIODE_V = 0.44, -0.91 -- en haut du verre, à droite du milieu

--- Le reflet de la diode, coordonnées de l'écran.
function signs.drawDiode(g, w, h)
	if broken then return end
	local color, glow, asked = signs.diode()
	if not color then return end
	local ok, err = pcall(function()
		local cell = h / 270
		local x = floor((signs.DIODE_U + 1) * w / 2)
		local y = floor((signs.DIODE_V + 1) * h / 2)
		local size = cell * (1.3 + 0.4 * asked)
		g.setColor(255, 255, 255, 215)
		g.draw(texture('socket'), x, y, 0.06, size * 1.25, size * 1.25, 12, 8)
		g.setColor(color[1], color[2], color[3], 255 * glow)
		g.draw(texture('diode'), x, y, 0.06, size, size, 32, 12)
		if glow > 0.5 then -- le cœur, presque blanc
			g.setColor((color[1] + 510) / 3, (color[2] + 510) / 3, (color[3] + 510) / 3, 255 * glow)
			g.rectangle('fill', x - size, y - size, 2 * size, size)
		end
		g.setColor(255, 255, 255, 255)
	end)
	if not ok then fail('diode', err) end
end

--- La menace et l'infection sur le verre.
function signs.draw(g, m, w, h)
	if not m or broken or cfg().enabled == false then return end
	local ok, err = pcall(function()
		local strength = (cfg().strength or 1) * (signs.soft() and 0.65 or 1)
		local scale = h / 270 -- 4 en 1080p

		if m.infection > 0.02 then
			local level = clamp(math.ceil(m.infection * signs.VEIN_LEVELS - 0.001), 1, signs.VEIN_LEVELS)
			local pulse = m.reduced and 1 or 0.9 + 0.1 * sin(m.time * (1.6 + 2.5 * m.infection))
			g.setColor(255, 255, 255, 255 * min(1, strength * pulse * (0.55 + 0.45 * min(1, m.infection * 1.6))))
			g.draw(texture('veins', level), 0, 0, 0, w / W, h / H)
		end

		-- le souffle : la buée enfle et retombe au rythme de l'infecté
		for i, fog in ipairs(m.fogs) do
			if fog.amount > 0.02 then
				local puff = m.reduced and 0.85 or 0.72 + 0.28 * max(0, sin(m.time * 4.6 + i * 2))
				local x, y = signs.rim(fog.angle, 0.93, w, h)
				local size = scale * (1.05 + 0.75 * fog.amount) * (0.92 + 0.12 * puff)
				g.setColor(255, 255, 255, 235 * min(1, fog.amount * 1.3) * puff * strength)
				g.draw(texture('fog'), x, y, fog.angle + i, size, size, 48, 48)
			end
		end

		for _, mark in ipairs(m.marks) do
			local age = m.time - mark.born
			local alpha = smooth(0, m.reduced and 0.3 or 0.08, age) * smooth(mark.life, mark.life * 0.55, age)
			local img = texture(mark.kind)
			local x, y = signs.rim(mark.angle, mark.kind == 'hand' and 0.9 or 0.82, w, h)
			local turn, size = mark.angle + pi, scale -- les traces partent du bord vers l'intérieur
			if mark.kind == 'claw' then turn = mark.angle + pi / 2 + 0.35 * mark.flip
			elseif mark.kind == 'bite' then turn = mark.angle - pi / 2
			elseif mark.kind == 'hand' then size = scale * 1.1 end
			g.setColor(255, 255, 255, 255 * alpha * strength)
			g.draw(img, x, y, turn, size, size * (mark.kind == 'hand' and mark.flip or 1),
				img:getWidth() / 2, img:getHeight() / 2)
		end
		g.setColor(255, 255, 255, 255)
	end)
	if not ok then fail('dessin', err) end
end

-- --- La diode sans masque -------------------------------------------------------

local layer

attachDiode = function()
	if layer or not (priorityRenderer and priorityRenderer.add and love and love.graphics) then return end
	local made = { draw = function()
		if state then return end -- la visière la dessine (gasmask_view.drawScreen)
		local g = love.graphics
		g.push()
		g.origin()
		signs.drawDiode(g, g.getWidth(), g.getHeight())
		g.pop()
	end }
	local base = (game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY)) or 1000000
	if pcall(priorityRenderer.add, priorityRenderer, made, base + 20.5) then layer = made end
end

detachDiode = function()
	if layer then pcall(function() priorityRenderer:remove(layer) end) end
	layer = nil
end

--- Essais et rendus.
function signs.getState() return state end
function signs.newState() return fresh() end
function signs.goggles() return nvg end

return signs
