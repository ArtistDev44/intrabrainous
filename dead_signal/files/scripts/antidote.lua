-- DEAD SIGNAL — règles propres à la carte ANTIDOTE.
-- Zombie et Vision nocturne y sont cochés d'avance (bootstrap.lua). La carte garde ses
-- zombies même décochés, et coupe toujours les vagues.
-- Fuite, cochée, s'y joue comme ailleurs, après l'introduction (controller.lua) ; elle
-- coupe alors le compte à rebours de Steve (steve_timer.lua).
-- Tous les ennemis sont placés à la main ; leur classe vient de antidote_data.lua,
-- généré avec la carte par tools/map_antidote/carte_antidote.py.
local antidote = {}

antidote.MAP_ID = 'antidote'
antidote.INTRO = 'ds_intro'
antidote.TRIGGER_MARGIN = 64 -- px entre la sortie de Fuite et un déclencheur de l'histoire

function antidote.isMap(mapID) return mapID == antidote.MAP_ID end

--- Identifiant du jeu, celui de la carte (« goon_u_12 »).
local function idOf(npc)
	local id = npc and npc.id
	if type(id) ~= 'string' and npc and npc.getID then
		local ok, value = pcall(npc.getID, npc)
		if ok then id = value end
	end
	return id
end

antidote.idOf = idOf

--- Hordes en réserve de la carte (scripts/far_sleep.lua) ; aucune ailleurs.
function antidote.reserves(mapID)
	if not antidote.isMap(mapID) then return {} end
	local ok, data = pcall(require, 'scripts/antidote_data')
	return ok and data.reserves or {}
end

--- Classe de zombie prévue pour cet ennemi, ou nil hors de la carte.
function antidote.categoryOf(npc, mapID)
	-- la campagne SOURDINE pose aussi ses infectés dans ses cartes (sourdine_zones_N.lua)
	local chapter = type(mapID) == 'string' and mapID:match('^sourdine_([123])$')
	if chapter then
		local ok, zones = pcall(require, 'scripts/sourdine_zones_' .. chapter)
		return ok and zones.categories and zones.categories[idOf(npc)] or nil
	end
	if not antidote.isMap(mapID) then return nil end
	local ok, data = pcall(require, 'scripts/antidote_data')
	return ok and data.categories[idOf(npc)] or nil
end

--- Marque les infectés militaires de la carte : ils prennent l'allure de soldat
-- (zombie_types.variantFor). Liste générée avec la carte ; aucune ailleurs.
function antidote.markSoldier(npc, mapID)
	if not antidote.isMap(mapID) then return end
	local ok, data = pcall(require, 'scripts/antidote_data')
	if ok and data.soldiers and data.soldiers[idOf(npc)] then npc.__dsSoldier = true end
end

--- L'introduction a-t-elle été lancée ? Le jeu la note dès son début (cutscene.lua:911)
-- et sauvegarde cette liste. @param scenes gestionnaire cutscene du jeu
function antidote.introPlayed(scenes)
	local ok, seen = pcall(function() return scenes:hasPlayedCutsceneID(antidote.INTRO) end)
	return (ok and seen) and true or false
end

--- Déclencheurs de cinématique de la carte : { id, x, y = centre, w, h = demi-côtés }, en px.
function antidote.sceneZones(world)
	local scenes = {}
	for _, object in ipairs(world and world.objects or {}) do
		if object.class == 'cutscene_trigger' then
			local x, y = object:getCenter()
			local w, h = object:getDimensions()
			scenes[#scenes + 1] = { id = object.cutsceneID, x = x, y = y, w = w / 2, h = h / 2 }
		end
	end
	return scenes
end

--- Lieux où Fuite peut ouvrir sa sortie : tout ce qui se rejoint à pied depuis la
-- cabane SANS carte d'accès, donc jamais les zones fermées du bunker, même quand le
-- joueur en a déjà les cartes. Jamais non plus sur un déclencheur de l'histoire.
-- La grille est celle de la flèche de guidage, au rayon du joueur (antidote_data.lua).
-- @return function(x, y en px) -> booléen
function antidote.exitFilter(world)
	local data = require('scripts/antidote_data').guide
	local plan = require('scripts/guide').new(data)
	local cabin = data.stages[#data.stages] -- dernière étape : Steve, dans la cabane
	local open = plan:field(cabin.cx, cabin.cy, {})
	local margin, scenes = antidote.TRIGGER_MARGIN, antidote.sceneZones(world)
	return function(x, y)
		if not open[math.floor(y / plan.cell) * plan.w + math.floor(x / plan.cell)] then return false end
		for _, scene in ipairs(scenes) do
			if math.abs(x - scene.x) <= scene.w + margin and math.abs(y - scene.y) <= scene.h + margin then return false end
		end
		return true
	end
end

-- Corps posés sur la carte (map_decor, mort() de carte_antidote.py) : images
-- « truck_death_3_8 ». Leur matériel est à LOOT_RANGE px au plus.
local BODY_QUAD = '_death_%d+_%d+$'
local LOOT = { ammo_pickup = true, bandage = true, armor = true, dropped_weapon = true }
antidote.LOOT_RANGE = 44
-- Assez de place pour contourner le corps : au moins ROOM_CELLS cellules de 8 px à
-- ROOM_STEPS pas ou moins. Un couloir sans issue de trois cases en offre 110 au plus.
antidote.ROOM_STEPS = 14
antidote.ROOM_CELLS = 160

local function room(plan, open, start)
	local seen, list = { [start] = 0 }, { start }
	local i = 1
	while list[i] do
		local cell = list[i]
		if seen[cell] < antidote.ROOM_STEPS then
			for side = 1, 4 do
				local near = cell + (side == 1 and 1 or side == 2 and -1 or side == 3 and plan.w or -plan.w)
				if open[near] and not seen[near] then
					seen[near] = seen[cell] + 1
					list[#list + 1] = near
				end
			end
		end
		i = i + 1
	end
	return #list
end

--- Corps qui peuvent se relever (mutator Rising Dead), dans l'ordre du trajet :
-- encore du matériel à côté, de la place autour, jamais le premier du trajet.
-- @return liste d'objets du jeu, nombre de corps déjà retirés de la carte
function antidote.wakingBodies(world)
	local bodies, loot, gone = {}, {}, 0
	for _, object in ipairs(world.objects) do
		if LOOT[object.class] then
			loot[#loot + 1] = object
		elseif object.class == 'map_decor' and tostring(object.quad):find(BODY_QUAD) then
			bodies[#bodies + 1] = object
		end
	end
	-- Le jeu garde les objets de la carte d'origine (world.lua:4537).
	for _, data in pairs(world.mapObjectDataBySMI or {}) do
		if tostring(data.quad):find(BODY_QUAD) then gone = gone + 1 end
	end
	gone = math.max(0, gone - #bodies)
	local data = require('scripts/antidote_data').guide
	local plan = require('scripts/guide').new(data)
	local cabin = data.stages[#data.stages]
	-- Tout sauf l'issue de secours, qui ramène du bunker à la cabane : la distance
	-- donne alors l'ordre du trajet.
	local open = plan:field(cabin.cx, cabin.cy, { acces = true, quartiers = true, technique = true, labo = true })
	local list, first = {}, nil
	for _, object in ipairs(bodies) do
		local x, y = object:getCenter()
		local cell = plan:cellAt(open, x, y)
		if cell then
			local rich = false
			for _, item in ipairs(loot) do
				local lx, ly = item:getCenter()
				rich = rich or (lx - x) ^ 2 + (ly - y) ^ 2 <= antidote.LOOT_RANGE ^ 2
			end
			local entry = { object = object, order = open[cell] }
			if not first or entry.order < first.order then first = entry end
			if rich and room(plan, open, cell) >= antidote.ROOM_CELLS then list[#list + 1] = entry end
		end
	end
	table.sort(list, function(a, b) return a.order < b.order end)
	local out = {}
	for _, entry in ipairs(list) do
		if entry ~= first then out[#out + 1] = entry.object end
	end
	return out, gone
end

--- Volume des boucles d'ambiance de la carte (level : config.audio.ambience).
-- Le jeu applique deux fois le volume de la fiche du son, dans adjustContainerVolume
-- (environment_sound.lua:401) puis dans getPlaybackData (sound_container.lua:305) :
-- des grillons prévus à 0,4 sortent à 0,16, sous la musique. overallVolume corrige
-- et ne va jamais dans une sauvegarde. Ne touche que les zones sans bruit (noise = 0) :
-- le vent et les feux gardent leur volume. @param sounds table sound du jeu
function antidote.setAmbience(world, sounds, level)
	for _, zone in ipairs(world and world.objects or {}) do
		if zone.class == 'environment_sound' and zone.noise == 0 then
			local data = sounds.getSoundData(zone.sound)
			if data and data.volume > 0 then zone:setOverallVolume(level / data.volume) end
		end
	end
end

--- Faut-il donner l'équipement de départ ? Oui au vrai début du niveau. Pas en
-- rechargeant une sauvegarde : cela remettrait la réserve à sa valeur de départ et
-- reprendrait le pistolet en main. Exception : un joueur sans aucune arme à feu.
-- env : { cutscene = gestionnaire du jeu, player = joueur, weaponIDs = armes à feu }.
function antidote.needsLoadout(env)
	if not antidote.introPlayed(env.cutscene) then return true end
	for _, id in ipairs(env.weaponIDs) do
		local ok, weapon = pcall(env.player.getWeaponByID, env.player, id)
		if ok and weapon then return false end
	end
	return true
end

--- Steve et Sean ne deviennent jamais des zombies, quelle que soit la carte :
-- leurs classes héritent de goon et peuvent être rangées parmi les combattants.
function antidote.isProtected(npc)
	local class = npc and npc.class
	if type(class) == 'string' and (class:find('^steve') or class:find('^sean')) then return true end
	return idOf(npc) == 'steve'
end

return antidote
