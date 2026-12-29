-- Tests du chargement audio asynchrone DEAD SIGNAL (prefixe distinct
-- « test_dsaudio_ » pour ne pas entrer en collision avec les autres chantiers).
--
-- Couvre la mecanique prouvee par desassemblage LuaJIT :
--   - _setupSound (engine/soundchannel.lua:137) prend le chemin ASYNCHRONE
--     des que le global MOD_DIRECTORY est nil (toute registration apres le
--     main.lua du mod) : cache.newSoundThreaded + conteneur SANS soundObj.
--   - cache.processSourceLoadCache (engine/filecache.lua:163) est le SEUL
--     drain (soumission du batch + sound.onSoundLoaded qui remplit soundObj) ;
--     le jeu ne l'appelle qu'au boot (game.onStarted). registerAll doit donc
--     l'appeler lui-meme, sinon les sons restent muets et tout play non
--     protege crash dans soundmanager.lua:186 (soundObj nil).
--   - cache.cachedSounds est indexe par le CHEMIN pour les definitions en
--     table (sound = { chemin }).
--   - Les chemins transmis au thread doivent etre relatifs racine jeu
--     (« mods/<mod>/files/... »), jamais absolus S:/... (crashlog 18:54:08).
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local audio = require('scripts/audio_director')

_G.print = function() end

local LUAJIT_SLICES = nil -- (reserve)

local function resetAudio()
	audio.registered = {}
	audio.failed = {}
	audio.paths = {}
	audio.loaded = {}
	audio.tankLayerPlaying = false
	audio.tankLayerContainer = nil
end

local function mockRegister(captured)
	_G.register = {
		newSoundData = function(def, priority)
			captured[def.name] = def
		end,
	}
end

local function mockSoundTypes()
	_G.sound = {
		VOLUME_TYPES = { EFFECTS = 'effects', AMBIENT = 'ambient', MUSIC = 'music' },
	}
end

T.test('registerAll appelle le drain du chargeur apres l enregistrement', function()
	resetAudio()
	audio.setModDirectory('mock-mod-dir')
	local captured = {}
	mockRegister(captured)
	mockSoundTypes()
	local drainCalls = 0
	_G.cache = {
		cachedSounds = {},
		processSourceLoadCache = function()
			drainCalls = drainCalls + 1
			-- Simule le thread : toutes les sources demandees sont livrees,
			-- indexees par chemin (definitions en table).
			for name, def in pairs(captured) do
				_G.cache.cachedSounds[def.sound[1]] = { fake = name }
			end
		end,
	}
	audio.registerAll()
	T.assertEqual(drainCalls, 1, 'le drain doit etre appele une fois par registerAll')
	T.assertTrue(audio.loaded.ds_growl_normal == true, 'ds_growl_normal doit etre charge')
	T.assertTrue(audio.loaded.ds_ambience_tank == true, 'ds_ambience_tank doit etre charge')
	T.assertEqual(audio.failed.ds_growl_normal, nil)
	_G.cache = nil
	audio.setModDirectory(nil)
end)

T.test('refreshLoaded marque en echec un son enregistre mais jamais charge', function()
	resetAudio()
	audio.setModDirectory('mock-mod-dir')
	local captured = {}
	mockRegister(captured)
	mockSoundTypes()
	_G.cache = {
		cachedSounds = {
			-- Seul ds_growl_normal est livre par le thread ; les autres non.
			['mock-mod-dir/sounds/zombies/ds_growl_normal.ogg'] = { fake = true },
		},
		processSourceLoadCache = function() end,
	}
	audio.registerAll()
	T.assertTrue(audio.loaded.ds_growl_normal == true)
	T.assertTrue(audio.failed.ds_external_moan_normal ~= nil,
		'une voix non livree doit etre marquee en echec pour le repli du controleur')
	T.assertTrue(audio.failed.ds_wave_start ~= nil)
	T.assertEqual(audio.loaded.ds_wave_start, nil)
	_G.cache = nil
	audio.setModDirectory(nil)
end)

T.test('isLoaded : nom inconnu refuse, son charge accepte, sans cache on laisse passer', function()
	resetAudio()
	audio.paths.ds_growl_normal = 'mods/dead_signal/files/sounds/zombies/ds_growl_normal.ogg'
	_G.cache = { cachedSounds = {
		['mods/dead_signal/files/sounds/zombies/ds_growl_normal.ogg'] = { fake = true },
	} }
	T.assertTrue(audio.isLoaded('ds_growl_normal'))
	T.assertFalse(audio.isLoaded('ds_inconnu'), 'nom sans chemin enregistre = non charge')
	_G.cache = nil
	T.assertTrue(audio.isLoaded('ds_inconnu'),
		'sans API cache (tests), comportement historique : laisser passer')
end)

T.test('play refuse une source non chargee sans appeler le moteur', function()
	resetAudio()
	audio.paths.ds_growl_normal = 'mods/x/sounds/zombies/ds_growl_normal.ogg'
	_G.cache = { cachedSounds = {} } -- rien de charge
	local engineCalls = 0
	_G.sound = {
		playWorld = function() engineCalls = engineCalls + 1 end,
		play = function() engineCalls = engineCalls + 1 end,
	}
	local ok, container, playing = audio.play('ds_growl_normal', 10, 20)
	T.assertFalse(ok)
	T.assertEqual(container, nil)
	T.assertFalse(playing)
	T.assertEqual(engineCalls, 0, 'aucun appel moteur ne doit avoir lieu')
	_G.cache = nil
	_G.sound = nil
end)

T.test('voix des zombies : trois sources par son, portée connue, rien hors de portée', function()
	resetAudio()
	local oldRegister, oldCamera, oldSound = _G.register, _G.camera, _G.sound
	local copies, played = {}, {}
	_G.cache = nil
	_G.register = { newSoundData = function(def, n) copies[def.name] = n end }
	_G.camera = { getCenter = function() return 9000, 0 end,
		getSoundOrigin = function() return 100, 0 end }
	_G.sound = { playWorld = function(_, name, parent, x, y, volume)
		played[#played + 1] = { name = name, volume = volume }
		return {}, true
	end }
	local ok, err = pcall(function()
		audio.registerAll()
		T.assertEqual(copies.ds_external_moan_normal, 3)
		T.assertEqual(copies.ds_death_tank, 3)
		T.assertEqual(copies.ds_wave_start, 1)
		local range = require('scripts/config').audio.voiceRange.normal
		T.assertEqual(audio.spatial.ds_external_moan_normal.reach, range)
		T.assertEqual(audio.spatial.ds_wind_loop, nil, 'non positionnel')
		local x = 400
		local npc = { getCenter = function() return x, 400 end }
		T.assertEqual(audio.audibleDistance('ds_external_moan_normal', npc), 500, 'depuis le joueur')
		audio.playAt('ds_external_moan_normal', npc, 0.5)
		T.assertEqual(#played, 1)
		local spec = audio.spatial.ds_external_moan_normal
		T.assertNear(played[1].volume,
			0.5 * spec.level * audio.gainAt(500, spec.near, spec.reach), 1e-9)
		x = 2000
		T.assertEqual(audio.audibleDistance('ds_external_moan_normal', npc), nil)
		audio.playAt('ds_external_moan_normal', npc)
		T.assertEqual(#played, 1, 'un zombie lointain ne prend pas la source d un proche')
	end)
	_G.register, _G.camera, _G.sound = oldRegister, oldCamera, oldSound
	if not ok then error(err, 0) end
end)

T.test('play positionnel transmet la variante chargee avec parent=nil (signature reelle)', function()
	resetAudio()
	audio.paths.ds_external_moan_normal = 'mods/x/sounds/zombies/ds_external_moan_normal.ogg'
	audio.paths.ds_external_groan_normal = 'mods/x/sounds/zombies/ds_external_groan_normal.ogg'
	_G.cache = { cachedSounds = {
		['mods/x/sounds/zombies/ds_external_moan_normal.ogg'] = { fake = 1 },
		['mods/x/sounds/zombies/ds_external_groan_normal.ogg'] = { fake = 2 },
	} }
	local calls = {}
	_G.sound = {
		playWorld = function(self, ...)
			calls[#calls + 1] = { n = select('#', ...), ... }
			return { id = 'world' }, true
		end,
	}
	-- Plusieurs tirages : toutes les variantes chargees doivent pouvoir sortir,
	-- jamais un nom hors des deux voix de la categorie.
	local seen = {}
	for _ = 1, 40 do
		local ok, container, playing = audio.play('ds_external_moan_normal', 5, 6)
		T.assertTrue(ok)
		T.assertEqual(playing, true)
		local call = calls[#calls]
		T.assertEqual(call.n, 5)
		T.assertEqual(call[5], require('scripts/config').audio.voiceVolume, 'volume général')
		T.assertEqual(call[2], nil, 'parent doit etre nil')
		T.assertEqual(call[3], 5)
		T.assertEqual(call[4], 6)
		local name = call[1]
		T.assertTrue(name == 'ds_external_moan_normal' or name == 'ds_external_groan_normal',
			'variante inattendue : ' .. tostring(name))
		seen[name] = true
	end
	T.assertTrue(seen.ds_external_moan_normal and seen.ds_external_groan_normal,
		'les deux timbres reels doivent etre tires au sort')
	_G.cache = nil
	_G.sound = nil
end)

T.test('pickVariant ignore les variantes non chargees', function()
	resetAudio()
	audio.paths.ds_external_moan_normal = 'mods/x/a.ogg'
	audio.paths.ds_external_groan_normal = 'mods/x/b.ogg'
	_G.cache = { cachedSounds = { ['mods/x/b.ogg'] = { fake = true } } }
	for _ = 1, 20 do
		T.assertEqual(audio.pickVariant('ds_external_moan_normal'), 'ds_external_groan_normal')
	end
	T.assertEqual(audio.pickVariant('ds_growl_normal'), 'ds_growl_normal',
		'hors voiceVariants, le nom est inchange')
	_G.cache = nil
end)

T.test('flushLoading sans API cache : false sans crash ; erreur du drain journalisee', function()
	resetAudio()
	_G.cache = nil
	local ok = audio.flushLoading()
	T.assertFalse(ok)
	_G.cache = { processSourceLoadCache = function() error('thread mort') end }
	local ok2 = audio.flushLoading()
	T.assertFalse(ok2, 'une erreur du drain doit etre avalee et journalisee')
	_G.cache = nil
end)

T.test('chemins reels : dossier absolu Windows converti en racine jeu mods/', function()
	resetAudio()
	-- Valeur reelle de MOD_DIRECTORY sous Proton (crashlog 18:54:08).
	audio.setModDirectory('S:/steamapps/common/Intravenous 2/mods/dead_signal/files/')
	local captured = {}
	mockRegister(captured)
	mockSoundTypes()
	_G.cache = { cachedSounds = {}, processSourceLoadCache = function() end }
	audio.registerAll()
	T.assertEqual(captured.ds_external_moan_normal.sound[1],
		'mods/dead_signal/files/sounds/zombies/ds_external_moan_normal.ogg')
	T.assertEqual(captured.ds_external_growl_tank.sound[1],
		'mods/dead_signal/files/sounds/zombies/ds_external_growl_tank.ogg')
	T.assertEqual(captured.ds_ambience_tank.sound[1],
		'mods/dead_signal/files/music/ds_ambience_tank.ogg')
	T.assertEqual(captured.ds_wind_loop.sound[1],
		'mods/dead_signal/files/sounds/ambience/ds_wind_loop.ogg')
	-- Aucun chemin ne doit rester absolu (refuse par le thread du chargeur).
	for name, def in pairs(captured) do
		local path = def.sound[1]
		T.assertFalse(path:match('^%a:[/\\]') ~= nil,
			'chemin absolu residuel pour ' .. name .. ' : ' .. path)
		T.assertFalse(path:match('^S:/') ~= nil)
	end
	_G.cache = nil
	audio.setModDirectory(nil)
end)

T.test('registerAll enregistre les trente voix externes reelles', function()
	resetAudio()
	audio.setModDirectory('mock-mod-dir')
	local captured = {}
	mockRegister(captured)
	mockSoundTypes()
	_G.cache = { cachedSounds = {}, processSourceLoadCache = function() end }
	audio.registerAll()
	local expected = {
		-- grognements
		'ds_external_moan_normal', 'ds_external_groan_normal',
		'ds_external_growl_normal', 'ds_external_snarl_normal',
		'ds_external_rattle_normal',
		'ds_external_growl_sprinter', 'ds_external_screech_sprinter',
		'ds_external_snarl_sprinter', 'ds_external_shriek_sprinter',
		'ds_external_yap_sprinter',
		'ds_external_moan_tank', 'ds_external_growl_tank',
		'ds_external_roar_tank', 'ds_external_rumble_tank',
		'ds_external_bellow_tank',
		'ds_external_gargle_spitter', 'ds_external_gargle2_spitter',
		'ds_external_bubble_spitter', 'ds_external_retch_spitter',
		'ds_external_wheeze_exploder', 'ds_external_pant_exploder',
		'ds_external_rasp_exploder', 'ds_external_huff_exploder',
		'ds_external_whimper_screamer', 'ds_external_sob_screamer',
		'ds_external_wail_screamer', 'ds_external_keen_screamer',
		'ds_external_scream_screamer', 'ds_external_howl_screamer',
		-- morts et deplacements
		'ds_external_death_normal', 'ds_external_scream_normal',
		'ds_external_death_sprinter', 'ds_external_death_tank',
		'ds_external_run_sprinter', 'ds_external_step_tank',
	}
	for _, name in ipairs(expected) do
		T.assertTrue(captured[name] ~= nil, name .. ' non enregistre')
	end
	-- Les voix sont toutes presentes dans ces listes (cles + membres).
	T.assertEqual(#audio.voiceVariants.ds_external_moan_normal, 5)
	T.assertEqual(#audio.voiceVariants.ds_external_growl_sprinter, 5)
	T.assertEqual(#audio.voiceVariants.ds_external_moan_tank, 5)
	T.assertEqual(#audio.voiceVariants.ds_external_gargle_spitter, 4)
	T.assertEqual(#audio.voiceVariants.ds_external_wheeze_exploder, 4)
	T.assertEqual(#audio.voiceVariants.ds_external_whimper_screamer, 4)
	T.assertEqual(#audio.voiceVariants.ds_screamer_scream, 2)
	-- Jouées par leur nom, sans variante : râle, mèche et éclatement de l'explosif.
	for _, name in ipairs({ 'ds_external_death_exploder', 'ds_exploder_fuse',
		'ds_exploder_shot',
		'ds_exploder_burst', 'ds_external_death_screamer', 'ds_screamer_inhale',
		'ds_screamer_scream' }) do
		T.assertTrue(captured[name] ~= nil, name .. ' non enregistre')
	end
	-- Une voix, une espece : aucun fichier de grognement n'est partage.
	local owner = {}
	for _, key in ipairs({ 'ds_external_moan_normal', 'ds_external_growl_sprinter',
		'ds_external_moan_tank', 'ds_external_gargle_spitter',
		'ds_external_wheeze_exploder', 'ds_external_whimper_screamer' }) do
		for _, member in ipairs(audio.voiceVariants[key]) do
			local path = captured[member].sound[1]
			T.assertEqual(owner[path], nil, path .. ' partage')
			owner[path] = key
		end
	end
	local inVariants = {}
	for base, list in pairs(audio.voiceVariants) do
		inVariants[base] = true
		for _, member in ipairs(list) do
			inVariants[member] = true
		end
	end
	for _, name in ipairs(expected) do
		T.assertTrue(inVariants[name] == true, name .. ' absente de voiceVariants')
	end
	_G.cache = nil
	audio.setModDirectory(nil)
end)

T.test('voiceVariants : chaque membre est enregistre et porte un chemin', function()
	resetAudio()
	audio.setModDirectory('mock-mod-dir')
	local captured = {}
	mockRegister(captured)
	mockSoundTypes()
	_G.cache = { cachedSounds = {}, processSourceLoadCache = function() end }
	audio.registerAll()
	for base, list in pairs(audio.voiceVariants) do
		for _, member in ipairs(list) do
			T.assertTrue(captured[member] ~= nil,
				'variante ' .. member .. ' (de ' .. base .. ') non enregistree')
			T.assertTrue(audio.paths[member] ~= nil,
				'variante ' .. member .. ' sans chemin resolu')
			T.assertTrue(type(captured[member].sound) == 'table'
				and captured[member].sound[1] == audio.paths[member],
				'chemin incoherent pour ' .. member)
		end
	end
	-- Les listes de mort/deplacement existent et ne contiennent QUE des voix
	-- externes : sans variante chargee, pickVariant rend le nom demande
	-- (repli synthese), jamais une variante de la liste.
	T.assertEqual(#audio.voiceVariants.ds_death_normal, 2)
	T.assertEqual(#audio.voiceVariants.ds_death_sprinter, 1)
	T.assertEqual(#audio.voiceVariants.ds_death_tank, 1)
	T.assertEqual(#audio.voiceVariants.ds_run_sprinter, 1)
	T.assertEqual(#audio.voiceVariants.ds_step_tank, 1)
	_G.cache = nil
	audio.setModDirectory(nil)
end)

T.test('definitions zombie : portee par categorie et pitchVariance (champs prouvés)', function()
	resetAudio()
	audio.setModDirectory('mock-mod-dir')
	local captured = {}
	mockRegister(captured)
	mockSoundTypes()
	_G.cache = { cachedSounds = {}, processSourceLoadCache = function() end }
	audio.registerAll()
	-- Le moteur mesure depuis la caméra (soundchannel.lua:77/96) : il reste à
	-- plein volume dans toute la portée ; le mod baisse selon la distance au
	-- joueur. pitchVariance tire par math.randomf (soundmanager.lua:301).
	local range = require('scripts/config').audio.voiceRange
	for name, reach in pairs({
		ds_external_moan_normal = range.normal, ds_growl_normal = range.normal,
		ds_external_yap_sprinter = range.sprinter, ds_external_roar_tank = range.tank,
		ds_death_tank = range.tank, ds_external_gargle_spitter = range.spitter,
		ds_external_wheeze_exploder = range.exploder, ds_external_step_tank = range.step,
		ds_external_sob_screamer = range.screamer,
	}) do
		T.assertEqual(audio.spatial[name].reach, reach, name)
		T.assertEqual(captured[name].maxDistance, reach, name)
		T.assertTrue(captured[name].fadeDistance >= reach + 1000, name)
	end
	local normal = captured.ds_external_moan_normal
	T.assertTrue(type(normal.pitchVariance) == 'table'
		and normal.pitchVariance[1] < normal.pitchVariance[2],
		'pitchVariance normal absente ou invalide')
	_G.cache = nil
	audio.setModDirectory(nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
