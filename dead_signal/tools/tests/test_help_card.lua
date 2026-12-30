-- DEAD SIGNAL — la fiche « Aide des touches » (help_card.lua, help_sheet.lua) avec la fiche
-- du mod Drone : une seule touche, une seule fenêtre, vraies touches, AZERTY, manette, pannes.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local function check(name, cond) T.test(name, function() T.assertTrue(cond, name) end) end

local function read(path) local f = assert(io.open(path)) local s = f:read('*a') f:close() return s end
check('help_card identique dans les deux mods', read('../../files/scripts/help_card.lua')
	== read('../../../drone/files/scripts/help_card.lua'))

-- Le jeu imité ----------------------------------------------------------------
local frames, handlers, buttons, rows, scrolls, keyboard = 0, {}, {}, {}, {}, true
local classes, methods, held = {}, {}, {}
local function element(class)
	local e = { class = class, rawH = 540 }
	for _, name in ipairs({ 'setSize', 'setFont', 'setTitle', 'setPos', 'setAdjustElementSize', 'setCanHover',
		'setAdjustElementPosition', 'setSpacing', 'setPadding', 'addDepth', 'setAnimated', 'setAlphaTarget',
		'center', 'bringUp', 'setDepth', 'setParent', 'positionElement' }) do e[name] = function() end end
	function e:setText(t) self.text = t end
	function e:scroll(v) scrolls[#scrolls + 1] = v end
	function e:kill()
		if self.dead then return end
		self.dead = true
		if self.onKill then self:onKill() end
	end
	if class == 'ModHelpOptionsButton' then buttons[#buttons + 1] = e end
	return e
end
game = { UI_COLORS = {}, worldObject = {} }
_S = function(v) return v end
_T = function(id, default) return default end
gui = { mouseKeys = { LEFT = 1 }, create = element,
	register = function(name, class, base) classes[name] = { class, base } end }
mainMenu = { addOptionCombo = function(_, text, key) rows[#rows + 1] = { text = text, key = key and key.text } return {} end,
	createLabel = function(_, text) return { text = text, setCanHover = function() end, positionElement = function() end } end,
	addControlElementMethod = function(_, fn) methods[#methods + 1] = fn end,
	addIngameMenuCreator = function() error('plus de bouton de menu pause') end,
	optionWidth = 150, controlWidth = 530, controlHeight = 24,
	getIngameMenuCreated = function() return false end,
	setIngameMenuCreated = function(token, state) held[token] = state or nil end }
mouseVisibilityHandler = { addForceShower = function() end, removeForceShower = function() end }
local first
frameController = { getFrameCount = function() return frames end, push = function(_, f) first = f end }
dialogueHandler = { isActive = function() return false end }
cutscene = { state = { getCutscene = function() end } }
inputService = { addHandler = function(_, h, depth) handlers[#handlers + 1] = { h = h, depth = depth } end,
	removeHandler = function() end, isKeyboard = function() return keyboard end }
-- Clavier AZERTY : la position « w » porte le Z, la position « a » le Q.
love = { keyboard = { getKeyFromScancode = function(c) return ({ w = 'z', a = 'q', m = ',' })[c] or c end,
	getScancodeFromKey = function(c) return c end } }
keyBinding = { COMMANDS = { UP = 'up', LEFT = 'ml', DOWN = 'dn', RIGHT = 'mr', MELEE = 'melee' },
	DEFAULT_KEYS = { up = 'w', ml = 'a', dn = 's', mr = 'd', melee = 'c' }, assignedKeys = {}, bound = {} }
for command, key in pairs(keyBinding.DEFAULT_KEYS) do keyBinding.bound[command] = key end
function keyBinding:addCommandName() end
function keyBinding:getCommandKey(c) return self.bound[c] end
function keyBinding:attemptBind(key, c) self.bound[c] = key self.assignedKeys[key] = c end
function keyBinding:getNiceCommandKey(c) return 'PAD ' .. c end
function keyBinding:getKeyDisplay(code) return 'Mouse ' .. code end

local help = require('scripts/help_card')
help.install(require('scripts/help_sheet'))
-- Le Drone, chargé ensuite avec sa propre copie du fichier.
local droneHelp = assert(loadfile('../../../drone/files/scripts/help_card.lua'))()
droneHelp.install({ id = 'drone', order = 2, title = function() return 'Drone' end,
	rows = function(h) return { { 'Vol' }, { 'Voler', h.list('UP', 'LEFT'), 'stick' } } end })

check('un seul gestionnaire et une seule ligne dans les Options', #handlers == 1 and #methods == 1)
check('touche P', keyBinding.bound[help.COMMAND] == 'p')
local h = handlers[1].h
local function press(k) return h.handleKeyPress(h, k) end

check('P ouvre', press('p') and first ~= nil and not first.dead)
local function find(text) for _, r in ipairs(rows) do if r.text:find(text, 1, true) then return r end end end
check('les deux fiches', find('Dead Signal') and find('Drone'))
check('auteur de la musique cité (CC-BY)', find('Dark Ambience Loop (CC-BY 3.0)').key == 'Iwan Gabovitch')
check('AZERTY', find('Voler').key == 'Z Q')
check('commande réattribuable', find('Bitten').key == 'C')
check('jeu en pause', next(held) ~= nil)
check('flèches : défiler, touches retenues', press('down') and scrolls[1] == help.SCROLL and press('z'))
check('Échap ferme et rend la pause', press('escape') and first.dead and next(held) == nil)
check('autre touche laissée au jeu', press('z') == false)

local panel = { interactItems = {}, items = {} }
function panel:addItem(item) self.items[#self.items + 1] = item end
frames = 1 -- la fenêtre des Options est ouverte
methods[1](panel)
local open = panel.interactItems[1]
check('Options : la ligne de la fiche', panel.items[1].text == 'Controls help (mods)' and open == buttons[1])
first = nil
classes.ModHelpOptionsButton[1].onClick(open, 0, 0, 1)
check('son bouton ouvre la fiche par-dessus les Options', first ~= nil and not first.dead)
press('escape')
frames = 0

keyboard, rows = false, {}
press('p')
check('manette : ses boutons', find('Bitten').key == 'X' and find('Voler').key == 'stick')
check('manette : croix', h.onJoyPress(h, 'dpup'))
check('manette : B ferme', h.onJoyPress(h, 'b') and first.dead)
keyboard = true

frames = 1
check('une autre fenêtre : rien', press('p') == false)
frames = 0
mapEditor = { isActive = function() return true end }
check('éditeur de carte : rien', press('p') == false)
mapEditor = nil

local create = gui.create
gui.create = function() error('gui cassée') end
check('panne : ni plantage ni pause gardée', press('p') == false and next(held) == nil)
gui.create = create
check('panne de la ligne des Options : rien', pcall(methods[1], {}))

T.run()
os.exit(T.failCount == 0 and 0 or 1)
