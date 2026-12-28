-- DEAD SIGNAL — tests unitaires du modèle de largages (logique pure)
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local config = require('scripts/config')
local sd = require('scripts/supply_drops')

local cfg = config.ammo

local function newDrops(seed)
	return sd.new(cfg, T.makeRng(seed or 1))
end

T.test('spawn simple et compteur', function()
	local d = newDrops()
	local id = d:spawn(100, 100, cfg.pistolAmmoID, 6)
	T.assertTrue(id ~= nil)
	T.assertEqual(d:count(), 1)
	T.assertEqual(d.totalSpawned, 1)
end)

T.test('plafond de drops au sol : pas de suppression silencieuse', function()
	local d = newDrops()
	for i = 1, cfg.maxDropsOnGround do
		local id = d:spawn(i * 100, 0, cfg.pistolAmmoID, 1)
		T.assertTrue(id ~= nil, 'spawn ' .. i .. ' doit reussir')
	end
	T.assertEqual(d:count(), cfg.maxDropsOnGround)
	local id, merged = d:spawn(99999, 99999, cfg.pistolAmmoID, 1)
	T.assertEqual(id, nil, 'au-dela du plafond : refus')
	T.assertEqual(d:count(), cfg.maxDropsOnGround, 'aucun drop supprime')
end)

T.test('fusion des drops au meme endroit', function()
	local d = newDrops()
	local id1 = d:spawn(100, 100, cfg.pistolAmmoID, 3)
	local id2, merged = d:spawn(110, 105, cfg.pistolAmmoID, 4)
	T.assertEqual(id2, id1, 'meme id apres fusion')
	T.assertTrue(merged)
	T.assertEqual(d:count(), 1)
	T.assertEqual(d.drops[id1].amount, 7)
end)

T.test('pas de fusion entre types de munitions differents', function()
	local d = newDrops()
	local id1 = d:spawn(100, 100, cfg.pistolAmmoID, 3)
	local id2 = d:spawn(100, 100, cfg.shotgunAmmoID, 2)
	T.assertTrue(id1 ~= id2)
	T.assertEqual(d:count(), 2)
end)

T.test('expiration apres dropLifetime avec clignotement final', function()
	local d = newDrops()
	local id = d:spawn(0, 0, cfg.pistolAmmoID, 6)
	-- avancer jusqu'a la zone de clignotement
	d:update(cfg.dropLifetime - cfg.dropBlinkTime - 1)
	T.assertFalse(d.drops[id].blinking)
	d:update(2)
	T.assertTrue(d.drops[id].blinking, 'clignotement dans les 5 dernieres secondes')
	-- expiration
	local expired = d:update(cfg.dropBlinkTime)
	T.assertEqual(#expired, 1)
	T.assertEqual(expired[1], id)
	T.assertEqual(d:count(), 0)
	T.assertEqual(d.totalExpired, 1)
end)

T.test('pickup retire le drop (pas de duplication)', function()
	local d = newDrops()
	local id = d:spawn(50, 50, cfg.pistolAmmoID, 6)
	local got = d:pickup(id)
	T.assertEqual(got.amount, 6)
	T.assertEqual(got.ammoID, cfg.pistolAmmoID)
	T.assertEqual(d:count(), 0)
	-- deuxieme pickup du meme id : nil
	T.assertEqual(d:pickup(id), nil)
	T.assertEqual(d.totalPicked, 1)
end)

T.test('nearest : drop le plus proche dans le rayon', function()
	local d = newDrops()
	local id1 = d:spawn(100, 0, cfg.pistolAmmoID, 1)
	local id2 = d:spawn(200, 0, cfg.pistolAmmoID, 1)
	T.assertEqual(d:nearest(90, 0, 50), id1)
	T.assertEqual(d:nearest(190, 0, 50), id2)
	T.assertEqual(d:nearest(0, 0, 50), nil, 'hors rayon')
end)

T.test('rollZombieDrop : chance 0 => jamais, chance 1 => toujours', function()
	local d = newDrops(5)
	local zNone = { dropChance = 0, dropMin = 3, dropMax = 5 }
	local zAlways = { dropChance = 1, dropMin = 3, dropMax = 5 }
	for i = 1, 100 do
		T.assertEqual(d:rollZombieDrop('normal', zNone, 1), nil)
	end
	for i = 1, 100 do
		local drop = d:rollZombieDrop('normal', zAlways, 1)
		T.assertTrue(drop ~= nil)
		T.assertTrue(drop.amount >= 3 and drop.amount <= 5,
			'quantite dans [3,5] : ' .. drop.amount)
	end
end)

T.test('rollZombieDrop : multiplicateur de difficulte', function()
	local d = newDrops(6)
	local z = { dropChance = 0.5, dropMin = 1, dropMax = 1 }
	-- avec dropMult 0 : jamais
	for i = 1, 50 do
		T.assertEqual(d:rollZombieDrop('normal', z, 0), nil)
	end
end)

T.test('reset : tout a zero', function()
	local d = newDrops()
	d:spawn(0, 0, cfg.pistolAmmoID, 6)
	d:update(cfg.dropLifetime + 1)
	d:reset()
	T.assertEqual(d:count(), 0)
	T.assertEqual(d.totalSpawned, 0)
	T.assertEqual(d.totalExpired, 0)
	T.assertEqual(d.totalPicked, 0)
end)

T.test('1000 cycles spawn/expire/pickup : compteurs coherents', function()
	local d = newDrops(7)
	local rng = T.makeRng(8)
	for i = 1, 1000 do
		if rng() < 0.6 then
			d:spawn(rng() * 1000, rng() * 1000, cfg.pistolAmmoID, 1 + math.floor(rng() * 5))
		end
		d:update(0.5)
		local near = d:nearest(rng() * 1000, rng() * 1000, 100)
		if near then d:pickup(near) end
		-- invariant : jamais plus de drops que le plafond
		T.assertTrue(d:count() <= cfg.maxDropsOnGround)
	end
	T.assertEqual(d.totalSpawned, d.totalExpired + d.totalPicked + d:count(),
		'conservation : spawnes = expires + ramasses + au sol')
end)

T.test('intermissionLoadout : pistolet seul avant deblocage du fusil', function()
	local items = sd.intermissionLoadout(cfg, false, 1)
	T.assertEqual(#items, 1)
	T.assertEqual(items[1].ammoID, cfg.pistolAmmoID)
	T.assertEqual(items[1].amount, cfg.intermissionPistolDrop)
end)

T.test('intermissionLoadout : 12G inclus apres deblocage', function()
	local items = sd.intermissionLoadout(cfg, true, 1)
	T.assertEqual(#items, 2)
	T.assertEqual(items[1].ammoID, cfg.pistolAmmoID)
	T.assertEqual(items[1].amount, cfg.intermissionPistolDrop)
	T.assertEqual(items[2].ammoID, cfg.shotgunAmmoID)
	T.assertEqual(items[2].amount, cfg.intermissionShotgunDrop)
end)

T.test('intermissionLoadout : difficulte, arrondis et multiplicateur zero', function()
	local function scaled(base, mult)
		return math.max(1, math.floor(base * mult + 0.5))
	end
	local easy = sd.intermissionLoadout(cfg, true, 1.5)
	T.assertEqual(easy[1].amount, scaled(cfg.intermissionPistolDrop, 1.5))
	T.assertEqual(easy[2].amount, scaled(cfg.intermissionShotgunDrop, 1.5))
	local hard = sd.intermissionLoadout(cfg, true, 0.75)
	T.assertEqual(hard[1].amount, scaled(cfg.intermissionPistolDrop, 0.75))
	T.assertEqual(hard[2].amount, scaled(cfg.intermissionShotgunDrop, 0.75))
	T.assertEqual(#sd.intermissionLoadout(cfg, true, 0), 0)
	T.assertEqual(#sd.intermissionLoadout(cfg, true, -1), 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
