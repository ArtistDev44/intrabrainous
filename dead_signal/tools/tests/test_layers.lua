-- Profondeurs de dessin : rien de ce que le mod pose au sol ou au mur ne passe devant le
-- joueur ou un zombie debout. Références du jeu : game/spritebatches.lua (cadavres 20,2,
-- jambes 20,3, torses 45,4), objects/door.lua (porte 30), composition à 1 000 000.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local world_layer = require('scripts/world_layer')

local DIR = '../../files/scripts/'
local BASE = 1000000

local function read(name)
	local file = assert(io.open(DIR .. name .. '.lua'))
	local text = file:read('*a')
	file:close()
	return text
end

-- valeur de « module.NOM = nombre » (ou du « local NOM = nombre »)
local function constant(module, name)
	if module == 'world_layer' then return assert(world_layer[name], name) end
	local text = '\n' .. read(module)
	local value = text:match('\n[%w_]+%.' .. name .. '%s*=%s*(%-?[%d%.]+)')
		or text:match('\nlocal ' .. name .. '%s*=%s*(%-?[%d%.]+)')
	return assert(tonumber(value), module .. '.' .. name .. ' introuvable')
end

-- Chaque couche du monde : module, classe, profondeur, et le texte qui l'inscrit.
-- Une constante est lue dans le module ; « +X » : X au-dessus de la composition.
local LAYERS = {
	{ 'gasmask_view', 'sol', 'world_layer.FLOOR', 'add(made[1], world_layer.FLOOR)' },
	{ 'scavenge', 'sol', 'world_layer.FLOOR', 'world_layer.FLOOR' },
	{ 'boss_loot', 'sol', 'world_layer.FLOOR', 'world_layer.FLOOR' },
	{ 'boss', 'sol', 'world_layer.GROUND', "{ world_layer.GROUND, 'ground' }" },
	{ 'exploder', 'sol', 'world_layer.GROUND', "{ world_layer.GROUND, 'ground' }" },
	{ 'exploder', 'corps', 'world_layer.BODY', "world_layer.BODY, 'body' }" },
	{ 'spitter', 'sol', 'world_layer.GROUND', "{ world_layer.GROUND, 'ground' }" },
	{ 'screamer', 'sol', 'world_layer.GROUND', "screamer.DEPTH = require('scripts/world_layer').GROUND" },
	{ 'sewer_carnage', 'sol', 'world_layer.GROUND', ".GROUND) -- des fûts au sol" },
	{ 'zombie_anim', 'sol', 'world_layer.GROUND', "arcs, require('scripts/world_layer').GROUND)" },
	{ 'turrets', 'sol', 'world_layer.GROUND', 'add(state.objects[4], world_layer.GROUND)' },
	{ 'turrets', 'sol', 'turrets.LIT_DEPTH', 'add(state.objects[3], turrets.LIT_DEPTH)' },
	{ 'maim', 'corps', 'world_layer.BODY', 'floorObject, world_layer.BODY)' },
	{ 'crossbow', 'corps', 'world_layer.BODY', "require('scripts/world_layer').BODY)" },
	{ 'sourdine_ambiance', 'sol', 'world_layer.GROUND', "{ world_layer.GROUND, 'ground' }" },
	{ 'sourdine_world', 'porte', 'world_layer.DOOR', "{ world_layer.DOOR, 'door' }" },
	{ 'sourdine_world', 'corps', 'world_layer.PEOPLE', "{ world_layer.PEOPLE, 'set' }" },
	{ 'sourdine_world', 'sol', 'world_layer.GROUND', "{ world_layer.GROUND, 'floor' }" },
	{ 'far_days', 'sol', 'world_layer.GROUND', 'add(state.objects[3], world_layer.GROUND)' },
	{ 'barricade', 'porte', 'world_layer.DOOR', "barricade.DEPTH = require('scripts/world_layer').DOOR" },
	{ 'door_breach', 'porte', 'door_breach.FX_PRIORITY', 'door_breach.FX_PRIORITY = ' },
	{ 'door_breach', 'sol', 'door_breach.DEBRIS_PRIORITY', 'door_breach.DEBRIS_PRIORITY = ' },
	{ 'feast', 'sol', 19.9, 'under = 19.9' },
	{ 'feast', 'corps', 20.25, 'over = 20.25' },
	{ 'floor_layer', 'corps', 20.25, '20.25' },
}

-- Le reste est voulu au-dessus des personnages : projectiles et objets en main, fumées,
-- ambiance plein écran, repères (effacés ou passés au sol près du joueur), visière et HUD.
local ABOVE = {
	ambient_overlay = 1, barricade = 1, bite = 2, boss = 1, cache_map = 1, crossbow = 1,
	darkness = 4, dialogue_front = 1, downed = 1, exploder = 1, far_days = 2, gasmask_view = 1,
	intro = 1, maim = 1, rage_view = 1, sewer_gun = 1, sewer_reload = 1, shove = 1,
	sourdine_ambiance = 1, sourdine_world = 1, spitter = 1, steve_sniper = 1, target_marker = 1,
	turrets = 2, visor_signs = 1, world_layer = 1, zone_mood = 1,
}

local LIMITS = {
	sol = { 0, 20.2 },                                  -- sous les corps
	corps = { 0, world_layer.LEGS },                    -- sous les jambes debout
	porte = { 30, world_layer.TORSO },                  -- sur la porte, sous les torses
}

local function value(module, depth)
	if type(depth) == 'number' then return depth end
	local owner, name = depth:match('^([%w_]+)%.([%w_]+)$')
	return constant(owner == module and module or owner, name)
end

T.test('profondeurs : sol, corps et porte restent sous le joueur', function()
	for _, layer in ipairs(LAYERS) do
		local module, class, depth, text = unpack(layer)
		T.assertTrue(read(module):find(text, 1, true), module .. ' : « ' .. text .. ' » absent')
		local v, limit = value(module, depth), LIMITS[class]
		T.assertTrue(v > limit[1] and v < limit[2], module .. ' ' .. class .. ' à ' .. v)
		T.assertTrue(v < world_layer.TORSO and v < BASE, module)
	end
end)

T.test('profondeurs : tout fichier qui inscrit un dessin est classé', function()
	local known = {}
	for _, layer in ipairs(LAYERS) do known[layer[1]] = true end
	for name in pairs(ABOVE) do known[name] = true end
	for path in io.popen('ls ' .. DIR .. '*.lua'):lines() do
		local module = path:match('([%w_]+)%.lua$')
		for line in (read(module) .. '\n'):gmatch('(.-)\n') do
			if not line:match('^%s*%-%-') and (line:match('[rR]enderer[:.]add%f[%W]')
				or line:match('r:add%(')) then
				T.assertTrue(known[module], module .. ' inscrit un dessin non classé : ' .. line)
			end
		end
	end
end)

T.test('profondeurs : décalages au-dessus de la composition réservés à l\'air et à l\'écran', function()
	for _, module in ipairs({ 'gasmask_view', 'scavenge', 'boss_loot', 'screamer',
		'sewer_carnage', 'zombie_anim' }) do
		local text = read(module)
		T.assertFalse(text:find('base %- 0%.'), module)
	end
end)

T.test('signal au sol : effacé sous le joueur, repère effacé quand il est dessus', function()
	local circles, canvas = {}, nil
	local g = {
		setCanvas = function(c) canvas = c end, getCanvas = function() return canvas end,
		setShader = function() end, getShader = function() end, setColor = function() end,
		setBlendMode = function() end, setLineWidth = function() end,
		circle = function(_, x, y, r) circles[#circles + 1] = { x, y, r, canvas } end,
	}
	local old = { game = game, render = render }
	_G.game = { skipLightBuffer = 'tampon', playerActor = { getCenter = function() return 50, 60 end } }
	_G.render = {}
	world_layer.emissive(g, function(pen) pen.circle('line', 0, 0, 90) end, true)
	T.assertEqual(#circles, 2)
	T.assertEqual(circles[2][1], 50)
	T.assertEqual(circles[2][3], world_layer.PLAYER_RADIUS)
	T.assertEqual(circles[2][4], 'tampon')
	T.assertTrue(world_layer.near(60, 60, 20))
	T.assertFalse(world_layer.near(200, 60, 20))
	_G.game, _G.render = old.game, old.render
end)

T.run()
