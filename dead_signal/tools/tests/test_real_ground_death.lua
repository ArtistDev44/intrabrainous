-- DEAD SIGNAL — un infecté tué à terre meurt là où il gît, avec le VRAI code du jeu.
--
-- Demande du 30/12/2026 : « certains zombies au sol, lorsqu'ils sont éliminés, vont faire une
-- rotation sur eux-mêmes ». Trois causes, mesurées ici sur chaque dessin, de la dernière image
-- vivante à deux secondes après la mort :
--   - goon:_die tourne le regard de -35 à 35 degrés, puis goToDeathAnimation rejoue une chute
--     debout : miroir, 4 px de côté (playBackDeathAnimation) ou un quart de tour, encore 35
--     degrés près (playSideDeathAnimation) ;
--   - à terre la tête est vers le bas de l'image ; amputé ou sans tête, vers le haut : le coup qui
--     arrachait un membre à un corps entier le retournait d'un demi-tour ;
--   - assommé face contre terre, il se retournait pour son sursaut.
-- Réels (bytecode extrait) : goon, actor, les états, la file des morts, player_avatar, anim.
-- Imités : la physique, les images, les obstacles. Sans _reference, le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/actor.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()

local say = print
local zombie_anim = require('scripts/zombie_anim')
local config = require('scripts/config')
local downed = require('scripts/downed')
local maim = require('scripts/maim')
local slumber = require('scripts/slumber')
local rising = require('scripts/rising')
local wall_wake = require('scripts/wall_wake')
local crawl_hitbox = require('scripts/crawl_hitbox')
package.path = package.path .. ';' .. ROOT .. '?.lua'
_G.print = function() end

-- --- Environnement : tout global absent devient un objet inerte ------------------------
local meta, chained = {}, false
local function inert(name) return setmetatable({ __name = name }, meta) end
function meta.__index(t, key)
	local value = inert(tostring(rawget(t, '__name')) .. '.' .. tostring(key))
	rawset(t, key, value)
	return value
end
function meta.__call() return chained and inert('appel') or nil end
local function number(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow' }) do meta[op] = number end
function meta.__unm() return 0 end
function meta.__concat(a, b) return tostring(a) .. tostring(b) end
function meta.__lt() return false end
function meta.__le() return false end

local realRequire = require
_G.require = function(name)
	local ok, value = pcall(realRequire, name)
	return ok and value or nil
end
_G.MAIN_THREAD, _G.registered = true, {}
_G._T = function(key, fallback) return fallback or key end
setmetatable(_G, { __index = function(_, key)
	if key == 'quadLoader' or key == 'priorityRenderer' then return nil end
	local value = inert(key)
	rawset(_G, key, value)
	return value
end })
love.timer = { getTime = function() return 0 end }
_G.objects = setmetatable({}, { __index = function(t, key)
	local value = function(name) return 'objects.' .. key .. '.' .. tostring(name) end
	rawset(t, key, value)
	return value
end })
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/anim', 'game/visual/actor_anim',
	'game/player/player_avatar', 'game/noise', 'game/npc_alertness_states', 'game/actors/states/npc_states',
	'game/actors/states/state', 'game/actors/states/base_goon_state', 'game/actors/states/goon_states' }) do
	realRequire(name)
end
local actorAnim = package.loaded['game/visual/actor_anim']
_G.objects = nil
for _, name in ipairs({ 'engine/classify', 'game/hitdata', 'game/entity', 'game/objects/objects',
	'game/objects/map_object', 'game/objects/generic_object', 'game/objects/map_decor', 'game/actor',
	'game/world/world' }) do pcall(realRequire, name) end
npcAlertnessStates:init()
chained = true

actor.EVENTS = setmetatable({}, { __index = function(_, name) return 'actor.' .. name end })
local GOON, DAMAGE = actor.registeredByID.goon, actor.DAMAGE_TYPE
actor.setTalkText = function() end
actor.runGenericRaycastNoObject = function(self) return { x = self.x, y = self.y } end
GOON.getVisionDataObject = function() return inert('vision') end
GOON.verifyUnarmed, GOON.verifyArmed = function() end, function() end
game.difficulty.scaleActorDamage = function(_, _, amount) return amount end
cutscene.state = { getCutscene = function() return nil end }
zombie_anim.clearLine = function() return true end
rising.BODY_HEIGHT = 0
_G.spriteBatchController = { newSpriteBatch = function()
	return { allocateSlot = function() return 1 end, setShouldSortSprites = function() end }
end }
playerAvatar.addShadowSpritebatch = function() end

-- --- Images : { épaules, en px sous le centre de l'image }, mesurées sur la planche peinte.
-- Au-dessous du centre, la tête est vers le bas de l'image (derrière lui) ; au-dessus, devant.
local SHOULDERS = {
	{ 'pose_down', 13 }, { 'pose_jolt', 11 }, { 'death_1_', 13 }, { 'death_2_', 12 }, { 'death_3_', 13 },
	{ 'death_4_', -15 }, { 'pose_maim', -8 }, { 'pose_crawl', -8 }, { 'pose_dive', -8 },
	{ 'pose_slump', 2 }, { 'consciousness', 9 }, { 'knockdown_backward', 9 }, { 'knockdown_', -9 },
}
-- Les images d'une chute où il est encore debout : rejouées, elles le redressent.
local UPRIGHT = { death_1_ = 11, death_2_ = 6, death_3_ = 4, death_4_ = 8 }
local function shouldersOf(name)
	for _, row in ipairs(SHOULDERS) do if name:find(row[1], 1, true) then return row[2] end end
	error('image inconnue : ' .. name)
end
local function upright(name)
	for group, last in pairs(UPRIGHT) do
		local frame = name:match('^jeu_' .. group .. '(%d+)$')
		if frame and tonumber(frame) < last then return true end
	end
	return name:find('unarmed', 1, true) ~= nil
end

actor.ANIM_DEATH_1, actor.ANIM_DEATH_2, actor.ANIM_DEATH_SIDE = 'death_1', 'death_2', 'death_3'
actor.ANIM_DEATH_BACK, actor.ANIM_DEATH_1_STILL, actor.ANIM_UNCONSCIOUS_STILL = 'death_4', 'still', 'ko_still'
actor.deathAnimations = { { id = 'death_1', rate = 1.25 }, { id = 'death_2', rate = 1 } }
GOON.ANIM_KNOCKOUT = 'consciousness'
GOON.ANIM_KNOCKDOWN_FORWARD, GOON.ANIM_KNOCKDOWN_BACKWARD = 'knockdown_forward', 'knockdown_backward'
local FRAMES = { death_1 = { 5, 15 }, death_2 = { 1, 13 }, death_3 = { 1, 8 }, death_4 = { 5, 16 },
	still = { 15, 15, 'death_1' }, ko_still = { 8, 8, 'consciousness' }, consciousness = { 3, 8 },
	knockdown_forward = { 2, 6 }, knockdown_backward = { 2, 6 }, unarmed_run = { 1, 14 }, legs_walk = { 1, 14 } }

--- Une animation du jeu, réelle, dont le dessin est noté au lieu d'être envoyé à l'écran.
local function animation(id, npc, seen)
	local range = FRAMES[id] or FRAMES.unarmed_run
	local base = range[3] or (FRAMES[id] and id or 'unarmed_run')
	local batch = { getTexture = function() return { getDimensions = function() return 64, 64 end } end }
	local frames, images = {}, { baseSpriteName = 'bandit1_' .. base .. '_', rotOffset = 0 }
	for i = range[1], range[2] do
		frames[#frames + 1] = 'jeu_' .. base .. '_' .. i
		images[#images + 1] = { spriteBatch = batch, offset = { 0, 0 }, originOff = { 24, 24 } }
	end
	local anim = setmetatable({ name = id, frames = frames, images = images, speed = 2 / #frames * 4, progress = 0,
		lastUpdateFrame = 0, alpha = 1, type = 0, frameAmount = #frames, scaleX = 1, scaleY = 1, owner = npc,
		avatar = npc.avatar, spriteBatch = batch, noFakeShadows = true }, actorAnim.mtindex)
	anim:setType(id:find('unarmed', 1, true) and tdas.ANIMATION_TYPES.LOOP or tdas.ANIMATION_TYPES.PLAYONCE)
	anim:forcePickFrame()
	anim.setScale = function(self, sx, sy) self.scaleX, self.scaleY = sx, sy end
	anim.drawAnimation = function(self, x, y, rot)
		local name = tostring(self.curFrame)
		if x > 50000 or id == 'legs_walk' then return end -- le corps seul est mesuré
		local mine = not name:find('^jeu_')
		-- le repère de l'image : son centre moins le point posé sur le personnage
		local oy = mine and (npc.poseHeight(name) / 2 - self.origOffY) or 0
		local dy = shouldersOf(name:find('unarmed', 1, true) and 'pose_down' or name) + oy
		local head = shouldersOf(name:find('unarmed', 1, true) and 'pose_down' or name) > 0 and 1 or -1
		seen[#seen + 1] = { name = name, upright = upright(name), mirrored = self.scaleX < 0,
			angle = math.deg(math.atan2(math.cos(rot) * head, -math.sin(rot) * head)),
			x = x - math.sin(rot) * dy, y = y + math.cos(rot) * dy }
	end
	return anim
end

local HEIGHTS = { { 'pose_down', 60 }, { 'pose_jolt', 60 }, { 'pose_maim', 44 }, { 'pose_crawl', 44 },
	{ 'pose_dive', 48 }, { 'pose_slump', 48 }, { 'death_2_13', 57 } }
local function poseHeight(name)
	for _, row in ipairs(HEIGHTS) do if name:find(row[1], 1, true) then return row[2] end end
	return 50
end
local quads = setmetatable({}, { __index = function(_, key)
	local name = tostring(key):gsub('^ds_zombie_%a+_', '')
	if name:find('^pose_stump') or name:find('^pose_limb') then return { quad = 'pose_maim', w = 8, h = 8 } end
	return { quad = name, w = 40, h = poseHeight(name) }
end })

-- --- Le monde, un infecté, une image de jeu ------------------------------------------
local world, player, owner, weapon
local function newWorld()
	local w = setmetatable({}, _G.world.mtindex)
	for _, key in ipairs({ 'npcs', 'npcDeathQueue', 'activeNPCs' }) do w[key] = {} end
	w.resolvePhysicsMethod = function(_, object, method) return method(object) end
	w.getKillzonePrevention = function() return inert('repères') end
	w.neutralizedFighters, w.deadFighters = 0, 0
	game.worldObject = w
	return w
end
_G.getPlayerActor = function() return player end

local function scene(random)
	downed.reset() slumber.reset() maim.reset({ quads = quads, rng = function() return 0.3 end })
	zombie_anim.reset({ quads = quads })
	world = newWorld()
	weapon = { id = 'mp5', getShotCount = function() return 1 end }
	player = inert('joueur')
	player.x, player.y, player.PLAYER = 0, 0, true
	player.getCenter = function() return 0, 0 end
	player.getState = function() return nil end
	player.getWeapon = function() return weapon end
	owner = { zombies = {}, currentWorldObj = world, mode = 'global', features = { zombie = true } }
	function owner:findZombieEntry(npc) for _, z in ipairs(self.zombies) do if z.actor == npc then return z end end end
	function owner:getPlayerPos() return 0, 0 end
	function owner:wakeZombie(z) z.dormant = false return true end
	downed.random = function() return random end
end

local function spawn(angle)
	local npc = setmetatable({}, { __index = GOON })
	local seen = {}
	npc.x, npc.y, npc.health, npc.maxHealth, npc.items, npc.stateTime = 300, 40, 70, 70, {}, 5
	npc.viewAngle, npc.oldViewAngle, npc.moveNX, npc.moveNY = angle, angle, 1, 0
	npc.animVar, npc.bloodDamage, npc.bloodDamageThreshold, npc.deathTrustChange = 'ds_zombie_normal', 0, 40, 0
	npc.poseHeight, npc.__dsMaimBorn, npc.expConfig = poseHeight, true, { fearFromDamage = 0 }
	npc.body = inert('corps')
	npc.body.getPosition = function() return npc.x, npc.y end
	npc.fixture, npc.physics = inert('fixture'), inert('physique')
	npc.getCenter = function(self) return self.x, self.y end
	npc.getDrawPosition = npc.getCenter
	npc.setPos = function(self, x, y) self.x, self.y = x, y end
	npc.setVelocity = function() end
	npc.getRenderAlpha = function() return 1 end
	npc.getMoveToViewDotProduct = function() return 1 end
	npc.updateLightSourceCoords, npc.setUpdated = function() end, function() end
	npc.stains = {}
	npc.createBlood = function(self, kind) self.stains[#self.stains + 1] = kind end
	npc.changeFear, npc.scaleMoveSpeed, npc.changeMeleeCooldown = function() end, function() end, function() end
	npc.updateHealthSpreadAffector = function() end
	npc.dropInventory, npc.dropWeapon, npc.verifyMissionFailure = function() end, function() end, function() end
	npc.setLightSource, npc.setCoverPoint, npc.resetEnemySight = function() end, function() end, function() end
	npc.removeTalkText, npc.logKnockout, npc.onKilledByPlayer = function() end, function() end, function() end
	npc.makeUnaimable, npc.makeAimable, npc.verifyBodyState = function() end, function() end, function() end
	npc.updateBodyInteractionState, npc.unreserveDestinationCoordinates = function() end, function() end
	npc.hasObstaclesInDirection = function() return npc.blocked == true end
	local states = {}
	local function state(id)
		states[id] = states[id] or setmetatable({ id = id, actor = npc, getCountKill = function() return true end,
			onDie = function() end, attemptLoseWeapon = function() end, getDeadState = function() return 'goon_dead' end,
			getDamageMultiplier = function() return 1 end, onTakeDamage = function() end, postTakeDamage = function() end,
			preDie = function() return true end, getDeathAnimOverride = function() return nil end,
			onUnconscious = function() end, canReceiveBackAttack = function() return true end },
			{ __index = npcStates.registeredByID[id] })
		return states[id]
	end
	npc.getStateObject = function(_, id) return state(id) end
	npc.getState = function(self) return self.state end
	npc.setState = function(self, new)
		self.state, self.stateTime = new, 0
		if new.id == 'goon_dead' then new:onEntered() end
	end
	npc.goToChokedState = function(self) self:setState(state('goon_choked')) end
	npc.state = state('goon_alert')
	local TORSO, LEGS = playerAvatar.SECTIONS.TORSO, playerAvatar.SECTIONS.LEGS
	local avatar = setmetatable({ owner = npc, visible = true, drawOffX = 0, drawOffY = 0, topWalk = true,
		rScaleX = 1, rScaleY = 1, sectionStates = { [TORSO] = true, [LEGS] = true } }, playerAvatar.mtindex)
	npc.avatar, npc.getAvatar = avatar, function(self) return self.avatar end
	avatar.curAnimObjs = { [TORSO] = { animation('unarmed_run', npc, seen) }, [LEGS] = { animation('legs_walk', npc, seen) } }
	avatar.setAnimation = function(self, id)
		local anim = animation(id, npc, seen)
		anim:setScale(self.rScaleX, self.rScaleY)
		self.curAnimObjs[TORSO] = { anim }
	end
	avatar.setSectionState = function(self, section, on) self.sectionStates[section] = on end
	avatar.setRenderScale = function(self, sx, sy)
		self.rScaleX, self.rScaleY = sx, sy
		for _, list in pairs(self.curAnimObjs) do for _, anim in ipairs(list) do anim:setScale(sx, sy) end end
	end
	npc:setViewAngle(angle)
	local z = { actor = npc, category = 'normal' }
	owner.zombies[1] = z
	world.npcs[1] = npc
	-- le regard, comme la fin de goon.update : il rejoint peu à peu la direction demandée
	npc.update = function(self, dt)
		self.stateTime = self.stateTime + dt
		if self.targetViewAng then
			self:setViewAngle(math.approachAngle(self.viewAngle, self.targetViewAng, 360 * dt))
		end
		for _, list in pairs(self.avatar.curAnimObjs) do for _, anim in ipairs(list) do anim:advanceAnim(dt) end end
	end
	return npc, z, seen
end

--- Une image de jeu : la mort en file, l'infecté, le mod, le dessin.
local function frame(npc, seen, dt)
	world:doNPCDeathCheck()
	npc:update(dt)
	maim.update(owner, dt)
	downed.update(owner, dt)
	-- un assommé qui allait se relever : scripts/rising.lua lui donne sa pose de cadavre
	local last = npc.lastDamageType
	if npc.dead and owner.zombies[1].fallen and last ~= DAMAGE.EXPLOSION and last ~= DAMAGE.FIRE then
		downed.corpse(npc)
	end
	npc:draw()
	return seen[#seen]
end

local function run(npc, seen, seconds)
	for _ = 1, math.ceil(seconds / 0.02 - 1e-6) do frame(npc, seen, 0.02) end
end

-- ---------------------------------------------------------------------------
-- Ce qui gît, et ce qui tue
-- ---------------------------------------------------------------------------
local function knockOut(npc, seen, belly)
	npc.blocked = belly
	npc:knockUnconscious(player, player)
	npc.blocked = false
	owner:findZombieEntry(npc).fallen = true
	run(npc, seen, 1)
end
local function tripped(npc, seen, way)
	npc:setState(npc:getStateObject('goon_combat_tripped'))
	npc.avatar:setAnimation(way)
	run(npc, seen, 0.8)
end

local LYING = {
	{ 'à terre', function(npc, seen) downed.drop(npc, 60) run(npc, seen, 1) end },
	{ 'faux mort', function(npc, seen) downed.drop(npc, nil, true) run(npc, seen, 0.5) end },
	{ 'manchot à terre', function(npc, seen) maim.apply(npc, 'armL') downed.drop(npc, 60) run(npc, seen, 1) end },
	{ 'rampant', function(npc, seen) maim.apply(npc, 'crawl') run(npc, seen, 0.5) end },
	{ 'assommé sur le dos', function(npc, seen) knockOut(npc, seen, false) end },
	{ 'assommé sur le ventre', function(npc, seen) knockOut(npc, seen, true) end },
	{ 'trébuché en avant', function(npc, seen) tripped(npc, seen, 'knockdown_forward') end },
	{ 'trébuché en arrière', function(npc, seen) tripped(npc, seen, 'knockdown_backward') end },
	{ 'après un plongeon', function(npc, seen, z)
		run(npc, seen, 0.1)
		zombie_anim.attach(npc, 'normal')
		zombie_anim.sprawl(npc, 30, npc.x, npc.y)
		zombie_anim.stateOf(npc).live = true
	end },
	{ 'tombé du mur', function(npc, seen, z)
		run(npc, seen, 0.1)
		wall_wake.dress(owner, { z = z })
		npc.__dsWallHidden, npc.__dsWallPose = nil, wall_wake.FALLING
	end },
}
for kind, name in ipairs({ 'adossé', 'assis', 'recroquevillé' }) do
	LYING[#LYING + 1] = { 'dormeur ' .. name, function(npc, seen, z)
		run(npc, seen, 0.1)
		assert(slumber.put(owner, z, { x = npc.x, y = npc.y, kind = kind }))
		run(npc, seen, 0.2)
	end }
end

local function damage(kind, amount)
	return function(npc) npc:takeDamage(amount or 5000, DAMAGE[kind], player, player) end
end
local function sure(kind)
	return function(npc) npc.__dsSureKill = true npc:takeDamage(5000, DAMAGE[kind], player, player) npc.__dsSureKill = nil end
end
local BLOWS = {
	{ 'balle', sure('BULLET') }, { 'lame', damage('LETHAL') }, { 'explosion', damage('EXPLOSION') },
	{ 'feu', damage('FIRE') },
	{ 'carreau', function(npc) weapon.id = 'ds_crossbow' sure('BULLET')(npc) end },
	{ 'katana', function(npc)
		weapon.id = config.maim.bladeID
		npc:takeDamage(5000, DAMAGE.BULLET, player, nil)
	end },
	{ 'crosse', function(npc)
		if npc.__dsDown or npc.__dsMaim == 'crawl' then return sure('MELEE')(npc) end
		npc:die(player, player, true)
	end },
	{ 'Achever', function(npc)
		downed.hold(npc, player)
		npc:die(player, player, true)
	end },
	{ 'balle en caoutchouc', function(npc)
		if npc.__dsDown then return npc:onHitRubberBullet(inert('balle')) end
		npc:die(player, nil, true)
	end },
	{ 'en feu', function(npc, seen)
		if not npc.__dsDown then return damage('FIRE')(npc) end
		npc:setState(npc:getStateObject('goon_burning'))
		run(npc, seen, 0.02)
	end },
	{ 'taser', function(npc, seen)
		if not npc.__dsDown then return npc:die(player, nil, true) end
		npc.state = { id = 'goon_tazed', actor = npc }
		setmetatable(npc.state, { __index = npc:getStateObject('goon_alert') })
		run(npc, seen, 0.02)
	end },
}
local PARTS = { false, 'head', 'arm', 'legs' }

local function gap(a, b) return math.abs((a - b + 180) % 360 - 180) end

--- Tue et mesure : { angle (degrés), place (px), redressé, miroir, blood }, le pire de 2 s.
local function measure(lie, blow, part, angle, random, impact)
	scene(random)
	local npc, z, seen = spawn(angle)
	frame(npc, seen, 0.02)
	lie(npc, seen, z)
	local last = frame(npc, seen, 0.02)
	local from, before = #seen, #npc.stains
	maim.roll = function() return part or nil end
	npc._impactAngle = impact and math.rad(npc.viewAngle) + impact or nil -- d'où vient le coup
	blow(npc, seen)
	run(npc, seen, 2)
	assert(npc.dead == true, 'toujours vivant')
	local worst = { angle = 0, place = 0, upright = false, mirrored = false, stains = #npc.stains - before, last = seen[#seen] }
	for i = from + 1, #seen do
		local s = seen[i]
		if s.upright and not last.upright then worst.upright = true end
		if s.mirrored ~= last.mirrored then worst.mirrored = true end
		worst.angle = math.max(worst.angle, gap(s.angle, last.angle))
		worst.place = math.max(worst.place, math.sqrt((s.x - last.x) ^ 2 + (s.y - last.y) ^ 2))
	end
	return worst, npc, seen, from
end

--- Le pire cas de plusieurs morts : le jeu tire son angle au hasard.
local function worstOf(lie, blow, part)
	local all = { angle = 0, place = 0 }
	for i = 1, 8 do
		local w = measure(lie, blow, part, i * 47, i % 2 == 0 and 0.2 or 0.7,
			i > 2 and (i % 3) * math.pi * 0.5 or nil)
		all.angle, all.place = math.max(all.angle, w.angle), math.max(all.place, w.place)
		all.upright, all.mirrored = all.upright or w.upright, all.mirrored or w.mirrored
		all.stains = math.min(all.stains or 99, w.stains)
	end
	return all
end

if os.getenv('DS_MESURE') then -- le tableau complet, sans rien vérifier
	for _, lie in ipairs(LYING) do
		for _, part in ipairs(PARTS) do
			local line = {}
			for _, blow in ipairs(BLOWS) do
				local ok, w = pcall(worstOf, lie[2], blow[2], part)
				line[#line + 1] = blow[1] .. ' ' .. (ok and ('%.0f°/%.0fpx%s%s'):format(w.angle, w.place,
					w.upright and '/debout' or '', w.mirrored and '/miroir' or '') or '?? ' .. tostring(w):sub(1, 160))
			end
			say(('%s [%s] : %s'):format(lie[1], part or 'entier', table.concat(line, ' | ')))
		end
	end
	os.exit(0)
end

for _, lie in ipairs(LYING) do
	T.test(lie[1] .. ' : il meurt sans pivoter, ni se redresser, ni changer de place', function()
		for _, blow in ipairs(BLOWS) do
			for _, part in ipairs(PARTS) do
				local w = worstOf(lie[2], blow[2], part)
				local what = blow[1] .. (part and ' (' .. part .. ' arraché)' or '')
				T.assertTrue(w.angle < 1, ('%s : il tourne de %.0f degrés'):format(what, w.angle))
				T.assertTrue(w.place <= 3, ('%s : il saute de %.0f px'):format(what, w.place))
				T.assertFalse(w.upright, what .. ' : il se redresse')
				T.assertFalse(w.mirrored, what .. ' : son image se retourne en miroir')
			end
		end
	end)
end

T.test('la flaque de sang de sa mort reste', function()
	for _, i in ipairs({ 1, 4, 5 }) do
		T.assertTrue(worstOf(LYING[i][2], BLOWS[1][2]).stains >= 1, LYING[i][1])
	end
end)

--- Un geste sur un infecté vivant et couché : l'écart d'angle et de place du corps dessiné.
local function alive(lie, act, seconds)
	local worst = { angle = 0, place = 0 }
	for i = 1, 4 do
		scene(i % 2 == 0 and 0.2 or 0.7)
		local npc, z, seen = spawn(i * 47)
		frame(npc, seen, 0.02)
		lie(npc, seen, z)
		local last = frame(npc, seen, 0.02)
		local from = #seen
		act(npc, seen)
		run(npc, seen, seconds)
		T.assertFalse(npc.dead == true, 'il vit encore')
		for k = from + 1, #seen do
			worst.angle = math.max(worst.angle, gap(seen[k].angle, last.angle))
			worst.place = math.max(worst.place, math.sqrt((seen[k].x - last.x) ^ 2 + (seen[k].y - last.y) ^ 2))
		end
	end
	return worst
end

T.test('un membre arraché à un infecté à terre et vivant ne le retourne pas', function()
	for _, state in ipairs({ 'armL', 'armR', 'arms', 'crawl' }) do
		local w = alive(LYING[1][2], function(npc) maim.apply(npc, state) end, 1)
		T.assertTrue(w.angle < 1, ('%s : %.0f degrés'):format(state, w.angle))
		T.assertTrue(w.place <= 3, ('%s : %.0f px'):format(state, w.place))
	end
end)

T.test('mis à terre alors qu\'il est déjà étendu, il garde la tête du même côté', function()
	for _, i in ipairs({ 7, 8, 9 }) do
		local w = alive(LYING[i][2], function(npc) T.assertTrue(downed.drop(npc, 60)) end, 1)
		T.assertTrue(w.angle < 1, ('%s : %.0f degrés'):format(LYING[i][1], w.angle))
	end
end)

T.test('debout, il tombe comme avant : la mort du jeu, inchangée', function()
	local standing = function(npc, seen) run(npc, seen, 0.5) end
	for _, part in ipairs({ false, 'legs' }) do
		for i, blow in ipairs({ BLOWS[1], BLOWS[3], BLOWS[4] }) do
			local played, turned = false, false
			for k = 1, 6 do
				local w, npc, seen, from = measure(standing, blow[2], part, k * 47, 0.7)
				T.assertTrue(npc.__dsRest ~= true and npc.__dsDown == nil, blow[1] .. ' : pris pour un corps étendu')
				turned = turned or w.angle > 1
				for n = from + 1, #seen do played = played or seen[n].name:find('^jeu_death') ~= nil end
			end
			T.assertTrue(turned, blow[1] .. ' : son regard part de côté')
			T.assertTrue(part or played, blow[1] .. ' : la chute du jeu')
		end
	end
end)

T.test('assommé à l\'instant, il est encore debout à l\'image : il tombe comme avant', function()
	scene(0.7)
	local npc, _, seen = spawn(40)
	frame(npc, seen, 0.02)
	npc:knockUnconscious(player, player)
	npc:die(player, player)
	run(npc, seen, 0.5)
	T.assertTrue(npc.dead == true and npc.__dsRest ~= true and npc.__dsDown == nil)
end)

_G.print = say
T.run()
