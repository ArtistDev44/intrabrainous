-- DEAD SIGNAL — un zombie qui court trébuche, de temps en temps.
--
-- Rien n'est créé : le jeu sait déjà faire chuter un goon (goon:goToTripped, celui du
-- coup de pied). goon_combat_tripped le fait glisser puis le couche (1,3 s, mêlée x3),
-- goon_combat_tripped_get_up le relève, et horde_ai le remet en chasse comme après
-- toute chute. Ce n'est ni une mort ni un assommement : aucun événement, donc ni
-- score, ni vague, ni butin, ni relèvement, ni explosion. Le jeu sauvegarde ces deux
-- états ; le mod ne pose rien sur l'instance.
--
-- L'état vit dans owner.trip, lié à owner.horde : une nouvelle partie en refait un.
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local log = require('scripts/log')

local trip = {}

trip.SOUND = 'body_fall' -- son du jeu
local DOWN = { goon_combat_tripped = true, goon_combat_tripped_get_up = true }

trip.rng = math.random -- remplaçable par les tests

local function stateOf(owner)
	local state = owner.trip
	if not state or state.horde ~= owner.horde then
		state = { horde = owner.horde, clock = 0, timer = 0, next = 0, corpses = {},
			seen = setmetatable({}, { __mode = 'k' }) }
		owner.trip = state
	end
	return state
end

--- Un mort est tombé ici : on bute plus facilement dessus.
function trip.noteCorpse(owner, x, y)
	local cfg = config.trip
	if not cfg or not x or not y then return end
	local list = stateOf(owner).corpses
	list[#list + 1] = { x = x, y = y }
	while #list > cfg.corpsesKept do table.remove(list, 1) end
end

local function nearCorpse(state, x, y, range)
	for _, c in ipairs(state.corpses) do
		if (c.x - x) ^ 2 + (c.y - y) ^ 2 <= range * range then return true end
	end
	return false
end

local function alive(npc)
	return not (npc.dead == true or npc.unconscious == true or npc.IN_DEATH_QUEUE == true
		or npc._isValid == false)
end

--- Fait tomber ce zombie vers l'avant. @return true s'il est au sol
local function fall(npc)
	-- Le jeu lui ferait dire une réplique d'humain (« goon_stumbled »).
	local talk = rawget(npc, 'attemptTalk')
	npc.attemptTalk = function() return false end
	local ok, down = pcall(function()
		npc:goToTripped()
		local current = npc:getState()
		if not current or current.id ~= 'goon_combat_tripped' then return false end
		-- Il courait : toujours vers l'avant, jamais à la renverse.
		if current.doForwardTrip then current:doForwardTrip() end
		return true
	end)
	npc.attemptTalk = talk
	if not ok then error(down, 0) end
	if down then pcall(function() sound:playWorld(trip.SOUND, npc) end) end
	return down
end

--- Peut-il trébucher maintenant ? La course est mesurée par le déplacement.
local function candidate(owner, z, x, y, px, py, cfg)
	local npc = z.actor
	if z.fallen or z.boss or owner:isDormantZombie(z) or owner:isZombieBusy(z) or not alive(npc) then
		return false
	end
	if owner.barricade and owner.barricade:isHolding(npc) then return false end
	local d2 = (x - px) ^ 2 + (y - py) ^ 2
	-- Ni au contact (il frappe), ni hors de vue (personne ne le verrait).
	if d2 < cfg.minDistance ^ 2 or d2 > cfg.maxDistance ^ 2 then return false end
	return horde_ai.stateID(npc) == 'goon_alert'
end

local function step(owner, state, elapsed, px, py)
	local cfg = config.trip
	local now = state.clock
	-- Un seul à terre à la fois, puis un répit.
	local down = state.down
	if down and not (alive(down) and DOWN[horde_ai.stateID(down)]) then
		state.down, state.next = nil, now + cfg.cooldown
	end
	local free = not state.down and now >= state.next
	for _, z in ipairs(owner.zombies) do
		local npc = z.actor
		local chance = cfg.chance[z.category]
		if npc and chance and npc.getCenter then
			local x, y = npc:getCenter()
			local last = state.seen[npc]
			if not last then
				state.seen[npc] = { x = x, y = y, at = now }
			else
				local age = now - last.at
				local moved = math.sqrt((x - last.x) ^ 2 + (y - last.y) ^ 2)
				last.x, last.y, last.at = x, y, now
				if free and age > 0 and age <= 2 * elapsed and moved / age >= cfg.minSpeed
					and now >= (last.again or 0) and candidate(owner, z, x, y, px, py, cfg) then
					if nearCorpse(state, x, y, cfg.corpseRange) then chance = chance * cfg.corpseMult end
					if trip.rng() < chance * age and fall(npc) then
						last.again = now + cfg.again
						state.down, free = npc, false
					end
				end
			end
		end
	end
end

--- @param dt secondes de jeu, 0 en pause ; px, py : position du joueur
function trip.update(owner, dt, px, py)
	local cfg = config.trip
	if not cfg or dt <= 0 or not px or not py then return end
	local state = stateOf(owner)
	if state.failed then return end
	state.clock, state.timer = state.clock + dt, state.timer + dt
	if state.timer < cfg.interval then return end
	local elapsed = state.timer
	state.timer = 0
	local ok, err = pcall(step, owner, state, elapsed, px, py)
	if not ok then
		state.failed = true
		log.write('[chute] ERREUR, abandon pour cette partie : ' .. tostring(err))
	end
end

return trip
