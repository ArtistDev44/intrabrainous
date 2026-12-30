-- DEAD SIGNAL — un corps allongé se touche là où on le voit.
--
-- ZONES DE TIR. Le jeu teste les balles contre le petit cercle au centre du personnage, alors
-- qu'un corps au sol, rampant ou en plein plongeon est bien plus long. Deux cercles sont
-- ajoutés au même corps, au nom du même personnage, posés d'après l'image montrée (SIZES,
-- mesurées sur les planches peintes). Leur masque est vide : ils ne heurtent rien.
-- Déplacer la forme d'une fixture ne déplace pas sa boîte dans Box2D : un corps endormi (au
-- repos, sa physique ne bouge plus) n'était touché qu'au centre. Le corps est donc reposé à
-- sa place après chaque changement.
--
-- MÊLÉE. Pour savoir qui un coup atteint, le jeu (actor.findMeleeAttackTarget) lance un rayon
-- entre les deux centres et n'accepte que la zone d'origine de la cible, sans écarter les zones
-- de celui qui frappe. Celle posée devant un rampant arrêtait donc ses propres coups, et ceux du
-- joueur contre lui. Nos zones s'effacent le temps de cette recherche (search).
--
-- VUE. Pour savoir si un infecté voit le joueur (state._checkVision), ou si le joueur peut agir sur
-- un corps (objectSelector : « Achever »), le jeu lance un rayon jusqu'au centre et compare ce qu'il
-- touche à la zone d'origine. La nôtre, touchée avant elle, rendait le rampant aveugle quand il
-- faisait face au joueur. Un rayon qui la touche annonce donc la zone d'origine (guardRays). Les
-- balles ont leur propre rappel (bullet.rayCastCallback) : rien n'y change.
--
-- SURLIGNAGE. Le contour de visée et de sélection du jeu (playerAvatar:drawOutline, puis
-- anim:rawDrawNoColor) redessine l'image DU JEU, debout, à côté du corps qu'on voit. Chaque
-- animation retient ce qu'elle a montré en dernier, et le contour reprend exactement cela.
-- Un corps au sol garde l'orange de la visée à toute distance ; seule la silhouette verte des
-- objets à portée est retirée de près, elle recouvrait le joueur.
local crawl_hitbox = {}

local zombie_anim = require('scripts/zombie_anim')
local floor_layer = require('scripts/floor_layer')

crawl_hitbox.RADIUS = 10

-- px du centre jusqu'au bout du corps : { vers l'avant (haut de l'image), vers l'arrière }.
-- Première ligne dont le début correspond à la pose.
crawl_hitbox.SIZES = {
	{ 'pose_down_', 26, 26 },
	-- endormis (scripts/slumber.lua) : jambes devant, dos en arrière
	{ 'pose_slump_5', 10, 22 }, { 'pose_slump_6', 10, 22 }, { 'pose_slump_', 14, 24 },
	{ 'pose_dive_1', 23, 17 }, { 'pose_dive_2', 13, 11 }, { 'pose_dive_3', 15, 13 },
	{ 'pose_crawl_', 21, 13 },
	{ 'pose_maim_28', 22, 16 }, { 'pose_maim_18', 19, 16 }, { 'pose_maim_', 15, 15 },
	-- assommé, qui va se relever (scripts/rising.lua) : l'image allongée du jeu
	{ 'ko', 26, 26 },
}
-- Les chutes du jeu (tomber, se relever à l'envers) s'allongent image par image.
crawl_hitbox.FALLS = {
	death_1 = { [11] = 12, [12] = 18 }, -- avant : 10 px, après : le corps entier
	death_3 = {},
}
local FULL_FROM = { death_1 = 13, death_3 = 5 }
crawl_hitbox.SAME_SHOT = 0.1 -- s : la même balle ne blesse pas deux fois en traversant le corps
-- px : plus près du joueur, la silhouette verte (objet à portée) le recouvrirait
crawl_hitbox.OUTLINE_GAP = 40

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

--- Cherche la cible d'un coup au corps à corps, nos zones effacées : les rayons du jeu passent
-- à travers les capteurs (generic_height_raycast.lua).
function crawl_hitbox.search(find, attacker, ...)
	if next(added) == nil then return find(attacker, ...) end
	local function aside(on)
		for _, list in pairs(added) do
			for _, fixture in ipairs(list) do pcall(fixture.setSensor, fixture, on) end
		end
	end
	aside(true)
	local ok, target, hit, x, y = pcall(find, attacker, ...)
	aside(false)
	if not ok then error(target, 0) end
	return target, hit, x, y
end

local function guardMelee(npc)
	local original = npc.findMeleeAttackTarget
	if npc.__dsReach or type(original) ~= 'function' then return end
	npc.__dsReach = true
	npc.findMeleeAttackTarget = function(self, ...) return crawl_hitbox.search(original, self, ...) end
end

local function guardRays(npc)
	local original = npc.resolveHeight
	if npc.__dsRays or type(original) ~= 'function' then return end
	npc.__dsRays = true
	npc.resolveHeight = function(self, hit, fixture, ...)
		for _, ours in ipairs(added[self] or {}) do
			if fixture == ours then fixture = self.fixture break end
		end
		return original(self, hit, fixture, ...)
	end
end

local function add(physics, npc)
	local body, main = npc.body, npc.fixture
	if not body or not main then return end
	local list = {}
	added[npc] = list
	local ok, mass = pcall(function() return body:getMass() end)
	list.mass = ok and mass or nil
	list.category = main:getFilterData()
	for _ = 1, 2 do
		local fixture = physics.newFixture(body, physics.newCircleShape(0, 0, crawl_hitbox.RADIUS), 0)
		fixture:setUserData(main:getUserData())
		fixture:setFilterData(main:getFilterData(), 0, 0)
		list[#list + 1] = fixture
	end
	guardBullet(npc)
	guardMelee(npc)
	guardRays(npc)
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
	if npc.unconscious == true and npc.__dsDown == nil then return 'ko' end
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
	-- amputé à terre : son image est dessinée un peu plus loin (scripts/downed.lua)
	local downed = npc.__dsDown and package.loaded['scripts/downed']
	local shift = downed and downed.lowered(npc, npc.__dsDown) or 0
	front, back = front - shift, back + shift
	local avatar = npc.avatar
	local scale = type(avatar) == 'table' and tonumber(avatar.__dsRenderScale) or 1
	local radius = crawl_hitbox.RADIUS
	local list, moved = added[npc], false
	for i, fixture in ipairs(list) do
		local side = i == 1 and 1 or -1
		local reach = side * math.max(0, (i == 1 and front or back) * scale - radius)
		local x, y = math.cos(angle) * reach, math.sin(angle) * reach
		local old = list[-i]
		if not old or math.abs(old[1] - x) + math.abs(old[2] - y) > 0.5 then
			fixture:getShape():setPoint(x, y)
			list[-i], moved = { x, y }, true
		end
	end
	if moved then pcall(function() npc.body:setPosition(npc.body:getPosition()) end) end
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

local function grounded(npc)
	return npc.__dsDown ~= nil or npc.unconscious == true
end

--- Le joueur vise-t-il ce corps au sol ? (playerActor.aimObj, vidé quand il cesse de viser)
local function aimed(npc)
	if not grounded(npc) then return false end
	local ok, same = pcall(function() return getPlayerActor().aimObj == npc end)
	return ok and same == true
end

--- La couleur de visée du jeu. « Achever » est à portée au même moment : sans cela, le corps
--- visé prendrait le vert des objets à portée, selon le dernier des deux qui l'a demandé.
local function aimColor()
	love.graphics.setColor(outlineShader.OUTLINE_COLOR_AIM:unpack())
end

--- Ce corps au sol est-il sur le joueur ? Sa silhouette verte (objet à portée) le cacherait.
local function hidesPlayer(npc)
	if not grounded(npc) then return false end
	local ok, near = pcall(function()
		local px, py = getPlayerActor():getCenter()
		local x, y = npc:getCenter()
		return (x - px) ^ 2 + (y - py) ^ 2 <= crawl_hitbox.OUTLINE_GAP ^ 2
	end)
	return ok and near == true
end

--- Le contour du jeu (rawDrawSectionNoColor) reprend ce que l'animation a montré.
local function trueOutline(npc)
	local avatar = npc.avatar
	if type(avatar) ~= 'table' or type(avatar.animsBySection) ~= 'table' then return end
	if not rawget(avatar, '__dsOutline') and type(avatar.rawDrawSectionNoColor) == 'function' then
		local original = avatar.rawDrawSectionNoColor
		avatar.__dsOutline = true
		avatar.rawDrawSectionNoColor = function(self, section, rot, x, y, ...)
			if aimed(npc) then
				pcall(aimColor)
			elseif hidesPlayer(npc) then
				return
			end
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

--- Couché à l'écran : rampant, effondré, endormi, ou plongeon retombé (pas en vol).
local function onFloor(npc)
	if not crawling(npc) then return false end
	if npc.__dsMaim == 'crawl' or npc.__dsDown ~= nil or npc.__dsNest ~= nil then return true end
	local st = zombie_anim.stateOf(npc)
	return not (st and st.leap)
end

--- Un corps qui va se relever : assommé, au sol, ni mort ni porté.
local function lying(npc)
	return npc.dead ~= true and npc.body ~= nil and npc.unconscious == true and not npc.carried
end

local function place_on(physics, npc)
	local list = added[npc]
	-- assommé ou réveillé depuis : ses balles ne sont plus filtrées pareil
	if list and npc.fixture and list.category ~= npc.fixture:getFilterData() then remove(npc) end
	if not added[npc] then add(physics, npc) end
	if added[npc] then place(npc) end
end

--- @param zombies entrées du contrôleur ; @param physics love.physics ;
-- @param bodies corps qui vont se relever (scripts/rising.lua), sortis de la liste
function crawl_hitbox.update(dt, zombies, physics, bodies)
	clock = clock + (dt or 0)
	local down = {}
	for _, body in ipairs(bodies or {}) do
		if body.npc and lying(body.npc) then down[body.npc] = true end
	end
	for npc in pairs(added) do
		if not (down[npc] or crawling(npc)) then remove(npc) end
	end
	for npc in pairs(down) do place_on(physics, npc) end
	for _, z in ipairs(zombies or {}) do
		local npc = z.actor
		if npc then
			trueOutline(npc)
			floor_layer.set(npc, onFloor(npc))
		end
		if npc and crawling(npc) then place_on(physics, npc) end
	end
end

function crawl_hitbox.count(npc)
	return added[npc] and #added[npc] or 0
end

function crawl_hitbox.reset()
	for npc in pairs(added) do remove(npc) end
end

return crawl_hitbox
