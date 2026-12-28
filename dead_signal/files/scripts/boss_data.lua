-- DEAD SIGNAL — les sept boss du Ravitaillement éloigné (données seules).
--
-- Changer un boss : ses lignes ci-dessous. En retirer un : sa ligne ici, et son nom dans
-- zombie_painter.BOSSES. L'allure est peinte par zombie_painter.lua (drawBoss), les
-- comportements sont dans boss.lua (champ `behavior`), les sons viennent de
-- tools/generate_boss_audio.py (ds_boss_<id>_<genre>.ogg).
--
--   scale   taille dessinée (tank = 1.35, zombie ordinaire = 1)
--   hp      santé à la vague 1, multipliée par la montée des vagues
--   pace    allure, en multiple de celle d'un tank
--   damage  part de la santé max du joueur par coup
local data = {}

data.SOUND_KINDS = { 'spawn', 'idle', 'attack', 'hurt', 'death' }

data.list = {
	{ id = 'boucher', behavior = 'charge', scale = 1.75, hp = 900, pace = 1.9,
		damage = 0.45, score = 3000,
		name = { en = 'The Butcher', fr = 'Le Boucher' },
		does = { en = 'Stops, takes aim, then rushes you.', fr = 'S\'arrête, vise, puis fonce sur vous.' },
		weak = { en = 'The burning spine on its back; stunned after a charge.',
			fr = 'L\'échine en feu dans son dos ; sonné après la charge.' },
		sound = 'Porc : grognement rauque, crochet qui racle, couinement à la mort.',
		-- telegraph s avant la charge, charge s, rush = allure en charge, stun s
		params = { every = 7, min = 80, max = 320, telegraph = 1.2, charge = 1.6, rush = 3.8,
			stun = 2.5, hit = 0.35, reach = 44, back = 4, stunned = 3 } },
	{ id = 'couveuse', behavior = 'brood', scale = 1.65, hp = 800, pace = 1.4,
		damage = 0.30, score = 3200,
		name = { en = 'The Brood Mother', fr = 'La Couveuse' },
		does = { en = 'Swells, then hatches three sprinters.', fr = 'Gonfle, puis pond trois sprinters.' },
		weak = { en = 'Her egg sacs while she swells; enough damage stops the hatch.',
			fr = 'Ses poches d\'œufs pendant qu\'elle gonfle ; assez de dégâts annulent la ponte.' },
		sound = 'Humide : gargouillis, claquements de poches, soupir qui éclate.',
		params = { every = 10, swell = 2.2, brood = 3, maxBrood = 9, interrupt = 0.06, open = 3 } },
	{ id = 'sonneur', behavior = 'toll', scale = 1.6, hp = 850, pace = 1.7,
		damage = 0.32, score = 3200,
		name = { en = 'The Bell Ringer', fr = 'Le Sonneur' },
		does = { en = 'Tolls: a shockwave that hurts and hastens the horde.',
			fr = 'Sonne le glas : une onde qui blesse et presse la horde.' },
		weak = { en = 'Exhausted for 3 s after each toll.', fr = 'Épuisé 3 s après chaque glas.' },
		sound = 'Cloche fêlée, chaînes, râle grave.',
		params = { every = 11, range = 260, inhale = 2.0, radius = 150, hit = 0.22, haste = 1.35,
			hasteTime = 6, exhausted = 3, tired = 3 } },
	{ id = 'blinde', behavior = 'armor', scale = 1.75, hp = 1000, pace = 1.45,
		damage = 0.40, score = 3500,
		name = { en = 'The Armoured One', fr = 'Le Blindé' },
		does = { en = 'Riot armour: bullets bounce off the front.',
			fr = 'Carapace anti-émeute : les balles glissent de face.' },
		weak = { en = 'Fire cracks the armour; once broken, bullets bite.',
			fr = 'Le feu fend la carapace ; brisée, les balles mordent.' },
		sound = 'Métal : souffle dans un casque, plaques qui s\'entrechoquent.',
		params = { front = 0.2, crack = 0.25, broken = 3, brokenPace = 1.3 } },
	{ id = 'ecorche', behavior = 'leap', scale = 1.6, hp = 700, pace = 2.3,
		damage = 0.30, score = 3500,
		name = { en = 'The Flayed One', fr = 'L\'Écorché' },
		does = { en = 'Crouches, then leaps onto the marked spot.',
			fr = 'S\'accroupit, puis bondit sur l\'endroit marqué.' },
		weak = { en = 'Stuck for 2 s where it lands.', fr = 'Planté 2 s là où il retombe.' },
		sound = 'Cris aigus, sifflement du bond, lames d\'os qui tintent.',
		params = { every = 7, min = 90, max = 320, telegraph = 1.0, hit = 0.28, radius = 55,
			stuck = 2, open = 3 } },
	{ id = 'goule', behavior = 'regen', scale = 1.6, hp = 850, pace = 1.85,
		damage = 0.32, score = 3300,
		name = { en = 'The Ghoul', fr = 'La Goule' },
		does = { en = 'Stitches itself back up, second after second.',
			fr = 'Se recoud toute seule, seconde après seconde.' },
		weak = { en = 'Fire stops the healing for 6 s.', fr = 'Le feu arrête la guérison 6 s.' },
		sound = 'Rire étouffé, succion des chairs, long gémissement.',
		params = { regen = 0.015, block = 6 } },
	{ id = 'brumeux', behavior = 'spores', scale = 1.7, hp = 900, pace = 1.55,
		damage = 0.34, score = 3300,
		name = { en = 'The Spore Bearer', fr = 'Le Brumeux' },
		does = { en = 'Wrapped in a spore cloud that burns the lungs.',
			fr = 'Enveloppé d\'un nuage de spores qui brûle les poumons.' },
		weak = { en = 'Fire burns the cloud away for 8 s and bares it.',
			fr = 'Le feu brûle le nuage 8 s et le met à nu.' },
		sound = 'Toux grasse, expiration de spores, bouffée sourde.',
		params = { radius = 100, dps = 0.04, tick = 0.5, clear = 8, bare = 2.5 } },
}

data.byID = {}
for _, def in ipairs(data.list) do data.byID[def.id] = def end

function data.soundName(id, kind) return 'ds_boss_' .. id .. '_' .. kind end

--- Définitions pour audio_director.registerAll : { nom, chemin, volume, genre, classe, hauteur }.
function data.soundDefs(prefix)
	local volumes = { spawn = 1.0, idle = 0.8, attack = 0.95, hurt = 0.8, death = 1.0 }
	local defs = {}
	for _, def in ipairs(data.list) do
		for _, kind in ipairs(data.SOUND_KINDS) do
			local name = data.soundName(def.id, kind)
			defs[#defs + 1] = { name, prefix .. 'zombies/' .. name .. '.ogg', volumes[kind],
				kind == 'idle' and 'growl' or 'cue', 'tank', { 0.96, 1.04 } }
		end
	end
	return defs
end

return data
