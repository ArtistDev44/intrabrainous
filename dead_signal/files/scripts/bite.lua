-- DEAD SIGNAL — la morsure dans le dos : un zombie charge, saute sur Sean ou Steve, s'accroche
-- et mord. Le même geste que scripts/shove.lua : l'invite est là dès la charge, UN appui sur la
-- touche du coup au corps à corps le jette (jusqu'à cfg.late après le contact) ; sinon il mord.
--
-- LE DESSIN : le zombie réel n'est plus affiché (son image part hors de l'écran) ; une image
-- « pose_grab » de sa planche (zombie_painter.lua) est posée PAR-DESSUS le joueur, centrée
-- sur lui et tournée comme lui : jambes à la taille, bras sur la poitrine, tête dans le cou.
-- L'image du joueur reste celle du jeu (personnage et tenue) : les deux ne font qu'une
-- silhouette. Elle passe avant l'éclairage et la vision nocturne du jeu (profondeur 46, les
-- personnages vont de 20,2 à 45,5, la radiosité est à 70).
--
-- LE VERROU (API du jeu, player/player_controller.lua) : setInputState(false) coupe tir,
-- visée, armes, gestes et déplacement ; un gestionnaire de touches très profond avale tout ce
-- qui passe à côté (jumelles, ralenti, gadgets, drone, sauvegarde rapide) sauf Échap et les
-- menus ; l'état du joueur ne marche plus (handleMovement) et le regard est tenu.
--
-- UNE SEULE SORTIE : release(). Réussite, échec, durée maximale, mort, cinématique,
-- changement d'état ou de carte, fin de partie, panne : tout passe par elle.
--
-- PERSONNE D'AUTRE NE L'INTERROMPT : pendant la prise et cfg.quiet après, les coups, tirs,
-- crachats et explosions venus d'ailleurs ne font rien au joueur (un coup déjà lancé au
-- moment de la prise compris), ni au zombie accroché ; seules la morsure et les armes du
-- joueur (ses tourelles) comptent.
local world_layer = require('scripts/world_layer')
local config = require('scripts/config')
local log = require('scripts/log')
local horde_ai = require('scripts/horde_ai')
local zombie_anim = require('scripts/zombie_anim')
local settings = require('scripts/settings')
local pace = require('scripts/pace')
local pixel_ring = require('scripts/pixel_ring')
local armor_guard = require('scripts/armor_guard')

local bite = {}

bite.INPUT_DEPTH = 9000 -- avant le drone (200), les fenêtres du mod (500) ; sous l'intro (10000)
bite.BODY_DEPTH = 46    -- au-dessus des personnages, sous l'éclairage
bite.FRAME = 0.14       -- s par image de la lutte

local cfg = config.bite
local state          -- morsure en cours : { phase = 'warn' | 'leap' | 'grab', t, z, npc, player, … }
local age, count, wait = 0, 0, 0 -- s de mission, morsures déjà subies, s avant la suivante
local behind = setmetatable({}, { __mode = 'k' }) -- [npc] = s passées dans le dos
local pending        -- commandes à rendre après une cinématique
local shields        -- { left = s restantes après la prise (nil pendant), list = { … } }
local owned          -- contrôleur
local handler, body, fx

local cos, sin, atan2, pi = math.cos, math.sin, math.atan2, math.pi
local max, min, floor, abs = math.max, math.min, math.floor, math.abs

local function dlog(msg) log.write('[morsure] ' .. tostring(msg)) end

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

local function clockNow()
	local ok, t = pcall(function() return love.timer.getTime() end)
	return ok and t or 0
end

local function playerActorNow()
	local ok, p = pcall(function() return getPlayerActor() end)
	return ok and p or nil
end

local function inScene()
	local ok, yes = pcall(function()
		if cutscene and cutscene.state and cutscene.state:getCutscene() then return true end
		return require('scripts/intro').isOpen()
	end)
	return ok and yes and true or false
end

--- Menu, fenêtre ou dialogue ouvert : les touches sont à eux.
local function inMenu()
	local ok, free = pcall(function() return require('scripts/bonus_window').canOpen() end)
	return ok and free == false
end

--- Le joueur est-il debout, libre, maître de ses gestes ? (pas de drone piloté, placard,
--- échelle, conduit, corps porté, menu, cinématique ni abri)
local function free(owner, player)
	if not player or try(player, 'isDead') == true then return false end
	local health = try(player, 'getHealth')
	if type(health) ~= 'number' or health <= 0 then return false end
	local current = player.state
	if type(current) ~= 'table' or current.id ~= 'player_main_state' then return false end
	if try(player, 'getInputState') == false then return false end
	return not (owner.sheltered or inScene() or inMenu())
end

bite.free = free -- aussi pour scripts/shove.lua
bite.BACK = 0.3 -- s : le recul de celui qui lâche prise

local function playSound(name, actor)
	safely('son', function() require('scripts/audio_director').playAt(name, actor) end)
end

local function viewAngle(player)
	local degrees = try(player, 'getViewAngle')
	return math.rad(type(degrees) == 'number' and degrees or 0)
end

local function zombieUsable(npc)
	if not npc or npc.__dsDown or try(npc, 'isDead') == true or try(npc, 'isUnconscious') == true then
		return false
	end
	return not horde_ai.isPhysicalState(horde_ai.stateID(npc))
end

--- Variété qui peut mordre : marcheur ou sprinteur, entier, avec ses images de prise.
local function biter(owner, z)
	local npc = z.actor
	if z.category ~= 'normal' and z.category ~= 'sprinter' then return false end
	if not npc or npc.__dsBoss or npc.__dsMaim or not zombieUsable(npc) then return false end
	for _, b in ipairs(owner.boss and owner.boss.active or {}) do
		if b.z == z then return false end
	end
	return zombie_anim.quadOf(npc.animVar or '', 'pose_grab_4') ~= nil
end

local function hunting(owner, z)
	if z.dormant or (owner.isDormantZombie and owner:isDormantZombie(z)) then return false end
	if owner.isZombieBusy and owner:isZombieBusy(z) then return false end
	return true
end

-- --- Le verrou -----------------------------------------------------------------

local KEYS_MOVE = { { 'UP', 'FORWARD' }, { 'DOWN', 'BACK' }, { 'LEFT', 'LEFT' }, { 'RIGHT', 'RIGHT' } }

--- Les touches de marche tenues pendant la prise : le jeu n'a pas vu leur relâchement ou
-- leur appui, on repart de ce que dit le clavier.
local function resyncMoves(player)
	safely('touches de marche', function()
		try(player, 'resetMoveState')
		for _, pair in ipairs(KEYS_MOVE) do
			if keyBinding:isCommandDown(keyBinding.COMMANDS[pair[1]]) then
				player:addMoveState(playerActor.MOVE_STATE[pair[2]])
			end
		end
	end)
end

local function lock(s)
	local player = s.player
	s.inputWas = try(player, 'getInputState') ~= false
	s.view = try(player, 'getViewAngle')
	s.object = player.state
	s.ownMove = rawget(s.object, 'handleMovement')
	s.move = function(self) try(self.actor or player, 'setVelocity', 0, 0) end
	rawset(s.object, 'handleMovement', s.move)
	try(player, 'cancelWeaponSelection')
	try(player, 'cancelMeleeAttack')
	try(player, 'attemptCancelReload')
	try(player, 'leaveAimMode')
	try(player, 'stopShooting', true)
	try(player, 'resetMoveState')
	try(player, 'setVelocity', 0, 0)
	try(player, 'setInputState', false)
	s.locked = true
end

--- Tient le joueur : rien ne doit le faire marcher, tourner ni reprendre la main.
local function holdPlayer(s)
	local player = s.player
	try(player, 'setVelocity', 0, 0)
	if type(s.view) == 'number' then
		try(player, 'setAngleRotation', s.view)
		player.targetLookAng = s.view
	end
	if try(player, 'getInputState') == true then try(player, 'setInputState', false) end
end

local function giveBack(player)
	try(player, 'setInputState', true)
	resyncMoves(player)
end

local function unlock(s, reason)
	if not s.locked then return end
	s.locked = false
	local player = s.player
	safely('marche', function()
		if rawget(s.object, 'handleMovement') == s.move then rawset(s.object, 'handleMovement', s.ownMove) end
	end)
	-- mort : le jeu a pris la main lui-même ; partie démontée : on rend tout de suite
	if not s.inputWas or reason == 'mort' then return end
	if inScene() and reason ~= 'fin' then pending = player return end
	giveBack(player)
end

-- --- Le bouclier ---------------------------------------------------------------

--- Remplace target[name] sur cette instance : sans effet tant que blocks(...) le dit.
local function guard(list, target, name, blocks)
	local original = target and target[name]
	if type(original) ~= 'function' then return end
	local entry = { target = target, name = name, own = rawget(target, name) }
	entry.ours = function(self, ...)
		if not entry.off and blocks(...) then return end
		return original(self, ...)
	end
	rawset(target, name, entry.ours)
	list[#list + 1] = entry
end

local function unshield()
	local s = shields
	if not s then return end
	shields = nil
	for i = #s.list, 1, -1 do
		local entry = s.list[i]
		entry.off = true -- recouvert par une autre enveloppe : elle laisse tout passer
		if rawget(entry.target, entry.name) == entry.ours then
			rawset(entry.target, entry.name, entry.own)
		end
	end
end

local function shield(player, npc)
	unshield()
	shields = { list = {} }
	local function all() return true end
	guard(shields.list, player, 'onHitMelee', all)
	guard(shields.list, player, 'takeDamage', all)
	-- (amount, damageType, attacker, ...) : les tourelles du joueur passent, rien d'autre
	guard(shields.list, npc, 'takeDamage', function(_, _, attacker) return attacker ~= player end)
end

-- --- Le zombie caché ------------------------------------------------------------

local function hideZombie(s)
	local avatar = s.npc.avatar
	if type(avatar) ~= 'table' or type(avatar.advanceAnimations) ~= 'function' then return end
	local original = avatar.advanceAnimations
	s.avatar, s.ownDraw = avatar, rawget(avatar, 'advanceAnimations')
	s.hidden = function(self, x, y, ...) return original(self, x + 100000, y + 100000, ...) end
	avatar.advanceAnimations = s.hidden
	try(s.npc, 'setUpdated', true)
end

local function showZombie(s)
	if not s.hidden then return end
	if rawget(s.avatar, 'advanceAnimations') == s.hidden then
		rawset(s.avatar, 'advanceAnimations', s.ownDraw)
	end
	s.hidden = nil
	try(s.npc, 'setUpdated', true)
end

-- --- L'invite -----------------------------------------------------------------------

local function killPrompt(s)
	local element = s.prompt
	s.prompt = nil
	if not element then return end
	safely('invite', function()
		if not element.isValid or element:isValid() ~= false then element:kill() end
	end)
end

--- L'invite de touche du jeu (HUDKeyPrompt), avec la touche ou le bouton de manette du coup
-- au corps à corps.
local function showPrompt(s)
	local text = _T and _T('ds_shove_prompt', 'SHOVE') or 'SHOVE'

	if not s.prompt then
		safely('invite', function()
			local element = gui.create('HUDKeyPrompt')
			s.prompt = element
			element:setCommand(keyBinding.COMMANDS.MELEE)
			element:addDepth(playerActor.UI_PROMPTS_DEPTH)
			game.addHUDElement(element)
			element:setCenterObject(s.player, cfg.promptX, cfg.promptY)
		end)
	end
	if s.prompt and s.text ~= text then
		s.text = text
		safely('invite', function() s.prompt:setText(text) end)
	end
end

-- --- La sortie unique ------------------------------------------------------------------

--- reason : 'libre' (réussite), 'echec', 'annule', 'mort', 'fin' (partie démontée) ou autre.
function bite.release(reason)
	local s = state
	if not s then return end
	state = nil
	-- « echec » serait compté comme une faute du mod (scripts/log.lua)
	dlog('fin : ' .. (reason == 'echec' and 'mordu' or tostring(reason)))
	pace.endSpecial()
	killPrompt(s)
	showZombie(s)
	if reason == 'mort' or reason == 'fin' or reason == 'carte' then unshield()
	elseif shields then shields.left = cfg.quiet end
	safely('commandes', function() unlock(s, reason) end)
	safely('zombie', function()
		zombie_anim.quiet(cfg.quiet)
		local npc = s.npc
		if not zombieUsable(npc) or reason == 'fin' then return zombie_anim.stun(npc, nil) end
		zombie_anim.show(npc, nil)
		local x, y = try(npc, 'getCenter')
		if reason == 'libre' and x and s.player then
			-- jeté en arrière, sans traverser un mur
			local px, py = try(s.player, 'getCenter')
			local thrown = false
			if px then
				local a = s.phase == 'grab' and viewAngle(s.player) + pi or atan2(y - py, x - px)
				local tx, ty = px + cos(a) * cfg.shove, py + sin(a) * cfg.shove
				if zombie_anim.clearLine(px, py, tx, ty) then x, y = tx, ty end
				-- il tombe en glissant (scripts/downed.lua) ; sinon il recule, sonné
				local ok, downed = pcall(require, 'scripts/downed')
				if ok and downed.drop and downed.push then
					local done, fell = pcall(downed.drop, npc)
					thrown = done and fell and downed.push(npc, x, y) or false
				end
				if not thrown then
					thrown = pace.slide(npc, x, y, cfg.stun)
					if not thrown then try(npc, 'setPos', x, y) end
				end
			end
			if not thrown then zombie_anim.stun(npc, cfg.stun, x, y) end
			pace.breathe()
			-- « ds_external_gargle » n'existait ni dans audio_director ni sur disque :
			-- le son ne jouait pas. On prend la voix de la catégorie, comme plus bas.
			playSound(s.z.category == 'sprinter' and 'ds_external_snarl_sprinter' or 'ds_external_growl_normal', npc)
		else
			-- il lâche prise : collé au dos du joueur, il recule en glissant jusqu'à sa distance
			local pause = reason == 'echec' and cfg.pause or 0
			local px, py = try(s.player, 'getCenter')
			local stop = horde_ai.stopDistance(npc.meleeRange,
				type(npc.avatar) == 'table' and npc.avatar.__dsRenderScale or 1, npc.hitboxW)
			local gone = false
			if x and px and (x - px) ^ 2 + (y - py) ^ 2 < stop * stop then
				local a = s.phase == 'grab' and viewAngle(s.player) + pi or atan2(y - py, x - px)
				local tx, ty = px + cos(a) * stop, py + sin(a) * stop
				gone = zombie_anim.clearLine(px, py, tx, ty)
					and pace.slide(npc, tx, ty, max(0, pause - bite.BACK), bite.BACK)
			end
			if not gone then zombie_anim.stun(npc, pause > 0 and pause or nil, x, y) end
		end
	end)
end

-- --- La morsure ----------------------------------------------------------------------

local function hurt(s, amount)
	local health = try(s.player, 'getHealth')
	if type(health) ~= 'number' then return end
	local passed = armor_guard.bite(s.player, amount * (config.zombieDamageFactor or 1))
	local taken = min(passed, health - cfg.floor) -- elle ne tue jamais
	if taken <= 0 then return end
	safely('dégâts', function() s.player:changeHealth(-taken) end)
	s.drops = 0.35
	playSound(s.z.category == 'sprinter' and 'ds_external_snarl_sprinter' or 'ds_external_snarl_normal', s.npc)
end

local function fail(s)
	local passed = armor_guard.factor(s.player) -- avant ce coup, qui peut briser l'armure
	hurt(s, cfg.fail)
	if cfg.infectOnFail and owned and owned.infection then
		safely('infection', function() owned.infection:onScratch(s.z.category, passed) end)
	end
	bite.release('echec')
end

--- La fenêtre est-elle encore ouverte ? La charge, le bond, puis cfg.late.
local function open(s)
	return not s.pressed and (s.phase ~= 'grab' or s.t < cfg.late)
end

function bite.press()
	local s = state
	if not s or not open(s) then return end
	s.presses = (s.presses or 0) + 1
	if s.presses < cfg.presses then return end
	s.pressed = true
	killPrompt(s)
	if s.phase == 'grab' then return bite.release('libre') end -- avant : à son arrivée
end

local function latch(s)
	if s.pressed then return bite.release('libre') end -- cueilli en plein bond
	s.phase, s.t, s.total, s.presses, s.ticks = 'grab', 0, 0, 0, 0
	count, wait = count + 1, cfg.every * (settings.biteSlower() or 1)
	lock(s)
	shield(s.player, s.npc)
	hideZombie(s)
	zombie_anim.quiet(cfg.quiet)
	playSound('ds_external_scream_normal', s.npc)
	showPrompt(s)
end

--- Point où se tient le zombie accroché : juste derrière le joueur.
local function backPoint(player, view)
	local x, y = try(player, 'getCenter')
	if not x then return nil end
	return x - cos(view) * cfg.latch, y - sin(view) * cfg.latch
end

local function begin(owner, z, player, forced)
	local px, py = try(player, 'getCenter')
	local x, y = try(z.actor, 'getCenter')
	if not (px and x) then return false end
	zombie_anim.prepare(z.actor, z.category)
	state = { phase = 'warn', t = 0, z = z, npc = z.actor, player = player, forced = forced,
		ox = px, oy = py, x = x, y = y, world = owner.currentWorldObj, seen = clockNow() }
	behind[z.actor] = nil
	pace.startSpecial(cfg.warn + cfg.leap + cfg.hardMax)
	pace.hold(z.actor, cfg.warn + cfg.leap + cfg.hardMax)
	zombie_anim.stun(z.actor, cfg.warn + cfg.leap + 0.2, x, y)
	zombie_anim.show(z.actor, 'charge', 0, atan2(py - y, px - x))
	showPrompt(state)
	playSound(z.category == 'sprinter' and 'ds_external_screech_sprinter' or 'ds_external_growl_normal', z.actor)
	return true
end

local function approach(s, dt)
	local player, npc = s.player, s.npc
	s.t = s.t + dt
	if not zombieUsable(npc) or not free(owned, player) then return bite.release('annule') end
	local px, py = try(player, 'getCenter')
	if not px or (px - s.ox) ^ 2 + (py - s.oy) ^ 2 > cfg.cancelMove ^ 2 then return bite.release('annule') end
	try(npc, 'setTargetViewAngleOverride', math.deg(atan2(py - s.y, px - s.x)) % 360)
	try(npc, 'forceViewAngle')
	zombie_anim.quiet(cfg.quiet) -- personne d'autre ne bondit sur sa proie
	if s.phase == 'warn' then
		zombie_anim.stun(npc, cfg.leap + 0.2, s.x, s.y)
		zombie_anim.show(npc, 'charge', s.t / cfg.warn, atan2(py - s.y, px - s.x))
		if s.t >= cfg.warn then s.phase, s.t = 'leap', 0 end
		return
	end
	local tx, ty = backPoint(player, viewAngle(player))
	local p = min(1, s.t / cfg.leap)
	zombie_anim.stun(npc, 0.2, s.x + (tx - s.x) * p, s.y + (ty - s.y) * p)
	zombie_anim.show(npc, 'flight', p, atan2(ty - s.y, tx - s.x))
	if p >= 1 then latch(s) end
end

local function struggle(s, dt)
	local player = s.player
	s.t, s.total = s.t + dt, s.total + dt
	if try(player, 'isDead') == true or (try(player, 'getHealth') or 0) <= 0 then return bite.release('mort') end
	if player.state ~= s.object then return bite.release('etat') end
	if inScene() or owned.sheltered then return bite.release('scene') end
	if try(s.npc, 'isDead') == true or try(s.npc, 'isUnconscious') == true then
		return bite.release('zombie')
	end
	holdPlayer(s)
	local x, y = backPoint(player, viewAngle(player))
	if x then zombie_anim.stun(s.npc, 0.3, x, y) end
	zombie_anim.quiet(cfg.quiet)
	try(s.npc, 'setUpdated', true)
	if open(s) then showPrompt(s) else killPrompt(s) end
	if s.drops then
		s.drops = s.drops - dt
		if s.drops <= 0 then s.drops = nil end
	end
	while s.ticks < #cfg.ticks and s.t >= cfg.ticks[s.ticks + 1] do
		s.ticks = s.ticks + 1
		hurt(s, cfg.tick)
	end
	if s.t >= cfg.duration then return fail(s) end
	if s.total >= cfg.hardMax then return bite.release('delai') end
end

--- Cherche un zombie resté assez longtemps dans le dos.
local function scan(owner, player, dt)
	local px, py = try(player, 'getCenter')
	if not px then return end
	local view = viewAngle(player)
	local vx, vy, limit = cos(view), sin(view), cos(math.rad(cfg.behind))
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		local x, y = try(npc, 'getCenter')
		local there = false
		if x then
			local dx, dy = x - px, y - py
			local d = math.sqrt(dx * dx + dy * dy)
			there = d >= cfg.minDist and d <= cfg.maxDist and (dx * vx + dy * vy) / d < limit
				and biter(owner, z) and hunting(owner, z) and zombie_anim.clearLine(x, y, px, py)
		end
		if there then
			behind[npc] = (behind[npc] or 0) + dt
			-- Réglage « Morsures » : plus rare, il faut aussi rester plus longtemps dans le dos.
			if behind[npc] >= cfg.dwell * (1 + ((settings.biteSlower() or 1) - 1) * 0.5) then return begin(owner, z, player) end
		elseif npc then
			behind[npc] = nil
		end
	end
end

--- Mode Debug : le marcheur ou le sprinteur le plus proche est posé dans le dos et mord.
function bite.force(owner)
	local player = playerActorNow()
	if state or not free(owner, player) then return false end
	local px, py = try(player, 'getCenter')
	if not px then return false end
	local best, bestD
	for _, z in ipairs(owner.zombies or {}) do
		if biter(owner, z) then
			local x, y = try(z.actor, 'getCenter')
			local d = x and (x - px) ^ 2 + (y - py) ^ 2
			if d and (not bestD or d < bestD) then best, bestD = z, d end
		end
	end
	if not best then dlog('aucun marcheur ni sprinteur à poser dans le dos') return false end
	local view = viewAngle(player)
	for _, turn in ipairs({ 0, 0.6, -0.6, 1.2, -1.2, 2.2, -2.2 }) do
		local x = px - cos(view + turn) * 45
		local y = py - sin(view + turn) * 45
		if zombie_anim.clearLine(px, py, x, y) then
			try(best.actor, 'setPos', x, y)
			return begin(owner, best, player, true)
		end
	end
	return false
end

-- --- Touches -----------------------------------------------------------------------

local function isMelee(key)
	local ok, bound = pcall(function() return keyBinding:getCommandKey(keyBinding.COMMANDS.MELEE) end)
	if not ok or bound == nil then return key == 'c' end
	return (tostring(bound):gsub('%-keyboard$', '')) == (tostring(key):gsub('%-keyboard$', ''))
end

local function grabbed()
	local s = state
	if not (s and s.phase == 'grab') then return false end
	-- filet : si la boucle du mod s'est tue, personne ne reste bloqué
	if clockNow() - s.seen > 3 and not inMenu() then bite.release('boucle') return false end
	return not inMenu()
end

--- Pendant la charge et le bond : la touche seule est prise, le reste passe au jeu.
local function charging()
	local s = state
	return s ~= nil and s.phase ~= 'grab' and not s.pressed and not inMenu() and free(owned, s.player)
end

local function keyPress(_, key)
	if charging() and isMelee(key) then
		bite.press()
		return true
	end
	if not grabbed() then
		if key == cfg.debugKey and owned and owned.features and owned.features.debug and not inMenu() then
			bite.force(owned)
			return true
		end
		return false
	end
	if key == 'escape' then return false end
	if isMelee(key) then bite.press() end
	return true
end

local function mouseClick(_, button)
	if charging() and isMelee(button) then
		bite.press()
		return true
	end
	if not grabbed() then return false end
	if isMelee(button) then bite.press() end
	return true
end

local function padPress(_, a, b)
	local button = type(a) == 'string' and a or b
	-- « coup au corps à corps » des deux dispositions (x), ou la touche remappée
	local melee = button == 'x' or isMelee(button)
	if charging() and melee then
		bite.press()
		return true
	end
	if not grabbed() then return false end
	if button == 'start' or button == 'back' then return false end
	if melee then bite.press() end
	return true
end

local function install()
	if handler or not inputService then return end
	handler = {
		INPUT_DEPTH = bite.INPUT_DEPTH,
		handleKeyPress = keyPress,
		handleKeyRelease = function() return false end, -- le jeu voit tous les relâchements
		handleMouseClick = mouseClick,
		handleMouseWheel = function() return grabbed() end,
		onJoyPress = padPress,
	}
	safely('touches', function() inputService:addHandler(handler, bite.INPUT_DEPTH) end)
end

-- --- Dessin --------------------------------------------------------------------------

local function drawBody()
	local s = state
	if not (s and s.phase == 'grab') then return end
	local quad = zombie_anim.quadOf(s.npc.animVar, 'pose_grab_' .. (floor(s.total / bite.FRAME) % 4 + 1))
	if not (quad and quad.texture and quad.quad) then return end
	local x, y = try(s.player, 'getDrawPosition')
	if not x then x, y = try(s.player, 'getCenter') end
	if not x then return end
	local avatar = s.player.avatar
	if type(avatar) == 'table' then x, y = x + (avatar.drawOffX or 0), y + (avatar.drawOffY or 0) end
	local g = love.graphics
	g.setColor(255, 255, 255, 255)
	g.draw(quad.texture, quad.quad, x, y, viewAngle(s.player) + pi / 2, 1, 1,
		tonumber(quad.w) / 2, tonumber(quad.h) / 2)
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

local function drawFx()
	local s = state
	if not s then return end
	local px, py = try(s.player, 'getCenter')
	if not px then return end
	local g = love.graphics
	local width = g.getLineWidth()
	-- le même signal que pour repousser : un cercle qui se vide tant que l'appui compte
	local window = cfg.warn + cfg.leap + cfg.late
	local gone = s.phase == 'warn' and s.t or s.phase == 'leap' and cfg.warn + s.t
		or cfg.warn + cfg.leap + s.t
	if not s.pressed and gone < window then
		local radius = config.shove.circle
		g.setColor(150, 34, 28, 90)
		pixel_ring.draw(g, px, py, radius, 1, 1)
		g.setColor(214, 48, 38, 255)
		pixel_ring.draw(g, px, py, radius, 1 - gone / window, 1)
		world_layer.emissive(g, function(pen) pixel_ring.draw(pen, px, py, radius, 1 - gone / window, 1) end)
	end
	if s.phase == 'grab' then
		if s.drops then
			local spread = (0.35 - s.drops) * 40
			g.setColor(170, 18, 16, floor(255 * min(1, s.drops / 0.2)))
			for i = 1, 7 do
				local angle = viewAngle(s.player) + pi + (i - 4) * 0.45
				g.rectangle('fill', px + cos(angle) * (7 + spread * (0.5 + i % 3 * 0.3)),
					py + sin(angle) * (7 + spread * (0.5 + i % 3 * 0.3)), 2, 2)
			end
		end
	end
	g.setLineWidth(width)
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

local function painter(draw, what)
	local object = {}
	object.draw = function()
		if object.failed then return end
		local ok, err = pcall(draw)
		if not ok then
			object.failed = true
			dlog(what .. ' : ' .. tostring(err))
		end
	end
	return object
end

local function attach()
	if not (priorityRenderer and priorityRenderer.add) then return end
	body = body or painter(drawBody, 'dessin de la prise')
	fx = fx or painter(drawFx, 'dessin des repères')
	local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	pcall(priorityRenderer.add, priorityRenderer, body, bite.BODY_DEPTH) -- sans effet s'il y est déjà
	pcall(priorityRenderer.add, priorityRenderer, fx, base - 0.45)
end

-- --- Cycle de vie ----------------------------------------------------------------------

local function step(owner, dt)
	owned = owner
	if not (cfg.enabled and owner.mode) then
		bite.release('fin')
		unshield()
		return
	end
	install()
	if pending and not inScene() then
		local player = pending
		pending = nil
		if try(player, 'isDead') ~= true and try(player, 'getInputState') == false then giveBack(player) end
	end
	if state then
		state.seen = clockNow()
		if state.world ~= owner.currentWorldObj or playerActorNow() ~= state.player then
			return bite.release('carte')
		end
	end
	if not dt or dt <= 0 then return end
	if shields and shields.left then
		shields.left = shields.left - dt
		if shields.left <= 0 then unshield() end
	end
	age, wait = age + dt, max(0, wait - dt)
	if state then
		attach()
		if state.phase == 'grab' then return struggle(state, dt) end
		return approach(state, dt)
	end
	local player = playerActorNow()
	local slower = settings.biteSlower()
	if not slower or not pace.canSpecial() or age < cfg.grace or wait > 0 or count >= math.ceil(cfg.perMission / slower)
		or not free(owner, player) then return end
	scan(owner, player, dt)
	if state then attach() end
end

--- Une image de jeu. Toute panne rend la main.
function bite.update(owner, dt)
	local ok, err = pcall(step, owner, dt)
	if not ok then
		dlog('erreur : ' .. tostring(err))
		bite.release('panne')
	end
end

--- Partie démontée (mort rechargée, menu, autre carte) : tout est rendu et compté à zéro.
function bite.reset()
	bite.release('fin')
	unshield()
	if pending then
		local player = pending
		pending = nil
		safely('commandes', function() giveBack(player) end)
	end
	if handler then safely('touches', function() inputService:removeHandler(handler) end) end
	handler = nil
	safely('dessin', function()
		if priorityRenderer and priorityRenderer.remove then
			if body then priorityRenderer:remove(body) end
			if fx then priorityRenderer:remove(fx) end
		end
	end)
	body, fx, owned = nil, nil, nil
	behind = setmetatable({}, { __mode = 'k' })
	age, count, wait = 0, 0, 0
end

--- Essais.
function bite.getState() return state end

return bite
