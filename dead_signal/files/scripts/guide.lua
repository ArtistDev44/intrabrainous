-- DEAD SIGNAL — guidage de la carte ANTIDOTE : la direction générale, pas le chemin.
--
-- Le parcours est découpé en points nommés (guide.POINTS : carambolage, centre-ville,
-- barrage, pont, camp, portail, carte d'accès, escaliers et cartes d'étage, antidote,
-- puis le retour). La flèche du jeu (movePosIndicator) montre le chemin praticable vers le
-- prochain : elle vise le point le plus loin de ce chemin qu'on voit d'ici en ligne
-- droite. Elle n'entre donc jamais dans un mur, d'où qu'on la lise (tools/map_antidote/fleches.py).
-- Le chemin préfère la route A de la carte ; à qui est parti par un passage B, il montre le
-- plus court : la flèche ne le renvoie pas en arrière.
-- Le nom, la distance et la carte d'ensemble sont dessinés par scripts/guide_hud.lua.
-- Les étages sont posés à des endroits différents de la grille : un escalier est un saut
-- orienté. Si le point est à un autre étage, c'est l'escalier à prendre qui est visé.
-- Un point est passé quand sa scène est jouée ou sa carte en main, quand le joueur est à
-- l'étage où mène son escalier, ou quand un point plus loin l'est : aussi après un
-- chargement ou un saut du mode Debug.
-- Données : antidote_data.lua (guide, thoughts, floors), générées avec la carte.
local guide = {}

guide.PERIOD = 0.2      -- s entre deux mises à jour
guide.EASE = 10         -- par seconde : le point visé glisse, la flèche ne saute pas
guide.FAR = 10000       -- px : hors de toute vue de la caméra
guide.STAIRS = 20       -- coût d'un escalier : quatre cases à pied
guide.OFFA = 4          -- coût de plus par cellule hors de la route A (même valeur que audit.HORS_A)
guide.SNAP = 640        -- px : au-delà, le point visé change d'un coup, il ne glisse pas
guide.CELLS = 3000      -- cellules calculées par image : la carte entière (200 000) sans à-coup
guide.REACH = 480       -- px de chemin : la flèche ne vise pas plus loin
guide.WIDTH = 6         -- px de part et d'autre du trait qui doivent être libres
guide.PX_PER_METER = 32
guide.ARRIVAL = 400     -- px autour de l'arrivée d'un escalier sans scène ni étage

--- Le parcours, dans l'ordre. scene, key : ce qui le valide et le place (déclencheur ou
-- carte) ; link : escalier de floors.links ; stage : place prise dans guide.stages.
guide.POINTS = {
	{ id = 'carambolage', name = 'Pile-up', scene = 'ds_carambolage' },
	{ id = 'centre', name = 'Downtown', scene = 'ds_centre' },
	{ id = 'barrage', name = 'Army roadblock', scene = 'ds_barrage' },
	{ id = 'pont', name = 'Bridge', scene = 'ds_pont' },
	{ id = 'camp', name = 'Army camp', scene = 'ds_camp' },
	{ id = 'perimetre', name = 'Base gate', scene = 'ds_perimetre' },
	{ id = 'acces', name = 'Bunker access card', key = 'acces' },
	{ id = 'bunker', name = 'Bunker entrance', scene = 'ds_bunker' },
	{ id = 'quartiers', name = 'Living quarters card', key = 'quartiers' },
	{ id = 'etage1', name = 'Stairs to level -1', link = 'descend_1' },
	{ id = 'technique', name = 'Machine rooms card', key = 'technique' },
	{ id = 'etage2', name = 'Stairs to level -2', link = 'descend_2' },
	{ id = 'labo', name = 'Laboratory card', key = 'labo' },
	{ id = 'etage3', name = 'Stairs to level -3', link = 'descend_3' },
	{ id = 'antidote', name = 'Antidote', scene = 'ds_antidote' },
	{ id = 'evacuation', name = 'Evacuation card', key = 'evacuation' },
	{ id = 'monte', name = 'Freight elevator', link = 'monte_charge', card = 'evacuation' },
	{ id = 'securite', name = 'Security post', scene = 'ds_securite' },
	{ id = 'egouts', name = 'Sewer entrance', link = 'descente_egouts' },
	{ id = 'station', name = 'Water treatment station', scene = 'ds_station' },
	{ id = 'sortie', name = 'Sewer exit', link = 'sortie_egouts', scene = 'ds_retour' },
	{ id = 'steve', name = 'Steve', scene = 'ds_soin' },
}

--- Escalier à prendre quand le point est ailleurs : texte selon floors.links[].name.
guide.VIA = { monte_charge = 'lift', descente_egouts = 'sewers', sortie_egouts = 'exit' }

local BITS = {}
for value = 0, 15 do
	BITS[('%x'):format(value)] = { value >= 8, value % 8 >= 4, value % 4 >= 2, value % 2 >= 1 }
end

--- Prépare la grille. data : { w, h, cell, rows = { hexa }, doors = { { key, x0, y0, x1, y1 } },
-- stages = { { key = carte qui clôt l'étape, x, y (but en px), cx, cy (cellule d'arrivée) } },
-- links = { { ax, ay, bx, by } } : on passe de la cellule a à la cellule b, pas l'inverse }.
function guide.new(data)
	local self = { data = data, w = data.w, h = data.h, cell = data.cell, free = {}, near = {}, into = {}, hops = {}, off = {} }
	for y = 0, data.h - 1 do
		local row, base = data.rows[y + 1], y * data.w
		for i = 1, #row do
			local four = BITS[row:sub(i, i)]
			for k = 1, 4 do
				local x = (i - 1) * 4 + k - 1
				if x < data.w then self.free[base + x] = four[k] end
			end
		end
	end
	for y = 0, data.h - 1 do
		local row = (data.off or {})[y + 1]
		if row then
			local base = y * data.w
			for i = 1, #row do
				local four = BITS[row:sub(i, i)]
				for k = 1, 4 do
					local x = (i - 1) * 4 + k - 1
					if x < data.w and four[k] then self.off[base + x] = true end
				end
			end
		end
	end
	for y = 1, data.h - 2 do
		for x = 1, data.w - 2 do
			local i = y * data.w + x
			if self.free[i] and not (self.free[i - 1] and self.free[i + 1]
				and self.free[i - data.w] and self.free[i + data.w]) then self.near[i] = true end
		end
	end
	for _, link in ipairs(data.links or {}) do
		local a, b = link[2] * data.w + link[1], link[4] * data.w + link[3]
		self.hops[a] = true
		self.into[b] = self.into[b] or {}
		table.insert(self.into[b], a)
	end
	return setmetatable(self, { __index = guide })
end

--- Cellules fermées par les portes dont le joueur n'a pas la carte.
function guide:closed(owned)
	local shut = {}
	for _, door in ipairs(self.data.doors) do
		if not owned[door[1]] then
			for y = door[3], door[5] do
				for x = door[2], door[4] do shut[y * self.w + x] = true end
			end
		end
	end
	return shut
end

--- Distances à pied vers la cellule (cx, cy), par files de même distance (Dial).
-- 5 par pas droit, 7 en diagonale, 4 de plus contre un obstacle, guide.OFFA de plus hors de la route A. Calcul à poursuivre
-- avec spread : tout ce qui est à moins de job.level du but est définitif.
-- dist : table d'un calcul précédent à reprendre. Remplie d'avance (faux = hors
-- d'atteinte), elle ne grandit jamais en cours de partie : c'était l'à-coup.
function guide:flood(cx, cy, owned, dist)
	local start = cy * self.w + cx
	dist = dist or {}
	for i = 0, self.w * self.h - 1 do dist[i] = false end
	dist[start] = 0
	return { dist = dist, queue = { [0] = { start } }, shut = self:closed(owned), level = 0, left = 1 }
end

--- Poursuit le calcul d'environ `cells` cellules. @return vrai quand il est fini
function guide:spread(job, cells)
	local w, free, near, shut, into, off = self.w, self.free, self.near, job.shut, self.into, self.off
	off = job.off or off
	local dist, queue, level, left = job.dist, job.queue, job.level, job.left
	local steps = { { 1, 5 }, { -1, 5 }, { w, 5 }, { -w, 5 },
		{ w + 1, 7, 1, w }, { w - 1, 7, -1, w }, { -w + 1, 7, 1, -w }, { -w - 1, 7, -1, -w } }
	while left > 0 and cells > 0 do
		local list = queue[level]
		if list then
			queue[level] = nil
			left, cells = left - #list, cells - #list
			for n = 1, #list do
				local i = list[n]
				if dist[i] == level then
					for _, a in ipairs(into[i] or {}) do -- escaliers qui débouchent ici
						local d = level + guide.STAIRS
						if not dist[a] or d < dist[a] then
							dist[a] = d
							queue[d] = queue[d] or {}
							table.insert(queue[d], a)
							left = left + 1
						end
					end
					for s = 1, 8 do
						local step = steps[s]
						local j = i + step[1]
						if free[j] and not shut[j]
							and (s < 5 or (free[i + step[3]] and free[i + step[4]])) then
							local d = level + step[2] + (near[j] and 4 or 0) + (off[j] and guide.OFFA or 0)
							if not dist[j] or d < dist[j] then
								dist[j] = d
								local later = queue[d]
								if not later then later = {}; queue[d] = later end
								later[#later + 1] = j
								left = left + 1
							end
						end
					end
				end
			end
		end
		level = level + 1
	end
	job.level, job.left = level, left
	return left <= 0
end

--- Le calcul entier d'un coup : au chargement seulement, pas pendant la partie.
function guide:field(cx, cy, owned)
	local job = self:flood(cx, cy, owned)
	self:spread(job, math.huge)
	return job.dist
end

--- Cellule accessible la plus proche d'un point en px, ou nil.
function guide:cellAt(dist, px, py)
	local cx, cy = math.floor(px / self.cell), math.floor(py / self.cell)
	local best, found
	for y = cy - 5, cy + 5 do
		for x = cx - 5, cx + 5 do
			if x >= 0 and x < self.w and dist[y * self.w + x] then
				local gap = (x - cx) ^ 2 + (y - cy) ^ 2
				if not best or gap < best then best, found = gap, y * self.w + x end
			end
		end
	end
	return found
end

--- Cellule libre la plus proche d'un point en px (40 cellules au plus), ou nil.
function guide:freeCell(px, py)
	local cx, cy = math.floor(px / self.cell), math.floor(py / self.cell)
	for r = 0, 40 do
		local best, found
		for y = cy - r, cy + r do
			for x = cx - r, cx + r do
				if math.max(math.abs(x - cx), math.abs(y - cy)) == r and x >= 0 and x < self.w
					and self.free[y * self.w + x] then
					local gap = (x - cx) ^ 2 + (y - cy) ^ 2
					if not best or gap < best then best, found = gap, y * self.w + x end
				end
			end
		end
		if found then return found end
	end
end

--- Centre d'une cellule, en px.
function guide:center(i)
	return (i % self.w + 0.5) * self.cell, (math.floor(i / self.w) + 0.5) * self.cell
end

--- Chemin qui descend le champ depuis la cellule `start`, jusqu'au but ou au premier
-- escalier. @return liste de cellules, vrai s'il finit sur un escalier
function guide:trace(dist, start)
	local w, here, path = self.w, start, { start }
	while dist[here] > 0 do
		local best, nextCell = dist[here], nil
		for dy = -w, w, w do
			for dx = -1, 1 do
				local d = dist[here + dy + dx]
				if d and d < best then best, nextCell = d, here + dy + dx end
			end
		end
		if not nextCell then return path, self.hops[here] == true end
		here = nextCell
		path[#path + 1] = here
	end
	return path, false
end

--- La droite de (ax, ay) à (bx, by) est-elle praticable, sur une largeur de guide.WIDTH de
-- part et d'autre ? Les premiers pas sont ignorés : le joueur touche souvent un mur.
function guide:sight(shut, ax, ay, bx, by, width)
	local dx, dy = bx - ax, by - ay
	local length = math.sqrt(dx * dx + dy * dy)
	if length < 1 then return true end
	width = width or guide.WIDTH
	local nx, ny = -dy / length * width, dx / length * width
	local w, cell, free = self.w, self.cell, self.free
	local function open(x, y)
		local i = math.floor(y / cell) * w + math.floor(x / cell)
		return free[i] and not shut[i]
	end
	for d = 12, length, 3 do
		local x, y = ax + dx * d / length, ay + dy * d / length
		if not (open(x, y) and open(x + nx, y + ny) and open(x - nx, y - ny)) then return false end
	end
	return true
end

--- Où viser depuis (px, py) : la cellule du chemin la plus lointaine (guide.REACH au plus)
-- qu'on voit en ligne droite ; à défaut, à quelques pas sur le chemin. @return son rang
function guide:aim(path, shut, px, py)
	local reach = math.min(#path, math.floor(guide.REACH / self.cell) + 1)
	for _, width in ipairs({ guide.WIDTH, 0 }) do -- passage étroit : le trait seul
		for k = reach, 2, -1 do
			local x, y = self:center(path[k])
			if self:sight(shut, px, py, x, y, width) then return k end
		end
	end
	return math.min(#path, 2)
end

--- Les points du parcours, placés d'après les données de la carte. Celui dont la donnée
-- manque est absent. @param story antidote_data (guide, thoughts, floors)
function guide.points(story)
	local data, list = story.guide, {}
	local plan = guide.new(data)
	for _, point in ipairs(guide.POINTS) do
		local x, y, link
		if point.link then
			for _, l in ipairs(story.floors and story.floors.links or {}) do
				if l.name == point.link then link, x, y = l, (l.x0 + l.x1) / 2, (l.y0 + l.y1) / 2 end
			end
		else
			for _, stage in ipairs(data.stages) do
				if (point.key and stage.key == point.key) or (point.scene and stage.scene == point.scene) then
					x, y = stage.x, stage.y
				end
			end
			for _, t in ipairs(not x and story.thoughts or {}) do
				if t.scene == point.scene then x, y = (t.x0 + t.x1) / 2, (t.y0 + t.y1) / 2; break end
			end
		end
		local free = x and plan:freeCell(x, y)
		if free then
			local copy = { id = point.id, name = point.name, key = point.key, scene = point.scene,
				card = point.card, link = link, x = x, y = y, cx = free % plan.w, cy = math.floor(free / plan.w) }
			list[#list + 1] = copy
		end
	end
	return list
end

--- Points réduits aux étapes (données sans récit : essais).
function guide.stagePoints(stages)
	local list = {}
	for i, s in ipairs(stages) do
		list[i] = { id = s.key or s.scene, name = s.key or s.scene, key = s.key, scene = s.scene,
			x = s.x, y = s.y, cx = s.cx, cy = s.cy }
	end
	return list
end

--- Dernier point validé : par ce qui est sauvegardé (scènes, cartes), et par la place du
-- joueur (escaliers). levelOf(x, y) : étage d'une position, ou nil.
-- @return rang par les sauvegardes, rang par la place (0 = aucun)
function guide.progress(points, owned, played, x, y, levelOf)
	local saved, here = 0, 0
	local level = levelOf and levelOf(x, y)
	for i, point in ipairs(points) do
		if (point.key and owned[point.key]) or (point.scene and played(point.scene)) then saved = i end
		local link = point.link
		if link and levelOf then
			local done
			if point.card then -- monte-charge : la carte en main et plus au labo
				done = owned[point.card] and level ~= levelOf((link.x0 + link.x1) / 2, (link.y0 + link.y1) / 2)
			elseif link.to then
				done = level == link.to
			elseif played('ds_antidote') then
				-- Le retour seulement : à l'aller, on passe à côté de la sortie des égouts, qui
				-- débouche près de la planque. La flèche repartait alors vers Steve.
				local arrival = levelOf(link.x, link.y)
				done = (arrival and level == arrival) or (link.x - x) ^ 2 + (link.y - y) ^ 2 < guide.ARRIVAL ^ 2
			end
			if done then here = i end
		end
	end
	return saved, here
end

--- Étape en cours : la première qui n'est pas finie. Une étape finit avec sa carte
-- (key) ou sa cinématique (scene) ; skip = scène plus loin sur le chemin qui en dispense.
function guide.stageIndex(stages, owned, played)
	for i, stage in ipairs(stages) do
		if not ((stage.key and owned[stage.key]) or (stage.skip and played(stage.skip))
			or (stage.scene and played(stage.scene))) then return i end
	end
	return #stages + 1
end

--- Gestionnaire des repères du jeu. Il n'est pas ouvert aux mods, mais il s'inscrit
-- dans gameStateService, qui l'est, dès qu'un repère existe.
local function findIndicator(states)
	for _, state in ipairs(states.states or {}) do
		if type(state.movePositions) == 'table' and state.addPosition then return state end
	end
end

local running -- état inscrit dans gameStateService : un seul à la fois

--- Fait viser à la flèche du jeu le prochain point. La cinématique d'introduction pose
-- un repère ordinaire (action mark_position, voir recit.py) ; on l'adopte et on déplace
-- sa cible. Le jeu le sauvegarde et le restaure lui-même.
-- env : { states = gameStateService, player = fonction -> joueur, scenes = cutscene,
-- active = fonction -> la carte est-elle encore chargée ?, data = story.guide,
-- points = guide.points(story) (défaut : les étapes), levelOf = floors.of,
-- show = fonction(vue, plan, joueur) -> affichage (guide_hud), log }.
-- Une panne retire la flèche, jamais la partie. @return l'état inscrit, ou nil
function guide.start(env)
	local data, states, log = env.data, env.states, env.log or function() end
	if not (data and states and states.addState) then return nil end
	if running then states:removeState(running, true); running = nil end
	local self, state = guide.new(data), {}
	local points = env.points or guide.stagePoints(data.stages)
	local indicator, marker, job, goalX, goalY, atGoal
	-- le plus court, sans préférence : calculé dès qu'on quitte la route A. Sa table est
	-- remplie au chargement : grandir en pleine partie ferait un à-coup.
	local short, shortDist = nil, {}
	for i = 0, data.w * data.h - 1 do shortDist[i] = false end
	local index, saved, passed, keysID = nil, 0, 0, nil
	local stairX, stairY -- l'escalier à prendre, quand le point est à un autre étage
	local wait, stopped = 0, false

	local function stop()
		stopped = true
		states:removeState(state)
		if running == state then running = nil end
		if env.show then env.show(nil) end
	end
	local function keysOf(player)
		local keys, id = {}, {}
		local function add(key)
			if key and not keys[key] and player:hasKey(key) then keys[key] = true; id[#id + 1] = key end
		end
		for _, stage in ipairs(data.stages) do add(stage.key) end
		for _, point in ipairs(points) do add(point.key) end
		for _, door in ipairs(data.doors) do add(door[1]) end
		return keys, table.concat(id, ' ')
	end
	local function played(id) return env.scenes:hasPlayedCutsceneID(id) end

	local function adopt()
		indicator = findIndicator(states) or indicator
		if not indicator then return nil end -- l'introduction n'a pas encore posé de repère
		for _, handler in ipairs(indicator.movePositions) do
			if handler == marker then return marker end
		end
		-- Le repère de l'introduction a déjà sa croix au sol, que le jeu figerait : on le
		-- remplace par le nôtre (world/move_position_indicator.lua:516 removePosition).
		local old = indicator.movePositions[1]
		marker = indicator:addPosition(goalX, goalY, -1, 0)
		if not marker then return nil end
		if old then indicator:removePosition(old) end
		marker.x, marker.y = goalX, goalY
		marker.update = function() return not stopped end        -- la distance au joueur ne l'efface plus
		-- Pas de marque au sol (le cercle barré) : la flèche suffit. getShowMarker faux dès
		-- le premier dessin, le jeu ne la crée jamais (gui/hud/move_position_indicator.lua:55).
		marker.getShowMarker = function() return false end
		marker.getPos = function(self)
			if atGoal then return self.x, self.y end
			local px, py = env.player():getCenter()
			local dx, dy = self.x - px, self.y - py
			local gap = math.sqrt(dx * dx + dy * dy)
			if gap < 1 then return px + guide.FAR, py end
			return px + dx / gap * guide.FAR, py + dy / gap * guide.FAR
		end
		return marker
	end

	--- Vise depuis le joueur, le long du chemin qui descend le champ.
	local function route(point, dist, shut, cell, px, py)
		local path, stair = self:trace(dist, cell)
		local k = self:aim(path, shut, px, py)
		goalX, goalY = self:center(path[k])
		atGoal = k == #path
		if atGoal and not stair and self:sight(shut, px, py, point.x, point.y) then goalX, goalY = point.x, point.y end
		if stair then stairX, stairY = self:center(path[#path]) else stairX, stairY = nil, nil end
	end

	local function think(dt)
		local player = env.player()
		if not (player and player.getCenter) then return end
		if job and not job.ready then
			job.ready = self:spread(job.work, guide.CELLS)
		elseif short and not short.ready then
			short.ready = self:spread(short.work, guide.CELLS)
		end
		wait = wait - dt
		if wait <= 0 then
			wait = guide.PERIOD
			local px, py = player:getCenter()
			local keys, id = keysOf(player)
			local bySave, byPlace = guide.progress(points, keys, played, px, py, env.levelOf)
			if bySave < saved then passed = 0 end -- retour en arrière voulu : saut du mode Debug
			saved = bySave
			passed = math.max(passed, byPlace)
			local now = math.max(saved, passed) + 1
			local point = points[now]
			if not point then return stop() end -- histoire finie : la flèche s'en va
			if now ~= index or id ~= keysID then
				if now ~= index then log('guide : point ' .. now .. ' (' .. tostring(point.id) .. ')') end
				index, keysID, stairX = now, id, nil
				local work = self:flood(point.cx, point.cy, keys, job and job.dist)
				job = { dist = work.dist, work = work, ready = false }
				short = nil
			end
			local cell = self:cellAt(job.dist, px, py)
			-- le calcul part du but : dès qu'il a dépassé le joueur, sa route est connue
			if cell and (job.ready or job.dist[cell] < job.work.level) then
				local use = job
				if self.off[cell] then
					if not short then
						local work = self:flood(point.cx, point.cy, keys, shortDist)
						work.off, shortDist = {}, work.dist
						short = { dist = work.dist, work = work, ready = false }
					end
					local free = short.dist[cell]
					if free and (short.ready or free < short.work.level) then use = short end
				end
				route(point, use.dist, use.work.shut, cell, px, py)
			elseif job.ready then -- hors d'atteinte : tout droit
				stairX = nil
				goalX, goalY, atGoal = point.x, point.y, true
			end
		end
		if goalX and adopt() then
			local far = math.abs(goalX - marker.x) + math.abs(goalY - marker.y) > guide.SNAP
			local k = far and 1 or math.min(1, dt * guide.EASE)
			marker.x, marker.y = marker.x + (goalX - marker.x) * k, marker.y + (goalY - marker.y) * k
			if env.show then
				local point = points[index]
				local px, py = player:getCenter()
				-- la carte d'ensemble et la distance : le point suivant, ou l'escalier qui y mène
				local x, y, via = point.x, point.y, nil
				if stairX then
					x, y = stairX, stairY
					via = 'stairs'
					for _, p in ipairs(points) do
						local l = p.link
						if l and x >= l.x0 - self.cell and x <= l.x1 + self.cell
							and y >= l.y0 - self.cell and y <= l.y1 + self.cell then via = guide.VIA[l.name] or via end
					end
				end
				local meters = math.sqrt((x - px) ^ 2 + (y - py) ^ 2) / guide.PX_PER_METER
				env.show({ id = point.id, name = point.name, via = via, x = x, y = y,
					meters = math.floor(meters / 5 + 0.5) * 5 }, self, player)
			end
		end
	end

	function state:update(dt)
		if not env.active() then return stop() end
		local ok, err = pcall(think, tonumber(dt) or 0)
		if not ok then log('guide arrêté : ' .. tostring(err)); stop() end
	end
	running = state
	states:addState(state)
	return state
end

return guide
