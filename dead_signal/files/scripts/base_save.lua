-- DEAD SIGNAL — « For Supplies » dans la sauvegarde du jeu.
--
-- game.save (_reference/api_dump/game/game.lua.txt) appelle hook.call('saveGame', table) juste
-- avant bitser.dumps : le mod y ajoute une seule clé, faite de nombres, chaînes, booléens et
-- tables. Au chargement, game.saveData porte cette table jusqu'après FINISHED_LOAD. Le jeu lit
-- ses champs par leur nom : sans le mod, la clé est ignorée ; sans la clé (ancienne sauvegarde),
-- la partie commence comme avant.
--
-- La table lue attend dans `pending`, et chaque partie la prend quand elle est prête : le
-- directeur de vagues (controller), la base et les tourelles (turrets, une fois le joueur là), le
-- jour et la nuit (far_days).
local base = require('scripts/base')
local config = require('scripts/config')
local log = require('scripts/log')
local wave_director = require('scripts/wave_director')

local base_save = {}
base_save.KEY = 'ds_outpost'
base_save.VERSION = 1
--- Répit avant que les arrivées reprennent dans une nuit rechargée, et jour au minimum (s).
base_save.GRACE = 8

local pending
local hooked = false

local function dlog(msg) log.write('[sauvegarde] ' .. tostring(msg)) end

local function copy(list)
	local out = {}
	for k, v in pairs(list or {}) do out[k] = v end
	return out
end

local function captureDirector(owner)
	local d = owner.director
	local STATE = wave_director.STATE
	if d.state == STATE.GAME_OVER then return nil end
	local night = d.state == STATE.SPAWNING or d.state == STATE.COMBAT
	return { night = night, wave = d.wave, state = d.state, timer = d.timer,
		score = d.score, wavesCompleted = d.wavesCompleted, totalKills = copy(d.totalKills),
		queue = night and copy(d.queue) or nil,
		alive = night and copy(d.aliveByCategory) or nil,
		planned = not night and d.plan and copy(d.plan.queue) or nil }
end

local function captureTurrets(t)
	local b = t.base
	local out = { scrap = t.scrap, stock = copy(t.stock), selected = t.selected, shop = t.shop,
		kits = t.kits, pulsed = t.pulsed, nextID = t.nextID, turrets = {}, walls = {},
		x = b.x, y = b.y, lines = b.lines, wallLevel = b.wallLevel, storeLevel = b.storeLevel,
		supplies = copy(b.stock), emitter = b.emitter.hp }
	for i, u in ipairs(t.list) do
		out.turrets[i] = { id = u.id, kind = u.kind, level = u.level, x = u.x, y = u.y,
			angle = u.angle, head = u.head, hp = u.hp, ammo = u.ammo }
	end
	for i, s in ipairs(b.segments) do
		out.walls[i] = { layer = s.layer, side = s.side, along = s.along, hp = s.hp }
	end
	return out
end

local function captureDays(s)
	local directions = {}
	for i, direction in ipairs(s.directions) do directions[i] = direction.id end
	return { made = s.made, sector = s.sector, firstDay = s.firstDay, sinceDay = s.sinceDay,
		planned = s.planned, wantObjective = s.wantObjective, directions = directions,
		objective = s.objective and copy(s.objective) or nil }
end

--- @return la table à écrire, ou nil (autre mode, pas de partie). Ce qui attend encore d'être
-- repris est réécrit tel quel : sauvegarder juste après un chargement ne perd rien.
function base_save.capture(owner)
	if not (owner and owner.modeActive and owner.features and owner.features.scavenge and owner.director) then
		return nil
	end
	local data = { version = base_save.VERSION, map = owner.currentMapID }
	local rest = pending or {}
	data.director = rest.director or captureDirector(owner)
	local t = require('scripts/turrets').getState()
	data.turrets = rest.turrets
		or (t and t.base and t.world == owner.currentWorldObj and captureTurrets(t)) or nil
	local s = require('scripts/far_days').getState()
	data.days = rest.days or (s and s.owner == owner and captureDays(s)) or nil
	data.stashes = rest.stashes or (owner.scavenge and owner.scavenge.capture and owner.scavenge:capture()) or nil
	data.loot = rest.loot or require('scripts/boss_loot').capture(owner)
	return data
end

--- Une seule fois par lancement : hook.add empile sans remplacer.
function base_save.install(owner)
	if hooked or not (hook and hook.add) then return false end
	hook.add('saveGame', base_save.KEY, function(saveTable)
		local ok, err = pcall(function() saveTable[base_save.KEY] = base_save.capture(owner) end)
		if not ok then
			saveTable[base_save.KEY] = nil
			log.noteError('sauvegarde de la base : ' .. tostring(err))
		end
	end)
	hooked = true
	return true
end

--- FINISHED_LOAD : la sauvegarde qu'on charge.
function base_save.stash(saveData)
	local data = saveData and saveData[base_save.KEY]
	pending = nil
	if type(data) == 'table' and data.version == base_save.VERSION then
		pending = { map = data.map, director = data.director, turrets = data.turrets, days = data.days,
			loot = data.loot, stashes = data.stashes }
		dlog('base trouvée dans la sauvegarde (' .. tostring(data.map) .. ')')
	end
end

--- Partie neuve, redémarrage, retour au menu.
function base_save.forget() pending = nil end

local function take(owner, part)
	if not pending or pending.map ~= owner.currentMapID then return nil end
	if not (owner.features and owner.features.scavenge) then return nil end
	local data = pending[part]
	pending[part] = nil
	return data
end

--- Les infectés de la vague, rendus par le jeu puis repris par le mod comme « convertis »,
-- redeviennent membres de la vague ; ceux qui manquent retournent dans la file.
local function rejoin(owner, d, alive)
	local missing = copy(alive)
	for _, z in ipairs(owner.zombies or {}) do
		if z.converted and (missing[z.category] or 0) > 0 then
			missing[z.category] = missing[z.category] - 1
			z.converted, z.ambient, z.wave = nil, nil, d.wave
			d.aliveByCategory[z.category] = (d.aliveByCategory[z.category] or 0) + 1
			d.alive = d.alive + 1
		end
	end
	for _, category in ipairs(wave_director.CATEGORIES) do
		for _ = 1, missing[category] or 0 do d.queue[#d.queue + 1] = category end
	end
end

--- Les réserves des quartiers pas encore prises, une seule fois.
function base_save.takeStashes(owner) return take(owner, 'stashes') end

--- Les butins de boss pas encore fouillés, une seule fois.
function base_save.takeLoot(owner) return take(owner, 'loot') end

--- Après director:start() et la reprise des infectés sauvegardés.
function base_save.applyDirector(owner)
	local data, d = take(owner, 'director'), owner.director
	if not data or not d then return false end
	d.wave = data.wave
	d.score, d.wavesCompleted = data.score or 0, data.wavesCompleted or 0
	for category, n in pairs(data.totalKills or {}) do d.totalKills[category] = n end
	if data.night then
		d.state, d.waveActive = wave_director.STATE.SPAWNING, true
		d.queue, d.plan = copy(data.queue), nil
		d.alive, d.others = 0, 0
		d.aliveByCategory = wave_director.newCounts()
		rejoin(owner, d, data.alive)
		d.spawnTimer = base_save.GRACE
	else
		d.state, d.timer = data.state, math.max(base_save.GRACE, data.timer or 0)
		-- Les endormis de la nuit à venir sont déjà dans la sauvegarde : ne pas en replacer.
		if data.planned then d.plan = { wave = d.wave + 1, queue = copy(data.planned) } end
		-- far_days, à son démarrage, remet la durée du premier jour : la reposer après.
		pending.dayTimer = d.timer
	end
	dlog((data.night and 'nuit ' or 'jour, vague ') .. tostring(d.wave) .. ' reprise')
	return true
end

--- Rend à `t` (état de scripts/turrets.lua, base neuve déjà montée) ce qui était sauvegardé.
-- @return vrai si la base a été reprise
function base_save.applyTurrets(owner, t, walkable, fitAt)
	local data = take(owner, 'turrets')
	if not data then return false end
	-- La base reste où la partie l'avait : la règle du centre ne vaut qu'à la première pose.
	local b = base.new(data.x, data.y, walkable, fitAt and fitAt(data.x, data.y))
	b.wallLevel, b.storeLevel = data.wallLevel, data.storeLevel
	for _, s in ipairs(b.segments) do s.hp = config.turrets.base.wallHp[b.wallLevel] end
	while b.lines < data.lines and base.buildLine(b) do end
	local hp = {}
	for _, s in ipairs(data.walls or {}) do hp[s.layer .. '/' .. s.side .. '/' .. s.along] = s.hp end
	for _, s in ipairs(b.segments) do s.hp = hp[s.layer .. '/' .. s.side .. '/' .. s.along] or s.hp end
	for kind, n in pairs(data.supplies or {}) do b.stock[kind] = n end
	b.emitter.hp = data.emitter
	t.base = b
	t.scrap, t.selected, t.shop = data.scrap, data.selected, data.shop
	t.kits, t.pulsed, t.nextID = data.kits, data.pulsed, data.nextID
	for kind, n in pairs(data.stock or {}) do t.stock[kind] = n end
	t.list = {}
	for _, u in ipairs(data.turrets or {}) do
		if config.turrets.kinds[u.kind] then
			local turret = copy(u)
			turret.cooldown = 0.5
			t.list[#t.list + 1] = turret
		end
	end
	dlog('base reprise : ' .. #t.list .. ' tourelle(s), ' .. tostring(b.lines) .. ' ligne(s)')
	return true
end

--- Après le démarrage du jour et de la nuit (`s` : son état). `directions` : far_days.DIRECTIONS.
function base_save.applyDays(owner, s, directions)
	local timer = pending and pending.dayTimer
	local data = take(owner, 'days')
	if timer and owner.director then owner.director.timer = timer end
	if not data then return false end
	s.made, s.sector, s.firstDay, s.sinceDay = data.made, data.sector, data.firstDay, data.sinceDay
	s.planned, s.wantObjective = data.planned, data.wantObjective
	s.objective = data.objective and copy(data.objective) or nil
	if s.objective then s.objective.working = false end
	s.directions = {}
	for _, id in ipairs(data.directions or {}) do
		for _, direction in ipairs(directions) do
			if direction.id == id then s.directions[#s.directions + 1] = direction end
		end
	end
	return true
end

return base_save
