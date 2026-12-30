-- DEAD SIGNAL — animations des zombies : démarche boiteuse, réveil, élan avant le coup,
-- annonces des spéciaux, repos vivant, martelage des portes et festin sur un cadavre.
--
-- LES IMAGES sont les « poses » que zombie_painter.lua compose à la fin de chaque planche
-- (data.POSES : pose_gait, pose_drag, pose_wind, pose_tell, pose_idle,
-- pose_bang, pose_feast).
--
-- LE DESSIN : playerAvatar:advanceAnimations est enveloppée sur CHAQUE zombie. Le jeu
-- dessine son image ; si une pose s'applique, elle est redessinée par-dessus, à la même
-- place du spritebatch (curFrame et ancre changés le temps de l'appel). Seules la marche, la
-- course et le repos sont remplacés (le coup aussi : élan, détente, martelage d'une porte) :
-- mort, chute et autres gestes du jeu restent les siens.
--
-- Le martelage lit les coups de scripts/barricade.lua ; le festin lit les morts du décor et
-- ceux de la partie (scripts/trip.lua). Le martelage ne déplace que le dessin ; le mangeur, lui, est
-- approché du mort : le dessin reste centré sur l'acteur, qui est la cible des tirs.
--
-- LE GAMEPLAY n'est lu qu'à deux endroits près : le coup de mêlée (npc:performMelee) est
-- retardé de cfg.windup, le temps de lever les bras ; la cadence ne change pas. Les coups sur
-- les portes et les tourelles passent 'immediate' et ne sont pas retardés.
--
-- L'ÉLAN SE VOIT ET S'ENTEND : corps rejeté en arrière, bras ouverts puis levés, arc ambré au
-- sol du côté visé qui se referme, grognement ; puis la détente, avec la traînée des griffes.
-- Un amputé (scripts/maim.lua) s'arme aussi : ses images viennent de maim.lua.
--
-- Sans les
-- poses (planche non peinte), rien n'est enveloppé ni retardé : pas de coup sans annonce.
--
-- POUR AJOUTER UNE ANIMATION : 1. des images dans data.POSES et leur dessin dans
-- composePose / poseOf (zombie_painter.lua), puis relancer tools/zombie_sprites.py et
-- tools/apercu_animations.py ; 2. un temps ou un drapeau dans l'état `st`, posé par
-- zombie_anim.update ; 3. une branche dans zombie_anim.torsoPose (ou legsPose), qui rend le
-- nom de l'image. Les priorités se lisent de haut en bas dans torsoPose.
local zombie_anim = {}

local horde_ai = require('scripts/horde_ai')
local barricade = require('scripts/barricade')
local gaits = require('scripts/zombie_gaits') -- allure et poids de chaque type

zombie_anim.cfg = {
	windup = 0.5,       -- s de bras levés avant le coup (moins si la cadence est courte)
	bossWindup = 0.65,  -- un boss s'arme plus lentement
	minWindup = 0.3,    -- jamais moins : on ne le verrait pas
	swipe = 0.18,       -- s : la détente, griffes en avant
	impact = 0.06,      -- s entre la détente et le choc (dégâts et son du jeu)
	-- Bond des marcheurs et des sprinteurs : couloir au sol, visée figée, plongeon, puis à terre
	leap = 0.18,        -- s : le plongeon
	down = 0.4,         -- s au sol après le plongeon : la fenêtre pour le punir
	lungeMax = 56,      -- px parcourus au plus
	lungeStop = 16,     -- px : il s'arrête devant le joueur, sans le traverser
	lungeFrom = 36,     -- px : au-delà du coup au contact, il se jette…
	lungeRange = 72,    -- … jusqu'à cette distance
	-- quand bondir : une attaque parmi d'autres, réglages dans config.lunge
	lungeChance = 0.35, lungeRecharge = 6, lungeAtOnce = 2, lungeGap = 1.2, lungeRetry = 1.5,
	lane = 10,          -- px : demi-largeur du couloir dessiné
	hit = 14,           -- px de côté : au-delà, le joueur a esquivé
	arc = { 32, 19 },   -- px : rayon de l'arc au sol, du début à la fin de l'élan
	breathSway = 0.05,  -- rad : balancement au repos
	release = 0.3,      -- s : le Lanceur vient de lâcher son bras ou sa grappe
	sway = 0.14,        -- rad : roulis des épaules en marchant
	swayRate = 5.5,     -- rad/s
	lurch = 1.2,        -- px : embardée de côté
	offsetSpeed = 360,  -- px/s au plus : l'image du corps glisse d'une pose à l'autre
	bangImpact = 0.18,  -- s : bras abattus
	bangHold = 1.4,     -- s sans nouveau coup : il ne martèle plus
	bangBack = 4,       -- px : le corps se retire, bras armés
	bangLunge = 7,      -- px : puis part vers la porte à l'abattage
	bangGap = 16,       -- px gardés entre le centre du dessin et le panneau (demi-corps + battant)
	feastRange = 44,    -- px d'un mort : un zombie calme le dévore
	feastStep = 30,     -- px/s de cette approche
}

local PHI = 0.6180339887
local sin, cos, floor, max, min, pi = math.sin, math.cos, math.floor, math.max, math.min, math.pi

local states = setmetatable({}, { __mode = 'k' }) -- [npc] = st
local sheets = {}                                  -- [animVar] = { nom = { quad, w, h } }
local kinds = setmetatable({}, { __mode = 'k' })   -- [images] = 'walk' | 'run' | ... | false
local clock, frame, seq = 0, 0, 0
local decor, decorWorld = {}, nil                  -- morts du décor, rangés par cases
local CELL = 64
local quadSource                                   -- essais : remplace quadLoader.allQuads
local arcs                                         -- dessin des arcs au sol
local quietUntil = 0                               -- aucun coup avant cet instant (morsure)
local lastLunge = -math.huge                       -- dernier bond de la horde
zombie_anim.random = math.random                   -- essais : tirage imposé
do
	local ok, config = pcall(require, 'scripts/config')
	for k, v in pairs(ok and type(config) == 'table' and config.lunge or {}) do
		zombie_anim.cfg[k] = v
	end
end
local playerX, playerY                             -- dernière position connue du joueur

local GROWL = {
	normal = 'ds_external_snarl_normal', sprinter = 'ds_external_snarl_sprinter',
	tank = 'ds_external_growl_tank', spitter = 'ds_external_retch_spitter',
	exploder = 'ds_external_rasp_exploder',
}

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

--- Poses d'une planche, ou nil si elle n'en a pas (repli teinté, image absente).
local function sheetOf(variant)
	if type(variant) ~= 'string' then return nil end
	local sheet = sheets[variant]
	if sheet then return sheet end
	local quads = quadSource or (quadLoader and quadLoader.allQuads)
	if not quads then return nil end
	sheet = {}
	for _, def in ipairs(require('scripts/zombie_painter_data').POSES) do
		for i = 1, def[3] do
			local name = def[1] .. '_' .. i
			local quad = quads[variant .. '_' .. name]
			if not (quad and quad.quad) then return nil end
			sheet[name] = { quad = quad.quad, w = tonumber(quad.w), h = tonumber(quad.h) }
		end
	end
	sheets[variant] = sheet
	return sheet
end

--- Sorte d'animation du jeu : 'walk', 'run', 'idle', 'melee', 'legs', sinon false.
local function kindOf(anim)
	local images = anim and anim.images
	if not images then return false end
	local kind = kinds[images]
	if kind == nil then
		local name = tostring(images.baseSpriteName)
		kind = name:find('unarmed_walk', 1, true) and 'walk'
			or name:find('unarmed_run', 1, true) and 'run'
			or name:find('unarmed_idle', 1, true) and 'idle'
			or name:find('unarmed_melee', 1, true) and 'melee'
			or name:find('legs_walk', 1, true) and 'legs' or false
		kinds[images] = kind
	end
	return kind
end

-- ---------------------------------------------------------------------------
-- Choix de la pose (pur : ne lit que st)
-- ---------------------------------------------------------------------------

--- Image de repos à l'instant t : une respiration lente (1 px) et, de loin en loin, la tête
-- qui se tourne en trois temps puis revient. Ni spasme ni saut. Chaque zombie a ses durées,
-- décalées des autres.
function zombie_anim.idlePose(st, t)
	local own = t * (st.motion and st.motion.tempo or 1) + st.seed * 31
	local cycle = 11 + 8 * st.seed
	local u = own % cycle - cycle * 0.5
	if u >= 0 and u < 2.1 then
		local left = (floor(own / cycle) + (st.seed < 0.5 and 0 or 1)) % 2 == 0
		if u < 0.35 or u >= 1.75 then return left and 'pose_idle_3' or 'pose_idle_4' end
		return left and 'pose_idle_5' or 'pose_idle_6'
	end
	return floor(own * 2 / (3.2 + 2 * st.seed)) % 2 == 0 and 'pose_idle_1' or 'pose_idle_2'
end

-- la tête plonge deux fois, les épaules tirent d'un côté puis de l'autre, la tête se relève
local FEAST = { 1, 5, 1, 5, 2, 2, 1, 5, 3, 3, 4, 4 }

--- Image du festin, chaque mangeur à son rythme.
function zombie_anim.feastPose(st, t)
	return 'pose_feast_' .. FEAST[floor((t + st.seed * 5) * (5 + 2.5 * st.seed)) % #FEAST + 1]
end

--- Image d'un infecté pris dans une grenade (scripts/grenades.lua), sur les planches existantes.
-- 'flash' : tête rejetée, bras ouverts, mains au visage, puis il cherche à tâtons.
-- 'gas' : à genoux, la tête plonge à chaque quinte.
function zombie_anim.shockPose(kind, since, seed)
	if kind == 'gas' then
		return 'pose_feast_' .. (({ 1, 5, 1, 4 })[floor((since + seed) * 5) % 4 + 1])
	end
	if since < 0.12 then return 'pose_hit_1' end
	if since < 0.45 then return 'pose_hit_2' end
	local beat = floor((since + seed * 2) * 2.6) % 5
	return beat < 2 and 'pose_wind_5' or beat == 2 and 'pose_wake_2' or beat == 3 and 'pose_hit_3' or 'pose_wake_3'
end

--- Corps allongé (plongeon, à terre après lui) : dessin ET zone de tir le suivent.
function zombie_anim.stretched(st)
	return (st.leap or st.down or st.sprawl and st.stun) and true or false
end

--- Image du torse : élan > détente > annonce > martelage > réveil > festin > repos > démarche.
-- nil : l'image du jeu. Devant le coup du jeu ('melee'), l'élan, la détente et le martelage.
function zombie_anim.torsoPose(st, kind, index, count)
	if st.shock then return zombie_anim.shockPose(st.shock, st.shockFor or 0, st.seed) end
	-- franchissement d'une fenêtre (scripts/window_vault.lua)
	if st.vault == 'smash' then
		return (st.vaultFor or 0) > 0.2 and 'pose_wind_1' or 'pose_wind_3'
	end
	if st.vault == 'leap' then return 'pose_dive_1' end
	-- la charge d'une prise (longue) : ramassé, les bras s'ouvrent, puis accroupi sur ses appuis
	local q = st.show == 'charge' and st.q
		or st.windup and (st.grab or st.dive and st.windupSpan >= zombie_anim.CHARGE) and 1 - st.windup / st.windupSpan
	if q then -- la prise sur place lève les griffes ; seul un bond s'accroupit sur ses appuis
		local ready = st.grab and not st.lunger and 'pose_wind_2' or 'pose_dive_2'
		return q < 0.3 and 'pose_wind_1' or q < 0.6 and 'pose_wind_4' or ready
	end
	if st.show == 'flight' then return 'pose_dive_1' end
	if st.windup then
		if st.lunger then -- il se ramasse EN AVANT, bras devant : jamais de pas en arrière
			return st.windup > st.windupSpan * 0.55 and 'pose_wind_1' or 'pose_wind_3'
		end
		-- appel, bras qui s'ouvrent, griffes levées
		local left = st.windup / st.windupSpan
		return left > 0.75 and 'pose_wind_1' or left > 0.5 and 'pose_wind_4' or 'pose_wind_2'
	end
	-- repoussé par une balle : tête rejetée, bras ouverts, puis il se reprend
	if st.hit and not st.sprawl then
		return 'pose_hit_' .. (st.hit < 0.1 and 1 or st.hit < 0.26 and 2 or 3)
	end
	if zombie_anim.stretched(st) then
		if st.down and st.down < 0.14 then return 'pose_dive_3' end -- il se relève
		if st.leap and st.leapSpan and st.leap > st.leapSpan * 0.8 then return 'pose_dive_2' end
		return 'pose_dive_1'
	end
	if st.swipe then -- la détente, puis le poids l'emporte
		return st.swipe > zombie_anim.cfg.swipe * 0.45 and 'pose_wind_3' or 'pose_wind_5'
	end
	if kind == 'melee' then return st.bang and 'pose_bang_' .. st.bang or nil end
	-- debout dans le gaz : une quinte le plie, bras ramenés, de loin en loin
	if st.cough and not (st.tell or st.bang) and (clock + st.seed * 3) % 1.1 < 0.3 then return 'pose_wind_5' end
	if st.tell then return 'pose_tell_' .. st.tell end
	if st.bang then return 'pose_bang_' .. st.bang end
	if kind == 'idle' then
		if st.feast then return zombie_anim.feastPose(st, clock) end
		return zombie_anim.idlePose(st, clock)
	end
	if kind == 'walk' or kind == 'run' then
		local fps = st.motion and st.motion.fps
		local beat = fps and floor(clock * fps + st.phase * 2) % 8
			or (floor((index - 1) * 8 / max(1, count)) + st.phase * 2) % 8
		return 'pose_gait_' .. (st.variant * 8 + beat + 1)
	end
end

-- Palier d'annonce (1 à 4) -> image de pose_fung : bras arraché, grappe, grappe en manchot.
local THROW = { arm = { 1, 2, 3, 4 }, bunch = { 5, 5, 6, 7 }, stump = { 8, 8, 9, 10 } }

--- Image du Lanceur (scripts/spitter.lua) à la place de celle du jeu, ou nil.
function zombie_anim.throwPose(st, kind, index, count)
	local shot, arm = st.tell and st.shot, st.arm
	if st.vault or not (shot or arm) then return nil end
	if st.windup or st.swipe or st.bang then
		if not arm then return nil end
		return 'pose_maim_' .. ((st.swipe or st.bang == 3) and 17 or 16)
	end
	if shot then
		local row = shot == 'arm' and THROW.arm or arm and THROW.stump or THROW.bunch
		return 'pose_fung_' .. row[st.tell]
	end
	if st.tell then return nil end
	if type(arm) == 'number' then return 'pose_fung_' .. (10 + arm) end
	if kind == 'walk' or kind == 'run' then
		return 'pose_maim_' .. (10 + floor((index - 1) * 4 / max(1, count)) % 4)
	end
	return 'pose_maim_' .. (14 + floor(clock * 1.2) % 2)
end

--- Temps des animations, arrêté en pause.
function zombie_anim.time() return clock end

--- Image (1 à 5), orientation et avancée de ce mangeur ; nil s'il ne mange pas.
function zombie_anim.feastFrame(npc)
	local st = zombie_anim.stateOf(npc)
	if not (st and st.feast) then return nil end
	return tonumber(zombie_anim.feastPose(st, clock):sub(-1)), st.feast.rot
end

--- Image des jambes : une jambe traîne. Le sprinter court droit.
function zombie_anim.legsPose(st, kind, index)
	if kind ~= 'legs' or not st.drag then return nil end
	return 'pose_drag_' .. (floor((index - 1) / 2) % 7 + 1 + (st.drag == 'right' and 7 or 0))
end

--- Décalage d'image (dx, dy, rotation) : roulis, embardée, repos, festin, réveil. La cible des
-- tirs reste au centre de l'acteur : pour avancer le corps, c'est l'acteur qu'on déplace.
local function offset(st, kind, x, y, rot)
	local cfg = zombie_anim.cfg
	local motion = st.motion or gaits.MOTION.normal
	if st.shock then
		if kind == 'legs' then return x, y, rot end
		local t, own = clock, st.seed * 2 * pi
		if st.shock == 'gas' then -- secoué par la toux
			local heave = max(0, sin(t * 9 + own))
			return x + sin(t * 41 + own) * 0.8 * heave, y + cos(t * 37 + own) * 0.8 * heave, rot + sin(t * 2.3 + own) * 0.12
		end
		-- il titube : le torse part d'un côté, puis de l'autre
		local side = sin(t * 4.1 + own) * 2.4
		return x + cos(rot) * side, y + sin(rot) * side, rot + sin(t * 3.3 + own) * 0.38
	end
	local feast = st.feast
	if feast and (kind == 'idle' or kind == 'legs') then
		-- tourné vers le mort ; feastOf a approché l'acteur, le dessin reste sur lui
		return x, y, kind == 'idle' and feast.rot or rot
	end
	-- La charge : le corps recule de plus en plus en tremblant, tient, puis la détente.
	local q = st.show == 'charge' and st.q
		or st.windup and (st.grab or st.dive and st.windupSpan >= zombie_anim.CHARGE) and 1 - st.windup / st.windupSpan
	if q and kind ~= 'legs' and st.aim then
		q = max(0, min(1, q))
		local reach = -(cfg.charge or 7) * sin(min(1, q / 0.75) * pi / 2)
		local tremble = sin(clock * 43 + st.seed * 9) * (0.3 + q)
		return x + cos(st.aim) * reach - sin(st.aim) * tremble,
			y + sin(st.aim) * reach + cos(st.aim) * tremble, rot
	end
	if (st.windup or st.swipe or st.leap or st.down or st.sprawl and st.stun) and kind ~= 'legs' then
		if st.windup then
			x = x + sin(clock * 43 + st.seed * 9) * 0.6 -- il tremble, ramassé
		end
		-- coup sur place : le torse part en arrière pendant l'élan, puis se jette et revient
		if not (st.lunger or st.leap or st.down) and st.aim then
			local reach = 0
			if st.windup then
				reach = -(cfg.recoil or 0) * sin(max(0, min(1, 1 - st.windup / st.windupSpan)) * pi / 2)
			elseif st.swipe then
				reach = (cfg.thrust or 0) * sin(max(0, min(1, st.swipe / cfg.swipe)) * pi * 0.75)
			end
			x, y = x + cos(st.aim) * reach, y + sin(st.aim) * reach
		end
		return x, y, rot
	end
	if st.bang and kind ~= 'legs' then
		local push = st.push
		if push then -- retrait, puis élan : jamais plus près du panneau que bangGap
			-- coup d'épaule contre une porte à briser : recul plus ample, élan plus loin
			local reach = st.bang == 1 and -cfg.bangBack * (st.heavy and 2.5 or 1)
				or st.bang == 3 and min(cfg.bangLunge * (st.heavy and 1.6 or 1),
					max(0, push.distance - cfg.bangGap * (st.heavy and 0.7 or 1))) or 0
			x, y = x + push.x * reach, y + push.y * reach
		end
		if st.bang == 3 then x, y = x + sin(clock * 61 + st.seed * 9), y + cos(clock * 57) end
		return x, y, rot
	end
	if kind == 'idle' and not (st.tell or st.windup) then
		-- un léger balancement, sans déplacer le corps ; par pas de 1/10 s (autant de dessins)
		local t = floor(clock * 10) / 10
		return x, y, rot + sin(t * 2 * pi / (4.5 + 2.5 * st.seed) * motion.tempo + st.seed * 2 * pi)
			* cfg.breathSway * motion.breath
	end
	-- à l'arrêt, les pieds ne bougent pas
	if kind == 'legs' and st.kind == 'idle' then return x, y, rot end
	if kind == 'walk' or kind == 'run' or kind == 'legs' then
		local t = clock * cfg.swayRate * motion.rate + st.seed * 2 * pi
		if not (st.tell or st.windup) then
			local side = sin(t * 0.5) * cfg.lurch * motion.lurch
			x, y = x + cos(rot) * side, y + sin(rot) * side
			if kind ~= 'legs' then rot = rot + sin(t) * cfg.sway * motion.sway end
		end
	end
	if kind == 'legs' then return x, y, rot end
	if st.tell then
		local shake = 0.7 + 1.3 * (st.fuse or 0) ^ 2 -- l'explosif tremble de plus en plus fort
		x, y = x + sin(clock * 47 + st.seed * 9) * shake, y + cos(clock * 53) * shake
	end
	return x, y, rot
end

--- Le même décalage, rejoint en glissant : d'une pose à l'autre (épaule contre une porte, coup,
--- charge), l'image du corps sautait de 8 à 20 px en une image.
local function sway(st, kind, x, y, rot)
	local nx, ny, turned = offset(st, kind, x, y, rot)
	if kind == 'legs' then return nx, ny, turned end
	local ox, oy = nx - x, ny - y
	local since = st.offAt and clock - st.offAt or 1
	if since < 0.25 then
		local dx, dy = ox - st.offX, oy - st.offY
		local d, reach = math.sqrt(dx * dx + dy * dy), zombie_anim.cfg.offsetSpeed * since
		if d > reach then ox, oy = st.offX + dx / d * reach, st.offY + dy / d * reach end
	end
	st.offX, st.offY, st.offAt = ox, oy, clock
	return x + ox, y + oy, turned
end

-- ---------------------------------------------------------------------------
-- Accrochage au jeu
-- ---------------------------------------------------------------------------

--- Demi-plan à l'écran du côté du zombie, coupé au milieu du battant : ses bras ne passent
-- pas à travers la porte. Coordonnées du monde dans (x, y). nil : porte de biais ou loin.
function zombie_anim.doorClip(door, x, y)
	if not (door and door.body and door.x and x) then return nil end
	if math.abs(x - door.x) > 96 or math.abs(y - door.y) > 96 then return nil end
	local angle = door.body:getAngle()
	if math.abs(sin(angle)) > 0.99 then return 'x', door.x, x < door.x and -1 or 1 end
	if math.abs(cos(angle)) > 0.99 then return 'y', door.y, y < door.y and -1 or 1 end
end

local FAR = 16384

--- Lance `draw` sans rien peindre au-delà de la porte que ce zombie attaque.
local function clipped(st, x, y, draw)
	local g = love and love.graphics
	local axis, at, side = zombie_anim.doorClip(st.clip, x, y)
	if not (axis and g and g.intersectScissor and g.transformPoint) then return draw() end
	local sx, sy = g.transformPoint(axis == 'x' and at or x, axis == 'y' and at or y)
	local edge = max(0, floor((axis == 'x' and sx or sy) + 0.5))
	local from, size = side < 0 and 0 or edge, side < 0 and edge or FAR
	local ox, oy, ow, oh = g.getScissor()
	if axis == 'x' then g.intersectScissor(from, 0, size, FAR)
	else g.intersectScissor(0, from, FAR, size) end
	local ok, err = pcall(draw)
	if ox then g.setScissor(ox, oy, ow, oh) else g.setScissor() end
	if not ok then error(err, 0) end
end

local function wrapDraw(avatar, st)
	local original = avatar.advanceAnimations
	st.ownAdvance = rawget(avatar, 'advanceAnimations')
	local function paint(self, x, y, rot, anims, section, reverse)
		local anim = anims and anims[1]
		local kind = st.live and not st.maimed and kindOf(anim)
		if not kind or kind == 'melee' and not (st.shock or st.bang or st.windup or st.swipe or st.vault
			or zombie_anim.stretched(st)) then
			return original(self, x, y, rot, anims, section, reverse)
		end
		if kind ~= 'legs' then
			st.kind = kind
			st.rot = rot
		end
		x, y, rot = sway(st, kind, x, y, rot)
		-- Le Lanceur qui arme ou à qui manque un bras : son image REMPLACE celle du jeu, dont
		-- les deux bras dépasseraient dessous.
		local thrown = kind ~= 'legs' and not st.shock and zombie_anim.throwPose(st, kind, anim.curRenderFrame or 1,
			anim.frameAmount or 1)
		local swap = thrown and st.sheet[thrown]
		if swap then
			zombie_anim.settle(anim)
			local quad, ox, oy = anim.curFrame, anim.origOffX, anim.origOffY
			anim.curFrame, anim.origOffX, anim.origOffY = swap.quad, swap.w / 2, swap.h / 2
			local ok, err = pcall(original, self, x, y, rot, anims, section, reverse)
			anim.curFrame, anim.origOffX, anim.origOffY = quad, ox, oy
			if not ok then
				st.live = false
				require('scripts/log').write('[DS] animation : ' .. tostring(err))
			end
			return
		end
		-- la pose allongée a ses jambes : celles du jeu, debout, sortent du champ
		if kind == 'legs' and zombie_anim.stretched(st) then
			return original(self, x + 100000, y + 100000, rot, anims, section, reverse)
		end
		original(self, x, y, rot, anims, section, reverse)
		local index = anim.curRenderFrame or 1
		local name
		if kind == 'legs' then name = zombie_anim.legsPose(st, kind, index)
		else name = zombie_anim.torsoPose(st, kind, index, anim.frameAmount or 1) end
		local pose = name and st.sheet[name]
		if not pose then return end
		local quad, ox, oy = anim.curFrame, anim.origOffX, anim.origOffY
		anim.curFrame, anim.origOffX, anim.origOffY = pose.quad, pose.w / 2, pose.h / 2
		local ok, err = pcall(anim.drawAnimation, anim, x, y, rot)
		anim.curFrame, anim.origOffX, anim.origOffY = quad, ox, oy
		if not ok then
			st.live = false
			require('scripts/log').write('[DS] animation : ' .. tostring(err))
		end
	end
	avatar.advanceAnimations = function(self, x, y, rot, anims, section, reverse)
		if not st.clip then return paint(self, x, y, rot, anims, section, reverse) end
		return clipped(st, x, y, function() return paint(self, x, y, rot, anims, section, reverse) end)
	end
end

--- Marcheurs et sprinteurs à deux jambes : eux seuls se jettent. Boss, tanks, spéciaux et
-- rampants frappent sur place.
local function isLunger(npc, st)
	return (st.category == 'normal' or st.category == 'sprinter') and not npc.__dsBoss
		and npc.__dsMaim ~= 'crawl' and npc.__dsMaim ~= 'head'
end

--- Ce zombie peut-il bondir MAINTENANT ? Jamais deux fois de suite, pas avant sa
-- recharge, pas collé au bond d'un autre, et peu à la fois.
local function mayLunge(npc, st)
	local cfg = zombie_anim.cfg
	if not isLunger(npc, st) or st.lunged or clock < (st.lungeReady or 0)
		or clock < lastLunge + cfg.lungeGap then return false end
	local busy = 0
	for _, other in pairs(states) do
		if other ~= st and other.lunger and other.seen >= frame - 1 then busy = busy + 1 end
	end
	return busy < cfg.lungeAtOnce
end

--- Un mur entre ces deux points ? Sans joueur pour lancer le rayon : non.
function zombie_anim.clearLine(x, y, tx, ty)
	-- Les barricades de la base n'arrêtent pas les rayons du jeu : on les compte ici.
	local turrets = package.loaded['scripts/turrets']
	if turrets and turrets.walled and turrets.walled(x, y, tx, ty) then return false end
	local ok, clear = pcall(function()
		local player = getPlayerActor()
		local height = player.getVirtualHeight and player:getVirtualHeight() or 0
		local hit = player:runGenericRaycastNoObject(x, y, tx, ty, height, 0, world.BITMASK_WORLD, player)
		return hit.fixture == nil
	end)
	if not ok then return true end
	return clear
end

local function face(npc, aim)
	try(npc, 'setTargetViewAngleOverride', math.deg(aim) % 360)
	try(npc, 'forceViewAngle')
end

local function hold(npc, x, y)
	if x then try(npc, 'setPos', x, y) end
	try(npc, 'setVelocity', 0, 0)
end

--- Direction et longueur du bond, de (st.sx, st.sy) vers le joueur. @return true si la voie
-- est libre sur toute la longueur (sinon elle est raccourcie)
local function aimAt(st)
	local cfg = zombie_anim.cfg
	local x, y = st.sx, st.sy
	local dx, dy = playerX - x, playerY - y
	st.aim = math.atan2(dy, dx)
	local reach = (st.dive and st.dive.max or cfg.lungeMax) + (cfg.chase or 0) -- il suit le joueur
	st.dist = max(0, min(reach, math.sqrt(dx * dx + dy * dy) - cfg.lungeStop))
	-- jamais à travers un mur : on raccourcit jusqu'à ce que la voie soit libre
	for _, part in ipairs({ 1, 0.66, 0.33, 0 }) do
		local d = st.dist * part
		if part == 0 or zombie_anim.clearLine(x, y, x + cos(st.aim) * (d + 8), y + sin(st.aim) * (d + 8)) then
			st.dist = d
			return part == 1
		end
	end
end

--- Vise le joueur au début de l'élan.
local function aimLunge(npc, st)
	st.aim, st.sx, st.sy, st.track = nil, nil, nil, nil
	local x, y = try(npc, 'getCenter')
	if not (x and playerX) then return false end
	st.sx, st.sy = x, y
	aimAt(st)
	face(npc, st.aim)
	return true
end

--- Pendant la charge, la visée suit le joueur ; elle se fige cfg.lock s avant la détente
-- (un pas de côté à ce moment l'esquive). Derrière un mur, la dernière visée reste.
local function track(st, dt)
	local cfg = zombie_anim.cfg
	if not (cfg.lock and playerX and st.windup > cfg.lock) then return end
	st.track = (st.track or 0) - dt
	if st.track > 0 then return end
	st.track = 0.1
	local aim, dist = st.aim, st.dist
	if not aimAt(st) then st.aim, st.dist = aim, dist end
end

--- Le jeu ne touche qu'après son propre délai : le choc et son bruit tombaient après la détente.
-- Ce délai est passé dans l'élan (spanOf) ; il n'en reste que de quoi voir le coup partir.
local function hitNow(npc)
	if type(npc.meleeDamageDelay) == 'number' then
		npc.meleeDamageDelay = min(npc.meleeDamageDelay, zombie_anim.cfg.impact)
	end
end

--- Lâche le coup retardé. La cadence reste celle d'avant : l'élan est repris sur l'attente.
local function strike(st, npc)
	st.windup = nil
	if type(npc.canPerformMelee) == 'function' and not npc:canPerformMelee() then return end
	if st.melee(npc) == false then return end
	hitNow(npc)
	st.swipe = zombie_anim.cfg.swipe
	if type(npc.meleeCooldown) == 'number' then
		npc.meleeCooldown = max((tonumber(npc.meleeDamageDelay) or 0) + 0.05,
			npc.meleeCooldown - st.windupSpan)
	end
end

--- Retombée : le coup du jeu ne part que si le joueur est resté dans le couloir.
local function land(owner, st, npc)
	st.leap = nil
	local cfg = zombie_anim.cfg
	local dive = st.dive
	local leapSpan = dive and dive.leap or cfg.leap
	st.down, st.swipe = dive and dive.down or cfg.down, cfg.swipe
	local caught = false
	if playerX and not (owner and owner.sheltered) and clock >= quietUntil then
		local dx, dy = playerX - st.lx, playerY - st.ly
		local along = dx * cos(st.aim) + dy * sin(st.aim)
		local side = math.abs(dy * cos(st.aim) - dx * sin(st.aim))
		caught = side <= cfg.hit and along > -18 and along <= math.max(36, cfg.lungeStop + 16)
	end
	face(npc, st.aim)
	-- scripts/shove.lua : repoussé à l'arrivée, ou raté et à terre ; le coup ne part pas
	if dive and dive.onLand then
		local ok, verdict = pcall(dive.onLand, npc, caught)
		if ok and verdict == 'stop' then
			st.down, st.swipe, st.lunger = nil, nil, nil
			if type(npc.meleeCooldown) == 'number' then
				npc.meleeCooldown = max(npc.meleeCooldown, cfg.down + 0.2)
			end
			return
		end
	end
	if caught and (type(npc.canPerformMelee) ~= 'function' or npc:canPerformMelee()) then
		st.melee(npc)
		hitNow(npc)
		if type(npc.meleeCooldown) == 'number' then
			npc.meleeCooldown = max((tonumber(npc.meleeDamageDelay) or 0) + 0.05,
				npc.meleeCooldown - st.windupSpan - leapSpan)
		end
	elseif type(npc.meleeCooldown) == 'number' then
		npc.meleeCooldown = max(npc.meleeCooldown, cfg.down + 0.2) -- raté : il se relève
	end
end

--- Fin de l'élan d'un bondisseur : le plongeon part.
local function jump(st)
	local cfg = zombie_anim.cfg
	st.windup, st.leap = nil, st.dive and st.dive.leap or cfg.leap
	st.leapSpan = st.leap
	st.lx, st.ly = st.sx + cos(st.aim) * st.dist, st.sy + sin(st.aim) * st.dist
	if st.dist > 0 and not zombie_anim.clearLine(st.sx, st.sy, st.lx, st.ly) then -- porte refermée
		st.dist, st.lx, st.ly = 0, st.sx, st.sy
	end
end

--- Visée figée, corps cloué sur sa trajectoire : élan, plongeon, à terre.
local function driveLunge(owner, st, npc, dt)
	local cfg = zombie_anim.cfg
	if st.windup then
		track(st, dt)
		hold(npc, st.sx, st.sy)
		face(npc, st.aim)
		st.windup = st.windup - dt
		if st.windup <= 0 then jump(st) end
	elseif st.leap then
		st.leap = st.leap - dt
		local p = max(0, min(1, 1 - st.leap / (st.dive and st.dive.leap or cfg.leap)))
		hold(npc, st.sx + (st.lx - st.sx) * p, st.sy + (st.ly - st.sy) * p)
		face(npc, st.aim)
		if st.leap <= 0 then land(owner, st, npc) end
	elseif st.down then
		hold(npc, st.lx, st.ly)
		st.down = st.down - dt
		if st.down <= 0 then st.down, st.lunger = nil, nil end
	end
end

--- Un marcheur ou un sprinteur en chasse se jette parfois d'un peu plus loin ; le plus
-- souvent il avance et frappe sur place.
local function tryLunge(owner, z, st, npc, id, asleep, dt)
	st.lungeIn = st.lungeIn and st.lungeIn - dt or nil
	if st.lungeIn and st.lungeIn > 0 then return end
	if asleep or id ~= 'goon_alert' or not playerX or clock < quietUntil or owner.sheltered then return end
	if st.windup or st.leap or st.down or st.stun or st.tell or st.bang or st.vault then
		return
	end
	if owner.isZombieBusy and owner:isZombieBusy(z) then return end
	local x, y = try(npc, 'getCenter')
	if not x then return end
	local cfg = zombie_anim.cfg
	local d = (x - playerX) ^ 2 + (y - playerY) ^ 2
	if d < cfg.lungeFrom ^ 2 or d > cfg.lungeRange ^ 2 or not mayLunge(npc, st) then return end
	st.lungeIn = 0.3 -- on n'interroge pas le moteur à chaque image
	if zombie_anim.random() >= cfg.lungeChance then
		st.lungeIn = cfg.lungeRetry
		return
	end
	if not zombie_anim.clearLine(x, y, playerX, playerY) then return end
	-- le tirage est fait : wrapMelee ne le refait pas
	st.sure = true
	npc:performMelee()
	st.sure = nil
end

--- Durée de l'élan : celle de la classe, raccourcie si la cadence ne la laisse pas tenir, plus
-- le délai du jeu repris par hitNow : le joueur garde le même temps pour esquiver.
local function spanOf(npc)
	local cfg = zombie_anim.cfg
	local span = npc.__dsBoss and cfg.bossWindup or cfg.windup
	local timing = npc.meleeTiming
	local every = timing and timing.strike and tonumber(timing.strike[1])
	local damage = timing and timing.damage and tonumber(timing.damage[1]) or 0
	if every then span = min(span, max(cfg.minWindup, every - damage - 0.05)) end
	return span + max(0, damage - cfg.impact)
end

local function growl(st, npc)
	local ok, audio = pcall(require, 'scripts/audio_director')
	if ok and audio.playAt then
		pcall(audio.playAt, GROWL[npc.__dsBoss and 'tank' or st.category] or GROWL.normal, npc)
	end
end

local function wrapMelee(npc, st)
	local original = npc.performMelee
	if type(original) ~= 'function' then return end
	st.melee, st.ownMelee = original, rawget(npc, 'performMelee')
	npc.performMelee = function(self, ...)
		if st.active and horde_ai.isStunned(self) then return false end -- aveuglé ou suffoquant
		-- porte, tourelle (« immediate » : leurs dégâts ont leur propre minuterie), ou hors de
		-- la boucle du mod (zombie retiré, mode arrêté) : le coup du jeu, sans retard
		if (...) == 'immediate' or not st.active or frame - st.seen > 2 then return original(self, ...) end
		if st.windup or st.leap or st.down or st.stun or st.vault or clock < quietUntil
			or self.__dsDown then return false end -- à terre (scripts/downed.lua) : ni coup ni bond
		if type(self.canPerformMelee) == 'function' and not self:canPerformMelee() then return false end
		-- un seul assaillant à la fois, et personne juste après un coup reçu (scripts/pace.lua)
		local pace, span = package.loaded['scripts/pace'], spanOf(self)
		if pace and not pace.claim(self, span + zombie_anim.cfg.leap + zombie_anim.cfg.swipe) then return false end
		st.windupSpan = span
		st.windup, st.swipe, st.dive, st.grab = st.windupSpan, nil, nil, nil
		st.lunger = mayLunge(self, st) and (st.sure or zombie_anim.random() < zombie_anim.cfg.lungeChance)
			and aimLunge(self, st) and st.dist >= (zombie_anim.cfg.minTravel or 0) or nil -- jamais sur place
		if st.lunger then
			lastLunge, st.lungeReady = clock, clock + zombie_anim.cfg.lungeRecharge
		end
		st.lunged = st.lunger -- le suivant sera un coup sur place
		try(self, 'setUpdated', true)
		growl(st, self)
		-- scripts/shove.lua : un coup venu de face peut devenir un QTE
		if zombie_anim.onAttack then
			local ok, err = pcall(zombie_anim.onAttack, self, st)
			if not ok then require('scripts/log').write('[DS] assaut : ' .. tostring(err)) end
		end
		return true
	end
end

--- Plongeon de loin (scripts/shove.lua) : le bond, avec un élan et une portée à part.
-- opts = { windup, leap, down, max, min, onLand(npc, atteint) }. false s'il ne peut pas.
function zombie_anim.dive(npc, opts)
	local st = states[npc]
	if not st or not isLunger(npc, st) or frame - st.seen > 2 or clock < quietUntil
		or st.windup or st.leap or st.down or st.stun or st.tell or st.bang or st.vault then
		return false
	end
	st.dive, st.grab = opts, nil
	if not aimLunge(npc, st) or st.dist < (opts.min or 0) then
		st.dive = nil
		return false
	end
	st.lunger, st.lunged, st.swipe = true, true, nil
	st.windup, st.windupSpan = opts.windup, opts.windup
	lastLunge, st.lungeReady = clock, clock + zombie_anim.cfg.lungeRecharge
	try(npc, 'setUpdated', true)
	return true
end

--- Couché sur place pendant ce temps, sans frapper (repli sans scripts/downed.lua).
function zombie_anim.sprawl(npc, seconds, x, y)
	local st = states[npc]
	if not st then return end
	st.stun, st.stunX, st.stunY, st.sprawl = seconds, x, y, true
	try(npc, 'setUpdated', true)
end

--- État d'animation d'un zombie, créé au premier passage. nil s'il n'a pas de poses.
-- Un amputé (scripts/maim.lua le dessine) a l'élan sans l'enveloppe de dessin.
function zombie_anim.attach(npc, category)
	local st = states[npc]
	if st then
		if st.animVar ~= npc.animVar then -- allure changée (boss, soldat)
			local sheet = sheetOf(npc.animVar)
			if sheet then
				st.sheet, st.animVar = sheet, npc.animVar
				st.motion = gaits.MOTION[gaits.nameOf(npc.animVar)]
			end
		end
		return st
	end
	local avatar = npc.avatar
	if type(avatar) ~= 'table' or type(avatar.advanceAnimations) ~= 'function' then return nil end
	local sheet = sheetOf(npc.animVar)
	if not sheet then return nil end
	seq = seq + 1
	local seed = seq * PHI % 1
	local variant = category == 'sprinter' and 2 or seq % 3
	st = { sheet = sheet, animVar = npc.animVar, seed = seed, variant = variant, category = category,
		phase = floor(seed * 4), live = true, active = true, seen = frame,
		windupSpan = zombie_anim.cfg.windup, motion = gaits.MOTION[gaits.nameOf(npc.animVar)] }
	if category ~= 'sprinter' then
		st.drag = (variant == 0 or variant == 2 and seed < 0.5) and 'left' or 'right'
	end
	states[npc] = st
	if npc.__dsMaim then st.maimed = true
	else
		st.drawn = true
		wrapDraw(avatar, st)
	end
	wrapMelee(npc, st)
	return st
end

--- Dès l'apparition ou la conversion : un zombie créé après la boucle de l'image pourrait
-- sinon frapper sans élan avant la suivante.
function zombie_anim.prepare(npc, category)
	local ok, st = pcall(zombie_anim.attach, npc, category)
	if not ok or not st then return nil end
	st.live, st.active, st.seen, st.windup, st.swipe = true, true, frame, nil, nil
	st.leap, st.down, st.lunger, st.stun, st.vault = nil, nil, nil, nil, nil
	try(npc, 'setUpdated', true)
	return st
end

-- ---------------------------------------------------------------------------
-- Annonces des spéciaux : lues chez eux, jamais modifiées
-- ---------------------------------------------------------------------------

--- Part écoulée d'un compte à rebours dont on retient la première valeur vue.
local function progress(st, left)
	if not st.span or left > st.span then st.span = max(left, 0.001) end
	return max(0, min(1, 1 - left / st.span))
end

local function step(p) return 1 + min(2, floor(p * 3)) end

local BOSS_TELLS = { aim = true, crouch = true, inhale = true, swell = true, roar = true }

local function entryOf(module, field, npc)
	local state = module and module.getState and module:getState()
	return state and state[field] and state[field][npc] or nil
end

--- Palier d'annonce (1 à 4) du zombie, ou nil.
local function tellOf(owner, z, st, dt, boss)
	local npc = z.actor
	local left, shape, known, pose
	if z.category == 'spitter' then
		local e = entryOf(owner.spitter, 'spitters', npc)
		left, pose = e and e.windup, e and e.tell -- le geste du bras a ses propres temps
		local lancer = owner.spitter
		if lancer and lancer.armState then st.arm, st.shot = lancer:armState(npc) end
		if left then st.spitting = left
		elseif st.spitting then
			if st.spitting <= dt + 0.05 then st.release = zombie_anim.cfg.release end
			st.spitting = nil
		end
	elseif z.category == 'exploder' then
		local e = entryOf(owner.exploder, 'entries', npc)
		left, shape, known = e and e.fuse, 'pulse', e and e.progress
	elseif z.category == 'screamer' then
		local e = entryOf(owner.screamer, 'entries', npc)
		if e and e.scream then
			st.span = nil
			return floor(clock * 14) % 2 == 0 and 3 or 4
		end
		left = e and e.windup
	end
	if boss and BOSS_TELLS[boss.phase] then left, shape = boss.t, nil end
	st.fuse = nil
	if left then
		local p = known or progress(st, left)
		if shape == 'pulse' then
			st.fuse = p
			-- bat de plus en plus vite, puis reste plein : il va sauter
			if p > 0.8 then return 4 end
			return sin(p * p * 40) > 0 and 3 or 1
		end
		return pose or step(p)
	end
	st.span = nil
	if st.release then
		st.release = st.release - dt
		if st.release > 0 then return 4 end
		st.release = nil
	end
end

-- ---------------------------------------------------------------------------
-- Boucle
-- ---------------------------------------------------------------------------


-- ---------------------------------------------------------------------------
-- Martelage et festin : lus chez la barricade et chez les morts, jamais modifiés
-- ---------------------------------------------------------------------------

--- [zombie] = son assaut sur une porte, l'heure de la barricade, [zombie] = sa porte.
local function doorHits(owner)
	local state = owner.barricade and owner.barricade.getState and owner.barricade:getState()
	if not (state and state.live) then return nil end
	local hits, doors = {}, {}
	for _, record in ipairs(state.live) do
		for npc, entry in pairs(record.attackers or {}) do
			-- active == false : parti de la porte, il ne martèle pas dans le vide
			if entry.active ~= false then hits[npc], doors[npc] = entry, record.door end
		end
	end
	return hits, state.time, doors
end

--- 1 bras armés, 2 qui repartent, 3 abattus ; nil s'il ne frappe pas.
local function bangStep(st, entry, now)
	if not entry then st.landAt, st.bangEntry = nil, nil return nil end
	if st.bangEntry ~= entry then st.bangEntry, st.landAt = entry, nil end -- autre assaut
	if entry.landAt then st.landAt = entry.landAt end
	if not st.landAt then return nil end
	local since, cfg = now - st.landAt, zombie_anim.cfg
	if since < 0 then return 1 end
	if since < cfg.bangImpact then return 3 end
	if since < 2 * cfg.bangImpact then return 2 end
	if since < cfg.bangHold then return 1 end
	return nil
end

--- Direction et distance du zombie à la porte qu'il frappe.
local function pushOf(npc, door)
	if not (door and door.body) then return nil end
	local x, y = try(npc, 'getCenter')
	if not x then return nil end
	local distance, nx, ny = barricade.distanceTo(door, x, y)
	if distance <= 0 then return nil end
	return { x = (nx - x) / distance, y = (ny - y) / distance, distance = distance }
end

--- Range les morts posés sur la carte (map_decor « …_death_N_N »), une fois par monde.
local function readDecor(world)
	decor, decorWorld = {}, world
	for _, object in ipairs(world and world.objects or {}) do
		if object.class == 'map_decor' and tostring(object.quad):find('_death_%d+_%d+$') then
			local x, y = try(object, 'getCenter')
			if x then
				local key = floor(x / CELL) .. ':' .. floor(y / CELL)
				decor[key] = decor[key] or {}
				table.insert(decor[key], { x = x, y = y })
			end
		end
	end
end

--- Mort le plus proche de ce point, à portée de festin : du décor ou tombé en jeu.
function zombie_anim.corpseNear(owner, x, y)
	local best, bx, by = zombie_anim.cfg.feastRange ^ 2, nil, nil
	local function look(list)
		for _, c in ipairs(list or {}) do
			local d = (c.x - x) ^ 2 + (c.y - y) ^ 2
			if d <= best then best, bx, by = d, c.x, c.y end
		end
	end
	local cx, cy = floor(x / CELL), floor(y / CELL)
	for i = cx - 1, cx + 1 do
		for j = cy - 1, cy + 1 do look(decor[i .. ':' .. j]) end
	end
	look(owner.trip and owner.trip.corpses)
	if not bx then return nil end
	return bx, by, math.sqrt(best)
end

--- Personne d'autre là où il irait ? Deux corps qui se poussent interrompraient le repas.
local function roomAt(owner, npc, x, y, size)
	for _, other in ipairs(owner.zombies) do
		if other.actor and other.actor ~= npc then
			local ox, oy = try(other.actor, 'getCenter')
			if ox and (ox - x) ^ 2 + (oy - y) ^ 2 < size * size then return false end
		end
	end
	return true
end

--- L'acteur glisse vers sa place au bord du mort. Ce déplacement-là n'interrompt pas le festin.
local function approach(st, npc, x, y, dt)
	local feast = st.feast
	if not (feast and feast.tx) then return end
	local dx, dy = feast.tx - x, feast.ty - y
	local d = math.sqrt(dx * dx + dy * dy)
	if d < 0.1 then feast.tx = nil return end
	local part = min(1, zombie_anim.cfg.feastStep * dt / d)
	hold(npc, x + dx * part, y + dy * part)
	st.x, st.y = try(npc, 'getCenter')
	try(npc, 'setUpdated', true)
end

--- Zombie calme, debout, immobile près d'un mort : { rot, tx, ty }. Dès qu'il repère le
-- joueur, bouge ou change d'état, il n'y a plus de festin.
local function feastOf(owner, z, st, dt, asleep, id, boss)
	local npc = z.actor
	local x, y = try(npc, 'getCenter')
	local still = x and st.x and (x - st.x) ^ 2 + (y - st.y) ^ 2 < 0.25
	st.x, st.y = x, y
	if not (asleep and still and not boss and (id == nil or id == 'goon_idle')) then
		st.feastIn = nil
		return nil
	end
	st.feastIn = (st.feastIn or st.seed * 0.5) - dt
	if st.feastIn <= 0 then
		st.feastIn = 0.5
		local cx, cy, d = zombie_anim.corpseNear(owner, x, y)
		if not cx then
			st.feast = nil
		else
			local angle = math.atan2(cy - y, cx - x)
			st.feast = { rot = angle + pi / 2 }
			local lean = d - 19 -- au bord du mort : sa tête l'atteint
			if lean > 0 then
				local size = tonumber(npc.hitboxW) or 24
				local tx, ty = x + cos(angle) * lean, y + sin(angle) * lean
				-- jamais dans un mur : la voie doit être libre jusqu'au bord de son corps
				if zombie_anim.clearLine(x, y, tx + cos(angle) * size / 2, ty + sin(angle) * size / 2)
					and roomAt(owner, npc, tx, ty, size) then
					st.feast.tx, st.feast.ty = tx, ty
				end
			end
		end
	end
	approach(st, npc, x, y, dt)
	return st.feast
end

-- ---------------------------------------------------------------------------
-- Arc au sol : un trait ambré du côté visé, qui se referme pendant l'élan
-- ---------------------------------------------------------------------------

local function drawArcs()
	if not zombie_anim.cfg.marks then return end -- l'élan se lit sur le corps
	local g = love.graphics
	local width = g.getLineWidth()
	local cfg = zombie_anim.cfg
	for _, st in pairs(states) do
		-- un zombie sorti de la horde en plein élan (mort) ne laisse pas son arc
		if st.lunger and st.windup and st.sx and st.seen == frame then
			-- couloir figé au sol, qui se remplit jusqu'au départ du bond
			local p = 1 - st.windup / st.windupSpan
			local ax, ay = cos(st.aim), sin(st.aim)
			local px, py = -ay * cfg.lane, ax * cfg.lane
			local function lane(from, to)
				return { st.sx + ax * from + px, st.sy + ay * from + py, st.sx + ax * to + px, st.sy + ay * to + py,
					st.sx + ax * to - px, st.sy + ay * to - py, st.sx + ax * from - px, st.sy + ay * from - py }
			end
			local reach = st.dist + 14
			local r, gr, b = 255, 184, 48
			if st.dive and st.dive.max then r, gr, b = 224, 62, 40 end -- plongeon de loin : rouge
			g.setColor(r, gr, b, 50)
			g.polygon('fill', lane(8, reach))
			g.setColor(r, gr, b, 120)
			g.polygon('fill', lane(8, 8 + (reach - 8) * p))
			g.setColor(r, gr, b, 230)
			g.setLineWidth(2)
			g.line(st.sx + ax * reach + px, st.sy + ay * reach + py, st.sx + ax * reach - px, st.sy + ay * reach - py)
		elseif not st.lunger and st.windup and st.cx and st.aim and st.seen == frame then
			local p = 1 - st.windup / st.windupSpan
			local radius = cfg.arc[1] + (cfg.arc[2] - cfg.arc[1]) * p
			local points = {}
			for i = -5, 5 do
				local angle = st.aim + i * 0.17
				points[#points + 1] = st.cx + cos(angle) * radius
				points[#points + 1] = st.cy + sin(angle) * radius
			end
			g.setLineWidth(4)
			g.setColor(20, 14, 6, 170)
			g.line(points)
			g.setLineWidth(2)
			g.setColor(255, 184, 48, 150 + 105 * p)
			g.line(points)
		end
	end
	g.setLineWidth(width)
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

local function attachArcs()
	if not (priorityRenderer and priorityRenderer.add) then return end
	arcs = arcs or { draw = function()
		if arcs.failed then return end
		local ok, err = pcall(drawArcs)
		if not ok then
			arcs.failed = true
			require('scripts/log').write('[DS] arc d\'élan : ' .. tostring(err))
		end
	end }
	-- au sol : sous les corps et les jambes
	pcall(priorityRenderer.add, priorityRenderer, arcs, require('scripts/world_layer').GROUND)
end

local function updateOne(owner, z, st, dt, boss, px, py, hits, now, doors)
	local npc = z.actor
	st.seen = frame
	st.clip = nil
	local id = horde_ai.stateID(npc)
	local posed = st.tell or st.windup or st.swipe or st.bang or st.feast or st.leap or st.down
	if try(npc, 'isDead') == true or try(npc, 'isUnconscious') == true or npc.__dsDown or npc.__dsNest
		or horde_ai.isPhysicalState(id) then
		st.live = false
		st.windup, st.tell, st.span, st.release, st.spitting = nil, nil, nil, nil, nil, nil
		st.swipe, st.leap, st.down, st.lunger, st.stun, st.vault = nil, nil, nil, nil, nil, nil
		st.bang, st.landAt, st.feast, st.feastIn = nil, nil, nil, nil
		-- pris dans une grenade, debout : lui seul garde une image pendant un état subi
		local shock, since = nil, nil
		if not (npc.__dsDown or npc.__dsNest) and horde_ai.isStunned(npc) then
			shock, since = require('scripts/grenades').shockOf(npc)
		end
		st.shock, st.shockFor, st.cough = shock ~= 'cough' and shock or nil, since, nil
		if st.shock then
			st.live = true
			try(npc, 'setUpdated', true)
		end
		return
	end
	st.live, st.shock = true, nil
	st.cough = require('scripts/grenades').shockOf(npc) == 'cough' or nil

	local asleep = owner:isDormantZombie(z) and true or false
	-- dérangé en plein repas : il se redresse de là où il mangeait, sans temps d'arrêt
	if st.feast and not asleep then st.rot = st.feast.rot end

	st.tell = tellOf(owner, z, st, dt, boss)
	st.bang = bangStep(st, hits and hits[npc], now)
	st.heavy = st.bang and hits and hits[npc] and hits[npc].heavy or nil
	st.push = st.bang and doors and pushOf(npc, doors[npc]) or nil
	st.clip = doors and doors[npc] or nil
	st.feast = not (st.tell or st.bang) and feastOf(owner, z, st, dt, asleep, id, boss) or nil

	if st.swipe then
		st.swipe = st.swipe - dt
		if st.swipe <= 0 then st.swipe = nil end
	end
	if st.stun then -- repoussé après une morsure : sur place, sans frapper
		st.stun = st.stun - dt
		hold(npc, st.stunX, st.stunY)
		if st.stun <= 0 then st.stun = nil end
	end
	if st.hit then -- temps écoulé depuis le choc (images pose_hit)
		st.hit = st.hit + dt
		if st.hit > 0.45 or not st.stun then st.hit = nil end
	end
	if st.lunger then
		driveLunge(owner, st, npc, dt)
		if st.windup or st.leap then attachArcs() end
	else
		if st.windup then
			st.windup = st.windup - dt
			if st.windup <= 0 then strike(st, npc) end
		end
		tryLunge(owner, z, st, npc, id, asleep, dt)
	end
	if st.windup and not st.lunger then
		local x, y = try(npc, 'getCenter')
		if x and px then
			st.cx, st.cy, st.aim = x, y, math.atan2(py - y, px - x)
			attachArcs()
		end
	end

	-- une pose change sans que l'image du jeu avance : demander le dessin
	-- une démarche à sa propre cadence change entre deux images de la marche du jeu
	local fps = st.motion and st.motion.fps
	local beat = st.kind == 'idle' and floor(clock * 10)
		or fps and (st.kind == 'walk' or st.kind == 'run') and floor(clock * fps) or nil
	if posed or st.tell or st.windup or st.swipe or st.bang or st.leap or st.down or st.hit
		or st.cough or st.arm ~= st.shownArm or beat ~= st.beat then
		try(npc, 'setUpdated', true)
	end
	st.beat, st.shownArm = beat, st.arm
end

local function visit(owner, z, npc, dt, boss, px, py, hits, now, doors)
	if npc.__dsMaim then zombie_anim.drop(npc) end
	local st = zombie_anim.attach(npc, z.category)
	if st then updateOne(owner, z, st, dt, boss, px, py, hits, now, doors) end
end

-- ---------------------------------------------------------------------------
-- Mêlée du joueur contre un zombie en plein mouvement
--
-- Le jeu (actor.findMeleeAttackTarget) ne retient qu'une cible à meleeRange du centre du
-- joueur, dans un cône devant lui, et sans rien entre les deux. Un zombie qui bondit est
-- encore hors de portée quand le coup tombe, ou retombe SUR le joueur, où l'angle entre
-- les deux centres ne veut plus rien dire. Il
-- paraissait invincible au couteau et au katana. Quand le jeu ne trouve personne, on
-- cherche parmi ces zombies-là, avec la largeur d'un corps en plus ; le coup, les dégâts
-- et les sons restent ceux du jeu (coup de pied compris, qui cherche de la même façon).
-- ---------------------------------------------------------------------------

local CATCH = { body = 12, on = 20, slack = 0.2 } -- px en plus, « collé », rad en plus
local hooked, own                                 -- joueur enveloppé, son champ d'avant

--- Ce que fait ce zombie : 'move' (bond, fenêtre, après la morsure), 'over' (par-dessus
-- un rebord : rien ne l'abrite), nil sinon. À terre aussi : le corps est étendu, son centre
-- est souvent à la limite de la portée du jeu.
local function moving(npc)
	if npc.__dsDown then return 'move' end
	local windows = package.loaded['scripts/window_vault']
	local v = windows and windows.stateOf(npc)
	if v then return (v.phase == 'leap' or v.phase == 'down') and 'over' or 'move' end
	local st = states[npc]
	if st and (st.lunger and (st.windup or st.leap or st.down) or st.stun) then return 'move' end
end

--- Le zombie que ce coup atteint, ou nil.
function zombie_anim.meleeCatch(owner, player)
	local mx, my = player:getMeleePosition()
	local view = math.rad(player:getViewAngle())
	local reach, cone = player.meleeRange + CATCH.body, player.meleeAng + CATCH.slack
	local best, found = math.huge, nil
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		if npc and npc ~= player and try(npc, 'isDead') ~= true and try(npc, 'isUnconscious') ~= true then
			local x, y = try(npc, 'getCenter')
			if x then
				local d = math.sqrt((x - mx) ^ 2 + (y - my) ^ 2)
				if d < best and d <= reach then
					local what = moving(npc)
					local turned = (math.atan2(y - my, x - mx) - view + pi) % (2 * pi) - pi
					-- collé au joueur : de quelque côté qu'il soit
					if (d <= CATCH.on or what and math.abs(turned) <= cone)
						and (what == 'over' or zombie_anim.clearLine(mx, my, x, y)) then
						best, found = d, npc
					end
				end
			end
		end
	end
	-- les corps assommés qui vont se relever (scripts/rising.lua) : le jeu écarte tout
	-- « inconscient » de ses cibles au corps à corps (actor.lua:1665)
	for _, body in ipairs(owner.rising and owner.rising.bodies or {}) do
		local npc = body.npc
		if try(npc, 'isDead') ~= true and not npc.IN_DEATH_QUEUE then
			local x, y = try(npc, 'getCenter')
			if x then
				local d = math.sqrt((x - mx) ^ 2 + (y - my) ^ 2)
				local turned = (math.atan2(y - my, x - mx) - view + pi) % (2 * pi) - pi
				if d < best and d <= reach and (d <= CATCH.on or math.abs(turned) <= cone)
					and zombie_anim.clearLine(mx, my, x, y) then
					best, found = d, npc
				end
			end
		end
	end
	return found, mx, my
end

local function unhookPlayer()
	if hooked then rawset(hooked, 'findMeleeAttackTarget', own) end
	hooked, own = nil, nil
end

local function hookPlayer(owner)
	local player = getPlayerActor and getPlayerActor()
	if player == hooked or not player then return end
	local find = player.findMeleeAttackTarget
	if type(find) ~= 'function' then return end
	unhookPlayer()
	hooked, own = player, rawget(player, 'findMeleeAttackTarget')
	player.findMeleeAttackTarget = function(self, ...)
		local boxes = package.loaded['scripts/crawl_hitbox'] -- ses zones arrêteraient le rayon
		local target, hit, x, y
		if boxes then target, hit, x, y = boxes.search(find, self, ...) else target, hit, x, y = find(self, ...) end
		if target then return target, hit, x, y end
		local ok, npc, mx, my = pcall(zombie_anim.meleeCatch, owner, self)
		if ok and npc then return npc, nil, mx, my end
		return target, hit, x, y
	end
end

--- Une image de jeu. owner : le contrôleur. dt = 0 (pause) ne change rien.
function zombie_anim.update(owner, dt)
	if not dt or dt <= 0 then return end
	clock, frame = clock + dt, frame + 1
	local hookOk, hookErr = pcall(hookPlayer, owner)
	if not hookOk then require('scripts/log').write('[DS] melee : ' .. tostring(hookErr)) end
	local bosses = {}
	for _, b in ipairs(owner.boss and owner.boss.active or {}) do bosses[b.z] = b end
	local px, py
	if owner.getPlayerPos then
		-- le joueur peut manquer (chargement, mort) : les poses continuent sans lui
		local ok, x, y = pcall(owner.getPlayerPos, owner)
		if ok then px, py = x, y end
	end
	playerX, playerY = px, py
	if owner.currentWorldObj ~= decorWorld then
		local ok, err = pcall(readDecor, owner.currentWorldObj)
		if not ok then require('scripts/log').write('[DS] animation : ' .. tostring(err)) end
	end
	local hitsOk, hits, now, doors = pcall(doorHits, owner)
	if not hitsOk then hits, now, doors = nil, nil, nil end
	require('scripts/grenades').update(owner, dt) -- avant les poses, qui le lisent
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		if npc then
			local ok, err = pcall(visit, owner, z, npc, dt, bosses[z], px, py, hits, now, doors)
			if not ok then
				require('scripts/log').write('[DS] animation : ' .. tostring(err))
				if states[npc] then local st = states[npc]
					st.live, st.active, st.windup, st.leap, st.down, st.lunger = false, false
					st.stun, st.vault, st.shock = nil, nil, nil
				end
			end
		end
	end
end

--- Franchissement d'une fenêtre : 'smash', 'leap' ou nil. @param left s restantes
function zombie_anim.vaultPose(npc, phase, left)
	local st = states[npc]
	if not st then return end
	st.vault, st.vaultFor = phase, left
	if phase then st.windup, st.swipe, st.leap, st.down, st.lunger = nil, nil, nil, nil, nil end
end

--- Personne ne frappe ni ne bondit pendant ce temps : les élans en cours tombent (morsure).
-- keepDown : un bondisseur déjà au sol finit de se relever (scripts/pace.lua).
function zombie_anim.quiet(seconds, keepDown, except)
	quietUntil = max(quietUntil, clock + seconds)
	for npc, st in pairs(states) do
		if npc ~= except and (st.windup or st.leap or st.down and not keepDown) then
			st.windup, st.leap, st.down, st.lunger = nil, nil, nil, nil
			try(npc, 'setUpdated', true)
		end
	end
end

--- Sonné sur place (x, y) pendant ce temps ; sans durée : ne l'est plus.
function zombie_anim.stun(npc, seconds, x, y)
	local st = states[npc]
	if st then
		st.stun, st.stunX, st.stunY, st.sprawl, st.hit = seconds, x, y, nil, seconds and 0 or nil
		st.show = nil
	end
end

--- Écarté du joueur alors que sa place est tenue (élan, réception, sonné) : elle suit, sinon il y
--- reviendrait d'un coup.
function zombie_anim.shift(npc, dx, dy)
	local st = states[npc]
	if not st then return end
	if st.lunger and st.sx then st.sx, st.sy = st.sx + dx, st.sy + dy end
	if st.lunger and st.lx then st.lx, st.ly = st.lx + dx, st.ly + dy end
	if st.stun and st.stunX then st.stunX, st.stunY = st.stunX + dx, st.stunY + dy end
end

zombie_anim.CHARGE = 0.7 -- s : à partir de cet élan, la charge est jouée en entier

--- Image imposée à un zombie tenu sur place (morsure, scripts/bite.lua) : 'charge' (q de 0 à 1)
-- ou 'flight' (le bond) ; aim : sa direction, en radians.
function zombie_anim.show(npc, what, q, aim)
	local st = states[npc]
	if st then st.show, st.q, st.aim, st.hit = what, q, aim, nil end
end

--- Rend ce zombie à lui-même : plus d'élan, de bond, de sonnerie ni de franchissement
--- (garde-fou des zombies figés, scripts/stall_guard.lua).
function zombie_anim.release(npc)
	if package.loaded['scripts/pace'] then package.loaded['scripts/pace'].drop(npc) end
	local st = states[npc]
	if not st then return end
	st.windup, st.swipe, st.leap, st.down, st.lunger, st.stun, st.vault = nil, nil, nil, nil, nil, nil, nil
	st.sprawl, st.show = nil, nil
	try(npc, 'setUpdated', true)
end

--- En plein bond ou sonné : sa direction et sa place sont tenues ici.
function zombie_anim.locked(npc)
	local st = states[npc]
	return st ~= nil and (st.lunger and (st.windup or st.leap or st.down) or st.stun or st.vault)
		and true or false
end

--- Planche de poses d'une allure, ou nil.
zombie_anim.sheetOf = sheetOf

--- Une pose de cette planche existe-t-elle (quad du jeu, pour la dessiner soi-même) ?
function zombie_anim.quadOf(variant, name)
	local quads = quadSource or (quadLoader and quadLoader.allQuads)
	return quads and quads[variant .. '_' .. name] or nil
end

--- À appeler avant de poser une autre image sur une animation du jeu. Il choisit la sienne juste
-- avant de dessiner (pickFrame, engine/anim.lua) et, à chaque changement, écrase la nôtre : dix fois
-- par seconde, un zombie couché reparaissait debout, le temps d'une image. Choisie d'avance, elle
-- ne change plus pendant le dessin.
function zombie_anim.settle(anim)
	if type(anim.pickFrame) == 'function' then pcall(anim.pickFrame, anim) end
end

--- État d'un zombie (essais, animations suivantes).
function zombie_anim.stateOf(npc) return states[npc] end

--- Ce zombie ne prend plus de pose (amputation) ; l'élan avant le coup reste.
function zombie_anim.drop(npc)
	local st = states[npc]
	if st then st.maimed = true end
end

--- Rend à chaque zombie ses méthodes d'origine. deps = { quads } pour les essais.
function zombie_anim.reset(deps)
	unhookPlayer()
	require('scripts/grenades').reset()
	for npc, st in pairs(states) do
		st.live, st.active, st.windup, st.swipe = false, false, nil, nil
		st.leap, st.down, st.lunger, st.stun, st.vault = nil, nil, nil, nil, nil
		-- amputé : son enveloppe (maim.lua) recouvre la nôtre et doit rester
		if st.drawn and type(npc.avatar) == 'table' and not npc.__dsMaim then
			rawset(npc.avatar, 'advanceAnimations', st.ownAdvance)
		end
		if st.melee then rawset(npc, 'performMelee', st.ownMelee) end
	end
	if arcs and priorityRenderer and priorityRenderer.remove then
		pcall(priorityRenderer.remove, priorityRenderer, arcs)
	end
	arcs = nil
	states = setmetatable({}, { __mode = 'k' })
	sheets = {}
	decor, decorWorld = {}, nil
	clock, frame, seq, quietUntil = 0, 0, 0, 0
	lastLunge = -math.huge
	playerX, playerY = nil, nil
	quadSource = deps and deps.quads or nil
end

return zombie_anim
