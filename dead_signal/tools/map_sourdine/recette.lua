-- Pont LuaJIT de recette.py, hors jeu : la recette et son application par le module du mod.
--   luajit recette.lua json <recette>                          la recette en JSON
--   luajit recette.lua appliquer <recette> <dossier> <sortie>  <dossier>/<carte>.bin = cartes décompressées ;
--                                                              écrit bitser.dumps de la carte retouchée
local ICI = arg[0]:match('^(.*)/') or '.'
local MOD = ICI .. '/../../files/'
local mode, nom, dossier, sortie = arg[1], arg[2], arg[3], arg[4]

-- un nom de recette du mod, ou le chemin d'un fichier (les épreuves des tests)
local recette = dofile(nom:find('/') and nom or MOD .. 'scripts/' .. nom .. '.lua')

local function json(v)
	local t = type(v)
	if t == 'number' then return string.format('%.17g', v) end
	if t == 'boolean' then return tostring(v) end
	if t == 'string' then
		return '"' .. v:gsub('[%c"\\]', function(c) return string.format('\\u%04x', c:byte()) end) .. '"'
	end
	assert(t == 'table', 'recette : des données seulement, pas de ' .. t)
	local n, cles = #v, {}
	for k in pairs(v) do cles[#cles + 1] = k end
	local r = {}
	if n > 0 and n == #cles then
		for i = 1, n do r[i] = json(v[i]) end
		return '[' .. table.concat(r, ',') .. ']'
	end
	table.sort(cles, function(a, b) return tostring(a) < tostring(b) end)
	for i, k in ipairs(cles) do r[i] = json(tostring(k)) .. ':' .. json(v[k]) end
	return '{' .. table.concat(r, ',') .. '}'
end

if mode == 'json' then
	io.write(json(recette))
	return
end

local bitser = dofile(ICI .. '/../../../_reference/game_extracted/engine/bitser.lua')
package.path = MOD .. '?.lua;' .. package.path
local carte = dofile(MOD .. 'scripts/sourdine_carte.lua')

local temps = { lecture = 0 }
local function lire(carteNom)
	local t0 = os.clock()
	-- recette.py ecrit <dossier>/<nom>.bin en remplacant les '/' du nom par des '_'
	local f = assert(io.open(dossier .. '/' .. carteNom:gsub('/', '_') .. '.bin', 'rb'))
	local m = bitser.loads(f:read('*a'))
	f:close()
	temps.lecture = temps.lecture + os.clock() - t0
	return m
end

local t0 = os.clock()
local m = carte.transformer(recette, lire)
local transfo = os.clock() - t0 - temps.lecture
t0 = os.clock()
local s = bitser.dumps(m)
local serial = os.clock() - t0
t0 = os.clock()
bitser.loads(s)
local relecture = os.clock() - t0
local f = assert(io.open(sortie, 'wb'))
f:write(s)
f:close()
io.write(string.format('lecture %.3f s, transformation %.3f s, dumps %.3f s, loads %.3f s\n',
	temps.lecture, transfo, serial, relecture))
