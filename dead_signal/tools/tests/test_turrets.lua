-- DEAD SIGNAL — tourelles de QUARANTAINE (scripts/turrets.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

love = { timer = { getTime = function() return 0 end },
	graphics = { getWidth = function() return 1920 end, getHeight = function() return 1080 end } }
local config = require('scripts/config')
local hud = require('scripts/hud')
local global_mode = require('scripts/global_mode')
local bonus_window = require('scripts/bonus_window')
local turrets = require('scripts/turrets')

local messages, handlers = {}, {}
hud.message = function(text) messages[#messages + 1] = text end
global_mode.isWalkable = function() return true end
global_mode.reachablePoints = function()
	local points = {}
	for x = -320, 320, 32 do
		for y = -320, 320, 32 do points[#points + 1] = { x = x, y = y } end
	end
	return points
end
local free = true
bonus_window.canOpen = function() return free end
inputService = {
	addHandler = function(_, h) handlers[#handlers + 1] = h end,
	removeHandler = function(_, h)
		for i, other in ipairs(handlers) do if other == h then table.remove(handlers, i) end end
	end,
}
local fake_gui = require('fake_key_prompt')
game = { MAIN_FRAMEBUFFER_PRIORITY = 0, addHUDElement = function() end }
gui, playerActor = fake_gui.gui, { UI_PROMPTS_DEPTH = 150 }
actor = { DAMAGE_TYPE = { BULLET = 1 } }
priorityRenderer = { add = function() end, remove = function() end }
layerRenderer = { addLayer = function() end }
sound = { playWorld = function() end }

local player = { x = 0, y = 0, view = 0 }
function player:getCenter() return self.x, self.y end
function player:getViewAngle() return self.view end
getPlayerActor = function() return player end

local wall = false -- vrai : aucun zombie ne voit à travers
local function zombie(x, y, category)
	local npc = { x = x, y = y, health = 70, hits = 0, swings = 0 }
	function npc:getCenter() return self.x, self.y end
	function npc:takeDamage(amount, kind, attacker)
		assert(kind == 1 and attacker == player)
		self.health = self.health - amount
		if self.health <= 0 then self.dead = true end
	end
	function npc:isDead() return self.dead == true end
	function npc:runVerifiedRaycast(_, _, x2, y2) return not (wall and x2 == player.x and y2 == player.y) end
	function npc:canPerformMelee() return true end
	function npc:canMelee() return true end
	function npc:performMelee() self.swings = self.swings + 1 return true end
	return { actor = npc, category = category or 'normal' }
end

local function owner()
	local o = { currentMapID = config.mapID, currentWorldObj = {}, modeActive = true, mode = 'quarantine', zombies = {} }
	function o:isDormantZombie(z) return z.dormant == true end
	function o:isZombieBusy() return false end
	return o
end

-- Une erreur rattrapée par un pcall fait échouer le test : elle serait un plantage évité en jeu.
local log, errors = require('scripts/log'), {}
local write = log.write
log.write = function(msg, ...)
	if tostring(msg):find('ERREUR', 1, true) then errors[#errors + 1] = tostring(msg) end
	return write(msg, ...)
end
local test = T.test
T.test = function(name, body)
	test(name, function()
		errors = {}
		body()
		T.assertEqual(errors[1], nil)
	end)
end

local function begin()
	turrets.stop()
	player.x, player.y, player.view, wall, free = 0, 0, 0, false, true
	messages = {}
	local o = owner()
	turrets.update(o, 0.05)
	return o, turrets.getState()
end

--- Ferme le choix puis l'ouvre ici.
local function openChoice()
	turrets.getState().menu = nil
	turrets.keyPress('t')
end

--- U sur ce qui est à côté : le choix s'ouvre d'abord (T) pour une tourelle ou l'établi.
local function use()
	openChoice()
	turrets.keyPress('u')
end

--- Pose devant le joueur : T ouvre le choix, T pose.
local function deploy()
	local s = turrets.getState()
	s.menu = nil
	turrets.keyPress('t')
	turrets.keyPress('t')
end

local function run(o, seconds)
	for _ = 1, math.floor(seconds / 0.05) do turrets.update(o, 0.05) end
end

T.test('départ : touches branchées, établi à distance du joueur, un kit et de la ferraille', function()
	local o, s = begin()
	T.assertEqual(#handlers, 1)
	T.assertEqual(s.scrap, config.turrets.startScrap)
	T.assertEqual(s.stock.mg, 1)
	local d = math.sqrt(s.bench.x ^ 2 + s.bench.y ^ 2)
	T.assertTrue(d >= config.turrets.benchMin and d <= config.turrets.benchMax, 'établi à ' .. d)
	turrets.stop()
	T.assertEqual(#handlers, 0)
end)

T.test('rien hors de QUARANTAINE ni avec la seule vision nocturne', function()
	turrets.stop()
	local o = owner()
	o.currentMapID = 'antidote'
	turrets.update(o, 0.1)
	T.assertTrue(turrets.getState() == nil)
	o.currentMapID, o.mode = config.mapID, 'night'
	turrets.update(o, 0.1)
	T.assertTrue(turrets.getState() == nil)
end)

T.test('T pose dans la direction visée puis réoriente ; rien pendant une fenêtre', function()
	local o, s = begin()
	free = false
	T.assertFalse(turrets.keyPress('t'))
	free, player.view = true, 90
	T.assertTrue(turrets.keyPress('t'), 'ouvre le choix')
	T.assertEqual(#s.list, 0)
	T.assertTrue(turrets.keyPress('t'), 'pose')
	T.assertEqual(#s.list, 1)
	T.assertTrue(s.menu == nil)
	T.assertEqual(s.stock.mg, 0)
	T.assertNear(s.list[1].y, config.turrets.placeDistance, 0.01)
	T.assertEqual(s.list[1].angle, 90)
	player.view = 180
	openChoice()
	turrets.keyPress('t')
	T.assertEqual(#s.list, 1)
	T.assertEqual(s.list[1].angle, 180)
	T.assertFalse(turrets.keyPress('w'))
end)

T.test('U achète à l établi et améliore à côté d une tourelle, avec un kit', function()
	local o, s = begin()
	deploy()
	use() -- à côté de la tourelle, sans kit
	T.assertEqual(s.list[1].level, 1)
	player.x, player.y = s.bench.x, s.bench.y
	use()
	T.assertEqual(s.stock.mg, 1)
	T.assertEqual(s.scrap, config.turrets.startScrap - config.turrets.price.mg)
	turrets.keyPress('u') -- plus assez
	T.assertEqual(s.stock.mg, 1)
	player.x, player.y = s.list[1].x, s.list[1].y
	s.list[1].hp = 5
	use()
	T.assertEqual(s.list[1].level, 2)
	T.assertEqual(s.list[1].hp, config.turrets.kinds.mg.hp + config.turrets.levelHp)
	T.assertEqual(s.stock.mg, 0)
	s.menu = nil
	T.assertFalse(turrets.keyPress('y'), 'choix fermé : Y reste au jeu')
	player.x, player.y = s.bench.x, s.bench.y
	openChoice()
	turrets.keyPress('y')
	T.assertEqual(s.selected, 2)
end)

T.test('la mitraillette ne tire que dans son arc ; un infecté repéré est pris de plus loin', function()
	local o, s = begin()
	deploy() -- visée vers +x
	local ahead, behind = zombie(200, 0), zombie(-60, 0)
	o.zombies = { ahead, behind }
	run(o, 1)
	T.assertTrue(ahead.actor.health < 70)
	T.assertEqual(behind.actor.health, 70)
	run(o, 3)
	T.assertTrue(ahead.actor.dead)
	local s1 = turrets.stats('mg', 1)
	local far = zombie(s.list[1].x + s1.range * 1.1, 0)
	o.zombies = { far }
	run(o, 1)
	T.assertEqual(far.actor.health, 70)
	s.stock.scan = 1
	player.y = 80
	s.selected = 3
	deploy()
	T.assertEqual(#s.list, 2)
	run(o, 1)
	T.assertTrue(far.actor.health < 70)
end)

T.test('un explosif qui va éclater n est plus une cible : la tourelle passe au suivant', function()
	local o = begin()
	deploy()
	local bursting, other = zombie(120, 0), zombie(200, 0)
	bursting.actor.__dsBursting = true
	o.zombies = { bursting, other }
	run(o, 1)
	T.assertEqual(bursting.actor.health, 70)
	T.assertTrue(other.actor.health < 70)
end)

T.test('chaque tir vide le chargeur ; vide, la tourelle se tait et le dit une fois', function()
	local o, s = begin()
	deploy()
	local turret, full = s.list[1], config.turrets.kinds.mg.ammo
	T.assertEqual(turret.ammo, full)
	run(o, 2)
	T.assertEqual(turret.ammo, full, 'personne en vue : rien de tiré')
	local z = zombie(200, 0)
	z.actor.health = 1e6
	o.zombies = { z }
	run(o, 2)
	local shots = (1e6 - z.actor.health) / config.turrets.kinds.mg.damage
	T.assertTrue(shots > 0)
	T.assertEqual(turret.ammo, full - shots)
	turret.ammo, messages = 3, {}
	local before = z.actor.health
	run(o, 5)
	T.assertEqual(turret.ammo, 0)
	T.assertEqual(before - z.actor.health, 3 * config.turrets.kinds.mg.damage)
	T.assertEqual(#messages, 1)
	T.assertEqual(turret.head, turret.angle, 'elle revient à sa garde')
end)

T.test('la tourelle de zone compte ses obus, le repérage n en a pas', function()
	local o, s = begin()
	s.stock.blast, s.selected = 1, 2
	deploy()
	o.zombies = { zombie(150, 0), zombie(160, 10) }
	run(o, 0.6)
	T.assertEqual(s.list[1].ammo, config.turrets.kinds.blast.ammo - 1, 'un obus pour le groupe')
	player.y = 80
	s.stock.scan, s.selected = 1, 3
	deploy()
	T.assertEqual(#s.list, 2)
	T.assertEqual(s.list[2].ammo, nil)
	run(o, 1)
	T.assertTrue(next(s.marked) ~= nil, 'il repère toujours')
end)

T.test('U recharge contre de la ferraille, au prix des coups manquants', function()
	local o, s = begin()
	local price = config.turrets.reloadPrice
	deploy()
	local turret, full = s.list[1], config.turrets.kinds.mg.ammo
	player.x, player.y = turret.x, turret.y
	turret.ammo, s.scrap = 0, price - 1
	T.assertEqual(turrets.prompts()[1].rows[1][2], 'Turret: out of ammo')
	use()
	T.assertEqual(turret.ammo, 0, 'trop cher')
	T.assertEqual(s.scrap, price - 1)
	s.scrap = price
	use()
	T.assertEqual(turret.ammo, full)
	T.assertEqual(s.scrap, 0)
	turret.ammo, s.scrap = full - 1, 10
	use()
	T.assertEqual(s.scrap, 9, 'une balle manquante : le prix minimum')
	use()
	T.assertEqual(s.scrap, 9, 'pleine : rien à payer')
	-- le plus entamé d'abord ; trop cher, l'autre
	turret.hp, turret.ammo, s.scrap = 6, full / 2, 50
	use()
	T.assertEqual(turret.hp, config.turrets.kinds.mg.hp)
	T.assertEqual(turret.ammo, full / 2)
	turret.hp, turret.ammo, s.scrap = 6, full / 2, config.turrets.repairPrice - 1
	use()
	T.assertEqual(turret.hp, 6)
	T.assertEqual(turret.ammo, full)
	-- un kit l'améliore et la remplit, avec un plus grand chargeur
	turret.ammo, s.stock.mg = 0, 1
	use()
	T.assertEqual(turret.level, 2)
	T.assertEqual(turret.ammo, math.floor(full * (1 + config.turrets.levelAmmo)))
end)

T.test('la tourelle de zone blesse le groupe, jamais le joueur', function()
	local o, s = begin()
	s.stock.blast, s.selected = 1, 2
	deploy()
	local a, b, far = zombie(150, 0), zombie(180, 20), zombie(150, 150)
	o.zombies = { a, b, far }
	run(o, 0.6)
	T.assertTrue(a.actor.health < 70 and b.actor.health < 70)
	T.assertEqual(far.actor.health, 70)
end)

T.test('le joueur d abord : la tourelle n est visée que s il est loin ou caché', function()
	local list = { { x = 100, y = 0 } }
	local see = function() return true end
	T.assertTrue(turrets.chooseTarget(list, 0, 0, 90, 0, see) == nil, 'joueur proche')
	T.assertTrue(turrets.chooseTarget(list, 0, 0, 300, 0, see) == nil, 'joueur visible')
	T.assertTrue(turrets.chooseTarget(list, 0, 0, 500, 0, see) == list[1], 'joueur loin')
	T.assertTrue(turrets.chooseTarget(list, 0, 0, 300, 0, function(x) return x == 100 end) == list[1], 'joueur caché')
	T.assertTrue(turrets.chooseTarget(list, -200, 0, 500, 0, see) == nil, 'tourelle trop loin')
	T.assertTrue(turrets.chooseTarget(list, 0, 0, 500, 0, function() return false end) == nil, 'derrière un mur')
end)

T.test('des infectés la détruisent, puis la relâchent', function()
	local o, s = begin()
	deploy()
	s.list[1].angle = 180 -- dos tourné : elle ne tire pas sur eux
	player.x = 900
	local z = zombie(s.list[1].x + 20, 0)
	o.zombies = { z }
	run(o, 0.5)
	T.assertTrue(z.turretTarget == s.list[1])
	T.assertTrue(s.list[1].hp < config.turrets.kinds.mg.hp)
	run(o, 8)
	T.assertEqual(#s.list, 0)
	T.assertTrue(z.turretTarget == nil)
end)

T.test('ferraille : par infecté tué et par vague nettoyée ; rien n est gardé au redémarrage', function()
	local o, s = begin()
	local before = s.scrap
	turrets.onKill(o, zombie(0, 0, 'tank'))
	turrets.onKill(o, { category = 'exploder', selfDestruct = true })
	turrets.onEvent(o, { type = 'wave_end' })
	turrets.onEvent(o, { type = 'wave_end', timeout = true })
	T.assertEqual(s.scrap, before + config.turrets.killScrap.tank + config.turrets.waveScrap)
	o.currentWorldObj = {}
	turrets.update(o, 0.1)
	T.assertEqual(turrets.getState().scrap, config.turrets.startScrap)
	T.assertEqual(#handlers, 1)
end)

T.test('le bandeau dit quoi faire ; les textes existent en français et en anglais', function()
	local o, s = begin()
	T.assertEqual(#turrets.panelLines(), 1)
	local used = {}
	local source = assert(io.open('../../files/scripts/turrets.lua')):read('*a')
	local art = assert(io.open('../../files/textures/world/ds_turrets.txt')):read('*a')
	for key in source:gmatch("'(ds_[%a_]+)'") do
		-- les noms d'images ne sont pas des textes
		if (key:match('^ds_turret_') or key:match('^ds_base_') or key:match('^ds_emitter_line')
			or key:match('^ds_emitter_[rd]e')) and key:sub(-1) ~= '_'
			and not art:find(key .. ' =', 1, true) then used[#used + 1] = key end
	end
	for _, lang in ipairs({ 'fr', 'en' }) do
		local text = assert(io.open('../../files/localization/' .. lang .. '.lua')):read('*a')
		for _, key in ipairs(used) do T.assertTrue(text:find('\t' .. key .. ' = ', 1, true) ~= nil, lang .. ' : ' .. key) end
	end
	turrets.stop()
end)

-- --- La base du « Ravitaillement éloigné » ----------------------------------
local base = require('scripts/base')
local ammo, weapon, health = {}, nil, 100
function player:getWeaponByID(id) return id == 'frag' and weapon or nil end
function player:addWeapon(w) weapon = w ammo.frag = 2 end
function player:getAmmo(id) return ammo[id] or 0 end
function player:setAmmo(id, n) ammo[id] = n end
function player:giveAmmo(id, n) ammo[id] = (ammo[id] or 0) + n end
function player:getHealth() return health end
function player:getMaxHealth() return 100 end
function player:changeHealth(n) health = health + n end
weapons = { instantiate = function(_, id) return { id = id, maxAmmo = 2, setOwner = function() end } end }

local function beginBase()
	turrets.stop()
	player.x, player.y, player.view, wall, free = 0, 0, 0, false, true
	ammo, weapon, health, messages = {}, nil, 100, {}
	local o = owner()
	o.scavenge = {}
	turrets.update(o, 0.05)
	return o, turrets.getState()
end

local function at(s, kind)
	local station = base.station(s.base, kind)
	player.x, player.y = station.x, station.y
end

T.test('Ravitaillement éloigné : une base autour du départ, sur toute carte', function()
	local o, s = beginBase()
	T.assertEqual(#s.base.segments, 32, 'la grande enceinte au départ')
	T.assertEqual(s.scrap, config.supplies.startScrap)
	T.assertEqual(s.stock.mg, 1)
	T.assertEqual(#s.base.pads, 12)
	T.assertEqual(s.bench.y, -92)
	o.currentMapID = 'antidote'
	turrets.update(o, 0.05)
	T.assertTrue(turrets.getState() ~= nil)
	o.scavenge = nil
	turrets.update(o, 0.05)
	T.assertTrue(turrets.getState() == nil)
end)

local function doors(b, half)
	local n = 0
	for _, s in ipairs(b.segments) do
		if s.layer == half and s.door then n = n + 1 end
	end
	return n
end

local function segment(s, half, side, along)
	for _, w in ipairs(s.base.segments) do
		if w.layer == half and w.side == side and w.along == along then return w end
	end
end

local function closed(b)
	for degrees = 0, 359 do
		local x, y = math.cos(math.rad(degrees + .3)) * 500, math.sin(math.rad(degrees + .3)) * 500
		local step = degrees % 90
		if step <= 44 or step >= 46 then T.assertTrue(base.walled(b, x, y, 0, 0), 'angle ' .. degrees) end
	end
end

T.test('trois lignes achetées l une après l autre, fermées, avec leurs portes', function()
	local o, s = beginBase()
	local b = s.base
	closed(b)
	T.assertEqual(doors(b, b.half), 4)
	at(s, 'bench')
	s.scrap = 500
	turrets.keyPress('t')
	while turrets.SHOP[s.shop] ~= 'line' do turrets.keyPress('y') end
	turrets.keyPress('u')
	T.assertEqual(b.lines, 2)
	T.assertEqual(#b.segments, 40)
	T.assertEqual(doors(b, b.inner), 2)
	turrets.keyPress('u')
	T.assertEqual(#b.segments, 52)
	T.assertEqual(doors(b, b.middle), 4)
	T.assertEqual(s.scrap, 500 - config.turrets.base.linePrice[1] - config.turrets.base.linePrice[2])
	turrets.keyPress('u')
	T.assertEqual(b.lines, 3, 'pas de quatrième')
	closed(b)
	local north = base.route(b, 10, -400, 0, 0)
	T.assertTrue(north.wall.layer == b.half and north.y < -b.half)
	T.assertTrue(base.route(b, -30, -230, 0, 0).wall.layer == b.middle, 'entré : la ligne suivante')
	T.assertTrue(base.route(b, -30, -120, 0, 0).wall.layer == b.inner)
	T.assertTrue(base.route(b, 0, -40, 0, 0) == nil, 'devant l émetteur')
	T.assertTrue(base.route(b, -400, 0, -420, 0) == nil, 'joueur dehors, rien entre eux')
	T.assertTrue(base.route(b, -30, -40, 0, -400).wall.layer == b.inner, 'du dedans vers le dehors')
	T.assertEqual(base.route(b, 10, -300, 0, 0).x, base.route(b, 12, -300, 0, 0).x, 'cible partagée')
end)

T.test('une brèche voisine est empruntée au lieu de frapper', function()
	local o, s = beginBase()
	local b = s.base
	segment(s, b.half, 'n', -99).hp = 0
	local way = base.route(b, -33, -400, 0, 0)
	T.assertTrue(way.waypoint and way.wall == nil)
	T.assertEqual(way.x, -99)
	T.assertTrue(way.y < -b.half, 'd abord en face')
	local through = base.route(b, way.x, way.y, 0, 0)
	T.assertTrue(through.waypoint and through.y > -b.half, 'puis au travers')
	T.assertTrue(base.route(b, -400, 0, 0, 0).wall ~= nil, 'les autres côtés tiennent')
end)

T.test('la nuit : l émetteur d abord, le joueur s il est proche ou vient de blesser', function()
	local o, s = beginBase()
	local b = s.base
	local z = zombie(40, -40)
	o.zombies = { z }
	player.x, player.y = 500, 0
	run(o, 0.5)
	T.assertTrue(z.turretTarget.emitter == b.emitter)
	player.x, player.y = 50, -40
	run(o, 0.5)
	T.assertTrue(z.turretTarget == nil, 'joueur proche : il le chasse')
	player.x, player.y = 500, 0
	z.actor.x, z.actor.y = 0, -400
	run(o, 0.5)
	T.assertTrue(z.turretTarget.wall ~= nil)
	z.actor.health = 50
	run(o, 0.5)
	T.assertTrue(z.turretTarget == nil or z.turretTarget.wall ~= nil, 'provoqué à plus de 360 px : non')
	player.x, player.y = 0, -440
	z.actor.health = 40
	run(o, 0.5)
	T.assertTrue(z.turretTarget == nil, 'blessé, joueur à portée')
	player.x, player.y = 500, 0
	z.actor.x, z.actor.y, z.ambient = 40, -40, true
	run(o, 6)
	T.assertTrue(z.turretTarget == nil or z.turretTarget.emitter == nil, 'les gardes du jour ne visent pas l émetteur')
end)

T.test('les infectés abattent l émetteur : la partie est perdue, une seule fois', function()
	local o, s = beginBase()
	local b, lost = s.base, 0
	o.onEmitterLost = function() lost = lost + 1 end
	o.director = { notes = 0, noteActivity = function(d) d.notes = d.notes + 1 end }
	player.x, player.y = 500, 0
	o.zombies = { zombie(40, 0, 'tank'), zombie(-40, 0, 'tank'), zombie(0, 40, 'tank') }
	run(o, 1)
	T.assertTrue(b.emitter.hp < config.emitter.hp)
	T.assertTrue(o.director.notes > 0, 'une base attaquée n est pas une vague à l arrêt')
	run(o, 12)
	T.assertEqual(b.emitter.hp, 0)
	T.assertEqual(lost, 1)
	T.assertTrue(o.zombies[1].turretTarget == nil or o.zombies[1].turretTarget.emitter == nil)
end)

T.test('réparer l émetteur avec U, contre de la ferraille', function()
	local o, s = beginBase()
	base.damageEmitter(s.base, 900)
	player.x, player.y = 0, 40
	s.scrap = 100
	turrets.update(o, 0.01)
	T.assertEqual(turrets.prompts()[1].rows[1][1], 'U')
	turrets.keyPress('u')
	T.assertEqual(s.base.emitter.hp, config.emitter.hp - 900 + config.emitter.repairAmount)
	T.assertEqual(s.scrap, 100 - config.emitter.repairPrice)
end)

T.test('les infectés abattent la barrière puis passent ; on la répare et on l améliore', function()
	local o, s = beginBase()
	local z = zombie(-99, -282)
	o.zombies = { z }
	player.x, player.y = 600, 0
	run(o, 0.5)
	local wall = z.turretTarget.wall
	T.assertTrue(wall.hp < config.turrets.base.wallHp[1])
	run(o, 25)
	T.assertTrue(wall.hp <= 0)
	T.assertTrue(z.turretTarget.waypoint, 'la brèche')
	o.zombies = {}
	player.x, player.y = 0, 0
	at(s, 'bench')
	s.scrap, s.shop = 300, 4
	use()
	T.assertEqual(wall.hp, config.turrets.base.wallHp[1])
	T.assertEqual(s.scrap, 300 - config.turrets.base.repairPrice)
	turrets.keyPress('y') -- nouvelle ligne
	turrets.keyPress('y') -- barrières
	turrets.keyPress('u')
	T.assertEqual(s.base.wallLevel, 2)
	T.assertEqual(wall.hp, config.turrets.base.wallHp[2])
	turrets.keyPress('y') -- réserves
	turrets.keyPress('u')
	T.assertEqual(base.capacity(s.base, 'grenade'), config.turrets.base.capacity.grenade[2])
	turrets.keyPress('y') -- retour aux kits
	T.assertEqual(s.shop, 1)
	T.assertEqual(s.selected, 1)
end)

T.test('corps physiques : murs et portes, posés seulement sur une place libre', function()
	local barriers = require('scripts/barriers')
	local made = {}
	love.physics = {
		newBody = function(world, x, y)
			local body = { x = x, y = y }
			function body:destroy() self.gone = true end
			function body:isDestroyed() return self.gone == true end
			made[#made + 1] = body
			return body
		end,
		newRectangleShape = function(w, h) return { w = w, h = h } end,
		newFixture = function(body)
			local f = {}
			function f:setFilterData(category, mask) body.category, body.mask = category, mask end
			function f:setUserData(data) body.data = data end
			return f
		end,
	}
	local o, s = beginBase()
	local b, world = s.base, {}
	local actors = { { x = 0, y = 0, r = 16, player = true }, { x = -99, y = -264, r = 12 } }
	base.buildLine(b)
	local function sync() return barriers.sync(world, base.rects(b, {}), function() return actors end) end
	T.assertEqual(sync(), 39, '40 tronçons et l émetteur, moins les deux places occupées')
	actors = { { x = -33, y = -264, r = 16, player = true } } -- dans la porte nord
	T.assertEqual(sync(), 41, 'le joueur ne gêne pas une porte')
	for _, body in ipairs(made) do
		local door = body.data.P_MASK == barriers.MASK_DOOR
		T.assertEqual(body.mask, door and 4 or 6)
		T.assertEqual(body.data.P_CATEGORY, body.category)
		-- Filtre de Box2D avec les catégories et masques réels du jeu : player_controller.lua
		-- (catégorie PLAYER+NPC+BULLET_HITABLE+PHYSICS_IMPACTABLE) et actors/goon.lua.
		local function hits(category, mask)
			return bit.band(mask, body.category) ~= 0 and bit.band(body.mask, category) ~= 0
		end
		T.assertEqual(hits(2 + 4 + 2048 + 16384, 1 + 4 + 64 + 256), not door, 'le joueur passe les portes, pas les murs')
		T.assertEqual(hits(4 + 2048, 1 + 4 + 64 + 256 + 128 + 16384), true, 'les infectés ne passent nulle part')
	end
	segment(s, b.half, 'n', -99).hp = 0
	T.assertEqual(sync(), 40, 'brèche')
	barriers.clear()
	for _, body in ipairs(made) do T.assertTrue(body.gone) end
	love.physics = nil
end)

T.test('un emplacement de tourelle par rue, à l écart des postes', function()
	local o, s = beginBase()
	T.assertEqual(#s.base.pads, 12)
	for _, p in ipairs(s.base.pads) do
		for _, station in ipairs(s.base.stations) do
			local d = math.sqrt((p.x - station.x) ^ 2 + (p.y - station.y) ^ 2)
			T.assertTrue(d > config.turrets.base.stationReach, station.kind)
		end
	end
end)

T.test('grenades en nombre limité : prises au râtelier, jamais au-delà du maximum, rachetées', function()
	local o, s = beginBase()
	at(s, 'grenade')
	T.assertEqual(s.base.stock.grenade, 2)
	turrets.keyPress('u')
	T.assertEqual(ammo.frag, 1)
	turrets.keyPress('u')
	T.assertEqual(ammo.frag, 2)
	T.assertEqual(s.base.stock.grenade, 0)
	s.scrap = config.turrets.base.supplyPrice.grenade
	turrets.keyPress('u')
	T.assertEqual(s.base.stock.grenade, 1)
	T.assertEqual(s.scrap, 0)
	turrets.keyPress('u') -- déjà deux sur soi
	T.assertEqual(ammo.frag, 2)
	T.assertEqual(s.base.stock.grenade, 1)
	turrets.onEvent(o, { type = 'wave_end' })
	T.assertEqual(s.base.stock.grenade, 2)
end)

T.test('munitions et soins au poste', function()
	local o, s = beginBase()
	at(s, 'med')
	turrets.keyPress('u')
	T.assertEqual(s.base.stock.med, 1)
	health = 30
	turrets.keyPress('u')
	T.assertEqual(health, 70)
	T.assertEqual(s.base.stock.med, 0)
	at(s, 'ammo')
	turrets.keyPress('u')
	T.assertEqual(ammo[config.ammo.pistolAmmoID], config.turrets.base.ammoPistol)
	T.assertEqual(#turrets.panelLines(), 2) -- avec l'émetteur
	at(s, 'grenade')
	T.assertEqual(turrets.prompts()[1].rows[1][1], 'U')
end)

T.test('une tourelle posée près d un emplacement s y cale', function()
	local o, s = beginBase()
	player.x, player.y = 20, -220
	deploy()
	T.assertEqual(s.list[1].x, 48)
	T.assertEqual(s.list[1].y, -220)
	turrets.stop()
end)

T.test('réparer : la tourelle abîmée, le tronçon voisin, avec leur prix', function()
	local o, s = beginBase()
	player.x, player.y = 0, 40
	deploy()
	local turret = s.list[1]
	turrets.damage(turret, 30)
	T.assertTrue(turrets.underAttack())
	player.x, player.y = turret.x, turret.y
	s.scrap = 50
	use()
	T.assertEqual(turret.hp, config.turrets.kinds.mg.hp)
	T.assertEqual(s.scrap, 50 - config.supplies.repairPrice)
	local segment = s.base.segments[2]
	segment.hp = 0 -- la porte nord
	player.x, player.y = segment.x, segment.y + 20
	local prompt = turrets.prompts()[1]
	T.assertEqual(prompt.rows[1][1], 'U', 'la touche est affichée sur la barrière')
	turrets.keyPress('u')
	T.assertEqual(segment.hp, config.turrets.base.wallHp[1])
	T.assertEqual(s.scrap, 50 - config.supplies.repairPrice - config.turrets.base.wallRepairPrice)
end)

T.test('les invites sont des éléments du jeu, retirés avec les tourelles', function()
	local o, s = beginBase()
	fake_gui.created = {}
	at(s, 'bench')
	s.scrap = 500
	turrets.keyPress('t')
	turrets.update(o, 0.01)
	local shown = {}
	for _, e in ipairs(fake_gui.live()) do if e.binding then shown[#shown + 1] = e.binding end end
	T.assertEqual(table.concat(shown), 'UYESC')
	T.assertEqual(#turrets.prompts()[1].rows, 8, 'titre, trois tourelles, rôle, achat, suivant, fermer')
	free = false
	turrets.update(o, 0.01)
	T.assertEqual(#fake_gui.live(), 0, 'pendant une fenêtre')
	free = true
	turrets.update(o, 0.01)
	turrets.stop()
	T.assertEqual(#fake_gui.live(), 0)
end)

T.test('sans avant-poste : rien en terrain libre ; T ouvre le choix, T pose', function()
	local o, s = begin()
	turrets.update(o, 0.01)
	T.assertEqual(#turrets.prompts(), 0)
	T.assertTrue(s.ghost == nil)
	turrets.keyPress('t')
	turrets.update(o, 0.01)
	T.assertEqual(s.ghost.kind, 'mg')
	local prompt = turrets.prompts()[1]
	T.assertTrue(prompt.below, 'sous Sean')
	T.assertTrue(prompt.bottomY >= player.y)
	for _, line in ipairs(turrets.panelLines()) do T.assertTrue(line.key == nil) end
	player.x = turrets.CLOSE_DISTANCE + 1
	turrets.update(o, 0.01)
	T.assertTrue(s.menu == nil and s.ghost == nil, 'éloigné : refermé')
	T.assertEqual(#turrets.prompts(), 0)
	turrets.stop()
end)

T.test('le choix se ferme : éloignement, Échap, cinématique ou fenêtre, mort, abri, drone', function()
	local o, s = begin()
	local causes = {
		function() T.assertTrue(turrets.keyPress('escape')) end,
		function() free = false end,
		function() o.playerDead = true end,
		function() o.sheltered = true end,
		function() player.getState = function() return { id = 'player_viewing_camera' } end end,
		function() player.x = 500 end,
	}
	for i, cause in ipairs(causes) do
		turrets.keyPress('t')
		T.assertTrue(s.menu ~= nil, 'ouvert ' .. i)
		cause()
		turrets.update(o, 0.01)
		T.assertTrue(s.menu == nil, 'fermé ' .. i)
		free, o.playerDead, o.sheltered, player.getState, player.x = true, nil, nil, nil, 0
	end
	T.assertFalse(turrets.keyPress('escape'), 'rien à fermer : Échap reste au jeu')
	player.getState = function() return { id = 'player_viewing_camera' } end
	T.assertFalse(turrets.keyPress('t'), 'en vol de drone')
	T.assertEqual(#turrets.prompts(), 0)
	player.getState = nil
	turrets.stop()
end)

T.test('à côté d une tourelle ou de l établi : une invite, T ouvre, s éloigner referme', function()
	local o, s = begin()
	deploy()
	local function labels()
		local out = {}
		for _, r in ipairs(turrets.prompts()[1].rows) do out[#out + 1] = tostring(r[1]) .. ':' .. r[2] end
		return table.concat(out, '|')
	end
	T.assertEqual(labels(), 'T:Turret')
	turrets.keyPress('t')
	T.assertEqual(s.menu.kind, 'turret')
	T.assertTrue(labels():find('No Machine gun kit left', 1, true) ~= nil)
	T.assertTrue(labels():find('Buy one at the workbench: 8 scrap', 1, true) ~= nil or config.turrets.price.mg ~= 8)
	T.assertTrue(labels():find('Workbench: ', 1, true) ~= nil, 'où aller')
	player.x = -200
	turrets.update(o, 0.01)
	T.assertTrue(s.menu == nil)
	player.x, player.y = s.bench.x, s.bench.y
	T.assertEqual(labels(), 'T:Workbench')
	turrets.keyPress('t')
	T.assertEqual(s.menu.kind, 'bench')
	turrets.keyPress('t')
	T.assertTrue(s.menu == nil, 'T referme l établi')
	turrets.stop()
end)

T.test('manette : croix haut ouvre et pose, gauche-droite change, A dépense, B ferme', function()
	local o, s = begin()
	for _, button in ipairs({ 'a', 'b', 'dpleft', 'dpright', 'x', 'y' }) do
		T.assertFalse(turrets.padPress(button), 'fermé : ' .. button)
	end
	objectSelector = { getCurrentInteractableObject = function() return {} end }
	T.assertFalse(turrets.padPress('dpup'), 'un objet du jeu à portée : croix haut reste au jeu')
	objectSelector = nil
	interactionController = { getComboBox = function() return {} end }
	T.assertFalse(turrets.padPress('dpup'))
	interactionController = nil
	T.assertTrue(turrets.padPress('dpup'))
	T.assertTrue(turrets.padPress('dpright'))
	T.assertEqual(s.selected, 2)
	T.assertTrue(turrets.padPress('dpleft'))
	T.assertTrue(turrets.padPress('b'))
	T.assertTrue(s.menu == nil)
	s.selected = 1
	T.assertTrue(turrets.padPress('dpup'))
	T.assertTrue(turrets.padPress('dpup'))
	T.assertEqual(#s.list, 1)
	T.assertTrue(handlers[1].onJoyPress(handlers[1], 'dpup'), 'branché')
	turrets.stop()
end)

T.test('une tourelle vaut un tour : chère, et une seule par vague', function()
	local o, s = beginBase()
	at(s, 'bench')
	s.scrap = 1000
	use()
	turrets.keyPress('u')
	T.assertEqual(s.stock.mg, 2)
	T.assertEqual(s.scrap, 1000 - config.supplies.price.mg)
	turrets.onEvent(o, { type = 'wave_end' })
	turrets.keyPress('u')
	T.assertEqual(s.stock.mg, 3)
end)

T.test('cocktails Molotov au poste, impulsion de l émetteur une fois par vague', function()
	local o, s = beginBase()
	at(s, 'molotov')
	turrets.keyPress('u')
	T.assertEqual(ammo.molotov, 1)
	T.assertEqual(s.base.stock.molotov, 1)
	local stunned = 0
	local anim = require('scripts/zombie_anim')
	local stun = anim.stun
	anim.stun = function() stunned = stunned + 1 end
	o.zombies = { zombie(100, 0), zombie(400, 0) }
	player.x, player.y = 0, 40
	turrets.keyPress('u')
	turrets.keyPress('u')
	T.assertEqual(stunned, 1)
	turrets.onEvent(o, { type = 'wave_end' })
	turrets.keyPress('u')
	T.assertEqual(stunned, 2)
	anim.stun = stun
end)

T.test('aperçu fantôme : vraie zone, coupée par les murs, sans recalcul à chaque image', function()
	local preview = require('scripts/turret_preview')
	preview.reset()
	local casts = 0
	local function clear(_, _, x2) casts = casts + 1 return x2 < 100 end
	local points = preview.zone('mg', 0, 0, 0, 200, 60, clear, 1)
	T.assertEqual(#points, 2 + 2 * (preview.RAYS + 1))
	for i = 3, #points, 2 do T.assertTrue(points[i] < 100, 'arrêtée au mur') end
	local before = casts
	T.assertTrue(before <= (preview.RAYS + 1) * (preview.STEPS + 1))
	T.assertTrue(preview.zone('mg', 1, 1, 1, 200, 60, clear, 2) == points)
	T.assertTrue(preview.zone('mg', 40, 0, 0, 200, 60, clear, 1.1) == points, 'au plus toutes les 0,2 s')
	T.assertEqual(casts, before)

	local o, s = beginBase()
	T.assertTrue(s.ghost == nil, 'rien tant que le choix est fermé')
	turrets.keyPress('t')
	turrets.keyPress('y')
	turrets.update(o, 0.05)
	T.assertEqual(s.ghost.kind, 'blast')
	T.assertEqual(s.ghost.radius, config.turrets.kinds.blast.radius)
	T.assertTrue(s.ghost.blocked, 'pas de kit de ce type')
	turrets.keyPress('escape')
	turrets.update(o, 0.05)
	T.assertTrue(s.ghost == nil)
end)

T.test('API : base, attaque, ferraille', function()
	local o, s = beginBase()
	local x, y, half = turrets.basePosition()
	T.assertEqual(x, 0)
	T.assertEqual(half, config.turrets.base.half)
	T.assertFalse(turrets.underAttack())
	T.assertEqual(turrets.addScrap(5), config.supplies.startScrap + 5)
	T.assertEqual(turrets.addScrap(-1000), 0)
	T.assertEqual(turrets.getScrap(), 0)
	turrets.stop()
	T.assertTrue(turrets.basePosition() == nil and turrets.getScrap() == nil and turrets.addScrap(1) == nil)
end)

local function keys()
	local list = {}
	for _, prompt in ipairs(turrets.prompts()) do
		for _, row in ipairs(prompt.rows) do if row[1] then list[#list + 1] = row[1] end end
	end
	return table.concat(list)
end

T.test('une touche n est affichée que si l appui a un effet', function()
	local o, s = beginBase()
	T.assertEqual(keys(), 'U', 'à côté de l émetteur : l impulsion')
	s.pulsed = true
	T.assertEqual(keys(), '', 'déjà utilisée : aucun rappel')
	player.x, player.y, player.view = 0, -90, 270 -- face à un emplacement
	T.assertEqual(keys(), 'T', 'l invite seule')
	turrets.keyPress('t')
	T.assertEqual(keys(), 'TYEsc')
	s.stock.mg = 0
	T.assertEqual(keys(), 'YEsc', 'sans kit : on peut encore changer de type')
	s.stock.mg = 1
	free = false
	T.assertEqual(keys(), '', 'pendant une fenêtre')
	free = true
	deploy()
	T.assertEqual(keys(), 'T')
	turrets.keyPress('t')
	T.assertEqual(keys(), 'Esc', 'même visée, rien à réorienter ni à améliorer')
	player.view = 0
	T.assertEqual(keys(), 'TEsc')
	s.list[1].hp, s.scrap = 5, 0
	T.assertEqual(keys(), 'TEsc', 'sans ferraille, pas de réparation')
	s.scrap = config.supplies.repairPrice
	T.assertEqual(keys(), 'TUEsc')
	at(s, 'bench')
	s.scrap = 0
	turrets.keyPress('t')
	T.assertEqual(keys(), 'YEsc', 'trop cher : pas de U')
	s.scrap = 200
	T.assertEqual(keys(), 'UYEsc')
	at(s, 'med')
	T.assertEqual(keys(), '', 'en pleine santé')
	health = 30
	T.assertEqual(keys(), 'U')
	s.base.stock.med, s.scrap = 0, 0
	T.assertEqual(keys(), '', 'poste vide et pas de quoi racheter')
	turrets.stop()
end)

T.test('quand l action est impossible, une ligne dit pourquoi', function()
	local o, s = beginBase()
	local function reason()
		local out = {}
		for _, prompt in ipairs(turrets.prompts()) do
			for _, row in ipairs(prompt.rows) do if not row[1] then out[#out + 1] = row[2] end end
		end
		return table.concat(out, '|')
	end
	player.x, player.y, player.view = 0, -90, 270
	s.stock.mg = 0
	turrets.keyPress('t')
	T.assertTrue(reason():find('No Machine gun kit left', 1, true) ~= nil, 'sans kit')
	at(s, 'bench')
	s.scrap = 0
	turrets.keyPress('t')
	T.assertTrue(reason():find('You have 0', 1, true) ~= nil, 'trop cher')
	at(s, 'med')
	T.assertTrue(reason() ~= '', 'pleine santé')
	health, s.base.stock.med = 30, 0
	T.assertTrue(reason() ~= '', 'poste vide')
	turrets.stop()
end)

T.test('les invites restent entières à l écran et changent de côté au besoin', function()
	local key_prompts = require('scripts/key_prompts')
	local group = key_prompts.new('essai')
	camera = { x = 0, y = 0, scaleX = 1 }
	fake_gui.created = {}
	local long = string.rep('x', 60)
	group:show({ { x = 1900, y = 1070, bottomY = 1070, below = true, under = 50, above = 30, rows = { { 'T', long } } } })
	local e = fake_gui.live()[1]
	T.assertTrue(e.x >= 0 and e.x + e.w <= 1920, 'en largeur')
	T.assertTrue(e.y + e.h <= 1070, 'passé au-dessus')
	group:show({ { x = 5, y = 5, bottomY = 5, above = 30, under = 50, rows = { { false, long } } } })
	e = fake_gui.live()[1]
	T.assertTrue(e.x >= 0 and e.y >= 5, 'passé au-dessous')
	group:clear()
	camera = nil
end)

T.test('les images passent sous la lumière du jeu et le HUD est déposé puis retiré', function()
	local added, previousRenderer, previousLove = {}, priorityRenderer, love
	priorityRenderer = { add = function(_, object, depth) added[#added + 1] = depth end, remove = function() end }
	local o = begin()
	local hud_overlay = require('scripts/hud_overlay')
	T.assertEqual(hud_overlay.panels.base, turrets.panelLines)
	T.assertTrue(turrets.LIT_DEPTH < game.MAIN_FRAMEBUFFER_PRIORITY + 1000000)
	local found = false
	for _, depth in ipairs(added) do if depth == turrets.LIT_DEPTH then found = true end end
	T.assertTrue(found)
	turrets.stop()
	T.assertTrue(hud_overlay.panels.base == nil)
	priorityRenderer, love = previousRenderer, previousLove
end)

T.test('chaque modèle a sa base et sa tête à chacun des niveaux', function()
	local art = assert(io.open('../../files/textures/world/ds_turrets.txt')):read('*a')
	for _, kind in ipairs(turrets.KINDS) do
		for level = 1, config.turrets.maxLevel do
			for _, part in ipairs({ 'base', 'head' }) do
				local name = string.format('ds_turret_%s_%s_%d =', part, kind, level)
				T.assertTrue(art:find(name, 1, true) ~= nil, name)
			end
		end
	end
end)

-- ---------------------------------------------------------------------------
-- La base dans la sauvegarde du jeu (scripts/base_save.lua)
-- ---------------------------------------------------------------------------
local base_save = require('scripts/base_save')
local far_days = require('scripts/far_days')
local wave_director = require('scripts/wave_director')

--- Ce que bitser sait écrire sans classe inscrite ; le vrai bitser du jeu si le code est là.
local function written(value)
	local function check(v)
		local kind = type(v)
		if kind == 'table' then
			assert(getmetatable(v) == nil, 'métatable')
			for k, item in pairs(v) do check(k) check(item) end
		else
			assert(kind == 'number' or kind == 'string' or kind == 'boolean', kind)
		end
	end
	check(value)
	local chunk = loadfile('../../../_reference/game_extracted/engine/bitser.lua')
	if chunk then
		local bitser = chunk()
		return bitser.loads(bitser.dumps(value))
	end
	local function copy(v)
		if type(v) ~= 'table' then return v end
		local out = {}
		for k, item in pairs(v) do out[k] = copy(item) end
		return out
	end
	return copy(value)
end

local function supplied()
	base_save.forget()
	local o, s = beginBase()
	o.features = { scavenge = true }
	o.director = wave_director.new(config.waves, function() return 0.5 end)
	o.director:start()
	return o, s
end

local function reload(o, data)
	turrets.stop()
	base_save.stash(written({ ds_outpost = data }))
	local o2 = owner()
	o2.scavenge, o2.features = {}, { scavenge = true }
	o2.director = wave_director.new(config.waves, function() return 0.5 end)
	o2.director:start()
	return o2
end

local function find(b, layer, side, along)
	for _, s in ipairs(b.segments) do
		if s.layer == layer and s.side == side and s.along == along then return s end
	end
end

T.test('sauvegarde : lignes, PV, tourelles, ferraille, stocks et achats repris', function()
	local o, s = supplied()
	local b = s.base
	b.wallLevel, b.storeLevel = 2, 2
	for _, w in ipairs(b.segments) do w.hp = config.turrets.base.wallHp[2] end
	base.buildLine(b)
	base.buildLine(b)
	local hurtWall, fallen = b.segments[3], b.segments[#b.segments]
	hurtWall.hp, fallen.hp = 17, 0
	b.emitter.hp = 420
	b.stock.molotov, b.stock.ammo, b.stock.grenade, b.stock.med = 5, 1, 0, 2
	s.scrap, s.kits, s.pulsed, s.nextID, s.selected, s.shop = 333, 1, true, 4, 2, 5
	s.stock.mg, s.stock.blast, s.stock.scan = 0, 2, 1
	s.list = { { id = 4, kind = 'blast', level = 3, x = 12, y = -40, angle = 135, head = 90, hp = 61, ammo = 2,
		cooldown = 0, shake = 0.2 },
		{ id = 5, kind = 'mg', level = 1, x = 60, y = -40, angle = 0, head = 0, hp = 60 } } -- d'avant les munitions
	local count = #b.segments
	local data = base_save.capture(o)
	local o2 = reload(o, data)
	turrets.update(o2, 0.05)
	local r = turrets.getState()
	T.assertEqual(r.base.lines, 3)
	T.assertEqual(#r.base.segments, count)
	T.assertEqual(r.base.wallLevel, 2)
	T.assertEqual(r.base.storeLevel, 2)
	T.assertEqual(find(r.base, hurtWall.layer, hurtWall.side, hurtWall.along).hp, 17)
	T.assertEqual(find(r.base, fallen.layer, fallen.side, fallen.along).hp, 0)
	T.assertEqual(r.base.emitter.hp, 420)
	T.assertEqual(r.base.stock.molotov, 5)
	T.assertEqual(r.base.stock.ammo, 1)
	T.assertEqual(r.base.stock.grenade, 0)
	T.assertEqual(r.scrap, 333)
	T.assertEqual(r.kits, 1)
	T.assertEqual(r.pulsed, true)
	T.assertEqual(r.selected, 2)
	T.assertEqual(r.stock.blast, 2)
	T.assertEqual(r.stock.mg, 0)
	local t = r.list[1]
	T.assertEqual(t.kind, 'blast')
	T.assertEqual(t.level, 3)
	T.assertEqual(t.angle, 135)
	T.assertEqual(t.hp, 61)
	T.assertEqual(t.ammo, 2)
	T.assertEqual(t.x, 12)
	T.assertEqual(r.bench.y, b.y - 92)
	player.x, player.y, r.stock.mg = r.list[2].x, r.list[2].y, 0
	o2.zombies = { zombie(200, -40) }
	run(o2, 0.7)
	T.assertEqual(r.list[2].ammo, config.turrets.kinds.mg.ammo - 1, 'ancienne sauvegarde : elle part pleine')
end)

T.test('sauvegarde : la nuit garde son compte, les infectés rechargés rejoignent la vague', function()
	local o = supplied()
	local d = o.director
	d.wave, d.state, d.score, d.wavesCompleted = 3, wave_director.STATE.SPAWNING, 900, 2
	d.queue = { 'normal', 'tank' }
	d.aliveByCategory.normal, d.aliveByCategory.sprinter, d.alive = 2, 1, 3
	d.totalKills.normal = 40
	local o2 = reload(o, base_save.capture(o))
	-- Deux des trois infectés vivants sont rendus par le jeu, plus un garde de la carte.
	o2.zombies = { { category = 'normal', converted = true }, { category = 'normal', converted = true },
		{ category = 'exploder', converted = true } }
	T.assertTrue(base_save.applyDirector(o2))
	local r = o2.director
	T.assertEqual(r.wave, 3)
	T.assertEqual(r.state, wave_director.STATE.SPAWNING)
	T.assertEqual(r.score, 900)
	T.assertEqual(r.totalKills.normal, 40)
	T.assertEqual(r.alive, 2)
	T.assertEqual(#r.queue, 3, 'le coureur perdu revient dans la file')
	T.assertEqual(o2.zombies[1].wave, 3)
	T.assertTrue(o2.zombies[1].converted == nil)
	T.assertTrue(o2.zombies[3].converted)
	T.assertFalse(base_save.applyDirector(o2), 'une seule fois')
end)

T.test('sauvegarde : le jour, son temps restant et la nuit préparée', function()
	local o = supplied()
	local d = o.director
	d.wave, d.state, d.timer = 2, wave_director.STATE.INTERMISSION, 95
	d.plan = { wave = 3, queue = { 'normal', 'normal' } }
	local o2 = reload(o, base_save.capture(o))
	base_save.applyDirector(o2)
	local r = o2.director
	T.assertEqual(r.wave, 2)
	T.assertEqual(r.timer, 95)
	T.assertEqual(r.plan.wave, 3)
	T.assertEqual(#r.plan.queue, 2)
	local days = { directions = {} }
	o2.director.timer = 180
	base_save.applyDays(o2, days, far_days.DIRECTIONS)
	T.assertEqual(r.timer, 95, 'la durée du premier jour ne l\'emporte pas')
end)

T.test('sauvegarde : ancienne, sans le mode ou autre carte : partie neuve ; re-sauvée avant reprise : rien de perdu', function()
	local o, s = supplied()
	s.scrap = 777
	local data = base_save.capture(o)
	local o2 = reload(o, data)
	T.assertEqual(base_save.capture(o2).turrets.scrap, 777)
	base_save.stash({})
	T.assertFalse(base_save.applyDirector(o2))
	turrets.update(o2, 0.05)
	T.assertEqual(turrets.getState().scrap, config.supplies.startScrap)
	o2 = reload(o, data)
	o2.currentMapID = 'antidote'
	turrets.update(o2, 0.05)
	T.assertEqual(turrets.getState().scrap, config.supplies.startScrap)
	o2.features.scavenge = false
	T.assertTrue(base_save.capture(o2) == nil)
	base_save.forget()
end)

T.test('sauvegarde : une seule clé ajoutée par hook.call(\'saveGame\'), inscrit une fois', function()
	local o = supplied()
	local previous, added = hook, {}
	hook = { add = function(category, name, f) added[#added + 1] = { category, name, f } end }
	base_save.install(o)
	base_save.install(o)
	hook = previous
	T.assertEqual(#added, 1)
	T.assertEqual(added[1][1], 'saveGame')
	local save = { world = 1 }
	added[1][3](save)
	T.assertEqual(save.ds_outpost.version, 1)
	o.modeActive, save = false, {}
	added[1][3](save)
	T.assertTrue(next(save) == nil)
	turrets.stop()
end)

T.run()
T.test('tourelle offerte (SOURDINE) : ni établi, ni ferraille, un seul kit, la pose marche', function()
	turrets.stop()
	local o = owner()
	o.currentMapID, o.mode, o.turretGift = 'sourdine_3', 'zombie', { mg = 1 }
	player.x, player.y, player.view = 0, 0, 0
	turrets.update(o, 0.1)
	local state = turrets.getState()
	T.assertEqual(state.bench, nil)
	T.assertEqual(state.stock.mg, 1)
	T.assertEqual(state.stock.blast, 0)
	T.assertEqual(#turrets.panelLines(), 0)
	T.assertTrue(turrets.keyPress('t'))
	turrets.update(o, 0.1)
	T.assertTrue(turrets.keyPress('t'))
	T.assertEqual(#state.list, 1)
	turrets.update(o, 0.1)
	turrets.stop()
end)

os.exit(T.failCount == 0 and 0 or 1)
