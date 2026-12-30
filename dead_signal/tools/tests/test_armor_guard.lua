-- DEAD SIGNAL — l'armure du jeu face aux morsures et à la contamination (scripts/armor_guard.lua).
-- Avec le code extrait du jeu, les vraies armures (game/armor.lua) encaissent ; sans lui (il
-- n'est jamais distribué), seule une armure imitée est essayée.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local logs = {}
package.loaded['scripts/log'] = { write = function(text) logs[#logs + 1] = text end }
local config = require('scripts/config')
local guard = require('scripts/armor_guard')
local infection = require('scripts/infection')
local kinds = config.armorGuard.kinds

local fired, sounds, degrade = {}, {}, 1
events = {
	new = function(_, name) return name end,
	fire = function(_, name, ...) fired[#fired + 1] = { name, ... } end,
}
game = { difficulty = { getArmorDegradeMultiplier = function() return degrade end,
	getArmorProtection = function() return 1 end } }
sound = { play = function(_, name) sounds[#sounds + 1] = name end }
color = function(...) return { ... } end
_T = function(_, text) return text end
armor = { EVENTS = { DAMAGED = 'armorDamaged', BROKEN = 'armorBroken' } }

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/armor.lua', 'rb')
if probe then
	probe:close()
	dofile(ROOT .. 'game/armor.lua')
end

local DURABILITY = { kevlar = 450, plate = 250, plate_kevlar = 250, plate_kevlar_leftover = 450 }

--- Un joueur du jeu, du côté de l'armure (player_controller:setArmor).
local function wearing(id, state)
	local player = { regen = 0 }
	function player:getArmor() return self.armor end
	function player:setArmor(new)
		self.armor = new
		if new then new.owner = self end
	end
	function player:addHealthRegen() self.regen = self.regen + 1 end
	if id then
		local new
		if probe and DURABILITY[id] then
			new = armor.instantiate(id)
			T.assertEqual(new.durability, DURABILITY[id], id)
		else
			new = { id = id, durability = DURABILITY[id] or 300 }
			new.health = new.durability
			function new:onBreak() self.owner:setArmor(nil) end
		end
		new.health = new.durability * (state or 1)
		player:setArmor(new)
	end
	fired, sounds, logs, degrade = {}, {}, {}, 1
	return player
end

T.test('sans armure : rien ne change', function()
	local player = wearing(nil)
	T.assertEqual(guard.factor(player), 1)
	T.assertEqual(guard.bite(player, 16), 16)
	T.assertEqual(#fired, 0)
	T.assertEqual(guard.factor(nil), 1)
	T.assertEqual(guard.factor({}), 1)
end)

T.test('le kevlar arrête plus de dents que la plaque, les deux ensemble plus encore, jamais tout', function()
	local kevlar, plate = guard.share(wearing('kevlar')), guard.share(wearing('plate'))
	local both = guard.share(wearing('plate_kevlar'))
	T.assertNear(kevlar, 0.45)
	T.assertNear(plate, 0.25)
	T.assertNear(both, 0.6)
	T.assertTrue(plate < kevlar and kevlar < both and both <= config.armorGuard.max and config.armorGuard.max < 1)
end)

T.test('abîmée, elle protège moins, selon son état', function()
	for id, range in pairs(kinds) do
		local last = 1
		for _, state in ipairs({ 1, 0.75, 0.5, 0.25, 0.01 }) do
			local share = guard.share(wearing(id, state))
			T.assertTrue(share < last and share > 0, id .. ' à ' .. state)
			last = share
		end
		T.assertNear(guard.share(wearing(id, 0.5)), (range.new + range.worn) / 2, 1e-9, id)
	end
end)

T.test('la plaque cède sur un kevlar neuf : la protection ne fait pas de bond', function()
	T.assertNear(guard.share(wearing('plate_kevlar', 0)), guard.share(wearing('plate_kevlar_leftover')), 1e-9)
end)

T.test('une morsure use l armure des dégâts bruts, au réglage de la difficulté, sans rendre de vie', function()
	local player = wearing('kevlar')
	T.assertNear(guard.bite(player, 16), 16 * 0.55)
	T.assertEqual(player.armor.health, 450 - 16)
	T.assertEqual(#fired, 1)
	T.assertEqual(fired[1][1], armor.EVENTS.DAMAGED)
	T.assertEqual(fired[1][2], player.armor)
	degrade = 0.5
	guard.bite(player, 16)
	T.assertEqual(player.armor.health, 450 - 16 - 8)
	T.assertEqual(player.regen, 0)
end)

T.test('lire la protection (griffure) n use rien', function()
	local player = wearing('plate')
	guard.factor(player)
	T.assertEqual(player.armor.health, 250)
	T.assertEqual(#fired, 0)
end)

T.test('elle cède : le jeu la retire, le coup qui la brise est encore amorti', function()
	local player = wearing('kevlar', 10 / 450)
	local worn = player.armor
	T.assertTrue(guard.bite(player, 16) < 16)
	T.assertEqual(player.armor, nil)
	T.assertEqual(fired[#fired][1], armor.EVENTS.BROKEN)
	T.assertEqual(fired[#fired][2], worn)
	T.assertEqual(fired[#fired][3], player)
	T.assertEqual(guard.bite(player, 16), 16, 'ensuite, plus rien')
end)

if probe then
	T.test('vraies armures : la plaque brisée laisse le kevlar neuf', function()
		local player = wearing('plate_kevlar', 10 / 250)
		guard.bite(player, 16)
		T.assertEqual(player.armor.id, 'plate_kevlar_leftover')
		T.assertEqual(player.armor.health, 450)
		T.assertNear(guard.share(player), 0.45)
		T.assertTrue(#sounds > 0, 'le bris du jeu s entend')
	end)

	T.test('vraies armures : toutes celles du jeu sont réglées', function()
		for _, data in ipairs(armor.registered) do T.assertTrue(kinds[data.id] ~= nil, data.id) end
	end)
end

T.test('armure inconnue : valeur moyenne ; armure ou API abîmée : comme sans armure', function()
	T.assertNear(guard.share(wearing('autre_mod')), config.armorGuard.other.new)
	T.assertEqual(guard.factor({ getArmor = function() error('boum') end }), 1)
	T.assertEqual(guard.factor({ getArmor = function() return { id = 'kevlar' } end }), 1)
	T.assertEqual(guard.factor({ getArmor = function() return { id = 'kevlar', health = 0, durability = 0 } end }), 1)
	T.assertEqual(guard.bite({ getArmor = function() error('boum') end }, 16), 16)
	local player = wearing('kevlar', 0.01)
	function player.armor:onBreak() error('boum') end
	T.assertTrue(guard.bite(player, 16) < 16, 'une panne d usure ne coûte rien au joueur')
	T.assertEqual(#logs, 1)
	local difficulty = game.difficulty
	game.difficulty = nil
	player = wearing('kevlar')
	guard.bite(player, 16)
	T.assertEqual(player.armor.health, 434)
	game.difficulty = difficulty
end)

T.test('réglage coupé : ni protection ni usure', function()
	config.armorGuard.enabled = false
	local player = wearing('kevlar')
	T.assertEqual(guard.bite(player, 16), 16)
	T.assertEqual(guard.factor(player), 1)
	T.assertEqual(player.armor.health, 450)
	config.armorGuard.enabled = true
end)

--- Coups nécessaires pour être infecté, sans que la contamination retombe.
local function hits(player)
	local model, n = infection.new(config.infection), 0
	repeat
		n, model.hitWait = n + 1, 0
		local _, caught = model:hit(config.infection.scratch * guard.factor(player))
	until caught
	return n
end

T.test('nombre de griffures avant l infection', function()
	T.assertEqual(hits(wearing(nil)), 12)
	T.assertEqual(hits(wearing('plate')), 15)
	T.assertEqual(hits(wearing('kevlar')), 21)
	T.assertEqual(hits(wearing('plate_kevlar')), 28)
	T.assertEqual(hits(wearing('plate', 0.5)), 14)
	T.assertEqual(hits(wearing('kevlar', 0.5)), 17)
	T.assertEqual(hits(wearing('plate_kevlar', 0.5)), 24)
end)

os.exit(T.run() and 0 or 1)
