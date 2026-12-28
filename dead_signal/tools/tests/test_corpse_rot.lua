-- Cadavres qui se colonisent (scripts/corpse_rot.lua).
--   luajit test_corpse_rot.lua   (depuis tools/tests)
package.path = package.path .. ';../../files/?.lua;./?.lua'
package.loaded['scripts/log'] = { write = function() end }
local setting, masked, spores, coughs = 'oui', true, {}, 0
package.loaded['scripts/settings'] = { get = function() return setting end }
package.loaded['scripts/gasmask'] = { spores = function(share) spores[#spores + 1] = share return masked end }
package.loaded['scripts/gasmask_audio'] = { cue = function() coughs = coughs + 1 end }
_G.actor = { DAMAGE_TYPE = { FIRE = 3, EXPLOSION = 4 }, registeredByID = { goon = {
	load = function(self, data) self.dead = data.dead end } } }
local config = require('scripts/config')
local rot = require('scripts/corpse_rot')

local passed, failed = 0, 0
local function test(name, run)
	local ok, err = pcall(run)
	if ok then passed = passed + 1 else failed = failed + 1 print('ÉCHEC ' .. name .. ' : ' .. tostring(err)) end
end

local function corpse(x, y, extra)
	local npc = { dead = true, animVar = 'ds_zombie_normal', getCenter = function() return x, y end,
		getViewAngle = function() return -90 end, save = function() return { dead = true } end }
	for k, v in pairs(extra or {}) do npc[k] = v end
	return npc
end

local function game(npcs)
	local renderer = { activeRenderMap = {} }
	function renderer:add(o, p) self.activeRenderMap[o] = p end
	function renderer:remove(o) self.activeRenderMap[o] = nil end
	rot.configure({ priorityRenderer = renderer })
	spores, coughs, setting, masked = {}, 0, 'oui', true
	local px, py = 500, 500
	local owner = { features = { zombie = true }, modeActive = true,
		currentWorldObj = { getNPCs = function() return npcs end },
		getPlayerPos = function() return px, py end }
	return owner, function(x, y) px, py = x, y end, renderer
end

local function run(owner, seconds)
	for _ = 1, math.floor(seconds * 2) do rot.update(owner, 0.5) end
end

local function record(i) return rot.getState().list[i or 1] end

test('quatre stades dans le temps ; la pause ne vieillit pas', function()
	local owner, _, renderer = game({ corpse(100, 100) })
	run(owner, 10)
	assert(record().stage == 0)
	local last = 0
	for stage = 1, rot.STAGES do
		run(owner, rot.stageAt(record(), stage) - record().age + 1)
		assert(record().stage == stage and stage > last, 'stade ' .. stage)
		last = stage
	end
	local age = record().age
	rot.update(owner, 0)
	assert(record().age == age)
	local n = 0
	for _, p in pairs(renderer.activeRenderMap) do n = n + 1 assert(p > 20.2 and p < 20.3, 'sous le joueur') end
	assert(n == 1)
end)

test('ni les vivants, ni les humains, ni les éclatés, ni les brûlés', function()
	local alive = corpse(1, 1, { dead = false })
	local ko = corpse(2, 2, { dead = false, unconscious = true })
	local owner = game({ alive, ko, corpse(3, 3, { animVar = 'thug' }), corpse(4, 4, { animVar = 'ds_zombie_exploder' }),
		corpse(5, 5, { lastDamageType = 3 }) })
	run(owner, 300)
	assert(#rot.getState().list == 0)
end)

test('plafond', function()
	local npcs = {}
	for i = 1, 200 do npcs[i] = corpse(i * 100, 0) end
	local owner = game(npcs)
	run(owner, 2)
	assert(#rot.getState().list == config.corpseRot.max)
end)

test('mûr, un seul nuage quand on marche dessus ; jamais avant, ni à l\'arrêt', function()
	local owner, move = game({ corpse(100, 100) })
	run(owner, 60)
	move(90, 100) run(owner, 0.5) move(100, 100) run(owner, 0.5)
	assert(#spores == 0, 'pas mûr')
	move(500, 500) run(owner, 300)
	move(100, 100) rot.getState().from = { x = 100, y = 100 } run(owner, 0.5)
	assert(#spores == 0, 'immobile')
	move(101, 100) run(owner, 0.5)
	assert(#spores == 1 and spores[1] == config.corpseRot.filter and coughs == 0)
	for i = 1, 10 do move(100 + i % 2, 100) run(owner, 0.5) end
	assert(#spores == 1)
end)

test('sans masque : une quinte, aucune autre action', function()
	local owner, move = game({ corpse(100, 100) })
	run(owner, 300)
	masked = false
	move(95, 100) run(owner, 0.5) move(100, 100) run(owner, 0.5)
	assert(coughs == 1)
end)

test('effacé près d\'un vivant couché, porté, et avec l\'option coupée', function()
	local body = corpse(100, 100)
	local living = corpse(120, 100, { dead = false, __dsDown = {} })
	local owner, _, renderer = game({ body, living })
	run(owner, 300)
	assert(record().covered)
	living.__dsDown = nil
	run(owner, 1)
	assert(not record().covered and record().visible)
	body.carried = true
	run(owner, 1)
	assert(not record().visible)
	setting = 'non'
	run(owner, 1)
	assert(next(renderer.activeRenderMap) == nil)
end)

test('sauvegarde : âge et éclatement suivent le mort ; partie recommencée, oubliés', function()
	rot.install()
	local body = corpse(100, 100)
	local owner, move = game({ body })
	run(owner, 300)
	move(95, 100) run(owner, 0.5) move(100, 100) run(owner, 0.5)
	local data = body:save()
	assert(data.dead and data.dsRot.age > 299 and data.dsRot.burst == true)
	local loaded = corpse(100, 100)
	actor.registeredByID.goon.load(loaded, data)
	local again = game({ loaded })
	run(again, 1)
	assert(record().stage == rot.STAGES and record().burst)
	assert(loaded:save().dsRot.burst)
	rot.forget()
	assert(loaded.__dsRot == nil and #rot.getState().list == 0)
end)

test('images : dans le cadre, et la pousse ne fait que s\'étendre', function()
	for design = 1, rot.DESIGNS do
		local previous = 0
		for stage = 1, rot.SPENT do
			local seen, n = {}, 0
			rot.paint(design, stage, function(x, y)
				assert(x >= 0 and y >= 0 and x < rot.W and y < rot.H)
				if not seen[y * rot.W + x] then seen[y * rot.W + x] = true n = n + 1 end
			end)
			if stage <= rot.STAGES then assert(n > previous, design .. ' stade ' .. stage) previous = n end
		end
	end
end)

print(passed .. ' réussis, ' .. failed .. ' échoués')
os.exit(failed == 0 and 0 or 1)
