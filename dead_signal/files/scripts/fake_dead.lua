-- DEAD SIGNAL — faux morts : des infectés couchés qui semblent morts.
--
-- Posés à l'exécution (les cartes ne sont pas touchées), hors de la vue du joueur et loin de
-- lui. Ce sont des zombies à terre sans limite de temps (scripts/downed.lua) : ils respirent
-- et tressaillent, se relèvent quand le joueur approche, tire près d'eux ou les touche, et
-- s'achèvent avant. Hors vague et hors plafond, comme les ennemis d'une carte (z.converted) :
-- ils ne retiennent jamais une fin de vague. Réglages : config.fakeDead.
--
-- Rien n'est sauvegardé par le mod : une partie rechargée en repose.
local fake_dead = {}

local config = require('scripts/config')
local log = require('scripts/log')
local downed = require('scripts/downed')
local global_mode = require('scripts/global_mode')

fake_dead.CELLS = 1500 -- cases parcourues par image (parcours étalé : pas d'à-coup)

local state -- { world, wait, placed, list = { [z] = true }, search, pool }

local function dlog(msg) log.write('[DS] faux mort : ' .. tostring(msg)) end

--- Les cases accessibles, cherchées une fois, un peu à chaque image. @return vrai quand c'est prêt
local function explored(owner)
	if state.pool ~= nil then return true end
	if not state.search then
		local px, py = owner:getPlayerPos()
		if not px then return true end
		state.search = global_mode.reachStart(px, py)
		if not state.search then return true end -- findSleeperSpot se débrouille sans
	end
	local points, failed = global_mode.reachStep(state.search, fake_dead.CELLS)
	if points or failed then state.pool, state.search = points or false, nil end
	return state.pool ~= nil
end

--- Emplacement tiré comme pour les endormis des vagues : accessible, loin, hors de vue.
local function findSpot(owner)
	if not owner.findSleeperSpot then return nil end
	-- la recherche des cases accessibles est coûteuse : gardée d'une pose à l'autre
	local shared = owner.reachable
	owner.reachable = state.pool
	local ok, spot = pcall(owner.findSleeperSpot, owner)
	state.pool, owner.reachable = owner.reachable, shared
	if not ok then dlog(spot) return nil end
	return spot
end

--- Couche un nouveau zombie à cet endroit. @return son entrée, ou nil
function fake_dead.place(owner, x, y, angle)
	local z = owner:spawnZombieAt('normal', x, y, { dormant = true, angle = angle })
	if not z then return nil end
	if not downed.drop(z.actor, nil, true) then
		-- planche non peinte : il reste un endormi ordinaire
		return nil
	end
	-- ennemi de la carte : hors vague, hors plafond ; le scan global ne le reprend pas
	global_mode.markConverted(z.actor, z.category)
	z.converted, z.ambient, z.group, z.feign = true, nil, nil, true
	return z
end

--- Faux morts encore couchés.
function fake_dead.count()
	local n = 0
	for z in pairs(state and state.list or {}) do
		if downed.isFeigning(z.actor) then n = n + 1 else state.list[z] = nil end
	end
	return n
end

function fake_dead.update(owner, dt)
	local cfg = config.fakeDead
	if not (cfg and cfg.enabled and config.downed.enabled) or not owner.mode or owner.sheltered
		or not (owner.features and owner.features.zombie) -- pas avec la seule vision nocturne ou mini-carte
		or owner.playerDead or not dt or dt <= 0 then return end
	if not state or state.world ~= owner.currentWorldObj then
		state = { world = owner.currentWorldObj, wait = cfg.delay, placed = 0, list = {} }
	end
	if state.failed then return end
	state.wait = state.wait - dt
	if state.wait > 0 then return end
	if state.placed >= cfg.total or fake_dead.count() >= cfg.count then
		state.wait = cfg.every
		return
	end
	local ok, err = pcall(function()
		if not explored(owner) then return end -- la suite aux prochaines images
		local spot = findSpot(owner)
		local z = spot and fake_dead.place(owner, spot.x, spot.y, math.random() * 360)
		if z then
			state.placed, state.list[z] = state.placed + 1, true
			dlog('posé en ' .. math.floor(spot.x) .. ',' .. math.floor(spot.y))
		end
		-- les premiers se posent à la suite, les suivants de loin en loin
		if z and state.placed < cfg.count then state.wait = 0.2
		elseif not z and state.placed == 0 then state.wait = 2
		else state.wait = cfg.every end
	end)
	if not ok then
		state.failed = true
		dlog('ERREUR, abandonné : ' .. tostring(err))
	end
end

function fake_dead.reset()
	state = nil
end

return fake_dead
