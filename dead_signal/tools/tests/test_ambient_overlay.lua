-- Tests du module de superposition ambiante (nuages toxiques, mode zombie).
-- Mocks de l'API réelle prouvée : layerRenderer:addLayer/removeLayer,
-- love.graphics (newImage/draw/setColor/setBlendMode/getWidth/getHeight),
-- require('scripts/asset_paths') et require('scripts/bootstrap')._default.
-- Ce fichier couvre le contrat STATIQUE/repli ; le chemin shader animé est
-- couvert par test_ambient_shader.lua.
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local ambient_overlay = require('scripts/ambient_overlay')

local PASSES = ambient_overlay.FALLBACK_PASSES
local MOD_DIR = 'S:/steamapps/common/Intravenous 2/mods/dead_signal/files/'

local function makeFixture(opts)
	opts = opts or {}
	local f = {
		addLayerCalls = 0,
		removeLayerCalls = 0,
		addedLayer = nil,
		removedLayer = nil,
		drawCalls = 0,
		drawArgs = nil,
		setColorCalls = {},
		blendCalls = {},
		newImageCalls = {},
		newImageError = opts.newImageError or nil,
		zombie = opts.zombie or false,
		width = opts.width or 1920,
		height = opts.height or 1080,
		logs = {},
		released = false,
	}
	local fakeTex = {
		release = function() f.released = true end,
	}
	f.fakeTex = fakeTex
	f.love = {
		graphics = {
			setColor = function(r, g, b, a)
				f.setColorCalls[#f.setColorCalls + 1] = { r, g, b, a }
			end,
			setBlendMode = function(m1, m2)
				f.blendCalls[#f.blendCalls + 1] = { m1, m2 }
			end,
			getWidth = function() return f.width end,
			getHeight = function() return f.height end,
			draw = function(tex, x, y, r, sx, sy)
				f.drawCalls = f.drawCalls + 1
				f.drawArgs = { tex, x, y, r, sx, sy }
			end,
			newImage = function(path)
				f.newImageCalls[#f.newImageCalls + 1] = path
				if f.newImageError then error(f.newImageError) end
				return fakeTex
			end,
			-- pas de newShader ici : ce fichier teste le repli texture statique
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

--- Instance avec le dossier du mod renseigné (cas nominal du câblage).
local function newApi(f)
	local api = ambient_overlay.new(f.deps)
	api:setModDirectory(MOD_DIR)
	return api
end

T.test('apply enregistre un layer de priorite > -1 (au-dessus du HUD)', function()
	local f = makeFixture()
	local api = newApi(f)
	T.assertTrue(api:apply())
	T.assertEqual(f.addLayerCalls, 1)
	T.assertTrue(f.addedLayer ~= nil)
	T.assertTrue(f.addedLayer.LAYER_PRIORITY > -1,
		'la priorite doit etre > -1 (mainRenderer) pour passer au-dessus du HUD')
	T.assertEqual(f.addedLayer.LAYER_PRIORITY, ambient_overlay.LAYER_PRIORITY)
	T.assertTrue(api:isApplied())
end)

T.test('apply est idempotent', function()
	local f = makeFixture()
	local api = newApi(f)
	api:apply()
	api:apply()
	T.assertEqual(f.addLayerCalls, 1)
end)

T.test('aucun dessin sans mutator zombie actif', function()
	local f = makeFixture({ zombie = false })
	local api = newApi(f)
	api:apply()
	T.assertFalse(api:drawFrame())
	T.assertEqual(f.drawCalls, 0)
	T.assertEqual(#f.newImageCalls, 0, 'la texture ne doit meme pas etre chargee')
end)

T.test('dessin plein ecran quand le mutator zombie est actif (repli texture)', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	T.assertEqual(f.drawCalls, PASSES, 'texture tres transparente : superposee')
	T.assertEqual(f.drawArgs[1], f.fakeTex)
	T.assertEqual(f.drawArgs[2], 0)
	T.assertEqual(f.drawArgs[3], 0)
	T.assertNear(f.drawArgs[5], 1, 1e-9, 'echelle x (1920/1920)')
	T.assertNear(f.drawArgs[6], 1, 1e-9, 'echelle y (1080/1080)')
	T.assertEqual(f.newImageCalls[1],
		'mods/dead_signal/files/textures/effects/ds_ambient_toxic_clouds.png')
	T.assertEqual(f.setColorCalls[1][1], 255)
	T.assertEqual(f.setColorCalls[1][4], 255)
	T.assertEqual(f.blendCalls[1][1], 'alpha')
	T.assertEqual(f.blendCalls[1][2], 'alphamultiply')
	T.assertEqual(api:getState().mode, 'texture', 'sans newShader : repli texture')
end)

T.test('le dessin suit la taille de la cible de rendu', function()
	local f = makeFixture({ zombie = true, width = 1280, height = 720 })
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	T.assertNear(f.drawArgs[5], 1280 / 1920, 1e-9)
	T.assertNear(f.drawArgs[6], 720 / 1080, 1e-9)
end)

T.test('setZombieActive explicite prime sur l auto-detection', function()
	local f = makeFixture({ zombie = false })
	local api = newApi(f)
	api:apply()
	api:setZombieActive(true)
	T.assertTrue(api:drawFrame())
	T.assertEqual(f.drawCalls, PASSES)
	api:setZombieActive(false)
	T.assertFalse(api:drawFrame())
	T.assertEqual(f.drawCalls, PASSES, 'pas de second dessin une fois desactive')
	api:setZombieActive(nil)  -- retour a l auto-detection (false ici)
	T.assertFalse(api:drawFrame())
	T.assertEqual(f.drawCalls, PASSES)
end)

T.test('option de desactivation dans le module (setEnabled)', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	T.assertEqual(f.drawCalls, PASSES)
	api:setEnabled(false)                    -- désactive, layer inerte
	T.assertFalse(api:isEnabled())
	T.assertEqual(f.removeLayerCalls, 0, 'jamais retiré : le jeu recharge pendant le dessin')
	T.assertFalse(api:drawFrame())
	T.assertEqual(f.drawCalls, PASSES)
	T.assertFalse(api:apply(), 'apply refuse tant que disabled')
	T.assertEqual(f.addLayerCalls, 1)
	api:setEnabled(true)
	T.assertTrue(api:apply())
	T.assertTrue(api:drawFrame())
	T.assertEqual(f.drawCalls, 2 * PASSES)
end)

T.test('restore rend le layer inerte, libere la texture et coupe tout dessin', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	T.assertEqual(f.drawCalls, PASSES)
	api:restore()
	T.assertEqual(f.removeLayerCalls, 0)
	T.assertTrue(f.released, 'la texture doit etre liberee')
	T.assertFalse(api:isApplied())
	T.assertFalse(api:drawFrame())
	T.assertEqual(f.drawCalls, PASSES, 'aucun dessin apres restore')
end)

T.test('reactivation apres restore : apply sans doublon, texture rechargee', function()
	local f = makeFixture({ zombie = true })
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	local tex1, first = f.drawArgs[1], f.addedLayer
	api:restore()
	T.assertTrue(f.released)
	T.assertTrue(api:apply(), 'réapplication après restore')
	T.assertEqual(f.addLayerCalls, 2, 'addLayer du moteur ignore ce doublon')
	T.assertEqual(f.addedLayer, first, 'toujours la même couche')
	T.assertEqual(f.removeLayerCalls, 0)
	api:apply()  -- apply pendant appliqué : pas de doublon
	T.assertEqual(f.addLayerCalls, 2)
	T.assertTrue(api:drawFrame())
	T.assertEqual(#f.newImageCalls, 2, 'texture rechargée après release')
	T.assertEqual(f.drawCalls, 2 * PASSES)
end)

T.test('echec newImage : pas de crash, pas de dessin, erreur journalisee', function()
	local f = makeFixture({ zombie = true, newImageError = 'boom' })
	local api = newApi(f)
	api:apply()
	T.assertFalse(api:drawFrame())
	T.assertFalse(api:drawFrame())
	T.assertEqual(f.drawCalls, 0)
	T.assertEqual(#f.newImageCalls, 2, 'deux chemins candidats tries, puis echec latché')
	local st = api:getState()
	T.assertTrue(st.lastError ~= nil)
	T.assertTrue(#f.logs >= 1)
	api:drawFrame()
	T.assertEqual(#f.newImageCalls, 2, 'pas de nouvelle tentative apres echec')
end)

T.test('sans dossier du mod, aucune texture vanilla n est chargee', function()
	local f = makeFixture({ zombie = true })
	local api = ambient_overlay.new(f.deps)  -- volontairement SANS setModDirectory
	api:apply()
	T.assertFalse(api:drawFrame())
	T.assertEqual(#f.newImageCalls, 0)
	T.assertEqual(f.drawCalls, 0)
	T.assertTrue(api:getState().lastError ~= nil)
end)

T.test('update rafraichit l etat sans animation', function()
	local f = makeFixture({ zombie = false })
	local api = newApi(f)
	api:apply()
	T.assertFalse(api:update(0.016))
	f.zombie = true
	T.assertTrue(api:update(0.016))
	T.assertTrue(api:isActive())
end)

T.test('singleton, raccourcis DOT et constantes alpha exposes', function()
	T.assertEqual(type(ambient_overlay.get), 'function')
	T.assertEqual(type(ambient_overlay.apply), 'function')
	T.assertEqual(type(ambient_overlay.restore), 'function')
	T.assertEqual(type(ambient_overlay.update), 'function')
	T.assertEqual(type(ambient_overlay.setEnabled), 'function')
	T.assertEqual(type(ambient_overlay.setZombieActive), 'function')
	T.assertEqual(type(ambient_overlay.setModDirectory), 'function')
	T.assertEqual(type(ambient_overlay.isApplied), 'function')
	T.assertEqual(type(ambient_overlay.isActive), 'function')
	T.assertTrue(ambient_overlay.LAYER_PRIORITY > -1)
	T.assertTrue(ambient_overlay.ALPHA_MAX >= 0.3, 'nuages nettement visibles en partie')
	T.assertTrue(ambient_overlay.ALPHA_MAX <= 0.6, 'on voit au travers')
	T.assertTrue(ambient_overlay.LOADING_ALPHA_MAX < ambient_overlay.ALPHA_MAX)
	T.assertTrue(ambient_overlay.ALPHA_FLOOR > 0
		and ambient_overlay.ALPHA_FLOOR < ambient_overlay.ALPHA_MAX)
	T.assertEqual(type(ambient_overlay.SHADER_GLSL), 'string')
	T.assertTrue(ambient_overlay.SHADER_GLSL:find('u_time', 1, true) ~= nil)
	local inst = ambient_overlay.get()
	T.assertEqual(type(inst.apply), 'function')
	T.assertEqual(type(inst.restore), 'function')
	T.assertEqual(type(inst.update), 'function')
end)

T.test('layer retiré par le moteur : update le ré-enregistre une seule fois', function()
	local layers = {}
	local renderer = { layers = layers }
	function renderer:addLayer(l) layers[#layers + 1] = l end
	function renderer:removeLayer(l)
		for i, v in ipairs(layers) do if v == l then table.remove(layers, i) return end end
	end
	local api = ambient_overlay.new({ layerRenderer = renderer, love = {}, print = function() end })
	api:setZombieActive(true)
	T.assertTrue(api:apply())
	layers[1] = nil
	api:update(0.016)
	api:update(0.016)
	T.assertEqual(#layers, 1)
	api:restore()
	T.assertEqual(#layers, 1, 'inerte mais enregistré')
end)

T.test('nuages plein écran : pendant le chargement, jamais sur l écran de titre', function()
	local f = makeFixture()
	f.zombie = true
	local api = newApi(f)
	api:apply()
	T.assertTrue(api:drawFrame())
	-- loading_screen.lua:130 : barre mise à nil puis couche retirée, alors que
	-- la carte n'est pas encore dessinée
	f.loadingScreen.loadingBar = nil
	T.assertFalse(api:drawFrame())
	f.layerRenderer.layers = {}
	T.assertFalse(api:drawFrame())
	f.layerRenderer.layers = nil
	T.assertFalse(api:drawFrame(), 'liste illisible : pas de nuages plutot qu un ecran couvert')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
