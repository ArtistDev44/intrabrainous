-- DEAD SIGNAL — les réglages du joueur (Options > Commandes : scripts/options_menu.lua).
--
--   settings.get(id)      -> la valeur choisie ('souvent', 'normal'...)
--   settings.cycle(id)    -> passe à la suivante, enregistre, la renvoie
--   settings.scale(nom)   -> le multiplicateur que le jeu applique
--   settings.biteSlower() -> 1, 2 ou 4 (délais entre morsures) ; nil : jamais
--
-- Les valeurs par défaut valent 1 partout : le mod se comporte comme sans réglages.
-- Enregistrées dans les préférences de mods (mod_settings.cfg) par scripts/run_report.lua.
-- Illisible ou non enregistrable : la valeur vaut pour la session, rien ne plante.
local settings = {}

-- Dans l'ordre de l'onglet. when : quand le réglage prend effet.
settings.LIST = {
	{ id = 'morsures', default = 'souvent', values = { 'jamais', 'rare', 'normal', 'souvent' }, when = 'now' },
	{ id = 'gore', default = 'normal', values = { 'reduit', 'normal', 'fort' }, when = 'now' },
	{ id = 'nombre', default = 'normal', values = { 'moins', 'normal', 'plus' }, when = 'next' },
	{ id = 'vagues', default = 'normal', values = { 'facile', 'normal', 'difficile' }, when = 'spawn' },
	{ id = 'base', default = 'normal', values = { 'faibles', 'normal', 'forts' }, when = 'now' },
	{ id = 'traque', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'ouie', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'dormeurs', default = 'normal', values = { 'aucun', 'normal', 'beaucoup' }, when = 'newGame' },
	{ id = 'champignons', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'feu', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'lueurs', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'spores', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'mycelium', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'cadavres', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'reveils', default = 'oui', values = { 'non', 'oui' }, when = 'now' },
	{ id = 'visiere', default = 'normal', values = { 'doux', 'normal' }, when = 'now' },
	-- Le début guidé (scripts/first_steps.lua) : « fait » dès qu'il a été proposé.
	-- SOURDINE, chapitre par chapitre (scripts/sourdine_progress.lua). « jeu » : celle de la partie.
	{ id = 'sourdineun', default = 'jeu', values = { 'jeu', 'facile', 'normal', 'difficile' }, when = 'scene' },
	{ id = 'sourdinedeux', default = 'jeu', values = { 'jeu', 'facile', 'normal', 'difficile' }, when = 'scene' },
	{ id = 'sourdinetrois', default = 'jeu', values = { 'jeu', 'facile', 'normal', 'difficile' }, when = 'scene' },
	{ id = 'guide', default = 'propose', values = { 'propose', 'fait' }, when = 'newGame' },
}

local BITE = { rare = 4, normal = 2, souvent = 1 }

-- nom -> { réglage, valeur -> multiplicateur (absente : 1) }
local SCALES = {
	amputations = { 'gore', { reduit = 0, fort = 1.6 } },
	blood = { 'gore', { reduit = 0.25, fort = 1.5 } },
	count = { 'nombre', { moins = 0.6, plus = 1.5 } },
	alive = { 'nombre', { moins = 0.75, plus = 1.2 } },
	waveHealth = { 'vagues', { facile = 0.75, difficile = 1.3 } },
	waveDamage = { 'vagues', { facile = 0.7, difficile = 1.3 } },
	baseDamage = { 'base', { faibles = 0.5, forts = 1.6 } },
	slumber = { 'dormeurs', { aucun = 0, beaucoup = 1.7 } },
}

local chosen = {} -- id -> valeur lue ou choisie
local storage

local gameStorage = {
	read = function(id) return require('scripts/run_report').readSetting(id) end,
	write = function(id, value) require('scripts/run_report').writeSetting(id, value) end,
}

local function find(id)
	for _, entry in ipairs(settings.LIST) do
		if entry.id == id then return entry end
	end
end

local function indexOf(entry, value)
	for i, v in ipairs(entry.values) do
		if v == value then return i end
	end
end

--- Pour les tests : deps.storage { read(id), write(id, valeur) }. Oublie les valeurs lues.
function settings.reset(deps)
	storage, chosen = deps and deps.storage or nil, {}
end

function settings.get(id)
	local entry = find(id)
	if not entry then return nil end
	if chosen[id] then return chosen[id] end
	-- Avant que le jeu fournisse ses préférences : la valeur par défaut, sans la retenir.
	if not storage and not configLoader then return entry.default end
	local ok, value = pcall((storage or gameStorage).read, id)
	chosen[id] = ok and indexOf(entry, value) and value or entry.default
	return chosen[id]
end

function settings.set(id, value)
	local entry = find(id)
	if not (entry and indexOf(entry, value)) then return false end
	chosen[id] = value
	local ok, err = pcall((storage or gameStorage).write, id, value)
	if not ok then print('[DS] réglage ' .. id .. ' non enregistré : ' .. tostring(err)) end
	return true
end

function settings.cycle(id)
	local entry = find(id)
	if not entry then return nil end
	local value = entry.values[indexOf(entry, settings.get(id)) % #entry.values + 1]
	settings.set(id, value)
	return value
end

function settings.scale(name)
	local spec = SCALES[name]
	if not spec then return 1 end
	return spec[2][settings.get(spec[1])] or 1
end

function settings.biteSlower()
	return BITE[settings.get('morsures')]
end

return settings
