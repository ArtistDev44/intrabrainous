-- Les munitions et le rechargement des égouts (scripts/sewer_reload.lua). Le jeu est imité ;
-- le geste, les sons et le dessin se vérifient en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G._T = function(_, text) return text end
_G.love = { graphics = {} }
_G.priorityRenderer = { add = function() end, remove = function() end }
_G.game = {}
local said = {}
package.loaded['scripts/antidote'] = { isMap = function() return true end }
package.loaded['scripts/hud'] = { message = function(text) said[#said + 1] = text end }
package.loaded['scripts/sewer_gun'] = { ID = 'minigun', RELOAD = 4.5, pick = function() return 'minigun' end }
package.loaded['scripts/sewer_march'] = { CURED = 'ds_soin', AMMO = '7.62', LIMIT = 'ds_mg_limit', GUN = 'ak47',
	armed = function() return true end }
local listener
local horde = { listen = function(fn) listener = fn end }
package.loaded['scripts/sewer_horde'] = horde
local reload = require('scripts/sewer_reload')

local function run()
	said = {}
	local played, facts = {}, {}
	_G.cutscene = { state = { getCutscene = function() end },
		hasPlayedCutsceneID = function(_, id) return played[id] end,
		addPlayedCutsceneID = function(_, id) played[id] = true end }
	local weapon = { id = 'minigun', dsMG = {}, magSize = 800, mag = 2500 }
	local player = { ammo = 30, limit = 210, state = { id = 'player_main_state' }, weapon = weapon }
	function player:getWeaponByID() return weapon end
	function player:getWeapon() return self.weapon end
	function player:isDead() return false end
	function player:getAmmo() return self.ammo end
	function player:getAmmoLimit() return self.limit end
	function player:changeAmmoLimit(_, n) self.limit = self.limit + n end
	function player:giveAmmo(_, n) self.ammo = math.min(self.limit, self.ammo + n) end
	function player:getFact(n) return facts[n] end
	function player:setFact(n, v) facts[n] = v end
	function weapon:reload()
		if self.mag >= self.magSize or player.ammo <= 0 then return end
		self.reloading, self.left = true, 4.5
	end
	_G.getPlayerActor = function() return player end
	local owner = { currentMapID = 'antidote' }
	local function play(seconds)
		for _ = 1, math.floor(seconds * 20) do
			if weapon.reloading then
				weapon.left = weapon.left - 0.05
				if weapon.left <= 0 then
					local n = math.min(player.ammo, weapon.magSize - weapon.mag)
					weapon.mag, player.ammo, weapon.reloading = weapon.mag + n, player.ammo - n, false
				end
			end
			reload.update(owner, 0.05)
		end
	end
	return owner, player, weapon, play, facts
end

T.test('munitions comptées, données une seule fois', function()
	local _, player, weapon, play, facts = run()
	play(1)
	T.assertEqual(weapon.mag, 800)
	T.assertEqual(player.ammo, reload.cfg.total - 800)
	T.assertEqual(facts.ds_mg_limit, reload.cfg.total - 800 - 210)
	weapon.mag = 100
	play(2)
	T.assertEqual(weapon.mag, 100)
	T.assertEqual(player.ammo, reload.cfg.total - 800)
end)

T.test('accalmie : recharge seul, la horde attend la fin du geste', function()
	local owner, player, weapon, play = run()
	play(1)
	weapon.mag = 100
	listener('lull', {}, owner)
	T.assertTrue(horde.hold(owner))
	play(2)
	T.assertTrue(weapon.reloading)
	T.assertTrue(horde.hold(owner))
	play(5)
	T.assertEqual(weapon.mag, 800)
	T.assertEqual(player.ammo, reload.cfg.total - 1500)
	T.assertFalse(horde.hold(owner))
	T.assertEqual(#said, 1)
end)

T.test('jamais bloqué : arme changée, autre état, bande pleine', function()
	local owner, player, weapon, play = run()
	play(1)
	listener('lull', {}, owner)
	play(1)
	T.assertFalse(horde.hold(owner))
	weapon.mag = 100
	listener('lull', {}, owner)
	player.weapon = {}
	play(1)
	T.assertFalse(horde.hold(owner))
	player.weapon, player.state = weapon, { id = 'player_prone' }
	listener('lull', {}, owner)
	play(reload.cfg.hold + 1)
	T.assertFalse(horde.hold(owner))
end)

T.test('bande vide en combat, puis plus rien : bande de secours', function()
	local _, player, weapon, play = run()
	play(1)
	weapon.mag = 0
	play(6)
	T.assertEqual(weapon.mag, 800)
	weapon.mag, player.ammo = 0, 0
	play(reload.cfg.empty + 6)
	T.assertEqual(weapon.mag, reload.cfg.emergency)
end)

os.exit(T.run() and 0 or 1)
