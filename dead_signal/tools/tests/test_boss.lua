-- Les boss (scripts/boss.lua, scripts/boss_data.lua), leurs retours à l'impact et le
-- record de fin de partie. Le rendu et la physique ne se vérifient qu'en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end

_G.actor = { DAMAGE_TYPE = { BULLET = 1, EXPLOSION = 2, MELEE = 3, LETHAL = 4, FIRE = 6 } }
local sounds, pushes = {}, {}
package.loaded['scripts/audio_director'] = { play = function(name) sounds[#sounds + 1] = name end }
package.loaded['scripts/hud'] = { message = function() end }
package.loaded['scripts/log'] = { write = function() end }
local visuals = {}
package.loaded['scripts/zombie_types'] = { applyVisual = function(npc) visuals[#visuals + 1] = npc end,
	setSwell = function() end }
_G.camera = { addRecoil = function(_, x, y) pushes[#pushes + 1] = { x, y } end }

local config = require('scripts/config')
local data = require('scripts/boss_data')
local boss = require('scripts/boss')
local feedback = require('scripts/feedback')

T.test('sept espèces complètes, plus grandes qu\'un tank, avec cinq sons chacune', function()
	T.assertEqual(#data.list, 7)
	local painter = require('scripts/zombie_painter')
	local paint = require('scripts/zombie_painter_data')
	for i, def in ipairs(data.list) do
		T.assertEqual(painter.BOSSES[i], 'boss_' .. def.id)
		T.assertTrue(paint.RECOLOR['boss_' .. def.id] ~= nil, def.id)
		T.assertTrue(painter.BASES['boss_' .. def.id] ~= nil, def.id)
		T.assertTrue(def.scale > 1.35, def.id)
		T.assertEqual(def.hitbox, nil, def.id .. ' : corps de zombie')
		for _, kind in ipairs(data.SOUND_KINDS) do
			local f = io.open('../../files/sounds/zombies/' .. data.soundName(def.id, kind) .. '.ogg', 'rb')
			T.assertTrue(f ~= nil, def.id .. ' ' .. kind)
			f:close()
		end
	end
	T.assertEqual(#data.soundDefs('s/'), 35)
end)

T.test('vagues à boss : 5 puis toutes les 10, jamais deux fois la même espèce', function()
	T.assertTrue(boss.isBossWave(5))
	T.assertTrue(boss.isBossWave(15))
	T.assertFalse(boss.isBossWave(10))
	T.assertFalse(boss.isBossWave(1))
	local seed, last = 7, nil
	local function rng() seed = seed * 48271 % 2147483647 return seed / 2147483647 end
	for _ = 1, 50 do
		local def = boss.pick(rng, last)
		T.assertTrue(def.id ~= last)
		last = def.id
	end
end)

T.test('très résistant aux balles, faible au feu, feu plafonné par seconde', function()
	local b = boss.newState(data.byID.sonneur, 700)
	local bullets = 0
	for _ = 1, 100 do bullets = bullets + boss.damage(b, 25, 'bullet') end
	T.assertTrue(bullets >= 249 and bullets <= 250, 'un dixième : ' .. bullets)
	local first = boss.damage(b, 2, 'fire')
	T.assertEqual(first, 12)
	for _ = 1, 100 do boss.damage(b, 2, 'fire') end
	T.assertTrue(b.burned <= 101, 'au plus une seconde de flammes : ' .. b.burned)
	T.assertEqual(b.sinceFire, 0)
end)

T.test('points faibles : dos du Boucher, carapace du Blindé, nuage du Brumeux', function()
	local butcher = boss.newState(data.byID.boucher, 900)
	T.assertEqual(boss.damage(butcher, 100, 'bullet', false), 10)
	T.assertEqual(boss.damage(butcher, 100, 'bullet', true), 40)
	butcher.phase = 'stun'
	T.assertEqual(boss.damage(butcher, 100, 'bullet', false), 30)
	local armored = boss.newState(data.byID.blinde, 1000)
	T.assertEqual(boss.damage(armored, 100, 'bullet', false), 2)
	armored.broken = true
	T.assertEqual(boss.damage(armored, 100, 'bullet', false), 30)
	local spores = boss.newState(data.byID.brumeux, 900)
	boss.damage(spores, 1, 'fire')
	T.assertEqual(spores.cloudOff, 8)
	T.assertEqual(boss.damage(spores, 100, 'bullet'), 25)
	T.assertTrue(boss.fromBehind(1, 0, -10, 0))
	T.assertFalse(boss.fromBehind(1, 0, 10, 0))
end)

--- Zombie imité : seulement ce que boss.lua appelle.
local function zombie(x, y)
	local npc = { hp = 300, x = x, y = y, taken = {} }
	npc.body = { getPosition = function() return npc.x, npc.y end,
		setPosition = function(_, a, b) npc.x, npc.y = a, b end }
	function npc:initHitbox(_, w) self.box = w end
	function npc:setMaxHealth(v) self.max = v end
	function npc:setHealth(v) self.hp = v end
	function npc:getHealth() return self.hp end
	function npc:getCenter() return self.x, self.y end
	function npc:getLookNormal() return 1, 0 end
	function npc:isDead() return self.hp <= 0 end
	function npc:getState() self.state = self.state or {} return self.state end
	function npc:takeDamage(amount, kind) self.taken[#self.taken + 1] = { amount, kind } self.hp = self.hp - amount end
	return npc
end

local function game_()
	local owner = { features = { scavenge = true }, zombies = {}, spawnPoints = { { x = 0, y = 0 } },
		director = { special = {}, score = 0, noteActivity = function() end }, drops = 0 }
	owner.makeRng = function() return function() return 0 end end
	function owner:spawnZombie(category)
		local z = { actor = zombie(100, 100), category = category, wave = 5 }
		self.zombies[#self.zombies + 1] = z
		return z
	end
	function owner:spawnZombieAt(category, x, y) return { actor = zombie(x, y), category = category } end
	function owner:setZombiePace(npc) npc.paced = npc.__dsPace end
	function owner:getPlayerPos() return 400, 100 end
	function owner:spawnSupplyDrop() self.drops = self.drops + 1 end
	return owner
end

T.test('le boss arrive avec sa vague, sans être assommé, et paie à sa mort', function()
	_G.getPlayerActor = function() return nil end
	local owner = game_()
	T.assertTrue(boss.attach(owner, 1))
	T.assertTrue(owner.director.special.skip(5), 'pas de vague spéciale en plus')
	boss.onEvent(owner, { type = 'wave_start', wave = 5 })
	for _ = 1, 40 do boss.update(owner, 0.1) end
	local z = owner.zombies[1]
	T.assertEqual(z.boss, 'boucher')
	T.assertEqual(z.actor.box, nil, 'corps non agrandi')
	T.assertEqual(visuals[#visuals], z.actor)
	T.assertTrue(z.actor.max > 900)
	z.actor:takeDamage(100, actor.DAMAGE_TYPE.MELEE)
	T.assertEqual(z.actor.taken[1][2], actor.DAMAGE_TYPE.BULLET, 'jamais assommé')
	T.assertFalse(z.actor.state.canReceiveBackAttack())
	boss.onKill(owner, z)
	T.assertEqual(owner.director.score, 3000)
	T.assertEqual(owner.drops, 0, 'le butin est sur le cadavre')
	T.assertEqual(#owner.bossLoot.list, 1)
	T.assertEqual(#owner.boss.active, 0)
	boss.reset(owner)
	T.assertEqual(owner.boss, nil)
end)

T.test('chaque comportement tourne une minute sans erreur', function()
	_G.getPlayerActor = function() return nil end
	for _, def in ipairs(data.list) do
		local disabled = {}
		for _, other in ipairs(data.list) do disabled[other.id] = other ~= def or nil end
		config.bosses.disabled = disabled
		local owner = game_()
		boss.attach(owner, 1)
		boss.onEvent(owner, { type = 'wave_start', wave = 5 })
		for step = 1, 600 do
			boss.update(owner, 0.1)
			if step == 200 then owner.zombies[1].actor:takeDamage(50, actor.DAMAGE_TYPE.FIRE) end
		end
		T.assertTrue(owner.boss ~= nil, def.id .. ' : abandonné sur erreur')
		T.assertEqual(owner.zombies[1].boss, def.id)
		boss.reset(owner)
	end
	config.bosses.disabled = {}
end)

T.test('sans Ravitaillement éloigné : pas de boss', function()
	local owner = game_()
	owner.features = {}
	T.assertFalse(boss.attach(owner, 1))
end)

T.test('secousse : plus forte de près, rien avec les mouvements réduits', function()
	T.assertEqual(feedback.forceAt(0), 10)
	T.assertEqual(feedback.forceAt(420), 0)
	local class = { performBlast = function() return 'souffle' end }
	_G.objects = { registeredByID = { frag_grenade = class } }
	local owner = { zombies = {}, getPlayerPos = function() return 0, 0 end }
	feedback.update(owner, 0.016)
	T.assertEqual(class.performBlast({ x = 10, y = 0 }), 'souffle')
	feedback.update(owner, 0.016)
	T.assertEqual(#pushes, 1)
	feedback.reset()
	config.hud.overlay.reducedMotion = true
	feedback.update(owner, 0.016)
	class.performBlast({ x = 10, y = 0 })
	feedback.update(owner, 0.016)
	T.assertEqual(#pushes, 1)
	config.hud.overlay.reducedMotion = false
end)

T.test('un son à l\'impact, sans en empiler', function()
	local npc = { onHitBullet = function() return 'touché' end, getCenter = function() return 1, 2 end }
	local owner = { zombies = { { actor = npc, category = 'tank' } }, getPlayerPos = function() end }
	feedback.update(owner, 0.5)
	local before = #sounds
	T.assertEqual(npc:onHitBullet(), 'touché')
	npc:onHitBullet()
	T.assertEqual(#sounds, before + 1)
	T.assertEqual(sounds[#sounds], 'ds_impact_tank')
end)

T.test('en siège : un boss occupé sur la base ne charge pas, libre il fonce sur le joueur', function()
	_G.getPlayerActor = function() return nil end
	package.loaded['scripts/turrets'] = { sieging = function() return true end, walled = function() return false end }
	local owner = game_()
	boss.summon(owner, 'boucher')
	boss.update(owner, 0.1)
	local z, b = owner.zombies[1], owner.boss.active[1]
	owner.getPlayerPos = function() return z.actor.x, z.actor.y end
	b.cooldown, z.turretTarget = 0, { x = 0, y = 0, emitter = {} }
	boss.update(owner, 0.1)
	T.assertEqual(b.phase, 'chase')
	T.assertEqual(z.actor.__dsCharge, nil)
	boss.reset(owner)
	package.loaded['scripts/turrets'] = nil
end)

T.test('butin : posé sur le cadavre, fouillé une seule fois, propre à chaque boss', function()
	local loot = require('scripts/boss_loot')
	for _, def in ipairs(data.list) do T.assertTrue(config.bosses.loot[def.id] ~= nil, def.id) end
	local points = { { x = 0, y = 0 }, { x = 200, y = 0 } }
	local function yes() return true end
	T.assertEqual(loot.spot(10, 0, points, yes), 10, 'atteignable : sur le cadavre')
	T.assertEqual(loot.spot(500, 0, points, yes), 200, 'sinon au plus proche')
	local scrap, ammo = 0, 0
	package.loaded['scripts/turrets'] = { addScrap = function(n) scrap = scrap + n return scrap end,
		addKit = function(k) return k end }
	local me = { x = 100, y = 100 }
	local player = { getCenter = function() return me.x, me.y end, giveAmmo = function(_, _, n) ammo = ammo + n end,
		getHealth = function() return 100 end, getMaxHealth = function() return 100 end,
		getWeaponByID = function() return {} end }
	_G.getPlayerActor = function() return player end
	local owner = game_()
	T.assertTrue(loot.drop(owner, data.byID.blinde, 100, 100))
	T.assertEqual(#loot.capture(owner), 1, 'sauvegardé tant qu\'il n\'est pas pris')
	me.x = 400
	T.assertFalse(loot.interact(owner, player), 'trop loin')
	me.x = 100
	T.assertTrue(loot.interact(owner, player))
	loot.update(owner, 0.5)
	me.x = 400
	loot.update(owner, 0.5)
	T.assertEqual(scrap, 0, 'fouille interrompue')
	me.x = 100
	loot.interact(owner, player)
	for _ = 1, 30 do loot.update(owner, 0.1) end
	T.assertEqual(scrap, 50)
	T.assertEqual(ammo, 50)
	T.assertFalse(loot.interact(owner, player), 'une seule collecte')
	T.assertEqual(loot.capture(owner), nil)
	loot.reset(owner)
	package.loaded['scripts/turrets'] = nil
	_G.getPlayerActor = nil
end)

T.run()
