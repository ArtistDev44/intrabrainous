-- DEAD SIGNAL — étapes du mode Fuite : ce qu'il faut faire avant que la sortie s'ouvre.
--
--   power  rétablir le courant : rester sur place, avec un bruit qui attire les zombies
--   key    trouver la clé : la ramasser en arrivant dessus
--
-- Une ou deux par partie, chacune à un endroit différent, montrées l'une après l'autre
-- par la flèche du jeu et sa marque au sol (scripts/exit_arrow.lua), puis la sortie.
-- Tout part de config.escape.steps. Sans lieu convenable, la partie a moins d'étapes,
-- voire aucune : elle n'est jamais bloquée.
--
-- API du jeu, prouvées par désassemblage (_reference/api_dump/game/) :
--   noise:emit(x, y, rayon, émetteur, type) (noise.lua:283). Le tableau électrique du
--     jeu, quand il se décharge, émet un bruit GUNFIRE et joue 'taser_mine_fire'
--     (objects/breaker_box.lua:355) : même bruit ici. Un bruit de tir est aussi le seul
--     qui réveille les zombies endormis (controller:setupDormantHearing).
--   sound:playWorld(nom, parent, x, y) (sound_effects.lua:254). Sons du jeu, déclarés dans
--     sounds/interaction.lua et sounds/weapons/taser.lua.
--   Déclencheurs : classes *_trigger de objects/, et trigger_area dont elles héritent.
local escape_steps = {}
escape_steps.__index = escape_steps

local escape = require('scripts/escape')
local escape_hud = require('scripts/escape_hud')
local hud = require('scripts/hud')
local poursuite = require('scripts/sourdine_poursuite')

-- Son au début (à chaque bruit) et à la fin, textes affichés quand c'est fini.
escape_steps.KINDS = {
	power = { noiseSound = 'taser_mine_fire', doneSound = 'interact_breaker_box',
		done = { 'ds_escape_msg_power_done', 'Power restored' } },
	key = { doneSound = 'interact_keys_pickup',
		done = { 'ds_escape_msg_key_done', 'Key found' } },
}
escape_steps.TRIGGER_MARGIN = 64 -- px, comme antidote.TRIGGER_MARGIN

local function distance(a, x, y) return math.sqrt((a.x - x) ^ 2 + (a.y - y) ^ 2) end

--- Copie en lecture : les changements d'abord, puis la table d'origine.
local function over(base, changes) return setmetatable(changes, { __index = base }) end

-- ===========================================================================
-- CHOIX DES ÉTAPES ET DES LIEUX
-- ===========================================================================

--- Types d'étapes de la partie, dans l'ordre. Jamais deux fois le même.
function escape_steps.draw(cfg, rng)
	local pool, kinds = {}, {}
	cfg = type(cfg) == 'table' and cfg or {}
	for _, kind in ipairs(cfg.kinds or {}) do
		if escape_steps.KINDS[kind] and type(cfg[kind]) == 'table' and not pool[kind] then
			pool[kind] = true
			pool[#pool + 1] = kind
		end
	end
	local max = math.min(#pool, tonumber(cfg.max) or 0)
	if max <= 0 then return kinds end
	local min = math.max(0, math.min(max, tonumber(cfg.min) or 0))
	for _ = 1, min + math.floor(rng() * (max - min + 1)) do
		kinds[#kinds + 1] = table.remove(pool, 1 + math.floor(rng() * #pool))
	end
	return kinds
end

--- Zones des déclencheurs de la carte (cinématique, dialogue, script...).
function escape_steps.triggers(world)
	local boxes = {}
	for _, object in ipairs(world and world.objects or {}) do
		local class = type(object.class) == 'string' and object.class or ''
		if class == 'trigger_area' or class:find('_trigger$') then
			pcall(function()
				local x, y = object:getCenter()
				local w, h = object:getDimensions()
				local margin = escape_steps.TRIGGER_MARGIN
				boxes[#boxes + 1] = { x = x, y = y, w = w / 2 + margin, h = h / 2 + margin }
			end)
		end
	end
	return boxes
end

local plan = {}
plan.__index = plan

--- Prépare la recherche des lieux. Chaque appel à advance() cherche un seul tronçon :
-- le jeu ne s'arrête jamais plus longtemps que pour une sortie seule. D'abord tout à
-- pied, quitte à faire moins d'étapes ; un mur à escalader ou une porte à enfoncer
-- n'est permis que si la sortie en a besoin de toute façon.
-- @param env celui d'escape.findExit, sans px ni py
function escape_steps.plan(env)
	local drawn = escape_steps.draw(env.cfg.steps, env.rng)
	return setmetatable({ env = env, drawn = drawn, count = #drawn, stops = {},
		walkOnly = #drawn > 0 }, plan)
end

function plan:log(message)
	if self.env.log then self.env.log(message) end
end

--- Lieux des parties précédentes. Quand la carte est trop petite, les derniers de la
-- liste sont oubliés les premiers : ceux de l'autre sorte.
function plan:recent(wantStep)
	local out = {}
	for _, same in ipairs({ true, false }) do
		for _, place in ipairs(self.env.recent or {}) do
			if ((place.kind ~= nil) == wantStep) == same then out[#out + 1] = place end
		end
	end
	return out
end

--- Cherche le lieu suivant depuis le dernier trouvé, à l'écart de ceux de la partie.
function plan:search(isStep, limits)
	local env, stops, steps = self.env, self.stops, self.env.cfg.steps
	local from = stops[#stops] or self.start
	if isStep then self.boxes = self.boxes or escape_steps.triggers(env.world) end
	local boxes = isStep and self.boxes or {}
	return escape.findExit(over(env, {
		px = from.x, py = from.y, cfg = over(env.cfg, limits), recent = self:recent(isStep),
		walkOnly = self.walkOnly,
		allowed = function(x, y)
			if distance(self.start, x, y) < steps.gap then return false end
			for _, stop in ipairs(stops) do
				if distance(stop, x, y) < steps.gap then return false end
			end
			for _, box in ipairs(boxes) do
				if math.abs(x - box.x) <= box.w and math.abs(y - box.y) <= box.h then return false end
			end
			return not env.allowed or env.allowed(x, y)
		end,
	}))
end

--- Cherche un tronçon de plus. @return { steps = { lieu, ... }, exit = sortie } quand
-- tout est trouvé ; nil tant qu'il en reste ; nil, raison si aucune sortie n'est possible.
function plan:advance(px, py)
	local steps, stops = self.env.cfg.steps, self.stops
	if steps.midway then
		local exit, why = escape.findExit(over(self.env, { px = px, py = py, recent = self:recent(false) }))
		if not exit then return nil, why or 'aucune sortie' end
		local kind = self.drawn[1]
		return { exit = exit, steps = { kind and escape_steps.halfway(exit, steps.midway, kind) or nil } }
	end
	-- Joueur déplacé entre deux images (cinématique, ascenseur) : on recommence.
	if #stops == 0 or distance(self.start, px, py) > steps.gap then
		self.start, self.stops = { x = px, y = py }, {}
		stops = self.stops
	end
	if #stops < self.count then
		local kind = self.drawn[#stops + 1]
		local ok, place, why = pcall(self.search, self, true, { pathMin = steps.pathMin,
			pathMax = steps.pathMax, straightMin = steps.straightMin, farShare = steps.farShare,
			tries = steps.tries })
		if ok and place then
			place.kind = kind
			stops[#stops + 1] = place
			if #stops == 1 and (place.reach or math.huge) < steps.smallMap then self.count = 1 end
			return nil
		end
		self:log(string.format('etape %s sans lieu : %s', kind, tostring(ok and why or place)))
		self.count = #stops
		return nil
	end
	if #stops == 0 then
		local exit, why = escape.findExit(over(self.env, { px = px, py = py, recent = self:recent(false),
			walkOnly = self.walkOnly }))
		if exit then return { steps = stops, exit = exit } end
		if not self.walkOnly then return nil, why or 'aucune sortie' end
		self.walkOnly, self.count = false, #self.drawn
		return nil
	end
	local ok, exit, why = pcall(self.search, self, false, { pathMin = steps.exitMin,
		pathMax = steps.exitMax, tries = steps.tries })
	if ok and exit then return { steps = stops, exit = exit } end
	-- Pas de sortie depuis la dernière étape : on s'en passe.
	self:log(string.format('sortie introuvable depuis l etape %s : %s', stops[#stops].kind,
		tostring(ok and why or exit)))
	self.count, stops[#stops] = #stops - 1, nil
	return nil
end

--- L'étape posée sur le trajet de la sortie, à la part `share` de sa longueur. Elle
-- n'ajoute aucun chemin.
function escape_steps.halfway(exit, share, kind)
	local path, total = exit.points, 0
	for i = 1, #path - 1 do
		total = total + distance(path[i], path[i + 1].x, path[i + 1].y)
	end
	local x, y = poursuite.pointAt(path, total * share)
	return { x = x, y = y, kind = kind, length = 0, climbs = 0, source = 'route', points = {} }
end

--- Trajet complet pour le calcul du délai (scripts/escape_time.lua).
-- @return tronçons avant la sortie, secondes d'action, points de tout le parcours
function escape_steps.trip(cfg, steps, exit)
	local legs, actions, points = {}, 0, {}
	for i, stop in ipairs(steps or {}) do
		legs[i] = { length = stop.length, climbs = stop.climbs }
		actions = actions + (cfg[stop.kind].time or 0)
		for _, point in ipairs(stop.points or {}) do points[#points + 1] = point end
	end
	for _, point in ipairs(exit.points or {}) do points[#points + 1] = point end
	return legs, actions, points
end

-- ===========================================================================
-- DÉROULÉ
-- ===========================================================================

--- @param cfg config.escape.steps ; @param stops lieux trouvés par plan:advance
function escape_steps.new(cfg, stops)
	return setmetatable({ cfg = cfg, stops = stops, index = 1, progress = 0,
		hold = 0, noiseTimer = 0, warned = false }, escape_steps)
end

--- Étape en cours { kind, x, y }, ou nil quand elles sont toutes faites.
function escape_steps:current() return self.stops[self.index] end

--- S'éloigner met l'action en pause sans perdre ce qui est fait.
-- @return événements : step_start { kind }, step_noise { kind, x, y, radius },
--   step_done { kind, next = type de l'étape suivante ou nil }
function escape_steps:update(dt, px, py)
	local stop, events = self:current(), {}
	if not stop then return events end
	local spec = self.cfg[stop.kind]
	local time = spec.time or 0
	if distance(stop, px, py) > spec.radius then
		self.hold = 0
		return events
	end
	self.progress = self.progress + dt
	if spec.noise and self.progress < time then
		if not self.warned then
			self.warned = true
			events[#events + 1] = { type = 'step_start', kind = stop.kind }
		end
		self.noiseTimer = self.noiseTimer - dt
		if self.noiseTimer <= 0 then
			self.noiseTimer = spec.noiseEvery
			events[#events + 1] = { type = 'step_noise', kind = stop.kind, x = px, y = py, radius = spec.noise }
		end
	end
	self.hold = time > 0 and math.min(1, self.progress / time) or 0
	if self.progress >= time then
		self.index, self.progress, self.hold, self.noiseTimer, self.warned = self.index + 1, 0, 0, 0, false
		local after = self:current()
		events[#events + 1] = { type = 'step_done', kind = stop.kind, x = stop.x, y = stop.y,
			next = after and after.kind }
	end
	return events
end

local function text(key, default) return _T and _T(key, default) or default end

local function playSound(name, x, y, log)
	local ok, err = pcall(function() sound:playWorld(name, nil, x, y) end)
	if not ok then log('son de l etape impossible : ' .. tostring(err)) end
end

--- Annonce de départ, quand la partie a des étapes.
function escape_steps.announce(kind, seconds)
	local label = escape_hud.STEP_TEXT[kind]
	hud.message(string.format(text('ds_escape_msg_steps', '%s — the horde arrives in %s'),
		text(label[1], label[2]), escape.formatTime(seconds)), 5)
end

--- Exécute un événement d'update() : bruit, son, message.
-- @param player joueur, émetteur du bruit ; @param log fonction(texte)
function escape_steps.onEvent(ev, player, log)
	local kind = escape_steps.KINDS[ev.kind]
	if ev.type == 'step_start' then
		hud.message(text('ds_escape_msg_step_noise', 'Hold on — the noise draws the zombies in'), 4, nil, { danger = true })
	elseif ev.type == 'step_noise' then
		local ok, err = pcall(function()
			noise:emit(ev.x, ev.y, ev.radius, player, noise.SOUND_TYPES.GUNFIRE)
		end)
		if not ok then log('bruit de l etape impossible : ' .. tostring(err)) end
		playSound(kind.noiseSound, ev.x, ev.y, log)
	elseif ev.type == 'step_done' then
		log('etape terminee : ' .. ev.kind)
		playSound(kind.doneSound, ev.x, ev.y, log)
		hud.message(string.format(ev.next and text('ds_escape_msg_next', '%s — follow the arrow')
			or text('ds_escape_msg_open', '%s — the exit is open'), text(kind.done[1], kind.done[2])), 4)
	elseif ev.type == 'step_failed' then
		log('etapes arretees, sortie ouverte : ' .. tostring(ev.error))
	end
end

return escape_steps
