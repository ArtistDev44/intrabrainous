-- DEAD SIGNAL — portes qui résistent et barricades : règles, touche, aide,
-- dessin, pannes et remise à zéro (moteur imité ; vrai code : test_real_doors).
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')

_G.print = function() end
_G.love = { timer = { getTime = function() return 1000 end } }

local barricade = require('scripts/barricade')
local config = require('scripts/config')
local controller = require('scripts/controller')
local audio_director = require('scripts/audio_director')
local horde_ai = require('scripts/horde_ai')
local hud = require('scripts/hud')

local DT = 1 / 60
local env

--- Moteur imité : touche, aide, rendu, sons et messages observables.
local function newEnv(cfg)
	env = { sounds = {}, planks = {}, logs = {}, prompts = {}, objects = {}, hud = 0, native = 0 }
	env.renderer = {
		add = function(_, object, priority)
			if env.brokenRenderer then error('rendu indisponible') end
			env.objects[object] = priority
		end,
		remove = function(_, object) env.objects[object] = nil end,
	}
	env.selector = {
		doorController = {},
		getCanInteract = function() return env.locked ~= true end,
		attemptInteract = function() env.native = env.native + 1 return env.taken or false end,
	}
	env.original = env.selector.attemptInteract
	env.deps = {
		log = function(msg) env.logs[#env.logs + 1] = msg end,
		objectSelector = env.selector, priorityRenderer = env.renderer,
		sound = { playWorld = function(_, name, _, x, y, volume)
			if env.brokenSound then error('son absent') end
			env.sounds[#env.sounds + 1] = { name = name, x = x, y = y, volume = volume }
		end },
		gui = { create = function(class)
			local prompt = { class = class, valid = true }
			function prompt:isValid() return self.valid end
			function prompt:kill() self.valid = false end
			function prompt:setCommand(v) self.command = v end
			function prompt:addDepth() end
			function prompt:setText(v) self.text = v end
			function prompt:setCenterObject(v, x, y) self.object, self.x, self.y = v, x, y end
			env.prompts[#env.prompts + 1] = prompt
			return prompt
		end },
		keyBinding = { COMMANDS = { INTERACT = 'interact' } },
		playerActor = { UI_PROMPTS_DEPTH = 5 },
		game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000, addHUDElement = function() env.hud = env.hud + 1 end },
		cutscene = { state = { getCutscene = function() return env.scene end } },
		onPlanks = function(gained, total) env.planks[#env.planks + 1] = { gained, total } end,
	}
	-- la règle « 3 coups au plus » a son propre essai : ailleurs, coups comptés un par un
	local own = { maxBlows = 1e9, blows = {} }
	for k, v in pairs(cfg or {}) do own[k] = v end
	env.module = barricade.new(own, env.deps)
	return env.module
end

local function newDoor(fields)
	local door = { class = 'door', x = 100, y = 0, width = 48, bashes = 0, valid = true,
		opened = false, moving = false, bashing = false,
		body = { getAngle = function() return math.pi / 2 end } }
	function door:isValid() return self.valid end
	for k, v in pairs(fields or {}) do door[k] = v end
	return door
end

local function newZombie(door, category, x)
	local npc = { x = x or 84, y = 0, cooldown = 0, scans = 0, hits = 0, door = door }
	function npc:getCenter() return self.x, self.y end
	function npc:isDead() return self.dead == true end
	function npc:isUnconscious() return false end
	function npc:scanForDoorInPath() self.scans = self.scans + 1 return self.door end
	function npc:canPerformMelee() return self.cooldown <= 0 end
	function npc:canMelee() return not self.melee end
	function npc:performMelee()
		self.hits, self.cooldown, self.meleeDamageDelay, self.melee = self.hits + 1, 0.9, 0.2, true
	end
	function npc:setTargetViewAngleOverride(angle) self.view = angle end
	function npc:bashDoor(target)
		if self.brokenBash then error('enfoncement refusé') end
		self.bashDamage = target.bashDamage
		target.bashes, target.opened = target.bashes + 1, true
	end
	return { actor = npc, category = category or 'normal' }
end

local function run(seconds, members, ctx)
	ctx = ctx or {}
	ctx.zombies = members or {}
	for _ = 1, math.floor(seconds / DT + 0.5) do
		env.module:update(DT, ctx)
		for _, z in ipairs(ctx.zombies) do
			local npc = z.actor
			if npc.cooldown > 0 then
				npc.cooldown = npc.cooldown - DT
				if npc.cooldown <= 0 then npc.melee = false end
			end
			npc.held = npc:scanForDoorInPath() == nil
		end
	end
end

local function timeToYield(door, members, limit)
	for i = 1, (limit or 60) / DT do
		run(DT, members)
		if door.bashes > 0 then return i * DT end
	end
	return nil
end

local function press() return env.selector:attemptInteract({ PLAYER = true }) end

-- ---------------------------------------------------------------------------
-- Portes
-- ---------------------------------------------------------------------------
T.test('réglages de config : ceux du module, connus un par un', function()
	for key in pairs(config.barricade) do
		T.assertTrue(barricade.DEFAULTS[key] ~= nil, 'réglage inconnu : ' .. key)
	end
	for class in pairs(config.zombies) do
		T.assertTrue(config.barricade.damage[class] ~= nil, 'dégâts manquants : ' .. class)
	end
	T.assertTrue(config.barricade.maxHold < config.waves.stallTimeout, 'avant la relance de vague')
end)

T.test('porte qui casse : son atténué par breakVolume, les autres sons de porte intacts', function()
	newEnv()
	local door = newDoor()
	door.remove = function(self) self.valid = false end
	door.openRotation, door.closedRotation = 180, 90 -- s'ouvre vers le zombie : brisée
	run(1, { newZombie(door) })
	press()
	run(30, { newZombie(door) })
	local heard = {}
	for _, s in ipairs(env.sounds) do
		heard[s.name] = true
		if s.name == 'door_break' then
			T.assertEqual(s.volume, config.barricade.breakVolume, 'atténué')
		else
			T.assertEqual(s.volume, nil, s.name .. ' inchangé')
		end
	end
	T.assertTrue(heard.door_break and heard.door_bash, 'les deux entendus')
	T.assertTrue(config.barricade.breakVolume > 0 and config.barricade.breakVolume < 1)
	newEnv({ breakVolume = 0.2 })
	local other = newDoor()
	other.remove = door.remove
	other.openRotation, other.closedRotation = 180, 90
	run(30, { newZombie(other) })
	for _, s in ipairs(env.sounds) do
		if s.name == 'door_break' then T.assertEqual(s.volume, 0.2, 'réglable') end
	end
end)

T.test('portes exclues : carte, garage, scellée, verrou, clé, histoire, indestructible', function()
	newEnv()
	T.assertTrue(barricade.isEligible(newDoor()))
	T.assertTrue(barricade.isEligible(newDoor({ key = '' })), 'key vide = pas de cle')
	T.assertFalse(barricade.isEligible(newDoor({ key = 'office' })), 'vraie cle')
	for _, class in ipairs({ 'keycard_door', 'door_sliding', 'door_garage', 'door_elevator',
		'door_inoperable', 'hideout_door' }) do
		T.assertFalse(barricade.isEligible(newDoor({ class = class })), class)
	end
	-- plus sûre, plus longue à défoncer, mais elle finit par céder
	local times = {}
	for i, props in ipairs({ {}, { key = 'office' }, { unbreakable = true } }) do
		newEnv()
		local door = newDoor(props)
		times[i] = timeToYield(door, { newZombie(door, 'tank') })
		T.assertTrue(times[i] ~= nil, 'cède')
	end
	T.assertTrue(times[1] < times[2] and times[2] < times[3], 'selon la sécurité')
	for _, class in ipairs({ 'door_elevator', 'door_inoperable', 'hideout_door' }) do
		T.assertEqual(barricade.security(barricade.DEFAULTS, newDoor({ class = class })), nil, class)
	end
end)

T.test('résistance : cumul, classes, usure des enfoncements passés', function()
	local function solo(category)
		newEnv()
		local door = newDoor()
		return timeToYield(door, { newZombie(door, category) })
	end
	local normal, tank, sprinter = solo('normal'), solo('tank'), solo('sprinter')
	T.assertTrue(normal > 9 and normal < 14, 'classique ' .. normal)
	T.assertTrue(tank < normal / 3, 'tank ' .. tank)
	T.assertTrue(sprinter > normal * 1.4, 'sprinter ' .. sprinter)
	newEnv()
	local door = newDoor()
	local group = {}
	for i = 1, 4 do group[i] = newZombie(door) end
	local four = timeToYield(door, group)
	T.assertTrue(four < normal / 3, 'quatre ensemble ' .. four)
	T.assertEqual(barricade.doorPoints(config.barricade, { bashes = 0 }), 120)
	T.assertNear(barricade.doorPoints(config.barricade, { bashes = 1 }), 72, 1e-6)
end)

T.test('à plusieurs : chaque coup porte plus fort, ceux qui poussent derrière comptent', function()
	local function time(cfg, hitters, waiting)
		newEnv(cfg)
		local door = newDoor()
		local group = {}
		for _ = 1, hitters do group[#group + 1] = newZombie(door) end
		for _ = 1, waiting or 0 do group[#group + 1] = newZombie(door, 'normal', 40) end
		return timeToYield(door, group)
	end
	local off = { crowdBonus = 0 }
	T.assertNear(time(nil, 1), time(off, 1), 0.05, 'seul : inchangé')
	for _, n in ipairs({ 2, 3, 5 }) do
		T.assertTrue(time(nil, n) < time(off, n) * 0.85, n .. ' zombies')
	end
	T.assertTrue(time(nil, 2, 3) < time(off, 2, 3) * 0.65, 'deux qui frappent, trois derrière')
	T.assertNear(time(nil, 5), time(nil, 2, 3) * 2 / 5, 0.6, 'même force par coup')
	T.assertNear(time(nil, 8), time({ crowdBonus = 9 }, 8), 0.05, 'plafonné à crowdMax')
end)

T.test('elle cède par door:interactDoorBash, dégâts limités pendant ce seul appel', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door, 'tank')
	T.assertTrue(timeToYield(door, { z }) ~= nil)
	T.assertEqual(z.actor.bashDamage, 20)
	T.assertEqual(rawget(door, 'bashDamage'), nil, 'valeur du jeu rendue')
	run(0.5, { z })
	T.assertFalse(env.module:meet(z.actor, door), 'porte ouverte : passage libre')
	T.assertFalse(env.module:isHolding(z.actor))
end)

T.test('délai maximal : la porte cède même contre un seul sprinter et trois planches', function()
	newEnv()
	local door = newDoor()
	env.selector.doorController.currentDoor = door
	for _ = 1, 3 do
		run(1)
		T.assertTrue(press())
	end
	local t = timeToYield(door, { newZombie(door, 'sprinter') })
	T.assertTrue(t ~= nil and t <= 41, 'cédée en ' .. tostring(t))
end)

T.test('trop loin pour frapper : porte rendue au jeu, sans rester « retenu »', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door, 'normal', 40)
	run(4, { z })
	T.assertTrue(z.actor.held)
	T.assertTrue(env.module:isHolding(z.actor))
	run(2, { z })
	T.assertFalse(z.actor.held, 'le jeu ouvre la porte')
	T.assertFalse(env.module:isHolding(z.actor), 'le débloqueur reprend la main')
end)

T.test('enfoncement refusé par le jeu : porte rendue, erreur au journal', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door, 'tank')
	z.actor.brokenBash = true
	run(6, { z })
	T.assertFalse(z.actor.held)
	T.assertTrue(table.concat(env.logs, '\n'):find('enfoncement refusé', 1, true) ~= nil)
	T.assertFalse(env.module:getState().failed, 'la nouveauté continue ailleurs')
end)

T.test('zombie calme au repos, hors mission : il frappe la porte, sans l\'ouvrir', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door)
	z.senses = true
	run(1, { z })
	T.assertTrue(z.actor.held)
	T.assertTrue(z.actor.hits > 0)
	T.assertFalse(door.opened)
end)

T.test('hurleur : seul il use une porte libre, jamais une barricade', function()
	newEnv()
	local door = newDoor()
	local lone = newZombie(door, 'screamer')
	T.assertTrue(timeToYield(door, { lone }, 45) ~= nil, 'il n\'y reste pas planté')

	newEnv()
	door = newDoor()
	lone = newZombie(door, 'screamer')
	lone.actor.canPerformMelee = function() return false end
	run(DT, {}, { player = { getCenter = function() return 150, 0 end } })
	env.selector.doorController.currentDoor = door
	T.assertTrue(press())
	env.selector.doorController.currentDoor = nil
	run(20, { lone })
	T.assertTrue(lone.actor.held, 'une planche le retient au-delà de noStrikeMax')
	T.assertEqual(env.module:planksOn(door), 1, 'planche intacte')
	local breaker = newZombie(door)
	run(1, { lone, breaker })
	T.assertTrue(breaker.actor.held, 'son attente ne fait pas ouvrir la porte aux autres')
	T.assertTrue(timeToYield(door, { lone, breaker }) ~= nil)
	T.assertEqual(lone.actor.hits, 0)
end)

T.test('coups vers le joueur à travers la porte : comptés ; dos à la porte : non', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door)
	z.actor.performMelee = function() return false end
	z.actor.getViewAngleRad = function(self) return self.back and math.pi or 0 end
	z.actor.back = true
	for _ = 1, 3 do
		z.actor.melee, z.actor.cooldown = true, 0.5
		run(0.9, { z })
	end
	T.assertEqual(env.module:getState().strikes, 0)
	z.actor.back = false
	z.actor.melee, z.actor.cooldown = true, 0.5
	run(0.9, { z })
	T.assertEqual(env.module:getState().strikes, 1)
end)

T.test('zombie apparu contre la porte : retenu dès la première image', function()
	newEnv()
	run(0.1)
	local z = newZombie(newDoor())
	run(DT, { z })
	T.assertTrue(z.actor.held)
end)

T.test('mort, assommé ou parti : il ne compte plus', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door)
	run(2, { z })
	local before = env.module:getState().strikes
	T.assertTrue(before > 0)
	z.actor.dead = true
	run(3, { z })
	T.assertTrue(env.module:getState().strikes <= before + 1)
end)

T.test('coût : aucune porte lue sans zombie ni joueur devant', function()
	newEnv()
	local door, reads = newDoor(), 0
	local watched = setmetatable({}, { __index = function(_, key) reads = reads + 1 return door[key] end })
	local z = newZombie(nil)
	run(5, { z })
	T.assertEqual(reads, 0)
	z.actor.door = watched
	run(1, { z })
	T.assertTrue(reads > 0)
	T.assertEqual(#env.module:getState().live, 1)
end)

T.test('sans mise à jour du module, plus aucun zombie n\'est retenu', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door)
	run(1, { z })
	T.assertTrue(z.actor.held)
	for _ = 1, 2100 do z.actor.last = z.actor:scanForDoorInPath() end
	T.assertTrue(z.actor.last == door)
end)

-- ---------------------------------------------------------------------------
-- Planches
-- ---------------------------------------------------------------------------
T.test('poser : stock, délai entre deux, maximum par porte, son', function()
	newEnv()
	local door = newDoor()
	run(DT)
	T.assertFalse(press(), 'pas de porte à portée')
	env.selector.doorController.currentDoor = door
	T.assertTrue(press())
	T.assertTrue(press(), 'touche prise pendant le délai')
	T.assertEqual(env.module:planksOn(door), 1, 'mais une seule planche')
	run(0.8) press() run(0.8) press() run(0.8)
	T.assertEqual(env.module:planksOn(door), 3)
	T.assertFalse(press(), 'maximum atteint : touche laissée au jeu')
	T.assertEqual(env.module:getState().planks, 1)
	T.assertEqual(env.sounds[1].name, 'door_interact_blocked')
	local other = newDoor({ x = 300 })
	env.selector.doorController.currentDoor = other
	T.assertTrue(press())
	run(0.8)
	T.assertFalse(press(), 'plus de planches')
	T.assertEqual(env.module:planksOn(other), 1)
end)

T.test('touche : priorité au jeu, commandes coupées et porte ouverte respectées', function()
	newEnv()
	local door = newDoor()
	run(DT)
	env.selector.doorController.currentDoor = door
	env.taken = true
	T.assertTrue(press())
	T.assertEqual(env.module:planksOn(door), 0, 'le jeu avait un objet à prendre')
	env.taken, env.locked = false, true
	T.assertFalse(press())
	env.locked = nil
	T.assertFalse(env.selector:attemptInteract({ PLAYER = true }, 2), 'interaction secondaire')
	door.opened = true
	T.assertFalse(press())
	T.assertEqual(env.module:planksOn(door), 0)
end)

T.test('planches brisées une par une, puis la porte', function()
	newEnv()
	local door = newDoor()
	run(DT)
	env.selector.doorController.currentDoor = door
	press() run(0.8) press()
	local z = newZombie(door, 'tank')
	run(1.5, { z })
	T.assertEqual(env.module:planksOn(door), 1)
	T.assertEqual(door.bashes, 0)
	T.assertTrue(timeToYield(door, { z }) ~= nil)
	T.assertEqual(env.module:planksOn(door), 0)
end)

T.test('ouverte par le joueur : planches rendues ; enfoncée ou ouverte par un autre : perdues', function()
	for _, case in ipairs({ { player = true, left = 4 }, { player = true, bashing = true, left = 3 }, { left = 3 } }) do
		newEnv()
		local door = newDoor()
		run(DT)
		env.selector.doorController.currentDoor = door
		press()
		T.assertEqual(env.module:getState().planks, 3)
		door.moving, door.openerPlayer, door.bashing = true, case.player, case.bashing
		run(0.1)
		T.assertEqual(env.module:planksOn(door), 0)
		T.assertEqual(env.module:getState().planks, case.left)
	end
end)

T.test('gains : par vague dès la deuxième, par morts sans vagues, plafond', function()
	newEnv()
	run(0.1, {}, { wave = 0 })
	run(0.1, {}, { wave = 1 })
	T.assertEqual(env.module:getState().planks, 4)
	run(0.1, {}, { wave = 2 })
	T.assertEqual(env.module:getState().planks, 6)
	T.assertEqual(env.planks[1][1], 2)
	for _ = 1, 12 do env.module:onKill() end
	T.assertEqual(env.module:getState().planks, 6, 'avec des vagues, les morts ne donnent rien')
	run(0.1, {}, { wave = 5 })
	T.assertEqual(env.module:getState().planks, 8, 'plafond')
	newEnv()
	run(DT)
	for _ = 1, 5 do env.module:onKill() end
	T.assertEqual(env.module:getState().planks, 4)
	env.module:onKill()
	T.assertEqual(env.module:getState().planks, 5)
end)

T.test('aide : au bon endroit, à jour, retirée sans objet', function()
	newEnv()
	local door = newDoor()
	run(DT)
	T.assertEqual(#env.prompts, 0)
	env.selector.doorController.currentDoor = door
	run(0.5)
	T.assertEqual(#env.prompts, 1, 'un seul élément')
	local prompt = env.prompts[1]
	T.assertEqual(prompt.class, 'HUDKeyPrompt')
	T.assertEqual(prompt.command, 'interact')
	T.assertTrue(prompt.object == door)
	T.assertEqual(prompt.text, '0/3 (4)')
	press() run(0.1)
	T.assertEqual(prompt.text, '1/3 (3)')
	door.opened = true
	run(0.1)
	T.assertFalse(prompt.valid)
	door.opened = false
	run(0.1)
	T.assertEqual(#env.prompts, 2)
	env.prompts[2].valid = false -- le jeu a vidé son interface
	run(0.1)
	T.assertEqual(#env.prompts, 3)
end)

local function newGraphics()
	local g = { depth = 0, rects = {}, alpha = nil }
	function g.push() g.depth = g.depth + 1 end
	function g.pop() g.depth = g.depth - 1 end
	function g.translate() if g.broken then error('dessin cassé') end end
	function g.rotate() end
	function g.setColor(r, gr, b, a) g.alpha = a end
	function g.rectangle() g.rects[#g.rects + 1] = g.alpha end
	function g.setShader(shader) g.shader = shader end
	function g.getShader() return 'jeu' end
	function g.setBlendMode() end
	return g
end

T.test('aide : sous « Ouvrir », d une hauteur de pastille, sans la chevaucher', function()
	newEnv()
	env.deps._S = function(v) return v * 1.5 end
	env.selector.doorController.getDoorUIElements = function() return { h = 30 } end
	env.module:configure(nil, env.deps)
	env.selector.doorController.currentDoor = newDoor()
	local prompt
	run(DT)
	prompt = env.prompts[1]
	T.assertEqual(prompt.x, -12, 'même colonne que « Ouvrir »')
	T.assertEqual(prompt.y, 39, '16 + 30 / 1,5 + 3')
end)

T.test('dessin : images des planches, dans la largeur de la porte', function()
	newEnv()
	local g = newGraphics()
	g.images = {}
	function g.draw(texture, quad, x, y) g.images[#g.images + 1] = { quad, x, y } end
	env.deps.love = { graphics = g }
	local quads = {}
	for i = 1, 3 do quads['ds_plank_' .. i] = { texture = 'planche', quad = i } end
	env.deps.quadLoader = { allQuads = quads }
	env.module:configure(nil, env.deps)
	env.selector.doorController.currentDoor = newDoor()
	run(DT)
	for _ = 1, 3 do press() run(1) end
	T.assertTrue(env.module:drawFrame(false))
	T.assertEqual(#g.images, 3)
	T.assertEqual(#g.rects, 0)
	for i, image in ipairs(g.images) do
		T.assertEqual(image[1], i)
		T.assertEqual(image[2], -24, 'largeur d une porte : 48')
	end
end)

T.test('textes des barricades : toutes les langues du jeu, mêmes paramètres', function()
	local texts = {}
	_G.translation = { defaultTexts = setmetatable({}, { __index = function() return true end }),
		addBulk = function(language, bulk) texts[language] = bulk end }
	dofile('../../files/localization/barricade.lua')
	_G.translation = nil
	for _, lang in ipairs({ 'ger', 'spa', 'ptbr', 'pl', 'ru', 'tr', 'cns', 'cn', 'jp', 'kr' }) do
		T.assertTrue(#string.format(texts[lang].ds_barricade_prompt, 1, 3, 4) > 0, lang)
		T.assertTrue(#string.format(texts[lang].ds_barricade_planks, 2, 6) > 0, lang)
	end
end)

-- ---------------------------------------------------------------------------
-- Dessin
-- ---------------------------------------------------------------------------
T.test('dessin : sous le noir en pleine lumière, trace pâle dessus et proche', function()
	newEnv()
	local g = newGraphics()
	env.deps.love = { graphics = g }
	env.module:configure(nil, env.deps)
	local door = newDoor()
	run(DT)
	local priorities = {}
	for _, priority in pairs(env.objects) do priorities[#priorities + 1] = priority end
	table.sort(priorities)
	T.assertEqual(#priorities, 2)
	T.assertTrue(priorities[1] < 1000005.5 and priorities[2] > 1000005.5 and priorities[2] < 1000006)
	T.assertFalse(env.module:drawFrame(false), 'rien à dessiner')
	env.selector.doorController.currentDoor = door
	press()
	T.assertTrue(env.module:drawFrame(false))
	T.assertEqual(g.depth, 0)
	T.assertEqual(g.shader, 'jeu', 'shader du jeu rendu')
	T.assertEqual(g.rects[1], 255)
	T.assertFalse(env.module:drawFrame(true), 'sans le noir : pas de trace')
	local player = { getCenter = function() return 200, 0 end }
	run(DT, {}, { dark = true, player = player })
	T.assertTrue(env.module:drawFrame(true))
	player.getCenter = function() return 900, 0 end
	run(DT, {}, { dark = true, player = player })
	T.assertFalse(env.module:drawFrame(true), 'trop loin')
	env.scene = true
	T.assertFalse(env.module:drawFrame(false), 'cinématique')
end)

T.test('dessin en panne : pile rendue, portes toujours résistantes', function()
	newEnv()
	local g = newGraphics()
	env.deps.love = { graphics = g }
	env.module:configure(nil, env.deps)
	local door = newDoor()
	run(DT)
	env.selector.doorController.currentDoor = door
	press()
	g.broken = true
	T.assertFalse(env.module:drawFrame(false))
	T.assertEqual(g.depth, 0)
	local z = newZombie(door)
	run(1, { z })
	T.assertTrue(z.actor.held)
	T.assertFalse(env.module:getState().failed)
end)

-- ---------------------------------------------------------------------------
-- Pannes et remise à zéro
-- ---------------------------------------------------------------------------
T.test('son ou rendu absents : la porte résiste quand même', function()
	newEnv()
	env.brokenSound, env.brokenRenderer = true, true
	local door = newDoor()
	local z = newZombie(door)
	T.assertTrue(timeToYield(door, { z }) ~= nil)
	T.assertEqual(next(env.objects), nil)
end)

T.test('panne : le module s\'arrête seul, touche et zombies rendus au jeu', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door)
	run(1, { z })
	z.actor.performMelee = function() error('coup cassé') end
	run(2, { z })
	T.assertTrue(env.module:getState().failed)
	T.assertFalse(z.actor.held)
	T.assertTrue(env.selector.attemptInteract == env.original)
	T.assertFalse(env.module:isHolding(z.actor))
	T.assertTrue(table.concat(env.logs, '\n'):find('coup cassé', 1, true) ~= nil)
	env.module:reset()
	z.actor.performMelee = function() end
	run(1, { z })
	T.assertTrue(z.actor.held, 'nouvelle partie : la nouveauté repart')
end)

T.test('remise à zéro : planches, usure, aide, dessin et touche', function()
	newEnv()
	local door = newDoor()
	run(DT)
	env.selector.doorController.currentDoor = door
	press() run(0.1)
	T.assertTrue(env.prompts[1].valid)
	env.module:reset()
	env.module:reset()
	T.assertFalse(env.prompts[1].valid)
	T.assertEqual(next(env.objects), nil)
	T.assertTrue(env.selector.attemptInteract == env.original)
	T.assertEqual(env.module:planksOn(door), 0)
	T.assertEqual(env.module:getState().planks, 4)
	local z = newZombie(door)
	z.actor.held = z.actor:scanForDoorInPath() == nil
	T.assertFalse(z.actor.held, 'arrêté : porte du jeu')
end)

-- ---------------------------------------------------------------------------
-- Câblage du contrôleur
-- ---------------------------------------------------------------------------
local function wire(features)
	newEnv()
	for _, name in ipairs({ 'objectSelector', 'priorityRenderer', 'gui', 'keyBinding', 'playerActor',
		'cutscene', 'sound' }) do _G[name] = env.deps[name] end
	_G.game = { MAIN_FRAMEBUFFER_PRIORITY = 1000000, addHUDElement = function() end, worldObject = {},
		difficulty = {} }
	_G.getPlayerActor = function() return { getCenter = function() return 0, 0 end } end
	audio_director.play, audio_director.playAt = function() end, function() end
	audio_director.setTankLayer = function() end
	horde_ai.glueSetPlayerSlow = function() end
	hud.restoreOverlay, hud.gameOver = function() end, function() end
	env.messages = {}
	hud.message = function(text) env.messages[#env.messages + 1] = text end
	barricade.get():reset()
	controller.features = features
	controller.currentWorldObj, controller.barricade = _G.game.worldObject, nil
	controller.director, controller.zombies, controller.horde = nil, {}, nil
	controller.playerDead, controller.gameTime = false, 0
end

T.test('contrôleur : avec Zombie seulement, retiré à la fin du mode et à la mort', function()
	wire({ waves = true, night = true })
	controller:updateBarricades(DT)
	T.assertEqual(controller.barricade, nil)
	wire({ zombie = true })
	controller:updateBarricades(DT)
	local module = controller.barricade
	T.assertTrue(module ~= nil and module:getState().active)
	T.assertTrue(_G.objectSelector.attemptInteract ~= env.original)
	controller:onPlayerDeath()
	T.assertFalse(module:getState().active, 'mort : aide et touche retirées')
	T.assertTrue(_G.objectSelector.attemptInteract == env.original)
	controller.playerDead = false
	controller:updateBarricades(DT)
	T.assertTrue(module:getState().active)
	controller:teardownMode()
	T.assertEqual(controller.barricade, nil)
	T.assertFalse(module:getState().active)
	T.assertEqual(next(env.objects), nil)
end)

T.test('contrôleur : morts comptées, retenu = pas bloqué, avant les coups au joueur', function()
	wire({ zombie = true })
	controller:updateBarricades(DT)
	for _ = 1, 6 do controller:notifyZombieKilled({ category = 'normal', converted = true }) end
	T.assertEqual(controller.barricade:getState().planks, 5)
	T.assertEqual(#env.messages, 1)
	local door = newDoor()
	local z = newZombie(door)
	controller.zombies = { z }
	for _ = 1, 60 do
		controller:updateBarricades(DT)
		z.actor:scanForDoorInPath()
	end
	T.assertTrue(controller.barricade:isHolding(z.actor))
	local forgotten, updated = 0, 0
	controller.aiTracker = { forget = function() forgotten = forgotten + 1 end,
		update = function() updated = updated + 1 end }
	controller:updateStuckZombies()
	controller.aiTracker = nil
	T.assertEqual(forgotten, 1)
	T.assertEqual(updated, 0)
	local file = assert(io.open('../../files/scripts/controller.lua'))
	local source = file:read('*a')
	file:close()
	local calls = select(2, source:gsub('self:updateBarricades%(dt%)[^\n]*\n[^\n]*\n?[^\n]*updateZombieMelee', ''))
	T.assertEqual(calls, 2, 'les deux boucles : avec et sans vagues')
	controller:teardownMode()
end)

T.test('textes français et anglais', function()
	for _, lang in ipairs({ 'fr', 'en' }) do
		local file = assert(io.open('../../files/localization/' .. lang .. '.lua'))
		local source = file:read('*a')
		file:close()
		local prompt = source:match('ds_barricade_prompt = "([^"]+)"')
		local planks = source:match('ds_barricade_planks = "([^"]+)"')
		T.assertTrue(#string.format(prompt, 1, 3, 4) > 0)
		T.assertTrue(#string.format(planks, 2, 6) > 0)
	end
end)

T.test('les planches sont du côté de celui qui cloue', function()
	local barricade = require('scripts/barricade')
	local door = { x = 100, y = 0, body = { getAngle = function() return math.pi / 2 end } }
	-- porte verticale : la normale locale pointe vers -x
	T.assertEqual(barricade.plankOffset(door, 60, 0), barricade.PLANK_DEPTH)
	T.assertEqual(barricade.plankOffset(door, 140, 0), -barricade.PLANK_DEPTH)
	door.body.getWorldCenter = function() return 95, 0 end -- panneau décalé de 5 px
	T.assertNear(barricade.plankOffset(door, 60, 0), 5 + barricade.PLANK_DEPTH, 1e-6)
end)

T.test('missions de campagne : au repos aucune porte, ouverte ni frappée', function()
	newEnv({ enabled = true })
	env.module:reset()
	local door = newDoor()
	local z = newZombie(door)
	z.senses = true
	run(1, { z }, { stayOut = true })
	T.assertTrue(z.actor.held)
	T.assertEqual(z.actor.hits, 0)
	run(1, { z }, {})
	T.assertTrue(z.actor.held and z.actor.hits > 0, 'ailleurs : il la frappe')
end)

T.test('porte verrouillée : un tank la force, un zombie ordinaire met bien plus longtemps', function()
	local times = {}
	for i, category in ipairs({ 'tank', 'normal' }) do
		newEnv()
		local door = newDoor({ locked = true })
		door.setLocked = function(self, value) self.locked = value end
		times[i] = timeToYield(door, { newZombie(door, category) })
		T.assertTrue(times[i] ~= nil, category .. ' : elle cède')
		T.assertFalse(door.locked, category .. ' : verrou sauté')
	end
	T.assertTrue(times[1] < times[2], 'le tank va plus vite')
end)

local function withState(z, id)
	z.senses = true
	z.actor.getState = function() return { id = id } end
	return z
end

T.test('zombie calme : au repos il ne frappe pas, en route vers quelque chose il frappe', function()
	for _, case in ipairs({ { locked = false, stayOut = true }, { locked = true, stayOut = true },
		{ locked = true, stayOut = false } }) do
		newEnv()
		local door = newDoor({ locked = case.locked })
		local resting = withState(newZombie(door), 'goon_idle')
		run(2, { resting }, { stayOut = case.stayOut })
		T.assertEqual(resting.actor.hits, 0)
		local searching = withState(newZombie(door), 'goon_suspicion')
		run(2, { searching }, { stayOut = case.stayOut })
		T.assertTrue(searching.actor.held)
		T.assertTrue(searching.actor.hits > 0, 'il frappe au lieu de rester figé')
	end
end)

T.test('traque : il force tout, sauf les portes qui font le trajet d\'ANTIDOTE et de SOURDINE', function()
	for _, case in ipairs({ { {}, false, true }, { { key = 'office' }, false, true },
		{ { unbreakableWhenLocked = true }, false, true }, { {}, true, false } }) do
		newEnv({ maxBlows = 3 })
		local door = newDoor({ locked = true, id = 'door_u_7' })
		for k, v in pairs(case[1]) do door[k] = v end
		local z = withState(newZombie(door), 'goon_alert')
		z.stalk, z.probe = {}, { x = 250, y = 0 }
		run(20, { z }, { story = true, stayOut = not case[2], sealed = case[2], mapID = 'iv2_map15' })
		T.assertEqual(door.bashes, case[3] and 1 or 0)
		if not case[3] then T.assertEqual(z.actor.hits, 0, 'il ne s\'y acharne pas') end
	end
end)

T.test('sans chemin à travers un verrou : le chasseur va à la porte et la frappe', function()
	newEnv()
	local door = newDoor({ locked = true }) -- panneau vertical en x = 100
	local z = newZombie(nil, 'normal', 0) -- aucune porte rencontrée : pas de chemin
	local ctx = { doors = { door }, player = { getCenter = function() return 250, 0 end } }
	run(2.5, { z }, ctx)
	T.assertTrue(z.doorGoal ~= nil, 'envoyé à la porte')
	T.assertNear(z.doorGoal.x, 80, 1e-6, 'de son côté du panneau')
	T.assertEqual(z.actor.hits, 0, 'pas de coup à distance')
	z.actor.x = z.doorGoal.x
	run(20, { z }, ctx)
	T.assertTrue(z.actor.hits > 10, 'il frappe : ' .. z.actor.hits)
	T.assertEqual(door.bashes, 0)
	door.locked, door.opened = false, true
	run(1, { z }, ctx)
	T.assertEqual(z.doorGoal, nil, 'route ouverte : il reprend sa chasse')
end)

T.test('sans chemin : ni porte ouverte, ni porte hors du passage, ni zombie calme', function()
	local ctx
	local function goal(fields, calm, playerX)
		newEnv()
		local z = newZombie(nil, 'normal', 0)
		z.senses = calm
		ctx = { doors = { newDoor(fields) },
			player = { getCenter = function() return playerX or 250, 0 end } }
		run(3, { z }, ctx)
		return z.doorGoal
	end
	T.assertEqual(goal({}), nil, 'non verrouillée')
	-- un battant ouvert rangé le long du passage ne gêne pas ; en travers, il y va
	T.assertEqual(goal({ locked = true, opened = true,
		body = { getAngle = function() return 0 end } , y = 40 }), nil, 'ouverte, hors du passage')
	T.assertTrue(goal({ opened = true }) ~= nil, 'ouverte en travers')
	T.assertEqual(goal({ locked = true }, true), nil, 'calme')
	T.assertEqual(goal({ locked = true }, nil, -250), nil, 'joueur du même côté')
	T.assertEqual(goal({ locked = true, x = 900 }), nil, 'trop loin')
	T.assertTrue(goal({ locked = true }) ~= nil)
end)

T.test('porte visée : le contrôleur y envoie le zombie, pas vers le joueur', function()
	local glue = horde_ai.glueSetDestCached
	local sent
	horde_ai.glueSetDestCached = function(_, x, y) sent = { x, y } return true, true end
	local self = setmetatable({ ensureHorde = function() return { chaseTarget = function(_, _, x, y) return x, y end } end,
		isDormantZombie = function() return false end }, { __index = controller })
	self:reassertDirectChase({ actor = {}, doorGoal = { x = 80, y = 0 } }, 250, 0)
	horde_ai.glueSetDestCached = glue
	T.assertEqual(sent[1], 80)
end)

T.test('porte à carte : elle cède, plus tard qu\'une porte verrouillée ; garage : ouvert', function()
	local times = {}
	for i, props in ipairs({ { locked = true }, { class = 'keycard_door' } }) do
		newEnv()
		local door = newDoor(props)
		door.setLocked = function(self, value) self.locked = value end
		times[i] = timeToYield(door, { newZombie(door, 'tank') })
		T.assertTrue(times[i] ~= nil)
	end
	T.assertTrue(times[1] < times[2])
	newEnv()
	local garage = newDoor({ class = 'door_garage' })
	garage.makeOpened = function(self) self.opened = true end
	local z = newZombie(garage, 'tank')
	run(30, { z })
	T.assertTrue(garage.opened, 'garage forcé')
end)

T.test('doute : il frappe jusqu\'à ce qu\'elle cède, dans les deux modes et sans chemin', function()
	for _, stayOut in ipairs({ true, false }) do
		newEnv()
		local door = newDoor()
		local z = withState(newZombie(door), 'goon_suspicion')
		run(1, { z }, { stayOut = stayOut })
		T.assertTrue(z.actor.held)
		-- Le jeu a fini le chemin (regard autour) : la porte n'est plus demandée.
		z.actor.getState = function() return { id = 'goon_look_around' } end
		z.actor.door = nil
		run(20, { z }, { stayOut = stayOut })
		T.assertEqual(door.bashes, 1, 'la porte a cédé')
	end
	newEnv()
	local door = newDoor()
	local z = withState(newZombie(door), 'goon_idle_interacting')
	run(1, { z })
	T.assertTrue(z.actor.held, 'au repos aussi : jamais ouverte')
end)

T.test('doute devant un verrou : il contourne s\'il a un chemin, sinon il va la frapper', function()
	local glue, sent = horde_ai.glueSetDestCached, nil
	horde_ai.glueSetDestCached = function(npc, x, y) sent = { x, y } return true, true end
	local ok, err = pcall(function()
		newEnv()
		local door = newDoor({ locked = true })
		local z = withState(newZombie(nil, 'normal', 0), 'goon_look_around')
		z.actor.__dsHeard = { x = 200, y = 0, at = 0 }
		local path = { 1 }
		z.actor.getPath = function() return path end
		local ctx = { doors = { door }, now = 1, player = { getCenter = function() return -500, 0 end } }
		run(4, { z }, ctx)
		T.assertEqual(sent, nil, 'un chemin : il le suit')
		path = nil
		run(4, { z }, ctx)
		T.assertNear(sent[1], 80, 1e-6, 'envoyé contre le panneau')
		z.actor.x = 80
		run(20, { z }, ctx)
		T.assertTrue(z.actor.hits > 10, 'il frappe : ' .. z.actor.hits)
		T.assertEqual(door.bashes, 0)
		z.actor.getState = function() return { id = 'goon_idle' } end
		run(4, { z }, ctx)
		local hits = z.actor.hits
		run(4, { z }, ctx)
		T.assertEqual(z.actor.hits, hits, 'le doute passé, il la laisse')
	end)
	horde_ai.glueSetDestCached = glue
	assert(ok, err)
end)

T.test('cible de son côté : il quitte la porte et son regard est libre', function()
	newEnv()
	local door = newDoor()
	local z = newZombie(door)
	run(1, { z }, { player = { getCenter = function() return 250, 0 end } })
	T.assertNear(math.cos(math.rad(z.actor.__dsDoorAim)), 1, 1e-6, 'tourné vers le panneau')
	run(0.1, { z }, { player = { getCenter = function() return 40, 0 end } })
	T.assertEqual(z.actor.__dsDoorAim, nil)
end)

T.test('trois coups au plus pour toute porte, un seul pour un gros', function()
	for _, case in ipairs({ { 'normal', 3 }, { 'sprinter', 3 }, { 'tank', 1 } }) do
		for _, fields in ipairs({ {}, { locked = true }, { class = 'keycard_door' } }) do
			newEnv({ maxBlows = 3, blows = { tank = 1 } })
			local door = newDoor(fields)
			local z = newZombie(door, case[1])
			timeToYield(door, { z }, 20)
			T.assertEqual(door.bashes, 1, case[1])
			T.assertEqual(env.module:getState().strikes, case[2], case[1])
		end
	end
end)

T.run()
os.exit(T.failCount == 0 and 0 or 1)
