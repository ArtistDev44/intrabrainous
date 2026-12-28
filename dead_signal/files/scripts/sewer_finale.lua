-- DEAD SIGNAL — ANTIDOTE : le compteur et la fin de la horde des égouts.
--
-- Suit scripts/sewer_horde.lua sans toucher au combat ni au joueur :
--   - un compteur vert, en haut au centre (hud_overlay.setTally) ;
--   - un palier tous les cent morts : le chiffre grossit un instant, un tic ;
--   - la dernière vague est nommée le temps de son arrivée ;
--   - le dernier mort : silence net (musique, grondement, cris et radio se taisent), l'écran
--     reste nu, puis le total revient, et la musique remonte doucement. La partie continue.
-- Mort, sortie, scène du soin, fin de partie : le compteur disparaît, rien ne reste coupé.
-- Rien n'est sauvegardé ici : à la reprise d'un combat, la horde réémet ses événements ; une
-- horde déjà finie (sewer_horde.DONE) n'en émet plus, la fin ne rejoue pas.
--
-- Lu par d'autres modules : owner.sewerFinale.hush (part de la musique, sewer_mood.lua) et
-- owner.sewerFinale.quiet (cris et radio retenus, zombie_talk.lua et radio.lua).
local log = require('scripts/log')
local audio_director = require('scripts/audio_director')
local hud_overlay = require('scripts/hud_overlay')
local sewer_horde = require('scripts/sewer_horde')

local finale = {}

finale.STEP = 75             -- morts entre deux paliers
finale.MARK = 1.8            -- s : durée d'un palier
finale.MARK_SOUND = 'ds_ui_confirm'
finale.LAST = 4              -- s : la dernière vague nommée
-- Après le dernier mort, en secondes de jeu.
finale.STILL = 1.8           -- rien à l'écran
finale.FADE = 0.8            -- le total apparaît
finale.UNTIL = 7             -- puis s'efface, en OUT secondes
finale.OUT = 1.5
finale.QUIET = 6             -- ni cri ni radio
finale.SILENCE = 8           -- musique coupée, puis rendue en RETURN secondes
finale.RETURN = 6

local function dlog(msg) log.write('[Horde fin] ' .. tostring(msg)) end

local function show(view)
	local ok, err = pcall(function() hud_overlay.get():setTally(view) end)
	if not ok then dlog('compteur : ' .. tostring(err)) end
end

function finale.stop(owner)
	if owner then owner.sewerFinale = nil end
	show(nil)
end

function finale.onEvent(event, info, owner)
	if event == 'start' then
		local ok, err = pcall(require, 'localization/sewer_horde')
		if not ok then dlog('textes anglais seulement : ' .. tostring(err)) end
		local killed = info.killed or 0
		owner.sewerFinale = { count = killed, hush = 1, mark = 0, last = 0,
			next = (math.floor(killed / finale.STEP) + 1) * finale.STEP }
		return
	end
	local state = owner.sewerFinale
	if not state then return end
	if event == 'kill' then
		state.count = info.killed
		-- Le dernier mort n'a pas de tic : le silence d'abord.
		if info.killed >= state.next and info.killed < info.total then
			state.next = (math.floor(info.killed / finale.STEP) + 1) * finale.STEP
			state.mark = finale.MARK
			audio_director.play(finale.MARK_SOUND)
		end
	elseif event == 'wave_start' then
		if info.wave == info.waves then state.last = finale.LAST end
	elseif event == 'end' then
		if info.reason ~= 'cleared' then
			finale.stop(owner)
			return
		end
		state.count, state.over, state.hush, state.quiet = info.killed, 0, 0, true
		show(nil)
	end
end

sewer_horde.listen(finale.onEvent)

--- Le total après le silence : opacité selon le temps écoulé.
local function fade(t)
	if t < finale.STILL then return 0 end
	if t < finale.UNTIL then return math.min(1, (t - finale.STILL) / finale.FADE) end
	return math.max(0, 1 - (t - finale.UNTIL) / finale.OUT)
end

local function step(owner, state, dt)
	local player = getPlayerActor()
	if not player or player:isDead() then
		finale.stop(owner)
		return
	end
	-- Une scène (le soin) fige le temps ; le HUD ne dessine pas le compteur pendant elle.
	if cutscene.state:getCutscene() then return end
	if state.over then
		state.over = state.over + dt
		local t = state.over
		state.quiet = t < finale.QUIET
		state.hush = math.max(0, math.min(1, (t - finale.SILENCE) / finale.RETURN))
		local alpha = fade(t)
		show(alpha > 0 and { count = state.count, alpha = alpha, label = 'silence', final = true } or nil)
		if t >= finale.SILENCE + finale.RETURN then finale.stop(owner) end
		return
	end
	local status = sewer_horde.status(owner)
	if not status or status.phase == 'over' then -- horde abandonnée sans fin annoncée
		finale.stop(owner)
		return
	end
	state.mark = math.max(0, state.mark - dt)
	state.last = math.max(0, state.last - dt)
	show({ count = state.count, alpha = 1, pop = math.min(1, state.mark / 0.6),
		label = state.last > 0 and 'last' or 'kills' })
end

--- Une image de jeu, après sewer_horde.update. Une panne retire le compteur et rend le son.
function finale.update(owner, dt)
	local state = owner.sewerFinale
	if not state then return end
	local ok, err = pcall(step, owner, state, dt)
	if not ok then
		dlog('ERREUR, abandonné : ' .. tostring(err))
		finale.stop(owner)
	end
end

return finale
