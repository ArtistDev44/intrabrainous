-- DEAD SIGNAL — un corps au sol se dessine SOUS le joueur et les zombies debout.
--
-- L'ordre du jeu est celui des spritebatches d'acteurs (game/spritebatches.lua) : jambes à
-- 20.3, torses à 45.4, et le joueur partage « player_torso » avec tous les zombies. Un zombie
-- couché garde l'animation de son torse : sa tête passait donc devant le joueur, et le geste
-- d'achèvement restait caché dessous.
--
-- Ici, l'animation d'un corps couché est envoyée dans un batch jumeau (même texture, même
-- shader) à 20.25 : au-dessus des cadavres du jeu (20.2), sous toutes les jambes debout.
-- Le moteur fait lui-même le changement de batch (getRenderSpritebatch, onNewSpriteBatch).
local floor_layer = {}

local log = require('scripts/log')

floor_layer.DEPTH = 20.25

local failed = false

--- Le batch jumeau de `base`, au niveau du sol. `base` s'il est déjà assez bas.
function floor_layer.batchFor(base)
	if not base or base:getDepth() <= floor_layer.DEPTH then return base end
	local name = 'ds_floor_' .. tostring(base:getID())
	local batch = spriteBatchController:getContainer(name)
	if batch then return batch end
	batch = render:initActorSpritebatch(name, base:getTexture(), base:getSize(), base:getUsageHint(),
		floor_layer.DEPTH, base.resetPostDraw, base.fillWhenNecessary, base.alwaysActive, true)
	batch:setDrawCallback(base:getDrawCallback())
	batch:setShader(base:getShader())
	return batch
end

local function apply(anim, lowered)
	if not rawget(anim, '__dsFloorHook') then
		local original = anim.getRenderSpritebatch
		if not lowered or type(original) ~= 'function' then return end
		anim.__dsFloorHook = true
		anim.getRenderSpritebatch = function(self, ...)
			local base = original(self, ...)
			if not self.__dsFloor then return base end
			local ok, batch = pcall(floor_layer.batchFor, base)
			return ok and batch or base
		end
	end
	anim.__dsFloor = lowered or nil
	-- tout de suite : le jeu ne le ferait qu'au prochain changement d'image
	local want, has = anim:getRenderSpritebatch(), anim.spriteBatch
	if want and has and want ~= has and anim.onNewSpriteBatch then
		anim:onNewSpriteBatch(want, has)
		anim.spriteBatch = want
		if anim.updateVertexAttributes then anim:updateVertexAttributes() end
		return true
	end
end

--- Couche (ou relève) le dessin de ce zombie. Un mort le reste là où on l'a mis.
function floor_layer.set(npc, lowered)
	local avatar = npc.avatar
	if type(avatar) ~= 'table' or type(avatar.animsBySection) ~= 'table' then return end
	local moved = false
	for _, anim in pairs(avatar.animsBySection) do
		if type(anim) == 'table' then
			local ok, err = pcall(apply, anim, lowered and true or false)
			moved = moved or ok and err == true
			if not ok and not failed then
				failed = true
				log.write('[DS] dessin au sol : ' .. tostring(err))
			end
		end
	end
	-- la place neuve du batch est vide : un corps immobile ne serait pas redessiné
	if moved and type(npc.draw) == 'function' then pcall(npc.draw, npc) end
end

return floor_layer
