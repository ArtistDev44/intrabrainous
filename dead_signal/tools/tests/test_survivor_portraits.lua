-- Portraits du mode zombie : composition, teintes à l'abri de l'interface verte,
-- application puis retour exact aux pixels du jeu, repli en cas de panne.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
package.loaded['scripts/log'] = { write = function() end, noteError = function() end }
local survivor = require('scripts/survivor_portraits')
local W, H = survivor.W, survivor.H
local floor = math.floor

local function rgba(color, a)
	return string.char(floor(color / 65536), floor(color / 256) % 256, color % 256, a or 255)
end
local function fill(color, a) return { w = W, h = H, bytes = rgba(color, a):rep(W * H) } end

--- L'interface verte (scripts/ui_tint.lua) repeindrait-elle cette couleur ?
local function repainted(color)
	local r, g, b = floor(color / 65536) / 255, floor(color / 256) % 256 / 255, color % 256 / 255
	local v, low = math.max(r, g, b), math.min(r, g, b)
	local d = v - low
	if d <= 0 or d / v <= 0.08 then return false end
	local h = (v == r and (g - b) / d % 6 or v == g and (b - r) / d + 2 or (r - g) / d + 4) * 60
	return (h >= 160 and h <= 285) or h >= 320 or h <= 18
end

T.test('les tons du jeu passent au vert, à l’abri de l’interface verte', function()
	for from, to in pairs(survivor.PALETTE) do
		T.assertFalse(repainted(to), ('%06x -> %06x repeint'):format(from, to))
	end
	T.assertFalse(repainted(survivor.tone(0x123456)), 'ton inconnu')
end)

--- Une consigne de la planche de calques, sur tous les pixels.
local function order(r, g, b) return { w = W, h = H, bytes = string.char(r, g, b, 255):rep(W * H) } end

T.test('derrière : sur le fond seulement ; matière : partout, et suit la touche du vêtement', function()
	local none = fill(0, 0)
	local glow = order(6, 1, 0)
	T.assertEqual(survivor.compose(fill(0x13141d), glow, none, none):sub(1, 4), rgba(survivor.MATERIALS[6][2]))
	T.assertEqual(survivor.compose(fill(0xbd65a4), glow, none, none):sub(1, 4), rgba(survivor.PALETTE[0xbd65a4]))
	T.assertEqual(survivor.compose(fill(0xbd65a4), none, order(1, 2, 1), none):sub(1, 4), rgba(survivor.MATERIALS[1][3]))
	T.assertEqual(survivor.compose(fill(0x2a192e), none, order(1, 2, 1), none):sub(1, 4), rgba(survivor.MATERIALS[1][2]))
end)

T.test('ombre et griffure : dérivées du ton de la peau dessous', function()
	local none = fill(0, 0)
	local light, dark = fill(0xe790b2), fill(0x854882)
	T.assertEqual(survivor.compose(light, none, none, order(1, 127, 0)):sub(1, 4), rgba(0xb09656))
	local a = survivor.compose(light, none, none, order(2, 128, 0)):sub(1, 4)
	local b = survivor.compose(dark, none, none, order(2, 128, 0)):sub(1, 4)
	T.assertEqual(a, rgba(survivor.WOUND[0xdfc283]))
	T.assertEqual(b, rgba(survivor.WOUND[0x77703c]))
end)

T.test('matières et griffures à l’abri de l’interface verte', function()
	for _, ramp in ipairs(survivor.MATERIALS) do
		for _, c in ipairs(ramp) do T.assertFalse(repainted(c), ('matière %06x'):format(c)) end
	end
	for _, c in pairs(survivor.WOUND) do T.assertFalse(repainted(c), ('griffure %06x'):format(c)) end
end)

-- un faux jeu : la planche des portraits et sa texture, dont on garde les écritures
local function world(broken)
	local writes = {}
	local function data(color)
		return { getWidth = function() return W * 7 end, paste = function(self, src) self.src = src end,
			getString = function(self)
				local src = self.src
				return (self.bytes or rgba(src.color, src.alpha):rep(W * H))
			end, release = function() end }
	end
	local api = { image = { newImageData = function(a, b, c, d)
		if type(a) == 'string' then
			if a:find('ds_survivor') then
				if broken then error('absent') end
				local layers = data()
				layers.color, layers.alpha = 0, 0
				return layers
			end
			local sheet = data()
			sheet.color, sheet.alpha = 0xbd65a4, 255
			return sheet
		end
		local made = data()
		made.bytes = type(d) == 'string' and d or nil
		return made
	end } }
	local texture = { getWidth = function() return W * 7 end,
		replacePixels = function(_, piece, _, _, x) writes[x] = piece:getString() end }
	local quads = {}
	for i, name in ipairs(survivor.NAMES) do
		quads[name] = { texture = texture, x = (i - 1) * W, y = 0, w = W, h = H }
	end
	survivor._deps = { love = api, quadLoader = { allQuads = quads } }
	survivor._reset()
	return writes
end

T.test('mode zombie : sept portraits repeints, puis les pixels du jeu rendus', function()
	local writes = world()
	T.assertTrue(survivor.sync(true, 'mods/dead_signal/files'))
	for i = 0, 6 do T.assertEqual(writes[i * W]:sub(1, 4), rgba(survivor.PALETTE[0xbd65a4])) end
	T.assertFalse(survivor.sync(false))
	for i = 0, 6 do T.assertEqual(writes[i * W]:sub(1, 4), rgba(0xbd65a4)) end
end)

T.test('calques illisibles : les portraits du jeu restent, sans erreur', function()
	local writes = world(true)
	T.assertFalse(survivor.sync(true, 'x'))
	T.assertFalse(survivor.applied())
	for _, bytes in pairs(writes) do T.assertEqual(bytes:sub(1, 4), rgba(0xbd65a4)) end
end)

T.test('hors du jeu : jamais d’erreur', function()
	survivor._deps = nil
	survivor._reset()
	_G.love, _G.quadLoader = nil, nil
	T.assertFalse(survivor.sync(true, 'x'))
	T.assertFalse(survivor.sync(false))
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
