-- Tests du chemin SHADER procédural animé (temps, uniforms, repli, restore).
-- Mocks complets : love.graphics.newShader/setShader/send/draw, love.image
-- (newImageData), layerRenderer, require('scripts/asset_paths') et
-- require('scripts/bootstrap')._default. Aucun jeu lancé.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local ambient_overlay = require('scripts/ambient_overlay')

local MOD_DIR = 'S:/steamapps/common/Intravenous 2/mods/dead_signal/files/'

local function makeFixture(opts)
	opts = opts or {}
	local f = {
		zombie = opts.zombie or false,
		shaderError = opts.shaderError or nil,
		sendError = opts.sendError or nil,
		width = opts.width or 1920,
		height = opts.height or 1080,
		addLayerCalls = 0,
		removeLayerCalls = 0,
		newShaderCalls = {},
		newImageCalls = {},   -- chemins TEXTURE (strings) uniquement
		quadCalls = 0,        -- creations de quad (ImageData)
		newImageDataCalls = 0,
		setShaderCalls = {},  -- tables { shader = ... } (nil = reset)
		sendCalls = {},
		drawCalls = 0,
		drawArgs = nil,
		setColorCalls = 0,
		blendCalls = 0,
		releasedShader = 0,
		releasedQuad = 0,
		releasedTex = 0,
		logs = {},
	}
	local function newFakeShader()
		local sh = { sends = {} }
		function sh:send(name, value)
			if f.sendError then error(f.sendError) end
			self.sends[#self.sends + 1] = { name = name, value = value }
			f.sendCalls[#f.sendCalls + 1] = { name = name, value = value }
		end
		function sh:release()
			f.releasedShader = f.releasedShader + 1
		end
		f.lastShader = sh
		return sh
	end
	f.love = {
		graphics = {
			newShader = function(code)
				f.newShaderCalls[#f.newShaderCalls + 1] = code
				if f.shaderError then error(f.shaderError) end
				return newFakeShader()
			end,
			setShader = function(sh)
				f.setShaderCalls[#f.setShaderCalls + 1] = { shader = sh }
			end,
			newImage = function(arg)
				if type(arg) == 'string' then
					f.newImageCalls[#f.newImageCalls + 1] = arg
					local tex = { release = function() f.releasedTex = f.releasedTex + 1 end }
					f.lastTex = tex
					return tex
				end
				f.quadCalls = f.quadCalls + 1
				local quad = { release = function() f.releasedQuad = f.releasedQuad + 1 end }
				f.lastQuad = quad
				return quad
			end,
			setColor = function() f.setColorCalls = f.setColorCalls + 1 end,
			setBlendMode = function() f.blendCalls = f.blendCalls + 1 end,
			getWidth = function() return f.width end,
			getHeight = function() return f.height end,
			draw = function(tex, x, y, r, sx, sy)
				f.drawCalls = f.drawCalls + 1
				f.drawArgs = { tex, x, y, r, sx, sy }
			end,
		},
		image = {
			newImageData = function(w, h)
				f.newImageDataCalls = f.newImageDataCalls + 1
				return { setPixel = function() end, w = w, h = h }
			end,
		},
	}
	-- Écran de chargement affiché : il est dans la liste avec sa loadingBar.
	f.loadingScreen = { loadingBar = {} }
	f.layerRenderer = {
		layers = { f.loadingScreen },
		addLayer = function(self, layer)
			f.addLayerCalls = f.addLayerCalls + 1
			f.addedLayer = layer
		end,
		removeLayer = function(self, layer)
			f.removeLayerCalls = f.removeLayerCalls + 1
			f.removedLayer = layer
		end,
	}
	f.deps = {
		love = f.love,
		layerRenderer = f.layerRenderer,
		game = {},
		print = function(msg) f.logs[#f.logs + 1] = tostring(msg) end,
		require = function(name)
			if name == 'scripts/asset_paths' then
				return {
					resolve = function(dir, path)
						return 'mods/dead_signal/files/' .. path
					end,
				}
			end
			if name == 'scripts/bootstrap' then
				return {
					_default = {
						isFeatureActive = function(feature)
							return feature == 'zombie' and f.zombie or false
						end,
					},
				}
			end
			error('require inattendu : ' .. tostring(name))
		end,
	}
	return f
end

local function newApi(f)
	local api = ambient_overlay.new(f.deps)
	api:setModDirectory(MOD_DIR)
	return api
end

local function countSends(f, name)
	local n = 0
	for _, s in ipairs(f.sendCalls) do
		if s.name == name then n = n + 1 end
	end
	return n
end

local function lastSendValue(f, name)
	for i = #f.sendCalls, 1, -1 do
		if f.sendCalls[i].name == name then return f.sendCalls[i].value end
	end
	return nil
end

local function logsContain(f, needle)
	for _, l in ipairs(f.logs) do
		if l:find(needle, 1, true) then return true end
	end
	return false
end

T.test('shader compile au premier dessin actif, uniforms constants envoyes', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	T.assertEqual(#f.newShaderCalls, 1)
	local code = f.newShaderCalls[1]
	T.assertTrue(code:find('u_time', 1, true) ~= nil, 'uniform temps present')
	T.assertTrue(code:find('effect', 1, true) ~= nil, 'fonction effect presente')
	T.assertTrue(code:find('ds_fbm', 1, true) ~= nil, 'fBm procedural present')
	T.assertNear(lastSendValue(f, 'u_alphaMax'), ambient_overlay.LOADING_ALPHA_MAX, 1e-9,
		'chargement : alpha reduit, le texte reste lisible')
	T.assertNear(lastSendValue(f, 'u_alphaFloor'), ambient_overlay.LOADING_ALPHA_FLOOR, 1e-9)
	T.assertEqual(api:getState().mode, 'shader')
	T.assertEqual(f.drawArgs[1], f.lastQuad, 'dessin via le quad blanc 2x2')
	T.assertEqual(#f.newImageCalls, 0, 'pas de texture chargee sur le chemin shader')
end)

T.test('u_time avance avec update(dt) et est renvoye a chaque dessin', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	api:drawFrame()
	T.assertNear(lastSendValue(f, 'u_time'), 0, 1e-9)
	api:update(2.0)
	api:drawFrame()
	T.assertNear(lastSendValue(f, 'u_time'), 2.0, 1e-9)
	api:update(2.0)
	api:drawFrame()
	T.assertNear(lastSendValue(f, 'u_time'), 4.0, 1e-9)
	T.assertNear(api:getState().time, 4.0, 1e-9)
	T.assertEqual(countSends(f, 'u_time'), 3, 'u_time envoye a chaque dessin')
end)

T.test('dt=0 en pause : le temps ne avance pas (animation figee)', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	api:update(1.5)
	api:update(0)
	api:update(0)
	T.assertNear(api:getState().time, 1.5, 1e-9)
	api:drawFrame()
	T.assertNear(lastSendValue(f, 'u_time'), 1.5, 1e-9)
end)

T.test('sans Zombie actif : aucun dessin, aucun shader compile, temps fige', function()
	local f = makeFixture({ zombie = false })
	local api = newApi(f)
	api:apply()
	api:update(5.0)
	T.assertFalse(api:drawFrame())
	T.assertEqual(f.drawCalls, 0)
	T.assertEqual(#f.newShaderCalls, 0, 'pas de compilation sans mutator')
	T.assertNear(api:getState().time, 0, 1e-9, 'le temps ne avance pas sans Zombie')
end)

T.test('chargement : la zone de bruit suit le format de la cible de rendu', function()
	local f = makeFixture({ zombie = true, width = 1280, height = 720 })
	local api = newApi(f)
	api:apply()
	api:drawFrame()
	local rect = lastSendValue(f, 'u_rect')
	T.assertEqual(rect[1], 0)
	T.assertEqual(rect[2], 0)
	T.assertNear(rect[3] / rect[4], 1280 / 720, 1e-9, 'nuages non etires')
	T.assertNear(f.drawArgs[5], 1280 / 2, 1e-9, 'quad 2x2 mis a l echelle plein ecran')
	T.assertNear(f.drawArgs[6], 720 / 2, 1e-9)
end)

T.test('setShader reinitialise apres chaque dessin (aucune fuite sur les layers suivants)', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	api:drawFrame()
	T.assertEqual(#f.setShaderCalls, 2, 'setShader(shader) puis setShader() reset')
	T.assertTrue(f.setShaderCalls[1].shader ~= nil)
	T.assertEqual(f.setShaderCalls[2].shader, nil, 'reset immediat apres le dessin')
end)

T.test('restore : reset shader par defaut, liberation shader/quad, layer inerte, temps a zero', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	api:drawFrame()
	T.assertEqual(api:getState().mode, 'shader')
	api:update(3.0)
	api:restore()
	T.assertEqual(f.removeLayerCalls, 0, 'layer inerte, jamais retire')
	T.assertEqual(f.releasedShader, 1, 'shader libere')
	T.assertEqual(f.releasedQuad, 1, 'quad libere')
	T.assertEqual(f.setShaderCalls[#f.setShaderCalls].shader, nil,
		'dernier setShader = reset par defaut')
	T.assertNear(api:getState().time, 0, 1e-9, 'temps remise a zero')
	T.assertEqual(api:getState().shader, nil)
	T.assertFalse(api:isApplied())
	T.assertFalse(api:drawFrame())
	T.assertEqual(f.drawCalls, 1, 'aucun dessin apres restore')
end)

T.test('echec de compilation shader : repli texture statique journalise (latch)', function()
	local f = makeFixture({ zombie = true, shaderError = 'GLSL error' })
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	T.assertEqual(api:getState().mode, 'texture')
	T.assertEqual(#f.newShaderCalls, 1)
	T.assertEqual(#f.newImageCalls, 1, 'texture de repli chargee')
	T.assertTrue(logsContain(f, 'repli texture statique'), 'journal honnete du repli')
	T.assertTrue(api:getState().shaderFailed)
	api:drawFrame()
	T.assertEqual(#f.newShaderCalls, 1, 'pas de nouvelle compilation (latch)')
	T.assertEqual(f.drawCalls, 2 * ambient_overlay.FALLBACK_PASSES)
end)

T.test('echec d envoi des uniforms : shader libere et repli texture journalise', function()
	local f = makeFixture({ zombie = true, sendError = 'uniform absent' })
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	T.assertEqual(api:getState().mode, 'texture')
	T.assertEqual(f.releasedShader, 1, 'shader libere apres echec d envoi')
	T.assertTrue(logsContain(f, 'repli texture statique'))
end)

T.test('apply refuse quand le module est desactive (setEnabled(false))', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:setEnabled(false)
	T.assertFalse(api:apply())
	T.assertEqual(f.addLayerCalls, 0)
	T.assertEqual(#f.newShaderCalls, 0)
end)

T.test('reactivation apres restore : shader recompile, temps repart de zero', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	api:update(2.0)
	api:drawFrame()
	api:restore()
	T.assertNear(api:getState().time, 0, 1e-9)
	T.assertTrue(api:apply())
	T.assertTrue(api:drawFrame())
	T.assertEqual(#f.newShaderCalls, 2, 'shader recompile apres restore')
	T.assertNear(lastSendValue(f, 'u_time'), 0, 1e-9, 'temps repart de zero')
	T.assertEqual(api:getState().mode, 'shader')
end)

-- --- Passe monde (en partie) ------------------------------------------------
local function addWorld(f)
	f.view = { 300, 150, 900, 600 }
	f.deps.camera = { getViewBox = function() return unpack(f.view) end }
	f.deps.game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000, worldObject = {} }
	local r = { activeRenderMap = {}, count = 0, drawing = false }
	function r:add(object, priority)
		assert(not self.drawing, 'ajout pendant un dessin')
		if not self.activeRenderMap[object] then self.count = self.count + 1 end
		self.activeRenderMap[object] = priority
		self.object = object
	end
	function r:remove(object)
		assert(not self.drawing, 'retrait pendant un dessin')
		self.activeRenderMap[object] = nil
		self.count = self.count - 1
	end
	function r:draw()
		self.drawing = true
		for object in pairs(self.activeRenderMap) do object:draw() end
		self.drawing = false
	end
	f.deps.priorityRenderer = r
	f.world = r
	return f
end

T.test('partie : nuages en coordonnees monde, sous le masque, bien visibles', function()
	local f = addWorld(makeFixture({ zombie = true }))
	local api = newApi(f)
	T.assertTrue(api:apply())
	T.assertEqual(f.world.count, 1)
	T.assertEqual(f.world.activeRenderMap[f.world.object], 999999.75)
	f.world:draw()
	T.assertEqual(f.drawCalls, 1)
	T.assertNear(f.drawArgs[2], 210) T.assertNear(f.drawArgs[3], 90)
	T.assertNear(f.drawArgs[5], 1080 / 2) T.assertNear(f.drawArgs[6], 720 / 2)
	T.assertNear(lastSendValue(f, 'u_alphaMax'), ambient_overlay.ALPHA_MAX, 1e-9)
	local a = lastSendValue(f, 'u_rect')
	T.assertNear(a[1], 210 / ambient_overlay.WORLD_CELL, 1e-9)
	f.view[1] = f.view[1] + ambient_overlay.WORLD_CELL -- la camera avance d une cellule
	f.world:draw()
	T.assertNear(lastSendValue(f, 'u_rect')[1], a[1] + 1, 1e-9, 'motif ancre a la carte')
	T.assertEqual(f.setShaderCalls[#f.setShaderCalls].shader, nil)
end)

T.test('partie : le layer de chargement se tait, puis revient sans rendu du monde', function()
	local f = addWorld(makeFixture({ zombie = true }))
	local api = newApi(f)
	api:apply()
	for _ = 1, 3 do -- images de jeu (en pause aussi : le monde reste dessine)
		f.world:draw()
		f.addedLayer:draw()
	end
	T.assertEqual(f.drawCalls, 3, 'jamais par-dessus le masque ni le HUD')
	T.assertTrue(api:drawFrame(), 'ecran de chargement : le monde n est pas dessine')
	T.assertNear(lastSendValue(f, 'u_alphaMax'), ambient_overlay.LOADING_ALPHA_MAX, 1e-9)
end)

T.test('partie : panne de la passe monde, retrait hors du rendu et pas de repli sur le HUD', function()
	local f = addWorld(makeFixture({ zombie = true }))
	local api = newApi(f)
	api:apply()
	f.deps.camera.getViewBox = function() error('boum') end
	f.world:draw() -- ne leve rien, ne touche pas a la liste
	T.assertEqual(f.world.count, 1)
	api:update(0.016)
	T.assertEqual(f.world.count, 0)
	api:update(0.016)
	T.assertEqual(f.world.count, 0, 'pas de boucle de reparation')
	api:drawFrame()
	T.assertFalse(api:drawFrame(), 'aucun nuage par-dessus le noir')
	T.assertEqual(f.drawCalls, 0)
end)

T.test('partie : objet perdu repose par update, retire par restore', function()
	local f = addWorld(makeFixture({ zombie = true }))
	local api = newApi(f)
	api:apply()
	f.world:remove(f.world.object)
	api:update(0.016) api:update(0.016)
	T.assertEqual(f.world.count, 1)
	api:restore() api:restore()
	T.assertEqual(f.world.count, 0)
	T.assertEqual(f.removeLayerCalls, 0)
end)

T.test('brouillard epais : autour du joueur, plus sombre que les nuages, puis neutre', function()
	local f = addWorld(makeFixture({ zombie = true }))
	local colours = {}
	f.love.graphics.setColor = function(r) colours[#colours + 1] = r end
	local api = newApi(f)
	api:apply()
	f.world:draw()
	T.assertEqual(countSends(f, 'u_fog'), 0, 'aucun cout hors brouillard')
	T.assertNear(colours[1], 255 * ambient_overlay.WORLD_LIGHT, 1e-6)
	local cell = ambient_overlay.WORLD_CELL
	local options = { level = 1, x = 300, y = 150, near = 75, far = 225,
		alphaMax = 0.9, alphaFloor = 0.7, light = 0.3 }
	api:setFog(options)
	colours = {}
	f.world:draw()
	T.assertTableEqual(lastSendValue(f, 'u_fog'), { 300 / cell, 150 / cell, 75 / cell, 225 / cell })
	T.assertNear(lastSendValue(f, 'u_alphaMax'), 0.9, 1e-9)
	T.assertNear(lastSendValue(f, 'u_alphaFloor'), 0.7, 1e-9)
	T.assertNear(colours[1], 255 * 0.3, 1e-6)
	T.assertEqual(colours[#colours], 255, 'couleur rendue au jeu')
	T.assertEqual(api:getState().alphaMax, ambient_overlay.ALPHA_MAX, 'reglages du mod intacts')
	-- Fondu depuis rien quand il n'y a pas de nuages d'ordinaire (Vagues seul).
	options.level, options.fromZero = 0.5, true
	api:setFog(options)
	f.world:draw()
	T.assertNear(lastSendValue(f, 'u_alphaMax'), 0.45, 1e-9)
	T.assertNear(lastSendValue(f, 'u_alphaFloor'), 0.35, 1e-9)
	api:setFog(nil)
	f.world:draw() f.world:draw()
	T.assertTableEqual(lastSendValue(f, 'u_fog'), { 0, 0, 0, 0 })
	T.assertNear(lastSendValue(f, 'u_alphaMax'), ambient_overlay.ALPHA_MAX, 1e-9)
	T.assertEqual(countSends(f, 'u_fog'), 3, 'une seule remise au neutre')
	api:setFog({ level = 1 })
	T.assertEqual(api:getState().fog, nil, 'position inconnue : pas de brouillard')
end)

T.test('en partie : un nuage dense ne pose pas de voile clair sur le noir', function()
	-- Dessine avant la composition du jeu : la lumiere multiplie le nuage, le noir reste noir.
	T.assertTrue(ambient_overlay.WORLD_PRIORITY_OFFSET < 0)
	-- et sa teinte reste assez claire pour se voir la ou c'est eclaire
	T.assertTrue(ambient_overlay.ALPHA_MAX * ambient_overlay.WORLD_LIGHT > 0.2)
end)

T.test('configure : bornes et vitesse', function()
	local f = addWorld(makeFixture({ zombie = true }))
	local api = newApi(f)
	api:apply()
	api:configure({ alphaMax = 3, cell = 'x', speed = 2 })
	T.assertEqual(api:getState().alphaMax, 0.8, 'jamais opaque')
	T.assertEqual(api:getState().cell, ambient_overlay.WORLD_CELL)
	api:update(1)
	T.assertNear(api:getState().time, 2, 1e-9)
	api:configure({ alphaMax = 0.2, alphaFloor = 0.4 })
	T.assertEqual(api:getState().alphaFloor, 0.2)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
