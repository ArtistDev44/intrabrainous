-- DEAD SIGNAL — la horde qui converge vers le centre de sécurité de l'armurerie (ANTIDOTE).
--
-- Pendant la scène ds_securite, la caméra de secours montre la cour : la horde qui y attendait
-- (tools/map_antidote/antidote/bunker.py) marche vers l'armurerie, puis presse la porte blindée
-- et la frappe tant que Sean est dans la pièce. Il part par les égouts : ils sont relâchés.
--
-- Deux règles du jeu rendaient cette horde absente de l'écran, et il faut les lever pendant
-- la scène (_reference/api_dump) :
--   - au début d'une cinématique, world:sanitiseCutsceneNPCs retire les PNJ de la liste
--     active : ils restent figés. world:addActiveNPC les y remet ;
--   - un PNJ n'est dessiné que dans le champ de vision du joueur, et la porte est fermée.
--     player:forceObjectLOS le montre, player:unforceObjectLOS le rend à la règle.
-- Les premiers partent déjà collés à la porte : chaque vue en montre dès la première image.
--
-- Rien ne peut bloquer ni tuer :
--   - les assiégeants restent « aux aguets » pour le mod (z.senses) : ni coup, ni crachat, ni
--     explosion, ni encerclement ; seuls marcheurs, coureurs et colosses en sont ;
--   - la porte blindée refuse tout infecté. Sans cela le jeu la leur ouvre : keycard_door
--     verifyKeycard rend vrai à tout ce qui n'est pas le joueur ;
--   - aucun infecté n'est créé, rien n'est ajouté à la sauvegarde ;
--   - un assiégeant blessé ou alerté redevient un zombie ordinaire.
-- Données : antidote_data.lua, siege (tools/map_antidote/antidote/siege.py).
local armory_siege = {}

local antidote = require('scripts/antidote')
local antidote_alert = require('scripts/antidote_alert')
local horde_ai = require('scripts/horde_ai')
local hud = require('scripts/hud')
local log = require('scripts/log')

armory_siege.SCENE = 'ds_securite'
armory_siege.DOOR_KEY = 'blindage'
armory_siege.CLASSES = { normal = true, sprinter = true, tank = true }
armory_siege.INTERVAL = 0.5          -- s entre deux passages sur les assiégeants
armory_siege.PRESSED = 34            -- px : arrivé à sa place
armory_siege.REACH = 56              -- px de la porte : il la frappe
armory_siege.BANG = { 0.9, 2.1, 1.4, 3 } -- s entre deux coups entendus, à tour de rôle
armory_siege.CAMERA_TEXT = 'Backup camera, yard: they are all heading for the armory'
armory_siege.DOOR_TEXT = 'They are at the door. It holds.'

local function dlog(msg) log.write('[Siege] ' .. tostring(msg)) end

local function data()
	local ok, all = pcall(require, 'scripts/antidote_data')
	return ok and all.siege or nil
end

local function inside(r, x, y) return x >= r.x0 and x < r.x1 and y >= r.y0 and y < r.y1 end

local function currentScene()
	local scene = cutscene.state:getCutscene()
	return scene and (scene.configID or scene.id) or nil
end

local function text(key, fallback) return _T and _T(key, fallback) or fallback end

--- La porte blindée de la carte, qui ne laisse passer aucun infecté. Surcharges sur l'objet
-- seul : le jeu ne les sauvegarde pas. La cinématique ouvre par doInteractDoor, non touché.
local function guardDoor(world)
	for _, door in ipairs(world and world.objects or {}) do
		if door.class == 'keycard_door' and door.key == armory_siege.DOOR_KEY then
			if not door.__dsSealed then
				door.__dsSealed = true
				for _, name in ipairs({ 'verifyKeycard', 'getCanBash', 'interactDoor', 'interactDoorBash' }) do
					local original = door[name]
					if type(original) == 'function' then
						door[name] = function(self, who, ...)
							if who and not who.PLAYER then return false end
							return original(self, who, ...)
						end
					end
				end
			end
			return door
		end
	end
end

--- Le jeu et barricade.lua posent leurs propres enveloppes : celle-ci ne retient que la porte.
local function keepOff(npc, door)
	if npc.__dsSiegeDoor then return end
	npc.__dsSiegeDoor = true
	local scan, should = npc.scanForDoorInPath, npc.shouldInitDoorTask
	if type(scan) == 'function' then
		npc.scanForDoorInPath = function(self, ...)
			local found = scan(self, ...)
			if found == door then return nil end
			return found
		end
	end
	if type(should) == 'function' then
		npc.shouldInitDoorTask = function(self, other, ...)
			if other == door then return false end
			return should(self, other, ...)
		end
	end
end

--- Ceux de la cour : en réserve autour d'elle ou déjà là, encore calmes.
local function candidates(owner, court)
	local list, spots = {}, {}
	for _, reserve in ipairs(antidote.reserves(owner.currentMapID)) do
		for id, spot in pairs(reserve.spots) do
			if inside(court, spot[1], spot[2]) then spots[id] = true end
		end
	end
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		if npc and z.converted and z.senses and armory_siege.CLASSES[z.category]
			and not (npc.isDead and npc:isDead()) then
			local id = antidote.idOf(npc)
			local x, y = horde_ai.canonicalPlayerPos(npc)
			-- Selon la difficulté, une partie de la horde ne sort jamais de sa salle.
			if x and (inside(court, x, y) or spots[id] and antidote_alert.releases(owner, id)) then
				list[#list + 1] = z
			end
		end
	end
	table.sort(list, function(a, b) return tostring(antidote.idOf(a.actor)) < tostring(antidote.idOf(b.actor)) end)
	return list
end

--- La caméra de secours les montre malgré la porte fermée ; sinon, règle du jeu.
local function show(entry, visible)
	local npc, player = entry.z.actor, getPlayerActor and getPlayerActor() or nil
	if not npc or not player or (entry.shown or false) == visible then return end
	local method = visible and player.forceObjectLOS or player.unforceObjectLOS
	if not method then return end
	local ok, err = pcall(method, player, npc)
	if ok then entry.shown = visible else dlog('vue : ' .. tostring(err)) end
end

--- Cinématique en cours : visibles, et de nouveau parmi les PNJ que le jeu fait vivre.
local function stage(state, world, watching)
	for _, entry in ipairs(state.list) do
		local npc = entry.z.actor
		if watching and npc and world.addActiveNPC then
			local ok, err = pcall(world.addActiveNPC, world, npc) -- sans effet s'il y est déjà
			if not ok then dlog('activation : ' .. tostring(err)) end
		end
		show(entry, watching)
	end
end

local function release(owner, entry)
	local z = entry.z
	z.besieger = nil
	pcall(show, entry, false)
	if not z.senses or not z.actor then return end
	z.actor.__dsSenses, z.actor.__dsAtContact = true, nil
	if owner.setZombiePace then owner:setZombiePace(z.actor, z.category, z.wave, false) end
	horde_ai.glueCalm(z.actor)
end

local function releaseAll(owner, state)
	for _, entry in ipairs(state.list or {}) do release(owner, entry) end
	state.list = {}
end

--- Recrute la horde et la pose à ses départs. Aussi en reprenant une partie : la porte close
-- cache la cour, et certains attendent encore dans leur réserve, à l'autre bout de la carte.
local function begin(owner, state, cfg)
	local list = candidates(owner, cfg.court)
	if #list == 0 then return false end
	state.list = {}
	for i = 1, math.min(#list, #cfg.press) do
		local z = list[i]
		local npc, start = z.actor, cfg.start[i]
		z.besieger, z.held = true, true
		npc.__dsDormant, npc.__dsSenses = false, false
		keepOff(npc, state.door)
		if start then npc:setStartPos(start[1], start[2]) end
		if owner.setZombiePace then owner:setZombiePace(npc, z.category, z.wave, false) end
		state.list[i] = { z = z, goal = cfg.press[i] }
	end
	state.on, state.wait, state.bang, state.beat = true, 0, 0, 0
	dlog(#state.list .. ' infectes marchent vers l\'armurerie')
	return true
end

--- Fait marcher un assiégeant vers sa place, puis frapper. @return vrai s'il est à la porte
local function march(owner, entry, cfg)
	local npc, goal = entry.z.actor, entry.goal
	if horde_ai.isPhysicalState(horde_ai.stateID(npc)) then return false end
	local x, y = horde_ai.canonicalPlayerPos(npc)
	if not x then return false end
	local door = cfg.door
	local arrived = (x - goal[1]) ^ 2 + (y - goal[2]) ^ 2 <= armory_siege.PRESSED ^ 2
	local close = (x - door[1]) ^ 2 + (y - door[2]) ^ 2 <= armory_siege.REACH ^ 2
	npc.__dsDormant, npc.__dsSenses, npc.__dsAtContact = false, false, (arrived or close) or nil
	pcall(function()
		if npc.setCanUsePath then npc:setCanUsePath(true) end
		if horde_ai.stateID(npc) ~= 'goon_alert' then
			npc:setState(npc:getStateObject(npc.ALERT_STATE or 'goon_alert'))
		end
	end)
	if not (arrived or close) then
		local retry = horde_ai.gluePathWatch(npc, owner.gameTime or 0, armory_siege.INTERVAL, 3)
		horde_ai.glueSetDestCached(npc, goal[1], goal[2], retry)
		return false
	end
	pcall(function()
		if npc.setTargetViewAngleOverride then
			npc:setTargetViewAngleOverride(math.deg(math.atan2(door[2] - y, door[1] - x)) % 360)
		end
		if close and npc.canPerformMelee and npc:canPerformMelee() and npc:canMelee() then npc:performMelee('immediate') end
	end)
	return true
end

local function tick(owner, state, cfg)
	local alive = {}
	for _, z in ipairs(owner.zombies or {}) do alive[z] = true end
	local pressing = 0
	for i = #state.list, 1, -1 do
		local entry = state.list[i]
		local npc = entry.z.actor
		if not alive[entry.z] or not npc or (npc.isDead and npc:isDead()) or not entry.z.senses then
			release(owner, entry)
			table.remove(state.list, i)
		elseif march(owner, entry, cfg) then
			pressing = pressing + 1
		end
	end
	state.pressing = pressing
end

--- Les coups sur la porte, entendus de l'intérieur.
local function bangs(state, cfg, dt)
	if (state.pressing or 0) < 1 then return end
	state.bang = state.bang - dt
	if state.bang > 0 then return end
	state.beat = state.beat % #armory_siege.BANG + 1
	state.bang = armory_siege.BANG[state.beat]
	local ok, err = pcall(function() sound:playWorld('door_bash', nil, cfg.door[1], cfg.door[2]) end)
	if not ok then dlog('son : ' .. tostring(err)) end
end

local function step(owner, state, cfg, dt)
	local player = getPlayerActor()
	local world = game and game.worldObject
	if not player or not world then return end
	if state.world ~= world then state.world, state.door = world, guardDoor(world) end
	-- Sans la porte, rien : on n'enverrait pas des infectés dans la pièce.
	if not state.door or state.over then return end
	local scene = currentScene()
	local watching = scene == armory_siege.SCENE
	local here = inside(cfg.armory, player:getCenter())
	if not state.on then
		if not watching and not cutscene:hasPlayedCutsceneID(armory_siege.SCENE) then return end
		if not watching and not here then state.over = true return end
		if not begin(owner, state, cfg) then return end
		if watching then hud.message(text('ds_siege_camera', armory_siege.CAMERA_TEXT), 6, nil, { danger = true }) end
		state.announce = watching
	elseif not watching and not here then
		releaseAll(owner, state)
		state.over = true
		return
	end
	stage(state, world, watching)
	state.wait = state.wait - dt
	if state.wait <= 0 then
		state.wait = armory_siege.INTERVAL
		tick(owner, state, cfg)
	end
	bangs(state, cfg, dt)
	if state.announce and not watching and (state.pressing or 0) > 0 then
		state.announce = false
		hud.message(text('ds_siege_door', armory_siege.DOOR_TEXT), 4, nil, { danger = true })
	end
end

--- Une image de jeu. owner : le contrôleur. Une panne relâche la horde ; la porte reste close.
function armory_siege.update(owner, dt)
	if not antidote.isMap(owner.currentMapID) then return end
	local cfg = data()
	if not cfg then return end
	if not owner.siege then
		owner.siege = { list = {} }
		local ok, err = pcall(require, 'localization/siege')
		if not ok then dlog('textes anglais seulement : ' .. tostring(err)) end
	end
	local state = owner.siege
	if state.failed then return end
	local ok, err = pcall(step, owner, state, cfg, dt)
	if ok then return end
	state.failed = true
	pcall(releaseAll, owner, state)
	dlog('ERREUR, abandonné : ' .. tostring(err))
end

--- Saut du mode Debug : la horde est relâchée et tout reprend à zéro.
function armory_siege.reset(owner)
	if owner.siege then pcall(releaseAll, owner, owner.siege) end
	owner.siege = nil
end

--- Fin de la partie en cours, ou nouveau chargement.
function armory_siege.stop(owner)
	local state = owner.siege
	owner.siege = nil
	for _, entry in ipairs(state and state.list or {}) do entry.z.besieger = nil end
end

return armory_siege
