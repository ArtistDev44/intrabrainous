-- DEAD SIGNAL — « la lueur dans le noir » (mode zombie) : de rares touffes de petits champignons
-- luisent d'un vert-bleu pâle et respirent très lentement, au pied des murs, aux passages et le
-- long de la route. Lunettes éteintes ou en charge, ce sont les repères qui restent.
--
-- Rien à ramasser, rien à craindre : petites, plaquées au mur, loin des portes et des objets,
-- immobiles. Couche à part du décor fongique (scripts/fungus.lua) : sous les personnages, donc
-- soumise au champ de vision, aux murs et à la vision nocturne.
--   lunettes éteintes : les chapeaux sont marqués « ne pas éclairer » (world_layer.emissive) et
--     le masque noir les épargne un peu (darkness.setGlow), seulement là où le regard porte ;
--   lunettes allumées : ni l'un ni l'autre, dessinées plus pâles, fondues dans le grain.
-- Placement calculé au chargement, tiré de la case et de la carte (stable). Atlas peint une
-- fois, un seul lot, rempli des seules touffes à l'écran. Coupé par config.fungusGlow.enabled
-- ou le réglage « lueurs ».
local config = require('scripts/config')
local log = require('scripts/log')
local decay = require('scripts/decay')
local colonies = require('scripts/fungus_walls')
local safe_zone = require('scripts/safe_zone')
local world_layer = require('scripts/world_layer')
local view_cull = require('scripts/view_cull')
local darkness = require('scripts/darkness')

local glow = {}

glow.PRIORITY = 19.76 -- sur les sols et les colonies des murs, sous les corps (20,2)
glow.SIZE = 24        -- px : une image (le mur est en haut)
glow.VARIANTS = 4
glow.LIGHTS = 8       -- touffes au plus qui percent le masque noir en même temps
glow.PERIOD = 7.5     -- s : une respiration
glow.MARGIN = 24
-- à ces distances (cases) de la route, et pour une ouverture de cette largeur au plus
glow.NEAR_ROUTE, glow.GAP = 6, 4

local floor, sqrt, max, min, abs = math.floor, math.sqrt, math.max, math.min, math.abs

local function dice(seed)
	local n = seed % 2147483646 + 1
	return function(low, high)
		n = (n * 48271) % 2147483647
		return low + n % (high - low + 1)
	end
end

local COLORS = {
	rim = { 56, 132, 124 }, cap = { 92, 178, 164 }, light = { 138, 214, 192 },
	pale = { 190, 240, 220 }, thread = { 58, 128, 118 }, halo = { 80, 190, 170 },
}

--- Dessine une touffe : put(x, y, couleur, alpha). Fonction pure. Alpha : le halo reste
-- sous 0,25 (jamais marqué « ne pas éclairer »), reflets et chapeaux au-dessus de 0,3.
function glow.paint(variant, put)
	local S, roll = glow.SIZE, dice(variant * 7919 + 13)
	local pixels = {}
	local function set(x, y, key, alpha)
		if x >= 0 and y >= 0 and x < S and y < S then pixels[y * S + x] = { COLORS[key], alpha } end
	end
	-- halo : deux paliers tramés autour du pied
	for y = 0, S - 1 do
		for x = 0, S - 1 do
			local d = sqrt((x - 11.5) ^ 2 + (y - 7) ^ 2)
			if d < 5.5 then set(x, y, 'halo', 46)
			elseif d < 8.5 then set(x, y, 'halo', (x + y) % 2 == 0 and 34 or 20)
			elseif d < 11 and (x + 2 * y) % 4 == 0 then set(x, y, 'halo', 22) end
		end
	end
	for _ = 1, 3 do -- filaments vers le mur
		local x, y = roll(8, 15), roll(5, 8)
		while y >= 0 do
			set(x, y, 'thread', 120)
			x, y = x + roll(-1, 1), y - 1
		end
	end
	-- reflets sur le sol
	for _ = 1, 5 do set(roll(4, 19), roll(5, 14), 'cap', 96) end
	local function cap(cx, cy, r)
		if r == 0 then
			set(cx, cy, 'light', 235)
			set(cx, cy + 1, 'rim', 200)
			return
		end
		for dy = -r, r do
			for dx = -r, r do
				local d = dx * dx + dy * dy
				if d <= r * r + r * 0.6 then
					local edge = r * r - (r > 1 and r - 0.5 or 0.5)
					local key = d > edge and 'rim' or (dx + dy < 0 and 'light' or 'cap')
					set(cx + dx, cy + dy, key, 255)
				end
			end
		end
		set(cx - (r > 1 and 1 or 0), cy - (r > 1 and 1 or 0), 'pale', 255)
	end
	cap(10 + roll(0, 3), 5 + roll(0, 1), 3)
	cap(5 + roll(0, 1), 3 + roll(0, 2), 1)
	cap(17 + roll(0, 1), 3 + roll(0, 2), 2)
	cap(8 + roll(0, 7), 10 + roll(0, 1), 1 + variant % 2)
	for _ = 1, 2 + variant % 3 do cap(roll(5, 18), roll(2, 11), 0) end
	for key, p in pairs(pixels) do put(key % S, floor(key / S), p[1], p[2]) end
end

-- --- placement ---------------------------------------------------------------

local SIDES = { { 0, -1, 0 }, { 1, 0, math.pi / 2 }, { 0, 1, math.pi }, { -1, 0, -math.pi / 2 } }

--- Cases de la route : d'un repère au suivant par les cases sans mur. Fonction pure.
-- @param points liste de { x, y } en px
-- @return ensemble des cases à NEAR_ROUTE au plus (clé : (j - 1) * width + i)
function glow.route(map, points)
	local W, H, t = map.width, map.height, map.tile
	local function free(i, j) return i >= 1 and j >= 1 and i <= W and j <= H and not map.wall(i, j) end
	local function cellOf(p)
		local ci, cj = floor(p.x / t) + 1, floor(p.y / t) + 1
		for r = 0, 3 do
			for dj = -r, r do
				for di = -r, r do
					if free(ci + di, cj + dj) then return (cj + dj - 1) * W + ci + di end
				end
			end
		end
	end
	local near, reach = {}, glow.NEAR_ROUTE
	local function mark(cell)
		local i, j = (cell - 1) % W + 1, floor((cell - 1) / W) + 1
		for y = j - reach, j + reach do
			for x = i - reach, i + reach do
				if x >= 1 and x <= W and y >= 1 and y <= H then near[(y - 1) * W + x] = true end
			end
		end
	end
	local from
	for _, p in ipairs(points or {}) do
		local to = cellOf(p)
		if from and to and from ~= to then
			-- recherche en largeur depuis l'arrivée : le chemin se lit ensuite depuis le départ
			local parent, queue, head = { [to] = to }, { to }, 1
			while queue[head] and not parent[from] do
				local cell = queue[head]
				head = head + 1
				local i, j = (cell - 1) % W + 1, floor((cell - 1) / W) + 1
				for _, s in ipairs(SIDES) do
					local x, y = i + s[1], j + s[2]
					local next = (y - 1) * W + x
					if not parent[next] and free(x, y) then
						parent[next] = cell
						queue[#queue + 1] = next
					end
				end
			end
			local cell, n = from, 0
			while parent[cell] and cell ~= to do
				if n % 3 == 0 then mark(cell) end
				cell, n = parent[cell], n + 1
			end
			if parent[from] then mark(to) end
		end
		from = to or from
	end
	return near
end

--- La liste des touffes d'une carte. Fonction pure.
-- @param map { width, height, tile, seed, floor(i, j), wall(i, j), avoid = { { x, y } } }
-- @param points repères de la route (px), ou nil : les passages seuls
-- @param cfg config.fungusGlow
-- @return liste de { x, y, angle, design, score }
function glow.plan(map, points, cfg)
	cfg = cfg or {}
	local W, H, t = map.width, map.height, map.tile
	local seed = (map.seed or 0) + 6011
	local function wall(i, j) return i >= 1 and j >= 1 and i <= W and j <= H and map.wall(i, j) end
	-- largeur libre de la ligne qui traverse (i, j) selon (dx, dy), GAP + 1 au-delà
	local function width(i, j, dx, dy)
		local n = 1
		for _, sign in ipairs({ 1, -1 }) do
			local k = 1
			while n <= glow.GAP and not wall(i + dx * k * sign, j + dy * k * sign) do n, k = n + 1, k + 1 end
		end
		return n
	end
	-- un seuil : étroit ici, et plus large (de part ou d'autre) deux ou trois cases plus loin
	local function threshold(i, j, dx, dy)
		if width(i, j, dx, dy) > glow.GAP then return false end
		for _, k in ipairs({ -3, -2, 2, 3 }) do
			local x, y = i + dy * k, j + dx * k
			if not wall(x, y) and width(x, y, dx, dy) > glow.GAP then return true end
		end
		return false
	end
	local near = points and glow.route(map, points) or {}
	local found = {}
	for j = 2, H - 1 do
		for i = 2, W - 1 do
			if not wall(i, j) then
				local n = 0
				for s, side in ipairs(SIDES) do
					if wall(i + side[1], j + side[2]) then
						n = n + 1
						-- un côté par case, tiré de la case
						if n == 1 or decay.hash(i, j, 200 + s, seed) < 0.5 then found.side = s end
					end
				end
				if n > 0 and map.floor(i, j) then
					local side = SIDES[found.side]
					local onRoute = near[(j - 1) * W + i]
					local pass = threshold(i, j, abs(side[1]), abs(side[2]))
					if onRoute or pass then
						local score = (onRoute and 2 or 0) + (pass and 1 or 0)
						found[#found + 1] = { i = i, j = j, side = side, score = score,
							rank = score + decay.hash(i, j, 207, seed) }
					end
				end
				found.side = nil
			end
		end
	end
	table.sort(found, function(a, b)
		if a.rank ~= b.rank then return a.rank > b.rank end
		if a.j ~= b.j then return a.j < b.j end
		return a.i < b.i
	end)
	local spacing = cfg.spacing or 300
	local out, grid, bucket = {}, {}, spacing * 1.4
	local function crowded(x, y, gap)
		local bx, by = floor(x / bucket), floor(y / bucket)
		for dy = -1, 1 do
			for dx = -1, 1 do
				for _, o in ipairs(grid[(by + dy) * 65536 + bx + dx] or {}) do
					if (o.x - x) ^ 2 + (o.y - y) ^ 2 < gap * gap then return true end
				end
			end
		end
		return false
	end
	local avoid = {}
	for _, a in ipairs(map.avoid or {}) do
		local k = floor(a.y / 64) * 65536 + floor(a.x / 64)
		avoid[k] = avoid[k] or {}
		avoid[k][#avoid[k] + 1] = a
	end
	local function clear(x, y)
		for dy = -1, 1 do
			for dx = -1, 1 do
				for _, a in ipairs(avoid[(floor(y / 64) + dy) * 65536 + floor(x / 64) + dx] or {}) do
					if (a.x - x) ^ 2 + (a.y - y) ^ 2 < 28 * 28 then return false end
				end
			end
		end
		return true
	end
	for _, c in ipairs(found) do
		if #out >= (cfg.max or 120) then break end
		local x = (c.i - 0.5) * t + c.side[1] * t * 0.5
		local y = (c.j - 0.5) * t + c.side[2] * t * 0.5
		-- plus rares hors de la route
		if not crowded(x, y, c.score >= 2 and spacing or spacing * 1.35) and clear(x, y) then
			local angle = c.side[3]
			local item = { x = x, y = y, angle = angle, score = c.score,
				design = 1 + floor(decay.hash(c.i, c.j, 211, seed) * glow.VARIANTS),
				-- le cœur de la touffe : à 7 px du mur
				gx = x - c.side[1] * 7, gy = y - c.side[2] * 7 }
			out[#out + 1] = item
			local k = floor(y / bucket) * 65536 + floor(x / bucket)
			grid[k] = grid[k] or {}
			grid[k][#grid[k] + 1] = item
		end
	end
	return out
end

local ZONES = {
	sourdine_1 = function() return require('scripts/sourdine_zones_1') end,
	sourdine_2 = function() return require('scripts/sourdine_zones_2') end,
	sourdine_3 = function() return require('scripts/sourdine_zones_3') end,
}

--- Les repères de la route d'une carte du mod, ou nil.
function glow.waypoints(mapID, spawn)
	local out = { spawn }
	if mapID == 'antidote' then
		for _, s in ipairs(require('scripts/antidote_data').guide.stages) do out[#out + 1] = { x = s.x, y = s.y } end
	elseif ZONES[mapID] then
		local scenes = {}
		for id, s in pairs(ZONES[mapID]()) do
			if type(s) == 'table' and s.etape and s.x then
				scenes[#scenes + 1] = { x = s.x, y = s.y, order = s.etape, id = id }
			end
		end
		table.sort(scenes, function(a, b)
			if a.order ~= b.order then return a.order < b.order end
			return a.id < b.id
		end)
		for _, s in ipairs(scenes) do out[#out + 1] = s end
	end
	return #out > 1 and out or nil
end

-- --- dessin ------------------------------------------------------------------

-- Respiration très lente, propre à chaque touffe (phase tirée de sa place).
glow.GLSL = [[
varying vec2 worldPos;
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 vertex_position) {
	worldPos = vertex_position.xy;
	return transform_projection * vertex_position;
}
#endif
#ifdef PIXEL
extern number beat;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 screen_coords) {
	vec2 cell = floor(worldPos / 48.0);
	number phase = dot(cell, vec2(2.3, 4.1));
	number breath = 0.84 + 0.16 * sin(beat + phase);
	vec4 c = Texel(tex, tc) * color;
	c.rgb *= breath;
	return c;
}
#endif
]]

-- Ne marque « ne pas éclairer » que les chapeaux et les reflets : le halo y ferait un disque.
glow.MARK_GLSL = [[
#ifdef PIXEL
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 screen_coords) {
	if (Texel(tex, tc).a < 0.3) discard;
	return color;
}
#endif
]]

function glow.enabled()
	if (config.fungusGlow or {}).enabled == false then return false end
	local ok, value = pcall(function() return require('scripts/settings').get('lueurs') end)
	return not (ok and value == 'non')
end

local function goggles()
	local ok, on = pcall(function() return game.playerActor:getNVGActive() end)
	return ok and on == true
end

--- Le regard porte-t-il jusqu'à (x, y) sans mur ? D'après les rayons du masque noir : aucune
-- lueur n'en perce l'épaisseur de mur que le masque laisse deviner.
function glow.seen(dark, x, y)
	local s = dark and dark.getState and dark.getState()
	if not (s and s.castX and s.reach and #s.reach > 0 and s.uniforms.u_cone) then return false end
	local dx, dy = x - s.castX, y - s.castY
	local d = sqrt(dx * dx + dy * dy)
	local angle = s.uniforms.u_cone[1]
	local side = (math.atan2(dy, dx) - angle + math.pi) % (2 * math.pi) - math.pi
	if abs(side) > (s.uniforms.u_cone[2] or math.pi) then return false end -- hors du cône
	local at = floor((side - s.fanStart) / s.fanStep + 0.5) + 1
	local reach = s.reach[max(1, min(#s.reach, at))]
	return d <= reach - (s.options.wallReveal or 0)
end

--- deps : love, priorityRenderer, floors, darkness, camera (ceux du jeu par défaut).
function glow.new(deps)
	deps = deps or {}
	local state = { world = nil, list = nil, object = nil, renderer = nil, failed = nil,
		shown = {}, key = nil }
	local image, batch, quads, shader, mark, mapID, rects
	local api = {}
	local function engine() return deps.love or love end
	local function dark() return deps.darkness or darkness end

	local function build()
		local g, S = engine().graphics, glow.SIZE
		local data = engine().image.newImageData(S * glow.VARIANTS, S)
		for v = 1, glow.VARIANTS do
			glow.paint(v, function(x, y, c, a)
				data:setPixel((v - 1) * S + x, y, c[1] / 255, c[2] / 255, c[3] / 255, a / 255)
			end)
		end
		image = g.newImage(data)
		image:setFilter('nearest', 'nearest')
		quads = {}
		for v = 1, glow.VARIANTS do quads[v] = g.newQuad((v - 1) * S, 0, S, S, S * glow.VARIANTS, S) end
		batch = g.newSpriteBatch(image, 64, 'dynamic')
		local ok, made = pcall(g.newShader, glow.GLSL)
		shader = ok and made or nil
		local marked, m = pcall(g.newShader, glow.MARK_GLSL)
		mark = marked and m or nil
	end

	--- Remplit le lot des touffes à l'écran ; il ne change que quand leur ensemble change.
	local function fill()
		local x0, y0, x1, y1 = view_cull.rect(glow.MARGIN, deps.camera)
		local shown, n, key = state.shown, 0, 0
		for i, d in ipairs(state.list) do
			if d.x >= x0 and d.x <= x1 and d.y >= y0 and d.y <= y1 then
				n = n + 1
				shown[n] = d
				key = (key * 131 + i) % 1000003
			end
		end
		for i = #shown, n + 1, -1 do shown[i] = nil end
		if key ~= state.key then
			state.key = key
			batch:clear()
			local half = glow.SIZE / 2
			for _, d in ipairs(shown) do batch:add(quads[d.design], d.x, d.y, d.angle, 1, 1, half, 0) end
		end
		return n
	end

	--- Les touffes en vue qui percent le masque : les plus proches du regard.
	local function lights()
		local s = dark().getState and dark().getState()
		local out = {}
		if not (s and s.castX) then return out end
		for _, d in ipairs(state.shown) do
			if glow.seen(dark(), d.gx, d.gy) then
				out[#out + 1] = { d.gx, d.gy, (d.gx - s.castX) ^ 2 + (d.gy - s.castY) ^ 2 }
			end
		end
		table.sort(out, function(a, b) return a[3] < b[3] end)
		local strength = (config.fungusGlow or {}).strength or 0.75
		for i = #out, 1, -1 do
			if i > glow.LIGHTS then out[i] = nil else out[i][3] = strength end
		end
		return out
	end

	function api:draw()
		local g = engine().graphics
		if not glow.enabled() or fill() == 0 then
			dark().setGlow(nil)
			return
		end
		local on = goggles()
		local old = g.getShader()
		local time = (engine().timer and engine().timer.getTime()) or 0
		if shader then
			shader:send('beat', (time % glow.PERIOD) / glow.PERIOD * 2 * math.pi)
			g.setShader(shader)
		elseif old then
			g.setShader()
		end
		-- lunettes allumées : pâles, le grain et l'exposition du jeu font le reste
		g.setColor(255, 255, 255, on and 160 or 255)
		g.draw(batch, 0, 0)
		g.setShader(old)
		g.setColor(255, 255, 255, 255)
		if on or not mark then
			dark().setGlow(nil)
			return
		end
		world_layer.emissive(g, function(pen)
			pen.setShader(mark)
			pen.draw(batch, 0, 0)
		end, true)
		dark().setGlow(lights())
	end

	function api:restore()
		if state.renderer and state.object then pcall(state.renderer.remove, state.renderer, state.object) end
		for _, o in ipairs({ batch, image, shader, mark }) do
			if o and o.release then pcall(o.release, o) end
		end
		batch, image, shader, mark, quads = nil, nil, nil, nil, nil
		state.world, state.list, state.object, state.renderer, state.failed = nil, nil, nil, nil, nil
		state.shown, state.key = {}, nil
		pcall(dark().setGlow, nil)
	end

	--- À chaque image en mode zombie : place une fois, puis garde la couche posée.
	function api:apply(world, safe, id)
		if not glow.enabled() then
			if state.list then self:restore() end
			return false
		end
		if world ~= state.world or id ~= mapID or safe ~= rects then
			self:restore()
			state.world, mapID, rects = world, id, safe
		end
		if state.failed or not (world and world.getFloorTileGrid) then return false end
		local target = deps.priorityRenderer or priorityRenderer
		if not (target and target.add and target.remove) then return false end
		local ok, err = pcall(function()
			if not state.list then
				local timer = engine().timer
				local started = timer and timer.getTime() or 0
				local map, why = decay.readWorld(world, deps.floors or floors)
				if not map then error(why, 0) end
				local spawn
				map.avoid, spawn = colonies.avoid(world)
				local known, points = pcall(glow.waypoints, id, spawn)
				state.list = safe_zone.strip(glow.plan(map, known and points or nil, config.fungusGlow), safe)
				build()
				state.object = { draw = function()
					if state.failed then return end
					local fine, why = pcall(api.draw, api)
					if not fine and not state.failed then
						state.failed = tostring(why)
						pcall(dark().setGlow, nil)
						log.write('[champignons] lueurs : ' .. state.failed)
					end
				end }
				log.write(string.format('[champignons] %d touffes luisantes (%.0f ms)', #state.list,
					((timer and timer.getTime() or 0) - started) * 1000))
			end
			if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[state.object] == nil then
				target:add(state.object, glow.PRIORITY)
			end
			state.renderer = target
		end)
		if not ok then
			self:restore()
			state.world, state.failed = world, tostring(err)
			log.write('[champignons] lueurs impossibles : ' .. tostring(err))
		end
		return ok
	end

	function api:getState() return state end

	return api
end

return glow
