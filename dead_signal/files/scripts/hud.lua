-- DEAD SIGNAL — HUD, messages et écrans (défensif)
--
-- API observee dans les scripts du jeu :
--   - game:createPopup(largeur, titre, contenu, fontTitre, fontContenu, anime, nil)
--     puis popup:setAnimated(false), popup:setAlphaTarget(1),
--     popup:addButton(...), popup:bringUp(), popup:center(),
--     frameController:push(popup)   (game.lua child165 line 1416,
--     workshop.lua child63 line 231)
--   - game:createHUDEventNotifier(...) + classes derivees de HUDEventNotifier
--     enregistrees par gui.register(nom, table, 'HUDEventNotifier')
--     (game/gui/hud/hud_event_notifier.lua, hud_money_pickup_display.lua)
--   - game:addHUDElement(element) / game:removeHUDElement(element)
--
-- Chaque appel GUI est enveloppe dans un pcall : si l'API differe, le mod se
-- dégrade en messages journal (print) au lieu de planter.
-- Les compteurs et messages en jeu passent par scripts/hud_overlay.lua.
local hud = {}

local config = require('scripts/config')
local log = require('scripts/log')
local hud_overlay = require('scripts/hud_overlay')

hud.available = { popup = false, notifier = false, element = false }
hud.lastError = nil

local function dlog(msg)
	log.write('[hud] ' .. tostring(msg))
end

--- Traduit une cle (repli : la cle elle-meme si _T absent).
local function tr(key, default)
	if _T then
		local ok, v = pcall(_T, key, default or key)
		if ok and v then return v end
	end
	return default or key
end

--- Formate une chaine avec des arguments (%d etc.).
local function fmt(str, ...)
	local ok, v = pcall(string.format, str, ...)
	if ok then return v end
	return str
end

--- Le contrôleur dit quand le mode Zombie tourne et quand le joueur est mort.
function hud.setProbes(zombie, dead)
	hud_overlay.zombieProbe, hud_overlay.deadProbe = zombie, dead
end

function hud.isZombie()
	return hud_overlay.isZombie ~= nil and hud_overlay.isZombie()
end

function hud.clearMessages()
	hud_overlay.get():clear()
end

--- Message bref a l'ecran (début de vague, alerte, ramassage...).
-- Signature REELLE observee (keychain.lua proto child8 line 267 + game.lua
-- proto child191 line 928 + hud_pickup_controller.lua proto child4 line 76 +
-- hud_event_notifier.lua proto child8 line 98) :
--   game.createHUDEventNotifier(displayTop, displayBottom, spriteQuad, soundName)
-- APPEL EN DOT (point), SANS self implicite : le keychain passe exactement
-- 4 args (header, nom, pickupNotifySprite='hud_pickup_key',
-- pickupNotifySound='interact_keys_pickup'). Un appel en DEUX-POINTS
-- (game:createHUDEventNotifier(...)) insère un self implicite qui décale
-- tous les arguments : icon recoit bottomText ('' ou nombre) ->
-- quadLoader:getQuadStructure(icon) = nil -> allocateSprite indexe
-- struct.w sur nil -> CRASH ASYNCHRONE de la boucle de dessin
-- (engine/gui.lua ligne 2343, hud_event_notifier.lua updateSprites).
-- Verifie par disassembly : createHUDEventNotifier(r0..r3) ->
-- displayGenericNotifier(controller, r0..r3) -> elem:setDisplay(r0..r3) ->
-- self.topText=r0, self.bottomText=r1, self.icon=r2, self.showSound=r3.
-- Le quad DOIT etre enregistre dans quadLoader.allQuads (bs_ui.txt parse
-- au boot par game/textures.lua). 'hud_pickup_key' est le quad utilise par
-- le keychain vanilla pour ce meme appel.
-- Modes (config.hud.messageMode) : 'overlay' | 'notifier' | 'popup' | 'log'.
-- 'overlay' (défaut) : message centré sans cadre (scripts/hud_overlay.lua) ;
-- le notifier ci-dessus devient le repli si la couche n'est pas affichable.
-- @param options { danger = true } pour l'accent rouge (toujours avec du texte)
function hud.message(text, duration, soundName, options)
	duration = duration or 3
	local mode = (config.hud and config.hud.messageMode) or 'notifier'
	if mode == 'overlay' then
		local overlay = hud_overlay.get()
		if overlay:message(text, duration, options) then return true end
		mode = 'notifier'
		-- Mode Zombie : jamais d'encart à icône. La couche est posée au besoin.
		if hud.isZombie() then
			if overlay:apply() and overlay:message(text, duration, options) then return true end
			mode = 'log'
		end
	end
	if mode == 'log' then
		dlog('message : ' .. tostring(text))
		return true
	end
	if mode == 'notifier' then
		local ok = pcall(function()
			if not (game and game.createHUDEventNotifier) then
				error('createHUDEventNotifier absent')
			end
			local quad = (config.hud and config.hud.notifierQuad)
				or 'hud_pickup_key'
			-- DOT syntax : 4 args, pas de self implicite (voir commentaire)
			game.createHUDEventNotifier(tostring(text), '', quad,
				soundName or nil)
			hud.available.notifier = true
		end)
		if ok then return true end
		dlog('notifier a echoue, repli popup : ' .. tostring(text))
		-- repli immediat sur popup (mode auto)
	end
	-- popup modal (signature confirmee par game.lua proto child165 line 1416
	-- et workshop.lua firstTimeModChangePopup : DOT, 7 args)
	local ok = pcall(function()
		if not (game and game.createPopup) then error('createPopup absent') end
		local p = game.createPopup(420, tr('ds_title', 'Zombie Mode - Intrabrainous'), tostring(text),
			'pixellari24', 'pixellari20', true, nil)
		if p then
			if p.setAnimated then p:setAnimated(true) end
			if p.setAlphaTarget then p:setAlphaTarget(1) end
			if p.bringUp then p:bringUp(1000) end
			if p.center then p:center() end
			if frameController and frameController.push then
				frameController:push(p)
			end
		end
		hud.available.popup = true
	end)
	if ok then return true end
	hud.lastError = 'aucune API HUD disponible'
	dlog('message (repli journal) : ' .. tostring(text))
	return false
end

--- Message de vague formate.
function hud.waveMessage(wave)
	hud.message(fmt(tr('ds_msg_wave_start', 'Vague %d'), wave), 3)
end

local KILL_NAMES = { { 'normal', 'Normaux' }, { 'sprinter', 'Sprinters' }, { 'tank', 'Tanks' },
	{ 'spitter', 'Lanceurs' }, { 'exploder', 'Explosifs' }, { 'screamer', 'Hurleurs' } }

--- Le total, puis dessous les seuls types tués : « Normaux 11, Sprinters 3 ».
-- Six nombres nus, sans légende, ne disaient rien.
function hud.killsText(kills)
	local total, parts = 0, {}
	for _, entry in ipairs(KILL_NAMES) do
		local count = kills[entry[1]] or 0
		total = total + count
		if count > 0 then
			parts[#parts + 1] = fmt('%s %d', tr('ds_gameover_kills_' .. entry[1], entry[2]), count)
		end
	end
	return fmt('%s : %d', tr('ds_gameover_kills', 'Éliminations'), total)
		.. (#parts > 0 and '\n' .. table.concat(parts, ', ') or '')
end

--- Construit le texte des statistiques de fin de run.
function hud.statsText(stats)
	if stats.escape then return hud.escapeText(stats.escape) end
	local lines = {
		fmt('%s : %d', tr('ds_gameover_waves', 'Vagues survécues'), stats.waves or 0),
		fmt('%s : %d', tr('ds_gameover_score', 'Score'), stats.score or 0),
		fmt('%s : %s', tr('ds_gameover_time', 'Temps de survie'), stats.timeText or '?'),
		hud.killsText(stats.kills or {}),
		fmt('%s : %s', tr('ds_gameover_seed', 'Graine du run'), tostring(stats.seed or '?')),
	}
	if stats.wave then
		local record = stats.record
		local best = record and fmt(tr('ds_gameover_record_value', 'vague %d, %d tués'),
			record.wave, record.kills)
		local verdict = stats.newRecord
			and (tr('ds_gameover_new_record', 'NOUVEAU RECORD !')
				.. (best and ' (' .. tr('ds_gameover_previous', 'ancien') .. ' : ' .. best .. ')' or ''))
			or best and tr('ds_gameover_record', 'Record à battre') .. ' : ' .. best
		table.insert(lines, 1, fmt('%s : %d — %s : %d', tr('ds_gameover_wave_reached', 'Vague atteinte'),
			stats.wave, tr('ds_gameover_killed', 'Tués'), stats.totalKills or 0))
		if verdict then table.insert(lines, 2, verdict) end
	end
	return table.concat(lines, '\n')
end

--- Écran de fin de partie (popup avec statistiques).
-- Pattern reel observe (game.lua proto child165 line 1416, popup de
-- confirmation de redemarrage) :
--   local p = game.createPopup(largeur, titre, contenu, 'pixellari24',
--     'pixellari20', true, nil)          -- DOT, 7 args, sans self
--   p:setAnimated(false) ; p:setAlphaTarget(1) ; p:bringUp(1000)
--   local btn = p:addButton('pixellari20', texte, callback)  -- FONT D'ABORD
--   p:center() ; frameController:push(p)
-- @param stats table {waves, score, timeText, kills={normal,sprinter,tank,spitter,exploder,screamer}, seed}
-- @param onRestart fonction appelee si le joueur choisit Recommencer
function hud.gameOver(stats, onRestart)
	local text = hud.statsText(stats)
	local ok = pcall(function()
		if not (game and game.createPopup) then error('createPopup absent') end
		local p = game.createPopup(520,
			stats.title or tr('ds_gameover_title', 'VOUS ÊTES MORT'), text,
			'pixellari24', 'pixellari20', true, nil)
		if not p then error('popup nil') end
		if p.setAnimated then p:setAnimated(false) end
		if p.setAlphaTarget then p:setAlphaTarget(1) end
		if p.bringUp then p:bringUp(1000) end
		if p.addButton and onRestart then
			pcall(function()
				p:addButton('pixellari20',
					tr('ds_gameover_restart', 'Recommencer'), function()
						-- Ne fermer l'ecran qu'apres un restart accepte. En cas
						-- d'echec du reload, les stats restent disponibles.
						local callbackOk, restartResult = true, nil
						if onRestart then callbackOk, restartResult = pcall(onRestart) end
						if callbackOk and restartResult ~= false and p.kill then
							-- loadMap peut etre synchrone et deja invalider p.
							pcall(function() p:kill() end)
						elseif not callbackOk then
							dlog('echec callback Recommencer : ' .. tostring(restartResult))
						end
					end)
			end)
		end
		if p.center then p:center() end
		if frameController and frameController.push then
			frameController:push(p)
		end
		hud.available.popup = true
	end)
	if not ok then
		hud.lastError = 'gameOver popup a echoue'
		dlog('écran de mort (repli journal) :\n' .. text)
	end
	return ok
end

--- Statistiques du mode Fuite. stats vient de escape:stats().
function hud.escapeText(stats)
	local seconds = math.floor(stats.time or 0)
	local lines = {
		fmt('%s : %d:%02d', tr('ds_escape_time', 'Time'), math.floor(seconds / 60), seconds % 60),
		fmt('%s : %d', tr('ds_escape_kills', 'Zombies killed'), stats.kills or 0),
	}
	if stats.metres then
		lines[#lines + 1] = fmt('%s : %d m', tr('ds_escape_left', 'Distance to the exit'), stats.metres)
	end
	local record = stats.record
	local best = record and fmt('%d:%02d', math.floor(record.time / 60), record.time % 60)
	if stats.newRecord then
		lines[#lines + 1] = tr('ds_escape_new_record', 'NEW RECORD!')
			.. (best and ' (' .. tr('ds_escape_previous', 'previous') .. ' : ' .. best .. ')' or '')
	elseif best then
		lines[#lines + 1] = fmt('%s : %s', tr('ds_escape_record', 'Best time'), best)
	end
	return table.concat(lines, '\n')
end

--- Écran de réussite du mode Fuite, sur le modèle de hud.gameOver. Il ne
-- termine pas le niveau : Rejouer recharge la carte, Continuer ferme l'écran.
-- @param onClosed appelée une fois quand l'écran disparaît, quelle qu'en soit la cause
-- @return la popup, ou nil si l'API manque
function hud.escaped(stats, onRestart, onClosed)
	local shown = nil
	local ok, err = pcall(function()
		if not (game and game.createPopup) then error('createPopup absent') end
		local text = hud.escapeText({ time = stats.time, kills = stats.kills,
			record = stats.record, newRecord = stats.newRecord })
			.. '\n\n' .. tr('ds_escape_note', 'The game level itself is not completed.')
		local p = game.createPopup(520, tr('ds_escape_title', 'BREAKTHROUGH'), text,
			'pixellari24', 'pixellari20', true, nil)
		if not p then error('popup nil') end
		p:setAnimated(false)
		p:setAlphaTarget(1)
		p:bringUp(1000)
		-- gui : kill() appelle onKill, aussi quand le jeu ferme la fenêtre lui-même.
		local original, closed = p.onKill, false
		p.onKill = function(self, ...)
			if not closed then
				closed = true
				pcall(onClosed)
			end
			if original then return original(self, ...) end
		end
		p:addButton('pixellari20', tr('ds_escape_replay', 'Play again'), function()
			local accepted, result = pcall(onRestart)
			if accepted and result ~= false then
				pcall(function() p:kill() end)
			elseif not accepted then
				dlog('echec callback Rejouer : ' .. tostring(result))
			end
		end)
		p:addButton('pixellari20', tr('ds_escape_continue', 'Stay on the map'), function() p:kill() end)
		p:center()
		frameController:push(p)
		shown = p
	end)
	if not ok then dlog('écran de réussite impossible : ' .. tostring(err)) end
	return shown
end

--- Menu pause (popup avec boutons).
function hud.pause(onResume, onRestart, onQuit)
	local ok = pcall(function()
		if not (game and game.createPopup) then error('createPopup absent') end
		local p = game.createPopup(420, tr('ds_pause_title', 'Pause'), '',
			'pixellari24', 'pixellari20', true, nil)
		if not p then error('popup nil') end
		if p.setAnimated then p:setAnimated(false) end
		if p.setAlphaTarget then p:setAlphaTarget(1) end
		if p.bringUp then p:bringUp(1000) end
		if p.addButton then
			pcall(function() p:addButton('pixellari20', tr('ds_pause_resume', 'Reprendre'), function()
				if p.kill then p:kill() end if onResume then onResume() end end) end)
			pcall(function() p:addButton('pixellari20', tr('ds_pause_restart', 'Recommencer'), function()
				if p.kill then p:kill() end if onRestart then onRestart() end end) end)
			pcall(function() p:addButton('pixellari20', tr('ds_pause_quit', 'Quitter'), function()
				if p.kill then p:kill() end if onQuit then onQuit() end end) end)
		end
		if p.center then p:center() end
		if frameController and frameController.push then
			frameController:push(p)
		end
	end)
	if not ok then
		dlog('menu pause (repli journal)')
	end
	return ok
end

--- Affiche la couche « contextuelle ». false si le mode est désactivé ou si
-- l'API manque : hud.message et la ligne de statut reprennent alors le notifier.
function hud.applyOverlay(modDirectory)
	local cfg = config.hud or {}
	if cfg.messageMode ~= 'overlay' then return false end
	local overlay = hud_overlay.get()
	overlay:setModDirectory(modDirectory)
	overlay:configure(cfg.overlay)
	return overlay:apply()
end

function hud.restoreOverlay()
	return hud_overlay.get():restore()
end

function hud.overlayActive()
	return hud_overlay.get():isApplied()
end

--- Valeurs du moment, à chaque frame de jeu (voir hud_overlay tick).
function hud.tick(model, dt)
	hud_overlay.get():tick(model, dt)
end

--- Jauge et voile de l'infection (infection.lua view), ou nil pour les retirer.
function hud.infection(view)
	hud_overlay.get():setInfection(view)
end

--- Fiche « vous êtes infecté » (infection.lua), nil pour la retirer.
function hud.infectionCard(card, duration)
	hud_overlay.get():setCard(card, duration)
end

--- Liseré de blessure ; false s'il ne peut pas être dessiné.
function hud.hurt()
	return hud_overlay.get():hurt()
end

--- Alerte « munitions basses » au-dessus du panneau d'arme vanilla.
function hud.ammoAlert(duration)
	local zombie = config.hud and config.hud.zombie or {}
	if hud.isZombie() and not zombie.gauges then return true end -- aucun HUD de munitions
	if hud_overlay.get():ammoAlert(duration) then return true end
	return hud.message(tr('ds_hud_low_ammo', 'Munitions basses'), duration)
end

return hud
