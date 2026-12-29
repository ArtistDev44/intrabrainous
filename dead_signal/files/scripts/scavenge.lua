-- DEAD SIGNAL — « Ravitaillement éloigné », variante des Vagues : des armes et des munitions
-- dans des caches, d'autant meilleures qu'elles sont loin du départ, refaites entre deux vagues.
-- Toujours active sur QUARANTAINE ; ailleurs, avec le mutator du même nom.
--
-- Emplacements : les repères ds_cache_<palier>_<n> de la carte (carte_quarantaine.py) ; sans
-- eux, calculés sur la carte chargée parmi les tuiles que le joueur peut atteindre à pied, les
-- portes verrouillées et les portes de garage comptant pour des murs. La distance est celle
-- du chemin, pas du vol d'oiseau.
--
-- API du jeu (_reference/api_dump/game) : weapons:instantiate(id), weapon:makeWorldObject(x, y)
-- (weapon.lua:3063, rend un dropped_weapon posé), dropped_weapon:setAmmo / setReserve
-- (dropped_weapon.lua:131 et 191). Ramasser reste le geste du jeu.
local world_layer = require('scripts/world_layer')
local ground_art = require('scripts/ground_art')
local config = require('scripts/config')
local view_cull = require('scripts/view_cull')
local global_mode = require('scripts/global_mode')
local hud = require('scripts/hud')
local log = require('scripts/log')
local places = require('scripts/places')

local scavenge = {}
scavenge.__index = scavenge

local function dlog(msg) log.write('[caches] ' .. tostring(msg)) end

local function distance(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local function center(object)
	local ok, x, y = pcall(object.getCenter, object)
	if ok and x and y then return x, y end
	return object.x, object.y
end

local function worldObjects()
	return game and game.worldObject and game.worldObject.objects or {}
end

--- Portes que le joueur n'ouvre pas sans clé ni outil.
function scavenge.lockedDoors(objects)
	local doors = {}
	for _, o in ipairs(objects or {}) do
		if o.class == 'keycard_door' and not o.lockBroken or o.class == 'door_inoperable' or o.class == 'door' and o.locked then
			local x, y = o.initX, o.initY
			if not x then x, y = center(o) end
			if x and y then doors[#doors + 1] = { x = x, y = y } end
		end
	end
	return doors
end

--- Tuiles à traiter comme des murs par global_mode.reachablePoints.
function scavenge.blocker(doors, radius)
	return function(x, y, state)
		if state == 4 then return true end -- porte de garage
		if state ~= 3 then return false end
		for _, door in ipairs(doors) do
			if math.abs(door.x - x) <= radius and math.abs(door.y - y) <= radius then return true end
		end
		return false
	end
end

--- Emplacements par palier, sans tirage au sort : la même carte depuis le même départ donne
-- les mêmes. Dans chaque tranche de distance, on écarte les caches le plus possible.
-- @param points liste {x, y, d} ; d = pas depuis le départ
function scavenge.plan(cfg, points)
	local far = {}
	for _, p in ipairs(points) do far[#far + 1] = p.d or 0 end
	table.sort(far)
	local reach = far[math.max(1, math.floor(#far * 0.98))] or 0
	local spots = {}
	if reach <= 0 then return spots end
	local start = nil
	for _, p in ipairs(points) do
		if not start or p.d < start.d then start = p end
	end
	-- Le plus loin d'abord : il choisit sa place avant les autres.
	for tier = #cfg.tiers, 1, -1 do
		local t = cfg.tiers[tier]
		local band = {}
		for _, p in ipairs(points) do
			if p.d >= reach * t.from and p.d <= reach * t.to then band[#band + 1] = p end
		end
		local stride = math.max(1, math.floor(#band / (cfg.samples or 300)))
		for _ = 1, t.count do
			local best, bestGap = nil, cfg.spacing
			for i = 1, #band, stride do
				local p = band[i]
				local gap = distance(p, start)
				for _, other in ipairs(spots) do gap = math.min(gap, distance(p, other)) end
				if gap >= bestGap then best, bestGap = p, gap end
			end
			if not best then break end
			spots[#spots + 1] = { x = best.x, y = best.y, tier = tier }
		end
	end
	return spots
end

--- Repères posés par la carte, numérotés à la suite dans chaque palier.
function scavenge.authored(cfg)
	local spots = {}
	for tier = 1, #cfg.tiers do
		for i = 1, 16 do
			local object = game.getObjectByID and game.getObjectByID('ds_cache_' .. tier .. '_' .. i)
			if not object then break end
			local x, y = center(object)
			spots[#spots + 1] = { x = x, y = y, tier = tier }
		end
	end
	return spots
end

function scavenge.new(cfg, rng)
	return setmetatable({ cfg = cfg or config.scavenge, rng = rng or math.random,
		spots = nil, reachable = {}, stock = 0 }, scavenge)
end

local function present(o) return o ~= nil and o._isValid ~= false end

--- Arme déjà au sol à cet endroit (partie reprise d'une sauvegarde).
local function lying(class, x, y)
	for _, o in ipairs(worldObjects()) do
		if o.class == class and present(o) then
			local ox, oy = center(o)
			if ox and (ox - x) ^ 2 + (oy - y) ^ 2 <= 20 ^ 2 then return o end
		end
	end
end

--- L'arme de la cache est-elle encore là ? Prise, le jeu a retiré l'objet (_isValid = false).
-- Partie reprise : la sauvegarde l'a reposée sans le dire, on la retrouve à son emplacement.
function scavenge.full(spot)
	if spot.stash then return true end
	if spot.weapon == nil then spot.weapon = lying('dropped_weapon', spot.x, spot.y) end
	return present(spot.weapon)
end

--- Première arme du palier que ce jeu connaît, en tournant d'un réapprovisionnement à l'autre.
function scavenge:weaponFor(spot, index)
	local list = self.cfg.tiers[spot.tier].weapons
	for k = 0, #list - 1 do
		local id = list[1 + (index + self.stock + k) % #list]
		if not weapons.registeredByID or weapons.registeredByID[id] then return id end
	end
end

local function dropWeapon(id, x, y)
	local ok, object, ammoID, magSize = pcall(function()
		local weapon = weapons:instantiate(id)
		if not weapon then error('arme inconnue') end
		local dropped = weapon:makeWorldObject(x, y)
		local size = weapon.magSize or 10
		if dropped.setAmmo then dropped:setAmmo(size) end
		-- Un coup par chargeur (arbalète) : la cache laisse quelques carreaux en réserve.
		if dropped.setReserve then dropped:setReserve(size == 1 and 5 or size) end
		return dropped, weapon.getAmmoType and weapon:getAmmoType() or weapon.ammoType, size
	end)
	if ok then return object, ammoID, magSize end
	dlog('arme ' .. tostring(id) .. ' : ' .. tostring(object))
end

--- Complète une cache : ce qui y reste n'est pas doublé.
function scavenge:fill(spot, index)
	local t = self.cfg.tiers[spot.tier]
	spot.boxes = spot.boxes or {}
	local kind, boxes = spot.place and spot.place.kind, t.boxes
	if kind then
		spot.stash = self:stashFor(spot)
		boxes = kind == 'arms' and t.boxes + self.cfg.stash.armsExtraBoxes or kind == 'reserve' and t.boxes or 1
	end
	if (not kind or kind == 'arms' or kind == 'reserve') and not present(spot.weapon) then
		spot.weapon = lying('dropped_weapon', spot.x, spot.y)
		if not spot.weapon then
			local id = self:weaponFor(spot, index)
			if id then spot.weapon, spot.ammoID, spot.magSize = dropWeapon(id, spot.x, spot.y) end
		end
	end
	local pistol = config.ammo.pistolAmmoID
	for i = 1, boxes do
		if not present(spot.boxes[i]) then
			local x, y = spot.x + (i - (boxes + 1) / 2) * 14, spot.y + 14
			if not global_mode.isWalkable(x, y) then x, y = spot.x, spot.y end
			-- La première boîte va à l'arme de la cache, la suivante au pistolet, et ainsi de suite.
			-- Jamais de boîte de carreaux : un ammo_pickup à munition du mod, sauvegardé,
			-- ne se rechargerait plus une fois le mod retiré.
			local own = i % 2 == 1 and spot.ammoID ~= 'ds_bolt' and spot.ammoID
			local ammoID = own or pistol
			local amount = own and (spot.magSize or 10) * 2 or self.cfg.pistolBox
			spot.boxes[i] = lying('ammo_pickup', x, y) or global_mode.placeCrate(x, y, ammoID, amount)
		end
	end
	spot.guarded = false
end

--- Ce que la spécialité du lieu met dans la cache, d'autant plus qu'elle est loin.
function scavenge:stashFor(spot)
	local c, kind, tier = self.cfg.stash, spot.place.kind, spot.tier
	if kind == 'health' then return { med = c.med[tier] } end
	if kind == 'alcohol' then return { molotov = c.molotov[tier] } end
	if kind == 'arms' then return { frag = c.frag[tier] } end
	if kind == 'reserve' then return { planks = c.planks[tier] } end
	local loot = { scrap = c.scrap[tier] }
	if spot.kitSpot and self.stock % c.kitEvery == 1 then
		local kinds = { 'mg', 'blast', 'scan' }
		loot.kit = kinds[1 + math.floor(self.stock / c.kitEvery) % #kinds]
	end
	return loot
end

local function key(spot) return math.floor(spot.x) .. ',' .. math.floor(spot.y) end

--- Attribue son lieu à chaque cache ; la cache de pièces la plus loin de l'avant-poste a les kits.
function scavenge:assignPlaces(map, bx, by)
	self.map = map
	local far, best = nil, -1
	for _, spot in ipairs(self.spots) do
		spot.place = places.at(map, spot.x, spot.y)
		if spot.place and spot.place.kind == 'parts' then
			local d = (spot.x - bx) ^ 2 + (spot.y - by) ^ 2
			if d > best then far, best = spot, d end
		end
	end
	if far then far.kitSpot = true end
end

--- Pour la sauvegarde de la base (cartes à quartiers) : les réserves pas encore prises.
function scavenge:capture()
	if not (self.map and self.spots) then return nil end
	local full = {}
	for _, spot in ipairs(self.spots) do
		if spot.stash then full[key(spot)] = true end
	end
	return { stock = self.stock, full = full }
end

function scavenge:resume(saved)
	self.stock = saved.stock or 0
	for _, spot in ipairs(self.spots) do
		if spot.place and saved.full and saved.full[key(spot)] then spot.stash = self:stashFor(spot) end
	end
end

--- Le joueur passe sur une réserve : il la prend, sauf s'il ne peut rien en recevoir.
function scavenge:collect(controller, spot)
	local player = getPlayerActor and getPlayerActor()
	if not player or controller.playerDead then return false end
	local got = require('scripts/boss_loot').grant(controller, spot.stash, player)
	if #got == 0 then return false end
	spot.stash = nil
	hud.message(places.name(spot.place) .. ' : ' .. table.concat(got, ', '), 4)
	return true
end

local COLORS = { health = { 225, 90, 90 }, parts = { 230, 190, 90 }, arms = { 150, 190, 120 },
	reserve = { 120, 200, 150 }, alcohol = { 235, 140, 70 } }

--- La marque d'une réserve encore là : un ballot de toile posé, sa bande à la couleur de la
-- spécialité. Un objet du décor : ni halo ni aplat, et la lumière du jeu.
function scavenge:draw(g)
	local x0, y0, x1, y1 = view_cull.rect(32)
	for _, spot in ipairs(self.spots or {}) do
		if spot.stash and spot.x > x0 and spot.x < x1 and spot.y > y0 and spot.y < y1 then
			local angle, mirror = ground_art.pose(spot.x, spot.y, 0.5)
			ground_art.bundle(g, COLORS[spot.place.kind], math.floor(spot.x), math.floor(spot.y) - 12,
				angle, mirror)
		end
	end
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

function scavenge:attachDrawing()
	if self.drawer or not (priorityRenderer and priorityRenderer.add) then return end
	local drawer = { draw = function() pcall(self.draw, self, love.graphics) end }
	local depth = world_layer.FLOOR
	if pcall(priorityRenderer.add, priorityRenderer, drawer, depth) then self.drawer = drawer end
end

function scavenge:stop()
	local drawer = self.drawer
	self.drawer = nil
	if drawer then pcall(priorityRenderer.remove, priorityRenderer, drawer) end
end

--- Choisit les emplacements puis remplit les caches. Une seule fois par partie.
function scavenge:setup(controller)
	local px, py = controller:getPlayerPos()
	if not px then return false end
	-- « Plus loin = mieux » se compte depuis l'avant-poste, là où l'on revient.
	local bx, by = require('scripts/turrets').basePosition()
	if bx then px, py = bx, by end
	local blocked = scavenge.blocker(scavenge.lockedDoors(worldObjects()), self.cfg.doorRadius)
	self.reachable = global_mode.reachablePoints(px, py, blocked) or {}
	self.spots = scavenge.authored(self.cfg)
	if #self.spots == 0 then self.spots = scavenge.plan(self.cfg, self.reachable) end
	dlog(#self.spots .. ' cache(s), ' .. #self.reachable .. ' tuile(s) atteignable(s)')
	local map = places.of(controller.currentMapID)
	if map then self:assignPlaces(map, px, py) end
	-- Partie reprise : la sauvegarde a gardé ce qui restait, le reste revient à la pause.
	if not controller.resumed then
		for i, spot in ipairs(self.spots) do self:fill(spot, i) end
	elseif map then
		-- sans rien dans la sauvegarde (ancienne) : au prochain réapprovisionnement, comme les armes
		local saved = require('scripts/base_save').takeStashes(controller)
		if saved then self:resume(saved) end
	end
	return true
end

--- Entre deux vagues.
function scavenge:restock()
	if not self.spots or #self.spots == 0 then return false end
	self.stock = self.stock + 1
	for i, spot in ipairs(self.spots) do self:fill(spot, i) end
	hud.message(_T and _T('ds_msg_scavenge_restock', 'Caches restocked: the farther, the better')
		or 'Caches restocked: the farther, the better', 4)
	return true
end

--- Les infectés d'une cache lointaine sortent quand le joueur s'en approche, une fois par
-- réapprovisionnement. Hors du compte de la vague : ils ne retardent pas sa fin.
function scavenge:guard(controller, spot, px, py)
	spot.guarded = true
	local t = self.cfg.tiers[spot.tier]
	if t.guards <= 0 or #controller.zombies + t.guards > config.waves.maxAliveCap then return 0 end
	local near = {}
	for _, p in ipairs(self.reachable) do
		local d = distance(p, spot)
		if d >= self.cfg.guardMin and d <= self.cfg.guardMax
			and (p.x - px) ^ 2 + (p.y - py) ^ 2 >= self.cfg.guardMin ^ 2 then
			near[#near + 1] = p
		end
	end
	local made = 0
	for i = 1, t.guards do
		if #near == 0 then break end
		local p = near[1 + math.floor(self.rng() * #near)] or near[#near]
		local category = t.guardKinds[1 + (i - 1) % #t.guardKinds]
		local entry = controller:spawnZombieAt(category, p.x, p.y)
		if entry then
			entry.ambient = true
			made = made + 1
		end
	end
	return made
end

function scavenge:update(controller)
	if not self.spots then
		self:setup(controller)
		return
	end
	local px, py = controller:getPlayerPos()
	if not px then return end
	if self.map then self:attachDrawing() end
	for _, spot in ipairs(self.spots) do
		if spot.stash and (spot.x - px) ^ 2 + (spot.y - py) ^ 2 <= self.cfg.stash.reach ^ 2 then
			local ok, err = pcall(self.collect, self, controller, spot)
			if not ok then dlog('réserve : ' .. tostring(err)) end
		end
		if not spot.guarded and (spot.x - px) ^ 2 + (spot.y - py) ^ 2 <= self.cfg.guardTrigger ^ 2 then
			self:guard(controller, spot, px, py)
		end
	end
end

return scavenge
