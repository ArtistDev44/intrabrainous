-- DEAD SIGNAL — les lieux nommés d'une carte à quartiers et leur spécialité.
-- Seule QUARANTAINE en a : partout ailleurs places.of rend nil et rien ne change.
-- Coordonnées en cases de 16 px (tools/map_antidote/carte_quarantaine.py, quarantaine_dehors.py).
local places = {}

local TILE = 16

places.KINDS = {
	health = { 'ds_loot_kind_health', 'healing' },
	parts = { 'ds_loot_kind_parts', 'scrap and turret parts' },
	arms = { 'ds_loot_kind_arms', 'weapons, ammo, grenades' },
	reserve = { 'ds_loot_kind_reserve', 'stores and planks' },
	alcohol = { 'ds_loot_kind_alcohol', 'Molotovs' },
}

local function place(id, name, kind, x0, y0, x1, y1, lx, ly)
	return { id = id, key = 'ds_place_' .. id, name = name, kind = kind,
		x0 = x0 * TILE, y0 = y0 * TILE, x1 = x1 * TILE, y1 = y1 * TILE, x = lx * TILE, y = ly * TILE }
end

places.MAPS = {
	quarantine = {
		list = {
			-- le quartier bouclé : un quart par commerce, son bâtiment et son aile
			place('pharmacy', 'Pharmacy', 'health', 56, 54, 170, 108, 144, 80),
			place('garage', 'Garage', 'parts', 170, 54, 284, 108, 196, 80),
			place('bar', 'Bar', 'alcohol', 56, 108, 170, 162, 144, 136),
			place('market', 'Supermarket', 'reserve', 170, 108, 284, 162, 196, 136),
			-- les dehors
			place('military', 'Military post', 'arms', 0, 0, 340, 54, 170, 42),
			place('camp', 'Evacuation camp', 'health', 0, 162, 340, 216, 170, 182),
			place('port', 'Dry port', 'reserve', 0, 54, 56, 162, 30, 108),
			place('station', 'Service station', 'parts', 284, 54, 340, 162, 310, 108),
		},
		-- la rue par laquelle arrive chaque direction d'attaque (far_days.DIRECTIONS)
		streets = {
			n = { 'ds_street_n', 'Roadblock Street' },
			e = { 'ds_street_e', 'Station Street' },
			s = { 'ds_street_s', 'Camp Street' },
			w = { 'ds_street_w', 'Port Street' },
		},
		-- où se font les objectifs du jour : { lieu, case x, case y }
		objectives = {
			generator = { { 'garage', 274, 80 }, { 'station', 312, 129 } },
			radio = { { 'military', 148, 46 } },
			beacon = { { 'camp', 170, 199 } },
		},
	},
}

function places.of(mapID) return places.MAPS[mapID] end

function places.byID(map, id)
	for _, p in ipairs(map and map.list or {}) do
		if p.id == id then return p end
	end
end

--- Le lieu qui contient ce point (px monde).
function places.at(map, x, y)
	for _, p in ipairs(map and map.list or {}) do
		if x >= p.x0 and x < p.x1 and y >= p.y0 and y < p.y1 then return p end
	end
end

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and value then return value end
	end
	return default
end

function places.name(p) return tr(p.key, p.name) end
function places.specialty(p) return tr(places.KINDS[p.kind][1], places.KINDS[p.kind][2]) end

return places
