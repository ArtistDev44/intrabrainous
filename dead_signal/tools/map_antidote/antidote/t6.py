"""Le pont coupe en deux par un char ; a l'ouest, l'ecluse et sa passerelle. Environ 20 infectes, le premier tank.
K6 : poste de commandement, tentes, cartes, radio. Zones, axes de A et de B : outils.TRONCONS["T6"].

Ce qui s'est passe : l'etat-major s'etait installe dans le jardin du canal. Quand la colonne est tombee, le dernier char s'est mis en travers du pont, face a la ville ;
le tablier a cede sous lui. Ceux qui ne sont pas passes ont essaye l'ecluse, par la maison de l'eclusier. La peniche attendait toujours son tour."""
from antidote.outils import *
from antidote.terrain import abriter, degager
from antidote.t5 import EBOULIS, PAVES, PLANCHES, arbre, conteneur, cratere, debris, douilles, entame, gravats, huile, quai, suie

n, r, t, c, h, x_ = "normal", "sprinter", "tank", "spitter", "screamer", "exploder"
METAL = 1395


def tente(x0, y0, x1, y1, sol, entrees=()):
    """Tente militaire, cotes multiples de 4 cases : un tapis de sol, des pans de toile (cloisons du jeu) et un toit. entrees : pans (cote, rang) laisses ouverts ; cote = n, s, o, e."""
    C.tapis(x0, y0, x1 - 1, y1 - 1, sol); C.toit[y0:y1, x0:x1] = True; C.toits.append((x0, y0, x1 - 1, y1 - 1))
    for k in range((x1 - x0) // 4):
        for cote, y in (("n", y0), ("s", y1)):
            if (cote, k) not in entrees: C.pose("wall_cubicle_4", x0 + 2 + 4 * k, y, 1)
    for k in range((y1 - y0) // 4):
        for cote, x in (("o", x0), ("e", x1)):
            if (cote, k) not in entrees: C.pose("wall_cubicle_4", x, y0 + 2 + 4 * k, 0)


with troncon("T6") as T:
    # ================= K6, le poste de commandement : x 173-217, y 218-269 =================
    # Repere : la grande tente de l'etat-major, blanche de projecteurs, au bout de l'avenue ; le jardin et ses tentes derriere.
    R.seed("K6"); quai(162, 192); quai(208, 217)
    C.tapis(173, 233, 191, 269, HERBE); C.tapis(178, 233, 182, 257, DALLE); C.tapis(173, 250, 191, 254, DALLE); C.tapis(183, 233, 191, 235, DALLE)
    tente(195, 261, 211, 269, 1352, (("n", 1), ("n", 3), ("o", 0)))                                                         # l'etat-major : la carte, la radio, les ecrans
    C.pose("Table_wood_8x2_2", 202.6, 265.4, 0); C.pose("table_office_9", 208.4, 267.8, 0); C.pose("radio_1", 207.4, 267.6, 0, "map_decor"); C.pose("Laptop_1", 209, 267.7, 0, "map_decor"); C.pose("table_office_25", 197, 267.8, 0); C.pose("fax_machine_1", 197, 267.7, 0, "map_decor")
    for q, x, y, a in (("server_rack_1", 210, 262.6, 1), ("server_rack_3", 210, 264.2, 1), ("whiteboard_1", 202.4, 268.5, 0), ("office_chair_1", 208, 265.8, .3), ("office_chair_3", 204.6, 267.2, 2.1), ("Chair_fell", 199.4, 263.6, .7)): C.pose(q, x, y, a)
    for q, x, y, a in (("case_files", 201, 265.2, .3), ("papers", 203, 265.6, 1.2), ("print_paper_3", 204.6, 265.1, .4), ("notebook", 205.6, 265.8, 2), ("ipad", 199.8, 265.6, .2)): C.pose(q, x, y, a, "map_decor")
    tente(174, 259, 182, 267, 1370, (("n", 1), ("e", 1))); tente(184, 259, 192, 267, 1370, (("n", 0),))                      # le dortoir, le materiel
    for x, y, a in ((175.6, 262, 0), (178, 262, .03), (175.8, 265.8, 1)): C.pose("bed_single_1", x, y, a)
    C.pose("locker_1", 180.9, 260.6, 1); A.caisse(C, 190.4, 261, 1, 1); A.caisse(C, 190.4, 264.4, 1, 2); A.caisse(C, 186, 265.8, 0, 1); C.pose("wooden_box_10", 189, 266.2, 0)
    tente(209, 234, 217, 242, 1386, (("o", 0), ("n", 0)))                                                                   # l'infirmerie : le coin calme, a la sortie du quai
    C.pose("bed_single_1", 215, 236.6, 0); C.pose("bed_single_1", 212.4, 239.8, 0); C.pose("Table_wood_4x2_1", 215, 240.8, 0); C.pose("medical_trashcan", 210.2, 241); C.pose("bucket_hospital", 213.8, 238.8, 0, "map_decor")
    # le parc : le blinde de commandement, un camion, les groupes electrogenes
    A.blinde(C, 187.6, 242.4, NORD + .1); A.camion(C, 175.6, 241.8, SUD + .04); C.pose("Generator_1", 216.2, 263, 1); C.pose("Generator_1", 188.6, 257, 0); A.caisse(C, 184.4, 237.6, .2, 2);
    for x, y in ((173.8, 234.2), (191.2, 235), (173.8, 249.6), (183.8, 249.4), (193.6 - 2, 268)): arbre(x, y)
    # le barrage de l'avenue et celui du pont
    A.rangee(C, A.sacs, 215.6, 245.6, 2, 1); A.sacs(C, 215.6, 258.6, 1); A.mitrailleuse(C, 213.4, 246.6, EST); C.pose("roadblock_3", 212.6, 256.4, 1.2); C.pose("roadblock_6", 210, 258.4, .3); A.caisse(C, 212.4, 248.4, 0, 1)
    A.sacs(C, 195.4, 226.6); A.sacs(C, 205, 226.6); A.sacs_angle(C, 202.6, 227, 1); A.barbeles(C, 195.4, 229.4); A.barbeles_tombes(C, 199.4, 229.4, .2); A.barbeles_tombes(C, 202, 230.8, .8); A.barbeles(C, 205.6, 229.6); A.mitrailleuse(C, 204.8, 224.4, SUD + .1)
    A.voiture_brulee(C, 203.6, 235.4, 2.2, 2); cratere(197.4, 239.6, 1.8); cratere(207.6, 248.4, 1.5)

    # ================= A, le pont : le dernier char s'est mis en travers, le tablier a cede =================
    R.seed("pont")
    trou_ = [(i, j) for j in range(203, 214) for i in range(199, 207) if ((i + .5 - 203.4) / 4.1) ** 2 + ((j + .5 - 208) / 5) ** 2 < R.uniform(.82, 1.08)]
    for i, j in trou_: C.sol[j, i] = EAU
    for j in range(203, 214):
        l = [i for i, y in trou_ if y == j]
        if l: A._mur_transparent(C, (min(l) + 207) * 8, j * 16 + 8, (207 - min(l)) * 16, 16)                                  # on voit et on tire par-dessus le trou, on n'y tombe pas
    A.char(C, 202.6, 208.6, .3)
    for x, y in ((198.4, 204.4), (198.2, 211.6), (204.6, 214.8), (205.6, 202)): C.pose(R.choice(EBOULIS), x, y, R.uniform(0, 4)); C.pose(R.choice(PAVES[:2]), x + .4, y + .3, R.uniform(0, 4)) if x > 200 else None
    A.voiture_brulee(C, 196.2, 218.6, .16, 1); voiture(3, 205.2, 219.4, NORD, .3, bagages=1); suie(200, 214, 3, 2); huile(202, 216, 2); debris(194, 201, 206, 224, 10)

    # ================= B, la maison de l'eclusier, la peniche et l'ecluse =================
    R.seed("ecluse")
    C.trou(162, 217, 192, 220); C.tapis(162, 217, 192, 220, DALLE); C.ligne(161, 217, 161, 221, BRIQUE); C.trou(173, 221, 192, 232)
    C.piece(161, 221, 193, 232, BRIQUE2, 893); C.ligne(172, 221, 172, 232, BRIQUE2); C.ligne(183, 221, 183, 232, BRIQUE2); C.tapis(184, 222, 192, 231, 932); C.tapis(162, 222, 171, 231, 893)
    C.porte(188, 232, "h"); C.porte(183, 225, "v"); C.porte(179, 221, "h", "Door_metal_1"); C.porte(172, 228, "v"); C.ligne(185, 221, 189, 221, VITREC); C.ligne(174, 221, 176, 221, VITRE); C.ligne(164, 221, 168, 221, VITREC); C.ligne(175, 232, 180, 232, VITREC)
    # chez l'eclusier : la chambre a l'ouest, la cuisine au milieu, l'entree-bureau a l'est ; des meubles contre les murs, les portes libres
    for q, x, y, s in (("Bed_2", 162.2, 222.2, 0), ("shelves_2", 166.4, 222.2, 0), ("Table_wood_2x2_1", 162.2, 229.6, 0),
                       ("Kitchen_stove_8", 173.2, 222.2, 0), ("Fridge_1_top", 175.8, 222.2, 0), ("sofa_3x1_24", 174.4, 230.4, 0),
                       ("shelves_1", 184.2, 229.8, 0), ("locker_1", 191.2, 222.2, 0), ("Table_wood_4x2_1", 189.6, 229.6, 0)): C.coin(q, x, y, s)
    C.pose("Table_wood_4x2_1", 177.4, 228, 0); C.pose("Chair_fell", 179, 229.4, .7, "map_decor"); C.pose("Chair_fell", 166.8, 228.8, 2.3, "map_decor")
    for q, x, y, a in (("case_files", 190.4, 230.4, .4), ("papers", 185.6, 223.6, 1.3), ("Clothes_17", 164.6, 226.2, .8), ("Backpack_3", 167.6, 224.6, 2)): C.pose(q, x, y, a, "map_decor")
    # la peniche, a quai devant l'ecluse, encore chargee
    C.tapis(156, 204, 176, 212, 22); C.cadre(156, 204, 176, 212, GARDE)
    for q, x, y, a in (("wooden_box_10", 159, 206, .05), ("wooden_box_3", 159.4, 209.6, 1), ("barrel_3", 162.6, 205.8, 0), ("barrel_4", 164, 206.2, 0), ("Pile_wood_big_3", 166.8, 209.4, .1), ("Pile_wood_big_4", 169.4, 209, 1.1), ("wooden_box_10", 173, 206.2, 1.1), ("barrel_3", 173.6, 210, 0)): C.pose(q, x, y, a)
    # l'ecluse : une passerelle de fer entre deux tetes de beton
    C.tapis(178, 200, 182, 216, DALLE); C.tapis(178, 203, 182, 213, METAL); C.ligne(178, 203, 178, 213, GARDE); C.ligne(182, 203, 182, 213, GARDE)

    # ================= corps, armes et soins =================
    R.seed("corps T6")
    # K6 : les officiers de l'etat-major, le poste de secours
    mort(202.6, 264.4, "merc", (entame("hk417", "7.62x51MM", 8, "extended_magazine"),), (cal762, 10), rot=.3)
    mort(207.4, 266.2, "bodyg", (soin,), (neuf, 10), rot=1.1)
    mort(197.4, 266.8, "merc", (gilet,), (cal556, 12), rot=2.4)
    mort(214.4, 236.4, "bodyg", (soin,), (soin,), rot=.8)       # l'infirmerie : le coin calme
    mort(176.4, 261.4, "truck", (neuf, 8), (cal12, 4), rot=1.5)
    mort(192.4, 258.6, "merc", (entame("ar15", "5.56x45MM", 12, "reflex_sight"),), rot=.2)
    # le pont : l'equipage du char
    mort(200.4, 206.4, "merc", (entame("famas", "5.56x45MM", 9, "foregrip"),), (cal556, 8), rot=1.8)
    mort(198.4, 216.4, "truck", (soin,), (neuf, 6), rot=.5)
    # B : la maison de l'eclusier et la peniche
    mort(186.4, 228.4, "ped3", (soin,), (neuf, 5), rot=2.1)
    mort(166.4, 226.4, "ped1", (neuf, 4), rot=.9)
    mort(188.4, 224.4, "truck", (cal12, 5), (soin,), rot=1.3)
    corps(180.4, 226.4, "ped2", rot=.4); corps(204.4, 212.4, "merc", rot=2.7)

    # ================= infectes : 20, le premier tank =================
    R.seed("infectes T6")
    for x, y, q in ((180.4, 240.4, [n, n]), (195.4, 242.4, [n, r]), (208.4, 250.4, [r, n]),
                    (188.4, 252.4, [n]), (176.4, 244.4, [n, c]), (200.4, 232.4, [r]),
                    (214.4, 244.4, [n, h]), (192.4, 228.4, [n]), (170.4, 236.4, [r, n]),
                    (200.4, 220.4, [n, x_]), (198.4, 216.4, [r]), (186.4, 224.4, [n, c]),
                    (166.4, 228.4, [n]), (176.4, 224.4, [r, n]), (190.4, 216.4, [n])):
        C.groupe(x, y, q)
    C.ennemi(196.4, 244.4, t)       # le premier tank, pres du poste de commandement

    # ================= lumieres =================
    R.seed("lumieres T6")
    for x, y, a in ((176.4, 236.4, 1), (188.4, 236.4, 1), (200.4, 236.4, 3), (212.4, 236.4, 3),
                    (176.4, 252.4, 1), (188.4, 252.4, 1), (200.4, 252.4, 3), (212.4, 252.4, 3),
                    (176.4, 266.4, 1), (194.4, 266.4, 1), (210.4, 266.4, 3)):
        reverbere(x, y, CHAUD, a, 190)
    reverbere(202.4, 208.4, FROID, 1, 215)      # le projecteur sur le char du pont
    C.lampe(202.4, 264.4, "lights_2_cold", 150, FROID, 0, .9)   # l'etat-major
    C.lampe(215.4, 238.4, "lights_2_cold", 100, CHAUD, 0, .8)   # l'infirmerie
    C.lampe(180.4, 226.4, "lights_2_cold", 90, FROID, 0, .6, True)  # la maison de l'eclusier
    C.feu(196.4, 218.4); C.feu(204.4, 204.4)

    # ================= culs-de-sac : fermes a l'entree, ou un mort et ce qu'il portait au fond (en dernier : les tirages d'avant ne bougent pas) =================
    R.seed("impasses T6")
    mort(190.2, 218.6, "ped1", (soin,), (neuf, 10), rot=1.3)      # le bout du quai, cote ecluse
    mort(213.6, 268.0, "merc", (soin,), (cal762, 10), rot=1.2)    # derriere la tente de l'etat-major
    mort(163.6, 218.6, "truck", (soin,), (cal12, 6), rot=.6)      # le bout du quai, derriere la maison de l'eclusier
    mort(163.8, 228.4, "ped4", (soin,), (cal12, 4), rot=2.2)      # la chambre de l'eclusier

    # ================= la voie libre : A puis B, on avance droit (terrain.degager ; rien n'est tire au sort) =================
    voie_B = [(217.5, 228.5, 200.5, 228.5), (200.5, 252.5, 180.5, 252.5), (180.5, 252.5, 180.5, 200.5)]
    degager("T6", [(217.5, 252.5, 200.5, 252.5), (200.5, 252.5, 200.5, 200.5)], part=.35)
    degager("T6", voie_B, part=.35, tout=True)
    abriter("T6", .5)          # moins de paquets dans la rue : des infectes attendent dans les pieces (terrain.abriter)
