-- DEAD SIGNAL — le katana en seconde arme (modificateur Katana, mode zombie) : le souffle de
-- Sean, l'usure de la lame et la lame coincée. Réglages : config.katana.
--
-- CE QUE FAIT LE MOD « Katana » (Workshop 3489887638), lu dans ses fichiers : 80 dégâts par
-- coup, fixes (weapon:getMeleeDamage rend meleeDamage ; son tableau damageMult ne sert pas), un
-- coup toutes les 0,30 à 0,35 s, sans fin. Pas de parade : deflect_state.lua n'est jamais
-- chargé, et `block` est le temps où l'arme reste occupée après un coup.
--
-- RÈGLES
--   souffle   chaque coup donné compte ; après `combo` coups d'affilée Sean s'essouffle, et tout
--             revient après `rest` s sans frapper ;
--   cadence   `gap` s entre deux coups, `windedGap` essoufflé ;
--   usure     chaque coup porté compte, double sur un tank, le Blindé, une porte ou un mur ; de
--             `damage` à `worn` dégâts en `hits` coups, et la lame ne tranche presque plus ;
--   coincée   sur un tank ou le Blindé, une fois sur sept environ : `stuckTime` s, presque sur place.
-- Aucune jauge : souffle court et geste lent, son sourd et lame ébréchée (scripts/blade_notch.lua).
--
-- API du jeu (désassemblage) :
--   player_state.handleMelee -> actor:performMelee, ou queueMeleeAttack pendant un coup ; la
--     file repart de updateMelee sans repasser par canMelee : la cadence se tient donc ici, sur
--     performMelee du joueur ;
--   actor.performMelee lit weapon:getMeleeTimingConfig() : { damage, strike, block, playback } ;
--   actor._performMelee appelle weapon:onHitMelee(cible), mur et porte compris (sans ACTOR) ;
--   playerAvatar:setAnimSpeed(vitesse, section), curAnimObjs[section] : l'animation en cours.
local blade = require('scripts/blade')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local log = require('scripts/log')

local katana = {}

katana.FACT = 'ds_katana' -- fait du joueur, gardé par la sauvegarde du jeu
katana.rng = math.random

local max, min, floor = math.max, math.min, math.floor

local function cfg() return config.katana end

-- ---------------------------------------------------------------------------
-- Les règles, pures
-- ---------------------------------------------------------------------------

function katana.new(wear)
	return { clock = 0, combo = 0, winded = false, last = -math.huge, nextAt = 0,
		wear = max(0, min(cfg().hits, tonumber(wear) or 0)) }
end

--- Le temps passe ; assez longtemps sans frapper, le souffle revient d'un coup.
function katana.tick(s, dt)
	s.clock = s.clock + dt
	if s.combo > 0 and s.clock - s.last >= cfg().rest then s.combo, s.winded = 0, false end
end

function katana.ready(s) return s.clock >= s.nextAt end

--- Un coup part. @return vrai s'il part essoufflé (geste lent)
function katana.swing(s)
	local slow = s.winded
	s.combo, s.last = s.combo + 1, s.clock
	if s.combo >= cfg().combo then s.winded = true end
	s.nextAt = s.clock + (s.winded and cfg().windedGap or cfg().gap)
	return slow
end

--- Un coup porte. @param hard tank, Blindé, porte ou mur
function katana.strike(s, hard)
	s.wear = min(cfg().hits, s.wear + (hard and cfg().hard or 1))
end

--- 0 lame neuve, 1 usée.
function katana.wornOf(s) return s.wear / cfg().hits end

function katana.damageOf(s)
	return floor(cfg().damage + (cfg().worn - cfg().damage) * katana.wornOf(s) + 0.5)
end

--- L'image de la lame : 0 neuve, puis 1 à 3.
function katana.stageOf(s) return min(3, floor(katana.wornOf(s) * 3 + 0.001)) end

--- 0 au repos, 1 à bout de souffle.
function katana.effortOf(s)
	if not s.winded then return 0 end
	return 1 - 0.4 * max(0, min(1, (s.clock - s.last) / cfg().rest))
end

-- ---------------------------------------------------------------------------
-- La partie en cours
-- ---------------------------------------------------------------------------

local run -- { state, player, weapon, owner, world, slow, asked, stuck, victim, pose, base, timing }
local resting -- { world, state } : la lame retirée par une scène ou un menu garde son usure

local function dlog(msg) log.write('[DS] katana : ' .. tostring(msg)) end

local function torso(player)
	local avatar, sections = player.avatar, playerAvatar and playerAvatar.SECTIONS
	return avatar, sections and sections.TORSO
end

local function drawn(player)
	local avatar, section = torso(player)
	local list = avatar and section and avatar.curAnimObjs and avatar.curAnimObjs[section]
	return list and list[1], avatar, section
end

local function sounds(name, pitch, treble, owner)
	if not (sound and sound.play) then return end
	local ok, container = pcall(sound.play, sound, name, owner)
	if not (ok and container) then return end
	if container.setPitch then
		pcall(container.setPitch, container, pitch * (sound.manager and sound.manager.pitch or 1))
	end
	if treble < 1 and container.setFilter then
		pcall(container.setFilter, container, { type = 'lowpass', volume = 1, highgain = treble })
	end
end

--- La lame se dégage, ou n'est plus coincée dans rien.
local function free()
	if not (run and run.stuck) then return end
	local pose = run.pose
	run.stuck, run.pose, run.victim = nil, nil, nil
	horde_ai.glueSetBladeSlow(run.player, 1)
	-- une autre animation a pu prendre la place : on ne touche qu'à celle qu'on a figée
	local now, avatar, section = drawn(run.player)
	if pose and now == pose.anim then pcall(avatar.setAnimSpeed, avatar, pose.speed, section) end
end

--- Prise dans l'os : le geste s'arrête net sur l'impact, Sean tire dessus presque sur place.
local function jam(victim)
	local s, player, time = run.state, run.player, cfg().stuckTime
	run.stuck, run.victim = s.clock + time, victim
	s.nextAt = max(s.nextAt, run.stuck)
	-- le jeu tient Sean « en plein coup » jusque-là : ni tir, ni changement d'arme
	player.meleeCooldown = (tonumber(player.meleeCooldown) or 0) + time
	if run.weapon.blockWeaponFor then pcall(run.weapon.blockWeaponFor, run.weapon, player.meleeCooldown) end
	horde_ai.glueSetBladeSlow(player, cfg().stuckWalk)
	local anim, avatar, section = drawn(player)
	if anim and avatar.setAnimSpeed then
		run.pose = { anim = anim, speed = anim.speed or run.playback or 3.5 }
		pcall(avatar.setAnimSpeed, avatar, 0, section)
	end
	sounds('katana_hit_wall', 0.72, 0.6, player)
end

--- Un coup vient de porter, cible du jeu ou mur (weapon:onHitMelee).
local function landed(weapon, victim)
	local s = run.state
	local worn = katana.wornOf(s)
	local entry = victim and victim.ACTOR and run.owner:findZombieEntry(victim)
	local heavy = entry and (entry.category == 'tank' or entry.boss == 'blinde')
	if victim and victim.ACTOR then
		sounds('katana_hit_' .. katana.rng(1, 4), 1 - cfg().dull.pitch * worn, 1 - cfg().dull.treble * worn, weapon.owner)
	end
	katana.strike(s, heavy or not (victim and victim.ACTOR))
	weapon.meleeDamage = katana.damageOf(s)
	-- un corps qui tombe rend la lame
	if heavy and not (victim.dead or victim.unconscious or victim.__dsDown) and katana.rng() < cfg().stuck then
		jam(victim)
	end
end

--- Les durées du mod Katana, étirées quand Sean est essoufflé.
local function stretched(base, pace)
	local out = {}
	for key, value in pairs(base) do
		local k = key == 'playback' and pace or (key == 'damage' or key == 'strike' or key == 'block') and 1 / pace
		if not k then
			out[key] = value
		elseif type(value) == 'table' then
			out[key] = {}
			for i, v in pairs(value) do out[key][i] = type(v) == 'number' and v * k or v end
		else
			out[key] = value * k
		end
	end
	return out
end

local function hookWeapon(weapon)
	local own = { onHitMelee = weapon.onHitMelee, getMeleeTimingConfig = weapon.getMeleeTimingConfig,
		onLeftClick = weapon.onLeftClick }
	weapon.__dsKatana = own
	function weapon.onHitMelee(self, victim)
		if not (run and run.weapon == self) then return own.onHitMelee(self, victim) end
		local ok, err = pcall(landed, self, victim)
		if not ok then dlog('coup porté : ' .. tostring(err)) end
	end
	function weapon.getMeleeTimingConfig(self)
		local base = own.getMeleeTimingConfig(self)
		if not (run and run.weapon == self and run.slow and base) then return base end
		if run.base ~= base then run.base, run.timing = base, stretched(base, cfg().windedPace) end
		return run.timing
	end
	-- Le mod allonge la portée le temps du coup, et prend la portée allongée pour l'ancienne
	-- quand on clique deux fois de suite : elle restait longue pour toutes les armes.
	function weapon.onLeftClick(self)
		local owner = self.owner
		if owner and self.origMeleeRange and owner.meleeRange ~= self.origMeleeRange then
			owner.meleeRange = self.origMeleeRange
		end
		return own.onLeftClick(self)
	end
end

local function hookPlayer(player)
	if player.__dsKatanaSwing then return end
	player.__dsKatanaSwing = true
	local original = player.performMelee
	function player.performMelee(self, ...)
		if not (run and run.player == self and self.weapon == run.weapon) then return original(self, ...) end
		if not katana.ready(run.state) then
			run.asked = run.state.clock -- frappé un peu tôt : le coup partira dès que possible
			return
		end
		run.asked, run.slow = nil, katana.swing(run.state)
		return original(self, ...)
	end
end

--- La lame que Sean porte en plus de ses deux armes, en mode zombie.
local function carried(owner)
	if not (owner.features and owner.features.zombie and owner.modeActive) or owner.playerDead then return end
	local ok, player = pcall(getPlayerActor)
	if not (ok and player) then return end
	local weapon = blade.second(player)
	if weapon and player.performMelee then return player, weapon end
end

local function start(owner, player, weapon)
	local world = owner.currentWorldObj
	run = { owner = owner, player = player, weapon = weapon, world = world,
		state = resting and resting.world == world and resting.state
			or katana.new(owner.keptFact and owner:keptFact(katana.FACT)) }
	resting = nil
	weapon.meleeDamage = katana.damageOf(run.state)
	if not weapon.__dsKatana then hookWeapon(weapon) end
	hookPlayer(player)
end

--- L'arme et la marche redeviennent celles du jeu ; l'usure attend le retour de la lame.
local function rest()
	if not run then return end
	free()
	run.weapon.meleeDamage = nil -- retrouve celui de son mod
	resting = { world = run.world, state = run.state }
	run = nil
end

local function step(owner, dt)
	local player, weapon = carried(owner)
	if not player then return rest() end
	if not run or run.player ~= player or run.weapon ~= weapon or run.world ~= owner.currentWorldObj then
		rest()
		start(owner, player, weapon)
	end
	local s = run.state
	katana.tick(s, dt)
	if run.stuck then
		local gone = run.victim.dead or run.victim._isValid == false
		if s.clock >= run.stuck or gone or player.weapon ~= weapon then
			free()
			sounds('katana_foley', 0.9, 1, player)
		end
	end
	if run.asked and katana.ready(s) then
		local late = s.clock - run.asked > cfg().early
		run.asked = nil
		if not late and player.weapon == weapon and player.canMelee and player:canMelee() then player:performMelee() end
	end
	if run.kept ~= s.wear and player.setFact then
		run.kept = s.wear
		player:setFact(katana.FACT, s.wear)
	end
end

--- À chaque image. Une panne rend l'arme telle que son mod l'a prévue.
function katana.update(owner, dt)
	if katana.failed and katana.failed == owner.currentWorldObj then return end
	local ok, err = pcall(step, owner, dt or 0)
	if not ok then
		dlog('ERREUR : ' .. tostring(err))
		katana.failed = owner.currentWorldObj
		pcall(katana.stop)
	end
end

--- Lame neuve : à chaque mission, et toutes les `renewWaves` vagues.
function katana.waveEnded(wave)
	if not run or (tonumber(wave) or 0) % cfg().renewWaves ~= 0 or run.state.wear == 0 then return false end
	run.state.wear = 0
	run.weapon.meleeDamage = katana.damageOf(run.state)
	sounds('katana_foley', 1.1, 1, run.player)
	return true
end

--- Part des démembrements que la lame garde (scripts/maim.lua).
function katana.edge()
	return run and 1 - (1 - cfg().edge) * katana.wornOf(run.state) or 1
end

--- L'essoufflement, pour la respiration (scripts/gasmask_audio.lua).
function katana.effort() return run and katana.effortOf(run.state) or 0 end

--- L'état de la lame dessinée (scripts/player_outfit.lua).
function katana.stage() return run and katana.stageOf(run.state) or 0 end

function katana.getState() return run end

--- Fin de mission, reprise, sortie du mode zombie : la suivante commence avec une lame neuve.
function katana.stop()
	rest()
	resting = nil
end

return katana
