-- DEAD SIGNAL — réglages (settings.lua, options_menu.lua) : valeurs par défaut, effet sur le
-- jeu, enregistrement, fenêtre et pannes. Le menu du jeu est imité.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local settings = require('scripts/settings')
local config = require('scripts/config')
local wave_director = require('scripts/wave_director')
local function check(name, cond) T.test(name, function() T.assertTrue(cond, name) end) end

local saved = {}
settings.reset({ storage = { read = function(id) return saved[id] end,
	write = function(id, v) saved[id] = v end } })

-- Par défaut : le mod comme avant.
for _, name in ipairs({ 'amputations', 'blood', 'count', 'alive', 'waveHealth', 'waveDamage', 'baseDamage' }) do
	check('par défaut 1 : ' .. name, settings.scale(name) == 1)
end
check('morsures : délais actuels', settings.biteSlower() == 1)

local cfg = {}
for k, v in pairs(config.waves) do cfg[k] = v end
cfg.countScale = function() return settings.scale('count') end
cfg.aliveScale = function() return settings.scale('alive') end
local budget, alive = wave_director.budgetForWave(cfg, 3), wave_director.maxAliveForWave(cfg, 3)
settings.set('nombre', 'plus')
check('plus de zombies par vague', wave_director.budgetForWave(cfg, 3) > budget)
check('plus de zombies à la fois', wave_director.maxAliveForWave(cfg, 3) > alive)
check('plafond absolu gardé', wave_director.maxAliveForWave(cfg, 1000) == cfg.maxAliveCap)
settings.set('nombre', 'moins')
check('moins de zombies', wave_director.budgetForWave(cfg, 3) < budget)
check('enregistré', saved.nombre == 'moins')

check('cycle', settings.cycle('morsures') == 'jamais' and settings.biteSlower() == nil)
check('valeur inconnue refusée', settings.set('gore', 'énorme') == false and settings.get('gore') == 'normal')
settings.reset({ storage = { read = function() error('illisible') end, write = function() error('plein') end } })
check('illisible : défaut', settings.get('gore') == 'normal')
check('non enregistrable : vaut pour la session', settings.set('gore', 'fort') and settings.get('gore') == 'fort')

-- L'onglet Commandes des Options -------------------------------------------
settings.reset({ storage = { read = function(id) return saved[id] end,
	write = function(id, v) saved[id] = v end } })
saved = { gore = 'reduit' } -- enregistré avant : repris tel quel
local registered, methods = {}, {}
_T = function(_, default) return default end
_S = function(v) return v end
love = { keyboard = { getKeyFromScancode = function(c) return c end, getScancodeFromKey = function(c) return c end } }
keyBinding = { commandNames = {}, assignedKeys = {}, bound = {} }
function keyBinding:getCommandKey(c) return self.bound[c] end
function keyBinding:getKeyDisplay(code) return 'Mouse ' .. code end
game = { worldObject = {}, UI_COLORS = { GENERIC_STAT_COLOR = 'c' } }
local function element(class)
	local e = { class = class }
	function e:setText(t) self.text = t end
	function e:setSize() end
	function e:setFont() end
	function e:setDepth() end
	function e:setParent(p) p.child = self end
	function e:positionElement() end
	function e:setCommand(c) self.command = c registered[self.class][1].updateKeyText(self) end
	return e
end
gui = { mouseKeys = { LEFT = 1 }, create = element,
	register = function(name, class, base) registered[name] = { class, base } end }
mainMenu = { optionWidth = 150, controlWidth = 530, controlHeight = 24,
	addControlElementMethod = function(_, fn) methods[#methods + 1] = fn end,
	createLabel = function(_, text) return element(text) end,
	addOptionCombo = function(_, text, _, panel) local h = { header = text } panel:addItem(h) return h end }

local zombie = true
package.loaded['scripts/zombie_state'] = { isActive = function() return zombie end }
local menu = require('scripts/options_menu')
local mod_keys = require('scripts/mod_keys')
package.loaded['scripts/cache_map'] = { findKey = function() return 'm', 'M' end }
package.loaded['scripts/guide_hud'] = { KEYS = { 'm', 'n' } }
check('branché sur les Options, sans bouton de menu', menu.install() and #methods == 1
	and registered[menu.SETTING][2] == 'Button' and registered[menu.KEY][2] == 'KeyBindingOption')

local function newPanel()
	local panel = { interactItems = {}, items = {} }
	function panel:addItem(item) self.items[#self.items + 1] = item end
	return panel
end

zombie, game.worldObject = false, nil
local empty = newPanel()
methods[1](empty)
check('hors mode zombie : rien', #empty.items == 0)

zombie = true
local panel = newPanel()
methods[1](panel)
check('en-têtes, réglages et touches', #panel.items == #settings.LIST + #mod_keys.LIST + 2
	and panel.items[1].header == 'DEAD SIGNAL')
check('manette : les réglages seulement', #panel.interactItems == #settings.LIST)
local gore = panel.interactItems[2]
check('valeur enregistrée reprise', gore.text == 'reduced'
	and panel.items[3].class:find('right away', 1, true) ~= nil)
registered[menu.SETTING][1].onClick(gore, 0, 0, 1)
check('clic : valeur suivante enregistrée', saved.gore == 'normal' and gore.text == 'normal')

local function keyButton(i) return panel.items[#settings.LIST + 1 + i].child end
check('touche d’origine affichée', keyButton(1).text == 'T' and keyButton(3).text == 'U' and keyButton(4).text == 'M')
check('nom pour la fenêtre d’attribution', keyBinding.commandNames.ds_turret_place:find('Dead Signal', 1, true))
check('rien n’est attribué d’office', next(keyBinding.bound) == nil and mod_keys.matches('place', 't'))
keyBinding.bound.ds_turret_place = 'g'
keyButton(1):setCommand('ds_turret_place')
check('réattribuée : la nouvelle seule agit', keyButton(1).text == 'G' and mod_keys.matches('place', 'g')
	and not mod_keys.matches('place', 't'))
keyBinding.bound.ds_turret_place = false -- effacée
check('effacée : retour à la touche d’origine', mod_keys.matches('place', 't'))

gui.create = function() error('gui cassée') end
check('panne : les Options restent', pcall(methods[1], newPanel()))
mainMenu = nil
check('sans menu : rien, pas de plantage', menu.install() == false)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
