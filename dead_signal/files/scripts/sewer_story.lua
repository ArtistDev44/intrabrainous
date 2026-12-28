-- DEAD SIGNAL — le retour d'ANTIDOTE par les égouts.
--
-- Au centre de sécurité (scène ds_securite) Sean regarde les écrans : la vue s'ouvre pendant
-- cette scène, sinon la cour serait noire. Steve y dit ses hallucinations, puis, toujours dans
-- la scène, Sean prend la mitrailleuse (scripts/sewer_march.lua) et s'injecte l'adrénaline :
-- en 7 s la musique monte en fondu, l'écran tremble, tout le noir disparaît et un filtre rouge
-- s'installe (scripts/rage_view.lua), pendant qu'il descend aux égouts. Scène passée (ou partie
-- d'avant ce changement) : l'injection vient dès que le joueur est debout, avec le geste.
-- Le soin (ds_soin) rend la vue et la musique en 5 s.
--
-- Pendant le geste et sa transition, Sean est à l'abri (scripts/shelter.lua). Dans la scène,
-- le jeu tient déjà les infectés à l'arrêt.
--
-- La musique est un morceau de combat du jeu (audio_director.SEWER_TRACK), joué en boucle par le mod
-- sur le volume de la musique, et non par une liste de lecture : il ne dépend pas de l'alerte.
-- Son volume et ses aigus varient avec le lieu : dehors, sous un toit, petite pièce, égouts.
--
-- Le geste est celui de la touche X du jeu (player_main_state.canUseSlomo, puis
-- states/player_using_inhaler.lua) : le bras, le son 'slomo_inhaler', puis le ralenti et son
-- flash (player_slomo.enable). Ici sans charge, sans jauge, sans succès, et le ralenti est
-- coupé au bout d'un instant. Rien n'est ajouté à la sauvegarde hors la scène ds_adrenaline.
local sewer_story = {}

local antidote = require('scripts/antidote')
local config = require('scripts/config')
local rage_view = require('scripts/rage_view')
local audio_director = require('scripts/audio_director')
local darkness = require('scripts/darkness')
local floors = require('scripts/floors')
local shelter = require('scripts/shelter')
local log = require('scripts/log')
local sewer_march = require('scripts/sewer_march')
local sewer_mood = require('scripts/sewer_mood')

sewer_story.SCREENS = 'ds_securite'         -- scène des écrans, des hallucinations et de la marche
sewer_story.AFTER_GOGGLES = 2            -- s du vert des lunettes au rouge, après une scène
sewer_story.DONE = 'ds_adrenaline'          -- notée parmi les scènes passées, que le jeu sauvegarde
sewer_story.CURED = 'ds_soin'
sewer_story.RAMP = 7                        -- s de transition : vue, filtre, secousses, musique
sewer_story.RESUME_FADE = 2                 -- s : fondu de la musique d'une partie reprise
sewer_story.OUT = 5                         -- s : fondu de sortie, au soin
sewer_story.DEATH_FADE = 2                  -- s : fondu de la musique à la mort
sewer_story.SCREEN_CLARITY = 0.85           -- part du noir levée devant les écrans
sewer_story.SLOWMO = 1.5                    -- s de ralenti après le geste (la touche X)
-- La musique selon le lieu : volume, et part des aigus gardée.
sewer_story.SPACES = {
	outside = { volume = 1, treble = 1 },
	inside = { volume = 0.7, treble = 0.55 },     -- sous un toit
	room = { volume = 0.5, treble = 0.35 },       -- petite pièce
	sewer = { volume = 0.65, treble = 0.45 },     -- galeries des égouts
}
sewer_story.SPACE_EVERY = 0.25              -- s entre deux lectures du lieu
sewer_story.SPACE_SMOOTH = 0.8              -- s : constante du glissement d'un lieu à l'autre
sewer_story.ROOM_RAY = 120                  -- px : huit rayons pour juger la taille d'une pièce
sewer_story.ROOM_HITS = 6                   -- murs touchés : petite pièce
-- Durées du geste du jeu, rallongées : sortie, injection, rangement, dernier rangement.
sewer_story.DURATIONS = { DEPLOY = 0.7, USE = 1, FINISH = 0.5, FINISH_LAST = 0.5 }
sewer_story.DEEP = 330 * 16                 -- px : au-delà dans les égouts, la scène a été manquée
sewer_story.UNDER = 240                     -- s passées dans les égouts : de même
sewer_story.PATIENCE = 10                   -- s : puis l'injection sans le geste, quel que soit l'état
sewer_story.MUSIC = 'ds_sewers_music'       -- la boucle des égouts (audio_director.lua)
sewer_story.SILENCE = 'ds_silence'          -- fait taire la musique du jeu sous la boucle
sewer_story.PLAYLIST = 'ds_sewers'          -- de secours, si la boucle ne part pas

local function dlog(msg) log.write('[Egouts] ' .. tostring(msg)) end

local function currentScene()
	local scene = cutscene.state:getCutscene()
	return scene and (scene.configID or scene.id) or nil
end

--- Coupe le ralenti lancé par le geste et rend la jauge telle qu'elle était.
local function endSlow(state)
	local slow = state.slow
	state.slow = nil
	if not slow then return end
	pcall(function()
		slow.sloMo:disable()
		slow.player.sloMoAmount = slow.amount
	end)
end

--- Le ralenti de la touche X sans sa dépense : ni charge (useCharge), ni jauge.
local function startSlow(state, player, sloMo)
	if sloMo.active then return end
	local amount = player.sloMoAmount
	player.sloMoAmount = sloMo.maxCharge or amount
	local ok, err = pcall(sloMo.enable, sloMo)
	if not ok then dlog('ralenti : ' .. tostring(err)) end
	if ok and sloMo.active then
		state.slow = { sloMo = sloMo, player = player, amount = amount, left = sewer_story.SLOWMO }
	else
		player.sloMoAmount = amount
	end
end

--- Rend au jeu son ralenti et son geste.
local function restoreGesture(state)
	if state.sloMo then
		rawset(state.sloMo, 'useCharge', state.useCharge)
		state.sloMo, state.useCharge = nil, nil
	end
	local inhaler = state.inhaler
	state.inhaler = nil
	for name, previous in pairs(inhaler and state.own or {}) do
		rawset(inhaler, name, previous or nil)
	end
	state.own = nil
end

--- Le geste de la touche X : sans charge ni succès, plus lent, Sean immobile. En panne : le son seul.
local function inject(state, player)
	local ok, err = pcall(function()
		local inhaler = player:getStateObject('player_using_inhaler')
		local sloMo = player.sloMo
		state.sloMo, state.useCharge = sloMo, rawget(sloMo, 'useCharge')
		rawset(sloMo, 'useCharge', function(self) startSlow(state, player, self) end)
		local durations = {}
		for name, id in pairs(inhaler.STATES or {}) do durations[id] = sewer_story.DURATIONS[name] end
		local ours = {
			handleMovement = function() end,
			-- Comme le jeu, sans le succès que son entrée dans le geste débloque.
			onEntered = function(self)
				self.actor:cancelWeaponSelection()
				self.actor:cancelMeleeAttack()
				self.actor:setMoveSpeeds(playerActor.walkSpeed, playerActor.throwSpeed)
			end,
			-- Sans le fait « ralenti utilisé » que le geste du jeu note pour ses succès.
			finish = function(self) self.actor:returnToNormal() end,
			STATE_DURATIONS = next(durations) and durations or nil,
		}
		state.inhaler, state.own = inhaler, {}
		for name, value in pairs(ours) do
			state.own[name] = rawget(inhaler, name) or false
			rawset(inhaler, name, value)
		end
		player:setState(inhaler)
		inhaler:setupInhaleTime()
	end)
	if ok then return end
	restoreGesture(state)
	dlog('injection sans geste : ' .. tostring(err))
	pcall(function() sound:play('slomo_inhaler', player) end)
end

local function ambiance(name)
	require('scripts/global_mode').applyAmbiance(name)
end

local function stopLoop(state)
	local container = state.container
	state.container = nil
	if container then pcall(function() sound.manager:stopSound(container) end) end
end

--- Le lieu de Sean : clé de sewer_story.SPACES. Au moindre doute : dehors.
local function spaceOf(player)
	local ok, space = pcall(function()
		local x, y = player:getCenter()
		local loaded, data = pcall(require, 'scripts/antidote_data')
		for _, link in ipairs(loaded and data.floors and data.floors.links or {}) do
			if link.key == 'ds_egouts' then
				local level = floors.of(x, y)
				if level and level == floors.of(link.x, link.y) then return 'sewer' end
			end
		end
		-- « Sous un toit » : la marque que le jeu pose sur la case (comme scripts/decay.lua).
		local grid = game.worldObject:getFloorTileGrid()
		local gx, gy = grid:worldToGrid(x, y)
		local roof = grid.tiles[grid:getTileIndex(gx, gy)].roofObstructed
		if not roof or roof == 0 then return 'outside' end
		local height = player.getVirtualHeight and player:getVirtualHeight() or 0
		local walls = 0
		for i = 0, 7 do
			local angle = i * math.pi / 4
			local hit = player:runGenericRaycastNoObject(x, y, x + math.cos(angle) * sewer_story.ROOM_RAY,
				y + math.sin(angle) * sewer_story.ROOM_RAY, height, 0, world.BITMASK_WORLD, player)
			if hit.fixture ~= nil then walls = walls + 1 end
		end
		return walls >= sewer_story.ROOM_HITS and 'room' or 'inside'
	end)
	return ok and space or 'outside'
end

--- Glisse le volume et les aigus vers ceux du lieu. Retourne les deux.
local function acoustics(state, player, dt)
	state.spaceTime = (state.spaceTime or 0) - dt
	if state.spaceTime <= 0 or not state.space then
		state.spaceTime = sewer_story.SPACE_EVERY
		state.space = spaceOf(player)
	end
	local target = sewer_story.SPACES[state.space]
	local k = 1 - math.exp(-dt / sewer_story.SPACE_SMOOTH)
	state.volume = state.volume and state.volume + (target.volume - state.volume) * k or target.volume
	state.treble = state.treble and state.treble + (target.treble - state.treble) * k or target.treble
	return state.volume, state.treble
end

--- Lance la boucle, puis tient son volume. Muette plus de 2 s : relancée (trois fois au plus).
local function music(owner, state, player, dt)
	local volume = sound and sound.musicVolume or 1
	local container = state.container
	if container then
		if container.getActive and not container:getActive() then
			state.mute = (state.mute or 0) + dt
		else
			state.mute = 0
		end
		-- À volume nul, un conteneur inactif est attendu : pas de relance.
		if state.mute > 2 and volume > 0 and (state.restarts or 0) < 3 then
			state.restarts, state.mute = (state.restarts or 0) + 1, 0
			stopLoop(state)
			state.music = false
		end
	end
	-- Carré du fondu : la montée s'entend régulière.
	local fade = state.fade * state.fade
	if not state.music then
		state.music = true
		local ok, started = audio_director.play(sewer_story.MUSIC)
		state.sentTreble = nil
		if ok and started then
			state.container = started
			if started.setVolumeMult then started:setVolumeMult(0) end
		else
			dlog('boucle refusee : liste de lecture du jeu')
			ambiance(sewer_story.PLAYLIST)
			state.hushed = true
			return
		end
		state.hushed = false
	end
	if not state.container then return end
	-- Musique du jeu audible : on la remplace par le silence, une seule fois.
	if volume > 0 and not state.hushed then
		state.hushed = true
		ambiance(sewer_story.SILENCE)
	end
	local space, treble = acoustics(state, player, dt)
	-- La montée des vagues de la horde (scripts/sewer_mood.lua), en parts du lieu.
	local rise, open = sewer_mood.music(owner)
	space, treble = space * rise, math.min(1, treble * open)
	if state.container.setVolumeMult then
		-- Le réglage de la musique est appliqué par le moteur (volume « musique »).
		state.container:setVolumeMult(math.min(1, fade * space))
	end
	-- Étouffement : le passe-bas du moteur, renvoyé seulement quand il change.
	if state.container.setFilter and math.abs(treble - (state.sentTreble or 1)) > 0.02 then
		state.sentTreble = treble
		pcall(state.container.setFilter, state.container, { type = 'lowpass', volume = 1, highgain = treble })
	end
end

--- Sean est-il dans les égouts, assez loin ou depuis assez longtemps pour avoir manqué la scène ?
local function stranded(state, player, dt)
	local ok, data = pcall(require, 'scripts/antidote_data')
	for _, link in ipairs(ok and data.floors and data.floors.links or {}) do
		if link.key == 'ds_egouts' then
			local x, y = player:getCenter()
			local level = floors.of(x, y)
			if not level or level ~= floors.of(link.x, link.y) then return false end
			state.under = (state.under or 0) + dt
			return y >= sewer_story.DEEP or state.under >= sewer_story.UNDER
		end
	end
	return false
end

--- Coupe la boucle et rend la musique de la partie.
local function silence(state)
	stopLoop(state)
	state.music, state.fade = false, 0
	if state.hushed then
		state.hushed = false
		ambiance()
	end
end

local function smooth(t) return t * t * (3 - 2 * t) end

--- La vue et la musique une fois l'injection faite. Retourne le niveau de l'effet, de 0 à 1.
local function rage(owner, state, player, dt)
	local dead = player:isDead()
	if not state.ending and cutscene:hasPlayedCutsceneID(sewer_story.CURED) then state.ending = true end
	if state.ending then
		state.out = math.max(0, state.out - dt / sewer_story.OUT)
		state.fade = math.min(state.fade, state.out)
	elseif dead then
		state.fade = math.max(0, state.fade - dt / sewer_story.DEATH_FADE)
	else
		state.time = state.time + dt
		local fadeIn = state.resumed and sewer_story.RESUME_FADE or sewer_story.RAMP
		state.fade = math.min(1, state.fade + dt / fadeIn)
	end
	if (state.ending and state.out <= 0) or (dead and state.fade <= 0) then
		silence(state)
		if state.ending then state.injected, state.ended = false, true end
		return 0
	end
	music(owner, state, player, dt)
	if dead then return 0 end
	local progress = math.min(1, state.time / sewer_story.RAMP)
	-- Jamais pendant une scène : ses plans partent de la position courante de la caméra, le
	-- recul s'y ajoutait à chaque image et la caméra partait à travers la carte.
	if not state.resumed and not state.ending and not cutscene.state:getCutscene() then
		local hud = config.hud and config.hud.overlay
		rage_view.shake(dt, progress, hud and hud.reducedMotion)
	end
	return smooth(progress) * smooth(state.out)
end

--- L'injection avec le geste peut-elle venir ? Après la scène du centre de sécurité, ou loin
-- dans les égouts sans l'avoir vue.
local function ready(state, player, dt)
	if cutscene:hasPlayedCutsceneID(sewer_story.SCREENS) then return true end
	return stranded(state, player, dt) and not player:isDead()
end

local function step(owner, state, dt)
	local player = getPlayerActor()
	if not player then return end
	local stateID = player.state and player.state.id
	if stateID ~= 'player_using_inhaler' then
		restoreGesture(state)
	elseif state.inhaler and player.body then
		player.body:setLinearVelocity(0, 0)
	end
	if state.slow then
		state.slow.left = state.slow.left - dt
		if state.slow.left <= 0 or player:isDead() then endSlow(state) end
	end

	if not state.injected and not state.ended then
		if cutscene:hasPlayedCutsceneID(sewer_story.CURED) then
			state.ended = true
		elseif cutscene:hasPlayedCutsceneID(sewer_story.DONE) then
			-- Partie reprise après l'injection : tout de suite, sans le geste.
			state.injected, state.resumed, state.time = true, true, sewer_story.RAMP
		elseif currentScene() == sewer_story.SCREENS then
			-- Dans la scène : l'arme prise, le son seul (la marche anime Sean).
			if sewer_march.armed() and not player:isDead() then
				pcall(function() sound:play('slomo_inhaler', player) end)
				cutscene:addPlayedCutsceneID(sewer_story.DONE)
				state.injected = true
			end
		elseif not cutscene.state:getCutscene() then
			if not state.due and ready(state, player, dt) then state.due = 0 end
			if state.due and not player:isDead() then
				state.due = state.due + dt
				if stateID == 'player_main_state' or state.due >= sewer_story.PATIENCE then
					if stateID == 'player_main_state' then
						inject(state, player)
					else
						pcall(function() sound:play('slomo_inhaler', player) end)
					end
					cutscene:addPlayedCutsceneID(sewer_story.DONE)
					state.injected = true
					shelter.start(owner)
				end
			end
		end
	end

	local level = state.injected and rage(owner, state, player, dt) or 0
	-- Scène regardée aux lunettes (mutator ou lunettes du jeu) : elle reste en vert, plans de
	-- caméra compris. Le rouge, qui les retire, vient quand la main est rendue.
	if cutscene.state:getCutscene() and player.getNVGActive and player:getNVGActive() then
		state.tint = 0
	elseif state.tint then
		state.tint = state.tint + dt / sewer_story.AFTER_GOGGLES
		if state.tint >= 1 then state.tint = nil end
	end
	level = level * (state.tint or 1)
	state.rage = level > 0
	-- L'abri tient jusqu'à la fin de la transition et du geste ; la mort et le soin le lèvent.
	if owner.sheltered then
		if player:isDead() or state.ending or state.ended or (state.time >= sewer_story.RAMP
			and (player.state and player.state.id) ~= 'player_using_inhaler') then
			shelter.stop(owner)
		else
			shelter.update(owner)
		end
	end
	sewer_mood.update(owner, player, dt)
	rage_view.update(dt, level)
	-- Reposé à chaque image : le masque du noir peut être retiré puis remis en cours de partie.
	darkness.setClarity(currentScene() == sewer_story.SCREENS
		and math.max(level, sewer_story.SCREEN_CLARITY) or level)
end

--- Une image de jeu. owner : le contrôleur. Une panne rend la vue et abandonne, sans toucher à la partie.
function sewer_story.update(owner, dt)
	if not antidote.isMap(owner.currentMapID) then return end
	sewer_march.update(owner) -- avant : l'arme prise déclenche l'injection
	owner.sewers = owner.sewers or { time = 0, fade = 0, out = 1 }
	local state = owner.sewers
	if state.failed then return end
	local ok, err = pcall(step, owner, state, dt)
	if ok then return end
	state.failed = true
	state.rage = false
	shelter.stop(owner)
	pcall(restoreGesture, state)
	endSlow(state)
	pcall(silence, state)
	pcall(sewer_mood.stop, owner)
	pcall(rage_view.stop)
	pcall(darkness.setClarity, 0)
	dlog('ERREUR, abandonné : ' .. tostring(err))
end

--- Pour l'écran de fin (scripts/ending.lua), qui arrête la partie : ni musique d'adrénaline
-- ni filtre rouge, même si la scène du soin a été passée avant la fin de leur fondu.
function sewer_story.hush(owner)
	shelter.stop(owner)
	pcall(sewer_mood.stop, owner)
	local state = owner.sewers
	if not state then return end
	pcall(restoreGesture, state)
	endSlow(state)
	pcall(silence, state)
	pcall(rage_view.stop)
	pcall(darkness.setClarity, 0)
	state.injected, state.ended, state.rage = false, true, false
end

--- En quittant la carte ou au chargement d'une partie : tout est rendu aussitôt ; la liste de
-- lecture est reposée par la mise en place de la partie suivante (global_mode.applyAmbiance).
function sewer_story.stop(owner)
	local state = owner.sewers
	owner.sewers, owner.march = nil, nil
	shelter.stop(owner)
	pcall(sewer_mood.stop, owner)
	if not state then return end
	pcall(restoreGesture, state)
	endSlow(state)
	stopLoop(state)
	pcall(rage_view.stop)
	pcall(darkness.setClarity, 0)
end

return sewer_story
