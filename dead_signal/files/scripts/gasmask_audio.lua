-- DEAD SIGNAL — le son du masque à gaz : le verre qui se fêle et la respiration.
-- Appelé par scripts/gasmask.lua (update à chaque image, stop) ; sons de
-- tools/generate_gasmask_audio.py, enregistrés par audio_director.registerAll.
--
-- Le verre est celui des vitres du jeu, lu chez le joueur : rien n'en est copié dans le mod. Chaque
-- coup joue une des trois vitres et, dessous, le grand bris de verre, plus fort et plus grave à
-- mesure que le masque cède. Les fêlures de synthèse ne servent plus que si ces fichiers manquent.
--
-- La respiration n'est pas une boucle : une inspiration puis une expiration, chacune lancée seule,
-- avec une variante, un rythme, une hauteur et un volume tirés à chaque souffle. Elle ne claque
-- donc pas au raccord, ne se répète pas à l'identique et suit l'état dès le souffle suivant.
--
-- API du jeu (désassemblage d'Intravenous 2) :
--   sound:play(name, nil, nil, nil, volume) (engine/soundchannel.lua:288) → soundmanager:play, qui
--     applique ce volume dès la première image, en plus du réglage « effets » du jeu (volumeType) ;
--   container:setPitch(p) (sound_container.lua:57) ; sound.manager:stopSound(container) ;
--   le menu pause appelle sound.manager:pause puis resume : un souffle commencé reprend où il était.
-- Rien ici n'émet de bruit dans le monde : les infectés n'entendent pas ces sons.
local config = require('scripts/config')
local log = require('scripts/log')
local audio_director = require('scripts/audio_director')

local gasmask_audio = {}

gasmask_audio.rng = math.random

local VARIANTS = {
	ds_mask_in_calme = 3, ds_mask_out_calme = 3,
	ds_mask_in_court = 3, ds_mask_out_court = 3,
	ds_mask_in_siffle = 3, ds_mask_out_siffle = 3,
	ds_mask_gasp = 3, ds_mask_cough = 3,
	ds_mask_crack_light = 3, ds_mask_crack_heavy = 2, ds_mask_crack_severe = 2,
	-- morsure et lunettes (scripts/visor_signs.lua, tools/generate_visor_audio.py)
	ds_mask_heart = 2, ds_mask_creak = 3, ds_mask_scrape = 2,
	ds_mask_nvg_tick = 2, ds_mask_nvg_drop = 2, ds_mask_nvg_on = 2, ds_mask_nvg_off = 2,
	ds_mask_nvg_beep = 2, ds_mask_nvg_full = 2,
}
gasmask_audio.VARIANTS = VARIANTS
gasmask_audio.SHATTER = 'ds_mask_shatter'

-- Deux barres dans le chemin : même fichier, mais une source à nous (audio_director.SEWER_LOOP).
-- { nom, fichier du jeu, copies : un second coup ne coupe pas les éclats du premier }
local PANES = 3
gasmask_audio.GAME_GLASS = {
	{ 'ds_mask_vitre_1', 'sounds/impact//window1.ogg', 2 },
	{ 'ds_mask_vitre_2', 'sounds/impact//window2.ogg', 2 },
	{ 'ds_mask_vitre_3', 'sounds/impact//window3.ogg', 2 },
	{ 'ds_mask_bris', 'sounds/ambient//glass_break.ogg', 3 },
}
-- Par bruit de synthèse remplacé : volume de la vitre, du grand bris, et hauteur. Réglés pour
-- passer par-dessus le cri d'un coureur, le choc et un tir (tools/tests/ds_test_glass_loudness.py).
gasmask_audio.GLASS = {
	ds_mask_crack_light = { pane = 0.8, smash = 0.38, pitch = 1.08 },
	ds_mask_crack_heavy = { pane = 0.85, smash = 0.56, pitch = 1 },
	ds_mask_crack_severe = { pane = 0.85, smash = 0.75, pitch = 0.95 },
	ds_mask_shatter = { pane = 0.7, smash = 1, pitch = 0.88 },
}

local function cfg() return config.gasmaskAudio or {} end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function mix(a, b, t) return a + (b - a) * t end

function gasmask_audio.names()
	local out = { gasmask_audio.SHATTER }
	for family, count in pairs(VARIANTS) do
		for i = 1, count do out[#out + 1] = family .. '_' .. i end
	end
	table.sort(out)
	return out
end

--- Appelé par audio_director.registerAll, avant le chargement des sons. Sans position : on est
-- dans le masque.
function gasmask_audio.registerSounds(register, sfxDef)
	for _, name in ipairs(gasmask_audio.names()) do
		local def = sfxDef(name, 'sounds/player/' .. name .. '.ogg', 1)
		def.noSpatial = true
		register(name, def)
	end
	for _, s in ipairs(gasmask_audio.GAME_GLASS) do
		if audio_director.gameFileExists(s[2]) then
			local def = sfxDef(s[1], s[2], 1)
			def.sound = { s[2] } -- chemin du jeu, pas du mod
			def.noSpatial = true
			register(s[1], def, s[3])
		else
			log.write('[masque] verre du jeu absent, repli sur la synthèse : ' .. s[2])
		end
	end
end

-- --- L'état du souffle (sans jeu) ------------------------------------------------------

--- Effort de 0 (à l'aise) à 1 (à bout) : verre abîmé, réserve d'air et course se cumulent.
function gasmask_audio.strain(integrity, air, exertion)
	local damage = 1 - clamp(integrity or 1, 0, 1)
	local short = 1 - clamp(air or 1, 0, 1)
	return 1 - (1 - 0.9 * damage) * (1 - 0.85 * short) * (1 - 0.45 * clamp(exertion or 0, 0, 1))
end

--- Le timbre : calme, court et rauque, puis sifflant.
function gasmask_audio.tier(strain)
	if strain < (cfg().shortFrom or 0.3) then return 'calme' end
	if strain < (cfg().wheezeFrom or 0.62) then return 'court' end
	return 'siffle'
end

--- Durée d'un cycle (s) et volume à cet effort.
function gasmask_audio.period(strain)
	return mix(cfg().periodCalm or 4.4, cfg().periodWorst or 1.5, clamp(strain, 0, 1) ^ 0.8)
end

function gasmask_audio.volume(strain)
	return mix(cfg().volumeCalm or 0.16, cfg().volumeWorst or 0.75, clamp(strain, 0, 1) ^ 1.2)
end

--- Le bruit d'un coup, plus lourd à mesure que le masque cède.
function gasmask_audio.crackFamily(after)
	if after >= 0.75 then return 'ds_mask_crack_light' end
	if after >= 0.25 then return 'ds_mask_crack_heavy' end
	return 'ds_mask_crack_severe'
end

-- --- La lecture ------------------------------------------------------------------------

local state = nil

local function fresh()
	return { playing = {}, last = {}, wait = 0.6, inhale = true, exertion = 0, strain = 0 }
end

--- Une variante au hasard, jamais deux fois la même de suite.
local function variant(family, count)
	count = count or VARIANTS[family]
	local last = state.last[family]
	local i = 1 + math.floor(gasmask_audio.rng() * (last and count - 1 or count))
	i = math.min(i, last and count - 1 or count)
	if last and i >= last then i = i + 1 end
	state.last[family] = i
	return family .. '_' .. i
end

--- @param slot 'breath', 'glass'… : ce qui est encore en cours y est retenu pour être coupé
-- @return vrai si le son est parti
local function play(slot, name, volume, pitch)
	if volume <= 0 or not (sound and sound.play) or not audio_director.isLoaded(name) then return end
	local ok, container = pcall(sound.play, sound, name, nil, nil, nil, clamp(volume, 0, 1))
	if not ok then
		log.write('[masque] son ' .. name .. ' : ' .. tostring(container))
		return
	end
	if not container then return end
	if container.setPitch then
		local speed = sound.manager and sound.manager.pitch or 1 -- le ralenti du jeu
		pcall(container.setPitch, container, (pitch or 1) * speed)
	end
	state.playing[slot] = container
	return true
end

local function silence(slot)
	local container = state.playing[slot]
	state.playing[slot] = nil
	if container then pcall(function() sound.manager:stopSound(container) end) end
end

local function jitter(amount) return 1 + (gasmask_audio.rng() * 2 - 1) * amount end

--- Le verre part à l'image même du coup, avec le choc du jeu et le cri de l'infecté.
local function smash(family)
	local gain, mixed = cfg().glass or 1, gasmask_audio.GLASS[family]
	local pitch = mixed.pitch * jitter(0.04)
	local pane = play('glass', variant('ds_mask_vitre', PANES), gain * mixed.pane, pitch)
	local body = play('smash', 'ds_mask_bris', gain * mixed.smash, pitch)
	if pane or body then return end
	play('glass', family == gasmask_audio.SHATTER and family or variant(family), gain, jitter(0.04))
end

local function glass(mask)
	local now, before = mask:level(), state.level
	state.level = now
	if before == nil then return end
	if now > before + 0.001 then -- masque neuf : une grande bouffée
		state.wait, state.inhale = 0.25, true
		return
	end
	if now > before - 0.001 then return end
	if now <= 0 then
		smash(gasmask_audio.SHATTER)
		-- Le verre d'abord, le premier haut-le-cœur ensuite.
		silence('breath')
		state.wait, state.inhale = 0.9, true
	else
		smash(gasmask_audio.crackFamily(now))
	end
end

--- Sans masque : hoquets et quintes, de plus en plus serrés jusqu'à l'étouffement.
local function choke(mask)
	local grace = mask.cfg.grace or 20
	local u = 1 - clamp(mask.grace / math.max(1, grace), 0, 1)
	state.strain = 1
	local cough = gasmask_audio.rng() < 0.45
	play('breath', variant(cough and 'ds_mask_cough' or 'ds_mask_gasp'),
		(cfg().breath or 1) * mix(0.45, 0.85, u) * jitter(0.1), jitter(0.06))
	state.wait = mix(2.6, 1.15, u) * jitter(0.2)
	state.inhale = true
end

--- Ce que le filtre encrassé laisse passer : 1 tant qu'il va bien, 0,35 saturé.
function gasmask_audio.filterEase(filter, low)
	low = low or 0.25
	return 0.35 + 0.65 * clamp((filter or 1) / low, 0, 1)
end

local function breathe(mask)
	if not mask:protecting() then return choke(mask) end
	local f = mask.cfg and mask.cfg.filter
	local ease = f and f.enabled ~= false and gasmask_audio.filterEase(mask.filter, f.low) or 1
	local s = gasmask_audio.strain(mask.integrity, math.min(mask.air or 1, ease), state.exertion)
	s = math.max(s, mask.fright or 0) -- un infecté dans le cou : il halète
	-- près des colonies de champignons, la respiration s'alourdit
	s = math.max(s, ((config.fungusAir or {}).breath or 0.7) * (mask.haze or 0))
	if state.winded then s = math.max(s, 0.61 * state.winded) end -- « court », sans aller au sifflement
	state.strain = s
	local way = state.inhale and 'in' or 'out'
	local period = gasmask_audio.period(s) * jitter(0.09) * (state.winded and 0.6 or 1)
	local family = 'ds_mask_' .. way .. '_' .. gasmask_audio.tier(s)
	-- À bout de souffle, une expiration part parfois en quinte.
	if way == 'out' and s > 0.85 and gasmask_audio.rng() < 0.12 then family = 'ds_mask_cough' end
	play('breath', variant(family), (cfg().breath or 1) * gasmask_audio.volume(s) * jitter(0.1),
		(1 + 0.05 * s) * jitter(0.04))
	state.wait = period * (state.inhale and 0.45 or 0.55)
	state.inhale = not state.inhale
end

local function step(dt, mask, player, px, py, frozen)
	state = state or fresh()
	if frozen then -- mort ou cinématique : plus un souffle ; les éclats finissent de tomber
		silence('breath')
		state.wait, state.inhale, state.from = 0.6, true, nil
		return
	end
	-- Il court s'il a le sprint et avance vraiment ; l'essoufflement monte vite, retombe lentement.
	local sprint = false
	if player and player.getSprinting and state.from then
		local moved = (px - state.from.x) ^ 2 + (py - state.from.y) ^ 2 > 0.04
		sprint = moved and player:getSprinting() == true
	end
	state.from = px and { x = px, y = py } or nil
	if sprint then
		state.exertion = math.min(1, state.exertion + dt / (cfg().windUp or 4))
	else
		state.exertion = math.max(0, state.exertion - dt / (cfg().windDown or 8))
	end
	-- dans les spores d'un nid (gasmask.spores) : il respire fort
	if (mask.spored or 0) > 0 then
		mask.spored = mask.spored - dt
		state.exertion = math.max(state.exertion, 0.75)
	end
	-- à bout de souffle après des coups de katana : il halète aussitôt, et cesse dès qu'il a repris
	local effort = require('scripts/katana').effort()
	if effort > 0 and not state.winded then state.wait, state.inhale = math.min(state.wait, 0.1), true end
	state.winded = effort > 0 and effort or nil
	glass(mask)
	-- filtre neuf : une grande bouffée
	if state.filter and (mask.filter or 1) > state.filter + 0.001 then state.wait, state.inhale = 0.25, true end
	state.filter = mask.filter
	-- la peur coupe le souffle calme : le suivant vient tout de suite
	local fright = mask.fright or 0
	if fright > 0.4 and (state.fright or 0) <= 0.4 then state.wait = math.min(state.wait, 0.15) end
	state.fright = fright
	state.wait = state.wait - dt
	if state.wait <= 0 then breathe(mask) end
end

--- @param mask le masque de gasmask.lua ; frozen : mort ou cinématique
function gasmask_audio.update(dt, mask, player, px, py, frozen)
	if cfg().enabled == false or not dt or dt <= 0 or not mask then return end
	if state and state.failed then return end
	local ok, err = pcall(step, dt, mask, player, px, py, frozen)
	if not ok then
		log.write('[masque] erreur, son abandonné : ' .. tostring(err))
		gasmask_audio.stop()
		state = { failed = true, playing = {} }
	end
end

--- Un son isolé de la visière ou des lunettes (scripts/visor_signs.lua). Un `slot` nommé
-- remplace ce qui y jouait encore (allumage coupé par l'extinction).
function gasmask_audio.cue(family, volume, pitch, slot)
	if not VARIANTS[family] then return end
	state = state or fresh()
	if state.failed then return end
	if slot then silence(slot) end
	play(slot or 'cue', variant(family), volume, pitch)
end

function gasmask_audio.hush(slot)
	if state and state.playing[slot] then silence(slot) end
end

--- Coupe tout : fin de partie, sortie du mode zombie.
function gasmask_audio.stop()
	if state then
		for slot in pairs(state.playing) do
			if slot ~= 'cue' then silence(slot) end
		end
	end
	state = nil
end

function gasmask_audio.getState() return state end

return gasmask_audio
