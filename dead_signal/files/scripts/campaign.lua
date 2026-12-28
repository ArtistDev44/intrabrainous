-- DEAD SIGNAL — missions des campagnes en mode zombie : deux fois plus d'infectés.
--
-- Au début d'une mission (Intravenous 1 et 2), autant d'infectés supplémentaires que
-- d'ennemis convertis (plafond EXTRA_MAX), posés sur des cases reliées au joueur à pied,
-- loin de lui et de son départ, hors de sa vue. Ils sont ensuite traités comme des
-- ennemis de la carte : au repos sur place, sens du jeu, jamais comptés dans les vagues.
-- ANTIDOTE, QUARANTAINE, cachettes et cartes d'autres mods : rien ne change.
--
-- Une seule fois. Le jeu sauvegarde et recrée ces zombies avec leur identifiant : une
-- partie qui en a déjà (ds_extra_*, morts compris) n'en reçoit pas d'autres. Un retour
-- au début après la mort les retire (world:addNPC les note à retirer) : ils reviennent.
--
-- Objectifs : « neutraliser tous les ennemis » compte les PNJ à OBJECTIVE_KILL
-- (objectives/tasks/neutralize_enemies.lua) ; les supplémentaires n'y sont pas.
--
-- global_mode et horde_ai sont requis à l'usage : ils requièrent ce module.
local log = require('scripts/log')

local campaign = {}

campaign.EXTRA_MAX = 50       -- supplémentaires par mission (la plus gardée a 59 ennemis)
campaign.MIN_DISTANCE = 700   -- px du joueur et de son départ
campaign.NEAR_DISTANCE = 450  -- repli des petites cartes ; jamais en deçà
campaign.SPACING = 48         -- px entre deux infectés
campaign.PREFIX = 'ds_extra_'

local function dlog(msg) log.write(tostring(msg)) end

--- Mission de campagne : iv1_* ou iv2_*, cachettes exclues.
function campaign.isMission(mapID)
	return type(mapID) == 'string' and mapID:find('^iv[12]_') ~= nil
		and mapID:find('hideout', 1, true) == nil
end

function campaign.extraCount(converted)
	return math.max(0, math.min(math.floor(converted or 0), campaign.EXTRA_MAX))
end

function campaign.isExtra(npc)
	local id = npc and npc.id
	return type(id) == 'string' and id:find('^' .. campaign.PREFIX) ~= nil
end

--- Portes qu'on ne compte pas franchir pour placer quelqu'un : celles qui demandent
-- une clé ou une carte, les portes spéciales. Une simple porte verrouillée se crochète.
-- @return segments { x, y, ux, uy, half }
function campaign.barriers(data)
	local list = {}
	for id, d in pairs(data or {}) do
		if type(id) == 'string' and type(d) == 'table' and id:find('door', 1, true)
			and d.closedRotation and not id:find('trigger', 1, true) then
			local plain = id:find('^door_u_%d+$')
				and not ((d.key and d.key ~= '') or d.unbreakable or d.noLockpicking)
			local x, y = tonumber(d.initX or d.x), tonumber(d.initY or d.y)
			if not plain and x and y then
				local angle = math.rad(tonumber(d.closedRotation) or 0)
				list[#list + 1] = { x = x, y = y, ux = math.cos(angle), uy = math.sin(angle),
					half = id:find('garage', 1, true) and 64 or 24 }
			end
		end
	end
	return list
end

--- (x, y) est-il dans l'embrasure d'une de ces portes ?
function campaign.blocks(barriers, x, y)
	for _, b in ipairs(barriers) do
		local dx, dy = x - b.x, y - b.y
		if math.abs(dx * b.ux + dy * b.uy) <= b.half + 8 and math.abs(dy * b.ux - dx * b.uy) <= 16 then
			return true
		end
	end
	return false
end

--- Choix des places. Pure : points = cases reliées, avoid = départs et joueur,
-- taken = infectés déjà là, sees(point) = le joueur le verrait.
function campaign.pickSpots(points, count, rng, avoid, taken, sees)
	local pool, spots = {}, {}
	for i, point in ipairs(points) do pool[i] = point end
	local used = {}
	for _, z in ipairs(taken or {}) do used[#used + 1] = z end
	local function clear(list, p, distance)
		for _, other in ipairs(list) do
			if (other.x - p.x) ^ 2 + (other.y - p.y) ^ 2 < distance * distance then return false end
		end
		return true
	end
	local left = #pool
	for _, distance in ipairs({ campaign.MIN_DISTANCE, campaign.NEAR_DISTANCE }) do
		local refused = {}
		while left > 0 and #spots < count do
			local i = math.min(left, 1 + math.floor(rng() * left))
			local p = pool[i]
			pool[i], pool[left] = pool[left], nil
			left = left - 1
			if not clear(avoid, p, distance) then
				refused[#refused + 1] = p
			elseif clear(used, p, campaign.SPACING) and not (sees and sees(p)) then
				spots[#spots + 1], used[#used + 1] = p, p
			end
		end
		if #spots >= count then break end
		pool, left = refused, #refused
	end
	return spots
end

--- Fait d'un zombie neuf un « ennemi de la carte » au repos.
local function settle(controller, entry, spot)
	local global_mode = require('scripts/global_mode')
	local npc = entry.actor
	entry.dormant, entry.ambient, entry.group = nil, nil, nil
	entry.converted, entry.wave = true, 0
	npc.__dsDormant = false
	npc.OBJECTIVE_KILL = false
	global_mode.markConverted(npc, entry.category)
	pcall(function() npc:setStartPos(spot.x, spot.y) end)
	require('scripts/horde_ai').glueRoot(npc)
	controller:attendZombie(entry)
	-- Aux aguets dans la horde comme les convertis, et non endormi.
	local horde = controller:ensureHorde()
	if horde then horde:hearStimulus(npc, spot.x, spot.y, 1, controller.gameTime or 0) end
end

--- Appelé au début du mode zombie, après la conversion. @return nombre ajouté
function campaign.populate(controller)
	if not campaign.isMission(controller.currentMapID) then return 0 end
	local added = 0
	local ok, err = pcall(function()
		local global_mode = require('scripts/global_mode')
		local horde_ai = require('scripts/horde_ai')
		local present = 0
		for _, npc in ipairs(global_mode.listEnemyNPCs() or {}) do
			if campaign.isExtra(npc) then
				npc.OBJECTIVE_KILL = false -- non sauvegardé par le jeu
				present = present + 1
			end
		end
		if present > 0 then
			dlog('mission : ' .. present .. ' infectés supplémentaires déjà là')
			return
		end
		local converted, taken = 0, {}
		for _, z in ipairs(controller.zombies or {}) do
			local x, y = horde_ai.canonicalPlayerPos(z.actor)
			if x then taken[#taken + 1] = { x = x, y = y } end
			if z.converted then converted = converted + 1 end
		end
		local count = campaign.extraCount(converted)
		local px, py = controller:getPlayerPos()
		if count == 0 or not px then return end
		local data = game.worldObject.mapObjectDataBySMI or {}
		local barriers = campaign.barriers(data)
		local points = global_mode.reachablePoints(px, py, function(x, y)
			return campaign.blocks(barriers, x, y)
		end)
		if not points then return end
		local avoid = { { x = px, y = py } }
		for id, d in pairs(data) do
			if type(id) == 'string' and id:find('^player_spawn') and d.x and d.y then
				avoid[#avoid + 1] = { x = d.x, y = d.y }
			end
		end
		local player = getPlayerActor and getPlayerActor() or nil
		local spots = campaign.pickSpots(points, count, controller.rng, avoid, taken, function(p)
			return controller:playerSeesPoint(player, px, py, p)
		end)
		controller.categoryMix = controller.categoryMix or {}
		for i, spot in ipairs(spots) do
			local category = global_mode.nextCategory(controller.categoryMix, controller.rng)
			local entry = controller:spawnZombieAt(category, spot.x, spot.y,
				{ dormant = true, wave = 1, angle = controller.rng() * 360 })
			if entry then
				entry.actor:setID(campaign.PREFIX .. i)
				settle(controller, entry, spot)
				added = added + 1
			end
		end
		dlog('mission : ' .. added .. ' infectés supplémentaires (' .. converted .. ' convertis, '
			.. #points .. ' cases reliées)')
	end)
	if not ok then dlog('infectés supplémentaires ERREUR : ' .. tostring(err)) end
	return added
end

return campaign
