-- DEAD SIGNAL — le festin : des infectés penchés sur un corps.
--
-- Ce module PLACE les scènes ; le dessin reste à scripts/zombie_anim.lua, qui fait manger
-- tout zombie calme, immobile, près d'un mort.
--
--   - cartes du mod (QUARANTAINE, ANTIDOTE) : au début d'une partie neuve, quelques corps du
--     décor reçoivent 1 à 4 infectés endormis, tournés vers lui ;
--   - partout : quand un corps tombe, les infectés calmes du voisinage viennent le manger ;
--   - pendant le repas : mare, torse ouvert, lambeaux (scripts/feast_art.lua), flaques
--     rouges et vertes (plafonnées), des morceaux, la mastication. « Gore » réduit : une petite
--     mare et moins de flaques, rien d'ouvert ni d'arraché.
--
-- Absorbés, les mangeurs voient moins loin (controller:updateSight lit z.feasting) : on peut
-- approcher sans bruit. Rien n'est sauvegardé par le mod ; l'état vit dans owner.feast.
local antidote = require('scripts/antidote')
local config = require('scripts/config')
local view_cull = require('scripts/view_cull')
local feast_art = require('scripts/feast_art')
local global_mode = require('scripts/global_mode')
local horde_ai = require('scripts/horde_ai')
local log = require('scripts/log')
local pixels = require('scripts/pixels')
local settings = require('scripts/settings')
local spread = require('scripts/spread')
local zombie_anim = require('scripts/zombie_anim')

local feast = {}

feast.cfg = {
	delay = 1.5,            -- s après le début du mode : les scènes sont posées
	scenes = 6,             -- scènes au plus sur une carte du mod
	group = { 1, 4 },       -- mangeurs par corps
	total = 14,             -- infectés posés au plus, toutes scènes
	apart = 380,            -- px entre deux scènes
	unseen = 300,           -- px du joueur : jamais sous ses yeux
	ring = 19,              -- px du corps : la tête arrive dedans
	lure = 240,             -- px : d'aussi loin un infecté calme vient à un corps tombé
	wait = 2,               -- s avant que le premier s'approche
	walk = 14,              -- s pour arriver, sinon il renonce
	fresh = 60,             -- s pendant lesquelles un corps attire
	view = { range = 170, touch = 34, halfFov = math.rad(55) }, -- vue d'un mangeur
	chew = { 0.55, 1.2 },   -- s entre deux bouchées d'une scène
	splat = 2.2,            -- s entre deux flaques
	splats = 7,             -- flaques au plus par corps
	allSplats = 60,         -- et au plus en tout ; les plus anciennes s'effacent
	chunk = 6,              -- s entre deux morceaux
	chunks = 3,             -- morceaux au plus par corps
	swell = 30,             -- s de repas pour que la mare ait sa taille
	served = 24,            -- repas gardés à l'écran au plus
}
-- décor 20, morts 20.2, jambes 20.3, torses 45 : la mare sous le corps, la plaie dessus
feast.DEPTH = { under = 19.9, over = 20.25 }
feast.SOUNDS = { 'ds_feast_1', 'ds_feast_2', 'ds_feast_3' }
feast.random = math.random -- essais : tirage imposé

local EATERS = { normal = true, sprinter = true, soldier = true, tank = true }

local function alive(npc)
	return not (npc.dead == true or npc.unconscious == true or npc.IN_DEATH_QUEUE == true
		or npc._isValid == false)
end

local function between(range)
	return range[1] + feast.random() * (range[2] - range[1])
end

local function stateOf(owner)
	local state = owner.feast
	if not state or state.world ~= owner.currentWorldObj then
		state = { world = owner.currentWorldObj, clock = 0, timer = 0, meals = {}, splats = {},
			placed = false, seen = setmetatable({}, { __mode = 'k' }) }
		owner.feast = state
	end
	return state
end

local function modMap(owner)
	if antidote.isMap(owner.currentMapID) then return owner.features.zombie == true end
	-- Festin des infectés sur les DEUX maps QUARANTAINE (config.isQuarantineMap).
	return config.isQuarantineMap(owner.currentMapID)
		and (owner.features.zombie or owner.features.waves) == true
end

--- Place libre autour du corps : praticable et sans mur entre elle et lui.
local function spotNear(x, y, angle)
	local sx, sy = x + math.cos(angle) * feast.cfg.ring, y + math.sin(angle) * feast.cfg.ring
	if not global_mode.isWalkable(sx, sy) or not zombie_anim.clearLine(x, y, sx, sy) then return nil end
	return sx, sy
end

--- Corps du décor retenus pour une scène : loin du joueur et les uns des autres.
function feast.bodies(world, px, py)
	local cfg, list = feast.cfg, {}
	for i, object in ipairs(world and world.objects or {}) do
		if i % 200 == 0 then spread.pause() end
		if object.class == 'map_decor' and tostring(object.quad):find('_death_%d+_%d+$')
			and object.getCenter then
			local x, y = object:getCenter()
			list[#list + 1] = { x = x, y = y, d = (x - px) ^ 2 + (y - py) ^ 2 }
		end
	end
	-- les plus proches d'abord : la première se rencontre tôt
	table.sort(list, function(a, b) return a.d < b.d end)
	local out = {}
	for _, body in ipairs(list) do
		local far = body.d >= cfg.unseen ^ 2
		for _, other in ipairs(out) do
			far = far and (other.x - body.x) ^ 2 + (other.y - body.y) ^ 2 >= cfg.apart ^ 2
		end
		if far then out[#out + 1] = body end
	end
	return out
end

local function place(owner, state, px, py)
	local cfg = feast.cfg
	local total, scenes = 0, 0
	for _, body in ipairs(feast.bodies(owner.currentWorldObj, px, py)) do
		if scenes >= cfg.scenes or total >= cfg.total then break end
		local wanted = math.floor(between({ cfg.group[1], cfg.group[2] + 0.999 }))
		wanted = math.min(wanted, cfg.total - total)
		-- il a pu avancer pendant le calcul : rien n'apparaît sous ses yeux
		local nx, ny = owner:getPlayerPos()
		if nx and (body.x - nx) ^ 2 + (body.y - ny) ^ 2 < cfg.unseen ^ 2 then wanted = 0 end
		local start, count = feast.random() * 2 * math.pi, 0
		for i = 0, 7 do
			if count >= wanted then break end
			-- à parts égales autour du corps ; un mur : on essaie à côté
			local angle = start + i * 2 * math.pi / wanted + math.floor(i / wanted) * 0.5
			local sx, sy = spotNear(body.x, body.y, angle)
			if sx then
				local entry = owner:spawnZombieAt('normal', sx, sy, { dormant = true,
					angle = math.deg(angle + math.pi) % 360 })
				if not entry then break end
				entry.meal = { x = body.x, y = body.y, sx = sx, sy = sy, there = true }
				count = count + 1
				spread.pause() -- un ou deux par image : tous d'un coup figeaient le jeu
			end
		end
		if count > 0 then
			scenes, total = scenes + 1, total + count
			state.meals[#state.meals + 1] = { x = body.x, y = body.y, born = 0, placed = true,
				splats = 0, chunks = 0, eaten = cfg.swell / 2 } -- ils sont là depuis un moment
		end
	end
	log.write('[festin] ' .. total .. ' infecte(s) sur ' .. scenes .. ' corps')
end

local function free(owner, z)
	local npc = z.actor
	return npc and not z.meal and EATERS[z.category] and owner:isDormantZombie(z) and alive(npc)
		and not (z.held or z.besieger or z.fallen or z.boss or z.elder or npc.__dsBoss or npc.__dsMaim)
end

--- Attire vers ce corps les infectés calmes du voisinage.
local function lure(owner, meal)
	local cfg = feast.cfg
	local wanted = math.floor(between({ cfg.group[1], cfg.group[2] + 0.999 }))
	local near = {}
	for _, z in ipairs(owner.zombies) do
		if free(owner, z) and z.snubbed ~= meal.x .. ':' .. meal.y then
			local x, y = horde_ai.canonicalPlayerPos(z.actor)
			local d = x and (x - meal.x) ^ 2 + (y - meal.y) ^ 2
			if d and d <= cfg.lure ^ 2 and zombie_anim.clearLine(x, y, meal.x, meal.y) then
				near[#near + 1] = { z = z, d = d, angle = math.atan2(y - meal.y, x - meal.x) }
			end
		end
	end
	table.sort(near, function(a, b) return a.d < b.d end)
	local taken = {}
	for _, c in ipairs(near) do
		if #taken >= wanted then break end
		local angle = c.angle
		for _, other in ipairs(taken) do -- jamais l'un sur l'autre
			if math.abs((angle - other + math.pi) % (2 * math.pi) - math.pi) < 1.1 then angle = other + 1.4 end
		end
		local sx, sy = spotNear(meal.x, meal.y, angle)
		if sx then
			taken[#taken + 1] = angle
			c.z.meal = { x = meal.x, y = meal.y, sx = sx, sy = sy, left = cfg.walk }
		end
	end
end

--- Mène un infecté à sa place, puis note qu'il mange (z.feasting).
local function feed(owner, z, elapsed)
	local meal, npc = z.meal, z.actor
	if not meal or not npc then z.feasting = nil return end
	-- réveillé ou mort : le repas est fini pour lui
	if not owner:isDormantZombie(z) or not alive(npc) then
		z.meal, z.feasting = nil, nil
		return
	end
	local st = zombie_anim.stateOf(npc)
	z.feasting = st and st.feast and true or nil
	if meal.there then return end
	local x, y = horde_ai.canonicalPlayerPos(npc)
	if not x then return end
	if (x - meal.sx) ^ 2 + (y - meal.sy) ^ 2 <= 100 then
		meal.there = true
		return
	end
	meal.left = meal.left - elapsed
	if meal.left <= 0 then -- porte, obstacle : il n'y retourne pas
		z.meal, z.snubbed = nil, meal.x .. ':' .. meal.y
		return
	end
	if z.senses and npc.__dsDormant then horde_ai.glueAttend(npc) end
	if z.dormant and npc.setCanUsePath then npc:setCanUsePath(true) end
	horde_ai.glueSetDestCached(npc, meal.sx, meal.sy, true)
end

local function splat(state, meal)
	local zombie_types = require('scripts/zombie_types')
	local green = zombie_types.bloodRegistered and feast.random() < 0.5
	local object = objects.create('blood_splatter')
	object:setDepth(15)
	object:setType(green and zombie_types.poolType() or 'death_1_blood')
	if object.setAngle then object:setAngle(feast.random() * 2 * math.pi) end
	object:setPos(meal.x + between({ -13, 13 }), meal.y + between({ -13, 13 }))
	object:assignID()
	object:onPlacedIntoMap()
	object.canSave = false -- jamais dans une sauvegarde
	state.splats[#state.splats + 1] = object
	if #state.splats > feast.cfg.allSplats then
		local old = table.remove(state.splats, 1)
		pcall(old.remove, old)
	end
end

--- Sang, morceaux et mastication d'un corps où l'on mange.
local function chew(owner, state, meal, eaters, elapsed)
	local cfg = feast.cfg
	local npc = eaters[1 + math.floor(feast.random() * #eaters) % #eaters]
	meal.bite = (meal.bite or 0) - elapsed
	if meal.bite <= 0 then
		meal.bite = between(cfg.chew)
		local audio = require('scripts/audio_director')
		audio.playAt(feast.SOUNDS[1 + math.floor(feast.random() * 3) % 3], npc)
	end
	meal.wet = (meal.wet or 0) - elapsed
	if meal.wet <= 0 and meal.splats < cfg.splats * settings.scale('blood') and not state.bloodFailed then
		meal.wet, meal.splats = cfg.splat, meal.splats + 1
		local ok, err = pcall(splat, state, meal)
		if not ok then
			state.bloodFailed = true
			log.write('[festin] sang : ' .. tostring(err))
		end
	end
	meal.tear = (meal.tear or cfg.chunk / 2) - elapsed
	if meal.tear <= 0 and meal.chunks < cfg.chunks then
		meal.tear, meal.chunks = cfg.chunk, meal.chunks + 1
		local x, y = horde_ai.canonicalPlayerPos(npc)
		-- débris du jeu ; rien en « Gore » réduit
		if x then
			pcall(function()
				require('scripts/sewer_carnage').gibs(npc, meal.x, meal.y, x, y, 1, 1)
			end)
		end
	end
end

local images

local function loadImages()
	local out = {}
	for name, piece in pairs(feast_art.paint()) do
		local image = love.graphics.newImage(pixels.toData(love, piece.w, piece.h, piece.bytes))
		image:setFilter('nearest', 'nearest')
		out[name] = image
	end
	return out
end

local surface = {
	image = function(name, x, y, angle, scale)
		local image = images[name]
		love.graphics.setColor(255, 255, 255, 255)
		love.graphics.draw(image, math.floor(x), math.floor(y), angle or 0, scale or 1, scale or 1,
			image:getWidth() / 2, image:getHeight() / 2)
	end,
	rect = function(color, x, y, w, h)
		love.graphics.setColor(color[1], color[2], color[3], 255)
		love.graphics.rectangle('fill', x, y, w, h)
	end,
}

--- Ce qu'il faut pour dessiner un repas à l'instant : où en est chaque mangeur.
function feast.scene(meal, gore)
	local scene = meal.scene
	if not scene then
		scene = { x = meal.x, y = meal.y, angle = (meal.x * 0.37 + meal.y * 0.91) % (2 * math.pi),
			eaters = {} }
		meal.scene = scene
	end
	scene.gore, scene.grow = gore, math.min(1, (meal.eaten or 0) / feast.cfg.swell)
	scene.time = zombie_anim.time()
	local eaters = scene.eaters
	for i = #eaters, 1, -1 do eaters[i] = nil end
	for _, npc in ipairs(meal.mouths or {}) do
		local frame, rot = zombie_anim.feastFrame(npc)
		local x, y = horde_ai.canonicalPlayerPos(npc)
		if frame and x then
			eaters[#eaters + 1] = { x = x, y = y, rot = rot, frame = frame }
		end
	end
	return scene
end

local function draw(owner, layer)
	local state = owner.feast
	if not state or state.world ~= owner.currentWorldObj or #state.meals == 0 then return end
	images = images or loadImages()
	local g = love.graphics
	local shader = g.getShader and g.getShader()
	if shader then g.setShader() end
	local gore = settings.scale('amputations') > 0
	local x0, y0, x1, y1 = view_cull.rect(128)
	for _, meal in ipairs(state.meals) do
		if meal.eaten and meal.x > x0 and meal.x < x1 and meal.y > y0 and meal.y < y1 then
			feast_art[layer](surface, feast.scene(meal, gore))
		end
	end
	if shader then g.setShader(shader) end
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

--- Pose les deux couches du repas (world:reset peut vider le priorityRenderer).
local function attach(owner, state)
	if state.drawFailed or not (priorityRenderer and priorityRenderer.add) then return end
	state.drawers = state.drawers or {}
	for layer, depth in pairs(feast.DEPTH) do
		local drawer = state.drawers[layer] or { draw = function()
			if state.drawFailed or owner.feast ~= state then return end
			local ok, err = pcall(draw, owner, layer)
			if not ok then
				state.drawFailed = true
				log.write('[festin] dessin abandonne : ' .. tostring(err))
			end
		end }
		state.drawers[layer] = drawer
		local map = priorityRenderer.activeRenderMap
		if type(map) ~= 'table' or map[drawer] == nil then
			pcall(priorityRenderer.add, priorityRenderer, drawer, depth)
		end
	end
end

--- Un pas de la mise en place.
local function advance(state)
	if state.placing and spread.step(state.placing) then state.placing = nil end
end

local function step(owner, state, elapsed)
	local cfg = feast.cfg
	local px, py = owner:getPlayerPos()
	if not state.placed and state.clock >= cfg.delay and px then
		state.placed = true
		-- une partie reprise garde ses infectés : on n'en ajoute pas à chaque chargement
		if modMap(owner) and not owner.resumed then
			state.placing = spread.new(function() place(owner, state, px, py) end)
			advance(state)
		end
	end
	for _, body in ipairs(owner.trip and owner.trip.corpses or {}) do
		if not state.seen[body] then
			state.seen[body] = true
			state.meals[#state.meals + 1] = { x = body.x, y = body.y, born = state.clock,
				splats = 0, chunks = 0 }
		end
	end
	for _, z in ipairs(owner.zombies) do
		if z.meal then feed(owner, z, elapsed) else z.feasting = nil end
	end
	local lured = false
	for i = #state.meals, 1, -1 do
		local meal = state.meals[i]
		local eaters, coming = {}, false
		for _, z in ipairs(owner.zombies) do
			if z.meal and z.meal.x == meal.x and z.meal.y == meal.y then
				coming = true
				if z.feasting then eaters[#eaters + 1] = z.actor end
			end
		end
		meal.mouths = eaters
		if #eaters > 0 then
			meal.eaten = (meal.eaten or 0) + elapsed
			chew(owner, state, meal, eaters, elapsed)
		elseif not coming and not meal.placed then
			local age = state.clock - meal.born
			if age > cfg.fresh then
				if not meal.eaten then table.remove(state.meals, i) end -- entamé : les restes demeurent
			elseif age >= cfg.wait and not lured then
				lured = true -- un corps par pas : les rayons coûtent
				lure(owner, meal)
			end
		end
	end
	local served = 0
	for i = #state.meals, 1, -1 do
		if state.meals[i].eaten then
			served = served + 1
			if served > cfg.served then table.remove(state.meals, i) end
		end
	end
end

--- @param owner le contrôleur ; dt secondes de jeu, 0 en pause
function feast.update(owner, dt)
	if not dt or dt <= 0 or not owner.zombies or not owner.currentWorldObj then return end
	if not (owner.features and (owner.features.zombie or owner.features.waves)) then return end
	local state = stateOf(owner)
	attach(owner, state)
	if state.failed then return end
	state.clock, state.timer = state.clock + dt, state.timer + dt
	local ok, err = pcall(advance, state)
	if ok then
		if state.timer < 0.25 then return end
		local elapsed = state.timer
		state.timer = 0
		ok, err = pcall(step, owner, state, elapsed)
	end
	if not ok then
		state.failed = true
		log.write('[festin] ERREUR, abandon pour cette partie : ' .. tostring(err))
	end
end

return feast
