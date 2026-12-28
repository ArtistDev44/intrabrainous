-- DEAD SIGNAL — les corps physiques de l'avant-poste (scripts/base.lua).
--
-- Un corps statique par tronçon debout et un pour l'émetteur. Rien n'entre dans les objets de la
-- carte : rien n'est sauvegardé, et la grille des chemins du jeu n'est pas touchée.
--
-- API du jeu, prouvée par désassemblage (_reference/api_dump/) :
--   world.PHYS_CATEGORIES (game/world/world.lua) : PLAYER 2, NPC 4, INVISIBLEWALL 64, GRENADE 128.
--   Deux corps se heurtent si chacun a la catégorie de l'autre dans son masque. La catégorie du
--     joueur contient AUSSI le bit NPC (player_controller.lua : PLAYER + NPC + BULLET_HITABLE +
--     PHYSICS_IMPACTABLE) : un masque « NPC seul » ne le laisse donc pas passer. Une porte est
--     rangée dans GRENADE, que le masque des goons contient (actors/goon.lua) et pas celui du
--     joueur (WALL + NPC + INVISIBLEWALL + OBJECT) ; un mur dans INVISIBLEWALL, que les deux ont.
--   Balles (BULLET_HITABLE), grenades et rayons de vue (BITMASK_SOLID) passent.
--   game.worldObject:getPhysics() : le monde love.physics (objects/invisible_wall.lua).
--   Les rappels du monde lisent le userData de tout corps touché (world.lua : attemptPreSolve
--     appelle onCollide, attemptBeginContactsCallback lit PHYS_COLL), les rayons lisent
--     P_CATEGORY ou appellent resolveHeight (generic_height_raycast.lua), le joueur lit P_MASK
--     et addWorldObstacle (escalade), les goons SKIP_NPC_COLL.
--   engine/extraphysics.lua garde le userData dans une table à valeurs faibles : tenu ici.
local barriers = {}

local PLAYER, NPC, WALL, DOOR = 2, 4, 64, 128 -- world.PHYS_CATEGORIES

local function nothing() end
local function no() return false end
local function yes() return true end
local function zero() return 0 end
local function one() return 1 end

--- Ce que le jeu peut demander à un corps touché par un corps ou par un rayon.
function barriers.userData(mask, category)
	return { class = 'ds_barrier', P_CATEGORY = category, P_MASK = mask, PHYS_COLL = false,
		SKIP_NPC_COLL = true, SKIP_BUMP_SOUND = true, addWorldObstacle = false,
		onCollide = nothing, finishCollide = nothing, shouldCollide = yes, preSolveCollision = nothing,
		resolveHeight = nothing, resolveLightHeight = nothing, getNoiseDampen = one,
		getPassesHeightTest = no, getVirtualHeight = zero, getZ = zero, getTopZ = zero }
end

barriers.MASK_WALL = NPC + PLAYER
barriers.MASK_DOOR = NPC -- le joueur passe, les infectés non
barriers.CATEGORY_WALL, barriers.CATEGORY_DOOR = WALL, DOOR

local live = {}  -- [clé] = { body, fixture, data }
local owner = nil -- le monde physique des corps ci-dessus

local function destroy(entry)
	pcall(function()
		if not entry.body:isDestroyed() then entry.body:destroy() end
	end)
end

function barriers.clear()
	for _, entry in pairs(live) do destroy(entry) end
	live, owner = {}, nil
end

local function create(world, r)
	local body = love.physics.newBody(world, r.x, r.y, 'static')
	local ok, fixture, data = pcall(function()
		local shape = love.physics.newRectangleShape(r.w, r.h)
		local fixture = love.physics.newFixture(body, shape)
		local mask = r.door and barriers.MASK_DOOR or barriers.MASK_WALL
		local category = r.door and DOOR or WALL
		fixture:setFilterData(category, mask, 0)
		local data = barriers.userData(mask, category)
		fixture:setUserData(data)
		return fixture, data
	end)
	if not ok then
		pcall(body.destroy, body)
		error(fixture, 0)
	end
	return { body = body, fixture = fixture, data = data }
end

--- Un acteur est-il dans ce rectangle ? Un corps posé sur lui l'éjecterait d'un côté au hasard.
function barriers.occupied(r, actors)
	for _, a in ipairs(actors) do
		if not (r.door and a.player) then
			local dx = math.max(math.abs(a.x - r.x) - r.w / 2, 0)
			local dy = math.max(math.abs(a.y - r.y) - r.h / 2, 0)
			if dx * dx + dy * dy < a.r * a.r then return true end
		end
	end
	return false
end

--- Met les corps d'accord avec les tronçons. Un corps n'est posé que sur une place libre.
-- @param rects liste de { key, x, y, w, h, door, solid }
-- @param actors fonction -> liste de { x, y, r, player } ; appelée seulement s'il faut poser un corps
-- @return nombre de corps posés
function barriers.sync(world, rects, actors)
	if world ~= owner then
		barriers.clear()
		owner = world
	end
	local around, count = nil, 0
	for _, r in ipairs(rects) do
		local entry = live[r.key]
		if entry and entry.body:isDestroyed() then entry, live[r.key] = nil, nil end
		if entry and not r.solid then
			destroy(entry)
			entry, live[r.key] = nil, nil
		elseif not entry and r.solid then
			around = around or actors()
			if not barriers.occupied(r, around) then
				entry = create(world, r)
				live[r.key] = entry
			end
		end
		if entry then count = count + 1 end
	end
	return count
end

return barriers
