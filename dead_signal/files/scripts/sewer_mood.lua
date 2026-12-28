-- DEAD SIGNAL — ANTIDOTE : l'ambiance de la horde des égouts.
--
-- Suit les vagues de scripts/sewer_horde.lua et ne touche à rien du combat :
--   - la musique (scripts/sewer_story.lua la lit) monte d'une vague à l'autre et retombe entre
--     deux ; étouffée au début, elle s'ouvre à la dernière ;
--   - le filtre rouge respire, seulement en retirant du rouge : on ne voit jamais moins bien
--     qu'avec le filtre fixe ; le souffle s'accélère avec les vagues ;
--   - une vague qui arrive s'entend et fait trembler l'écran ; la foule gronde en boucle, plus
--     fort quand ils sont nombreux ; à partir de la troisième vague, une secousse isolée de loin
--     en loin.
-- Réglage « mouvements réduits » : ni secousse ni respiration, les sons restent.
-- Mort, scène, fin du combat, sortie de la carte : tout revient à la normale. Rien n'est
-- sauvegardé : à la reprise d'une partie, la horde réémet ses événements.
local config = require('scripts/config')
local log = require('scripts/log')
local audio_director = require('scripts/audio_director')
local rage_view = require('scripts/rage_view')
local sewer_horde = require('scripts/sewer_horde')

local sewer_mood = {}

sewer_mood.ARRIVAL_SOUND = 'ds_horde_wave'
sewer_mood.RUMBLE_SOUND = 'ds_horde_rumble'
sewer_mood.TREMOR_SOUND = 'ds_horde_tremor'
sewer_mood.OVER_SOUND = 'ds_horde_over'

-- Par vague : musique (part du volume et des aigus du lieu), grondement (volume), respiration du
-- rouge (durée d'un souffle en s, part du rouge retirée au creux).
sewer_mood.WAVES = {
	{ music = 0.85, treble = 0.8, rumble = 0.25, period = 4.2, depth = 0.08 },
	{ music = 0.98, treble = 0.95, rumble = 0.32, period = 3.8, depth = 0.10 },
	{ music = 1.10, treble = 1.1, rumble = 0.40, period = 3.4, depth = 0.12 },
	{ music = 1.25, treble = 1.3, rumble = 0.48, period = 3.0, depth = 0.14 },
	{ music = 1.40, treble = 1.55, rumble = 0.56, period = 2.6, depth = 0.16 },
}
sewer_mood.PAUSE_MUSIC = 0.8        -- part gardée de la vague passée, entre deux vagues
sewer_mood.SUMMIT_HUSH = 0.45       -- avant la dernière vague : le calme avant
sewer_mood.PAUSE_RUMBLE = 0.08
sewer_mood.MUSIC_SMOOTH = 1.2       -- s : constante du glissement de la musique
sewer_mood.RUMBLE_SMOOTH = 1        -- s
sewer_mood.CROWD = 24               -- infectés debout : grondement plein
sewer_mood.ARRIVAL = { time = 0.9, force = 3, perWave = 0.7 }   -- secousse : s, px
sewer_mood.TREMOR = { from = 3, crowd = 20, every = 8, lastEvery = 4.5, time = 0.45, force = 2 }
sewer_mood.SHAKE_EVERY = 0.04       -- s entre deux à-coups

local function dlog(msg) log.write('[Horde ambiance] ' .. tostring(msg)) end

local function reduced()
	local overlay = config.hud and config.hud.overlay
	return overlay ~= nil and overlay.reducedMotion == true
end

local function stopRumble(state)
	local container = state.container
	state.container, state.gain = nil, 0
	if container then pcall(function() sound.manager:stopSound(container) end) end
end

--- Joue un coup lourd et le retient, pour le couper net à la fin.
local function shot(state, name)
	local ok, started, container = audio_director.play(name)
	if ok and started then state.shots[name] = started end
end

local function cut(state)
	for _, container in pairs(state.shots) do pcall(function() sound.manager:stopSound(container) end) end
	state.shots = {}
end

local function shake(state, time, force)
	if reduced() or (config.feedback and config.feedback.shake == false) then return end
	state.shakeLeft, state.shakeTime, state.force, state.wait = time, time, force, 0
end

function sewer_mood.onEvent(event, info, owner)
	if event == 'start' then
		sewer_mood.stop(owner)
		owner.sewerMood = { shots = {}, gain = 0, music = 1, treble = 1, phase = 0, side = 1, tremorIn = sewer_mood.TREMOR.every }
		return
	end
	local state = owner.sewerMood
	if not state then return end
	if event == 'wave_start' then
		state.tremorIn = info.wave == info.waves and sewer_mood.TREMOR.lastEvery or sewer_mood.TREMOR.every
		shot(state, sewer_mood.ARRIVAL_SOUND)
		if info.wave == info.waves then shot(state, sewer_mood.TREMOR_SOUND) end -- la dernière frappe double
		shake(state, sewer_mood.ARRIVAL.time, sewer_mood.ARRIVAL.force + sewer_mood.ARRIVAL.perWave * info.wave)
	elseif event == 'wave_end' then
		if info.wave < info.waves then audio_director.play(sewer_mood.OVER_SOUND) end
	elseif event == 'end' then
		state.shakeLeft = 0
		-- Tout abattu : silence net, ni son de fin ni grondement qui retombe.
		if info.reason == 'cleared' then
			cut(state)
			stopRumble(state)
		end
	end
end

sewer_horde.listen(sewer_mood.onEvent)

--- Volume et aigus de la musique, en parts de ceux du lieu (1 et 1 hors du combat).
function sewer_mood.music(owner)
	local state = owner.sewerMood
	if not state then return 1, 1 end
	-- Le silence d'après le dernier mort (scripts/sewer_finale.lua).
	local finale = owner.sewerFinale
	return state.music * (finale and finale.hush or 1), state.treble
end

local function glide(value, target, dt, tau)
	return value + (target - value) * (1 - math.exp(-dt / tau))
end

--- La boucle du grondement. Refusée ou coupée par le jeu : relancée trois fois au plus.
local function rumble(state, target, dt)
	state.gain = glide(state.gain, target, dt, sewer_mood.RUMBLE_SMOOTH)
	local container = state.container
	if container and container.getActive and not container:getActive() then
		state.mute = (state.mute or 0) + dt
		if state.mute > 2 then
			local gain = state.gain
			stopRumble(state)
			state.gain, container = gain, nil
		end
	else
		state.mute = 0
	end
	if target <= 0 and state.gain < 0.01 then
		stopRumble(state)
		return
	end
	if not container then
		if target <= 0 or (state.plays or 0) >= 4 then return end
		state.plays, state.mute = (state.plays or 0) + 1, 0
		local ok, started = audio_director.play(sewer_mood.RUMBLE_SOUND)
		if not (ok and started) then return end
		container, state.container = started, started
	end
	if container.setVolumeMult then container:setVolumeMult(state.gain) end
end

local function tremble(state, dt)
	if (state.shakeLeft or 0) <= 0 then return end
	state.shakeLeft, state.wait = state.shakeLeft - dt, state.wait - dt
	if state.wait > 0 or state.shakeLeft <= 0 then return end
	state.wait, state.side = sewer_mood.SHAKE_EVERY, -state.side
	local force = state.force * state.shakeLeft / state.shakeTime
	pcall(function() camera:addRecoil(state.side * force * (0.4 + 0.6 * math.random()), -state.side * force * 0.6) end)
end

--- Une image de jeu (appelé par scripts/sewer_story.lua). Sans combat : rien.
function sewer_mood.update(owner, player, dt)
	local state = owner.sewerMood
	if not state or dt <= 0 then return end
	local status = sewer_horde.status(owner)
	local quiet = not status or status.phase == 'over' or player:isDead()
		or cutscene.state:getCutscene() ~= nil or owner.sheltered == true
	local waves = sewer_mood.WAVES
	local wave = not quiet and status.wave > 0 and waves[math.min(status.wave, #waves)] or nil
	local fighting = wave and status.phase == 'wave'

	local music, treble, noise = 1, 1, 0
	if wave then
		local part = fighting and 1
			or status.wave == (status.waves or #waves) - 1 and sewer_mood.SUMMIT_HUSH
			or sewer_mood.PAUSE_MUSIC
		music, treble = wave.music * part, wave.treble * part
		noise = fighting and wave.rumble * math.min(1, status.alive / sewer_mood.CROWD) or sewer_mood.PAUSE_RUMBLE
	end
	state.music = glide(state.music, music, dt, sewer_mood.MUSIC_SMOOTH)
	state.treble = glide(state.treble, treble, dt, sewer_mood.MUSIC_SMOOTH)
	if player:isDead() then
		stopRumble(state)
	else
		rumble(state, noise, dt)
	end

	-- La respiration : la phase avance au rythme de la vague, sans saut quand il change.
	local pulse = 1
	if fighting and not reduced() then
		state.phase = (state.phase + dt * 2 * math.pi / wave.period) % (2 * math.pi)
		state.depth = glide(state.depth or 0, wave.depth, dt, 1)
	else
		state.depth = glide(state.depth or 0, 0, dt, 0.5)
		if state.depth < 0.005 then state.phase, state.depth = 0, 0 end
	end
	if state.depth > 0 and not reduced() then pulse = 1 - state.depth * (0.5 - 0.5 * math.cos(state.phase)) end
	rage_view.breathe(pulse)

	if quiet then
		state.shakeLeft = 0
		return
	end
	local tremor = sewer_mood.TREMOR
	if fighting and status.wave >= tremor.from and status.alive >= tremor.crowd then
		state.tremorIn = state.tremorIn - dt
		if state.tremorIn <= 0 then
			state.tremorIn = status.wave >= (status.waves or #waves) and tremor.lastEvery or tremor.every
			shot(state, sewer_mood.TREMOR_SOUND)
			shake(state, tremor.time, tremor.force)
		end
	end
	tremble(state, dt)
end

--- Coupe tout et rend la vue. Idempotent.
function sewer_mood.stop(owner)
	local state = owner and owner.sewerMood
	if not state then return end
	owner.sewerMood = nil
	stopRumble(state)
	local ok, err = pcall(rage_view.breathe, 1)
	if not ok then dlog('respiration : ' .. tostring(err)) end
end

return sewer_mood
