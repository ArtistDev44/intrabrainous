-- Le retour d'ANTIDOTE par les égouts (scripts/sewer_story.lua) : injection, musique, vue dans le
-- noir, reprise, pannes ; et l'escalier fermé avant la scène du centre de sécurité (floors.lua).
-- Le geste du jeu (player_using_inhaler) et la musique ne se vérifient qu'en jeu.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
local env = {}
package.loaded['scripts/darkness'] = { setClarity = function(v) env.clarity = v end }
package.loaded['scripts/config'] = { hud = { overlay = { reducedMotion = false } } }
package.loaded['scripts/rage_view'] = {
	update = function(_, level) env.level = level end,
	shake = function() env.shakes = env.shakes + 1 end,
	stop = function() env.level, env.stops = 0, env.stops + 1 end,
}
package.loaded['scripts/audio_director'] = { play = function(name)
	env.loops[#env.loops + 1] = name
	if env.noLoop then return false, nil, false end
	env.container = { active = true, getActive = function(c) return c.active end,
		setVolumeMult = function(c, v) c.mult = v end,
		setFilter = function(c, f) c.filter = f end }
	return true, env.container, true
end }
-- un seul niveau : les egouts, sous y = 4000
package.loaded['scripts/floors'] = { of = function(_, y) if y >= 4000 then return 5 end return nil end }
package.loaded['scripts/antidote_data'] = { floors = { links = { { key = 'ds_egouts', x = 0, y = 4700 } } } }
package.loaded['scripts/sewer_march'] = {
	update = function() env.marched = (env.marched or 0) + 1 end,
	armed = function() return env.armed == true end,
}
package.loaded['scripts/global_mode'] = { applyAmbiance = function(name) env.playlists[#env.playlists + 1] = name or 'partie' end }
package.loaded['scripts/sewer_mood'] = { music = function() return env.rise or 1, env.open or 1 end,
	update = function() end, stop = function() env.moodStops = (env.moodStops or 0) + 1 end }
local sewer_story = require('scripts/sewer_story')

local function newRun(played)
	env = { played = played or {}, said = {}, loops = {}, playlists = {}, clarity = 0, y = 0, level = 0, shakes = 0, stops = 0 }
	local sloMo = setmetatable({ charges = 0 }, { __index = { useCharge = function(self) self.charges = self.charges - 1 end } })
	local player = { state = { id = 'player_main_state' }, sloMo = sloMo }
	function player:getCenter() return 0, env.y end
	function player:getStateObject(id)
		if env.noGesture then error('etat absent') end
		env.inhaler = env.inhaler or { id = id, STATES = { DEPLOY = 1, USE = 2, FINISH = 3, FINISH_LAST = 4 },
			setupInhaleTime = function() env.inhaled = true end }
		return env.inhaler
	end
	function player:setState(state) self.state = state end
	function player:isDead() return env.dead == true end
	player.body = { setLinearVelocity = function() env.held = true end }
	env.player, env.owner = player, { currentMapID = 'antidote' }
	_G.getPlayerActor = function() return player end
	_G.cutscene = { state = { getCutscene = function() return env.scene end },
		hasPlayedCutsceneID = function(_, id) return env.played[id] end,
		addPlayedCutsceneID = function(_, id) env.played[id] = true end }
	_G.dialogueHandler = { getDialoguePlayed = function(_, id) return env.said[id] end,
		isMobileDialogueActive = function() return env.talking == true end,
		addMobileDialogue = function(_, id)
			if env.mute then return false end
			env.said[id], env.talking, env.added = true, true, (env.added or 0) + 1
			return true
		end }
	_G.playerActor = { walkSpeed = 1, throwSpeed = 1 }
	-- le lieu : env.roof (sous un toit), env.walls (rayons qui touchent un mur)
	_G.world = { BITMASK_WORLD = 1 }
	_G.game = { worldObject = { getFloorTileGrid = function() return {
		tiles = setmetatable({}, { __index = function() return { roofObstructed = env.roof == true } end }),
		worldToGrid = function() return 1, 1 end, getTileIndex = function() return 1 end } end } }
	local rays = 0
	function player:runGenericRaycastNoObject()
		rays = rays % 8 + 1
		return { fixture = rays <= (env.walls or 0) and true or nil }
	end
	sloMo.maxCharge = 100
	function sloMo:enable() self.active, env.slowmos = true, (env.slowmos or 0) + 1; player.sloMoAmount = 40 end
	function sloMo:disable() self.active = false end
	player.sloMoAmount = 7
	_G.sound = { play = function(_, name) env.sound = name end, musicVolume = 1,
		manager = { stopSound = function(_, c) env.stopped = c end } }
	_G._T = function(_, fallback) return fallback end
end

local function run(seconds)
	for _ = 1, math.floor(seconds * 10 + 0.5) do sewer_story.update(env.owner, 0.1) end
end

T.test('rien avant la scène du centre de sécurité, hors des égouts', function()
	newRun({ ds_antidote = true })
	run(60)
	T.assertFalse(env.inhaled)
	T.assertEqual(env.clarity, 0)
	T.assertEqual(#env.playlists, 0)
	T.assertEqual(#env.loops, 0)
	T.assertTrue(env.marched > 0)
end)

T.test('dans la scène : rien avant l\'arme ; l\'arme prise, le son, la musique et l\'effet, sans geste ni abri', function()
	newRun({ ds_antidote = true, ds_securite = true })
	env.scene = { configID = 'ds_securite' }
	run(20)
	T.assertEqual(#env.loops, 0)
	T.assertFalse(env.played.ds_adrenaline == true)
	env.armed = true
	run(0.1)
	T.assertEqual(env.sound, 'slomo_inhaler')
	T.assertEqual(env.loops[1], 'ds_sewers_music')
	T.assertTrue(env.played.ds_adrenaline)
	T.assertFalse(env.inhaled, 'la marche anime Sean')
	T.assertFalse(env.owner.sheltered == true, 'la horde de la cour avance encore')
	run(sewer_story.RAMP)
	T.assertEqual(env.clarity, 1)
	env.scene = nil
	run(1)
	T.assertFalse(env.inhaled, 'pas deux injections')
	T.assertEqual(#env.loops, 1)
end)

T.test('scène passée : injection avec le geste, sans dépenser de charge, puis 7 s pour voir', function()
	newRun({ ds_securite = true })
	run(0.5)
	T.assertTrue(env.inhaled)
	T.assertEqual(env.player.state.id, 'player_using_inhaler')
	T.assertEqual(env.loops[1], 'ds_sewers_music')
	T.assertEqual(env.playlists[1], 'ds_silence')
	T.assertTrue(env.played.ds_adrenaline)
	env.player.sloMo:useCharge()
	T.assertEqual(env.player.sloMo.charges, 0, 'le geste ne coûte rien')
	T.assertTrue(env.player.sloMo.active, 'le ralenti de la touche X')
	T.assertTrue(rawget(env.inhaler, 'onEntered') ~= nil, 'sans le succès du jeu')
	T.assertTrue(env.clarity > 0 and env.clarity < 0.2, 'progressif')
	T.assertTrue(env.held, 'immobile')
	T.assertTrue(rawget(env.inhaler, 'handleMovement') ~= nil)
	T.assertTrue(env.inhaler.STATE_DURATIONS[2] == sewer_story.DURATIONS.USE, 'geste ralenti')
	T.assertTrue(env.container.mult < 0.05, 'la musique entre en fondu')
	run(3)
	T.assertTrue(env.clarity > 0.4 and env.clarity < 0.7)
	T.assertTrue(env.container.mult > 0.1 and env.container.mult < 0.6)
	T.assertFalse(env.player.sloMo.active, 'ralenti coupé')
	T.assertEqual(env.player.sloMoAmount, 7, 'jauge rendue')
	run(4)
	T.assertEqual(env.clarity, 1)
	T.assertEqual(env.level, 1)
	T.assertEqual(env.container.mult, 1)
	T.assertTrue(env.shakes > 40)
	local shakes = env.shakes
	run(1)
	T.assertTrue(env.shakes <= shakes + 10)
	env.player.state = { id = 'player_main_state' }
	run(1)
	T.assertEqual(rawget(env.player.sloMo, 'useCharge'), nil, 'le ralenti redevient celui du jeu')
	T.assertEqual(rawget(env.inhaler, 'handleMovement'), nil)
	T.assertEqual(rawget(env.inhaler, 'finish'), nil)
	T.assertEqual(rawget(env.inhaler, 'STATE_DURATIONS'), nil)
	T.assertEqual(#env.playlists, 1)
	T.assertEqual(#env.loops, 1)
end)

T.test('à l\'abri du geste à la fin de la transition ; mort, soin, arrêt le lèvent', function()
	local function injected()
		newRun({ ds_securite = true })
		function env.player:takeDamage() env.hurt = true end
		run(0.1)
		T.assertTrue(env.owner.sheltered)
		env.player:takeDamage(10)
		T.assertEqual(env.hurt, nil)
	end
	injected()
	env.player.state = { id = 'player_main_state' }
	run(sewer_story.RAMP - 0.5)
	T.assertTrue(env.owner.sheltered)
	run(1)
	T.assertFalse(env.owner.sheltered)
	env.player:takeDamage(10)
	T.assertTrue(env.hurt)
	injected()
	env.dead = true
	run(0.1)
	T.assertFalse(env.owner.sheltered)
	injected()
	env.played.ds_soin = true
	run(0.1)
	T.assertFalse(env.owner.sheltered)
	injected()
	sewer_story.stop(env.owner)
	T.assertFalse(env.owner.sheltered)
	newRun({ ds_adrenaline = true })
	run(1)
	T.assertFalse(env.owner.sheltered == true, 'partie reprise : pas d\'abri')
end)

T.test('la musique suit le lieu, en glissant', function()
	newRun({ ds_adrenaline = true })
	run(sewer_story.RESUME_FADE + 1)
	T.assertEqual(env.container.mult, 1)
	T.assertEqual(env.container.filter, nil, 'dehors : rien d\'étouffé')
	env.roof = true
	run(0.4)
	T.assertTrue(env.container.mult > sewer_story.SPACES.inside.volume + 0.05 and env.container.mult < 1, 'sans saut')
	run(6)
	T.assertNear(env.container.mult, sewer_story.SPACES.inside.volume, 0.01)
	T.assertNear(env.container.filter.highgain, sewer_story.SPACES.inside.treble, 0.03)
	env.walls = 7
	run(6)
	T.assertNear(env.container.mult, sewer_story.SPACES.room.volume, 0.01)
	env.y = 4500
	_G.sound.musicVolume = 0.5
	run(6)
	-- le réglage de la musique est appliqué par le moteur, pas une seconde fois ici
	T.assertNear(env.container.mult, sewer_story.SPACES.sewer.volume, 0.01)
	env.y, env.roof = 0, false
	run(8)
	T.assertNear(env.container.mult, 1, 0.01)
	T.assertTrue(env.container.filter.highgain > 0.97)
end)

T.test('couché : l\'injection attend qu\'il se relève', function()
	newRun({ ds_securite = true })
	env.player.state = { id = 'player_prone' }
	run(sewer_story.PATIENCE - 1)
	T.assertFalse(env.inhaled)
	T.assertEqual(#env.loops, 0)
	env.player.state = { id = 'player_main_state' }
	run(0.2)
	T.assertTrue(env.inhaled)
end)

T.test('sans le geste du jeu : le son, puis la suite', function()
	newRun({ ds_securite = true })
	env.noGesture = true
	run(8)
	T.assertEqual(env.sound, 'slomo_inhaler')
	T.assertEqual(env.clarity, 1)
	T.assertEqual(rawget(env.player.sloMo, 'useCharge'), nil)
end)

T.test('partie reprise après l\'injection : musique et vue tout de suite, sans geste', function()
	newRun({ ds_securite = true, ds_adrenaline = true })
	run(0.1)
	T.assertFalse(env.inhaled)
	T.assertEqual(env.clarity, 1)
	T.assertEqual(env.shakes, 0)
	T.assertEqual(env.loops[1], 'ds_sewers_music')
	T.assertTrue(env.container.mult < 0.1, 'même reprise, la musique entre en fondu')
	run(sewer_story.RESUME_FADE)
	T.assertEqual(env.container.mult, 1)
end)

T.test('au soin : fondu de sortie, puis la vue et la musique du jeu reviennent', function()
	newRun({ ds_adrenaline = true })
	run(3)
	env.played.ds_soin = true
	run(sewer_story.OUT / 2)
	T.assertTrue(env.level > 0.2 and env.level < 0.8)
	T.assertTrue(env.container.mult > 0 and env.container.mult < 0.6)
	T.assertEqual(env.stopped, nil)
	local loop = env.container
	run(sewer_story.OUT)
	T.assertEqual(env.level, 0)
	T.assertEqual(env.clarity, 0)
	T.assertTrue(env.stopped == loop)
	T.assertEqual(#env.playlists, 2, 'la musique de la partie est reposée')
	run(5)
	T.assertEqual(#env.loops, 1)
	T.assertFalse(env.owner.sewers.rage)
end)

T.test('mort : la vue est rendue aussitôt, la musique s\'éteint en fondu', function()
	newRun({ ds_adrenaline = true })
	run(3)
	local loop = env.container
	env.dead = true
	run(0.1)
	T.assertEqual(env.level, 0)
	T.assertEqual(env.clarity, 0)
	T.assertTrue(loop.mult > 0.5 and loop.mult < 1)
	run(sewer_story.DEATH_FADE + 0.5)
	T.assertTrue(env.stopped == loop)
	T.assertEqual(#env.loops, 1)
end)

T.test('musique du jeu à zéro : pas de relance ni de listes ; le réglage reste au moteur', function()
	newRun({ ds_adrenaline = true })
	_G.sound.musicVolume = 0
	run(sewer_story.RESUME_FADE + 0.5)
	env.container.active = false
	run(5)
	T.assertEqual(#env.loops, 1)
	T.assertEqual(#env.playlists, 0)
	env.container.active = true
	_G.sound.musicVolume = 0.4
	run(0.1)
	T.assertEqual(env.container.mult, 1)
	T.assertEqual(env.playlists[1], 'ds_silence')
end)

T.test('boucle refusée : la liste de lecture du jeu ; boucle coupée : relancée', function()
	newRun({ ds_adrenaline = true })
	env.noLoop = true
	run(5)
	T.assertEqual(env.playlists[1], 'ds_sewers')
	T.assertEqual(#env.loops, 1)
	newRun({ ds_adrenaline = true })
	run(1)
	env.container.active = false
	run(2.5)
	T.assertEqual(#env.loops, 2)
end)

T.test('scène manquée (mode Debug) : loin ou longtemps dans les égouts, l\'injection vient', function()
	newRun({})
	env.y = 3000
	run(sewer_story.UNDER + 20)
	T.assertFalse(env.inhaled, 'hors des égouts, rien')
	env.y = sewer_story.DEEP + 1
	run(0.3)
	T.assertTrue(env.inhaled)
	T.assertEqual(env.loops[1], 'ds_sewers_music')
	newRun({})
	env.y = 4500
	run(sewer_story.UNDER - 1)
	T.assertFalse(env.inhaled)
	run(2)
	T.assertTrue(env.inhaled)
end)

T.test('jamais debout : après un temps, le son et la musique sans le geste', function()
	newRun({ ds_securite = true })
	env.player.state = { id = 'player_prone' }
	run(sewer_story.PATIENCE + 1)
	T.assertFalse(env.inhaled)
	T.assertEqual(env.sound, 'slomo_inhaler')
	T.assertEqual(env.loops[1], 'ds_sewers_music')
end)

T.test('les écrans ouvrent la vue le temps de la scène', function()
	newRun({ ds_antidote = true })
	env.scene = { configID = 'ds_securite' }
	run(0.1)
	T.assertEqual(env.clarity, sewer_story.SCREEN_CLARITY)
	T.assertEqual(env.level, 0)
	env.scene = nil
	run(0.1)
	T.assertEqual(env.clarity, 0)
end)

T.test('arrêt et autre carte', function()
	newRun({ ds_adrenaline = true })
	run(0.1)
	local loop = env.container
	sewer_story.stop(env.owner)
	T.assertTrue(env.stopped == loop, 'la boucle est arrêtée')
	T.assertEqual(env.clarity, 0)
	T.assertEqual(env.stops, 1)
	T.assertEqual(env.owner.sewers, nil)
	env.owner.currentMapID = 'quarantine'
	run(1)
	T.assertEqual(env.owner.sewers, nil)
end)

T.test('aux lunettes : la scène reste en vert, le rouge vient quand la main est rendue', function()
	newRun({ ds_securite = true })
	env.scene, env.armed = { configID = 'ds_securite' }, true
	local goggles = true
	env.player.getNVGActive = function() return goggles end
	local function play(seconds)
		for _ = 1, math.floor(seconds * 10 + 0.5) do
			sewer_story.update(env.owner, 0.1)
			if env.level >= 0.35 then goggles = false end -- comme rage_view.lua
		end
	end
	play(15)
	T.assertTrue(env.owner.sewers.injected)
	T.assertEqual(env.level, 0)
	T.assertEqual(env.clarity, sewer_story.SCREEN_CLARITY)
	T.assertTrue(goggles)
	env.scene = nil
	play(1)
	T.assertTrue(env.level > 0 and env.level < 1)
	play(3)
	T.assertEqual(env.level, 1)
	T.assertFalse(goggles)
end)

os.exit(T.run() and 0 or 1)
