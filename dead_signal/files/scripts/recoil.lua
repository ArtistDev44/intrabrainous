-- DEAD SIGNAL — le recul d'un infecté touché : quelques pixels, dans l'axe du tir.
--
-- Progressif (recoil.SPEED), proportionné au poids (config.zombies[catégorie].staggerMult,
-- rien pour un boss), plafonné à recoil.MAX par rafale : les balles rapprochées n'ajoutent
-- plus rien une fois le plafond atteint. Jamais à travers un mur. Le corps est déplacé sans
-- impulsion : il ne lui reste aucune vitesse.
local config = require('scripts/config')

local recoil = {}

recoil.MAX = 8      -- px par rafale, pour un poids de 1
recoil.SPEED = 60   -- px/s
recoil.CALM = 0.4   -- s sans être touché : une nouvelle rafale commence
recoil.MARGIN = 10  -- px de marge devant un mur

local clock = 0
local moving = setmetatable({}, { __mode = 'k' }) -- [npc] = { done, left, ux, uy, at }

--- Poids : 1 pour un marcheur, 0,15 pour un tank, 0 pour un boss.
function recoil.weightOf(entry)
	if not entry then return 1 end
	if entry.boss then return 0 end
	local kind = config.zombies and config.zombies[entry.category]
	return kind and tonumber(kind.staggerMult) or 1
end

--- Une balle pousse ce zombie vers (ux, uy), unitaire. @param px recul voulu pour un poids de 1
function recoil.push(npc, ux, uy, px, entry)
	if not npc or npc.__dsDown or not (ux and uy) or (ux == 0 and uy == 0) then return end
	local st = moving[npc]
	if not st or clock - st.at > recoil.CALM then
		st = { done = 0, left = 0 }
		moving[npc] = st
	end
	local weight = recoil.weightOf(entry)
	local add = math.max(0, math.min((px or recoil.MAX) * weight, recoil.MAX * weight - st.done))
	st.done, st.left = st.done + add, st.left + add
	st.ux, st.uy, st.at = ux, uy, clock
end

local function step(npc, st, dt)
	-- figé par le jeu (assis, en train de se lever) : il en repartirait d'un coup
	if npc.dead or npc.__dsDown or npc.bodyStatic then st.left = 0 return end
	local move = math.min(st.left, recoil.SPEED * dt)
	local body = npc.body
	local x, y = body:getPosition()
	local nx, ny = x + st.ux * move, y + st.uy * move
	local clear = require('scripts/zombie_anim').clearLine
	if not clear(x, y, nx + st.ux * recoil.MARGIN, ny + st.uy * recoil.MARGIN) then st.left = 0 return end
	body:setPosition(nx, ny)
	st.left = st.left - move
end

function recoil.update(dt)
	if not dt or dt <= 0 then return end
	clock = clock + dt
	for npc, st in pairs(moving) do
		if st.left > 0 and not pcall(step, npc, st, dt) then st.left = 0 end
	end
end

function recoil.reset()
	clock = 0
	moving = setmetatable({}, { __mode = 'k' })
end

return recoil
