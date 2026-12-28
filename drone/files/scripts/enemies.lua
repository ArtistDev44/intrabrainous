-- DRONE : les ennemis du jeu, et ceux de Dead Signal s'il est actif (lecture seule de ses
-- marques : classe ds_zombie_*, __dsConvertedCategory, animVar).
local enemies = {}

local function call(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if ok then return a, b end
end
enemies.call = call

--- Catégorie d'un infecté de Dead Signal, nil pour un humain.
function enemies.category(npc)
	return npc.__dsConvertedCategory
		or tostring(npc.class or ''):match('^ds_zombie_(.+)$')
		or tostring(npc.animVar or ''):match('^ds_zombie_(.+)$')
end

function enemies.position(npc)
	local x, y = call(npc, 'getCenter')
	if not x then x, y = call(npc, 'getPos') end
	return x, y
end

function enemies.alive(npc)
	if not npc or npc.dead or call(npc, 'isDead') == true then return false end
	return call(npc, 'isUnconscious') ~= true
end

function enemies.list(world, player)
	local list = {}
	for _, npc in ipairs(call(world, 'getNPCs') or {}) do
		if enemies.alive(npc) and call(npc, 'isEnemy', player) ~= false then
			local x, y = enemies.position(npc)
			if x then list[#list + 1] = { actor = npc, x = x, y = y } end
		end
	end
	return list
end

function enemies.chasing(npc)
	local ok, combat = pcall(function()
		return npc:getAlertnessStateID() == npcAlertnessStates.STATES.COMBAT
	end)
	return ok and combat == true
end

--- Attire un ennemi vers un point (usage du jeu : walls.lua, vitre brisée). Jamais ceux
-- qui sont déjà en chasse : le mode zombie reste tel quel.
function enemies.lure(npc, x, y)
	-- Un infecté de Dead Signal en chasse reste en goon_alert : seul __dsSenses le dit.
	if enemies.chasing(npc) or (enemies.category(npc) and npc.__dsSenses == false) then return false end
	call(npc, 'setSightPos', x, y)
	call(npc, 'changeSuspicion', 2)
	return true
end

function enemies.facing(npc, x, y)
	local nx, ny = enemies.position(npc)
	local angle = call(npc, 'getViewAngleRad')
	if not angle then
		local degrees = call(npc, 'getViewAngle')
		angle = degrees and math.rad(degrees)
	end
	if not (nx and angle) then return false end
	local diff = math.atan2(y - ny, x - nx) - angle
	return math.abs(math.atan2(math.sin(diff), math.cos(diff)))
end

--- Tourne le regard vers un point. Jamais ceux qui chassent le joueur. Le jeu efface
-- cette orientation à chaque image : rien à défaire.
function enemies.lookAt(npc, x, y)
	if enemies.chasing(npc) or (enemies.category(npc) and npc.__dsSenses == false) then return end
	local nx, ny = enemies.position(npc)
	if nx then call(npc, 'setTargetViewAngleOverride', math.deg(math.atan2(y - ny, x - nx)) % 360) end
end

--- Passe en alerte et va fouiller au point donné, avec les états du jeu. Les zombies qui
-- chassent le joueur (et ceux dont Dead Signal pilote l'alerte : elle court vers le joueur)
-- sont laissés tels quels.
function enemies.alarm(npc, x, y)
	if enemies.chasing(npc) or npc.__dsDormant then return false end
	if enemies.category(npc) and npc.__dsSenses ~= true then return false end
	local current = call(npc, 'getState')
	if type(current) == 'table' then
		call(current, 'goToAlert')
		current = call(npc, 'getState')
		if type(current) == 'table' then call(current, 'setCanSearch', true) end
	end
	call(npc, 'setSightPos', x, y)
	return true
end

local function damage(npc, amount, kind, attacker)
	return pcall(npc.takeDamage, npc, amount, actor.DAMAGE_TYPE[kind], attacker, nil)
end

--- Arc électrique. Coup de type MÊLÉE : Dead Signal désamorce alors son explosif.
-- @return 'killed' | 'stunned' | 'knocked'
function enemies.electrocute(npc, player)
	local category = enemies.category(npc)
	if category == 'tank' or (category and category:match('^boss_')) then return 'stunned' end
	if category then
		damage(npc, 100000, 'MELEE', player)
		return 'killed'
	end
	if type(npc.knockUnconscious) == 'function' and pcall(npc.knockUnconscious, npc, player) then
		return 'knocked'
	end
	damage(npc, 100000, 'MELEE', player)
	return 'killed'
end

--- Immobilise un tank : à rappeler à chaque image tant que dure l'étourdissement.
function enemies.hold(npc)
	call(npc, 'setPathUseDelay', 0.2)
	call(npc, 'setVelocity', 0, 0)
end

function enemies.blast(npc, player, tankShare)
	local category = enemies.category(npc)
	local amount = 100000
	if category == 'tank' or (category and category:match('^boss_')) then
		amount = (tonumber(npc.maxHealth) or tonumber(call(npc, 'getMaxHealth')) or 200) * tankShare
	end
	damage(npc, amount, 'BULLET', player)
end

return enemies
