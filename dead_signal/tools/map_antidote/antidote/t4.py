"""Les barricades : chicanes, barbeles debout puis couches, sacs de sable, nids de mitrailleuse ; a l'ouest, des immeubles qu'on traverse. Environ 30 infectes, les premiers hurleurs.
K4 : le grand barrage. Zones, axes de A et de B : outils.TRONCONS["T4"].

REPERE de K4 : le blinde echoue dans la breche de la premiere ligne, sur un tas de corps, sous deux projecteurs braques vers le sud.
L'armee tenait l'avenue face a la ville, donc face au sud. Quatre lignes, du sud au nord, et chacune a cede a sa facon ; on suit les breches, tantot a gauche, tantot a droite :
1. la place : la foule a couche les barbeles au milieu, le blinde venu boucher le trou s'y est enlise ; 2. l'entree de l'avenue : debordee par l'est, le nid tirait encore ;
3. prise a revers par le chantier, dont la palissade est tombee : la mitrailleuse a ete retournee vers l'est ; 4. un camion en travers, plus de munitions, on s'est battu a la pelle.
A : l'avenue, les quatre breches. B : un hall, deux appartements aux murs perces, la cour, une cage d'escalier ; les habitants s'etaient barricades de l'interieur."""
from antidote.outils import *
from antidote.terrain import abriter, degager, retirer
from antidote.t3 import BACHE, BRIQUE, CHAISES, RUELLE, breches, entame, gravats, image, linceul, lit, percer, vitrine  # noqa: F401  les briques du troncon voisin

PARQUET, CARREAU, TAPIS_ = 893, 1151, 867
FAMILLE = ("ped1", "ped2", "ped3", "ped4", "truck")
def tas(x, y, nb, a=1.6, b=1.2):
    """Corps d'infectes les uns sur les autres : la ou ils tombaient sous le feu."""
    for i in range(nb):
        t, q = R.uniform(0, 6.28), R.uniform(0, 1) ** .6; image("%s_death_%s" % (R.choice(FAMILLE), R.choice(("1_15", "3_8", "4_16", "2_13", "2_13"))), x + C.cos(t) * a * q, y + C.sin(t) * b * q, R.uniform(0, 4))
    for _ in range(max(2, nb // 2)): C.pose(R.choice(SANG), x + R.uniform(-a, a), y + R.uniform(-b, b), R.uniform(0, 4))
def cratere(x, y, k=2): image("decals_explosion_%d" % k, x, y, R.uniform(0, 4), 12, 0); [C.pose(R.choice(("Dirt_dump_1", "Dirt_dump_2")), x + R.uniform(-1.4, 1.4), y + R.uniform(-1.4, 1.4), R.uniform(0, 4)) for _ in range(2)]
def douilles(x0, y0, x1, y1, k): C.semer(["casing_556_3_1", "casing_556_3_2", "casing_762_1_1"], x0, y0, x1, y1, k, 0)

AR15_V, FAMAS_V, G36_V = entame("ar15", "5.56x45MM", 7, "reflex_sight"), entame("famas", "5.56x45MM", 9, "extended_magazine", "foregrip", "compensator"), entame("g36c", "5.56x45MM", 10)
HK_V, SAIGA_V, MP5_V = entame("hk417", "7.62x51MM", 5), entame("saiga12k", "12G", 4, "compensator"), entame("mp5", "9x19MM", 12)
n, r, c, h = "normal", "sprinter", "spitter", "screamer"

with troncon("T4") as T:
    # ================= blocs fermes =================
    C.trou(409, 344, 426, 372); C.tapis(409, 344, 426, 372, 0); C.trou(426, 353, 490, 372); C.tapis(426, 353, 490, 372, 0); C.trou(468, 270, 490, 353); C.tapis(468, 270, 490, 353, 0); C.trou(459, 270, 468, 308); C.tapis(459, 270, 468, 308, 0); C.trou(409, 318, 426, 326); C.tapis(409, 318, 426, 326, 0)
    ferme(409, 318, 426, 326, BRIQUE2); ferme(409, 344, 426, 353, BETON); ferme(426, 353, 441, 370, BRIQUE); ferme(459, 353, 486, 370, BRIQUE2); ferme(468, 304, 486, 329, BETON); ferme(468, 329, 486, 353, BRIQUE); ferme(459, 304, 468, 308, BRIQUE); ferme(459, 270, 486, 280, BRIQUE2); C.trou(468, 309, 468, 352); C.ligne(468, 304, 468, 353, BETON)
    vitrine(411, 419, 344, 1, ["storeshelf_metal_6", "shelves_1", "big_locker_grey_1"]); C.lampe(415, 346.6, "lights_2_cold", 85, FROID, 0, .5, True)

    # =====================================================================================
    # La fin de la rue de l'hopital (x 409-426) : ceux qui voulaient passer le barrage. Les soldats ont tire.
    # =====================================================================================
    A.voiture_brulee(C, 419.8, 333, EST + .4, 3); voiture("Car_9_2", 414, 338.8, EST, -.1, bagages=1); voiture("Car_3", 413.4, 331.4, EST, .05, bagages=2); verre(420, 336.6, 5); cratere(422.6, 336.4, 1)
    for x, y, q in ((416.6, 334.8, "ped2"), (411.8, 336.2, "ped4"), (418.8, 341, "truck")): corps(x, y, q, "3_8", R.uniform(.6, 1.6))
    A.herisson(C, 424, 331.6, .2); A.herisson(C, 424.6, 341.4, .1); A.barbeles(C, 424.6, 332.4, 1); A.barbeles_tombes(C, 424.2, 335.6, 1.1); A.barbeles_tombes(C, 424.8, 338.4, .9)
    mort(422.4, 338.8, "ped3", (soin,), pose="1_15", rot=1.2); debris(411, 328, 426, 342, 14); C.semer(BAGAGES, 411, 329, 424, 342, 7, 6, "map_decor"); C.semer(SANG, 411, 329, 426, 342, 7, 0)
    reverbere(419.8, 341.4, CHAUD, 3); C.groupe(419.4, 340.4, [n, n, r])

    # =====================================================================================
    # K4, LE GRAND BARRAGE : x 427-467, y 309-352.
    # =====================================================================================
    # --- au sud, l'avenue grillagee : la foule poussait derriere, elle a fini par faire le tour par l'ouest ---
    C.trou(442, 353, 458, 369); C.tapis(442, 353, 458, 369, TROTTOIR); C.tapis(445, 350, 455, 369, ROUTE); C.ligne(442, 370, 458, 370, BRIQUE); C.ligne(442, 358, 458, 358, GRILLE)
    A.rangee(C, A.barbeles, 443.9, 356.6, 5); voiture("Car_10_7", 447.4, 363.4, NORD, .08); voiture("Car_6_6", 452.8, 362.6, NORD, -.1); A.voiture_brulee(C, 450, 366.6, NORD + .3, 1); tas(449.6, 359.4, 7, 5, .4); tas(455, 354.4, 3, 1.6, .7); C.lampe(450, 364.6, "Streetlight_1", 120, CHAUD, 0, .6, True)
    # --- le champ de tir ---
    A.voiture_brulee(C, 434.4, 341.4, EST + .5, 2); voiture("Car_2", 459.6, 341.4, NORD, .42); A.voiture_brulee(C, 463.4, 347.6, NORD - .2, 3); cratere(440.6, 338.6, 2); cratere(455.6, 347.4, 1); cratere(431.6, 332.4, 1); cratere(457.4, 331.4, 2)
    for x, y, k, a, b in ((447.8, 331.6, 10, 2.8, 1.6), (434, 328.8, 6, 4.6, .9), (462, 329.2, 6, 4.2, .9), (441.6, 344.4, 4, 2, 1.4), (453, 339, 5, 2, 1.8), (437, 335.6, 3, 1.6, 1)): tas(x, y, k, a, b)
    # --- la voiture qui a tente de forcer le barrage, brulee en travers du champ de tir : elle coupe la vue, on la contourne ---
    A.voiture_brulee(C, 446, 338.8, EST + .12, 1); A.herisson(C, 446.2, 331.8, .5); A.herisson(C, 452.4, 332.4, .2); A.herisson(C, 431.4, 336.8, .8); A.herisson(C, 455.2, 329.6, .9); A.herisson(C, 455, 334.6, .4); cratere(451.8, 339.4, 1)
    # --- ligne 1 : croix, barbeles, sacs, deux nids. Au milieu, tout est couche ---
    for x in (429.4, 432, 434.8, 459, 462.6, 466): A.herisson(C, x, 327.2 + R.uniform(-.3, .3), R.uniform(0, 1))
    A.rangee(C, A.barbeles, 428.6, 324.9, 3); A.barbeles_tombes(C, 437.6, 325.4, .2); A.rangee(C, A.barbeles, 459.6, 324.9, 3)
    for x, y, a in ((440.7, 325.2, .2), (442.8, 326.6, -.25), (453.4, 326, .3), (456, 324.8, -.12)): A.barbeles_tombes(C, x, y, a)
    nid(432.8, 319.6); nid(459.4, 319.6); A.sacs(C, 464.4, 322.2); A.sacs(C, 466.6, 321.9, .1); A.sacs(C, 453.6, 318.8, .7)
    A.blinde(C, 448.2, 322.6, .11); A.caisse(C, 430.4, 316.6, .1, 2); A.caisse(C, 456.6, 316.4, 0, 1); douilles(432, 317, 440, 322, 9); douilles(456, 317, 463, 322, 9)
    mort(434.4, 316.8, "merc", (FAMAS_V,), (cal556, 9), pose="2_13", rot=1.9); mort(461.4, 317.6, "merc", (cal556, 12), pose="1_15", rot=.5); mort(443.4, 317.8, "merc", (G36_V,), pose="3_8", rot=2.7); corps(451.8, 329.4, "merc", "2_13", .3); corps(438.2, 317.4, "merc", "4_16", 1.1)
    # --- le poste de secours, a l'abri derriere la ligne : le coin calme ---
    C.tapis(460, 309, 467, 314, BACHE); C.ligne(460, 315, 463, 315, GARDE); lit(465.8, 311.2, .04, 2); lit(462.4, 311, -.05, 1); image("intravenous_therapy", 464.2, 310.2, .6, 45, 100); C.pose("medical_trashcan", 460.8, 314.55); C.semer(["Needle_1"] + SANG[:3], 460, 309, 467, 314, 7, 0)
    mort(464.2, 313.4, "merc", (soin,), (soin,), (gilet,), pose="4_16", rot=2.2); C.lampe(463.6, 311.6, "lights_2_cold", 120, (196, 206, 210), 0, .9)
    # --- lumieres de la place ---
    reverbere(441.8, 316.2, FROID, 1, 245); reverbere(454.6, 316, FROID, 1, 245); reverbere(429, 337.8, CHAUD, 0, 190); reverbere(466, 337, CHAUD, 2, 190); reverbere(440.4, 349.4, CHAUD, 3, 180); C.feu(440.2, 319.6); C.feu(456.8, 344.2); C.feu(441.8, 333.4)
    debris(428, 328, 466, 351, 14); C.semer(SANG, 428, 326, 466, 350, 18, 0); C.pose("roadblock_6", 431.4, 345.4, .3); C.pose("roadblock_3", 432.6, 348, 1.2); C.pose("street_dumpster_1", 436, 352.3, 2); C.pose("police_car_2", 437.4, 346, EST + .22)
    C.groupe(456.2, 336, [n, n]); C.groupe(446.4, 344.6, [n, n]); C.groupe(444.4, 313.8, [n, r, h])

    # =====================================================================================
    # A, L'AVENUE DES BARRICADES : x 442-458, y 270-308.
    # =====================================================================================
    # --- ligne 2 : a l'entree de l'avenue ; le passage est a l'est ---
    A.rangee(C, A.barbeles, 443.6, 309.6, 3); A.barbeles_tombes(C, 453, 309.9, .2); A.barbeles_tombes(C, 456.2, 309.2, -.15); nid(448.2, 303.4); A.sacs(C, 443.6, 306.1, .04)
    tas(448.4, 311.8, 6, 4, .8); tas(455.6, 307, 5, 1.3, 2); mort(446.2, 302, "merc", (cal556, 12), (soin,), pose="2_13", rot=1.4); mort(450.6, 301.8, "merc", (SAIGA_V,), (cal12, 4), pose="3_8", rot=2.4); corps(454, 303.4, "merc", "1_15", 2.9); A.caisse(C, 443.8, 300.8, 1, 2); douilles(444, 300, 453, 305, 10); gravats(442.6, 300.4, 3, .8)
    # --- le chantier : la palissade couchee, par la ils ont tourne la ligne 3 ---
    C.trou(459, 281, 485, 303); C.tapis(459, 281, 484, 303, TERRE); C.tapis(464, 283, 471, 291, 936); C.ligne(459, 280, 486, 280, BRIQUE2); C.ligne(459, 304, 486, 304, BETON); C.ligne(485, 280, 485, 304, BRIQUE); C.ligne(480, 281, 480, 303, BRIQUE)    # le chantier s'arrete la : plus de coin mort derriere la grue
    C.ligne(459, 281, 459, 303, GRILLE); C.trou(459, 286, 459, 290)
    for y, a in ((286.8, 1.2), (289.4, .8)): image("street_slate_%d" % (2 + (y > 288)), 460.6, y, a, 21); image("street_slate_3", 459.4, y + .6, a + .5, 21)
    C.pose("container_crane_1", 475.2, 291.4, 0); C.pose("Container_small_1_y", 466, 283.6, .02)
    for q, x, y, a in (("street_pavement_pallet_1", 462, 300.6, .1), ("street_pavement_pallet_2", 464.2, 301, 0), ("street_pavement_pallet_4", 462.4, 298.4, .5), ("Pile_wood_big_4", 470.4, 301, .3), ("warehouse_bags_1", 469.4, 288.8, .4), ("warehouse_bags_2", 471, 287.8, 1.2), ("wooden_box_12", 478.4, 282.6, .1), ("welding_machine_1", 471.6, 298.4, .2), ("Pallet_8", 478.4, 300.6, .4), ("Barrel_top_1", 461, 283.4, 0)): C.pose(q, x, y, a)
    for x, y in ((468, 296.2), (477.6, 287), (464.4, 293.8)): C.pose("Dirt_dump_3", x, y, R.uniform(0, 4)); C.pose("Dirt_dump_2", x + 1, y + .6, R.uniform(0, 4))
    image("wooden_ladder_1", 465.6, 286.4, .3); tas(463.6, 288.6, 5, 1.6, 1.4); mort(469.2, 293.4, "merc", (HK_V,), (cal762, 7), pose="2_13", rot=.6); mort(461.8, 293, "truck", (soin,), (neuf, 9), pose="4_16", rot=1.9); C.lampe(470.6, 285, "lights_2_warm", 130, CHAUD, 0, .7, True); debris(460, 282, 484, 302, 10); C.semer(SANG, 460, 284, 473, 300, 8, 0)
    # --- ligne 3 : le passage est a l'ouest ; la mitrailleuse regarde le chantier ---
    for x in (448.8, 452.4): A.herisson(C, x, 296.4 + R.uniform(-.3, .3), R.uniform(0, 1))
    A.barbeles(C, 456.6, 296, .1); A.barbeles_tombes(C, 444.2, 295.6, .2); A.sacs_angle(C, 447.9, 292.6, 3); A.rangee(C, A.sacs, 450.6, 293, 3); A.sacs(C, 455.4, 287.4, 1.1); A.mitrailleuse(C, 453.6, 289.6, 3.1); A.caisse(C, 449.4, 290.4, .2, 1); douilles(451, 286, 458, 292, 10)
    tas(445, 297.4, 5, 1.6, 1); tas(457.4, 288.4, 5, 1, 1.8); mort(451.6, 288.8, "merc", (AR15_V,), (cal556, 9), pose="1_15", rot=.9); mort(454.6, 285.4, "merc", (cal556, 12), (gilet,), pose="4_16", rot=2.8); corps(447, 288.6, "merc", "3_8", 2.2)
    # --- ligne 4 : le camion en travers, la derniere ; le passage est a l'est ---
    A.camion(C, 448, 278, 1.33); A.barbeles_tombes(C, 455.6, 281.4, .3); A.barbeles(C, 443.7, 282.2, .06); A.barbeles(C, 446.7, 282.4, 0); A.herisson(C, 450.4, 282.6, .4); A.caisse(C, 443.6, 271.6, .5, 2); A.caisse(C, 446.6, 273.2, -.1, 1)
    tas(454.6, 283.6, 4, 1.6, 1); mort(456.4, 279, "merc", (MP5_V,), (neuf, 10), pose="2_13", rot=2.3); mort(452.8, 273.6, "merc", (cal556, 9), (soin,), pose="3_8", rot=2.6); corps(449, 274.2, "merc", "1_15", 1.2); image("work_glove_1", 455, 277.4, .4)
    debris(443, 272, 457, 307, 20); C.semer(SANG, 443, 271, 458, 308, 26, 0)
    for x, y in ((444.2, 299), (456.2, 293.6), (444.2, 286.4), (456.4, 273)): reverbere(x, y, FROID, 0 if x < 450 else 2, 190)
    C.feu(448.6, 299.4); C.feu(462, 295.4)
    C.groupe(449.6, 298.6, [n, n, c]); C.groupe(467, 297, [n, r, n]); C.groupe(446, 286.4, [r, h, n]); C.groupe(452.6, 282.8, [n, c])

    # =====================================================================================
    # B : la ruelle (x 409-426, y 309-317), puis de K4 les deux immeubles, x 409-441.
    # =====================================================================================
    C.pose("street_dumpster_1", 411.6, 310, 0); C.pose("dumpster_occupied_ped2", 416.4, 316.6, 1.02); C.pose("Trash_can_2", 414, 309.7); A.barbeles(C, 422.6, 310.6, 1); A.barbeles_tombes(C, 422.4, 313.4, 1.15); A.barbeles_tombes(C, 422.8, 316, .9); A.sacs(C, 424.6, 311, 1.04)
    corps(425, 314.8, "merc", "2_13", 1.8); tas(420.6, 314, 4, 1.4, 1.4); mort(418.4, 311.4, "ped4", (soin,), (cal12, 4), pose="1_15", rot=2.7); debris(411, 309, 426, 317, 9); C.lampe(418, 309.6, "lights_2_warm", 120, CHAUD, 0, .6, True)
    C.trou(409, 270, 441, 308); C.tapis(409, 270, 441, 308, 0)
    # --- premier immeuble : le hall, l'appartement barricade, le petit appartement sur cour ---
    C.piece(409, 292, 441, 308, BRIQUE2, PARQUET); C.tapis(428, 300, 440, 307, CARREAU); C.ligne(427, 292, 427, 308, BRIQUE2); C.ligne(427, 299, 441, 299, BRIQUE2); C.ligne(409, 298, 427, 298, BRIQUE2); C.ligne(418, 292, 418, 298, BRIQUE2); C.tapis(410, 293, 417, 297, CARREAU)
    C.porte(432, 308, "h", "door_office_1_1"); percer(427, 301, 427, 303, PARQUET); C.porte(421, 298, "h"); C.porte(414, 298, "h"); percer(420, 292, 422, 292, PARQUET); C.porte(434, 292, "h"); C.ligne(441, 302, 441, 305, VITREC); C.ligne(413, 308, 418, 308, VITRE)
    C.pose("staircase_64_1", 438.8, 302.6, 0); C.pose("sofa_3x1_24", 438.2, 305.4, .12); C.pose("Cabinet_2", 435.8, 300.9, 0); C.pose("locker_series", 429.8, 300.6, 0); C.pose("bookshelf_1", 433.6, 300.8, .1); debris(428, 300, 440, 307, 8); C.semer(SANG, 428, 300, 440, 307, 5, 0)
    with breches((427, 302), (421, 292)): C.meubler(409, 298, 427, 308, ["bookshelf_light_1", "Cabinet_1", "plant_3", "shelf_wooden_2", "nightstand2"], .4)
    C.pose("Table_wood_2x3_1", 417.4, 303.4, .2); C.pose("sofa_3x1_24", 413.6, 304.6, 1.04); [C.pose(R.choice(CHAISES), x, y, R.uniform(0, 4), "map_decor") for x, y in ((419.4, 302.6), (416.8, 306), (415.4, 302.2))]; C.pose("carpet15", 416, 304, .1, "map_decal")
    C.coin("Kitchen_stove_8", 410.4, 293.2); C.coin("Fridge_1_top", 412.8, 293.2); C.coin("Sink_3", 415, 293.2); C.pose("Table_wood_2x2_1", 411.6, 296.4, .1); C.pose("bed_8", 425.4, 295.2, 0); debris(411, 293, 426, 307, 14)
    for x, y, q in ((429.6, 295.6, "mattress_single_3"), (431.8, 295.4, "mattress_single_10"), (438.6, 296, "mattress_single_1")): image(q, x, y, R.uniform(-.1, .1), 25, 40)
    C.pose("cabinet", 437.2, 293.6, .1); C.pose("table_wood2", 439.6, 294, .2); image("Pizza_open_2", 435.4, 297, .4); image("water_bottle_1", 433.6, 296.8, 1); C.pose("bookshelf_dark_1", 430.6, 293.8, .04); debris(428, 293, 440, 298, 6)
    # --- la cour : le linge, les poubelles, celui qui a saute ---
    C.tapis(410, 286, 440, 291, RUELLE); C.ligne(409, 285, 409, 292, BRIQUE); C.ligne(441, 285, 441, 292, BRIQUE); C.pose("street_dumpster_2", 412, 287.2); C.pose("Trash_can_2", 415, 286.8); C.pose("park_bench_4", 429.4, 290.6, 2.04); C.pose("tree_2_4", 438.4, 288.4); C.pose("ac_exterior", 431.6, 286.6, 0); C.pose("bathroom_washmachine_1_1", 417.6, 290.9, .3)
    C.semer(BAGAGES[-4:], 411, 287, 438, 291, 6, 5, "map_decor"); tas(427, 288.4, 3, 1.2, .8); debris(411, 286, 440, 291, 10); C.pose("Leafes_fallen_1", 437, 290)
    # --- second immeuble : la cage d'escalier, deux appartements, la sortie sur la derniere ligne ---
    C.piece(409, 270, 441, 285, BRIQUE, PARQUET); C.tapis(419, 271, 426, 284, CARREAU); C.ligne(418, 270, 418, 285, BRIQUE); C.ligne(427, 270, 427, 285, BRIQUE); C.ligne(427, 277, 441, 277, BRIQUE); C.ligne(409, 277, 418, 277, BRIQUE); C.tapis(410, 271, 417, 276, CARREAU)
    C.porte(423, 285, "h", "Door_metal_1"); percer(427, 279, 427, 281, PARQUET); C.porte(431, 277, "h"); C.porte(432, 270, "h", "Door_metal_1"); C.porte(418, 281, "v"); C.porte(414, 277, "h"); C.ligne(441, 279, 441, 282, VITREC)
    C.pose("staircase_64_1", 420.6, 273.4, 0); C.pose("Cupboard_7", 424.6, 272, .3); C.pose("fancy_sofa_2", 423, 276.4, .14); debris(419, 276, 426, 284, 6); C.semer(SANG, 419, 276, 426, 284, 5, 0)
    with breches((427, 280)): C.meubler(427, 277, 441, 285, ["bookshelf_dark_1", "Cabinet_2", "shelf_wooden_2", "plant_1", "cabinet"], .5)
    C.pose("sofa_3x1_24", 436.8, 282, 2.1); C.pose("coffee_table", 436.8, 280.4, .1); C.pose("carpet17", 436.4, 280.8, 0, "map_decal"); C.pose("Bed_3", 439.2, 273.4, 0); C.pose("nightstand2", 437, 271.9); C.pose("Cupboard_3", 429.4, 271.8, 0)
    C.pose("bed_8", 411.4, 280.2, 0); C.pose("Table_wood_2x2_1", 411.4, 273.2, 0); C.coin("Kitchen_stove_8", 415.4, 271.2); debris(411, 271, 417, 284, 8); debris(428, 271, 440, 284, 9)
    # --- butin et infectes ---
    mort(429.8, 305, "ped1", (neuf, 7), pose="4_16", rot=1.8); mort(412.4, 301, "ped2", (soin,), (cal12, 4), pose="3_8", rot=.4); mort(436.4, 295.8, "ped3", (soin,), (soin,), (neuf, 9), pose="2_13", rot=2.6); mort(415.4, 295.6, "ped4", (neuf, 7), pose="1_15", rot=1.4)
    mort(431.6, 288, "police", (POMPE,), (cal12, 4), pose="2_13", rot=.8); mort(414, 279.6, "ped2", (soin,), (cal556, 9), pose="3_8", rot=1.1); mort(434, 283, "merc", (cal556, 12), pose="1_15", rot=.2); mort(435.6, 274.6, "ped1", (neuf, 8), pose="4_16", rot=1.3)
    C.groupe(431.4, 303.4, [n, n], 1.4); C.groupe(421.4, 304.4, [n, c], 1.4); C.groupe(425.6, 288.6, [n, r]); C.ennemi(*C.proche(438.6, 294.6), r); C.ennemi(*C.proche(422, 279.4), h); C.groupe(430.6, 282.6, [n, c], 1.2); C.ennemi(*C.proche(412.4, 283), r)
    for x, y, q, coul, f, k in ((432, 304, 110, FROID, .5, 1), (418, 303, 110, CHAUD, .45, 0), (414, 295.4, 80, FROID, .5, 1), (423, 295.4, 80, CHAUD, .4, 0), (434, 296, 100, CHAUD, .6, 0), (423, 280, 110, ROUGE, .55, 0), (434, 280, 115, FROID, .45, 1), (432, 272.8, 80, VERT, .7, 0), (413.6, 281, 85, CHAUD, .4, 1)): C.lampe(x, y, "lights_2_cold", q, coul, 0, f, bool(k))
    C.feu(425.4, 290.6); C.lampe(414, 288, "lights_2_warm", 110, CHAUD, 0, .5, True)

    # ================= passages francs : ce qu'on ne traverse pas est bouche, ce qui reste en impasse recompense (a la fin : aucun tirage d'avant ne bouge) =================
    A.sacs(C, 458.3, 296, 1)                                    # ligne 3 : pas de fente le long de la palissade
    C.pose("street_pavement_pallet_1", 454.3, 296.2, .2)                # ni entre le herisson et les barbeles
    A.sacs(C, 451.6, 307.9, 1)                                  # derriere le nid de la ligne 2 : ferme des l'entree
    mort(411.8, 289.8, "ped3", (soin,), (cal12, 4), pose="3_8", rot=.7)        # le coin de la cour : la buanderie
    mort(421.6, 331, "merc", (soin,), (cal556, 12), pose="2_13", rot=1.1)      # le trottoir nord de la rue de l'hopital

    # ================= la voie libre : A puis B, on avance droit (terrain.degager ; rien n'est tire au sort) =================
    voie_B = [(409, 313.5, 450.5, 313.5), (432.5, 335.5, 432.5, 270.5)]
    degager("T4", voie_B, part=.6)
    retirer((448.8, 296.2), (430.4, 316.6))          # fentes laissees par le rangement (diagnostics/carte/impasses.py)
    abriter("T4", .55)          # moins de paquets dans la rue : des infectes attendent dans les pieces (terrain.abriter)
