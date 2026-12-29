-- DEAD SIGNAL — scripts/visor_signs.lua (morsure, infection, lunettes) et
-- scripts/dialogue_front.lua (répliques au-dessus du noir). Moteur imité.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

package.loaded['scripts/log'] = { write = function() end }
local cues, hushed = {}, {}
package.loaded['scripts/gasmask_audio'] = {
	cue = function(name, volume, pitch) cues[#cues + 1] = { name = name, volume = volume, pitch = pitch } end,
	hush = function(slot) hushed[slot] = true end,
}
local biteState, shoveState
package.loaded['scripts/bite'] = { getState = function() return biteState end }
package.loaded['scripts/shove'] = { getState = function() return shoveState end }
package.loaded['scripts/zombie_anim'] = { stateOf = function() return nil end }
local soft = 'normal'
package.loaded['scripts/settings'] = { get = function() return soft end }

local check = function(msg, cond) T.assertTrue(cond, msg) end
local signs = require('scripts/visor_signs')
local nvgm = require('scripts/nvg_battery')

local function heard(name, from)
	local n = 0
	for i = from or 1, #cues do if cues[i].name == name then n = n + 1 end end
	return n
end

local function npc(x, y) return { getCenter = function() return x, y end } end
--- Combien d'images le verre reçoit.
local function drawn(m)
	local n = 0
	signs.draw({ setColor = function() end, draw = function() n = n + 1 end }, m, 1920, 1080)
	return n
end
local mask = {}
local owner = { zombies = {} }
local function step(n)
	local m
	for _ = 1, n or 1 do m = signs.update(0.05, { owner = owner, px = 0, py = 0, mask = mask }) end
	return m
end

T.test('morsure : peur, verre qui plie et sons, aucune trace dessinée', function()
	local m = step()
	signs.struck(npc(0, -30))
	m = step()
	check('coup : ni griffure ni raclement, on laisse entendre le verre', heard('ds_mask_scrape') == 0)
	check('coup : le verre plie', select(3, signs.press(step())) > 0)

	biteState = { phase = 'grab', npc = npc(-30, 0), ticks = 0, t = 0 }
	m = step(2)
	check('prise : le grincement, le cœur, le halètement', heard('ds_mask_creak') == 1 and heard('ds_mask_heart') >= 1
		and mask.fright >= 0.7)
	check('prise : le verre plie', select(3, signs.press(m)) > 0)
	check('prise : rien de dessiné sur le verre', drawn(m) == 0)
	local creaks = heard('ds_mask_creak')
	biteState.ticks = 1
	m = step()
	check('coup de dents : un raclement et un grincement', heard('ds_mask_scrape') == 1 and heard('ds_mask_creak') == creaks + 1)
	check('coup de dents : rien de dessiné sur le verre', drawn(m) == 0)
	soft = 'doux'
	check('« douces » : le verre ne plie pas', select(3, signs.press(m)) == 0)
	soft = 'normal'
	biteState = nil
	m = step(400)
	check('la peur retombe', mask.fright == 0)

	check('infection : rien, puis la contamination, puis la maladie', signs.infectionShown(nil) == 0
		and signs.infectionShown({ level = 0, exposure = 100 }) < signs.infectionShown({ level = 1 }))
end)

T.test('lunettes : six crans et sons', function()
	-- --- les lunettes
	signs.stop()
	check('six crans, du neuf au vide', signs.stage(1) == 1 and signs.stage(0.7) == 2 and signs.stage(0.5) == 3
		and signs.stage(0.3) == 4 and signs.stage(0.1) == 5 and signs.stage(0) == 6)
	cues = {}
	local b = nvgm.new({ drainTime = 60, rechargeTime = 33 })
	local fields, cut, last = {}, 0, nil
	while b.level > 0 do
		local event = b:update(0.05, not b.locked)
		local dim = signs.battery(b, 0.05, false, event)
		check('assombrissement borné', dim >= 0 and dim <= 0.75)
		if b.level > 0 then
			fields[signs.stage(b.level)] = signs.tube()
			if dim >= 0.5 and b.level < 0.4 then cut = cut + 1 end
		end
	end
	check('le champ se resserre à chaque cran', fields[1] > fields[2] + 0.1 and fields[2] > fields[3] + 0.1
		and fields[4] > fields[5] + 0.05)
	check('des coupures vers la fin', cut > 0)
	check('un déclic par cran perdu', heard('ds_mask_nvg_tick') >= 5)
	check('un seul son à l\'allumage', heard('ds_mask_nvg_on') == 1)

	local from = #cues + 1
	local function off(seconds)
		for _ = 1, math.floor(seconds / 0.05) do
			local event = b:update(0.05, false)
			signs.battery(b, 0.05, false, event)
		end
	end
	off(1)
	signs.battery(b, 0.05, false, 'refused')
	check('refus : la tonalité du niveau', heard('ds_mask_nvg_beep', from) == 1)
	off(45)
	check('recharge : ni boucle ni déclic, un seul son une fois pleine',
		heard('ds_mask_nvg_full', from) == 1 and #cues - from + 1 == 2) -- le refus et « pleine »
	local quiet = #cues
	off(5)
	check('pleine : plus un son', #cues == quiet)
	check('éteintes : pas de tube', signs.tube() == 0)

	soft = 'doux'
	b.level, b.locked, b.on = 0.05, false, false
	for _ = 1, 200 do
		local event = b:update(0.02, true)
		check('« douces » : aucune coupure', signs.battery(b, 0.02, false, event) <= 0.25)
		if b.level <= 0.01 then break end
	end
	soft = 'normal'
	check('cinématique : pas de tube', signs.battery(b, 0.05, false, nil, true) == 0 and signs.tube() == 0)
end)

T.test('lunettes : un son par changement d\'état, aucun répété', function()
	signs.stop()
	local b = nvgm.new({ drainTime = 60, rechargeTime = 33 })
	--- Joue `seconds` secondes, lunettes demandées `on` ; @return les sons émis, le nombre d'images coupées
	local function run(on, seconds)
		local from, cuts = #cues + 1, 0
		for _ = 1, math.floor(seconds / 0.05 + 0.5) do
			local event = b:update(0.05, on and b.level > 0 and not b.locked)
			if signs.battery(b, 0.05, false, event) >= 0.5 then cuts = cuts + 1 end
		end
		local out = {}
		for i = from, #cues do out[#out + 1] = (cues[i].name:gsub('ds_mask_nvg_', '')) end
		return table.concat(out, ' '), cuts
	end
	run(false, 1)
	T.assertEqual(run(true, 1), 'on')
	T.assertEqual(run(false, 0.2), 'off')
	T.assertEqual(run(false, 1), 'full')
	b.level = 0.79
	T.assertEqual(run(true, 1), 'on')
	-- chaque cran perdu : un déclic, y compris sur la fin
	for stage, level in ipairs({ 0.6, 0.4, 0.2, 0.08 }) do
		b.level = level + 0.001
		T.assertEqual(run(true, 0.5), 'tick', 'cran ' .. (stage + 2))
	end
	-- batterie faible qui scintille plusieurs secondes : les coupures se voient, sans un son
	b.level = 0.07
	run(true, 0.05)
	local heardNow, cuts = run(true, 3.9)
	T.assertEqual(heardNow, '')
	check('le scintillement reste visible', cuts > 0)
	T.assertEqual(run(true, 3), 'drop') -- vide : ce seul son, sans « extinction » en plus
	b.on = false
	local from = #cues + 1
	signs.battery(b, 0.05, false, b:update(0.05, true))
	check('refus : un bip', #cues == from and cues[from].name == 'ds_mask_nvg_beep')
	T.assertEqual(run(false, 40), 'full')
	T.assertEqual(run(false, 5), '')
	-- rallumées après une recharge : toujours un seul son
	b.level = 0.3
	run(true, 0.05)
	run(false, 0.05)
	b.level = 0.9
	T.assertEqual(run(true, 1), 'on')
	signs.stop()
end)

T.test('répliques au-dessus du noir et de la visière', function()
	-- --- les répliques au-dessus
	local front = require('scripts/dialogue_front')
	game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000 }
	local renderer = { RENDER_PRIORITY = 1000001.1 }
	talkText = { renderer = renderer }
	local added = {}
	priorityRenderer = { activeRenderMap = { [renderer] = true }, add = function(_, o, p) added[o] = p end }
	front.update(true)
	check('répliques au-dessus du noir et de la visière', renderer.RENDER_PRIORITY > 1000020.5
		and added[renderer] == renderer.RENDER_PRIORITY)
	front.update(false)
	check('hors zombie et nuit : priorité du jeu rendue', renderer.RENDER_PRIORITY == 1000001.1)
end)

T.run()
