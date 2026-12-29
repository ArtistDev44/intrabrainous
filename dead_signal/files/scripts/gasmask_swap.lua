-- DEAD SIGNAL — le geste du changement de masque, vu de l'intérieur (mode zombie).
--
-- Un masque ramassé remplace l'autre d'un coup : protection, air et filtre sont ceux du neuf dès
-- la première image, et le geste ne fait que le montrer. Rien n'est donc perdu s'il est coupé.
--   0,00 s  la visière portée se décolle : le bord du masque entre dans l'image, par le bas ;
--   0,36 s  elle est sortie par le haut : visage nu, l'image est celle du jeu ;
--   0,54 s  la neuve descend, propre ;
--   0,82 s  elle touche, rebondit une fois ;
--   1,10 s  fini.
-- Un coup pris sous le masque neuf le plaque aussitôt : ses fêlures doivent se voir. Mort,
-- cinématique, carte quittée : le geste s'arrête net. En pause, il attend avec le jeu.
--
-- Les dessins sont ceux de gasmask_view (bords, verre, fêlures, sang), seulement déplacés. Le
-- bord du masque, hors de l'écran le reste du temps, prolonge leur vignette : même calcul, même
-- grain. Peint une fois, au départ de la mission ; tant qu'il manque, le masque change d'un coup.
--
-- Appelé par scripts/gasmask.lua (begin, update, model, holding, stop) et par
-- scripts/gasmask_view.lua (prepare, apply, rows, drawRim).
--
-- API du jeu (désassemblage d'Intravenous 2) :
--   actor:playTakeAnimation (actor.lua:1247) : le bras se tend puis la main revient au visage ; le
--     jeu l'emploie pour tout objet pris. Elle bloque aussi l'arme 0,4 s : on lance donc la même
--     animation, takeItemAnimation, sans ce blocage (le masque se ramasse sans qu'on le demande) ;
--   avatar:setAnimation(nom, vitesse, type) : vitesse 1 = une seconde ; finie, elle rend la visée ;
--   weapon:getBusyForReload() : recharge, rangement ou blocage ; weapon:isFiring() ;
--   'equip_kevlar' (game/sounds/armor.lua) : le bruit du jeu quand on enfile un gilet.
local log = require('scripts/log')
local pixels = require('scripts/pixels')
local spread = require('scripts/spread')
local gasmask_audio = require('scripts/gasmask_audio')

local swap = {}

swap.OFF, swap.ON, swap.SEAT, swap.DONE = 0.36, 0.54, 0.82, 1.1 -- s
swap.SLAM = 0.1       -- s : au plus, pour plaquer le masque quand un coup porte
swap.BREATH = 0.32    -- s : souffle retenu ; la grande bouffée part 0,6 s après (gasmask_audio)
swap.DON = 0.52       -- s : le bruit du masque enfilé, dont le plus fort tombe à SEAT

local W, H = 480, 270     -- la grille de gasmask_view
local MX, MY = 76, 56     -- cases du bord du masque autour de l'écran
local FULL_W, FULL_H = W + 2 * MX, H + 2 * MY
swap.W, swap.H, swap.MX, swap.MY = W, H, MX, MY

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function smooth(a, b, v)
	local t = clamp((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

local failed = false

local function fail(err)
	if not failed then log.write('[masque] geste ERREUR : ' .. tostring(err)) end
	failed = true
end

-- --- Le bord du masque -------------------------------------------------------------------

local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }

--- Couleur et opacité (0..255) du bord à la case x, y de la grille de l'écran, hors de celle-ci.
-- @param vignette view.vignetteAlpha : le bord la continue sans raccord
function swap.rimAt(x, y, vignette)
	if x >= 0 and x < W and y >= 0 and y < H then return 0, 0, 0, 0 end
	local u, v = (x + 0.5) / W * 2 - 1, (y + 0.5) / H * 2 - 1
	local outer = ((math.abs(u) * W / (W + 2 * MX - 6)) ^ 5 + (math.abs(v) * H / (H + 2 * MY - 6)) ^ 5) ^ 0.2
	if outer > 1 then return 0, 0, 0, 0 end
	if outer > 0.985 then return 5, 6, 5, 255 end -- le contour
	-- le caoutchouc naît à quelques cases de l'écran : la vignette y arrive sans marche
	local away = math.max(-x, x - W + 1, -y, y - H + 1)
	local rubber = smooth(1, 20, away)
	local a = vignette(u, v)
	a = a + (255 - a) * rubber
	local grain = (BAYER[(y % 4) * 4 + x % 4 + 1] + 0.5) / 16
	if a < 250 then a = math.floor(a / 24 + grain) * 24 end
	-- caoutchouc mat ; la lèvre, au bord, prend un peu de jour
	local lip = smooth(0.915, 0.95, outer) * (1 - smooth(0.955, 0.985, outer))
	local tone = math.floor(rubber * 2 + lip * 4 + grain) / 6
	return 3 + 34 * tone, 5 + 38 * tone, 4 + 28 * tone, math.min(255, a)
end

local rim, job, quads

--- À appeler hors dessin : peint le bord, étalé sur plusieurs images (update l'avance).
function swap.prepare(vignette)
	if rim or job or failed or not (love and love.image and love.graphics) then return end
	job = spread.new(function()
		local rows, floor = {}, math.floor
		for y = -MY, H + MY - 1 do
			local row = {}
			for x = -MX, W + MX - 1 do
				local r, g, b, a = swap.rimAt(x, y, vignette)
				row[#row + 1] = pixels.pack(floor(r), floor(g), floor(b), floor(a))
			end
			rows[#rows + 1] = table.concat(row)
			spread.pause()
		end
		local image = love.graphics.newImage(pixels.toData(love, FULL_W, FULL_H, table.concat(rows)))
		if image.setFilter then image:setFilter('nearest', 'nearest') end
		-- huit morceaux autour de l'écran : ils touchent la vignette bord à bord, sans la couvrir
		local pieces = {}
		for _, c in ipairs({ { 0, MX }, { MX, W }, { MX + W, MX } }) do
			for _, l in ipairs({ { 0, MY }, { MY, H }, { MY + H, MY } }) do
				if not (c[1] == MX and l[1] == MY) then
					pieces[#pieces + 1] = { x = c[1] - MX, y = l[1] - MY,
						quad = love.graphics.newQuad(c[1], l[1], c[2], l[2], FULL_W, FULL_H) }
				end
			end
		end
		rim, quads = image, pieces
	end)
end

function swap.ready() return rim ~= nil end

-- --- Le mouvement ------------------------------------------------------------------------

--- La place de la visière à l'instant t : x, y (parts de l'écran), angle, échelles, autour du
-- milieu du haut (le front). nil : aucune visière devant les yeux.
function swap.pose(t)
	if t < swap.OFF then
		-- le menton d'abord (la visière raccourcit, son bord bas remonte), puis tout part
		local loose = 1 - (1 - clamp(t / 0.13, 0, 1)) ^ 2
		local lift = clamp((t - 0.09) / (swap.OFF - 0.09), 0, 1) ^ 1.7
		return { y = -0.004 * loose - 1.3 * lift, angle = -math.rad(1.1 * loose + 7 * lift),
			sx = 1 - 0.05 * loose - 0.05 * lift, sy = 1 - 0.085 * loose - 0.06 * lift }
	end
	if t < swap.ON then return nil end
	if t < swap.SEAT then
		local k = (t - swap.ON) / (swap.SEAT - swap.ON)
		local far = (1 - k) ^ 1.7
		return { y = -1.3 * far, angle = math.rad(5.5 * far), sx = 0.955 - 0.05 * far, sy = 0.94 - 0.06 * far }
	end
	-- le contact : elle se plaque, dépasse un peu et revient
	local s = clamp((t - swap.SEAT) / (swap.DONE - swap.SEAT), 0, 1)
	local bounce = math.cos(s * 2.6 * math.pi) * math.exp(-4.2 * s) * (1 - s)
	return { y = 0.018 * math.sin(s * 2.6 * math.pi) * math.exp(-3.6 * s) * (1 - s), angle = 0,
		sx = 1 - 0.045 * bounce, sy = 1 - 0.06 * bounce }
end

--- « Mouvements réduits » : rien ne bouge, l'une s'efface puis l'autre paraît.
function swap.fade(t)
	if t < swap.ON then return 1 - smooth(0.08, swap.OFF, t) end
	return smooth(swap.ON, swap.SEAT + 0.1, t)
end

local state

function swap.getState() return state end

--- Le joueur a les mains libres pour le geste : ni tir, ni recharge, ni état occupé.
local function handsFree(player)
	if player.canInteractWithObjects and player:canInteractWithObjects() == false then return false end
	local weapon = player.weapon
	if not weapon then return true end
	return not (weapon.getBusyForReload and weapon:getBusyForReload())
		and not (weapon.isFiring and weapon:isFiring())
end

--- Vu de dessus : la main prend le masque puis revient au visage, au rythme de l'écran.
local function gesture(player)
	local avatar, animation = player and player.avatar, player and player.takeItemAnimation
	if not (avatar and avatar.setAnimation and animation and tdas and tdas.ANIMATION_TYPES) then return end
	if handsFree(player) then
		avatar:setAnimation(animation, 1 / swap.DONE, tdas.ANIMATION_TYPES.PLAYONCE, true)
	end
end

--- Le masque porté va être remplacé : à appeler juste avant mask:equip().
-- @param mask le masque de gasmask.lua ; splats le sang sur son verre
-- @return faux si le bord n'est pas encore peint : le masque change d'un coup
function swap.begin(mask, splats, player, reduced)
	if not rim or failed then return false end
	state = { t = 0, mask = mask, reduced = reduced == true, integrity = mask:level(), exposure = mask:exposure(),
		air = mask:protecting() and mask.air or 0, spores = mask.spores, blood = splats }
	local ok, err = pcall(gesture, player)
	if not ok then log.write('[masque] geste du joueur : ' .. tostring(err)) end
	gasmask_audio.cue('ds_mask_creak', 0.3, 0.85, 'swap')
	return true
end

--- @param frozen mort ou cinématique
function swap.update(dt, frozen)
	if job then
		local ok, over = pcall(spread.step, job)
		if not ok then fail(over) end
		if not ok or over then job = nil end
	end
	if not state then return end
	if frozen then return swap.stop() end
	local before = state.t
	state.t = before + dt
	if state.mask.integrity < 1 and state.t < swap.SEAT - swap.SLAM then
		state.t, state.struck = swap.SEAT - swap.SLAM, true
	end
	if before < swap.DON and state.t >= swap.DON and sound and sound.play then
		pcall(sound.play, sound, 'equip_kevlar', nil, nil, nil, 0.5)
	end
	if state.t >= swap.OFF and not state.bared then -- les traces de mains partent avec le verre
		state.bared = true
		local seen = state.signs
		if seen then seen.marks = {} end
	end
	if state.t >= swap.DONE then swap.stop() end
end

function swap.stop() state = nil end

--- Le souffle est retenu. Pas à la première image : gasmask_audio y apprend que le masque est
-- neuf ; ni après un coup : elle doit entendre le verre se fêler.
function swap.holding()
	return state ~= nil and state.t > 0 and state.t < swap.BREATH and not state.struck
end

--- L'état montré par la visière (gasmask_view.set) : l'ancien masque tant qu'il est là.
-- seat : sa place ; bare : visage nu ; fade : son opacité ; airLeft : ce qui reste d'air toxique
function swap.model(m)
	if not state then return m end
	local t = state.t
	state.signs = m.signs
	m.swapping = true
	if t < swap.ON then
		m.integrity, m.exposure, m.air = state.integrity, state.exposure, state.air
		m.blood, m.spores = state.blood, state.spores
	elseif state.integrity <= 0 then
		m.airLeft = 1 - smooth(swap.ON, swap.SEAT, t)
	end
	m.bare = t >= swap.OFF and t < swap.ON
	if state.reduced then m.fade = swap.fade(t) else m.seat = swap.pose(t) end
	return m
end

-- --- Le dessin ---------------------------------------------------------------------------

--- Dessine draw() à la place de la visière ; sans geste, tel quel.
function swap.apply(g, seat, w, h, draw)
	if not seat then return draw() end
	g.push()
	g.translate(w / 2, seat.y * h)
	g.rotate(seat.angle)
	g.scale(seat.sx, seat.sy)
	g.translate(-w / 2, 0)
	local ok, err = pcall(draw)
	g.pop()
	if not ok then error(err, 0) end
end

--- La même place pour le shader : de l'écran vers la visière, moins l'identité (0..1). Tout à
-- zéro : la visière est en place.
function swap.rows(seat, w, h)
	if not seat then return { 0, 0, 0 }, { 0, 0, 0 } end
	local c, s = math.cos(seat.angle), math.sin(seat.angle)
	local cx, top = w / 2, seat.y * h
	return { c / seat.sx - 1, s * h / (seat.sx * w), (-c * cx - s * top) / (seat.sx * w) + 0.5 },
		{ -s * w / (seat.sy * h), c / seat.sy - 1, (s * cx - c * top) / (seat.sy * h) }
end

--- Le bord du masque, autour de l'écran ; dans swap.apply.
function swap.drawRim(g, w, h)
	if not rim then return end
	local sx, sy = w / W, h / H
	g.setColor(255, 255, 255, 255)
	for _, p in ipairs(quads) do g.draw(rim, p.quad, p.x * sx, p.y * sy, 0, sx, sy) end
end

return swap
