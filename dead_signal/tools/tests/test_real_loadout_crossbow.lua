-- DEAD SIGNAL — l'écran de choix d'équipement et de modification du jeu, VRAI code (bytecode
-- extrait), ouvert avec l'arbalète et chacun de ses accessoires : catégories, survols, pose,
-- retrait, achat, préréglages. Seuls l'interface (gui), le son et le monde sont imités.
-- Sans _reference/game_extracted, le test est sauté.
local DIR = (arg[0]:match('^(.*)/') or '.') .. '/'
local ROOT = DIR .. '../../../_reference/game_extracted/'
local MOD = DIR .. '../../files/'
local probe = io.open(ROOT .. 'game/weapons/weapon.lua', 'rb')
if not probe then print('SAUTE : code du jeu absent') os.exit(0) end
probe:close()

local meta = {}
local function inert(n) return setmetatable({ __name = n }, meta) end
function meta.__index(t, k)
	if type(k) == 'number' then return nil end
	local v = inert((rawget(t, '__name') or '') .. '.' .. tostring(k)); rawset(t, k, v); return v
end
function meta.__call() return inert('call') end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__unm', '__mod', '__pow' }) do
	meta[op] = function() return 0 end
end
meta.__lt = function() return false end
meta.__le = meta.__lt
meta.__concat = function() return '' end

local env = {}
setmetatable(env, { __index = function(t, k)
	local v = _G[k]
	if v == nil then v = inert(k); rawset(t, k, v) end
	return v
end })
env._G = env
local cmt = {}
function cmt.__mul(c) return c end
cmt.__add, cmt.__sub, cmt.__div = cmt.__mul, cmt.__mul, cmt.__mul
cmt.__index = { unpack = function(c) return c.r, c.g, c.b, c.a end,
	duplicate = function(c) return env.color(c.r, c.g, c.b, c.a) end, lerp = function() end }
env.color = function(r, g, b, a) return setmetatable({ r = r, g = g, b = b, a = a or 255 }, cmt) end
env._T = function(_, f) return f end
env.print = function() end
env._format = function() return '' end
env._format2 = env._format
local function num(f) return function(...)
	local t = {}
	for i = 1, select('#', ...) do local v = select(i, ...) t[i] = type(v) == 'number' and v or 0 end
	return f(unpack(t))
end end
env.math = setmetatable({ max = num(math.max), min = num(math.min), ceil = num(math.ceil),
	floor = num(math.floor), rad = num(math.rad), sin = num(math.sin), cos = num(math.cos),
	tau = 2 * math.pi, hpi = math.pi / 2, randomf = function(a) return a end,
	dist = function() return 0 end, magnitude = function() return 0 end,
	approach = function(a) return a end, clamp = function(v) return v end,
	round = function(v) return v end }, { __index = math })
env.table = setmetatable({ clear = function(t) for k in pairs(t) do t[k] = nil end end,
	clearArray = function(t) for i = #t, 1, -1 do t[i] = nil end end, removeObject = function() end,
	find = function() end, copy = function(t) return t end }, { __index = table })
env.string = setmetatable({ replaceAllCharacters = function(s) return s end, comma = tostring,
	easyformatbykeys = function(s) return s end }, { __index = string })
local function chunk(path) local f = assert(loadfile(path)) setfenv(f, env) return f() end
env.require = function(n)
	local f = loadfile(ROOT .. n .. '.lua')
	if f then setfenv(f, env) return f() end
	if n:match('^localization/') or n:match('^scripts/') then return chunk(MOD .. n .. '.lua') end
	return inert(n)
end

-- ---------------------------------------------------------------------------
-- Interface imitée : les classes des écrans sont les vraies, leurs ancêtres non.
-- ---------------------------------------------------------------------------
local classes, live, TEXT = {}, {}, {}
local FONT = { getWidth = function(_, t) return #tostring(t) * 6 end, getHeight = function() return 12 end,
	getTextHeight = function() return 12 end }
env.fonts = { get = function() return FONT end }
string.countlines = function(s) return select(2, s:gsub('\n', '')) + 1 end

local Widget = { totalHeight = 12, lineHeight = 12, w = 0, h = 0, x = 0, y = 0, localX = 0, localY = 0, rawW = 0, rawH = 0, text = '',
	textSideSpacing = 0, textWidth = 60, textHeight = 12, textX = 0, textY = 0, fontHeight = 12,
	weaponFontHeight = 12, ammoFontHeight = 12, scaleX = 1, scaleY = 1,
	font = FONT, fontObject = FONT, weaponFont = FONT, ammoFont = FONT }
Widget.textColors = setmetatable({}, { __index = function() return env.color(1, 1, 1) end })
-- Commandes d'affichage sans effet ; toute autre méthode absente fait échouer le test.
local NOOP = {}
for verb in ([[set add kill update remove queue adjust tie invalidate wrap hide show bring disable
	enable layout tween push scroll hover do apply center attempt create reset draw fill size setup
	position width post select assign move lock mark use height start stop allocate deallocate release]]):gmatch('%S+') do NOOP[verb] = true end
local ZERO = { getW = true, getH = true, getX = true, getY = true, getWidth = true, getHeight = true }
local function zero() return 0 end
local function nothing() end
setmetatable(Widget, { __index = function(_, k)
	if type(k) ~= 'string' then return nil end
	if ZERO[k] then return zero end
	if NOOP[k:match('^%l+')] then return nothing end
end })
local function struct() return { width = 0, height = 12, x = 0, y = 0, lineCount = 1, lineHeight = 12, totalHeight = 12, textWidth = 60, textHeight = 12, height = 12, width = 60 } end
function Widget:addText(t) TEXT[#TEXT + 1] = tostring(t) return struct() end
function Widget:setText(t) TEXT[#TEXT + 1] = tostring(t) end
function Widget:setFont(f) self.font = f end
function Widget:getFont() return FONT end
function Widget:create() end
function Widget:getParent() return self.parent end
function Widget:getChildren() self.children = self.children or {} return self.children end
function Widget:addChild(c) c.parent = self table.insert(self:getChildren(), c) end
function Widget:onMouseEntered() end
function Widget:onMouseLeft() end
function Widget:setSize(w, h) self.w, self.h, self.rawW, self.rawH = w or 0, h or 0, w or 0, h or 0 if self.onSizeChanged then self:onSizeChanged() end end
function Widget:setWidth(w) self:setSize(w, self.h) end
function Widget:setHeight(h) self:setSize(self.w, h) end
function Widget:isMouseOver() return false end
function Widget:isValid() return not self.dead end
function Widget:kill() self.dead = true end
function Widget:removeScaler(v) return v or 0 end
function Widget:getPos() return 0, 0 end
function Widget:getSize() return 0, 0 end
function Widget:addItem(item) self.items = self.items or {} table.insert(self.items, item) end
function Widget:removeAllItems()
	for _, item in ipairs(self.items or {}) do item.dead = true end
	self.items = {}
end
function Widget:getItems() self.items = self.items or {} return self.items end

Widget.parent = Widget
local function classOf(name)
	if not classes[name] then classes[name] = setmetatable({}, { __index = Widget }) end
	return classes[name]
end
local function panel() return env.gui.create('Panel') end
env.gui = {
	register = function(name, class, base)
		local parent = base and classOf(base) or Widget
		class.baseClass = parent
		local c = classOf(name)
		for k, v in pairs(class) do c[k] = v end
		setmetatable(c, { __index = parent })
	end,
	create = function(name, parent)
		local class = classOf(name)
		local o = setmetatable({ class = name }, { __index = class })
		o.parent = parent
		if parent and parent.getChildren then table.insert(parent:getChildren(), o) end
		if name == 'ScrollbarPanel' then
			o.btnGrip, o.btnUp, o.btnDown, o.backPanel, o.gripBack = panel(), panel(), panel(), panel(), panel()
		end
		if class.init then class.init(o) end
		if o.initVisual then o:initVisual() end
		live[#live + 1] = o
		return o
	end,
	mouseKeys = { LEFT = 1, RIGHT = 2 },
	SIDES = inert('SIDES'), getClassTable = classOf,
	elementHovered = nothing, removeElement = nothing, setElementHovered = nothing,
}
-- Les événements du jeu, délivrés aux éléments vivants qui les demandent.
env.events = {
	new = function() return {} end,
	fire = function(_, event, ...)
		for _, o in ipairs({ unpack(live) }) do
			for _, wanted in ipairs(not o.dead and o.CATCHABLE_EVENTS or {}) do
				if wanted == event then o:handleEvent(event, ...) break end
			end
		end
	end,
	addReceiver = nothing, addDirectReceiver = nothing, removeReceiver = nothing,
}

local function of(name)
	local found = {}
	for _, o in ipairs(live) do if o.class == name and not o.dead then found[#found + 1] = o end end
	return found
end

-- ---------------------------------------------------------------------------
-- Jeu : armes et arbalète réelles, puis le menu et les écrans réels
-- ---------------------------------------------------------------------------
function env.table.find(t, o) for i, v in ipairs(t) do if v == o then return i end end end
function env.table.removeObject(t, o) local i = env.table.find(t, o) if i then table.remove(t, i) end end
env.require('game/weapons/weapon')
local languages = {}
env.translation = { addBulk = nothing }
env.spritesheetParser = { parse = nothing }
env.objects = { registerNew = nothing, categorize = nothing }
env.scrW, env.scrH = 1920, 1080
env._S = function(v) return v or 0 end
env._SH = env._S
local money, usesMoney, bought = 100000, false, {}
env.game = {
	EVENTS = {}, enableModule = nothing,
	UI_COLORS = setmetatable({}, { __index = function() return env.color(1, 1, 1) end }),
	getCampaignData = function() return nil end,
	getUsesMoney = function() return usesMoney end,
	hasMoney = function(a, b) return money >= (tonumber(b) or tonumber(a) or 0) end,
	buyWeaponMod = function(id)
		local price = env.weapons.registeredModsByID[id]:getPrice()
		if money < price then return false end
		bought[#bought + 1] = id return true
	end,
	playerActor = inert('playerActor'),
	difficulty = setmetatable({ getDamageTakenMultiplier = function() return 1 end }, meta),
	worldObject = { getShellCasingBuffer = function() return {} end,
		getBulletBuffer = function() return {} end, setLoadoutMenuOpen = nothing,
		getWeaponOverride = nothing },
}
local bow = chunk(MOD .. 'scripts/crossbow.lua')
assert(bow.install())
-- Comme game.lua une fois toutes les armes connues : maximums des barres de statistiques.
env.objects.getClassData = function() return inert('classData') end
env.weapons:buildWeaponStatLists()
env.require('game/loadout_selection_menu')
env.require('game/gui/hud/hud_weapon_selection')
for _, dir in ipairs({ 'game/gui/loadout', 'game/gui/loadout/weapon_attachments' }) do
	for file in io.popen('ls ' .. ROOT .. dir .. '/*.lua'):lines() do
		env.require(file:sub(#ROOT + 1, -5))
	end
end
local menu = env.loadoutSelectionMenu

local presets = {}
env.game.playthrough = {
	getModUnlocked = function() return true end, getFact = nothing,
	getWeaponUnlocked = function() return true end, getUsesMoney = function() return usesMoney end,
	hasMoney = function(_, price) return money >= price end, getMoney = function() return money end,
	getPendingMoney = function() return 0 end,
}
env.game.campaign = {
	getLoadoutWeaponList = function()
		return { [env.weapons.TYPES.PRIMARY] = { 'ds_crossbow' }, [env.weapons.TYPES.SECONDARY] = {} }
	end,
	getLoadoutArmorList = function() return {} end,
}
env.armor = inert('armor')
env.armor.registeredVisible = {}

env.weapons.grabUID = function() return 1 end
env.weapons.getObjectByID = nothing
env.weapons.wepObjs = {}
for _, data in pairs(env.weapons.registeredByID) do
	data.prepareMuzzleflashShadows, data.setupBulletBuffer = nothing, nothing
	data.muzzleShadowsTime, data.stopMuzzleLight = 0, nothing
end
classOf('LoadoutFrame').getArmorElements = function() return { panel() } end
classOf('LoadoutFrame').getSlotItems = function() return { panel() } end
classOf('LoadoutFrame').useFirstSlot = nothing

env.UNLOCK_WEAPON_MODS, env.DEBUG_MODE = false, false
local fail = 0
cmt.__index.unpackNormalized = function(c) return c.r / 255, c.g / 255, c.b / 255, (c.a or 255) / 255 end
local function try(label, f)
	local ok, err = xpcall(f, debug.traceback)
	if ok then print('ok   ' .. label) else fail = fail + 1 print('ECHEC ' .. label .. '\n' .. tostring(err)) end
	return ok
end

try('menu : initialisation', function() menu:init() end)
menu.getLoadoutSlotData = function() return {} end
menu.calculateNoiseFactor = nothing
menu.highestNoise, menu.totalNoise, menu.mobility = 1, 0, 0
menu.dsFreeMods = true
try('choix d’équipement : ouverture', function() menu:createLoadoutMenu() end)
local weapon = env.weapons:instantiate('ds_crossbow')
if not try('modifier l’arme : ouverture (le plantage du 30759:234)', function() menu:switchToCustomization(weapon) end) then
	os.exit(1)
end


local record = env.require('game/playthrough_record')
for name, method in pairs(record) do
	if type(method) == 'function' and name:match('Preset') then env.game.playthrough[name] = method end
end
setmetatable(env.game.playthrough, { __index = record })
env.game.playthrough.resetOccurences = nothing
-- Comme au début d'une partie : des préréglages vides pour chaque arme connue.
record.init(env.game.playthrough)
env.game.campaign.onModUnlocked = nothing
env.game.campaign.getWeaponLocked = nothing
env.game.playthrough.getWeaponLocked = nothing
assert(env.game.playthrough.presets.ds_crossbow, 'préréglages absents pour l’arbalète')
local mods = env.require('scripts/crossbow_mods')
local handler = of('LoadoutModHandlerPanel')[1]
local function has(id)
	for _, m in ipairs(menu.modWeaponInst.mods or {}) do if m.id == id then return true end end
	return false
end
for i, category in ipairs(of('LoadoutModCategory')) do
	try('catégorie ' .. i, function()
		category:onMouseEntered() category:onMouseLeft() category:onClick(0, 0, 1)
		category:updateSprites()
	end)
	for _, el in ipairs(of('LoadoutModElement')) do
		local id = el.modData.id
		try('accessoire ' .. id, function()
			TEXT = {}
			el:onMouseEntered()
			el:onClick(0, 0, 1) assert(has(id), 'non posé')
			el:onMouseEntered()
			el:onClick(0, 0, 2) assert(not has(id), 'non retiré')
		end)
	end
end

local function install(ids)
	local inst = menu:getModWeaponInstance()
	for _, el in ipairs(ids) do menu:setModState('ds_crossbow', el, true) end
end
try('préréglages : écran de sauvegarde', function()
	menu:switchToCustomization(weapon)
	install({ 'ds_xbow_scope', 'ds_xbow_heavy_string', 'ds_xbow_broadhead' })
	env.mapEditor = { isActive = function() return false end }
	menu.loadoutFrame.getActiveSlotWeapon = function() return weapon end
	menu:verifyPresetWeapons('ds_crossbow')
	local open = of('LoadoutOpenPresetSaving')[1]
	for _, id in ipairs({ 'ds_xbow_scope', 'ds_xbow_heavy_string', 'ds_xbow_broadhead' }) do weapon:addMod(env.weapons.initWeaponMod(id)) end
	local g = menu:getModWeapon()
	open:onClick(0, 0, 1)
	assert(#of('LoadoutModPresetSave') == 5, 'cinq préréglages attendus')
end)
local function preset(k) return env.game.playthrough:getWeaponPreset('ds_crossbow', k) end
for k, v in ipairs(of('LoadoutModPresetSave')) do
	try('préréglage ' .. k .. ' : sauver, survoler, supprimer', function()
		v:onMouseEntered() v:onClick(0, 0, 1) assert(#preset(k).mods == 3, 'non sauvé : ' .. #preset(k).mods)
		v:onMouseEntered() v:onMouseLeft()
		if k > 2 then v:onClick(0, 0, 2) assert(#preset(k).mods == 0, 'non supprimé') end
	end)
end
for k, v in ipairs(of('LoadoutModPreset')) do
	try('préréglage ' .. k .. ' sur l’écran d’équipement : survoler, appliquer, réécrire', function()
		menu:verifyPresetWeapons('ds_crossbow')
		TEXT = {}
		v:onMouseEntered() v:onClick(0, 0, 1) v:onMouseLeft()
		if k <= 2 then
			assert(#menu:getModWeaponInstance():getMods() == 3, 'préréglage non appliqué')
		end
		v:onMouseEntered() v:onClick(0, 0, 2) v:onMouseLeft()
	end)
end
try('préréglages : au clavier (cycle)', function()
	for _, p in ipairs(of('LoadoutPresetHandlerPanel')) do p:cyclePreset(1) p:selectActivePreset() end
end)
try('préréglages : relus d’une sauvegarde de partie', function()
	local saved = env.game.playthrough:savePresets()
	for _, list in pairs(env.game.playthrough.presets) do for _, p in ipairs(list) do p.mods, p.ammo = {}, nil end end
	env.game.playthrough:loadPresets(saved)
	assert(#preset(1).mods == 3, 'préréglage perdu')
end)

try('retours : catégories, modification', function()
	for _, n in ipairs({ 'LoadoutBackToCategory', 'LoadoutBackToModding' }) do
		for _, b in ipairs(of(n)) do b:onMouseEntered() b:onClick(0, 0, 1) b:onMouseLeft() end
	end
end)
try('navigation au clavier dans les accessoires', function()
	menu:switchToCustomization(weapon)
	local h = of('LoadoutModHandlerPanel')[1]
	for _ = 1, 6 do h:cycleCategory(1) h:cycleWeaponMod(1) h:attemptInteractWeaponMod() end
	h:cycleCategory(-1) h:switchToCategories()
end)
try('descriptions des accessoires affichées', function()
	local stats = of('LoadoutModStats')[1]
	for _, spec in ipairs(mods.LIST) do
		TEXT = {}
		stats:setModData(env.weapons.registeredModsByID[spec.id])
		stats:setupModText()
		assert(table.concat(TEXT, '|'):find(spec.en[2], 1, true), spec.id .. ' : ' .. table.concat(TEXT, '|'))
	end
end)

for _, spec in ipairs(mods.LIST) do
	try('achat payant ' .. spec.id, function()
		menu.dsFreeMods, usesMoney, money = false, true, 100000
		menu:switchToCustomization(env.weapons:instantiate('ds_crossbow'))
		local h = of('LoadoutModHandlerPanel')[1]
		env.game.playthrough.getModUnlocked = nil
		env.game.playthrough.money = 100000
		env.weapons.registeredModsByID[spec.id].universalUnlock = false
		for _, category in ipairs(of('LoadoutModCategory')) do
			category:onClick(0, 0, 1)
			for _, el in ipairs(of('LoadoutModElement')) do
				if el.modData.id == spec.id then
					el:onMouseEntered()
					money = 0
					el:onKeyPress(menu.PURCHASE_MOD_BUTTON)
					assert(not el.modData:getIsUnlocked(menu:getModWeaponInstance()), 'acheté sans argent')
					money = 100000
					el:onKeyPress(menu.PURCHASE_MOD_BUTTON)
					el:onMouseEntered()
					assert(el.modData:getIsUnlocked(menu:getModWeaponInstance()), 'non débloqué')
					assert(env.game.playthrough.money == 100000 - spec.price, 'débit : ' .. env.game.playthrough.money)
					return
				end
			end
		end
		error('élément introuvable')
	end)
end
menu.dsFreeMods, usesMoney, money = true, false, 100000

-- Cartes du mod : rien n'a été acheté ni débloqué, le clic suffit quand même.
try('cartes du mod : accessoire offert posé d’un clic, sans achat préalable', function()
	env.game.playthrough.unlockedMods = {}
	env.game.playthrough.getModUnlocked = nil
	for _, spec in ipairs(mods.LIST) do
		menu:switchToCustomization(env.weapons:instantiate('ds_crossbow'))
		for _, category in ipairs(of('LoadoutModCategory')) do
			category:onClick(0, 0, 1)
			for _, el in ipairs(of('LoadoutModElement')) do
				if el.modData.id == spec.id then el:onClick(0, 0, 1) end
			end
		end
		local posed = false
		for _, m in ipairs(menu:getModWeaponInstance():getMods()) do posed = posed or m.id == spec.id end
		assert(posed, spec.id .. ' non posé')
		menu:setModState('ds_crossbow', spec.id, false)
	end
end)



local data = env.weapons.registeredByID.ds_crossbow
try('liste des armes : arbalète, infobulle, choix, modification', function()
	menu.getLoadoutSlotType = function() return 1 end
	local el = env.gui.create('LoadoutWeaponSelection')
	el.weaponKey = env.weapons.TYPES.PRIMARY
	el:setSize(200, 60)
	el:setWeapon(data, true)
	el.displayValid = true -- posé par le moteur quand l'élément devient visible
	el:createStatDisplays() -- fait par LoadoutFrame à la construction de la liste
	TEXT = {}
	el:onMouseEntered() el:createDescbox() el:onMouseLeft()
	el:onClick(0, 0, 1) el:onClick(0, 0, 1) el:onClick(0, 0, 2)
	el:attemptModifyWeapon() el:attemptBuy()
end)
try('emplacement d’équipement : arbalète, infobulle, accessoires', function()
	local slot = env.gui.create('LoadoutWeaponSlot')
	slot:setSize(200, 60)
	slot:setFrame(menu.loadoutFrame) slot:setWeaponType(env.weapons.TYPES.PRIMARY) slot:setEnumeration(1)
	local inst = env.weapons:instantiate('ds_crossbow')
	for _, id in ipairs({ 'ds_xbow_scope', 'ds_xbow_dampers', 'ds_xbow_cam_limbs', 'ds_xbow_padded_stock',
		'ds_xbow_steel_bolts' }) do inst:addMod(env.weapons.initWeaponMod(id)) end
	slot:setWeapon(inst)
	slot:onMouseEntered() slot:createDescbox() slot:onMouseLeft() slot:updateActive()
	for _, b in ipairs(of('LoadoutModWeaponButton')) do b:onClick(0, 0, 1) end
end)
try('munition ds_bolt : infobulles et catégorie', function()
	local bolt = env.ammo.registeredByID.ds_bolt
	local box = panel()
	bolt:setupDescbox(box, 200)
	bolt:fillAmmoDescTable(data)
	bolt:getDisplayMenu() bolt:getDisplayMenuFull() bolt:getDescription() bolt:getSwitchDisplay()
	local el = env.gui.create('LoadoutCalibersDisplay')
	el:setSize(200, 60)
end)

-- Icône de l'arme montée : le VRAI compositeur du jeu (weapon.lua), avec les quads de l'atlas
-- du mod et un love.graphics qui note ce qui est dessiné.
try('icône composée : accessoires dessinés à la pose, retirés au retrait', function()
	local quads = {}
	for line in io.lines(MOD .. 'textures/weapons/ds_crossbow.txt') do
		local name, x, y, w, h = line:match('^(%S+) = (%d+) (%d+) (%d+) (%d+)')
		local quad = { name = name, getUV = function() return 0, 0 end }
		quads[name] = { texture = name, quad = quad, w = tonumber(w), h = tonumber(h) }
	end
	local drawn, built, gone = {}, 0, 0
	local function canvas(w, h)
		return { setFilter = function() end, release = function() end,
			getWidth = function() return w end, getHeight = function() return h end }
	end
	local keptLove, keptLoader, keptDrawing, keptFire =
		env.love, env.quadLoader, env.GAME_DRAWING, rawget(env.events, 'fire')
	env.love = { graphics = setmetatable({
		newCanvas = canvas, newQuad = function() return { release = function() end } end,
		draw = function(texture, _, x, y)
			if type(texture) == 'string' then drawn[#drawn + 1] = { name = texture, x = x, y = y } end
		end,
	}, { __index = function() return function() end end }) }
	env.quadLoader = { allQuads = quads, getQuadStructure = function(_, name)
		return assert(quads[name], 'quad inconnu : ' .. tostring(name))
	end }
	env.GAME_DRAWING = true
	env.events.fire = function(_, event)
		if event == env.weapons.EVENTS.WEAPON_ICON_BUILT then built = built + 1 end
		if event == env.weapons.EVENTS.WEAPON_ICON_GONE then gone = gone + 1 end
	end
	local function names()
		local set = {}
		for _, d in ipairs(drawn) do set[d.name] = d end
		return set
	end

	local ok, err = pcall(function()
		local inst = env.weapons:instantiate('ds_crossbow')
		inst:prepareWeaponIcon()
		assert(not inst:getIconBuffer(), 'arme nue : icône composée inutile')
		local mounted = { 'ds_xbow_reddot', 'ds_xbow_heavy_string', 'ds_xbow_cam_limbs',
			'ds_xbow_padded_stock', 'ds_xbow_steel_bolts' }
		for _, id in ipairs(mounted) do inst:addMod(env.weapons.initWeaponMod(id)) end
		drawn, built = {}, 0
		inst:prepareWeaponIcon()
		assert(inst:getIconBuffer() and built == 1, 'icône non construite')
		local base = quads.hud_wep_ds_crossbow_idle
		local set = names()
		assert(set.hud_wep_ds_crossbow_idle, 'arme non dessinée')
		for _, id in ipairs(mounted) do
			for _, state in ipairs({ 'active', 'inactive', 'hover' }) do
				local d = assert(set['hud_' .. id .. '_' .. state], id .. ' absent (' .. state .. ')')
				local q = quads[d.name]
				assert(q.w == base.w and q.h == base.h, d.name .. ' : cadre différent de l’arme')
			end
		end
		for i = #inst:getMods(), 1, -1 do inst:removeMod(inst:getMods()[i]) end
		assert(#inst:getMods() == 0, 'accessoires non retirés')
		inst:prepareWeaponIcon()
		assert(not inst:getIconBuffer() and gone >= 1, 'icône montée restée après le retrait')

		-- Une vignette absente : l'arme reste nue, le menu ne plante pas.
		quads.hud_ds_xbow_scope_hover = nil
		inst:addMod(env.weapons.initWeaponMod('ds_xbow_scope'))
		inst:prepareWeaponIcon()
		assert(not inst:getIconBuffer(), 'composition tentée sans vignette')
	end)
	env.love, env.quadLoader, env.GAME_DRAWING, env.events.fire = keptLove, keptLoader, keptDrawing, keptFire
	assert(ok, err)
end)

print(fail == 0 and 'test_real_loadout_crossbow : OK' or('test_real_loadout_crossbow : ' .. fail .. ' échec(s)'))
os.exit(fail == 0 and 0 or 1)
