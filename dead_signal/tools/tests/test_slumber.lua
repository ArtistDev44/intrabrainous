-- DEAD SIGNAL — infectés endormis dans le décor (scripts/slumber.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local config = require('scripts/config')
local settings = require('scripts/settings')
local zombie_anim = require('scripts/zombie_anim')
local global_mode = require('scripts/global_mode')
local slumber = require('scripts/slumber')
local crawl_hitbox = require('scripts/crawl_hitbox')
local data = require('scripts/zombie_painter_data')

local VARIANT, quads = 'ds_zombie_normal', {}
for _, def in ipairs(data.POSES) do
	local w, h = def[2]:match('(%d+)x(%d+)')
	for i = 1, def[3] do
		local name = def[1] .. '_' .. i
		quads[VARIANT .. '_' .. name] = { quad = name, texture = 'planche', w = tonumber(w), h = tonumber(h) }
	end
end

-- un couloir : murs en y = 0 et y = 400 ; le joueur au loin
local px, py = 2000, 100
zombie_anim.clearLine = function(_, ay, _, by) return ay > 0 and ay < 400 and by > 0 and by < 400 end
global_mode.isWalkable = function(_, y) return y > 0 and y < 400 end
global_mode.markConverted = function() end
global_mode.reachablePoints = function()
	local points = {}
	for x = 24, 1600, 16 do
		for y = 24, 376, 16 do points[#points + 1] = { x = x, y = y } end
	end
	return points
end
local player = { getViewAngle = function() return 180 end }
_G.getPlayerActor = function() return player end

local function zombie(x, y)
	local npc = { animVar = VARIANT, avatar = {}, x = x, y = y, meleeCooldown = 0 }
	function npc.avatar:advanceAnimations(_, _, _, anims)
		if anims[1].pickFrame then anims[1]:pickFrame() end
		npc.drawn = anims[1].curFrame
	end
	function npc:getCenter() return self.x, self.y end
	function npc:setPos(nx, ny) self.x, self.y = nx, ny end
	function npc:onHearSound() end
	return npc
end

local function world()
	slumber.reset()
	zombie_anim.reset({ quads = quads })
	px, py = 2000, 100
	player.flashlight = nil
	local owner = { zombies = {}, woken = {}, mode = 'quarantine', features = { zombie = true },
		currentMapID = 'essai', currentWorldObj = { objects = {
			{ class = 'map_decor', quad = 'park_bench_1', angle = 0, getCenter = function() return 600, 200 end } } } }
	function owner:getPlayerPos() return px, py end
	function owner:playerSeesPoint() return false end
	function owner:spawnZombieAt(category, x, y, opts)
		local z = { actor = zombie(x, y), category = category, dormant = opts.dormant, group = opts.group }
		self.zombies[#self.zombies + 1] = z
		return z
	end
	function owner:wakeZombie(z) z.dormant = false self.woken[#self.woken + 1] = z return true end
	return owner
end

local function run(owner, seconds)
	for _ = 1, math.ceil(seconds / 0.05) do slumber.update(owner, 0.05) end
end

local function places(owner)
	local out = {}
	for _, z in ipairs(owner.zombies) do
		out[#out + 1] = math.floor(z.actor.x) .. ',' .. math.floor(z.actor.y)
	end
	table.sort(out)
	return table.concat(out, ' ')
end

settings.reset({ storage = { read = function() end, write = function() end } })
local owner = world()
run(owner, 30)
T.assertTrue(#owner.zombies > 2 and #owner.zombies <= config.slumber.total)
local first = places(owner)
local seated = 0
for _, z in ipairs(owner.zombies) do
	local st, npc = z.actor.__dsNest, z.actor
	T.assertTrue(st ~= nil and z.dormant and z.converted)
	if st.kind == 2 then
		seated = seated + 1
		T.assertEqual(math.floor(npc.y), 200 + config.slumber.seatOffset)
	else -- contre un des deux murs
		T.assertTrue(math.abs(math.min(npc.y, 400 - npc.y) - config.slumber.wall) < 2
			or math.abs(npc.x - config.slumber.wall) < 30)
	end
end
T.assertEqual(seated, 1)
-- son image reste, même quand celle du jeu change dessous
owner.zombies[1].actor.avatar:advanceAnimations(0, 0, 0, { T.advancing({ curFrame = 'debout' }) })
T.assertTrue(tostring(owner.zombies[1].actor.drawn):find('^pose_slump_') ~= nil, tostring(owner.zombies[1].actor.drawn))
-- la même carte, les mêmes places
owner = world()
run(owner, 30)
T.assertEqual(places(owner), first)

-- marcher à distance ne réveille pas ; le contact, si
local z = owner.zombies[1]
local x, y = z.actor.x, z.actor.y
px, py = x + 100, y
run(owner, 3)
T.assertTrue(z.dormant)
px = x + 20
run(owner, 2)
T.assertTrue(not z.dormant and z.actor.__dsNest == nil)
T.assertTrue(z.actor.meleeCooldown >= config.slumber.grace)

-- un tir entendu
z = owner.zombies[2]
x, y = z.actor.x, z.actor.y
px, py = 3000, 3000
z.actor:onHearSound(x + 100, y, 800, 2)
run(owner, 3)
T.assertTrue(not z.dormant)

-- la lampe torche braquée (le joueur regarde vers -x)
z = owner.zombies[3]
x, y = z.actor.x, z.actor.y
px, py = x + 120, y
player.flashlight = { used = false }
run(owner, 4)
T.assertTrue(z.dormant)
player.flashlight.used = true
run(owner, 4)
T.assertTrue(not z.dormant)

-- assis, il se lève : il glisse jusqu'à sa place debout, sans y apparaître
local pace = require('scripts/pace')
owner = world()
run(owner, 30)
pace.reset()
pace.update(owner, 0.01)
for _, e in ipairs(owner.zombies) do
	if e.actor.__dsNest.kind == 2 then z = e end
end
local seat = z.actor.y
z.actor.isDead = function() return false end
owner:wakeZombie(z)
slumber.update(owner, 0.05)
T.assertEqual(z.actor.y, seat)
pace.update(owner, 0.05)
T.assertTrue(z.actor.y > seat and z.actor.y < 200 + config.slumber.seatExit, 'en route : ' .. z.actor.y)
for _ = 1, 10 do pace.update(owner, 0.05) end
T.assertNear(z.actor.y, 200 + config.slumber.seatExit, 0.01)
pace.reset()

-- désactivable
settings.reset({ storage = { read = function() return 'aucun' end, write = function() end } })
T.assertEqual(slumber.wanted(), 0)
owner = world()
run(owner, 10)
T.assertEqual(#owner.zombies, 0)
settings.reset()
owner = world()
owner.features.zombie = false
run(owner, 10)
T.assertEqual(#owner.zombies, 0)

-- la zone de tir suit l'image
local front, back = crawl_hitbox.extents('pose_slump_1')
T.assertEqual(front, 14)
T.assertEqual(back, 24)
front, back = crawl_hitbox.extents('pose_slump_5')
T.assertEqual(front, 10)
print('test_slumber : OK')
