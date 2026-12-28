-- DEAD SIGNAL — le temps qui reste à Steve, sur ANTIDOTE seulement, sur le retour.
--
-- Aucun compte à rebours à l'aller. Quand Sean prend l'antidote (scène ds_antidote, que
-- l'objectif « trouver l'antidote » démarre en se terminant, recit.py), il reste
-- config.steve.minutes de jeu pour le rapporter. À zéro Steve se transforme : mission
-- perdue, par l'écran d'échec du jeu. Coupé avec Fuite : un seul but à la fois.
-- Le compte part quand la scène de l'antidote est passée, s'arrête pendant une cinématique,
-- et pour de bon quand la scène de fin (ds_soin) commence. En pause, dans un menu et pendant
-- l'écran d'introduction, le jeu n'appelle plus controller:update : rien n'avance.
--
-- Sauvegarde : le temps restant est un « fact » du joueur (actor.lua:383 setFact, 387
-- getFact), un simple nombre que le jeu sans le mod relit sans s'en servir.
--   Revenir à la dernière sauvegarde ne recharge aucun fichier : world:reset (world.lua:1415)
--   vide la table des facts (actor.lua:494), puis y remet celle de la sauvegarde. Or save()
--   (actor.lua, « facts ») donne au monde la table du joueur elle-même, donc une table vidée.
--   On laisse alors cette table à la sauvegarde et le joueur continue avec une copie.
--
--   La sauvegarde automatique se fait à la prise. Faite avant notre premier passage, elle
--   n'a pas de temps : le jeu, qui a gardé la scène passée (world.lua:5056), redonne alors
--   tout le temps. Les sauvegardes du compte précédent (« ds_steve », compté dès l'aller)
--   ne sont plus lues : après l'antidote, elles redonnent aussi tout le temps.
--
-- API du jeu, prouvée dans _reference/api_dump :
--   game/game.lua:914 goToGameOverState(texte, objet filmé) -> player_controller.lua:5133
--     onGameOver : état player_game_over, ralenti, ennemis figés, puis createGameOverIndicator
--     sans le texte. Même appel que Steve touché (actors/steve_intravenous.lua:114) et que
--     missionFailureOnDeath (actor.lua:2004). Sans effet sur un joueur déjà perdu ;
--   player_controller.lua:5254 : gui.create('GameOverIndicator') puis game.addHUDElement ;
--   gui/hud/dead_indicator.lua : hériter de GameOverIndicator en changeant setupText suffit
--     pour changer le texte ; gui.register (engine/gui.lua:1230) refuse un nom déjà pris ;
--   player/states/player_dead.lua : DEAD = true, hérité par player_game_over ; la touche
--     recharger y appelle worldObject:beginReset (retour à la dernière sauvegarde) ;
--   cutscene.lua:911 : une scène compte comme jouée dès son début.
local steve_timer = {}

local antidote = require('scripts/antidote')
local config = require('scripts/config')
local escape = require('scripts/escape')
local escape_hud = require('scripts/escape_hud')
local hud = require('scripts/hud')
local hud_overlay = require('scripts/hud_overlay')
local log = require('scripts/log')

steve_timer.FACT = 'ds_steve_back'        -- secondes restantes
steve_timer.GRACE = 'ds_steve_back_grace' -- les secondes de config.steve.reload ont servi
steve_timer.FOUND = 'ds_antidote'
steve_timer.CURED = 'ds_soin'
steve_timer.PANEL = 'DSSteveLost'
steve_timer.FADE = 0.4               -- s
steve_timer.START = { key = 'ds_steve_20', text = 'Get the antidote to Steve — 20 minutes left' }
steve_timer.ALERTS = {
	{ at = 600, key = 'ds_steve_10', text = 'Steve is getting worse — 10 minutes left' },
	{ at = 300, key = 'ds_steve_5', text = 'Steve is delirious — 5 minutes left' },
	{ at = 120, key = 'ds_steve_2', text = 'Steve is fading — 2 minutes left', danger = true },
	{ at = 60, key = 'ds_steve_1', text = 'Steve is turning — 1 minute left', danger = true },
}

local view = nil -- { left, at = heure du dernier calcul, fade } ; nil = rien à l'écran
local layer = nil

local function dlog(msg) log.write('[Steve] ' .. tostring(msg)) end

local function kept(player, name)
	local value = player:getFact(name)
	return type(value) == 'number' and value == value and value or nil
end

local function remember(player, state)
	local saved = game.worldObject and game.worldObject.playerSaveData
	if saved and saved.facts ~= nil and saved.facts == player.facts then
		local copy = {}
		for name, value in pairs(saved.facts) do copy[name] = value end
		player.facts = copy
	end
	player:setFact(steve_timer.FACT, state.left)
	if state.grace then player:setFact(steve_timer.GRACE, 1) end
end

--- Temps à la prise ou au rechargement. Sans temps gardé (prise, ou sauvegarde faite à la
-- prise) : tout le temps, annoncé. Trop peu pour finir le trajet : on en rend une fois,
-- sinon une telle sauvegarde serait perdue d'avance. Cette même sauvegarde en rend
-- toujours autant ; celles faites ensuite n'en rendent plus.
local function begin(state, player)
	local total = config.steve.minutes * 60
	local floor = math.min(total, config.steve.reload)
	local saved = kept(player, steve_timer.FACT)
	state.left = math.min(total, saved or total)
	if state.left < floor and not kept(player, steve_timer.GRACE) then
		state.left, state.grace = floor, true
	end
	-- Les alertes déjà dépassées ne resservent pas.
	state.alert = 1
	while steve_timer.ALERTS[state.alert] and steve_timer.ALERTS[state.alert].at >= state.left do
		state.alert = state.alert + 1
	end
	if not saved then hud.message(_T(steve_timer.START.key, steve_timer.START.text), 6) end
	dlog('reste ' .. math.floor(state.left) .. ' s' .. (state.grace and ' (rendues au chargement)' or ''))
end

local function warn(state)
	local alert = steve_timer.ALERTS[state.alert]
	if not alert or state.left > alert.at then return end
	state.alert = state.alert + 1
	hud.message(_T(alert.key, alert.text), 4, nil, { danger = alert.danger })
end

--- L'écran d'échec du jeu, avec notre texte à la place de « MISSION FAILURE ».
local function showLost()
	if not gui.elements[steve_timer.PANEL] then
		gui.register(steve_timer.PANEL, { setupText = function(self)
			self:setText(_T('ds_steve_lost', 'STEVE DID NOT MAKE IT: MISSION FAILED'))
		end }, 'GameOverIndicator')
	end
	game.addHUDElement(gui.create(steve_timer.PANEL))
end

local function lose(owner, player)
	dlog('temps écoulé : mission perdue')
	-- Le jeu filme Steve. Pas avec Vision nocturne : hors de la vue du joueur, tout est noir.
	local filmed = not owner.features.night and game.getObjectByID('steve') or nil
	local own = rawget(player, 'createGameOverIndicator')
	player.createGameOverIndicator = function(self)
		self.createGameOverIndicator = own
		local ok, err = pcall(showLost)
		if ok then return end
		dlog('texte ERREUR, écran du jeu gardé : ' .. tostring(err))
		self:createGameOverIndicator()
	end
	local ok, err = pcall(game.goToGameOverState, nil, filmed)
	player.createGameOverIndicator = own
	if not ok then error(err, 0) end
end

local function step(owner, state, dt)
	local player = getPlayerActor()
	local counting = player and cutscene:hasPlayedCutsceneID(steve_timer.FOUND) and not cutscene.state:getCutscene()
		and not player:isDead() and not (player.state and player.state.DEAD)
	if cutscene:hasPlayedCutsceneID(steve_timer.CURED) then state.over, counting = true, false end
	if not counting then
		view = nil
		return
	end
	if not state.left then begin(state, player) end
	-- Mutator Debug : le compte s'affiche mais attend.
	state.left = math.max(0, state.left - (owner.features.debug and 0 or dt))
	remember(player, state)
	if state.left > 0 then
		warn(state)
		view = view or { fade = 0 }
		view.left, view.at = state.left, love.timer.getTime()
	else
		state.over, view = true, nil
		lose(owner, player)
	end
end

local function put(g, text, x, y, font, color, alpha, outline)
	local dark = hud_overlay.COLORS.outline
	g.setFont(font)
	g.setColor(dark[1], dark[2], dark[3], 230 * alpha)
	for dx = -outline, outline, outline do
		for dy = -outline, outline, outline do
			if dx ~= 0 or dy ~= 0 then g.print(text, x + dx, y + dy) end
		end
	end
	g.setColor(color[1], color[2], color[3], 255 * alpha)
	g.print(text, x, y)
end

--- « STEVE 19:59 » en haut au centre : la place du compte de Fuite, jamais affichés
-- ensemble. Même police, mêmes couleurs, même contour que le HUD du mod.
local function draw()
	local now = love.timer.getTime()
	if now - view.at > hud_overlay.STALE_AFTER or game.hudHidden then
		view.fade, view.drawn = 0, nil
		return
	end
	view.fade = math.min(1, view.fade + (now - (view.drawn or now)) / steve_timer.FADE)
	view.drawn = now
	local g, colors = love.graphics, hud_overlay.COLORS
	local options = config.hud and config.hud.overlay or {}
	local sizes = options.largeText and hud_overlay.FONTS_LARGE or hud_overlay.FONTS
	local big, small = fonts.get('pixellari' .. sizes.value), fonts.get('pixellari' .. sizes.label)
	local w, h = g.getWidth(), g.getHeight()
	local outline = math.max(1, math.floor(h / 540 + 0.5))
	local name = hud_overlay.upper(_T('ds_steve_label', 'Steve'))
	local time = escape.formatTime(view.left)
	local urgent = view.left <= config.steve.urgent
	local alpha = view.fade
	-- Un battement par seconde, avec le chiffre qui change.
	if urgent and not options.reducedMotion then alpha = alpha * (0.55 + 0.45 * (view.left % 1)) end
	-- Largeur prise sur des zéros : le texte ne tremble pas quand les chiffres changent.
	local nameW = small:getWidth(name) + 5 * outline
	local timeW = big:getWidth((time:gsub('%d', '0')))
	local x = math.floor((w - nameW - timeW) / 2)
	local y = math.floor(h * escape_hud.LAYOUT.timerY)
	local previous = g.getFont and g.getFont() or nil
	if g.setBlendMode then g.setBlendMode('alpha', 'alphamultiply') end
	put(g, name, x, y + big:getHeight() - small:getHeight(), small,
		urgent and colors.danger or colors.dim, alpha, outline)
	put(g, time, x + nameW, y, big, urgent and colors.danger or colors.text, alpha, outline)
	g.setColor(255, 255, 255, 255)
	if previous then g.setFont(previous) end
end

--- Une panne d'affichage ne retire que l'affichage : les messages préviennent encore.
local function drawLayer(self)
	if not view or self.broken then return end
	local ok, err = pcall(draw)
	if not ok then
		self.broken = true
		dlog('affichage ERREUR, retiré : ' .. tostring(err))
	end
end

local function start()
	local ok, err = pcall(require, 'localization/steve_timer')
	if not ok then dlog('textes anglais seulement : ' .. tostring(err)) end
	-- Jamais retirée : une couche ôtée pendant un chargement fait planter le jeu (hud_overlay.lua).
	layer = layer or { LAYER_PRIORITY = hud_overlay.LAYER_PRIORITY, draw = drawLayer }
	layerRenderer:addLayer(layer)
	return {}
end

--- Une image de jeu. owner : le contrôleur, qui oublie owner.steve à chaque chargement.
-- Une panne arrête le compte, jamais la partie : la mission reste gagnable, sans limite.
function steve_timer.update(owner, dt)
	if not (config.steve.enabled and antidote.isMap(owner.currentMapID)) or owner.features.escape then return end
	if owner.steve and owner.steve.over then return end
	local ok, err = pcall(function()
		owner.steve = owner.steve or start()
		step(owner, owner.steve, dt)
	end)
	if ok then return end
	view, owner.steve = nil, { over = true }
	dlog('ERREUR, compte à rebours arrêté : ' .. tostring(err))
end

--- Fin de la partie en cours, ou nouveau chargement.
function steve_timer.stop(owner)
	owner.steve, view = nil, nil
end

return steve_timer
