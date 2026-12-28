-- DEAD SIGNAL — le joueur choisit son équipement au début d'ANTIDOTE et de QUARANTAINE,
-- avec le menu d'équipement du jeu.
--
-- Pourquoi le mod l'ouvre lui-même : le jeu ne le fait que si la carte porte
-- loadoutOnLevelStart (world.lua:5550 et world:reset), qu'ANTIDOTE n'a pas et que
-- QUARANTAINE met à false ; et il s'ouvrirait alors sous l'écran d'introduction, avec
-- toutes les armes de la campagne.
--
-- API du jeu, prouvée dans _reference/api_dump/game :
--   loadout_selection_menu.lua : 1045 createLoadoutMenu (fige la partie, puis
--     initLoadoutSlots(self.loadedLoadout)) ; 308 initLoadoutSlots (une case à false
--     reste vide) ; 1483 cancel ; 1501 closeAndGiveLoadout -> 1515 giveLoadoutToPlayer
--     (retire TOUTES les armes et munitions avant de donner le choix) ;
--   createLoadoutMenu : la liste proposée est campaign:getLoadoutWeaponList(), sinon
--     tout weapons.registeredByType ;
--   world.lua:4118 setWeaponOverride(id, true) : game.getWeaponUnlocked (playthrough_record
--     .lua:124) rend alors l'arme libre, sans argent ni déblocage de campagne.
--     Ne pas confondre avec applyWeaponOverride (4154), qui attend { id, état }.
local equipment = {}

local bonus_window = require('scripts/bonus_window')
local intro = require('scripts/intro')
local log = require('scripts/log')

equipment.MAPS = { antidote = true, quarantine = true, quarantine_usine = true }

-- Armes civiles ou de service. Fusils d'assaut, pistolets-mitrailleurs, tir automatique
-- et grenades militaires restent des trouvailles. Pistolets en 9x19 et fusils en 12G
-- seulement : ce sont les munitions que le mod fait trouver (config.ammo).
equipment.PISTOLS = { 'p320', 'sf19', 'p89' } -- le premier : arme par défaut
equipment.SHOTGUNS = { 'remington_870', 'sawn_off_shotgun' }
equipment.GADGETS = { 'medkit', 'painkillers', 'noisemaker', 'molotov', 'throwing_knife' }
equipment.BOWS = { 'ds_crossbow' } -- scripts/crossbow.lua ; carreaux récupérables
equipment.FIREARMS = { 'p320', 'sf19', 'p89', 'remington_870', 'sawn_off_shotgun', 'ds_crossbow' }

local allowed = {}
for _, list in ipairs({ equipment.PISTOLS, equipment.SHOTGUNS, equipment.BOWS, equipment.GADGETS }) do
	for _, id in ipairs(list) do allowed[id] = true end
end

local verdicts = setmetatable({}, { __mode = 'k' }) -- monde -> vrai s'il vient d'une sauvegarde
local pending = false
local opened = nil -- { before = { armes tenues à l'ouverture } }

local function dlog(msg) log.write('[equipement] ' .. tostring(msg)) end

--- À chaque chargement et redémarrage. Une mort garde le même monde : une partie neuve
-- repropose le choix (la mémoire de début de niveau date d'avant lui), une partie reprise
-- d'une sauvegarde garde ses armes.
-- @param resumed vrai si la partie vient d'une sauvegarde
-- @param introSeen l'introduction est déjà notée ; ne compte qu'à la première vue du monde
-- (après une mort sur une partie neuve elle l'est aussi, et le choix doit revenir)
function equipment.request(world, resumed, introSeen)
	if verdicts[world] == nil then verdicts[world] = (resumed or introSeen) and true or false end
	if resumed then verdicts[world] = true end
	pending = not verdicts[world]
end

function equipment.isOpen() return opened ~= nil end

--- Le joueur tient-il déjà une arme à feu (ou l'arbalète) du menu ?
function equipment.carries(player)
	for _, id in ipairs(equipment.FIREARMS) do
		local ok, weapon = pcall(player.getWeaponByID, player, id)
		if ok and weapon then return true end
	end
	return false
end

--- Ferme sans rien donner (la partie est rendue) et oublie la demande en cours.
function equipment.stop()
	pending = false
	local state = opened
	opened = nil
	if loadoutSelectionMenu then loadoutSelectionMenu.dsFreeMods = nil end
	if not state or not (loadoutSelectionMenu and loadoutSelectionMenu.loadoutMenuOpen) then return end
	-- cancel() tue presetDescbox sans la vérifier : absente si l'ouverture a échoué.
	loadoutSelectionMenu.presetDescbox = loadoutSelectionMenu.presetDescbox or { kill = function() end }
	local ok, err = pcall(loadoutSelectionMenu.cancel, loadoutSelectionMenu)
	if not ok then dlog('fermeture ERREUR : ' .. tostring(err)) end
end

local function idOf(entry)
	if type(entry) == 'string' then return entry end
	if type(entry) ~= 'table' then return nil end
	return entry.id or entry.getID and entry:getID()
end

--- Les catégories du jeu, réduites à nos armes. Toutes restent présentes, même vides :
-- le menu les parcourt sans vérifier.
local function weaponList()
	local list = {}
	for category, entries in pairs(weapons.registeredByType) do
		list[category] = {}
		for _, entry in ipairs(entries) do
			if allowed[idOf(entry)] then table.insert(list[category], entry) end
		end
	end
	return list
end

--- Cases à l'ouverture : le choix précédent s'il est permis, sinon le P320 seul. Sans
-- cela le jeu propose les armes de départ de Sean (mini Uzi, VP9).
local function preset(previous)
	local slots = { armor = previous and previous.armor, mods = previous and previous.mods,
		ammo = previous and previous.ammo }
	local data = loadoutSelectionMenu:getLoadoutSlotData()
	local pistol = equipment.PISTOLS[1]
	local pistolType = weapons:getData(pistol):getType()
	local index = 0
	for _, entry in ipairs(data) do
		for _ = 1, entry[2] do
			index = index + 1
			local kept = previous and previous[index]
			if kept == false or allowed[kept] then
				slots[index] = kept
			elseif entry[1] == pistolType and pistol then
				slots[index], pistol = pistol, nil
			else
				slots[index] = false
			end
		end
	end
	return slots
end

local function held(player)
	local list = {}
	for id in pairs(allowed) do
		local ok, weapon = pcall(player.getWeaponByID, player, id)
		if ok and weapon then list[id] = weapon end
	end
	return list
end

local function open()
	local player = getPlayerActor()
	if not player then return end
	for id in pairs(allowed) do game.worldObject:setWeaponOverride(id, true) end
	loadoutSelectionMenu.loadedLoadout = preset(loadoutSelectionMenu.loadedLoadout)
	opened = { before = held(player) }
	-- La liste est prêtée à la campagne le temps de construire le menu, puis rendue.
	local campaign, list = game.campaign, weaponList()
	local target = campaign or {}
	local own = rawget(target, 'getLoadoutWeaponList')
	target.getLoadoutWeaponList = function() return list end
	if not campaign then game.campaign = target end
	-- Pas d'argent sur ces cartes : les accessoires de l'arbalète y sont offerts.
	loadoutSelectionMenu.dsFreeMods = true
	local ok, err = pcall(loadoutSelectionMenu.createLoadoutMenu, loadoutSelectionMenu)
	target.getLoadoutWeaponList = own
	if not campaign then game.campaign = nil end
	if not ok then error(err, 0) end
	dlog('menu ouvert')
end

--- Le choix a-t-il été validé ? Le jeu retire alors toutes les armes avant de donner.
local function confirmed(before)
	local now = held(getPlayerActor())
	for id, weapon in pairs(before) do
		if now[id] == weapon then return false end
	end
	return next(before) ~= nil or next(now) ~= nil
end

--- Une image de jeu : ouvre après l'introduction, puis rend le choix au mod.
-- @param onChosen appelé une fois, seulement si le joueur a validé
function equipment.update(onChosen)
	if not (pending or opened) or not loadoutSelectionMenu then return end
	local ok, err = pcall(function()
		if pending then
			if intro.isPending() or intro.isOpen() or not bonus_window.canOpen() then return end
			pending = false
			open()
		elseif not loadoutSelectionMenu.loadoutMenuOpen then
			local state = opened
			opened = nil
			loadoutSelectionMenu.dsFreeMods = nil
			if confirmed(state.before) then onChosen() end
		end
	end)
	if not ok then
		dlog('ERREUR, arme de départ conservée : ' .. tostring(err))
		equipment.stop()
	end
end

return equipment
