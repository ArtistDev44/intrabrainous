-- DEAD SIGNAL — les indications de touches du mod, avec l'élément du jeu (HUDKeyPrompt) : celui
-- de « Ouvrir » et « Enfoncer ». Il est vert en mode Zombie par scripts/ui_tint.lua.
--
-- API du jeu (_reference/api_dump/game/gui/hud/hud_key_prompt.lua) :
--   gui.create('HUDKeyPrompt') ; setBinding(touche) la met en majuscules ; setText(libellé) ;
--   setShowKey(false) : un libellé sans touche ; setGlobalAlpha : grisé ; setCenterObject(objet
--   {x, y}, dx, dy) : think() suit la caméra à chaque image, dx et dy en unités de _S ; la position
--   obtenue est le coin haut gauche de la pastille, moins la moitié de sa hauteur.
--   game.addHUDElement : masqué avec le HUD, détruit au changement de carte (hud_controller).
-- Champs ajustés pour mettre en colonne les invites d'un même bloc (lus par updateWidth,
-- updateTextPos et updateSprites) : promptW, bindingW, bindingX, bindingY, textW.
--
-- Une panne retire les invites de ce groupe (notée au journal), jamais la partie.
local log = require('scripts/log')

local key_prompts = {}

key_prompts.REASON_ALPHA = 0.65 -- une raison, sans touche : grisée
key_prompts.GAP = 3             -- entre deux invites d'un bloc, unités de _S
key_prompts.MARGIN = 14         -- du bord gauche, unités de _S
key_prompts.LEFT_BOTTOM = 0.66  -- bas du bloc 'left', en hauteurs d'écran (munitions à 0,70)

local function scale(v) return _S and _S(v) or v end

local function destroy(entry)
	local element = entry and entry.element
	if not element then return end
	pcall(function()
		if not element.isValid or element:isValid() ~= false then element:kill() end
	end)
end

local function valid(element)
	return not element.isValid or element:isValid() ~= false
end

local function create(row)
	local element = gui.create('HUDKeyPrompt')
	local entry = { element = element, key = row[1], pad = row.pad }
	local ok, err = pcall(function()
		if row[1] then
			element:setBinding(row[1])
		else
			element:setShowKey(false)
		end
		-- Icône du bouton à la manette (setJoyKeyOverride) ; sans elle, l'invite reste.
		if row.pad and element.setJoyKeyOverride then pcall(element.setJoyKeyOverride, element, row.pad) end
		element:setText(row[2])
		entry.text = row[2]
		if not row[1] then element:setGlobalAlpha(key_prompts.REASON_ALPHA) end
		element:addDepth(playerActor.UI_PROMPTS_DEPTH)
		game.addHUDElement(element)
	end)
	if not ok then
		destroy(entry)
		error(err, 0)
	end
	return entry
end

--- Largeur d'un texte avec la police de l'élément.
local function widthOf(element, text)
	local font = element.fontObject
	return font and math.floor(font:getWidth(text)) or 0
end

--- Met les invites d'un bloc en colonnes. @return largeur des touches, des libellés, hauteur
local function align(entries)
	local column, textW, height = 0, 0, 0
	for _, entry in ipairs(entries) do
		local element = entry.element
		textW = math.max(textW, widthOf(element, entry.text))
		if entry.key and element.joystick and element.joyKeyQuad then
			-- Manette : l'élément se règle sur son icône, on ne garde que sa largeur.
			column = math.max(column, math.floor(element.joyKeyQuad.w * (element.iconScale or 1)) + scale(8))
		elseif entry.key then
			entry.bindingW = widthOf(element, entry.key:upper())
			column = math.max(column, entry.bindingW + scale(8))
		end
		local font = element.fontObject
		if font then height = math.max(height, math.floor(font:getHeight()) + scale(4)) end
	end
	for _, entry in ipairs(entries) do
		local element = entry.element
		-- À la manette, sans image pour cette touche, le jeu laisse la hauteur et la largeur vides.
		local icon = entry.key and element.joystick and element.joyKeyQuad
		if not icon and element.h ~= height and element.setHeight then element:setHeight(height) end
		local promptW = entry.key and column or 0
		if element.textW ~= textW
			or (entry.key and not icon and (element.promptW ~= promptW or element.bindingW ~= entry.bindingW)) then
			element.textW = textW
			if entry.key and not icon then
				element.promptW, element.bindingW = promptW, entry.bindingW
				element.bindingX = math.floor((column - entry.bindingW) / 2)
				if element.fontHeight then element.bindingY = math.floor((height - element.fontHeight) / 2) end
			end
			element:updateWidth()
			element:updateTextPos()
			element:queueSpriteUpdate()
		end
	end
	return column, textW, height
end

--- Décalage d'un bloc par rapport à son ancre (px écran) : il reste entier à l'écran.
-- @return y monde de l'ancre, dx, haut du bloc (relatif à l'ancre)
local function offsets(block, width, total, zoom)
	local above = math.floor((block.above or 22) * zoom)
	local under = math.floor((block.under or 22) * zoom)
	local below = block.below and true or false
	local dx = math.floor(-width / 2)
	if camera and type(camera.x) == 'number' and type(camera.y) == 'number' then
		local margin = scale(key_prompts.MARGIN)
		local w, h = love.graphics.getWidth(), love.graphics.getHeight()
		local topFits = (block.y - camera.y) * zoom - above - total >= margin
		local bottomFits = ((block.bottomY or block.y) - camera.y) * zoom + under + total <= h - margin
		if below and not bottomFits and topFits then below = false
		elseif not below and not topFits and bottomFits then below = true end
		local sx = (block.x - camera.x) * zoom
		local left = math.max(margin, math.min(sx + dx, w - width - margin))
		dx = math.floor(left - sx)
	end
	if below then return block.bottomY or block.y, dx, under end
	return block.y, dx, -above - total
end

local function place(block, entries, column, textW, height)
	local step = height + scale(key_prompts.GAP)
	local total = step * #entries
	local width = column + textW + scale(8)
	local unit = scale(100) / 100
	for i, entry in ipairs(entries) do
		local indent = entry.key and 0 or column
		local y = (i - 1) * step
		if block.screen then
			-- Fixe à l'écran : 'left' au bord gauche, au-dessus du panneau d'arme du jeu ;
			-- 'bottom' en bas au centre.
			local w, h = love.graphics.getWidth(), love.graphics.getHeight()
			local x = block.screen == 'left' and scale(key_prompts.MARGIN) or math.floor((w - width) / 2)
			local top = math.floor(h * (block.bottom
				or block.screen == 'left' and key_prompts.LEFT_BOTTOM or 0.86)) - total
			entry.element:setPos(x + indent, top + y)
		else
			-- Près de l'objet : l'ancre est mise à jour, l'élément la suit lui-même.
			local zoom = camera and type(camera.scaleX) == 'number' and camera.scaleX > 0 and camera.scaleX or 1
			local anchor = entry.anchor
			if not anchor then anchor = {} entry.anchor = anchor end
			local ay, dx, top = offsets(block, width, total, zoom)
			anchor.x, anchor.y = block.x, ay
			entry.element:setCenterObject(anchor, (dx + indent) / unit, (top + y + math.floor(height / 2)) / unit)
			entry.element:centerOnObject()
		end
	end
end

--- Un groupe d'invites, tenu par un module.
-- show(blocs) à chaque image : { { x, y (px monde) ou screen = 'left'|'bottom', rows = {
-- { touche ou false, libellé, pad = bouton de manette facultatif } } } } ; une liste vide les
-- retire. clear() : idempotent. Un bloc au-dessus de (x, y), ou au-dessous de (x, bottomY) avec
-- below ; il change de côté et se décale pour rester entier à l'écran.
function key_prompts.new(name)
	local group = { blocks = {}, broken = false }

	local function drop()
		local blocks = group.blocks
		group.blocks = {}
		for _, entries in ipairs(blocks) do
			for _, entry in ipairs(entries) do destroy(entry) end
		end
	end

	local function update(list)
		for i = #group.blocks, #list + 1, -1 do
			for _, entry in ipairs(group.blocks[i]) do destroy(entry) end
			group.blocks[i] = nil
		end
		for i, block in ipairs(list) do
			local entries = group.blocks[i]
			if not entries then entries = {} group.blocks[i] = entries end
			for j = #entries, #block.rows + 1, -1 do
				destroy(entries[j])
				entries[j] = nil
			end
			for j, row in ipairs(block.rows) do
				local entry = entries[j]
				-- Détruit par le jeu (changement de carte), ou la touche n'est plus la même.
				if entry and (entry.key ~= row[1] or entry.pad ~= row.pad or not valid(entry.element)) then
					destroy(entry)
					entry = nil
				end
				if not entry then
					entry = create(row)
					entries[j] = entry
				elseif entry.text ~= row[2] then
					entry.element:setText(row[2])
					entry.text = row[2]
				end
			end
			place(block, entries, align(entries))
		end
	end

	function group:show(list)
		if self.broken then return end
		if #list == 0 then return drop() end
		local ok, err = pcall(update, list)
		if not ok then
			self.broken = true
			drop()
			log.write('[invites] ' .. name .. ' ERREUR : ' .. tostring(err))
		end
	end

	--- Retire tout ; un groupe en panne repart à la partie suivante.
	function group:clear()
		drop()
		self.broken = false
	end

	return group
end

return key_prompts
