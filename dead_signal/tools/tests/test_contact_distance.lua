-- DEAD SIGNAL — un infecté au contact ne doit pas entrer dans le corps du joueur.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local horde_ai = require('scripts/horde_ai')
local controller = require('scripts/controller')
local zombie_types = require('scripts/zombie_types')
local boss_data = require('scripts/boss_data')

local function makeNpc(x, y, range, scale, hitbox)
	local npc = { meleeRange = range or 33, hitboxW = hitbox or 24,
		avatar = { __dsRenderScale = scale }, state = { id = 'goon_alert' } }
	local body = { x = x, y = y, vx = 0, vy = 0 }
	function body:getPosition() return self.x, self.y end
	function body:setPosition(nx, ny) self.x, self.y = nx, ny end
	function body:getLinearVelocity() return self.vx, self.vy end
	function body:setLinearVelocity(vx, vy) self.vx, self.vy = vx, vy end
	npc.body = body
	function npc:getState() return self.state end
	return npc
end

local function dist(npc, px, py)
	return math.sqrt((npc.body.x - px) ^ 2 + (npc.body.y - py) ^ 2)
end

T.test('toutes les variétés et les boss restent à portée de frappe, sans entrer dans le joueur', function()
	local kinds = {}
	for category, scale in pairs(zombie_types.RENDER_SCALE) do
		kinds[#kinds + 1] = { name = category, scale = scale, hitbox = 24,
			range = category == 'tank' and 42 or 33 }
	end
	for _, def in ipairs(boss_data.list) do
		kinds[#kinds + 1] = { name = def.id, scale = def.scale, hitbox = 24, range = 46 }
	end
	for _, k in ipairs(kinds) do
		local stop = horde_ai.stopDistance(k.range, k.scale, k.hitbox)
		assert(stop < k.range, k.name .. ' : hors de portée (' .. stop .. ')')
		assert(stop >= math.min(k.hitbox / 2 + 15, k.range - 2), k.name .. ' : corps confondus')
	end
	assert(horde_ai.stopDistance(46, 1.75, 32) > horde_ai.stopDistance(33, 1, 24),
		'un boss reste plus loin qu’un infecté normal')
end)

T.test('superposé : recul progressif jusqu’à la distance, vitesse vers le joueur annulée', function()
	local npc = makeNpc(103, 100)
	npc.body.vx, npc.body.vy = -80, 20
	assert(horde_ai.glueKeepApart(npc, 100, 100))
	assert(dist(npc, 100, 100) <= 9.01, 'pas de saut visible')
	assert(npc.body.vx == 0 and npc.body.vy == 20, 'le glissement de côté reste')
	for _ = 1, 10 do horde_ai.glueKeepApart(npc, 100, 100) end
	assert(math.abs(dist(npc, 100, 100) - horde_ai.stopDistance(33, 1, 24)) < 0.6)
	assert(not horde_ai.glueKeepApart(npc, 100, 100), 'à distance : plus rien ne bouge')
end)

T.test('le recul va à la même vitesse à 30, 60 ou 144 images/s, plus celle du joueur qui avance', function()
	for _, fps in ipairs({ 30, 60, 144 }) do
		local npc = makeNpc(103, 100)
		local _, dx = horde_ai.glueKeepApart(npc, 100, 100, nil, 1 / fps)
		T.assertNear(dx * fps, horde_ai.contactCfg.speed, 1)
		npc = makeNpc(103, 100)
		_, dx = horde_ai.glueKeepApart(npc, 100, 100, nil, 1 / fps, 100, 0)
		T.assertNear(dx * fps, horde_ai.contactCfg.speed + 100, 1)
	end
	-- trop serrés, ils glissent de côté sans dépasser la leur
	local a, b = makeNpc(131, 98), makeNpc(131, 102)
	horde_ai.glueShoulder({ a, b }, 100, 100, nil, 1 / 60)
	assert(math.abs(a.body.y - 98) <= horde_ai.contactCfg.slide / 60 + 0.01 and a.body.y < 98)
end)

T.test('centres confondus, mur derrière, position invalide', function()
	local npc = makeNpc(100, 100)
	assert(horde_ai.glueKeepApart(npc, 100, 100) and dist(npc, 100, 100) > 0)
	npc = makeNpc(103, 100)
	assert(not horde_ai.glueKeepApart(npc, 100, 100, function() return false end))
	assert(npc.body.x == 103, 'jamais poussé dans un mur')
	npc = makeNpc(0 / 0, 100)
	assert(not horde_ai.glueKeepApart(npc, 100, 100))
end)

T.test('contrôleur : poursuivants et convertis oui ; ignorants, à terre et mise à mort non', function()
	local playerState = { id = 'player_main_state' }
	local player = {}
	function player:getState() return playerState end
	_G.getPlayerActor = function() return player end
	_G.game = { worldObject = {
		getPathfindingGrid = function() return setmetatable({}, { __index = function() return 0 end }) end,
		getFloorTileGrid = function() return { worldToIndex = function() return 1 end } end,
	} }
	local hunter, converted, unaware, lying = makeNpc(105, 100), makeNpc(95, 100),
		makeNpc(105, 100), makeNpc(105, 100)
	unaware.__dsSenses = true
	lying.state = { id = 'goon_combat_tripped' }
	local owner = {
		zombies = { { actor = hunter }, { actor = converted, converted = true },
			{ actor = unaware }, { actor = lying } },
		getPlayerPos = function() return 100, 100 end,
		isDormantZombie = function() return false end,
	}
	controller.updateContactDistance(owner)
	assert(hunter.body.x > 105 and converted.body.x < 95)
	assert(unaware.body.x == 105 and lying.body.x == 105)
	playerState = { id = 'player_choking_enemy' }
	local held = makeNpc(105, 100)
	owner.zombies = { { actor = held } }
	controller.updateContactDistance(owner)
	assert(held.body.x == 105)
	_G.getPlayerActor, _G.game = nil, nil
end)

T.run()
