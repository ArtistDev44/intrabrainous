-- DEAD SIGNAL — introduction d'ANTIDOTE : un écran à part, avant que le joueur ait la main.
--
-- L'écran est celui des récits de la campagne (NarrationBackground), avec les tableaux du
-- jeu retouchés en mémoire (story_painter.lua) et nos textes (antidote_data.story, écrit
-- par tools/map_antidote/recit.py). La partie est
-- arrêtée comme la campagne l'arrête, mais sans passer par game.campaign : la carte se
-- joue aussi hors campagne.
--
-- API du jeu, prouvée dans _reference/api_dump :
--   game/campaigns/base_campaign.lua:427 attemptStartNarration (création de l'écran), 383
--     onNarrationStarted et 397 onNarrationFinished (arrêt et reprise de la partie) ;
--   game/campaigns/narration_state.lua : la même table sert d'état, de couche et de clavier ;
--   game/main_state.lua:16 : game.levelTime et game.updateDynamicObjects n'avancent que là.
--     Cet état arrêté, ni zombie ni compte à rebours ne bouge ;
--   game/gui/narration_background.lua : 121 setConfig, 157 alignTextToRight, 236 updateBGSprite
--     (image centrée, posée en bas comme dans campaigns/intravenous_2_narration.lua),
--     96 onKeyPress (espace, entrée, A, B), 37 close (prévient la campagne : remplacé ici),
--     210 think (`finishing` : l'écran s'efface puis se détruit seul). 66 advance : un
--     deuxième appui pendant le fondu entre deux images ferme tout le récit, d'où la garde ;
--   engine/gui.lua:3029 kill appelle onKill ; 1028 : le clavier ne va qu'à l'élément sous la
--     souris, donc les touches sont données à l'écran directement. Les clics arrivent par
--     main.lua:787 -> gui.handleClick, sans gestionnaire ;
--   engine/input_service.lua:65 addHandler, 215 : une touche qui rend true s'arrête là ;
--   game/game.lua:4207 addHUDBlocker, 4215 removeHUDBlocker, comme cutscene.lua:390 ;
--   game/cutscenes/cutscene.lua:554 : invite « Passer », touches de cutscene_state.lua.
local intro = {}

local bonus_window = require('scripts/bonus_window')
local log = require('scripts/log')
local story_painter = require('scripts/story_painter')

intro.LAYER_PRIORITY = 111 -- après les nuages (100) et le HUD du mod (hud_overlay.lua, 110)
intro.INPUT_DEPTH = 10000  -- celle de la campagne
intro.SCALE = 2            -- celle de la campagne : un tableau de 640 remplit l'interface (1280x720)
intro.PATIENCE = 5         -- s de jeu : au-delà, la partie commence sans introduction
intro.VEIL_OFFSET = 100    -- au-dessus de tout ce que la carte dessine
intro.VEIL_MAX = 0.5       -- s de jeu : écran pas ouvert d'ici là, mieux vaut voir la carte que du noir
intro.SKIP_KEY, intro.SKIP_BUTTON = 'escape', 'x' -- clavier, manette

local waiting = nil -- { world, left } : introduction à montrer dès que possible
local current = nil -- écran ouvert : { screen, prompt } + état, couche et clavier du jeu
local alive = nil   -- l'écran, fondu final compris : il relit ses images tant qu'il existe
local spent = false -- écran détruit, images à rendre
local shown = setmetatable({}, { __mode = 'k' }) -- parties où elle a déjà été montrée

local function dlog(msg) log.write('[introduction] ' .. tostring(msg)) end

local function safely(what, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then dlog(what .. ' ERREUR : ' .. tostring(err)) end
	return ok
end

local function story() return require('scripts/antidote_data').story or {} end

--- Échelle d'un tableau : celle de la campagne, agrandie si l'écran le déborde (32:9).
-- narration_background.lua dessine floor(_S(largeur * échelle)), centré et posé en bas.
function intro.cover(image)
	local quad = quadLoader.allQuads[image]
	-- getScreenWidth et non scrW : le jeu ne donne pas cette globale aux mods.
	if not (quad and quad.w and _S and getScreenWidth and getScreenHeight) then return intro.SCALE end
	local scrW, scrH = getScreenWidth(), getScreenHeight()
	local unit = _S(1000) / 1000
	if math.floor(quad.w * intro.SCALE * unit) >= scrW and math.floor(quad.h * intro.SCALE * unit) >= scrH then
		return intro.SCALE
	end
	return math.max(intro.SCALE, (scrW + 1) / (quad.w * unit), (scrH + 1) / (quad.h * unit))
end

--- Pages de l'écran : les textes qui se suivent sur la même image vont ensemble. Sans image
-- peinte, les textes restent, sur fond noir.
-- @param lines { { image, key }, ... }
function intro.pages(lines)
	local pages, last = {}, nil
	for _, line in ipairs(lines) do
		if not last or last.image ~= line.image then
			local look = quadLoader.allQuads[line.image] and story_painter.PAGES[line.image]
			local r, g, b = unpack(look and look.background or { 0, 0, 0 })
			last = { image = line.image, text = {}, backgroundColor = color(r, g, b, 255), background = {},
				alignTextToRight = look and look.textRight }
			if look then
				last.background[1] = { quad = line.image, align = gui.SIDES.BOTTOM, scale = intro.cover(line.image), depth = 0 }
			end
			pages[#pages + 1] = last
		end
		last.text[#last.text + 1] = _T(line.key)
	end
	return pages
end

--- Rend la partie au joueur, une seule fois, même si une étape échoue.
local function release()
	local state = current
	if not state then return end
	current = nil
	-- La partie d'abord : layerRenderer:draw parcourt une liste de longueur figée.
	safely('reprise', game.startMainStates)
	safely('reprise des touches', game.startInputHandler)
	safely('etat', gameStateService.removeState, gameStateService, state)
	safely('couche', layerRenderer.removeLayer, layerRenderer, state)
	safely('clavier', inputService.removeHandler, inputService, state)
	safely('HUD', game.removeHUDBlocker, state)
	for _, method in ipairs({ 'setInputState', 'setCameraEnabled' }) do
		safely(method, function()
			local player = getPlayerActor()
			if player then player[method](player, true) end
		end)
	end
	if state.prompt then safely('invite', state.prompt.kill, state.prompt) end
end

-- Entre la fin du chargement et l'ouverture de l'écran, la carte se verrait environ une
-- seconde : un voile noir la couvre, le temps que l'écran s'ouvre et jamais plus. Ce qui
-- empêche de l'ouvrir et se voit (fenêtre, dialogue, pause) lève le voile aussitôt.
local veil = nil

--- Autre chose à montrer au joueur : le voile le cacherait.
local function otherShown()
	local ok, shownNow = pcall(function()
		return frameController:getFrameCount() > 0 or dialogueHandler:isActive()
			or mainMenu:getIngameMenuCreated()
	end)
	return ok and shownNow and true or false
end

local function drawVeil()
	if not waiting or otherShown() then return end
	local g = love.graphics
	g.push()
	g.origin()
	g.setColor(0, 0, 0, 255)
	g.rectangle('fill', 0, 0, getScreenWidth() * 2, getScreenHeight() * 2)
	g.setColor(255, 255, 255, 255)
	g.pop()
end

local function coverMap()
	if veil then return end
	local object = { draw = function() safely('voile', drawVeil) end }
	if safely('voile', function()
		local base = tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
		priorityRenderer:add(object, base + intro.VEIL_OFFSET)
	end) then veil = object end
end

local function uncoverMap()
	if not veil then return end
	local object = veil
	veil = nil
	safely('voile', function() priorityRenderer:remove(object) end)
end

--- Ferme tout, sans fondu, et rend la mémoire des images. Sans effet si rien n'est ouvert.
function intro.stop()
	waiting = nil
	uncoverMap()
	local screen = alive
	release()
	if not screen or safely('fermeture', screen.kill, screen) then
		alive, spent = nil, false
		story_painter.forget()
	end
end

--- Une panne pendant l'écran rend la partie.
local function guard(what, fn, ...)
	if safely(what, fn, ...) then return true end
	intro.stop()
	return false
end

local function newState()
	local state = { LAYER_PRIORITY = intro.LAYER_PRIORITY }

	function state:update()
		guard('souris', camera.updateMousePosition, camera)
	end

	function state:draw()
		local g = love.graphics
		local ok = guard('dessin', function()
			g.setColor(255, 255, 255, 255)
			g.setCanvas(game.mainFrameBufferObject)
			g.clear(0, 0, 0, 1)
			gui.performDrawing()
			g.setCanvas()
			g.draw(game.mainFrameBufferObject)
		end)
		if not ok then safely('toile', g.setCanvas) end
	end

	-- Rien d'autre ne reçoit de touche tant que l'écran est là.
	local function press(skip)
		return function(_, key)
			guard('touche', key == skip and state.screen.close or state.screen.onKeyPress, state.screen, key)
			return true
		end
	end
	local function swallow() return true end
	state.handleKeyPress, state.onJoyPress = press(intro.SKIP_KEY), press(intro.SKIP_BUTTON)
	state.handleKeyRelease, state.onJoyRelease = swallow, swallow
	return state
end

local function showScreen(state, pages)
	local screen = gui.create('NarrationBackground')
	state.screen, alive = screen, screen -- d'abord : une panne plus bas doit pouvoir le fermer
	local advance = screen.advance
	function screen:advance()
		if not self.advancing then guard('page', advance, self) end
	end
	function screen:close()
		self.finishing = true
		self:setCanHover(false) -- pendant le fondu, clics et touches vont déjà au jeu
		release()
	end
	function screen.onKill()
		alive, spent = nil, true
		release()
	end
	screen:setSize(getScreenSize())
	screen:setConfig(pages)
	screen:bringUp()
end

--- « Passer », avec l'élément et le texte des cinématiques du jeu.
local function showPrompt(state)
	local prompt = gui.create('HUDKeyPrompt')
	state.prompt = prompt
	prompt:setBinding('ESC', 'x')
	prompt:setText(_T('PROMPT_SKIP_CUTSCENE', '(HOLD) Skip cutscene'))
	prompt:bringUp(1)
	prompt:setPos(_SH(30), _SH(30))
end

local function open(lines)
	local pages = intro.pages(lines or story())
	if #pages == 0 then error('aucun texte') end
	local state = newState()
	current = state
	showScreen(state, pages)
	safely('invite', showPrompt, state)
	game.stopMainStates()
	game.stopInputHandler()
	gameStateService:addState(state)
	layerRenderer:addLayer(state)
	inputService:addHandler(state, intro.INPUT_DEPTH)
	game.addHUDBlocker(state)
	local player = getPlayerActor()
	if player then
		player:setInputState(false)
		player:setCameraEnabled(false)
	end
	dlog(#pages .. ' pages')
end

--- À la fin du chargement. La scène ds_intro du jeu finit dès les premières images : c'est
-- donc maintenant qu'on sait si le niveau commence vraiment.
-- @param seen partie rechargée, ou introduction déjà passée
function intro.prepare(world, seen)
	-- Une mort garde le même monde : ce qui a été vu, ou repris d'une sauvegarde, le reste.
	if seen then shown[world] = true end
	waiting = not shown[world] and { world = world, left = intro.PATIENCE } or nil
	-- Peintes maintenant, derrière l'écran de chargement (moins d'une seconde).
	if waiting then
		safely('images', story_painter.load, story())
		coverMap()
	end
end

--- Une image de jeu : ouvre l'écran dès que rien d'autre n'est affiché.
function intro.update(dt)
	if spent then
		spent = false
		story_painter.forget()
	end
	local wait = waiting
	if not wait then return end
	wait.left = wait.left - dt
	guard('ouverture', function()
		if bonus_window.canOpen() then
			waiting, shown[wait.world] = nil, true
			open()
		elseif wait.left <= 0 then
			intro.stop()
			dlog('abandonnee : autre chose est affiche')
		elseif veil then
			-- Une longue image (fin de chargement) ne compte que pour un dixième de seconde.
			wait.veiled = (wait.veiled or 0) + math.min(dt, 0.1)
			if wait.veiled >= intro.VEIL_MAX or otherShown() then
				uncoverMap()
				dlog('voile levé avant l\'écran')
			end
		end
	end)
end

--- Le même écran, tout de suite, avec d'autres textes (la fin, scripts/ending.lua).
-- L'appelant s'est assuré que rien d'autre n'est affiché. @return vrai si l'écran est ouvert
function intro.show(lines)
	if current or alive then return false end
	safely('images', story_painter.load, lines)
	return guard('ouverture', open, lines) and current ~= nil
end

--- L'écran est-il encore là, fondu de sortie compris ?
function intro.isShowing() return current ~= nil or alive ~= nil end

--- L'écran doit-il encore s'ouvrir ?
function intro.isPending() return waiting ~= nil end

--- L'écran est-il ouvert ?
function intro.isOpen() return current ~= nil end

return intro
