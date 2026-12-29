-- DEAD SIGNAL — missions de campagne : aucune indication tant qu'il reste un zombie
-- (scripts/mission_quiet.lua).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local quiet = require('scripts/mission_quiet')

local function element(class)
	local e = { class = class, shown = true }
	function e:disableRendering() self.disabledRendering, self.shown = true, false end
	function e:enableRendering() self.disabledRendering, self.shown = false, true end
	return e
end

local function npc(extra)
	local n = { dead = false, __dsConvertedCategory = 'normal' }
	for k, v in pairs(extra or {}) do n[k] = v end
	function n:isDead() return self.dead end
	return n
end

--- Mission avec `count` zombies, une flèche, un suivi d'objectif et un texte de début.
local function setup(count, mapID)
	quiet.reset()
	local f = { npcs = {}, said = {}, classes = {} }
	f.arrow = element('MovePositionIndicator')
	f.display = element('IngameObjectiveDisplay')
	f.progress = element('IngameObjectiveTaskDisplay')
	f.health = element('HUDHealth')
	f.start = element('FadingTextIndicator')
	f.objective = { objectiveStartIndicator = f.start }
	local owner = { mode = 'global', features = { zombie = true }, currentMapID = mapID or 'iv2_map3',
		currentWorldObj = {}, zombies = {} }
	for i = 1, count do
		local n = npc()
		f.npcs[i] = n
		owner.zombies[i] = { actor = n }
	end
	f.owner = owner
	f.hud = { elements = { f.arrow, f.display, f.progress, f.health } }
	f.deps = {
		game = { hudController = f.hud },
		npcs = function() return f.npcs end,
		objectives = function() return { f.objective } end,
		message = function(key) f.said[#f.said + 1] = key end,
		classTable = function(name)
			f.classes[name] = f.classes[name] or { setObjective = function() end, setTask = function() end }
			return f.classes[name]
		end,
	}
	function f.step(dt) quiet.update(owner, dt or 0.1, f.deps) end
	function f.hidden()
		return not (f.arrow.shown or f.display.shown or f.progress.shown)
	end
	function f.kill(n)
		for _, z in ipairs(f.npcs) do
			if n > 0 and not z.dead then z.dead, n = true, n - 1 end
		end
	end
	return f
end

T.test("indications masquées tant qu'il reste un zombie, le reste du HUD intact", function()
	local f = setup(8)
	f.step()
	T.assertTrue(f.hidden())
	T.assertFalse(f.start.shown, 'texte de début')
	T.assertTrue(f.health.shown)
	f.kill(7); f.step()
	T.assertTrue(f.hidden())
end)

T.test("tous morts : les flèches reviennent, le texte de début périmé non", function()
	local f = setup(3)
	f.step()
	f.kill(3); f.step()
	T.assertTrue(f.arrow.shown and f.display.shown and f.progress.shown)
	T.assertFalse(f.start.shown)
end)

T.test("un corps à terre vivant ou qui va se relever compte encore", function()
	local f = setup(1)
	f.npcs[1].unconscious = true
	f.step()
	T.assertTrue(f.hidden())
	-- retiré de la liste par les morts qui se relèvent
	f.owner.rising = { bodies = { { npc = f.npcs[1] } } }
	f.owner.zombies = {}
	f.step()
	T.assertTrue(f.hidden())
end)

T.test("un ds_extra non suivi compte ; un zombie disparu du monde ne compte pas", function()
	local f = setup(0)
	f.npcs[1] = npc({ id = 'ds_extra_1', __dsConvertedCategory = false })
	f.step()
	T.assertTrue(f.hidden())
	local g = setup(1)
	g.step()
	g.npcs[1] = nil -- encore dans controller.zombies, plus dans le monde
	g.step()
	T.assertTrue(g.arrow.shown)
end)

T.test("zombie inaccessible : la sortie finit par revenir", function()
	local f = setup(2)
	f.step()
	f.step(quiet.STALL_FEW - 1)
	T.assertTrue(f.hidden())
	f.step(2)
	T.assertTrue(f.arrow.shown)
	f.step()
	T.assertTrue(f.arrow.shown, 'ne se recache pas')
	f.kill(1); f.step()
	T.assertTrue(f.hidden(), 'une mort : le combat a repris, on les masque à nouveau')
end)

T.test("chaque mort relance l'attente ; horde nombreuse : attente plus longue", function()
	local f = setup(9)
	f.step()
	f.step(quiet.STALL_FEW + 1)
	T.assertTrue(f.hidden())
	f.kill(1); f.step()
	f.step(quiet.STALL - 2)
	T.assertTrue(f.hidden())
	f.step(3)
	T.assertTrue(f.arrow.shown)
end)

T.test("deux messages, sans chiffre, une fois chacun", function()
	local f = setup(7)
	f.step()
	T.assertEqual(#f.said, 0)
	f.kill(2); f.step(); f.step()
	T.assertEqual(#f.said, 1)
	T.assertEqual(f.said[1], 'few')
	f.kill(5); f.step(); f.step()
	T.assertEqual(#f.said, 2)
	T.assertEqual(f.said[2], 'clear')
end)

T.test("pendant une cinématique : rien n'est dit ni remontré", function()
	local f = setup(1)
	f.step()
	f.deps.game.hudHidden = true
	f.kill(1); f.step()
	T.assertEqual(#f.said, 1, 'seulement celui dit avant')
	T.assertFalse(f.arrow.shown)
	T.assertFalse(f.arrow.disabledRendering, 'le jeu la remontrera')
	f.deps.game.hudHidden = false
	f.step()
	T.assertEqual(f.said[2], 'clear')
end)

T.test("sauvegarde sans zombie vivant : ni masquage ni message", function()
	local f = setup(0)
	f.step()
	T.assertTrue(f.arrow.shown)
	T.assertEqual(#f.said, 0)
end)

T.test("menu pause : la liste des objectifs, créée plus tard, est masquée aussi", function()
	local f = setup(2)
	f.step()
	local shown = element('IngameObjectiveDisplay')
	f.classes.IngameObjectiveDisplay.setObjective(shown, f.objective)
	T.assertFalse(shown.shown)
	quiet.reset()
	local after = element('IngameObjectiveDisplay')
	f.classes.IngameObjectiveDisplay.setObjective(after, f.objective)
	T.assertTrue(after.shown)
end)

T.test("ailleurs, en Fuite ou en vagues : rien ne change", function()
	for _, change in ipairs({
		function(o) o.currentMapID = 'antidote' end,
		function(o) o.currentMapID = 'iv2_hideout' end,
		function(o) o.features = {} end,
		function(o) o.escape = {} end,
		function(o) o.director = {} end,
		function(o) o.mode = nil end,
	}) do
		local f = setup(3)
		change(f.owner)
		f.step()
		T.assertTrue(f.arrow.shown and f.start.shown)
		T.assertEqual(#f.said, 0)
	end
end)

T.test("Fuite activée en cours de route : les éléments sont rendus au jeu", function()
	local f = setup(3)
	f.step()
	f.owner.escape = {}
	f.step()
	T.assertTrue(f.arrow.shown and f.display.shown)
end)

T.run()
