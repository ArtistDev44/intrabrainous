-- DEAD SIGNAL — un corps allongé se touche là où on le voit.
--
-- ZONES DE TIR. Le jeu teste les balles contre le petit cercle au centre du personnage, alors
-- qu'un corps au sol, rampant ou en plein plongeon est bien plus long. Deux cercles sont
-- ajoutés au même corps, au nom du même personnage, posés d'après l'image montrée (SIZES,
-- mesurées sur les planches peintes). Leur masque est vide : ils ne heurtent rien.
--
-- SURLIGNAGE. Le contour de visée et de sélection du jeu (playerAvatar:drawOutline, puis
-- anim:rawDrawNoColor) redessine l'image DU JEU, debout, à côté du corps qu'on voit. Chaque
-- animation retient ce qu'elle a montré en dernier, et le contour reprend exactement cela.
local crawl_hitbox = {}

local zombie_anim = require('scripts/zombie_anim')

crawl_hitbox.RADIUS = 10

-- px du centre jusqu'au bout du corps : { vers l'avant (haut de l'image), vers l'arrière }.
-- Première ligne dont le début correspond à la pose.
crawl_hitbox.SIZES = {
	{ 'pose_down_', 26, 26 },
	-- endormis (scripts/slumber.lua) : jambes devant, dos en arrière
	{ 'pose_slump_5', 12, 16 }, { 'pose_slump_6', 12, 16 }, { 'pose_slump_', 19, 15 },
	{ 'pose_dive_1', 23, 17 }, { 'pose_dive_2', 13, 11 }, { 'pose_dive_3', 15, 13 },
	{ 'pose_crawl_', 21, 13 },
	{ 'pose_maim_28', 21, 15 }, { 'pose_maim_', 15, 15 },
}
-- Les chutes du jeu (tomber, se relever à l'envers) s'allongent image par image.
crawl_hitbox.FALLS = {
	death_1 = { [11] = 12, [12] = 18 }, -- avant : 10 px, après : le corps entier
	death_3 = {},
}
local FULL_FROM = { death_1 = 13, death_3 = 5 }
crawl_hitbox.SAME_SHOT = 0.1 -- s : la même balle ne blesse pas deux fois en traversant le corps

local added = {} -- [npc] = { fixtures }
local clock = 0

-- Box2D recalcule la masse à chaque fixture détruite, d'après les seules densités : la masse
-- posée par le jeu (body:setMass) serait perdue, et le moindre effort enverrait le zombie à
-- travers la pièce. Elle est relevée avant l'ajout et rendue après le retrait.
local function remove(npc)
	local list = added[npc]
	added[npc] = nil
	if not list then return end
	for _, fixture in ipairs(list) do pcall(fixture.destroy, fixture) end
	if list.mass then pcall(function() npc.body:setMass(list.mass) end) end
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
	local ok, mass = pcall(function() return body:getMass() end)
	list.mass = ok and mass or nil
	for _ = 1, 2 do
		local fixture = physics.newFixture(body, physics.newCircleShape(0, 0, crawl_hitbox.RADIUS), 0)
		fixture:setUserData(main:getUserData())
		fixture:setFilterData(main:getFilterData(), 0, 0)
		list[#list + 1] = fixture
	end
	guardBullet(npc)
end

--- Longueur montrée de part et d'autre du centre. @return avant, arrière (px)
function crawl_hitbox.extents(name)
	local group, frame = tostring(name):match('^(death_%d)_(%d+)$')
	if group and crawl_hitbox.FALLS[group] then
		frame = tonumber(frame)
		if frame >= FULL_FROM[group] then return 25, 25 end
		local half = crawl_hitbox.FALLS[group][frame] or 10
		return half, half
	end
	for _, size in ipairs(crawl_hitbox.SIZES) do
		if tostring(name):sub(1, #size[1]) == size[1] then return size[2], size[3] end
	end
	return 23, 23
end

--- L'image allongée que montre ce zombie en ce moment.
local function shownPose(npc)
	if npc.__dsDown then
		local downed = package.loaded['scripts/downed']
		if downed then return downed.poseName(npc, false, npc.__dsDown, 0) end
		return 'pose_down_1'
	end
	if npc.__dsNest then return 'pose_slump_' .. (npc.__dsNest.kind * 2 - 1) end
	local st = zombie_anim.stateOf(npc)
	if st and zombie_anim.stretched(st) then return zombie_anim.torsoPose(st, 'idle', 1, 1) end
	if npc.__dsMaim == 'crawl' then return 'pose_crawl_1' end
end

--- La tête et les jambes suivent la direction du regard, celle du dessin (le jeu tourne
-- l'image d'un zombie de son regard + 90° : le haut de l'image est devant).
local function place(npc)
	local angle = npc:getViewAngleRad() - npc.body:getAngle()
	local front, back = crawl_hitbox.extents(shownPose(npc))
	local avatar = npc.avatar
	local scale = type(avatar) == 'table' and tonumber(avatar.__dsRenderScale) or 1
	local radius = crawl_hitbox.RADIUS
	for i, fixture in ipairs(added[npc]) do
		local side = i == 1 and 1 or -1
		local reach = side * math.max(0, (i == 1 and front or back) * scale - radius)
		fixture:getShape():setPoint(math.cos(angle) * reach, math.sin(angle) * reach)
	end
end

-- --- Le surlignage ----------------------------------------------------------------

--- Cette animation retient l'image, la place et l'angle de son dernier dessin.
local function remember(anim)
	local draw = anim.drawAnimation
	if type(draw) ~= 'function' or rawget(anim, '__dsRecord') == draw then return end
	local shown = rawget(anim, '__dsShown') or {}
	anim.__dsShown = shown
	local function record(self, x, y, rot, ...)
		shown.quad, shown.ox, shown.oy = self.curFrame, self.origOffX, self.origOffY
		shown.x, shown.y, shown.rot = x, y, rot
		return draw(self, x, y, rot, ...)
	end
	anim.__dsRecord = record
	anim.drawAnimation = record
end

--- Le contour du jeu (rawDrawSectionNoColor) reprend ce que l'animation a montré.
local function trueOutline(npc)
	local avatar = npc.avatar
	if type(avatar) ~= 'table' or type(avatar.animsBySection) ~= 'table' then return end
	if not rawget(avatar, '__dsOutline') and type(avatar.rawDrawSectionNoColor) == 'function' then
		local original = avatar.rawDrawSectionNoColor
		avatar.__dsOutline = true
		avatar.rawDrawSectionNoColor = function(self, section, rot, x, y, ...)
			local anim = self.animsBySection[section]
			local shown = anim and rawget(anim, '__dsShown')
			if not (shown and shown.quad) then return original(self, section, rot, x, y, ...) end
			local quad, ox, oy = anim.curFrame, anim.origOffX, anim.origOffY
			anim.curFrame, anim.origOffX, anim.origOffY = shown.quad, shown.ox, shown.oy
			local ok, err = pcall(original, self, section, shown.rot, shown.x, shown.y, ...)
			anim.curFrame, anim.origOffX, anim.origOffY = quad, ox, oy
			if not ok then error(err, 0) end
		end
	end
	for _, anim in pairs(avatar.animsBySection) do
		if type(anim) == 'table' then remember(anim) end
	end
end

local function crawling(npc)
	if npc.dead == true or npc.body == nil then return false end
	-- rampant, effondré (scripts/downed.lua), ou en plein plongeon
	if npc.__dsMaim == 'crawl' or npc.__dsDown ~= nil or npc.__dsNest ~= nil then return true end
	local st = zombie_anim.stateOf(npc)
	return st ~= nil and zombie_anim.stretched(st)
end

--- @param zombies entrées du contrôleur ; @param physics love.physics
function crawl_hitbox.update(dt, zombies, physics)
	clock = clock + (dt or 0)
	for npc in pairs(added) do
		if not crawling(npc) then remove(npc) end
	end
	for _, z in ipairs(zombies or {}) do
		local npc = z.actor
		if npc then trueOutline(npc) end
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
