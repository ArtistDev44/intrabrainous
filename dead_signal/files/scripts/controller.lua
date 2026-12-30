-- DEAD SIGNAL — controleur de jeu (colle entre l'API du jeu et la logique pure)
-- Responsabilites :
--  - reception des evenements jeu (chargement de map, mort d'acteurs)
--  - hook par frame (wrap de game.updateDynamicObjects, appele chaque frame
--    en jeu par game/main_state.lua avec dt)
--  - apparition des zombies aux points de la map
--  - application des statistiques de vague
--  - economy de munitions du joueur (dotation initiale)
local controller = {}

local config = require('scripts/config')
local log = require('scripts/log')
local wave_director = require('scripts/wave_director')
local zombie_types = require('scripts/zombie_types')
local ammo_economy = require('scripts/ammo_economy')
local supply_drops = require('scripts/supply_drops')
local scavenge = require('scripts/scavenge')
local minimap = require('scripts/minimap')
local cache_map = require('scripts/cache_map')
local zombie_anim = require('scripts/zombie_anim')
local bite = require('scripts/bite')
local pace = require('scripts/pace')
local shove = require('scripts/shove')
local maim = require('scripts/maim')
local downed = require('scripts/downed') -- résistance et zombies à terre
local fake_dead = require('scripts/fake_dead')
local slumber = require('scripts/slumber')
local wall_wake = require('scripts/wall_wake') -- de rares morts au mur se détachent
local fungal_nests = require('scripts/fungal_nests') -- nids à spores (mode zombie)
local zombie_ai = require('scripts/zombie_ai')
local hud = require('scripts/hud')
local ui_tint = require('scripts/ui_tint')
local audio_director = require('scripts/audio_director')
local global_mode = require('scripts/global_mode')
local death_effects = require('scripts/death_effects')
local spore_burst = require('scripts/spore_burst')
local horde_ai = require('scripts/horde_ai')
local lighting = require('scripts/lighting')
local ambient_overlay = require('scripts/ambient_overlay')
local darkness = require('scripts/darkness')
local nvg_battery = require('scripts/nvg_battery')
local spitter = require('scripts/spitter')
local body_guard = require('scripts/body_guard')
local crawl_hitbox = require('scripts/crawl_hitbox')
local frame_probe = require('scripts/frame_probe')
local exploder = require('scripts/exploder')
local barricade = require('scripts/barricade')
local decay = require('scripts/decay')
local fungus = require('scripts/fungus')
local colony_fire = require('scripts/colony_fire') -- le feu détruit la colonie
local safe_zone = require('scripts/safe_zone') -- planques : ni matière fongique ni apparitions
local screamer = require('scripts/screamer')
local escape = require('scripts/escape')
local escape_time = require('scripts/escape_time')
local escape_steps = require('scripts/escape_steps')
local breakthrough = require('scripts/breakthrough')
local antidote = require('scripts/antidote')
local world_art = require('scripts/world_art')
local zombie_props = require('scripts/zombie_props')
local far_sleep = require('scripts/far_sleep')
local near_zombies = require('scripts/near_zombies') -- ceux que les boucles de chaque image traitent
local antidote_alert = require('scripts/antidote_alert')
local species = require('scripts/species') -- chaque espèce sa façon de chasser
local elders = require('scripts/elders') -- les vieux : presque aveugles, à l'oreille
local hunt = require('scripts/hunt') -- traque des missions (config.hunt)
local trip = require('scripts/trip')
local feast = require('scripts/feast')
local floors = require('scripts/floors')
local exit_arrow = require('scripts/exit_arrow')
local player_outfit = require('scripts/player_outfit')
local survivor_portraits = require('scripts/survivor_portraits')
local infection = require('scripts/infection')
local hurt_view = require('scripts/hurt_view')
local rising = require('scripts/rising')
local special_waves = require('scripts/special_waves')
local boss = require('scripts/boss')
local feedback = require('scripts/feedback')
local wave_bonus = require('scripts/wave_bonus')
local run_report = require('scripts/run_report')
local radio = require('scripts/radio')
local steve_timer = require('scripts/steve_timer')
local sewer_story = require('scripts/sewer_story')
local sewer_horde = require('scripts/sewer_horde')
local sewer_carnage = require('scripts/sewer_carnage')
local sewer_finale = require('scripts/sewer_finale')
local sewer_reload = require('scripts/sewer_reload')
local armory_siege = require('scripts/armory_siege')
local zombie_talk = require('scripts/zombie_talk')
local dialogue_silence = require('scripts/dialogue_silence') -- mode zombie : dialogues du jeu
local intro = require('scripts/intro')
local ending = require('scripts/ending')
local equipment = require('scripts/equipment')
local blade = require('scripts/blade') -- modificateur Katana : la lame en arme de plus
local katana = require('scripts/katana') -- son souffle, son usure
local zombie_music = require('scripts/zombie_music') -- vision nocturne : nappe ; sinon silence, puis tension
local map_repairs = require('scripts/map_repairs')
local campaign = require('scripts/campaign')
local broken_doors = require('scripts/broken_doors')
local door_breach = require('scripts/door_breach')
local open_doors = require('scripts/open_doors')
local vision_guard = require('scripts/vision_guard')
local window_vault = require('scripts/window_vault')
local debug_mode = require('scripts/debug_mode')
local game_mods = require('scripts/game_mods')
local settings = require('scripts/settings')
config.waves.countScale = function() return settings.scale('count') end
config.waves.aliveScale = function() return settings.scale('alive') end

--- « Difficulté des vagues » : rien hors des vagues.
local function waveScale(self, name)
	return self.director and not self.director.inerte and settings.scale(name) or 1
end
local base_save = require('scripts/base_save')
local turrets = require('scripts/turrets')
local steve_sniper = require('scripts/steve_sniper')
local sourdine = require('scripts/sourdine_campaign') -- campagne SOURDINE
local far_days = require('scripts/far_days')
local night_report = require('scripts/night_report')
local first_steps = require('scripts/first_steps')

--- Réglages des zombies pour la difficulté choisie dans le jeu.
local function difficultyPreset()
	local id
	pcall(function() id = game.difficulty.id end)
	return config.difficulty[id] or config.difficulty[config.defaultDifficulty]
end

--- Log avec horodatage.
local function dlog(msg)
	log.write('[DS] ' .. tostring(msg))
end

controller.director = nil
controller.economy = nil        -- modele pur de l'economie de munitions
controller.drops = nil          -- modele pur des largages
controller.spawnPoints = {}   -- {x, y} des position_marker de la map
controller.zombies = {}       -- instances vivantes {actor=..., category=...}
controller.bloodSplats = {}   -- splats réels créés par les zombies, plafonnés
controller.hooked = false
controller.started = false
controller.updateHook = nil     -- { original, ours, active }, voir installUpdateHook
controller.rngState = nil
controller.playerWeaponGiven = false
controller.playerWeapon = nil
controller.syncTimer = 0      -- resynchronisation periodique du modele munitions
controller.playerDead = false
controller.runStartTime = 0
controller.gameTime = 0
controller.introShown = {}
controller.lowAmmoWarned = false
controller.rng = nil
-- --- Etat de mode (quarantine / global) -----------------------------------
controller.mode = nil            -- 'quarantine' | 'global' | nil
controller.modeActive = false
controller.currentWorldObj = nil -- jeton de dedup des evenements de chargement
controller.currentMapID = nil
controller.globalState = nil     -- etat du mode global (global_mode.new)
controller.bladeGiven = false
controller.restartPending = false
controller.waveDirectional = false
controller.waveAngle = nil
controller.modDirectory = nil
local FEATURES = { minimap = true, scavenge = true, zombie = true, waves = true, night = true, escape = true, infection = true,
	rising = true, debug = true, katana = true }
controller.features = { zombie = false, waves = false, night = false, escape = false, infection = false,
	rising = false, debug = false, scavenge = false, minimap = false, katana = false }
if hud.setProbes then
	hud.setProbes(function() return controller.features.zombie == true end,
		function() return controller.playerDead == true end)
end
controller.escape = nil         -- partie du mode Fuite en cours (scripts/escape.lua)
controller.deathEffects = nil   -- file bornée des morts explosives différées
controller.activeExplosionDepth = nil
controller.horde = nil
controller.hordeSlowApplied = 1
controller.hordeSeq = 0
controller.sleeperQueue = {}    -- endormis à placer : {category=, group=, wave=, tries=}
controller.reachable = nil      -- emplacements accessibles à pied, le temps du placement
controller.sightCursor = 0      -- tour de rôle des lancers de rayon de vue
controller.chaseCursor = 0      -- tour de rôle des écritures de destination
controller.lurkerNext = 0       -- date d'ouverture du prochain groupe de rôdeurs
controller.lurkerLeft = 0       -- places restantes dans le groupe ouvert
controller.voiceGate = 0        -- délai avant le prochain grognement, tous zombies
-- --- Éclairage / fog of war / NVG (module scripts/lighting.lua) -----------
-- Actif UNIQUEMENT avec le mutator Vision nocturne (features.night) : sans
-- lui, aucune API lighting n'est appelée et aucun masque noir n'est posé.
controller.lightingApplied = false    -- lighting.apply a appliqué quelque chose
controller.lightingApplyAttempts = 0  -- borne les retries si apply échoue totalement
controller.ambientApplied = false     -- layer de nuages enregistré, à retirer au teardown
controller.darknessApplied = false    -- masque noir posé, à retirer au teardown
controller.battery = nil              -- batterie des lunettes, recréée pleine à chaque partie
controller.spitter = nil              -- module des crachats, seulement en partie
controller.exploder = nil             -- mèches et explosions, seulement en partie
controller.infection = nil            -- infection en cours (scripts/infection.lua)
controller.rising = nil               -- morts qui se relèvent (scripts/rising.lua)
controller.barricade = nil            -- portes qui résistent et planches, seulement en partie
controller.screamer = nil             -- cris des hurleurs, seulement en partie
controller.bench = nil                -- banc d'essai, seulement en débogage (scripts/test_bench.lua)

--- Transmet aux assets differes le dossier lu via maps:getData au boot.
-- Appele par bootstrap avant controller.start et avant tout enregistrement.
function controller.setModDirectory(directory)
	controller.modDirectory = directory
	zombie_types.setModDirectory(directory)
	ambient_overlay.setModDirectory(directory)
	require('scripts/gasmask_view').setModDirectory(directory) -- images du verre brisé
end

--- Features posées par les mutators du bootstrap. Avec Fuite, le bootstrap
-- transmet déjà Zombie actif et Vagues coupées.
function controller:setFeature(name, enabled)
	if not FEATURES[name] then return false end
	-- Carte ANTIDOTE en cours : le choix du menu est gardé pour la carte suivante,
	-- Zombie et Vagues restent imposés par la carte.
	if self.menuFeatures then
		self.menuFeatures[name] = enabled == true
		if name == 'zombie' or name == 'waves' or self.forced and self.forced[name] ~= nil then return true end
	end
	return self:applyFeature(name, enabled)
end

function controller:applyFeature(name, enabled)
	self.features[name] = enabled == true
	if name == 'debug' and not enabled then debug_mode.stop() end
	if name == 'zombie' then
		if enabled then
			ambient_overlay.setZombieActive(true)
		elseif self.ambientApplied then
			self:restoreAmbientOverlay()
		else
			ambient_overlay.setZombieActive(false)
		end
	end
	return true
end

--- Sur la carte ANTIDOTE : zombies toujours actifs, vagues toujours coupées.
-- Partout ailleurs, les mutators cochés dans le menu sont rendus tels quels.
function controller:syncMapFeatures(mapID)
	local menu = self.menuFeatures
	if menu then
		self.menuFeatures = nil
		for name, enabled in pairs(menu) do
			if self.features[name] ~= enabled then self:applyFeature(name, enabled) end
		end
	end
	-- SOURDINE : réglages imposés ; un chapitre terminé laisse retirer les modificateurs décochés
	-- au lancement, gardés pour les chapitres enchaînés jusqu'au retour au menu.
	if sourdine.isMap(mapID) and not self.sdRemoved then
		local asked = {}
		for name in pairs(FEATURES) do asked[name] = self.features[name] == true end
		self.sdRemoved = sourdine.removed(mapID, asked)
	end
	self.forced = sourdine.features(mapID, self.sdRemoved)
	if not (antidote.isMap(mapID) or self.forced) then return end
	local saved = {}
	for name, enabled in pairs(self.features) do saved[name] = enabled == true end
	self.menuFeatures = saved
	if self.forced then
		for name, enabled in pairs(self.forced) do
			if self.features[name] ~= enabled then self:applyFeature(name, enabled) end
		end
		return
	end
	if not self.features.zombie then self:applyFeature('zombie', true) end
	if self.features.waves then self:applyFeature('waves', false) end
end

--- Tenue apocalyptique du joueur, avec Zombie seulement. Sur ANTIDOTE, seul Sean
-- est habillé : Steve, présent sur la carte, partage les images de Steve jouable.
function controller:syncPlayerOutfit()
	-- portraits de Sean et Steve : mode zombie, niveau chargé
	survivor_portraits.sync(self.features.zombie == true and self.currentWorldObj ~= nil, self.modDirectory)
	return self:syncPlayerLook()
end

--- La tenue seule, rappelée à chaque frame : le type du joueur change aussi après
-- MAP_LOADED (sauvegarde relue, cinématique). Sans effet si rien n'a changé.
function controller:syncPlayerLook()
	local kind = nil
	if self.features.zombie and self.currentWorldObj then
		kind = player_outfit.currentType()
		if kind == 'steve' and antidote.isMap(self.currentMapID) then kind = nil end
	end
	return player_outfit.sync(kind)
end

--- Événement du jeu : résolution ou mode d'affichage changé (engine/resolution_handler).
local function displayChanged()
	local ok, id = pcall(function() return resolutionHandler.EVENTS.POST_RES_CHANGE end)
	return ok and id or nil
end

--- Un changement de mutator en cours de run recharge proprement le mode
-- courant. Au chargement initial, modeActive est faux : MAP_LOADED fera le
-- dispatch une seule fois avec les features finales.
function controller:onFeaturesChanged()
	if not self.started or not self.modeActive then return end
	-- applyDifficultyMutators peut survenir pendant initWorld, avant setupPlayer
	-- et avant MAP_LOADED. Ne jamais teardown/reinitialiser sur un world partiel
	-- ou different : MAP_LOADED fera le dispatch une fois le world finalise.
	local world = game and game.worldObject or nil
	if world ~= self.currentWorldObj then return end
	if world and type(world.isFinishingLoad) == 'function' then
		local ok, finishing = pcall(world.isFinishingLoad, world)
		if ok and finishing then return end
	end
	if not (getPlayerActor and getPlayerActor()) then return end
	self:teardownMode()
	self:onMapLoaded()
end

--- Suivi de horde commun aux zombies de vague, dormants et NPC convertis.
function controller:ensureHorde()
	if not (config.horde and config.horde.enabled) then return nil end
	if not self.horde then self.horde = horde_ai.new(config.horde) end
	local player = getPlayerActor and getPlayerActor() or nil
	if player then
		horde_ai.glueAttachPlayerSlow(player)
		-- Appelé pour chaque zombie à chaque image : ne rien construire si le
		-- joueur est déjà branché.
		if not player.__dsHordeHitWrapped then
			horde_ai.glueWrapPlayerMeleeHit(player, function(attacker)
				local z = self:findZombieEntry(attacker)
				if z then run_report.hurt(z.category) zombie_talk.onHit(self) end
				if z then require('scripts/visor_signs').struck(attacker) end -- d'où vient le coup
				-- SOURDINE : seule la morsure contamine (scripts/bite.lua)
				if z and self.infection and not self:biteOnly() then
					self.infection:onScratch(z.category, require('scripts/armor_guard').factor(player))
				end
				if not self.horde then return end
				-- Seuls les vrais impacts de nos zombies ajoutent une pile ; une
				-- attaque manquée ne passe jamais par player:onHitMelee.
				if z then
					self.horde:addSlowStack(attacker, self.gameTime or 0)
				end
			end)
		end
	end
	return self.horde
end

function controller:findZombieEntry(actorRef)
	for _, z in ipairs(self.zombies or {}) do
		if z.actor == actorRef then return z end
	end
	return nil
end

--- Endormi, ou calme et aux aguets : il ne connaît pas la position du joueur,
-- donc ni chasse, ni coup, ni crachat.
function controller:isDormantZombie(z)
	return z ~= nil and (z.dormant == true or z.senses == true)
end

--- Un cracheur qui prépare son tir, un explosif dont la mèche brûle, un hurleur
-- qui crie : ni redirigé, ni considéré comme bloqué ; il ne frappe pas.
function controller:isZombieBusy(z)
	return (self.spitter ~= nil and self.spitter:isBusy(z.actor))
		or (self.exploder ~= nil and self.exploder:isBusy(z.actor))
		or (self.screamer ~= nil and self.screamer:isBusy(z.actor))
		or window_vault.isBusy(z.actor) -- il franchit une fenêtre
		or z.debugFrozen ~= nil -- figé par le menu d'essais (Debug)
		or (z.actor ~= nil and z.actor.__dsStill ~= nil) -- adossé ou à l'écoute (species.still)
		or (z.actor ~= nil and z.actor.__dsDown ~= nil) -- à terre (scripts/downed.lua)
end

--- Vivants non convertis : en chasse, endormis ou aux aguets, et tanks en chasse.
function controller:livingCounts()
	local awake, sleeping, tanks = 0, 0, 0
	for _, z in ipairs(self.zombies or {}) do
		if z.converted then
			-- ennemi de la map : hors vague
		elseif self:isDormantZombie(z) then
			sleeping = sleeping + 1
		else
			awake = awake + 1
			if z.category == 'tank' then tanks = tanks + 1 end
		end
	end
	return awake, sleeping, tanks
end

--- Enregistre un zombie et branche son audition. Point commun aux zombies de
-- vague, dormants et NPC convertis : tous doivent ignorer les réactions de
-- bruit vanilla une fois éveillés, pas seulement les dormants après réveil.
function controller:registerHordeZombie(npc, category, x, y, awake)
	local horde = self:ensureHorde()
	if not horde or not npc then return nil end
	local seq
	local existing = horde.zombies[npc]
	if existing then
		horde:updatePosition(npc, x, y)
		seq = existing.seq
	else
		self.hordeSeq = (self.hordeSeq or 0) + 1
		local zcfg = config.zombies[category] or {}
		-- Cadence du gate anti-double coup : valeurs d'origine hors mode zombie
		-- et pour les convertis (entree retrouvee, converted = true).
		local zentry = self:findZombieEntry(npc)
		horde:register(npc, x, y, {
			awake = awake ~= false,
			attackInterval = config.zombieCombatValue(zcfg, 'attackInterval',
				self:zombieCombatIsVanilla(zentry)),
		})
		seq = self.hordeSeq
	end
	horde_ai.glueSimplify(npc)
	npc.__dsOnDetect = function(actorSelf, reason)
		return self:onDetected(self:findZombieEntry(actorSelf), reason)
	end
	local entry = self:findZombieEntry(npc)
	if entry then
		local player = getPlayerActor and getPlayerActor() or nil
		self:setupDormantHearing(entry, player)
	end
	return seq
end

function controller:isPlayerStimulus(player, emitter, x, y)
	if not player then return false end
	if emitter == player then return true end
	if player.getWeapon then
		local ok, weapon = pcall(player.getWeapon, player)
		if ok and weapon and emitter == weapon then return true end
	end
	local px, py = self:getPlayerPos()
	if px and py and type(x) == 'number' and type(y) == 'number' then
		local dx, dy = x - px, y - py
		local radius = config.horde.playerStimulusRadius or 120
		return dx * dx + dy * dy <= radius * radius
	end
	return false
end

--- Un tir, avec ou sans silencieux ? Repli sur GUNFIRE=2 (noise.lua) si la
-- table du jeu est absente.
local function isGunfire(soundType)
	local gunfire = noise and noise.GUNFIRE_NOISES
	if type(gunfire) == 'table' then return gunfire[soundType] == true end
	return soundType == 2
end

--- Met un zombie aux aguets : marche, rondes et réactions graduelles du jeu.
-- Il ignore la position du joueur tant que onDetected ne l'a pas confirmée.
function controller:attendZombie(z)
	if not z or not z.actor or not self:ensureHorde() then return false end
	z.dormant, z.tracks = nil, nil
	z.senses = true
	self:setZombiePace(z.actor, z.category, z.wave, false)
	horde_ai.glueAttend(z.actor)
	-- Mode zombie : vision 360° aussi pour l'IA vanilla — le cône du goon
	-- (160°, FOV/FOV_POOR) est élargi au passage aux aguets (API prouvée
	-- goon:setFOV, goon.lua:5155). Hors mode zombie et pour les convertis,
	-- le cône vanilla historique est conservé (aucun appel à setFOV).
	if self:zombieSightIsVanilla(z) and type(z.actor.setFOV) == 'function' then
		local fov = tonumber(config.horde.sightFov) or 360
		pcall(function() z.actor:setFOV(fov, fov) end)
	end
	return true
end

--- Un zombie aux aguets passe à l'attaque (colle : horde_ai.detect). La chasse
-- ne commence que s'il voit le joueur à cet instant, ou si celui-ci le touche ;
-- un bruit seul l'envoie fouiller. Aucun autre zombie n'est prévenu.
-- @return true si la chasse commence
function controller:onDetected(z, reason)
	if not z or not z.senses or self:isPlayerDead() then return false end
	-- un ancien ne voit pas ('hold' : la colle ne le met pas non plus en alerte)
	if z.elder and reason ~= 'contact' then return 'hold' end
	if reason ~= 'contact' and reason ~= 'devant' then
		local npc = z.actor
		local ok, seen = pcall(function() return npc:getEnemyInSight() end)
		if not ok or not seen then return false end
	end
	if self:wakeZombie(z, nil, reason or 'vue') then return true end
	-- ANTIDOTE, plafond de poursuivants atteint : il reste à sa place.
	if antidote_alert.refuses(self, z, reason or 'vue') then
		antidote_alert.hold(z)
		return 'hold'
	end
	return false
end

--- Ce bruit est-il le cri d'un hurleur, en train d'être émis ?
function controller:isScream(emitter)
	return self.screamer ~= nil and self.screamer:isEmitting(emitter)
end

--- Ouïe « ennemis de base » : seulement en mode zombie (quarantine), et jamais
-- pour un zombie converti (ANTIDOTE, cartes globales), qui garde son équilibrage
-- même sur la map de quarantaine. Ailleurs (SOURDINE, Fuite, mode global), les
-- réglages et vetos historiques s'appliquent (config.horde.hearZoneOther).
function controller:zombieHearingIsVanilla(z)
	return self.mode == 'quarantine' and z ~= nil and not z.converted
end

--- Combat « mode zombie » : meme decoupage que l'ouie — seuls les zombies de la
-- quarantaine NON convertis utilisent les nouvelles valeurs (champs simples de
-- config.zombies : damagePercent, attackInterval, healthMult) ; ANTIDOTE,
-- SOURDINE, Fuite, cartes globales et convertis gardent les valeurs d'origine
-- (champs « Other », lus via config.zombieCombatValue). z nil = zombie neuf en
-- cours de spawn ou appel sans entree : jamais un converti (convertNPC fournit
-- une entree marquee converted = true).
function controller:zombieCombatIsVanilla(z)
	return self.mode == 'quarantine' and not (z and z.converted)
end

--- Vision « ennemis de base » : même découpage par mode que l'ouïe
-- (zombieHearingIsVanilla). En mode zombie, le cône du mod passe à 360°
-- (config.horde.sightFov) et le cône vanilla du goon est élargi par setFOV
-- au passage aux aguets (attendZombie) ; ailleurs et pour les convertis,
-- le cône historique s'applique (config.horde.sightFovOther).
function controller:zombieSightIsVanilla(z)
	return self.mode == 'quarantine' and z ~= nil and not z.converted
end

--- Un bruit atteint-il ce zombie aux aguets ? Seulement ceux de sa zone. Hors
-- mode zombie, jamais ceux des autres zombies : sinon un seul en entraînerait
-- d'autres. Seule exception, le cri d'un hurleur, fait pour cela. En mode zombie,
-- ces bruits sont entendus comme par les ennemis de base.
-- @param z entrée du zombie (retrouvée par findZombieEntry si absente) : c'est
--        elle qui décide du découpage par mode.
function controller:hearsNoise(npc, x, y, emitter, soundType, z)
	z = z or self:findZombieEntry(npc)
	local vanilla = self:zombieHearingIsVanilla(z)
	local player = getPlayerActor and getPlayerActor() or nil
	if not vanilla and type(emitter) == 'table' and emitter ~= player
		and emitter.__dsSetStateWrapped and not self:isScream(emitter) then
		return false
	end
	local zx, zy = horde_ai.canonicalPlayerPos(npc)
	local zone = vanilla and (config.horde.hearZone or 2500)
		or (config.horde.hearZoneOther or 700)
	local reach = zone * (self:isScream(emitter) and 1 or game_mods.noiseMult(soundType))
	return zx ~= nil and type(x) == 'number' and type(y) == 'number'
		and global_mode.distanceInRange(zx, zy, x, y, 0, reach)
end

--- Rôdeurs lancés par petits groupes, comme les arrivées de la vague : une
-- place par appel, puis une pause quand le groupe est complet. Les deux flux
-- s'écartent l'un de l'autre pour ne jamais faire masse.
function controller:admitLurker()
	local now = self.gameTime or 0
	if self.lurkerLeft <= 0 then
		if now < self.lurkerNext then return false end
		local wave = self.director and self.director.wave or 1
		local pause = wave_director.groupIntervalForWave(config.waves, wave)
		self.lurkerLeft = wave_director.groupSize(config.waves, math.huge, self.rng or math.random)
		self.lurkerNext = now + pause
		if self.director then self.director:holdNextGroup(pause / 2) end
	end
	self.lurkerLeft = self.lurkerLeft - 1
	return true
end

--- Début de chasse, idempotent : un endormi ou un zombie aux aguets sait
-- maintenant où est le joueur. Le module conserve l'état éveillé, puis le vrai
-- état du goon passe en alerte. Hors conversion, il rejoint la vague en cours
-- et compte parmi ses vivants ; un converti suit le joueur à vue seulement
-- (updateTracking). @param reason texte de journal ('tir', 'vue', 'blessure'...)
function controller:wakeZombie(z, player, reason)
	if self.sheltered or not z or not z.actor or not self:isDormantZombie(z) then return false end
	local horde = self:ensureHorde()
	if not horde or elders.refuses(self, z, reason) or antidote_alert.refuses(self, z, reason) then return false end
	player = player or (getPlayerActor and getPlayerActor() or nil)
	local px, py = self:getPlayerPos()
	horde:hearStimulus(z.actor, px or 0, py or 0, math.huge, self.gameTime or 0)
	z.dormant, z.senses = false, nil
	z.actor.__dsDormant = false
	z.tracks = z.converted
	z.sees, z.lastSeen, z.goalX, z.goalY = true, self.gameTime or 0, nil, nil
	z.stalk = nil
	species.release(self, z, true) -- l'allure de la traque ne le suit pas
	self:setZombiePace(z.actor, z.category, z.wave, true)
	if not z.converted and not z.risen and self.director then
		z.ambient = nil
		z.wave = self.director.wave
	end
	horde_ai.glueWake(z.actor, player)
	dlog('reveil ' .. tostring(z.group or 'endormi') .. ' ' .. tostring(z.category)
		.. ' (' .. tostring(reason) .. ')')
	antidote_alert.onChase(self, z, reason)
	return true
end

--- Branche l'audition d'un zombie (nom historique : setupDormantHearing).
-- Appelé par registerHordeZombie pour les vagues, dormants et NPC convertis.
function controller:setupDormantHearing(z, player)
	if not z or not z.actor then return false end
	local npc = z.actor
	-- En cas d'erreur du callback, ne jamais rouvrir la destination de bruit
	-- pour un zombie éveillé. Un dormant sans horde conserve le vanilla afin
	-- de ne pas casser le startup ; une erreur de politique est fail-closed
	-- dans horde_ai.glueWrapHearing.
	local function onCallbackError(nself)
		-- L'entrée contrôleur est déjà une preuve d'éveil : même si la horde
		-- est absente ou en erreur, ne jamais rouvrir le vanilla vers le bruit.
		if z.dormant ~= true then return false end
		local ok, horde = pcall(function() return self:ensureHorde() end)
		if not ok then return false end
		if not horde then return true end -- dormant : vanilla conserve le réveil
		local awakeOk, awake = pcall(horde.isAwake, horde, nself)
		if not awakeOk then return false end
		return not awake
	end
	return horde_ai.glueWrapHearing(npc, function(nself, x, y, radius, soundType, emitter)
		if self:findZombieEntry(nself) ~= z then return true end
		if z.elder then elders.hear(self, z, x, y, soundType, emitter) return false end
		-- Aux aguets : la suite est celle du jeu (délai, soupçon, déplacement vers
		-- le BRUIT, fouille), jamais la position du joueur.
		if z.senses then
			if not self:hearsNoise(nself, x, y, emitter, soundType, z)
				or not antidote_alert.hears(self, nself, x, y, emitter, soundType) then
				return false
			end
			-- Endormi au loin : un cri de hurleur le tire de là, sauf s'il est en réserve.
			-- retenu : si une porte l'arrête, il y va par une fenêtre
			nself.__dsHeard = { x = x, y = y, at = self.gameTime or 0 }
			if not nself.__dsDormant and self:noticesPlayer(z, true) then return false end
			if not nself.__dsDormant or far_sleep.stir(self, z) then self:investigate(z, x, y) end
			return false -- le jeu ajouterait son délai, son soupçon et son regard autour
		end
		-- Poursuivant qui a perdu le joueur de vue : le bruit relance sa piste.
		local scream = self:isScream(emitter)
		if z.tracks and not z.sees and (scream or self:isPlayerStimulus(player, emitter, x, y))
			and self:hearsNoise(nself, x, y, emitter, soundType, z) then
			z.goalX, z.goalY, z.lastSeen = x, y, self.gameTime or 0
			return false
		end
		-- Déjà éveillé : il court vers le joueur. Aucun bruit, tir compris, ne remplace cette
		-- destination : le jeu l'enverrait là d'où le coup est parti, et le cache de cellule ne
		-- la réécrivait qu'au prochain pas du joueur. Ne dépend pas de la horde.
		if z.dormant ~= true then return false end
		local horde = self:ensureHorde()
		if not horde then return true end
		if horde:isAwake(nself) then return false end
		-- Endormi : une statue est sourde. Un rôdeur ne réagit qu'à un tir du
		-- joueur ou à un hurleur dans sa zone : il va fouiller là d'où vient le bruit.
		if z.group == 'statue' or z.group == 'nid' or not (scream or isGunfire(soundType)
				and self:isPlayerStimulus(player, emitter, x, y))
			or not self:hearsNoise(nself, x, y, emitter, soundType, z) or not self:admitLurker() then
			return false
		end
		self:attendZombie(z)
		self:investigate(z, x, y)
		dlog('rodeur ' .. tostring(z.category) .. ' attire par un ' .. (scream and 'cri' or 'tir'))
		return false
	end, onCallbackError)
end

--- Un zombie aux aguets a entendu quelque chose : il y va tout de suite.
function controller:investigate(z, x, y)
	z.stalk = nil -- hunt.lua la repose après son propre appel
	z.probe = { x = x, y = y, since = self.gameTime or 0 }
	horde_ai.glueWalk(z.actor)
	horde_ai.glueSetDestCached(z.actor, x, y, true)
end

--- Un zombie en route vers un bruit, ou qui vient de perdre le joueur, l'attaque s'il l'a
-- devant lui, même dans le noir : la vue du jeu dépend de la lumière, il passait à côté de
-- Sean pour aller là où le coup était parti. Au calme à son poste, seule la vue du jeu compte.
-- @param facing il se tourne vers un bruit : son regard n'a pas de cône
-- @return true si la chasse commence
function controller:noticesPlayer(z, facing)
	local c, npc, now = config.horde.alerted or {}, z.actor, self.gameTime or 0
	if now < (z.nextNotice or 0) or npc.__dsDown or z.elder or z.held or self:isPlayerDead() then return false end
	z.nextNotice = now + (c.every or 0.15)
	local px, py = self:getPlayerPos()
	local x, y = horde_ai.canonicalPlayerPos(npc)
	if not (px and x) then return false end
	-- SOURDINE se joue dans l'ombre : il faut l'avoir presque au contact
	local range = sourdine.isMap(self.currentMapID) and (c.near or 130)
		or (c.range or 420) * game_mods.visionMult()
	local view = { range = range, touch = math.min(c.near or 130, range),
		halfFov = facing and math.pi or math.rad((c.fov or 200) / 2) }
	if not horde_ai.inSightCone(x, y, horde_ai.viewAngle(npc), px, py, view)
		or horde_ai.glueClearLine(npc, x, y, px, py, getPlayerActor and getPlayerActor() or nil) ~= true then
		return false
	end
	return self:onDetected(z, 'devant') == true
end

--- Zombies aux aguets : le joueur vu est chassé dès cette image, sans jauge de
-- détection ; une fouille finie ou sans chemin rend aussitôt le repos.
function controller:updateSenses()
	local ai, now = config.ai or {}, self.gameTime or 0
	for _, z in ipairs(near_zombies.list(self)) do
		local npc = z.actor
		if npc and z.senses and not npc.__dsDormant then
			local ok, seen = pcall(function() return npc:getEnemyInSight() end)
			if ok and seen then self:onDetected(z, 'vue') end
			if z.senses and (z.probe or now < (z.wary or 0)) then self:noticesPlayer(z) end
		end
		local probe = z.probe
		if probe and npc then
			if not z.senses or horde_ai.stateID(npc) ~= 'goon_alert' then
				z.probe = nil
			elseif not npc.__dsVaulting and not z.doorGoal
				and not (self.barricade and self.barricade:isHolding(npc)) then
				local x, y = horde_ai.canonicalPlayerPos(npc)
				local moving = type(npc.getPath) == 'function' and npc:getPath() ~= nil
				if moving then probe.since = now end
				if x and global_mode.distanceInRange(probe.x, probe.y, x, y, 0, 16)
					or now - probe.since > (ai.probeGiveUp or 4) then
					z.probe = nil
					horde_ai.glueRestNow(npc)
				elseif horde_ai.gluePathWatch(npc, now, ai.pathRetryDelay or 0.5, ai.pathPendingMax or 3) then
					horde_ai.glueSetDestCached(npc, probe.x, probe.y, true)
				end
			end
		end
	end
end

--- RNG deterministe (LCG) — graine affichée dans le log pour reproduction.
function controller.makeRng(seed)
	local state = seed % 2147483647
	if state <= 0 then state = state + 2147483646 end
	return function()
		state = (state * 16807) % 2147483647
		return (state - 1) / 2147483646
	end
end

--- Canal de debug : journal, et écran seulement si config.hud.debugOnScreen.
local dbgShown = {}
function controller:dbg(key, msg, once)
	if not config.debug then return end
	if once and dbgShown[key] then return end
	dbgShown[key] = true
	dlog('dbg ' .. key .. ' : ' .. tostring(msg))
	if config.hud and config.hud.debugOnScreen then
		pcall(function() hud.message('[DS] ' .. tostring(msg), 8) end)
	end
end

--- Options du module lighting lues depuis config.lighting, avec le canal de
-- log honnête (log.write) injecté en deps.log. ( Placé après dlog/dbg : dlog
-- est une fonction LOCALE déclarée plus haut, pas un global. )
function controller:lightingOptions()
	local cfg = config.lighting or {}
	return {
		enabled = cfg.enabled ~= false,
		blackout = cfg.blackout,
		fogOfWar = cfg.fogOfWar,
		nvg = cfg.nvg,
		maintainInterval = cfg.maintainInterval,
		-- Rallumer d'office viderait la batterie malgré le joueur.
		nvgReassert = cfg.nvgReassert == true
			and not (config.battery and config.battery.enabled),
		nvgGlare = cfg.nvgGlare,
		preserveCapabilityIfHasWeapon = cfg.preserveCapabilityIfHasWeapon,
		deps = { log = function(msg) log.write(msg) end },
	}
end

--- Applique le module lighting (blackout + FOW + NVG vanilla). Journalise
-- honnêtement : si FOW ou NVG échoue, res.ok=false et les fallbacks sont
-- loggés — aucune fausse réussite.
function controller:applyLighting()
	local ok, res = pcall(lighting.apply, self:lightingOptions())
	if not ok then
		self.lightingApplied = false
		dlog('lighting apply ERREUR: ' .. tostring(res))
		log.write('[lighting] apply ERREUR: ' .. tostring(res))
		return nil
	end
	self.lightingApplied = (res ~= nil and res.applied == true)
	if res ~= nil and res.ok == false then
		local fallbacks = res.fallbacks or {}
		dlog('lighting apply PARTIEL (ok=false) : ' .. table.concat(fallbacks, ' | '))
		for _, f in ipairs(fallbacks) do
			log.write('[lighting] fallback: ' .. tostring(f))
		end
	elseif res ~= nil then
		dlog('lighting apply ok (blackout=' .. tostring(res.blackout and res.blackout.applied)
			.. ' fow=' .. tostring(res.fogOfWar and res.fogOfWar.applied)
			.. ' nvg=' .. tostring(res.nvg and res.nvg.applied) .. ')')
	end
	return res
end

--- Par frame : réessaie apply tant que le joueur est absent (MAP_LOADED peut
-- précéder le spawn joueur), puis maintain(dt). Borné à 5 tentatives si apply
-- échoue totalement (applied=false), avec un unique log d'abandon.
function controller:updateLighting(dt)
	if not self.lightingApplied then
		self.lightingApplyAttempts = (self.lightingApplyAttempts or 0) + 1
		if self.lightingApplyAttempts <= 5 then
			self:applyLighting()
		elseif self.lightingApplyAttempts == 6 then
			dlog('lighting: apply en échec après 5 tentatives — abandon (fallbacks journalisés)')
		end
		return
	end
	local st = lighting.getState()
	if st.player == nil then
		-- Joueur pas encore spawné : maintain tient le blackout, diffère les
		-- buffers non identifiables et re-résout le joueur. Dès qu'il apparaît,
		-- un apply complet (FOW + NVG) est rejoué une fois.
		pcall(lighting.maintain, dt)
		if lighting.getState().player ~= nil then
			self:applyLighting()
		end
		return
	end
	pcall(lighting.maintain, dt)
end

--- Enregistre le layer de nuages UNIQUEMENT pour Zombie + world + option active.
-- Waves seul ne charge ni layer ni texture. Le module est idempotent ; l'état
-- controller évite aussi tout double enregistrement après un changement de map.
function controller:applyAmbientOverlay()
	if self.ambientApplied then return true end
	local cfg = config.ambientOverlay or {}
	if not ((self.features.zombie or special_waves.needsFog(self))
		and self.currentWorldObj ~= nil and cfg.enabled ~= false) then
		return false
	end
	ambient_overlay.setEnabled(true)
	if ambient_overlay.configure then ambient_overlay.configure(cfg) end
	ambient_overlay.setZombieActive(true)
	self.ambientApplied = true -- couvre aussi un échec partiel à nettoyer
	local ok, applied = pcall(ambient_overlay.apply)
	if not ok or applied ~= true then
		pcall(ambient_overlay.restore)
		self.ambientApplied = false
		dlog('ambient overlay: apply impossible: ' .. tostring(applied))
		return false
	end
	return true
end

--- Retire le layer et libère la texture. Sans apply préalable, aucun appel
-- moteur n'est fait : Waves seul et le vanilla restent strictement intacts.
function controller:restoreAmbientOverlay()
	if not self.ambientApplied then return true end
	self.ambientApplied = false
	ambient_overlay.setZombieActive(false)
	local ok, err = pcall(ambient_overlay.restore)
	if not ok then
		dlog('ambient overlay: restore ERREUR: ' .. tostring(err))
		return false
	end
	return true
end

--- Rafraîchit l'état du layer et le retire si l'option/le mutator est coupé.
-- Auto-réparation : le jeu peut faire remove puis apply du mutator pendant le
-- démarrage d'une partie. Le remove retire le layer et onFeaturesChanged peut
-- ressortir tôt (world partiel, joueur absent) : on réapplique donc ici, au
-- plus une fois par seconde en cas d'échec.
function controller:updateAmbientOverlay(dt)
	local cfg = config.ambientOverlay or {}
	-- Sous adrénaline (sewer_story.lua), plus rien ne voile la vue.
	local wanted = (self.features.zombie or special_waves.needsFog(self))
		and not (self.sewers and self.sewers.rage)
		and self.currentWorldObj ~= nil and cfg.enabled ~= false
	if not wanted then
		if self.ambientApplied then self:restoreAmbientOverlay() end
		return
	end
	if not self.ambientApplied then
		self.ambientRetry = (self.ambientRetry or 0) - (tonumber(dt) or 0)
		if self.ambientRetry > 0 then return end
		self.ambientRetry = 1
		if not self:applyAmbientOverlay() then return end
		dlog('ambient overlay: layer reapplique en cours de partie')
	end
	local ok, err = pcall(ambient_overlay.update, dt)
	if not ok then
		dlog('ambient overlay: update ERREUR: ' .. tostring(err))
		self:restoreAmbientOverlay()
	end
end

--- Noir complet hors du champ de vision, avec le mutator Vision nocturne seul.
-- Même réparation que les nuages : une pose par seconde au plus en cas d'échec.
-- Le module ouvre la vue s'il tombe en panne, jamais l'inverse.
function controller:updateDarkness(dt)
	local cfg = config.darkness or {}
	local wanted = self.features.night and self.currentWorldObj ~= nil
		and cfg.enabled == true
	if not wanted then
		self:restoreDarkness()
		return
	end
	if self.darknessApplied then
		local ok, alive = pcall(darkness.tick, dt)
		if ok and alive then return end
		self:restoreDarkness()
		self.darknessRetry = 1
		dlog('obscurite: masque perdu, nouvelle pose dans 1 s')
		return
	end
	self.darknessRetry = (self.darknessRetry or 0) - (tonumber(dt) or 0)
	if self.darknessRetry > 0 then return end
	self.darknessRetry = 1
	local ok, applied = pcall(darkness.apply, cfg)
	if ok and applied == true then
		self.darknessApplied = true
		dlog('obscurite: masque pose')
	else
		pcall(darkness.restore)
		dlog('obscurite: pose impossible (' .. tostring(applied) .. ')')
	end
end

function controller:restoreDarkness()
	if not self.darknessApplied then return end
	self.darknessApplied = false
	local ok, err = pcall(darkness.restore)
	if not ok then dlog('obscurite: retrait ERREUR: ' .. tostring(err)) end
end

--- Batterie et infection survivent à une sauvegarde rechargée. Le jeu enregistre
-- les « facts » du joueur (actor.lua:383 setFact, 387 getFact) : de simples nombres,
-- que le jeu sans le mod relit sans s'en servir.
local function keepFact(name, value)
	local player = getPlayerActor and getPlayerActor() or nil
	if player and player.setFact then player:setFact(name, value) end
end

--- Valeur gardée, ou nil hors d'une partie reprise ou si elle est illisible.
function controller:keptFact(name)
	local player = self.resumed and getPlayerActor and getPlayerActor() or nil
	local value = player and player.getFact and player:getFact(name)
	return type(value) == 'number' and value == value and value or nil
end

--- Lunettes et batterie, avec le mutator Vision nocturne seul. Lit l'état des
-- lunettes, coupe celles d'une batterie vide, puis règle le noir. Ni jauge ni texte : le son
-- et la teinte de la vision nocturne disent la charge.
-- Sans éclairage du mod (config.lighting coupé), la vue reste celle d'avant.
function controller:updateNightBattery(dt)
	if not (self.features.night and self.currentWorldObj ~= nil and self.lightingApplied) then
		return
	end
	local cfg = config.battery or {}
	local active = nil
	if not self:isPlayerDead() then active = lighting.nvgActive() end
	-- Jamais allumées : activation échouée, on n'assombrit que les cinématiques
	-- (celle du début peut passer avant l'allumage).
	if active == false and self.gogglesOn == nil then
		darkness.setGoggles(not darkness.inCutscene())
		return
	end
	local flicker = 0
	if cfg.enabled then
		if not self.battery then
			self.battery = nvg_battery.new(cfg)
			self.battery:restore(self:keptFact('ds_battery'))
		end
		local event = self.battery:update(dt, active, darkness.inCutscene())
		if event == 'empty' or event == 'refused' then
			lighting.setNVG(false)
		elseif event == 'resume' and not (self.sewers and self.sewers.rage) then
			-- Sous adrénaline, les lunettes restent retirées (rage_view.lua les rend ensuite).
			lighting.setNVG(true)
		end
		if event then active = lighting.nvgActive() end
		keepFact('ds_battery', self.battery:saved())
		local reduced = config.hud and config.hud.overlay and config.hud.overlay.reducedMotion
		if hud.isZombie and hud.isZombie() then
			-- mode Zombie : les lunettes le disent (scripts/visor_signs.lua)
			flicker = require('scripts/visor_signs').battery(self.battery, dt, reduced, event,
				self:isPlayerDead() or darkness.inCutscene())
		elseif not reduced then
			flicker = self.battery:flicker()
		end
	end
	if active and self.gogglesOn == false then
		lighting.softenNVGStart(config.lighting.nvgStart)
	end
	if active ~= nil then self.gogglesOn = active end
	darkness.setGoggles(active, flicker)
end

--- Carte de la campagne SOURDINE : la contamination ne vient que de la morsure.
function controller:biteOnly()
	return sourdine.isMap(self.currentMapID) == true
end

--- Mutator Infection (scripts/infection.lua), en partie et joueur vivant.
function controller:updateInfection(dt)
	if not self.features.infection or not self.mode or self:isPlayerDead() then
		if self.infection then self.infection:stop() end
		self.infection = nil
		return
	end
	self.infection = self.infection or infection.start(config.infection, {
		log = dlog, biteOnly = self:biteOnly(), level = self:keptFact('ds_infection'), exposure = self:keptFact('ds_exposure'),
	})
	if self.infection.model then self.infection.model.brake = self.infectionBrake end
	self.infection:update(dt, getPlayerActor and getPlayerActor() or nil,
		darkness.inCutscene() or self.sheltered)
	local level, exposure = self.infection:saved()
	keepFact('ds_infection', level)
	keepFact('ds_exposure', exposure)
end

--- Mutator Morts qui se relèvent (scripts/rising.lua). Joueur mort ou cinématique :
-- les corps attendent. Décoché ou en panne : ils meurent pour de bon.
function controller:updateRising(dt)
	if not self.features.rising or not self.mode then
		if self.rising then self.rising:stop(true) end
		self.rising = nil
		return
	end
	self.rising = self.rising or rising.start(config.rising, self,
		self.makeRng((self.rngState or 1) + 104729))
	-- Accalmie des égouts (sewer_horde.lua) : aucun mort ne se relève.
	local calm = self.sewerHorde and self.sewerHorde.phase == 'pause'
	if self:isPlayerDead() or darkness.inCutscene() or self.sheltered or calm then dt = 0 end
	self.rising:update(dt, getPlayerActor and getPlayerActor() or nil)
end

--- Corps au sol qui vont se relever : ils gardent leur place sous les plafonds.
function controller:risingBodies()
	return self.rising and self.rising:count() or 0
end

--- Cracheurs : tir, projectiles et rendu. Appelé après la chasse, qui laisse
-- tranquille un zombie en train de viser (isZombieBusy).
function controller:updateSpitters(dt)
	if self.currentWorldObj == nil or not config.spitter then return end
	if not self.spitter then
		self.spitter = spitter.get(config.spitter, {
			onWindup = function(_, _, npc, kind)
				-- le bras : un effort d'abord, l'arrachement quand il cède
				audio_director.playAt(kind == 'arm' and 'ds_external_retch_spitter' or 'ds_fung_pluck', npc)
			end,
			onTear = function(_, _, npc) audio_director.playAt('ds_fung_rip', npc) end,
			onSpit = function(_, _, npc) audio_director.playAt('ds_fung_whoosh', npc) end,
			onSplash = function(x, y, _, kind)
				audio_director.play(kind == 'bunch' and 'ds_fung_burst' or 'ds_fung_thud', x, y)
			end,
			onCarpet = function(x, y) audio_director.play('ds_fung_sizzle', x, y) end,
			onRegrow = function(_, _, npc) audio_director.playAt('ds_fung_grow', npc) end,
			armSprite = function(npc)
				local zombie_anim = require('scripts/zombie_anim')
				return zombie_anim.quadOf(npc.animVar or '', 'pose_limb_1')
			end,
			onHit = function()
				run_report.hurt('spitter')
				if self.infection and not self:biteOnly() then self.infection:onAcid() end
			end,
		})
		self.spitter:reset()
	end
	if not self.spitter:isApplied() then
		self.spitterRetry = (self.spitterRetry or 0) - dt
		if self.spitterRetry > 0 then return end
		self.spitterRetry = 1
		self.spitter:restore()
		if not self.spitter:apply() then return end
	end
	self.spitter:update(dt, {
		zombies = self.zombies,
		player = getPlayerActor and getPlayerActor() or nil,
		world = self.currentWorldObj,
		damageMult = wave_director.damageMultForWave(config.waves,
			self.director and self.director.wave or 1) * waveScale(self, 'waveDamage'),
	})
end

--- Module des explosifs, relié au son, au sang, à la taille et à l'explosion.
function controller:exploderModule()
	if self.exploder or not config.exploder then return self.exploder end
	self.exploder = exploder.get(config.exploder, {
		swell = zombie_types.setSwell,
		isEnemy = function(target) return global_mode.shouldConvert(target) end,
		explode = function(entry, cfg)
			cfg.onVictim = function(target)
				if target == getPlayerActor() then run_report.hurt('exploder') end
				death_effects.markVictim(self.deathEffects, target, entry.depth)
			end
			cfg.fungal = true
			self.activeExplosionDepth = entry.depth
			local ok = death_effects.explode(entry, cfg)
			self.activeExplosionDepth = nil
			return ok
		end,
		onFuse = function(_, _, npc, time) -- touché par une balle : le son court, calé sur la fin
			local short = (time or math.huge) <= (config.exploder.shotFuse or 0)
			audio_director.playAt(short and 'ds_exploder_shot' or 'ds_exploder_fuse', npc)
		end,
		onStop = function(npc) audio_director.hush(npc, 'fuse') end,
		onDisarm = function(x, y, npc, lit)
			audio_director.hush(npc, 'fuse')
			audio_director.play('ds_empty_click', x, y)
			-- La règle, dite une fois, au premier désamorçage d'une mèche allumée.
			if lit and not self.introShown.disarm then
				self.introShown.disarm = true
				hud.message(_T and _T('ds_msg_exploder_defused',
					'Sac de spores désamorcé — une balle l\'aurait fait éclater')
					or 'Spore sac defused', 3)
			end
		end,
		onBurst = function(x, y, npc)
			audio_director.play('ds_exploder_burst', x, y)
			for i = 1, npc and npc.createBlood and 5 or 0 do
				local angle = i * 2 * math.pi / 5
				pcall(npc.createBlood, npc, zombie_types.bloodTypeID,
					math.floor(22 * math.cos(angle)), math.floor(22 * math.sin(angle)))
			end
		end,
	})
	self.exploder:reset()
	spore_burst.reset()
	return self.exploder
end

--- Explosifs : mèches, explosions et rendu. Appelé après la chasse.
function controller:updateExploders(dt)
	spore_burst.update(dt) -- éclosions : le temps s'arrête avec la partie
	if self.currentWorldObj == nil then return end
	local module = self:exploderModule()
	if not module then return end
	if not module:isApplied() then
		self.exploderRetry = (self.exploderRetry or 0) - dt
		if self.exploderRetry <= 0 then
			self.exploderRetry = 1
			module:apply()
		end
	end
	module:update(dt, {
		zombies = self.zombies,
		player = getPlayerActor and getPlayerActor() or nil,
		world = self.currentWorldObj,
		damageMult = 1, -- l'explosif applique lui-même la difficulté du jeu
		healthMult = wave_director.healthMultForWave(config.waves,
			math.max(1, self.director and self.director.wave or 1))
			* difficultyPreset().healthMult,
	})
end

--- Portes qui résistent et barricades, avec Zombie seulement. Avant les coups
-- contre le joueur : un zombie retenu frappe d'abord la porte.
function controller:updateBarricades(dt)
	if self.currentWorldObj == nil or not self.features.zombie or not config.barricade then return end
	if not self.barricade then
		-- Les autres langues ; fr et en sont chargés au démarrage.
		local loaded, why = pcall(require, 'localization/barricade')
		if not loaded then log.write('barricade : textes : ' .. tostring(why)) end
		self.barricade = barricade.get(config.barricade, {
			isBusy = function(z) return self:isZombieBusy(z) end,
			promptText = function(nailed, max, left)
				return string.format(_T and _T('ds_barricade_prompt', 'Barricade %d/%d (planks: %d)')
					or 'Barricade %d/%d (planks: %d)', nailed, max, left)
			end,
			onPlanks = function(gained, total)
				hud.message(string.format(_T and _T('ds_barricade_planks', 'Planks +%d — %d in stock')
					or 'Planks +%d — %d in stock', gained, total), 3)
			end,
		})
		self.barricade:reset()
	end
	self.barricade:update(dt, {
		zombies = self.zombies,
		player = getPlayerActor and getPlayerActor() or nil,
		wave = self.director and self.director.wave or nil,
		dark = self.darknessApplied,
		goggles = self.gogglesOn,
		stayOut = campaign.isMission(self.currentMapID),
		mapID = self.currentMapID,
		story = campaign.isMission(self.currentMapID) or antidote.isMap(self.currentMapID)
			or require('scripts/sourdine_campaign').isMap(self.currentMapID),
		sealed = open_doors.keeps(self.currentMapID),
		doors = self.currentWorldObj.objects,
		now = self.gameTime or 0, -- date des bruits entendus (__dsHeard)
	})
end

--- Herbes, moisissure et usure sur la carte, avec Zombie seulement (scripts/decay.lua).
function controller:updateDecay()
	if self.currentWorldObj == nil or not self.features.zombie then return end
	self.decay = self.decay or decay.new()
	self.decay:apply(self.currentWorldObj)
	self.fungus = self.fungus or fungus.new() -- champignons sur les murs et à leur pied
	self.fungus:apply(self.currentWorldObj, safe_zone.rects(self.currentMapID))
	self.fungusGlow = self.fungusGlow or require('scripts/fungus_glow').new() -- lueurs dans le noir
	self.fungusGlow:apply(self.currentWorldObj, safe_zone.rects(self.currentMapID), self.currentMapID)
	broken_doors.draw()
end

--- Règle la mort d'un explosif, une seule fois. nil pour une autre classe.
function controller:settleExploder(z, depth)
	if z.category ~= exploder.CATEGORY then return nil end
	local module = self:exploderModule()
	return module and module:onDeath(z, nil, nil, depth)
end

--- Hurleurs : préparation, cri et rendu. Appelé après la chasse. Sans rendu, le
-- cri et son signal sonore fonctionnent encore.
function controller:updateScreamers(dt)
	if self.currentWorldObj == nil or not config.screamer then return end
	if not self.screamer then
		self.screamer = screamer.get(config.screamer, {
			swell = zombie_types.setSwell,
			isDisabled = function(npc) return horde_ai.isPhysicalState(horde_ai.stateID(npc)) end,
			onInhale = function(_, _, npc) audio_director.playAt('ds_screamer_inhale', npc) end,
			onScream = function(_, _, npc)
				audio_director.hush(npc, 'inhale')
				audio_director.playAt('ds_screamer_scream', npc)
				dlog('un hurleur a crie')
			end,
			onStop = function(npc)
				audio_director.hush(npc, 'inhale')
				audio_director.hush(npc, 'scream')
			end,
		})
		self.screamer:reset()
	end
	if not self.screamer:isApplied() then
		self.screamerRetry = (self.screamerRetry or 0) - dt
		if self.screamerRetry <= 0 then
			self.screamerRetry = 1
			self.screamer:apply()
		end
	end
	self.screamer:update(dt, {
		zombies = self.zombies,
		player = getPlayerActor and getPlayerActor() or nil,
		world = self.currentWorldObj,
	})
end

--- Un hurleur de plus dépasserait-il config.screamer.maxAlive ? Les ennemis
-- convertis de la carte ne comptent pas : ils étaient déjà là.
function controller:screamersFull()
	local count = 0
	for _, z in ipairs(self.zombies or {}) do
		if z.category == screamer.CATEGORY and not z.converted then count = count + 1 end
	end
	return count >= (config.screamer and config.screamer.maxAlive or 0)
end

--- Compteurs du mode global : tanks vivants et caisses non approchées.
function controller:globalCounts()
	local tanks, crates = 0, 0
	for _, z in ipairs(self.zombies) do
		if z.category == 'tank' then tanks = tanks + 1 end
	end
	if self.globalState and self.globalState.crates then
		for _, c in ipairs(self.globalState.crates) do
			if not c.triggered and not c.collected and global_mode.isObjectActive(c.obj) then
				crates = crates + 1
			end
		end
	end
	return tanks, crates
end

--- Valeurs affichées par le HUD contextuel, ou nil hors partie.
function controller:hudModel()
	if self.director and not self.director.inerte then
		local s = self.director:getHUDState()
		local waiting = s.state == 'preparation' or s.state == 'intermission'
		-- alive : tout zombie en chasse, survivants des vagues passées compris.
		-- sleeping : rôdeurs et statues encore immobiles, jamais dans alive.
		local awake, sleeping, tanks = self:livingCounts()
		return {
			kind = 'waves', state = s.state, wave = s.wave, alive = awake,
			sleeping = sleeping, queued = s.queued, tanks = tanks,
			countdown = waiting and s.timer or nil,
			combat = s.state == 'spawning' or s.state == 'combat',
		}
	end
	if self.mode == 'global' then
		local tanks, crates = self:globalCounts()
		return { kind = 'global', state = 'global', alive = #self.zombies,
			tanks = tanks, crates = crates, combat = false,
			escape = self.escape and self.escape:hudState() or nil }
	end
	return nil
end

--- HUD contextuel : enregistrement (réessayé une fois par seconde, comme les
-- nuages) puis valeurs, recalculées dix fois par seconde.
function controller:updateHud(dt)
	-- Vision nocturne seule : la couche ne sert qu'à la jauge des lunettes.
	if self.currentWorldObj == nil or (self.mode == 'night' and not self.battery) then return end
	if not hud.overlayActive() then
		self.hudRetry = (self.hudRetry or 0) - dt
		if self.hudRetry > 0 then return end
		self.hudRetry = 1
		if not hud.applyOverlay(self.modDirectory) then return end
		dlog('hud contextuel: couche enregistree')
	end
	self.hudTimer = (self.hudTimer or 0) - dt
	if self.hudTimer <= 0 then
		self.hudTimer = 0.1
		self.hudValues = self:hudModel()
	end
	hud.tick(self.hudValues, dt)
	hurt_view.update(getPlayerActor and getPlayerActor() or nil, hud.hurt)
end

--- Recolte les points d'apparition (position_marker) de la map courante.
function controller:collectSpawnPoints()
	self.spawnPoints = {}
	-- les IDs sont generes par tools/map_antidote/carte_quarantaine.py (map historique
	-- 'quarantine') ou poses par files/scripts/quarantaine_recette.lua (map 'quarantine_usine',
	-- recette sur iv1_5) : position_marker_u_1..N, lus jusqu'au premier absent (32 max)
	for i = 1, 32 do
		local id = 'position_marker_u_' .. i
		local obj = game.getObjectByID(id)
		if obj then
			local x, y = obj:getCenter()
			self.spawnPoints[#self.spawnPoints + 1] = { x = x, y = y, id = id }
			dlog('point de spawn ' .. id .. ' @ ' .. tostring(x) .. ',' .. tostring(y))
		else
			break
		end
	end
	dlog('total points de spawn: ' .. #self.spawnPoints)
end

--- Donne l'armement de depart au joueur.
-- Pattern canonique observe dans game/player/player_controller.lua (postLoad,
-- ligne 7692) et game/world/world.lua (giveLevelLoadoutAmmo, ligne 1275) :
--   local w = weapons:instantiate(id)
--   w:setOwner(player)                      -- owner requis par le code camera
--   player:addWeapon(w, false, nil, nil, true)
-- (setWeapon seul ne definit pas owner -> crash getCameraZoomMultiplier)
function controller:givePlayerLoadout()
	-- apply + postLoad ne doivent jamais empiler un second P320 et 36 munitions.
	if self.playerWeaponGiven then return true end
	local player = getPlayerActor()
	if not player then
		dlog('getPlayerActor() a retourne nil — pas de joueur?')
		return false
	end
	local ammoCfg = config.ammo
	-- RESET_FINISHED restaure le joueur et ses armes via playerSaveData. Réutiliser
	-- le P320 éventuel au lieu d'en instancier un doublon (getWeaponByID est l'API
	-- utilisée par player_throwing_weapon.lua pour restaurer une arme sauvée).
	local existing = nil
	if player.getWeaponByID then
		-- Le pistolet choisi au menu d'équipement compte : pas de P320 en plus.
		for _, id in ipairs(equipment.PISTOLS) do
			pcall(function() existing = existing or player:getWeaponByID(id) end)
		end
	end
	-- Partie reprise d'ANTIDOTE ou de QUARANTAINE : le choix « sans pistolet » reste.
	local chosen = self.resumed and equipment.MAPS[self.currentMapID]
	local kept = chosen and not existing and equipment.carries(player)
	if existing then
		self.playerWeapon = existing
		dlog('P320 restauré réutilisé, pas de doublon')
	elseif not kept then
		local ok, err = pcall(function()
			local w = weapons:instantiate(ammoCfg.pistolWeaponID)
			if not w then error('instantiate a retourne nil pour ' .. ammoCfg.pistolWeaponID) end
			if w.setOwner then w:setOwner(player) end
			player:addWeapon(w, false, nil, nil, true)
			self.playerWeapon = w
		end)
		dlog('addWeapon ' .. ammoCfg.pistolWeaponID .. ': ' .. tostring(ok) .. (ok and '' or (' err=' .. tostring(err))))
		if not ok then return false end
	end
	-- Fixer la réserve à la valeur de début de run. giveAmmo ajoutant des
	-- cartouches, il donnerait 36 + ancien stock après un reset moteur.
	-- Sauvegarde rechargée : l'arme et ses munitions sont celles du joueur, le jeu
	-- enregistre même « Start » après la dotation. Les fixer en retirait ou en offrait.
	local okAmmo, errAmmo = pcall(function()
		if self.resumed and (existing or kept) then return end
		if player.setAmmo then
			player:setAmmo(ammoCfg.pistolAmmoID, ammoCfg.startReserve)
		else
			local current = player:getAmmo(ammoCfg.pistolAmmoID) or 0
			local delta = ammoCfg.startReserve - current
			if delta > 0 then
				player:giveAmmo(ammoCfg.pistolAmmoID, delta)
			elseif delta < 0 and player.removeAmmo then
				player:removeAmmo(ammoCfg.pistolAmmoID, -delta)
			end
		end
	end)
	dlog('reserve ' .. ammoCfg.pistolAmmoID .. ' fixée à ' .. ammoCfg.startReserve
		.. ': ' .. tostring(okAmmo) .. (okAmmo and '' or (' err=' .. tostring(errAmmo))))
	if not okAmmo then return false end
	-- modele pur : loadout initial puis resynchronisation depuis l'etat reel
	if not self.economy then
		self.economy = ammo_economy.new(ammoCfg)
	end
	self.economy:reset()
	-- Aligne le modèle sur l'instance réelle (mods d'arme et chambre incluse).
	local modelWeapon = self.economy.weapons[ammoCfg.pistolWeaponID]
	if modelWeapon and self.playerWeapon then
		modelWeapon.magSize = self.playerWeapon.magSize or modelWeapon.magSize
		modelWeapon.chamberAmount = self.playerWeapon.chamberAmount or modelWeapon.chamberAmount
		modelWeapon.reserveCap = self.playerWeapon.maxAmmo or modelWeapon.reserveCap
	end
	-- Le fusil repris d'une sauvegarde est déjà « donné » : pas de cartouches en plus.
	if chosen then self:adoptShotgun(player) end
	self:syncEconomyFromGame()
	self.playerWeaponGiven = true
	return true
end

--- Équipe réellement le P320 après l'éventuelle lame du mode Zombie.
-- addWeapon(..., nil, true) ajoute l'arme et ses munitions de départ mais ne
-- la sélectionne pas forcément si une autre arme est déjà active. Le postLoad
-- vanilla (player_controller.lua:7692) utilise _equipWeapon(weapon) après
-- addWeapon ; le owner est déjà défini par givePlayerLoadout/giveBlade.
function controller:equipPlayerLoadout()
	local player = getPlayerActor and getPlayerActor() or nil
	if not player or not self.playerWeapon then return false end
	if not player._equipWeapon then
		dlog('equipement P320 impossible : player:_equipWeapon absent')
		return false
	end
	local ok, err = pcall(function() player:_equipWeapon(self.playerWeapon) end)
	dlog('equipement P320 : ' .. tostring(ok) .. (ok and '' or (' err=' .. tostring(err))))
	return ok
end

--- Inscrit au modèle de munitions le fusil que tient le joueur, s'il en a un.
function controller:adoptShotgun(player)
	local ammoCfg = config.ammo
	for _, id in ipairs(equipment.SHOTGUNS) do
		local ok, shotgun = pcall(player.getWeaponByID, player, id)
		if ok and shotgun then
			self.shotgunWeapon, self.shotgunGiven = shotgun, true
			self.economy:addWeapon(ammoCfg.shotgunWeaponID, shotgun.magSize or ammoCfg.shotgunMagSize,
				ammoCfg.shotgunAmmoID, shotgun.maxAmmo or ammoCfg.shotgunReserveCap,
				shotgun.mag, shotgun.chamberAmount or 0)
			return
		end
	end
end

--- Le joueur a validé son équipement : le jeu a retiré toutes les armes et munitions
-- puis donné les siennes. Le mod reprend ses références, ramène les réserves à celles
-- de début de partie (le menu les remplit au maximum) et rend la lame.
function controller:adoptLoadout()
	local player = getPlayerActor()
	if not player then return end
	local ammoCfg = config.ammo
	local function owned(ids)
		for _, id in ipairs(ids) do
			local ok, weapon = pcall(player.getWeaponByID, player, id)
			if ok and weapon then return weapon end
		end
	end
	local hadBlade = self.bladeGiven
	self.playerWeapon = owned(equipment.PISTOLS)
	self.shotgunWeapon = owned(equipment.SHOTGUNS)
	self.shotgunGiven = self.shotgunWeapon ~= nil
	local bow = owned(equipment.BOWS)
	self.playerWeaponGiven = (self.playerWeapon or self.shotgunWeapon or bow) ~= nil
	-- Aucune arme à distance choisie : la horde ne se combat pas à la lame.
	if not self.playerWeaponGiven then self:givePlayerLoadout() end
	local function reserve(ammoID, amount)
		local ok, err = pcall(function()
			if player.setAmmo then return player:setAmmo(ammoID, amount) end
			local delta = amount - (player:getAmmo(ammoID) or 0)
			if delta > 0 then
				player:giveAmmo(ammoID, delta)
			elseif delta < 0 then
				player:removeAmmo(ammoID, -delta)
			end
		end)
		if not ok then dlog('reserve ' .. ammoID .. ' : ' .. tostring(err)) end
	end
	if self.playerWeapon then reserve(ammoCfg.pistolAmmoID, ammoCfg.startReserve) end
	if self.shotgunWeapon then reserve(ammoCfg.shotgunAmmoID, ammoCfg.shotgunStartReserve) end
	self.economy = self.economy or ammo_economy.new(ammoCfg)
	self.economy:reset()
	self:adoptShotgun(player)
	self:syncEconomyFromGame()
	self.bladeGiven, self.bladeWeapon = false, nil
	if hadBlade then self:giveBlade() end
	local weapon = self.playerWeapon or self.shotgunWeapon or bow
	if weapon and player._equipWeapon then
		local ok, err = pcall(player._equipWeapon, player, weapon)
		if not ok then dlog('arme en main : ' .. tostring(err)) end
	end
end

--- Deblocage du fusil a pompe a la vague configurée (une seule fois par run).
-- Pattern canonique de dotation observe (player_controller.lua:7692) :
--   local w = weapons:instantiate(id) ; w:setOwner(player) ;
--   player:addWeapon(w, false, nil, nil, true)
-- puis munitions via player:giveAmmo(ammoID, quantite) (ammo_pickup.lua).
function controller:giveShotgun()
	if self.shotgunGiven then return end
	local ammoCfg = config.ammo
	local player = getPlayerActor()
	if not player then return end
	-- Partie reprise ou niveau de campagne : addWeapon ne refuse pas un second
	-- Remington (player_controller.lua:3157), le sien sert donc.
	local w = nil
	pcall(function() w = player:getWeaponByID(ammoCfg.shotgunWeaponID) end)
	local ok, err = pcall(function()
		if not w then
			w = weapons:instantiate(ammoCfg.shotgunWeaponID)
			if not w then error('instantiate a retourne nil pour ' .. ammoCfg.shotgunWeaponID) end
			if w.setOwner then w:setOwner(player) end
			player:addWeapon(w, false, nil, nil, true)
		end
		player:giveAmmo(ammoCfg.shotgunAmmoID, ammoCfg.shotgunStartReserve)
	end)
	if not ok then
		dlog('echec dotation fusil a pompe : ' .. tostring(err))
		return
	end
	self.shotgunGiven = true
	self.shotgunWeapon = w
	-- Valeurs lues sur l'instance réelle : Remington = tube 5 + chambre 1,
	-- réserve max 25. Les replis de config sont uniquement la meme calibration.
	local magSize = w.magSize or ammoCfg.shotgunMagSize
	local chamber = w.chamberAmount or ammoCfg.shotgunChamberAmount or 0
	local loaded = type(w.mag) == 'number' and w.mag or (magSize + chamber)
	local reserveCap = w.maxAmmo or ammoCfg.shotgunReserveCap or ammoCfg.reserveCap
	local reserve = ammoCfg.shotgunStartReserve
	pcall(function() reserve = player:getAmmo(ammoCfg.shotgunAmmoID) or reserve end)
	if self.economy then
		self.economy:addWeapon(ammoCfg.shotgunWeaponID, magSize,
			ammoCfg.shotgunAmmoID, reserveCap, loaded, chamber)
		self.economy.reserves[ammoCfg.shotgunAmmoID] = math.max(0, math.min(reserve, reserveCap))
		self:syncEconomyFromGame()
	end
	dlog('fusil a pompe debloque : ' .. ammoCfg.shotgunWeaponID .. ' '
		.. loaded .. ' charges + ' .. reserve .. ' x ' .. ammoCfg.shotgunAmmoID)
	local fmt = _T and _T('ds_msg_shotgun_unlock', 'Shotgun unlocked — %d loaded + %d reserve')
		or 'Shotgun unlocked — %d loaded + %d reserve'
	local okMsg, msg = pcall(string.format, fmt, loaded, reserve)
	hud.message(okMsg and msg or 'Shotgun unlocked', 4)
	audio_director.play('ds_pickup_ammo')
end

--- Lit le total chargé, chambre comprise. `weapon.mag` est la source réelle ;
-- getMagRemainder() ne sert que de repli aux anciennes instances sans champ mag.
local function readTotalMag(weapon)
	if not weapon then return nil end
	if type(weapon.mag) == 'number' then return weapon.mag end
	if weapon.getMagRemainder then
		local ok, remainder = pcall(weapon.getMagRemainder, weapon)
		if ok then return remainder end
	end
	return nil
end

--- Resynchronise le modele de munitions depuis l'etat REEL du jeu.
-- Chaque arme est lue separément : une erreur 12G ne bloque pas le P320.
function controller:syncEconomyFromGame()
	if not self.economy then return end
	local player = getPlayerActor()
	if not player then return end
	local ammoCfg = config.ammo
	local function syncOne(weaponID, weapon, ammoID)
		if not weapon or not self.economy.weapons[weaponID] then return end
		local model = self.economy.weapons[weaponID]
		model.magSize = weapon.magSize or model.magSize
		model.chamberAmount = weapon.chamberAmount or model.chamberAmount
		model.reserveCap = weapon.maxAmmo or model.reserveCap
		local reserve = player:getAmmo(ammoID)
		self.economy:syncFromGame(weaponID, readTotalMag(weapon), reserve)
	end
	pcall(function()
		syncOne(ammoCfg.pistolWeaponID, self.playerWeapon, ammoCfg.pistolAmmoID)
	end)
	pcall(function()
		syncOne(ammoCfg.shotgunWeaponID, self.shotgunWeapon, ammoCfg.shotgunAmmoID)
	end)
	-- L'alerte de munitions basses suit l'arme réellement sélectionnée.
	pcall(function()
		local current = player.getWeapon and player:getWeapon() or player.weapon
		local activeID = current and current.id or nil
		if current == self.playerWeapon then activeID = ammoCfg.pistolWeaponID end
		if current == self.shotgunWeapon then activeID = ammoCfg.shotgunWeaponID end
		if activeID and self.economy.weapons[activeID] then
			self.economy:setActiveWeapon(activeID)
		end
	end)
end

--- Etat des munitions pour le HUD (modele resynchronise, arme active).
function controller:getAmmoState()
	if not self.economy then return nil end
	local ammoCfg = config.ammo
	local activeID = self.economy.activeWeapon or ammoCfg.pistolWeaponID
	local w = self.economy.weapons[activeID]
	if not w then return nil end
	return {
		weaponID = activeID,
		mag = w.mag,
		magSize = ammo_economy.capacity(w),
		reserve = self.economy:getReserve(w.ammoID),
		total = self.economy:totalActive(),
		low = self.economy:isLowAmmo(),
	}
end

--- Sons de grognement par categorie (assets originaux generes par
-- tools/generate_audio.py, enregistres dans audio_director.registerAll).
local GROAN_SOUND = {
	normal   = 'ds_external_moan_normal',
	sprinter = 'ds_external_growl_sprinter',
	tank     = 'ds_external_moan_tank',
	spitter  = 'ds_external_gargle_spitter',
	exploder = 'ds_external_wheeze_exploder',
	screamer = 'ds_external_whimper_screamer',
	elder    = 'ds_elder_voice',
}
local GROAN_FALLBACK = {
	normal   = 'ds_growl_normal',
	sprinter = 'ds_screech_sprinter',
	tank     = 'ds_growl_tank',
	spitter  = 'ds_screech_sprinter',
	exploder = 'ds_growl_normal',
	screamer = 'ds_screech_sprinter',
	elder    = 'ds_elder_voice',
}

local function voiceOf(z) return z.elder and 'elder' or z.category end

local function groanSound(category)
	local primary = GROAN_SOUND[category] or GROAN_SOUND.normal
	local fallback = GROAN_FALLBACK[category] or GROAN_FALLBACK.normal
	-- Une variante externe chargée prime sur le repli synthétique, même si
	-- l'autre timbre a échoué. play() choisit ensuite la variante aléatoire.
	local variants = audio_director.voiceVariants and audio_director.voiceVariants[primary]
	if variants and audio_director.isLoaded then
		for _, variant in ipairs(variants) do
			local failed = audio_director.failed and audio_director.failed[variant]
			if not failed and audio_director.isLoaded(variant) then return primary end
		end
		return fallback
	end
	if audio_director.failed and audio_director.failed[primary] then return fallback end
	return primary
end

--- Remplace la parole des zombies par des grognements.
-- Le goon de base tient des dialogues (bulles talkText) : attemptTalk
-- (actor.lua proto child37 line 2147) instancie talkTextObject + rollText,
-- setTalkText affiche un texte direct. On neutralise les DEUX chemins par
-- INSTANCE (masquage dans la chaine __index, sans toucher aux classes
-- partagees ni aux autres NPC du jeu) et on joue a la place un grognement
-- positionnel de la categorie (sound:playWorld via audio_director.playAt),
-- avec le zombie comme parent pour que la source 3D suive ses deplacements.
-- Anti-spam : cooldown de 4 s par instance (love.timer.getTime).
function controller:applyZombieVoice(npc, category)
	-- pas feutrés (actor.playFootstep lit ces champs sur l'instance)
	local steps = config.audio and config.audio.footstepFactor
	if steps and not npc.__dsSoftSteps then
		npc.__dsSoftSteps = true
		for _, field in ipairs({ 'footstepSoundMultiplierActor', 'minimumFootstepSoundVolume',
			'maxFootstepSoundVolume' }) do
			if type(npc[field]) == 'number' then npc[field] = npc[field] * steps end
		end
	end
	local soundName = groanSound(category)
	local lastGroan = -10
	local owner = self
	npc.attemptTalk = function(self, textID, force)
		local now = owner.gameTime or 0
		if now - lastGroan >= 4 and not special_waves.isSilent(owner) then
			lastGroan = now
			audio_director.playAt(soundName, self, nil, true)
		end
		return nil
	end
	npc.setTalkText = function(self, ...)
		return nil
	end
end

--- Enveloppe createBlood sur UNE instance zombie. Le vrai actor:createBlood
-- crée un blood_splatter et le retourne ; on conserve ce retour pour pouvoir
-- supprimer les plus anciens et garantir le plafond de décals.
function controller:wrapZombieBlood(npc)
	if not npc or not npc.createBlood then return false end
	if not npc.__dsGreen then npc.__dsGreen = zombie_types.greenBlood(npc) or nil end
	if npc.__dsBloodWrapped then
		npc.__dsBloodOwner = self
		return true
	end
	local originalCreateBlood = npc.createBlood
	npc.__dsBloodOwner = self
	npc.__dsBloodWrapped = true
	npc.createBlood = function(actorSelf, requestedType, dx, dy)
		local owner = actorSelf.__dsBloodOwner
		if not owner then return nil end
		return owner:createZombieBlood(actorSelf, originalCreateBlood,
			requestedType, dx, dy)
	end
	return true
end

--- Supprime le plus ancien splat tracké. Si le moteur refuse la suppression,
-- on ne crée pas de nouveau splat : mieux vaut moins de sang qu'une fuite.
function controller:removeOldestBlood()
	for i = 1, #self.bloodSplats do
		local splat = self.bloodSplats[i]
		local ok = pcall(function()
			if splat and splat.remove then splat:remove() end
		end)
		if ok then
			table.remove(self.bloodSplats, i)
			return true
		end
	end
	return false
end

--- Appelle le vrai createBlood avec le type vert enregistré par le runtime.
-- Le repli vanilla est explicitement journalisé si l'API de type custom a
-- échoué ; on ne simule jamais une couleur avec un faux objet.
function controller:createZombieBlood(npc, originalCreateBlood, requestedType, dx, dy)
	local fx = config.fx or {}
	local cap = math.floor((fx.maxBloodSplats or 0) * settings.scale('blood'))
	if cap <= 0 then return nil end
	-- « Gore » baissé en cours de partie : le surplus part aussi.
	while #self.bloodSplats >= cap do
		if not self:removeOldestBlood() then return nil end
	end
	local bloodType = requestedType or 'death_1_blood'
	if zombie_types.bloodRegistered then
		bloodType = zombie_types.poolType(requestedType)
	end
	local ok, splat = pcall(originalCreateBlood, npc, bloodType,
		tonumber(dx) or 0, tonumber(dy) or 0)
	if not ok or not splat then
		if not ok then dlog('createBlood a échoué : ' .. tostring(splat)) end
		return nil
	end
	-- Jamais dans une sauvegarde : le jeu y note le numéro du type, et plante au
	-- chargement si le mod n'a pas inscrit le sien (blood_splatter.lua:39).
	splat.canSave = false
	-- tournée au hasard : deux flaques ne se ressemblent pas
	if zombie_types.bloodRegistered and splat.setAngle then pcall(splat.setAngle, splat, math.random() * 2 * math.pi) end
	self.bloodSplats[#self.bloodSplats + 1] = splat
	return splat
end

--- Nettoie les références de décals lors d'un changement de world/arrêt.
function controller:clearBloodSplats()
	for _, splat in ipairs(self.bloodSplats or {}) do
		pcall(function() if splat and splat.remove then splat:remove() end end)
	end
	self.bloodSplats = {}
end

local MOVE_SOUND = {
	sprinter = 'ds_run_sprinter',
	tank = 'ds_step_tank',
}

local function playAtActor(soundName, npc)
	audio_director.playAt(soundName, npc, config.audio and config.audio.footstepFactor)
end

--- Grognements : chaque zombie a son propre rythme, tiré au hasard, et sa voix
-- d'espèce. Un seul grognement commence par voiceGap ; le plus proche passe
-- d'abord, les autres attendent leur tour. Hors de portée, rien n'est joué :
-- un son lointain et muet prendrait la source d'un zombie proche.
function controller:updateVoices(dt)
	if special_waves.isSilent(self) then return end
	local cfg = config.audio or {}
	local intervals = cfg.voiceIntervals or {}
	local jitter = cfg.voiceJitter or 0
	local function delay(z)
		local base = intervals[voiceOf(z)] or 5
		if self:isDormantZombie(z) then base = base * (cfg.calmVoiceFactor or 1) end
		return base * (1 + jitter * (2 * math.random() - 1))
	end
	self.voiceGate = math.max(0, self.voiceGate - dt)
	-- Entre deux grognements, ceux qui attendent leur tour ne mesurent rien :
	-- la distance ne sert qu'au moment de choisir le plus proche.
	local open = self.voiceGate <= 0
	local best, bestDistance = nil, math.huge
	for _, z in ipairs(self.zombies) do
		if z.actor then
			-- Premier grognement n'importe quand dans l'intervalle.
			z.voiceTimer = (z.voiceTimer or delay(z) * math.random()) - dt
			if open and z.voiceTimer <= 0 then
				local distance = audio_director.audibleDistance(groanSound(voiceOf(z)), z.actor)
				-- trop près : il se tait, sans prendre le tour d'un zombie lointain
				if not distance or cfg.voiceHush and distance <= cfg.voiceHush.quiet then
					z.voiceTimer = delay(z)
				elseif distance < bestDistance then
					best, bestDistance = z, distance
				end
			end
		end
	end
	if not best then return end
	self.voiceGate = cfg.voiceGap or 0
	local _, _, _, refused = audio_director.playAt(groanSound(voiceOf(best)), best.actor,
		self:isDormantZombie(best) and cfg.calmVoiceVolume or nil, true)
	-- Trop de voix plus proches : il garde son tour.
	if refused ~= 'busy' then best.voiceTimer = delay(best) end
end

--- Sons d'ambiance de horde et traces de sang, cadencés par instance.
-- Les attaques utilisent séparément les vrais hooks melee du moteur.
function controller:updateZombieEffects(dt)
	if dt <= 0 then return end
	local fx = config.fx or {}
	-- Un corps invalide au contact peut contaminer celui du joueur.
	pcall(function() body_guard.check(getPlayerActor()) end)
	self:updateVoices(dt)
	local moveCfg = config.audio and config.audio.moveSoundIntervals or {}
	for _, z in ipairs(near_zombies.list(self)) do
		local npc = z.actor
		if npc then
			self:wrapZombieBlood(npc)
			local posOk, x, y = false, nil, nil
			if npc.getCenter then posOk, x, y = pcall(npc.getCenter, npc) end
			local moved = false
			if posOk and x and y then
				if z.lastEffectX and z.lastEffectY then
					local dx, dy = x - z.lastEffectX, y - z.lastEffectY
					moved = (dx * dx + dy * dy) >= ((fx.bloodMoveThreshold or 4) ^ 2)
				else
					z.lastEffectX, z.lastEffectY = x, y
				end
				z.lastEffectX, z.lastEffectY = x, y
			end

			local moveSound = MOVE_SOUND[z.category]
			if moveSound and moved then
				z.moveSoundTimer = (z.moveSoundTimer or 0) - dt
				if z.moveSoundTimer <= 0 then
					playAtActor(moveSound, npc)
					z.moveSoundTimer = moveCfg[z.category] or 2
				end
			end

			if moved and npc.createBlood then
				z.bloodTimer = (z.bloodTimer or 0) - dt
				if z.bloodTimer <= 0 then
					local offset = fx.bloodOffset or 3
					z.bloodSerial = (z.bloodSerial or 0) + 1
					local dx = ((z.bloodSerial % 3) - 1) * offset
					local dy = (((z.bloodSerial + 1) % 3) - 1) * offset
					npc:createBlood(zombie_types.dripID or zombie_types.bloodTypeID, dx, dy)
					z.bloodTimer = fx.bloodInterval or 1.1
				end
			end
		end
	end
end

--- Portée des apparitions autour du joueur : nil (toutes) si moins de trois
-- repères sont entre les deux distances.
function controller:spawnReach(px, py)
	local cfg = config.spawn
	local near = 0
	for _, p in ipairs(self.spawnPoints) do
		if global_mode.distanceInRange(px, py, p.x, p.y, cfg.minDistanceFromPlayer or 0,
			cfg.maxDistanceFromPlayer) then
			near = near + 1
		end
	end
	return near >= 3 and cfg.maxDistanceFromPlayer or nil
end

--- Classe les marqueurs valides par cap depuis le joueur, du plus proche au
-- plus eloigne de l'angle de la vague. Le delta est ramene dans [-pi, pi]
-- pour que les angles 0 et 2*pi soient bien voisins.
function controller:directionalSpawnOrder(px, py, angle)
	local order = {}
	if type(angle) ~= 'number' then return order end
	local minDist = config.spawn.minDistanceFromPlayer or 0
	local reach = self:spawnReach(px, py)
	-- Carte à quartiers : la rue annoncée part de l'avant-poste, où que soit le joueur.
	local origin = self.waveOrigin
	for idx, point in ipairs(self.spawnPoints) do
		local fits
		if origin then
			fits = global_mode.distanceInRange(px, py, point.x, point.y, minDist, nil)
				and global_mode.distanceInRange(origin.x, origin.y, point.x, point.y, 0, config.spawn.maxDistanceFromPlayer)
		else
			fits = global_mode.distanceInRange(px, py, point.x, point.y, minDist, reach)
		end
		if fits then
			local from = origin or { x = px, y = py }
			local bearing = math.atan2(point.y - from.y, point.x - from.x)
			local delta = bearing - angle
			delta = math.abs(math.atan2(math.sin(delta), math.cos(delta)))
			order[#order + 1] = { index = idx, delta = delta }
		end
	end
	table.sort(order, function(a, b)
		if a.delta == b.delta then return a.index < b.index end
		return a.delta < b.delta
	end)
	return order
end

--- Fait apparaitre un zombie en essayant au plus maxSpawnAttempts points.
-- La distance est verifiee sur le marqueur REEL par rapport au joueur. En mode
-- directionnel, les points valides sont tries par proximite angulaire avec la
-- direction de la vague ; sinon on conserve le parcours circulaire historique
-- en commencant par le point choisi par le directeur.
function controller:spawnZombie(category, pointIndex, direction)
	local count = #self.spawnPoints
	if not self.spawnPoints[pointIndex] then
		dlog('point de spawn invalide: ' .. tostring(pointIndex))
		return nil
	end
	local px, py = self:getPlayerPos()
	if not px or not py then
		dlog('spawn annule : position joueur inconnue')
		return nil
	end
	local minDist = config.spawn.minDistanceFromPlayer or 0
	local maxAttempts = math.floor(config.spawn.maxSpawnAttempts or 1)
	local attempts = math.min(count, math.max(0, maxAttempts))
	if direction and direction.directional and type(direction.angle) == 'number' then
		local order = self:directionalSpawnOrder(px, py, direction.angle)
		attempts = math.min(#order, math.max(0, maxAttempts))
		for i = 1, attempts do
			local point = self.spawnPoints[order[i].index]
			local entry = self:spawnZombieAt(category, point.x, point.y)
			if entry then return entry end
		end
		dlog('spawn directionnel annule apres ' .. attempts .. ' essai(s)')
		return nil
	end
	-- À portée limitée, le tirage du directeur ne porte que sur les repères proches.
	local pool, first = self.spawnPoints, pointIndex
	local reach = self:spawnReach(px, py)
	if reach then
		pool = {}
		for _, p in ipairs(self.spawnPoints) do
			if global_mode.distanceInRange(px, py, p.x, p.y, minDist, reach) then
				pool[#pool + 1] = p
			end
		end
		first = (pointIndex - 1) % #pool + 1
		attempts = math.min(attempts, #pool)
	end
	for attempt = 0, attempts - 1 do
		local point = pool[((first - 1 + attempt) % #pool) + 1]
		if global_mode.distanceInRange(px, py, point.x, point.y, minDist, nil) then
			local entry = self:spawnZombieAt(category, point.x, point.y)
			if entry then return entry end
		end
	end
	dlog('spawn annule apres ' .. attempts .. ' essai(s) : distance minimale '
		.. minDist .. ' px ou echec de creation')
	return nil
end

--- PV maximum d'un zombie : 70 (santé de base acteur) x multiplicateurs de vague,
-- de classe, de difficulté et de bonus de vague, x opts.sante des scénarios.
-- Le multiplicateur de classe suit le découpage par mode (champ « healthMultOther »
-- hors mode zombie et pour les convertis, voir zombieCombatIsVanilla) ; z est
-- l'entrée du zombie (nil = zombie neuf du mode courant).
-- Factorisé pour que le spawn et les tests partagent la même formule (verrouillage
-- des PV par classe et du nombre de coups de crosse).
function controller:zombieMaxHealth(category, wave, sante, z)
	local zcfg = config.zombies[category] or {}
	wave = wave or (self.director and self.director.wave) or 1
	if wave < 1 then wave = 1 end -- apparition pendant la préparation
	local classHealthMult = config.zombieCombatValue(zcfg, 'healthMult',
		self:zombieCombatIsVanilla(z)) or 1
	local healthMult = wave_director.healthMultForWave(config.waves, wave) * classHealthMult
		* difficultyPreset().healthMult * waveScale(self, 'waveHealth')
		* (tonumber(sante) or 1)
	return math.max(1, math.floor(70 * healthMult + 0.5))
end

--- Fait apparaitre un zombie d'une categorie aux coordonnees (x, y).
-- Corps commun au mode quarantine (points marqueurs) et au mode global
-- (points de pathfinding valides trouves par global_mode.findPFPoint).
function controller:spawnZombieAt(category, x, y, opts)
	opts = opts or {}
	if category == screamer.CATEGORY and self:screamersFull() then category = 'normal' end
	local className = zombie_types.classFor(category)
	if not className and config.zombies[category] then
		-- Catégorie configurée mais classe non enregistrée : la remettre en file
		-- bloquerait la vague. Un Normal arrive à sa place.
		dlog('classe absente pour ' .. tostring(category) .. ' : normal a la place')
		category = 'normal'
		className = zombie_types.classFor(category)
	end
	if not className then
		dlog('categorie inconnue: ' .. tostring(category))
		return nil
	end
	if not x or not y then
		dlog('coordonnees de spawn invalides: ' .. tostring(x) .. ',' .. tostring(y))
		return nil
	end
	if safe_zone.calm(self, x, y) then return nil end -- planque, et ses abords à la première sortie
	-- Mecanisme calque sur le spawnNPC canonique du jeu
	-- (game/objects/npc_spawn.lua proto child8 line 125, disassembly) :
	--   local npc = actor.new(npcClass)      -- DOT, 1 arg (registeredByID)
	--   npc:assignID() ; npc:setPos(x, y)
	--   local st = npc:getState()
	--   if st:goToAlert() then               -- PASSAGE EN ETAT ALERTE (hostile)
	--     npc:getState():setAlways(true)
	--     npc:getState():setCanSearch(true)
	--     npc:changeSuspicion(2)
	--     npc:setConversationDelay(15)
	--   end
	--   npc:filterEnemies() ; npc:onPlacedIntoMap() ; npc:makeActive()
	-- SANS le goToAlert, un goon reste dans son etat initial (idle) et
	-- n'engage jamais le joueur — c'etait la cause des zombies inertes.
	-- Chaque etape a son propre pcall : une etape en echec ne doit pas
	-- sauter silencieusement tout le reste de l'initialisation.
	local ok, npc = pcall(actor.new, className)
	if not ok or not npc then
		dlog('actor.new a echoue pour ' .. className .. ': ' .. tostring(npc))
		self:dbg('spawnfail_' .. category, 'SPAWN FAIL ' .. category .. ' : ' .. tostring(npc))
		return nil
	end
	npc.__dsDormant = opts.dormant == true
	-- statistiques de la vague (mode global : pas de directeur -> vague 1)
	local wave = opts.wave or (self.director and self.director.wave) or 1
	if wave < 1 then wave = 1 end -- apparition pendant la préparation
	local baseHealth = 70
	local hp = self:zombieMaxHealth(category, wave, opts.sante)
	npc.__dsBaseMaxHealth = baseHealth
	pcall(function() npc:assignID() end)
	-- Canonical npc_spawn order : le niveau additif recache les états avant
	-- l'activation ; applyZombieStats appliquera ensuite les stats de vague.
	zombie_types.applyExperienceLevel(npc)
	pcall(function() npc:setPos(x, y) end)
	-- Un zombie de QUARANTAINE est exclusivement au corps à corps. Le goon
	-- peut recevoir une arme à son init : la retirer après assignID/setPos et
	-- avant tout état alerte, avec l'API prouvée du mode global.
	if npc.removeWeapon then
		local okDisarm, errDisarm = pcall(function() npc:removeWeapon() end)
		if not okDisarm then
			dlog('desarmement zombie echoue : ' .. tostring(errDisarm))
			pcall(function() if npc.remove then npc:remove() end end)
			return nil
		end
	end
	pcall(function() if npc.verifyUnarmed then npc:verifyUnarmed() end end)
	pcall(function()
		npc:setMaxHealth(hp)
		npc:setHealth(hp)
	end)
	-- statistiques de categorie (vitesse, degats, intervalle, portee)
	self:applyZombieStats(npc, category, wave)
	-- hostilite envers le joueur (bitmask de relation)
	pcall(vision_guard.makeHostile, npc)
	-- ETAT ALERTE : les zombies de vague chassent immédiatement ; les
	-- endormis restent dans leur état initial jusqu'à wakeZombie.
	if not opts.dormant then
		pcall(function()
			local st = npc:getState()
			if st and st.goToAlert then
				local entered = st:goToAlert()
				if entered then
					local st2 = npc:getState()
					if st2 then
						if st2.setAlways then st2:setAlways(true) end
						if st2.setCanSearch then st2:setCanSearch(true) end
					end
				end
			end
			if npc.changeSuspicion then npc:changeSuspicion(2) end
			if npc.setConversationDelay then npc:setConversationDelay(15) end
		end)
	end
	pcall(function() npc:filterEnemies() end)
	-- FILET DE SECURITE d'enregistrement (zombie_types.ensureWorldNPCLists) :
	-- garantit que world.npcsByClass[classID] existe AVANT makeActive. Sinon
	-- world:addNPC (appele par goon.makeActive) plante a mi-chemin sur
	-- table.insert(nil, npc) APRES l'insertion dans world.npcs : erreur avalee
	-- par le pcall -> zombie jamais dans activeNPCs (IA muette, ne charge pas)
	-- et crash au quit dans removeNPC (table.removeObject(nil, npc)).
	if not zombie_types.ensureWorldNPCLists(npc) then
		self:dbg('listsnotready', 'listes world non pretes pour ' .. category, true)
	end
	-- onPlacedIntoMap / makeActive : pcall MAIS avec remontee d'erreur visible.
	-- Un pcall silencieux a masque pendant des versions le plantage de
	-- world:addNPC — ne plus jamais avaler une erreur d'initialisation.
	local okPlace, errPlace = pcall(function() npc:onPlacedIntoMap() end)
	if not okPlace then
		dlog('onPlacedIntoMap a echoue: ' .. tostring(errPlace))
		self:dbg('placefail', 'onPlacedIntoMap: ' .. tostring(errPlace), true)
	end
	local okActive, errActive = pcall(function() npc:makeActive() end)
	if not okActive then
		dlog('makeActive a echoue: ' .. tostring(errActive))
		self:dbg('activefail', 'makeActive: ' .. tostring(errActive), true)
	end
	-- Verification de l'enregistrement effectif dans les listes du world :
	-- IN_NPC_LIST pose par world:addNPC, IN_ACTIVE_LIST par addActiveNPC.
	-- Sans IN_ACTIVE_LIST, la machine a etats du goon n'est jamais mise a
	-- jour (zombie inerte qui ne poursuit pas le joueur).
	pcall(function()
		if not npc.IN_NPC_LIST then
			self:dbg('npclistmissing', 'zombie ' .. category .. ' hors world.npcs', true)
		end
		if not npc.IN_ACTIVE_LIST then
			self:dbg('npcactivemissing', 'zombie ' .. category .. ' hors activeNPCs (IA muette)', true)
		end
	end)
	-- makeActive/postLoad peut réinitialiser santé, vitesse, timings et état.
	-- Réappliquer APRÈS l'activation, puis alimenter la vraie file de pathfinding.
	pcall(function()
		npc:setMaxHealth(hp)
		npc:setHealth(hp)
	end)
	self:applyZombieStats(npc, category, wave)
	local player = getPlayerActor and getPlayerActor() or nil
	if not opts.dormant then
		self:activateZombieHunt(npc, player, true)
	end
	pcall(function() zombie_types.applyBehavior(npc, category) end)
	-- voix : grognements a la place des phrases de dialogue du goon
	self:applyZombieVoice(npc, category)
	-- Sprites custom puis teinte de repli (après makeActive : avatar requis).
	zombie_types.applyVisual(npc, category)
	-- Relecture : un setSkinColor avorté (ID invalide) laissait jadis un zombie
	-- spawné à l'apparence vanilla sans aucun signal. dlog uniquement (pas de
	-- HUD) pour ne pas spammer l'écran si le problème est systémique.
	if not zombie_types.verifyVisual(npc, category) then
		dlog('spawn visuel NON confirmé (' .. tostring(category)
			.. ', skinID=' .. tostring(zombie_types.skinID[category]) .. ')')
	end
	self:wrapZombieBlood(npc)
	body_guard.attach(npc)
	local entry = {
		actor = npc, category = category, wave = wave,
		ambient = opts.dormant == true or nil,
		dormant = opts.dormant == true or nil,
		group = opts.group,
	}
	if entry.dormant then
		pcall(function()
			if npc.setCanUsePath then npc:setCanUsePath(false) end
			local angle = tonumber(opts.angle)
			if angle and npc.setStartViewAngle then npc:setStartViewAngle(angle) end
		end)
	end
	self.zombies[#self.zombies + 1] = entry
	entry.hordeSeq = self:registerHordeZombie(npc, category, x, y, not opts.dormant)
	zombie_anim.prepare(npc, category) -- apparu après la boucle : son élan est prêt
	dlog('spawn ' .. category .. (opts.dormant and ' dormant' or '')
		.. ' (vague ' .. wave .. ', hp=' .. hp .. ') @ '
		.. math.floor(x) .. ',' .. math.floor(y))
	self:dbg('spawnok', 'zombie ' .. category .. ' apparu (vague ' .. wave .. ')', true)
	return entry
end

--- Prépare le placement des deux groupes endormis de la prochaine vague.
-- L'événement donne la taille CIBLE de chaque groupe : les endormis encore là
-- comptent, seuls les manquants sont ajoutés. Le placement réel est étalé par
-- updateSleeperPlacement.
--
-- Ratio « 1 statue sur 7 de tous les zombies » (mode zombie) : le directeur
-- partage encore la composition en tiers (wave_director.splitWave, fichier
-- hors périmètre) ; le rééquilibrage est fait ICI, au moment de placer les
-- endormis. config.waves.statueShare fixe la part de statues dans TOUTE la
-- composition (endormis + arrivants du plan) ; les statues en trop rejoignent
-- la vague — comportement normal : elles arrivent en chasse. Les rôdeurs
-- gardent leur part (sleeperShare). Hors mode zombie ou statueShare absent :
-- comportement historique inchangé.
function controller:planSleepers(ev)
	self.sleeperQueue = {}
	self.reachable = nil
	local waves = self.director.cfg or config.waves
	local statueShare = tonumber(waves.statueShare) or 0
	if statueShare > 0 and ev.statues and #ev.statues > 0 then
		-- Total de la composition : les deux groupes endormis ciblés plus la
		-- file d'arrivants du plan (returnToWave la réalimente, le total ne
		-- bouge pas). Même arrondi que splitWave (floor + epsilon), borné par
		-- la même part du plafond absolu maxAliveCap.
		local queue = self.director.plan and self.director.plan.queue or self.director.queue or {}
		local total = #(ev.lurkers or {}) + #ev.statues + #queue
		local target = math.min(
			math.floor(total * statueShare + 1e-6),
			math.floor((waves.maxAliveCap or 30) * statueShare + 1e-6))
		while #ev.statues > target do
			self.director:returnToWave(table.remove(ev.statues))
		end
	end
	if not self:ensureHorde() then
		-- Horde désactivée : personne ne pourrait réveiller des endormis.
		for _, list in ipairs({ ev.lurkers, ev.statues }) do
			for _, category in ipairs(list) do self.director:returnToWave(category) end
		end
		return
	end
	local have = { lurker = 0, statue = 0 }
	for _, z in ipairs(self.zombies) do
		if self:isDormantZombie(z) and have[z.group] then
			have[z.group] = have[z.group] + 1
		end
	end
	local room = (self.director.cfg or config.waves).maxAliveCap - #self.zombies
	for _, group in ipairs({ 'lurker', 'statue' }) do
		local list = group == 'lurker' and ev.lurkers or ev.statues
		for i = have[group] + 1, #list do
			if room > 0 then
				room = room - 1
				self.sleeperQueue[#self.sleeperQueue + 1] = {
					category = list[i], group = group, wave = ev.wave, tries = 0,
				}
			else
				self.director:returnToWave(list[i])
			end
		end
	end
	dlog('endormis vague ' .. tostring(ev.wave) .. ' : ' .. #self.sleeperQueue
		.. ' a placer (deja la : ' .. have.lurker .. ' rodeurs, ' .. have.statue .. ' statues)')
end

--- Cherche un emplacement pour un endormi : accessible à pied, loin et hors de
-- vue du joueur, le plus à l'écart possible des autres endormis. Parmi
-- quelques candidats tirés sur toute la map, le mieux isolé l'emporte.
function controller:findSleeperSpot()
	local h = config.horde
	local px, py = self:getPlayerPos()
	local rng = self.rng or math.random
	if not px then return nil end
	if self.reachable == nil then
		self.reachable = global_mode.reachablePoints(px, py) or false
	end
	local pool = self.reachable or {}
	local candidates = {}
	for _ = 1, h.sleeperCandidates or 14 do
		local point = nil
		if #pool > 0 then
			point = pool[1 + math.floor(rng() * #pool)] or pool[#pool]
		elseif #self.spawnPoints > 0 then
			-- Grille de la map illisible : autour des marqueurs d'apparition.
			local base = self.spawnPoints[1 + math.floor(rng() * #self.spawnPoints)]
				or self.spawnPoints[#self.spawnPoints]
			local cand = global_mode.candidatePoint(rng, base.x, base.y, 0, 300)
			point = global_mode.findPFPoint(px, py, cand.x, cand.y, 4)
		end
		if point and global_mode.distanceInRange(px, py, point.x, point.y,
			h.sleeperMinDistance or 450, h.sleeperMaxDistance) then
			local nearest = math.huge
			for _, z in ipairs(self.zombies) do
				local zx, zy = horde_ai.canonicalPlayerPos(z.actor)
				if zx then
					nearest = math.min(nearest, math.sqrt((zx - point.x) ^ 2 + (zy - point.y) ^ 2))
				end
			end
			if nearest >= (h.sleeperSpacing or 64) then
				candidates[#candidates + 1] = { x = point.x, y = point.y, nearest = nearest }
			end
		end
	end
	table.sort(candidates, function(a, b) return a.nearest > b.nearest end)
	local player = getPlayerActor and getPlayerActor() or nil
	for _, point in ipairs(candidates) do
		if not self:playerSeesPoint(player, px, py, point) then return point end
	end
	return nil
end

--- Un point est-il à découvert depuis le joueur ? Au-delà de deux écrans
-- (1600 px) la question ne se pose plus. Sans API de rayon : seule la distance
-- minimale protège.
function controller:playerSeesPoint(player, px, py, point)
	if not player or type(player.runGenericRaycastNoObject) ~= 'function' then return false end
	if not global_mode.distanceInRange(px, py, point.x, point.y, 0, 1600) then return false end
	local ok, hit = pcall(function()
		local height = player.getVirtualHeight and player:getVirtualHeight() or 0
		return player:runGenericRaycastNoObject(px, py, point.x, point.y, height, 0,
			world and world.BITMASK_WORLD or nil, player)
	end)
	return ok and type(hit) == 'table' and hit.fixture == nil
end

--- Place au plus un endormi par frame. Un ennemi impossible à placer après
-- quelques essais, ou encore en attente au départ de la vague, rejoint la
-- vague : le budget total est toujours respecté.
function controller:updateSleeperPlacement()
	local queue = self.sleeperQueue
	if not queue or #queue == 0 then return end
	local state = self.director.state
	local waiting = state == wave_director.STATE.PREPARATION
		or state == wave_director.STATE.INTERMISSION
	if not waiting then
		for _, item in ipairs(queue) do self.director:returnToWave(item.category) end
		dlog(#queue .. ' endormi(s) non places : rendus a la vague')
		self.sleeperQueue, self.reachable = {}, nil
		return
	end
	local item = table.remove(queue, 1)
	local spot = self:findSleeperSpot()
	local entry = spot and self:spawnZombieAt(item.category, spot.x, spot.y, {
		dormant = true, group = item.group, wave = item.wave,
		angle = (self.rng or math.random)() * 360,
	})
	if not entry then
		item.tries = item.tries + 1
		if item.tries >= (config.horde.sleeperRetries or 4) then
			self.director:returnToWave(item.category)
		else
			queue[#queue + 1] = item
		end
	end
	if #queue == 0 then self.reachable = nil end
end

--- Le joueur est repéré : les rôdeurs les plus proches foncent, par groupes de
-- 2 à 4 tant qu'il reste en vue. Le témoin, s'il dormait, se réveille aussi ;
-- les autres statues ne bougent pas.
function controller:onPlayerSpotted(witness, px, py)
	local player = getPlayerActor and getPlayerActor() or nil
	if witness.dormant then self:wakeZombie(witness, player, 'vue') end
	local lurkers = {}
	for _, z in ipairs(self.zombies) do
		if z.dormant and z.group == 'lurker' then
			local x, y = horde_ai.canonicalPlayerPos(z.actor)
			lurkers[#lurkers + 1] = { z = z,
				d2 = x and px and (x - px) ^ 2 + (y - py) ^ 2 or math.huge }
		end
	end
	table.sort(lurkers, function(a, b) return a.d2 < b.d2 end)
	for _, lurker in ipairs(lurkers) do
		if not self:admitLurker() then return end
		self:wakeZombie(lurker.z, player, 'joueur repere')
	end
end

--- Vue réelle des zombies : portée, cône pour les endormis, puis rayon dégagé.
-- Sert à réveiller chaque endormi qui voit le joueur et à déclencher les
-- rôdeurs. Mode zombie : cône 360° (sightFov), ailleurs sightFovOther —
-- controller:zombieSightIsVanilla décide zombie par zombie. Les rayons sont
-- distribués à tour de rôle ; le budget par frame est ADAPTATIF : à 360° le
-- cône ne filtre plus, donc max(base, min(zombies dus, plafond dur)) sert
-- chacun dans son sightInterval même à horde dense ou à faible fps, sans
-- dégrader la détection (le plafond dur borne le coût par frame). Quand plus
-- aucun rôdeur ne dort, les éveillés n'en consomment aucun.
function controller:updateSight(px, py)
	local list = self.zombies
	local count = #list
	-- Scratch réutilisé (zéro allocation en régime) ; les références de la
	-- frame précédente sont libérées pour ne pas retenir des acteurs morts.
	local due = self.sightDue
	if not due then due = {} self.sightDue = due end
	local prevN = self.sightDueN or 0
	for j = 1, prevN do due[j].z, due[j].npc = nil, nil end
	self.sightDueN = 0
	if count == 0 then return end
	local player = getPlayerActor and getPlayerActor() or nil
	if not player then return end
	local lurkers, sleeping = false, false
	for _, z in ipairs(list) do
		if z.dormant then
			sleeping = true
			if z.group == 'lurker' then lurkers = true break end
		end
	end
	if not sleeping then return end
	local h = config.horde
	local now = self.gameTime or 0
	-- Groupe de rôdeurs complet : inutile de chercher un témoin avant la pause.
	lurkers = lurkers and (self.lurkerLeft > 0 or now >= self.lurkerNext)
	-- « Ennemis toujours en alerte » : on ne passe plus dans leur dos, partout.
	local alerted = game_mods.has('alwaysalert')
	local range = (h.sightRange or 420) * game_mods.visionMult()
	local touch = h.touchRange or 40
	-- Deux cônes pré-construits (aucune allocation par zombie et par frame) :
	-- mode zombie 360°, autres modes et convertis cône historique.
	local viewZombie = { range = range, touch = touch,
		halfFov = alerted and math.pi or math.rad((h.sightFov or 360) / 2) }
	local viewOther = { range = range, touch = touch,
		halfFov = alerted and math.pi or math.rad((h.sightFovOther or 120) / 2) }
	-- Phase 1 : candidats dus et dans le cône (math pure, aucun rayon), dans
	-- l'ordre du tour de rôle.
	local n = 0
	local start = self.sightCursor or 0
	for i = 0, count - 1 do
		local index = (start + i) % count + 1
		local z = list[index]
		local npc = z.actor
		if npc and not npc.__dsDown and not z.senses and (z.dormant or lurkers) and now >= (z.nextSight or 0) then
			local x, y = horde_ai.canonicalPlayerPos(npc)
			if x then
				-- Un éveillé court déjà vers le joueur : son regard n'a pas de
				-- cône. Un dormant garde son regard figé (nil si inconnu).
				local angle
				if z.dormant then angle = horde_ai.viewAngle(npc)
				else angle = math.atan2(py - y, px - x) end
				-- penché sur un corps, il voit moins loin : on peut l'approcher
				-- sans bruit (cône réduit conservé dans tous les modes)
				local view = z.feasting and feast.cfg.view
					or (self:zombieSightIsVanilla(z) and viewZombie or viewOther)
				if horde_ai.inSightCone(x, y, angle, px, py, view) then
					n = n + 1
					local e = due[n]
					if not e then e = {} due[n] = e end
					e.z, e.npc, e.x, e.y, e.index = z, npc, x, y, index
				end
			end
		end
	end
	self.sightDueN = n
	if n == 0 then
		self.sightCursor = 0
		return
	end
	-- Phase 2 : lancers de rayon, budget adaptatif borné par le plafond dur.
	local budget = math.max(h.sightChecksPerFrame or 4,
		math.min(n, h.sightChecksMaxPerFrame or 8))
	for i = 1, n do
		if budget <= 0 then
			-- Reprise au premier non servi, à tour de rôle comme avant.
			self.sightCursor = due[i].index - 1
			return
		end
		budget = budget - 1
		local e = due[i]
		e.z.nextSight = now + (h.sightInterval or 0.25)
		if horde_ai.glueClearLine(e.npc, e.x, e.y, px, py, player) then
			self:onPlayerSpotted(e.z, px, py)
			return
		end
	end
	self.sightCursor = 0
end

--- Applique les statistiques de categorie sur une instance zombie.
-- APIs observees par disassembly :
--   - Vitesses : champs de CLASSE lus sur l'instance (goon.lua ligne 232-241 :
--     WALK_SPEED=35, ALERT_SPEED=43, PATROL_SPEED=43, RUN_SPEED=80,
--     ALERT_RUN_SPEED=RUN_SPEED ; les fonctions d'etat font
--     self:setMoveSpeed(self.ALERT_RUN_SPEED) — proto child256 line 4177).
--     Poser le champ sur l'INSTANCE le rend persistant aux transitions
--     d'etat (l'instance masque la classe dans la chaine __index).
--   - Degats de melee : actor.meleeDamage=20, actor.meleeRange=33
--     (actor.lua ligne 91-95), lus sur l'instance.
--   - Intervalle d'attaque : actor.meleeTiming = {damage,strike,block,
--     playback,damageMult} (actor.lua ligne 103-114, playback=1.2 par defaut)
--     + champ instance meleeCooldown (copie depuis la classe a l'init).
--   - Anti-fuite/anti-frayeur : champs de donnees de classe goon
--     (runAwayBase, fearFromDamage, fearDeath, startleDuration...) — poses
--     sur la classe ET l'instance par precaution.
function controller:applyZombieStats(npc, category, wave, z)
	local zcfg = config.zombies[category]
	if not zcfg then return end
	-- Degats et cadence declasses selon le mode : champs « Other » (valeurs
	-- d'origine) hors mode zombie et pour les convertis ; z = entree du zombie
	-- (nil = zombie neuf du mode courant, voir zombieCombatIsVanilla).
	local vanilla = self:zombieCombatIsVanilla(z)
	local damagePercent = config.zombieCombatValue(zcfg, 'damagePercent', vanilla)
	local attackInterval = config.zombieCombatValue(zcfg, 'attackInterval', vanilla)
	local waveDamageMult = wave_director.damageMultForWave(config.waves, wave)
	local difficultyDamageMult = difficultyPreset().meleeMult * game_mods.meleeMult()
		* waveScale(self, 'waveDamage')
	self:setZombiePace(npc, category, wave, true)
	-- degats de melee : pourcentage de la sante MAX du joueur (lue au runtime)
	pcall(function()
		local playerMax = 100
		local p = getPlayerActor()
		if p and p.getMaxHealth then
			local ok, v = pcall(p.getMaxHealth, p)
			if ok and v and v > 0 then playerMax = v end
		end
		local dmg = playerMax * damagePercent * waveDamageMult * difficultyDamageMult
			* (config.zombieDamageFactor or 1)
		npc.__dsFullDamage = math.max(1, math.floor(dmg + 0.5))
		npc.meleeDamage = math.max(1, math.floor(dmg * maim.damageFactor(npc) + 0.5))
	end)
	-- Le hurleur ne frappe pas : la réponse vaut pour updateZombieMelee et pour
	-- l'état de combat du jeu (actors/states/combat.lua src 1585 pc 58).
	if zcfg.attacks == false then npc.canPerformMelee = function() return false end end
	-- Intervalle d'attaque : meleeTiming est une table de CLASSES partagee.
	-- _performMelee lit strike pour declencher le rayon de degats, damage pour
	-- le delai du coup et block pour la fin de vulnerabilite ; playback pilote
	-- seulement l'animation. Modifier playback seul produit donc des attaques
	-- silencieuses ou hors temps. On conserve le ratio de chaque phase par
	-- rapport a strike afin que le vrai impact ait lieu a attackInterval.
	pcall(function()
		local base = npc.meleeTiming
		if type(base) == 'table' then
			local mt = {}
			for k, v in pairs(base) do
				if type(v) == 'table' then
					local t = {}
					for i, val in ipairs(v) do t[i] = val end
					mt[k] = t
				else
					mt[k] = v
				end
			end
			if type(mt.strike) == 'table' then
				for i = 1, #mt.strike do
					local oldStrike = tonumber(mt.strike[i]) or 0.5
					if oldStrike <= 0 then oldStrike = 0.5 end
					local ratio = attackInterval / oldStrike
					mt.strike[i] = attackInterval
					if type(mt.damage) == 'table' and mt.damage[i] ~= nil then
						mt.damage[i] = mt.damage[i] * ratio
					end
					if type(mt.block) == 'table' and mt.block[i] ~= nil then
						mt.block[i] = mt.block[i] * ratio
					end
					if type(mt.playback) == 'table' and mt.playback[i] ~= nil then
						mt.playback[i] = mt.playback[i] / ratio
					end
				end
			end
			npc.meleeTiming = mt
		end
		npc.meleeCooldown = 0
	end)
	-- portee de melee (tank legerement superieure)
	pcall(function()
		npc.meleeRange = zcfg.meleeRange or 33
	end)
	-- Anti-fuite réel : copie expConfig, conserve combatStartle sous forme de
	-- table et protège les transitions goToFear des goons sans arme.
	pcall(function() zombie_types.applyBehavior(npc, category) end)
end

--- Allure d'un zombie (vitesses de base d'un goon : 35, 43, 80). En chasse,
-- alwaysRun porte TOUTES les vitesses à la course : l'état goon_alert déplace
-- sinon le zombie à ALERT_SPEED. Aux aguets, il marche comme dans le jeu.
function controller:setZombiePace(npc, category, wave, hunting)
	local zcfg = config.zombies[category]
	if not zcfg then return end
	local sm = zcfg.speedMult * wave_director.speedMultForWave(config.waves,
		math.max(1, wave or 1)) * (npc.__dsPace or 1) -- boss (scripts/boss.lua)
		* (npc.__dsStep or 1) -- à-coups de l'espèce (scripts/species.lua)
	local run = hunting and config.ai and config.ai.alwaysRun == true
	pcall(function()
		npc.WALK_SPEED = (run and 80 or 35) * sm
		npc.ALERT_SPEED = (run and 80 or 43) * sm
		npc.PATROL_SPEED = npc.ALERT_SPEED
		npc.RUN_SPEED = 80 * sm
		npc.ALERT_RUN_SPEED = 80 * sm
		if npc.setMoveSpeed then
			npc:setMoveSpeed(hunting and npc.ALERT_RUN_SPEED or npc.WALK_SPEED)
		end
	end)
end

--- Ligne de statut HUD periodic (vague, ennemis vivants+file, score, tanks).
-- Canal reel : notifier HUD (game.createHUDEventNotifier en DOT) — le jeu
-- n'expose pas d'element texte persistant simple (TimedTextDisplay est
-- transient). Localisation via _T avec repli anglais.
function controller:showStatusLine()
	local d = self.director
	if not d or (hud.isZombie and hud.isZombie()) then return end -- compteurs : pas en mode Zombie
	local fmt = _T and _T('ds_hud_status', 'Wave %d | Enemies %d+%d | Score %d | Tanks %d')
		or 'Wave %d | Enemies %d+%d | Score %d | Tanks %d'
	local ok, msg = pcall(string.format, fmt,
		d.wave or 0,
		#self.zombies,
		(d.queue and #d.queue) or 0,
		d.score or 0,
		(d.aliveByCategory and d.aliveByCategory.tank) or 0)
	if ok then
		hud.message(msg, 3)
	end
end

--- Neutralise le bullet time (slo-mo) : l'economie de survie du mod repose
-- sur des munitions comptees, pas sur un ralentissement infini. APIs
-- observees (player_slomo.lua, disassembly — fonctions posees sur le global
-- playerActor) : setSlomoCharges(n), changeSlomoCharges(delta),
-- getSlomoCharges(), getCanUseSlomo(). Les kills peuvent accorder des
-- charges (handleKillSlomo) : on re-zero donc periodiquement.
function controller:neutralizeSlomo()
	pcall(function()
		local p = getPlayerActor()
		if p and p.setSlomoCharges then
			p:setSlomoCharges(0)
		end
	end)
end

--- Pilote de chasse : donne a chaque zombie la position du joueur comme
-- cible de vision. APIs observees (goon.lua, disassembly) :
--   setVisionEnemy(self, enemy)  — proto child71 line 6493 :
--     self.visionEnemy = enemy ; self.lastVisionEnemy = enemy
--   setEnemyInSight(self, enemy) — proto child75 line 6406 :
--     self.enemyInSight = enemy ; si enemy: seenPlayer = true, vision
--     portee max (maxOutVisionRange), notification onSightedByEnemy
-- Sans cela, un goon en etat alerte mais sans ligne de vue reste sur place
-- ou patrouille locally au lieu de traverser la map vers le joueur.
-- setDestPos est indispensable : base_goon_state.handleDestPosApproach compare
-- destPos/targetPos puis appelle addToPathQueue, et path_compute_queue réutilise
-- une recherche active. Ne PAS fixer targetPos à la cellule nous-même : cette
-- déduplication moteur éviterait toute nouvelle route. Seul setTargetPos(nil,nil)
-- est utilisé lors d'un unblock pour invalider le marqueur avant la réassertion.
-- Un état physique (chute, relevé, feu...) n'est JAMAIS interrompu : appeler
-- goToAlert sur goon_combat_tripped laissait le corps statique, donc un zombie
-- immobile à vie. Il reprend la chasse seul en se relevant (horde_ai).
-- @param keepDest vrai si updateHorde gère déjà la destination à chaque frame
function controller:activateZombieHunt(npc, player, forceAlert, keepDest)
	if not npc then return false end
	local ok, err = pcall(function()
		local st = npc.getState and npc:getState() or nil
		if st and horde_ai.isPhysicalState(st.id) then return end
		local needsAlert = forceAlert or not st
			or (st and type(st.id) == 'string' and st.id ~= 'goon_alert')
		if needsAlert and st and st.goToAlert then st:goToAlert() end
		local current = npc.getState and npc:getState() or nil
		if current then
			if current.setAlways then current:setAlways(true) end
			if current.setCanSearch then current:setCanSearch(true) end
		end
		-- Une porte en cours d'ouverture retire canUsePath jusqu'à la fin de sa
		-- tâche : ne pas le rendre avant.
		if npc.setCanUsePath and not (current and current.tasksPresent) then
			npc:setCanUsePath(true)
		end
		-- Même coordonnée canonique, conversion grille et cache de cellule que
		-- glueWake et updateHorde. Seule l'activation initiale force l'écriture.
		if player and not keepDest then
			horde_ai.glueChasePlayer(npc, player, forceAlert == true)
		end
	end)
	if not ok then
		dlog('echec activation chasse : ' .. tostring(err))
	end
	return ok
end

function controller:driveChase()
	local player = getPlayerActor()
	if not player then return end
	for _, z in ipairs(self.zombies) do
		local a = z.actor
		if a and not self:isDormantZombie(z) and not self:isZombieBusy(z) then
			if not z.tracks or z.sees then
				pcall(function()
					if a.setVisionEnemy then a:setVisionEnemy(player) end
					if a.setEnemyInSight then a:setEnemyInSight(player) end
				end)
			end
			if horde_ai.glueKeepHunting(a) then
				dlog('zombie ' .. tostring(z.category) .. ' remis en chasse')
			end
			-- La horde écrit déjà la destination : la réécrire ici la ferait
			-- osciller deux fois par seconde.
			self:activateZombieHunt(a, player, false, self.horde ~= nil)
		end
	end
end

--- Réassure la destination d'un zombie éveillé via le cache de cellule : le
-- joueur lui-même, sans détour ni décalage.
-- `px, py` sont optionnels et doivent provenir de getPlayerPos (coordonnée
-- canonique) ; s'ils sont absents, ils sont recalculés ici. `force` est réservé
-- à unblock/réveil : il écrit même si la cellule est identique. Retourne le
-- succès, puis vrai si setDestPos a réellement été appelé.
function controller:reassertDirectChase(z, px, py, force)
	if not z or not z.actor or self:isDormantZombie(z) then return false end
	local horde = self:ensureHorde()
	if not horde then return false end
	if type(px) ~= 'number' or type(py) ~= 'number' then
		px, py = self:getPlayerPos()
	end
	-- Poursuivant qui a perdu le joueur : dernière position connue.
	if z.goalX then px, py = z.goalX, z.goalY end
	-- Porte verrouillée entre eux : aller la frapper (scripts/barricade.lua).
	if z.doorGoal then
		return horde_ai.glueSetDestCached(z.actor, z.doorGoal.x, z.doorGoal.y, force)
	end
	-- Tourelle visée (scripts/turrets.lua), le joueur étant loin ou caché.
	if z.turretTarget then px, py = z.turretTarget.x, z.turretTarget.y end
	local tx, ty = horde:chaseTarget(z.actor, px, py)
	if type(tx) ~= 'number' or type(ty) ~= 'number' then return false end
	return horde_ai.glueSetDestCached(z.actor, tx, ty, force)
end

--- Declenche les vraies attaques de melee des zombies.
-- Un goon sans arme peut rester dans une boucle verifyWeaponPresence ->
-- goToFear sans jamais appeler performMelee. La chasse ne suffit donc pas :
-- chaque frame, on verifie la portee reelle, on oriente l'acteur puis on
-- respecte les deux gardes du moteur avant performMelee(). _performMelee
-- applique ensuite son propre angle/raycast et onHitMelee au moment strike.
function controller:updateZombieMelee()
	local playerOk, player = pcall(getPlayerActor)
	if not playerOk or not player or not player.getPos then return 0 end
	local posOk, px, py = pcall(player.getPos, player)
	if not posOk or type(px) ~= 'number' or type(py) ~= 'number' then return 0 end
	if player.isDead then
		local deadOk, dead = pcall(player.isDead, player)
		if deadOk and dead then return 0 end
	end

	local attacks = 0
	for _, z in ipairs(near_zombies.list(self)) do
		local npc = z.actor
		if npc and not self:isDormantZombie(z) and not self:isZombieBusy(z)
			and not zombie_anim.locked(npc) -- visée figée d'un bond : ne pas le retourner
			and npc.getMeleePosition and npc.getMeleeQueryRange
			and npc.canPerformMelee and npc.canMelee and npc.performMelee then
			local ok, err = pcall(function()
				if npc.isDead then
					local deadOk, dead = pcall(npc.isDead, npc)
					if deadOk and dead then return end
				end
				if npc.isUnconscious then
					local unconsciousOk, unconscious = pcall(npc.isUnconscious, npc)
					if unconsciousOk and unconscious then return end
				end
				if horde_ai.isPhysicalState(horde_ai.stateID(npc)) then return end

				local mx, my = npc:getMeleePosition()
				local _, _, queryRange = npc:getMeleeQueryRange()
				local range = tonumber(queryRange) or tonumber(npc.meleeRange) or 33
				if type(mx) ~= 'number' or type(my) ~= 'number' or range <= 0 then return end
				local dx, dy = px - mx, py - my
				if dx * dx + dy * dy > range * range then return end
				if turrets.walled(mx, my, px, py) then return end -- barricade ou porte entre eux

				local nx, ny
				if npc.getCenter then
					nx, ny = npc:getCenter()
				elseif npc.getPos then
					nx, ny = npc:getPos()
				else
					nx, ny = mx, my
				end
				local tx, ty = px, py
				if player.getCenter then tx, ty = player:getCenter() end
				local adx, ady = tx - nx, ty - ny
				local angle
				if math.directiontodeg then
					angle = math.directiontodeg(ady, adx)
				else
					angle = math.deg(math.atan2(ady, adx))
					if angle < 0 then angle = angle + 360 end
				end
				if npc.setTargetViewAngleOverride then
					npc:setTargetViewAngleOverride(angle)
				end
				if npc.forceViewAngle then npc:forceViewAngle() end

				-- canPerformMelee (cooldown réel) reste obligatoires. L'option
				-- immediateContact évite seulement l'attente d'état/animation
				-- lorsque le zombie est déjà à portée ; elle ne double pas un
				-- coup dont le cooldown moteur n'est pas écoulé.
				local canPerform = npc:canPerformMelee()
				local animationReady = npc:canMelee()
				local immediate = config.horde and config.horde.immediateContact
				if canPerform and (animationReady or immediate) then
					local performed = npc:performMelee()
					if performed ~= false then attacks = attacks + 1 end
				end
			end)
			if not ok then
				dlog('echec melee ' .. tostring(z.category) .. ' : ' .. tostring(err))
			end
		end
	end
	return attacks
end

--- Les poursuivants s'arrêtent au contact au lieu d'entrer dans le joueur
-- (horde_ai.glueKeepApart) et s'y serrent côte à côte (horde_ai.glueShoulder),
-- convertis et boss compris. Exclus : les zombies qui
-- n'ont pas repéré le joueur (égorgement dans le dos), les corps à terre, et le
-- temps d'une mise à mort, où le jeu superpose exprès les deux corps.
-- self.contactAt dit à scripts/pace.lua que c'est fait : une seule séparation par zombie.
function controller:updateContactDistance(dt)
	local player = getPlayerActor and getPlayerActor() or nil
	if not player then return end
	local state = player.getState and player:getState()
	local id = type(state) == 'table' and tostring(state.id) or ''
	if id:find('chok') or id:find('kill') or id:find('finish') then return end
	local px, py = self:getPlayerPos()
	dt = dt or 1 / 60
	-- la vitesse du joueur : il avance dans un zombie, qui recule d'autant ; déplacé d'un coup
	-- (scène, escalier), elle ne vaut rien
	local last, pvx, pvy = self.contactFrom, 0, 0
	if last and px and dt > 0 and math.abs(px - last[1]) + math.abs(py - last[2]) < 60 then
		pvx, pvy = (px - last[1]) / dt, (py - last[2]) / dt
	end
	self.contactFrom, self.contactAt = px and { px, py } or nil, self.gameTime
	local close = {}
	for _, z in ipairs(near_zombies.list(self)) do
		local npc = z.actor
		if horde_ai.keepsContact(self, z) and not pace.holdsPlace(npc) then
			local ok, moved, mx, my = pcall(horde_ai.glueKeepApart, npc, px, py, global_mode.isWalkable,
				dt, pvx, pvy)
			if not ok then dlog('distance au contact : ' .. tostring(moved)) end
			-- en plein élan : sa place tenue recule avec lui
			if ok and moved then zombie_anim.shift(npc, mx, my) end
			-- celui qui enfonce une porte ou prend son élan garde sa place
			if not z.doorGoal and not zombie_anim.locked(npc) then close[#close + 1] = npc end
		end
	end
	local ok, err = pcall(horde_ai.glueShoulder, close, px, py, global_mode.isWalkable, dt)
	if not ok then dlog('place au contact : ' .. tostring(err)) end
end

--- Suivi de blocage SANS reposition ni téléportation de récupération.
-- Le proxy de visibilité reste uniquement un signal de diagnostic. Une action
-- `unblock` peut relancer le pathfinding, mais la destination canonique joueur
-- est réassertée dans la MÊME frame. Les actions historiques `reposition` et
-- `stuck_visible` ne déclenchent aucun setPos : elles sont traité(e)s comme des
-- signaux et la chasse directe est également réaffirmée immédiatement.
function controller:updateStuckZombies()
	if not self.aiTracker then return end
	local now = self.gameTime or 0
	local px, py = self:getPlayerPos()
	local visR2 = (config.ai and config.ai.visibleRadius or 700) ^ 2
	local contact2 = (1.5 * (config.horde and config.horde.contactRange or 36)) ^ 2
	for _, z in ipairs(near_zombies.list(self)) do
		local a = z.actor
		if a and not self:isDormantZombie(z) and a.getCenter then
			local ok, zx, zy = pcall(a.getCenter, a)
			local d2 = math.huge
			if ok and zx and zy and px and py then
				d2 = (zx - px) ^ 2 + (zy - py) ^ 2
			end
			local state = horde_ai.stateID(a)
			if not horde_ai.isPassingState(state) then
				z.physicalSince = nil
			else
				z.physicalSince = z.physicalSince or now
				if now - z.physicalSince >= (config.ai and config.ai.physicalStateMax or 8) then
					z.physicalSince = nil
					dlog('zombie ' .. tostring(z.category) .. ' fige en ' .. tostring(state) .. ' : releve')
					horde_ai.glueUnblock(a, 1)
				end
			end
			if d2 <= contact2 or a.__dsHold or self:isZombieBusy(z) or horde_ai.isPhysicalState(state)
				or (self.barricade and self.barricade:isHolding(a))
				or (z.turretTarget and ok and zx and (zx - z.turretTarget.x) ^ 2 + (zy - z.turretTarget.y) ^ 2
					-- devant une barricade, ceux de derrière attendent leur tour
					<= (z.turretTarget.wall and 96 * 96 or contact2)) then
				-- Au contact, occupé, à terre ou retenu par une porte : pas bloqué.
				self.aiTracker:forget(a)
			elseif ok and zx and zy then
				local action, attempt = self.aiTracker:update(a, zx, zy, now, d2 < visR2)
				z.pathBlocked = action ~= nil
				if action == 'unblock' then
					horde_ai.glueUnblock(a, attempt)
					-- cancelPathfind ne remet pas targetX/targetY à nil. Sans cette
					-- invalidation, une même cellule serait ignorée par la comparaison
					-- destPos/targetPos du consommateur. L'ordre est volontaire :
					-- cancel -> target nil -> destination canonique dans CETTE frame.
					local restarted = pcall(function()
						if a.cancelPathfind then a:cancelPathfind() end
					end)
					local invalidated = pcall(function()
						if a.setTargetPos then a:setTargetPos(nil, nil) end
					end)
					local chased = self:reassertDirectChase(z, px, py, true)
					dlog('unblock: pathfinding=' .. tostring(restarted)
						.. ', targetInvalidated=' .. tostring(invalidated)
						.. ', destination joueur=' .. tostring(chased))
				elseif action ~= nil then
					-- Ne jamais exécuter une reposition héritée ou un signal de
					-- blocage comme une téléportation. La cible reste le joueur.
					local chased = self:reassertDirectChase(z, px, py)
					if action == 'stuck_visible' then
						dlog('SIGNAL: zombie bloque VISIBLE, chasse directe maintenue ('
							.. tostring(chased) .. ')')
						self:dbg('stuckvis', 'zombie bloque visible — chasse directe maintenue', true)
					end
				end
			end
		end
	end
end

--- Retire les entrees mortes de la liste des zombies.
--- Une entrée compte pour le directeur uniquement si elle appartient à sa
-- vague courante. Les NPC convertis, les endormis et les survivants des vagues
-- précédentes ne bloquent jamais la fin d'une vague.
function controller:isCurrentWaveZombie(z)
	return z ~= nil and not z.converted and not z.ambient
		and self.director ~= nil and z.wave == self.director.wave
end

function controller:notifyZombieKilled(z)
	if z then z.dsKilled = true end -- SOURDINE : abattu, donc pas « évité » (scripts/sourdine_report.lua)
	if z and z.counted then return end -- déjà compté à sa première chute (scripts/rising.lua)
	run_report.kill()
	zombie_talk.onKill(self)
	turrets.onKill(self, z)
	night_report.onKill(self, z)
	sewer_horde.onKill(self, z)
	boss.onKill(self, z)
	feedback.onKill(self, z)
	if self.escape then self.escape:noteKill() end
	if self.barricade then self.barricade:onKill() end
	if not self.director or not z then return end
	local zcfg = config.zombies[z.category]
	-- Un explosif qui saute tout seul compte pour la vague, pas pour le score.
	local score = not z.selfDestruct and zcfg and zcfg.score or 0
	if self:isCurrentWaveZombie(z) then
		self.director:notifyKilled(z.category, score)
		return
	end
	if not z.converted then
		-- Endormi ou survivant : score/kill oui, jauge de vivants de la vague non.
		self.director.totalKills[z.category] = (self.director.totalKills[z.category] or 0) + 1
		self.director.score = (self.director.score or 0) + score
	end
	if self.director.noteActivity then self.director:noteActivity() end
end

--- Achève un zombie assommé. Un coup de mêlée fatal n'appelle pas die() mais
-- knockUnconscious (goon.takeDamage:4513), qui n'émet que NEUTRALIZED : ni
-- isDead ni DIED. Le zombie à terre restait donc compté vivant et la vague ne
-- se terminait jamais. die() déclenche la mort normale (son, butin, score).
-- @return true si l'entrée doit être retirée sans attendre DIED
function controller:finishKnockedOut(z)
	local npc = z.actor
	if z.fallen or z.saved and self.rising then return false end -- corps qui va se relever
	if not npc or type(npc.isUnconscious) ~= 'function' then return false end
	local ok, unconscious = pcall(npc.isUnconscious, npc)
	if not ok or not unconscious then
		z.knockedOutAt = nil
		return false
	end
	local now = self.gameTime or 0
	if not z.knockedOutAt then
		z.knockedOutAt = now
		dlog('zombie ' .. tostring(z.category) .. ' assomme : acheve')
		return not pcall(function() npc:die(getPlayerActor()) end)
	end
	return now - z.knockedOutAt > 1
end

function controller:pruneZombies()
	local gone -- { [entrée] = true }, créée au premier mort
	for _, z in ipairs(near_zombies.list(self)) do
		local a = z.actor
		local dead = true
		if a and a.isDead then
			local ok, d = pcall(a.isDead, a)
			dead = ok and d or false
		else
			dead = false
		end
		if not dead then dead = self:finishKnockedOut(z) end
		if dead then
			gone = gone or {}
			gone[z] = true
			-- Filet de securite si actor.EVENTS.DIED n'a pas ete recu : l'entree
			-- est encore presente, donc la mort n'a pas encore ete comptée.
			-- Sans cette notification, director.alive resterait bloque et la vague
			-- ne pourrait jamais se terminer.
			self:notifyZombieKilled(z)
			self:settleExploder(z, death_effects.deathDepth(self.deathEffects, a))
			dlog('zombie ' .. tostring(z.category) .. ' mort detecte par prune (DIED manquant)')
			if self.aiTracker then
				self.aiTracker:forget(a)
			end
			if self.horde then self.horde:forget(a) end
		end
	end
	if gone then
		local alive = {}
		for _, z in ipairs(self.zombies) do
			if not gone[z] then alive[#alive + 1] = z end
		end
		self.zombies = alive
	end
	-- Réconcilie les compteurs après la boucle d'événements, lorsqu'aucun
	-- spawn n'est "en vol". Endormis et survivants sont transmis à part : ils
	-- occupent le plafond de vivants sans retenir la vague.
	if self.director and self.director.syncAlive then
		local counts, others = wave_director.newCounts(), 0
		for _, z in ipairs(self.zombies) do
			if self:isCurrentWaveZombie(z) then
				counts[z.category] = (counts[z.category] or 0) + 1
			elseif not z.converted then
				others = others + 1
			end
		end
		self.director:syncAlive(counts, others + self:risingBodies())
	end
end

--- Position canonique du joueur (défensif) : getCenter, repli getPos puis x/y.
-- Le helper partagé avec horde_ai évite que driveChase, glueWake et updateHorde
-- écrivent des destinations différentes pour le même joueur.
function controller:getPlayerPos()
	local player = getPlayerActor and getPlayerActor() or nil
	return horde_ai.canonicalPlayerPos(player)
end

--- Verifie si le joueur est mort (defensif).
function controller:isPlayerDead()
	local player = getPlayerActor()
	if not player then return false end
	local ok, dead = pcall(function()
		if player.isDead then return player:isDead() end
		if player.getHealth then return player:getHealth() <= 0 end
		return false
	end)
	return ok and dead or false
end

--- « For Supplies » : l'émetteur au centre de la base est détruit (config.emitter.loseOnDestroy).
function controller:onEmitterLost()
	local ok, title = pcall(function() return _T('ds_emitter_lost_title', 'THE TRANSMITTER IS LOST') end)
	return self:onPlayerDeath(ok and type(title) == 'string' and title or 'THE TRANSMITTER IS LOST')
end

--- Sequence de mort du joueur : GAME_OVER, musique baissee, ecran de stats.
-- @param title titre de l'écran, pour une fin de partie qui n'est pas une mort
function controller:onPlayerDeath(title)
	if self.playerDead then return end
	self.playerDead = true
	if hud.clearMessages then hud.clearMessages() end
	dlog('JOUEUR MORT — passage en GAME_OVER')
	if self.director then
		self.director:gameOver()
	end
	run_report.finish('mort')
	audio_director.play('ds_player_death')
	audio_director.setTankLayer(false)
	special_waves.reset(self)
	boss.reset(self)
	wave_bonus.reset(self)
	night_report.reset(self)
	first_steps.stop(self)
	if self.spitter then self.spitter:reset() end
	if self.exploder then self.exploder:reset() end
	spore_burst.reset()
	if self.barricade then self.barricade:reset() end
	if self.screamer then self.screamer:reset() end
	if self.horde then self.horde:clearSlow() end
	local deadPlayer = getPlayerActor and getPlayerActor() or nil
	if deadPlayer then horde_ai.glueSetPlayerSlow(deadPlayer, 1) end
	local timeText = '--'
	pcall(function()
		local t = (self.gameTime or 0) - self.runStartTime
		timeText = string.format('%d:%02d', math.floor(t / 60), math.floor(t % 60))
	end)
	local stats = {
		waves = self.director and (self.director.wavesCompleted or 0) or 0,
		score = self.director and self.director.score or 0,
		timeText = timeText,
		kills = self.director and self.director.totalKills or wave_director.newCounts(),
		seed = self.rngState,
		escape = self.escape and self.escape:stats() or nil,
		title = type(title) == 'string' and title or nil,
	}
	-- Vagues : vague atteinte, tués et record de la carte, gardé d'un lancement à l'autre.
	if self.director and not self.escape and not self.director.debugged then -- phases sautées : pas de record
		stats.wave = self.director.wave or 0
		stats.totalKills = 0
		for _, count in pairs(stats.kills) do stats.totalKills = stats.totalKills + count end
		local ok, err = pcall(function()
			stats.record, stats.newRecord = run_report.record(self.currentMapID, stats.wave,
				stats.totalKills)
		end)
		if not ok then dlog('record non enregistré : ' .. tostring(err)) end
	end
	hud.gameOver(stats, function()
		return self:restartRun()
	end)
end

--- Demande un redémarrage sans détruire l'ancien état avant le nouveau world.
-- playerDead reste vrai pendant le chargement : impossible d'empiler un second
-- écran de mort. onMapLoaded effectuera le teardown et créera une run entièrement
-- neuve. Si le reload échoue, l'ancien écran GAME_OVER reste stable et l'erreur
-- est journalisée au lieu d'etre avalee.
function controller:restartRun()
	-- Double-clic / double callback : un seul reload peut etre en cours.
	if self.restartPending then return false end
	dlog('redemarrage de la run demande')
	self.restartPending = true
	-- Waves est utilisable sur une map quelconque : Recommencer doit reloader
	-- CETTE map, pas arracher le joueur à la campagne pour QUARANTAINE.
	local mapID = self.currentMapID
	if type(mapID) ~= 'string' or mapID == '' then mapID = config.mapID end
	-- Appel DOT obligatoire : game.loadMap(mapID, isRestarting, ...).
	local ok, err = pcall(function()
		if game.loadMap then
			game.loadMap(mapID, true)
		elseif game.setDesiredMap and game.loadMapNew then
			game.setDesiredMap(mapID)
			game.loadMapNew(false)
		else
			error('aucune API de reload disponible')
		end
	end)
	if not ok then
		self.restartPending = false
		dlog('echec du rechargement de ' .. mapID .. ' : ' .. tostring(err))
		self:dbg('restartfail', 'Reload impossible : ' .. tostring(err), true)
		return false
	end
	return true
end

--- Une fois par seconde, redonne arme retirée et apparence de classe aux
-- zombies qui les ont perdues (voir zombie_types.maintainLook).
function controller:updateZombieLooks(dt)
	self.looksTimer = (self.looksTimer or 0) + (dt or 0)
	if self.looksTimer < 1 then return end
	self.looksTimer = 0
	for _, z in ipairs(self.zombies or {}) do
		pcall(zombie_types.maintainLook, z.actor, z.category)
	end
end

--- Suivi à vue des ennemis de la map en chasse. Chacun ne connaît que ce qu'il
-- voit : joueur perdu, il devine sa position un instant, court à cet endroit,
-- puis se calme et reprend son poste s'il ne le revoit pas.
function controller:updateTracking(px, py)
	local h = config.horde
	local now = self.gameTime or 0
	local player = getPlayerActor and getPlayerActor() or nil
	for _, z in ipairs(near_zombies.list(self)) do
		local npc = z.actor
		if npc and z.tracks then
			local x, y = horde_ai.canonicalPlayerPos(npc)
			if x and now >= (z.nextSight or 0) then
				z.nextSight = now + (h.sightInterval or 0.25)
				z.sees = global_mode.distanceInRange(px, py, x, y, 0, h.chaseSightRange or 900)
					and horde_ai.glueClearLine(npc, x, y, px, py, player) ~= false
				if z.sees then
					z.lastSeen, z.goalX, z.goalY = now, nil, nil
				elseif not z.goalX and now - z.lastSeen >= (h.loseGrace or 1) then
					z.goalX, z.goalY = px, py
				end
			end
			if x and z.goalX and (now - z.lastSeen >= antidote_alert.loseTimeout(self) * species.stubborn(z)
				or global_mode.distanceInRange(z.goalX, z.goalY, x, y, 0, h.contactRange or 36)) then
				self:calmZombie(z)
			end
		end
	end
end

--- Fin de chasse d'un ennemi de la map : fouille sur place, puis calme.
function controller:calmZombie(z)
	z.senses, z.tracks, z.sees = true, nil, nil
	z.goalX, z.goalY, z.physicalSince = nil, nil, nil
	z.wary = (self.gameTime or 0) + (config.horde.alerted and config.horde.alerted.wary or 8)
	if self.aiTracker then self.aiTracker:forget(z.actor) end
	self:setZombiePace(z.actor, z.category, z.wave, false)
	horde_ai.glueCalm(z.actor)
	dlog('zombie ' .. tostring(z.category) .. ' a perdu le joueur')
end

--- Réveil, chasse et ralentissement cumulé de la horde.
-- Chaque zombie en chasse vise la position ACTUELLE du joueur via le pathfinding
-- moteur, sans détour ni attente. Les endormis ne bougent pas : ils se
-- réveillent sur blessure, sur vue (updateSight) ou sur un tir (rôdeurs). Les
-- zombies aux aguets appartiennent à l'IA du jeu jusqu'à leur détection.
function controller:updateHorde(dt)
	self:updateContactDistance(dt)
	local horde = self:ensureHorde()
	if not horde then return end
	local now = self.gameTime or 0
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py = self:getPlayerPos()
	for _, z in ipairs(self.zombies or {}) do
		local npc = z.actor
		if npc then
			-- un lointain endormi ne bouge pas ; sa blessure, elle, est lue à chaque image
			if not near_zombies.isAway(z) then
				local x, y = horde_ai.canonicalPlayerPos(npc)
				if x then horde:updatePosition(npc, x, y) end
			end
			if self:isDormantZombie(z) then
				local health = tonumber(npc.health)
				if health and health < (z.health or health) then
					self:wakeZombie(z, player, 'blessure')
				end
				z.health = health
			end
		end
	end
	horde:update(now)
	local multiplier = horde:getSlowMultiplier(now)
	if multiplier ~= self.hordeSlowApplied then
		if horde_ai.glueSetPlayerSlow(player, multiplier) then
			self.hordeSlowApplied = multiplier
		end
	end

	if not px or not py then return end

	if not self.farFailed then
		local farOk, farErr = pcall(far_sleep.update, self, dt, px, py)
		if not farOk then
			self.farFailed = true
			far_sleep.stop(self)
			dlog('sommeil des lointains ERREUR, abandonne : ' .. tostring(farErr))
		end
	end
	self:updateSight(px, py)
	antidote_alert.update(self, dt, px, py)
	self:updateSenses()
	self:updateTracking(px, py)
	elders.update(self, dt, px, py)
	hunt.update(self, dt, px, py) -- puis les espèces, qui reprennent ceux qui ont vu
	species.update(self, dt, px, py)
	trip.update(self, dt, px, py) -- un coureur trébuche parfois
	window_vault.update(self, dt, px, py) -- porte fermée : par la fenêtre

	-- Évaluation de la chasse À CHAQUE FRAME pour tous les éveillés. Le cache
	-- n'écrit setDestPos que sur changement de CELLULE, force ou invalidation.
	-- Les écritures sont plafonnées par frame, à tour de rôle : quand le joueur
	-- court devant 60 zombies, la file de pathfinding reste courte. La
	-- déduplication des recherches appartient à base_goon_state et à
	-- path_compute_queue, pas à setDestPos (qui réinitialise son handler).
	local list = self.zombies or {}
	local count = #list
	local writes = config.horde.maxPathWritesPerFrame or 10
	local start = self.chaseCursor or 0
	self.chaseCursor = 0
	local ai = config.ai or {}
	for i = 0, count - 1 do
		local index = (start + i) % count + 1
		local z = list[index]
		local npc = z.actor
		if npc and not self:isDormantZombie(z) and not self:isZombieBusy(z) then
			local state = horde_ai.stateID(npc)
			if not horde_ai.isPhysicalState(state) then
				-- Au contact, être sans chemin est normal : rien à redemander.
				local x, y = horde_ai.canonicalPlayerPos(npc)
				local goal = z.doorGoal or z.turretTarget
				npc.__dsAtContact = x ~= nil and global_mode.distanceInRange(goal and goal.x or z.goalX or px,
					goal and goal.y or z.goalY or py, x, y, 0, config.horde.contactRange or 36) or nil
				local retry = not npc.__dsAtContact and horde_ai.gluePathWatch(npc, now,
					ai.pathRetryDelay or 0.5, ai.pathPendingMax or 3)
				local _, wrote = self:reassertDirectChase(z, px, py, retry)
				if wrote then writes = writes - 1 end
				if writes <= 0 then
					self.chaseCursor = index
					break
				end
			end
		end
	end
end

--- Traite au plus une explosion différée par frame. La profondeur courante
-- est visible par handleEvent afin qu'une victime d'explosion puisse propager
-- une seule réaction en chaîne, jamais une récursion infinie dans DIED.
function controller:updateDeathEffects()
	local state = self.deathEffects
	if not state then return end
	local cfg = config.fx and config.fx.explosions or {}
	local budget = math.max(0, math.floor(cfg.maxPerFrame or 1))
	for _ = 1, budget do
		local entry = death_effects.next(state)
		if not entry then break end
		self.activeExplosionDepth = entry.depth
		local ok = death_effects.explode(entry, setmetatable({
			fungal = true,
			onVictim = function(target)
				death_effects.markVictim(state, target, entry.depth)
			end,
		}, { __index = cfg }))
		self.activeExplosionDepth = nil
		if ok then
			state.totalExploded = state.totalExploded + 1
			audio_director.play('ds_exploder_burst', entry.x, entry.y)
		end
	end
end

--- Mise a jour du MODE GLOBAL (toute map hors quarantine) : synchronisation
-- economie, nettoyage des morts, pilote de chasse, anti-blocage, flux de
-- zombies + surveillance des caisses (global_mode.update), couche tank.
-- La mort du joueur est laissee au jeu (campaign) : pas d/ecran game over
-- quarantine en mode global.
function controller:updateGlobal(dt)
	-- resynchronisation periodique du modele de munitions depuis le jeu reel
	self.syncTimer = self.syncTimer + dt
	if self.syncTimer >= 1.0 then
		self.syncTimer = 0
		self:syncEconomyFromGame()
	end
	-- nettoie les zombies morts (securite en plus de l'evenement actorDied)
	self:pruneZombies()
	-- Injection des égouts (sewer_story.lua) : la horde est figée, rien n'arrive.
	if self.sheltered then return end
	-- pilote de chasse : les zombies connaissent toujours la position du joueur
	self.chaseTimer = (self.chaseTimer or 0) + dt
	if self.chaseTimer >= (config.ai and config.ai.chaseInterval or 0.5) then
		self.chaseTimer = 0
		self:driveChase()
	end
	self:updateDecay()
	self:updateBarricades(dt)
	-- Les gardes/cooldowns du moteur evitent les doubles attaques entre frames.
	self:updateZombieMelee()
	self:updateHorde(dt)
	self:updateZombieLooks(dt)
	self:updateSpitters(dt)
	self:updateExploders(dt)
	self:updateScreamers(dt)
	self:updateZombieEffects(dt)
	self:updateDeathEffects()
	self:updateStuckZombies()
	require('scripts/stall_guard').update(self, dt)
	-- flux continu + caisses a risque
	global_mode.update(self, dt)
	-- ligne de statut HUD periodique (mode global)
	local statusInterval = (config.hud and config.hud.statusInterval) or 0
	if statusInterval > 0 then
		self.statusTimer = (self.statusTimer or 0) + dt
		if self.statusTimer >= statusInterval and not hud.overlayActive() then
			self.statusTimer = 0
			self:showGlobalStatusLine()
		end
	end
	-- couche musicale tank
	local tanks = 0
	for _, z in ipairs(self.zombies) do
		if z.category == 'tank' then tanks = tanks + 1 end
	end
	audio_director.setTankLayer(tanks > 0 and (config.audio.tankLayerVolume or 0) > 0)
end

--- Ligne de statut HUD du MODE GLOBAL (periodique) : infectes vivants,
-- tanks, caisses encore non approchees.
function controller:showGlobalStatusLine()
	local tanks, cratesLeft = self:globalCounts()
	local fmt = _T and _T('ds_hud_status_global', 'Infected %d | Tanks %d | Crates %d')
		or 'Infected %d | Tanks %d | Crates %d'
	local ok, msg = pcall(string.format, fmt, #self.zombies, tanks, cratesLeft)
	if ok then
		hud.message(msg, 3)
	end
end

--- Sur une map quelconque, replace les points de vague autour du joueur
-- toutes les cinq secondes. Le directeur conserve sa file si aucun point n'est
-- temporairement disponible ; il ne perd aucun ennemi.
function controller:refreshDynamicWavePoints(dt)
	-- Les deux maps QUARANTAINE gardent leurs marqueurs autorisés : le rafraîchissement
	-- dynamique (qui REMPLACE self.spawnPoints) ne doit jamais les écraser. Appelé
	-- seulement en mode 'global' (update), ce garde-fou couvre aussi les chemins
	-- dégénérés où le mode retomberait à 'global' sur une map QUARANTAINE.
	if config.isQuarantineMap(self.currentMapID) then return end
	self.spawnRefreshTimer = (self.spawnRefreshTimer or 0) + dt
	if self.spawnRefreshTimer < 5 then return end
	self.spawnRefreshTimer = 0
	self:collectDynamicSpawnPoints()
end

--- Boucle par frame (appelee via le wrap de game.updateDynamicObjects).
function controller:update(dt)
	intro.update(dt)
	near_zombies.step(self) -- ANTIDOTE : les lointains endormis, quelques-uns par image
	bite.update(self, dt) -- morsure dans le dos ; ici : la main est rendue quoi qu'il arrive
	ending.update(self, dt)
	equipment.update(function() self:adoptLoadout() end)
	self:keepBlade(dt)
	katana.update(self, dt)
	zombie_music.update(self, dt)
	local debugOk, debugErr = pcall(debug_mode.update, self, dt)
	if not debugOk then self:dbg('debugmode', 'mode debug ERREUR: ' .. tostring(debugErr), true) end
	special_waves.update(self, dt)
	boss.update(self, dt)
	sourdine.update(self, dt) -- scènes de SOURDINE ; avant le tir synchronisé, qu'elles allument
	feedback.update(self, dt)
	require('scripts/gasmask').update(near_zombies.view(self), dt) -- mode zombie : air toxique, masque et visière
	require('scripts/hud_quiet').update() -- mode zombie : ni aides de tir et de lunettes, ni munitions
	require('scripts/mission_quiet').update(self, dt) -- missions : aucune indication tant qu'il reste un zombie
	self:syncPlayerLook() -- tenue de survivant : avant le dessin de cette frame
	player_outfit.setEdge(katana.stage()) -- et la lame qu'il tient, ébréchée
	self:updateAmbientOverlay(dt)
	self:updateDarkness(dt)
	require('scripts/zone_mood').update(self, dt) -- mode zombie : lumières par zone
	if antidote.isMap(self.currentMapID) and lighting.keepGoggles then
		pcall(function() lighting.keepGoggles(getPlayerActor and getPlayerActor() or nil) end)
	end
	audio_director.update(dt, self.zombies) -- volume et position des sons en cours
	floors.update(self) -- avant tout mode : sans escalier, ANTIDOTE ne se finit pas
	turrets.update(self, dt) -- tourelles et base ; avant la horde, qui lit z.turretTarget
	steve_sniper.update(self, dt) -- tir synchronisé depuis le toit
	far_days.update(self, dt) -- jours et nuits du Ravitaillement éloigné ; avant la mini-carte
	first_steps.update(self, dt) -- début guidé ; avant le directeur, dont il retient la première nuit
	minimap.update(self) -- mutator Mini-carte, dans tous les modes
	cache_map.update(self) -- vue du ciel des caches (Ravitaillement éloigné)
	zombie_anim.update(near_zombies.view(self), dt) -- poses, annonces et élan avant le coup
	shove.update(self, dt) -- assauts de face à repousser, plongeons de loin
	feast.update(self, dt) -- infectés penchés sur un corps
	maim.update(self, dt) -- démembrements et rampants
	downed.update(self, dt) -- zombies à terre ; après maim, avant la zone de tout le corps
	require('scripts/downed_fungus').update(self, dt) -- leur couronne de champignons
	fake_dead.update(self, dt) -- infectés couchés qui semblent morts
	require('scripts/mycelium').update(self, dt) -- tapis qui écoutent ; avant slumber, qui juge l'agitation
	slumber.update(self, dt) -- infectés endormis dans le décor ; avant pace, qui les laisse en place
	wall_wake.update(self, dt) -- morts au mur qui se réveillent
	fungal_nests.update(self, dt) -- amas colonisés contre les murs, à détruire ou contourner
	colony_fire.update(self, dt) -- le feu contre la colonie : flammes, cendres, air assaini
	require('scripts/corpse_rot').update(self, dt) -- morts au sol qui se colonisent
	require('scripts/stomp').update(self, dt) -- achever au pied un zombie à terre
	pace.update(self, dt) -- répit entre deux coups, écart des corps, « Carry » retiré
	require('scripts/recoil').update(dt) -- recul court et progressif des infectés touchés
	require('scripts/target_marker').update(self, dt) -- marqueur de l'ennemi visé (mode Zombie)
	if love and love.physics then
		local boxed, why = pcall(crawl_hitbox.update, dt, near_zombies.list(self), love.physics,
			self.rising and self.rising.bodies)
		if not boxed and not self.crawlBoxFailed then
			self.crawlBoxFailed = true
			dlog('zone des rampants : ' .. tostring(why))
		end
	end
	local hudOk, hudErr = pcall(self.updateHud, self, dt)
	if not hudOk then dlog('hud contextuel ERREUR: ' .. tostring(hudErr)) end
	-- Temps de jeu accumulé depuis les dt moteur : dt=0 en pause ne fait avancer
	-- ni l'anti-blocage, ni le temps de survie, ni les cooldowns du mod.
	self.gameTime = (self.gameTime or 0) + dt
	-- Éclairage/NVG : retry apply tant que le joueur est absent, puis
	-- maintain(dt). Jamais sans le mutator Vision nocturne, ni sans world (menu).
	if self.features.night and self.currentWorldObj ~= nil
		and config.lighting and config.lighting.enabled ~= false then
		self:updateLighting(dt)
		local nightOk, nightErr = pcall(self.updateNightBattery, self, dt)
		if not nightOk then
			dlog('lunettes ERREUR: ' .. tostring(nightErr))
			darkness.setGoggles(true) -- panne : la vue reste ouverte
		end
	end
	if not self.infectionFailed then
		local sickOk, sickErr = pcall(self.updateInfection, self, dt)
		if not sickOk then
			self.infectionFailed = true
			dlog('infection ERREUR, abandonnee : ' .. tostring(sickErr))
		end
	end
	zombie_talk.update(self, dt)
	dialogue_silence.update(self.features.zombie, dt)
	-- répliques entières, au-dessus du noir et de la visière
	require('scripts/dialogue_front').update(self.features.zombie or self.features.night)
	if not self.risingFailed then
		local riseOk, riseErr = pcall(self.updateRising, self, dt)
		if not riseOk then
			self.risingFailed = true
			dlog('morts qui se relevent ERREUR, abandonne : ' .. tostring(riseErr))
			if self.rising then self.rising:stop(true) end
			self.rising = nil
		end
	end
	-- Un directeur inerte (boss de SOURDINE) ne lance aucune vague.
	if self.mode == 'global' and (not self.director or self.director.inerte) then
		if self.escape then
			-- Une erreur de Fuite ne doit jamais figer les zombies.
			local escapeOk, escapeErr = pcall(self.updateEscape, self, dt)
			if not escapeOk then
				dlog('mode Fuite ERREUR, abandonne : ' .. tostring(escapeErr))
				self:endEscape()
			end
		end
		radio.update(self, dt)
		steve_timer.update(self, dt)
		sewer_story.update(self, dt)
		sewer_horde.update(self, dt)
		sewer_carnage.update(self, dt)
		sewer_finale.update(self, dt)
		sewer_reload.update(self, dt)
		armory_siege.update(self, dt)
		self:updateGlobal(dt)
		return
	end
	if not self.director then return end
	self:dbg('update_hook', 'hook update OK, dt=' .. tostring(dt), true)
	-- etat periodic visible (debug) + neutralisation slo-mo periodique
	self.dbgTimer = (self.dbgTimer or 0) + dt
	if self.dbgTimer >= 5 then
		self.dbgTimer = 0
		self:neutralizeSlomo()
		local d = self.director
		local huntDetail = ''
		local first = self.zombies[1]
		if first and first.actor then
			pcall(function()
				local a = first.actor
				local x, y = a:getPos()
				local st = a:getState()
				local path = a:getPath()
				local dx, dy = a:getDestPosWorld()
				huntDetail = string.format(' | %s pos=%.0f,%.0f path=%d dest=%.0f,%.0f',
					tostring(st and st.id), x, y, type(path) == 'table' and #path or 0, dx, dy)
			end)
		end
		self:dbg('state', 'vague ' .. tostring(d.wave) .. ' etat=' .. tostring(d.state)
			.. ' z=' .. tostring(#self.zombies) .. ' file=' .. tostring(d.queue and #d.queue or 0)
			.. huntDetail)
	end
	-- ligne de statut HUD periodique (localisee)
	local statusInterval = (config.hud and config.hud.statusInterval) or 0
	if statusInterval > 0 then
		self.statusTimer = (self.statusTimer or 0) + dt
		if self.statusTimer >= statusInterval and not hud.overlayActive() then
			self.statusTimer = 0
			self:showStatusLine()
		end
	end
	-- resynchronisation periodique du modele de munitions depuis le jeu reel
	self.syncTimer = self.syncTimer + dt
	if self.syncTimer >= 1.0 then
		self.syncTimer = 0
		self:syncEconomyFromGame()
	end
	-- mort du joueur
	if not self.playerDead and self:isPlayerDead() then
		self:onPlayerDeath()
		return
	end
	if self.playerDead then return end
	-- largages : vieillissement, expiration, ramassage par proximite
	if self.drops then
		self.drops:update(dt)
		local px, py = self:getPlayerPos()
		if px and py then
			local radius = config.ammo.pickupRadius or 48
			local function full(drop)
				return self.economy ~= nil and self.economy:wouldRefusePickup(drop.ammoID)
			end
			local okGrab, grabbed = pcall(self.drops.grabBoxes, self.drops, getPlayerActor(), px, py, radius)
			if okGrab and grabbed then
				self.ammoFullWarned = false
				self:syncEconomyFromGame()
				audio_director.play('ds_pickup_ammo')
			elseif not okGrab then
				self:dbg('boxes', 'boites ERREUR: ' .. tostring(grabbed), true)
			end
			-- Pistolet et fusil tombent au même point : d'abord un lot que la
			-- réserve accepte, sinon un lot plein à côté le cacherait. Une boîte ne
			-- passe ici que pleine, pour le message : pickup() la compterait deux fois.
			local nearId = self.drops:nearest(px, py, radius, function(drop)
				return not drop.obj and not full(drop)
			end) or self.drops:nearest(px, py, radius, full)
			if nearId then
				local drop = self.drops.drops[nearId]
				if drop then
					-- reserve pleine ? message et on laisse le drop au sol
					if full(drop) then
						if not self.ammoFullWarned then
							self.ammoFullWarned = true
							if not (hud.isZombie and hud.isZombie()) then -- aucun HUD de munitions
								hud.message(_T and _T('ds_msg_ammo_full', 'Reserve pleine') or 'Reserve pleine', 2)
							end
						end
					else
						self.ammoFullWarned = false
						local got = self.drops:pickup(nearId)
						if got then
							pcall(function()
								local player = getPlayerActor()
								if player and player.giveAmmo then
									player:giveAmmo(got.ammoID, got.amount)
								end
							end)
							if self.economy then
								self.economy:pickup(got.ammoID, got.amount)
							end
							audio_director.play('ds_pickup_ammo')
							dlog('ramassage: ' .. got.amount .. ' x ' .. got.ammoID)
						end
					end
				end
			end
		end
	end
	-- alerte munitions basses (une fois par franchissement de seuil)
	if self.economy then
		local st = self:getAmmoState()
		if st and st.low and not self.lowAmmoWarned then
			self.lowAmmoWarned = true
			hud.ammoAlert(3)
			audio_director.play('ds_low_ammo')
		elseif st and not st.low then
			self.lowAmmoWarned = false
		end
	end
	-- couche musicale tank
	local tanksAlive = self.director.aliveByCategory.tank or 0
	audio_director.setTankLayer(tanksAlive > 0 and (config.audio.tankLayerVolume or 0) > 0)
	-- Conversion des renforts/drops globaux lorsque Zombie est combiné à Waves.
	-- Sans directeur, updateGlobal appelle cette même fonction puis retourne :
	-- il n'y a donc jamais de double scan dans la boucle commune.
	if self.globalState then
		global_mode.update(self, dt)
	end
	if self.mode == 'global' then
		self:refreshDynamicWavePoints(dt)
	end
	-- pause : le jeu n'appelle pas update en pause, mais on verifie quand meme
	local events = self.director:update(dt, #self.spawnPoints)
	for _, ev in ipairs(events) do
		special_waves.onEvent(self, ev)
		boss.onEvent(self, ev)
		wave_bonus.onEvent(self, ev)
		require('scripts/gasmask').onEvent(self, ev) -- masques reposés entre deux vagues
		turrets.onEvent(self, ev)
		far_days.onEvent(self, ev) -- écrit la direction annoncée avant que la suite la lise
		night_report.onEvent(self, ev)
		first_steps.onEvent(self, ev)
		if ev.type == 'sleepers' then
			self:planSleepers(ev)
		elseif ev.type == 'wave_start' then
			self.waveDirectional = ev.directional == true
			self.waveAngle = tonumber(ev.angle)
			dlog('=== VAGUE ' .. ev.wave .. ' === (budget '
				.. wave_director.budgetForWave(self.director.cfg or config.waves, ev.wave) .. ')')
			local specialText = special_waves.startText(ev)
			if specialText then
				hud.message(specialText, 4, nil, { danger = true })
			else
				hud.waveMessage(ev.wave)
			end
			audio_director.play('ds_wave_start')
			-- deblocage du fusil a pompe a la vague configurée (une fois/run)
			if ev.wave >= (config.ammo.shotgunUnlockWave or 3) then
				self:giveShotgun()
			end
		elseif ev.type == 'spawn' then
			-- Seule la création est couverte par ce pcall : si le zombie a été
			-- créé puis qu'un message HUD échoue, on ne le remet PAS en file.
			local spawnOk, entry = pcall(function()
				return self:spawnZombie(ev.category, ev.point, {
					directional = self.waveDirectional,
					angle = self.waveAngle,
				})
			end)
			if not spawnOk then
				dlog('erreur spawn ' .. tostring(ev.category) .. ' : ' .. tostring(entry))
				self.director:notifySpawnFailed(ev.category)
			elseif not entry then
				self.director:notifySpawnFailed(ev.category)
			else
				-- Les notifications ne doivent jamais faire perdre un spawn réussi.
				local notifyOk, notifyErr = pcall(function()
					if ev.category == 'sprinter' and not self.introShown.sprinter then
						self.introShown.sprinter = true
						hud.message(_T and _T('ds_msg_sprinter_intro', 'Des sprinters rodent') or 'Sprinters!', 3)
					end
					if ev.category == 'spitter' and not self.introShown.spitter then
						self.introShown.spitter = true
						hud.message(_T and _T('ds_msg_spitter_intro', 'Des lanceurs approchent') or 'Throwers!', 3)
					end
					if ev.category == 'exploder' and not self.introShown.exploder then
						self.introShown.exploder = true
						hud.message(_T and _T('ds_msg_exploder_intro', 'Des explosifs arrivent') or 'Exploders!', 3, nil, { danger = true })
					end
					if entry.category == 'screamer' and not self.introShown.screamer then
						self.introShown.screamer = true
						hud.message(_T and _T('ds_msg_screamer_intro', 'Un hurleur approche') or 'Screamer!', 3, nil, { danger = true })
					end
					if ev.category == 'tank' and not self.introShown.tank then
						self.introShown.tank = true
						hud.message(_T and _T('ds_msg_tank_intro', 'Un tank approche') or 'Tank!', 3, nil, { danger = true })
					end
					if not special_waves.isSilent(self) then audio_director.play('ds_spawn_distant') end
				end)
				if not notifyOk then dlog('notification spawn : ' .. tostring(notifyErr)) end
			end
		elseif ev.type == 'wave_end' then
			dlog('=== vague ' .. ev.wave .. ' terminee === score=' .. self.director.score
				.. (ev.timeout and (' (delai sans kill, survivants=' .. tostring(ev.survivors)
					.. ', abandonnes=' .. tostring(ev.dropped) .. ')') or ''))
			if ev.timeout then
				hud.message(_T and _T('ds_msg_wave_timeout', 'Ils sont toujours là...') or 'They are still out there...', 3)
			else
				hud.message(string.format((_T and _T('ds_msg_wave_cleared', 'Vague %d terminee') or 'Vague %d terminee'), ev.wave), 3)
			end
			audio_director.play('ds_wave_end')
			katana.waveEnded(ev.wave)
		elseif ev.type == 'intermission_start' then
			dlog('intermission (' .. config.waves.intermissionTime .. 's)')
			self:spawnSupplyDrop()
			if self.scavenge then self.scavenge:restock() end
		end
	end
	self:updateSleeperPlacement()
	-- nettoie les zombies morts (securite en plus de l'evenement actorDied)
	self:pruneZombies()
	-- pilote de chasse : les zombies connaissent toujours la position du
	-- joueur (comportement horde — un goon en alerte ne charge pas sans
	-- avoir vu sa cible)
	self.chaseTimer = (self.chaseTimer or 0) + dt
	if self.chaseTimer >= (config.ai and config.ai.chaseInterval or 0.5) then
		self.chaseTimer = 0
		self:driveChase()
	end
	self:updateDecay()
	self:updateBarricades(dt)
	if self.scavenge then self.scavenge:update(self) end
	self:updateZombieMelee()
	self:updateHorde(dt)
	self:updateZombieLooks(dt)
	self:updateSpitters(dt)
	self:updateExploders(dt)
	self:updateScreamers(dt)
	self:updateZombieEffects(dt)
	self:updateDeathEffects()
	self:updateStuckZombies()
	require('scripts/stall_guard').update(self, dt)
	night_report.update(self, dt) -- avant les bonus : un écran après l'autre
	wave_bonus.update(self, dt)
end

--- Largage de ravitaillement d'intermission : une position, un message, et
-- autant d'entrées que de types de munitions (9x19MM puis 12G si débloqué).
function controller:spawnSupplyDrop()
	if not self.drops then return end
	local px, py = self:getPlayerPos()
	if not px then
		dlog('largage annule : position joueur inconnue')
		return
	end
	local ammoCfg = config.ammo
	local x, y = self.drops:rollSupplyPosition(px, py,
		ammoCfg.supplyMinDistance or 120, ammoCfg.supplyMaxDistance or 260,
		global_mode.reachablePoints(px, py) or {})
	local diffMult = difficultyPreset().dropMult
	local items = supply_drops.intermissionLoadout(ammoCfg, self.shotgunGiven, diffMult)
	local spawned, refused = 0, 0
	for i, item in ipairs(items) do
		local id, merged = self.drops:spawn(x, y, item.ammoID, item.amount)
		if id then
			spawned = spawned + 1
			-- Boîte du jeu, décalée pour que pistolet et fusil se voient tous les
			-- deux. Sans elle, le lot reste logique : ramassé, mais pas dessiné.
			if not merged then
				self.drops.drops[id].obj = global_mode.placeCrate(
					x + (i - (#items + 1) / 2) * 12, y, item.ammoID, item.amount)
			end
			dlog('largage ravitaillement @ ' .. math.floor(x) .. ',' .. math.floor(y)
				.. ' (' .. item.amount .. ' x ' .. item.ammoID .. ')'
				.. (merged and ' (fusion)' or ''))
		else
			refused = refused + 1
		end
	end
	if spawned > 0 then
		hud.message(_T and _T('ds_msg_supply_drop', 'Largage de ravitaillement') or 'Supply drop', 3)
	else
		dlog('largage refuse : plafond de drops atteint')
	end
	if refused > 0 then
		dlog('largage partiel : ' .. refused .. ' type(s) refuse(s) par le plafond')
	end
	-- Les munitions des zombies de QUARANTAINE restent logiques ; le mode global
	-- utilise separement de vrais ammo_pickup suivis par objet.
	return spawned > 0
end

--- Gestionnaire d'evenements jeu.
function controller:handleEvent(eventID, ...)
	if eventID ~= nil and eventID == displayChanged() then
		-- Fenêtre recréée : le jeu a rechargé ses textures, la tenue n'y est plus.
		player_outfit.forget()
		survivor_portraits.forget()
		self:syncPlayerOutfit()
		return
	end
	if eventID ~= nil and eventID == game.EVENTS.RETURNED_TO_MAIN_MENU then
		base_save.forget()
		breakthrough.forget()
		sourdine.forget()
		self.sdRemoved = nil
		debug_mode.stop()
		bite.reset()
		shove.reset()
		pace.reset()
		require('scripts/recoil').reset()
		require('scripts/stomp').reset()
		player_outfit.sync(nil) -- apparence du jeu dès le menu
		survivor_portraits.sync(false)
		return
	end
	if eventID == game.EVENTS.RESET_STARTED then
		-- Le reset de mort/reload réinitialise le MÊME world sans MAP_LOADED.
		-- Détruire les références à l'ancienne run avant world:reset().
		dlog('RESET_STARTED recu — ancienne run à nettoyer')
		base_save.forget()
		breakthrough.forget()
		maim.forget() -- le jeu reprend les mêmes ennemis, avec tous leurs membres
		require('scripts/corpse_rot').forget()
		self:teardownMode()
		return
	end
	if eventID == game.EVENTS.RESET_FINISHED then
		-- playerActor:reset(playerSaveData) est terminé : nouvelle run sur le
		-- même world. givePlayerLoadout réutilise l'arme restaurée sans doublon.
		dlog('RESET_FINISHED recu — nouvelle run')
		self.savefileLoaded, self.resumed = nil, false
		self:onMapLoaded()
		return
	end
	if eventID == game.EVENTS.MAP_LOADED then
		-- Preuve moteur : MAP_LOADED est fired par finalizeWorld APRES world:finalize
		-- et la creation des NPC. C'est donc le point d'initialisation canonique,
		-- sur loadMap frais comme sur chargement de savefile.
		dlog('evenement MAP_LOADED recu (world finalise)')
		self.resumed, self.savefileLoaded = self.savefileLoaded == true, nil
		if not self.resumed then base_save.forget() breakthrough.forget() door_breach.forget() wall_wake.forget() end
		self:onMapLoaded()
		return
	end
	if eventID == game.EVENTS.FINISHED_LOAD then
		-- Sur savefile, FINISHED_LOAD précède finalizeWorld/MAP_LOADED ; sur loadMap
		-- frais il n'existe pas. On ne l'utilise donc jamais pour initialiser tôt.
		-- Il signale seulement que la partie qui arrive est une reprise.
		self.savefileLoaded = true
		base_save.stash(game.saveData)
		breakthrough.stash(game.saveData)
		door_breach.stash(game.saveData)
		wall_wake.stash(game.saveData)
		sourdine.stash(game.saveData)
		dlog('evenement FINISHED_LOAD recu (initialisation geree par MAP_LOADED)')
		return
	end
	if eventID == actor.EVENTS.DIED then
		-- un acteur est mort : si c'est un de nos zombies (spawned OU converti
		-- en mode global), son de mort + drop + notification du directeur
		-- (mode quarantine uniquement) + retrait de la liste
		local deadActor = ...
		if deadActor then
			for i, z in ipairs(self.zombies) do
				if z.actor == deadActor then
					local zcfg = config.zombies[z.category]
					self:notifyZombieKilled(z)
					dlog('zombie ' .. z.category .. ' tue (vague ' .. z.wave .. ')')
					-- Mort explosive différée : jamais d'_explode() imbriqué dans
					-- le receiver DIED. La profondeur évite les réactions infinies.
					local explosionX, explosionY = nil, nil
					pcall(function()
						if deadActor.getCenter then
							explosionX, explosionY = deadActor:getCenter()
						end
					end)
					local depth = death_effects.deathDepth(self.deathEffects, deadActor,
						self.activeExplosionDepth)
					local exploded = self:settleExploder(z, depth)
					if explosionX and explosionY and not z.fallen then -- à terre : il explosera à sa vraie mort
						death_effects.enqueue(self.deathEffects, z.category,
							explosionX, explosionY, depth)
					end
					-- Position partagee par le son spatialise et le drop. Elle reste
					-- dans la portee du bloc DIED (et non limitee au seul if deathSound).
					local px, py = nil, nil
					pcall(function()
						if deadActor.getCenter then px, py = deadActor:getCenter() end
					end)
					trip.noteCorpse(self, px, py)
					-- Son de mort par categorie, attache au corps pour le suivi 3D.
					local deathSound = ({ normal = 'ds_death_normal',
						sprinter = 'ds_death_sprinter', tank = 'ds_death_tank',
						spitter = 'ds_death_spitter',
						exploder = 'ds_external_death_exploder',
						screamer = 'ds_external_death_screamer' })[z.category] or 'ds_death_normal'
					-- L'explosion couvre le râle : il ne sert que désamorcé ou à terre.
					if exploded == nil or exploded == 'defused' or exploded == 'fuse' then
						audio_director.playAt(deathSound, deadActor)
					end
					-- drop de munitions selon la categorie
					if self.drops and zcfg and not z.selfDestruct and not z.counted then
						local diffMult = difficultyPreset().dropMult
						local drop = self.drops:rollZombieDrop(z.category, zcfg, diffMult)
						if drop then
							local dx, dy = px, py
							if not dx then
								pcall(function()
									if deadActor.getCenter then dx, dy = deadActor:getCenter() end
								end)
							end
							if dx and dy then
								if self.mode == 'global' then
									-- mode global : drop REEL visible (ammo_pickup
									-- canonique, ramassage automatique du jeu,
									-- plafond au sol) au lieu du drop logique
									local obj = global_mode.placeDeathDrop(self, dx, dy,
										drop.ammoID, drop.amount)
									if obj then
										dlog('drop zombie (reel): ' .. drop.amount .. ' x ' .. drop.ammoID)
									end
								else
									local did = self.drops:spawn(dx, dy, drop.ammoID, drop.amount)
									if did then
										dlog('drop zombie: ' .. drop.amount .. ' x ' .. drop.ammoID)
									end
								end
							end
						end
					end
					if self.aiTracker then
						self.aiTracker:forget(deadActor)
					end
					if self.horde then self.horde:forget(deadActor) end
					table.remove(self.zombies, i)
					break
				end
			end
		end
	end
end

--- Dispatcher de chargement de map, appele sur MAP_LOADED apres finalizeWorld.
-- FINISHED_LOAD est seulement journalise : il precede finalize sur savefile et
-- n'existe pas sur loadMap frais. Le dedup utilise l'identite du worldObject,
-- recree a chaque load et mis a nil au dechargement.
--   map QUARANTAINE (config.isQuarantineMap : 'quarantine' ou 'quarantine_usine')
--                    -> mode QUARANTAINE (directeur de vagues)
--   autre map + mod actif -> MODE GLOBAL (conversion zombies, ambiance,
--                            flux continu, caisses a risque)
--   pas de world (menu)   -> aucun mode
function controller:onMapLoaded()
	local mapID = nil
	local world = nil
	pcall(function()
		world = game.worldObject
		if world and world.getMapID then mapID = world:getMapID() end
	end)
	-- dedup : meme chargement deja traite
	if self.modeActive and world == self.currentWorldObj and mapID == self.currentMapID then
		dlog('onMapLoaded duplique ignore (meme world/map)')
		return
	end
	dlog('chargement map detecte : ' .. tostring(mapID))
	-- teardown de l'etat du mode precedent (references vers l ancien world)
	self:teardownMode()
	self.currentWorldObj = world
	self.currentMapID = mapID
	self:syncMapFeatures(mapID)
	self:syncPlayerOutfit()
	if not world then
		dlog('pas de worldObject (menu ?) — aucun mode actif')
		return
	end
	map_repairs.apply(world, mapID) -- portes corrigées depuis la sauvegarde
	if antidote.isMap(mapID) then pcall(world_art.dressSoldiers, world) end
	local features = self.features
	-- Avant la conversion : les places des infectés en plus se cherchent sans ces portes.
	if features.zombie then broken_doors.apply(world, mapID) end
	if features.zombie then door_breach.apply(world, mapID) end -- celles brisées avant la sauvegarde
	if features.zombie then dlog('portes ouvertes au joueur : ' .. open_doors.apply(world, mapID)) end
	if not (features.zombie or features.waves or features.night) then
		if features.minimap then
			-- Mini-carte seule : un affichage, rien d'autre ne change sur la map.
			self:installUpdateHook()
			self.mode = 'minimap'
			self.modeActive = true
			return
		end
		dlog('aucune feature active — map laissée vanilla')
		return
	end
	-- Éclairage/NVG : UNIQUEMENT avec le mutator Vision nocturne. Sans lui,
	-- aucune API lighting n'est appelée (map laissée vanilla). Si le joueur
	-- n'est pas encore spawné, update() réessaiera via updateLighting.
	if features.night and config.lighting and config.lighting.enabled ~= false then
		self:applyLighting()
	elseif features.zombie and config.lighting and lighting.softenGlare then
		lighting.softenGlare(config.lighting.zombieGlare)
	end
	self:applyAmbientOverlay()
	-- Dès maintenant : sinon la vue reste ouverte jusqu'au premier update.
	self.darknessRetry = 0
	self:updateDarkness(0)
	if not (features.zombie or features.waves) then
		-- Vision nocturne seule : ennemis, sons et règles du jeu intacts.
		self:installUpdateHook()
		self.mode = 'night'
		self.modeActive = true
		return
	end
	zombie_types.protectWorldRemoval(world)
	pcall(zombie_props.start, world) -- écrans éteints, voitures et billets usés
	pcall(self.updateDecay, self) -- tout le décor sali, peint pendant le chargement
	-- graine de run commune aux deux modes
	local seed = math.floor((love.timer.getTime() * 1000) % 2147483647)
	if seed <= 0 then seed = 1 end
	self.rngState = seed
	local rng = self.makeRng(seed)
	self.rng = rng
	self.deathEffects = death_effects.new(config.fx and config.fx.explosions, rng)
	self.activeExplosionDepth = nil
	body_guard.reset(dlog)
	self.runStartTime = self.gameTime or 0
	dlog('graine du run: ' .. seed)
	zombie_types.register()
	self:installUpdateHook()
	-- Zombie convertit les ennemis existants/suivants ; Waves ajoute le
	-- directeur. Les deux appels sont cumulables et Waves reste utilisable seul.
	if self.features.zombie and config.global and config.global.enabled then
		self:startGlobalMode(mapID)
	end
	if self.features.waves then
		self:startQuarantineMode(mapID)
	end
	if self.features.escape then self:startEscape(mapID) end
	-- Si l'initialisation a ete refusee (par exemple pas de joueur), on laisse
	-- un prochain MAP_LOADED réessayer au lieu de dedup un echec.
	self.modeActive = self.mode ~= nil
	if self.modeActive and equipment.MAPS[mapID] then
		-- Sans mutator, l'événement de chargement de sauvegarde peut manquer : une
		-- introduction déjà notée à la première vue du monde dit la même chose.
		equipment.request(world, self.resumed, antidote.introPlayed(cutscene))
	end
	-- Avant la première image : l'écran de chargement lance les dialogues du début.
	if self.modeActive and self.features.zombie then dialogue_silence.start() end
	if self.modeActive then
		local talkOk, talkErr = pcall(zombie_talk.start)
		if not talkOk then
			zombie_talk.stop()
			dlog('paroles ERREUR, phrases du jeu gardees : ' .. tostring(talkErr))
		end
	end
end

--- Arrete le mode precedent et nettoie les references vers l'ancien world.
function controller:teardownMode()
	require('scripts/mission_quiet').reset()
	intro.stop()
	sourdine.stop(self) -- avant boss.reset : elle rend l'apparition des zombies
	bite.reset() -- avant zombie_anim.reset : il rend le joueur et le dessin du zombie
	shove.reset()
	pace.reset()
	katana.stop()
	zombie_music.reset()
	require('scripts/recoil').reset()
	window_vault.reset() -- personne ne reste en plein saut
	require('scripts/stomp').reset()
	downed.reset() -- avant zombie_anim.reset : il rend le dessin du dessous
	fake_dead.reset()
	slumber.reset()
	wall_wake.reset()
	fungal_nests.stop()
	colony_fire.stop()
	zombie_anim.reset() -- rend aux zombies leur dessin et leur coup
	maim.reset()
	crawl_hitbox.reset()
	if lighting.softenGlare then lighting.softenGlare(nil) end
	pcall(zombie_props.stop) -- avant world:reset : textures et objets rendus
	ending.stop()
	equipment.stop()
	debug_mode.stop() -- avant world:reset, qui réutilise le joueur
	run_report.close()
	if self.bench then self.bench.stop() end
	special_waves.reset(self)
	boss.reset(self)
	feedback.reset()
	require('scripts/gasmask').stop() -- rend la barre de vie
	require('scripts/corpse_rot').reset()
	require('scripts/downed_fungus').reset()
	require('scripts/dialogue_front').stop()
	wave_bonus.reset(self)
	night_report.reset(self)
	first_steps.stop(self)
	-- Retire d'abord la superposition pour ne jamais la laisser sur du vanilla.
	self:restoreAmbientOverlay()
	self:restoreDarkness()
	require('scripts/zone_mood').stop()
	self.darknessRetry = 0
	self.battery, self.gogglesOn = nil, nil
	if self.spitter then pcall(self.spitter.restore, self.spitter) end
	self.spitter, self.spitterRetry = nil, 0
	if self.exploder then pcall(self.exploder.restore, self.exploder) end
	self.exploder, self.exploderRetry = nil, 0
	spore_burst.reset()
	if self.barricade then self.barricade:restore() end
	self.barricade = nil
	if self.decay then self.decay:restore() end
	self.decay = nil
	if self.fungus then self.fungus:restore() end
	self.fungus = nil
	if self.fungusGlow then self.fungusGlow:restore() end
	self.fungusGlow = nil
	broken_doors.restore()
	door_breach.restore()
	if self.screamer then pcall(self.screamer.restore, self.screamer) end
	self.screamer, self.screamerRetry = nil, 0
	self:endEscape()
	if self.infection then self.infection:stop() end
	self.infection, self.infectionFailed = nil, nil
	if self.rising then self.rising:stop() end
	self.rising, self.risingFailed = nil, nil
	near_zombies.forget(self)
	self.farWait, self.farFailed = nil, nil
	self.radio = nil
	radio.stop()
	turrets.stop()
	self.turretsFailed = nil
	steve_sniper.stop()
	self.sniperFailed = nil
	far_days.stop()
	self.farDaysFailed = nil
	steve_timer.stop(self)
	sewer_story.stop(self)
	sewer_horde.stop(self)
	sewer_carnage.stop(self)
	sewer_finale.stop(self)
	sewer_reload.stop(self)
	armory_siege.stop(self)
	floors.stop(self)
	minimap.stop()
	cache_map.stop()
	cache_map.failed = nil
	zombie_talk.stop()
	dialogue_silence.stop()
	self.talk = nil
	hurt_view.stop()
	pcall(function() require('scripts/target_marker').stop() end)
	pcall(hud.restoreOverlay)
	self.hudValues, self.hudTimer, self.hudRetry = nil, 0, 0
	-- Restaure l'éclairage/NVG si le module l'avait appliqué (restore protégé,
	-- idempotent). Placé EN PREMIER : même si la suite du teardown échoue, les
	-- lumières sont rendues. stop() est couvert via cet appel (pas de doublon).
	if self.lightingApplied then
		self.lightingApplied = false
		local ok, err = pcall(lighting.restore)
		if not ok then dlog('lighting restore ERREUR: ' .. tostring(err)) end
	end
	self.lightingApplyAttempts = 0
	if lighting.releaseGoggles then pcall(lighting.releaseGoggles) end
	audio_director.setTankLayer(false)
	local player = getPlayerActor and getPlayerActor() or nil
	if player then horde_ai.glueSetPlayerSlow(player, 1) end
	self:clearBloodSplats()
	-- Filet anti-crash au quit : couvre aussi les corps déjà prunés.
	zombie_types.ensureWorldNPCListsForWorld(self.currentWorldObj or (game and game.worldObject))
	global_mode.reset(self)
	for key in pairs(dbgShown) do dbgShown[key] = nil end
	self.modeActive = false
	self.mode = nil
	self.director = nil
	self.economy = nil
	self.drops = nil
	if self.scavenge then self.scavenge:stop() end
	self.scavenge = nil
	self.aiTracker = nil
	self.zombies = {}
	self.spawnPoints = {}
	self.globalState = nil
	self.deathEffects = nil
	self.activeExplosionDepth = nil
	self.horde = nil
	self.hordeSlowApplied = 1
	self.hordeSeq = 0
	self.sleeperQueue = {}
	self.reachable = nil
	self.sightCursor, self.chaseCursor = 0, 0
	self.lurkerNext, self.lurkerLeft, self.voiceGate = 0, 0, 0
	self.currentWorldObj = nil
	self.currentMapID = nil
	-- Le nouveau world repart de zero ; l'ancien playerDead est volontairement
	-- conserve jusqu'a ce teardown si un restart est demande.
	self.restartPending = false
	self.gameTime = 0
	self.runStartTime = 0
	self.rng = nil
	self.rngState = nil
	self.playerDead = false
	self.playerWeaponGiven = false
	self.playerWeapon = nil
	self.shotgunGiven = false
	self.shotgunWeapon = nil
	self.bladeGiven = false
	self.bladeWeapon = nil
	self.introShown = {}
	self.lowAmmoWarned = false
	self.ammoFullWarned = false
	self.chaseTimer = 0
	self.looksTimer = 0
	self.spawnRefreshTimer = 0
	self.syncTimer = 0
	self.statusTimer = 0
	self.dbgTimer = 0
	self.waveDirectional = false
	self.waveAngle, self.waveOrigin = nil, nil
	dlog('teardown mode precedent effectue')
end

--- Diagnostic audio visible uniquement avec config.debug. Le thread de loading
-- recoit le chemin sans le prefixer ; getInfo permet de verifier sa resolution
-- dans le filesystem principal avant de conclusions sur l'audibilite.
function controller:debugAudioInfo()
	if not config.debug then return end
	local ok, err = pcall(function()
		local fs = love and love.filesystem
		if not fs then return end
		local dirs = fs.getCurrentDirectory and fs.getCurrentDirectory() or 'nil'
		if type(dirs) == 'table' then dirs = table.concat(dirs, '|') end
		local data = registered and registered.soundData
			and registered.soundData.ds_external_moan_normal or nil
		local path = data and type(data.sound) == 'table' and data.sound[1] or nil
		local function info(candidate)
			if not candidate or not fs.getInfo then return 'no-api' end
			local okInfo, result = pcall(fs.getInfo, candidate)
			if not okInfo then return 'ERR:' .. tostring(result) end
			return result and tostring(result.type) or 'nil'
		end
		local bare = 'sounds/zombies/ds_external_moan_normal.ogg'
		self:dbg('audioinfo', 'cwd=' .. tostring(dirs), true)
		self:dbg('audiopath', 'path=' .. tostring(path) .. ' info=' .. info(path)
			.. ' bare=' .. info(bare) .. ' data=' .. tostring(data ~= nil), true)
	end)
	if not ok then dlog('debug audio info: ' .. tostring(err)) end
end

--- Points de vagues dynamiques pour une map quelconque : huit directions
-- autour du joueur, snappées sur le pathfinding et filtrées par distance.
-- QUARANTAINE conserve ses quatre position_marker authored.
function controller:collectDynamicSpawnPoints()
	local px, py = self:getPlayerPos()
	if not px or not py then return 0 end
	local minDist = config.spawn.minDistanceFromPlayer or 500
	local radius = minDist + 100
	local scanRadius = config.global and config.global.pfScanRadius or 6
	local points = {}
	for i = 0, 7 do
		local angle = (i / 8) * 2 * math.pi
		local cx = px + math.cos(angle) * radius
		local cy = py + math.sin(angle) * radius
		local pt = global_mode.findPFPoint(px, py, cx, cy, scanRadius)
		if pt and global_mode.distanceInRange(px, py, pt.x, pt.y, minDist, nil) then
			local duplicate = false
			for _, existing in ipairs(points) do
				local dx, dy = existing.x - pt.x, existing.y - pt.y
				if dx * dx + dy * dy < 64 * 64 then
					duplicate = true
					break
				end
			end
			if not duplicate then
				local id = 'dynamic_' .. tostring(#points + 1)
				points[#points + 1] = { x = pt.x, y = pt.y, id = id }
			end
		end
	end
	self.spawnPoints = points
	return #points
end

--- Mode VAGUES : QUARANTAINE ou n'importe quelle autre map. Le directeur est
-- indépendant du mutator Zombie ; globalState ne sert ici qu'au pathfinding,
-- aux drops et, si Zombie est actif, au scan de conversion des renforts.
function controller:startQuarantineMode(mapID)
	-- Comme en mode global, ne pas dedup une initialisation sans joueur :
	-- un prochain MAP_LOADED pourra reessayer au lieu de demarrer sans arme.
	if not getPlayerActor() then
		dlog('mode quarantine ignore : pas de joueur (menu / world non finalise ?)')
		return false
	end
	mapID = mapID or self.currentMapID or config.mapID
	-- Les DEUX maps QUARANTAINE (historique 'quarantine' et usine 'quarantine_usine',
	-- config.isQuarantineMap) partagent le mode 'quarantine' ; toute autre map reste 'global'.
	self.mode = config.isQuarantineMap(mapID) and 'quarantine' or 'global'
	self:ensureHorde()
	local rng = self.rng
	self.playerDead = false
	self.introShown = {}
	self.lowAmmoWarned = false
	self.ammoFullWarned = false
	self.shotgunGiven = false
	self.waveDirectional = false
	self.waveAngle, self.waveOrigin = nil, nil

	self:collectSpawnPoints()
	-- Repli dynamique refusé sur les DEUX maps QUARANTAINE : chacune a ses propres
	-- marqueurs (position_marker_u_1..32 du .gdsmap historique, u_1..u_30 posés par la
	-- recette iv1_5) ; le repli ne sert qu'aux autres maps, sans marqueurs.
	if #self.spawnPoints == 0 and not config.isQuarantineMap(mapID) then
		self:collectDynamicSpawnPoints()
	end
	if #self.spawnPoints == 0 then
		-- Ne jamais demarrer une vague impossible a terminer. L'echec reste
		-- visible et modeActive=false permet qu'un nouvel evenement réessaie.
		dlog('ERREUR: aucun point de spawn trouve — mode vagues non démarré sur '
			.. tostring(mapID))
		-- Zombie a déjà converti les ennemis : sans le mode global, plus rien ne
		-- les piloterait.
		self.mode = self.features.zombie and self.globalState and 'global' or nil
		self.modeActive = self.mode ~= nil
		self:dbg('nospawn', 'Aucun point de spawn valide sur ' .. tostring(mapID), true)
		return false
	end
	if self.mode == 'global' and not self.globalState then
		local globalCfg = {}
		for key, value in pairs(config.global) do globalCfg[key] = value end
		globalCfg.convertExistingNPCs = self.features.zombie == true
		globalCfg.continuousSpawns = false
		globalCfg.crates = { enabled = false }
		self.globalState = global_mode.new(globalCfg, rng)
	end
	self.spawnRefreshTimer = 0
	self.director = wave_director.new(self.features.scavenge
		and wave_director.merged(config.waves, config.supplies.waves) or config.waves, rng)
	self.director:start()
	special_waves.attach(self, self.rngState or 1)
	local bossOk, bossErr = pcall(function()
		pcall(require, 'localization/boss')
		boss.attach(self, self.rngState or 1)
	end)
	if not bossOk then dlog('boss indisponibles : ' .. tostring(bossErr)) end
	wave_bonus.attach(self, self.rngState or 1)
	self.drops = supply_drops.new(config.ammo, rng)
	-- Caches lointaines : avec leur mutator, coché d'avance sur QUARANTAINE (bootstrap.lua).
	if self.scavenge then self.scavenge:stop() end
	self.scavenge = self.features.scavenge and scavenge.new(config.scavenge, rng) or nil
	self.aiTracker = zombie_ai.new(config.ai)
	if not self.features.zombie then global_mode.adoptSavedZombies(self) end
	-- « For Supplies » rechargé : la nuit ou le jour repris où ils en étaient.
	base_save.applyDirector(self)
	self:givePlayerLoadout()
	self:giveBlade()
	-- Zombie seul conserve la lame ; avec Waves, le P320 doit être l'arme active
	-- même si startGlobalMode a déjà équipé le couteau avant ce chargement.
	self:equipPlayerLoadout()
	self:neutralizeSlomo()
	-- La liste du mod, muette (scripts/zombie_music.lua). Cette activation n'a
	-- lieu que lorsque le mutator a chargé le runtime et enregistré la playlist.
	global_mode.applyAmbiance()
	dlog('mode quarantine initialise — etat=' .. self.director.state)
	local spriteCount = 0
	for _, category in ipairs(wave_director.CATEGORIES) do
		if zombie_types.spriteStatus[category] then spriteCount = spriteCount + 1 end
	end
	local audioFailures = 0
	for _ in pairs(audio_director.failed or {}) do audioFailures = audioFailures + 1 end
	self:dbg('maploaded', string.format('%d pts, vague=%s, sprites=%d/%d, sang=%s, audioFail=%d',
		#self.spawnPoints, tostring(self.director.state), spriteCount, #wave_director.CATEGORIES,
		tostring(zombie_types.bloodRegistered), audioFailures), true)
	self:debugAudioInfo()
	return true
end

--- Mode GLOBAL : n'importe quelle autre map chargee avec le mod actif.
function controller:startGlobalMode(mapID)
	-- garde : pas de joueur = menu ou ecran hors jeu -> on ne touche a rien
	if not getPlayerActor() then
		dlog('mode global ignore sur ' .. tostring(mapID) .. ' : pas de joueur (menu ?)')
		return false
	end
	self.mode = 'global'
	self.playerDead = false
	self:ensureHorde()
	global_mode.start(self, mapID)
	self:giveBlade()
	if antidote.isMap(mapID) then
		antidote.setAmbience(game.worldObject, sound, config.audio.ambience)
		-- Départ de l'histoire : P320 en main, la lame reste en réserve.
		if antidote.needsLoadout({ cutscene = cutscene, player = getPlayerActor(),
			weaponIDs = equipment.FIREARMS }) then
			self:givePlayerLoadout()
			self:equipPlayerLoadout()
		end
		intro.prepare(game.worldObject, self.resumed or antidote.introPlayed(cutscene))
		ending.prepare(self)
	end
	if sourdine.isMap(mapID) then
		-- Même départ qu'ANTIDOTE : P320 en main ; une sauvegarde garde son équipement.
		pcall(antidote.setAmbience, game.worldObject, sound, config.audio.ambience)
		self:givePlayerLoadout()
		self:equipPlayerLoadout()
		sourdine.start(self, mapID)
	end
	dlog('mode global initialise sur ' .. tostring(mapID))
	return true
end

-- ===========================================================================
-- MODE FUITE, devenu la Percée (règles : scripts/escape.lua, scripts/breakthrough.lua)
-- ===========================================================================

--- Prépare la partie. La sortie est cherchée un peu plus tard, dans updateEscape :
-- au chargement, la position du joueur et la grille ne sont pas encore sûres.
function controller:startEscape(mapID)
	if not (config.escape and config.escape.enabled) then return false end
	if self.mode ~= 'global' or self.director then return false end
	self.escape = escape.new(config.escape, config.waves, self.rng)
	-- Même équipement que les vagues : la horde ne se combat pas à la lame. Sur
	-- ANTIDOTE, startGlobalMode l'a déjà donné, et une sauvegarde garde le sien.
	if not antidote.isMap(mapID) then
		self:givePlayerLoadout()
		self:equipPlayerLoadout()
	end
	dlog('mode Fuite sur ' .. tostring(mapID))
	return true
end

--- Fin du mode, quel que soit son état : temps rendu au jeu, écran fermé.
function controller:endEscape()
	self.escape = nil
	self:syncExitArrow()
	local popup = self.escapePopup
	self.escapePopup = nil
	if popup and popup.kill then pcall(popup.kill, popup) end
	self:holdGame(false)
end

--- Fige ou relâche le jeu comme le menu pause (main_menu.lua:183, qui appelle
-- love.addGameDTBlocker, absent de l'environnement des mods). Le jeton est à
-- nous : le vrai menu pause garde son propre état.
function controller:holdGame(active)
	if (self.escapeHeld or false) == active then return false end
	self.escapeToken = self.escapeToken or {}
	local ok, err = pcall(function() mainMenu.setIngameMenuCreated(self.escapeToken, active) end)
	if not ok then
		dlog('pause impossible : ' .. tostring(err))
		return false
	end
	self.escapeHeld = active
	return true
end

--- La flèche du jeu montre la sortie pendant Fuite, et redevient la sienne ensuite.
function controller:syncExitArrow()
	local run = self.escape
	local active = run ~= nil and run:isActive()
	if not active and not self.exitArrow then return end
	self.exitArrow = self.exitArrow or exit_arrow.new({ log = dlog })
	self.exitArrow:sync(active, run and run:target())
end

--- Étapes et sortie : un tronçon par image, puis le compte à rebours démarre.
function controller:searchEscapeExit(px, py)
	local run, world, mapID = self.escape, game.worldObject, self.currentMapID
	local ok, route, detail = pcall(function()
		run.plan = run.plan or escape_steps.plan({
			world = world, player = getPlayerActor(), cfg = run.cfg, rng = run.rng,
			getPath = game.getPath, log = dlog, recent = escape.recentExits(mapID),
			allowed = antidote.isMap(mapID) and antidote.exitFilter(world) or nil,
		})
		return run.plan:advance(px, py)
	end)
	if ok and not route and not detail then return false end
	run.plan = nil
	if ok and route then
		local exit, steps = route.exit, route.steps
		local places = run.cfg.exitMemory * (1 + #steps)
		for i, step in ipairs(steps) do
			escape.remember(mapID, step, places)
			dlog(string.format('etape %d (%s) @ %d,%d : trajet %d px (%s)',
				i, step.kind, step.x, step.y, step.length, step.source))
		end
		escape.remember(mapID, exit, places)
		-- Les poches d'abord : le délai compte aussi ceux qui ne sont pas encore là.
		local route_cfg = config.escape.route
		run.breach = route_cfg and route_cfg.enabled and breakthrough.new(route_cfg, exit, run.rng, self.resumed) or nil
		if run.breach then dlog(#run.breach.pockets .. ' poche(s) sur le trajet') end
		local ideal, parts = self:idealEscapeTime(exit, steps, run.breach and run.breach:threats())
		run.timeParts = parts
		run.steps = #steps > 0 and escape_steps.new(run.cfg.steps, steps) or nil
		local seconds = run:setExit(exit, ideal)
		dlog(string.format('sortie @ %d,%d : trajet %d px (%s), %d s',
			exit.x, exit.y, exit.length, exit.source, seconds))
		if run.steps then
			escape_steps.announce(steps[1].kind, seconds)
		else
			hud.message(string.format(_T and _T('ds_escape_msg_start', 'Get to the exit — the horde arrives in %s')
				or 'Get to the exit — the horde arrives in %s', escape.formatTime(seconds)), 5)
		end
		return true
	end
	dlog('sortie introuvable : ' .. tostring(ok and detail or route))
	if run:searchFailed(ok and detail == 'repaire') then
		hud.message(_T and _T('ds_escape_msg_none', 'No exit can be reached from here yet')
			or 'No exit can be reached from here yet', 5)
	end
	return false
end

--- Une image de jeu du mode Fuite. dt = 0 en pause ; figé pendant les cinématiques.
function controller:updateEscape(dt)
	self:stepEscape(dt)
	self:syncExitArrow()
end

function controller:stepEscape(dt)
	local run = self.escape
	if self.playerDead or not (run:isRunning() or run.phase == escape.PHASE.SEARCH) then return end
	if self:isPlayerDead() then
		if not run:isActive() then return end
		run:playerDied()
		self:learnEscapePace(nil)
		self:onPlayerDeath()
		return
	end
	local okScene, scene = pcall(function() return cutscene.state:getCutscene() end)
	if okScene and scene then return end
	if antidote.isMap(self.currentMapID)
		and run:awaitsScene(dt, antidote.introPlayed(cutscene)) then return end
	local px, py = self:getPlayerPos()
	if not px then return end
	if run.plan and dt > 0 or run:wantsExit(dt) then
		self:searchEscapeExit(px, py)
		return
	end
	local breach = run.breach
	if breach and run:isRunning() then breach:update(self, dt, px, py) end
	if run:wantsPoints(dt) then
		run.points = escape.hordePoints(game.worldObject, px, py, run:target(), run.cfg, getPlayerActor())
		if breach then run.points = breach:behind(run.points) end
	end
	-- livingCounts ignore les ennemis de la carte convertis, comme pour les vagues.
	local alive
	if breach then
		alive = breach:hordeAlive(self, run:aliveCap())
	else
		local awake, sleeping = self:livingCounts()
		alive = awake + sleeping + self:risingBodies()
	end
	for _, ev in ipairs(run:update(dt, px, py, alive)) do
		if ev.type == 'alert' then
			local text = _T and _T('ds_escape_msg_alert', '%d seconds until the horde') or '%d seconds until the horde'
			hud.message(string.format(text, ev.seconds), 3, nil, { danger = true })
			audio_director.play('ds_spawn_distant')
		elseif ev.type == 'horde' then
			dlog('=== HORDE ===')
			if breach then breach:startHorde(self) end
			if run:step() then
				hud.message(_T and _T('ds_escape_msg_horde_steps', 'The horde is coming — keep following the arrow')
					or 'The horde is coming — keep following the arrow', 4, nil, { danger = true })
			else
				hud.message(_T and _T('ds_escape_msg_horde', 'The horde is coming from behind — push on')
					or 'The horde is coming from behind — push on', 4, nil, { danger = true })
			end
			audio_director.play('ds_wave_start')
		elseif ev.type == 'spawn' then
			local player = getPlayerActor and getPlayerActor() or nil
			local spot = run:hordeSpot(px, py, function(point)
				return self:playerSeesPoint(player, px, py, point)
			end)
			local ok, entry = pcall(function()
				return spot and self:spawnZombieAt(ev.category, spot.x, spot.y, { wave = ev.wave }) or nil
			end)
			if not (ok and entry) then
				if not ok then dlog('erreur horde : ' .. tostring(entry)) end
				run:spawnFailed(ev.category)
			elseif breach then
				breach:adopt(entry)
			end
		elseif ev.type == 'escaped' then
			self:onEscaped()
		else
			if breach and ev.type == 'step_noise' then breach:noise(self, ev.x, ev.y) end
			escape_steps.onEvent(ev, getPlayerActor and getPlayerActor() or nil, dlog)
		end
	end
end

--- Sortie atteinte : le jeu se fige et l'écran s'ouvre. Le niveau n'est JAMAIS
-- terminé : ni score, ni sauvegarde, ni changement de niveau.
-- Identifiants du jeu (difficulty.lua) : 'easy' s'y affiche « Normal », 'normal' « Difficile ».
local ESCAPE_DIFFICULTY = { easy_real = 'easy', easy = 'normal', normal = 'hard', ['true'] = 'hard', throwback = 'hard' }

--- Délai idéal jusqu'à cette sortie, selon le trajet, l'équipement, les zombies en
-- chemin, la batterie, la difficulté et le rythme du joueur.
-- @param steps étapes à faire avant elle (facultatif)
-- @param planned zombies prévus sur le trajet, par classe (facultatif)
-- @return secondes, détail du calcul
function controller:idealEscapeTime(exit, steps, planned)
	local cfg, zombies, speed, difficulty = config.escape.time, {}, nil, nil
	for _, z in ipairs(self.zombies) do
		pcall(function()
			if z.actor:isDead() then return end
			local x, y = z.actor:getCenter()
			zombies[#zombies + 1] = { x = x, y = y, category = z.category }
		end)
	end
	pcall(function() speed = getPlayerActor().topSpeed end)
	pcall(function() difficulty = ESCAPE_DIFFICULTY[game.difficulty.id] end)
	local battery = self.features.night and self.battery
	local legs, actions, points = escape_steps.trip(config.escape.steps, steps, exit)
	local threats = escape_time.threatsNear(cfg, points, zombies)
	for category, count in pairs(planned or {}) do threats[category] = (threats[category] or 0) + count end
	local seconds, parts = escape_time.compute(cfg, {
		length = exit.length, climbs = exit.climbs, legs = legs, actions = actions, speed = speed,
		threats = threats,
		night = self.features.night,
		battery = battery and battery.level * config.battery.drainTime or nil,
		difficulty = difficulty or 'normal', skill = escape_time.skill,
	})
	dlog(string.format('delai ideal : %d s (%d px, course %.0f a %.0f px/s, murs %.0f, zombies %.0f, nuit %.0f, etapes %.0f, rythme %.2f)',
		seconds, parts.length, parts.run, parts.speed, parts.climbs, parts.zombies, parts.dark, parts.actions, parts.skill))
	return seconds, parts
end

--- Le prochain délai suit le rythme du joueur. took = nil : mort en chemin.
function controller:learnEscapePace(took)
	local parts = self.escape and self.escape.timeParts
	if not parts then return end
	escape_time.skill = escape_time.learn(config.escape.time, escape_time.skill, parts, took)
	dlog(string.format('rythme du joueur : %.2f', escape_time.skill))
end

function controller:onEscaped()
	local stats = self.escape:stats()
	self:learnEscapePace(stats.time)
	local okRecord, errRecord = pcall(function()
		stats.record, stats.newRecord = run_report.recordTime(self.currentMapID, stats.time, stats.kills)
	end)
	if not okRecord then dlog('record non enregistré : ' .. tostring(errRecord)) end
	dlog(string.format('sortie atteinte en %.0f s, %d tues', stats.time, stats.kills))
	run_report.finish('sortie atteinte')
	audio_director.play('ds_wave_end')
	self:holdGame(true)
	self.escapePopup = hud.escaped(stats, function()
		return self:restartRun()
	end, function()
		self.escapePopup = nil
		-- Rejouer : le rechargement efface lui-même toutes les pauses du jeu.
		if self.restartPending then self.escapeHeld = false else self:holdGame(false) end
	end)
	if not self.escapePopup then
		self:holdGame(false)
		hud.message(_T and _T('ds_escape_title', 'BREAKTHROUGH') or 'BREAKTHROUGH', 6)
	end
end

--- Modificateur Katana, éteint par défaut, en mode zombie seulement : le katana du mod
-- « Katana » en arme de plus (scripts/blade.lua), sinon le couteau de lancer, seule lame du jeu.
function controller:giveBlade()
	local gcfg = config.global
	if not (self.features.katana and self.features.zombie and gcfg and gcfg.bladeWeaponID) then return end
	local player = getPlayerActor()
	if not player then return end
	local weapon = blade.ensure(player)
	if weapon then
		if not self.bladeGiven then
			if not (hud.isZombie and hud.isZombie()) then
				hud.message(_T and _T('ds_msg_blade_given', 'Lame equipee ( mêlée silencieuse )')
					or 'Blade equipped', 3)
			end
		end
		self.bladeWeapon, self.bladeGiven = weapon, true
		return
	end
	if self.bladeGiven then return end
	-- Partie reprise : la lame est déjà dans la sauvegarde, sinon elle doublait
	-- à chaque rechargement.
	local okOwned, owned = pcall(function() return player:getWeaponByID(gcfg.bladeWeaponID) end)
	if okOwned and owned then
		self.bladeWeapon, self.bladeGiven = owned, true
		return
	end
	local ok, err = pcall(function()
		local w = weapons:instantiate(gcfg.bladeWeaponID)
		if not w then error('instantiate a retourne nil pour ' .. gcfg.bladeWeaponID) end
		if w.setOwner then w:setOwner(player) end
		player:addWeapon(w, false, nil, nil, true)
		self.bladeWeapon = w
	end)
	if ok then
		self.bladeGiven = true
		dlog('lame immediate donnee : ' .. gcfg.bladeWeaponID .. ' (mod du katana absent)')
		if not (hud.isZombie and hud.isZombie()) then
			hud.message(_T and _T('ds_msg_blade_given', 'Lame equipee ( mêlée silencieuse )')
				or 'Blade equipped', 3)
		end
	else
		dlog('echec dotation lame : ' .. tostring(err))
	end
end

--- Le katana reste au joueur : le menu d'équipement du jeu (campagne) et les scènes qui
-- désarment retirent toutes les armes, et un niveau repris le rend sans sa case.
function controller:keepBlade(dt)
	self.bladeTimer = (self.bladeTimer or 0) - dt
	if self.bladeTimer > 0 then return end
	self.bladeTimer = 0.5
	if self.playerDead or equipment.isOpen()
		or (loadoutSelectionMenu and loadoutSelectionMenu.loadoutMenuOpen) then return end
	local ok, player = pcall(getPlayerActor)
	if not (ok and player) then return end
	if not (self.features.katana and self.features.zombie) then return blade.untangle(player) end
	local weapon = blade.ensure(player)
	if weapon then self.bladeWeapon, self.bladeGiven = weapon, true end
end

--- Installe le hook par frame.
function controller:installUpdateHook()
	if self.hooked then return end
	local original, hook = game.updateDynamicObjects, { active = true }
	local selfRef = self
	local probe = frame_probe.new(love.timer.getTime, dlog)
	local function tracked() return #selfRef.zombies end
	hook.original = original
	-- sonde détaillée (config.perf.probe) : module lu seulement si elle est demandée
	local perf = config.perf and config.perf.probe
		and require('scripts/perf_probe').install(selfRef, require, love.timer.getTime, dlog)
	local function step(dt)
		probe:begin()
		local ok, err = pcall(selfRef.update, selfRef, dt)
		if not ok then
			dlog('ERREUR update: ' .. tostring(err))
		end
		require('scripts/jump_watch').update(selfRef, dt) -- infectés qui changent de place d'un coup
		probe:finish(tracked)
		run_report.update(selfRef, probe)
		if selfRef.bench then selfRef.bench.update(selfRef) end
	end
	hook.ours = function(dt)
		-- appelle l'original puis la logique du mod
		if perf and hook.active then return perf.frame(original, step, dt) end
		local a, b = original(dt)
		if hook.active then step(dt) end
		return a, b
	end
	game.updateDynamicObjects = hook.ours
	self.updateHook = hook
	self.hooked = true
	dlog('hook updateDynamicObjects installe')
end

--- Desinstalle le hook (retour a la normale). Enveloppée depuis par un autre mod,
-- notre fonction reste dans sa chaîne, mais inerte : ne pas effacer la sienne.
function controller:removeUpdateHook()
	local hook = self.updateHook
	if self.hooked and hook then
		hook.active = false
		if game.updateDynamicObjects == hook.ours then
			game.updateDynamicObjects = hook.original
		end
		self.updateHook, self.hooked = nil, false
		dlog('hook updateDynamicObjects retire')
	end
end

--- Recepteur d'evenements (structure attendue par events:addDirectReceiver).
controller.eventReceiver = {}
function controller.eventReceiver:handleEvent(eventID, ...)
	controller:handleEvent(eventID, ...)
end

--- Banc d'essai demandé ? config.debug, ou le jeu lancé avec --debug. La globale
-- DEBUG_MODE n'est pas visible d'un mod, mais actor.getListableActors (actor src 192)
-- rend mapListable quand elle est vraie, et mapListableNonDebug sinon.
local function wantsBench()
	if config.debug then return true end
	local ok, debug = pcall(function()
		return actor.mapListable ~= nil and actor.getListableActors() == actor.mapListable
	end)
	return ok and debug == true
end

--- Demarre le controleur uniquement lorsqu'un mutator du mod est actif.
-- L'appel reste en DOT, sans paramètre self : le corps qualifie donc
-- explicitement le controleur. Le guard évite les doubles receivers lorsque
-- apply() et postLoad() se succèdent pendant le même chargement de map.
function controller.start()
	if controller.started then return true end
	log.clear()
	dlog('controleur demarre — version ' .. config.modVersion)
	-- Sans cette condition, le module n'est même pas lu.
	controller.bench = wantsBench() and require('scripts/test_bench') or nil
	controller:installUpdateHook()
	-- Avant world:load, qui recrée tout de suite le contenu de la sauvegarde :
	-- les anciennes nomment les classes et le sang du mod.
	pcall(function()
		zombie_types.register()
		zombie_types.ensureClassLists(game.worldObject)
	end)
	events:addDirectReceiver(controller.eventReceiver, {
		game.EVENTS.MAP_LOADED,
		game.EVENTS.FINISHED_LOAD,
		game.EVENTS.RESET_STARTED,
		game.EVENTS.RESET_FINISHED,
	}, 'handleEvent')
	events:addDirectReceiver(controller.eventReceiver, {
		actor.EVENTS.DIED,
	}, 'handleEvent')
	if displayChanged() ~= nil then
		pcall(events.addDirectReceiver, events, controller.eventReceiver, { displayChanged() }, 'handleEvent')
	end
	if game.EVENTS.RETURNED_TO_MAIN_MENU ~= nil then
		pcall(events.addDirectReceiver, events, controller.eventReceiver,
			{ game.EVENTS.RETURNED_TO_MAIN_MENU }, 'handleEvent')
	end
	-- Interface verte en Zombie, tant qu'un niveau est chargé (game.remove vide worldObject).
	ui_tint.watch(function()
		return controller.features.zombie == true and game.worldObject ~= nil
	end, { log = dlog })
	base_save.install(controller)
	breakthrough.install(controller)
	door_breach.install(function() return controller.currentMapID end)
	sourdine.install()
	controller.started = true
	dlog('recepteurs d evenements installes')
	return true
end

--- Arrete le runtime sans désinstaller le mod ni toucher au jeu vanilla.
-- Les modules Lua déjà requis restent en cache jusqu'au redémarrage ; en
-- revanche aucun hook, receiver ou mode de jeu ne continue à s'exécuter.
function controller.stop()
	if events and events.removeDirectReceiver then
		pcall(function()
			events:removeDirectReceiver(controller.eventReceiver, {
				game.EVENTS.MAP_LOADED,
				game.EVENTS.FINISHED_LOAD,
				game.EVENTS.RESET_STARTED,
				game.EVENTS.RESET_FINISHED,
			}, 'handleEvent')
			events:removeDirectReceiver(controller.eventReceiver, {
				actor.EVENTS.DIED,
			}, 'handleEvent')
			if displayChanged() ~= nil then
				events:removeDirectReceiver(controller.eventReceiver, { displayChanged() }, 'handleEvent')
			end
		end)
	end
	if events and events.removeDirectReceiver and game.EVENTS.RETURNED_TO_MAIN_MENU ~= nil then
		pcall(events.removeDirectReceiver, events, controller.eventReceiver,
			{ game.EVENTS.RETURNED_TO_MAIN_MENU }, 'handleEvent')
	end
	controller:removeUpdateHook()
	ui_tint.watch(nil)
	pcall(function() controller:teardownMode() end)
	pcall(player_outfit.sync, nil)
	pcall(survivor_portraits.sync, false)
	controller.started = false
	dlog('controleur arrete')
	return true
end

return controller
