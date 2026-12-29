-- DEAD SIGNAL — planches de zombies remplies à travers le VRAI chargeur du jeu.
--
-- Réels ici (bytecode extrait) : cache d'images (engine/filecache.lua), quadLoader,
-- spritesheetParser, render:registerActorSpritesheet, les .txt du jeu et du mod.
-- Imités : LÖVE (images sans pixels, planche du jeu remplacée par un motif) et l'acteur.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'engine/quad_loader.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()
_G.print = function() end

-- Chemin vu par le jeu -> fichier : planches du jeu extraites, ou dossier files/ du mod.
local MOD = 'mods/dead_signal/files/'
local function open(path)
	local file = path:sub(1, #MOD) == MOD and '../../files/' .. path:sub(#MOD + 1) or ROOT .. path
	return assert(io.open(file, 'rb'), 'Could not open file ' .. path)
end
local function pngSize(path)
	local file = open(path)
	local head = file:read(24)
	file:close()
	local function int(i)
		local a, b, c, d = head:byte(i, i + 3)
		return ((a * 256 + b) * 256 + c) * 256 + d
	end
	return int(17), int(21)
end

-- ---------------------------------------------------------------------------
-- LÖVE imité : une image connaît sa taille et ce qu'on y a versé
-- ---------------------------------------------------------------------------
local PANTS, JACKET, SHIRT, SCALP = '\44\66\103\255', '\155\71\79\255', '\38\113\109\255', '\217\184\136\255'
local function motif(w, h)
	local cells = {}
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local gap = math.max(math.abs(x - math.floor(w / 2)), math.abs(y - math.floor(h / 2)))
			cells[#cells + 1] = gap <= 1 and SCALP or gap <= 3 and SHIRT
				or (x < 3 or x >= w - 3) and JACKET or PANTS
		end
	end
	return table.concat(cells)
end
local images, crops = {}, {}
local function newImage(path)
	local w, h = pngSize(path)
	local image = { path = path, w = w, h = h }
	function image.getDimensions() return w, h end
	function image.setFilter() end
	function image.setWrap() end
	function image:replacePixels(data, slice, mipmap, x, y)
		assert(slice == 1 and mipmap == 1 and x == 0 and y == 0)
		assert(data:getWidth() == w and data:getHeight() == h, 'Invalid rectangle dimensions')
		self.bytes, self.fills = data:getString(), (self.fills or 0) + 1
	end
	images[#images + 1] = image
	return image
end
local function imageData(w, h, bytes)
	return { bytes = bytes, getWidth = function() return w end, getHeight = function() return h end,
		getString = function(self) return self.bytes end, release = function() end,
		paste = function(self, _, dx, dy, x, y, pw, ph)
			assert(type(x) == 'number' and type(y) == 'number' and dx == 0 and dy == 0)
			crops[#crops + 1] = ('%d %d %d %d'):format(x, y, pw, ph)
			self.bytes = motif(pw, ph)
		end }
end
_G.love = {
	audio = { newSource = function() end },
	graphics = { newImage = newImage, setDefaultFilter = function() end, newQuad = function() return {} end },
	system = { getProcessorCount = function() return 2 end },
	thread = { getChannel = function() return {} end, newThread = function() return { start = function() end } end },
	filesystem = { read = function(path)
		local file = open(path)
		local text = file:read('*a')
		file:close()
		return text
	end },
	timer = { getTime = function() return 0 end },
	image = { newImageData = function(a, h, _, bytes)
		if type(a) == 'number' then return imageData(a, h, bytes) end
		local w, h = pngSize(a)
		-- les planches du décor d'horreur sont lues en octets : vides ici
		return imageData(w, h, a:find('ds_horror', 1, true) and ('\0'):rep(w * h * 4) or nil)
	end },
}

-- ---------------------------------------------------------------------------
-- Moteur réel ; ce qui manque à render.lua est inerte
-- ---------------------------------------------------------------------------
_G.MAIN_THREAD = true
for _, name in ipairs({ 'filecache', 'quad_loader', 'spritesheet_parser' }) do
	assert(loadfile(ROOT .. 'engine/' .. name .. '.lua'))()
end
spritesheetParser.log = -1
local meta = {}
local function inert() return setmetatable({}, meta) end
function meta.__index(t, key)
	local value = inert()
	rawset(t, key, value)
	return value
end
function meta.__call() return inert() end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__unm' }) do meta[op] = function() return 0 end end
local env = setmetatable({ cache = cache, love = inert(), require = function() return inert() end,
	table = setmetatable({ print = function() end }, { __index = table }) }, { __index = function(t, key)
	local value = _G[key]
	if value == nil then value = inert() end
	rawset(t, key, value)
	return value
end })
setfenv(assert(loadfile(ROOT .. 'game/render.lua')), env)()
_G.render = env.render

local variations = {}
_G.registered = { animationImages = { idle = { baseSpriteName = 'player_unarmed_idle_', { frameIndex = 1 },
	{ frameIndex = 2 } } } }
_G.actor = { goonAnimations = { { 'idle' } }, goonVariationsMap = {}, torsoLegVar = {},
	registerGoonVariation = function(variant) variations[#variations + 1] = variant end }

local painter = require('scripts/zombie_painter')
local zt = require('scripts/zombie_types')
zt.setModDirectory('S:/steamapps/common/Intravenous 2/' .. MOD)

T.test('le vrai render est chargé', function()
	T.assertEqual(type(rawget(render, 'registerActorSpritesheet')), 'function')
	T.assertEqual(type(rawget(render, 'textureToActorSB')), 'table')
end)

T.test('avant la planche du jeu : repli, rien d\'enregistré', function()
	T.assertFalse(zt.registerSprites())
	T.assertEqual(#variations, 0)
end)

T.test('une texture remplie par allure, celles que le jeu dessinera', function()
	spritesheetParser:parse('textures/spritesheets/bs_actor_animations', nil, nil, 'linear', 'nearest')
	images = {}
	T.assertTrue(zt.registerSprites())
	local looks = {}
	for _, list in ipairs({ painter.VARIANTS, painter.BOSSES, painter.FUNGUS_SHEETS, { painter.ELDER } }) do
		for _, name in ipairs(list) do looks[#looks + 1] = name end
	end
	T.assertEqual(#variations, #looks)
	T.assertEqual(#images, #looks, 'une seule texture par allure')
	for _, category in ipairs(looks) do
		local path = MOD .. 'textures/zombies/ds_zombie_' .. category .. '.png'
		local texture = cache.getImage(path)
		T.assertEqual(texture.fills, 1, category)
		T.assertTrue(texture.bytes:find('\255', 1, true) ~= nil)
		-- render retrouve le lot de dessin par le numéro de CETTE texture
		T.assertTrue(render.textureToActorSB[cache.getImageID(texture)] ~= nil)
		for _, frame in ipairs(painter.frames()) do
			local quad = quadLoader:getQuadStructure('ds_zombie_' .. category .. '_' .. frame.name)
			T.assertEqual(quad.texture, texture, frame.name)
		end
	end
	T.assertEqual(#images, #looks, 'le jeu n\'en a pas rechargé une copie')
end)

T.test('images source lues aux places de la planche du jeu', function()
	T.assertEqual(#crops, 317)
	for i, frame in ipairs(painter.frames()) do
		if frame.pose then break end -- les poses sont composées, pas lues
		local quad = quadLoader:getQuadStructure(frame.source)
		T.assertEqual(crops[i], ('%d %d %d %d'):format(quad.x, quad.y, quad.w, quad.h), frame.source)
	end
end)

T.test('module rechargé pendant la même partie : les textures restent remplies', function()
	zt.spriteStatus = {}
	package.loaded['scripts/zombie_painter'], package.loaded['scripts/zombie_types'] = nil, nil
	local again = require('scripts/zombie_types')
	again.setModDirectory('S:/steamapps/common/Intravenous 2/' .. MOD)
	T.assertTrue(again.registerSprites())
	T.assertEqual(#crops, 317, 'la planche du jeu n\'est pas relue')
	T.assertEqual(cache.getImage(MOD .. 'textures/zombies/ds_zombie_tank.png').fills, 1)
end)

T.test('soldats morts : planche remplie et corps habillés, sans relire deux fois', function()
	local world_art = require('scripts/world_art')
	_G.objects = { registeredByID = { map_obstacle = { sizeOverride = {} } } }
	spritesheetParser:parse(MOD .. 'textures/world/ds_world', nil, nil, 'nearest', 'nearest')
	local before = #crops
	T.assertTrue(world_art.load('S:/steamapps/common/Intravenous 2/' .. MOD))
	T.assertEqual(#crops, before + 8, 'les images des zombies ne sont pas relues')
	local texture = cache.getImage(MOD .. 'textures/world/ds_soldiers.png')
	T.assertEqual(texture.fills, 1)
	for _, frame in ipairs(painter.corpseFrames()) do
		T.assertEqual(quadLoader:getQuadStructure(frame.name).texture, texture, frame.name)
	end
	local horror = cache.getImage(MOD .. 'textures/world/ds_horror.png')
	T.assertEqual(horror.fills, 1, 'corps du décor d\'horreur posés')
	T.assertEqual(quadLoader:getQuadStructure('ds_h_corpse').texture, horror)
	world_art.load('S:/steamapps/common/Intravenous 2/' .. MOD)
	T.assertEqual(texture.fills, 1)
	T.assertEqual(horror.fills, 1)
	local function body(class, quad)
		return { class = class, quad = quad, getCenter = function() return 100, 200 end,
			setQuad = function(self, name, keep) self.quad, self.keep = name, keep end }
	end
	local world = { objects = { body('map_decor', 'merc_death_3_8'), body('map_decor', 'ped2_death_3_8'),
		body('map_decor', 'bodyg_death_1_15'), body('ammo_pickup', 'merc_death_3_8') } }
	T.assertEqual(world_art.dressSoldiers(world), 2)
	T.assertTrue(world.objects[1].quad:find('^ds_soldier_%a+_death_3_8$') ~= nil)
	T.assertTrue(world.objects[1].keep, 'profondeur de la carte gardée')
	T.assertEqual(world.objects[2].quad, 'ped2_death_3_8')
	T.assertEqual(world.objects[4].quad, 'merc_death_3_8')
	T.assertEqual(world_art.dressSoldiers(world), 0)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
