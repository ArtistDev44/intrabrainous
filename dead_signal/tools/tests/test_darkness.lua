-- Tests du masque d'obscurité (scripts/darkness.lua). Moteur simulé d'après les
-- dumps : priorityRenderer (tri croissant, boucle à limite fixe), caméra,
-- raycast à table partagée. Le rendu réel du shader est couvert par
-- ds_test_shaders_glsl.py. Aucun jeu lancé.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local darkness = require('scripts/darkness')

--- priorityRenderer de engine/priority_renderer.lua, à l'identique.
local function newRenderer()
	local r = { renderOrder = { [0] = 0 }, activeRenderMap = {}, drawing = false }
	local function sort(a, b) return a.priority < b.priority end
	function r:add(object, priority)
		assert(not self.drawing, 'ajout pendant un dessin')
		local known = self.activeRenderMap[object]
		if known then
			known.priority = priority or known.priority
			table.sort(self.renderOrder, sort)
			return
		end
		known = { object = object, priority = priority or 1 }
		self.renderOrder[#self.renderOrder + 1] = known
		table.sort(self.renderOrder, sort)
		self.renderOrder[0] = self.renderOrder[0] + 1
		self.activeRenderMap[object] = known
	end
	function r:remove(object)
		assert(not self.drawing, 'retrait pendant un dessin')
		local known = self.activeRenderMap[object]
		if not known then return end
		for i, v in ipairs(self.renderOrder) do
			if v == known then table.remove(self.renderOrder, i) break end
		end
		self.renderOrder[0] = self.renderOrder[0] - 1
		self.activeRenderMap[object] = nil
	end
	function r:draw()
		self.drawing = true
		for i = 1, self.renderOrder[0] do self.renderOrder[i].object:draw() end
		self.drawing = false
	end
	return r
end

local function makeFixture()
	local f = { sends = {}, draws = {}, rays = {}, logs = {}, shaders = 0, released = 0,
		color = {}, wall = nil, shaderError = nil, drawError = nil }
	local function release() f.released = f.released + 1 end
	f.graphics = {
		newShader = function(code)
			f.code = code
			if f.shaderError then error(f.shaderError) end
			f.shaders = f.shaders + 1
			return { release = release, send = function(_, name, ...) f.sends[name] = { ... } end }
		end,
		newImage = function() return { release = release } end,
		setShader = function(s) f.shader = s end,
		setColor = function(...) f.color = { ... } end,
		setBlendMode = function(...) f.blend = { ... } end,
		draw = function(...)
			if f.drawError then error(f.drawError) end
			f.draws[#f.draws + 1] = { ... }
			f.shaderAtDraw = f.shader
		end,
	}
	f.renderer = newRenderer()
	f.game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000, worldObject = {} }
	local hitData = {} -- table partagée, comme dans generic_height_raycast.lua
	f.player = {
		x = 500, y = 300, angle = 0, height = 190, losData = {},
		getViewAngle = function(self) return self.angle end,
		getLOSPos = function(self) return self.x + 4, self.y end,
		getVirtualHeight = function(self) return self.height end,
		getState = function() return f.state end,
		runGenericRaycastNoObject = function(_, x1, y1, x2, y2, height, target, mask, filter)
			f.rays[#f.rays + 1] = { x1, y1, x2, y2, height, target, mask, filter }
			hitData.fixture, hitData.x, hitData.y = nil, x2, y2
			if f.rayError then error(f.rayError) end
			-- Mur vertical x = f.wall, plus haut que le joueur.
			if f.wall and x2 > f.wall and x1 < f.wall then
				local k = (f.wall - x1) / (x2 - x1)
				hitData.fixture, hitData.x, hitData.y = {}, f.wall, y1 + (y2 - y1) * k
			end
			return hitData
		end,
	}
	f.game.playerActor = f.player
	f.view = { 100, 50, 800, 500 }
	f.camera = { getViewBox = function() return unpack(f.view) end }
	f.cutscene = { state = { getCutscene = function() return f.cutscene.running end } }
	f.api = darkness.new({
		cutscene = f.cutscene,
		love = { graphics = f.graphics, image = { newImageData = function()
			return { setPixel = function() end }
		end } },
		game = f.game, camera = f.camera, priorityRenderer = f.renderer,
		world = { BITMASK_WORLD = 'mur+objet' },
		print = function(msg) f.logs[#f.logs + 1] = msg end,
	})
	return f
end

local function frame(f)
	f.rays = {}
	f.renderer:draw()
end

T.test('le masque passe apres la composition finale et au-dessus des nuages', function()
	local f = makeFixture()
	T.assertTrue(f.api:apply())
	local ambient = require('scripts/ambient_overlay')
	local entry = f.renderer.activeRenderMap[f.api:getState().object]
	T.assertEqual(entry.priority, 1000005.5)
	T.assertTrue(entry.priority > 1000000 + ambient.WORLD_PRIORITY_OFFSET, 'noir au-dessus des nuages')
	T.assertTrue(entry.priority > 1000005, 'au-dessus des contours et des murs surlignes')
	T.assertTrue(entry.priority < 1000006, 'sous le conduit du joueur')
end)

T.test('dessin : quad en coordonnees monde, uniforms, etat graphique neutre', function()
	local f = makeFixture()
	f.api:apply()
	frame(f)
	T.assertEqual(#f.draws, 1)
	local d = f.draws[1]
	T.assertNear(d[2], 20) T.assertNear(d[3], 0)
	T.assertNear(d[5], 960) T.assertNear(d[6], 600)
	T.assertTableEqual(f.sends.u_view[1], { 20, 0, 960, 600 })
	T.assertTableEqual(f.sends.u_eye[1], { 504, 300 })
	T.assertTableEqual(f.sends.u_body[1], { 500, 300 })
	T.assertTrue(f.shaderAtDraw ~= nil)
	T.assertEqual(f.shader, nil, 'aucun shader ne fuit')
	T.assertTableEqual(f.color, { 255, 255, 255, 255 })
	T.assertTableEqual(f.blend, { 'alpha', 'alphamultiply' })
	T.assertTrue(f.code:find('u_reach[96]', 1, true) ~= nil)
	T.assertTrue(f.code:find('DS_RAYS', 1, true) == nil)
end)

--- Angle du monde du rayon i du dernier dessin.
local function fanAngle(f, i)
	return f.sends.u_cone[1][1] + f.sends.u_fan[1][1] + (i - 1) * f.sends.u_fan[1][2]
end

T.test('rayons : nombre configurable, angles fixes du monde, masque et hauteur vanilla', function()
	local f = makeFixture()
	f.player.angle = 90 -- vers le bas de la carte (y+)
	f.api:apply({ rays = 17, halfAngle = 40, range = 200 })
	frame(f)
	T.assertEqual(#f.rays, 17)
	T.assertEqual(#f.sends.u_reach, 17)
	local step = f.sends.u_fan[1][2]
	for i = 1, 17 do
		local a = fanAngle(f, i)
		T.assertNear(f.rays[i][3], 504 + 200 * math.cos(a), 1e-6)
		T.assertNear(f.rays[i][4], 300 + 200 * math.sin(a), 1e-6)
		T.assertNear(a / step, math.floor(a / step + 0.5), 1e-6, 'angle sur la grille du monde')
	end
	T.assertTrue(fanAngle(f, 1) <= math.rad(50) - 2 * step, 'deborde du cone pour le fondu')
	T.assertTrue(fanAngle(f, 17) >= math.rad(130) + 2 * step)
	local first = f.rays[1]
	T.assertEqual(first[5], 190) T.assertEqual(first[6], 0)
	T.assertEqual(first[7], 'mur+objet', 'les zombies n arretent pas la vue')
end)

T.test('un mur raccourcit les rayons qui le touchent, copie de la table partagee', function()
	local f = makeFixture()
	f.wall = 604
	f.api:apply({ rays = 33, halfAngle = 80, range = 400, wallReveal = 18 })
	frame(f)
	local reach = f.sends.u_reach
	for i = 1, 33 do
		local c = math.cos(fanAngle(f, i))
		local expected = c > 0.25 and math.min(400, 100 / c + 18) or 400
		T.assertNear(reach[i], expected, 1e-6)
	end
end)

T.test('regard immobile : un rayon sur quatre relance ; deplace : tous', function()
	local f = makeFixture()
	f.api:apply()
	frame(f)
	T.assertEqual(#f.rays, 96)
	frame(f)
	T.assertEqual(#f.rays, 24)
	f.player.x = f.player.x + 3
	frame(f)
	T.assertEqual(#f.rays, 96)
	f.player.angle = 10
	frame(f)
	T.assertTrue(#f.rays < 45, 'tourner ne lance que les rayons entrants')
end)

T.test('un mur qui apparait glisse au lieu de sauter, puis atteint sa place', function()
	local f = makeFixture()
	f.api:apply({ range = 400 })
	frame(f)
	f.wall = 604
	f.player.x = f.player.x + 1
	f.api:tick(1 / 60)
	frame(f)
	local middle = 48
	T.assertTrue(f.sends.u_reach[middle] < 400 and f.sends.u_reach[middle] > 200, 'a mi-chemin')
	for _ = 1, 30 do f.api:tick(1 / 60) frame(f) end
	T.assertNear(f.sends.u_reach[middle], 99 / math.cos(fanAngle(f, middle)) + 18, 0.1)
	-- Saut du regard (téléportation, escalier) : aucun lissage.
	f.wall = nil
	f.player.x = f.player.x + 500
	f.api:tick(1 / 60)
	frame(f)
	T.assertEqual(f.sends.u_reach[middle], 400)
end)

T.test('conduit : ni cone ni map, seulement le disque du joueur', function()
	local f = makeFixture()
	f.api:apply()
	f.state = { id = 'player_vent', VENT = true }
	frame(f)
	T.assertEqual(#f.rays, 0) T.assertEqual(#f.draws, 1)
	T.assertEqual(#f.sends.u_reach, 96)
	for i = 1, 96 do T.assertEqual(f.sends.u_reach[i], 0) end
	T.assertTableEqual(f.sends.u_body[1], { 500, 300 })
	f.state = nil
	frame(f)
	T.assertNear(f.sends.u_reach[1], 430, 1e-6, 'le cone revient a la sortie')
	f.state = { id = 'player_viewing_camera' }
	frame(f)
	T.assertEqual(#f.draws, 2, 'pas de masque sur une camera de surveillance')
	T.assertTrue(f.api:isApplied(), 'ce n est pas une panne')
end)

T.test('camera laissee coupee par un autre dessin : remise le temps du masque', function()
	local f = makeFixture()
	f.api:apply()
	local calls = {}
	f.camera.set = function(self) self.isSet = true calls[#calls + 1] = 'set' end
	f.camera.unset = function(self) self.isSet = false calls[#calls + 1] = 'unset' end
	f.camera.isSet = true
	frame(f)
	T.assertEqual(#calls, 0, 'cas normal : rien a faire')
	f.camera.isSet = false -- vent_shaft.draw finit ainsi
	frame(f)
	T.assertTableEqual(calls, { 'set', 'unset' })
	T.assertFalse(f.camera.isSet, 'rendue comme trouvee')
	f.drawError = 'boum'
	frame(f)
	T.assertTableEqual(calls, { 'set', 'unset', 'set', 'unset' }, 'meme apres une panne')
end)

T.test('cinematique : le masque reste, meme loin du joueur ou sans lui', function()
	local f = makeFixture()
	f.api:apply()
	local entry = f.renderer.activeRenderMap[f.api:getState().object]
	f.view = { 5000, 5000, 800, 500 }
	frame(f)
	T.assertEqual(#f.draws, 1, 'camera loin du joueur : toujours noir')
	f.cutscene.running = {}
	T.assertTrue(f.api:tick())
	T.assertNear(entry.priority, 1000001.05, 1e-6, 'sous les repliques (+1.1)')
	T.assertTrue(entry.priority > 1000000 + require('scripts/ambient_overlay').WORLD_PRIORITY_OFFSET,
		'noir au-dessus des nuages')
	f.game.playerActor = nil
	frame(f)
	T.assertEqual(#f.draws, 2, 'noir sans joueur')
	T.assertTrue(f.sends.u_body[1][1] < 4000, 'regard hors de la vue')
	T.assertEqual(f.sends.u_reach[1], 0)
	f.cutscene.running = nil
	f.game.playerActor = f.player
	T.assertTrue(f.api:tick())
	T.assertNear(entry.priority, 1000005.5, 1e-6)
end)

T.test('sans joueur ou sans monde : vue ouverte, sans panne', function()
	local f = makeFixture()
	f.api:apply()
	f.game.playerActor = nil
	frame(f)
	f.game.playerActor = f.player
	f.game.worldObject = nil
	frame(f)
	T.assertEqual(#f.draws, 0)
	T.assertTrue(f.api:isApplied())
end)

for _, case in ipairs({ 'shaderError', 'rayError', 'drawError' }) do
	T.test('panne ' .. case .. ' : vue ouverte, jeu intact, retrait hors du rendu', function()
		local f = makeFixture()
		f.api:apply()
		f[case] = 'boum'
		frame(f) -- ne doit ni lever d'erreur, ni toucher a la liste du moteur
		T.assertEqual(#f.draws, 0)
		T.assertFalse(f.api:isApplied())
		T.assertEqual(f.shader, nil)
		T.assertEqual(f.renderer.renderOrder[0], 1, 'retrait differe')
		frame(f)
		T.assertFalse(f.api:tick())
		T.assertEqual(f.renderer.renderOrder[0], 0, 'plus aucun objet')
		T.assertEqual(#f.logs, 1, 'une seule ligne de journal')
	end)
end

T.test('panne repetee : abandon dans ce monde, nouvel essai dans le suivant', function()
	local f = makeFixture()
	f.shaderError = 'boum'
	for _ = 1, darkness.MAX_FAILURES do
		T.assertTrue(f.api:apply())
		frame(f)
	end
	T.assertFalse(f.api:apply(), 'abandon')
	T.assertEqual(f.renderer.renderOrder[0], 0, 'objet retire meme sans tick')
	f.shaderError = nil
	f.game.worldObject = {}
	T.assertTrue(f.api:apply())
	frame(f)
	T.assertEqual(#f.draws, 1)
end)

T.test('apply idempotent ; objet perdu par le jeu : repose une seule fois par tick', function()
	local f = makeFixture()
	f.api:apply() f.api:apply()
	T.assertEqual(f.renderer.renderOrder[0], 1)
	f.renderer:remove(f.api:getState().object)
	T.assertTrue(f.api:tick()) T.assertTrue(f.api:tick())
	T.assertEqual(f.renderer.renderOrder[0], 1)
	frame(f)
	T.assertEqual(#f.draws, 1)
end)

T.test('restore : rien ne reste, idempotent, puis reapplicable', function()
	local f = makeFixture()
	f.api:apply()
	frame(f)
	f.api:restore() f.api:restore()
	T.assertEqual(f.renderer.renderOrder[0], 0)
	T.assertEqual(next(f.renderer.activeRenderMap), nil)
	T.assertEqual(f.released, 2, 'shader et quad liberes')
	T.assertFalse(f.api:isApplied())
	frame(f)
	T.assertEqual(#f.draws, 1)
	T.assertTrue(f.api:apply())
	frame(f)
	T.assertEqual(#f.draws, 2)
end)

T.test('configure : bornes, valeurs absurdes ignorees, recompilation si rayons', function()
	local f = makeFixture()
	f.api:apply()
	frame(f)
	local o = f.api:configure({ rays = 5000, halfAngle = 'x', range = 0 / 0, opacity = 7 })
	T.assertEqual(o.rays, 256) T.assertEqual(o.halfAngle, 46)
	T.assertEqual(o.range, 430) T.assertEqual(o.opacity, 1)
	frame(f)
	T.assertEqual(f.shaders, 2)
	T.assertEqual(#f.sends.u_reach, 256)
	f.api:configure({ rays = 12, priorityOffset = 20 })
	frame(f)
	T.assertEqual(#f.sends.u_reach, 12)
	T.assertEqual(f.renderer.activeRenderMap[f.api:getState().object].priority, 1000020)
	f.api:configure({ enabled = false })
	frame(f)
	T.assertEqual(#f.draws, 3, 'desactive : plus de masque')
	f.api:tick()
	T.assertEqual(f.renderer.renderOrder[0], 0)
	T.assertFalse(f.api:apply())
end)

T.test('exposition facultative : posee, suivie, puis rendue a l identique', function()
	local f = makeFixture()
	local sent = {}
	local class = { exposureNVG = { 1.4, 2.6 }, exposureRegular = { 1, 10 } }
	class.__index = class
	function class:updateExposureBounds() sent[#sent + 1] = self.exposureNVG[1] end
	f.player.hurtEffectState = setmetatable({}, class)
	f.api:apply()
	T.assertEqual(#sent, 0, 'par defaut : on ne touche a rien')
	f.api:configure({ exposureNVG = { 2, 2.6 } })
	f.api:tick() f.api:tick()
	T.assertTableEqual(sent, { 2 })
	f.api:restore()
	T.assertTableEqual(sent, { 2, 1.4 })
	T.assertEqual(rawget(f.player.hurtEffectState, 'exposureNVG'), nil)
end)

T.test('lunettes éteintes : assombri en fondu, rallumées : image normale aussitôt', function()
	local f = makeFixture()
	f.api:apply()
	local function dose() frame(f) return f.sends.u_dim[1][4] end
	T.assertEqual(dose(), 0, 'une partie commence avec l image normale')
	f.api:setGoggles(nil)
	f.api:tick(1)
	T.assertEqual(dose(), 0, 'état inconnu : rien ne change')
	f.api:setGoggles(false)
	f.api:tick(0)
	T.assertEqual(dose(), 0, 'pause')
	f.api:tick(0.15)
	T.assertNear(dose(), 0.5)
	f.api:tick(0.2)
	T.assertEqual(dose(), 1)
	T.assertTableEqual({ f.sends.u_dim[1][1], f.sends.u_dim[1][2], f.sends.u_dim[1][3] },
		{ 0.30, 0.04, 0.7 })
	f.api:setGoggles(nil)
	T.assertEqual(dose(), 1, 'joueur mort : on garde le dernier état')
	f.api:setGoggles(true)
	T.assertEqual(dose(), 0)
	f.api:setGoggles(true, 0.4)
	T.assertNear(dose(), 0.4, 1e-6, 'batterie faible')
	f.api:setGoggles(true, 0 / 0)
	T.assertEqual(dose(), 0)
	f.api:setGoggles(false)
	f.api:tick(1)
	f.api:restore()
	f.api:apply()
	T.assertEqual(dose(), 0, 'nouvelle partie')
end)

T.test('cinématique lunettes éteintes : le cône reste aussi sombre', function()
	local f = makeFixture()
	f.api:apply()
	f.api:setGoggles(false)
	f.api:tick(1)
	f.cutscene.running = {}
	T.assertTrue(f.api:inCutscene())
	f.api:tick(0.016) f.api:tick(0.016)
	frame(f)
	T.assertEqual(f.sends.u_dim[1][4], 1, 'pendant la scène')
	f.cutscene.running = nil
	f.api:tick(0.015)
	frame(f)
	T.assertEqual(f.sends.u_dim[1][4], 1, 'après la scène')
	-- lunettes coupées par la scène elle-même : fondu, puis sombre
	f.api:setGoggles(true)
	f.cutscene.running = {}
	f.api:tick(0.016)
	f.api:setGoggles(false, 0.5)
	f.api:tick(0.15)
	frame(f)
	T.assertNear(f.sends.u_dim[1][4], 0.5, 1e-6)
	f.api:setGoggles(true, 0.5)
	frame(f)
	T.assertEqual(f.sends.u_dim[1][4], 0, 'batterie figée : pas de scintillement bloqué')
end)

T.test('parasites des lunettes : envoyes au besoin, figes en pause, retires par restore', function()
	local f = makeFixture()
	f.api:apply()
	frame(f)
	T.assertEqual(f.sends.u_static, nil, 'aucun cout hors parasites')
	f.api:setStatic(0.75)
	f.api:tick(0.5)
	frame(f)
	T.assertTableEqual(f.sends.u_static[1], { 0.75, 0.5 })
	f.api:tick(0)
	T.assertEqual(f.api:getState().staticTime, 0.5, 'pause')
	f.api:setStatic(0.75, true)
	f.api:tick(1)
	T.assertEqual(f.api:getState().staticTime, 0.5, 'mouvements reduits')
	f.api:setStatic(0)
	frame(f)
	T.assertEqual(f.sends.u_static[1][1], 0)
	f.api:setStatic(9)
	T.assertEqual(f.api:getState().static, 1)
	f.api:setStatic(0 / 0)
	T.assertEqual(f.api:getState().static, 0)
	f.api:setStatic(1)
	f.api:restore()
	T.assertEqual(f.api:getState().static, 0)
end)

T.test('singleton et raccourcis', function()
	for _, name in ipairs({ 'get', 'apply', 'restore', 'tick', 'isApplied', 'configure', 'getState',
		'setGoggles', 'inCutscene' }) do
		T.assertEqual(type(darkness[name]), 'function', name)
	end
	T.assertEqual(darkness.get(), darkness.get())
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
