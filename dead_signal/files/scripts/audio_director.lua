-- DEAD SIGNAL — directeur audio (enregistrement sons + musique)
--
-- Mecanique moteur etablye par desassemblage LuaJIT (preuves dans
-- _reference/api_dump, numeros de ligne source retrouves par lineinfo) :
--
--   - Enregistrement : register.newSoundData(def, n) (engine/soundchannel.lua:96)
--     puis register.newSoundChannel (soundchannel.lua:153) qui appelle
--     _setupSound (soundchannel.lua:137). _setupSound aiguille sur le GLOBAL
--     MOD_DIRECTORY : s'il est non nil (pendant le main.lua du mod uniquement,
--     engine/extrafilesystem.lua:151/168 le remet a nil ensuite), chargement
--     SYNCHRONE cache.newSoundNamed ; sinon chargement ASYNCHRONE
--     cache.newSoundThreaded + sound.makeSoundContainer(soundData) SANS source
--     (soundObj = nil) + mise en attente dans sound.pendingSoundDatas.
--   - Le chargeur asynchrone (engine/sound_loader_thread.lua) fait
--     love.audio.newSource(item.path, item.stype) dans son propre thread :
--     les chemins absolus OS (S:/...) y sont REFUSES (crashlog 2026-12-23
--     18:54:08) ; seuls les chemins relatifs a la racine du jeu resolvent
--     (sons vanilla « sounds/... », DLC « dlc/... » dans le thread musique).
--     D'ou asset_paths.lua qui convertit le dossier absolu du mod en
--     « mods/<mod>/files/... ».
--   - DRAIN MANQUANT : cache.processSourceLoadCache (engine/filecache.lua:163)
--     soumett le batch puis bloque sur audioLoaderChannelOut:demand() et
--     appelle sound.onSoundLoaded (soundchannel.lua:192) qui remplit
--     container.soundObj. Il n'est appele QUE dans game.onStarted
--     (game/game.lua proto line 1681, deux appels au boot) — jamais par frame
--     (sound.think soundchannel.lua:300 et sound.manager.process
--     soundmanager.lua:15 ne drainent pas). Les sons enregistres APRES le boot
--     (activation du mutator) resteraient donc avec soundObj = nil pour
--     toujours : inaudibles, et crash « attempt to index field 'soundObj' »
--     (engine/soundmanager.lua:186, soundContainer.soundObj:seek(0)) sur tout
--     play non protege — c'est le crash melee du 2026-12-23 19:24:48 via
--     actor.lua:1746 sound:playWorld(self.meleeImpactSound, ...).
--     CE MODULE appelle donc lui-meme le drain apres registerAll
--     (flushLoading) et refuse de jouer une source non chargee (play).
--   - batchSize = 32 (filecache.lua main) : newSoundThreaded ne soumise le
--     batch que si #batch > 32 ; ~30 sons enregistres d'un coup ne partent
--     jamais sans drain explicite.
--   - cache.cachedSounds est indexe par le CHEMIN pour les definitions en
--     table (sound = { chemin }) : newSoundChannel passe
--     _setupSound(soundData, chemin, chemin, ...) donc request.name = chemin.
--   - Lecture : sound:playWorld(desiredSound, parent, x, y, ...)
--     (game/sound_effects.lua:254) — si parent non nil ET x nil, x,y =
--     parent:getPos() ; l'appel positionnel canonique sans parent est
--     sound:playWorld(name, nil, x, y). sound:play (soundchannel.lua:288)
--     resout le nom via sound.getSoundData puis sound.manager:play ; un nom
--     non enregistre y crash (soundData.name sur nil, soundchannel.lua:297).
--
-- Tout est enveloppe dans des pcall : si un enregistrement echoue, le mod
-- continue sans ce son et le documente dans le journal. Les noms de fonctions
-- sont ceux observes dans les dumps ; les signatures sont celles prouvees
-- ci-dessus.
--
-- SPATIALISATION 3D (preuves dans _reference/api_dump, meme methode) :
--   - Auditeur : love.audio.setPosition(camera.midX, camera.midY,
--     camera.height) appele par engine/camera.lua (setFinalCoordinates et
--     update) ; love.audio.setDistanceModel('linear') pose dans
--     engine/soundmanager.lua (chunk principal).
--   - Source : sound:playWorld(name, parent, x, y) (game/sound_effects.lua:254)
--     -> sound.manager:play (engine/soundmanager.lua:171) qui appelle
--     container:setPositionData(parent, x, y) (engine/sound_container.lua:67)
--     puis, CHAQUE FRAME via sound.manager:process (soundmanager.lua:15),
--     container:updateSound(camX, camY) -> _updateSound
--     (sound_container.lua:367/394) -> soundObj:setPosition(floor(x),
--     floor(y), 0). Avec parent non nil, getSoundPosition
--     (sound_container.lua:286) relit parent:getCenter() tant que
--     parent:isValid() : le son SUIT l'acteur (pattern vanilla :
--     game/actor.lua:2111 sound:playWorld('actor_bump_light', self, self.x,
--     self.y)). Parent mort/invalide : repli sur la position figee, sans
--     crash ; conteneur termine retire par manager:process + container:remove()
--     (sound_container.lua:218, soundObj:stop()).
--   - MONO OBLIGATOIRE : setSoundObject (sound_container.lua:47) pose
--     soundData.noPosAdjustSpatial = (getChannelCount() > 1) et _updateSound
--     saute setPosition dans ce cas. Une source STEREO n'a donc QUE
--     l'attenuation de volume, sans panning : c'etait le defaut des voix
--     ds_external_*.ogg (encodees -ac 2). Tous les derives sont desormais
--     encodees -ac 1 par tools/fetch_external_audio.py (controle de sortie).
--   - Attenuation du moteur : soundData:getDistanceScale (soundchannel.lua:77)
--     — 1 jusqu'a fadeDistance, lineaire jusqu'a fadeDistance+maxDistance, 0
--     au-dela, mesuree depuis le CENTRE DE LA CAMERA, qui part devant le
--     joueur quand il vise. Le mod la garde large et calcule son volume (voir
--     « VOLUME DES ZOMBIES »). OpenAL n'attenue rien : modele lineaire avec la
--     distance maximale par defaut, soit un gain de 1.
--     Variation de hauteur : soundData.pitchVariance = {min, max} tire par
--     math.randomf dans sound.manager:_play (soundmanager.lua:301).
--   - Nettoyage a la mort : les one-shots sont retires automatiquement par
--     manager:process des qu'ils ne jouent plus ; les boucles (looping) ne le
--     sont JAMAIS (looping_sound_container.lua:16 update() -> true) et doivent
--     etre arretes par sound.manager:stopSound (deja fait pour la couche tank).
--
-- VOLUME DES ZOMBIES (config.audio) :
--   - Direction : celle du moteur, inchangee. L'auditeur est au centre de
--     l'ecran, a camera.height / zoom au-dessus du sol (camera.lua:163, soit
--     200 px au zoom 3) : la bascule gauche/droite est douce au passage.
--   - Distance : mesuree depuis le JOUEUR. camera:getSoundOrigin
--     (camera_extension.lua:132) rend playerActor:getSoundOrigin()
--     (player_controller.lua:4169), ou la camera pendant une cinematique.
--   - container:setVolumeMult (sound_container.lua:372) est relu a chaque
--     frame par updateSound : le volume suit le zombie ET le joueur pendant
--     toute la duree du son.
--   - Mur : container:setFilter (sound_container.lua:200) avec un passe-bas
--     { type, volume, highgain }, la forme de sound.filters.lowpasstest
--     (game/sound_effects.lua) et du filtre de salle (world.lua:670).
--   - Parent retire du monde : getSoundPosition rend nil pendant une frame puis
--     la position de DEPART du son. follow() fige la derniere position connue.
-- RESTE A VALIDER EN JEU : l'equilibre a l'oreille.
local audio_director = {}

local config = require('scripts/config')
local log = require('scripts/log')
local asset_paths = require('scripts/asset_paths')

audio_director.modDirectory = nil
audio_director.registered = {}   -- nom -> true (enregistrement accepte par le moteur)
audio_director.failed = {}       -- nom -> raison (enregistrement OU chargement echoue)
audio_director.paths = {}        -- nom -> chemin resolu transmet au moteur
audio_director.loaded = {}       -- nom -> true (source reellement chargee, soundObj valide)
audio_director.refused = {}      -- sons dont le refus est déjà au journal
audio_director.spatial = {}      -- nom -> { kind, near, reach, level } (sons de zombies)
audio_director.active = {}       -- sons de zombies en cours de lecture
audio_director.tankLayerPlaying = false
audio_director.tankLayerContainer = nil

--- Voix reelles par categorie (sources libres, voir LICENSES.md et
-- tools/fetch_external_audio.py — toutes MONO pour la 3D moteur). play() tire
-- au sort parmi les variantes REELLEMENT chargees : chaque categorie a ainsi
-- plusieurs timbres distincts sans changer les noms utilises par le controleur.
-- Repli : si aucune variante d'une liste n'est chargee, pickVariant rend le nom
-- demande — le controleur replie alors sur la voix synthetique (GROAN_FALLBACK)
-- pour les grognements, et play('ds_death_*'/'ds_run_*'/'ds_step_*') rejoue le
-- son synthetique du meme nom pour les morts et deplacements.
audio_director.voiceVariants = {
	ds_external_moan_normal = {
		'ds_external_moan_normal', 'ds_external_groan_normal',
		'ds_external_growl_normal', 'ds_external_snarl_normal',
		'ds_external_rattle_normal',
	},
	ds_external_growl_sprinter = {
		'ds_external_growl_sprinter', 'ds_external_screech_sprinter',
		'ds_external_snarl_sprinter', 'ds_external_shriek_sprinter',
		'ds_external_yap_sprinter',
	},
	ds_external_moan_tank = {
		'ds_external_moan_tank', 'ds_external_growl_tank',
		'ds_external_roar_tank', 'ds_external_rumble_tank',
		'ds_external_bellow_tank',
	},
	ds_external_gargle_spitter = {
		'ds_external_gargle_spitter', 'ds_external_gargle2_spitter',
		'ds_external_bubble_spitter', 'ds_external_retch_spitter',
	},
	ds_external_wheeze_exploder = {
		'ds_external_wheeze_exploder', 'ds_external_pant_exploder',
		'ds_external_rasp_exploder', 'ds_external_huff_exploder',
	},
	ds_external_whimper_screamer = {
		'ds_external_whimper_screamer', 'ds_external_sob_screamer',
		'ds_external_wail_screamer', 'ds_external_keen_screamer',
	},
	ds_screamer_scream = { 'ds_external_scream_screamer', 'ds_external_howl_screamer' },
	-- Morts et deplacements : memes listes de variantes externes ; le nom
	-- demande (synthese) reste le repli quand aucune n'est chargee.
	ds_death_normal = { 'ds_external_death_normal', 'ds_external_scream_normal' },
	ds_death_sprinter = { 'ds_external_death_sprinter' },
	ds_death_tank = { 'ds_external_death_tank' },
	ds_death_spitter = { 'ds_external_death_spitter' },
	ds_run_sprinter = { 'ds_external_run_sprinter' },
	ds_step_tank = { 'ds_external_step_tank' },
}

--- Dossier reel lu dans la map enregistree, puis injecte par bootstrap.
function audio_director.setModDirectory(directory)
	audio_director.modDirectory = directory
end

local function assetPath(path)
	return asset_paths.resolve(audio_director.modDirectory, path)
end

local function dlog(msg)
	log.write('[audio] ' .. tostring(msg))
end

--- Sources par son positionnel. Avec une seule, sound.pickContainer
-- (soundchannel.lua:211) rend celle qui joue deja : un second zombie lui vole sa
-- position et coupe le son en cours. Trois copies jouent ensemble sans se gener.
local VOICE_COPIES = 3

--- Enregistre un son via register.newSoundData, avec repli sounds.register.
-- Memorise le chemin resolu : c'est la cle sous laquelle le drain range la
-- source dans cache.cachedSounds (definitions en table).
local function registerSound(name, def, copies)
	local ok, err = pcall(function()
		if register and register.newSoundData then
			register.newSoundData(def, copies or 1)
		elseif sounds and sounds.register then
			sounds.register(name, def)
		else
			error('aucune API d enregistrement de son disponible')
		end
	end)
	if ok then
		audio_director.registered[name] = true
		if type(def.sound) == 'table' then
			audio_director.paths[name] = def.sound[1]
		else
			audio_director.paths[name] = def.sound
		end
	else
		audio_director.failed[name] = tostring(err)
		dlog('echec enregistrement son ' .. name .. ' : ' .. tostring(err))
	end
	return ok
end

--- Écart (px) toléré entre la caméra et le joueur : dans sa portée, un son de
-- zombie n'est jamais atténué deux fois.
local CAMERA_LEAD = 1000

--- Réglages de distance d'un son de zombie : { kind, near, reach, level }.
-- kind : growl (grognement) et step (pas) sont limités en nombre ; cue (mort,
-- attaque) passe toujours ; fuse, burst, inhale et scream sont des signaux de danger.
local function spatialSpec(kind, class)
	local cfg = config.audio
	local alert = cfg.alert and cfg.alert[kind]
	if alert then
		return { kind = kind, alert = true, near = alert.near, reach = alert.range,
			level = alert.volume or cfg.alert.volume or 1 }
	end
	local ranges = cfg.voiceRange
	return { kind = kind, near = cfg.voiceNear, level = cfg.voiceVolume,
		reach = kind == 'step' and ranges.step or ranges[class] or ranges.normal }
end

--- Definition de base d'un effet (one-shot, spatialise).
-- maxDistance/fadeDistance : attenuation lineaire prouvee (soundchannel.lua:77/96)
-- — plein volume jusqu'a fadeDistance, zero a fadeDistance+maxDistance.
-- pitchVariance = {min, max} : variation de hauteur aleatoire a chaque lecture
-- (math.randomf dans soundmanager.lua:301), champ utilisable tel quel par les
-- definitions vanilla (game/sounds/sounds.lua).
local function sfxDef(name, file, volume, maxDistance, fadeDistance, pitchVariance)
	return {
		name = name,
		sound = { assetPath(file) },
		soundType = 'static',
		looping = false,
		volume = volume or 0.8,
		volumeType = (sound and sound.VOLUME_TYPES and sound.VOLUME_TYPES.EFFECTS) or nil,
		maxDistance = maxDistance or 1200,
		fadeDistance = fadeDistance or 600,
		pitchVariance = pitchVariance,
	}
end

--- Definition d'une boucle (ambience / couche tank).
-- Musique de combat du jeu (couche s4 de la mission 13 annexe, 4 min 42), jouée dans les égouts.
audio_director.SEWER_TRACK = 'music/gameplay/iv2/13_side_s4.ogg'
-- Le même fichier, écrit avec deux barres (le moteur n'en garde qu'une). Le jeu range ses sources par
-- chemin : sous le même nom, il couperait notre boucle en rendant sa musique, ou l'inverse.
audio_director.SEWER_LOOP = 'music/gameplay/iv2//13_side_s4.ogg'

--- Un fichier du jeu est-il là ? Au moindre doute : non (le chargeur audio ne doit pas le chercher).
function audio_director.gameFileExists(path)
	-- Un mod n'a de love.filesystem que isFile (engine/extrafilesystem.lua) : getInfo y est nil. La
	-- fonction du jeu pour ses cartes est un getInfo(chemin) ~= nil, valable pour tout fichier.
	local ok, found = pcall(function()
		if game and game.getMapExists then return game.getMapExists(path) end
		return love.filesystem.isFile(path)
	end)
	return ok and found == true
end

local function loopDef(name, file, volume, volumeType)
	return {
		name = name,
		sound = { assetPath(file) },
		soundType = 'static',
		looping = true,
		volume = volume or 0.5,
		volumeType = volumeType,
		noSpatial = true,
		envSound = true,
	}
end

--- Force la soumission et le drain du chargeur audio asynchrone.
-- Le jeu ne draine qu'au boot (game.onStarted) : sans cet appel, les conteneurs
-- crees a l'activation du mutator gardent soundObj = nil indefiniment.
-- Bloquant le temps du chargement des OGG par le thread (pendant l'ecran de
-- chargement de la map). Retourne true si le drain a pu etre execute.
-- Si un chemin est invalide, l'erreur du thread remonte ici (pcall) et est
-- journalisee ; un thread mort laisserait demand() bloquant — les chemins
-- « mods/<mod>/files/... » sont ceux prouves par les sons vanilla et le DLC.
function audio_director.flushLoading()
	if not (cache and cache.processSourceLoadCache) then
		return false, 'cache.processSourceLoadCache absent'
	end
	local ok, err = pcall(cache.processSourceLoadCache)
	if not ok then
		dlog('echec du drain du chargeur audio : ' .. tostring(err))
		return false, tostring(err)
	end
	return true
end

--- Vrai si la source du son est reellement chargee (soundObj valide).
-- Sans API cache (tests unitaires, environnement degrade), la verification est
-- impossible : on conserve le comportement historique (laisser passer).
function audio_director.isLoaded(name)
	if not cache or not cache.cachedSounds then return true end
	local path = audio_director.paths[name]
	if not path then return false end
	return cache.cachedSounds[path] ~= nil
end

--- Reconcilie loaded/failed avec le cache reel apres un drain.
-- Un son enregistre mais jamais charge est marque en echec : le controleur
-- utilise audio_director.failed pour replier sur une voix de secours, et play()
-- refusera ce nom au lieu de planter dans soundmanager.lua:186.
function audio_director.refreshLoaded()
	audio_director.loaded = {}
	if not cache or not cache.cachedSounds then return end
	for name, path in pairs(audio_director.paths) do
		if cache.cachedSounds[path] ~= nil then
			audio_director.loaded[name] = true
			audio_director.failed[name] = nil
		elseif audio_director.registered[name] and not audio_director.failed[name] then
			audio_director.failed[name] = 'source non chargee par le thread audio'
			dlog('son non charge : ' .. tostring(name) .. ' (' .. tostring(path) .. ')')
		end
	end
end

--- Enregistre tous les effets du mod, puis drain le chargeur asynchrone.
function audio_director.registerAll()
	audio_director.paths = {}
	audio_director.loaded = {}
	audio_director.refused = {}
	audio_director.tankLayerRefused = nil
	audio_director.spatial, audio_director.active = {}, {}
	local S = 'sounds/'
	-- Sons de zombies : { nom, fichier, volume, genre, classe, pitchVariance }.
	-- Portee et volume viennent de config.audio (spatialSpec). Tous MONO (3D
	-- moteur, voir header). Autres sons : { nom, fichier, volume }.
	local PV_NORMAL = { 0.94, 1.06 }
	local PV_SPRINTER = { 0.97, 1.12 }
	local PV_TANK = { 0.88, 1.0 }
	local PV_SPITTER = { 0.9, 1.05 }
	local PV_EXPLODER = { 0.95, 1.08 }
	local PV_SCREAMER = { 0.95, 1.08 }
	local defs = {
		-- zombies — voix synthetiques de secours (tools/generate_audio.py),
		-- mono, meme portee que les voix externes de leur categorie.
		{ 'ds_growl_normal',    S .. 'zombies/ds_growl_normal.ogg', 0.7, 'growl', 'normal', PV_NORMAL },
		-- Voix derivees de sources libres : voir LICENSES.md et
		-- tools/fetch_external_audio.py (auteurs, URL, licences, SHA-256).
		-- Plusieurs timbres reels par categorie, tires au sort dans play().
		{ 'ds_external_moan_normal', S .. 'zombies/ds_external_moan_normal.ogg', 0.8, 'growl', 'normal', PV_NORMAL },
		{ 'ds_external_groan_normal', S .. 'zombies/ds_external_groan_normal.ogg', 0.8, 'growl', 'normal', PV_NORMAL },
		{ 'ds_external_growl_normal', S .. 'zombies/ds_external_growl_normal.ogg', 0.8, 'growl', 'normal', PV_NORMAL },
		{ 'ds_external_snarl_normal', S .. 'zombies/ds_external_snarl_normal.ogg', 0.8, 'growl', 'normal', PV_NORMAL },
		{ 'ds_external_rattle_normal', S .. 'zombies/ds_external_rattle_normal.ogg', 0.8, 'growl', 'normal', PV_NORMAL },
		{ 'ds_external_growl_sprinter', S .. 'zombies/ds_external_growl_sprinter.ogg', 0.8, 'growl', 'sprinter', PV_SPRINTER },
		{ 'ds_external_screech_sprinter', S .. 'zombies/ds_external_screech_sprinter.ogg', 0.8, 'growl', 'sprinter', PV_SPRINTER },
		{ 'ds_external_snarl_sprinter', S .. 'zombies/ds_external_snarl_sprinter.ogg', 0.8, 'growl', 'sprinter', PV_SPRINTER },
		{ 'ds_external_shriek_sprinter', S .. 'zombies/ds_external_shriek_sprinter.ogg', 0.8, 'growl', 'sprinter', PV_SPRINTER },
		{ 'ds_external_yap_sprinter', S .. 'zombies/ds_external_yap_sprinter.ogg', 0.8, 'growl', 'sprinter', PV_SPRINTER },
		{ 'ds_external_moan_tank', S .. 'zombies/ds_external_moan_tank.ogg', 0.9, 'growl', 'tank', PV_TANK },
		{ 'ds_external_growl_tank', S .. 'zombies/ds_external_growl_tank.ogg', 0.9, 'growl', 'tank', PV_TANK },
		{ 'ds_external_roar_tank', S .. 'zombies/ds_external_roar_tank.ogg', 0.9, 'growl', 'tank', PV_TANK },
		{ 'ds_external_rumble_tank', S .. 'zombies/ds_external_rumble_tank.ogg', 0.9, 'growl', 'tank', PV_TANK },
		{ 'ds_external_bellow_tank', S .. 'zombies/ds_external_bellow_tank.ogg', 0.9, 'growl', 'tank', PV_TANK },
		-- cracheur : gargouillis propres a l'espece
		{ 'ds_external_gargle_spitter', S .. 'zombies/ds_external_gargle_spitter.ogg', 0.85, 'growl', 'spitter', PV_SPITTER },
		{ 'ds_external_gargle2_spitter', S .. 'zombies/ds_external_gargle2_spitter.ogg', 0.85, 'growl', 'spitter', PV_SPITTER },
		{ 'ds_external_bubble_spitter', S .. 'zombies/ds_external_bubble_spitter.ogg', 0.85, 'growl', 'spitter', PV_SPITTER },
		{ 'ds_external_retch_spitter', S .. 'zombies/ds_external_retch_spitter.ogg', 0.85, 'growl', 'spitter', PV_SPITTER },
		{ 'ds_external_death_spitter', S .. 'zombies/ds_external_death_sprinter.ogg', 0.85, 'cue', 'spitter', { 0.68, 0.8 } },
		{ 'ds_death_spitter',   S .. 'zombies/ds_death_sprinter.ogg', 0.8, 'cue', 'spitter', { 0.68, 0.8 } },
		-- lancers du Lanceur (tools/generate_spitter_audio.py) : arrachement, vol, impacts, tapis
		{ 'ds_fung_rip',        S .. 'zombies/ds_fung_rip.ogg', 0.75, 'cue', 'spitter', { 0.94, 1.06 } },
		{ 'ds_fung_pluck',      S .. 'zombies/ds_fung_pluck.ogg', 0.7, 'cue', 'spitter', { 0.94, 1.06 } },
		{ 'ds_fung_whoosh',     S .. 'zombies/ds_fung_whoosh.ogg', 0.65, 'cue', 'spitter', { 0.92, 1.08 } },
		{ 'ds_fung_thud',       S .. 'zombies/ds_fung_thud.ogg', 0.7, 'cue', 'spitter', { 0.92, 1.08 } },
		{ 'ds_fung_burst',      S .. 'zombies/ds_fung_burst.ogg', 0.7, 'cue', 'spitter', { 0.94, 1.06 } },
		{ 'ds_fung_sizzle',     S .. 'zombies/ds_fung_sizzle.ogg', 0.4, 'cue', 'spitter', { 0.95, 1.05 } },
		{ 'ds_fung_grow',       S .. 'zombies/ds_fung_grow.ogg', 0.35, 'cue', 'spitter', { 0.95, 1.05 } },
		-- explosif : voix qui halète, sac qui grince, éclatement et souffle de spores
		-- (tools/generate_exploder_audio.py). Le frag_explode du jeu est muet pour lui.
		{ 'ds_external_wheeze_exploder', S .. 'zombies/ds_external_wheeze_exploder.ogg', 0.85, 'growl', 'exploder', PV_EXPLODER },
		{ 'ds_external_pant_exploder', S .. 'zombies/ds_external_pant_exploder.ogg', 0.85, 'growl', 'exploder', PV_EXPLODER },
		{ 'ds_external_rasp_exploder', S .. 'zombies/ds_external_rasp_exploder.ogg', 0.85, 'growl', 'exploder', PV_EXPLODER },
		{ 'ds_external_huff_exploder', S .. 'zombies/ds_external_huff_exploder.ogg', 0.85, 'growl', 'exploder', PV_EXPLODER },
		{ 'ds_external_death_exploder', S .. 'zombies/ds_external_death_exploder.ogg', 0.8, 'cue', 'exploder', { 0.92, 1.05 } },
		{ 'ds_exploder_fuse',   S .. 'zombies/ds_exploder_fuse.ogg', 1.0, 'fuse', 'exploder' },
		{ 'ds_exploder_shot',   S .. 'zombies/ds_exploder_shot.ogg', 1.0, 'fuse', 'exploder' },
		{ 'ds_exploder_burst',  S .. 'zombies/ds_exploder_burst.ogg', 0.9, 'burst', 'exploder', { 0.92, 1.05 } },
		-- hurleur : plaintes, inspiration, cri (synthétique en repli), mort
		{ 'ds_external_whimper_screamer', S .. 'zombies/ds_external_whimper_screamer.ogg', 0.8, 'growl', 'screamer', PV_SCREAMER },
		{ 'ds_external_sob_screamer', S .. 'zombies/ds_external_sob_screamer.ogg', 0.8, 'growl', 'screamer', PV_SCREAMER },
		{ 'ds_external_wail_screamer', S .. 'zombies/ds_external_wail_screamer.ogg', 0.8, 'growl', 'screamer', PV_SCREAMER },
		{ 'ds_external_keen_screamer', S .. 'zombies/ds_external_keen_screamer.ogg', 0.8, 'growl', 'screamer', PV_SCREAMER },
		{ 'ds_external_death_screamer', S .. 'zombies/ds_external_death_screamer.ogg', 0.8, 'cue', 'screamer', PV_SCREAMER },
		{ 'ds_screamer_inhale', S .. 'zombies/ds_screamer_inhale.ogg', 0.8, 'inhale', 'screamer' },
		{ 'ds_external_scream_screamer', S .. 'zombies/ds_external_scream_screamer.ogg', 0.85, 'scream', 'screamer', { 0.95, 1.05 } },
		{ 'ds_external_howl_screamer', S .. 'zombies/ds_external_howl_screamer.ogg', 0.85, 'scream', 'screamer', { 0.95, 1.05 } },
		{ 'ds_screamer_scream', S .. 'zombies/ds_screamer_scream.ogg', 0.85, 'scream', 'screamer', { 0.95, 1.05 } },
		-- cris de mort externes (variantes de ds_death_* via voiceVariants)
		{ 'ds_external_death_normal', S .. 'zombies/ds_external_death_normal.ogg', 0.85, 'cue', 'normal', { 0.9, 1.05 } },
		{ 'ds_external_scream_normal', S .. 'zombies/ds_external_scream_normal.ogg', 0.8, 'cue', 'normal', { 0.9, 1.05 } },
		{ 'ds_external_death_sprinter', S .. 'zombies/ds_external_death_sprinter.ogg', 0.8, 'cue', 'sprinter', { 0.95, 1.1 } },
		{ 'ds_external_death_tank', S .. 'zombies/ds_external_death_tank.ogg', 0.9, 'cue', 'tank', { 0.85, 0.98 } },
		-- deplacements externes (variantes de ds_run_sprinter / ds_step_tank)
		{ 'ds_external_run_sprinter', S .. 'zombies/ds_external_run_sprinter.ogg', 0.6, 'step', 'sprinter', { 0.95, 1.1 } },
		{ 'ds_external_step_tank', S .. 'zombies/ds_external_step_tank.ogg', 0.9, 'step', 'tank', { 0.9, 1.05 } },
		{ 'ds_attack_normal',   S .. 'zombies/ds_attack_normal.ogg', 0.8, 'cue', 'normal' },
		{ 'ds_impact_normal',   S .. 'zombies/ds_impact_normal.ogg', 0.7, 'cue', 'normal' },
		{ 'ds_death_normal',    S .. 'zombies/ds_death_normal.ogg', 0.8, 'cue', 'normal', { 0.9, 1.05 } },
		{ 'ds_screech_sprinter', S .. 'zombies/ds_screech_sprinter.ogg', 0.8, 'growl', 'sprinter', PV_SPRINTER },
		{ 'ds_run_sprinter',    S .. 'zombies/ds_run_sprinter.ogg', 0.6, 'step', 'sprinter', { 0.95, 1.1 } },
		{ 'ds_attack_sprinter', S .. 'zombies/ds_attack_sprinter.ogg', 0.8, 'cue', 'sprinter' },
		{ 'ds_impact_sprinter', S .. 'zombies/ds_impact_sprinter.ogg', 0.7, 'cue', 'sprinter' },
		{ 'ds_death_sprinter',  S .. 'zombies/ds_death_sprinter.ogg', 0.8, 'cue', 'sprinter', { 0.95, 1.1 } },
		{ 'ds_step_tank',       S .. 'zombies/ds_step_tank.ogg', 0.9, 'step', 'tank', { 0.9, 1.05 } },
		{ 'ds_growl_tank',      S .. 'zombies/ds_growl_tank.ogg', 0.9, 'growl', 'tank', PV_TANK },
		{ 'ds_attack_tank',     S .. 'zombies/ds_attack_tank.ogg', 0.9, 'cue', 'tank' },
		{ 'ds_impact_tank',     S .. 'zombies/ds_impact_tank.ogg', 0.8, 'cue', 'tank' },
		{ 'ds_death_tank',      S .. 'zombies/ds_death_tank.ogg', 0.9, 'cue', 'tank', { 0.85, 0.98 } },
		-- mastication (scripts/feast.lua, tools/generate_feast_audio.py)
		{ 'ds_feast_1', S .. 'zombies/ds_feast_1.ogg', 0.55, 'step', 'normal', { 0.9, 1.1 } },
		{ 'ds_feast_2', S .. 'zombies/ds_feast_2.ogg', 0.55, 'step', 'normal', { 0.9, 1.1 } },
		{ 'ds_feast_3', S .. 'zombies/ds_feast_3.ogg', 0.55, 'step', 'normal', { 0.9, 1.1 } },
		-- le mycélium qui écoute (scripts/mycelium.lua, tools/generate_mycelium_audio.py)
		{ 'ds_myc_squelch_1', S .. 'zombies/ds_myc_squelch_1.ogg', 0.6, 'cue', 'normal', { 0.9, 1.1 } },
		{ 'ds_myc_squelch_2', S .. 'zombies/ds_myc_squelch_2.ogg', 0.6, 'cue', 'normal', { 0.9, 1.1 } },
		{ 'ds_myc_squelch_3', S .. 'zombies/ds_myc_squelch_3.ogg', 0.6, 'cue', 'normal', { 0.9, 1.1 } },
		{ 'ds_myc_alert',     S .. 'zombies/ds_myc_alert.ogg', 0.85, 'cue', 'normal', { 0.95, 1.05 } },
		-- vagues
		{ 'ds_wave_start',      S .. 'waves/ds_wave_start.ogg', 0.8 },
		{ 'ds_wave_end',        S .. 'waves/ds_wave_end.ogg', 0.7 },
		{ 'ds_spawn_distant',   S .. 'waves/ds_spawn_distant.ogg', 0.6 },
		-- émetteur de l'avant-poste (scripts/turrets.lua)
		{ 'ds_emitter_pulse',   S .. 'waves/ds_emitter_pulse.ogg', 0.45, 'cue', 'normal', { 1, 1 } },
		{ 'ds_emitter_alarm',   S .. 'waves/ds_emitter_alarm.ogg', 0.7 },
		-- joueur / munitions
		{ 'ds_empty_click',     S .. 'player/ds_empty_click.ogg', 0.7 },
		{ 'ds_pickup_ammo',     S .. 'player/ds_pickup_ammo.ogg', 0.7 },
		{ 'ds_low_ammo',        S .. 'player/ds_low_ammo.ogg', 0.5 },
		{ 'ds_player_death',    S .. 'player/ds_player_death.ogg', 0.9 },
		-- interface
		{ 'ds_ui_hover',        S .. 'ui/ds_ui_hover.ogg', 0.4 },
		{ 'ds_ui_confirm',      S .. 'ui/ds_ui_confirm.ogg', 0.6 },
		{ 'ds_ui_back',         S .. 'ui/ds_ui_back.ogg', 0.6 },
		{ 'ds_ui_error',        S .. 'ui/ds_ui_error.ogg', 0.6 },
	}
	-- voix des trois boss (scripts/boss_data.lua, tools/generate_boss_audio.py)
	for _, d in ipairs(require('scripts/boss_data').soundDefs(S)) do defs[#defs + 1] = d end
	-- les vieux infectés (scripts/elders.lua, tools/generate_elder_audio.py)
	for _, name in ipairs({ 'ds_elder_voice', 'ds_elder_listen', 'ds_elder_lunge' }) do
		defs[#defs + 1] = { name, S .. 'zombies/' .. name .. '.ogg', 0.85, 'growl', 'normal', { 0.92, 1.06 } }
	end
	for _, d in ipairs(defs) do
		local spec = d[4] and spatialSpec(d[4], d[5]) or nil
		audio_director.spatial[d[1]] = spec
		registerSound(d[1], sfxDef(d[1], d[2], d[3], spec and spec.reach,
			spec and spec.reach + CAMERA_LEAD, d[6]), spec and VOICE_COPIES or 1)
	end
	-- ambiances de SOURDINE (scripts/sourdine_ambiance.lua)
	require('scripts/sourdine_ambiance').registerSounds(registerSound, sfxDef, loopDef)
	-- respiration et verre du masque à gaz (scripts/gasmask_audio.lua)
	require('scripts/gasmask_audio').registerSounds(registerSound, sfxDef)
	-- boucles d'ambiance
	registerSound('ds_wind_loop', loopDef('ds_wind_loop',
		S .. 'ambience/ds_wind_loop.ogg', 0.35,
		(sound and sound.VOLUME_TYPES and sound.VOLUME_TYPES.AMBIENT) or nil))
	registerSound('ds_creak_1', sfxDef('ds_creak_1', S .. 'ambience/ds_creak_1.ogg', 0.5))
	registerSound('ds_creak_2', sfxDef('ds_creak_2', S .. 'ambience/ds_creak_2.ogg', 0.5))
	registerSound('ds_distant_1', sfxDef('ds_distant_1', S .. 'ambience/ds_distant_1.ogg', 0.5))
	-- la horde des egouts (scripts/sewer_mood.lua, tools/generate_horde_audio.py)
	for _, d in ipairs({ { 'ds_horde_wave', 0.9 }, { 'ds_horde_tremor', 0.75 }, { 'ds_horde_over', 0.6 } }) do
		registerSound(d[1], sfxDef(d[1], S .. 'waves/' .. d[1] .. '.ogg', d[2]))
	end
	registerSound('ds_horde_rumble', loopDef('ds_horde_rumble', S .. 'waves/ds_horde_rumble.ogg', 0.8,
		(sound and sound.VOLUME_TYPES and sound.VOLUME_TYPES.EFFECTS) or nil))
	-- couche tank (boucle grave par-dessus la musique)
	registerSound('ds_ambience_tank', loopDef('ds_ambience_tank',
		'music/ds_ambience_tank.ogg', config.audio.tankLayerVolume,
		(sound and sound.VOLUME_TYPES and sound.VOLUME_TYPES.MUSIC) or nil))

	-- le morceau des égouts (scripts/sewer_story.lua) : une musique de combat du jeu, lue en flux chez
	-- le joueur (rien n'est copié dans le mod), sur le volume de la musique. Absente : rien.
	if audio_director.gameFileExists(audio_director.SEWER_LOOP) then
		local sewerLoop = loopDef('ds_sewers_music', audio_director.SEWER_LOOP, 0.9,
			(sound and sound.VOLUME_TYPES and sound.VOLUME_TYPES.MUSIC) or nil)
		sewerLoop.sound = { audio_director.SEWER_LOOP } -- chemin du jeu, pas du mod
		sewerLoop.soundType = 'stream'
		registerSound('ds_sewers_music', sewerLoop)
	end

	-- DRAIN : soumettre le batch au thread et remplir les soundObj. Sans lui,
	-- rien de ce qui precede n'est audible (voir header).
	local drained, drainErr = audio_director.flushLoading()
	audio_director.refreshLoaded()

	local nOk, nLoaded = 0, 0
	for _ in pairs(audio_director.registered) do nOk = nOk + 1 end
	for _ in pairs(audio_director.loaded) do nLoaded = nLoaded + 1 end
	dlog('sons enregistres : ' .. nOk .. ' / ' .. (nOk + #audio_director.failed)
		.. ' ; charges : ' .. nLoaded
		.. (drained and '' or (' ; drain echoue : ' .. tostring(drainErr))))
end

--- Enregistre la playlist musicale du mod.
-- CALM/SUSPICION -> boucle calme (preparation/intermission) ;
-- ALERT/ALERT_SUSTAIN/COMBAT -> boucle combat (vagues, zombies alertes).
-- Les transitions sont gerees par le systeme de playlist du jeu.
--
-- N'UTILISER PAS modDir avec le chemin absolu S:/... capture au boot :
-- music_playlist.getTrackByPath ferait love.filesystem.setCurrentDirectory
-- dans le thread musique, et les crashlogs 18-42-05/18-48-39/18-54-08 ont
-- montre que ce resolver refuse ces chemins absolus. Le pattern DLC est plus
-- sûr : modDir absent et chemins COMPLETS RELATIFS A LA RACINE DU JEU dans
-- contents (« mods/<mod>/files/music/... »), résolus par cache.newSound comme
-- les ressources vanilla et DLC. assetPath conserve cette racine relative.
function audio_director.registerPlaylist()
	-- Les egouts d'ANTIDOTE (scripts/sewer_story.lua), quel que soit l'etat d'alerte : ds_silence fait
	-- taire la musique sous la boucle ds_sewers_music ; ds_sewers la remplace si la boucle ne part pas.
	-- Morceau du jeu absent : ds_sewers n'est pas enregistrée et la musique en cours continue.
	local lists = { ds_silence = assetPath('music/ds_silence.ogg') }
	if audio_director.gameFileExists(audio_director.SEWER_TRACK) then
		lists.ds_sewers = audio_director.SEWER_TRACK
	end
	for name, track in pairs(lists) do
		local sewers, sewerErr = pcall(function()
			local PT = musicPlayback.PLAYLIST_TYPE
			musicPlayback:registerPlaylist({
				name = name, startVolume = 1, snapVolume = 1, volume = 1,
				contents = { [PT.CALM] = { track }, [PT.SUSPICION] = { track }, [PT.ALERT] = { track },
					[PT.ALERT_SUSTAIN] = { track }, [PT.COMBAT] = { track } },
			})
		end)
		if not sewers then dlog('echec playlist ' .. name .. ' : ' .. tostring(sewerErr)) end
	end
	local ok, err = pcall(function()
		if not (musicPlayback and musicPlayback.registerPlaylist) then
			error('musicPlayback.registerPlaylist absent')
		end
		local PT = musicPlayback.PLAYLIST_TYPE
		local calm = assetPath('music/ds_ambience_calm.ogg')
		local combat = assetPath('music/ds_ambience_combat.ogg')
		musicPlayback:registerPlaylist({
			name = 'ds_ambience',
			startVolume = 0.8,
			snapVolume = 0.8,
			volume = 0.8,
			contents = {
				[PT.CALM] = { calm },
				[PT.SUSPICION] = { calm },
				[PT.ALERT] = { combat },
				[PT.ALERT_SUSTAIN] = { combat },
				[PT.COMBAT] = { combat },
			},
		})
	end)
	if ok then
		dlog('playlist ds_ambience enregistree (chemins relatifs racine jeu)')
	else
		dlog('echec playlist : ' .. tostring(err))
	end
	return ok
end

--- Tire au sort une variante reellement chargee pour une voix de categorie.
-- Sans variante chargee, retourne le nom demande (le garde de play() tranchera).
function audio_director.pickVariant(name)
	local variants = audio_director.voiceVariants[name]
	if not variants or #variants == 0 then return name end
	local loaded = {}
	for _, variant in ipairs(variants) do
		if audio_director.isLoaded(variant) then
			loaded[#loaded + 1] = variant
		end
	end
	if #loaded == 0 then return name end
	return loaded[math.random(#loaded)]
end

local function centerOf(object)
	local x, y = nil, nil
	pcall(function() x, y = object:getCenter() end)
	if type(x) == 'number' and type(y) == 'number' then return x, y end
	return nil, nil
end

--- Point d'écoute : le joueur, ou la caméra pendant une cinématique.
local function listener()
	local x, y = nil, nil
	pcall(function() x, y = camera:getSoundOrigin() end)
	if type(x) == 'number' and type(y) == 'number' then return x, y end
	return centerOf(camera)
end

--- Distance entre le joueur et un acteur, ou nil s'il est hors de portee du
-- son. 0 si l'une des positions est illisible.
function audio_director.audibleDistance(name, actor)
	local x, y = centerOf(actor)
	local lx, ly = listener()
	if not x or not lx then return 0 end
	local distance = math.sqrt((x - lx) ^ 2 + (y - ly) ^ 2)
	local spec = audio_director.spatial[audio_director.pickVariant(name)]
	return distance < (spec and spec.reach or math.huge) and distance or nil
end

--- Volume selon la distance : 1 jusqu'à near, 0 à partir de reach. La courbe
-- arrive à zéro sans marche.
function audio_director.gainAt(distance, near, reach)
	if distance <= near then return 1 end
	if distance >= reach then return 0 end
	return ((reach - distance) / (reach - near)) ^ (config.audio.voiceCurve or 1)
end

--- Part d'un grognement gardée à cette distance du joueur : rien de près, tout de loin.
function audio_director.hushAt(distance)
	local hush = config.audio.voiceHush
	if not hush then return 1 end
	return math.max(0, math.min(1, (distance - hush.quiet) / math.max(1, hush.full - hush.quiet)))
end

--- Un mur ou une porte fermée sépare-t-il le joueur du son ? Même rayon que le
-- cône de vue (darkness.lua) : fenêtres et murets laissent passer. Au moindre
-- doute, non : un son n'est jamais étouffé par erreur.
local function behindWall(lx, ly, x, y)
	local ok, blocked = pcall(function()
		local player = getPlayerActor()
		local height = player.getVirtualHeight and player:getVirtualHeight() or 0
		local hit = player:runGenericRaycastNoObject(lx, ly, x, y, height, 0,
			world.BITMASK_WORLD, player)
		return hit.fixture ~= nil
	end)
	return ok and blocked
end

--- Force d'un son entre 0 et 1 : distance, mur et volume propre à la lecture.
local function loudness(voice, lx, ly)
	local gain = voice.mult
	if lx and voice.x then
		gain = gain * audio_director.gainAt(
			math.sqrt((voice.x - lx) ^ 2 + (voice.y - ly) ^ 2), voice.spec.near, voice.spec.reach)
	end
	if voice.hush and lx and voice.x then
		gain = gain * audio_director.hushAt(math.sqrt((voice.x - lx) ^ 2 + (voice.y - ly) ^ 2))
	end
	return gain * (1 - voice.wall * (1 - ((config.audio.wall or {}).volume or 1)))
end

--- Plusieurs zombies ensemble : leur puissance totale est plafonnée à celle
-- d'un seul zombie au contact, multipliée par voiceTotal. Les signaux de danger
-- ne comptent pas et ne sont jamais baissés.
local function crowdScale(power)
	local ceiling = config.audio.voiceTotal
	if not ceiling or power <= ceiling * ceiling then return 1 end
	return ceiling / math.sqrt(power)
end

local function crowdPower(except)
	local power = 0
	for _, voice in ipairs(audio_director.active) do
		if voice ~= except and not voice.spec.alert then power = power + voice.loud ^ 2 end
	end
	return power
end

--- Étouffe le son derrière un mur, par paliers (un filtre par dixième d'aigus).
-- Le filtre de la salle, posé par le jeu au départ du son, reste un maximum.
local mufflers = {}
local function applyMuffle(voice)
	local treble = 1 - voice.wall * (1 - ((config.audio.wall or {}).treble or 1))
	treble = math.floor(math.min(treble, voice.roomTreble) * 10 + 0.5) / 10
	if treble == voice.treble then return end
	voice.treble = treble
	mufflers[treble] = mufflers[treble] or { type = 'lowpass', volume = 1, highgain = treble }
	voice.container:setFilter(mufflers[treble])
end

--- Suit le zombie. Retiré du monde, il laisse le son là où il était : sans
-- cela, le moteur le placerait au centre puis à son point de départ.
local function follow(voice)
	local actor = voice.actor
	if not actor then return end
	local ok, valid = pcall(actor.isValid, actor)
	local x, y = nil, nil
	if ok and valid then x, y = centerOf(actor) end
	if x then
		voice.x, voice.y = x, y
	else
		voice.actor = nil
		voice.container:setPositionData(nil, voice.x, voice.y)
	end
end

--- Une place pour ce son ? Grognements et pas : maxVoices au plus de chaque
-- genre. Plus proche que le plus faible, il prend sa place ; sinon il attend.
local function makeRoom(kind, loud)
	if kind ~= 'growl' and kind ~= 'step' then return true end
	local count, faintest = 0, nil
	for _, voice in ipairs(audio_director.active) do
		if voice.spec.kind == kind and not voice.leaving then
			count = count + 1
			if not faintest or voice.loud < faintest.loud then faintest = voice end
		end
	end
	if count < (config.audio.maxVoices or math.huge) then return true end
	if not faintest or loud < faintest.loud * 1.5 then return false end
	faintest.leaving = true
	return true
end

--- Fait vivre les sons de zombies en cours : position, distance, murs, nombre.
-- A appeler a chaque frame. dt = 0 (pause) : rien ne bouge.
function audio_director.update(dt, zombies)
	if dt <= 0 then return end
	local ok, err = pcall(function()
		local active, lx, ly = audio_director.active, listener()
		local wall = config.audio.wall or {}
		for i = #active, 1, -1 do
			local voice = active[i]
			if not voice.container:getActive() then
				table.remove(active, i)
			else
				follow(voice)
				voice.wallTimer = voice.wallTimer - dt
				if voice.wallTimer <= 0 and lx then
					voice.wallTimer = wall.interval or 0.2
					voice.blocked = behindWall(lx, ly, voice.x, voice.y)
				end
				local step = dt / 0.25
				voice.wall = voice.blocked and math.min(1, voice.wall + step)
					or math.max(0, voice.wall - step)
				voice.loud = voice.leaving and 0 or loudness(voice, lx, ly)
			end
		end
		local scale = crowdScale(crowdPower())
		for i = #active, 1, -1 do
			local voice = active[i]
			local target = voice.loud * voice.spec.level * (voice.spec.alert and 1 or scale)
			voice.gain = voice.gain + (target - voice.gain) * math.min(1, dt / 0.08)
			voice.container:setVolumeMult(voice.gain)
			applyMuffle(voice)
			if voice.leaving and voice.gain < 0.01 then
				table.remove(active, i)
				sound.manager:stopSound(voice.container)
			end
		end
		audio_director.updateTankLayer(dt, zombies, lx, ly)
	end)
	if not ok then
		audio_director.active = {}
		if not audio_director.updateFailed then
			audio_director.updateFailed = true
			dlog('suivi des sons ERREUR : ' .. tostring(err))
		end
	end
end

--- Joue un effet (defensif). Retourne ok, conteneur, enLecture, 'busy'.
-- Refuse de jouer une source non chargee : sound.manager:play dereference
-- container.soundObj sans garde (soundmanager.lua:186) et planterait sinon.
-- Signatures prouvees :
--   - sound:playWorld(name, parent, x, y) — game/sound_effects.lua:254.
--     parent nil + x,y : position figee au point (x,y), spatialisee 3D par le
--     moteur si la source est mono. parent = objet acteur (isValid/getCenter)
--     : la source SUIT l'acteur image par image (sound_container.lua:286/394),
--     pattern vanilla game/actor.lua:2111. Si x,y sont nil mais parent non nil,
--     playWorld résout parent:getPos() lui-meme (meme dump).
--   - sound:play(name) — non positionnel (engine/soundchannel.lua:288).
-- volumeMult : facteur de volume de cette lecture (5e argument de playWorld).
-- 'busy' : trop de voix plus proches ; le zombie peut retenter bientot.
function audio_director.play(name, x, y, parent, volumeMult, hush)
	local target = audio_director.pickVariant(name)
	if not audio_director.isLoaded(target) then
		-- une ligne par son : un refus se répète à chaque frame
		if audio_director.refused[target] then return false, nil, false end
		audio_director.refused[target] = true
		dlog('lecture refusee (source non chargee) : ' .. tostring(target))
		return false, nil, false
	end
	local spec, voice = audio_director.spatial[target], nil
	local volume = volumeMult
	if spec and ((x and y) or parent) then
		voice = { spec = spec, actor = parent, owner = parent, x = x, y = y, mult = volumeMult or 1,
			hush = hush, wall = 0, wallTimer = (config.audio.wall or {}).interval or 0.2 }
		local lx, ly = listener()
		voice.blocked = lx and x and behindWall(lx, ly, x, y) or false
		voice.wall = voice.blocked and 1 or 0
		voice.loud = loudness(voice, lx, ly)
		if voice.loud <= 0 then return true, nil, false end
		if not makeRoom(spec.kind, voice.loud) then return true, nil, false, 'busy' end
		volume = voice.loud * spec.level
		if not spec.alert then volume = volume * crowdScale(crowdPower() + voice.loud ^ 2) end
		voice.gain = volume
	end
	local ok, container, playing = pcall(function()
		if (x and y) or parent then
			if not (sound and sound.playWorld) then
				error('sound:playWorld absent')
			end
			return sound:playWorld(target, parent, x, y, volume)
		end
		if not (sound and sound.play) then
			error('sound:play absent')
		end
		return sound:play(target)
	end)
	if not ok then
		dlog('echec lecture ' .. tostring(target) .. ' : ' .. tostring(container))
		return false, nil, false
	end
	-- playWorld rend l'effet de la salle, pas l'etat de lecture (sound_effects.lua
	-- pc 47) : c'est le conteneur qui le connait (_play, soundmanager.lua:301).
	if voice and container and container.getActive then playing = container:getActive() end
	if voice and x and playing and container.setVolumeMult then
		-- Le moteur réutilise ses conteneurs : l'ancien suivi s'arrête.
		for i = #audio_director.active, 1, -1 do
			if audio_director.active[i].container == container then
				table.remove(audio_director.active, i)
			end
		end
		local room = container:getLastFilter()
		voice.container, voice.roomTreble = container, room and room.highgain or 1
		voice.treble = voice.roomTreble
		applyMuffle(voice)
		table.insert(audio_director.active, voice)
	end
	return true, container, playing
end

--- Joue un effet positionnel qui SUIT un acteur zombie (parent moteur prouve,
-- voir header). x,y sont lus sur actor:getCenter() ; tant que actor:isValid()
-- le moteur re-positionne la source chaque frame sur le centre de l'acteur.
-- Si getCenter echoue, repli sur la resolution parent:getPos() de playWorld,
-- puis sur une lecture non positionnelle si actor est nil. Le controller
-- utilise ce helper pour les voix, les deplacements et les morts de zombies.
-- Hors de portee, rien n'est joue (voir VOICE_COPIES).
function audio_director.playAt(name, actor, volumeMult, hush)
	local x, y = nil, nil
	if actor then
		if not audio_director.audibleDistance(name, actor) then return true, nil, false end
		x, y = centerOf(actor)
	end
	return audio_director.play(name, x, y, actor, volumeMult, hush)
end

--- Coupe en fondu les sons d'un genre joués par un acteur : le cri d'un
-- hurleur abattu s'arrête avec lui.
function audio_director.hush(actor, kind)
	for _, voice in ipairs(audio_director.active) do
		if voice.owner == actor and voice.spec.kind == kind then voice.leaving = true end
	end
end

--- Arrete la boucle Tank sans perdre le conteneur si l'API echoue : un
-- nouvel appel pourra reessayer au lieu de laisser une lecture orpheline.
local function stopTankLayer()
	local container = audio_director.tankLayerContainer
	if not container then
		audio_director.tankLayerPlaying = false
		return true
	end
	local ok, err = pcall(function()
		if not (sound and sound.manager and sound.manager.stopSound) then
			error('sound.manager:stopSound absent')
		end
		sound.manager:stopSound(container)
	end)
	if not ok then
		dlog('echec arret de la couche tank : ' .. tostring(err))
		return false
	end
	audio_director.tankLayerContainer = nil
	audio_director.tankLayerPlaying = false
	dlog('couche tank desactivee')
	return true
end

--- Couche tank : son volume suit le Tank le plus proche. Sans direction, car
-- c'est une musique stereo (noSpatial). Elle demarre muette et monte.
function audio_director.updateTankLayer(dt, zombies, lx, ly)
	local container = audio_director.tankLayerContainer
	if not (container and container.setVolumeMult) then return end
	local loud = 0
	for _, z in ipairs(zombies or {}) do
		if z.category == 'tank' and z.actor then
			local x, y = centerOf(z.actor)
			local distance = x and lx and math.sqrt((x - lx) ^ 2 + (y - ly) ^ 2) or 0
			loud = math.max(loud, audio_director.gainAt(distance, config.audio.voiceNear,
				config.audio.tankLayerRange))
		end
	end
	local gain = audio_director.tankLayerGain or 0
	gain = gain + (loud - gain) * math.min(1, dt / 0.5)
	audio_director.tankLayerGain = gain
	container:setVolumeMult(gain)
end

--- Couche tank : boucle grave demarrable et arretable via son conteneur.
-- sound:play retourne (container, playing) ; sound.manager:stopSound(container)
-- retire le conteneur de la liste puis appelle container:remove()
-- (engine/soundmanager.lua:67). Aucun double demarrage n'est autorise.
function audio_director.setTankLayer(active)
	active = active and true or false
	if active then
		if audio_director.tankLayerPlaying and audio_director.tankLayerContainer then
			return true
		end
		-- Conteneur residuel apres un arret precedent en echec : le stopper
		-- avant toute nouvelle lecture pour eviter deux boucles simultanees.
		if audio_director.tankLayerContainer and not stopTankLayer() then
			return false
		end
		local ok, container, playing = audio_director.play('ds_ambience_tank')
		if not ok or not container or playing == false then
			audio_director.tankLayerPlaying = false
			audio_director.tankLayerContainer = nil
			if not audio_director.tankLayerRefused then
				audio_director.tankLayerRefused = true
				dlog('echec activation de la couche tank')
			end
			return false
		end
		audio_director.tankLayerContainer = container
		audio_director.tankLayerPlaying = true
		audio_director.tankLayerGain = 0
		if container.setVolumeMult then container:setVolumeMult(0) end
		dlog('couche tank activatee')
		return true
	end
	if not audio_director.tankLayerPlaying and not audio_director.tankLayerContainer then
		return true
	end
	return stopTankLayer()
end

return audio_director
