-- SOURDINE : bilan de chapitre, progression gardée hors des sauvegardes, difficulté par chapitre.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end

local texts = {}
_G.translation = { addBulk = function(language, t)
	texts[language] = texts[language] or {}
	for k, v in pairs(t) do texts[language][k] = v end
end }
_G._T = function(key, default) return texts.fr and texts.fr[key] or default end

package.loaded['scripts/log'] = { write = function() end }
local opened
package.loaded['scripts/bonus_window'] = { open = function(o) opened = o return { close = o.onClosed } end }
package.loaded['scripts/intro'] = {}

local chosen = {}
local settings = require('scripts/settings')
settings.reset({ storage = { read = function(id) return chosen[id] end, write = function(id, v) chosen[id] = v end } })

local stored = {}
local progress = require('scripts/sourdine_progress')
progress.reset({ storage = { read = function(k) return stored[k] end, write = function(k, v) stored[k] = v end } })
local report = require('scripts/sourdine_report')
local D = require('scripts/sourdine_difficulty')

local function zombie(x, y) return { actor = { getCenter = function() return x, y end } } end

T.test('évités : approchés et laissés en vie, une seule fois', function()
	local bilan = report.new()
	local attempt = report.attempt(bilan)
	local near, far, shot, other = zombie(100, 0), zombie(2000, 0), zombie(0, 100), zombie(50, 50)
	local function same(x) return x ~= 50 end -- `other` : dans la rue voisine
	for _ = 1, 3 do report.step(attempt, { near, far, shot, other }, 1, 0, 0, same) end
	report.commit(attempt)
	T.assertEqual(bilan.evites, 2)
	shot.dsKilled = true
	report.commit(attempt)
	T.assertEqual(bilan.evites, 1)
	T.assertEqual(bilan.temps, 3)
	-- après une mort : le compte acquis reste, l'essai repart
	local again = report.attempt(bilan)
	report.step(again, { zombie(10, 10) }, 1, 0, 0)
	report.commit(again)
	T.assertEqual(bilan.evites, 2)
end)

T.test('la fenêtre : titre, temps, tirs, évités', function()
	report.open(2, { temps = 754.6, tirs = 3, evites = 14 }, 'dur', 3, function() end)
	T.assertEqual(opened.title, 'CHAPITRE 2 TERMINÉ')
	for _, part in ipairs({ 'Temps : 12:34', 'Tirs demandés à Steve : 3', 'Infectés évités : 14', 'difficile',
		'Chapitre 3 atteint' }) do
		T.assertTrue(opened.hint:find(part, 1, true), part)
	end
	local _, body = report.text(3, report.new(), 'facile', nil)
	T.assertFalse(body:find('Load map', 1, true))
end)

T.test('difficulté par chapitre : « jeu » suit la partie', function()
	T.assertEqual(progress.level(2, 'dur'), 'dur')
	settings.set('sourdinedeux', 'facile')
	T.assertEqual(progress.level(2, 'dur'), 'facile')
	T.assertEqual(progress.level(1, 'dur'), 'dur')
	local spec = progress.adjust(D.scene('c2s4', { niveau = 'facile' }), 'facile', 'dur')
	local base = D.scene('c2s4', { niveau = 'facile' }).santeSansNiveau
	T.assertTrue(math.abs(spec.santeSansNiveau - base * 0.85 / 1.15) < 1e-6)
end)

local function newPlayer()
	local p = { guns = {}, ammo = {} }
	function p:getWeaponByID(id) return self.guns[id] end
	function p:addWeapon(w) self.guns[w.id] = w end
	function p:getAmmo(id) return self.ammo[id] or 0 end
	function p:setAmmo(id, n) self.ammo[id] = n end
	return p
end
_G.weapons = { instantiate = function(_, id)
	return { id = id, mag = 0, setMag = function(w, n) w.mag = n end }
end }

T.test('progression : chapitre atteint et matériel rendu', function()
	local player = newPlayer()
	player.guns.p320 = { id = 'p320', mag = 7, ammoType = '9x19' }
	player.guns.molotov = { id = 'molotov', mag = 1 }
	player.ammo['9x19'], player.ammo.molotov = 40, 2
	progress.done(1, 2, player, { temps = 60, tirs = 2, evites = 5 })
	T.assertEqual(progress.reached(), 2)
	T.assertEqual(stored.bilan1, '60:2:5')
	T.assertTrue(#stored.materiel2 < 300 and not stored.materiel2:find('//', 1, true))
	local fresh = newPlayer()
	T.assertTrue(progress.restore(2, fresh))
	T.assertEqual(fresh.guns.p320.mag, 7)
	T.assertEqual(fresh.ammo['9x19'], 40)
	T.assertEqual(fresh.ammo.molotov, 2)
	T.assertFalse(progress.restore(3, newPlayer()))
	progress.done(1, 2, nil)
	T.assertEqual(progress.reached(), 2)
	progress.done(3, nil, player)
	T.assertEqual(progress.reached(), 2)
end)

T.test('stockage en panne : rien ne plante', function()
	progress.reset({ storage = { read = error, write = error } })
	T.assertEqual(progress.reached(), 1)
	progress.done(1, 2, newPlayer(), report.new())
	T.assertFalse(progress.restore(2, newPlayer()))
end)

T.test('préférences de mods : les clés de campagne passent par run_report', function()
	local file = {}
	_G.game = { modSaveList = {}, MOD_PREFERENCES_FILE = 'mod_settings.cfg', saveModPreferences = function()
		for _, field in ipairs(game.modSaveList.dead_signal) do
			file[field] = configLoader.associatedSaving['dead_signal' .. field]()
		end
	end, setModSavePreference = function(category, fields) game.modSaveList[category] = fields end }
	_G.configLoader = { associatedSaving = {},
		associateSaving = function(self, c, f, fn) self.associatedSaving[c .. f] = fn end,
		readFile = function(receiver)
			for field, value in pairs(file) do receiver:attemptLoadCallback('dead_signal', field, value) end
		end }
	local run_report = require('scripts/run_report')
	run_report.writeCampaign('materiel2', 'p320:7|9x19:40')
	run_report.forget()
	T.assertEqual(run_report.readCampaign('materiel2'), 'p320:7|9x19:40')
end)

T.run()
