-- Mêlée contre un zombie en mouvement, avec la VRAIE recherche de cible du jeu
-- (actor.findMeleeAttackTarget, bytecode de _reference/game_extracted).
package.path = '../../files/?.lua;' .. package.path

local GAME = '../../../_reference/game_extracted/game/actor.lua'
if not io.open(GAME, 'rb') then print('SKIP : jeu extrait absent') os.exit(0) end

local hole
local function zero() return 0 end
hole = setmetatable({}, { __index = function() return hole end, __call = function() return hole end,
	__mul = zero, __add = zero, __sub = zero, __div = zero, __len = zero })
local realRequire = require
function require(name)
	if name:find('^game/') or name:find('^engine/') then return hole end
	return realRequire(name)
end
math.magnitude = function(x, y) return math.sqrt(x * x + y * y) end
math.radianDifference = function(a, b) return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi) end
function table.clearArray(t) for i = #t, 1, -1 do t[i] = nil end end
rawset(_G, 'actor', {})
setmetatable(_G, { __index = function() return hole end })
assert(loadfile(GAME))()
setmetatable(_G, nil)
package.loaded['scripts/log'] = { write = function() end }

local zombie_anim = require('scripts/zombie_anim')

local wall = false -- un obstacle arrête le rayon (mur, vitre)
local function newPlayer()
	local p = { x = 0, y = 0, view = 0, meleeRange = 33, meleeAng = actor.meleeAng, around = {} }
	p.findMeleeAttackTarget = nil
	setmetatable(p, { __index = actor })
	function p:getCenter() return self.x, self.y end
	function p:getMeleePosition() return self.x, self.y end
	function p:getViewAngle() return self.view end
	function p:getAngleTowardsCenter(o) return math.atan2(o.y - self.y, o.x - self.x) end
	function p:getMeleeQueryRange() return 0, 0, 33 end
	function p:runGenericRaycast() return wall and { fraction = 0.5, fixture = {} } or { fraction = 1 } end
	p.quadtree = { query = function() local t = {} for i, n in ipairs(p.around) do t[i] = n end return t end }
	function p:getVirtualHeight() return 0 end
	function p:runGenericRaycastNoObject() return { fixture = wall and {} or nil } end
	return p
end

local function newZombie(x, y)
	local n = { x = x, y = y, animVar = 'none' }
	function n:getCenter() return self.x, self.y end
	function n:getFixture() return self end
	function n:isUnconscious() return false end
	function n:isDead() return self.dead == true end
	return n
end

local vaulting = {}
package.loaded['scripts/window_vault'] = { stateOf = function(n) return vaulting[n] end }

local passed, failed = 0, 0
local function test(name, fn)
	wall, vaulting = false, {}
	local ok, err = pcall(fn)
	if ok then passed = passed + 1
	else failed = failed + 1 print('FAIL ' .. name .. ' : ' .. tostring(err)) end
end

local function setup(x, y)
	local player, z = newPlayer(), newZombie(x, y)
	player.around = { z }
	rawset(_G, 'getPlayerActor', function() return player end) -- le rayon de clearLine
	rawset(_G, 'world', { BITMASK_WORLD = 1 })
	return player, z, { zombies = { { actor = z } } }
end

test('le jeu seul touche un zombie devant', function()
	local player, z = setup(28, 0)
	assert(actor.findMeleeAttackTarget(player) == z)
end)

test('cause : retombé sur le joueur, ou en vol un peu loin, le jeu ne trouve personne', function()
	for _, at in ipairs({ { -5, 3 }, { 1, 8 }, { 42, 0 } }) do
		local player = setup(at[1], at[2])
		assert(actor.findMeleeAttackTarget(player) == nil, at[1] .. ',' .. at[2])
	end
end)

test('collé au joueur : touché de tous les côtés', function()
	for _, at in ipairs({ { -5, 3 }, { 1, 8 }, { -18, 0 } }) do
		local player, z, owner = setup(at[1], at[2])
		local found, mx, my = zombie_anim.meleeCatch(owner, player)
		assert(found == z and mx == 0 and my == 0, at[1] .. ',' .. at[2])
	end
end)

test('en plein saut par la fenêtre : un corps de plus en portée, devant seulement', function()
	local player, z, owner = setup(42, 0)
	assert(zombie_anim.meleeCatch(owner, player) == nil, 'immobile : la portée du jeu')
	vaulting[z] = { phase = 'leap' }
	assert(zombie_anim.meleeCatch(owner, player) == z)
	z.x = -42
	assert(zombie_anim.meleeCatch(owner, player) == nil, 'dans le dos, loin')
	z.x = 60
	assert(zombie_anim.meleeCatch(owner, player) == nil, 'hors de portée')
end)

test('derrière une vitre ou un mur : non', function()
	local player, z, owner = setup(30, 0)
	wall = true
	assert(zombie_anim.meleeCatch(owner, player) == nil)
	vaulting[z] = { phase = 'smash' }
	assert(zombie_anim.meleeCatch(owner, player) == nil, 'vitre intacte')
end)

test('mort : plus de cible', function()
	local player, z, owner = setup(5, 0)
	z.dead = true
	assert(zombie_anim.meleeCatch(owner, player) == nil)
end)

test('le joueur est enveloppé pendant le mode, puis rendu', function()
	local player, z, owner = setup(-5, 3)
	zombie_anim.update(owner, 0.01)
	assert(rawget(player, 'findMeleeAttackTarget'), 'pas enveloppé')
	local found, hit, x, y = player:findMeleeAttackTarget()
	assert(found == z and hit == nil and x == 0 and y == 0)
	zombie_anim.reset()
	assert(rawget(player, 'findMeleeAttackTarget') == nil and player:findMeleeAttackTarget() == nil)
	rawset(_G, 'getPlayerActor', nil)
end)

print(passed .. ' passed, ' .. failed .. ' failed')
os.exit(failed == 0 and 0 or 1)
