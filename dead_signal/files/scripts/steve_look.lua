-- DEAD SIGNAL — l'apparence de Steve à l'écran : celle qu'il a en mode Zombie, la tenue de
-- survivant de scripts/player_outfit_painter.lua. Ses images « player_* » sont lues dans les
-- fichiers du jeu, repeintes en mémoire et posées dans des images à part : la texture du jeu n'est
-- pas touchée (Sean, lui, est habillé par scripts/player_outfit.lua). Rien n'est livré.
--
-- API : quadLoader.allQuads[nom] = { x, y, w, h, texture, quad } (engine/quad_loader.lua:37).
local log = require('scripts/log')
local pixels = require('scripts/pixels')
local painter = require('scripts/player_outfit_painter')

local steve_look = {}

steve_look.SHEET = 'bs_actor_animations'
-- { nom, nombre d'images }
steve_look.SETS = {
	{ 'player_m4_idle_breathe_', 12 }, { 'player_m4_walk_', 15 }, { 'player_m4_shoot_', 3 },
	{ 'player_legs_walk_', 15 }, { 'player_climb_wall_', 31 }, { 'player_gestures_unarmed_', 1 },
}

local images -- nil : pas encore peintes ; false : impossible

local function build()
	local all = quadLoader and quadLoader.allQuads
	local api = love
	local sheet = pixels.gameSheet(api, steve_look.SHEET)
	local out, n = {}, 0
	local ok, err = pcall(function()
		for _, set in ipairs(steve_look.SETS) do
			for i = 1, set[2] do
				local name = set[1] .. i
				local q = all[name]
				if q and q.x and q.w then
					local piece = pixels.crop(api, sheet, q.x, q.y, q.w, q.h)
					local data = pixels.toData(api, q.w, q.h, painter.paint(piece, 'steve', name))
					local image = api.graphics.newImage(data)
					image:setFilter('nearest', 'nearest')
					out[name] = { texture = image, w = q.w, h = q.h }
					n = n + 1
				end
			end
		end
	end)
	pixels.close(sheet)
	if not ok then error(err, 0) end
	return n > 0 and out or false
end

--- @return { texture, w, h } repeinte, ou nil (l'image du jeu servira)
function steve_look.frame(name)
	if images == nil then
		local ok, result = pcall(build)
		images = ok and result or false
		if not images then pcall(log.write, '[sourdine] tenue de Steve indisponible : ' .. tostring(result)) end
	end
	return images and images[name] or nil
end

--- Résolution changée, essais : les images sont repeintes au prochain dessin.
function steve_look.forget() images = nil end

return steve_look
