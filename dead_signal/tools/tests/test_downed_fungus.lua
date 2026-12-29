-- DEAD SIGNAL — la couronne de champignons autour des corps à terre vivants.
--   luajit test_downed_fungus.lua   (depuis tools/tests)
package.path = package.path .. ';../../files/?.lua;./?.lua'
package.loaded['scripts/log'] = { write = function() end }
local look = 'normal'
package.loaded['scripts/settings'] = { get = function() return look end }
local T = require('test_harness')
local config = require('scripts/config')
local zombie_anim = require('scripts/zombie_anim')
local downed = require('scripts/downed')
local crown = require('scripts/downed_fungus')
local world_layer = require('scripts/world_layer')
local data = require('scripts/zombie_painter_data')
local abs = math.abs

_G.actor = { DAMAGE_TYPE = { BULLET = 1, MELEE = 2, EXPLOSION = 3, LETHAL = 4, FIRE = 5 } }

local quads = {}
for _, def in ipairs(data.POSES) do
	for i = 1, def[3] do quads['ds_zombie_normal_' .. def[1] .. '_' .. i] = { quad = i, w = 40, h = 60 } end
end

local function zombie(x)
	local npc = { animVar = 'ds_zombie_normal', avatar = {}, health = 70, maxHealth = 70, x = x or 0, y = 0,
		viewAngle = 90 }
	function npc.avatar:advanceAnimations() end
	function npc:getCenter() return self.x, self.y end
	function npc:getViewAngle() return self.viewAngle end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	function npc:die() self.dead = true end
	function npc:takeDamage(amount) self.health = self.health - amount if self.health <= 0 then self:die() end end
	function npc:update() end
	return { actor = npc, category = 'normal' }, npc
end

local function world(...)
	downed.reset()
	zombie_anim.reset({ quads = quads })
	downed.random = function() return 0.5 end
	look = 'normal'
	config.hud.overlay.reducedMotion = false
	local renderer = { activeRenderMap = {} }
	function renderer:add(o, p) self.activeRenderMap[o] = p end
	function renderer:remove(o) self.activeRenderMap[o] = nil end
	crown.configure({ priorityRenderer = renderer })
	local owner = { zombies = { ... }, features = { zombie = true }, modeActive = true, currentWorldObj = {} }
	function owner:findZombieEntry(npc) for _, z in ipairs(self.zombies) do if z.actor == npc then return z end end end
	function owner:getPlayerPos() return 1000, 0 end
	return owner, renderer
end

local function run(owner, seconds)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do
		downed.update(owner, 0.05)
		crown.update(owner, 0.05)
	end
end

local function only()
	local list = crown.getState().list
	T.assertEqual(#list, 1)
	return list[1]
end

--- Formes montrées sur une seconde.
local function formsOver(owner, seconds)
	local seen = {}
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do
		run(owner, 0.05)
		for _, r in ipairs(crown.getState().list) do seen[crown.formOf(r)] = true end
	end
	return seen
end

T.test('à terre et vivant : couronne ouverte au sol, sous les corps ; debout ou jamais tombé : rien', function()
	local a, npc = zombie(100)
	local b, standing = zombie(300)
	local owner, renderer = world(a, b)
	run(owner, 0.1)
	T.assertEqual(#crown.getState().list, 0)
	downed.drop(npc, 4)
	run(owner, 0.5)
	local r = only()
	T.assertEqual(crown.formOf(r), 'open')
	T.assertEqual(r.x, 100)
	local n = 0
	for _, p in pairs(renderer.activeRenderMap) do if p == world_layer.GROUND then n = n + 1 end end
	T.assertEqual(n, 1)
	standing:die()
	run(owner, 0.2)
	T.assertEqual(#crown.getState().list, 1, 'un mort jamais tombé n\'en a pas')
end)

T.test('les chapeaux frémissent avant le relevé ; il se relève, la couronne disparaît', function()
	local z, npc = zombie()
	local owner = world(z)
	downed.drop(npc, 4)
	T.assertEqual(formsOver(owner, 2).open2, nil, 'calmes loin du relevé')
	local seen = formsOver(owner, 1.8)
	T.assertTrue(seen.open and seen.open2, 'frémissement')
	run(owner, 1.5)
	T.assertFalse(downed.isDown(npc))
	T.assertEqual(#crown.getState().list, 0)
end)

T.test('mouvement réduit ou visière douce : immobiles', function()
	for _, how in ipairs({ 'reduced', 'doux' }) do
		local z, npc = zombie()
		local owner = world(z)
		if how == 'reduced' then config.hud.overlay.reducedMotion = true else look = 'doux' end
		downed.drop(npc, 2)
		T.assertEqual(formsOver(owner, 1.9).open2, nil, how)
		config.hud.overlay.reducedMotion = false
	end
end)

T.test('faux mort : à moitié fermés, ouverts dès qu\'il se relève', function()
	local z, npc = zombie()
	local owner = world(z)
	downed.drop(npc, nil, true)
	run(owner, 0.3)
	T.assertEqual(crown.formOf(only()), 'closed')
	downed.wake(npc)
	run(owner, 0.1)
	T.assertTrue(crown.formOf(only()):find('open') == 1)
end)

T.test('achevé : ils s\'affaissent en une seconde et restent ainsi ; la pause ne les avance pas', function()
	local z, npc = zombie()
	local owner = world(z)
	downed.drop(npc, 6)
	run(owner, 0.3)
	npc:die()
	run(owner, 0.1)
	T.assertEqual(crown.formOf(only()), 'wilt1')
	crown.update(owner, 0)
	T.assertEqual(crown.formOf(only()), 'wilt1')
	local seen = formsOver(owner, 0.85)
	T.assertTrue(seen.wilt2 and seen.wilt3 and seen.wilt4)
	T.assertEqual(seen.open2, nil)
	run(owner, 300)
	T.assertEqual(crown.formOf(only()), 'wilt4')
end)

T.test('rendu au jeu vivant (assommé), corps retiré, partie reprise : la couronne s\'en va', function()
	local a, released = zombie(100)
	local b, removed = zombie(300)
	local c, restarted = zombie(500)
	local owner = world(a, b, c)
	for _, npc in ipairs({ released, removed, restarted }) do downed.drop(npc, 6) end
	run(owner, 0.3)
	removed:die()
	restarted:die()
	run(owner, 0.2)
	downed.release(released)
	removed._isValid = false
	restarted.dead = false
	downed.reset()
	crown.update(owner, 0.05)
	T.assertEqual(#crown.getState().list, 0)
end)

T.test('coût borné : plafond, les morts les plus anciens cèdent la place ; désactivable ; reset', function()
	local entries = {}
	for i = 1, config.downedFungus.max + 5 do entries[i] = zombie(i * 100) end
	local owner, renderer = world(unpack(entries))
	downed.drop(entries[1].actor, 60)
	run(owner, 0.1)
	entries[1].actor:die()
	run(owner, 0.1)
	for i = 2, #entries do downed.drop(entries[i].actor, 60) end
	run(owner, 0.1)
	T.assertEqual(#crown.getState().list, config.downedFungus.max)
	for _, r in ipairs(crown.getState().list) do T.assertTrue(r.wilt == nil, 'le mort a cédé sa place') end
	crown.reset()
	T.assertEqual(#crown.getState().list, 0)
	T.assertEqual(next(renderer.activeRenderMap), nil)
	config.downedFungus.enabled = false
	run(owner, 0.2)
	T.assertEqual(#crown.getState().list, 0)
	config.downedFungus.enabled = true
end)

-- --- les images ----------------------------------------------------------------

local function painted(design, form)
	local px, n, lum = {}, 0, 0
	crown.paint(design, form, function(x, y, c, a)
		assert(x >= 0 and y >= 0 and x < crown.W and y < crown.H, 'hors de l\'image')
		px[y * crown.W + x] = { c[1], c[2], c[3], a or 255 }
	end)
	for _, p in pairs(px) do
		if p[4] > 200 then n, lum = n + 1, lum + p[1] * 0.3 + p[2] * 0.6 + p[3] * 0.1 end -- hors ombres
	end
	return px, n, lum / math.max(1, n)
end

local function lumOf(p) return p[1] * 0.3 + p[2] * 0.6 + p[3] * 0.1 end

local function bright(px)
	local n = 0
	for _, p in pairs(px) do if p[4] > 200 and lumOf(p) > 170 then n = n + 1 end end
	return n
end

local function differ(a, b)
	local n = 0
	for i = 0, crown.W * crown.H - 1 do
		if (a[i] == nil) ~= (b[i] == nil) or a[i] and abs(lumOf(a[i]) - lumOf(b[i])) > 20 then n = n + 1 end
	end
	return n
end

T.test('forme lisible sans mouvement : vivant clair et ouvert, faux mort refermé, mort brun', function()
	for design = 1, crown.DESIGNS do
		local open, _, openLum = painted(design, 'open')
		local closed = painted(design, 'closed')
		local dead, _, deadLum = painted(design, 'wilt4')
		T.assertTrue(openLum > deadLum + 50, 'plus clair vivant')
		T.assertTrue(bright(open) > 40)
		T.assertEqual(bright(dead), 0)
		T.assertTrue(bright(closed) < bright(open) * 0.4, 'à moitié fermés')
		T.assertTrue(differ(open, painted(design, 'open2')) > 60, 'le frémissement se voit')
		-- des foyers et des lacunes, pas un anneau : au moins un quart des directions reste vide
		local sectors, empty = {}, 0
		for i, p in pairs(open) do
			local x, y = i % crown.W - crown.W / 2, math.floor(i / crown.W) - crown.H / 2
			if p[4] > 200 then sectors[math.floor((math.atan2(y / 2, x) + math.pi) / (2 * math.pi) * 24) % 24] = true end
		end
		for k = 0, 23 do if not sectors[k] then empty = empty + 1 end end
		T.assertTrue(empty >= 3, 'lacunes : ' .. empty)
	end
end)

T.test('affaissement : brunit à chaque étape, sans que la pousse change de place', function()
	for design = 1, crown.DESIGNS do
		local before, _, lum = painted(design, 'open')
		for k = 1, crown.WILT do
			local now, n, next_ = painted(design, 'wilt' .. k)
			T.assertTrue(next_ < lum, 'étape ' .. k)
			local kept = 0
			for i in pairs(now) do if before[i] then kept = kept + 1 end end
			T.assertTrue(kept > n * 0.75, 'en place, étape ' .. k)
			before, lum = now, next_
		end
	end
end)

T.test('une image par dessin et par forme, peinte une seule fois', function()
	local made = 0
	local z, npc = zombie()
	local owner = world(z)
	local renderer = { activeRenderMap = {}, add = function() end, remove = function() end }
	crown.configure({ priorityRenderer = renderer, camera = false, love = {
		image = { newImageData = function() return { setPixel = function() end } end },
		graphics = { newImage = function() made = made + 1 return { setFilter = function() end } end } } })
	downed.drop(npc, 9)
	run(owner, 0.2)
	local drawn = 0
	local g = { setColor = function() end, draw = function() drawn = drawn + 1 end }
	crown.draw(g)
	crown.draw(g)
	T.assertEqual(made, 1)
	T.assertEqual(drawn, 2)
end)

-- --- les amputés ----------------------------------------------------------------

T.test('amputé à terre vivant : la tête remue ; mort : immobile', function()
	for state, fixed in pairs({ armL = 'pose_maim_9', armR = 'pose_maim_18', arms = 'pose_maim_27' }) do
		local npc = { __dsMaim = state }
		local seen, n = {}, 0
		for i = 0, 19 do
			local name = downed.poseName(npc, false, { pace = 6 }, i * 0.1)
			if not seen[name] then seen[name], n = true, n + 1 end
			T.assertTrue(quads['ds_zombie_normal_' .. name] ~= nil, 'image peinte : ' .. name)
			T.assertEqual(downed.poseName(npc, true, { pace = 6 }, i * 0.1), fixed)
		end
		T.assertEqual(n, 3, state)
		T.assertTrue(seen[fixed])
	end
end)

os.exit(T.run() and 0 or 1)
