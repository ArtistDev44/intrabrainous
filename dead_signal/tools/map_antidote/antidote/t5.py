"""Chars et blindes en colonne, percutes, brules ; au nord, le quai et ses entrepots. Environ 40 infectes, les premiers explosifs.
K5 : la derniere ligne, chars et mitrailleuses. Zones, axes de A et de B : outils.TRONCONS["T5"].

Ce qui s'est passe : la colonne arrivait du pont (ouest) pour relever la derniere ligne. Le char de tete a roule sur les voitures qui fuyaient ;
la foule a perce a K5, la colonne a voulu faire demi-tour dans l'avenue, et tout s'est percute. La queue a tenu un verrou face a l'est.
Le joueur remonte la colonne de la tete vers la queue, d'est en ouest."""
from antidote.outils import *
from antidote.terrain import abriter, degager, retirer

n, r, t, c, h, x_ = "normal", "sprinter", "tank", "spitter", "screamer", "exploder"
AUTO, SERVICE = "door_office_1_1", "Door_metal_1"
EBOULIS = ["Dirt_dump_1", "Dirt_dump_2", "Dirt_dump_3"]; PLANCHES = ["Pile_wood_small_%d" % i for i in range(1, 9)]; PAVES = ["street_pavement_pallet_%d" % i for i in (1, 2, 3, 4)]; SUIE = ["stain_misc_11", "stain_misc_13", "stain_misc_10"]
# armes ramassees sur des soldats morts en tirant : le chargeur est entame
def entame(ident, cal, reste, *mods): return arme(ident, cal, reste, *mods)


# --- briques des deux troncons ---
def debris(x0, y0, x1, y1, n): C.semer(PAPIERS + SANG[:3] + TACHES, x0, y0, x1, y1, max(1, n // 2), 0); C.semer(SACS + CARTONS, x0, y0, x1, y1, max(1, n // 7), 4, "map_decor")      # moins serre que dans outils.py : le troncon est long
def cratere(x, y, rayon, suie=2):
    """Trou d'obus : terre a nu, eboulis au fond, suie autour. On marche dedans."""
    for j in range(int(y - rayon - 1), int(y + rayon + 2)):
        for i in range(int(x - rayon - 1), int(x + rayon + 2)):
            if (i + .5 - x) ** 2 + (j + .5 - y) ** 2 < (rayon * R.uniform(.86, 1.1)) ** 2 and C.mur[j, i] == 0 and C.sol[j, i]: C.sol[j, i] = TERRE
    for _ in range(max(1, int(rayon * 1.2))): C.pose(R.choice(EBOULIS), x + R.uniform(-.55, .55) * rayon, y + R.uniform(-.55, .55) * rayon, R.uniform(0, 4))
    for _ in range(suie): C.pose(R.choice(SUIE), x + R.uniform(-1, 1) * rayon * 1.1, y + R.uniform(-1, 1) * rayon * 1.1, R.uniform(0, 4))
def gravats(x0, y0, x1, y1, gros=3, petits=8):
    """Facade tombee : paves et moellons qui genent le passage, planches et poussiere qui ne le genent pas."""
    C.semer(EBOULIS, x0, y0, x1, y1, petits // 2, 0); C.semer(PLANCHES, x0, y0, x1, y1, petits - petits // 2, 2, "map_decor"); C.semer(PAVES, x0, y0, x1, y1, gros, 14, "map_obstacle")
def douilles(x, y, combien=5, rayon=1.7, q="casing_556_3_1"):
    for _ in range(combien): C.pose(q, x + R.uniform(-rayon, rayon), y + R.uniform(-rayon, rayon), R.uniform(0, 4), "map_decor")
def suie(x, y, combien=2, rayon=2):
    for _ in range(combien): C.pose(R.choice(SUIE), x + R.uniform(-rayon, rayon), y + R.uniform(-rayon, rayon), R.uniform(0, 4))
def huile(x, y, combien=2, rayon=2):
    for _ in range(combien): C.pose(R.choice(TACHES), x + R.uniform(-rayon, rayon), y + R.uniform(-rayon, rayon), R.uniform(0, 4))
def chenilles(points, ecart=2.1):
    """Asphalte laboure par un char : deux bandes claires le long d'une ligne brisee."""
    for (a, b), (e, f) in zip(points, points[1:]):
        L = C.hypot(e - a, f - b); ux, uy = (e - a) / L, (f - b) / L
        for k in range(int(L * 2) + 1):
            for s in (-ecart, ecart):
                i, j = int(a + ux * k / 2 - uy * s), int(b + uy * k / 2 + ux * s)
                if C.mur[j, i] == 0 and C.sol[j, i] in (1067, 13, 1393, 1394, TROTTOIR) and R.random() < .82: C.sol[j, i] = 1140
def arbre(x, y, q=None):
    """Arbre de rue : le feuillage s'efface au-dessus du joueur (classe du jeu map_decor_fade), le tronc arrete."""
    C.pose(q or R.choice(ARBRES), x, y, R.uniform(0, 4), "map_decor_fade"); A._mur_transparent(C, x * 16, y * 16, 12, 12)
def conteneur(q, x, y, rot=0): return C.pose(q, x, y, rot, "map_obstacle", virtualHeight=300, depth=50)      # certaines fiches du catalogue donnent une hauteur de 20 px : on verrait par-dessus
def vitrine(x0, x1, y0, y1, sol, meubles=(), casse=.6):
    """Commerce ferme mais visible : la facade nord (y0) est en verre, casse ou non ; dedans, un sol et quelques meubles. On n'y entre pas."""
    C.tapis(x0 + 1, y0 + 1, x1 - 1, y1 - 1, sol); C.cadre(x0, y0, x1, y1, BRIQUE2); C.toit[y0:y1 + 1, x0:x1 + 1] = True; C.toits.append((x0, y0, x1, y1))
    a = x0 + 2
    while a < x1 - 2:
        b = min(x1 - 2, a + R.randint(3, 5)); C.ligne(a, y0, b, y0, VITREC if R.random() < casse else VITRE); a = b + 2
    for q, x, y, rot in meubles: C.pose(q, x, y, rot)
def quai(x0, x1):
    """Ouvre le bord du canal : le muret (y 216) ne cache plus l'eau."""
    C.trou(x0, 217, x1, 217); C.tapis(x0, 217, x1, 217, DALLE)


with troncon("T5") as T:
    # ================= K5, le dernier carre : x 427-467, y 218-269 =================
    # Repere : la statue au milieu d'un carre de chars et de sacs, sous quatre projecteurs blancs. Tout regarde le sud, d'ou la foule est venue.
    R.seed("K5"); quai(428, 466); C.tapis(427, 217, 467, 219, TROTTOIR)
    for j in range(229, 249):
        for i in range(438, 458):
            if (i + .5 - 447.5) ** 2 + (j + .5 - 238.5) ** 2 < 49: C.sol[j, i] = TROTTOIR
            if (i + .5 - 447.5) ** 2 + (j + .5 - 238.5) ** 2 < 14: C.sol[j, i] = TERRE
    C.pose("Statue_5_Knight", 447.5, 238.5)
    for a in range(4): C.pose("park_bench_1", 447.5 + C.cos(a * 1.571 + .785) * 5, 238.5 + C.sin(a * 1.571 + .785) * 5, a + 1.5)
    A.char(C, 436.2, 240.4, .12); A.char_epave(C, 458.8, 240, -.16); A.camion(C, 447.4, 228.2, EST + .06)                    # le carre : un char de chaque cote, le camion de munitions dans le dos
    A.rangee(C, A.sacs, 442.2, 247.6, 2, .04); A.rangee(C, A.sacs, 451.6, 247.4, 2, -.05); A.sacs_angle(C, 455.8, 245.8, 1.1)      # la breche est entre les deux rangees
    A.mitrailleuse(C, 443.8, 245.4, 0); A.mitrailleuse(C, 452.8, 245.2, .1); suie(457.6, 241, 3, 3)
    for x, y, a, k in ((443.4, 231.6, .1, 1), (454.8, 230.4, -.2, 2), (440.8, 230.8, 1, 2)): A.caisse(C, x, y, a, k)
    # premiere ligne, devant les deux rues du sud : percee au milieu de chacune
    A.barbeles(C, 429, 264.6); A.barbeles_tombes(C, 432.2, 264.4, .15); A.barbeles_tombes(C, 434.4, 266, .7); A.rangee(C, A.barbeles, 437, 263.6, 2)
    A.herisson(C, 443.4, 264, .3); A.barbeles_tombes(C, 449, 263.4, -.1); A.barbeles_tombes(C, 452, 264.2, .25); A.herisson(C, 456, 263.6, .6); A.barbeles(C, 459, 263.6); A.barbeles(C, 462, 263.6); A.barbeles(C, 465.4, 263.8)
    nid(439.4, 257.4); nid(461.4, 257)
    A.voiture_brulee(C, 448.6, 259.4, 2.12, 1); voiture(6, 456.6, 256.4, NORD, -.32); voiture(2, 441.6, 266.6, EST, .06)       # ils ont force la ligne avec leurs voitures
    cratere(445, 254, 1.8); cratere(463, 247.6, 1.5); cratere(432.4, 249.4, 1.4)
    # au nord-est, le poste de secours : le coin calme
    C.pose("police_car_6", 463.4, 226.4, .06)
    for x, y, a in ((456.6, 220.4, 1), (456.8, 223.2, 1.05)): C.pose("bed_single_1", x, y, a)
    C.pose("medical_trashcan", 459, 226.2); C.pose("Table_wood_4x2_1", 453.4, 220.2, 0); C.pose("roadblock_6", 459.4, 230.4, .1); C.pose("roadblock_6", 463, 230.6, -.05)
    for x, y in ((430.6, 220), (437.4, 219.6), (444.4, 220)): arbre(x, y)
    for x, y, a in ((434, 219.4, 0), (441, 219.4, 0)): C.pose("park_bench_4", x, y, a)
    corps(439.2, 250.2, "merc", rot=1.2); corps(464, 263.6, "ped2", rot=.1); corps(438, 263.8, "ped4", rot=2.2)
    debris(428, 219, 466, 268, 26); C.semer(SANG, 430, 247, 464, 267, 10, 0); douilles(444.6, 244.6, 8); douilles(452, 244.4, 8); douilles(439.4, 256.4, 6); douilles(461.4, 256, 7)

    # ================= A, facades du sud (y 261 et plus) : commerces, retraits, un immeuble eventre, un chantier =================
    R.seed("facades"); C.trou(218, 261, 408, 284); C.tapis(218, 261, 408, 284, 0)
    vitrine(409, 427, 261, 268, 931, [("bar_bartable_glass_1", 422, 266, 0), ("bar_bartable_glass_1", 418, 266, 0), ("table_outdoor2", 413, 264, 0), ("table_outdoor2", 419, 263.6, .3), ("Chair_fell", 415.4, 264.6, .6), ("Fridge_1_top", 412.4, 267, 0)], .8)      # le bar
    ferme(396, 261, 408, 284, BRIQUE)
    C.tapis(377, 261, 395, 268, 25); vitrine(376, 396, 269, 284, 893, [("bar_table_1", 381, 273, 0), ("bar_table_1", 387.6, 273.4, .1), ("bar_table_1", 392, 276, 1), ("restaurant_oven_4", 380, 282, 0), ("Kitchen_tabletop_1x3_1", 385, 282, 0)], .5)              # la terrasse, en retrait
    ferme(338, 261, 349, 284, BETON); C.piece(349, 261, 376, 279, BRIQUE2, 931); ferme(349, 279, 376, 284, BRIQUE)                                                                                                                                             # la concession automobile
    C.tapis(306, 261, 338, 274, TROTTOIR); ferme(306, 275, 338, 284, BRIQUE2); C.ligne(338, 261, 338, 284, BETON)                                                                                                                                              # le square
    vitrine(285, 306, 261, 270, 929, [("storeshelf_metal_6", 290, 266, 0), ("storeshelf_metal_3", 295.6, 266, 0), ("storeshelf_metal_6", 301, 266, 0), ("cash_desk_metal_1", 303, 264, 1)], .7); ferme(285, 270, 306, 284, BRIQUE)                                # l'epicerie
    ferme(252, 261, 264, 284, BRIQUE2); ferme(218, 261, 230, 284, BETON)

    # ================= A, la colonne, d'est en ouest =================
    R.seed("colonne")
    voiture(4, 421.6, 245.8, OUEST, .06, bagages=1); C.pose("roadblock_3", 425.4, 255.6, .8); C.pose("roadblock_6", 423.4, 257.3, .2); C.pose("street_dumpster_1", 415.6, 259.7, 0)
    # 1. la tete : le char a roule sur les voitures qui fuyaient ; la carcasse de la derniere est encore sous ses chenilles
    chenilles([(396, 251.4), (408, 250.4)]); voiture(3, 411.4, 252.6, OUEST, .3); voiture(9, 409.6, 248.8, OUEST, -.22); A.voiture_brulee(C, 413.4, 250.4, 1.4, 2); A.char(C, 404.4, 250.4, EST - .06); verre(412, 250, 9); huile(411, 250, 3); C.pose("tire_1", 414.4, 254.6, .4)
    # 2. le blinde a voulu doubler par la terrasse du cafe
    A.blinde(C, 386.4, 259.8, EST + .3); A.voiture_brulee(C, 393, 248.8, .92, 3); voiture(7, 393.6, 252.6, NORD, .14); voiture(0, 382.4, 248.8, OUEST, .08, bagages=2); chenilles([(378, 254.6), (386, 258.6)], 1.6)
    for x, y, a in ((394.2, 262.6, .2), (380.4, 266, .6), (384.4, 267.4, 1.4), (394, 267.2, 0)): C.pose("table_outdoor2", x, y, a)
    for x, y, q in ((384, 264.6, "Chair_fell"), (393.4, 266, "balcony_chair"), (383, 266.4, "Chair_fell"), (388, 265.4, "balcony_chair"), (378.8, 264.4, "Chair_fell")): C.pose(q, x, y, R.uniform(0, 4))
    arbre(378.4, 262.4); arbre(394.6, 262.2)
    # des palettes de pavés renversées sur la chaussée : on serpente un peu
    gravats(394, 253, 400, 258, 2, 4)
    # 3. temps fort : un char s'est encastre dans la concession automobile
    C.trou(355, 261, 368, 261); C.ligne(351, 261, 353, 261, VITREC); C.ligne(370, 261, 374, 261, VITREC); chenilles([(374, 249.6), (367, 251), (362.6, 256), (361.4, 268)]); A.char(C, 361.4, 264.6, .1)
    voiture(8, 364.4, 270.4, SUD, .7); voiture(4, 359.8, 272.6, SUD, -.2)                                                       # deux voitures neuves sous le canon et les chenilles
    for q, x, y, a in (("Car_11_3", 370.6, 266.4, .06), ("Car_10_5", 352.2, 265.4, .02), ("Car_12_3", 371.4, 274.4, .05), ("table_office_9", 351.6, 274, 1), ("plant_3", 350.8, 277.6, 0)): C.pose(q, x, y, a)
    gravats(355, 257, 369, 262, 0, 10); [C.pose(q, x, y, a) for q, x, y, a in ((PAVES[0], 366.4, 258.6, .2), (PAVES[1], 368.4, 260, .5), (PAVES[2], 365.8, 260.6, 0), (PAVES[3], 354, 259.4, .3), (PAVES[0], 358, 255.4, .8), (PAVES[1], 357.6, 255, .2))]; verre(357, 262.6, 6); verre(367, 262.4, 6); A.blinde_epave(C, 355.6, 247.2, OUEST + .08); suie(352, 248, 3); A.voiture_brulee(C, 370, 250.4, 1.3, 1); voiture(5, 375.6, 256.8, EST, -.04)
    # 4. trois vehicules emmeles juste avant la traverse
    A.camion(C, 338.4, 256.2, EST + .12); A.voiture_brulee(C, 344.6, 252.4, 2.3, 2); voiture(1, 333, 251.4, OUEST, -.35, bagages=1); cratere(345.4, 257.2, 1.6); verre(346, 252, 4)
    # --- le square et la traverse : le moment calme, au milieu ---
    for a in ((309, 263, 318, 272), (326, 263, 335, 272)):
        C.tapis(*a, HERBE); [arbre(x, y) for x, y in ((a[0] + 1.6, a[1] + 2), (a[2] - 1.4, a[1] + 1.6), (a[0] + 2.2, a[3] - 1), (a[2] - .8, a[3] - 1.4))]
    C.pose("sculpture2", 322.4, 271.4); C.pose("park_bench_1", 317.2, 263.4, 0); C.pose("park_bench_1", 329, 262, 0); C.pose("park_bench_2", 322.4, 274, 2)
    A.sacs(C, 313.6, 259.4); A.sacs(C, 311.4, 257.4, 1); A.caisse(C, 314.4, 257.2, .1, 1); C.pose("roadblock_6", 328.4, 246.4, 1); C.pose("street_slate_1", 317.6, 245, .1)
    # 5. le choc : le char faisait demi-tour, le camion de ravitaillement arrivait en face
    A.char(C, 302.2, 254.4, OUEST + .07); A.camion(C, 290.8, 251.8, EST - .1); A.caisse(C, 286.6, 258.6, .3, 2); A.caisse(C, 289.6, 259, 1.1, 1); huile(296, 254, 4); verre(296.2, 253.6, 5); chenilles([(312, 249), (306, 253.4), (301, 254.4)]); voiture(2, 309, 248.8, OUEST, .1)
    # 6. temps fort : le camion de munitions a saute, l'immeuble est tombe dans l'avenue
    cratere(274, 254.6, 4.4, 5); cratere(280.4, 258.4, 1.4); cratere(264.6, 256.6, 1.6); C.pose(PAVES[2], 266, 256.4, .3); C.pose(PAVES[0], 267.4, 257.4, .8)
    A.char_epave(C, 277.8, 248.2, EST - .22); A.blinde_epave(C, 267.4, 248.2, 2.72); A.voiture_brulee(C, 271.8, 245.8, 1.4, 3)
    C.tapis(265, 261, 284, 270, 75); C.cadre(264, 261, 285, 284, BRIQUE); C.trou(268, 261, 281, 261); C.tapis(265, 271, 284, 283, 75)
    C.ligne(265, 271, 284, 271, MURET); C.ligne(270, 268, 270, 271, BRIQUE); C.ligne(279, 270, 279, 276, BRIQUE); C.ligne(265, 277, 273, 277, MURET)      # les cloisons des etages du bas
    gravats(266, 262, 283, 270, 9, 18); gravats(270, 258, 280, 262, 0, 6); suie(274, 259, 4, 4)
    # 7. le demi-tour manque : un blinde en travers, le char suivant arrete contre lui
    A.blinde(C, 255.8, 254.8, NORD + .18); A.char(C, 245.8, 249, EST + .03); voiture(6, 250.6, 258.6, EST, .06, bagages=1); cratere(250.4, 247, 1.5)
    # 8. la queue : les derniers ont decharge les camions et tenu un verrou face a l'est
    for y in (245.4, 248.4): A.sacs(C, 233.8, y, 1)
    A.sacs_angle(C, 234, 250.6, 2); A.sacs(C, 233.6, 258.4, 1); A.mitrailleuse(C, 231.6, 247, EST); A.barbeles(C, 236.6, 245.6, 1); A.barbeles(C, 236.8, 258.8, 1); A.barbeles_tombes(C, 236.4, 252.4, 1.2); A.barbeles_tombes(C, 237.2, 255.4, .8)
    A.camion(C, 224.4, 246.8, EST + .03); A.camion(C, 225.6, 258, EST - .03); A.caisse(C, 231.4, 250.2, .1, 1); A.caisse(C, 228, 250, 0, 2); A.caisse(C, 222.6, 250, .1, 1)
    # chantier arrete, derriere sa cloture : le batiment d'en face n'a jamais ete fini
    C.tapis(231, 261, 251, 284, TERRE); C.ligne(231, 261, 251, 261, GRILLE); C.ligne(230, 261, 230, 284, BETON); C.ligne(252, 261, 252, 284, BRIQUE2); C.ligne(231, 284, 251, 284, BETON)
    C.cadre(234, 268, 248, 280, MURET); C.tapis(235, 269, 247, 279, 75); C.ligne(241, 268, 241, 274, MURET)
    for q, x, y, a in (("Container_small_1_y", 246.4, 264, 0), ("street_pavement_pallet_1", 233, 263.4, 0), ("street_pavement_pallet_2", 235.4, 263.2, .1), ("street_pavement_pallet_3", 233.2, 265.8, .2), ("Pile_wood_big_3", 238.4, 264, .1), ("warehouse_bags_1", 238, 271, 0), ("warehouse_bags_2", 239.4, 272.4, .6), ("industrial_stepladder_4", 244, 272, .2), ("Generator_1", 245, 282, 0)): C.pose(q, x, y, a)

    # ================= B, le quai et ses entrepots, d'est en ouest : x 218-426, y 217-243 =================
    # On traverse cinq batiments. Rien ne communique avec l'avenue, sauf la traverse ; on la voit par les grilles et les murs perces.
    R.seed("quai"); C.trou(218, 217, 318, 243); C.trou(326, 217, 426, 243); quai(218, 426); C.tapis(218, 233, 318, 243, DALLE); C.tapis(326, 233, 426, 243, DALLE)
    # --- l'entree du port : cloture, barriere ouverte, poste des douanes ---
    C.ligne(424, 217, 424, 233, GRILLE); C.trou(424, 225, 424, 229); C.piece(413, 233, 427, 243, BRIQUE2, 932); C.porte(418, 233, "h", SERVICE); C.ligne(421, 233, 424, 233, VITREC); C.ligne(415, 243, 418, 243, BARREAUX)
    C.pose("roadblock_11", 422.4, 230.4, 1.1); C.pose("street_dumpster_2", 414.6, 231.4, 0); C.pose("table_office_9", 422.6, 236, 0); C.pose("office_chair_1", 422, 238, .3); C.meubler(413, 233, 427, 243, ["closet_office_1", "locker_1", "photocopier", "shelves_1", "Cabinet_2"], .5)
    conteneur("Container_small_1_r", 418, 219.6); C.pose("street_water_container_1", 423, 218.6, 0); debris(414, 218, 426, 231, 8); debris(414, 234, 425, 242, 8)
    # --- entrepot 4 : trois rangees de rayonnages, une allee qui serpente ---
    C.piece(380, 217, 412, 243, BETON, 75); C.trou(412, 225, 412, 229); C.trou(380, 233, 380, 237)
    for a, b in ((384, 389), (394, 398), (404, 408)): C.ligne(a, 217, b, 217, VITREC)
    for a, b in ((384, 388), (391, 395)): C.ligne(a, 243, b, 243, BARREAUX)
    C.ligne(399, 235, 412, 235, BETON); C.ligne(399, 235, 399, 243, BETON); C.porte(403, 235, "h", SERVICE); C.ligne(407, 235, 410, 235, VITREC); C.tapis(400, 236, 411, 242, 1140)      # le bureau du chef de quai
    etagere = lambda x, y, a=1: C.pose("Warehouse_shelves_%d" % R.choice((1, 4, 5, 9, 11, 15, 17, 19, 21, 23, 25)), x, y, a)
    for x, ys in ((405, (219.6, 223.8, 228)), (395.6, (219.6, 223.8, 233.6, 237.8)), (387.4, (219.6, 223.8, 236.2, 240.4))): [etagere(x, y) for y in ys]
    etagere(389, 233, .62); C.pose("forklift_1_body", 401.8, 221.4, 2.12); C.pose("wooden_box_5", 408.8, 219.4, 1); C.pose("wooden_box_6", 392.2, 219, 0); C.pose("Pallet_10", 398.2, 233.6, .3); C.pose("box_wood_2", 382.8, 219.6, .1); C.pose("wooden_box_11", 382.8, 223.2, 0); C.pose("warehouse_barrel_1", 381.8, 226); C.pose("street_water_container_2", 410, 232.8, 0)
    C.pose("table_office_9", 408.6, 239.2, 0); C.pose("office_chair_2", 408, 237.4, .4); C.pose("whiteboard_1", 404, 242.4, 2); C.meubler(399, 235, 412, 243, ["closet_office_3", "shelves_2_11", "locker_1"], .5); C.semer(CARTONS, 382, 219, 410, 234, 9, 5, "map_decor"); debris(382, 219, 410, 242, 16)
    # --- le parc a conteneurs : la grue tenait encore sa charge ---
    C.ligne(346, 243, 379, 243, BETON); C.ligne(345, 217, 345, 243, BRIQUE)
    conteneur("Container_small_1_y", 371.8, 219.4, .03); C.pose("container_crane_1", 371.6, 226.4, 0)
    conteneur("container_big_1_r", 354.6, 236.7); conteneur("container_big_1_g", 355.2, 222.4, .06); conteneur("Container_small_1_g", 356.6, 231.8, .08); conteneur("Container_very_small_1_thin_r", 349.4, 241.2); conteneur("Container_smallest_1_y", 365.6, 219.2, 1)
    for q, x, y, a in (("Pallet_5", 347.2, 225.2, .1), ("Pallet_11", 349, 225, .4), ("wooden_box_9", 348, 233.6, 0), ("tire_8", 365, 226.4, .2), ("Barrel_top_1", 365, 242.4, 0), ("street_dumpster_1", 372, 242, 0), ("wooden_box_5", 377, 241.4, 0)): C.pose(q, x, y, a)
    huile(371, 239, 3); debris(347, 219, 379, 242, 14)
    # --- les bureaux du port : l'accueil, le bureau des douanes, les archives ---
    C.piece(328, 226, 345, 243, BRIQUE2, 932); C.ligne(337, 226, 337, 243, BRIQUE2); C.ligne(328, 234, 337, 234, BRIQUE2); C.tapis(338, 227, 344, 242, 893)
    C.porte(345, 230, "v", AUTO); C.porte(337, 239, "v"); C.porte(332, 234, "h"); C.porte(328, 239, "v", SERVICE); C.ligne(339, 226, 343, 226, VITREC); C.ligne(330, 243, 334, 243, BARREAUX); C.ligne(339, 243, 342, 243, BARREAUX)
    C.pose("table_office_19", 339.9, 235.6, 0); C.pose("chair_waiting_room", 339, 228.2, 0); C.pose("chair_waiting_room", 341.2, 228.2, 0); C.pose("vending_machine_nice1", 344, 241.8, 1, "vending_machine"); C.pose("plant_3", 338.8, 242)
    C.pose("table_office_9", 332.4, 241.6, 0); C.pose("office_chair_1", 334.6, 240.4, .2); C.pose("whiteboard_3", 335, 235.4, 0); C.pose("photocopier", 329.6, 235.6, 0)
    for x in (334.6, 335.8): C.pose("shelves_2_11", x, 228.8 if x < 335 else 232, 0)
    C.meubler(328, 226, 337, 234, ["shelves_1", "closet_office_6", "box_of_paperwork2"], .5); C.semer(["print_paper_1", "print_paper_3", "papers"] + PAPIERS, 329, 227, 344, 242, 14, 0)
    conteneur("container_big_1_thin_r", 336.2, 219.2, .02); conteneur("Container_small_1_g", 339.4, 223.4, .16)              # tombes de la grue : le bord du quai est ferme
    # --- la cantine des dockers et la traverse : le moment calme ---
    C.piece(307, 233, 318, 243, BRIQUE2, 893); C.porte(313, 233, "h"); C.ligne(309, 233, 310, 233, VITRE); C.ligne(326, 243, 327, 243, BRIQUE)
    C.pose("Table_wood_6x2_5", 311, 238.6, 0); C.pose("Table_wood_4x2_1", 315.6, 240.6, 1); C.meubler(307, 233, 318, 243, CUISINE, .35)
    for x, y, a in ((310, 219.4, 0), (316, 219.4, 0)): C.pose("park_bench_1", x, y, a)
    for x, y in ((309, 229.4), (324.4, 219.6)): arbre(x, y)
    C.pose("street_water_container_1", 323.6, 227.6); C.pose("Pallet_8", 320.4, 219.2, .2); C.pose("Pile_wood_big_1", 317, 231, .2); debris(308, 218, 327, 232, 8); debris(319, 233, 325, 243, 5)
    # --- l'atelier du canal, requisitionne : un blinde sur cales, son moteur a terre ---
    C.piece(270, 217, 306, 243, BETON, 75); C.ligne(287, 217, 287, 243, BRIQUE); C.trou(287, 231, 287, 235); C.trou(306, 220, 306, 224); C.trou(270, 229, 270, 233)
    for a, b in ((274, 279), (290, 295), (299, 303)): C.ligne(a, 217, b, 217, VITREC)
    A.blinde(C, 296.6, 230.4, .03); C.pose("milling_machine_3", 304, 232, 1); C.pose("Generator_1", 292.2, 239.8, 0); C.pose("table_office_9", 302, 236, 1); C.pose("industrial_stepladder_2", 299.8, 228.8, 1)
    for q, x, y, a in (("tire_8", 299.8, 240.4, .3), ("tire_7", 293.6, 236.4, .2), ("toolbox_6", 300.2, 231.6, .1), ("toolbox_8", 303.6, 228.4, 1), ("welding_machine_3", 300, 234.4, .4), ("tire_6", 297.4, 237.4, 0), ("barrel_1", 303.6, 240.6, 0)): C.pose(q, x, y, a)
    huile(296, 236, 4, 4)
    for q, x, y, a in (("cnc_machine_4", 290.4, 219.4, 0), ("shelves_12", 294.8, 218.6, 0), ("shelves_18", 298, 218.6, 0), ("big_locker_grey_1", 302.4, 218.8, 0), ("bandsaw_heavy", 304.8, 227.6, 1), ("shelves_1", 296.6, 242.3, 2), ("box_wood_3", 304.8, 237.6, .1), ("cnc_machine_2", 289.4, 226.6, 3)): C.pose(q, x, y, a)
    # l'explosion de l'avenue a souffle le mur sud : on voit le cratere par la breche, les gravats ferment le passage
    C.ligne(273, 243, 283, 243, MURET); C.ligne(276, 243, 277, 243, BETON); gravats(275.6, 239, 285, 243, 7, 10); suie(278, 241, 3, 3)
    A.camion(C, 279, 222.8, OUEST + .04); C.pose("Warehouse_shelves_9", 284.4, 227.4, 0); C.pose("Warehouse_shelves_23", 280.2, 227.4, 0); C.pose("wooden_box_5", 273.4, 229, 0); C.pose("wooden_box_1", 272.6, 240.8, .2); C.pose("Pallet_10", 281, 230.2, .1)
    A.caisse(C, 284.8, 219.4, 1, 1); A.caisse(C, 272.6, 219.6, .1, 2); debris(271, 218, 286, 238, 12); debris(288, 218, 305, 242, 10)
    # --- la cour de chargement : une cloture la coupe en deux ---
    C.ligne(246, 243, 269, 243, BRIQUE); C.ligne(250, 243, 256, 243, GRILLE); C.ligne(262, 243, 266, 243, GRILLE); C.ligne(259, 217, 259, 243, GRILLE); C.trou(259, 226, 259, 230)
    A.camion(C, 252, 223, NORD + .06); A.voiture_brulee(C, 266, 233.6, .2, 1); conteneur("Container_small_1_thin_g", 253.4, 241.2)
    for q, x, y, a in (("Pile_wood_big_3", 267.4, 220, 0), ("Pile_wood_big_4", 267.6, 223.4, .1), ("Pile_wood_big_3", 267.4, 226.6, .2), ("wooden_box_6", 261.4, 220, 1), ("Pallet_8", 247.6, 219.4, 0), ("Pallet_7", 247.6, 221.8, .1), ("street_pavement_pallet_1", 257.4, 233.6, 0), ("street_pavement_pallet_4", 257.2, 236, .1), ("pallet_jack_1", 249.6, 231, .7)): C.pose(q, x, y, a)
    A.caisse(C, 256, 219, .1, 1); A.caisse(C, 256.4, 222.6, 0, 2); A.caisse(C, 248, 227.4, 1.1, 1); arbre(261.8, 240.6); arbre(268, 240.4); C.tapis(260, 238, 269, 242, HERBE); debris(247, 218, 268, 242, 14)
    # --- le depot de l'armee : le dortoir, puis les munitions ---
    C.piece(222, 217, 245, 243, BETON, 932); C.trou(245, 231, 245, 235); C.trou(222, 225, 222, 229); C.ligne(234, 217, 234, 243, BETON); C.trou(234, 226, 234, 230)
    C.ligne(218, 233, 222, 233, BRIQUE); C.ligne(218, 233, 218, 243, BRIQUE); C.ligne(218, 243, 222, 243, BRIQUE); C.tapis(219, 234, 221, 242, 0); C.ligne(236, 217, 240, 217, VITREC); C.ligne(226, 217, 230, 217, VITREC); C.ligne(225, 243, 230, 243, BARREAUX); C.ligne(237, 243, 241, 243, BARREAUX)
    for x, y, a in ((236.4, 220.2, 0), (239.4, 220.2, 0), (242.6, 220.4, .06), (236.4, 240.6, 0), (239.4, 240.6, 0)): C.pose("bed_single_1", x, y, a)
    C.pose("locker_series", 243.6, 225.6, 1); C.pose("locker_1", 243.6, 229.2, 1); C.pose("Table_wood_4x2_1", 236.2, 234.6, 1); C.pose("mattress_single_11", 241, 231, .8, "map_decor")
    for x, y, a, k in ((225, 220, 0, 1), (228.4, 219.4, 0, 1), (231.6, 232.6, 1, 2), (228, 233, 0, 1), (228.2, 235, 0, 1), (224.8, 235.6, 1, 2), (231.8, 236.4, 1, 1), (224.6, 240, 1, 1), (232.4, 222.6, 1, 2)): A.caisse(C, x, y, a, k)
    C.pose("table_office_9", 228, 240.4, 0); C.pose("radio_1", 228.6, 240.2, 0, "map_decor"); C.pose("big_locker_grey_1", 231, 218.8 + .2, 0); A.sacs(C, 226.6, 223.2, 1); A.sacs(C, 226.6, 230.8, 1); A.mitrailleuse(C, 228.6, 230.6, EST); debris(235, 218, 244, 242, 10); debris(223, 218, 233, 242, 8)
    # ================= corps, armes et soins =================
    R.seed("corps T5")
    # K5 : les servants des quatre mitrailleuses, puis le poste de secours
    mort(447.6, 246, "merc", (entame("hk417", "7.62x51MM", 6),), rot=.2); mort(439.6, 254.4, "merc", (cal556, 9), rot=1.9); mort(461.2, 253.8, "merc", (neuf, 8), rot=.6); mort(454.6, 226, "merc", (gilet,), rot=1.4); mort(459.6, 226.6, "bodyg", (soin,), (soin,), rot=2.8)
    # A : les equipages, a cote de leur vehicule
    mort(397.2, 255.6, "merc", (entame("g36c", "5.56x45MM", 9),), (soin,)); mort(414.6, 257.2, "ped2", (neuf, 5)); mort(390.8, 257.6, "merc", (cal556, 6)); mort(382.6, 264, "ped4", (soin,))
    mort(367.4, 256.2, "merc", (entame("famas", "5.56x45MM", 11, "foregrip", "compensator"),)); mort(366.4, 275.4, "ped1", (soin,), (neuf, 6)); mort(354.6, 271.6, "merc", (gilet,))
    mort(349.4, 254.6, "merc", (soin,)); mort(316.4, 258.6, "bodyg", (soin,), (soin,)); mort(298, 249.6, "merc", (cal762, 5)); mort(288.4, 248, "ped3", (neuf, 5))
    mort(272, 263, "merc", (entame("saiga12k", "12G", 4, "compensator"),), (soin,)); mort(262, 258.4, "merc", (cal556, 6)); mort(252, 250.4, "merc", (neuf, 7))
    mort(231, 252.6, "merc", (entame("ar15", "5.56x45MM", 9, "reflex_sight", "foregrip"),)); mort(226.6, 253, "merc", (soin,)); mort(219.6, 252.6, "truck", (neuf, 5))
    corps(413.2, 250, "ped1", rot=.7); corps(361.6, 271.4, "ped3", rot=.2); corps(237.2, 257.6, "ped4", rot=1.1); corps(236.6, 246, "ped2", rot=2.9)      # sous les chenilles, dans les barbeles
    # B : les dockers, puis les soldats du depot
    mort(419.4, 239.4, "police", (neuf, 6), (soin,)); mort(401.4, 227.4, "truck", (cal12, 3)); mort(392, 237, "merc", (entame("mp5", "9x19MM", 12, "drum_magazine"),)); mort(404.6, 239.4, "truck", (soin,), (neuf, 5))
    mort(366, 228.6, "merc", (cal556, 6)); mort(358, 240.6, "merc", (gilet,), (soin,)); mort(331, 231.4, "ped4", (soin,)); mort(341, 239.4, "merc", (soin,))
    mort(321.6, 226.4, "ped3", (soin,), (soin,)); mort(311.6, 235.8, "truck", (neuf, 6)); mort(303.4, 226, "truck", (soin,)); mort(290.6, 233.4, "merc", (entame("saiga12k", "12G", 4),)); mort(273, 236.4, "merc", (neuf, 6))
    mort(256, 226, "merc", (neuf, 6)); mort(248.4, 237, "ped2", (soin,)); mort(241.4, 236.6, "merc", (gilet,), (neuf, 6)); mort(230.4, 230.4, "merc", (entame("hk417", "7.62x51MM", 8, "extended_magazine"),), (cal762, 5), rot=.7)
    for x, y, k in ((397, 253.6, 4), (367, 257.4, 4), (231.8, 249, 9), (229.4, 228.6, 8), (392, 235, 5)): douilles(x, y, k)
    C.semer(SANG, 330, 245, 426, 260, 16, 0); C.semer(SANG, 220, 245, 306, 260, 14, 0); C.semer(SANG, 223, 218, 412, 242, 18, 0)
    for a in ((377, 244, 427, 260), (326, 244, 377, 260), (264, 244, 318, 260), (219, 244, 264, 260)): debris(*a, 14)

    # ================= infectes : 4 a K5, 23 sur l'avenue, 16 sur le quai =================
    R.seed("infectes T5")
    for x, y, q in ((432.6, 233.6, [n, n]), (461.6, 236.6, [r, c]),
                    (395.6, 257.4, [n, n]), (391.6, 251, [r]), (379.6, 251.6, [n, x_]), (364.4, 250.6, [r, n]), (369.6, 270.6, [x_]), (354.8, 270.6, [n]), (343.6, 247, [n, c]),
                    (295.6, 246.4, [n, n, h]), (276.6, 256.4, [x_, n, r]), (262.4, 254, [c]), (250.4, 254.4, [r, n]), (238.6, 255, [x_]), (225.4, 251.4, [n, c]),
                    (401.4, 223.6, [n]), (391.4, 239, [n, r]), (384, 230.6, [c]), (363.6, 227.6, [x_]), (350, 230.6, [n, r]), (341.4, 232, [n]), (331.4, 237, [h]),
                    (290.4, 221.6, [n]), (277.6, 232.4, [x_, n]), (253.6, 236.6, [r, r]), (239.4, 227.6, [n]), (227.4, 227, [c])): C.groupe(x, y, q)

    # ================= lumieres : l'avenue en file continue, le quai dans le noir =================
    R.seed("lumieres T5")
    for x, y, a in ((441.6, 233.6, 2.5), (453.4, 233.6, 3.5), (441.6, 243.4, 1.5), (453.4, 243.4, .5)): reverbere(x, y, FROID, a, 215)                                                                       # les projecteurs du carre
    for x, y in ((458, 267.6), (428.4, 262.4)): reverbere(x, y, CHAUD, 3)
    for x, nord in ((426, 1), (411.6, 0), (399.4, 1), (387.4, 1), (375.4, 1), (360.6, 1), (348, 0), (335.4, 1), (317.6, 1), (305.4, 0), (297.6, 1), (286.6, 1), (262.4, 0), (253.6, 1), (243.4, 0), (232, 1), (219.6, 0)): reverbere(x, 244.6 if nord else 259.6, CHAUD, 1 if nord else 3)
    reverbere(322.4, 262, CHAUD, 1, 170); reverbere(322, 234, CHAUD, 0, 140, .7); reverbere(464.6, 219.4, FROID, 1, 150)
    # trois trous dans la file : la terrasse du cafe, l'amas avant la traverse, la premiere ligne de K5
    reverbere(395.5, 264.5, CHAUD, 3); reverbere(344.5, 247.5, CHAUD, 1); reverbere(443, 269.4, CHAUD, 3)
    reverbere(272.5, 252.5, CHAUD, 1, 150, .8)                          # le bord du cratere : plus de trou noir sur la route
    for x, y in ((434.6, 252.6), (283.4, 260), (313.4, 226.6), (225.4, 250), (262, 233.4)): C.feu(x, y)
    for x, y, q, coul, f, k in ((420, 238, 110, FROID, .7, 1), (408, 224, 130, FROID, .6, 0), (392, 229, 140, FROID, .55, 1), (383.6, 238, 100, ROUGE, .7, 0), (405.6, 239, 90, CHAUD, .8, 0), (371.6, 226, 150, ROUGE, .8, 0), (354, 232, 110, FROID, .4, 1),
                                (341, 231, 105, FROID, .6, 1), (332.4, 238.6, 90, CHAUD, .7, 0), (332.4, 230, 85, FROID, .5, 1), (313, 238, 100, CHAUD, .9, 0), (296.6, 229, 150, FROID, .75, 0), (279, 230, 130, FROID, .5, 1), (252.6, 233, 110, CHAUD, .5, 1), (240, 228, 120, FROID, .6, 1), (228, 230, 130, ROUGE, .8, 0), (219.6, 226, 100, FROID, .6, 0)): C.lampe(x, y, "lights_2_cold", q, coul, 0, f, bool(k))

    # ================= passages francs : ce qu'on ne traverse pas est bouche (a la fin : aucun tirage d'avant ne bouge) =================
    for q, x, y, a in ((PAVES[0], 467.2, 263.8, 0), (PAVES[1], 273.5, 264, .4), ("wooden_box_1", 285.4, 240.2, .2)): C.pose(q, x, y, a)
    A.sacs(C, 436, 265.8, 1); A.sacs(C, 436, 268.6, 1); A.sacs(C, 261, 245.4, 1)               # derriere la premiere ligne de K5, a l'ouest
    A.caisse(C, 328.2, 222.2, 1, 2); A.caisse(C, 328.2, 224.8, 1, 1)                           # entre les conteneurs tombes de la grue
    A.caisse(C, 383.8, 228, 0, 1); A.caisse(C, 391.6, 225.6, 0, 2)                             # entrepot 4 : le fond des rayonnages est bourre de caisses
    A.caisse(C, 382, 237, 0, 1); A.caisse(C, 385, 237, 0, 2)
    # les impasses gardees : un mort, et de quoi justifier le detour
    R.seed("impasses T5")
    mort(466, 267.6, "police", (soin,), (neuf, 8))                                             # K5, le coin sud-est
    mort(377.6, 220, "merc", (gilet,), (cal556, 20))                                           # au bout du quai, derriere la grue
    mort(263.4, 219.6, "truck", (soin,), (cal12, 4))                                           # le fond de la cour de chargement
    mort(273, 223.6, "merc", (soin,), (cal762, 7))                                             # derriere le camion de l'atelier
    mort(240.6, 222.8, "merc", (soin,), (neuf, 10))                                            # le coin du dortoir
    mort(459.6, 262.2, "merc", (soin,))
    mort(263.6, 241.6, "merc", (neuf, 8), (soin,))                                             # la cour, derriere l'epave
    soin(*C.proche(312.6, 237.4)); soin(*C.proche(274.2, 237.6))                               # la cantine, l'atelier : un bandage a cote du mort

    # ================= la voie libre : A puis B, on avance droit (terrain.degager ; rien n'est tire au sort) =================
    voie_B = [(450.5, 252.5, 450.5, 228.5), (450.5, 228.5, 218, 228.5)]
    degager("T5", [(450.5, 269.5, 450.5, 252.5), (450.5, 252.5, 218, 252.5)], part=.45)
    degager("T5", voie_B, part=.6, tout=True)
    reverbere(447.5, 254.5, CHAUD, 1, 150, .8)                              # la fleche passe droit ici depuis que la voie est degagee
    retirer((304.8, 237.6), (299.8, 240.4), (302, 236), (293.6, 236.4))          # fentes laissees par le rangement (diagnostics/carte/impasses.py)
    abriter("T5", .55)          # moins de paquets dans la rue : des infectes attendent dans les pieces (terrain.abriter)
