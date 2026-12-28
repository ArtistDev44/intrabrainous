-- DEAD SIGNAL — refuse les couleurs 0-255 là où le jeu attend du 0-1.
--
-- Le jeu tourne sous LÖVE 11 : engine/extralove.lua ne ramène en 0-255 QUE
-- love.graphics.setColor. ImageData:setPixel, SpriteBatch:setColor, les sommets des
-- maillages, clear() et setColors() lisent du 0-1 et écrêtent : tout ce qui dépasse 1
-- sort à pleine intensité (blanc, opaque), sans la moindre erreur.
--
-- Une valeur déjà en 0-1 portée par une variable se signale par « -- 0-1 » sur la ligne.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local SCRIPTS = '../../files/scripts/'

--- Arguments de premier niveau à partir de la parenthèse ou accolade ouverte en `open`.
local function arguments(source, open)
	local depth, i, last, out = 1, open + 1, open + 1, {}
	while i <= #source do
		local c = source:sub(i, i)
		if c == '(' or c == '{' or c == '[' then depth = depth + 1
		elseif c == ')' or c == '}' or c == ']' then depth = depth - 1
		elseif c == ',' and depth == 1 then out[#out + 1] = source:sub(last, i - 1) last = i + 1 end
		if depth == 0 then break end
		i = i + 1
	end
	local tail = source:sub(last, i - 1)
	if tail:match('%S') then out[#out + 1] = tail end
	for k, v in ipairs(out) do out[k] = v:match('^%s*(.-)%s*$') end
	return out, i
end

local function tooBig(text) local n = tonumber(text) return n ~= nil and n > 1 end
local function unit(text)
	local n = tonumber(text)
	if n then return n <= 1 end
	return text:find('/%s*255') ~= nil
end

--- @return liste de « ligne: raison »
local function check(raw)
	local lines = {}
	for line in (raw .. '\n'):gmatch('([^\n]*)\n') do lines[#lines + 1] = line end
	local code = {}
	for k, line in ipairs(lines) do code[k] = line:gsub('%-%-.*$', '') end
	local source = table.concat(code, '\n')
	local found = {}
	local function lineAt(pos) return select(2, source:sub(1, pos):gsub('\n', '')) + 1 end
	local function report(pos, reason) found[#found + 1] = lineAt(pos) .. ': ' .. reason end
	local function marked(pos) return lines[lineAt(pos)]:find('%-%-.*0%-1') ~= nil end
	local function calls(pattern, visit)
		for pos, open in source:gmatch('()' .. pattern .. '()%(') do
			-- « function x:setPixel(...) » est une définition, pas un appel
			if not source:sub(math.max(1, pos - 60), pos - 1):match('function%s+[%w_.]*$') then
				visit(pos, (arguments(source, open)))
			end
		end
	end

	-- ImageData:setPixel(x, y, r, g, b, a)
	calls(':setPixel%s*', function(pos, args)
		for i = 3, #args do
			if not unit(args[i]) and not marked(pos) then report(pos, 'setPixel lit 0-1 : ' .. args[i]) return end
		end
	end)
	-- objet:setColor : SpriteBatch et consorts (love.graphics.setColor s'écrit avec un point)
	calls(':setColor%s*', function(pos, args)
		if #args == 0 then report(pos, 'setColor() sans argument coupe les couleurs de tout le lot') return end
		for i = 1, #args do
			if not unit(args[i]) and not marked(pos) then report(pos, 'objet:setColor lit 0-1 : ' .. args[i]) return end
		end
	end)
	for _, name in ipairs({ '%.clear%s*', ':clear%s*', 'setBackgroundColor%s*', 'setColors%s*' }) do
		calls(name, function(pos, args)
			-- setBackgroundColor d'un élément du menu du jeu reçoit un color() du jeu
			if name:find('setBackground') and source:sub(pos - 1, pos - 1) == ':' then return end
			for i = 1, #args do
				if tooBig(args[i]) then report(pos, 'couleur 0-1 attendue : ' .. args[i]) return end
			end
		end)
	end
	-- sommets { x, y, u, v, r, g, b, a }
	if source:find('newMesh', 1, true) then
		for open in source:gmatch('(){') do
			local fields = arguments(source, open)
			if #fields == 8 then
				for i = 5, 8 do
					if tooBig(fields[i]) then report(open, 'sommet de maillage en 0-1 : ' .. fields[i]) break end
				end
			end
		end
	end
	-- getColor rend du 0-1 : le relire avec setColor (0-255) noircit tout
	local read = source:find('getColor%(%)')
	if read and not source:find('setColorRaw', 1, true) then report(read, 'getColor sans setColorRaw') end
	return found
end

T.test('le contrôle voit bien chaque forme de 0-255', function()
	for _, bad in ipairs({
		'data:setPixel(0, 0, 255, 255, 255, 255)',
		'data:setPixel(x, y, c[1], c[2], c[3], alpha)',
		'batch:setColor(255, 255, 255, 255 * alpha)',
		'batch:setColor()',
		'g.clear(0, 0, 0, 255)',
		'local v = { 0, 0, 0, 0, 255, 140, 50, 120 } g.newMesh(v)',
		'local r, gr, b, a = g.getColor() g.setColor(r, gr, b, a)',
	}) do
		T.assertEqual(#check(bad), 1, bad)
	end
	for _, good in ipairs({
		'data:setPixel(x, y, c[1] / 255, c[2] / 255, c[3] / 255, 1)',
		'data:setPixel(x, y, r, gr, b, a) -- 0-1',
		'batch:setColor(1, 1, 1, 0.3)',
		'g.setColor(255, 255, 255, 255)',
	}) do
		T.assertEqual(#check(good), 0, good)
	end
end)

T.test('aucun script du mod n écrit de couleur 0-255 hors de love.graphics.setColor', function()
	local files = {}
	local list = assert(io.popen('ls ' .. SCRIPTS .. '*.lua ../../files/main.lua'))
	for path in list:lines() do files[#files + 1] = path end
	list:close()
	T.assertTrue(#files > 100, 'scripts introuvables')
	local all = {}
	for _, path in ipairs(files) do
		local f = assert(io.open(path, 'rb'))
		local source = f:read('*a')
		f:close()
		for _, hit in ipairs(check(source)) do all[#all + 1] = path:match('[^/]+$') .. ':' .. hit end
	end
	T.assertEqual(table.concat(all, '\n'), '')
end)

T.test('maillages construits : toutes les couleurs entre 0 et 1', function()
	local infection_hud = require('scripts/infection_hud')
	local minimap = require('scripts/minimap')
	for _, vertices in ipairs({ infection_hud.veilVertices(8), infection_hud.frameVertices(0.2),
		(minimap.disc(8, 0.5)) }) do
		for _, v in ipairs(vertices) do
			for i = 5, 8 do T.assertTrue(v[i] >= 0 and v[i] <= 1, 'sommet à ' .. tostring(v[i])) end
		end
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
