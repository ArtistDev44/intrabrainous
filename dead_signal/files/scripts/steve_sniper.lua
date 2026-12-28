-- DEAD SIGNAL — tir synchronisé : Steve, posté sur un toit ou à une fenêtre, marque les infectés que
-- Sean vise et les abat à l'ordre, jusqu'à trois à la fois, DELAY secondes après.
-- Aucun panneau : les cibles sont marquées dans le monde, Steve répond dans le cadre de dialogue
-- du jeu (scripts/game_ui.lua). Son laser est celui des armes du jeu.
--
-- Marquage : automatique, dès que le viseur reste AIM_DWELL s sur un infecté que Sean voit
--   (à la manette : dans l'axe du stick droit). La marque reste jusqu'à la mort de la cible.
--   Au-delà de MAX_MARKS, la plus ancienne marque sans ordre cède sa place.
-- Abattre (mod_keys 'sniperFire', K d'origine ; manette : Retour/Select, s'il y a une marque).
-- Retirer (mod_keys 'sniper', I d'origine) : la marque visée, sinon toutes et l'ordre en attente.
-- Les clics restent à l'arme : plus de mode de désignation.
--
-- Ligne de tir (revérifiée à chaque image et au tir) : raycast du jeu, comme darkness.lua
-- (runGenericRaycastNoObject, BITMASK_WORLD, hauteur du joueur). Arrêtent : mur, façade, porte
-- fermée, gros objet. Laissent passer : vitre, muret, et tout ce qui est SOUS UN TOIT que le joueur
-- voit (tuile roofObstructed, ou owner.sniperRoofs pour un bâtiment sans tuiles de toit) : Steve
-- tire par-dessus. Joueur à l'intérieur : les murs qu'il voit comptent tous, sauf le toit de Steve.
-- La ligne est vérifiée sur les LINE_RANGE derniers px avant la cible : ce qui tient à l'écran.
-- Ligne coupée : pas de tir, le laser s'arrête au mur, la marque reste et l'ordre attend.
--
-- Autonomie (config.sniperAuto), depuis le toit : dès qu'un combat est engagé, il choisit seul
-- ses cibles (debout et proches d'abord, puis à terre, jamais un cadavre ni un faux mort couché),
-- glisse le long du bord (owner.sniperRail), pose son laser, tire, recharge. Il ne dépense pas
-- d'ordre, ne réveille pas les dormeurs, et se tait hors combat. L'ordre (K) garde la priorité :
-- la salve sur les marques ; les marques de Sean orientent aussi le fusil hors combat.
--
-- Visée : un seul laser, du bout du canon (scripts/steve_look.lua) vers sa cible, au repos vers
-- le viseur du joueur ; le corps tourne à vitesse bornée et le faisceau est toujours dans l'axe
-- du canon, arrêté au premier mur.
--
-- Fenêtre : owner.sniperWindow (px monde) est dessinée et le laser en part (Steve reste invisible) ;
-- owner.sniperCover = { tirs = n } : il couvre de lui-même, sans dépenser d'ordre.
--
-- Actif seulement en campagne (SOURDINE) : owner.sniperSupport = true ; false le coupe.
-- Hors campagne (dont QUARANTAINE), il est coupé depuis le retour de jeu du 27/12/2026.
-- owner.sniperFrom (px monde) : d'où part le laser.
--
-- API du jeu : inputService passe d'abord au plus profond (engine/input_service) ; main.lua
-- keypressed transmet le code de position (scancode). camera:mousePosition() (engine/camera, 553)
-- rend le curseur en px monde.
local world_layer = require('scripts/world_layer')
local log = require('scripts/log')
local game_ui = require('scripts/game_ui')
local mod_keys = require('scripts/mod_keys')
local bonus_window = require('scripts/bonus_window')
local key_prompts = require('scripts/key_prompts')
local config = require('scripts/config')
local steve_look = require('scripts/steve_look')

local steve_sniper = {}

steve_sniper.DELAY = 2.5          -- s entre l'ordre et le tir
steve_sniper.COOLDOWN = 8         -- s après un tir
steve_sniper.ORDERS = 9           -- par partie
steve_sniper.MAX_MARKS = 3
steve_sniper.PICK_RADIUS = 40     -- px autour du curseur
steve_sniper.AIM_DWELL = 0.12     -- s de visée avant la marque
steve_sniper.NOISE_RADIUS = 192   -- px autour d'une cible : les dormeurs se réveillent
steve_sniper.DAMAGE = 100000
steve_sniper.SOUND = 'hk417_fire'
steve_sniper.TRACER_TIME = 0.18
steve_sniper.ROOF = { x = -900, y = -700 } -- d'où vient le trait, par rapport à la cible
steve_sniper.INPUT_DEPTH = 389    -- juste avant les tourelles
steve_sniper.DRAW_OFFSET = 5.7    -- sur le noir, comme le repérage des tourelles
steve_sniper.LASER_DEPTH = 71     -- radiosity.RENDER_DEPTH + 1 : la passe du laser des armes
-- la teinte du pointeur laser du jeu, atténuée : un fil, pas un faisceau
steve_sniper.LASER_COLOR = { 70, 235, 165 }
steve_sniper.LASER_WIDTH = 0.6    -- px monde
steve_sniper.LASER_ALPHA = 150
steve_sniper.HINT_RANGE = 600     -- px : la consigne vient au premier infecté à cette distance
steve_sniper.LINE_RANGE = 640     -- px de ligne de tir vérifiés avant la cible
steve_sniper.LINE_STEP = 8
steve_sniper.ROOF_EDGE = 3        -- pas ignorés au bord d'un toit : sa façade
steve_sniper.LEAD = 120           -- px : à la manette, point visé dans l'axe du stick
steve_sniper.TURN = 6.5           -- rad/s : Steve pivote, il ne saute pas
steve_sniper.EXTEND = 2200        -- px/s : le faisceau s'allonge ou se raccourcit
steve_sniper.MIN_AIM = 36         -- px : plus près que le canon, pas de faisceau
steve_sniper.PAD_CALL = 'back'    -- donner l'ordre
steve_sniper.PAD_CONE = 35        -- degrés de part et d'autre du stick droit
steve_sniper.STICK = 0.35         -- en deçà, le stick est au repos
steve_sniper.COVER_AIM = 1.2      -- s de laser sur la cible avant le tir de couverture
steve_sniper.COVER_GAP = 3        -- s entre deux tirs de couverture
steve_sniper.COVER_RANGE = 420    -- px du joueur
steve_sniper.SOUNDS = { mode = 'radio_on', mark = 'weapon_mod_spring', refuse = 'radio_off' }
steve_sniper.LINES = { 'order', 'boss', 'reload', 'empty', 'lost', 'blocked' } -- ce que dit Steve

local state = nil
local kept = nil -- ordres et consigne : gardés tant que le monde est le même
local reported = {}

local function fail(what, err)
	local msg = what .. ' ERREUR : ' .. tostring(err)
	if not reported[msg] then
		reported[msg] = true
		pcall(log.write, '[sniper] ' .. msg)
		-- print est muet en jeu : la panne doit se voir pour être rapportée
		pcall(game_ui.notify, 'Steve', msg:sub(1, 160))
	end
end

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and type(value) == 'string' then return value end
	end
	return default
end

local function title() return tr('ds_sniper_title', 'Synchronized shot') end

local function lineOf(name) return tr('ds_sniper_say_' .. name, name) end

--- Steve répond ; sans dialogue du jeu, une notification.
local function say(name)
	if not game_ui.speak('ds_sniper_say_' .. name, 'steve', lineOf(name)) then
		game_ui.notify(tr('ds_sniper_steve', 'Steve'), lineOf(name))
	end
end

--- Au lancement : la sauvegarde du jeu doit retrouver une réplique en cours.
function steve_sniper.preload()
	pcall(require, 'localization/steve_sniper')
	for _, name in ipairs(steve_sniper.LINES) do game_ui.register('ds_sniper_say_' .. name, 'steve', lineOf(name)) end
end

local function call(object, name)
	if not object or type(object[name]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[name], object)
	if ok then return a, b end
end

--- Aucun mur entre les deux points ? Raycast indisponible : la vue reste ouverte, et c'est noté.
local function clearLine(x1, y1, x2, y2)
	local player = getPlayerActor and getPlayerActor() or nil
	local mask = world and world.BITMASK_WORLD
	if not player or not mask or type(player.runGenericRaycastNoObject) ~= 'function' then
		fail('vue', 'raycast indisponible')
		return true
	end
	local ok, clear = pcall(function()
		local height = player.getVirtualHeight and player:getVirtualHeight() or player.virtualHeight
		local hit = player:runGenericRaycastNoObject(x1, y1, x2, y2, height, 0, mask)
		local free = not hit.fixture
		if hit.reset then hit:reset() end
		return free
	end)
	if not ok then fail('vue', clear) end
	return not ok or clear
end

local function playerActorOf() return getPlayerActor and getPlayerActor() or nil end

local function playerSees(x, y)
	local player = playerActorOf()
	if not player then return true end
	local ok, px, py = pcall(player.getCenter, player)
	return not ok or not px or clearLine(px, py, x, y)
end

local function inRects(x, y, rects)
	for _, r in ipairs(rects or state and state.owner.sniperRoofs or {}) do
		if x >= r.x0 and x <= r.x1 and y >= r.y0 and y <= r.y1 then return true end
	end
	return false
end

--- Tuile sous un toit ? Comme envController:getPosUnderRoof, absent du bac à sable des mods.
local function tileRoofed(x, y)
	local ok, roofed = pcall(function()
		local grid = game.worldObject:getFloorTileGrid()
		return grid.tiles[grid:worldToIndex(x, y)].roofObstructed
	end)
	return ok and roofed == true
end

--- Le point est-il sous un toit (ou dans un bâtiment déclaré par la carte) ?
function steve_sniper.underRoof(x, y, rects)
	return inRects(x, y, rects) or tileRoofed(x, y)
end

--- Aucun mur visible entre Steve (ox, oy) et la cible (x, y) ? Voir l'en-tête.
local function lineOfFire(ox, oy, x, y)
	local dx, dy = ox - x, oy - y
	local d = math.sqrt(dx * dx + dy * dy)
	if d < 1 then return true end
	local n, step = math.min(d, steve_sniper.LINE_RANGE), steve_sniper.LINE_STEP
	local ux, uy = dx / d, dy / d
	local px, py = call(playerActorOf(), 'getCenter')
	local indoors = px and steve_sniper.underRoof(px, py)
	local last = math.ceil(n / step)
	local function at(k)
		local t = math.min(k * step, n)
		return x + ux * t, y + uy * t
	end
	local first = nil
	for k = 0, last + 1 do
		local open = false
		if k <= last then
			local ax, ay = at(k)
			open = not inRects(ax, ay) and (indoors or not tileRoofed(ax, ay))
		end
		if open and not first then
			first = k
		elseif not open and first then
			-- un morceau à ciel ouvert ; au bord d'un toit, sa façade ne compte pas
			local a = first > 0 and first + steve_sniper.ROOF_EDGE or first
			local b = k <= last and k - 1 - steve_sniper.ROOF_EDGE or k - 1
			first = nil
			if b > a then
				local ax, ay = at(a)
				local bx, by = at(b)
				if not clearLine(bx, by, ax, ay) then return false end
			end
		end
	end
	return true
end

--- Pourquoi Steve ne peut pas tirer sur ce point : 'mur', 'dedans', ou nil.
local function hidden(x, y)
	local at_ = state.owner.sniperWindow
	if at_ and not state.owner.sniperPerch then
		if not clearLine(at_.vx or at_.x, at_.vy or at_.y, x, y) then return 'mur' end
		return nil
	end
	if steve_sniper.underRoof(x, y) then return 'dedans' end
	local from = state.owner.sniperFrom
	if not lineOfFire(from and from.x or x + steve_sniper.ROOF.x, from and from.y or y + steve_sniper.ROOF.y, x, y) then
		return 'mur'
	end
end

local function alive(npc)
	if not npc or npc.IN_DEATH_QUEUE or npc._isValid == false then return false end
	if call(npc, 'isDead') then return false end
	-- à terre (scripts/downed.lua) : il est vivant et s'abat ; un faux mort qui n'a pas bougé
	-- reste un « cadavre » pour Steve, et celui que Sean est en train d'achever est à Sean
	local st = npc.__dsDown
	if st and (st.finisher or st.feign and not st.rising) then return false end
	return not call(npc, 'isUnconscious')
end

--- À terre ou rampant : moins menaçant qu'un infecté debout.
local function grounded(npc)
	return npc.__dsDown ~= nil or npc.__dsMaim == 'crawl' or npc.__dsMaim == 'head'
end

--- La manette est-elle en main ? (le jeu bascule au premier bouton ou mouvement)
local function padUI()
	local ok, keyboard = pcall(function() return inputService:isKeyboard() end)
	return ok and keyboard == false
end

local function padName(button, default)
	local ok, name = pcall(function() return joystickHandler:getKeyDisplay(button) end)
	return ok and type(name) == 'string' and name or default
end

local function fireName()
	if padUI() then return padName(steve_sniper.PAD_CALL, 'Back') end
	return tostring(mod_keys.label('sniperFire'))
end

local function chime(kind)
	pcall(function() sound:play(steve_sniper.SOUNDS[kind], playerActorOf()) end)
end

local function refuse(line)
	chime('refuse')
	say(line)
end

function steve_sniper.enabled(owner)
	if not owner or owner.modeActive ~= true or owner.mode == 'night' then return false end
	if owner.sniperSupport ~= nil then return owner.sniperSupport == true end
	-- Retiré de QUARANTAINE (retour de jeu) : Steve et son laser n'ont rien à faire
	-- hors campagne. Sans sniperSupport posé par la campagne, le tir synchronisé est coupé.
	return false
end

--- Comme les tourelles : rien en pause, dialogue, fenêtre, cinématique, drone ou à la mort.
local function ready()
	if state.owner.playerDead or state.owner.sheltered or not bonus_window.canOpen() then return false end
	local current = call(playerActorOf(), 'getState')
	local id = type(current) == 'table' and current.id
	return id ~= 'player_viewing_camera' and id ~= 'player_dummy' and id ~= 'player_game_over'
end

--- L'entrée de `owner.zombies` sous le point, ou nil : la plus proche, debout avant à terre.
local function pick(x, y)
	local best, bestScore = nil, nil
	local radius = steve_sniper.PICK_RADIUS ^ 2
	for _, z in ipairs(state.owner.zombies or {}) do
		if alive(z.actor) then
			local zx, zy = call(z.actor, 'getCenter')
			if zx then
				local d = (zx - x) ^ 2 + (zy - y) ^ 2
				local score = d + (grounded(z.actor) and radius or 0)
				if d <= radius and (not bestScore or score < bestScore) then best, bestScore = z, score end
			end
		end
	end
	return best
end

--- Manette : l'infecté dans l'axe du stick droit ; stick au repos, rien.
local function padTarget()
	local px, py = call(playerActorOf(), 'getCenter')
	if not px then return nil end
	local sx, sy = 0, 0
	pcall(function()
		sx = joystickHandler:getAxisValue(joystickHandler:getActionKey('camx')) or 0
		sy = joystickHandler:getAxisValue(joystickHandler:getActionKey('camy')) or 0
	end)
	local length = math.sqrt(sx * sx + sy * sy)
	if length < steve_sniper.STICK then return nil end
	local best, score, cone = nil, nil, math.cos(math.rad(steve_sniper.PAD_CONE))
	for _, z in ipairs(state.owner.zombies or {}) do
		local x, y = call(z.actor, 'getCenter')
		if x and alive(z.actor) then
			local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if d <= steve_sniper.HINT_RANGE then
				local c = ((x - px) * sx + (y - py) * sy) / math.max(1, d * length)
				local rank = c - (grounded(z.actor) and 1 or 0)
				if c >= cone and (not score or rank > score) and playerSees(x, y) then best, score = z, rank end
			end
		end
	end
	return best
end

--- L'infecté visé, au viseur ou au stick.
local function aimed()
	if padUI() then return padTarget() end
	local x, y
	pcall(function() x, y = camera:mousePosition() end)
	return x and pick(x, y) or nil
end

local function indexOf(z)
	for i, other in ipairs(state.marks) do
		if other == z then return i end
	end
end

local function endOrder()
	state.pending, state.ordered, state.paid, state.waiting = nil, {}, false, false
end

--- Les marques des morts (et des infectés retirés de la partie) tombent.
local function prune()
	if #state.marks == 0 then return end
	local present = {}
	for _, z in ipairs(state.owner.zombies or {}) do present[z] = true end
	for i = #state.marks, 1, -1 do
		local z = state.marks[i]
		if not present[z] or not alive(z.actor) then
			table.remove(state.marks, i)
			state.ordered[z], state.clear[z] = nil, nil
		end
	end
end

local function mark(z)
	if indexOf(z) then return end
	if z.actor.__dsBoss then
		if state.bossSaid ~= z then
			state.bossSaid = z
			refuse('boss')
		end
		return
	end
	local x, y = call(z.actor, 'getCenter')
	if not x or hidden(x, y) == 'dedans' or not playerSees(x, y) then return end
	if #state.marks >= steve_sniper.MAX_MARKS then
		local oldest
		for i, other in ipairs(state.marks) do
			if not state.ordered[other] then oldest = i break end
		end
		if not oldest then return end
		state.clear[table.remove(state.marks, oldest)] = nil
	end
	state.marks[#state.marks + 1] = z
	state.clear[z] = hidden(x, y) == nil
	chime('mark')
end

--- Marque ce que Sean vise, après AIM_DWELL.
local function autoMark(dt)
	local z = aimed()
	state.hover = z
	if z ~= state.muted then state.muted = nil end
	if z ~= state.aimZ then state.aimZ, state.aimTime = z, 0 end
	if not z or z == state.muted or state.orders <= 0 then return end
	state.aimTime = state.aimTime + dt
	if state.aimTime >= steve_sniper.AIM_DWELL then mark(z) end
end

--- La touche « abattre ».
local function order()
	prune()
	if state.pending then
		chime('refuse')
		game_ui.notify(title(), tr('ds_sniper_wait', 'Order already given: Steve is aiming'))
	elseif state.orders <= 0 then
		refuse('empty')
	elseif #state.marks == 0 then
		chime('refuse')
		game_ui.notify(title(), string.format(tr('ds_sniper_hint', 'Aim at an infected to mark it (%d orders left)'),
			state.orders))
	elseif state.cooldown > 0 then
		refuse('reload')
	else
		state.pending, state.paid, state.waiting, state.ordered = steve_sniper.DELAY, false, false, {}
		for _, z in ipairs(state.marks) do state.ordered[z] = true end
		chime('mode')
		say('order')
	end
end

--- La touche « retirer » : la marque visée, sinon toutes, et l'ordre en attente.
local function unmark()
	prune()
	local z = aimed()
	local i = z and indexOf(z)
	if i then
		table.remove(state.marks, i)
		state.ordered[z], state.clear[z] = nil, nil
		state.muted = z
		if state.pending and not next(state.ordered) then endOrder() end
	elseif #state.marks > 0 then
		state.marks, state.clear, state.muted = {}, {}, z
		endOrder()
		game_ui.notify(title(), tr('ds_sniper_cancel', 'Marks cleared'))
	else
		return false
	end
	chime('refuse')
	return true
end

function steve_sniper.joyPress(button)
	if not state then return false end
	local ok, used = pcall(function()
		if button ~= steve_sniper.PAD_CALL or not ready() then return false end
		prune()
		if #state.marks == 0 then return false end -- le mode de tir change, comme toujours
		order()
		state.held[button] = true
		return true
	end)
	if not ok then fail('manette', used) end
	return ok and used == true
end

--- Le relâché d'un bouton retenu est retenu aussi.
function steve_sniper.joyRelease(button)
	if not state or not state.held[button] then return false end
	state.held[button] = nil
	return true
end

--- @return vrai si la touche a servi
function steve_sniper.keyPress(pressed)
	if not state then return false end
	local ok, used = pcall(function()
		if mod_keys.matches('sniperFire', pressed) then
			if not ready() then return false end
			order()
			return true
		end
		if mod_keys.matches('sniper', pressed) and ready() then return unmark() end
		return false
	end)
	if not ok then fail('touche', used) end
	return ok and used == true
end

--- Seulement si une de ces touches est un bouton de souris : les clics restent à l'arme.
function steve_sniper.mousePress(button) return steve_sniper.keyPress(button) end

--- Les dormeurs proches d'une cible entendent le coup.
local function noise(points, player)
	local owner, limit = state.owner, steve_sniper.NOISE_RADIUS ^ 2
	for _, z in ipairs(owner.zombies or {}) do
		if alive(z.actor) and owner:isDormantZombie(z) then
			local zx, zy = call(z.actor, 'getCenter')
			for _, p in ipairs(zx and points or {}) do
				if (zx - p.x) ^ 2 + (zy - p.y) ^ 2 <= limit then
					owner:wakeZombie(z, player, 'tir')
					break
				end
			end
		end
	end
end

--- Les balles partent : traits, dégâts, bruit. @return le nombre d'abattus
local function shoot(targets)
	local player = playerActorOf()
	local kind = actor and actor.DAMAGE_TYPE and actor.DAMAGE_TYPE.BULLET
	local points, down = {}, 0
	for _, z in ipairs(targets) do
		local npc = z.actor
		local x, y = call(npc, 'getCenter')
		if x then
			points[#points + 1] = { x = x, y = y }
			-- le bout du canon de Steve sur son toit (campagne), sinon hors champ
			local from = state.muzzle or state.owner.sniperFrom
			state.tracers[#state.tracers + 1] = { x = x, y = y, time = steve_sniper.TRACER_TIME,
				fx = from and from.x or x + steve_sniper.ROOF.x, fy = from and from.y or y + steve_sniper.ROOF.y }
		end
		npc.__dsSureKill = true -- tir mortel : pas de zombie à terre (scripts/downed.lua)
		local ok, err = pcall(function() npc:takeDamage(steve_sniper.DAMAGE, kind, player, nil) end)
		npc.__dsSureKill = nil
		if not ok then fail('degats', err) end
		if not alive(npc) then down = down + 1 end
		if x then
			local heard, why = pcall(function() sound:playWorld(steve_sniper.SOUND, nil, x, y) end)
			if not heard then fail('son', why) end
		end
	end
	local woke, why = pcall(noise, points, player)
	if not woke then fail('reveil', why) end
	return down
end

--- L'ordre mûr : ceux dont la ligne est dégagée tombent, les autres attendent.
local function fire()
	local targets, left = {}, 0
	for i = #state.marks, 1, -1 do
		local z = state.marks[i]
		if state.ordered[z] then
			if state.clear[z] then
				targets[#targets + 1] = z
				table.remove(state.marks, i)
				state.ordered[z], state.clear[z] = nil, nil
			else
				left = left + 1
			end
		end
	end
	if #targets > 0 then
		if not state.paid then
			state.paid, state.orders, state.cooldown = true, state.orders - 1, steve_sniper.COOLDOWN
		end
		local down = shoot(targets)
		game_ui.notify(title(), string.format(tr('ds_sniper_shot', '%d down, %d orders left'), down, state.orders))
	end
	if left == 0 then
		if #targets == 0 and not state.paid then refuse('lost') end
		endOrder()
	elseif not state.waiting then
		state.waiting = true
		say('blocked')
	end
end

--- Couverture depuis la fenêtre : le laser se pose, puis le coup part. Sans ordre dépensé ;
--- elle attend pendant un ordre du joueur.
local function cover(dt)
	local plan = state.owner.sniperWindow and state.owner.sniperCover
	if not plan then return end
	if state.aiming and state.aiming.auto then return end
	if state.coverPlan ~= plan then
		state.coverPlan, state.coverLeft, state.coverWait = plan, plan.tirs or 4, 1
		chime('mode')
		game_ui.notify(title(), tr('ds_sniper_window', 'Steve is at the window across the street: he covers you.'))
	end
	if state.coverLeft <= 0 or state.pending or not bonus_window.canOpen() then
		state.aiming = nil
		return
	end
	local aiming = state.aiming
	if not aiming then
		state.coverWait = state.coverWait - dt
		if state.coverWait > 0 then return end
		local px, py = call(playerActorOf(), 'getCenter')
		local best, bestDistance = nil, steve_sniper.COVER_RANGE ^ 2
		for _, z in ipairs(px and state.owner.zombies or {}) do
			local x, y = call(z.actor, 'getCenter')
			if x and alive(z.actor) and not z.actor.__dsBoss and not state.owner:isDormantZombie(z)
				and not hidden(x, y) then
				local d = (x - px) ^ 2 + (y - py) ^ 2
				if d <= bestDistance then best, bestDistance = z, d end
			end
		end
		if best then state.aiming = { z = best, time = steve_sniper.COVER_AIM } end
	elseif not alive(aiming.z.actor) or hidden(aiming.z.actor:getCenter()) then
		state.aiming = nil
	else
		aiming.time = aiming.time - dt
		if aiming.time <= 0 then
			state.aiming = nil
			state.coverLeft, state.coverWait = state.coverLeft - 1, steve_sniper.COVER_GAP
			shoot({ aiming.z })
		end
	end
end

--- Combat engagé : un infecté réveillé que Sean voit, à portée. Retombe après `quiet` s.
local function engaged(dt, px, py)
	local cfg = config.sniperAuto
	state.combat = math.max(0, (state.combat or 0) - dt)
	for _, z in ipairs(state.owner.zombies or {}) do
		if alive(z.actor) and not state.owner:isDormantZombie(z) then
			local x, y = call(z.actor, 'getCenter')
			if x and (x - px) ^ 2 + (y - py) ^ 2 <= cfg.engage ^ 2 and playerSees(x, y) then
				state.combat = cfg.quiet
				break
			end
		end
	end
	if state.combat <= 0 then state.saidReload = nil end
	return state.combat > 0
end

--- Un coup sur ce point réveillerait-il un dormeur ? Steve s'en garde de lui-même.
local function wouldWake(x, y)
	local limit = steve_sniper.NOISE_RADIUS ^ 2
	for _, z in ipairs(state.owner.zombies or {}) do
		if alive(z.actor) and state.owner:isDormantZombie(z) then
			local zx, zy = call(z.actor, 'getCenter')
			if zx and (zx - x) ^ 2 + (zy - y) ^ 2 <= limit then return true end
		end
	end
	return false
end

--- La cible que Steve se choisit : debout avant à terre, puis la plus proche de Sean ; celle que
-- Sean a dans son viseur en dernier (il ne lui vole pas son tir).
local function autoPick(px, py)
	local cfg = config.sniperAuto
	local best, bestScore = nil, nil
	for _, z in ipairs(state.owner.zombies or {}) do
		local x, y = call(z.actor, 'getCenter')
		if x and alive(z.actor) and not z.actor.__dsBoss and not state.owner:isDormantZombie(z) then
			local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
			local score = d + (grounded(z.actor) and 100000 or 0) + (z == state.hover and 10000 or 0)
			if d <= cfg.engage and (not bestScore or score < bestScore)
				and not hidden(x, y) and playerSees(x, y) and not wouldWake(x, y) then
				best, bestScore = z, score
			end
		end
	end
	return best
end

--- Steve se débrouille : chargeur, cadence, pose du laser, tir.
local function autonomy(dt)
	local cfg = config.sniperAuto
	local body = state.owner.sniperBody
	local auto = state.aiming and state.aiming.auto
	if not (cfg and cfg.enabled and state.owner.sniperPerch and body and body.pose ~= 'monte') or state.owner.sniperWindow then
		if auto then state.aiming = nil end
		return
	end
	if state.reload then
		state.reload = state.reload - dt
		if state.reload <= 0 then state.reload, state.mag = nil, cfg.magazine end
	end
	state.gap = math.max(0, (state.gap or 0) - dt)
	local px, py = call(playerActorOf(), 'getCenter')
	if not (px and ready()) or not engaged(dt, px, py) or state.pending then
		if auto then state.aiming = nil end
		return
	end
	if state.reload or state.gap > 0 then
		state.aiming = nil
		return
	end
	local aiming = state.aiming
	if aiming then
		local npc = aiming.z.actor
		if not alive(npc) or state.owner:isDormantZombie(aiming.z) or hidden(npc:getCenter()) then
			aiming, state.aiming = nil, nil
		end
	end
	if not aiming then
		local z = autoPick(px, py)
		if z then state.aiming = { z = z, time = cfg.aim, auto = true } end
		return
	end
	-- le délai ne court que le laser posé sur elle, Steve à l'arrêt
	if not state.onTarget then return end
	aiming.time = aiming.time - dt
	if aiming.time > 0 then return end
	state.aiming = nil
	shoot({ aiming.z })
	state.mag, state.gap = state.mag - 1, cfg.gap
	if state.mag <= 0 then
		state.reload = cfg.reload
		if not state.saidReload then
			state.saidReload = true
			say('reload')
		end
	end
end

--- La fenêtre éclairée d'où Steve tire (lui reste invisible), et l'éclair au coup de feu.
local function window(g, at_)
	g.setColor(70, 50, 38, 255)
	g.rectangle('fill', at_.x - 6, at_.y - 22, 12, 44)
	g.setColor(255, 190, 105, 215)
	g.rectangle('fill', at_.x - 4, at_.y - 20, 8, 40)
	g.setColor(40, 28, 22, 255)
	g.rectangle('fill', at_.x - 4, at_.y - 1, 8, 2)
	g.setColor(255, 40, 35, 255)
	g.circle('fill', at_.x - 1, at_.y + 4, 2)
	if #state.tracers > 0 then
		g.setColor(255, 225, 150, 230)
		g.circle('fill', at_.x - 7, at_.y + 4, 8)
	end
end

--- Quatre coins autour d'une cible : rouges, ternes si la ligne est coupée.
local function corners(g, x, y, r, open)
	g.setLineWidth(2)
	if open then g.setColor(235, 50, 40, 255) else g.setColor(150, 130, 125, 190) end
	for sx = -1, 1, 2 do
		for sy = -1, 1, 2 do
			g.line(x + sx * r, y + sy * (r - 6), x + sx * r, y + sy * r, x + sx * (r - 6), y + sy * r)
		end
	end
end

--- Un fil net et atténué du canon au point visé, dans la passe des lasers du jeu (la vision
-- nocturne le teinte avec la scène, les textes restent au-dessus).
local function beam(g, x0, y0, x1, y1)
	local c, width = steve_sniper.LASER_COLOR, steve_sniper.LASER_WIDTH
	g.setBlendMode('add', 'alphamultiply')
	g.setLineWidth(width * 3)
	g.setColor(c[1], c[2], c[3], 28)
	g.line(x0, y0, x1, y1)
	g.setLineWidth(width)
	g.setColor(c[1], c[2], c[3], steve_sniper.LASER_ALPHA)
	g.line(x0, y0, x1, y1)
	g.setColor(c[1], c[2], c[3], 230)
	g.rectangle('fill', x1 - 1, y1 - 1, 2, 2)
	g.setBlendMode('alpha', 'alphamultiply')
end

--- Le laser : jamais à travers un mur.
function steve_sniper.drawLaser()
	if not (state and state.beam) then return end
	local g = love.graphics
	local width = g.getLineWidth()
	local shader = g.getShader and g.getShader()
	if g.setShader then g.setShader() end
	local b = state.beam
	beam(g, b.x0, b.y0, b.x1, b.y1)
	if g.setShader then g.setShader(shader) end
	g.setLineWidth(width)
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

--- La fenêtre, les coins des cibles et les traits de tir.
local function paint()
	if not state then return end
	local g = love.graphics
	local width = g.getLineWidth()
	local shader = g.getShader and g.getShader()
	if g.setShader then g.setShader() end
	local at_ = state.owner.sniperWindow
	if at_ and not state.owner.sniperPerch then window(g, at_) end
	if state.aiming then
		local x, y = call(state.aiming.z.actor, 'getCenter')
		local total = state.aiming.auto and config.sniperAuto.aim or steve_sniper.COVER_AIM
		if x then corners(g, x, y, 13 + 8 * math.max(0, state.aiming.time) / total, true) end
	end
	for _, z in ipairs(state.marks) do
		local x, y = call(z.actor, 'getCenter')
		if x then
			-- les coins d'une cible ordonnée se resserrent jusqu'au tir
			local tight = state.ordered[z] and math.max(0, state.pending or 0) / steve_sniper.DELAY or 0
			corners(g, x, y, 13 + 6 * tight, state.clear[z])
		end
	end
	g.setLineWidth(2)
	for _, t in ipairs(state.tracers) do
		g.setColor(255, 236, 190, math.floor(255 * math.max(0, t.time / steve_sniper.TRACER_TIME)))
		g.line(t.fx, t.fy, t.x, t.y)
	end
	if g.setShader then g.setShader(shader) end
	g.setLineWidth(width)
	g.setColor(255, 255, 255, 255)
end

--- Dans le monde, sur le noir : aux couleurs de la vision nocturne quand elle est allumée.
function steve_sniper.draw()
	if not state then return end
	world_layer.overlay(love.graphics, paint)
end

--- L'invite « abattre », près de la première cible marquée.
local function prompts()
	local list = {}
	local z = state.marks[1]
	local x, y = call(z and z.actor, 'getCenter')
	if x and bonus_window.canOpen() then
		local row
		if state.waiting then
			row = { false, tr('ds_sniper_noline', 'Steve waits for a clear line') }
		elseif not state.pending then
			local pad = padUI()
			row = { fireName(), string.format(tr('ds_sniper_prompt', 'Take them down (%d)'), #state.marks),
				pad = pad and steve_sniper.PAD_CALL or nil }
		end
		if row then list[1] = { x = x, y = y, above = 26, rows = { row } } end
	end
	if state.prompts then pcall(state.prompts.show, state.prompts, list) end
end

--- Écart d'angle ramené entre -pi et pi.
local function wrapped(a) return (a + math.pi) % (2 * math.pi) - math.pi end

--- Angle du corps pour que l'axe du canon, `side` px à droite du pivot, passe par (tx, ty).
function steve_sniper.barrelAngle(x, y, tx, ty, side)
	local dx, dy = tx - x, ty - y
	local d = math.sqrt(dx * dx + dy * dy)
	if d < 1 then return 0 end
	return math.atan2(dy, dx) - math.asin(math.max(-1, math.min(1, side / d)))
end

--- Le point le plus loin vers (x, y) qu'aucun mur ne cache depuis (ox, oy).
function steve_sniper.reach(ox, oy, x, y)
	if lineOfFire(ox, oy, x, y) then return x, y end
	local low, high = 0, 1
	for _ = 1, 7 do
		local k = (low + high) / 2
		if lineOfFire(ox, oy, ox + (x - ox) * k, oy + (y - oy) * k) then low = k else high = k end
	end
	return ox + (x - ox) * low, oy + (y - oy) * low
end

--- Steve glisse le long du bord vers ce qu'il vise, et revient à son poste au calme.
local function post(dt, focusY)
	local owner = state.owner
	local body, perch = owner.sniperBody, owner.sniperPerch
	if not (body and perch) then
		state.post = nil
		return
	end
	if body.pose == 'marche' and not state.post then return end -- il arrive encore
	local rail = owner.sniperRail
	local at_ = state.post or { x = body.x, y = body.y }
	state.post = at_
	local goal = perch.y
	if rail and focusY and (state.combat or 0) > 0 then
		goal = math.max(rail.y0, math.min(rail.y1, focusY))
		if math.abs(goal - at_.y) < config.sniperAuto.slack and not state.moving then goal = at_.y end
	end
	local step = config.sniperAuto.walk * dt
	local dy = goal - at_.y
	state.moving = math.abs(dy) > 0.5
	at_.x, at_.y = perch.x, math.abs(dy) <= step and goal or at_.y + (dy > 0 and step or -step)
	body.x, body.y = at_.x, at_.y
	if state.moving then
		body.pose, body.t, body.legs = 'marche', state.time, dy > 0 and math.pi / 2 or -math.pi / 2
	else
		body.pose = 'toit'
	end
	owner.sniperFrom = at_
end

--- Où le joueur vise : le viseur à la souris, l'axe du stick droit à la manette.
local function reticle(px, py)
	if not padUI() then
		local x, y
		pcall(function() x, y = camera:mousePosition() end)
		if x then return x, y end
	end
	local sx, sy = 0, 0
	pcall(function()
		sx = joystickHandler:getAxisValue(joystickHandler:getActionKey('camx')) or 0
		sy = joystickHandler:getAxisValue(joystickHandler:getActionKey('camy')) or 0
	end)
	local length = math.sqrt(sx * sx + sy * sy)
	if length >= steve_sniper.STICK then
		state.stick = { sx / length, sy / length }
	end
	local d = state.stick or { 0, -1 }
	return px + d[1] * steve_sniper.LEAD, py + d[2] * steve_sniper.LEAD
end

--- La cible marquée que le fusil suit : debout et à découvert d'abord.
local function primary()
	local best, score = nil, nil
	for i, z in ipairs(state.marks) do
		local s = (state.clear[z] and 0 or 100) + (grounded(z.actor) and 10 or 0) + i
		if not score or s < score then best, score = z, s end
	end
	return best
end

--- Corps, canon et laser vers la cible (tir en cours, marque), sinon vers le viseur.
local function aim(dt)
	state.time = state.time + dt
	state.clear, state.beam, state.muzzle, state.onTarget = {}, nil, nil, false
	local owner = state.owner
	local px, py = call(playerActorOf(), 'getCenter')
	if not px or owner.playerDead or owner.sheltered then return end
	for _, z in ipairs(state.marks) do
		local x, y = call(z.actor, 'getCenter')
		state.clear[z] = x ~= nil and hidden(x, y) == nil
	end
	local focus = state.aiming and state.aiming.z or primary()
	local tx, ty
	if focus then tx, ty = call(focus.actor, 'getCenter') end
	post(dt, ty)
	for _, z in ipairs(state.marks) do -- depuis là où il est maintenant
		local x, y = call(z.actor, 'getCenter')
		state.clear[z] = x ~= nil and hidden(x, y) == nil
	end
	local body = owner.sniperBody
	if body == false then return end -- toit pas à l'écran : ni Steve ni son laser
	if not tx then
		-- rien à viser : le viseur du joueur, tant que Steve a de quoi tirer
		if (state.orders <= 0 and (state.combat or 0) <= 0) or steve_sniper.underRoof(px, py) then return end
		tx, ty = reticle(px, py)
	end
	local from = owner.sniperFrom or { x = px + steve_sniper.ROOF.x, y = py + steve_sniper.ROOF.y }
	if owner.sniperWindow and not owner.sniperPerch then from = owner.sniperWindow end
	local forward, side = 0, 0
	if body then
		if body.pose == 'marche' and not state.post then -- son arrivée : le fusil suit la marche
			state.angle, state.dist = body.angle, nil
			return
		end
		from = body
		forward, side = steve_look.barrel(body, love and love.timer and love.timer.getTime() or state.time)
	end
	local wanted = steve_sniper.barrelAngle(from.x, from.y, tx, ty, side)
	local turn = steve_sniper.TURN * dt
	local angle = state.angle or body and body.angle or wanted
	local off = wrapped(wanted - angle)
	angle = math.abs(off) <= turn and wanted or angle + (off > 0 and turn or -turn)
	state.angle = angle
	if body then body.angle = angle end
	local d = math.sqrt((tx - from.x) ^ 2 + (ty - from.y) ^ 2)
	local dist = math.min(state.dist or d, d + 500) -- au-delà de l'écran, rien à lisser
	local grow = steve_sniper.EXTEND * dt
	dist = math.abs(d - dist) <= grow and d or dist + (d > dist and grow or -grow)
	state.dist = dist
	state.onTarget = focus ~= nil and angle == wanted and dist == d and not state.moving
	if d < steve_sniper.MIN_AIM then return end
	local c, s = math.cos(angle), math.sin(angle)
	local mx, my = from.x + c * forward - s * side, from.y + s * forward + c * side
	local along = math.sqrt(math.max(0, dist * dist - side * side))
	if along <= forward then return end
	local ex, ey = from.x + c * along - s * side, from.y + s * along + c * side
	ex, ey = steve_sniper.reach(mx, my, ex, ey)
	state.muzzle = { x = mx, y = my }
	state.beam = { x0 = mx, y0 = my, x1 = ex, y1 = ey }
end

--- La consigne, au premier infecté à portée.
local function introduce()
	if state.introduced or not bonus_window.canOpen() then return end
	local px, py = call(playerActorOf(), 'getCenter')
	for _, z in ipairs(px and state.owner.zombies or {}) do
		local x, y = call(z.actor, 'getCenter')
		if x and alive(z.actor) and (x - px) ^ 2 + (y - py) ^ 2 <= steve_sniper.HINT_RANGE ^ 2 then
			state.introduced = true
			if padUI() then
				game_ui.notify(title(), string.format(tr('ds_sniper_intro_pad',
					'Steve covers you. Aim with the right stick to mark. %s: take them down.'), fireName()))
			else
				game_ui.notify(title(), string.format(tr('ds_sniper_intro',
					'Steve covers you. Aim at an infected to mark it. %s: take them down. %s: clear.'),
					fireName(), tostring(mod_keys.label('sniper'))))
			end
			return
		end
	end
end

local function attach(name, depth, draw)
	local drawer = { draw = function()
		if not state or state.drawFailed then return end
		local ok, err = pcall(draw)
		if not ok then
			state.drawFailed = true
			fail('dessin', err)
			pcall(love.graphics.setColor, 255, 255, 255, 255)
		end
	end }
	local ok, err = pcall(priorityRenderer.add, priorityRenderer, drawer, depth)
	if ok then
		state.drawers[name] = drawer
	else
		state.drawFailed = true
		fail('affichage', err)
	end
end

local function attachDrawing()
	if next(state.drawers) or state.drawFailed or not (priorityRenderer and priorityRenderer.add) then return end
	local base = render and tonumber(render.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	local laser = radiosity and tonumber(radiosity.RENDER_DEPTH)
	attach('laser', laser and laser + 1 or steve_sniper.LASER_DEPTH, steve_sniper.drawLaser)
	attach('marks', base + steve_sniper.DRAW_OFFSET, steve_sniper.draw)
end

local function start(owner)
	pcall(require, 'localization/steve_sniper')
	local same = kept and kept.world == owner.currentWorldObj and owner.currentWorldObj ~= nil and kept or nil
	state = { owner = owner, world = owner.currentWorldObj, marks = {}, ordered = {}, clear = {}, tracers = {},
		orders = same and same.orders or steve_sniper.ORDERS, introduced = same and same.introduced,
		cooldown = 0, pending = nil, time = 0, aimTime = 0, held = {}, drawers = {},
		mag = config.sniperAuto and config.sniperAuto.magazine or 0, gap = 0, combat = 0 }
	pcall(function() state.prompts = key_prompts.new('sniper') end)
	state.handler = {
		handleKeyPress = function(_, key) return steve_sniper.keyPress(key) end,
		handleMouseClick = function(_, button) return steve_sniper.mousePress(button) end,
		handleKeyRelease = function() return false end,
		onJoyPress = function(_, button) return steve_sniper.joyPress(button) end,
		onJoyRelease = function(_, button) return steve_sniper.joyRelease(button) end,
	}
	local ok, err = pcall(function() inputService:addHandler(state.handler, steve_sniper.INPUT_DEPTH) end)
	if not ok then fail('touches', err) end
end

--- Changement de carte, fin de partie. Idempotent.
function steve_sniper.stop()
	local old = state
	state = nil
	if not old then return end
	kept = { world = old.world, orders = old.orders, introduced = old.introduced }
	if old.prompts then pcall(old.prompts.clear, old.prompts) end
	if old.handler then pcall(function() inputService:removeHandler(old.handler) end) end
	for _, drawer in pairs(old.drawers) do pcall(function() priorityRenderer:remove(drawer) end) end
end

local function step(owner, dt)
	if not playerActorOf() then return end
	attachDrawing()
	if dt <= 0 then return end
	introduce()
	for i = #state.tracers, 1, -1 do
		local t = state.tracers[i]
		t.time = t.time - dt
		if t.time <= 0 then table.remove(state.tracers, i) end
	end
	if owner.playerDead or owner.sheltered then
		state.marks = {}
		endOrder()
		state.coverPlan, state.aiming = nil, nil
		aim(dt)
		prompts()
		return
	end
	state.cooldown = math.max(0, state.cooldown - dt)
	prune()
	if ready() then autoMark(dt) end
	autonomy(dt)
	aim(dt)
	if state.pending then
		state.pending = math.max(0, state.pending - dt)
		if state.pending <= 0 then fire() end
	end
	cover(dt)
	prompts()
end

--- À chaque image. Une panne coupe le tir jusqu'à la carte suivante.
function steve_sniper.update(owner, dt)
	local ok, err = pcall(function()
		if not steve_sniper.enabled(owner) then return steve_sniper.stop() end
		if owner.sniperFailed ~= nil and owner.sniperFailed == owner.currentWorldObj then return end
		if not state or state.world ~= owner.currentWorldObj then
			steve_sniper.stop()
			start(owner)
		end
		step(owner, dt)
	end)
	if not ok then
		fail('mise a jour', err)
		owner.sniperFailed = owner.currentWorldObj
		pcall(steve_sniper.stop)
	end
end

function steve_sniper.getState() return state end

return steve_sniper
