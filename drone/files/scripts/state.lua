-- DRONE : l'état du personnage (Sean ou Steve) pendant le pilotage. Dérivé de la caméra de surveillance du jeu
-- (game/player/states/player_viewing_camera.lua) : immobile, mains occupées, et tout
-- dégât le rend à lui-même (preTakeDamage -> returnToNormal).
local config = require('scripts/config')
local controller = require('scripts/controller')
local view = {}

function view.register()
	if npcStates.registeredByID[controller.STATE] then return end
	local S = { id = controller.STATE }
	local function drone() return controller.state.drone end
	local function idle() return npcAlertnessStates.STATES.IDLE end
	S.offlimitsValue = idle()
	-- Appelé à chaque entrée : la vue repart du drone (l'init de la caméra du jeu met
	-- camX et camY à 0, la vue traverserait la carte depuis son coin).
	function S:initHUDElements() self.camX, self.camY = nil, nil end
	function S:clearHUDElements() end
	function S:setupCameraShader() end
	function S:handleEvent() end
	function S:handleFireKey() return true end
	function S:handleAimKey() return true end
	function S:handleInteract() return true end
	function S:handleJoyPress() return true end
	function S:handleJoyAxis() return false end

	-- new est nil quand le jeu retire tous les états (redémarrage, chargement, menu, mission
	-- suivante) : la caméra du jeu lit alors new.snapCamera et plante. On ne lui passe la main
	-- qu'avec un nouvel état, et rien d'ici ne doit remonter dans la remise à zéro du jeu.
	function S:onLeave(new)
		if new then pcall(S.baseClass.onLeave, self, new) end
		-- Le cache d'états de l'acteur se vide par id : on rend le sien.
		self.id = controller.STATE
		local ok, err = pcall(controller.onStateLeft, new)
		if not ok then print('[DRONE] sortie de la vue : ' .. tostring(err)) end
	end

	-- Celui de player_main_state : celui de la caméra lit self.currentCamera.
	function S:update(dt)
		local main = S.baseClass.baseClass
		if main and main.update then main.update(self, dt) end
	end

	--- Le drone, ou le personnage si la partie vient d'être remise à zéro.
	local function eye(self)
		local d = drone()
		if d then return d end
		local x, y = self.actor:getCenter()
		return { x = x, y = y }
	end

	function S:getBaseCameraPosition()
		local d = eye(self)
		local x, y = d.x, d.y
		local ok, mx, my = pcall(love.mouse.getPosition)
		if ok and mx then
			local w, h = love.graphics.getWidth(), love.graphics.getHeight()
			x = x + math.max(-1, math.min(1, mx / w * 2 - 1)) * 72
			y = y + math.max(-1, math.min(1, my / h * 2 - 1)) * 48
		end
		return x, y
	end

	-- Quatre fractions d'écran (lumière perçue, envoyées au shader) : le centre, où est le
	-- drone, comme la caméra de surveillance. Deux valeurs plantaient le jeu.
	function S:getExposurePosition() return 0.5, 0.5, 0.5, 0.5 end

	function S:getLOSSetup()
		local d = eye(self)
		return d.x, d.y, 0, 359
	end

	function S:handleCamera(dt)
		if not drone() then return end
		local p = self.actor
		if p:getCameraEnabled() then
			local x, y = self:getBaseCameraPosition()
			local t = math.min(1, dt * 18) -- la vue suit sans traîner
			self.camX = self.camX and self.camX + (x - self.camX) * t or x
			self.camY = self.camY and self.camY + (y - self.camY) * t or y
			camera:setPosition(self.camX, self.camY, true, true)
		end
		p:setLOSVitals(self:getLOSSetup())
		p:updateViewData()
		p:updatePrevCameraPos()
	end

	-- La sauvegarde ne doit rien au mod : relue sans lui, le personnage est dans son état normal.
	function S:save()
		local ok, saved = pcall(function()
			return self.actor:getStateObject('player_main_state'):save()
		end)
		return ok and saved or { id = 'player_main_state' }
	end
	function S:load() end
	function S:postLoad() end

	npcStates:registerNew(S, 'player_viewing_camera')
end

return view
