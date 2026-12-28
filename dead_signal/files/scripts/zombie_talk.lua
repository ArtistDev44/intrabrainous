-- DEAD SIGNAL — ce qui se dit pendant les combats parle des zombies.
--
-- Les ennemis convertis ne parlent plus (controller:applyZombieVoice), mais le jeu
-- garde les autres voix. Leurs phrases d'origine insultent des gardes, parlent d'un
-- intrus ou appellent la police. Tant que les zombies sont là :
--   1. ces phrases sont remplacées, dans la langue du jeu (localization/zombie_talk.lua) ;
--   2. le joueur commente le combat, dans la bulle du jeu au-dessus de sa tête.
-- zombie_talk.stop() rend les phrases d'origine : une carte sans zombie n'y voit rien.
--
-- Qui parle encore : le joueur, les civils (pedestrian.lua), et les gardes si le mutator
-- Vagues est seul. Les alliés qui suivent le joueur (follower.lua:16) n'ont ni combat ni
-- peur : ils gardent leurs phrases neutres, comme les portes, lampes, blessures et jurons.
--
-- API du jeu (_reference/api_dump/game/, lignes du code source) :
--   talkText.registeredByID[id] : la famille de phrases, dont chaque bulle hérite
--     (talk_text/talk_text.lua:235) ; text = liste de phrases, textLengths = durées,
--     recalculées par onRegister (49) ; textBuffer = tirage sans répétition des cris du
--     joueur (2182, 2188) ; setTextIndex (151) copie la phrase dans la bulle affichée.
--   actor:attemptTalk(id, forcer) (actor.lua:2147) : vrai si la bulle s'affiche ;
--     talkTextTime : temps restant, nil sans bulle ; isTalking (2257), removeTalkText
--     (2087) ; entity:getInLOS (entity.lua:423) : vu par le joueur.
--   Sauvegarde : actor:save (2453) écrit l'identifiant de la bulle et le numéro de sa
--     phrase. Aucun identifiant nouveau ici, donc une partie se relit sans le mod ; un
--     numéro trop grand donne une bulle vide (getText, 162), qui se ferme seule.
local zombie_talk = {}

local config = require('scripts/config')
local log = require('scripts/log')
local special_waves = require('scripts/special_waves')

zombie_talk.VOICE = 'player_bloodlust_base' -- famille des cris du joueur, vide dans le jeu
zombie_talk.PERIOD = 0.25                   -- s entre deux contrôles

--- Groupe de phrases -> familles du jeu qu'il remplace, choisies selon le moment où le
-- jeu les dit (états dans actors/states/ et actors/states/pedestrian/).
zombie_talk.GROUPS = {
	-- le joueur attire un ennemi à la voix (player_controller.lua:6591)
	lure = { 'player_bait' },
	fight = { 'player_bloodlust_base', 'player_iv2_map16_bloodlust' },
	-- peur, fuite, appel au secours ou à la police, découverte d'un mort
	scared = { 'fear_spot_enemy', 'fear_call_for_help', 'fear_call_for_help_pedestrian',
		'fear_hear_sound', 'swear_scared', 'swear_startled', 'swear_startled_combat',
		'swear_deadbody', 'pedestrian_call_cops_1', 'pedestrian_call_cops_2',
		'goon_detect_carry_body' },
	-- on s'adresse au joueur : il n'a rien à faire là, il est armé, il frappe
	warn = { 'pedestrian_offlimits', 'pedestrian_offlimits_warn', 'pedestrian_offlimits_combat',
		'pedestrian_offlimits_prohibited', 'pedestrian_see_melee', 'goon_offlimits',
		'goon_offlimits_warn', 'goon_offlimits_combat', 'goon_offlimits_prohibited',
		'goon_offlimits_repeat', 'goon_offlimits_gone', 'goon_see_melee', 'goon_surprised_weapon',
		'goon_detect_backattack', 'goon_detect_lockpicking', 'alert_allies' },
	-- un bruit, une silhouette, un ennemi perdu de vue
	doubt = { 'become_suspicious', 'become_suspicious_pedestrians', 'detection_increasing',
		'detection_increasing_suspicious', 'detection_increasing_alert', 'alert_startled',
		'alert_searching', 'combat_player_gone_single', 'combat_player_gone_plural' },
	-- les gardes au combat, avec Vagues seul
	guard = { 'swear_combat', 'swear_combat_spec', 'swear_combat_spec_2', 'swear_combat_hurt',
		'swear_ally_death', 'swear_voice_combat', 'alert_allies_combat' },
	radio = { 'radio_chatter', 'radio_combat_backup', 'radio_combat_backup_no_bodies', 'radio_body',
		'radio_investigating', 'radio_investigating_noise', 'camera_radio_spot',
		'camera_radio_spot_social_melee', 'camera_radio_spot_social_prohibited',
		'camera_radio_spot_social_weapon' },
}

local originals -- [famille] = { text, textLengths, textBuffer } du jeu ; nil : rien de remplacé
local buffers = {} -- tirage sans répétition, propre à chaque groupe de cris du joueur

--- Phrases d'un groupe dans la langue du jeu, l'anglais à défaut (translation.lua:209).
function zombie_talk.lines(group)
	local lines = {}
	while true do
		local line = _T('ds_talk_' .. group .. '_' .. (#lines + 1))
		if not line then return lines end
		lines[#lines + 1] = line
	end
end

--- La famille dit-elle en ce moment les phrases du mod ? (dialogue_silence.lua)
function zombie_talk.replaced(family)
	return originals ~= nil and originals[family] ~= nil
end

--- Donne des phrases à une famille du jeu. Les durées d'affichage suivent.
local function speak(family, lines)
	family.text = lines
	family:onRegister()
end

--- Ferme une bulle rouverte par le chargement d'une sauvegarde, avec la phrase du jeu.
local function hush(actor)
	local bubble = actor:isTalking() and actor.talkTextObject
	if bubble and originals[talkText.registeredByID[bubble.id]] then actor:removeTalkText() end
end

--- Remplace les phrases du jeu. Sans effet si c'est déjà fait.
function zombie_talk.start()
	if originals or not (config.talk and config.talk.enabled) then return false end
	require('localization/zombie_talk')
	originals = {}
	local count = 0
	for group, ids in pairs(zombie_talk.GROUPS) do
		local lines = zombie_talk.lines(group)
		for _, id in ipairs(ids) do
			local family = #lines > 0 and talkText.registeredByID[id]
			if family then
				originals[family] = { rawget(family, 'text'), rawget(family, 'textLengths'), rawget(family, 'textBuffer') }
				speak(family, lines)
				if family.textBuffer then family.textBuffer = {} end
				count = count + 1
			end
		end
	end
	log.write('[DS] paroles : ' .. count .. ' familles de phrases parlent des zombies')
	local player = getPlayerActor()
	if player then hush(player) end
	for _, npc in ipairs(game.worldObject:getNPCs()) do hush(npc) end
	return count > 0
end

--- Rend au jeu ses phrases, telles quelles.
function zombie_talk.stop()
	for family, saved in pairs(originals or {}) do
		family.text, family.textLengths, family.textBuffer = saved[1], saved[2], saved[3]
	end
	originals, buffers = nil, {}
end

--- Une phrase du joueur, prise dans un groupe. @return true si la bulle s'affiche
function zombie_talk.say(player, group)
	local family = talkText.registeredByID[zombie_talk.VOICE]
	local lines = zombie_talk.lines(group)
	if not (originals and originals[family]) or #lines == 0 then return false end
	speak(family, lines)
	buffers[group] = buffers[group] or {}
	family.textBuffer = buffers[group]
	return player:attemptTalk(zombie_talk.VOICE) == true
end

-- ---------------------------------------------------------------------------
-- Quand parler. Pur : tout vient de `seen`, mesuré par update.
-- ---------------------------------------------------------------------------

function zombie_talk.new(cfg)
	return setmetatable({ cfg = cfg, wait = cfg.first, calm = 0, fought = 0, crowd = false,
		known = setmetatable({}, { __mode = 'k' }) }, -- tanks déjà annoncés
		{ __index = zombie_talk })
end

--- @param seen { near = zombies éveillés tout près, awake = éveillés sur la carte,
--   tanks = tanks tout près et vus, kills, hits = depuis le dernier contrôle,
--   busy = une autre réplique est en cours }
-- @return groupe à dire, ou nil
function zombie_talk:choose(seen, dt)
	local cfg = self.cfg
	self.wait = math.max(0, self.wait - dt)
	self.calm = seen.awake > 0 and 0 or self.calm + dt
	self.fought = self.fought + seen.kills + seen.hits
	if seen.near == 0 then self.crowd = false end
	if self.calm > cfg.calm * 3 then self.fought = 0 end -- trop tard pour en parler
	if self.wait > 0 or seen.busy then return nil end
	for _, z in ipairs(seen.tanks) do
		if not self.known[z] then return 'big' end
	end
	if seen.hits > 0 then return 'hurt' end
	if seen.near >= cfg.horde and not self.crowd then return 'horde' end
	if seen.kills > 0 and seen.near > 0 then return 'fight' end
	if self.calm >= cfg.calm and self.fought >= cfg.fought then return 'clear' end
	return nil
end

--- La phrase est affichée : ni la même annonce, ni une autre phrase trop tôt.
function zombie_talk:said(group, seen)
	self.wait = self.cfg.gap
	if group == 'big' then
		for _, z in ipairs(seen.tanks) do self.known[z] = true end
	elseif group == 'horde' then self.crowd = true
	elseif group == 'clear' then self.fought = 0 end
end

--- Zombies éveillés autour du joueur. Endormis et aux aguets ne comptent pas.
local function around(owner, px, py, range)
	local near, awake, tanks = 0, 0, {}
	for _, z in ipairs(owner.zombies) do
		if z.actor and not owner:isDormantZombie(z) then
			awake = awake + 1
			local x, y = z.actor:getCenter()
			if (x - px) ^ 2 + (y - py) ^ 2 <= range * range then
				near = near + 1
				if z.category == 'tank' and z.actor:getInLOS() then tanks[#tanks + 1] = z end
			end
		end
	end
	-- Vague silencieuse : rien ne doit prévenir le joueur, sa propre voix non plus.
	if special_waves.isSilent(owner) then near, tanks = math.min(near, 1), {} end
	return near, awake, tanks
end

local function check(owner, state, elapsed)
	local player = getPlayerActor()
	local px, py = owner:getPlayerPos()
	if not (player and px) or owner:isPlayerDead() then return end
	local near, awake, tanks = around(owner, px, py, state.run.cfg.range)
	local seen = { near = near, awake = awake, tanks = tanks, kills = state.kills, hits = state.hits,
		-- Une réplique de l'histoire passe avant un cri. Une bulle aussi, jusqu'à son retrait :
		-- repartir dessus fausse le compte du jeu (updateTo, 69), qui refuse la 4e (106).
		busy = player.talkTextTime or cutscene.state:getCutscene() or dialogueHandler:isActive()
			or dialogueHandler:isMobileDialogueActive()
			-- Le silence après la horde des égouts (scripts/sewer_finale.lua).
			or (owner.sewerFinale and owner.sewerFinale.quiet) }
	state.kills, state.hits = 0, 0
	local group = state.run:choose(seen, elapsed)
	if group and zombie_talk.say(player, group) then state.run:said(group, seen) end
end

local function stateOf(owner)
	owner.talk = owner.talk or { elapsed = 0, kills = 0, hits = 0, run = zombie_talk.new(config.talk) }
	return owner.talk
end

--- Ce que le contrôleur signale : un zombie tué, un coup reçu.
function zombie_talk.onKill(owner) if originals then stateOf(owner).kills = stateOf(owner).kills + 1 end end
function zombie_talk.onHit(owner) if originals then stateOf(owner).hits = stateOf(owner).hits + 1 end end

--- Une image de jeu. Une panne coupe les cris, jamais la partie.
function zombie_talk.update(owner, dt)
	if not originals then return end
	local state = stateOf(owner)
	state.elapsed = state.elapsed + dt
	if state.failed or state.elapsed < zombie_talk.PERIOD then return end
	local ok, err = pcall(check, owner, state, state.elapsed)
	state.elapsed = 0
	if not ok then
		state.failed = true
		log.write('[DS] paroles ERREUR, coupées : ' .. tostring(err))
	end
end

return zombie_talk
