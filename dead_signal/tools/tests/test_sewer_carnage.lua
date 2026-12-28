-- Le carnage des égouts (scripts/sewer_carnage.lua) : fûts, sang, sauvegarde. Le jeu est imité.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local listener, blasts
package.loaded['scripts/sewer_horde'] = { listen = function(fn) listener = fn end }
package.loaded['scripts/sewer_gun'] = {}
package.loaded['scripts/antidote'] = { isMap = function() return true end }
package.loaded['scripts/global_mode'] = { isWalkable = function() return true end }
package.loaded['scripts/horde_ai'] = { canonicalPlayerPos = function(a) return a.x, a.y end }
package.loaded['scripts/zombie_types'] = {}
package.loaded['scripts/death_effects'] = { markVictim = function() end,
	explode = function(entry, cfg) blasts[#blasts + 1] = { entry, cfg } return true end }
local carnage = require('scripts/sewer_carnage')
local gun = package.loaded['scripts/sewer_gun']

local played, splats, live, player, drawn
local function setup(keep)
	if _G.priorityRenderer then carnage.stop({}) end
	played = keep or {}
	blasts, splats, live, drawn = {}, 0, 0, {}
	player = { PLAYER = true, ACTOR = true }
	_G.getPlayerActor = function() return player end
	_G.game = {}
	_G.priorityRenderer = { add = function(_, o) drawn[o] = true end, remove = function(_, o) drawn[o] = nil end }
	_G.cutscene = { state = { getCutscene = function() end },
		hasPlayedCutsceneID = function(_, id) return played[id] end,
		addPlayedCutsceneID = function(_, id) played[id] = true end }
	_G.objects = { create = function()
		splats, live = splats + 1, live + 1
		local s = {}
		for _, name in ipairs({ 'setDepth', 'setType', 'setPos', 'setOwner', 'assignID', 'onPlacedIntoMap' }) do s[name] = function() end end
		s.remove = function() live = live - 1 end
		return s
	end }
	local owner = { zombies = {}, deathEffects = {} }
	owner.px, owner.py = 128.5 * 16, 295.5 * 16
	function owner:getPlayerPos() return self.px, self.py end
	carnage.update(owner, 0.05)
	return owner
end

local function barrel(n) local s = carnage.BARRELS[n] return s[1] * 16, s[2] * 16 end
local function shoot(n, times)
	local x, y = barrel(n)
	for _ = 1, times do gun.onTravel(x - 40, y, x + 40, y) end
end
local function crowd(owner, n)
	local x, y = barrel(n)
	for i = 1, 4 do owner.zombies[i] = { actor = { ACTOR = true, x = x + i * 10, y = y } } end
end

T.test('un fût saute sous les balles quand des infectés sont dans le souffle, une seule fois', function()
	local owner = setup()
	shoot(1, carnage.cfg.hits)
	carnage.update(owner, 0.05)
	T.assertEqual(#blasts, 0, 'seul, il tient')
	crowd(owner, 1)
	shoot(1, 1)
	carnage.update(owner, 0.05)
	T.assertEqual(#blasts, 1)
	shoot(1, 50)
	carnage.update(owner, 0.05)
	T.assertEqual(#blasts, 1)
	T.assertTrue(played[carnage.DONE .. 1])
	carnage.stop(owner)
	owner = setup(played)
	T.assertEqual(#owner.sewerCarnage.barrels, #carnage.BARRELS - 1, 'pas de retour à la reprise')
end)

T.test("l'explosion n'atteint que les infectés ; ni Sean ni un allié", function()
	local owner = setup()
	crowd(owner, 1)
	shoot(1, carnage.cfg.hits)
	carnage.update(owner, 0.05)
	local damageFor = blasts[1][2].damageFor
	T.assertEqual(damageFor(player), false)
	T.assertEqual(damageFor({ ACTOR = true }), false)
	T.assertEqual(damageFor(owner.zombies[1].actor), carnage.cfg.damage)
	T.assertEqual(damageFor({}), nil)
end)

T.test('une balle loin de Sean ou à côté ne compte pas', function()
	local owner = setup()
	shoot(10, carnage.cfg.forced + 5)
	local x, y = barrel(1)
	for _ = 1, 60 do gun.onTravel(x - 40, y + 30, x + 40, y + 30) end
	carnage.update(owner, 0.05)
	T.assertEqual(#blasts, 0)
end)

T.test('chaque mort saigne ; les flaques sont plafonnées et retirées au départ', function()
	local owner = setup()
	for _ = 1, 600 do
		listener('kill', { x = owner.px + 100, y = owner.py }, owner)
		carnage.update(owner, 0.05)
	end
	T.assertTrue(splats > carnage.cfg.maxSplats)
	T.assertEqual(live, carnage.cfg.maxSplats)
	carnage.stop(owner)
	T.assertEqual(live, 0)
	T.assertEqual(next(drawn), nil)
end)

T.run()
