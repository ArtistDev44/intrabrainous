-- DEAD SIGNAL — ANTIDOTE : le carnage des égouts (étape après la horde, scripts/sewer_horde.lua).
--
-- Trois choses, toutes avec les effets du jeu :
--   - le sang : à chaque mort de la horde, des flaques sous le corps et une gerbe derrière lui
--     (blood_splatter du jeu), dans une réserve à part de celle des traînées (controller) ;
--   - les corps restent visibles dans le dos de Sean (leur nombre est tenu par sewer_horde) ;
--   - des fûts de gaz le long des galeries : les balles de la mitrailleuse les font sauter
--     (explosion de la frag du jeu, scripts/death_effects.lua), avec des débris de chair.
--     L'explosion n'atteint QUE les infectés (et les lampes) : jamais Sean ni un allié, et les
--     fûts ne bloquent ni les pas ni les chemins. Un fût sauté est noté parmi les scènes
--     passées, que le jeu sauvegarde.
--
-- Rien d'autre n'est sauvegardé : les flaques ne sont pas inscrites dans la partie.
local antidote = require('scripts/antidote')
local death_effects = require('scripts/death_effects')
local global_mode = require('scripts/global_mode')
local horde_ai = require('scripts/horde_ai')
local sewer_gun = require('scripts/sewer_gun')
local sewer_horde = require('scripts/sewer_horde')
local zombie_types = require('scripts/zombie_types')
local log = require('scripts/log')

local carnage = {}

carnage.DONE = 'ds_barrel_' -- suivi du numéro du fût

-- Cases de la carte (16 px), praticables et contre les bords : collecteur, puis le chemin.
carnage.BARRELS = {
	{ 137, 293.4 }, { 148, 296.8 }, { 158, 293.4 }, { 168, 296.6 }, { 144, 306 }, { 160, 306 },
	{ 238, 298 }, { 262, 303 }, { 236, 318 },
	{ 215, 330 }, { 193, 350 },
	{ 139, 366.5 }, { 160, 375 },
	{ 190, 366 }, { 211, 373 }, { 222, 366 },
}

carnage.cfg = {
	hitRadius = 14,      -- px : la balle passe sur le fût
	range = 560,         -- px de Sean : au-delà, une balle perdue ne le touche pas
	hits = 8,            -- balles avant qu'il saute, s'il y a du monde autour...
	forced = 40,         -- ...ou quoi qu'il arrive
	group = 3,           -- infectés dans le souffle
	radius = 130,        -- px
	damage = 400,
	minDamage = 150,
	noiseRadius = 900,
	chainDelay = 0.15,   -- s entre deux fûts voisins
	maxSplats = 320,     -- flaques gardées ; au-delà, la plus ancienne s'efface
	splatsPerFrame = 4,
	queue = 80,          -- flaques en attente au plus
	gibVictims = 8,      -- victimes d'un fût qui volent en morceaux
	gibEvery = 5,        -- une mort à la mitrailleuse sur cinq lâche un débris
}

local current -- contrôleur de la partie, posé par update
local splats, oldest = {}, 1 -- anneau des flaques
local renderObject, attached

local function dlog(msg) log.write('[Carnage] ' .. tostring(msg)) end

local function random(a, b) return a + math.random() * (b - a) end

local function playedID(id) return cutscene:hasPlayedCutsceneID(id) end

local function zombieOf(owner, npc)
	for _, z in ipairs(owner.zombies) do
		if z.actor == npc then return z end
	end
end

local function newState()
	local state = { barrels = {}, blasts = {}, queue = {}, kills = 0, time = 0 }
	for i, spot in ipairs(carnage.BARRELS) do
		if not playedID(carnage.DONE .. i) then
			state.barrels[#state.barrels + 1] = { id = i, x = spot[1] * 16, y = spot[2] * 16, hits = 0, flash = 0 }
		end
	end
	return state
end

-- --- Sang ------------------------------------------------------------------

local function spill(state, x, y, npc)
	local queue = state.queue
	if #queue >= carnage.cfg.queue then table.remove(queue, 1) end
	queue[#queue + 1] = { x = x, y = y, npc = npc }
end

local function createSplat(entry)
	local splat = objects.create('blood_splatter')
	splat:setDepth(15)
	splat:setType(zombie_types.bloodRegistered and zombie_types.poolType() or 'death_1_blood')
	if zombie_types.bloodRegistered and splat.setAngle then splat:setAngle(math.random() * 2 * math.pi) end
	splat:setPos(entry.x, entry.y)
	if entry.npc and splat.setOwner then splat:setOwner(entry.npc) end
	splat:assignID()
	splat:onPlacedIntoMap()
	-- Jamais dans une sauvegarde (voir controller:createZombieBlood).
	splat.canSave = false
	return splat
end

local function pour(state)
	for _ = 1, carnage.cfg.splatsPerFrame do
		local entry = table.remove(state.queue, 1)
		if not entry then return end
		local ok, splat = pcall(createSplat, entry)
		if not ok then
			state.queue = {}
			if not state.bloodFailed then
				state.bloodFailed = true
				dlog('sang : ' .. tostring(splat))
			end
			return
		end
		local old = splats[oldest]
		if old then pcall(old.remove, old) end
		splats[oldest] = splat
		oldest = oldest % carnage.cfg.maxSplats + 1
	end
end

--- Flaques d'une mort : dessous, puis en gerbe à l'opposé de (fx, fy).
local function bleed(state, x, y, fx, fy, count, npc)
	local dx, dy = x - fx, y - fy
	local length = math.sqrt(dx * dx + dy * dy)
	if length > 0 then dx, dy = dx / length, dy / length end
	for i = 1, count do
		local reach = i == 1 and 0 or random(10, 22) * (i - 1)
		local px = x + dx * reach + random(-7, 7)
		local py = y + dy * reach + random(-7, 7)
		if global_mode.isWalkable(px, py) then spill(state, px, py, npc) end
	end
end

-- --- Débris ------------------------------------------------------------------

--- Morceaux du corps (gib_generator du jeu) partant à l'opposé de (fx, fy).
function carnage.gibs(npc, x, y, fx, fy, low, high)
	if require('scripts/settings').scale('amputations') == 0 then return false end -- « Gore » réduit
	local cfg, gibs = npc and npc.gibConfig, npc and npc.gibs
	if not (gibGenerator and type(cfg) == 'table' and type(gibs) == 'table' and #gibs > 0) then return false end
	local list = gibs[math.random(1, #gibs)]
	if type(list) ~= 'table' or #list == 0 or not (cfg.spread and cfg.velocityVariance) then return false end
	local angle = math.atan2(y - fy, x - fx)
	local ok, err = pcall(gibGenerator.emit, gibGenerator, list,
		{ spread = cfg.spread, velocityVariance = cfg.velocityVariance, force = math.random(45, 75),
			amount = { low, high } },
		{ x = x, y = y, xNormal = math.cos(angle), yNormal = math.sin(angle), angle = angle })
	if not ok then dlog('debris : ' .. tostring(err)) end
	return ok
end

-- --- Fûts --------------------------------------------------------------------

local function crowd(owner, barrel)
	local n, r = 0, carnage.cfg.radius
	for _, z in ipairs(owner.zombies) do
		local x, y = horde_ai.canonicalPlayerPos(z.actor)
		if x and (x - barrel.x) ^ 2 + (y - barrel.y) ^ 2 <= r * r then n = n + 1 end
	end
	return n
end

local function arm(state, barrel, delay)
	if barrel.armed then return end
	barrel.armed = true
	state.blasts[#state.blasts + 1] = { barrel = barrel, delay = delay }
end

--- Une balle va de (x0, y0) à (x1, y1) (sewer_gun.onTravel).
function carnage.shot(x0, y0, x1, y1)
	local owner = current
	local state = owner and owner.sewerCarnage
	if not state then return end
	local cfg = carnage.cfg
	local vx, vy = x1 - x0, y1 - y0
	local length = vx * vx + vy * vy
	if length == 0 then return end
	local px, py = owner:getPlayerPos()
	if not px then return end
	for _, barrel in ipairs(state.barrels) do
		local t = math.max(0, math.min(1, ((barrel.x - x0) * vx + (barrel.y - y0) * vy) / length))
		local dx, dy = x0 + vx * t - barrel.x, y0 + vy * t - barrel.y
		if not barrel.armed and dx * dx + dy * dy <= cfg.hitRadius ^ 2
			and (barrel.x - px) ^ 2 + (barrel.y - py) ^ 2 <= cfg.range ^ 2 then
			barrel.hits, barrel.flash = barrel.hits + 1, 0.08
			if barrel.hits >= cfg.forced or barrel.hits >= cfg.hits and crowd(owner, barrel) >= cfg.group then
				arm(state, barrel, 0)
			end
		end
	end
end

local function blast(owner, state, barrel)
	local cfg = carnage.cfg
	for i, other in ipairs(state.barrels) do
		if other == barrel then table.remove(state.barrels, i) break end
	end
	cutscene:addPlayedCutsceneID(carnage.DONE .. barrel.id)
	for _, other in ipairs(state.barrels) do
		if (other.x - barrel.x) ^ 2 + (other.y - barrel.y) ^ 2 <= cfg.radius ^ 2 then
			arm(state, other, cfg.chainDelay)
		end
	end
	local gibbed = 0
	death_effects.explode({ x = barrel.x, y = barrel.y }, {
		damage = cfg.damage, minDamage = cfg.minDamage, radius = cfg.radius,
		noiseRadius = cfg.noiseRadius,
		-- Les infectés seuls : ni Sean, ni Steve, ni un civil, ni le boss.
		damageFor = function(target)
			if not target.ACTOR then return nil end
			if target == getPlayerActor() or target.PLAYER then return false end
			local z = zombieOf(owner, target)
			if not z or z.boss then return false end
			return cfg.damage
		end,
		onVictim = function(target)
			death_effects.markVictim(owner.deathEffects, target, 0)
			local x, y = horde_ai.canonicalPlayerPos(target)
			if x and gibbed < cfg.gibVictims and carnage.gibs(target, x, y, barrel.x, barrel.y, 2, 4) then
				gibbed = gibbed + 1
			end
		end,
	})
	for i = 1, 6 do
		local angle = i * math.pi / 3
		bleed(state, barrel.x + 30 * math.cos(angle), barrel.y + 30 * math.sin(angle), barrel.x, barrel.y, 1)
	end
end

local function burn(owner, state, dt)
	for _, entry in ipairs(state.blasts) do entry.delay = entry.delay - dt end
	-- Un seul par image.
	for i, entry in ipairs(state.blasts) do
		if entry.delay <= 0 then
			table.remove(state.blasts, i)
			blast(owner, state, entry.barrel)
			return
		end
	end
end

-- --- La horde ----------------------------------------------------------------

sewer_horde.listen(function(event, info, owner)
	local state = owner.sewerCarnage
	if event ~= 'kill' or not state or not info.x then return end
	local px, py = owner:getPlayerPos()
	if not px then return end
	state.kills = state.kills + 1
	local npc = info.actor
	bleed(state, info.x, info.y, px, py, state.kills % 3 == 0 and 3 or 2, npc)
	if npc and state.kills % carnage.cfg.gibEvery == 0 then carnage.gibs(npc, info.x, info.y, px, py, 1, 2) end
	-- Sous adrénaline, le corps reste dessiné hors du cône de vue (voir rage_view.lua).
	if npc and owner.sewers and owner.sewers.rage and npc.setLOSOverride and not npc:getLOSOverride() then
		npc:setLOSOverride(true)
		npc:increaseRenderAlpha()
		npc:enterVisibilityRange()
	end
end)

-- --- Dessin ------------------------------------------------------------------

local function sprite(g, name, x, y, scale, r, gr, b)
	local quad = quadLoader and quadLoader.allQuads and quadLoader.allQuads[name]
	if not (quad and quad.texture and quad.quad) then
		g.setColor(r, gr * 0.6, b * 0.6, 255)
		g.circle('fill', x, y, 6 * scale)
		return
	end
	g.setColor(r, gr, b, 255)
	g.draw(quad.texture, quad.quad, x - quad.w * scale / 2, y - quad.h * scale / 2, 0, scale, scale)
end

function carnage.draw()
	local state = current and current.sewerCarnage
	if not state then return end
	local g = love.graphics
	for _, b in ipairs(state.barrels) do
		g.setColor(0, 0, 0, 90)
		g.circle('fill', b.x + 3, b.y + 3, 12)
		-- Rouge : il se distingue des fûts du décor. Blanc un instant quand il est touché.
		local hit = b.flash > 0
		sprite(g, 'Barrel_top_1', b.x, b.y, 1.5, 255, hit and 230 or 80, hit and 200 or 60)
		sprite(g, 'lab_gas_cylinder_1_2', b.x + 10, b.y - 8, 1, 255, 255, 255)
		if b.hits > 0 then
			g.setColor(255, 140, 40, 90 + 60 * math.sin(state.time * (6 + b.hits / 2)))
			g.circle('line', b.x, b.y, 15)
		end
	end
	g.setColor(255, 255, 255, 255)
end

local function attach()
	renderObject = renderObject or { draw = function()
		if carnage.drawFailed then return end
		local ok, err = pcall(carnage.draw)
		if not ok then
			carnage.drawFailed = true
			dlog('dessin impossible : ' .. tostring(err))
		end
	end }
	local base = tonumber(game and game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	priorityRenderer:add(renderObject, base - 0.5) -- sans effet s'il y est déjà
	attached = true
end

-- --- Cycle -------------------------------------------------------------------

local function step(owner, state, dt)
	state.time = state.time + dt
	attach()
	if cutscene.state:getCutscene() then return end
	for _, b in ipairs(state.barrels) do b.flash = math.max(0, b.flash - dt) end
	burn(owner, state, dt)
	pour(state)
end

--- Une image de jeu. Une panne abandonne le carnage, sans toucher à la partie.
function carnage.update(owner, dt)
	if not antidote.isMap(owner.currentMapID) then return end
	current = owner
	sewer_gun.onTravel = carnage.shot
	local ok, err = pcall(function()
		owner.sewerCarnage = owner.sewerCarnage or newState()
		if not owner.sewerCarnage.failed then step(owner, owner.sewerCarnage, dt) end
	end)
	if not ok then
		if owner.sewerCarnage then owner.sewerCarnage = { failed = true, barrels = {}, blasts = {}, queue = {}, kills = 0, time = 0 } end
		dlog('ERREUR, abandonné : ' .. tostring(err))
	end
end

--- En quittant la carte : flaques, fûts et dessin retirés.
function carnage.stop(owner)
	owner.sewerCarnage = nil
	current, sewer_gun.onTravel = nil, nil
	for _, splat in pairs(splats) do pcall(splat.remove, splat) end
	splats, oldest = {}, 1
	if attached then
		attached = false
		pcall(priorityRenderer.remove, priorityRenderer, renderObject)
	end
end

return carnage
