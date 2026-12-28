-- DEAD SIGNAL — la façon de bouger de chaque type : on le reconnaît à son allure autant qu'à
-- sa silhouette. Le classique boite, un bras pendant (ses images sont celles du peintre) ; les
-- autres ont ici leur posture, leur démarche, leur coup et leur recul. zombie_painter.lua en
-- compose les images (mêmes noms, mêmes tailles), zombie_anim.lua en règle la cadence.
--
-- Une image : mains { u, v } à gauche et à droite (u : écart du corps, négatif = passe de
-- l'autre côté ; v : négatif = devant), tête { du, dv }, décalage du buste { dx, dy }.
-- s : demi-largeur d'épaules de la classe.
local gaits = {}

local abs, floor = math.abs, math.floor

local SWING = { 0, 0.7, 1, 0.7, 0, -0.7, -1, -0.7 }

local function pose(lu, lv, ru, rv, du, dv, dx, dy)
	return { left = { lu, lv }, right = { ru, rv }, du = du or 0, dv = dv or 0, body = { dx or 0, dy or 0 } }
end

local function round(n) return floor(n + 0.5) end

-- Chaque style : gait(beat 0..7, s), idle(image 1..6, s), wind(image 1..5, s), hit(image 1..3, s).
local STYLES = {}

-- LOURD : bras écartés qui pendent, tête rentrée, tout le buste roule d'un pied sur l'autre.
-- Coup : les deux poings levés derrière la tête, puis abattus ensemble.
STYLES.tank = {
	gait = function(b, s)
		local w = SWING[b + 1]
		return pose(s + 4.0, 1.0 + 3.0 * w, s + 4.0, 1.0 - 3.0 * w, 0.8 * w, 1.0, round(2 * w), abs(w) > 0.9 and 1 or 0)
	end,
	idle = function(i, s)
		local turn = i <= 2 and 0 or ((i == 3 or i == 5) and -1 or 1)
		return pose(s + 4.0, 0, s + 4.0, 0, 1.0 * turn, i == 2 and 1.5 or 0.5, 0, i == 2 and 1 or 0)
	end,
	wind = {
		function(s) return pose(s + 5.0, -2.0, s + 5.0, -2.0, 0, 2.0, 0, 1) end,
		function(s) return pose(3.0, 8.0, 3.0, 8.0, 0, -2.0, 0, 1) end, -- derrière la tête
		function() return pose(1.5, -14.0, 1.5, -14.0, 0, -4.0, 0, -3) end, -- l'enclume
		function(s) return pose(s + 4.0, 3.0, s + 4.0, 3.0, 0, 1.0, 0, 1) end,
		function() return pose(2.0, -11.0, 2.0, -11.0, 0, -4.0, 0, -2) end,
	},
	hit = function(i, s) -- à peine ébranlé : une épaule cède, rien de plus
		return pose(s + 4.0, i == 2 and 3.0 or 1.0, s + 4.0, 1.0, i == 2 and 1.0 or 0, i == 2 and 1.5 or 0.5, 0, i == 2 and 1 or 0)
	end,
}

-- COUREUR : tête loin devant, les deux bras rejetés en arrière qui battent. Au repos il
-- tressaute. Coup : un seul bras, en fouet.
STYLES.sprinter = {
	gait = function(b, s)
		local w = SWING[b + 1]
		return pose(s + 1.0 + w, 9.0 + 2.0 * w, s + 1.0 - w, 9.0 - 2.0 * w, 0.8 * w, -4.5, 0, -1)
	end,
	idle = function(i, s)
		local turn = i <= 2 and 0 or ((i == 3 or i == 5) and -1 or 1)
		return pose(s + 1.0, 6.0, s + 2.0, 4.0, 3.5 * turn + (i == 2 and 1.0 or 0), -3.0, 0, -1)
	end,
	wind = {
		function(s) return pose(s + 1.0, 8.0, s + 3.0, -6.0, -1.0, -3.0, 0, 0) end,
		function(s) return pose(s + 2.0, 4.0, s + 6.0, 5.0, -2.0, -3.0, -1, 0) end, -- armé
		function(s) return pose(s + 1.0, 8.0, -3.0, -14.0, 2.0, -5.0, 1, -2) end, -- fouetté
		function(s) return pose(s + 1.0, 7.0, s + 7.0, -1.0, -1.0, -3.0, 0, 0) end,
		function(s) return pose(s + 2.0, 6.0, -5.0, -7.0, 2.5, -4.0, 1, -1) end,
	},
	hit = function(i, s) -- léger : il part en vrille
		if i == 1 then return pose(s + 5.0, -4.0, s, 8.0, -2.5, 1.0, -1, 1) end
		if i == 2 then return pose(s + 2.0, -9.0, s + 1.0, 10.0, -3.5, 2.5, -2, 2) end
		return pose(s + 4.0, 0, s + 2.0, 5.0, -1.0, 0, -1, 0)
	end,
}

-- CRACHEUR : les deux mains serrées sous la gorge, la tête roule, il se dandine.
STYLES.spitter = {
	gait = function(b, s)
		local w = SWING[b + 1]
		return pose(2.0, -6.0 + w, 2.0, -6.0 - w, 2.5 * w, 0.5, round(1.5 * w), 0)
	end,
	idle = function(i)
		-- des haut-le-cœur : la tête part en avant
		local turn = i <= 2 and 0 or ((i == 3 or i == 5) and -1 or 1)
		return pose(2.0, -6.0, 2.0, -6.0, 2.0 * turn, i == 2 and -2.5 or 0.5, 0, i == 2 and -1 or 0)
	end,
	wind = {
		function() return pose(2.0, -5.0, 2.0, -5.0, 0, 3.0, 0, 2) end, -- il se renverse
		function(s) return pose(s + 3.0, 4.0, s + 3.0, 4.0, 0, 3.5, 0, 2) end,
		function(s) return pose(s + 2.0, 6.0, s + 2.0, 6.0, 0, -6.0, 0, -3) end, -- coup de tête
		function(s) return pose(s + 1.0, -1.0, s + 1.0, -1.0, 0, 3.0, 0, 2) end,
		function(s) return pose(s + 1.0, 3.0, s + 1.0, 3.0, 1.5, -5.0, 0, -2) end,
	},
	hit = function(i)
		return pose(1.0, -5.0, 1.0, -5.0, i == 2 and 3.0 or 1.0, i == 2 and 3.0 or 1.0, 0, i == 2 and 2 or 1)
	end,
}

-- EXPLOSIF : gonflé, les bras ne se ferment plus ; petits pas, il tangue et manque de tomber.
-- Coup : il referme les bras sur sa proie.
STYLES.exploder = {
	gait = function(b, s)
		local w = SWING[b + 1]
		return pose(s + 7.0, -1.0 + 4.0 * w, s + 7.0, -1.0 - 4.0 * w, -1.5 * w, 0.5, round(2.5 * w), 0)
	end,
	idle = function(i, s)
		local turn = i <= 2 and 0 or ((i == 3 or i == 5) and -1 or 1)
		local swell = i == 2 and 1.0 or 0
		return pose(s + 6.5 + swell, -1.0, s + 6.5 + swell, -1.0, 1.0 * turn, 0.5)
	end,
	wind = {
		function(s) return pose(s + 7.0, 2.0, s + 7.0, 2.0, 0, 1.5, 0, 1) end,
		function(s) return pose(s + 8.0, -8.0, s + 8.0, -8.0, 0, 0, 0, 0) end, -- grands ouverts
		function() return pose(-1.0, -11.0, -1.0, -11.0, 0, -2.0, 0, -2) end, -- refermés
		function(s) return pose(s + 8.0, -3.0, s + 8.0, -3.0, 0, 1.0, 0, 0) end,
		function() return pose(0, -9.0, 0, -9.0, 0, -2.0, 0, -1) end,
	},
	hit = function(i, s)
		local w = i == 2 and 1 or 0
		return pose(s + 7.0 + w, i == 2 and 5.0 or 1.0, s + 6.0, i == 1 and 4.0 or -3.0, i == 2 and -2.0 or 1.0, 1.0, i == 2 and -2 or 1, 1)
	end,
}

-- HURLEUR : bras tordus, l'un haut l'autre bas, la tête casse d'un côté sur l'autre par
-- à-coups. Coup : les deux griffes levées à hauteur du visage, puis ratissées.
local JERK = { -1, -1, -1, 1, 1, 0.3, -0.3, 1 }
STYLES.screamer = {
	gait = function(b, s)
		local j = JERK[b + 1]
		return pose(s + 4.0, -8.0 + 2.0 * j, s + 3.0, 6.0 + 2.0 * j, 3.5 * j, 1.0, round(j), 0)
	end,
	idle = function(i, s)
		local turn = i <= 2 and 0 or ((i == 3 or i == 5) and -1 or 1)
		return pose(s + 4.0, -6.0, s + 2.0, 7.0, i <= 2 and 2.0 or 4.0 * turn, i == 2 and 3.0 or 1.0)
	end,
	wind = {
		function(s) return pose(s + 4.0, 5.0, s + 4.0, 5.0, 0, 3.0, 0, 1) end,
		function() return pose(5.0, -7.0, 5.0, -7.0, 0, 3.0, 0, 1) end,
		function(s) return pose(s + 2.0, -13.0, s + 2.0, -13.0, 0, -3.0, 0, -2) end,
		function(s) return pose(s + 6.0, -5.0, s + 6.0, -5.0, 0, 2.0, 0, 0) end,
		function(s) return pose(s + 3.0, 3.0, s + 3.0, 3.0, 1.5, -3.0, 0, -1) end,
	},
	hit = function(i, s)
		return pose(s + 5.0, i == 2 and 9.0 or 2.0, s + 5.0, i == 2 and 9.0 or 2.0, i == 2 and 3.0 or -2.0, i == 1 and 3.0 or 5.0, 0, i == 2 and 2 or 1)
	end,
}

-- SOLDAT : raide, les mains encore sur un fusil qu'il n'a plus ; coup de crosse de côté.
STYLES.soldier = {
	gait = function(b)
		local w = SWING[b + 1]
		return pose(0.5, -9.0 + 0.5 * w, 6.0, -4.0 + 0.5 * w, 0, 0, 0, abs(w) > 0.9 and 1 or 0)
	end,
	idle = function(i)
		local turn = i <= 2 and 0 or ((i == 3 or i == 5) and -1 or 1)
		return pose(0.5, -8.0 + (i == 2 and -0.5 or 0), 6.0, -3.0, 2.5 * turn, 0)
	end,
	wind = {
		function() return pose(-2.0, -7.0, 8.0, -1.0, 0, 0, 0, 0) end,
		function() return pose(-6.0, -4.0, 10.0, 4.0, -1.5, 1.0, -1, 0) end,
		function() return pose(8.0, -11.0, -4.0, -12.0, 2.0, -2.0, 1, -2) end, -- la crosse passe
		function() return pose(-4.0, -6.0, 9.0, 2.0, -1.0, 0, 0, 0) end,
		function() return pose(10.0, -5.0, -6.0, -8.0, 2.5, -1.0, 1, -1) end,
	},
	hit = function(i)
		return pose(0.5, i == 2 and -3.0 or -7.0, 6.0, i == 2 and 3.0 or -2.0, i == 2 and -2.0 or 0, i == 2 and 2.5 or 1.0, 0, i == 2 and 2 or 1)
	end,
}

-- BOSS : chacun part du style de sa carrure et garde un signe à lui.
local function derive(from, change)
	local base = STYLES[from]
	local function wrap(f)
		return f and function(...)
			local p = f(...)
			change(p)
			return p
		end
	end
	local style = { gait = wrap(base.gait), idle = wrap(base.idle), hit = wrap(base.hit), wind = {} }
	for i = 1, 5 do style.wind[i] = wrap(base.wind[i]) end
	return style
end

-- Le boucher garde son bras droit levé.
STYLES.boss_boucher = derive('tank', function(p) p.right = { 8.0, p.right[2] > -10 and -9.0 or p.right[2] } end)
-- La couveuse se traîne, les mains sur les flancs.
STYLES.boss_couveuse = derive('spitter', function(p) p.left[1], p.right[1] = p.left[1] + 6, p.right[1] + 6 end)
-- Le sonneur balance ses deux bras du même côté, comme à la corde.
STYLES.boss_sonneur = derive('tank', function(p)
	local lean = p.body[1] * 3
	p.left[1], p.right[1] = p.left[1] - lean, p.right[1] + lean
end)
-- Le blindé avance les poings devant le visage.
STYLES.boss_blinde = derive('tank', function(p) if p.left[2] < 5 and p.left[2] > -10 then p.left, p.right = { 3.0, -9.0 }, { 3.0, -9.0 } end end)
STYLES.boss_ecorche = derive('screamer', function(p) p.dv = p.dv - 4 end)
-- La goule file courbée, les mains au sol loin devant.
STYLES.boss_goule = derive('sprinter', function(p) p.left[2], p.right[2], p.dv = p.left[2] - 14, p.right[2] - 14, p.dv - 1 end)
-- Le brumeux glisse, bras ballants en arrière, sans un à-coup.
STYLES.boss_brumeux = derive('spitter', function(p) p.left, p.right, p.body = { 9.0, 8.0 }, { 9.0, 8.0 }, { 0, p.body[2] } end)

--- Cadence et poids. fps : images de démarche par seconde (nil : suit les pas du jeu) ;
--- sway, rate : roulis des épaules et sa vitesse ; lurch : embardée ; breath, tempo : repos.
gaits.MOTION = {
	normal = { sway = 1, rate = 1, lurch = 1, breath = 1, tempo = 1 },
	soldier = { fps = 7, sway = 0.15, rate = 1, lurch = 0, breath = 0.3, tempo = 1 },
	sprinter = { fps = 17, sway = 0.4, rate = 2.4, lurch = 0.3, breath = 1.2, tempo = 3 },
	tank = { fps = 5, sway = 1.6, rate = 0.45, lurch = 0.6, breath = 1.6, tempo = 0.5 },
	spitter = { fps = 7, sway = 1.3, rate = 0.8, lurch = 1.8, breath = 0.8, tempo = 1.2 },
	exploder = { fps = 12, sway = 2.0, rate = 1.3, lurch = 2.2, breath = 0.6, tempo = 2 },
	screamer = { fps = 9, sway = 0.5, rate = 2.0, lurch = 0.4, breath = 2.0, tempo = 1.6 },
	boss_boucher = { fps = 6, sway = 1.0, rate = 0.6, lurch = 0.8, breath = 1.2, tempo = 0.6 },
	boss_couveuse = { fps = 4, sway = 0.8, rate = 0.4, lurch = 2.0, breath = 2.0, tempo = 0.6 },
	boss_sonneur = { fps = 4, sway = 2.0, rate = 0.5, lurch = 0.4, breath = 1.0, tempo = 0.5 },
	boss_blinde = { fps = 5, sway = 0.3, rate = 0.5, lurch = 0.2, breath = 0.5, tempo = 0.4 },
	boss_ecorche = { fps = 12, sway = 0.8, rate = 2.2, lurch = 1.0, breath = 1.5, tempo = 2.5 },
	boss_goule = { fps = 14, sway = 0.6, rate = 1.8, lurch = 1.4, breath = 1.0, tempo = 2 },
	boss_brumeux = { fps = 3, sway = 0.3, rate = 0.3, lurch = 1.6, breath = 2.0, tempo = 0.4 },
}

--- Type d'une allure : « ds_zombie_tank_f2 » -> « tank ».
function gaits.nameOf(animVar)
	local name = tostring(animVar):match('^ds_zombie_(.+)$') or 'normal'
	return (name:gsub('_f%d$', ''))
end

--- Image propre à ce type, ou nil : celle du classique (peintre).
function gaits.pose(name, group, i, s)
	local style = STYLES[name]
	if not style then return nil end
	if group == 'pose_gait' then
		-- trois séries : la même allure, décalée d'un temps, pour que deux voisins diffèrent
		return style.gait((i - 1) % 8, s)
	elseif group == 'pose_idle' then
		return style.idle(i, s)
	elseif group == 'pose_wind' then
		return style.wind[i](s)
	elseif group == 'pose_hit' then
		return style.hit(i, s)
	end
	return nil
end

return gaits
