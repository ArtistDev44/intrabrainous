-- DEAD SIGNAL — blessure : le voile rouge du jeu est remplacé par un liseré.
--
-- API du jeu (_reference/api_dump/game) :
--   player:takeDamage appelle player.hurtEffectState:addIntensity(dégâts)
--     (player_controller.lua.txt) ; tout coup met intensity à 1
--     (player_hurt_effect_state.lua : damageToIntensity 10, au moins 20 dégâts).
--   Tant que intensity > 0, le jeu passe au shader desaturateVignette (ou
--     nightvisionHurt) : bords fondus au noir, et rouge ajouté en
--     (distance au centre × intensity)^3 × 0,15, avant exposition : dans le noir,
--     il écrase toute l'image hors du centre.
-- intensity ne sert qu'à l'image : ne pas l'augmenter ne change rien au jeu.
-- La désaturation selon la santé restante reste celle du jeu.
local config = require('scripts/config')

local hurt_view = {}
local active = nil -- { effect, own, ours }

function hurt_view.stop()
	local hook = active
	active = nil
	-- Enveloppée depuis par un autre mod : la nôtre reste, mais relaie au jeu.
	if hook and rawget(hook.effect, 'addIntensity') == hook.ours then
		rawset(hook.effect, 'addIntensity', hook.own)
	end
end

--- @param player joueur en cours
-- @param flash fonction qui dessine le liseré ; false = impossible, effet du jeu
function hurt_view.update(player, flash)
	local cfg = config.hurtView or {}
	local effect = cfg.replaceGameEffect ~= false and type(player) == 'table'
		and player.hurtEffectState or nil
	if active and active.effect == effect and rawget(effect, 'addIntensity') == active.ours then
		return true
	end
	hurt_view.stop()
	if type(effect) ~= 'table' or type(effect.addIntensity) ~= 'function' then return false end
	local hook = { effect = effect, own = rawget(effect, 'addIntensity') }
	local original = effect.addIntensity
	hook.ours = function(self, ...)
		if active == hook then
			local ok, shown = pcall(flash)
			if ok and shown then return end
		end
		return original(self, ...)
	end
	rawset(effect, 'addIntensity', hook.ours)
	active = hook
	return true
end

return hurt_view
