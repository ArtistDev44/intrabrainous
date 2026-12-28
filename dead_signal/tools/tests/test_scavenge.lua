-- Caches lointaines (scripts/scavenge.lua) : paliers selon le chemin, portes verrouillées,
-- remplissage et réapprovisionnement sans doublon.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local messages, crates, weaponsMade, markers = {}, {}, {}, {}
package.loaded['scripts/hud'] = { message = function(text) messages[#messages + 1] = text end }
package.loaded['scripts/global_mode'] = {
	isWalkable = function() return true end,
	placeCrate = function(x, y, ammoID, amount)
		local o = { class = 'ammo_pickup', x = x, y = y, ammoID = ammoID, amount = amount }
		crates[#crates + 1] = o
		return o
	end,
	reachablePoints = function()
		local points = {}
		for i = 0, 100 do points[#points + 1] = { x = 1000 + i * 32, y = 1000, d = i * 2 } end
		return points
	end,
}
_G.game = { worldObject = { objects = {} }, getObjectByID = function(id) return markers[id] end }
local known = { sf19 = true, mp5 = true, ak47 = true }
_G.weapons = {
	registeredByID = known,
	instantiate = function(_, id)
		return { magSize = 30, ammoType = id .. '_ammo', makeWorldObject = function(_, x, y)
			local o = { class = 'dropped_weapon', id = id, x = x, y = y }
			weaponsMade[#weaponsMade + 1] = o
			return o
		end }
	end,
}
local scavenge = require('scripts/scavenge')
local config = require('scripts/config')

local function controller(resumed)
	local c = { zombies = {}, resumed = resumed, px = 1000, py = 1000 }
	function c:getPlayerPos() return self.px, self.py end
	function c:spawnZombieAt(category, x, y)
		local entry = { category = category, x = x, y = y }
		self.zombies[#self.zombies + 1] = entry
		return entry
	end
	return c
end

local function reset() crates, weaponsMade, markers, messages = {}, {}, {}, {} end

T.test('paliers : de plus en plus loin, sans se toucher', function()
	local points = package.loaded['scripts/global_mode'].reachablePoints()
	local spots = scavenge.plan(config.scavenge, points)
	local low, high = {}, {}
	for _, s in ipairs(spots) do
		low[s.tier] = math.min(low[s.tier] or math.huge, s.x)
		high[s.tier] = math.max(high[s.tier] or 0, s.x)
	end
	T.assertTrue(high[1] < low[2] and high[2] < low[3], 'ordre des paliers')
	for i, a in ipairs(spots) do
		for j = i + 1, #spots do
			T.assertTrue(math.abs(a.x - spots[j].x) >= config.scavenge.spacing, 'espacement')
		end
	end
end)

T.test('portes verrouillées et de garage : des murs ; porte libre : un passage', function()
	local doors = scavenge.lockedDoors({ { class = 'door', locked = true, initX = 100, initY = 100 },
		{ class = 'door', locked = false, initX = 300, initY = 100 } })
	T.assertEqual(#doors, 1)
	local blocked = scavenge.blocker(doors, 32)
	T.assertTrue(blocked(116, 104, 3))
	T.assertFalse(blocked(300, 104, 3))
	T.assertFalse(blocked(116, 104, 0))
	T.assertTrue(blocked(500, 500, 4))
end)

T.test('remplissage, ramassage puis réapprovisionnement sans doublon', function()
	reset()
	local c, s = controller(false), scavenge.new(config.scavenge, function() return 0 end)
	s:update(c)
	T.assertTrue(#s.spots > 0)
	T.assertEqual(#weaponsMade, #s.spots)
	for _, w in ipairs(weaponsMade) do T.assertTrue(known[w.id], 'arme connue du jeu') end
	local boxes = #crates
	s:restock()
	T.assertEqual(#weaponsMade, #s.spots, 'rien de ramassé, rien de refait')
	T.assertEqual(#crates, boxes)
	weaponsMade[1]._isValid = false
	s:restock()
	T.assertEqual(#weaponsMade, #s.spots + 1)
	T.assertEqual(#messages, 2)
end)

T.test('repères de la carte prioritaires ; partie reprise : rien avant la pause', function()
	reset()
	markers.ds_cache_3_1 = { x = 2000, y = 1000 }
	local s = scavenge.new(config.scavenge)
	s:update(controller(true))
	T.assertEqual(#s.spots, 1)
	T.assertEqual(s.spots[1].tier, 3)
	T.assertEqual(#weaponsMade + #crates, 0)
end)

T.test('gardes à l approche, hors du compte de la vague, une fois', function()
	reset()
	markers.ds_cache_3_1 = { x = 2000, y = 1000 }
	local c, s = controller(false), scavenge.new(config.scavenge, function() return 0 end)
	s:update(c)
	s:update(c)
	T.assertEqual(#c.zombies, 0, 'loin : personne')
	c.px = 1850
	s:update(c)
	s:update(c)
	T.assertEqual(#c.zombies, config.scavenge.tiers[3].guards)
	for _, z in ipairs(c.zombies) do T.assertTrue(z.ambient) end
end)

-- Une cache par lieu, sur QUARANTAINE (cases de 16 px).
local places = require('scripts/places')
local function quarters(resumed)
	reset()
	for id, p in pairs({ ds_cache_1_1 = { 134, 78 }, ds_cache_1_2 = { 206, 78 }, ds_cache_2_1 = { 134, 138 },
		ds_cache_2_2 = { 206, 138 }, ds_cache_3_1 = { 190, 45 }, ds_cache_3_2 = { 312, 129 } }) do
		local tier, i = id:match('_(%d)_(%d)')
		markers['ds_cache_' .. tier .. '_' .. i] = { x = p[1] * 16, y = p[2] * 16 }
	end
	local c = controller(resumed)
	c.currentMapID, c.px, c.py = 'quarantine', 2720, 1728
	local s = scavenge.new(config.scavenge, function() return 0 end)
	s:update(c)
	local by = {}
	for _, spot in ipairs(s.spots) do by[spot.place.id] = spot end
	return s, c, by
end

T.test('quartiers : chaque lieu donne sa spécialité, les armes au poste et aux réserves', function()
	local _, _, by = quarters(false)
	T.assertTrue(by.pharmacy.stash.med ~= nil and by.pharmacy.weapon == nil)
	T.assertTrue(by.garage.stash.scrap ~= nil and by.garage.weapon == nil)
	T.assertTrue(by.bar.stash.molotov ~= nil and by.bar.weapon == nil)
	T.assertTrue(by.market.stash.planks ~= nil and by.market.weapon ~= nil)
	T.assertTrue(by.military.stash.frag ~= nil and by.military.weapon ~= nil)
	T.assertEqual(by.station.stash.scrap, config.scavenge.stash.scrap[3])
	T.assertTrue(by.station.kitSpot and not by.garage.kitSpot, 'kits à la plus lointaine')
	T.assertEqual(#crates, 1 + 1 + 1 + 2 + (3 + 2) + 1)
end)

T.test('quartiers : prise en passant, gardée si rien ne tient, sauvegardée', function()
	local s, c, by = quarters(false)
	local given = {}
	package.loaded['scripts/boss_loot'] = { grant = function(_, loot)
		given[#given + 1] = loot
		return loot.med and {} or { 'x' }
	end }
	_G.getPlayerActor = function() return {} end
	c.px, c.py = by.pharmacy.x, by.pharmacy.y
	s:update(c)
	T.assertTrue(by.pharmacy.stash ~= nil, 'santé pleine : elle reste')
	c.px, c.py = by.garage.x, by.garage.y
	s:update(c)
	T.assertEqual(by.garage.stash, nil)
	T.assertFalse(scavenge.full(by.garage))
	local saved = s:capture()
	local again = select(3, quarters(true))
	T.assertEqual(again.pharmacy.stash, nil, 'partie reprise : rien avant de relire')
	local t, _, fresh = quarters(true)
	t:resume(saved)
	T.assertTrue(fresh.pharmacy.stash ~= nil and fresh.garage.stash == nil)
	_G.getPlayerActor, package.loaded['scripts/boss_loot'] = nil, nil
end)

T.test('hors quartiers : rien ne change', function()
	reset()
	markers.ds_cache_1_1 = { x = 2000, y = 1000 }
	local s = scavenge.new(config.scavenge)
	local c = controller(false)
	c.currentMapID = 'iv2_map0'
	s:update(c)
	T.assertEqual(s.spots[1].stash, nil)
	T.assertEqual(#weaponsMade, 1)
	T.assertEqual(places.of('iv2_map0'), nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
