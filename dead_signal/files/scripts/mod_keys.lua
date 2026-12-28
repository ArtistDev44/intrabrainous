-- DEAD SIGNAL — ses touches, réattribuables dans Options > Commandes (scripts/options_menu.lua).
--
--   mod_keys.current(id)                  -> la touche : celle du joueur, sinon celle d'origine
--   mod_keys.matches(id, pressée, défaut) -> la touche pressée est celle de cette action
--
-- AUCUNE touche n'est attribuée d'office : la touche d'origine reste hors du registre du jeu,
-- qui n'accepte qu'une commande par touche (la roue du Drone prend aussi T). Seul un choix du
-- joueur est enregistré, par le jeu, avec ses autres touches.
--
-- API du jeu (engine/key_binding) : getCommandKey, commandNames (le nom que lit la fenêtre
-- d'attribution). addCommandName n'est pas appelé : la commande serait listée aussi hors mode
-- Zombie, parmi celles du jeu.
local help_card = require('scripts/help_card')

local mod_keys = {}

local function letter(candidates)
	for _, code in ipairs(candidates) do
		local assigned = keyBinding and keyBinding.assignedKeys
		if not (assigned and assigned[code]) then return code end
	end
	return candidates[1]
end

-- Dans l'ordre de l'onglet. default : la touche d'origine (les plans la cherchent libre).
mod_keys.LIST = {
	{ id = 'place', command = 'ds_turret_place', default = function() return 't' end,
		name = { 'Tourelles : ouvrir, poser, tourner', 'Turrets: open, deploy, turn' } },
	{ id = 'category', command = 'ds_turret_next', default = function() return 'y' end,
		name = { 'Tourelles : modèle ou article suivant', 'Turrets: next turret or item' } },
	{ id = 'buy', command = 'ds_turret_buy', default = function() return 'u' end,
		name = { 'Tourelles : acheter, réparer, améliorer', 'Turrets: buy, repair, upgrade' } },
	{ id = 'cacheMap', command = 'ds_cache_map',
		default = function() return (require('scripts/cache_map').findKey()) or 'm' end,
		name = { 'Plan des caches (Vagues)', 'Cache map (Waves)' } },
	{ id = 'guideMap', command = 'ds_guide_map',
		default = function() return letter(require('scripts/guide_hud').KEYS) end,
		name = { 'Carte d’ensemble (ANTIDOTE)', 'Overview map (ANTIDOTE)' } },
	{ id = 'sniper', command = 'ds_sniper_shot', default = function() return 'i' end,
		name = { 'Steve : retirer les marques', 'Steve: clear the marks' } },
	{ id = 'sniperFire', command = 'ds_sniper_fire', default = function() return 'k' end,
		name = { 'Steve : abattre les cibles marquées', 'Steve: take down marked targets' } },
}

local function find(id)
	for _, entry in ipairs(mod_keys.LIST) do
		if entry.id == id then return entry end
	end
end

--- La touche choisie par le joueur, ou nil (jamais attribuée, ou effacée).
function mod_keys.bound(id)
	local entry = find(id)
	local ok, key = pcall(function() return keyBinding:getCommandKey(entry.command) end)
	return ok and key or nil
end

function mod_keys.current(id)
	local bound = mod_keys.bound(id)
	if bound then return bound end
	local ok, key = pcall(find(id).default)
	return ok and key or nil
end

local function plain(key)
	if type(key) ~= 'string' then return key end
	return (key:gsub('%-keyboard$', ''))
end

--- @param default touche d'origine déjà connue de l'appelant (facultatif)
function mod_keys.matches(id, pressed, default)
	local key = mod_keys.bound(id) or default or mod_keys.current(id)
	return key ~= nil and plain(key) == plain(pressed)
end

function mod_keys.name(key) return help_card.key(key) end

function mod_keys.label(id) return help_card.key(mod_keys.current(id)) end

return mod_keys
