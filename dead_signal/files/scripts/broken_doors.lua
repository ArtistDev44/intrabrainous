-- DEAD SIGNAL — portes cassées des missions de campagne (mode zombie).
--
-- Environ 7 portes simples sur 10 sont arrachées : la porte est retirée par le jeu
-- (door:remove, comme goon.bashDoor au troisième enfoncement : passage libre pour les pas,
-- la vue et les balles) et ses restes sont peints au sol (tools/generate_broken_doors.py).
--
-- Jamais cassées : portes verrouillées, à clé, à carte, coulissantes, de garage,
-- d'ascenseur, indestructibles, à dialogue, nommées (jacob_door...) ou citées par une
-- cinématique de la carte (KEEP, relevé dans les .gdsmap) ou un objectif (SCRIPTED).
--
-- Le choix ne dépend que de la carte (identifiant de la mission et de la porte, réglages
-- d'origine lus dans world.mapObjectDataBySMI) : le même après une mort ou un
-- chargement. Rien n'est ajouté à la sauvegarde ; tout est refait à chaque chargement.
--
-- Restes à la priorité 2.6 : sur les sols et les décalques d'abandon (2.5), sous les
-- murs, objets et personnages, dans l'image que le jeu éclaire (lumières, vision
-- nocturne et noir s'y appliquent). Voir scripts/decay.lua.
local log = require('scripts/log')
local campaign = require('scripts/campaign')

local broken_doors = {}

broken_doors.SHARE = 0.7
broken_doors.PRIORITY = 2.6
-- Portes que les cinématiques ouvrent ou ferment (actions « doorID » des cartes).
broken_doors.KEEP = {
	iv1_2 = 'door_u_96', iv1_3 = 'door_u_197', iv1_4 = 'door_u_14', iv1_5 = 'door_u_72',
	iv1_6 = 'door_u_21', iv2_map0 = 'door_u_21', iv2_map11 = 'door_u_82',
	iv2_map12_side = 'door_u_84', iv2_map13 = 'door_u_48', iv2_map17 = 'door_u_39',
	iv2_map3 = 'door_u_12', iv2_map6 = 'door_u_38', iv2_map9 = 'door_u_48',
	iv2_merc_map2 = 'door_u_84',
}
-- Portes que les objectifs du jeu nomment (game/objectives/iv2/*.lua) : ils les cherchent par
-- leur identifiant, elles doivent rester là.
broken_doors.SCRIPTED = {
	iv2_prologue_2 = { door_u_1 = true, door_u_2 = true, door_u_3 = true, door_u_4 = true,
		door_u_5 = true, door_u_6 = true },
	iv2_prologue_3_3 = { door_u_7 = true },
	iv2_prologue_4 = { door_u_5 = true, door_u_6 = true },
}

--- Porte dont une cinématique ou un objectif a besoin.
function broken_doors.isKept(mapID, id)
	local scripted = broken_doors.SCRIPTED[mapID]
	return broken_doors.KEEP[mapID] == id or (scripted ~= nil and scripted[id] == true)
end

local function dlog(msg) log.write(tostring(msg)) end

--- Tirage stable à partir d'un texte.
function broken_doors.hash(text)
	local h = 7
	for i = 1, #text do h = (h * 131 + text:byte(i)) % 1000003 end
	-- brassage : deux identifiants voisins ne doivent pas se suivre
	return (h * 7919 + math.floor(h / 97) * 104729) % 1000003
end

function broken_doors.isEligible(mapID, id, d)
	return not (d.locked or (d.key and d.key ~= '') or d.unbreakable or d.unbreakableWhenLocked
		or d.noLockpicking or d.lockedDaytime or d.interactDialogue or d.opened
		or broken_doors.isKept(mapID, id))
end

--- Portes à casser. Pure.
-- @param data mapObjectDataBySMI : [id] = réglages d'origine
-- @return liste de { id, x, y, angle (rad), side, variant, material }
function broken_doors.plan(mapID, data)
	local total, eligible = 0, {}
	for id, d in pairs(data or {}) do
		if type(id) == 'string' and id:find('^door_u_%d+$') and type(d) == 'table' then
			total = total + 1
			if broken_doors.isEligible(mapID, id, d) and (d.initX or d.x) and (d.initY or d.y) then
				eligible[#eligible + 1] = { id = id, d = d, roll = broken_doors.hash(mapID .. ':' .. id) }
			end
		end
	end
	table.sort(eligible, function(a, b)
		if a.roll ~= b.roll then return a.roll < b.roll end
		return a.id < b.id
	end)
	local list = {}
	for i = 1, math.min(#eligible, math.floor(total * broken_doors.SHARE + 0.5)) do
		local e = eligible[i]
		local d = e.d
		local closed = math.rad(tonumber(d.closedRotation) or 0)
		-- les restes partent du côté où le battant s'ouvrait
		local swing = math.sin(math.rad((tonumber(d.openRotation) or 90) - (tonumber(d.closedRotation) or 0)))
		local quad = tostring(d.quad or ''):lower()
		list[i] = {
			id = e.id, x = d.initX or d.x, y = d.initY or d.y, angle = closed,
			side = swing < -0.5 and -1 or swing > 0.5 and 1 or (e.roll % 2 == 0 and 1 or -1),
			variant = 1 + math.floor(e.roll / 11) % 3,
			material = quad:find('office', 1, true) and 'office'
				or quad:find('metal', 1, true) and 'metal' or 'wood',
			roll = e.roll,
		}
	end
	return list
end

-- Morceaux d'une porte, dans son repère : x le long du cadre (charnière à -24), y vers le
-- côté d'ouverture. { image, x, y, angle en degrés, origine x }.
local PIECES = {
	{ -- pendante : un reste tient à la charnière, l'autre bout est par terre
		{ 'jamb', 0, 0, 0 }, { 'splinters_1', 2, 9, 0 },
		{ 'stub', -23, 1, 68, 0 }, { 'half', 8, 19, 22 },
	},
	{ -- arrachée : le battant entier à côté du cadre
		{ 'jamb', 0, 0, 0 }, { 'splinters_2', -4, 8, 0 },
		{ 'leaf', 2, 21, 24 }, { 'splinters_1', 14, 30, 150 },
	},
	{ -- brisée en deux
		{ 'jamb', 0, 0, 0 }, { 'splinters_1', -6, 8, 0 }, { 'splinters_2', 8, 17, 180 },
		{ 'half', -12, 15, -28 }, { 'stub', 2, 27, 38, 0 },
	},
}

--- Images à poser pour ces portes. Pure.
function broken_doors.sprites(list)
	local out = {}
	for _, door in ipairs(list) do
		local ux, uy = math.cos(door.angle), math.sin(door.angle)
		local jitter = (door.roll % 13 - 6) / 100
		for _, piece in ipairs(PIECES[door.variant]) do
			local along, across = piece[2], piece[3] * door.side
			out[#out + 1] = {
				name = 'ds_door_' .. door.material .. '_' .. piece[1],
				x = door.x + ux * along - uy * across,
				y = door.y + uy * along + ux * across,
				angle = door.angle + math.rad(piece[4]) * door.side
					+ (piece[1] == 'jamb' and 0 or jitter),
				ox = piece[5], flip = piece[1] == 'jamb' and 1 or door.side,
			}
		end
	end
	return out
end

local state = { list = nil, batch = nil, object = nil, renderer = nil, failed = nil }

--- Retire les portes choisies de la carte chargée et retient où peindre leurs restes.
-- @return nombre de portes retirées
function broken_doors.apply(world, mapID)
	broken_doors.restore()
	if not campaign.isMission(mapID) then return 0 end
	local count = 0
	local ok, err = pcall(function()
		local list = broken_doors.plan(mapID, world.mapObjectDataBySMI)
		-- Une carte sans ennemi (appartement, prologue paisible) reste intacte.
		local enemies = false
		for id in pairs(world.mapObjectDataBySMI) do
			if type(id) == 'string' and id:find('^goon') then enemies = true break end
		end
		if not enemies then return end
		local chosen = {}
		for _, door in ipairs(list) do chosen[door.id] = true end
		local objects = world:getObjects()
		for i = #objects, 1, -1 do -- à rebours : remove() raccourcit la liste
			local door = objects[i]
			if door and door.class == 'door' and chosen[door.id] then
				local x, y, size = door.x, door.y, door.width or 48
				door:remove()
				count = count + 1
				if shadowMapping then
					shadowMapping:makeLightsRender(x - size / 2, y - size / 2, size, size)
				end
			end
		end
		state.list = list
	end)
	if not ok then dlog('portes cassées ERREUR : ' .. tostring(err)) end
	if count > 0 then dlog('portes cassées : ' .. count) end
	return count
end

--- À chaque image : pose la couche des restes (world:reset peut vider le priorityRenderer).
function broken_doors.draw()
	if not state.list or state.failed then return false end
	local target = priorityRenderer
	if not (target and target.add and target.remove) then return false end
	local ok, err = pcall(function()
		if not state.batch then
			local graphics, quads = love.graphics, quadLoader.allQuads
			local sheet = quads.ds_door_wood_leaf
			if not sheet then error('planche ds_doors absente', 0) end
			local sprites = broken_doors.sprites(state.list)
			local batch = graphics.newSpriteBatch(sheet.texture, math.max(1, #sprites), 'static')
			for _, s in ipairs(sprites) do
				local quad = quads[s.name].quad
				local _, _, w, h = quad:getViewport()
				batch:add(quad, s.x, s.y, s.angle, 1, s.flip, s.ox or w / 2, h / 2)
			end
			state.batch = batch
			state.object = { draw = function()
				local shader = graphics.getShader()
				if shader then graphics.setShader() end
				graphics.setColor(255, 255, 255, 255)
				graphics.draw(batch, 0, 0)
				if shader then graphics.setShader(shader) end
			end }
		end
		if type(target.activeRenderMap) ~= 'table' or target.activeRenderMap[state.object] == nil then
			target:add(state.object, broken_doors.PRIORITY)
		end
		state.renderer = target
	end)
	if not ok then
		state.failed = true
		dlog('restes des portes impossibles : ' .. tostring(err))
	end
	return ok
end

function broken_doors.restore()
	if state.object and state.renderer then
		pcall(state.renderer.remove, state.renderer, state.object)
	end
	if state.batch and state.batch.release then pcall(state.batch.release, state.batch) end
	state.list, state.batch, state.object, state.renderer, state.failed = nil, nil, nil, nil, nil
end

function broken_doors.getState() return state end

return broken_doors
