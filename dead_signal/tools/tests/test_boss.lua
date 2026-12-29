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

T.test('trois espèces complètes, plus grandes qu\'un tank, avec cinq sons chacune', function()
	T.assertEqual(#data.list, 3)
	local painter = require('scripts/zombie_painter')
	local paint = require('scripts/zombie_painter_data')
	T.assertEqual(#painter.BOSSES, 3)
	for i, id in ipairs({ 'couveuse', 'blinde', 'ecorche' }) do
		local def = data.list[i]
		T.assertEqual(def.id, id)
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
	T.assertEqual(#data.soundDefs('s/'), 15)
end)

T.test('un boss retiré a toujours un remplaçant parmi les trois', function()
	for _, id in ipairs({ 'boucher', 'sonneur', 'goule', 'brumeux' }) do
		T.assertEqual(data.byID[id], nil)
		T.assertTrue(data.byID[data.resolve(id)] ~= nil, id)
	end
	T.assertEqual(data.resolve('blinde'), 'blinde')
	T.assertEqual(data.resolve('inconnu'), 'inconnu')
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
	local b = boss.newState(data.byID.ecorche, 700)
	local bullets = 0
	for _ = 1, 100 do bullets = bullets + boss.damage(b, 25, 'bullet') end
	T.assertTrue(bullets >= 249 and bullets <= 250, 'un dixième : ' .. bullets)
	local first = boss.damage(b, 2, 'fire')
	T.assertEqual(first, 12)
	for _ = 1, 100 do boss.damage(b, 2, 'fire') end
	T.assertTrue(b.burned <= 101, 'au plus une seconde de flammes : ' .. b.burned)
	T.assertEqual(b.sinceFire, 0)
end)

T.test('points faibles : carapace du Blindé, sonné après sa charge, nuage de la Couveuse', function()
	local armored = boss.newState(data.byID.blinde, 1000)
	T.assertEqual(boss.damage(armored, 100, 'bullet', false), 2)
	T.assertEqual(boss.damage(armored, 100, 'bullet', true), 10, 'de dos : la carapace ne couvre pas')
	armored.broken = true
	T.assertEqual(boss.damage(armored, 100, 'bullet', false), 30)
	armored.phase = 'stun'
	T.assertEqual(boss.damage(armored, 100, 'bullet', false), 60)
	local brood = boss.newState(data.byID.couveuse, 800)
	boss.damage(brood, 1, 'fire')
	T.assertEqual(brood.cloudOff, 0, 'pas encore de nuage à brûler')
	T.assertEqual(boss.damage(brood, 100, 'bullet'), 10)
	brood.cloudy = true
	boss.damage(brood, 1, 'fire')
	T.assertEqual(brood.cloudOff, data.byID.couveuse.params.spores.clear)
	T.assertEqual(boss.damage(brood, 100, 'bullet'), 25)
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
	T.assertEqual(z.boss, 'couveuse')
	T.assertEqual(z.actor.box, nil, 'corps non agrandi')
	T.assertEqual(visuals[#visuals], z.actor)
	T.assertTrue(z.actor.max > 900)
	z.actor:takeDamage(100, actor.DAMAGE_TYPE.MELEE)
	T.assertEqual(z.actor.taken[1][2], actor.DAMAGE_TYPE.BULLET, 'jamais assommé')
	T.assertFalse(z.actor.state.canReceiveBackAttack())
	boss.onKill(owner, z)
	T.assertEqual(owner.director.score, data.byID.couveuse.score)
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

T.test('le bond de l\'Écorché se voit : aucun saut d\'une image à l\'autre', function()
	_G.getPlayerActor = function() return nil end
	local disabled = {}
	for _, def in ipairs(data.list) do disabled[def.id] = def.id ~= 'ecorche' or nil end
	config.bosses.disabled = disabled
	local owner = game_()
	boss.attach(owner, 1)
	boss.onEvent(owner, { type = 'wave_start', wave = 5 })
	for _ = 1, 40 do boss.update(owner, 0.05) end
	local npc, b = owner.zombies[1].actor, owner.boss.active[1]
	npc.x, npc.y, b.phase, b.cooldown = 160, 100, 'chase', 0
	b.z.turretTarget = nil
	-- en vue : la ligne de vue passe par le moteur du jeu
	_G.world = { BITMASK_WORLD = 1 }
	_G.getPlayerActor = function()
		return { runGenericRaycastNoObject = function() return {} end, takeDamage = function() end }
	end
	local biggest, moved = 0, false
	for _ = 1, 100 do
		local x, y = npc.x, npc.y
		boss.update(owner, 0.02)
		local step = math.sqrt((npc.x - x) ^ 2 + (npc.y - y) ^ 2)
		biggest = math.max(biggest, step)
		if b.phase == 'stuck' then moved = true break end
	end
	_G.world, _G.getPlayerActor = nil, function() return nil end
	T.assertTrue(moved, 'il a bondi')
	T.assertNear(npc.x, 400, 0.01)
	T.assertTrue(biggest < 30, 'saut de ' .. biggest .. ' px en une image')
	boss.reset(owner)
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

--- Un boss seul face à un joueur immobile, en vue. `player` compte les coups reçus.
local function duel(id, px)
	local me = { hits = {} }
	me.runGenericRaycastNoObject = function() return {} end
	me.getMaxHealth = function() return 100 end
	me.takeDamage = function(_, n) me.hits[#me.hits + 1] = n end
	_G.getPlayerActor = function() return nil end
	local owner = game_()
	boss.summon(owner, id)
	boss.update(owner, 0.1)
	_G.world = { BITMASK_WORLD = 1 }
	_G.getPlayerActor = function() return me end
	local z, b = owner.zombies[1], owner.boss.active[1]
	owner.getPlayerPos = function() return px or z.actor.x + 200, z.actor.y end
	return owner, b, z, me
end

local function endDuel(owner)
	boss.reset(owner)
	_G.world, _G.getPlayerActor = nil, function() return nil end
end

local function run(owner, seconds)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do boss.update(owner, 0.05) end
end

T.test('le Blindé ne charge que carapace fendue, et reprend son allure fendue après', function()
	local owner, b, z = duel('blinde')
	b.cooldown = 0
	run(owner, 0.5)
	T.assertEqual(b.phase, 'chase', 'carapace intacte : pas de charge')
	b.burned, b.sinceFire = b.maxHealth, 0
	run(owner, 0.1)
	T.assertTrue(b.broken)
	b.cooldown = 0
	run(owner, 0.1)
	T.assertEqual(b.phase, 'aim')
	T.assertEqual(z.actor.__dsPace, 0)
	run(owner, b.def.params.charge.telegraph + b.def.params.charge.time + 0.1)
	T.assertEqual(b.phase, 'stun')
	run(owner, b.def.params.charge.stun + 0.1)
	T.assertEqual(b.phase, 'chase')
	T.assertNear(z.actor.__dsPace, b.def.pace * b.def.params.brokenPace, 1e-9)
	endDuel(owner)
end)

T.test('la carapace se ressoude sans feu, et le feu repousse l\'échéance', function()
	local owner, b, z = duel('blinde', 5000)
	local reseal = b.def.params.reseal
	b.burned, b.sinceFire = b.maxHealth, 0
	run(owner, reseal - 2)
	T.assertTrue(b.broken)
	z.actor:takeDamage(1, actor.DAMAGE_TYPE.FIRE)
	run(owner, reseal - 2)
	T.assertTrue(b.broken, 'le feu relance le délai')
	run(owner, 3)
	T.assertFalse(b.broken)
	T.assertEqual(b.burned, 0, 'tout le feu est à refaire')
	T.assertEqual(z.actor.__dsPace, b.def.pace)
	endDuel(owner)
end)

T.test('le nuage de la Couveuse vient avec la ponte ou sous la moitié de sa santé', function()
	local owner, b, z, me = duel('couveuse')
	local px = z.actor.x + 40
	owner.getPlayerPos = function() return px, z.actor.y end
	b.cooldown = 99
	run(owner, 2)
	T.assertFalse(b.cloudy or false)
	T.assertEqual(#me.hits, 0)
	z.actor.hp = math.floor(b.maxHealth * 0.4)
	run(owner, 2)
	T.assertTrue(b.cloudy)
	T.assertTrue(#me.hits > 0)
	z.actor:takeDamage(1, actor.DAMAGE_TYPE.FIRE)
	local before = #me.hits
	run(owner, 2)
	T.assertEqual(#me.hits, before, 'nuage brûlé')
	endDuel(owner)

	owner, b = duel('couveuse', 5000)
	b.cooldown = 0
	run(owner, b.def.params.swell + 0.2)
	T.assertTrue(b.cloudy, 'après la ponte')
	endDuel(owner)
end)

--- Fait bondir l'Écorché sur un joueur à 200 px, qui s'écarte de `shift` pendant le bond.
local function leap(shift, params, wall)
	local owner, b, z, me = duel('ecorche')
	local fast = owner:spawnZombie('sprinter')
	fast.actor.__dsPace = 1
	if params then
		local def, p = {}, {}
		for k, v in pairs(b.def) do def[k] = v end
		for k, v in pairs(b.def.params) do p[k] = v end
		for k, v in pairs(params) do p[k] = v end
		def.params, b.def = p, def
	end
	local mark = z.actor.x + 200
	local px = mark
	owner.getPlayerPos = function() return px, z.actor.y end
	b.cooldown = 0
	run(owner, 0.1)
	T.assertEqual(b.phase, 'crouch')
	run(owner, b.def.params.telegraph)
	px = mark + shift
	if wall then me.runGenericRaycastNoObject = function() return { fraction = 0.5 } end end
	run(owner, b.def.params.air + 0.1)
	T.assertEqual(b.phase, 'stuck')
	return owner, b, fast, me
end

T.test('le glas de l\'Écorché sonne à l\'atterrissage : onde, horde pressée, un seul coup', function()
	local toll = data.byID.ecorche.params.toll
	local owner, b, fast, me = leap(0)
	T.assertEqual(#me.hits, 1, 'sous lui : le bond seul, pas deux coups')
	local factor = config.zombieDamageFactor or 1
	T.assertEqual(me.hits[1], math.floor(100 * 0.28 * factor + 0.5))
	T.assertEqual(fast.actor.__dsPace, toll.haste)
	run(owner, toll.hasteTime + 0.2)
	T.assertEqual(fast.actor.__dsPace, 1)
	endDuel(owner)

	owner, b, fast, me = leap(toll.radius - 20)
	T.assertEqual(#me.hits, 1, 'à côté du bond, pris par l\'onde')
	T.assertEqual(me.hits[1], math.floor(100 * toll.hit * factor + 0.5))
	endDuel(owner)

	owner, b, fast, me = leap(toll.radius + 40)
	T.assertEqual(#me.hits, 0)
	endDuel(owner)

	owner, b, fast, me = leap(toll.radius - 20, { toll = false })
	T.assertEqual(#me.hits, 0)
	T.assertEqual(fast.actor.__dsPace, 1)
	endDuel(owner)
end)

T.test('à l\'abri derrière un mur : ni le bond de l\'Écorché ni la charge du Blindé ne touchent', function()
	local owner, b, _, me = leap(40, nil, true)
	T.assertEqual(#me.hits, 0, 'bond')
	endDuel(owner)
	owner, b, _, me = duel('blinde')
	b.burned, b.sinceFire = b.maxHealth, 0
	run(owner, 0.1)
	b.cooldown = 0
	run(owner, 0.1)
	T.assertEqual(b.phase, 'aim')
	run(owner, b.def.params.charge.telegraph + 0.05)
	T.assertEqual(b.phase, 'charge')
	local z = owner.zombies[1]
	owner.getPlayerPos = function() return z.actor.x + b.def.params.charge.reach - 4, z.actor.y end
	me.runGenericRaycastNoObject = function() return { fraction = 0.5 } end
	run(owner, 0.2)
	T.assertEqual(#me.hits, 0, 'charge')
	me.runGenericRaycastNoObject = function() return { fraction = 1 } end
	run(owner, 0.1)
	T.assertEqual(#me.hits, 1, 'à découvert : touché')
	endDuel(owner)
end)

T.test('en siège : un boss occupé sur la base ne charge pas, libre il fonce sur le joueur', function()
	_G.getPlayerActor = function() return nil end
	package.loaded['scripts/turrets'] = { sieging = function() return true end, walled = function() return false end }
	local owner = game_()
	boss.summon(owner, 'ecorche')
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

T.test('butin d\'un boss retiré, gardé par une sauvegarde : rendu à son remplaçant', function()
	local loot = require('scripts/boss_loot')
	local saved = { { id = 'boucher', x = 1, y = 2 }, { id = 'sonneur', x = 3, y = 4 },
		{ id = 'goule', x = 5, y = 6 }, { id = 'brumeux', x = 7, y = 8 } }
	package.loaded['scripts/base_save'].takeLoot = function() local out = saved saved = nil return out end
	local owner = game_()
	loot.update(owner, 0.1)
	local ids = {}
	for _, e in ipairs(owner.bossLoot.list) do ids[#ids + 1] = e.id end
	T.assertEqual(table.concat(ids, ' '), 'blinde ecorche blinde couveuse')
	loot.reset(owner)
end)

T.run()
