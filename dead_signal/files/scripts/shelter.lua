-- DEAD SIGNAL — mise à l'abri de Sean pendant l'injection d'ANTIDOTE (scripts/sewer_story.lua).
--
-- Tant que owner.sheltered est vrai :
--   - Sean ne prend ni coup ni dégât (takeDamage, die, changeHealth négatif, onHit*) ;
--   - les infectés sont figés : leur update est remplacé sur l'instance, leur élan annulé ;
--     ceux de la carte qui le chassaient le perdent et retourneront à leur poste ;
--   - projectiles, mèches, cris et explosions en attente sont annulés ;
--   - controller.lua ne mène plus la horde (mêlée, chasse, réveils, renforts), les morts
--     ne se relèvent pas et la fièvre attend.
-- Rien n'est sauvegardé : ni les méthodes ni le drapeau. stop() rend tout, et peut être rappelé.
local log = require('scripts/log')

local shelter = {}

local function dlog(msg) log.write('[Abri] ' .. tostring(msg)) end

--- Remplace target[name] sur l'instance seulement ; relaie l'original une fois l'abri levé.
local function wrap(state, target, name, instead)
	local original = target[name]
	if type(original) ~= 'function' then return end
	local entry = { target = target, name = name, own = rawget(target, name) }
	entry.ours = function(self, ...)
		if state.off then return original(self, ...) end
		return instead(original, self, ...)
	end
	rawset(target, name, entry.ours)
	state.wrapped[#state.wrapped + 1] = entry
end

local function refuse() return false end

local function protect(state, player)
	for _, name in ipairs({ 'takeDamage', 'die', 'onHitMelee', 'onHitBullet', 'onHitExplosion' }) do
		wrap(state, player, name, refuse)
	end
	wrap(state, player, 'changeHealth', function(original, self, amount, ...)
		if type(amount) == 'number' and amount < 0 then return end
		return original(self, amount, ...)
	end)
end

local function halt(npc)
	pcall(function() if npc.body then npc.body:setLinearVelocity(0, 0) end end)
end

local function freeze(state, npc)
	if type(npc) ~= 'table' or npc.PLAYER or state.frozen[npc] then return end
	state.frozen[npc] = true
	wrap(state, npc, 'update', function(_, self) halt(self) end)
	wrap(state, npc, 'performMelee', refuse)
end

--- Tous les infectés : ceux du mod, et les ennemis de la carte pas encore convertis.
local function freezeAll(owner, state)
	for _, z in ipairs(owner.zombies or {}) do
		if z.actor then
			freeze(state, z.actor)
			halt(z.actor)
		end
	end
	local ok, npcs = pcall(function() return require('scripts/global_mode').listEnemyNPCs() end)
	for _, npc in ipairs(ok and npcs or {}) do freeze(state, npc) end
end

--- Annule ce qui est déjà parti : crachats, mèches, cris, explosions en file.
local function disarm(owner)
	for _, name in ipairs({ 'spitter', 'exploder', 'screamer' }) do
		local module = owner[name]
		if module then pcall(module.reset, module) end
	end
	if owner.deathEffects then owner.deathEffects.queue = {} end
end

function shelter.start(owner)
	if owner.shelter then return end
	local state = { wrapped = {}, frozen = {} }
	owner.shelter, owner.sheltered = state, true
	local ok, err = pcall(function()
		protect(state, getPlayerActor())
		disarm(owner)
		for _, z in ipairs(owner.zombies or {}) do
			if z.actor and z.converted and not z.senses and not z.dormant then
				pcall(owner.calmZombie, owner, z)
			end
		end
		freezeAll(owner, state)
	end)
	if not ok then dlog('ERREUR : ' .. tostring(err)) end
end

--- Chaque image : les apparus entre-temps sont figés aussi.
function shelter.update(owner)
	local state = owner.shelter
	if not state then return end
	freezeAll(owner, state)
	if owner.deathEffects then owner.deathEffects.queue = {} end
end

function shelter.stop(owner)
	local state = owner.shelter
	owner.shelter, owner.sheltered = nil, false
	if not state then return end
	state.off = true
	for i = #state.wrapped, 1, -1 do
		local entry = state.wrapped[i]
		-- Enveloppée depuis par un autre : la nôtre reste en place et relaie.
		if rawget(entry.target, entry.name) == entry.ours then rawset(entry.target, entry.name, entry.own) end
	end
	pcall(disarm, owner)
end

return shelter
