-- DEAD SIGNAL — SOURDINE : sons de chaque lieu, alarmes et fausses alertes, radios, pluie, pannes
-- de courant et incendies. Tout se règle dans scripts/sourdine_ambiance_data.lua.
--
-- Sons : ceux du jeu (lus chez le joueur sous un nom ds_amb_*, pour avoir nos propres voies et ne pas
-- se disputer les boucles de la carte) et ceux de tools/generate_ambiance_audio.py.
-- Pluie : celle du jeu (world:setRainState, scripts.lua fx_rain : gouttes, flaques et bruit, étouffé
-- sous les toits). Elle respecte le réglage « jamais de pluie » du joueur (world:initRain).
-- Pannes : lamp:disable() (ceiling_lamp.lua, ce que fait un disjoncteur) ; l'état part dans la
-- sauvegarde du jeu. La nuit du mod (chapitres 2 et 3) éteint déjà tout : on n'y touche pas.
-- Incendies : dessinés (flammes et halo en lumière ajoutée), pas de lumière du moteur : rien à
-- sauvegarder, rien qui puisse casser un rechargement.
-- Aucun de ces sons n'est entendu par les infectés.
local ambiance = {}

local data = require('scripts/sourdine_ambiance_data')
local world_layer = require('scripts/world_layer')
local audio_director = require('scripts/audio_director')
local flames = require('scripts/flames')
local game_ui = require('scripts/game_ui')
local log = require('scripts/log')

ambiance.DRAW_OFFSET = -0.44 -- avant la composition : lueur et fumée suivent la lumière du jeu
ambiance.FADE = 2           -- s pour qu'une boucle monte ou se taise
ambiance.RETRY = 1          -- s avant de relancer une boucle arrêtée
ambiance.HEAR = 640         -- px : une source fixe s'allume en deçà
ambiance.SIGHT = 900        -- px : un incendie se dessine en deçà
ambiance.FIRE = 'ds_amb_feu'

local GAME = 'sounds/'
local ENV = GAME .. 'ambient/environment/'
local OWN = 'sounds/ambience/'

-- { nom, fichier, volume, genre } ; genre : 'boucle' (partout), 'source' (boucle placée), nil (bref).
-- game = true : fichier du jeu, référencé, jamais copié dans le mod.
ambiance.SOUNDS = {
	{ 'ds_amb_vent', ENV .. 'wind_med_loop1.ogg', 0.7, 'boucle', game = true },
	{ 'ds_amb_batiment', ENV .. 'wind_building_loop1.ogg', 0.8, 'boucle', game = true },
	{ 'ds_amb_grillons', ENV .. 'cricket_loop.ogg', 0.4, 'boucle', game = true },
	{ 'ds_amb_grillons_doux', ENV .. 'cricket_loop_soft.ogg', 0.4, 'boucle', game = true },
	{ 'ds_amb_tableau', ENV .. 'breaker_box_loop.ogg', 0.5, 'boucle', game = true },
	{ 'ds_amb_groupe', ENV .. 'generator_loop.ogg', 0.5, 'boucle', game = true },
	{ 'ds_amb_tunnel', OWN .. 'ds_amb_tunnel.ogg', 0.6, 'boucle' },
	{ 'ds_amb_hopital', OWN .. 'ds_amb_hopital.ogg', 0.45, 'boucle' },
	{ 'ds_amb_feu', ENV .. 'burning_barrel.ogg', 0.6, 'source', game = true },
	{ 'ds_amb_alarme', GAME .. 'ambient/objects/fire_alarm_loop.ogg', 0.45, 'source', game = true },
	{ 'ds_amb_detecteur', GAME .. 'ambient/objects/smoke_detector_loop.ogg', 0.5, 'source', game = true },
	{ 'ds_amb_klaxon', OWN .. 'ds_amb_klaxon.ogg', 0.6, 'source' },
	{ 'ds_amb_lointaine_1', ENV .. 'bomb_explosion_distant_1.ogg', 0.5, game = true },
	{ 'ds_amb_lointaine_2', ENV .. 'bomb_explosion_distant_2.ogg', 0.5, game = true },
	{ 'ds_amb_tonnerre', ENV .. 'thunder.ogg', 0.7, game = true },
	{ 'ds_amb_goutte_1', ENV .. 'drip1.ogg', 0.4, game = true },
	{ 'ds_amb_goutte_2', ENV .. 'drip3.ogg', 0.4, game = true },
	{ 'ds_amb_feuilles', ENV .. 'leaves_long2.ogg', 0.4, game = true },
	{ 'ds_amb_verre', GAME .. 'ambient/glass_break.ogg', 0.6, game = true },
	{ 'ds_amb_porte', GAME .. 'doors/kicked1.ogg', 0.7, game = true },
	{ 'ds_amb_benne', GAME .. 'body/dumpster_dump.ogg', 0.6, game = true },
	{ 'ds_amb_radio_on', GAME .. 'radio/radio_on.ogg', 0.6, game = true },
	{ 'ds_amb_radio_voix', GAME .. 'radio/radio_chatter1.ogg', 0.5, game = true },
	{ 'ds_amb_radio_grille', GAME .. 'radio/radio_disrupt1.ogg', 0.45, game = true },
	{ 'ds_amb_radio_coupe', GAME .. 'radio/radio_disruptend.ogg', 0.5, game = true },
	{ 'ds_amb_craquement', OWN .. 'ds_creak_1.ogg', 0.5 },
	{ 'ds_amb_rame', OWN .. 'ds_amb_rame.ogg', 0.7 },
	{ 'ds_amb_carillon', OWN .. 'ds_amb_carillon.ogg', 0.35 },
	{ 'ds_amb_moniteur', OWN .. 'ds_amb_moniteur.ogg', 0.4 },
	{ 'ds_amb_chouette', OWN .. 'ds_amb_chouette.ogg', 0.5 },
	{ 'ds_amb_corbeau', OWN .. 'ds_amb_corbeau.ogg', 0.45 },
	{ 'ds_amb_branche', OWN .. 'ds_amb_branche.ogg', 0.5 },
}

local run       -- ambiance de la partie en cours (nil hors campagne)
local reported = {}

local function fail(what, err)
	local msg = what .. ' ERREUR : ' .. tostring(err)
	if not reported[msg] then
		reported[msg] = true
		pcall(log.write, '[ambiance] ' .. msg)
	end
end

local function safely(what, fn, ...)
	local ok, a = pcall(fn, ...)
	if not ok then fail(what, a) return nil end
	return a
end

--- Appelé par audio_director.registerAll, avant le chargement des sons.
function ambiance.registerSounds(register, sfxDef, loopDef)
	local ambient = sound and sound.VOLUME_TYPES and sound.VOLUME_TYPES.AMBIENT or nil
	for _, s in ipairs(ambiance.SOUNDS) do
		local name, file, volume, kind = s[1], s[2], s[3], s[4]
		if not s.game or audio_director.gameFileExists(file) then
			local def
			if kind == 'boucle' then
				def = loopDef(name, file, volume, ambient)
			else
				def = sfxDef(name, file, volume, 700, 200, not kind and { 0.92, 1.08 } or nil)
				def.looping = kind == 'source'
				def.volumeType = ambient or def.volumeType
			end
			if s.game then def.sound = { file } end -- chemin du jeu, pas du mod
			register(name, def, kind == 'source' and 4 or 1)
		end
	end
end

--- Au lancement : le jeu sauvegarde la réplique affichée et la retrouve par son identifiant
-- (game_ui.register), elle doit donc être connue avant tout chargement de partie.
function ambiance.preload()
	local keys = safely('textes', require, 'localization/sourdine_ambiance')
	for _, key in ipairs(type(keys) == 'table' and keys or {}) do
		local who = key:find('^radio_') and 'radio' or 'steve'
		local ok, text = pcall(_T, 'ds_sd_' .. key, key)
		game_ui.register('ds_sd_' .. key, who, ok and text or key)
	end
end

-- ===========================================================================
-- Sons
-- ===========================================================================

local function loaded(name)
	return audio_director.registered[name] == true and audio_director.isLoaded(name)
end

local function stopContainer(container)
	if container then pcall(function() sound.manager:stopSound(container) end) end
end

local function playing(container)
	local ok, on = pcall(function() return container:isPlaying() end)
	return ok and on and true or false
end

--- Une boucle : lancée, tenue (le jeu peut tout vider : on relance) et réglée en volume.
local function keep(loop, name, volume, x, y, dt)
	loop.retry = math.max(0, (loop.retry or 0) - dt)
	if not (loop.container and playing(loop.container)) then
		if loop.retry > 0 or not loaded(name) then return end
		loop.retry = ambiance.RETRY
		local ok, container = pcall(function()
			if x then return sound:playWorld(name, nil, x, y) end
			return sound:play(name)
		end)
		if not ok then fail('boucle ' .. name, container) return end
		loop.container = container or nil
	end
	if volume and loop.container then pcall(function() loop.container:setVolumeMult(volume) end) end
end

local function oneShot(name, x, y)
	safely('son', audio_director.play, name, x, y)
end

local function random(a, b) return a + (b - a) * run.rng() end

-- ===========================================================================
-- Lieux et scènes
-- ===========================================================================

local function inRect(px, py, r) return px >= r.x0 and px <= r.x1 and py >= r.y0 and py <= r.y1 end

local function rectsOf(entry)
	if entry.rect then return { entry.rect } end
	local rects, regions = {}, run.zones and run.zones.regions or {}
	for _, n in ipairs(entry.etapes or {}) do
		for _, r in ipairs(regions[n] or {}) do rects[#rects + 1] = r end
	end
	return rects
end

local function inside(entry, px, py)
	for _, r in ipairs(rectsOf(entry)) do
		if inRect(px, py, r) then return true end
	end
	return false
end

--- La scène `entry` est-elle atteinte (des) ou en cours (scene) ?
local function due(entry)
	if entry.scene then return run.scene == entry.scene end
	if entry.des then return run.order[entry.des] ~= nil and run.order[run.scene] >= run.order[entry.des] end
	return true
end

local function lieuAt(px, py)
	for _, z in ipairs(run.def.zones or {}) do
		if inside(z, px, py) then return data.LIEUX[z.lieu], z.lieu end
	end
end

local function stepPlace(dt, px, py)
	local lieu, name = lieuAt(px, py)
	-- entre deux zones (une porte, une ruelle) : on garde le lieu précédent
	if lieu then
		if name ~= run.lieuName then run.bruit = nil end
		run.lieu, run.lieuName = lieu, name
	end
	lieu = run.lieu
	if not lieu then return end
	for son in pairs(lieu.boucles) do run.loops[son] = run.loops[son] or { level = 0 } end
	for son, loop in pairs(run.loops) do
		local target = lieu.boucles[son] or 0
		local step = dt / ambiance.FADE
		loop.level = loop.level < target and math.min(target, loop.level + step) or math.max(target, loop.level - step)
		if loop.level <= 0 then
			stopContainer(loop.container)
			run.loops[son] = nil
		else
			keep(loop, son, loop.level, nil, nil, dt)
		end
	end
	local bruits = lieu.bruits
	if not bruits or #bruits == 0 then return end
	run.bruit = run.bruit or random(bruits.tous[1], bruits.tous[2])
	run.bruit = run.bruit - dt
	if run.bruit <= 0 then
		run.bruit = nil
		local son = bruits[math.min(#bruits, 1 + math.floor(run.rng() * #bruits))]
		local a, d = random(0, math.pi * 2), random(160, 360)
		oneShot(son, px + math.cos(a) * d, py + math.sin(a) * d)
	end
end

local function stepEvents(dt, px, py, say)
	for _, e in ipairs(run.def.evenements or {}) do
		local state = run.events[e.id]
		if not state and due(e) and (not (e.etapes or e.rect) or inside(e, px, py)) then
			state = { wait = e.delai or 0 }
			run.events[e.id] = state
		end
		if state and not state.done then
			if not state.on then
				state.wait = state.wait - dt
				if state.wait <= 0 then
					state.on, state.left = true, e.duree
					if e.cle then say(e.cle, true) end
					if not e.duree then
						state.done = true
						oneShot(e.son, e.x, e.y)
					end
				end
			else
				state.left = state.left - dt
				if state.left <= 0 then
					state.done = true
					stopContainer(state.container)
				else
					keep(state, e.son, nil, e.x or px, e.y or py, dt)
				end
			end
		end
	end
end

local function stepRadios(dt, px, py, say)
	for _, r in ipairs(run.def.radios or {}) do
		if not run.radios[r.id] and due(r) and (px - r.x) ^ 2 + (py - r.y) ^ 2 <= r.r * r.r then
			run.radios[r.id] = true
			oneShot('ds_amb_radio_on', r.x, r.y)
			oneShot('ds_amb_radio_voix', r.x, r.y)
			say(r.cle, false)
		end
	end
	for i, call in ipairs(run.def.appels or {}) do
		-- def.muet : les lieux sous terre, sans réseau pour Steve
		local coupe = call.cle:find('^steve_') and (run.def.muet or {})[run.lieuName]
		if not run.calls[i] and not coupe and due(call) and run.sceneTime >= call.apres then
			run.calls[i] = true
			say(call.cle, false)
		end
	end
end

--- Les parasites autour des répliques de Steve, selon son état.
local function stepSteve(key, who)
	if key == run.line then return end
	local previous = run.static
	run.line, run.static = key, nil
	if previous and previous >= 4 then oneShot('ds_amb_radio_coupe') end
	local stade = run.def.stades and run.def.stades[run.scene]
	if not (key and stade and who == 'steve') or key:find('^fin_') then return end
	run.static = stade
	oneShot(stade >= 3 and 'ds_amb_radio_grille' or 'ds_amb_radio_on')
end

-- ===========================================================================
-- Pluie et courant
-- ===========================================================================

local function stepWeather(world)
	local wanted
	for _, m in ipairs(run.def.meteo or {}) do
		if due(m) then wanted = m.pluie == true end
	end
	if wanted == nil or wanted == run.rain or not (world and world.setRainState) then return end
	-- on ne retire que la pluie qu'on a fait tomber : celle d'un réglage du joueur reste
	if wanted or run.rain then safely('pluie', world.setRainState, world, wanted) end
	run.rain = wanted
end

local function lampPos(obj)
	local ok, x, y = pcall(function() return obj:getCenter() end)
	if not (ok and x) then ok, x, y = pcall(function() return obj:getPos() end) end
	if ok then return x, y end
end

local function lampsIn(world, entry)
	if not run.lamps then
		run.lamps = {}
		local ok, list = pcall(function() return world:getObjects() end)
		for _, obj in pairs(ok and type(list) == 'table' and list or {}) do
			if type(obj) == 'table' and obj.LAMP and obj.disable and obj.getEnabled then
				local x, y = lampPos(obj)
				if x then run.lamps[#run.lamps + 1] = { obj = obj, x = x, y = y } end
			end
		end
		-- même ordre à chaque fois : après un rechargement, les mêmes lampes tombent
		table.sort(run.lamps, function(a, b) return a.y < b.y or (a.y == b.y and a.x < b.x) end)
	end
	local found = {}
	for _, lamp in ipairs(run.lamps) do
		if inside(entry, lamp.x, lamp.y) then found[#found + 1] = lamp end
	end
	return found
end

local function switch(lamp, on)
	local ok, enabled = pcall(function() return lamp.obj:getEnabled() end)
	if not ok or (enabled and true or false) == on then return end
	safely('lampe', function()
		if on then lamp.obj:enable() else lamp.obj:disable() end
	end)
end

--- Une coupure : les lampes grésillent puis tombent l'une après l'autre.
local function stepPower(dt, world, night)
	if night or not world then return end
	for i, cut in ipairs(run.def.coupures or {}) do
		local state = run.cuts[i]
		if not state and due(cut) then
			-- déjà passée (reprise plus loin) : le noir est là, sans spectacle
			local past = cut.des and run.first and run.scene ~= cut.des
			state = { t = 0, lamps = {} }
			run.cuts[i] = state
			local part, acc = cut.part or 1, 0
			for _, lamp in ipairs(lampsIn(world, cut)) do
				acc = acc + part
				if acc >= 1 - 1e-9 then
					acc = acc - 1
					state.lamps[#state.lamps + 1] = { lamp = lamp,
						at = past and 0 or (cut.delai or 0) + run.rng() * 2.5, flicker = not past }
				end
			end
		end
		if state then
			state.t = state.t + dt
			for k = #state.lamps, 1, -1 do
				local one = state.lamps[k]
				if state.t >= one.at then
					switch(one.lamp, false)
					table.remove(state.lamps, k)
				elseif one.flicker and state.t >= one.at - 1 then
					switch(one.lamp, math.floor(state.t * 11 + k) % 3 ~= 0)
				end
			end
		end
	end
end

-- ===========================================================================
-- Incendies
-- ===========================================================================

local glow -- disque dégradé, fait une fois

local function glowMesh(g)
	if glow ~= nil then return glow end
	local ok, mesh = pcall(function()
		-- Couleurs de sommets en 0-1 : le jeu ne ramène en 0-255 que love.graphics.setColor.
		local vertices = { { 0, 0, 0, 0, 1, 140 / 255, 50 / 255, 120 / 255 } }
		for i = 0, 32 do
			local a = i / 32 * math.pi * 2
			vertices[#vertices + 1] = { math.cos(a), math.sin(a), 0, 0, 1, 90 / 255, 20 / 255, 0 }
		end
		return g.newMesh(vertices, 'fan', 'static')
	end)
	glow = ok and mesh or false
	return glow
end

--- part : 'ground' (lueur et flammes, sous les personnages), 'air' (fumée), nil : tout.
local function drawFires(part)
	local g = love.graphics
	if not run or #run.fires == 0 then return end
	local t = love.timer.getTime()
	local mode, alpha
	if g.getBlendMode then mode, alpha = g.getBlendMode() end
	local shader = g.getShader and g.getShader()
	if g.setShader then g.setShader() end
	local mesh = glowMesh(g)
	g.setBlendMode('add')
	for i, f in ipairs(part == 'air' and {} or run.fires) do
		local beat = 1 + 0.05 * math.sin(t * 11 + i) + 0.03 * math.sin(t * 23 + 2 * i)
		g.setColor(255, 255, 255, 255)
		if mesh then
			g.draw(mesh, f.x, f.y, 0, f.r * beat, f.r * beat)
		else
			g.setColor(255, 120, 40, 40)
			g.circle('fill', f.x, f.y, f.r * 0.6 * beat)
		end
	end
	g.setBlendMode(mode or 'alpha', alpha)
	for i, f in ipairs(run.fires) do
		if f.flammes ~= false then
			if part ~= 'air' then
				flames.fire(g, f.x, f.y, t, i, 7, 30, 18, 13)
				world_layer.emissive(g, function(pen) flames.fire(pen, f.x, f.y, t, i, 7, 30, 18, 13) end, true)
			end
			if part ~= 'ground' then flames.smoke(g, f.x, f.y, t, i, 34) end
		end
	end
	if g.setShader then g.setShader(shader) end
	g.setColor(255, 255, 255, 255)
end

local function attach()
	if run.drawer or run.broken or not (priorityRenderer and priorityRenderer.add) then return end
	local owner = run
	local function paint(part)
		if owner.broken then return end
		local ok, err = pcall(drawFires, part)
		if not ok then
			owner.broken = true
			fail('dessin', err)
			pcall(love.graphics.setBlendMode, 'alpha')
			pcall(love.graphics.setColor, 255, 255, 255, 255)
		end
	end
	local base = game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	local ok, objects = pcall(world_layer.attach, priorityRenderer, {
		{ base + ambiance.DRAW_OFFSET, 'air' }, { world_layer.GROUND, 'ground' } }, paint)
	if ok then run.drawer, run.drawers = objects[1], objects else run.broken = true; fail('calque', objects) end
end

local function stepFires(dt, px, py)
	run.fires = {}
	for i, f in ipairs(run.def.incendies or {}) do
		local d2 = (px - f.x) ^ 2 + (py - f.y) ^ 2
		local state = run.sources[i]
		if due(f) and d2 <= ambiance.SIGHT ^ 2 then
			run.fires[#run.fires + 1] = f
		end
		if due(f) and d2 <= ambiance.HEAR ^ 2 then
			state = state or {}
			run.sources[i] = state
			keep(state, ambiance.FIRE, nil, f.x, f.y, dt)
		elseif state and (not due(f) or d2 > (ambiance.HEAR + 100) ^ 2) then
			stopContainer(state.container)
			run.sources[i] = nil
		end
	end
	if #run.fires > 0 then attach() end
end

-- ===========================================================================
-- Partie
-- ===========================================================================

--- Coupe tous les sons et retire le dessin. Idempotent. La pluie et les lampes sont au jeu : le
-- changement de carte ou le rechargement les remet lui-même.
function ambiance.stop()
	local old = run
	run = nil
	if not old then return end
	for _, loop in pairs(old.loops) do stopContainer(loop.container) end
	for _, state in pairs(old.sources) do stopContainer(state.container) end
	for _, state in pairs(old.events) do stopContainer(state.container) end
	if old.drawers then world_layer.detach(priorityRenderer, old.drawers) end
end

local function start(ctx)
	local def = data.CHAPITRES[ctx.map]
	if not def then return end
	local order = {}
	for i, s in ipairs(ctx.scenes or {}) do order[s.id] = i end
	run = { def = def, map = ctx.map, world = ctx.world, order = order, loops = {}, sources = {}, events = {},
		radios = {}, calls = {}, cuts = {}, fires = {}, sceneTime = 0, first = true, rng = ctx.rng or math.random }
end

--- À chaque image de la campagne. ctx : map, scenes, scene, world, zones, px, py, night, say(cle, vite),
-- line et who (réplique affichée et qui la dit).
function ambiance.update(dt, ctx)
	if run and (run.map ~= ctx.map or run.world ~= ctx.world) then ambiance.stop() end
	if not run then start(ctx) end
	if not run or not dt or dt <= 0 or not (ctx.px and run.order[ctx.scene]) then return end
	if run.scene ~= ctx.scene then
		-- les événements d'une scène passée se taisent
		for _, e in ipairs(run.def.evenements or {}) do
			local state = run.events[e.id]
			if state and e.scene and e.scene ~= ctx.scene then
				stopContainer(state.container)
				state.done = true
			end
		end
		run.scene, run.sceneTime = ctx.scene, 0
	end
	run.zones = ctx.zones
	run.sceneTime = run.sceneTime + dt
	local say = ctx.say or function() end
	-- chaque partie à part : une panne n'emporte pas les autres
	safely('lieu', stepPlace, dt, ctx.px, ctx.py)
	safely('alertes', stepEvents, dt, ctx.px, ctx.py, say)
	safely('radios', stepRadios, dt, ctx.px, ctx.py, say)
	safely('parasites', stepSteve, ctx.line, ctx.who)
	safely('pluie', stepWeather, ctx.world)
	safely('courant', stepPower, dt, ctx.world, ctx.night)
	safely('incendies', stepFires, dt, ctx.px, ctx.py)
	run.first = false
end

function ambiance.getRun() return run end

return ambiance
