-- Pilote le vrai scripts/guide.lua sur les données de la carte, et note ce que la flèche montre.
-- Appelé par fleches.py : luajit fleches.lua <dossier files> <sortie> [guide.lua] [essais]
-- essais : « etape x y » par ligne, places de plus où poser le joueur (voies B, écarts).
-- Sortie : « R etape x y » (chemin de référence), « S etape genre x y cible_x cible_y d0 d1 ».
local files, out, source, extra = arg[1], arg[2], arg[3], arg[4]
package.path = files .. '/?.lua;' .. package.path
_G.print = function() end
local guide = source and source ~= '' and dofile(source) or require('scripts/guide')
local story = require('scripts/antidote_data')
local data = story.guide
local points, plan = guide.points(story), guide.new(data)
local f = assert(io.open(out, 'w'))

local extras = {}
if extra then
	for line in io.lines(extra) do
		local n, x, y = line:match('(%d+) ([%d.]+) ([%d.]+)')
		n = tonumber(n)
		extras[n] = extras[n] or {}
		table.insert(extras[n], { tonumber(x), tonumber(y) })
	end
end

local keys = {}
local room = story.thoughts[1] -- la chambre de Steve : la scène d'introduction, au départ
local x, y = (room.x0 + room.x1) / 2, (room.y0 + room.y1) / 2
local used
for n, point in ipairs(points) do
	local px, py = x, y
	local handler = { x = 0, y = 0, update = function() return true end }
	-- le guide crée son repère à la place de celui de l'introduction, comme dans le jeu
	local indicator = { movePositions = { handler },
		addPosition = function(self) local new = {}; self.movePositions[#self.movePositions + 1] = new; return new end,
		removePosition = function(self, old)
			for i, v in ipairs(self.movePositions) do if v == old then table.remove(self.movePositions, i) break end end
		end }
	local job
	local service = { states = {}, addState = function(self, s) self.states[#self.states + 1] = s end,
		removeState = function() end }
	service.states[1] = indicator
	local state = guide.start({ states = service, data = data, points = { point },
		player = function() return { getCenter = function() return px, py end, hasKey = function(_, k) return keys[k] end } end,
		scenes = { hasPlayedCutsceneID = function() return false end }, active = function() return true end,
		log = function(m) if m:find('arrêté') then io.stderr:write(m, '\n') end end })
	local function tick(count) for _ = 1, count do state:update(1 / 30) end end

	-- chemin de référence, escaliers compris
	used = plan:field(point.cx, point.cy, keys)
	local free = plan:flood(point.cx, point.cy, keys) -- le plus court, sans préférence pour la route A
	free.off = {}
	plan:spread(free, math.huge)
	free = free.dist
	local warm = false
	local legs, cell = {}, plan:cellAt(used, x, y)
	assert(cell, 'étape ' .. point.id .. ' : pas de chemin')
	for _ = 1, 8 do
		local path, stair = plan:trace(used, cell)
		legs[#legs + 1] = path
		if not stair then break end
		local last = path[#path]
		for _, l in ipairs(data.links) do
			if l[2] * plan.w + l[1] == last then cell = l[4] * plan.w + l[3] end
		end
	end

	local function sample(kind, sx, sy)
		px, py = sx, sy
		local mark = indicator.movePositions[1] -- celui du jeu, puis celui du guide
		mark.x, mark.y = -1e9, -1e9
		tick(9)
		mark = indicator.movePositions[1]
		if not mark.x or mark.x < -1e8 then tick(600); mark = indicator.movePositions[1] end
		if not mark.x or mark.x < -1e8 then return end
		tick(30)
		local at = plan:cellAt(used, sx, sy)
		if at and plan.off[at] and not warm then warm = true; tick(1200) end -- le second champ se calcule
		local here = plan:cellAt(used, sx, sy)
		if not here then return end
		local tx, ty = mark.x, mark.y
		local dx, dy = tx - sx, ty - sy
		local gap = math.sqrt(dx * dx + dy * dy)
		if gap < 24 then return end
		local step = math.min(48, gap)
		local there = plan:cellAt(used, sx + dx / gap * step, sy + dy / gap * step)
		-- avancer : d'après la route A, ou d'après le plus court pour qui l'a quittée
		local ahead = there and (used[there] < used[here] or (plan.off[here] and free[there] < free[here]))
		f:write(('S %s %s %.0f %.0f %.0f %.0f %d\n'):format(point.id, kind, sx, sy, tx, ty, ahead and 1 or 0))
	end

	for _, path in ipairs(legs) do
		for i, c in ipairs(path) do
			local cx, cy = plan:center(c)
			if i % 4 == 1 then f:write(('R %s %.0f %.0f\n'):format(point.id, cx, cy)) end
			if i % 6 == 1 then sample('route', cx, cy) end
		end
	end
	for _, e in ipairs(extras[n] or {}) do
		if plan:cellAt(used, e[1], e[2]) then sample('ecart', e[1], e[2]) end
	end

	-- la place d'où part l'étape suivante
	local last = legs[#legs]
	x, y = plan:center(last[#last])
	if point.link then x, y = point.link.x, point.link.y end
	if point.key then keys[point.key] = true end
	if point.scene == 'ds_antidote' then keys.evacuation = true end
end
f:close()
