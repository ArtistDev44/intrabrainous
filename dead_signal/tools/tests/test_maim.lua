-- DEAD SIGNAL — démembrements et rampants : règle, dessin, effets, sauvegarde.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local maim = require('scripts/maim')
local config = require('scripts/config')
local data = require('scripts/zombie_painter_data')

_G.actor = { DAMAGE_TYPE = { BULLET = 1, MELEE = 2, EXPLOSION = 3, LETHAL = 4, FIRE = 5 },
	registeredByID = {} }

local VARIANT = 'ds_zombie_normal'
local quads = {}
for _, def in ipairs(data.POSES) do
	local w, h = def[2]:match('(%d+)x(%d+)')
	for i = 1, def[3] do
		local name = def[1] .. '_' .. i
		quads[VARIANT .. '_' .. name] = { quad = name, texture = 'planche', w = tonumber(w), h = tonumber(h) }
	end
end

local roll = 0
local function reset() roll = 0.999 maim.reset({ quads = quads, rng = function() return roll end }) end

local function anim(name, index)
	return { images = { baseSpriteName = name }, curFrame = 'jeu', origOffX = 12, origOffY = 6,
		curRenderFrame = index or 1, frameAmount = 14 }
end

local function zombie()
	local drawn = {}
	local npc = { animVar = VARIANT, avatar = {}, health = 70, maxHealth = 70, meleeDamage = 20, x = 0 }
	function npc.avatar:advanceAnimations(x, y, rot, anims)
		if anims[1].pickFrame then anims[1]:pickFrame() end
		for _, a in ipairs(anims) do drawn[#drawn + 1] = a.curFrame end
	end
	function npc:getCenter() return self.x, 0 end
	function npc:getState() self.state = self.state or { canReceiveBackAttack = function() return true end } return self.state end
	function npc:takeDamage(amount)
		self.health = self.health - amount
		if self.health <= 0 then self.dead = true end
		return amount
	end
	function npc:die() self.dead = true return 'mort' end
	function npc:knockUnconscious() self.unconscious = true end
	function npc:goToTripped() self.tripped = true return true end
	function npc:save() return { health = self.health } end
	local function draw(...)
		for i = #drawn, 1, -1 do drawn[i] = nil end
		npc.avatar:advanceAnimations(0, 0, 0, { ... })
		return drawn[1], drawn[2]
	end
	return npc, draw
end

local function owner(z)
	local o = { zombies = { z }, paces = {} }
	function o:isDormantZombie() return false end
	function o:setZombiePace(npc) self.paces[#self.paces + 1] = npc.__dsPace end
	return o
end

local function weapon(id, shots)
	local w = { id = id, getShotCount = function() return shots or 1 end }
	return { getWeapon = function() return w end }
end

T.test('arme : katana, pompe, minigun, explosion ; le feu ne coupe rien', function()
	local types = actor.DAMAGE_TYPE
	T.assertEqual(maim.kindOf(types.LETHAL, weapon('katana')), 'blade')
	T.assertEqual(maim.kindOf(types.MELEE, weapon('fists')), nil)
	T.assertEqual(maim.kindOf(types.BULLET, weapon('remington_870', 8)), 'shotgun')
	T.assertEqual(maim.kindOf(types.BULLET, weapon('minigun')), 'minigun')
	T.assertEqual(maim.kindOf(types.BULLET, weapon('ak47')), 'gun')
	T.assertEqual(maim.kindOf(types.EXPLOSION, nil), 'blast')
	T.assertEqual(maim.kindOf(types.FIRE, weapon('katana')), nil)
	-- le vrai katana frappe en BULLET, sans projectile
	T.assertEqual(maim.kindOf(types.BULLET, weapon('katana')), 'blade')
	T.assertEqual(maim.kindOf(types.BULLET, weapon('katana'), {}), 'gun')
end)

T.test('katana usé : il ne coupe presque plus ; les autres armes, si', function()
	local katana = require('scripts/katana')
	local edge = katana.edge
	local function cuts(kind)
		local n, rng = 0, T.makeRng(5)
		for _ = 1, 600 do
			maim.reset({ quads = quads, rng = rng })
			if maim.roll(kind, false, 0.1, 'normal') then n = n + 1 end
		end
		return n
	end
	local new, pump = cuts('blade'), cuts('shotgun')
	katana.edge = function() return 0.1 end
	local worn = cuts('blade')
	T.assertTrue(new > 0 and worn < new * 0.25, worn .. ' contre ' .. new)
	T.assertEqual(cuts('shotgun'), pump)
	katana.edge = edge
end)

T.test('cumul : un bras puis l\'autre ; rampant et sans tête ne perdent plus rien', function()
	reset()
	T.assertEqual(maim.combine(nil, 'arm'), 'armR')
	T.assertEqual(maim.combine('armR', 'arm'), 'arms')
	T.assertEqual(maim.combine('arms', 'arm'), nil)
	T.assertEqual(maim.combine(nil, 'legs'), 'crawl')
	T.assertEqual(maim.combine('armL', 'legs'), nil)
	T.assertEqual(maim.combine('crawl', 'head'), nil)
	T.assertEqual(maim.combine('arms', 'head'), 'head')
end)

T.test('bras arraché : il frappe moins fort, dessin amputé, image du jeu rendue', function()
	reset()
	local npc, draw = zombie()
	local o = owner({ actor = npc, category = 'normal' })
	maim.update(o, 0.05)
	roll = 0
	T.assertEqual(npc:takeDamage(10, actor.DAMAGE_TYPE.LETHAL, weapon('katana')), 10)
	T.assertEqual(npc.__dsMaim, 'armL')
	maim.update(o, 0.05)
	T.assertEqual(npc.meleeDamage, 13)
	maim.update(o, 0.05)
	T.assertEqual(npc.meleeDamage, 13, 'pas réduit deux fois')
	T.assertEqual(maim.limbCount(), 1)
	local walk, legs = anim('unarmed_walk_'), anim('legs_walk_')
	T.assertEqual(draw(walk), 'pose_maim_1')
	T.assertEqual(draw(legs), 'jeu', 'les jambes restent')
	T.assertEqual(walk.curFrame, 'jeu')
	T.assertEqual(walk.origOffX, 12)
	T.assertEqual(draw(T.advancing(anim('unarmed_walk_'))), 'pose_maim_1', 'image du jeu qui change')
end)

T.test('jambes : rampant lent, ni trébuché, ni assommé, ni égorgé', function()
	reset()
	local npc, draw = zombie()
	local o = owner({ actor = npc, category = 'normal' })
	maim.update(o, 0.05)
	roll = 0.5 -- explosion, blessé : bras 0,35 puis jambes
	npc:takeDamage(10, actor.DAMAGE_TYPE.EXPLOSION)
	T.assertEqual(npc.__dsMaim, 'crawl')
	maim.update(o, 0.05)
	maim.update(o, 0.05)
	T.assertEqual(#o.paces, 1)
	T.assertNear(o.paces[1], config.maim.crawlSpeed, 0.001)
	T.assertEqual(npc:goToTripped(), false)
	T.assertEqual(npc:getState().canReceiveBackAttack(), false)
	npc:knockUnconscious()
	T.assertTrue(npc.dead)
	T.assertTrue(next(npc.interactionList) == nil)
	T.assertTrue(draw(anim('unarmed_walk_')):find('pose_crawl'))
	T.assertEqual(draw(anim('legs_walk_')), 'pose_stump_1')
	T.assertTrue(draw(anim('unarmed_melee_', 12)):find('pose_crawl_8'))
	-- mort, chute, égorgement : les jambes ne réapparaissent jamais
	for _, name in ipairs({ 'player_death_1_', 'bandit1_knockdown_side_', 'bandit1_receive_choke_',
		'bandit1_consciousness_', 'bandit1_idle_sit_down1_', 'bandit1_receive_kill_' }) do
		local first, second = draw(anim(name, 14), anim('hat_'))
		T.assertTrue(first:find('pose_crawl'), name .. ' : ' .. first)
		T.assertEqual(second, 'pose_stump_1')
	end
end)

T.test('coup mortel : la tête part, le cadavre est sans tête ; boss épargné', function()
	reset()
	local npc, draw = zombie()
	local o = owner({ actor = npc, category = 'spitter' })
	maim.update(o, 0.05)
	roll = 0
	npc:takeDamage(200, actor.DAMAGE_TYPE.BULLET, weapon('remington_870', 8))
	T.assertEqual(npc.__dsMaim, 'head')
	T.assertEqual(draw(anim('player_death_2_', 9)), 'pose_maim_28')
	npc = zombie()
	o = owner({ actor = npc, category = 'tank', boss = 'boss_blinde' })
	maim.update(o, 0.05)
	npc:takeDamage(200, actor.DAMAGE_TYPE.EXPLOSION)
	T.assertEqual(npc.__dsMaim, nil)
end)

T.test('spéciaux : pas de bras ni de jambes en moins sur un cracheur', function()
	reset()
	roll = 0.5
	T.assertEqual(maim.roll('blade', false, 0.1, 'spitter'), nil)
	T.assertEqual(maim.roll('blade', false, 0.1, 'normal'), 'arm')
	T.assertEqual(maim.roll('gun', false, 0.1, 'normal'), nil, 'coup léger')
end)

T.test('membres au sol plafonnés', function()
	reset()
	roll = 0.1 -- au-dessus de la part des rampants nés
	for _ = 1, 60 do
		local npc = zombie()
		local o = owner({ actor = npc, category = 'normal' })
		maim.update(o, 0.05)
		npc:takeDamage(10, actor.DAMAGE_TYPE.LETHAL, weapon('katana'))
	end
	T.assertEqual(maim.limbCount(), config.maim.maxLimbs)
end)

T.test('membre arraché : giclées, deux flaques, le morceau tombe près du corps sans tournoyer', function()
	reset()
	local calls, shapes = {}, {}
	local old = { love = love, renderer = priorityRenderer }
	local object
	local layers, seen = {}, {}
	object = { draw = function() for _, layer in ipairs(layers) do layer.draw() end end }
	_G.priorityRenderer = { add = function(_, o)
		if not seen[o] then seen[o] = true layers[#layers + 1] = o end
	end, remove = function() end }
	_G.love = { graphics = {
		getColor = function() return 255, 255, 255, 255 end, setColor = function() end,
		polygon = function() shapes[#shapes + 1] = true end,
		draw = function(_, quad, x, y, rot, sx)
			calls[#calls + 1] = { quad = quad, x = x, y = y, rot = rot, sx = sx or 1 }
		end,
	} }
	local npc = zombie()
	local pools = 0
	function npc:createBlood() pools = pools + 1 end
	maim.update(owner({ actor = npc, category = 'normal' }), 0.05)
	roll = 0.1
	npc:takeDamage(10, actor.DAMAGE_TYPE.LETHAL, weapon('katana'))
	T.assertEqual(pools, 2)
	T.assertEqual(maim.sprayCount(), 3)
	-- le morceau (seul dessin tourné ici) : court trajet, jamais grossi, à peine tourné
	local path = {}
	for _ = 1, 8 do
		maim.update(owner({ actor = npc, category = 'normal' }), 0.05)
		calls = {}
		object.draw()
		for _, c in ipairs(calls) do
			T.assertNear(c.sx, 1, 0.001)
			if c.rot then path[#path + 1] = c end
		end
	end
	T.assertTrue(#shapes > 10, 'gouttes')
	local first, last = path[1], path[#path]
	T.assertTrue(math.abs(last.rot - first.rot) < 0.7, 'pas de tournoiement')
	T.assertTrue(math.sqrt(last.x ^ 2 + last.y ^ 2) <= 30, 'tombé près du corps')
	for _ = 1, 40 do maim.update(owner({ actor = npc, category = 'normal' }), 0.1) object.draw() end
	T.assertEqual(maim.sprayCount(), 0)
	_G.love, _G.priorityRenderer = old.love, old.renderer
end)

T.test('amputé : élan annoncé aussi, avec ses images d attaque', function()
	reset()
	local anim_ = require('scripts/zombie_anim')
require('scripts/zombie_anim').random = function() return 0 end -- le bond toujours tiré
	anim_.cfg.minTravel = 0 -- même au contact, pour voir ses images de bond
	package.loaded['scripts/audio_director'] = { playAt = function() end }
	anim_.reset({ quads = quads })
	local npc, draw = zombie()
	npc.strikes, npc.meleeCooldown = 0, 0
	function npc:performMelee() self.strikes, self.meleeCooldown = self.strikes + 1, 1 return true end
	local o = owner({ actor = npc, category = 'normal' })
	function o:getPlayerPos() local x, y = npc:getCenter() return x, y + 34 end
	roll = 0.999
	anim_.update(o, 0.05)
	maim.update(o, 0.05)
	T.assertTrue(maim.apply(npc, 'armL'))
	anim_.update(o, 0.05)
	npc:performMelee()
	T.assertEqual(npc.strikes, 0)
	T.assertEqual(draw(anim('unarmed_walk_')), 'pose_maim_7') -- bras armé
	for _ = 1, 19 do anim_.update(o, 0.05) end -- élan puis plongeon
	T.assertEqual(npc.strikes, 1)
	T.assertEqual(draw(anim('unarmed_walk_')), 'pose_maim_8') -- le coup qui part
	anim_.reset()
end)

T.test('partie recommencée : mêmes ennemis, membres et gestes retrouvés', function()
	reset()
	local npc, draw = zombie()
	npc.interactionList = { 'porter' }
	local o = owner({ actor = npc, category = 'normal' })
	maim.update(o, 0.05)
	roll = 0.5
	npc:takeDamage(10, actor.DAMAGE_TYPE.EXPLOSION)
	maim.update(o, 0.05)
	T.assertEqual(npc.__dsMaim, 'crawl')
	npc:knockUnconscious() -- un rampant assommé meurt : interactions retirées
	maim.forget()
	npc.dead, npc.health = false, 70
	T.assertEqual(npc.__dsMaim, nil)
	T.assertEqual(npc.__dsPace, 1 * config.maim.crawlSpeed / config.maim.crawlSpeed)
	T.assertEqual(npc.interactionList[1], 'porter')
	T.assertEqual(npc:goToTripped(), true)
	npc:knockUnconscious()
	T.assertTrue(npc.unconscious and not npc.dead)
	T.assertEqual(draw(anim('unarmed_walk_')), 'jeu')
	-- et il peut de nouveau perdre un membre, sur sa nouvelle fiche
	npc.unconscious = false
	local again = owner({ actor = npc, category = 'normal' })
	roll = 0.999
	maim.update(again, 0.05)
	roll = 0.5
	npc:takeDamage(10, actor.DAMAGE_TYPE.EXPLOSION)
	T.assertEqual(npc.__dsMaim, 'crawl')
end)

T.test('nés rampants ; planche sans images : aucun effet', function()
	reset()
	roll = 0
	local npc = zombie()
	maim.update(owner({ actor = npc, category = 'normal' }), 0.05)
	T.assertEqual(npc.__dsMaim, 'crawl')
	maim.reset({ quads = {}, rng = function() return 0 end })
	npc = zombie()
	maim.update(owner({ actor = npc, category = 'normal' }), 0.05)
	npc:takeDamage(10, actor.DAMAGE_TYPE.LETHAL, weapon('katana'))
	T.assertEqual(npc.__dsMaim, nil)
end)

T.test('sauvegarde et reprise : amputé, même mort', function()
	reset()
	local npc = zombie()
	local o = owner({ actor = npc, category = 'normal' })
	maim.update(o, 0.05)
	roll = 0
	npc:takeDamage(100, actor.DAMAGE_TYPE.EXPLOSION)
	local saved = npc:save()
	T.assertEqual(saved.dsMaim, 'head')
	actor.registeredByID.goon = { load = function(self, d) self.dead = true end }
	T.assertTrue(maim.install())
	T.assertFalse(maim.install())
	local again, draw = zombie()
	actor.registeredByID.goon.load(again, saved)
	T.assertEqual(draw(anim('player_death_1_', 15)), 'pose_maim_28')
	T.assertEqual(again:save().dsMaim, 'head')
	T.assertTrue(next(again.interactionList) == nil)
end)
T.test('lanceur tué pendant que son bras manque : le cadavre reste manchot', function()
	reset()
	local za = require('scripts/zombie_anim')
	local original = za.stateOf
	local npc = zombie()
	local o = owner({ actor = npc, category = 'spitter' })
	maim.update(o, 0.05)
	za.stateOf = function() return { arm = 'gone' } end
	roll = 0.999
	npc:takeDamage(200, actor.DAMAGE_TYPE.BULLET, weapon('ak47'))
	za.stateOf = original
	T.assertEqual(npc.__dsMaim, 'armR')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
