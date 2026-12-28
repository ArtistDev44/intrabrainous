-- DEAD SIGNAL — l'arbalète. Enregistrée par main.lua, mode zombie allumé ou non.
--
-- Arme « comme les autres » : weapons:register sur base_weapon, ammo.register pour le
-- carreau, proposée dans les campagnes du jeu et dans le menu d'équipement du mod.
-- Sprites et sons originaux : tools/generate_crossbow.py.
--
-- API du jeu, prouvée dans _reference/api_dump/game :
--   objects/bullet.lua : _onHitBullet, onHitSurface (671), makeInactive -> onBecomeInactive ;
--     objects/tazer_projectile.lua : objects.registerNew(classe, 'bullet') ;
--   weapons : setupBulletBuffer (3034), _createBullet (5421), setOwner (5877), save/load ;
--   actor : giveAmmo(id, quantité, …) -> reste, donné (objects/ammo_pickup.lua:134).
--
-- Les carreaux plantés ne sont PAS des objets du monde : une sauvegarde qui nommerait une
-- classe ou une munition du mod ne se rechargerait plus une fois le mod retiré. Ils vivent
-- ici, sont dessinés par priorityRenderer et suivent l'arbalète dans la sauvegarde (le jeu
-- ignore une arme inconnue, et ne relit que les munitions enregistrées).
local crossbow = {}
local crossbow_mods = require('scripts/crossbow_mods')

crossbow.ID = 'ds_crossbow'
crossbow.AMMO = 'ds_bolt'
crossbow.CLASS = 'ds_bolt'
crossbow.SHEET = 'textures/weapons/ds_crossbow'
crossbow.PICKUP_RADIUS = 22
crossbow.WALL_BREAK = 0.25  -- part des carreaux brisés contre un mur ; jamais dans un corps
crossbow.MAX_BOLTS = 40
crossbow.PRIORITY = -0.46   -- avant la composition du jeu, comme les planches

-- Voir le tableau comparatif du CHANGELOG. bulletSpeed, spreadPerShot, noiseRadius sont
-- convertis par le jeu à l'enregistrement (600 -> 1378 px/s, x1,5, x1,25).
crossbow.STATS = {
	price = 1800, magSize = 1, chamberAmount = 0, maxAmmo = 10, ammoOnGive = 6,
	damage = 95, damageMin = 70, rangeMin = 300, rangeMax = 1500,
	shotDelay = 0.6, rateOfFire = 100, bulletSpeed = 600, armorPenetration = 3,
	gibDamage = 0, spread = 2, spreadPerShot = 1, noiseRadius = 90, slowdown = 0.015,
	reload = 2.8,
	-- Dispersion : weapon.lua multiplie ces champs quand le joueur prend l'arme en main, et
	-- base_weapon ne les donne pas (plantage sur maxSpreadIncrease nil sans eux).
	spreadDelay = 0.7, spreadPerShotMultiplier = 1.5, maxSpreadIncrease = 8, spreadDecrease = 30,
	spreadVelocityIncrease = 26, spreadVelocityMax = 5, focusSpread = 0.7, focusSpreadSpeed = 2,
	shotDeviation = 0.2, lookSpreadReduceSpeed = 150, lookSpreadRestoreSpeed = 16,
	lookSpreadAngleMultiplier = 0.5, lookSpreadMax = 20,
}

local SOUNDS = 'sounds/weapons/'
local ANIMATIONS = { 'fire', 'reload', 'aim', 'takeItem', 'interact', 'walk', 'idle', 'melee' }

local state = { bolts = {}, flying = setmetatable({}, { __mode = 'k' }) }
crossbow.state = state

local function log(msg) print('[DS] arbalète : ' .. tostring(msg)) end

local function attempt(label, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then log(label .. ' : ' .. tostring(err)) end
	return ok
end

local function read(fn)
	local ok, value = pcall(fn)
	if ok then return value end
end

function crossbow.clear()
	state.bolts, state.world = {}, nil
	for bolt in pairs(state.flying) do state.flying[bolt] = nil end
end

-- ---------------------------------------------------------------------------
-- Carreaux plantés
-- ---------------------------------------------------------------------------

--- Plante un carreau en (x, y), pointe vers `angle` (radians). Sur un acteur, il le suit.
function crossbow.addBolt(x, y, angle, actorHit)
	local bolt = { x = x, y = y, angle = angle }
	if actorHit then
		local ok, ax, ay = pcall(actorHit.getCenter, actorHit)
		if ok and ax then bolt.actor, bolt.ox, bolt.oy = actorHit, x - ax, y - ay end
	end
	state.bolts[#state.bolts + 1] = bolt
	if #state.bolts > crossbow.MAX_BOLTS then table.remove(state.bolts, 1) end
	return bolt
end

local function follow(bolt)
	if not bolt.actor then return end
	local ok, ax, ay = pcall(bolt.actor.getCenter, bolt.actor)
	if ok and ax and bolt.actor._isValid ~= false then
		bolt.x, bolt.y = ax + bolt.ox, ay + bolt.oy
	else
		bolt.actor = nil
	end
end

--- Le joueur ramasse les carreaux sous ses pieds, tant que sa réserve n'est pas pleine.
function crossbow.pickUp(player)
	local ok, px, py = pcall(player.getCenter, player)
	if not ok or not px then return 0 end
	local taken = 0
	for i = #state.bolts, 1, -1 do
		local bolt = state.bolts[i]
		follow(bolt)
		if (bolt.x - px) ^ 2 + (bolt.y - py) ^ 2 <= crossbow.PICKUP_RADIUS ^ 2 then
			local done, _, given = pcall(player.giveAmmo, player, crossbow.AMMO, 1, false)
			if done and (tonumber(given) or 0) > 0 then
				table.remove(state.bolts, i)
				taken = taken + 1
			end
		end
	end
	if taken > 0 then pcall(function() sound:play('ds_xbow_nock') end) end
	return taken
end

local function saveBolts()
	local list = {}
	for _, bolt in ipairs(state.bolts) do
		follow(bolt)
		list[#list + 1] = { x = bolt.x, y = bolt.y, angle = bolt.angle }
	end
	return list
end

local function loadBolts(list)
	if type(list) ~= 'table' then return end
	crossbow.clear()
	for _, bolt in ipairs(list) do
		if bolt.x and bolt.y then crossbow.addBolt(bolt.x, bolt.y, bolt.angle or 0) end
	end
end

-- ---------------------------------------------------------------------------
-- Dessin : carreaux au sol et en vol, arc dans les mains
-- ---------------------------------------------------------------------------

local function sprite(name, x, y, angle, ox, oy)
	local image = quadLoader.allQuads[name]
	if image then
		love.graphics.draw(image.texture, image.quad, x, y, angle + math.pi / 2, 1, 1, ox, oy)
	end
end

-- Point du dessin en main (37x37, bordure comprise) posé 7 px derrière la bouche.
local HELD_X, HELD_Y = 18.5, 11

local function drawHeld(player)
	local weapon = player.getWeapon and player:getWeapon()
	if not weapon or weapon.id ~= crossbow.ID or player.dead then return end
	local degrees = player:getViewAngle()
	local x, y = weapon:getMuzzlePosition(degrees)
	local angle = math.rad(degrees)
	local hx, hy = x - math.cos(angle) * 7, y - math.sin(angle) * 7
	local loaded = (weapon.mag or 0) > 0
	sprite(loaded and 'ds_xbow_hand' or 'ds_xbow_hand_empty', hx, hy, angle, HELD_X, HELD_Y)
	-- Accessoires posés : des calques de la taille de l'arme, au même ancrage.
	for _, mod in ipairs(weapon.mods or {}) do
		local spec = crossbow_mods.BY_ID[mod.id]
		if spec and (loaded or spec.slot ~= 'ds_xbow_bolts') then
			-- Détendue, la corde est droite : ses accessoires ont un second dessin.
			local quad = spec.id
			if not loaded and spec.slot == 'ds_xbow_string' then quad = quad .. '_empty' end
			sprite(quad, hx, hy, angle, HELD_X, HELD_Y)
		end
	end
end

--- part : 'floor' (carreaux plantés), 'air' (en vol et en main), nil : tout.
function crossbow.draw(part)
	local world = game.worldObject
	if not world then return end
	if state.world and state.world ~= world then crossbow.clear() end
	state.world = world
	if read(function() return cutscene.state:getCutscene() end) then return end
	local player = getPlayerActor and getPlayerActor()
	if not player then return end
	crossbow.pickUp(player)
	local g = love.graphics
	local shader = g.getShader and g.getShader()
	g.setShader()
	g.setBlendMode('alpha', 'alphamultiply')
	g.setColor(255, 255, 255, 255)
	if part ~= 'air' then
		for _, bolt in ipairs(state.bolts) do
			sprite('ds_bolt_stuck', bolt.x, bolt.y, bolt.angle, 2.5, 3)
		end
	end
	if part == 'floor' then
		if shader then g.setShader(shader) end
		return
	end
	for bolt in pairs(state.flying) do
		local dx, dy = bolt.x - bolt.dsStartX, bolt.y - bolt.dsStartY
		if dx * dx + dy * dy > 16 then
			sprite('ds_bolt_flight', bolt.x, bolt.y, math.atan2(dy, dx), 2.5, 1)
		end
	end
	drawHeld(player)
	if shader then g.setShader(shader) end
end

local function painter(part)
	return {
		draw = function()
			if state.drawFailed then return end
			local ok, err = pcall(crossbow.draw, part)
			if not ok then
				state.drawFailed = true
				log('dessin impossible : ' .. tostring(err))
			end
		end,
	}
end
local renderObject, floorObject = painter('air'), painter('floor')

--- Sans effet si l'objet est déjà dans la liste de rendu.
function crossbow.attach()
	if not (priorityRenderer and priorityRenderer.add) then return end
	local base = tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
	attempt('priorityRenderer', priorityRenderer.add, priorityRenderer, renderObject,
		base + crossbow.PRIORITY)
	attempt('priorityRenderer', priorityRenderer.add, priorityRenderer, floorObject,
		require('scripts/world_layer').BODY)
end

-- ---------------------------------------------------------------------------
-- Projectile : une balle du jeu, lente, qui laisse son carreau où elle s'arrête
-- ---------------------------------------------------------------------------

local function boltClass()
	local class = { class = crossbow.CLASS, canSave = false, tracerActive = false,
		scaleX = 0.25, scaleY = 0.5 }
	local function base(name, self, ...)
		local method = class.baseClass[name]
		if method then return method(self, ...) end
	end
	-- Jamais dans une sauvegarde (objectBuffer:retrieve remet canSave à vrai).
	function class:setCanSave() self.canSave = false end
	function class:getDrawColor() return 120, 90, 55, 110 end
	function class:canRicochet() return false end
	function class:setWeapon(weapon)
		base('setWeapon', self, weapon)
		self.dsLive, self.dsActor, self.dsBroken = true, nil, false
		self.dsStartX, self.dsStartY = self.x, self.y
		self.dsBreakChance = weapon and weapon.dsBreakChance or crossbow.WALL_BREAK
		state.flying[self] = true
	end
	function class:onHitSurface(fixture, hit)
		local target = fixture and fixture:getUserData()
		self.dsBroken = not (target and target.NPC) and math.random() < (self.dsBreakChance or crossbow.WALL_BREAK)
		return base('onHitSurface', self, fixture, hit)
	end
	function class:_onHitBullet(target, hit)
		if target and target.NPC then self.dsActor, self.dsBroken = target, false end
		base('_onHitBullet', self, target, hit)
		if self.dsLive then self.dsActor = nil end -- il a traversé, il vole encore
	end
	function class:onBecomeInactive()
		if self.dsLive then
			self.dsLive, state.flying[self] = false, nil
			if not self.dsBroken then
				local angle = math.atan2(self.y - self.dsStartY, self.x - self.dsStartX)
				-- Recule de la paroi : le carreau reste ramassable.
				crossbow.addBolt(self.x - math.cos(angle) * 4, self.y - math.sin(angle) * 4,
					angle, self.dsActor)
			end
			self.dsActor = nil
		end
		return base('onBecomeInactive', self)
	end
	return class
end

local function bufferFor(world)
	if state.bufferWorld ~= world then
		state.buffer = objectBuffer.new(world)
		state.buffer:setObjectClass(crossbow.CLASS)
		state.bufferWorld = world
	end
	return state.buffer
end

-- ---------------------------------------------------------------------------
-- Enregistrement
-- ---------------------------------------------------------------------------

local function translations()
	local texts = require('localization/crossbow')
	for language, t in pairs(texts) do
		translation.addBulk(language, { WEAPON_DS_CROSSBOW = t[1], WEAPON_DS_CROSSBOW_TRIVIA = t[2],
			AMMO_DS_BOLT = t[3], AMMO_DS_BOLT_TRIVIA = t[4] })
	end
	return texts.en
end

local function sounds_()
	local effects = read(function() return sound.VOLUME_TYPES.EFFECTS end)
	register.newSoundData({ name = 'ds_xbow_fire', sound = { SOUNDS .. 'ds_xbow_fire.ogg' },
		soundType = 'static', fadeDistance = 200, maxDistance = 400, looping = false,
		volume = 0.45, pitchVariance = sounds.genericPitchVariance, volumeType = effects }, 4)
	for _, name in ipairs({ 'ds_xbow_draw', 'ds_xbow_nock', 'ds_xbow_latch' }) do
		sounds.registerReloadSound(name, { SOUNDS .. name .. '.ogg' })
	end
end

local function registerAmmo(en)
	ammo.register({
		id = crossbow.AMMO,
		power = 40,
		icon = 'caliber_ds_bolt',
		iconInactive = 'caliber_ds_bolt_idle',
		minimum = 3,
		limitID = ammo.makeLimitID(),
		regularAmmo = true,
		price = 0,
		display = _T('AMMO_DS_BOLT', en[3]),
		trivia = _T('AMMO_DS_BOLT_TRIVIA', en[4]),
		world = { box = 'ds_bolt_box', pile = 'ds_bolt_pile' },
	})
end

local function weaponData(en)
	local model = weapons.registeredByID.tranqrifle
	local stats, animations = crossbow.STATS, {}
	for _, name in ipairs(ANIMATIONS) do
		animations[name] = model.config.player.animations[name]
	end
	local data = {
		id = crossbow.ID,
		name = _T('WEAPON_DS_CROSSBOW', en[1]),
		unknownName = _T('WEAPON_DS_CROSSBOW', en[1]),
		trivia = _T('WEAPON_DS_CROSSBOW_TRIVIA', en[2]),
		type = weapons.TYPES.PRIMARY,
		category = weapons.CATEGORIES.MISC,
		keyType = model.keyType,
		ammoType = crossbow.AMMO,
		shots = 1,
		NPC = false,
		suppressed = true,
		noiseType = noise.SOUND_TYPES.GUNFIRE_SUPPRESSED,
		noiseTravelOverride = noise.TRAVEL_GUNFIRE_NOPOWDER,
		noiseChange = 0.05,
		firemodes = weapons.registeredByID.tazer.firemodes,
		shellOnFire = false,
		dropEmptyMags = false,
		showAmmoTypePrompt = false,
		ignoreAimObjects = true,
		useStagedReloads = true,
		stagedReloadsTrackEvent = model.stagedReloadsTrackEvent,
		stagedReloadEmptyFinishEvent = model.stagedReloadEmptyFinishEvent,
		spreadSkill = model.spreadSkill,
		shootSkillInc = model.shootSkillInc,
		shootSkillHitInc = model.shootSkillHitInc,
		reloadSkillInc = model.reloadSkillInc,
		config = { player = { animations = animations, handling = { reload = stats.reload } } },
		fireSound = 'ds_xbow_fire',
		fireSuppressedSound = 'ds_xbow_fire',
		boltPullSound = 'ds_xbow_draw',     -- la corde qu'on tend
		magInSound = 'ds_xbow_nock',        -- le carreau posé
		boltReleaseSound = 'ds_xbow_latch', -- retour à l'épaule
		magOutSound = 'ds_xbow_latch',
		magOutEmptySound = 'ds_xbow_latch',
		deploySound = { 'ds_xbow_latch' },
		-- Sans eux le jeu joue un son nil (tir à vide : plantage).
		emptySound = 'dryfire_rifle',
		dropSound = 'weapon_drop_small',
		pickupSound = 'pickup_pistol',
		meleeImpactSound = 'melee_hit_rifle_stock',
		uiIcon = 'hud_wep_ds_crossbow_active',
		uiIconInactive = 'hud_wep_ds_crossbow_inactive',
		uiIconIdle = 'hud_wep_ds_crossbow_idle',
		worldSprite = 'world_ds_crossbow',
		-- Sans elle, getWorldSpriteScale lit nil : plantage sur toute arbalète au sol.
		worldScale = model.worldScale,
	}
	for key, value in pairs(stats) do
		if key ~= 'reload' then data[key] = value end
	end

	local original = weapons.registeredByID.base_weapon
	local function base(name, self, ...)
		local method = original[name]
		if method then return method(self, ...) end
	end
	-- Ni flamme, ni lumière de départ, ni douille (shellOnFire).
	data.createMuzzleFlash = function() end
	data.emitMuzzleLight = function() end
	data.setupBulletBuffer = function(self) self.bulletBuffer = bufferFor(game.worldObject) end
	data.setOwner = function(self, owner)
		base('setOwner', self, owner)
		if owner and owner.PLAYER then crossbow.attach() end
	end
	data.save = function(self, ...)
		local saved = base('save', self, ...) or {}
		-- Mod retiré, une arbalète restée au sol est relue comme un SF19 (weapons:instantiate),
		-- puis setAmmoType('ds_bolt') planterait. Un seul carreau existe : inutile de le nommer.
		saved.ammoType, saved.ammoTypeSwitch = nil, nil
		if self.owner and self.owner.PLAYER then saved.dsBolts = saveBolts() end
		return saved
	end
	data.load = function(self, saved, ...)
		base('load', self, saved, ...)
		if saved and saved.dsBolts then loadBolts(saved.dsBolts) end
	end
	return data
end

--- Proposée à l'achat dans les campagnes du jeu, comme les armes ajoutées par le Workshop.
-- intravenous2 hérite de la liste de « base » (la même table) et addLoadoutWeapon ne
-- vérifie rien : sans ce contrôle l'arbalète y figure deux fois.
local function campaigns()
	for _, name in ipairs({ 'base', 'intravenous2' }) do
		attempt('campagne ' .. name, function()
			local campaign = game.getCampaignData(name)
			if not campaign then return end
			local listed = false
			for _, id in ipairs(campaign:getLoadoutWeaponList()[weapons.TYPES.PRIMARY] or {}) do
				listed = listed or id == crossbow.ID
			end
			if not listed then campaign:addLoadoutWeapon(weapons.TYPES.PRIMARY, crossbow.ID) end
			campaign:addLockedWeapon(crossbow.ID)
		end)
	end
end

local receiver = {}
function receiver:handleEvent() crossbow.clear() end

--- À appeler pendant le main.lua du mod : textures et sons y sont chargés tout de suite.
function crossbow.install()
	if weapons.registeredByID[crossbow.ID] then return true end
	local en
	if not attempt('textes', function() en = translations() end) then return false end
	attempt('textures', function() spritesheetParser:parse(crossbow.SHEET) end)
	attempt('sons', sounds_)
	local ok = attempt('projectile', function()
		local class = boltClass()
		objects.registerNew(class, 'bullet')
		objects.categorize('bullet', class)
	end) and attempt('munition', registerAmmo, en)
		and attempt('arme', function()
			local data = weaponData(en)
			-- En cas d'échec l'arbalète reste utilisable, sans accessoires.
			attempt('accessoires', function()
					data.selectableMods = crossbow_mods.install()
					data.modIcons = crossbow_mods.icons()
				end)
			weapons:register(data, 'base_weapon')
		end)
	if not ok then return false end
	campaigns()
	-- Mort, rechargement ou sortie de la carte : les carreaux de la partie disparaissent.
	attempt('événements', function()
		events:addDirectReceiver(receiver, { game.EVENTS.RESET_STARTED, game.EVENTS.GAME_UNLOADED },
			'handleEvent')
	end)
	return true
end

return crossbow
