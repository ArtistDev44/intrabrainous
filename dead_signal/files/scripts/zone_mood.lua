-- DEAD SIGNAL — lumières d'ambiance par zone (mode zombie).
--
-- Trois couches, posées à l'exécution sur n'importe quelle carte :
--   - dehors, une lumière froide (une image d'un pixel par case, étirée et lissée) ;
--   - là où les infectés s'entassent, et autour d'un boss, une lueur rouge ;
--   - des faisceaux de lumière, toujours aux mêmes endroits, où flottent des spores.
--
-- Rien n'assombrit : uniquement les mélanges 'screen' et 'add', qui ne peuvent qu'éclaircir.
-- Aucune lumière du jeu n'est créée (game/radiosity.lua, game/objects/light_source.lua) : elles
-- recalculent la lightmap et l'exposition. Ici, rien ne change pour la furtivité ni pour l'IA.
--
-- Dessin : un seul objet de priorityRenderer, en coordonnées monde, après la composition finale
-- (game.MAIN_FRAMEBUFFER_PRIORITY) et sous le noir de scripts/darkness.lua (+5.5) : la vision
-- nocturne ne délave pas les couleurs, et hors du cône le noir reste noir.
-- Dedans/dehors : la grille des sols du jeu, lue par scripts/decay.lua (roofObstructed).
--
-- Une panne coupe le dessin, jamais la partie. stop() retire tout.
local config = require('scripts/config')
local log = require('scripts/log')
local decay = require('scripts/decay')
local kit = require('scripts/fungus_kit')
local safe_zone = require('scripts/safe_zone')

local zone_mood = {}

zone_mood.PRIORITY_OFFSET = -0.2 -- sur les nuages (-0.25), avant la composition du jeu
zone_mood.SCAN_EVERY = 0.5       -- s entre deux recherches d'attroupements
zone_mood.REACH = 900            -- px : au-delà du joueur, aucun attroupement cherché
zone_mood.BEAM_W, zone_mood.BEAM_H = 40, 128 -- texture du faisceau
zone_mood.BEAM_SCALE = 2.6       -- px monde par pixel de texture
zone_mood.GLOW_SIZE = 64

local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }

--- Lueur ronde en paliers tramés : 0 au bord, 1 au centre.
function zone_mood.glowValue(x, y, size)
	local c = size / 2
	local d = math.sqrt((x + 0.5 - c) ^ 2 + (y + 0.5 - c) ^ 2) / c
	if d >= 1 then return 0 end
	local v = (1 - d * d) ^ 2
	return math.floor(v * 16 + BAYER[(y % 4) * 4 + x % 4 + 1] / 16) / 16
end

--- Largeur du faisceau (part de la texture) à la hauteur u, de 0 (source) à 1.
function zone_mood.beamWidth(u) return 0.3 + 0.7 * u end

--- Opacité du faisceau : bords doux, naissance et fin fondues, paliers tramés.
function zone_mood.beamValue(x, y, w, h)
	local u = (y + 0.5) / h
	local v = math.abs((x + 0.5) / w * 2 - 1) / zone_mood.beamWidth(u)
	if v >= 1 then return 0 end
	local across = 1 - v * v
	local along = math.min(1, u / 0.18) * math.min(1, (1 - u) / 0.45)
	-- Deux raies plus claires : la lumière passe entre des feuilles ou des planches.
	local streak = 0.82 + 0.18 * math.cos((x + 0.5) / w * 2 * math.pi * 2.5 / zone_mood.beamWidth(u))
	local value = across * along * streak
	return math.floor(value * 12 + BAYER[(y % 4) * 4 + x % 4 + 1] / 16) / 12
end

--- Attroupements : { x, y, count }, les plus fournis d'abord. points = { { x, y }, ... }.
function zone_mood.clusters(points, within, least, max)
	local out, used, r2 = {}, {}, within * within
	while #out < max do
		local best, bestCount = nil, least - 1
		for i, p in ipairs(points) do
			if not used[i] then
				local n = 0
				for j, q in ipairs(points) do
					if not used[j] and (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 <= r2 then n = n + 1 end
				end
				if n > bestCount then best, bestCount = p, n end
			end
		end
		if not best then break end
		local sx, sy, n = 0, 0, 0
		for i, q in ipairs(points) do
			if not used[i] and (best.x - q.x) ^ 2 + (best.y - q.y) ^ 2 <= r2 then
				used[i] = true
				sx, sy, n = sx + q.x, sy + q.y, n + 1
			end
		end
		out[#out + 1] = { x = sx / n, y = sy / n, count = n }
	end
	return out
end

--- Faisceau de la case (cx, cy) de la trame, ou nil. Toujours le même pour une carte.
function zone_mood.beamAt(map, cfg, cx, cy)
	local size, seed = cfg.cell, map.seed
	local x = (cx + 0.15 + 0.7 * decay.hash(cx, cy, 11.3, seed)) * size
	local y = (cy + 0.15 + 0.7 * decay.hash(cx, cy, 23.9, seed)) * size
	local tx, ty = math.floor(x / map.tile) + 1, math.floor(y / map.tile) + 1
	if tx < 1 or ty < 1 or tx > map.width or ty > map.height or map.wall(tx, ty) then return nil end
	local kind = map.floor(tx, ty)
	if not kind then return nil end
	if decay.hash(cx, cy, 5.7, seed) >= (kind == 'out' and cfg.outdoor or cfg.indoor) then return nil end
	return { x = x, y = y, indoor = kind == 'in',
		width = 0.75 + 0.5 * decay.hash(cx, cy, 31.1, seed),
		phase = 6.283 * decay.hash(cx, cy, 41.7, seed), salt = (cx * 37 + cy * 101) % 997 }
end

function zone_mood.new(deps)
	deps = deps or {}
	local state = { time = 0, scan = 0, zones = {}, failed = false }
	local api = {}

	local function L() return deps.love or love end
	local function settings() return deps.config or config.zoneMood or {} end
	local function renderer() return deps.priorityRenderer or priorityRenderer end
	local function still()
		local overlay = config.hud and config.hud.overlay
		return overlay ~= nil and overlay.reducedMotion == true
	end

	local function fail(what, err)
		state.failed = true
		log.noteError('[ambiance par zone] ' .. what .. ' : ' .. tostring(err))
	end

	local function image(w, h, filter, pixel)
		local data = L().image.newImageData(w, h)
		for y = 0, h - 1 do
			for x = 0, w - 1 do -- ImageData lit 0-1 (kit.put)
					local r, gr, b, a = pixel(x, y)
					kit.put(data, x, y, r, gr, b, a)
				end
		end
		local out = L().graphics.newImage(data)
		out:setFilter(filter, filter)
		return out
	end

	--- Images communes, faites une fois.
	local function textures()
		if state.textures then return state.textures end
		local size = zone_mood.GLOW_SIZE
		local t = {
			glow = image(size, size, 'linear', function(x, y)
				local v = 255 * zone_mood.glowValue(x, y, size)
				return v, v, v, 255
			end),
			beam = image(zone_mood.BEAM_W, zone_mood.BEAM_H, 'nearest', function(x, y)
				return 255, 255, 255, 255 * zone_mood.beamValue(x, y, zone_mood.BEAM_W, zone_mood.BEAM_H)
			end),
			dot = image(1, 1, 'nearest', function() return 255, 255, 255, 255 end),
		}
		t.spores = L().graphics.newSpriteBatch(t.dot, 512, 'stream')
		state.textures = t
		return t
	end

	--- La carte : grille des sols et masque du dehors, adouci sur trois cases.
	local function readMap(world)
		local map = (deps.readWorld or decay.readWorld)(world, deps.floors or floors)
		if not map then return nil end
		local out = {}
		for y = 1, map.height do
			for x = 1, map.width do
				out[(y - 1) * map.width + x] = map.floor(x, y) == 'out' and 1 or 0
			end
		end
		map.mask = image(map.width, map.height, 'linear', function(px, py)
			local sum, n = 0, 0
			for y = math.max(0, py - 1), math.min(map.height - 1, py + 1) do
				for x = math.max(0, px - 1), math.min(map.width - 1, px + 1) do
					sum, n = sum + out[y * map.width + x + 1], n + 1
				end
			end
			local v = 255 * sum / n
			return v, v, v, 255
		end)
		return map
	end

	local function detach()
		if state.object and state.renderer then
			pcall(state.renderer.remove, state.renderer, state.object)
		end
		state.object, state.renderer = nil, nil
	end

	--- Retire tout. Hors du rendu uniquement ; idempotent.
	function api:stop()
		detach()
		if state.map and state.map.mask and state.map.mask.release then pcall(state.map.mask.release, state.map.mask) end
		for _, t in pairs(state.textures or {}) do
			if t.release then pcall(t.release, t) end
		end
		state.textures, state.map, state.world, state.failed = nil, nil, nil, false
		state.zones, state.time, state.scan = {}, 0, 0
	end

	local function livePoints(owner, px, py)
		local points, bosses, reach = {}, {}, zone_mood.REACH
		for _, z in ipairs(owner.zombies or {}) do
			local a = z.actor
			if a and a.x and a.y and not (a.isDead and a:isDead())
				and math.abs(a.x - px) < reach and math.abs(a.y - py) < reach then
				if z.boss then bosses[#bosses + 1] = { x = a.x, y = a.y, boss = true }
				else points[#points + 1] = { x = a.x, y = a.y } end
			end
		end
		return points, bosses
	end

	--- Rapproche les lueurs existantes des attroupements trouvés ; les autres s'éteindront.
	local function scan(owner, px, py)
		local cfg = settings().red or {}
		local points, found = livePoints(owner, px, py)
		for _, c in ipairs(zone_mood.clusters(points, cfg.within, cfg.cluster, cfg.max)) do
			found[#found + 1] = c
		end
		for _, zone in ipairs(state.zones) do zone.seen = false end
		for _, c in ipairs(found) do
			local match, best = nil, (cfg.within * 1.5) ^ 2
			for _, zone in ipairs(state.zones) do
				local d = (zone.tx - c.x) ^ 2 + (zone.ty - c.y) ^ 2
				if not zone.seen and zone.boss == (c.boss == true) and d <= best then match, best = zone, d end
			end
			if not match then
				match = { x = c.x, y = c.y, level = 0, boss = c.boss == true }
				state.zones[#state.zones + 1] = match
			end
			match.tx, match.ty, match.seen, match.left = c.x, c.y, true, c.boss and 2 or cfg.linger
		end
	end

	local function animate(dt)
		local cfg = settings().red or {}
		local follow = 1 - math.exp(-dt / 0.8)
		local strongest = 0
		for i = #state.zones, 1, -1 do
			local zone = state.zones[i]
			if not zone.seen then zone.left = zone.left - dt end
			local target = (zone.seen or zone.left > 0) and 1 or 0
			local step = dt / math.max(0.05, cfg.fade)
			zone.level = zone.level < target and math.min(target, zone.level + step)
				or math.max(target, zone.level - step)
			zone.x, zone.y = zone.x + (zone.tx - zone.x) * follow, zone.y + (zone.ty - zone.y) * follow
			if zone.level <= 0 and target == 0 then table.remove(state.zones, i) end
			strongest = math.max(strongest, zone.level)
		end
		return strongest
	end

	-- --- Dessin ---------------------------------------------------------------
	local function drawCold(g, cfg, strength)
		local c = cfg.cold
		if not (c and c.enabled ~= false) then return end
		g.setBlendMode('screen', 'premultiplied')
		g.setColor(c.color[1] * strength, c.color[2] * strength, c.color[3] * strength, 255)
		g.draw(state.map.mask, 0, 0, 0, state.map.tile, state.map.tile)
	end

	local function drawRed(g, t, cfg, strength)
		local c = cfg.red
		if not (c and c.enabled ~= false) then return end
		g.setBlendMode('screen', 'premultiplied')
		for i, zone in ipairs(state.zones) do
			local pulse = still() and 1 or 0.9 + 0.1 * math.sin(state.time * 1.5 + i * 2)
			local k = strength * zone.level * pulse
			local radius = c.radius * (zone.boss and 1.25 or 1)
			local scale = 2 * radius / zone_mood.GLOW_SIZE
			g.setColor(c.color[1] * k, c.color[2] * k, c.color[3] * k, 255)
			g.draw(t.glow, zone.x - radius, zone.y - radius, 0, scale, scale)
		end
	end

	local function drawBeams(g, t, cfg, strength, vx, vy, vw, vh)
		local c = cfg.beams
		if not (c and c.enabled ~= false) then return end
		local map, batch = state.map, t.spores
		local w, h, scale = zone_mood.BEAM_W, zone_mood.BEAM_H, zone_mood.BEAM_SCALE
		local length = h * scale
		local dx, dy = -math.sin(c.angle), math.cos(c.angle) -- sens du faisceau
		local time = still() and 0 or state.time
		g.setBlendMode('add', 'alphamultiply')
		batch:clear()
		for cy = math.floor((vy - length) / c.cell), math.floor((vy + vh + length) / c.cell) do
			for cx = math.floor((vx - length) / c.cell), math.floor((vx + vw + length) / c.cell) do
				local beam = zone_mood.beamAt(map, c, cx, cy)
				if beam then
					local breath = 0.85 + 0.15 * math.sin(time * 0.6 + beam.phase)
					local alpha = c.alpha * strength * breath * (beam.indoor and 0.75 or 1)
					local wide = beam.width * (beam.indoor and 0.65 or 1)
					-- L'ancre est au pied du faisceau : la flaque de lumière tombe dessus.
					local sx, sy = beam.x - dx * length * 0.62, beam.y - dy * length * 0.62
					g.setColor(c.color[1], c.color[2], c.color[3], 255 * alpha)
					g.draw(t.beam, sx, sy, c.angle, scale * wide, scale, w / 2, 0)
					-- La flaque au sol, en ovale, là où le faisceau tombe (lueur ronde en niveaux de gris).
					g.setBlendMode('screen', 'premultiplied')
					local pool, radius = alpha * 0.55, 58 * wide
					g.setColor(c.color[1] * pool, c.color[2] * pool, c.color[3] * pool, 255)
					g.draw(t.glow, beam.x - radius, beam.y - radius * 0.7, 0,
						2 * radius / zone_mood.GLOW_SIZE, 1.4 * radius / zone_mood.GLOW_SIZE)
					g.setBlendMode('add', 'alphamultiply')
					for n = 1, c.spores do
						local a = decay.hash(n, beam.salt, 2.1, map.seed)
						local b = decay.hash(n, beam.salt, 8.3, map.seed)
						local u = (a + time * (0.012 + 0.018 * b)) % 1
						local half = zone_mood.beamWidth(u) * w * scale * wide / 2
						local v = (b * 2 - 1) * 0.8 + 0.15 * math.sin(time * (0.7 + a) + a * 40)
						local light = math.sin(math.pi * u) * (1 - math.abs(v) * 0.6)
						local twinkle = 0.7 + 0.3 * math.sin(time * 2.3 + b * 60)
						local x = sx + dx * u * length + dy * v * half
						local y = sy + dy * u * length - dx * v * half
						local size = n % 6 == 0 and 2 or 1
						-- SpriteBatch:setColor lit 0-1 : le jeu ne convertit que love.graphics
							batch:setColor(220 / 255, 242 / 255, 190 / 255, math.max(0, math.min(1, c.sporeAlpha * strength * light * twinkle))) -- 0-1
						if not safe_zone.contains(state.safe, x, y) then batch:add(math.floor(x), math.floor(y), 0, size, size) end
					end
				end
			end
		end
		-- Pas de batch:setColor() ici : il couperait les couleurs de tout le lot, spores blanches.
		g.setColor(255, 255, 255, 255)
		g.draw(batch, 0, 0)
	end

	--- Appelé par priorityRenderer. Ne modifie jamais la liste du moteur.
	function api:draw()
		if state.failed or not (state.map and state.textures) then return false end
		local scene = deps.cutscene or cutscene
		local okScene, playing = pcall(function() return scene.state:getCutscene() end)
		local cam = deps.camera or camera
		local g = L().graphics
		local shader, cameraSet = g.getShader(), false
		local ok, err = pcall(function()
			local vx, vy, vw, vh = cam:getViewBox()
			if not vx then return end
			if cam.isSet == false and cam.set then
				cam:set()
				cameraSet = true
			end
			g.setShader()
			local cfg = settings()
			local strength = math.max(0, math.min(2, cfg.strength or 1))
			drawCold(g, cfg, strength)
			-- En cinématique, ni lueur d'attroupement ni faisceau sur les personnages.
			if not (okScene and playing) then
				drawRed(g, state.textures, cfg, strength)
				drawBeams(g, state.textures, cfg, strength, vx, vy, vw, vh)
			end
		end)
		pcall(g.setBlendMode, 'alpha', 'alphamultiply')
		pcall(g.setColor, 255, 255, 255, 255)
		if shader then pcall(g.setShader, shader) end
		if cameraSet then pcall(cam.unset, cam) end
		if not ok then fail('dessin', err) end
		return ok
	end

	local function attach()
		local r = renderer()
		if not (r and r.add and r.remove) then return end
		if state.object and state.renderer == r
			and (not r.activeRenderMap or r.activeRenderMap[state.object]) then return end
		detach()
		local g = deps.game or game
		local object = { draw = function() api:draw() end }
		r:add(object, (tonumber(g and g.MAIN_FRAMEBUFFER_PRIORITY) or 1000000) + zone_mood.PRIORITY_OFFSET)
		state.object, state.renderer = object, r
	end

	--- Une image de jeu. Hors du mode zombie, désactivé ou sous adrénaline : tout est retiré.
	function api:update(owner, dt)
		state.safe = owner and safe_zone.rects(owner.currentMapID)
		local cfg = settings()
		local world = owner.currentWorldObj
		if not (cfg.enabled ~= false and owner.features and owner.features.zombie and world)
			or (owner.sewers and owner.sewers.rage) then
			if state.world then api:stop() end
			return
		end
		if state.world ~= world then
			api:stop()
			state.world = world
			local ok, map = pcall(function()
				textures()
				return readMap(world)
			end)
			if not ok then return fail('préparation', map) end
			state.map = map
		end
		if state.failed then return detach() end
		if not state.map then return end
		local ok, err = pcall(function()
			attach()
			dt = tonumber(dt) or 0
			if dt <= 0 then return end
			state.time = state.time + dt
			state.scan = state.scan - dt
			if state.scan <= 0 then
				state.scan = zone_mood.SCAN_EVERY
				local getPlayer = deps.getPlayer or getPlayerActor
				local player = getPlayer and getPlayer()
				if player and player.x then scan(owner, player.x, player.y) end
			end
			animate(dt)
		end)
		if not ok then
			fail('mise à jour', err)
			detach()
		end
	end

	function api:getState() return state end

	return api
end

local default
function zone_mood.update(owner, dt)
	default = default or zone_mood.new()
	default:update(owner, dt)
end

function zone_mood.stop()
	if default then default:stop() end
end

return zone_mood
