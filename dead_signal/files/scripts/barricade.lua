-- DEAD SIGNAL — portes qui résistent et barricades (mode zombie).
--
-- Un zombie n'ouvre JAMAIS une porte avec la mécanique du jeu, quel que soit son état.
-- Missions de campagne : au repos, ils n'en frappent aucune (ctx.stayOut).
-- Hors mission, et dès qu'il va vers quelque chose (soupçon, fouille, chasse), il la frappe,
-- et reste dessus tant que dure son doute, même si le jeu a fini son chemin.
-- Porte sécurisée (verrou, clé, carte, coulissante, garage, blindée) : elle finit par céder
-- aussi, d'autant plus lentement qu'elle est sûre (cfg.security multiplie résistance et délai).
-- Seules les fausses portes (hors service), les ascenseurs et la planque ne s'ouvrent pas.
-- Une porte fermée retient les zombies en chasse : ils la frappent avec les bras
-- jusqu'à ce qu'elle cède. Le joueur peut y clouer des planches, en nombre limité.
-- Tant qu'il l'attaque, il reste tourné vers elle (npc.__dsDoorAim).
-- À plusieurs, chaque coup porte plus fort (crowdBonus, plafonné à crowdMax).
-- Entre forcer et contourner, il tranche et s'y tient (state.detours) : la porte écartée n'est
-- reprise que si elle devient nettement moins chère (stick) ou si plus rien d'autre ne passe.
--
-- Porte qui ne peut pas s'ouvrir pour lui (battant ouvert en travers, porte fermée qui s'ouvre
-- de son côté, enfoncement sans effet) : elle est brisée puis franchie (scripts/door_breach.lua).
-- Aucune n'est incassable (scripts/open_doors.lua), sauf dans ANTIDOTE et SOURDINE (ctx.sealed),
-- dont les verrous font le trajet.
-- Campagne et scénarios (ctx.story) : les portes des cinématiques, nommées ou à dialogue s'ouvrent
-- mais ne sont pas détruites, le jeu les cherche.
--
-- API réelle, prouvée par désassemblage (_reference/api_dump/game/) :
--   Rencontre : goon.usePath (actors/goon.lua:5758) demande chaque porte à
--     scanForDoorInPath (5962). Porte rendue : tâche interact_door, donc ouverture
--     et chemin effacé. nil : le zombie garde son chemin et bute sur la porte, qui
--     est un corps statique. Retenir un zombie = rendre nil. Rien n'est figé, aucune
--     tâche n'est posée : module coupé, le comportement du jeu revient tout seul.
--     Contact : toucher le battant l'ouvre aussi, sans scanForDoorInPath. Toutes les voies
--     (usePath et les objectCollisionHandlers des états) demandent shouldInitDoorTask
--     (goon.lua:5738) : toujours faux pour un zombie.
--   Regard : goon.update tourne viewAngle vers targetViewAng, posé par setTargetViewAngle
--     (chemin, déplacement, tâches, Override) ou setViewAngle. Les deux sont enveloppés.
--   Coup : actor.performMelee (actor.lua:1621), après canPerformMelee et canMelee,
--     comme contre le joueur. La porte est MELEE_HITABLE et sans onHitMelee
--     (entity.lua:309) : le jeu joue l'impact, ce module compte les points.
--   Céder : goon.bashDoor (goon.lua:1725) -> door:interactDoorBash (door.lua:1870).
--     Au premier et au deuxième enfoncement la porte pend ouverte, au troisième elle
--     est détruite (bashLogic, 1178). bash_door_task n'est pas utilisée : elle
--     replace le zombie par setPos (adjustActorPosition, bash_door_task.lua:76).
--   Verrou : un battant verrouillé est un obstacle du pathfinding (door.setLocked :537 ->
--     addObstacle). Aucun chemin ne le traverse : usePath ne le demande pas et le zombie
--     s'arrête devant, ou avant. Il est alors envoyé contre le panneau (z.doorGoal, lu
--     par controller.reassertDirectChase) et frappe sans chemin.
--   Géométrie : door.x, door.y = milieu du panneau ; body:getAngle() = son sens
--     (setPivot, door.lua:897) ; width = 48.
--   Joueur : objectSelector.doorController.currentDoor (door_controller.lua:198) =
--     porte à portée, nil s'il ne peut pas interagir. Ouvrir et enfoncer sont sur
--     COMMANDS.CLIMB ; COMMANDS.INTERACT (key_binds.lua:252, manette comprise) passe
--     par objectSelector:attemptInteract, qui rend false s'il n'y a rien à prendre :
--     c'est là que se pose une planche.
--   Aide : gui.create('HUDKeyPrompt'), comme door_controller.setupUI.
--   Sauvegarde : rien n'est écrit sur la porte. Une partie rechargée repart avec
--     des portes neuves, sans planche.
local log = require('scripts/log')
local view_cull = require('scripts/view_cull')
local world_layer = require('scripts/world_layer')
local horde_ai = require('scripts/horde_ai')
local door_breach = require('scripts/door_breach')
local door_route = require('scripts/door_route')
local near_zombies = require('scripts/near_zombies')

local barricade = {}

barricade.DEFAULTS = {
	enabled = true,
	doorPoints = 120,      -- résistance d'une porte intacte
	maxBlows = 3,          -- coups au plus pour ouvrir une porte (les planches en plus)
	blows = { tank = 1 },  -- coups par classe, quand c'est moins
	-- résistance et délai maximal, multipliés selon la sécurité de la porte
	security = { sliding = 2, locked = 2.5, keycard = 3.5, garage = 4, reinforced = 5 },
	bashedFactor = 0.6,    -- reste après chaque enfoncement
	damage = { normal = 10, sprinter = 4, tank = 60, spitter = 8, exploder = 8,
		screamer = 0 },    -- 0 = ne frappe jamais
	defaultDamage = 10,    -- classe inconnue
	strikeInterval = 0.6,  -- s minimum entre deux coups comptés d'un même zombie
	reach = 38,            -- px du centre du zombie au panneau
	crowdRadius = 90,      -- px : ceux qui attendent derrière ne sont pas bloqués
	crowdBonus = 0.25,     -- dégâts de chaque coup en plus par autre assaillant...
	crowdMax = 2,          -- ...jusqu'à ce multiplicateur (atteint à cinq)
	memory = 2.5,          -- s sans revoir la porte avant de quitter l'assaut
	noStrikeMax = 5,       -- s sans aucun coup : un coup d'épaule, ou l'assaut est abandonné
	loneStrike = 1.6,      -- s entre deux coups d'épaule de qui ne frappe pas, seul (hurleur)
	loneDamage = 4,        -- qui ne frappe pas (hurleur), seul devant une porte sans planche
	maxHold = 40,          -- s : au-delà la porte cède (relance de vague : 45 s)
	releaseTime = 10,      -- s laissées au comportement du jeu
	seekRange = 220,       -- px : porte verrouillée qu'un chasseur arrêté va frapper
	seekStill = 1,         -- s sur place avant d'y aller
	doubtStill = 2,        -- idem pour un zombie calme (le temps que le jeu cherche un chemin)
	heardMemory = 30,      -- s : au-delà, un bruit entendu n'est plus une destination
	seekTimeout = 8,       -- s pour l'atteindre, sinon il reprend sa chasse
	detourStuck = 1.2,     -- s sans avancer sur un détour, une porte fermée contre lui : il la force
	stubborn = 12,         -- s pendant lesquelles, ensuite, plus aucun détour ne l'en éloigne
	seekStray = 3,         -- s à marcher sans se rapprocher de sa cible : idem, il cherche la porte
	burstDamage = 20,      -- à qui est contre la porte quand elle cède (jeu : 80 / 100)
	-- Porte à briser
	chargeWindup = 0.35,   -- s d'élan en plus avant un coup d'épaule
	chargeEvery = 3,       -- un coup sur trois est un coup d'épaule (le tank : tous)
	stumble = 1.1,         -- s à s'engouffrer en titubant
	stumbleDepth = 44,     -- px visés au-delà de l'embrasure
	-- Choix de la porte et persévérance (scripts/door_route.lua)
	rethink = 1.2,         -- s entre deux calculs de chemin d'un même zombie
	routesPerTick = 2,     -- calculs au plus par dixième de seconde
	walkSpeed = 60,        -- px/s : convertit le temps de casse en distance
	stick = 0.75,          -- la porte entamée compte pour ce prix : pas d'hésitation
	-- ...et la porte contournée pour 1 / stick
	breakVolume = 0.5,     -- volume du son « door_break » du jeu (1 = plein)
	lostDoubt = 4,         -- s sans plus rien chercher : un zombie qui doutait s'en va
	-- Planches
	plankPoints = 80,
	maxPerDoor = 3,
	startPlanks = 4,
	planksPerWave = 2,     -- à partir de la vague 2
	killsPerPlank = 6,     -- sans vagues seulement
	maxPlanks = 8,
	plankDelay = 0.7,      -- s entre deux planches
}
barricade.BASE_PRIORITY = 1000000
barricade.DEPTH = require('scripts/world_layer').DOOR -- sur la porte (30), sous les torses (45,4)
barricade.GHOST_OFFSET = 5.6     -- sur le noir : trace pâle, pour retrouver ses barricades
barricade.GHOST_RANGE, barricade.GHOST_ALPHA = 320, 0.22
-- La largeur d'une porte : rien ne dépasse du cadre.
barricade.PLANK_LENGTH, barricade.PLANK_WIDTH = 48, 7
barricade.PLANK_DEPTH = 9 -- px entre le milieu du panneau et les planches
-- { angle en radians, décalage du centre } de chaque planche : clouées à la main, à peine de travers.
barricade.LAYOUT = { { 0.04, -5 }, { -0.05, 5 }, { 0.02, 0 } }
barricade.PLANK_QUADS = 3        -- ds_plank_1..3 (textures/world/ds_planks, lue par world_art)
-- Aide : mêmes unités que door_controller.setupUI, qui pose « Ouvrir » à (-12, 16).
barricade.PROMPT_X, barricade.PROMPT_Y, barricade.PROMPT_GAP = -12, 16, 3

-- MODENV n'a pas de _G (steam_envinit.lua) : chaque global du jeu est nommé ici.
local GLOBALS = {
	objectSelector = function() return objectSelector end,
	gui = function() return gui end,
	keyBinding = function() return keyBinding end,
	playerActor = function() return playerActor end,
	game = function() return game end,
	cutscene = function() return cutscene end,
	priorityRenderer = function() return priorityRenderer end,
	camera = function() return camera end,
	sound = function() return sound end,
	love = function() return love end,
	quadLoader = function() return quadLoader end,
	_S = function() return _S end,
}

local function finite(v)
	return type(v) == 'number' and v == v and v > -math.huge and v < math.huge
end

local function merge(target, source)
	for k, v in pairs(source or {}) do target[k] = v end
	return target
end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function centerOf(object)
	local x, y = try(object, 'getCenter')
	if not (finite(x) and finite(y)) then x, y = try(object, 'getPos') end
	if finite(x) and finite(y) then return x, y end
	return nil, nil
end

--- Demande-t-elle encore sa clé ? Plus quand sa serrure est brisée, ou neutralisée par open_doors.
local function needsKey(door)
	return door.key ~= nil and door.key ~= '' and not door.lockBroken
end

--- Porte ordinaire : ni à carte, coulissante, de garage ou scellée (autres
-- classes), ni verrouillée, à clé, indestructible ou liée à un dialogue.
-- Les cartes notent « pas de clé » par key = '' (une porte du jeu sur cinq,
-- toutes celles d'ANTIDOTE) : en Lua, ce texte vide est vrai.
function barricade.isEligible(door)
	return type(door) == 'table' and door.class == 'door' and door.body ~= nil
		and not (door.locked or needsKey(door) or door.interactDialogue or door.unbreakable)
		and try(door, 'isValid') ~= false
end

--- Fermée et au repos : personne ne l'ouvre, ne la ferme ou ne l'enfonce.
function barricade.isShut(door)
	return not (door.opened or door.moving or door.bashing or door.bashPrepare or door.inUse)
end

--- Verrouillée, ou à carte (un zombie n'en a pas : keycard_door.interactDoor ne fait rien),
-- et fermée : le jeu ne l'ouvre pas pour eux, ils la défoncent.
function barricade.isLockedShut(door)
	return type(door) == 'table' and door.body ~= nil
		and (door.class == 'keycard_door' or door.class == 'door_garage'
			or (door.class == 'door' or door.class == 'door_sliding') and door.locked == true)
		and barricade.isShut(door) and try(door, 'isValid') ~= false
end

local SWINGING = { door = true, keycard_door = true }
-- toutes les classes que lisent isLockedShut, mayBlock et security
local DOOR_CLASSES = { door = true, door_sliding = true, keycard_door = true, door_garage = true }

--- Battant qui tourne, ouvert ou fermé, que rien ne manœuvre en ce moment.
local function mayBlock(door)
	return type(door) == 'table' and SWINGING[door.class] == true and door.body ~= nil
		and not (door.moving or door.bashing) and try(door, 'isValid') ~= false
end

--- Sécurité d'une porte : 1 = ordinaire, plus = plus longue à défoncer, nil = ne s'ouvre pas
-- (fausse porte, ascenseur, planque).
function barricade.security(cfg, door)
	if type(door) ~= 'table' or door.body == nil then return nil end
	local levels = cfg.security or barricade.DEFAULTS.security
	local class, factor = door.class, nil
	if class == 'door' then factor = 1
	elseif class == 'door_sliding' then factor = levels.sliding
	elseif class == 'keycard_door' then factor = levels.keycard
	elseif class == 'door_garage' then factor = levels.garage
	else return nil end
	if door.locked or needsKey(door) or door.interactDialogue then
		factor = math.max(factor, levels.locked)
	end
	if door.unbreakable then factor = math.max(factor, levels.reinforced) end
	return factor
end

--- Fermée et plus solide qu'une porte ordinaire : le jeu ne l'ouvre pas pour eux.
function barricade.isSecured(door)
	local factor = barricade.security(barricade.DEFAULTS, door)
	return factor ~= nil and (factor > 1 or barricade.isLockedShut(door))
		and barricade.isShut(door) and try(door, 'isValid') ~= false
end

--- De quel côté du panneau (prolongé) est ce point : 1 ou -1.
function barricade.side(door, x, y)
	local angle, mx, my = door.body:getAngle(), door_breach.middle(door)
	return (x - mx) * -math.sin(angle) + (y - my) * math.cos(angle) >= 0 and 1 or -1
end

--- Distance d'un point au panneau, et point le plus proche.
function barricade.distanceTo(door, x, y)
	local angle, half = door.body:getAngle(), (door.width or 48) / 2
	local ux, uy = math.cos(angle), math.sin(angle)
	local mx, my = door_breach.middle(door)
	local along = (x - mx) * ux + (y - my) * uy
	along = math.max(-half, math.min(half, along))
	local nx, ny = mx + ux * along, my + uy * along
	return math.sqrt((x - nx) ^ 2 + (y - ny) ^ 2), nx, ny
end

--- Décalage des planches en travers du panneau, côté (x, y) : là où se tient celui qui cloue.
-- Le centre du corps physique donne la place réelle du panneau par rapport à door.x, door.y.
function barricade.plankOffset(door, x, y)
	local angle = door.body:getAngle()
	local nx, ny = -math.sin(angle), math.cos(angle)
	local cx, cy = try(door.body, 'getWorldCenter')
	local panel = 0
	if finite(cx) and finite(cy) then panel = (cx - door.x) * nx + (cy - door.y) * ny end
	local side = (x - door.x) * nx + (y - door.y) * ny >= panel and 1 or -1
	return panel + side * barricade.PLANK_DEPTH
end

--- Résistance d'une porte sans planche, selon ses enfoncements passés.
function barricade.doorPoints(cfg, door)
	return cfg.doorPoints * cfg.bashedFactor ^ math.max(0, tonumber(door.bashes) or 0)
		* (barricade.security(cfg, door) or 1)
end

function barricade.new(cfg, deps)
	cfg = merge(merge({}, barricade.DEFAULTS), cfg)
	deps = merge({ promptText = function(nailed, max, left)
		return string.format('%d/%d (%d)', nailed, max, left)
	end }, deps)
	local state, api = nil, {}

	local function fresh()
		return {
			active = false, failed = false, lastError = nil, time = 0, unattended = 0,
			members = {},     -- [acteur] = entrée du contrôleur, relu deux fois par seconde
			records = {},     -- [porte] = état ; garde l'usure jusqu'à la fin de la partie
			live = {},        -- portes assaillies ou barricadées, seules suivies à chaque image
			planks = cfg.startPlanks, kills = 0, wave = nil, nextPlank = 0, attachIn = 0,
			seekIn = 0, seekers = {}, -- [acteur] = arrêt constaté, ou porte visée
			aimed = {},       -- [acteur] tourné vers la porte qu'il attaque
			lurching = {},    -- [entrée] qui s'engouffre dans une porte brisée
			routes = setmetatable({}, { __mode = 'k' }), -- [acteur] = dernier chemin calculé
			routeSlot = 0, routeCount = 0,
			detours = setmetatable({}, { __mode = 'k' }), -- [entrée] engagée sur un détour
			stuck = setmetatable({}, { __mode = 'k' }), -- [npc] { door =, till = } : détour impossible
			breaches = 0,
			strikes = 0, bursts = 0, releases = 0,
		}
	end
	state = fresh()

	local function note(msg) pcall(deps.log or log.write, 'barricade : ' .. tostring(msg)) end

	local function report(msg)
		if msg == state.lastError then return end
		state.lastError = msg
		note(msg)
	end

	local function notify(name, ...)
		if type(deps[name]) ~= 'function' then return end
		local ok, err = pcall(deps[name], ...)
		if not ok then report(name .. ' a échoué : ' .. tostring(err)) end
	end

	local function global(name)
		if deps[name] ~= nil then return deps[name] end
		return GLOBALS[name]()
	end

	local function doorSound(name, door, npc)
		local ok, err = pcall(function()
			-- 5e argument : facteur de volume (voir scripts/audio_director.lua)
			global('sound'):playWorld(name, npc, door.x, door.y,
				name == 'door_break' and cfg.breakVolume or nil)
		end)
		if not ok then report('son ' .. name .. ' : ' .. tostring(err)) end
	end

	-- -----------------------------------------------------------------------
	-- Portes
	-- -----------------------------------------------------------------------

	local function recordOf(door)
		local record = state.records[door]
		if not record then
			record = { door = door, points = barricade.doorPoints(cfg, door), planks = {},
				security = barricade.security(cfg, door) or 1,
				attackers = {}, assault = 0, quiet = 0, idle = 0 }
			state.records[door] = record
		end
		if not record.live then
			record.live = true
			state.live[#state.live + 1] = record
		end
		return record
	end

	local function addPlanks(count)
		local before = state.planks
		state.planks = math.max(0, math.min(cfg.maxPlanks, before + count))
		return state.planks - before
	end

	--- La porte n'est plus fermée : les planches du joueur qui l'ouvre lui
	-- reviennent, les autres sont perdues.
	local function dropPlanks(record)
		local door, count = record.door, #record.planks
		if count == 0 then return end
		record.planks = {}
		if door.openerPlayer and not door.bashing and try(door, 'isValid') ~= false then
			local got = addPlanks(count)
			if got > 0 then notify('onPlanks', got, state.planks) end
		else
			doorSound('door_break', door)
		end
	end

	--- Plus d'assaillant sur cette entrée : son but et son regard lui sont rendus.
	local function drop(record, npc)
		local entry = record.attackers[npc]
		if not entry then return end
		record.attackers[npc] = nil
		local z = state.members[npc]
		if z and entry.goal and z.doorGoal == entry.goal then z.doorGoal = nil end
	end

	local function dropAll(record)
		for npc in pairs(record.attackers) do drop(record, npc) end
		record.attackers = {}
	end

	--- Abandonne l'assaut : personne ne frappe cette porte pendant releaseTime.
	local function release(record, why)
		state.releases = state.releases + 1
		record.releasedUntil = state.time + cfg.releaseTime
		dropAll(record)
		record.assault, record.quiet, record.waiting = 0, 0, 0
		note('assaut abandonné (' .. why .. ')')
	end

	--- Rend à la porte ses dégâts d'enfoncement. Le battant blesse pendant tout
	-- son mouvement (bash_sensor_data.onCollide -> door.onBashed, 665) : pas avant.
	-- @return true tant qu'il faut encore suivre la porte
	local function settleDamage(record, now)
		local door, old = record.door, record.bashDamage
		if not old then return false end
		if not now and (door.moving or door.bashing) then return true end
		door.bashDamage, door.bashDamageNPC = old[1], old[2]
		record.bashDamage = nil
		return false
	end

	--- Calme mais en route vers quelque chose : ailleurs qu'au repos (soupçon, fouille...).
	local function searching(z, npc)
		if z.dormant or not z.senses then return false end
		local id = horde_ai.stateID(npc)
		-- goon_idle, goon_idle_sitting, goon_idle_interacting... : au repos.
		return type(id) == 'string' and id:sub(1, 9) ~= 'goon_idle'
	end

	--- Ceux qui étaient sur la porte brisée s'y engouffrent : destination au-delà de
	-- l'embrasure, à pied, en titubant.
	local function rush(record, side, x, y, angle)
		local nx, ny = -math.sin(angle) * side, math.cos(angle) * side
		for actor, z in pairs(state.members) do
			local ax, ay = centerOf(actor)
			if ax and (record.attackers[actor]
				or (ax - x) ^ 2 + (ay - y) ^ 2 <= cfg.crowdRadius ^ 2
					and (ax - x) * nx + (ay - y) * ny < 0 and searching(z, actor)) then
				local goal = { x = x + nx * cfg.stumbleDepth, y = y + ny * cfg.stumbleDepth }
				z.doorGoal, z.lurch = goal, { goal = goal, since = state.time,
					angle = math.deg(math.atan2(ny, nx)) % 360, phase = #record.planks + ax }
				state.lurching[z] = actor
				state.seekers[actor] = nil
				horde_ai.glueSetDestCached(actor, goal.x, goal.y, true)
			end
		end
	end

	--- Brise la porte depuis le côté du zombie. @return vrai si elle est partie
	local function breach(record, npc)
		local door = record.door
		local x, y = centerOf(npc)
		if not (x and door.body) then return false end
		local side, dx, dy, angle = -barricade.side(door, x, y), door.x, door.y, door.body:getAngle()
		local ran, smashed = pcall(door_breach.smash, door, side)
		if not ran then report('casse : ' .. tostring(smashed)) end
		if not (ran and smashed) then return false end
		doorSound('door_break', { x = dx, y = dy }, npc)
		doorSound('door_body_impact', { x = dx, y = dy }, npc)
		door_breach.quake(dx, dy, state.px, state.py, 7, 0.3)
		rush(record, side, dx, dy, angle)
		state.breaches, state.bursts = state.breaches + 1, state.bursts + 1
		note('porte brisée après ' .. string.format('%.1f s', record.assault))
		dropAll(record)
		record.planks, record.gone = {}, true
		state.records[door] = nil
		for actor, s in pairs(state.seekers) do
			if s.door == door then
				state.seekers[actor] = nil
				if state.members[actor] and not state.members[actor].lurch then
					state.members[actor].doorGoal = nil
				end
			end
		end
		return true
	end

	--- Porte du trajet d'ANTIDOTE ou de SOURDINE : elle ne cède jamais.
	local function holdsForGood(door)
		return state.sealed and (barricade.security(cfg, door) or 1) > 1 and not door.opened
	end

	--- Doit-elle être brisée plutôt qu'enfoncée ? Son battant barre le passage, ou il
	-- s'ouvre du côté de ce zombie.
	local function mustBreak(record, npc)
		local door = record.door
		if not SWINGING[door.class] then return false end
		if state.story and door_breach.protected(state.mapID, door) then return false end
		local x, y = centerOf(npc)
		return record.forced or x ~= nil and door_breach.opensToward(door, x, y)
	end

	--- La porte cède : enfoncée par le mécanisme du jeu, sans setPos.
	local function burst(record, npc)
		local door = record.door
		if holdsForGood(door) then
			-- ils restent dessus : la rendre au jeu les ferait partir et revenir sans fin
			record.points = barricade.doorPoints(cfg, door)
			record.assault, record.quiet = 0, 0
			return false
		end
		if mustBreak(record, npc) and breach(record, npc) then return true end
		record.bashDamage = record.bashDamage
			or { rawget(door, 'bashDamage'), rawget(door, 'bashDamageNPC') }
		local ok, err = pcall(function()
			door.bashDamage, door.bashDamageNPC = cfg.burstDamage, cfg.burstDamage
			for actor in pairs(state.members) do
				local x, y = centerOf(actor)
				if x and actor.disableObjectCollision
					and barricade.distanceTo(door, x, y) <= cfg.crowdRadius then
					-- Comme goon.openDoor (1714) : le battant ne les bouscule pas.
					actor:disableObjectCollision(door, actor.postCollideDoorMaxNoCollDist or 44)
					if actor.addAvoidObject then actor:addAvoidObject(door) end
				end
			end
			if barricade.security(cfg, door) ~= 1 then
				if door.locked and door.setLocked then door:setLocked(false) end
				door.locked, door.lockBroken, door.unbreakableWhenLocked = false, true, false
			end
			if door.class == 'door_garage' then door:makeOpened() else npc:bashDoor(door) end
		end)
		settleDamage(record)
		if not ok then report('enfoncement : ' .. tostring(err)) end
		if barricade.isShut(door) and try(door, 'isValid') ~= false then
			if not (state.story and door_breach.protected(state.mapID, door)) then
				if breach(record, npc) then return true end
			elseif door.doInteractDoor then
				-- qu'une scène cherchera : ouverte comme on ouvre une porte, faute de la briser
				local opened, why = pcall(door.doInteractDoor, door, npc)
				if not opened then report('ouverture : ' .. tostring(why)) end
			end
			if barricade.isShut(door) then return release(record, 'enfoncement sans effet') end
		end
		record.forced = nil
		state.bursts = state.bursts + 1
		note('porte enfoncée après ' .. string.format('%.1f s', record.assault))
		if #record.planks > 0 then doorSound('door_break', door) end
		record.planks = {}
		dropAll(record)
		record.points = barricade.doorPoints(cfg, door)
		record.assault, record.quiet = 0, 0
		return true
	end

	local function gone(npc)
		return state.members[npc] == nil or try(npc, 'isValid') == false
			or try(npc, 'isDead') == true or try(npc, 'isUnconscious') == true
	end

	--- Un hurleur ne frappe pas : seul, il ne doit ni user une barricade ni la
	-- faire ouvrir au motif qu'aucun coup ne porte.
	local function strikes(z)
		return z ~= nil and (cfg.damage[z.category] or cfg.defaultDamage) > 0
	end

	--- Hors d'état de frapper : mort, à terre, sonné, endormi, au nid, occupé, ou retiré.
	local function disabled(npc)
		local z = state.members[npc]
		if not z or gone(npc) or state.present and not state.present[npc] then return true end
		return npc.__dsDown ~= nil or npc.__dsDormant == true or npc.__dsNest ~= nil
			or horde_ai.isPhysicalState(horde_ai.stateID(npc))
			or deps.isBusy ~= nil and deps.isBusy(z) == true
	end

	-- -----------------------------------------------------------------------
	-- Quelle porte, ou aucune : le chemin
	-- -----------------------------------------------------------------------

	--- Ce qu'un coup retire à la porte elle-même : au moins de quoi tenir maxBlows.
	local function doorBlow(door, category, damage)
		if damage <= 0 then return 0 end
		local blows = cfg.blows and cfg.blows[category] or cfg.maxBlows
		return math.max(damage, math.ceil(barricade.doorPoints(cfg, door) / blows))
	end

	--- Ce que coûte, en pixels de marche, de casser cette porte pour ce zombie.
	local function breakCost(door, z)
		local record = state.records[door]
		local points = record and record.points or barricade.doorPoints(cfg, door)
		for _, plank in ipairs(record and record.planks or {}) do points = points + plank end
		local damage = cfg.damage[z and z.category] or cfg.defaultDamage
		if damage <= 0 then damage = cfg.loneDamage end
		return points / doorBlow(door, z and z.category, damage) * math.max(cfg.strikeInterval, 0.9) * cfg.walkSpeed
	end

	--- Portes que le chemin doit connaître autour de ce zombie.
	local function doorCosts(z, x, y, current, avoid)
		local list = {}
		for _, door in ipairs(state.doors or {}) do
			if type(door) == 'table' and door.body and barricade.security(cfg, door)
				and try(door, 'isValid') ~= false and (door.x - x) ^ 2 + (door.y - y) ^ 2 < 810000 then
				-- ouverte : seul un battant tournant gêne, et il se casse ; fermée : toutes
				if not door.opened or SWINGING[door.class] then
					local cost = breakCost(door, z)
					if door == current then cost = cost * cfg.stick end
					if door == avoid then cost = cost / cfg.stick end
					if holdsForGood(door) then cost = false end -- porte du trajet : un mur
					local mx, my = door_breach.middle(door)
					list[#list + 1] = { door = door, cost = cost, x = mx, y = my }
				end
			end
		end
		return list
	end

	--- Chemin du zombie vers sa cible, mis en mémoire `rethink` secondes. nil : on ne sait pas.
	local function routeOf(z, npc, tx, ty, current, avoid)
		if not (tx and ty) then return nil end
		local known = state.routes[npc]
		if known and state.time - known.at < cfg.rethink
			and (tx - known.tx) ^ 2 + (ty - known.ty) ^ 2 < 4096
			and known.current == current and known.avoid == avoid then
			return known.route, known.at
		end
		local grid = deps.grid
		if not grid then
			local gameAPI = global('game')
			local world = gameAPI and gameAPI.worldObject
			if not world then return nil end
			if state.gridWorld ~= world then
				state.gridWorld, state.grid = world, door_route.gridOf(world)
			end
			grid = state.grid
		end
		if not grid then return nil end
		local slot = math.floor(state.time * 10)
		if slot ~= state.routeSlot then state.routeSlot, state.routeCount = slot, 0 end
		if state.routeCount >= cfg.routesPerTick then
			if known and known.current == current and known.avoid == avoid then
				return known.route, known.at
			end
			return nil
		end
		state.routeCount = state.routeCount + 1
		local x, y = centerOf(npc)
		if not x then return nil end
		local ok, route = pcall(door_route.find, grid, x, y, tx, ty, doorCosts(z, x, y, current, avoid))
		if not ok then report('chemin : ' .. tostring(route)) return nil end
		state.routes[npc] = { at = state.time, tx = tx, ty = ty, route = route, current = current,
			avoid = avoid }
		return route, state.time
	end

	--- Où va ce zombie : le joueur, sa dernière position connue, le point que lui donne la
	-- traque (scripts/hunt.lua), ou le bruit qui l'intrigue.
	local function targetOf(z, npc)
		local calm = z.senses and true or false
		if calm then
			if z.stalk and z.probe then return z.probe.x, z.probe.y end
			local heard = npc.__dsHeard
			if heard and (not state.now or state.now - (heard.at or 0) <= cfg.heardMemory) then
				return heard.x, heard.y
			end
			return nil
		end
		return z.goalX or state.px, z.goalY or state.py
	end

	local function clearTo(x, y, tx, ty)
		if deps.clearLine then return deps.clearLine(x, y, tx, ty) end
		local anim = package.loaded['scripts/zombie_anim']
		if anim and anim.clearLine then return anim.clearLine(x, y, tx, ty) end
		return true
	end

	--- Multiplicateur de foule : ceux qui frappent la porte et ceux qui poussent
	-- derrière (crowdRadius), car peu de zombies tiennent contre le panneau.
	local function crowdFactor(record)
		local count = 0
		for npc in pairs(record.attackers) do
			if not gone(npc) and strikes(state.members[npc]) then
				local x, y = centerOf(npc)
				if x and barricade.distanceTo(record.door, x, y) <= cfg.crowdRadius then
					count = count + 1
				end
			end
		end
		return math.max(1, math.min(cfg.crowdMax, 1 + cfg.crowdBonus * (count - 1)))
	end

	local function hasStriker(record)
		for npc in pairs(record.attackers) do
			if strikes(state.members[npc]) then return true end
		end
		return false
	end

	--- Il a essayé de contourner cette porte sans pouvoir avancer : plus de détour pour l'instant.
	local function insists(npc, door)
		local s = state.stuck[npc]
		return s ~= nil and s.door == door and s.till > state.time and barricade.isShut(door)
	end

	--- Engage le zombie sur un détour : `door` = la porte écartée (nil si aucune).
	local function detour(z, npc, route, door)
		local x, y = centerOf(npc)
		z.doorGoal = route.waypoint
		state.detours[z] = { npc = npc, door = door, at = state.time, x = x, y = y, moved = state.time }
	end

	--- Un coup porte : les planches d'abord, la porte ensuite.
	local function land(record, entry)
		local z = state.members[entry.npc]
		local damage = cfg.damage[z and z.category] or cfg.defaultDamage
		if damage <= 0 and #record.planks == 0 and not hasStriker(record) then damage = cfg.loneDamage end
		local amount = damage * crowdFactor(record)
		state.strikes, record.quiet = state.strikes + 1, 0
		if insists(entry.npc, record.door) then state.stuck[entry.npc].till = state.time + cfg.stubborn end
		record.shakeUntil = state.time + 0.12
		local x, y = centerOf(entry.npc)
		if x and record.door.body then
			local side, angle = -barricade.side(record.door, x, y), record.door.body:getAngle()
			local left = (record.points - (#record.planks > 0 and 0 or amount))
				/ barricade.doorPoints(cfg, record.door)
			-- un souci de dessin ne doit jamais arrêter l'assaut
			local drawn, split = pcall(door_breach.hit, record.door, left, -math.sin(angle) * side,
				math.cos(angle) * side, entry.heavy)
			if not drawn then report('éclats : ' .. tostring(split)) split = false end
			if split or entry.heavy then
				doorSound('door_body_impact', record.door, entry.npc)
				door_breach.quake(record.door.x, record.door.y, state.px, state.py, 3, 0.14)
			end
		end
		if state.time >= (record.nextSound or 0) then
			record.nextSound = state.time + 0.1
			doorSound('door_bash', record.door, entry.npc) -- door.emitBashNoise, 1206
		end
		local top = #record.planks
		while amount > 0 and top > 0 do
			local left = record.planks[top] - amount
			if left > 0 then
				record.planks[top] = left
				return
			end
			record.planks[top], amount, top = nil, -left, top - 1
			doorSound('door_break', record.door)
		end
		-- les planches encaissent les dégâts bruts ; la porte nue cède en maxBlows coups
		record.points = record.points - (amount > 0 and math.max(amount, doorBlow(record.door, z and z.category, damage)) or 0)
		if record.points <= 0 then burst(record, entry.npc) end
	end

	-- -----------------------------------------------------------------------
	-- Zombies
	-- -----------------------------------------------------------------------

	-- -----------------------------------------------------------------------
	-- Regard : tant qu'il attaque la porte, rien ne l'en détourne
	-- -----------------------------------------------------------------------

	--- Angle imposé par la porte, sauf à terre, sonné ou mort.
	local function aimOf(npc)
		local angle = npc.__dsDoorAim
		if not angle or npc.dead or npc.unconscious
			or horde_ai.isPhysicalState(horde_ai.stateID(npc)) then return nil end
		return angle
	end

	local function guardView(npc)
		for _, name in ipairs({ 'setTargetViewAngle', 'setViewAngle' }) do
			local original = npc[name]
			if type(original) == 'function' then
				npc[name] = function(self, angle, ...)
					return original(self, aimOf(self) or angle, ...)
				end
			end
		end
	end

	local function unaim()
		for npc in pairs(state.aimed) do npc.__dsDoorAim = nil end
		state.aimed = {}
	end

	local function face(npc, x, y, tx, ty)
		local angle = math.deg(math.atan2(ty - y, tx - x)) % 360
		if npc.setTargetViewAngleOverride then npc:setTargetViewAngleOverride(angle) end
		if npc.forceViewAngle then npc:forceViewAngle() end
	end

	--- La cible est de son côté (passage libre) : au contact, ou la porte n'est plus
	-- sur son chemin. Il la quitte.
	local function givesUp(record, entry)
		if not state.px then return false end
		local x, y = centerOf(entry.npc)
		if not x or barricade.side(record.door, x, y) ~= barricade.side(record.door, state.px, state.py) then
			return false
		end
		return (state.px - x) ^ 2 + (state.py - y) ^ 2 < 3600 or state.time - entry.seen > 0.7
	end

	--- Le tourne vers le panneau et l'y tient, s'il est à portée de coup.
	local function aimAt(record, entry)
		local npc = entry.npc
		if not (record.forced or entry.reached) and givesUp(record, entry) then return end
		local x, y = centerOf(npc)
		if not x or gone(npc) or (deps.isBusy and deps.isBusy(state.members[npc])) then return end
		local distance, nx, ny = barricade.distanceTo(record.door, x, y)
		if distance > cfg.reach then return end
		if distance < 1 then nx, ny = record.door.x, record.door.y end
		npc.__dsDoorAim = math.deg(math.atan2(ny - y, nx - x)) % 360
		state.aimed[npc] = true
		if aimOf(npc) then face(npc, x, y, nx, ny) end
	end

	--- Regarde-t-il ce point, à 60 degrés près ? Vrai si le jeu ne le dit pas.
	local function facing(npc, x, y, tx, ty)
		local view, distance = try(npc, 'getViewAngleRad'), math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
		if not finite(view) or distance < 1 then return true end
		return ((tx - x) * math.cos(view) + (ty - y) * math.sin(view)) / distance >= 0.5
	end

	--- Avance un assaillant. Un coup lancé contre le joueur à travers la porte
	-- compte aussi : sinon la porte tiendrait tant qu'il reste collé derrière.
	local function stepAttacker(record, entry)
		local npc, now = entry.npc, state.time
		if not entry.active then
			entry.landAt, entry.swinging = nil, false -- parti : aucun coup en l'air
			return
		end
		if entry.landAt then
			if now < entry.landAt then return end
			entry.landAt = nil
			land(record, entry)
			if not record.attackers[npc] then return end
		end
		local x, y = centerOf(npc)
		if not x then return end
		local distance, nx, ny = barricade.distanceTo(record.door, x, y)
		if distance > cfg.reach then return end
		if npc.melee == true then
			if not facing(npc, x, y, nx, ny) then return end
		else
			entry.swinging = false
			if horde_ai.isPhysicalState(horde_ai.stateID(npc))
				or (deps.isBusy and deps.isBusy(state.members[npc])) then return end
			if not (npc:canPerformMelee() and npc:canMelee()) then return end
			if distance < 1 then nx, ny = record.door.x, record.door.y end
			face(npc, x, y, nx, ny)
			if npc:performMelee('immediate') == false then return end
		end
		if entry.swinging then return end
		entry.swinging = true
		if now >= (entry.nextHit or 0) then
			entry.nextHit = now + cfg.strikeInterval
			entry.landAt = now + math.max(0, math.min(0.6, tonumber(npc.meleeDamageDelay) or 0.15))
			-- porte à briser : coups d'épaule, avec recul et élan
			entry.blows = (entry.blows or 0) + 1
			local z = state.members[npc]
			entry.heavy = strikes(z) and mustBreak(record, npc)
				and (z.category == 'tank' or entry.blows % cfg.chargeEvery == 0) or nil
			if entry.heavy then entry.landAt = entry.landAt + cfg.chargeWindup end
		end
	end

	--- Le jeu ne redemande la porte qu'à celui qui suit un chemin. Un zombie qui doute et
	-- reste contre elle (fouille, regard autour) n'en a plus : il continue de la frapper.
	local function stillDoubting(record, entry)
		local z = state.members[entry.npc]
		if not (z and searching(z, entry.npc)) then return false end
		local x, y = centerOf(entry.npc)
		return x ~= nil and barricade.distanceTo(record.door, x, y) <= cfg.reach
	end

	--- A-t-il une vraie raison de s'en aller ? Une fois arrivé, il frappe jusqu'à la rupture :
	-- ni le recul, ni la bousculade, ni un chemin effacé ne le détournent.
	local function quits(record, entry)
		local npc, door = entry.npc, record.door
		if disabled(npc) then return true end -- mort, touché, à terre, endormi, occupé, retiré
		local x, y = centerOf(npc)
		if not x then return true end
		local z = state.members[npc]
		local distance = barricade.distanceTo(door, x, y)
		if distance <= cfg.reach then entry.reached, entry.farSince = true, nil end
		local stale = state.time - entry.seen > cfg.memory
		if not entry.reached then
			return stale or not record.forced and givesUp(record, entry)
		end
		if distance > cfg.crowdRadius * 2 then
			entry.farSince = entry.farSince or state.time
			if state.time - entry.farSince > 2 then return true end
		end
		-- au repos quand il est venu : le jeu le reprend dès qu'il ne la demande plus
		if z.senses then
			if searching(z, npc) then entry.doubted, entry.idleSince = true, nil
			elseif entry.doubted then
				entry.idleSince = entry.idleSince or state.time
				if state.time - entry.idleSince > cfg.lostDoubt then return true end
			elseif stale then return true end
		end
		if insists(npc, door) then return false end
		local tx, ty = targetOf(z, npc)
		local route, at = routeOf(z, npc, tx, ty, door)
		if route then
			if at ~= entry.judged then
				entry.judged = at
				entry.elsewhere = route.door ~= door and (entry.elsewhere or 0) + 1 or 0
				if entry.elsewhere >= 2 then -- un meilleur passage, deux fois de suite
					drop(record, npc)
					detour(z, npc, route, door)
					state.seekers[npc] = nil
					return true
				end
			end
			return false
		end
		if route == false or record.forced or not state.px then return false end
		-- chemin inconnu : il ne la quitte que si sa cible est là, de son côté, en vue
		return givesUp(record, entry) and clearTo(x, y, state.px, state.py)
	end

	--- Tant qu'il est engagé, sa destination est devant le battant : ni le joueur derrière le
	-- mur, ni le guet ou l'affût d'une espèce ne l'en détournent.
	local function hold(record)
		local door = record.door
		if not door.body or (record.releasedUntil or 0) > state.time then return end
		for npc, entry in pairs(record.attackers) do
			local z = state.members[npc]
			if z and entry.reached and not z.lurch then
				local x, y = centerOf(npc)
				if x then
					if not entry.goal then
						local angle, side = door.body:getAngle(), barricade.side(door, x, y)
						local _, nx, ny = barricade.distanceTo(door, x, y)
						entry.goal = { x = nx - math.sin(angle) * side * 14,
							y = ny + math.cos(angle) * side * 14 }
						if searching(z, npc) then
							horde_ai.glueSetDestCached(npc, entry.goal.x, entry.goal.y, true)
						end
					end
					z.doorGoal = entry.goal
				end
			end
		end
	end

	local function stepRecord(record, dt)
		local door = record.door
		if record.gone then return false end
		if try(door, 'isValid') == false or not door.body then
			record.planks, record.attackers = {}, {}
			state.records[door] = nil
			return false
		end
		local swinging = settleDamage(record)
		if door.moving or door.bashing or barricade.isShut(door) then record.forced = nil end
		if (door.opened or door.moving or door.bashing) and not record.forced then
			dropPlanks(record)
			dropAll(record)
			door_breach.calm(door)
			record.assault, record.quiet = 0, 0
			record.releasedUntil = nil
			return swinging
		end
		local locked = barricade.isSecured(door)
		if locked then record.releasedUntil = nil end
		-- Une scène peut la verrouiller ou la libérer : l'usure déjà faite est gardée.
		local security = barricade.security(cfg, door)
		if security and security ~= record.security then
			record.points = record.points * security / record.security
			record.security = security
		end
		if not locked and not record.forced and not barricade.isEligible(door) then
			dropAll(record)
			return #record.planks > 0
		end
		local present, nearest, best = false, nil, math.huge
		for npc, entry in pairs(record.attackers) do
			if stillDoubting(record, entry) then entry.seen = state.time end
			if quits(record, entry) then drop(record, npc) end
		end
		-- Copie : un coup peut faire céder la porte et vider la liste.
		local entries = {}
		for _, entry in pairs(record.attackers) do entries[#entries + 1] = entry end
		local waiting = false
		for _, entry in ipairs(entries) do
			if not record.attackers[entry.npc] then break end
			local x, y = centerOf(entry.npc)
			entry.active = x ~= nil and barricade.distanceTo(door, x, y) <= cfg.reach
				and not disabled(entry.npc)
			if entry.active then present = true else waiting = true end
			stepAttacker(record, entry)
		end
		if record.gone then return false end
		if not present then door_breach.calm(door) end
		if not barricade.isShut(door) and not record.forced then return true end
		if not present and waiting then
			-- ils arrivent, ou n'arrivent jamais : rien n'avance, et on finit par les rendre
			record.idle, record.waiting = 0, (record.waiting or 0) + dt
			if record.waiting >= cfg.noStrikeMax and (record.releasedUntil or 0) <= state.time then
				release(record, 'aucun zombie à portée')
			end
			return true
		end
		record.waiting = 0
		if not present then
			record.idle = record.idle + dt
			if record.idle > 5 then record.assault, record.quiet = 0, 0 end
			return #record.planks > 0 or record.idle <= 5
		end
		if (record.releasedUntil or 0) > state.time then return true end
		record.idle = 0
		record.assault = record.assault + dt
		-- que des hurleurs, et pas de planche : à l'épaule, aucune porte ne les arrête
		local alone = not hasStriker(record) and #record.planks == 0
		record.quiet = (alone or hasStriker(record)) and record.quiet + dt or 0
		if record.quiet >= (alone and cfg.loneStrike or cfg.noStrikeMax) or record.assault >= cfg.maxHold * record.security then
			for npc in pairs(record.attackers) do
				local x, y = centerOf(npc)
				local distance = x and barricade.distanceTo(door, x, y) or math.huge
				if distance < best then nearest, best = npc, distance end
			end
			if record.assault >= cfg.maxHold * record.security then
				if best <= cfg.reach then burst(record, nearest)
				else release(record, 'délai maximal') end
			elseif best <= cfg.reach then
				land(record, record.attackers[nearest]) -- ses bras ne portent pas : de l'épaule
			else
				release(record, 'aucun zombie à portée')
			end
		end
		return true
	end

	local function engage(npc, record)
		local member = state.members[npc]
		if member and state.detours[member] then
			state.detours[member], member.doorGoal = nil, nil
		end
		local entry = record.attackers[npc]
		if not entry then
			entry = { npc = npc }
			record.attackers[npc] = entry
		end
		entry.seen = state.time
		aimAt(record, entry)
	end

	--- Un zombie rencontre une porte sur son chemin. true = elle le retient, chemin gardé.
	function api:meet(npc, door)
		if not state.active or state.failed then return false end
		-- Sans update (jeu arrêté, erreur ailleurs), plus personne n'est retenu.
		state.unattended = state.unattended + 1
		if state.unattended > 2000 then return false end
		local z = state.members[npc]
		if not z or type(door) ~= 'table' or door.opened then return false end
		local calm = (z.dormant or z.senses) and not searching(z, npc)
		if state.stayOut and calm then return true end
		-- en traque (scripts/hunt.lua) : il ne s'acharne pas sur ce qui ne cédera pas
		if z.senses and z.stalk and holdsForGood(door) then return true end
		local locked = barricade.isSecured(door)
		if not locked and not (barricade.isEligible(door) and barricade.isShut(door)) then
			return false
		end
		local record = state.records[door]
		-- Au repos, il ne s'acharne pas sur un verrou.
		if locked and calm and not (record and #record.planks > 0) then return false end
		if not locked and record and (record.releasedUntil or 0) > state.time then return false end
		-- La porte rencontrée le sépare-t-elle de sa cible ? Sinon : l'autre porte, ou le
		-- passage libre, sans s'en prendre à celle-ci.
		if not insists(npc, door)
			and not (record and record.attackers[npc] and record.attackers[npc].reached) then
			local tx, ty = targetOf(z, npc)
			local known = state.detours[z]
			local avoid = known and known.door
			local route = routeOf(z, npc, tx, ty,
				record and next(record.attackers) and door ~= avoid and door or nil, avoid)
			-- chemin pas encore recalculé : il ne revient pas sur la porte qu'il a écartée
			if route == nil and avoid == door then return true end
			if route and route.door ~= door then
				if not z.lurch then
					detour(z, npc, route, avoid or door)
					if searching(z, npc) then
						horde_ai.glueSetDestCached(npc, z.doorGoal.x, z.doorGoal.y, true)
					end
				end
				return true
			end
		end
		engage(npc, recordOf(door))
		return true
	end

	--- Est-il de ceux dont le jeu ne doit plus ouvrir de porte ? Faux module coupé.
	local function isZombie(npc)
		return state.active and not state.failed and state.unattended <= 2000
			and state.members[npc] ~= nil
	end

	-- -----------------------------------------------------------------------
	-- Portes verrouillées : aucun chemin ne les traverse, il faut y envoyer
	-- -----------------------------------------------------------------------

	--- La porte verrouillée la plus proche qui sépare (x, y) de (tx, ty).
	local function lockedBetween(doors, x, y, tx, ty)
		local best, range = nil, cfg.seekRange
		for _, door in ipairs(doors) do
			if barricade.isLockedShut(door)
				and barricade.side(door, x, y) ~= barricade.side(door, tx, ty) then
				local distance = barricade.distanceTo(door, x, y)
				if distance <= range then best, range = door, distance end
			end
		end
		return best
	end

	--- Envoie le zombie contre le panneau. Un chasseur y est mené par le contrôleur
	-- (z.doorGoal) ; un zombie calme n'est pas dans sa boucle, sa destination est posée ici.
	local function sendToDoor(z, npc, calm, force)
		if calm then horde_ai.glueSetDestCached(npc, z.doorGoal.x, z.doorGoal.y, force) end
	end

	--- Arrêté faute de chemin, son but derrière une porte verrouillée : il va la frapper.
	-- Chasseur : le joueur. Zombie qui doute : le bruit entendu. Traqueur : le point deviné.
	local function seek(z, npc, ctx)
		if z.lurch then return end
		local s = state.seekers[npc]
		local x, y = centerOf(npc)
		local calm = searching(z, npc)
		local tx, ty = targetOf(z, npc)
		if not (x and tx) or z.dormant or (z.senses and not calm) or z.turretTarget or gone(npc)
			or (deps.isBusy and deps.isBusy(z)) then
			state.seekers[npc], z.doorGoal = nil, nil
			return
		end
		if not s or s.calm ~= calm then
			z.doorGoal = nil
			state.seekers[npc] = { x = x, y = y, since = state.time, calm = calm }
			return
		end
		if state.detours[z] then return end -- engagé : stepDetours le mène
		local held = state.stuck[npc]
		if held and insists(npc, held.door) then
			if held.door.body and barricade.distanceTo(held.door, x, y) <= cfg.reach then
				engage(npc, recordOf(held.door))
			end
			return
		end
		local door = s.door
		if door and s.blocked then
			-- Battant en travers : il reste dessus tant qu'il le gêne.
			if not mayBlock(door) or not door_breach.inTheWay(door, x, y, tx, ty, cfg.seekRange) then
				state.seekers[npc], z.doorGoal = nil, nil
			elseif barricade.distanceTo(door, x, y) <= cfg.reach then
				s.since = state.time
				local record = recordOf(door)
				record.forced = not barricade.isShut(door) or nil
				engage(npc, record)
			elseif state.time - s.since > cfg.seekTimeout then
				state.seekers[npc], z.doorGoal = nil, nil
			else
				sendToDoor(z, npc, calm)
			end
			return
		end
		if door then
			local distance = barricade.distanceTo(door, x, y)
			local arrived = distance <= cfg.reach
			local useless
			if s.routed then
				-- désignée par le chemin : la cible peut être du même côté (couloir en U)
				local route = routeOf(z, npc, tx, ty, door)
				useless = not barricade.isShut(door) or route == false
					or route and route.door ~= door
				-- tant qu'il s'en approche, le délai ne court pas
				if distance < (s.closest or math.huge) - 16 then s.closest, s.since = distance, state.time end
			else
				useless = not barricade.isLockedShut(door) or barricade.side(door, tx, ty) == s.side
					or calm and z.stalk ~= nil and holdsForGood(door)
			end
			if useless or (not arrived and state.time - s.since > cfg.seekTimeout) then
				state.seekers[npc], z.doorGoal = nil, nil
			elseif arrived then
				s.since = state.time
				engage(npc, recordOf(door))
			else
				sendToDoor(z, npc, calm)
			end
			return
		end
		local still = (x - s.x) ^ 2 + (y - s.y) ^ 2 <= 64 and (tx - x) ^ 2 + (ty - y) ^ 2 >= 2304
			and state.time - s.since >= (calm and cfg.doubtStill or cfg.seekStill)
		-- Immobile contre un battant qui lui barre la route (ouvert vers lui, ou resté
		-- bloqué) : il s'y attaque, même si le jeu lui laisse un chemin.
		if still then
			for _, other in ipairs(state.doors) do
				if mayBlock(other) and not barricade.isLockedShut(other)
					and barricade.distanceTo(other, x, y) <= cfg.reach
					and door_breach.inTheWay(other, x, y, tx, ty, 48) then
					local record = recordOf(other)
					local route = routeOf(z, npc, tx, ty)
					if route and route.door ~= other then
						detour(z, npc, route, other)
						sendToDoor(z, npc, calm, true)
						return
					end
					if (record.releasedUntil or 0) <= state.time then
						s.door, s.blocked, s.since = other, true, state.time
						record.forced = not barricade.isShut(other) or nil
						engage(npc, record)
						return
					end
				end
			end
		end
		-- Il marche, mais sans jamais se rapprocher : si seul un verrou le sépare de sa cible, il
		-- y va, au lieu de tourner en rond.
		local gap = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
		if not s.gap or gap < s.gap - 16 then s.gap, s.nearer = gap, state.time end
		if not still and gap >= 48 and state.time - s.nearer >= cfg.seekStray then
			local route = routeOf(z, npc, tx, ty)
			if route ~= nil then s.gap = nil end
			if route and route.door and barricade.isLockedShut(route.door) then
				local wall = route.door
				local angle, side = wall.body:getAngle(), barricade.side(wall, x, y)
				s.door, s.side, s.since, s.routed, s.closest = wall, side, state.time, true, nil
				local mx, my = door_breach.middle(wall)
				z.doorGoal = { x = mx - math.sin(angle) * side * 20, y = my + math.cos(angle) * side * 20 }
				sendToDoor(z, npc, calm, true)
				return
			end
		end
		-- Il avance, il est au contact, ou le joueur est là : rien à chercher. Un zombie
		-- calme qui a un chemin contourne déjà.
		if (x - s.x) ^ 2 + (y - s.y) ^ 2 > 64 or (tx - x) ^ 2 + (ty - y) ^ 2 < 2304
			or calm and try(npc, 'getPath') then
			s.x, s.y, s.since = x, y, state.time
			return
		end
		if state.time - s.since < (calm and cfg.doubtStill or cfg.seekStill) then return end
		local route = routeOf(z, npc, tx, ty)
		if route then
			s.since = state.time
			-- verrouillée, ou fermée et sûre alors qu'il n'avance plus
			local other = route.door
			if other and barricade.security(cfg, other) and (barricade.isLockedShut(other)
				or barricade.isShut(other) and not try(npc, 'getPath')) then
				door, s.routed, s.closest = other, true, nil
			else
				if not other then
					detour(z, npc, route)
					sendToDoor(z, npc, calm, true)
				end
				return
			end
		else
			door = lockedBetween(state.doors, x, y, tx, ty)
			if door and calm and z.stalk and holdsForGood(door) then door = nil end
		end
		-- sinon un battant ouvert plus loin, en travers de la ligne droite (couloir bouché)
		if not door and not try(npc, 'getPath') then
			for _, other in ipairs(state.doors) do
				if mayBlock(other) and other.opened
					and door_breach.inTheWay(other, x, y, tx, ty, cfg.seekRange) then
					door, s.blocked = other, true
					break
				end
			end
		end
		if not door then
			s.since = state.time
			return
		end
		local angle, side = door.body:getAngle(), barricade.side(door, x, y)
		s.door, s.side, s.since = door, side, state.time
		s.routed = s.routed and door == (route and route.door) or nil
		local mx, my = door_breach.middle(door)
		z.doorGoal = { x = mx - math.sin(angle) * side * 20, y = my + math.cos(angle) * side * 20 }
		sendToDoor(z, npc, calm, true)
	end

	--- La porte fermée, à portée de coup, entre lui et sa cible : `first` d'abord.
	local function doorAgainst(first, x, y, tx, ty)
		local function bars(door)
			if not (door and door.body) or try(door, 'isValid') == false or not barricade.isShut(door)
				or not barricade.security(cfg, door) or holdsForGood(door)
				or barricade.distanceTo(door, x, y) > cfg.reach then return false end
			local record = state.records[door]
			return barricade.side(door, x, y) ~= barricade.side(door, tx, ty)
				and not (record and (record.releasedUntil or 0) > state.time)
		end
		if bars(first) then return first end
		for _, door in ipairs(state.doors or {}) do
			if bars(door) then return door end
		end
	end

	--- Détours en cours : la destination est tenue et recalculée tous les `rethink`, jusqu'à
	-- l'accès direct à la cible, ou jusqu'à ce que forcer redevienne nettement préférable.
	local function stepDetours()
		for z, d in pairs(state.detours) do
			local npc = d.npc
			local x, y = centerOf(npc)
			local calm = searching(z, npc)
			local tx, ty = targetOf(z, npc)
			local done = not (x and tx) or not state.present[npc] or z.dormant or z.turretTarget
				or (z.senses and not calm) or gone(npc) or (deps.isBusy and deps.isBusy(z))
			if not done then
				if (x - d.x) ^ 2 + (y - d.y) ^ 2 > 64 then d.x, d.y, d.moved = x, y, state.time end
				-- immobile trop longtemps : ce détour ne mène nulle part
				done = state.time - d.moved > cfg.seekTimeout
				-- coincé (un angle, un corps trop gros, d'autres devant) : la porte contre lui cède
				local door = not done and state.time - d.moved > cfg.detourStuck
					and doorAgainst(d.door, x, y, tx, ty)
				if door then
					state.stuck[npc] = { door = door, till = state.time + cfg.stubborn }
					engage(npc, recordOf(door)) -- met fin au détour
					state.seekers[npc] = nil
					done = true
				end
			end
			if not done then
				local route = routeOf(z, npc, tx, ty, nil, d.door)
				if route then
					d.at = state.time
					local other = route.door
					if not other then
						-- accès direct (ni mur ni porte, à portée de vue) : le jeu reprend
						done = (tx - x) ^ 2 + (ty - y) ^ 2 <= door_route.WAYPOINT ^ 2
							and route.length <= math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2) + 32
						if not done then z.doorGoal = route.waypoint end
					elseif other == d.door then
						done = true -- forcer est redevenu nettement préférable
					elseif barricade.security(cfg, other) and barricade.distanceTo(other, x, y) <= cfg.reach then
						-- une autre porte sur ce détour : il s'y attaque
						local record = recordOf(other)
						record.forced = not barricade.isShut(other) or nil
						state.detours[z], z.doorGoal = nil, nil
						if (record.releasedUntil or 0) <= state.time then engage(npc, record) end
					else
						z.doorGoal = route.waypoint
					end
				else
					done = route == false or state.time - d.at > cfg.lostDoubt
				end
			end
			if done then
				state.detours[z] = nil
				if not z.lurch then z.doorGoal = nil end
			elseif state.detours[z] == d and calm and z.doorGoal then
				sendToDoor(z, npc, calm)
			end
		end
	end

	local function stepSeek(dt, ctx)
		state.seekIn = state.seekIn - dt
		if state.seekIn > 0 or not state.doors then return end
		state.seekIn = 0.5
		local present = {}
		for _, z in ipairs(ctx.zombies or {}) do
			if z.actor then
				present[z.actor] = true
				-- un lointain endormi ne va nulle part : aucune porte à chercher
				if near_zombies.isAway(z) then
					state.seekers[z.actor], z.doorGoal = nil, nil
				else
					seek(z, z.actor, ctx)
				end
			end
		end
		for npc in pairs(state.seekers) do
			if not present[npc] then state.seekers[npc] = nil end
		end
	end

	--- Titubation dans l'embrasure : le corps tangue d'un côté à l'autre pendant qu'il passe.
	local function stepLurch()
		for z, npc in pairs(state.lurching) do
			local l = z.lurch
			local x, y = centerOf(npc)
			local t = l and (state.time - l.since) / cfg.stumble or 1
			if not (l and x) or t >= 1 or gone(npc)
				or (x - l.goal.x) ^ 2 + (y - l.goal.y) ^ 2 < 144 then
				if l and z.doorGoal == l.goal then z.doorGoal = nil end
				z.lurch, state.lurching[z] = nil, nil
			else
				z.doorGoal = l.goal
				npc.__dsDoorAim = (l.angle + 32 * (1 - t) * math.sin(t * 15 + l.phase)) % 360
				state.aimed[npc] = true
				if aimOf(npc) then
					local a = math.rad(npc.__dsDoorAim)
					face(npc, x, y, x + math.cos(a), y + math.sin(a))
				end
			end
		end
	end

	--- Une porte enfoncée par un zombie n'a pas d'auteur : goon.bashDoor (1725) ne
	-- remplit pas door.opener. Si le battant touche un autre ennemi, door.onBashed (665)
	-- le blesse sans attaquant, et le jeu plante (base_goon_state.attemptTripMelee, 419 ;
	-- rapport du 24/12/2026 22-09-09). Sans auteur, le battant ne touche que le joueur.
	local function guardDoor(door)
		if type(door) ~= 'table' or rawget(door, '__dsBashGuard') then return end
		local bashed = door.onBashed
		if type(bashed) ~= 'function' then return end
		door.__dsBashGuard = true
		door.onBashed = function(self, victim, ...)
			if victim and victim.NPC and not self.opener then return end
			return bashed(self, victim, ...)
		end
	end

	--- Branche un zombie. L'enveloppe suit l'instance, l'état reste ici.
	function api:attach(z)
		local npc = z and z.actor
		if type(npc) ~= 'table' then return false end
		state.members[npc] = z
		if npc.__dsDoorWatch or type(npc.scanForDoorInPath) ~= 'function' then return false end
		local scan = npc.scanForDoorInPath
		npc.__dsDoorWatch = true
		guardView(npc)
		local bash = npc.bashDoor
		if type(bash) == 'function' then
			npc.bashDoor = function(self, door, ...)
				guardDoor(door)
				return bash(self, door, ...)
			end
		end
		npc.scanForDoorInPath = function(self, ...)
			local door = scan(self, ...)
			if door == nil then return nil end
			local ok, held = pcall(api.meet, api, self, door)
			if not ok then
				api:fail('rencontre : ' .. tostring(held))
				return door
			end
			if held then return nil end
			-- Battant ouvert ou en mouvement : le jeu irait le manœuvrer, et sans
			-- tâche il effacerait le chemin. Le zombie garde le sien.
			if isZombie(self) and (door.opened or door.moving or door.bashing) then return nil end
			return door
		end
		-- Le jeu ouvre aussi une porte dès qu'un ennemi la touche, sans passer par
		-- scanForDoorInPath : objectCollisionHandlers des états (alert.lua:46,
		-- combat.lua:87, idle.lua:55). Les deux voies demandent shouldInitDoorTask.
		local should = npc.shouldInitDoorTask
		if type(should) == 'function' then
			npc.shouldInitDoorTask = function(self, door, ...)
				local ok, err = pcall(api.meet, api, self, door)
				if not ok then api:fail('contact : ' .. tostring(err)) end
				if isZombie(self) then return false end -- jamais le geste d'ouverture
				return should(self, door, ...)
			end
		end
		return true
	end

	--- Retenu par une porte, ou coincé derrière ceux qui la frappent : immobile,
	-- mais pas bloqué. Toujours faux dès que la porte est rendue au jeu.
	function api:isHolding(npc)
		if not state.active or npc == nil then return false end
		local x, y = nil, nil
		for _, record in ipairs(state.live) do
			if next(record.attackers) and (record.releasedUntil or 0) <= state.time then
				if record.attackers[npc] then return true end
				if not x then
					x, y = centerOf(npc)
					if not x then return false end
				end
				local door = record.door
				if door.body and barricade.distanceTo(door, x, y) <= cfg.crowdRadius then
					return true
				end
			end
		end
		return false
	end

	-- -----------------------------------------------------------------------
	-- Joueur : planches, touche, aide
	-- -----------------------------------------------------------------------

	--- Porte devant le joueur qu'il peut renforcer maintenant, ou nil.
	local function targetDoor()
		if not state.active or state.planks <= 0 then return nil end
		local selector = global('objectSelector')
		local control = selector and selector.doorController
		local door = control and control.currentDoor
		if not door or not barricade.isEligible(door) or not barricade.isShut(door) then return nil end
		local record = state.records[door]
		if record and #record.planks >= cfg.maxPerDoor then return nil end
		return door, record
	end

	--- Interagir, quand le jeu n'a rien à faire de la touche. true = touche prise.
	function api:interact(player)
		local door = targetDoor()
		if not door or not player then return false end
		if global('objectSelector'):getCanInteract(player) == false then return false end
		if state.time < state.nextPlank then return true end
		state.nextPlank = state.time + cfg.plankDelay
		state.planks = state.planks - 1
		local record = recordOf(door)
		record.planks[#record.planks + 1] = cfg.plankPoints
		local px, py = centerOf(player)
		if px then record.offset = barricade.plankOffset(door, px, py) end
		record.idle = 0
		record.shakeUntil = state.time + 0.12
		doorSound('door_interact_blocked', door)
		try(player, 'goToInteractAnimation')
		return true
	end

	local function hookKey()
		local selector = global('objectSelector')
		if not selector or type(selector.attemptInteract) ~= 'function' then
			report('objectSelector absent')
			return
		end
		if state.hook and state.hook.selector == selector
			and selector.attemptInteract == state.hook.ours then return end
		local original = selector.attemptInteract
		local ours = function(self, player, index, ...)
			local done = original(self, player, index, ...)
			-- index : interaction secondaire, réservée au jeu.
			if done or index ~= nil or not state.active then return done end
			local ok, placed = pcall(api.interact, api, player)
			if not ok then api:fail('touche : ' .. tostring(placed)) end
			return ok and placed or done
		end
		selector.attemptInteract = ours
		state.hook = { selector = selector, original = original, ours = ours }
	end

	local function unhookKey()
		local hook = state.hook
		state.hook = nil
		if hook and hook.selector.attemptInteract == hook.ours then
			hook.selector.attemptInteract = hook.original
		end
	end

	local function hidePrompt()
		local prompt = state.prompt
		state.prompt, state.promptText, state.promptDoor, state.promptY = nil, nil, nil, nil
		if prompt and try(prompt, 'isValid') ~= false then try(prompt, 'kill') end
	end

	--- Ordonnée de la ligne sous « Ouvrir » : la hauteur d'une pastille du jeu, qui
	-- change avec la résolution et la manette, plus un petit écart.
	local function promptY()
		local y = 44
		pcall(function()
			local control = global('objectSelector').doorController
			local open = control:getDoorUIElements()
			local unit = global('_S')(100) / 100
			if finite(open.h) and open.h > 0 and finite(unit) and unit > 0 then
				y = barricade.PROMPT_Y + math.ceil(open.h / unit) + barricade.PROMPT_GAP
			end
		end)
		return y
	end

	--- Même élément que « Ouvrir » et « Enfoncer », une ligne plus bas.
	local function updatePrompt()
		local door, record = targetDoor()
		if not door then return hidePrompt() end
		if state.prompt and try(state.prompt, 'isValid') == false then hidePrompt() end
		local text = deps.promptText(record and #record.planks or 0, cfg.maxPerDoor, state.planks)
		if not state.prompt then
			local prompt = global('gui').create('HUDKeyPrompt')
			state.prompt = prompt
			prompt:setCommand(global('keyBinding').COMMANDS.INTERACT)
			prompt:addDepth(global('playerActor').UI_PROMPTS_DEPTH)
			global('game').addHUDElement(prompt)
		end
		local y = promptY()
		if state.promptDoor ~= door or state.promptY ~= y then
			state.promptDoor, state.promptY = door, y
			state.prompt:setCenterObject(door, barricade.PROMPT_X, y)
		end
		if state.promptText ~= text then
			state.promptText = text
			state.prompt:setText(text)
		end
	end

	--- Un zombie est mort. Sans vagues, une planche tous les killsPerPlank morts.
	function api:onKill()
		if not state.active or state.wave then return end
		state.kills = state.kills + 1
		if state.kills % cfg.killsPerPlank == 0 and addPlanks(1) > 0 then
			notify('onPlanks', 1, state.planks)
		end
	end

	local function followWave(wave)
		if not finite(wave) then return end
		local gained = math.max(0, wave - math.max(1, state.wave or wave))
		state.wave = wave
		if gained > 0 then
			local got = addPlanks(cfg.planksPerWave * gained)
			if got > 0 then notify('onPlanks', got, state.planks) end
		end
	end

	-- -----------------------------------------------------------------------
	-- Rendu (coordonnées monde)
	-- -----------------------------------------------------------------------

	--- Image de la nième planche, ou nil si la planche d'images n'a pas été lue.
	local function plankImage(i)
		local ok, quad = pcall(function()
			return global('quadLoader').allQuads['ds_plank_' .. ((i - 1) % barricade.PLANK_QUADS + 1)]
		end)
		if ok and quad and quad.texture and quad.quad then return quad end
		return nil
	end

	local function drawPlanks(g, record, alpha, tint)
		local door = record.door
		local shake = (record.shakeUntil or 0) > state.time and 1.5 or 0
		local length, width = barricade.PLANK_LENGTH, barricade.PLANK_WIDTH
		g.push()
		g.translate(door.x + shake * math.sin(state.time * 90), door.y + shake * math.cos(state.time * 70))
		g.rotate(door.body:getAngle())
		for i, points in ipairs(record.planks) do
			local layout = barricade.LAYOUT[(i - 1) % #barricade.LAYOUT + 1]
			local worn = 0.6 + 0.4 * math.max(0, math.min(1, points / cfg.plankPoints))
			g.push()
			g.translate(0, (record.offset or 0) + layout[2] * 0.4)
			g.rotate(layout[1])
			local image = plankImage(i)
			if image then
				g.setColor(255 * tint[1] * worn, 255 * tint[2] * worn, 255 * tint[3] * worn, 255 * alpha)
				g.draw(image.texture, image.quad, -length / 2, -width / 2)
			else
				g.setColor(38 * tint[1], 24 * tint[2], 12 * tint[3], 255 * alpha)
				g.rectangle('fill', -length / 2, -width / 2, length, width)
				g.setColor(145 * tint[1] * worn, 101 * tint[2] * worn, 55 * tint[3] * worn, 255 * alpha)
				g.rectangle('fill', -length / 2 + 1, -width / 2 + 1, length - 2, width - 2)
			end
			g.pop()
		end
		g.pop()
	end

	--- Dessin d'une image. Ne touche jamais à la liste de rendu : une erreur
	-- coupe le dessin, les portes continuent de résister.
	function api:drawFrame(ghost)
		if not state.applied or state.drawFailed or not state.active then return false end
		if ghost and not state.dark then return false end
		local cutsceneAPI = global('cutscene')
		if try(cutsceneAPI and cutsceneAPI.state, 'getCutscene') then return false end
		local g, drawn = global('love').graphics, false
		local shader, depth = nil, 0
		local counted = setmetatable({
			push = function() g.push() depth = depth + 1 end,
			pop = function() g.pop() depth = depth - 1 end,
		}, { __index = g })
		local ok, err = pcall(function()
			local x0, y0, x1, y1 = view_cull.rect(128, global('camera'))
			for _, record in ipairs(state.live) do
				local door = record.door
				-- la trace passe sur tout : jamais sur le joueur, qui voit la porte de près
				local near = not ghost or (state.px and (door.x - state.px) ^ 2
					+ (door.y - state.py) ^ 2 <= barricade.GHOST_RANGE ^ 2
					and not world_layer.near(door.x, door.y, 48))
				-- les planches d'une porte hors de l'écran ne se voient pas
				if #record.planks > 0 and near and door.body
					and door.x > x0 and door.x < x1 and door.y > y0 and door.y < y1 then
					if not drawn then
						drawn = true
						if g.getShader then shader = g.getShader() end
						g.setShader()
						g.setBlendMode('alpha', 'alphamultiply')
					end
					if ghost then
						-- sur le noir : la seule trace, aux couleurs de la vision nocturne
						world_layer.overlay(g, function()
							drawPlanks(counted, record, barricade.GHOST_ALPHA, { 1, 1, 1 })
						end)
					else
						drawPlanks(counted, record, 1, { 1, 1, 1 })
					end
				end
			end
		end)
		while depth > 0 do
			depth = depth - 1
			pcall(g.pop)
		end
		if drawn then
			pcall(g.setColor, 255, 255, 255, 255)
			if shader then pcall(g.setShader, shader) else pcall(g.setShader) end
		end
		if not ok then
			state.drawFailed = true
			report('dessin impossible : ' .. tostring(err))
			return false
		end
		return drawn
	end

	local function applyDrawing()
		if state.applied or state.drawFailed or state.time < (state.drawRetry or 0) then return end
		state.drawRetry = state.time + 1
		local renderer = global('priorityRenderer')
		if not (renderer and renderer.add and renderer.remove) then
			return report('priorityRenderer absent')
		end
		local gameAPI = global('game')
		local base = gameAPI and tonumber(gameAPI.MAIN_FRAMEBUFFER_PRIORITY) or barricade.BASE_PRIORITY
		state.renderer = renderer
		state.objects = { { draw = function() api:drawFrame(false) end },
			{ draw = function() api:drawFrame(true) end } }
		for i, depth in ipairs({ barricade.DEPTH, base + barricade.GHOST_OFFSET }) do
			local ok, err = pcall(renderer.add, renderer, state.objects[i], depth)
			if not ok then
				api:detach()
				return report('priorityRenderer:add : ' .. tostring(err))
			end
		end
		state.applied = true
	end

	function api:detach()
		for _, object in ipairs(state.objects or {}) do
			pcall(state.renderer.remove, state.renderer, object)
		end
		state.objects, state.renderer, state.applied = nil, nil, false
	end

	-- -----------------------------------------------------------------------
	-- Cycle de vie
	-- -----------------------------------------------------------------------

	--- Les portes parmi tous les objets de la carte (près de 11 000 sur ANTIDOTE, relus à chaque
	-- recherche de chemin : jusqu'à 10 ms sur une image). Refaite si la liste change.
	local function doorsOf(objects)
		if not objects then return nil end
		local kept = state.doorList
		if kept and kept.from == objects and kept.count == #objects and state.time < kept.untilTime then
			return kept.list
		end
		local list = {}
		for _, object in ipairs(objects) do
			if type(object) == 'table' and DOOR_CLASSES[object.class] then list[#list + 1] = object end
		end
		state.doorList = { from = objects, count = #objects, list = list, untilTime = state.time + 5 }
		return list
	end

	local function step(dt, ctx)
		state.time = state.time + dt
		state.unattended, state.active = 0, true
		state.dark, state.goggles = ctx.dark == true, ctx.goggles == true
		state.stayOut = ctx.stayOut == true
		state.story, state.sealed, state.mapID = ctx.story == true, ctx.sealed == true, ctx.mapID
		state.px, state.py = centerOf(ctx.player)
		state.attachIn = state.attachIn - dt
		if state.attachIn <= 0 then
			state.attachIn, state.members = 0.5, {} -- oublie les morts
		end
		state.present, state.doors, state.now = {}, doorsOf(ctx.doors), ctx.now
		for _, z in ipairs(ctx.zombies or {}) do
			if z.actor then
				state.present[z.actor] = true
				if state.members[z.actor] ~= z then api:attach(z) end
			end
		end
		followWave(ctx.wave)
		unaim() -- reposé ci-dessous pour ceux qui attaquent encore
		local drawn, why = pcall(door_breach.update, dt)
		if not drawn then report('éclats : ' .. tostring(why)) end
		stepLurch()
		stepDetours()
		stepSeek(dt, ctx)
		local kept = {}
		for _, record in ipairs(state.live) do
			if stepRecord(record, dt) then
				kept[#kept + 1] = record
				hold(record)
			else
				dropAll(record)
				record.live = false
			end
		end
		state.live = kept
		for _, record in ipairs(kept) do
			if (record.forced or barricade.isShut(record.door))
				and (record.releasedUntil or 0) <= state.time then
				for _, entry in pairs(record.attackers) do aimAt(record, entry) end
			end
		end
		hookKey()
		updatePrompt()
		applyDrawing()
		door_breach.draw()
	end

	--- Une image. ctx = { zombies, player, wave (nil sans vagues), dark, goggles }
	function api:update(dt, ctx)
		if state.failed or cfg.enabled ~= true or not finite(dt) or dt < 0 then return false end
		local ok, err = pcall(step, dt, ctx or {})
		if not ok then api:fail('mise à jour : ' .. tostring(err)) end
		return ok
	end

	--- Panne : la nouveauté s'arrête seule jusqu'à la prochaine partie.
	function api:fail(why)
		report(why)
		state.active, state.failed = false, true
		pcall(unaim)
		pcall(unhookKey)
		pcall(hidePrompt)
		for _, record in pairs(state.records) do pcall(settleDamage, record, true) end
		for _, z in pairs(state.members) do z.doorGoal, z.lurch = nil, nil end
		for z in pairs(state.lurching) do z.doorGoal, z.lurch = nil, nil end
		state.live = {}
	end

	--- Nouvelle partie, mort du joueur, changement de carte, mutator décoché :
	-- planches, points, touche, aide et dessin disparaissent. Idempotent.
	function api:reset()
		pcall(unaim)
		pcall(unhookKey)
		pcall(hidePrompt)
		for _, record in pairs(state.records) do pcall(settleDamage, record, true) end
		for _, z in pairs(state.members) do z.doorGoal, z.lurch = nil, nil end
		for z in pairs(state.lurching) do z.doorGoal, z.lurch = nil, nil end
		api:detach()
		state = fresh()
		return true
	end
	api.restore = api.reset

	function api:configure(newCfg, newDeps)
		merge(cfg, newCfg)
		merge(deps, newDeps)
	end

	--- Planches trouvées (scripts/scavenge.lua). @return le nombre reçu
	function api:givePlanks(count) return addPlanks(count) end

	function api:planksOn(door)
		local record = state.records[door]
		return record and #record.planks or 0
	end
	function api:getState() return state end

	return api
end

-- Singleton paresseux ; des arguments ultérieurs complètent ses réglages.
local default = nil
function barricade.get(cfg, deps)
	if not default then
		default = barricade.new(cfg, deps)
	elseif cfg or deps then
		default:configure(cfg, deps)
	end
	return default
end

return barricade
