-- DEAD SIGNAL — tourelles de QUARANTAINE et base du « Ravitaillement éloigné ».
--
-- Les tourelles sont actives sur QUARANTAINE, et partout avec « Ravitaillement éloigné ». Avec ce
-- mode, une base (scripts/base.lua) est montée autour du départ : à l'établi, Y parcourt aussi la
-- réparation, les barrières et les réserves ; à un poste, U prend (ou rachète s'il est vide).
--
-- Par défaut rien à l'écran (ni fantôme ni choix). À côté d'une tourelle, d'un emplacement ou de
-- l'établi, une petite invite ; T ouvre le choix, qui se ferme dès qu'on s'éloigne, sur Échap, en
-- cinématique, à la mort et au vol du drone. En terrain libre, T l'ouvre aussi (sans invite).
-- Touches (positions physiques, identiques en AZERTY) | manette :
--   T | croix haut : ouvre ; puis pose la tourelle, réoriente la voisine, ou ferme l'établi.
--   Y | croix gauche ou droite : choix ouvert, autre modèle ou autre article.
--   U | A : choix ouvert, achète, améliore, recharge, répare ; fermé, agit sur la barrière, le poste ou
--       l'émetteur voisin (son invite est affichée).
--   Échap | B : ferme le choix.
-- La ferraille vient des infectés tués et des vagues nettoyées (config.turrets).
-- Munitions : chaque tir vide le chargeur (turret.ammo) ; vide, la tourelle se tait jusqu'à ce qu'on
-- la recharge contre de la ferraille. L'améliorer la remplit. Le repérage ne tire pas : sans chargeur.
--
-- Une tourelle n'a ni corps physique ni acteur : le mod la tient, la dessine et la fait tirer.
-- Sans base, les infectés préfèrent le joueur : ils ne visent une tourelle que s'il est loin ou
-- caché derrière un mur. Avec la base, les vagues marchent sur l'émetteur (config.emitter) et
-- frappent le tronçon qui leur barre la route (base.route). Cible dans les deux cas :
-- z.turretTarget, lu par controller.reassertDirectChase.
--
-- Sauvegarde : avec la base, tout est écrit dans la sauvegarde du jeu et repris au chargement
-- (scripts/base_save.lua). Sans base, ou au redémarrage de la carte : une partie neuve.
--
-- API du jeu, prouvées par désassemblage (_reference/api_dump/) :
--   actor.takeDamage (actor src 1962) et goon.takeDamage (goon src 4513) :
--     npc:takeDamage(dégâts, actor.DAMAGE_TYPE.BULLET, attaquant, nil) ; attaquant = joueur, la
--     mort suit la voie normale (actor.EVENTS.DIED : butin, score, ferraille).
--   actor:getViewAngle() : degrés, repère de math.atan2 (comme scripts/crossbow.lua).
--   entity:runVerifiedRaycast, via horde_ai.glueClearLine (rien sur le trajet : vrai).
--   actor:canPerformMelee, canMelee, performMelee : coup porté à une tourelle, comme à une porte.
--   sound:playWorld(nom, acteur ou nil, x, y) (scripts/barricade.lua).
--   inputService:addHandler / removeHandler ; 't', 'y' et 'u' ne sont pris ni par
--     game/key_binds.lua ni par game/input_handler.lua (tests/test_real_turret_keys.lua).
--   priorityRenderer:add (monde) ; à l'écran, les lignes passent par scripts/hud_overlay.lua et
--     les touches par scripts/key_prompts.lua (l'invite du jeu).
--   game/shaders/contrast.lua applyLighting : la carte de lumière multiplie tout ce qui est dans
--     l'image principale ; radiosity à la profondeur 70, personnages de 20.2 à 45.5.
local world_layer = require('scripts/world_layer')
local config = require('scripts/config')
local log = require('scripts/log')
local hud = require('scripts/hud')
local horde_ai = require('scripts/horde_ai')
local global_mode = require('scripts/global_mode')
local bonus_window = require('scripts/bonus_window')
local base = require('scripts/base')
local base_save = require('scripts/base_save')
local barriers = require('scripts/barriers')
local base_site = require('scripts/base_site')
local campaign = require('scripts/campaign')
local turret_preview = require('scripts/turret_preview')
local audio_director = require('scripts/audio_director')
local hud_overlay = require('scripts/hud_overlay')
local key_prompts = require('scripts/key_prompts')
local mod_keys = require('scripts/mod_keys')

local turrets = {}

turrets.KEYS = { place = 't', category = 'y', buy = 'u', close = 'escape' }
-- Manette : tous les boutons servent au jeu, ceux-ci ne sont pris que quand ils ont un effet ici.
turrets.PAD = { dpup = 't', dpleft = 'y', dpright = 'y', a = 'u', b = 'escape' }
turrets.CLOSE_DISTANCE = 64         -- px : un choix ouvert en terrain libre se ferme au-delà
turrets.KINDS = { 'mg', 'blast', 'scan' }
turrets.INPUT_DEPTH = 390           -- après la fenêtre bonus et le banc d'essai
-- Les images (tourelles, établi, postes, barrières) passent dans le monde, avant que le jeu
-- n'applique son éclairage (à MAIN_FRAMEBUFFER_PRIORITY) : elles sont éclairées comme le décor.
-- Au-dessus des décalques de la carte, sous les jambes des personnages (20.3).
turrets.LIT_DEPTH = 20.15
turrets.SHADOW = { dx = 3, dy = 3, alpha = 80 } -- ombre portée au sol
turrets.UNDER_OFFSET = -0.33        -- jauges et tirs, avant la composition : sous le noir, comme le décor
turrets.OVER_OFFSET = 5.6           -- sur le noir : voyant des tourelles et repérage
turrets.AIM_GAP = 15                -- ° : en deçà, « Orienter » ne changerait rien
-- Sons du jeu (game/sounds) : joués sur place, sans bruit pour l'IA.
turrets.SOUNDS = { mg = 'mk23_fire_suppressed', blast = 'flaregun_fire', impact = 'frag_explode',
	hit = 'door_bash', broken = 'door_break', repair = 'door_interact_blocked' }
turrets.ALERT_TIME = 3 -- s après le dernier coup reçu : la base est « attaquée »
turrets.PIXELS_PER_METER = 32
--- Articles de l'établi d'une base, dans l'ordre de Y.
turrets.SHOP = { 'mg', 'blast', 'scan', 'repair', 'line', 'walls', 'stores' }
local ITEMS = {
	repair = { 'ds_base_repair', 'Repairs' }, walls = { 'ds_base_walls', 'Barriers' },
	line = { 'ds_base_line', 'New barrier line' },
	stores = { 'ds_base_stores', 'Stores' }, grenade = { 'ds_base_grenades', 'Grenades' },
	molotov = { 'ds_base_molotov', 'Molotov cocktails' }, ammo = { 'ds_base_ammo_name', 'Ammo' }, med = { 'ds_base_med_name', 'Medkits' },
}

-- Une ligne pour dire ce que fait chaque modèle, et les libellés des deux rayons de l'établi.
local ROLES = {
	mg = { 'ds_turret_role_mg', 'one target, rapid fire' },
	blast = { 'ds_turret_role_blast', 'blast hits a group' },
	scan = { 'ds_turret_role_scan', 'sees far, never shoots' },
}

local NAMES = {
	mg = { 'ds_turret_mg', 'Machine gun' },
	blast = { 'ds_turret_blast', 'Area blast' },
	scan = { 'ds_turret_scan', 'Spotter' },
}
local DIRECTIONS = { { 'ds_dir_east', 'east' }, { 'ds_dir_se', 'south-east' }, { 'ds_dir_south', 'south' },
	{ 'ds_dir_sw', 'south-west' }, { 'ds_dir_west', 'west' }, { 'ds_dir_nw', 'north-west' },
	{ 'ds_dir_north', 'north' }, { 'ds_dir_ne', 'north-east' } }

local state = nil       -- partie en cours
local invites = key_prompts.new('tourelles')
local reported = {}

local function dlog(msg) log.write('[tourelles] ' .. tostring(msg)) end

local function fail(what, err)
	local msg = what .. ' ERREUR : ' .. tostring(err)
	if not reported[msg] then
		reported[msg] = true
		dlog(msg)
	end
end

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and type(value) == 'string' then return value end
	end
	return default
end

function turrets.name(kind)
	local entry = NAMES[kind] or ITEMS[kind]
	return tr(entry[1], entry[2])
end

local function say(text, duration)
	local ok, err = pcall(hud.message, text, duration or 2.5)
	if not ok then fail('message', err) end
end

local function cfg() return config.turrets end
--- Réglage qui change quand il y a une base à tenir (config.supplies).
local function rule(key, supplied)
	if supplied then return config.supplies[key] end
	return cfg()[key]
end

local function call(object, method, ...)
	if not object or type(object[method]) ~= 'function' then return nil end
	local ok, a, b = pcall(object[method], object, ...)
	if not ok then fail(method, a) return nil end
	return a, b
end

local function position(object)
	local x, y = horde_ai.canonicalPlayerPos(object)
	return x, y
end

local function distance(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

local function angleTo(ax, ay, bx, by) return math.deg(math.atan2(by - ay, bx - ax)) % 360 end

local function angleGap(a, b) return math.abs((a - b + 180) % 360 - 180) end

-- ---------------------------------------------------------------------------
-- Règles (sans moteur)
-- ---------------------------------------------------------------------------

function turrets.stats(kind, level)
	local c, base = cfg(), cfg().kinds[kind]
	local extra = (level or 1) - 1
	return {
		hp = base.hp + c.levelHp * extra,
		range = base.range + c.levelRange * extra,
		arc = base.arc + c.levelArc * extra,
		damage = base.damage * (1 + c.levelDamage * extra),
		interval = base.interval,
		radius = base.radius,
		ammo = base.ammo and math.floor(base.ammo * (1 + c.levelAmmo * extra)),
	}
end

function turrets.inArc(turret, x, y, range)
	local s = turrets.stats(turret.kind, turret.level)
	local d = distance(turret.x, turret.y, x, y)
	if d > (range or s.range) then return false end
	return d < 1 or angleGap(angleTo(turret.x, turret.y, x, y), turret.angle) <= s.arc / 2
end

--- Le joueur d'abord : une tourelle n'est visée que s'il est loin ou hors de vue.
-- @param see fonction(x, y) -> vrai si le zombie voit ce point
-- @return la tourelle à attaquer, ou nil (chasser le joueur)
function turrets.chooseTarget(list, zx, zy, px, py, see)
	local c = cfg().zombie
	local playerDistance = distance(zx, zy, px, py)
	if playerDistance <= c.playerNear then return nil end
	local best, bestDistance = nil, c.aggro
	for _, turret in ipairs(list) do
		local d = distance(zx, zy, turret.x, turret.y)
		if d <= bestDistance then best, bestDistance = turret, d end
	end
	if not best then return nil end
	if playerDistance <= c.playerSight and see(px, py) then return nil end
	if not see(best.x, best.y) then return nil end
	return best
end

local function newState(owner)
	local c = cfg()
	local stock = {}
	local gift = owner.turretGift -- campagne SOURDINE : tourelle offerte, ni établi ni ferraille
	for _, kind in ipairs(turrets.KINDS) do stock[kind] = (gift or c.startKits)[kind] or 0 end
	return { owner = owner, world = owner.currentWorldObj, gift = gift ~= nil,
		scrap = gift and 0 or c.startScrap, stock = stock,
		selected = 1, shop = 1, list = {}, wrecks = {}, tracers = {}, rings = {}, sparks = {}, marked = {},
		bench = nil, time = 0, thinkIn = 0, nextID = 0 }
end

--- Chargeur plein d'une tourelle ; nil pour celle qui ne tire pas.
local function capacity(turret) return turrets.stats(turret.kind, turret.level).ammo end

--- Coups restants, et le chargeur plein ; nil pour celle qui ne tire pas. Une tourelle reprise d'une
--- sauvegarde d'avant les munitions n'a pas de compte : elle est pleine.
local function rounds(turret)
	local full = capacity(turret)
	if not full then return nil end
	return math.min(turret.ammo or full, full), full
end

local function empty(turret) return rounds(turret) == 0 end

local function play(name, x, y)
	local ok, err = pcall(function() sound:playWorld(turrets.SOUNDS[name], nil, x, y) end)
	if not ok then fail('son', err) end
end

--- Éclats qui s'écartent d'un point : étincelles d'un coup, débris d'une destruction.
local function burst(x, y, count, speed, time, r, g, b)
	for i = 1, count do
		local angle = (i / count) * 2 * math.pi + (x + y + i) % 1.3
		local v = speed * (0.6 + 0.4 * ((i * 7) % 5) / 4)
		state.sparks[#state.sparks + 1] = { x = x, y = y, vx = math.cos(angle) * v, vy = math.sin(angle) * v,
			time = time, color = { r, g, b } }
	end
end

--- Une structure frappée tremble, crache des éclats et met la base en alerte.
local function struck(structure, x, y)
	structure.shake = 0.18
	state.alert = { time = state.time, x = x, y = y }
	burst(x, y, 5, 60, 0.25, 255, 214, 120)
	play('hit', x, y)
end

local function selected() return turrets.KINDS[state.selected] end

local function alive(npc)
	if not npc or npc.IN_DEATH_QUEUE or npc._isValid == false then return false end
	if call(npc, 'isDead') then return false end
	return not call(npc, 'isUnconscious')
end

local function maxTurrets()
	if state.base then return config.supplies.maxTurrets[state.base.lines] end
	return cfg().maxTurrets
end

local function nearTurret(x, y)
	local best, bestDistance = nil, cfg().reach
	for _, turret in ipairs(state.list) do
		local d = distance(x, y, turret.x, turret.y)
		if d <= bestDistance then best, bestDistance = turret, d end
	end
	return best
end

local function atBench(x, y)
	local bench = state.bench
	return bench ~= nil and distance(x, y, bench.x, bench.y) <= cfg().benchReach
end

local function aimOf(player)
	local angle = tonumber(call(player, 'getViewAngle'))
	return angle and angle % 360 or 0
end

--- Où T poserait une tourelle maintenant : devant le joueur, calée sur un emplacement proche.
-- @return x, y, emplacement ou nil, vrai si la place est prise
local function placement(player, px, py)
	local c, angle = cfg(), aimOf(player)
	local x = px + math.cos(math.rad(angle)) * c.placeDistance
	local y = py + math.sin(math.rad(angle)) * c.placeDistance
	if not global_mode.isWalkable(x, y) then x, y = px, py end
	local pad = state.base and base.pad(state.base, x, y, turrets.occupied)
	if pad then x, y = pad.x, pad.y end
	local crowded = state.bench and distance(x, y, state.bench.x, state.bench.y) < c.minSpacing
	for _, other in ipairs(state.list) do
		if distance(x, y, other.x, other.y) < c.minSpacing then crowded = true end
	end
	local e = state.base and state.base.emitter
	if e and distance(x, y, e.x, e.y) < c.minSpacing then crowded = true end
	return x, y, pad, crowded and true or false
end

--- La vue est ailleurs que sur Sean (drone, caméra, fin de partie).
local function away()
	local current = call(getPlayerActor and getPlayerActor() or nil, 'getState')
	local id = type(current) == 'table' and current.id
	return id == 'player_viewing_camera' or id == 'player_dummy' or id == 'player_game_over'
end

--- Les touches ont-elles un effet en ce moment ?
local function ready()
	return not state.owner.playerDead and not state.owner.sheltered and bonus_window.canOpen() and not away()
end

local function turn(player, turret)
	turret.angle = aimOf(player)
	turret.head = turret.angle
	say(string.format(tr('ds_turret_aimed', '%s turned'), turrets.name(turret.kind)))
end

--- @return vrai si la tourelle est posée
local function deploy(player, px, py)
	local kind = selected()
	if state.stock[kind] <= 0 then
		say(string.format(state.gift and tr('ds_turret_none', 'No %s kit left')
			or tr('ds_turret_no_kit', 'No %s kit: buy one at the workbench'), turrets.name(kind)))
		return false
	end
	if #state.list >= maxTurrets() then
		say(string.format(tr('ds_turret_max', '%d turrets at most'), maxTurrets()))
		return false
	end
	local angle = aimOf(player)
	local x, y, _, crowded = placement(player, px, py)
	if crowded then
		say(tr('ds_turret_crowded', 'Not enough room here'))
		return false
	end
	state.stock[kind] = state.stock[kind] - 1
	state.nextID = state.nextID + 1
	local stats = turrets.stats(kind, 1)
	state.list[#state.list + 1] = { id = state.nextID, kind = kind, level = 1, x = x, y = y,
		angle = angle, head = angle, hp = stats.hp, ammo = stats.ammo, cooldown = 0.5 }
	say(string.format(tr('ds_turret_placed', '%s deployed'), turrets.name(kind)))
	dlog('pose ' .. kind .. ' @ ' .. math.floor(x) .. ',' .. math.floor(y))
	return true
end

local function upgrade(turret)
	local c = cfg()
	if turret.level >= c.maxLevel then
		say(string.format(tr('ds_turret_maxed', '%s is already at level %d'), turrets.name(turret.kind), turret.level))
		return
	end
	if state.stock[turret.kind] <= 0 then
		say(string.format(tr('ds_turret_no_kit', 'No %s kit: buy one at the workbench'),
			turrets.name(turret.kind)))
		return
	end
	state.stock[turret.kind] = state.stock[turret.kind] - 1
	turret.level = turret.level + 1
	turret.hp = turrets.stats(turret.kind, turret.level).hp
	turret.ammo = capacity(turret)
	say(string.format(tr('ds_turret_upgraded', '%s upgraded to level %d'), turrets.name(turret.kind), turret.level))
end

function turrets.occupied(x, y)
	for _, turret in ipairs(state and state.list or {}) do
		if distance(x, y, turret.x, turret.y) < cfg().minSpacing then return true end
	end
	return false
end

--- Article proposé à l'établi : celui de Y dans une base, sinon le kit choisi.
local function offered()
	return state.base and turrets.SHOP[state.shop] or selected()
end

local function kitPrice(item)
	return rule('price', state.base)[item]
end

local function priceOf(item)
	return kitPrice(item) or state.base and base.price(state.base, item)
end

local function pay(price)
	if state.scrap < price then
		say(string.format(tr('ds_turret_poor', 'Not enough scrap: %d needed'), price))
		return false
	end
	state.scrap = state.scrap - price
	return true
end

local function buy()
	local item = offered()
	local price = priceOf(item)
	if state.base and kitPrice(item) and (state.kits or 0) >= config.supplies.kitsPerWave then
		say(tr('ds_base_one_turret', 'One turret per wave: come back after the next one'))
	elseif not price then
		say(tr('ds_base_nothing', 'Nothing to buy here'))
	elseif pay(price) then
		if kitPrice(item) then
			if state.base then state.kits = (state.kits or 0) + 1 end
			state.stock[item] = state.stock[item] + 1
			say(string.format(tr('ds_turret_bought', '%s kit bought'), turrets.name(item)))
		else
			base.apply(state.base, item)
			say(string.format(tr('ds_base_bought', '%s: done'), turrets.name(item)))
		end
	end
end

--- Au poste : prendre, ou racheter une unité s'il est vide.
local function useStation(station, player)
	local b, kind = state.base, station.kind
	if b.stock[kind] <= 0 then
		if pay(config.turrets.base.supplyPrice[kind]) then
			b.stock[kind] = 1
			say(string.format(tr('ds_base_restocked', '%s restocked'), turrets.name(kind)))
		end
		return
	end
	local ok, result = pcall(base.take, b, kind, player, state.owner)
	if not ok then
		fail('poste ' .. kind, result)
	elseif result == 'full' then
		say(string.format(tr('ds_base_full', '%s: you already have all you can'), turrets.name(kind)))
	else
		say(string.format(tr('ds_base_taken', '%s taken'), turrets.name(kind)))
	end
end

local function repairTurret(turret)
	if pay(rule('repairPrice', state.base)) then
		turret.hp = turrets.stats(turret.kind, turret.level).hp
		play('repair', turret.x, turret.y)
		burst(turret.x, turret.y, 6, 30, 0.3, 148, 224, 214)
		say(string.format(tr('ds_turret_repaired', '%s repaired'), turrets.name(turret.kind)))
	end
end

--- Ce que coûtent les coups manquants ; nil si rien ne manque.
local function reloadPrice(turret)
	local left, full = rounds(turret)
	if not left or left >= full then return nil end
	return math.ceil(rule('reloadPrice', state.base) * (full - left) / full)
end

local function reloadTurret(turret)
	if pay(reloadPrice(turret)) then
		turret.ammo = capacity(turret)
		play('repair', turret.x, turret.y)
		say(string.format(tr('ds_turret_reloaded', '%s reloaded'), turrets.name(turret.kind)))
	end
end

local function repairWall(segment)
	if pay(config.turrets.base.wallRepairPrice) then
		base.repairWall(state.base, segment)
		play('repair', segment.x, segment.y)
		burst(segment.x, segment.y, 6, 30, 0.3, 148, 224, 214)
		say(tr('ds_base_wall_repaired', 'Barrier repaired'))
	end
end

local function repairEmitter()
	if pay(config.emitter.repairPrice) then
		local e = state.base.emitter
		base.repairEmitter(state.base)
		play('repair', e.x, e.y)
		burst(e.x, e.y, 8, 40, 0.3, 148, 224, 214)
		say(string.format(tr('ds_emitter_repaired', 'Transmitter repaired: %d%%'), math.floor(100 * e.hp / e.max)))
	end
end

--- Impulsion de l'émetteur : tous les infectés proches, boss exceptés, titubent.
local function pulse()
	local e, p = state.base.emitter, config.supplies.pulse
	local anim = require('scripts/zombie_anim')
	for _, z in ipairs(state.owner.zombies or {}) do
		local x, y = position(z.actor)
		if x and alive(z.actor) and not z.actor.__dsBoss and distance(x, y, e.x, e.y) <= p.radius then
			local ok, err = pcall(anim.stun, z.actor, p.stun, x, y)
			if not ok then fail('impulsion', err) break end
		end
	end
	state.pulsed = true
	state.rings[#state.rings + 1] = { x = e.x, y = e.y, radius = p.radius, time = 0.3 }
	pcall(audio_director.play, 'ds_emitter_pulse', e.x, e.y)
	say(tr('ds_emitter_pulsed', 'Pulse: the infected stagger'))
end

local function pulseReady(px, py)
	local e = state.base and state.base.emitter
	return e and not state.pulsed and e.hp > 0 and distance(px, py, e.x, e.y) <= config.emitter.repairReach
end

--- Ce que fait U sur l'avant-poste, choix fermé : 'emitter', 'pulse', 'wall', 'station' ou nil.
local function structureAction(px, py)
	local b = state.base
	if not b then return nil end
	local emitter = base.emitterNear(b, px, py)
	if emitter then return 'emitter', emitter end
	if pulseReady(px, py) then return 'pulse', b.emitter end
	local wall = base.damagedWall(b, px, py)
	if wall then return 'wall', wall end
	local station = base.stationAt(b, px, py)
	if station then return 'station', station end
	return nil
end

--- Ce que fait U sur une tourelle : 'upgrade', 'repair', 'reload', 'max' ou 'nokit'. Des coups et des
--- PV manquent : le plus entamé d'abord, sauf s'il est trop cher et l'autre non.
-- @return l'action, son prix en ferraille s'il y en a un
local function turretAction(turret)
	local full = turret.level >= cfg().maxLevel
	if not full and state.stock[turret.kind] > 0 then return 'upgrade' end
	local health = turret.hp / turrets.stats(turret.kind, turret.level).hp
	local repair, reload = health < 1 and rule('repairPrice', state.base) or nil, reloadPrice(turret)
	if repair and reload then
		local left, all = rounds(turret)
		local reloadFirst = left / all <= health
		if state.scrap < (reloadFirst and reload or repair) and state.scrap >= math.min(reload, repair) then
			reloadFirst = reload <= repair
		end
		if reloadFirst then repair = nil else reload = nil end
	end
	if repair then return 'repair', repair end
	if reload then return 'reload', reload end
	return full and 'max' or 'nokit'
end

-- ---------------------------------------------------------------------------
-- Le choix ouvert (state.menu = { kind = 'turret' | 'bench' | 'place' })
-- ---------------------------------------------------------------------------

--- Ce qu'il y a à côté : 'turret' (et la tourelle), 'bench', sinon 'place'.
local function context(px, py)
	local near = nearTurret(px, py)
	if near then return 'turret', near end
	if atBench(px, py) then return 'bench' end
	return 'place'
end

--- Le choix ouvert, refermé ici dès qu'il n'a plus lieu d'être.
local function openMenu(px, py)
	local menu = state.menu
	if not menu then return nil end
	local keep = px ~= nil and ready()
	if keep and menu.kind == 'turret' then
		keep = not menu.turret.destroyed and distance(px, py, menu.turret.x, menu.turret.y) <= cfg().reach
	elseif keep and menu.kind == 'bench' then
		keep = atBench(px, py)
	elseif keep then
		keep = context(px, py) == 'place' and distance(px, py, menu.x, menu.y) <= turrets.CLOSE_DISTANCE
	end
	if not keep then state.menu = nil end
	return state.menu
end

local function open(px, py)
	local kind, turret = context(px, py)
	state.menu = { kind = kind, turret = turret, x = px, y = py }
end

local function nextChoice(menu)
	if menu.kind == 'bench' and state.base then
		state.shop = state.shop % #turrets.SHOP + 1
		local item = offered()
		for i, kind in ipairs(turrets.KINDS) do
			if kind == item then state.selected = i end
		end
	else
		state.selected = state.selected % #turrets.KINDS + 1
		if state.shop <= #turrets.KINDS then state.shop = state.selected end
	end
end

local function structure(action, target, player)
	if action == 'station' then useStation(target, player)
	elseif action == 'wall' then repairWall(target)
	elseif action == 'emitter' then repairEmitter()
	elseif action == 'pulse' then pulse()
	end
end

local function press(key)
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py = position(player)
	if not px then return false end
	local menu = openMenu(px, py)
	if key == turrets.KEYS.close then
		if not menu then return false end
		state.menu = nil
	elseif key == turrets.KEYS.place then
		if not menu then open(px, py)
		elseif menu.kind == 'turret' then turn(player, menu.turret)
		elseif menu.kind == 'bench' then state.menu = nil
		elseif deploy(player, px, py) then state.menu = nil
		end
	elseif key == turrets.KEYS.category then
		if not menu or menu.kind == 'turret' or state.gift then return false end
		nextChoice(menu)
	elseif key == turrets.KEYS.buy then
		if menu and menu.kind == 'bench' then
			buy()
		elseif menu and menu.kind == 'turret' then
			local action = turretAction(menu.turret)
			if action == 'repair' then repairTurret(menu.turret)
			elseif action == 'reload' then reloadTurret(menu.turret)
			else upgrade(menu.turret)
			end
		else
			local action, target = structureAction(px, py)
			if action then structure(action, target, player)
			elseif not menu and context(px, py) ~= 'place' then open(px, py)
			else return false
			end
		end
	else
		return false
	end
	return true
end

--- La touche pressée, ramenée à celle d'origine : Options > Commandes peut l'avoir changée.
local function logical(pressed)
	if pressed == turrets.KEYS.close then return pressed end
	for _, id in ipairs({ 'place', 'category', 'buy' }) do
		if mod_keys.matches(id, pressed) then return turrets.KEYS[id] end
	end
end

--- Touche du joueur. Rien pendant une fenêtre, un dialogue, une pause ou une cinématique.
function turrets.keyPress(pressed)
	if not state then return false end
	local key = logical(pressed)
	if not key then return false end
	local ok, used = pcall(function()
		if not ready() then return false end
		return press(key)
	end)
	if not ok then fail('touche', used) end
	return ok and used == true
end

--- La liste d'interaction du jeu (croix et A la parcourent) est ouverte.
local function comboOpen()
	local ok, box = pcall(function() return interactionController:getComboBox() end)
	return ok and box and true or false
end

--- Le jeu a un objet à portée : croix haut lui sert à en changer.
local function gameTarget()
	local ok, object = pcall(function() return objectSelector:getCurrentInteractableObject() end)
	return ok and object and true or false
end

--- Manette. Un bouton n'est pris au jeu que s'il a un effet ici.
function turrets.padPress(button)
	local key = turrets.PAD[button]
	if not state or not key then return false end
	local ok, used = pcall(function()
		if not ready() or comboOpen() then return false end
		-- A sur le cadavre d'un boss : la fouille (le jeu), pas la réparation d'à côté
		local loot = package.loaded['scripts/boss_loot']
		if key == turrets.KEYS.buy and not state.menu and loot
			and loot.near(state.owner, getPlayerActor and getPlayerActor() or nil) then return false end
		local px, py = position(getPlayerActor and getPlayerActor() or nil)
		if not px then return false end
		if not openMenu(px, py) then
			if key == turrets.KEYS.place then
				if context(px, py) == 'place' and gameTarget() then return false end
			elseif key ~= turrets.KEYS.buy or not structureAction(px, py) then
				return false
			end
		end
		return press(key)
	end)
	if not ok then fail('manette', used) end
	return ok and used == true
end

-- ---------------------------------------------------------------------------
-- Établi
-- ---------------------------------------------------------------------------

--- Une case libre entourée de cases libres, à quelques pas du départ. Aucune coordonnée de
-- la carte n'est écrite ici : elle peut être refaite.
function turrets.benchSpot(px, py, points, walkable)
	local c = cfg()
	local best, bestScore = nil, math.huge
	for _, p in ipairs(points or {}) do
		local d = distance(px, py, p.x, p.y)
		local score = math.abs(d - c.benchDistance)
		if d >= c.benchMin and d <= c.benchMax and score < bestScore then
			local open = true
			for dx = -32, 32, 32 do
				for dy = -32, 32, 32 do
					if not walkable(p.x + dx, p.y + dy) then open = false end
				end
			end
			if open then best, bestScore = p, score end
		end
	end
	return best and { x = best.x, y = best.y } or nil
end

--- Le départ de la carte s'il est resté parmi ses objets (partie reprise), sinon le joueur.
local function startPoint(px, py)
	local ok, x, y = pcall(function()
		for _, object in ipairs(game.worldObject.objects) do
			if object.class == 'player_spawn' then return object:getCenter() end
		end
	end)
	if ok and tonumber(x) and tonumber(y) then return x, y end
	return px, py
end

--- L'ancienne QUARANTAINE a été faite autour de son départ, qui est son centre : rien à chercher
-- (court-circuit clé sur config.mapID seul ; quarantine_usine passe par base_site.choose).
local function fitter()
	if state.owner.currentMapID == config.mapID then return nil, global_mode.isWalkable end
	local walkable = base_site.cache(global_mode.isWalkable)
	return function(x, y) return base_site.fit(x, y, walkable) end, walkable
end

--- Au centre de la zone que le joueur parcourt à pied (portes à clé exclues).
local function centre(px, py, walkable)
	if state.owner.currentMapID == config.mapID then return nil end
	local ok, x, y, fit = pcall(function()
		local doors = campaign.barriers(game.worldObject.mapObjectDataBySMI or {})
		local points = global_mode.reachablePoints(px, py, function(x, y)
			return campaign.blocks(doors, x, y)
		end)
		local stations = {}
		for _, s in ipairs(base.STATIONS) do stations[#stations + 1] = { s[2], s[3] } end
		return base_site.choose(points, walkable, stations, base.PADS)
	end)
	if not ok then dlog('base au centre : ' .. tostring(x)) return nil end
	return x, y, fit
end

--- « au nord-est, à 40 m » : la base n'est pas là où la partie commence.
local function whereBase(px, py)
	local b = state.base
	local dx, dy = b.x - px, b.y - py
	local distance = math.sqrt(dx * dx + dy * dy)
	if distance < 400 then return nil end
	local names = { 'east', 'south-east', 'south', 'south-west', 'west', 'north-west', 'north', 'north-east' }
	local name = names[math.floor((math.atan2(dy, dx) / (math.pi / 4)) + 0.5) % 8 + 1]
	return string.format(tr('ds_base_far', 'Outpost %s of you, %d m away (map: M)'),
		tr('ds_base_dir_' .. name, name), math.floor(distance / 32 + 0.5))
end

local function placeBench(px, py)
	if state.owner.scavenge then
		local fitAt, walkable = fitter()
		local restored = base_save.applyTurrets(state.owner, state, walkable, fitAt)
		if restored then
			local station = base.station(state.base, 'bench')
			state.bench = { x = station.x, y = station.y }
			return true
		end
		local x, y = startPoint(px, py)
		local cx, cy, fit = centre(px, py, walkable)
		if cx then x, y = cx, cy elseif fitAt then fit = fitAt(x, y) end
		state.base = base.new(x, y, walkable, fit)
		state.scrap = config.supplies.startScrap
		for _, kind in ipairs(turrets.KINDS) do state.stock[kind] = config.supplies.startKits[kind] or 0 end
		local station = base.station(state.base, 'bench')
		state.bench = { x = station.x, y = station.y }
		dlog('base @ ' .. math.floor(x) .. ',' .. math.floor(y) .. ', ' .. #state.base.segments .. ' barrieres')
		return
	end
	local points = global_mode.reachablePoints(px, py) or {}
	state.bench = turrets.benchSpot(px, py, points, global_mode.isWalkable)
		or { x = px, y = py }
	dlog('etabli @ ' .. math.floor(state.bench.x) .. ',' .. math.floor(state.bench.y))
end

-- ---------------------------------------------------------------------------
-- Tirs
-- ---------------------------------------------------------------------------


local function awake(owner, z) return alive(z.actor) and not owner:isDormantZombie(z) end

local function hurt(z, amount, player)
	z.turretHurt = state.time
	local npc = z.actor
	if type(npc.takeDamage) ~= 'function' then return end
	local kind = actor and actor.DAMAGE_TYPE and actor.DAMAGE_TYPE.BULLET
	npc.__dsTurretShot = true -- tué par une tourelle (scripts/night_report.lua)
	local ok, err = pcall(npc.takeDamage, npc, math.floor(amount + 0.5), kind, player, nil)
	npc.__dsTurretShot = nil
	-- Pour le bilan de nuit, quand la mort est comptée après coup.
	for _, fallen in ipairs({ 'isDead', 'isUnconscious' }) do
		local asked, yes = pcall(function() return npc[fallen](npc) end)
		if asked and yes then npc.__dsKilledByTurret = true end
	end
	if not ok then fail('degats', err) end
end


--- La cible la plus proche dans l'arc, visible de la tourelle. Un infecté repéré est
-- atteint d'un peu plus loin.
local function findTarget(turret, owner)
	local s = turrets.stats(turret.kind, turret.level)
	local best, bestDistance, bx, by = nil, math.huge, nil, nil
	for _, z in ipairs(owner.zombies or {}) do
		if awake(owner, z) and not z.actor.__dsBursting then -- il va éclater (scripts/exploder.lua)
			local x, y = position(z.actor)
			if x then
				local d = distance(turret.x, turret.y, x, y)
				local range = state.marked[z.actor] and s.range * cfg().markedRange or s.range
				if d < bestDistance and turrets.inArc(turret, x, y, range)
					and horde_ai.glueClearLine(z.actor, turret.x, turret.y, x, y, z.actor) ~= false then
					best, bestDistance, bx, by = z, d, x, y
				end
			end
		end
	end
	return best, bx, by
end

local function fire(turret, owner, player)
	if empty(turret) then
		turret.head = turret.angle
		return
	end
	local s = turrets.stats(turret.kind, turret.level)
	local z, x, y = findTarget(turret, owner)
	if not z then
		turret.head = turret.angle
		return
	end
	turret.cooldown = s.interval
	turret.ammo = rounds(turret) - 1
	if turret.ammo == 0 then
		say(string.format(tr('ds_turret_dry', '%s: out of ammo'), turrets.name(turret.kind)))
	end
	turret.head = angleTo(turret.x, turret.y, x, y)
	play(turret.kind, turret.x, turret.y)
	if turret.kind == 'blast' then
		state.rings[#state.rings + 1] = { x = x, y = y, radius = s.radius, time = 0.3 }
		state.tracers[#state.tracers + 1] = { turret.x, turret.y, x, y, time = 0.12 }
		play('impact', x, y)
		burst(x, y, 12, 120, 0.3, 214, 130, 60)
		-- La liste peut perdre des morts pendant qu'on frappe.
		local hits = {}
		for _, other in ipairs(owner.zombies) do
			local ox, oy = position(other.actor)
			if ox and alive(other.actor) and distance(x, y, ox, oy) <= s.radius then hits[#hits + 1] = other end
		end
		for _, other in ipairs(hits) do hurt(other, s.damage, player) end
	else
		state.tracers[#state.tracers + 1] = { turret.x, turret.y, x, y, time = 0.06 }
		burst(x, y, 3, 45, 0.15, 190, 60, 45)
		hurt(z, s.damage, player)
	end
end

local function scan(turret, owner)
	for _, z in ipairs(owner.zombies or {}) do
		if alive(z.actor) then
			local x, y = position(z.actor)
			if x and turrets.inArc(turret, x, y) then state.marked[z.actor] = true end
		end
	end
end

local function updateTurrets(dt, owner, player)
	state.marked = {}
	for _, turret in ipairs(state.list) do
		if turret.kind == 'scan' then scan(turret, owner) end
	end
	for _, turret in ipairs(state.list) do
		if turret.kind ~= 'scan' then
			turret.cooldown = math.max(0, turret.cooldown - dt)
			if turret.cooldown <= 0 then fire(turret, owner, player) end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Les infectés contre les tourelles
-- ---------------------------------------------------------------------------

local function release(z)
	z.turretTarget, z.turretHitAt = nil, nil
end

local function destroy(turret)
	for i, other in ipairs(state.list) do
		if other == turret then
			table.remove(state.list, i)
			break
		end
	end
	turret.destroyed = true
	burst(turret.x, turret.y, 14, 90, 0.5, 184, 200, 198)
	state.rings[#state.rings + 1] = { x = turret.x, y = turret.y, radius = 26, time = 0.3 }
	play('broken', turret.x, turret.y)
	state.wrecks[#state.wrecks + 1] = { x = turret.x, y = turret.y, time = cfg().wreckTime }
	say(string.format(tr('ds_turret_destroyed', '%s destroyed'), turrets.name(turret.kind)))
	dlog('detruite : ' .. turret.kind)
end

function turrets.damage(turret, amount)
	if not state or turret.destroyed then return end
	turret.hp = turret.hp - amount
	struck(turret, turret.x, turret.y)
	if turret.hp <= 0 then destroy(turret) end
end

local function damageOf(z)
	if z.actor and z.actor.__dsBoss then return config.emitter.bossDamage end
	return cfg().zombie.damage[z.category] or cfg().zombie.defaultDamage
end

--- Un tronçon debout entre ces deux points (coup, morsure ou bond interdit). Sans base : faux.
function turrets.walled(x1, y1, x2, y2)
	local b = state and state.base
	return b ~= nil and base.walled(b, x1, y1, x2, y2)
end

--- Le joueur le blesse : sa santé baisse sans qu'une tourelle y soit pour quelque chose.
local function provoked(z)
	local health = tonumber(z.actor.health)
	if not health then return false end
	if z.lastHealth and health < z.lastHealth and state.time - (z.turretHurt or -10) > 0.6 then
		z.provokedUntil = state.time + config.emitter.provokeTime
	end
	z.lastHealth = health
	return state.time < (z.provokedUntil or 0)
end

--- La cible d'un infecté autour de l'avant-poste.
local function baseTarget(z, x, y, px, py)
	local b, c = state.base, config.emitter
	local e = b.emitter
	local assault = e.hp > 0 and not z.ambient
	local chase = not assault
	if assault then
		local d = distance(x, y, px, py)
		local hurtBy = provoked(z) -- relevé à chaque fois : la santé sert de repère
		chase = (hurtBy and d <= c.provokeRange) or (d <= c.playerNear and not base.walled(b, x, y, px, py))
	end
	local goalX, goalY = e.x, e.y
	if chase then goalX, goalY = px, py end
	local blocked = base.route(b, x, y, goalX, goalY)
	if blocked then return blocked end
	if chase then return nil end
	for _, turret in ipairs(state.list) do
		if distance(x, y, turret.x, turret.y) <= c.turretNear and not base.walled(b, x, y, turret.x, turret.y) then
			return turret
		end
	end
	local d = math.max(1, distance(x, y, e.x, e.y))
	local stand = c.size / 2 + 14
	return { x = e.x + (x - e.x) / d * stand, y = e.y + (y - e.y) / d * stand,
		faceX = e.x, faceY = e.y, emitter = e }
end

local function think(owner, player, px, py)
	for _, z in ipairs(owner.zombies or {}) do
		local npc = z.actor
		local damage = damageOf(z)
		local target = nil
		if damage > 0 and awake(owner, z) and not owner:isZombieBusy(z) then
			local x, y = position(npc)
			if x and state.base then
				target = baseTarget(z, x, y, px, py)
			elseif x and #state.list > 0 then
				target = turrets.chooseTarget(state.list, x, y, px, py, function(tx, ty)
					local body = (tx == px and ty == py) and player or npc
					return horde_ai.glueClearLine(npc, x, y, tx, ty, body) ~= false
				end)
			end
		end
		if target then
			z.turretTarget = target
		else
			release(z)
		end
	end
end

--- L'émetteur est attaqué : une alerte de temps en temps.
local function alarm()
	if state.time < (state.alarmAt or 0) then return end
	state.alarmAt = state.time + config.emitter.alarmEvery
	say(tr('ds_emitter_attacked', 'The transmitter is under attack!'))
	pcall(audio_director.play, 'ds_emitter_alarm')
end

local function emitterFalls(owner)
	local e = state.base.emitter
	burst(e.x, e.y, 24, 130, 0.7, 255, 150, 70)
	state.rings[#state.rings + 1] = { x = e.x, y = e.y, radius = 60, time = 0.3 }
	play('impact', e.x, e.y)
	say(tr('ds_emitter_destroyed', 'The transmitter is destroyed'), 5)
	dlog('emetteur detruit')
	if config.emitter.loseOnDestroy and owner.onEmitterLost then
		local ok, err = pcall(owner.onEmitterLost, owner)
		if not ok then fail('fin', err) end
	end
end

--- Un coup arrive au bout de son élan. @return vrai s'il a touché quelque chose de la base
local function hit(owner, z, target, x, y)
	local amount = damageOf(z) * (state.base and (target.wall or target.emitter) and config.supplies.structureDamage
		or state.base and config.supplies.turretDamage or 1)
	if target.wall then
		if base.nearest(target.wall, x, y) > config.emitter.wallReach then return end
		struck(target.wall, target.faceX, target.faceY)
		if base.damageWall(target.wall, amount) then
			burst(target.faceX, target.faceY, 14, 80, 0.5, 167, 134, 102)
			play('broken', target.faceX, target.faceY)
			say(tr('ds_base_breached', 'A barrier gave way'))
		end
	elseif target.emitter then
		local e = target.emitter
		if distance(x, y, e.x, e.y) > config.emitter.reach then return end
		struck(e, e.x, e.y)
		alarm()
		if base.damageEmitter(state.base, amount) then emitterFalls(owner) end
	elseif distance(x, y, target.x, target.y) <= cfg().zombie.reach then
		turrets.damage(target, amount)
	else
		return
	end
	-- Une base qu'on attaque n'est pas une vague à l'arrêt (relance du directeur).
	if owner.director and owner.director.noteActivity then pcall(owner.director.noteActivity, owner.director) end
end

local function inReach(target, x, y)
	if target.wall then return base.nearest(target.wall, x, y) <= config.emitter.wallReach end
	if target.emitter then return distance(x, y, target.emitter.x, target.emitter.y) <= config.emitter.reach end
	return distance(x, y, target.x, target.y) <= cfg().zombie.reach
end

local function attack(owner)
	local c = cfg().zombie
	for _, z in ipairs(owner.zombies or {}) do
		local target, npc = z.turretTarget, z.actor
		if target and (target.destroyed or target.wall and target.wall.hp <= 0
			or target.emitter and target.emitter.hp <= 0) then
			release(z)
		elseif target and not target.waypoint and alive(npc) and not owner:isZombieBusy(z)
			and not horde_ai.isPhysicalState(horde_ai.stateID(npc)) then
			local x, y = position(npc)
			if z.turretHitAt then
				if state.time >= z.turretHitAt then
					z.turretHitAt = nil
					if x then hit(owner, z, target, x, y) end
					if not state then return end
				end
			elseif x and state.time >= (z.turretNext or 0) and inReach(target, x, y) then
				call(npc, 'setTargetViewAngleOverride', angleTo(x, y, target.faceX or target.x, target.faceY or target.y))
				call(npc, 'forceViewAngle')
				if call(npc, 'canPerformMelee') and call(npc, 'canMelee') and call(npc, 'performMelee', 'immediate') ~= false then
					z.turretNext = state.time + c.strikeInterval
					z.turretHitAt = state.time + math.max(0, math.min(0.6, tonumber(npc.meleeDamageDelay) or 0.15))
				end
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Les corps de l'avant-poste
-- ---------------------------------------------------------------------------

local rects = {}

local function solid(owner, player, px, py)
	local b = state.base
	if not b or state.barriersFailed then return end
	local ok, err = pcall(function()
		base.updateDoors(b, px, py)
		local world = game and game.worldObject and game.worldObject.getPhysics
			and game.worldObject:getPhysics()
		if not world then return end
		barriers.sync(world, base.rects(b, rects), function()
			local around = { { x = px, y = py, r = 16, player = true } }
			for _, z in ipairs(owner.zombies or {}) do
				local x, y = position(z.actor)
				if x and alive(z.actor) then around[#around + 1] = { x = x, y = y, r = 12 } end
			end
			return around
		end)
	end)
	if not ok then
		state.barriersFailed = true
		pcall(barriers.clear)
		fail('barricades', err)
	end
end

-- ---------------------------------------------------------------------------
-- Argent
-- ---------------------------------------------------------------------------

function turrets.onKill(owner, z)
	if not state or state.owner ~= owner or not z or z.selfDestruct then return end
	local gain = rule('killScrap', state.base)
	state.scrap = state.scrap + (gain[z.category] or gain.normal)
	release(z)
end

function turrets.onEvent(owner, ev)
	if not state or state.owner ~= owner or ev.type ~= 'wave_end' or ev.timeout then return end
	state.kits, state.pulsed = 0, false
	local gain = rule('waveScrap', state.base)
	state.scrap = state.scrap + gain
	if state.base then base.restock(state.base) end
	say(string.format(tr('ds_turret_wave_scrap', 'Wave cleared: +%d scrap'), gain))
end

-- ---------------------------------------------------------------------------
-- Dessin : monde
-- ---------------------------------------------------------------------------

local function image(name)
	local quad = quadLoader and quadLoader.allQuads and quadLoader.allQuads[name]
	if quad and quad.texture and quad.quad then return quad end
	return nil
end

local function sprite(g, name, x, y, degrees, ox, oy, shadow, r, gr, b)
	local quad = image(name)
	local angle = math.rad(degrees)
	if quad then
		if shadow then
			g.setColor(0, 0, 0, turrets.SHADOW.alpha)
			g.draw(quad.texture, quad.quad, x + turrets.SHADOW.dx, y + turrets.SHADOW.dy, angle, 1, 1, ox, oy)
		end
		g.setColor(255, 255, 255, 255)
		g.draw(quad.texture, quad.quad, x, y, angle, 1, 1, ox, oy)
	else -- planche absente : un carré, jamais rien d'invisible
		g.setColor(r or 130, gr or 137, b or 95, 255)
		g.rectangle('fill', x - 8, y - 8, 16, 16)
	end
end

local function drawArc(g, turret)
	local s = turrets.stats(turret.kind, turret.level)
	local reach = math.min(s.range, 90)
	g.setColor(216, 212, 201, 45)
	for _, side in ipairs({ -1, 1 }) do
		local a = math.rad(turret.angle + side * s.arc / 2)
		g.line(turret.x, turret.y, turret.x + math.cos(a) * reach, turret.y + math.sin(a) * reach)
	end
end

local function shakeOf(turret)
	return (turret.shake or 0) > 0 and math.sin(turret.shake * 90) * 2 or 0
end

--- Les objets posés : sous les personnages, éclairés par le jeu.
local function drawLit(g)
	local function paint(name, x, y, degrees, ox, oy) sprite(g, name, x, y, degrees, ox, oy, true) end
	if state.base then base.draw(g, state.base, paint, turrets.occupied) end
	if state.bench then
		sprite(g, 'ds_turret_bench', state.bench.x, state.bench.y, 0, 28, 18, true, 167, 134, 102)
	end
	for _, wreck in ipairs(state.wrecks) do sprite(g, 'ds_turret_wreck', wreck.x, wreck.y, 0, 24, 24) end
	for _, turret in ipairs(state.list) do
		local x = turret.x + shakeOf(turret)
		local look = turret.kind .. '_' .. math.min(3, turret.level) -- un dessin par niveau
		sprite(g, 'ds_turret_base_' .. look, x, turret.y, 0, 24, 24, true)
		sprite(g, 'ds_turret_head_' .. look, x, turret.y, turret.head, 24, 24, true)
	end
end

--- Jauges, niveaux et tirs : lisibles quel que soit l'éclairage, coupés par le noir du mod.
--- Un mur de la carte entre ces points ? Les tourelles tirent par-dessus les barricades.
local function openLine(x1, y1, x2, y2)
	local ok, clear = pcall(function()
		local player = getPlayerActor()
		local height = player.getVirtualHeight and player:getVirtualHeight() or 0
		return player:runGenericRaycastNoObject(x1, y1, x2, y2, height, 0, world.BITMASK_WORLD, player).fixture == nil
	end)
	return not ok or clear
end

--- L'aperçu fantôme, tant que le choix de pose est ouvert. Sinon nil.
local function ghost()
	if not state.menu or state.menu.kind ~= 'place' then return nil end
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py = position(player)
	if not px then return nil end
	local x, y, _, crowded = placement(player, px, py)
	local kind = selected()
	local stats = turrets.stats(kind, 1)
	local angle = aimOf(player)
	local spot = { kind = kind, x = x, y = y, angle = angle, range = stats.range,
		iconY = y < py - 8 and y - 34 or y + 34, -- jamais sur Sean
		radius = kind == 'blast' and stats.radius or nil,
		blocked = crowded or state.stock[kind] <= 0 or #state.list >= maxTurrets() }
	spot.points = turret_preview.zone(kind, x, y, angle, stats.range, stats.arc, openLine, state.time)
	return spot
end

--- Au sol, sous les personnages : l'arc de tir des tourelles proches et le souffle.
local function drawGroundMarks(g)
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py = position(player)
	for _, turret in ipairs(state.list) do
		if px and distance(px, py, turret.x, turret.y) <= cfg().reach * 2 then drawArc(g, turret) end
	end
	for _, ring in ipairs(state.rings) do
		g.setColor(214, 130, 60, 90)
		g.circle('fill', ring.x, ring.y, ring.radius * (1 - ring.time))
		g.setColor(255, 214, 120, 220)
		g.circle('line', ring.x, ring.y, ring.radius)
	end
end

local function drawUnder(g)
	if state.ghost then turret_preview.drawZone(g, state.ghost, hud_overlay.COLORS.accent) end
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py = position(player)
	if state.base then base.drawBars(g, state.base) end
	local accent = hud_overlay.COLORS.accent
	for _, turret in ipairs(state.list) do
		local near = px and distance(px, py, turret.x, turret.y) <= cfg().reach * 2
		local max = turrets.stats(turret.kind, turret.level).hp
		if near or turret.hp < max then
			local ratio = math.max(0, turret.hp / max)
			local c = ratio > 0.35 and accent or hud_overlay.COLORS.danger
			g.setColor(8, 8, 10, 200)
			g.rectangle('fill', turret.x - 11, turret.y - 20, 22, 3)
			g.setColor(c[1], c[2], c[3], 230)
			g.rectangle('fill', turret.x - 10, turret.y - 19, 20 * ratio, 1)
		end
		if near then
			g.setColor(accent[1], accent[2], accent[3], 220)
			for level = 1, turret.level do
				g.rectangle('fill', turret.x - 7 + (level - 1) * 5, turret.y + 17, 3, 2)
			end
		end
	end
	world_layer.emissive(g, function(pen) -- les tirs et leur éclair éclairent d'eux-mêmes
		for _, tracer in ipairs(state.tracers) do
			pen.line(tracer[1], tracer[2], tracer[3], tracer[4])
		end
	end)
	for _, tracer in ipairs(state.tracers) do
		g.setColor(255, 214, 120, 230)
		g.line(tracer[1], tracer[2], tracer[3], tracer[4])
		-- Éclair à la bouche du canon.
		local a = math.atan2(tracer[4] - tracer[2], tracer[3] - tracer[1])
		g.circle('fill', tracer[1] + math.cos(a) * 22, tracer[2] + math.sin(a) * 22, 4)
	end
	for _, p in ipairs(state.sparks) do
		g.setColor(p.color[1], p.color[2], p.color[3], 255)
		g.rectangle('fill', p.x - 1, p.y - 1, 2, 2)
	end
end

local function drawOver(g)
	-- le voyant de l'émetteur passe sur tout : pas quand le joueur est dessous
	local e = state.base and state.base.emitter
	if e and not world_layer.near(e.x, e.y, 40) then base.drawSignal(g, state.base, state.time) end
	local spot = state.ghost
	if spot then
		local quad = image('ds_turret_base_' .. spot.kind .. '_1')
		local head = image('ds_turret_head_' .. spot.kind .. '_1')
		g.setColor(spot.blocked and 255 or 190, spot.blocked and 110 or 255, spot.blocked and 90 or 190, 150)
		if quad then g.draw(quad.texture, quad.quad, spot.x, spot.y, 0, 1, 1, 24, 24) end
		if head then g.draw(head.texture, head.quad, spot.x, spot.y, math.rad(spot.angle), 1, 1, 24, 24) end
		turret_preview.drawIcons(g, spot.x, spot.iconY, spot.kind, hud_overlay.COLORS.accent)
	end
	for _, turret in ipairs(state.list) do
		local blink = turret.kind == 'scan' and (state.time % 1 < 0.5 and 255 or 90) or 200
		if empty(turret) then g.setColor(225, 70, 55, 255) else g.setColor(148, 224, 214, blink) end
		g.rectangle('fill', turret.x - 1, turret.y - 1, 2, 2)
	end
	-- Repérage : un losange rouge autour de chaque infecté dans l'arc d'un détecteur.
	g.setColor(225, 70, 55, 230)
	for npc in pairs(state.marked) do
		local x, y = position(npc)
		if x and alive(npc) then g.polygon('line', x, y - 15, x + 15, y, x, y + 15, x - 15, y) end
	end
end

local function cutscenePlaying()
	local ok, playing = pcall(function() return cutscene.state:getCutscene() end)
	return ok and playing
end

--- Une couche de rendu : 'lit' (objets), false (jauges, tirs) ou true (voyants).
-- Une erreur coupe le dessin, pas les tourelles. Shader, mélange et couleur sont rendus au jeu.
function turrets.draw(pass)
	if not state or state.drawFailed or cutscenePlaying() then return end
	local g = love.graphics
	local shader = g.getShader and g.getShader()
	local mode, alphaMode
	if g.getBlendMode then mode, alphaMode = g.getBlendMode() end
	local ok, err = pcall(function()
		g.setShader()
		g.setBlendMode('alpha', 'alphamultiply')
		if pass == 'ground' then
			drawGroundMarks(g)
		elseif pass == 'lit' then
			drawLit(g)
		elseif pass then
			world_layer.overlay(g, function() drawOver(g) end) -- sur le noir : aux couleurs des lunettes
		else drawUnder(g) end
	end)
	pcall(g.setColor, 255, 255, 255, 255)
	if mode then pcall(g.setBlendMode, mode, alphaMode) end
	if shader then pcall(g.setShader, shader) end
	if not ok then
		state.drawFailed = true
		fail('dessin', err)
	end
end

-- ---------------------------------------------------------------------------
-- Dessin : écran
-- ---------------------------------------------------------------------------


--- Les lignes du HUD (scripts/hud_overlay.lua) : la ferraille et l'émetteur. Les kits ne sont
--- dits que dans le choix ouvert.
function turrets.panelLines()
	if not state or state.gift then return {} end
	local lines = {
		{ text = string.format(tr('ds_turret_scrap', 'SCRAP %d'), state.scrap), color = 'accent', gap = true },
	}
	local e = state.base and state.base.emitter
	if e then
		lines[#lines + 1] = { text = string.format(tr('ds_emitter_line', 'TRANSMITTER %d%%'), math.ceil(100 * e.hp / e.max)),
			color = e.hp / e.max <= config.emitter.damaged and 'danger' or 'text' }
	end
	return lines
end

-- Touche affichée et bouton de manette correspondant.
local T = { 'place', 'dpup' }
local Y = { 'category', 'dpright' }
local U = { 'buy', 'a' }
local ESC = { false, 'b', 'Esc' }

local function row(key, text)
	local shown = key and (key[1] and mod_keys.label(key[1]) or key[3]) or false
	return { shown, text, pad = key and key[2] or nil }
end
local function note(text) return row(nil, text) end

local function need(label, price)
	return note(string.format(tr('ds_base_need', '%s: needs %d scrap'), label, price))
end

local function benchAt(px, py)
	local bench = state.bench
	local way = DIRECTIONS[math.floor((angleTo(px, py, bench.x, bench.y) + 22.5) / 45) % 8 + 1]
	return note(string.format(tr('ds_turret_bench_at', 'Workbench: %d m %s'),
		math.floor(distance(px, py, bench.x, bench.y) / turrets.PIXELS_PER_METER + 0.5), tr(way[1], way[2])))
end

--- Ce qui manque et comment l'obtenir, quand il n'y a plus de kit.
local function missingKit(rows, kind, px, py)
	rows[#rows + 1] = note(string.format(tr('ds_turret_none', 'No %s kit left'), turrets.name(kind)))
	if state.gift then return end
	if state.base and (state.kits or 0) >= config.supplies.kitsPerWave then
		rows[#rows + 1] = note(tr('ds_base_one_turret', 'One turret per wave: come back after the next one'))
		return
	end
	local price = kitPrice(kind)
	rows[#rows + 1] = note(string.format(tr('ds_turret_get', 'Buy one at the workbench: %d scrap'), price))
	if state.scrap < price then
		rows[#rows + 1] = note(string.format(tr('ds_turret_earn', 'You have %d: kill infected to earn more'), state.scrap))
	end
	if not atBench(px, py) then rows[#rows + 1] = benchAt(px, py) end
end

local function turretRows(rows, player, turret, px, py)
	rows[#rows + 1] = note(string.format(tr('ds_turret_title', '%s, level %d'), turrets.name(turret.kind), turret.level))
	if angleGap(aimOf(player), turret.angle) > turrets.AIM_GAP then
		rows[#rows + 1] = row(T, tr('ds_turret_do_aim', 'Turn'))
	end
	local left, full = rounds(turret)
	if left then
		rows[#rows + 1] = note(string.format(tr('ds_turret_ammo', 'Ammo %d/%d'), left, full))
	end
	local action, price = turretAction(turret)
	if action == 'upgrade' then
		rows[#rows + 1] = row(U, tr('ds_turret_do_upgrade', 'Upgrade'))
	elseif action == 'repair' then
		rows[#rows + 1] = state.scrap >= price
			and row(U, string.format(tr('ds_turret_do_repair', 'Repair (%d)'), price))
			or need(tr('ds_turret_word_repair', 'Repair'), price)
	elseif action == 'reload' then
		rows[#rows + 1] = state.scrap >= price
			and row(U, string.format(tr('ds_turret_do_reload', 'Reload (%d)'), price))
			or need(tr('ds_turret_word_reload', 'Reload'), price)
	elseif action == 'max' then
		rows[#rows + 1] = note(tr('ds_turret_do_max', 'Max level'))
	end
	if turret.level < cfg().maxLevel and state.stock[turret.kind] <= 0 then
		missingKit(rows, turret.kind, px, py)
	end
end

local function placeRows(rows, player, px, py)
	local kind = selected()
	rows[#rows + 1] = note(string.format('%s  x%d', turrets.name(kind), state.stock[kind]))
	rows[#rows + 1] = note(tr(ROLES[kind][1], ROLES[kind][2]))
	if state.stock[kind] <= 0 then
		missingKit(rows, kind, px, py)
	elseif #state.list >= maxTurrets() then
		rows[#rows + 1] = note(tr('ds_turret_do_limit', 'Turret limit reached'))
	elseif select(4, placement(player, px, py)) then
		rows[#rows + 1] = note(tr('ds_turret_crowded', 'Not enough room here'))
	else
		rows[#rows + 1] = row(T, string.format(tr('ds_turret_do_place', 'Deploy %s'), turrets.name(kind)))
	end
	if not state.gift then rows[#rows + 1] = row(Y, tr('ds_turret_do_type', 'Other type')) end
end

local function benchRows(rows)
	local item = offered()
	local price = priceOf(item)
	if state.base then
		rows[#rows + 1] = note(kitPrice(item) and tr('ds_base_group_turrets', '- TURRETS -')
			or tr('ds_base_group_base', '- REPAIRS AND STORES -'))
	end
	if kitPrice(item) then
		for _, kind in ipairs(turrets.KINDS) do
			rows[#rows + 1] = note(string.format('%s %s  x%d  (%d)', kind == item and '>' or ' ',
				turrets.name(kind), state.stock[kind], kitPrice(kind)))
		end
		rows[#rows + 1] = note(tr(ROLES[item][1], ROLES[item][2]))
	end
	if state.base and kitPrice(item) and (state.kits or 0) >= config.supplies.kitsPerWave then
		rows[#rows + 1] = note(tr('ds_base_one_turret', 'One turret per wave: come back after the next one'))
	elseif not price then
		rows[#rows + 1] = note(string.format(tr('ds_base_help_done', '%s: nothing to buy'), turrets.name(item)))
	elseif state.scrap >= price then
		rows[#rows + 1] = row(U, string.format(tr('ds_base_do_buy', 'Buy %s (%d)'), turrets.name(item), price))
	else
		rows[#rows + 1] = need(turrets.name(item), price)
		rows[#rows + 1] = note(string.format(tr('ds_turret_earn', 'You have %d: kill infected to earn more'), state.scrap))
	end
	rows[#rows + 1] = row(Y, tr('ds_base_do_next', 'Other item'))
end

--- Barrière, poste ou émetteur voisin : une invite directe. @return x, y de l'objet, ou nil
local function structureRows(rows, player, px, py)
	local action, target = structureAction(px, py)
	if not action then return nil end
	if action == 'pulse' then
		rows[#rows + 1] = row(U, tr('ds_emitter_do_pulse', 'Pulse (once per wave)'))
	elseif action == 'wall' or action == 'emitter' then
		local price = action == 'wall' and config.turrets.base.wallRepairPrice or config.emitter.repairPrice
		rows[#rows + 1] = state.scrap >= price
			and row(U, string.format(tr('ds_base_do_repair', 'Repair (%d)'), price))
			or need(tr('ds_turret_word_repair', 'Repair'), price)
		if action == 'wall' then
			local _, x, y = base.damagedWall(state.base, px, py)
			return x, y
		end
	else
		local b, kind = state.base, target.kind
		local price = config.turrets.base.supplyPrice[kind]
		if b.stock[kind] > 0 then
			if base.canTake(kind, player, state.owner) then
				rows[#rows + 1] = row(U, string.format(tr('ds_base_do_take', 'Take %s'), turrets.name(kind)))
			elseif kind == 'med' then
				rows[#rows + 1] = note(tr('ds_base_full_health', 'Health already full'))
			else
				rows[#rows + 1] = note(string.format(tr('ds_base_full', '%s: you already have all you can'),
					turrets.name(kind)))
			end
		elseif state.scrap >= price then
			rows[#rows + 1] = row(U, string.format(tr('ds_base_do_refill', 'Restock %s (%d)'), turrets.name(kind), price))
		else
			rows[#rows + 1] = need(turrets.name(kind), price)
		end
	end
	return target.x, target.y
end

--- Les invites du moment : un seul bloc au plus, jamais sur Sean (au-dessus de lui et de l'objet
--- pour une invite, au-dessous pour le choix ouvert). Une touche n'est affichée que si l'appui
--- aurait un effet.
-- @return liste de { x, y (haut), bottomY, below, above, under, rows = { { touche ou false, texte, pad = } } }
function turrets.prompts()
	if not state or not ready() then return {} end
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py = position(player)
	if not px then return {} end
	local rows, x, y = {}, nil, nil
	local menu = openMenu(px, py)
	if menu then
		if menu.kind == 'turret' then
			x, y = menu.turret.x, menu.turret.y
			turretRows(rows, player, menu.turret, px, py)
		elseif menu.kind == 'bench' then
			x, y = state.bench.x, state.bench.y
			benchRows(rows)
		else
			x, y = placement(player, px, py)
			placeRows(rows, player, px, py)
		end
		rows[#rows + 1] = row(ESC, tr('ds_turret_do_close', 'Close'))
	else
		local kind, turret = context(px, py)
		if kind == 'turret' then
			x, y = turret.x, turret.y
			rows[1] = row(T, empty(turret) and tr('ds_turret_inv_empty', 'Turret: out of ammo')
				or tr('ds_turret_inv_turret', 'Turret'))
		elseif kind == 'bench' then
			x, y = state.bench.x, state.bench.y
			rows[1] = row(T, tr('ds_turret_inv_bench', 'Workbench'))
		elseif state.base then
			local sx, sy, pad, crowded = placement(player, px, py)
			if pad and not crowded then
				x, y = sx, sy
				rows[1] = row(T, tr('ds_turret_inv_pad', 'Place a turret'))
			end
		end
		local sx, sy = structureRows(rows, player, px, py)
		if not x then x, y = sx, sy end
	end
	if #rows == 0 then return {} end
	return { { x = x, y = math.min(y, py), bottomY = math.max(y, py), below = menu ~= nil,
		above = 30, under = 50, rows = rows } }
end

local function attachDrawing()
	if state.attached or state.time < (state.attachRetry or 0) then return end
	state.attachRetry = state.time + 1
	local ok, err = pcall(function()
		local base = tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
		state.objects = { { draw = function() turrets.draw(false) end }, { draw = function() turrets.draw(true) end },
			{ draw = function() turrets.draw('lit') end }, { draw = function() turrets.draw('ground') end } }
		priorityRenderer:add(state.objects[1], base + turrets.UNDER_OFFSET)
		priorityRenderer:add(state.objects[2], base + turrets.OVER_OFFSET)
		priorityRenderer:add(state.objects[3], turrets.LIT_DEPTH)
		priorityRenderer:add(state.objects[4], world_layer.GROUND)
		state.attached = true
	end)
	if not ok then fail('affichage', err) end
end

-- ---------------------------------------------------------------------------
-- Cycle de vie
-- ---------------------------------------------------------------------------

local function start(owner)
	state = newState(owner)
	state.handler = {
		handleKeyPress = function(_, key) return turrets.keyPress(key) end,
		handleMouseClick = function(_, button) return turrets.keyPress(button) end,
		handleKeyRelease = function() return false end,
		onJoyPress = function(_, button) return turrets.padPress(button) end,
	}
	local ok, err = pcall(function() inputService:addHandler(state.handler, turrets.INPUT_DEPTH) end)
	if not ok then fail('touches', err) end
	hud_overlay.setPanel('base', turrets.panelLines)
end

--- Nouvelle partie, changement de carte : tout est rendu. Idempotent.
function turrets.stop()
	local old = state
	state = nil
	invites:clear()
	hud_overlay.setPanel('base', nil)
	barriers.clear()
	if not old then return end
	for _, z in ipairs(old.owner.zombies or {}) do release(z) end
	if old.handler then pcall(function() inputService:removeHandler(old.handler) end) end
	for _, object in ipairs(old.objects or {}) do pcall(function() priorityRenderer:remove(object) end) end
end

local function fade(list, dt)
	for i = #list, 1, -1 do
		list[i].time = list[i].time - dt
		if list[i].time <= 0 then table.remove(list, i) end
	end
end

local function step(owner, dt)
	local player = getPlayerActor and getPlayerActor() or nil
	local px, py = position(player)
	if not px then return end
	if not state.bench and not state.gift then
		local restored = placeBench(px, py)
		say(restored and tr('ds_base_restored', 'Outpost restored')
			or state.base and tr('ds_base_intro', 'Outpost manned: workbench north-west, ammo north-east, grenades south-west, medkits south-east')
			or tr('ds_turret_intro', 'Turret workbench set up nearby. T (D-pad up): choose and deploy a turret'), 5)
		-- Posé après : c'est ce message qu'il faut lire quand la base est loin.
		local far = state.base and whereBase(px, py)
		if far then say(far, 8) end
	end
	state.time = state.time + dt
	attachDrawing()
	fade(state.wrecks, dt)
	fade(state.tracers, dt)
	fade(state.rings, dt)
	fade(state.sparks, dt)
	for _, p in ipairs(state.sparks) do p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt end
	for _, turret in ipairs(state.list) do turret.shake = math.max(0, (turret.shake or 0) - dt) end
	for _, s in ipairs(state.base and state.base.segments or {}) do s.shake = math.max(0, (s.shake or 0) - dt) end
	local e = state.base and state.base.emitter
	if e then
		e.shake = math.max(0, (e.shake or 0) - dt)
		if e.hp > 0 and dt > 0 and state.time >= (state.pulseAt or 0) then
			state.pulseAt = state.time + config.emitter.pulseEvery
			pcall(audio_director.play, 'ds_emitter_pulse', e.x, e.y)
		end
	end
	solid(owner, player, px, py)
	if owner.playerDead or owner.sheltered or dt <= 0 then return end
	updateTurrets(dt, owner, player)
	state.thinkIn = state.thinkIn - dt
	if state.thinkIn <= 0 then
		state.thinkIn = cfg().zombie.think
		think(owner, player, px, py)
	end
	attack(owner)
end

--- Les deux QUARANTAINE (config.isQuarantineMap) ou « Ravitaillement éloigné », avec Zombie ou
-- Vagues (la seule vision nocturne laisse la carte intacte).
function turrets.wanted(owner)
	return cfg().enabled == true and (config.isQuarantineMap(owner.currentMapID) or owner.scavenge ~= nil
			or owner.turretGift ~= nil)
		and owner.modeActive == true and owner.mode ~= 'night'
end

--- À chaque image. Une panne coupe les tourelles jusqu'à la partie suivante.
function turrets.update(owner, dt)
	local ok, err = pcall(function()
		if not turrets.wanted(owner) then return turrets.stop() end
		if owner.turretsFailed == owner.currentWorldObj and owner.turretsFailed ~= nil then return end
		if not state or state.world ~= owner.currentWorldObj then
			turrets.stop()
			start(owner)
		end
		step(owner, dt)
		if state then
			openMenu(position(getPlayerActor and getPlayerActor() or nil))
			state.ghost = ghost()
			local shown, why = pcall(function() invites:show(turrets.prompts()) end)
			if not shown then fail('invites', why) end
		end
	end)
	if not ok then
		fail('mise a jour', err)
		owner.turretsFailed = owner.currentWorldObj
		pcall(turrets.stop)
	end
end

function turrets.getState() return state end

--- Pour la mini-carte : positions { x1, y1, ... } des tourelles posées, dans `out` (réutilisé).
-- @return la base { x, y } (px monde), ou nil
function turrets.mapPoints(out)
	local n = 0
	for _, turret in ipairs(state and state.list or {}) do
		out[n + 1], out[n + 2], n = turret.x, turret.y, n + 2
	end
	for i = #out, n + 1, -1 do out[i] = nil end
	return state and state.base or nil
end

-- ---------------------------------------------------------------------------
-- Pour les autres modules (jour/nuit, directions d'attaque, objectifs, boss...)
-- ---------------------------------------------------------------------------

--- Y a-t-il un émetteur debout à prendre d'assaut ?
function turrets.sieging()
	local b = state and state.base
	return b ~= nil and b.emitter.hp > 0
end

--- Un kit de tourelle trouvé (butin des boss). @return son nom, ou nil hors partie
function turrets.addKit(kind)
	if not state or not state.stock[kind] then return nil end
	state.stock[kind] = state.stock[kind] + 1
	return turrets.name(kind)
end

--- Centre et demi-côté de la base ; nil sans « Ravitaillement éloigné ».
function turrets.basePosition()
	local b = state and state.base
	if b then return b.x, b.y, b.half end
end

--- Une tourelle ou une barrière a été frappée il y a moins de ALERT_TIME secondes.
-- @return vrai, x, y du dernier coup ; ou faux
function turrets.underAttack()
	local alert = state and state.alert
	if alert and state.time - alert.time <= turrets.ALERT_TIME then return true, alert.x, alert.y end
	return false
end

--- Ferraille en réserve, ou nil hors partie.
function turrets.getScrap() return state and state.scrap end

--- Ajoute (ou retire, jamais sous zéro) de la ferraille. @return le nouveau total, ou nil hors partie
function turrets.addScrap(amount)
	if not state or type(amount) ~= 'number' then return nil end
	state.scrap = math.max(0, state.scrap + math.floor(amount))
	return state.scrap
end

return turrets
