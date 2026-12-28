-- Nids fongiques (scripts/fungal_nests.lua, fungal_nest_art.lua).
--   luajit test_fungal_nests.lua   (depuis tools/tests)
package.path = package.path .. ';../../files/?.lua;./?.lua'
package.loaded['scripts/log'] = { write = function() end }
local config = require('scripts/config')
local art = require('scripts/fungal_nest_art')
local nests = require('scripts/fungal_nests')

local passed, failed = 0, 0
local function test(name, run)
	local ok, err = pcall(run)
	nests.stop()
	if ok then passed = passed + 1 else failed = failed + 1 print('ÉCHEC ' .. name .. ' : ' .. tostring(err)) end
end

local C = { radius = 48, passage = 3, clearance = 16, startGap = 320, spacing = 420, max = 5,
	cellsPer = 1400, hp = 6 }

-- une grande halle et un couloir étroit (3 tuiles) qui en part
local W, H = 120, 80
local function map()
	local function wall(x, y)
		if y > 60 then return y ~= 62 and y ~= 63 and y ~= 64 or x == 1 or x == W end
		return x == 1 or y == 1 or x == W or (y == 60 and x ~= 60)
	end
	local function open(x, y) return not wall(x, y) end
	return { width = W, height = H, tile = 16, seed = 11, wall = wall, free = open, pass = open }
end
local start = { x = 100, y = 100 }
local exit = { x = 1800, y = 900 }

local function plan(extra)
	local info = { start = start, targets = { exit }, doors = {}, things = {}, dead = {} }
	for k, v in pairs(extra or {}) do info[k] = v end
	return nests.plan(C, map(), info)
end

test('placement stable, contre un mur, loin du départ, les nids entre eux et de la route', function()
	local m, a, b = map(), plan(), plan()
	assert(#a >= 2 and #a == #b, #a)
	local route = nests.routes(m, start, { exit })
	for i, n in ipairs(a) do
		assert(n.x == b[i].x and n.y == b[i].y and n.angle == b[i].angle)
		local wx, wy = nests.toWorld(n, 0, -art.HEIGHT / 2 - 4)
		assert(m.wall(math.floor(wx / 16) + 1, math.floor(wy / 16) + 1), 'pas de mur derrière')
		assert((n.x - start.x) ^ 2 + (n.y - start.y) ^ 2 >= C.startGap ^ 2)
		assert(n.y < 59 * 16, 'dans le couloir étroit')
		for _, p in ipairs(route) do
			assert((p.x - n.x) ^ 2 + (p.y - n.y) ^ 2 >= (C.radius + C.clearance) ^ 2, 'sur la route')
		end
		for j = 1, i - 1 do assert((n.x - a[j].x) ^ 2 + (n.y - a[j].y) ^ 2 >= C.spacing ^ 2) end
		-- on en fait le tour : au-delà du nuage, il reste de la place
		for d = 0, C.radius + 40, 8 do
			local x, y = nests.toWorld(n, 0, d)
			assert(not m.wall(math.floor(x / 16) + 1, math.floor(y / 16) + 1))
		end
	end
end)

test('ni près d’une porte ; un nid détruit ne repousse pas ailleurs', function()
	local a = plan()
	for _, n in ipairs(plan({ doors = { { x = a[1].x, y = a[1].y } } })) do
		assert((n.x - a[1].x) ^ 2 + (n.y - a[1].y) ^ 2 >= (C.radius + 32) ^ 2)
	end
	local after = plan({ dead = { { x = math.floor(a[1].x), y = math.floor(a[1].y) } } })
	assert(#after == #a - 1, #after)
	for i, n in ipairs(after) do assert(n.x == a[i + 1].x and n.y == a[i + 1].y) end
end)

test('la zone de tir suit le dessin, dans les quatre sens', function()
	for _, angle in ipairs({ 0, math.pi / 2, math.pi, -math.pi / 2 }) do
		local n = nests.newNest(C, { x = 500, y = 500, angle = angle })
		local function ray(u0, v0, u1, v1)
			local x0, y0 = nests.toWorld(n, u0, v0)
			local x1, y1 = nests.toWorld(n, u1, v1)
			return nests.segmentHit(n, x0, y0, x1, y1)
		end
		assert(ray(0, 80, 0, -10), 'de face')
		assert(ray(18, 80, 18, -10), 'sur le flanc dessiné')
		assert(not ray(26, 80, 26, -10), 'à côté')
		assert(not ray(0, 80, 0, 20), 'trop court')
		assert(ray(-60, 0, 60, 0), 'le long du mur')
	end
	-- chaque pixel opaque du corps de l'amas est dans la zone ou à deux pixels près
	for variant = 1, art.VARIANTS do
		local inside, total = 0, 0
		art.paint(variant, 'idle', 1, function(x, y, c, alpha)
			if alpha ~= 255 then return end
			total = total + 1
			local u, v = x + 0.5 - art.WIDTH / 2 - art.HIT.u, y + 0.5 - art.HEIGHT / 2 - art.HIT.v
			if (u / (art.HIT.ru + 2)) ^ 2 + (v / (art.HIT.rv + 3)) ^ 2 <= 1 then inside = inside + 1 end
		end)
		assert(inside / total > 0.85, inside / total)
	end
end)

test('les images tiennent dans leur cadre, et la planche les sépare', function()
	local seen = {}
	local sw, sh = art.sheetSize()
	for variant = 1, art.VARIANTS do
		for _, kind in ipairs(art.ORDER) do
			for frame = 1, art.FRAMES[kind] do
				local n = 0
				art.paint(variant, kind, frame, function(x, y, c)
					assert(x >= 0 and y >= 0 and x < art.WIDTH and y < art.HEIGHT)
					n = n + 1
				end)
				assert(n > 300)
				local x, y, w, h = art.rect(variant, kind, frame)
				assert(x + w <= sw and y + h <= sh and not seen[x .. ',' .. y])
				seen[x .. ',' .. y] = true
			end
		end
	end
end)

local function room(radius)
	local m = map()
	local n = nests.newNest(C, { x = 500, y = 32, angle = 0 })
	local run = nests.load(m, { n })
	run.cfg.radius = radius or 48
	return n, run
end

test('six balles le crèvent ; il éclate puis reste en dépouille', function()
	local n = room()
	for i = 1, 6 do
		assert(n.state == 'alive', i)
		assert(nests.shot(500, 200, 500, 17, 1), 'balle arrêtée')
	end
	assert(n.state == 'burst' and select(1, nests.frame(n)) == 'burst')
	assert(not nests.shot(500, 200, 500, 17, 1), 'les balles passent sur un nid mort')
	for _ = 1, 30 do nests.animate(n, 0.05) end
	assert(n.state == 'husk' and select(1, nests.frame(n)) == 'husk')
end)

test('une balle arrêtée avant lui ne le touche pas', function()
	local n = room()
	assert(not nests.shot(500, 200, 500, 80, 1) and n.hp == 6)
end)

test('feu, explosion et mêlée', function()
	local n = room()
	nests.burn({ { x = 500, y = 40 } }, 1)
	assert(n.hp < 6 and n.state == 'alive')
	nests.burn({ { x = 500, y = 40 } }, 1)
	assert(n.state == 'burst')
	n = room()
	nests.blast(500, 120, 110)
	assert(n.state == 'burst')
	n = room()
	local player = { meleeRange = 32, getViewAngleRad = function() return -math.pi / 2 end,
		getCenter = function() return 500, 66 end }
	assert(nests.melee(player) and n.hp == 4)
	player.getViewAngleRad = function() return math.pi / 2 end
	assert(not nests.melee(player), 'dans le dos')
end)

test('les spores : devant seulement, à portée, pas à travers un mur', function()
	local m = map()
	local n = nests.newNest(C, { x = 500, y = 32, angle = 0 })
	assert(nests.exposed(m, n, 500, 70, 48))
	assert(not nests.exposed(m, n, 500, 90, 48))
	m.wall = function(_, y) return y == 4 end
	assert(not nests.exposed(m, n, 500, 70, 48))
end)

test('les spores encrassent le filtre et font respirer fort ; sans masque, faux', function()
	package.loaded['scripts/hud'] = { message = function() end }
	package.loaded['scripts/audio_director'] = { play = function() end }
	package.loaded['scripts/gasmask_view'] = { set = function() end, attach = function() end, stop = function() end }
	package.loaded['scripts/gasmask_audio'] = { update = function() end, stop = function() end }
	local gasmask = require('scripts/gasmask')
	assert(gasmask.spores(0.1) == false, 'sans partie')
	local player = { getHealth = function() return 100 end, getMaxHealth = function() return 100 end }
	getPlayerActor = function() return player end
	gasmask.update({ features = { zombie = true }, modeActive = true, mode = 'global',
		getPlayerPos = function() return 100, 100 end }, 0.1)
	local mask = gasmask.getState().mask
	local before = mask.filter
	assert(gasmask.spores(0.1) == true)
	assert(math.abs(before - mask.filter - 0.1) < 1e-6 and mask.spored > 0)
	mask.integrity = 0
	assert(gasmask.spores(0.1) == false, 'masque détruit')
	gasmask.stop()
	getPlayerActor = nil
end)

test('réglable et désactivable', function()
	assert(config.nests.enabled == true and config.nests.max and config.nests.radius)
	config.nests.enabled = false
	nests.update({ features = { zombie = true }, modeActive = true }, 0.1)
	assert(nests.getState() == nil)
	config.nests.enabled = true
	nests.update({ features = { zombie = false }, modeActive = true }, 0.1)
	assert(nests.getState() == nil, 'mode zombie seulement')
end)

print(string.format('%d réussis, %d échoués', passed, failed))
os.exit(failed == 0 and 0 or 1)
