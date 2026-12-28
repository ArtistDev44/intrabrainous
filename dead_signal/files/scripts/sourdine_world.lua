-- DEAD SIGNAL — SOURDINE : ce qui se voit dans la rue, et le chemin.
--
-- Dans le monde (px de la carte) : les sacs et les rayons à fouiller, les indices, Steve (les
-- images du jeu, pas un PNJ : un PNJ sur un toit serait caché par le champ de vision) et le
-- sang de sa morsure. Ni nom ni repère de destination : la route, c'est la flèche du jeu à
-- l'écran (scripts/guide.lua), et la carte sur M (scripts/guide_hud.lua, sans texte en coin).
local world_view = {}
world_view.__index = world_view

local world_layer = require('scripts/world_layer')
local guide = require('scripts/guide')
local guide_hud = require('scripts/guide_hud')
local log = require('scripts/log')
local key_prompts = require('scripts/key_prompts')
local steve_look = require('scripts/steve_look')
local flames = require('scripts/flames')
local planque_roof = require('scripts/planque_roof')

world_view.DRAW_OFFSET = 5.65 -- repères sur le noir, comme ceux du tir
-- le reste est du décor : avant la composition du jeu, sous les personnages
world_view.CELLS = 3000       -- cellules de chemin calculées par image (x4 tant qu'il n'y a pas de route)
-- La flèche du jeu tourne autour de Sean et ne montre qu'un cap : un point visé trop près, ou
-- recalculé à chaque image, la fait battre. On garde donc la route tracée tant qu'il la suit.
world_view.STRAY = 72         -- px : au-delà, il a quitté la route : on la retrace
world_view.REACH = 320        -- px de route : pas de point visé plus loin
world_view.CLOSE = 48         -- px : un point visé plus près donne un cap qui bat
world_view.TURN = 4.2         -- rad/s : la flèche pivote, elle ne saute pas

local function dlog(msg) log.write('[sourdine] ' .. tostring(msg)) end

--- @param data zones.guide (grille) ou nil : sans elle, la flèche vise tout droit
function world_view.new(data)
	local self = setmetatable({ model = {}, time = 0 }, world_view)
	if data then
		local ok, plan = pcall(guide.new, data)
		if ok then self.plan = plan else dlog('grille illisible : ' .. tostring(plan)) end
	end
	local ok, show = pcall(guide_hud.start, { log = dlog })
	if ok then self.show = show end
	self.prompts = key_prompts.new('sourdine')
	return self
end

local function far(ax, ay, bx, by) return math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) end

--- Comme plan:sight, qui ignore les douze premiers px : sauf collé à un mur, les premiers pas
-- doivent être libres aussi, sinon la flèche coupe un angle.
local function clear(plan, shut, px, py, x, y, width)
	local d = far(px, py, x, y)
	local function free(t)
		local i = math.floor((py + (y - py) * t) / plan.cell) * plan.w + math.floor((px + (x - px) * t) / plan.cell)
		return plan.free[i] and not shut[i]
	end
	if d > 1 and free(0) then
		for s = 3, math.min(12, d), 3 do
			if not free(s / d) then return false end
		end
	end
	return plan:sight(shut, px, py, x, y, width)
end

--- La cellule de départ : la sienne ; collé à un mur, la plus proche qu'on voit.
local function startCell(plan, work, px, py)
	local cx, cy = math.floor(px / plan.cell), math.floor(py / plan.cell)
	local own = cy * plan.w + cx
	if work.dist[own] then return own end
	local best, found
	for y = cy - 4, cy + 4 do
		for x = cx - 4, cx + 4 do
			local i = y * plan.w + x
			local gap = (x - cx) ^ 2 + (y - cy) ^ 2
			if x >= 0 and x < plan.w and work.dist[i] and (not best or gap < best)
				and plan:sight(work.shut, px, py, (x + 0.5) * plan.cell, (y + 0.5) * plan.cell, 0) then
				best, found = gap, i
			end
		end
	end
	return found or plan:cellAt(work.dist, px, py)
end

--- Où en est Sean sur la route : le point le plus proche autour du dernier connu.
local function progress(plan, road, px, py)
	local best, at_ = math.huge, road.i
	for k = math.max(1, road.i - 24), math.min(#road, road.i + 48) do
		local x, y = plan:center(road[k])
		local d = far(px, py, x, y)
		if d < best then best, at_ = d, k end
	end
	return at_, best
end

--- Le point de la route à viser : le plus lointain qu'on voit ; celui d'avant tant qu'il se voit.
local function ahead(plan, road, shut, px, py, target)
	local last = math.min(#road, road.i + math.floor(world_view.REACH / plan.cell))
	local function seen(k, width)
		local x, y = plan:center(road[k])
		return clear(plan, shut, px, py, x, y, width)
	end
	local pick
	for _, width in ipairs({ guide.WIDTH, 0 }) do
		for k = last, road.i + 1, -1 do
			if seen(k, width) then pick = k break end
		end
		if pick then break end
	end
	local keep = road.aim
	if keep and keep > (pick or road.i) and keep <= last and seen(keep, 0) then pick = keep end
	local x, y
	if pick then
		x, y = plan:center(road[pick])
		-- à un angle de mur : plus loin sur la route tant qu'on y voit, plutôt que sous ses pieds
		while pick < #road and far(px, py, x, y) < world_view.CLOSE and seen(pick + 1, 0) do
			pick = pick + 1
			x, y = plan:center(road[pick])
		end
	else
		-- rien en vue (collé à un mur) : rejoindre la route au plus près, puis la suivre
		pick = road.i
		x, y = plan:center(road[pick])
		while pick < #road and far(px, py, x, y) < 10 do
			pick = pick + 1
			x, y = plan:center(road[pick])
		end
	end
	road.aim = pick
	if pick == #road then return target.x, target.y end
	return x, y
end

--- La flèche pivote vers le cap voulu (world_view.TURN). @return le point à montrer
function world_view:steer(px, py, x, y, dt, goal)
	local d = far(px, py, x, y)
	if goal and d < 12 and self.angle then -- sur le but : garder le cap
		return px + math.cos(self.angle) * world_view.CLOSE, py + math.sin(self.angle) * world_view.CLOSE
	end
	local want = math.atan2(y - py, x - px)
	local gap = self.angle and (want - self.angle + math.pi) % (2 * math.pi) - math.pi or 0
	local most = world_view.TURN * (dt or 1 / 60)
	if not self.angle or math.abs(gap) <= most then
		self.angle = want
		return x, y
	end
	self.angle = self.angle + (gap > 0 and most or -most)
	d = math.max(d, world_view.CLOSE)
	return px + math.cos(self.angle) * d, py + math.sin(self.angle) * d
end

--- Où viser depuis (px, py) pour aller à `target`. @return x, y, mètres à parcourir
function world_view:route(px, py, target, dt)
	local straight = far(px, py, target.x, target.y) / guide.PX_PER_METER
	local plan = self.plan
	if not plan then return target.x, target.y, straight end
	-- self.owned : portes de la grille (zones.guide.doors) que le joueur peut franchir ;
	-- self.state : ce qu'elles sont, pour refaire le chemin quand l'une change
	local owned = self.owned or {}
	local goalKey = target.x .. ',' .. target.y
	if self.goal ~= goalKey then
		-- nouvel objectif : la route d'avant ne vaut plus, la flèche pivote vers la nouvelle
		self.goal, self.road = goalKey, nil
	end
	local key = goalKey .. (self.state or '')
	if self.key ~= key then
		local goal = plan:freeCell(target.x, target.y)
		if not goal then return target.x, target.y, straight end
		local work = plan:flood(goal % plan.w, math.floor(goal / plan.w), owned, self.job and self.job.work.dist)
		self.key, self.job = key, { work = work }
	end
	local job = self.job
	if not job.ready then job.ready = plan:spread(job.work, world_view.CELLS * (self.road and 1 or 4)) end
	local cell = plan:cellAt(job.work.dist, px, py)
	local known = cell and (job.ready or job.work.dist[cell] and job.work.dist[cell] < job.work.level)
	local road = self.road
	local off
	if road then
		local at_, gap = progress(plan, road, px, py)
		road.i = at_
		off = gap > world_view.STRAY
		if not off then
			local x, y = plan:center(road[at_])
			off = gap > 24 and not plan:sight(road.shut, px, py, x, y, 0) -- passé derrière un mur
		end
	end
	if known and (not road or off or road.key ~= key) then
		local path = plan:trace(job.work.dist, startCell(plan, job.work, px, py))
		road = path
		road.i, road.key, road.shut = 1, key, job.work.shut
		self.road = road
	end
	if not road then
		-- pas encore de route (calcul en cours) : on garde le cap ; hors d'atteinte : tout droit
		if self.angle and not job.ready then
			return px + math.cos(self.angle) * 96, py + math.sin(self.angle) * 96, straight
		end
		local x, y = self:steer(px, py, target.x, target.y, dt, true)
		return x, y, straight
	end
	local x, y = ahead(plan, road, road.shut, px, py, target)
	x, y = self:steer(px, py, x, y, dt, x == target.x and y == target.y)
	return x, y, math.max(straight, (#road - road.i) * plan.cell / guide.PX_PER_METER)
end

--- Nom, distance et carte d'ensemble. `target` nil : rien.
function world_view:overview(target, meters, player)
	if not self.show then return end
	-- rien à viser : ne rien envoyer, l'affichage s'efface seul. show(nil) retirerait la touche M.
	if not (target and self.plan and player) then return end
	self.show({ id = 'sd_' .. (target.id or ''), name = target.name or '', x = target.x, y = target.y,
		meters = math.floor(meters + 0.5) }, self.plan, player)
end

-- ===========================================================================
-- Dessin, en px monde
-- ===========================================================================

--- Un indice (livre) ou une cache (sac) : l'image du jeu posée au sol, assombrie parce que le
-- calque passe au-dessus du noir ; puis l'anneau d'une prise ou d'une fouille.
local function marker(g, m)
	local q = m.image and quadLoader and quadLoader.allQuads and quadLoader.allQuads[m.image]
	if q and q.quad and q.texture then
		g.setColor(170, 170, 170, 255)
		g.draw(q.texture, q.quad, m.x, m.y, 0, 1, 1, (tonumber(q.w) or 10) / 2, (tonumber(q.h) or 12) / 2)
	end
	if m.progress and m.progress > 0 then
		g.setColor(255, 255, 255, 255)
		g.setLineWidth(3)
		local last = math.min(1, m.progress)
		for i = 0, math.floor(last * 24) - 1 do
			local a, b = -math.pi / 2 + i / 24 * 2 * math.pi, -math.pi / 2 + (i + 1) / 24 * 2 * math.pi
			g.line(m.x + math.cos(a) * 16, m.y + math.sin(a) * 16, m.x + math.cos(b) * 16, m.y + math.sin(b) * 16)
		end
	end
end

--- Le sang sous un blessé : une tache du mod (ds_decals), posée avant le corps.
local function pool(g, s)
	local q = s.hurt and quadLoader and quadLoader.allQuads and quadLoader.allQuads.decal_blood_1
	if not (q and q.quad and q.texture) then return end
	local a = s.angle or math.pi / 2
	g.setColor(255, 255, 255, 235)
	g.draw(q.texture, q.quad, s.x - math.cos(a) * 4, s.y - math.sin(a) * 4, a, 0.6, 0.6, 32, 32)
	g.setColor(255, 255, 255, 255)
end

--- Repli sans les images du jeu : une silhouette vue d'au-dessus.
local function figure(g, s, t)
	local a = s.angle or math.pi / 2
	local c, sn = math.cos(a), math.sin(a)
	local function at(f, side) return s.x + c * f - sn * side, s.y + sn * f + c * side end
	local function quad(f0, f1, half)
		local x1, y1 = at(f0, -half)
		local x2, y2 = at(f1, -half)
		local x3, y3 = at(f1, half)
		local x4, y4 = at(f0, half)
		g.polygon('fill', x1, y1, x2, y2, x3, y3, x4, y4)
	end
	pool(g, s)
	g.setColor(0, 0, 0, 110)
	g.circle('fill', s.x + 3, s.y + 4, 14)
	g.setColor(8, 8, 10, 255)
	quad(-8, 9, 15)
	g.setColor(84, 98, 70, 255)   -- veste
	quad(-6, 7, 13)
	if not s.unarmed then
		g.setColor(8, 8, 10, 255)     -- fusil
		quad(2, 32, 3)
		g.setColor(112, 78, 52, 255)
		quad(4, 14, 1.5)
		g.setColor(150, 156, 160, 255)
		quad(14, 30, 1.5)
	end
	g.setColor(8, 8, 10, 255)
	g.circle('fill', s.x, s.y, 8)
	g.setColor(112, 74, 48, 255)  -- cheveux
	g.circle('fill', s.x, s.y, 6.5)
	g.setColor(196, 152, 122, 255)
	local hx, hy = at(3, 0)
	g.circle('fill', hx, hy, 3)
end

--- Une image de personnage du jeu (tournée vers le haut de la planche), ou nil.
local function frame(name)
	local quads = quadLoader and quadLoader.allQuads
	local q = quads and quads[name]
	return q and q.quad and q.texture and q or nil
end

--- Steve (« player_* » : ses images quand on le joue) ou le soldat : fusil à l'épaule,
-- tir, ou les mains vides.
local function person(g, s, t)
	local q
	if s.unarmed then
		q = frame('player_gestures_unarmed_1')
	elseif s.firing then
		q = frame('player_m4_shoot_1')
	end
	q = q or frame('player_m4_idle_breathe_' .. (1 + math.floor(t * 6) % 12))
	if not q then return figure(g, s, t) end
	local w, h = tonumber(q.w) or 20, tonumber(q.h) or 36
	pool(g, s)
	g.setColor(0, 0, 0, 100)
	g.circle('fill', s.x + 3, s.y + 4, 11)
	g.setColor(255, 255, 255, 255)
	-- le corps au point donné : au milieu des épaules, pas au milieu du canon
	g.draw(q.texture, q.quad, s.x, s.y, (s.angle or math.pi / 2) + math.pi / 2, 1, 1,
		w / 2, h > 24 and h - 10 or h / 2)
end

--- Une image posée au point (s.x, s.y), tournée vers `angle` ; `under` : le pivot sous les épaules.
local function stamp(g, q, x, y, angle, shoulders)
	local w, h = tonumber(q.w) or 20, tonumber(q.h) or 36
	local oy = shoulders and h > 24 and h - 10 or h / 2
	if q.quad then
		g.draw(q.texture, q.quad, x, y, angle + math.pi / 2, 1, 1, w / 2, oy)
	else
		g.draw(q.texture, x, y, angle + math.pi / 2, 1, 1, w / 2, oy)
	end
end

local function steveFrame(name) return steve_look.frame(name) or frame(name) end

--- Steve, dans sa tenue du mode Zombie : à l'arrêt, au tir, en marche (jambes et torse), sur
-- l'échelle, ou les mains vides.
local function steve(g, s, t)
	local angle = s.angle or math.pi / 2
	local alpha = s.alpha or 1
	local legs
	if s.pose == 'marche' then legs = steveFrame('player_legs_walk_' .. (1 + math.floor(s.t * 14) % 15)) end
	local torso = steveFrame(steve_look.torso(s, t)) or steveFrame('player_m4_idle_breathe_1')
	if not torso then return figure(g, s, t) end
	if alpha >= 1 then pool(g, s) end -- la lueur ne s'allume qu'une fois Steve entièrement là
	g.setColor(0, 0, 0, 100 * alpha)
	g.circle('fill', s.x + 3, s.y + 4, 11)
	g.setColor(255, 255, 255, 255 * alpha)
	if legs then stamp(g, legs, s.x, s.y, s.legs or angle, false) end
	stamp(g, torso, s.x, s.y, angle, s.pose ~= 'monte')
end

--- L'échelle contre le mur, par où Steve monte.
local function ladder(g, l)
	local dx, dy = l.tx - l.x, l.ty - l.y
	local d = math.sqrt(dx * dx + dy * dy)
	if d < 1 then return end
	local ux, uy = dx / d, dy / d
	local sx, sy = -uy * 7, ux * 7
	g.setLineWidth(3)
	g.setColor(70, 52, 34, 255)
	g.line(l.x + sx, l.y + sy, l.tx + sx, l.ty + sy)
	g.line(l.x - sx, l.y - sy, l.tx - sx, l.ty - sy)
	g.setLineWidth(2)
	g.setColor(120, 92, 58, 255)
	for k = 4, d, 9 do
		g.line(l.x + ux * k + sx, l.y + uy * k + sy, l.x + ux * k - sx, l.y + uy * k - sy)
	end
end

--- Les planches clouées en travers d'une porte verticale (la maison du chapitre 1).
local function boards(g, p)
	g.setLineWidth(5)
	for i = -1, 1 do
		g.setColor(122, 86, 48, 255)
		g.line(p.x - 9, p.y + i * 14 - 3 * i, p.x + 9, p.y + i * 14 + 3 * i)
		g.setColor(40, 26, 14, 255)
		g.circle('fill', p.x - 6, p.y + i * 14 - 2 * i, 1.5)
		g.circle('fill', p.x + 6, p.y + i * 14 + 2 * i, 1.5)
	end
end

local function splash(g, s)
	for i = 1, 26 do
		local a, d = i * 2.4, 4 + (i * 7) % 26
		g.setColor(116, 12, 12, 230)
		g.circle('fill', s.x + math.cos(a) * d, s.y + math.sin(a) * d, 1.5 + (i % 4))
	end
end

--- Le tas qui barre la porte, avec les images du jeu : un matelas et des cartons, puis des
-- flammes, puis le tout noirci. { image, dx, dy, angle, échelle }
local TAS = {
	{ 'bed_7', 0, 0, 0.12, 0.76 }, { 'cardboard_5', -7, -17, 0.3, 0.62 },
	{ 'cardboard_10', 7, -9, -0.5, 0.8 }, { 'Cardboard_2', -8, 4, 0.4, 0.9 },
	{ 'cardboard_9', 5, 13, 1.0, 0.72 }, { 'Cardboard_3', -4, 20, -0.3, 0.95 },
	{ 'cardboard_office_5', 10, 3, 0.8, 0.9 },
}

--- @return faux si aucune des images n'est là
local function pieces(g, p)
	local drawn = false
	local light = p.burnt and 77 or 255
	for _, one in ipairs(TAS) do
		local q = frame(one[1])
		if q then
			local w, h, k = tonumber(q.w) or 16, tonumber(q.h) or 16, one[5]
			local x, y = p.x + one[2], p.y + one[3]
			g.setColor(0, 0, 0, 110) -- ombre portée
			g.draw(q.texture, q.quad, x + 2, y + 2, one[4], k, k, w / 2, h / 2)
			g.setColor(light, light, light, 255)
			g.draw(q.texture, q.quad, x, y, one[4], k, k, w / 2, h / 2)
			drawn = true
		end
	end
	return drawn
end

local function heap(g, p, t)
	-- repli sans les images du jeu : des formes simples
	if not pieces(g, p) then
		g.setColor(8, 8, 10, 255)
		g.rectangle('fill', p.x - 15, p.y - 24, 30, 48)
		if p.burnt then g.setColor(24, 20, 18, 255) else g.setColor(112, 78, 46, 255) end
		g.rectangle('fill', p.x - 13, p.y - 22, 26, 44)
	end
	if p.burnt then
		g.setColor(214, 90, 40, 120 + math.floor(60 * math.sin(t * 5)))
		g.circle('fill', p.x - 4, p.y + 3, 3)
		return
	end
	if not p.fire then return end
	g.setColor(255, 255, 255, 255)
	flames.fire(g, p.x, p.y, t, 1, 9, 28, 13, 24)
	flames.smoke(g, p.x, p.y - 16, t, 1, 34)
end

--- Les touches à portée, avec l'invite du jeu : sa taille ne suit pas le zoom de la caméra.
-- Un repère porte hint = « E : lire ».
function world_view:hints()
	if not self.prompts then return end
	local list = {}
	for _, m in ipairs(self.model.markers or {}) do
		if m.hint then
			local key, text = m.hint:match('^(.-)%s*:%s*(.+)$')
			list[#list + 1] = { x = m.x, y = m.y, below = true, under = 14,
				rows = { { key or false, text or m.hint } } }
		end
	end
	self.prompts:show(list)
end

--- part : 'door' (tas, planches), 'set' (éclaboussures, gens, échelle), 'floor' (zone, repères
-- tout proches), 'marks' (repères sur le noir), nil : tout.
function world_view:draw(part)
	local m, g = self.model, love.graphics
	local t = love.timer.getTime()
	local width = g.getLineWidth()
	local previous = g.getFont and g.getFont()
	local shader = g.getShader and g.getShader()
	if g.setShader then g.setShader() end
	local function wants(name) return part == nil or part == name end
	if wants('door') then -- le tas et les planches barrent une porte : par-dessus elle
		if m.pile then
			heap(g, m.pile, t)
			if m.pile.fire and not m.pile.burnt then
				world_layer.emissive(g, function(pen) flames.fire(pen, m.pile.x, m.pile.y, t, 1, 9, 28, 13, 24) end, true)
			end
		end
		if m.boards then boards(g, m.boards) end
	end
	if wants('set') then
		for _, s in ipairs(m.splashes or {}) do splash(g, s) end
		for _, one in ipairs(m.people or {}) do
			one.unarmed = true
			person(g, one, t)
		end
		if m.ladder then ladder(g, m.ladder) end
		if m.steve then steve(g, m.steve, t) end
		-- la toiture de la planque, vue du dehors, et Steve dessus
		if m.roof then
			planque_roof.draw(g, m.roof)
			if m.roof.steve then steve(g, m.roof.steve, t) end
		end
	end
	-- un repère passe sur le noir, donc sur tout : près du joueur, il reste au sol
	local function close(one) return world_layer.near(one.x, one.y, 34) end
	if wants('floor') then
		if m.area then
			g.setLineWidth(3)
			g.setColor(236, 190, 80, 130 + math.floor(60 * math.sin(t * 3)))
			g.rectangle('line', m.area.x0, m.area.y0, m.area.x1 - m.area.x0, m.area.y1 - m.area.y0)
		end
		for _, one in ipairs(m.markers or {}) do
			if part and close(one) then marker(g, one) end
		end
	end
	if wants('marks') then
		world_layer.overlay(g, function()
			for _, one in ipairs(m.markers or {}) do
				if not (part and close(one)) then marker(g, one) end
			end
		end)
	end
	if g.setShader then g.setShader(shader) end
	g.setLineWidth(width)
	if previous then g.setFont(previous) end
	g.setColor(255, 255, 255, 255)
end

function world_view:attach()
	if self.drawer or self.broken or not (priorityRenderer and priorityRenderer.add) then return end
	local function paint(part)
		if self.broken then return end
		local ok, err = pcall(self.draw, self, part)
		if not ok then
			self.broken = true
			dlog('repères ERREUR : ' .. tostring(err))
			pcall(love.graphics.setColor, 255, 255, 255, 255)
		end
	end
	local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	local ok, objects = pcall(world_layer.attach, priorityRenderer, {
		{ base + world_view.DRAW_OFFSET, 'marks' }, { world_layer.DOOR, 'door' },
		{ world_layer.PEOPLE, 'set' }, { world_layer.GROUND, 'floor' } }, paint)
	if ok then self.drawer, self.drawers = objects[1], objects
	else self.broken = true; dlog('repères : ' .. tostring(objects)) end
end

function world_view:stop()
	if self.show then pcall(self.show, nil) end
	if self.prompts then pcall(self.prompts.clear, self.prompts) end
	if self.drawers then world_layer.detach(priorityRenderer, self.drawers) end
	self.drawer, self.model = nil, {}
end

return world_view
