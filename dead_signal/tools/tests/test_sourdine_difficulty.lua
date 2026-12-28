-- DEAD SIGNAL — tests de la difficulté de la campagne SOURDINE (logique pure)
-- Exécution : luajit test_sourdine_difficulty.lua (depuis tools/tests/)
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local D = require('scripts/sourdine_difficulty')

local NIVEAUX = { 'facile', 'normal', 'dur' }

-- Appelle fn(spec, précédentes) pour toute la campagne, à chaque niveau.
local function parcours(fn, morts)
	for _, niveau in ipairs(NIVEAUX) do
		local avant = {}
		for _, id in ipairs(D.SCENES_ORDRE) do
			local spec = D.scene(id, { niveau = niveau, morts = morts })
			fn(spec, avant)
			avant[#avant + 1] = spec
		end
	end
end

T.test('les 25 scènes existent, une scène inconnue rend nil', function()
	T.assertEqual(#D.SCENES_ORDRE, 25)
	for _, id in ipairs(D.SCENES_ORDRE) do T.assertTrue(D.scene(id), id) end
	T.assertEqual(D.scene('c4s1'), nil)
	T.assertEqual(D.scene('c1s1').total, 0)
end)

T.test('catégories : chacune arrive à son chapitre, en petit nombre', function()
	local chapitre = { normal = 1, sprinter = 1, screamer = 2, spitter = 2, exploder = 2, tank = 3 }
	local maxi = { sprinter = 7, screamer = 1, spitter = 3, exploder = 3, tank = 1 }
	parcours(function(spec, avant)
		for _, c in ipairs(D.CATEGORIES) do
			if spec.effectifs[c] > 0 then
				T.assertTrue(spec.chapitre >= chapitre[c], c .. ' trop tôt en ' .. spec.id)
				local vu = false
				for _, a in ipairs(avant) do vu = vu or a.effectifs[c] > 0 end
				if not vu and maxi[c] then
					T.assertTrue(spec.effectifs[c] <= maxi[c], c .. ' en nombre dès ' .. spec.id)
				end
			end
		end
	end)
end)

T.test('progression : chaque chapitre dépasse le précédent', function()
	for _, niveau in ipairs(NIVEAUX) do
		local total, vivants, sante, danger = { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }
		for _, id in ipairs(D.SCENES_ORDRE) do
			local s = D.scene(id, { niveau = niveau })
			local ch = s.chapitre
			total[ch] = total[ch] + s.total
			vivants[ch] = math.max(vivants[ch], s.vivants)
			sante[ch] = math.max(sante[ch], s.sante)
			danger[ch] = danger[ch] + D.danger(s)
		end
		for ch = 2, 3 do
			T.assertTrue(total[ch] > total[ch - 1], niveau .. ' effectifs ' .. ch)
			-- le chapitre 2 mise sur les infectés cachés : moins de vivants à la fois que les
			-- poursuites du chapitre 1, c'est voulu
			if ch == 3 then T.assertTrue(vivants[ch] > vivants[ch - 1], niveau .. ' vivants ' .. ch) end
			T.assertTrue(sante[ch] > sante[ch - 1], niveau .. ' santé ' .. ch)
			T.assertTrue(danger[ch] > danger[ch - 1], niveau .. ' danger ' .. ch)
		end
	end
end)

T.test('pas de pic : au plus 1,7 fois le pire des six scènes précédentes', function()
	parcours(function(spec, avant)
		-- les scènes du même chapitre : le chapitre 1 cache ses infectés (peu d'arrivées), il ne sert
		-- pas de mesure au suivant
		local debut = #avant
		while debut > 0 and avant[debut].chapitre == spec.chapitre do debut = debut - 1 end
		if #avant - debut < 2 then return end -- première rencontre : quelques marcheurs
		local danger, vivants = 0, 0
		for i = math.max(debut + 1, #avant - 5), #avant do
			danger = math.max(danger, D.danger(avant[i]))
			vivants = math.max(vivants, avant[i].vivants)
		end
		-- jusqu'à douze marcheurs, ce n'est pas un pic (le chapitre 1 a des étapes sans arrivées)
		T.assertTrue(D.danger(spec) <= math.max(12, danger * 1.7), spec.niveau .. ' danger ' .. spec.id)
		T.assertTrue(spec.vivants <= vivants + 4, spec.niveau .. ' vivants ' .. spec.id)
	end)
end)

T.test('après une forte tension, une respiration', function()
	parcours(function(spec, avant)
		local a = avant[#avant]
		if a and a.tension >= 4 then
			T.assertTrue(spec.tension <= 2 or a.respiration >= 30, 'après ' .. a.id)
		end
		if spec.tension >= 3 and spec.id ~= 'c3s6' then
			T.assertTrue(spec.respiration >= 25, 'calme après ' .. spec.id)
		end
	end)
end)

T.test('facile <= normal <= dur, santé strictement', function()
	for _, id in ipairs(D.SCENES_ORDRE) do
		local f = D.scene(id, { niveau = 'facile' })
		local n = D.scene(id, { niveau = 'normal' })
		local d = D.scene(id, { niveau = 'dur' })
		for _, c in ipairs(D.CATEGORIES) do
			T.assertTrue(f.effectifs[c] <= n.effectifs[c] and n.effectifs[c] <= d.effectifs[c], id)
		end
		T.assertTrue(f.vivants <= n.vivants and n.vivants <= d.vivants, id)
		T.assertTrue(f.pause > n.pause and n.pause > d.pause, id)
		T.assertTrue(f.sante < n.sante and n.sante < d.sante, id)
	end
end)

T.test('santé : un marcheur normal tombe toujours en trois balles de p320', function()
	for _, id in ipairs(D.SCENES_ORDRE) do
		T.assertTrue(math.floor(70 * D.scene(id).sante + 0.5) <= 93, id)
	end
end)

T.test('niveau d\'après la difficulté du jeu', function()
	T.assertEqual(D.niveauDepuisJeu('easy_real'), 'facile')
	T.assertEqual(D.niveauDepuisJeu('easy'), 'normal')
	T.assertEqual(D.niveauDepuisJeu('true'), 'dur')
	T.assertEqual(D.niveauDepuisJeu('autre'), 'normal')
	T.assertEqual(D.scene('c1s2', { niveau = 'autre' }).niveau, 'normal')
end)

T.test('adaptation : rien à la première mort, trois paliers au plus', function()
	T.assertEqual(D.paliers(0), 0)
	T.assertEqual(D.paliers(1), 0)
	T.assertEqual(D.paliers(2), 1)
	T.assertEqual(D.paliers(99), 3)
	local base, aide = D.scene('c3s3'), D.scene('c3s3', { morts = 99 })
	T.assertTrue(aide.total < base.total and aide.total >= base.total * 0.6)
	T.assertEqual(aide.vivants, base.vivants - 3)
	T.assertTrue(aide.pause > base.pause and aide.sante < base.sante)
	T.assertTrue(aide.respiration > base.respiration)
	T.assertTrue(aide.effectifs.tank == 1, 'la catégorie reste')
end)

T.test('adaptation : la scène reste jouable partout', function()
	parcours(function(spec)
		if spec.total > 0 then T.assertTrue(spec.vivants >= 2, spec.id) end
		T.assertTrue(spec.sante > 0.6, spec.id)
	end, 99)
end)

T.test('suivi des morts : par scène, effacé à la réussite', function()
	local etat = D.nouvelEtat()
	D.mort(etat, 'c2s4')
	D.mort(etat, 'c2s4')
	T.assertEqual(D.morts(etat, 'c2s4'), 2)
	T.assertEqual(D.morts(etat, 'c2s5'), 0)
	D.reussite(etat, 'c2s4')
	T.assertEqual(D.morts(etat, 'c2s4'), 0)
end)

T.test('file : effectifs exacts, ouverture en marcheurs, colosses après la moitié', function()
	for graine = 1, 50 do
		parcours(function(spec)
			local file = D.file(spec, T.makeRng(graine))
			T.assertEqual(#file, spec.total, spec.id)
			local compte = {}
			for i, c in ipairs(file) do
				compte[c] = (compte[c] or 0) + 1
				if i <= math.min(3, spec.effectifs.normal) then T.assertEqual(c, 'normal', spec.id) end
				if c == 'tank' then T.assertTrue(i > math.floor(#file / 2), spec.id) end
			end
			for _, c in ipairs(D.CATEGORIES) do
				T.assertEqual(compte[c] or 0, spec.effectifs[c], spec.id .. ' ' .. c)
			end
		end)
	end
end)

T.test('taille de groupe bornée', function()
	local spec, rng = D.scene('c1s6'), T.makeRng(7)
	for _ = 1, 100 do
		local n = D.tailleGroupe(spec, 50, rng)
		T.assertTrue(n >= 2 and n <= 4)
	end
	T.assertEqual(D.tailleGroupe(spec, 1, rng), 1)
	T.assertEqual(D.tailleGroupe(spec, 0, rng), 0)
end)

T.test('plafonds : total et par catégorie', function()
	local spec = D.scene('c3s6')
	T.assertTrue(D.peutArriver(spec, {}, 'tank'))
	T.assertFalse(D.peutArriver(spec, { tank = 1 }, 'tank'))
	T.assertTrue(D.peutArriver(spec, { tank = 1 }, 'normal'))
	T.assertFalse(D.peutArriver(spec, { normal = spec.vivants }, 'normal'))
end)

T.test('chaque appel rend une table neuve', function()
	local a = D.scene('c2s2')
	a.effectifs.normal, a.groupe[1], a.plafonds.tank = 999, 9, 9
	local b = D.scene('c2s2')
	T.assertEqual(b.effectifs.normal, 3)
	T.assertEqual(b.groupe[1], 1)
	T.assertEqual(b.plafonds.tank, 1)
end)

T.run()
