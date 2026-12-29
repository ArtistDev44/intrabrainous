-- DEAD SIGNAL — relevé de fluidité, au journal seulement (rien à l'écran).
-- Toutes les PERIOD secondes réelles : images par seconde, pire image, temps passé
-- dans le mod et zombies suivis. Coût : quelques additions par image.
-- `bands` cumule les mêmes mesures par nombre de zombies, pour toute la partie
-- (compte rendu : scripts/run_report.lua).
local frame_probe = {}
frame_probe.__index = frame_probe

frame_probe.PERIOD = 10
frame_probe.GAP = 1 -- s : au-delà, chargement ou fenêtre inactive ; image ignorée
frame_probe.BANDS = { '0-9', '10-19', '20-29', '30+' }

function frame_probe.newBands()
	local bands = {}
	for i = 1, #frame_probe.BANDS do bands[i] = { frames = 0, elapsed = 0, worst = 0, spent = 0 } end
	return bands
end

--- @param clock fonction() -> secondes ; @param output fonction(texte)
function frame_probe.new(clock, output)
	return setmetatable({ clock = clock, output = output, last = nil,
		frames = 0, elapsed = 0, worst = 0, spent = 0, bands = frame_probe.newBands() }, frame_probe)
end

--- Jeu figé (menu, fenêtre) : l'attente ne compte pas comme une image lente.
function frame_probe:skip() self.last = nil end

--- Début du travail du mod pour cette image.
function frame_probe:begin()
	local now = self.clock()
	local gap = self.last and now - self.last
	self.last, self.started, self.gap = now, now, nil
	if not gap or gap <= 0 or gap > frame_probe.GAP then return end
	self.gap = gap
	self.frames, self.elapsed = self.frames + 1, self.elapsed + gap
	self.worst = math.max(self.worst, gap)
end

--- Fin du travail du mod. @param count fonction() -> nombre de zombies suivis
function frame_probe:finish(count)
	if not self.started then return end
	local spent = self.clock() - self.started
	self.spent = self.spent + spent
	self.started = nil
	local gap = self.gap
	if gap then
		local band = self.bands[math.min(#self.bands, math.floor(count() / 10) + 1)]
		band.frames, band.elapsed, band.spent = band.frames + 1, band.elapsed + gap, band.spent + spent
		if gap > band.worst then band.worst = gap end
	end
	if self.elapsed < frame_probe.PERIOD then return end
	self.output(string.format('fluidite : %.0f images/s, pire %.0f ms, mod %.1f ms/image, %d zombies',
		self.frames / self.elapsed, self.worst * 1000, self.spent / self.frames * 1000, count()))
	self.frames, self.elapsed, self.worst, self.spent = 0, 0, 0, 0
end

return frame_probe
