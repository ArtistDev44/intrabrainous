-- DEAD SIGNAL — la visière (scripts/gasmask_view.lua) : fissures, mots, dessin, aberration.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

package.loaded['scripts/log'] = { write = function() end }
local view = require('scripts/gasmask_view')

T.test('paliers du verre : intact, un par tranche de 10 %, le dernier au masque détruit', function()
	T.assertEqual(view.level(0), 0)
	T.assertEqual(view.level(0.01), 0)
	T.assertEqual(view.level(0.02), 1, 'visible dès le premier coup')
	local before = 0
	for i = 2, 100 do
		local now = view.level(i / 100)
		T.assertTrue(now == before or now == before + 1, 'aucun saut à ' .. i)
		before = now
	end
	T.assertEqual(view.level(0.98), view.LEVELS - 1, 'encore un masque')
	T.assertEqual(view.level(1), view.LEVELS)
end)

T.test('réseaux de fissures : tous servent, droits et retournés, le même toute la partie', function()
	local seen, n = {}, 0
	for seed = 0, 59 do
		local network, mirror = view.pattern(seed)
		T.assertTrue(network >= 1 and network <= view.NETWORKS and (mirror == 1 or mirror == -1))
		local key = network .. ':' .. mirror
		if not seen[key] then seen[key], n = true, n + 1 end
	end
	T.assertEqual(n, view.NETWORKS * 2)
	T.assertEqual((view.pattern(nil)), (view.pattern(1)))
	T.assertEqual(view.glassPath('crack', 5, 7), 'textures/visor/ds_crack_3_7.png')
end)

T.test('le verre suit le masque, le sang suit la vie, sans se mêler', function()
	local function m(integrity, health) return { integrity = integrity, health = health } end
	T.assertEqual(view.wear(m(1, 0.1)), 0)
	T.assertEqual(view.damage(m(0.1, 1)), 0)
	T.assertEqual(view.wear(m(0, 0.5)), 1, 'sans masque : la visière éclatée')
	T.assertNear(view.damage(m(0, 0.5)), 0.5)
	T.assertEqual((view.glass(m(1, 0.1))), 0)
	T.assertTrue(view.glass(m(0.4, 1)) > 0)
end)

T.test('sang rouge : dès les premiers dégâts en haut sur les côtés, en bas près de la mort', function()
	local function at(x, y, d) return (view.redAt(x, y, d)) end
	local high, low = view.redReach(0)
	T.assertEqual(high + low, 0)
	T.assertTrue(at(2, 2, 0.05) > 60 and at(view.W - 3, 2, 0.05) > 60)
	T.assertEqual(at(2, view.H - 3, 0.5), 0)
	T.assertTrue(at(2, view.H - 3, 0.85) > 60)
	T.assertTrue(view.redReach(0.9) >= 0.21, 'trois fois la capture')
	local function cover(d)
		local n = 0
		for y = 0, view.H - 1, 4 do
			for x = 0, view.W - 1, 4 do
				if at(x, y, d) > 30 then
					n = n + 1
					T.assertTrue(view.radius((x + 0.5) / view.W * 2 - 1, (y + 0.5) / view.H * 2 - 1) > 0.3, 'centre jouable')
				end
			end
		end
		return n
	end
	T.assertTrue(cover(0.25) < cover(0.5) and cover(0.5) < cover(0.9))
end)

T.test('les soins font reculer le sang en douceur', function()
	view.stop()
	local function at(time, health) local m = { time = time, health = health } view.set(m) return m.wound end
	T.assertNear(at(1, 0.4), 0.6)
	local healing = at(1.1, 1)
	T.assertTrue(healing > 0.3 and healing < 0.6)
	for i = 1, 60 do healing = at(1.1 + i * 0.1, 1) end
	T.assertEqual(healing, 0)
	view.stop()
end)

T.test('le verre seul : le sang ne couvrent pas le centre, aucun contour de masque', function()
	T.assertEqual(view.frameAlpha, nil)
	T.assertEqual(view.vignetteAlpha(0.4, 0.4), 0)
	T.assertTrue(view.vignetteAlpha(1, 1) > 200)
	T.assertEqual(view.blur({ integrity = 0 }), 1)
	T.assertEqual(view.blur({ integrity = 1 }), 1)
	T.assertEqual(view.airAlpha(0, 0, 160, 90), 0, 'sans masque : l\'air toxique reste au bord')
end)

T.test('masque intact et pleine vie : aucun effet de vitre, ni reflet ni buée ni poussière ni éclair', function()
	T.assertEqual(view.glareAlpha, nil)
	local calls = {}
	local fake = setmetatable({}, { __index = function(_, name)
		return function() calls[name] = (calls[name] or 0) + 1 end
	end })
	fake.getWidth = function() return 1920 end
	fake.getHeight = function() return 1080 end
	fake.getFont = function() return nil end
	view.drawScreen(fake, { integrity = 1, health = 1, exposure = 0, flash = 0.3, time = 20, seed = 5 })
	T.assertEqual(calls.draw, nil)
	T.assertEqual(calls.rectangle, nil)
end)

T.test('fêlures : éclatantes à l\'impact, puis toujours lisibles', function()
	local m = { time = 10, hitAt = 10, cfg = {} }
	local peak = view.crackAlpha(m)
	m.time = 30
	T.assertTrue(peak > view.crackAlpha(m) and view.crackAlpha(m) >= 0.7)
	T.assertTrue(view.crackAlpha({ time = 3, cfg = {} }) >= 0.7)
end)

T.test('déformation du verre : aucune masque intact ou coupée au réglage', function()
	T.assertEqual((view.glass({ integrity = 1 })), 0)
	T.assertTrue(view.glass({ integrity = 0 }) > 0, 'sans masque : visière éclatée')
	T.assertEqual((view.glass({ integrity = 0.4, cfg = { glass = 0 } })), 0)
	local rest = view.glass({ integrity = 0.4 })
	T.assertNear(rest, 1)
	T.assertTrue(view.glass({ integrity = 0.4, time = 5, hitAt = 5 }) > rest, 'un sursaut au coup')
end)

T.test('aucune aberration avec un masque sain, de plus en plus ensuite', function()
	local m = { exposure = 0, flash = 0.3, cfg = {} }
	T.assertEqual((view.aberration(m)), 0)
	m.exposure, m.flash = 0.5, 0
	local mid = view.aberration(m)
	m.exposure = 1
	local shift, wave = view.aberration(m)
	T.assertTrue(mid > 0 and shift > mid and wave > 0)
	m.reduced = true
	T.assertEqual(select(2, view.aberration(m)), 0)
end)

-- LÖVE imité : on compte les appels.
local calls, texts, canvasSet
local g = setmetatable({}, { __index = function(_, name)
	return function() calls[name] = (calls[name] or 0) + 1 end
end })
g.getWidth = function() return 1920 end
g.getHeight = function() return 1080 end
g.getFont = function() return nil end
g.print = function(text) texts[text] = true end
g.newImage = function()
	return { setFilter = function() end, getWidth = function() return 1280 end, getHeight = function() return 720 end }
end
g.newShader = function() return { send = function() calls.send = (calls.send or 0) + 1 end } end
g.newCanvas = function() return 'mine' end
g.setCanvas = function(target) canvasSet[#canvasSet + 1] = target or 'screen' end
love = { graphics = g, image = { newImageData = function() return {} end } }
fonts = { get = function() return { getWidth = function() return 100 end, getHeight = function() return 18 end } end }

local function model(integrity)
	return { integrity = integrity, exposure = integrity > 0 and 0.4 or 1, grace = 12, health = 0.3, flash = 0,
		time = 1, seed = 5, px = 0, py = 0, cfg = {}, spots = { { x = 1, y = 2 } },
		figures = { { x = 100, y = 0, age = 0.5, life = 1 } }, arrow = { x = 300, y = 0, distance = 300 } }
end

T.test('la visière se dessine : textures, fissures, mots, silhouettes, flèche', function()
	calls, texts = {}, {}
	view.draw(g, model(0.4))
	T.assertTrue((calls.draw or 0) >= 3, 'textures et image des fêlures')
	T.assertTrue(not texts['30'] and not texts['AIR'], 'aucun instrument à l\'écran')
	T.assertEqual(calls.push, calls.pop)
	calls, texts = {}, {}
	view.draw(g, model(0))
	T.assertTrue(not texts['Find a mask'] and not texts['You are choking'], 'le masque troué le dit')
	T.assertTrue((calls.draw or 0) >= 3, 'bords troués, air toxique et fêlures')
	calls = {}
	view.drawGround(g, model(1))
	T.assertTrue(calls.rectangle > 40 and calls.ellipse == 1) -- le masque en pixels, et son ombre
end)

T.test('l\'image passe par une toile et revient à l\'écran ; tout est rendu à l\'arrêt', function()
	calls, texts, canvasSet = {}, {}, {}
	local original = function() g.setCanvas('mrt') g.setCanvas() end
	game = { MAIN_FRAMEBUFFER_PRIORITY = 100, mainFrameBuffer = { draw = original } }
	local layers = 0
	priorityRenderer = { add = function() layers = layers + 1 end, remove = function() layers = layers - 1 end }
	view.set(model(0.3))
	view.attach()
	view.attach()
	T.assertEqual(layers, 3)
	local set = g.setCanvas
	game.mainFrameBuffer:draw()
	T.assertEqual(table.concat(canvasSet, ','), 'mrt,mine,screen,mine,screen', 'puis la petite image qui éclaire les fissures')
	T.assertEqual(g.setCanvas, set)
	T.assertEqual(calls.send, 14) -- aberration (3), verre brisé (5), flou, teinte, noir relevé, pli, tube, rémanence
	canvasSet = {}
	view.set(model(1))
	view.set({ exposure = 0, flash = 0 })
	game.mainFrameBuffer:draw()
	T.assertEqual(table.concat(canvasSet, ','), 'mrt,screen')
	view.stop()
	T.assertEqual(game.mainFrameBuffer.draw, original)
	T.assertEqual(layers, 0)
end)

-- --- Le préchargement -----------------------------------------------------------------

-- Un module tout neuf : les shaders et images d'un essai précédent ne comptent pas.
local function freshView(refused)
	package.loaded['scripts/gasmask_view'], package.loaded['scripts/visor_signs'] = nil, nil
	package.loaded['scripts/visor_spores'] = nil
	local made = { shader = 0, image = 0, canvas = 0, data = 0, files = {} }
	local sent, used = {}, {}
	local fake = setmetatable({}, { __index = function() return function() end end })
	fake.getWidth = function() return 1920 end
	fake.getHeight = function() return 1080 end
	fake.newQuad = function() return {} end
	fake.newImage = function(from)
		made.image = made.image + 1
		if type(from) == 'string' then
			made.files[#made.files + 1] = from
			if made.missing and made.missing(from) then error('Could not open file ' .. from) end
		end
		return { setFilter = function() end, getWidth = function() return 96 end, getHeight = function() return 96 end }
	end
	fake.newShader = function(source)
		made.shader = made.shader + 1
		if refused then error('refusé par la carte') end
		return { source = source, send = function(_, key, value) sent[key] = value end }
	end
	fake.newCanvas = function() made.canvas = made.canvas + 1 return 'mine' end
	fake.setShader = function(s) if s then used[s.source] = true end end
	love = { graphics = fake, image = { newImageData = function(from)
		made.data = made.data + 1
		if type(from) == 'string' then
			-- le verre qui tient (ds_hold) : ici, tout sauf le quart haut droit
			made.holds = (made.holds or 0) + 1
			local row = ('\0\0\0\255'):rep(320)
			return { getString = function()
				return (row .. ('\0\0\0\0'):rep(320)):rep(180) .. (row .. row):rep(180)
			end }
		end
		return { setPixel = function() end }
	end } }
	game = { MAIN_FRAMEBUFFER_PRIORITY = 100, mainFrameBuffer = { draw = function() fake.setCanvas() end } }
	priorityRenderer = { add = function() end, remove = function() end }
	return require('scripts/gasmask_view'), require('scripts/visor_signs'), fake, made, sent, used
end

local function total(made) return made.shader + made.image + made.canvas + made.data end

--- Le sang se peint sur plusieurs images : ici, on attend la fin.
local function painted(v) repeat until v.stepRed() end

--- Lunettes allumées, batterie presque vide (ambre), sans traîne (mode réduit).
local function goggles(signs, frozen)
	signs.battery({ view = function() return { level = 0.1, on = true } end }, 0.1, true, nil, frozen)
end

local function frame(v, g, m)
	v.set(m)
	v.draw(g, m)
	game.mainFrameBuffer:draw()
end

local function worn(integrity, hidden)
	local m = model(integrity)
	m.hidden, m.reduced = hidden, true
	m.spores = { stuck = { [1] = 0 }, falling = {}, clock = 1 }
	m.signs = { time = 1, infection = 0, reduced = true, hit = 0, hitAngle = 0 }
	return m
end

T.test('préchargé en cinématique : au premier dessin visible, rien ne se compile ni ne se cuit', function()
	for _, integrity in ipairs({ 1, 0.7, 0.3, 0 }) do
		local v, signs, g, made, sent, used = freshView()
		goggles(signs, false)
		goggles(signs, true)
		v.set(worn(integrity, true))
		v.attach()
		T.assertEqual(made.shader, 3, 'teinte, tube, composition')
		T.assertEqual(made.canvas, 1)
		local before = total(made)
		T.assertEqual(next(used), nil, 'rien ne se dessine au préchargement')
		goggles(signs, false)
		frame(v, g, worn(integrity, false))
		-- la petite image de la scène, elle, naît avec la première image du verre brisé
		T.assertEqual(total(made), before + (integrity < 1 and 1 or 0), 'masque à ' .. integrity)
		T.assertTrue(used[v.TINT_GLSL] and used[v.TUBE_GLSL] and used[v.SHADER_GLSL], 'les trois shaders servent')
		-- la colorimétrie de la première image est déjà celle de la batterie (ambre)
		local _, tint = signs.tube()
		T.assertTrue(tint > 0.5)
		T.assertNear(sent.u_light[1], 0.62 + 0.38 * tint)
		T.assertNear(sent.u_light[2], 1 - 0.16 * tint)
		v.stop()
	end
end)

T.test('préchargement : sans effet la seconde fois, rejouable après l\'arrêt', function()
	local v, signs, g, made = freshView()
	v.preload(worn(0.3, true))
	local once = total(made)
	v.preload(worn(0.3, true))
	T.assertEqual(total(made), once)
	v.stop()
	v.set(worn(0.3, true))
	v.attach()
	T.assertEqual(made.shader, 3, 'les shaders restent compilés')
	T.assertTrue(total(made) > once, 'images par palier et toile refaites')
	local again = total(made)
	v.attach()
	T.assertEqual(total(made), again)
	goggles(signs, false)
	frame(v, g, worn(0.3, false))
	T.assertEqual(total(made), again + 1, 'la petite image de la scène')
	frame(v, g, worn(0.3, false))
	T.assertEqual(total(made), again + 1)
	v.stop()
end)

-- --- Les images du verre brisé ----------------------------------------------------------

T.test('verre brisé : les images viennent du dossier du mod, une seule fois par palier', function()
	local v, _, g, made = freshView()
	v.setModDirectory('S:/jeu/mods/dead_signal/files/')
	local m = worn(0.7, false)
	m.seed = 1 -- réseau 2, droit
	v.set(m)
	v.attach()
	frame(v, g, m)
	table.sort(made.files)
	T.assertEqual(table.concat(made.files, ' '), 'mods/dead_signal/files/textures/visor/ds_crack_2_3.png '
		.. 'mods/dead_signal/files/textures/visor/ds_crack_2_4.png '
		.. 'mods/dead_signal/files/textures/visor/ds_glass_2_3.png '
		.. 'mods/dead_signal/files/textures/visor/ds_glass_2_4.png')
	frame(v, g, m)
	T.assertEqual(#made.files, 4)
	m.integrity = 0.6
	frame(v, g, m)
	T.assertEqual(#made.files, 6, 'un coup de plus : le palier d\'après')
	m.integrity = 0.7
	frame(v, g, m)
	T.assertEqual(#made.files, 6, 'revenir en arrière ne relit rien')
	v.stop()
end)

T.test('verre brisé : second chemin si le premier est muet ; image absente, le jeu continue', function()
	local v, _, g, made = freshView()
	v.setModDirectory('mods/dead_signal/files')
	made.missing = function(path) return path:sub(1, 5) == 'mods/' end
	v.set(worn(0.7, false))
	v.attach()
	frame(v, g, worn(0.7, false))
	T.assertEqual(#made.files, 8)
	T.assertTrue(made.files[2]:find('^intravenous/mods/') ~= nil)
	v.stop()
	v, _, g, made = freshView()
	made.missing = function() return true end
	v.set(worn(0.2, false))
	v.attach()
	for _ = 1, 3 do frame(v, g, worn(0.2, false)) end
	T.assertEqual(#made.files, 4, 'deux chemins par image, puis plus aucun essai')
	v.stop()
end)

T.test('verre brisé : retourné, dessin et déformation le sont ensemble ; rien dans les brèches', function()
	for _, case in ipairs({ { seed = 0, mirror = 1 }, { seed = 3, mirror = -1 } }) do
		local v, signs, g, _, sent = freshView()
		goggles(signs, false)
		local cut, crack = {}, nil
		g.draw = function(_, x, _, _, sx) if sent.u_lit == 1 then crack = { x, sx } end cut[#cut + 1] = sent.u_cut end
		local m = worn(0.3, false)
		m.seed = case.seed
		v.set(m)
		v.attach()
		frame(v, g, m)
		v.draw(g, m)
		T.assertEqual(sent.u_mirror, case.mirror)
		T.assertEqual(crack[1], case.mirror < 0 and 1920 or 0)
		T.assertTrue(crack[2] * case.mirror > 0)
		local holed = false
		for _, value in ipairs(cut) do holed = holed or value == 1 end
		T.assertTrue(holed, 'le bord sombre est percé avec le verre')
		m.integrity = 0.8
		cut = {}
		v.draw(g, m)
		for _, value in ipairs(cut) do T.assertEqual(value, 0, 'aucune brèche si tôt') end
		v.stop()
	end
end)

T.test('sang vert : rien ne se pose où le verre manque, au même endroit pour l\'image et les coulures', function()
	local v, _, g, made, sent = freshView()
	local blood = require('scripts/visor_blood')
	local list = {}
	blood.add(list, -0.6, 1, 0, function() return 0.3 end) -- du côté du morceau absent
	local spots, cells, scaled = {}, {}, false
	g.push, g.pop, g.scale = function() scaled = true end, function() scaled = false end, function() end
	g.draw = function(_, x, y, _, sx, _, ox)
		if ox == blood.W / 2 and sx == 3 then spots[#spots + 1] = { x = x, y = y, cut = sent.u_cut, spot = sent.u_spot } end
	end
	g.points = function(points)
		T.assertEqual(sent.u_cut, sent.u_glass and 0 or nil, 'les coulures ont déjà leur trajet')
		for i = 1, #points, 2 do cells[#cells + 1] = { points[i], points[i + 1] } end
	end
	local m = worn(0.1, false)
	m.blood, m.time, m.spores = list, 6, nil
	local _, mirror = v.pattern(m.seed)
	v.drawScreen(g, m)
	T.assertEqual(#spots, #list)
	for _, s in ipairs(spots) do
		T.assertEqual(s.cut, 1)
		-- le milieu de l'image, vu par le shader : at = uv + coin + uv * (taille - 1)
		T.assertNear(0.5 + s.spot[1] + 0.5 * s.spot[3], s.x / 1920, 0.001)
		T.assertNear(0.5 + s.spot[2] + 0.5 * s.spot[4], s.y / 1080, 0.001)
		T.assertNear(1 + s.spot[3], blood.W * 3 / 1920, 0.001)
		T.assertEqual(s.x % 3 + s.y % 3, 0, 'calée sur les cases du verre')
	end
	T.assertTrue(#cells > 20, 'il coule encore')
	for _, c in ipairs(cells) do -- une case de plus : le sang déborde sur la tranche du verre
		local x = mirror < 0 and 640 - c[1] or c[1]
		T.assertFalse(x > 321 and c[2] < 179, 'du sang en ' .. c[1] .. ',' .. c[2])
	end
	-- masque intact : tout le verre porte, rien à découper
	spots, sent.u_cut, sent.u_glass = {}, nil, nil
	m.integrity = 1
	v.drawScreen(g, m)
	T.assertTrue(#spots == #list and spots[1].cut ~= 1)
	local reads = made.holds
	m.integrity = 0.1
	for _ = 1, 5 do v.drawScreen(g, m) end
	T.assertEqual(made.holds, reads, 'la carte du verre n\'est lue qu\'une fois')
	v.stop()
end)

T.test('sang vert : carte du verre illisible, il coule comme sur un verre entier', function()
	local v, _, g = freshView()
	love.image.newImageData = function(from) if type(from) == 'string' then error('absent') end return { setPixel = function() end } end
	local n = 0
	g.points = function() n = n + 1 end
	local m = worn(0.1, false)
	m.blood, m.time = {}, 6
	require('scripts/visor_blood').add(m.blood, 0.4, 1, 0, function() return 0.3 end)
	v.drawScreen(g, m)
	T.assertTrue(n > 0)
	v.stop()
end)

T.test('préchargement : un shader refusé ne casse rien et n\'est pas réessayé', function()
	local v, signs, g, made = freshView(true)
	v.set(worn(0.3, true))
	v.attach()
	local tried = made.shader
	T.assertEqual(tried, 3)
	T.assertTrue(made.image > 5, 'les images sont cuites quand même')
	goggles(signs, false)
	frame(v, g, worn(0.3, false))
	v.preload(worn(0.3, false))
	T.assertEqual(made.shader, tried)
	v.stop()
end)

-- --- Le repère vers le masque (scripts/mask_pointer.lua, test_mask_pointer.lua) ---------

T.test('repère : toutes les directions sont cuites d\'avance', function()
	local v, signs, g, made = freshView()
	v.set(worn(1, true))
	v.attach()
	painted(v)
	goggles(signs, false)
	frame(v, g, worn(1, false))
	local before = total(made)
	for i = 0, 40 do
		local m = worn(1, false)
		m.arrow = { x = math.cos(i) * 300, y = math.sin(i) * 300, distance = 300 }
		frame(v, g, m)
	end
	T.assertEqual(total(made), before)
	v.stop()
end)


T.test('jamais une lecture au moment du coup', function()
	local v, _, g, made = freshView()
	local m = worn(1, false) m.time, m.health = 1, 1
	v.set(m) v.attach()
	for hit = 1, 9 do
		m.integrity, m.hitAt = 1 - hit / 10, m.time
		local n = #made.files
		frame(v, g, m)
		T.assertEqual(#made.files, n, 'coup ' .. hit)
		m.time = m.time + 1.5
		frame(v, g, m)
	end
	T.assertEqual(#made.files, 20, 'chaque image lue une fois')
	v.stop()
end)

T.test('le sang se peint par petits morceaux, le palier de la blessure en premier', function()
	local v, _, g, made = freshView()
	local rows, redAt = {}, v.redAt
	local now = 0
	v.redAt = function(x, y, damage)
		if x == 0 then now = now + 1 rows[#rows + 1] = damage end
		return redAt(x, y, damage)
	end
	local m = model(1)
	m.health, m.time = 0.35, 1 -- blessé dès le départ (sauvegarde reprise)
	v.set(m)
	v.attach()
	T.assertEqual(#rows, 0, 'rien au moment où le joueur prend la main')
	local images, before = 0, made.image
	repeat
		now, m.time = 0, m.time + 1 / 60
		v.set(m)
		v.draw(g, m) -- pas encore peint : le sang attend, il n'arrête pas le jeu
		images = images + 1
		T.assertTrue(now <= v.RED_ROWS, now .. ' lignes en une image')
	until #rows >= v.H * v.RED_LEVELS or images > 1000
	T.assertEqual(#rows, v.H * v.RED_LEVELS, 'tous les paliers, chacun une fois')
	T.assertNear(rows[1], math.ceil(v.damage(m) * v.RED_LEVELS) / v.RED_LEVELS)
	painted(v)
	T.assertTrue(made.image >= before + v.RED_LEVELS)
	v.stop()
end)

T.test('le sang de la visière laisse passer les autres préparations, sauf si le joueur est blessé', function()
	local spread = require('scripts/spread')
	local v, _, g = freshView()
	local rows, redAt, busy = 0, v.redAt, spread.busy
	v.redAt = function(x, y, damage)
		if x == 0 then rows = rows + 1 end
		return redAt(x, y, damage)
	end
	spread.busy = function() return true end
	local m = model(1)
	m.health, m.time = 1, 1
	v.set(m)
	v.attach()
	for _ = 1, 5 do m.time = m.time + 1 / 60 v.set(m) v.draw(g, m) end
	T.assertEqual(rows, 0, 'une préparation à la fois')
	m.health = 0.35
	for _ = 1, 5 do m.time = m.time + 1 / 60 v.set(m) v.draw(g, m) end
	T.assertTrue(rows > 0, 'blessé : le sang n attend plus')
	spread.busy = busy
	v.stop()
end)

T.run()
