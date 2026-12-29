-- DEAD SIGNAL — le verre qui casse, sur le chemin réel : coup d'un infecté -> santé perdue ->
-- usure du masque (gasmask.lua) -> son joué et son volume (gasmask_audio.lua, visor_signs.lua,
-- audio_director.lua). Seul le moteur du jeu est imité.
-- « test_gasmask_glass.lua releve » écrit en plus chaque son joué : ds_test_glass_loudness.py en
-- mesure la force.
package.path = package.path .. ';../../files/?.lua;./?.lua'
local T = require('test_harness')
local releve = arg and arg[1] == 'releve'

local logged = {}
package.loaded['scripts/log'] = { write = function(text) logged[#logged + 1] = text end }
package.loaded['scripts/hud'] = { message = function() end }
package.loaded['scripts/global_mode'] = { reachablePoints = function() return {} end }
package.loaded['scripts/scavenge'] = { lockedDoors = function() return {} end,
	blocker = function() return function() return false end end }
package.loaded['scripts/gasmask_view'] = { set = function() end, attach = function() end, stop = function() end }
package.loaded['scripts/intro'] = { isOpen = function() return false end }
local biteState
package.loaded['scripts/bite'] = { getState = function() return biteState end }
package.loaded['scripts/shove'] = { getState = function() return nil end }

-- Le moteur audio : ce qui est enregistré est chargé, ce qui est joué est noté.
local defs, played, frame = {}, {}, 0
register = { newSoundData = function(def) defs[def.name] = def end }
cache = { cachedSounds = setmetatable({}, { __index = function() return {} end }), processSourceLoadCache = function() end }
sound = { VOLUME_TYPES = { EFFECTS = 'effects' }, manager = { pitch = 1, stopSound = function() end } }
function sound:play(name, _, _, _, volume)
	played[#played + 1] = { name = name, frame = frame, volume = (defs[name].volume or 1) * (volume or 1) }
	local s = played[#played]
	return { setPitch = function(_, p) s.pitch = p end }, true
end
function sound:playWorld(name, _, _, _, volume) return self:play(name, nil, nil, nil, volume) end

-- Les vitres du jeu sont là, vues comme un mod les voit : par la fonction du jeu pour ses cartes.
game = { getMapExists = function(path) return path:find('^sounds/') ~= nil end }

local config = require('scripts/config')
local audio_director = require('scripts/audio_director')
local silent = print
print = function() end
audio_director.setModDirectory('mod')
audio_director.registerAll()
print = silent
local audio = require('scripts/gasmask_audio')
local signs = require('scripts/visor_signs')
local gasmask = require('scripts/gasmask')
audio.rng = T.makeRng(5)

actor = { DAMAGE_TYPE = { LETHAL = 'lethal' } }
camera = { addRecoil = function() end }
game.worldObject = { objects = {} }

local player
getPlayerActor = function() return player end
local zombie = { getCenter = function() return 20, 0 end }

local function newPlayer()
	local p = { health = 105, facts = {} }
	function p:getHealth() return self.health end
	function p:getMaxHealth() return 105 end
	function p:changeHealth(n) self.health = math.max(0, self.health + n) end
	function p:takeDamage(n) self.health = math.max(0, self.health - n) end
	function p:getViewAngle() return 0 end
	function p:setFact(k, v) self.facts[k] = v end
	return p
end

local owner
local function step(n)
	for _ = 1, n or 1 do
		frame = frame + 1
		gasmask.update(owner, 1 / 60)
	end
end

local function fresh()
	gasmask.stop()
	player, played, frame, biteState = newPlayer(), {}, 0, nil
	owner = { features = { zombie = true }, modeActive = true, mode = 'global', rng = T.makeRng(7), zombies = {},
		getPlayerPos = function() return 0, 0 end, isPlayerDead = function() return player.health <= 0 end }
	step(3)
end

--- Un coup reçu, dans l'ordre du jeu : controller prévient la visière, puis la santé baisse.
local function hit(damage)
	signs.struck(zombie)
	player.health = player.health - damage
	step()
	local glass, others = {}, {}
	for _, s in ipairs(played) do
		if s.frame == frame then
			local list = (s.name:find('vitre') or s.name:find('bris')) and glass or others
			list[#list + 1] = s
		end
	end
	return glass, others
end

--- Soigne sans réparer le verre : on veut l'user jusqu'au bout sans mourir.
local function heal()
	player.health = 105
	step()
end

local function dump(scene, list)
	if not releve then return end
	for _, s in ipairs(list) do
		print(('SON %s %d %s %.4f %.3f %s'):format(scene, s.frame, s.name, s.volume, s.pitch or 1, defs[s.name].sound[1]))
	end
end

local function isGlass(name) return name:find('vitre') ~= nil or name:find('bris') ~= nil end

T.test('chaque coup s\'entend à l\'image même, de la première fêlure à l\'éclatement', function()
	for class, damage in pairs({ normal = 20, coureur = 13, cracheur = 15, colosse = 63, egouts = 7 }) do
		fresh()
		local blows, ends = 0, false
		while not ends and blows < 40 do
			local glass, others = hit(damage)
			blows = blows + 1
			T.assertEqual(#glass, 2, class .. ' : une vitre et le grand bris au coup ' .. blows)
			ends = glass[2].volume >= audio.GLASS[audio.SHATTER].smash
			for _, s in ipairs(others) do
				T.assertTrue(not s.name:find('scrape'), class .. ' : un raclement couvre le verre')
			end
			dump('coup', glass)
			dump('coup', others)
			heal()
			step(20)
		end
		T.assertTrue(ends, class .. ' : le masque finit par éclater')
	end
end)

T.test('une fêlure de plus s\'entend même si l\'image du verre ne change pas', function()
	local view = assert(loadfile('../../files/scripts/gasmask_view.lua'))()
	local heard, same = 0, 0
	fresh()
	local mask = gasmask.newMask(config.gasmask, true)
	for _ = 1, 12 do
		local before = view.level(1 - mask.integrity)
		mask:hit(3 / 105)
		if view.level(1 - mask.integrity) == before then same = same + 1 end
		heard = heard + #(hit(3)) / 2
		heal()
	end
	T.assertTrue(same >= 6, 'coups sans changement d\'image : ' .. same)
	T.assertEqual(heard, 12)
end)

T.test('la morsure : le verre passe devant les dents et la coque', function()
	fresh()
	biteState = { phase = 'grab', npc = zombie, ticks = 0, t = 0 }
	step(30)
	for i = 1, 3 do
		biteState.ticks = i
		player.health = player.health - 8
		step()
		local now, glass = {}, 0
		for _, s in ipairs(played) do
			if s.frame == frame then
				now[#now + 1] = s
				if isGlass(s.name) then glass = glass + 1 end
			end
		end
		T.assertEqual(glass, 2, 'coup de dents ' .. i)
		local function rank(s) return s.name:find('vitre') and 1 or isGlass(s.name) and 2 or 3 end
		table.sort(now, function(a, b) return rank(a) < rank(b) end) -- le verre en tête
		dump('morsure', now)
		step(20)
	end
end)

T.test('sans masque : plus de verre, plus rien à racler', function()
	fresh()
	for _ = 1, 10 do hit(63) heal() end
	played = {}
	local glass, others = hit(20)
	T.assertEqual(#glass, 0)
	for _, s in ipairs(others) do T.assertTrue(not s.name:find('scrape'), s.name) end
end)

T.test('un son du masque abandonné se lit dans le compte rendu de partie', function()
	package.loaded['scripts/log'] = nil
	local real = require('scripts/log')
	local before = #real.errors
	fresh()
	logged = {}
	audio.update(1 / 60, { level = function() error('panne') end }, player, 0, 0, false)
	T.assertEqual(#logged, 1)
	T.assertTrue(real.noteError(logged[1]), logged[1])
	T.assertEqual(#real.errors, before + 1)
	audio.stop()
end)

if releve then -- les cris d'attaque, au contact : volume de l'enregistrement x volume général
	for name, def in pairs(defs) do
		if name:find('^ds_attack_') then
			print(('CRI %s %.4f %s'):format(name, def.volume * config.audio.voiceVolume, def.sound[1]))
		end
	end
end

T.run()
