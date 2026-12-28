-- DEAD SIGNAL — en mode zombie : écrans éteints, voitures et billets usés.
--
-- Aucune image livrée ni modifiée sur le disque : les morceaux des planches du joueur sont
-- retraités en mémoire et posés sur la texture du jeu (Image:replacePixels, comme
-- zombie_painter), puis les pixels d'origine sont reposés à la sortie du mode. Les objets
-- gardent leur nom d'image : ni les collisions ni les sauvegardes ne changent.
--
-- Caméras, poste de surveillance et son de télé ne sont changés que sur l'objet en mémoire
-- (rien de ce que les objets sauvegardent) :
--   - security_camera : retirée des objets mis à jour (ni rotation ni détection), cône éteint ;
--   - security_monitor : « View cameras » refusé (getCanViewCams) ;
--   - environment_sound 'tv_loop' : muet (_startEmitting).
-- Les terminaux (objectifs de mission) restent utilisables : seule leur image s'assombrit.
local log = require('scripts/log')
local pixels = require('scripts/pixels')

local zombie_props = {}

-- Images écran : 'all' = toute l'image est un écran allumé ; 'blue' = seules les parties
-- bleutées (dalle) s'éteignent. monitor_3 et monitor_4 sont déjà noirs dans le jeu.
local SCREENS = {
	monitor_1 = 'all', monitor_2 = 'all',
	Laptop_1 = 'blue', laptop_2 = 'blue', medical_pc = 'blue', tablet = 'blue',
}

--- Famille d'une image du jeu : sorte ('screen', 'car', 'money', 'icon') et planche.
function zombie_props.kind(name)
	if SCREENS[name] then return 'screen', 'bs_objects' end
	if name:match('^Car_%d') or name:match('^police_car_%d') then return 'car', 'bs_objects' end
	if name:match('^money_stack_') or name:match('^money_pile_') or name:match('^money_palette') then
		return 'money', 'bs_objects'
	end
	if name == 'money_pickup_wad_of_cash' then return 'icon', 'bs_ui' end
end

local floor = math.floor

--- Bruit reproductible, de 0 à 1.
local function hash(x, y, seed)
	local h = (x * 7919 + y * 104729 + seed * 12979) % 65521
	h = (h * h + h * 31 + 17) % 65521
	return h / 65521
end

local function noise(x, y, cell, seed)
	local gx, gy = floor(x / cell), floor(y / cell)
	local fx, fy = x / cell - gx, y / cell - gy
	local top = hash(gx, gy, seed) * (1 - fx) + hash(gx + 1, gy, seed) * fx
	local low = hash(gx, gy + 1, seed) * (1 - fx) + hash(gx + 1, gy + 1, seed) * fx
	return top * (1 - fy) + low * fy
end

local function mix(a, b, t) return a + (b - a) * t end

local EFFECTS = {}

function EFFECTS.screen(r, g, b, _, _, _, mode)
	if mode == 'blue' and b <= r + 24 then return r, g, b end
	local v = 12 + (r * 0.3 + g * 0.59 + b * 0.11) * 0.1
	return v, v, v + 5
end

function EFFECTS.car(r, g, b, x, y, seed)
	local lum = r * 0.3 + g * 0.59 + b * 0.11
	if lum < 34 then return r, g, b end -- contour
	if g > r * 1.4 and lum < 100 then -- vitres ternies
		local haze = 0.35 + 0.35 * noise(x, y, 5, seed + 3)
		return mix(r, 88, haze), mix(g, 84, haze), mix(b, 68, haze)
	end
	local grime = 0.5 + 0.5 * noise(x, y, 11, seed + 1)
	r, g, b = mix(r, lum * 0.92, 0.45 * grime), mix(g, lum * 0.85, 0.45 * grime),
		mix(b, lum * 0.68, 0.45 * grime)
	local rust = noise(x, y, 8, seed) * 0.72 + noise(x, y, 3, seed + 2) * 0.28
	if rust > 0.6 then
		local t = math.min(1, (rust - 0.6) * 7)
		local shade = 0.55 + lum / 340 + (hash(x, y, seed) - 0.5) * 0.3
		r, g, b = mix(r, 138 * shade, t), mix(g, 70 * shade, t), mix(b, 34 * shade, t)
	elseif hash(x, y, seed + 5) > 0.9 then
		r, g, b = r * 0.72, g * 0.7, b * 0.66
	end
	return r, g, b
end

function EFFECTS.money(r, g, b, x, y, seed)
	local lum = r * 0.3 + g * 0.59 + b * 0.11
	r, g, b = mix(r, lum, 0.45) * 0.86, mix(g, lum, 0.45) * 0.76, mix(b, lum, 0.45) * 0.56
	if noise(x, y, 4, seed) > 0.6 then r, g, b = r * 0.66, g * 0.6, b * 0.52 end -- taches
	-- plis : un trait sombre bordé d'un trait clair
	local fold = (x + 2 * y + seed) % 9
	if fold == 0 then return r * 0.7, g * 0.7, b * 0.7 end
	if fold == 1 then return r * 1.18, g * 1.18, b * 1.12 end
	return r, g, b
end

-- L'icône du HUD reste lisible : salie, mais sans changer de teinte.
function EFFECTS.icon(r, g, b, x, y, seed)
	if noise(x, y, 7, seed) > 0.56 then return r * 0.62 + 14, g * 0.55 + 8, b * 0.45 end
	if (x - y + seed) % 13 == 0 then return r * 0.7, g * 0.7, b * 0.7 end
	return r, g, b
end

local function seedOf(name)
	local seed = 0
	for i = 1, #name do seed = (seed * 31 + name:byte(i)) % 9973 end
	return seed
end

--- Octets RVBA d'une image -> octets retraités. La transparence ne change pas.
function zombie_props.wear(name, w, h, bytes)
	local kind = zombie_props.kind(name)
	local effect, mode, seed = EFFECTS[kind], SCREENS[name], seedOf(name)
	local piece = { w = w, h = h, bytes = bytes }
	local cells, n = {}, 0
	for y = 0, h - 1 do
		for x = 0, w - 1 do
			local r, g, b, a = pixels.get(piece, x, y)
			if a > 0 then
				r, g, b = effect(r, g, b, x, y, seed, mode)
				r = math.max(0, math.min(255, floor(r)))
				g = math.max(0, math.min(255, floor(g)))
				b = math.max(0, math.min(255, floor(b)))
			end
			n = n + 1
			cells[n] = pixels.pack(r, g, b, a)
		end
	end
	return pixels.join(cells, n)
end

local prepared -- { {texture, x, y, clean, worn} }, gardé d'une carte à l'autre
local painted = false
local world, undo -- carte dont les objets sont changés, et comment les rendre

local function prepare(api, quads)
	local bySheet = {}
	for name, quad in pairs(quads) do
		local kind, sheet = zombie_props.kind(tostring(name))
		if kind and quad.texture and quad.texture.replacePixels then
			bySheet[sheet] = bySheet[sheet] or {}
			table.insert(bySheet[sheet], { name = name, quad = quad })
		end
	end
	local list = {}
	for sheetName, entries in pairs(bySheet) do
		local sheet = pixels.gameSheet(api, sheetName)
		local ok, err = pcall(function()
			local width, height = sheet.data:getWidth(), sheet.data:getHeight()
			for _, entry in ipairs(entries) do
				local quad = entry.quad
				if tonumber(quad.imgW) == width and tonumber(quad.imgH) == height then
					local x, y = tonumber(quad.x), tonumber(quad.y)
					local w, h = tonumber(quad.w), tonumber(quad.h)
					local piece = pixels.crop(api, sheet, x, y, w, h)
					list[#list + 1] = { texture = quad.texture, x = x, y = y,
						clean = pixels.toData(api, w, h, piece.bytes),
						worn = pixels.toData(api, w, h, zombie_props.wear(entry.name, w, h, piece.bytes)) }
				end
			end
		end)
		pixels.close(sheet)
		if not ok then log.write('[usure] planche ' .. sheetName .. ' : ' .. tostring(err)) end
	end
	return list
end

local function paint(field)
	for _, item in ipairs(prepared or {}) do
		local ok, err = pcall(item.texture.replacePixels, item.texture, item[field], 1, 1,
			item.x, item.y, false)
		if not ok then
			log.write('[usure] texture : ' .. tostring(err))
			return
		end
	end
end

-- Remplace une méthode sur l'objet seul (la classe reste intacte) et note comment la rendre.
local function override(object, key, fn)
	local own = rawget(object, key)
	rawset(object, key, fn)
	undo[#undo + 1] = function() rawset(object, key, own) end
end

local function shutDown(gameAPI, object)
	if object.class == 'security_monitor' then
		override(object, 'getCanViewCams', function() return false end)
	elseif object.class == 'environment_sound' and object.sound == 'tv_loop' then
		override(object, '_startEmitting', function() end)
		if object.emitting then pcall(object._stopEmitting, object) end
	elseif object.class == 'security_camera' and not object.broken then
		gameAPI.removeDynamicObject(object)
		undo[#undo + 1] = function()
			if object.broken then return end
			gameAPI.addDynamicObject(object)
			object:verifyCameraState()
		end
		if object.lightBuffer then object:disableLight() end
		if object.stopMalfunctionSound then pcall(object.stopMalfunctionSound, object) end
		if object.infoDisplay then pcall(object.infoDisplay.hide, object.infoDisplay) end
	end
end

--- Éteint et use la carte chargée. Sans effet si c'est déjà fait ; une panne est notée.
-- @param deps pour les essais : { love, quads, game }
function zombie_props.start(map, deps)
	deps = deps or {}
	local api = deps.love or love
	local quads = deps.quads or (quadLoader and quadLoader.allQuads)
	local gameAPI = deps.game or game
	if not painted and quads and api and api.image then
		if not prepared then
			local ok, list = pcall(prepare, api, quads)
			if ok then prepared = list else log.write('[usure] ' .. tostring(list)) end
		end
		if prepared then
			paint('worn')
			painted = true
		end
	end
	if world == map then return end
	world, undo = map, {}
	for _, object in ipairs(map and map.objects or {}) do
		local ok, err = pcall(shutDown, gameAPI, object)
		if not ok then log.write('[usure] ' .. tostring(object.class) .. ' : ' .. tostring(err)) end
	end
end

--- Rend le jeu tel qu'il était. Les objets d'une carte déjà fermée sont laissés.
function zombie_props.stop(deps)
	if painted then
		paint('clean')
		painted = false
	end
	local gameAPI = (deps and deps.game) or game
	if world and gameAPI and gameAPI.worldObject == world then
		for i = #undo, 1, -1 do
			local ok, err = pcall(undo[i])
			if not ok then log.write('[usure] remise en état : ' .. tostring(err)) end
		end
	end
	world, undo = nil, nil
end

--- Essais : oublie les images préparées.
function zombie_props.reset() prepared, painted, world, undo = nil, false, nil, nil end

return zombie_props
