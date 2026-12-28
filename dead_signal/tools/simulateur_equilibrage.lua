#!/usr/bin/env luajit
-- DEAD SIGNAL — simulateur d'équilibrage du « Ravitaillement éloigné », hors jeu.
--
--   luajit tools/simulateur_equilibrage.lua           -> valeurs actuelles
--   luajit tools/simulateur_equilibrage.lua --avant   -> valeurs d'avant le réglage du 2026-12-27
--
-- Lit les vraies valeurs (config, boss_data) et appelle les vraies formules (wave_director,
-- turrets.stats, boss.damage). Le joueur, les trajets et les collisions sont des HYPOTHÈSES
-- (table H ci-dessous) : ce n'est pas un essai en jeu.
local root = (arg[0]:match('^(.*)tools/[^/]*$') or './') .. 'files/'
package.path = root .. '?.lua;' .. package.path

local config = require('scripts/config')
local wave_director = require('scripts/wave_director')
local turrets = require('scripts/turrets')
local boss = require('scripts/boss')
local data = require('scripts/boss_data')

if arg[1] == '--avant' then
	local s, b = config.supplies, config.turrets.base
	s.startScrap, s.price, s.repairPrice = 50, { mg = 140, blast = 180, scan = 90 }, 25
	b.repairPrice, b.wallPrice, b.linePrice = 20, { 40, 70 }, { 45, 90 }
	config.emitter.repairPrice = 8
	local w = s.waves
	w.budgetBase, w.budgetSlope, w.maxAliveBase = 75, 22.5, 24
	w.groupIntervalBase, w.groupIntervalSlope = 4, 0.25
	w.tankCountBase, w.tankCountCap, w.tankCountSlopeDiv = 3, 6, nil
end

local H = {
	-- dégâts utiles par seconde du joueur selon la nuit (pistolet, puis pompe et armes des caches)
	player = { 55, 70, 80, 90, 100 }, playerMax = 110,
	throwables = 3,          -- grenades et Molotov lancés par nuit (stock des postes)
	throwDamage = 90, throwTargets = 4,
	accuracy = 0.6,          -- balles de pistolet (31) qui touchent
	spawnDistance = 800,     -- px entre l'apparition et l'enceinte
	runSpeed = 80,           -- px/s d'un classique (config : alwaysRun)
	turretUptime = 0.7,      -- part du temps où une tourelle de ce côté a une cible dans son arc
	-- une tourelle ne tire que sur son côté : posée là où l'on attendait l'attaque, elle y reste
	blastTargets = 3,        -- infectés pris par un tir de zone
	frontSegments = 3,       -- tronçons attaqués par côté d'attaque
	perSegment = 3,          -- infectés au contact d'un tronçon
	emitterSlots = 6,
	cacheScrap = 60,         -- ferraille de caches ramassée par jour (environ 100 disponibles)
	objective = { 15, 8, 5 },
	skill = 1,               -- 0,75 : joueur hésitant ; 1,25 : à l'aise
	flames = 4,              -- s de flammes qu'un Molotov tient sur un boss (entre 3 et 5 sans doute)
	throwEvery = 5,          -- s entre deux lancers
	bossLoot = 30,
}

local function rng(seed)
	local s = seed
	return function() s = (s * 16807) % 2147483647 return (s - 1) / 2147483646 end
end

local waves = wave_director.merged(config.waves, config.supplies.waves)

local function playerDps(wave) return H.player[wave] or H.playerMax end

-- --- Une nuit --------------------------------------------------------------

local function night(wave, list, seed, wallLevel)
	local random = rng(seed)
	local queue = wave_director.composeWave(waves, wave, random)
	local total, totalHp, scrap, shots = #queue, 0, config.supplies.waveScrap, 0
	local alive, dt, t = {}, 0.1, 0
	local nextGroup, pending, throws, throwWait = 0, {}, H.throwables, 0
	local sides = wave >= config.farDays.twoFrom and 2 or 1
	-- côtés de la nuit (1 à 4), tirés comme far_days.pickDirections
	local from = { 1 + math.floor(random() * 4) }
	if sides == 2 then from[2] = (from[1] + math.floor(random() * 3)) % 4 + 1 end
	-- les tourelles neuves (sans côté) vont là où l'on attend l'attaque
	local placed = 0
	for _, turret in ipairs(list) do
		if not turret.side then placed = placed + 1 turret.side = from[1 + placed % #from] end
	end
	local segments = {}
	for i = 1, H.frontSegments * sides do segments[i] = config.turrets.base.wallHp[wallLevel or 1] end
	local emitter, wallLost, broken = config.emitter.hp, 0, 0
	local healthMult = wave_director.healthMultForWave(config.waves, wave)
	while (#queue > 0 or #pending > 0 or #alive > 0) and t < 900 and emitter > 0 do
		t = t + dt
		nextGroup = nextGroup - dt
		if #pending == 0 and #queue > 0 and nextGroup <= 0 and #alive < wave_director.maxAliveForWave(waves, wave) then
			local size = wave_director.groupSize(waves, #queue, random)
			for i = 1, size do
				pending[#pending + 1] = { category = table.remove(queue), at = t + (i - 1) * waves.groupMemberDelay }
			end
			nextGroup = wave_director.groupIntervalForWave(waves, wave) + (size - 1) * waves.groupMemberDelay
		end
		while pending[1] and pending[1].at <= t do
			local category = table.remove(pending, 1).category
			local z = config.zombies[category]
			local hp = math.floor(70 * healthMult * z.healthMult + 0.5)
			totalHp = totalHp + hp
			shots = shots + math.ceil(hp / 31) / H.accuracy
			alive[#alive + 1] = { category = category, hp = hp,
				left = H.spawnDistance / (H.runSpeed * z.speedMult), cool = 0,
				slot = 1 + math.floor(random() * #segments) }
			alive[#alive].side = from[1 + math.floor((alive[#alive].slot - 1) / H.frontSegments)]
		end
		-- les plus avancés d'abord
		table.sort(alive, function(a, b) return a.left < b.left end)
		-- une grenade ou un Molotov quand un paquet est à l'enceinte
		throwWait = throwWait - dt
		if throws > 0 and throwWait <= 0 and #alive >= H.throwTargets and alive[H.throwTargets].left <= 0 then
			for i = 1, H.throwTargets do alive[i].hp = alive[i].hp - H.throwDamage end
			throws, throwWait = throws - 1, 8
		end
		local budget = playerDps(wave) * H.skill * dt
		for _, z in ipairs(alive) do
			if z.left * H.runSpeed > 400 or budget <= 0 then break end
			local done = math.min(budget, z.hp)
			z.hp, budget = z.hp - done, budget - done
		end
		for _, turret in ipairs(list) do
			local s = turrets.stats(turret.kind, turret.level)
			turret.cool = (turret.cool or 0) - dt * H.turretUptime
			if turret.cool <= 0 and s.damage > 0 then
				local left = turret.kind == 'blast' and H.blastTargets or 1
				local hit = false
				for _, z in ipairs(alive) do
					if left > 0 and z.hp > 0 and z.side == turret.side and z.left * H.runSpeed <= s.range then
						z.hp, left, hit = z.hp - math.floor(s.damage + 0.5), left - 1, true
					end
				end
				if hit then turret.cool = s.interval end
			end
		end
		local used, atEmitter = {}, 0
		for i = #alive, 1, -1 do
			if alive[i].hp <= 0 then
				local gain = config.supplies.killScrap
				scrap = scrap + (gain[alive[i].category] or gain.normal)
				table.remove(alive, i)
			end
		end
		for _, z in ipairs(alive) do
			if z.left > 0 then
				z.left = z.left - dt
			else
				z.cool = z.cool - dt
				local amount = (config.turrets.zombie.damage[z.category] or 10) * config.supplies.structureDamage
				local segment
				if not z.inside then
					-- le tronçon devant lui ; à terre, il passe
					if segments[z.slot] <= 0 then z.inside, z.left = true, 264 / H.runSpeed
					elseif (used[z.slot] or 0) < H.perSegment then segment = z.slot end
				end
				if segment then
					used[segment] = (used[segment] or 0) + 1
					if z.cool <= 0 and amount > 0 then
						z.cool = 1
						local before = segments[segment]
						segments[segment] = before - amount
						wallLost = wallLost + math.min(before, amount)
						if segments[segment] <= 0 then broken = broken + 1 end
					end
				elseif z.inside and z.left <= 0 and atEmitter < H.emitterSlots then
					atEmitter = atEmitter + 1
					if z.cool <= 0 then z.cool, emitter = 1, emitter - amount end
				end
			end
		end
	end
	return { count = total, hp = totalHp, time = t, scrap = scrap, wallLost = wallLost, broken = broken,
		emitter = math.max(0, emitter), shots = math.floor(shots + 0.5) }
end

-- --- La campagne : achats et nuits -----------------------------------------

--- Achat glouton : une tourelle par vague, dès qu'elle est payable (après les réparations).
local function campaign(last)
	local s, b = config.supplies, config.turrets.base
	local scrap, list, bought = s.startScrap, {}, 0
	for kind, n in pairs(s.startKits) do
		for _ = 1, n do list[#list + 1] = { kind = kind, level = 1 } end
	end
	-- après la tourelle du jour : lignes et barrières améliorées, en alternance
	local upgrades = { { 'ligne 2', b.linePrice[1] }, { 'murs 2', b.wallPrice[1] },
		{ 'ligne 3', b.linePrice[2] }, { 'murs 3', b.wallPrice[2] } }
	local nextUpgrade, wallLevel, lines, repairs = 1, 1, 1, 0
	print('nuit infectés  PV_vague durée  tourelles    brèches  PV_murs émetteur  perdues gain  réserve cartouches achat')
	for wave = 1, last do
		scrap = math.max(0, scrap + H.cacheScrap + (wave > 1 and H.objective[(wave - 2) % 3 + 1] or 0) - repairs)
		local kind = bought % 2 == 0 and 'mg' or 'blast'
		local paid = '-'
		if #list < s.maxTurrets[lines] and scrap >= s.price[kind] then
			scrap, bought, paid = scrap - s.price[kind], bought + 1, kind
			list[#list + 1] = { kind = kind, level = 1 }
		end
		local up = upgrades[nextUpgrade]
		if up and scrap >= up[2] then
			scrap, nextUpgrade, paid = scrap - up[2], nextUpgrade + 1, paid .. ', ' .. up[1]
			if up[1]:find('murs') then wallLevel = wallLevel + 1 else lines = lines + 1 end
		end
		-- moyenne de neuf tirages des côtés d'attaque ; les tourelles neuves gardent le côté du premier
		local r, fallen
		for k = 0, 8 do
			local copy = {}
			for i, t in ipairs(list) do copy[i] = { kind = t.kind, level = t.level, side = t.side } end
			local one = night(wave, copy, 1234 + wave * 31 + k * 977, wallLevel)
			if k == 0 then
				for i, t in ipairs(copy) do list[i].side = t.side end
				r, fallen = one, 0
			else
				for key, value in pairs(one) do r[key] = r[key] + value end
			end
			if one.emitter <= 0 then fallen = fallen + 1 end
		end
		for key, value in pairs(r) do r[key] = math.floor(value / 9 + 0.5) end
		repairs = 0
		if r.wallLost > 0 then repairs = b.repairPrice end
		if r.emitter < config.emitter.hp then
			repairs = repairs + config.emitter.repairPrice
				* math.ceil((config.emitter.hp - r.emitter) / config.emitter.repairAmount)
		end
		local gain = r.scrap + (boss.isBossWave(wave) and H.bossLoot or 0)
		scrap = scrap + gain
		print(string.format('%4d %8d %9d %4ds  %9d    %7d %8d %8d %5d/9 %5d %8d %10d %s', wave, r.count, r.hp,
			r.time, #list, r.broken, r.wallLost, r.emitter, fallen, gain, scrap, r.shots, paid))
	end
end

local function sinks()
	local s, b = config.supplies, config.turrets.base
	local income = night(1, { { kind = 'mg', level = 1 } }, 1235).scrap
	local total = b.linePrice[1] + b.linePrice[2] + b.wallPrice[1] + b.wallPrice[2]
	print(string.format('\nPrix : mg %d, zone %d, repérage %d ; départ %d (+ caches jour 1 = %d)',
		s.price.mg, s.price.blast, s.price.scan, s.startScrap, s.startScrap + H.cacheScrap))
	print(string.format('Lignes et barrières : %d au total (nuit 1 rapporte %d) ; réparer : murs %d, émetteur %d, tourelle %d',
		total, income, b.repairPrice, config.emitter.repairPrice, s.repairPrice))
end

-- --- Les boss --------------------------------------------------------------

--- @return secondes pour le tuer (ou nil après 600 s), Molotov lancés
local function fight(def, wave, molotovs, flames)
	local growth = math.min(1 + config.waves.healthMultSlope * (wave - 1), config.waves.healthMultCap)
	local max = math.floor(def.hp * growth * config.bosses.healthMult + 0.5)
	local b = boss.newState(def, max)
	local hp, held, thrown, burning, wait, dry, t = max, molotovs, 0, 0, 2, 0, 0
	local dt, p = 0.1, def.params
	local turretDps = 0
	for _, kind in ipairs({ 'mg', 'blast' }) do
		local s = turrets.stats(kind, 1)
		turretDps = turretDps + s.damage / s.interval * H.turretUptime
	end
	while hp > 0 and t < 600 do
		t = t + dt
		wait, burning = wait - dt, burning - dt
		b.fireBudget = math.min(max / config.bosses.burnSeconds * 0.5,
			b.fireBudget + max / config.bosses.burnSeconds * dt)
		b.sinceFire = b.sinceFire + dt
		if held > 0 and wait <= 0 and burning <= 0 and molotovs > 0 then
			held, thrown, burning, wait = held - 1, thrown + 1, flames, H.throwEvery
		end
		if held == 0 and molotovs > 0 then
			dry = dry + dt
			if dry >= config.bosses.resupply then held, dry = 1, 0 end
		end
		if burning > 0 then hp = hp - boss.damage(b, max, 'fire') end
		hp = hp - boss.damage(b, (playerDps(wave) * H.skill + turretDps) * dt, 'bullet')
		if def.behavior == 'armor' and b.burned >= max * p.crack then b.broken = true end
		if def.behavior == 'regen' and b.sinceFire >= p.block then hp = math.min(max, hp + max * p.regen * dt) end
	end
	return hp <= 0 and t or nil, thrown, max
end

local function bosses()
	local function show(time) return time and string.format('%ds', time) or 'jamais' end
	for _, wave in ipairs({ 5, 15 }) do
		print(string.format('\nBoss, vague %d : temps pour tuer (Molotov lancés), balles = joueur + 2 tourelles', wave))
		print('boss          PV    sans feu   feu 3 s    feu 4 s    feu 5 s')
		for _, def in ipairs(data.list) do
			local none, _, max = fight(def, wave, 0, 0)
			local cells = {}
			for _, flames in ipairs({ 3, 4, 5 }) do
				local time, thrown = fight(def, wave, config.bosses.molotovs, flames)
				cells[#cells + 1] = string.format('%-10s', show(time) .. ' (' .. thrown .. ')')
			end
			print(string.format('%-10s %5d    %-10s %s', def.id, max, show(none), table.concat(cells, ' ')))
		end
	end
end

for _, skill in ipairs({ 0.75, 1, 1.25 }) do
	H.skill = skill
	print(string.format('\nJoueur x%.2f', skill))
	campaign(12)
end
H.skill = 1
sinks()
bosses()
