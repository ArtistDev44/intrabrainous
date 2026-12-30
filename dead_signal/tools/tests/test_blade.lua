-- Katana du mod « Katana » en arme de plus (scripts/blade.lua). Le faux joueur reprend
-- les cases du moteur (player_controller.lua : setPlayerObject, addWeapon, removeWeapon,
-- grabKeyTypeSlot), constatées au désassemblage.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
package.loaded['scripts/log'] = { write = function() end }
local blade = require('scripts/blade')

local PRIMARY, SECONDARY, MISC, MAGLOAD = 1, 2, 3, 4

local function make(id, keyType)
	local w = { id = id, keyType = keyType }
	function w:getID() return self.id end
	function w:getType() return self.keyType == 'ds_blade' and PRIMARY or self.keyType end
	function w:getKeyType() return self.keyType end
	function w:getKey() return self.key end
	function w:setKey(k) self.key = k end
	function w:setOwner(o) self.owner = o end
	return w
end

local KINDS = { katana = PRIMARY, remington_870 = PRIMARY, p320 = SECONDARY,
	medkit = MISC, molotov = MISC }

local function install(withKatana)
	weapons = {
		KEY_TYPE = { PRIMARY = PRIMARY, SECONDARY = SECONDARY, MISC = MISC, MAGLOAD = MAGLOAD },
		registeredByID = { katana = withKatana and {} or nil },
		instantiate = function(_, id) return make(id, KINDS[id]) end,
	}
end

local function newPlayer()
	local p = { weapons = {}, weaponsByType = {},
		weaponsByKey = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 },
		weaponSlotsByKey = { [1] = { 1 }, [2] = { 2 }, [3] = { 3, 4, 5 }, [4] = { 6 } } }
	function p:getWeaponByID(id)
		for _, w in ipairs(self.weapons) do if w.id == id then return w end end
	end
	function p:grabKeyTypeSlot(kind)
		local lowest, index = math.huge, nil
		for i, k in ipairs(self.weaponSlotsByKey[kind]) do
			if k < lowest then lowest, index = k, i end
		end
		if index then table.remove(self.weaponSlotsByKey[kind], index) end
		return lowest
	end
	function p:addWeapon(w, _, _, noEquip)
		local kind = w:getKeyType()
		w:setKey(w.overrideKey or self:grabKeyTypeSlot(kind))
		table.insert(self.weapons, w)
		table.sort(self.weapons, function(a, b) return a.key < b.key end)
		self.weaponsByKey[kind] = self.weaponsByKey[kind] + 1
		self.weaponsByType[w:getType()] = w
		if not noEquip then self.weapon = w end
	end
	function p:removeWeapon(w)
		for i, other in ipairs(self.weapons) do
			if other == w then table.remove(self.weapons, i) end
		end
		local kind = w:getKeyType()
		self.weaponsByKey[kind] = self.weaponsByKey[kind] - 1
		table.insert(self.weaponSlotsByKey[kind], w:getKey())
		if self.weapon == w then self.weapon = nil end
	end
	function p:_equipWeapon(w) self.weapon = w end
	return p
end

local function give(p, id)
	local w = make(id, KINDS[id])
	p:addWeapon(w, false, nil, true)
	return w
end

local function keys(p)
	local out = {}
	for _, w in ipairs(p.weapons) do out[#out + 1] = w.id .. '=' .. tostring(w.key) end
	return table.concat(out, ' ')
end

T.test('mod du katana absent : rien', function()
	install(false)
	local p = newPlayer()
	T.assertEqual(blade.ensure(p), nil)
	T.assertEqual(#p.weapons, 0)
end)

T.test('troisième touche, en plus des deux armes et sans prise en main', function()
	install(true)
	local p = newPlayer()
	local pistol = give(p, 'p320')
	p:_equipWeapon(pistol)
	give(p, 'medkit')
	local katana = blade.ensure(p)
	T.assertTrue(katana ~= nil)
	T.assertEqual(p.weapon, pistol)
	T.assertEqual(keys(p), 'p320=2 katana=3 medkit=4')
	T.assertFalse(katana:canDrop())
	T.assertEqual(p.weaponsByKey[PRIMARY], 0, 'la case principale reste libre')
	local shotgun = give(p, 'remington_870')
	give(p, 'molotov')
	T.assertEqual(keys(p), 'remington_870=1 p320=2 katana=3 medkit=4 molotov=5')
	T.assertEqual(p.weaponsByType[PRIMARY], shotgun)
	T.assertEqual(blade.ensure(p), katana, 'jamais en double')
	T.assertEqual(#p.weapons, 5)
end)

T.test('reprise d\'une sauvegarde : le katana quitte la case principale', function()
	install(true)
	local p = newPlayer()
	local katana = give(p, 'katana') -- rendu sans nos champs : il prend la touche 1
	local shotgun = give(p, 'remington_870') -- et le fusil n'en a plus
	T.assertEqual(shotgun.key, math.huge)
	p:_equipWeapon(katana)
	T.assertEqual(blade.ensure(p), katana)
	T.assertEqual(keys(p), 'remington_870=1 katana=3')
	T.assertEqual(p.weapon, katana, 'toujours en main')
	T.assertEqual(p.weaponsByType[PRIMARY], shotgun)
end)

T.test('armes retirées puis rendues : le katana revient sur la même touche', function()
	install(true)
	local p = newPlayer()
	blade.ensure(p)
	for i = #p.weapons, 1, -1 do p:removeWeapon(p.weapons[i]) end
	give(p, 'medkit')
	blade.ensure(p)
	T.assertEqual(keys(p), 'katana=3 medkit=4')
end)

T.test('modificateur éteint : rien de donné, un katana choisi au menu reste l\'arme principale', function()
	install(true)
	local p = newPlayer()
	give(p, 'p320')
	blade.untangle(p)
	T.assertEqual(keys(p), 'p320=2')
	give(p, 'katana')
	blade.untangle(p)
	T.assertEqual(keys(p), 'katana=1 p320=2', 'laissé comme son mod l\'a prévu')
end)

T.test('modificateur éteint, katana et fusil ensemble : aucun des deux sans touche', function()
	install(true)
	local p = newPlayer()
	give(p, 'katana') -- partie commencée quand il était donné d'office
	local shotgun = give(p, 'remington_870')
	T.assertEqual(shotgun.key, math.huge)
	blade.untangle(p)
	T.assertEqual(keys(p), 'remington_870=1 katana=3')
	blade.untangle(p)
	T.assertEqual(#p.weapons, 2)
	install(false) -- mod du katana retiré depuis
	blade.untangle(newPlayer())
end)

T.test('erreur du jeu : pas de plantage', function()
	install(true)
	weapons.instantiate = function() error('refus') end
	T.assertEqual(blade.ensure(newPlayer()), nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
