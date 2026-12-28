-- DEAD SIGNAL — mutator « Mini-carte » : radar rond réduit à l'essentiel, en haut à gauche.
-- Aucun voile : les murs en clair, cernés de sombre, qui s'effacent vers le bord ; les ennemis
-- en points rouges unis, le joueur en point vert. Hors de portée : un point par direction, plus
-- gros quand ils sont nombreux ; la base en carré creux quand on en est loin. Planche retenue :
-- tools/minimap_designs_b2.py, variante 3. La vue suit le joueur (config.minimap.radius).
--
-- Coût : les murs sont peints UNE fois dans une image (un pixel par tuile), refaite
-- seulement si leur nombre change ; elle est posée sur un disque (mesh) dont seules les
-- coordonnées de texture changent quand le joueur bouge. Ennemis, boss et base sont
-- relevés dix fois par seconde. Par image : neuf dessins de disque et une forme par point.
--
-- API du jeu, prouvée dans _reference/api_dump :
--   game/world/world.lua : getFloorTileGrid, getNPCs ;
--   game/tilegrid/floor_tilegrid.lua:143 getWallIndexes (liste des cases à mur) ;
--   engine/tilegrid.lua : getSize, getTileSize, getTileIndex (rang = gy * largeur + gx) ;
--   engine/extralove.lua : SEUL setColor est ramené en 0-255. ImageData:setPixel et les
--     sommets d'un mesh restent ceux de LÖVE 11, en 0-1.
-- La couche n'est pas teintée par ui_tint : les points doivent rester rouges.
local minimap = {}

local config = require('scripts/config')
local log = require('scripts/log')
local antidote = require('scripts/antidote')
local global_mode = require('scripts/global_mode')
local hud_overlay = require('scripts/hud_overlay')
local boss = require('scripts/boss')
local turrets = require('scripts/turrets')

minimap.LAYER_PRIORITY = hud_overlay.LAYER_PRIORITY + 2 -- sous la carte d'ensemble (guide_hud)
minimap.ENEMY_PERIOD = 0.1 -- s
minimap.WALL_PERIOD = 1    -- s
minimap.COLORS = {
	enemy = { 232, 52, 44 }, core = { 255, 226, 205 }, text = { 216, 212, 201 },
	wall = { 216, 212, 201, 150 }, player = { 128, 214, 140 }, -- hud_overlay.COLORS.accent
	outline = { 8, 8, 10 },
}
minimap.SEGMENTS = 48
minimap.WALL_SOLID = 0.6     -- part du rayon avant que les murs ne s'effacent
minimap.OUTLINE_ALPHA = 110  -- contour sombre des murs, seul appui sur fond clair
-- Posé par scripts/far_days.lua : { attacks, objective = { x, y } }. Seul l'objectif est montré.
minimap.marks = nil

local state -- { world, image, width, height, tile, count, enemies, bosses, turrets, seen, ... }
local layer

local function settings()
	return config.minimap or {}
end

--- Les murs de la carte en cases { x, y } (à partir de 0), depuis la liste du jeu.
-- @param indexes cases à mur ; stride = largeur interne de la grille
function minimap.wallCells(indexes, stride, width, height)
	local cells = {}
	for i = 1, #indexes do
		local index = indexes[i]
		local x = index % stride
		local y = (index - x) / stride
		x, y = x - 1, y - 1
		if x >= 0 and y >= 0 and x < width and y < height then
			cells[#cells + 1] = { x, y }
		end
	end
	return cells
end

--- Un point rouge : combattant (ou zombie converti) en vie, éveillé ou non, jamais un allié.
function minimap.isEnemy(npc, player, playerBit)
	if not npc or npc == player then return false end
	if not (npc.FIGHTER or global_mode.isConverted(npc)) then return false end
	if global_mode.isAlly(npc, playerBit) or antidote.isProtected(npc) then return false end
	if npc.isDead and npc:isDead() then return false end
	if npc.isUnconscious and npc:isUnconscious() then return false end
	return true
end

--- @return positions { x1, y1, x2, y2, ... } des ennemis, réutilise `out`
function minimap.enemies(world, player, playerBit, out)
	out = out or {}
	local n = 0
	for _, npc in ipairs(world.getNPCs and world:getNPCs() or {}) do
		local ok, enemy = pcall(minimap.isEnemy, npc, player, playerBit)
		if ok and enemy and not npc.__dsBoss then -- les boss ont leur symbole
			local okPos, x, y = pcall(npc.getCenter, npc)
			if okPos and x then
				out[n + 1], out[n + 2] = x, y
				n = n + 2
			end
		end
	end
	for i = #out, n + 1, -1 do out[i] = nil end
	return out
end

--- Cadre à l'écran : { x, y, side }.
function minimap.box(screenHeight)
	local cfg = settings()
	local margin = math.floor(screenHeight * (cfg.margin or 0.025))
	return { x = margin, y = margin, side = math.floor(screenHeight * (cfg.size or 0.22)) }
end

local function release(object)
	if object and object.release then pcall(object.release, object) end
end

--- Image des murs, bordée d'un pixel vide : le mesh « clamp » ne bave pas hors de la carte.
local function buildWalls(world)
	local grid = world:getFloorTileGrid()
	local indexes = grid:getWallIndexes()
	if state.image and state.count == #indexes then return end
	local width, height = grid:getSize()
	local stride = grid:getTileIndex(0, 1) - grid:getTileIndex(0, 0)
	local data = love.image.newImageData(width + 2, height + 2)
	local c = minimap.COLORS.wall
	local r, g, b, a = c[1] / 255, c[2] / 255, c[3] / 255, c[4] / 255
	for _, cell in ipairs(minimap.wallCells(indexes, stride, width, height)) do
		data:setPixel(cell[1] + 1, cell[2] + 1, r, g, b, a) -- 0-1
	end
	release(state.image)
	state.image = love.graphics.newImage(data)
	state.image:setFilter('nearest', 'nearest')
	state.width, state.height = width + 2, height + 2
	state.count = #indexes
	state.tile = grid:getTileSize()
	state.textured = nil
end

--- Disque unité : centre, anneau plein à `solid`, anneau transparent au bord.
-- @return sommets { x, y, u, v, r, g, b, a } (0-1) et indices des triangles
function minimap.disc(segments, solid)
	local vertices = { { 0, 0, 0, 0, 1, 1, 1, 1 } }
	for i = 0, segments - 1 do
		local a = i * 2 * math.pi / segments
		local x, y = math.cos(a), math.sin(a)
		vertices[2 + i] = { x * solid, y * solid, 0, 0, 1, 1, 1, 1 }
		vertices[2 + segments + i] = { x, y, 0, 0, 1, 1, 1, 0 }
	end
	local map, n = {}, 0
	local function triangle(a, b, c)
		map[n + 1], map[n + 2], map[n + 3] = a, b, c
		n = n + 3
	end
	for i = 0, segments - 1 do
		local j = (i + 1) % segments
		local a, b = 2 + i, 2 + j
		triangle(1, a, b)
		triangle(a, a + segments, b + segments)
		triangle(a, b + segments, b)
	end
	return vertices, map
end

local function newDisc(g, radius, solid)
	local vertices, map = minimap.disc(minimap.SEGMENTS, solid)
	for _, v in ipairs(vertices) do v[1], v[2] = v[1] * radius, v[2] * radius end
	local mesh = g.newMesh(vertices, 'triangles', 'stream')
	mesh:setVertexMap(map)
	return mesh, vertices
end

local function releaseMeshes()
	release(state.walls)
	state.walls, state.side = nil, nil
end

--- Disque à la taille de l'écran ; texture recalée quand le joueur bouge.
local function updateDisc(g, side, px, py, radius)
	if state.side ~= side then
		releaseMeshes()
		state.walls, state.vertices = newDisc(g, side / 2, minimap.WALL_SOLID)
		state.side, state.textured, state.px = side, nil, nil
	end
	if state.textured ~= state.image then
		state.walls:setTexture(state.image)
		state.textured, state.px = state.image, nil
	end
	if state.px == px and state.py == py then return end
	state.px, state.py = px, py
	local tile, half = state.tile, side / 2
	for _, v in ipairs(state.vertices) do
		v[3] = (px / tile + v[1] / half * radius + 1) / state.width
		v[4] = (py / tile + v[2] / half * radius + 1) / state.height
	end
	state.walls:setVertices(state.vertices)
end

local function visible()
	if not state or love.timer.getTime() - state.seen > hud_overlay.STALE_AFTER then return false end
	if game.hudHidden then return false end
	if cutscene and cutscene.state and cutscene.state:getCutscene() then return false end
	-- La boîte de dialogue (radio comprise) occupe le même coin : la carte s'efface.
	if dialogueHandler and (dialogueHandler.currentMobileIndex ~= nil
		or dialogueHandler.isActive and dialogueHandler:isActive()) then return false end
	return true
end

--- Position à l'écran, relative au centre, d'un écart en px d'écran : à sa place s'il est à
-- portée (`inside`), sinon ramenée au rayon `rim`.
-- @return x, y, à portée
function minimap.place(dx, dy, inside, rim)
	local far = math.sqrt(dx * dx + dy * dy)
	if far <= inside then return dx, dy, true end
	return dx * rim / far, dy * rim / far, false
end

--- Rayon (à 1080p) du point d'une direction hors de portée : peu, beaucoup, masse.
function minimap.rimRadius(count)
	if count <= 0 then return 0 end
	if count < 5 then return 2.5 end
	if count < 15 then return 3.5 end
	return 5.5
end

--- Huitième de tour (0 = est, sens horaire à l'écran) d'un écart.
function minimap.sector(dx, dy)
	return math.floor(math.atan2(dy, dx) / (math.pi / 4) + 0.5) % 8
end

local function color(g, c, a) g.setColor(c[1], c[2], c[3], a or 255) end

local function dot(g, c, x, y, r)
	color(g, c)
	g.circle('fill', x, y, r, 12)
end

local function diamond(g, mode, x, y, r)
	g.polygon(mode, x, y - r, x + r, y, x, y + r, x - r, y)
end

--- La base : un carré creux, montré seulement quand elle est hors de portée.
local function baseIcon(g, x, y, u)
	local c = minimap.COLORS
	color(g, c.outline)
	g.setLineWidth(4 * u)
	g.rectangle('line', x - 4 * u, y - 4 * u, 8 * u, 8 * u)
	color(g, c.text)
	g.setLineWidth(2 * u)
	g.rectangle('line', x - 4 * u, y - 4 * u, 8 * u, 8 * u)
end

--- De près : un trait clair par porte de la grande enceinte, et l'émetteur en point cerclé.
local function baseDetail(g, b, at, u)
	local c = minimap.COLORS
	for _, s in ipairs(b.segments or {}) do
		if s.door and s.layer == b.half and s.hp > 0 then
			local x, y, near = at(s.x, s.y)
			if near then
				local w, h = 6 * u, 2 * u
				if s.axis == 'y' then w, h = h, w end
				color(g, c.outline)
				g.rectangle('fill', x - w / 2 - u, y - h / 2 - u, w + 2 * u, h + 2 * u)
				color(g, c.text)
				g.rectangle('fill', x - w / 2, y - h / 2, w, h)
			end
		end
	end
	local e = b.emitter
	if not e or e.hp <= 0 then return end
	local x, y, near = at(e.x, e.y)
	if not near then return end
	color(g, c.outline)
	g.circle('fill', x, y, 5 * u, 12)
	color(g, e.hp < e.max * 0.5 and c.enemy or c.text)
	g.setLineWidth(1.5 * u)
	g.circle('line', x, y, 4 * u, 12)
	g.circle('fill', x, y, 1.5 * u, 8)
end

--- L'objectif : un losange vert creux.
local function objectiveIcon(g, x, y, u)
	local c = minimap.COLORS
	color(g, c.outline)
	g.setLineWidth(5 * u)
	diamond(g, 'line', x, y, 7 * u)
	color(g, c.player)
	g.setLineWidth(2 * u)
	diamond(g, 'line', x, y, 7 * u)
end

--- Le seul gros losange rouge, bordé de clair.
local function bossIcon(g, x, y, u)
	local c = minimap.COLORS
	color(g, c.outline)
	diamond(g, 'fill', x, y, 11 * u)
	color(g, c.text)
	diamond(g, 'fill', x, y, 9 * u)
	color(g, c.enemy)
	diamond(g, 'fill', x, y, 8 * u)
	color(g, c.core)
	g.rectangle('fill', x - u, y - u, 2 * u, 2 * u)
end

local OUTLINE = { { -1, -1 }, { 0, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 } }

local function draw()
	if not (visible() and state.image) then
		hud_overlay.leftInset = nil
		return
	end
	local player = getPlayerActor and getPlayerActor() or nil
	if not player then return end
	local px, py = player:getCenter()
	local g, colors = love.graphics, minimap.COLORS
	local box = minimap.box(g.getHeight())
	local u = box.side / 237 -- 1 à 1080p, la taille de la planche
	local half = box.side / 2
	local radius = settings().radius or 45
	local scale = half / radius / state.tile -- px écran par px monde
	local cx, cy = box.x + half, box.y + half
	local inside = half - 5 * u
	local function at(wx, wy)
		local x, y, near = minimap.place((wx - px) * scale, (wy - py) * scale, inside, half)
		return cx + x, cy + y, near
	end

	if g.setBlendMode then g.setBlendMode('alpha', 'alphamultiply') end
	local width = g.getLineWidth()
	updateDisc(g, box.side, px, py, radius)
	local shade = math.max(1, math.floor(u + 0.5))
	color(g, { 0, 0, 0 }, minimap.OUTLINE_ALPHA)
	for _, o in ipairs(OUTLINE) do g.draw(state.walls, cx + o[1] * shade, cy + o[2] * shade) end
	g.setColor(255, 255, 255, 255)
	g.draw(state.walls, cx, cy)

	local counts = state.counts
	for i = 0, 7 do counts[i] = 0 end
	local enemies = state.enemies
	for i = 1, #enemies, 2 do
		local x, y, near = at(enemies[i], enemies[i + 1])
		if near then
			dot(g, colors.enemy, x, y, 3 * u)
		else
			local sector = minimap.sector(x - cx, y - cy)
			counts[sector] = counts[sector] + 1
		end
	end
	dot(g, colors.player, cx, cy, 4.5 * u)
	for sector = 0, 7 do
		local r = minimap.rimRadius(counts[sector])
		if r > 0 then
			local a = sector * math.pi / 4
			dot(g, colors.enemy, cx + math.cos(a) * half, cy + math.sin(a) * half, r * u)
		end
	end

	if state.base then
		local x, y, near = at(state.base.x, state.base.y)
		if near then baseDetail(g, state.base, at, u) else baseIcon(g, x, y, u) end
	end
	local o = minimap.marks and minimap.marks.objective
	if o then
		local x, y = at(o.x, o.y)
		objectiveIcon(g, x, y, u)
	end
	for i = 1, #state.bosses, 2 do
		local x, y = at(state.bosses[i], state.bosses[i + 1])
		bossIcon(g, x, y, u)
	end

	g.setLineWidth(width)
	g.setColor(255, 255, 255, 255)
	-- Le compteur de vague (hud_overlay.lua) se range à droite du radar.
	hud_overlay.leftInset = box.x + box.side + 20 * u
end

local function drawLayer(self)
	if not state or self.broken then return end
	local ok, err = pcall(draw)
	if not ok then
		self.broken = true
		hud_overlay.leftInset = nil
		log.noteError('mini-carte retirée : ' .. tostring(err))
	end
end

function minimap.stop()
	if state then
		releaseMeshes()
		release(state.image)
	end
	state = nil
	hud_overlay.leftInset = nil
end

--- Une image de jeu (controller:update). Sans le mutator, ou le joueur mort : rien.
function minimap.update(owner)
	local world, player
	if owner.features.minimap and not owner.playerDead then
		pcall(function()
			world = game.worldObject
			player = getPlayerActor()
			if player and player.isDead and player:isDead() then player = nil end
		end)
	end
	if not (world and player) then
		if state then minimap.stop() end
		return
	end
	if state and state.world ~= world then minimap.stop() end
	if state and state.broken then return end
	local ok, err = pcall(function()
		local now = love.timer.getTime()
		if not state then
			state = { world = world, enemies = {}, bosses = {}, turrets = {}, counts = {}, wallsAt = -math.huge, enemiesAt = -math.huge,
				playerBit = global_mode.resolvePlayerBit() }
			-- Jamais retirée : une couche ôtée pendant un chargement fait planter le jeu (hud_overlay.lua).
			layer = layer or { LAYER_PRIORITY = minimap.LAYER_PRIORITY, draw = drawLayer }
			layerRenderer:addLayer(layer)
		end
		state.seen = now
		if now - state.wallsAt >= minimap.WALL_PERIOD then
			state.wallsAt = now
			buildWalls(world)
		end
		if now - state.enemiesAt >= minimap.ENEMY_PERIOD then
			state.enemiesAt = now
			minimap.enemies(world, player, state.playerBit, state.enemies)
			boss.mapPoints(owner, state.bosses)
			state.base = turrets.mapPoints(state.turrets)
		end
	end)
	if not ok then
		log.noteError('mini-carte : ' .. tostring(err))
		if state then state.broken, state.image = true, nil end
	end
end

return minimap
