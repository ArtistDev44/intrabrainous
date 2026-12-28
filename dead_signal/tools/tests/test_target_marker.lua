-- DEAD SIGNAL — le marqueur de l'ennemi visé (scripts/target_marker.lua). aimObj,
-- backAttackTarget et outlineShader sont vérifiés dans le bytecode du jeu ; ici ils sont imités.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local downedSet = {}
package.loaded['scripts/downed'] = { isDown = function(npc) return downedSet[npc] == true end }
package.loaded['scripts/zombie_types'] = { RENDER_SCALE = { normal = 1, tank = 1.35 } }
local config = require('scripts/config')
local marker = require('scripts/target_marker')

local polygons = 0
love = { graphics = {
	getColor = function() return 1, 2, 3, 4 end,
	setColor = function() end,
	polygon = function() polygons = polygons + 1 end,
} }

local AIM, OTHER = {}, {}
outlineShader = { OUTLINE_COLOR_AIM = AIM, map = {} }
function outlineShader:addDrawObject(obj, color) self.map[obj] = { obj, color } end
function outlineShader:getDrawData(obj) return self.map[obj] end
function outlineShader:removeDrawObject(obj) self.map[obj] = nil end

local drawn = {}
priorityRenderer = {
	add = function(_, o, depth) drawn[o] = depth end,
	remove = function(_, o) drawn[o] = nil end,
}
game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000 }
playerActor = {}

local function npc(dead)
	return { dead = dead, getPos = function() return 100, 200 end }
end

local zombie, civil = npc(), npc()
local owner = {
	currentWorldObj = {}, features = { zombie = true },
	zombies = { { actor = zombie, category = 'normal' } },
}

local function reset()
	marker.stop()
	outlineShader.map, drawn, downedSet, polygons = {}, {}, {}, 0
	playerActor.aimObj, playerActor.backAttackTarget = nil, nil
	owner.features.zombie, config.targetMarker.enabled, game.hudHidden = true, true, nil
	marker.update(owner, 0.1)
end

local function draw()
	polygons = 0
	for o in pairs(drawn) do o:draw() end
	return polygons
end

T.test('le zombie visé a son marqueur, au-dessus du noir', function()
	reset()
	playerActor.aimObj = zombie
	T.assertTrue(draw() > 0)
	for _, depth in pairs(drawn) do T.assertTrue(depth > 1000000 + 5.5) end
end)

T.test('rien sans cible, sur un civil, sur un mort ou HUD caché', function()
	reset()
	T.assertEqual(draw(), 0)
	playerActor.aimObj = civil
	T.assertEqual(draw(), 0)
	playerActor.aimObj = zombie
	zombie.dead = true
	T.assertEqual(draw(), 0)
	zombie.dead = nil
	game.hudHidden = true
	T.assertEqual(draw(), 0)
end)

T.test('un zombie à terre garde le marqueur', function()
	reset()
	local fallen = npc()
	downedSet[fallen] = true
	playerActor.aimObj = fallen
	T.assertTrue(draw() > 0)
end)

T.test('le contour de visée n\'est plus posé sur un zombie, les autres si', function()
	reset()
	outlineShader:addDrawObject(zombie, AIM)
	outlineShader:addDrawObject(civil, AIM)
	T.assertEqual(outlineShader.map[zombie], nil)
	T.assertTrue(outlineShader.map[civil] ~= nil)
	outlineShader:addDrawObject(zombie, OTHER)
	T.assertTrue(outlineShader.map[zombie] ~= nil, 'autre couleur : interaction')
end)

T.test('la prise dans le dos garde son contour', function()
	reset()
	playerActor.backAttackTarget = zombie
	outlineShader:addDrawObject(zombie, AIM)
	T.assertTrue(outlineShader.map[zombie] ~= nil)
end)

T.test('un contour déjà posé est retiré au passage suivant', function()
	reset()
	outlineShader.map[zombie] = { zombie, AIM }
	playerActor.aimObj = zombie
	marker.update(owner, 0.1)
	T.assertEqual(outlineShader.map[zombie], nil)
end)

T.test('hors mode zombie, réglage coupé ou partie finie : le jeu comme avant', function()
	for _, off in ipairs({
		function() owner.features.zombie = false end,
		function() config.targetMarker.enabled = false end,
		function() marker.stop() end,
	}) do
		reset()
		off()
		playerActor.aimObj = zombie
		outlineShader:addDrawObject(zombie, AIM)
		T.assertTrue(outlineShader.map[zombie] ~= nil)
		T.assertEqual(draw(), 0)
	end
end)

T.test('trois styles, et un nom inconnu revient aux coins', function()
	for _, style in ipairs(marker.STYLES) do
		local shapes = marker.shapes(style, 16, 0, 1)
		T.assertTrue(#shapes > 0, style)
		for _, s in ipairs(shapes) do T.assertTrue(#s.points >= 6 and #s.points % 2 == 0, style) end
	end
	T.assertEqual(#marker.shapes('?', 16, 0, 1), #marker.shapes('coins', 16, 0, 1))
end)

local ok = T.run()
os.exit(ok and 0 or 1)
