-- DEAD SIGNAL — un rampant se touche sur toute sa longueur.
--
-- Le jeu teste les balles contre le petit cercle au centre du personnage, alors que le dessin
-- du rampant est allongé (pose_crawl, 36 x 44). Deux cercles sont ajoutés au même corps, vers la
-- tête et vers les jambes, au nom du même personnage : balles et coups les trouvent. Leur masque
-- est vide : ils ne heurtent rien, le rampant passe toujours aux mêmes endroits.
local crawl_hitbox = {}

crawl_hitbox.OFFSET = 13 -- px du centre, vers la tête et vers les jambes
crawl_hitbox.RADIUS = 10
crawl_hitbox.SAME_SHOT = 0.1 -- s : la même balle ne blesse pas deux fois en traversant le corps

local added = {} -- [npc] = { fixtures }
local clock = 0

local function remove(npc)
	for _, fixture in ipairs(added[npc] or {}) do pcall(fixture.destroy, fixture) end
	added[npc] = nil
end

local function guardBullet(npc)
	if npc.__dsOneHit or type(npc.onHitBullet) ~= 'function' then return end
	npc.__dsOneHit = true
	local original, last, at = npc.onHitBullet, nil, 0
	npc.onHitBullet = function(self, bullet, ...)
		if added[self] and bullet ~= nil and bullet == last and clock - at < crawl_hitbox.SAME_SHOT then
			return
		end
		last, at = bullet, clock
		return original(self, bullet, ...)
	end
end

local function add(physics, npc)
	local body, main = npc.body, npc.fixture
	if not body or not main then return end
	local list = {}
	added[npc] = list
	for _ = 1, 2 do
		local fixture = physics.newFixture(body, physics.newCircleShape(0, 0, crawl_hitbox.RADIUS), 0)
		fixture:setUserData(main:getUserData())
		fixture:setFilterData(main:getFilterData(), 0, 0)
		list[#list + 1] = fixture
	end
	guardBullet(npc)
end

--- La tête et les jambes suivent la direction du regard, celle du dessin.
local function place(npc)
	local angle = npc:getViewAngleRad() - npc.body:getAngle()
	local dx, dy = math.cos(angle) * crawl_hitbox.OFFSET, math.sin(angle) * crawl_hitbox.OFFSET
	for i, fixture in ipairs(added[npc]) do
		local side = i == 1 and 1 or -1
		fixture:getShape():setPoint(dx * side, dy * side)
	end
end

local function crawling(npc)
	return npc.__dsMaim == 'crawl' and npc.dead ~= true and npc.body ~= nil
end

--- @param zombies entrées du contrôleur ; @param physics love.physics
function crawl_hitbox.update(dt, zombies, physics)
	clock = clock + (dt or 0)
	for npc in pairs(added) do
		if not crawling(npc) then remove(npc) end
	end
	for _, z in ipairs(zombies or {}) do
		local npc = z.actor
		if npc and crawling(npc) then
			if not added[npc] then add(physics, npc) end
			if added[npc] then place(npc) end
		end
	end
end

function crawl_hitbox.count(npc)
	return added[npc] and #added[npc] or 0
end

function crawl_hitbox.reset()
	for npc in pairs(added) do remove(npc) end
end

return crawl_hitbox
