-- DRONE : ce que les ennemis font au drone en vol. Armés : ils tirent. Sans arme et
-- infectés : un coup après un élan. Cracheurs : un jet. Touché, le drone est détruit.
-- Le tireur se tourne, met en joue et tire avec SON arme (le tir du jeu : éclair, son,
-- douille, balle au canon). Le drone n'étant pas un objet physique, c'est le mod qui décide
-- s'il est touché ; la balle du jeu part à côté quand elle rate. Si le joueur ou un autre
-- personnage se trouve dans l'axe, aucune balle réelle : éclair, son et traînée seulement.
local config = require('scripts/config')
local enemies = require('scripts/enemies')
local threats = {}

local function distance(x1, y1, x2, y2) return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) end

--- L'arme à feu de l'ennemi, nil pour une arme blanche, des poings ou un infecté.
local function firearm(npc)
	if enemies.category(npc) then return nil end
	local weapon = enemies.call(npc, 'getWeapon')
	if weapon and (tonumber(weapon.magSize) or 0) > 0 then return weapon end
end

--- Comment cet ennemi s'en prend au drone.
-- `perched` : accroché au mur, seul un tireur à bout portant peut l'atteindre (nil sinon).
function threats.kind(npc, silent, perched)
	if perched then
		local weapon = firearm(npc)
		if not weapon then return nil end
		return { name = 'shot', reach = config.perchShotRange, windup = config.perchShotDelay,
			fov = config.enemyFov, weapon = weapon }
	end
	local mode = silent == 'fast' and 'fast' or silent and 'silent' or 'normal'
	local category = enemies.category(npc)
	local weapon = firearm(npc)
	if weapon then
		return { name = 'shot', reach = config.shootRange[mode], windup = config.shootReaction[mode],
			fov = config.enemyFov, weapon = weapon }
	end
	if category == 'spitter' then
		return { name = 'spit', reach = config.spitRange, windup = config.spitWindup, fov = config.enemyFov }
	end
	local boss = category and category:match('^boss_')
	local reach = category == 'boss_ecorche' and config.leapReach
		or (boss or category == 'tank') and config.bigReach or config.meleeReach
	return { name = 'melee', reach = reach, fov = config.meleeFov,
		windup = (boss or category == 'tank') and config.bigWindup or config.meleeWindup }
end

--- En chasse derrière le joueur : on ne l'arrête pas et on ne le détourne pas.
local function hunting(npc)
	return enemies.chasing(npc) or (enemies.category(npc) ~= nil and npc.__dsSenses == false)
end

--- Arrêté, tourné vers le drone. Le jeu efface cette orientation à chaque image : rien
-- à défaire quand l'ennemi abandonne.
local function hold(npc, x, y, d)
	if hunting(npc) then return end
	enemies.hold(npc)
	enemies.call(npc, 'setTargetViewAngleOverride', math.deg(math.atan2(d.y - y, d.x - x)) % 360)
end

local function fireSound(weapon, x, y)
	pcall(function()
		local name = weapon.getFireSound and weapon:getFireSound() or weapon.fireSound
		if name then sound:playWorld(name, nil, x, y) end
	end)
end

--- Met l'arme en joue, avec l'animation du jeu.
local function aim(npc)
	pcall(function()
		if npc.aimAnimation then npc.avatar:setAnimation(npc.aimAnimation, 1, tdas.ANIMATION_TYPES.LOOP) end
	end)
end

--- Abandon : la posture de repos du jeu.
local function lower(npc, entry)
	if entry.kind ~= 'shot' or not enemies.alive(npc) or enemies.chasing(npc) then return end
	enemies.call(npc, 'goToAimAnimation')
end

local function inAxis(x, y, axis, px, py, m)
	local gap = distance(x, y, px, py)
	if gap < 1 or gap > 900 then return false end
	local diff = math.atan2(py - y, px - x) - axis
	diff = math.abs(math.atan2(math.sin(diff), math.cos(diff)))
	return diff <= math.rad(config.shotCorridor) + math.atan(16 / gap) and m.clearLine(x, y, px, py, true)
end

--- Une vraie balle partirait-elle sur quelqu'un ?
local function clearShot(ctx, npc, x, y)
	local axis = math.atan2(ctx.d.y - y, ctx.d.x - x)
	if ctx.player then
		local px, py = ctx.player:getCenter()
		if inAxis(x, y, axis, px, py, ctx.map) then return false end
	end
	for _, other in ipairs(ctx.list) do
		if other.actor ~= npc and inAxis(x, y, axis, other.x, other.y, ctx.map) then return false end
	end
	return true
end

--- Le tir du jeu, dans l'axe du drone (décalé de `spread` degrés quand il rate).
-- Rend false si l'arme ne peut pas tirer maintenant.
local function fire(ctx, npc, weapon, x, y, spread, tx, ty, safe)
	if not safe or type(npc.fireWeapon) ~= 'function' then
		ctx.fx('tracer', { x1 = x, y1 = y, x2 = tx, y2 = ty })
		ctx.fx('muzzle', { x = x, y = y })
		fireSound(weapon, x, y)
		return true
	end
	if (tonumber(weapon.mag) or 1) <= 0 or enemies.call(npc, 'getCanFireWeapon') == false then return false end
	local view = enemies.call(npc, 'getViewAngle')
	if view then enemies.call(npc, 'setViewAngle', (view + spread) % 360) end
	local ok = pcall(npc.fireWeapon, npc)
	if view then enemies.call(npc, 'setViewAngle', view) end
	if not ok then return false end
	enemies.call(weapon, 'applyFireCooldown')
	ctx.fx('muzzle', { x = x, y = y })
	return true
end

--- Rend true si ce tir touche le drone.
local function shoot(ctx, npc, kind, entry, x, y, gap)
	local d = ctx.d
	local facing = enemies.facing(npc, d.x, d.y)
	if not facing or facing > math.rad(config.shotFacing) then return false end
	local shots = (entry.shots or 0) + 1
	-- Le premier coup rate toujours : il prévient.
	local chance = (ctx.moving and config.shotHitMoving or config.shotHit) * (1 - 0.5 * gap / kind.reach)
	local hit = shots > 1 and math.random() < chance
	local side = math.random() < 0.5 and -1 or 1
	local spread = hit and 0 or side * (5 + math.random() * 5)
	local off = math.tan(math.rad(spread)) * gap
	local nx, ny = -(d.y - y) / math.max(1, gap), (d.x - x) / math.max(1, gap)
	if not fire(ctx, npc, kind.weapon, x, y, spread, d.x + nx * off, d.y + ny * off,
		clearShot(ctx, npc, x, y)) then return false end
	entry.shots, entry.wait, entry.aimIn = shots, config.shotDelay, 0.4
	return hit
end

--- Les jets en vol. Rend true si l'un d'eux touche le drone.
function threats.spits(state, d, m, dt)
	local hit = false
	for i = #state.spits, 1, -1 do
		local shot = state.spits[i]
		local step = math.min(config.spitSpeed * dt, shot.left)
		local nx, ny = shot.x + shot.dx * step, shot.y + shot.dy * step
		local alive = m.passable(shot.x, shot.y, nx, ny, true)
		shot.x, shot.y, shot.left = nx, ny, shot.left - step
		if alive and (d.status == 'flying' or d.status == 'hover') and distance(nx, ny, d.x, d.y) <= config.spitHit then
			hit, alive = true, false
		end
		if not alive or shot.left <= 0 then table.remove(state.spits, i) end
	end
	return hit
end

--- Un pas de jeu en vol. ctx : state, d, map, list, player, dt, silent, moving, fx, sound,
-- alarm(x, y). Rend 'shot' si le drone est détruit.
function threats.update(ctx)
	local state, d, m, dt = ctx.state, ctx.d, ctx.map, ctx.dt
	local seen = {}
	if threats.spits(state, d, m, dt) then return 'shot' end
	for _, enemy in ipairs(ctx.list) do
		local npc, x, y = enemy.actor, enemy.x, enemy.y
		-- Celui qui chasse le joueur ne s'occupe pas du drone.
		if not state.stuns[npc] and npc.__dsDormant ~= true and not hunting(npc) then
			local kind = threats.kind(npc, ctx.silent, ctx.perched)
			local entry = state.attacks[npc]
			local gap = distance(x, y, d.x, d.y)
			local off = kind and gap <= kind.reach and enemies.facing(npc, d.x, d.y)
			-- Une fois l'élan pris, il ne regarde plus que le drone.
			local sees = off and (entry ~= nil or off <= math.rad(kind.fov / 2))
				and (kind.name == 'melee' and m.passable(x, y, d.x, d.y, true) or m.clearLine(x, y, d.x, d.y, true))
			if entry and entry.rest then
				entry.rest = entry.rest - dt
				if entry.rest <= 0 then state.attacks[npc] = nil else seen[npc] = true end
			elseif sees then
				seen[npc] = true
				if not entry then
					entry = { left = kind.windup, kind = kind.name, wait = 0 }
					state.attacks[npc] = entry
					enemies.call(npc, 'attemptTalk', 'swear_startled', true)
					if kind.name == 'shot' then aim(npc) end
					-- L'élan de Dead Signal (bras levés) accompagne le coup du jeu ; pas si le
					-- joueur est à portée, ce coup-là serait pour lui.
				end
				entry.x, entry.y = x, y
				hold(npc, x, y, d)
				entry.left = entry.left - dt
				entry.wait = entry.wait - dt
				-- Le jeu peut avoir remis sa pose : on remet en joue après chaque tir.
				if entry.aimIn then
					entry.aimIn = entry.aimIn - dt
					if entry.aimIn <= 0 then entry.aimIn = nil aim(npc) end
				end
				-- Le coup de l'infecté part juste avant de porter ; pas si le joueur est à
				-- portée, ce coup-là serait pour lui.
				if kind.name == 'melee' and not entry.swung and entry.left <= config.swingLead and ctx.player then
					entry.swung = true
					local px, py = ctx.player:getCenter()
					if distance(x, y, px, py) > 96 then enemies.call(npc, 'performMelee') end
				end
				if entry.left <= 0 then
					ctx.alarm(d.x, d.y)
					d.spotted, d.gauge = true, 1
					if kind.name == 'shot' then
						if entry.wait <= 0 and shoot(ctx, npc, kind, entry, x, y, gap) then return 'shot' end
					elseif kind.name == 'melee' then
						ctx.fx('swipe', { x = x, y = y, x2 = d.x, y2 = d.y })
						return 'shot'
					else
						local dx, dy = (d.x - x) / math.max(1, gap), (d.y - y) / math.max(1, gap)
						local mx, my = x + dx * 10, y + dy * 10 -- la bouche
						state.spits[#state.spits + 1] = { x = mx, y = my, dx = dx, dy = dy, left = kind.reach + 22 }
						ctx.fx('splash', { x = mx, y = my })
						ctx.sound('zap', x, y)
						state.attacks[npc] = { rest = config.spitRest }
					end
				end
			end
		end
	end
	-- Sorti de vue ou de portée : l'élan est perdu.
	for npc, entry in pairs(state.attacks) do
		if not seen[npc] then
			lower(npc, entry)
			state.attacks[npc] = nil
		end
	end
end

function threats.clear(state)
	for npc, entry in pairs(state.attacks or {}) do lower(npc, entry) end
	state.attacks, state.spits = {}, {}
end

return threats
