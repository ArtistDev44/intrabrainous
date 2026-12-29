-- DEAD SIGNAL — les morts au mur qui se détachent (scripts/wall_wake.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

package.loaded['scripts/log'] = { write = function(s) if os.getenv("V") then print(s) end end }
package.loaded['scripts/global_mode'] = { isWalkable = function() return true end, markConverted = function() end }
package.loaded['scripts/zombie_types'] = { applyVisual = function() end }
package.loaded['scripts/audio_director'] = { play = function() end, playAt = function() end }

local config = require('scripts/config')
local art = require('scripts/fungus_art')
local field = require('scripts/fungus_field')
local wake = require('scripts/wall_wake')
local settings = require('scripts/settings')

local stored = {}
settings.reset({ storage = { read = function(id) return stored[id] end, write = function(id, v) stored[id] = v end } })

local function bodies(n)
	local out = {}
	for i = 1, n do
		out[i] = { family = 'body', x = 100 + i * 200, y = 16, angle = 0, design = (i - 1) % #art.BODIES + 1, tint = 1 }
	end
	return out
end

T.test('tirage : stable par carte, un sur vingt, plafonné', function()
	local items = bodies(2000)
	local a, b = wake.choose('carte_a', items, 0.05, 1000), wake.choose('carte_a', items, 0.05, 1000)
	T.assertEqual(#a, #b)
	for i = 1, #a do T.assertEqual(a[i].id, b[i].id) end
	T.assertTrue(#a > 60 and #a < 150, 'environ 100 : ' .. #a)
	T.assertEqual(#wake.choose('carte_a', items, 0.05, 6), 6)
	local other = wake.choose('carte_b', items, 0.05, 6)
	T.assertTrue(other[1].id ~= a[1].id or other[2].id ~= a[2].id, 'autre carte, autre tirage')
end)

T.test('les images : le corps seul et un creux à sa place, la colonie autour intacte', function()
	for design = 1, #art.BODIES do
		local base, n = {}, { corpse = 0, torn = 0 }
		art.paint('body', design, art.BODIES[design][3], function(x, y, c) base[y * 80 + x] = c end)
		local torn = {}
		wake.paint(design, art.BODIES[design][3], function(which, x, y, c)
			n[which] = (n[which] or 0) + 1
			if which == 'torn' then torn[y * 80 + x] = c end
		end)
		T.assertTrue(n.corpse > 300, design .. ' : corps ' .. n.corpse)
		T.assertTrue(n.torn > n.corpse)
		local kept, all = 0, 0
		for k, c in pairs(base) do
			all = all + 1
			local t = torn[k]
			if t and t[1] == c[1] and t[2] == c[2] and t[3] == c[3] then kept = kept + 1 end
		end
		T.assertTrue(kept / all > 0.35 and kept / all < 0.9, design .. ' : reste ' .. kept / all)
	end
end)

T.test('les fissures avancent et le vide s\'ouvre par morceaux', function()
	for design = 1, #art.BODIES do
		local n = {}
		wake.paint(design, art.BODIES[design][3], function(which) n[which] = (n[which] or 0) + 1 end)
		for _, name in ipairs(wake.ROWS) do T.assertTrue((n[name] or 0) > 0, design .. ' : ' .. name) end
		T.assertTrue(n.crack1 < n.crack2 and n.crack2 < n.crack3, design .. ' : fissures')
		T.assertTrue(n.open1 < n.open2 and n.open2 < n.open3, design .. ' : morceaux')
	end
end)

T.test('le frémissement : 3 px au plus, des repos, plus agité vers la fin', function()
	local early, late = 0, 0
	for i = 0, 159 do
		local t = i / 100
		local du, dv = wake.shiver(t, 1.6)
		T.assertTrue(math.abs(du) <= 3 and math.abs(dv) <= 1)
		if du ~= 0 then if t < 0.8 then early = early + 1 else late = late + 1 end end
	end
	T.assertTrue(early > 5 and late > early and late < 70, early .. ' / ' .. late)
end)

-- un faux monde : le zombie, le contrôleur, les images
local function fakeImage()
	return { setFilter = function() end }
end
local function deps(extra)
	extra = extra or {}
	return {
		love = { image = { newImageData = function() return { setPixel = function() end } end },
			graphics = extra.graphics or { newImage = fakeImage } },
		priorityRenderer = { activeRenderMap = {},
			add = extra.add or function(self, o) self.activeRenderMap[o] = true end,
			remove = function(self, o) self.activeRenderMap[o] = nil end },
		quadOf = extra.quadOf or function() return nil end,
	}
end
wake.setDeps(deps())

local function fakeZombie(x, y)
	local npc = { health = 100, drawnAt = nil, x = x, y = y, taken = 0 }
	npc.avatar = { advanceAnimations = function(_, dx, _, _, anims)
		local shown = anims and anims[1]
		if shown and shown.pickFrame then shown:pickFrame() end
		npc.drawnAt, npc.drawn = dx, shown and shown.curFrame
	end }
	function npc:getCenter() return self.x, self.y end
	function npc:takeDamage(n) self.health = self.health - n end
	function npc:die() self.dead = true end
	function npc:setFOV(a) self.fov = a end
	function npc:setPathUseDelay() end
	function npc:setTargetViewAngleOverride() end
	function npc:forceViewAngle() end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	function npc:setVelocity() end
	function npc:setUpdated() end
	npc.avatar.setRenderScale = function(a, sx, sy) a.rScaleX, a.rScaleY = sx, sy end
	return npc
end

local function world(n)
	local items = bodies(n or 1)
	field.clear()
	field.load({ width = 2000, height = 20, tile = 16, wall = function(_, y) return y == 1 end }, {}, items)
	local owner = {
		mode = 'quarantine', features = { zombie = true }, currentMapID = 'essai', currentWorldObj = {},
		zombies = {}, spawned = {}, woken = 0, player = { 300, 90 }, sees = true,
		fungus = { getState = function() return { colonies = items } end },
	}
	function owner:getPlayerPos() return self.player[1], self.player[2] end
	function owner:playerSeesPoint() return self.sees end
	function owner:spawnZombieAt(category, x, y, opts)
		local z = { actor = fakeZombie(x, y), category = category, opts = opts, dormant = true, ambient = true }
		self.zombies[#self.zombies + 1] = z
		self.spawned[#self.spawned + 1] = z
		return z
	end
	function owner:registerHordeZombie() return 1 end
	function owner:attendZombie(z) z.dormant, z.senses = nil, true return true end
	function owner:isDormantZombie(z) return z.dormant or z.senses end
	function owner:wakeZombie(z) z.senses = nil self.woken = self.woken + 1 return true end
	return owner, items
end


config.wallWake.chance = 1

local function run(owner, seconds)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do wake.update(owner, 0.05) end
end

T.test('loin, hors de vue, réglage coupé ou en planque : rien', function()
	wake.reset()
	local owner = world()
	owner.player = { 300, 600 }
	run(owner, 1)
	owner.player, owner.sees = { 300, 90 }, false
	run(owner, 1)
	owner.sees, owner.sheltered = true, true
	run(owner, 1)
	owner.sheltered, stored.reveils = nil, 'non'
	settings.reset({ storage = { read = function(id) return stored[id] end, write = function() end } })
	run(owner, 1)
	stored.reveils = nil
	settings.reset({ storage = { read = function(id) return stored[id] end, write = function() end } })
	owner.sdCalm = { x = 300, y = 30, r = 100 }
	run(owner, 1)
	T.assertEqual(#owner.spawned, 0)
end)

local c = config.wallWake
local function upright() return math.max(1.2, c.warning) + c.cracks + c.detach + c.fall + c.prone + c.rise end

T.test('frémissement d\'au moins 1,2 s, zombie caché et hors contrôleur, puis il sort et chasse', function()
	wake.reset()
	local owner, items = world()
	wake.update(owner, 0.05)
	T.assertEqual(#owner.spawned, 1)
	local z = owner.spawned[1]
	T.assertEqual(#owner.zombies, 0, 'ni vue ni mêlée pendant le frémissement')
	T.assertTrue(z.converted, 'hors vague et hors score')
	T.assertTrue(z.opts.dormant)
	T.assertEqual(z.actor.fov, 1)
	z.actor.avatar:advanceAnimations(10, 10)
	T.assertTrue(z.actor.drawnAt > 1000, 'dessiné hors champ')
	run(owner, 1.2)
	T.assertFalse(items[1].removed, 'encore au mur après 1,2 s')
	run(owner, upright() - 1.2 + 0.1)
	T.assertTrue(items[1].removed, 'la colonie est arrachée')
	T.assertEqual(#owner.zombies, 1)
	z.actor.avatar:advanceAnimations(10, 10)
	T.assertEqual(z.actor.drawnAt, 10, 'visible')
	T.assertEqual(owner.woken, 0, 'hébété')
	run(owner, c.stagger + 0.1)
	T.assertEqual(owner.woken, 1)
	T.assertTrue(z.actor.__dsWallPose == nil, 'il a repris son dessin ordinaire')
	T.assertEqual(#wake.getState().imprints, 1)
	run(owner, 30)
	T.assertEqual(#owner.spawned, 1, 'une seule fois')
end)

T.test('les temps se suivent dans l\'ordre, chacun sa durée', function()
	wake.reset()
	local owner, items = world()
	local seen, spent, poses, opened = {}, {}, {}, 0
	for _ = 1, 400 do
		wake.update(owner, 0.02)
		local w = wake.getState().wake
		if not w then break end
		if seen[#seen] ~= w.phase then seen[#seen + 1] = w.phase end
		spent[w.phase] = (spent[w.phase] or 0) + 0.02
		opened = math.max(opened, w.open)
		if w.phase == 'shiver' or w.phase == 'crack' or w.phase == 'detach' then
			T.assertFalse(items[1].removed == true, w.phase .. ' : encore au mur')
		else
			T.assertTrue(items[1].removed, w.phase .. ' : arraché')
			local name = w.z.actor.__dsWallPose
			if poses[#poses] ~= name then poses[#poses + 1] = name end
		end
		T.assertEqual(#owner.zombies, 0, w.phase .. ' : hors contrôleur tant qu\'il n\'est pas debout')
		T.assertEqual(w.z.actor.fov, 1)
	end
	T.assertEqual(table.concat(seen, ' '), table.concat(wake.PHASES, ' '))
	T.assertEqual(opened, 3, 'trois morceaux')
	for phase, expected in pairs({ shiver = c.warning, crack = c.cracks, detach = c.detach,
		fall = c.fall, prone = c.prone, rise = c.rise }) do
		T.assertTrue(math.abs(spent[phase] - expected) <= 0.06, phase .. ' : ' .. spent[phase])
	end
	T.assertEqual(poses[1], wake.FALLING)
	local tail = #poses
	for i, name in ipairs(wake.RISING) do T.assertEqual(poses[tail - #wake.RISING + i], name) end
	local z = owner.spawned[1]
	T.assertEqual(z.actor.__dsWallPose, wake.DAZED[1])
	run(owner, c.stagger * 0.75)
	T.assertEqual(z.actor.__dsWallPose, wake.DAZED[2])
end)

T.test('il tombe devant le pan, puis la planche du zombie est dessinée', function()
	wake.reset()
	local asked = {}
	wake.setDeps(deps({ quadOf = function(_, name) asked[#asked + 1] = name return { quad = name, w = 48, h = 48 } end }))
	local owner, items = world()
	wake.update(owner, 0.05)
	local z = owner.spawned[1]
	local from = z.actor.y
	run(owner, c.warning + c.cracks + c.detach + c.fall + 0.1)
	T.assertTrue(z.actor.y > from and math.abs(z.actor.y - (items[1].y + c.reach)) < 0.01, 'il avance : ' .. z.actor.y)
	T.assertEqual(z.actor.avatar.rScaleY, 1, 'taille rendue après la chute')
	local torso = { curFrame = 'debout', origOffX = 1, origOffY = 2 }
	z.actor.avatar:advanceAnimations(10, 10, 0, { torso })
	T.assertEqual(asked[#asked], wake.FALLING)
	T.assertEqual(torso.curFrame, 'debout', 'animation rendue telle quelle')
	z.actor.avatar:advanceAnimations(10, 10, 0, { T.advancing(torso) })
	T.assertEqual(z.actor.drawn, wake.FALLING, 'image du jeu qui change')
	z.actor.avatar:advanceAnimations(10, 10, 0, { { images = { baseSpriteName = 'legs_walk' } } })
	T.assertTrue(z.actor.drawnAt > 1000, 'couché : les jambes du jeu sortent du champ')
	wake.setDeps(deps())
end)

T.test('un tir ou un coup à chaque temps le dresse aussitôt, et les dégâts portent', function()
	local at = 0.1
	for _, length in ipairs({ c.warning, c.cracks, c.detach, c.fall, c.prone, c.rise }) do
		wake.reset()
		local owner, items = world()
		wake.update(owner, 0.05)
		local z = owner.spawned[1]
		run(owner, at + length / 2)
		T.assertTrue(wake.getState().wake ~= nil)
		z.actor:takeDamage(30)
		T.assertTrue(wake.getState().wake == nil)
		T.assertEqual(#owner.zombies, 1)
		T.assertEqual(z.actor.health, 70)
		T.assertTrue(items[1].removed)
		T.assertTrue(z.actor.__dsWallPose == nil and not z.actor.__dsWallHidden)
		T.assertEqual(#wake.getState().imprints, 1, 'une seule empreinte')
		run(owner, c.stagger + 0.1)
		T.assertEqual(owner.woken, 1)
		at = at + length
	end
end)

T.test('le joueur trop près : il se dresse d\'un coup', function()
	wake.reset()
	local owner = world()
	wake.update(owner, 0.05)
	run(owner, 0.5)
	owner.player = { owner.spawned[1].actor.x, owner.spawned[1].actor.y + c.snap - 4 }
	wake.update(owner, 0.05)
	T.assertEqual(#owner.zombies, 1)
	T.assertTrue(wake.getState().wake == nil)
end)

T.test('le dessin de chaque temps passe, et une seule image par réveil', function()
	wake.reset()
	local made, drawn = 0, 0
	local graphics = setmetatable({ newImage = function() made = made + 1 return { setFilter = function() end } end,
		newQuad = function(...) return { ... } end, getShader = function() end,
		draw = function() drawn = drawn + 1 end }, { __index = function() return function() end end })
	local layers = {}
	wake.setDeps(deps({ graphics = graphics,
		add = function(self, o) self.activeRenderMap[o] = true layers[#layers + 1] = o end }))
	local owner = world()
	for _ = 1, 160 do
		wake.update(owner, 0.05)
		for _, o in ipairs(layers) do o.draw() end
	end
	T.assertEqual(made, 1)
	T.assertTrue(drawn > 100, 'dessins : ' .. drawn)
	wake.setDeps(deps())
end)

T.test('un tir pendant le frémissement le fait sortir, puis les dégâts portent', function()
	wake.reset()
	local owner, items = world()
	wake.update(owner, 0.05)
	local z = owner.spawned[1]
	z.actor:takeDamage(30)
	T.assertEqual(#owner.zombies, 1, 'revenu avant les dégâts : sa mort sera comptée')
	T.assertEqual(z.actor.health, 70)
	T.assertTrue(items[1].removed)
	T.assertFalse(z.actor.__dsWallHidden == true)
end)

T.test('brûlé avant : pas de réveil ; brûlé pendant : il sort', function()
	wake.reset()
	local owner = world()
	owner.player = { 300, 600 }
	wake.update(owner, 0.05)
	field.remove(1)
	owner.player = { 300, 90 }
	run(owner, 1)
	T.assertEqual(#owner.spawned, 0)
	wake.reset()
	owner = world()
	wake.update(owner, 0.05)
	field.remove(1)
	wake.update(owner, 0.05)
	T.assertEqual(#owner.zombies, 1)
end)

T.test('sauvegarde : un mort parti le reste, et ne revient pas sur une autre carte', function()
	wake.reset()
	local saver
	hook = { add = function(_, _, fn) saver = fn end }
	local owner = world()
	run(owner, 8)
	local data = {}
	saver(data)
	hook = nil
	T.assertEqual(#data[wake.KEY].spots, 1)
	wake.reset()
	wake.stash(data)
	local again, items = world()
	run(again, 2)
	T.assertEqual(#again.spawned, 0)
	T.assertTrue(items[1].removed)
	T.assertEqual(#wake.getState().imprints, 1)
	wake.reset()
	wake.stash(data)
	local other = world()
	other.currentMapID = 'ailleurs'
	run(other, 0.1)
	T.assertEqual(#other.spawned, 1)
end)

T.test('retrait du mode pendant le frémissement : le zombie redevient visible', function()
	wake.reset()
	local owner = world()
	wake.update(owner, 0.05)
	wake.reset()
	T.assertFalse(owner.spawned[1].actor.__dsWallHidden == true)
end)


T.run()
