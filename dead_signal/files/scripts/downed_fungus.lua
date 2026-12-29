-- DEAD SIGNAL — la couronne de champignons des corps à terre (mode zombie).
--
-- Sous un corps à terre VIVANT (scripts/downed.lua) poussent des consoles en éventail, de la
-- famille des polypores du décor : foyers inégaux à la tête, aux flancs et aux pieds, larges
-- lacunes, mycélium ras qui s'estompe, lèvres claires.
--   - elles frémissent avant qu'il se relève ;
--   - autour d'un faux mort elles restent à moitié fermées : un cadavre de loin, pas de près ;
--   - achevé, elles s'affaissent et brunissent en une seconde, et restent ainsi. La
--     colonisation des cadavres (scripts/corpse_rot.lua) prend ensuite le relais.
-- La forme suffit à lire l'état : en mouvement réduit ou visière douce, rien ne bouge.
--
-- Au sol, sous les corps, dans l'image que le jeu éclaire : obscurité et vision nocturne
-- s'appliquent. Images peintes une fois. Rien n'est sauvegardé (les corps à terre non plus).
-- Réglages : config.downedFungus.
local config = require('scripts/config')
local log = require('scripts/log')
local kit = require('scripts/fungus_kit')
local downed = require('scripts/downed')
local view_cull = require('scripts/view_cull')
local world_layer = require('scripts/world_layer')

local crown = {}

crown.PRIORITY = world_layer.GROUND
-- Image centrée sur l'acteur, allongée comme le corps.
crown.W, crown.H = 56, 80
crown.DESIGNS, crown.WILT = 3, 4
local CX, CY = 28, 40

local floor, sqrt, min, max, abs = math.floor, math.sqrt, math.min, math.max, math.abs
local cos, sin, atan2, pi = math.cos, math.sin, math.atan2, math.pi

local function cfg() return config.downedFungus or {} end

local function try(object, name)
	local method = object and object[name]
	if type(method) ~= 'function' then return nil end
	local ok, a, b = pcall(method, object)
	if ok then return a, b end
end

-- ---------------------------------------------------------------------------
-- Images
-- ---------------------------------------------------------------------------

--- Tirages reproductibles : dice(graine)(bas, haut) rend un réel.
local function dice(seed)
	local n = seed % 2147483646 + 1
	for _ = 1, 4 do n = (n * 48271) % 2147483647 end
	return function(low, high)
		n = (n * 48271) % 2147483647
		return low + (n / 2147483647) * (high - low)
	end
end

local function mix(a, b, t)
	t = max(0, min(1, t))
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

--- Tampon composé : les transparences se superposent, l'ombre douce passe dessous.
local function buffer()
	local W, H = crown.W, crown.H
	local col, shade, b = {}, {}, {}
	function b.put(x, y, c, a)
		x, y = floor(x + 0.5), floor(y + 0.5)
		if x < 0 or y < 0 or x >= W or y >= H then return end
		local i = y * W + x
		local p = col[i]
		a = a / 255
		if not p or a >= 0.99 then col[i] = { c[1], c[2], c[3], a } return end
		local out = a + p[4] * (1 - a)
		for k = 1, 3 do p[k] = (c[k] * a + p[k] * p[4] * (1 - a)) / out end
		p[4] = out
	end
	function b.shadow(cx, cy, rx, ry, strength)
		for y = max(0, floor(cy - ry - 2)), min(H - 1, floor(cy + ry + 2)) do
			for x = max(0, floor(cx - rx - 2)), min(W - 1, floor(cx + rx + 2)) do
				local d = sqrt(((x - cx) / (rx + 1)) ^ 2 + ((y - cy) / (ry + 1)) ^ 2)
				if d < 1.15 then
					local i = y * W + x
					local a = strength * min(1, (1.15 - d) * 1.8) / 255
					if a > (shade[i] or 0) then shade[i] = a end
				end
			end
		end
	end
	function b.emit(set)
		for i = 0, W * H - 1 do
			local p, s = col[i], shade[i]
			if p or s then
				local r, g, bl, a = 8, 6, 5, s or 0
				if p then
					local out = p[4] + a * (1 - p[4])
					r = (p[1] * p[4] + r * a * (1 - p[4])) / out
					g = (p[2] * p[4] + g * a * (1 - p[4])) / out
					bl = (p[3] * p[4] + bl * a * (1 - p[4])) / out
					a = out
				end
				set(i % W, floor(i / W), { floor(r + 0.5), floor(g + 0.5), floor(bl + 0.5) }, floor(a * 255 + 0.5))
			end
		end
	end
	return b
end

--- Filament ramifié, collé au sol, qui s'estompe.
local function hypha(b, roll, x, y, a, len, color, alpha, depth)
	for s = 1, floor(len) do
		a = a + roll(-0.55, 0.55)
		x, y = x + cos(a), y + sin(a)
		local t = 1 - s / (len + 2)
		if roll(0, 1) > 0.06 then b.put(x, y, color, alpha * t) end
		if depth > 0 and roll(0, 1) < 0.17 then
			hypha(b, roll, x, y, a + (roll(0, 1) < 0.5 and -1 or 1) * roll(0.6, 1.3), len * t * 0.7, color,
				alpha * t, depth - 1)
		end
	end
end

--- Éventail parti de (x, y) vers l'angle a : bandes de croissance, lèvre claire, tranche percée
-- de pores. o : torn (0..1, lèvre déchirée), flat (affaissé)
local function fan(b, roll, x, y, a, r, span, ramp, o)
	local ph, ph2 = roll(0, 6.28), roll(0, 6.28)
	local R = math.ceil(r * 1.3)
	for dy = -R, R do
		for dx = -R, R do
			local d = sqrt(dx * dx + dy * dy)
			local t = atan2(dy, dx) - a
			t = atan2(sin(t), cos(t))
			local edge = r * (1 + 0.11 * sin(t * 6 + ph) + 0.08 * sin(t * 11 + ph2)) * (1 - 0.28 * (abs(t) / span) ^ 3)
			if o.torn > 0 and sin(t * 5 + ph) > 0.55 then edge = edge * (1 - 0.32 * o.torn) end
			-- le grain suit le pixel, pas le parcours : il ne grouille pas d'une forme à l'autre
			local speck = sin((dx * 12.9898 + dy * 78.233 + ph) % pi) * 43758.5453 % 1
			if abs(t) <= span and d <= edge then
				local f = d / edge
				local k = f > 0.82 and 5 or f > 0.68 and 3 or f > 0.55 and 2 or f > 0.38 and 4 or f > 0.24 and 2 or 1
				local c = ramp[k]
				if -(dx * 0.65 + dy * 0.8) / max(1, r) < -0.35 then c = mix(c, ramp[1], 0.38) end
				if speck < 0.12 then c = mix(c, ramp[1], 0.3) end
				if o.flat and f > 0.82 then c = ramp[4] end
				b.put(x + dx, y + dy, c, 255)
			elseif abs(t) <= span + 0.18 and d <= edge + 1 and (dy <= 0 or o.flat) then
				b.put(x + dx, y + dy, ramp[1], 130) -- détache la console de sa voisine
			elseif abs(t) <= span and d <= edge + 1.3 and sin(a) * dy + cos(a) * dx > 0 and dy > 0 and not o.flat then
				b.put(x + dx, y + dy, (dx % 2 == 0) and ramp[1] or ramp[2], 255)
			end
		end
	end
end

--- Jeune bouton rond, bord irrégulier, éclairé d'en haut à gauche.
local function bud(b, roll, cx, cy, r, ramp)
	local ph, ph2 = roll(0, 6.28), roll(0, 6.28)
	local R = math.ceil(r * 1.3) + 1
	local ox, oy = floor(cx + 0.5), floor(cy + 0.5)
	for dy = -R, R do
		for dx = -R, R do
			local u, v = dx + ox - cx, dy + oy - cy
			local t = atan2(v, u)
			local d = sqrt(u * u + v * v) / (r + 0.3) / (1 + 0.09 * sin(3 * t + ph) + 0.063 * sin(5 * t + ph2))
			local nx, ny = dx / max(1, r), dy / max(1, r)
			local lit = -(nx * 0.65 + ny * 0.8)
			if d <= 1 then
				local k = 3 + lit * 1.5
				if d > 0.74 then k = lit > 0.2 and 4.5 or 2.2 + lit end
				b.put(ox + dx, oy + dy, ramp[max(1, min(5, floor(k + 0.5)))], 255)
			elseif r >= 1.2 and d <= 1 + 1.15 / max(1.2, r) then
				b.put(ox + dx, oy + dy, ramp[1], (dx + dy > 0) and 215 or 95)
			end
		end
	end
end

-- Les foyers de chaque dessin : { dx, dy, angle vers l'extérieur, force } autour du corps.
local SITES = {
	{ { -6, -22, -2.2, 1.0 }, { 11, -7, -0.1, 0.62 }, { -12, 9, 2.9, 0.45 }, { 6, 22, 1.2, 0.3 } },
	{ { 10, -13, -0.5, 1.0 }, { -10, 4, 3.0, 0.7 }, { -3, -25, -1.7, 0.4 }, { 8, 19, 0.6, 0.35 } },
	{ { -11, -9, 3.4, 0.95 }, { 7, -23, -1.1, 0.65 }, { 10, 11, 0.3, 0.55 }, { -5, 24, 1.9, 0.3 } },
}

--- La pousse d'un dessin, la même sous toutes ses formes : consoles et boutons.
local function layout(design)
	local roll = dice(design * 911 + 2442)
	local fans, buds = {}, {}
	for _, s in ipairs(SITES[design]) do
		local bx, by = CX + s[1] - cos(s[3]) * 2, CY + s[2] - sin(s[3]) * 2
		local n = s[4] > 0.8 and 3 or (s[4] > 0.5 and 2 or 1)
		local list = {}
		for i = 1, n do
			local side = i - (n + 1) / 2
			local a = s[3] + side * roll(0.45, 0.8)
			local r = (4 + s[4] * 6.5) * (i == 1 and roll(0.55, 0.75) or roll(0.6, 1.05))
			list[#list + 1] = { x = bx - sin(s[3]) * side * 3.2, y = by + cos(s[3]) * side * 3.2, a = a, r = r,
				span = roll(0.95, 1.25), seed = floor(roll(1, 100000)), odd = (#fans + i) % 2 == 0 }
		end
		table.sort(list, function(p, q) return p.r > q.r end)
		for _, f in ipairs(list) do fans[#fans + 1] = f end
		for i = 1, floor(1 + s[4] * 4) do
			local a, d = s[3] + roll(-1.8, 1.8), roll(5, 6 + s[4] * 7)
			buds[#buds + 1] = { x = bx + cos(a) * d, y = by + sin(a) * d, r = roll(0.7, 1.4),
				seed = floor(roll(1, 100000)), odd = i % 2 == 0 }
		end
	end
	return fans, buds
end

--- Peint une forme : 'open', 'open2' (frémissement), 'closed', 'wilt1' à 'wilt4'.
-- set(x, y, couleur, alpha).
function crown.paint(design, form, set)
	local b = buffer()
	local tones = kit.CROWN
	local wilt = tonumber(form:match('^wilt(%d)'))
	local fall = wilt and wilt / crown.WILT or 0
	local shut, shake = form == 'closed', form == 'open2'
	local function lerp(from, to) return from + (to - from) * fall end
	local ramp = {}
	for k = 1, 5 do ramp[k] = mix((shut and tones.shut or tones.live)[k], tones.dry[k], fall * 1.15) end
	local myc = mix(tones.thread, tones.dryThread, fall * 1.15)
	-- le mycélium, collé au sol
	local roll = dice(design * 577 + 31)
	for _, s in ipairs(SITES[design]) do
		for _ = 1, floor(3 + s[4] * 5) do
			hypha(b, roll, CX + s[1], CY + s[2], s[3] + roll(-1.7, 1.7), (5 + s[4] * 11) * 0.8, myc,
				shut and 90 or lerp(150, 170), 2)
		end
	end
	local fans, buds = layout(design)
	for _, f in ipairs(fans) do
		local x, y, a = f.x, f.y, f.a
		if shake then x, y, a = x + (f.odd and 1 or -1), y + (f.odd and -1 or 0), a + (f.odd and 0.14 or -0.14) end
		local r = f.r * (shut and 0.7 or lerp(1, 0.95))
		local k = shut and 0.62 or lerp(1, 0.85)
		-- l'ombre se resserre à mesure que la console retombe au sol
		b.shadow(x + cos(a) * r * 0.55 * k + lerp(1, 0.3), y + sin(a) * r * 0.55 * k + lerp(2, 0.6),
			r * 0.6 * k, r * 0.55 * k, lerp(145, 70))
		fan(b, dice(f.seed), x, y, a, r, shut and 0.5 or lerp(f.span, 0.9), ramp,
			{ torn = max(0, min(1, fall * 2 - 0.5)), flat = fall >= 0.75 })
	end
	for _, u in ipairs(buds) do
		if fall < 1 then
			local x, y = u.x, u.y
			if shake then x, y = x + (u.odd and 1 or -1), y end
			local r = (shut and 0.6 or u.r) * (1 - 0.6 * fall)
			b.shadow(x + 1, y + 1, 1, 1, lerp(110, 60))
			bud(b, dice(u.seed), x, y, r, ramp)
		end
	end
	b.emit(set)
end

-- ---------------------------------------------------------------------------
-- Les corps suivis
-- ---------------------------------------------------------------------------

local state
local deps = {}

local function engine() return deps.love or love end

local function fresh()
	return { world = nil, clock = 0, list = {}, byNpc = setmetatable({}, { __mode = 'k' }),
		images = {}, renderer = nil, object = nil, failed = nil }
end
state = fresh()

local function still()
	local overlay = config.hud and config.hud.overlay
	if overlay and overlay.reducedMotion == true then return true end
	local ok, look = pcall(function() return require('scripts/settings').get('visiere') end)
	return ok and look == 'doux'
end

--- La forme montrée en ce moment par ce corps.
function crown.formOf(r)
	if r.wilt then
		return 'wilt' .. min(crown.WILT, 1 + floor(r.wilt / (cfg().wilt or 1) * crown.WILT))
	end
	if r.feign then return 'closed' end
	if r.soon and not still() and floor(state.clock * (cfg().quiver or 11)) % 2 == 1 then return 'open2' end
	return 'open'
end

local function locate(npc, r)
	local x, y = try(npc, 'getCenter')
	if not x then return false end
	r.x, r.y = x, y
	-- l'angle du dernier dessin, sinon celui du regard (comme scripts/corpse_rot.lua)
	local angle
	local avatar = npc.avatar
	if type(avatar) == 'table' and type(avatar.animsBySection) == 'table' then
		for _, anim in pairs(avatar.animsBySection) do
			local shown = type(anim) == 'table' and rawget(anim, '__dsShown')
			if shown and shown.rot then angle = shown.rot break end
		end
	end
	r.angle = angle or math.rad((tonumber(try(npc, 'getViewAngle')) or 0) + 90)
	r.short = npc.__dsMaim == 'crawl'
	return true
end

local function drop(i)
	state.byNpc[state.list[i].npc] = nil
	table.remove(state.list, i)
end

--- Une place de plus : le plus ancien mort cède la sienne.
local function room()
	if #state.list < (cfg().max or 40) then return true end
	for i, r in ipairs(state.list) do
		if r.wilt then drop(i) return true end
	end
	return false
end

local function step(owner, dt)
	if owner.currentWorldObj ~= state.world then
		crown.reset()
		state.world = owner.currentWorldObj
	end
	state.clock = state.clock + dt
	local down = {}
	downed.each(function(npc, st)
		if npc._isValid == false then return end
		down[npc] = st
		if not state.byNpc[npc] and downed.isDown(npc) and room() then
			local r = { npc = npc }
			r.design = 1 + floor((st.seed or 0) * 7) % crown.DESIGNS
			state.byNpc[npc] = r
			state.list[#state.list + 1] = r
		end
	end)
	local warning = config.downed and config.downed.warning or 1.5
	for i = #state.list, 1, -1 do
		local r = state.list[i]
		local npc, st = r.npc, down[r.npc]
		local dead = npc.dead == true or npc.IN_DEATH_QUEUE == true
		if npc._isValid == false then
			drop(i)
		elseif r.wilt then
			if dead then r.wilt = r.wilt + dt else drop(i) end -- partie reprise : il est debout
		elseif dead then
			r.wilt, r.feign, r.soon = 0, false, false
			locate(npc, r)
		elseif st and locate(npc, r) then
			r.feign = st.feign == true and not st.rising
			r.soon = st.rising ~= nil or (st.left or math.huge) <= warning
		else
			drop(i) -- relevé, ou rendu au jeu
		end
	end
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

--- Peinte à la première fois qu'on la montre.
local function image(design, form)
	local key = design .. form
	local made = state.images[key]
	if not made then
		made = kit.image(engine(), crown.W, crown.H, function(set) crown.paint(design, form, set) end)
		state.images[key] = made
	end
	return made
end

function crown.draw(g)
	local x0, y0, x1, y1 = view_cull.rect(48, deps.camera or nil)
	g.setColor(255, 255, 255, 255)
	for _, r in ipairs(state.list) do
		if r.x and r.x > x0 and r.x < x1 and r.y > y0 and r.y < y1 then
			g.draw(image(r.design, crown.formOf(r)), r.x, r.y, r.angle, 1, r.short and 0.75 or 1, CX, CY)
		end
	end
end

local function attach()
	local target = deps.priorityRenderer or priorityRenderer
	if not (target and target.add and target.remove) then return end
	state.object = state.object or { draw = function()
		if state.failed then return end
		local g = engine().graphics
		local shader = g.getShader and g.getShader()
		if shader then g.setShader() end
		local ok, err = pcall(crown.draw, g)
		if shader then g.setShader(shader) end
		if not ok then
			state.failed = tostring(err)
			log.write('[couronne] dessin impossible : ' .. state.failed)
		end
	end }
	if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[state.object] == nil then
		target:add(state.object, crown.PRIORITY)
	end
	state.renderer = target
end

-- ---------------------------------------------------------------------------
-- Cycle de vie
-- ---------------------------------------------------------------------------

--- Fin de partie ou changement de carte. Idempotent.
function crown.reset()
	if state.renderer and state.object then pcall(state.renderer.remove, state.renderer, state.object) end
	local images = state.images
	state = fresh()
	state.images = images
end

--- Une image de jeu, après downed.update ; dt = 0 en pause, où rien ne fane.
function crown.update(owner, dt)
	if not dt or dt <= 0 or state.failed then return end
	local zombie = owner.features and owner.features.zombie == true and owner.modeActive == true
	if not zombie or cfg().enabled == false then
		crown.reset()
		return
	end
	local ok, err = pcall(function()
		step(owner, dt)
		if #state.list > 0 then attach() end
	end)
	if not ok then
		log.write('[couronne] abandonné : ' .. tostring(err))
		crown.reset()
		state.failed = tostring(err)
	end
end

--- Pour les tests et le rendu hors jeu.
function crown.configure(injected) deps, state = injected or {}, fresh() end
function crown.getState() return state end

return crown
