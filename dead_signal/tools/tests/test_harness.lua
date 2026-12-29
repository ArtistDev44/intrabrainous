-- DEAD SIGNAL — harnais de tests unitaires minimal (LuaJIT 2.1, sans dépendance)
-- Usage : local T = require('test_harness') ... T.run()
local T = {}

T.tests = {}
T.failures = {}
T.count = 0
T.failCount = 0

function T.test(name, fn)
	T.tests[#T.tests + 1] = { name = name, fn = fn }
end

--- Une animation dont l'image change au prochain dessin : le jeu choisit la sienne (pickFrame)
-- juste avant de dessiner, et écrase alors ce qu'un module a posé (voir test_real_poses.lua).
function T.advancing(anim)
	anim.pending = true
	function anim:pickFrame()
		if self.pending then self.pending, self.curFrame = false, 'jeu' end
	end
	return anim
end

function T.fail(msg)
	error(msg, 2)
end

function T.assertTrue(cond, msg)
	if not cond then T.fail(msg or 'assertTrue a echoue') end
end

function T.assertFalse(cond, msg)
	if cond then T.fail(msg or 'assertFalse a echoue') end
end

function T.assertEqual(actual, expected, msg)
	if actual ~= expected then
		T.fail((msg or 'assertEqual') .. ' : attendu ' .. tostring(expected)
			.. ', obtenu ' .. tostring(actual))
	end
end

function T.assertNear(actual, expected, eps, msg)
	eps = eps or 1e-9
	if math.abs(actual - expected) > eps then
		T.fail((msg or 'assertNear') .. ' : attendu ~' .. tostring(expected)
			.. ', obtenu ' .. tostring(actual))
	end
end

function T.assertTableEqual(a, b, msg)
	if type(a) ~= 'table' or type(b) ~= 'table' then
		T.fail((msg or 'assertTableEqual') .. ' : types differents')
	end
	if #a ~= #b then
		T.fail((msg or 'assertTableEqual') .. ' : longueurs ' .. #a .. ' vs ' .. #b)
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			T.fail((msg or 'assertTableEqual') .. ' : index ' .. i .. ' : '
				.. tostring(a[i]) .. ' vs ' .. tostring(b[i]))
		end
	end
end

--- Exécute tous les tests enregistrés. Retourne true si tout passe.
function T.run()
	local pass = 0
	for _, t in ipairs(T.tests) do
		T.count = T.count + 1
		local ok, err = pcall(t.fn)
		if ok then
			pass = pass + 1
			io.write('PASS  ', t.name, '\n')
		else
			T.failCount = T.failCount + 1
			T.failures[#T.failures + 1] = { name = t.name, err = err }
			io.write('FAIL  ', t.name, ' : ', tostring(err), '\n')
		end
	end
	io.write(string.format('\n%d tests, %d réussis, %d échoués\n',
		T.count, pass, T.failCount))
	if T.failCount > 0 then os.exit(1) end
	return true
end

--- RNG déterministe (LCG) pour les tests — même graine => même séquence.
function T.makeRng(seed)
	local state = seed % 2147483647
	if state <= 0 then state = state + 2147483646 end
	return function()
		state = (state * 16807) % 2147483647
		return (state - 1) / 2147483646
	end
end

return T
