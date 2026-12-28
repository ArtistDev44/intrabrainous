-- DEAD SIGNAL — sa section de l'onglet Commandes des Options du jeu : les réglages
-- (scripts/settings.lua) et ses touches (scripts/mod_keys.lua). Aucun bouton de menu en plus.
--
-- API du jeu (game/main_menu/main_menu) : mainMenu:addControlElementMethod(fonction(panneau)),
-- appelée à chaque construction des Options (menu principal et pause), avant la liste des
-- touches du jeu ; addOptionCombo (en-tête) ; classe KeyBindingOption (ligne de touche native :
-- clic, fenêtre d'attribution, enregistrement par le jeu).
-- Chaque ligne est protégée : une panne laisse les Options du jeu intactes.
local settings = require('scripts/settings')
local help = require('scripts/help_card')
local mod_keys = require('scripts/mod_keys')
local zombie_state = require('scripts/zombie_state')

local options_menu = {}

options_menu.SETTING = 'DSSettingButton'
options_menu.KEY = 'DSKeyOption'

local TEXTS = {
	morsures = { { 'Morsures dans le dos', 'Bites from behind' },
		jamais = { 'jamais', 'never' }, rare = { 'rares', 'rare' }, normal = { 'normales', 'normal' },
		souvent = { 'fréquentes', 'frequent' } },
	champignons = { { 'Champignons des murs animés', 'Living wall fungus' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	lueurs = { { 'Champignons luisants dans le noir', 'Glowing fungus in the dark' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	feu = { { 'Le feu détruit la colonie', 'Fire destroys the colony' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	spores = { { 'Air toxique près des champignons', 'Toxic air near the fungus' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	mycelium = { { 'Mycélium qui écoute sous les pas', 'Mycelium that listens underfoot' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	cadavres = { { 'Cadavres qui se colonisent', 'Corpses overgrown by fungus' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	reveils = { { 'Morts au mur qui se réveillent', 'Wall corpses that wake up' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	visiere = { { 'Alertes de la visière et des lunettes', 'Visor and goggle warnings' },
		doux = { 'douces (peu de clignotements)', 'gentle (little flashing)' }, normal = { 'normales', 'normal' } },
	gore = { { 'Gore', 'Gore' },
		reduit = { 'réduit', 'reduced' }, normal = { 'normal', 'normal' }, fort = { 'fort', 'heavy' } },
	nombre = { { 'Nombre de zombies', 'Zombie count' },
		moins = { 'moins', 'fewer' }, normal = { 'normal', 'normal' }, plus = { 'plus', 'more' } },
	vagues = { { 'Difficulté des vagues', 'Wave difficulty' },
		facile = { 'facile', 'easy' }, normal = { 'normale', 'normal' }, difficile = { 'difficile', 'hard' } },
	base = { { 'Dégâts subis par la base', 'Damage to the base' },
		faibles = { 'faibles', 'low' }, normal = { 'normaux', 'normal' }, forts = { 'forts', 'high' } },
	traque = { { 'Infectés en traque (missions)', 'Infected that hunt you (missions)' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	ouie = { { 'Infectés qui chassent au bruit', 'Infected that hunt by ear' },
		non = { 'non', 'off' }, oui = { 'oui', 'on' } },
	dormeurs = { { 'Infectés endormis dans le décor', 'Sleeping infected in the scenery' },
		aucun = { 'aucun', 'none' }, normal = { 'normal', 'normal' }, beaucoup = { 'beaucoup', 'many' } },
	sourdineun = { { 'SOURDINE, chapitre 1', 'SOURDINE, chapter 1' },
		jeu = { 'difficulté du jeu', 'game difficulty' }, facile = { 'facile', 'easy' },
		normal = { 'normale', 'normal' }, difficile = { 'difficile', 'hard' } },
	guide = { { 'Début guidé', 'Guided start' }, propose = { 'proposé', 'offered' }, fait = { 'déjà vu', 'seen' } },
}
-- Les trois chapitres ont les mêmes valeurs.
for n, id in ipairs({ 'sourdinedeux', 'sourdinetrois' }) do
	local copy = { { 'SOURDINE, chapitre ' .. (n + 1), 'SOURDINE, chapter ' .. (n + 1) } }
	for value, pair in pairs(TEXTS.sourdineun) do
		if type(value) == 'string' then copy[value] = pair end
	end
	TEXTS[id] = copy
end

local WHEN = {
	scene = { 'à la prochaine étape', 'from the next step' },
	now = { 'tout de suite', 'right away' },
	next = { 'à la prochaine vague', 'from the next wave' },
	spawn = { 'aux prochains zombies', 'for new zombies' },
	newGame = { 'nouvelle partie', 'new game' },
}

local function dlog(msg) print('[DS] réglages : ' .. tostring(msg)) end

local function safely(what, fn, ...)
	local ok, value = pcall(fn, ...)
	if not ok then dlog(what .. ' : ' .. tostring(value)) end
	return ok and value
end

local function tr(pair) return help.helpers.tr(pair[1], pair[2]) end

--- Le libellé d'un réglage : « Gore (tout de suite) ».
function options_menu.label(entry)
	local text = tr(TEXTS[entry.id][1]) .. ' (' .. tr(WHEN[entry.when]) .. ')'
	-- un chapitre de SOURDINE déjà atteint le dit (le reprendre : Load map)
	local chapter = ({ sourdinedeux = 2, sourdinetrois = 3 })[entry.id]
	local ok, reached = pcall(function() return require('scripts/sourdine_progress').reached() end)
	if chapter and ok and reached >= chapter then text = text .. tr({ ' — atteint', ' — reached' }) end
	return text
end

function options_menu.value(entry) return tr(TEXTS[entry.id][settings.get(entry.id)]) end

--- La section n'a de sens qu'en mode Zombie : bouton du menu, ou partie avec un mutator.
function options_menu.shown()
	if zombie_state.isActive() then return true end
	local features = game and game.worldObject and safely('mode de la partie', function()
		return require('scripts/controller').features
	end)
	return features and (features.zombie or features.waves) and true or false
end

local function header(panel, text)
	local element = mainMenu:addOptionCombo(text, nil, panel)
	element.fillColor = game.UI_COLORS.GENERIC_STAT_COLOR
end

local function settingRow(panel, entry)
	local element = help.optionRow(panel, options_menu.label(entry), options_menu.SETTING, options_menu.value(entry))
	element.dsEntry = entry
end

local function keyRow(panel, key)
	-- Le nom que la fenêtre d'attribution du jeu affiche.
	keyBinding.commandNames[key.command] = 'Dead Signal : ' .. tr(key.name)
	local element = help.optionRow(panel, tr(key.name), options_menu.KEY)
	element:setCommand(key.command)
end

--- Construite par le jeu avec l'onglet Commandes.
function options_menu.build(panel)
	if not options_menu.shown() then return end
	safely('en-tête', header, panel, 'DEAD SIGNAL')
	for _, entry in ipairs(settings.LIST) do safely('réglage ' .. entry.id, settingRow, panel, entry) end
	for _, key in ipairs(mod_keys.LIST) do safely('touche ' .. key.id, keyRow, panel, key) end
	-- La liste des touches du jeu suit : elle reprend son propre en-tête.
	safely('en-tête', header, panel, tr({ 'TOUCHES DU JEU ET DES MODS', 'GAME AND MOD KEYS' }))
end

local function commandId(command)
	for _, key in ipairs(mod_keys.LIST) do
		if key.command == command then return key.id end
	end
end

local function register()
	gui.register(options_menu.SETTING, {
		onClick = function(self, _, _, button)
			if button ~= gui.mouseKeys.LEFT then return end
			safely('choix', function()
				settings.cycle(self.dsEntry.id)
				self:setText(options_menu.value(self.dsEntry))
			end)
		end,
	}, 'Button')
	-- La ligne de touche du jeu ; seul le texte change : sans choix du joueur, la touche d'origine.
	gui.register(options_menu.KEY, {
		updateKeyText = function(self)
			safely('touche', function()
				local id = commandId(self.command)
				if id then self:setText(mod_keys.label(id)) end
			end)
		end,
	}, 'KeyBindingOption')
end

function options_menu.install()
	if not (mainMenu and mainMenu.addControlElementMethod and gui and gui.register) then return false end
	return safely('onglet Commandes', function()
		register()
		mainMenu:addControlElementMethod(function(panel) safely('section', options_menu.build, panel) end)
		return true
	end) == true
end

return options_menu
