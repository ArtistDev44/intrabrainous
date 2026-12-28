-- DEAD SIGNAL — écrans éteints, voitures et billets usés (scripts/zombie_props.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local props = require('scripts/zombie_props')

-- Images imitées : octets en mémoire, comme love.image.
local function image(w, h, bytes)
	return { w = w, h = h, bytes = bytes or string.rep('\100\150\200\255', w * h),
		getWidth = function() return w end, getHeight = function() return h end,
		getString = function(self) return self.bytes end,
		paste = function() end }
end
local api = { image = { newImageData = function(a, b, _, bytes)
	if type(a) == 'string' then return image(64, 64) end
	return image(a, b, bytes)
end } }

local uploads = {}
local texture = { replacePixels = function(_, data, _, _, x) uploads[#uploads + 1] = { data = data, x = x } end }
local function quad(x) return { texture = texture, x = tostring(x), y = '0', w = '8', h = '8', imgW = 64, imgH = 64 } end
local quads = { Car_1 = quad(0), monitor_1 = quad(8), money_pile_1 = quad(16), Table_office_1 = quad(24) }

local dynamic = {}
local game = {
	removeDynamicObject = function(o) dynamic[o] = false end,
	addDynamicObject = function(o) dynamic[o] = true end,
}
local camera = { class = 'security_camera', lightBuffer = {}, lit = true,
	disableLight = function(self) self.lit = false end,
	verifyCameraState = function(self) self.lit = true end }
local broken = { class = 'security_camera', broken = true }
local booth = { class = 'security_monitor' }
local tv = { class = 'environment_sound', sound = 'tv_loop', emitting = true,
	_stopEmitting = function(self) self.emitting = false end }
local terminal = { class = 'terminal' }
dynamic[camera] = true
local world = { objects = { camera, broken, booth, tv, terminal } }
game.worldObject = world
local deps = { love = api, quads = quads, game = game }

T.test('usure, extinction et remise en etat', function()
local clear = string.rep('\0\0\0\0', 4)
T.assertEqual(props.wear('Car_1', 2, 2, clear), clear, 'transparence intacte')
local lit = string.rep('\180\190\210\255', 16)
local off = props.wear('monitor_1', 4, 4, lit)
T.assertEqual(#off, #lit, 'meme taille')
T.assertTrue(off:byte(1) < 50 and off:byte(3) < 60 and off:byte(4) == 255, 'ecran noir')
local paint = string.rep('\155\175\170\255', 3200)
T.assertTrue(props.wear('Car_1', 40, 80, paint) ~= paint, 'voiture usee')
T.assertEqual(props.wear('Car_1', 40, 80, paint), props.wear('Car_1', 40, 80, paint), 'usure reproductible')
T.assertTrue(props.wear('money_pile_1', 4, 4, lit) ~= lit, 'billets sales')
T.assertEqual(props.kind('Table_office_1'), nil, 'le mobilier n est pas touche')
T.assertEqual(props.kind('truck_ak_walk_1'), nil, 'les ennemis ne sont pas touches')

props.start(world, deps)
T.assertEqual(#uploads, 3, 'trois images retraitees')
T.assertTrue(not dynamic[camera] and not camera.lit, 'camera hors service')
T.assertEqual(dynamic[broken], nil, 'camera cassee laissee')
T.assertEqual(booth:getCanViewCams(), false, 'poste de garde sans image')
T.assertTrue(not tv.emitting and rawget(tv, '_startEmitting'), 'tele muette')
T.assertEqual(next(terminal, 'class'), nil, 'terminal intact')
props.start(world, deps)
T.assertEqual(#uploads, 3, 'pas de seconde peinture')

local worn = uploads[1]
uploads = {}
props.stop(deps)
T.assertEqual(#uploads, 3, 'pixels d origine reposes')
T.assertTrue(uploads[1].x == worn.x and uploads[1].data ~= worn.data, 'au meme endroit')
T.assertTrue(dynamic[camera] and camera.lit, 'camera rendue')
T.assertEqual(rawget(booth, 'getCanViewCams'), nil, 'poste rendu')
T.assertEqual(rawget(tv, '_startEmitting'), nil, 'son rendu')

-- Carte suivante : les objets de l'ancienne ne reviennent pas dans la nouvelle.
props.start(world, deps)
game.worldObject = { objects = {} }
props.stop(deps)
T.assertEqual(dynamic[camera], false, 'camera de l ancienne carte laissee')
end)

os.exit(T.run() and 0 or 1)
