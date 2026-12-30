-- DEAD SIGNAL — mutator « Morts qui se relèvent ».
--
-- Un zombie abattu sur quatre est seulement assommé. Il compte comme mort dès sa
-- chute (score, munitions, vague), reste au sol, tressaille et râle, puis se
-- relève une seule fois. Au sol, un tir, un coup ou « Achever » le tue pour de bon.
--
-- Le jeu sait déjà tout faire ; rien n'est créé ni remplacé :
--   goon:knockUnconscious (goon.lua:4473) couche le corps, état goon_choked :
--     on peut le porter, l'achever (finishOffCheck, 6850), lui tirer dessus
--     (filtre BULLET_HITABLE, setUnconscious:2461) ; toute blessure mortelle y
--     appelle die(…, true) (states/choked.lua:13) ;
--   goon:awaken (2332) le remet debout : état goon_waking_up, une seconde, avec
--     les images de réveil, puis goon_fear, que horde_ai change en chasse ;
--   goon:save (7326) note `unconscious`, l'état et `koCounted` : un corps au sol
--     dans une sauvegarde est, sans le mod, un ennemi assommé ordinaire.
-- Un coup de mêlée fatal n'appelle pas die() mais knockUnconscious
-- (takeDamage:4513) : les deux sont enveloppés, par zombie. Le jeu ne distingue
-- pas les balles dans la tête (actor.DAMAGE_TYPE n'a que BULLET).
--
-- Notre délai n'est pas `wakeUpTime`, sauvegardé par le jeu : sans le mod, un
-- corps se relèverait. Il reste en mémoire et repart de zéro au chargement.
local rising = {}

local log = require('scripts/log')
local hud = require('scripts/hud')
local antidote = require('scripts/antidote')
local audio_director = require('scripts/audio_director')
local exploder = require('scripts/exploder')
local global_mode = require('scripts/global_mode')
local horde_ai = require('scripts/horde_ai')
local screamer = require('scripts/screamer')
local zombie_types = require('scripts/zombie_types')

rising.DEFAULTS = {
	chance = 0.25, delayMin = 8, delayMax = 20, warning = 2.5, health = 0.5,
	bodyHealth = 10, maxBodies = 8, mapBodiesMin = 3, mapBodiesMax = 4, mapRange = 56,
}
local LIMITS = {
	chance = { 0, 1 }, delayMin = { 1, 600 }, delayMax = { 1, 600 }, warning = { 1, 10 },
	health = { 0.05, 1 }, bodyHealth = { 1, 1000 }, maxBodies = { 0, 100 },
	mapBodiesMin = { 0, 50 }, mapBodiesMax = { 0, 50 }, mapRange = { 0, 400 },
}

rising.SOUND = 'ds_external_rattle_normal' -- audio_director.lua ; toujours le même râle
rising.SOUND_VOLUME = 0.6
local BEAT, JERK = 0.45, 0.13              -- s entre deux tressaillements, durée d'un seul
-- Hauteur du corps pour les balles. Couché, le jeu lui donne 40 (actor.lua:200) : la
-- balle part de 190 et passe au-dessus de son bord, elle ne le touche qu'à plus de
-- 370 px. Visé, il doit pouvoir être achevé d'un tir. Debout, le jeu remet 190.
rising.BODY_HEIGHT = 120
local NEVER = { [exploder.CATEGORY] = true, [screamer.CATEGORY] = true }

local function tr(key, default) return _T and _T(key, default) or default end
local function dlog(msg) log.write('[releve] ' .. tostring(msg)) end

function rising.sanitize(options)
	local out = {}
	for key, value in pairs(rising.DEFAULTS) do
		local number = tonumber(options and options[key])
		if not number or number ~= number then number = value end
		out[key] = math.max(LIMITS[key][1], math.min(LIMITS[key][2], number))
	end
	out.delayMax = math.max(out.delayMin, out.delayMax)
	out.mapBodiesMax = math.max(out.mapBodiesMin, out.mapBodiesMax)
	return out
end

local session = {}
session.__index = session
local current = nil -- une seule partie à la fois ; nil : les enveloppes laissent tout passer

--- À terre, vivant ? Lecture directe : appelé pour chaque zombie à chaque image.
local function isDown(npc) return npc.unconscious == true end

local function isGone(npc)
	return npc.dead == true or npc.IN_DEATH_QUEUE == true or npc._isValid == false
end

local function removeFrom(list, value)
	for i = #list, 1, -1 do
		if list[i] == value then table.remove(list, i) end
	end
end

--- Enveloppe les deux façons de tomber, une fois par zombie.
local function wrap(npc)
	npc.__dsRising = true
	require('scripts/downed').guardDeath(npc) -- achevé au sol, il y meurt sans pivoter
	local die, knock = npc.die, npc.knockUnconscious
	if type(die) ~= 'function' or type(knock) ~= 'function' then return end
	npc.die = function(self, attacker, inflictor, skip, ...)
		if current and not skip and current:claims(self, true)
			and current:fall(self, knock, attacker, inflictor) then return end
		return die(self, attacker, inflictor, skip, ...)
	end
	npc.knockUnconscious = function(self, attacker, inflictor, ...)
		if current then
			-- Un coup sur un corps à terre l'assommerait une seconde fois.
			if current.byActor[self] then return die(self, attacker, inflictor, true) end
			if current:claims(self, false)
				and current:fall(self, knock, attacker, inflictor) then return end
		end
		return knock(self, attacker, inflictor, ...)
	end
end

--- @param owner contrôleur (zombies, handleEvent, wakeZombie…) ; @param rng 0..1
function rising.start(options, owner, rng)
	local self = setmetatable({ options = rising.sanitize(options), owner = owner,
		rng = rng or math.random, bodies = {}, byActor = {}, plan = nil }, session)
	local types = actor and actor.DAMAGE_TYPE or {}
	-- LETHAL : la lame du joueur. Ni EXPLOSION, ni FIRE, ni WINDOW.
	self.causes = { [types.BULLET or 1] = true, [types.LETHAL or 4] = true }
	current = self
	return self
end

--- Corps en attente, hors ennemis de la carte (controller:livingCounts).
function session:count()
	local count = 0
	for _, body in ipairs(self.bodies) do
		if not body.z.converted and not body.fresh then count = count + 1 end
	end
	return count
end

--- Ce zombie, qui vient de recevoir un coup fatal, est-il seulement assommé ?
-- Appelé par le jeu en plein calcul de dégâts : jamais d'erreur vers lui.
-- @param lethal true si le jeu allait le tuer, false s'il allait l'assommer
function session:claims(npc, lethal)
	local ok, yes = pcall(function()
		local z = self.owner:findZombieEntry(npc)
		if not z or z.counted or z.fallen or z.selfDestruct or z.boss or NEVER[z.category] then return false end
		if isDown(npc) or isGone(npc) or exploder.isSilentlyHeld(npc) then return false end
			-- rampant ou sans tête (scripts/maim.lua) : il meurt pour de bon
		if npc.__dsMaim == 'crawl' or npc.__dsMaim == 'head' then return false end
		if npc.__dsStomped then return false end -- écrasé au sol (scripts/stomp.lua)
		-- die() sans dégâts : égorgement, script de la carte.
		if lethal and ((tonumber(npc.health) or 1) > 0 or not self.causes[npc.lastDamageType]) then
			return false
		end
		if self.owner.activeExplosionDepth then return false end
		if self.forced == npc then return true end
		return #self.bodies < self.options.maxBodies and self.rng() < self.options.chance
	end)
	if not ok then dlog('tirage impossible : ' .. tostring(yes)) end
	return ok and yes == true
end

--- @param fresh true : pas encore compté (settle)
function session:lay(z, left, fresh)
	local npc = z.actor
	if not npc.__dsRising then wrap(npc) end -- un corps de la carte ne l'est pas encore
	-- Abattu à l'instant, il reste à zéro jusqu'à l'image suivante : le jeu ignore
	-- alors les autres plombs de la même décharge, qui l'achèveraient aussitôt.
	if not fresh then npc:setHealth(self.options.bodyHealth) end
	-- Le scan du mode global (convertExistingEnemies) ne doit pas le reprendre.
	global_mode.markConverted(npc, z.category)
	z.fallen = true
	local body = { npc = npc, z = z, left = left, fresh = fresh, side = 1 }
	self.bodies[#self.bodies + 1] = body
	self.byActor[npc] = body
	return body
end

function session:delay()
	local cfg = self.options
	return cfg.delayMin + (cfg.delayMax - cfg.delayMin) * self.rng()
end

--- @return true si le zombie est bien au sol ; sinon il meurt normalement
function session:fall(npc, knock, attacker, inflictor)
	local ok, err = pcall(function()
		-- achevé au sol (scripts/downed.lua) : lui aussi peut se relever, une seule fois
		if npc.__dsDown then require('scripts/downed').release(npc) end
		knock(npc, attacker, inflictor)
		if not isDown(npc) then error('toujours debout') end
		-- La mort est comptée à l'image suivante : poser des munitions ici, au milieu
		-- d'un impact de balle, créerait des objets pendant le calcul physique.
		self:lay(self.owner:findZombieEntry(npc), self:delay(), true)
	end)
	if not ok then dlog('chute impossible : ' .. tostring(err)) end
	return ok
end

--- Score, munitions, son : la branche DIED du contrôleur, une seule fois.
function session:settle(body)
	body.fresh = nil
	local npc = body.npc
	if self.owner:findZombieEntry(npc) == body.z then
		self.owner:handleEvent(actor.EVENTS.DIED, npc)
	end
	body.z.counted = true
	npc:setHealth(self.options.bodyHealth)
	-- goToDeathAnimation tache le sol, handleKnockoutAnimation non.
	pcall(function() npc:createBlood('death_1_blood', 0, 0) end)
	dlog(tostring(body.z.category) .. ' au sol, relevement dans ' .. math.floor(body.left) .. ' s')
end

--- Corps trouvé dans une sauvegarde : déjà compté, son délai repart.
function session:adopt(z)
	removeFrom(self.owner.zombies, z)
	if self.owner.horde then self.owner.horde:forget(z.actor) end
	z.saved, z.counted = nil, true
	self:lay(z, self:delay())
	dlog(tostring(z.category) .. ' repris au sol')
end

--- Porté, soulevé ou en train d'être achevé par le joueur ?
local function isHeld(npc)
	if npc.carried then return true end
	local player = getPlayerActor and getPlayerActor() or nil
	local state = player and player.getState and player:getState()
	return type(state) == 'table' and (state.target == npc or state.body == npc)
end

local function pose(npc, angle, stretch)
	pcall(function()
		if angle then npc:setViewAngle(angle) end
		local avatar = npc.avatar
		local mirrored = (tonumber(avatar.rScaleX) or 1) < 0 and -1 or 1
		avatar:setRenderScale(mirrored * stretch, 2 - stretch)
	end)
end

--- Rend au corps sa position de repos.
local function settleDown(body)
	if body.jerk then pose(body.npc, body.angle, 1) end
	body.jerk, body.warned, body.heard = nil, nil, nil
end

--- Tressaillements et râle étouffé : le corps se trahit avant de se relever.
function session:warn(body)
	local npc = body.npc
	if not body.warned then
		body.warned, body.angle = true, tonumber(npc.viewAngle)
	end
	if not body.heard then
		local name = audio_director.isLoaded(rising.SOUND) and rising.SOUND or 'ds_external_moan_normal'
		local _, _, _, refused = audio_director.playAt(name, npc, rising.SOUND_VOLUME)
		body.heard = refused ~= 'busy' -- trop de voix : on réessaie à l'image suivante
	end
	local jerk = (self.options.warning - body.left) % BEAT < JERK
	if jerk == (body.jerk == true) then return end
	body.jerk = jerk
	if jerk then body.side = -body.side end
	pose(npc, body.angle and body.angle + (jerk and 7 * body.side or 0), jerk and 1.07 or 1)
end

--- Le corps se relève et chasse. Il ne compte plus jamais : ni score, ni
-- munitions, ni fin de vague (z.counted, z.ambient), ni second relèvement.
function session:rise(body)
	local npc, z, owner = body.npc, body.z, self.owner
	settleDown(body)
	npc.tripAttemptQueued = false -- la balle fatale l'aurait fait trébucher au réveil
	if isDown(npc) then npc:awaken() end
	npc:setHealth(math.max(1, math.floor(npc:getMaxHealth() * self.options.health + 0.5)))
	z.fallen, z.counted, z.risen = nil, true, true
	z.ambient = not z.converted or nil
	z.group, z.tracks, z.knockedOutAt, z.physicalSince = nil, nil, nil, nil
	z.dormant, z.senses = nil, true
	owner.zombies[#owner.zombies + 1] = z
	local x, y = npc:getCenter()
	z.hordeSeq = owner:registerHordeZombie(npc, z.category, x, y, true)
	owner:wakeZombie(z, nil, 'releve')
end

--- Un corps, une image. @return false s'il n'est plus à suivre
function session:advance(body, dt)
	local npc = body.npc
	if isGone(npc) then -- achevé, ou retiré du monde
		-- le jeu ne montre rien à sa mort : sursaut, sauf explosion et feu
		local types = actor and actor.DAMAGE_TYPE or {}
		local last = npc.lastDamageType
		if (npc.dead or npc.IN_DEATH_QUEUE) and (last == nil or last ~= types.EXPLOSION and last ~= types.FIRE) then
			pcall(function() require('scripts/downed').corpse(npc) end)
		end
		if body.low then npc:setBulletHeight(body.low) end
		return false
	end
	if body.fresh then self:settle(body) end
	if not isDown(npc) then -- réveillé par le jeu (option « ennemis qui se réveillent »)
		self:rise(body)
		return false
	end
	if npc.getBulletHeight and npc:getBulletHeight() < rising.BODY_HEIGHT then
		body.low = npc:getBulletHeight()
		npc:setBulletHeight(rising.BODY_HEIGHT)
	end
	if horde_ai.stateID(npc) == 'goon_inside_dumpster' then return false end -- caché dans une benne
	if dt <= 0 then return true end
	if isHeld(npc) then
		settleDown(body)
		body.left = math.max(body.left, self.options.warning)
		return true
	end
	body.left = body.left - dt
	if body.left > self.options.warning then return true end
	if body.left > 0 then
		self:warn(body)
		return true
	end
	self:rise(body)
	return false
end

--- Carte ANTIDOTE : choisit les corps posés qui se relèveront, répartis le long
-- du trajet. Un corps relevé est retiré de la carte, et le jeu le retient dans la
-- sauvegarde : le total est tenu en comptant ceux qui manquent.
function session:planMap()
	self.plan = {}
	if not antidote.isMap(self.owner.currentMapID) then return end
	local cfg = self.options
	local ok, list, gone = pcall(antidote.wakingBodies, self.owner.currentWorldObj)
	if not ok then
		dlog('corps de la carte illisibles : ' .. tostring(list))
		return
	end
	local want = cfg.mapBodiesMin + math.floor((cfg.mapBodiesMax - cfg.mapBodiesMin + 1) * self.rng())
	want = math.min(math.min(want, cfg.mapBodiesMax) - gone, #list)
	for i = 1, want do
		local first, last = math.floor((i - 1) * #list / want) + 1, math.floor(i * #list / want)
		local object = list[math.min(last, first + math.floor((last - first + 1) * self.rng()))]
		local x, y = object:getCenter()
		self.plan[i] = { object = object, x = x, y = y }
	end
	dlog(#self.plan .. ' corps de la carte se relèveront, parmi ' .. #list
		.. ' possibles (' .. gone .. ' déjà relevés)')
end

--- Remplace un corps du décor par un zombie couché au même endroit, prêt à se
-- relever. Le décor part en dernier : jamais les deux, jamais aucun.
function session:stir(spot)
	local owner, object = self.owner, spot.object
	-- Un goon se dessine tourné de viewAngle + 90° (getAngleRotation, goon.lua:5079).
	local angle = math.deg(tonumber(object.angle) or 0) - 90
	local z = owner:spawnZombieAt('normal', spot.x, spot.y, { dormant = true, angle = angle })
	if not z then return false end
	local npc = z.actor
	if tostring(object.quad):find('^ds_soldier_') then -- un soldat se relève en soldat
		npc.__dsSoldier = true
		zombie_types.applyVisual(npc, 'normal')
	end
	removeFrom(owner.zombies, z)
	if owner.horde then owner.horde:forget(npc) end
	local ok, err = pcall(function()
		npc:knockUnconscious()
		if not isDown(npc) then error('toujours debout') end
		npc:setViewAngle(angle)
		npc:adjustLyingAnimation() -- couché tout de suite, sans l'image de la chute
		object:remove()
	end)
	if not ok then
		dlog('corps de la carte abandonné : ' .. tostring(err))
		pcall(npc.remove, npc)
		return false
	end
	-- Ennemi de la carte : hors vague, hors plafond de la horde, jamais de butin.
	z.converted, z.counted, z.ambient, z.group = true, true, nil, nil
	self:lay(z, self.options.warning)
	dlog('un corps de la carte tressaille')
	return true
end

--- Le joueur vient-il fouiller un des corps choisis ? Quatre distances par image.
function session:watchMap(player)
	if not self.plan then self:planMap() end
	if #self.plan == 0 then return end
	local px, py = self.owner:getPlayerPos()
	if not px then return end
	for i = #self.plan, 1, -1 do
		local spot = self.plan[i]
		if spot.object._isValid == false then
			table.remove(self.plan, i)
		elseif global_mode.distanceInRange(px, py, spot.x, spot.y, 0, self.options.mapRange)
			and self.owner:playerSeesPoint(player, px, py, spot) then
			table.remove(self.plan, i)
			self:stir(spot)
		end
	end
end

--- @param dt secondes de jeu, 0 en pause
function session:update(dt, player)
	local zombies = self.owner.zombies
	for i = #zombies, 1, -1 do
		local z = zombies[i]
		local npc = z.actor
		if npc then
			if not npc.__dsRising then wrap(npc) end
			if z.saved then self:adopt(z) end
		end
	end
	for i = #self.bodies, 1, -1 do
		local body = self.bodies[i]
		if not self:advance(body, dt) then
			table.remove(self.bodies, i)
			self.byActor[body.npc] = nil
		end
	end
	if dt > 0 and player then self:watchMap(player) end
end

--- @return l'élément le plus proche du joueur, sa distance au carré
local function nearest(self, list, positionOf)
	local px, py = self.owner:getPlayerPos()
	local best, bestDistance = nil, math.huge
	for _, item in ipairs(list) do
		local x, y = positionOf(item)
		local distance = x and px and (x - px) ^ 2 + (y - py) ^ 2 or math.huge
		if distance < bestDistance then best, bestDistance = item, distance end
	end
	return best, bestDistance
end

--- Banc d'essai : provoque un relèvement près du joueur, signes compris. D'abord
-- le corps au sol le plus proche ; sinon, du plus proche des deux, un corps choisi
-- de la carte ou un zombie debout, qui tombe. @return 'corps', 'carte', 'zombie' ou nil
function session:forceNearest()
	local body = nearest(self, self.bodies, function(b) return b.npc:getCenter() end)
	if body then
		body.left = math.min(body.left, self.options.warning)
		return 'corps'
	end
	local spot, spotDistance = nearest(self, self.plan or {}, function(s) return s.x, s.y end)
	local z, distance = nearest(self, self.owner.zombies, function(entry)
		if entry.counted or NEVER[entry.category] or not entry.actor.__dsRising then return nil end
		return entry.actor:getCenter()
	end)
	if spot and spotDistance <= distance then
		removeFrom(self.plan, spot)
		return self:stir(spot) and 'carte' or nil
	end
	if not z then return nil end
	self.forced = z.actor
	z.actor:knockUnconscious(getPlayerActor and getPlayerActor() or nil)
	self.forced = nil
	body = self.byActor[z.actor]
	if not body then return nil end
	body.left = self.options.warning
	return 'zombie'
end

--- Fin. @param finish true : mutator décoché ou panne, la partie continue. Les
-- corps meurent pour de bon au lieu de rester assommés. Sinon le monde s'en va :
-- on ne touche à rien.
function session:stop(finish)
	if current == self then current = nil end
	for _, body in ipairs(self.bodies) do
		settleDown(body)
		body.z.fallen = nil
		if finish and not isGone(body.npc) then
			if body.fresh then -- pas encore compté : finishKnockedOut l'achève et le compte
				body.npc:setHealth(self.options.bodyHealth)
			else
				pcall(body.npc.die, body.npc, nil, nil, true)
			end
		end
	end
	self.bodies, self.byActor, self.plan = {}, {}, {}
end

return rising
