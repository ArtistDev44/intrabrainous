-- DEAD SIGNAL — les répliques des personnages restent entières et lisibles.
--
-- Le jeu les dessine dans priorityRenderer à MAIN_FRAMEBUFFER_PRIORITY + 1,1
-- (render.TALK_TEXT_DEPTH, game/talk_text/talk_text_renderer.lua) : sous le noir de la vision
-- (scripts/darkness.lua, + 5,5), qui les coupait au bord du champ de vision, et sous la
-- visière (+ 20). En mode zombie ou de nuit elles passent au-dessus des deux ; les objectifs et
-- les invites, eux, sont au GUI du jeu, déjà dessiné après.
--
-- talkText.renderer s'inscrit avec son champ RENDER_PRIORITY à la première bulle. À appeler
-- hors dessin : priorityRenderer ne se modifie pas pendant qu'il dessine.
local log = require('scripts/log')

local front = {}

front.OFFSET = 30 -- visière + 20, diode + 20,5

local raised -- { renderer, previous }
local failed = false

local function place(renderer, priority)
	renderer.RENDER_PRIORITY = priority
	-- déjà inscrit : add() sur un objet connu ne fait que le reclasser
	if priorityRenderer.activeRenderMap and priorityRenderer.activeRenderMap[renderer] then
		priorityRenderer:add(renderer, priority)
	end
end

function front.stop()
	local r = raised
	raised = nil
	if r then pcall(place, r.renderer, r.previous) end
end

--- @param wanted le mod assombrit ou pose la visière (mode zombie ou nuit)
function front.update(wanted)
	if failed then return end
	local ok, err = pcall(function()
		local renderer = talkText and talkText.renderer
		if not wanted or not renderer or not priorityRenderer then return front.stop() end
		local base = (game and tonumber(game.MAIN_FRAMEBUFFER_PRIORITY)) or 1000000
		if raised and raised.renderer == renderer and renderer.RENDER_PRIORITY == base + front.OFFSET then return end
		front.stop()
		raised = { renderer = renderer, previous = renderer.RENDER_PRIORITY }
		place(renderer, base + front.OFFSET)
	end)
	if not ok then
		failed = true
		log.write('[dialogues] ERREUR : ' .. tostring(err))
	end
end

return front
