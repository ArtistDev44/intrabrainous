-- Campagne SOURDINE : le chapitre 1 parcouru sur la vraie grille de la carte. Un joueur simulé
-- ne fait que suivre la flèche et rester sur ce qu'elle montre : chaque scène doit se terminer
-- sans traverser un mur. Le jeu et les infectés ne sont pas simulés.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return love_clock() end } }
_G.translation = { addBulk = function() end, defaultTexts = { en = {}, fr = {} } }
_G._T = function(_, default) return default end

local finished = 0
_G.game = { difficulty = { id = 'throwback' }, finishLevel = function() finished = finished + 1 end }
local player = { x = 160, y = 992, keys = {}, setPos = function(self, x, y) self.x, self.y = x, y end,
	getCenter = function(self) return self.x, self.y end, isDead = function() return false end,
	hasKey = function(self, id) return self.keys[id] == true end, addKey = function(self, id) self.keys[id] = true end,
	state = { id = 'player_main_state' } }
local clock, handler, loaded = 1000, nil, nil
love_clock = function() return clock end
_G.getPlayerActor = function() return player end
_G.inputService = { addHandler = function(_, h) handler = h end, removeHandler = function() end }
_G.camera = { clearCameraApproachActions = function() end, setPosition = function() end }
_G.cutscene = { state = { getCutscene = function() end } }
_G.sound = { playWorld = function() end }
game.loadMap = function(id) loaded = id end

local arrow
package.loaded['scripts/exit_arrow'] = { new = function()
	return { sync = function(_, _, at) arrow = at end, release = function() arrow = nil end }
end }
package.loaded['scripts/steve_sniper'] = { INPUT_DEPTH = 389, getState = function() end }
package.loaded['scripts/radio'] = { checkpoint = function() end }
package.loaded['scripts/bonus_window'] = { canOpen = function() return true end }
package.loaded['scripts/hud'] = { message = function() end }
package.loaded['scripts/log'] = { write = function() end }
package.loaded['scripts/antidote_data'] = {}
package.loaded['scripts/global_mode'] = { isWalkable = function() return true end }
local screens = {}
package.loaded['scripts/intro'] = { show = function(lines) screens[#screens + 1] = lines[1].key return true end,
	isShowing = function() return false end }
package.loaded['scripts/sourdine_bosses'] = { morts = {}, finis = {}, arreter = function() end,
	update = function() end, lancer = function(_, id, o) o.surEvenement('arrive'); package.loaded['scripts/sourdine_bosses'].finis[id] = true return true end,
	termine = function(id) return package.loaded['scripts/sourdine_bosses'].finis[id] == true end }
package.loaded['scripts/sourdine_art'] = { INTRO = { { key = 'i1' } }, INTRO2 = { { key = 'i2' } }, INTRO3 = { { key = 'i3' } }, BITE = { { key = 'bite' } } }
package.loaded['scripts/mod_keys'] = { label = function() return 'I' end, bound = function() end,
	name = tostring, matches = function() return false end }
local seen
package.loaded['scripts/guide_hud'] = { start = function() return function(view) seen = view or seen end end }

-- un love.graphics muet : les repères et la consigne doivent se dessiner sans erreur
local drawn = 0
local faceMeta = { __index = function() return function() return 10 end end }
local face = setmetatable({ getWrap = function() return 100, { 'a', 'b' } end }, faceMeta)
_G.fonts = { get = function() return face end }
love.graphics = setmetatable({ getWidth = function() return 1920 end, getHeight = function() return 1080 end, getFont = function() return face end, getLineWidth = function() return 1 end,
	getShader = function() end, print = function() drawn = drawn + 1 end }, { __index = function() return function() end end })
_G.getScreenWidth, _G.getScreenHeight = function() return 1920 end, function() return 1080 end
local layers = {}
_G.layerRenderer = { addLayer = function(_, l) layers[#layers + 1] = l end }

-- Les touches à portée passent par l'invite du jeu : on compte celles qui sont demandées.
package.loaded['scripts/key_prompts'] = { new = function() return {
	show = function(_, list) drawn = drawn + #list end, clear = function() end } end }
local campaign = require('scripts/sourdine_campaign')
local floors = require('scripts/floors')
local hud_overlay = require('scripts/hud_overlay')
local zones = require('scripts/sourdine_zones_1')
local guide = require('scripts/guide')
local plan = guide.new(zones.guide)

local function free(x, y) return plan.free[math.floor(y / plan.cell) * plan.w + math.floor(x / plan.cell)] end

local ORDER = {}
for i, s in ipairs(campaign.CHAPITRES[1].scenes) do ORDER[i] = s.id end

T.test('les lieux de chaque scène se rejoignent à pied depuis le départ', function()
	local start = zones.c1s1.route[1]
	local owned = {}
	for i = 1, #zones.verrous do owned['v' .. i] = true end
	local dist = plan:field(math.floor(start.x / 8), math.floor(start.y / 8), owned)
	local function reach(p, range, what)
		for dy = -range, range, 8 do
			for dx = -range, range, 8 do
				local x, y = p.x + dx, p.y + dy
				if dx * dx + dy * dy <= range * range and dist[math.floor(y / 8) * plan.w + math.floor(x / 8)] then return end
			end
		end
		T.assertTrue(false, what .. ' hors d atteinte')
	end
	for _, id in ipairs(ORDER) do
		local z = zones[id]
		if z.x then reach(z, z.r, id) end
		reach(z.route[1], 8, id .. ' reprise')
		for i, p in ipairs(z.points or {}) do reach(p, campaign.GRAB_RADIUS, id .. ' point ' .. i) end
		for i, p in ipairs(z.indices or {}) do reach(p, campaign.READ_RADIUS, id .. ' indice ' .. i) end
		if z.door then reach(z.door, 48, id .. ' porte') end
	end
end)

T.test('en suivant le repère, les treize scènes se terminent, portes comprises', function()
	local start = zones.c1s1.route[1]
	player.x, player.y = start.x, start.y
	loaded, finished = nil, 0
	local doors = {}
	local function newDoor(at, locked)
		local d = { class = 'door', locked = locked, opened = false, at = at,
			getCenter = function() return at.x, at.y end, isOpened = function(o) return o.opened end,
			setLocked = function(o, v) o.locked = v end, startClosing = function(o) o.opened = false end }
		doors[#doors + 1] = d
		return d
	end
	for _, g in ipairs(zones.verrous) do newDoor(g, false) end
	local owner = { zombies = {}, features = {}, currentWorldObj = { objects = doors }, rng = T.makeRng(3) }
	function owner:getPlayerPos() return player.x, player.y end
	function owner:isPlayerDead() return false end
	function owner:isDormantZombie() return false end
	function owner:playerSeesPoint() return false end
	function owner:spawnZombieAt() return nil end
	campaign.forget()
	T.assertTrue(campaign.start(owner, 'sourdine_1'))
	-- le joueur ne passe pas une porte verrouillée ; il ouvre les autres, et referme celle de la rue
	local function open(x, y)
		if not free(x, y) then return false end
		for _, d in ipairs(doors) do
			if d.locked and math.abs(x - d.at.x) < 28 and math.abs(y - d.at.y) < 28 then return false end
		end
		return true
	end
	local dt, step, time, reached, last = 0.1, 9, 0, {}, nil
	while finished == 0 and not loaded and time < 1500 do
		campaign.update(owner, dt)
		time = time + dt
		local run = campaign.getRun()
		if not run then break end
		T.assertFalse(run.failed, 'panne')
		local id = run.chapter.scenes[run.mem.scene].id
		if id ~= last then
			last = id
			reached[#reached + 1] = id
		end
		for _, d in ipairs(doors) do
			local near_ = math.abs(player.x - d.at.x) < 40 and math.abs(player.y - d.at.y) < 40
			if near_ and not d.locked then d.opened = true end
		end
		run.view:draw()
		for _, l in ipairs(layers) do l:draw() end
		if hud_overlay.panels.sourdine then hud_overlay.panels.sourdine() end
		-- clouer : rester sur place le temps qu'il faut
		if arrow then
			local dx, dy = arrow.x - player.x, arrow.y - player.y
			local d = math.sqrt(dx * dx + dy * dy)
			if d > 4 then
				local k = math.min(step, d) / d
				local x, y = player.x + dx * k, player.y + dy * k
				if open(x, y) then player.x, player.y = x, y
				elseif open(x, player.y) then player.x = x
				elseif open(player.x, y) then player.y = y end
			end
		end
	end
	T.assertEqual(table.concat(reached, ' '), table.concat(ORDER, ' '),
		('bloqué en %s à %d,%d, repère %s'):format(tostring(last), player.x, player.y,
			arrow and (math.floor(arrow.x) .. ',' .. math.floor(arrow.y)) or 'aucun'))
	T.assertEqual(loaded, 'sourdine_2', ('bloqué en %s à %d,%d'):format(tostring(last), player.x, player.y))
	T.assertTrue(seen ~= nil, 'nom et distance du but')
	T.assertTrue(drawn > 0, 'invites de touches')
end)

local function freeIn(plan, x, y) return plan.free[math.floor(y / plan.cell) * plan.w + math.floor(x / plan.cell)] end

T.test('chapitres 2 et 3 : tout ce qu une scène demande se rejoint à pied', function()
	for index = 2, 3 do
		local data = require('scripts/sourdine_zones_' .. index)
		local grid = guide.new(data.guide or require('scripts/sourdine_grid_' .. index))
		local owned = {}
		for i = 1, #(data.verrous or {}) do owned['v' .. i] = true end
		local starts = { data[campaign.CHAPITRES[index].scenes[1].id].route[1] }
		for _, link in ipairs(data.floors and data.floors.links or {}) do starts[#starts + 1] = link end
		local floods = {}
		for i, p in ipairs(starts) do
			local goal = grid:freeCell(p.x, p.y)
			floods[i] = grid:field(goal % grid.w, math.floor(goal / grid.w), owned)
		end
		local function reach(p, range, what)
			for _, dist in ipairs(floods) do
				for dy = -range, range, 8 do
					for dx = -range, range, 8 do
						local x, y = p.x + dx, p.y + dy
						if dx * dx + dy * dy <= range * range and dist[math.floor(y / 8) * grid.w + math.floor(x / 8)] then return end
					end
				end
			end
			T.assertTrue(false, what .. ' hors d atteinte')
		end
		for _, s in ipairs(campaign.CHAPITRES[index].scenes) do
			local z = data[s.id]
			reach(z, z.r, s.id)
			for i, p in ipairs(z.points or {}) do reach(p, campaign.GRAB_RADIUS, s.id .. ' point ' .. i) end
			if s.serrure then reach(z.door, campaign.TAKE_RADIUS, s.id .. ' serrure') end
			if s.indice then reach(z.indice, campaign.READ_RADIUS, s.id .. ' indice') end
			if s.badge then reach(s.badge, 32, s.id .. ' badge') end
			if z.boss then reach(z.boss, 48, s.id .. ' boss') end
			if z.door then reach(z.door, campaign.TAKE_RADIUS, s.id .. ' porte') end
		end
		for _, link in ipairs(data.floors and data.floors.links or {}) do
			reach({ x = (link.x0 + link.x1) / 2, y = (link.y0 + link.y1) / 2 }, 24, link.name)
		end
	end
end)

--- Joue un chapitre en ne faisant que suivre la flèche (et la touche quand elle est demandée).
local function play(index, expected)
	local data = require('scripts/sourdine_zones_' .. index)
	local grid = guide.new(data.guide or require('scripts/sourdine_grid_' .. index))
	local map = 'sourdine_' .. index
	local start = data[expected:match('^%S+')].route
	if start then player.x, player.y = start[1].x, start[1].y end
	player.keys, arrow, loaded, finished = {}, nil, nil, 0
	-- le badge du soldat se prend au chapitre 2 (c2s5, obligatoire) : au chapitre 3 la campagne
	-- le rend (les clés ne passent pas d'une carte à l'autre) ; ici on le donne comme elle le ferait
	if index == 3 then player.keys.badge_soldat = true end
	local door = { class = 'door', locked = true, opened = false,
		getCenter = function()
			local d = data.c3s6 and data.c3s6.door
			if d then return d.x + 8, d.y + 8 end
			return 312, 984
		end, isOpened = function(o) return o.opened end,
		setLocked = function(o, v) o.locked = v end }
	-- les portes qui se referment derrière Sean (chapitre 3) : jamais sur son chemin
	local shuts, objects = {}, { door }
	for _, f in ipairs(data.fermantes or {}) do
		local d = { class = 'door', locked = false, opened = false, at = f, getCenter = function() return f.x + 8, f.y + 8 end,
			isOpened = function(o) return o.opened end, setLocked = function(o, v) o.locked = v; o.was = o.was or v end }
		shuts[#shuts + 1], objects[#objects + 1] = d, d
	end
	-- les portes du trajet (chapitre 2) : verrouillées, on ne les passe pas
	local gates = {}
	for _, g in ipairs(data.verrous or {}) do
		local d = { class = 'door', locked = false, opened = false, getCenter = function() return g.x, g.y end,
			isOpened = function(o) return o.opened end, setLocked = function(o, v) o.locked = v end,
			startClosing = function(o) o.opened = false end }
		gates[#gates + 1], objects[#objects + 1] = { d = d, at = g }, d
	end
	local function passable(x, y)
		if not freeIn(grid, x, y) then return false end
		for _, g in ipairs(gates) do
			if g.d.locked and math.abs(x - g.at.x) < 28 and math.abs(y - g.at.y) < 28 then return false end
		end
		for _, d in ipairs(shuts) do
			if d.locked and math.abs(x - d.at.x - 8) < 20 and math.abs(y - d.at.y - 8) < 20 then return false end
		end
		return true
	end
	local owner = { zombies = {}, features = {}, currentWorldObj = { objects = objects }, currentMapID = map, rng = T.makeRng(3) }
	function owner:getPlayerPos() return player.x, player.y end
	function owner:isPlayerDead() return false end
	function owner:isDormantZombie() return false end
	function owner:playerSeesPoint() return false end
	function owner:isZombieBusy() return false end
	function owner:spawnZombieAt() return nil end
	campaign.forget()
	finished = 0
	T.assertTrue(campaign.start(owner, map))
	floors.stop(owner)
	local dt, step, time, reached, last = 0.1, 9, 0, {}, nil
	local help, meters = true, {}
	while finished == 0 and not loaded and time < 1500 do
		clock = clock + dt
		floors.update(owner)
		campaign.update(owner, dt)
		time = time + dt
		local run = campaign.getRun()
		if not run then break end
		T.assertFalse(run.failed, 'panne')
		local s = run.chapter.scenes[run.mem.scene]
		if s.id ~= last then
			last = s.id
			reached[#reached + 1] = s.id
			help = help and run.help ~= nil
		end
		run.view:draw()
		for _, l in ipairs(layers) do l:draw() end
		if hud_overlay.panels.sourdine then hud_overlay.panels.sourdine() end
		if s.manuel or run.fin then handler:handleKeyPress('e') end
		if run.fin and run.fin.phase == 'libre' then door.opened = not door.locked end
		if arrow and not run.fin then
			local dx, dy = arrow.x - player.x, arrow.y - player.y
			local d = math.sqrt(dx * dx + dy * dy)
			if d > 4 then
				local k = math.min(step, d) / d
				local x, y = player.x + dx * k, player.y + dy * k
				if passable(x, y) then player.x, player.y = x, y
				elseif passable(x, player.y) then player.x = x
				elseif passable(player.x, y) then player.y = y end
			end
		elseif run.fin then
			T.assertTrue(run.fin.phase == 'porte' or run.help == nil or run.fin.phase ~= 'libre', 'aucun objectif à la fin')
		end
	end
	local run = campaign.getRun()
	T.assertEqual(table.concat(reached, ' '), expected, ('bloqué en %s à %d,%d, flèche %s'):format(tostring(last),
		player.x, player.y, arrow and (math.floor(arrow.x) .. ',' .. math.floor(arrow.y)) or 'aucune'))
	T.assertTrue(help, 'une consigne à chaque scène')
	return time, door, shuts
end

T.test('en suivant la flèche, le chapitre 2 se termine et le 3 se charge', function()
	play(2, 'c2s1 c2s2 c2s3 c2s4 c2s5 c2s6')
	T.assertEqual(loaded, 'sourdine_3')
end)

T.test('en suivant la flèche, le chapitre 3 va jusqu à la dernière annonce', function()
	screens = {}
	local time, door, shuts = play(3, 'c3s1 c3s2 c3s3 c3s4 c3s5 c3s6')
	-- l'arène ne se ferme que pendant le combat (le faux boss meurt aussitôt) ; la porte coupe-feu, toujours
	T.assertEqual(#shuts, 2, 'les portes qui se referment')
	T.assertTrue(shuts[#shuts].was, 'la porte coupe-feu s est refermée')
	T.assertEqual(finished, 1, 'fin du jeu')
	T.assertFalse(door.locked)
	T.assertEqual(screens[#screens], 'ds_sd_radio_6')
	T.assertEqual(screens[#screens - 1], 'ds_sd_fin_8')
end)

T.run()
