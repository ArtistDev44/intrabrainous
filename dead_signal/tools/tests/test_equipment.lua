-- Choix de l'équipement au début d'ANTIDOTE et de QUARANTAINE (scripts/equipment.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'

local busy, introPending = false, false
package.loaded['scripts/bonus_window'] = { canOpen = function() return not busy end }
package.loaded['scripts/intro'] = { isPending = function() return introPending end,
	isOpen = function() return false end }
package.loaded['scripts/log'] = { write = function() end }

local TYPES = { p320 = 2, sf19 = 2, vp9 = 2, mini_uzi = 1, remington_870 = 1, ak47 = 1, medkit = 3 }
local function data(id)
	return { id = id, getType = function() return TYPES[id] end }
end
weapons = {
	getData = function(_, id) return data(id) end,
	registeredByType = { [1] = { data('ak47'), data('remington_870') },
		[2] = { data('vp9'), data('p320'), data('sf19') }, [3] = { data('medkit') }, [4] = { data('mag') } },
}
local inventory = {}
local player = { getWeaponByID = function(_, id) return inventory[id] end }
function getPlayerActor() return player end
local unlocked = {}
-- Comme world.lua : setWeaponOverride(id, état) ; applyWeaponOverride attend { id, état }
-- et plante sur une chaîne (« concatenate local 'id' (a nil value) »).
game = { worldObject = {
	setWeaponOverride = function(_, id, state) unlocked[id] = state end,
	applyWeaponOverride = function(_, data) error("concatenate local 'id' " .. tostring(data[1])) end,
} }

local offered, cancelled, broken
loadoutSelectionMenu = {
	getLoadoutSlotData = function()
		return { { 1, 1, 'mini_uzi' }, { 2, 1, 'vp9' }, { 3, 3 } }
	end,
	createLoadoutMenu = function(self)
		if broken then self.loadoutMenuOpen = true error('menu') end
		offered = game.campaign:getLoadoutWeaponList()
		self.loadoutMenuOpen = true
	end,
	cancel = function(self) self.loadoutMenuOpen, cancelled = false, true end,
}

local equipment = require('scripts/equipment')
local chosen = 0
local function update() equipment.update(function() chosen = chosen + 1 end) end
local function confirm(ids)
	inventory = {}
	for _, id in ipairs(ids) do inventory[id] = {} end
	loadoutSelectionMenu.loadoutMenuOpen = false
	update()
end
local function ids(list)
	local out = {}
	for _, entry in ipairs(list) do out[#out + 1] = entry.id end
	return table.concat(out, ',')
end

local campaign = {}
game.campaign = campaign
inventory = { p320 = {}, throwing_knife = {} }
local world = {}

-- Pas avant la fin de l'introduction, ni sous une autre fenêtre.
equipment.request(world, false)
introPending = true
update()
assert(not equipment.isOpen(), 'ouvert sous l introduction')
introPending, busy = false, true
update()
assert(not equipment.isOpen(), 'ouvert sous une fenêtre')
busy = false
update()
assert(equipment.isOpen())

-- La liste : nos armes seules, chaque catégorie gardée, libres, puis la campagne rendue.
assert(ids(offered[1]) == 'remington_870', ids(offered[1]))
assert(ids(offered[2]) == 'p320,sf19', ids(offered[2]))
assert(ids(offered[3]) == 'medkit')
assert(offered[4] and #offered[4] == 0)
assert(unlocked.p320 and unlocked.remington_870 and not unlocked.ak47)
assert(game.campaign == campaign and rawget(campaign, 'getLoadoutWeaponList') == nil)

-- À l'ouverture : le P320 seul, ni mini Uzi ni VP9.
local slots = loadoutSelectionMenu.loadedLoadout
assert(slots[1] == false and slots[2] == 'p320' and slots[3] == false and slots[5] == false)

update()
assert(chosen == 0, 'rien tant que le menu est là')
confirm({ 'sf19', 'remington_870' })
assert(chosen == 1 and not equipment.isOpen())

-- Mort sur une partie neuve : reproposé, avec le choix précédent ; fermé sans valider.
loadoutSelectionMenu.loadedLoadout = { [1] = 'remington_870', [2] = 'sf19', [3] = 'ak47' }
equipment.request(world, false)
update()
slots = loadoutSelectionMenu.loadedLoadout
assert(slots[1] == 'remington_870' and slots[2] == 'sf19' and slots[3] == false)
loadoutSelectionMenu.loadoutMenuOpen = false
update()
assert(chosen == 1, 'fermeture sans validation')

-- Partie reprise, y compris après une mort sur ce monde : jamais.
local saved = {}
equipment.request(saved, true)
update()
assert(not equipment.isOpen())
equipment.request(saved, false)
update()
assert(not equipment.isOpen(), 'sauvegarde oubliée après la mort')

-- Partie neuve dont l'introduction est déjà notée après une mort : le choix revient.
local fresh = {}
equipment.request(fresh, false, false)
update()
confirm({ 'sf19' })
equipment.request(fresh, false, true)
update()
assert(equipment.isOpen(), 'choix perdu après une mort')
loadoutSelectionMenu.loadoutMenuOpen = false
update()
-- Première vue d'un monde avec introduction déjà notée : sauvegarde, pas de choix.
equipment.request({}, false, true)
update()
assert(not equipment.isOpen())

assert(equipment.carries({ getWeaponByID = function(_, id) return id == 'ds_crossbow' or nil end }))
assert(not equipment.carries({ getWeaponByID = function(_, id) return id == 'medkit' or nil end }))

-- Sans campagne : le prêt ne laisse rien.
game.campaign = nil
equipment.request({}, false)
update()
assert(equipment.isOpen() and game.campaign == nil)
-- Redémarrage pendant le menu : fermé.
equipment.stop()
assert(cancelled and not equipment.isOpen())

-- Menu en panne : partie rendue, arme de départ gardée.
broken, cancelled = true, false
equipment.request({}, false)
update()
assert(cancelled and not equipment.isOpen() and game.campaign == nil)

print('test_equipment OK')
