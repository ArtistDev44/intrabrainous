-- DEAD SIGNAL — achever au pied un zombie à terre (exécution).
--
-- COMME DANS LE JEU sur un ennemi assommé : tout près d'un zombie effondré
-- (scripts/downed.lua), l'interaction du jeu propose « Achever » avec sa touche, dans son
-- propre cadre ; le joueur se penche et l'écrase du pied. Il meurt sans munition, de sa mort
-- normale (score, butin, vague), et ne se relève plus.
-- La touche du corps à corps n'est pas concernée : elle donne le coup de crosse du jeu, qui
-- blesse le zombie à terre (downed.lua, meleeHits).
--
-- L'option est celle du goon (actors/goon.lua : interactionList) ; scripts/pace.lua l'aiguille
-- ici quand le zombie est à terre. Un faux mort qui n'a pas bougé ne propose rien ; pendant le
-- QTE (scripts/shove.lua) et la morsure non plus. Réglages : config.downed.stomp.
--
-- DEUX RÈGLES DU JEU faisaient disparaître la touche, et l'exécution avec elle (vérifié sur son
-- code) ; elles sont écrites pour des assommés inoffensifs, pas pour un zombie qui va se relever :
--   - viser un corps le retire des interactions (weapon:getCanInteractAimObject, lu par
--     objectSelector:update). Or c'est ce qu'on fait en approchant : viser n'empêche plus ;
--   - un corps passe après tout ce qui se ramasse (entity.INTERACT_PRIORITIES : lui 0, une carte
--     20, des munitions 30). À terre et vivant, il passe devant ; mort, il reprend sa place.
local stomp = {}

stomp.PRIORITY = 50 -- au-dessus du plus haut rang du jeu (VHIGH, 40)

local config = require('scripts/config')
local log = require('scripts/log')
local downed = require('scripts/downed')
local shove = require('scripts/shove')
local bite = require('scripts/bite')

local owned
local offered = setmetatable({}, { __mode = 'k' }) -- [npc] = vrai : le jeu peut le proposer
local ranks = setmetatable({}, { __mode = 'k' })   -- [npc] = son rang d'avant, à lui rendre
local finishing      -- le zombie que le geste du jeu achève

local function cfg() return config.downed.stomp end
local function dlog(msg) log.write('[achever] ' .. tostring(msg)) end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function safely(what, fn)
	local ok, err = pcall(fn)
	if not ok then dlog(what .. ' : ' .. tostring(err)) end
	return ok
end

local function playerNow()
	local ok, p = pcall(function() return getPlayerActor() end)
	return ok and p or nil
end

local function enabled()
	local c = cfg()
	return c and c.enabled and config.downed.enabled and owned ~= nil and owned.mode and true or false
end

--- À terre, vivant, et qui ne fait plus semblant ?
local function open(npc)
	return downed.isDown(npc) and not downed.isFeigning(npc) and not npc.carried
end

--- Le jeu peut-il proposer « Achever » sur ce zombie à terre ? (pace.lua, à chaque examen)
function stomp.offers(npc, player)
	return enabled() and open(npc) and player ~= nil and not owned.playerDead and finishing == nil
		and not shove.getState() and not bite.getState() and bite.free(owned, player) and true or false
end

-- --- Le coup ------------------------------------------------------------------

local function impact(npc)
	downed.splash(npc, cfg().splats)
	safely('son', function()
		local x, y = npc:getCenter()
		require('scripts/audio_director').play(cfg().sound, x, y, nil, cfg().volume)
	end)
	safely('secousse', function() require('scripts/feedback').jolt(cfg().shake, cfg().shakeTime) end)
end

--- Le geste « Achever » du jeu (player_finishing_enemy_off) : le joueur se penche 0,8 s sur
-- le corps, puis le jeu le tue. @return false s'il n'a pas pris
local function gesture(npc, player)
	if type(player.finishOffEnemy) ~= 'function' or not downed.hold(npc, player) then return false end
	safely('geste', function() player:finishOffEnemy(npc) end)
	local state = player.state
	if type(state) == 'table' and state.id == 'player_finishing_enemy_off' and state.target == npc then
		return true
	end
	downed.letGo(npc)
	return false
end

--- L'option est choisie : par le geste du jeu ; à défaut, un coup fatal ordinaire. La mort est
-- dans les deux cas la mort normale du jeu et du mod. @return true s'il est achevé
function stomp.execute(npc, player)
	player = player or playerNow()
	if not stomp.offers(npc, player) then return false end -- il a pu se relever entre-temps
	npc.__dsStomped = not cfg().rises or nil -- « Morts qui se relèvent » : pas celui-là
	if gesture(npc, player) then
		finishing = npc
		return true
	end
	impact(npc)
	npc.__dsSureKill = true                  -- ni délai de grâce, ni second coup (downed.lua)
	npc.health = 1
	safely('coup', function() npc:takeDamage(100, actor.DAMAGE_TYPE.MELEE, player, nil) end)
	npc.__dsSureKill = nil
	-- le jeu a refusé le coup : la mort quand même
	if downed.isDown(npc) then safely('mort', function() npc:die(player, nil, true) end) end
	return true
end

-- --- Cycle de vie -------------------------------------------------------------

--- À terre et vivant, il passe devant ce qui traîne à côté de lui ; sinon, son rang d'avant.
local function putFirst(npc, on)
	if on then
		ranks[npc] = ranks[npc] or { value = rawget(npc, 'interactPriority') }
		npc.interactPriority = stomp.PRIORITY
	elseif ranks[npc] then
		npc.interactPriority = ranks[npc].value
		ranks[npc] = nil
	end
end

--- Un zombie couché que le jeu sait achever : à terre, ou assommé (scripts/rising.lua).
local function finishable(obj)
	if type(obj) ~= 'table' or obj.dead then return false end
	return obj.__dsDown ~= nil or (obj.unconscious == true and rawget(obj, '__dsNoCarry') == true)
end

--- Viser un zombie couché ne retire plus sa touche.
local function keepWhileAiming(player)
	if not player or rawget(player, '__dsAimFinish') then return end
	local original = player.getCanInteractAimObject
	if type(original) ~= 'function' then return end
	player.__dsAimFinish = true
	player.getCanInteractAimObject = function(self, obj, ...)
		if enabled() and finishable(obj) then return true end
		return original(self, obj, ...)
	end
end

--- Range ce corps parmi ce avec quoi le jeu laisse interagir, ou l'en retire.
local function offer(npc, on)
	if (offered[npc] or false) == on then return end
	offered[npc] = on or nil
	putFirst(npc, on)
	-- mort ou assommé : le jeu a déjà réglé son corps
	if not on and (npc.dead or npc.IN_DEATH_QUEUE or npc.unconscious == true or npc._isValid == false) then
		return
	end
	try(npc, 'updateBodyInteractionState', on)
end

local function step(owner)
	owned = owner
	if not enabled() then return stomp.reset() end
	local player = playerNow()
	keepWhileAiming(player)
	if finishing then
		if finishing.dead or finishing.IN_DEATH_QUEUE then
			impact(finishing) -- le coup porte à la fin du geste
			finishing = nil
		elseif not (player and player.state and player.state.target == finishing) then
			finishing.__dsStomped = nil -- geste interrompu
			finishing = nil
		end
	end
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		if npc and npc.__dsDown and open(npc) then offer(npc, true) end
	end
	for npc in pairs(offered) do
		if not open(npc) then offer(npc, false) end -- relevé, mort ou emporté
	end
end

--- Une image de jeu, après downed.update.
function stomp.update(owner)
	local ok, err = pcall(step, owner)
	if not ok then dlog('erreur : ' .. tostring(err)) end
end

--- Partie démontée : plus rien à proposer.
function stomp.reset()
	for npc in pairs(offered) do offer(npc, false) end
	offered = setmetatable({}, { __mode = 'k' })
	owned, finishing = nil, nil
end

return stomp
