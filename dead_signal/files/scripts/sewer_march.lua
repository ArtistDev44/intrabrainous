-- DEAD SIGNAL — ANTIDOTE : de l'armurerie à la zone de combat des égouts.
--
-- La marche elle-même est une partie de la cinématique ds_securite (tools/map_antidote/
-- recit.py) : Sean prend la mitrailleuse, descend aux égouts et s'arrête à l'entrée du
-- collecteur. Le jeu y bloque les commandes, déplace Sean par setPos (aucun mur ne peut le
-- retenir) et, si la scène est passée, le pose directement à l'arrivée. Rien ici ne retire
-- la main au joueur : une panne laisse la partie jouable.
--
-- Ce module met l'arme dans ses mains (scène jouée, passée, ou partie sauvegardée avant ce
-- changement) et signale le moment où le joueur reprend la main.
--
-- Points d'accroche des étapes suivantes (horde, mitrailleuse, carnage, musique, final) :
--   sewer_march.onControl(owner, player, x, y) : une fois par chargement, dès que la scène est
--     finie et l'arme en main ; (x, y) = entrée de la zone de combat, en px. Aussi appelé en
--     reprenant une partie d'après la scène : à l'étape de noter ce qui est déjà fini.
--   sewer_march.armed() : la mitrailleuse a été prise (noté dans la sauvegarde).
--   sewer_march.GUN (repli), AMMO, RESERVE, give(player) : l'arme. Le minigun du Workshop
--     s'il est installé ; ses réglages de séquence sont dans scripts/sewer_gun.lua.
--   sewer_march.combatPoint() : entrée de la zone de combat, en px.
local antidote = require('scripts/antidote')
local floors = require('scripts/floors')
local log = require('scripts/log')
local sewer_gun = require('scripts/sewer_gun')

local march = {}

march.SCENE = 'ds_securite'
march.CURED = 'ds_soin'
march.SAID = 'ds_hallucinations_3' -- dernière réplique avant que Sean ne marche
march.TAKEN = 'ds_mg_taken'        -- noté parmi les scènes passées, que le jeu sauvegarde
march.GUN = 'ak47'                 -- repli sans le mod « Minigun » : le fusil automatique
march.OWNED = 'ds_mg_owned'        -- Sean l'avait déjà : on ne la lui retire pas
march.RETURNED = 'ds_mg_returned'  -- arme de la séquence rendue, après le soin
march.AMMO = '7.62x39MM'
march.RESERVE = 300                -- ce que Sean garde au plus après la séquence
march.LIMIT = 'ds_mg_limit'        -- fait du joueur : capacité ajoutée par la séquence
march.REACH = 40                   -- px : Sean est au pied de l'arme posée

local function dlog(msg) log.write('[Marche] ' .. tostring(msg)) end

local function data()
	local ok, all = pcall(require, 'scripts/antidote_data')
	return ok and all.march or nil
end

local function currentScene()
	local scene = cutscene.state:getCutscene()
	return scene and (scene.configID or scene.id) or nil
end

function march.combatPoint()
	local spots = data()
	if spots then return spots.combat.x, spots.combat.y end
end

function march.armed() return cutscene:hasPlayedCutsceneID(march.TAKEN) and true or false end

--- Remplaçable : voir l'en-tête.
function march.onControl() end

--- L'arme de la séquence que Sean porte : le minigun d'abord.
local function carried(player)
	return player:getWeaponByID(sewer_gun.pick(march.GUN)) or player:getWeaponByID(march.GUN)
end

--- L'arme en main, avec sa réserve. Celle que Sean porte déjà n'est pas doublée.
function march.give(player)
	local ok, err = pcall(function()
		local id = sewer_gun.pick(march.GUN)
		local weapon = player:getWeaponByID(id)
		if not weapon then
			weapon = weapons:instantiate(id)
			if weapon.setOwner then weapon:setOwner(player) end
			player:addWeapon(weapon, false, nil, nil, true)
			player:giveAmmo(march.AMMO, march.RESERVE)
		end
		if player._equipWeapon then player:_equipWeapon(weapon) end
	end)
	if not ok then dlog('arme : ' .. tostring(err)) end
	return ok
end

--- Soin fait : l'arme redevient normale, et repart si c'est la séquence qui l'a donnée.
local function giveBack(player)
	if not march.armed() or cutscene:hasPlayedCutsceneID(march.RETURNED) then return end
	cutscene:addPlayedCutsceneID(march.RETURNED)
	local ok, err = pcall(function()
		local weapon = carried(player)
		if not weapon then return end
		sewer_gun.restore(weapon)
		-- Les munitions de la séquence repartent avec elle (scripts/sewer_reload.lua).
		local extra = player.getFact and player:getFact(march.LIMIT)
		if type(extra) == 'number' and extra > 0 then
			local over = (player:getAmmo(march.AMMO) or 0) - march.RESERVE
			if over > 0 then player:removeAmmo(march.AMMO, over) end
			player:changeAmmoLimit(march.AMMO, -extra)
			player:setFact(march.LIMIT, 0)
		end
		if cutscene:hasPlayedCutsceneID(march.OWNED) then return end
		player:removeWeapon(weapon, true)
		local other = player.weapons and player.weapons[1]
		if other and player._equipWeapon then player:_equipWeapon(other) end
	end)
	if not ok then dlog('arme rendue : ' .. tostring(err)) end
end

local function take(player)
	-- Notée même si le jeu refuse l'arme : on n'insiste pas à chaque image.
	cutscene:addPlayedCutsceneID(march.TAKEN)
	local ok, weapon = pcall(carried, player)
	if ok and weapon then cutscene:addPlayedCutsceneID(march.OWNED) end
	march.give(player)
	pcall(function() sound:play('pickup_rifle', player) end)
	dlog('mitrailleuse prise')
end

local function inSewers(player, spots)
	local x, y = player:getCenter()
	local level = floors.of(x, y)
	return level ~= nil and level == floors.of(spots.combat.x, spots.combat.y)
end

local function step(owner, state)
	local player = getPlayerActor()
	local spots = data()
	if not player or not spots or player:isDead() then return end
	if cutscene:hasPlayedCutsceneID(march.CURED) then
		if not currentScene() then giveBack(player) end
		return
	end
	if march.armed() then sewer_gun.apply(owner, carried(player)) end
	if currentScene() == march.SCENE then
		state.watched = true
		-- Arrivé en bas, derrière le fondu : le nom du lieu dit qu'il est descendu.
		if not state.announced and inSewers(player, spots) then
			state.announced = true
			floors.announce('ds_egouts')
		end
		if march.armed() then return end
		local x, y = player:getCenter()
		if inSewers(player, spots) or (dialogueHandler:getDialoguePlayed(march.SAID)
			and (x - spots.gun.x) ^ 2 + (y - spots.gun.y) ^ 2 <= march.REACH ^ 2) then
			take(player)
		end
		return
	end
	if currentScene() or not cutscene:hasPlayedCutsceneID(march.SCENE) then return end
	if not march.armed() then
		take(player) -- scène passée avant l'arme, ou partie d'avant ce changement
	elseif state.watched then
		march.give(player) -- la fin d'une scène remet en main l'arme d'avant elle
	end
	state.watched = false
	if not state.control then
		state.control = true
		march.onControl(owner, player, spots.combat.x, spots.combat.y)
	end
end

--- Une image de jeu (appelé par scripts/sewer_story.lua, qui s'arrête avec la partie).
function march.update(owner)
	if not antidote.isMap(owner.currentMapID) then return end
	owner.march = owner.march or {}
	local state = owner.march
	if state.failed then return end
	local ok, err = pcall(step, owner, state)
	if not ok then
		state.failed = true
		dlog('ERREUR, abandonné : ' .. tostring(err))
	end
end

return march
