-- DEAD SIGNAL — démembrements et rampants (tous les modes zombie, boss exclus).
--
-- RÈGLE (réglages : config.maim)
--   - un coup MORTEL peut emporter la tête, un bras ou les jambes du cadavre ;
--   - un coup qui BLESSE peut arracher un bras ou les jambes : le zombie continue, moins
--     fort sans bras (dégâts x0,65 avec un bras, x0,4 sans aucun), rampant et lent sans
--     jambes. La tête ne part que d'un coup mortel : sans tête, il est mort ;
--   - la chance dépend de l'arme : katana, fusil à pompe (par plomb), Minigun (par balle),
--     explosion ; une autre arme à feu ne coupe qu'au coup très lourd ;
--   - quelques zombies classiques naissent rampants ;
--   - bras : classiques, sprinteurs, tanks. Jambes : classiques et sprinteurs. Tête : tous.
--
-- LE DESSIN : playerAvatar:advanceAnimations est enveloppée sur le zombie amputé, et
-- chaque image du jeu (marche, coup, chute, mort, égorgement, corps resté à terre) est
-- échangée le temps de l'appel contre une image de sa planche (zombie_painter.lua :
-- pose_crawl, pose_maim, pose_stump). L'image du jeu est rendue aussitôt.
--
-- CE QUI EST EMPÊCHÉ plutôt que redessiné : un rampant ne trébuche pas, n'est pas assommé
-- (il meurt) et ne se laisse pas égorger ; un cadavre amputé ne se porte pas.
--
-- SAUVEGARDE : l'état est noté dans la sauvegarde du zombie (dsMaim), clé que le jeu
-- ignore sans le mod. Les membres au sol ne sont pas sauvegardés.
local maim = {}

local world_layer = require('scripts/world_layer')
local config = require('scripts/config')
local view_cull = require('scripts/view_cull')
local log = require('scripts/log')
local zombie_anim = require('scripts/zombie_anim')
local settings = require('scripts/settings')
local near_zombies = require('scripts/near_zombies')

local floor, max, random = math.floor, math.max, math.random

local sheets = {}                                  -- [animVar] = { nom = { quad, w, h } }
local maimed = setmetatable({}, { __mode = 'k' })  -- [npc] = st
local entries = setmetatable({}, { __mode = 'k' }) -- [npc] = sa fiche dans la horde, à jour
local limbs, nextLimb = {}, 1
local shards, nextShard = {}, 1                    -- éclats d'une tête
local sprays = {}                                  -- giclées vertes en cours
local world, bloodLeft, clock = nil, 0, 0
local quadSource, rng = nil, random
local renderObject

local NAMES = {}
for i = 1, 10 do NAMES[#NAMES + 1] = 'pose_crawl_' .. i end
for i = 1, 28 do NAMES[#NAMES + 1] = 'pose_maim_' .. i end
NAMES[#NAMES + 1] = 'pose_stump_1'
for i = 1, 3 do NAMES[#NAMES + 1] = 'pose_limb_' .. i end

local function dlog(msg) log.write('[DS] amputation : ' .. tostring(msg)) end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function cfg() return config.maim end

local function sheetOf(variant)
	if type(variant) ~= 'string' then return nil end
	local sheet = sheets[variant]
	if sheet then return sheet end
	local quads = quadSource or (quadLoader and quadLoader.allQuads)
	if not quads then return nil end
	sheet = {}
	for _, name in ipairs(NAMES) do
		local quad = quads[variant .. '_' .. name]
		if not (quad and quad.quad) then return nil end
		sheet[name] = { quad = quad.quad, texture = quad.texture,
			w = tonumber(quad.w), h = tonumber(quad.h) }
	end
	sheets[variant] = sheet
	return sheet
end

-- ---------------------------------------------------------------------------
-- Règle (pure)
-- ---------------------------------------------------------------------------

--- État après la perte d'une partie ('head', 'arm', 'legs'), ou nil si rien ne change.
function maim.combine(state, part)
	if part == 'head' then return state ~= 'crawl' and state ~= 'head' and 'head' or nil end
	if state == 'crawl' or state == 'head' then return nil end
	if part == 'legs' then return state == nil and 'crawl' or nil end
	if state == nil then return rng() < 0.5 and 'armL' or 'armR' end
	if state == 'armL' or state == 'armR' then return 'arms' end
	return nil
end

--- Arme du coup : 'blast', 'blade', 'shotgun', 'minigun', 'gun', ou nil (rien ne se coupe).
-- Le katana du mod « Katana » frappe en dégâts BULLET (meleeDamageType) : on le reconnaît à
-- l'arme en main et à l'absence de projectile, actor:onHitMelee (src 1937) n'en passant aucun
-- à takeDamage, au contraire d'une balle (onHitBullet : l'arme du tir en quatrième).
function maim.kindOf(damageType, attacker, inflictor)
	local types = actor and actor.DAMAGE_TYPE or {}
	if damageType ~= nil and damageType == types.EXPLOSION then return 'blast' end
	local weapon = try(attacker, 'getWeapon')
	local id = weapon and weapon.id
	if damageType ~= nil and (damageType == types.MELEE or damageType == types.LETHAL) then
		return id == cfg().bladeID and 'blade' or nil
	end
	if id == cfg().bladeID and inflictor == nil and damageType == types.BULLET then return 'blade' end
	if damageType == nil or damageType ~= types.BULLET then return nil end
	if weapon and (weapon.dsMG or id == 'minigun') then return 'minigun' end
	if weapon and (tonumber(try(weapon, 'getShotCount')) or 1) > 1 then return 'shotgun' end
	return 'gun'
end

--- Partie perdue sur ce coup, ou nil.
function maim.roll(kind, lethal, ratio, category)
	local table_ = cfg()[lethal and 'lethal' or 'wounded']
	local chances = table_ and table_[kind]
	if not chances or (kind == 'gun' and not lethal and ratio < cfg().heavy) then return nil end
	local r, sum, gore = rng(), 0, settings.scale('amputations') -- réglage « Gore »
	if kind == 'blade' then gore = gore * require('scripts/katana').edge() end -- lame ébréchée
	for _, part in ipairs({ 'head', 'arm', 'legs' }) do
		sum = sum + (chances[part] or 0) * gore
		if r < sum then
			if part == 'arm' and not cfg().arms[category] then return nil end
			if part == 'legs' and not cfg().legs[category] then return nil end
			return part
		end
	end
	return nil
end

function maim.damageFactor(npc)
	local state = npc and npc.__dsMaim
	if state == 'armL' or state == 'armR' then return cfg().oneArm end
	if state == 'arms' then return cfg().noArm end
	return 1
end

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------

local kinds = setmetatable({}, { __mode = 'k' })

local function kindOf(anim)
	local images = anim and anim.images
	if not images then return nil end
	local kind = kinds[images]
	if kind == nil then
		local name = tostring(images.baseSpriteName)
		local function has(word) return name:find(word, 1, true) ~= nil end
		kind = has('legs') and 'legs' or has('sit') and 'idle' or has('death') and 'death'
			or has('dead') and 'death' or has('receive_kill') and 'death'
			or has('knockdown') and 'down' or has('consciousness') and 'down'
			or has('unconscious') and 'down' or has('choke') and 'down'
			or has('walk') and 'walk' or has('run') and 'walk' or has('melee') and 'melee' or 'idle'
		kinds[images] = kind
	end
	return kind
end

--- Nom de l'image à la place de celle du jeu (torse).
function maim.poseName(state, kind, index, count, t)
	if state == 'head' then return 'pose_maim_28' end
	local beat = floor((index - 1) * 4 / max(1, count)) % 4 + 1
	local breath = floor(t * 1.2) % 2
	local strike = index <= count / 2 and 0 or 1
	if state == 'crawl' then
		local n = kind == 'walk' and beat or kind == 'melee' and 7 + strike
			or kind == 'death' and (index <= 3 and count > 3 and 10 or 9) or kind == 'down' and 5 or 5 + breath
		return 'pose_crawl_' .. n
	end
	local offset = state == 'armL' and 0 or state == 'armR' and 9 or 18
	local n = kind == 'walk' and beat or kind == 'melee' and 7 + strike
		or (kind == 'death' or kind == 'down') and 9 or 5 + breath
	return 'pose_maim_' .. (offset + n)
end

local function wrapDraw(npc, st)
	local avatar = npc.avatar
	if type(avatar) ~= 'table' or type(avatar.advanceAnimations) ~= 'function' then return end
	if st.wrapper and avatar.advanceAnimations == st.wrapper then return end
	local original = avatar.advanceAnimations
	st.own = rawget(avatar, 'advanceAnimations')
	local saved = {}
	st.wrapper = function(self, x, y, rot, anims, section, reverse)
		local state = npc.__dsMaim
		local sheet = state and sheetOf(npc.animVar or st.animVar)
		if not sheet or not anims then return original(self, x, y, rot, anims, section, reverse) end
		local n = 0
		-- l'élan et la détente avant le coup (scripts/zombie_anim.lua) : ses images d'attaque
		local za = zombie_anim.stateOf(npc)
		local blow = za and (za.windup and 1 or (za.swipe or za.leap or za.down) and 14)
		for i, anim in ipairs(anims) do
			local kind = kindOf(anim)
			local name
			if kind == 'legs' then
				if state == 'crawl' or state == 'head' then name = 'pose_stump_1' end
			elseif kind then
				if i == 1 and blow and kind ~= 'death' and kind ~= 'down' then
					name = maim.poseName(state, 'melee', blow, 14, clock)
				elseif i == 1 then
					name = maim.poseName(state, kind, anim.curRenderFrame or 1, anim.frameAmount or 1, clock)
				elseif state == 'crawl' or state == 'head' then name = 'pose_stump_1' end
			end
			local pose = name and sheet[name]
			if pose then
				zombie_anim.settle(anim)
				n = n + 1
				local s = saved[n] or {}
				saved[n] = s
				s[1], s[2], s[3], s[4] = anim, anim.curFrame, anim.origOffX, anim.origOffY
				anim.curFrame, anim.origOffX, anim.origOffY = pose.quad, pose.w / 2, pose.h / 2
			end
		end
		local ok, err = pcall(original, self, x, y, rot, anims, section, reverse)
		for i = n, 1, -1 do
			local s = saved[i]
			s[1].curFrame, s[1].origOffX, s[1].origOffY = s[2], s[3], s[4]
		end
		if not ok then dlog('dessin : ' .. tostring(err)) end
	end
	avatar.advanceAnimations = st.wrapper
end

--- Un cadavre amputé ne se porte pas, ne s'achève pas : ces gestes montrent un corps entier.
local function lockCorpse(npc)
	if npc.__dsInteractions == nil then npc.__dsInteractions = { rawget(npc, 'interactionList') } end
	npc.interactionList = {}
end

--- Donne à ce zombie l'état 'armL', 'armR', 'arms', 'crawl' ou 'head'.
-- @return false si sa planche n'a pas les images (teinte de repli) : rien ne change
function maim.apply(npc, state)
	local sheet = sheetOf(npc.animVar)
	if not sheet then return false end
	-- étendu, il garde la tête du même côté (sans tête, il a son image : downed.poseName)
	if npc.__dsMaim == nil and state ~= 'head' then require('scripts/downed').loseLimb(npc) end
	npc.__dsMaim = state
	local st = maimed[npc]
	if not st then
		st = { trail = state == 'crawl' and cfg().trailPools or cfg().armTrail or 0 }
		maimed[npc] = st
	end
	st.animVar = npc.animVar
	zombie_anim.drop(npc)
	wrapDraw(npc, st)
	if npc.dead == true then lockCorpse(npc) end
	try(npc, 'setUpdated', true)
	return true
end

-- ---------------------------------------------------------------------------
-- Membres au sol et sang
-- ---------------------------------------------------------------------------

--- trail : une traînée plutôt qu'une flaque (types du mod, sang vert enregistré).
local function bleed(npc, dx, dy, trail)
	if bloodLeft <= 0 then return end
	bloodLeft = bloodLeft - 1
	local green = trail and require('scripts/zombie_types').bloodRegistered
	try(npc, 'createBlood', green and 'ds_green_trail' or 'death_1_blood', dx or 0, dy or 0)
end

local SPRAY_LIFE = 0.45
-- vert franc : lisible de jour comme aux lunettes
local SPRAY_COLORS = { { 70, 136, 30 }, { 124, 196, 50 }, { 40, 86, 22 } }

--- Une giclée depuis (x, y) vers angle ; delay : départ différé (le moignon pulse).
local function spray(x, y, angle, delay, count)
	local drops = {}
	for i = 1, count do
		local a = angle + (random() - 0.5) * 1.5
		local reach = 8 + random() * 24
		drops[i] = { math.cos(a) * reach, math.sin(a) * reach, 1.2 + random() * 1.6,
			SPRAY_COLORS[(i % 3) + 1] }
	end
	if #sprays >= (cfg().maxSprays or 12) then table.remove(sprays, 1) end
	sprays[#sprays + 1] = { x = x, y = y, angle = angle, born = clock + (delay or 0), drops = drops }
end

--- La gerbe peinte (ds_hitbig_green_1..6, tournée vers angle), puis des gouttes en larmes :
-- la tête devant, la queue vers la plaie.
local function drawSpray(g, s, p)
	local quads = quadSource or (quadLoader and quadLoader.allQuads)
	local frame = quads and quads['ds_hitbig_green_' .. (floor(p * 6) + 1)]
	if frame and frame.quad then
		local w, h = tonumber(frame.w) or 60, tonumber(frame.h) or 60
		g.setColor(255, 255, 255, 255)
		-- peinte vers le bas, la plaie à 30 % du haut
		g.draw(frame.texture, frame.quad, s.x, s.y, s.angle - math.pi / 2, 1, 1, w / 2, h * 0.3)
	end
	local e, tail = 1 - (1 - p) * (1 - p), (1 - p) * 0.45
	for _, drop in ipairs(s.drops) do
		local c, size = drop[4], drop[3] * (1 - p * 0.5)
		local hx, hy = s.x + drop[1] * e, s.y + drop[2] * e
		local length = math.sqrt(drop[1] ^ 2 + drop[2] ^ 2)
		local ux, uy = drop[1] / length, drop[2] / length
		local back = length * e * tail
		g.setColor(c[1], c[2], c[3], 255 * (1 - p * p))
		g.polygon('fill', hx - ux * back, hy - uy * back, hx - uy * size, hy + ux * size,
			hx + ux * size * 1.3, hy + uy * size * 1.3, hx + uy * size, hy - ux * size)
	end
end

local function ease(p) return 1 - (1 - p) * (1 - p) end

local function drawPiece(g, piece)
	local p = math.min(1, max(0, clock - piece.born) / (cfg().flight or 0.3))
	local e = ease(p)
	local x, y = piece.x - piece.dx * (1 - e), piece.y - piece.dy * (1 - e)
	-- il tombe : à peine soulevé, à peine tourné, puis plus rien ne bouge
	g.draw(piece.pose.texture, piece.pose.quad, x, y - 4 * math.sin(p * math.pi),
		piece.rot + piece.spin * (1 - e), 1, 1, piece.pose.w / 2, piece.pose.h / 2)
end

local function landed(piece) return clock - piece.born >= (cfg().flight or 0.3) end

--- part : 'floor' (morceaux retombés), 'air' (en vol et giclées), nil : tout.
local function drawLimbs(part)
	local g = love.graphics
	g.setColor(255, 255, 255, 255)
	-- les morceaux restent au sol toute la partie : ceux de l'écran seulement
	local x0, y0, x1, y1 = view_cull.rect(96)
	for _, limb in pairs(limbs) do
		if (not part or landed(limb) == (part == 'floor')) and limb.x > x0 and limb.x < x1 and limb.y > y0
			and limb.y < y1 then drawPiece(g, limb) end
	end
	for _, shard in pairs(shards) do
		if (not part or landed(shard) == (part == 'floor')) and shard.x > x0 and shard.x < x1 and shard.y > y0
			and shard.y < y1 then drawPiece(g, shard) end
	end
	for i = part == 'floor' and 0 or #sprays, 1, -1 do
		local s = sprays[i]
		local p = (clock - s.born) / SPRAY_LIFE
		if p >= 1 then
			table.remove(sprays, i)
		elseif p >= 0 then
			drawSpray(g, s, p)
		end
	end
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

local floorObject

local function attachRender()
	if not (priorityRenderer and priorityRenderer.add) then return end
	local function painter(part)
		local object = {}
		object.draw = function()
			if object.failed then return end
			local ok, err = pcall(drawLimbs, part)
			if not ok then
				object.failed = true
				dlog('membres : ' .. tostring(err))
			end
		end
		return object
	end
	renderObject = renderObject or painter('air')
	floorObject = floorObject or painter('floor')
	local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	pcall(priorityRenderer.add, priorityRenderer, renderObject, base - 0.45) -- sans effet s'il y est déjà
	pcall(priorityRenderer.add, priorityRenderer, floorObject, world_layer.BODY)
end

--- Un morceau qui tombe de (x, y) à (x + dx, y + dy), en pivotant d'un quart de radian ou deux.
local function piece(pose, x, y, dx, dy)
	return { pose = pose, x = x + dx, y = y + dy, dx = dx, dy = dy,
		rot = rng() * math.pi * 2, spin = (rng() < 0.5 and -1 or 1) * (0.3 + rng() * 0.3), born = clock }
end

--- Éclats d'une tête : les débris du mod (ds_explosion), s'ils sont chargés.
local function shatter(x, y)
	local quads = quadSource or (quadLoader and quadLoader.allQuads)
	if not quads then return end
	for i = 1, 4 do
		local quad = quads['ds_gib_' .. i]
		if quad and quad.quad then
			local angle, reach = i * math.pi / 2 + random(), 10 + random() * 12
			shards[nextShard] = piece({ quad = quad.quad, texture = quad.texture,
				w = tonumber(quad.w) or 14, h = tonumber(quad.h) or 14 },
				x, y, math.cos(angle) * reach, math.sin(angle) * reach)
			nextShard = nextShard % (cfg().maxShards or 40) + 1
		end
	end
end

local function sever(npc, part)
	local sheet = sheetOf(npc.animVar)
	local x, y = try(npc, 'getCenter')
	if not (sheet and x) then return end
	local angle, reach = rng() * math.pi * 2, 16 + rng() * 10 -- près du corps
	local dx, dy = math.cos(angle) * reach, math.sin(angle) * reach
	local mode = require('scripts/global_mode')
	if mode.isWalkable and select(2, pcall(mode.isWalkable, x + dx, y + dy)) == false then dx, dy = 0, 0 end
	limbs[nextLimb] = piece(sheet['pose_limb_' .. (part == 'arm' and 1 or part == 'legs' and 2 or 3)],
		x, y, dx, dy)
	nextLimb = nextLimb % cfg().maxLimbs + 1
	-- une gerbe, puis le moignon pulse deux fois : jamais deux giclées à la fois
	spray(x, y, angle, 0, 16)
	for i = 1, 2 do spray(x, y, angle + (random() - 0.5) * 0.6, i * 0.5, 6) end
	if part == 'head' then shatter(x, y) end
	attachRender()
	bleed(npc)                          -- sous le moignon
	bleed(npc, dx, dy)                  -- là où le morceau retombe
end

-- ---------------------------------------------------------------------------
-- Coups, effets sur le jeu, sauvegarde
-- ---------------------------------------------------------------------------

local function struck(owner, z, npc, before, amount, damageType, attacker, inflictor)
	if z.boss or npc.__dsBoss or z.fallen then return end
	if (tonumber(before) or 1) <= 0 or (tonumber(amount) or 0) <= 0 then return end
	local lethal = npc.dead == true or npc.IN_DEATH_QUEUE == true or npc.unconscious == true
		or (tonumber(npc.health) or 1) <= 0
	local kind = maim.kindOf(damageType, attacker, inflictor)
	if kind then
		local full = tonumber(npc.maxHealth) or tonumber(try(npc, 'getMaxHealth')) or 70
		local part = maim.roll(kind, lethal, amount / max(1, full), z.category)
		local state = part and maim.combine(npc.__dsMaim, part)
		if state and maim.apply(npc, state) then sever(npc, part) end
	end
	-- un Lanceur tué pendant que son bras manque (il l'a jeté) reste manchot à terre
	local za = lethal and not npc.__dsMaim and zombie_anim.stateOf(npc)
	if za and za.arm then maim.apply(npc, 'armR') end
	if lethal and npc.__dsMaim then lockCorpse(npc) end
end

local function wrapSave(npc)
	local save = npc.save
	if type(save) ~= 'function' then return end
	npc.save = function(self, ...)
		local data = save(self, ...)
		if type(data) == 'table' then
			data.dsMaim, data.dsMaimBorn = self.__dsMaim, self.__dsMaimBorn
		end
		return data
	end
end

local function hook(owner, npc)
	npc.__dsMaimHooked = true
	wrapSave(npc)
	require('scripts/downed').guardDeath(npc) -- un rampant meurt sans pivoter
	local take = npc.takeDamage
	if type(take) ~= 'function' then return end
	npc.takeDamage = function(self, amount, damageType, attacker, inflictor, ...)
		local before = self.health
		local a, b = take(self, amount, damageType, attacker, inflictor, ...)
		-- appelé en plein calcul physique : jamais d'erreur vers le jeu
		local z = entries[self]
		local ok, err = true, nil
		if z then ok, err = pcall(struck, owner, z, self, before, amount, damageType, attacker, inflictor) end
		if not ok then dlog(err) end
		return a, b
	end
end

--- Un rampant ne trébuche pas, n'est pas assommé, ne se laisse pas égorger.
-- Les gestes du jeu reviennent si le zombie ne rampe plus (partie recommencée).
local function ground(npc, st)
	if not npc.__dsGrounded then
		npc.__dsGrounded = true
		for _, name in ipairs({ 'goToTripped', 'queueTripAttempt', 'knockUnconscious' }) do
			local original = npc[name]
			if type(original) == 'function' or name ~= 'knockUnconscious' then
				npc[name] = function(self, ...)
					if self.__dsMaim ~= 'crawl' then return original and original(self, ...) end
					if name ~= 'knockUnconscious' then return false end
					local attacker, inflictor = ...
					lockCorpse(self)
					return self:die(attacker, inflictor, true)
				end
			end
		end
	end
	local state = try(npc, 'getState')
	if type(state) == 'table' and not rawget(state, '__dsNoBack') then
		state.__dsNoBack = true
		local original = state.canReceiveBackAttack
		state.canReceiveBackAttack = function(self, ...)
			if npc.__dsMaim ~= 'crawl' then return original and original(self, ...) end
			return false
		end
	end
end

local function visit(owner, z, npc, dt)
	entries[npc] = z
	if not npc.__dsMaimHooked then hook(owner, npc) end
	if not npc.__dsMaimBorn then
		npc.__dsMaimBorn = true
		if not npc.__dsMaim and z.category == 'normal' and not z.boss and not z.fallen and not z.saved and not z.risen
			and rng() < cfg().born then
			maim.apply(npc, 'crawl')
		end
	end
	local state = npc.__dsMaim
	if not state then return end
	local st = maimed[npc]
	if not st then
		if not maim.apply(npc, state) then return end
		st = maimed[npc]
	end
	wrapDraw(npc, st)
	if state == 'crawl' then
		if not st.slow then
			st.slow = true
			npc.__dsPace = (npc.__dsPace or 1) * cfg().crawlSpeed
			local hunting = not (owner.isDormantZombie and owner:isDormantZombie(z))
			try(owner, 'setZombiePace', npc, z.category, z.wave, hunting)
		end
		ground(npc, st)
	end
	-- la traînée sous le moignon
	if (st.trail or 0) > 0 and npc.dead ~= true then
		local x, y = try(npc, 'getCenter')
		if x then
			if st.x and (x - st.x) ^ 2 + (y - st.y) ^ 2 > cfg().trailStep ^ 2 then
				st.trail, st.x, st.y = st.trail - 1, x, y
				bleed(npc, 0, 0, true)
			elseif not st.x then st.x, st.y = x, y end
		end
	end
	local factor = maim.damageFactor(npc)
	if factor < 1 and tonumber(npc.meleeDamage) then
		npc.__dsFullDamage = npc.__dsFullDamage or npc.meleeDamage
		npc.meleeDamage = max(1, floor(npc.__dsFullDamage * factor + 0.5))
	end
	try(npc, 'setUpdated', true)
end

--- Une image de jeu. owner : le contrôleur.
function maim.update(owner, dt)
	if not cfg() or not dt or dt <= 0 then return end
	if owner.currentWorldObj ~= world then
		world, limbs, nextLimb, bloodLeft = owner.currentWorldObj, {}, 1, cfg().bloodBudget
		shards, nextShard, sprays = {}, 1, {}
	end
	clock = clock + dt
	if next(limbs) or next(sprays) then attachRender() end
	for _, z in ipairs(near_zombies.list(owner)) do
		local npc = z.actor
		if npc then
			local ok, err = pcall(visit, owner, z, npc, dt)
			if not ok then dlog(err) end
		end
	end
end

--- Rend au jeu le chargement d'un ennemi : un amputé sauvegardé le reste, vivant ou mort.
-- La classe « goon » est celle sous laquelle les zombies sont écrits (zombie_types.lua).
function maim.install()
	local goon = actor and actor.registeredByID and actor.registeredByID.goon
	if not goon or rawget(goon, '__dsMaimLoad') or type(goon.load) ~= 'function' then return false end
	goon.__dsMaimLoad = true
	local load = goon.load
	goon.load = function(self, data, ...)
		local a, b = load(self, data, ...)
		if type(data) == 'table' and data.dsMaimBorn then
			self.__dsMaimBorn = true -- pas de second tirage
			-- c'est un zombie, même resté à terre et hors de la horde : son sang est vert
			pcall(require('scripts/zombie_types').greenBlood, self)
		end
		if type(data) == 'table' and data.dsMaim then
			self.__dsMaim, self.__dsMaimBorn = data.dsMaim, true
			local ok, err = pcall(function()
				wrapSave(self) -- un cadavre n'entre plus dans la horde : il se resauve ainsi
				local st = { trail = 0, animVar = self.animVar or data.animVar }
				maimed[self] = st
				wrapDraw(self, st)
				if self.dead or data.dead then lockCorpse(self) end
			end)
			if not ok then dlog('reprise : ' .. tostring(err)) end
		end
		return a, b
	end
	return true
end

--- Partie recommencée : le jeu reprend les mêmes ennemis, qui retrouvent leurs membres.
-- Un amputé repris d'une sauvegarde pendant le chargement n'est pas concerné (pas d'appel).
function maim.forget()
	local seen = {}
	for npc in pairs(entries) do seen[npc] = true end
	for npc in pairs(maimed) do seen[npc] = true end
	for npc in pairs(seen) do
		local st = maimed[npc]
		if st and st.slow and npc.__dsPace then npc.__dsPace = npc.__dsPace / cfg().crawlSpeed end
		if npc.__dsFullDamage then npc.meleeDamage = npc.__dsFullDamage end
		if npc.__dsInteractions then
			rawset(npc, 'interactionList', npc.__dsInteractions[1])
			npc.__dsInteractions = nil
		end
		npc.__dsMaim, npc.__dsMaimBorn = nil, nil
		maimed[npc], entries[npc] = nil, nil
	end
	limbs, nextLimb, shards, nextShard, sprays = {}, 1, {}, 1, {}
end

function maim.stateOf(npc) return maimed[npc] end
function maim.sprayCount() return #sprays end
function maim.limbCount()
	local n = 0
	for _ in pairs(limbs) do n = n + 1 end
	return n
end

--- Fin de partie. deps = { quads, rng } pour les essais.
function maim.reset(deps)
	if renderObject and priorityRenderer and priorityRenderer.remove then
		pcall(priorityRenderer.remove, priorityRenderer, renderObject)
		if floorObject then pcall(priorityRenderer.remove, priorityRenderer, floorObject) end
	end
	sheets, limbs, nextLimb, world, clock = {}, {}, 1, nil, 0
	shards, nextShard, sprays = {}, 1, {}
	bloodLeft = cfg() and cfg().bloodBudget or 0
	quadSource, rng = deps and deps.quads or nil, deps and deps.rng or random
end

return maim
