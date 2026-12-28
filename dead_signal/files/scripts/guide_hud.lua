-- DEAD SIGNAL — l'affichage du guidage sur ANTIDOTE (scripts/guide.lua) : à la demande (touche M, jamais proposée à l'écran), une carte de
-- l'étage ou de la ville, avec le joueur et ce seul point, sans chemin.
-- La carte est tirée de la grille praticable du guide : la zone reliée à pied au joueur,
-- sans les escaliers, simplifiée (voitures et meubles effacés). Une image par zone,
-- calculée à la première ouverture puis gardée.
-- Comme le compte de Steve, rien ne s'affiche sans image de jeu récente (pause, menu).
local guide_hud = {}

local ui_tint = require('scripts/ui_tint')
local hud_overlay = require('scripts/hud_overlay')
local mod_keys = require('scripts/mod_keys')

guide_hud.KEYS = { 'm', 'n', 'j' } -- la première que le joueur n'a pas attribuée dans le jeu
guide_hud.INPUT_DEPTH = 389
guide_hud.LAYER_PRIORITY = 100002
guide_hud.PIXELS = 420          -- largeur visée de l'image de la zone
guide_hud.HOLE = 60             -- blocs : un obstacle plus petit est effacé
guide_hud.MARGIN = 3            -- blocs vides autour
guide_hud.FILL = { 74, 76, 74, 235 }
guide_hud.EDGE = { 184, 180, 168, 255 }

local view, plan, actor, seen = nil, nil, nil, 0
local shown, layer, handler = false, nil, nil
local images, hidden, log = {}, nil, function() end
local key = 'm'

local function tr(k, default) return _T and _T(k, default) or default end

--- La zone reliée à pied à la cellule `start`, en blocs de k x k cellules.
-- @return { w, h, k, x0, y0 (cellule du coin), pix = { [i] = 1 sol, 2 bord }, cells = { [cellule] = true } }
function guide_hud.outline(grid, start)
	local free, gw = grid.free, grid.w
	local cells, list = { [start] = true }, { start }
	local x0, y0, x1, y1 = start % gw, math.floor(start / gw), start % gw, math.floor(start / gw)
	local i = 1
	while list[i] do
		local c = list[i]
		local cx, cy = c % gw, math.floor(c / gw)
		x0, x1 = math.min(x0, cx), math.max(x1, cx)
		y0, y1 = math.min(y0, cy), math.max(y1, cy)
		for side = 1, 4 do
			local n = c + (side == 1 and 1 or side == 2 and -1 or side == 3 and gw or -gw)
			if free[n] and not cells[n] then cells[n] = true; list[#list + 1] = n end
		end
		i = i + 1
	end
	local k = math.max(1, math.ceil(math.max(x1 - x0 + 1, y1 - y0 + 1) / guide_hud.PIXELS))
	local m = guide_hud.MARGIN
	x0, y0 = x0 - m * k, y0 - m * k
	local w, h = math.floor((x1 - x0) / k) + 1 + m, math.floor((y1 - y0) / k) + 1 + m
	local count, solid = {}, {}
	for n = 1, #list do
		local c = list[n]
		local b = math.floor((math.floor(c / gw) - y0) / k) * w + math.floor((c % gw - x0) / k)
		count[b] = (count[b] or 0) + 1
	end
	for b, n in pairs(count) do
		if n >= k * k * 0.4 then solid[b] = true end
	end
	-- les petits trous (voitures, meubles, piliers) se referment
	local done = {}
	for b = 0, w * h - 1 do
		if not solid[b] and not done[b] then
			done[b] = true
			local hole, j, border = { b }, 1, false
			while hole[j] do
				local c = hole[j]
				local x, y = c % w, math.floor(c / w)
				if x == 0 or y == 0 or x == w - 1 or y == h - 1 then border = true end
				for side = 1, 4 do
					if not ((side == 1 and x == w - 1) or (side == 2 and x == 0)) then
						local n = c + (side == 1 and 1 or side == 2 and -1 or side == 3 and w or -w)
						if n >= 0 and n < w * h and not solid[n] and not done[n] then
							done[n] = true; hole[#hole + 1] = n
						end
					end
				end
				j = j + 1
			end
			if not border and #hole < guide_hud.HOLE then
				for _, c in ipairs(hole) do solid[c] = true end
			end
		end
	end
	local pix = {}
	for b = 0, w * h - 1 do
		if solid[b] then
			pix[b] = (solid[b - 1] and solid[b + 1] and solid[b - w] and solid[b + w]) and 1 or 2
		end
	end
	return { w = w, h = h, k = k, x0 = x0, y0 = y0, pix = pix, cells = cells }
end

local function build(start)
	for _, zone in ipairs(images) do
		if zone.cells[start] then return zone end
	end
	local zone = guide_hud.outline(plan, start)
	local data = love.image.newImageData(zone.w, zone.h)
	for b, kind in pairs(zone.pix) do
		local c = kind == 1 and guide_hud.FILL or guide_hud.EDGE
		-- setPixel n'est pas ramené en 0-255 par le jeu (engine/extralove.lua) : 0-1
		data:setPixel(b % zone.w, math.floor(b / zone.w), c[1] / 255, c[2] / 255, c[3] / 255, c[4] / 255)
	end
	zone.image = love.graphics.newImage(data)
	zone.image:setFilter('linear', 'linear')
	images[#images + 1] = zone
	return zone
end

local function font(role)
	return fonts.get('pixellari' .. hud_overlay.FONTS[role])
end

local function put(g, text, x, y, f, color, outline)
	local dark = hud_overlay.COLORS.outline
	g.setFont(f)
	g.setColor(dark[1], dark[2], dark[3], 230)
	for dx = -outline, outline, outline do
		for dy = -outline, outline, outline do
			if dx ~= 0 or dy ~= 0 then g.print(text, x + dx, y + dy) end
		end
	end
	g.setColor(color[1], color[2], color[3], 255)
	g.print(text, x, y)
end

--- Point (px monde) -> écran, dans le cadre { x, y, s } d'une zone.
local function place(zone, box, x, y)
	local cell = plan.cell * zone.k
	return box.x + (x / cell - zone.x0 / zone.k) * box.s, box.y + (y / cell - zone.y0 / zone.k) * box.s
end

local function drawMap(g, outline)
	local px, py = actor:getCenter()
	local start = plan:freeCell(px, py)
	if not start then return end
	local zone = build(start)
	local w, h, colors = g.getWidth(), g.getHeight(), hud_overlay.COLORS
	local s = math.min(w * 0.8 / zone.w, h * 0.72 / zone.h)
	local box = { x = math.floor((w - zone.w * s) / 2), y = math.floor((h - zone.h * s) / 2), s = s }
	local title = tr('ds_guide_overview', 'Overview')
	local big, small = font('sub'), font('label')
	g.setColor(8, 8, 10, 225)
	g.rectangle('fill', box.x - 12 * outline, box.y - big:getHeight() - 8 * outline,
		zone.w * s + 24 * outline, zone.h * s + big:getHeight() + small:getHeight() + 18 * outline)
	g.setColor(255, 255, 255, 255)
	g.draw(zone.image, box.x, box.y, 0, s, s)
	put(g, title, box.x, box.y - big:getHeight() - 4 * outline, big, colors.text, outline)
	local bound = mod_keys.bound('guideMap')
	local close = (bound and mod_keys.name(bound) or key:upper()) .. '  ' .. tr('ds_guide_close', 'Close')
	put(g, close, box.x, box.y + zone.h * s + 4 * outline, small, colors.dim, outline)
	-- le prochain point, s'il est dans cette zone
	local goal = plan:freeCell(view.x, view.y)
	if goal and zone.cells[goal] then
		local gx, gy = place(zone, box, view.x, view.y)
		local pulse = 1 + 0.2 * math.sin(love.timer.getTime() * 4)
		local r = 6 * outline * pulse
		g.setColor(8, 8, 10, 255)
		g.polygon('fill', gx, gy - r - outline * 2, gx + r + outline * 2, gy, gx, gy + r + outline * 2, gx - r - outline * 2, gy)
		g.setColor(228, 74, 58, 255)
		g.polygon('fill', gx, gy - r, gx + r, gy, gx, gy + r, gx - r, gy)
		local name = tr('ds_guide_' .. view.id, view.name)
		local tx = math.max(box.x, math.min(box.x + zone.w * s - small:getWidth(name), gx - small:getWidth(name) / 2))
		put(g, name, tx, gy + r + 3 * outline, small, colors.text, outline)
	end
	-- le joueur : une flèche dans le sens du regard
	local x, y = place(zone, box, px, py)
	local ok, angle = pcall(function() return actor:getViewAngleRad() end)
	angle = ok and tonumber(angle) or 0
	local function tip(a, r) return x + math.cos(angle + a) * r, y + math.sin(angle + a) * r end
	local function arrow(r)
		local ax, ay = tip(0, r)
		local bx, by = tip(2.5, r)
		local cx, cy = tip(-2.5, r)
		g.polygon('fill', ax, ay, bx, by, cx, cy)
	end
	g.setColor(8, 8, 10, 255); arrow(10 * outline)
	g.setColor(120, 220, 255, 255); arrow(7 * outline)
end

local function visible()
	if not view or love.timer.getTime() - seen > hud_overlay.STALE_AFTER or game.hudHidden then return false end
	if cutscene and cutscene.state and cutscene.state:getCutscene() then return false end
	return not (hidden and hidden())
end

local function draw()
	if not visible() then
		hud_overlay.rightTop = nil
		return
	end
	local g = love.graphics
	local previous = g.getFont and g.getFont() or nil
	if g.setBlendMode then g.setBlendMode('alpha', 'alphamultiply') end
	local h = g.getHeight()
	local outline = math.max(1, math.floor(h / 540 + 0.5))
	-- ni nom ni distance en coin : ils recouvraient l'argent du jeu, la flèche suffit
	hud_overlay.rightTop = nil
	if shown then drawMap(g, outline) end
	g.setColor(255, 255, 255, 255)
	if previous then g.setFont(previous) end
end

--- Une panne ne retire que l'affichage.
local function drawLayer(self)
	if self.broken then return end
	local ok, err = pcall(ui_tint.draw, draw)
	if not ok then
		self.broken = true
		log('guide, affichage retiré : ' .. tostring(err))
	end
end

local function freeKey()
	for _, candidate in ipairs(guide_hud.KEYS) do
		local ok, command = pcall(function() return keyBinding.assignedKeys[candidate] end)
		if not (ok and command) then return candidate end
	end
	return guide_hud.KEYS[1]
end

--- Reçoit la vue du guide à chaque image de jeu ; nil : plus de guidage.
local function show(newView, grid, player)
	if not newView then
		view, shown, actor = nil, false, nil
		if handler then pcall(function() inputService:removeHandler(handler) end); handler = nil end
		return
	end
	view, plan, actor, seen = newView, grid, player, love.timer.getTime()
end

--- @param env { log, hidden = fonction -> vrai quand un autre mode guide (Fuite) }
-- @return la fonction d'affichage à donner à guide.start, ou nil (rien à dessiner)
function guide_hud.start(env)
	log, hidden = env.log or log, env.hidden
	view, shown, images = nil, false, {}
	local ok, err = pcall(function()
		local okText, why = pcall(require, 'localization/guide')
		if not okText then log('guide, textes anglais seulement : ' .. tostring(why)) end
		key = freeKey()
		if handler then inputService:removeHandler(handler) end
		handler = {
			handleKeyPress = function(_, pressed)
				if not mod_keys.matches('guideMap', pressed, key) or not visible() then return false end
				shown = not shown
				return true
			end,
			handleMouseClick = function(_, button)
				if mod_keys.bound('guideMap') ~= button or not visible() then return false end
				shown = not shown
				return true
			end,
			handleKeyRelease = function() return false end,
		}
		inputService:addHandler(handler, guide_hud.INPUT_DEPTH)
		-- Jamais retirée : une couche ôtée pendant un chargement fait planter le jeu (hud_overlay.lua).
		layer = layer or { LAYER_PRIORITY = guide_hud.LAYER_PRIORITY, draw = drawLayer }
		layerRenderer:addLayer(layer)
	end)
	if not ok then log('guide, affichage impossible : ' .. tostring(err)); return nil end
	return show
end

return guide_hud
