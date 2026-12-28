-- DEAD SIGNAL — mutator « Debug » sur ANTIDOTE : sauter d'une séquence à l'autre.
--
-- Page suivante / Page précédente. Chaque saut remet l'histoire comme si l'on avait joué
-- jusque-là : scènes passées (et leurs déclencheurs), cartes d'accès, égouts, compte à
-- rebours. La scène de la séquence d'arrivée et les suivantes redeviennent jouables.
-- La flèche, les hordes en réserve et la radio suivent d'elles-mêmes les scènes passées.
--
-- Les positions viennent de antidote_data.lua (thoughts, guide.stages, floors.links) ; une
-- séquence dont la donnée manque est simplement absente de la liste.
--
-- Sauvegardes : aucune n'est déclenchée (la sauvegarde automatique de l'antidote est notée
-- faite, radio.SAVED). Les cartes et les « facts » sont changés sur une COPIE des tables du
-- joueur : celles que la sauvegarde en mémoire partage ne bougent pas.
--
-- Non fait : les objectifs affichés par le jeu ne sont pas avancés (les finir par code peut
-- accorder des sauvegardes), ni les cartes au sol, portes et hordes déjà déplacées remises.
--
-- API du jeu (_reference/api_dump/game) : player_controller.lua, addKey (src 1764) /
-- removeKey (src 1770) / keys ; cutscene.lua playedCutsceneIDs (src 911) ;
-- dialogue_handler.lua allPlayedDialogue (src 434) ; objects/trigger_area.lua setTriggered
-- (src 161 : un booléen vaut toujours « déclenché », d'où 0 et 1). Touches : key_binds.lua
-- n'affecte ni pageup ni pagedown (tools/tests/test_real_bench_keys.lua).
local debug_jump = {}

local antidote = require('scripts/antidote')
local log = require('scripts/log')

debug_jump.NEXT, debug_jump.PREVIOUS = 'pagedown', 'pageup'
debug_jump.INPUT_DEPTH = 390
debug_jump.CARDS = { 'acces', 'quartiers', 'technique', 'labo', 'evacuation' }
debug_jump.SAVED = 'ds_antidote_sauve' -- radio.SAVED
debug_jump.INJECTED = 'ds_adrenaline'  -- sewer_story.DONE
debug_jump.SNAP = 40                   -- cellules : recherche d'une case libre autour du point
debug_jump.BESIDE = 32                 -- px à côté de Steve, où la carte fait apparaître Sean

local state = nil -- { owner, world, handler, index, pending, quads, plan, view }

local function dlog(msg) log.write('[Debug] ' .. tostring(msg)) end
local function tr(key, default) return _T and _T(key, default) or default end

-- ---------------------------------------------------------------------------
-- Les séquences
-- ---------------------------------------------------------------------------
local function find(list, field, value)
	for _, entry in ipairs(list or {}) do
		if entry[field] == value then return entry end
	end
end

local function thought(data, scene)
	local t = find(data.thoughts, 'scene', scene)
	if t then return (t.x0 + t.x1) / 2, (t.y0 + t.y1) / 2 end
end

local function link(data, name)
	local l = find(data.floors and data.floors.links, 'name', name)
	if l then return l.x, l.y end
end

local function stage(data, scene)
	local s = find(data.guide and data.guide.stages, 'scene', scene)
	if s then return s.x, s.y end
end

local function besideSteve(data)
	local x, y = stage(data, 'ds_soin')
	if x then return x + debug_jump.BESIDE, y end
end

-- Dans l'ordre de l'histoire. scene : celle que l'arrivée (ou la suite immédiate) joue ;
-- passée pour toutes les séquences d'après. card : carte en main à partir d'ici.
-- also : marques passées avec la scène.
debug_jump.STEPS = {
	{ key = 'ds_seq_start', name = 'Start', at = besideSteve },
	{ key = 'ds_seq_pileup', name = 'Pile-up', scene = 'ds_carambolage' },
	{ key = 'ds_seq_downtown', name = 'Downtown', scene = 'ds_centre' },
	{ key = 'ds_seq_roadblock', name = 'Army roadblock', scene = 'ds_barrage' },
	{ key = 'ds_seq_bridge', name = 'Bridge', scene = 'ds_pont' },
	{ key = 'ds_seq_camp', name = 'Army camp', scene = 'ds_camp' },
	{ key = 'ds_seq_base', name = 'Base', scene = 'ds_perimetre' },
	{ key = 'ds_seq_ground', name = 'Ground floor', scene = 'ds_bunker', card = 'acces' },
	{ key = 'ds_seq_level1', name = 'Level -1', card = 'quartiers',
		at = function(d) return link(d, 'descend_1') end },
	{ key = 'ds_seq_level2', name = 'Level -2', card = 'technique',
		at = function(d) return link(d, 'descend_2') end },
	{ key = 'ds_seq_level3', name = 'Level -3', card = 'labo', scene = 'ds_niveau3',
		at = function(d) return link(d, 'descend_3') end },
	{ key = 'ds_seq_antidote', name = 'Antidote', scene = 'ds_antidote',
		at = function(d) return stage(d, 'ds_antidote') end },
	{ key = 'ds_seq_armory', name = 'Armory, security post', card = 'evacuation', scene = 'ds_securite',
		at = function(d) return link(d, 'monte_charge') end },
	{ key = 'ds_seq_sewers', name = 'Sewers entrance',
		also = debug_jump.INJECTED, at = function(d) return link(d, 'descente_egouts') end },
	{ key = 'ds_seq_station', name = 'Water treatment station', scene = 'ds_station' },
	{ key = 'ds_seq_exit', name = 'Sewers exit', scene = 'ds_retour',
		at = function(d) return link(d, 'sortie_egouts') end },
	{ key = 'ds_seq_steve', name = 'Back to Steve', scene = 'ds_soin', at = besideSteve },
}

--- Séquences dont la position existe dans ces données, avec ce qui les précède.
-- @return { { key, name, x, y, scene, played = { scènes passées }, cards = { cartes } } }
function debug_jump.sequences(data)
	local list, played, cards = {}, { 'ds_intro' }, {}
	for _, step in ipairs(debug_jump.STEPS) do
		if step.card then cards[#cards + 1] = step.card end
		local x, y
		if step.at then x, y = step.at(data) else x, y = thought(data, step.scene) end
		if x then
			local entry = { key = step.key, name = step.name, scene = step.scene, x = x, y = y,
				played = {}, cards = {} }
			for i, id in ipairs(played) do entry.played[i] = id end
			for i, id in ipairs(cards) do entry.cards[i] = id end
			list[#list + 1] = entry
		end
		played[#played + 1] = step.scene
		played[#played + 1] = step.also
	end
	return list
end

--- Case libre la plus proche, hors des escaliers (ils emmèneraient aussitôt ailleurs).
function debug_jump.freeSpot(plan, links, x, y)
	local cell, cx, cy = plan.cell, math.floor(x / plan.cell), math.floor(y / plan.cell)
	local function stairs(px, py)
		for _, l in ipairs(links or {}) do
			if px >= l.x0 - cell and px < l.x1 + cell and py >= l.y0 - cell and py < l.y1 + cell then return true end
		end
		return false
	end
	local best, bx, by
	for r = 0, debug_jump.SNAP do
		if best and r * r > best then break end
		for dy = -r, r do
			for dx = -r, r do
				local gx, gy = cx + dx, cy + dy
				local i = gy * plan.w + gx
				if math.max(math.abs(dx), math.abs(dy)) == r and gx >= 0 and gx < plan.w
					and plan.free[i] and not plan.near[i] then
					local px, py = (gx + 0.5) * cell, (gy + 0.5) * cell
					local gap = dx * dx + dy * dy
					if (not best or gap < best) and not stairs(px, py) then best, bx, by = gap, px, py end
				end
			end
		end
	end
	if not best then return x, y end
	-- Le point demandé est lui-même dans la case trouvée : le garder.
	if best == 0 then return x, y end
	return bx, by
end

-- ---------------------------------------------------------------------------
-- État de l'histoire
-- ---------------------------------------------------------------------------
local function copy(t)
	local out = {}
	for k, v in pairs(t or {}) do out[k] = v end
	return out
end

local function has(list, value)
	for _, v in ipairs(list) do if v == value then return true end end
	return false
end

local function unplay(id)
	local ids = cutscene.playedCutsceneIDs
	for i = #(ids or {}), 1, -1 do
		if ids[i] == id then table.remove(ids, i) end
	end
	-- Ses répliques aussi, sinon elles ne seraient pas redites.
	local said = dialogueHandler and dialogueHandler.allPlayedDialogue
	local prefix = '^' .. (id == 'ds_intro' and 'ds_depart' or id) .. '_%d+$'
	for key in pairs(copy(said)) do
		if tostring(key):find(prefix) then said[key] = nil end
	end
end

--- Déclencheur consommé ou rendu. 0 et 1 : setTriggered prend tout booléen pour « oui ».
local function setTriggers(world, id, done)
	for _, object in ipairs(world and world.objects or {}) do
		if object.class == 'cutscene_trigger' and object.cutsceneID == id and object.setTriggered then
			local was = (tonumber(object.triggered) or 0) > 0
			object:setTriggered(done and 1 or 0)
			-- Le jeu retire un déclencheur unique consommé des objets mis à jour.
			if was and not done and object.oneTime then pcall(game.addDynamicObject, object) end
		end
	end
end

local function setStory(world, seq)
	local all = { 'ds_intro', debug_jump.INJECTED }
	for _, step in ipairs(debug_jump.STEPS) do all[#all + 1] = step.scene end
	for _, id in ipairs(all) do
		local done = has(seq.played, id)
		if done then cutscene:addPlayedCutsceneID(id) else unplay(id) end
		setTriggers(world, id, done)
	end
	-- Dites et prises dans la scène du centre de sécurité : à redire et à reprendre avec elle.
	if not has(seq.played, 'ds_securite') then
		unplay('ds_hallucinations')
		unplay('ds_mg_taken')
	end
	-- Jamais de sauvegarde automatique après un saut.
	cutscene:addPlayedCutsceneID(debug_jump.SAVED)
end

local function setCards(player, seq)
	player.keys = copy(player.keys)
	for _, id in ipairs(debug_jump.CARDS) do
		local wanted, owned = has(seq.cards, id), player:hasKey(id)
		if wanted and not owned then
			player:addKey(id, state.quads[id])
		elseif owned and not wanted then
			player:removeKey(id)
		end
	end
end

--- Image de chaque carte, lue tant qu'elle est au sol : comme en la ramassant.
local function readQuads(world)
	local quads = {}
	for _, object in ipairs(world and world.objects or {}) do
		if object.keyID then quads[object.keyID] = object.quad end
	end
	return quads
end

local function setSewers(owner, seq)
	local injected = has(seq.played, debug_jump.INJECTED)
	if owner.siege then require('scripts/armory_siege').reset(owner) end
	local sewers = owner.sewers
	if not sewers or (injected and sewers.injected) then return end
	require('scripts/sewer_story').stop(owner)
	if sewers.injected then require('scripts/global_mode').applyAmbiance() end
end

--- Le compte de Steve repart de tout le temps tant que l'antidote n'est pas pris.
local function setTimer(owner, player, seq)
	require('scripts/steve_timer').stop(owner)
	if has(seq.played, 'ds_antidote') then return end
	player.facts = copy(player.facts)
	player.facts.ds_steve_back, player.facts.ds_steve_back_grace = nil, nil
end

local function refusal(player)
	if not player or (player.isDead and player:isDead()) then return 'mort' end
	if cutscene.state:getCutscene() then return 'cinématique' end
	if require('scripts/intro').isOpen() then return 'introduction' end
	if not require('scripts/floors').WALKING[player.state and player.state.id] then return 'action en cours' end
end

--- Séquence où la partie en est d'elle-même : la dernière dont la scène est passée, ou
-- l'étage -1 / -2, qui n'ont pas de scène, quand le joueur s'y trouve.
local function reached(list, player)
	local floor = require('scripts/floors').of(player:getCenter())
	local here = floor == 2 and 'ds_seq_level1' or floor == 3 and 'ds_seq_level2'
	local last = 1
	for i, seq in ipairs(list) do
		if seq.key == here then return i end
		if seq.scene and cutscene:hasPlayedCutsceneID(seq.scene) then last = i end
	end
	return last
end

local function jump(owner, delta)
	local player, world = getPlayerActor(), game.worldObject
	local why = refusal(player)
	if why then
		require('scripts/hud').message(tr('ds_seq_wait', 'Not now: finish the current action first'), 3)
		return dlog('saut refusé : ' .. why)
	end
	local data = require('scripts/antidote_data')
	local list = debug_jump.sequences(data)
	-- Depuis le dernier saut, ou plus loin si l'on a marché depuis.
	local current = math.max(state.index or 1, reached(list, player))
	local index = math.max(1, math.min(#list, current + delta))
	local seq = list[index]
	state.plan = state.plan or require('scripts/guide').new(data.guide)
	local x, y = debug_jump.freeSpot(state.plan, data.floors and data.floors.links, seq.x, seq.y)

	pcall(function() dialogueHandler:removeMobileDialogues() end)
	setSewers(owner, seq)
	setStory(world, seq)
	setCards(player, seq)
	setTimer(owner, player, seq)
	if owner.floors then owner.floors.trip, owner.floors.followers = nil, {} end
	owner.farWait = 0 -- les lointains et les réserves tout de suite
	player:setPos(x, y)
	camera:clearCameraApproachActions()
	camera:setPosition(x, y, true, true)

	state.index, state.total, state.name = index, #list, tr(seq.key, seq.name)
	require('scripts/hud').message(string.format('%d/%d  %s', index, #list, state.name), 3)
	dlog('séquence ' .. index .. '/' .. #list .. ' : ' .. seq.name .. ' @ ' .. math.floor(x) .. ',' .. math.floor(y))
end

-- ---------------------------------------------------------------------------
-- Aide à l'écran, touches, vie
-- ---------------------------------------------------------------------------
-- L'invite du jeu, en bas à gauche. Une touche n'est montrée que si le saut peut se faire.
local invites = require('scripts/key_prompts').new('sequences')

local function help()
	if refusal(getPlayerActor()) then return invites:show({}) end
	local title = 'DEBUG'
	if state.index then title = title .. string.format('  %d/%d %s', state.index, state.total, state.name) end
	invites:show({ { screen = 'left', rows = {
		{ false, title },
		{ 'PGUP', tr('ds_seq_prev', 'Previous sequence') },
		{ 'PGDN', tr('ds_seq_next', 'Next sequence') },
	} } })
end

local function start(owner)
	state = { owner = owner, world = game.worldObject, quads = readQuads(game.worldObject) }
	state.handler = {
		handleKeyPress = function(_, key)
			if key ~= debug_jump.NEXT and key ~= debug_jump.PREVIOUS then return false end
			-- Le saut se fait à la prochaine image de jeu, jamais au milieu d'un événement.
			if state then state.pending = key == debug_jump.NEXT and 1 or -1 end
			return true
		end,
		handleKeyRelease = function() return false end,
	}
	inputService:addHandler(state.handler, debug_jump.INPUT_DEPTH)
	pcall(function()
		translation.addBulk('fr', {
			ds_seq_prev = 'Séquence précédente', ds_seq_next = 'Séquence suivante',
			ds_seq_wait = 'Pas maintenant : finissez d abord l action en cours',
			ds_seq_start = 'Départ', ds_seq_pileup = 'Carambolage', ds_seq_downtown = 'Centre-ville',
			ds_seq_roadblock = 'Barrage de l armée', ds_seq_bridge = 'Pont', ds_seq_camp = 'Camp militaire',
			ds_seq_base = 'Base', ds_seq_ground = 'Rez-de-chaussée', ds_seq_level1 = 'Niveau -1',
			ds_seq_level2 = 'Niveau -2', ds_seq_level3 = 'Niveau -3', ds_seq_antidote = 'Antidote',
			ds_seq_armory = 'Armurerie, poste de sécurité', ds_seq_sewers = 'Début des égouts',
			ds_seq_station = 'Station de dépollution', ds_seq_exit = 'Sortie des égouts',
			ds_seq_steve = 'Retour chez Steve',
		})
	end)
end

--- Fin du mode Debug ou de la partie : la touche est rendue. Idempotent.
function debug_jump.stop()
	if not state then return end
	local handler = state.handler
	state = nil
	invites:clear()
	pcall(function() inputService:removeHandler(handler) end)
end

--- Une image, mode Debug actif. Une panne ne touche ni à la partie ni à l'immortalité.
function debug_jump.update(owner)
	if not antidote.isMap(owner.currentMapID) then return debug_jump.stop() end
	local ok, err = pcall(function()
		if state and (state.owner ~= owner or state.world ~= game.worldObject) then debug_jump.stop() end
		if not state then start(owner) end
		local delta = state.pending
		state.pending = nil
		if delta then jump(owner, delta) end
		local shown, why = pcall(help)
		if not shown and why ~= debug_jump.helpError then
			debug_jump.helpError = why
			dlog('aide ERREUR : ' .. tostring(why))
		end
	end)
	if not ok and err ~= debug_jump.lastError then
		debug_jump.lastError = err
		dlog('séquences ERREUR : ' .. tostring(err))
	end
end

return debug_jump
