-- DEAD SIGNAL — SOURDINE : les écrans peints du chapitre 1 (introduction et morsure de Steve).
--
-- Même écran et même procédé qu'ANTIDOTE (scripts/intro.lua, scripts/story_painter.lua) : des
-- tableaux d'Intravenous 2 lus chez le joueur et retouchés en mémoire, rien n'en est livré.
-- Deux images sont propres à la campagne : la planque sans les trois semaines cochées au mur,
-- et la morsure fraîche sur le bras de Steve.
local art = {}

local painter = require('scripts/story_painter')

art.INTRO = {
	{ image = 'ds_story_city', key = 'ds_sd_intro_1' },
	{ image = 'ds_sd_home', key = 'ds_sd_intro_2' },
	{ image = 'ds_story_leave', key = 'ds_sd_intro_3' },
	{ image = 'ds_story_leave', key = 'ds_sd_intro_4' },
}
art.INTRO2 = {
	{ image = 'ds_sd_home', key = 'ds_sd_intro2_1' },
	{ image = 'ds_story_leave', key = 'ds_sd_intro2_2' },
}
art.INTRO3 = {
	{ image = 'ds_story_city', key = 'ds_sd_intro3_1' },
	{ image = 'ds_story_leave', key = 'ds_sd_intro3_2' },
}
art.BITE = {
	{ image = 'ds_sd_bite', key = 'ds_sd_bite_1' },
	{ image = 'ds_sd_bite', key = 'ds_sd_bite_2' },
}

local floor, sqrt, abs = math.floor, math.sqrt, math.abs
-- la peau de Steve dans art_hideout_alpha (mêmes tons que story_painter.bite)
local SKIN = { [0xd4a590] = true, [0xad7070] = true, [0x79505c] = true, [0x543b4b] = true, [0x352337] = true }
local BLOOD = { dark = 0x1a0609, deep = 0x511018, red = 0x740c0c, light = 0x9a1a14 }

--- Deux arcs de dents dans l'avant-bras, à vif, et le sang qui coule jusqu'au coude.
function art.freshBite(p)
	local w = p.w
	local cx, cy = 176, 204
	local function put(x, y, c) if x >= 0 and y >= 0 and x < w and y < p.h then p[y * w + x] = c end end
	local function skin(x, y) return SKIN[p[y * w + x]] end
	-- la peau rougie autour
	local flushed = {}
	for y = cy - 20, cy + 20 do
		for x = cx - 20, cx + 20 do
			if skin(x, y) then
				local d = sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
				if d < 17 and (x * 7 + y * 13) % 5 < 4 - floor(d / 5) then flushed[y * w + x] = 0x8b4a4a end
			end
		end
	end
	for i, c in pairs(flushed) do p[i] = c end
	-- les dents : une rangée en haut, une en bas
	for side = -1, 1, 2 do
		for n = -3, 3 do
			local x = cx + n * 3
			local y = cy + side * (9 - floor(n * n / 2))
			for dy = 0, 2 do
				for dx = 0, 1 do put(x + dx, y + dy * -side, dy == 0 and BLOOD.dark or BLOOD.red) end
			end
			put(x, y + side, BLOOD.light)
		end
	end
	-- les coulures
	for k, start in ipairs({ -6, 0, 5 }) do
		local x = cx + start
		for y = cy + 8, cy + 24 + k * 7 do
			if y % 9 == 0 then x = x + (k % 2 == 0 and 1 or -1) end
			put(x, y, y % 4 == 0 and BLOOD.deep or BLOOD.red)
			if k == 2 or abs(y - cy - 20) < 4 then put(x + 1, y, BLOOD.deep) end
		end
	end
	return painter.den(p)
end

painter.PAGES.ds_sd_home = { from = 'art_hideout_3_alpha', paint = painter.den, background = { 15, 20, 27 } }
painter.PAGES.ds_sd_bite = { from = 'art_hideout_alpha', paint = art.freshBite, background = { 15, 20, 27 } }

return art
