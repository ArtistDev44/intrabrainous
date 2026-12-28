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
-- Ligne coupée : ni laser ni tir, la marque reste et l'ordre attend qu'elle se dégage.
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
local log = require('scripts/log')
local game_ui = require('scripts/game_ui')
local mod_keys = require('scripts/mod_keys')
local bonus_window = require('scripts/bonus_window')
local key_prompts = require('scripts/key_prompts')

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
-- game/weapons/weapon_attachments/laser_pointer.lua : aimLineColor
steve_sniper.LASER_COLOR = { 0, 255, 165 }
steve_sniper.HINT_RANGE = 600     -- px : la consigne vient au premier infecté à cette distance
steve_sniper.LINE_RANGE = 640     -- px de ligne de tir vérifiés avant la cible
steve_sniper.LINE_STEP = 8
steve_sniper.ROOF_EDGE = 3        -- pas ignorés au bord d'un toit : sa façade
steve_sniper.LEAD = 120           -- px : le laser balaie devant le joueur
steve_sniper.SWEEP = 28           -- px de part et d'autre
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
local lineClass = nil -- la classe des lignes de visée du jeu (game/visual/aim_line)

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
	return not call(npc, 'isUnconscious')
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

--- L'entrée de `owner.zombies` sous le point, la plus proche, ou nil.
local function pick(x, y)
	local best, bestDistance = nil, steve_sniper.PICK_RADIUS ^ 2
	for _, z in ipairs(state.owner.zombies or {}) do
		if alive(z.actor) then
			local zx, zy = call(z.actor, 'getCenter')
			if zx then
				local d = (zx - x) ^ 2 + (zy - y) ^ 2
				if d <= bestDistance then best, bestDistance = z, d end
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
	local best, score = nil, math.cos(math.rad(steve_sniper.PAD_CONE))
	for _, z in ipairs(state.owner.zombies or {}) do
		local x, y = call(z.actor, 'getCenter')
		if x and alive(z.actor) then
			local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if d <= steve_sniper.HINT_RANGE then
				local c = ((x - px) * sx + (y - py) * sy) / math.max(1, d * length)
				if c >= score and playerSees(x, y) then best, score = z, c end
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
			local from = state.owner.sniperFrom -- Steve sur son toit (campagne), sinon hors champ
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
	if not plan then
		state.aiming = nil
		return
	end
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

--- Les lignes de visée du jeu (game/visual/aim_line), qu'un mod ne peut pas require : leur
--- classe est reprise sur la ligne du joueur (player.aimLineRenderer.line).
local function gameLines()
	if state.lines then return state.lines end
	pcall(function()
		local renderer = playerActorOf().aimLineRenderer
		local own = renderer.line or renderer.laserLightLine
		lineClass = lineClass or getmetatable(own).__index
		state.lines = { core = lineClass.new(renderer.line and renderer.line.thickness or 1.5),
			glow = lineClass.new(6) }
	end)
	return state.lines
end

--- Un laser, dessiné comme celui des armes (aim_line_renderer : halo additif laserLightLine,
--- puis la ligne sous le shader laserNoise, et le point), dans la couleur du pointeur laser.
local function beam(g, from, x, y)
	local c = steve_sniper.LASER_COLOR
	local lines = gameLines()
	if not lines then
		g.setLineWidth(1)
		g.setColor(c[1], c[2], c[3], 200)
		g.line(from.x, from.y, x, y)
		return
	end
	g.setBlendMode('add', 'alphamultiply')
	lines.glow:setCoords(from.x, from.y, x, y, color(c[1], c[2], c[3], 60))
	lines.glow:draw(0, 0)
	g.setColor(c[1], c[2], c[3], 90)
	g.circle('fill', x, y, 4)
	g.setBlendMode('alpha', 'alphamultiply')
	if g.setShader and shaders and shaders.laserNoise then g.setShader(shaders.laserNoise.shader) end
	lines.core:setCoords(from.x, from.y, x, y, color(c[1], c[2], c[3], 200))
	lines.core:draw(0, 0)
	g.setColor(c[1], c[2], c[3], 255)
	g.rectangle('fill', x - 1, y - 1, 2, 2)
	if g.setShader then g.setShader() end
end

--- Les lasers, dans la passe de ceux du jeu : jamais à travers un mur.
function steve_sniper.drawLaser()
	if not state then return end
	local g = love.graphics
	local width = g.getLineWidth()
	local shader = g.getShader and g.getShader()
	if g.setShader then g.setShader() end
	local from = state.from
	local at_ = state.owner.sniperWindow
	local perch = state.owner.sniperPerch -- poste fixe : ni fenêtre dessinée ni autre origine
	if at_ and state.aiming then
		local x, y = call(state.aiming.z.actor, 'getCenter')
		if x then beam(g, perch or at_, x, y) end
	elseif from and state.dot and #state.marks == 0 then
		beam(g, from, state.dot.x, state.dot.y)
	end
	for _, z in ipairs(state.marks) do
		local x, y = call(z.actor, 'getCenter')
		if x and from and state.clear[z] then beam(g, from, x, y) end
	end
	if g.setShader then g.setShader(shader) end
	g.setLineWidth(width)
	g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
end

--- Dans le monde, sur le noir : la fenêtre, les coins des cibles et les traits de tir.
function steve_sniper.draw()
	if not state then return end
	local g = love.graphics
	local width = g.getLineWidth()
	local shader = g.getShader and g.getShader()
	if g.setShader then g.setShader() end
	local at_ = state.owner.sniperWindow
	if at_ and not state.owner.sniperPerch then window(g, at_) end
	if at_ and state.aiming then
		local x, y = call(state.aiming.z.actor, 'getCenter')
		if x then corners(g, x, y, 13 + 8 * math.max(0, state.aiming.time) / steve_sniper.COVER_AIM, true) end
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

--- Où va le laser au repos, et quelles cibles marquées sont à découvert.
local function aim(dt)
	state.time = state.time + dt
	state.from = nil
	state.clear = {}
	local player = playerActorOf()
	local px, py = call(player, 'getCenter')
	if not px or state.owner.playerDead or state.owner.sheltered
		or (state.orders <= 0 and not state.pending) then
		state.dot = nil
		return
	end
	for _, z in ipairs(state.marks) do
		local x, y = call(z.actor, 'getCenter')
		state.clear[z] = x ~= nil and hidden(x, y) == nil
	end
	local cx, cy
	if not padUI() then pcall(function() cx, cy = camera:mousePosition() end) end
	-- devant le joueur, du côté où il regarde, en balayant
	local dx, dy = (cx or px) - px, (cy or py - 1) - py
	local d = math.sqrt(dx * dx + dy * dy)
	if d < 1 then dx, dy, d = 0, -1, 1 end
	dx, dy = dx / d, dy / d
	local side = math.sin(state.time * 1.4) * steve_sniper.SWEEP
	local gx = px + dx * steve_sniper.LEAD - dy * side
	local gy = py + dy * steve_sniper.LEAD + dx * side
	local k = math.min(1, dt * 8)
	local dot = state.dot or { x = gx, y = gy }
	state.dot = { x = dot.x + (gx - dot.x) * k, y = dot.y + (gy - dot.y) * k }
	local from = state.owner.sniperFrom or { x = px + steve_sniper.ROOF.x, y = py + steve_sniper.ROOF.y }
	-- joueur à l'intérieur, ou mur devant le point : pas de balayage
	if #state.marks > 0 or state.aiming
		or (not steve_sniper.underRoof(px, py) and lineOfFire(from.x, from.y, state.dot.x, state.dot.y)) then
		state.from = from
	end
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
		cooldown = 0, pending = nil, time = 0, aimTime = 0, held = {}, drawers = {} }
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
	pcall(function() shaders.laserNoise:update(dt) end)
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
