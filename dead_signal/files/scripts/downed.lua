-- DEAD SIGNAL — résistance et zombies à terre (mode zombie).
--
-- RÈGLE (réglages : config.downed)
--   - un marcheur ou un sprinteur ne meurt pas d'une balle : la première coupe son attaque
--     et le fait reculer, la seconde l'effondre, VIVANT ;
--   - à terre, une balle l'achève ; un coup de crosse le blesse et le secoue, le second le
--     tue ; « Achever », l'interaction du jeu, l'écrase du pied (scripts/stomp.lua) ;
--   - sinon après 5 à 8 s il se relève ;
--   - une explosion, le feu, la lame (katana, coup dans le dos) tuent comme avant ;
--   - les faux morts (scripts/fake_dead.lua) sont à terre sans limite et se relèvent quand
--     le joueur approche, tire près d'eux ou les touche.
--
-- IL RESTE UN ENNEMI VIVANT pour le jeu et pour le mod : ni assommé ni compté mort. La
-- mort, quand elle vient, est la seule : score, butin, vague et objectifs une seule fois.
-- Le temps de goon.update seulement, `unconscious` est posé : le jeu prend alors sa branche
-- courte, sans IA, sans marche et sans coup.
--
-- LE DESSIN : playerAvatar:advanceAnimations est enveloppée ; le torse devient une image
-- couchée du zombie (pose_dive, ou celle de son amputation), les jambes du jeu sont mises
-- hors champ. Il respire et tressaille : ce n'est pas un cadavre.
--
-- IL MEURT LÀ OÙ IL GÎT, sans pivoter : voir downed.guardDeath.
--
-- TOUT LE CORPS SE TOUCHE : scripts/crawl_hitbox.lua lit npc.__dsDown.
--
-- Au sol, autour de lui, une couronne de champignons dit qu'il vit (scripts/downed_fungus.lua).
--
-- Rien n'est sauvegardé : un zombie à terre est, dans une sauvegarde, un zombie debout.
local downed = {}

local config = require('scripts/config')
local log = require('scripts/log')
local zombie_anim = require('scripts/zombie_anim')
local pixel_ring = require('scripts/pixel_ring')
local zombie_types = require('scripts/zombie_types')

local floor, max, min, sin, pi = math.floor, math.max, math.min, math.sin, math.pi

-- États du jeu qui, sur un corps à terre, ne se jouent pas (sa mise à jour est courte) : le
-- coup l'achève. Taser et mine taser, objet lancé.
local KILLED_BY = { goon_tazed = true, goon_hit_by_object = true }
-- Jamais à terre par drop : ils ont leur propre façon de finir.
local NEVER = { exploder = true, screamer = true, spitter = true }
-- Rang de chaque amputation dans les planches (pose_maim par neuf, pose_maimdown par deux).
local AMPUTEES = { armL = 1, armR = 2, arms = 3 }
local FAR = 100000 -- px : les jambes du jeu sont dessinées hors champ
-- Hauteur des épaules dans une image couchée, en px sous son centre. Positive, la tête est vers
-- le bas de l'image, donc derrière lui (chutes, corps sans tête de death_2) ; négative, devant
-- lui (plongeon, rampant, amputés).
local FALLEN, HEADLESS, PRONE = 13, 12, -8

local down = setmetatable({}, { __mode = 'k' })    -- [npc] = st, à terre ou mort à terre
local hits = setmetatable({}, { __mode = 'k' })    -- [npc] = balles reçues debout
local shaken = setmetatable({}, { __mode = 'k' })  -- [npc] = vrai : recul à appliquer
local drawn = setmetatable({}, { __mode = 'k' })   -- [npc] = { wrapper, own } : une fois par zombie
local owner, clock = nil, 0
downed.random = math.random

local function cfg() return config.downed end
local function dlog(msg) log.write('[DS] à terre : ' .. tostring(msg)) end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function isGone(npc)
	return npc.dead == true or npc.IN_DEATH_QUEUE == true or npc._isValid == false
end

local function entryOf(npc)
	if not owner then return nil end
	if owner.findZombieEntry then return owner:findZombieEntry(npc) end
	for _, z in ipairs(owner.zombies or {}) do
		if z.actor == npc then return z end
	end
end

--- Effondré et vivant ?
function downed.isDown(npc)
	return npc ~= nil and npc.__dsDown ~= nil and not isGone(npc)
end

--- Faux mort qui n'a pas encore bougé ?
function downed.isFeigning(npc)
	local st = downed.isDown(npc) and npc.__dsDown
	return st and st.feign and not st.rising or false
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

-- Les deux chutes de mort du jeu qui finissent le corps étendu, sans la tête détruite.
local FALLS = { { group = 'death_1', frames = 15 }, { group = 'death_3', frames = 8 } }
downed.FALL = 0.55 -- s : la chute
--- s : fin de chacun des quatre temps du sursaut d'un zombie achevé à terre (pose_jolt).
downed.JOLT = { 0.07, 0.2, 0.29, 0.4 }

local function joltStep(seconds)
	for step, limit in ipairs(downed.JOLT) do
		if seconds < limit then return step end
	end
end

--- Image de ce zombie à terre. Il tombe comme à sa mort, mais vivant il se débat : c'est ce
-- qui dit qu'il faut l'achever. Il se relève par la même chute, à l'envers.
-- Achevé (balle, lame, carreau, coup, pied), il a un sursaut puis reste sur la dernière image
-- de la chute, qui est le cadavre.
-- @param st { rising, fall, pace, kind, blow, jolt, back, pose, own } ; t secondes
-- @return nil : l'image du jeu reste (assommé ou trébuché, mort tel qu'il gisait)
function downed.poseName(npc, dead, st, t)
	local state = npc.__dsMaim
	local breath = floor((t or 0) * 1.2) % 2
	if state == 'head' then return st.back and 'death_2_13' or 'pose_maim_28' end
	if state == 'crawl' then return dead and 'pose_crawl_9' or 'pose_crawl_' .. (5 + breath) end
	local amputee = AMPUTEES[state]
	if amputee then
		local fixed = 'pose_maim_' .. amputee * 9
		if dead then return fixed end
		-- vivant, la tête remue comme chez les autres : face, profil, face, autre profil
		local turn = floor((t or 0) * (st.pace or 5) / 2) % 4
		if turn % 2 == 0 then return fixed end
		return 'pose_maimdown_' .. (amputee * 2 - (turn == 1 and 1 or 0))
	end
	local fall = FALLS[st.kind or 1]
	local function falling(part)
		return fall.group .. '_' .. max(1, min(fall.frames, floor(part * fall.frames) + 1))
	end
	if dead then
		local step = st.blow and st.jolt ~= false and joltStep(st.jolt or 0)
		if step then return 'pose_jolt_' .. ((st.kind or 1) * 4 - 4 + step) end
		if st.pose or st.own then return st.pose end
		return fall.group .. '_' .. fall.frames
	end
	local struck = st.struck and joltStep(st.struck) -- coup de crosse : le même sursaut, vivant
	if struck then return 'pose_jolt_' .. ((st.kind or 1) * 4 - 4 + struck) end
	if st.rising then return falling(st.rising / max(0.01, cfg().getUp)) end
	if (st.fall or downed.FALL) < downed.FALL then return falling(st.fall / downed.FALL) end
	return 'pose_down_' .. ((st.kind or 1) * 6 - 5 + floor((t or 0) * (st.pace or 5)) % 6)
end

--- Décalage (px vers le bas de l'image) qui garde les épaules en place quand un corps couché perd
-- un membre ou la tête : ses images d'amputé ne sont pas centrées comme les autres. S'il se
-- relève, il le perd peu à peu.
function downed.lowered(npc, st)
	if not (npc.__dsMaim and st.at) then return 0 end
	local part = st.rising and min(1, st.rising / max(0.01, cfg().getUp)) or 1
	return (st.at - (npc.__dsMaim == 'head' and st.back and HEADLESS or PRONE)) * part
end

local function isLegs(anim)
	local images = anim and anim.images
	return images ~= nil and tostring(images.baseSpriteName):find('legs', 1, true) ~= nil
end

--- L'allure debout (scripts/zombie_anim.lua) s'arrête tout de suite, sans attendre son prochain
-- passage : elle se dessinerait une image de plus, balancement compris, sur le corps couché.
local function calm(npc)
	local anim = zombie_anim.stateOf(npc)
	if anim then anim.live = false end
end

--- Une seule enveloppe par zombie, inactive tant qu'il est debout. Jamais deux fois : maim.lua
-- se remet au-dessus de toute enveloppe posée après la sienne, la chaîne grandirait sans fin.
-- Dessous la sienne, c'est tout de même la nôtre qui a le dernier mot sur l'image.
local function wrapDraw(npc)
	local avatar = npc.avatar
	if drawn[npc] or type(avatar) ~= 'table' or type(avatar.advanceAnimations) ~= 'function' then return end
	local original = avatar.advanceAnimations
	local entry = { own = rawget(avatar, 'advanceAnimations') }
	entry.wrapper = function(self, x, y, rot, anims, section, reverse)
		local st = down[npc]
		local anim = anims and anims[1]
		if not st or npc.carried or not anim then
			return original(self, x, y, rot, anims, section, reverse)
		end
		local dead = isGone(npc)
		local name = downed.poseName(npc, dead, st, clock + st.seed)
		local quad = name and zombie_anim.quadOf(npc.animVar or '', name)
		if not (quad and quad.quad) then return original(self, x, y, rot, anims, section, reverse) end
		-- les jambes debout : la pose couchée a les siennes
		if isLegs(anim) then return original(self, x + FAR, y + FAR, rot, anims, section, reverse) end
		zombie_anim.settle(anim)
		local frame, ox, oy = anim.curFrame, anim.origOffX, anim.origOffY
		anim.curFrame, anim.origOffX, anim.origOffY = quad.quad, (tonumber(quad.w) or 48) / 2,
			(tonumber(quad.h) or 48) / 2 - downed.lowered(npc, st)
		-- assommé sur le ventre : le sursaut est peint sur le dos, tête de l'autre côté
		if st.own and not st.back and not npc.__dsMaim then
			rot, anim.origOffY = rot + pi, anim.origOffY - 4
		end
		local ok, err = pcall(original, self, x, y, rot,
			{ anim }, section, reverse)
		anim.curFrame, anim.origOffX, anim.origOffY = frame, ox, oy
		if not ok then dlog('dessin : ' .. tostring(err)) end
	end
	drawn[npc] = entry
	avatar.advanceAnimations = entry.wrapper
end

local function scale(npc, stretch)
	local avatar = npc.avatar
	if type(avatar) ~= 'table' or type(avatar.setRenderScale) ~= 'function' then return end
	local mirrored = (tonumber(avatar.rScaleX) or 1) < 0 and -1 or 1
	pcall(avatar.setRenderScale, avatar, mirrored * stretch, 2 - stretch)
end

-- ---------------------------------------------------------------------------
-- Coups
-- ---------------------------------------------------------------------------

--- 'bullet', 'melee', 'bolt' (arbalète), 'blade', 'blast', 'fire' ou nil.
function downed.kindOf(damageType, attacker, inflictor)
	local types = actor and actor.DAMAGE_TYPE or {}
	if damageType == nil then return nil end
	if damageType == types.EXPLOSION then return 'blast' end
	if damageType == types.FIRE then return 'fire' end
	if damageType == types.LETHAL then return 'blade' end
	if damageType == types.MELEE then return 'melee' end
	if damageType ~= types.BULLET then return nil end
	local weapon = try(attacker, 'getWeapon')
	local id = weapon and weapon.id
	-- le katana frappe en BULLET, sans projectile (scripts/maim.lua)
	if config.maim and id == config.maim.bladeID and inflictor == nil then return 'blade' end
	if id == 'ds_crossbow' or type(inflictor) == 'table' and inflictor.id == 'ds_crossbow' then
		return 'bolt'
	end
	return 'bullet'
end

--- Ce zombie encaisse-t-il les balles avant de tomber ?
local function resists(npc)
	local c = cfg()
	if not (c and c.enabled and owner) or npc.__dsBoss then return false end
	if npc.__dsMaim == 'crawl' or npc.__dsMaim == 'head' then return false end
	local z = entryOf(npc)
	if not z or z.boss or z.selfDestruct or not c.categories[z.category] then return false end
	-- sans image couchée (planche non peinte), il meurt comme avant
	return zombie_anim.quadOf(npc.animVar or '', 'pose_dive_1') ~= nil
end

--- Le dernier coup : la vie est mise à 1 pour que n'importe quels dégâts tuent.
local function finish(npc, take, amount, damageType, attacker, inflictor, ...)
	npc.health = 1
	return take(npc, max(tonumber(amount) or 0, 100), damageType, attacker, inflictor, ...)
end

--- Un coup de crosse qui ne tue pas : du sang, un sursaut, et il reste au sol. Le bruit de
-- l'impact et le geste sont ceux du jeu (actor:_performMelee).
local function bruise(npc, st)
	local c = cfg()
	st.struck, st.rising = 0, nil
	st.fall = downed.FALL
	st.left = max(st.left, c.meleeHold or 0)
	st.wound = c.stomp and c.stomp.splats or 1 -- à l'image suivante : pas pendant la physique
	pcall(function() require('scripts/feedback').jolt(c.stomp.shake, c.stomp.shakeTime) end)
end

local function hitDown(npc, st, take, amount, damageType, attacker, inflictor, ...)
	local kind = downed.kindOf(damageType, attacker, inflictor)
	if not kind then return take(npc, amount, damageType, attacker, inflictor, ...) end
	local sure = kind == 'blast' or kind == 'fire' or kind == 'blade' or npc.__dsSureKill
	-- s'il en meurt : le sursaut. Explosion et feu gardent leur mort ; à demi relevé, aucun.
	st.blow = kind ~= 'blast' and kind ~= 'fire' and not st.rising and kind or nil
	-- les autres plombs de la décharge qui vient de le coucher
	if not sure and clock < st.grace then return end
	if not sure and st.feign then
		-- un faux mort touché se trahit ; il faut un autre coup pour l'achever
		st.hits = st.hits + (kind == 'bolt' and 2 or 1)
		if st.hits < cfg().feignHits then
			downed.wake(npc)
			st.grace = clock + cfg().grace
			return
		end
	elseif not sure then
		local melee = kind == 'melee' and cfg().meleeHits or 1
		st.hits = st.hits + (melee > 1 and cfg().finishHits / melee or 1)
		if st.hits < cfg().finishHits - 1e-6 then
			st.grace = clock + cfg().grace
			if kind == 'melee' then bruise(npc, st) end
			return
		end
	end
	return finish(npc, take, amount, damageType, attacker, inflictor, ...)
end

local function hitStanding(npc, take, amount, damageType, attacker, inflictor, ...)
	local kind = downed.kindOf(damageType, attacker, inflictor)
	-- Les tourelles et le tir de Steve gardent leurs dégâts : leur équilibrage en dépend.
	if (kind ~= 'bullet' and kind ~= 'melee' and kind ~= 'bolt') or (tonumber(amount) or 0) <= 0
		or npc.__dsTurretShot or npc.__dsSureKill or not resists(npc) then
		return take(npc, amount, damageType, attacker, inflictor, ...)
	end
	-- Le jeu calcule lui-même les dégâts : une réserve l'empêche de tuer ou d'assommer.
	local before, reserve = tonumber(npc.health) or 1, 1000000
	npc.health = before + reserve
	local ok, a, b = pcall(take, npc, amount, damageType, attacker, inflictor, ...)
	local dealt = before + reserve - (tonumber(npc.health) or before + reserve)
	npc.health = max(1, before - max(0, dealt))
	if not ok then error(a, 0) end
	if dealt <= 0 then return a, b end
	local full = tonumber(npc.maxHealth) or tonumber(try(npc, 'getMaxHealth')) or 70
	local heavy = kind == 'bolt' or dealt >= full * cfg().heavy
	local count = (hits[npc] or 0) + (heavy and cfg().hits or 1)
	hits[npc] = count
	if count >= cfg().hits then
		downed.drop(npc)
	else
		shaken[npc] = true -- appliqué à l'image suivante : pas de setPos pendant la physique
	end
	return a, b
end

-- ---------------------------------------------------------------------------
-- Mourir là où il gît
-- ---------------------------------------------------------------------------
-- Une mort ordinaire est une chute : goon:_die tourne le regard au hasard (35 degrés de part et
-- d'autre), puis goToDeathAnimation relève le corps, le met en miroir et le recouche, 4 px plus
-- loin ou d'un quart de tour, selon les murs et l'angle du coup. Sur un corps déjà étendu, cela
-- se voyait comme une rotation sur lui-même. Il meurt donc sans elle (le drapeau du jeu lui-même,
-- celui d'« Achever ») : l'angle, la place et le sens de l'image restent ceux du dernier dessin.

-- Images du jeu où le corps est face contre terre, tête devant lui, et ses épaules (voir PRONE).
local BELLY = { { 'death_4', -15 }, { 'knockdown_forward', -9 }, { 'knockdown_side', -7 } }

--- Nom de l'animation du jeu qui porte le torse.
local function ownImage(npc)
	local avatar = npc.avatar
	for _, list in pairs(type(avatar) == 'table' and type(avatar.curAnimObjs) == 'table' and avatar.curAnimObjs or {}) do
		local anim = type(list) == 'table' and list[1]
		if anim and anim.images and not isLegs(anim) then return tostring(anim.images.baseSpriteName) end
	end
	return ''
end

--- Comment gît ce zombie, que ce fichier n'a pas couché : { back, at, pose, own, jolt }, ou nil
-- s'il est debout. back : tête derrière lui ; at : ses épaules (voir PRONE) ; pose : l'image du
-- mod ; own : celle du jeu ; jolt : il a droit au sursaut.
local function lying(npc)
	if npc.__dsBoss or npc.carried or isGone(npc) then return nil end
	local maimed = npc.__dsMaim ~= nil
	local nest = npc.__dsNest -- endormi (scripts/slumber.lua)
	if nest and not maimed then return { back = true, at = 2, pose = 'pose_slump_' .. nest.kind * 2 - 1 } end
	-- après un plongeon, ou tombé d'un mur (scripts/wall_wake.lua)
	local anim = zombie_anim.stateOf(npc)
	local pose = npc.__dsLaid or anim and zombie_anim.stretched(anim) and 'pose_dive_1'
	if pose and not maimed then return { at = PRONE, pose = pose } end
	-- assommé ou trébuché par le jeu, une fois au sol
	local state = try(npc, 'getState')
	local tripped = type(state) == 'table' and state.id == 'goon_combat_tripped'
	if not tripped and npc.unconscious ~= true
		or (tonumber(npc.stateTime) or 1) < (tripped and 0.3 or 0.5) then return nil end
	if maimed then return { at = PRONE, jolt = not tripped } end
	local image, at = ownImage(npc), 9
	for _, belly in ipairs(BELLY) do
		if image:find(belly[1], 1, true) then at = belly[2] end
	end
	return { back = at > 0, at = at, own = true, jolt = not tripped }
end

--- Le corps d'un mort étendu, que ce fichier dessine désormais.
local function rest(npc, way)
	local types = actor and actor.DAMAGE_TYPE or {}
	local last = npc.lastDamageType
	local jolt = way.jolt and (last == nil or last ~= types.EXPLOSION and last ~= types.FIRE)
	local seed = downed.random()
	-- own : le premier sursaut est celui dont la tête tombe juste sur l'image du jeu
	local st = { hits = 0, seed = seed * 10, kind = (way.own or seed < 0.5) and 1 or 2, fall = downed.FALL,
		left = 0, grace = 0, blow = jolt and 'melee' or nil, jolt = jolt and 0 or nil,
		back = way.back, at = way.at, pose = way.pose, own = way.own }
	down[npc], npc.__dsDown = st, st
	calm(npc)
	wrapDraw(npc)
	try(npc, 'setUpdated', true)
end

--- Un corps étendu meurt sans la chute du jeu. Une fois par zombie ; debout, rien ne change.
function downed.guardDeath(npc)
	if rawget(npc, '__dsDieHooked') then return end
	npc.__dsDieHooked = true
	local die, settle = npc.die, npc._die
	if type(die) ~= 'function' or type(settle) ~= 'function' then return end
	npc.die = function(self, ...)
		if isGone(self) then return die(self, ...) end
		local ok, way = pcall(lying, self)
		local flat = down[self] ~= nil or self.__dsMaim == 'crawl'
		local a, b = die(self, ...)
		if isGone(self) then -- ni refusée, ni changée en évanouissement (scripts/rising.lua)
			if ok and way and not down[self] then
				rest(self, way)
				flat = true
			end
			self.__dsRest = flat
		end
		return a, b
	end
	-- la file des morts du jeu : { zombie, tueur, arme, sans animation }
	npc._die = function(self, data, ...)
		if not self.__dsRest or self.dead == true or type(data) ~= 'table' then return settle(self, data, ...) end
		local silent = data[4]
		data[4] = true
		local a, b = settle(self, data, ...)
		local st = down[self]
		if not st then -- rampant : scripts/maim.lua montre son dernier spasme pendant cette animation
			if type(self.avatar) == 'table' and actor and tdas and tdas.ANIMATION_TYPES then
				try(self.avatar, 'setAnimation', actor.ANIM_DEATH_1, 1.25, tdas.ANIMATION_TYPES.PLAYONCE, true)
			end
		elseif not st.own then
			try(self, 'adjustLyingAnimation') -- l'animation de vivant ne court plus sous le cadavre
		end
		-- la flaque que la chute aurait laissée
		if not silent then
			try(self, 'createBlood', 'death_1_blood', (downed.random() - 0.5) * 6, (downed.random() - 0.5) * 6)
		end
		return a, b
	end
end

--- Un zombie entier va perdre un membre (scripts/maim.lua, avant le changement d'image). S'il gît
-- tête derrière lui, il montrerait la tête de l'autre côté : son regard passe donc à l'opposé, et
-- le corps ne tourne pas à l'écran.
function downed.loseLimb(npc)
	local st = down[npc]
	local way = st or npc.unconscious == true and lying(npc)
	if not (way and way.back) then return end
	local angle = ((st and st.angle or tonumber(npc.viewAngle) or 0) + 180) % 360
	way.back, way.at = false, way.at and -way.at
	if st then
		st.angle = angle
		if not isGone(npc) then try(npc, 'setTargetViewAngleOverride', angle) end
	end
	try(npc, 'setViewAngle', angle)
end

-- ---------------------------------------------------------------------------
-- Accrochage au zombie (une fois ; sans effet tant qu'il est debout)
-- ---------------------------------------------------------------------------

local function isGunfire(soundType)
	local gunfire = noise and noise.GUNFIRE_NOISES
	if type(gunfire) == 'table' then return gunfire[soundType] == true end
	return soundType == 2
end

local function install(npc)
	if rawget(npc, '__dsDownHooked') then return end
	npc.__dsDownHooked = true
	downed.guardDeath(npc)
	local take = npc.takeDamage
	if type(take) == 'function' then
		npc.takeDamage = function(self, amount, damageType, attacker, inflictor, ...)
			if not owner or isGone(self) or self.unconscious == true then
				return take(self, amount, damageType, attacker, inflictor, ...)
			end
			local st = down[self]
			if st then return hitDown(self, st, take, amount, damageType, attacker, inflictor, ...) end
			return hitStanding(self, take, amount, damageType, attacker, inflictor, ...)
		end
	end
	local update = npc.update
	if type(update) == 'function' then
		npc.update = function(self, ...)
			if not down[self] or isGone(self) or self.unconscious == true then return update(self, ...) end
			local was = self.unconscious
			self.unconscious = true
			local ok, err = pcall(update, self, ...)
			if self.unconscious == true then self.unconscious = was end
			if not ok then error(err, 0) end
		end
	end
	-- Ni trébuchement ni assommement sur un corps à terre : un coup qui l'assommerait l'achève.
	for _, name in ipairs({ 'goToTripped', 'queueTripAttempt' }) do
		local original = npc[name]
		if type(original) == 'function' then
			npc[name] = function(self, ...)
				if down[self] then return false end
				return original(self, ...)
			end
		end
	end
	-- sans dégâts : la balle en caoutchouc l'achève ; une grenade aveuglante ne fait rien
	local rubber = npc.onHitRubberBullet
	if type(rubber) == 'function' then
		npc.onHitRubberBullet = function(self, ...)
			if down[self] and not isGone(self) then
				down[self].blow = 'bullet'
				return self:die(getPlayerActor and getPlayerActor() or nil, nil, true)
			end
			return rubber(self, ...)
		end
	end
	local flashed = npc.onFlashbanged
	if type(flashed) == 'function' then
		npc.onFlashbanged = function(self, ...)
			if down[self] then return end
			return flashed(self, ...)
		end
	end
	local knock = npc.knockUnconscious
	if type(knock) == 'function' then
		npc.knockUnconscious = function(self, attacker, inflictor, ...)
			if down[self] and not isGone(self) then return self:die(attacker, inflictor, true) end
			return knock(self, attacker, inflictor, ...)
		end
	end
	local hear = npc.onHearSound
	if type(hear) == 'function' then
		npc.onHearSound = function(self, x, y, radius, soundType, ...)
			local st = down[self]
			if not st or isGone(self) then return hear(self, x, y, radius, soundType, ...) end
			if st.feign and type(x) == 'number' and isGunfire(soundType) then
				local nx, ny = try(self, 'getCenter')
				if nx and (nx - x) ^ 2 + (ny - y) ^ 2 <= cfg().noiseRange ^ 2 then downed.wake(self) end
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Tomber, se relever
-- ---------------------------------------------------------------------------

--- Le zombie s'effondre, vulnérable. @param seconds s avant de se relever (nil : 5 à 8)
-- @param feign vrai : faux mort, sans limite de temps
-- @return true s'il est à terre
function downed.drop(npc, seconds, feign)
	local c = cfg()
	if not (c and c.enabled) or type(npc) ~= 'table' or isGone(npc) or npc.unconscious == true
		or npc.__dsBoss or npc.__dsMaim == 'head' then return false end
	if down[npc] then return true end
	local z = entryOf(npc)
	if z and (z.boss or NEVER[z.category]) then return false end
	if not zombie_anim.quadOf(npc.animVar or '', 'pose_dive_1') then return false end
	local fromX, fromY = try(npc, 'getCenter')
	local vaulted, vault = pcall(require, 'scripts/window_vault')
	if vaulted and vault.release then pcall(vault.release, npc) end -- jamais couché dans le cadre
	local atX, atY = try(npc, 'getCenter')
	local seed = downed.random()
	local pushed
	if not feign and owner and owner.getPlayerPos then
		-- il ne tombe pas sur le joueur (scripts/pace.lua garde les autres à distance)
		local px, py = owner:getPlayerPos()
		local x, y = try(npc, 'getCenter')
		local gap = config.pace and config.pace.gap or 0
		if px and x then
			local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if d > 1 and d < gap then pushed = { px + (x - px) / d * gap, py + (y - py) / d * gap } end
		end
	end
	local flat = lying(npc)
	if flat and not (flat.own or flat.at == PRONE) then flat = nil end -- un dormeur glisse de son siège
	local st = { hits = 0, seed = seed * 10, feign = feign or nil, grace = clock + c.grace,
		angle = tonumber(npc.viewAngle), back = not npc.__dsMaim, at = npc.__dsMaim and PRONE or FALLEN,
		left = feign and math.huge or seconds or c.delayMin + (c.delayMax - c.delayMin) * downed.random(),
		kind = seed < 0.5 and 1 or 2, fall = feign and downed.FALL or 0 }
	-- déjà allongé (plongeon, faux pas) : ni redressé, ni retourné. Tête devant lui, il regarde
	-- désormais à l'opposé, et le corps couché garde la tête du même côté.
	if flat then
		st.fall = downed.FALL
		if not flat.back and st.back and st.angle then
			st.angle = (st.angle + 180) % 360
			try(npc, 'setTargetViewAngleOverride', st.angle)
			try(npc, 'setViewAngle', st.angle)
		end
	end
	if not feign then st.total = st.left end
	install(npc)
	down[npc], npc.__dsDown = st, st
	if pushed then downed.push(npc, pushed[1], pushed[2]) end
	-- sorti du cadre d'une fenêtre : il y glisse depuis là où il a été touché, sans sauter
	if fromX and atX and (fromX ~= atX or fromY ~= atY) then
		local slide = st.slide
		st.slide = { t = 0, x = fromX, y = fromY, tx = slide and slide.tx or atX, ty = slide and slide.ty or atY }
		st.x, st.y = fromX, fromY
		try(npc, 'setPos', fromX, fromY)
	end
	hits[npc], shaken[npc] = nil, nil
	zombie_anim.release(npc) -- ni élan, ni bond, ni sonnerie
	calm(npc)
	npc.meleeQueue = false
	try(npc, 'cancelMeleeAttack')
	wrapDraw(npc)
	try(npc, 'setUpdated', true)
	-- à l'image suivante : la chute peut venir d'un impact, pendant le calcul physique
	st.splash = not feign or nil
	return true
end

--- Jeté en arrière pendant sa chute : le corps glisse jusqu'à (tx, ty), sans traverser un mur.
function downed.push(npc, tx, ty)
	local st = down[npc]
	local x, y = try(npc, 'getCenter')
	if not (st and x and zombie_anim.clearLine(x, y, tx, ty)) then return false end
	st.x, st.y = x, y
	st.slide = { t = 0, x = x, y = y, tx = tx, ty = ty }
	return true
end

--- Quelques éclaboussures sous ce zombie, de son sang (controller:createZombieBlood).
function downed.splash(npc, count)
	for _ = 1, count or 0 do
		try(npc, 'createBlood', zombie_types.bloodTypeID,
			(downed.random() - 0.5) * 14, (downed.random() - 0.5) * 14)
	end
end

--- Le joueur l'achève avec le geste du jeu (scripts/stomp.lua) : il reste couché jusqu'au
-- bout, et le coup final (die sans animation) donne le sursaut.
function downed.hold(npc, player)
	local st = downed.isDown(npc) and down[npc]
	if not st then return false end
	st.finisher, st.blow, st.jolt, st.rising, st.splash = player, 'melee', 0, nil, nil
	st.struck = nil
	st.left = max(st.left, 1)
	return true
end

--- Geste interrompu : le jeu l'avait figé et lui avait retiré les jambes.
function downed.letGo(npc)
	local st = down[npc]
	if not (st and st.finisher) then return end
	st.finisher, st.blow, st.jolt = nil, nil, nil
	try(npc, 'makeDynamic')
	local avatar = npc.avatar
	if type(avatar) == 'table' and avatar.setSectionState and playerAvatar and playerAvatar.SECTIONS then
		pcall(avatar.setSectionState, avatar, playerAvatar.SECTIONS.LEGS, true)
	end
end

local function held(npc, st)
	local state = st.finisher.state
	return type(state) == 'table' and state.id == 'player_finishing_enemy_off' and state.target == npc
end

--- Un corps assommé par le jeu (scripts/rising.lua) vient d'être achevé sans passer par
-- guardDeath : le jeu ne joue alors aucune animation, il reçoit le même sursaut et la même pose.
function downed.corpse(npc)
	if not (cfg() and cfg().enabled) or down[npc] or npc._isValid == false
		or not zombie_anim.quadOf(npc.animVar or '', 'pose_dive_1') then return false end
	rest(npc, { back = not npc.__dsMaim, at = npc.__dsMaim and PRONE or FALLEN, jolt = true })
	return true
end

--- Le zombie à terre commence à se relever (faux mort dérangé, ou temps écoulé).
function downed.wake(npc)
	local st = downed.isDown(npc) and down[npc]
	if not st or st.rising then return false end
	st.rising, st.left = cfg().getUp, 0
	local ok, audio = pcall(require, 'scripts/audio_director')
	if ok and audio.playAt then pcall(audio.playAt, cfg().wakeSound, npc) end
	return true
end

local function stand(npc, st)
	down[npc], npc.__dsDown = nil, nil
	scale(npc, 1)
	local full = tonumber(npc.maxHealth) or tonumber(try(npc, 'getMaxHealth')) or 70
	if not st.feign then
		npc.health = max(tonumber(npc.health) or 1, floor(full * cfg().riseHealth + 0.5))
	end
	try(npc, 'setTargetViewAngleOverride', nil)
	try(npc, 'setUpdated', true)
	-- blessé à terre : une balle de moins pour l'effondrer à nouveau
	if not st.feign and st.hits > 0 then hits[npc] = max(0, cfg().hits - 1) end
	local z = entryOf(npc)
	if not z then return end
	z.health, z.feign = npc.health, nil
	if owner.wakeZombie then pcall(owner.wakeZombie, owner, z, nil, 'releve') end
	if owner.reassertDirectChase then pcall(owner.reassertDirectChase, owner, z, nil, nil, true) end
end

--- Rend le zombie au jeu sans le relever (scripts/rising.lua le couche à sa façon).
function downed.release(npc)
	if not down[npc] then return end
	down[npc], npc.__dsDown = nil, nil
	scale(npc, 1)
	try(npc, 'setTargetViewAngleOverride', nil)
end

--- Recul de la première balle : l'attaque tombe et il est sonné un pas plus loin.
local function stagger(npc)
	local x, y = try(npc, 'getCenter')
	-- assis ou en train de se lever de son siège : le jeu tient sa place, et l'y ramènerait d'un coup
	if not x or npc.bodyStatic then return end
	zombie_anim.release(npc)
	npc.meleeQueue = false
	try(npc, 'cancelMeleeAttack')
	local tx, ty = x, y
	local px, py
	if owner.getPlayerPos then px, py = owner:getPlayerPos() end
	if px then
		local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
		if d > 1 then
			local reach = cfg().knockback * require('scripts/recoil').weightOf(entryOf(npc))
			local nx, ny = x + (x - px) / d * reach, y + (y - py) / d * reach
			-- jamais dans un mur : un corps de marge au-delà
			if zombie_anim.clearLine(x, y, nx + (x - px) / d * 10, ny + (y - py) / d * 10) then
				tx, ty = nx, ny
			end
		end
	end
	-- il y glisse (scripts/pace.lua) au lieu d'y apparaître
	local pace = require('scripts/pace')
	if not pace.slide(npc, tx, ty, cfg().stagger - (config.pace and config.pace.slide or 0)) then
		zombie_anim.stun(npc, cfg().stagger, tx, ty)
	end
end

--- Ni égorgement ni prise dans le dos : ces gestes montrent un zombie debout.
local function guardState(npc)
	local state = try(npc, 'getState')
	if type(state) ~= 'table' or rawget(state, '__dsDownBack') then return end
	state.__dsDownBack = true
	local original = state.canReceiveBackAttack
	state.canReceiveBackAttack = function(self, ...)
		if down[npc] then return false end
		return original and original(self, ...)
	end
end

--- Le joueur est-il assez près, et à découvert, pour tirer un faux mort de là ?
local function disturbed(npc, st, x, y)
	if not owner.getPlayerPos or owner.sheltered then return false end
	local px, py = owner:getPlayerPos()
	if not px then return false end
	st.wakeAt = st.wakeAt or cfg().wakeMin + (cfg().wakeMax - cfg().wakeMin) * downed.random()
	return (x - px) ^ 2 + (y - py) ^ 2 <= st.wakeAt ^ 2 and zombie_anim.clearLine(x, y, px, py)
end

--- Une image d'un zombie à terre. @return false s'il n'est plus à suivre
local function advance(npc, st, dt)
	if isGone(npc) then -- mort : le sursaut, puis le corps reste couché, inerte (wrapDraw)
		if st.blow and st.jolt ~= false and npc._isValid ~= false then
			local before = joltStep(st.jolt or 0)
			st.jolt = (st.jolt or 0) + dt
			local step = joltStep(st.jolt)
			if not step then st.jolt = false end
			scale(npc, 1)
			-- un mort n'est plus redessiné par le jeu à coup sûr : on le fait à chaque temps
			try(npc, 'setUpdated', true)
			if step ~= before or not st.shown then st.shown = true try(npc, 'draw') end
			if step then return true end
		end
		if not st.stilled then
			st.stilled = true
			scale(npc, 1)
			try(npc, 'setUpdated', true)
		end
		return false
	end
	if npc.unconscious == true then -- assommé par le jeu malgré tout : il est à lui
		down[npc], npc.__dsDown = nil, nil
		scale(npc, 1)
		return false
	end
	guardState(npc)
	local state = try(npc, 'getState')
	if type(state) == 'table' then
		local who = getPlayerActor and getPlayerActor() or nil
		-- en feu : son état ne s'écoule pas à terre, il meurt brûlé ici
		if state.id == 'goon_burning' then
			st.blow = nil
			try(npc, 'die', state.attacker or who, state.inflictor)
			return true
		elseif KILLED_BY[state.id] then
			st.blow = 'melee'
			try(npc, 'die', who, nil, true)
			return true
		end
	end
	if st.finisher and not held(npc, st) then downed.letGo(npc) end
	if st.splash then
		st.splash = nil
		downed.splash(npc, cfg().fallSplats)
	end
	if st.wound then
		downed.splash(npc, st.wound)
		st.wound = nil
	end
	if st.struck then
		st.struck = st.struck + dt
		if not joltStep(st.struck) then st.struck = nil end
	end
	local x, y = try(npc, 'getCenter')
	if x then
		if st.slide then
			local slide = st.slide
			slide.t = slide.t + dt
			local p = min(1, slide.t / (config.pace and config.pace.slide or 0.2))
			local eased = 1 - (1 - p) * (1 - p)
			st.x, st.y = slide.x + (slide.tx - slide.x) * eased, slide.y + (slide.ty - slide.y) * eased
			if p >= 1 then st.slide = nil end
		end
		st.x, st.y = st.x or x, st.y or y
		try(npc, 'setPos', st.x, st.y)
		try(npc, 'setVelocity', 0, 0)
	end
	if st.angle then
		try(npc, 'setTargetViewAngleOverride', st.angle)
		try(npc, 'forceViewAngle')
	end
	if st.finisher then
		scale(npc, 1) -- le joueur l'achève : ni relevé ni décompte
	elseif st.rising then
		st.rising = st.rising - dt
		scale(npc, 1)
		if st.rising <= 0 then stand(npc, st) return false end
	else
		st.left = st.left - dt
		local c = cfg()
		local soon = st.left <= c.warning
		-- la chute d'abord ; puis seule la tête remue (images pose_down), plus vite quand il va se
		-- relever ; le faux mort, lentement. Le corps, lui, ne bouge pas d'un pixel : ni
		-- respiration (échelle) ni tremblement (rotation).
		st.fall = min(downed.FALL, (st.fall or downed.FALL) + dt)
		st.pace = soon and 11 or (st.feign and 2.5 or 6)
		scale(npc, 1)
		if soon and not st.groaned then
			st.groaned = true
			local ok, audio = pcall(require, 'scripts/audio_director')
			if ok and audio.playAt then pcall(audio.playAt, c.wakeSound, npc, 0.6) end
		end
		if st.left <= 0 or st.feign and x and disturbed(npc, st, x, y) then downed.wake(npc) end
	end
	try(npc, 'setUpdated', true)
	return true
end

--- Le cadran au sol de chaque zombie à terre : le temps qu'il reste pour l'achever. Il
-- s'efface d'abord, puis vire au rouge et clignote quand il va se relever. Les faux morts
-- n'en ont pas : ils doivent passer pour des cadavres.
function downed.drawTimers(g)
	local c = cfg()
	if not c or c.timerRing == false then return end
	for npc, st in pairs(down) do
		if not st.feign and not st.stilled and not isGone(npc) and st.total then
			local x, y = try(npc, 'getCenter')
			if x then
				local left = st.rising and 0 or max(0, st.left / st.total)
				local soon = st.rising or st.left <= c.warning
				g.setColor(6, 8, 6, 150)
				pixel_ring.draw(g, x, y, 15, 1, 2, nil, 0.8)
				if soon then
					g.setColor(226, 54, 40, floor(clock * 8) % 2 == 0 and 255 or 120)
					pixel_ring.draw(g, x, y, 15, st.rising and 1 or left, 2, nil, 0.8)
				else
					g.setColor(214, 208, 180, 170)
					pixel_ring.draw(g, x, y, 15, left, 2, nil, 0.8)
				end
			end
		end
	end
	g.setColor(255, 255, 255, 255)
end

local timers = nil

local function attachTimers()
	if not (priorityRenderer and priorityRenderer.add) then return end
	if not timers then
		timers = { draw = function()
			local ok, err = pcall(downed.drawTimers, love.graphics)
			if not ok then dlog(err) end
		end }
	end
	local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	pcall(priorityRenderer.add, priorityRenderer, timers, base - 0.46) -- sans effet s'il y est
end

--- Une image de jeu. @param who le contrôleur ; dt = 0 (pause) ne change rien.
function downed.update(who, dt)
	owner = who
	if not (cfg() and cfg().enabled) or not dt or dt <= 0 then return end
	clock = clock + dt
	for _, z in ipairs(who.zombies or {}) do
		if z.actor then install(z.actor) end
	end
	for npc in pairs(shaken) do
		shaken[npc] = nil
		if not isGone(npc) and not down[npc] then
			local ok, err = pcall(stagger, npc)
			if not ok then dlog(err) end
		end
	end
	local list = {}
	for npc, st in pairs(down) do
		if not st.stilled then list[#list + 1] = npc end
	end
	if #list > 0 then attachTimers() end
	for _, npc in ipairs(list) do
		local st = down[npc]
		local ok, err = pcall(advance, npc, st, dt)
		if not ok then
			dlog(err)
			down[npc], npc.__dsDown = nil, nil
		end
	end
end

--- Fin de partie : personne ne reste couché, les enveloppes laissent tout passer.
function downed.reset()
	if timers and priorityRenderer and priorityRenderer.remove then
		pcall(priorityRenderer.remove, priorityRenderer, timers)
	end
	timers = nil
	for npc in pairs(down) do
		npc.__dsDown = nil
		scale(npc, 1)
	end
	-- Recouverte par une autre (maim.lua), elle reste dessous et laisse tout passer.
	for npc, entry in pairs(drawn) do
		local avatar = npc.avatar
		if type(avatar) == 'table' and rawget(avatar, 'advanceAnimations') == entry.wrapper then
			rawset(avatar, 'advanceAnimations', entry.own)
			drawn[npc] = nil
		end
	end
	down = setmetatable({}, { __mode = 'k' })
	hits = setmetatable({}, { __mode = 'k' })
	shaken = setmetatable({}, { __mode = 'k' })
	owner, clock = nil, 0
end

--- fn(npc, st) pour chaque corps couché, mort à terre compris (scripts/downed_fungus.lua).
function downed.each(fn)
	for npc, st in pairs(down) do fn(npc, st) end
end

--- Essais.
function downed.stateOf(npc) return down[npc] end

return downed
