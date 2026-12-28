-- DEAD SIGNAL — mutator « Debug » : joueur immortel et traverse les murs.
--
-- API du jeu (_reference/api_dump/game) :
--   onHitBullet, onHitMelee, onHitExplosion passent par player:takeDamage
--     (player_controller.lua, src 2035) ; la santé baisse par player:changeHealth
--     (src 2071), qui tue à 0 (actor.lua:618) ; status_effects appelle player:die.
--     On enveloppe ces trois méthodes sur CETTE instance, jamais sur la classe.
--   Corps Box2D : player.fixture (entity.initHitbox), filtre posé une fois
--     (actor.lua:760, P_MASK = murs, PNJ, murs invisibles, objets ; portes comprises).
--     Masque à 0 : plus aucun contact physique. La catégorie reste, donc les rayons
--     (vue, balles) voient toujours le joueur.
--   Bords : world:getFloorTileGrid():getSize() en cases, :getTileSize() en pixels.
--
-- Rien n'est sauvegardé : player:save n'écrit ni les méthodes ni le filtre.
local horde_ai = require('scripts/horde_ai')
local debug_jump = require('scripts/debug_jump') -- ANTIDOTE : Page précédente / suivante
local debug_waves = require('scripts/debug_waves') -- QUARANTAINE : phases, vagues, boss
local debug_trials = require('scripts/debug_trials') -- menu d'essais, compteur

local debug_mode = {}

local active = nil -- { player, wrapped = { nom = { own, ours } }, filter }
local paused = nil -- infection mise en pause : { session, wrapped }

--- Remplace target[name] par make(original) sur l'instance seulement.
local function wrap(state, target, name, make)
	local original = target[name]
	if type(original) ~= 'function' then return end
	local entry = { own = rawget(target, name) }
	entry.ours = make(original)
	rawset(target, name, entry.ours)
	state.wrapped[name] = entry
end

--- Enveloppée depuis par un autre : la nôtre reste, mais relaie (state.off).
local function unwrap(state, target)
	state.off = true
	for name, entry in pairs(state.wrapped) do
		if rawget(target, name) == entry.ours then rawset(target, name, entry.own) end
	end
	state.wrapped = {}
end

local function protect(player)
	local state = { player = player, wrapped = {} }
	for _, name in ipairs({ 'takeDamage', 'die' }) do
		wrap(state, player, name, function(original)
			return function(self, ...)
				if state.off then return original(self, ...) end
			end
		end)
	end
	wrap(state, player, 'changeHealth', function(original)
		return function(self, amount, ...)
			if not state.off and type(amount) == 'number' and amount < 0 then return end
			return original(self, amount, ...)
		end
	end)
	return state
end

--- L'infection attend : ni contamination, ni progression, ni gêne. Son niveau est gardé.
local function pauseInfection(session, player)
	if paused and paused.session == session then return end
	if paused then unwrap(paused, paused.session) end
	paused = nil
	if not session then return end
	local state = { session = session, wrapped = {} }
	for _, name in ipairs({ 'onScratch', 'onAcid' }) do
		wrap(state, session, name, function(original)
			return function(self, ...)
				if state.off then return original(self, ...) end
				return false
			end
		end)
	end
	wrap(state, session, 'update', function(original)
		return function(self, dt, who, frozen)
			return original(self, dt, who, frozen or not state.off)
		end
	end)
	-- Course ralentie par la maladie : rendue ; la session la repose ensuite.
	if session.slow and session.slow ~= 1 then
		horde_ai.glueSetInfectionSlow(player, 1)
		session.slow = 1
	end
	paused = state
end

--- Redonne au corps ses collisions. Masque changé depuis par le jeu : on le laisse.
local function solid(state)
	local filter = state.filter
	state.filter = nil
	if not filter then return end
	pcall(function()
		local category, mask = filter.fixture:getFilterData()
		if mask == 0 then filter.fixture:setFilterData(category, filter.mask, filter.group) end
	end)
end

--- Chaque image : le jeu peut reposer le filtre (nouveau corps au rechargement).
local function ghost(state)
	local fixture = state.player.fixture
	if not fixture then return end
	local category, mask, group = fixture:getFilterData()
	if mask == 0 then return end
	state.filter = { fixture = fixture, mask = mask, group = group }
	fixture:setFilterData(category, 0, 0)
end

--- Sans murs, plus rien n'arrête le joueur au bord de la carte.
local function keepInside(player)
	local body, world = player.body, game and game.worldObject
	local grid = world and world.getFloorTileGrid and world:getFloorTileGrid()
	if not (body and grid) then return end
	local width, height = grid:getSize()
	local tileW, tileH = grid:getTileSize()
	local x, y = body:getPosition()
	local cx = math.max(tileW, math.min(x, (width - 1) * tileW))
	local cy = math.max(tileH, math.min(y, (height - 1) * tileH))
	if cx == x and cy == y then return end
	body:setPosition(cx, cy)
	body:setLinearVelocity(0, 0)
end

--- Rend tout au joueur et à l'infection. Idempotent.
function debug_mode.isActive() return active ~= nil end

function debug_mode.stop()
	debug_jump.stop()
	debug_waves.stop()
	debug_trials.stop()
	local state = active
	active = nil
	if paused then unwrap(paused, paused.session) end
	paused = nil
	if not state then return end
	solid(state)
	unwrap(state, state.player)
end

--- @param owner le contrôleur (features.debug, infection)
function debug_mode.update(owner, dt)
	local player = getPlayerActor and getPlayerActor() or nil
	if not (owner.features.debug and player) then return debug_mode.stop() end
	-- Activé sur un joueur déjà mort : ne rien toucher.
	if player.isDead and player:isDead() then return debug_mode.stop() end
	if not active or active.player ~= player then
		debug_mode.stop()
		active = protect(player)
	end
	pauseInfection(owner.infection, player)
	ghost(active)
	keepInside(player)
	debug_jump.update(owner)
	debug_waves.update(owner)
	debug_trials.update(owner, dt)
end

return debug_mode
