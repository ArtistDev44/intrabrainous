-- DEAD SIGNAL — où passe le temps d'une image. Éteinte par défaut (config.perf.probe).
-- Toutes les 10 s : images par seconde, temps de la mise à jour du jeu, du mod et du dessin
-- du monde, puis les modules et les couches du mod les plus chers, en ms par image. Au
-- journal, et dans le compte rendu de partie (mod_settings.cfg, champs r*_perf*).
local perf = {}

perf.PERIOD = 10
perf.WIDTH = 150 -- octets par ligne (run_report garde 160 par valeur)
perf.lines = {}

local MODULES = { 'zombie_anim', 'shove', 'feast', 'maim', 'downed', 'fake_dead', 'slumber',
	'fungal_nests', 'pace', 'gasmask', 'zone_mood', 'feedback', 'audio_director', 'turrets',
	'floors', 'door_breach', 'minimap', 'zombie_talk', 'far_sleep', 'elders', 'hunt', 'species', 'stall_guard', 'bite' }
local METHODS = { 'updateContactDistance', 'updateHorde', 'updateSight', 'updateSenses',
	'updateTracking', 'updateSurround', 'updateZombieMelee', 'updateZombieLooks',
	'updateStuckZombies', 'updateZombieEffects', 'updateBarricades' }

local state

local function add(name, seconds)
	state.spent[name] = (state.spent[name] or 0) + seconds
end

local function timed(name, fn)
	local clock = state.clock
	local function done(started, ...)
		add(name, clock() - started)
		return ...
	end
	return function(...) return done(clock(), fn(...)) end
end

local function report()
	local n, spent = state.frames, state.spent
	local function ms(name) return (spent[name] or 0) / n * 1000 end
	local names = {}
	for name in pairs(spent) do
		if name ~= 'jeu' and name ~= 'mod' and name ~= 'monde' then names[#names + 1] = name end
	end
	table.sort(names, function(a, b) return spent[a] > spent[b] end)
	local parts = { string.format('%.0f img/s ; maj jeu %.1f ; mod %.1f ; dessin monde %.1f ; traces %d',
		n / state.elapsed, ms('jeu'), ms('mod'), ms('monde'), state.calls / n) }
	for i = 1, math.min(14, #names) do
		parts[#parts + 1] = string.format('%s %.2f', names[i], ms(names[i]))
	end
	local lines, line = {}, ''
	for _, part in ipairs(parts) do
		if line ~= '' and #line + #part + 2 > perf.WIDTH then
			lines[#lines + 1], line = line, ''
		end
		line = line == '' and part or (line .. ', ' .. part)
	end
	lines[#lines + 1] = line
	perf.lines = lines
	for _, text in ipairs(lines) do state.output('[perf] ' .. text) end
	state.frames, state.elapsed, state.calls, state.spent = 0, 0, 0, {}
end

--- Le temps du dessin du monde, et celui des couches que le mod y pose.
local function watchRenderer()
	local target = priorityRenderer
	if not (target and target.add and target.draw) or state.renderer == target then return end
	state.renderer = target
	local put, draw = target.add, target.draw
	target.add = function(self, object, priority, ...)
		-- posé pendant le travail du mod : c'est une de ses couches
		if state.inMod and type(object) == 'table' and object.draw and not object.__dsTimed then
			object.__dsTimed = true
			object.draw = timed('couche ' .. tostring(priority), object.draw)
		end
		return put(self, object, priority, ...)
	end
	target.draw = timed('monde', function(...)
		draw(...)
		local ok, stats = pcall(function() return love.graphics.getStats() end)
		if ok and stats then state.calls = state.calls + (stats.drawcalls or 0) end
	end)
end

--- Chronomètre les modules et les méthodes du contrôleur. Une fois par lancement du jeu.
-- @param modules fonction(nom) -> module ; @param clock() ; @param output(texte)
function perf.install(controller, modules, clock, output)
	if state then return perf end
	state = { clock = clock, output = output, spent = {}, frames = 0, elapsed = 0, calls = 0 }
	for _, name in ipairs(MODULES) do
		local ok, module = pcall(modules, 'scripts/' .. name)
		if ok and type(module) == 'table' and type(module.update) == 'function' then
			module.update = timed(name, module.update)
		end
	end
	-- recherches de chemin des barricades (compris aussi dans updateBarricades)
	local ok, route = pcall(modules, 'scripts/door_route')
	if ok and type(route) == 'table' and route.find then route.find = timed('door_route', route.find) end
	for _, name in ipairs(METHODS) do
		if type(controller[name]) == 'function' then controller[name] = timed(name, controller[name]) end
	end
	return perf
end

--- Autour d'une image : `original` = mise à jour du jeu, `mod` = celle du mod.
function perf.frame(original, mod, dt)
	local clock = state.clock
	watchRenderer()
	local now = clock()
	local gap = state.last and now - state.last
	state.last = now
	local a, b = original(dt)
	add('jeu', clock() - now)
	local started = clock()
	state.inMod = true
	mod(dt)
	state.inMod = false
	add('mod', clock() - started)
	-- chargement, pause, fenêtre inactive : pas une image de jeu
	if gap and gap > 0 and gap < 1 then
		state.frames, state.elapsed = state.frames + 1, state.elapsed + gap
	end
	if state.elapsed >= perf.PERIOD and state.frames > 0 then report() end
	return a, b
end

--- Pour les essais.
function perf.reset() state, perf.lines = nil, {} end

return perf
