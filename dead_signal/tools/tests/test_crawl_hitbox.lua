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
	T.assertEqual(fixtures[1].shape.x, 13)
	T.assertEqual(fixtures[2].shape.x, -13)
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

os.exit(T.run() and 0 or 1)
