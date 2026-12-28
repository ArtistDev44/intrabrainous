-- DEAD SIGNAL — le mycélium qui écoute (scripts/mycelium.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

package.loaded['scripts/log'] = { write = function() end }
local wall = nil -- zombie_anim.clearLine : libre, sauf si le test dresse un mur
package.loaded['scripts/zombie_anim'] = { clearLine = function(ax, _, bx) return not (wall and (ax - wall) * (bx - wall) < 0) end }
local played = {}
package.loaded['scripts/audio_director'] = { play = function(name) played[#played + 1] = name end }

local config = require('scripts/config')
local settings = require('scripts/settings')
local mycelium = require('scripts/mycelium')

local stored = {}
local function reload()
	settings.reset({ storage = { read = function(id) return stored[id] end, write = function(id, v) stored[id] = v end } })
end
reload()

local CROUCH, STAND, PRONE = 2, 1, 3
_G.actor = { POSITION_STATE = { CROUCH = CROUCH, PRONE = PRONE } }
_G.noise = { SOUND_TYPES = { PERSON = 8 } }
_G.priorityRenderer = nil

-- une salle de 60 × 40 cases, mur en haut
local function room(corridor)
	return { width = 60, height = 40, tile = 16, wall = function(x, y)
		return y == 1 or (corridor ~= nil and y >= corridor) end }
end

local function colony(x, family) return { family = family or 'colony', x = x, y = 16, angle = 0, design = 1 } end

T.test('un tapis s\'étale devant la colonie, sur le sol seulement, et laisse passer autour', function()
	local list = mycelium.plan(room(), { colony(300) }, nil)
	T.assertEqual(#list, 1)
	T.assertEqual(list[1].r, config.mycelium.radii[1])
	for _, c in ipairs(list[1].cells) do T.assertTrue(c[2] > 1, 'jamais dans un mur') end
end)

T.test('un couloir qu\'il barrerait n\'en reçoit pas', function()
	-- couloir de 4 cases (rangées 2 à 5)
	T.assertEqual(#mycelium.plan(room(6), { colony(300) }, nil), 0)
end)

T.test('ni dans une planque, ni près du départ, ni serrés ; les morts d\'abord', function()
	local items = { colony(300), colony(360, 'body'), colony(800) }
	local list = mycelium.plan(room(), items, nil)
	T.assertEqual(#list, 2)
	T.assertEqual(list[1].item, items[2])
	T.assertEqual(#mycelium.plan(room(), items, { { x0 = 0, y0 = 0, x1 = 960, y1 = 200 } }), 0)
	local map = room()
	map.spawn = { x = 330, y = 40 }
	T.assertEqual(#mycelium.plan(map, items, nil), 1)
end)

T.test('les filaments restent sur les cases du tapis', function()
	local carpet = mycelium.plan(room(), { colony(300) }, nil)[1]
	local set = {}
	for _, c in ipairs(carpet.cells) do set[c[2] * 1000 + c[1]] = true end
	local points = mycelium.threads(carpet, 16, function(i, j) return set[j * 1000 + i] end)
	T.assertTrue(#points > 500)
	for _, p in ipairs(points) do T.assertTrue(set[(math.floor(p[2] / 16) + 1) * 1000 + math.floor(p[1] / 16) + 1]) end
end)

-- --- l'oreille ---------------------------------------------------------------

local player = { stand = STAND, getStandState = function(self) return self.stand end }
_G.getPlayerActor = function() return player end

local function npc(x, y)
	local n = { heard = 0, getCenter = function() return x, y end }
	n.onHearSound = function(self, hx, hy) self.heard = self.heard + 1 self.__dsHeard = { x = hx, y = hy } end
	return n
end

local function setup(zombies)
	mycelium.clear()
	wall, played, player.stand = nil, {}, STAND
	mycelium.load(room(), { colony(300) }, nil)
	local carpet = mycelium.getState().list[1]
	local owner = { x = carpet.x, y = carpet.y, features = { zombie = true }, zombies = zombies or {},
		getPlayerPos = function(self) return self.x, self.y end }
	return owner, carpet
end

--- Fait avancer le joueur de `speed` px/s en aller-retour sur le tapis.
local function walk(owner, carpet, speed, seconds)
	local dir = 1
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do
		if owner.x > carpet.x + 20 then dir = -1 elseif owner.x < carpet.x - 20 then dir = 1 end
		owner.x = owner.x + dir * speed * 0.05
		mycelium.update(owner, 0.05)
	end
end

T.test('accroupi, à plat ou à pas feutrés : rien ; marcher avertit puis alerte', function()
	local near = npc(300, 140)
	local owner, carpet = setup({ { actor = near, senses = true } })
	player.stand = CROUCH walk(owner, carpet, 30, 3)
	player.stand = PRONE walk(owner, carpet, 30, 2)
	player.stand = STAND walk(owner, carpet, 8, 3)
	T.assertEqual(near.heard, 0)
	T.assertEqual(#played, 0)
	walk(owner, carpet, 30, 0.3)
	T.assertTrue(#played >= 1, 'le premier pas s\'entend')
	T.assertEqual(near.heard, 0, 'mais n\'alerte pas encore')
	walk(owner, carpet, 30, 0.6)
	T.assertEqual(near.heard, 1)
	walk(owner, carpet, 30, 1)
	T.assertEqual(near.heard, 1, 'cadence')
end)

T.test('courir alerte tout de suite et plus loin ; les murs étouffent ; au plus trois', function()
	local far = npc(300, 40 + 180)
	local owner, carpet = setup({ { actor = far, senses = true } })
	walk(owner, carpet, 30, 1.2)
	T.assertEqual(far.heard, 0, 'trop loin pour un pas')
	owner, carpet = setup({ { actor = far, senses = true } })
	walk(owner, carpet, 90, 0.3)
	T.assertEqual(far.heard, 1)
	local behind = npc(500, 60)
	owner, carpet = setup({ { actor = behind, senses = true } })
	wall = 420
	walk(owner, carpet, 90, 0.3)
	T.assertEqual(behind.heard, 0)
	local crowd = {}
	for i = 1, 5 do crowd[i] = { actor = npc(280 + i * 10, 120), senses = true } end
	owner, carpet = setup(crowd)
	walk(owner, carpet, 90, 0.3)
	local n = 0
	for _, z in ipairs(crowd) do n = n + z.actor.heard end
	T.assertEqual(n, config.mycelium.maxWoken)
end)

T.test('le dormeur du décor grogne à la marche, se lève à la course ; statues et chasseurs ignorés', function()
	local sleeper, statue, hunter = npc(300, 100), npc(300, 100), npc(300, 100)
	sleeper.__dsNest = { agite = 0 }
	local list = { { actor = sleeper, dormant = true }, { actor = statue, dormant = true, group = 'statue' },
		{ actor = hunter } }
	local owner, carpet = setup(list)
	walk(owner, carpet, 30, 0.8)
	T.assertNear(sleeper.__dsNest.agite, config.mycelium.stirWalk, 1e-6)
	owner, carpet = setup(list)
	sleeper.__dsNest.agite = 0
	walk(owner, carpet, 90, 0.3)
	T.assertEqual(sleeper.__dsNest.agite, 1)
	T.assertEqual(statue.heard + hunter.heard, 0)
end)

T.test('le frémissement ne court que vers ceux qui ont réagi, puis s\'éteint', function()
	local deaf = npc(300, 120)
	deaf.onHearSound = function() end -- refusé (plafond d'ANTIDOTE, hors zone)
	local owner, carpet = setup({ { actor = deaf, senses = true }, { actor = npc(340, 120), senses = true } })
	walk(owner, carpet, 90, 0.3)
	local runs = 0
	for _, fx in ipairs(mycelium.getState().fx) do if fx.kind == 'run' then runs = runs + 1 end end
	T.assertEqual(runs, 1)
	for _ = 1, 40 do mycelium.update(owner, 0.05) end
	T.assertEqual(#mycelium.getState().fx, 0)
end)

T.test('planque, colonie brûlée, réglage et config coupent tout', function()
	local near = npc(300, 120)
	local owner, carpet = setup({ { actor = near, senses = true } })
	owner.sdCalm = { x = carpet.x, y = carpet.y, r = 200 }
	walk(owner, carpet, 90, 1)
	T.assertEqual(near.heard, 0, 'zone de calme')
	owner.sdCalm = nil
	carpet.item.removed = true
	T.assertTrue(mycelium.at(carpet.x, carpet.y) == nil)
	walk(owner, carpet, 90, 1)
	T.assertEqual(near.heard, 0)
	owner, carpet = setup({ { actor = near, senses = true } })
	stored.mycelium = 'non' reload()
	walk(owner, carpet, 90, 1)
	T.assertEqual(near.heard, 0)
	stored.mycelium = nil reload()
	config.mycelium.enabled = false
	mycelium.load(room(), { colony(300) }, nil)
	T.assertTrue(mycelium.getState() == nil)
	config.mycelium.enabled = true
end)

T.run()
