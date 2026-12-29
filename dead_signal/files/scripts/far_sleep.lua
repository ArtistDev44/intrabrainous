-- DEAD SIGNAL — infectés endormis de la carte ANTIDOTE : les lointains et les hordes en réserve.
-- La règle des lointains vaut aussi pour les missions de campagne (deux fois plus d'infectés).
--
-- 1. LES LOINTAINS. La carte pose près de 600 infectés. Ceux qui sont loin du
--    joueur dorment, marqués z.away (scripts/near_zombies.lua : les boucles de chaque
--    image les sautent) ; ils se remettent aux aguets bien avant
--    qu'il puisse les voir, au plus far.awakeMax à la fois, les plus proches
--    d'abord (config.horde.far). Avec ou sans Vagues ; jamais sur une autre carte.
-- 2. LES RÉSERVES. Une horde qui n'arrive que plus tard dans l'histoire est posée
--    d'avance dans une salle close, sourde et immobile. Une fois la scène de
--    départ passée, elle est déplacée à ses places, endormie, tant que le joueur
--    en est loin ; ensuite elle suit la règle 1.
--
-- INTERFACE
--   Carte : dans un module de tools/map_antidote/antidote/, une ligne suffit :
--       reserve("ds_antidote", (200, 180, 9), ["normal"] * 6 + ["tank"])
--     soit la scène du jeu qui la libère, (x, y, rayon) en cases où l'attendre, et
--     ses classes. outils.py choisit des places libres, atteignables et sans mur
--     entre elles ; audit.py les vérifie. Rien à écrire en Lua.
--   Données : antidote_data.lua, reserves = { { after = scène, room = { x0, y0, x1, y1 },
--     spots = { [identifiant] = { x, y } } } }, tout en px.
--   Jeu : far_sleep.update, appelé par controller:updateHorde. z.held est vrai tant
--     que l'infecté est en réserve.
--
-- SAUVEGARDES. Rien n'y est ajouté : est en réserve qui se trouve encore dans la
-- salle close, et le jeu retient lui-même les positions et les scènes passées.
--
-- Fonctions du jeu : actor:setStartPos (actor.lua:732) pose le corps et le poste où
-- il revient une fois calmé ; cutscene:hasPlayedCutsceneID (cutscene.lua:911).
local config = require('scripts/config')
local antidote = require('scripts/antidote')
local horde_ai = require('scripts/horde_ai')
local floors = require('scripts/floors')
local campaign = require('scripts/campaign')
local antidote_alert = require('scripts/antidote_alert')
local near_zombies = require('scripts/near_zombies')

local far_sleep = {}

--- Plafond rempli par la chasse : ces quelques plus proches, sous les yeux du joueur, restent
--- quand même aux aguets (un endormi ne voit rien : il semblait figé). Le dépassement est borné.
far_sleep.NEAR, far_sleep.NEAR_MIN = 300, 8

local function distance(x, y, px, py) return math.sqrt((x - px) ^ 2 + (y - py) ^ 2) end

--- Réserve de cet infecté, cherchée une seule fois. @return réserve, place ; ou faux
local function reserveOf(z, mapID)
	if z.reserve == nil then
		z.reserve = false
		local id = antidote.idOf(z.actor)
		for _, reserve in ipairs(antidote.reserves(mapID)) do
			if reserve.spots[id] then z.reserve, z.spot = reserve, reserve.spots[id] end
		end
	end
	return z.reserve, z.spot
end

--- Encore dans la salle close ? Libère ceux dont la scène est passée, loin du joueur.
local function held(owner, z, x, y, px, py, wake)
	local reserve, spot = reserveOf(z, owner.currentMapID)
	if not reserve then return false end
	local room = reserve.room
	if x < room[1] or y < room[2] or x > room[3] or y > room[4] then return false end
	-- Selon la difficulté, une partie de la horde ne sort jamais.
	if not cutscene:hasPlayedCutsceneID(reserve.after)
		or not antidote_alert.releases(owner, antidote.idOf(z.actor))
		or distance(spot[1], spot[2], px, py) <= wake then return true end
	z.actor:setStartPos(spot[1], spot[2])
	horde_ai.glueSetDest(z.actor, spot[1], spot[2])
	return false
end

--- Endort et réveille, toutes les far.interval secondes. (px, py) : le joueur.
function far_sleep.update(owner, dt, px, py)
	local story = antidote.isMap(owner.currentMapID) -- réserves et étages : elle seule
	if not (story or campaign.isMission(owner.currentMapID)) then return end
	owner.farWait = (owner.farWait or 0) - dt
	if owner.farWait > 0 then return end
	local far, now = config.horde.far, owner.gameTime or 0
	owner.farWait = far.interval
	local left, near, here = far.awakeMax, {}, story and floors.of(px, py)
	local function rest(z)
		if now >= (z.stirred or 0) then horde_ai.glueRest(z.actor) end
	end
	for _, z in ipairs(owner.zombies) do
		z.away = nil
		if z.besieger then
			z.held = true -- assiégeant du centre de sécurité : armory_siege.lua le mène
		elseif z.converted and z.senses and z.actor then
			local x, y = horde_ai.canonicalPlayerPos(z.actor)
			if x then
				-- À un autre étage du bunker : sourd et endormi, si proche soit-il sur la grille.
				z.held = story and (held(owner, z, x, y, px, py, far.wake) or floors.of(x, y) ~= here) or false
				local gap = distance(x, y, px, py)
				z.away = gap > far.sleep and not z.boss
				if z.held or gap > (z.actor.__dsDormant and far.wake or far.sleep) then
					rest(z)
				else
					near[#near + 1] = { z = z, gap = gap }
				end
			end
		elseif not owner:isDormantZombie(z) then
			left = left - 1 -- en chasse
		end
	end
	owner.farX, owner.farY, owner.nearList = px, py, nil
	table.sort(near, function(a, b) return a.gap < b.gap end)
	for i, entry in ipairs(near) do
		if i > math.max(left, entry.gap <= far_sleep.NEAR and far_sleep.NEAR_MIN or 0) then
			rest(entry.z)
		elseif entry.z.actor.__dsDormant then
			horde_ai.glueAttend(entry.z.actor)
		end
	end
end

--- Un bruit de sa zone atteint cet endormi. @return faux s'il reste sourd
function far_sleep.stir(owner, z)
	if z.held then return false end
	z.stirred = (owner.gameTime or 0) + config.horde.far.stirred
	horde_ai.glueAttend(z.actor)
	return true
end

--- Panne : tout le monde de nouveau aux aguets, personne ne reste figé.
function far_sleep.stop(owner)
	near_zombies.forget(owner)
	for _, z in ipairs(owner.zombies) do
		if z.senses and z.actor and z.actor.__dsDormant then horde_ai.glueAttend(z.actor) end
	end
end

return far_sleep
