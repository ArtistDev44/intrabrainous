-- Un rampant se touche sur toute sa longueur.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local crawl_hitbox = require('scripts/crawl_hitbox')

local fixtures = {}
local physics = {
	newCircleShape = function() local s = {} s.setPoint = function(self, x, y) self.x, self.y = x, y end return s end,
	newFixture = function(_, shape)
		local f = { shape = shape }
		f.setUserData = function(self, v) self.data = v end
		f.setFilterData = function(self, c, m) self.category, self.mask = c, m end
		f.getShape = function(self) return self.shape end
		f.destroy = function(self) self.destroyed = true end
		fixtures[#fixtures + 1] = f
		return f
	end,
}

local function zombie(maim)
	local npc = { __dsMaim = maim, hits = 0 }
	npc.body = { getAngle = function() return 0 end }
	npc.fixture = { getUserData = function() return npc end, getFilterData = function() return 4 end }
	npc.getViewAngleRad = function() return 0 end
	npc.onHitBullet = function(self) self.hits = self.hits + 1 end
	return npc
end

T.test('rampant : tête et jambes touchables, sans rien heurter ; une balle ne blesse qu une fois', function()
	local crawler, standing = zombie('crawl'), zombie(nil)
	crawl_hitbox.update(0.02, { { actor = crawler }, { actor = standing } }, physics)
	T.assertEqual(crawl_hitbox.count(crawler), 2)
	T.assertEqual(crawl_hitbox.count(standing), 0)
	T.assertEqual(fixtures[1].shape.x, 11) -- la tête porte plus loin que les jambes
	T.assertEqual(fixtures[2].shape.x, -3)
	T.assertEqual(fixtures[1].mask, 0)
	T.assertTrue(fixtures[1].data == crawler)
	local bullet = {}
	crawler:onHitBullet(bullet)
	crawler:onHitBullet(bullet)
	T.assertEqual(crawler.hits, 1)
	crawler.dead = true
	crawl_hitbox.update(0.02, { { actor = crawler } }, physics)
	T.assertEqual(crawl_hitbox.count(crawler), 0)
	T.assertTrue(fixtures[1].destroyed and fixtures[2].destroyed, 'le cadavre reprend son corps')
end)

T.test('en plein plongeon : tête et jambes touchables, plus rien une fois debout', function()
	local zombie_anim = require('scripts/zombie_anim')
	local diver, st = zombie(nil), { leap = 0.2 }
	local real = zombie_anim.stateOf
	zombie_anim.stateOf = function(npc) return npc == diver and st or nil end
	crawl_hitbox.update(0.02, { { actor = diver } }, physics)
	T.assertEqual(crawl_hitbox.count(diver), 2)
	st.leap = nil
	crawl_hitbox.update(0.02, { { actor = diver } }, physics)
	zombie_anim.stateOf = real
	T.assertEqual(crawl_hitbox.count(diver), 0)
end)

T.test('la masse posée par le jeu survit au retrait des zones', function()
	local npc = zombie('crawl')
	local mass = 10
	npc.body.getMass = function() return mass end
	npc.body.setMass = function(_, m) mass = m end
	local real = physics.newFixture
	physics.newFixture = function(...)
		local f = real(...)
		f.destroy = function() mass = 0.2 end -- Box2D : ResetMassData
		return f
	end
	crawl_hitbox.update(0.02, { { actor = npc } }, physics)
	npc.dead = true
	crawl_hitbox.update(0.02, { { actor = npc } }, physics)
	physics.newFixture = real
	T.assertEqual(mass, 10)
end)

T.test('zones à la mesure de l image : chute, au sol, plongeon, amputé debout', function()
	local function ends(name) local f, b = crawl_hitbox.extents(name) return f .. '/' .. b end
	T.assertEqual(ends('death_1_3'), '10/10')
	T.assertEqual(ends('death_1_15'), '25/25')
	T.assertEqual(ends('death_3_6'), '25/25')
	T.assertEqual(ends('pose_down_7'), '26/26')
	T.assertEqual(ends('pose_dive_1'), '23/17')
	T.assertEqual(ends('pose_maim_9'), '15/15')
	T.assertEqual(ends('pose_maim_28'), '22/16')
	T.assertEqual(ends('pose_slump_1'), '14/24')
	T.assertEqual(ends('ko'), '26/26')
end)

T.test('surlignage : le contour reprend l image montrée, pas celle du jeu', function()
	local anim = { curFrame = 'debout', origOffX = 24, origOffY = 24 }
	function anim:drawAnimation() end
	local drawn
	local avatar = { animsBySection = { anim } }
	function avatar:rawDrawSectionNoColor(section, rot, x, y)
		local a = self.animsBySection[section]
		drawn = { a.curFrame, rot, x, y, a.origOffX }
	end
	local npc = zombie(nil)
	npc.avatar = avatar
	crawl_hitbox.update(0.02, { { actor = npc } }, physics)
	anim.curFrame, anim.origOffX = 'couché', 20
	anim:drawAnimation(5, 6, 1.5) -- ce que scripts/downed.lua montre
	anim.curFrame, anim.origOffX = 'debout', 24
	avatar:rawDrawSectionNoColor(1, 0, 100, 100)
	T.assertEqual(table.concat(drawn, ' '), 'couché 1.5 5 6 20')
	T.assertEqual(anim.curFrame, 'debout')
end)

T.test('visé au sol : contour orangé à toute distance ; la silhouette verte s efface de près', function()
	local orange = { unpack = function() return 255, 150, 0, 255 end }
	local color
	local had = _G.love
	_G.love = { graphics = { setColor = function(...) color = table.concat({ ... }, ' ') end } }
	_G.outlineShader = { OUTLINE_COLOR_AIM = orange }
	local player = { getCenter = function() return 0, 0 end }
	local before = _G.getPlayerActor
	_G.getPlayerActor = function() return player end
	local function outline(npc, distance, aimed)
		local drawn = false
		local avatar = { animsBySection = {}, rawDrawSectionNoColor = function() drawn = true end }
		npc.avatar, npc.getCenter = avatar, function() return distance, 0 end
		player.aimObj, color = aimed and npc or nil, 'vert'
		crawl_hitbox.update(0.02, { { actor = npc } }, physics)
		avatar:rawDrawSectionNoColor(1, 0, 0, 0)
		return drawn and color or 'rien'
	end
	local function down() local npc = zombie(nil) npc.unconscious = true return npc end
	T.assertEqual(outline(down(), 15, true), '255 150 0 255', 'visé de près')
	T.assertEqual(outline(down(), 45, true), '255 150 0 255', 'visé, « Achever » à portée : pas de vert')
	T.assertEqual(outline(down(), 200, true), '255 150 0 255', 'visé de loin')
	T.assertEqual(outline(down(), 15, false), 'rien', 'à portée sans viser : le joueur reste visible')
	T.assertEqual(outline(down(), 45, false), 'vert')
	T.assertEqual(outline(zombie(nil), 15, true), 'vert', 'debout : la couleur reste celle du jeu')
	_G.love, _G.outlineShader, _G.getPlayerActor = had, nil, before
end)

T.test('immobile : le corps est reposé quand une zone bouge (boîte de Box2D), pas sinon', function()
	local npc = zombie('crawl')
	local moved, angle = 0, 0
	npc.body.getPosition = function() return 3, 4 end
	npc.body.setPosition = function() moved = moved + 1 end
	npc.getViewAngleRad = function() return angle end
	crawl_hitbox.update(0.02, { { actor = npc } }, physics)
	crawl_hitbox.update(0.02, { { actor = npc } }, physics)
	T.assertEqual(moved, 1)
	angle = math.pi / 2
	crawl_hitbox.update(0.02, { { actor = npc } }, physics)
	T.assertEqual(moved, 2)
end)

T.test('assommé qui va se relever : touchable sur toute sa longueur, plus une fois mort', function()
	local body = zombie(nil)
	body.unconscious = true
	local from = #fixtures
	crawl_hitbox.update(0.02, {}, physics, { { npc = body } })
	T.assertEqual(crawl_hitbox.count(body), 2)
	T.assertEqual(fixtures[from + 1].shape.x, 16)
	T.assertEqual(fixtures[from + 2].shape.x, -16)
	body.dead = true
	crawl_hitbox.update(0.02, {}, physics, { { npc = body } })
	T.assertEqual(crawl_hitbox.count(body), 0)
end)

os.exit(T.run() and 0 or 1)
