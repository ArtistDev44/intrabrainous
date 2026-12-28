-- DRONE : la tablette tenue à deux mains pendant le pilotage.
-- Le torse joue l'animation du jeu « pose de mine » figée sur sa première image
-- (player/animations/mine.lua : sean_, player_ et gideon_mine_place_) ; la tablette prend
-- exactement la place de la mine entre les mains, dessinée en rectangles : aucune image du
-- jeu dans le mod. draw.lua la peint dans la couche du personnage (éclairée comme lui).
-- Tout est protégé : une panne ici ne change rien au pilotage.
local tablet = {}

-- animVar dont le jeu a les images : Sean, Steve ('player') et Gideon.
local VARIANTS = { sean = true, player = true, gideon = true }
local held -- le joueur à qui on a mis la tablette en main

local function animation()
	local avatarClass = playerAvatar
	if not avatarClass then return end
	local id = avatarClass.ANIM_MINE_PLACE
	local torso = avatarClass.SECTIONS and avatarClass.SECTIONS.TORSO
	local known = avatarClass.LAYER_COLLECTIONS_BY_ID
	if id and torso and known and known[id] then return id, torso end
end

--- À rappeler à chaque image de pilotage : le jeu peut avoir remis une autre animation.
function tablet.hold(p)
	pcall(function()
		local id, torso = animation()
		if not id or not p or p.dead or not VARIANTS[p.animVar] then return end
		local avatar = p.avatar
		if avatar:getCurAnim(torso) ~= id then
			-- Vitesse 0 : l'événement de la 5e image (retour en visée) n'arrive jamais.
			avatar:setAnimation(id, 0, tdas.ANIMATION_TYPES.LOOP)
		end
		if avatar:getCurAnim(torso) == id then
			held = p
			avatar:setAnimSpeed(0, torso)
		end
	end)
end

--- Rend le torse au jeu. Une animation posée entre-temps (mort, autre action) est laissée.
function tablet.release()
	local p = held
	held = nil
	if not p then return end
	pcall(function()
		local id, torso = animation()
		if not id or p.dead or p.avatar:getCurAnim(torso) ~= id then return end
		pcall(function() p:goToAimAnimation() end)
		-- Dernier recours : l'animation reprend, sa fin ramène elle-même en visée.
		if p.avatar:getCurAnim(torso) == id then p.avatar:setAnimSpeed(1, torso) end
	end)
end

--- Nouveau monde : l'ancien personnage n'existe plus, rien à rendre.
function tablet.forget() held = nil end

function tablet.holder() return held end

-- Dessin --------------------------------------------------------------------

local function box(g, x, y, w, h, r, gr, b)
	g.setColor(r, gr, b, 255)
	g.rectangle('fill', x, y, w, h)
end

-- Repère du torse (celui des images du jeu) : origine au centre du personnage, « haut » =
-- devant lui. La mine des images 24 × 20 (26 × 23 pour Gideon) occupe x -5..5, y -16..-11.
local function paint(g, now, open)
	-- Pliée : le couvercle sombre ; puis elle s'ouvre, puis l'écran s'allume.
	local h = 3 + math.floor(3 * math.min(1, open / 0.6) + 0.5)
	box(g, -5, -16, 10, h, 12, 10, 16)
	box(g, -4, -15, 8, h - 2, 62, 68, 78)
	if open >= 0.6 then
		local step = math.floor(now * 4) % 3
		box(g, -3, -15, 6, 3, 34, 92, 82)
		box(g, -3, -15, 6, 1, 82, 150, 128)
		box(g, -2 + step * 2, -14, 1, 2, 120, 190, 160)
		if step ~= 1 then box(g, -2, -13, 1, 1, 214, 84, 68) end
		box(g, step - 1, -14, 1, 1, 226, 234, 228)
	end
	-- Les pouces sur les bords, qui bougent une fois l'écran allumé.
	local tap = open >= 1 and math.floor(now * 4) % 3 or 0
	box(g, -5, tap == 1 and -12 or -13, 1, 2, 180, 118, 89)
	box(g, 4, tap == 2 and -12 or -13, 1, 2, 180, 118, 89)
end

--- `out` (0 à 1) : la tablette s'ouvre dans les mains, ou se referme. Le repère est celui
-- du sprite : position arrondie et angle du personnage (game/visual/avatar.lua).
function tablet.draw(g, out)
	local p = held
	if not p or p.dead then return end
	local x, y = p:getDrawPosition()
	local avatar = p.avatar
	local angle = math.rad(p:getAngleRotation())
	g.push()
	local ok, err = pcall(function()
		g.translate(math.floor(x + (avatar.drawOffX or 0) + 0.5),
			math.floor(y + (avatar.drawOffY or 0) + 0.5))
		g.rotate(angle)
		paint(g, love.timer.getTime(), out or 1)
	end)
	g.pop()
	if not ok then error(err) end
end

return tablet
