-- DEAD SIGNAL — garde-fou finishLoad/saveData (crashlog 2026-12-27 14-18-54).
--
-- Cause racine (preuves : _reference/api_dump) :
--   - game/world/world.lua, reset (proto line 1415, instructions 384-393, ligne
--     source 1640) : au redémarrage après la mort, le jeu appelle finishLoad()
--     sur CHAQUE objet de world.objects.
--   - game/objects/blood_droplet.lua:107-108 : finishLoad fait
--     self.loadActor(self, self.saveData) PUIS self.saveData = nil, sans tester
--     saveData ; loadActor (:67-68) indexe data.ply dès sa première ligne.
--   - game/objects/objects.lua, create (proto line 173) : objects.create ne
--     fait que setmetatable + init — il ne passe JAMAIS par load(), qui est le
--     seul endroit où saveData est posé (blood_droplet.lua:75/95).
--   - game/entity.lua:2412 : le finishLoad par défaut est un no-op ; seuls les
--     overrides sont dangereux, et blood_droplet est la SEULE classe du jeu dont
--     finishLoad utilise saveData+loadActor (grep sur tous les dumps).
-- Donc tout blood_droplet créé en cours de partie plante au reset suivant.
-- Le mod en crée via blood_splatter, qui HÉRITE de ce finishLoad (blood_splatter
-- ne le redéfinit pas) : scripts/feast.lua:208 et scripts/sewer_carnage.lua:89.
-- (Le jeu vanilla en crée aussi en portant un corps : player_carrying_body.)
--
-- Correctif : envelopper finishLoad de la classe blood_droplet — la chaîne de
-- classes (objects.registerNew : setmetatable(classe, baseClass.mtindex)) fait
-- résoudre blood_splatter.finishLoad jusqu'à cette table — pour sauter l'appel
-- quand saveData est nil. Ce cas plantait de toute façon dans loadActor ; le
-- sauter ne change rien d'autre (loadActor ne fait que poser le propriétaire de
-- la goutte, cosmétique). Le cas normal (saveData présent) est inchangé.
--
-- files/main.lua contient déjà une enveloppe équivalente en ligne ; ce module
-- la rend testable hors jeu et la ré-installe si main.lua venait à l'enlever.
-- Double enveloppe sans danger : les deux testent saveData == nil.
local finishload_guard = {}

--- Installe le garde-fou. `objectsAPI` est la table globale `objects` du jeu
--- (injectée explicitement dans les tests hors jeu). Rend true si le garde-fou
--- est en place (déjà installé compris), false sinon.
function finishload_guard.install(objectsAPI, printFn)
	if objectsAPI == nil then objectsAPI = objects end -- globale MODENV
	if printFn == nil then printFn = print end
	if not objectsAPI or type(objectsAPI.registeredByID) ~= 'table' then
		if printFn then printFn('[DS] finishload_guard : objects.registeredByID absent, garde-fou NON installé') end
		return false
	end
	local class = objectsAPI.registeredByID['blood_droplet']
	if type(class) ~= 'table' then
		if printFn then printFn('[DS] finishload_guard : classe blood_droplet absente, garde-fou NON installé') end
		return false
	end
	if class.__dsFinishLoadGuarded then return true end -- déjà en place
	local finish = rawget(class, 'finishLoad')
	if type(finish) ~= 'function' then
		if printFn then printFn('[DS] finishload_guard : blood_droplet.finishLoad absent, garde-fou NON installé') end
		return false
	end
	class.finishLoad = function(self, ...)
		-- saveData nil : loadActor(self, nil) planterait (blood_droplet.lua:68).
		if self.saveData == nil then return end
		return finish(self, ...)
	end
	class.__dsFinishLoadGuarded = true
	if printFn then printFn('[DS] finishload_guard : finishLoad de blood_droplet protégé (saveData nil ignoré)') end
	return true
end

return finishload_guard
