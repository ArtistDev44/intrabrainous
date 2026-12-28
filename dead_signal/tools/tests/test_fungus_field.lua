-- DEAD SIGNAL — l'air des colonies : scripts/fungus_field.lua, scripts/visor_spores.lua et
-- leur branchement sur le masque (filtre, grains, réglage).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

package.loaded['scripts/log'] = { write = function() end }

local config = require('scripts/config')
local field = require('scripts/fungus_field')
local spores = require('scripts/visor_spores')
local settings = require('scripts/settings')

local stored = {}
settings.reset({ storage = { read = function(id) return stored[id] end, write = function(id, v) stored[id] = v end } })

-- une salle de 40 × 20 cases, mur en haut (rangée 1) et cloison verticale en colonne 20
local function map()
	return { width = 40, height = 20, tile = 16, wall = function(x, y) return y == 1 or x == 20 end }
end

local function body(x) return { family = 'body', x = x, y = 16, angle = 0, design = 2, tint = 1 } end

local function load(items, ground)
	field.clear()
	field.load(map(), ground or {}, items)
end

T.test('sans carte : air sain, rien au sol, rien à retirer', function()
	field.clear()
	T.assertFalse(field.ready())
	T.assertEqual(field.density(10, 10), 0)
	T.assertFalse(field.onMat(10, 10))
	T.assertEqual(#field.nearColonies(10, 10, 100), 0)
	T.assertFalse(field.remove(1))
end)

T.test('une petite colonie ne suffit pas, un foyer de morts si, et cela décroît avec la distance', function()
	load({ { family = 'patch', x = 100, y = 16, angle = 0, design = 1, tint = 1 } })
	T.assertEqual(field.airborne(100, 24), 0, 'une colonie moyenne seule')
	load({ body(90), body(120), body(150) })
	local heart, edge = field.airborne(120, 40), field.airborne(120, 115)
	T.assertTrue(heart > 0.7, 'au cœur ' .. heart)
	T.assertTrue(edge < heart, 'au bord ' .. edge)
	T.assertEqual(field.airborne(120, 200), 0, 'au loin')
end)

T.test('les spores ne traversent pas les murs', function()
	load({ body(270), body(285), body(300) }) -- la cloison est en x = 304..320
	T.assertTrue(field.airborne(290, 30) > 0.5)
	T.assertEqual(field.airborne(334, 30), 0)
end)

T.test('proximité, corps au mur, tapis et retrait', function()
	local items = { body(90), body(120), body(150) }
	items[2].sprites = {}
	local hidden = 0
	items[2].sprites[1] = { { set = function(_, id, quad, x, y, a, sx, sy) hidden = (sx == 0 and sy == 0) and hidden + 1 or hidden end }, 1, 'q' }
	load(items, { { family = 'mat', x = 500, y = 200 } })
	local near = field.nearColonies(120, 40, 10)
	T.assertTrue(#near >= 1)
	T.assertEqual(near[1].type, 'body')
	T.assertEqual(near[1].body.design, 2)
	T.assertTrue(near[1].size > 0)
	T.assertTrue(field.onMat(505, 204))
	T.assertFalse(field.onMat(560, 260))
	local before = field.airborne(120, 115)
	T.assertTrue(field.remove(2))
	T.assertFalse(field.remove(2), 'une seule fois')
	T.assertEqual(hidden, 1, 'son image est retirée du lot')
	T.assertTrue(items[2].removed)
	T.assertTrue(field.airborne(120, 115) < before)
	for _, c in ipairs(field.nearColonies(120, 40, 200)) do T.assertTrue(c.id ~= 2) end
end)

T.test('les nids comptent dans density, pas dans airborne ; remove les fait éclater', function()
	load({})
	local nest = { x = 200, y = 100, state = 'alive' }
	package.loaded['scripts/fungal_nests'] = {
		getState = function() return { list = { nest }, cfg = { radius = 48 } } end,
		damage = function(n) n.state = 'burst' return true end,
	}
	T.assertTrue(field.density(200, 100) > 0.9)
	T.assertEqual(field.airborne(200, 100), 0)
	local near = field.nearColonies(200, 100, 0)
	T.assertEqual(near[1].type, 'nest')
	T.assertTrue(field.remove(near[1].id))
	T.assertEqual(nest.state, 'burst')
	package.loaded['scripts/fungal_nests'] = nil
end)

local function mask(protecting)
	return { protecting = function() return protecting ~= false end }
end

local function stuck(grains)
	local n = 0
	for _ in pairs(grains.stuck) do n = n + 1 end
	return n
end

T.test('les grains se collent peu à peu puis tombent quand on s\'éloigne', function()
	load({ body(90), body(120), body(150) })
	local m = mask()
	spores.update(m, 1, 120, 40)
	local early = stuck(m.spores)
	for _ = 1, 30 do spores.update(m, 0.5, 120, 40) end
	local full = stuck(m.spores)
	T.assertTrue(early < full, early .. ' puis ' .. full)
	T.assertTrue(m.haze > 0.7)
	spores.update(m, 1.5, 600, 300)
	T.assertTrue(next(m.spores.falling) ~= nil, 'ils tombent')
	T.assertTrue(stuck(m.spores) > 0, 'pas tous d\'un coup')
	for _ = 1, 40 do spores.update(m, 0.5, 600, 300) end
	T.assertEqual(stuck(m.spores), 0)
	T.assertTrue(next(m.spores.falling) == nil)
	T.assertEqual(m.haze, 0)
end)

T.test('réglage, config et masque absent coupent tout', function()
	load({ body(90), body(120), body(150) })
	local m = mask()
	stored.spores = 'non'
	settings.reset({ storage = { read = function(id) return stored[id] end, write = function() end } })
	spores.update(m, 5, 120, 40)
	T.assertEqual(m.haze, 0)
	T.assertTrue(m.spores == nil)
	stored.spores = nil
	settings.reset({ storage = { read = function(id) return stored[id] end, write = function() end } })
	config.fungusAir.enabled = false
	spores.update(m, 5, 120, 40)
	T.assertEqual(m.haze, 0)
	config.fungusAir.enabled = true
	local none = mask(false)
	spores.update(none, 5, 120, 40)
	T.assertEqual(none.haze, 0)
end)

T.test('le filtre s\'use plus vite au cœur, sans devenir mortel à la traversée', function()
	local gasmask = require('scripts/gasmask')
	local clean, dirty = gasmask.newMask(config.gasmask), gasmask.newMask(config.gasmask)
	dirty.haze = 1
	for _ = 1, 200 do clean:breathe(0.1, false) dirty:breathe(0.1, false) end
	local a, b = 1 - clean.filter, 1 - dirty.filter
	T.assertNear(b / a, config.fungusAir.wear, 0.01)
	T.assertTrue(b < 0.25, '20 s au cœur coûtent moins d\'un quart de filtre : ' .. b)
end)

T.run()
