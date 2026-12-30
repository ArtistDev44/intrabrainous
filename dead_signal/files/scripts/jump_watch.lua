-- DEAD SIGNAL — relevé des infectés qui changent de place d'un coup (mode zombie).
--
-- Un joueur signale « des ennemis se téléportent » : ce relevé dit lequel, de combien et ce que
-- faisait le mod. À chaque image, la place dessinée de chaque infecté est comparée à celle de
-- l'image d'avant ; un pas plus long que SPEED × dt + MARGIN, à l'écran, est un saut. S'y ajoute
-- un infecté qui naît sous les yeux du joueur (« apparu »).
--
-- Dix lignes par partie au plus, dans le journal et le compte rendu (tools/rapport.py). Rien à
-- l'écran, et jamais compté comme une faute du mod. Coût : une soustraction par infecté proche.
local log = require('scripts/log')
local horde_ai = require('scripts/horde_ai')
local near_zombies = require('scripts/near_zombies')
local view_cull = require('scripts/view_cull')
local zombie_anim = require('scripts/zombie_anim')
local pace = require('scripts/pace')

local jump_watch = {}

jump_watch.SPEED = 650   -- px/s : plus vite que le plus vif des plongeons (570)
jump_watch.MARGIN = 4    -- px
jump_watch.MAX = 10      -- lignes par partie
jump_watch.JOIN = 0.3    -- s : les pas d'un même saut ne font qu'une ligne
jump_watch.BORDER = 16   -- px : à cheval sur le bord, il se voit encore
jump_watch.HIDDEN = 50000 -- px : dessiné hors du monde, il est caché (morsure, corps muraux)

local lines, total, clock, frame = {}, 0, 0, 0
local world, broken
local turn = 0
local seen = setmetatable({}, { __mode = 'k' }) -- [npc] = { x, y, frame, action, line, till }

local function short(id) return (tostring(id or '?'):gsub('^goon_', '')) end

--- Ce que le mod fait faire à ce zombie, en un mot.
function jump_watch.actionOf(z, npc, px, py)
	local down = npc.__dsDown
	if down then return down.rising and 'releve' or down.slide and 'jete a terre' or 'a terre' end
	if npc.__dsVaulting then return 'fenetre' end
	if npc.__dsNest then return 'dormeur' end
	local bite = package.loaded['scripts/bite']
	local grab = bite and bite.getState and bite.getState()
	if grab and grab.npc == npc then return 'morsure ' .. tostring(grab.phase) end
	local st = zombie_anim.stateOf(npc)
	if st then
		if st.leap then return st.dive and 'plongeon' or 'bond' end
		if pace.holdsPlace(npc) then return 'glissade' end
		if st.stun then return 'sonne' end
		if st.lunger and st.windup then return 'elan' end
		if st.down then return 'reception' end
		if st.feast then return 'repas' end
	end
	if z.doorGoal then return 'porte' end
	if px and (npc.x - px) ^ 2 + (npc.y - py) ^ 2 < 45 ^ 2 then return 'contact' end
	return 'marche'
end

local function visible(x, y)
	local x0, y0, x1, y1 = view_cull.rect(jump_watch.BORDER)
	return x >= x0 and x <= x1 and y >= y0 and y <= y1
end

local function add(kind, z, npc, distance, action, dt)
	total = total + 1
	if #lines >= jump_watch.MAX then return nil end
	local line = { kind = kind, distance = distance, steps = 1, category = tostring(z.category),
		state = short(horde_ai.stateID(npc)), action = action, at = clock, ms = dt * 1000 }
	lines[#lines + 1] = line
	log.write('[deplacement] ' .. jump_watch.describe(line))
	return line
end

--- @return une ligne lisible : « saut 24 px en 3 images; normal; etat:alert; action:sonne>contact; … »
function jump_watch.describe(line)
	return string.format('%s %.0f px en %d images; %s; etat:%s; action:%s; a:%d s; image:%.0f ms', line.kind,
		line.distance, line.steps, line.category, line.state, line.action, line.at, line.ms)
end

--- Lignes de la partie, pour le compte rendu. @return lignes, nombre de sauts en tout
function jump_watch.report()
	local out = {}
	for i, line in ipairs(lines) do out[i] = jump_watch.describe(line) end
	return out, total
end

local function look(owner, z, npc, dt, px, py)
	local x, y = npc.x, npc.y
	if type(x) ~= 'number' or type(y) ~= 'number' then return end
	local past = seen[npc]
	if not past then
		turn = (turn + 1) % 8
		past = { turn = turn }
		seen[npc] = past
		-- venu au monde en pleine partie, devant le joueur (ni ennemi de la carte, ni mort relevé)
		if frame > 1 and not (z.converted or z.risen or z.fallen) and px and visible(x, y) and owner.playerSeesPoint
			and owner:playerSeesPoint(getPlayerActor and getPlayerActor() or nil, px, py, { x = x, y = y }) then
			add('apparu', z, npc, 0, 'naissance', dt)
		end
	end
	local action
	if past.frame == frame - 1 then
		local moved = (x - past.x) ^ 2 + (y - past.y) ^ 2
		local limit = jump_watch.SPEED * dt + jump_watch.MARGIN
		-- NaN compris : la comparaison est fausse, scripts/body_guard.lua s'en charge
		if moved > limit * limit and moved < jump_watch.HIDDEN ^ 2 and (visible(x, y) or visible(past.x, past.y)) then
			local distance = math.sqrt(moved)
			action = jump_watch.actionOf(z, npc, px, py)
			if past.line and clock <= past.till then
				past.line.distance, past.line.steps = past.line.distance + distance, past.line.steps + 1
			elseif not past.till or clock > past.till then
				local before = past.action
				past.line = add('saut', z, npc, distance, before and before ~= action and before .. '>' .. action or action, dt)
			end
			past.till = clock + jump_watch.JOIN
		end
	end
	-- ce qu'il faisait juste avant : lu une image sur huit, cela suffit à le nommer
	if action or (frame + past.turn) % 8 == 0 then
		past.action = action or jump_watch.actionOf(z, npc, px, py)
	end
	past.x, past.y, past.frame = x, y, frame
end

--- Une image de jeu, une fois tout le mod passé : la place finale des corps.
function jump_watch.update(owner, dt)
	if broken or not dt or dt <= 0 or not owner.mode then return end
	local ok, err = pcall(function()
		local now = game and game.worldObject
		if now ~= world then
			world, frame = now, 0
			seen = setmetatable({}, { __mode = 'k' })
		end
		frame, clock = frame + 1, clock + dt
		local px, py = owner:getPlayerPos()
		for _, z in ipairs(near_zombies.list(owner)) do
			local npc = z.actor
			if npc and not npc.dead then look(owner, z, npc, dt, px, py) end
		end
	end)
	if not ok then
		broken = true
		log.write('[deplacement] ERREUR, relevé arrêté : ' .. tostring(err))
	end
end

--- Nouvelle partie.
function jump_watch.reset()
	lines, total, clock, frame, world, broken = {}, 0, 0, 0, nil, nil
	seen = setmetatable({}, { __mode = 'k' })
end

return jump_watch
