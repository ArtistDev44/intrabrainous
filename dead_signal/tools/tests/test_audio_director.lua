-- Verifie les signatures audio reelles observees dans les dumps LuaJIT et
-- le cycle de vie de la couche Tank (conteneur + stopSound).
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local audio = require('scripts/audio_director')
local config = require('scripts/config')

_G.print = function() end

local function resetTank()
	audio.tankLayerPlaying = false
	audio.tankLayerContainer = nil
end

T.test('play positionnel : playWorld recoit name, parent=nil, x, y', function()
	local call = nil
	local container = { id = 'world' }
	_G.sound = {
		playWorld = function(self, ...)
			call = { n = select('#', ...), ... }
			return container, true
		end,
	}
	local ok, returned, playing = audio.play('ds_growl_normal', 120, 240)
	T.assertTrue(ok)
	T.assertEqual(returned, container)
	T.assertEqual(playing, true)
	T.assertTrue(call ~= nil, 'playWorld non appele')
	T.assertEqual(call.n, 5, 'nombre d arguments apres self (le dernier est le volume)')
	T.assertEqual(call[1], 'ds_growl_normal')
	T.assertEqual(call[2], nil, 'parent doit etre nil')
	T.assertEqual(call[3], 120)
	T.assertEqual(call[4], 240)
end)

T.test('play non positionnel : sound:play recoit uniquement le nom', function()
	local call = nil
	_G.sound = {
		play = function(self, ...)
			call = { n = select('#', ...), ... }
			return { id = 'flat' }, true
		end,
		playWorld = function() T.fail('playWorld ne doit pas etre appele') end,
	}
	local ok = audio.play('ds_low_ammo')
	T.assertTrue(ok)
	T.assertEqual(call.n, 1)
	T.assertEqual(call[1], 'ds_low_ammo')
end)

T.test('couche Tank : un seul demarrage puis stopSound sur le meme conteneur', function()
	resetTank()
	local container = { id = 'tank-loop' }
	local playCount = 0
	local stopped = nil
	_G.sound = {
		play = function(self, name)
			playCount = playCount + 1
			T.assertEqual(name, 'ds_ambience_tank')
			return container, true
		end,
		manager = {
			stopSound = function(self, value)
				stopped = value
			end,
		},
	}
	T.assertTrue(audio.setTankLayer(true))
	T.assertTrue(audio.setTankLayer(true), 'second etat identique')
	T.assertEqual(playCount, 1, 'double demarrage detecte')
	T.assertEqual(audio.tankLayerContainer, container)
	T.assertTrue(audio.tankLayerPlaying)
	T.assertTrue(audio.setTankLayer(false))
	T.assertEqual(stopped, container)
	T.assertFalse(audio.tankLayerPlaying)
	T.assertEqual(audio.tankLayerContainer, nil)
	T.assertTrue(audio.setTankLayer(false), 'arret deja effectue')
end)

T.test('couche Tank : echec de lecture sans etat actif residuel', function()
	resetTank()
	_G.sound = {
		play = function() return nil, false end,
		manager = { stopSound = function() T.fail('aucun conteneur a arreter') end },
	}
	T.assertFalse(audio.setTankLayer(true))
	T.assertFalse(audio.tankLayerPlaying)
	T.assertEqual(audio.tankLayerContainer, nil)

	_G.sound.play = function() error('son inconnu') end
	T.assertFalse(audio.setTankLayer(true))
	T.assertFalse(audio.tankLayerPlaying)
end)

T.test('enregistrement Tank : volume audible et boucle non spatialisee', function()
	resetTank()
	audio.registered = {}
	audio.failed = {}
	local defs = {}
	_G.register = {
		newSoundData = function(def, priority)
			defs[def.name] = def
		end,
	}
	_G.sound = {
		VOLUME_TYPES = { EFFECTS = 'effects', AMBIENT = 'ambient', MUSIC = 'music' },
	}
	audio.registerAll()
	local tank = defs.ds_ambience_tank
	T.assertTrue(tank ~= nil, 'ds_ambience_tank non enregistre')
	T.assertEqual(tank.volume, config.audio.tankLayerVolume)
	T.assertEqual(tank.volume, 0, 'le tank approche sans bruit')
	T.assertEqual(tank.looping, true)
	T.assertEqual(tank.noSpatial, true)
	T.assertEqual(tank.volumeType, 'music')
end)

T.test('couche Tank : echec de stopSound conserve le conteneur pour retry', function()
	resetTank()
	local container = { id = 'tank-retry' }
	local playCount = 0
	local stopCount = 0
	_G.sound = {
		play = function()
			playCount = playCount + 1
			return container, true
		end,
		manager = {
			stopSound = function(self, value)
				stopCount = stopCount + 1
				T.assertEqual(value, container)
				if stopCount == 1 then error('mock stop failed') end
			end,
		},
	}
	T.assertTrue(audio.setTankLayer(true))
	T.assertFalse(audio.setTankLayer(false))
	T.assertEqual(audio.tankLayerContainer, container,
		'le conteneur ne doit pas etre perdu apres un echec')
	T.assertTrue(audio.tankLayerPlaying)
	-- Reactive puis redemande l'arret : aucune seconde lecture ne doit être
	-- creee pendant que l'ancienne boucle est encore suivie.
	T.assertTrue(audio.setTankLayer(true))
	T.assertEqual(playCount, 1)
	T.assertTrue(audio.setTankLayer(false))
	T.assertEqual(stopCount, 2)
	T.assertEqual(audio.tankLayerContainer, nil)
	T.assertFalse(audio.tankLayerPlaying)
end)

T.test('activation differee : les effets recoivent le dossier capture au boot', function()
	audio.registered = {}
	audio.failed = {}
	audio.setModDirectory('mock-mod-dir')
	local defs = {}
	_G.register = { newSoundData = function(def) defs[def.name] = def end }
	_G.sound = { VOLUME_TYPES = { EFFECTS = 'effects', AMBIENT = 'ambient', MUSIC = 'music' } }
	audio.registerAll()
	T.assertEqual(defs.ds_growl_normal.sound[1],
		'mock-mod-dir/sounds/zombies/ds_growl_normal.ogg')
	T.assertEqual(defs.ds_ambience_tank.sound[1],
		'mock-mod-dir/music/ds_ambience_tank.ogg')
	audio.setModDirectory(nil)
end)

T.test('playlist differee : chemins racine jeu, jamais de modDir absolu S:/', function()
	audio.setModDirectory('S:/steamapps/common/Intravenous 2/mods/dead_signal/files/')
	local playlist = nil
	local PT = {
		CALM = 'calm', SUSPICION = 'suspicion', ALERT = 'alert',
		ALERT_SUSTAIN = 'alert_sustain', COMBAT = 'combat',
	}
	_G.musicPlayback = {
		PLAYLIST_TYPE = PT,
		registerPlaylist = function(self, def) if def.name == 'ds_ambience' then playlist = def end end,
	}
	T.assertTrue(audio.registerPlaylist())
	T.assertTrue(playlist ~= nil)
	T.assertEqual(playlist.modDir, nil)
	-- muette quel que soit l'état d'alerte : la musique vient de scripts/zombie_music.lua
	for _, state in pairs(PT) do
		T.assertEqual(playlist.contents[state][1], 'mods/dead_signal/files/music/ds_silence.ogg')
	end
	T.assertFalse(playlist.contents[PT.CALM][1]:match('^%a:') ~= nil)
	audio.setModDirectory(nil)
	_G.musicPlayback = nil
end)

T.test('couche Tank refusee si la boucle n est pas chargee (garde soundObj)', function()
	resetTank()
	-- Le conteneur d'une boucle enregistree en asynchrone garde soundObj = nil
	-- tant que le drain n'a pas livre la source : sound.manager:play planterait
	-- dans soundmanager.lua:186. play() doit refuser avant d'appeler le moteur.
	audio.paths = { ds_ambience_tank = 'mods/x/music/ds_ambience_tank.ogg' }
	_G.cache = { cachedSounds = {} }
	local engineCalls = 0
	_G.sound = {
		play = function() engineCalls = engineCalls + 1 return { id = 'tank' }, true end,
		manager = { stopSound = function() end },
	}
	T.assertFalse(audio.setTankLayer(true))
	T.assertEqual(engineCalls, 0, 'aucun appel moteur tant que la source n est pas chargee')
	T.assertFalse(audio.tankLayerPlaying)
	T.assertEqual(audio.tankLayerContainer, nil)
	-- Apres livraison par le drain, la meme demande demarre normalement.
	_G.cache.cachedSounds['mods/x/music/ds_ambience_tank.ogg'] = { fake = true }
	T.assertTrue(audio.setTankLayer(true))
	T.assertEqual(engineCalls, 1)
	T.assertTrue(audio.tankLayerPlaying)
	T.assertTrue(audio.setTankLayer(false))
	_G.cache = nil
	_G.sound = nil
	audio.paths = {}
end)

T.test('play positionnel avec parent : playWorld recoit name, parent, x, y (suivi acteur)', function()
	local call = nil
	local parent = { id = 'zombie-1' }
	_G.cache = nil -- sans API cache, isLoaded laisse passer
	_G.sound = {
		playWorld = function(self, ...)
			call = { n = select('#', ...), ... }
			return { id = 'world' }, true
		end,
	}
	local ok, container, playing = audio.play('ds_growl_normal', 120, 240, parent)
	T.assertTrue(ok)
	T.assertEqual(playing, true)
	T.assertTrue(call ~= nil, 'playWorld non appele')
	T.assertEqual(call.n, 5)
	T.assertEqual(call[1], 'ds_growl_normal')
	T.assertEqual(call[2], parent, 'le parent doit etre transmis (suivi du zombie)')
	T.assertEqual(call[3], 120)
	T.assertEqual(call[4], 240)
	_G.sound = nil
end)

T.test('play avec parent seul (x,y nil) : playWorld resout la position par le parent', function()
	local call = nil
	local parent = { id = 'zombie-2' }
	_G.cache = nil
	_G.sound = {
		playWorld = function(self, ...)
			call = { n = select('#', ...), ... }
			return { id = 'world' }, true
		end,
	}
	local ok = audio.play('ds_growl_normal', nil, nil, parent)
	T.assertTrue(ok)
	T.assertEqual(call.n, 5)
	T.assertEqual(call[2], parent)
	T.assertEqual(call[3], nil)
	T.assertEqual(call[4], nil)
	_G.sound = nil
end)

T.test('playAt lit getCenter et transmet l acteur en parent (spatialisation qui suit)', function()
	local call = nil
	local actor = {
		getCenter = function(self) return 33, 44 end,
		isValid = function(self) return true end,
	}
	_G.cache = nil
	_G.sound = {
		playWorld = function(self, ...)
			call = { n = select('#', ...), ... }
			return { id = 'world' }, true
		end,
	}
	local ok = audio.playAt('ds_external_moan_normal', actor)
	T.assertTrue(ok)
	T.assertEqual(call.n, 5)
	T.assertEqual(call[2], actor, 'playAt doit passer l acteur en parent')
	T.assertEqual(call[3], 33)
	T.assertEqual(call[4], 44)
	-- pickVariant tire parmi les quatre voix normales (toutes "chargees" sans
	-- API cache) : le nom joue doit etre l'un des membres de la liste.
	local valid = {
		ds_external_moan_normal = true, ds_external_groan_normal = true,
		ds_external_snarl_normal = true, ds_external_growl_normal = true,
		ds_external_rattle_normal = true,
	}
	T.assertTrue(valid[call[1]] == true, 'variante inattendue : ' .. tostring(call[1]))
	_G.sound = nil
end)

T.test('playAt sans getCenter : repli sur playWorld parent seul', function()
	local call = nil
	local actor = { isValid = function() return true end }
	_G.cache = nil
	_G.sound = {
		playWorld = function(self, ...)
			call = { n = select('#', ...), ... }
			return { id = 'world' }, true
		end,
	}
	local ok = audio.playAt('ds_growl_normal', actor)
	T.assertTrue(ok)
	T.assertEqual(call[2], actor)
	T.assertEqual(call[3], nil)
	_G.sound = nil
end)

T.test('playAt sans acteur : lecture non positionnelle sound:play', function()
	local call = nil
	_G.cache = nil
	_G.sound = {
		play = function(self, ...)
			call = { n = select('#', ...), ... }
			return { id = 'flat' }, true
		end,
		playWorld = function() T.fail('playWorld ne doit pas etre appele sans position ni parent') end,
	}
	local ok = audio.playAt('ds_growl_normal', nil)
	T.assertTrue(ok)
	T.assertEqual(call.n, 1)
	T.assertEqual(call[1], 'ds_growl_normal')
	_G.sound = nil
end)

T.test('repli mort : sans variante externe chargee, le synthetique du nom est joue', function()
	audio.paths = {
		ds_death_normal = 'mods/x/sounds/zombies/ds_death_normal.ogg',
		ds_external_death_normal = 'mods/x/sounds/zombies/ds_external_death_normal.ogg',
		ds_external_scream_normal = 'mods/x/sounds/zombies/ds_external_scream_normal.ogg',
	}
	-- Rien de charge : pickVariant doit rendre le nom demande (repli synthese).
	_G.cache = { cachedSounds = {} }
	T.assertEqual(audio.pickVariant('ds_death_normal'), 'ds_death_normal')
	-- Seul le synthetique est livre par le drain : play() doit le jouer.
	_G.cache.cachedSounds['mods/x/sounds/zombies/ds_death_normal.ogg'] = { fake = true }
	local played = nil
	_G.sound = {
		playWorld = function(self, ...)
			played = { n = select('#', ...), ... }
			return { id = 'w' }, true
		end,
	}
	local ok = audio.play('ds_death_normal', 7, 8)
	T.assertTrue(ok)
	T.assertEqual(played[1], 'ds_death_normal')
	-- Variantes externes livrees : play() tire desormais parmi elles, jamais
	-- le synthetique (qui n'est pas membre de la liste).
	_G.cache.cachedSounds['mods/x/sounds/zombies/ds_external_death_normal.ogg'] = { fake = true }
	_G.cache.cachedSounds['mods/x/sounds/zombies/ds_external_scream_normal.ogg'] = { fake = true }
	local seen = {}
	for _ = 1, 40 do
		audio.play('ds_death_normal', 7, 8)
		seen[played[1]] = true
	end
	T.assertTrue(seen.ds_external_death_normal and seen.ds_external_scream_normal,
		'les deux cris de mort externes doivent etre tires au sort')
	T.assertFalse(seen.ds_death_normal == true,
		'le synthetique ne doit plus etre tire quand les externes sont charges')
	_G.cache = nil
	_G.sound = nil
	audio.paths = {}
end)

-- Moteur imité, avec les retours réels : playWorld rend (conteneur, effet de la
-- salle, filtre) ; l'état de lecture n'est connu que du conteneur.
local function withEngine(fn)
	local old = { sound = _G.sound, camera = _G.camera, cache = _G.cache, world = _G.world,
		register = _G.register, getPlayerActor = _G.getPlayerActor, pick = audio.pickVariant }
	local env = { ear = { 0, 0 }, wall = false, played = {}, stopped = {}, defs = {} }
	_G.cache = nil
	_G.register = { newSoundData = function(def) env.defs[def.name] = def end }
	_G.camera = {
		getCenter = function() return 5000, 5000 end,
		getSoundOrigin = function() return env.ear[1], env.ear[2] end,
	}
	_G.world = { BITMASK_WORLD = 3 }
	_G.getPlayerActor = function()
		return { getVirtualHeight = function() return 190 end,
			runGenericRaycastNoObject = function(_, _, _, _, _, height, angle, mask)
				T.assertEqual(height, 190) T.assertEqual(angle, 0) T.assertEqual(mask, 3)
				return { fixture = env.wall and {} or nil }
			end }
	end
	_G.sound = {
		playWorld = function(_, name, parent, x, y, volume)
			local c = { name = name, parent = parent, x = x, y = y, mult = volume, processing = true }
			function c:getActive() return self.processing end
			function c:setVolumeMult(v) self.mult = v end
			function c:setPositionData(p, px, py) self.parent, self.x, self.y = p, px, py end
			function c:getLastFilter() return env.room end
			function c:setFilter(f) self.filter = f end
			env.played[#env.played + 1] = c
			return c, nil, env.room
		end,
		manager = { stopSound = function(_, c)
			c.processing = false
			env.stopped[#env.stopped + 1] = c
		end },
	}
	audio.pickVariant = function(name) return name end
	local ok, err = pcall(function()
		audio.registerAll()
		fn(env)
	end)
	_G.sound, _G.camera, _G.cache, _G.world = old.sound, old.camera, old.cache, old.world
	_G.register, _G.getPlayerActor = old.register, old.getPlayerActor
	audio.pickVariant, audio.active, audio.spatial = old.pick, {}, {}
	audio.paths, audio.updateFailed = {}, nil
	if not ok then error(err, 0) end
end

local function zombieAt(x, y)
	local a = { x = x, y = y or 0 }
	function a:getCenter() return self.x, self.y end
	function a:isValid() return not self.gone end
	return a
end

local function run(seconds, zombies)
	for _ = 1, math.floor(seconds * 60 + 0.5) do audio.update(1 / 60, zombies) end
end

T.test('volume : maximal au contact, nul à la portée, sans marche', function()
	local near, reach = config.audio.voiceNear, config.audio.voiceRange.normal
	T.assertEqual(audio.gainAt(0, near, reach), 1)
	T.assertEqual(audio.gainAt(near, near, reach), 1)
	T.assertEqual(audio.gainAt(reach, near, reach), 0)
	local last = 1
	for d = near, reach + 50 do
		local g = audio.gainAt(d, near, reach)
		T.assertTrue(g <= last and last - g < 0.01, 'marche à ' .. d .. ' px')
		last = g
	end
	-- Sur la largeur de l'écran, l'écart doit s'entendre : 6 dB au moins.
	T.assertTrue(audio.gainAt(320, near, reach) < 0.5)
	T.assertTrue(audio.gainAt(320, near, reach) > 0.2, 'encore audible au bord de l écran')
end)

T.test('chaque son de zombie suit la règle, pour les cinq classes', function()
	withEngine(function(env)
		local cfg = config.audio
		local count = 0
		for name, def in pairs(env.defs) do
			local file = type(def.sound) == 'table' and def.sound[1] or def.sound
			if file:find('zombies/', 1, true) then
				count = count + 1
				local spec = audio.spatial[name]
				T.assertTrue(spec ~= nil, name .. ' sans réglage de distance')
				-- Le moteur mesure depuis la caméra : il ne doit rien retirer de plus.
				T.assertTrue(def.fadeDistance >= spec.reach + 1000, name)
				if not spec.alert then T.assertEqual(spec.level, cfg.voiceVolume, name) end
			end
		end
		T.assertTrue(count > 40, 'sons de zombies : ' .. count)
		T.assertEqual(audio.spatial.ds_wave_start, nil)
		for class, reach in pairs(cfg.voiceRange) do
			local found = false
			for _, spec in pairs(audio.spatial) do found = found or spec.reach == reach end
			T.assertTrue(found, 'aucun son pour ' .. class)
		end
	end)
end)

T.test('le volume suit le zombie et le joueur, pas la caméra', function()
	withEngine(function(env)
		local z = zombieAt(400)
		audio.playAt('ds_external_moan_normal', z)
		local c = env.played[1]
		local far = audio.gainAt(400, config.audio.voiceNear, config.audio.voiceRange.normal)
		T.assertNear(c.mult, far * config.audio.voiceVolume, 1e-9, 'juste dès la première image')
		T.assertEqual(c.parent, z, 'la direction reste celle du moteur')
		z.x = 100
		run(1)
		local closer = c.mult
		T.assertTrue(closer > 1.8 * far * config.audio.voiceVolume, 'le zombie approche')
		env.ear[1] = 90
		run(1)
		T.assertNear(c.mult, config.audio.voiceVolume, 1e-3, 'le joueur va au contact')
		local before = c.mult
		audio.update(0, {})
		T.assertEqual(c.mult, before, 'pause')
		z.x = 2000
		run(1)
		T.assertTrue(c.mult < 1e-3, 'hors de portée : silence')
	end)
end)

T.test('derrière un mur : moins fort et étouffé, puis clair, sans saut', function()
	withEngine(function(env)
		env.wall = true
		audio.playAt('ds_external_moan_normal', zombieAt(20))
		local c, cfg = env.played[1], config.audio
		T.assertNear(c.mult, cfg.voiceVolume * cfg.wall.volume, 1e-9)
		T.assertEqual(c.filter.type, 'lowpass')
		T.assertNear(c.filter.highgain, cfg.wall.treble, 0.051)
		env.wall = false
		local last = c.mult
		for _ = 1, 60 do
			audio.update(1 / 60, {})
			T.assertTrue(math.abs(c.mult - last) < 0.05)
			last = c.mult
		end
		T.assertNear(c.mult, cfg.voiceVolume, 1e-3)
		T.assertEqual(c.filter.highgain, 1)
		-- Sans rayon disponible, jamais étouffé par erreur.
		_G.getPlayerActor = function() return {} end
		audio.playAt('ds_external_moan_normal', zombieAt(20))
		T.assertEqual(env.played[2].filter, nil)
		-- Le filtre de la salle, posé par le jeu, reste un maximum.
		env.room = { highgain = 0.4 }
		audio.playAt('ds_external_growl_tank', zombieAt(20))
		T.assertNear(env.played[3].filter and env.played[3].filter.highgain or 0.4, 0.4, 1e-9)
	end)
end)

T.test('meute : quatre grognements au plus, les plus proches, volume total borné', function()
	withEngine(function(env)
		local cfg = config.audio
		local far = zombieAt(500)
		audio.playAt('ds_external_moan_normal', far)
		for i = 1, cfg.maxVoices - 1 do audio.playAt('ds_external_moan_normal', zombieAt(i)) end
		T.assertEqual(#env.played, cfg.maxVoices)
		local _, _, _, refused = audio.playAt('ds_external_moan_normal', zombieAt(600))
		T.assertEqual(refused, 'busy', 'plus loin que tous les autres : il attend')
		T.assertEqual(#env.played, cfg.maxVoices)
		audio.playAt('ds_external_moan_normal', zombieAt(5))
		T.assertEqual(#env.played, cfg.maxVoices + 1, 'le plus proche passe')
		run(0.5)
		T.assertEqual(#env.stopped, 1)
		T.assertEqual(env.stopped[1].parent, far, 'le plus lointain lui laisse la place')
		local power = 0
		for _, v in ipairs(audio.active) do power = power + v.container.mult ^ 2 end
		T.assertNear(math.sqrt(power), cfg.voiceTotal * cfg.voiceVolume, 0.01)
		-- Un cri de mort passe toujours, sans dépasser le total.
		audio.playAt('ds_death_normal', zombieAt(10))
		T.assertEqual(#env.played, cfg.maxVoices + 2)
	end)
end)

T.test('mèche et explosion : plein volume dans toute la zone de danger', function()
	withEngine(function(env)
		for i = 1, 4 do audio.playAt('ds_external_moan_normal', zombieAt(i)) end
		audio.playAt('ds_exploder_fuse', zombieAt(config.exploder.radius))
		audio.play('ds_exploder_burst', config.exploder.radius, 0)
		run(0.5)
		T.assertNear(env.played[5].mult, config.audio.alert.volume, 1e-9)
		T.assertNear(env.played[6].mult, config.audio.alert.volume, 1e-9)
		T.assertEqual(env.played[6].parent, nil)
		T.assertTrue(config.audio.alert.fuse.near > config.exploder.radius)
	end)
end)

T.test('hurleur : cri plus fort qu un grognement, moins que l explosif ; coupé avec lui', function()
	withEngine(function(env)
		local z, other = zombieAt(150), zombieAt(160)
		audio.playAt('ds_screamer_inhale', z)
		audio.playAt('ds_screamer_scream', z)
		audio.playAt('ds_screamer_scream', other)
		run(0.5)
		local alert = config.audio.alert
		T.assertNear(env.played[1].mult, alert.inhale.volume, 1e-9)
		T.assertNear(env.played[2].mult, alert.scream.volume, 1e-9)
		T.assertTrue(alert.scream.volume > config.audio.voiceVolume and alert.scream.volume < alert.volume)
		audio.hush(z, 'scream')
		run(0.5)
		T.assertEqual(#env.stopped, 1)
		T.assertEqual(env.stopped[1], env.played[2], 'ni son inspiration, ni le cri de l autre')
		audio.hush(z, 'fuse')
		run(0.5)
		T.assertEqual(#env.stopped, 1)
	end)
end)

T.test('zombie retiré du monde : son figé sur place, conteneur réutilisé oublié', function()
	withEngine(function(env)
		local z = zombieAt(-200)
		audio.playAt('ds_death_normal', z)
		z.x = -230
		audio.update(1 / 60, {})
		z.gone = true
		audio.update(1 / 60, {})
		local c = env.played[1]
		T.assertEqual(c.parent, nil)
		T.assertEqual(c.x, -230)
		c.processing = false
		audio.update(1 / 60, {})
		T.assertEqual(#audio.active, 0)
	end)
end)

T.test('couche Tank : muette au départ, plus forte quand le Tank approche', function()
	withEngine(function()
		resetTank()
		local mult = nil
		_G.sound.play = function()
			return { setVolumeMult = function(_, v) mult = v end }, true
		end
		T.assertTrue(audio.setTankLayer(true))
		T.assertEqual(mult, 0)
		local tank = { category = 'tank', actor = zombieAt(900) }
		run(3, { tank, { category = 'normal', actor = zombieAt(0) } })
		local far = mult
		T.assertTrue(far > 0 and far < 0.3, 'loin : ' .. far)
		tank.actor.x = 30
		run(4, { tank })
		T.assertNear(mult, 1, 0.01)
		resetTank()
	end)
end)

T.test('suivi en panne : une ligne au journal, aucune erreur pour le jeu', function()
	withEngine(function(env)
		audio.playAt('ds_external_moan_normal', zombieAt(50))
		env.played[1].setVolumeMult = function() error('moteur') end
		audio.update(1 / 60, {})
		T.assertTrue(audio.updateFailed)
		T.assertEqual(#audio.active, 0)
	end)
end)

T.test('égouts : le morceau du jeu est référencé chez le joueur ; absent, rien ne le demande', function()
	local oldLove, oldPlayback, oldGame = _G.love, _G.musicPlayback, _G.game
	local lists
	local function register(present)
		lists = {}
		-- ce qu'un mod voit vraiment : love.filesystem réduit à isFile, et la table game
		_G.love = { filesystem = { isFile = function() return false end } }
		_G.game = { getMapExists = function(p) return present and p == audio.SEWER_TRACK end }
		_G.musicPlayback = { PLAYLIST_TYPE = { CALM = 1, SUSPICION = 2, ALERT = 3, ALERT_SUSTAIN = 4, COMBAT = 5 },
			registerPlaylist = function(_, def) lists[def.name] = def end }
		T.assertTrue(audio.registerPlaylist())
	end
	register(true)
	T.assertEqual(lists.ds_sewers.contents[5][1], 'music/gameplay/iv2/13_side_s4.ogg')
	register(false)
	T.assertTrue(lists.ds_sewers == nil)
	T.assertTrue(lists.ds_silence ~= nil and lists.ds_ambience ~= nil)
	_G.game = nil
	_G.love = { filesystem = { isFile = function(p) return p == audio.SEWER_TRACK end } }
	T.assertTrue(audio.gameFileExists(audio.SEWER_TRACK), 'sans la fonction du jeu : isFile')
	_G.love = nil
	T.assertFalse(audio.gameFileExists(audio.SEWER_TRACK), 'sans moteur : absent')
	T.assertEqual((audio.SEWER_LOOP:gsub('//', '/')), audio.SEWER_TRACK, 'le même fichier')
	T.assertTrue(audio.SEWER_LOOP ~= audio.SEWER_TRACK, 'sous un autre nom que celui du jeu')
	_G.love, _G.musicPlayback, _G.game = oldLove, oldPlayback, oldGame
end)

T.run()
