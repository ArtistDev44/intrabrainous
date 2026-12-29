-- DEAD SIGNAL — repousser un assaut venu de face, et les plongeons de loin.
--
-- LE QTE ne remplace pas l'attaque : il s'ouvre SUR un coup ou un bond annoncé par
-- scripts/zombie_anim.lua, quand il part dans le cône de vue du joueur. L'élan est allongé à
-- cfg.time, un cercle rouge entoure le joueur, un anneau montre le temps et l'invite du jeu
-- demande la touche du coup au corps à corps (manette : X), comme pour la morsure.
--   réussite : l'ennemi est repoussé et tombe (scripts/downed.lua) ;
--   échec    : le coup du jeu part et blesse ; le joueur peut toujours s'écarter.
-- Aucun verrou : le joueur marche et tire pendant ce temps. Un seul QTE à la fois, puis
-- cfg.recharge secondes sans.
--
-- LE PLONGEON : une part des marcheurs et des sprinteurs se jette de loin (élan long, couloir
-- rouge, cri, visée figée : s'écarter suffit). Raté ou repoussé, il reste au sol.
-- Le mouvement est celui du bond court (zombie_anim.dive).
local config = require('scripts/config')
local log = require('scripts/log')
local zombie_anim = require('scripts/zombie_anim')
local pixel_ring = require('scripts/pixel_ring')
local world_layer = require('scripts/world_layer')
local bite = require('scripts/bite')
local pace = require('scripts/pace')

local shove = {}

shove.INPUT_DEPTH = 9010 -- juste devant la morsure (9000) ; les deux ne sont jamais ouverts ensemble

local cfg = config.shove
local qte            -- { npc, player, kind = 'strike' | 'dive', t, total, pressed }
local ready = 0      -- s avant le prochain QTE
local age, nextDive, check = 0, 0, 0
local rolls = setmetatable({}, { __mode = 'k' })  -- [npc] = sait-il plonger ?
local divers = setmetatable({}, { __mode = 'k' }) -- [npc] = âge avant lequel il ne replonge pas
local owned, handler, fx

shove.rng = math.random -- essais : tirage imposé

local cos, sin, atan2, pi = math.cos, math.sin, math.atan2, math.pi
local max, min, abs = math.max, math.min, math.abs

local function dlog(msg) log.write('[repousser] ' .. tostring(msg)) end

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

local function playSound(name, actor)
	safely('son', function() require('scripts/audio_director').playAt(name, actor) end)
end

local function playerActorNow()
	local ok, p = pcall(function() return getPlayerActor() end)
	return ok and p or nil
end

--- Module « à terre », s'il est là.
local function downedModule()
	local ok, downed = pcall(require, 'scripts/downed')
	return ok and type(downed) == 'table' and downed or nil
end

local function isDown(npc)
	local downed = downedModule()
	if not (downed and downed.isDown) then return false end
	local ok, yes = pcall(downed.isDown, npc)
	return ok and yes and true or false
end

--- L'ennemi s'effondre. Sans scripts/downed.lua : couché sur place, sans frapper.
local function drop(npc, seconds)
	local downed = downedModule()
	if downed and downed.drop then
		local ok, done = pcall(downed.drop, npc, seconds)
		if ok and done then return end
		if not ok then dlog('à terre : ' .. tostring(done)) end
	end
	local x, y = try(npc, 'getCenter')
	zombie_anim.sprawl(npc, seconds or cfg.fallback, x, y)
end

local function usable(npc)
	if not npc or try(npc, 'isDead') == true or try(npc, 'isUnconscious') == true then return false end
	return not isDown(npc)
end

--- La position (x, y) est-elle dans le cône de vue du joueur ?
local function inFront(player, x, y)
	local px, py = try(player, 'getCenter')
	local view = try(player, 'getViewAngle')
	if not (px and x and type(view) == 'number') then return false end
	local turned = (atan2(y - py, x - px) - math.rad(view) + pi) % (2 * pi) - pi
	return abs(turned) <= math.rad(cfg.cone)
end

local function entryOf(npc)
	for _, z in ipairs(owned and owned.zombies or {}) do
		if z.actor == npc then return z end
	end
end

--- Marcheur ou sprinteur, entier.
local function kindOk(z)
	local npc = z and z.actor
	return npc and (z.category == 'normal' or z.category == 'sprinter') and not npc.__dsBoss
		and not npc.__dsMaim
end

-- --- L'invite -----------------------------------------------------------------

local function killPrompt()
	local element = qte and qte.prompt
	if not element then return end
	qte.prompt = nil
	safely('invite', function()
		if not element.isValid or element:isValid() ~= false then element:kill() end
	end)
end

local function showPrompt()
	safely('invite', function()
		local element = gui.create('HUDKeyPrompt')
		qte.prompt = element
		element:setCommand(keyBinding.COMMANDS.MELEE)
		element:addDepth(playerActor.UI_PROMPTS_DEPTH)
		game.addHUDElement(element)
		element:setCenterObject(qte.player, cfg.promptX, cfg.promptY)
		element:setText(_T and _T('ds_shove_prompt', 'SHOVE') or 'SHOVE')
	end)
end

local function close(why)
	if not qte then return end
	dlog('fin : ' .. why)
	killPrompt()
	qte = nil
	pace.endSpecial()
end

--- L'ennemi est jeté en arrière, sans traverser un mur, puis tombe.
local function repel(npc, player)
	zombie_anim.release(npc) -- plus d'élan ni de bond
	local px, py = try(player, 'getCenter')
	local x, y = try(npc, 'getCenter')
	local target
	if px and x then
		local dx, dy = x - px, y - py
		local a = (dx * dx + dy * dy > 1) and atan2(dy, dx) or math.rad(try(player, 'getViewAngle') or 0)
		local reach = max(cfg.push, math.sqrt(dx * dx + dy * dy) + 10) -- toujours en arrière
		local tx, ty = px + cos(a) * reach, py + sin(a) * reach
		if zombie_anim.clearLine(px, py, tx, ty) then target = { tx, ty } end
		try(npc, 'setVelocity', 0, 0)
	end
	local z = entryOf(npc)
	playSound(z and z.category == 'sprinter' and 'ds_external_snarl_sprinter' or 'ds_external_growl_normal', npc)
	drop(npc, nil)
	-- il tombe en glissant en arrière ; sans scripts/downed.lua, il y est posé
	if target then
		local downed = downedModule()
		-- à terre mais voie coupée depuis sa place : il tombe là, sans traverser le coin
		local push = downed and downed.push
		if not (push and (push(npc, target[1], target[2]) or isDown(npc)))
			and not pace.slide(npc, target[1], target[2], cfg.fallback) then
			try(npc, 'setPos', target[1], target[2])
		end
	end
	pace.breathe()
end

-- --- Le QTE -------------------------------------------------------------------

local function open(npc, player, kind, total)
	ready = cfg.recharge
	pace.startSpecial(total)
	pace.hold(npc, total)
	zombie_anim.quiet(total - 0.1, true, npc) -- pas d'autre assaillant pendant la prise
	qte = { npc = npc, player = player, kind = kind, t = 0, total = total }
	showPrompt()
end

--- Peut-on ouvrir un QTE sur ce zombie, maintenant ? anySide : un plongeon, de face ou de dos.
local function mayOpen(npc, player, anySide)
	if qte or (ready > 0 and not anySide) or not owned or not pace.canSpecial() or bite.getState() or not bite.free(owned, player) then return false end
	if not kindOk(entryOf(npc)) or not usable(npc) then return false end
	local x, y = try(npc, 'getCenter')
	return anySide or inFront(player, x, y)
end

--- Retombée d'un bond ou d'un plongeon. 'stop' : le coup du jeu ne part pas.
local function onLand(npc, caught)
	local mine = qte and qte.npc == npc and qte
	if caught and mine and mine.pressed then
		local player = mine.player
		close('repoussé')
		repel(npc, player)
		return 'stop'
	end
	if mine then close(caught and 'raté' or 'esquivé') end
	if not caught then
		zombie_anim.release(npc)
		drop(npc, cfg.dive.missDown)
		return 'stop'
	end
end

--- Un coup vient de s'armer (zombie_anim.onAttack) : de face, il peut devenir un QTE.
local function attacked(npc, st)
	local player = playerActorNow()
	if not (cfg.enabled and player and mayOpen(npc, player)) then return end
	if not st.lunger then
		local x, y = try(npc, 'getCenter')
		local px, py = try(player, 'getCenter')
		if (x - px) ^ 2 + (y - py) ^ 2 > cfg.reach ^ 2 or shove.rng() >= cfg.chance then return end
		st.windupSpan = max(st.windupSpan, cfg.time)
		st.windup, st.grab = st.windupSpan, true -- la charge (scripts/zombie_anim.lua)
		return open(npc, player, 'strike', st.windup)
	end
	-- bond court : l'élan est allongé, le choc se règle à la retombée
	local leap = zombie_anim.cfg.leap
	st.windupSpan = max(st.windupSpan, cfg.time - leap)
	st.windup = st.windupSpan
	st.dive = { onLand = onLand }
	open(npc, player, 'dive', st.windup + leap)
end

--- La touche est pressée. Coup sur place : repoussé tout de suite ; bond : à son arrivée.
function shove.press()
	local s = qte
	if not s or s.pressed then return false end
	if s.kind == 'dive' then
		s.pressed = true
		killPrompt()
		return true
	end
	local npc, player = s.npc, s.player
	close('repoussé')
	repel(npc, player)
	return true
end

local function follow(dt)
	local s = qte
	if bite.getState() or not bite.free(owned, s.player) or playerActorNow() ~= s.player then
		return close('annulé')
	end
	if not usable(s.npc) then return close('ennemi hors jeu') end
	local st = zombie_anim.stateOf(s.npc)
	if not (st and (st.windup or st.leap)) then return close('raté') end
	s.t = s.t + dt
end

-- --- Le plongeon --------------------------------------------------------------

local function canDive(z, player, px, py)
	local d = cfg.dive
	local npc = z.actor
	if not kindOk(z) or not usable(npc) or z.dormant then return false end
	if owned.isDormantZombie and owned:isDormantZombie(z) then return false end
	if owned.isZombieBusy and owned:isZombieBusy(z) then return false end
	if owned.barricade and owned.barricade.isHolding and owned.barricade:isHolding(npc) then return false end
	if require('scripts/horde_ai').stateID(npc) ~= 'goon_alert' then return false end
	local x, y = try(npc, 'getCenter')
	if not x then return false end
	local dist2 = (x - px) ^ 2 + (y - py) ^ 2
	if dist2 < d.from ^ 2 or dist2 > d.range ^ 2 then return false end
	if rolls[npc] == nil then rolls[npc] = shove.rng() < d.share end
	if not rolls[npc] or (divers[npc] or 0) > age then return false end
	if qte then return false end -- une seule prise à la fois
	return zombie_anim.clearLine(x, y, px, py)
end

--- Ce zombie plonge vers le joueur, maintenant. @return true s'il prend son élan
function shove.dive(npc, player)
	local d = cfg.dive
	-- une seule attaque à la fois, une seule spéciale de temps en temps
	if not pace.canSpecial() or not pace.claim(npc, d.windup + d.leap + d.down) then return false end
	local started = zombie_anim.dive(npc, { windup = d.windup, leap = d.leap, down = d.down,
		max = d.range, min = d.from / 2, onLand = onLand })
	if not started then pace.drop(npc) return false end
	divers[npc] = age + d.recharge
	local z = entryOf(npc)
	playSound(z and z.category == 'sprinter' and 'ds_external_screech_sprinter' or 'ds_external_scream_normal', npc)
	if mayOpen(npc, player, true) then open(npc, player, 'dive', d.windup + d.leap)
	else pace.startSpecial(d.windup + d.leap) end
	return true
end

local function scan(player, dt)
	local d = cfg.dive
	check = check - dt
	if check > 0 or age < d.grace or age < nextDive or bite.getState() or not bite.free(owned, player) then return end
	check = d.tick
	local px, py = try(player, 'getCenter')
	if not px then return end
	for _, z in ipairs(owned.zombies or {}) do
		if canDive(z, player, px, py) and shove.rng() < d.chance and shove.dive(z.actor, player) then
			nextDive = age + d.gap
			return
		end
	end
end

-- --- Touches ------------------------------------------------------------------

local function listening()
	return qte ~= nil and not qte.pressed and owned ~= nil and bite.free(owned, qte.player)
end

local function isMelee(key)
	local ok, bound = pcall(function() return keyBinding:getCommandKey(keyBinding.COMMANDS.MELEE) end)
	if not ok or bound == nil then return key == 'c' end
	return (tostring(bound):gsub('%-keyboard$', '')) == (tostring(key):gsub('%-keyboard$', ''))
end

local function onKey(_, key)
	if not (listening() and isMelee(key)) then return false end
	shove.press()
	return true
end

local function onPad(_, a, b)
	local button = type(a) == 'string' and a or b
	if not (button == 'x' or isMelee(button)) or not listening() then return false end
	shove.press()
	return true
end

local function install()
	if handler or not inputService then return end
	handler = {
		INPUT_DEPTH = shove.INPUT_DEPTH,
		handleKeyPress = onKey,
		handleKeyRelease = function() return false end,
		handleMouseClick = onKey,
		handleMouseWheel = function() return false end,
		onJoyPress = onPad,
	}
	safely('touches', function() inputService:addHandler(handler, shove.INPUT_DEPTH) end)
end

-- --- Dessin : cercle rouge autour du joueur, anneau du temps ------------------

local function drawFx()
	local s = qte
	if not s then return end
	local x, y = try(s.player, 'getCenter')
	if not x then return end
	local g = love.graphics
	local left = max(0, 1 - s.t / s.total)
	-- un seul cercle rouge, fin : sa part vive se vide avec le temps ; vert une fois pris
	g.setColor(150, 34, 28, 90)
	pixel_ring.draw(g, x, y, cfg.circle, 1, 1)
	if s.pressed then g.setColor(110, 214, 130, 255)
	else g.setColor(214, 48, 38, 215 + 40 * math.abs(sin(s.t * 12))) end
	pixel_ring.draw(g, x, y, cfg.circle, s.pressed and 1 or left, 1)
	world_layer.emissive(g, function(pen) pixel_ring.draw(pen, x, y, cfg.circle, s.pressed and 1 or left, 1) end)
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

local function attach()
	if not (priorityRenderer and priorityRenderer.add) then return end
	if not fx then
		fx = {}
		fx.draw = function()
			if fx.failed then return end
			local ok, err = pcall(drawFx)
			if not ok then
				fx.failed = true
				dlog('dessin : ' .. tostring(err))
			end
		end
	end
	local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	pcall(priorityRenderer.add, priorityRenderer, fx, base - 0.44)
end

-- --- Cycle de vie -------------------------------------------------------------

local function step(owner, dt)
	if not (cfg.enabled and owner.mode) then return shove.reset() end
	owned = owner
	zombie_anim.onAttack = attacked
	install()
	if not dt or dt <= 0 then return end
	age, ready = age + dt, max(0, ready - dt)
	if qte then follow(dt) end
	local player = playerActorNow()
	if player then scan(player, dt) end
	if qte then attach() end
end

--- Une image de jeu, après zombie_anim.update.
function shove.update(owner, dt)
	local ok, err = pcall(step, owner, dt)
	if not ok then
		dlog('erreur : ' .. tostring(err))
		close('panne')
	end
end

--- Partie démontée : plus d'invite, de touche ni de dessin.
function shove.reset()
	close('fin')
	if zombie_anim.onAttack == attacked then zombie_anim.onAttack = nil end
	if handler then safely('touches', function() inputService:removeHandler(handler) end) end
	safely('dessin', function()
		if fx and priorityRenderer and priorityRenderer.remove then priorityRenderer:remove(fx) end
	end)
	handler, fx, owned = nil, nil, nil
	rolls = setmetatable({}, { __mode = 'k' })
	divers = setmetatable({}, { __mode = 'k' })
	ready, age, nextDive, check = 0, 0, 0, 0
end

--- Essais.
function shove.getState() return qte end

return shove
