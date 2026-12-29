-- DEAD SIGNAL — grenades éclair et grenades de gaz du jeu contre les infectés.
--
-- Le jeu fait déjà l'essentiel : actor:onFlashbanged pose l'état goon_flashbanged (4 s à
-- tituber), actor:onGasGrenade emplit gasDamage jusqu'à l'effet « gassed », puis goon_dizzy
-- et l'évanouissement. Ce que ce module ajoute, sur chaque infecté de la horde :
--   - ÉCLAIR : ce qu'il faisait tombe aussitôt (élan, bond, coup déjà parti, guet), il se
--     tient le visage et titube, ne frappe pas ; ensuite il reprend sa chasse. S'il n'avait
--     pas repéré le joueur (endormi compris), il va fouiller là où la grenade a éclaté.
--   - GAZ : il ralentit et tousse dès les premières bouffées, tombe à genoux quand la dose est
--     atteinte, puis s'évanouit : controller:finishKnockedOut le compte abattu.
--   - à terre (scripts/downed.lua) : l'éclair l'y laisse plus longtemps, ou trahit un faux
--     mort ; le gaz l'achève.
--   - BOSS : étourdi peu de temps, jamais au milieu d'une attaque (l'effet attend sa fin) ;
--     le gaz le ralentit sans l'endormir.
-- Que rien n'écourte l'étourdissement est garanti par horde_ai (isStunned, setState).
--
-- Les images viennent des planches (zombie_anim.shockPose) : rien n'est ajouté à l'écran.
-- Appelé par zombie_anim.update. Réglages : config.grenades. Rien n'est sauvegardé.
local grenades = {}

local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')

local max, min = math.max, math.min
local CELL = 64 -- px : autour d'un corps à terre, où chercher le gaz

local shocks = setmetatable({}, { __mode = 'k' }) -- [npc] = s
local clock, coughAt = 0, 0

local function cfg() return config.grenades end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function isGone(npc)
	return npc.dead == true or npc.IN_DEATH_QUEUE == true or npc._isValid == false
end

local function report(what, err)
	require('scripts/log').write('[DS] grenade, ' .. what .. ' : ' .. tostring(err))
end

local function bossOf(s)
	for _, b in ipairs(s.owner.boss and s.owner.boss.active or {}) do
		if b.z == s.z then return b end
	end
end

--- Valeur propre à cet infecté : boss, ancien, puis sa classe, sinon la valeur commune.
local function pick(list, s)
	local npc, z = s.npc, s.z
	return npc.__dsBoss and list.boss or z.elder and list.elder or list[z.category] or list.normal
end

local function play(name, npc, volume)
	local ok, audio = pcall(require, 'scripts/audio_director')
	if ok and audio.playAt then pcall(audio.playAt, name, npc, volume) end
end

--- Tout ce qu'il avait commencé s'arrête : élan, bond, coup déjà parti, guet immobile.
local function interrupt(s)
	local npc = s.npc
	require('scripts/zombie_anim').release(npc)
	npc.meleeQueue = false
	try(npc, 'cancelMeleeAttack')
	require('scripts/species').move(s.z)
end

--- Un endormi ne se rendort pas après cela : il passe aux aguets.
local function rouse(s)
	local owner, z, npc = s.owner, s.z, s.npc
	if z.dormant and owner.attendZombie then
		owner:attendZombie(z)
	elseif z.senses and npc.__dsDormant then
		require('scripts/far_sleep').stir(owner, z) -- sans effet sur une réserve d'ANTIDOTE
	end
end

--- À terre : un faux mort se trahit, les autres y restent plus longtemps.
local function floored(s)
	local down = s.npc.__dsDown
	if down.feign then
		require('scripts/downed').wake(s.npc)
	elseif not down.rising and tonumber(down.left) then
		down.left = down.left + cfg().flash.downed
	end
end

--- @param flash la méthode onFlashbanged d'origine
local function dazzle(s, flash, grenade)
	local npc, c = s.npc, cfg().flash
	local x, y = try(grenade, 'getCenter')
	if not x then x, y = try(npc, 'getCenter') end
	s.x, s.y = x, y
	local b = npc.__dsBoss and bossOf(s)
	if b and b.phase ~= 'chase' then
		s.pending = function() dazzle(s, flash, grenade) end
		return
	end
	interrupt(s)
	rouse(s)
	flash(npc, grenade)
	if horde_ai.stateID(npc) ~= 'goon_flashbanged' then return end -- en feu, déjà à terre...
	local state, time = npc:getState(), pick(c.time, s)
	state.time = time
	s.kind, s.since = 'flash', 0
	if b then
		-- la faille du jeu (dégâts doublés) serait trop pour un boss ; pas d'attaque au réveil
		if tonumber(state.damageMultiplier) then state.damageMultiplier = 1 end
		b.cooldown = max(tonumber(b.cooldown) or 0, time + c.bossRest)
	end
	if clock >= (s.criedAt or 0) then
		s.criedAt = clock + 3
		play(npc.__dsBoss and 'ds_external_growl_tank' or 'ds_external_snarl_normal', npc)
	end
end

--- Ralenti par le gaz, sans toucher aux allures du mod : le champ « slowdown » du jeu.
local function slow(s, share)
	local npc = s.npc
	if share == s.slow then return end
	if not s.slow then s.ownSlow = tonumber(npc.slowdown) or 0 end
	s.slow = share
	npc.slowdown = share and min(0.9, s.ownSlow + share) or s.ownSlow
	try(npc, 'scaleMoveSpeed')
end

--- @param inhale la méthode onGasGrenade d'origine
local function choke(s, inhale, gas)
	local npc, c = s.npc, cfg().gas
	s.gasAt = clock
	local limits = npc.GAS_DAMAGE
	if npc.__dsBoss then return false end -- ralenti seulement (update)
	if type(limits) == 'table' and not s.limits then
		-- un colosse tient plus longtemps : sa dose à lui, celle de la classe reste intacte
		s.limits = {}
		for k, v in pairs(limits) do s.limits[k] = v end
		s.limits.max = (tonumber(limits.max) or 100) * pick(c.dose, s)
		npc.GAS_DAMAGE = s.limits
	end
	local answer = inhale(npc, gas)
	local full = s.limits and s.limits.max or 100
	if (tonumber(npc.gasDamage) or 0) >= full and not s.gassed then
		s.gassed = true
		-- le jeu attend 1 s, pendant laquelle il courait encore sur le joueur
		local state = try(npc, 'getState')
		if npc.__dsDown then
			s.lastBreath = c.floor -- l'état goon_dizzy ne se joue pas sur un corps à terre
		elseif state and state.onDizzy and not horde_ai.isPhysicalState(state.id) then
			interrupt(s)
			state:onDizzy()
		end
	end
	return answer
end

--- Pose nos deux méthodes par-dessus celles du zombie.
local function wire(s)
	local npc = s.npc
	for name, act in pairs({ onFlashbanged = dazzle, onGasGrenade = choke }) do
		local original = npc[name]
		if type(original) == 'function' then
			npc[name] = function(self, grenade, ...)
				-- `s.busy` : enveloppé deux fois (voir floor), la première s'occupe de tout
				if not s.live or s.busy or isGone(self) or self.unconscious == true or not cfg().enabled then
					return original(self, grenade, ...)
				end
				if self.__dsDown and name == 'onFlashbanged' then return floored(s) end
				s.busy = true
				local ok, answer = pcall(act, s, original, grenade)
				s.busy = nil
				if ok then return answer end
				report(name, answer)
				return original(self, grenade, ...)
			end
		end
	end
end

--- Un corps à terre est « inconscient » pour le jeu, qui ne lui fait rien respirer
-- (gas_spreading.doAOE) : on cherche le nuage pour lui.
local function breatheDown(s, dt)
	s.sniff = (s.sniff or 0) - dt
	if s.sniff > 0 then return end
	s.sniff = 0.1
	local world = game and game.worldObject
	if not world or try(world, 'getAOEActive') ~= true then return end
	local npc = s.npc
	local x, y = try(npc, 'getCenter')
	local found = x and try(npc.aoeTree, 'query', x - CELL / 2, y - CELL / 2, CELL, CELL)
	for i, object in pairs(type(found) == 'table' and found or {}) do
		if object.class == 'gas_spreading' then
			local ox, oy = try(object, 'getCenter')
			local reach = tonumber(object.burnDistance) or 32
			if ox and (ox - x) ^ 2 + (oy - y) ^ 2 <= reach * reach then npc:onGasGrenade(object) end
		end
		found[i] = nil -- table réutilisée par l'arbre du jeu, comme dans actor.processAOE
	end
end

--- L'étourdissement est fini : la chasse reprend, ou il va voir ce qui a éclaté.
local function recover(s)
	local owner, z, npc = s.owner, s.z, s.npc
	s.kind = nil
	if type(npc.meleeCooldown) == 'number' then
		npc.meleeCooldown = max(npc.meleeCooldown, cfg().flash.rest)
	end
	npc.__dsDirectChase = nil -- destination d'avant : à redemander
	if z.elder and z.senses then
		require('scripts/elders').heard(z, s.x, s.y)
	elseif z.senses then
		if not npc.__dsDormant and s.x and owner.investigate then owner:investigate(z, s.x, s.y) end
	elseif owner.reassertDirectChase then
		owner:reassertDirectChase(z, nil, nil, true)
	end
end

local function advance(s, dt)
	local npc, c = s.npc, cfg().gas
	if npc.__dsDown then
		if not s.floor then -- downed.lua a enveloppé onFlashbanged après nous : on repasse devant
			s.floor = true
			wire(s)
		end
		breatheDown(s, dt)
	end
	if s.lastBreath then
		s.lastBreath = s.lastBreath - dt
		if s.lastBreath <= 0 then
			s.lastBreath = nil
			-- à terre : downed.lua en fait sa mort ; relevé entre-temps : le jeu l'évanouit
			return npc:knockUnconscious(getPlayerActor and getPlayerActor() or nil)
		end
	end
	if s.pending then
		local b = bossOf(s)
		if not b then s.pending = nil
		elseif b.phase == 'chase' then
			local late = s.pending
			s.pending = nil
			late()
		end
	end
	local id = horde_ai.stateID(npc)
	if s.kind == 'flash' then
		s.since = s.since + dt
		-- ni coup ni élan, quoi qu'un autre module ait demandé entre-temps
		if npc.meleeQueue then npc.meleeQueue = false end
		if not horde_ai.isPhysicalState(id) then recover(s)
		elseif id ~= 'goon_flashbanged' then s.kind = nil end -- tombé, en feu, évanoui
	elseif id == 'goon_dizzy' then
		s.since = s.kind == 'gas' and s.since + dt or 0
		s.kind = 'gas'
	elseif s.kind == 'gas' then
		s.kind = nil
	end
	-- Toux et ralentissement tant qu'il respire le nuage, et un peu après.
	local inside = s.gasAt and clock - s.gasAt <= c.linger
	if s.gasAt and not inside then
		s.gasAt = nil
		if s.kind ~= 'gas' then s.gassed = nil end
	end
	slow(s, inside and s.kind ~= 'gas' and pick(c.slow, s) or nil)
	s.choking = inside or s.kind == 'gas'
	if s.choking and clock >= (s.coughAt or 0) and clock >= coughAt then
		s.coughAt, coughAt = clock + c.cough, clock + c.coughGap
		play('ds_external_retch_spitter', npc, 0.6)
	end
end

--- Une image de toute la horde. owner : le contrôleur.
function grenades.update(owner, dt)
	if not (cfg() and cfg().enabled) or not dt or dt <= 0 then return end
	clock = clock + dt
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		if npc and not isGone(npc) and npc.unconscious ~= true then
			local s = shocks[npc]
			if not s then
				s = { npc = npc, z = z, owner = owner, live = true }
				shocks[npc] = s
				wire(s)
			end
			s.z, s.owner, s.live = z, owner, true
			local ok, err = pcall(advance, s, dt)
			if not ok and not s.failed then
				s.failed = true
				report('suivi', err)
			end
		end
	end
end

--- Ce que le dessin doit montrer : 'flash' ou 'gas' et depuis quand ; 'cough' s'il est
-- encore debout dans le nuage ; nil sinon.
function grenades.shockOf(npc)
	local s = shocks[npc]
	if not (s and s.live) then return nil end
	if s.kind then return s.kind, s.since end
	return s.choking and 'cough' or nil
end

--- Fin de partie : les méthodes posées redeviennent transparentes.
function grenades.reset()
	for _, s in pairs(shocks) do
		if s.slow then pcall(slow, s, nil) end
		s.live, s.kind, s.pending, s.choking = false, nil, nil, nil
	end
	shocks = setmetatable({}, { __mode = 'k' })
	clock, coughAt = 0, 0
end

return grenades
