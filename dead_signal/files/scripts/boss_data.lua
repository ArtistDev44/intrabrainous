-- DEAD SIGNAL — les trois boss du Ravitaillement éloigné (données seules).
--
-- Changer un boss : ses lignes ci-dessous. En retirer un : sa ligne ici, son nom dans
-- zombie_painter.BOSSES, et un alias dans data.ALIAS (butin gardé par les sauvegardes).
-- L'allure est peinte par zombie_painter.lua (drawBoss), les comportements sont dans
-- boss.lua (champ `behavior`), les sons viennent de tools/generate_boss_audio.py
-- (ds_boss_<id>_<genre>.ogg).
--
--   scale   taille dessinée (tank = 1.35, zombie ordinaire = 1)
--   hp      santé à la vague 1, multipliée par la montée des vagues
--   pace    allure, en multiple de celle d'un tank
--   damage  part de la santé max du joueur par coup, doublée par config.zombieDamageFactor
--           (comme tous les `hit` de params)
--
-- Chacun reprend les pouvoirs de boss retirés, chaque pouvoir dans sa propre table de
-- `params` (spores, charge, toll, reseal). La mettre à `false` le coupe : la campagne le
-- fait pour ses deux scènes (sourdine_bosses.SCENES).
local data = {}

data.SOUND_KINDS = { 'spawn', 'idle', 'attack', 'hurt', 'death' }

data.list = {
	{ id = 'couveuse', behavior = 'brood', scale = 1.65, hp = 800, pace = 1.4,
		damage = 0.30, score = 3200,
		name = { en = 'The Brood Mother', fr = 'La Couveuse' },
		does = { en = 'Swells and hatches three sprinters; then a burning spore cloud wraps her.',
			fr = 'Gonfle et pond trois sprinters ; puis un nuage de spores brûlant l\'enveloppe.' },
		weak = { en = 'Her egg sacs while she swells (enough damage stops the hatch); fire burns the cloud.',
			fr = 'Ses poches d\'œufs quand elle gonfle (assez de dégâts annulent la ponte) ; le feu brûle le nuage.' },
		sound = 'Humide : gargouillis, claquements de poches, soupir qui éclate.',
		params = { every = 10, swell = 2.2, brood = 3, maxBrood = 9, interrupt = 0.06, open = 3,
			-- du Brumeux : après une ponte ou sous `below` de santé. dps = part de la santé
			-- max du joueur par seconde ; le feu le chasse `clear` s, balles x `bare`
			spores = { below = 0.5, radius = 95, dps = 0.03, tick = 0.5, clear = 8, bare = 2.5 } } },
	{ id = 'blinde', behavior = 'armor', scale = 1.75, hp = 1000, pace = 1.45,
		damage = 0.40, score = 3500,
		name = { en = 'The Armoured One', fr = 'Le Blindé' },
		does = { en = 'Riot armour: bullets bounce off the front. Once cracked, he charges.',
			fr = 'Carapace anti-émeute : les balles glissent de face. Fendu, il charge.' },
		weak = { en = 'Fire cracks the armour (it knits back without flames); stunned after a charge.',
			fr = 'Le feu fend la carapace (elle se ressoude sans flammes) ; sonné après la charge.' },
		sound = 'Métal : souffle dans un casque, plaques qui s\'entrechoquent.',
		params = { front = 0.2, crack = 0.25, broken = 3, brokenPace = 1.3,
			-- de la Goule : sans feu pendant `reseal` s, la carapace se ressoude
			reseal = 12,
			-- du Boucher, carapace fendue seulement : vise `telegraph` s, fonce `time` s à
			-- l'allure `rush`, puis sonné `stun` s (balles x `stunned`, en plus de `broken`)
			charge = { every = 7, min = 80, max = 320, telegraph = 1.2, time = 1.6, rush = 3.8,
				stun = 2.5, hit = 0.35, reach = 44, stunned = 2 } } },
	{ id = 'ecorche', behavior = 'leap', scale = 1.6, hp = 700, pace = 2.3,
		damage = 0.30, score = 3500,
		name = { en = 'The Flayed One', fr = 'L\'Écorché' },
		does = { en = 'Leaps onto the marked spot and lands with a shockwave that hastens the horde.',
			fr = 'Bondit sur l\'endroit marqué ; l\'onde de sa retombée presse la horde.' },
		weak = { en = 'Get out of both circles; stuck for 2 s where it lands.',
			fr = 'Sortez des deux cercles ; planté 2 s là où il retombe.' },
		sound = 'Cris aigus, sifflement du bond, lames d\'os qui tintent.',
		params = { every = 7, min = 90, max = 320, telegraph = 1.0, air = 0.35, hit = 0.28, radius = 55,
			stuck = 2, open = 3,
			-- du Sonneur : à l'atterrissage, une onde blesse (sans s'ajouter au bond) et
			-- presse la horde (allure x `haste` pendant `hasteTime` s)
			toll = { radius = 120, hit = 0.15, haste = 1.3, hasteTime = 5 } } },
}

data.byID = {}
for _, def in ipairs(data.list) do data.byID[def.id] = def end

-- Boss retirés -> celui qui a repris son idée. Sert au butin gardé par une sauvegarde.
data.ALIAS = { boucher = 'blinde', goule = 'blinde', brumeux = 'couveuse', sonneur = 'ecorche' }

function data.resolve(id) return data.ALIAS[id] or id end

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
