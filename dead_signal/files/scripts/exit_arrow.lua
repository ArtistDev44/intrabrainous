-- DEAD SIGNAL — flèche du mode Fuite : celle du jeu, pointée vers la sortie.
--
-- Rien n'est dessiné ici. Le jeu montre la direction d'un objectif avec un élément
-- d'interface, 'MovePositionIndicator' ; on en crée un de plus, dont le repère est la
-- sortie, et on masque les autres le temps du mode. Leurs repères restent en vie :
-- objectifs et sauvegardes ne changent pas.
--
-- API du jeu, prouvées par désassemblage (_reference/api_dump/) :
--   gui/hud/move_position_indicator.lua : l'élément lit handler:getPos() (point visé)
--     et handler:getShowMarker() (marque au sol sur ce point, quand il est à l'écran).
--   world/move_position_indicator.lua:503 initIndicator : create, setHandler,
--     setSize(16, 16), game.addHUDElement. Aucune option du jeu ne coupe cette flèche.
--   hud_controller.lua:22 : après une cinématique, le HUD appelle show() sur tous ses
--     éléments ; canShow() (engine/gui.lua:1966) est la seule façon d'y échapper.
local exit_arrow = {}
exit_arrow.__index = exit_arrow

exit_arrow.CLASS = 'MovePositionIndicator'
exit_arrow.SIZE = 16

--- @param deps { log, game, gui } : seul log est utile en jeu
function exit_arrow.new(deps)
	return setmetatable({
		deps = deps or {}, element = nil, target = nil, muted = {}, failed = false,
	}, exit_arrow)
end

function exit_arrow:log(message)
	if self.deps.log then self.deps.log(message) end
end

function exit_arrow:create()
	local guiAPI, gameAPI = self.deps.gui or gui, self.deps.game or game
	local target = self.target
	local element = guiAPI.create(exit_arrow.CLASS)
	self.element = element
	element:setHandler({
		getPos = function() return target.x, target.y end,
		getShowMarker = function() return false end, -- pas de cercle barré au sol
	})
	element:setSize(exit_arrow.SIZE, exit_arrow.SIZE)
	gameAPI.addHUDElement(element)
	element:updatePosition()
end

local function alive(element) return element ~= nil and not element._killPanel end

local function never() return false end

--- Masque les flèches du jeu, y compris celles apparues depuis l'image précédente.
function exit_arrow:mute()
	local hud = (self.deps.game or game).hudController
	for _, element in ipairs(hud and hud.elements or {}) do
		if element.class == exit_arrow.CLASS and element ~= self.element and not self.muted[element] then
			self.muted[element] = true
			element.canShow = never
			element:hide()
		end
	end
end

--- Rend au jeu ses flèches et retire la nôtre.
function exit_arrow:release()
	local hidden = (self.deps.game or game).hudHidden
	local element, muted = self.element, self.muted
	self.element, self.target, self.muted = nil, nil, {}
	if alive(element) then element:kill() end
	for other in pairs(muted) do
		other.canShow = nil
		-- HUD masqué (cinématique) : le jeu la remontrera lui-même.
		if alive(other) and not hidden then other:show() end
	end
end

function exit_arrow:hold(exit)
	self:mute()
	if not exit then return end
	self.target = self.target or {}
	self.target.x, self.target.y = exit.x, exit.y
	if not alive(self.element) then self:create() end
end

--- À appeler à chaque image. Une panne rend au jeu ses flèches ; la distance reste
-- affichée en haut de l'écran.
-- @param active le mode Fuite est-il en jeu ? @param exit { x, y }, nil pendant la recherche
function exit_arrow:sync(active, exit)
	if not active then
		self.failed = false
		if self.element or next(self.muted) then
			local ok, err = pcall(self.release, self)
			if not ok then self:log('flèches du jeu : ' .. tostring(err)) end
		end
		return
	end
	if self.failed then return end
	local ok, err = pcall(self.hold, self, exit)
	if ok then return end
	self:log('flèche de sortie impossible : ' .. tostring(err))
	pcall(self.release, self)
	self.failed = true
end

return exit_arrow
