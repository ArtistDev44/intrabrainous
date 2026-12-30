-- DEAD SIGNAL — la lame ébréchée du katana (scripts/blade_notch.lua), sur une image inventée.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local notch = require('scripts/blade_notch')
local pixels = require('scripts/pixels')

local EMPTY, EDGE, STEEL = '\0\0\0\0', '\22\22\23\255', '\139\139\139\255'
local GRIP, SLEEVE = '\126\14\14\255', '\70\80\60\255'
local W, H = 34, 7

--- Un bras, une garde rouge à x = 4, l'acier de x = 6 à 31 sur la ligne 3, son contour autour.
local function sword()
	local cells = {}
	for y = 0, H - 1 do
		for x = 0, W - 1 do
			local c = EMPTY
			if x <= 3 then c = SLEEVE
			elseif x == 4 and y == 3 then c = GRIP
			elseif y == 3 and x >= 6 and x <= 31 then c = STEEL
			elseif x >= 5 and x <= 32 and y >= 2 and y <= 4 then c = EDGE end
			cells[#cells + 1] = c
		end
	end
	return { w = W, h = H, bytes = table.concat(cells) }
end

local function count(bytes, wanted)
	local n = 0
	for i = 1, #bytes, 4 do if bytes:sub(i, i + 3) == wanted then n = n + 1 end end
	return n
end
local function steelLength(piece, bytes)
	local far = 0
	for x = 6, 31 do
		if select(4, pixels.get({ w = piece.w, h = piece.h, bytes = bytes }, x, 3)) > 0 then far = x end
	end
	return far
end

T.test('lame neuve : inchangée, et la tenue qui débordait dessus s\'efface', function()
	local piece = sword()
	T.assertEqual(notch.apply(piece, piece.bytes, 0), piece.bytes)
	local at = (3 * W + 30) * 4
	local stained = piece.bytes:sub(1, at) .. '\200\150\20\255' .. piece.bytes:sub(at + 5)
	T.assertEqual(notch.apply(piece, stained, 0), piece.bytes)
end)

T.test('trois états, chacun plus entamé que le précédent', function()
	local piece, before, length = sword(), nil, 32
	local holes = count(piece.bytes, EMPTY)
	for stage = 1, 3 do
		local out = notch.apply(piece, piece.bytes, stage)
		T.assertEqual(#out, #piece.bytes)
		T.assertTrue(out ~= before)
		local now = count(out, EMPTY)
		T.assertTrue(now > holes, 'état ' .. stage .. ' : ' .. now)
		local far = steelLength(piece, out)
		T.assertTrue(far <= length)
		before, holes, length = out, now, far
	end
	T.assertTrue(length < 31, 'la pointe est partie')
end)

T.test('le bras et la garde ne sont jamais touchés ; sans lame, l\'image reste la même', function()
	local piece = sword()
	local out = { w = W, h = H, bytes = notch.apply(piece, piece.bytes, 3) }
	for y = 0, H - 1 do
		for x = 0, 4 do
			T.assertEqual(table.concat({ pixels.get(out, x, y) }, ','), table.concat({ pixels.get(piece, x, y) }, ','))
		end
	end
	local arm = { w = 6, h = 2, bytes = (SLEEVE):rep(12) }
	T.assertEqual(notch.apply(arm, arm.bytes, 3), arm.bytes)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
