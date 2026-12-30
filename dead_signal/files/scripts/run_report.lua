-- DEAD SIGNAL — compte rendu de partie, lisible hors du jeu.
--
-- Un mod n'a ni `io` ni love.filesystem.write. Le seul fichier que le jeu écrit
-- pour lui est mod_settings.cfg, celui des préférences de mods. Une partie y tient
-- en quelques lignes courtes ; dead_signal/tools/rapport.py les affiche en clair.
--
-- API MOTEUR, prouvées par désassemblage (_reference/api_dump/) :
--   game.setModSavePreference(catégorie, champs) (config_saving src 673) range la
--     liste dans game.modSaveList ; game.saveModPreferences() (678) réécrit TOUT le
--     fichier avec les seules catégories de cette liste. Les préférences d'un mod
--     désactivé disparaîtraient donc : on les relit et on les rend, voir save().
--   configLoader:associateSaving(catégorie, champ, fn) (config_loader src 187) :
--     fn() -> valeur écrite. Clé : catégorie .. champ, sans séparateur.
--   configLoader.readFile(objet, fichier) (src 91) découpe le fichier et appelle
--     objet:attemptLoadCallback(catégorie, champ, valeur). Avec NOTRE objet, rien
--     n'est inscrit dans configLoader. `//` y commence un commentaire.
--   Absents de MODENV (game/steam_envinit.lua) : os, donc pas de date (les parties
--     sont numérotées), et collectgarbage, donc pas de mémoire Lua : à défaut, on
--     relève la mémoire des images (love.graphics.getStats).
--
-- Une partie commence à la première image d'un mode du mod et finit à la mort, à la
-- sortie, au rechargement ou au menu. Rien ne va dans une sauvegarde du jeu.
local run_report = {}

local config = require('scripts/config')
local log = require('scripts/log')
local frame_probe = require('scripts/frame_probe')

run_report.CATEGORY = 'dead_signal'
run_report.MAX_TEXT = 160    -- octets par valeur
run_report.MAX_ANSWERS = 40  -- réponses du banc d'essai par partie
run_report.FIRST_WRITE = 5   -- s : une partie plus courte ne prend la place d'aucune autre
local MEMORY_PERIOD = 10     -- s entre deux relevés de mémoire
local CAUSE_WINDOW = 10      -- s : un coup plus ancien n'explique plus la mort
local LAST = 'dernier'
local MODE = 'mode' -- « mode zombie » du menu principal (scripts/zombie_state.lua) : 0 ou 1

local run = nil              -- partie en cours
local stored = nil           -- champ -> texte, toutes parties confondues ; nil = fichier pas encore lu
local foreign = {}           -- préférences des autres mods lues dans le fichier
local broken = false         -- fichier illisible ou écriture en échec : on n'y touche plus
local receiver = {}

local function settings() return config.report or {} end
local function clock() return love.timer.getTime() end

local function dlog(msg) log.write('[compte rendu] ' .. tostring(msg)) end

--- Texte sur une ligne, sans `//`, sans couper un caractère accentué.
function run_report.clean(text, limit)
	text = tostring(text):gsub('[%c]+', ' '):gsub('/+', '/')
	limit = limit or run_report.MAX_TEXT
	if #text <= limit then return text end
	while limit > 0 and text:byte(limit + 1) >= 128 and text:byte(limit + 1) < 192 do limit = limit - 1 end
	return text:sub(1, limit)
end

local function available()
	return settings().enabled ~= false and not broken and game ~= nil and configLoader ~= nil
		and type(game.setModSavePreference) == 'function'
		and type(game.saveModPreferences) == 'function' and type(game.modSaveList) == 'table'
end

-- ---------------------------------------------------------------------------
-- Fichier
-- ---------------------------------------------------------------------------
--- Une valeur abîmée ou inconnue est ignorée : elle ne sera pas réécrite.
local function keepOwn(field, value)
	if field == MODE then
		if value == '0' or value == '1' then stored[MODE] = value end
	elseif field == LAST then
		if value:match('^%d+$') and #value <= 9 then stored[LAST] = value end
	elseif field:match('^record_[%w_]+$') then
		if value:match('^%d+:%d+$') and #value <= 20 then stored[field] = value end
	elseif field:match('^sd_%w+$') then
		if not value:find('%c') and #value <= 2 * run_report.MAX_TEXT then stored[field] = value end
	elseif field:match('^reglage_%a+$') then
		if value:match('^%a+$') and #value <= 20 then stored[field] = value end
	elseif field == 'groupe' or field == 'plantage' or field:match('^r%d_%a+%d*$') and not value:find('%c') and #value <= 2 * run_report.MAX_TEXT then
		stored[field] = value
	end
end

local function readFile()
	stored, foreign = {}, {}
	configLoader.readFile({ attemptLoadCallback = function(_, category, field, value)
		if category == run_report.CATEGORY then return keepOwn(field, value) end
		local list = foreign[category] or { fields = {}, values = {} }
		foreign[category] = list
		if list.values[field] == nil then list.fields[#list.fields + 1] = field end
		list.values[field] = value
	end }, game.MOD_PREFERENCES_FILE)
end

--- Prête une voix, le temps d'une écriture, aux mods absents de cette session.
local function lend()
	local lent = {}
	for category, list in pairs(foreign) do
		if game.modSaveList[category] == nil then
			for _, field in ipairs(list.fields) do
				local key = category .. field
				if configLoader.associatedSaving[key] == nil then
					local value = list.values[field]
					configLoader:associateSaving(category, field, function() return value end)
					lent[#lent + 1] = { key = key }
				end
			end
			game.setModSavePreference(category, list.fields)
			lent[#lent + 1] = { category = category }
		end
	end
	return lent
end

local function takeBack(lent)
	for _, item in ipairs(lent) do
		if item.category then game.modSaveList[item.category] = nil end
		if item.key then configLoader.associatedSaving[item.key] = nil end
	end
end

local function save()
	local fields = {}
	for field in pairs(stored) do fields[#fields + 1] = field end
	table.sort(fields)
	for _, field in ipairs(fields) do
		if configLoader.associatedSaving[run_report.CATEGORY .. field] == nil then
			configLoader:associateSaving(run_report.CATEGORY, field, function()
				return stored[field] or ''
			end)
		end
	end
	game.setModSavePreference(run_report.CATEGORY, fields)
	local lent = lend()
	local ok, err = pcall(game.saveModPreferences)
	takeBack(lent)
	if not ok then error(err, 0) end
end

--- Le « mode zombie » gardé d'un lancement à l'autre. Il passe par ce fichier, seul que le
-- jeu écrive pour un mod, et par ce module, seul à le réécrire en entier : deux auteurs
-- s'effaceraient. Indépendant de config.report.enabled.
local function onFile(fn)
	if broken then error('préférences de mods illisibles ou en lecture seule', 0) end
	local ok, value = pcall(function()
		if not stored then readFile() end
		return fn()
	end)
	if ok then return value end
	broken = true
	error(value, 0)
end

function run_report.readMode()
	return onFile(function() return stored[MODE] == '1' end)
end

function run_report.writeMode(active)
	onFile(function()
		stored[MODE] = active and '1' or '0'
		save()
	end)
end

--- Réglages du joueur (scripts/settings.lua), même fichier et même auteur.
function run_report.readSetting(id)
	return onFile(function() return stored['reglage_' .. id] end)
end

function run_report.writeSetting(id, value)
	onFile(function()
		stored['reglage_' .. id] = value
		save()
	end)
end

--- Progression de SOURDINE (scripts/sourdine_progress.lua), même fichier et même auteur.
function run_report.readCampaign(key)
	return onFile(function() return stored['sd_' .. key] end)
end

function run_report.writeCampaign(key, value)
	onFile(function()
		stored['sd_' .. key] = run_report.clean(value, 2 * run_report.MAX_TEXT)
		save()
	end)
end

--- Record d'une carte en mode Vagues : meilleure vague atteinte, puis le plus de tués.
-- Compare la partie qui vient de finir, garde la meilleure.
-- @return { wave, kills } d'avant cette partie (nil : première), et vrai si elle est battue
function run_report.record(map, wave, kills)
	if type(game.setModSavePreference) ~= 'function' or not configLoader then return nil, false end
	local field = 'record_' .. (tostring(map or 'carte'):gsub('[^%w_]', '_'):sub(1, 60))
	wave, kills = math.floor(wave or 0), math.floor(kills or 0)
	local previous, beaten
	onFile(function()
		local w, k = (stored[field] or ''):match('^(%d+):(%d+)$')
		if w then previous = { wave = tonumber(w), kills = tonumber(k) } end
		beaten = wave > 0 and (not previous or wave > previous.wave
			or wave == previous.wave and kills > previous.kills)
		if beaten then
			stored[field] = wave .. ':' .. kills
			save()
		end
	end)
	return previous, beaten
end

--- Record d'une carte en Percée : le meilleur temps, puis le plus de tués.
-- @return { time, kills } d'avant cette partie (nil : première), et vrai si elle est battue
function run_report.recordTime(map, time, kills)
	if type(game.setModSavePreference) ~= 'function' or not configLoader then return nil, false end
	local field = 'record_percee_' .. (tostring(map or 'carte'):gsub('[^%w_]', '_'):sub(1, 60))
	time, kills = math.max(1, math.floor(time or 0)), math.floor(kills or 0)
	local previous, beaten
	onFile(function()
		local t, k = (stored[field] or ''):match('^(%d+):(%d+)$')
		if t then previous = { time = tonumber(t), kills = tonumber(k) } end
		beaten = not previous or time < previous.time or time == previous.time and kills > previous.kills
		if beaten then
			stored[field] = time .. ':' .. kills
			save()
		end
	end)
	return previous, beaten
end

--- Trace du groupe « Zombie » de « Load map » (scripts/bootstrap.lua) : sans --debug, print
-- ne va nulle part, et le journal n'est pas encore chargé au démarrage.
function run_report.writeGroupNote(text)
	onFile(function()
		stored.groupe = tostring(text):gsub('%c', ' '):gsub('//', '/'):sub(1, run_report.MAX_TEXT)
		save()
	end)
end

--- Ce qui manquait quand le dessin de l'interface a planté (scripts/ui_tint.lua).
function run_report.writeCrashNote(text)
	onFile(function()
		stored.plantage = tostring(text):gsub('%c', ' '):gsub('//', '/'):sub(1, run_report.MAX_TEXT)
		save()
	end)
end

-- ---------------------------------------------------------------------------
-- Contenu d'une partie
-- ---------------------------------------------------------------------------
--- @return type ('lua' ou 'images'), mégaoctets ; nil si rien n'est lisible
local function memory()
	if collectgarbage then return 'lua', collectgarbage('count') / 1024 end
	local ok, stats = pcall(function() return love.graphics.getStats() end)
	if ok and stats and stats.texturememory then return 'images', stats.texturememory / 1048576 end
	return nil
end

local function sampleMemory()
	local kind, value = memory()
	if not kind then return end
	local mem = run.memory or { kind = kind, first = value, max = value }
	mem.last, mem.max = value, math.max(mem.max, value)
	run.memory = mem
end

local MUTATORS = { 'zombie', 'waves', 'night', 'escape', 'infection', 'rising', 'katana' }

--- Relève l'état du mode tant qu'il existe : teardownMode l'efface.
local function observe(owner)
	run.duration = math.max(0, (owner.gameTime or 0) - (owner.runStartTime or 0))
	if owner.director then run.wave = owner.director.wave end
	local infected = owner.infection and owner.infection.model
	run.infected = infected ~= nil and (infected.level or 0) >= 100
end

local function deathCause()
	if run.hurtBy and clock() - run.hurtAt <= CAUSE_WINDOW then return run.hurtBy end
	return run.infected and 'infection' or 'inconnue'
end

--- Range la partie dans son emplacement, à la place de la partie d'il y a dix parties.
local function compose()
	if not run.number then
		run.number = (tonumber(stored[LAST]) or 0) + 1
		stored[LAST] = tostring(run.number)
	end
	local slot = 'r' .. run.number % math.max(1, math.min(10, settings().keepRuns or 10)) .. '_'
	for field in pairs(stored) do
		if field:sub(1, #slot) == slot then stored[field] = nil end
	end
	local function put(name, text) stored[slot .. name] = run_report.clean(text) end
	put('info', string.format('partie:%d; version:%s; carte:%s; mutators:%s; duree:%d; vague:%s; fin:%s; cause:%s; tues:%d; ecriture:%.1f',
		run.number, config.modVersion, run.map, run.mutators, run.duration, tostring(run.wave or '-'),
		run.outcome or (run.paused and 'pause') or 'en cours',
		run.outcome == 'mort' and run.cause or '-', run.kills, (run.cost or 0) * 1000))
	local bands, spent = {}, {}
	for i, band in ipairs(run.probe.bands) do
		if band.frames > 0 then
			-- temps passé dans le mod, ms par image
			spent[#spent + 1] = string.format('%s:%.1f', frame_probe.BANDS[i], (band.spent or 0) / band.frames * 1000)
			bands[#bands + 1] = string.format('%s:%.1f/%.0f/%.0f', frame_probe.BANDS[i],
				band.frames / band.elapsed, band.worst * 1000, band.elapsed)
		end
	end
	if #bands > 0 then
		put('fps', table.concat(bands, '; '))
		put('mod', table.concat(spent, '; '))
	end
	if run.memory then
		put('mem', string.format('type:%s; debut:%.0f; fin:%.0f; max:%.0f',
			run.memory.kind, run.memory.first, run.memory.last, run.memory.max))
	end
	-- sonde détaillée, si elle tourne (config.perf.probe)
	local perf = package.loaded['scripts/perf_probe']
	for i, line in ipairs(perf and perf.lines or {}) do put('perf' .. i, line) end
	for i, entry in ipairs(log.errors) do
		put(string.format('e%02d', i), entry.count .. 'x ' .. entry.text:gsub('^%[DS%] ', ''))
	end
	-- infectés qui ont changé de place d'un coup (scripts/jump_watch.lua) : un relevé, pas des fautes
	local jumps = package.loaded['scripts/jump_watch']
	if jumps then
		local found, total = jumps.report()
		put('sauts', 'total:' .. total)
		for i, line in ipairs(found) do put(string.format('s%02d', i), line) end
	end
	for i, answer in ipairs(run.answers) do
		put(string.format('b%02d', i), table.concat(answer, ' | '))
	end
end

--- Écrit la partie en cours. La durée d'une écriture est mesurée : au-delà de
-- `slowCost`, les écritures en jeu s'espacent (`slowPeriod`).
local function write()
	if not available() then return false end
	local started = clock()
	local ok, err = pcall(function()
		if not stored then readFile() end
		sampleMemory()
		compose()
		save()
	end)
	run.cost = clock() - started
	run.nextWrite = clock() + (run.cost > (settings().slowCost or 0.004)
		and settings().slowPeriod or settings().period or 60)
	if not ok then
		broken = true
		dlog('ERREUR, plus aucune écriture : ' .. tostring(err))
	end
	return ok
end

-- ---------------------------------------------------------------------------
-- Vie d'une partie
-- ---------------------------------------------------------------------------
local function watched()
	return { mainMenu.EVENTS.OPENED_INGAME_MENU, mainMenu.EVENTS.CLOSED_INGAME_MENU,
		frameController.EVENTS.CLEARED_FRAMES, -- dernière fenêtre fermée
		game.EVENTS.RETURNING_TO_MAIN_MENU, game.EVENTS.LEVEL_FINISHED }
end

function receiver:handleEvent(eventID)
	if not run then return end
	run.probe:skip() -- le jeu était figé : ce n'est pas une image lente
	if eventID == mainMenu.EVENTS.OPENED_INGAME_MENU then
		run.paused = true
		write()
	elseif eventID == mainMenu.EVENTS.CLOSED_INGAME_MENU then
		run.paused = false
	elseif eventID == game.EVENTS.LEVEL_FINISHED then
		run_report.finish('mission terminee')
	elseif eventID == game.EVENTS.RETURNING_TO_MAIN_MENU then
		run_report.close('menu')
	end
end

local function begin(owner, probe)
	local names = {}
	for _, name in ipairs(MUTATORS) do
		if owner.features and owner.features[name] then names[#names + 1] = name end
	end
	probe.bands = frame_probe.newBands()
	run = { owner = owner, probe = probe, startedAt = clock(), map = run_report.clean(owner.currentMapID or '?', 40),
		mutators = #names > 0 and table.concat(names, '+') or '-', duration = 0, kills = 0,
		answers = {}, nextCheck = 0, nextMemory = 0, nextWrite = clock() + run_report.FIRST_WRITE }
	pcall(function() events:addDirectReceiver(receiver, watched(), 'handleEvent') end)
end

local function step(owner, probe)
	if not run then
		if not owner.modeActive or not available() then return end
		begin(owner, probe)
	end
	local now = clock()
	if now < run.nextCheck then return end
	run.nextCheck = now + 1
	observe(owner)
	if now >= run.nextMemory then
		run.nextMemory = now + MEMORY_PERIOD
		sampleMemory()
	end
	if run.outcome then return end
	if owner:isPlayerDead() then return run_report.finish('mort') end
	if now >= run.nextWrite then write() end
end

--- À chaque image, après le travail du mod. Coût : une lecture d'horloge.
function run_report.update(owner, probe)
	if broken then return end
	local ok, err = pcall(step, owner, probe)
	if ok then return end
	broken = true
	dlog('ERREUR, compte rendu arrêté : ' .. tostring(err))
end

--- Fin connue (mort, sortie atteinte, mission terminée) : la première compte.
function run_report.finish(outcome)
	if not run or run.outcome then return false end
	pcall(observe, run.owner)
	run.outcome, run.cause = outcome, deathCause()
	return write()
end

--- L'état du mode va disparaître : dernière écriture, et les fautes de cette
-- partie ne seront pas comptées dans la suivante. Un rechargement immédiat, sans
-- rien à signaler, ne prend la place d'aucune partie.
function run_report.close(outcome)
	if not run then return false end
	local ok, dead = pcall(run.owner.isPlayerDead, run.owner)
	if run.number or #log.errors > 0 or clock() - run.startedAt >= run_report.FIRST_WRITE then
		if run.outcome then write() else run_report.finish(ok and dead and 'mort' or outcome or 'rechargement') end
	end
	log.errors = {}
	local jumps = package.loaded['scripts/jump_watch']
	if jumps then jumps.reset() end
	run = nil
	pcall(function() events:removeDirectReceiver(receiver, watched(), 'handleEvent') end)
	return true
end

function run_report.kill() if run then run.kills = run.kills + 1 end end

--- Dernier coup reçu par le joueur : catégorie de zombie.
function run_report.hurt(cause)
	if run and cause then run.hurtBy, run.hurtAt = cause, clock() end
end

--- Réponse du banc d'essai. Une seule par situation : la dernière donnée.
-- @return true si elle est écrite dans le fichier
function run_report.answer(situation, good, detail)
	if not run then return false end
	local answer = { good and 'bon' or 'probleme', situation, detail }
	for i, old in ipairs(run.answers) do
		if old[2] == situation then table.remove(run.answers, i) break end
	end
	if #run.answers >= run_report.MAX_ANSWERS then table.remove(run.answers, 1) end
	run.answers[#run.answers + 1] = answer
	return write()
end

function run_report.current() return run end

--- Pour les tests : comme au démarrage du jeu.
function run_report.forget()
	run, stored, foreign, broken = nil, nil, {}, false
end

return run_report
