-- DEAD SIGNAL — alerte des infectés de la carte ANTIDOTE : chacun reste à son poste.
--
-- Un infecté aux aguets ne part que s'il voit le joueur (cône court, sans mur), si
-- celui-ci passe tout près (sans mur), s'il est blessé ou touché, ou si un bruit
-- fort et proche l'atteint. Le premier qui part en entraîne au plus quelques-uns de
-- sa pièce, sans seconde vague, et les poursuivants sont plafonnés. Réglages par
-- difficulté : config.antidoteAlert. Sans effet sur les autres cartes.
--
-- L'état vit dans owner.alert, lié à owner.horde : une nouvelle partie en refait un.
-- Aucune surcharge d'instance.
local config = require('scripts/config')
local antidote = require('scripts/antidote')
local horde_ai = require('scripts/horde_ai')
local game_mods = require('scripts/game_mods')
local log = require('scripts/log')

local alert = {}

--- Passages en chasse refusés quand le plafond est atteint. La blessure, le contact
-- et les morts qui se relèvent passent toujours.
local CAPPED = { vue = true, proximite = true, alerte = true }

--- Réglages de la difficulté du jeu, ou nil hors d'ANTIDOTE.
function alert.settings(owner)
	local cfg = config.antidoteAlert
	if not cfg or not antidote.isMap(owner.currentMapID) then return nil end
	local id
	pcall(function() id = game.difficulty.id end)
	return cfg[id] or cfg[config.defaultDifficulty], cfg
end

local function stateOf(owner)
	local state = owner.alert
	if not state or state.horde ~= owner.horde then
		state = { horde = owner.horde, pending = {}, heard = {}, wait = 0 }
		owner.alert = state
	end
	return state
end

local function distance2(x, y, px, py) return (x - px) ^ 2 + (y - py) ^ 2 end

local function chasers(owner)
	local n = 0
	for _, z in ipairs(owner.zombies) do
		if not owner:isDormantZombie(z) then n = n + 1 end
	end
	return n
end

--- Ce passage en chasse dépasse-t-il le plafond ?
function alert.refuses(owner, z, reason)
	local s = alert.settings(owner)
	return s ~= nil and z.converted == true and CAPPED[reason] == true
		and chasers(owner) >= s.chasers
end

--- Retient un infecté sur place un instant ; le délai s'éteint seul.
function alert.hold(z)
	local npc = z.actor
	-- Trace unique : « immobile devant moi » peut venir du plafond de poursuivants.
	if not z.heldLogged then
		z.heldLogged = true
		log.write('[DS] fige : ' .. tostring(z.category) .. ' retenu par le plafond de poursuivants')
	end
	if npc and npc.setPathUseDelay then pcall(npc.setPathUseDelay, npc, 0.5) end
end

--- z vient de partir en chasse : au plus s.spread voisins de la même pièce le
-- suivront. Un infecté ainsi alerté n'en alerte pas d'autres.
function alert.onChase(owner, z, reason)
	z.noticed = nil
	local s, cfg = alert.settings(owner)
	if not s or not z.converted or reason == 'alerte' or s.spread <= 0 then return end
	local x, y = horde_ai.canonicalPlayerPos(z.actor)
	if not x then return end
	local near = {}
	for _, other in ipairs(owner.zombies) do
		if other ~= z and other.senses and not other.held and other.actor then
			local ox, oy = horde_ai.canonicalPlayerPos(other.actor)
			local d2 = ox and distance2(x, y, ox, oy)
			if d2 and d2 <= s.spreadRadius ^ 2 then near[#near + 1] = { z = other, x = ox, y = oy, d2 = d2 } end
		end
	end
	table.sort(near, function(a, b) return a.d2 < b.d2 end)
	local state, left = stateOf(owner), s.spread
	for _, entry in ipairs(near) do
		if left <= 0 then break end
		if horde_ai.glueClearLine(z.actor, x, y, entry.x, entry.y, entry.z.actor) == true then
			left = left - 1
			state.pending[#state.pending + 1] = {
				z = entry.z, from = z, at = (owner.gameTime or 0) + cfg.spreadDelay,
			}
		end
	end
end

local function spreadPending(owner, state, now)
	for i = #state.pending, 1, -1 do
		local entry = state.pending[i]
		if now >= entry.at then
			table.remove(state.pending, i)
			-- Abattu en silence avant d'avoir crié : personne ne bouge.
			if owner:findZombieEntry(entry.from.actor) == entry.from and entry.z.senses
				and owner:findZombieEntry(entry.z.actor) == entry.z then
				owner:wakeZombie(entry.z, nil, 'alerte')
			end
		end
	end
end

--- Vue et proximité des infectés aux aguets. (px, py) : le joueur.
function alert.update(owner, dt, px, py)
	local s, cfg = alert.settings(owner)
	if not s then return end
	local state, now = stateOf(owner), owner.gameTime or 0
	spreadPending(owner, state, now)
	state.wait = state.wait - dt
	if state.wait > 0 then return end
	-- Marche lente ou accroupie : on peut passer plus près, et plus longtemps.
	local quiet = true
	if state.px and now > state.at then
		quiet = distance2(px, py, state.px, state.py) <= (cfg.quietSpeed * (now - state.at)) ^ 2
	end
	state.px, state.py, state.at, state.wait = px, py, now, cfg.interval
	-- « Ennemis toujours en alerte » : ni discrétion ni temps de réaction, mais chacun
	-- reste à son poste et le plafond de poursuivants tient.
	local alerted = game_mods.has('alwaysalert')
	if alerted then quiet = false end
	local near = quiet and s.quiet or s.near
	local delay = alerted and 0 or (quiet and cfg.quietDelay or s.nearDelay)
	local sight = s.sight * game_mods.visionMult()
	local reach = math.max(near, sight)
	local view = { range = sight, halfFov = math.rad(cfg.fov / 2), touch = 0 }
	for _, z in ipairs(owner.zombies) do
		local npc = z.actor
		if npc and z.senses and z.converted and not z.held then
			local x, y = horde_ai.canonicalPlayerPos(npc)
			local d2 = x and distance2(x, y, px, py)
			local reason, wait
			if d2 and d2 <= reach * reach then
				if d2 <= near * near then
					reason, wait = 'proximite', delay
				elseif horde_ai.inSightCone(x, y, horde_ai.viewAngle(npc), px, py, view) then
					reason, wait = 'vue', alerted and 0 or s.sightDelay
				end
			end
			if reason and horde_ai.glueClearLine(npc, x, y, px, py, getPlayerActor()) == true then
				z.noticed = z.noticed or now
				if now - z.noticed >= wait then
					if d2 <= cfg.touch * cfg.touch then reason = 'contact' end
					if not owner:wakeZombie(z, nil, reason) then alert.hold(z) end
				end
			else
				z.noticed = nil
			end
		end
	end
end

--- Portée d'un bruit selon sa nature.
local function rangeOf(owner, s, emitter, soundType)
	if owner:isScream(emitter) then return s.scream end
	local types = noise and noise.SOUND_TYPES or {}
	if soundType == (types.GUNFIRE_SUPPRESSED or 13) then return s.suppressed end
	if soundType == (types.GUNFIRE or 2) then return s.gunshot end
	if soundType == (types.MELEE or 4) or soundType == (types.DOORBASH or 10) then return s.loud end
	return s.other
end

--- Ce bruit décide-t-il cet infecté aux aguets à aller voir ? Portée courte, réduite
-- de moitié à travers un mur, et quelques curieux à la fois seulement.
-- @return toujours vrai hors d'ANTIDOTE
function alert.hears(owner, npc, x, y, emitter, soundType)
	local s, cfg = alert.settings(owner)
	if not s then return true end
	local zx, zy = horde_ai.canonicalPlayerPos(npc)
	if not zx or type(x) ~= 'number' or type(y) ~= 'number' then return false end
	local range, d2 = rangeOf(owner, s, emitter, soundType), distance2(zx, zy, x, y)
	if not owner:isScream(emitter) then range = range * game_mods.noiseMult(soundType) end
	if d2 > range * range then return false end
	if d2 > (range * cfg.muffle) ^ 2
		and horde_ai.glueClearLine(npc, zx, zy, x, y, getPlayerActor()) == false then
		return false
	end
	local heard, now, count = stateOf(owner).heard, owner.gameTime or 0, 0
	for other, untilTime in pairs(heard) do
		if untilTime <= now then heard[other] = nil
		elseif other ~= npc then count = count + 1 end
	end
	if count >= s.investigators then return false end
	heard[npc] = now + cfg.investigateTime
	return true
end

--- Attente avant qu'un poursuivant qui a perdu le joueur reprenne son poste.
function alert.loseTimeout(owner)
	local s, cfg = alert.settings(owner)
	return s and cfg.loseTimeout or config.horde.loseTimeout or 12
end

--- Cet infecté d'une horde en réserve sort-il de sa salle ? Une part fixe selon la
-- difficulté, tirée de son identifiant : la même après un rechargement.
function alert.releases(owner, id)
	local s = alert.settings(owner)
	local n = tonumber(tostring(id):match('(%d+)$'))
	return not s or not n or (n * 0.6180339887) % 1 < s.reserveShare
end

return alert
