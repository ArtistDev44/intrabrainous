-- DEAD SIGNAL — les infectés dont il faut s'occuper à chaque image.
--
-- ANTIDOTE en suit près de 600. Une quinzaine de modules les parcouraient tous à chaque image,
-- alors que presque tous dorment hors de vue : ces boucles prenaient à elles seules plus de la
-- moitié du temps d'une image. scripts/far_sleep.lua marque ces lointains (z.away) ; ici, la
-- liste d'une image = les autres, plus quelques lointains à tour de rôle. Chacun est donc
-- encore vu à peu près une fois par seconde : rien n'est oublié (sang, coups, morts).
--
-- Sans lointain marqué (vagues, autres cartes), la liste est celle du contrôleur, telle quelle.
-- À ne pas utiliser là où un absent de la liste passe pour disparu (exploder, screamer,
-- spitter, barricade) ni pour compter la horde.
local near_zombies = {}

near_zombies.TURN = 60    -- images pour revoir tous les lointains
near_zombies.JUMP = 200   -- px : joueur déplacé d'un coup, les marques ne valent plus

--- Endormi, loin du joueur et jamais réveillé depuis ? Un réveil l'annule aussitôt.
function near_zombies.isAway(z)
	return z.away == true and z.converted == true and z.senses == true
		and z.actor ~= nil and z.actor.__dsDormant == true
end
local isAway = near_zombies.isAway

local function build(owner, all)
	local list, away = {}, {}
	for _, z in ipairs(all) do
		if isAway(z) then away[#away + 1] = z else list[#list + 1] = z end
	end
	local count = #away
	if count == 0 then return all end
	local share = math.ceil(count / near_zombies.TURN)
	local start = (owner.nearTurn or 0) * share
	for i = 1, share do list[#list + 1] = away[(start + i - 1) % count + 1] end
	return list
end

--- Les infectés à traiter cette image. À ne pas modifier.
function near_zombies.list(owner)
	local all = owner.zombies or {}
	if not owner.farX then return all end -- far_sleep.lua n'est pas passé
	local kept = owner.nearList
	if not kept or kept.all ~= all or kept.count ~= #all then
		kept = { all = all, count = #all, list = build(owner, all) }
		owner.nearList = kept
	end
	return kept.list
end

--- Une image de plus : liste à refaire, tour suivant des lointains.
function near_zombies.step(owner)
	owner.nearList = nil
	if not owner.farX then return end
	owner.nearTurn = ((owner.nearTurn or 0) + 1) % near_zombies.TURN
	local px, py = owner:getPlayerPos()
	if px and math.abs(px - owner.farX) + math.abs(py - owner.farY) > near_zombies.JUMP then
		near_zombies.forget(owner)
	end
end

--- Plus aucun lointain : tout le monde est traité à chaque image, et far_sleep repasse.
function near_zombies.forget(owner)
	for _, z in ipairs(owner.zombies or {}) do z.away = nil end
	owner.farX, owner.farY, owner.farWait, owner.nearList = nil, nil, nil, nil
end

--- Le contrôleur, vu avec cette liste pour seuls infectés : pour un module qui lit owner.zombies.
-- Tout le reste, lu ou écrit, est celui du contrôleur.
function near_zombies.view(owner)
	local view = owner.nearView
	if not view then
		view = setmetatable({}, {
			__index = function(_, key)
				if key == 'zombies' then return near_zombies.list(owner) end
				return owner[key]
			end,
			__newindex = function(_, key, value) owner[key] = value end,
		})
		owner.nearView = view
	end
	return view
end

return near_zombies
