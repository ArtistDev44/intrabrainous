-- DEAD SIGNAL — données du peintre de zombies (scripts/zombie_painter.lua).
--
-- Rien ici ne vient d'une image livrée : ce sont des noms d'images du jeu, leurs
-- dimensions, la liste de leurs couleurs et des repères du corps relevés à la main.
-- tools/zombie_sprites.py relit GROUPS pour écrire et contrôler les fichiers .txt.
local data = {}

-- Planche du jeu d'où viennent toutes les images source.
data.SHEET = 'bs_actor_animations'

-- { groupe, préfixe de l'image source, dimensions de chaque image }, dans l'ordre de la
-- mise en page. Image source = préfixe .. groupe .. '_' .. numéro. Dimensions et ancres
-- sont celles du jeu : le moteur fige l'ancre une fois et ne la recalcule jamais.
-- Les gestes subis (bandit1_) ne sont dessinés par le jeu que pour ce personnage : sans
-- eux, un zombie renversé ou assommé redevenait humain.
data.GROUPS = {
	{ 'unarmed_idle', 'player_', '24x12 24x12 26x12 26x12 26x12 26x12 26x12 24x12 24x12 24x12' },
	{ 'unarmed_interact', 'player_', '24x12 24x13 20x17 20x24 20x30 20x33 20x34 20x23 24x13 24x12' },
	{ 'unarmed_melee', 'player_', '19x35 19x34 19x27 20x26 19x35 19x34 19x29 20x26' },
	{ 'unarmed_take_item', 'player_', '24x12 24x13 20x24 20x33 20x32 20x20 20x17 20x18 24x13 24x12' },
	{ 'unarmed_walk', 'player_', '24x12 24x12 26x13 24x15 24x14 26x13 24x12 24x12 24x12 26x13 24x15 24x14 26x13 24x12' },
	{ 'unarmed_run', 'player_', '26x13 26x21 26x26 26x24 26x24 25x20 26x13 26x13 26x19 26x27 26x25 26x25 25x20 26x13' },
	{ 'legs_walk', 'player_', '14x12 15x19 15x22 15x27 15x22 15x19 14x12 14x12 15x19 15x22 15x27 15x22 15x19 14x12' },
	{ 'legs_kick', 'player_', '14x12 18x13 18x12 15x24 15x22 17x16 18x13 14x12' },
	{ 'legs_finish_off', 'player_', '24x12 24x18 24x18 24x21 24x20 24x20 24x18 24x17 24x15 24x13' },
	{ 'death_1', 'player_',
		'24x12 24x12 24x14 24x17 23x23 22x21 22x21 22x19 22x19 22x21 22x26 20x38 21x50 19x51 18x51' },
	{ 'death_2', 'player_', '24x12 24x31 28x38 31x45 34x45 36x46 38x45 23x42 41x57 37x57 37x57 37x57 37x57' },
	{ 'death_3', 'player_', '24x12 24x12 23x17 24x23 23x52 24x54 22x54 20x54' },
	{ 'death_4', 'player_',
		'24x12 24x12 24x14 24x17 23x23 23x21 23x21 23x21 23x20 22x16 20x30 21x40 19x42 19x42 19x42 19x42' },
	{ 'knockdown_backward', 'bandit1_',
		'24x10 24x13 26x39 30x53 30x47 30x46 27x43 24x35 24x32 24x31 24x28 24x26 24x21 24x14 24x10' },
	{ 'knockdown_forward', 'bandit1_',
		'24x10 24x13 24x27 24x56 26x52 26x53 26x50 26x40 21x32 21x30 21x30 21x30 21x24 24x14 24x11' },
	{ 'knockdown_side', 'bandit1_',
		'24x10 23x16 26x35 44x57 25x43 24x45 24x42 28x37 23x31 21x30 21x30 21x30 21x24 24x14 24x11' },
	{ 'consciousness', 'bandit1_',
		'24x12 24x17 24x24 31x51 34x52 37x52 37x52 37x52 31x41 26x32 24x29 24x27 24x27 24x26 24x25 24x21'
		.. ' 24x20 24x15' },
	{ 'receive_choke', 'bandit1_',
		'24x10 24x10 24x10 24x10 24x10 25x15 25x16 24x15 24x15 24x16 24x20 24x21 24x21 24x20 24x20 24x21'
		.. ' 24x23 24x29 24x29 20x40 33x50 37x51 37x52 37x52 37x52 37x52' },
	{ 'receive_kill', 'bandit1_',
		'24x10 24x10 24x10 24x10 24x10 24x10 24x10 24x10 24x10 24x10 26x10 25x14 25x15 24x15 24x15 24x16'
		.. ' 24x20 24x20 24x23 24x28 20x39 20x50 22x51 28x51 27x51' },
	{ 'idle_sit_breathe', 'bandit1_', '24x26 24x26 26x26 26x26 26x26 26x26 26x26 24x26 24x26 24x26 24x26 24x26' },
	{ 'idle_sit_down1', 'bandit1_', '24x10 24x10 24x11 24x14 24x19 24x20 24x20 24x19 24x14 24x11 24x11 24x10 24x10' },
	{ 'idle_sit_down2', 'bandit1_',
		'24x10 24x10 24x11 24x14 24x19 24x20 24x24 24x25 24x26 24x28 24x27 24x26 24x25 24x25 24x26 24x27'
		.. ' 24x28 24x26 24x25 24x24 24x20 24x19 24x14 24x11 24x11 24x10' },
	{ 'picked_up', 'bandit1_', '15x22 15x22' },
}

-- Poses d'animation (scripts/zombie_anim.lua), ajoutées à la fin de chaque planche : elles
-- ne viennent d'aucune image du jeu en propre, le peintre les compose à partir des images
-- ci-dessus. { groupe, dimensions d'une image, nombre }.
--   pose_gait  démarche : 3 variantes (bras gauche pendant, bras droit, tête ballante)
--              de 4 temps chacune ;
--   pose_drag  jambe traînante : 7 temps jambe gauche, puis 7 temps jambe droite ;
--   pose_wake  réveil : sursaut, tête à gauche, tête à droite ;
--   pose_wind  élan avant le coup : corps rejeté en arrière, bras grands ouverts ; bras
--              armés, griffes en avant des côtés ; détente vers l'avant et traînées ;
--   pose_tell  annonce d'un spécial : 3 paliers, puis le lâcher ;
--   pose_idle  repos : expiration, inspiration (1 px d'écart), tête qui part à gauche, à
--              droite (mi-course), tête tournée à gauche, à droite ;
--   pose_bang  martelage d'une porte : bras armés, qui partent, abattus à deux mains ;
--   pose_feast festin : penché, chaque main qui arrache, tête levée, tête plongée ;
--   pose_crawl rampant (scripts/maim.lua) : 4 temps d'avancée, 2 au repos, 2 d'attaque,
--              mort, sursaut de l'agonie ;
--   pose_maim  amputés : sans bras gauche, sans bras droit, sans les deux (4 temps de
--              marche, 2 au repos, 2 d'attaque, cadavre), puis le cadavre sans tête ;
--   pose_stump traînée de sang (à la place des jambes) ;
--   pose_limb  au sol : bras, jambe, tête ;
--   pose_slump endormi (scripts/slumber.lua), expiration puis inspiration : adossé à un mur,
--              assis sur un banc, recroquevillé.
data.POSES = {
	{ 'pose_gait', '36x36', 24 },
	{ 'pose_drag', '20x32', 14 },
	{ 'pose_wake', '36x36', 3 },
	{ 'pose_wind', '44x44', 5 },
	{ 'pose_tell', '36x36', 4 },
	{ 'pose_idle', '36x36', 6 },
	{ 'pose_bang', '36x36', 3 },
	{ 'pose_feast', '36x36', 5 },
	{ 'pose_crawl', '36x44', 10 },
	{ 'pose_maim', '36x44', 28 },
	{ 'pose_stump', '24x32', 1 },
	{ 'pose_limb', '24x24', 3 },
	{ 'pose_dive', '48x48', 3 }, -- le plongeon du marcheur et du sprinteur
	{ 'pose_down', '40x60', 12 }, -- à terre et vivant : le corps de la chute de mort, qui se tord
	{ 'pose_grab', '48x48', 4 }, -- accroché au dos du joueur (scripts/bite.lua)
	{ 'pose_hit', '36x36', 3 }, -- le recul sous une balle
	{ 'pose_slump', '48x48', 6 }, -- dormeurs pris dans le mycélium (scripts/slumber.lua)
	{ 'pose_jolt', '40x60', 8 }, -- à terre, achevé : le sursaut avant le cadavre
	{ 'pose_fung', '48x48', 13 }, -- lancers du Lanceur, bras arraché et repousse (zombie_anim)
}

-- Matière de chaque couleur du jeu : palette fixe, relevée sur toutes les images source.
-- skin chair, jacket veste, shirt chemise, pants pantalon, boots bottes, dark contours
-- et cheveux, blood sang des morts, white dents et cavités pendant les chutes.
data.SOURCE_CLASSES = {
	skin = {
		{ 180, 118, 89 }, { 196, 158, 115 }, { 149, 103, 70 }, { 180, 116, 89 }, { 179, 115, 89 },
		{ 217, 184, 136 }, { 180, 115, 89 }, { 178, 114, 89 }, { 179, 114, 89 } },
	jacket = {
		{ 97, 44, 68 }, { 155, 71, 79 }, { 154, 71, 79 }, { 154, 72, 79 }, { 153, 71, 79 }, { 98, 44, 68 },
		{ 152, 71, 79 }, { 154, 73, 79 }, { 98, 45, 68 } },
	shirt = {
		{ 38, 113, 109 }, { 89, 171, 144 }, { 42, 109, 105 }, { 40, 109, 105 }, { 40, 111, 107 } },
	pants = {
		{ 30, 50, 60 }, { 44, 66, 103 }, { 45, 67, 104 }, { 32, 50, 62 }, { 43, 65, 102 }, { 32, 52, 62 },
		{ 31, 50, 60 }, { 34, 54, 64 }, { 34, 52, 64 }, { 43, 65, 100 } },
	boots = {
		{ 71, 46, 46 }, { 101, 71, 57 } },
	dark = {
		{ 30, 25, 33 }, { 0, 0, 0 }, { 34, 34, 34 }, { 32, 27, 35 }, { 2, 2, 2 }, { 30, 27, 35 },
		{ 32, 29, 37 }, { 4, 4, 4 }, { 31, 26, 34 }, { 34, 29, 37 }, { 1, 1, 1 }, { 33, 28, 36 },
		{ 5, 5, 5 }, { 6, 6, 6 }, { 32, 31, 39 } },
	blood = {
		{ 65, 13, 23 }, { 108, 19, 24 }, { 150, 27, 33 }, { 215, 59, 55 }, { 232, 125, 121 } },
	white = {
		{ 255, 255, 255 } },
}
-- Couleurs propres aux images bandit1_* : gilet et pantalon y sont vert et brun, sans
-- cette table le zombie changeait de teinte en tombant.
data.GESTURE_CLASSES = {
	pants = {
		{ 54, 54, 40 }, { 89, 99, 67 }, { 71, 46, 46 }, { 115, 65, 60 }, { 75, 81, 115 }, { 55, 61, 84 },
		{ 35, 42, 64 }, { 53, 68, 89 } },
	shirt = {
		{ 121, 141, 75 } },
	boots = {
		{ 117, 113, 97 }, { 78, 74, 78 }, { 51, 47, 58 } },
	dark = {
		{ 8, 7, 19 }, { 40, 17, 34 }, { 25, 20, 28 } },
	white = {
		{ 252, 247, 255 } },
}

-- Recoloration par classe et par matière : { teinte cible en degrés, saturation, facteur
-- de clarté, clarté ajoutée }. La clarté du pixel source est conservée (× facteur), donc
-- le modelé du jeu aussi. La vision nocturne supprime la teinte : c'est la CLARTÉ qui
-- distingue les classes, la couleur ne vient qu'en plus. La clarté ajoutée remonte les noirs.
-- socket : orbites ; blood : pixels de sang semés par image ; widen : ceux élargis d'un pixel.
data.RECOLOR = {
	-- peau morte vert pâle, vêtements délavés : doit sortir du noir même à l'arrêt
	normal = {
		skin = { 92, 0.34, 0.82, 0.1 }, jacket = { 20, 0.42, 0.7, 0.13 }, shirt = { 80, 0.3, 0.9, 0.11 },
		pants = { 215, 0.24, 0.8, 0.2 }, boots = { 35, 0.3, 0.6, 0.1 }, dark = { 120, 0.18, 1, 0 },
		socket = { 16, 20, 16 }, blood = 5, widen = 0,
	},
	-- soldat infecté : même peau que le classique ; les vêtements gardent la clarté du jeu,
	-- le treillis est posé ensuite par le peintre
	soldier = {
		skin = { 92, 0.34, 0.82, 0.1 }, jacket = { 40, 0.3, 1, 0.05 }, shirt = { 78, 0.22, 1, 0 },
		pants = { 215, 0.2, 1, 0 }, boots = { 28, 0.45, 0.9, 0.08 }, dark = { 120, 0.18, 1, 0 },
		socket = { 16, 20, 16 }, blood = 3, widen = 0,
	},
	-- clair partout : peau d'os, haillons beiges, même les noirs remontent
	sprinter = {
		skin = { 72, 0.2, 0.85, 0.2 }, jacket = { 55, 0.22, 0.55, 0.32 }, shirt = { 62, 0.18, 0.6, 0.37 },
		pants = { 75, 0.16, 0.8, 0.32 }, boots = { 50, 0.18, 0.7, 0.22 }, dark = { 80, 0.14, 0.8, 0.2 },
		socket = { 30, 26, 22 }, blood = 3, widen = 0,
	},
	-- sombre partout, plaies élargies : seules les plaques d'os accrochent l'œil
	tank = {
		skin = { 70, 0.34, 0.5, 0.02 }, jacket = { 35, 0.34, 0.37, 0.07 }, shirt = { 120, 0.32, 0.37, 0.07 },
		pants = { 180, 0.25, 0.37, 0.06 }, boots = { 30, 0.3, 0.4, 0.05 }, dark = { 120, 0.18, 0.8, 0 },
		socket = { 12, 14, 10 }, blood = 8, widen = 3,
	},
	-- corps moyen vert bile : la lecture vient des poches acides très claires
	spitter = {
		skin = { 82, 0.42, 0.72, 0 }, jacket = { 75, 0.38, 0.55, 0.05 }, shirt = { 88, 0.4, 0.62, 0.08 },
		pants = { 95, 0.3, 0.62, 0.08 }, boots = { 45, 0.3, 0.5, 0 }, dark = { 100, 0.25, 1, 0 },
		socket = { 14, 18, 10 }, blood = 3, widen = 0,
	},
	-- brun sombre : toute la lecture vient du sac de spores pâle
	exploder = {
		skin = { 62, 0.4, 0.6, 0 }, jacket = { 18, 0.46, 0.5, 0.09 }, shirt = { 22, 0.48, 0.52, 0.09 },
		pants = { 20, 0.3, 0.5, 0.09 }, boots = { 20, 0.3, 0.4, 0 }, dark = { 15, 0.3, 0.9, 0 },
		socket = { 146, 116, 70 }, blood = 2, widen = 0,
	},
	-- linceul rouge sombre : seuls le visage et les bras rejetés en arrière brillent
	screamer = {
		skin = { 96, 0.2, 0.62, 0 }, jacket = { 352, 0.78, 0.8, 0.04 }, shirt = { 352, 0.74, 0.8, 0.05 },
		pants = { 345, 0.55, 0.75, 0.04 }, boots = { 330, 0.3, 0.45, 0 }, dark = { 345, 0.4, 0.9, 0 },
		socket = { 14, 3, 6 }, blood = 3, widen = 0,
	},
	-- Le Boucher : chair rougeaude, tablier
	boss_boucher = {
		skin = { 14, 0.45, 0.82, 0 }, jacket = { 10, 0.3, 0.45, 0 }, shirt = { 12, 0.35, 0.55, 0 },
		pants = { 20, 0.3, 0.42, 0 }, boots = { 20, 0.3, 0.4, 0 }, dark = { 10, 0.3, 0.9, 0 },
		socket = { 255, 190, 80 }, blood = 14, widen = 6,
	},
	-- La Couveuse : livide et rose
	boss_couveuse = {
		skin = { 340, 0.3, 0.85, 0.05 }, jacket = { 320, 0.35, 0.55, 0 }, shirt = { 330, 0.3, 0.65, 0.03 },
		pants = { 300, 0.25, 0.45, 0 }, boots = { 300, 0.2, 0.4, 0 }, dark = { 320, 0.3, 0.9, 0 },
		socket = { 60, 10, 30 }, blood = 4, widen = 0,
	},
	-- Le Sonneur : robe de bure brune, peau grise
	boss_sonneur = {
		skin = { 40, 0.1, 0.8, 0 }, jacket = { 28, 0.55, 0.5, 0 }, shirt = { 30, 0.5, 0.55, 0 },
		pants = { 25, 0.45, 0.42, 0 }, boots = { 20, 0.3, 0.35, 0 }, dark = { 30, 0.3, 0.9, 0 },
		socket = { 14, 3, 6 }, blood = 3, widen = 0,
	},
	-- Le Blinde : treillis noir sous la carapace
	boss_blinde = {
		skin = { 90, 0.15, 0.6, 0 }, jacket = { 220, 0.2, 0.4, 0 }, shirt = { 215, 0.18, 0.45, 0 },
		pants = { 220, 0.2, 0.36, 0 }, boots = { 220, 0.1, 0.35, 0 }, dark = { 220, 0.2, 0.9, 0 },
		socket = { 255, 60, 40 }, blood = 3, widen = 0,
	},
	-- L'Ecorche : rouge vif, sans peau
	boss_ecorche = {
		skin = { 6, 0.72, 0.86, 0.04 }, jacket = { 0, 0.75, 0.5, 0 }, shirt = { 4, 0.7, 0.6, 0 },
		pants = { 355, 0.6, 0.45, 0 }, boots = { 350, 0.4, 0.4, 0 }, dark = { 0, 0.4, 0.9, 0 },
		socket = { 255, 236, 200 }, blood = 8, widen = 2,
	},
	-- La Goule : blanc cadavre
	boss_goule = {
		skin = { 130, 0.12, 1.0, 0.18 }, jacket = { 150, 0.12, 0.5, 0.14 }, shirt = { 140, 0.1, 0.6, 0.18 },
		pants = { 160, 0.12, 0.5, 0.1 }, boots = { 160, 0.1, 0.4, 0.05 }, dark = { 150, 0.2, 0.8, 0.05 },
		socket = { 20, 60, 20 }, blood = 4, widen = 0,
	},
	-- Le Brumeux : moisi jaunatre
	boss_brumeux = {
		skin = { 66, 0.45, 0.66, 0 }, jacket = { 80, 0.4, 0.42, 0 }, shirt = { 74, 0.42, 0.5, 0 },
		pants = { 90, 0.3, 0.4, 0 }, boots = { 60, 0.3, 0.35, 0 }, dark = { 70, 0.3, 0.9, 0 },
		socket = { 240, 230, 120 }, blood = 2, widen = 0,
	},
}

-- Sang vu dans les images de mort -> rampe du mod : tout le sang d'un zombie est vert.
data.BLOOD = { fresh = { 56, 104, 28 }, dark = { 30, 62, 20 }, brown = { 50, 86, 30 }, rust = { 40, 74, 30 } }
data.BLOOD_MAP = {
	{ { 215, 59, 55 }, 'brown' },
	{ { 232, 125, 121 }, 'brown' },
	{ { 150, 27, 33 }, 'rust' },
	{ { 108, 19, 24 }, 'fresh' },
	{ { 65, 13, 23 }, 'dark' },
}

-- Corps allongés : la tête n'y est plus repérable toute seule. Repères relevés à la main,
-- en pixels d'image. Mort : cou (x, y) puis bassin (x, y).
data.DEATH_BODY = {
	death_1 = {
		[12] = { 8.5, 31, 10, 16 }, [13] = { 9.5, 41, 10, 27 }, [14] = { 9.5, 41.5, 10, 27 },
		[15] = { 9, 41.5, 9.5, 27 } },
	death_2 = {
		[2] = { 12, 8.5, 12, 14 }, [3] = { 16, 9.5, 16, 15 }, [4] = { 17, 12, 17, 18 },
		[5] = { 20, 9.5, 20, 15 }, [6] = { 21.5, 7.5, 21.5, 13 }, [7] = { 22, 8, 22, 14 },
		[8] = { 11, 35, 10.5, 18 }, [9] = { 19.5, 43.5, 19.5, 25 }, [10] = { 17.5, 43.5, 17.5, 25 },
		[11] = { 17.5, 43.5, 17.5, 25 }, [12] = { 17.5, 43.5, 17.5, 25 }, [13] = { 17.5, 43.5, 17.5, 25 } },
	death_3 = {
		[5] = { 6.5, 42, 7, 24 }, [6] = { 9.5, 45, 10, 25 }, [7] = { 9.5, 45, 10, 25 },
		[8] = { 8.5, 45, 9.5, 25 } },
	death_4 = {
		[11] = { 10, 5, 10, 20 }, [12] = { 11.5, 7, 10.5, 23 }, [13] = { 10, 7.5, 9.5, 23 },
		[14] = { 10, 7.5, 9.5, 23 }, [15] = { 10, 7.5, 9.5, 23 }, [16] = { 10, 7.5, 9.5, 23 } },
}
-- Geste subi, corps couché : centre de la tête (x, y) puis bassin (x, y).
data.GESTURE_LYING = {
	knockdown_backward = {
		[3] = { 12.5, 34, 12.5, 23 }, [4] = { 14.5, 48, 14.5, 31 }, [5] = { 14.5, 42, 14.5, 22 },
		[6] = { 14.5, 41, 14.5, 21.5 }, [7] = { 12.5, 38, 12.5, 19 }, [8] = { 11.5, 30, 11.5, 15 },
		[9] = { 11.5, 27, 11.5, 13 }, [10] = { 11.5, 26, 11.5, 13 }, [11] = { 11.5, 23, 11.5, 13 },
		[12] = { 11.5, 21, 11.5, 12 } },
	knockdown_forward = {
		[4] = { 11.5, 8, 11.5, 28 }, [5] = { 12.5, 7, 13, 29 }, [6] = { 12.5, 8, 12.5, 30 },
		[7] = { 13.5, 7, 13, 29 }, [8] = { 13.5, 4, 13.5, 23 }, [9] = { 10.5, 4, 10.5, 18 },
		[10] = { 10.5, 5, 10.5, 18 }, [11] = { 10.5, 4, 10.5, 18 }, [12] = { 10.5, 4, 10.5, 18 },
		[13] = { 10.5, 6, 10.5, 15 } },
	knockdown_side = {
		[4] = { 12, 8, 10, 29 }, [5] = { 10.5, 9, 8, 29 }, [6] = { 10.5, 9, 8.5, 29.5 },
		[7] = { 10.5, 4, 8.5, 22 }, [8] = { 12.5, 4, 12.5, 20.5 }, [9] = { 11.5, 4, 11, 18 },
		[10] = { 10.5, 5, 10.5, 18 }, [11] = { 10.5, 4, 10.5, 18 }, [12] = { 10.5, 4, 10.5, 18 },
		[13] = { 10.5, 6, 10.5, 15 } },
	consciousness = {
		[4] = { 15.5, 46, 15.5, 28.5 }, [5] = { 18, 46, 18.5, 26.5 }, [6] = { 20, 46, 20, 27.5 },
		[7] = { 20, 46, 20, 27.5 }, [8] = { 20, 46, 20, 27.5 }, [9] = { 15, 36, 15.5, 18 },
		[10] = { 12, 27, 12.5, 13 } },
	receive_choke = {
		[20] = { 10, 35, 10.5, 18 }, [21] = { 17, 44, 17.5, 27 }, [22] = { 20, 45, 20, 27.5 },
		[23] = { 20, 46, 20, 28 }, [24] = { 20, 46, 20, 28 }, [25] = { 20, 46, 20, 28 },
		[26] = { 20, 46, 20, 28 } },
	receive_kill = {
		[21] = { 10, 34, 10, 18 }, [22] = { 10, 44, 10.5, 27.5 }, [23] = { 10, 46, 10.5, 28 },
		[24] = { 10, 46, 10.5, 28 }, [25] = { 10, 46, 10.5, 28 } },
	picked_up = {
		[1] = { 7, 17, 7, 4 }, [2] = { 7, 17, 7, 4 } },
}
-- Bras croisés sur le torse : au-delà de cette distance du cou, la peau est le ventre.
data.BELLY_FROM = {
	receive_choke_20 = 9,
	receive_kill_21 = 9,
	receive_kill_22 = 10,
	receive_kill_23 = 9.5,
	receive_kill_24 = 9.5,
	receive_kill_25 = 9.5,
}

-- Tête du zombie debout, 8 px de large, en couleurs source. Couchée : première ligne =
-- cou, dernière = sommet du crâne.
data.HEAD_INK = {
	H = { 38, 113, 109 }, L = { 89, 171, 144 }, N = { 44, 66, 103 }, P = { 30, 50, 60 },
	D = { 30, 25, 33 }, K = { 0, 0, 0 }, S = { 180, 118, 89 }, F = { 196, 158, 115 },
}
data.HEAD_UPRIGHT = {
	'..DDDD..', '..PNNP..', '.DNSSND.', 'DDHFFHDD', 'DNNHHNND',
	'DNHLLHND', 'DNHHHHND', 'DPNHHNPD', '.DPNNPD.', '..DPPD..',
}
data.HEAD_FACE_UP = {
	'..PPPP..', '.DSSSSD.', 'DSFFFFSD', 'DSKFFKSD', 'DHFFFFHD',
	'DNHLLHND', 'DNHHHHND', '.PNNNNP.', '..DPPD..',
}
data.HEAD_FACE_DOWN = {
	'.DPPPPD.', 'DPNNNNPD', 'DNHHHHND', 'DNHLLHND', 'DNHLHHND',
	'DNHHHNND', '.PNNNNP.', '..DPPD..',
}

return data
