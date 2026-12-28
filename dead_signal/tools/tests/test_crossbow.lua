-- DEAD SIGNAL — l'arbalète (scripts/crossbow.lua) avec le vrai code d'armes du jeu.
-- Sans _reference/game_extracted, le test est sauté.
local DIR = (arg[0]:match('^(.*)/') or '.') .. '/'
local ROOT = DIR .. '../../../_reference/game_extracted/'
local MOD = DIR .. '../../files/'
local probe = io.open(ROOT .. 'game/weapons/weapon.lua', 'rb')
if not probe then print('SAUTE : code du jeu absent') os.exit(0) end
probe:close()

local meta = {}
local function inert(n) return setmetatable({ __name = n }, meta) end
function meta.__index(t, k)
	if type(k) == 'number' then return nil end
	local v = inert((rawget(t, '__name') or '') .. '.' .. tostring(k)); rawset(t, k, v); return v
end
function meta.__call() return inert('call') end
for _, op in ipairs({ '__add', '__sub', '__mul', '__div', '__unm', '__mod', '__pow' }) do
	meta[op] = function() return 0 end
end
meta.__lt = function() return false end
meta.__le = meta.__lt
meta.__concat = function() return '' end

local env = {}
setmetatable(env, { __index = function(t, k)
	local v = _G[k]
	if v == nil then v = inert(k); rawset(t, k, v) end
	return v
end })
env._G = env
local cmt = {}
function cmt.__mul(c) return c end
cmt.__add, cmt.__sub, cmt.__div = cmt.__mul, cmt.__mul, cmt.__mul
cmt.__index = { unpack = function(c) return c.r, c.g, c.b, c.a end,
	duplicate = function(c) return env.color(c.r, c.g, c.b, c.a) end, lerp = function() end }
env.color = function(r, g, b, a) return setmetatable({ r = r, g = g, b = b, a = a or 255 }, cmt) end
env._T = function(_, f) return f end
env.print = function() end
env._format = function() return '' end
env._format2 = env._format
local function num(f) return function(...)
	local t = {}
	for i = 1, select('#', ...) do local v = select(i, ...) t[i] = type(v) == 'number' and v or 0 end
	return f(unpack(t))
end end
env.math = setmetatable({ max = num(math.max), min = num(math.min), ceil = num(math.ceil),
	floor = num(math.floor), rad = num(math.rad), sin = num(math.sin), cos = num(math.cos),
	tau = 2 * math.pi, hpi = math.pi / 2, randomf = function(a) return a end,
	dist = function() return 0 end, magnitude = function() return 0 end,
	approach = function(a) return a end, clamp = function(v) return v end,
	round = function(v) return v end }, { __index = math })
env.table = setmetatable({ clear = function(t) for k in pairs(t) do t[k] = nil end end,
	clearArray = function(t) for i = #t, 1, -1 do t[i] = nil end end, removeObject = function() end,
	find = function() end, copy = function(t) return t end }, { __index = table })
env.string = setmetatable({ replaceAllCharacters = function(s) return s end, comma = tostring,
	easyformatbykeys = function(s) return s end }, { __index = string })
local function chunk(path) local f = assert(loadfile(path)) setfenv(f, env) return f() end
env.require = function(n)
	local f = loadfile(ROOT .. n .. '.lua')
	if f then setfenv(f, env) return f() end
	if n:match('^localization/') or n:match('^scripts/') then return chunk(MOD .. n .. '.lua') end
	return inert(n)
end
env.require('game/weapons/weapon')

-- Ce que le jeu fournit à côté des armes, réduit à ce que le mod utilise.
local languages, classes, parsed, loadout, locked = {}, {}, {}, {}, {}
env.translation = { addBulk = function(l, t)
	languages[l] = languages[l] or {}
	for k, v in pairs(t) do languages[l][k] = v end
end }
env.spritesheetParser = { parse = function(_, p) parsed[#parsed + 1] = p end }
env.objects = { registerNew = function(c, base) classes[c.class] = { c, base } end,
	categorize = function() end }
env.game = { EVENTS = { RESET_STARTED = 1, GAME_UNLOADED = 2 }, worldObject = {},
	-- Comme dans le jeu : intravenous2 hérite de la liste de base (la même table) et
	-- addLoadoutWeapon ne vérifie pas les doublons.
	getCampaignData = function(name)
		return { addLoadoutWeapon = function(_, kind, id)
				loadout[kind] = loadout[kind] or {}
				table.insert(loadout[kind], id)
			end,
			getLoadoutWeaponList = function() return loadout end,
			addLockedWeapon = function(_, id) locked[name] = id end }
	end }

local bow = chunk(MOD .. 'scripts/crossbow.lua')
local fail = 0
local function check(label, ok)
	if ok then print('ok   ' .. label) else fail = fail + 1 print('ECHEC ' .. label) end
end

check('enregistrement', bow.install())
local w = env.weapons.registeredByID.ds_crossbow
check('arme connue du jeu', w ~= nil)
if not w then os.exit(1) end
check('un seul carreau, pas de chambre', w.magSize == 1 and w.chamberAmount == 0 and w.maxAmmo == 10)
check('tue un goon de 70 PV à toute distance', w.damageMin >= 70 and w.damage > w.damageMin)
check('munition ds_bolt', w.ammoType == 'ds_bolt' or w:getAmmoType() == 'ds_bolt')
check('plus silencieuse que le taser', w.noiseRadius < env.weapons.registeredByID.tazer.noiseRadius)
check('plus lente à recharger que le fusil tranquillisant',
	w.config.player.handling.reload > env.weapons.registeredByID.tranqrifle.config.player.handling.reload)
check('carreau lent, visible', w.bulletSpeed > 800 and w.bulletSpeed < 1800)
check('ni douille ni trait tranquillisant', w.shellOnFire == false and not w.TRANQ and not w.TAZER)
check('pas de succès hérité', w.levelFinishAchievement == nil)
check('rechargement par étapes', w.useStagedReloads == true)
check('classe de projectile', classes.ds_bolt and classes.ds_bolt[2] == 'bullet')
check('planche chargée', parsed[1] == 'textures/weapons/ds_crossbow')
local listed = loadout[env.weapons.TYPES.PRIMARY] or {}
check('proposée une seule fois, liste partagée par les deux campagnes',
	#listed == 1 and listed[1] == 'ds_crossbow')
check('verrouillée à l’achat dans les deux campagnes', locked.base == 'ds_crossbow'
	and locked.intravenous2 == 'ds_crossbow')
local n = 0
for _, t in pairs(languages) do
	if t.WEAPON_DS_CROSSBOW and t.AMMO_DS_BOLT_TRIVIA then n = n + 1 end
end
check('douze langues', n == 12)

-- Ramassage : la réserve pleine laisse le carreau au sol.
local room = 1
local player = { getCenter = function() return 0, 0 end,
	giveAmmo = function(_, id, amount)
		local given = math.min(room, amount)
		room = room - given
		return amount - given, given
	end }
bow.addBolt(5, 0, 0)
bow.addBolt(0, 5, 0)
bow.addBolt(400, 0, 0)
check('un seul ramassé quand il reste une place', bow.pickUp(player) == 1 and #bow.state.bolts == 2)

-- Sur un corps : le carreau suit l'acteur.
bow.clear()
local x = 100
local goon = { getCenter = function() return x, 0 end }
bow.addBolt(102, 0, 0, goon)
x, room = 0, 1
check('récupéré sur le corps déplacé', bow.pickUp(player) == 1)

-- Projectile : il plante un carreau en s'arrêtant, jamais quand il se brise.
local class = classes.ds_bolt[1]
class.baseClass = { setWeapon = function() end }
bow.clear()
local b = setmetatable({ x = 0, y = 0 }, { __index = class })
b:setWeapon(w)
b:setCanSave(true)
check('jamais sauvegardé en vol', b.canSave == false)
b.x = 50
b:onBecomeInactive()
b:onBecomeInactive()
check('un carreau au sol, une seule fois', #bow.state.bolts == 1 and bow.state.bolts[1].x == 46)
b:setWeapon(w)
b.dsBroken = true
b:onBecomeInactive()
check('brisé : rien à ramasser', #bow.state.bolts == 1)

-- Sauvegarde : les carreaux suivent l'arme du joueur, et reviennent au chargement.
local base = env.weapons.registeredByID.base_weapon
local save, load = base.save, base.load
base.save, base.load = function() return { id = 'ds_crossbow' } end, function() end
bow.clear()
bow.addBolt(7, 8, 1)
local saved = w.save({ owner = { PLAYER = true } })
bow.clear()
w.load({}, saved)
check('carreaux sauvegardés puis relus', #bow.state.bolts == 1 and bow.state.bolts[1].x == 7)
base.save, base.load = save, load

-- weapon.lua (adjustWeaponValuesPlayer) calcule sur ces champs : nil = plantage en prenant l'arme.
for _, field in ipairs({ 'spread', 'spreadPerShot', 'spreadPerShotMultiplier', 'spreadDelay', 'spreadDecrease',
	'maxSpreadIncrease', 'focusSpread', 'focusSpreadSpeed', 'spreadVelocityIncrease', 'spreadVelocityMax',
	'lookSpreadReduceSpeed', 'lookSpreadRestoreSpeed', 'lookSpreadAngleMultiplier', 'lookSpreadMax',
	'damage', 'bulletSpeed' }) do
	check('statistique ' .. field, type(bow.STATS[field]) == 'number')
end

-- Accessoires : ceux du système du jeu (weapon.lua et weapon_mod.lua réels).
local mods = env.require('scripts/crossbow_mods')
check('cinq emplacements d’accessoires', w.selectableMods and #w.selectableMods == 5)
check('dix accessoires rangés', w.modCount == #mods.LIST and w.selectableModsMap ~= nil)
local sheet = {}
for line in io.lines(MOD .. 'textures/weapons/ds_crossbow.txt') do
	sheet[line:match('^(%S+)')] = true
end
for _, spec in ipairs(mods.LIST) do
	local mod = env.weapons.registeredModsByID[spec.id]
	check('accessoire ' .. spec.id, mod ~= nil and w.selectableModsMap[spec.id] ~= nil
		and mod.priceText ~= nil and sheet[spec.id] and sheet['hud_' .. spec.id .. '_active']
		and sheet['hud_' .. spec.id .. '_inactive'] and sheet['hud_' .. spec.id .. '_hover']
		and w.modIcons and w.modIcons[spec.id]
		and w.modIcons[spec.id].hover == 'hud_' .. spec.id .. '_hover')
	if spec.slot == 'ds_xbow_string' then
		check('corde détendue ' .. spec.id, sheet[spec.id .. '_empty'])
	end
	if mod then
		-- Pose puis retrait sur une arme : chaque statistique change, puis revient.
		local weapon = setmetatable({ getBase = function() return w end }, { __index = w })
		local before = {}
		for _, value in ipairs(spec.values) do
			weapon[value[1]] = w[value[1]]
			before[value[1]] = w[value[1]]
		end
		weapon.adjustModModifier = function(_, _, _, amount) return amount end
		local instance = env.weapons.initWeaponMod(spec.id)
		instance:applyValues(weapon)
		instance:apply(weapon)
		local changed = true
		for _, value in ipairs(spec.values) do
			changed = changed and type(before[value[1]]) == 'number'
				and weapon[value[1]] ~= before[value[1]]
		end
		check(spec.id .. ' : effet réel', changed and weapon.dsBreakChance == spec.breakChance)
		instance:removeValues(weapon)
		instance:remove(weapon)
		local back = weapon.dsBreakChance == nil
		for _, value in ipairs(spec.values) do
			back = back and math.abs(weapon[value[1]] - before[value[1]]) < 1e-6
		end
		check(spec.id .. ' : retrait propre', back)
	end
end
local reddot = env.weapons.registeredModsByID.ds_xbow_reddot
env.loadoutSelectionMenu = {}
check('payant hors des cartes du mod', reddot:getPrice() == 600)
env.loadoutSelectionMenu = { dsFreeMods = true }
check('offert dans le menu des cartes du mod', reddot:getPrice() == 0)

check('échelle au sol (arbalète posée à terre)', pcall(w.getWorldSpriteScale, w))

-- Sur une vraie arme : pose, remplacement dans un même emplacement, sauvegarde, reprise.
do
	local uid = 0
	env.weapons.grabUID = function() uid = uid + 1 return uid end
	env.weapons.getObjectByID = function() end
	env.weapons.wepObjs = {}
	env.game.worldObject.getShellCasingBuffer = function() return {} end
	env.table.removeObject = function(t, o)
		for i = #t, 1, -1 do if t[i] == o then table.remove(t, i) end end
	end
	env.table.find = function(t, o) for i, v in ipairs(t) do if v == o then return i end end end
	w.prepareMuzzleflashShadows, w.setupBulletBuffer = function() end, function() end
	w.muzzleShadowsTime, w.stopMuzzleLight = 0, function() end
	local ok, err = pcall(function()
		local function put(weapon, id) weapon:addMod(env.weapons.initWeaponMod(id)) end
		local a = env.weapons:instantiate('ds_crossbow')
		put(a, 'ds_xbow_heavy_string')
		put(a, 'ds_xbow_broadhead')
		put(a, 'ds_xbow_dampers')
		check('une seule corde à la fois', #a.mods == 2 and math.abs(a.damage - 114) < 1e-6)
		local b = env.weapons:instantiate('ds_crossbow')
		local saved = a:save()
		check('la sauvegarde ne nomme pas la munition du mod', saved.ammoType == nil
			and saved.ammoTypeSwitch == nil)
		b:load(saved)
		check('munition toujours ds_bolt après reprise', b.ammoType == 'ds_bolt')
		check('accessoires repris de la sauvegarde', #b.mods == 2 and math.abs(b.damage - a.damage) < 1e-6
			and math.abs(b.noiseRadius - a.noiseRadius) < 1e-6 and b.dsBreakChance == 0.4)
		local c = env.weapons:instantiate('ds_crossbow')
		c:load(c:save())
		check('arbalète nue : sauvegarde et reprise', #(c.mods or {}) == 0 and c.damage == w.damage)
	end)
	check('accessoires sur une vraie arme ' .. tostring(err or ''), ok)
end

print(fail == 0 and 'test_crossbow : OK' or ('test_crossbow : ' .. fail .. ' échec(s)'))
os.exit(fail == 0 and 0 or 1)
