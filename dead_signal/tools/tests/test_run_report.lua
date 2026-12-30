-- DEAD SIGNAL — compte rendu de partie écrit par le VRAI code du jeu.
--
-- Réels ici (bytecode extrait) : engine/config_loader, game/config_saving,
-- engine/events. Imités : le disque (love.filesystem, en mémoire), le contrôleur.
-- Sans _reference/game_extracted (jamais distribué), le test s'annonce ignoré.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

local ROOT = '../../../_reference/game_extracted/'
local probe = io.open(ROOT .. 'game/config_saving.lua', 'rb')
if not probe then
	print('0 tests, ignoré : code du jeu extrait absent')
	os.exit(0)
end
probe:close()

local run_report = require('scripts/run_report')
local frame_probe = require('scripts/frame_probe')
local config = require('scripts/config')
local log = require('scripts/log')
package.path = package.path .. ';' .. ROOT .. '?.lua'
_G.print = function() end

-- ---------------------------------------------------------------------------
-- Jeu : tout global absent devient un objet inerte pendant le chargement
-- ---------------------------------------------------------------------------
local meta = {}
local function inert() return setmetatable({}, meta) end
function meta.__index(t, key) local v = inert() rawset(t, key, v) return v end
function meta.__call() return inert() end
_G._T = function(_, fallback) return fallback end
setmetatable(_G, { __index = function(_, key)
	if key == 'collectgarbage' then return nil end
	local v = inert()
	rawset(_G, key, v)
	return v
end })
local realRequire = require
_G.require = function(name)
	local ok, value = pcall(realRequire, name)
	return ok and value or inert()
end
for _, name in ipairs({ 'engine/extramath', 'engine/extratable', 'engine/extrastring',
	'engine/events', 'engine/config_loader' }) do realRequire(name) end
_G.game = inert()
pcall(realRequire, 'game/config_saving')
setmetatable(_G, nil)
_G.require = realRequire
local collect = collectgarbage

local FILE = game.MOD_PREFERENCES_FILE
local disk, writes = nil, 0
love = { timer = {}, filesystem = {
	read = function(name) assert(name == FILE) return disk end,
	write = function(name, text) assert(name == FILE) disk, writes = text, writes + 1 return true end,
}, graphics = { getStats = function() return { texturememory = 200 * 1048576 } end } }
local now = 0
love.timer.getTime = function() return now end
rawset(game, 'EVENTS', { RETURNING_TO_MAIN_MENU = 'menu', LEVEL_FINISHED = 'niveau' })
_G.mainMenu = { EVENTS = { OPENED_INGAME_MENU = 'ouvre', CLOSED_INGAME_MENU = 'ferme' } }
_G.frameController = { EVENTS = { CLEARED_FRAMES = 'fenetres' } }

--- Le jeu redémarre : mémoire vide, fichier relu par le jeu lui-même.
local function reboot()
	_G.collectgarbage = nil
	game.modSaveList = {}
	configLoader.associatedSaving, configLoader.associatedLoading = {}, {}
	events.directReceivers = {}
	run_report.forget()
	log.errors = {}
	game.loadModPreferences()
end

local function newOwner(map)
	return { modeActive = true, currentMapID = map or 'iv2_map6', gameTime = 0, runStartTime = 0,
		features = { zombie = true, waves = true }, director = { wave = 1 }, dead = false,
		isPlayerDead = function(self) return self.dead end }
end

local function play(owner, seconds, zombies, frame)
	frame = frame or 0.02
	owner.probe = owner.probe or frame_probe.new(love.timer.getTime, function() end)
	for _ = 1, math.floor(seconds / frame + 0.5) do
		now, owner.gameTime = now + frame, owner.gameTime + frame
		owner.probe:begin()
		owner.probe:finish(function() return zombies or 5 end)
		run_report.update(owner, owner.probe)
	end
end

local function field(name) return disk and disk:match('\ndead_signal%.' .. name .. '=([^\n]*)') end

T.test('les fonctions du jeu utilisées sont bien les vraies', function()
	for _, fn in ipairs({ game.setModSavePreference, game.saveModPreferences, game.loadModPreferences,
		configLoader.readFile, configLoader.writeFile, configLoader.associateSaving,
		events.addDirectReceiver }) do T.assertEqual(type(fn), 'function') end
	T.assertEqual(FILE, 'mod_settings.cfg')
end)

T.test('une partie : infos, fluidité par nombre de zombies, mémoire, fautes, mort', function()
	disk = nil
	reboot()
	local owner = newOwner()
	play(owner, 30, 5)
	play(owner, 10, 25, 0.04)
	owner.director.wave = 3
	run_report.kill()
	run_report.kill()
	log.write('[DS] ERREUR update: scripts/x.lua:12: nil')
	log.write('[DS] ERREUR update: scripts/x.lua:12: nil')
	log.write('[DS] message ordinaire')
	run_report.hurt('sprinter')
	owner.dead = true
	play(owner, 2, 25, 0.04)
	local info = field('r1_info')
	T.assertTrue(info ~= nil, disk)
	for _, part in ipairs({ 'partie:1;', 'version:' .. config.modVersion .. ';', 'carte:iv2_map6;',
		'mutators:zombie+waves;', 'vague:3;', 'fin:mort;', 'cause:sprinter;', 'tues:2;' }) do
		T.assertTrue(info:find(part, 1, true) ~= nil, part .. ' absent de ' .. info)
	end
	T.assertTrue(field('r1_fps'):find('^0%-9:50%.0/20/30; 20%-29:25%.%d/40/1%d$') ~= nil, field('r1_fps'))
	T.assertTrue(field('r1_mod'):find('^0%-9:%d+%.%d; 20%-29:%d+%.%d$') ~= nil, field('r1_mod'))
	T.assertEqual(field('r1_mem'), 'type:images; debut:200; fin:200; max:200')
	T.assertEqual(field('r1_e01'), '2x ERREUR update: scripts/x.lua:12: nil')
	T.assertEqual(field('r1_e02'), nil)
end)

T.test('mémoire Lua relevée si le jeu la montre un jour', function()
	disk = nil
	reboot()
	_G.collectgarbage = function(what) assert(what == 'count') return 51200 end
	local owner = newOwner()
	play(owner, 6)
	_G.collectgarbage = nil
	T.assertEqual(field('r1_mem'), 'type:lua; debut:50; fin:50; max:50')
end)

T.test('en jeu : une écriture par minute, plus espacées si elles coûtent cher', function()
	disk = nil
	reboot()
	local owner = newOwner()
	local before = writes
	play(owner, 4)
	T.assertEqual(writes - before, 0)
	play(owner, 62)
	T.assertEqual(writes - before, 2, 'à 5 s puis à 65 s')
	T.assertTrue(field('r1_info'):find('fin:en cours;', 1, true) ~= nil)
	local realWrite = love.filesystem.write
	love.filesystem.write = function(...) now = now + 0.02 return realWrite(...) end
	play(owner, 61)
	T.assertEqual(writes - before, 3)
	play(owner, 280)
	T.assertEqual(writes - before, 3, 'écriture lente : pause de cinq minutes')
	love.filesystem.write = realWrite
	play(owner, 25)
	T.assertEqual(writes - before, 4)
end)

T.test('pause, reprise, retour au menu : écrits, et la pause n est pas une image lente', function()
	disk = nil
	reboot()
	local owner = newOwner()
	play(owner, 8)
	local before = writes
	events:fire('ouvre')
	T.assertEqual(writes - before, 1)
	T.assertTrue(field('r1_info'):find('fin:pause;', 1, true) ~= nil)
	now = now + 0.7
	events:fire('ferme')
	play(owner, 2)
	now = now + 0.6 -- fenêtre du jeu
	events:fire('fenetres')
	play(owner, 2)
	events:fire('menu')
	T.assertTrue(field('r1_info'):find('fin:menu;', 1, true) ~= nil, field('r1_info'))
	T.assertTrue(field('r1_fps'):find('/20/', 1, true) ~= nil, field('r1_fps'))
	T.assertEqual(run_report.current(), nil)
	for _, list in pairs(events.directReceivers) do T.assertEqual(#list, 0, 'écoute retirée') end
	local count = writes
	T.assertFalse(run_report.close())
	T.assertEqual(writes, count)
end)

T.test('rechargement pendant la mort : la mort est gardée ; partie trop courte : rien', function()
	disk = nil
	reboot()
	local owner = newOwner()
	play(owner, 6)
	owner.dead = true
	run_report.close()
	T.assertTrue(field('r1_info'):find('fin:mort; cause:inconnue;', 1, true) ~= nil, field('r1_info'))
	local count, short = writes, newOwner()
	play(short, 2)
	run_report.close()
	T.assertEqual(writes, count)
	T.assertEqual(field('dernier'), '1')
end)

T.test('les dix dernières parties seulement, après plusieurs redémarrages du jeu', function()
	disk = nil
	for i = 1, 13 do
		if i % 4 == 1 then reboot() end
		play(newOwner('carte_' .. i), 6)
		run_report.close()
	end
	local count = select(2, disk:gsub('_info=', ''))
	T.assertEqual(count, 10)
	T.assertEqual(field('dernier'), '13')
	T.assertTrue(field('r3_info'):find('partie:13;', 1, true) ~= nil)
	T.assertTrue(field('r4_info'):find('partie:4;', 1, true) ~= nil)
	T.assertTrue(disk:find('carte_3;', 1, true) == nil)
end)

T.test('les préférences des autres mods, présents ou désactivés, restent intactes', function()
	disk = 'entete\n// autre.volume<undefined>\nautre.volume=0.35\nautre.nom=a=b.c\nactif.niveau=7\nactif.vieux=1'
	reboot()
	local level = 7
	configLoader:associateSaving('actif', 'niveau', function() return level end)
	game.setModSavePreference('actif', { 'niveau' })
	level = 9
	for _ = 1, 3 do
		play(newOwner(), 6)
		run_report.close()
	end
	T.assertTrue(disk:find('\nautre.volume=0.35\n', 1, true) ~= nil, disk)
	T.assertTrue((disk .. '\n'):find('\nautre.nom=a=b.c\n', 1, true) ~= nil, disk)
	T.assertTrue((disk .. '\n'):find('\nactif.niveau=9\n', 1, true) ~= nil, 'valeur du mod actif, pas celle du fichier')
	T.assertEqual(game.modSaveList.autre, nil, 'rien ne reste inscrit au nom des autres')
	T.assertEqual(configLoader.associatedSaving.autrevolume, nil)
	T.assertEqual(rawget(_G, 'autre'), nil)
end)

T.test('fichier abîmé : lignes ignorées, le reste marche', function()
	disk = 'dead_signal.dernier=beaucoup\ndead_signal.r2_info=' .. ('x'):rep(5000)
		.. '\ndead_signal.r7_info=partie:7; carte:vieille\ndead_signal.pirate=1\n=\n.\ndead_signal.=\n\0\255\n'
	reboot()
	play(newOwner(), 6)
	T.assertEqual(field('dernier'), '1')
	T.assertEqual(field('r2_info'), nil)
	T.assertEqual(field('pirate'), nil)
	T.assertEqual(field('r7_info'), 'partie:7; carte:vieille')
	T.assertTrue(field('r1_info') ~= nil)
end)

T.test('textes sur une ligne, sans //, jamais coupés au milieu d un accent', function()
	T.assertEqual(run_report.clean('a\r\nb // c /// d'), 'a b / c / d')
	local cut = run_report.clean(('é'):rep(100), 11)
	T.assertEqual(cut, ('é'):rep(5))
	disk = nil
	reboot()
	local owner = newOwner()
	log.write('ERREUR http://x\nsuite=1 // fin')
	play(owner, 6)
	T.assertEqual(field('r1_e01'), '1x ERREUR http:/x suite=1 / fin')
	reboot()
	play(newOwner(), 6)
	T.assertEqual(field('r1_e01'), '1x ERREUR http:/x suite=1 / fin', 'relu et réécrit sans perte')
end)

T.test('vingt fautes distinctes au plus, la plus ancienne cède sa place', function()
	log.errors = {}
	for i = 1, 25 do log.write('echec ' .. string.char(64 + i)) end
	T.assertEqual(#log.errors, 20)
	T.assertEqual(log.errors[1].text, 'echec F')
	log.write('echec G')
	T.assertEqual(#log.errors, 20)
	T.assertEqual(log.errors[20].text, 'echec G')
	T.assertEqual(log.errors[20].count, 2)
	log.errors = {}
	log.write('erreur spawn a 12.5,-40')
	log.write('erreur spawn a 800,3')
	T.assertEqual(#log.errors, 1)
	log.write('erreur x.lua:12: nil')
	log.write('erreur x.lua:13: nil')
	T.assertEqual(#log.errors, 3)
	log.write('scan ennemis : 3 converti(s), 0 echec(s)')
	log.write('restore : effectué (erreurs: 0)')
	T.assertEqual(#log.errors, 3)
end)

T.test('réponses du banc : une par situation, écrites tout de suite', function()
	disk = nil
	reboot()
	T.assertFalse(run_report.answer('Tank', true))
	play(newOwner(), 6)
	T.assertTrue(run_report.answer('Tank', true, 'vague 1'))
	T.assertTrue(run_report.answer('Tank', false, 'vague 2'))
	T.assertEqual(field('r1_b01'), 'probleme | Tank | vague 2')
	T.assertEqual(field('r1_b02'), nil)
end)

T.test('infectés déplacés d\'un coup : relevés, jamais comptés comme des fautes, remis à zéro après', function()
	disk = nil
	reboot()
	local watch = require('scripts/jump_watch')
	watch.reset()
	_G.camera = { getViewBox = function() return 0, 0, 1000, 600 end }
	local owner = newOwner()
	local npc = { x = 200, y = 200, getState = function() return { id = 'goon_alert' } end }
	owner.mode, owner.zombies = 'global', { { actor = npc, category = 'normal' } }
	owner.getPlayerPos = function() return 500, 300 end
	watch.update(owner, 0.01)
	play(owner, 6)
	npc.x = 260
	watch.update(owner, 0.01)
	run_report.finish('mort')
	T.assertEqual(field('r1_sauts'), 'total:1')
	T.assertTrue(field('r1_s01'):find('^saut 60 px'), field('r1_s01'))
	T.assertEqual(field('r1_e01'), nil)
	run_report.close()
	T.assertEqual(select(2, watch.report()), 0, 'la partie suivante repart de rien')
	_G.camera = nil
	package.loaded['scripts/jump_watch'] = nil
end)

T.test('mode zombie du menu : gardé au lancement suivant, avec le code du jeu seul', function()
	local zombie_state = require('scripts/zombie_state')
	-- Comme en jeu : ni `bitser` ni écriture de fichier pour un mod.
	local function launch()
		reboot()
		_G.bitser = nil
		zombie_state.reset()
		return zombie_state.isActive()
	end
	disk = 'autre.volume=0.35'
	T.assertFalse(launch())
	T.assertTrue(zombie_state.setActive(true))
	T.assertTrue(launch(), 'allumé, puis le jeu est relancé')
	play(newOwner(), 6) -- un compte rendu réécrit le fichier : l'état doit y rester
	run_report.close()
	T.assertTrue(launch())
	T.assertTrue(field('r1_info') ~= nil)
	T.assertTrue(zombie_state.setActive(false))
	T.assertFalse(launch())
	T.assertTrue(field('r1_info') ~= nil, 'les comptes rendus restent')
	T.assertTrue((disk .. '\n'):find('\nautre.volume=0.35\n', 1, true) ~= nil, disk)
end)

T.test('écriture refusée par le jeu : une faute au journal, plus aucun essai', function()
	disk = 'autre.volume=0.35'
	reboot()
	local realWrite, tries = love.filesystem.write, 0
	love.filesystem.write = function() tries = tries + 1 error('disque plein') end
	play(newOwner(), 200)
	love.filesystem.write = realWrite
	T.assertEqual(tries, 1)
	T.assertEqual(#log.errors, 1)
	T.assertEqual(game.modSaveList.autre, nil)
	T.assertEqual(disk, 'autre.volume=0.35')
end)

T.test('éteint, ou jeu sans ces fonctions : aucune écriture, aucune inscription', function()
	disk = nil
	reboot()
	local count = writes
	config.report.enabled = false
	play(newOwner(), 70)
	config.report.enabled = true
	T.assertEqual(writes, count)
	T.assertEqual(game.modSaveList.dead_signal, nil)
	T.assertEqual(run_report.current(), nil)
	local save = game.saveModPreferences
	game.saveModPreferences = nil
	play(newOwner(), 70)
	game.saveModPreferences = save
	T.assertEqual(writes, count)
	T.assertEqual(#log.errors, 0)
end)

_G.collectgarbage = collect
T.test('record d\'une carte : gardé d\'un lancement à l\'autre, sans effacer le reste', function()
	disk = nil
	reboot()
	run_report.writeMode(true)
	local previous, beaten = run_report.record('iv1_5', 6, 40)
	T.assertEqual(previous, nil)
	T.assertTrue(beaten)
	reboot()
	previous, beaten = run_report.record('iv1_5', 6, 30)
	T.assertEqual(previous.wave, 6)
	T.assertEqual(previous.kills, 40)
	T.assertFalse(beaten)
	reboot()
	previous, beaten = run_report.record('iv1_5', 9, 12)
	T.assertEqual(previous.kills, 40, 'le moins bon n\'a rien écrasé')
	T.assertTrue(beaten)
	reboot()
	T.assertTrue(run_report.readMode(), 'le mode zombie est resté')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
