-- DEAD SIGNAL — journal du mod
-- CONTRAINTE SANDBOX (game/steam_envinit.lua, MODENV) : les mods n'ont PAS
-- accès à os, io, ni à love.filesystem.write (love.filesystem y est reduit a
-- isFile). Le canal de log est donc print(), capturable via PROTON_LOG=1
-- (~/steam-2608270.log) ou le debuglog du jeu. Les horodatages utilisent
-- love.timer.getTime() (disponible dans MODENV).
local log = {}

log.buffer = {}
log.maxLines = 4000
log.t0 = nil
-- Fautes avalées par les pcall du mod, gardées pour le compte rendu de partie
-- (scripts/run_report.lua). clear() n'y touche pas : les fautes du chargement
-- comptent aussi.
log.errors = {}       -- { key=, text=, count= }, la plus récente en dernier
log.maxErrors = 20
local MARKS = { 'ERREUR', 'erreur', 'echec', 'échec', 'ÉCHEC', 'echou', 'échou', 'impossible',
	'indisponible', 'INDISPONIBLE', 'invalide', 'inconnu', 'absent', 'interrompu', 'refuse',
	'NON confirm', 'non enregistr', 'non charge', 'ecarte' }
local COUNTS = { ' 0 echec', 'echecs : 0', 'erreurs: 0' } -- bilans sans faute

local function timestamp()
	if love and love.timer and love.timer.getTime then
		if not log.t0 then log.t0 = love.timer.getTime() end
		local t = love.timer.getTime() - log.t0
		local m = math.floor(t / 60)
		local s = t - m * 60
		return string.format('%02d:%05.2f', m, s)
	end
	return '--:--'
end

--- Même faute à d'autres coordonnées : une seule entrée. Les numéros de ligne
-- (« fichier.lua:12 ») sont gardés.
local function signature(text)
	return (text:gsub('0x%x+', '#'):gsub('(:?)%-?%d+%.?%d*', function(colon)
		if colon == '' then return '#' end
	end))
end

--- Retient le message s'il annonce une faute : 20 fautes distinctes au plus, la
-- plus ancienne cède sa place.
function log.noteError(text)
	local found = false
	for _, mark in ipairs(MARKS) do
		if text:find(mark, 1, true) then found = true break end
	end
	for _, count in ipairs(COUNTS) do
		if text:find(count, 1, true) then found = false break end
	end
	if not found then return false end
	local key, entry = signature(text), nil
	for i = #log.errors, 1, -1 do
		if log.errors[i].key == key then entry = table.remove(log.errors, i) break end
	end
	entry = entry or { key = key, count = 0 }
	entry.text, entry.count = text, entry.count + 1
	log.errors[#log.errors + 1] = entry
	if #log.errors > log.maxErrors then table.remove(log.errors, 1) end
	return true
end

function log.write(msg)
	local text = tostring(msg)
	log.noteError(text)
	local line = timestamp() .. ' [DS] ' .. text
	log.buffer[#log.buffer + 1] = line
	if #log.buffer > log.maxLines then
		table.remove(log.buffer, 1)
	end
	print(line)
end

function log.clear()
	log.buffer = {}
	log.t0 = nil
end

--- Retourne tout le buffer (pour affichage HUD/debug eventuel).
function log.getBuffer()
	return table.concat(log.buffer, '\n')
end

return log
