-- Tenue du joueur : images du jeu lues chez le joueur, repeintes dans sa texture, puis
-- rendues à l'identique. Aucune image n'est livrée.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local outfit = require('scripts/player_outfit')
local painter = require('scripts/player_outfit_painter')
local pixels = require('scripts/pixels')

local SKIN, CLOTH, HAIR = '\180\118\089\255', '\055\061\084\255', '\085\051\051\255'

--- ImageData imitée : un seul motif répété par planche.
local function image(tag, w, h, bytes)
	local d = { tag = tag, bytes = bytes or ('\0'):rep((w or 1) * (h or 1) * 4) }
	function d.getWidth() return tag and 4096 or w end
	function d.getHeight() return h end
	function d.getString(self) return self.bytes end
	function d.paste(self, from, _, _, sx, sy, pw, ph)
		self.from = { from.tag, sx, sy }
		self.bytes = (CLOTH .. SKIN):rep(pw * ph):sub(1, pw * ph * 4)
	end
	return d
end

local function newTexture(f)
	return { getWidth = function() return 4096 end,
		replacePixels = function(_, data, slice, mip, x, y, reload)
			T.assertEqual(slice, 1)
			T.assertEqual(mip, 1)
			if reload then f.mipmaps = f.mipmaps + 1 end
			f.writes[x .. ',' .. y] = data.bytes
		end }
end

local function fixture()
	local f = { writes = {}, mipmaps = 0, loads = {}, open = 0, kind = 'sean' }
	f.main, f.goons = newTexture(f), newTexture(f)
	f.all = {
		player_870_walk_1 = { texture = f.main, x = 10, y = 5, w = 4, h = 2 },
		sean_870_walk_1 = { texture = f.goons, x = 20, y = 5, w = 4, h = 2 },
		sean_death_1_1 = { texture = f.goons, x = 30, y = 5, w = 6, h = 3 },
		player_sb2_legs_walk_1 = { texture = f.goons, x = 40, y = 5, w = 4, h = 2 },
		bandit1_legs_walk_1 = { texture = f.goons, x = 50, y = 5, w = 4, h = 2 },
		sean_autre_mod_1 = { texture = newTexture(f), x = 60, y = 5, w = 4, h = 2 },
	}
	outfit._reset()
	outfit._deps = {
		quadLoader = { allQuads = f.all },
		getPlayerActor = function() return { playerType = f.kind } end,
		love = { image = { newImageData = function(a, h, format, bytes)
			if type(a) == 'string' then
				f.loads[#f.loads + 1], f.open = a, f.open + 1
				local d = image(a)
				d.release = function() f.open = f.open - 1 end
				return d
			end
			return image(nil, a, h, bytes)
		end } },
	}
	return f
end

T.test('images du personnage : Sean, ses jambes, Steve', function()
	T.assertEqual(outfit.wearer('sean_death_1_1'), 'sean')
	T.assertEqual(outfit.wearer('player_sb2_legs_walk_1'), 'sean')
	T.assertEqual(outfit.wearer('player_870_walk_1'), 'steve')
	T.assertEqual(outfit.wearer('bandit1_legs_walk_1'), nil)
	T.assertEqual(outfit.wearer('ds_zombie_normal_legs_walk_1'), nil)
end)

T.test('habille puis restaure aux mêmes coordonnées', function()
	local f = fixture()
	T.assertEqual(outfit.currentType(), 'sean')
	T.assertEqual(outfit.sync('sean'), 'sean')
	for _, at in ipairs({ '20,5', '30,5', '40,5' }) do T.assertTrue(f.writes[at] ~= nil, at) end
	for _, at in ipairs({ '10,5', '50,5', '60,5' }) do T.assertEqual(f.writes[at], nil, at) end
	T.assertFalse(f.writes['20,5']:find(SKIN, 1, true) ~= nil, 'plus de peau nue')
	T.assertEqual(#f.writes['30,5'], 6 * 3 * 4)
	T.assertEqual(f.loads[1], 'textures/spritesheets/bs_actor_animations_iv2goons.png')
	T.assertEqual(#f.loads, 1, 'une seule planche utile')
	T.assertEqual(f.mipmaps, 1, 'un seul recalcul de mipmaps')
	T.assertEqual(f.open, 0, 'planche libérée')
	outfit.sync('sean')
	T.assertEqual(#f.loads, 1, 'déjà habillé : aucun travail')
	outfit.sync(nil)
	T.assertEqual(f.writes['20,5'], (CLOTH .. SKIN):rep(4), 'pixels du jeu rendus')
	T.assertEqual(outfit.applied(), nil)
end)

T.test('planche rechargée par le jeu : la tenue est reposée', function()
	local f = fixture()
	outfit.sync('sean')
	local other = newTexture(f)
	for name, quad in pairs(f.all) do if quad.texture == f.goons then f.all[name].texture = other end end
	f.writes = {}
	T.assertEqual(outfit.sync('sean'), 'sean')
	T.assertTrue(f.writes['20,5'] ~= nil)
end)

T.test('affichage changé : même texture, mais pixels du jeu revenus -> tenue reposée', function()
	local f = fixture()
	outfit.sync('sean')
	f.writes = {}
	outfit.forget()
	T.assertEqual(next(f.writes), nil, 'rien à rendre : le jeu l\'a déjà fait')
	T.assertEqual(outfit.sync('sean'), 'sean')
	T.assertTrue(f.writes['20,5'] ~= nil)
end)

T.test('erreur, autre taille de planche, personnage inconnu : apparence du jeu, sans plantage', function()
	local f = fixture()
	outfit._deps.love.image.newImageData = function() error('illisible') end
	T.assertEqual(outfit.sync('sean'), nil)
	T.assertEqual(next(f.writes), nil)
	f = fixture()
	f.goons.getWidth = function() return 2048 end
	T.assertEqual(outfit.sync('sean'), nil)
	T.assertEqual(next(f.writes), nil)
	T.assertEqual(f.open, 0, 'planche libérée même en cas d\'échec')
	T.assertEqual(outfit.sync('gideon'), nil, 'personnage sans tenue')
end)

T.test('panne en cours de peinture : le personnage n\'est pas laissé à moitié habillé', function()
	local f = fixture()
	local paint, count = painter.paint, 0
	painter.paint = function(...)
		count = count + 1
		if count == 3 then error('panne') end
		return paint(...)
	end
	local ok, result = pcall(outfit.sync, 'sean')
	painter.paint = paint
	T.assertTrue(ok)
	T.assertEqual(result, nil)
	for at, bytes in pairs(f.writes) do
		T.assertEqual(bytes, (CLOTH .. SKIN):rep(#bytes / 8 + 1):sub(1, #bytes), 'pixels du jeu en ' .. at)
	end
end)

--- love.graphics imité : le canvas rend les pixels de la « planche d'un autre mod ».
local function fakeGraphics(f)
	local nothing = function() end
	f.readbacks = 0
	return { push = nothing, pop = nothing, setCanvas = nothing, origin = nothing, setScissor = nothing,
		setShader = nothing, clear = nothing, setBlendMode = nothing, setColor = nothing, draw = nothing,
		newCanvas = function() return { newImageData = function()
			f.readbacks = f.readbacks + 1
			return image('mod')
		end } end }
end

T.test('planche d\'un autre mod (katana) : habillée, rendue à l\'identique, lue une fois', function()
	local f = fixture()
	local writes, other = {}, f.all.sean_autre_mod_1.texture
	other.getHeight = function() return 64 end
	other.replacePixels = function(_, data, _, _, x, y) writes[x .. ',' .. y] = data.bytes end
	outfit._deps.love.graphics = fakeGraphics(f)
	local original = (CLOTH .. SKIN):rep(4)
	outfit.sync('sean')
	T.assertTrue(writes['60,5'] ~= nil and writes['60,5'] ~= original)
	outfit.sync(nil)
	T.assertEqual(writes['60,5'], original)
	outfit.forget()
	outfit.sync('sean')
	T.assertTrue(writes['60,5'] ~= original)
	T.assertEqual(f.readbacks, 1, 'pixels d\'origine gardés')
end)

T.test('katana : la lame s\'ébrèche sur ses images seules, quelques-unes à la fois', function()
	local notch = require('scripts/blade_notch')
	local f, writes, order = fixture(), {}, {}
	local sheet = f.all.sean_autre_mod_1.texture
	sheet.getHeight = function() return 64 end
	sheet.replacePixels = function(_, data, _, _, x, y, reload)
		writes[x .. ',' .. y] = data.bytes
		order[#order + 1] = { x = x, reload = reload }
	end
	for i = 1, 7 do f.all['sean_katana_idle_' .. i] = { texture = sheet, x = 100 + 10 * i, y = 5, w = 4, h = 2 } end
	outfit._deps.love.graphics = fakeGraphics(f)
	local apply, asked = notch.apply, 0
	notch.apply = function(_, bytes, stage)
		asked = asked + 1
		return stage == 0 and bytes or ('lame' .. stage):rep(#bytes):sub(1, #bytes)
	end
	outfit.setEdge(0)
	outfit.sync('sean')
	T.assertEqual(asked, 7)
	local dressed = writes['60,5']
	order = {}
	outfit.setEdge(0)
	T.assertEqual(#order, 0, 'rien de neuf : rien à reposer')
	outfit.setEdge(2)
	T.assertEqual(#order, 3)
	T.assertTrue(order[3].reload and not order[2].reload)
	outfit.setEdge(2)
	outfit.setEdge(2)
	outfit.setEdge(2)
	T.assertEqual(#order, 7)
	T.assertTrue(order[7].reload, 'mipmaps refaites après la dernière')
	for i = 1, 7 do T.assertTrue(writes[(100 + 10 * i) .. ',5']:find('^lame2') ~= nil) end
	T.assertEqual(writes['60,5'], dressed, 'les autres images ne bougent pas')
	outfit.sync(nil)
	T.assertEqual(writes['110,5'], (CLOTH .. SKIN):rep(4), 'images du mod rendues')
	order = {}
	outfit.setEdge(3)
	T.assertEqual(#order, 0, 'sans tenue, rien')
	outfit.sync('sean')
	T.assertTrue(writes['110,5']:find('^lame3') ~= nil, 'reprise avec la bonne lame')
	notch.apply = apply
end)

T.test('styles : trois tenues différentes, la recommandée par défaut', function()
	local piece = { w = 3, h = 2, bytes = (HAIR .. CLOTH .. SKIN):rep(2) }
	local seen = {}
	T.assertEqual(painter.DEFAULT, painter.ORDER[1])
	for _, id in ipairs(painter.ORDER) do
		local out = painter.paint(piece, 'sean', 'sean_essai_1', id)
		T.assertEqual(seen[out], nil, id)
		seen[out] = id
	end
	T.assertEqual(seen[painter.paint(piece, 'sean', 'sean_essai_1')], painter.DEFAULT)
end)

T.test('peintre : silhouette et transparence gardées', function()
	local empty = '\0\0\0\0'
	local bytes = empty .. HAIR .. CLOTH .. SKIN .. empty .. '\055\061\084\128'
	local out = painter.paint({ w = 3, h = 2, bytes = bytes }, 'sean', 'sean_essai_1')
	T.assertEqual(#out, #bytes)
	for i = 4, #bytes, 4 do T.assertEqual(out:byte(i), bytes:byte(i), 'alpha ' .. i) end
	T.assertEqual(out:sub(1, 4), empty)
	T.assertTrue(out ~= bytes)
	T.assertEqual(#pixels.pack(1, 2, 3, 4), 4)
end)

T.test('campagne d\'un autre éditeur (IV1 Remaster) : la variante d\'images désigne le porteur', function()
	local f = fixture()
	local player = { playerType = 'steve_iv1', playerTypeData = { animVar = 'player' } }
	outfit._deps.getPlayerActor = function() return player end
	T.assertEqual(outfit.currentType(), 'steve')
	T.assertEqual(outfit.sync(outfit.currentType()), 'steve')
	T.assertTrue(f.writes['10,5'] ~= nil)
	player.playerType, player.playerTypeData = 'gideon', { animVar = 'gideon' }
	T.assertEqual(outfit.currentType(), nil)
end)

T.test('Steve tête nue, et images de Steve que Sean emprunte', function()
	T.assertEqual(outfit.wearer('plyhair_unarmed_walk_1'), 'steve')
	local f = fixture()
	f.all.player_m4_interrogate_1 = { texture = f.main, x = 70, y = 5, w = 4, h = 2 }
	outfit.sync('sean')
	T.assertTrue(f.writes['70,5'] ~= nil, 'aucune image sean_* : celle de Steve est habillée')
	T.assertEqual(f.writes['10,5'], nil, 'sean_870_walk_1 existe')
	outfit.sync(nil)
	T.assertEqual(f.writes['70,5'], (CLOTH .. SKIN):rep(4), 'pixels du jeu rendus')
	local hair = '\121\074\042\255'
	local piece = { w = 3, h = 3, bytes = hair:rep(9) }
	T.assertTrue(painter.paint(piece, 'steve', 'plyhair_unarmed_idle_1') ~= piece.bytes, 'cheveux couverts')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
