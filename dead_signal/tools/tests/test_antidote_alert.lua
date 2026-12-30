-- ANTIDOTE : les infectés restent à leur poste (vue, proximité, bruit, propagation, plafond).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }
_G._T = function(_, fallback) return fallback end
local controller = require('scripts/controller')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local alert = require('scripts/antidote_alert')
local cfg = config.antidoteAlert
local S = cfg.easy

local player, wall, hidden
horde_ai.glueClearLine = function(_, _, _, x) return not wall and not (hidden and x == player.x) end

local function reset(mapID)
	player = { x = 0, y = 0 }
	function player:getCenter() return self.x, self.y end
	function player:getMaxHealth() return 100 end
	_G.getPlayerActor = function() return player end
	controller.zombies, controller.horde, controller.hordeSeq = {}, nil, 0
	controller.hordeSlowApplied, controller.gameTime, controller.alert = 1, 0, nil
	controller.currentMapID = mapID or 'antidote'
	controller.director, controller.screamer = nil, nil
	controller.mode = 'global'
	wall, hidden = false, false
end

--- angle : regard, en radians ; par défaut dos au joueur placé à l'origine.
local function add(x, y, angle)
	local npc = { x = x, y = y, health = 75, angle = angle or 0, states = {} }
	function npc:getCenter() return self.x, self.y end
	function npc:getViewAngleRad() return self.angle end
	function npc:setPathUseDelay(v) self.held = v end
	function npc:getStateObject(id)
		if not self.states[id] then
			local state = { id = id }
			function state:goToAlert() return npc:setState(npc:getStateObject('goon_alert')) end
			self.states[id] = state
		end
		return self.states[id]
	end
	function npc:setState(state) self.state = state return true end
	function npc:getState() return self.state end
	function npc:isDead() return false end
	function npc:onHearSound() self.heard = (self.heard or 0) + 1 end
	npc.state = npc:getStateObject('goon_idle')
	local z = { actor = npc, category = 'normal', wave = 0, converted = true }
	controller.zombies[#controller.zombies + 1] = z
	controller:registerHordeZombie(npc, 'normal', x, y, true)
	controller:attendZombie(z)
	return z, npc
end

local function play(seconds)
	for _ = 1, math.floor(seconds / 0.1 + 0.5) do
		controller.gameTime = controller.gameTime + 0.1
		alert.update(controller, 0.1, player.x, player.y)
	end
end

local function chasing()
	local n = 0
	for _, z in ipairs(controller.zombies) do
		if not controller:isDormantZombie(z) then n = n + 1 end
	end
	return n
end

local BACK = math.pi -- à droite de l'origine, regard vers elle

T.test('à son poste : dos tourné hors de portée, il ne bouge pas', function()
	reset()
	add(S.near + 60, 0)
	play(5)
	T.assertEqual(chasing(), 0)
end)

T.test('vue franche dans le cône : il part après un court délai, jamais à travers un mur', function()
	reset()
	local z = add(S.sight - 20, 0, BACK)
	wall = true
	play(3); T.assertTrue(z.senses)
	wall = false
	play(S.sightDelay + 0.4); T.assertFalse(controller:isDormantZombie(z))
end)

T.test('passage tout près : il se retourne et part ; discret, on a le temps de l\'abattre', function()
	reset()
	local z = add(S.quiet - 8, 0)
	play(cfg.quietDelay - 0.3); T.assertTrue(z.senses)
	play(1); T.assertFalse(controller:isDormantZombie(z))
	reset()
	z = add(S.quiet + 20, 0)
	play(4); T.assertTrue(z.senses, 'à pas lents, hors de la portée discrète')
end)

T.test('plafond : les autres restent sur place ; blessure et contact passent', function()
	reset()
	for i = 1, 12 do add(150, i * 4, BACK) end
	play(2)
	T.assertEqual(chasing(), S.chasers)
	local waiting
	for _, z in ipairs(controller.zombies) do if z.senses then waiting = z break end end
	T.assertEqual(waiting.actor.held, 0.5)
	T.assertEqual(controller:onDetected(waiting, 'contact'), true)
	T.assertEqual(chasing(), S.chasers + 1)
end)

T.test('propagation : au plus spread voisins de la pièce, sans seconde vague', function()
	reset()
	local first = add(1000, 0)
	for i = 1, 5 do add(1000 + i * 30, 0) end
	controller:wakeZombie(first, player, 'blessure')
	play(3)
	T.assertEqual(chasing(), 1 + S.spread)
end)

T.test('propagation : rien à travers un mur, ni si le premier est abattu aussitôt', function()
	reset()
	local first = add(1000, 0)
	add(1030, 0)
	wall = true
	controller:wakeZombie(first, player, 'blessure')
	play(2); T.assertEqual(chasing(), 1)
	reset()
	first = add(1000, 0)
	local other = add(1030, 0)
	controller:wakeZombie(first, player, 'blessure')
	table.remove(controller.zombies, 1)
	play(2); T.assertTrue(other.senses)
end)

local function curious(npc) return controller:findZombieEntry(npc).probe and 1 or 0 end

T.test('bruit : portée courte, moitié derrière un mur, quelques curieux seulement', function()
	reset()
	local _, far = add(S.gunshot + 20, 0)
	far:onHearSound(0, 0, 3000, 2, player)
	T.assertEqual(curious(far), 0)
	local _, behind = add(S.gunshot - 20, 0)
	wall = true
	behind:onHearSound(0, 0, 3000, 2, player)
	T.assertEqual(curious(behind), 0)
	wall = false
	local heard = 0
	for i = 1, 10 do
		local _, npc = add(100 + i, 0)
		npc:onHearSound(0, 0, 3000, 2, player)
		-- le joueur est devant eux : ils l'attaquent au lieu d'aller voir d'où vient le coup
		T.assertEqual(curious(npc), 0)
		if not controller:findZombieEntry(npc).senses then heard = heard + 1 end
	end
	T.assertEqual(heard, S.investigators)
	controller.gameTime = controller.gameTime + cfg.investigateTime + 1
	hidden = true -- le bruit passe, le joueur reste caché
	behind:onHearSound(20, 0, 3000, 2, player)
	T.assertEqual(curious(behind), 1)
	T.assertEqual(behind.heard, nil, 'le jeu ne reçoit rien : ni délai ni soupçon')
end)

T.test('difficulté et cartes : réglages propres, rien hors d\'ANTIDOTE', function()
	T.assertTrue(cfg.easy_real.chasers < cfg.easy.chasers and cfg.easy.chasers < cfg.normal.chasers)
	_G.game = { difficulty = { id = 'normal' } }
	reset()
	T.assertEqual(alert.settings(controller).chasers, cfg.normal.chasers)
	_G.game = nil
	reset('quarantine')
	local z = add(30, 0, BACK)
	play(3)
	T.assertTrue(z.senses)
	T.assertEqual(alert.hears(controller, z.actor, 5000, 0, player, 2), true)
	T.assertEqual(alert.loseTimeout(controller), config.horde.loseTimeout)
end)

T.test('hordes en réserve : une part seulement sort, toujours la même', function()
	reset()
	local out = 0
	for i = 368, 441 do
		if alert.releases(controller, 'goon_u_' .. i) then out = out + 1 end
	end
	T.assertTrue(math.abs(out / 74 - S.reserveShare) < 0.05, 'sortis : ' .. out)
end)

T.test('nouvelle partie : alertes en attente et curieux oubliés', function()
	reset()
	local first = add(1000, 0)
	add(1030, 0)
	controller:wakeZombie(first, player, 'blessure')
	controller.horde = nil
	controller:ensureHorde()
	play(2)
	T.assertEqual(chasing(), 1)
end)

T.test('ennemis toujours en alerte : plus de délai ni de discrétion, chacun à son poste', function()
	reset()
	_G.game = { difficulty = { id = 'easy' },
		playthrough = { hasDifficultyMutator = function(_, id) return id == 'alwaysalert' end } }
	local near = add(S.near - 8, 0)
	add(S.near + 60, 0)
	play(0.2)
	T.assertFalse(controller:isDormantZombie(near))
	T.assertEqual(chasing(), 2, 'le voisin suit sans attendre')
	_G.game = nil
end)

T.test('aucun délai : vu, tout près en courant ou voisin, il part au premier passage', function()
	for _, s in ipairs({ cfg.easy_real, cfg.easy, cfg.normal, cfg['true'], cfg.throwback }) do
		T.assertEqual(s.nearDelay, 0)
		T.assertEqual(s.sightDelay, 0)
	end
	T.assertEqual(cfg.spreadDelay, 0)
	reset()
	local z = add(S.sight - 20, 0, BACK)
	play(0.1)
	T.assertFalse(controller:isDormantZombie(z))
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
