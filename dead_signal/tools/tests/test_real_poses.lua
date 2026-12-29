-- DEAD SIGNAL — les images du mod sur la vraie animation du jeu.
--
-- Un zombie couché garde dessous son animation debout. Le jeu choisit son image (pickFrame) juste
-- avant de dessiner : à chaque changement il écrasait la nôtre, et le corps reparaissait debout le
-- temps d'une image, dix fois par seconde (vidéo du 29/12/2026, 22 h 08).
-- Réels ici (bytecode extrait) : engine/anim, actor_anim, player_avatar. Imités : images, dessin.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'engine/anim.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()

local zombie_anim = require('scripts/zombie_anim')
local downed = require('scripts/downed')
local slumber = require('scripts/slumber')
local maim = require('scripts/maim')
package.path = package.path .. ';' .. ROOT .. '?.lua'

local meta = {}
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return nil end
local realRequire = require
_G.registered = {}
_G.require = function(name)
	local ok, value = pcall(realRequire, name)
	return ok and value or inert(name)
end
setmetatable(_G, { __index = function(_, key)
	if key == 'getPlayerActor' or key == 'timers' or key == 'priorityRenderer' or key == 'quadLoader' then return nil end
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
realRequire('engine/extramath')
realRequire('engine/anim')
local actorAnim = realRequire('game/visual/actor_anim')
realRequire('game/player/player_avatar')
_G.spriteBatchController = { newSpriteBatch = function()
	return { allocateSlot = function() return 1 end, setShouldSortSprites = function() end }
end }
playerAvatar.addShadowSpritebatch = function() end

--- Une animation du jeu de six images à dix par seconde, qui note ce qu'elle dessine.
local function animation(name, owner, seen)
	local batch = { getTexture = function() return { getDimensions = function() return 64, 64 end } end }
	local frames, images = {}, { baseSpriteName = name, rotOffset = 0 }
	for i = 1, 6 do
		frames[i] = name .. '_jeu_' .. i
		images[i] = { spriteBatch = batch, offset = { 0, 0 }, originOff = { 5, 5 } }
	end
	local anim = setmetatable({ name = name, frames = frames, images = images, speed = 10 / 6, progress = 0,
		lastUpdateFrame = 0, alpha = 1, frameAmount = 6, scaleX = 1, scaleY = 1, type = 0, owner = owner,
		avatar = owner.avatar, spriteBatch = batch, noFakeShadows = true }, actorAnim.mtindex)
	anim:setType(tdas.ANIMATION_TYPES.LOOP)
	anim:forcePickFrame()
	anim.drawAnimation = function(self, x) if x < 50000 then seen[#seen + 1] = self.curFrame end end
	return anim
end

local function zombie(seen)
	local npc = { animVar = 'z', health = 70, maxHealth = 70, viewAngle = 0 }
	npc.avatar = setmetatable({ owner = npc, visible = true }, playerAvatar.mtindex)
	function npc:getRenderAlpha() return 1 end
	function npc:setUpdated() end
	function npc:getCenter() return 0, 0 end
	return npc, animation('unarmed_idle', npc, seen), animation('legs_walk', npc, seen)
end

--- Une seconde de jeu à cent images : tout ce que le corps a montré.
local function show(npc, torso, legs, tick)
	for _ = 1, 100 do
		tick(0.01)
		torso:advanceAnim(0.01)
		legs:advanceAnim(0.01)
		npc.avatar:advanceAnimations(0, 0, 0, { legs }, 1, false)
		npc.avatar:advanceAnimations(0, 0, 0, { torso }, 2, false)
	end
end

local function onlyOurs(seen, what)
	T.assertTrue(#seen > 0, what .. ' : dessiné')
	for i, frame in ipairs(seen) do
		T.assertTrue(not tostring(frame):find('_jeu_', 1, true), what .. ', dessin ' .. i .. ' : ' .. tostring(frame))
	end
end

zombie_anim.reset({ quads = setmetatable({}, { __index = function(_, key)
	return { quad = (tostring(key):gsub('^z_', '')), w = 40, h = 60 }
end }) })

T.test('témoin : le jeu change bien d image, dix fois par seconde', function()
	local seen = {}
	local npc, torso, legs = zombie(seen)
	show(npc, torso, legs, function() end)
	local changes = 0
	for i = 3, #seen do if seen[i] ~= seen[i - 2] then changes = changes + 1 end end
	T.assertTrue(changes >= 16 and changes <= 22, changes .. ' changements (jambes et torse)')
end)

T.test('à terre, faux mort compris : jamais le corps debout', function()
	for _, feign in ipairs({ true, false }) do
		downed.reset()
		local seen = {}
		local npc, torso, legs = zombie(seen)
		local owner = { zombies = { { actor = npc, category = 'normal' } } }
		downed.update(owner, 0.01)
		T.assertTrue(downed.drop(npc, not feign and 60 or nil, feign or nil))
		show(npc, torso, legs, function(dt) downed.update(owner, dt) end)
		onlyOurs(seen, feign and 'faux mort' or 'à terre')
	end
	downed.reset()
end)

T.test('endormi contre un mur : jamais le corps debout (vidéo du 29/12/2026, 23 h 07)', function()
	for kind = 1, 2 do
		local seen = {}
		local npc, torso, legs = zombie(seen)
		T.assertTrue(slumber.put({ zombies = {} }, { actor = npc, category = 'normal' }, { x = 0, y = 0, kind = kind }) ~= nil)
		show(npc, torso, legs, function() end)
		onlyOurs(seen, 'dormeur ' .. kind)
	end
end)

T.test('amputé : jamais le corps entier', function()
	maim.reset({ quads = setmetatable({}, { __index = function(_, key)
		return { quad = (tostring(key):gsub('^z_', '')), w = 40, h = 60 }
	end }) })
	for _, state in ipairs({ 'crawl', 'head' }) do
		local seen = {}
		local npc, torso, legs = zombie(seen)
		T.assertTrue(maim.apply(npc, state))
		show(npc, torso, legs, function() end)
		onlyOurs(seen, state)
	end
	maim.reset()
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
