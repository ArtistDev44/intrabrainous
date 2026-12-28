-- DEAD SIGNAL — écraser un zombie à terre.
--
-- Tout près d'un zombie effondré (scripts/downed.lua), l'invite du jeu demande la touche du
-- coup au corps à corps (manette : X) : il meurt sans munition, de sa mort normale (score,
-- butin, vague), et le coup du jeu ne part pas. Un faux mort qui n'a pas bougé n'a pas
-- d'invite ; le QTE de scripts/shove.lua passe avant. Réglages : config.downed.stomp.
local stomp = {}

local config = require('scripts/config')
local log = require('scripts/log')
local zombie_anim = require('scripts/zombie_anim')
local downed = require('scripts/downed')
local shove = require('scripts/shove')
local bite = require('scripts/bite')

stomp.INPUT_DEPTH = 8990 -- après la morsure (9000) et le QTE (9010), avant le jeu

local owned, handler
local target         -- le zombie que l'invite désigne
local prompt, anchor -- l'élément du jeu et le point du monde qu'il suit
local wait = 0       -- s avant le prochain coup
local finishing      -- le zombie que le geste du jeu achève

local function cfg() return config.downed.stomp end
local function dlog(msg) log.write('[écraser] ' .. tostring(msg)) end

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

--- À terre, vivant, et qui ne fait plus semblant ?
local function open(npc)
	return downed.isDown(npc) and not downed.isFeigning(npc) and not npc.carried
end

--- Le joueur peut-il frapper maintenant ? Le QTE est prioritaire.
local function able(player)
	return owned ~= nil and player ~= nil and not owned.playerDead and not shove.getState()
		and not bite.getState() and bite.free(owned, player) and true or false
end

--- Le zombie à terre le plus proche à portée, sans mur entre les deux.
local function nearest(player)
	local px, py = try(player, 'getCenter')
	if not px then return nil end
	local best, bestX, bestY
	local limit = cfg().range ^ 2
	for _, z in ipairs(owned.zombies or {}) do
		local npc = z.actor
		if npc and open(npc) then
			local x, y = try(npc, 'getCenter')
			local d = x and (x - px) ^ 2 + (y - py) ^ 2
			if d and d <= limit and zombie_anim.clearLine(px, py, x, y) then
				best, bestX, bestY, limit = npc, x, y, d
			end
		end
	end
	return best, bestX, bestY
end

-- --- L'invite -----------------------------------------------------------------

local function killPrompt()
	local element = prompt
	if not element then return end
	prompt, anchor = nil, nil
	safely('invite', function()
		if not element.isValid or element:isValid() ~= false then element:kill() end
	end)
end

local function showPrompt(x, y)
	if prompt and prompt.isValid and prompt:isValid() == false then prompt = nil end
	if prompt then
		anchor.x, anchor.y = x, y -- l'élément du jeu suit ce point du monde
		return
	end
	safely('invite', function()
		local element = gui.create('HUDKeyPrompt')
		prompt, anchor = element, { x = x, y = y }
		element:setCommand(keyBinding.COMMANDS.MELEE)
		element:addDepth(playerActor.UI_PROMPTS_DEPTH)
		game.addHUDElement(element)
		element:setCenterObject(anchor, cfg().promptX, cfg().promptY)
		element:setText(_T and _T('ds_stomp_prompt', 'STOMP') or 'STOMP')
	end)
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

--- Achève ce zombie : par le geste du jeu ; à défaut, un coup fatal ordinaire. La mort est
-- dans les deux cas la mort normale du jeu et du mod.
local function kill(npc, player)
	npc.__dsStomped = not cfg().rises or nil -- « Morts qui se relèvent » : pas celui-là
	if gesture(npc, player) then
		finishing = npc
		return
	end
	impact(npc)
	npc.__dsSureKill = true                  -- ni délai de grâce, ni second coup (downed.lua)
	npc.health = 1
	safely('coup', function() npc:takeDamage(100, actor.DAMAGE_TYPE.MELEE, player, nil) end)
	npc.__dsSureKill = nil
	-- le jeu a refusé le coup : la mort quand même
	if downed.isDown(npc) then safely('mort', function() npc:die(player, nil, true) end) end
end

--- La touche est pressée. @return true si elle est prise : le coup du jeu ne part pas
function stomp.press()
	local player = playerNow()
	if not able(player) then return false end
	local npc = nearest(player) -- relu : il a pu se relever depuis la dernière image
	if not npc then return false end
	if wait > 0 then return true end
	wait = cfg().cooldown
	target = nil
	killPrompt()
	kill(npc, player)
	return true
end

-- --- Touches ------------------------------------------------------------------

local function isMelee(key)
	local ok, bound = pcall(function() return keyBinding:getCommandKey(keyBinding.COMMANDS.MELEE) end)
	if not ok or bound == nil then return key == 'c' end
	return (tostring(bound):gsub('%-keyboard$', '')) == (tostring(key):gsub('%-keyboard$', ''))
end

local function onKey(_, key)
	return target ~= nil and isMelee(key) and stomp.press() or false
end

local function onPad(_, a, b)
	local button = type(a) == 'string' and a or b
	return button == 'x' and target ~= nil and stomp.press() or false
end

local function install()
	if handler or not inputService then return end
	handler = {
		INPUT_DEPTH = stomp.INPUT_DEPTH,
		handleKeyPress = onKey,
		handleKeyRelease = function() return false end,
		handleMouseClick = onKey,
		handleMouseWheel = function() return false end,
		onJoyPress = onPad,
	}
	safely('touches', function() inputService:addHandler(handler, stomp.INPUT_DEPTH) end)
end

-- --- Cycle de vie -------------------------------------------------------------

local function step(owner, dt)
	local c = cfg()
	if not (c and c.enabled and config.downed.enabled and owner.mode) then return stomp.reset() end
	owned = owner
	install()
	wait = math.max(0, wait - (dt or 0))
	local player = playerNow()
	if finishing then
		if finishing.dead or finishing.IN_DEATH_QUEUE then
			impact(finishing) -- le coup porte à la fin du geste
			finishing = nil
		elseif not (player and player.state and player.state.target == finishing) then
			finishing.__dsStomped = nil -- geste interrompu
			finishing = nil
		end
	end
	local npc, x, y
	if able(player) then npc, x, y = nearest(player) end
	target = npc
	if c.prompt and npc and wait <= 0 then showPrompt(x, y) else killPrompt() end
end

--- Une image de jeu, après downed.update.
function stomp.update(owner, dt)
	local ok, err = pcall(step, owner, dt)
	if not ok then
		dlog('erreur : ' .. tostring(err))
		target = nil
		killPrompt()
	end
end

--- Partie démontée : plus d'invite ni de touche.
function stomp.reset()
	killPrompt()
	if handler then safely('touches', function() inputService:removeHandler(handler) end) end
	handler, owned, target, wait, finishing = nil, nil, nil, 0, nil
end

--- Essais : le zombie désigné.
function stomp.getTarget() return target end

return stomp
