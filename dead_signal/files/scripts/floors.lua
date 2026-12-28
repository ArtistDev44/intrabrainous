-- DEAD SIGNAL — les étages du bunker d'ANTIDOTE et leur escalier rond.
--
-- Le moteur n'a pas d'étages superposés : les quatre étages sont posés à des endroits
-- différents de la même carte. Entrer dans une volée fait passer de l'un à l'autre : noir
-- court, pas sur le métal, arrivée sur le palier d'à côté, nom de l'étage. Le monte-charge,
-- après l'antidote, marche de la même façon et ne redescend pas.
-- Le jeu fait de même dans sa planque : écran noir, joueur posé, caméra recalée
-- (cutscenes/actions/screen_fade, snap_actor.lua:8, center_camera_on_player.lua:41).
-- level_change et level_switch chargent une autre carte : ils perdraient le temps de Steve.
--
-- Pas de va-et-vient : on arrive à trois cases de la volée, dans le sens de la marche
-- (on monte par l'ouest, on arrive à l'est). Le passage se fait debout, en portant un corps
-- ou à plat ventre ; dans un autre état (escalade, crochetage, placard), il attend la fin
-- de l'état. Arme, rechargement, lampe, lunettes et ralenti ne sont pas touchés : seule la
-- position change.
--
-- Poursuivants : ceux qui ont vu le joueur prendre l'escalier, tout proches, arrivent 1 à
-- 3 s après lui, quatre au plus, jamais un tank. Les autres cherchent au pied de la volée.
--
-- Sauvegardes : rien n'y est ajouté. Le jeu garde la position du joueur et des infectés ;
-- un poursuivant en route est encore à son étage. En reprenant la partie, tout repart de là.
--
-- API du jeu, prouvée dans _reference/api_dump :
--   game/actor.lua:2280 setPos (corps, image, arbres de tri), player_controller.lua:5369 ;
--   game/actor.lua:732 setStartPos : le poste où un infecté revient une fois calmé ;
--   engine/camera.lua:319 setPosition(x, y, recaler, centrer) ;
--   game/sound_effects.lua:254 sound:playWorld ; footstep_sounds.lua (footstep_metal),
--   sounds/environment.lua (elevator_door_open, elevator_door_close).
-- Données : antidote_data.lua, floors, écrites avec la carte par antidote/etages.py.
local floors = {}

local antidote = require('scripts/antidote')
local config = require('scripts/config')
local horde_ai = require('scripts/horde_ai')
local hud = require('scripts/hud')
local hud_overlay = require('scripts/hud_overlay')
local log = require('scripts/log')

-- Durées en secondes réelles : le ralenti n'allonge pas le noir.
floors.KINDS = {
	escalier = { out = 0.22, hold = 0.12, back = 0.45,
		sounds = { { 0, 'footstep_metal' }, { 0.17, 'footstep_metal' }, { 0.34, 'footstep_metal' },
			{ 0.52, 'footstep_metal' } } },
	monte_charge = { out = 0.45, hold = 1.5, back = 0.8,
		sounds = { { 0, 'elevator_door_close' }, { 1.7, 'elevator_door_open' } } },
}
-- Nom de l'étage et ce qu'on y trouve ; traduits dans localization/floors.lua.
floors.TITLES = {
	ds_etage_0 = { 'GROUND FLOOR', 'Checkpoint' },
	ds_etage_1 = { 'LEVEL -1', 'Living quarters' },
	ds_etage_2 = { 'LEVEL -2', 'Machine rooms' },
	ds_etage_3 = { 'LEVEL -3', 'Laboratory' },
	ds_armurerie = { 'ARMORY', 'Base courtyard' },
	ds_egouts = { 'SEWERS', 'Under the base' },
	ds_surface = { 'PUMP HOUSE', 'Hideout car park: out the south door' },
}
floors.TITLE = 2.8                     -- s : nom de l'étage à l'écran, fondus compris
floors.TITLE_FADE = 0.5
floors.WALKING = { player_main_state = true, player_carrying_body = true, player_prone = true }
floors.FOLLOW = { max = 4, range = 300, sight = 1.5, first = 1, last = 3, speed = 160, clear = 52, patience = 6 }
floors.LAYER_PRIORITY = hud_overlay.LAYER_PRIORITY + 1

local view = nil -- { at, moved, kind, title, sub } ; nil = rien à l'écran
local layer = nil

local function dlog(msg) log.write('[Etages] ' .. tostring(msg)) end

-- La carte dont on lit les étages : ANTIDOTE, ou le bunker de SOURDINE (chapitre 3).
floors.SOURDINE = 'sourdine_3'
-- les cartes SOURDINE a etages et leurs donnees : le metro du chapitre 2, le bunker du 3
floors.ZONES = { sourdine_2 = 'scripts/sourdine_zones_2', sourdine_3 = 'scripts/sourdine_zones_3' }
local current

local function data()
	local name = floors.ZONES[current] or 'scripts/antidote_data'
	local ok, all = pcall(require, name)
	return ok and all.floors or nil
end

--- SOURDINE : apres = 'c3sN' ouvre une fois la scène N passée ; boss = 'c3s5' une fois le
-- Blindé mort (ou la scène passée).
local function sourdineOpen(link)
	local scene = require('scripts/sourdine_campaign').sceneIndex()
	if link.apres then return scene > tonumber(link.apres:match('(%d+)$')) end
	if link.boss then
		return require('scripts/sourdine_bosses').termine(link.boss) or scene > tonumber(link.boss:match('(%d+)$'))
	end
	return true
end

local function inside(r, x, y) return x >= r.x0 and x < r.x1 and y >= r.y0 and y < r.y1 end

--- Étage qui contient ce point, en px. @return indice, ou nil dehors
function floors.of(x, y)
	local all = data()
	for i, level in ipairs(all and all.levels or {}) do
		if inside(level, x, y) then return i end
	end
	return nil
end

local function play(name, x, y)
	local ok, err = pcall(function() sound:playWorld(name, nil, x, y) end)
	if not ok then dlog('son ' .. name .. ' : ' .. tostring(err)) end
end

--- Les poursuivants tout proches : ceux qui l'ont vu disparaître. Tous perdent sa trace
-- au pied de la volée ; sinon ils chercheraient un chemin vers l'autre étage.
local function leaveBehind(owner, state, link, px, py)
	local follow, near = floors.FOLLOW, {}
	local now, here = owner.gameTime or 0, floors.of(px, py)
	local cx, cy = (link.x0 + link.x1) / 2, (link.y0 + link.y1) / 2
	for _, z in ipairs(owner.zombies or {}) do
		local x, y
		if z.actor and z.tracks then x, y = horde_ai.canonicalPlayerPos(z.actor) end
		if x and floors.of(x, y) == here then
			local gap = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
			if link.sound == 'escalier' and z.category ~= 'tank' and gap <= follow.range
				and (z.sees or now - (z.lastSeen or 0) <= follow.sight) and not owner:isZombieBusy(z) then
				near[#near + 1] = { z = z, gap = gap, from = here }
			end
			z.sees, z.lastSeen, z.goalX, z.goalY = false, now, cx, cy
		end
	end
	table.sort(near, function(a, b) return a.gap < b.gap end)
	state.followers = {}
	for i = 1, math.min(follow.max, #near) do
		local entry = near[i]
		entry.due = now + math.min(follow.last, follow.first + (i - 1) * 0.4 + entry.gap / follow.speed)
		entry.x, entry.y, entry.to = link.x, link.y, link.to
		state.followers[i] = entry
	end
end

--- Pose un poursuivant sur le palier, s'il est libre. Son poste devient ce palier : une
-- fois calmé, il n'essaie pas de regagner un étage qu'il ne peut plus atteindre.
local function arrive(owner, entry, px, py)
	local npc = entry.z.actor
	npc:setStartPos(entry.x, entry.y)
	if npc.cancelPathfind then npc:cancelPathfind() end
	if npc.setPath then npc:setPath(nil) end
	if npc.setTargetPos then npc:setTargetPos(nil, nil) end
	entry.z.goalX, entry.z.goalY, entry.z.lastSeen, entry.z.nextSight = nil, nil, owner.gameTime or 0, nil
	if owner.aiTracker then owner.aiTracker:forget(npc) end
	horde_ai.glueSetDestCached(npc, px, py, true)
	play('footstep_metal', entry.x, entry.y)
end

local function updateFollowers(owner, state, px, py)
	local list = state.followers
	if not list or not list[1] then return end
	local now, entry = owner.gameTime or 0, list[1]
	local npc = entry.z.actor
	local alive = false
	for _, z in ipairs(owner.zombies) do alive = alive or z == entry.z end
	local x, y
	if alive and npc and not npc:isDead() then x, y = horde_ai.canonicalPlayerPos(npc) end
	-- Tué, calmé, déjà ailleurs, ou le joueur a quitté l'étage : il reste où il est.
	if not x or not entry.z.tracks or floors.of(x, y) ~= entry.from
		or floors.of(px, py) ~= entry.to or now > entry.due + floors.FOLLOW.patience then
		table.remove(list, 1)
		return
	end
	if now < entry.due or horde_ai.isPhysicalState(horde_ai.stateID(npc)) or owner:isZombieBusy(entry.z) then return end
	if (px - entry.x) ^ 2 + (py - entry.y) ^ 2 < floors.FOLLOW.clear ^ 2 then return end -- palier occupé
	table.remove(list, 1)
	arrive(owner, entry, px, py)
	-- Un seul à la fois : le palier doit se libérer avant le suivant.
	if list[1] then list[1].due = math.max(list[1].due, now + 0.4) end
	dlog('un ' .. tostring(entry.z.category) .. ' a suivi')
end

local function move(owner, state, player)
	local link = state.trip.link
	local px, py = player:getCenter()
	leaveBehind(owner, state, link, px, py)
	player:setPos(link.x, link.y)
	camera:clearCameraApproachActions()
	camera:setPosition(link.x, link.y, true, true)
	local title = floors.TITLES[link.key] or link.title
	view.moved = love.timer.getTime()
	view.title, view.sub = _T(link.key, title[1]), _T(link.key .. '_lieu', title[2])
	dlog(link.name)
	state.trip = nil
end

local function step(owner, state)
	local player = getPlayerActor()
	if not player then return end
	local now = love.timer.getTime()
	local px, py = player:getCenter()
	local trip = state.trip
	if view then
		view.seen = now
		local sounds = floors.KINDS[view.kind].sounds
		while sounds[view.nextSound] and now - view.at >= sounds[view.nextSound][1] do
			play(sounds[view.nextSound][2], px, py)
			view.nextSound = view.nextSound + 1
		end
	end
	if player:isDead() or not floors.WALKING[player.state and player.state.id] or cutscene.state:getCutscene() then
		if trip then state.trip, view = nil, nil end
		return
	end
	updateFollowers(owner, state, px, py)
	if trip then
		if now - trip.at >= floors.KINDS[trip.link.sound].out then move(owner, state, player) end
		return
	end
	local locked = nil
	for _, link in ipairs(data().links) do
		if inside(link, px, py) then
			-- link.scene : ferme tant que cette scene n'est pas passee (l'escalier des egouts).
			-- En mode Debug, ouvert : on doit pouvoir tout visiter.
			local open
			if floors.ZONES[current] then
				open = owner.features.debug or sourdineOpen(link)
			else
				open = not link.scene or owner.features.debug or cutscene:hasPlayedCutsceneID(link.scene)
			end
			if open then
				state.trip = { link = link, at = now }
				view = { at = now, seen = now, kind = link.sound, nextSound = 1 }
				return
			end
			locked = link.name
			if state.locked ~= locked then -- une fois par passage, pas a chaque image
				if floors.ZONES[current] then
					hud.message(_T('ds_sd_ferme', 'Locked for now.'), 4)
				else
					hud.message(_T('ds_egouts_ferme', 'Closed. Take the antidote, then check the security post.'), 4)
				end
			end
		end
	end
	state.locked = locked
end

--- Nom d'un étage, sans noir : arrivée par une scène (sewer_march.lua), qui fait son fondu.
function floors.announce(key)
	local title = floors.TITLES[key]
	if not (title and layer) then return end
	local now, kind = love.timer.getTime(), floors.KINDS.escalier
	view = { at = now, seen = now, moved = now - kind.hold - kind.back, kind = 'escalier', nextSound = #kind.sounds + 1,
		title = _T(key, title[1]), sub = _T(key .. '_lieu', title[2]),
		always = true } -- la scène cache le HUD : ce titre-là reste
end

--- Noir à l'écran, de 0 à 1.
function floors.darkness(v, now)
	local kind = floors.KINDS[v.kind]
	if not v.moved then return math.min(1, (now - v.at) / kind.out) end
	return math.max(0, math.min(1, 1 - (now - v.moved - kind.hold) / kind.back))
end

local function centred(g, text, font, y, w, color, alpha, outline)
	local dark = hud_overlay.COLORS.outline
	local x = math.floor((w - font:getWidth(text)) / 2)
	g.setFont(font)
	g.setColor(dark[1], dark[2], dark[3], 230 * alpha)
	for dx = -outline, outline, outline do
		for dy = -outline, outline, outline do
			if dx ~= 0 or dy ~= 0 then g.print(text, x + dx, y + dy) end
		end
	end
	g.setColor(color[1], color[2], color[3], 255 * alpha)
	g.print(text, x, y)
end

local function draw()
	local now, g = love.timer.getTime(), love.graphics
	-- En pause, controller:update ne tourne plus : ne pas laisser l'écran noir derrière le menu.
	if now - view.seen > hud_overlay.STALE_AFTER then return end
	local w, h = g.getWidth(), g.getHeight()
	local black = floors.darkness(view, now)
	local previous = g.getFont and g.getFont() or nil
	if g.setBlendMode then g.setBlendMode('alpha', 'alphamultiply') end
	if black > 0 then
		g.setColor(0, 0, 0, 255 * black)
		g.rectangle('fill', 0, 0, w, h)
	end
	local age = view.moved and now - view.moved - floors.KINDS[view.kind].hold or -1
	if view.title and age > 0 and (view.always or not game.hudHidden) then
		local fade = floors.TITLE_FADE
		local alpha = math.max(0, math.min(1, age / fade, (floors.TITLE - age) / fade))
		local sizes = config.hud and config.hud.overlay and config.hud.overlay.largeText
			and hud_overlay.FONTS_LARGE or hud_overlay.FONTS
		local big, small = fonts.get('pixellari' .. sizes.message), fonts.get('pixellari' .. sizes.sub)
		local outline = math.max(1, math.floor(h / 540 + 0.5))
		local y = math.floor(h * 0.24)
		centred(g, view.title, big, y, w, hud_overlay.COLORS.text, alpha, outline)
		centred(g, view.sub, small, y + big:getHeight() + 4 * outline, w, hud_overlay.COLORS.dim, alpha, outline)
	end
	g.setColor(255, 255, 255, 255)
	if previous then g.setFont(previous) end
	if view.moved and black <= 0 and (not view.title or age >= floors.TITLE) then view = nil end
end

--- Une panne d'affichage ne retire que l'affichage : l'escalier marche encore.
local function drawLayer(self)
	if not view or self.broken then return end
	local ok, err = pcall(draw)
	if not ok then
		self.broken = true
		dlog('affichage ERREUR, retiré : ' .. tostring(err))
	end
end

local function start()
	local ok, err = pcall(require, 'localization/floors')
	if not ok then dlog('textes anglais seulement : ' .. tostring(err)) end
	-- Jamais retirée : une couche ôtée pendant un chargement fait planter le jeu (hud_overlay.lua).
	layer = layer or { LAYER_PRIORITY = floors.LAYER_PRIORITY, draw = drawLayer }
	layerRenderer:addLayer(layer)
	return { followers = {} }
end

--- Une image de jeu. Une panne annule le passage en cours, jamais les suivants : sans
-- escalier, la carte ne se finit plus.
function floors.update(owner)
	if not (antidote.isMap(owner.currentMapID) or floors.ZONES[owner.currentMapID]) then return end
	current = owner.currentMapID
	if not data() then return end
	local ok, err = pcall(function()
		owner.floors = owner.floors or start()
		step(owner, owner.floors)
	end)
	if ok then return end
	view = nil
	if owner.floors then owner.floors.trip, owner.floors.followers = nil, {} end
	if err ~= floors.lastError then
		floors.lastError = err
		dlog('ERREUR : ' .. tostring(err))
	end
end

--- Fin de la partie en cours, ou nouveau chargement.
function floors.stop(owner)
	owner.floors, view, current = nil, nil, nil
end

return floors
