-- DRONE — mod autonome : un drone pilotable, gadget de l'inventaire. Ne modifie aucun
-- fichier d'un autre mod ; fonctionne seul et avec Dead Signal (mode zombie).
-- Le chargeur du jeu ne garde rien entre deux require : on le fait ici.
local loadModule, modules = require, {}
require = function(name)
	if modules[name] == nil then modules[name] = loadModule(name) end
	return modules[name]
end

local ok, boot = pcall(require, 'scripts/bootstrap')
if not ok then
	print('[DRONE] ERREUR : ' .. tostring(boot))
	return
end
local started, err = pcall(boot.start)
if not started then print('[DRONE] ERREUR au démarrage : ' .. tostring(err)) end
