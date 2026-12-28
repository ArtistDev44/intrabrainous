-- DEAD SIGNAL — la base du mode « Ravitaillement éloigné » (tenue par scripts/turrets.lua).
--
-- Un avant-poste au croisement de deux rues, autour du départ du joueur. Au centre, l'émetteur que
-- les infectés veulent détruire. Jusqu'à trois lignes concentriques le ferment entièrement : la
-- grande enceinte (demi-côté 264), là dès le départ ; puis, achetées à l'établi (base.LINES), le dernier
-- rempart autour de l'émetteur et la ligne du milieu. Chaque ligne a ses portes. L'établi, les
-- grenades, les munitions et les soins sont entre le dernier rempart et la ligne du milieu. Sur QUARANTAINE, la carte ferme les angles (véhicules, sacs, bâches :
-- tools/map_antidote/carte_quarantaine.py) ; aucune coordonnée de carte n'est écrite ici.
--
-- Chaque tronçon debout a un corps (scripts/barriers.lua) : un mur arrête le joueur et les
-- infectés, une porte n'arrête que les infectés ; balles et regards passent par-dessus. Abattu, mur
-- ou porte, il ne reste que des gravats que tout le monde franchit.
--
-- API du jeu (_reference/api_dump/) : weapons:instantiate('frag'), weapon:setOwner,
-- player:addWeapon (comme la dotation du contrôleur), getWeaponByID, getAmmo / setAmmo /
-- giveAmmo (actor src 1017, 1034) ; game/weapons/frag.lua : ammoType 'frag', maxAmmo 2 ;
-- actor getHealth / getMaxHealth / changeHealth.
local config = require('scripts/config')
local settings = require('scripts/settings')

local base = {}

base.GRENADE = 'frag'
base.THICK = 12 -- épaisseur d'un tronçon (px)
local HALF_WALL = 32

local function cfg() return config.turrets.base end

local function distance(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
-- Barricades : côté (axe de la longueur, sens vers l'extérieur), milieux des tronçons le long du
-- côté. La rue fait 192 px : trois tronçons de 64, la porte au milieu.
local WIDE = 33
local OUTER_AT = { -231, -165, -99, -33, 33, 99, 165, 231 }
base.SIDES = {
	{ id = 'n', axis = 'x', out = -1, at = OUTER_AT, door = -33, half = WIDE },
	{ id = 's', axis = 'x', out = 1, at = OUTER_AT, door = 33, half = WIDE },
	{ id = 'w', axis = 'y', out = -1, at = OUTER_AT, door = -33, half = WIDE },
	{ id = 'e', axis = 'y', out = 1, at = OUTER_AT, door = 33, half = WIDE },
}
-- La ligne du milieu : en travers des quatre rues, les angles fermés par ce que la carte y a mis.
base.MIDDLE = {
	{ id = 'n', axis = 'x', out = -1, at = { -64, 0, 64 }, door = 0 },
	{ id = 's', axis = 'x', out = 1, at = { -64, 0, 64 }, door = 0 },
	{ id = 'w', axis = 'y', out = -1, at = { -64, 0, 64 }, door = 0 },
	{ id = 'e', axis = 'y', out = 1, at = { -64, 0, 64 }, door = 0 },
}
-- Le dernier rempart, autour de l'émetteur.
base.INNER = {
	{ id = 'n', axis = 'x', out = -1, at = { -32, 32 }, door = -32 },
	{ id = 's', axis = 'x', out = 1, at = { -32, 32 }, door = 32 },
	{ id = 'w', axis = 'y', out = -1, at = { -32, 32 } },
	{ id = 'e', axis = 'y', out = 1, at = { -32, 32 } },
}
-- Les lignes achetables, dans l'ordre : la deuxième puis la troisième.
base.LINES = { { base.INNER, 'innerHalf' }, { base.MIDDLE, 'middleHalf' } }
base.STATIONS = { { 'bench', -92, -92 }, { 'ammo', 92, -92 }, { 'grenade', -92, 92 }, { 'med', 92, 92 },
	{ 'molotov', -132, 48 } }
-- Douze emplacements : huit derrière la grande enceinte, quatre derrière la ligne du milieu.
base.PADS = {
	{ 48, -220 }, { -48, 220 }, { -220, -48 }, { 220, 48 }, { -48, -220 }, { 48, 220 }, { -220, 48 }, { 220, -48 },
	{ 0, -120 }, { 0, 120 }, { -120, 0 }, { 120, 0 },
}

--- Un tronçon n'est omis que s'il est tout entier dans un bâtiment ou une épave de la carte.
local function open(walkable, x, y, axis, half)
	for d = -half + 4, half - 3, 8 do
		if axis == 'x' and walkable(x + d, y) or axis == 'y' and walkable(x, y + d) then return true end
	end
	return false
end

local function addLine(b, walkable, sides, half)
	local c = cfg()
	for _, side in ipairs(sides) do
		for _, along in ipairs(side.at) do
			local x, y = b.x + along, b.y + side.out * half
			if side.axis == 'y' then x, y = b.x + side.out * half, b.y + along end
			local reach = side.half or HALF_WALL
			if open(walkable, x, y, side.axis, reach) then
				b.segments[#b.segments + 1] = { x = x, y = y, axis = side.axis, out = side.out,
					along = along, half = reach, hp = c.wallHp[b.wallLevel], layer = half, side = side.id,
					door = along == side.door }
			end
		end
	end
end

--- @param walkable fonction(x, y) : un segment ou un poste dans un mur n'est pas posé.
-- @param fit base_site.fit, sur les cartes qui n'ont pas été faites pour l'avant-poste.
function base.new(cx, cy, walkable, fit)
	local c = cfg()
	local b = { x = cx, y = cy, half = c.half, middle = c.middleHalf, inner = c.innerHalf,
		wallLevel = 1, storeLevel = 1, lines = 1, walkable = walkable, fit = fit,
		segments = {}, stations = {}, pads = {}, stock = {},
		emitter = { x = cx, y = cy, hp = config.emitter.hp, max = config.emitter.hp } }
	addLine(b, walkable, base.SIDES, c.half)
	for _, s in ipairs(base.STATIONS) do
		local x, y = cx + s[2], cy + s[3]
		if fit then x, y = fit.snap(x, y) end
		b.stations[#b.stations + 1] = { kind = s[1], x = x, y = y }
	end
	for _, p in ipairs(base.PADS) do
		local x, y = cx + p[1], cy + p[2]
		if fit then x, y = fit.snap(x, y, true) end
		b.pads[#b.pads + 1] = { x = x, y = y }
	end
	if fit then fit.unseal(b) end
	for kind, n in pairs(c.startStock) do b.stock[kind] = n end
	return b
end

--- Élève la ligne suivante, au niveau actuel des barricades. Ses corps attendent que la place
-- soit libre (scripts/barriers.lua) et ses portes laissent toujours sortir le joueur.
function base.buildLine(b)
	local line = base.LINES[b.lines]
	if not line then return false end
	addLine(b, b.walkable, line[1], cfg()[line[2]])
	b.lines = b.lines + 1
	if b.fit then b.fit.unseal(b) end
	return true
end

function base.station(b, kind)
	for _, s in ipairs(b.stations) do
		if s.kind == kind then return s end
	end
end

--- Poste (hors établi) à portée du joueur.
function base.stationAt(b, x, y)
	for _, s in ipairs(b.stations) do
		if s.kind ~= 'bench' and distance(x, y, s.x, s.y) <= cfg().stationReach then return s end
	end
end

--- Emplacement libre le plus proche, à portée d'aimantation.
function base.pad(b, x, y, taken)
	for _, p in ipairs(b.pads) do
		if distance(x, y, p.x, p.y) <= cfg().padSnap and not taken(p.x, p.y) then return p end
	end
end

--- Dans l'enceinte de demi-côté `half` (la grande par défaut) ?
function base.inside(b, x, y, half)
	half = half or b.half
	return math.abs(x - b.x) < half and math.abs(y - b.y) < half
end

--- Point d'un tronçon le plus proche de (x, y). @return distance, x, y
function base.nearest(s, x, y)
	local fx, fy = s.x, s.y
	if s.axis == 'x' then fx = math.max(s.x - s.half, math.min(s.x + s.half, x))
	else fy = math.max(s.y - s.half, math.min(s.y + s.half, y)) end
	return distance(x, y, fx, fy), fx, fy
end

local function crosses(ax, ay, bx, by, cx, cy, dx, dy)
	local function turn(px, py, qx, qy, rx, ry) return (qx - px) * (ry - py) - (qy - py) * (rx - px) end
	return turn(ax, ay, bx, by, cx, cy) * turn(ax, ay, bx, by, dx, dy) < 0
		and turn(cx, cy, dx, dy, ax, ay) * turn(cx, cy, dx, dy, bx, by) < 0
end

--- Un tronçon debout sépare-t-il ces deux points ? (coup, morsure ou bond à travers)
function base.walled(b, x1, y1, x2, y2)
	for _, s in ipairs(b.segments) do
		if s.hp > 0 then
			local dx, dy = s.axis == 'x' and s.half or 0, s.axis == 'y' and s.half or 0
			if crosses(x1, y1, x2, y2, s.x - dx, s.y - dy, s.x + dx, s.y + dy) then return true end
		end
	end
	return false
end

local function sideOf(b, x, y)
	local dx, dy = x - b.x, y - b.y
	if math.abs(dx) > math.abs(dy) then return dx > 0 and 'e' or 'w' end
	return dy > 0 and 's' or 'n'
end

--- Ce qu'un infecté doit faire pour aller de (zx, zy) à (gx, gy) quand une enceinte les sépare :
-- frapper le tronçon qui est sur son chemin, ou passer par la brèche voisine.
-- @return nil (rien entre eux) ; { x, y, faceX, faceY, wall = tronçon } ; ou { x, y, waypoint = true }
function base.route(b, zx, zy, gx, gy)
	local layers = { b.half, b.middle, b.inner }
	local outward = not base.inside(b, zx, zy, b.inner) and base.inside(b, zx, zy)
		and not base.inside(b, gx, gy)
	local first, last, step = 1, #layers, 1
	-- Du dedans vers le dehors, l'enceinte la plus proche d'abord.
	if outward or base.inside(b, zx, zy, b.inner) then first, last, step = #layers, 1, -1 end
	local c = cfg()
	for i = first, last, step do
		local half = layers[i]
		local zin, gin = base.inside(b, zx, zy, half), base.inside(b, gx, gy, half)
		if zin ~= gin then
			local ox, oy = zx, zy
			if zin then ox, oy = gx, gy end
			local side = sideOf(b, ox, oy)
			local horizontal = side == 'n' or side == 's'
			local za = horizontal and zx - b.x or zy - b.y
			local zc = horizontal and zy - b.y or zx - b.x
			local ga = horizontal and gx - b.x or gy - b.y
			local gc = horizontal and gy - b.y or gx - b.x
			local out = (side == 's' or side == 'e') and 1 or -1
			-- Là où la ligne droite vers le but coupe ce côté.
			local at = za
			local span = gc - zc
			if math.abs(span) > 1 then
				local t = (out * half - zc) / span
				if t >= 0 and t <= 1 then at = za + (ga - za) * t end
			end
			local wall, gap, gapDistance = nil, nil, c.gapDetour
			local wallDistance = math.huge
			for _, s in ipairs(b.segments) do
				if s.layer == half and s.side == side then
					local d = math.max(0, math.abs(at - s.along) - s.half)
					if s.hp <= 0 then
						local far = math.abs(at - s.along)
						if far <= gapDistance then gap, gapDistance = s, far end
					elseif d < wallDistance then
						wall, wallDistance = s, d
					end
				end
			end
			local function point(along, across)
				if horizontal then return b.x + along, b.y + across end
				return b.x + across, b.y + along
			end
			if gap then
				-- D'abord en face de la brèche, puis au travers.
				local from = zin and -1 or 1 -- côté de départ, vers l'extérieur
				local aligned = math.abs(za - gap.along) <= gap.half - 12
				local x, y = point(gap.along, out * (half - from * 28))
				if not aligned and (math.abs(zc) - half) * from > -4 then
					x, y = point(gap.along, out * (half + from * 28))
				end
				return { x = x, y = y, waypoint = true }
			end
			if wall then
				-- Arrondi à 16 px : les voisins visent le même point et partagent son chemin.
				local along = math.floor(za / 16 + 0.5) * 16
				along = math.max(wall.along - wall.half + 8, math.min(wall.along + wall.half - 8, along))
				local from = zin and -1 or 1
				local x, y = point(along, out * (half + from * c.standOff))
				local fx, fy = point(along, out * half)
				return { x = x, y = y, faceX = fx, faceY = fy, wall = wall }
			end
		end
	end
	return nil
end

--- Les rectangles des corps à poser (scripts/barriers.lua), réutilise `out`.
function base.rects(b, out)
	local n = 0
	for _, s in ipairs(b.segments) do
		n = n + 1
		local r = out[n] or {}
		out[n] = r
		r.key, r.x, r.y, r.door, r.solid = s, s.x, s.y, s.door, s.hp > 0
		r.w, r.h = s.half * 2, base.THICK
		if s.axis == 'y' then r.w, r.h = base.THICK, s.half * 2 end
	end
	local e, size = b.emitter, config.emitter.size
	n = n + 1
	local r = out[n] or {}
	out[n] = r
	r.key, r.x, r.y, r.door, r.solid, r.w, r.h = e, e.x, e.y, false, e.hp > 0, size, size
	for i = #out, n + 1, -1 do out[i] = nil end
	return out
end

--- Les portes s'effacent devant le joueur : le dessin seulement, le corps arrête les infectés.
function base.updateDoors(b, x, y)
	for _, s in ipairs(b.segments) do
		if s.door then s.open = s.hp > 0 and x ~= nil and base.nearest(s, x, y) <= cfg().doorOpen end
	end
end

--- @return vrai quand l'émetteur vient de tomber
function base.damageEmitter(b, amount)
	amount = amount * settings.scale('baseDamage')
	local e = b.emitter
	if e.hp <= 0 then return false end
	e.hp = math.max(0, e.hp - amount)
	return e.hp <= 0
end

function base.emitterNear(b, x, y)
	local e = b.emitter
	if e.hp < e.max and distance(x, y, e.x, e.y) <= config.emitter.repairReach then return e end
end

function base.repairEmitter(b)
	local e = b.emitter
	e.hp = math.min(e.max, e.hp + config.emitter.repairAmount)
end

function base.wallMax(b) return cfg().wallHp[b.wallLevel] end

--- Barrière abîmée ou abattue à portée de main, depuis l'intérieur comme depuis l'extérieur.
function base.damagedWall(b, x, y)
	local best, bestDistance, bx, by = nil, cfg().wallReach, nil, nil
	for _, s in ipairs(b.segments) do
		if s.hp < base.wallMax(b) then
			local d, fx, fy = base.nearest(s, x, y)
			if d <= bestDistance then best, bestDistance, bx, by = s, d, fx, fy end
		end
	end
	return best, bx, by
end

function base.repairWall(b, segment) segment.hp = base.wallMax(b) end

--- @return vrai quand la barrière vient de céder
function base.damageWall(segment, amount)
	if segment.hp <= 0 then return false end
	segment.hp = segment.hp - amount * settings.scale('baseDamage')
	return segment.hp <= 0
end

local function repair(b)
	for _, s in ipairs(b.segments) do s.hp = base.wallMax(b) end
end

function base.capacity(b, kind) return cfg().capacity[kind][b.storeLevel] end

--- Vague nettoyée : un de plus à chaque poste, jusqu'à sa capacité.
function base.restock(b)
	for kind in pairs(cfg().capacity) do
		b.stock[kind] = math.min(base.capacity(b, kind), b.stock[kind] + 1)
	end
end

--- Ferraille demandée par un article de l'établi ('repair', 'walls', 'stores'), ou nil s'il n'y
-- a plus rien à acheter.
function base.price(b, item)
	local c = cfg()
	if item == 'repair' then
		for _, s in ipairs(b.segments) do
			if s.hp < base.wallMax(b) then return c.repairPrice end
		end
	elseif item == 'walls' then
		return c.wallPrice[b.wallLevel]
	elseif item == 'stores' then
		return c.storePrice[b.storeLevel]
	elseif item == 'line' then
		return c.linePrice[b.lines]
	end
end

--- Applique un achat déjà payé. Une barrière améliorée est neuve.
function base.apply(b, item)
	if item == 'repair' then
		repair(b)
	elseif item == 'walls' then
		b.wallLevel = b.wallLevel + 1
		repair(b)
	elseif item == 'stores' then
		b.storeLevel = b.storeLevel + 1
	elseif item == 'line' then
		base.buildLine(b)
	end
end

-- ---------------------------------------------------------------------------
-- Ce que les postes donnent au joueur
-- ---------------------------------------------------------------------------

local function setAmmo(player, id, amount)
	if player.setAmmo then
		player:setAmmo(id, amount)
	else
		player:giveAmmo(id, amount - (player:getAmmo(id) or 0))
	end
end

--- Une grenade du jeu, en plus de celles portées (maximum du jeu : 2).
-- @return 'ok' ou 'full' ; lève une erreur si l'arme ne peut pas être donnée
local function grenade(player, id)
	id = id or base.GRENADE
	local weapon = player:getWeaponByID(id)
	local have = weapon and player:getAmmo(id) or 0
	if weapon and have >= (weapon.maxAmmo or 2) then return 'full' end
	if not weapon then
		weapon = weapons:instantiate(id)
		if not weapon then error('grenade inconnue') end
		if weapon.setOwner then weapon:setOwner(player) end
		player:addWeapon(weapon, false, nil, nil, true)
	end
	setAmmo(player, id, have + 1)
	return 'ok'
end

local function ammo(player, owner)
	player:giveAmmo(config.ammo.pistolAmmoID, cfg().ammoPistol)
	if owner.shotgunGiven then player:giveAmmo(config.ammo.shotgunAmmoID, cfg().ammoShotgun) end
	if owner.syncEconomyFromGame then owner:syncEconomyFromGame() end
	return 'ok'
end

local function med(player)
	local health, max = player:getHealth(), player:getMaxHealth()
	if health >= max then return 'full' end
	player:changeHealth(math.min(max - health, math.floor(max * cfg().medShare + 0.5)))
	return 'ok'
end

local GIVE = { grenade = function(player) return grenade(player) end, ammo = ammo, med = med,
	molotov = function(player) return grenade(player, 'molotov') end }

--- Prendre au poste donnerait-il quelque chose au joueur ? (invite de touche)
function base.canTake(kind, player, owner)
	local ok, result = pcall(function()
		if kind == 'med' then return player:getHealth() < player:getMaxHealth() end
		if kind == 'grenade' or kind == 'molotov' then
			local id = kind == 'molotov' and 'molotov' or base.GRENADE
			local weapon = player:getWeaponByID(id)
			return not weapon or player:getAmmo(id) < (weapon.maxAmmo or 2)
		end
		local economy = owner and owner.economy
		if not economy then return true end
		return not economy:wouldRefusePickup(config.ammo.pistolAmmoID)
			or (owner.shotgunGiven and not economy:wouldRefusePickup(config.ammo.shotgunAmmoID)) and true or false
	end)
	return ok and result == true
end

--- Prend au poste. Le stock ne baisse que si le joueur a reçu quelque chose.
-- @return 'ok', 'full' (rien à ajouter) ou 'empty'
function base.take(b, kind, player, owner)
	if b.stock[kind] <= 0 then return 'empty' end
	local result = GIVE[kind](player, owner)
	if result == 'ok' then b.stock[kind] = b.stock[kind] - 1 end
	return result
end

-- ---------------------------------------------------------------------------
-- Dessin (coordonnées monde)
-- ---------------------------------------------------------------------------

--- Une marque au sol discrète : quatre petits angles usés.
local function drawPad(g, x, y)
	g.setColor(190, 200, 172, 120)
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			local cx, cy = x + sx * 11, y + sy * 11
			g.rectangle('fill', math.min(cx, cx - sx * 5), cy - (sy > 0 and 1 or 0), 5, 1)
			g.rectangle('fill', cx - (sx > 0 and 1 or 0), math.min(cy - sy, cy - sy * 5), 1, 4)
		end
	end
end

--- Les objets de l'avant-poste (éclairés par le jeu, sous les personnages).
-- @param sprite fonction(nom, x, y, degrés, ox, oy)
-- @param taken fonction(x, y) : une tourelle occupe cet emplacement
function base.draw(g, b, sprite, taken)
	for _, p in ipairs(b.pads) do
		if not taken(p.x, p.y) then drawPad(g, p.x, p.y) end
	end
	for _, s in ipairs(b.segments) do
		local degrees = s.axis == 'x' and 0 or 90
		local name = 'ds_base_rubble'
		if s.hp > 0 then
			name = s.door and 'ds_base_gate_' .. b.wallLevel or 'ds_base_wall_' .. b.wallLevel
		end
		-- Devant le joueur, une porte disparaît : rien ne reste dans le passage.
		if not (s.hp > 0 and s.door and s.open) then
			local shake = (s.shake or 0) > 0 and math.sin(s.shake * 90) * 2 or 0
			sprite(name, s.x + (s.axis == 'y' and shake or 0), s.y + (s.axis == 'x' and shake or 0), degrees, 32, s.hp > 0 and 12 or 8)
		end
	end
	local e = b.emitter
	local ratio = e.hp / e.max
	local look = e.hp <= 0 and 3 or ratio <= config.emitter.damaged and 2 or 1
	local jolt = (e.shake or 0) > 0 and math.sin(e.shake * 90) * 2 or 0
	sprite('ds_emitter_' .. look, e.x + jolt, e.y, 0, 24, 24)
	for _, s in ipairs(b.stations) do
		if s.kind == 'grenade' then
			sprite('ds_base_rack', s.x, s.y, 0, 24, 14)
			-- Une grenade dessinée par grenade en réserve.
			for i = 1, b.stock.grenade do
				sprite('ds_base_grenade', s.x - 20 + (i - 1) * 8, s.y, 0, 4, 5)
			end
		elseif s.kind == 'molotov' then
			sprite('ds_base_molotov', s.x, s.y, 0, 18, 12)
			for i = 1, b.stock.molotov do
				sprite('ds_base_bottle', s.x - 14 + (i - 1) * 6, s.y - 3, 0, 3, 7)
			end
		elseif s.kind == 'ammo' then
			sprite('ds_base_ammo', s.x, s.y, 0, 18, 12)
		elseif s.kind == 'med' then
			sprite('ds_base_med', s.x, s.y, 0, 18, 12)
		end
	end
end

--- La santé des barrières abîmées et de l'émetteur.
function base.drawBars(g, b)
	for _, s in ipairs(b.segments) do
		if s.hp > 0 and s.hp < base.wallMax(b) then
			g.setColor(8, 8, 10, 200)
			g.rectangle('fill', s.x - 11, s.y - 2, 22, 3)
			g.setColor(216, 212, 201, 230)
			g.rectangle('fill', s.x - 10, s.y - 1, 20 * s.hp / base.wallMax(b), 1)
		end
	end
	local e = b.emitter
	if e.hp > 0 and e.hp < e.max then
		local low = e.hp / e.max <= config.emitter.damaged
		g.setColor(8, 8, 10, 220)
		g.rectangle('fill', e.x - 19, e.y - 29, 38, 5)
		if low then g.setColor(225, 70, 55, 255) else g.setColor(216, 212, 201, 255) end
		g.rectangle('fill', e.x - 18, e.y - 28, 36 * e.hp / e.max, 3)
	end
end

--- Sur le noir : le voyant et l'onde de l'émetteur, pour le retrouver la nuit et en vision
-- nocturne. Plus rien quand il est détruit.
function base.drawSignal(g, b, time)
	local e = b.emitter
	if e.hp <= 0 then return end
	local low = e.hp / e.max <= config.emitter.damaged
	local period = low and 0.6 or 2
	local phase = time % period / period
	if low then g.setColor(255, 90, 60, 200 * (1 - phase)) else g.setColor(148, 224, 214, 150 * (1 - phase)) end
	g.circle('line', e.x, e.y - 8, 5 + phase * 26)
	if low then g.setColor(255, 90, 60, 255) else g.setColor(200, 255, 240, 255) end
	g.rectangle('fill', e.x - 1, e.y - 17, 3, 3)
end

return base
