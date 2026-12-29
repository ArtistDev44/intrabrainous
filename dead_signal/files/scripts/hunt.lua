-- DEAD SIGNAL — la traque : sur certaines missions, les infectés proches de la carte viennent
-- vers le joueur SANS l'avoir vu. Réglages et liste des missions : config.hunt ; le joueur
-- peut la couper (Options > Commandes, « Infectés en traque »).
--
-- Ils vont au pas, par le chemin du jeu (controller:investigate), vers une position
-- approximative rafraîchie, par petits groupes plafonnés. Dès qu'ils voient le joueur, les
-- règles ordinaires reprennent (controller:updateSenses, antidote_alert) et ils courent.
-- Rien n'est créé ni déplacé. Une porte fermée ou simplement verrouillée sur leur chemin est
-- défoncée ; celles de l'histoire les arrêtent (scripts/barricade.lua).
-- Chaque espèce approche à sa façon : config.hunt.species.
local config = require('scripts/config')
local antidote = require('scripts/antidote')
local campaign = require('scripts/campaign')
local horde_ai = require('scripts/horde_ai')
local settings = require('scripts/settings')
local species = require('scripts/species')
local log = require('scripts/log')

local hunt = {}

local sqrt, cos, sin, atan2, pi = math.sqrt, math.cos, math.sin, math.atan2, math.pi

--- La traque est-elle prévue sur cette carte ?
function hunt.allowed(mapID)
	local c = config.hunt
	if not (c and c.enabled) or type(mapID) ~= 'string' then return false end
	local listed = c.missions[mapID]
	if listed ~= nil then return listed end
	if antidote.isMap(mapID) then return c.antidote end
	local sourdine = package.loaded['scripts/sourdine_campaign']
	if mapID:find('^sourdine') or sourdine and sourdine.isMap and sourdine.isMap(mapID) then
		return c.sourdine
	end
	return campaign.isMission(mapID) and c.campaign
end

--- Infecté de la carte posé comme les autres : ni personnage nommé ni acteur de scène.
local function ordinary(npc)
	if npc.interactDialogue then return false end
	local id = npc.id
	return type(id) ~= 'string' or id:find('^ds_') ~= nil or id:find('_u_%d+$') ~= nil
end

local function eligible(owner, z)
	local npc = z.actor
	return npc and z.converted and z.senses and not z.dormant and not z.held and not z.besieger
		and not z.boss and not z.feign and not z.meal and not z.turretTarget and not z.elder
		and not (npc.__dsBoss or npc.__dsDormant or npc.__dsDown or npc.__dsNest or npc.__dsVaulting)
		and npc.dead ~= true and ordinary(npc)
		and not horde_ai.isPhysicalState(horde_ai.stateID(npc))
end

--- Ne traque plus. Celui qui a vu le joueur garde sa course.
local function drop(owner, state, z, now, rest)
	state.members[z] = nil
	local mine = z.stalk ~= nil
	z.stalk = nil
	if not z.actor then return end
	species.release(owner, z, not z.senses)
	if rest then z.stalkRest = now + config.hunt.cooldown end
	if mine and z.senses and z.probe then
		z.probe = nil
		horde_ai.glueRestNow(z.actor)
	end
end

local function releaseAll(owner, now)
	local state = owner.hunt
	if not state then return end
	for z in pairs(state.members) do drop(owner, state, z, now) end
end

--- Une position approximative du joueur, praticable et de son côté des murs : un point de
-- l'autre côté ferait revenir l'infecté sur ses pas.
local function guess(owner, npc, px, py, fuzz)
	local rng = owner.rng or math.random
	local player = getPlayerActor and getPlayerActor() or nil
	for _ = 1, 6 do
		local a, r = rng() * 2 * pi, fuzz * (0.5 + rng() * 0.5)
		local x, y = px + cos(a) * r, py + sin(a) * r
		if species.walkable(x, y)
			and horde_ai.glueClearLine(npc, px, py, x, y, player) ~= false then return x, y end
	end
	return px, py
end

--- Une porte l'occupe : il y va, il la frappe, ou il s'engouffre.
local function atDoor(owner, z)
	return z.doorGoal ~= nil or z.lurch ~= nil
		or (owner.barricade ~= nil and owner.barricade:isHolding(z.actor))
end

--- Une image d'un traqueur.
local function advance(owner, state, z, m, dt, px, py, now)
	local c = config.hunt
	if not eligible(owner, z) then return drop(owner, state, z, now) end
	local npc = z.actor
	local x, y = horde_ai.canonicalPlayerPos(npc)
	if not x then return drop(owner, state, z, now) end
	local d = sqrt((x - px) ^ 2 + (y - py) ^ 2)
	local kind = species.kindOf(z)
	local style = c.species[kind] or c.species.normal
	if d > c.range * c.leave and not style.stubborn then return drop(owner, state, z, now, true) end
	-- un bruit l'occupe : il va d'abord voir
	if z.probe and z.stalk ~= m then
		species.release(owner, z, false)
		m.x, m.y, m.since = x, y, now
		return
	end
	-- une porte entre eux : il s'y tient, sans pause ni nouveau but
	if atDoor(owner, z) then
		species.move(z)
		m.halted, m.t = false, style.go or 0
		m.x, m.y, m.since, m.gx, m.gy = x, y, now, nil, nil
		return
	end
	-- ceux qui gardent leurs distances s'arrêtent là, et attendent
	if style.standoff and d <= style.standoff then
		if z.probe then
			z.probe = nil
			horde_ai.glueRestNow(npc)
		end
		species.still(z, atan2(py - y, px - x))
		m.x, m.y, m.since, m.refresh = x, y, now, 0
		return
	end
	if style.halt then
		m.t = m.t - dt
		if m.t <= 0 then
			-- pas avancé depuis la dernière pause : quelque chose l'arrête, il insiste
			local stuck = not m.halted and m.gx and (x - m.gx) ^ 2 + (y - m.gy) ^ 2 < 8 ^ 2
			m.halted = not m.halted and not stuck
			m.t = m.halted and style.halt or style.go
			if not m.halted then m.gx, m.gy = x, y end
		end
	end
	if m.halted then
		species.still(z, atan2(py - y, px - x) + sin(m.t * 4) * (style.sweep or 0))
		m.since = now
		return
	end
	species.move(z)
	species.step(owner, z, style.step, false)
	if now >= m.refresh or not z.probe then
		m.refresh = now + c.refresh
		local fuzz = style.fuzz or c.fuzz
		-- le point visé est encore près du joueur : il s'y tient
		if not z.probe or (z.probe.x - px) ^ 2 + (z.probe.y - py) ^ 2 > (fuzz * 1.25) ^ 2 then
			local tx, ty = guess(owner, npc, px, py, fuzz)
			owner:investigate(z, tx, ty)
			z.stalk = m
		end
	end
	-- porte close, obstacle : il renonce un moment
	if (x - m.x) ^ 2 + (y - m.y) ^ 2 > 32 ^ 2 then
		m.x, m.y, m.since = x, y, now
	elseif not style.stubborn and now - m.since >= c.giveUp then
		drop(owner, state, z, now, true)
	end
end

--- Un petit groupe de plus : le plus proche et ses voisins.
local function recruit(owner, state, px, py, now)
	local c = config.hunt
	local busy = 0
	for _, z in ipairs(owner.zombies) do
		if state.members[z] then busy = busy + 1
		elseif z.converted and not owner:isDormantZombie(z) then
			busy = busy + 1
			z.stalkRest = now + c.cooldown -- après une chasse, il souffle
		end
	end
	if now < state.next or busy >= c.maxActive then return end
	local near = {}
	for _, z in ipairs(owner.zombies) do
		if not state.members[z] and now >= (z.stalkRest or 0) and eligible(owner, z) then
			local x, y = horde_ai.canonicalPlayerPos(z.actor)
			local d = x and sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if d and d <= c.range then near[#near + 1] = { z = z, x = x, y = y, d = d } end
		end
	end
	if #near == 0 then return end
	table.sort(near, function(a, b) return a.d < b.d end)
	local rng = owner.rng or math.random
	local size = c.groupMin + math.floor(rng() * (c.groupMax - c.groupMin + 1))
	size = math.min(size, c.groupMax, c.maxActive - busy)
	local first, n = near[1], 0
	for _, e in ipairs(near) do
		if n >= size then break end
		if (e.x - first.x) ^ 2 + (e.y - first.y) ^ 2 <= c.groupRadius ^ 2 then
			n = n + 1
			local style = c.species[species.kindOf(e.z)] or c.species.normal
			-- le coureur commence par guetter
			state.members[e.z] = { x = e.x, y = e.y, since = now, refresh = 0,
				halted = style.haltFirst == true, t = style.haltFirst and style.halt or style.go or 0 }
		end
	end
	state.next = now + c.groupPause
	log.write('[DS] traque : ' .. n .. ' infecté(s) se mettent en route')
end

local function step(owner, dt, px, py)
	local c, now = config.hunt, owner.gameTime or 0
	if not (owner.features and owner.features.zombie) or owner.sheltered or owner:isPlayerDead()
		or settings.get('traque') == 'non' or not hunt.allowed(owner.currentMapID) then
		return releaseAll(owner, now)
	end
	local state = owner.hunt
	if not state or state.horde ~= owner.horde then
		state = { horde = owner.horde, members = {}, next = c.grace, wait = 0 }
		owner.hunt = state
	end
	local ok, scene = pcall(function() return cutscene.state:getCutscene() end)
	if ok and scene then
		releaseAll(owner, now)
		state.next = math.max(state.next, now + c.afterScene)
		return
	end
	if now < c.grace then return end
	for z, m in pairs(state.members) do advance(owner, state, z, m, dt, px, py, now) end
	state.wait = state.wait - dt
	if state.wait <= 0 then
		state.wait = c.interval
		recruit(owner, state, px, py, now)
	end
end

--- (px, py) : le joueur. Appelé par controller:updateHorde, avant species.update.
function hunt.update(owner, dt, px, py)
	if not dt or dt <= 0 or not px or owner.huntFailed then return end
	local ok, err = pcall(step, owner, dt, px, py)
	if not ok then
		owner.huntFailed = true
		pcall(releaseAll, owner, owner.gameTime or 0)
		log.write('[DS] traque ERREUR, abandonnée : ' .. tostring(err))
	end
end

--- Infectés actuellement en route. (Essais)
function hunt.count(owner)
	local n = 0
	for _ in pairs(owner.hunt and owner.hunt.members or {}) do n = n + 1 end
	return n
end

return hunt
