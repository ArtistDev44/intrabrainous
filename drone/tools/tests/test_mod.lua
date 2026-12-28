-- Le mod entier tel que le jeu le charge : main.lua, objet, menus, touche, boucle, dessin,
-- et la cohabitation avec Dead Signal (lu, jamais modifié).
local H = require('harness')
H.setup()

local realLoader = require
local loads = {}
-- Le chargeur du jeu relit le fichier à chaque require.
require = function(name)
	loads[name] = (loads[name] or 0) + 1
	package.loaded[name] = nil
	return realLoader(name)
end
-- Repartir de rien, comme au démarrage.
for name in pairs(package.loaded) do
	if name:match('^scripts/') or name:match('^localization/') then package.loaded[name] = nil end
end
npcStates.registeredByID.mod_drone_view = nil

local parsed, layers, renders, updates = {}, {}, {}, 0
spritesheetParser = { parse = function(_, path) parsed[#parsed + 1] = path end }
weapons = { STAT_IDS = { NOISECHANGE = { id = 'NOISECHANGE' }, SLOWDOWN = { id = 'SLOWDOWN' } },
	TYPES = { GADGET = 5 }, CATEGORIES = { MISC = 1 }, NOISE_CHANGE = { MISC = 0 },
	SLOWDOWN_CHANGE = { MISC = 0 }, MELEE = { BASE = {} }, registeredByID = {
		noisemaker = { keyType = 1, firemodes = { 'single' }, config = {}, worldScale = 0.5 },
		gadget_base = { save = function() return { id = 'mod_drone' } end, load = function() end,
			getLoadoutStatList = function(self) return self.loadoutStats end },
	} }
function weapons:register(data, base)
	setmetatable(data, { __index = base and self.registeredByID[base] })
	self.registeredByID[data.id] = data
end
local campaign = { list = { [5] = { 'noisemaker' }, [1] = { 'pistol' } }, locked = {}, added = 0 }
function campaign:getLoadoutWeaponList() return self.list end
function campaign:addLoadoutWeapon(t, id) table.insert(self.list[t], id) self.added = self.added + 1 end
function campaign:addLockedWeapon(id) self.locked[#self.locked + 1] = id end
game.getCampaignData = function() return campaign end
local menuSaw
-- Comme le jeu (game/gui/loadout/loadout_weapon_selection.lua, createStatDisplay) : un
-- élément par statistique, puis la hauteur du dernier est lue sans vérification.
local frameRemoved = 0
loadoutSelectionMenu = { createLoadoutMenu = function()
	menuSaw = game.campaign and game.campaign:getLoadoutWeaponList()
	for _, id in ipairs(menuSaw and menuSaw[5] or {}) do
		local weapon = weapons.registeredByID[id]
		if weapon and weapon.getLoadoutStatList then
			local children = {}
			for i, stat in ipairs(weapon:getLoadoutStatList()) do
				assert(stat.id, 'statistique inconnue')
				children[i] = { rawH = 10 }
			end
			local lastElem = children[#children]
			local _ = lastElem.rawH
		end
	end
end, _removeLoadoutFrame = function() frameRemoved = frameRemoved + 1 end }
local original = function() updates = updates + 1 return 'a', 'b' end
game.updateDynamicObjects = original
game.MAIN_FRAMEBUFFER_PRIORITY = 1000
priorityRenderer = { add = function(_, o, p) renders[o] = p end }
layerRenderer = { addLayer = function(_, l) layers[l] = true end }

-- Les invites de touches du jeu : tout existe et ne renvoie rien.
gui = { create = function() return setmetatable({ w = 100, h = 24, isValid = function() return true end },
	{ __index = function() return function() end end }) end }
game.addHUDElement = function() end
_S = function(v) return v end

-- Tout ce que le dessin appelle existe et ne renvoie rien.
local drawn = {}
love.graphics = setmetatable({ getWidth = function() return 1280 end, getHeight = function() return 720 end,
	getFont = function() return nil end, getShader = function() return nil end },
	{ __index = function(_, name) return function() drawn[name] = (drawn[name] or 0) + 1 end end })
fonts = { get = function() return { getWidth = function(_, s) return #s * 8 end } end }
local printed = {}
local realPrint = print
print = function(...) printed[#printed + 1] = table.concat({ ... }, ' ') end

dofile(DRONE_FILES .. '/main.lua')

local function errors()
	for _, line in ipairs(printed) do
		if line:match('ERREUR') or line:match('désactivé') or line:match('%[DRONE%] [^m]') then return line end
	end
end
H.eq(errors(), nil, 'demarrage sans erreur')
H.eq(loads['scripts/controller'], 1, 'require mis en cache')
H.check(weapons.registeredByID.mod_drone, 'objet enregistre')
H.check(weapons.registeredByID.mod_drone.worldScale, 'worldScale present')
H.eq(parsed[1], 'textures/drone_icons', 'planche')
local count = 0 for _ in pairs(H.registered) do count = count + 1 end
H.eq(count, 13, 'sons')
for _, def in pairs(H.registered) do
	local f = io.open(DRONE_FILES .. '/' .. def.sound[1], 'rb')
	H.check(f, 'fichier ' .. def.sound[1]) if f then f:close() end
end
H.eq(campaign.added, 0 + 1, 'ajoute une fois malgre la liste partagee')
H.eq(H.handlers[1][2], 200, 'profondeur avant le jeu (1)')

-- menu : Dead Signal prete une liste filtree a la campagne sur ses cartes
game.campaign = campaign
H.world.mapID = 'antidote'
local filtered = { [5] = { 'noisemaker' } }
local own = function() return filtered end
campaign.getLoadoutWeaponList = own
loadoutSelectionMenu:createLoadoutMenu()
H.check(menuSaw[5][2] == 'mod_drone', 'drone propose malgre le filtre')
H.eq(#filtered[5], 1, 'liste de Dead Signal intacte')
H.eq(campaign.getLoadoutWeaponList, own, 'fonction rendue')
H.check(H.world.overrides.mod_drone, 'gratuit sur antidote')
H.world.mapID = 'level1' H.world.overrides = {}
loadoutSelectionMenu:createLoadoutMenu()
H.check(not H.world.overrides.mod_drone, 'campagne : au prix normal')

-- une erreur due au drone ne plante pas le jeu : menu refait sans lui
local broken = weapons.registeredByID.mod_drone
local stats = broken.getLoadoutStatList
local asked = 0
-- passe la vérification préalable, puis casse dans le menu
broken.getLoadoutStatList = function() asked = asked + 1 return asked == 1 and { { id = 'x' } } or {} end
local fine = pcall(loadoutSelectionMenu.createLoadoutMenu, loadoutSelectionMenu)
H.check(fine, 'menu refait sans le drone')
H.eq(menuSaw[5][2], nil, 'drone retiré après l echec')
H.eq(frameRemoved, 1, 'cadre interrompu retire')
H.eq(campaign.getLoadoutWeaponList, own, 'fonction rendue apres echec')
broken.getLoadoutStatList = stats
printed = {}

-- touche : défaut, remappage sauvegardé, touche prise
H.eq(keyBinding.bound.mod_drone_toggle, 'n', 'N par defaut')
H.check(keyBinding.names.mod_drone_toggle, 'visible dans les options')
local bootstrap, controller = require('scripts/bootstrap'), package.loaded['scripts/controller']
controller = controller or require('scripts/controller')
-- ce que engine/key_binding relit d'une sauvegarde arrive avant les mods
keyBinding:attemptBind('h', 'mod_drone_toggle')
bootstrap.bindKey(controller, require('localization/texts'))
H.eq(keyBinding.bound.mod_drone_toggle, 'h', 'remappage garde')
keyBinding.bound.mod_drone_toggle, keyBinding.assignedKeys.h = nil, nil
keyBinding.assignedKeys.n = 'autre'
bootstrap.bindKey(controller, require('localization/texts'))
H.eq(keyBinding.bound.mod_drone_toggle, 'j', 'N prise : J')
keyBinding.bound.mod_drone_toggle, keyBinding.assignedKeys.j = nil, nil
keyBinding.assignedKeys.n = false
bootstrap.bindKey(controller, require('localization/texts'))
H.eq(keyBinding.bound.mod_drone_toggle, nil, 'N retiree par le joueur : respecte')
keyBinding:attemptBind('h', 'mod_drone_toggle')

-- boucle et dessin, dans les trois vues
local a, b = game.updateDynamicObjects(1 / 30)
H.check(a == 'a' and b == 'b' and updates == 1, 'boucle du jeu appelee et rendue')
local worldObject, layer = nil, next(layers)
for o, p in pairs(renders) do
	if p == 1005.8 then worldObject = o end
end
H.check(worldObject ~= nil, 'au-dessus du noir de Dead Signal')
local function tick(n)
	for _ = 1, n or 1 do
		H.advance(1 / 30) game.updateDynamicObjects(1 / 30)
		for o in pairs(renders) do o:draw() end
		layer:draw()
	end
end
H.check(not controller.keyPress('n'), 'ancienne touche libre')
H.check(controller.keyPress('h'), 'nouvelle touche')
tick(20) -- le lancement : la tablette, puis le drone, dessinés
H.check(controller.state.launch and (drawn.polygon or 0) + (drawn.rectangle or 0) > 0, 'lancement dessine')
tick(20)
local d = controller.state.drone
local z = H.npc(d.x + 100, d.y, 'ds_zombie_normal')
tick(3)
controller.keyPress('3')
H.mouseX, H.mouseY = z.x, z.y
tick() controller.mouseClick(2) tick()
H.check((drawn.line or 0) > 0 and (drawn.polygon or 0) > 0, 'noir, cadre et marques dessines')
controller.mouseClick(1) tick(20)
H.check(z.dead, 'attaque pendant le dessin')
for _, id in ipairs({ '4' }) do controller.keyPress(id) end
controller.mouseClick(1) tick(40)
H.eq(d.status, 'destroyed', 'explosion dessinee')
tick(40)
H.eq(errors(), nil, 'dessin sans erreur')

-- objet : sauvegarde avec l'arme
local weapon = setmetatable({ owner = H.player }, { __index = weapons.registeredByID.mod_drone })
local saved = weapon:save()
H.eq(saved.drone.status, 'destroyed', 'sauvegarde dans l arme')
controller.reset() weapon:load(saved) tick()
H.eq(controller.state.drone.status, 'destroyed', 'relu')
H.eq(weapon:getReserveText(), tostring(controller.state.drone.ammo), 'inventaire')

-- evenements
H.receivers[1][1]:handleEvent('menu') tick()
H.eq(controller.state.drone.ammo, 6, 'retour au menu : neuf')

-- les nouvelles capacités se dessinent : piratage, cocktail, armement, accroche
local function fresh(action)
	H.player:returnToNormal() controller.hardReset() H.world.npcs, H.cells = {}, {} tick(2) controller.keyPress('h') tick(40)
	controller.select(action) tick()
	return controller.state.drone
end
local e = fresh(5)
H.eq(e.status, 'flying', 'de nouveau en vol')
local lamp = { class = 'ceiling_lamp', x = e.x + 40, y = e.y, powered = true, enabled = true, lightCaster = {},
	disrupt = function(o) o.disrupted = true end, setDisruptTime = function() end,
	getCenter = function(o) return o.x, o.y end }
table.insert(H.world.objects, lamp) controller.state.devices = nil
H.mouseX, H.mouseY = lamp.x, lamp.y tick(2) controller.mouseClick(1) tick(20)
H.check(controller.state.hacking, 'piratage dessine')
tick(60) H.check(lamp.disrupted, 'piratage fini')
e = fresh(7) controller.mouseClick(1) tick(30)
H.eq(e.molotov, 2, 'sans feu dans ce faux jeu : cocktail rendu')
e = fresh(3)
z = H.npc(e.x + 90, e.y, 'ds_zombie_normal') z.viewAngle = 0
H.mouseX, H.mouseY = z.x, z.y tick(2) controller.mouseClick(2) controller.hover() tick(20)
H.check(e.sync, 'armement dessine')
e = fresh(6)
for row = 0, H.H - 1 do H.wall(math.floor(e.x / 16) + 1, row, 1) end
controller.state.map = nil controller.mouseClick(1) tick(60)
H.check(e.perch and e.status == 'hover', 'accroche dessinee')
local said = {}
for _, line in ipairs(printed) do if line:match('désactivé') or line:match('ERREUR') then said[#said + 1] = line end end
H.eq(said[1], nil, 'dessin des capacites sans erreur')
print = realPrint

-- Cohabitation avec Dead Signal, à partir de ses propres fichiers.
local ds = DRONE_FILES .. '/../../dead_signal/files/scripts/'
local function read(name) local f = io.open(ds .. name, 'r') if not f then return nil end
	local s = f:read('*a') f:close() return s end
if read('exploder.lua') then
	package.preload['scripts/log'] = function() return setmetatable({}, { __index = function() return function() end end }) end
	local exploder = dofile(ds .. 'exploder.lua')
	local types = { MELEE = 'melee', BULLET = 'bullet' }
	H.eq(exploder.hitKind(types, types.MELEE, H.player, nil), 'melee', 'DS : arc = desamorce')
	H.eq(exploder.hitKind(types, types.BULLET, H.player, nil), 'shot', 'DS : bombe = detonation')
	H.check(read('darkness.lua'):find("vanilla.id == 'player_viewing_camera'", 1, true), 'DS : noir retire en vol')
	local enemies = require('scripts/enemies')
	for _, kind in ipairs({ 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }) do
		H.eq(enemies.category({ class = 'ds_zombie_' .. kind }), kind, 'categorie ' .. kind)
		H.check(read('zombie_types.lua'):find('ds_zombie_', 1, true), 'DS : classes ds_zombie_*')
	end
	local lured = 0
	local hunter = { class = 'ds_zombie_normal', __dsSenses = false,
		setSightPos = function() lured = lured + 1 end }
	H.eq(enemies.lure(hunter, 1, 2), false, 'DS : un chasseur n\'est pas leurre')
	hunter.__dsSenses = true
	H.eq(enemies.lure(hunter, 1, 2), true, 'DS : aux aguets, il est leurre')
	H.eq(lured, 1, 'DS : un seul leurre')
else
	print('  (Dead Signal absent : cohabitation non verifiee)')
end
H.done('mod')
