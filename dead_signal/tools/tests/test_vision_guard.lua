-- DEAD SIGNAL — crashlog « 70663:1390: attempt to index local 'obj' (a nil value) » :
-- reproduction hors jeu puis verification du garde-fou scripts/vision_guard.lua.
--
-- Ce que le crashlog dit (carte iv1_6, 1.4.12HF3) : _checkVisionEnemy (fichier 70663 =
-- game/actors/states/idle.lua, ligne 1390) indexe un 'obj' nil, appele par
-- checkVisionEnemies (ligne 1340) depuis update (ligne 625), lui-meme dans
-- goon.finishUpdate (239953 = game/actors/goon.lua, ligne 6633).
--
-- Mecanisme etabli par disassembly du bytecode (LuaJIT 2.1, -bl) :
--   - goon.getEnemies (goon.lua:6562) renvoie (self.enemies, self.singleEnemy) ;
--   - singleEnemy n'est recalcule que par filterEnemies (goon.lua:6560) ;
--   - goon.removeEvaluatedEnemy (goon.lua:6525) retire l'ennemi de self.enemies
--     (table.removeObject, extratable.lua:66) SANS recalculer singleEnemy ;
--   - idle.checkVisionEnemies (idle.lua:1330), quand singleEnemy est vrai, fait
--     local first = enemies[1] puis self:_checkVisionEnemy(first) SANS garde-fou ;
--   - idle._checkVisionEnemy (idle.lua:1389) indexe obj des la ligne 1390.
-- Donc : un NPC dont le SEUL ennemi est retire (liste vide, singleEnemy reste
-- vrai) plante a sa prochaine verification de vision. Le retrait arrive par
-- goon:remove (goon.lua:5139 : chaque NPC retire celui qui sort de la map), par
-- les appels directs du mod (elders.lua, blind) ou par tout autre mod.
--
-- Les maquettes ci-dessous reproduisent ces sémantiques à l'identique.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local vision_guard = require('scripts/vision_guard')

-- ---- table.removeObject fidèle à engine/extratable.lua:66-75 ----------------
local function removeObject(t, obj)
	for i, v in ipairs(t) do
		if v == obj then table.remove(t, i) return true, i end
	end
	return false, nil
end

-- ---- classe goon minimale, sémantiques vanilla du bytecode ------------------
local function makeGoonClass()
	local goon = {}
	function goon:filterEnemies(others, playerActor, passes) -- goon.lua:6539-6560
		self.enemies = {}
		self.enemiesMap = {}
		for _, npc in ipairs(others) do
			if npc ~= self and passes(self, npc) then
				table.insert(self.enemies, npc)
				self.enemiesMap[npc:getID()] = true
			end
		end
		if playerActor and passes(self, playerActor) then
			table.insert(self.enemies, playerActor)
			self.enemiesMap[playerActor:getID()] = true
		end
		self.singleEnemy = #self.enemies == 1 -- goon.lua:6560, seul endroit qui l'écrit
	end
	function goon:addEnemy(enemy) -- goon.lua:6532-6537 (ne recalcule pas singleEnemy non plus)
		if not self.enemiesMap[enemy:getID()] then
			table.insert(self.enemies, enemy)
			self.enemiesMap[enemy:getID()] = true
		end
	end
	function goon:removeEvaluatedEnemy(enemy) -- goon.lua:6525-6530, SANS recalculer singleEnemy
		if self.enemiesMap and self.enemiesMap[enemy:getID()] then
			removeObject(self.enemies, enemy)
			self.enemiesMap[enemy:getID()] = nil
		end
	end
	function goon:getEnemies() -- goon.lua:6562-6564
		return self.enemies, self.singleEnemy
	end
	return goon
end

-- ---- acteur minimal ----------------------------------------------------------
local function makeNPC(class, id)
	local npc = { id = id }
	function npc:getID() return self.id end
	function npc:isDead() return false end
	function npc:isUnconscious() return false end
	function npc:getInvisible() return false end
	function npc:advanceSightCheckDelay() return true end
	function npc:getPos() return 0, 0 end
	function npc:setVisionEnemy(e) self.visionEnemy = e end
	function npc:onRaycastHitTarget(e) self.hitTarget = e end
	return setmetatable(npc, { __index = class })
end

-- ---- état idle minimal, checkVisionEnemies/_checkVisionEnemy décompilés ------
-- idle.lua:1330-1387 et 1389-1400, reconstruits instruction par instruction
-- (la reconstruction compile au même bytecode que le jeu, vérifié au -bl).
local function makeState(actor)
	local state = { actor = actor }
	function state:checkVisionRaw(obj) return false, { math.huge } end -- jamais visible ici
	function state:_checkVisionEnemy(obj) -- idle.lua:1389-1400
		if not obj:isDead() and not obj:isUnconscious() and not obj:getInvisible() then
			local vis, res = self:checkVisionRaw(obj)
			if vis then return res[1] end
		end
		return math.huge
	end
	function state:checkVisionEnemies() -- idle.lua:1330-1387
		if not self.actor:advanceSightCheckDelay() then return false end
		local enemies, single = self.actor:getEnemies()
		if single then
			local first = enemies[1]
			local d = self:_checkVisionEnemy(first) -- idle.lua:1340, sans garde-fou
			if d < math.huge then
				self.actor:setVisionEnemy(first)
				self.actor:onRaycastHitTarget(first)
				return true
			end
		end
		local best, bestD = nil, math.huge
		local px, py = self.actor:getPos()
		for i = 1, #enemies do
			local e = enemies[i]
			local d2 = self:_checkVisionEnemy(e)
			if d2 < bestD then
				bestD = d2
				best = e
			end
		end
		if best then
			self.actor:setVisionEnemy(best)
			self.actor:onRaycastHitTarget(best)
		end
		return true
	end
	return state
end

local function alwaysPass() return true end

-- Installe le garde-fou sur une classe goon neufs et expose la globale actor.
local function installOn(goon)
	_G.actor = { registeredByID = { goon = goon } }
	return vision_guard.install()
end

-- ---- 1. reproduction du plantage, sans garde-fou ----------------------------
T.test('reproduction : seul ennemi retiré, singleEnemy périmé, checkVisionEnemies plante (crash iv1_6)', function()
	local goon = makeGoonClass()
	local player = makeNPC(goon, 'player')
	local npc = makeNPC(goon, 'goon_1')
	npc:filterEnemies({}, player, alwaysPass) -- enemies = {player}, singleEnemy = true
	T.assertEqual(npc.singleEnemy, true)
	npc:removeEvaluatedEnemy(player) -- la liste se vide, singleEnemy reste vrai (vanilla)
	T.assertEqual(#npc.enemies, 0)
	T.assertEqual(npc.singleEnemy, true, 'singleEnemy périmé reproduit')
	local state = makeState(npc)
	local ok, err = pcall(state.checkVisionEnemies, state)
	T.assertFalse(ok, 'checkVisionEnemies doit planter sans garde-fou')
	T.assertTrue(tostring(err):find("attempt to index local 'obj'", 1, true) ~= nil,
		'message du crashlog : ' .. tostring(err))
end)

-- ---- 2. le garde-fou corrige -------------------------------------------------
T.test('garde-fou : même scénario, plus de plantage et singleEnemy réaligné', function()
	local goon = makeGoonClass()
	T.assertTrue(installOn(goon), 'installation')
	local player = makeNPC(goon, 'player')
	local npc = makeNPC(goon, 'goon_1')
	npc:filterEnemies({}, player, alwaysPass)
	npc:removeEvaluatedEnemy(player)
	T.assertEqual(#npc.enemies, 0)
	T.assertEqual(npc.singleEnemy, false, 'singleEnemy réaligné comme filterEnemies le calculerait')
	local state = makeState(npc)
	local ok, err = pcall(state.checkVisionEnemies, state)
	T.assertTrue(ok, 'plus de plantage : ' .. tostring(err))
end)

-- ---- 3. le wrap couvre les sous-classes (chaîne mtindex, actor.lua:200) ------
T.test('garde-fou : propagation aux classes filles par la chaîne __index (zombies du mod)', function()
	local goon = makeGoonClass()
	T.assertTrue(installOn(goon), 'installation')
	local sub = setmetatable({}, { __index = goon }) -- classe fille type registerNew(..., "goon")
	local player = makeNPC(goon, 'player')
	local npc = makeNPC(sub, 'zombie_1') -- instance : npc -> sub -> goon (wrappé)
	npc:filterEnemies({}, player, alwaysPass)
	T.assertEqual(npc.singleEnemy, true)
	npc:removeEvaluatedEnemy(player) -- lookup : instance -> sub -> goon (wrappé)
	T.assertEqual(npc.singleEnemy, false, 'le wrap de la classe goon atteint la sous-classe')
	local state = makeState(npc)
	local ok, err = pcall(state.checkVisionEnemies, state)
	T.assertTrue(ok, 'pas de plantage via la sous-classe : ' .. tostring(err))
end)

-- ---- 4. le vecteur goon:remove (goon.lua:5139) -------------------------------
T.test('garde-fou : goon:remove retire son ennemi à tous les NPC, le témoin ne plante plus', function()
	local goon = makeGoonClass()
	T.assertTrue(installOn(goon), 'installation')
	local departed = makeNPC(goon, 'goon_partant')
	local witness = makeNPC(goon, 'goon_temoin')
	witness:filterEnemies({ departed }, nil, alwaysPass) -- son SEUL ennemi : departed
	T.assertEqual(witness.singleEnemy, true)
	-- goon:remove (goon.lua:5139) : chaque NPC restant retire le partant de sa liste
	for _, npc in ipairs({ witness }) do
		npc:removeEvaluatedEnemy(departed)
	end
	T.assertEqual(#witness.enemies, 0)
	T.assertEqual(witness.singleEnemy, false, 'singleEnemy réaligné chez le témoin')
	local state = makeState(witness)
	local ok, err = pcall(state.checkVisionEnemies, state)
	T.assertTrue(ok, 'le témoin ne plante plus : ' .. tostring(err))
end)

-- ---- 5. cohérence multi-ennemis ---------------------------------------------
T.test('garde-fou : retraits multi-ennemis, singleEnemy suit la liste comme filterEnemies', function()
	local goon = makeGoonClass()
	T.assertTrue(installOn(goon), 'installation')
	local a, b, c = makeNPC(goon, 'a'), makeNPC(goon, 'b'), makeNPC(goon, 'c')
	local npc = makeNPC(goon, 'npc')
	npc:filterEnemies({ a, b, c }, nil, alwaysPass) -- 3 ennemis, singleEnemy = false
	T.assertEqual(npc.singleEnemy, false)
	npc:removeEvaluatedEnemy(b) -- reste {a, c}
	T.assertEqual(#npc.enemies, 2)
	T.assertEqual(npc.singleEnemy, false)
	npc:removeEvaluatedEnemy(a) -- reste {c}
	T.assertEqual(#npc.enemies, 1)
	T.assertEqual(npc.singleEnemy, true, 'un seul ennemi restant : chemin rapide valide')
	local state = makeState(npc)
	local ok, err = pcall(state.checkVisionEnemies, state)
	T.assertTrue(ok, 'chemin rapide avec enemies[1] existant : ' .. tostring(err))
	npc:removeEvaluatedEnemy(c) -- liste vide
	T.assertEqual(npc.singleEnemy, false)
	T.assertTrue(pcall(state.checkVisionEnemies, state), 'liste vide : boucle sur zéro ennemi')
end)

T.test('garde-fou : retrait d un ennemi absent, cache inchangé et coherent', function()
	local goon = makeGoonClass()
	T.assertTrue(installOn(goon), 'installation')
	local a, b = makeNPC(goon, 'a'), makeNPC(goon, 'b')
	local npc = makeNPC(goon, 'npc')
	npc:filterEnemies({ a }, nil, alwaysPass) -- {a}, singleEnemy = true
	npc:removeEvaluatedEnemy(b) -- b n est pas dans la liste : removeObject ne fait rien
	T.assertEqual(#npc.enemies, 1)
	T.assertEqual(npc.singleEnemy, true, 'toujours coherent : un ennemi, singleEnemy vrai')
end)

-- ---- 6. robustesse de l installation -----------------------------------------
T.test('installation : idempotente, silencieuse hors jeu, préserve les retours', function()
	-- hors jeu : pas de globale actor
	_G.actor = nil
	T.assertFalse(vision_guard.install(), 'sans actor, installation refusée sans erreur')
	-- actor présent mais classe goon absente
	_G.actor = { registeredByID = {} }
	T.assertFalse(vision_guard.install(), 'sans classe goon, refusée')
	-- classe goon sans la méthode
	_G.actor = { registeredByID = { goon = {} } }
	T.assertFalse(vision_guard.install(), 'sans removeEvaluatedEnemy, refusée')
	-- installation normale puis seconde tentative : refusée, pas de double envelope
	local goon = makeGoonClass()
	T.assertTrue(installOn(goon), 'première installation')
	T.assertFalse(vision_guard.install(), 'seconde installation refusée (idempotent)')
	local player = makeNPC(goon, 'player')
	local npc = makeNPC(goon, 'npc')
	npc:filterEnemies({}, player, alwaysPass)
	npc:removeEvaluatedEnemy(player)
	T.assertEqual(npc.singleEnemy, false, 'une seule envelope, réalignement correct')
	-- les valeurs de retour de l original passent à travers
	local goon2 = makeGoonClass()
	function goon2:removeEvaluatedEnemy(enemy) return 42, 'r' end
	T.assertTrue(installOn(goon2), 'installation sur classe à retours')
	local npc2 = makeNPC(goon2, 'npc2')
	local a, b = npc2:removeEvaluatedEnemy(player)
	T.assertEqual(a, 42, 'premier retour préservé')
	T.assertEqual(b, 'r', 'second retour préservé')
	-- champs absents : les gardes de type ne touchent à rien, pas d erreur
	local goon3 = makeGoonClass()
	T.assertTrue(installOn(goon3), 'installation sur classe nue')
	local nu = makeNPC(goon3, 'nu') -- enemies/singleEnemy jamais initialisés
	local ok, err = pcall(nu.removeEvaluatedEnemy, nu, player)
	T.assertTrue(ok, 'champs absents : pas d erreur : ' .. tostring(err))
end)

T.test('deuxième ennemi annoncé : l allié ne regarde plus seulement le premier', function()
	local goon = makeGoonClass()
	_G.actor = { registeredByID = { goon = goon } }
	T.assertTrue(vision_guard.install())
	local function body(id) return { getID = function() return id end } end
	local ally = setmetatable({}, { __index = goon })
	ally:filterEnemies({ body(1) }, nil, function() return true end)
	T.assertTrue(ally.singleEnemy)
	ally:addEnemy(body(2))
	T.assertEqual(#ally.enemies, 2)
	T.assertFalse(ally.singleEnemy)
	_G.actor = nil
end)

T.test('changer de camp : jamais le grand recalcul pour rien', function()
	local all, base = 0, 0
	_G.actor = { RELATIONSHIP_BITVALUES = { NPC_ENEMY = 4 },
		setRelationshipBitmask = function(npc, camp) base = base + 1 npc.relationshipBitmask = camp end }
	local function make(fields)
		local npc = { setRelationshipBitmask = function(self, camp) all = all + 1 self.relationshipBitmask = camp end }
		for k, v in pairs(fields) do npc[k] = v end
		return npc
	end
	local fresh = make({ relationshipBitmask = 1 })
	vision_guard.makeHostile(fresh)
	T.assertEqual(fresh.relationshipBitmask, 4)
	T.assertEqual(all, 0, 'pas encore sur la carte')
	T.assertEqual(base, 1)
	vision_guard.makeHostile(make({ relationshipBitmask = 4, IN_NPC_LIST = true }))
	T.assertEqual(all, 0, 'déjà de ce camp')
	vision_guard.makeHostile(make({ relationshipBitmask = 1, IN_NPC_LIST = true }))
	T.assertEqual(all, 1, 'déjà sur la carte et d un autre camp : le jeu recalcule tout')
	_G.actor = nil
end)

T.run()
