-- DEAD SIGNAL — tests de la colle moteur de horde_ai (mocks, aucun jeu lancé)
-- Chaque fonction glue* est testée contre des acteurs simulés qui reproducent
-- les signatures PROUVÉES par disassembly (voir en-tête de horde_ai.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'

local T = require('test_harness')
local horde_ai = require('scripts/horde_ai')

-- ---------------------------------------------------------------------------
-- Mocks
-- ---------------------------------------------------------------------------

-- Grille monde->grille prouvée : les indices grille sont les pixels / 16.
local function makeGrid()
	local grid = { calls = {} }
	function grid:worldToGrid(x, y)
		self.calls[#self.calls + 1] = { x, y }
		return x / 16, y / 16
	end
	return grid
end

local function makeState(id, goToAlertResult)
	local st = { id = id, always = nil, canSearch = nil, alertCalls = 0 }
	function st:goToAlert()
		self.alertCalls = self.alertCalls + 1
		return goToAlertResult
	end
	function st:setAlways(v) self.always = v end
	function st:setCanSearch(v) self.canSearch = v end
	return st
end

local function makeNpc(x, y)
	local npc = {
		x = x, y = y, grid = makeGrid(),
		state = makeState('goon_idle', true),
		destPos = nil, suspicion = 0, canUsePath = nil,
		visionEnemy = nil, enemyInSight = nil,
	}
	function npc:getState() return self.state end
	function npc:setDestPos(gx, gy) self.destPos = { gx, gy } end
	function npc:changeSuspicion(n) self.suspicion = self.suspicion + n end
	function npc:setCanUsePath(v) self.canUsePath = v end
	function npc:setVisionEnemy(p) self.visionEnemy = p end
	function npc:setEnemyInSight(p) self.enemyInSight = p end
	function npc:getPos() return self.x, self.y end
	function npc:getCenter() return self.x, self.y end
	return npc
end

local function makePlayer(x, y)
	local player = { x = x, y = y }
	function player:getPos() return self.x, self.y end
	function player:getCenter() return self.x, self.y end
	return player
end

-- Mock melee calqué sur les signatures prouvées (actor.lua) :
-- getMeleePosition, getMeleeQueryRange (3 retours), canPerformMelee
-- (cooldown), canMelee (état), performMelee.
local function makeMeleeNpc(x, y, range)
	local npc = makeNpc(x, y)
	npc.meleeRange = range
	npc.queryRange = range
	npc.attacks = 0
	npc.cooldown = 0
	npc.canMeleeFlag = true
	npc.dead = false
	npc.unconscious = false
	npc.performResult = true
	npc.viewAngle = nil
	npc.forced = false
	function npc:getMeleePosition() return self.x, self.y end
	function npc:getMeleeQueryRange() return nil, nil, self.queryRange end
	function npc:isDead() return self.dead end
	function npc:isUnconscious() return self.unconscious end
	function npc:setTargetViewAngleOverride(a) self.viewAngle = a end
	function npc:forceViewAngle() self.forced = true end
	function npc:canPerformMelee() return self.cooldown <= 0 end
	function npc:canMelee() return self.canMeleeFlag end
	function npc:performMelee()
		self.attacks = self.attacks + 1
		self.cooldown = 1.0 -- le moteur pose meleeCooldown = timing.strike
		return self.performResult
	end
	return npc
end

-- ---------------------------------------------------------------------------
-- glueSetDest : conversion monde -> grille puis setDestPos
-- ---------------------------------------------------------------------------

T.test('glueSetDest : setDestPos recoit des indices de GRILLE (pixels/16)', function()
	local npc = makeNpc(0, 0)
	T.assertTrue(horde_ai.glueSetDest(npc, 320, 160))
	T.assertEqual(#npc.grid.calls, 1)
	T.assertEqual(npc.grid.calls[1][1], 320)
	T.assertEqual(npc.destPos[1], 20)
	T.assertEqual(npc.destPos[2], 10)
end)

T.test('glueSetDest : repli sur la grille du sol du world sans npc.grid', function()
	local npc = makeNpc(0, 0)
	npc.grid = nil
	local floorGrid = makeGrid()
	_G.game = { worldObject = {
		getFloorTileGrid = function() return floorGrid end,
	} }
	T.assertTrue(horde_ai.glueSetDest(npc, 64, 32))
	T.assertEqual(npc.destPos[1], 4)
	T.assertEqual(npc.destPos[2], 2)
	_G.game = nil
end)

T.test('glueSetDest : arguments invalides ou API absente -> false sans crash', function()
	local npc = makeNpc(0, 0)
	T.assertFalse(horde_ai.glueSetDest(nil, 0, 0))
	T.assertFalse(horde_ai.glueSetDest(npc, nil, 0))
	T.assertFalse(horde_ai.glueSetDest(npc, 0, 'x'))
	local sansAPI = { x = 0, y = 0 }
	T.assertFalse(horde_ai.glueSetDest(sansAPI, 10, 10))
	-- worldToGrid qui leve une erreur : pcall avale, false
	local cassant = makeNpc(0, 0)
	function cassant.grid:worldToGrid() error('grille cassée') end
	T.assertFalse(horde_ai.glueSetDest(cassant, 10, 10))
end)

-- ---------------------------------------------------------------------------
-- Position canonique : getCenter, puis getPos, puis champs x/y
-- ---------------------------------------------------------------------------

T.test('canonicalPlayerPos : centre prioritaire et replis documentes', function()
	local player = { x = 1, y = 2 }
	function player:getPos() return 3, 4 end
	function player:getCenter() return 5, 6 end
	local x, y = horde_ai.canonicalPlayerPos(player)
	T.assertEqual(x, 5)
	T.assertEqual(y, 6)
	function player:getCenter() error('centre indisponible') end
	x, y = horde_ai.canonicalPlayerPos(player)
	T.assertEqual(x, 3)
	T.assertEqual(y, 4)
	player.getCenter = nil
	function player:getPos() return 'invalide', 4 end
	x, y = horde_ai.canonicalPlayerPos(player)
	T.assertEqual(x, 1)
	T.assertEqual(y, 2)
	player.getPos = nil
	x, y = horde_ai.canonicalPlayerPos(player)
	T.assertEqual(x, 1)
	T.assertEqual(y, 2)
	T.assertEqual(horde_ai.canonicalPlayerPos({}), nil)
	T.assertEqual(horde_ai.canonicalPlayerPos(nil), nil)
end)

T.test('glueChasePlayer : getPos different de getCenter ne change jamais la cible', function()
	local npc = makeNpc(0, 0)
	local player = makePlayer(-160, -320)
	function player:getCenter() return 320, 160 end
	T.assertTrue(horde_ai.glueChasePlayer(npc, player))
	T.assertEqual(npc.grid.calls[1][1], 320)
	T.assertEqual(npc.grid.calls[1][2], 160)
	T.assertEqual(npc.destPos[1], 20)
	T.assertEqual(npc.destPos[2], 10)
end)

-- ---------------------------------------------------------------------------
-- glueWake : réveil = alerte + chasse (séquence prouvée npc_spawn.lua)
-- ---------------------------------------------------------------------------

T.test('glueWake : sequence complete alerte + chasse du joueur', function()
	local npc = makeNpc(100, 100)
	local player = makePlayer(400, 300)
	T.assertTrue(horde_ai.glueWake(npc, player))
	T.assertEqual(npc.state.alertCalls, 1)
	T.assertEqual(npc.state.always, true)
	T.assertEqual(npc.state.canSearch, true)
	T.assertEqual(npc.suspicion, 2)
	T.assertEqual(npc.canUsePath, true)
	T.assertEqual(npc.visionEnemy, player)
	T.assertEqual(npc.enemyInSight, player)
	T.assertTrue(npc.destPos ~= nil, 'destination posée')
	T.assertEqual(npc.destPos[1], 400 / 16)
	T.assertEqual(npc.destPos[2], 300 / 16)
end)

T.test('glueWake : le réveil utilise la même cible canonique que glueChasePlayer', function()
	local npc = makeNpc(100, 100)
	local player = makePlayer(-400, -300)
	function player:getCenter() return 400, 300 end
	T.assertTrue(horde_ai.glueWake(npc, player))
	T.assertEqual(npc.destPos[1], 400 / 16)
	T.assertEqual(npc.destPos[2], 300 / 16)
end)

T.test('glueWake : force une écriture même si la cellule est déjà cachée', function()
	local npc = makeNpc(100, 100)
	local player = makePlayer(400, 300)
	local writes = 0
	local rawSetDest = npc.setDestPos
	function npc:setDestPos(gx, gy)
		writes = writes + 1
		rawSetDest(self, gx, gy)
	end
	T.assertTrue(horde_ai.glueChasePlayer(npc, player))
	T.assertTrue(horde_ai.glueChasePlayer(npc, player))
	T.assertEqual(writes, 1, 'même cellule : le cache évite le second appel')
	T.assertTrue(horde_ai.glueWake(npc, player))
	T.assertEqual(writes, 2, 'le réveil force la réassertion à cellule identique')
	T.assertTrue(horde_ai.glueChasePlayer(npc, player))
	T.assertEqual(writes, 2, 'le cache se réarme après le réveil')
end)

T.test('glueWake : deja en alerte -> true sans rappler goToAlert', function()
	local npc = makeNpc(0, 0)
	npc.state = makeState('goon_alert', true)
	T.assertTrue(horde_ai.glueWake(npc, makePlayer(10, 10)))
	T.assertEqual(npc.state.alertCalls, 0)
end)

T.test('glueWake : goToAlert refuse -> false, mais pas de crash', function()
	local npc = makeNpc(0, 0)
	npc.state = makeState('goon_idle', false)
	T.assertFalse(horde_ai.glueWake(npc, makePlayer(10, 10)))
end)

T.test('glueWake : npc nil ou methodes cassantes -> false sans crash', function()
	T.assertFalse(horde_ai.glueWake(nil, makePlayer(0, 0)))
	local cassant = makeNpc(0, 0)
	function cassant:getState() error('état cassé') end
	T.assertFalse(horde_ai.glueWake(cassant, makePlayer(10, 10)))
	-- sans joueur : pas de destination, pas de crash
	local npc = makeNpc(0, 0)
	T.assertTrue(horde_ai.glueWake(npc, nil))
	T.assertEqual(npc.destPos, nil)
end)

-- ---------------------------------------------------------------------------
-- glueContactAttack : frappe au contact, gardes moteur respectées
-- ---------------------------------------------------------------------------

T.test('glueContactAttack : dans la portee, gardes OK -> coup parti et orientation', function()
	local npc = makeMeleeNpc(0, 0, 60)
	local player = makePlayer(0, 50)
	T.assertTrue(horde_ai.glueContactAttack(npc, player))
	T.assertEqual(npc.attacks, 1)
	T.assertEqual(npc.cooldown, 1.0, 'performMelee pose le cooldown moteur')
	T.assertTrue(npc.viewAngle ~= nil, 'orientation vers le joueur posée')
	T.assertTrue(npc.forced)
end)

T.test('glueContactAttack : hors portee -> pas de coup', function()
	local npc = makeMeleeNpc(0, 0, 60)
	T.assertFalse(horde_ai.glueContactAttack(npc, makePlayer(0, 500)))
	T.assertEqual(npc.attacks, 0)
end)

T.test('glueContactAttack : cooldown moteur (canPerformMelee false) -> pas de coup', function()
	local npc = makeMeleeNpc(0, 0, 60)
	npc.cooldown = 0.5 -- canPerformMelee = meleeCooldown <= 0 (prouvé)
	T.assertFalse(horde_ai.glueContactAttack(npc, makePlayer(0, 50)))
	T.assertEqual(npc.attacks, 0, 'la garde moteur ne est jamais contournée')
end)

T.test('glueContactAttack : canMelee false -> pas de coup', function()
	local npc = makeMeleeNpc(0, 0, 60)
	npc.canMeleeFlag = false
	T.assertFalse(horde_ai.glueContactAttack(npc, makePlayer(0, 50)))
	T.assertEqual(npc.attacks, 0)
end)

T.test('glueContactAttack : zombie mort ou inconscient -> pas de coup', function()
	local npc = makeMeleeNpc(0, 0, 60)
	npc.dead = true
	T.assertFalse(horde_ai.glueContactAttack(npc, makePlayer(0, 50)))
	npc.dead = false
	npc.unconscious = true
	T.assertFalse(horde_ai.glueContactAttack(npc, makePlayer(0, 50)))
	T.assertEqual(npc.attacks, 0)
end)

T.test('glueContactAttack : performMelee retourne false -> false', function()
	local npc = makeMeleeNpc(0, 0, 60)
	npc.performResult = false
	T.assertFalse(horde_ai.glueContactAttack(npc, makePlayer(0, 50)))
end)

T.test('glueContactAttack : acteur incomplet ou nil -> false sans crash', function()
	T.assertFalse(horde_ai.glueContactAttack(nil, makePlayer(0, 0)))
	T.assertFalse(horde_ai.glueContactAttack(makeNpc(0, 0), makePlayer(0, 0)))
	T.assertFalse(horde_ai.glueContactAttack(makeMeleeNpc(0, 0, 60), nil))
	local cassant = makeMeleeNpc(0, 0, 60)
	function cassant:getMeleePosition() error('cassé') end
	T.assertFalse(horde_ai.glueContactAttack(cassant, makePlayer(0, 50)))
end)

-- ---------------------------------------------------------------------------
-- glueWrapHearing : livraison moteur du bruit à un zombie (goon.lua:4664)
-- ---------------------------------------------------------------------------

T.test('glueWrapHearing : callback puis vanilla avec les args prouvés', function()
	local npc = makeNpc(0, 0)
	local ordre = {}
	local recus = nil
	function npc:onHearSound(x, y, radius, soundType, emitter, travel)
		ordre[#ordre + 1] = 'vanilla'
	end
	T.assertTrue(horde_ai.glueWrapHearing(npc, function(nself, x, y, radius, soundType, emitter, travel)
		ordre[#ordre + 1] = 'callback'
		recus = { nself, x, y, radius, soundType, emitter, travel }
	end))
	local emitter = { nom = 'joueur' }
	npc:onHearSound(100, 200, 350, 4, emitter, 0.5)
	T.assertEqual(#ordre, 2)
	T.assertEqual(ordre[1], 'callback')
	T.assertEqual(ordre[2], 'vanilla')
	T.assertEqual(recus[1], npc)
	T.assertEqual(recus[2], 100)
	T.assertEqual(recus[3], 200)
	T.assertEqual(recus[4], 350)
	T.assertEqual(recus[5], 4)
	T.assertEqual(recus[6], emitter)
	T.assertEqual(recus[7], 0.5)
end)

T.test('glueWrapHearing : veto false sur un tir empeche toute reaction vanilla', function()
	local npc = makeNpc(0, 0)
	local vanillaCalls, callbackCalls = 0, 0
	function npc:onHearSound(x, y)
		vanillaCalls = vanillaCalls + 1
		-- Reproduit la redirection d Investigation observee dans alert.lua:541.
		self.destPos = { x, y }
	end
	T.assertTrue(horde_ai.glueWrapHearing(npc, function()
		callbackCalls = callbackCalls + 1
		return false -- zombie déjà éveillé : on conserve la chasse directe
	end))
	npc:onHearSound(500, 600, 900, 4, { nom = 'tir' }, 0)
	T.assertEqual(callbackCalls, 1)
	T.assertEqual(vanillaCalls, 0, 'aucun setDestPos/enquête vanilla après le tir')
	T.assertEqual(npc.destPos, nil)
end)

T.test('glueWrapHearing : double wrap remplace le callback sans seconde enveloppe', function()
	local npc = makeNpc(0, 0)
	local oldCalls, newCalls, vanillaCalls = 0, 0, 0
	function npc:onHearSound() vanillaCalls = vanillaCalls + 1 end
	T.assertTrue(horde_ai.glueWrapHearing(npc, function()
		oldCalls = oldCalls + 1
	end))
	local wrapped = npc.onHearSound
	T.assertFalse(horde_ai.glueWrapHearing(npc, function()
		newCalls = newCalls + 1
		return false
	end))
	T.assertEqual(npc.onHearSound, wrapped, 'une seule enveloppe instance')
	npc:onHearSound(0, 0, 100, 1, nil, 0)
	T.assertEqual(oldCalls, 0, 'ancien callback obsolète remplacé')
	T.assertEqual(newCalls, 1)
	T.assertEqual(vanillaCalls, 0, 'le nouveau veto est bien actif')
	T.assertFalse(horde_ai.glueWrapHearing(makeNpc(0, 0), function() end), 'API absente')
	T.assertFalse(horde_ai.glueWrapHearing(nil, function() end))
end)

T.test('glueWrapHearing : callback cassant sans politique conserve le vanilla historique', function()
	local npc = makeNpc(0, 0)
	local vanillaCalls = 0
	function npc:onHearSound() vanillaCalls = vanillaCalls + 1 end
	horde_ai.glueWrapHearing(npc, function() error('callback cassé') end)
	npc:onHearSound(0, 0, 100, 1, nil, 0)
	T.assertEqual(vanillaCalls, 1)
end)

T.test('glueWrapHearing : erreur callback + politique false veto le bruit de l éveillé', function()
	local npc = makeNpc(0, 0)
	local vanillaCalls, policyCalls = 0, 0
	function npc:onHearSound(x, y)
		vanillaCalls = vanillaCalls + 1
		self.destPos = { x, y }
	end
	horde_ai.glueWrapHearing(npc, function() error('callback cassé') end, function()
		policyCalls = policyCalls + 1
		return false -- politique du contrôleur pour un zombie déjà éveillé
	end)
	npc:onHearSound(500, 600, 900, 4, nil, 0)
	T.assertEqual(policyCalls, 1)
	T.assertEqual(vanillaCalls, 0)
	T.assertEqual(npc.destPos, nil)
end)

T.test('glueWrapHearing : erreur de la politique est fail-closed sans casser le startup', function()
	local npc = makeNpc(0, 0)
	local vanillaCalls = 0
	function npc:onHearSound() vanillaCalls = vanillaCalls + 1 end
	T.assertTrue(horde_ai.glueWrapHearing(npc, function() error('callback') end,
		function() error('politique cassée') end))
	local ok = pcall(function() npc:onHearSound(0, 0, 100, 1, nil, 0) end)
	T.assertTrue(ok, 'aucune erreur ne doit interrompre la boucle de jeu')
	T.assertEqual(vanillaCalls, 0)
end)

T.test('glueWrapHearing : erreur vanilla relancee APRES le callback (visible)', function()
	local npc = makeNpc(0, 0)
	function npc:onHearSound() error('vanilla cassé') end
	local callbackAppele = false
	horde_ai.glueWrapHearing(npc, function() callbackAppele = true end)
	local ok, err = pcall(function() npc:onHearSound(0, 0, 100, 1, nil, 0) end)
	T.assertFalse(ok)
	T.assertTrue(tostring(err):find('vanilla cassé') ~= nil)
	T.assertTrue(callbackAppele, 'le callback a quand même eu lieu')
end)

T.test('glueWrapHearing + hearStimulus : réveil unique et tirs sans enquête vanilla', function()
	local h = horde_ai.new({ hearRadius = 600 })
	local npc = makeNpc(100, 100)
	local player = makePlayer(150, 100)
	h:register(npc, 100, 100)
	local vanillaCalls = 0
	function npc:onHearSound() vanillaCalls = vanillaCalls + 1 end
	horde_ai.glueWrapHearing(npc, function(nself, x, y, radius, soundType, emitter)
		-- Même politique que controller:setupDormantHearing.
		if emitter ~= player then return true end
		if h:isAwake(nself) then return false end
		if h:hearStimulus(nself, x, y, radius, 0) then
			horde_ai.glueWake(nself, player)
			return false
		end
		return true
	end)
	-- Un grognement d'un AUTRE zombie reste vanilla et ne réveille pas le mod.
	npc:onHearSound(100, 100, 400, 4, { nom = 'autre zombie' }, 0)
	T.assertFalse(h:isAwake(npc))
	T.assertEqual(vanillaCalls, 1)
	-- Un pas/tir du joueur à portée réveille via le mod, sans enquête vanilla.
	npc:onHearSound(150, 100, 300, 1, player, 0)
	T.assertTrue(h:isAwake(npc))
	T.assertEqual(npc.state.alertCalls, 1)
	T.assertEqual(vanillaCalls, 1, 'le réveil joueur veto la réaction vanilla')
	-- Une fois éveillé, un nouveau tir ne change ni état ni destination vanilla.
	npc:onHearSound(150, 100, 300, 1, player, 0)
	T.assertEqual(npc.state.alertCalls, 1, 'pas de second réveil')
	T.assertEqual(vanillaCalls, 1, 'le tir sur un éveillé est ignoré par le vanilla')
end)

-- ---------------------------------------------------------------------------
-- glueWrapPlayerMeleeHit : hook d'impact réel du joueur
-- ---------------------------------------------------------------------------

T.test('glueWrapPlayerMeleeHit : callback appele AVANT les degats reels', function()
	local player = makePlayer(0, 0)
	local ordre = {}
	function player:onHitMelee(attacker, damage, damageType)
		ordre[#ordre + 1] = 'degats'
		self.lastDamage = damage
	end
	local vu = nil
	T.assertTrue(horde_ai.glueWrapPlayerMeleeHit(player, function(attacker, damage, damageType)
		ordre[#ordre + 1] = 'callback'
		vu = { attacker, damage, damageType }
	end))
	local attacker = { nom = 'zombie' }
	player:onHitMelee(attacker, 8, 'MELEE')
	T.assertEqual(#ordre, 2)
	T.assertEqual(ordre[1], 'callback')
	T.assertEqual(ordre[2], 'degats')
	T.assertEqual(vu[1], attacker)
	T.assertEqual(vu[2], 8)
	T.assertEqual(vu[3], 'MELEE')
	T.assertEqual(player.lastDamage, 8, 'les vrais dégâts sont appliqués')
end)

T.test('glueWrapPlayerMeleeHit : double enveloppe refusee, player sans API -> false', function()
	local player = makePlayer(0, 0)
	function player:onHitMelee() end
	T.assertTrue(horde_ai.glueWrapPlayerMeleeHit(player, function() end))
	T.assertFalse(horde_ai.glueWrapPlayerMeleeHit(player, function() end))
	T.assertFalse(horde_ai.glueWrapPlayerMeleeHit(makePlayer(0, 0), function() end))
	T.assertFalse(horde_ai.glueWrapPlayerMeleeHit(nil, function() end))
end)

T.test('glueWrapPlayerMeleeHit : callback qui leve une erreur n empeche pas les degats', function()
	local player = makePlayer(0, 0)
	local dmgAppliques = 0
	function player:onHitMelee(attacker, damage)
		dmgAppliques = dmgAppliques + 1
	end
	horde_ai.glueWrapPlayerMeleeHit(player, function() error('callback cassé') end)
	player:onHitMelee({}, 8, 'MELEE')
	T.assertEqual(dmgAppliques, 1)
end)

-- ---------------------------------------------------------------------------
-- glueAttachPlayerSlow / glueSetPlayerSlow : ralentissement réel du joueur
-- ---------------------------------------------------------------------------

local function makeSlowPlayer()
	local player = makePlayer(0, 0)
	player.slowdown = 1
	player.moveSpeedCalls = 0
	player.health = 100
	-- onHitMelee de la classe playerActor (player_controller.lua:4060, prouvé) :
	-- calculateImpactAngle puis takeDamage(damage * difficulty.damageMult, ...)
	function player:onHitMelee(attacker, damage, damageType)
		self.health = self.health - (damage or 0)
		self.lastAttacker = attacker
	end
	function player:updateMoveSpeed() self.moveSpeedCalls = self.moveSpeedCalls + 1 end
	-- reproduce updateGearNoise PROUVÉ (player_controller.lua:1903) :
	-- slowdown = 1 - (weaponSlowdownAdd + equipmentSlowdownAdd) * impact
	player.weaponSlowdownAdd = 0
	player.equipmentSlowdownAdd = 0
	function player:updateGearNoise()
		self.slowdown = 1 - (self.weaponSlowdownAdd + self.equipmentSlowdownAdd)
		self:updateMoveSpeed()
	end
	return player
end

T.test('glueSetPlayerSlow : slowdown = base * mult et updateMoveSpeed appele', function()
	local player = makeSlowPlayer()
	T.assertTrue(horde_ai.glueSetPlayerSlow(player, 0.5))
	T.assertNear(player.slowdown, 0.5, 1e-9)
	T.assertEqual(player.moveSpeedCalls, 1)
	T.assertTrue(horde_ai.glueSetPlayerSlow(player, 1))
	T.assertNear(player.slowdown, 1, 1e-9, 'mult 1 restaure la base')
end)

T.test('glueSetPlayerSlow : le wrap updateGearNoise reapplique apres changement d equipement', function()
	local player = makeSlowPlayer()
	horde_ai.glueSetPlayerSlow(player, 0.5)
	-- le joueur équipe une armure lourde : le jeu recalcule slowdown = 0.9
	player.weaponSlowdownAdd = 0.1
	player:updateGearNoise()
	T.assertNear(player.slowdown, 0.9 * 0.5, 1e-9,
		'base gear 0.9 * mult 0.5 — le slow survit au changement d équipement')
	-- retour à la normale
	horde_ai.glueSetPlayerSlow(player, 1)
	T.assertNear(player.slowdown, 0.9, 1e-9)
end)

T.test('glueSetPlayerSlow : bornage et entrees invalides', function()
	local player = makeSlowPlayer()
	T.assertFalse(horde_ai.glueSetPlayerSlow(nil, 0.5))
	T.assertFalse(horde_ai.glueSetPlayerSlow(player, nil))
	T.assertFalse(horde_ai.glueSetPlayerSlow(player, 0 / 0), 'NaN refuse')
	T.assertTrue(horde_ai.glueSetPlayerSlow(player, 2))
	T.assertNear(player.slowdown, 1, 1e-9, 'mult > 1 borné à 1')
	T.assertTrue(horde_ai.glueSetPlayerSlow(player, -5))
	T.assertNear(player.slowdown, 0.01, 1e-9, 'mult négatif borné à 0.01')
end)

T.test('glueAttachPlayerSlow idempotent', function()
	local player = makeSlowPlayer()
	T.assertTrue(horde_ai.glueAttachPlayerSlow(player))
	local wrap = player.updateGearNoise
	T.assertTrue(horde_ai.glueAttachPlayerSlow(player))
	T.assertEqual(player.updateGearNoise, wrap, 'pas de double enveloppe')
	T.assertFalse(horde_ai.glueAttachPlayerSlow(nil))
end)

-- ---------------------------------------------------------------------------
-- Scenario d'integration simule (boucle complete, moteur mocké)
-- ---------------------------------------------------------------------------

T.test('scenario complet : dormant -> entend -> chasse -> contact -> impact -> slow -> expiration', function()
	local h = horde_ai.new({
		hearRadius = 600, contactRange = 36, attackInterval = 1.0,
		slowDuration = 3.0, slowPerStack = 0.15, slowMax = 0.6,
	})
	local player = makeSlowPlayer()
	player.x, player.y = 1000, 1000
	-- hook d'impact réel du joueur -> pile de slow par zombie
	local hordeRef = h
	horde_ai.glueWrapPlayerMeleeHit(player, function(attacker)
		hordeRef:addSlowStack(attacker, hordeRef.now or 0)
	end)
	-- deux zombies déjà présents sur la map, DORMANTS
	local zA = makeMeleeNpc(200, 1000, 60)
	local zB = makeMeleeNpc(5000, 5000, 60)
	h:register(zA, 200, 1000)
	h:register(zB, 5000, 5000)
	T.assertEqual(h:awakeCount(), 0)
	-- 1) le joueur tire : stimulus sonore à sa position, rayon 900
	h.now = 0
	local woke = h:hearStimulusAll(1000, 1000, 900, 0)
	T.assertEqual(#woke, 1, 'seul zA est à portée')
	T.assertEqual(woke[1], zA)
	-- 2) réveil moteur : alerte + destination sur le joueur
	T.assertTrue(horde_ai.glueWake(zA, player))
	T.assertEqual(zA.destPos[1], 1000 / 16)
	-- 3) zA court (on simule son approche) puis arrive au contact
	zA.x, zA.y = 1000, 1040
	h:updatePosition(zA, zA.x, zA.y)
	local d = 40
	T.assertFalse(h:canContactAttack(zA, d, 0), 'hors contactRange=36')
	zA.x, zA.y = 1000, 1030
	h:updatePosition(zA, zA.x, zA.y)
	d = 30
	-- 4) attaque au contact : gate module + gardes moteur, puis note
	T.assertTrue(h:canContactAttack(zA, d, 0))
	T.assertTrue(horde_ai.glueContactAttack(zA, player), 'coup moteur parti')
	h:noteContactAttack(zA, 0)
	T.assertEqual(zA.attacks, 1)
	-- 5) le coup porte : _performMelee appelle player:onHitMelee (prouvé)
	player:onHitMelee(zA, 8, 'MELEE')
	T.assertEqual(h:slowStackCount(0), 1, 'impact -> pile de slow')
	horde_ai.glueSetPlayerSlow(player, h:getSlowMultiplier(0))
	T.assertNear(player.slowdown, 0.85, 1e-9)
	-- 6) pas de double coup tant que les cooldowns courent
	T.assertFalse(h:canContactAttack(zA, d, 0.5))
	T.assertFalse(horde_ai.glueContactAttack(zA, player), 'cooldown moteur aussi')
	T.assertEqual(zA.attacks, 1)
	-- 7) un SECOND zombie different frappe pendant que la pile 1 est active :
	--    les ralentissements cumulent
	zB.x, zB.y = 1000, 1020
	h:updatePosition(zB, zB.x, zB.y)
	T.assertTrue(h:hearStimulus(zB, 1000, 1000, 900, 0.6))
	horde_ai.glueWake(zB, player)
	h.now = 0.6
	T.assertTrue(h:canContactAttack(zB, 20, 0.6))
	T.assertTrue(horde_ai.glueContactAttack(zB, player))
	h:noteContactAttack(zB, 0.6)
	player:onHitMelee(zB, 8, 'MELEE')
	T.assertEqual(h:slowStackCount(0.6), 2, 'deux sources differentes cumulent')
	horde_ai.glueSetPlayerSlow(player, h:getSlowMultiplier(0.6))
	T.assertNear(player.slowdown, 0.70, 1e-9)
	-- 8) expiration : à t=3.6 la pile de zA (posée à 0) est expirée,
	--    celle de zB (posée à 0.6, expire à 3.6) aussi -> plus de slow
	T.assertEqual(h:slowStackCount(3.6), 0)
	horde_ai.glueSetPlayerSlow(player, h:getSlowMultiplier(3.6))
	T.assertNear(player.slowdown, 1, 1e-9, 'vitesse restaurée après expiration')
end)

T.test('en chasse, un point vu ou entendu (leurre du drone) ne le détourne pas', function()
	local heard = 0
	local state = { id = 'goon_alert', onSightPosChanged = function() heard = heard + 1 end,
		onHearPosChanged = function() heard = heard + 1 end }
	local npc = { getState = function() return state end, setState = function() end }
	T.assertTrue(horde_ai.glueSimplify(npc))
	npc.__dsSenses = false
	state:onSightPosChanged() state:onHearPosChanged()
	T.assertEqual(heard, 0)
	npc.__dsSenses = true -- aux aguets : le jeu garde sa réaction
	state:onSightPosChanged() state:onHearPosChanged()
	T.assertEqual(heard, 2)
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
