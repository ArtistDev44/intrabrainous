-- DEAD SIGNAL — difficulté de la campagne SOURDINE (données et règles pures)
-- Aucune API du jeu : le module dit QUOI faire arriver, l'appelant le fait.
-- Valeurs de départ jamais essayées en jeu : voir campagne/difficulte.md.
--
-- Usage type :
--   local D = require('scripts/sourdine_difficulty')
--   local etat = D.nouvelEtat()                        -- une fois par partie
--   local spec = D.scene('c2s4', { niveau = D.niveauDepuisJeu(game.difficulty.id),
--       morts = D.morts(etat, 'c2s4') })
--   local file = D.file(spec, math.random)             -- catégories, dans l'ordre
--   -- toutes les spec.pause secondes : un groupe de D.tailleGroupe(spec, #file, rng),
--   -- ses membres espacés de spec.delaiMembre ; un ennemi n'arrive que si
--   -- D.peutArriver(spec, vivantsParCategorie, file[1]).
--   D.mort(etat, 'c2s4')        -- le joueur meurt
--   D.reussite(etat, 'c2s4')    -- la scène est finie
local D = {}

D.CATEGORIES = { 'normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer' }

D.SCENES_ORDRE = {
	'c1s1', 'c1s1b', 'c1s2', 'c1s2b', 'c1s3', 'c1s3b', 'c1s3c', 'c1s4', 'c1s4b', 'c1s5', 'c1s6',
	'c1s6b', 'c1s6c',
	'c2s1', 'c2s2', 'c2s3', 'c2s4', 'c2s5', 'c2s6',
	'c3s1', 'c3s2', 'c3s3', 'c3s4', 'c3s5', 'c3s6',
}

-- Champs d'une scène (valeurs du niveau « normal ») :
--   effectifs    total à faire arriver, par catégorie (hors boss et ses petits)
--   releves      morts qui peuvent se relever, au plus
--   vivants      vivants à la fois, au plus
--   groupe       { min, max } ennemis par groupe
--   pause        s entre deux groupes
--   sante        multiplicateur de santé propre à la scène
--   endormis     part des effectifs à poser endormis (opts.dormant)
--   tension      0 (calme) à 5 (boss)
--   respiration  s sans aucune arrivée après la fin de la scène
--   boss         identifiant de boss_data, s'il y en a un
local SCENES = {
	-- Chapitre 1 : treize étapes. Les effectifs sont les ARRIVÉES seulement ; les marcheurs
	-- cachés de la carte (scripts/sourdine_endormis.lua) s'y ajoutent. Les sprinteurs n'arrivent qu'à c1s6b.
	c1s1 = { effectifs = {}, vivants = 0, groupe = { 1, 1 }, pause = 15, sante = 1.00,
		tension = 0, respiration = 0 },
	c1s1b = { effectifs = {}, vivants = 2, groupe = { 1, 1 }, pause = 15, sante = 1.00,
		tension = 1, respiration = 0 },
	c1s2 = { effectifs = {}, vivants = 4, groupe = { 1, 1 }, pause = 14, sante = 1.00,
		tension = 1, respiration = 0 },
	c1s2b = { effectifs = {}, vivants = 6, groupe = { 2, 3 }, pause = 6,
		sante = 1.00, tension = 1, respiration = 0 },
	c1s3 = { effectifs = {}, vivants = 3, groupe = { 1, 1 }, pause = 12, sante = 1.00,
		tension = 2, respiration = 0 },
	c1s3b = { effectifs = {}, vivants = 4, groupe = { 1, 1 }, pause = 12, sante = 1.00,
		tension = 2, respiration = 10 },
	c1s3c = { effectifs = {}, vivants = 0, groupe = { 1, 1 }, pause = 15, sante = 1.00,
		tension = 0, respiration = 0 },
	c1s4 = { effectifs = {}, vivants = 5, groupe = { 1, 1 }, pause = 11, sante = 1.00,
		tension = 2, respiration = 0 },
	c1s4b = { effectifs = { normal = 3 }, vivants = 9, groupe = { 2, 3 }, pause = 8,
		sante = 1.00, tension = 3, respiration = 25 },
	c1s5 = { effectifs = {}, vivants = 8, groupe = { 2, 3 }, pause = 9,
		sante = 1.05, tension = 3, respiration = 35 },
	c1s6 = { effectifs = { normal = 3 }, vivants = 8, groupe = { 2, 4 }, pause = 3,
		sante = 1.05, tension = 4, respiration = 30 },
	c1s6b = { effectifs = { sprinter = 5 }, vivants = 10, groupe = { 2, 3 }, pause = 9,
		sante = 1.05, tension = 4, respiration = 30 },
	c1s6c = { effectifs = {}, vivants = 0, groupe = { 1, 1 }, pause = 15, sante = 1.00,
		tension = 1, respiration = 0 },

	-- Chapitre 2 : l'horreur d'abord. Peu d'arrivées : les infectés cachés de la carte
	-- (scripts/sourdine_zones_2.lua) font le reste. Hurleur, cracheur, explosif, la Couveuse.
	c2s1 = { effectifs = {}, vivants = 2, groupe = { 1, 1 }, pause = 15, sante = 1.08,
		tension = 0, respiration = 0 },
	c2s2 = { effectifs = { normal = 3 }, vivants = 4, groupe = { 1, 1 }, pause = 16, sante = 1.10,
		tension = 1, respiration = 20 },
	c2s3 = { effectifs = { normal = 3 }, vivants = 4, groupe = { 1, 1 }, pause = 15, sante = 1.10,
		tension = 2, respiration = 15 },
	c2s4 = { effectifs = { normal = 3, spitter = 1 }, vivants = 5, groupe = { 1, 2 }, pause = 14,
		sante = 1.12, tension = 2, respiration = 20 },
	c2s5 = { effectifs = { normal = 4, sprinter = 1, exploder = 1 }, vivants = 5, groupe = { 1, 2 },
		pause = 14, sante = 1.15, tension = 3, respiration = 30 },
	c2s6 = { effectifs = { normal = 4, spitter = 1 }, vivants = 4,
		groupe = { 1, 2 }, pause = 14, sante = 1.12, tension = 5, respiration = 45,
		boss = 'couveuse' },

	-- Chapitre 3 : l'horreur encore, un cran au-dessus. Les infectés cachés de la carte font le
	-- reste ; colosses, morts qui se relèvent, le Blindé. Aucun siège.
	c3s1 = { effectifs = { normal = 6, sprinter = 1 }, vivants = 6,
		groupe = { 1, 2 }, pause = 13, sante = 1.18, tension = 2, respiration = 20 },
	c3s2 = { effectifs = { normal = 5, sprinter = 1 }, releves = 2, vivants = 6, groupe = { 1, 2 }, pause = 14,
		sante = 1.18, tension = 3, respiration = 25 },
	c3s3 = { effectifs = { normal = 4, spitter = 1, tank = 1 }, releves = 2, vivants = 6, groupe = { 1, 2 },
		pause = 14, sante = 1.20, tension = 3, respiration = 30 },
	c3s4 = { effectifs = { normal = 3 }, vivants = 5, groupe = { 1, 1 },
		pause = 15, sante = 1.18, tension = 1, respiration = 20 },
	c3s5 = { effectifs = { normal = 4 }, vivants = 5,
		groupe = { 1, 2 }, pause = 14, sante = 1.18, tension = 5, respiration = 40,
		boss = 'blinde' },
	-- le retour : la poursuite du tunnel (sourdine_poursuite.lua) s'y ajoute
	c3s6 = { effectifs = { normal = 7, sprinter = 3, tank = 1 }, releves = 3, vivants = 8, groupe = { 1, 3 },
		pause = 11, sante = 1.20, tension = 4, respiration = 0 },
}

-- effectifs, vivants (ajout), pause et santé ; plafonds simultanés par catégorie
D.NIVEAUX = {
	facile = { effectifs = 0.7, vivants = -2, pause = 1.25, sante = 0.85,
		plafonds = { tank = 1, screamer = 1, spitter = 2, exploder = 1 } },
	normal = { effectifs = 1.0, vivants = 0, pause = 1.0, sante = 1.0,
		plafonds = { tank = 1, screamer = 2, spitter = 3, exploder = 2 } },
	dur = { effectifs = 1.3, vivants = 2, pause = 0.85, sante = 1.15,
		plafonds = { tank = 2, screamer = 2, spitter = 4, exploder = 3 } },
}

-- Aide après des morts répétées à la même scène : rien à la première, puis un
-- palier par mort, trois au plus.
D.ADAPTATION = {
	mortsGratuites = 1,
	paliersMax = 3,
	effectifs = 0.10,   -- -10 % par palier
	vivants = 1,        -- -1 vivant à la fois
	pause = 1.5,        -- +1,5 s entre les groupes
	sante = 0.05,       -- -5 % de santé
	respiration = 5,    -- +5 s de calme après la scène
}

-- Poids d'un ennemi, pour comparer deux scènes (pas utilisé en jeu).
D.POIDS = { normal = 1, sprinter = 1.6, spitter = 1.8, exploder = 2, screamer = 2,
	tank = 5 }

local NIVEAU_JEU = {
	easy_real = 'facile', easy = 'normal', throwback = 'normal',
	normal = 'dur', ['true'] = 'dur',
}

--- 'facile', 'normal' ou 'dur' d'après game.difficulty.id ('normal' par défaut).
function D.niveauDepuisJeu(id)
	return NIVEAU_JEU[id] or 'normal'
end

local function arrondi(x)
	return math.floor(x + 0.5)
end

--- Paliers d'aide pour un nombre de morts à la scène.
function D.paliers(morts)
	local a = D.ADAPTATION
	return math.max(0, math.min(a.paliersMax, math.floor(morts or 0) - a.mortsGratuites))
end

--- La scène réglée : une table neuve à chaque appel, libre à l'appelant.
-- @param id 'c1s1' à 'c3s6'
-- @param opts { niveau = 'facile'|'normal'|'dur', morts = n } (facultatif)
-- @return spec, ou nil si la scène est inconnue. Santé :
--   spec.sante          scène x niveau x aide
--   spec.santeSansNiveau scène x aide : à employer quand config.difficulty
--                       (difficulté du jeu) applique déjà sa part de santé
--   spec.santeBoss      niveau x aide ; spec.santeBossSansNiveau : aide seule
function D.scene(id, opts)
	local base = SCENES[id]
	if not base then return nil end
	opts = opts or {}
	local nom = D.NIVEAUX[opts.niveau] and opts.niveau or 'normal'
	local niveau, a = D.NIVEAUX[nom], D.ADAPTATION
	local p = D.paliers(opts.morts)
	local facteur = niveau.effectifs * (1 - a.effectifs * p)

	-- Une catégorie prévue ne disparaît jamais : elle fait partie de la leçon.
	local function compte(n)
		if not n or n <= 0 then return 0 end
		return math.max(1, arrondi(n * facteur))
	end

	local effectifs, total = {}, 0
	for _, c in ipairs(D.CATEGORIES) do
		effectifs[c] = compte(base.effectifs[c])
		total = total + effectifs[c]
	end
	local vivants = 0
	if base.vivants > 0 then
		vivants = math.max(2, base.vivants + niveau.vivants - a.vivants * p)
	end
	local aide = 1 - a.sante * p
	local plafonds = {}
	for c, n in pairs(niveau.plafonds) do plafonds[c] = n end

	return {
		id = id,
		chapitre = tonumber(id:sub(2, 2)),
		niveau = nom,
		paliers = p,
		effectifs = effectifs,
		total = total,
		releves = compte(base.releves),
		vivants = vivants,
		plafonds = plafonds,
		groupe = { base.groupe[1], base.groupe[2] },
		pause = base.pause * niveau.pause + a.pause * p,
		delaiMembre = 0.6,
		sante = base.sante * niveau.sante * aide,
		santeSansNiveau = base.sante * aide,
		santeBoss = niveau.sante * aide,
		santeBossSansNiveau = aide,
		endormis = base.endormis or 0,
		tension = base.tension,
		respiration = base.respiration > 0 and base.respiration + a.respiration * p or 0,
		boss = base.boss,
	}
end

--- Note de danger d'une scène réglée : sert à repérer les pics.
function D.danger(spec)
	local d = spec.releves * D.POIDS.normal
	for _, c in ipairs(D.CATEGORIES) do d = d + spec.effectifs[c] * D.POIDS[c] end
	return d
end

--- File des arrivées : catégories mélangées. Les trois premiers sont des
-- marcheurs quand il y en a, et aucun colosse n'arrive dans la première moitié.
-- @param rng fonction() -> [0,1)
function D.file(spec, rng)
	rng = rng or math.random
	local file = {}
	for _, c in ipairs(D.CATEGORIES) do
		for _ = 1, spec.effectifs[c] do file[#file + 1] = c end
	end
	for i = #file, 2, -1 do
		local j = math.min(i, 1 + math.floor(rng() * i))
		file[i], file[j] = file[j], file[i]
	end
	local ouverture = math.min(3, spec.effectifs.normal)
	for i = 1, ouverture do
		if file[i] ~= 'normal' then
			for j = i + 1, #file do
				if file[j] == 'normal' then
					file[i], file[j] = file[j], file[i]
					break
				end
			end
		end
	end
	local moitie = math.floor(#file / 2)
	for i = 1, moitie do
		if file[i] == 'tank' then
			for j = #file, moitie + 1, -1 do
				if file[j] ~= 'tank' then
					file[i], file[j] = file[j], file[i]
					break
				end
			end
		end
	end
	return file
end

--- Taille du prochain groupe, sans dépasser ce qui reste.
function D.tailleGroupe(spec, restant, rng)
	rng = rng or math.random
	local bas, haut = spec.groupe[1], spec.groupe[2]
	local taille = math.min(haut, bas + math.floor(rng() * (haut - bas + 1)))
	return math.max(0, math.min(taille, restant))
end

--- Un ennemi de cette catégorie peut-il arriver maintenant ?
-- @param vivants { normal = n, ... } vivants actuels, endormis et relevés compris
function D.peutArriver(spec, vivants, categorie)
	local total = 0
	for _, c in ipairs(D.CATEGORIES) do total = total + (vivants[c] or 0) end
	if total >= spec.vivants then return false end
	local plafond = spec.plafonds[categorie]
	return not plafond or (vivants[categorie] or 0) < plafond
end

--- Suivi des morts, par scène. La table peut être sauvegardée telle quelle.
function D.nouvelEtat()
	return { morts = {} }
end

function D.morts(etat, id)
	return etat.morts[id] or 0
end

function D.mort(etat, id)
	etat.morts[id] = D.morts(etat, id) + 1
	return etat.morts[id]
end

--- Scène réussie : l'aide ne se reporte pas sur la suivante.
function D.reussite(etat, id)
	etat.morts[id] = nil
end

return D
