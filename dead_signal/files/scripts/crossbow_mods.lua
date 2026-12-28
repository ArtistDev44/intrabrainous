-- DEAD SIGNAL — modifications de l'arbalète, dans le système du jeu : écran de
-- personnalisation, préréglages, sauvegarde. Rien n'est réécrit ici, on enregistre des
-- accessoires (weapons.registerWeaponMod) et des emplacements (weapons.addModHeader).
--
-- API prouvée dans _reference/api_dump/game/weapons : un accessoire multiplie les
-- statistiques listées dans valueMods (« + » : ajoute), apply/remove accompagnent sa pose.
-- valueMods n'accepte QUE les statistiques que weapon_mod.lua sait afficher : une autre
-- plante à l'enregistrement (tri sur statDescriptions[...].weight).
-- reloadSpeedMultiplier est un multiplicateur de durée : négatif = plus rapide.
local mods = {}

-- Emplacements : « sight » et « stock » sont ceux du jeu, les trois autres ont leur icône
-- (ds_xbow_slot_*), au format des siennes.
local HEADERS = {
	{ id = 'ds_xbow_string', key = 'STRING', en = 'String', fr = 'Corde',
		sound = 'weapon_mod_spring', icon = 'string' },
	{ id = 'ds_xbow_limbs', key = 'LIMBS', en = 'Limbs', fr = 'Branches',
		sound = 'weapon_mod_internal', icon = 'limbs' },
	{ id = 'ds_xbow_bolts', key = 'BOLTS', en = 'Bolts', fr = 'Carreaux',
		sound = 'weapon_mod_magazine', icon = 'bolts' },
}

mods.SLOTS = { 'sight', 'ds_xbow_string', 'ds_xbow_limbs', 'stock', 'ds_xbow_bolts' }

-- Sprites (tools/generate_crossbow.py) : hud_<id>_active / _inactive / _hover pour le menu
-- (l'arbalète entière, la pièce en clair, comme les vignettes du jeu), et <id> posé sur
-- l'arbalète en main, au même point d'ancrage qu'elle.
--
-- Arme montée : c'est le jeu qui compose son icône (équipement et affichage en jeu) à partir
-- des mêmes vignettes (weapon.lua, _prepareWeaponIcon). Il ne garde que les pixels aux
-- teintes « survol » de la pièce (b72626, e77428) et retire ceux de l'arme qu'une vignette
-- ne dessine plus. Les vignettes doivent donc avoir le cadre de l'icône de l'arme.
mods.LIST = {
	{ id = 'ds_xbow_reddot', slot = 'sight', price = 600,
		en = { 'Red dot', 'A small open sight: quicker to settle, steadier while moving.' },
		fr = { 'Point rouge', 'Petit viseur ouvert : visée plus prompte, plus stable en marchant.' },
		values = { { 'spread', -0.1 }, { 'focusSpreadSpeed', 0.2 }, { 'spreadVelocityIncrease', -0.15 },
			{ 'lookSpreadMax', -0.1 }, { 'slowdown', 0.002, '+' } } },
	{ id = 'ds_xbow_scope', slot = 'sight', price = 1100,
		en = { 'Hunting scope', 'Sees far and groups tight, but is slow to settle and clumsy up close.' },
		fr = { 'Lunette de chasse', 'Voit loin et groupe serré, mais lente à caler et gênante de près.' },
		values = { { 'spread', -0.35 }, { 'cameraZoomMultAim', 0.35, '+' }, { 'focusSpreadSpeed', -0.2 },
			{ 'spreadVelocityIncrease', 0.2 }, { 'lookSpreadMax', 0.4 }, { 'slowdown', 0.004, '+' } } },

	{ id = 'ds_xbow_heavy_string', slot = 'ds_xbow_string', price = 500,
		en = { 'Heavy string', 'Hits harder and flies faster. Louder, and harder to draw.' },
		fr = { 'Corde renforcée', 'Frappe plus fort et plus vite. Plus bruyante et plus dure à tendre.' },
		values = { { 'damage', 0.15 }, { 'bulletSpeed', 0.2 }, { 'reloadSpeedMultiplier', 0.2 },
			{ 'noiseRadius', 0.15 } } },
	{ id = 'ds_xbow_dampers', slot = 'ds_xbow_string', price = 400,
		en = { 'String dampers', 'Rubber stops that swallow the snap of the string.' },
		fr = { 'Amortisseurs de corde', 'Des butées qui étouffent le claquement de la corde.' },
		values = { { 'noiseRadius', -0.35 }, { 'bulletSpeed', -0.1 } } },

	{ id = 'ds_xbow_cam_limbs', slot = 'ds_xbow_limbs', price = 900,
		en = { 'Cam limbs', 'Pulleys do part of the work: much faster to redraw, a little weaker.' },
		fr = { 'Branches à poulies', 'Les poulies font une part de l’effort : bien plus vite retendue, un peu moins forte.' },
		values = { { 'reloadSpeedMultiplier', -0.25 }, { 'damage', -0.1 }, { 'slowdown', 0.003, '+' } } },
	{ id = 'ds_xbow_composite_limbs', slot = 'ds_xbow_limbs', price = 900,
		en = { 'Composite limbs', 'Stiffer limbs: a flatter, piercing shot, a bit louder.' },
		fr = { 'Branches composites', 'Plus raides : un tir tendu et perforant, un peu plus bruyant.' },
		values = { { 'bulletSpeed', 0.15 }, { 'armorPenetration', 1, '+' }, { 'shotDeviation', -0.2 },
			{ 'noiseRadius', 0.1 } } },

	{ id = 'ds_xbow_padded_stock', slot = 'stock', price = 300,
		en = { 'Padded stock', 'Settles against the shoulder and recovers aim sooner.' },
		fr = { 'Crosse rembourrée', 'Bien calée à l’épaule, la visée revient plus tôt.' },
		values = { { 'maxSpreadIncrease', -0.25 }, { 'spreadPerShot', -0.1 }, { 'spreadDecrease', 0.25 },
			{ 'slowdown', 0.002, '+' } } },
	{ id = 'ds_xbow_skeleton_stock', slot = 'stock', price = 400,
		en = { 'Skeleton stock', 'Light and quiet on the move, less steady.' },
		fr = { 'Crosse squelette', 'Légère et discrète en marchant, moins stable.' },
		values = { { 'slowdown', -0.006, '+' }, { 'noiseChange', -0.03, '+' }, { 'spread', 0.15 },
			{ 'spreadVelocityIncrease', -0.15 } } },

	-- breakChance : part des carreaux brisés contre un mur (scripts/crossbow.lua).
	{ id = 'ds_xbow_broadhead', slot = 'ds_xbow_bolts', price = 400, breakChance = 0.4,
		en = { 'Broadhead bolts', 'Wide blades: deadlier on flesh, poor against armor, often lost on walls.' },
		fr = { 'Carreaux à large pointe', 'Larges lames : terribles sur la chair, faibles sur les gilets, souvent brisés sur les murs.' },
		values = { { 'damage', 0.2 }, { 'armorPenetration', -1, '+' }, { 'bulletSpeed', -0.15 } } },
	{ id = 'ds_xbow_steel_bolts', slot = 'ds_xbow_bolts', price = 700, breakChance = 0.05,
		en = { 'Steel bolts', 'Heavy shafts that go through vests and almost never break.' },
		fr = { 'Carreaux en acier', 'Fûts lourds qui passent les gilets et ne cassent presque jamais.' },
		values = { { 'armorPenetration', 1, '+' }, { 'bulletSpeed', -0.1 } } },
}

mods.BY_ID = {}
for _, mod in ipairs(mods.LIST) do mods.BY_ID[mod.id] = mod end

local function texts()
	for _, language in ipairs({ 'en', 'fr' }) do
		local bulk = {}
		for _, header in ipairs(HEADERS) do
			bulk['WEAPON_MOD_HEADER_DS_XBOW_' .. header.key] = header[language]
		end
		for _, mod in ipairs(mods.LIST) do
			local key = 'WEAPON_MOD_' .. string.upper(mod.id)
			bulk[key], bulk[key .. '_DESC'] = mod[language][1], mod[language][2]
		end
		translation.addBulk(language, bulk)
	end
end

--- Sur les cartes du mod on ne gagne pas d'argent : ses accessoires y sont offerts
-- (scripts/equipment.lua pose dsFreeMods tant que son menu est ouvert). Ailleurs le
-- jeu les fait payer, comme les siens.
local function getPrice(self)
	if loadoutSelectionMenu and loadoutSelectionMenu.dsFreeMods then return 0 end
	return self.price
end

-- « Offert » veut dire posable au clic : sinon le jeu exige d'abord la touche d'achat,
-- même à prix nul.
local function getIsUnlocked(self, ...)
	if loadoutSelectionMenu and loadoutSelectionMenu.dsFreeMods then return true end
	return weapons.registeredModsByID.base_weapon_mod.getIsUnlocked(self, ...)
end

-- Une vignette manquante planterait la composition du jeu : sans elle, l'arme reste nue.
local function getUseInIconRender(self)
	local quads = quadLoader.allQuads
	local name = 'hud_' .. self.id .. '_'
	return (quads[name .. 'active'] and quads[name .. 'inactive'] and quads[name .. 'hover']) ~= nil
end

local function register(spec)
	local key = 'WEAPON_MOD_' .. string.upper(spec.id)
	local mod = {
		id = spec.id,
		name = _T(key, spec.en[1]),
		nameFull = _T(key, spec.en[1]),
		-- Une liste de lignes {texte, favorable}, pas une chaîne : buildText les parcourt une
		-- à une (une chaîne plantait à l'ouverture de l'écran de modification).
		description = { { _T(key .. '_DESC', spec.en[2]), true } },
		price = spec.price,
		universalUnlock = false,
		countForGunSchizo = false,
		-- Sans icône propre, le jeu dessine celle d'un pistolet HS2000.
		icon = 'hud_' .. spec.id .. '_active',
		iconInactive = 'hud_' .. spec.id .. '_inactive',
		useInIconRender = true,
		getUseInIconRender = getUseInIconRender,
		valueMods = spec.values,
		getPrice = getPrice,
		getIsUnlocked = getIsUnlocked,
	}
	if spec.breakChance then
		mod.apply = function(_, weapon) weapon.dsBreakChance = spec.breakChance end
		mod.remove = function(_, weapon) weapon.dsBreakChance = nil end
	end
	weapons.registerWeaponMod(mod, 'base_weapon_mod')
end

--- modIcons de l'arme, comme ceux des armes du jeu : sans eux le survol garderait la
-- teinte « au repos » (weapon_mod:getIconHover).
function mods.icons()
	local icons = {}
	for _, mod in ipairs(mods.LIST) do
		local quad = 'hud_' .. mod.id .. '_'
		icons[mod.id] = { active = quad .. 'active', idle = quad .. 'inactive', hover = quad .. 'hover' }
	end
	return icons
end

--- Enregistre emplacements et accessoires, rend la liste selectableMods de l'arme.
-- À appeler avant weapons:register de l'arbalète.
function mods.install()
	texts()
	for i, header in ipairs(HEADERS) do
		if not weapons.getModHeader(header.id) then
			local icon = 'ds_xbow_slot_' .. header.icon .. '_'
			weapons.addModHeader(header.id, _T('WEAPON_MOD_HEADER_DS_XBOW_' .. header.key, header.en),
				header.sound, icon .. 'active', icon .. 'idle', icon .. 'active', 20 + i)
		end
	end
	for _, spec in ipairs(mods.LIST) do
		if not weapons.registeredModsByID[spec.id] then register(spec) end
	end
	local selectable = {}
	for _, slot in ipairs(mods.SLOTS) do
		local ids = {}
		for _, spec in ipairs(mods.LIST) do
			if spec.slot == slot then ids[#ids + 1] = spec.id end
		end
		selectable[#selectable + 1] = { header = weapons.getModHeader(slot), mods = ids }
	end
	return selectable
end

return mods
