-- DEAD SIGNAL — garde-fou de vision : le cache d'ennemis du jeu reste coherent.
--
-- Crash vu en jeu (carte iv1_6, 1.4.12HF3) :
--   « 70663:1390: attempt to index local 'obj' (a nil value) » dans _checkVisionEnemy,
--   appele par checkVisionEnemies (70663:1340) depuis update (70663:625).
-- Disassembly du bytecode (game/actors/states/idle.lua = fichier 70663,
-- game/actors/goon.lua = 239953) :
--   - goon.getEnemies (goon.lua:6562) renvoie (self.enemies, self.singleEnemy) ;
--   - singleEnemy n'est recalcule que par filterEnemies (goon.lua:6560) ;
--   - goon.removeEvaluatedEnemy (goon.lua:6525) retire l'ennemi de self.enemies
--     (table.removeObject) SANS recalculer singleEnemy ;
--   - idle.checkVisionEnemies (idle.lua:1330) fait, quand singleEnemy est vrai :
--         local first = enemies[1]                      -- nil si la liste est vide
--         local d = self:_checkVisionEnemy(first)       -- idle.lua:1340
--     sans garde-fou, et _checkVisionEnemy (idle.lua:1389) indexe obj des la
--     ligne 1390 (obj:isDead()) : plante si obj est nil.
--
-- Donc tout NPC dont le SEUL ennemi est retire (liste vide, singleEnemy reste
-- vrai) plante a sa prochaine verification de vision. Le retrait arrive par
-- goon:remove (goon.lua:5139 : chaque NPC retire celui qui sort de la map), par
-- les appels directs du mod (elders.lua, blind) ou par tout autre mod charge.
--
-- Ce garde-fou enveloppe removeEvaluatedEnemy sur la classe goon — les classes
-- du mod (zombie_types.register), pietons et followers en heritent par la chaine
-- mtindex (actor.lua:200, setmetatable(classe, base.mtindex), __index vivant) —
-- pour realigner singleEnemy apres chaque retrait, avec le meme calcul que
-- filterEnemies. Sans effet sur le gameplay : la valeur ecrite est celle que
-- filterEnemies ecrirait, et les deux chemins de checkVisionEnemies (acces
-- direct a enemies[1] ou boucle) examinent les memes ennemis quand le cache est
-- coherent. Installe des le chargement (bootstrap) et re-tente a
-- zombie_types.register ; idempotent, silencieux hors jeu.
local vision_guard = {}

function vision_guard.install()
	local goon = actor and actor.registeredByID and actor.registeredByID.goon
	if not goon or rawget(goon, '__dsVisionGuard') or type(goon.removeEvaluatedEnemy) ~= 'function' then
		return false
	end
	goon.__dsVisionGuard = true
	local original = goon.removeEvaluatedEnemy
	goon.removeEvaluatedEnemy = function(self, enemy, ...)
		local a, b = original(self, enemy, ...)
		-- Meme calcul que filterEnemies (goon.lua:6560) : singleEnemy = (#enemies == 1).
		-- Gardes de type : hors jeu ou classe partielle, on ne touche a rien.
		if type(self.enemies) == 'table' and type(self.singleEnemy) == 'boolean' then
			self.singleEnemy = #self.enemies == 1
		end
		return a, b
	end
	return true
end

return vision_guard
