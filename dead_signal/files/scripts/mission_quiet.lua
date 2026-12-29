-- DEAD SIGNAL — missions de campagne en mode zombie : aucune indication de mission tant
-- qu'il reste un zombie vivant ; une fois tous morts, le jeu retrouve ses flèches.
--
-- Purement visuel : objectifs, fins de mission et sauvegardes ne sont pas touchés.
-- Cinématiques et dialogues non plus. ANTIDOTE, SOURDINE, cachettes, mode Fuite et vagues :
-- rien ne change.
--
-- API du jeu, désassemblage d'Intravenous 2 :
--   MovePositionIndicator : flèches d'objectif, dernier ennemi de neutralize_enemies et point
--     d'extraction (exfiltrate_task), marque au sol comprise ;
--   IngameObjectiveDisplay (setObjective) et IngameObjectiveTaskDisplay (setTask) : suivi à
--     l'écran, liste du menu pause (main_menu:setIngameMenuCreated), temps restant compris ;
--   objective.objectiveStartIndicator : texte de début d'objectif (FadingTextIndicator) ;
--   element:disableRendering() cache et fait ignorer show() (engine/gui.lua), jusqu'à
--     enableRendering().
local campaign = require('scripts/campaign')
local log = require('scripts/log')

local quiet = {}

quiet.FEW = 5          -- à partir de là, un message
quiet.STALL_FEW = 180  -- s sans une mort avec FEW zombies ou moins : la sortie revient
quiet.STALL = 420      -- s sans une mort avec davantage

local CLASSES = { MovePositionIndicator = true, IngameObjectiveDisplay = true,
	IngameObjectiveTaskDisplay = true }
local SETTERS = { IngameObjectiveDisplay = 'setObjective', IngameObjectiveTaskDisplay = 'setTask' }

local state, hiding, muted, failed = {}, false, {}, false
local wrapped = setmetatable({}, { __mode = 'k' })

local function mute(element)
	if not element or element.disabledRendering or not element.disableRendering then return end
	element:disableRendering()
	muted[element] = true
end

--- Rend au jeu ce qui a été masqué. Pendant une cinématique, il le remontrera lui-même.
local function release(gameAPI)
	hiding = false
	local elements = muted
	muted = {}
	local hidden = gameAPI and gameAPI.hudHidden
	for element in pairs(elements) do
		if not element._killPanel then
			if hidden then element.disabledRendering = false else element:enableRendering() end
		end
	end
end

function quiet.reset()
	local ok, err = pcall(release, game)
	if not ok then log.write('[mission] indications non rendues : ' .. tostring(err)) end
	state, failed = {}, false
end

local function eligible(owner)
	return owner.mode == 'global' and owner.currentWorldObj ~= nil
		and owner.features ~= nil and owner.features.zombie == true
		and campaign.isMission(owner.currentMapID) and owner.escape == nil
		and (owner.director == nil or owner.director.inerte == true)
end

local function alive(npc)
	if not npc.isDead then return true end
	local ok, dead = pcall(npc.isDead, npc)
	return not (ok and dead)
end

--- Zombies encore vivants : suivis (à terre compris), corps qui vont se relever, convertis
-- et ds_extra_* du monde. Un zombie que le monde n'a plus ne retient personne.
local function count(owner, world)
	local present, seen, total = nil, {}, 0
	if world then
		present = {}
		for _, npc in ipairs(world) do present[npc] = true end
	end
	local function add(npc)
		if not npc or seen[npc] or (present and not present[npc]) or not alive(npc) then return end
		seen[npc] = true
		total = total + 1
	end
	for _, z in ipairs(owner.zombies or {}) do add(z.actor) end
	for _, body in ipairs(owner.rising and owner.rising.bodies or {}) do add(body.npc) end
	for _, npc in ipairs(world or {}) do
		if npc.__dsConvertedCategory or campaign.isExtra(npc) then add(npc) end
	end
	return total
end

--- Les listes créées pendant la pause sont masquées à leur création.
local function wrapClasses(classTable)
	for name, method in pairs(SETTERS) do
		local class = classTable(name)
		if class and type(class[method]) == 'function' and not wrapped[class] then
			wrapped[class] = true
			local original = class[method]
			class[method] = function(self, ...)
				local result = original(self, ...)
				if hiding then mute(self) end
				return result
			end
		end
	end
end

local DEFAULTS = {
	npcs = function() return require('scripts/global_mode').listEnemyNPCs() end,
	objectives = function() return objectiveHandler and objectiveHandler:getObjectives() end,
	classTable = function(name) return gui and gui.getClassTable and gui.getClassTable(name) end,
	message = function(key)
		local text = key == 'clear' and 'Area clear' or 'Only a few infected left'
		require('scripts/hud').message(_T and _T('ds_mission_' .. key, text) or text, 4)
	end,
}

local function run(owner, dt, deps)
	local gameAPI = deps.game or game
	if not eligible(owner) then
		if next(muted) then release(gameAPI) end
		hiding, state = false, {}
		return
	end
	wrapClasses(deps.classTable or DEFAULTS.classTable)
	local left = count(owner, (deps.npcs or DEFAULTS.npcs)())
	if left > 0 then
		if state.last and left < state.last then
			state.stale, state.gaveUp = 0, nil -- le combat a repris
		else
			state.stale = (state.stale or 0) + dt
		end
		state.seen, state.cleared, state.last = true, nil, left
		if not state.gaveUp and state.stale > (left <= quiet.FEW and quiet.STALL_FEW or quiet.STALL) then
			state.gaveUp = true
			log.write('[mission] ' .. left .. ' zombies introuvables : indications rendues')
		end
	end
	if left > 0 and not state.gaveUp then
		hiding = true
		local hud = gameAPI.hudController
		for _, element in ipairs(hud and hud.elements or {}) do
			if CLASSES[element.class] then mute(element) end
		end
		-- Texte de début : jamais remontré, il serait périmé.
		for _, objective in ipairs((deps.objectives or DEFAULTS.objectives)() or {}) do
			local text = objective.objectiveStartIndicator
			if text and not text._killPanel and not text.disabledRendering and text.disableRendering then
				text:disableRendering()
			end
		end
	elseif hiding or next(muted) then
		release(gameAPI)
	end
	if gameAPI.hudHidden then return end
	local say = deps.message or DEFAULTS.message
	if left == 0 and state.seen and not state.cleared then
		state.cleared = true
		say('clear')
	elseif left > 0 and left <= quiet.FEW and not state.few then
		state.few = true
		say('few')
	end
end

--- À chaque image. Une panne rend au jeu ses indications.
function quiet.update(owner, dt, deps)
	if failed then return end
	local ok, err = pcall(run, owner, dt or 0, deps or {})
	if ok then return end
	log.write('[mission] masquage impossible : ' .. tostring(err))
	pcall(release, (deps and deps.game) or game)
	failed = true
end

return quiet
