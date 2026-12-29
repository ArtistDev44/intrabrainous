-- DEAD SIGNAL — un long calcul étalé sur plusieurs images, au lieu de figer le jeu.
--
-- Au départ d'une grande carte, plusieurs modules lisent toute la carte (cases accessibles,
-- décor, murs) : ANTIDOTE se figeait ainsi 1,4 s en quatre fois. Le calcul s'écrit d'un trait et
-- appelle spread.pause() de temps en temps ; le module l'avance d'un pas par image.
--   job = spread.new(function() ... spread.pause() ... end)
--   if spread.step(job) then -- fini
-- pause() ne fait rien hors d'un calcul étalé : la même fonction s'appelle aussi directement.
-- Pas de pause dans une fonction de tri : table.sort (C) ne se reprend pas.
local spread = {}

spread.BUDGET = 0.003 -- s par image ; un seul calcul avance à la fois
spread.LEFT = 30      -- demandes des suivants sans nouvelles du premier : abandonné (carte quittée)

-- Dans l'ordre d'arrivée : les dormeurs, demandés après les colonies, en évitent les spores.
local line, deadline = {}, nil

local stepped = -math.huge -- heure du dernier pas

local function now()
	local timer = love and love.timer
	return timer and timer.getTime and tonumber(timer.getTime()) or 0
end

function spread.new(work) return { thread = coroutine.create(work) } end

--- À appeler souvent dans le calcul : rend la main quand le temps de l'image est écoulé.
function spread.pause()
	if deadline and now() >= deadline then coroutine.yield() end
end

--- Un calcul est-il en cours ? Ce qui se prépare à part (le sang de la visière) attend son tour :
-- deux préparations dans la même image, c'est deux fois l'à-coup.
function spread.busy()
	return line[1] ~= nil and now() - stepped < 0.25
end

--- Avance le calcul, si c'est son tour ; à appeler à chaque image. Une erreur du calcul est
-- relancée ici. @return vrai quand il est fini
function spread.step(job)
	if not job.waiting then
		job.waiting = true
		line[#line + 1] = job
	end
	job.missed = 0
	local first = line[1]
	if first ~= job then
		first.missed = first.missed + 1
		if first.missed > spread.LEFT then table.remove(line, 1).waiting = nil end
		return false
	end
	stepped = now()
	deadline = stepped + spread.BUDGET
	local ok, why = coroutine.resume(job.thread)
	deadline = nil
	local over = not ok or coroutine.status(job.thread) == 'dead'
	if over then table.remove(line, 1).waiting = nil end
	if not ok then error(why, 0) end
	return over
end

return spread
