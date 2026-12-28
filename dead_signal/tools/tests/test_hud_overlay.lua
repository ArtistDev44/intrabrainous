-- HUD contextuel : visibilité, messages, repli et innocuité pour le rendu.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local hud_overlay = require('scripts/hud_overlay')

local FR = {
	ds_hud_wave = 'Vague', ds_hud_queued = 'en file', ds_hud_enemies = 'Ennemis',
	ds_hud_tanks = 'Tanks', ds_cat_tank = 'Tank', ds_hud_prep = 'Préparation',
	ds_hud_intermission = 'Accalmie', ds_hud_next_wave = 'Prochaine vague dans',
	ds_hud_low_ammo = 'Munitions basses', ds_hud_infected = 'Infectés', ds_hud_crates = 'Caisses', ds_hud_sleeping = 'endormis',
}

--- Faux moteur : horloge manuelle, impressions relevées, couches réelles.
local function harness(options)
	options = options or {}
	local env = { now = 100, prints = {}, draws = 0, colors = {}, logs = {}, rects = {} }
	local function newFont(size)
		return {
			size = size,
			getHeight = function() return size end,
			getWidth = function(_, str) return #str * size / 2 end,
		}
	end
	local g = {}
	function g.getWidth() return options.w or 1920 end
	function g.getHeight() return options.h or 1080 end
	function g.setBlendMode() end
	function g.setColor(red, green, blue, alpha)
		env.color = { red, green, blue, alpha }
		env.colors[#env.colors + 1] = env.color
	end
	function g.getFont() return env.font end
	function g.setFont(f) env.font = f end
	function g.print(str, x, y)
		if env.failPrint then error('print casse') end
		env.prints[#env.prints + 1] = { text = str, x = x, y = y, color = env.color, font = env.font }
	end
	function g.newQuad() return {} end
	function g.newImage()
		if not options.icons then error('image absente') end
		return { setFilter = function() end, getWidth = function() return 136 end,
			getHeight = function() return 102 end }
	end
	function g.rectangle(mode, x, y, w, h)
		env.rects[#env.rects + 1] = { mode = mode, x = x, y = y, w = w, h = h, color = env.color }
	end
	function g.draw() env.draws = env.draws + 1 end
	env.font = 'police du jeu'
	env.game = { hudHidden = false }
	-- Même contrat que engine/layer_renderer.lua : borne de boucle figée.
	env.layers = { layers = {} }
	function env.layers:addLayer(layer)
		for _, l in ipairs(self.layers) do if l == layer then return end end
		table.insert(self.layers, layer)
	end
	function env.layers:removeLayer(layer)
		for i, l in ipairs(self.layers) do
			if l == layer then table.remove(self.layers, i) return end
		end
	end
	function env.layers:draw()
		for i = 1, #self.layers do self.layers[i].draw(self.layers[i]) end
	end
	local overlay = hud_overlay.new({
		love = { graphics = g, timer = { getTime = function() return env.now end } },
		layerRenderer = env.layers, game = env.game,
		fonts = { get = function(name)
			if options.noFonts then return nil end
			return newFont(tonumber(name:match('%d+$')))
		end },
		translate = function(key, default) return FR[key] or default end,
		print = function(msg) env.logs[#env.logs + 1] = msg end,
		zombie = options.zombie,
	})
	if options.icons then overlay:setModDirectory('S:/x/mods/dead_signal/files/') end
	overlay:configure(options.overlay)
	env.overlay = overlay
	--- Avance de n secondes à 60 images/s ; model=false simule la pause.
	function env.run(seconds, model)
		for _ = 1, math.floor(seconds * 60 + 0.5) do
			env.now = env.now + 1 / 60
			if model ~= false then overlay:tick(model, 1 / 60) end
			env.prints, env.colors, env.draws, env.rects = {}, {}, 0, {}
			env.layers:draw()
		end
	end
	function env.shown(text)
		for _, p in ipairs(env.prints) do
			if p.text == text and p.color[1] > 50 then return p end
		end
		return nil
	end
	return env
end

local function combat(values)
	local model = { kind = 'waves', state = 'combat', wave = 3, alive = 12, queued = 5,
		tanks = 1, combat = true }
	for k, v in pairs(values or {}) do model[k] = v end
	return model
end

T.test('compteur de la horde : vert, centré, seul (pas de cluster), palier souligné', function()
	local env = harness()
	env.overlay:apply()
	env.overlay:setTally({ count = 127, alpha = 1, pop = 0, label = 'kills' })
	env.run(1, combat())
	local n = env.shown('127')
	T.assertTrue(n ~= nil and n.color[2] == hud_overlay.COLORS.accent[2])
	T.assertNear(n.x + 3 * n.font.size / 4, 960, 2)
	T.assertTrue(env.shown('KILLED') ~= nil)
	T.assertEqual(env.shown('VAGUE 3'), nil)
	T.assertEqual(#env.rects, 0)
	env.overlay:setTally({ count = 200, alpha = 1, pop = 1, label = 'kills' })
	env.run(0.1, combat())
	T.assertEqual(env.shown('200').font.size, hud_overlay.FONTS.message)
	T.assertEqual(#env.rects, 1)
	env.overlay:setTally(nil)
	env.run(1, combat())
	T.assertTrue(env.shown('VAGUE 3') ~= nil)
end)

T.test('jauge des lunettes : discrète, sous le panneau du jeu, un mot en cas d alerte', function()
	for _, size in ipairs({ { 1920, 1080 }, { 1280, 720 }, { 2560, 1440 }, { 3840, 2160 } }) do
		local w, h = size[1], size[2]
		local env = harness({ w = w, h = h })
		env.overlay:apply()
		env.run(1, nil)
		T.assertEqual(#env.rects, 0, 'sans batterie : rien')
		env.overlay:setBattery({ level = 0.6, on = true, locked = false, low = false, restart = 0.15 })
		env.run(1, nil)
		local label = env.shown('VISION')
		T.assertTrue(label ~= nil, 'visible même sans vagues')
		T.assertEqual(env.shown('LOW'), nil)
		local track, fill = env.rects[2], env.rects[3]
		T.assertNear(fill.w / track.w, 0.6, 0.03)
		for _, r in ipairs(env.rects) do
			T.assertTrue(r.y > h * 0.918 and r.y + r.h < h * 0.96, 'sous le panneau vanilla')
			T.assertTrue(r.x >= w * 0.09 and r.x + r.w < w * 0.25, 'loin du haut et du centre')
		end
		env.overlay:setBattery({ level = 0.2, on = true, locked = false, low = true, restart = 0.15 })
		env.run(0.1, nil)
		T.assertTrue(env.shown('LOW') ~= nil)
		env.overlay:setBattery({ level = 0, on = false, locked = true, low = true, restart = 0.15 })
		env.run(0.1, nil)
		T.assertTrue(env.shown('EMPTY') ~= nil)
		T.assertEqual(#env.rects, 3, 'fond, piste et repère de rallumage')
		env.overlay:setBattery({ level = 1, on = false, locked = false, low = false, restart = 0.15 })
		env.run(1, nil)
		T.assertEqual(#env.rects, 0, 'pleine et éteinte : effacée')
		T.assertEqual(#env.logs, 0)
	end
end)

T.test('combat : vague, ennemis et tank affichés en continu', function()
	local env = harness()
	T.assertTrue(env.overlay:apply())
	env.run(20, combat())
	T.assertTrue(env.shown('VAGUE 3') ~= nil)
	T.assertTrue(env.shown('12 ENNEMIS') ~= nil, 'sans icône, le libellé porte le sens')
	T.assertEqual(env.shown('+5 EN FILE'), nil, 'HUD réduit à l essentiel')
	T.assertTrue(env.shown('1 TANK') ~= nil)
	T.assertEqual(env.shown('VAGUE 3').color[4], 255)
end)

T.test('icônes : dessinées, et le nombre seul remplace le libellé', function()
	local env = harness({ icons = true })
	env.overlay:apply()
	env.run(1, combat({ tanks = 2 }))
	T.assertEqual(env.draws, 3)
	T.assertTrue(env.shown('12') ~= nil)
	T.assertTrue(env.shown('2 TANKS') ~= nil, 'le rouge garde toujours un mot')
end)

T.test('accalmie : annonce, écran nu, puis rappel des 5 dernières secondes', function()
	local env = harness()
	env.overlay:apply()
	env.run(1, combat())
	local calm = { kind = 'waves', state = 'intermission', countdown = 20, combat = false,
		wave = 3, alive = 0, queued = 0, tanks = 0 }
	env.run(1, calm)
	T.assertTrue(env.shown('ACCALMIE') ~= nil)
	T.assertTrue(env.shown('PROCHAINE VAGUE DANS 20 S') ~= nil)
	calm.countdown = 12
	env.run(6, calm)
	T.assertEqual(#env.prints, 0, 'écran nu au milieu de l accalmie')
	calm.countdown = 4.2
	env.run(1, calm)
	T.assertTrue(env.shown('PROCHAINE VAGUE DANS 5 S') ~= nil)
end)

T.test('préparation : titre accentué en majuscules', function()
	local env = harness()
	env.overlay:apply()
	env.run(1, { kind = 'waves', state = 'preparation', countdown = 15, combat = false })
	T.assertTrue(env.shown('PRÉPARATION') ~= nil)
	T.assertEqual(hud_overlay.upper('Vague terminée à l’aube ÷'), 'VAGUE TERMINÉE À L’AUBE ÷')
end)

T.test('mode global : bref rappel seulement quand un compteur change', function()
	local env = harness()
	env.overlay:apply()
	local model = { kind = 'global', state = 'global', alive = 8, tanks = 0, crates = 2 }
	env.run(1, model)
	T.assertTrue(env.shown('8') ~= nil)
	T.assertTrue(env.shown('INFECTÉS') ~= nil)
	T.assertTrue(env.shown('2 CAISSES') ~= nil)
	env.run(4, model)
	T.assertEqual(#env.prints, 0)
	model = { kind = 'global', state = 'global', alive = 7, tanks = 0, crates = 2 }
	env.run(0.5, model)
	T.assertTrue(env.shown('7') ~= nil)
end)

T.test('pause et HUD vanilla masqué : rien n est dessiné et les durées sont figées', function()
	local env = harness()
	env.overlay:apply()
	env.overlay:message('Vague 3', 3)
	env.run(1, combat())
	env.run(30, false)
	T.assertEqual(#env.prints, 0, 'rien sous le menu pause')
	env.run(0.5, combat())
	T.assertTrue(env.shown('VAGUE 3') ~= nil)
	T.assertTrue(env.overlay:getState().message ~= nil, 'le message reprend après la pause')
	env.game.hudHidden = true
	env.run(1, combat())
	T.assertEqual(#env.prints, 0)
end)

T.test('dt=0 ne compte pas comme du temps de jeu', function()
	local env = harness()
	env.overlay:apply()
	env.overlay:tick(combat(), 0)
	T.assertEqual(env.overlay:getState().lastTick, nil)
end)

T.test('message : centré, au-dessus du centre, avec ligne secondaire', function()
	local env = harness()
	env.overlay:apply()
	T.assertTrue(env.overlay:message('Un tank approche — économisez vos munitions', 3, { danger = true }))
	env.run(1, combat())
	local title = env.shown('UN TANK APPROCHE')
	T.assertTrue(title ~= nil)
	T.assertEqual(title.color[1], hud_overlay.COLORS.danger[1])
	T.assertNear(title.x + title.font:getWidth(title.text) / 2, 960, 1)
	T.assertTrue(title.y + title.font.size < 540, 'ne couvre pas le joueur')
	T.assertTrue(env.shown('économisez vos munitions') ~= nil)
	env.run(4, combat())
	T.assertEqual(env.shown('UN TANK APPROCHE'), nil)
end)

T.test('messages : file bornée, doublon ignoré, rythme accéléré', function()
	local env = harness()
	env.overlay:apply()
	env.run(0.1, combat())
	env.overlay:message('A', 3)
	env.overlay:message('A', 3)
	T.assertEqual(#env.overlay:getState().queue, 1)
	for i = 1, 10 do env.overlay:message('M' .. i, 3) end
	T.assertEqual(#env.overlay:getState().queue, hud_overlay.MAX_QUEUE)
	env.run(12, combat())
	T.assertEqual(#env.overlay:getState().queue, 0)
	T.assertEqual(env.overlay:getState().message, nil)
end)

T.test('alerte munitions : icône ou texte, au-dessus du panneau vanilla', function()
	local env = harness()
	env.overlay:apply()
	T.assertTrue(env.overlay:ammoAlert(3))
	env.run(1, combat())
	local alert = env.shown('MUNITIONS BASSES')
	T.assertTrue(alert ~= nil)
	T.assertTrue(alert.y + alert.font.size < 812, 'panneau vanilla à y=812 en 1080p')
	env.run(4, combat())
	T.assertEqual(env.shown('MUNITIONS BASSES'), nil)
end)

T.test('mort : le cluster s efface pour laisser l écran de fin', function()
	local env = harness()
	env.overlay:apply()
	env.run(1, combat())
	env.run(1, combat({ state = 'game_over', combat = false }))
	T.assertEqual(env.shown('VAGUE 3'), nil)
end)

T.test('zone sûre 90 % respectée en 720p, 1080p et 4K', function()
	for _, size in ipairs({ { 1280, 720 }, { 1920, 1080 }, { 3840, 2160 } }) do
		local env = harness({ w = size[1], h = size[2] })
		env.overlay:apply()
		env.run(1, combat())
		for _, p in ipairs(env.prints) do
			T.assertTrue(p.x >= size[1] * 0.05 - 6 and p.y >= size[2] * 0.05 - 6,
				p.text .. ' hors zone en ' .. size[2])
		end
	end
end)

T.test('accessibilité : permanent, sans fondu, textes agrandis', function()
	local env = harness({ overlay = { alwaysVisible = true, reducedMotion = true, largeText = true } })
	env.overlay:apply()
	local calm = { kind = 'waves', state = 'intermission', countdown = 12, combat = false }
	env.run(1 / 60, calm)
	T.assertEqual(env.shown('ACCALMIE').color[4], 255)
	T.assertEqual(env.shown('ACCALMIE').font.size, hud_overlay.FONTS_LARGE.value)
	env.run(10, calm)
	T.assertTrue(env.shown('ACCALMIE') ~= nil)
end)

T.test('police absente : apply refuse, rien n est enregistré', function()
	local env = harness({ noFonts = true })
	T.assertFalse(env.overlay:apply())
	T.assertEqual(#env.layers.layers, 0)
	T.assertFalse(env.overlay:message('Vague 1', 3))
	T.assertFalse(env.overlay:ammoAlert(3))
end)

T.test('erreur de dessin : la boucle du moteur survit, couche inerte', function()
	local env = harness()
	env.overlay:apply()
	local after = 0
	env.layers:addLayer({ draw = function() after = after + 1 end })
	env.run(0.5, combat())
	env.failPrint = true
	after = 0
	env.run(0.1, combat())
	T.assertTrue(after > 0, 'la couche suivante est toujours dessinée')
	T.assertEqual(#env.layers.layers, 2, 'jamais retirée pendant layerRenderer:draw')
	T.assertFalse(env.overlay:isApplied())
	T.assertFalse(env.overlay:message('X', 3))
	T.assertFalse(env.overlay:apply())
	T.assertEqual(#env.layers.layers, 2, 'la couche inerte reste enregistrée')
	T.assertEqual(#env.logs, 1)
end)

T.test('police et couleur du moteur restituées après dessin', function()
	local env = harness()
	env.overlay:apply()
	env.run(1, combat())
	T.assertEqual(env.font, 'police du jeu')
	T.assertTableEqual(env.color, { 255, 255, 255, 255 })
	for _, c in ipairs(env.colors) do
		T.assertTrue(c[4] >= 0 and c[4] <= 255, 'alpha en 0-255')
	end
end)

T.test('restore : idempotent, puis réenregistrement propre', function()
	local env = harness()
	env.overlay:apply()
	env.overlay:apply()
	T.assertEqual(#env.layers.layers, 1)
	env.overlay:message('A', 3)
	env.overlay:restore()
	env.overlay:restore()
	T.assertEqual(#env.layers.layers, 1, 'inerte mais enregistrée')
	T.assertEqual(#env.overlay:getState().queue, 0)
	T.assertTrue(env.overlay:apply())
	T.assertEqual(#env.layers.layers, 1, 'jamais de doublon')
end)

-- Plantage du 2026-12-24 (652:30) : loading_screen charge la map dans
-- layerRenderer:draw ; le teardown du mod y retirait ses couches.
T.test('rechargement pendant layerRenderer:draw : aucune couche nil', function()
	local env = harness()
	local reload = false
	env.layers:addLayer({ draw = function()
		if reload then env.overlay:restore() end
	end })
	env.overlay:apply()
	env.run(0.5, combat())
	reload = true
	env.layers:draw()
	T.assertFalse(env.overlay:isApplied())
	T.assertEqual(#env.layers.layers, 2)
end)

T.test('mode Zombie : ni compteurs ni alerte munitions, les messages en bas ; rien à la mort', function()
	local env = harness({ zombie = true })
	T.assertTrue(env.overlay:apply())
	env.overlay:message('Mask cracked — The air is getting in', 3)
	env.overlay:ammoAlert(3)
	env.run(0.5, { kind = 'global', alive = 108, tanks = 8, combat = true })
	local title = env.shown('MASK CRACKED')
	T.assertTrue(title ~= nil and title.y > 1080 * 0.75, 'en bas')
	T.assertEqual(env.shown('108'), nil)
	T.assertEqual(env.shown('8 TANKS'), nil)
	T.assertEqual(env.shown('MUNITIONS BASSES'), nil)
	env.overlay:clear()
	env.run(0.1, { kind = 'global', alive = 108, combat = true })
	T.assertEqual(env.shown('MASK CRACKED'), nil)
	hud_overlay.deadProbe = function() return true end
	env.overlay:message('Mask about to fail', 3)
	hud_overlay.deadProbe = nil
	env.run(0.3, { kind = 'global', alive = 1, combat = true })
	T.assertEqual(env.shown('MASK ABOUT TO FAIL'), nil)
end)

T.test('mode Zombie : la contamination est un liseré, plus fort quand elle monte', function()
	local infection_hud = require('scripts/infection_hud')
	T.assertEqual(infection_hud.sickness(0, 1), 0)
	T.assertTrue(infection_hud.sickness(0.9, 1, true) > infection_hud.sickness(0.2, 1, true))
	T.assertTrue(infection_hud.sickness(1, 1, true) <= 0.45)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
