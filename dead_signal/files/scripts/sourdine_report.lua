-- DEAD SIGNAL — SOURDINE : le bilan de fin de chapitre, dans la fenêtre du jeu
-- (scripts/bonus_window.lua, comme le bilan de nuit).
--
--   temps    secondes de jeu du chapitre, reprises après une mort comprises (ni pause ni
--            écrans illustrés) ;
--   tirs     tirs synchronisés que Steve a exécutés ;
--   évités   infectés passés à moins de NEAR px de Sean, dans la même enceinte, et laissés en
--            vie. Un infecté compte une fois ; abattu ensuite (par Sean ou Steve), il sort du
--            compte. Après une mort, seules les étapes déjà réussies restent comptées.
local report = {}

local bonus_window = require('scripts/bonus_window')

report.NEAR = 320  -- px
report.GUARD = 0.8 -- s : un clic de combat ne ferme pas le bilan

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and type(value) == 'string' then return value end
	end
	return default
end

local function say(key, default, ...)
	local ok, text = pcall(string.format, tr(key, default), ...)
	return ok and text or string.format(default, ...)
end

function report.new(saved)
	saved = type(saved) == 'table' and saved or {}
	return { temps = tonumber(saved.temps) or 0, tirs = tonumber(saved.tirs) or 0, evites = tonumber(saved.evites) or 0 }
end

--- L'essai en cours : ce qui a été évité avant lui, et les infectés approchés.
function report.attempt(bilan) return { bilan = bilan, base = bilan.evites, near = {} } end

function report.step(attempt, zombies, dt, px, py, sameRegion)
	attempt.bilan.temps = attempt.bilan.temps + dt
	for _, z in ipairs(zombies or {}) do
		if not attempt.near[z] and not z.dsKilled then
			local ok, x, y = pcall(z.actor.getCenter, z.actor)
			if ok and x and (x - px) ^ 2 + (y - py) ^ 2 <= report.NEAR ^ 2 and (not sameRegion or sameRegion(x, y)) then
				attempt.near[z] = true
			end
		end
	end
end

--- Arrête le compte des évités (étape réussie, fin de chapitre).
function report.commit(attempt)
	local n = 0
	for z in pairs(attempt.near) do
		if not z.dsKilled then n = n + 1 end
	end
	attempt.bilan.evites = attempt.base + n
end

local LEVELS = { facile = 'Easy', normal = 'Normal', dur = 'Hard' }

--- @return titre, texte
function report.text(index, bilan, level, nextIndex)
	local seconds = math.floor(bilan.temps)
	local time = seconds >= 3600
		and string.format('%d:%02d:%02d', math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
		or string.format('%d:%02d', math.floor(seconds / 60), seconds % 60)
	local lines = {
		say('ds_sd_bilan_temps', 'Time: %s', time),
		say('ds_sd_bilan_tirs', 'Shots asked of Steve: %d', bilan.tirs),
		say('ds_sd_bilan_evites', 'Infected avoided: %d', bilan.evites),
		tr('ds_sd_bilan_evites_def', '(came close to you and were left alive)'),
		say('ds_sd_bilan_niveau', 'Difficulty: %s', tr('ds_sd_niveau_' .. level, LEVELS[level] or level)),
	}
	if nextIndex then
		lines[#lines + 1] = ''
		lines[#lines + 1] = say('ds_sd_bilan_suite', 'Chapter %d reached, your gear is kept.', nextIndex)
		lines[#lines + 1] = tr('ds_sd_bilan_reprise', 'Resume it any time from Load map, Zombie group.')
	end
	return say('ds_sd_bilan_titre', 'CHAPTER %d COMPLETE', index), table.concat(lines, '\n')
end

--- @return la fenêtre (close()), ou nil si le jeu n'a pas pu l'afficher
function report.open(index, bilan, level, nextIndex, onClosed)
	pcall(require, 'localization/sourdine_bilan')
	local title, body = report.text(index, bilan, level, nextIndex)
	local pad = inputService and inputService.isKeyboard and not inputService:isKeyboard()
	return bonus_window.open({
		title = title, plain = true, guard = report.GUARD,
		hint = body .. '\n\n' .. (pad and tr('ds_sd_bilan_pad', 'A to continue.')
			or tr('ds_sd_bilan_clavier', 'Enter or click to continue.')),
		labels = { tr('ds_sd_bilan_continuer', 'Continue') },
		onPick = function() end, onClosed = onClosed,
	})
end

return report
