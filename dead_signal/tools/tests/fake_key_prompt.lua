-- Faux HUDKeyPrompt : les méthodes et champs du jeu dont se sert scripts/key_prompts.lua
-- (hud_key_prompt.lua). Une méthode absente du jeu n'existe pas ici non plus.
local fake = { created = {}, pad = false }
local font = { getWidth = function(_, t) return #t * 9 end, getHeight = function() return 18 end }

local function create(class)
	assert(class == 'HUDKeyPrompt', class)
	local e = { class = class, fontObject = font, fontHeight = 18, showKey = true, promptW = 0,
		bindingW = 0, textW = 0, h = 0, w = 0, alpha = 1, sets = 0 }
	function e:setBinding(key)
		self.binding = string.upper(key)
		self.bindingW = fake.pad and 0 or font:getWidth(self.binding)
		self.promptW = self.bindingW + 8
		if not fake.pad then self.h = 22 end
		self.bindingX = 4
		self:updateWidth()
	end
	function e:setShowKey(v) self.showKey = v end
	function e:setText(text) self.text, self.textW = text, font:getWidth(text); self.sets = self.sets + 1; self:updateWidth() end
	function e:setGlobalAlpha(a) self.alpha = a end
	function e:setHeight(h) self.h = h end
	function e:updateWidth() self.w = self.promptW + self.textW + 8 end
	function e:updateTextPos() self.textX = self.promptW + 5 end
	function e:queueSpriteUpdate() end
	function e:addDepth(d) self.depth = d end
	function e:setCenterObject(o, x, y) self.object, self.dx, self.dy = o, x, y end
	function e:centerOnObject() self.x, self.y = self.object.x + self.dx, self.object.y + self.dy - self.h / 2 end
	function e:setPos(x, y) self.x, self.y = x, y end
	function e:isValid() return not self.dead end
	function e:kill() self.dead = true end
	fake.created[#fake.created + 1] = e
	return e
end

fake.gui = { create = create }

function fake.live()
	local list = {}
	for _, e in ipairs(fake.created) do if not e.dead then list[#list + 1] = e end end
	return list
end

return fake
