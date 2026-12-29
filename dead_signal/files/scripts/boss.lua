-- DEAD SIGNAL — les boss du mode Vagues (Ravitaillement éloigné).
--
-- Toutes les `every` vagues, un des trois boss de boss_data.lua accompagne la vague : il
-- compte dans la vague, qui ne finit pas sans lui. Très résistant aux balles, peu au feu :
-- des cocktails Molotov sont donnés au joueur quand il arrive.
--
-- Le boss est un zombie tank du contrôleur (entrée z.boss) : la poursuite, la mêlée et la
-- mort restent celles du jeu. Ce module pose sur CETTE instance sa taille, son corps, sa
-- santé, ses résistances et son comportement. API (_reference/api_dump/) : takeDamage
-- (goon.lua 4513), initHitbox (actor.lua 760), priorityRenderer:add, state
-- canReceiveBackAttack (player_controller.lua), weapons:instantiate / addWeapon / setAmmo.
local boss = {}

local data = require('scripts/boss_data')
local config = require('scripts/config')
local log = require('scripts/log')
local hud = require('scripts/hud')
local audio_director = require('scripts/audio_director')
local zombie_types = require('scripts/zombie_types')
local boss_loot = require('scripts/boss_loot')
local world_layer = require('scripts/world_layer')

boss.PRIORITY_OFFSET = -0.38 -- avant la composition du jeu (scripts/world_layer.lua)

local function dlog(msg) log.write('[boss] ' .. tostring(msg)) end
local function tr(key, default) return _T and _T(key, default) or default end
local function cfg() return config.bosses or {} end

--- Texte d'un champ de boss_data, dans la langue du jeu (repli anglais).
function boss.text(def, field)
	return tr('ds_boss_' .. def.id .. '_' .. field, def[field].en)
end

-- --- Règles pures (testées seules) ------------------------------------------

function boss.isBossWave(wave, c)
	c = c or cfg()
	local first, every = c.first or 5, c.every or 10
	if c.enabled == false or every < 1 or not wave then return false end
	return wave >= first and (wave - first) % every == 0
end

--- Tirage d'une espèce : jamais deux fois la même d'affilée.
function boss.pick(rng, last)
	local pool = {}
	for _, def in ipairs(data.list) do
		if def.id ~= last and not (cfg().disabled or {})[def.id] then pool[#pool + 1] = def end
	end
	if #pool == 0 then return nil end
	return pool[math.min(#pool, 1 + math.floor(rng() * #pool))]
end

--- L'attaquant est-il dans le dos ? (lx, ly) : regard du boss.
function boss.fromBehind(lx, ly, dx, dy)
	local d = math.sqrt(dx * dx + dy * dy)
	if d < 1e-6 then return false end
	return (lx * dx + ly * dy) / d < -0.35
end

--- Dégâts à passer au jeu pour un coup reçu. Modifie l'état `b` (feu, carapace, ponte).
-- @param kind 'bullet' | 'fire' | 'explosion' | 'melee'
-- @param behind vrai si le coup vient du dos
-- @return dégâts entiers (les fractions s'accumulent dans b.rest)
function boss.damage(b, amount, kind, behind)
	local c, def, p = cfg(), b.def, b.def.params
	if not amount or amount <= 0 then return 0 end
	local scaled
	if kind == 'fire' then
		-- plafonné par seconde : le nombre de flammes sous ses pieds ne compte pas
		scaled = math.min(amount * (c.fireMult or 6), b.fireBudget)
		b.fireBudget = b.fireBudget - scaled
		b.burned, b.sinceFire = b.burned + scaled, 0
		if b.cloudy and p.spores then b.cloudOff = p.spores.clear end
	else
		local mult = kind == 'explosion' and (c.explosionMult or 0.6)
			or kind == 'melee' and (c.meleeMult or 0.1) or (c.bulletMult or 0.1)
		-- les noms de phase sont propres à chaque attaque : ils désignent la faille
		if b.phase == 'stun' then mult = mult * p.charge.stunned
		elseif b.phase == 'swell' then mult = mult * p.open
		elseif b.phase == 'stuck' then mult = mult * p.open end
		if p.front and kind == 'bullet' then
			if b.broken then mult = mult * p.broken
			elseif not behind then mult = mult * p.front end
		end
		if (b.cloudOff or 0) > 0 then mult = mult * p.spores.bare end
		scaled = amount * mult
	end
	if b.phase == 'swell' then b.taken = (b.taken or 0) + scaled end
	b.rest = (b.rest or 0) + scaled
	local whole = math.floor(b.rest)
	b.rest = b.rest - whole
	return whole
end

--- Fiche d'un boss vivant : l'état que lisent damage() et les comportements.
function boss.newState(def, maxHealth)
	return { def = def, maxHealth = maxHealth, phase = 'chase', t = 0, cooldown = 4,
		fireBudget = maxHealth / (cfg().burnSeconds or 7), burned = 0, sinceFire = 99,
		cloudOff = 0, idle = 3, rest = 0, tick = 0 }
end

-- --- Dans la partie ----------------------------------------------------------

local function try(npc, method, ...)
	if not (npc and npc[method]) then return nil end
	local ok, a, b = pcall(npc[method], npc, ...)
	if ok then return a, b end
	return nil
end

local function alive(npc) return npc ~= nil and not try(npc, 'isDead') end

local function sound(b, kind, x, y, npc)
	pcall(audio_director.play, data.soundName(b.def.id, kind), x, y, npc, 1)
end

local function setPace(owner, z, pace)
	z.actor.__dsPace = pace
	-- immobile exprès : les gardes-fous ne le remettent pas en route (stall_guard)
	z.actor.__dsHold = pace == 0 or nil
	owner:setZombiePace(z.actor, z.category, z.wave, true)
end

local function playerActorNow()
	return getPlayerActor and getPlayerActor() or nil
end

local function hurtPlayer(player, share, source)
	if not (player and player.takeDamage and player.getMaxHealth) then return end
	pcall(function()
		player:takeDamage(math.max(1, math.floor(player:getMaxHealth() * share * (config.zombieDamageFactor or 1) + 0.5)),
			actor.DAMAGE_TYPE.FIRE, source, nil)
	end)
end

--- Vrai si aucun mur ne sépare les deux points. Sans raycast : faux (pas de saut).
local function clearLine(player, x1, y1, x2, y2)
	local mask = world and world.BITMASK_WORLD
		or game and game.worldObject and game.worldObject.BITMASK_WORLD
	if not (mask and player and player.runGenericRaycastNoObject) then return false end
	local ok, hit = pcall(player.runGenericRaycastNoObject, player, x1, y1, x2, y2,
		try(player, 'getVirtualHeight') or 0, 0, mask)
	return ok and type(hit) == 'table' and (hit.fraction == nil or hit.fraction >= 1)
end

local DAMAGE_KINDS = { BULLET = 'bullet', FIRE = 'fire', EXPLOSION = 'explosion', MELEE = 'melee',
	LETHAL = 'melee' }

local function kindOf(damageType)
	for name, kind in pairs(DAMAGE_KINDS) do
		if actor and actor.DAMAGE_TYPE and damageType == actor.DAMAGE_TYPE[name] then return kind end
	end
	return 'bullet'
end

local function wrapDamage(owner, z, b)
	local npc = z.actor
	local original = npc.takeDamage
	npc.takeDamage = function(self, amount, damageType, attacker, inflictor)
		local ok, dealt, kind = pcall(function()
			local k = kindOf(damageType)
			local behind = false
			if attacker and attacker ~= self then
				local ax, ay = try(attacker, 'getCenter')
				local x, y = try(self, 'getCenter')
				local lx, ly = try(self, 'getLookNormal')
				if ax and x and lx then behind = boss.fromBehind(lx, ly, ax - x, ay - y) end
			end
			local done = boss.damage(b, amount, k, behind)
			return done, k
		end)
		if not ok then return original(self, amount, damageType, attacker, inflictor) end
		if owner.director and owner.director.noteActivity then owner.director:noteActivity() end
		if dealt <= 0 then return end
		if b.hurtWait == nil or b.hurtWait <= 0 then
			b.hurtWait = 0.9
			local x, y = try(self, 'getCenter')
			sound(b, 'hurt', x, y, self)
		end
		-- la mêlée assommerait le boss : elle blesse comme une balle
		if kind == 'melee' and actor and actor.DAMAGE_TYPE then
			damageType = actor.DAMAGE_TYPE.BULLET
		end
		return original(self, dealt, damageType, attacker, inflictor)
	end
end

local function setup(owner, state, z, def)
	local npc = z.actor
	z.boss = def.id
	npc.__dsBoss = def.id
	zombie_types.applyVisual(npc, z.category)
	-- corps de zombie, quelle que soit sa taille : plus large, il s'accrochait aux angles

	local waves = config.waves
	local growth = math.min(1 + (waves.healthMultSlope or 0) * (z.wave - 1), waves.healthMultCap or 3)
	local hp = math.floor(def.hp * growth * (cfg().healthMult or 1) + 0.5)
	pcall(function() npc:setMaxHealth(hp) npc:setHealth(hp) end)
	local player = playerActorNow()
	local max = player and try(player, 'getMaxHealth') or 100
	npc.meleeDamage = math.floor(max * def.damage * (config.zombieDamageFactor or 1) + 0.5)
	npc.meleeRange = 46

	local b = boss.newState(def, hp)
	b.z = z
	wrapDamage(owner, z, b)
	-- ni assommé, ni renversé, ni étranglé par surprise
	for _, method in ipairs({ 'knockUnconscious', 'onKicked', 'goToTripped', 'queueTripAttempt',
		'onHitTaser', 'onHitTaserMine', 'onHitTranquilizer', 'onTranquilized' }) do
		npc[method] = function() end
	end
	npc.attemptTalk = function() end
	setPace(owner, z, def.pace)
	state.active[#state.active + 1] = b
	local x, y = try(npc, 'getCenter')
	sound(b, 'spawn', x, y, npc)
	hud.message(string.format(tr('ds_boss_arrives', '%s is here'), boss.text(def, 'name'))
		.. ' — ' .. boss.text(def, 'weak'), 6, nil, { danger = true })
	dlog(def.id .. ' arrive, vague ' .. tostring(z.wave) .. ', santé ' .. hp)
end

--- Cocktails Molotov : jusqu'à `count` dans la main du joueur.
function boss.giveMolotovs(count)
	local player = playerActorNow()
	if not (player and weapons and weapons.instantiate and player.addWeapon) then return false end
	local ok, err = pcall(function()
		local weapon = player:getWeaponByID('molotov')
		local have = weapon and player:getAmmo('molotov') or 0
		if not weapon then
			weapon = weapons:instantiate('molotov')
			if weapon.setOwner then weapon:setOwner(player) end
			player:addWeapon(weapon, false, nil, nil, true)
		end
		player:setAmmo('molotov', math.max(have, math.min(count, weapon.maxAmmo or 2)))
	end)
	if not ok then dlog('molotov non donné : ' .. tostring(err)) end
	return ok
end

local function molotovCount()
	local player = playerActorNow()
	if not player then return 1 end
	if not try(player, 'getWeaponByID', 'molotov') then return 0 end
	return try(player, 'getAmmo', 'molotov') or 0
end

-- --- Comportements -----------------------------------------------------------

local function phase(b, name, time) b.phase, b.t = name, time or 0 end

local function walled(x1, y1, x2, y2)
	local turrets = package.loaded['scripts/turrets']
	return turrets and turrets.walled and turrets.walled(x1, y1, x2, y2) or false
end

local BEHAVE = {}

--- Allure de marche : une carapace fendue l'allège.
local function cruise(b)
	return b.def.pace * (b.broken and b.def.params.brokenPace or 1)
end

--- La charge du Boucher (Blindé, carapace fendue) : visée, ruée, puis sonné.
local function charge(owner, b, ctx)
	local p = b.def.params.charge
	if b.phase == 'chase' then
		if b.broken and ctx.hunting and b.cooldown <= 0 and ctx.dist > p.min and ctx.dist < p.max
			and ctx.sees() and not walled(ctx.x, ctx.y, ctx.px, ctx.py) then
			phase(b, 'aim', p.telegraph)
			b.tx, b.ty = ctx.px, ctx.py
			setPace(owner, b.z, 0)
			sound(b, 'attack', ctx.x, ctx.y, ctx.npc)
		end
	elseif b.phase == 'aim' then
		b.tx, b.ty = ctx.px, ctx.py -- la ligne suit le joueur
		if b.t <= 0 then
			phase(b, 'charge', p.time)
			setPace(owner, b.z, p.rush)
		end
	elseif b.phase == 'charge' then
		local hit = ctx.dist <= p.reach and (ctx.dist < 32 or ctx.sees()) -- pas à travers un mur
		if hit then hurtPlayer(ctx.player, p.hit, ctx.npc) end
		if hit or b.t <= 0 then
			phase(b, 'stun', p.stun)
			setPace(owner, b.z, 0)
			ctx.npc.canPerformMelee = function() return false end
		end
	elseif b.phase == 'stun' and b.t <= 0 then
		ctx.npc.canPerformMelee = nil
		phase(b, 'chase')
		b.cooldown = p.every
		setPace(owner, b.z, cruise(b))
	end
end

local function hatch(owner, b, ctx)
	local p, living = b.def.params, 0
	b.brood = b.brood or {}
	for i = #b.brood, 1, -1 do
		if alive(b.brood[i]) then living = living + 1 else table.remove(b.brood, i) end
	end
	for i = 1, math.min(p.brood, p.maxBrood - living) do
		local angle = i * 2.1
		local entry = owner:spawnZombieAt('sprinter', ctx.x + math.cos(angle) * 18,
			ctx.y + math.sin(angle) * 18)
		if entry then b.brood[#b.brood + 1] = entry.actor end
	end
	b.hatched = true
end

--- Le nuage du Brumeux (Couveuse) : après une ponte ou sous la moitié de sa santé.
local function spores(b, ctx, dt)
	local p = b.def.params.spores
	if not p then return end
	if not b.cloudy then
		local health = try(ctx.npc, 'getHealth')
		if not (b.hatched or health and health < b.maxHealth * p.below) then return end
		b.cloudy = true
		hud.message(tr('ds_boss_cloud', 'A spore cloud wraps her: fire burns it away'), 3)
	end
	b.cloudOff = math.max(0, b.cloudOff - dt)
	if b.cloudOff > 0 then return end
	b.tick = b.tick + dt
	if b.tick >= p.tick then
		b.tick = 0
		if ctx.dist <= p.radius and ctx.sees() then
			hurtPlayer(ctx.player, p.dps * p.tick, ctx.npc)
		end
	end
end

function BEHAVE.brood(owner, b, ctx, dt)
	local p = b.def.params
	spores(b, ctx, dt)
	if b.phase == 'chase' then
		if b.cooldown <= 0 then
			phase(b, 'swell', p.swell)
			b.taken = 0
			setPace(owner, b.z, 0.15)
			zombie_types.setSwell(ctx.npc, 1.2)
			sound(b, 'attack', ctx.x, ctx.y, ctx.npc)
		end
		return
	end
	local stopped = (b.taken or 0) >= b.maxHealth * p.interrupt
	if stopped or b.t <= 0 then
		if not stopped then hatch(owner, b, ctx)
		else hud.message(tr('ds_boss_interrupted', 'Hatch stopped'), 2) end
		zombie_types.setSwell(ctx.npc, 1)
		phase(b, 'chase')
		b.cooldown = p.every
		setPace(owner, b.z, b.def.pace)
	end
end

local function haste(owner, b, factor)
	for _, other in ipairs(owner.zombies) do
		if not other.boss and alive(other.actor) then setPace(owner, other, factor) end
	end
	b.hasting = factor > 1 and b.def.params.toll.hasteTime or nil
end

function BEHAVE.armor(owner, b, ctx)
	local p = b.def.params
	if not b.broken and b.burned >= b.maxHealth * p.crack then
		b.broken = true
		b.cooldown = math.min(b.cooldown, 2) -- la charge suit de près
		setPace(owner, b.z, cruise(b))
		sound(b, 'attack', ctx.x, ctx.y, ctx.npc)
		hud.message(tr('ds_boss_armor_broken', 'The armour cracks: shoot!'), 3)
	-- jamais au milieu d'une charge
	elseif b.broken and p.reseal and b.phase == 'chase' and b.sinceFire >= p.reseal then
		b.broken, b.burned = false, 0
		setPace(owner, b.z, cruise(b))
		hud.message(tr('ds_boss_armor_sealed', 'The armour knits shut: burn it again!'), 3)
	end
	if p.charge then charge(owner, b, ctx) end
end

function BEHAVE.leap(owner, b, ctx)
	local p = b.def.params
	if b.phase == 'chase' then
		if ctx.hunting and b.cooldown <= 0 and ctx.dist > p.min and ctx.dist < p.max and ctx.sees() then
			phase(b, 'crouch', p.telegraph)
			b.tx, b.ty = ctx.px, ctx.py
			setPace(owner, b.z, 0)
			sound(b, 'attack', ctx.x, ctx.y, ctx.npc)
		end
	elseif b.phase == 'crouch' then
		if b.t <= 0 then
			-- la marque était sous les pieds du joueur, en vue du boss : sol praticable
			-- pas de bond à travers une barricade : il retombe sur place
			local turrets = package.loaded['scripts/turrets']
			if turrets and turrets.walled(ctx.x, ctx.y, b.tx, b.ty) then b.tx, b.ty = ctx.x, ctx.y end
			b.fx, b.fy = ctx.x, ctx.y
			phase(b, 'leap', p.air)
		end
	elseif b.phase == 'leap' then
		-- le bond se voit : le corps file jusqu'à la marque au lieu d'y apparaître
		local q = math.min(1, 1 - b.t / p.air)
		pcall(function() ctx.npc.body:setPosition(b.fx + (b.tx - b.fx) * q, b.fy + (b.ty - b.fy) * q) end)
		try(ctx.npc, 'setVelocity', 0, 0)
		try(ctx.npc, 'setUpdated', true)
		if q >= 1 then
			local dx, dy = ctx.px - b.tx, ctx.py - b.ty
			-- un mur protège, sauf si la marque est à ses pieds
			local near = dx * dx + dy * dy
			local landed = near <= p.radius * p.radius
				and (near < 24 * 24 or clearLine(ctx.player, b.tx, b.ty, ctx.px, ctx.py))
			if landed then hurtPlayer(ctx.player, p.hit, ctx.npc) end
			local toll = p.toll
			if toll then
				sound(b, 'attack', b.tx, b.ty, ctx.npc)
				if not landed and dx * dx + dy * dy <= toll.radius * toll.radius
					and clearLine(ctx.player, b.tx, b.ty, ctx.px, ctx.py) then
					hurtPlayer(ctx.player, toll.hit, ctx.npc)
				end
				haste(owner, b, toll.haste)
			end
			b.wave = { x = b.tx, y = b.ty, t = 0.5, radius = toll and toll.radius or p.radius }
			phase(b, 'stuck', p.stuck)
		end
	elseif b.phase == 'stuck' and b.t <= 0 then
		phase(b, 'chase')
		b.cooldown = p.every
		setPace(owner, b.z, b.def.pace)
	end
end

-- --- Dessin --------------------------------------------------------------

local cloudImage
--- Nuage de spores en grains (kit.cloud), peint au premier besoin.
local function sporeCloud()
	if cloudImage == nil then
		local ok, image = pcall(function() return require('scripts/fungus_kit').cloud(love, 64, 11, 0.22) end)
		cloudImage = ok and image or false
	end
	return cloudImage
end

--- signal : les seuls traits qui doivent rester lisibles dans le noir (visée, onde, santé).
-- part : 'ground' (visées et ondes), 'air' (nuage et santé), nil : tout.
local function drawBossFrame(g, b, signal, part)
	local npc = b.z.actor
	local x, y = try(npc, 'getCenter')
	if not x then return end
	local p = b.def.params
	local cloud = p.spores
	if part ~= 'ground' and not signal and b.cloudy and b.cloudOff <= 0 then
		for i = 1, 9 do
			local a = i * 0.698 + (b.clock or 0) * (i % 2 == 0 and 0.5 or -0.4)
			local r = cloud.radius * (0.35 + 0.05 * (i % 4))
			local grain = sporeCloud()
			g.setColor(186, 194, 96, 190)
			if grain then
				local s = cloud.radius * 0.84 / 64
				g.draw(grain, x + math.cos(a) * r, y + math.sin(a) * r, i + a * 0.3, s, s, 32, 32)
			end
		end
		g.setColor(200, 205, 110, 90)
		g.setLineWidth(1)
		g.circle('line', x, y, cloud.radius, 40)
	end
	if part == 'air' then
		-- rien au sol ici
	elseif b.phase == 'aim' then
		g.setColor(255, 60, 40, 150)
		g.setLineWidth(10 * (1 - math.max(0, b.t) / p.charge.telegraph) + 2)
		g.line(x, y, b.tx, b.ty)
	elseif b.phase == 'crouch' or b.phase == 'leap' then
		g.setColor(255, 60, 40, 150)
		g.setLineWidth(2)
		g.circle('line', b.tx, b.ty, p.radius, 32)
		local filled = b.phase == 'leap' and 1 or 1 - math.max(0, b.t) / p.telegraph
		g.circle('line', b.tx, b.ty, p.radius * filled, 32)
	end
	-- la portée de l'onde se lit avant le bond : deux cercles à fuir
	if part ~= 'air' and p.toll and (b.phase == 'crouch' or b.phase == 'leap') then
		g.setColor(255, 200, 90, 130)
		g.setLineWidth(2)
		g.circle('line', b.tx, b.ty, p.toll.radius, 48)
	end
	if b.wave and part ~= 'air' then
		g.setColor(255, 225, 170, math.floor(220 * b.wave.t / 0.5))
		g.setLineWidth(4)
		g.circle('line', b.wave.x, b.wave.y, b.wave.radius * (1 - b.wave.t / 0.6), 48)
	end
	if part == 'ground' then return end
	-- barre de santé, dorée tant que la faille est ouverte
	local health = try(npc, 'getHealth') or 0
	local open = b.phase == 'stun' or b.phase == 'stuck' or b.phase == 'swell' or b.broken
		or b.cloudOff > 0
	if not signal then
		g.setColor(0, 0, 0, 180)
		g.rectangle('fill', x - 25, y - 42, 50, 6)
	end
	g.setColor(open and 255 or 200, open and 200 or 40, 40, 235)
	g.rectangle('fill', x - 24, y - 41, 48 * math.max(0, math.min(1, health / b.maxHealth)), 4)
end

local function ensureDrawer(state)
	if state.drawer or state.drawFailed then return end
	if not (priorityRenderer and priorityRenderer.add) then return end
	local function paint(part)
		if state.drawFailed or #state.active == 0 then return end
		local g = love.graphics
		local ok, err = pcall(function()
			local width = g.getLineWidth()
			local shader = g.getShader and g.getShader()
			if g.setShader then g.setShader() end
			for _, b in ipairs(state.active) do
				drawBossFrame(g, b, false, part)
				world_layer.emissive(g, function(pen) drawBossFrame(pen, b, true, part) end, part == 'ground')
			end
			if g.setShader then g.setShader(shader) end
			g.setLineWidth(width)
			g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
		end)
		if not ok then state.drawFailed = true dlog('dessin abandonné : ' .. tostring(err)) end
	end
	local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 100
	local ok, objects = pcall(world_layer.attach, priorityRenderer, {
		{ base + boss.PRIORITY_OFFSET, 'air' }, { world_layer.GROUND, 'ground' } }, paint)
	if ok then
		state.drawer, state.drawers = objects[1], objects
	else
		state.drawFailed = true
	end
end

-- --- Cycle de vie ------------------------------------------------------------

function boss.reset(owner)
	boss_loot.reset(owner)
	local state = owner.boss
	if not state then return end
	if state.drawer and priorityRenderer and priorityRenderer.remove then
		world_layer.detach(priorityRenderer, state.drawers)
	end
	owner.boss = nil
end

--- Nouvelle partie. Sans le mutator Ravitaillement éloigné (sauf cfg.anyWaves) : rien.
function boss.attach(owner, seed)
	boss.reset(owner)
	local c = cfg()
	if c.enabled == false or not owner.director then return false end
	if not (c.anyWaves or owner.features and owner.features.scavenge) then return false end
	owner.boss = { rng = owner.makeRng((seed * 53 + 29) % 2147483647), active = {}, wait = 0 }
	-- la vague du boss n'est pas en plus une vague spéciale
	if owner.director.special then owner.director.special.skip = boss.isBossWave end
	return true
end

local function guarded(owner, what, body)
	local ok, err = pcall(body)
	if not ok then
		dlog(what .. ' ERREUR, boss abandonnés : ' .. tostring(err))
		local loot = owner.bossLoot
		owner.bossLoot = nil
		boss.reset(owner)
		owner.bossLoot = loot
	end
end

function boss.onEvent(owner, ev)
	local state = owner.boss
	if not state then return end
	if state.manual then return end -- boss du mutator Debug : aucune vague de boss
	guarded(owner, 'evenement', function()
		if ev.type == 'wave_end' then
			if boss.isBossWave((ev.wave or 0) + 1) then
				boss.giveMolotovs(cfg().molotovs or 2)
				hud.message(tr('ds_boss_coming',
					'Something big is coming. Molotovs: fire hurts it.'), 5, nil, { danger = true })
			end
		elseif ev.type == 'wave_start' and boss.isBossWave(ev.wave) then
			local def = boss.pick(state.rng, state.last)
			if def then
				state.pending, state.last, state.wait, state.tries = def, def.id, 2, 0
				boss.giveMolotovs(cfg().molotovs or 2)
			end
		end
	end)
end

--- Mutator Debug : ce boss arrive maintenant, même hors « Ravitaillement éloigné ».
function boss.summon(owner, id)
	local def = data.byID[id]
	if not (def and owner.director) then return false end
	owner.boss = owner.boss or { rng = owner.makeRng(29), active = {}, wait = 0, manual = true }
	local state = owner.boss
	state.pending, state.wait, state.tries = def, 0, 0
	boss.giveMolotovs(cfg().molotovs or 2)
	return true
end

local function spawnPending(owner, state, dt)
	state.wait = state.wait - dt
	if state.wait > 0 then
		if owner.director.noteActivity then owner.director:noteActivity() end
		return
	end
	state.wait, state.tries = 1, state.tries + 1
	local count = #(owner.spawnPoints or {})
	local entry = count > 0 and owner:spawnZombie('tank', 1 + math.floor(state.rng() * count) % count)
	if entry then
		local def = state.pending
		state.pending = nil
		setup(owner, state, entry, def)
	elseif state.tries >= 30 then
		dlog('aucun point d\'arrivée : ' .. state.pending.id .. ' abandonné')
		state.pending = nil
	end
end

local function updateBoss(owner, state, b, dt, player, px, py)
	local npc = b.z.actor
	local x, y = try(npc, 'getCenter')
	if not x then return end
	b.clock = (b.clock or 0) + dt
	b.t, b.cooldown = b.t - dt, b.cooldown - dt
	b.sinceFire = b.sinceFire + dt
	b.hurtWait = b.hurtWait and b.hurtWait - dt
	local rate = b.maxHealth / (cfg().burnSeconds or 7)
	b.fireBudget = math.min(rate * 0.5, b.fireBudget + rate * dt)
	if b.wave then
		b.wave.t = b.wave.t - dt
		if b.wave.t <= 0 then b.wave = nil end
	end
	if b.hasting then
		b.hasting = b.hasting - dt
		if b.hasting <= 0 then haste(owner, b, 1) end
	end
	-- un dos qui ne s'égorge pas : posé sur chaque état que le boss traverse
	local st = try(npc, 'getState')
	if st and not rawget(st, 'canReceiveBackAttack') then
		st.canReceiveBackAttack = function() return false end
	end
	b.idle = b.idle - dt
	if b.idle <= 0 then
		b.idle = 5 + 3 * state.rng()
		sound(b, 'idle', x, y, npc)
	end
	if not px then return end
	local dx, dy = px - x, py - y
	local ctx = { npc = npc, player = player, x = x, y = y, px = px, py = py,
		dist = math.sqrt(dx * dx + dy * dy),
		sees = function() return clearLine(player, x, y, px, py) end }
	-- Sa proie est choisie comme celle des autres infectés (turrets.think) : occupé sur un
	-- mur, une barrière ou l'émetteur, il ne lance rien contre le joueur.
	local target = b.z.turretTarget
	ctx.hunting = not target or target.waypoint == true
	BEHAVE[b.def.behavior](owner, b, ctx, dt)
end

function boss.update(owner, dt)
	boss_loot.update(owner, dt)
	local state = owner.boss
	if not state or dt <= 0 then return end
	guarded(owner, 'mise à jour', function()
		if state.pending then spawnPending(owner, state, dt) end
		if #state.active == 0 then return end
		ensureDrawer(state)
		local player = playerActorNow()
		local px, py = owner:getPlayerPos()
		local present = {}
		for _, z in ipairs(owner.zombies) do present[z] = true end
		for i = #state.active, 1, -1 do
			local b = state.active[i]
			if present[b.z] and alive(b.z.actor) then
				updateBoss(owner, state, b, dt, player, px, py)
			else
				table.remove(state.active, i)
			end
		end
		-- à court de feu devant un boss : un cocktail revient de temps en temps
		if #state.active > 0 and molotovCount() == 0 then
			state.dry = (state.dry or 0) + dt
			if state.dry >= (cfg().resupply or 30) then
				state.dry = 0
				boss.giveMolotovs(1)
				hud.message(tr('ds_boss_molotov', 'A Molotov at your belt'), 2)
			end
		else
			state.dry = 0
		end
	end)
end

--- Pour la mini-carte : centres { x1, y1, ... } des boss en vie, dans `out` (réutilisé).
function boss.mapPoints(owner, out)
	local n = 0
	for _, b in ipairs(owner.boss and owner.boss.active or {}) do
		local npc = b.z.actor
		if alive(npc) then
			local x, y = try(npc, 'getCenter')
			if x then out[n + 1], out[n + 2], n = x, y, n + 2 end
		end
	end
	for _, l in ipairs(owner.bossLoot and owner.bossLoot.list or {}) do
		out[n + 1], out[n + 2], n = l.x, l.y, n + 2
	end
	for i = #out, n + 1, -1 do out[i] = nil end
	return out
end

function boss.onKill(owner, z)
	local state = owner.boss
	if not (state and z and z.boss) then return end
	local def = data.byID[z.boss]
	if not def then return end
	guarded(owner, 'mort', function()
		for i = #state.active, 1, -1 do
			local b = state.active[i]
			if b.z == z then
				local x, y = try(z.actor, 'getCenter')
				sound(b, 'death', x, y)
				if b.hasting then haste(owner, b, 1) end
				table.remove(state.active, i)
			end
		end
		if owner.director then owner.director.score = (owner.director.score or 0) + def.score end
		hud.message(string.format(tr('ds_boss_down', '%s is down — +%d'), boss.text(def, 'name'),
			def.score), 4)
		-- Le butin reste sur le cadavre ; à défaut (panne), le largage habituel.
		local x, y = try(z.actor, 'getCenter')
		if not (x and boss_loot.drop(owner, def, x, y)) and owner.spawnSupplyDrop then
			owner:spawnSupplyDrop()
		end
	end)
end

return boss
