-- DEAD SIGNAL — affichage du mode Fuite : compte à rebours et distance.
--
-- Dessiné par hud_overlay.lua dans sa couche, après le HUD du jeu, donc au-dessus
-- du masque noir de darkness.lua. La direction est donnée par la flèche du jeu
-- (scripts/exit_arrow.lua).
local escape_hud = {}

-- Contraste sur le noir du jeu : 9,4:1. Un mot accompagne toujours la couleur.
escape_hud.EXIT_COLOR = { 128, 198, 140 }

-- Fractions de l'écran.
escape_hud.LAYOUT = { timerY = 0.05, barWidth = 0.12 }

--- Lignes du bloc central : { texte, rôle de police, couleur }.
function escape_hud.lines(model, tr, upper, formatTime)
	local lines = {}
	if model.phase == 'countdown' then
		lines[1] = { text = upper(tr('ds_escape_hud_countdown', 'Horde arrives in')),
			role = 'label', color = 'dim' }
		lines[2] = { text = formatTime(model.timer), role = 'value',
			color = model.urgent and 'danger' or 'text' }
	else
		lines[1] = { text = upper(tr('ds_escape_hud_horde', 'The horde is here')),
			role = 'value', color = 'danger' }
	end
	if (model.hold or 0) > 0 then
		lines[#lines + 1] = { text = upper(tr('ds_escape_hud_hold', 'Hold your position')),
			role = 'label', color = 'exit', bar = model.hold }
	else
		lines[#lines + 1] = { text = escape_hud.exitText(model, tr, upper),
			role = 'label', color = 'exit' }
	end
	return lines
end

-- Étape en cours, à la place de la sortie.
escape_hud.STEP_TEXT = {
	power = { 'ds_escape_step_power', 'Restore the power' },
	key = { 'ds_escape_step_key', 'Find the key' },
}

--- « SORTIE 45 M » ou « TROUVER LA CLÉ 45 M »
function escape_hud.exitText(model, tr, upper)
	local label = escape_hud.STEP_TEXT[model.step] or { 'ds_escape_hud_exit', 'Exit' }
	local text = upper(tr(label[1], label[2]))
	if model.distance then
		text = text .. ' ' .. math.floor(model.distance / (model.metre or 32) + 0.5) .. ' M'
	end
	return text
end

--- @param ctx { graphics, w, h, outline, alpha, font, drawText, tr, upper,
--               colors, formatTime }
function escape_hud.draw(ctx, model)
	local g, w, h, outline, alpha = ctx.graphics, ctx.w, ctx.h, ctx.outline, ctx.alpha
	local exit = escape_hud.EXIT_COLOR
	local y = h * escape_hud.LAYOUT.timerY
	for _, line in ipairs(escape_hud.lines(model, ctx.tr, ctx.upper, ctx.formatTime)) do
		local font = ctx.font(line.role)
		ctx.drawText(line.text, (w - font:getWidth(line.text)) / 2, y, font,
			line.color == 'exit' and exit or ctx.colors[line.color], alpha, outline)
		y = y + font:getHeight() + 3 * outline
		if line.bar then
			local width, height = w * escape_hud.LAYOUT.barWidth, 5 * outline
			local x = math.floor((w - width) / 2)
			g.setColor(8, 8, 10, 230 * alpha)
			g.rectangle('fill', x - outline, y - outline, width + 2 * outline, height + 2 * outline)
			g.setColor(exit[1], exit[2], exit[3], 255 * alpha)
			g.rectangle('fill', x, y, width * line.bar, height)
		end
	end
end

return escape_hud
