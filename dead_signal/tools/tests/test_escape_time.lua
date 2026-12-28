-- Délai idéal du mode Fuite (scripts/escape_time.lua) et son outil en ligne de commande.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local escape_time = require('scripts/escape_time')
local compute = function(p, cfg) return escape_time.compute(cfg, p) end

T.test('chaque paramètre compte dans le bon sens', function()
	local base = compute({ length = 3000 })
	T.assertTrue(compute({ length = 4000 }) > base, 'trajet plus long')
	T.assertTrue(compute({ length = 3000, speed = 70 }) > base, 'joueur chargé')
	T.assertTrue(compute({ length = 3000, climbs = 3 }) > base, 'murs')
	T.assertTrue(compute({ length = 3000, threats = { normal = 5 } }) > base, 'zombies')
	T.assertTrue(compute({ length = 3000, threats = { tank = 5 } })
		> compute({ length = 3000, threats = { normal = 5 } }), 'classes plus dangereuses')
	T.assertTrue(compute({ length = 3000, night = true }) > base, 'nuit')
	T.assertTrue(compute({ length = 5000, night = true, battery = 10 })
		> compute({ length = 5000, night = true, battery = 45 }), 'batterie faible')
	T.assertTrue(compute({ length = 3000, difficulty = 'easy' }) > base)
	T.assertTrue(compute({ length = 3000, difficulty = 'hard' }) < base)
	T.assertTrue(compute({ length = 3000, skill = 0.8 }) < base, 'joueur rapide')
end)

T.test('partie réelle du 24/12 : 54 s sur 4079 px, délai de 111 s ramené à moins de 90 s', function()
	local seconds, parts = compute({ length = 4079, threats = { normal = 8 }, night = true, battery = 45 })
	T.assertTrue(seconds >= 70 and seconds <= 90, seconds)
	T.assertTrue(parts.expected > 54, 'un joueur normal est un peu plus lent')
end)

T.test('bornes : jamais injouable, jamais interminable', function()
	T.assertEqual(compute({ length = 0 }), escape_time.DEFAULTS.min)
	T.assertEqual(compute({ length = 1e6 }), escape_time.DEFAULTS.max)
	local _, parts = compute({ length = 3000, threats = { normal = 500 } })
	T.assertNear(parts.zombies, parts.run * escape_time.DEFAULTS.threatMax, 1e-6, 'une foule ne donne pas dix minutes')
end)

T.test('valeurs absentes ou invalides : calcul normal, sans erreur', function()
	local base = compute({ length = 3000 })
	T.assertEqual(compute({ length = 3000, speed = 0 / 0, climbs = 'x', skill = 1 / 0, difficulty = 'autre' }), base)
	T.assertEqual(compute(nil), escape_time.DEFAULTS.min)
	T.assertEqual(compute({ length = 3000 }, { pace = 'x', margin = 'x', threat = { normal = 'x' } }), base)
	T.assertTrue(compute({ length = 3000, speed = 1 }) < 150, 'vitesse lue à l arrêt')
	T.assertTrue(compute({ length = 3000, threats = { inconnue = 4 } }) > base)
	T.assertTrue(compute({ length = 3000 }, { margin = { normal = 1 } }) > base, 'réglage du joueur')
end)

T.test('zombies proches du trajet : comptés une fois, par classe', function()
	local points = { { 0, 0 }, { 1000, 0 }, { 1000, 1000 } }
	local near = escape_time.threatsNear(nil, points, {
		{ x = 500, y = 100, category = 'normal' }, { x = 990, y = 10, category = 'normal' },
		{ x = 1100, y = 500, category = 'tank' }, { x = 500, y = 400, category = 'normal' },
		{ x = -300, y = 0, category = 'sprinter' }, { x = 0, y = 0 } })
	T.assertEqual(near.normal, 2)
	T.assertEqual(near.tank, 1)
	T.assertEqual(near.sprinter, nil)
	T.assertEqual(near.other, 1)
	T.assertEqual(next(escape_time.threatsNear(nil, nil, nil)), nil)
	T.assertEqual(escape_time.threatsNear(nil, { { x = 5, y = 5 } }, { { x = 5, y = 6, category = 'tank' } }).tank, 1)
end)

T.test('rythme du joueur : suit ses parties, reste borné', function()
	local _, parts = compute({ length = 4000 })
	local fast = escape_time.learn(nil, 1, parts, parts.estimate * 0.8)
	T.assertNear(fast, 0.9, 1e-6)
	T.assertTrue(compute({ length = 4000, skill = fast }) < compute({ length = 4000 }))
	T.assertTrue(escape_time.learn(nil, 1, parts, nil) > 1, 'après une mort : un peu plus de temps')
	local skill = 1
	for _ = 1, 50 do skill = escape_time.learn(nil, skill, parts, 1) end
	T.assertEqual(skill, escape_time.DEFAULTS.skillMin)
	for _ = 1, 50 do skill = escape_time.learn(nil, skill, parts, nil) end
	T.assertEqual(skill, escape_time.DEFAULTS.skillMax)
	T.assertEqual(escape_time.learn({ adapt = 0 }, 1, parts, 10), 1, 'adaptation coupée')
	T.assertEqual(escape_time.learn(nil, 1, nil, 10), 1)
end)

T.test('plusieurs tronçons : même délai que leur somme, murs compris', function()
	local whole = compute({ length = 5000, climbs = 2 })
	T.assertEqual(compute({ length = 2500, climbs = 1, legs = { { length = 1000 }, { length = 1500, climbs = 1 } } }), whole)
	T.assertEqual(compute({ legs = { { length = 5000, climbs = 2 } } }), whole)
	T.assertEqual(compute({ length = 5000, climbs = 2, legs = { { length = 'x' }, {} }, actions = 'x' }), whole)
	local seconds, parts = compute({ length = 5000, threats = { normal = 200 },
		legs = { { length = 1000 } } })
	T.assertNear(parts.zombies, parts.run * escape_time.DEFAULTS.threatMax, 1e-6, 'plafond sur tout le parcours')
	T.assertTrue(seconds > whole)
end)

T.test('temps d action : ajouté tel quel, sans marge ni rythme, mais il use la batterie', function()
	local base = compute({ length = 5000 })
	T.assertEqual(compute({ length = 5000, actions = 10 }), base + 10)
	local _, slow = compute({ length = 5000, skill = 1.3 })
	local _, more = compute({ length = 5000, skill = 1.3, actions = 10, difficulty = 'normal' })
	T.assertNear(more.ideal, slow.ideal + 10, 1e-6)
	local _, dark = compute({ length = 5000, night = true, battery = 40 })
	local _, darker = compute({ length = 5000, night = true, battery = 40, actions = 10 })
	T.assertNear(darker.dark - dark.dark, 10 * escape_time.DEFAULTS.dark, 1e-6)
	local _, short = compute({ length = 900, night = true, battery = 0, actions = 60 })
	T.assertNear(short.dark, short.run * (escape_time.DEFAULTS.night + escape_time.DEFAULTS.dark), 1e-6)
end)

T.test('rythme du joueur : mesuré sans le temps d action', function()
	local _, parts = compute({ length = 4000, actions = 20 })
	T.assertNear(escape_time.learn(nil, 1, parts, parts.estimate), 1, 1e-6)
	T.assertNear(escape_time.learn(nil, 1, parts, (parts.estimate - 20) * 0.8 + 20), 0.9, 1e-6)
	T.assertEqual(escape_time.learn({ adapt = 1 }, 1, parts, 5), escape_time.DEFAULTS.skillMin, 'plus court que l action')
end)

T.test('outil : même délai que le jeu, erreurs signalées', function()
	local lua = arg and arg[-1] or 'luajit'
	local function tool(options)
		local pipe = io.popen('"' .. lua .. '" ../escape_time.lua ' .. options .. ' 2>&1; echo "code $?"')
		local text = pipe:read('*a')
		pipe:close()
		return text
	end
	local cfg = require('scripts/config').escape.time
	local expected = escape_time.compute(cfg, { length = 3000, threats = { normal = 4, tank = 1 }, climbs = 1, difficulty = 'hard' })
	local text = tool('--trajet 3000 --zombies 4 --tank 1 --murs 1 --difficulte hard')
	T.assertTrue(text:find('délai idéal : ' .. expected .. ' s', 1, true) ~= nil, text)
	T.assertTrue(tool('--tableau'):find('6000 px', 1, true) ~= nil)
	T.assertTrue(tool('--mesure 4079:54:3'):find('pace conseillé', 1, true) ~= nil)
	T.assertTrue(tool('--mesure 5200:88:4:6'):find('5200    88s        4', 1, true) ~= nil)
	expected = escape_time.compute(cfg, { length = 2600, legs = { { length = 900 }, { length = 1500 } }, actions = 6 })
	text = tool('--trajet 900 --trajet 1500 --trajet 2600 --action 6')
	T.assertTrue(text:find('délai idéal : ' .. expected .. ' s', 1, true) ~= nil, text)
	T.assertTrue(tool(''):find('délai idéal : ' .. escape_time.compute(cfg, { length = 2000 }) .. ' s', 1, true) ~= nil)
	T.assertTrue(tool('--trajet'):find('code 2', 1, true) ~= nil)
	T.assertTrue(tool('--inconnu 3'):find('option inconnue', 1, true) ~= nil)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
