-- DEAD SIGNAL — affichage de l'infection : jauge et bords de l'écran assombris.
--
-- Dessiné par hud_overlay.lua dans sa couche. La jauge reprend le style de la
-- batterie des lunettes et se place dessous quand celle-ci est affichée. Le
-- voile laisse le centre de l'écran net ; il est immobile avec l'option
-- d'accessibilité reducedMotion.
--
-- love.graphics.newMesh(sommets, 'strip', 'static') avec des sommets
-- { x, y, u, v, r, g, b, a } en 0-255 : même usage que le jeu
-- (visual/generic_circle_render.lua, visual/aim_line.lua).
local infection_hud = {}

infection_hud.VEIL_COLOR = { 26, 34, 18 }
infection_hud.VEIL_INNER = 0.8   -- centre net, en part du demi-écran
infection_hud.VEIL_OUTER = 1.45  -- au-delà des coins
infection_hud.BREATH = 4         -- s, une respiration du voile

local WORDS = {
	groan = { 'ds_infection_word_groan', 'Pain' },
	blur = { 'ds_infection_word_blur', 'Fever' },
	slow = { 'ds_infection_word_slow', 'Exhausted' },
	drain = { 'ds_infection_word_drain', 'Critical' },
}

--- @param ctx { graphics, x, y, outline, alpha, font, drawText, tr, upper, colors }
function infection_hud.drawGauge(ctx, view)
	local g, unit, alpha, colors = ctx.graphics, ctx.outline, ctx.alpha, ctx.colors
	local font = ctx.font('label')
	local x, y = math.floor(ctx.x), math.floor(ctx.y)
	local color = view.danger and colors.danger or colors.text
	local function rect(c, a, rx, ry, rw, rh)
		g.setColor(c[1], c[2], c[3], a * alpha)
		g.rectangle('fill', math.floor(rx), math.floor(ry), math.floor(rw), math.floor(rh))
	end
	local label = view.exposed and ctx.tr('ds_infection_label_exposed', 'Contamination')
		or ctx.tr('ds_infection_label', 'Infection')
	local textW = ctx.drawText(ctx.upper(label), x, y, font, colors.text, alpha, unit)
	local barX, barW, barH = x + textW + 6 * unit, 50 * unit, 5 * unit
	local barY = y + (font:getHeight() - barH) / 2
	rect(colors.outline, 230, barX - unit, barY - unit, barW + 2 * unit, barH + 2 * unit)
	rect(colors.dim, 70, barX, barY, barW, barH)
	rect(color, 255, barX, barY, math.max(1, barW * math.min(1, view.level)), barH)
	-- Repères des paliers à venir.
	for _, mark in ipairs(view.marks) do
		if mark > view.level then rect(colors.dim, 255, barX + barW * mark, barY, unit, barH) end
	end
	local nextX = barX + barW + 6 * unit
	local word = view.effect and WORDS[view.effect]
	if word then
		nextX = nextX + 6 * unit + ctx.drawText(ctx.upper(ctx.tr(word[1], word[2])), nextX, y, font,
			color, alpha, unit)
	end
	-- Rappel permanent, sur la même ligne.
	local hint = view.slowed and ctx.tr('ds_infection_hint_slowed', 'Slowed by medicine')
		or view.exposed and ctx.tr('ds_infection_hint_exposed', 'Fades if you avoid hits')
		or ctx.tr('ds_infection_hint', 'No cure')
	ctx.drawText(hint, nextX, y, font, colors.dim, alpha, unit)
end

--- Anneau transparent au centre, opaque au bord, en demi-écrans.
function infection_hud.veilVertices(segments)
	local vertices = {}
	for i = 0, segments do
		local angle = 2 * math.pi * i / segments
		local c, s = math.cos(angle), math.sin(angle)
		for _, ring in ipairs({ { infection_hud.VEIL_INNER, 0 }, { infection_hud.VEIL_OUTER, 255 } }) do
			vertices[#vertices + 1] = { c * ring[1], s * ring[1], 0, 0, 255, 255, 255, ring[2] }
		end
	end
	return vertices
end

--- @param cache table du HUD où le maillage est gardé d'une image à l'autre
function infection_hud.drawVeil(ctx, view, cache, now, reduced)
	if (view.blur or 0) <= 0 then return false end
	local g = ctx.graphics
	cache.veil = cache.veil or g.newMesh(infection_hud.veilVertices(48), 'strip', 'static')
	local strength = view.blur
	if not reduced then
		strength = strength * (0.85 + 0.15 * math.sin(2 * math.pi * now / infection_hud.BREATH))
	end
	local c = infection_hud.VEIL_COLOR
	g.setColor(c[1], c[2], c[3], 255 * strength * ctx.alpha)
	g.draw(cache.veil, ctx.w / 2, ctx.h / 2, 0, ctx.w / 2, ctx.h / 2)
	return true
end

--- Mode Zombie, sans jauge : un liseré maladif qui bat, d'autant plus fort et vite que
-- la contamination monte.
function infection_hud.sickness(level, now, reduced)
	level = math.max(0, math.min(1, level or 0))
	if level <= 0 then return 0 end
	local beat = reduced and 1 or 0.6 + 0.4 * math.abs(math.sin(now * (1.2 + 3 * level)))
	return (0.08 + 0.32 * level) * beat
end

function infection_hud.drawSickness(ctx, view, cache, now, reduced)
	local strength = infection_hud.sickness(view.level, now, reduced)
	if strength <= 0 then return false end
	local g = ctx.graphics
	cache.sick = cache.sick or g.newMesh(infection_hud.frameVertices(0.22), 'strip', 'static')
	g.setColor(132, 150, 38, 255 * strength * ctx.alpha)
	g.draw(cache.sick, ctx.w / 2, ctx.h / 2, 0, ctx.w / 2, ctx.h / 2)
	return true
end

--- Cadre de blessure : opaque sur le bord, nul à `border` demi-écrans du bord.
function infection_hud.frameVertices(border)
	local inner = 1 - border
	local vertices = {}
	for _, corner in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 }, { -1, -1 } }) do
		vertices[#vertices + 1] = { corner[1] * inner, corner[2] * inner, 0, 0, 255, 255, 255, 0 }
		vertices[#vertices + 1] = { corner[1], corner[2], 0, 0, 255, 255, 255, 255 }
	end
	return vertices
end

return infection_hud
