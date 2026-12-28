-- Début guidé (scripts/first_steps.lua) et bilan de nuit (scripts/night_report.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.love = { timer = { getTime = function() return 10 end } }

local config = require('scripts/config')
local base = require('scripts/base')
local turrets = require('scripts/turrets')
local settings = require('scripts/settings')
local wave_director = require('scripts/wave_director')
local bonus_window = require('scripts/bonus_window')
local hud_overlay = require('scripts/hud_overlay')
local mod_keys = require('scripts/mod_keys')
local audio_director = require('scripts/audio_director')
local night_report = require('scripts/night_report')
local first_steps = require('scripts/first_steps')

audio_director.play = function() end
mod_keys.label = function() return 'T' end
local canOpen, window = true, nil
bonus_window.canOpen = function() return canOpen end
bonus_window.open = function(o)
	window = { o = o }
	function window:close()
		if self.closed then return end
		self.closed = true
		o.onClosed()
	end
	return window
end

local saved, handlers, state, ammo = {}, {}, nil, 0
turrets.getState = function() return state end
_G.inputService = { isKeyboard = function() return true end,
	addHandler = function(_, h) handlers[h] = true end,
	removeHandler = function(_, h) handlers[h] = nil end }
_G.getPlayerActor = function() return { getAmmo = function() return ammo end } end

local BX, BY = 2000, 2000
local function newOwner()
	saved, handlers, ammo, window, canOpen = {}, {}, 0, nil, true
	settings.reset({ storage = { read = function(id) return saved[id] end,
		write = function(id, v) saved[id] = v end } })
	state = { base = base.new(BX, BY, function() return true end), list = {}, stock = { mg = 1 }, scrap = 10 }
	local owner = { scavenge = { spots = { { boxes = { { _isValid = true } } } } }, px = BX, py = BY,
		zombies = {}, held = false }
	owner.director = wave_director.new(config.waves, math.random)
	owner.director:start()
	function owner:getPlayerPos() return self.px, self.py end
	function owner:holdGame(v) self.held = v end
	return owner
end

T.test('quatre étapes validées par le joueur, la nuit attend les trois premières', function()
	local owner = newOwner()
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.firstSteps.step, 1)
	T.assertEqual(saved.guide, 'fait')
	owner.director.timer = 5
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.director.timer, first_steps.FLOOR)
	-- ramasser dans la base ne compte pas
	ammo = 10
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.firstSteps.step, 1)
	owner.px = BX + 1000
	owner.scavenge.spots[1].boxes[1]._isValid = false
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.firstSteps.step, 2)
	owner.px = BX
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.firstSteps.step, 3)
	T.assertTrue(first_steps.lines(owner)[2].text:find('T twice', 1, true) ~= nil)
	state.list[1] = {}
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.firstSteps.step, 4)
	owner.director.timer = 5
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.director.timer, 5)
	first_steps.onEvent(owner, { type = 'wave_end', wave = 1 })
	T.assertEqual(owner.firstSteps, nil)
	T.assertEqual(next(handlers), nil)
	T.assertEqual(hud_overlay.panels.guide, nil)
end)

T.test('sécurité : la nuit ne reste pas retenue', function()
	local owner = newOwner()
	first_steps.update(owner, 0.1)
	owner.director.timer = 5
	first_steps.update(owner, first_steps.LIMIT + 1)
	T.assertEqual(owner.director.timer, 5)
end)

T.test('passable d’une touche, proposé une seule fois', function()
	local owner = newOwner()
	first_steps.update(owner, 0.1)
	local handler = next(handlers)
	canOpen = false
	T.assertFalse(handler.handleKeyPress(handler, 'backspace'))
	canOpen = true
	T.assertFalse(handler.handleKeyPress(handler, 'a'))
	T.assertTrue(handler.handleKeyPress(handler, 'backspace'))
	T.assertEqual(owner.firstSteps, nil)
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.firstSteps, nil)
	-- partie suivante : déjà vu ; relancé depuis Options, il revient
	owner.director = wave_director.new(config.waves, math.random)
	owner.director:start()
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.firstSteps, nil)
	settings.set('guide', 'propose')
	owner.director = wave_director.new(config.waves, math.random)
	owner.director:start()
	first_steps.update(owner, 0.1)
	T.assertTrue(owner.firstSteps ~= nil)
end)

T.test('partie reprise : pas de guide, et il reste proposé', function()
	local owner = newOwner()
	owner.resumed = true
	first_steps.update(owner, 0.1)
	T.assertEqual(owner.firstSteps, nil)
	T.assertEqual(saved.guide, nil)
end)

T.test('bilan : tués, dégâts malgré les réparations, gains, un écran fermé rend la main', function()
	local owner = newOwner()
	local b = state.base
	night_report.onEvent(owner, { type = 'wave_start', wave = 3 })
	night_report.onKill(owner, { actor = {} })
	night_report.onKill(owner, { actor = { __dsTurretShot = true } })
	night_report.onKill(owner, { actor = { __dsKilledByTurret = true }, boss = 'boucher' })
	night_report.onKill(owner, { actor = {}, selfDestruct = true })
	b.emitter.hp = b.emitter.max - 150
	b.segments[1].hp = 0
	night_report.update(owner, 0.1)
	b.emitter.hp = b.emitter.max -- réparé en pleine nuit
	state.scrap, ammo = 40, 24
	night_report.loot(owner, { '+1 kit' })
	night_report.update(owner, 0.1)
	state.scrap = 20 -- dépense : ne retire rien au gain
	night_report.update(owner, 0.1)
	night_report.onEvent(owner, { type = 'wave_end', wave = 3 })
	T.assertTrue(owner.reportPending)
	state.scrap = 25 -- prime de fin de vague
	night_report.update(owner, 0.1)
	local night = owner.nightReport
	T.assertEqual(night.kills, 3)
	T.assertEqual(night.turretKills, 2)
	T.assertEqual(night.emitterLost, 150)
	T.assertEqual(night.wallsDown, 1)
	T.assertEqual(night.scrap, 35)
	T.assertEqual(night.ammo, 48) -- deux réserves
	local title, lines = night_report.text(night)
	T.assertEqual(title, 'NIGHT 3 HELD')
	local text = table.concat(lines, '\n')
	T.assertTrue(text:find('by you 1, by turrets 2', 1, true) ~= nil)
	T.assertTrue(text:find('-10% (100% left)', 1, true) ~= nil)
	T.assertTrue(text:find('+1 kit', 1, true) ~= nil)
	canOpen = false
	night_report.update(owner, 5)
	T.assertEqual(window, nil)
	canOpen = true
	night_report.update(owner, 0.1)
	T.assertTrue(window.o.plain)
	T.assertTrue(owner.held)
	T.assertTrue(owner.reportPending)
	window:close()
	T.assertFalse(owner.held)
	T.assertEqual(owner.reportPending, nil)
	T.assertEqual(owner.nightReport, nil)
end)

T.test('bilan : abandonné à la nuit suivante, en panne ou sans base', function()
	local owner = newOwner()
	night_report.onEvent(owner, { type = 'wave_start', wave = 1 })
	night_report.onEvent(owner, { type = 'wave_end', wave = 1 })
	night_report.onEvent(owner, { type = 'wave_start', wave = 2 })
	T.assertEqual(owner.reportPending, nil)
	night_report.onEvent(owner, { type = 'wave_end', wave = 2 })
	bonus_window.canOpen = function() error('panne') end
	night_report.update(owner, 0.1)
	night_report.update(owner, 5)
	bonus_window.canOpen = function() return canOpen end
	T.assertEqual(owner.nightReport, nil)
	T.assertEqual(owner.reportPending, nil)
	state = nil
	night_report.onEvent(owner, { type = 'wave_start', wave = 3 })
	T.assertEqual(owner.nightReport, nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
