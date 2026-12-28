-- DRONE : l'objet « Drone » de l'inventaire (emplacement gadget), sa sauvegarde et sa
-- présence dans les menus d'équipement. Données sur gadget_base ; animations du bruiteur.
local controller = require('scripts/controller')
local rules = require('scripts/rules')
local texts = require('localization/texts')
local gadget = {}

gadget.ID = controller.ID
gadget.SHEET = 'textures/drone_icons'
-- Cartes de Dead Signal qui distribuent leur propre choix d'armes sans argent.
gadget.FREE_MAPS = { antidote = true, quarantine = true }

local function log(msg) print('[DRONE] ' .. tostring(msg)) end

local function attempt(label, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then log(label .. ' : ' .. tostring(err)) end
	return ok
end

function gadget.data()
	local model = weapons.registeredByID.noisemaker
	local data = {
		id = gadget.ID,
		name = _T('MODDRONE_NAME', texts.en.MODDRONE_NAME),
		unknownName = _T('MODDRONE_NAME', texts.en.MODDRONE_NAME),
		trivia = _T('MODDRONE_TRIVIA', texts.en.MODDRONE_TRIVIA),
		type = weapons.TYPES.GADGET,
		category = weapons.CATEGORIES.MISC,
		keyType = model.keyType,
		NPC = false, RANDOM_VALID = false,
		price = 1200,
		ammoType = 'unused', magSize = 0, maxMags = 0, maxAmmo = 0, ammoOnGive = 0,
		chamberAmount = 0, shotDelay = 0.5,
		noiseRadius = 0, noiseChange = weapons.NOISE_CHANGE.MISC, slowdown = weapons.SLOWDOWN_CHANGE.MISC,
		meleeTiming = weapons.MELEE.BASE,
		firemodes = model.firemodes,
		config = model.config,
		-- Jamais vide : le menu lit la hauteur du dernier élément (plantage « lastElem »).
		-- Les deux mêmes que la trousse de soin du jeu.
		loadoutStats = { weapons.STAT_IDS.NOISECHANGE, weapons.STAT_IDS.SLOWDOWN },
		showCrosshair = false, hideCrosshair = true, showAmmoTypePrompt = false,
		concealable = true, ignoreAimObjects = true, compareStats = false, suspicious = false,
		deploySound = false, deployFoley = 'deploy_pistol',
		emptySound = 'dryfire_rifle', dropSound = 'weapon_drop_small', pickupSound = 'pickup_pistol',
		meleeImpactSound = 'melee_hit_rifle_stock',
		selectSound = 'loadout_select_gadget', deselectSound = 'loadout_deselect_gadget',
		uiIcon = 'hud_wep_mod_drone_active',
		uiIconInactive = 'hud_wep_mod_drone_inactive',
		uiIconIdle = 'hud_wep_mod_drone_idle',
		worldSprite = 'world_mod_drone', worldScale = model.worldScale,
		ammoDisplayClass = 'HUDAmmoChargeDisplay',
	}
	local original = weapons.registeredByID.gadget_base
	local function base(name, self, ...)
		local method = original[name]
		if method then return method(self, ...) end
	end
	-- Affichage de l'inventaire : la batterie en jauge, en chiffre les charges de la capacité
	-- choisie (les cartouches quand elle n'en a pas).
	data.getChargePercentage = function()
		local d = controller.state.drone
		return d and d.battery / 120 or 1
	end
	data.getReserveText = function()
		local d = controller.state.drone
		return tostring(d and (rules.left(d) or d.ammo) or 6)
	end
	data.getMagText = data.getReserveText
	data.getMagTextMenu = function() return '' end
	-- « Tirer » avec l'objet en main : même effet que la touche du drone.
	data.fire = function(self)
		if self.owner and self.owner.PLAYER then controller.enter() end
	end
	data.onRightClick = function() end
	-- Le jeu lit ici les réglages d'arme à feu (config.player.handling), absents d'un gadget :
	-- la fiche plantait à la sélection. Vide, comme la trousse de soin.
	data.setupVariables = function() end
	data.canDrop = function() return false end
	data.save = function(self, ...)
		local saved = base('save', self, ...) or {}
		-- Mod retiré, l'objet est relu comme un SF19 (weapons:instantiate) : qu'il garde
		-- son 9 mm, pas la munition factice du gadget.
		saved.ammoType, saved.ammoTypeSwitch = nil, nil
		if self.owner and self.owner.PLAYER then saved.drone = controller.save() end
		return saved
	end
	data.load = function(self, saved, ...)
		base('load', self, saved, ...)
		if saved and saved.drone then controller.load(saved.drone) end
	end
	return data
end

local function isDrone(entry)
	if type(entry) == 'table' then return entry.id == gadget.ID end
	return entry == gadget.ID
end

--- Liste d'armes du menu, avec le drone ajouté aux gadgets (copie : rien n'est modifié).
function gadget.withDrone(list)
	local copy = {}
	for category, entries in pairs(list) do copy[category] = entries end
	local key = weapons.TYPES.GADGET
	local gadgets, listed = {}, false
	for _, entry in ipairs(copy[key] or {}) do
		gadgets[#gadgets + 1] = entry
		listed = listed or isDrone(entry)
	end
	if not listed then
		local sample = gadgets[1]
		if sample == nil then
			for _, entries in pairs(list) do sample = sample or entries[1] end
		end
		gadgets[#gadgets + 1] = type(sample) == 'table' and weapons.registeredByID[gadget.ID] or gadget.ID
	end
	copy[key] = gadgets
	return copy
end

--- Le menu peut-il montrer le drone ? Sans statistiques il planterait le jeu.
function gadget.menuReady()
	local ok, ready = pcall(function()
		local weapon = weapons.registeredByID[gadget.ID]
		local stats = weapon.getLoadoutStatList and weapon:getLoadoutStatList() or weapon.loadoutStats
		return stats ~= nil and stats[1] ~= nil
	end)
	return ok and ready == true
end

--- Construit le menu, le drone ajouté à la liste de la campagne le temps de l'appel.
local function build(create, menu, offer, ...)
	local campaign = game.campaign
	local own, restore
	if offer then
		attempt('menu', function()
			local w = game.worldObject
			local free = w and w.getMapID and gadget.FREE_MAPS[w:getMapID()]
			if free or (w and not campaign) then w:setWeaponOverride(gadget.ID, true) end
			if campaign and campaign.getLoadoutWeaponList then
				local getter = campaign.getLoadoutWeaponList
				own, restore = rawget(campaign, 'getLoadoutWeaponList'), true
				campaign.getLoadoutWeaponList = function(c, ...)
					local list = getter(c, ...)
					if not list then return list end
					local ok, with = pcall(gadget.withDrone, list)
					return ok and with or list
				end
			end
		end)
	end
	local ok, a, b = pcall(create, menu, ...)
	if restore then campaign.getLoadoutWeaponList = own end
	return ok, a, b
end

--- D'autres mods (Dead Signal sur ses cartes) prêtent à la campagne une liste filtrée le
-- temps de construire le menu. On enveloppe la construction : le drone y reste proposé,
-- sans toucher à leurs fichiers, quel que soit l'ordre de chargement. Si la construction
-- échoue avec le drone, elle est refaite sans lui : le jeu ne plante pas à cause du mod.
function gadget.hookMenu()
	local menu = loadoutSelectionMenu
	if not (menu and menu.createLoadoutMenu) or menu.modDroneHooked then return end
	menu.modDroneHooked = true
	local create = menu.createLoadoutMenu
	menu.createLoadoutMenu = function(self, ...)
		local offer = not gadget.broken and gadget.menuReady()
		local ok, a, b = build(create, self, offer, ...)
		if ok then return a, b end
		if offer then
			gadget.broken = true
			log('menu d’équipement refait sans le drone : ' .. tostring(a))
			-- Ce que la construction interrompue a laissé.
			if self._removeLoadoutFrame then attempt('menu', self._removeLoadoutFrame, self) end
			ok, a, b = build(create, self, false, ...)
			if ok then return a, b end
		end
		error(a, 0) -- l'erreur ne vient pas du drone : comme sans le mod
	end
end

local function campaigns()
	for _, name in ipairs({ 'base', 'intravenous2' }) do
		attempt('campagne ' .. name, function()
			local campaign = game.getCampaignData(name)
			if not campaign then return end
			-- intravenous2 hérite de la liste de base et l'ajout ne vérifie rien.
			for _, entry in ipairs(campaign:getLoadoutWeaponList()[weapons.TYPES.GADGET] or {}) do
				if isDrone(entry) then return campaign:addLockedWeapon(gadget.ID) end
			end
			campaign:addLoadoutWeapon(weapons.TYPES.GADGET, gadget.ID)
			campaign:addLockedWeapon(gadget.ID)
		end)
	end
end

function gadget.install()
	if weapons.registeredByID[gadget.ID] then return true end
	attempt('textures', function() spritesheetParser:parse(gadget.SHEET) end)
	if not attempt('objet', function() weapons:register(gadget.data(), 'gadget_base') end) then
		return false
	end
	campaigns()
	attempt('menu d’équipement', gadget.hookMenu)
	return true
end

return gadget
