-- La fiche « Aide des touches » (P, ou Options > Commandes du jeu).
-- Flèches ou croix : défiler.
--
-- MÊME FICHIER dans Dead Signal et dans Drone, sans dépendance : chaque mod dépose sa fiche
-- dans game.modHelp (`game` est la seule table que deux mods partagent) ; le premier chargé
-- pose la touche, le bouton et la fenêtre, qui montre toutes les fiches.
--
--   help_card.install(sheet) : sheet = { id, order, title = fonction(h) -> texte,
--     rows = fonction(h) -> { { 'Section' }, { 'Action', 'touche', 'manette' }, ... } }
--   help_card.optionRow(panneau, libellé, classe, texte) : une ligne de l'onglet Commandes.
--   h.tr(fr, en), h.command(commandeDuJeu), h.key(scancode), h.list(commande, ...)
--
-- API du jeu (_reference/api_dump/game) : main_menu.lua, addOptionCombo (libellé à gauche,
-- élément à droite : les colonnes des Options), createLabel, addControlElementMethod
-- (fonction(panneau), appelée à chaque construction de l'onglet Commandes des Options) ;
-- key_binds : addCommandName, attemptBind.
-- Chaque appel est protégé : une panne laisse les menus du jeu intacts.
local help_card = {}

help_card.COMMAND = 'mod_help_sheet'
help_card.CHOICES = { 'p', 'f11', 'f10' } -- la première que personne n'a prise
help_card.SCROLL = 60
help_card.INPUT_DEPTH = 8000            -- sous la prise d'un zombie (9000) et l'intro
help_card.WIDTH, help_card.HEIGHT = 560, 540

local window, held, scroller
local token = {}
local BUTTON = 'ModHelpOptionsButton'

local function dlog(msg) print('[aide des touches] ' .. tostring(msg)) end

local function safely(what, fn, ...)
	local ok, value = pcall(fn, ...)
	if not ok then dlog(what .. ' : ' .. tostring(value)) end
	return ok, value
end

local function tr(fr, en)
	local ok, lang = pcall(_T, 'mod_help_lang', 'en')
	return ok and lang == 'fr' and fr or en
end

-- ---------------------------------------------------------------------------
-- Noms des touches
-- ---------------------------------------------------------------------------
local NAMES = {
	space = { 'Espace', 'Space' }, lshift = { 'Maj gauche', 'Left Shift' },
	lctrl = { 'Ctrl gauche', 'Left Ctrl' }, lalt = { 'Alt gauche', 'Left Alt' },
	tab = { 'Tab', 'Tab' }, escape = { 'Échap', 'Esc' }, ['return'] = { 'Entrée', 'Enter' },
	pageup = { 'Page préc.', 'Page Up' }, pagedown = { 'Page suiv.', 'Page Down' },
	home = { 'Origine', 'Home' }, ['end'] = { 'Fin', 'End' }, insert = { 'Inser', 'Insert' },
	delete = { 'Suppr', 'Delete' }, mwheelup = { 'Molette haut', 'Wheel up' },
	mwheeldn = { 'Molette bas', 'Wheel down' },
}
local MOUSE = { [1] = { 'Clic gauche', 'Left click' }, [2] = { 'Clic droit', 'Right click' },
	[3] = { 'Clic molette', 'Middle click' } }

--- Le nom d'une touche donnée par sa position (scancode), tel qu'écrit sur CE clavier.
function help_card.key(code)
	if type(code) == 'number' then
		if MOUSE[code] then return tr(MOUSE[code][1], MOUSE[code][2]) end
		local ok, name = pcall(function() return keyBinding:getKeyDisplay(code) end)
		return ok and tostring(name) or ('Mouse ' .. code)
	end
	if code == nil then return tr('aucune', 'none') end
	code = tostring(code):gsub('%-keyboard$', '')
	if NAMES[code] then return tr(NAMES[code][1], NAMES[code][2]) end
	if code:match('^%d$') or code:match('^f%d+$') then return code:upper() end
	local ok, name = pcall(function() return love.keyboard.getKeyFromScancode(code) end)
	if ok and type(name) == 'string' and name ~= 'unknown' and name ~= '' then return name:upper() end
	return code:upper()
end

local function gamepad()
	local ok, keyboard = pcall(function() return inputService:isKeyboard() end)
	return ok and keyboard == false
end
help_card.gamepad = gamepad

--- La touche attribuée à une commande du jeu ou d'un mod (réattributions comprises).
function help_card.command(name)
	local ok, text = pcall(function()
		local command = keyBinding.COMMANDS[name] or name
		if gamepad() then return keyBinding:getNiceCommandKey(command) end
		return help_card.key(keyBinding:getCommandKey(command))
	end)
	return ok and text and tostring(text) or '?'
end

local function list(...)
	local out = {}
	for i = 1, select('#', ...) do out[i] = help_card.command((select(i, ...))) end
	return table.concat(out, ' ')
end

help_card.helpers = { tr = tr, key = help_card.key, command = help_card.command, list = list }

local function ordered()
	local sheets = {}
	for _, sheet in pairs(game.modHelp and game.modHelp.sheets or {}) do sheets[#sheets + 1] = sheet end
	table.sort(sheets, function(a, b) return a.order < b.order end)
	return sheets
end

--- Les lignes de toutes les fiches, dans l'ordre ; une fiche en panne n'ôte pas les autres.
function help_card.collect()
	local rows = { { text = tr('Ouvrir / fermer cette fiche', 'Open / close this sheet'),
		key = gamepad() and tr('Options > Commandes', 'Options > Controls') or help_card.command(help_card.COMMAND) } }
	for _, sheet in ipairs(ordered()) do
		safely('fiche ' .. tostring(sheet.id), function()
			local title = sheet.title(help_card.helpers)
			local own = sheet.rows(help_card.helpers)
			for _, row in ipairs(own) do
				if row[2] == nil then
					rows[#rows + 1] = { header = title .. ' · ' .. row[1] }
				else
					local key = gamepad() and row[3] or row[2]
					rows[#rows + 1] = { text = row[1], key = key }
				end
			end
		end)
	end
	return rows
end

-- ---------------------------------------------------------------------------
-- Fenêtre
-- ---------------------------------------------------------------------------
local function release()
	window, scroller = nil, nil
	if not held then return end
	held = false
	safely('reprise', function() mainMenu.setIngameMenuCreated(token, false) end)
	pcall(function() mouseVisibilityHandler:removeForceShower(token) end)
end

function help_card.close()
	local frame = window
	release()
	if frame then safely('fermeture', function() frame:kill() end) end
end

-- over : par-dessus la fenêtre des Options, d'où le bouton l'ouvre.
local function canOpen(over)
	if not (gui and mainMenu and mainMenu.addOptionCombo) then return false end
	local ok, busy = pcall(function()
		local world = game.worldObject
		return (not over and frameController:getFrameCount() > 0) or dialogueHandler:isActive()
			or (cutscene.state and cutscene.state:getCutscene()) and true
			or (mapEditor and mapEditor:isActive())
			or (world and world.getLevelFinished and world:getLevelFinished()) or false
	end)
	return ok and not busy
end

local function build(frame)
	local menu = mainMenu
	frame:setSize(help_card.WIDTH, help_card.HEIGHT)
	frame:setFont('pixellari22')
	frame:setTitle(tr('Aide des touches', 'Controls help'))
	local panel = gui.create('ScrollbarPanel', frame)
	scroller = panel
	panel:setSize(help_card.WIDTH - 10, frame.rawH - 35)
	panel:setPos(_S(5), _S(30))
	panel:setAdjustElementSize(true)
	panel:setAdjustElementPosition(true)
	panel:setSpacing(3)
	panel:setPadding(3, 3)
	panel:addDepth(100)
	local width, height = help_card.WIDTH - 30, 22
	for _, row in ipairs(help_card.collect()) do
		if row.header then
			local header = menu:addOptionCombo(row.header, nil, panel, width, height)
			header.fillColor = game.UI_COLORS.GENERIC_STAT_COLOR
		else
			local key = menu:createLabel(row.key or '—', nil, 190, height, 'pixellari18')
			key:setCanHover(false)
			menu:addOptionCombo(row.text, key, panel, width, height, 'pixellari18')
		end
	end
end

function help_card.open(over)
	if window then return help_card.close() end
	if not canOpen(over) then return false end
	local frame
	local ok = safely('fenêtre', function()
		frame = gui.create('Frame')
		window = frame
		frame:setAnimated(false)
		frame:setAlphaTarget(1)
		build(frame)
		local onKill = frame.onKill
		frame.onKill = function(self, ...)
			release()
			if onKill then return onKill(self, ...) end
		end
		frame:center()
		frame:bringUp(1000)
		-- En pleine partie : le jeu attend, comme sous le menu pause.
		if game.worldObject and not mainMenu:getIngameMenuCreated() then
			mainMenu.setIngameMenuCreated(token, true)
			held = true
			pcall(function() mouseVisibilityHandler:addForceShower(token) end)
		end
		frameController:push(frame)
	end)
	if not ok then
		release()
		if frame then pcall(function() frame:kill() end) end
	end
	return ok
end

-- ---------------------------------------------------------------------------
-- Branchements (une seule fois pour les deux mods)
-- ---------------------------------------------------------------------------
local function bindKey()
	local command = help_card.COMMAND
	keyBinding:addCommandName(command, tr('Aide des touches (mods)', 'Controls help (mods)'))
	if keyBinding.COMMANDS then keyBinding.COMMANDS.MOD_HELP = command end
	local assigned = keyBinding.assignedKeys or {}
	local claimed = {}
	for other, key in pairs(keyBinding.DEFAULT_KEYS or {}) do
		if other ~= command then claimed[key] = true end
	end
	for _, key in ipairs(help_card.CHOICES) do
		if not claimed[key] and (not assigned[key] or assigned[key] == command) then
			if keyBinding.DEFAULT_KEYS then keyBinding.DEFAULT_KEYS[command] = key end
			if keyBinding:getCommandKey(command) == nil then keyBinding:attemptBind(key, command) end
			return
		end
	end
end

local function isHelpKey(key)
	local ok, bound = pcall(function() return keyBinding:getCommandKey(help_card.COMMAND) end)
	if not ok or bound == nil then return false end
	if type(bound) == 'number' or type(key) == 'number' then return bound == key end
	return (bound:gsub('%-keyboard$', '')) == (tostring(key):gsub('%-keyboard$', ''))
end

local function scroll(direction)
	if scroller then safely('défilement', function() scroller:scroll(direction * help_card.SCROLL) end) end
end

local function keyPress(key)
	if window then
		if key == 'escape' or isHelpKey(key) then help_card.close()
		elseif key == 'up' then scroll(-1)
		elseif key == 'down' then scroll(1) end
		return true
	end
	if isHelpKey(key) then return help_card.open() and true or false end
	return false
end

local handler = {
	INPUT_DEPTH = help_card.INPUT_DEPTH,
	handleKeyPress = function(_, key)
		local ok, used = safely('touche', keyPress, key)
		return ok and used == true
	end,
	handleKeyRelease = function() return false end,
	handleMouseClick = function(_, button)
		if window or not isHelpKey(button) then return false end
		local ok, used = safely('souris', help_card.open)
		return ok and used == true
	end,
	onJoyPress = function(_, a, b)
		local button = type(a) == 'string' and a or b
		if not window then return false end
		if button == 'b' then help_card.close()
		elseif button == 'dpup' then scroll(-1)
		elseif button == 'dpdown' then scroll(1)
		else return false end
		return true
	end,
}

--- Une ligne de l'onglet Commandes, montée comme celles du jeu : libellé à gauche, bouton à
-- droite. Avec un texte : parcourue à la manette ; sans (ligne de touche), comme celles du jeu.
function help_card.optionRow(panel, label, class, text)
	local menu = mainMenu
	local element = gui.create(class)
	element:setSize(menu.optionWidth, menu.controlHeight)
	element:setFont('pixellari18')
	element:setDepth(1000)
	if text then element:setText(text) end
	local row = menu:createLabel(label, nil, menu.controlWidth, menu.controlHeight)
	element:setParent(row)
	row:positionElement(element)
	panel:addItem(row)
	if text then table.insert(panel.interactItems, element) end
	return element
end

--- L'entrée de la fiche dans les Options. En cas de panne : les Options restent, P aussi.
local function optionsEntry()
	if not (mainMenu and mainMenu.addControlElementMethod and gui and gui.register) then return end
	gui.register(BUTTON, {
		onClick = function(_, _, _, key)
			if key == gui.mouseKeys.LEFT then safely('bouton', help_card.open, true) end
		end,
	}, 'Button')
	mainMenu:addControlElementMethod(function(panel)
		safely('ligne des Options', function()
			help_card.optionRow(panel, tr('Aide des touches (mods)', 'Controls help (mods)'), BUTTON,
				tr('Ouvrir', 'Open'))
		end)
	end)
end

function help_card.install(sheet)
	safely('installation', function()
		if translation and translation.addBulk then
			pcall(translation.addBulk, 'fr', { mod_help_lang = 'fr' })
		end
		game.modHelp = game.modHelp or { sheets = {} }
		game.modHelp.sheets[sheet.id] = sheet
		if game.modHelp.owner then return end
		game.modHelp.owner = sheet.id
		safely('touche à attribuer', bindKey)
		safely('clavier', function() inputService:addHandler(handler, help_card.INPUT_DEPTH) end)
		safely('entrée des Options', optionsEntry)
	end)
end

return help_card
