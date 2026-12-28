-- DEAD SIGNAL — HUD « contextuel » (version A choisie par l'utilisateur).
--
-- Rien de permanent : le cluster vague/ennemis (haut-gauche) est affiché en
-- continu pendant le combat, brièvement ailleurs ; les messages sont centrés,
-- sans cadre ; l'alerte munitions apparaît au-dessus du panneau vanilla. La
-- santé, l'arme et les munitions restent au HUD du jeu. Score, temps et graine
-- ne figurent que sur l'écran de mort.
--
-- API utilisées, prouvées par désassemblage (_reference/api_dump/) :
--   layerRenderer:addLayer/removeLayer (engine/layer_renderer.lua) : une couche
--     de priorité > -1 dessine après le HUD vanilla — même mécanisme que
--     scripts/ambient_overlay.lua ;
--   fonts.get(nom) = fonts.createdFonts[nom] (engine/fonts.lua ligne 170) ;
--     game/fonts.lua crée 'pixellari' en 12,14,15,16,18,19,20,22,24,26,28,30,
--     32,34,36,40,48,72, déjà mis à l'échelle de l'interface ;
--   love.graphics est passé par référence aux mods (game/steam_envinit.lua) ;
--     couleurs en 0-255 (convention du moteur) ;
--   game.hudHidden (game.lua hideHUD/showHUD) ; en pause (gameHalt),
--     main_state.update sort avant updateDynamicObjects : tick() n'est plus
--     appelé, ce qui suffit à masquer le HUD sous le menu.
local journal = require('scripts/log')
local ui_tint = require('scripts/ui_tint')
local escape = require('scripts/escape')
local escape_hud = require('scripts/escape_hud')
local infection_hud = require('scripts/infection_hud')
local visor_signs = require('scripts/visor_signs')

local hud_overlay = {}

hud_overlay.LAYER_PRIORITY = 110   -- après les nuages (100)
hud_overlay.ICON_PATH = 'textures/ui/ds_icons.png'
hud_overlay.ICON_SIZE = 32
-- Rectangles de textures/ui/ds_icons.txt (planche 136x102).
hud_overlay.ICONS = {
	tank = { 69, 1 }, ammo = { 1, 35 }, skull = { 35, 35 }, wave = { 69, 35 },
}

-- Contrastes WCAG mesurés sur le noir du jeu : 13,5:1 / 6,8:1 / 5,05:1.
-- Le rouge n'est jamais seul porteur du sens : un mot l'accompagne toujours.
hud_overlay.COLORS = {
	text = { 216, 212, 201 },
	dim = { 154, 150, 140 },
	danger = { 196, 100, 84 },
	accent = { 128, 214, 140 },  -- le vert de l'interface : touches, ce qui compte
	outline = { 8, 8, 10 },
	white = { 255, 255, 255 },
}

hud_overlay.FONTS = { title = 24, value = 24, label = 18, message = 30, sub = 20 }
hud_overlay.FONTS_LARGE = { title = 30, value = 30, label = 22, message = 36, sub = 24 }

hud_overlay.FADE_IN = 0.15
hud_overlay.FADE_OUT = 0.5
hud_overlay.HOLD = 2.5             -- maintien après le dernier changement
hud_overlay.PHASE_HOLD = 4         -- annonce du début de préparation/accalmie
hud_overlay.COUNTDOWN_LAST = 5     -- rappel des dernières secondes
hud_overlay.STALE_AFTER = 0.25     -- sans tick au-delà : pause ou menu
hud_overlay.MAX_QUEUE = 4
hud_overlay.MESSAGE_CROWDED = 1.5  -- durée max d'un message quand d'autres attendent

-- Blessure : liseré rouge sombre (scripts/hurt_view.lua), centre jamais couvert.
hud_overlay.HURT_COLOR = { 140, 28, 22 }
hud_overlay.HURT_ALPHA = 0.45      -- opacité sur le bord même
hud_overlay.HURT_BORDER = 0.14     -- largeur, en demi-écrans (7 % de chaque côté)
hud_overlay.HURT_HOLD = 0.15       -- s, avant le fondu de sortie

-- Fractions de l'écran. Marges = zone de titre sûre 90 %. Les messages sont
-- au-dessus du centre pour ne couvrir ni le joueur ni le viseur.
hud_overlay.LAYOUT = {
	clusterX = 0.05, clusterY = 0.06, messageY = 0.30, ammoX = 0.094, ammoY = 0.70,
	batteryX = 0.094, batteryY = 0.924, -- juste sous le panneau d'arme vanilla
	cardX = 0.05, cardY = 0.38, -- à gauche, entre la vague et les munitions
}

-- Bloc en haut à droite, comme le guidage d'ANTIDOTE (scripts/guide_hud.lua) : texte contouré,
-- sans cadre. Les modules y déposent une fonction qui rend { text, color, role, gap }. Les touches
-- passent par scripts/key_prompts.lua.
hud_overlay.PANEL_ORDER = { 'days', 'base', 'guide' }
hud_overlay.panels = {}
function hud_overlay.setPanel(id, fn) hud_overlay.panels[id] = fn end

-- Posées par hud.lua : le mode Zombie est-il actif, le joueur est-il mort ?
hud_overlay.zombieProbe, hud_overlay.deadProbe = nil, nil

local function probe(fn)
	if not fn then return false end
	local ok, value = pcall(fn)
	return ok and value == true
end

function hud_overlay.isZombie() return probe(hud_overlay.zombieProbe) end
function hud_overlay.isDead() return probe(hud_overlay.deadProbe) end

--- Réglages du mode Zombie (config.hud.zombie).
function hud_overlay.zombieOptions()
	local ok, config = pcall(require, 'scripts/config')
	return ok and config.hud and config.hud.zombie or {}
end

--- Majuscules avec accents latins (string.upper ne traite que l'ASCII).
function hud_overlay.upper(text)
	local s = tostring(text):upper()
	return (s:gsub('\195([\160-\182\184-\190])', function(c)
		return '\195' .. string.char(c:byte() - 32)
	end))
end

--- « Titre — précision » devient un titre et une ligne secondaire. La police
-- Pixellari n'a pas de tiret cadratin : cette coupe évite aussi un glyphe absent.
function hud_overlay.splitMessage(text)
	local s = tostring(text)
	local a, b = s:find(' — ', 1, true)
	if not a then return s, nil end
	return s:sub(1, a - 1), s:sub(b + 1)
end

local function approach(value, target, dt, reduced)
	if reduced or value == target then return target end
	if value < target then
		return math.min(target, value + dt / hud_overlay.FADE_IN)
	end
	return math.max(target, value - dt / hud_overlay.FADE_OUT)
end

--- Crée une instance indépendante (deps injectables pour les tests).
function hud_overlay.new(deps)
	deps = deps or {}
	local requireFn = deps.require or require
	local printFn = deps.print or print
	local function loveAPI() return deps.love or love end
	local function renderer() return deps.layerRenderer or layerRenderer end
	local function fontsAPI() return deps.fonts or fonts end
	local function gameAPI() return deps.game or game end
	local function zombie()
		if deps.zombie ~= nil then return deps.zombie end
		return hud_overlay.isZombie()
	end

	local state = {
		applied = false, layer = nil, renderer = nil,
		options = {}, modDirectory = nil,
		model = nil, signature = nil, phase = nil,
		lastTick = nil, lastDraw = nil,
		hold = 0, clusterAlpha = 0, screenAlpha = 0,
		message = nil, queue = {},
		ammoHold = 0, ammoAlpha = 0,
		battery = nil, batteryAlpha = 0,
		infection = nil, infectionAlpha = 0, veilAlpha = 0, infectionCache = {},
		card = nil, hurtHold = 0, hurtAlpha = 0, hurtMesh = nil, hurtFailed = false,
		icons = nil, iconsFailed = false, quads = {},
		lastError = nil, drawCalls = 0,
	}
	local api = {}

	local function log(msg)
		if msg == state.lastError then return end
		state.lastError = msg
		journal.noteError('[hud] ' .. tostring(msg))
		pcall(printFn, '[DS][hud] ' .. tostring(msg))
	end

	local function tr(key, default)
		local translate = deps.translate or _T
		if translate then
			local ok, value = pcall(translate, key, default)
			if ok and type(value) == 'string' then return value end
		end
		return default
	end

	local function clock()
		local l = loveAPI()
		return l and l.timer and l.timer.getTime and l.timer.getTime() or 0
	end

	local function font(role)
		local registry = fontsAPI()
		if not (registry and registry.get) then return nil end
		local sizes = state.options.largeText and hud_overlay.FONTS_LARGE or hud_overlay.FONTS
		local ok, object = pcall(registry.get, 'pixellari' .. sizes[role])
		return ok and object or nil
	end

	--- Planche d'icônes, facultative : sans elle, les libellés restent complets.
	local function icons()
		if state.icons or state.iconsFailed then return state.icons end
		state.iconsFailed = true
		if not state.modDirectory then return nil end
		local ok, paths = pcall(requireFn, 'scripts/asset_paths')
		if not ok or not paths then return nil end
		local path = paths.resolve(state.modDirectory, hud_overlay.ICON_PATH)
		local g = loveAPI().graphics
		for _, candidate in ipairs({ path, 'intravenous/' .. path }) do
			local okImage, image = pcall(g.newImage, candidate)
			if okImage and image then
				pcall(function() image:setFilter('nearest', 'nearest') end)
				state.icons = image
				state.iconsFailed = false
				return image
			end
		end
		log('icones indisponibles, HUD en texte seul')
		return nil
	end

	local function drawIcon(name, x, y, size, color, alpha)
		local image = icons()
		if not image then return false end
		local g = loveAPI().graphics
		if not state.quads[name] then
			local rect = hud_overlay.ICONS[name]
			state.quads[name] = g.newQuad(rect[1], rect[2], hud_overlay.ICON_SIZE,
				hud_overlay.ICON_SIZE, image:getWidth(), image:getHeight())
		end
		g.setColor(color[1], color[2], color[3], 255 * alpha)
		local scale = size / hud_overlay.ICON_SIZE
		g.draw(image, state.quads[name], math.floor(x), math.floor(y), 0, scale, scale)
		return true
	end

	--- Texte contouré (fonds variables, aucun cadre). Retourne sa largeur.
	local function drawText(str, x, y, fontObject, color, alpha, outline)
		local g = loveAPI().graphics
		local dark = hud_overlay.COLORS.outline
		x, y = math.floor(x), math.floor(y)
		g.setFont(fontObject)
		g.setColor(dark[1], dark[2], dark[3], 230 * alpha)
		for dx = -outline, outline, outline do
			for dy = -outline, outline, outline do
				if dx ~= 0 or dy ~= 0 then g.print(str, x + dx, y + dy) end
			end
		end
		g.setColor(color[1], color[2], color[3], 255 * alpha)
		g.print(str, x, y)
		return fontObject:getWidth(str)
	end

	--- Lignes du cluster : { icône, texte, détail, couleur }.
	local function rows(model)
		local up = hud_overlay.upper
		local list = {}
		local function tankRow()
			if (model.tanks or 0) <= 0 then return end
			local word = model.tanks > 1 and tr('ds_hud_tanks', 'Tanks') or tr('ds_cat_tank', 'Tank')
			list[#list + 1] = { icon = 'tank', text = model.tanks .. ' ' .. up(word),
				role = 'label', color = 'danger' }
		end
		if model.kind == 'global' then
			list[1] = { icon = 'skull', text = tostring(model.alive or 0),
				detail = up(tr('ds_hud_infected', 'Infected')) }
			tankRow()
			if (model.crates or 0) > 0 then
				list[#list + 1] = { text = model.crates .. ' ' .. up(tr('ds_hud_crates', 'Crates')),
					role = 'label', color = 'dim' }
			end
			return list
		end
		if model.countdown then
			local title = model.state == 'preparation' and tr('ds_hud_prep', 'Preparation')
				or tr('ds_hud_intermission', 'Lull')
			list[1] = { icon = 'wave', text = up(title) }
			list[2] = { text = up(tr('ds_hud_next_wave', 'Next wave in')) .. ' '
				.. math.max(0, math.ceil(model.countdown)) .. ' S', role = 'label', color = 'dim' }
			return list
		end
		list[1] = { icon = 'wave', text = up(tr('ds_hud_wave', 'Wave')) .. ' ' .. (model.wave or 0) }
		list[2] = { icon = 'skull', text = tostring(model.alive or 0),
			label = up(tr('ds_hud_enemies', 'Enemies')) }
		tankRow()
		return list
	end

	local function cutscenePlaying()
		local ok, playing = pcall(function() return cutscene.state:getCutscene() end)
		return ok and playing
	end

	local function drawPanel(w, h, alpha, outline)
		if cutscenePlaying() then return end
		local g, colors = loveAPI().graphics, hud_overlay.COLORS
		-- Sous le guidage d'ANTIDOTE quand il est affiché.
		local y = math.max(math.floor(h * 0.05), hud_overlay.rightTop or 0)
		local right = w * 0.95
		for _, id in ipairs(hud_overlay.PANEL_ORDER) do
			local fn = hud_overlay.panels[id]
			local ok, lines = false, nil
			if fn then ok, lines = pcall(fn) end
			if fn and not ok then
				log('panneau ' .. id .. ' : ' .. tostring(lines))
				hud_overlay.panels[id] = nil
			end
			for _, row in ipairs(ok and lines or {}) do
				local f = font(row.role or 'label')
				if row.gap then y = y + 6 * outline end
				local x = math.floor(right - f:getWidth(row.text))
				drawText(row.text, x, y, f, colors[row.color or 'text'], alpha, outline)
				y = y + f:getHeight() + outline
			end
		end
	end

	local function drawCluster(w, h, alpha, outline)
		local y = h * hud_overlay.LAYOUT.clusterY
		-- Mini-carte affichée (scripts/minimap.lua) : le cluster se range à sa droite.
		local x = math.max(w * hud_overlay.LAYOUT.clusterX, hud_overlay.leftInset or 0)
		local iconSize = hud_overlay.ICON_SIZE * math.max(1, math.floor(h / 1080 + 0.5))
		local hasIcons = icons() ~= nil
		local list = rows(state.model)
		if zombie() and not hud_overlay.zombieOptions().counters then
			list = state.model.countdown and list or {} -- l'annonce de la vague reste
		end
		for _, row in ipairs(list) do
			local main = font(row.role or 'value')
			local small = font('label')
			local color = hud_overlay.COLORS[row.color or 'text']
			local lineH = main:getHeight()
			local textX = x
			if hasIcons then
				textX = x + iconSize + 12 * outline / 2
				if row.icon then
					drawIcon(row.icon, x, y + (lineH - iconSize) / 2, iconSize,
						row.color == 'danger' and color or hud_overlay.COLORS.white, alpha)
				end
			end
			local text = row.text
			if row.label and not hasIcons then text = text .. ' ' .. row.label end
			local width = drawText(text, textX, y, main, color, alpha, outline)
			if row.detail then
				drawText(row.detail, textX + width + 6 * outline,
					y + lineH - small:getHeight(), small, hud_overlay.COLORS.dim, alpha, outline)
			end
			y = y + math.max(lineH, hasIcons and iconSize or 0) + 5 * outline
		end
	end

	local function drawMessage(w, h, alpha, outline)
		local msg = state.message
		local color = hud_overlay.COLORS[msg.danger and 'danger' or 'text']
		local quiet = zombie()
		-- Mode Zombie : en bas, plus petit, hors de la zone d'action.
		local big, small = font(quiet and 'sub' or 'message'), font(quiet and 'label' or 'sub')
		local lines, height = {}, 0
		local function add(text, f, c)
			for line in tostring(text or ''):gmatch('[^\n]+') do
				lines[#lines + 1] = { line, f, c }
				height = height + f:getHeight() + 3 * outline
			end
		end
		add(msg.title, big, color)
		add(msg.sub, small, hud_overlay.COLORS.dim)
		local y = h * hud_overlay.LAYOUT.messageY
		if quiet then
			alpha = alpha * 0.85
			y = math.min(h * (hud_overlay.zombieOptions().messageY or 0.84), h * 0.97 - height)
		end
		for _, l in ipairs(lines) do
			drawText(l[1], (w - l[2]:getWidth(l[1])) / 2, y, l[2], l[3], alpha, outline)
			y = y + l[2]:getHeight() + 3 * outline
		end
	end

	local function drawAmmo(w, h, alpha, outline)
		local label = font('label')
		local x, y = w * hud_overlay.LAYOUT.ammoX, h * hud_overlay.LAYOUT.ammoY
		local iconSize = hud_overlay.ICON_SIZE * math.max(1, math.floor(h / 1080 + 0.5))
		if drawIcon('ammo', x, y + (label:getHeight() - iconSize) / 2, iconSize,
			hud_overlay.COLORS.danger, alpha) then
			x = x + iconSize + 5 * outline
		end
		drawText(hud_overlay.upper(tr('ds_hud_low_ammo', 'Low ammo')), x, y, label,
			hud_overlay.COLORS.danger, alpha, outline)
	end

	--- Batterie des lunettes : libellé, barre, et un mot quand elle faiblit.
	local function drawBattery(w, h, alpha, outline)
		local view = state.battery
		local g = loveAPI().graphics
		local colors, label = hud_overlay.COLORS, font('label')
		local x = math.floor(w * hud_overlay.LAYOUT.batteryX)
		local y = math.floor(h * hud_overlay.LAYOUT.batteryY)
		local warn = view.low or view.locked
		local color = warn and colors.danger or (view.on and colors.text or colors.dim)
		local function rect(c, a, rx, ry, rw, rh)
			g.setColor(c[1], c[2], c[3], a * alpha)
			g.rectangle('fill', math.floor(rx), math.floor(ry), math.floor(rw), math.floor(rh))
		end
		local textW = drawText(hud_overlay.upper(tr('ds_nvg_label', 'Vision')), x, y, label,
			view.on and colors.text or colors.dim, alpha, outline)
		local unit = outline
		local barX, barW, barH = x + textW + 6 * unit, 50 * unit, 5 * unit
		local barY = y + (label:getHeight() - barH) / 2
		rect(colors.outline, 230, barX - unit, barY - unit, barW + 2 * unit, barH + 2 * unit)
		rect(colors.dim, 70, barX, barY, barW, barH)
		if view.level > 0 then
			rect(color, 255, barX, barY, math.max(1, barW * math.min(1, view.level)), barH)
		end
		-- Coupée à zéro : un repère montre la charge qui permet de rallumer.
		if view.locked then
			rect(colors.text, 255, barX + barW * view.restart, barY - unit, unit, barH + 2 * unit)
		end
		if warn then
			local word = view.locked and tr('ds_nvg_empty', 'Empty') or tr('ds_nvg_low', 'Low')
			drawText(hud_overlay.upper(word), barX + barW + 6 * unit, y, label,
				colors.danger, alpha, outline)
		end
	end

	--- Mutator Infection (scripts/infection_hud.lua). Une panne n'éteint qu'elle.
	local function drawInfection(part, w, h, alpha, outline, now)
		if state.infectionFailed or alpha <= 0 or not state.infection then return end
		local layout, label = hud_overlay.LAYOUT, font('label')
		local y = h * layout.batteryY
		-- La ligne de la batterie est réservée dès que les lunettes en ont une.
		if state.battery then y = y + label:getHeight() + 4 * outline end
		local ctx = { graphics = loveAPI().graphics, w = w, h = h, x = w * layout.batteryX, y = y,
			outline = outline, alpha = alpha, font = font, drawText = drawText, tr = tr,
			upper = hud_overlay.upper, colors = hud_overlay.COLORS }
		local ok, err = pcall(infection_hud[part], ctx, state.infection, state.infectionCache,
			now, state.options.reducedMotion == true)
		if not ok then
			state.infectionFailed = true
			log('infection non dessinee : ' .. tostring(err))
		end
	end

	local function drawHurt(w, h, alpha)
		if state.hurtFailed or alpha <= 0 then return end
		-- Mode Zombie : le sang de la visière (gasmask_view) dit la blessure, pas de second rouge.
		if zombie() then
			local ok, config = pcall(require, 'scripts/config')
			if not (ok and config.gasmask and config.gasmask.enabled == false) then return end
		end
		local ok, err = pcall(function()
			local g = loveAPI().graphics
			state.hurtMesh = state.hurtMesh or g.newMesh(
				infection_hud.frameVertices(hud_overlay.HURT_BORDER), 'strip', 'static')
			local c = hud_overlay.HURT_COLOR
			g.setColor(c[1], c[2], c[3], 255 * hud_overlay.HURT_ALPHA * alpha)
			g.draw(state.hurtMesh, w / 2, h / 2, 0, w / 2, h / 2)
		end)
		if not ok then
			state.hurtFailed = true
			log('lisere de blessure non dessine : ' .. tostring(err))
		end
	end

	--- Fiche de l'infection : titre et quelques lignes courtes, alignés à gauche.
	local function drawCard(w, h, alpha, outline)
		local card = state.card
		local title, label = font('sub'), font('label')
		local x, y = w * hud_overlay.LAYOUT.cardX, h * hud_overlay.LAYOUT.cardY
		drawText(card.title, x, y, title, hud_overlay.COLORS.danger, alpha, outline)
		y = y + title:getHeight() + 4 * outline
		for _, line in ipairs(card.lines) do
			drawText(line, x, y, label, hud_overlay.COLORS.text, alpha, outline)
			y = y + label:getHeight() + 2 * outline
		end
	end

	--- Mode Fuite : bloc haut-centre (scripts/escape_hud.lua).
	local function drawEscape(w, h, alpha, outline)
		escape_hud.draw({ graphics = loveAPI().graphics, w = w, h = h,
			outline = outline, alpha = alpha, font = font, drawText = drawText, tr = tr,
			upper = hud_overlay.upper, colors = hud_overlay.COLORS,
			formatTime = escape.formatTime }, state.model.escape)
	end

	--- Morts de la horde des égouts (scripts/sewer_finale.lua) : en vert, en haut au centre,
	-- sans cadre. Un palier grossit le chiffre et le souligne d'un trait.
	local function drawTally(w, h, alpha, outline)
		local view = state.tally
		if cutscenePlaying() then return end
		local colors = hud_overlay.COLORS
		local pop = view.pop or 0
		local big = font((view.final or (pop > 0 and not state.options.reducedMotion))
			and 'message' or 'value')
		local label = font('label')
		local text = tostring(view.count)
		local y = math.floor(h * hud_overlay.LAYOUT.clusterY)
		drawText(text, (w - big:getWidth(text)) / 2, y, big, colors.accent, alpha, outline)
		y = y + big:getHeight() + outline
		if pop > 0 then
			local g, c = loveAPI().graphics, colors.accent
			local width = big:getWidth(text) + 24 * outline * pop
			g.setColor(c[1], c[2], c[3], 255 * alpha * pop)
			g.rectangle('fill', math.floor((w - width) / 2), y, math.floor(width), outline)
			y = y + 3 * outline
		end
		local word, color = tr('ds_sewer_kills', 'Killed'), colors.dim
		if view.label == 'last' then
			word, color = tr('ds_sewer_last_wave', 'Last wave'), colors.text
		elseif view.label == 'silence' then
			word = tr('ds_sewer_silence', 'Nothing moves')
		end
		word = hud_overlay.upper(word)
		drawText(word, (w - label:getWidth(word)) / 2, y, label, color, alpha, outline)
	end

	--- Avance fondus et temporisations en temps RÉEL (le ralenti du jeu ne doit
	-- pas étirer l'interface). Tout est figé tant que le jeu ne tourne pas.
	local function step(now)
		local dt = math.max(0, math.min(0.1, now - (state.lastDraw or now)))
		state.lastDraw = now
		local g = gameAPI()
		local running = state.lastTick ~= nil and now - state.lastTick < hud_overlay.STALE_AFTER
			and not (g and g.hudHidden)
		local reduced = state.options.reducedMotion == true
		state.screenAlpha = approach(state.screenAlpha, running and 1 or 0,
			running and dt or dt * 3, reduced)
		if not running then return end

		local model = state.model
		state.hold = math.max(0, state.hold - dt)
		local wanted = model ~= nil and model.state ~= 'game_over' and (model.combat
			or state.hold > 0 or state.options.alwaysVisible == true
			or (model.countdown ~= nil and model.countdown <= hud_overlay.COUNTDOWN_LAST))
		state.clusterAlpha = approach(state.clusterAlpha, wanted and 1 or 0, dt, reduced)

		state.ammoHold = math.max(0, state.ammoHold - dt)
		state.ammoAlpha = approach(state.ammoAlpha, state.ammoHold > 0 and 1 or 0, dt, reduced)

		local gauge = state.battery
		state.batteryAlpha = approach(state.batteryAlpha,
			gauge and (gauge.on or gauge.level < 1) and 1 or 0, dt, reduced)
		local sick = state.infectionWanted
		state.infectionAlpha = approach(state.infectionAlpha, sick and 1 or 0, dt, reduced)
		state.veilAlpha = approach(state.veilAlpha, sick and sick.blur > 0 and 1 or 0, dt, reduced)
		if not sick and state.infectionAlpha <= 0 then state.infection = nil end

		state.hurtAlpha = approach(state.hurtAlpha, state.hurtHold > 0 and 1 or 0, dt, reduced)
		state.hurtHold = math.max(0, state.hurtHold - dt)

		local card = state.card
		if card then
			card.remaining = card.remaining - dt
			card.alpha = approach(card.alpha, card.remaining > 0 and 1 or 0, dt, reduced)
			if card.remaining <= 0 and card.alpha <= 0 then state.card = nil end
		end

		local msg = state.message
		if msg then
			msg.remaining = msg.remaining - dt
			if #state.queue > 0 then
				msg.remaining = math.min(msg.remaining, hud_overlay.MESSAGE_CROWDED)
			end
			msg.alpha = approach(msg.alpha, msg.remaining > 0 and 1 or 0, dt, reduced)
			if msg.remaining <= 0 and msg.alpha <= 0 then state.message = nil end
		end
		if not state.message and #state.queue > 0 then
			state.message = table.remove(state.queue, 1)
		end
	end

	--- Dessin d'une image, appelé par layerRenderer. Une erreur est journalisée
	-- et désactive le HUD du mod ; la couche est retirée au prochain apply(),
	-- car layerRenderer:draw parcourt une liste de longueur figée : la modifier
	-- pendant le rendu ferait indexer nil par le moteur.
	function api:drawFrame()
		if not state.applied or state.failed then return false end
		local g = loveAPI().graphics
		local now = clock()
		step(now)
		if state.screenAlpha <= 0 then return false end
		local w, h = g.getWidth(), g.getHeight()
		local outline = math.max(1, math.floor(h / 540 + 0.5))
		local previousFont = g.getFont and g.getFont() or nil
		local ok, err = pcall(function()
			if g.setBlendMode then g.setBlendMode('alpha', 'alphamultiply') end
			local quiet = zombie()
			local gauges = not quiet or hud_overlay.zombieOptions().gauges == true
			local counters = not quiet or hud_overlay.zombieOptions().counters == true
			-- Mode Zombie : la contamination se lit sur les bords de l'écran, pas sur une jauge.
			drawInfection('drawVeil', w, h, state.veilAlpha * state.screenAlpha * (quiet and 0.45 or 1), outline, now)
			if not gauges and not visor_signs.showsInfection() then -- sinon les veines du verre le disent
				drawInfection('drawSickness', w, h, state.infectionAlpha * state.screenAlpha, outline, now)
			end
			drawHurt(w, h, state.hurtAlpha * state.screenAlpha)
			-- Les jours et nuits disent déjà la vague et les infectés : pas de doublon.
			-- Pendant la horde des égouts, son compteur suffit.
			if state.model and state.clusterAlpha > 0 and not hud_overlay.panels.days and not state.tally then
				drawCluster(w, h, state.clusterAlpha * state.screenAlpha, outline)
			end
			if state.model and state.model.escape then
				drawEscape(w, h, state.screenAlpha, outline)
			end
			drawPanel(w, h, state.screenAlpha, outline)
			if state.tally and counters then
				drawTally(w, h, state.tally.alpha * state.screenAlpha, outline)
			end
			if state.message and state.message.alpha > 0 then
				drawMessage(w, h, state.message.alpha * state.screenAlpha, outline)
			end
			if state.ammoAlpha > 0 and gauges then
				drawAmmo(w, h, state.ammoAlpha * state.screenAlpha, outline)
			end
			if state.battery and state.batteryAlpha > 0 and gauges then
				drawBattery(w, h, state.batteryAlpha * state.screenAlpha, outline)
			end
			if gauges then
				drawInfection('drawGauge', w, h, state.infectionAlpha * state.screenAlpha, outline, now)
			end
			if state.card and state.card.alpha > 0 then
				drawCard(w, h, state.card.alpha * state.screenAlpha, outline)
			end
		end)
		g.setColor(255, 255, 255, 255)
		if previousFont then g.setFont(previousFont) end
		if not ok then
			log('dessin impossible, HUD desactive : ' .. tostring(err))
			state.failed = true
			return false
		end
		state.drawCalls = state.drawCalls + 1
		return true
	end

	--- Fournit les valeurs du moment ; à appeler à chaque frame de jeu (dt > 0).
	-- model : { kind='waves'|'global', state, wave, alive, queued, tanks, crates,
	--           sleeping, countdown, combat, escape = escape:hudState() }
	function api:tick(model, dt)
		if (tonumber(dt) or 0) <= 0 then return end
		state.lastTick = clock()
		if not model then return end
		local signature = table.concat({ tostring(model.wave), tostring(model.alive),
			tostring(model.tanks), tostring(model.crates) }, '|')
		if model.combat or (signature ~= state.signature and not model.countdown) then
			state.hold = hud_overlay.HOLD
		end
		if model.state ~= state.phase then
			state.phase = model.state
			if model.countdown then state.hold = hud_overlay.PHASE_HOLD end
		end
		state.signature = signature
		state.model = model
	end

	--- Message bref centré. Retourne false si le HUD n'est pas affichable, afin
	-- que l'appelant utilise son repli.
	function api:message(text, duration, options)
		if not api:isApplied() then return false end
		if hud_overlay.isDead() then return true end -- rien sur l'écran de mort
		options = options or {}
		local title, sub = hud_overlay.splitMessage(text)
		title = hud_overlay.upper(title)
		local last = state.queue[#state.queue] or state.message
		if last and last.title == title and last.remaining > 0 then return true end
		if #state.queue >= hud_overlay.MAX_QUEUE then table.remove(state.queue, 1) end
		state.queue[#state.queue + 1] = { title = title, sub = sub, alpha = 0,
			remaining = duration or 3, danger = options.danger == true }
		return true
	end

	--- À la mort : ni message ni fiche sur l'écran de fin.
	function api:clear()
		state.message, state.queue, state.card = nil, {}, nil
		state.ammoHold, state.ammoAlpha = 0, 0
	end

	function api:ammoAlert(duration)
		if not api:isApplied() then return false end
		state.ammoHold = duration or 3
		return true
	end

	--- Compteur de la horde : { count, alpha, pop, label, final }, nil = aucun.
	function api:setTally(view) state.tally = view end

	--- Jauge des lunettes : { level, on, locked, low, restart }, nil = aucune.
	-- Pleine et éteinte, elle s'efface.
	function api:setBattery(view) state.battery = view end

	--- Infection : { level, effect, danger, marks, blur }, nil = aucune.
	function api:setInfection(view)
		state.infectionWanted = view
		if view then state.infection = view end -- gardée le temps du fondu de sortie
	end

	--- Coup reçu. false si le liseré ne peut pas être dessiné.
	function api:hurt()
		if not api:isApplied() or state.hurtFailed then return false end
		state.hurtHold = hud_overlay.HURT_HOLD
		return true
	end

	--- { title, lines } pendant `duration` secondes de jeu, nil = retirée.
	function api:setCard(card, duration)
		state.card = card and { title = card.title, lines = card.lines, alpha = 0,
			remaining = duration or 10 } or nil
	end

	function api:configure(options) state.options = options or {} end
	function api:setModDirectory(directory) state.modDirectory = directory end

	--- Enregistre la couche. false si une police ou l'API de rendu manque.
	function api:apply()
		if state.failed then
			if state.applied then api:restore() end
			return false
		end
		if state.applied then return true end
		local layers = renderer()
		if not (layers and layers.addLayer) then
			log('layerRenderer absent')
			return false
		end
		for role in pairs(hud_overlay.FONTS) do
			if not font(role) then
				log('police du jeu absente pour ' .. role)
				return false
			end
		end
		-- La même couche sert à toutes les parties ; addLayer ignore un doublon.
		state.layer = state.layer or { LAYER_PRIORITY = hud_overlay.LAYER_PRIORITY,
			draw = function() ui_tint.draw(api.drawFrame, api) end }
		local ok, err = pcall(function() layers:addLayer(state.layer) end)
		if not ok then
			log('addLayer a echoue : ' .. tostring(err))
			return false
		end
		state.applied = true
		return true
	end

	--- Remet l'état à zéro. Idempotent. La couche reste enregistrée mais inerte :
	-- loading_screen.lua:180 charge la map DANS layerRenderer:draw, dont la boucle
	-- (layer_renderer.lua:26) a une longueur figée. Un removeLayer appelé pendant
	-- un rechargement y laissait une couche nil et plantait le jeu.
	function api:restore()
		if state.icons and state.icons.release then
			pcall(function() state.icons:release() end)
		end
		state.applied = false
		state.icons, state.iconsFailed, state.quads = nil, false, {}
		state.model, state.signature, state.phase = nil, nil, nil
		state.lastTick, state.lastDraw = nil, nil
		state.hold, state.clusterAlpha, state.screenAlpha = 0, 0, 0
		state.message, state.queue = nil, {}
		state.ammoHold, state.ammoAlpha = 0, 0
		state.battery, state.batteryAlpha = nil, 0
		state.infection, state.infectionWanted, state.infectionFailed = nil, nil, nil
		state.infectionAlpha, state.veilAlpha, state.infectionCache = 0, 0, {}
		state.card, state.hurtHold, state.hurtAlpha = nil, 0, 0
		state.tally = nil
		state.hurtMesh, state.hurtFailed = nil, false
		return true
	end

	function api:isApplied() return state.applied and not state.failed end
	function api:getState() return state end

	return api
end

-- Singleton paresseux, partagé par hud.lua et controller.lua.
local default = nil
function hud_overlay.get()
	if not default then default = hud_overlay.new() end
	return default
end

return hud_overlay
