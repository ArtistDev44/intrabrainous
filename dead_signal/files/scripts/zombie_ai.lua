-- DEAD SIGNAL — IA zombies : détection de blocage SANS reposition.
--
-- LOGIQUE PURE (testable sans le moteur) : ce module ne connaît ni le jeu
-- ni les acteurs. Le contrôleur lui fournit les positions et recoit des
-- actions à exécuter via des callbacks.
--
-- Règles :
--   - après stuckTimeUnblock sans progression : action 'unblock', répétée
--     toutes les unblockRepeat secondes tant que l'immobilité dure (un seul
--     essai laissait le zombie figé pour toujours s'il échouait). Le contrôleur
--     relance le pathfinding vers le joueur dans la MÊME frame ;
--   - après stuckTimeSignal (15 s) sans progression et si l'ennemi est
--     VISIBLE : action 'stuck_visible', uniquement diagnostique ;
--   - JAMAIS de reposition, de setPos ou de choix d'un point de spawn pour
--     un zombie éveillé. La chasse directe reste la seule destination.
--
-- Limite documentée : la progression est un déplacement euclidien brut entre
-- deux mesures, pas une mesure de rapprochement du joueur. Le proxy de
-- visibilité est calculé par le contrôleur à partir de visibleRadius.
local zombie_ai = {}

zombie_ai.defaultCfg = {
	checkInterval = 1.0,        -- s entre deux mesures de progression
	minProgress = 8,            -- px de déplacement considéré comme progression
	stuckTimeUnblock = 8,       -- s sans progression -> demande unblock
	unblockRepeat = 4,          -- s entre deux demandes pendant le même blocage
	stuckTimeSignal = 15,       -- s sans progression -> signal visible uniquement
	visibleRadius = 700,        -- px : proxy de visibilité utilisé par le contrôleur
}

--- Crée un tracker. cfg fusionne avec defaultCfg.
function zombie_ai.new(cfg)
	local self = {}
	for k, v in pairs(zombie_ai.defaultCfg) do self[k] = v end
	if cfg then for k, v in pairs(cfg) do self[k] = v end end
	self.states = {}   -- id -> {x, y, lastCheck, stuckTime, unblocks, nextUnblock}
	return setmetatable(self, { __index = zombie_ai })
end

--- Enregistre/actualise la position d'un ennemi. Retourne l'action du tick
-- ('unblock' | 'stuck_visible' | nil), jamais une reposition, puis le nombre
-- de déblocages déjà demandés pendant ce blocage.
-- @param id identifiant de l'ennemi
-- @param x, y position courante (px)
-- @param now temps courant (s, monopolistique)
-- @param visible true si l'ennemi est dans le proxy de vision du joueur
function zombie_ai:update(id, x, y, now, visible)
	local st = self.states[id]
	if not st then
		self.states[id] = {
			x = x, y = y, lastCheck = now,
			stuckTime = 0, unblocks = 0, nextUnblock = self.stuckTimeUnblock,
		}
		return nil
	end
	local elapsed = now - st.lastCheck
	if elapsed < self.checkInterval then
		return nil
	end
	-- Mesure de progression depuis le dernier check. Ce n'est pas une mesure
	-- de rapprochement du joueur : le contrôleur ne doit pas en déduire une
	-- téléportation ou une destination alternative.
	local dx, dy = x - st.x, y - st.y
	local moved = math.sqrt(dx * dx + dy * dy)
	st.x, st.y = x, y
	st.lastCheck = now
	if moved >= self.minProgress then
		st.stuckTime = 0
		st.unblocks = 0
		st.nextUnblock = self.stuckTimeUnblock
		return nil
	end
	st.stuckTime = st.stuckTime + elapsed
	if st.stuckTime >= st.nextUnblock then
		st.unblocks = st.unblocks + 1
		st.nextUnblock = st.stuckTime + self.unblockRepeat
		return 'unblock', st.unblocks
	end
	if visible and st.stuckTime >= (self.stuckTimeSignal or math.huge) then
		-- Signal diagnostique répétable : aucune action de déplacement ne suit.
		return 'stuck_visible'
	end
	return nil
end

--- Oublie un ennemi (mort, retiré).
function zombie_ai:forget(id)
	self.states[id] = nil
end

--- Réinitialise tout (redémarrage de run).
function zombie_ai:reset()
	self.states = {}
end

--- Nombre d'ennemis actuellement suivis.
function zombie_ai:count()
	local n = 0
	for _ in pairs(self.states) do n = n + 1 end
	return n
end

return zombie_ai
