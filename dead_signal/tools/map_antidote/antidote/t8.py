"""La base militaire, de K8 au bunker : trois ambiances sur l'allee (le quartier des casernes, la place d'armes, le depot de carburant) ; au nord, l'atelier,
le parc de vehicules, le magasin et la quarantaine (B). Zones, axes de A et de B : outils.TRONCONS["T8"].

Ce qui s'est passe. La base a ferme son portail aux civils et a la colonne en retraite. Un camion l'a enfonce ; tout ce qui suivait est entre derriere lui.
Dedans, on enterrait deja les premiers morts sur la place d'armes et on attendait des helicopteres qui ne sont pas venus. Les defenses regardent donc le sud
et l'est, et reculent vers le bunker, a l'ouest.

K8, repere : le camion encastre dans le portail, entre deux miradors dont les projecteurs blancs balaient encore la foret."""
from antidote.outils import *
from antidote.terrain import abriter, degager
from antidote.t7 import BRUN, CHAUSSEE, D_ROUTE, OUVERT_BOIS, PLANCHES, bruit, foret, futaie, ovale, peindre_herbe, rect, taillis

n, r, t, c, h, x_ = "normal", "sprinter", "tank", "spitter", "screamer", "exploder"
TOIT, GRIS, TOLE, PILIER, RAMBARDE = 1392, 1384, 1397, 26, 28                                                             # toit des batiments fermes, dalle claire de la place, tole ; murs : pilier de cloture, garde-corps
M1, M2, METAL = "Door_metal_1", "Door_metal_2", dict(virtualHeight=290)                                                    # un conteneur cache la vue


def bloc(x0, y0, x1, y1, mur=BETON): C.trou(x0, y0, x1, y1); C.piece(x0, y0, x1, y1, mur, TOIT, toit=False)              # batiment ferme, toit gris comme sur les cartes du jeu
def salle(x0, y0, x1, y1, mur, sol): C.trou(x0, y0, x1, y1); C.piece(x0, y0, x1, y1, mur, sol)                            # batiment ou l'on entre
def rue(x0, y0, x1, y1, t=ROUTE): C.tapis(x0, y0, x1, y1, t)
def conteneur(q, x, y, a=0): C.pose(q, x, y, a, **METAL)
def disque(x, y, q, t): C.sol[ovale(x, y, q, q) < 1] = t


def mirador(x0, y0, sud=True, force=1.0):
    """Tour de guet, 5 x 5 : plancher, garde-corps, mitrailleuse et projecteur."""
    C.trou(x0, y0, x0 + 4, y0 + 4); C.tapis(x0, y0, x0 + 4, y0 + 4, PLANCHES); C.cadre(x0, y0, x0 + 4, y0 + 4, RAMBARDE)
    for x in (x0, x0 + 4):
        for y in (y0, y0 + 4): C.mur[y, x] = PILIER
    A.mitrailleuse(C, x0 + 2.5, y0 + (3 if sud else 2), 0 if sud else 2); C.pose("wooden_box_8", x0 + 1.6, y0 + (1.6 if sud else 3.4), 0)
    reverbere(x0 + 2.5, y0 + (4.4 if sud else .6), (225, 232, 245), 3 if sud else 1, 300, force)


def citerne(x, y, q):
    """Cuve de carburant vue de dessus : tole claire, garde-corps, trou d'homme."""
    m = ovale(x + .5, y + .5, q + .5, q + .5) < 1; C.mur[m] = 0; C.sol[m] = TOLE; bord = m & ~(ovale(x + .5, y + .5, q - .55, q - .55) < 1); C.mur[bord] = RAMBARDE
    C.pose("Barrel_top_1", x + .5, y + .5, 0); C.pose("wooden_ladder_1", x + .5, y + q - 1.2, 1, "map_decor")


with troncon("T8") as T:
    # ================= sols, cloture, foret autour =================
    zs, base, nord, est = rect(343, 147, 400, 199), rect(137, 25, 385, 146), rect(137, 20, 400, 24), rect(386, 20, 400, 146)
    C.mur[zs] = 0; C.sol[zs] = TERRE; d = foret(zs, OUVERT_BOIS, 73); o = OUVERT_BOIS & zs
    C.sol[o] = TERRE; C.sol[o & (bruit(75, 5) > .42) & (D_ROUTE > 6)] = HERBE; C.sol[zs & CHAUSSEE] = ROUTE[0]
    C.tapis(343, 198, 400, 199, DALLE); C.mur[198:200, 343:401] = 0; C.ligne(343, 197, 400, 197, FOURRE)
    C.mur[base | nord | est] = 0; C.sol[nord | est] = TERRE; C.sol[(nord | est) & (bruit(74, 6) > .3)] = HERBE; C.sol[base] = DALLE
    C.ligne(137, 25, 385, 25, GRILLE); C.ligne(137, 146, 385, 146, GRILLE); C.ligne(385, 25, 385, 146, GRILLE); C.trou(352, 146, 368, 146)
    for x in range(137, 386, 8): C.mur[25, x] = PILIER; C.mur[146, x] = PILIER if not 351 < x < 369 else 0
    for y in range(33, 146, 8): C.mur[y, 385] = PILIER
    C.mur[146, 351] = C.mur[146, 369] = PILIER

    # ================= voirie : l'allee, la place d'armes, les cours =================
    rue(355, 129, 365, 146); rue(355, 96, 365, 146); rue(274, 96, 365, 104); rue(137, 96, 207, 104)
    for x0, y0, x1, y1 in ((353, 105, 354, 128), (366, 92, 367, 128), (274, 92, 354, 95), (274, 105, 352, 108), (137, 92, 207, 95), (137, 105, 207, 108)): C.tapis(x0, y0, x1, y1, TROTTOIR)
    for x in [*range(139, 206), *range(276, 352)]:
        if x % 9 < 5: C.sol[100, x] = LIGNE_H
    for y in range(106, 150):
        if y % 9 < 5: C.sol[y, 360] = LIGNE_V
    C.tapis(354, 76, 368, 91, ROUTE)

    # ================= murs entre les quartiers =================
    for x0, x1 in ((137, 241), (249, 353), (369, 384)): C.ligne(x0, 75, x1, 75, BETON)                                      # le mur d'enceinte technique : B passe au nord, A au sud ; deux ouvertures, la traverse et le passage de service
    for y0, y1 in ((25, 65), (75, 91), (109, 146)): C.ligne(137, y0, 137, y1, BETON)
    bloc(343, 76, 353, 91); bloc(369, 76, 384, 91); bloc(346, 40, 384, 51); bloc(303, 28, 345, 50); bloc(182, 28, 233, 50); bloc(138, 28, 181, 55)
    C.ligne(234, 40, 302, 40, GRILLE)                                                                                                    # le parc est clos au nord : la rangee de vehicules et le mirador restent derriere la grille
    bloc(334, 109, 349, 127, BRIQUE2); bloc(371, 108, 384, 124, BRIQUE2); bloc(308, 76, 317, 84, BRIQUE2); bloc(249, 76, 271, 91, BRIQUE2); bloc(212, 76, 241, 91, BRIQUE2); bloc(272, 76, 284, 80); bloc(138, 76, 167, 91); bloc(208, 76, 211, 91)
    C.ligne(273, 109, 273, 145, GRILLE); C.ligne(207, 109, 207, 145, GRILLE); C.ligne(342, 128, 342, 145, BETON); C.ligne(274, 128, 341, 128, GRILLE)

    # ================= K8 : le portail force =================
    mirador(345, 140); mirador(373, 140)
    A.camion(C, 365, 148, 2.14); C.pose("roadblock_3", 361.4, 142.8, .8); C.pose("roadblock_6", 367, 141.4, 1.3); C.pose("street_slate_2", 360.6, 145.6, .7, "map_decor"); verre(362, 143, 5)
    A.rangee(C, A.barbeles, 344.6, 148.6, 3); A.rangee(C, A.barbeles, 371, 148.6, 3); A.barbeles_tombes(C, 353.4, 148.8, .2); A.barbeles_tombes(C, 357.6, 150.4, -.3)
    nid(354.8, 154); nid(367.4, 159.4, -.1); A.herisson(C, 349.4, 163.4, .4); A.herisson(C, 354, 169.6, .1); A.barbeles(C, 361.4, 163.4, .1); A.barbeles_tombes(C, 358, 164, -.2); A.barbeles(C, 349.6, 159.6, .1)
    C.piece(345, 150, 350, 155, BRIQUE2, 932); C.trou(350, 152, 350, 153); C.ligne(346, 155, 348, 155, VITREC); C.pose("table_office_27", 346.8, 151.6); C.pose("Chair_fell", 348.4, 153.6, .6, "map_decor")   # la guerite
    # la colonne des civils, refoulee ; ils sont morts devant la grille
    voiture("Car_2", 371.6, 168.6, NORD + .3, bagages=4); voiture("Car_8_3", 352.4, 172.8, NORD - .22, bagages=4); A.voiture_brulee(C, 369.4, 178.4, 1.7, 2); voiture("Car_6_4", 351.8, 183.4, NORD + .1, bagages=3); verre(370, 165, 4)
    mort(357.4, 167.6, "ped2", (neuf, 7)); mort(365.4, 172.6, "ped4", (soin,)); mort(358.6, 177, "police", (neuf, 12)); mort(355.8, 152.4, "merc", (cal556, 15), rot=2); mort(364.4, 157.4, "merc", (cal12, 6), rot=1.7); mort(352.4, 151.6, "merc", (AR15,), (cal556, 12), rot=.5)
    C.semer(SANG, 351, 147, 370, 172, 5, 0); C.semer(["casing_556_3_1", "casing_762_1_1"], 352, 150, 370, 160, 4, 0); debris(349, 156, 371, 186, 5)
    # la cour du portail : une chicane, le corps de garde et son armoire a pharmacie (le coin calme)
    A.rangee(C, A.sacs, 354.6, 136.8, 2); A.sacs_angle(C, 360, 137, 1); A.rangee(C, A.sacs, 361.4, 131.6, 2); A.barbeles_tombes(C, 356.6, 131.8, .1); A.blinde(C, 347.2, 133.4, .06); A.caisse(C, 351, 129.6, 0, 1); A.caisse(C, 350.3, 137.8, 1, 2)
    salle(371, 126, 384, 137, BRIQUE2, 932); C.porte(371, 131, "v", M1); C.ligne(371, 134, 371, 136, VITRE); C.ligne(374, 137, 378, 137, VITREC)
    C.pose("table_office_9", 375.6, 134.6, 0); C.pose("monitor_4", 374.8, 134.6, 0, "map_decor"); C.pose("radio_1", 376.6, 134.6, .1, "map_decor"); C.coin("big_locker_grey_1", 372.2, 127.1); C.coin("big_locker_white_1", 381.2, 127.1); C.coin("locker_series", 376.4, 127.1); C.pose("bed_single_1", 382.7, 133, 0); C.pose("office_chair_1", 376, 132.6, 2, "map_decor")
    mort(379.4, 131.4, "bodyg", (soin,), (soin,), (gilet,), pose="3_8", rot=.2); debris(372, 128, 383, 136, 4)

    # ================= A, premier quartier : les casernes =================
    for y0 in (105, 117): C.tapis(350, y0 + 4, 352, y0 + 10, HERBE); C.tapis(368, y0 + 4, 370, y0 + 10, HERBE)
    A.blinde_epave(C, 358.6, 119, .24); C.feu(364.6, 121.8, 170); A.sacs(C, 364.4, 111.4, .1); A.sacs(C, 367.2, 111.8, .04); C.pose("roadblock_6", 354.6, 109.4, .2); A.herisson(C, 361, 107.4, .2)
    mort(363.2, 113.8, "merc", (cal556, 15)); C.semer(TACHES, 354, 112, 366, 127, 4, 0)
    voiture("police_car_3", 381, 96.8, OUEST + .04); voiture("Car_9_4", 381.6, 103.4, OUEST - .1); C.tapis(372, 93, 384, 107, ROUTE)
    for y in (100, 106): C.ligne(376, y, 384, y, 0); C.sol[y, 376:385] = LIGNE_H
    # dortoir (nord) : lits en deux files, douches a l'est
    salle(318, 76, 342, 91, BRIQUE2, 932); C.porte(326, 91, "h", M1); C.ligne(320, 91, 323, 91, VITREC); C.ligne(329, 91, 332, 91, VITRE); C.ligne(334, 76, 334, 91, BRIQUE2); C.porte(334, 88, "v"); C.tapis(335, 77, 341, 90, 929)
    for x in (320.4, 323.4, 326.4, 329.4, 332.4): C.pose(R.choice(("prison_bed_1", "prison_bed_2")), x, 79.2, 0)
    for x in (320.4, 323.4): C.pose(R.choice(("prison_bed_1", "prison_bed_2")), x, 85.4, 0)
    C.pose("bed_single_3", 331, 84.6, .6); C.coin("locker_series", 319.2, 88.9); C.pose("Backpack_5", 325.4, 82.6, 1, "map_decor"); C.pose("Boots_1", 328, 86, .4, "map_decor")
    for y in (78.4, 81): C.pose("Shower_1", 340.4, y, 1)
    for x in (336, 338): C.pose("Toilet_1", x, 77.8, 0)
    C.pose("Sink_1", 340.6, 85, 1); C.pose("Sink_1", 340.6, 87, 1); C.semer(SANG, 335, 78, 341, 90, 3, 0); C.tapis(319, 87, 319, 87, 932)
    mort(329.4, 87.6, "merc", (cal556, 15), (soin,)); mort(338.4, 84.6, "merc", (cal12, 6), pose="1_15"); debris(319, 77, 333, 90, 5)
    # l'infirmier a ouvert le jardin entre deux batiments : la facade recule
    C.tapis(308, 85, 317, 91, HERBE); C.pose("tree_3_4", 312.6, 88, .3, "map_decor_fade"); C.pose("park_bench_1", 315, 91.6, 0); C.ligne(308, 85, 317, 85, FOURRE)
    # salle de sport et foyer (nord) : on y a dormi les derniers jours, entre les machines
    salle(285, 76, 307, 91, BETON, 1355); C.porte(292, 91, "h", M2); C.ligne(287, 91, 289, 91, VITREC); C.ligne(299, 76, 299, 91, BETON); C.trou(299, 83, 299, 86); C.tapis(300, 77, 306, 90, 893); C.ligne(302, 91, 305, 91, VITREC)
    for x, q in ((286.4, "barbell_plate_rack_3_4"), (289, "barbell_plate_rack_2_6"), (291.6, "barbell_plate_rack_3_11"), (294.2, "barbell_plate_rack_1_4")): C.coin(q, x, 77.1)
    for x, y, q, a in ((288, 81.4, "exercise_bench_2", 0), (291.2, 81.6, "exercise_bench_5", .06), (294.6, 81.2, "exercise_bench_2", -.3), (287, 86.4, "Treadmill_1", 0), (289.8, 86.4, "Treadmill_1", 0), (296.8, 79, "punching_bag_top", 0), (297, 88.4, "exercise_bike_1", 1)): C.pose(q, x, y, a)
    for x, y, q, a in ((295.4, 84.8, "mattress_single_12", .9), (295.6, 88.2, "mattress_single_14", .1), (293, 84.4, "Dumbbells_stuff_1", 0), (290.4, 83.8, "boxing_gloves", 1), (294, 86.6, "Backpack_10", 2)): C.pose(q, x, y, a, "map_decor")
    C.pose("fusball_1", 303.6, 80.6, .12); C.pose("sofa_3x1_24", 305.8, 86, 1); C.pose("tv_table", 300.8, 88.6, 1); C.coin("Fridge_1_top", 304.6, 77.1); C.pose("vending_machine_nice1", 301, 78, 0, "vending_machine"); C.pose("Chair_fell", 302.6, 84.6, .7, "map_decor")
    mort(292.6, 88, "merc", (gilet,), (cal12, 4)); mort(302.8, 87.6, "bodyg", (cal762, 6), (soin,), rot=1.2); C.semer(SANG, 287, 79, 306, 90, 3, 0); debris(286, 77, 306, 90, 4)
    # le jardin du mess : arbres, bancs
    C.tapis(272, 81, 284, 91, HERBE); C.ligne(272, 81, 272, 91, FOURRE)
    for q, x, y in (("tree_3_3", 276, 85), ("tree_1_3", 281.6, 84.6), ("tree_1_2", 280.4, 89.4)): C.pose(q, x, y, R.uniform(0, 4), "map_decor_fade")
    C.pose("park_bench_1", 275.4, 91.4, 0); C.pose("park_bench_3", 283, 91.2, .1)
    # cantine (sud) : on y entre par la rue, on en sort sur la cour d'exercice
    salle(301, 109, 333, 127, BRIQUE2, 934); C.porte(327, 109, "h", M1); C.porte(301, 122, "v", M1); C.ligne(314, 109, 323, 109, VITREC); C.ligne(312, 109, 312, 127, BRIQUE2); C.trou(312, 121, 312, 124)
    for x in (318, 326.4):
        for y in (113.4, 117.4, 121.4): C.pose("Table_wood_6x2_5", x + R.uniform(-.3, .3), y, R.uniform(-.05, .05)); C.pose(R.choice(("Chair_fell", "Chair_2", "Chair_3")), x + R.uniform(-2, 2), y + 1.7, R.uniform(0, 4), "map_decor")
    for x, q in ((302.4, "restaurant_oven_4"), (305, "restaurant_oven_1"), (307.6, "restaurant_stuff_2")): C.coin(q, x, 110.1)
    C.coin("Fridge_1_top", 309.4, 110.1); C.pose("restaurant_stuff_7", 306, 115.6, 0); C.pose("restaurant_stuff_8", 308.4, 115.6, 0); C.coin("kitchen_dishwasher_3_1", 302.2, 125); C.coin("freezer_empty", 305, 125); C.coin("Trash_can_2", 329, 125.2)
    mort(321.8, 119.4, "merc", (SAIGA,), (cal12, 8), rot=1); mort(306.4, 119, "truck", (soin,), (soin,)); C.semer(SANG, 302, 111, 332, 126, 3, 0); debris(302, 110, 332, 126, 5)
    # cour d'exercice : parcours, cibles, ouverte sur la rue
    C.tapis(274, 109, 300, 127, BRUN); C.ligne(274, 109, 281, 109, MURET); C.ligne(292, 109, 300, 109, MURET)
    for x, y0, y1 in ((279, 113, 118), (285, 117, 123), (291, 113, 117)): C.ligne(x, y0, x, y1, MURET)
    for k, (x, y) in enumerate(((282, 113.4), (282.4, 116), (287.6, 114.4), (286.7, 117.4), (287.8, 120.4), (275, 121))): C.pose("tire_%d" % (6 + k % 3), x, y, R.uniform(0, 4))
    for x in (276, 281, 289, 296): C.pose("target_big_1", x, 126.6, 0)
    C.pose("wooden_box_6", 295, 121.6, .1); C.pose("Pile_wood_big_3", 296, 113.4, .3); mort(294.4, 118.4, "merc", (cal556, 15), (neuf, 12)); C.semer(["Dirt_dump_1", "Dirt_dump_2"], 275, 111, 300, 126, 5, 0)
    # la rue : trois barrages tenus l'un apres l'autre, en reculant vers l'ouest ; on les contourne d'un cote puis de l'autre
    A.camion(C, 337, 103.6, 1.12); A.blinde(C, 325.6, 105.2, .94); nid(330.6, 100.6, -1); A.barbeles_tombes(C, 341.4, 96.4, .8); mort(329, 98.4, "merc", (cal556, 15), rot=1.1)
    A.camion(C, 313, 96.8, .9); A.sacs(C, 306.4, 98, 1); A.sacs(C, 306.6, 101, 1.06); A.barbeles(C, 309, 101, 1.1); A.caisse(C, 304.2, 97, 1, 1); mort(303.6, 101.4, "merc", (soin,), (cal556, 9), rot=.7); A.voiture_brulee(C, 319.6, 106.4, .86, 3)
    A.char(C, 291.4, 103.4, 2.9); A.sacs(C, 281, 97.6, 1); A.sacs(C, 281, 100.6, 1); A.mitrailleuse(C, 279, 99, 3); A.herisson(C, 284.8, 100.3, .2); mort(278.4, 101.6, "merc", (cal762, 12), rot=.9)
    C.semer(SANG, 276, 93, 365, 107, 7, 0); C.semer(["casing_556_3_1", "casing_762_1_1"], 278, 94, 340, 106, 6, 0); debris(276, 93, 365, 107, 6)

    # ================= A, deuxieme quartier : la place d'armes =================
    C.tapis(208, 92, 272, 145, TROTTOIR); C.tapis(212, 95, 269, 128, GRIS); C.tapis(242, 75, 248, 94, ROUTE)
    C.tapis(208, 137, 272, 145, HERBE); C.tapis(249, 131, 272, 136, HERBE); C.ligne(250, 133, 257, 133, FOURRE); C.ligne(263, 133, 270, 133, FOURRE)
    C.ligne(208, 130, 272, 130, GRILLE)                                                                                                    # la lisiere sud est closee : herbes, arbres et mirador restent derriere la grille
    for x in range(214, 268, 9): C.sol[95:129, x] = TROTTOIR
    # le monument du regiment, le mat abattu et son etendard
    disque(246, 113, 5, TROTTOIR); disque(246, 113, 3.6, 1396)
    for a in range(0, 360, 45): C.pose("roadblock_1", 246 + 4.6 * C.cos(a * C.pi / 180), 113 + 4.6 * C.sin(a * C.pi / 180), a / 90 + 1) if a not in (0, 180, 270) else None
    C.pose("Statue_7_Wolf", 246, 113.4, 0); reverbere(246, 110, (225, 232, 245), 1, 260)
    for k in range(3): C.pose("wooden_ladder_1", 242.6 - k * 3.1, 110.4 - k * 2.5, .43, "map_decor")
    C.pose("carpet_20", 232.4, 104.2, .7, "map_decor")
    # l'enterrement : des cercueils en rang devant le monument, bouscules quand la foule est entree
    for i, x in enumerate((253.8, 260.6, 267.4)):
        for j, y in enumerate((103.4, 107, 110.6, 114.2)):
            if (i, j) in ((0, 2),): continue
            k = R.random() < .3; C.pose("wooden_box_10" if (i + j) % 3 else "wooden_box_3", x + R.uniform(-.1, .1) + .5 * k, y, (.35 if k else 0) + R.uniform(-.02, .02))
    for y in (102, 105.4, 109): C.pose(R.choice(("Chair_2", "Chair_fell", "Chair_halfside")), 251.6 + R.uniform(-.4, .4), y, R.uniform(0, 4), "map_decor")
    mort(262.6, 112.4, "bodyg", (cal556, 15), pose="3_8", rot=1); mort(252.8, 115.4, "merc", (FAMAS,), (cal556, 15), rot=.4)
    # les camions de l'evacuation, moteur vers le portail
    A.camion(C, 233.6, 98.6, 3.04); A.camion(C, 219.6, 99.2, 2.94); A.blinde(C, 250, 97, 3.3); C.semer(BAGAGES, 214, 101, 240, 106, 5, 5, "map_decor"); mort(226.4, 102.4, "ped3", (soin,), (neuf, 12)); A.caisse(C, 240, 102, .4, 2)
    # l'heliport : le H, les feux rouges, et ceux qui attendaient — tout au nord de la grille de lisiere (y 130)
    C.tapis(212, 124, 247, 129, GRIS); disque(225, 120, 10, ROUTE[0]); disque(225, 120, 9.2, 1396); disque(225, 120, 8.2, ROUTE[0]); C.tapis(221, 116, 222, 123, TOLE); C.tapis(227, 116, 228, 123, TOLE); C.tapis(222, 119, 227, 120, TOLE)
    for a in range(20, 380, 60): C.lampe(225 + 9.6 * C.cos(a * C.pi / 180), 120 + 9.6 * C.sin(a * C.pi / 180), "lights_4_cold", 70, ROUGE, 0, .9, a == 140)
    nid(216.4, 126.6, .5); nid(236.6, 126.8, -.6); mirador(209, 139)
    for x, y, q, butin in ((223.8, 126.6, "bodyg", ((G36,), (cal556, 15))), (228.6, 126.4, "ped1", ((soin,),)), (219.6, 123, "ped4", ((neuf, 12),)), (231.4, 122, "merc", ((cal762, 12), (soin,)))): mort(x, y, q, *butin)
    C.semer(BAGAGES + ["casing_flaregun"], 217, 117, 234, 129, 6, 5, "map_decor"); C.semer(SANG, 210, 94, 270, 134, 7, 0); C.semer(["casing_556_3_1", "casing_762_1_1"], 214, 126, 240, 129, 4, 0); debris(210, 94, 270, 134, 5)
    for q, x, y in (("tree_3_3", 212.6, 137.6 + 6), ("tree_3_4", 222, 141.6), ("tree_1_3", 230, 140.4), ("tree_3_2", 239, 141.8), ("tree_1_4", 247.4, 140.6), ("tree_3_4", 256.6, 141.4), ("tree_3_3", 266.6, 140.8)): C.pose(q, x + (6 if x < 213 else 0), y, R.uniform(0, 4), "map_decor_fade")
    for x in (253, 260, 267): C.pose("park_bench_1", x, 128.4, 0)

    # ================= A, troisieme quartier : antenne et depot de carburant =================
    salle(189, 77, 207, 91, BETON, 1140); C.porte(202, 91, "h", M1); C.porte(189, 86, "v", M1); C.ligne(193, 91, 198, 91, VITREC); C.ligne(198, 77, 198, 85, BETON)      # les transmissions
    for x, q in ((190.2, "server_rack_1"), (192.4, "server_rack_3"), (194.6, "server_rack_5"), (199.4, "server_rack_4"), (201.6, "server_rack_1")): C.coin(q, x, 78.1)
    C.pose("table_office_21", 203.6, 81.2, 1); C.pose("monitor_4", 203.4, 81.4, 1, "map_decor"); C.pose("radio_3", 203.6, 83.4, 1, "map_decor"); C.pose("table_office_15", 193.6, 88.6, 2); C.pose("Laptop_1", 192, 88.6, 2, "map_decor"); C.pose("office_chair_2", 201.4, 82.8, 3, "map_decor")
    mort(200.6, 86.2, "bodyg", (MP5_TAMBOUR,), (neuf, 19)); mort(194, 83.4, "merc", (soin,), (cal12, 6)); debris(190, 78, 206, 90, 5)
    # le pylone, vu de dessus : quatre pieds, deux cadres, le feu rouge en haut ; ce qui guide vers le bunker
    C.ligne(168, 92, 188, 92, GRILLE); C.trou(182, 92, 186, 92); C.ligne(168, 76, 168, 92, BETON); C.tapis(170, 77, 181, 89, GRIS)
    for a, m in ((5, 27), (3, RAMBARDE), (1, 27)): C.cadre(176 - a, 83 - a, 176 + a, 83 + a, m)
    for a in (5, 3):
        for x in (176 - a, 176 + a):
            for y in (83 - a, 83 + a): C.mur[y, x] = PILIER
    C.mur[83, 176] = PILIER; C.mur[82, 176] = C.mur[84, 176] = C.mur[83, 175] = C.mur[83, 177] = RAMBARDE
    C.lampe(176.5, 83.5, "prison_lights_1", 300, ROUGE, 0, 1.0); C.lampe(171.5, 78.5, "lights_4_cold", 90, ROUGE, 0, .8, True); C.lampe(181.5, 88.5, "lights_4_cold", 90, ROUGE, 0, .8, True); C.pose("Generator_1", 185.4, 79.4, 1)
    # les cuves derriere leur grillage ; la derniere a brule
    C.ligne(138, 109, 206, 109, GRILLE); C.tapis(138, 129, 206, 145, HERBE); C.ligne(138, 128, 206, 128, MURET)                              # le muret ferme aussi a l'ouest : les herbes du sud restent derriere
    for x in (197, 182, 167): citerne(x, 119, 6)
    for x in (189, 174): C.ligne(x, 119, x + 1, 119, RAMBARDE)
    tache(146, 118, 6.5, 6, 0); C.sol[109:128, 138:157][C.sol[109:128, 138:157] == 0] = 700
    for k in range(5): C.pose(R.choice(("street_slate_1", "street_slate_3")), 146 + 5.4 * C.cos(k * .7), 118 + 5 * C.sin(k * .7), k * .7 / 1.5708 + R.uniform(-.3, .3), "map_decor")
    C.feu(144, 113.6, 260); C.feu(149.4, 120.6, 200); C.trou(143, 109, 149, 109)
    for q, x, y in (("tree_3_3", 203, 138), ("tree_3_4", 190, 137.4), ("tree_1_3", 180, 139), ("tree_3_2", 169, 137), ("tree_3_3", 157, 138.6), ("tree_1_2", 147, 136.4)): C.pose(q, x, y, R.uniform(0, 4), "map_decor_fade")
    # la derniere ligne : conteneurs en chicane, camion-citerne couche en travers
    A.camion(C, 199.4, 102.6, .92); conteneur("Container_smallest_1_thin_y", 188.8, 102.2, .06); C.semer(TACHES, 180, 95, 200, 107, 4, 0)
    conteneur("Container_small_1_g", 176, 98, 1); conteneur("Container_smallest_1_y", 176.2, 93.8, .1); nid(172, 96.4, -1); A.barbeles_tombes(C, 180.4, 104.6, 1.1); A.barbeles_tombes(C, 180, 101.4, .9)
    conteneur("Container_small_1_r", 162.4, 104.4, 1.03); conteneur("Container_small_1", 158, 104.8, .96); A.char_epave(C, 144.6, 95.0, .88); A.herisson(C, 149.2, 106, .4); A.herisson(C, 166.8, 95, .1); A.barbeles_tombes(C, 156.4, 96.4, .7); A.sacs(C, 141.6, 105.4, 1); A.barbeles_tombes(C, 142, 102.2, 1.2)
    for x, y, q, butin in ((172.6, 99.4, "merc", ((cal762, 12), (cal556, 15))), (184.4, 98.4, "merc", ((cal12, 8),)), (165.4, 99.4, "bodyg", ((soin,), (soin,))), (195, 97.4, "truck", ((neuf, 12), (soin,))), (146.8, 103.4, "merc", ((cal556, 9), (gilet,)))): mort(x, y, q, *butin)
    C.semer(SANG, 140, 93, 206, 107, 6, 0); C.semer(["casing_556_3_1", "casing_762_1_1"], 150, 94, 182, 106, 4, 0); debris(140, 93, 206, 107, 5)

    # ================= B : passage de service, cour des hangars =================
    C.ligne(354, 84, 368, 84, GRILLE); C.trou(361, 84, 365, 84); C.pose("roadblock_3", 357, 86.4, .1); C.tapis(346, 52, 384, 74, 25)
    conteneur("container_big_1_g", 373, 56, 0); conteneur("container_big_1_thin_r", 372.4, 60.6, .05); conteneur("Container_small_1_y", 382, 70.8, 1); conteneur("Container_smallest_1_r", 372, 72.4, .2)
    C.pose("forklift_1_body", 367.6, 66.4, 1.2); C.pose("Pallet_8", 363.4, 64.8, .2); C.pose("wooden_box_4", 366.4, 71.6, .1); C.pose("street_dumpster_1", 349, 52.3, 0); A.camion(C, 356, 57.4, 1.05); A.caisse(C, 349.2, 73.6, 0, 1)
    mort(369.2, 63.4, "truck", (cal12, 6), (soin,)); debris(348, 53, 383, 74, 7); C.semer(SANG, 348, 54, 370, 74, 4, 0)
    # --- atelier des blindes ---
    salle(303, 51, 345, 74, BETON, 75); C.trou(345, 61, 345, 67); C.trou(303, 56, 303, 62); C.ligne(334, 51, 334, 58, BETON); C.ligne(334, 58, 345, 58, BETON); C.porte(339, 58, "h", M1)
    C.tapis(319, 62, 321, 73, 700); A.char(C, 320.4, 67.6, .02); A.blinde_epave(C, 310.6, 68.4, .06); A.camion(C, 330.4, 67.6, .04); C.pose("cnc_machine_3", 326.4, 58.2, 0); C.pose("Pallet_10", 314.4, 60.6, .2)
    for x, q in ((304.4, "shelves_10"), (307.4, "toolbox_6"), (310, "cnc_machine_2"), (315, "milling_machine_3"), (319, "shelves_4"), (322, "toolbox_9"), (325, "shelves_5"), (329, "bandsaw_heavy")): C.coin(q, x, 52.1)
    for x, y, q in ((338.4, 72.6, "tire_8"), (341.6, 72.4, "tire_7"), (343, 69.4, "Barrel_top_1"), (305, 72.6, "tire_6"), (315.4, 72.6, "barrel_4")): C.pose(q, x, y, R.uniform(0, 4))
    C.pose("table_office_9", 338, 54, 0); C.coin("locker_series", 340.2, 52.1); C.pose("welding_machine_1", 316, 65, 1, "map_decor"); C.semer(TACHES, 305, 56, 343, 73, 6, 0); C.semer(["tools_1", "tools_2", "tools_3", "tools_7", "Paper_1"], 305, 54, 332, 72, 6, 5, "map_decor")
    mort(337.4, 56, "bodyg", (cal556, 15), (soin,)); mort(325.6, 63.4, "truck", (cal12, 8), rot=1); mort(306.4, 64.4, "merc", (cal762, 12)); debris(304, 53, 333, 73, 5)
    # --- parc de vehicules : tout est parti, sauf ce qui ne roulait plus ---
    C.tapis(234, 26, 302, 74, ROUTE); C.tapis(234, 26, 302, 27, HERBE)
    for x in range(236, 303, 6): C.sol[29:41, x] = LIGNE_V
    for x, f, a in ((239.6, A.camion, .02), (245.6, A.camion, -.03), (251.4, A.blinde, .04), (263.6, A.camion, 0), (269.4, A.blinde_epave, .1), (281.6, A.char, .02), (293.4, A.camion, -.05), (299.4, A.blinde, .03)): f(C, x, 35.4 + R.uniform(-.3, .3), a)
    A.char(C, 290.4, 53, 1.1); A.camion(C, 274.4, 50, 2.3); A.camion(C, 266, 66.4, 1.3); A.voiture_brulee(C, 283, 66.6, 2.2, 1); A.blinde(C, 254.4, 55.4, 1.9); A.camion(C, 241.8, 54.6, .3); conteneur("Container_small_1_g", 296, 70.4, .04); conteneur("Container_smallest_1_thin_g", 257.6, 71, 1.1)
    for x, y, q, a in ((236, 41.8, "street_water_container_1", 0), (236, 44, "street_water_container_2", 0), (239, 46, "Barrel_top_1", 0), (260, 45, "tire_8", .4), (286.4, 45.6, "tire_7", 1), (277, 71.6, "Pallet_10", .3), (235, 73.4, "wooden_box_6", 0)): C.pose(q, x, y, a)
    A.sacs(C, 240.4, 71.4, 1); A.sacs(C, 250.6, 71.8, 1); A.barbeles_tombes(C, 245, 73.4, .05)                              # on avait ferme la traverse vers la place
    for x, y, q, butin in ((260.4, 60.4, "merc", ((cal556, 15), (soin,))), (286, 60.4, "merc", ((cal12, 8),)), (243.4, 65, "merc", ((neuf, 12), (cal556, 9))), (278.6, 44.4, "bodyg", ((AR15,), (cal556, 15), (soin,)))): mort(x, y, q, *butin)
    C.semer(TACHES, 236, 42, 300, 72, 4, 0); C.semer(SANG, 236, 44, 300, 73, 4, 0); debris(236, 42, 300, 73, 5); mirador(273, 26, False, .7)
    # --- magasin general : les rayonnages ne laissent que des trouees ---
    salle(182, 51, 233, 74, BETON, 1333); C.trou(233, 60, 233, 65); C.trou(182, 66, 182, 71)
    for x, ys in ((226, (54.4, 58.4, 68.6, 72.2)), (219, (53.4, 61.4, 65.4, 72)), (212, (54.4, 58.4, 68.8, 72.2)), (205, (53.4, 57.4, 64.6, 71.6)), (198, (63.4,))):
        for y in ys: C.pose("Warehouse_shelves_%d" % R.randint(10, 29), x, y, 1 + R.uniform(-.02, .02))
    C.pose("Warehouse_shelves_24", 215.6, 71.4, .3); C.pose("Pallet_7", 229.6, 70.6, .1); C.pose("wooden_box_12", 208.6, 63, .3); C.pose("forklift_1_body", 190.6, 64.6, 2.2); C.semer(CARTONS + ["cardboard_5", "cardboard_9"], 184, 53, 231, 73, 4, 6, "map_decor")
    C.ligne(183, 60, 194, 60, BARREAUX); C.ligne(194, 51, 194, 60, BARREAUX); C.trou(194, 55, 194, 57); C.coin("big_locker_grey_1", 183.2, 52.1); A.caisse(C, 188.4, 53.4, 0, 2); A.caisse(C, 192, 53.4, 0, 1); C.coin("wooden_box_6", 183.2, 57.6)      # la reserve grillagee
    mort(189.4, 56.6, "bodyg", (HK417,), (cal762, 12), (soin,)); mort(215.6, 64.4, "merc", (cal556, 15)); mort(202, 61, "truck", (soin,), (neuf, 12)); debris(184, 53, 231, 73, 4); C.semer(SANG, 184, 60, 231, 73, 3, 0)
    # --- la quarantaine : la base enfermait ses propres mordus ---
    C.ligne(137, 56, 181, 56, BETON); C.tapis(138, 57, 181, 74, 25); salle(150, 57, 174, 67, BETON, 931); C.porte(174, 62, "v", M2); C.trou(150, 61, 150, 63)
    C.ligne(151, 60, 173, 60, BARREAUX); C.ligne(151, 64, 173, 64, BARREAUX)
    for x in (156, 162, 168): C.ligne(x, 57, x, 60, BETON); C.ligne(x, 64, x, 67, BETON)
    C.trou(158, 60, 160, 60); C.trou(164, 64, 166, 64)
    for x, y, q in ((153, 58.7, "ped3"), (171, 58.6, "merc"), (153.4, 65.8, "ped1"), (171, 65.8, "merc")): corps(x, y, q, rot=1); C.pose("mattress_single_12", x + 1, y, 1, "map_decor") if x < 160 else None
    C.pose("prison_toilet_4", 157.4, 58.8, 0)
    conteneur("Container_small_1_r", 162.6, 70, 0); conteneur("Container_small_1", 161.8, 73.2, .02); C.pose("street_dumpster_1", 178.6, 58.4, 0); C.pose("medical_trashcan", 172.6, 61, 0, "map_obstacle"); A.barbeles_tombes(C, 146, 69.4, 1.1); A.sacs(C, 143.4, 66, 1); A.sacs(C, 143.4, 73, 1)
    mort(159.4, 58.8, "merc", (cal12, 8), (soin,), pose="3_8", rot=1); mort(165, 66, "truck", (soin,), (cal556, 15), pose="3_8", rot=1); mort(141, 70, "merc", (cal556, 15), rot=1); C.semer(SANG, 151, 61, 173, 63, 4, 0); debris(139, 58, 149, 73, 3); debris(175, 58, 181, 73, 3)

    # ================= lumieres froides : la file de l'allee, puis presque rien au nord =================
    for i, y in enumerate((186, 174, 162)): reverbere(367.4 if i % 2 else 352.6, y, FROID, 2 if i % 2 else 0)
    for i, y in enumerate((134, 122.6, 110.6)): reverbere(353.6 if i % 2 else 366.4, y, FROID, 0 if i % 2 else 2)
    for i, x in enumerate(range(350, 274, -13)): reverbere(x, 94.4 if i % 2 else 106.6, FROID, 1 if i % 2 else 3, 200, clignote=x == 311)
    for x, y, a in ((270, 94.6, 1), (270.4, 126, 2), (210.6, 95, 0), (211, 113, 0), (252, 127.6, 3), (240, 94.6, 1)): reverbere(x, y, FROID, a, 210)
    for i, x in enumerate(range(204, 139, -13)): reverbere(x, 94.4 if i % 2 else 106.6, FROID, 1 if i % 2 else 3, 200, clignote=x == 178)
    reverbere(370, 100, FROID, 2, 200); reverbere(367.4, 88.4, FROID, 2, 150, .7, True); reverbere(347.4, 70, FROID, 0, 160, .7); reverbere(383, 62.4, FROID, 2, 140, .6, True)
    reverbere(301.4, 58.4, FROID, 2, 170, .7); reverbere(248.8, 78, FROID, 2, 170, .8); reverbere(235, 57, FROID, 0, 160, .6, True); reverbere(276, 42.6, FROID, 3, 150, .6, True); reverbere(180, 69, FROID, 2, 130, .6, True); reverbere(139, 63, FROID, 0, 150, .7)
    # le portail force, la rue des trois barrages et son bout ouest : des trous dans la file (la rangee 91 est un mur, rien n'y est pose)
    for x, y, a in ((353, 144, 0), (368.4, 147.4, 2), (225, 95, 1), (257.5, 92.5, 1), (139.5, 106.6, 3)): reverbere(x, y, FROID, a)
    for x, y, q, coul, f, k in ((378, 131.6, 150, CHAUD, .9, 0), (326, 84, 140, FROID, .7, 1), (296, 87.6, 130, FROID, .8, 0), (296, 80, 120, ROUGE, .8, 0), (322, 117, 170, FROID, .8, 1), (306.4, 118, 110, CHAUD, .8, 0), (203, 85, 110, FROID, .8, 1),
                                (339.6, 55, 110, CHAUD, .9, 0), (337, 64, 130, FROID, .8, 1), (324, 62, 140, FROID, .7, 0), (309, 60, 130, CHAUD, .7, 1), (229.6, 63, 120, FROID, .7, 0), (209, 61, 130, FROID, .6, 1), (189, 68, 120, FROID, .6, 0), (167, 62.5, 110, ROUGE, .8, 0), (155, 62.5, 100, ROUGE, .7, 1)): C.lampe(x, y, "lights_2_cold", q, coul, 0, f, bool(k))

    # ================= infectes : toutes les classes melees ; rien avant y = 118 (le calme de K8) ni apres x = 150 (celui de K9) =================
    for x, y, q in ((362, 104, [n, n, r]), (331.4, 94, [n, n, c]), (323.6, 88.4, [n, r]), (315.4, 115.6, [n, n, x_]), (299.4, 104.6, [r, r, h]), (292, 81.4, [n]), (287.8, 97, [x_, n]),
                    (264, 100, [n, r, h]), (250.6, 120, [t, n, n, c]), (227, 118, [n, r, x_]), (203.4, 88, [c]), (192.6, 105.6, [r, r, c]), (167.6, 103.4, [t, n, n])): C.groupe(x, y, q)
    for x, y, q in ((356, 66, [r]), (315, 57.4, [n, c]), (328, 61.6, [t]), (280, 60.6, [n, r, r]), (248, 46.4, [n, x_]), (209, 66, [n, h]), (190, 63.4, [c, r]), (153, 62, [n, n])): C.groupe(x, y, q, 1.6)

    # ================= la foret autour =================
    futaie(zs, d, 40, sauf=lambda x, y: 342 < x < 354 and 147 < y < 159); taillis(OUVERT_BOIS, d, 8, zs)
    D9 = np.where(nord | est, 9, 0); futaie(nord, D9, 14, 5); futaie(est, D9, 22, 4.4)
    peindre_herbe(zs | base | nord | est)

    # ================= faux passages bouches, culs-de-sac fermes ou recompenses (en dernier : les tirages d'avant ne bougent pas) =================
    R.seed("impasses T8")
    C.ligne(186, 84, 188, 84, GRILLE)                                                                                       # plus de boyau le long des transmissions
    A.sacs(C, 330.4, 73.9)                                                                                                  # entre le camion de l'atelier et le mur
    A.sacs(C, 368.5, 145.7, 1); A.sacs(C, 375.4, 145.2); A.sacs(C, 372.2, 157.2)                                            # le portail et le nid ne laissent plus de fente
    A.sacs(C, 209.6, 124.8); A.caisse(C, 210.4, 128.4, 0, 2)                                                                # le coin mort contre la grille de l'heliport
    C.ligne(373, 93, 373, 107, GRILLE)                                                                                      # le parc de la police est grillage : rien a y faire
    C.pose("Warehouse_shelves_24", 230.4, 59.2, 0)                                                                          # un rayonnage abattu ferme le coin du magasin
    # --- au fond de ce qui reste ouvert : un mort, et de quoi payer le detour ---
    mort(203.6, 124.4, "merc", (HK417,), (cal762, 12), (soin,), rot=1.4); mort(152.4, 125.0, "bodyg", (soin,), (cal556, 15), rot=.3)   # le depot de carburant
    mort(382.4, 143.0, "merc", (gilet,), (soin,), rot=2.2)           # derriere le mirador est
    mort(375.0, 162.4, "ped3", (soin,), (neuf, 10), rot=.8)          # derriere le nid de K8
    mort(314.8, 72.2, "truck", (soin,), (cal12, 8), rot=1.6)         # entre les deux engins de l'atelier
    mort(169.4, 72.6, "merc", (soin,), (cal556, 12), rot=.2)         # le fond de la quarantaine
    mort(228.8, 72.6, "truck", (cal12, 6), (soin,), rot=2.6)         # le fond du magasin
    mort(208.6, 72.4, "ped2", (soin,), (neuf, 8), rot=1.1)
    mort(274.8, 82.8, "bodyg", (soin,), (cal556, 12), rot=.6)        # sous les arbres du mess
    mort(315.4, 86.8, "ped1", (soin,), (neuf, 8), rot=1.9)           # le jardin de l'infirmier
    C.pose("wooden_box_3", 253.6, 101.3, .1); C.pose("wooden_box_10", 268.0, 112.4, .6); C.pose("wooden_box_3", 267.3, 108.8, .06)                                     # plus de fente entre les cercueils

    # ================= la voie libre : A puis B, on avance droit (terrain.degager ; rien n'est tire au sort) =================
    voie_B = [(343, 188.5, 360.5, 188.5), (360.5, 188.5, 360.5, 70.5), (360.5, 70.5, 137, 70.5)]
    degager("T8", [(343, 168.5, 360.5, 168.5), (360.5, 168.5, 360.5, 100.5), (360.5, 100.5, 137, 100.5)], part=.35)
    degager("T8", voie_B, part=1.0, tout=True)
    reverbere(189.5, 106.6, CHAUD, 1, 150, .8)                              # la fleche passe droit ici depuis que la voie est degagee
    reverbere(256.5, 104.6, CHAUD, 1, 150, .8)
    abriter("T8", .55)          # moins de paquets dans la rue : des infectes attendent dans les pieces (terrain.abriter)
