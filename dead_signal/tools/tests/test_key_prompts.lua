-- DEAD SIGNAL — les invites de touches avec l'élément du jeu (scripts/key_prompts.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local fake = require('fake_key_prompt')
local key_prompts = require('scripts/key_prompts')

local added = {}
gui, game, playerActor = fake.gui, { addHUDElement = function(e) added[#added + 1] = e end }, { UI_PROMPTS_DEPTH = 150 }
camera = { x = 0, y = 0, scaleX = 2 }
love = { graphics = { getWidth = function() return 1920 end, getHeight = function() return 1080 end } }

local function reset() fake.created, fake.pad, added = {}, false, {} end
local function block(rows) return { x = 100, y = 200, rows = rows } end

T.test('un bloc : touches et libellés en colonnes, la raison grisée sans touche', function()
	reset()
	local group = key_prompts.new('essai')
	group:show({ block({ { 't', 'Orienter' }, { 'u', 'Améliorer la tourelle' }, { false, 'Pas assez' } }) })
	local a, b, c = unpack(fake.live())
	T.assertEqual(#added, 3)
	T.assertEqual(a.binding, 'T')
	T.assertEqual(a.depth, 150)
	T.assertEqual(a.x, b.x)
	T.assertEqual(a.promptW, b.promptW)
	T.assertEqual(a.textW, b.textW)
	T.assertTrue(a.y < b.y and b.y < c.y)
	T.assertFalse(c.showKey)
	T.assertEqual(c.alpha, key_prompts.REASON_ALPHA)
	T.assertEqual(c.x + c.textX, a.x + a.textX, 'le libellé de la raison dans la colonne des libellés')
end)

T.test('rien n est recréé d une image à l autre ; le texte et la touche suivent', function()
	reset()
	local group = key_prompts.new('essai')
	group:show({ block({ { 'u', 'Acheter' } }) })
	group:show({ block({ { 'u', 'Acheter' } }) })
	T.assertEqual(#fake.created, 1)
	T.assertEqual(fake.created[1].sets, 1)
	group:show({ block({ { 'u', 'Prendre' } }) })
	T.assertEqual(#fake.created, 1)
	T.assertEqual(fake.created[1].text, 'Prendre')
	group:show({ block({ { false, 'Trop cher' } }) })
	T.assertEqual(#fake.live(), 1)
	T.assertFalse(fake.live()[1].showKey)
end)

T.test('retrait : liste vide, clear, et élément détruit par le jeu', function()
	reset()
	local group = key_prompts.new('essai')
	group:show({ block({ { 'u', 'A' }, { 'y', 'B' } }), block({ { 't', 'C' } }) })
	group:show({ block({ { 'u', 'A' } }) })
	T.assertEqual(#fake.live(), 1)
	fake.live()[1]:kill() -- changement de carte : hud_controller détruit tout
	group:show({ block({ { 'u', 'A' } }) })
	T.assertEqual(#fake.live(), 1)
	group:show({})
	T.assertEqual(#fake.live(), 0)
	group:show({ block({ { 'u', 'A' } }) })
	group:clear()
	group:clear()
	T.assertEqual(#fake.live(), 0)
end)

T.test('à la manette, sans image pour la touche : la lettre garde sa place', function()
	reset()
	fake.pad = true
	local group = key_prompts.new('essai')
	group:show({ block({ { 'u', 'Acheter' } }) })
	local e = fake.live()[1]
	T.assertTrue(e.h > 0)
	T.assertTrue(e.promptW >= 9)
end)

T.test('fixes à l écran : au bord gauche, en bas au centre', function()
	reset()
	local group = key_prompts.new('essai')
	group:show({ { screen = 'left', rows = { { 'pgup', 'Avant' } } }, { screen = 'bottom', rows = { { 't', 'Poser' } } } })
	local a, b = unpack(fake.live())
	T.assertEqual(a.x, key_prompts.MARGIN)
	T.assertTrue(a.y + a.h <= 1080 * key_prompts.LEFT_BOTTOM)
	T.assertTrue(b.x > 800 and b.x < 960)
end)

T.test('une panne retire les invites sans remonter ; le groupe repart après clear', function()
	reset()
	local group = key_prompts.new('essai')
	group:show({ block({ { 'u', 'A' } }) })
	local previous = fake.gui.create
	fake.gui.create = function() error('boum') end
	group:show({ block({ { 'u', 'A' }, { 'y', 'B' } }) })
	T.assertEqual(#fake.live(), 0)
	fake.gui.create = previous
	group:show({ block({ { 'u', 'A' } }) })
	T.assertEqual(#fake.live(), 0, 'un seul message au journal, pas une nouvelle tentative par image')
	group:clear()
	group:show({ block({ { 'u', 'A' } }) })
	T.assertEqual(#fake.live(), 1)
end)

T.run()
