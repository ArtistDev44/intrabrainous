-- L'état de pilotage face au vrai code de la caméra du jeu (bytecode de _reference) : le
-- jeu retire tous les états (redémarrage, chargement, menu) en les quittant sans successeur.
-- Sauté si le jeu extrait n'est pas là.
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
local CAMERA = DRONE_FILES .. '/../../_reference/game_extracted/game/player/states/player_viewing_camera.lua'
if not io.open(CAMERA, 'rb') then
	print('etat reel : jeu extrait absent, test saute')
	os.exit(0)
end
package.path = DRONE_FILES .. '/?.lua;' .. package.path

local passed, failed = 0, 0
love = { mouse = { getPosition = function() end } }
local realPrint = print
local function check(cond, label)
	if cond then passed = passed + 1 else failed = failed + 1 realPrint('  ECHEC ' .. label) end
end

local mt = {}
local function stub() return setmetatable({}, mt) end
mt.__index = function(t, k)
	if type(k) == 'number' then return nil end
	local v = stub() rawset(t, k, v) return v
end
mt.__call = function() return stub() end
setmetatable(_G, { __index = function(_, k) local v = stub() rawset(_G, k, v) return v end })

local states = {}
npcStates = { registeredByID = states }
function npcStates:registerNew(data, base)
	states[data.id] = data
	data.mtindex = { __index = data }
	if base then data.baseClass = states[base] setmetatable(data, states[base].mtindex) end
end
npcStates:registerNew({ id = 'player_main_state', onLeave = function() end, update = function() end })
npcAlertnessStates = { STATES = { IDLE = 1 } }
dofile(CAMERA)
local camera = states.player_viewing_camera
check(camera and camera.onLeave, 'vraie camera chargee')

local left, released = {}, 0
package.loaded['scripts/config'] = {}
package.loaded['scripts/controller'] = { STATE = 'mod_drone_view', state = {},
	onStateLeft = function(new) left[#left + 1] = new or 'aucun' end }
require('scripts/state').register()
local view = states.mod_drone_view
local actor = { getCenter = function() return 5, 6 end }
local function instance(class) return setmetatable({ actor = actor }, class.mtindex) end

local crashed = not pcall(camera.onLeave, instance(camera), nil)
check(crashed, 'la camera du jeu plante sans successeur (la panne signalee)')
local self = instance(view)
check(pcall(view.onLeave, self, nil), 'la vue du drone : quittee sans successeur, sans erreur')
check(left[1] == 'aucun' and self.id == 'mod_drone_view', 'le controleur est prevenu, l id rendu')
local snapped = false
check(pcall(view.onLeave, instance(view), { snapCamera = function() snapped = true end }), 'avec successeur')
check(snapped, 'la camera du jeu rend alors la vue')
local x, y = self:getBaseCameraPosition()
check(x == 5 and y == 6, 'drone oublie : la vue reste sur le personnage')
check(pcall(self.getLOSSetup, self) and pcall(self.handleCamera, self, 0.1), 'vision sans drone : sans erreur')

realPrint(string.format('etat reel : %d ok, %d echecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
