-- Plantage du 2026-12-26 17-58-40 : « attempt to call method 'handleKeyRelease' (a nil value) »
-- (engine/input_service.lua 262). Le jeu appelle handleKeyPress et handleKeyRelease sur TOUT
-- gestionnaire passé à inputService:addHandler, sans vérifier qu'ils existent. Chaque script
-- des deux mods qui en branche un doit définir les deux.
local passed, failed = 0, 0
for _, dir in ipairs({ '../../files/scripts', '../../../drone/files/scripts' }) do
	local list = io.popen('ls ' .. dir .. '/*.lua')
	for path in list:lines() do
		local file = assert(io.open(path, 'rb'))
		local code = file:read('*a'):gsub('%-%-[^\n]*', '')
		file:close()
		-- Le bootstrap du drone branche les gestionnaires écrits dans son controller.lua.
		local owns = path:find('drone/files/scripts/controller.lua', 1, true)
			or (code:find('inputService:addHandler%(') and not path:find('bootstrap', 1, true))
		if owns then
			for _, method in ipairs({ 'handleKeyPress', 'handleKeyRelease' }) do
				if code:find(method, 1, true) then
					passed = passed + 1
				else
					failed = failed + 1
					print('  ECHEC ' .. path .. ' : ' .. method .. ' absent')
				end
			end
		end
	end
	list:close()
end
if passed == 0 then failed = 1 print('  ECHEC aucun script lu (lancer depuis tools/tests)') end
print(string.format('gestionnaires de touches : %d ok, %d echecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
