-- L'explosion du drone et les invites de touches face au vrai code du jeu (bytecode de
-- _reference) : effect, grenade_base, frag_grenade et hud_key_prompt chargés tels quels,
-- le reste du moteur ne fait que noter les appels. Sauté si le jeu extrait n'est pas là.
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
local ROOT = DRONE_FILES .. '/../../_reference/game_extracted/'
if not io.open(ROOT .. 'game/objects/frag_grenade.lua', 'rb') then
	print('vrai code : jeu extrait absent, test saute')
	os.exit(0)
end

local passed, failed = 0, 0
local realPrint = print
local function check(cond, label)
	if cond then passed = passed + 1 else failed = failed + 1 realPrint('  ECHEC ' .. label) end
end

local mt = {}
local function stub() return setmetatable({}, mt) end
mt.__index = function(t, k)
	if type(k) == 'number' then return nil end
	local v = stub() rawset(t, k, v) return v
end
mt.__call = function() return stub() end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__mod', '__pow', '__unm' }) do
	mt[op] = function() return 0 end
end
mt.__concat = function() return '' end
mt.__lt = function() return false end
mt.__le = function() return false end
setmetatable(_G, { __index = function(_, k) local v = stub() rawset(_G, k, v) return v end })
print = function() end
table.categorize = function() end

local classes = {}
objects = {
	registerNew = function(data, base)
		data.mtindex = { __index = data }
		if base then data.baseClass = classes[base] setmetatable(data, classes[base] and classes[base].mtindex) end
		classes[data.class] = data
	end,
	getClassData = function(name) return classes[name] end,
	registerPrefab = function() end,
}
for _, name in ipairs({ 'generic_object', 'throwable_object' }) do
	local c = stub() c.class = name c.mtindex = { __index = c } classes[name] = c
end

local seen = {}
local function note(name, ...) seen[#seen + 1] = { name, ... } end
local function calls(name) local list = {} for _, c in ipairs(seen) do if c[1] == name then list[#list + 1] = c end end return list end

local wave = { new = function(_, x, y, size) note('wave', x, y, size)
	return { start = function() note('start') end } end }
local white = setmetatable({}, mt)
color = setmetatable({}, { __call = function() return white end, __index = function() return white end })
_T = function(_, default) return default end
require = function(name)
	if name == 'game/visual/blast_wave' then return wave end
	if name == 'scripts/boom' then return dofile(DRONE_FILES .. '/scripts/boom.lua') end
	return stub()
end
local prompt
gui = stub()
gui.register = function(name, data) if name == 'HUDKeyPrompt' then prompt = data end end
for _, f in ipairs({ 'objects/effect', 'objects/grenade_base', 'objects/flashbang_thrown', 'objects/frag_grenade', 'gui/hud/hud_key_prompt' }) do
	local ok, err = pcall(dofile, ROOT .. 'game/' .. f .. '.lua')
	-- Seule la fin du fichier (catalogue des objets) demande davantage de moteur.
	if not ok and not tostring(err):match('categorize') then realPrint('  ' .. f .. ' : ' .. tostring(err)) end
end

-- Explosion ------------------------------------------------------------------
local frag = classes.frag_grenade
check(frag and frag.createExplosionEffect and frag.getBlastSound, 'classe de la grenade chargee')
local effect = classes.effect
check(effect and effect.registeredByID.grenade_explosion and effect.registeredByID.explosion_smoke,
	'effets enregistres par le jeu')

local inside = false
envController = { getPosUnderRoof = function() return inside end }
sound = { playWorld = function(_, name, obj, x, y) note('sound', name, obj, x, y) end }
game = {
	createEffect = function(name, x, y)
		assert(effect.registeredByID[name], 'effet inconnu ' .. name)
		note('effect', name, x, y)
	end,
	createFlash = function(_, _, _, x, y) note('flash', x, y) end,
	createScorchMark = function(x, y, list)
		assert(type(list) == 'table' and type(list[#list]) == 'string', 'liste de traces')
		note('scorch', x, y)
	end,
}

local boom = require('scripts/boom')
local shown, heard = boom.play(100, 60)
check(shown and heard, 'explosion du jeu montree et entendue')
check(#calls('effect') == 2 and calls('effect')[1][3] == 100 and calls('effect')[1][4] == 60, 'feu et fumee')
check(#calls('flash') == 1 and #calls('wave') == 3 and #calls('start') == 3, 'eclair et ondes de choc')
check(calls('sound')[1] and calls('sound')[1][2] == 'frag_explode' and calls('sound')[1][4] == 100, 'son dehors')
check(#calls('scorch') == 1, 'trace au sol')
inside, seen = true, {}
boom.play(1, 2)
check(calls('sound')[1] and calls('sound')[1][2] == 'frag_explode_indoor', 'son sous un toit')
classes.frag_grenade = nil
check(boom.play(1, 2) == false, 'sans la classe : repli, sans erreur')
objects = false
check(boom.play(1, 2) == false, 'sans le module : repli, sans erreur')

-- Invite de touche ------------------------------------------------------------
check(prompt and prompt.setBinding and prompt.setCommand and prompt.setText and prompt.setCurText
	and prompt.setCenterObject, 'methodes de l invite presentes')
if prompt then
	local keyboard, bound, shownText = true
	inputService = { isKeyboard = function() return keyboard end }
	local e = setmetatable({ _setBinding = function(_, k) bound = string.upper(k) end,
		setCurText = function(_, t) shownText = t end }, { __index = prompt })
	e:setBinding('n', 'a')
	check(bound == 'N', 'clavier : la touche')
	e:setText('Recuperer')
	check(shownText == 'Recuperer' and e.keyText == 'Recuperer', 'texte garde au changement de peripherique')
	keyboard = false
	e:setBinding('n', 'a')
	check(bound == 'A', 'manette : le bouton')
	e:setText('Recuperer')
	check(shownText == 'Recuperer', 'manette : meme texte')
end

realPrint(string.format('vrai code : %d ok, %d echecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
