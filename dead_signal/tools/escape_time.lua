-- DEAD SIGNAL — trouve le délai idéal du mode Fuite, hors du jeu, avec le même
-- calcul que le mod (files/scripts/escape_time.lua, réglages config.escape.time).
--
--   luajit tools/escape_time.lua --trajet 4000 --zombies 8 --nuit
--   luajit tools/escape_time.lua --trajet 2500 --normal 5 --tank 1 --murs 1 --difficulte hard
--   luajit tools/escape_time.lua --trajet 900 --trajet 1500 --trajet 2600 --action 6
--   luajit tools/escape_time.lua --tableau --nuit
--   luajit tools/escape_time.lua --mesure 4079:54:3 --mesure 5200:88:4:6
--
-- --mesure trajet:secondes[:zombies:action] donne les réglages `pace` qui colleraient à
-- de vraies parties (le trajet et le temps sont dans le journal du mod).
local here = (arg and arg[0] or ''):match('^(.*)/[^/]*$') or '.'
package.path = here .. '/../files/?.lua;' .. package.path
local escape_time = require('scripts/escape_time')
local okConfig, config = pcall(require, 'scripts/config')
local cfg = okConfig and config.escape and config.escape.time or nil
local options = escape_time.options(cfg)

local HELP = [[
Options :
  --trajet PX         longueur du trajet (2000 par défaut). À répéter pour chaque
                      tronçon : première étape, deuxième étape, sortie
  --action S          secondes à passer sur place pour une étape. À répéter.
  --zombies N         zombies près du trajet, classiques
  --normal N --sprinter N --tank N --spitter N --exploder N
  --screamer N
  --murs N            murs à escalader
  --vitesse PX        vitesse de course (]] .. options.speed .. [[ par défaut)
  --nuit              Vision nocturne active
  --batterie S        secondes de vision nocturne restantes
  --difficulte D      easy, normal ou hard
  --rythme R          1 = joueur normal, 0.8 = 20 % plus rapide
  --tableau           délais pour plusieurs trajets et les trois difficultés
  --mesure T:S[:N:A]  vraie partie : trajet total, secondes, zombies, secondes
                      d'action. À répéter.]]

local NUMBERS = { murs = 'climbs', vitesse = 'speed', batterie = 'battery', rythme = 'skill' }
local p, measures, wantTable = { threats = {}, legs = {}, actions = 0, difficulty = 'normal' }, {}, false

local function fail(message)
	io.stderr:write(message, '\n\n', HELP, '\n')
	os.exit(2)
end

local i = 1
while arg[i] do
	local name = arg[i]:match('^%-%-(%a+)$')
	if name == 'aide' or name == 'help' then print(HELP) os.exit(0)
	elseif name == 'nuit' then p.night = true
	elseif name == 'tableau' then wantTable = true
	elseif name then
		i = i + 1
		local value = arg[i]
		if not value then fail('valeur manquante après --' .. name) end
		if name == 'difficulte' then
			if not options.margin[value] then fail('difficulté inconnue : ' .. value) end
			p.difficulty = value
		elseif name == 'mesure' then
			local length, took, near, action = value:match('^(%d+%.?%d*):(%d+%.?%d*):?(%d*):?(%d*%.?%d*)$')
			if not length then fail('mesure attendue sous la forme trajet:secondes[:zombies:action]') end
			measures[#measures + 1] = { length = tonumber(length), took = tonumber(took),
				near = tonumber(near) or 0, action = tonumber(action) or 0 }
		else
			local count = tonumber(value)
			if not count or count < 0 then fail('nombre attendu après --' .. name) end
			if name == 'trajet' then p.legs[#p.legs + 1] = { length = count }
			elseif name == 'action' then p.actions = p.actions + count
			elseif NUMBERS[name] then p[NUMBERS[name]] = count
			elseif name == 'zombies' then p.threats.normal = (p.threats.normal or 0) + count
			elseif options.threat[name] then p.threats[name] = (p.threats[name] or 0) + count
			else fail('option inconnue : --' .. name) end
		end
	else fail('option inconnue : ' .. arg[i]) end
	i = i + 1
end
if #p.legs == 0 then p.legs[1] = { length = 2000 } end
-- Comme en jeu : une partie commence batterie pleine.
if p.night and not p.battery and okConfig and config.battery and config.battery.enabled then
	p.battery = config.battery.drainTime
end

if #measures > 0 then
	-- pace = trajet / (vitesse x temps passé à courir)
	local sum = 0
	print('trajet  temps  zombies  estimation  pace')
	for _, m in ipairs(measures) do
		local q = { length = m.length, actions = m.action, threats = { normal = m.near }, night = p.night, battery = p.battery, speed = p.speed }
		local _, parts = escape_time.compute(cfg, q)
		local running = math.max(1, m.took - (parts.estimate - parts.run))
		local pace = m.length / (parts.speed * running)
		sum = sum + pace
		print(string.format('%6d %5ds %8d %10.0fs %5.2f', m.length, m.took, m.near, parts.estimate, pace))
	end
	print(string.format('pace conseillé : %.2f (actuel : %.2f)', sum / #measures, options.pace))
elseif wantTable then
	print('trajet     facile  normal  difficile')
	for length = 1000, 7000, 1000 do
		local row = {}
		for n, difficulty in ipairs({ 'easy', 'normal', 'hard' }) do
			p.legs, p.difficulty = { { length = length } }, difficulty
			row[n] = escape_time.compute(cfg, p)
		end
		print(string.format('%6d px %6ds %6ds %6ds', length, row[1], row[2], row[3]))
	end
else
	local seconds, parts = escape_time.compute(cfg, p)
	for _, line in ipairs({ { 'lecture', parts.read }, { 'course', parts.run }, { 'murs', parts.climbs }, { 'actions des étapes', parts.actions },
		{ 'zombies', parts.zombies }, { 'obscurité', parts.dark }, { 'rythme du joueur', parts.expected - parts.estimate },
		{ 'marge (' .. p.difficulty .. ')', parts.margin } }) do
		print(string.format('%6.1f s  %s', line[2], line[1]))
	end
	print(string.format('délai idéal : %d s', seconds))
end
