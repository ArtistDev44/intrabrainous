-- DEAD SIGNAL — relevé des infectés qui changent de place d'un coup (scripts/jump_watch.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local log = require('scripts/log')
local written = {}
log.write = function(text) written[#written + 1] = text log.noteError(text) end
local pace = require('scripts/pace')
local watch = require('scripts/jump_watch')

local DT = 1 / 100
_G.camera = { getViewBox = function() return 0, 0, 1000, 600 end }
_G.getPlayerActor = function() return {} end

local function scene(...)
	watch.reset()
	pace.reset()
	written, log.errors = {}, {}
	_G.game = { worldObject = {} }
	local owner = { mode = 'global', zombies = {}, sees = true, getPlayerPos = function() return 500, 300 end }
	function owner:playerSeesPoint() return self.sees end
	for i, x in ipairs({ ... }) do
		local npc = { x = x, y = 100 + 50 * i, getState = function() return { id = 'goon_alert' } end }
		owner.zombies[i] = { actor = npc, category = 'normal' }
	end
	return owner, owner.zombies[1] and owner.zombies[1].actor
end

local function run(owner, images, each)
	for i = 1, images do
		if each then each(i) end
		watch.update(owner, DT)
	end
end

T.test('marche, bond et longue image : aucun saut', function()
	local owner, npc = scene(100)
	run(owner, 200, function() npc.x = npc.x + 570 * DT end) -- le plongeon le plus vif
	npc.x = npc.x - 200 * 0.1
	watch.update(owner, 0.1)
	local lines, total = watch.report()
	T.assertEqual(#lines, 0)
	T.assertEqual(total, 0)
end)

T.test('un saut à l\'écran : une ligne, sa distance, l\'état et ce que faisait le mod', function()
	local owner, npc = scene(480)
	npc.y = 300
	run(owner, 20)
	-- la prise lâchée d'avant le 30/12/2026 : trois pas de 12 px et plus
	run(owner, 3, function() npc.x = npc.x - 12 end)
	run(owner, 20)
	local lines, total = watch.report()
	T.assertEqual(total, 1, 'trois pas du même saut, une ligne')
	T.assertTrue(lines[1]:find('^saut 36 px en 3 images; normal; etat:alert; action:contact'), lines[1])
	T.assertTrue(#lines[1] <= 160, 'une ligne du compte rendu')
	T.assertEqual(#written, 1)
	T.assertEqual(#log.errors, 0, 'pas une faute du mod')
end)

T.test('l\'action est nommée : à terre, fenêtre, glissade', function()
	local owner, npc = scene(100)
	local z = owner.zombies[1]
	npc.__dsDown = { rising = 0.2 }
	T.assertEqual(watch.actionOf(z, npc, 500, 300), 'releve')
	npc.__dsDown, npc.__dsVaulting = nil, true
	T.assertEqual(watch.actionOf(z, npc, 500, 300), 'fenetre')
	npc.__dsVaulting = nil
	T.assertEqual(watch.actionOf(z, npc, 500, 300), 'marche')
end)

T.test('hors de l\'écran, caché, mort ou carte changée : rien', function()
	local owner, npc = scene(-400)
	run(owner, 3)
	npc.x = -100
	run(owner, 3)
	npc.x = 100000 -- image cachée par le mod
	run(owner, 2)
	npc.x = 300
	run(owner, 2)
	npc.dead = true
	npc.x = 600
	run(owner, 2)
	npc.dead = nil
	npc.x = 400
	run(owner, 2)
	_G.game = { worldObject = {} }
	npc.x = 700
	run(owner, 3)
	T.assertEqual(select(2, watch.report()), 0)
end)

T.test('né sous les yeux du joueur : « apparu » ; ennemi de la carte ou mort relevé, non', function()
	local owner = scene(100)
	run(owner, 5)
	local function add(fields)
		fields.actor = { x = 300, y = 300, getState = function() return { id = 'goon_alert' } end }
		fields.category = 'sprinter'
		owner.zombies[#owner.zombies + 1] = fields
		run(owner, 2)
	end
	add({ converted = true })
	add({ risen = true })
	owner.sees = false
	add({})
	T.assertEqual(select(2, watch.report()), 0)
	owner.sees = true
	add({})
	local lines, total = watch.report()
	T.assertEqual(total, 1)
	T.assertTrue(lines[1]:find('^apparu') and lines[1]:find('sprinter'), lines[1])
end)

T.test('dix lignes au plus, tous comptés ; une panne coupe le relevé sans gêner la partie', function()
	local owner, npc = scene(100)
	run(owner, 2)
	for i = 1, 14 do
		run(owner, 40)
		npc.x = i % 2 == 0 and 100 or 200
		run(owner, 1)
	end
	local lines, total = watch.report()
	T.assertEqual(#lines, 10)
	T.assertEqual(total, 14)
	T.assertEqual(#written, 10)
	owner.getPlayerPos = function() error('panne') end
	run(owner, 3)
	T.assertEqual(#written, 11, 'dit une fois')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
