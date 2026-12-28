-- DEAD SIGNAL — planche du décor militaire d'ANTIDOTE (tools/generate_world_art.py).
--
-- Elle est lue au démarrage du mod, avant toute partie. Preuves (_reference/api_dump) :
--   - game/game.lua, fonction 1681, pc 48-51 : love.filesystem.loadMods() ; les planches du jeu
--     sont déjà lues (load_game.lua pc 16, 'game/textures') et aucune carte n'est ouverte.
--   - game/world/world.lua:4114 et 4122 (_loadMapObjects) : c'est là, à l'ouverture d'une carte
--     ou d'une sauvegarde, que naissent les objets. MAP_LOADED arrive après : trop tard.
--   - game/objects/generic_object.lua, setQuad (98) : l'objet cherche son image dans
--     quadLoader.allQuads à ce moment-là et la garde. Si elle manque, le jeu écrit « missing
--     quad » et pose missing_object_quad (carré de 32 px) : pas de plantage, un décor laid.
--   - engine/spritesheet_parser.lua, parse (9) : une planche absente lève une erreur, d'où le
--     pcall ; sans filtre donné, 'nearest' partout, comme bs_objects (game/textures.lua pc 22).
--   - game/objects/map_obstacle.lua, pullSizeFromQuad (747) : la collision fait la taille de
--     l'image, sauf si sizeOverride[image] en donne une autre (les voitures du jeu font 52 px de
--     large, leur boîte 42). Elle est posée au centre de l'image (placeBody, 641) et tourne avec
--     l'objet (updateRotation, 654 : body:setAngle(angle)).
local log = require('scripts/log')
local asset_paths = require('scripts/asset_paths')

local world_art = {}

world_art.SHEET = 'textures/world/ds_world'
-- Planches des barricades (tools/generate_planks.py, scripts/barricade.lua).
world_art.PLANKS = 'textures/world/ds_planks'
-- Tourelles de QUARANTAINE (tools/generate_turret_art.py, scripts/turrets.lua).
world_art.TURRETS = 'textures/world/ds_turrets'
-- Décalques d'abandon (tools/generate_decay.py, scripts/decay.lua).
world_art.DECAY = 'textures/world/ds_decay'
-- Soldats morts : planche vide, peinte chez le joueur (zombie_painter.paintCorpses).
world_art.SOLDIERS = 'textures/world/ds_soldiers'
-- Corps du jeu qui sont des soldats sur ANTIDOTE ; les poses sont celles de la carte.
local SOLDIER_BODIES = { merc = true, bodyg = true }

-- Collision de chaque obstacle, en pixels, centrée sur l'image. map_antidote/militaire.py lit
-- cette table pour poser les objets : une seule source. Le canon d'un char dépasse, il ne bloque pas.
world_art.BOXES = {
	ds_tank = { 90, 172 },
	ds_tank_wreck = { 90, 172 },
	ds_apc = { 64, 158 },
	ds_apc_wreck = { 64, 158 },
	ds_truck = { 62, 180 },
	ds_car_burnt_1 = { 46, 104 },
	ds_car_burnt_2 = { 46, 104 },
	ds_car_burnt_3 = { 46, 104 },
	ds_hedgehog = { 34, 30 },
	ds_sandbags_1 = { 48, 20 },
	ds_sandbags_2 = { 34, 34 },
	ds_crate_army_1 = { 50, 28 },
	ds_crate_army_2 = { 48, 30 },
}

-- Restes des portes cassées des missions (tools/generate_broken_doors.py, scripts/broken_doors.lua).
world_art.DOORS = 'textures/world/ds_doors'

-- Le métro de SOURDINE (tools/generate_metro_art.py, tools/map_sourdine/metro.py) : ses images et
-- les boîtes de ses obstacles, que la brique lit ici pour poser la même collision.
world_art.METRO = 'textures/world/ds_metro'
world_art.METRO_BOXES = {
	['ds_metro_turnstile_1'] = { 30, 12 },
	['ds_metro_turnstile_2'] = { 30, 30 },
	['ds_metro_map'] = { 48, 22 },
	['ds_metro_barricade'] = { 62, 22 },
	['ds_metro_car_roof'] = { 92, 316 },
}

-- Mobilier d'horreur des bâtiments, cachettes et traces (tools/generate_horror_assets.py,
-- tools/map_sourdine/horreur.py). Les images sans boîte sont à plat : on marche dessus.
world_art.HORROR = 'textures/world/ds_horror'
world_art.HORROR_BOXES = {
	['ds_h_counter'] = { 92, 28 },
	['ds_h_shelf_full'] = { 92, 24 },
	['ds_h_shelf_looted'] = { 92, 24 },
	['ds_h_shelf_down'] = { 96, 34 },
	['ds_h_tobacco_rack'] = { 60, 18 },
	['ds_h_shop_window'] = { 92, 10 },
	['ds_h_church_door'] = { 92, 18 },
	['ds_h_table_dinner'] = { 56, 34 },
	['ds_h_wardrobe'] = { 48, 24 },
	['ds_h_wardrobe_ajar'] = { 48, 24 },
	['ds_h_bed'] = { 42, 68 },
	['ds_h_bed_barricade'] = { 84, 44 },
	['ds_h_bathtub_curtain'] = { 40, 70 },
	['ds_h_tv'] = { 34, 20 },
	['ds_h_school_desk'] = { 30, 18 },
	['ds_h_school_desk_down'] = { 30, 18 },
	['ds_h_blackboard'] = { 124, 8 },
	['ds_h_pew'] = { 108, 20 },
	['ds_h_altar'] = { 88, 30 },
	['ds_h_hospital_bed'] = { 36, 70 },
	['ds_h_sheeted_bed'] = { 36, 70 },
	['ds_h_gurney'] = { 26, 62 },
	['ds_h_screen'] = { 78, 8 },
	['ds_h_iv_stand'] = { 12, 12 },
	['ds_h_morgue'] = { 124, 34 },
	['ds_h_bunk'] = { 42, 72 },
	['ds_h_gun_rack'] = { 92, 20 },
	['ds_h_radio_desk'] = { 64, 26 },
	['ds_h_bodybags'] = { 82, 54 },
	['ds_h_tarp_stack'] = { 58, 42 },
	['ds_h_cardboard'] = { 50, 40 },
	['ds_h_dumpster'] = { 72, 40 },
	['ds_h_body_pile_1'] = { 60, 44 },
	['ds_h_body_pile_2'] = { 50, 36 },
}

--- Chemins essayés, dans l'ordre. world_art.load tourne pendant main.lua : le dossier courant
-- est alors files/ du mod (engine/extrafilesystem.lua:150, setCurrentDirectory) et les mods du
-- Workshop y lisent leurs planches par un chemin relatif (« textures/... »). Le chemin
-- « mods/... » seul laissait toute la planche absente (carrés rouges sur ANTIDOTE).
-- Lève une erreur, avec chaque essai, si l'image témoin reste inconnue.
local function parseSheet(directory, sheet, probe)
	if quadLoader.allQuads[probe] then return end
	local resolved = asset_paths.resolve(directory, sheet)
	local failures = {}
	for _, path in ipairs({ sheet, resolved, 'intravenous/' .. resolved }) do
		local parsed, reason = pcall(spritesheetParser.parse, spritesheetParser, path)
		if parsed and quadLoader.allQuads[probe] then return end
		failures[#failures + 1] = path .. ' : ' .. tostring(reason)
	end
	error(table.concat(failures, ' | '), 0)
end

-- Peinture ratée : les vrais cadres vides, remis en place avant de réessayer.
local unpainted

--- Peint les soldats morts. En cas de panne, leurs noms désignent le corps du jeu : une
-- sauvegarde qui les porte reste lisible, jamais de carré « image manquante ».
local function loadSoldiers(directory)
	local painter = require('scripts/zombie_painter')
	local frames, quads = painter.corpseFrames(), quadLoader and quadLoader.allQuads
	if not quads then return end
	if unpainted then
		for _, frame in ipairs(frames) do quads[frame.name] = unpainted[frame.name] end
	end
	local ok, err = pcall(function()
		parseSheet(directory, world_art.SOLDIERS, frames[1].name)
		painter.paintCorpses(love, quads)
	end)
	if ok then unpainted = nil return end
	log.write('[decor] soldats morts non peints, corps du jeu gardes : ' .. tostring(err))
	unpainted = {}
	for _, frame in ipairs(frames) do
		local pose = frame.name:match('_death_.+$')
		unpainted[frame.name] = quads[frame.name]
		quads[frame.name] = quads['merc' .. pose] or quads['player' .. pose]
	end
end

--- Habille en soldats les morts en tenue de mercenaire de la carte chargée. Sans la
-- planche peinte, rien ne change. Les dimensions sont les mêmes : rien ne bouge.
-- @return nombre de corps habillés
function world_art.dressSoldiers(world)
	-- pendant main.lua, les images du jeu peuvent être hors d'atteinte : second essai ici
	if unpainted then loadSoldiers(world_art.directory) end
	local first = quadLoader and quadLoader.allQuads['ds_soldier_green_death_1_15']
	if not (first and first.dsPainted) then return 0 end
	local count = 0
	for _, object in ipairs(world and world.objects or {}) do
		local kind, pose = tostring(object.quad):match('^(%a+)(_death_%d+_%d+)$')
		if object.class == 'map_decor' and SOLDIER_BODIES[kind] then
			-- deux treillis, toujours le même pour un corps donné
			local x, y = object:getCenter()
			local camo = (math.floor(x / 16) + math.floor(y / 16)) % 2 == 0 and 'green' or 'brown'
			local ok, err = pcall(object.setQuad, object, 'ds_soldier_' .. camo .. pose, true)
			if ok then count = count + 1
			else log.write('[decor] corps non habille : ' .. tostring(err)) end
		end
	end
	return count
end

--- Fait connaître la planche au jeu, une seule fois. Une panne est notée, jamais fatale.
-- @param directory dossier du mod (maps:getData(id).modDirectory)
-- @return vrai si les images sont prêtes
function world_art.load(directory)
	world_art.directory = directory or world_art.directory
	local ok, err = pcall(function()
		parseSheet(world_art.directory, world_art.SHEET, 'ds_tank')
		local sizes = objects.registeredByID.map_obstacle.sizeOverride
		for quad, box in pairs(world_art.BOXES) do sizes[quad] = box end
	end)
	if not ok then log.write('[decor] ERREUR planche ds_world : ' .. tostring(err)) end
	local metro, fault = pcall(function()
		parseSheet(world_art.directory, world_art.METRO, 'ds_metro_car')
		local sizes = objects.registeredByID.map_obstacle.sizeOverride
		for quad, box in pairs(world_art.METRO_BOXES) do sizes[quad] = box end
	end)
	if not metro then log.write('[decor] ERREUR planche ds_metro : ' .. tostring(fault)) end
	local dread, flaw = pcall(function()
		parseSheet(world_art.directory, world_art.HORROR, 'ds_h_counter')
		local sizes = objects.registeredByID.map_obstacle.sizeOverride
		for quad, box in pairs(world_art.HORROR_BOXES) do sizes[quad] = box end
	end)
	if not dread then log.write('[decor] ERREUR planche ds_horror : ' .. tostring(flaw)) end
	-- les corps de ce décor : les zombies du mod, peints chez le joueur puis posés dans l'atlas
	if dread then
		local dead, lack = pcall(function()
			require('scripts/horror_bodies').paint(love, quadLoader.allQuads, function(file)
				local resolved = asset_paths.resolve(world_art.directory, file)
				return { file, resolved, 'intravenous/' .. resolved }
			end)
		end)
		if not dead then log.write('[decor] corps du decor d\'horreur non peints : ' .. tostring(lack)) end
	end
	-- portraits du mode zombie : leurs calques aussi se lisent pendant main.lua
	local faces, why = pcall(function() require('scripts/survivor_portraits').preload(world_art.directory) end)
	if not faces then log.write('[decor] portraits : ' .. tostring(why)) end
	-- Absentes, les portes dessinent des planches unies : rien d'autre n'en dépend.
	local found, why = pcall(parseSheet, world_art.directory, world_art.PLANKS, 'ds_plank_1')
	if not found then log.write('[decor] ERREUR planche ds_planks : ' .. tostring(why)) end
	local armed, reason = pcall(parseSheet, world_art.directory, world_art.TURRETS, 'ds_turret_bench')
	if not armed then log.write('[decor] ERREUR planche ds_turrets : ' .. tostring(reason)) end
	local worn, cause = pcall(parseSheet, world_art.directory, world_art.DECAY, 'ds_tuft_1')
	if not worn then log.write('[decor] ERREUR planche ds_decay : ' .. tostring(cause)) end
	local torn, detail = pcall(parseSheet, world_art.directory, world_art.DOORS, 'ds_door_wood_leaf')
	if not torn then log.write('[decor] ERREUR planche ds_doors : ' .. tostring(detail)) end
	loadSoldiers(world_art.directory)
	return ok
end

--- Filet de sécurité, à chaque carte chargée : note les objets posés sans leur image (planche
-- absente, ou sauvegarde écrite pendant qu'elle manquait : le jeu y a remplacé le nom) et
-- retente la lecture pour les chargements suivants. Rien n'est retiré : un obstacle garderait
-- sa collision, un butin serait perdu.
-- @return nombre d'objets sans image
function world_art.audit(world)
	local count, ids = 0, {}
	for _, object in ipairs(world and world.objects or {}) do
		if object.quad == 'missing_object_quad' then
			count = count + 1
			if #ids < 8 then ids[#ids + 1] = tostring(object.id) end
		end
	end
	if count > 0 then
		log.write('[decor] ERREUR : ' .. count .. ' objets sans image (' .. table.concat(ids, ', ') .. ')')
		world_art.load()
	end
	return count
end

return world_art
