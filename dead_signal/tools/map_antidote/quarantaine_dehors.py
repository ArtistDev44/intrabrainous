"""DEAD SIGNAL - les dehors de QUARANTAINE : un boulevard qui fait le tour du quartier boucle, quatre zones.

Nord : l'autoroute figee et le barrage militaire. Sud : le parc et le camp d'evacuation. Ouest : le port sec et ses
conteneurs. Est : le parking et la station-service. Le quartier s'ouvre par douze passages : les quatre bouts de rue et
deux breches de chaque cote ; chacun donne sur un chemin droit jusqu'au boulevard, qui boucle : aucune impasse.
Coordonnees : cases de la carte entiere (carte_quarantaine.py en a fixe la taille)."""
import militaire as M

# Passages perces dans l'enceinte du quartier : (x0, y0, x1, y1) du mur ouvert, puis le chemin jusqu'au boulevard
RUES = [((164, 56, 175, 56), (166, 34, 173, 57)), ((164, 159, 175, 159), (166, 158, 173, 180)),
        ((58, 102, 58, 113), (32, 104, 57, 111)), ((281, 102, 281, 113), (282, 104, 307, 111))]
BRECHES = [((x0, y, x0 + 21, y), (x0, y0, x0 + 21, y1)) for y, y0, y1 in ((59, 36, 58), (156, 157, 178)) for x0 in (80, 128, 190, 238)] + [
    ((x, y0, x, y0 + 15), (x0, y0, x1, y0 + 15)) for x, x0, x1 in ((58, 34, 57), (281, 282, 305)) for y0 in (56, 144)]
# Arrivees du dehors : le boulevard, puis le bout de chaque zone
ARRIVEES = [(28, 30), (311, 30), (311, 184), (28, 184), (112, 30), (226, 30), (112, 184), (226, 184),
            (28, 82), (28, 134), (311, 82), (311, 134), (170, 7), (170, 207), (7, 82), (332, 134), (70, 8), (270, 8), (270, 207), (70, 207), (19, 134), (332, 86)]


def construire(C, R, mort, arbre, deco):
    """Construit tout ce qui entoure le quartier. deco : listes d'images partagees avec carte_quarantaine.
    Rend les caches [(x, y)]."""
    TERRE, HERBE, DALLE, ROUTE, TROTTOIR, BETON, BRIQUE, BRIQUE2, VITRE = (deco[k] for k in ("terre", "herbe", "dalle", "route", "trottoir", "beton", "brique", "brique2", "vitre"))
    W, H = C.W, C.H; caches = []

    # ================= sol et enceinte =================
    C.sol[C.sol == 0] = HERBE
    C.sol[:2] = 0; C.sol[-2:] = 0; C.sol[:, :2] = 0; C.sol[:, -2:] = 0
    C.cadre(2, 2, W - 3, H - 3, BETON)

    def herbe(x0, y0, x1, y1, n):
        for _ in range(n):
            x, y, a, b = R.randint(x0, x1), R.randint(y0, y1), R.uniform(2, 5.5), R.uniform(1.6, 3.6)
            for j in range(max(y0, y - 5), min(y1, y + 5) + 1):
                for i in range(max(x0, x - 7), min(x1, x + 7) + 1):
                    if ((i - x) / a) ** 2 + ((j - y) / b) ** 2 < 1 + R.uniform(-.4, .3): C.sol[j, i] = TERRE                # des taches de terre sur l'herbe, pas des champs nus

    herbe(3, 3, W - 4, 55, 60); herbe(3, 160, W - 4, H - 4, 230); herbe(3, 60, 23, 155, 12); herbe(316, 60, W - 4, 155, 12)
    C.tapis(3, 12, W - 4, 21, ROUTE)                              # la seconde chaussee de l'autoroute
    C.tapis(34, 70, 55, 100, DALLE); C.tapis(34, 115, 55, 146, DALLE); C.tapis(4, 70, 21, 146, DALLE)      # cour du port sec
    C.tapis(284, 70, 305, 100, ROUTE); C.tapis(284, 115, 305, 146, ROUTE); C.tapis(318, 82, 335, 134, DALLE)  # parking, station

    # ================= le boulevard et les passages =================
    for x0, y0, x1, y1 in ((22, 24, 317, 35), (22, 179, 317, 190), (22, 24, 33, 190), (306, 24, 317, 190)): C.tapis(x0, y0, x1, y1, TROTTOIR)
    for x0, y0, x1, y1 in ((24, 26, 315, 33), (24, 181, 315, 188), (24, 26, 31, 188), (308, 26, 315, 188)): C.tapis(x0, y0, x1, y1, ROUTE)
    for trou, (x0, y0, x1, y1) in RUES:
        if x1 - x0 < y1 - y0: C.tapis(x0 - 2, y0, x1 + 2, y1, TROTTOIR)
        else: C.tapis(x0, y0 - 2, x1, y1 + 2, TROTTOIR)
        C.tapis(x0, y0, x1, y1, ROUTE); C.trou(*trou); C.tapis(*trou, TROTTOIR)
    for trou, chemin in BRECHES: C.tapis(*chemin, DALLE); C.trou(*trou); C.tapis(*trou, DALLE)

    # lumieres : le boulevard se suit de lampadaire en lampadaire, chaque passage en a deux
    for x in range(44, 300, 32): C.lampe(x, 24.6, "Streetlight_1", 170, (186, 190, 196), 1, .8); C.lampe(x + 16, 189.4, "Streetlight_1", 170, (186, 190, 196), 3, .8)
    for y in range(48, 176, 32): C.lampe(22.6, y, "Streetlight_1", 170, (186, 190, 196), 0, .8); C.lampe(317.4, y + 12, "Streetlight_1", 170, (186, 190, 196), 2, .8)
    for x, y in ((164.6, 45), (175.4, 169), (45, 102.6), (295, 113.4), (90.5, 47), (248.5, 47), (90.5, 168), (248.5, 168), (46, 63.5), (46, 151.5), (293, 63.5), (293, 151.5)):
        C.lampe(x, y, "lights_1_warm", 140, (222, 184, 118), force=.8)
    for x, y in ARRIVEES[8:]: C.lampe(x + .5, y - 2.5, "lights_2_cold", 130, (224, 74, 58), clignote=True)

    def batiment(x0, y0, x1, y1, mur, sol, portes, vitres=()):
        C.piece(x0, y0, x1, y1, mur, sol)
        for x, y, sens, quad in portes: C.porte(x, y, sens, quad)
        for a in vitres: C.ligne(*a, VITRE)

    # ================= NORD : l'autoroute figee et le barrage =================
    voitures = ["Car_1", "Car_2", "Car_3", "Car_4", "Car_5_1", "Car_5_5", "Car_7_6", "Car_9_4", "Car_12_1", "Car_12_5"]
    for x in range(16, 330, 11):                                  # l'embouteillage : deux files, des trous pour passer
        for y in (14.5, 19.3):
            if R.random() < .62:
                if R.random() < .2: M.voiture_brulee(C, x + R.uniform(-1, 1), y, 1 + R.uniform(-.12, .12))
                else: C.pose(R.choice(voitures), x + R.uniform(-1, 1), y + R.uniform(-.4, .4), R.choice((1, 3)) + R.uniform(-.12, .12))
    for i, x in enumerate(range(46, 300, 23)):                    # sur le boulevard, une file a la fois
        if not 150 < x < 190 and not 82 < x < 100 and not 238 < x < 258 and not any(abs(x - a) < 9 for a, b in ARRIVEES if b == 30):
            C.pose(R.choice(voitures), x, 27.6 if i % 2 else 31.6, 1 + R.uniform(-.2, .2))
    M.camion(C, 60, 44, 1.15); M.voiture_brulee(C, 44, 50, .6); M.voiture_brulee(C, 72, 41, 2.3); M.char_epave(C, 104, 46, 1.3)
    # le barrage : une position de repli toute faite, ouverte sur les cotes
    M.rangee(C, M.sacs, 142, 39, 3, 0); M.rangee(C, M.sacs, 154, 39, 3, 0); M.sacs_angle(C, 139.4, 39.4, 0)
    M.rangee(C, M.barbeles, 141, 53, 3, 0); M.mitrailleuse(C, 151, 40.2, 2); M.blinde(C, 134, 46, 0); M.caisse(C, 146, 46); M.caisse(C, 149.4, 46.4, 1); M.herisson(C, 160, 43); M.herisson(C, 161, 49)
    C.lampe(148, 45, "lights_2_cold", 180, (176, 192, 214), force=.9)
    batiment(182, 39, 198, 52, BETON, DALLE, ((182, 45, "v", "Door_metal_1"), (198, 45, "v", "Door_metal_1"), (190, 52, "h", "Door_office_1_1"), (190, 39, "h", "Door_office_1_1")), ((184, 52, 186, 52), (194, 52, 196, 52), (184, 39, 186, 39)))
    C.retourner(182, 45)
    C.meubler(182, 39, 198, 52, ["locker_1", "big_locker_grey_1", "Cabinet_2"], .6); C.pose("table_office_9", 187, 45.5, 1); C.lampe(190, 45.5, "lights_2_warm", 130, (222, 184, 118), force=.75)
    M.blinde_epave(C, 215, 46, .7); M.camion(C, 228, 43, .9); M.voiture_brulee(C, 266, 45, 1.7); M.char(C, 284, 46, 3.2); M.rangee(C, M.sacs, 274, 40, 3, 0); M.caisse(C, 278, 51)
    for x, y in ((190, 45.5), (271, 47)): caches.append((x, y))
    for x in (144, 148, 156): C.pose("9x19mm_box", x, 43.5, 0, "ammo_pickup", ammoID="9x19MM", ammoAmount=17)
    mort(C, 152, 44, "merc", 14, "soin"); mort(C, 232, 48, "bodyg", 12, pose="3_8"); mort(C, 58, 37.5, "truck", 10, pose="4_16")
    for x, y in ((40, 7), (75, 8), (118, 6), (160, 7.5), (210, 6.5), (262, 8), (300, 7), (12, 44), (18, 8), (40, 40), (326, 10), (322, 44), (115, 51), (258, 53)): arbre(x, y)

    # ================= SUD : le parc et le camp d'evacuation =================
    C.tapis(36, 198, 303, 201, DALLE)                             # l'allee du parc, d'un bout a l'autre
    for x in (68, 140, 200, 268): C.tapis(x, 191, x + 3, 197, DALLE)
    for x in range(52, 300, 24):
        if not 188 < x < 212: C.pose("park_bench_1", x, 196.9 if x % 48 else 202.6, 0 if x % 48 else 2)
    for x, y in ((56, 40), (112, 46), (180, 36), (244, 50), (296, 38)): C.lampe(x, 196 if y % 4 else 203, "lights_1_warm", 140, (134, 206, 150), force=.85)
    for _ in range(90):
        x, y = R.uniform(10, 330), R.choice((R.uniform(193, 196), R.uniform(204.5, 210), R.uniform(207, 210)))
        if C.libre(x, y, 14) and not (188 < x < 214 and y > 200): arbre(x, y)
    for x, y in ((12, 170), (16, 196), (44, 165), (52, 174), (282, 168), (300, 172), (322, 164), (328, 200), (60, 170)): arbre(x, y)
    for x, y in ((30, 205), (80, 207), (170, 206), (250, 208), (318, 192)): C.pose("Tree_big_1", x, y, R.uniform(0, 4), "map_decor")
    C.semer(["bush_1_2", "bush_1_3", "bush_1_4"], 6, 192, 332, 211, 90, 8, "map_decor")

    def lits(x0, y0, n, m):
        for j in range(m):
            for i in range(n):
                x, y = x0 + i * 4.2, y0 + j * 6
                if R.random() < .85:
                    C.pose("mattress_single_%d" % R.choice((6, 11)), x, y, R.uniform(-.1, .1), "map_decor")
                    if R.random() < .5: C.pose(R.choice(("Backpack_1", "Backpack_4", "Backpack_5", "Clothes_6", "Clothes_36")), x + 1.6, y + R.uniform(-1, 1), R.uniform(0, 4), "map_decor")
    lits(112, 165, 7, 2); lits(206, 165, 6, 2)
    M.rangee(C, M.sacs, 108, 162, 3, 0); M.rangee(C, M.sacs, 134, 162, 3, 0); M.camion(C, 148, 169, .08); M.caisse(C, 108, 175); M.caisse(C, 111.4, 175.3, 1)
    C.pose("Container_small_1_g", 190, 165, 0); C.pose("Container_small_1_r", 190, 173.5, 0); M.blinde(C, 236, 168, 1.05); M.caisse(C, 230, 175)
    C.feu(126, 173.5); C.feu(219, 173.5); C.lampe(122, 168, "lights_2_cold", 170, (134, 206, 150), force=.85); C.lampe(216, 168, "lights_2_cold", 170, (134, 206, 150), force=.85)
    batiment(56, 162, 72, 175, BRIQUE, 922, ((64, 162, "h", "door_wood_1"), (64, 175, "h", "door_wood_1"), (56, 168, "v", "door_wood_1"), (72, 168, "v", "door_wood_1")), ((58, 162, 60, 162), (68, 175, 70, 175)))
    C.meubler(56, 162, 72, 175, ["shelves_1", "shelves_2", "Cabinet_2"], .6); C.lampe(64, 168.5, "lights_2_warm", 130, (222, 184, 118), force=.75)
    M.voiture_brulee(C, 262, 170, 1.9); C.pose("Car_6_4", 272, 165, 1.1)
    for x, y in ((64, 168.5), (232, 164)): caches.append((x, y))
    mort(C, 130, 168, "ped1", "soin", pose="4_16"); mort(C, 222, 172, "ped4", "soin", pose="2_13"); mort(C, 154, 196, "merc", 14); mort(C, 268, 194, "ped3", 8, pose="3_8")

    # ================= OUEST : le port sec =================
    def conteneur(x, y, rot=0): C.pose("Container_small_1_%s" % R.choice("ggr"), x, y, rot)
    for y in (73, 91, 119, 137):                                  # une seule file de conteneurs : on traverse le port sec de biais
        conteneur(50, y + R.choice((0, 1)))
    for y in (74, 142): conteneur(11, y)
    batiment(4, 96, 20, 120, BRIQUE2, 75, ((20, 103, "v", "Door_metal_1"), (20, 114, "v", "Door_metal_1"), (12, 96, "h", "Door_metal_1"), (12, 120, "h", "Door_metal_1")))
    C.meubler(4, 96, 20, 120, deco["stock"], .65); C.pose("Pallet_8", 12, 103); C.pose("wooden_box_10", 9, 112); C.lampe(12, 108, "lights_2_cold", 160, (176, 192, 214), force=.8)
    for x, y, q in ((37, 87, "Pallet_8"), (38.6, 87.6, "wooden_box_2"), (52, 123.5, "Pallet_7"), (8, 133, "wooden_box_5"), (10, 134, "Pallet_8"), (44, 143, "Barrel_top_1"), (15, 82, "Barrel_top_1")): C.pose(q, x, y)
    M.camion(C, 45, 96, 1); M.voiture_brulee(C, 17, 68, 1.4); M.caisse(C, 46, 123)
    for x, y in ((45, 77), (45, 133), (9, 84), (13, 138)): C.lampe(x, y, "lights_2_warm", 150, (222, 170, 90), force=.8, clignote=x == 9)
    for x, y in ((12, 108), (46, 87)): caches.append((x, y))
    mort(C, 36, 77.5, "truck", 14, "soin", pose="2_13"); mort(C, 15, 126, "ped1", 10)
    for x, y in ((8, 50), (15, 157), (45, 47), (42, 163), (9, 62), (7, 152)): arbre(x, y)

    # ================= EST : le parking et la station-service =================
    for x in (287, 293, 299):
        for y in (75, 85, 95, 121, 131, 141):
            if R.random() < .72: C.pose(R.choice(voitures), x + R.uniform(-.3, .3), y + R.uniform(-.5, .5), R.choice((0, 2)) + R.uniform(-.06, .06))
    batiment(321, 90, 334, 118, BETON, DALLE, ((321, 98, "v", "Door_office_1_1"), (321, 112, "v", "Door_office_1_1"), (327, 90, "h", "Door_metal_1"), (327, 118, "h", "Door_metal_1")),
             ((321, 92, 321, 95), (321, 102, 321, 108), (321, 115, 321, 116)))
    C.meubler(321, 90, 334, 118, ["Fridge_1_top", "Fridge_2_top", "shelves_1", "shelves_2"], .7); C.pose("storeshelf_wood_7", 327, 101); C.pose("storeshelf_wood_7", 327, 108)
    C.lampe(327.5, 97, "lights_2_cold", 150, (176, 192, 214), force=.6); C.lampe(327.5, 111, "lights_2_cold", 150, (176, 192, 214), force=.6, clignote=True)
    for y in (86, 124, 130):
        C.pose("Barrel_top_1", 323, y); C.pose("Barrel_top_1", 327, y); C.lampe(325, y - 1, "lights_1_warm", 120, (222, 140, 70), force=.85)
    M.camion(C, 331, 77, .15); M.voiture_brulee(C, 320, 73, .8); C.pose("Car_8_3", 326, 140, 1.2); M.sacs(C, 286, 107, 1); M.sacs(C, 302, 108.5, 1)
    for x, y in ((290, 80), (290, 126), (302, 91), (302, 137)): C.lampe(x, y, "Streetlight_1", 150, (222, 170, 90), 1, .85)
    for x, y in ((327, 104.5), (296, 90)): caches.append((x, y))
    mort(C, 319, 120.5, "truck", 12, "soin", pose="3_8"); mort(C, 296, 112.8, "bodyg", 14, pose="4_16")
    for x, y in ((324, 55), (330, 158), (288, 164), (322, 65), (333, 172), (292, 45)): arbre(x, y)

    # ================= abandon =================
    sale, sacs = deco["sale"], deco["sacs"]
    for zone, n in (((40, 26, 300, 34), 60), ((40, 181, 300, 188), 50), ((24, 40, 31, 175), 30), ((308, 40, 315, 175), 30), ((10, 12, 330, 22), 70),
                    ((110, 162, 240, 178), 60), ((36, 70, 55, 146), 25), ((284, 70, 305, 146), 25)): C.semer(sale, *zone, n, 0)
    for zone, n in (((40, 38, 300, 54), 45), ((100, 160, 245, 178), 30), ((4, 40, 21, 90), 10), ((318, 40, 334, 70), 10), ((318, 140, 334, 176), 10)): C.semer(sacs, *zone, n, 6, "map_decor")

    for i, (x, y) in enumerate(ARRIVEES): C.brut("position_marker", x=x * 16, y=y * 16, virtualHeight=100)
    return caches
