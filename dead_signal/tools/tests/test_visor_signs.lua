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
local mask = {}
local owner = { zombies = {} }
local function step(n)
	local m
	for _ = 1, n or 1 do m = signs.update(0.05, { owner = owner, px = 0, py = 0, mask = mask }) end
	return m
end

T.test("la menace a une direction et s'efface", function()
	local m = step(10)
	check('rien près : ni buée ni peur', m.fogs[1].amount == 0 and mask.fright == 0 and #cues == 0)

	owner.zombies = { { actor = npc(40, 0) } }
	m = step(20)
	check('un infecté à droite : la buée vient de droite', m.fogs[1].amount > 0.4 and math.abs(m.fogs[1].angle) < 0.01)
	owner.zombies = {}
	m = step(80)
	check('parti : la buée s\'évapore', m.fogs[1].amount == 0)
end)

T.test('morsure : griffes, main, mâchoire, peur', function()
	local m
	signs.struck(npc(0, -30))
	m = step()
	check('coup : des griffes, du côté du coup', #m.marks == 1 and m.marks[1].kind == 'claw'
		and math.abs(m.marks[1].angle + math.pi / 2) < 0.01 and heard('ds_mask_scrape') == 1)
	check('coup : le verre plie', select(3, signs.press(step())) > 0)

	biteState = { phase = 'grab', npc = npc(-30, 0), ticks = 0, t = 0 }
	m = step(2)
	check('prise : une main, le cœur, le halètement', m.marks[#m.marks].kind == 'hand' and heard('ds_mask_heart') >= 1
		and mask.fright >= 0.7)
	biteState.ticks = 1
	m = step()
	check('coup de dents : la mâchoire', m.marks[#m.marks].kind == 'bite')
	soft = 'doux'
	check('« douces » : le verre ne plie pas', select(3, signs.press(m)) == 0)
	soft = 'normal'
	biteState = nil
	m = step(400)
	check('les traces s\'effacent et la peur retombe', #m.marks == 0 and mask.fright == 0)

	check('infection : rien, puis la contamination, puis la maladie', signs.infectionShown(nil) == 0
		and signs.infectionShown({ level = 0, exposure = 100 }) < signs.infectionShown({ level = 1 }))
end)

T.test('lunettes : six crans, sons et diode', function()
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
	check('allumage et sifflement entendus', heard('ds_mask_nvg_on') >= 1 and heard('ds_mask_nvg_whine') > 10)

	local from = #cues + 1
	local function off(seconds)
		for _ = 1, math.floor(seconds / 0.05) do
			local event = b:update(0.05, false)
			signs.battery(b, 0.05, false, event)
		end
	end
	off(1)
	local color = signs.diode()
	check('vide : diode rouge', color[1] == 255 and color[2] < 80)
	signs.battery(b, 0.05, false, 'refused')
	check('refus : la tonalité du niveau', heard('ds_mask_nvg_beep', from) == 1 and select(3, signs.diode()) == 1)
	off(15)
	color = signs.diode()
	check('mi-charge : diode orange', color[1] == 255 and color[2] > 120 and color[2] < 200)
	off(30)
	color = signs.diode()
	check('pleine : diode verte', color[2] == 255 and color[1] < 100)
	check('recharge : la note monte', heard('ds_mask_nvg_charge', from) > 10)
	check('un déclic par quart', heard('ds_mask_nvg_tick', from) == 3)
	check('double bip une seule fois', heard('ds_mask_nvg_full', from) == 1 and hushed.charge)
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
	check('cinématique : ni diode ni tube', signs.battery(b, 0.05, false, nil, true) == 0
		and signs.diode() == nil and signs.tube() == 0)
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
