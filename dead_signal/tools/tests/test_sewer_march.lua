-- La mitrailleuse et la main rendue (scripts/sewer_march.lua). La marche elle-même est jouée par
-- la cinématique du jeu : ses points sont vérifiés par ds_test_antidote_map.py.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local env = {}
package.loaded['scripts/floors'] = { of = function(_, y) if y >= 4000 then return 5 end return nil end }
package.loaded['scripts/antidote_data'] = { march = { gun = { x = 100, y = 100 }, combat = { x = 2000, y = 4700 } } }
local march = require('scripts/sewer_march')

local function newRun(played)
	env = { played = played or {}, said = {}, x = 0, y = 0, weapons = {}, added = 0, equipped = 0, controls = 0 }
	local player = {}
	function player:getCenter() return env.x, env.y end
	function player:isDead() return env.dead == true end
	function player:getWeaponByID(id) return env.weapons[id] end
	function player:addWeapon(w) env.weapons[w.id], env.added = w, env.added + 1 end
	function player:giveAmmo(id, n) env.ammo = { id, n } end
	function player:_equipWeapon() env.equipped = env.equipped + 1 end
	env.owner = { currentMapID = 'antidote' }
	_G.getPlayerActor = function() return player end
	_G.weapons = { instantiate = function(_, id) if env.refused then error('refus') end return { id = id } end }
	_G.sound = { play = function() end }
	_G.cutscene = { state = { getCutscene = function() return env.scene end },
		hasPlayedCutsceneID = function(_, id) return env.played[id] end,
		addPlayedCutsceneID = function(_, id) env.played[id] = true end }
	_G.dialogueHandler = { getDialoguePlayed = function(_, id) return env.said[id] end }
	march.onControl = function(_, _, x, y) env.controls, env.point = env.controls + 1, { x, y } end
end

local function tick(n) for _ = 1, n or 1 do march.update(env.owner) end end

T.test('rien avant la scène, ni sur une autre carte', function()
	newRun()
	tick(3)
	T.assertEqual(env.added, 0)
	env.played.ds_securite, env.owner.currentMapID = true, 'quarantine'
	tick()
	T.assertEqual(env.added, 0)
end)

T.test('scène jouée : l\'arme au pied du râtelier, après la réplique ; la main rendue une fois', function()
	newRun({ ds_securite = true })
	env.scene = { configID = 'ds_securite' }
	env.x, env.y = 100, 100
	tick(3)
	T.assertEqual(env.added, 0, 'réplique pas encore dite')
	env.said.ds_hallucinations_3, env.x = true, 400
	tick()
	T.assertEqual(env.added, 0, 'pas encore à l\'arme')
	env.x = 100
	tick(3)
	T.assertEqual(env.added, 1)
	T.assertEqual(env.ammo[1], march.AMMO)
	T.assertTrue(march.armed())
	T.assertEqual(env.controls, 0)
	env.scene = nil
	tick(3)
	T.assertEqual(env.controls, 1)
	T.assertEqual(env.point[2], 4700)
	T.assertEqual(env.added, 1)
	T.assertEqual(env.equipped, 2, 'remise en main à la fin de la scène')
end)

T.test('scène passée ou partie d\'avant : l\'arme et la main tout de suite, une seule fois', function()
	newRun({ ds_securite = true })
	tick(3)
	T.assertEqual(env.added, 1)
	T.assertEqual(env.controls, 1)
	env.weapons, env.owner.march = {}, nil -- partie reprise, arme abandonnée depuis
	tick(3)
	T.assertEqual(env.added, 1, 'elle n\'est pas redonnée')
	T.assertEqual(env.controls, 2, 'une fois par chargement')
end)

T.test('mort, soin fait, arme refusée : rien ne casse', function()
	newRun({ ds_securite = true })
	env.dead = true
	tick()
	T.assertEqual(env.added, 0)
	newRun({ ds_securite = true, ds_soin = true })
	tick()
	T.assertEqual(env.added, 0)
	newRun({ ds_securite = true })
	env.refused = true
	tick(3)
	T.assertEqual(env.controls, 1)
	T.assertFalse(env.owner.march.failed == true)
end)

T.test('minigun installé : donné, grande bande, réglé puis rendu et retiré au soin', function()
	newRun({ ds_securite = true })
	local removed
	_G.weapons.registeredByID = { minigun = {} }
	_G.weapons.instantiate = function(_, id)
		return setmetatable({ id = id, magSize = 2500, mag = 0, damage = 33, damageMin = 16 },
			{ __index = { setROF = function(self, rof) self.shotDelay = 60 / rof end } })
	end
	local player = _G.getPlayerActor()
	function player:removeWeapon(w) removed, env.weapons[w.id] = w.id, nil end
	tick(2)
	local weapon = env.weapons.minigun
	T.assertTrue(weapon ~= nil)
	T.assertEqual(weapon.magSize, 800)
	T.assertEqual(weapon.reloadDuration, 4.5)
	T.assertEqual(weapon.magInSound, 'ar15_magin')
	T.assertEqual(weapon.damage, 66, 'doublé une seule fois')
	T.assertEqual(weapon.startValue, 900)
	weapon.mag = 3
	tick(3)
	T.assertEqual(weapon.mag, 3, 'les munitions sont comptées')
	weapon.mag = 2500
	tick()
	T.assertEqual(weapon.mag, 800)
	T.assertEqual(weapon.damage, 66)
	env.played.ds_soin = true
	tick(2)
	T.assertEqual(removed, 'minigun')
	T.assertEqual(weapon.damage, 33)
	T.assertEqual(weapon.magSize, 2500)
	T.assertTrue(weapon.startValue == nil and weapon.shotDelay == nil and weapon.canDrop == nil)
end)

T.test('AK que Sean avait déjà : rendu normal au soin, pas retiré', function()
	newRun({ ds_securite = true })
	local own = { id = 'ak47', magSize = 30, mag = 4, damage = 40 }
	env.weapons.ak47 = own
	local player = _G.getPlayerActor()
	function player:removeWeapon() error('retrait interdit') end
	tick(2)
	T.assertEqual(own.mag, 4)
	T.assertEqual(own.magSize, 150)
	env.played.ds_soin = true
	tick()
	T.assertEqual(own.damage, 40)
	T.assertEqual(own.magSize, 30)
	T.assertTrue(own.dsMG == nil)
end)

os.exit(T.run() and 0 or 1)
