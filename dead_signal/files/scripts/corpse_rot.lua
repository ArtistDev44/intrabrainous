-- DEAD SIGNAL — les cadavres qui se colonisent (mode zombie) : un zombie mort laissé longtemps
-- au sol se couvre de pousses (scripts/fungus_kit.lua) en quatre stades ; mûr, il lâche une
-- fois un petit nuage de spores si le joueur marche dessus. Le nuage encrasse un peu le filtre
-- et alourdit le souffle (gasmask.spores) ; il ne touche jamais à la vie.
--
-- Rien ne bouge : un cadavre colonisé ne doit jamais sembler vivant. Il s'efface aussi près
-- d'un corps allongé VIVANT, pour qu'on lise celui-ci sans hésiter.
--
-- Une seule couche du priorityRenderer, sur les cadavres du jeu (20,2) et sous le joueur
-- (20,3 et 45,4), dans l'image que le jeu éclaire : obscurité et vision nocturne s'appliquent.
-- Les images sont peintes une fois. L'âge et l'éclatement suivent le mort dans la sauvegarde
-- (data.dsRot, que le jeu sans le mod ignore). Réglages : config.corpseRot et l'option
-- « cadavres ».
local config = require('scripts/config')
local log = require('scripts/log')
local kit = require('scripts/fungus_kit')
local view_cull = require('scripts/view_cull')
local world_layer = require('scripts/world_layer')

local rot = {}

rot.PRIORITY = world_layer.BODY
-- Image d'un corps : la tête en haut (comme les poses du jeu), le centre sur celui de l'acteur.
rot.W, rot.H = 30, 60
rot.STAGES, rot.SPENT = 4, 5
rot.DESIGNS = 4
local CX, CY = 15, 30
local PUFF = 24

local floor, sqrt, min, max = math.floor, math.sqrt, math.min, math.max
local cos, sin, pi = math.cos, math.sin, math.pi

local function cfg() return config.corpseRot or {} end

local function try(object, name, ...)
	local method = object and object[name]
	if type(method) ~= 'function' then return nil end
	local ok, a, b = pcall(method, object, ...)
	if ok then return a, b end
end

-- ---------------------------------------------------------------------------
-- Images
-- ---------------------------------------------------------------------------

local function dice(seed)
	local n = seed % 2147483646 + 1
	return function(low, high)
		n = (n * 48271) % 2147483647
		return low + n % (high - low + 1)
	end
end

--- Teinte d'une image : le gris verdâtre domine (un mort, pas une chair).
local function tintOf(design) return design == 2 and 1 or (design == 4 and 2 or 3) end

--- Peint un stade : set(x, y, couleur, alpha). Les pousses d'un stade restent aux suivants :
-- chaque semis a son propre tirage et ne fait que s'allonger.
function rot.paint(design, stage, set)
	local c = kit.tones(tintOf(design))
	local spent = stage == rot.SPENT
	local s = spent and rot.STAGES or stage
	local function put(x, y, color, alpha)
		if x >= 0 and y >= 0 and x < rot.W and y < rot.H then set(x, y, color, alpha or 255) end
	end
	local function sow(salt) return dice(design * 7919 + salt * 104729) end
	-- un point sur le corps, plus serré au tronc. Les chutes finissent tête en haut ou en bas
	-- selon l'animation : la pousse est la même aux deux bouts.
	local function spot(roll)
		return CX + roll(-6, 6), CY + roll(-9, 9) + roll(-9, 9)
	end
	local function ellipse(x, y, ox, oy, rx, ry) return ((x - ox) / rx) ^ 2 + ((y - oy) / ry) ^ 2 end

	-- tapis : un feutre sombre et grenu qui gagne le tronc
	local roll = sow(1)
	local cover = ({ 10, 26, 46, 66 })[s]
	for y = 0, rot.H - 1 do
		for x = 0, rot.W - 1 do
			local k, tone = roll(1, 100), roll(1, 9)
			local f = ellipse(x, y, CX + (design % 2) * 2 - 1, CY, 8, 19)
			if f < 1 and k <= cover * (1 - f * f * 0.6) then
				put(x, y, tone <= 2 and c.rim or (tone <= 6 and c.shadow or c.deep), tone == 9 and 190 or 235)
			end
		end
	end
	-- filaments : sur le corps, puis (mûr) jusque sur le sol autour
	roll = sow(2)
	for i = 1, ({ 5, 7, 10, 14 })[s] do
		local x, y = spot(roll)
		local dx, dy = roll(0, 1) * 2 - 1, roll(-1, 1)
		if i > 9 then x = CX + dx * roll(5, 8) end
		for step = 1, roll(4, 9) do
			put(x, y, step <= 2 and c.cap or c.thread, step > 6 and 150 or 210)
			if roll(1, 3) == 1 then dx = roll(-1, 1) end
			if roll(1, 3) == 1 then dy = roll(-1, 1) end
			x, y = x + dx, y + dy
		end
	end
	-- chapeaux : boutons, puis dômes de plus en plus gros
	roll = sow(3)
	for i = 1, ({ 5, 9, 13, 17 })[s] do
		local x, y = spot(roll)
		local r = 1
		if s >= 2 and i <= 3 then r = 2 end
		if s >= 3 and i <= 2 then r = 3 end
		kit.dome(put, c, x, y, r)
	end
	if s >= 3 then
		roll = sow(4)
		local side = design % 2 == 0 and 1 or -1
		kit.shelf(put, c, CX + side * 5, CY + roll(-5, 3), 5, 4, design)
		if s >= 4 then kit.shelf(put, c, CX - side * 4, CY + (design > 2 and -13 or 9), 4, 3, design + 2) end
	end
	-- mûr : des sacs pâles, gonflés de spores ; éclatés, ils restent creux
	if s >= 4 then
		roll = sow(5)
		local sac = { deep = c.deep, shadow = c.rim, rim = c.mid, cap = c.light, mid = c.cap, light = c.pale,
			pale = c.pale, glint = c.glint }
		local places = { { -3, -11 }, { 4, -4 }, { -4, 4 }, { 2, 12 } }
		for i, p in ipairs(places) do
			local r = i % 2 == 0 and 2 or 3
			local x, y = CX + p[1] + roll(-1, 1), CY + p[2] + roll(-2, 2)
			if spent then
				kit.hollow(put, c, x, y, r)
				put(x - 4, y + roll(-1, 1), c.pale, 200)
				put(x + 4, y + roll(-2, 2), c.pale, 160)
			else
				kit.dome(put, sac, x, y, r)
				put(x + 1, y + 1, c.rim)
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Les morts suivis
-- ---------------------------------------------------------------------------

local state
local deps = {}

local function engine() return deps.love or love end

local function fresh()
	return { world = nil, clock = 0, wait = 0, list = {}, byNpc = setmetatable({}, { __mode = 'k' }),
		puffs = {}, images = {}, renderer = nil, object = nil, failed = nil, from = nil }
end
state = fresh()

function rot.enabled()
	if cfg().enabled == false then return false end
	local ok, value = pcall(function() return require('scripts/settings').get('cadavres') end)
	return not (ok and value == 'non')
end

--- Durée (s) au bout de laquelle ce mort atteint un stade ; chacun à son rythme.
function rot.stageAt(record, stage)
	local times = cfg().stages or { 45, 90, 150, 220 }
	return (times[stage] or math.huge) * (record.pace or 1)
end

local function stageOf(record)
	local stage = 0
	while stage < rot.STAGES and record.age >= rot.stageAt(record, stage + 1) do stage = stage + 1 end
	return stage
end

local function isZombie(npc)
	local look = tostring(npc.animVar)
	if look:find('exploder', 1, true) then return false end -- il a éclaté
	return look:find('^ds_zombie') ~= nil or npc.__dsConvertedCategory ~= nil
end

local function isDead(npc)
	return npc.dead == true and npc._isValid ~= false
end

--- Un corps allongé VIVANT : effondré, faux mort, endormi, rampant, assommé qui se relèvera.
local function lyingAlive(npc)
	return npc.dead ~= true and npc._isValid ~= false
		and (npc.__dsDown ~= nil or npc.__dsNest ~= nil or npc.__dsMaim == 'crawl' or npc.unconscious == true)
end

--- Ce qui suit le mort dans la sauvegarde.
local function wrapSave(npc)
	if rawget(npc, '__dsRotSave') or type(npc.save) ~= 'function' then return end
	local save = npc.save
	npc.__dsRotSave = true
	npc.save = function(self, ...)
		local data = save(self, ...)
		local r = self.__dsRot
		if type(data) == 'table' and r then
			data.dsRot = { age = r.age, burst = r.burst, skip = r.skip }
		end
		return data
	end
end

--- Le chargement rend au mort son âge (classe « goon » : celle sous laquelle les zombies sont écrits).
function rot.install()
	local goon = actor and actor.registeredByID and actor.registeredByID.goon
	if not goon or rawget(goon, '__dsRotLoad') or type(goon.load) ~= 'function' then return false end
	goon.__dsRotLoad = true
	local load = goon.load
	goon.load = function(self, data, ...)
		local a, b = load(self, data, ...)
		if type(data) == 'table' and type(data.dsRot) == 'table' then
			local d = data.dsRot
			self.__dsRot = { age = tonumber(d.age) or 0, burst = d.burst == true, skip = d.skip == true }
			wrapSave(self)
		end
		return a, b
	end
	return true
end

local function recordOf(npc)
	local record = npc.__dsRot
	if not record then
		record = { age = 0 }
		local types = actor and actor.DAMAGE_TYPE or {}
		local last = npc.lastDamageType
		-- brûlé ou soufflé : rien ne prend dessus
		if last ~= nil and (last == types.FIRE or last == types.EXPLOSION) then record.skip = true end
		npc.__dsRot = record
	end
	if not record.pace then
		local x, y = try(npc, 'getCenter')
		local k = (floor(x or 0) * 31 + floor(y or 0) * 17) % 997
		record.pace = 0.8 + (k % 41) / 100
		record.design = 1 + k % rot.DESIGNS
	end
	wrapSave(npc)
	return record
end

--- Où est le mort et comment il est tourné. @return vrai s'il se voit au sol
local function locate(npc, record)
	if npc.carried then return false end
	local x, y = try(npc, 'getCenter')
	if not x then return false end
	local current = try(npc, 'getState')
	if type(current) == 'table' and current.id == 'goon_inside_dumpster' then return false end
	record.x, record.y = x, y
	-- l'angle du dernier dessin (scripts/crawl_hitbox.lua), sinon celui du regard
	local angle
	local avatar = npc.avatar
	if type(avatar) == 'table' and type(avatar.animsBySection) == 'table' then
		for _, anim in pairs(avatar.animsBySection) do
			local shown = type(anim) == 'table' and rawget(anim, '__dsShown')
			if shown and shown.rot then angle = shown.rot break end
		end
	end
	record.angle = angle or math.rad((tonumber(try(npc, 'getViewAngle')) or 0) + 90)
	-- amputé debout puis abattu : sa pose est ramassée
	record.short = npc.__dsMaim ~= nil and npc.__dsMaim ~= 'crawl'
	return true
end

--- Relève les morts et les vivants couchés. `elapsed` : temps de jeu depuis le relevé d'avant.
local function scan(npcs, elapsed)
	local living, seen = {}, {}
	for _, npc in ipairs(npcs) do
		if lyingAlive(npc) then
			local x, y = try(npc, 'getCenter')
			if x then living[#living + 1] = { x = x, y = y } end
		end
		if isDead(npc) then
			if isZombie(npc) then
				local record = state.byNpc[npc]
				if record then
					record.age = record.age + elapsed
				elseif #state.list < (cfg().max or 60) then
					record = recordOf(npc)
					if not record.skip then
						record.npc = npc
						state.byNpc[npc] = record
						state.list[#state.list + 1] = record
					end
				end
				if record then seen[record] = true end
			end
		elseif npc.__dsRot then
			npc.__dsRot = nil -- partie recommencée : il est de nouveau debout
		end
	end
	local clear = (cfg().clearOfLiving or 40) ^ 2
	for i = #state.list, 1, -1 do
		local record = state.list[i]
		if not seen[record] then
			state.byNpc[record.npc] = nil
			table.remove(state.list, i)
		else
			record.visible = locate(record.npc, record)
			record.stage = stageOf(record)
			record.covered = false
			for _, p in ipairs(living) do
				if record.visible and (p.x - record.x) ^ 2 + (p.y - record.y) ^ 2 < clear then
					record.covered = true
					break
				end
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Les spores
-- ---------------------------------------------------------------------------

--- Distance au corps allongé (un segment le long de son axe).
function rot.distance(record, px, py)
	local ux, uy = sin(record.angle), -cos(record.angle) -- le haut de l'image
	local half = record.short and 9 or 18
	local t = max(-half, min(half, (px - record.x) * ux + (py - record.y) * uy))
	return sqrt((px - record.x - ux * t) ^ 2 + (py - record.y - uy * t) ^ 2)
end

local function release(record)
	record.burst = true
	local puffs = {}
	local roll = dice(floor(record.x) * 13 + floor(record.y) * 7)
	for i = 1, 9 do
		local a = i / 9 * 2 * pi + roll(-30, 30) / 100
		puffs[i] = { dx = cos(a), dy = sin(a), reach = roll(6, 24), img = 1 + i % 3, size = roll(70, 120) / 100 }
	end
	state.puffs[#state.puffs + 1] = { x = record.x, y = record.y, born = state.clock, list = puffs }
	while #state.puffs > (cfg().maxClouds or 3) do table.remove(state.puffs, 1) end
	local ok, masked = pcall(function() return require('scripts/gasmask').spores(cfg().filter or 0.02) end)
	if not (ok and masked) then -- sans masque : une quinte, rien d'autre
		pcall(function() require('scripts/gasmask_audio').cue('ds_mask_cough', 0.45) end)
	end
end

--- Le joueur marche-t-il sur un mort mûr ?
local function tread(owner)
	local px, py = owner:getPlayerPos()
	if not px then return end
	local from = state.from
	state.from = { x = px, y = py }
	if not from or (from.x - px) ^ 2 + (from.y - py) ^ 2 < 0.04 then return end
	for _, record in ipairs(state.list) do
		if record.stage == rot.STAGES and record.visible and not record.burst
			and (record.x - px) ^ 2 + (record.y - py) ^ 2 < 40 ^ 2
			and rot.distance(record, px, py) <= (cfg().step or 10) then
			release(record)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

--- Peinte à la première fois qu'on la montre : rien au chargement, quelques millisecondes une fois.
local function image(design, stage)
	local key = design * 10 + stage
	local made = state.images[key]
	if not made then
		made = kit.image(engine(), rot.W, rot.H, function(set) rot.paint(design, stage, set) end)
		state.images[key] = made
	end
	return made
end

local function puffImage(i)
	local key = 100 + i
	state.images[key] = state.images[key] or kit.cloud(engine(), PUFF, 40 + i, 0.28)
	return state.images[key]
end

function rot.draw(g)
	local x0, y0, x1, y1 = view_cull.rect(40, deps.camera)
	g.setColor(255, 255, 255, 255)
	for _, r in ipairs(state.list) do
		if r.visible and not r.covered and r.stage > 0 and r.x > x0 and r.x < x1 and r.y > y0 and r.y < y1 then
			local stage = r.burst and rot.SPENT or r.stage
			g.draw(image(r.design, stage), r.x, r.y, r.angle, 1, r.short and 0.65 or 1, CX, CY)
		end
	end
	local life = cfg().cloudTime or 1.6
	local pale, cap = kit.color('pale', 3), kit.color('cap', 3)
	for i = #state.puffs, 1, -1 do
		local cloud = state.puffs[i]
		local t = (state.clock - cloud.born) / life
		if t >= 1 then
			table.remove(state.puffs, i)
		elseif cloud.x > x0 and cloud.x < x1 and cloud.y > y0 and cloud.y < y1 then
			local out = 1 - (1 - t) ^ 3
			for n, p in ipairs(cloud.list) do
				local color = n % 2 == 0 and pale or cap
				g.setColor(color[1], color[2], color[3], 220 * min(1, t * 10) * (1 - t))
				local scale = p.size * (0.5 + 0.6 * out)
				g.draw(puffImage(p.img), cloud.x + p.dx * p.reach * out, cloud.y + p.dy * p.reach * out - 4 * t,
					n, scale, scale, PUFF / 2, PUFF / 2)
			end
		end
	end
	g.setColor(255, 255, 255, 255)
end

local function attach()
	local target = deps.priorityRenderer or priorityRenderer
	if not (target and target.add and target.remove) then return end
	state.object = state.object or { draw = function()
		if state.failed then return end
		local g = engine().graphics
		local shader = g.getShader and g.getShader()
		if shader then g.setShader() end
		local ok, err = pcall(rot.draw, g)
		if shader then g.setShader(shader) end
		if not ok then
			state.failed = tostring(err)
			log.write('[cadavres] dessin impossible : ' .. state.failed)
		end
	end }
	if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[state.object] == nil then
		target:add(state.object, rot.PRIORITY)
	end
	state.renderer = target
end

-- ---------------------------------------------------------------------------
-- Cycle de vie
-- ---------------------------------------------------------------------------

local function detach()
	if state.renderer and state.object then pcall(state.renderer.remove, state.renderer, state.object) end
	state.renderer = nil
end

local function step(owner, dt)
	local world = owner.currentWorldObj
	if world ~= state.world then
		rot.reset()
		state.world = world
	end
	state.clock = state.clock + dt
	state.since = (state.since or 0) + dt
	state.wait = state.wait - dt
	if state.wait <= 0 then
		state.wait = cfg().every or 0.5
		local npcs = world and try(world, 'getNPCs')
		if npcs then scan(npcs, state.since) end
		state.since = 0
	end
	tread(owner)
	if #state.list > 0 or #state.puffs > 0 then attach() end
end

--- Une image de jeu ; dt = 0 en pause, où rien ne vieillit.
function rot.update(owner, dt)
	if not dt or dt <= 0 or state.failed then return end
	local zombie = owner.features and owner.features.zombie == true and owner.modeActive == true
	if not zombie or not rot.enabled() then
		detach()
		return
	end
	local ok, err = pcall(step, owner, dt)
	if not ok then
		state.failed = tostring(err)
		detach()
		log.write('[cadavres] abandonné : ' .. state.failed)
	end
end

--- Partie recommencée : le jeu reprend les mêmes ennemis, debout et neufs.
function rot.forget()
	for _, record in ipairs(state.list) do record.npc.__dsRot = nil end
	rot.reset()
end

--- Fin de partie ou changement de carte. Idempotent. Les morts gardent leur âge.
function rot.reset()
	detach()
	local images = state.images
	state = fresh()
	state.images = images
end

--- Pour les tests et le rendu hors jeu.
function rot.configure(injected) deps, state = injected or {}, fresh() end
function rot.getState() return state end

return rot
