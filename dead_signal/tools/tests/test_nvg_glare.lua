-- DEAD SIGNAL — éblouissement de la vision nocturne (scripts/lighting.lua, 4c).
-- Le rendu du calcul est vérifié par ds_test_shaders_glsl.py.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local lighting = require('scripts/lighting')

local FORMULA = 'return vec4(max(vec3(0.0), vec3(combined, combined, combined))'
	.. ' * nvgColorMult * nvgColorScalar * strength, sampled.a);'
local function shaderCode(tail)
	return { 'base', 'vec4 performNVG(vec4 sampled, vec2 uv, vec2 pixelCoordinates) {\n'
		.. FORMULA .. '\n}\n' .. tail }
end

local function fixture()
	local f = { compiled = {}, fired = 0, refreshed = 0 }
	local function newShader(code)
		return { code = code, sent = {}, sendIfPresent = function(self, name, value)
			self.sent[name] = value
		end }
	end
	f.render = {
		EVENTS = { SHADERS_COMPILED = 42 }, brightness = 1.2,
		compileableShaders = {
			{ shaderName = 'nightvision', code = shaderCode('A'), onCompile = function(s) s.ready = true end },
			{ shaderName = 'desaturateVignette', code = { 'base', 'autre' } },
			{ shaderName = 'nightvisionHurt', code = shaderCode('B') },
		},
		_compileShader = function(_, code)
			if f.compileError then error(f.compileError) end
			f.compiled[#f.compiled + 1] = code
			return newShader(code)
		end,
	}
	f.shaders = { nightvision = newShader('jeu'), nightvisionHurt = newShader('jeu'), autre = 1 }
	f.player = { caps = {}, on = false }
	function f.player:hasCapability(c) return self.caps[c] == true end
	function f.player:addCapability(c) self.caps[c] = true end
	function f.player:removeCapability(c) self.caps[c] = nil end
	function f.player:getNVGActive() return self.on end
	function f.player:enableNVG() f.shaderAtStart = f.shaders.nightvision self.on = true end
	function f.player:disableNVG() self.on = false end
	f.logs = {}
	f.options = {
		enabled = true, blackout = false, fogOfWar = false, nvg = true,
		nvgGlare = { knee = 0.8, slope = 0.25 },
		deps = {
			game = { playerActor = f.player, worldObject = {} }, render = f.render,
			shaders = f.shaders, getPlayerActor = function() return f.player end,
			playerActor = { CAPABILITIES = { NVG = 'nvg' },
				hurtEffectState = { onRenderChanged = function() f.refreshed = f.refreshed + 1 end } },
			events = { fire = function(_, id) if id == 42 then f.fired = f.fired + 1 end end },
			log = function(msg) f.logs[#f.logs + 1] = msg end,
		},
	}
	return f
end

T.test('formule du jeu remplacee, le reste du code intact', function()
	local source = shaderCode('fin')
	local code = lighting.glareCode(source)
	T.assertEqual(code[1], 'base')
	T.assertTrue(code[2]:find('uniform float dsGlareKnee = 0.0;', 1, true) ~= nil)
	T.assertTrue(code[2]:find('dsGlareKnee', 1, true) < code[2]:find('performNVG', 1, true))
	T.assertTrue(code[2]:find(FORMULA, 1, true) == nil)
	T.assertTrue(code[2]:find('fin', 1, true) ~= nil)
	T.assertTrue(source[2]:find(FORMULA, 1, true) ~= nil, 'la table du jeu n est pas modifiee')
	T.assertEqual(lighting.glareCode({ 'a', 'b' }), nil)
end)

T.test('active : deux shaders recompiles une fois, avant l allumage', function()
	local f = fixture()
	local other = f.render.compileableShaders[2].code
	T.assertTrue(lighting.apply(f.options).ok)
	T.assertEqual(#f.compiled, 2)
	T.assertEqual(f.shaderAtStart, f.shaders.nightvision, 'nouveau shader en place avant enableNVG')
	T.assertTrue(f.shaders.nightvision.ready, 'reglages de compilation du jeu')
	T.assertEqual(f.shaders.nightvision.sent.brightness, 1.2)
	T.assertEqual(f.shaders.nightvision.sent.dsGlareKnee, 0.8)
	T.assertEqual(f.shaders.nightvisionHurt.sent.dsGlareSlope, 0.25)
	T.assertEqual(f.fired, 1) T.assertEqual(f.refreshed, 1)
	T.assertEqual(f.render.compileableShaders[2].code, other)
	-- Le jeu recompile (options graphiques) : le reglage est renvoye.
	f.shaders.nightvision.sent = {}
	lighting.maintain(5)
	T.assertEqual(f.shaders.nightvision.sent.dsGlareKnee, 0.8)
	-- Fin de partie : image du jeu. Nouvelle partie : pas de recompilation.
	lighting.restore()
	T.assertEqual(f.shaders.nightvision.sent.dsGlareKnee, 0)
	T.assertTrue(lighting.apply(f.options).ok)
	T.assertEqual(#f.compiled, 2)
	T.assertEqual(f.shaders.nightvision.sent.dsGlareKnee, 0.8)
	lighting._reset()
end)

T.test('compilation refusee : shaders du jeu gardes, vision nocturne active', function()
	local f = fixture()
	f.compileError = 'boum'
	local old, code = f.shaders.nightvision, f.render.compileableShaders[1].code
	T.assertTrue(lighting.apply(f.options).ok)
	T.assertEqual(f.shaders.nightvision, old)
	T.assertEqual(f.render.compileableShaders[1].code, code)
	T.assertTrue(f.player.on)
	lighting.maintain(5)
	local count = 0
	for _, line in ipairs(f.logs) do
		if tostring(line):find('blouissement', 1, true) then count = count + 1 end
	end
	T.assertEqual(count, 1, 'un seul essai')
	lighting._reset()
end)

T.test('seuil 0 : rien n est touche', function()
	local f = fixture()
	f.options.nvgGlare = { knee = 0 }
	T.assertTrue(lighting.apply(f.options).ok)
	T.assertEqual(#f.compiled, 0)
	lighting._reset()
end)

T.test('mode zombie : compression des lunettes du jeu, sans les allumer', function()
	local f = fixture()
	f.options.nvgGlare = { knee = 0 } -- ne sert qu'à donner les faux objets au module
	lighting.apply(f.options)
	lighting.restore()
	T.assertTrue(lighting.softenGlare({ knee = 0.55, slope = 0.12, peak = 1.2 }))
	T.assertEqual(f.shaders.nightvision.sent.dsGlarePeak, 1.2)
	T.assertEqual(f.shaders.nightvision.sent.dsGlareKnee, 0.55)
	T.assertFalse(f.player.on, 'rien n est allumé')
	lighting.softenGlare(nil)
	T.assertEqual(f.shaders.nightvision.sent.dsGlareKnee, 0)
	lighting._reset()
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
