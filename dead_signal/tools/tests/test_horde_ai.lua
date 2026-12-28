-- DEAD SIGNAL — tests unitaires de horde_ai (logique pure, sans moteur)
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local horde_ai = require('scripts/horde_ai')

local function newHorde(cfg)
	return horde_ai.new(cfg)
end

-- ---------------------------------------------------------------------------
-- Enregistrement / état dormant-éveillé
-- ---------------------------------------------------------------------------

T.test('register : dormant par defaut, compteurs a zero', function()
	local h = newHorde()
	h:register('a', 0, 0)
	T.assertEqual(h:count(), 1)
	T.assertEqual(h:awakeCount(), 0)
	T.assertFalse(h:isAwake('a'))
	T.assertFalse(h:isAwake('inconnu'))
end)

T.test('register : id nil refuse sans crash', function()
	local h = newHorde()
	T.assertEqual(h:register(nil, 0, 0), nil)
	T.assertEqual(h:count(), 0)
end)

T.test('register idempotent : conserve l etat eveille et met a jour la position', function()
	local h = newHorde()
	h:register('a', 0, 0)
	T.assertTrue(h:hearStimulus('a', 10, 0, 600, 0))
	local z = h:register('a', 500, 0)
	T.assertTrue(h:isAwake('a'), 'le réveil doit survivre à un re-register')
	T.assertEqual(z.x, 500)
	T.assertEqual(h:count(), 1)
end)

T.test('register avec awake=true : eveille immediatement, pas de double reveil', function()
	local h = newHorde()
	h:register('a', 0, 0, { awake = true })
	T.assertTrue(h:isAwake('a'))
	T.assertEqual(h:awakeCount(), 1)
	T.assertFalse(h:hearStimulus('a', 0, 0, 600, 0), 'deja éveillé : pas de second réveil')
end)

-- ---------------------------------------------------------------------------
-- Audition : entend / n'entend pas / réveil unique
-- ---------------------------------------------------------------------------

T.test('entend : stimulus dans le rayon reveille le zombie', function()
	local h = newHorde()
	h:register('a', 100, 100)
	T.assertTrue(h:hearStimulus('a', 150, 100, 600, 0))
	T.assertTrue(h:isAwake('a'))
	T.assertEqual(h:awakeCount(), 1)
end)

T.test('entend : limite exacte du rayon est entendue (<=)', function()
	local h = newHorde()
	h:register('a', 0, 0)
	T.assertTrue(h:hearStimulus('a', 300, 400, 500, 0)) -- distance exacte 500
end)

T.test('n entends pas : stimulus hors rayon laisse dormant', function()
	local h = newHorde()
	h:register('a', 0, 0)
	T.assertFalse(h:hearStimulus('a', 1000, 0, 600, 0))
	T.assertFalse(h:isAwake('a'))
	T.assertEqual(h:awakeCount(), 0)
end)

T.test('rayon nil : cfg.hearRadius sert de defaut', function()
	local h = newHorde({ hearRadius = 100 })
	h:register('a', 0, 0)
	T.assertFalse(h:hearStimulus('a', 150, 0, nil, 0))
	T.assertTrue(h:hearStimulus('a', 50, 0, nil, 0))
end)

T.test('rayon <= 0 : jamais entendu', function()
	local h = newHorde()
	h:register('a', 0, 0)
	T.assertFalse(h:hearStimulus('a', 0, 0, 0, 0))
	T.assertFalse(h:hearStimulus('a', 0, 0, -5, 0))
	T.assertFalse(h:isAwake('a'))
end)

T.test('reveil unique : un seul true sur une rafale de stimuli', function()
	local h = newHorde()
	h:register('a', 0, 0)
	local wakes = 0
	for i = 1, 5 do
		if h:hearStimulus('a', 10 * i, 0, 600, i) then wakes = wakes + 1 end
	end
	T.assertEqual(wakes, 1)
	T.assertTrue(h:isAwake('a'))
end)

T.test('stimulus sur id inconnu : false sans crash', function()
	local h = newHorde()
	T.assertFalse(h:hearStimulus('fantome', 0, 0, 600, 0))
	T.assertEqual(h:awakeCount(), 0)
end)

T.test('updatePosition deplace la portee d audition', function()
	local h = newHorde()
	h:register('a', 0, 0)
	T.assertFalse(h:hearStimulus('a', 1000, 0, 600, 0))
	h:updatePosition('a', 900, 0)
	T.assertTrue(h:hearStimulus('a', 1000, 0, 600, 0))
	T.assertFalse(h:updatePosition('inconnu', 0, 0))
end)

T.test('positions invalides : pas d erreur, décisions refusées', function()
	local h = newHorde()
	h:register('a', nil, nil, { awake = true })
	T.assertFalse(h:hearStimulus('a', 0, 0, 600, 0), 'position nil : pas de réveil')
	-- La chasse ne dépend pas de la position du zombie, seulement de son état.
	local tx, ty = h:chaseTarget('a', 0, 0)
	T.assertEqual(tx, 0)
	T.assertEqual(ty, 0)
	T.assertEqual(h:chaseTarget('a', nil, 0), nil, 'joueur nil : pas de target')
	T.assertEqual(h:chaseTarget('inconnu', 0, 0), nil)
	h:register('dort', 0, 0)
	T.assertEqual(h:chaseTarget('dort', 0, 0), nil, 'dormant : pas de chasse')
end)

T.test('hearStimulusAll : ne reveille que les a portee, ordre d enregistrement', function()
	local h = newHorde()
	h:register('c', 0, 0)      -- seq 1, a portee
	h:register('a', 5000, 0)   -- seq 2, hors portee
	h:register('b', 10, 0)     -- seq 3, a portee
	local woke = h:hearStimulusAll(0, 0, 600, 0)
	T.assertEqual(#woke, 2)
	T.assertEqual(woke[1], 'c')
	T.assertEqual(woke[2], 'b')
	T.assertFalse(h:isAwake('a'))
	-- second passage : plus aucun réveil (déjà éveillés)
	local woke2 = h:hearStimulusAll(0, 0, 600, 1)
	T.assertEqual(#woke2, 0)
end)

-- ---------------------------------------------------------------------------
-- Chasse directe : cible joueur exacte, sans contournement ni réaction aux tirs
-- ---------------------------------------------------------------------------

T.test('chasse directe : chaque éveillé reçoit exactement la position du joueur', function()
	local h = newHorde()
	h:register('dort', 0, 0)
	-- Vingt éveillés à des distances très différentes : aucun quota central,
	-- aucun rayon d'activation et aucun offset ne doit modifier leur cible.
	for i = 1, 20 do
		local angle = i * 0.37
		local distance = (i % 2 == 0) and (5000 + i) or (i * 3)
		h:register('z' .. i, math.cos(angle) * distance,
			math.sin(angle) * distance, { awake = true })
	end
	T.assertEqual(h:awakeCount(), 20)
	for i = 1, 20 do
		local tx, ty = h:chaseTarget('z' .. i, 123, 456)
		T.assertEqual(tx, 123, 'cible X exacte pour z' .. i)
		T.assertEqual(ty, 456, 'cible Y exacte pour z' .. i)
	end
	T.assertEqual(h:chaseTarget('dort', 123, 456), nil, 'dormant exclu')
	T.assertEqual(h:chaseTarget('fantome', 123, 456), nil, 'inconnu exclu')
end)

T.test('chasse directe : pas de demi-tour ni point offset quand le joueur bouge', function()
	local h = newHorde()
	h:register('a', 0, 0, { awake = true })
	local px, py = 100, 0
	local tx, ty = h:chaseTarget('a', px, py)
	T.assertEqual(tx, px)
	T.assertEqual(ty, py)
	-- Le joueur passe derrière le zombie : la nouvelle destination est encore
	-- sa position exacte, jamais un point de contour ou l'ancienne destination.
	px, py = -100, 0
	tx, ty = h:chaseTarget('a', px, py)
	T.assertEqual(tx, -100)
	T.assertEqual(ty, 0)
	px, py = 0, 500
	tx, ty = h:chaseTarget('a', px, py)
	T.assertEqual(tx, 0)
	T.assertEqual(ty, 500)
end)

T.test('tir entendu par un éveillé : aucune transition ni interruption de la cible', function()
	local h = newHorde()
	h:register('a', 0, 0, { awake = true })
	local px, py = 500, 0
	-- Un tir près du joueur est un stimulus sonore, pas un nouvel ordre de
	-- déplacement : un zombie déjà éveillé ne change ni état ni destination.
	T.assertFalse(h:hearStimulus('a', px, py, 900, 1))
	T.assertEqual(#h:hearStimulusAll(px, py, 900, 1), 0)
	T.assertTrue(h:isAwake('a'))
	T.assertEqual(h:awakeCount(), 1)
	local tx, ty = h:chaseTarget('a', px, py)
	T.assertEqual(tx, 500)
	T.assertEqual(ty, 0)
	-- La fuite/startle liées aux tirs sont neutralisées par zombie_types et
	-- couvertes par test_zombie_types.lua ; ici la cible suit toujours le joueur.
	px, py = -300, 200
	T.assertFalse(h:hearStimulus('a', 500, 0, 900, 2))
	tx, ty = h:chaseTarget('a', px, py)
	T.assertEqual(tx, -300)
	T.assertEqual(ty, 200)
end)

T.test('forget : le zombie retiré ne reçoit plus de cible de chasse', function()
	local h = newHorde()
	h:register('a', 0, 0, { awake = true })
	local tx, ty = h:chaseTarget('a', 10, 20)
	T.assertEqual(tx, 10)
	T.assertEqual(ty, 20)
	T.assertTrue(h:forget('a'))
	T.assertEqual(h:count(), 0)
	T.assertEqual(h:chaseTarget('a', 10, 20), nil)
	T.assertFalse(h:forget('a'))
end)

-- ---------------------------------------------------------------------------
-- Attaque au contact : immédiate, sans double cooldown
-- ---------------------------------------------------------------------------

T.test('premier contact : attaque immediate, aucune attente', function()
	local h = newHorde()
	h:register('a', 0, 0, { awake = true })
	T.assertTrue(h:canContactAttack('a', 10, 0))
	T.assertTrue(h:tryContactAttack('a', 10, 0))
end)

T.test('pas de double coup : second appel au meme instant refuse', function()
	local h = newHorde()
	h:register('a', 0, 0, { awake = true })
	T.assertTrue(h:tryContactAttack('a', 10, 0))
	T.assertFalse(h:tryContactAttack('a', 10, 0))
	T.assertFalse(h:canContactAttack('a', 10, 0))
end)

T.test('gate expiré : nouvelle attaque a l intervalle, pas avant', function()
	local h = newHorde({ attackInterval = 1.0 })
	h:register('a', 0, 0, { awake = true })
	T.assertTrue(h:tryContactAttack('a', 10, 0))
	T.assertFalse(h:tryContactAttack('a', 10, 0.5))
	T.assertFalse(h:tryContactAttack('a', 10, 0.999))
	T.assertTrue(h:tryContactAttack('a', 10, 1.0))
	T.assertFalse(h:tryContactAttack('a', 10, 1.5))
	T.assertTrue(h:tryContactAttack('a', 10, 2.0))
end)

T.test('hors portee : refuse SANS consommer le gate', function()
	local h = newHorde()
	h:register('a', 0, 0, { awake = true })
	T.assertFalse(h:tryContactAttack('a', 500, 0))
	T.assertFalse(h:tryContactAttack('a', 37, 0)) -- juste au-dessus de contactRange=36
	-- le gate n'a pas été consommé : le contact suivant est immédiat
	T.assertTrue(h:tryContactAttack('a', 36, 0))
end)

T.test('dormant en contact : jamais d attaque', function()
	local h = newHorde()
	h:register('a', 0, 0) -- dormant
	T.assertFalse(h:tryContactAttack('a', 5, 0))
	T.assertFalse(h:canContactAttack('a', 5, 0))
end)

T.test('intervalle par zombie : un sprinter frappe plus souvent', function()
	local h = newHorde({ attackInterval = 1.0 })
	h:register('sprinter', 0, 0, { awake = true, attackInterval = 0.65 })
	h:register('normal', 0, 0, { awake = true })
	T.assertTrue(h:tryContactAttack('sprinter', 10, 0))
	T.assertTrue(h:tryContactAttack('normal', 10, 0))
	T.assertTrue(h:tryContactAttack('sprinter', 10, 0.65), 'sprinter prêt à 0.65')
	T.assertFalse(h:tryContactAttack('normal', 10, 0.65), 'normal pas avant 1.0')
	T.assertTrue(h:tryContactAttack('normal', 10, 1.0))
	-- setAttackInterval à chaud : ne déplace pas le gate déjà arme (prochain
	-- coup à 2.0), mais s'applique au coup SUIVANT (2.0 + 0.5 = 2.5)
	T.assertTrue(h:setAttackInterval('normal', 0.5))
	T.assertFalse(h:tryContactAttack('normal', 10, 1.5))
	T.assertTrue(h:tryContactAttack('normal', 10, 2.0))
	T.assertFalse(h:tryContactAttack('normal', 10, 2.4))
	T.assertTrue(h:tryContactAttack('normal', 10, 2.5))
	T.assertFalse(h:setAttackInterval('fantome', 1))
end)

T.test('canContactAttack sans effet de bord, noteContactAttack consomme', function()
	local h = newHorde({ attackInterval = 2.0 })
	h:register('a', 0, 0, { awake = true })
	T.assertTrue(h:canContactAttack('a', 10, 0))
	T.assertTrue(h:canContactAttack('a', 10, 0))
	T.assertTrue(h:canContactAttack('a', 10, 0), 'répétition sans consommation')
	local interval = h:noteContactAttack('a', 0)
	T.assertEqual(interval, 2.0)
	T.assertFalse(h:canContactAttack('a', 10, 0))
	T.assertFalse(h:canContactAttack('a', 10, 1.9))
	T.assertTrue(h:canContactAttack('a', 10, 2.0))
	T.assertEqual(h:noteContactAttack('fantome', 0), 0)
end)

T.test('id inconnu : jamais d attaque', function()
	local h = newHorde()
	T.assertFalse(h:canContactAttack('fantome', 5, 0))
	T.assertFalse(h:tryContactAttack('fantome', 5, 0))
end)

-- ---------------------------------------------------------------------------
-- Piles de ralentissement : cumul, plafond, expiration
-- ---------------------------------------------------------------------------

T.test('une pile : multiplicateur = 1 - slowPerStack', function()
	local h = newHorde({ slowPerStack = 0.15, slowDuration = 3.0 })
	T.assertEqual(h:getSlowMultiplier(0), 1)
	local n = h:addSlowStack('z1', 0)
	T.assertEqual(n, 1)
	T.assertEqual(h:slowStackCount(0), 1)
	T.assertNear(h:getSlowMultiplier(0), 0.85, 1e-9)
end)

T.test('cumul de zombies DIFFERENTS simultanes', function()
	local h = newHorde({ slowPerStack = 0.15, slowDuration = 3.0 })
	h:addSlowStack('z1', 0)
	h:addSlowStack('z2', 0.1)
	h:addSlowStack('z3', 0.2)
	T.assertEqual(h:slowStackCount(0.2), 3)
	T.assertNear(h:getSlowMultiplier(0.2), 1 - 0.45, 1e-9)
end)

T.test('meme source : refresh sans empiler, expiration prolongee', function()
	local h = newHorde({ slowPerStack = 0.15, slowDuration = 3.0 })
	h:addSlowStack('z1', 0)
	h:addSlowStack('z1', 2.0) -- même zombie frappe à nouveau
	T.assertEqual(h:slowStackCount(2.0), 1, 'une pile par source')
	T.assertEqual(h:slowStackCount(3.5), 1, 'expiration repoussée à 5.0')
	T.assertEqual(h:slowStackCount(5.0), 0)
	T.assertEqual(h:slowStackCount(4.999), 1)
end)

T.test('plafond : le cumul ne depasse jamais slowMax', function()
	local h = newHorde({ slowPerStack = 0.15, slowMax = 0.6, slowDuration = 10 })
	for i = 1, 6 do h:addSlowStack('z' .. i, 0) end
	T.assertEqual(h:slowStackCount(0), 6)
	T.assertNear(h:getSlowMultiplier(0), 1 - 0.6, 1e-9, 'plafonné à 0.4')
end)

T.test('plancher : slowMinMultiplier meme si slowMax est extreme', function()
	local h = newHorde({ slowPerStack = 0.5, slowMax = 0.95, slowMinMultiplier = 0.3, slowDuration = 10 })
	h:addSlowStack('z1', 0)
	h:addSlowStack('z2', 0)
	T.assertNear(h:getSlowMultiplier(0), 0.3, 1e-9)
end)

T.test('expiration : pile active avant l echeance, expiree a l echeance', function()
	local h = newHorde({ slowDuration = 3.0 })
	h:addSlowStack('z1', 0)
	T.assertEqual(h:slowStackCount(2.999), 1)
	T.assertNear(h:getSlowMultiplier(2.999), 0.85, 1e-9)
	T.assertEqual(h:slowStackCount(3.0), 0, 'expiresAt <= now est expiré')
	T.assertEqual(h:getSlowMultiplier(3.0), 1)
end)

T.test('expirations independantes par source', function()
	local h = newHorde({ slowDuration = 3.0 })
	h:addSlowStack('A', 0)
	h:addSlowStack('B', 2.0)
	T.assertEqual(h:slowStackCount(3.5), 1, 'A expirée (3.0), B active (5.0)')
	T.assertNear(h:getSlowMultiplier(3.5), 0.85, 1e-9)
	T.assertEqual(h:slowStackCount(5.0), 0)
end)

T.test('update(now) compte exact des expirees', function()
	local h = newHorde({ slowDuration = 3.0 })
	h:addSlowStack('A', 0)   -- expire à 3.0
	h:addSlowStack('B', 1.0) -- expire à 4.0
	h:addSlowStack('C', 2.0) -- expire à 5.0
	T.assertEqual(h:update(3.5), 1, 'seule A est expirée à 3.5')
	T.assertEqual(h:slowStackCount(3.5), 2)
	T.assertEqual(h:update(4.0), 1, 'B expire à 4.0 (<= now)')
	T.assertEqual(h:update(4.0), 0, 'plus rien à expirer')
	T.assertEqual(h:slowStackCount(4.0), 1)
end)

T.test('clearSlow et removeSlowStack', function()
	local h = newHorde({ slowDuration = 10 })
	h:addSlowStack('A', 0)
	h:addSlowStack('B', 0)
	T.assertTrue(h:removeSlowStack('A'))
	T.assertFalse(h:removeSlowStack('A'))
	T.assertEqual(h:slowStackCount(0), 1)
	h:clearSlow()
	T.assertEqual(h:slowStackCount(0), 0)
	T.assertEqual(h:getSlowMultiplier(0), 1)
end)

T.test('addSlowStack : source nil ignoree, slowDuration 0 ne stocke rien', function()
	local h = newHorde({ slowDuration = 3.0 })
	T.assertEqual(h:addSlowStack(nil, 0), 0)
	local h0 = newHorde({ slowDuration = 0 })
	T.assertEqual(h0:addSlowStack('A', 0), 0)
	T.assertEqual(h0:slowStackCount(0), 0)
end)

T.test('forget ne retire pas les piles deja posees (effet jusqu a expiration)', function()
	local h = newHorde({ slowDuration = 3.0 })
	h:register('z1', 0, 0, { awake = true })
	h:addSlowStack('z1', 0)
	h:forget('z1')
	T.assertEqual(h:slowStackCount(1.0), 1, 'la pile survit à la mort du zombie')
	T.assertEqual(h:slowStackCount(3.0), 0)
end)

-- ---------------------------------------------------------------------------
-- Reset entre runs
-- ---------------------------------------------------------------------------

T.test('reset : tout est efface entre deux runs', function()
	local h = newHorde({ attackInterval = 1.0, slowDuration = 3.0 })
	-- run 1 : on salit tout
	h:register('a', 0, 0, { awake = true })
	h:register('b', 0, 0)
	T.assertTrue(h:hearStimulus('b', 0, 0, 600, 0))
	T.assertTrue(h:tryContactAttack('a', 10, 0))
	h:addSlowStack('a', 0)
	h:addSlowStack('b', 0)
	-- reset
	h:reset()
	T.assertEqual(h:count(), 0)
	T.assertEqual(h:awakeCount(), 0)
	T.assertEqual(h:chaseTarget('a', 0, 0), nil)
	T.assertEqual(h:slowStackCount(0), 0)
	T.assertEqual(h:getSlowMultiplier(0), 1)
	-- run 2 : comportement de neuf
	h:register('a', 0, 0)
	T.assertFalse(h:isAwake('a'), 'dormant de nouveau')
	T.assertTrue(h:hearStimulus('a', 0, 0, 600, 0), 'réveil à nouveau possible')
	local tx, ty = h:chaseTarget('a', 40, 50)
	T.assertEqual(tx, 40, 'chasse directe dès le réveil')
	T.assertEqual(ty, 50)
	T.assertTrue(h:tryContactAttack('a', 10, 0), 'gate d attaque remis à zéro')
	T.assertEqual(h:addSlowStack('a', 0), 1)
end)

-- ---------------------------------------------------------------------------
-- Vue : inSightCone (logique pure)
-- ---------------------------------------------------------------------------

T.test('inSightCone : 360° voit partout, cône étroit refuse le dos, regard inconnu', function()
	local full = { range = 420, touch = 40, halfFov = math.pi }
	local narrow = { range = 420, touch = 40, halfFov = math.rad(60) }
	-- 360° : toute direction passe, y compris dans le dos du zombie.
	T.assertTrue(horde_ai.inSightCone(200, 0, 0, 0, 0, full), '360° : dos exposé')
	T.assertTrue(horde_ai.inSightCone(200, 0, math.pi, 0, 0, full), '360° : face')
	T.assertTrue(horde_ai.inSightCone(0, 200, -math.pi / 2, 0, 0, full), '360° : côté')
	-- Cône 120° (sightFovOther) : dans le dos refusé, face accepté.
	T.assertFalse(horde_ai.inSightCone(200, 0, 0, 0, 0, narrow), 'cône : dos refusé')
	T.assertTrue(horde_ai.inSightCone(-200, 0, 0, 0, 0, narrow), 'cône : face acceptée')
	-- Regard inconnu (angle nil) : refusé dans un cône, accepté à 360°
	-- (un cercle plein n'a pas de direction qui pourrait exclure).
	T.assertFalse(horde_ai.inSightCone(200, 0, nil, 0, 0, narrow), 'cône : regard inconnu refusé')
	T.assertTrue(horde_ai.inSightCone(200, 0, nil, 0, 0, full), '360° : regard inconnu accepté')
	-- Portée et contact inchangés dans les deux cas.
	T.assertFalse(horde_ai.inSightCone(500, 0, 0, 0, 0, full), 'hors de portée')
	T.assertTrue(horde_ai.inSightCone(30, 0, nil, 0, 0, narrow), 'contact : cône ignoré')
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
