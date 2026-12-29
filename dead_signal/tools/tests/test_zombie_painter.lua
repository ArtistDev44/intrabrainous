-- Zombies peints en mémoire : mise en page, dessin, branchement dans le jeu et replis.
-- Les vrais pixels du jeu sont comparés dans ds_test_zombie_sprites.py ; ici la planche
-- du jeu est imitée, donc rien d'extrait du jeu n'est nécessaire.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local painter = require('scripts/zombie_painter')
local pixels = require('scripts/pixels')
local zt = require('scripts/zombie_types')

local CATEGORIES = painter.CATEGORIES
local frames = painter.frames()

--- Image imitée : tronc, manches sur les côtés, chemise puis reflet de crâne au centre.
local PANTS, JACKET = pixels.pack(44, 66, 103, 255), pixels.pack(155, 71, 79, 255)
local SHIRT, SCALP = pixels.pack(38, 113, 109, 255), pixels.pack(217, 184, 136, 255)
local function fakePiece(w, h)
	local cells = {}
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local gap = math.max(math.abs(x - math.floor(w / 2)), math.abs(y - math.floor(h / 2)))
			cells[#cells + 1] = gap <= 1 and SCALP or gap <= 3 and SHIRT
				or (x < 3 or x >= w - 3) and JACKET or PANTS
		end
	end
	return pixels.join(cells, #cells)
end

--- Jeu imité, tel que zombie_types.registerSprites le voit. `order` retient les appels.
local function fixture()
	local f = { order = {}, writes = {}, sheets = 0, released = 0, quads = {} }
	local function note(text) f.order[#f.order + 1] = text end
	for i, frame in ipairs(frames) do
		if frame.pose then break end -- les poses sont composées, pas lues
		f.quads[frame.source] = { x = tostring(i * 3), y = '7', w = frame.w, h = frame.h, imgW = 4096, imgH = 4096 }
	end
	local function imageData(w, h, bytes)
		return { getWidth = function() return w end, getHeight = function() return h end,
			getString = function(self) return self.bytes end, bytes = bytes,
			paste = function(self, _, _, _, _, _, pw, ph) self.bytes = fakePiece(pw, ph) end,
			release = function() f.released = f.released + 1 end }
	end
	f.love = { timer = { getTime = function() return 0 end }, image = { newImageData = function(a, h, format, bytes)
		if type(a) == 'number' then
			if bytes then note('memoire') end
			return imageData(a, h, bytes)
		end
		T.assertEqual(a, 'textures/spritesheets/bs_actor_animations.png')
		f.sheets = f.sheets + 1
		return imageData(4096, 4096)
	end } }
	f.parser = { parse = function(_, base)
		local variant = base:match('([^/]+)$')
		note('parse ' .. variant)
		local texture = { replacePixels = function(_, sheet, slice, mipmap, x, y)
			note('remplit ' .. variant)
			f.writes[variant] = { bytes = sheet:getString(), w = sheet:getWidth(), h = sheet:getHeight(),
				at = table.concat({ slice, mipmap, x, y }, ',') }
		end }
		for _, frame in ipairs(frames) do
			local name = variant .. '_' .. frame.name
			f.quads[name] = f.quads[name] or { quad = {}, texture = texture,
				x = tostring(frame.x), y = tostring(frame.y), w = frame.w, h = frame.h }
		end
	end }
	f.render = { registerActorSpritesheet = function(_, path) note('planche ' .. path:match('([^/]+)%.png$')) end }
	f.loader = { allQuads = f.quads, getQuadStructure = function(self, name) return self.allQuads[name] end }
	f.animations = { { 'idle' } }
	f.actor = { goonAnimations = f.animations, goonVariationsMap = {}, torsoLegVar = {} }
	f.actor.registerGoonVariation = function(variant)
		note('variation ' .. variant)
		f.actor.goonVariationsMap[variant] = {}
	end
	f.registered = { animationImages = { idle = { baseSpriteName = 'player_unarmed_idle_', { frameIndex = 1 },
		{ frameIndex = 2 } } } }
	return f
end

--- registerSprites sur ce jeu imité ; tout est remis en place ensuite.
local function register(f)
	local names = { love = f.love, spritesheetParser = f.parser, render = f.render, quadLoader = f.loader,
		actor = f.actor, registered = f.registered }
	local saved = {}
	for _, name in ipairs({ 'love', 'spritesheetParser', 'render', 'quadLoader', 'actor', 'registered' }) do
		saved[name], _G[name] = _G[name], names[name]
	end
	local oldStatus, oldFlag = zt.spriteStatus, zt.spritesRegistered
	zt.spriteStatus = {}
	local ok, result = pcall(zt.registerSprites)
	f.status, f.all = zt.spriteStatus, zt.spritesRegistered
	zt.spriteStatus, zt.spritesRegistered = oldStatus, oldFlag
	for name in pairs(names) do _G[name] = nil end
	for name, value in pairs(saved) do _G[name] = value end
	if not ok then error(result) end
	return result
end

local function count(f, prefix)
	local n = 0
	for _, entry in ipairs(f.order) do if entry:sub(1, #prefix) == prefix then n = n + 1 end end
	return n
end

--- Rien n'est enregistré, rien ne plante, la liste du jeu est rendue.
local function assertFallback(f)
	T.assertFalse(register(f))
	for _, category in ipairs(CATEGORIES) do T.assertFalse(f.status[category], category) end
	T.assertFalse(f.all)
	T.assertEqual(count(f, 'variation'), 0, 'aucune variation enregistrée')
	T.assertEqual(f.actor.goonAnimations, f.animations)
end

T.test('mise en page : 478 images et poses, identique aux six fichiers .txt livrés', function()
	T.assertEqual(#frames, 478)
	T.assertEqual(frames.w .. 'x' .. frames.h, '510x1318')
	for _, category in ipairs(CATEGORIES) do
		local file = assert(io.open('../../files/textures/zombies/ds_zombie_' .. category .. '.txt', 'r'))
		local index = 0
		for line in file:lines() do
			index = index + 1
			local frame = frames[index]
			T.assertEqual(line, ('ds_zombie_%s_%s = %d %d %d %d'):format(category, frame.name,
				frame.x, frame.y, frame.w, frame.h))
		end
		file:close()
		T.assertEqual(index, 478)
	end
end)

T.test('dessin : déterministe, transparence 0 ou 255, six planches différentes', function()
	local sources = painter.prepare(function(frame)
		return { w = frame.w, h = frame.h, bytes = fakePiece(frame.w, frame.h) }
	end)
	T.assertEqual(next(sources.unknown), nil, 'couleurs toutes connues')
	local seen = {}
	for _, category in ipairs(CATEGORIES) do
		local bytes = painter.paint(sources, category)
		T.assertEqual(#bytes, 510 * 1318 * 4)
		T.assertTrue(bytes == painter.paint(sources, category), category .. ' : deux fois la même planche')
		T.assertFalse(seen[bytes], category)
		seen[bytes] = true
		for i = 4, #bytes, 4 do
			local alpha = bytes:byte(i)
			if alpha ~= 0 and alpha ~= 255 then T.fail('alpha ' .. alpha) end
		end
	end
end)

T.test('dessin : une couleur inconnue est devinée et signalée, sans erreur', function()
	local sources = painter.prepare(function(frame)
		return { w = frame.w, h = frame.h, bytes = (fakePiece(frame.w, frame.h):gsub('\44\66\103', '\20\200\30')) }
	end)
	T.assertEqual(sources.unknown[(20 * 256 + 200) * 256 + 30] ~= nil, true)
	T.assertEqual(#painter.paint(sources, 'tank'), 510 * 1318 * 4)
end)

T.test('chaque classe : peinte en mémoire, chargée, remplie d\'un coup, puis enregistrée', function()
	local f = fixture()
	T.assertTrue(register(f))
	T.assertTrue(f.all)
	T.assertEqual(f.sheets, 1, 'la planche du jeu n\'est lue qu\'une fois')
	T.assertEqual(f.released, 1, 'et rendue aussitôt')
	for i, category in ipairs(CATEGORIES) do
		local variant, first = 'ds_zombie_' .. category, (i - 1) * 5
		T.assertTrue(f.status[category])
		T.assertEqual(table.concat(f.order, ' | ', first + 1, first + 5), table.concat({ 'memoire',
			'parse ' .. variant, 'planche ' .. variant, 'remplit ' .. variant, 'variation ' .. variant }, ' | '))
		local write = f.writes[variant]
		T.assertEqual(write.w .. 'x' .. write.h .. ' ' .. write.at, '510x1318 1,1,0,0')
		T.assertTrue(write.bytes:find('\255', 1, true) ~= nil, 'planche peinte')
	end
end)

T.test('partie relancée : rien n\'est relu ni repeint', function()
	local f = fixture()
	register(f)
	local memory, writes = count(f, 'memoire'), count(f, 'remplit')
	f.actor.goonVariationsMap = {}
	T.assertTrue(register(f))
	T.assertEqual(f.sheets, 1)
	T.assertEqual(count(f, 'memoire'), memory)
	T.assertEqual(count(f, 'remplit'), writes)
	T.assertTrue(f.status.tank)
end)

T.test('repli : planche du jeu absente', function()
	local f = fixture()
	local original = f.love.image.newImageData
	local tries = 0
	f.love.image.newImageData = function(a, ...)
		if type(a) == 'string' then tries = tries + 1 error('Could not open file ' .. a) end
		return original(a, ...)
	end
	assertFallback(f)
	T.assertEqual(tries, 1, 'un seul essai pour les six classes')
	T.assertEqual(count(f, 'parse'), 0, 'rien n\'est chargé avant une peinture réussie')
end)

T.test('repli : image du jeu absente ou d\'une autre taille', function()
	local f = fixture()
	f.quads.bandit1_picked_up_2 = nil
	assertFallback(f)
	T.assertEqual(f.sheets, 0, 'vu avant d\'ouvrir la planche')
	f = fixture()
	f.quads.player_unarmed_run_3.h = 25
	assertFallback(f)
	T.assertEqual(count(f, 'parse'), 0)
end)

T.test('repli : planche d\'une autre taille que la texture, ou tête introuvable', function()
	local f = fixture()
	for _, quad in pairs(f.quads) do quad.imgW = 2048 end
	assertFallback(f)
	T.assertEqual(f.released, 1, 'planche rendue malgré l\'erreur')
	f = fixture()
	local original = fakePiece
	fakePiece = function(w, h) return PANTS:rep(w * h) end
	local ok, err = pcall(assertFallback, f)
	fakePiece = original
	T.assertTrue(ok, tostring(err))
	T.assertEqual(f.released, 1)
end)

T.test('repli : image source vide, jamais un zombie invisible', function()
	local f = fixture()
	local original = fakePiece
	fakePiece = function(w, h)
		if w == 15 and h == 27 then return pixels.pack(0, 0, 0, 0):rep(w * h) end -- legs_walk_4
		return original(w, h)
	end
	local ok, err = pcall(assertFallback, f)
	fakePiece = original
	T.assertTrue(ok, tostring(err))
end)

T.test('repli : replacePixels absent ou en échec', function()
	for _, broken in ipairs({ false, function() error('Pixel formats must match.') end }) do
		local f = fixture()
		local parse = f.parser.parse
		f.parser.parse = function(self, base)
			parse(self, base)
			f.quads[base:match('([^/]+)$') .. '_unarmed_idle_1'].texture.replacePixels = broken or nil
		end
		assertFallback(f)
	end
end)

T.test('repli : mise en page chargée différente, ou octets non repris par la mémoire', function()
	local f = fixture()
	f.quads.ds_zombie_normal_legs_walk_2 = { quad = {}, x = '1', y = '1', w = 15, h = 19 }
	T.assertFalse(register(f))
	T.assertFalse(f.status.normal)
	T.assertTrue(f.status.tank, 'les autres classes ne sont pas touchées')
	T.assertEqual(f.writes.ds_zombie_normal, nil)
	f = fixture()
	local original = f.love.image.newImageData
	f.love.image.newImageData = function(a, h, format, bytes)
		return original(a, h, format, bytes and ('\0'):rep(#bytes))
	end
	assertFallback(f)
end)

T.test('repli : love ou allQuads absent, aucune erreur', function()
	for _, break_ in ipairs({ function(f) f.love = nil end, function(f) f.love.image = nil end,
		function(f) f.loader.allQuads = nil end }) do
		local f = fixture()
		break_(f)
		assertFallback(f)
		T.assertEqual(#f.order, 0)
	end
end)

T.test('repli : le zombie reçoit la teinte, pas la variation vide', function()
	local oldStatus, oldSkin = zt.spriteStatus, zt.skinID
	zt.spriteStatus, zt.skinID = { normal = false }, { normal = 6 }
	local skin, variant
	local ok = zt.applyVisual({ setSkinColor = function(_, id) skin = id end,
		setAnimVariant = function(_, name) variant = name end }, 'normal')
	zt.spriteStatus, zt.skinID = oldStatus, oldSkin
	T.assertTrue(ok)
	T.assertEqual(skin, 6)
	T.assertEqual(variant, nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
