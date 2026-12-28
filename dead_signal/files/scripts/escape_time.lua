-- DEAD SIGNAL — délai idéal du mode Fuite.
--
-- Estime le temps qu'il faut à un joueur normal pour atteindre la sortie, puis
-- ajoute une marge selon la difficulté. Module pur : le jeu (controller.lua) et
-- l'outil tools/escape_time.lua font exactement le même calcul.
--
-- Paramètres (tous facultatifs sauf length ou legs) :
--   length      longueur du trajet à pied, en px
--   legs        autres tronçons, parcourus à la suite : { { length, climbs }, ... }
--   actions     secondes passées sur place (étapes)
--   speed       vitesse de pointe du joueur, en px/s (équipement compris)
--   climbs      murs à escalader
--   threats     zombies proches du trajet : { normal = 4, tank = 1, ... }
--   night       mutator Vision nocturne actif
--   battery     secondes de vision nocturne disponibles (nil = illimitées)
--   difficulty  'easy', 'normal' ou 'hard'
--   skill       rythme du joueur : 1 = normal, 0.8 = 20 % plus rapide
local escape_time = {}

escape_time.DEFAULTS = {
	readTime = 4,          -- s : lire le message et s'orienter
	speed = 90,            -- px/s : course du joueur (playerActor.runSpeed du jeu)
	pace = 0.9,            -- part de cette vitesse tenue sur un vrai trajet
	climbTime = 2,         -- s par mur à escalader
	nearPath = 160,        -- px : un zombie plus loin du trajet ne compte pas
	threat = { normal = 1, sprinter = 1.5, tank = 3, spitter = 2, exploder = 1.5,
		screamer = 1.5 },  -- s par zombie
	threatOther = 1,       -- s : classe inconnue
	threatMax = 0.6,       -- les zombies ajoutent au plus 60 % du temps de course
	night = 0.05,          -- Vision nocturne : 5 % de temps en plus
	dark = 0.35,           -- et 35 % pour la part du trajet faite batterie vide
	margin = { easy = 0.45, normal = 0.2, hard = 0.05 }, -- marge ajoutée à l'estimation
	min = 30, max = 240,   -- s : bornes du délai
	adapt = 0.5,           -- 0 = ignore vos parties, 1 = suit seulement la dernière
	skillMin = 0.75, skillMax = 1.35,
}

local function number(value, fallback)
	value = tonumber(value)
	if not value or value ~= value or value == math.huge or value == -math.huge then return fallback end
	return value
end

local function clamp(value, low, high) return math.max(low, math.min(high, value)) end

--- Réglages complets : une valeur absente ou invalide prend celle par défaut.
function escape_time.options(cfg)
	local out = {}
	for key, value in pairs(escape_time.DEFAULTS) do
		local given = type(cfg) == 'table' and cfg[key]
		if type(value) == 'table' then
			local merged = {}
			for k, v in pairs(value) do merged[k] = v end
			for k, v in pairs(type(given) == 'table' and given or {}) do merged[k] = number(v, merged[k]) end
			out[key] = merged
		else
			out[key] = number(given, value)
		end
	end
	return out
end

--- Zombies par classe à moins de nearPath du trajet.
-- @param points { { x, y }, ... } dans l'ordre ; @param zombies { { x, y, category }, ... }
function escape_time.threatsNear(cfg, points, zombies)
	local o, counts = escape_time.options(cfg), {}
	local limit = o.nearPath * o.nearPath
	for _, z in ipairs(zombies or {}) do
		for i = 1, #(points or {}) do
			local a, b = points[i], points[i + 1] or points[i]
			local ax, ay = a[1] or a.x, a[2] or a.y
			local dx, dy = (b[1] or b.x) - ax, (b[2] or b.y) - ay
			local len = dx * dx + dy * dy
			local t = len > 0 and clamp(((z.x - ax) * dx + (z.y - ay) * dy) / len, 0, 1) or 0
			local ex, ey = z.x - ax - t * dx, z.y - ay - t * dy
			if ex * ex + ey * ey <= limit then
				local category = z.category or 'other'
				counts[category] = (counts[category] or 0) + 1
				break
			end
		end
	end
	return counts
end

--- @return délai en secondes entières, et le détail du calcul
function escape_time.compute(cfg, params)
	local o, p = escape_time.options(cfg), params or {}
	local speed = number(p.speed, o.speed)
	-- Une vitesse lue pendant un ralentissement ou à l'arrêt fausserait tout.
	speed = clamp(speed, o.speed * 0.6, o.speed * 1.5)
	local parts = { read = o.readTime, speed = speed }
	parts.length = math.max(0, number(p.length, 0))
	parts.actions = math.max(0, number(p.actions, 0))
	local climbs = math.max(0, number(p.climbs, 0))
	for _, leg in ipairs(p.legs or {}) do
		parts.length = parts.length + math.max(0, number(leg.length, 0))
		climbs = climbs + math.max(0, number(leg.climbs, 0))
	end
	parts.run = parts.length / (speed * math.max(0.1, o.pace))
	parts.climbs = climbs * o.climbTime
	local danger = 0
	for category, count in pairs(p.threats or {}) do
		danger = danger + math.max(0, number(count, 0)) * (o.threat[category] or o.threatOther)
	end
	parts.zombies = math.min(danger, parts.run * o.threatMax)
	parts.dark = 0
	if p.night then
		local way = parts.run + parts.climbs + parts.zombies
		-- La batterie se vide aussi pendant les actions.
		local blind = p.battery and math.max(0, way + parts.actions - math.max(0, number(p.battery, 0))) or 0
		parts.dark = way * o.night + math.min(way, blind) * o.dark
	end
	-- Une action dure autant pour tout le monde : ni le rythme du joueur ni la marge ne
	-- s'y appliquent.
	local moving = parts.read + parts.run + parts.climbs + parts.zombies + parts.dark
	parts.estimate = moving + parts.actions
	parts.skill = clamp(number(p.skill, 1), o.skillMin, o.skillMax)
	parts.expected = moving * parts.skill + parts.actions
	parts.margin = moving * parts.skill * (o.margin[p.difficulty or 'normal'] or o.margin.normal)
	parts.ideal = clamp(parts.expected + parts.margin, o.min, o.max)
	return math.floor(parts.ideal + 0.5), parts
end

--- Nouveau rythme du joueur après une partie. took = nil : mort avant la sortie,
-- la prochaine est un peu plus longue.
function escape_time.learn(cfg, skill, parts, took)
	local o = escape_time.options(cfg)
	skill = clamp(number(skill, 1), o.skillMin, o.skillMax)
	local actions = parts and number(parts.actions, 0) or 0
	local moving = (parts and number(parts.estimate, 0) or 0) - actions
	if o.adapt <= 0 or moving <= 0 then return skill end
	local measured = took and math.max(0, number(took, 0) - actions) / moving or skill * 1.15
	return clamp(skill + (measured - skill) * clamp(o.adapt, 0, 1), o.skillMin, o.skillMax)
end

--- Rythme retenu d'une partie à l'autre, tant que le jeu reste ouvert.
escape_time.skill = 1

return escape_time
