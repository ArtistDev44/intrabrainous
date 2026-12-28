"""Le carambolage geant, puis l'avenue ; a l'ouest, supermarche, cour et commissariat. 21 infectes, dont les six premiers sprinters.
K2, le repere : un bus en travers de l'avenue, un camion-citerne encastre dans son flanc, et tout ce que l'explosion a brule autour.
  La citerne montait de la rue du sud (elle fuyait vers le nord) ; le bus lui a coupe la route ; le boulevard s'est empile derriere eux.
A, l'avenue, moins encombree (l'accident a retenu le flot) : barricade d'habitants (y 400) contournee par la station-service,
  conteneur lache par la grue du chantier (y 377), derniere ligne de la police, tournee vers la foule (y 361).
B : on entre par les caisses du supermarche, on sort par sa reserve ; une cour d'immeubles coupee par une grille ;
  le commissariat, ouvert a la voiture-belier par ceux qui voulaient des armes. Son entree donne sur K3."""
from antidote.outils import *
from antidote.terrain import abriter, degager
from antidote.t1 import AFFAIRES, BOUTIQUE, BRUN, FAIENCE, GOUDRON, GRIS, NI, NO, SI, SO, auto, boite, brulee, bus, cendres, devanture, file, fourgon, orne, pelouse, raccords_herbe, raser, tient, vitres


GONDOLES = ["storeshelf_metal_6", "storeshelf_metal_2", "shelves_2_3", "shelves_2_8", "shelves_2_12", "shelves_2_20", "shelves_2_30", "shelves_2_16", "shelves_2_25"]      # rayons du magasin, a moitie vides


def citerne(x, y, a):
    """Camion-citerne eventre et calcine ; (x, y) = centre de la citerne, 17,6 x 3 cases, la cabine depasse de 4 cases."""
    t = a * C.pi / 2; A.voiture_brulee(C, x - 8.6 * C.sin(t), y + 8.6 * C.cos(t), a, 1); C.pose("container_big_1_thin_r", x, y, a + 1, depth=51)
    for v in (-6.2, -2.1): orne("cubicle_2_fresh", x, y, a, 0, v, 1, 52)
    orne("cubicle_2_destroyed", x, y, a, 0, 1.6, 1.1, 53); orne("cubicle_3_destroyed", x, y, a, .3, 4.4, .8, 53)
    for v in (-6.2, -2.1, 6.4): orne("glass_table3", x, y, a, 0, v, 0, 54)
def poser(voitures, lignes):
    """Voitures placees a la main ; le generateur s'arrete si l'une gene un passage ou en recouvre une autre."""
    for q, x, y, a in voitures:
        if not tient((x * 16, y * 16, *boite(q), a * C.pi / 2), lignes, 1.35, -3): print("PAS DE PLACE", q, x, y); continue
        auto(q, x, y, a, .25)
def piece_close(x0, y0, x1, y1, mur, sol, meubles, densite=.6):
    """Piece meublee qu'on voit par sa vitre sans pouvoir y entrer."""
    C.piece(x0, y0, x1, y1, mur, sol); C.meubler(x0, y0, x1, y1, meubles, densite)


LIBRE_A = [(284, 431.4), (289, 437.5), (294, 447.6), (304, 447.6), (313, 446.8), (318.8, 439), (319.2, 428), (323, 424.4), (327.6, 417), (331, 408), (336.6, 402), (337, 396), (332, 390), (326.4, 386), (325, 371), (330, 366.4), (335.6, 362), (335, 352)]
LIBRE_B = [(284, 468), (303, 468), (308.4, 456), (308.4, 421)]
TOUR = [(303, 468), (316, 464.6), (327, 462), (342, 462.6), (344.6, 452), (344.4, 438), (342.6, 429.4), (337, 425), (333, 418)]          # le tour du carambolage, pour se battre
COEUR = [(317, 440), (328.6, 440.6)]

with troncon("T2") as T:
    n, r = "normal", "sprinter"
    raser(284, 423, 302, 431); raser(284, 449, 302, 491); C.tapis(284, 429, 302, 448, TROTTOIR); C.tapis(284, 432, 306, 445, ROUTE); C.tapis(284, 464, 302, 472, 25)
    for x in range(284, 303):
        if x % 9 < 5: C.sol[438, x] = LIGNE_H
    # ================= fin du boulevard et de la rue des livraisons =================
    ferme(284, 422, 302, 428, BRIQUE); devanture(286, 300, 428, 1, BRIQUE, BRUN, [("bookshelf_1", 289, .4, 0), ("table_office_5", 293, .8, 0), ("bookshelf_dark_1", 297.4, .4, 0)], (110, CHAUD, 0, .7, True), .3)
    ferme(284, 449, 302, 463, BRIQUE2); C.mur[450:463, 284] = 0; devanture(285, 301, 449, -1, BRIQUE2, 1140, [("Treadmill_1", 288, .8, 0), ("exercise_bike_1", 291.4, .8, 0), ("exercise_bike_2", 294, .8, 0), ("Treadmill_2", 298, .8, 0)], (120, FROID, 0, .9, True), .5)
    ferme(284, 473, 302, 491, BETON); C.mur[474:491, 284] = 0                                                                 # murs mitoyens : ceux de T1 suffisent
    for y in (464, 465, 470, 471, 472): C.mur[y, 290] = GRILLE                                                             # la grille de la rue des livraisons, decoupee
    C.pose("Trash_can_8", 286.6, 465, 0); fourgon(296.2, 470.4, EST - .02, "_r", "Car_12_5"); C.pose("street_dumpster_2", 299.2, 465, 0); C.pose("Pallet_11", 292.6, 465.4, .1); C.pose("wooden_box_10", 287.6, 471.4, 0); C.semer(CARTONS, 292, 467, 302, 472, 6, 3, "map_decor"); debris(285.6, 464, 302, 472, 12)
    mort(293.6, 468, "truck", (neuf, 7))

    # ================= K2 : le carambolage =================
    bus(329.8, 431.4, OUEST + .07); citerne(335.2, 446.3, NORD - .04); C.feu(333.4, 446.4, 170); C.feu(337.4, 450.6, 150); C.feu(332.9, 434.8, 150)
    for x, y, a, k, f in ((330.9, 445.2, .5, 1, False), (340, 443.6, 2.7, 2, True), (340.8, 451.6, 3.5, 3, False), (328.6, 453.8, 1.3, 2, True), (336.8, 459.2, .8, 1, False), (320.6, 448.8, 3.3, 3, False)): brulee(x, y, a, k, f)
    cendres(334.4, 446, 11, 46); C.semer(TACHES, 325, 436, 345, 460, 12, 0); verre(327, 434.4, 8); verre(334, 429, 6)
    corps(325.6, 436, "ped2"); corps(331.4, 436.4, "ped1"); corps(326.4, 428, "ped4"); corps(338.8, 446.6, "motor"); corps(322.4, 455.4, "ped3")
    # le boulevard s'est empile derriere
    poser([("Car_6_5", 305, 434.6, NORD - .06), ("Car_7_4", 304.9, 441.8, NORD + .05), ("Car_9_6", 313.4, 433.8, NORD + .12), ("Car_2_var_2", 312.2, 440.8, NORD + .14), ("Car_6_8", 321.4, 457.6, OUEST + .16), ("Car_5_3", 313, 457.8, EST - .2), ("Car_1_var_3", 340.2, 467.4, OUEST + .2), ("Car_8_6", 330.6, 467.4, OUEST - .1), ("Car_9_2", 322.8, 468.8, 1.6)], (LIBRE_A, LIBRE_B, TOUR, COEUR))
    # la police deviait tout le monde vers l'avenue
    C.pose("police_car_1", 343.6, 425.2, EST + .06); C.pose("police_car_4", 315, 425.6, OUEST - .12); C.pose("roadblock_6", 321.2, 421.4, .7); C.pose("roadblock_3", 312.8, 428.6, 1.2)
    mort(340.4, 423.8, "police", (neuf, 15), (gilet,)); mort(320.4, 424, "police", (neuf, 9))
    # le coin calme, au sud-ouest : l'arret de bus et son abri
    C.pose("park_bench_1", 307.4, 471.3, 0); C.pose("park_bench_1", 312.8, 471.3, 0); C.pose("vending_machine_nice1", 315, 471.6, 2, "vending_machine"); C.pose("Trash_can_2", 317.2, 471.2, 0); mort(309.4, 468.8, "ped1", (soin,), (soin,), (neuf, 9), pose="3_8", rot=.9); C.pose("Case_1", 311.6, 469.8, .2, "map_decor"); C.pose("Backpack_3", 307.4, 469.4, .7, "map_decor")
    for x, y in ((309, 462), (344, 470), (345.4, 459)): C.pose("tree_small_1", x, y, R.uniform(0, 4), "map_decor")
    # rue de l'est, fermee par la police ; rue du sud, d'ou venait la citerne
    raser(348, 432, 368, 444, TROTTOIR); C.tapis(345, 434, 368, 442, ROUTE); C.ligne(348, 431, 369, 431, BRIQUE); C.ligne(348, 445, 369, 445, BRIQUE); C.ligne(369, 431, 369, 445, BRIQUE); C.ligne(350, 432, 350, 444, GRILLE); C.pose("roadblock_6", 348.4, 436, 1); C.pose("roadblock_6", 348.5, 440, 1.1)
    for v in (435.6, 440): file(OUEST, v, 351, 368.6, ouvertes=.3)
    raser(320, 474, 334, 491, TROTTOIR); C.tapis(322, 471, 332, 491, ROUTE); C.ligne(319, 474, 319, 492, BRIQUE); C.ligne(335, 474, 335, 492, BRIQUE); C.ligne(319, 492, 335, 492, BRIQUE); C.ligne(320, 482, 334, 482, GRILLE); C.trou(327, 482, 329, 482)
    auto("Car_7_5", 321.6, 478.6, NORD + .1); auto("Car_3", 333.4, 477.4, NORD - .2)
    for v in (324.4, 330.6): file(NORD, v, 483, 491.6)
    mort(328, 480.4, "truck", (neuf, 10), (soin,))
    # les files du boulevard arrivent jusqu'ici
    for voie, sens in ((NO, OUEST), (NI, OUEST), (SI, EST), (SO, EST)): file(sens, voie, 284.4, 303, (LIBRE_A,))
    debris(285.6, 429, 302, 448, 14); debris(304, 424, 346, 472, 38); C.semer(AFFAIRES, 285.6, 429, 346, 472, 46, 4, "map_decor")

    # ================= A, l'avenue =================
    raser(339, 354, 359, 421); C.ligne(339, 353, 360, 353, BRIQUE); C.ligne(360, 353, 360, 422, BRIQUE)
    # au coin, un salon de coiffure ferme et un hall d'immeuble
    piece_close(339, 409, 346, 422, BRIQUE, FAIENCE, ["modern_sink2", "mirror_bathroom_1", "cabinet_white_closed_1", "chair_soft2"], .6); vitres(411, 420, 339, .4, 6, True); C.lampe(342.6, 415.5, "lights_2_cold", 110, FROID, 1, .8, True)
    for y in (412.6, 415.6, 418.6): C.pose("office_chair_1", 341.6, y, 3, "map_obstacle")
    ferme(346, 409, 360, 422, BRIQUE2)
    # barricade des habitants : deux voitures poussees en travers, et tout ce qui etait dans les appartements
    auto("Car_9_3", 325.6, 401.4, EST + .05); auto("Car_7_6", 332, 400.6, EST - .08)
    for q, x, y, a in (("Sofa_3x1_6", 324.2, 398.8, .1), ("cabinet_wooden_1", 327.6, 399, .3), ("Table_wood_4x2_1", 331, 398, .12), ("Fridge_1_top", 334, 398.6, .5), ("Sofa_2x1_5", 328.8, 403.6, 2.1), ("bookshelf_dark_4", 333.6, 403.2, .2), ("mattress_single_1", 323.4, 403.6, .9)):
        C.pose(q, x, y, a)
    mort(327.6, 391.4, "dad", (neuf, 10), (soin,), rot=.4); corps(325.6, 395.6, "ped2"); C.semer(["Chair_fell", "Clothes_2", "books", "Pile_wood_small_3", "Clothes_18"], 323, 394, 335, 406, 12, 5, "map_decor")
    # station-service : la queue pour l'essence, une pompe arrachee
    C.tapis(339, 389, 359, 408, ROUTE); C.ligne(339, 388, 360, 388, BRIQUE); C.trou(339, 389, 339, 408); C.piece(351, 388, 360, 399, BRIQUE2, BOUTIQUE); C.porte(351, 394, "v", "door_office_1_1"); C.retourner(351, 394); vitres(354, 358, 399, .5)
    for y in (392, 403):
        C.tapis(343, y - 2, 344, y + 2, TROTTOIR)
        for k in (-1.2, 1.4): C.pose("boiler_3", 344, y + k + .5, 1, "map_obstacle")
    brulee(346.4, 404.6, NORD + .2, 3, True); cendres(345.6, 402.6, 4, 7)
    auto("Car_1_var_2", 346.8, 392.4, NORD - .02, 1); auto("Car_8_3", 349.6, 402.4, NORD + .1); auto("Car_11_2", 354.6, 404.6, EST + .1); auto("Car_7_2", 357.6, 402.8, NORD - .1); C.semer(TACHES, 340, 390, 359, 407, 9, 0)
    C.pose("cash_desk_metal_1", 354.4, 391.4, 1); C.pose("storeshelf_metal_6", 356.6, 393.6, 1); C.coin("freezer_empty", 356.3, 389.1); C.pose("vending_machine_nice3", 357.7, 397, 1, "vending_machine"); C.pose("tire_7", 348.6, 390, 0)
    mort(355.6, 396.4, "ped4", (soin,), (neuf, 9)); mort(341.6, 398.4, "motor", (neuf, 8)); debris(340, 390, 361, 408, 14)
    # chantier : la grue a lache son conteneur sur l'avenue
    C.tapis(339, 365, 359, 387, TERRE); C.ligne(339, 364, 360, 364, BRIQUE); C.ligne(339, 365, 339, 387, GRILLE); C.trou(339, 372, 339, 386)
    C.pose("container_crane_1", 352, 376, EST); C.pose("container_big_1_r", 334, 377.6, 1.16); C.pose("roadblock_6", 337.7, 369.5, .05); C.pose("Car_9_1", 330.4, 383.6, NORD + .3); verre(331, 381, 6)
    for q, x, y, a in (("street_pavement_pallet_1", 342, 367, .1), ("street_pavement_pallet_3", 345, 367.2, 0), ("street_pavement_pallet_4", 358.6, 385.6, .2), ("wooden_box_6", 355, 367.4, 0), ("Pile_wood_big_3", 350, 367, .4), ("Barrel_top_2", 358.2, 368.4, 0), ("Generator_1", 344.4, 386.2, 0), ("industrial_stepladder_2", 351, 386, .2), ("roadblock_6", 341.6, 380.4, 1.4), ("roadblock_6", 340.6, 369, .9)): C.pose(q, x, y, a)
    mort(344.6, 370.4, "truck", (neuf, 9), (soin,)); debris(341, 366, 359, 387, 10); C.semer(["Dirt_dump_1", "Dirt_dump_2", "Dirt_dump_3"], 341, 366, 359, 387, 9, 0)
    piece_close(339, 353, 349, 364, BRIQUE2, 893, SALON, .5); vitres(355, 362, 339, .4, 6, True); C.lampe(344, 359, "lights_2_cold", 110, CHAUD, 0, .7); ferme(349, 353, 360, 364, BRIQUE2)
    # derniere ligne de la police : en travers, tournee vers la foule ; elle couvrait l'entree de l'hopital
    C.pose("police_car_2", 325.6, 361.6, EST + .12); C.pose("police_car_3", 331.2, 358.4, NORD + .3); C.pose("roadblock_6", 330.4, 364, .1); C.pose("roadblock_3", 323.2, 364.6, .3); C.pose("roadblock_3", 337.4, 366, 1.3)
    mort(328.6, 357.6, "police", (MP5,), (neuf, 19)); mort(324.4, 357.4, "police", (soin,), (gilet,)); corps(333.4, 364.8, "police"); C.semer(["casing_9x19_1_1", "casing_9x19_1_2", "casing_9x19_2_1", "casing_12g_1_1"], 323, 356, 333, 361, 22, 0, "map_decor")
    corps(327.4, 370, "ped3"); corps(330.4, 371.4, "ped1"); corps(326, 374.6, "ped4")
    # quelques voitures ont passe avant l'accident ; elles n'ont pas ete loin
    poser([("Car_2_var_1", 332.2, 414.6, NORD + .16), ("Car_11_5", 325, 407.6, SUD - .12), ("Car_12_3", 330.2, 394.4, NORD - .6), ("Car_6_7", 323.8, 391.4, NORD + .02)], (LIBRE_A,))
    for q, x, y, a in (("street_dumpster_1", 322.8, 380.4, 3), ("street_dumpster_2", 337.6, 386.2, 0), ("park_bench_2", 337.9, 411.6, 1), ("Trash_can_5", 337.7, 416.4, 1), ("Trash_can_2", 322.9, 366.8, 3)): C.pose(q, x, y, a)
    debris(322, 355, 338, 421, 32); C.semer(AFFAIRES, 322, 355, 338, 421, 20, 4, "map_decor")

    # ce qui coupe les longues lignes droites : une barriere du chantier, une benne (C.pose seul, apres les tirages)
    C.pose("roadblock_6", 326.9, 376, 1); C.pose("street_dumpster_2", 336.6, 408, 1)

    # ================= B, le supermarche =================
    raser(284, 353, 320, 422); C.piece(284, 392, 321, 422, BRIQUE2, BOUTIQUE); C.tapis(285, 393, 320, 399, 1333); C.ligne(284, 400, 321, 400, BRIQUE2)
    C.trou(306, 422, 311, 422); vitres(313, 320, 422, .8); C.mur[422, 305] = C.mur[422, 303] = VITREC; vitres(402, 420, 321, .35, 7, True)
    C.trou(313, 400, 315, 400); C.porte(289, 400, "h", "Door_metal_1"); C.porte(312, 392, "h", "Door_metal_1")
    for x in (292.4, 297.4, 302.4, 314.6): C.pose("cash_desk_metal_1", x, 416.2, 1)
    for x in (292.6, 302.6): C.pose("cash_register_1", x, 415.6, 1, "map_decor", depth=45)
    for i, x in enumerate((293, 299, 305, 311, 317)):
        for y in (405.2, 409.4, 413.2)[:2 if i == 2 else 3]:
            if (i, y) in ((3, 409.4),): C.pose("storeshelf_metal_old_1", x + .6, y, 1.32); continue                       # renverse contre son voisin
            for u, a in ((-.95, 3), (.95, 1)): C.pose(R.choice(GONDOLES), x + u, y, a)
    for k, q in enumerate(("freezer", "freezer_half_empty", "freezer_empty", "freezer")): C.pose(q, 286.1, 404 + k * 2.8, 3)
    for x, y in ((287, 418), (287, 420)): C.pose("Table_wood_4x2_1", x, y, 0)
    for q, x, y in (("basket_tomato_1", 286, 418), ("basket_potato_1", 287.4, 418), ("basket_radish_1", 288.4, 417.8), ("basket_squash_1", 286.4, 420), ("basket_cucumber_1", 288, 420)): C.pose(q, x, y, 0, "map_decor", depth=45)
    C.pose("vending_machine_nice2", 318.6, 420.4, 1, "vending_machine"); C.semer(["Box_4", "Box_5", "cardboard_9", "cardboard_7", "Bottle_1", "Can_small_1", "Can_small_2", "basket_tomato_1", "water_bottle_1", "paper_garbage", "chips_4", "chips_6"], 288, 402, 320, 421, 46, 2, "map_decor"); debris(286, 402, 320, 421, 26)
    mort(303.6, 419.6, "ped3", (neuf, 9)); mort(308.2, 404.6, "ped1", (soin,), (neuf, 8)); corps(296, 407.6, "ped2"); corps(314.2, 411.4, "ped4")
    # sa reserve
    for k, x in enumerate((297.2, 301.6, 306)): C.pose("Warehouse_shelves_%d" % (4, 8, 12)[k], x, 394.2, 0)
    for k, x in enumerate((292.6, 297, 304.6, 309)): C.pose("Warehouse_shelves_%d" % (2, 9, 20, 6)[k], x, 398.6, 2)
    C.pose("pallet_jack_1", 318.4, 396.4, .8); C.pose("Pallet_12", 318.4, 394.6, 0); C.pose("Pallet_8", 318.6, 398, .1); C.pose("wooden_box_4", 287, 394.6, 0); C.pose("shelves_2", 292.4, 393.6, 0); mort(294.6, 396, "chef", (soin,), (soin,), (neuf, 12), (cal12, 4)); debris(286, 393, 320, 399, 8)

    # ================= B, la cour d'immeubles =================
    raser(285, 374, 320, 391, 25); C.ligne(284, 373, 284, 392, BRIQUE); C.ligne(321, 373, 321, 392, BRIQUE); C.tapis(285, 374, 298, 382, TROTTOIR); pelouse(286, 375, 297, 381); raccords_herbe(285, 374, 298, 382)
    C.ligne(299, 383, 320, 383, GRILLE); C.trou(309, 383, 311, 383); C.ligne(299, 374, 299, 378, GRILLE)
    for q, x, y, c in (("tree_1_2", 289, 377.4, "map_obstacle"), ("tree_2_2", 290.8, 376.6, "map_obstacle"), ("bush_2_3", 287, 380.6, "map_obstacle"), ("bush_1_4", 296.6, 375.6, "map_obstacle")): C.pose(q, x, y, R.uniform(0, 4), c)
    for q, x, y, a in (("park_bench_1", 291.8, 382.6, 2), ("street_dumpster_2", 319.4, 387, 1), ("Trash_can_11", 319.2, 390, 1), ("table_outdoor2", 303.6, 387.6, .2), ("table_wood", 288.6, 388, 0), ("tire_6", 286.4, 390.6, 0), ("street_slate_2", 319.8, 379, 1), ("Bath_4", 316.6, 390.4, .1), ("wooden_box_9", 307, 391.1, 0), ("Washer_fell", 313.6, 385.4, .7)):
        C.pose(q, x, y, a)
    C.pose("Hanger_empty", 304, 385.2, 0, "map_decor"); C.semer([q for q in AFFAIRES if "Clothes" in q], 300, 384, 312, 390, 7, 3, "map_decor"); auto("Car_8_5", 319.4, 379.4, SUD + .1)
    mort(302.4, 389, "ped2", (soin,), (neuf, 9)); mort(287.6, 384.8, "ped4", (neuf, 8), (soin,)); corps(291.6, 380.6, "ped1"); debris(285, 383, 320, 391, 14); debris(299, 374, 320, 382, 6)

    # ================= B, le commissariat =================
    C.piece(284, 353, 321, 373, BETON, 1140); C.ligne(284, 363, 321, 363, BETON); C.ligne(300, 363, 300, 373, BETON); C.ligne(312, 363, 312, 373, BETON); C.ligne(303, 353, 303, 363, BETON)
    C.trou(306, 353, 310, 353); vitres(312, 319, 353, .5); C.ligne(321, 355, 321, 360, BARREAUX); C.ligne(321, 366, 321, 370, BARREAUX)
    C.trou(303, 373, 308, 373); C.pose("Car_6_3", 304.4, 371.2, NORD + .06); C.semer(["Dirt_dump_1", "Dirt_dump_2", "Dirt_dump_3", "Pile_wood_small_2"], 302, 370, 309, 376, 9, 0)                # voiture-belier dans le mur du vestiaire
    C.porte(308, 363, "h", "Door_metal_1"); C.porte(300, 366, "v", "Door_metal_1"); C.porte(290, 363, "h", "door_office_1_1"); C.porte(303, 358, "v", "door_office_1_1"); C.porte(316, 363, "h", "door_office_2_1")
    # vestiaire et ratelier
    C.pose("locker_series", 310.9, 367.4, 1)
    C.pose("big_locker_grey_1", 304.8, 364.7, 0, "map_obstacle")
    mort(306.6, 366.4, "police", (MP5_TAMBOUR,), (neuf, 19), (cal12, 6)); mort(308.8, 371.4, "motor", (soin,))
    # trois cellules ouvertes
    C.tapis(285, 367, 299, 372, GRIS); C.ligne(285, 367, 299, 367, BARREAUX)
    for x in (289, 294): C.ligne(x, 367, x, 372, BETON)
    for x in (286, 291, 296): C.trou(x, 367, x + 1, 367); C.pose("prison_bed_1", x + 1.6, 370.8, 1); C.pose("prison_toilet_4", x - .2, 371.6, 2)
    corps(296.6, 369, "bandit2"); mort(292.4, 365.2, "police", (neuf, 12))
    # la grande salle, l'accueil, le bureau du chef
    for x, y in ((287.8, 356), (293.2, 356), (287.8, 360), (293.2, 360)): C.pose("table_office_9", x, y, 0); C.pose("office_chair_%d" % R.randint(1, 3), x + R.uniform(-.6, .6), y + 1.7, 2 + R.uniform(-.4, .4), "map_decor" if y == 360 else "map_obstacle"); C.pose(R.choice(("monitor_1", "monitor_3", "laptop_2")), x - .6, y - .3, 0, "map_decor", depth=45); C.pose(R.choice(("case_files", "papers", "box_of_paperwork")), x + 1, y, 0, "map_decor", depth=45)
    C.pose("whiteboard_3", 293, 354.4, 0); C.pose("photocopier", 300.6, 355, 0); C.pose("big_plant", 285.6, 354.6, 0)
    C.pose("table_office_10", 314.4, 358.4, 0); C.pose("monitor_3", 313, 358.2, 2, "map_decor", depth=45)
    for x in (313.4, 315.4, 317.4): C.pose("chair_waiting_room", x, 354.8, 0)
    C.pose("cooler_4", 304.8, 354.8, 0); C.pose("office_plant_6", 319.8, 361.8, 0); C.pose("vending_machine_nice1", 304.2, 361.6, 3, "vending_machine")
    C.pose("table_office_6", 316.8, 368.4, 0); C.pose("office_chair_3", 316.8, 370, 2, "map_obstacle"); C.coin("bookshelf_dark_1", 313.2, 371.4, 0); C.pose("safe_2", 319.6, 371.6, 0)
    mort(317.4, 365.8, "police", (neuf, 12), (gilet,)); mort(306.6, 356.6, "ped3", (soin,)); C.semer(PAPIERS, 285, 354, 320, 362, 30, 0); debris(285, 364, 320, 372, 8)

    # culs-de-sac gardes : un corps et ce qui vaut le detour
    mort(299.2, 436.6, "ped2", (soin,), (neuf, 9), pose="3_8", rot=.3); mort(318.4, 385.4, "ped3", (soin,), (cal12, 4), pose="2_13", rot=1.4)

    # bouchons francs entre les voitures des files (apres les tirages de la rue)
    C.pose("roadblock_6", 295.4, 439, 1); C.pose("roadblock_6", 302.8, 433.8, 1)
    mort(317.4, 375.2, "police", (soin,), (cal12, 4), pose="3_8", rot=1.6)                                                  # derriere la voiture, dans la cour
    mort(357, 383.4, "truck", (soin,), (soin,), (cal12, 6), pose="4_16", rot=2.6)                                           # au fond du chantier

    # ================= infectes =================
    for x, y in ((342.4, 455.4), (343.6, 440.6), (337.4, 463), (326, 460)): C.ennemi(*C.proche(x, y), n)                  # les passagers du bus et les curieux
    d = C.ennemi(*C.proche(331, 405.6), r); d["viewAngle"] = d["startViewAngle"] = 0                                       # le premier sprinter, seul, au pied de la barricade
    for x, y, q in ((347.6, 397.6, [n, n]), (354.4, 393.6, [r]), (335.6, 388.6, [n]), (343, 378, [n, r]), (329.6, 373.4, [n])): C.groupe(x, y, q, 1.6)
    for x, y, q in ((296, 412, [n]), (308, 409, [n]), (316, 404, [r]), (304.6, 396.6, [n]), (310, 387.6, [n, r]), (291, 385.6, [n]), (296.6, 358.4, [n]), (314.6, 360.8, [r])): C.groupe(x, y, q, 1.6)

    # ================= lumieres =================
    for x, y, a in ((294, 429.4, 1), (290, 448.5, 3), (305, 448.5, 3), (306, 427, 0), (320, 424.4, 1), (339, 424.4, 1), (345.6, 436, 2), (345.6, 455, 2), (322, 471.6, 3), (308, 471.6, 3)): reverbere(x, y, CHAUD, a, 200)
    for i, y in enumerate(range(416, 352, -12)): reverbere(322.4 if i % 2 else 338.6, y, CHAUD, 0 if i % 2 else 2, 200)
    reverbere(317.5, 439.5, CHAUD, 1, 200)                                                                                   # entre les files arretees devant le carambolage
    reverbere(301, 464.4, CHAUD, 1, 140, .6); reverbere(359, 433, FROID, 1, 150, .7, True); reverbere(334, 487, CHAUD, 2, 150, .7, True); reverbere(341, 400.6, CHAUD, 0, 170, .8)
    for x, y, q, coul, f, k in ((297, 412, 130, FROID, .9, 1), (308, 414, 140, FROID, .9, 0), (316, 408, 120, FROID, .8, 1), (290, 404, 110, FROID, .7, 0), (296, 396, 120, ROUGE, .7, 0), (314, 396.4, 120, FROID, .7, 1), (356, 394, 120, FROID, .9, 1),
                                (308, 358, 140, FROID, .9, 0), (292, 358, 130, FROID, .7, 1), (306, 367.6, 120, FROID, .8, 1), (292, 366, 110, ROUGE, .8, 0), (317, 368, 100, CHAUD, .7, 0)): C.lampe(x, y, "lights_2_cold", q, coul, 0, f, bool(k))
    reverbere(286, 383.6, CHAUD, 0, 150, .7, True); reverbere(320, 376, CHAUD, 2, 150, .7); C.feu(300.6, 386.4, 130); C.feu(324, 396.4, 130)

    # ================= la voie libre : A puis B, on avance droit (terrain.degager ; rien n'est tire au sort) =================
    voie_B = [(308.5, 442, 308.5, 353.5)]
    degager("T2", [(332.5, 423, 332.5, 353.5)], part=.6)
    degager("T2", voie_B, part=1.0, tout=True)
    abriter("T2", .55)          # moins de paquets dans la rue : des infectes attendent dans les pieces (terrain.abriter)
