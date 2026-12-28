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
	T.assertEqual(ends('pose_maim_28'), '21/15')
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

os.exit(T.run() and 0 or 1)
