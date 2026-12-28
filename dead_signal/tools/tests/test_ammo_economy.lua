-- DEAD SIGNAL — tests unitaires de l'économie de munitions (logique pure)
-- Exécution : luajit test_ammo_economy.lua (depuis tools/tests/) ou run_tests.sh
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local config = require('scripts/config')
local ae = require('scripts/ammo_economy')

local cfg = config.ammo
local pistolCapacity = cfg.magSize + (cfg.chamberAmount or 0)
local shotgunCapacity = cfg.shotgunMagSize + (cfg.shotgunChamberAmount or 0)

local function newEconomy()
	local e = ae.new(cfg)
	e:reset()
	return e
end

-- ---------------------------------------------------------------------------
-- État initial
-- ---------------------------------------------------------------------------

T.test('reset : chargeur plein + reserve de depart', function()
	local e = newEconomy()
	T.assertEqual(e:getMag(cfg.pistolWeaponID), pistolCapacity)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.startReserve)
	T.assertEqual(e:totalActive(), pistolCapacity + cfg.startReserve)
end)

T.test('pas de duplication d arme', function()
	local e = newEconomy()
	local ok, err = e:addWeapon(cfg.pistolWeaponID, cfg.magSize, cfg.pistolAmmoID, cfg.reserveCap)
	T.assertFalse(ok)
	T.assertEqual(err, 'weapon_already_present')
end)

-- ---------------------------------------------------------------------------
-- Tir et clic a vide
-- ---------------------------------------------------------------------------

T.test('tir : decremente le chargeur, clic a vide ne consomme rien', function()
	local e = newEconomy()
	for i = 1, pistolCapacity do
		T.assertEqual(e:fire(), 'fired')
	end
	T.assertEqual(e:getMag(), 0)
	-- clics a vide : rien ne change
	for i = 1, 10 do
		T.assertEqual(e:fire(), 'empty')
	end
	T.assertEqual(e:getMag(), 0)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.startReserve)
end)

-- ---------------------------------------------------------------------------
-- Rechargement
-- ---------------------------------------------------------------------------

T.test('rechargement complet depuis reserve suffisante', function()
	local e = newEconomy()
	while e:fire() == 'fired' do end  -- vider le chargeur
	local transferred = e:reload()
	T.assertEqual(transferred, pistolCapacity)
	T.assertEqual(e:getMag(), pistolCapacity)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.startReserve - pistolCapacity)
end)

T.test('rechargement partiel : reserve insuffisante', function()
	local e = newEconomy()
	-- vider chargeur ET reserve sauf 5 cartouches
	while e:fire() == 'fired' do end
	e.reserves[cfg.pistolAmmoID] = 5
	local transferred = e:reload()
	T.assertEqual(transferred, 5)
	T.assertEqual(e:getMag(), 5)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), 0)
	-- deuxieme rechargement : reserve vide -> 0
	T.assertEqual(e:reload(), 0)
	T.assertEqual(e:getMag(), 5)
end)

T.test('rechargement sur chargeur plein : 0 transfere', function()
	local e = newEconomy()
	T.assertEqual(e:reload(), 0)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.startReserve)
end)

T.test('rechargement interrompu : etat coherent (conservation)', function()
	local e = newEconomy()
	-- simule : 3 tirs, rechargement partiel manuel (transfert de 4), 2 tirs
	 e:fire(); e:fire(); e:fire()
	local before = e:getMag() + e:getReserve(cfg.pistolAmmoID)
	-- transfert manuel partiel de 4 (comme un reload interromptu)
	local w = e.weapons[cfg.pistolWeaponID]
	local move = math.min(4, e.reserves[cfg.pistolAmmoID], ae.capacity(w) - w.mag)
	w.mag = w.mag + move
	e.reserves[cfg.pistolAmmoID] = e.reserves[cfg.pistolAmmoID] - move
	local after = e:getMag() + e:getReserve(cfg.pistolAmmoID)
	T.assertEqual(after, before, 'conservation des munitions')
	T.assertTrue(e:getMag() <= ae.capacity(w))
end)

-- ---------------------------------------------------------------------------
-- Ramassage
-- ---------------------------------------------------------------------------

T.test('ramassage plafonne a la reserve max', function()
	local e = newEconomy()
	e.reserves[cfg.pistolAmmoID] = cfg.reserveCap - 2
	local added, refused = e:pickup(cfg.pistolAmmoID, 10)
	T.assertEqual(added, 2)
	T.assertFalse(refused)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.reserveCap)
end)

T.test('ramassage refuse quand reserve pleine (message HUD)', function()
	local e = newEconomy()
	e.reserves[cfg.pistolAmmoID] = cfg.reserveCap
	local added, refused = e:pickup(cfg.pistolAmmoID, 6)
	T.assertEqual(added, 0)
	T.assertTrue(refused)
	T.assertEqual(e.lastPickupRefused.reason, 'full')
	T.assertTrue(e:wouldRefusePickup(cfg.pistolAmmoID))
end)

T.test('ramassage normal', function()
	local e = newEconomy()
	-- Depart 51 = plafond 51 : la reserve est pleine au depart, un ramassage
	-- y est refuse (plafond reel). On consomme d'abord pour faire de la place,
	-- comme en milieu de run reel.
	e.reserves[cfg.pistolAmmoID] = cfg.reserveCap - 10
	local before = e:getReserve(cfg.pistolAmmoID)
	local added, refused = e:pickup(cfg.pistolAmmoID, 6)
	T.assertEqual(added, 6)
	T.assertFalse(refused)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), before + 6)
end)

T.test('depart 51 = plafond maxAmmo : ramassage refuse tant que la reserve est pleine', function()
	local e = newEconomy()
	T.assertEqual(cfg.startReserve, 51, 'depart au maximum vanilla (dump P320 maxAmmo=51)')
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.reserveCap)
	local added, refused = e:pickup(cfg.pistolAmmoID, 6)
	T.assertEqual(added, 0)
	T.assertTrue(refused)
	T.assertEqual(e.lastPickupRefused.reason, 'full')
	T.assertTrue(e:wouldRefusePickup(cfg.pistolAmmoID))
	-- apres avoir tire et recharge, la place revient et le ramassage reussit
	while e:fire() == 'fired' do end
	e:reload()
	T.assertFalse(e:wouldRefusePickup(cfg.pistolAmmoID))
	local added2, refused2 = e:pickup(cfg.pistolAmmoID, 6)
	T.assertEqual(added2, 6)
	T.assertFalse(refused2)
end)

-- ---------------------------------------------------------------------------
-- Robustesse : milliers d'operations aleatoires, invariants permanents
-- ---------------------------------------------------------------------------

T.test('10000 operations aleatoires : jamais negatif, jamais au-dessus des plafonds', function()
	local e = newEconomy()
	local rng = T.makeRng(2024)
	for i = 1, 10000 do
		local r = rng()
		if r < 0.45 then
			e:fire()
		elseif r < 0.75 then
			e:reload()
		elseif r < 0.95 then
			e:pickup(cfg.pistolAmmoID, 1 + math.floor(rng() * 8))
		else
			-- drop de ravitaillement intermission
			e:pickup(cfg.pistolAmmoID, cfg.intermissionPistolDrop)
		end
		-- invariants apres CHAQUE operation
		local w = e.weapons[cfg.pistolWeaponID]
		T.assertTrue(w.mag >= 0, 'chargeur negatif op ' .. i)
		T.assertTrue(w.mag <= ae.capacity(w), 'chargeur au-dessus capacite op ' .. i)
		local res = e.reserves[cfg.pistolAmmoID]
		T.assertTrue(res >= 0, 'reserve negative op ' .. i)
		T.assertTrue(res <= cfg.reserveCap, 'reserve au-dessus plafond op ' .. i)
	end
end)

T.test('conservation : reload ne cree ni ne detruit de munitions', function()
	local e = newEconomy()
	local rng = T.makeRng(77)
	for i = 1, 5000 do
		if rng() < 0.5 then e:fire() end
		local before = e:getMag() + e:getReserve(cfg.pistolAmmoID)
		e:reload()
		local after = e:getMag() + e:getReserve(cfg.pistolAmmoID)
		T.assertEqual(after, before, 'conservation op ' .. i)
	end
end)

T.test('epuisement total puis ravitaillement : pas de blocage absolus', function()
	local e = newEconomy()
	-- tout tirer, tout recharger jusqu'a epuisement
	local guard = 0
	while e:totalActive() > 0 and guard < 10000 do
		guard = guard + 1
		if e:fire() == 'empty' then e:reload() end
	end
	T.assertEqual(e:totalActive(), 0)
	T.assertEqual(e:fire(), 'empty')
	-- ravitaillement intermission : cfg.intermissionPistolDrop cartouches (36)
	e:pickup(cfg.pistolAmmoID, cfg.intermissionPistolDrop)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.intermissionPistolDrop)
	e:reload()
	T.assertTrue(e:getMag() > 0, 'peut recharger apres ravitaillement')
end)

-- ---------------------------------------------------------------------------
-- Reset / redemarrage
-- ---------------------------------------------------------------------------

T.test('reset apres utilisation : tout est reinitialise', function()
	local e = newEconomy()
	for i = 1, 50 do e:fire() end
	e:reload()
	e:pickup(cfg.pistolAmmoID, 10)
	e:addWeapon(cfg.shotgunWeaponID, cfg.shotgunMagSize, cfg.shotgunAmmoID,
		cfg.shotgunReserveCap, shotgunCapacity, cfg.shotgunChamberAmount)
	e:reset()
	T.assertEqual(e:getMag(cfg.pistolWeaponID), pistolCapacity)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.startReserve)
	T.assertEqual(e.weapons[cfg.shotgunWeaponID], nil, 'fusil a pompe retire au reset')
	T.assertEqual(e:totalActive(), pistolCapacity + cfg.startReserve)
end)

T.test('syncFromGame : clamp des valeurs hors limites', function()
	local e = newEconomy()
	e:syncFromGame(cfg.pistolWeaponID, -5, 99999)
	T.assertEqual(e:getMag(), 0)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), cfg.reserveCap)
	e:syncFromGame(cfg.pistolWeaponID, 9999, -3)
	T.assertEqual(e:getMag(), pistolCapacity)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), 0)
end)

T.test('alerte munitions basses sous le seuil', function()
	local e = newEconomy()
	T.assertFalse(e:isLowAmmo())
	e.reserves[cfg.pistolAmmoID] = 0
	while e:getMag() >= cfg.lowAmmoAlert do e:fire() end
	T.assertTrue(e:isLowAmmo())
	-- exactement au seuil : pas encore en alerte
	local e2 = newEconomy()
	e2.reserves[cfg.pistolAmmoID] = 0
	while e2:getMag() > cfg.lowAmmoAlert do e2:fire() end
	T.assertFalse(e2:isLowAmmo())
end)

T.test('arme secondaire (fusil a pompe) : chargeur et reserve separes', function()
	local e = newEconomy()
	e:addWeapon(cfg.shotgunWeaponID, cfg.shotgunMagSize, cfg.shotgunAmmoID,
		cfg.shotgunReserveCap, shotgunCapacity, cfg.shotgunChamberAmount)
	e.reserves[cfg.shotgunAmmoID] = cfg.shotgunStartReserve
	e:setActiveWeapon(cfg.shotgunWeaponID)
	T.assertEqual(e:getMag(), shotgunCapacity)
	-- tirer au fusil ne touche pas la reserve pistolet
	local pistolReserve = e:getReserve(cfg.pistolAmmoID)
	e:fire()
	T.assertEqual(e:getMag(), shotgunCapacity - 1)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), pistolReserve)
	-- recharger le fusil puise dans la reserve 12G, pas 9x19MM
	e:reload()
	T.assertEqual(e:getReserve(cfg.shotgunAmmoID), cfg.shotgunStartReserve - 1)
	T.assertEqual(e:getReserve(cfg.pistolAmmoID), pistolReserve)
end)

T.test('calibration reelle : capacites chambre comprise et reserves maximales', function()
	T.assertEqual(cfg.magSize, 17)
	T.assertEqual(cfg.chamberAmount, 1)
	T.assertEqual(pistolCapacity, 18)
	T.assertEqual(cfg.reserveCap, 51)
	-- dump reel game/weapons/p320.lua : maxAmmo=51, ammoOnGive=34, damage=31
	T.assertEqual(cfg.startReserve, 51, 'depart au maximum vanilla maxAmmo=51')
	T.assertTrue(cfg.startReserve <= cfg.reserveCap, 'depart jamais au-dessus du plafond')
	T.assertEqual(cfg.shotgunMagSize, 5)
	T.assertEqual(cfg.shotgunChamberAmount, 1)
	T.assertEqual(shotgunCapacity, 6)
	T.assertEqual(cfg.shotgunReserveCap, 25)
	-- arbitrage parent accompagnant le x3 de vagues
	T.assertEqual(cfg.shotgunUnlockWave, 2, 'fusil a pompe des la vague 2')
	T.assertEqual(cfg.intermissionPistolDrop, 36)
	T.assertEqual(cfg.intermissionShotgunDrop, 8)
	T.assertEqual(cfg.maxDropsOnGround, 24)
	T.assertEqual(config.zombies.normal.dropChance, 0.45)
	T.assertEqual(config.zombies.sprinter.dropChance, 0.30)
	T.assertEqual(config.zombies.tank.dropChance, 1.0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
