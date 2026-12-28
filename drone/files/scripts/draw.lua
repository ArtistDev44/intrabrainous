-- DRONE : dessin. Dans le monde : le noir au-delà de la vue du drone, l'appareil, les
-- effets. À l'écran : l'écran de contrôle A épuré (rien de ce que l'image montre déjà).
local config = require('scripts/config')
local rules = require('scripts/rules')
local controller = require('scripts/controller')
local marks = require('scripts/marks')
local tablet = require('scripts/tablet')
local enemies = require('scripts/enemies')
local texts = require('localization/texts')
local craft = require('scripts/craft')
local prompts = require('scripts/prompts')
local abilities = require('scripts/abilities')
local wheel = require('scripts/wheel')
controller.hints = prompts.sync
local draw = {}

local TEXT, DIM = { 216, 212, 201 }, { 154, 150, 140 }
local DANGER, ACCENT = { 196, 100, 84 }, { 128, 214, 140 }
local OUTLINE, OFF = { 8, 8, 10 }, { 62, 62, 60 }
draw.RAYS = 144

local function color(g, c, a) g.setColor(c[1], c[2], c[3], a or 255) end

local function time() return love.timer.getTime() end

-- Monde ----------------------------------------------------------------------

--- Noir hors de la vue : un anneau de trapèzes entre le bord vu et très loin.
local fan = {}

--- Le contour de la vue, gardé tant que le drone n'a presque pas bougé (les portes et les
-- vitres sont relues au plus tard un dixième de seconde après).
local function outline(d)
	local m, t = controller.getMap(), time()
	if fan.map == m and t - fan.at < 0.1 and (fan.x - d.x) ^ 2 + (fan.y - d.y) ^ 2 < 4 then return fan end
	fan.map, fan.at, fan.x, fan.y = m, t, d.x, d.y
	for i = 0, draw.RAYS - 1 do
		local p = fan[i]
		if not p then
			local a = i / draw.RAYS * 2 * math.pi
			p = { math.cos(a), math.sin(a), 0, a }
			fan[i] = p
		end
		p[3] = m.ray(d.x, d.y, p[4], config.viewRadius)
	end
	return fan
end

local function darkness(g, d)
	local points = outline(d)
	-- Le noir part du point d'où la vue a été calculée : pas de recouvrement.
	d = points
	g.setColor(0, 0, 0, 205)
	for i = 0, draw.RAYS - 1 do
		local p, q = points[i], points[(i + 1) % draw.RAYS]
		local px, py, qx, qy = d.x + p[1] * p[3], d.y + p[2] * p[3], d.x + q[1] * q[3], d.y + q[2] * q[3]
		local ox, oy, fx, fy = d.x + p[1] * 2000, d.y + p[2] * 2000, d.x + q[1] * 2000, d.y + q[2] * 2000
		-- Deux triangles, diagonale partant du bord le plus proche : jamais de recouvrement.
		if p[3] <= q[3] then
			g.polygon('fill', px, py, qx, qy, fx, fy)
			g.polygon('fill', px, py, fx, fy, ox, oy)
		else
			g.polygon('fill', qx, qy, fx, fy, ox, oy)
			g.polygon('fill', qx, qy, ox, oy, px, py)
		end
	end
end

local function effects(g)
	for _, e in ipairs(controller.state.effects) do
		if e.kind == 'ring' and e.age < 1 then
			color(g, TEXT, 150 * (1 - e.age))
			g.circle('line', e.x, e.y, 8 + e.age * 120)
		elseif e.kind == 'blast' then
			local t = e.age / 0.6
			if t < 1 then
				g.setColor(255, 190, 90, 200 * (1 - t))
				g.circle('fill', e.x, e.y, config.bombRadius * (0.3 + 0.7 * t))
				g.setColor(255, 240, 210, 255 * math.max(0, 1 - t * 4))
				g.circle('fill', e.x, e.y, 26)
			end
			if e.age < 1.2 then
				g.setColor(20, 18, 18, 110 * (1 - e.age / 1.2))
				g.circle('fill', e.x, e.y, 30 + e.age * 40)
			end
		elseif e.kind == 'glass' and e.age < 0.8 then
			g.setColor(186, 222, 236, 255 * (1 - e.age / 0.8))
			for i = 1, 24 do
				local a, r = i * 2.4, (6 + i % 7 * 3) * math.min(1, e.age * 4)
				g.rectangle('fill', e.x + math.cos(a) * r, e.y + math.sin(a) * r, 2, 1)
			end
		end
	end
	for _, e in ipairs(controller.state.effects) do
		if e.kind == 'tracer' and e.age < 0.15 then
			g.setColor(255, 214, 130, 255 * (1 - e.age / 0.15))
			g.line(e.x1, e.y1, e.x2, e.y2)
			g.circle('fill', e.x1, e.y1, 3)
		end
	end
	-- Celui qui s'en prend au drone : un cercle qui se referme pendant l'élan.
	for _, entry in pairs(controller.state.attacks) do
		if entry.left and entry.left > 0 and entry.x then
			color(g, marks.RED, 220)
			g.circle('line', entry.x, entry.y, 10 + entry.left * 14)
		end
	end
	for _, e in ipairs(controller.state.effects) do
		if e.kind == 'muzzle' and e.age < 0.2 then
			g.setColor(255, 226, 150, 255 * (1 - e.age / 0.2))
			g.circle('fill', e.x, e.y, 9 - e.age * 20)
		elseif e.kind == 'swipe' and e.age < 0.35 then
			g.setColor(255, 255, 255, 230 * (1 - e.age / 0.35))
			local a = math.atan2(e.y2 - e.y, e.x2 - e.x)
			for i = -1, 1 do
				g.line(e.x + math.cos(a + i * 0.5) * 10, e.y + math.sin(a + i * 0.5) * 10,
					e.x2 + math.cos(a + i * 1.6) * 8, e.y2 + math.sin(a + i * 1.6) * 8)
			end
		elseif e.kind == 'splash' and e.age < 0.3 then
			g.setColor(150, 220, 60, 255 * (1 - e.age / 0.3))
			g.circle('line', e.x, e.y, 3 + e.age * 30)
		end
	end
	-- Qui s'en prend au drone, même dans le noir : lui, son axe de visée, un « ! ».
	local d = controller.state.drone
	for npc, entry in pairs(controller.state.attacks) do
		if entry.x and entry.kind == 'shot' and d then
			color(g, marks.RED, 90)
			g.line(entry.x, entry.y, d.x, d.y)
			color(g, marks.RED, 220)
			g.circle('fill', entry.x, entry.y, 3)
		end
	end
	local function bang(npc)
		local x, y = enemies.position(npc)
		if not x then return end
		color(g, OUTLINE)
		g.rectangle('fill', x - 3, y - 30, 6, 15)
		color(g, marks.RED)
		g.rectangle('fill', x - 1, y - 28, 2, 7)
		g.rectangle('fill', x - 1, y - 19, 2, 2)
	end
	for npc in pairs(controller.state.attacks) do bang(npc) end
	for npc in pairs(controller.state.alerted or {}) do
		if not controller.state.attacks[npc] then bang(npc) end
	end
	for _, shot in ipairs(controller.state.spits) do
		g.setColor(150, 220, 60, 255)
		g.circle('fill', shot.x, shot.y, 4)
	end
	for _, bomb in ipairs(controller.state.bombs) do
		color(g, time() % 0.2 < 0.1 and marks.RED or OUTLINE)
		g.circle('fill', bomb.x, bomb.y, 3)
	end
	local beacon = controller.state.beacon
	if beacon then
		color(g, OUTLINE)
		g.rectangle('fill', beacon.x - 3, beacon.y - 3, 6, 6)
		color(g, time() % 0.5 < 0.25 and ACCENT or DIM)
		g.rectangle('fill', beacon.x - 1, beacon.y - 1, 2, 2)
	end
end

function draw.world()
	local state = controller.state
	local d = state.drone
	if not d or state.world ~= game.worldObject then return end
	local ok, scene = pcall(function() return cutscene.state:getCutscene() end)
	if ok and scene then return end
	local g = love.graphics
	local shader = g.getShader()
	g.setShader()
	g.setBlendMode('alpha', 'alphamultiply')
	if d.status == 'flying' or state.crash then darkness(g, d) end
	effects(g)
	local launch, stow = state.launch, state.stow
	if not (launch or stow) and controller.equipped() and (d.status == 'flying' or d.status == 'hover' or d.status == 'landed'
		or d.status == 'fallen') then
		if d.status == 'flying' then
			craft.draw(g, d, time(), nil, nil, config.led[rules.action(d)])
		elseif d.perch and d.perch.left <= 0 then
			-- Accroché : hélices arrêtées, un voyant vert.
			craft.draw(g, { x = d.x, y = d.y, status = 'landed' }, time())
			color(g, config.led.perch)
			g.circle('fill', d.x, d.y, 2)
		else
			craft.draw(g, d, time(), nil, nil, d.sync and config.led.electro or nil)
		end
	end
	local hacking = state.hacking
	if hacking then
		local x, y = abilities.center(hacking.object)
		if x then
			-- L'avancement du piratage : un cercle qui se remplit.
			local k = math.min(1, hacking.t / config.hackTime)
			color(g, config.led.hack, 120)
			g.circle('line', x, y, 14)
			color(g, config.led.hack)
			g.setLineWidth(2)
			local px, py = x, y - 14
			for i = 1, math.ceil(k * 24) do
				local a = math.min(k, i / 24) * 2 * math.pi
				local nx, ny = x + math.sin(a) * 14, y - math.cos(a) * 14
				g.line(px, py, nx, ny)
				px, py = nx, ny
			end
			g.setLineWidth(1)
			g.line(d.x, d.y, x, y)
		end
	end
	for _, cocktail in ipairs(state.cocktails) do
		g.setColor(255, 150, 40, 255)
		g.circle('fill', cocktail.x, cocktail.y, 3 + cocktail.left * 4)
	end
	if state.zap and d.status ~= 'stowed' and d.status ~= 'destroyed' then craft.zap(g, d, state.zap) end
	-- Les foudroyés grésillent tant qu'ils sont immobilisés.
	for npc in pairs(state.stuns) do
		local x, y = enemies.position(npc)
		if x then craft.crackle(g, x, y, 10, 1) end
	end
	g.setColor(255, 255, 255, 255)
	g.setLineWidth(1)
	g.setShader(shader)
end

-- Couches du personnage ------------------------------------------------------

-- Entre les images du jeu (game/spritebatches.lua : jambes 20,3 ; torse 45,4), dans la
-- même image de fond : éclairés, masqués et noircis comme le personnage.
draw.GROUND_DEPTH, draw.HELD_DEPTH = 20.25, 45.45
draw.LOW = 0.35 -- hauteur sous laquelle le drone passe sous le personnage

--- Le drone pendant le lancement ou le rangement : lui, sa hauteur (0 à 1), ses hélices.
local function gestureDrone(state)
	local launch, stow = state.launch, state.stow
	if launch then
		-- Éteint par terre pendant la tablette ; il s'allume, les hélices accélèrent, il monte.
		local at = { x = launch.x, y = launch.y, heading = launch.heading, status = 'flying' }
		local spin = launch.t - config.launchDraw
		if spin < 0 then
			at.status, at.off = 'landed', true
			return at, 0, 0
		end
		local climb = config.launchTime - config.launchDraw - config.launchSpool
		local rise = math.max(0, math.min(1, (spin - config.launchSpool) / climb))
		return at, rise, 30 * spin * spin + 2 * spin
	elseif stow then
		local k = math.min(1, stow.t / config.stowTime)
		return state.drone, 1 - k, 31 * stow.t * (1 - k / 2)
	end
end

local function tabletOpen(state)
	if state.launch then return math.min(1, state.launch.t / config.launchDraw) end
	if state.stow then
		return 1 - math.max(0, math.min(1, state.stow.t / config.stowTime) - 0.5) * 2
	end
	return 1
end

--- Objet de priorityRenderer. Une panne le coupe seul ; la couleur et le shader sont
-- toujours rendus.
local function painter(name, fn)
	local object = {}
	object.draw = function()
		if object.failed then return end
		local state = controller.state
		if not state.drone or state.world ~= game.worldObject or not controller.equipped() then return end
		local ok, scene = pcall(function() return cutscene.state:getCutscene() end)
		if ok and scene then return end
		local g = love.graphics
		local shader = g.getShader()
		g.setShader()
		g.setBlendMode('alpha', 'alphamultiply')
		local drawn, err = pcall(fn, g, state)
		g.setColor(255, 255, 255, 255)
		g.setBlendMode('alpha', 'alphamultiply')
		g.setLineWidth(1)
		g.setShader(shader)
		if not drawn then
			object.failed = true
			print('[DRONE] dessin ' .. name .. ' désactivé : ' .. tostring(err))
		end
	end
	return object
end

local function launched(g, state, low)
	local d, rise, phase = gestureDrone(state)
	if d and (rise < draw.LOW) == low then craft.draw(g, d, time(), rise, phase) end
end

local ground = painter('au sol', function(g, state) launched(g, state, true) end)
local raised = painter('en montée', function(g, state) launched(g, state, false) end)
local inHands = painter('de la tablette', function(g, state)
	if state.drone.status == 'flying' or state.launch or state.stow then
		tablet.draw(g, tabletOpen(state))
	end
end)

-- Écran ----------------------------------------------------------------------

local function font(size)
	local ok, object = pcall(fonts.get, 'pixellari' .. size)
	return ok and object or nil
end

local function write(g, str, x, y, c, f, align)
	if f then g.setFont(f) end
	local width = (f or g.getFont()):getWidth(str)
	if align == 'right' then x = x - width elseif align == 'center' then x = x - width / 2 end
	x, y = math.floor(x), math.floor(y)
	color(g, OUTLINE)
	for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { 1, 1 } }) do
		g.print(str, x + o[1], y + o[2])
	end
	color(g, c)
	g.print(str, x, y)
end

local function cell(g, x, y, w, h, c)
	color(g, OUTLINE)
	g.rectangle('fill', x - 1, y - 1, w + 2, h + 2)
	color(g, c)
	g.rectangle('fill', x, y, w, h)
end

local function static(g, W, H, strength, u)
	for _ = 1, math.floor(300 * strength) do
		local v = math.random(90, 220)
		g.setColor(v, v, v, 110)
		g.rectangle('fill', math.random(0, W), math.random(0, H), math.random(1, 5) * u, u)
	end
	for _ = 1, math.floor(10 * strength) do
		g.setColor(0, 0, 0, 110)
		g.rectangle('fill', 0, math.random(0, H), W, math.random(1, 4) * u)
	end
end

--- Coins du cadre de caméra : fins, rouges en alerte.
local function frame(g, W, H, u, c)
	g.setLineWidth(math.max(1, u))
	for _, sx in ipairs({ 1, -1 }) do
		for _, sy in ipairs({ 1, -1 }) do
			local x = sx == 1 and 16 * u or W - 16 * u
			local y = sy == 1 and 16 * u or H - 16 * u
			color(g, c, 170)
			g.line(x + sx * 30 * u, y, x, y, x, y + sy * 30 * u)
		end
	end
	g.setLineWidth(1)
end

local function toScreen(W, H)
	local vx, vy, vw, vh = camera:getViewBox()
	return function(x, y) return (x - vx) / vw * W, (y - vy) / vh * H end, W / vw
end

local function targets(g, W, H, u, d)
	-- Piratage : l'appareil sous le curseur.
	local device = rules.action(d) == 'hack' and controller.state.deviceHover
	if device then
		local x, y = abilities.center(device)
		if x then
			local screen, zoom = toScreen(W, H)
			local sx, sy = screen(x, y)
			marks.draw(g, nil, { { x = sx, y = sy, kind = 'hover' } }, math.max(1, zoom * 0.9))
		end
	end
	if not rules.offensive(rules.action(d)) then return end
	local screen, zoom = toScreen(W, H)
	local list, chosen = {}, {}
	for index, target in ipairs(d.targets) do
		local x, y = enemies.position(target.actor)
		if x then
			local sx, sy = screen(x, y)
			chosen[target.actor] = true
			list[#list + 1] = { x = sx, y = sy, index = index,
				kind = not target.ready and 'faded' or d.pending and 'strike' or 'selected' }
		end
	end
	local hover = controller.state.hover
	if hover and not chosen[hover] then
		local x, y = enemies.position(hover)
		if x then
			local sx, sy = screen(x, y)
			list[#list + 1] = { x = sx, y = sy, kind = 'hover' }
		end
	end
	-- L'échelle des marques suit le zoom : un ennemi fait environ 24 px de carte.
	marks.draw(g, font(20), list, math.max(1, zoom * 0.9))
end

local function exitKey(command)
	local ok, name = pcall(function()
		return keyBinding:getShortCommandKey(command or controller.COMMAND)
	end)
	return ok and type(name) == 'string' and name or (command and 'H' or 'N')
end

--- Pourquoi le drone au sol ne peut pas être pris ; les touches sont des invites du jeu.
local function reason(g, W, H, u)
	local near = controller.ground()
	if not near then return end
	local x, y = toScreen(W, H)(near.drone.x, near.drone.y)
	if near.why then
		write(g, texts.get('MODDRONE_N_' .. near.why:upper()), x, y - 30 * u, DANGER, font(16), 'center')
	elseif not prompts.available() then
		write(g, exitKey() .. ' : ' .. texts.get('MODDRONE_PICKUP'), x, y - 30 * u, TEXT, font(16), 'center')
	end
end

--- Drone laissé en l'air : batterie, état et les deux touches, à droite de l'écran.
local function hoverPanel(g, W, H, u, d)
	local low = d.battery <= config.batteryWarnings[1]
	local f16 = font(16)
	local x, y = W - 16 * u, math.floor(H * 0.42)
	local filled = math.ceil(d.battery / config.battery * 10)
	for i = 1, 10 do
		cell(g, x - (11 - i) * 6 * u, y, 4 * u, 6 * u, i <= filled and (low and DANGER or ACCENT) or OFF)
	end
	local threatened = controller.state.word == 'spotted' or next(controller.state.attacks) ~= nil
	local key = d.route and 'MODDRONE_RETURNING' or d.sync and 'MODDRONE_ARMED'
		or d.perch and d.perch.left <= 0 and 'MODDRONE_PERCHED' or 'MODDRONE_HOVERING'
	write(g, texts.get(threatened and 'MODDRONE_SPOTTED' or key), x, y + 12 * u,
		threatened and DANGER or TEXT, f16, 'right')
	if not prompts.available() then
		write(g, exitKey() .. ' : ' .. texts.get('MODDRONE_PILOT') .. '   ' .. exitKey(controller.HOVER)
			.. ' : ' .. texts.get(d.route and 'MODDRONE_STOP' or 'MODDRONE_RECALL'), x, y + 30 * u, DIM, f16, 'right')
	end
end

--- Flèche au bord de l'écran vers un attaquant hors champ.
local function origins(g, W, H, u)
	local screen = toScreen(W, H)
	local m = 40 * u
	for _, entry in pairs(controller.state.attacks) do
		if entry.x then
			local x, y = screen(entry.x, entry.y)
			if x < 0 or y < 0 or x > W or y > H then
				local a = math.atan2(y - H / 2, x - W / 2)
				local px, py = math.max(m, math.min(W - m, x)), math.max(m, math.min(H - m, y))
				color(g, marks.RED)
				g.polygon('fill', px + math.cos(a) * 14 * u, py + math.sin(a) * 14 * u,
					px + math.cos(a + 2.5) * 10 * u, py + math.sin(a + 2.5) * 10 * u,
					px + math.cos(a - 2.5) * 10 * u, py + math.sin(a - 2.5) * 10 * u)
			end
		end
	end
end

local function panel(g, W, H, u, d)
	local state = controller.state
	local rows = math.floor(H / (3 * u))
	g.setColor(40, 90, 60, 24)
	g.rectangle('fill', 0, 0, W, H)
	g.setColor(0, 0, 0, 30)
	for i = 0, rows do g.rectangle('fill', 0, i * 3 * u, W, u) end

	local low = d.battery <= config.batteryWarnings[1]
	local weak = (state.bars or 4) <= 1
	local spotted = state.word == 'spotted'
	if (state.bars or 4) <= 2 then static(g, W, H, (3 - state.bars) / 3, u) end
	frame(g, W, H, u, (low or weak or spotted) and DANGER or DIM)
	targets(g, W, H, u, d)

	local f16, f18 = font(16), font(18)
	-- Batterie
	local filled = math.ceil(d.battery / config.battery * 10)
	for i = 1, 10 do
		cell(g, 32 * u + (i - 1) * 8 * u, 28 * u, 6 * u, 8 * u,
			i <= filled and (low and DANGER or ACCENT) or OFF)
	end
	if low then write(g, texts.get('MODDRONE_BATTERY'), 32 * u, 42 * u, DANGER, f16) end
	-- Signal
	for i = 1, 4 do
		local h = (4 + (i - 1) * 3) * u
		cell(g, W - 54 * u + (i - 1) * 6 * u, 36 * u - h, 4 * u, h,
			i <= (state.bars or 4) and (weak and DANGER or ACCENT) or OFF)
	end
	if weak then
		write(g, texts.get('MODDRONE_SIGNAL'), W - 32 * u, 42 * u, DANGER, f16, 'right')
		-- Sean n'est plus à l'image : de quel côté revenir.
		local p = getPlayerActor()
		if p then
			local px, py = p:getCenter()
			local a = math.atan2(py - d.y, px - d.x)
			color(g, ACCENT)
			g.circle('fill', W / 2 + math.cos(a) * (W / 2 - 30 * u), H / 2 + math.sin(a) * (H / 2 - 30 * u), 6 * u)
		end
	end
	if state.word then
		write(g, texts.get('MODDRONE_' .. state.word:upper()), W / 2, 28 * u,
			state.word == 'calm' and ACCENT or DANGER, f18, 'center')
	end
	-- La capacité choisie et ses charges, rien d'autre.
	write(g, texts.get('MODDRONE_' .. rules.action(d):upper()), 32 * u, H - 42 * u, ACCENT, f16)
	local left, max = rules.left(d)
	local planned = rules.plannedCost(d)
	for i = 1, max or 0 do
		cell(g, W - 32 * u - (max - i + 1) * 9 * u + 3 * u, H - 40 * u, 6 * u, 11 * u,
			i > left and OFF or i > left - planned and marks.RED or TEXT)
	end
	if not prompts.available() then write(g, exitKey(), W / 2, H - 36 * u, DIM, f16, 'center') end
	-- Curseur
	if state.cursorWorldX then
		local x, y = toScreen(W, H)(state.cursorWorldX, state.cursorWorldY)
		color(g, state.hover and marks.RED or TEXT)
		for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
			g.line(x + o[1] * 4 * u, y + o[2] * 4 * u, x + o[1] * 9 * u, y + o[2] * 9 * u)
		end
	end
end

function draw.screen()
	if not (game.worldObject and controller.running()) then return end
	local state = controller.state
	local d = state.drone
	if not d or state.world ~= game.worldObject then return end
	if controller.inScene() or not controller.equipped() then return end
	local g = love.graphics
	local W, H = g.getWidth(), g.getHeight()
	local u = math.max(1, math.floor(H / 540 + 0.5))
	local previous = g.getFont()
	g.setBlendMode('alpha', 'alphamultiply')
	if d.status == 'flying' then
		panel(g, W, H, u, d)
		if state.wheel then
			wheel.draw(g, W, H, u, state.wheel, d, font(16), write)
		end
	else
		local screen = toScreen(W, H)
		for _, dot in ipairs(controller.spotted()) do
			local x, y = screen(dot.x, dot.y)
			color(g, marks.RED)
			g.circle('fill', x, y, 4 * u)
		end
		if d.status == 'hover' and not state.stow then
			if d.sync then
				local list, zoom = {}, 1
				screen, zoom = toScreen(W, H)
				for i, npc in ipairs(d.sync) do
					local x, y = enemies.position(npc)
					if x then
						local sx, sy = screen(x, y)
						list[#list + 1] = { x = sx, y = sy, index = i, kind = 'selected' }
					end
				end
				marks.draw(g, font(20), list, math.max(1, zoom * 0.9))
			end
			hoverPanel(g, W, H, u, d)
		end
		reason(g, W, H, u)
	end
	if d.status == 'flying' or d.status == 'hover' then origins(g, W, H, u) end
	if state.static > 0 then static(g, W, H, state.static / config.staticTime, u) end
	if state.notice then
		write(g, texts.get('MODDRONE_N_' .. state.notice.key:upper()), W / 2, H * 0.72, DANGER,
			font(20), 'center')
	end
	g.setColor(255, 255, 255, 255)
	g.setLineWidth(1)
	if previous then g.setFont(previous) end
end

-- Branchements ---------------------------------------------------------------

local function guarded(name, fn)
	local failed = false
	return function()
		if failed then return end
		local g = love.graphics
		local previousFont = g.getFont and g.getFont()
		local ok, err = pcall(fn)
		if not ok then
			failed = true
			g.setColor(255, 255, 255, 255)
			if previousFont then g.setFont(previousFont) end
			print('[DRONE] dessin ' .. name .. ' désactivé : ' .. tostring(err))
		end
	end
end

local worldObject = { draw = guarded('monde', draw.world) }
-- Sous les menus, au-dessus des nuages et du HUD de Dead Signal (110).
local layer = { LAYER_PRIORITY = 111, draw = guarded('écran', draw.screen) }

--- Appelé à chaque image de jeu : les deux listes ignorent les doublons.
function draw.attach()
	local base = tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	-- +5,8 : par-dessus le noir de Dead Signal (+5,5), avant les conduits du jeu (+6) qui
	-- laissent la caméra désactivée.
	pcall(priorityRenderer.add, priorityRenderer, worldObject, base + 5.8)
	pcall(priorityRenderer.add, priorityRenderer, ground, draw.GROUND_DEPTH)
	pcall(priorityRenderer.add, priorityRenderer, inHands, draw.HELD_DEPTH)
	-- Un cran au-dessus : le drone qui monte passe au-dessus de la tablette.
	pcall(priorityRenderer.add, priorityRenderer, raised, draw.HELD_DEPTH + 0.01)
	pcall(layerRenderer.addLayer, layerRenderer, layer)
end

return draw
