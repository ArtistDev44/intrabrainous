-- DEAD SIGNAL — la musique du mode zombie (réglages : config.music ; crédits : LICENSES.md).
--
--   avec Vision nocturne : une nappe angoissante, en boucle, du début à la fin ;
--   sans elle            : le silence. Dès qu'un infecté voit le joueur, la musique de tension
--                          monte ; elle retombe une fois que plus aucun ne le poursuit.
-- Toutes deux entrent et sortent en fondu.
--
-- La liste de lecture du jeu est muette (audio_director.registerPlaylist) : ces deux boucles sont des
-- sons du mod, au volume « musique » du joueur, comme celle des égouts d'ANTIDOTE. Celle-ci garde la
-- place : tant qu'elle joue, les nôtres s'effacent (scripts/sewer_story.lua).
local audio_director = require('scripts/audio_director')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local log = require('scripts/log')
local near_zombies = require('scripts/near_zombies')

local zombie_music = {}

zombie_music.NIGHT, zombie_music.HUNT = 'ds_music_night', 'ds_music_hunt'

local LOOPS = { night = zombie_music.NIGHT, hunt = zombie_music.HUNT }
local loops -- [night | hunt] = { gain, container, mute, restarts }
local chase -- { on, left (s de tension encore), wait, turn }

local max, min = math.max, math.min

local function cfg() return config.music end
local function dlog(msg) log.write('[musique] ' .. tostring(msg)) end

local function fresh()
	loops = { night = { gain = 0, mute = 0, restarts = 0 }, hunt = { gain = 0, mute = 0, restarts = 0 } }
	chase = { on = false, left = 0, wait = 0, turn = 0 }
end
fresh()

-- ---------------------------------------------------------------------------
-- Poursuivi ?
-- ---------------------------------------------------------------------------

--- Un infecté voit-il le joueur ? Une fois la tension montée, suffit-il qu'on le poursuive.
-- Un ennemi de la carte sait s'il le voit (controller:updateTracking) ; ceux des vagues courent
-- vers lui d'où qu'ils soient : on regarde s'ils sont près, et sans mur entre eux.
function zombie_music.hunted(owner, player, px, py, already)
	local c, list, rays = cfg().chase, near_zombies.list(owner), 0
	local count = #list
	chase.turn = chase.turn + 1
	for i = 1, count do
		local z = list[(i + chase.turn) % count + 1]
		local npc = z.actor
		if npc and not npc.dead and not npc.unconscious and not owner:isDormantZombie(z) then
			if z.tracks then
				if already or z.sees then return true end
			else
				local x, y = npc:getCenter()
				local d = (x - px) ^ 2 + (y - py) ^ 2
				if already then
					if d <= c.keep ^ 2 then return true end
				elseif d <= c.sight ^ 2 and rays < c.rays then
					rays = rays + 1
					if horde_ai.glueClearLine(npc, x, y, px, py, player) == true then return true end
				end
			end
		end
	end
	return false
end

local function tense(owner, dt)
	chase.wait = chase.wait - dt
	chase.left = max(0, chase.left - dt)
	if chase.wait <= 0 then
		chase.wait = cfg().chase.every
		local player = getPlayerActor and getPlayerActor()
		local px, py = owner:getPlayerPos()
		if player and px and zombie_music.hunted(owner, player, px, py, chase.on) then chase.left = cfg().chase.hold end
	end
	chase.on = chase.left > 0
	return chase.on
end

-- ---------------------------------------------------------------------------
-- Les deux boucles
-- ---------------------------------------------------------------------------

local function stop(loop)
	local container = loop.container
	loop.container, loop.mute = nil, 0
	if container then pcall(function() sound.manager:stopSound(container) end) end
end

--- Fait glisser le niveau d'une boucle ; lancée au premier souffle, coupée une fois muette.
local function drive(name, loop, wanted, seconds, dt)
	loop.gain = max(0, min(1, loop.gain + (wanted and dt or -dt) / seconds))
	-- à volume nul, le jeu ne garde pas la source : elle est relancée quand le joueur le remonte
	if loop.gain <= 0 or (sound and sound.musicVolume or 1) <= 0 then
		if loop.gain <= 0 then loop.restarts = 0 end
		return stop(loop)
	end
	if not loop.container then
		if loop.restarts > 3 then return end
		local ok, container, playing = audio_director.play(LOOPS[name])
		if not ok or not container or playing == false then
			loop.restarts = loop.restarts + 1
			return
		end
		loop.container = container
	end
	local level = loop.gain * loop.gain -- carré : la montée s'entend régulière
	if loop.container.setVolumeMult then loop.container:setVolumeMult(level) end
	-- coupée par le jeu (trop de sons, scène) : relancée, trois fois au plus
	if level > 0.02 and loop.container.getActive and not loop.container:getActive() then
		loop.mute = loop.mute + dt
		if loop.mute > 2 then
			loop.restarts = loop.restarts + 1
			stop(loop)
		end
	else
		loop.mute = 0
	end
end

--- La musique voulue maintenant : 'night', 'hunt' ou nil. Second retour : départ rapide.
local function choose(owner, dt)
	if owner.playerDead or owner:isPlayerDead() then return nil, true end
	local sewers = owner.sewers
	if sewers and (sewers.container or sewers.hushed) then return nil, false end
	if require('scripts/ending').isPending() then return nil, true end
	if owner.features.night then return 'night', false end
	return tense(owner, dt) and 'hunt' or nil, false
end

--- À chaque image, pour les parties du mod avec des infectés.
function zombie_music.update(owner, dt)
	if zombie_music.failed or not dt or dt <= 0 or not owner.modeActive
		or not (owner.features.zombie or owner.features.waves) then return end
	local ok, err = pcall(function()
		local wanted, quick = choose(owner, dt)
		for name, loop in pairs(loops) do
			local fades, on = cfg()[name], wanted == name
			drive(name, loop, on, on and fades.fadeIn or quick and cfg().deathFade or fades.fadeOut, dt)
		end
	end)
	if ok then return end
	dlog('ERREUR, abandonnée : ' .. tostring(err))
	zombie_music.reset()
	zombie_music.failed = true
end

function zombie_music.getState() return loops, chase end

--- Fin de la partie : plus rien ne joue.
function zombie_music.reset()
	for _, loop in pairs(loops) do stop(loop) end
	zombie_music.failed = nil
	fresh()
end

return zombie_music
