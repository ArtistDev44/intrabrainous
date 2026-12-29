-- DEAD SIGNAL — le butin laissé sur le cadavre d'un boss (scripts/boss.lua).
--
-- Le cadavre reste celui du jeu ; ce module pose dessus une lueur, et l'invite de la touche
-- d'interaction du jeu (clavier ou manette). La fouille prend quelques instants, s'interrompt si
-- le joueur s'éloigne, et ne donne qu'une fois. Un cadavre hors d'atteinte : le butin tombe au
-- lieu atteignable le plus proche. Il survit à la fin de vague et à la sauvegarde
-- (scripts/base_save.lua). Contenu : config.bosses.loot.
--
-- API : objectSelector:attemptInteract et HUDKeyPrompt:setCommand, comme scripts/barricade.lua.
local boss_loot = {}

local world_layer = require('scripts/world_layer')
local ground_art = require('scripts/ground_art')
local config = require('scripts/config')
local data = require('scripts/boss_data')
local global_mode = require('scripts/global_mode')
local base_save = require('scripts/base_save')
local hud = require('scripts/hud')
local log = require('scripts/log')

local function dlog(msg) log.write('[butin] ' .. tostring(msg)) end
local function tr(key, default) return _T and _T(key, default) or default end
local function cfg() return config.bosses and config.bosses.loot or {} end

local function playerNow() return getPlayerActor and getPlayerActor() or nil end

local function position(object)
	if not (object and object.getCenter) then return nil end
	local ok, x, y = pcall(object.getCenter, object)
	if ok then return x, y end
end

--- Le point lui-même s'il se rejoint à pied, sinon le plus proche qui se rejoint.
function boss_loot.spot(x, y, points, walkable)
	if not points or #points == 0 then return x, y end
	local best, bestDistance = nil, math.huge
	for _, p in ipairs(points) do
		local d = (p.x - x) ^ 2 + (p.y - y) ^ 2
		if d < bestDistance then best, bestDistance = p, d end
	end
	-- les points atteignables sont pris au large : à deux tuiles, le cadavre compte
	if walkable(x, y) and bestDistance <= 40 * 40 then return x, y end
	return best.x, best.y
end

local function clearPrompt(state)
	local prompt = state.prompt
	state.prompt, state.promptText, state.promptAt = nil, nil, nil
	if prompt then pcall(prompt.kill, prompt) end
end

function boss_loot.reset(owner)
	local state = owner.bossLoot
	if not state then return end
	clearPrompt(state)
	local hook = state.hook
	if hook and hook.selector.attemptInteract == hook.ours then hook.selector.attemptInteract = hook.original end
	if state.drawer and priorityRenderer and priorityRenderer.remove then
		pcall(priorityRenderer.remove, priorityRenderer, state.drawer)
	end
	owner.bossLoot = nil
end

local function stateOf(owner)
	owner.bossLoot = owner.bossLoot or { list = {}, clock = 0 }
	return owner.bossLoot
end

local function within(entry, player)
	local px, py = position(player)
	local reach = cfg().reach or 48
	return px ~= nil and (px - entry.x) ^ 2 + (py - entry.y) ^ 2 <= reach * reach
end

local function nearest(state, player)
	for _, entry in ipairs(state.list) do
		if within(entry, player) then return entry end
	end
end

--- Un butin à portée de main ? (manette : A va à lui avant l'avant-poste)
function boss_loot.near(owner, player)
	local state = owner.bossLoot
	return state ~= nil and nearest(state, player) ~= nil
end

--- La touche d'interaction, à côté d'un butin : la fouille commence. @return vrai si prise
function boss_loot.interact(owner, player)
	local state = owner.bossLoot
	if not state or owner.playerDead or not player then return false end
	local entry = nearest(state, player)
	if not entry then return false end
	if state.searching ~= entry then state.searching, state.progress = entry, 0 end
	return true
end

--- Un boss vient de mourir en (x, y). @return vrai si son butin est posé
function boss_loot.drop(owner, def, x, y)
	local ok, err = pcall(function()
		if not cfg()[def.id] then error('pas de butin pour ' .. def.id) end
		local px, py = position(playerNow())
		local points = px and global_mode.reachablePoints(px, py) or nil
		local lx, ly = boss_loot.spot(x, y, points, global_mode.isWalkable)
		local list = stateOf(owner).list
		list[#list + 1] = { id = def.id, x = lx, y = ly }
		hud.message(tr('ds_boss_loot_dropped', 'Search its corpse for the spoils'), 4)
	end)
	if not ok then dlog('non posé : ' .. tostring(err)) end
	return ok
end

--- @return vrai si le joueur en a reçu
local function giveWeapon(player, id, amount)
	local weapon = player:getWeaponByID(id)
	if not weapon then
		weapon = weapons:instantiate(id)
		if weapon.setOwner then weapon:setOwner(player) end
		player:addWeapon(weapon, false, nil, nil, true)
	end
	local ammo = weapon.ammoType or id
	local max = weapon.maxAmmo or 2
	local have = player:getAmmo(ammo) or 0
	if have >= max then return false end
	player:setAmmo(ammo, math.min(max, have + (amount or max)))
	return true
end

--- Ce que ce boss laisse. @return la liste de ce qui a été reçu (textes)
function boss_loot.give(owner, id, player, rng)
	return boss_loot.grant(owner, cfg()[id] or {}, player, rng)
end

--- Donne ce que dit la table (scrap, kit, ammo, med, molotov, frag, planks, rare) ; aussi les
-- caches des quartiers. @return la liste de ce qui a été reçu (textes), vide si rien ne tient
function boss_loot.grant(owner, loot, player, rng)
	local got = {}
	local turrets = package.loaded['scripts/turrets']
	local function try(what, body)
		local ok, text = pcall(body)
		if not ok then dlog(what .. ' : ' .. tostring(text))
		elseif text then got[#got + 1] = text end
	end
	if loot.scrap then try('ferraille', function()
		return turrets and turrets.addScrap(loot.scrap)
			and string.format(tr('ds_loot_scrap', '+%d scrap'), loot.scrap) or nil
	end) end
	if loot.kit then try('kit', function()
		local name = turrets and turrets.addKit(loot.kit)
		return name and string.format(tr('ds_loot_kit', '%s kit'), name) or nil
	end) end
	if loot.ammo then try('munitions', function()
		player:giveAmmo(config.ammo.pistolAmmoID, loot.ammo)
		if owner.shotgunGiven then player:giveAmmo(config.ammo.shotgunAmmoID, math.ceil(loot.ammo / 4)) end
		if owner.syncEconomyFromGame then owner:syncEconomyFromGame() end
		return tr('ds_loot_ammo', 'ammo')
	end) end
	if loot.med then try('soins', function()
		local health, max = player:getHealth(), player:getMaxHealth()
		local amount = math.min(max - health, math.floor(max * loot.med + 0.5))
		if amount <= 0 then return nil end
		player:changeHealth(amount)
		return string.format(tr('ds_loot_med', '+%d health'), amount)
	end) end
	if loot.molotov then try('molotov', function()
		return giveWeapon(player, 'molotov', loot.molotov) and tr('ds_loot_molotov', 'Molotovs') or nil
	end) end
	if loot.frag then try('grenade', function()
		return giveWeapon(player, 'frag', loot.frag) and tr('ds_loot_frag', 'grenades') or nil
	end) end
	if loot.planks then try('planches', function()
		local n = owner.barricade and owner.barricade:givePlanks(loot.planks) or 0
		return n > 0 and string.format(tr('ds_loot_planks', '+%d planks'), n) or nil
	end) end
	if loot.rare and (rng or math.random)() < loot.rare then try('arme rare', function()
		if player:getWeaponByID('ds_crossbow') then return nil end
		giveWeapon(player, 'ds_crossbow', 6)
		return tr('ds_loot_crossbow', 'a crossbow!')
	end) end
	return got
end

local function collect(owner, state, entry, player)
	for i = #state.list, 1, -1 do
		if state.list[i] == entry then table.remove(state.list, i) end
	end
	local got = boss_loot.give(owner, entry.id, player)
	pcall(function() require('scripts/night_report').loot(owner, got) end)
	local def = data.byID[entry.id]
	local name = def and tr('ds_boss_' .. def.id .. '_name', def.name.en) or entry.id
	hud.message(string.format('%s : %s', name,
		#got > 0 and table.concat(got, ', ') or tr('ds_loot_nothing', 'nothing you can carry')), 6)
end

local function hook(owner, state)
	local selector = objectSelector
	if not selector or type(selector.attemptInteract) ~= 'function' then return end
	if state.hook and state.hook.selector == selector then return end
	local original = selector.attemptInteract
	local ours = function(self, player, index, ...)
		-- avant le jeu : sinon la touche irait au cadavre, sous le butin
		if index == nil and owner.bossLoot == state then
			local ok, used = pcall(boss_loot.interact, owner, player)
			if ok and used then return true end
		end
		return original(self, player, index, ...)
	end
	selector.attemptInteract = ours
	state.hook = { selector = selector, original = original, ours = ours }
end

local function showPrompt(state, entry)
	if not (gui and gui.create and game and game.addHUDElement) then return end
	if not entry then return clearPrompt(state) end
	local def = data.byID[entry.id]
	local text = state.searching == entry
		and string.format(tr('ds_loot_searching', 'Searching... %d%%'),
			math.floor(100 * math.min(1, state.progress / (cfg().search or 1.6))))
		or string.format(tr('ds_loot_search', 'Search: %s'),
			tr('ds_boss_' .. def.id .. '_name', def.name.en))
	if not state.prompt then
		local prompt = gui.create('HUDKeyPrompt')
		state.prompt = prompt
		prompt:setCommand(keyBinding.COMMANDS.INTERACT)
		prompt:addDepth(playerActor.UI_PROMPTS_DEPTH)
		game.addHUDElement(prompt)
	end
	if state.promptAt ~= entry then
		state.promptAt = entry
		state.prompt:setCenterObject(entry, -30, 30)
	end
	if state.promptText ~= text then
		state.promptText = text
		state.prompt:setText(text)
	end
end

local function ensureDrawer(state)
	if state.drawer or not (priorityRenderer and priorityRenderer.add) then return end
	local drawer = { draw = function()
		if #state.list == 0 then return end
		local g = love.graphics
		pcall(function()
			local width = g.getLineWidth()
			local shader = g.getShader and g.getShader()
			if g.setShader then g.setShader() end
			for _, e in ipairs(state.list) do
				-- la besace tombée : un objet posé, sans halo ; un reflet sur sa boucle de loin en loin
				local angle, mirror = ground_art.pose(e.x, e.y, 0.6)
				ground_art.draw(g, ground_art.SATCHEL, ground_art.CANVAS, e.x, e.y, angle, mirror)
				local pulse = math.sin(state.clock * 3)
				if pulse > 0.8 then
					g.setColor(222, 206, 140, 255 * (pulse - 0.8) / 0.2)
					g.rectangle('fill', e.x - 1, e.y, 2, 1)
				end
			end
			if g.setShader then g.setShader(shader) end
			g.setLineWidth(width)
			g.setColor(255, 255, 255, 255) -- pas de getColor : il rend 0-1, setColor lit 0-255
		end)
	end }
	local depth = world_layer.FLOOR
	if pcall(priorityRenderer.add, priorityRenderer, drawer, depth) then state.drawer = drawer end
end

--- À chaque image (boss.update). dt = 0 (pause) ne change rien.
function boss_loot.update(owner, dt)
	if not dt or dt <= 0 then return end
	local ok, err = pcall(function()
		local saved = base_save.takeLoot(owner)
		if saved then
			for _, e in ipairs(saved) do
				local id = data.resolve(e.id) -- boss retiré : son remplaçant
				if data.byID[id] then
					local list = stateOf(owner).list
					list[#list + 1] = { id = id, x = e.x, y = e.y }
				end
			end
		end
		local state = owner.bossLoot
		if not state then return end
		state.clock = state.clock + dt
		ensureDrawer(state)
		hook(owner, state)
		local player = playerNow()
		local searching = state.searching
		if searching then
			if owner.playerDead or not within(searching, player) then
				state.searching = nil
			else
				state.progress = state.progress + dt
				if state.progress >= (cfg().search or 1.6) then
					state.searching = nil
					collect(owner, state, searching, player)
				end
			end
		end
		local shown, why = pcall(showPrompt, state, not owner.playerDead and player and nearest(state, player) or nil)
		if not shown then dlog('invite : ' .. tostring(why)) end
	end)
	if not ok and not owner.lootFailed then
		owner.lootFailed = true
		dlog('ERREUR : ' .. tostring(err))
	end
end

--- Pour la sauvegarde de la base : les butins pas encore pris, ou nil.
function boss_loot.capture(owner)
	local out = {}
	for i, e in ipairs(owner.bossLoot and owner.bossLoot.list or {}) do out[i] = { id = e.id, x = e.x, y = e.y } end
	return #out > 0 and out or nil
end

return boss_loot
