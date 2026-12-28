-- DEAD SIGNAL — la matière fongique, définie ici et nulle part ailleurs : une famille de formes
-- (le même polypore vu de dessus : bandes concentriques et lèvre claire, en trois tailles) et
-- trois palettes chaudes : ocre et rouille, brun rosé, gris verdâtre. S'en servent les zombies
-- (zombie_painter.lua), le décor (fungus.lua, fungus_art.lua), les nids et le sang
-- (tools/zombie_sprites.py, qui LIT ce fichier : garder la forme des tables PALETTE, ROSE, ASH
-- et SHAPES).
local kit = {}

kit.PALETTE = { -- ocre et rouille
	shadow = { 48, 27, 17 },
	rim = { 132, 68, 32 },
	cap = { 184, 114, 46 },
	pale = { 238, 198, 126 },
	thread = { 176, 126, 56 },
}

kit.ROSE = { -- brun rosé
	shadow = { 46, 25, 24 },
	rim = { 122, 66, 56 },
	cap = { 170, 102, 82 },
	pale = { 228, 182, 154 },
	thread = { 158, 108, 80 },
}

kit.ASH = { -- gris verdâtre
	shadow = { 34, 38, 29 },
	rim = { 90, 94, 62 },
	cap = { 142, 140, 94 },
	pale = { 212, 206, 160 },
	thread = { 136, 134, 80 },
}

kit.PALETTES = { kit.PALETTE, kit.ROSE, kit.ASH }
kit.VARIANTS = 3

-- r : bande sombre, c : chair, p : lèvre claire.
kit.SHAPES = {
	big = {
		'..ccc..',
		'.crrrc.',
		'crrccrc',
		'crccrrc',
		'pcrrrcp',
		'.pcccp.',
		'..ppp..',
	},
	mid = {
		'.ccc.',
		'crrrc',
		'crccc',
		'pcrcp',
		'.ppp.',
	},
	bud = {
		'.r.',
		'crc',
		'.p.',
	},
}

local floor = math.floor

--- Couleur { r, g, b } d'une clé dans une teinte (1..3).
function kit.color(key, variant)
	return (kit.PALETTES[variant or 1] or kit.PALETTE)[key]
end

local KEYS = { r = 'rim', c = 'cap', p = 'pale' }

--- Pose une forme centrée en (cx, cy) : plot(x, y, clé). L'ombre portée (en bas à droite) sort
--- d'abord, avec la clé 'shadow' : le chapeau se détache ainsi de ce qui le porte.
function kit.stamp(shape, cx, cy, plot)
	local rows = kit.SHAPES[shape]
	local half = floor(#rows / 2)
	for pass = 1, 2 do
		for y, row in ipairs(rows) do
			for x = 1, #row do
				local key = KEYS[row:sub(x, x)]
				if key then
					local px, py = cx + x - 1 - half, cy + y - 1 - half
					if pass == 1 then plot(px + 1, py + 1, 'shadow') else plot(px, py, key) end
				end
			end
		end
	end
end

return kit
