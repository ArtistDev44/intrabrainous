-- DEAD SIGNAL — festin : scènes posées au début, corps tombés en jeu, renoncement.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
package.loaded['scripts/audio_director'] = { playAt = function() end }
local horde_ai = require('scripts/horde_ai')
local global_mode = require('scripts/global_mode')
local anim = require('scripts/zombie_anim')
local config = require('scripts/config')
local feast = require('scripts/feast')

global_mode.isWalkable = function() return true end
anim.clearLine = function() return true end
feast.random = function() return 0.6 end
local sent = {}
horde_ai.glueSetDestCached = function(npc, x, y) sent[npc] = { x, y } return true end

local function npc(x, y)
	return { x = x, y = y, getCenter = function(self) return self.x, self.y end }
end

local function body(x, y)
	return { class = 'map_decor', quad = 'merc_death_1_15', getCenter = function() return x, y end }
end

local function owner(mapID, objects)
	local o = { currentMapID = mapID, currentWorldObj = { objects = objects or {} }, zombies = {},
		features = { waves = true, zombie = true } }
	function o:getPlayerPos() return 0, 0 end
	function o:isDormantZombie(z) return z.dormant == true or z.senses == true end
	function o:spawnZombieAt(category, x, y, opts)
		local z = { actor = npc(x, y), category = category, dormant = opts.dormant }
		self.zombies[#self.zombies + 1] = z
		return z
	end
	return o
end

local function run(o, seconds)
	for _ = 1, math.ceil(seconds / 0.25) do feast.update(o, 0.25) end
end

T.test('début de partie : 1 à 4 mangeurs par corps, loin du joueur, une seule fois', function()
	local o = owner(config.mapID, { body(100, 0), body(600, 0), body(620, 0), body(1500, 0) })
	run(o, 3)
	T.assertEqual(#o.zombies, 6) -- deux scènes de trois : corps trop près et voisin écartés
	for _, z in ipairs(o.zombies) do
		T.assertTrue(z.dormant)
		local d = math.sqrt((z.actor.x - z.meal.x) ^ 2 + (z.actor.y - z.meal.y) ^ 2)
		T.assertNear(d, feast.cfg.ring, 0.01)
	end
	run(o, 3)
	T.assertEqual(#o.zombies, 6)
end)

T.test('le joueur a avancé pendant la mise en place : rien n apparaît sous ses yeux', function()
	local bodies = feast.bodies
	local o = owner(config.mapID, { body(600, 0), body(1500, 0) })
	feast.bodies = function(...)
		local list = bodies(...)
		function o:getPlayerPos() return 500, 0 end -- le calcul a duré : il est à 100 px du premier corps
		return list
	end
	run(o, 3)
	feast.bodies = bodies
	T.assertTrue(#o.zombies > 0)
	for _, z in ipairs(o.zombies) do T.assertEqual(z.meal.x, 1500) end
end)

T.test('rien sur une autre carte ni sur une partie reprise', function()
	local other = owner('autre', { body(600, 0) })
	run(other, 3)
	T.assertEqual(#other.zombies, 0)
	local resumed = owner(config.mapID, { body(600, 0) })
	resumed.resumed = true
	run(resumed, 3)
	T.assertEqual(#resumed.zombies, 0)
end)

T.test('un corps tombe : les calmes proches y vont, pas les autres', function()
	local o = owner('autre')
	local calm = { actor = npc(100, 0), category = 'normal', senses = true }
	local hunting = { actor = npc(90, 0), category = 'normal' }
	local distant = { actor = npc(900, 0), category = 'normal', senses = true }
	o.zombies = { calm, hunting, distant }
	o.trip = { corpses = { { x = 0, y = 0 } } }
	run(o, 1)
	T.assertEqual(calm.meal, nil, 'pas tout de suite')
	run(o, 3)
	T.assertTrue(calm.meal and sent[calm.actor])
	T.assertEqual(hunting.meal, nil)
	T.assertEqual(distant.meal, nil)
	calm.senses = nil -- il a vu le joueur
	run(o, 1)
	T.assertEqual(calm.meal, nil)
end)

T.test('il renonce s\'il n\'arrive pas', function()
	local o = owner('autre')
	local calm = { actor = npc(100, 0), category = 'normal', senses = true }
	o.zombies = { calm }
	o.trip = { corpses = { { x = 0, y = 0 } } }
	run(o, 4)
	T.assertTrue(calm.meal)
	o.trip.corpses = {}
	for _ = 1, 100 do
		feast.update(o, 0.25)
		if not calm.meal then return end
	end
	T.fail('toujours en route')
end)

T.test('dessin : mare qui grossit dessous, rien d\'ouvert en « Gore » réduit', function()
	local art = require('scripts/feast_art')
	for name, piece in pairs(art.paint()) do T.assertEqual(#piece.bytes, piece.w * piece.h * 4, name) end
	local drawn = {}
	local g = { image = function(name) drawn[#drawn + 1] = name end,
		rect = function() drawn[#drawn + 1] = 'trait' end }
	local scene = { x = 0, y = 0, angle = 0, grow = 1, gore = true, time = 0,
		eaters = { { x = 19, y = 0, rot = -math.pi / 2, frame = 2 } } }
	art.under(g, scene)
	T.assertEqual(drawn[1], 'pool_4')
	art.over(g, scene)
	T.assertEqual(drawn[2], 'wound')
	T.assertEqual(#scene.bits, 2, 'un arrachage, deux morceaux')
	art.over(g, scene)
	T.assertEqual(#scene.bits, 2, 'pas à chaque image')
	drawn, scene.gore = {}, false
	art.under(g, scene)
	art.over(g, scene)
	T.assertEqual(table.concat(drawn, ','), 'pool_small')
end)

T.run()
