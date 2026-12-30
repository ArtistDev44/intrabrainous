-- DEAD SIGNAL — la cadence du combat (mode zombie). Réglages : config.pace.
--
--   - un coup reçu : personne ne frappe, ne bondit ni ne mord pendant cfg.hitRest ;
--   - un seul assaillant à la fois (pace.claim, zombie_anim.wrapMelee) ;
--   - une seule attaque spéciale à la fois (morsure, repousser, plongeon de loin), puis
--     cfg.specialGap sans autre : deux invites ne sont jamais à l'écran ensemble ;
--   - aucun corps debout ne recouvre le joueur (cfg.gap) ;
--   - un zombie ne se porte pas : « Carry » est retiré de ses interactions.
--
-- Tant que pace.update n'a pas tourné (autres modes, essais), rien n'est retenu.
local config = require('scripts/config')
local log = require('scripts/log')
local near_zombies = require('scripts/near_zombies')
local horde_ai = require('scripts/horde_ai')

local pace = {}

local active, clock = false, 0
local restUntil, specialAt = 0, 0
local holder, holderUntil = nil, 0
local player, health = nil, nil
local slides = {} -- [npc] = { t, span, x, y, tx, ty, hold, free }
local lastX, lastY -- le joueur à l'image d'avant

local max, min, sqrt = math.max, math.min, math.sqrt

local function cfg() return config.pace end

local function try(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then return nil end
	return a, b
end

local function anim() return require('scripts/zombie_anim') end

--- Vivant, debout ou non : mort et assommé ne comptent plus.
local function alive(npc)
	return npc.dead ~= true and try(npc, 'isDead') ~= true and try(npc, 'isUnconscious') ~= true
end

--- Un répit pour tous : les élans tombent, personne n'en arme un nouveau.
function pace.breathe(seconds)
	if not active then return end
	anim().quiet(seconds or cfg().breath, true)
end

--- Le joueur vient d'être touché.
function pace.hit()
	if not active then return end
	restUntil = max(restUntil, clock + cfg().hitRest)
	holder, holderUntil = nil, 0
	pace.breathe(cfg().hitRest)
end

--- Ce zombie peut-il armer une attaque ? Un seul à la fois. @param seconds durée de l'attaque
function pace.claim(npc, seconds)
	if not active or npc.__dsBoss then return true end
	if clock < restUntil then return false end
	if holder and holder ~= npc and clock < holderUntil and alive(holder) and not holder.__dsDown then
		return false
	end
	holder, holderUntil = npc, clock + (seconds or 1) + cfg().turnGap
	return true
end

--- Une prise commence : la place est à ce zombie, personne d'autre n'arme.
function pace.hold(npc, seconds)
	if active then holder, holderUntil = npc, clock + seconds end
end

--- Son attaque tombe : la place est libre.
function pace.drop(npc)
	if holder == npc then holder, holderUntil = nil, 0 end
end

--- Une attaque spéciale peut-elle commencer ?
function pace.canSpecial()
	return not active or (clock >= specialAt and clock >= restUntil)
end

function pace.startSpecial(seconds)
	if active then specialAt = clock + (seconds or 0) + cfg().specialGap end
end

function pace.endSpecial()
	if active then specialAt = clock + cfg().specialGap end
end

--- Jeté en arrière : le corps glisse jusque-là au lieu d'y apparaître.
-- @param hold s pendant lesquelles il reste sonné à l'arrivée ; span durée de la glissade
function pace.slide(npc, tx, ty, hold, span)
	local x, y = try(npc, 'getCenter')
	if not (active and x) then return false end
	span = span or cfg().slide
	slides[npc] = { t = 0, span = span, x = x, y = y, tx = tx, ty = ty, hold = hold or 0 }
	anim().stun(npc, span + (hold or 0), x, y)
	return true
end

--- Ramené à sa place à vitesse constante, sans être sonné ; vaut aussi pour un mort (un corps
--- resté dans le cadre d'une fenêtre ou sur un siège).
function pace.glide(npc, tx, ty)
	local x, y = try(npc, 'getCenter')
	if not (active and x) then return false end
	local d = sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
	if d > 1 then slides[npc] = { t = 0, span = d / cfg().glide, x = x, y = y, tx = tx, ty = ty, free = true } end
	return true
end

--- Sa place est tenue par une glissade, la morsure en cours ou un bond : aucune séparation.
function pace.holdsPlace(npc)
	if slides[npc] then return true end
	local bite = package.loaded['scripts/bite']
	local grab = bite and bite.getState and bite.getState()
	if grab and grab.npc == npc then return true end
	local st = anim().stateOf(npc)
	return st ~= nil and st.leap ~= nil
end

local function slideAll(dt)
	for npc, s in pairs(slides) do
		s.t = s.t + dt
		local p = min(1, s.t / s.span)
		local eased = 1 - (1 - p) * (1 - p) -- parti vite, il freine
		if npc.__dsDown or npc._isValid == false or not s.free and not alive(npc) then
			slides[npc] = nil
		elseif s.free then
			try(npc, 'setPos', s.x + (s.tx - s.x) * p, s.y + (s.ty - s.y) * p)
			try(npc, 'setVelocity', 0, 0)
			try(npc, 'setUpdated', true)
			if p >= 1 then slides[npc] = nil end
		else
			local x, y = s.x + (s.tx - s.x) * eased, s.y + (s.ty - s.y) * eased
			anim().stun(npc, s.span - s.t + s.hold, x, y)
			try(npc, 'setPos', x, y)
			if p >= 1 then slides[npc] = nil end
		end
	end
end

-- --- « Carry » -------------------------------------------------------------------

--- Retire le port du corps des interactions de ce zombie (actors/goon.lua : interactionList,
-- relue sur l'instance par entity:updateInteractionList). Posé de son vivant, le retrait
-- vaut pour son cadavre. « Achever » reste ; sur un zombie à terre du mod, c'est
-- scripts/stomp.lua qui répond.
function pace.noCarry(npc)
	if rawget(npc, '__dsNoCarry') then return end
	npc.__dsNoCarry = true
	local list = npc.interactionList
	if type(list) ~= 'table' then return end
	local own = {}
	for _, entry in ipairs(list) do
		if npc.startGrabbingBody == nil or entry.interact ~= npc.startGrabbingBody then
			local copy = {}
			for k, v in pairs(entry) do copy[k] = v end
			local check = copy.actionCheck
			if check then
				copy.actionCheck = function(self, ...)
					if self.__dsDown then return require('scripts/stomp').offers(self, ...) end
					return check(self, ...)
				end
			end
			if npc.finishOff ~= nil and entry.interact == npc.finishOff then
				local finish = copy.interact
				copy.interact = function(self, ...)
					if self.__dsDown then return require('scripts/stomp').execute(self, ...) end
					return finish(self, ...)
				end
				copy.getText = function() return _T and _T('ds_finish_off', 'Finish off') or 'Finish off' end
			end
			own[#own + 1] = copy
		end
	end
	npc.interactionList = own
end

-- --- L'écart avec le joueur ------------------------------------------------------

--- Distance de centre à centre que ce corps garde avec le joueur.
function pace.gapOf(npc)
	local avatar = npc.avatar
	local scale = type(avatar) == 'table' and tonumber(avatar.__dsRenderScale) or 1
	return min(cfg().gap * max(1, scale), (tonumber(npc.meleeRange) or 33) - 4)
end

local function keepApart(npc, px, py, dt, pvx, pvy)
	if npc.__dsDown or npc.__dsNest or npc.__dsVaulting or npc.carried or not alive(npc)
		or horde_ai.isHeld(npc) then return end
	local x, y = try(npc, 'getCenter')
	if not x then return end
	local gap = pace.gapOf(npc)
	local dx, dy = x - px, y - py
	local d = sqrt(dx * dx + dy * dy)
	if not (d < gap - 0.5) then return end
	local ux, uy = 1, 0
	if d > 0.001 then ux, uy = dx / d, dy / d end
	local move = min(gap - d, horde_ai.apartSpeed(ux, uy, pvx, pvy) * dt)
	local nx, ny = x + ux * move, y + uy * move
	if not anim().clearLine(x, y, nx + ux * 8, ny + uy * 8) then return end -- jamais dans un mur
	try(npc, 'setPos', nx, ny)
	try(npc, 'setUpdated', true)
	anim().shift(npc, nx - x, ny - y)
end

-- --- Cycle de vie ----------------------------------------------------------------

local function watchHealth()
	local ok, now = pcall(function() return getPlayerActor() end)
	now = ok and now or nil
	local value = now and try(now, 'getHealth') or nil
	if now ~= player then
		player, health = now, value
		return now
	end
	-- un vrai coup, pas la lente perte de l'air toxique
	if health and value and health - value >= cfg().minHit then pace.hit() end
	health = value
	return now
end

local function step(owner, dt)
	local c = cfg()
	if not (c and c.enabled and owner.mode) then return pace.reset() end
	if not dt or dt <= 0 then return end
	active, clock = true, clock + dt
	local who = watchHealth()
	local px, py = try(who, 'getCenter')
	local pvx, pvy = 0, 0
	if px and lastX and math.abs(px - lastX) + math.abs(py - lastY) < 60 then
		pvx, pvy = (px - lastX) / dt, (py - lastY) / dt
	end
	lastX, lastY = px, py
	slideAll(dt)
	-- les poursuivants : controller:updateContactDistance s'en est chargé à l'image d'avant
	local shared = owner.contactAt ~= nil and owner.contactAt == owner.gameTime
	for _, z in ipairs(near_zombies.list(owner)) do
		local npc = z.actor
		if npc then
			pace.noCarry(npc)
			if px and not (shared and horde_ai.keepsContact(owner, z)) and not pace.holdsPlace(npc) then
				keepApart(npc, px, py, dt, pvx, pvy)
			end
		end
	end
end

--- Une image de jeu, après zombie_anim, maim et downed : la place finale des corps.
function pace.update(owner, dt)
	local ok, err = pcall(step, owner, dt)
	if not ok then log.write('[cadence] erreur : ' .. tostring(err)) end
end

function pace.reset()
	active, clock, restUntil, specialAt = false, 0, 0, 0
	holder, holderUntil, player, health = nil, 0, nil, nil
	slides, lastX, lastY = {}, nil, nil
end

return pace
