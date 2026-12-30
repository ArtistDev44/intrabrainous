-- DEAD SIGNAL — tenue apocalyptique du personnage joueur.
--
-- Le jeu dessine Sean avec les images `sean_*` (jambes : `player_sb2_*`) et Steve
-- jouable avec `player_*` (`plyhair_*` tête nue, pendant les prologues). Le type peut venir
-- d'une autre campagne (IV1 Remaster : `steve_iv1`) : c'est la variante d'images du type qui
-- désigne le porteur. On relit ces images dans les fichiers du jeu, on les habille
-- (scripts/player_outfit_painter.lua : survivant à sac à dos et couverture roulée)
-- et on les repose dans la texture DÉJÀ chargée, aux mêmes coordonnées : armes,
-- animations et ancrages suivent sans aucun enregistrement. Le mod ne livre aucune de
-- ces images, rien n'est écrit sur le disque et restore() remet les pixels du jeu.
--
-- Les armes ajoutées par d'autres mods (katana) apportent leur propre planche `sean_*` /
-- `player_*`, hors des fichiers du jeu : ses pixels sont relus dans la texture elle-même
-- (dessin dans un canvas), gardés en mémoire, et reposés tels quels par restore().
--
-- API moteur (désassemblage) : quadLoader.allQuads[nom] = { texture, x, y, w, h, … }
-- (engine/quad_loader.lua:37) ; LÖVE 11 : Image:replacePixels(data, 1, 1, x, y).
local player_outfit = {}

local log = require('scripts/log')
local painter = require('scripts/player_outfit_painter')
local blade_notch = require('scripts/blade_notch')
local pixels = require('scripts/pixels')

-- Une image de repère par planche du jeu : elle dit quelle texture vient d'où. Un nom
-- d'image n'existe que dans une seule planche.
local LANDMARKS = {
	bs_actor_animations = 'player_870_walk_1',
	bs_actor_animations_iv2goons = 'sean_870_walk_1',
	bs_actor_animations_iv2cutsnpcs = 'player_gesture_regular_1_1',
}
-- type de joueur du jeu (playerActor.playerTypesByID) -> image qui prouve qu'il est habillé
local WITNESS = { sean = 'sean_870_walk_1', steve = 'player_870_walk_1' }

-- Un personnage tient dans une petite image ; au-delà, ce n'en est pas un.
local ACTOR_SIZE = 64
-- variante d'images du type de joueur (playerTypesByID[...].animVar) -> porteur
local VARIANTS = { sean = 'sean', player = 'steve' }

local state = { applied = nil, texture = nil, failed = {} }
-- Pixels d'origine des planches d'autres mods : texture -> { nom -> morceau }.
local originals = setmetatable({}, { __mode = 'k' })
-- Images du katana déjà habillées, à ébrécher : { texture, frame, piece, bytes, stage }.
local blades = {}
local PER_FRAME = 3 -- images de la lame reposées à chaque image du jeu

local function deps() return player_outfit._deps or {} end
local function loveAPI() return deps().love or love end
local function quads()
	local loader = deps().quadLoader or quadLoader
	return loader and loader.allQuads
end

local function dlog(msg) log.write('[DS] tenue joueur : ' .. tostring(msg)) end

--- Personnage dessiné par cette image du jeu : 'sean', 'steve' ou nil. Pure, testable.
function player_outfit.wearer(name)
	if type(name) ~= 'string' then return nil end
	if name:sub(1, 5) == 'sean_' or name:sub(1, 11) == 'player_sb2_' then return 'sean' end
	if name:sub(1, 7) == 'player_' or name:sub(1, 8) == 'plyhair_' then return 'steve' end
	return nil
end

--- Images de Steve que le jeu montre aussi à Sean, faute d'image `sean_*` (arrachées
-- d'aveux, gestes à mains nues) : habillées avec lui. Les jambes de Sean sont à part.
local function borrowed(name, all)
	return name:sub(1, 7) == 'player_' and player_outfit.wearer(name) == 'steve'
		and not name:find('legs', 1, true) and all['sean_' .. name:sub(8)] == nil
end

--- Images chargées du personnage, rangées par planche : planche -> { { nom, quad }… }.
local function framesOf(kind)
	local all, sheetOf, list = quads(), {}, {}
	for sheet, name in pairs(LANDMARKS) do
		local quad = all[name]
		if quad and quad.texture then sheetOf[quad.texture] = sheet end
	end
	for name, quad in pairs(all) do
		if (player_outfit.wearer(name) == kind or (kind == 'sean' and type(name) == 'string'
			and borrowed(name, all))) and type(quad) == 'table' and quad.texture then
			local sheet = sheetOf[quad.texture]
			local x, y, w, h = tonumber(quad.x), tonumber(quad.y), tonumber(quad.w), tonumber(quad.h)
			if sheet and x and y and w and h and w > 0 and h > 0 then
				list[sheet] = list[sheet] or {}
				table.insert(list[sheet], { name = name, texture = quad.texture, x = x, y = y, w = w, h = h })
			end
		end
	end
	return list
end

--- Images du personnage venant de planches qui ne sont pas celles du jeu :
-- texture -> { { nom, quad }… }.
local function modFramesOf(kind)
	local all, game, list = quads(), {}, {}
	for _, name in pairs(LANDMARKS) do
		local quad = all[name]
		if quad and quad.texture then game[quad.texture] = true end
	end
	for name, quad in pairs(all) do
		if player_outfit.wearer(name) == kind and type(quad) == 'table' and quad.texture
			and not game[quad.texture] then
			local x, y, w, h = tonumber(quad.x), tonumber(quad.y), tonumber(quad.w), tonumber(quad.h)
			if x and y and w and h and w > 0 and h > 0 and w <= ACTOR_SIZE and h <= ACTOR_SIZE then
				list[quad.texture] = list[quad.texture] or {}
				table.insert(list[quad.texture], { name = name, x = x, y = y, w = w, h = h })
			end
		end
	end
	return list
end

--- Pixels d'une texture déjà chargée, copiés à l'identique par un canvas.
local function textureSheet(api, texture)
	local g = api.graphics
	local canvas = g.newCanvas(texture:getWidth(), texture:getHeight(), { dpiscale = 1 })
	g.push('all')
	local ok, err = pcall(function()
		g.setCanvas(canvas)
		g.origin()
		g.setScissor()
		g.setShader()
		g.clear(0, 0, 0, 0)
		g.setBlendMode('replace', 'premultiplied')
		-- Blanc dans les deux échelles de couleurs (0-1, ou 0-255 comme le jeu).
		g.setColor(255, 255, 255, 255)
		g.draw(texture, 0, 0)
	end)
	g.pop()
	if not ok then error(err, 0) end
	local sheet = { data = canvas:newImageData(), buffers = {} }
	if canvas.release then canvas:release() end
	return sheet
end

local function put(api, texture, frame, bytes, last)
	local data = pixels.toData(api, frame.w, frame.h, bytes)
	texture:replacePixels(data, 1, 1, frame.x, frame.y, last)
	if data.release then data:release() end
end

--- Même chose que rewrite() pour les planches d'autres mods. Une planche illisible est
-- laissée telle quelle : le reste du personnage garde sa tenue.
local function rewriteModSheets(kind, redraw)
	local api, done = loveAPI(), 0
	for texture, frames in pairs(modFramesOf(kind)) do
		local sheet
		local ok, err = pcall(function()
			local saved = originals[texture] or {}
			originals[texture] = saved
			for i, frame in ipairs(frames) do
				local piece = saved[frame.name]
				if not piece then
					sheet = sheet or textureSheet(api, texture)
					piece = pixels.crop(api, sheet, frame.x, frame.y, frame.w, frame.h)
					saved[frame.name] = piece
				end
				put(api, texture, frame, redraw(piece, frame.name, texture, frame), i == #frames)
				done = done + 1
			end
		end)
		if sheet then pixels.close(sheet) end
		if not ok then dlog('planche d\'un autre mod laissée telle quelle : ' .. tostring(err)) end
	end
	return done
end

--- Repose chaque image du personnage, passée par `redraw(morceau, nom)` -> octets.
local function rewrite(kind, redraw)
	local api, done = loveAPI(), 0
	for sheetName, frames in pairs(framesOf(kind)) do
		local sheet = pixels.gameSheet(api, sheetName)
		local ok, err = pcall(function()
			local texture = frames[1].texture
			if texture.getWidth and sheet.data.getWidth
				and texture:getWidth() ~= sheet.data:getWidth() then
				error('planche ' .. sheetName .. ' d\'une autre taille que la texture', 0)
			end
			for i, frame in ipairs(frames) do
				local piece = pixels.crop(api, sheet, frame.x, frame.y, frame.w, frame.h)
				-- Un seul recalcul des mipmaps par planche, à la dernière image.
				put(api, frame.texture, frame, redraw(piece, frame.name), i == #frames)
				done = done + 1
			end
		end)
		pixels.close(sheet)
		if not ok then error(err, 0) end
	end
	return done
end

--- Habille le type de joueur donné ('sean' | 'steve').
local function apply(kind)
	-- une image empruntée à Steve se peint avec ses couleurs à lui
	blades = {}
	local function dress(piece, name, texture, frame)
		local bytes = painter.paint(piece, player_outfit.wearer(name), name)
		if not (texture and name:find('_katana_', 1, true)) then return bytes end
		local stage = state.edge or 0
		blades[#blades + 1] = { texture = texture, frame = frame, piece = piece, bytes = bytes, stage = stage }
		return blade_notch.apply(piece, bytes, stage)
	end
	local done = rewrite(kind, dress)
	done = done + rewriteModSheets(kind, dress)
	dlog(kind .. ' habillé, ' .. done .. ' images')
	return done > 0
end

--- Remet les images du jeu, relues dans ses propres fichiers.
local function restore(kind)
	blades = {}
	local function original(piece) return piece.bytes end
	local done = rewrite(kind, original)
	done = done + rewriteModSheets(kind, original)
	dlog(kind .. ' : apparence du jeu rendue, ' .. done .. ' images')
end

--- Type du joueur courant, ou nil.
function player_outfit.currentType()
	local ok, kind = pcall(function()
		local getter = deps().getPlayerActor or getPlayerActor
		local player = getter and getter()
		if not player then return nil end
		local data = player.playerTypeData
		local variant = type(data) == 'table' and data.animVar
		return VARIANTS[variant] or player.playerType
	end)
	return ok and WITNESS[kind] and kind or nil
end

local function textureOf(kind)
	local all = quads()
	local quad = all and all[WITNESS[kind]]
	return quad and quad.texture
end

--- Aligne l'apparence sur le type voulu (nil = apparence du jeu). Sans effet si
-- rien n'a changé : peut être appelée souvent, y compris à chaque mort du joueur.
function player_outfit.sync(wanted)
	if wanted ~= nil and (not WITNESS[wanted] or state.failed[wanted]) then wanted = nil end
	if state.applied and textureOf(state.applied) ~= state.texture then
		state.applied = nil -- planche rechargée par le jeu : nos pixels n'y sont plus
	end
	if wanted == state.applied then return state.applied end
	if state.applied then
		local ok, err = pcall(restore, state.applied)
		if not ok then dlog('ÉCHEC restauration : ' .. tostring(err)) end
		state.applied = nil
	end
	if wanted then
		local ok, err = pcall(apply, wanted)
		if ok and err then
			state.applied, state.texture = wanted, textureOf(wanted)
		else
			state.failed[wanted] = true -- pas de nouvel essai à chaque frame
			dlog('ÉCHEC ' .. wanted .. ' : ' .. tostring(err))
			-- Arrêtée en route, la peinture laisserait un personnage à moitié habillé.
			if not ok then pcall(restore, wanted) end
		end
	end
	return state.applied
end

function player_outfit.applied() return state.applied end

--- L'usure de la lame tenue par Sean (katana.stage, 0 à 3) : ses images sont reposées quelques-unes
-- à la fois, sans à-coup. Sans tenue posée, rien.
function player_outfit.setEdge(stage)
	state.edge = stage
	if not state.applied then return end
	local todo = {}
	for _, b in ipairs(blades) do
		if b.stage ~= stage and #todo < PER_FRAME then todo[#todo + 1] = b end
	end
	for i, b in ipairs(todo) do
		b.stage = stage
		local ok, err = pcall(put, loveAPI(), b.texture, b.frame, blade_notch.apply(b.piece, b.bytes, stage), i == #todo)
		if not ok then
			blades = {}
			dlog('lame ébréchée : ' .. tostring(err))
			return
		end
	end
end

--- À appeler quand le jeu a rechargé ses textures (résolution changée) : l'objet
-- Image reste le même mais retrouve les pixels du fichier, donc plus rien à rendre.
function player_outfit.forget() state.applied, state.texture, blades = nil, nil, {} end

function player_outfit._reset() state.applied, state.texture, state.failed, state.edge, blades = nil, nil, {}, nil, {} end

return player_outfit
