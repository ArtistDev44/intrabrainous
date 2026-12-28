"""Plan 0 : la surface, 224 x 126 tuiles (5,4 fois la premiere version). Le bunker est au centre ; le trajet en fait le tour par
l'exterieur : ville, pont du canal, parc, quartier nord-est, gare de fret, route sud, camp militaire, porte blindee.
Decalage avec les niveaux du bunker : surface = niveau + (OX, OY). Le conduit de fuite du niveau 3 sort donc sur le quai du canal
et la breche du niveau 2 est au bout du tunnel ferroviaire effondre."""
from plans import *
from exterieur import *

SIZE, OX, OY = (224, 126), 78, 39
SECT = [("depart", (0, 81, 80, 45)), ("ville", (10, 15, 80, 45)), ("parc", (88, 0, 80, 45)), ("gare", (144, 40, 80, 45)), ("route-sud", (84, 81, 80, 45)), ("camp-bunker", (86, 48, 80, 45))]
ROUTE = [(13, 114), (13, 95.5), (20, 95.5), (20, 41), (47, 41), (47, 24), (97, 24), (104, 15), (116, 12), (126, 19), (138, 25), (152, 19), (164, 23), (189.5, 23), (189.5, 64), (201, 64), (201, 70),
         (188.6, 70), (188.6, 110.2), (106, 110.2), (106, 80), (114, 80), (114, 67.5), (134.5, 67.5), (138, 67.1)]
GREEN = {"herbe", "foret"}


def dist(x, y, pts):
    best = 1e9
    for (a, b), (c, d) in zip(pts, pts[1:]):
        L = (c - a) ** 2 + (d - b) ** 2; t = max(0, min(1, ((x - a) * (c - a) + (y - b) * (d - b)) / L)); best = min(best, math.hypot(x - a - t * (c - a), y - b - t * (d - b)))
    return best


def surface(sect=None):
    p = Plan("surface", "#8f979b", .6, SIZE, 1 if sect else 2.7); over = sect is None
    if sect: p.win = dict(SECT)[sect]
    A, S, rr = "asphalte", "trottoir", random.Random(12)

    def path(pts, w, t):
        for y in range(SIZE[1]):
            for x in range(SIZE[0]):
                if p.fl[y][x] in GREEN and dist(x + .5, y + .5, pts) < w / 2 + rr.uniform(-.25, .25): p.fl[y][x] = t

    def ellipse(cx, cy, rx, ry, t):
        for y in range(SIZE[1]):
            for x in range(SIZE[0]):
                if ((x + .5 - cx) / rx) ** 2 + ((y + .5 - cy) / ry) ** 2 < 1: p.fl[y][x] = t

    def building(x0, y0, x1, y1, t, *gaps):
        p.solid(x0, y0, x1, y1); p.room(x0 + 1, y0 + 1, x1 - 1, y1 - 1, t)
        for g in gaps: p.room(*g, t)

    # ---------------------------------------------------------------- sols
    p.room(0, 0, 224, 126, "herbe")
    # ville ouest
    p.room(0, 0, 68, 126, S); p.room(0, 58, 68, 66, A); p.room(30, 0, 37, 126, A); p.room(37, 20, 68, 28, A); p.room(62, 0, 68, 126, "quai")
    p.room(37, 20, 68, 28, A); p.room(1, 17, 28, 31, "terre"); p.room(1, 69, 28, 88, "herbe"); p.room(1, 104, 28, 126, A); p.room(40, 1, 61, 18, A); p.room(40, 69, 61, 92, "dalles")
    # canal, pont nord intact, pont central effondre
    p.room(68, 0, 80, 126, "eau"); p.room(80, 0, 84, 126, "quai"); p.room(66, 19, 86, 29, S); p.room(66, 20, 97, 28, A)
    p.room(66, 57, 71, 67, S); p.room(66, 58, 71, 66, A); p.room(77, 57, 88, 67, S); p.room(77, 58, 88, 66, A)
    # parc
    p.room(84, 0, 168, 5, "foret"); p.room(84, 34, 100, 47, "foret"); p.room(150, 38, 168, 48, "foret"); p.room(162, 48, 172, 105, "foret"); p.room(84, 94, 98, 105, "foret")
    ellipse(112, 29.5, 10.5, 6.5, "terre"); ellipse(112, 29.5, 9.5, 5.6, "eau")
    path(ROUTE[6:13], 5, "terre"); path([(122, 0), (125, 19)], 5, "terre"); path([(140.5, 15), (140.5, 25)], 3, "terre"); path([(143, 24), (148, 33)], 3, "terre"); ellipse(150, 33, 7, 4.6, "terre")
    # quartier nord-est
    p.room(166, 17, 224, 29, S); p.room(166, 19, 224, 27, A); p.room(184, 27, 195, 56, S); p.room(186, 27, 193, 56, A); p.room(166, 29, 184, 44, A); p.room(196, 29, 224, 31, S)
    # gare de fret, route sud
    p.room(172, 54, 224, 104, "gravier"); p.room(172, 58, 224, 62, "ballast"); p.room(172, 76, 224, 81, "ballast"); p.room(186, 84, 192, 106, A)
    p.room(84, 105, 224, 115, S); p.room(84, 106, 224, 113, A); p.room(148, 113, 159, 126, S); p.room(150, 113, 157, 126, A); p.room(99, 92, 113, 106, "terre")
    # masses baties non accessibles
    for q in ((0, 0, 27, 16), (49, 0, 61, 7), (0, 69, 1, 126), (41, 114, 60, 126), (170, 0, 186, 13), (196, 49, 224, 53), (126, 117, 144, 126), (0, 31, 3, 56)): p.solid(*q)
    p.room(84, 75, 86, 83, "quai")
    # batiments traverses ou fouillables
    building(3, 88, 27, 104, "parquet", (11, 103, 15, 104), (18, 88, 22, 89))                                          # A superette
    building(3, 31, 28, 56, "dalles", (18, 55, 22, 56), (27, 39, 28, 43), (7, 55, 10, 56)); p.solid(4, 45, 27, 46); p.room(18, 45, 22, 46, "dalles"); p.solid(13, 32, 14, 45); p.room(13, 37, 14, 40, "dalles")
    building(40, 31, 61, 56, "parquet", (40, 39, 41, 43), (45, 31, 49, 32)); p.solid(52, 32, 53, 55); p.room(52, 47, 53, 50, "parquet"); p.solid(41, 45, 52, 46); p.room(44, 45, 47, 46, "parquet")
    building(41, 93, 61, 112, "carrelage_vert", (41, 100, 42, 103), (49, 93, 52, 94)); p.solid(42, 104, 60, 105); p.room(52, 104, 55, 105, "carrelage_vert")   # dispensaire
    building(133, 5, 149, 16, "lattes", (139, 15, 142, 16))                                                              # cabane du parc
    building(168, 44, 184, 54, "carrelage", (174, 44, 178, 45))                                                          # boutique de la station
    building(198, 31, 222, 48, "carrelage_vert", (198, 37, 199, 41)); p.solid(210, 32, 211, 47); p.room(210, 41, 211, 44, "carrelage_vert")    # pharmacie
    building(200, 2, 219, 16, "parquet", (207, 15, 210, 16)); p.solid(211, 3, 212, 15); p.room(211, 8, 212, 11, "parquet")   # maison
    building(198, 84, 222, 104, "beton", (198, 91, 199, 95))                                                             # entrepot
    building(138, 94, 164, 105, "beton", (148, 104, 152, 105))                                                           # garage
    building(103, 116, 124, 126, "lattes", (111, 116, 114, 117))                                                         # ferme
    # camp militaire et bunker (coordonnees du bunker = celles des niveaux)
    p.solid(88, 48, 162, 93); p.room(89, 49, 161, 92, "cour"); p.room(102, 92, 110, 93, "terre"); p.room(102, 86, 110, 92, "terre")
    B = lambda f, x0, y0, x1, y1, *t: f(x0 + OX, y0 + OY, x1 + OX, y1 + OY, *t)
    B(p.solid, 47, 20, 69, 38); B(p.room, 49, 22, 67, 36, "beton"); B(p.solid, 54, 22, 55, 36); B(p.solid, 49, 25, 54, 26); B(p.solid, 49, 32, 54, 33)
    for q in ((47, 27, 49, 31), (54, 27, 55, 31), (54, 22, 55, 25), (54, 33, 55, 36), (47, 23, 49, 25), (47, 33, 49, 35)): B(p.room, *q, "beton")
    # tunnel ferroviaire effondre : mene a la breche du niveau 2
    p.solid(164, 72, 177, 85); p.room(168, 76, 177, 81, "ballast")

    # lisieres d'herbe
    for y in range(SIZE[1]):
        for x in range(SIZE[0]):
            t = p.fl[y][x]
            if t is None or t in GREEN or t == "eau": continue
            for dx, dy, a in ((0, -1, 0), (1, 0, 90), (0, 1, 180), (-1, 0, 270)):
                i, j = x + dx, y + dy
                if 0 <= i < SIZE[0] and 0 <= j < SIZE[1] and p.fl[j][i] in GREEN:
                    v = rr.randrange(6); p.put(f"touffe{v}", lambda v=v: s_tuft(v), x + .5 + dx * .31, y + .5 + dy * .31, a, "lisieres", False)

    # ---------------------------------------------------------------- marquages au sol
    for x in range(2, 66, 4):
        if not 27 < x < 40: p.put("tiret", s_dash, x, 62, 0, "tapis", False)
        if x > 40: p.put("tiret", s_dash, x, 24, 0, "tapis", False)
    for y in range(2, 125, 4):
        if not (54 < y < 70 or 17 < y < 31): p.put("tiret", s_dash, 33.5, y, 90, "tapis", False)
    for x in range(87, 223, 4): p.put("tiret", s_dash, x, 109.5, 0, "tapis", False)
    for x in range(169, 223, 4): p.put("tiret", s_dash, x, 23, 0, "tapis", False)
    for y in range(31, 53, 4): p.put("tiret", s_dash, 189.5, y, 90, "tapis", False)
    p.put("passage", lambda: s_cross(7, 40), 20, 62, 90, "tapis", False); p.put("passage", lambda: s_cross(7, 40), 33.5, 41, 0, "tapis", False)
    p.put("places", lambda: s_bay(6), 13, 121.6, 0, "tapis", False); p.put("places", lambda: s_bay(6), 50.4, 14, 0, "tapis", False)
    for x in range(178, 226, 4): p.put("rail", s_rail, x, 60, 0, "tapis", False); p.put("rail", s_rail, x, 78.5, 0, "tapis", False)
    for x in (170, 174): p.put("rail", s_rail, x, 78.5, 0, "tapis", False)

    # ---------------------------------------------------------------- hordes
    HORDES = [((0, 58, 68, 66), [(0, 62), (29, 62)]), ((30, 0, 37, 58), [(33.5, 0), (33.5, 38)]), ((30, 66, 37, 126), [(33.5, 126), (33.5, 67)]), ((166, 19, 224, 27), [(224, 23), (193, 23)]),
              ((177, 76, 224, 81), [(224, 78.5), (170, 78.5)]), ((150, 113, 157, 126), [(153.5, 126), (153.5, 112)]), ((193, 106, 224, 113), [(224, 109.5), (192, 109.5)])]
    for (x0, y0, x1, y1), pts in HORDES:
        p.add("couloirs", f'<rect x="{x0 * T}" y="{y0 * T}" width="{(x1 - x0) * T}" height="{(y1 - y0) * T}" fill="#ff2f22" opacity=".12"/>'); p.horde(pts)
    p.add("couloirs", f'<path d="M{122 * T} 0L{125 * T} {18 * T}" stroke="#ff2f22" stroke-width="{5 * T}" opacity=".12"/>'); p.horde([(122, 0), (124.6, 16)])
    p.route(ROUTE)

    # ---------------------------------------------------------------- zones de tir
    for q in ((8.5, 54.5, 90, 34, 13), (47, 32.8, -90, 30, 12), (81.5, 21.6, 180, 11, 17), (123.8, 64.2, 180, 13, 31), (100, 89.4, 80, 20, 21), (112, 89.4, 100, 20, 21), (127, 73, 180, 24, 13), (193, 83.4, -22, 15, 13), (150.4, 28.4, -96, 26, 10)): p.cone(*q)

    # ---------------------------------------------------------------- arbres : masquent la vue, arretent les balles
    trees = []
    def tree(x, y, k=None):
        v = rr.randrange(4); d = k or ("mort" if rr.random() < .16 else "arbre"); trees.append((x, y))
        p.put(f"{d}{v % (3 if d == 'mort' else 4)}", (lambda v=v: s_deadtree(v % 3)) if d == "mort" else (lambda v=v: s_tree(v)), x, y, rr.randrange(4) * 90, "arbres")
    busy = [(192, 33, 199, 46), (94, 92, 103, 97), (131, 3, 151, 18), (142, 27, 158, 39), (99, 21, 125, 38), (186, 0, 224, 17)]
    def wood(x0, y0, x1, y1, n, gap, free=4.2):
        k = got = 0
        while got < n and k < n * 60:
            k += 1; x, y = rr.uniform(x0, x1), rr.uniform(y0, y1); c = [p.fl[min(125, max(0, int(y + b)))][min(223, max(0, int(x + a)))] for a in (-1.3, 0, 1.3) for b in (-1.3, 0, 1.3)]
            if any(t not in GREEN for t in c) or any(a < x < c_ and b < y < d for a, b, c_, d in busy) or dist(x, y, ROUTE) < free or any(math.hypot(x - a, y - b) < gap for a, b in trees): continue
            tree(x, y); got += 1
    wood(84, 0, 168, 5, 30, 2.6); wood(85, 5, 167, 47, 78, 3.5); wood(85, 34, 100, 47, 14, 2.6); wood(150, 38, 168, 48, 14, 2.6); wood(162, 48, 172, 105, 34, 2.7); wood(84, 94, 98, 105, 12, 2.7)
    wood(84, 115, 224, 126, 26, 3.6); wood(2, 70, 27, 87, 9, 4.6, 3.4); wood(168, 29, 224, 54, 6, 4)
    for i in range(34):
        for _ in range(40):
            x, y = rr.uniform(85, 167), rr.uniform(4, 46)
            if p.fl[int(y)][int(x)] in GREEN and dist(x, y, ROUTE) > 3.4 and all(math.hypot(x - a, y - b) > 2.2 for a, b in trees) and not any(a < x < c and b < y < d for a, b, c, d in busy[2:4]): p.put(f"buisson{i % 2}", lambda i=i: s_bush(i % 2), x, y); break

    # ---------------------------------------------------------------- vehicules, barricades, gravats
    CAR = [0x7E5248, 0x4F6A7C, 0x7A7550, 0x6B6F5A, 0x6E4A4A, 0x59636B, 0x7A6A4C, 0x5C5A72]
    for i, (x, y, a) in enumerate(((5.5, 121.6, 90), (22.4, 121.8, 92), (22.5, 108.4, 14), (9, 60.4, 20), (26.2, 63.6, -8), (45, 61, 172), (57, 64, 12), (32, 12, 84), (35.2, 49, 97), (32.2, 78.6, 80), (35, 95.6, 95), (32, 112, 74), (42.8, 14, 90), (53, 14.2, 90),
                                   (59.6, 13.6, 88), (54.5, 21.4, 3), (72, 26.2, -6), (91, 21.5, 3), (17, 22.6, 30), (175, 21, 4), (203, 25.2, -8), (214, 21, 184), (187.4, 41, 92), (191.7, 32.4, 88), (172, 38.6, 90), (199.6, 111, 6), (174, 107.8, 176), (141, 112.4, -6), (128, 107.6, 12), (92, 108.4, -4), (152.2, 120.6, 86), (156, 100, 0))):
        p.put(f"auto{i % 8}", lambda i=i: s_car(CAR[i % 8], i % 8), x, y, a)
    p.put("bus", s_bus, 34.6, 71.6, 72); p.put("bus", s_bus, 161, 107.4, 3); p.put("bus", s_bus, 14.6, 28, -8)
    p.put("camion", s_truck, 95, 73, 90); p.put("camion", s_truck, 95, 83, 92); p.put("camion", s_truck, 119, 86.6, 4)
    J = lambda *L: [p.put("bloc", s_jersey, x, y, a) for x, y, a in L]
    J((14.2, 59.4, 90), (14.4, 64.4, 86), (38.4, 58.8, 80), (38.6, 65, 96), (31.4, 34, 4), (36, 34.6, -6), (31.6, 69.2, 2), (69.8, 21.6, 88), (76.6, 26.2, 92), (87, 59.4, 90), (87, 62, 90), (87, 64.6, 90), (69.4, 60, 86), (69.6, 64, 94),
      (103, 96.4, 0), (110.4, 99.2, 0), (102.4, 102, 0), (187.6, 55.4, 4), (192.6, 53.6, 0), (186, 106.6, 80), (145, 107.4, 90), (148, 113.8, 2), (206.4, 20.4, 92), (116, 107.6, 84))
    SB_ = lambda n, *L: [p.put(f"sacs{n}", lambda: s_sandbags(n), x, y, a) for x, y, a in L]
    SB_(4, (17.2, 67.4, 0), (24.4, 57, 0), (41.4, 26.4, 90), (81.4, 21.2, 90), (103.4, 88.6, 0), (108.8, 86, 0), (111, 77, 90), (121.6, 71.4, 90), (120.4, 77.2, 0), (150.4, 28, 0), (193.6, 83.6, 90), (186, 74.4, 0), (92, 111, 90), (117, 64.2, 90), (110, 104.6, 0))
    SB_(5, (122.4, 63.6, 90))
    for i, (x, y) in enumerate(((3, 66.8), (28.4, 57), (28.6, 89), (40.2, 67.6), (60, 57), (62.4, 30), (71.4, 58), (71.6, 65.6), (76.8, 59.6), (77, 65), (46, 8.4), (3.4, 105.6), (26, 118), (39, 113), (164, 28), (178.6, 75.2), (178.8, 82), (175, 81.6), (175.4, 75.8), (196.4, 50), (222, 83), (126, 115.8), (145.4, 116), (88.4, 57))): p.put(f"gravats{i % 4}", lambda i=i: s_rubble(i % 4, 18), x, y)
    MG = lambda *L: [p.put("mg", s_mg, x, y, a) for x, y, a in L]
    MG((8.5, 54.2, 90), (82.6, 21.8, 180), (123.8, 64.2, 180), (191.8, 84, -24), (150.6, 29.6, -96)); SB_(3, (8.5, 55.6, 0))

    # canal
    p.add("tapis", "")
    for y in list(range(3, 19, 6)) + list(range(32, 56, 6)) + list(range(70, 126, 6)):
        (p.put("parapet", lambda: s_parapet(96), 67.7, y, 90) if y != 94 else p.put("parapet-c", lambda: s_parapet(40), 67.7, 92.25, 90)); (p.put("parapet", lambda: s_parapet(96), 80.3, y, 90) if y not in (76, 82) else None)
    for y in (19.3, 28.7): p.put("garde", lambda: s_parapet(208), 74, y)
    p.put("peniche", s_barge, 73.6, 98, 90); p.put("planche", s_plank, 69.7, 95.4, 0, "objets", False)
    p.put("trappe", s_hatch, EXIT[0] + OX, EXIT[1] + OY)

    # place du marche : etals = couverts
    for i, (x, y, a) in enumerate(((45, 73, 0), (53.6, 73, 0), (45, 79.4, 0), (56.6, 80, 90), (45, 86, 0), (53, 87, 0))): p.put(f"etal{i % 3}", lambda i=i: s_stall((0xA2483A, 0x3F6E72, 0xA5803A)[i % 3]), x, y, a)
    # jardin et terrain vague
    p.put("banc", s_parkbench, 16.4, 78, 90); p.put("banc", s_parkbench, 23.6, 74, 90); p.put("haie7", lambda: s_hedge(7), 5, 69.7); p.put("haie7", lambda: s_hedge(7), 12, 69.7); p.put("banc", s_parkbench, 118, 20.6, 0); p.put("banc", s_parkbench, 100, 30, 90)
    p.put("baril-feu", s_firebarrel, 7, 24.6); p.put("caisse", s_crate, 9, 23.4); p.put("caisse-v", lambda: s_crate(GRN), 5.2, 21)

    # superette A
    p.put("rayon1", lambda: s_rack(98, 30, FOOD, 1), 8, 97.6); p.put("rayon1", lambda: s_rack(98, 30, FOOD, 1), 19.6, 100.6); p.put("rayon2", lambda: s_rack(76, 30, CART, 2), 7, 92); p.put("comptoir", lambda: s_counter(74, 20), 13.4, 90.8); p.put("caisse-v", lambda: s_crate(GRN), 24.6, 90.4); p.put("caisse-v", lambda: s_crate(GRN), 24.6, 92)
    # poste B
    for x, y in ((5.3, 33.4), (6.8, 33.4), (5.3, 34.9)): p.put("caisse-v", lambda: s_crate(GRN), x, y)
    p.put("ratelier", lambda: s_weapons(64), 10, 33); p.put("table", lambda: s_counter(68, 34, 0x7A4E33), 8.4, 41); p.put("comptoir-b", lambda: s_counter(96, 22, 0x7A4E33), 20.4, 35.4); p.put("tabouret", s_stool, 20, 33.6, 8); p.put("rayon3", lambda: s_rack(70, 28, CART, 5), 24, 53.6); p.put("rayon3", lambda: s_rack(70, 28, CART, 5), 24, 47.4); p.put("table", lambda: s_counter(68, 34, 0x7A4E33), 9, 49)
    # immeuble C
    p.put("tapis-c", lambda: Spr(96, 72, 0x5A3A2C).rect(3, 3, 90, 66, 0x7B4B38).rect(8, 8, 80, 56, 0x84553E), 56.4, 38, 0, "tapis", False); p.put("table", lambda: s_counter(68, 34, 0x7A4E33), 56.4, 38); p.put("tabouret", s_stool, 56, 35.8, 5); p.put("tabouret", s_stool, 57, 40.4, 9)
    p.put("lit1", lambda: s_bed(0x7D6A8A), 43.4, 53, 0); p.put("lit0", lambda: s_bed(0x6C8A74), 43.4, 49, 0); p.put("rayon-c", lambda: s_rack(84, 28, CART, 9), 56, 53.6); p.put("comptoir-c", lambda: s_counter(80, 20, 0x8FA39A), 49, 53.9); p.put("armoire", s_cabinet, 58, 32.7); p.put("etabli", s_bench, 49.4, 38.4, 90)
    # dispensaire
    for y in (96, 99): p.put("lit-m", s_medbed, 58, y)
    p.put("armoire", s_cabinet, 45, 94.7); p.put("armoire", s_cabinet, 56, 94.7); p.put("comptoir-m", lambda: s_counter(70, 20, 0x8FA39A), 47, 102.8); p.put("rayon-m", lambda: s_rack(94, 28, MED, 3), 46, 110); p.put("rayon-m2", lambda: s_rack(94, 28, MED, 4), 56, 110); p.put("caisse-v", lambda: s_crate(GRN), 43, 106)
    # parc : cabane, bivouac
    p.put("lit2", lambda: s_bed(0x8A6A4C), 136.6, 7.2); p.put("etabli", s_bench, 144, 7); p.put("rayon-p", lambda: s_rack(70, 28, FOOD, 7), 144.4, 13.6); p.put("table", lambda: s_counter(68, 34, 0x7A4E33), 140, 10); p.put("caisse-v", lambda: s_crate(GRN), 135.9, 13.9)
    p.put("tente", s_tent, 146, 31, 0); p.put("tente", s_tent, 154, 31.4, 0); p.put("baril-feu", s_firebarrel, 150, 33.6); p.put("caisse-v", lambda: s_crate(GRN), 155.6, 35.2); p.put("caisse", s_crate, 144.4, 34.6)
    # station-service et boutique
    for x in (173, 179):
        for y in (33, 38.4): p.put("pompe", s_pump, x, y)
    p.put("rayon1", lambda: s_rack(98, 30, FOOD, 1), 173, 48.4); p.put("rayon2", lambda: s_rack(76, 30, CART, 2), 180, 52); p.put("comptoir", lambda: s_counter(74, 20), 180.6, 46.6); p.put("caisse-v", lambda: s_crate(GRN), 169.8, 52.2)
    for x in (181.4, 182.8): p.put("fut", s_barrel, x, 30.6)
    # pharmacie, maison
    p.put("rayon-m", lambda: s_rack(94, 28, MED, 3), 203, 33.4); p.put("rayon-m2", lambda: s_rack(94, 28, MED, 4), 203, 45.4); p.put("comptoir2", lambda: s_counter(80, 20, 0x8FA39A), 206, 39, 90); p.put("rayon-m", lambda: s_rack(94, 28, MED, 3), 216, 33.4); p.put("armoire", s_cabinet, 214, 46.4); p.put("armoire", s_cabinet, 218, 46.4); p.put("caisse-v", lambda: s_crate(GRN), 220, 40)
    p.put("lit3", lambda: s_bed(0x5F7D94), 215, 5.2); p.put("table", lambda: s_counter(68, 34, 0x7A4E33), 205, 8.4); p.put("rayon-h", lambda: s_rack(70, 28, FOOD, 8), 215.4, 13.6); p.put("comptoir-c", lambda: s_counter(80, 20, 0x8FA39A), 204.4, 3.9); p.put("caisse-v", lambda: s_crate(GRN), 201.9, 13.8)
    for x in (190, 197): p.put("haie7", lambda: s_hedge(7), x, 15.6)
    # gare de fret
    p.put("wagon0", lambda: s_wagon(0x7A4B38, 0), 179.6, 60); p.put("wagon1", lambda: s_wagon(0x56666A, 1), 199.6, 60); p.put("wagon2", lambda: s_wagon(0x6D6A48, 2), 214, 60.4, 3); p.put("wagon1", lambda: s_wagon(0x56666A, 1), 211, 82.4, -7)
    CT = [0x9A4B38, 0x3F6680, 0x5E7350, 0x9A7A3C, 0x6A5A6E]
    for i, (x, y, a) in enumerate(((177.6, 67, 0), (184, 67, 0), (190.4, 67, 0), (196.6, 67, 0), (206.6, 67, 0), (213, 67, 0), (219.4, 67, 0), (181.6, 73, 0), (196, 73, 0), (202.4, 73, 0), (208.8, 73, 0), (215.2, 73, 0), (221.4, 72, 90), (180, 90, 0), (180, 93.4, 0), (175.4, 99, 90), (182.4, 100, 90), (156.6, 84, 90), (156.6, 77, 90))):
        p.put(f"conteneur{i % 5}", lambda i=i: s_container(CT[i % 5], i % 5), x, y, a)
    p.put("rayon-d", lambda: s_rack(84, 28, CART, 9), 204, 86.6); p.put("rayon-d", lambda: s_rack(84, 28, CART, 9), 211, 86.6); p.put("rayon-e", lambda: s_rack(120, 30, CART, 14), 211, 94); p.put("rayon-e", lambda: s_rack(120, 30, CART, 14), 211, 98); p.put("etabli", s_bench, 203, 101.6)
    for x, y in ((219.6, 100.8), (218, 100.8), (219.6, 99.2)): p.put("caisse-v", lambda: s_crate(GRN), x, y)
    p.put("mirador", s_tower, 195.6, 88.4)
    # garage, ferme
    for x, y in ((160.6, 96.4), (162, 96.4), (160.6, 98), (162, 98)): p.put("fut", s_barrel, x, y)
    p.put("auto6", lambda: s_car(0x59636B, 6), 145, 99.6); p.put("etabli", s_bench, 142, 96); p.put("rayon-g", lambda: s_rack(100, 28, CART, 16), 151.6, 96.2); p.put("caisse", s_crate, 140, 102.8)
    for y in (119.4, 122.4): p.put("bac", lambda: s_plants(104), 108, y)
    p.put("rayon-v1", lambda: s_rack(100, 30, FOOD, 33), 119, 121.4); p.put("caisse-v", lambda: s_crate(GRN), 122, 118); p.put("table", lambda: s_counter(68, 34, 0x7A4E33), 114, 123.8)

    # camp militaire
    for x, y in ((94.6, 53.4), (101.2, 53.4), (94.6, 58.6), (101.2, 58.6)): p.put("tente-m" if x < 98 and y < 55 else "tente", (lambda: s_tent(True)) if x < 98 and y < 55 else s_tent, x, y)
    p.put("mat", s_mast, 112.6, 54.4); p.put("console-r", lambda: s_console(74), 112.6, 58.2); p.put("mirador", s_tower, 99.6, 89.6); p.put("mirador", s_tower, 112.4, 89.6)
    for x, y in ((90.4, 66.6), (91.9, 66.6), (90.4, 68.1)): p.put("caisse-v", lambda: s_crate(GRN), x, y)
    for x, y in ((158.8, 90), (157.3, 90), (158.8, 88.6)): p.put("fut", s_barrel, x, y)
    p.put("caisse", s_crate, 104, 72); p.put("caisse", s_crate, 105.6, 72.4); p.put("caisse", s_crate, 104.4, 73.6); p.put("trappe", s_hatch, HATCH[0] + OX, HATCH[1] + OY)
    for x in range(91, 162, 6):
        for y in (48.5, 92.5):
            if not (y > 90 and 98 < x < 114): p.put("barbele9", lambda: s_barbed(11), x + (1 if x > 150 else 0), y, 0, "portes", False)
    for y in range(52, 92, 6): p.put("barbele9", lambda: s_barbed(11), 88.5, y, 90, "portes", False); p.put("barbele9", lambda: s_barbed(11), 161.5, y, 90, "portes", False)
    p.put("portail", s_gate, 98.6, 93.6, 0, "portes", False)
    for x in list(range(175, 186, 6)) + list(range(197, 224, 6)): p.put("barbele9", lambda: s_barbed(11), x, 54.2, 0, "portes", False)
    # interieur du bunker
    X = lambda x: x + OX; Y = lambda y: y + OY
    p.put("escA-b", lambda: s_stairs(96, 48, True), X(SA[0]), Y(SA[1])); p.put("caisse-v", lambda: s_crate(GRN), X(56.2), Y(34.8)); p.put("caisse-v", lambda: s_crate(GRN), X(57.7), Y(34.8)); p.put("ratelier", lambda: s_weapons(64), X(61.6), Y(22.8))
    for y in (24, 34): p.put("mg", s_mg, X(50.3), Y(y), 180); p.put("meurtriere", s_slit, X(48), Y(y), 90, "portes", False)
    p.door("blindee", s_blast, X(48), Y(29), True, w=4); p.door("porte4", lambda: s_door(64), X(54.5), Y(29), True, False); p.door("porte3", s_door, X(54.5), Y(23.5), True, False); p.door("porte3", s_door, X(54.5), Y(34.5), True, False)
    p.block[Y(23):Y(25), X(47):X(49)] = True; p.block[Y(33):Y(35), X(47):X(49)] = True

    # ---------------------------------------------------------------- personnages
    p.put("joueur", s_player, 13, 115.4, -90, "personnages")
    for q in ((26, .5, 13, 57.6, 66.4, 0), (4, 15, 27, 59, 65.4, 0, 2.2), (17, 30.4, 36.6, .4, 11, 90), (5, 30.6, 36.6, 14, 33, 92, 2.4), (18, 30.4, 36.6, 111, 125.6, -90), (6, 30.6, 36.6, 82, 108, -90, 2.6), (15, 119.6, 125, .4, 8, 80), (4, 121.6, 126, 9, 15, 80, 1.8),
              (30, 207, 223.6, 19, 27, 180), (6, 194, 206, 19.6, 26.4, 180, 2.4), (24, 205, 223.6, 76.2, 81, 180), (7, 179, 203, 76.4, 80.8, 180, 2.4), (14, 150.4, 156.6, 116.6, 125.6, -90), (20, 210, 223.6, 106.2, 113, 180), (4, 195, 208, 106.6, 112.6, 180, 2.6),
              (3, 42, 60, 74.6, 84, 200, 4), (2, 86, 96, 21, 27, 180, 3), (3, 128, 150, 22, 29, 200, 5), (3, 200, 220, 62.6, 64.8, 190, 4), (2, 193.6, 200, 69.6, 71, 180, 3), (3, 120, 148, 106.6, 112.4, 20, 6), (2, 173, 183, 35, 43, 60, 4), (2, 170, 186, 84.6, 88, 0, 5)): p.zombies(*q)

    # ---------------------------------------------------------------- lumieres
    p.lamp(13, 115, 13, "#5b9dff", 1, .75, None)
    p.lamp(122.4, 67.5, 17, "#ffc848", 1, .85, None); p.lamp(X(51.4), Y(29), 5, WARM, 1, .6); p.lamp(X(63), Y(25), 9, WARM, 1, .6); p.lamp(X(63), Y(33), 8, WARM, .9, .55); p.lamp(X(51.5), Y(23.4), 4, WARM, .9, .5); p.lamp(X(51.5), Y(34.6), 4, WARM, .9, .5)
    for x, y, r in ((2, 62, 18), (33.5, 1, 15), (33.5, 125, 15), (122, 1, 13), (223, 23, 21), (223, 78.5, 21), (223, 109.5, 18), (153.5, 125, 13), (171, 78.5, 9)): p.lamp(x, y, r, "#ff3a28", 1, .95, None)
    def post(x, y, a, r=13, k=.95, col=COLD): p.lamp(x + math.cos(math.radians(a)), y + math.sin(math.radians(a)), r, col, k, .38, None); p.put("lampadaire", s_lamppost, x, y, a, "luminaires", False)
    for q in ((17, 56.8, 90), (48, 67.2, -90), (29.2, 44, 0), (38, 34, 180), (38, 84, 180, 12, .8), (29, 76, 0, 11, .7), (44, 29, -90), (58, 19.2, 90), (62.6, 40, 0, 11, .6), (63, 74, 0, 11, .7), (63, 104, 0, 11, .6), (85, 29.6, -90), (82.4, 46, 180, 9, .6), (82.4, 88, 180, 10, .7),
              (5, 105, 60, 9, .5), (178, 17.8, 90), (196, 28.4, -90), (184.8, 48, 0, 12, .85), (166, 28.4, -90, 11, .8), (94, 104.8, 90), (120, 104.8, 90, 13, .85), (136, 113.8, -90, 12, .75), (170, 104.8, 90), (193, 104.4, 90, 11, .8)): post(*q)
    WL = [(8, 95, 9), (19, 92.6, 9), (21, 100, 8), (9, 38, 9), (20.6, 38, 9), (10, 50, 8), (22, 50, 9), (46, 37, 9), (56.6, 36, 9), (56.6, 50, 9), (46, 50, 8), (140, 10.6, 9), (206, 9, 9), (215, 9, 7), (205, 92, 11), (214, 91, 9), (209, 100.6, 9), (144, 98, 9), (156, 99, 10), (109, 121, 9), (118, 121, 8), (171, 51, 6), (178, 49, 9)]
    for x, y, r in WL: p.lamp(x, y, r, WARM, .95, .58)
    for x, y, r in ((47, 98.6, 9), (56, 97.6, 9), (50, 107.6, 9), (204, 39, 11), (216, 40, 9)): p.lamp(x, y, r, "#d6ffe9", .95, .45)
    for x, y, r in ((50, 76.4, 10), (50, 83.6, 9)): p.lamp(x, y, r, COLD, .7, .35, None)
    for x, y in ((7, 24.6), (150, 33.6)): p.lamp(x, y, 12, "#ff9a3c", 1, .85, None)
    for i, (x, y, r) in enumerate(((57, 64, 11), (72, 26.2, 10), (203, 25.2, 9), (161, 107.4, 13), (211, 82.4, 11), (175.4, 99, 9))): p.lamp(x, y, r, "#ff8a30", 1, .9, None); p.put(f"feu{i % 3}", lambda i=i: s_fire(i % 3), x + (.8 if i % 2 else -1.2), y, 0, "feux", False)
    for x, y, r, k in ((98, 66, 13, .85), (106, 86, 12, .95), (106, 99, 12, .8), (112, 57, 10, .8), (136, 54, 12, .6), (136, 84, 13, .6), (154, 70, 12, .55), (189, 58, 10, .8), (201, 67, 10, .8), (188, 72.6, 10, .8), (188.6, 82, 11, .75), (186, 95, 11, .7), (214, 64, 11, .55), (178, 64, 9, .55), (176, 36, 12, .85), (108, 13, 12, .6), (130, 22, 12, .6), (146, 22, 11, .55), (160, 21, 12, .6), (98, 24, 11, .6), (112, 29, 11, .5)): p.lamp(x, y, r, COLD, k, .32, None)
    p.lamp(X(HATCH[0]), Y(HATCH[1]), 8, "#7ff0ec", .9, .6, None); p.lamp(EXIT[0] + OX, EXIT[1] + OY, 9, "#7ff0ec", .95, .7, None)

    # ---------------------------------------------------------------- marqueurs
    u = p.U; mk = lambda n, f, x, y: p.put(n, f, x, y, 0, "marqueurs", False, None, u)
    mk("pin", b_pin, 13, 113.4 - 1.3 * (u - 1)); mk("objectif", lambda: b_diamond("drapeau", 31, 3), *((123.4, 70.2) if not over else (120.4, 73.8)))
    for x, y in ((5.4, 56 - (u - 1)), (39.4 + (u - 1), 5.4), (39.6 + (u - 1), 121), (117.4 - (u - 1), 4 + (u - 1)), (212, 17.4 - .4 * (u - 1)), (212, 74.4), (214, 104.2), (161 + .5 * (u - 1), 121)): mk("danger", b_danger, x, y)
    # (type, pictogramme, x, y, garde sur la vue d'ensemble)
    M = [("res", "vivres", 8, 95.3, 1), ("res", "soin", 22.8, 91.2, 0), ("res", "munitions", 7, 36.6, 1), ("res", "outil", 48.2, 36, 0), ("res", "lit", 45.8, 51, 0), ("res", "vivres", 49, 52.2, 0), ("res", "soin", 50.5, 98, 1), ("res", "outil", 73.6, 98, 1), ("res", "munitions", 137.4, 13.4, 1), ("res", "vivres", 144.2, 11.4, 0), ("res", "soin", 153.4, 35.4, 1),
         ("res", "carburant", 176, 35.7, 1), ("res", "vivres", 173, 50.6, 0), ("res", "soin", 208, 35.4, 1), ("res", "vivres", 204.6, 11.4, 1), ("res", "munitions", 217.6, 99.2, 1), ("res", "outil", 203, 99.6, 0), ("res", "carburant", 158.8, 97.2, 1), ("res", "outil", 142, 98, 0), ("res", "vivres", 116.6, 119.4, 1), ("res", "soin", 94.6, 56, 1), ("res", "munitions", 92.4, 68.6, 0), ("res", "munitions", X(57), Y(33.2), 0), ("res", "vivres", 5.2, 22.6, 0),
         ("tac", "viseur", 8.5, 52.4, 1), ("tac", "viseur", 83.4, 20, 1), ("tac", "viseur", 122.4, 60.2, 0), ("tac", "viseur", X(51.6), Y(34), 0), ("tac", "viseur", X(51.6), Y(24), 0), ("tac", "oeil", 99.6, 89.6, 0), ("tac", "oeil", 112.4, 89.6, 1), ("tac", "oeil", 195.6, 88.4, 1), ("tac", "viseur", 191.2, 86, 0), ("tac", "viseur", 152.6, 29.6, 0),
         ("tac", "goulot", 74, 24, 1), ("tac", "goulot", 189.5, 59, 1), ("tac", "goulot", 106, 95.6, 1), ("tac", "goulot", 33.5, 34.6, 0), ("tac", "goulot", 201, 67, 0),
         ("tac", "bouclier", 14.3, 61.8, 0), ("tac", "bouclier", 26.2, 63.6, 0), ("tac", "bouclier", 35.2, 48.8, 0), ("tac", "bouclier", 54.5, 21.4, 0), ("tac", "bouclier", 41.4, 24, 0), ("tac", "bouclier", 91, 21.5, 0), ("tac", "bouclier", 53.6, 75.4, 0), ("tac", "bouclier", 45, 81.8, 0), ("tac", "bouclier", 187.4, 41, 0), ("tac", "bouclier", 191.7, 32.4, 0), ("tac", "bouclier", 186.4, 75.8, 0), ("tac", "bouclier", 174, 107.8, 0), ("tac", "bouclier", 141, 112.4, 0), ("tac", "bouclier", 128, 107.6, 0), ("tac", "bouclier", 103, 98, 0), ("tac", "bouclier", 110.4, 100.8, 0), ("tac", "bouclier", 109.2, 77, 0), ("tac", "bouclier", 117, 61.4, 0), ("tac", "bouclier", 120.4, 78.8, 0), ("tac", "bouclier", 22.5, 108.4, 0), ("tac", "bouclier", 116, 14.8, 0), ("tac", "bouclier", 152, 23.4, 0), ("tac", "bouclier", 180, 88, 0)]
    for k, n, x, y, big in M:
        if big or not over: p.m(k, n, x, y)
    p.m("int", "cadenas", X(48), Y(26) - .2 * (u - 1)) if not over else None; p.m("int", "echelle", X(HATCH[0]) + 2 + .75 * (u - 1), Y(HATCH[1])); p.m("int", "sortie", EXIT[0] + OX, EXIT[1] + OY - 2 - .7 * (u - 1)); p.m("int", "terminal", 112.6, 60.6) if not over else None
    p.stairbadge(X(63) if not over else X(66), Y(26) - (u - 1) * .2, False, 1)
    frame(p, 0)
    if sect: mini(p)
    return p


def mini(p):
    """Reperage : ou se trouve ce secteur sur la carte complete."""
    CO = {None: 0x0E1113, "eau": 0x3A7C98, "herbe": 0x5A6E48, "foret": 0x43563A, A_: 0x99A2AC, "terre": 0x8A7A5C, "cour": 0xB8AC82, "gravier": 0x8C8372, "ballast": 0xA6998A}
    def mk():
        s = Spr(118, 69); s.rect(0, 0, 118, 69, INK)
        for y in range(63):
            for x in range(112): s.a[y + 3, x + 3] = CO.get(p.fl[y * 2][x * 2], 0x747A80)
        a, b, c, d = (v // 2 for v in p.win); a += 3; b += 3
        m = np.ones((69, 118), bool); m[b:b + d, a:a + c] = False; m[:3] = m[-3:] = False; m[:, :3] = m[:, -3:] = False
        for y, x in zip(*np.nonzero(m)): s.a[y, x] = sh(int(s.a[y, x]), .62)
        s.rect(a, b, c, 1, BONE).rect(a, b + d - 1, c, 1, BONE).rect(a, b, 1, d, BONE).rect(a + c - 1, b, 1, d, BONE)
        x, y = 3 + 13 // 2, 3 + 114 // 2; s.rect(x - 2, y - 2, 5, 5, INK).rect(x - 1, y - 1, 3, 3, BLUE); x, y = 3 + 126 // 2, 3 + 67 // 2; s.rect(x - 2, y - 2, 5, 5, INK).rect(x - 1, y - 1, 3, 3, YEL); return s
    x, y, _, hh = p.win; p.put("reperage", mk, x + 4.45, y + hh - 2.9, 0, "marqueurs", False)


A_ = "asphalte"
