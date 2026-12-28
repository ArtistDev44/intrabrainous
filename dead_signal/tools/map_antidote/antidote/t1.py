"""Les embouteillages : toute la ville a voulu fuir en meme temps, dans les deux sens. Aucun soldat. 20 infectes, tous normaux, d'abord seuls.
K1, le repere : le rond-point a la statue cornue ; les voitures ont tourne autour jusqu'a ne plus pouvoir bouger.
A, le boulevard : quatre files pare-chocs contre pare-chocs. La file libre (LIBRE_A) y zigzague d'un trottoir a l'autre :
  choc en chaine (x 186), voiture dans la terrasse du cafe (x 198), rue de traverse bouchee (x 218), voitures brulees (x 236),
  voiture dans la vitrine (x 255), semi-remorque vert en travers (x 270) que tout le monde a contourne par le square.
B : parking couvert (x 168-222), quai de livraison, reserve du grossiste, boucherie (x 230-283), puis la rue des livraisons.
Les outils du debut (files, bus, camions, devantures) servent aussi a t2.py."""
import json
from antidote.outils import *
from antidote.terrain import abriter, degager, retirer

# ================= vehicules =================
SOBRES = ["Car_1", "Car_2", "Car_3", "Car_4", "Car_5_1", "Car_5_3", "Car_5_4", "Car_5_5", "Car_6_2", "Car_6_4", "Car_6_6", "Car_6_8", "Car_7_6", "Car_7_7", "Car_8_2", "Car_8_3", "Car_8_5", "Car_8_6", "Car_9_1", "Car_9_3", "Car_9_4", "Car_9_6", "Car_11_1", "Car_11_3", "Car_11_4", "Car_11_5", "Car_12_1", "Car_12_4", "Car_12_5"]
VIVES = ["Car_5_6", "Car_6_3", "Car_6_5", "Car_6_7", "Car_7_1", "Car_7_4", "Car_7_5", "Car_8_1", "Car_9_2", "Car_9_5", "Car_9_7", "Car_11_2", "Car_11_6", "Car_11_7", "Car_12_3", "Car_12_6", "Car_12_7"]
OUVERTES = ["Car_1_var_2", "Car_1_var_3", "Car_2_var_1", "Car_2_var_2"]                                                      # portieres ouvertes
GALERIE = ["mattress_single_11", "mattress_single_3", "cardboard_6", "Case_1", "Backpack_1", "Clothes_10", "cardboard_9"]      # ce qu'on a sangle sur le toit
AFFAIRES = BAGAGES + ["Clothes_2", "Clothes_4", "Clothes_6", "Clothes_12", "Clothes_28", "Clothes_36", "Boots_1", "Backpack_2", "Backpack_12", "cardboard_6", "Phone_2"]


def boite(q): d = json.loads(C.cat["map_obstacle"][q][0]); return d["w"], d["h"]
def _axes(o): a = o[4]; return (C.cos(a), C.sin(a), o[2] / 2), (-C.sin(a), C.cos(a), o[3] / 2)
def chevauche(p, q, marge=0.0):
    """Deux boites orientees (px : centre, taille, angle) se touchent-elles ?"""
    dx, dy = q[0] - p[0], q[1] - p[1]
    if C.hypot(dx, dy) > (C.hypot(p[2], p[3]) + C.hypot(q[2], q[3])) / 2 + marge: return False
    A_, B_ = _axes(p), _axes(q)
    return all(abs(dx * u + dy * v) <= sum(abs(u * a + v * b) * r for a, b, r in (*A_, *B_)) + marge for u, v, _ in (*A_, *B_))
def passe(o, lignes, large):
    """La boite laisse-t-elle libre, sur large cases de chaque cote, chaque ligne brisee ?"""
    (c, s, w), (_, _, h) = _axes(o)
    for l in lignes:
        for (a, b), (d, e) in zip(l, l[1:]):
            n = int(C.hypot(d - a, e - b) * 2) + 1
            for k in range(n + 1):
                X, Y = (a + (d - a) * k / n) * 16 - o[0], (b + (e - b) * k / n) * 16 - o[1]
                if C.hypot(max(0, abs(X * c + Y * s) - w), max(0, abs(Y * c - X * s) - h)) < large * 16: return False
    return True
def tient(o, lignes=(), large=1.6, marge=1.0):
    """Une place pour cette boite : rien dessous, ni mur ni meuble, et les lignes libres."""
    (c, s, w), (_, _, h) = _axes(o)
    for u in range(-int(w), int(w) + 1, 7):
        for v in range(-int(h), int(h) + 1, 7):
            x, y = int((o[0] + u * c - v * s) // 16), int((o[1] + u * s + v * c) // 16)
            if C.mur[y, x] or C.sol[y, x] == 0: return False
    return passe(o, lignes, large) and not any(chevauche(o, p, marge) for p in C.obst)


def orne(q, x, y, a, u=0, v=0, da=0, depth=52, vh=300):
    """Image posee sur un vehicule : (u, v) cases dans son repere, v vers l'avant."""
    t = a * C.pi / 2; X, Y = x + u * C.cos(t) - v * C.sin(t), y + u * C.sin(t) + v * C.cos(t); w, h = C.dim[q]
    C.brut("map_decor", quad=q, x=X * 16 - w / 2, y=Y * 16 - h / 2, angle=(a + da) * C.pi / 2, depth=depth, virtualHeight=vh)
def auto(q, x, y, a, charge=0):
    """Voiture arretee ; charge = chances d'avoir des affaires sur le toit."""
    C.pose(q, x, y, a)
    if R.random() < charge: orne(R.choice(GALERIE), x, y, a, 0, -.4 if "Car_5" in q else -.2, R.uniform(-.06, .06), 40, 160)
def file(sens, voie, debut, fin, lignes=(), large=1.5, ouvertes=.2, charge=.16, serre=(.3, .9), dev=.03):
    """Remplit une voie de debut a fin, pare-chocs contre pare-chocs ; laisse libres les lignes et ce qui est deja pose."""
    k = debut; q = None; n = 0
    while k < fin:
        if q is None:
            t = R.random(); q = R.choice(OUVERTES if t < ouvertes else VIVES if t > .78 else SOBRES); lat, d = R.uniform(-.1, .1), R.uniform(-dev, dev)
        w, h = boite(q); m = k + h / 32
        if k + h / 16 > fin: break
        x, y = (m, voie + lat) if sens in (EST, OUEST) else (voie + lat, m); a = sens + d
        if tient((x * 16, y * 16, w, h, a * C.pi / 2), lignes, large): auto(q, x, y, a, charge); k += h / 16 + R.uniform(*serre); q = None; n += 1
        else: k += .35
    return n


def bus(x, y, a):
    """Bus de ville, compose d'images du jeu : caisse, toit clair, vitres sur les flancs, pare-brise, deux climatiseurs. 17,6 x 4 cases."""
    C.pose("container_big_1_y", x, y, a + 1)
    for k in range(8): orne("steel_table_3", x, y, a, 0, -7.6 + k * 1.95, 0, 51)
    for k in range(5):
        for u in (-1.86, 1.86): orne("Door_metal_1", x, y, a, u, -6.2 + k * 3.1, 1)
    orne("display_10", x, y, a, 0, 7.95, 0, 53); orne("ac_exterior2", x, y, a, 0, 2.6, 0, 53); orne("ac_exterior2", x, y, a, 0, -4.6, 0, 53)
def semi(x, y, a, coul="_g"):
    """Semi-remorque ; (x, y) = centre de la remorque, 17,6 x 4 cases, la cabine depasse de 4 cases a l'avant."""
    t = a * C.pi / 2; A.camion(C, x - 7.4 * C.sin(t), y + 7.4 * C.cos(t), a); C.pose("container_big_1" + coul, x, y, a + 1, depth=51); orne("ac_exterior2", x, y, a, 0, 10.2)
def fourgon(x, y, a, coul="", tracteur="Car_9_4", long=False):
    """Camionnette de livraison : une caisse sur l'arriere d'une voiture. (x, y) = centre de la caisse."""
    t = a * C.pi / 2; d = 4.2 if long else 2.8
    C.pose(tracteur, x - d * C.sin(t), y + d * C.cos(t), a); C.pose(("Container_small_1_thin" if long else "Container_very_small_1_thin") + coul, x, y, a + 1)
def brulee(x, y, a, n=None, feu=False):
    """Voiture calcinee ; feu = le moteur brule encore."""
    if feu: t = a * C.pi / 2; C.feu(x - 2 * C.sin(t), y + 2 * C.cos(t), 120)
    A.voiture_brulee(C, x, y, a, n)
def cendres(x, y, r, n):
    """Restes calcines, eparpilles autour d'un feu."""
    for _ in range(n): t, d = R.uniform(0, 6.28), r * R.uniform(.25, 1) ** .5; C.pose(R.choice(["cubicle_1_destroyed", "cubicle_3_destroyed", "Dirt_dump_1", "Dirt_dump_2", "Dirt_dump_3", "stain_petrol_1"]), x + C.cos(t) * d, y + C.sin(t) * d, R.uniform(0, 4))


# ================= sols, facades =================
def pelouse(x0, y0, x1, y1, creux=()):
    """Herbe bordee : les cases de pave qui la touchent recoivent le raccord du jeu. creux = rectangles laisses en pave."""
    C.tapis(x0, y0, x1, y1, HERBE)
    for r in creux: C.tapis(*r, TROTTOIR)
def raccords_herbe(x0, y0, x1, y1):
    h = np.pad(C.sol[y0 - 1:y1 + 2, x0 - 1:x1 + 2] == HERBE, 1); n = C.sol.copy()
    for y in range(y0 - 1, y1 + 2):
        for x in range(x0 - 1, x1 + 2):
            if C.sol[y, x] not in (1306, 1319): continue
            j, i = y - y0 + 2, x - x0 + 2; c = [h[j - 1, i], h[j, i + 1], h[j + 1, i], h[j, i - 1]]; d = [h[j - 1, i - 1], h[j - 1, i + 1], h[j + 1, i + 1], h[j + 1, i - 1]]; t = None
            for k in range(4): t = 1471 + k if d[k] else t
            for k in range(4): t = 1475 + k if c[k] else t
            for k in range(4): t = 1479 + k if c[k] and c[(k + 3) % 4] else t
            if t: n[y, x] = t
    C.sol[:] = n
def raser(x0, y0, x1, y1, t=0): C.mur[y0:y1 + 1, x0:x1 + 1] = 0; C.toit[y0:y1 + 1, x0:x1 + 1] = False; C.tapis(x0, y0, x1, y1, t)
def vitres(x0, x1, y, casse=.35, montant=6, vertical=False):
    """Vitrine le long d'un mur : un montant toutes les six cases, une vitre cassee de temps en temps."""
    for k in range(x0, x1 + 1):
        if (k - x0) % montant == montant - 1: continue
        if (k - x0) % montant == 0: v = VITREC if R.random() < casse else VITRE
        if vertical: C.mur[k, y] = v
        else: C.mur[y, k] = v
def devanture(x0, x1, y, vers, mur, sol, objets, lum=None, casse=.35):
    """Boutique fermee : trois cases eclairees derriere la vitre, sans entree. y = facade ; vers = 1 si elle regarde le sud, -1 le nord. objets = (image, x, ecart au fond, angle)."""
    a, b = sorted((y - vers, y - 3 * vers)); C.tapis(x0 + 1, a, x1 - 1, b, sol); C.mur[a:b + 1, x0 + 1:x1] = 0
    C.ligne(x0, y - 4 * vers, x1, y - 4 * vers, mur); C.ligne(x0, y, x0, y - 4 * vers, mur); C.ligne(x1, y, x1, y - 4 * vers, mur); C.ligne(x0, y, x1, y, mur); vitres(x0 + 1, x1 - 1, y, casse)
    C.toit[min(a, y):max(b, y) + 1, x0:x1 + 1] = True; C.toits.append((x0, min(a, b), x1, max(a, b)))
    for q, x, e, r in objets: C.pose(q, x, y - (3.4 - e) * vers + .5, r + (0 if vers > 0 else 2))
    if lum: C.lampe((x0 + x1) / 2 + .5, y - 2 * vers + .5, "lights_2_cold", *lum)


# ================= retouches apres coup : deplacer ou retirer un obstacle deja pose, sans aucun tirage au sort =================
def _objet(x, y):
    """L'obstacle pose le plus proche de (x, y), ses images et ce qu'il porte sur le toit."""
    i = min(range(len(C.obst)), key=lambda i: C.hypot(C.obst[i][0] / 16 - x, C.obst[i][1] / 16 - y)); o = C.obst[i]
    assert C.hypot(o[0] / 16 - x, o[1] / 16 - y) < .9, "plus d'obstacle en %s,%s" % (x, y)
    (c, s, w), (_, _, h) = _axes(o); liees = []
    for classe, l in C.obj.items():
        for d in l:
            if "quad" not in d: continue
            W_, H_ = (d["w"], d["h"]) if "w" in d else C.dim[d["quad"]]; dx, dy = d["x"] + W_ / 2 - o[0], d["y"] + H_ / 2 - o[1]
            if (d["quad"] == o[5] and abs(dx) < .6 and abs(dy) < .6) or (classe == "map_decor" and d.get("depth") in (40, 51, 52, 53) and d.get("virtualHeight") in (160, 300) and abs(dx * c + dy * s) <= w and abs(dy * c - dx * s) <= h):
                liees.append((l, d))
    return i, liees
def deplacer(x, y, dx=0.0, dy=0.0):
    i, liees = _objet(x, y); o = C.obst[i]; C.obst[i] = (o[0] + dx * 16, o[1] + dy * 16, *o[2:])
    for _, d in liees: d["x"] += dx * 16; d["y"] += dy * 16
def oter(x, y):
    i, liees = _objet(x, y); del C.obst[i]
    for l, d in liees: l.remove(d)


# ================= la file libre du boulevard et celle qui mene au parking =================
CARREFOUR = [[(x, 430), (x, 447.6)] for x in (213.6, 217, 220.6)]                                                              # le debouche de la rue de traverse reste ouvert : de la place pour se battre
NO, NI, SI, SO = 433.5, 436.8, 440.9, 444.3                    # les quatre voies : vers l'ouest dehors, dedans ; vers l'est dedans, dehors
LIBRE_A = [(133, 434), (137, 429), (162, 428.4), (166.6, 432), (169, 442), (171.4, 447.6), (184, 447.6), (190, 438), (193.4, 430.3), (206, 430.3), (212.6, 437.5), (221, 447.6), (239, 447.6), (245.6, 438), (248.6, 430.3), (253, 430.6), (258, 431.2), (261, 430), (265, 426.6), (269, 421.6), (277, 421), (281, 427.4), (284, 431.4)]
LIBRE_B = [(133, 449), (138, 458), (146, 465.6), (158, 467.6), (168, 468)]
BRUN, GRIS, FAIENCE, BOUTIQUE, GOUDRON = 1332, 75, 929, 931, 1384

with troncon("T1") as T:
    n = "normal"
    # ================= sols et murs du boulevard, elargi au nord : quatre voies, deux trottoirs =================
    raser(168, 423, 283, 431); raser(223, 449, 283, 491); raser(169, 450, 221, 490)
    C.tapis(168, 429, 283, 448, TROTTOIR); C.tapis(165, 432, 283, 445, ROUTE)
    for x in range(169, 284):
        if x % 9 < 5: C.sol[438, x] = LIGNE_H

    # ================= K1 : le rond-point a la statue =================
    X, Y = 150, 447.5
    for j in range(438, 458):
        for i in range(140, 161):
            d = C.hypot(i + .5 - X, j + .5 - Y)
            if d < 5.6: C.sol[j, i] = 1306 if d > 3.7 else TERRE
    C.pose("Statue_5_Knight", X, Y, 0)
    for k in range(9): t = k * .698; C.pose(("bush_1_1", "bush_2_1", "bush_1_2")[k % 3], X + 3 * C.cos(t), Y + 3 * C.sin(t), k, "map_obstacle")
    # elles ont tourne autour, puis plus rien n'a bouge ; la rouge a coupe par l'ilot
    auto("Car_11_6", 146.2, 451, .62); verre(146.9, 449.6, 4); C.pose("Clothes_10", 144.4, 453.8, .4, "map_decor")
    for r, t0, pas, k in ((9.4, .35, .75, 8), (13.4, .1, .53, 11)):
        for i in range(k):
            t = t0 + i * pas; q = R.choice(OUVERTES if i % 4 == 1 else VIVES if i % 5 == 3 else SOBRES); a = t / (C.pi / 2) + 2 + R.uniform(-.09, .09); x, y = X + r * C.cos(t), Y + r * C.sin(t)
            if y > 439 and tient((x * 16, y * 16, *boite(q), a * C.pi / 2), (LIBRE_A, LIBRE_B), 1.6): auto(q, x, y, a, .3)
    for voie, sens in ((432.4, EST), (435.8, EST)): file(sens, voie, 137, 167, (LIBRE_A, LIBRE_B), charge=.35)
    # le coin calme : l'arret de bus du rond-point
    C.pose("park_bench_1", 141, 471.3, 0); C.pose("park_bench_4", 145.4, 471.4, .06); C.pose("street_rusty_booth_1", 148.6, 471.6, 0); C.pose("Trash_can_7", 137.4, 471.3, 0); C.pose("vending_machine_nice2", 151.6, 471.5, 2, "vending_machine")
    mort(143.4, 469, "ped4", (soin,), (neuf, 8), pose="3_8", rot=1.1); C.pose("Case_2", 141.4, 469.9, .3, "map_decor"); C.pose("Clothes_12", 139.8, 468.6, 1.2, "map_decor")
    for x, y in ((138.4, 426), (164, 425.6), (138.6, 470.4), (163, 471), (163, 455)): C.pose("tree_small_1", x, y, R.uniform(0, 4), "map_decor")
    for q, x, y, a in (("Trash_can_2", 144.6, 424.4, 0), ("street_dumpster_1", 158.6, 424.2, 0), ("park_bench_2", 151.4, 424.4, 2), ("street_slate_1", 166.4, 459, 1)): C.pose(q, x, y, a)
    debris(134, 424, 166, 472, 28); C.semer(AFFAIRES, 134, 424, 166, 472, 22, 6, "map_decor")

    # ================= A, facades nord =================
    ferme(168, 422, 188, 428, BRIQUE2)                                                                                      # electromenager : la vitrine a ete videe
    devanture(170, 186, 428, 1, BRIQUE2, 1140, [("tv_table", 173.6, .6, 0), ("bathroom_washmachine_2_1", 176.8, .5, 0), ("bathroom_washmachine_1_1", 178.8, .5, 0), ("Fridge_1_top", 181.4, .5, 0), ("Kitchen_stove_8", 184, .5, 0)], (120, FROID, 0, .9, True), .7)
    C.pose("TV_2", 173.8, 425.6, 1, "map_decor", depth=45)
    # cafe, sa terrasse, et la voiture qui l'a traversee
    raser(189, 409, 213, 428); C.piece(189, 409, 213, 421, BRIQUE, BRUN); C.tapis(189, 422, 213, 428, 1390)
    C.ligne(189, 413, 199, 413, BRIQUE); C.tapis(190, 410, 198, 412, FAIENCE); C.ligne(199, 409, 199, 413, BRIQUE); C.porte(197, 413, "h")
    vitres(190, 202, 421, .4); vitres(208, 212, 421, .9); C.trou(204, 421, 206, 421); C.pose("door_office_1_fallen", 204.6, 419.4, .3, "map_decor")
    C.coin("restaurant_oven_4", 190.3, 409.9); C.coin("restaurant_sink_1", 193, 409.9); C.coin("shelves_restaurant_3", 195.4, 409.9)
    for x in (201.4, 205.4): C.pose("bar_bartable_wood_1", x + .6, 413.4, 0)
    C.pose("cash_register_1", 205.6, 413.2, 0, "map_decor", depth=45); C.coin("store_shelf_bottle_2", 201, 409.6); C.coin("store_shelf_bottle_4", 206, 409.6); C.pose("coffee_machine_2", 210.8, 410.4, 0)
    for x in (201.6, 203.8, 206.6): C.pose("bar_bartable_chair_1", x, 415, 0, "map_decor")
    for x, y, a in ((192.4, 416.6, .1), (196.6, 418.6, .9), (208.6, 418.4, .2)): C.pose("Table_wood_2x2_1", x, y, a); C.pose("Chair_2", x + 2, y + .2, 1); C.pose("Chair_fell", x - 1.9, y - .4, a + 2.2)
    for x, y, a in ((191.6, 424, 0), (191.4, 427.4, .1), (195.8, 423.6, .1), (210.8, 424, .1), (210.6, 427.2, 0)): C.pose("table_outdoor", x, y, a); C.pose("balcony_chair", x + 1.7, y, 1, "map_obstacle"); C.pose("balcony_chair", x - 1.7, y + .1, 3, "map_obstacle")
    auto("Car_7_5", 201.2, 425.4, 1.62); C.pose("table_outdoor", 197.4, 426.6, .4); C.pose("Chair_fell", 199.2, 428.6, .7); C.pose("Chair_fell", 204.8, 427.8, 2.1); corps(197, 424.8, "ped1"); corps(204.6, 424.4, "chef")
    verre(200, 422, 8); mort(208.6, 427, "ped2", (soin,), pose="2_13"); mort(206.4, 411.6, "chef", (neuf, 7)); debris(190, 414, 212, 428, 18)
    C.semer(["Bottle_1_broken_1", "Bottle_1", "Cup_1_broke", "plates_food_dirty_3", "Mug_2_fell", "napkin_box_1"], 190, 414, 212, 428, 14, 4, "map_decor")
    # rue de traverse : ils ont essaye de rejoindre le boulevard ; au bout, la grille du chantier
    raser(214, 399, 222, 428, ROUTE); C.tapis(214, 399, 214, 428, TROTTOIR); C.tapis(222, 399, 222, 428, TROTTOIR); C.ligne(213, 399, 213, 409, BRIQUE); C.ligne(223, 398, 223, 428, BRIQUE); C.ligne(214, 409, 222, 409, GRILLE)
    auto("Car_6_2", 218.4, 425, SUD + .06, 1); auto("Car_9_5", 219.6, 417.4, SUD - .05); C.pose("Case_2", 216.4, 421, .4, "map_decor"); fourgon(219.4, 405, NORD + .1, "_r", "Car_12_5"); C.pose("roadblock_6", 217, 410.4, .06); C.pose("roadblock_6", 220.2, 410.6, -.1); C.pose("Pallet_3", 215.4, 401.8, .2)
    mort(219.8, 413.4, "truck", (soin,), (neuf, 9)); debris(214, 410, 222, 428, 9)
    ferme(223, 422, 245, 428, BETON)
    devanture(225, 243, 428, 1, BETON, BRUN, [("Sofa_3x1_12", 229, .6, 0), ("coffee_table", 233, 1, 0), ("bookshelf_light_2", 236.8, .4, 0), ("armchair_1_red", 240.4, .7, 0)], (130, CHAUD, 0, .8, False), .3)
    # la boutique de vetements : une voiture est entree par la vitrine
    raser(246, 412, 263, 428); C.piece(245, 412, 263, 428, BRIQUE2, 880); vitres(247, 253, 428, .2); C.trou(254, 428, 261, 428)
    auto("Car_4", 256.2, 425.2, NORD + .07); verre(256, 428.6, 9); verre(254.4, 421.6, 4)
    for x, y, a in ((250, 424.4, .02), (250, 420.6, 0), (260.6, 419.4, 1.05), (256.4, 419.2, .5)): C.pose("Table_wood_4x2_1" if a < .3 else "Table_wood_2x2_1", x, y, a)
    C.meubler(245, 412, 263, 428, ["closet_office_1", "closet_office_5", "storeshelf_wood_7", "storeshelf_wood_9", "closet_hideable"], .6); C.pose("cash_desk_metal_1", 251.4, 416.4, 0); C.semer([q for q in AFFAIRES if "Clothes" in q] + ["Hanger_empty", "Clothes_20", "Clothes_24"], 247, 413, 262, 427, 24, 2, "map_decor")
    mort(259.6, 423.4, "ped3", (soin,), (neuf, 6), pose="4_16"); corps(255.8, 420.9, "ped2")
    # le square : tout le monde a contourne le semi-remorque par la pelouse
    raser(264, 412, 283, 428, TROTTOIR); C.ligne(263, 411, 283, 411, BRIQUE); C.trou(264, 412, 283, 428); pelouse(265, 413, 282, 427, ((264, 419, 283, 423), (271, 412, 275, 428)))
    raccords_herbe(264, 412, 283, 428)
    for q, x, y in (("tree_1_1", 267, 414.8), ("tree_1_3", 280.4, 414.9), ("tree_2_1", 281.3, 426)): C.pose(q, x, y, R.uniform(0, 4), "map_obstacle")
    for x, y, a in ((270.2, 413.2, 0), (276.6, 413.2, 0), (282, 420.6, 1)): C.pose("park_bench_1", x, y, a)
    for x, y in ((265.2, 417.8), (270.2, 415.2), (277.4, 415.3), (282.6, 417.6), (282.4, 423.2)): C.pose("bush_1_%d" % R.randint(1, 4), x, y, R.uniform(0, 4), "map_obstacle")
    C.pose("sculpture3", 273.4, 414.4, 0); C.pose("Trash_can_5", 264.9, 421, 1)
    mort(278.4, 419.6, "dad", (neuf, 8), (soin,), pose="3_8"); corps(280.4, 421.8, "ped3"); C.pose("Backpack_5", 279.4, 422, .3, "map_decor"); debris(264, 412, 283, 428, 10); C.semer(AFFAIRES, 264, 413, 283, 428, 9, 5, "map_decor")

    # ================= A, les quatre files et leurs accidents =================
    # choc en chaine : la grise a pile, cinq voitures l'ont suivie ; le passage est devant elle
    for q, x, y, a in (("Car_2_var_2", 184.6, 441.2, EST + .13), ("Car_7_7", 178.4, 440.4, EST - .1), ("Car_5_6", 172.2, 441.2, EST + .05), ("Car_9_1", 179.4, 443.8, EST + .22)): auto(q, x, y, a, .2)
    auto("Car_11_4", 194.6, 441.8, EST - .42); auto("Car_8_1", 192.6, 446, EST + .3); verre(188, 442.4, 9); verre(181.6, 441, 5); C.semer(TACHES, 176, 439, 192, 446, 7, 0)
    corps(188.4, 443.4, "ped4"); mort(175.4, 447.6, "ped1", (neuf, 7))
    # trois voitures brulent encore au milieu ; la file libre longe la facade sud
    brulee(230.6, 440.8, EST + .06, 1); brulee(237.2, 440.4, EST - .12, 2, True); brulee(233.4, 437, OUEST + .1, 3); brulee(226.6, 436.4, OUEST - .2, 2, True); brulee(234.4, 444, EST + .1, 1); cendres(232.4, 440.6, 9, 13); corps(230, 443.4, "ped3"); corps(241, 437.6, "motor")
    # le semi-remorque s'est mis en portefeuille : la voie etait libre devant lui, plus derriere
    semi(272.4, 438.4, -.58); auto("Car_9_7", 267.2, 441.2, EST + .3); auto("Car_6_8", 270, 444.9, EST - .08, 1); auto("Car_11_1", 277.4, 435.6, OUEST + .35); auto("Car_12_3", 281, 438.4, OUEST - .1); verre(269, 439.4, 6); verre(276, 436.4, 4); C.semer(TACHES, 262, 434, 283, 447, 6, 0)
    mort(274.4, 447.7, "truck", (neuf, 10), rot=.7)
    # sur le trottoir nord, ceux qui ont voulu doubler : l'un chargeait ce qu'il avait pille dans l'electromenager, l'autre s'est arrete contre l'incendie
    auto("Car_6_4", 184.2, 430.8, EST + .03); C.pose("bathroom_washmachine_1_1", 178.4, 430.6, .3); C.pose("Fridge_1_top", 176, 430.2, 1.1); C.pose("TV_2", 180.6, 429.4, .6, "map_decor", depth=45); orne("bathroom_washmachine_2_1", 184.2, 430.8, EST + .03, 0, -2.9, .1, 40, 160)
    auto("Car_7_4", 231.4, 430.9, OUEST - .05); verre(227.4, 431.2, 4)
    # les files : tout ce qui reste de place
    for voie, sens in ((NO, OUEST), (NI, OUEST), (SI, EST), (SO, EST)): file(sens, voie, 167.4 + R.uniform(0, 2), 283.8, (LIBRE_A, [(226, 448), (226, 472)], *CARREFOUR))
    mort(238.6, 447.2, "motor", (neuf, 8)); mort(211.6, 431, "ped3", (neuf, 6)); corps(251, 432.6, "ped1")
    for q, x, y, a in (("street_dumpster_1", 212.4, 430.6, 1), ("street_dumpster_1", 243, 430.6, 1), ("Trash_can_5", 214.6, 448.2, 2), ("street_dumpster_1", 252, 448.4, 2), ("park_bench_1", 208.6, 448.3, 2)): C.pose(q, x, y, a)
    debris(168, 429, 283, 448, 46); C.semer(AFFAIRES, 168, 429, 283, 448, 48, 4, "map_decor")

    # trottoirs : ce qui reste en travers coupe les longues lignes droites (C.pose seul, apres les tirages : rien ne se rebrasse)
    for q, x, y, a in (("street_dumpster_2", 211.6, 447.4, 0), ("street_dumpster_1", 223.6, 433.6, 0), ("Trash_can_5", 244, 448.6, 2), ("street_dumpster_2", 256.5, 431.8, 0)): C.pose(q, x, y, a)

    # ================= la traverse : une ruelle, du boulevard a la rue des livraisons =================
    C.tapis(223, 449, 229, 472, RUELLE := 25); C.tapis(230, 464, 283, 472, RUELLE); C.ligne(222, 449, 222, 491, BETON); C.ligne(222, 473, 230, 473, BRIQUE)
    C.pose("street_dumpster_2", 224, 455, 3); C.pose("dumpster_occupied_ped2", 228, 459.4, .05); C.pose("Trash_can_7", 224.6, 461.2, 3); C.pose("street_slate_1", 228.9, 452.6, 1); mort(226.8, 455.8, "ped2", (neuf, 6), (soin,)); debris(223, 450, 229, 472, 12)

    # ================= B, le parking couvert =================
    C.piece(168, 449, 222, 491, BETON, GOUDRON); C.trou(168, 465, 168, 471); C.trou(222, 465, 222, 471)
    for x in range(170, 220, 7): C.ligne(x, 449, x + 3, 449, BARREAUX)                                                      # des ouies donnent sur le boulevard
    for x in (186, 195, 204, 213):
        for y in (458, 469, 470, 481): C.mur[y, x] = 25                                                                     # piliers
    C.piece(168, 449, 178, 457, BETON, 1140, toit=False); C.porte(174, 457, "h", "door_office_1_1"); C.retourner(174, 457); C.ligne(170, 457, 171, 457, VITRE); C.ligne(178, 451, 178, 455, VITRE)      # loge du gardien
    C.pose("table_office_13", 175.6, 451.4, 0); C.pose("monitor_3", 175, 451, 0, "map_decor", depth=45); C.pose("monitor_3", 176.8, 451, 0, "map_decor", depth=45); C.pose("office_chair_2", 175.6, 453, 2, "map_obstacle"); C.coin("closet_office_doors_1", 169.4, 450.2); C.coin("Cooler_1", 172.2, 450.2); C.pose("safe_1", 169.8, 455.6, 1)
    mort(172.4, 454, "bodyg", (soin,), (neuf, 12), pose="1_15")
    C.pose("roadblock_1", 169.4, 463.6, 1.35); C.pose("street_rusty_booth_2", 170.2, 462, 1); C.pose("roadblock_9", 171, 472.8, .4)                                       # la barriere d'entree, enfoncee
    for a, b in ((450, 456), (463, 469), (470, 476), (484, 490)):
        for i in range(8): C.tapis(179 + int(i * 4.5), a, 182 + int(i * 4.5), b, ROUTE); C.tapis(178 + int(i * 4.5), a, 178 + int(i * 4.5), b, LIGNE_V)
        C.tapis(214, a, 214, b, LIGNE_V)
    fourgon(171, 480.2, SUD + .12, "_y", "Car_7_7"); C.pose("cardboard_9", 173.6, 476.4, .2, "map_decor"); C.pose("Cardboard_2", 172, 475.4, 1.2, "map_decor")
    P1, P2 = [(168, 468), (174.6, 469), (175.6, 479.6), (188, 480.2), (199, 478.4), (208, 480.4), (217.8, 479.4), (218, 468), (223, 468)], [(173, 468), (173, 460.4), (192, 460.4)]
    auto("Car_9_6", 192.6, 477.6, .28); auto("Car_6_7", 203.4, 483, NORD + .2); auto("Car_2_var_1", 197.4, 461.2, 1.2); auto("Car_12_7", 199.8, 457.2, .1); brulee(203.6, 461.8, .8, 2); verre(198, 459.6, 6); verre(192, 480.6, 4)      # deux conducteurs presses : l'allee du nord est bouchee
    for y, sens in ((453.6, NORD), (466, SUD), (473.2, NORD), (486.9, SUD)):
        for i in range(8):
            q = R.choice(OUVERTES if (i + int(y)) % 5 == 0 else VIVES if R.random() < .25 else SOBRES); x = 180.8 + i * 4.5 + R.uniform(-.12, .12)
            if R.random() < .92 and tient((x * 16, y * 16, *boite(q), sens * C.pi / 2), (P1, P2), 1.5): auto(q, x, y + R.uniform(-.2, .2), sens + R.uniform(-.03, .03), .1)
    C.pose("vending_machine_nice1", 220.9, 460, 1, "vending_machine"); C.pose("Vending_machine_1_fell", 219.8, 456.4, .2); C.coin("shelves_1", 215, 489); C.pose("tire_8", 219, 488.4, 0); C.pose("Barrel_top_1", 220.4, 485.8); C.pose("Trash_can_2", 220.4, 474.4, 1); C.pose("toolbox_5", 171, 489, .2); C.pose("Pallet_8", 170.6, 486, .1); C.pose("jack_2", 173.6, 489.4, 0)
    mort(191.8, 460.6, "ped1", (neuf, 9), (soin,)); mort(207.4, 478.6, "ped4", (neuf, 7)); corps(216, 471.8, "ped2")
    C.semer(TACHES, 170, 451, 221, 490, 16, 0); debris(169, 458, 221, 490, 14); C.semer(AFFAIRES, 170, 459, 221, 489, 12, 5, "map_decor")

    # ================= B, au nord de la rue des livraisons : magasin de meubles, laverie, arriere-boutique =================
    C.piece(230, 449, 256, 463, BRIQUE, 880); C.piece(256, 449, 270, 463, BRIQUE2, FAIENCE); C.piece(270, 449, 283, 463, BETON, GRIS)
    vitres(231, 255, 449, .3); vitres(257, 269, 449, .5); vitres(274, 282, 449, .2)
    C.porte(236, 463, "h", "Door_metal_1"); C.porte(262, 463, "h", "door_office_1_1"); C.porte(276, 463, "h", "Door_metal_1"); C.retourner(236, 463)
    # trois salons d'exposition ; quelqu'un a dormi dans le lit du fond
    C.tapis(231, 450, 237, 455, 1196); C.tapis(248, 450, 255, 455, 1259); C.ligne(239, 450, 239, 454, BRIQUE); C.ligne(247, 450, 247, 454, BRIQUE)
    for q, x, y, a in (("Sofa_3x1_6", 234.4, 453.8, 2), ("coffe_table_glass", 234.4, 451.4, 0), ("armchair_1_green", 237.2, 451.6, 1), ("fancy_bed_7", 243.2, 452.2, 0), ("nightstand_darkwood_1", 246, 451, 0), ("cabinet_dark_oak_closed_1", 240.6, 451, 3), ("Table_wood_4x2_1", 251.4, 452.6, 0), ("dining_chair", 249.6, 454.6, 2), ("dining_chair", 253.2, 454.8, 2), ("fancy_sofa", 246.4, 460.8, 2), ("bookshelf_dark_1", 251.6, 462.3, 2), ("bookshelf_dark_4", 254.9, 458.6, 1), ("Sofa_2x1_5", 241.4, 458.6, .3), ("table_office_5", 232.6, 458.6, 1)): C.pose(q, x, y, a)
    C.pose("carpet15", 243.4, 458.8, .1, "map_decal"); C.pose("Clothes_4", 243, 454.8, 0, "map_decor"); C.pose("Backpack_10", 244.8, 455, 0, "map_decor"); mort(250.8, 458.4, "ped3", (soin,), (neuf, 9)); debris(231, 456, 255, 462, 9)
    # laverie
    for k in range(5): C.pose("bathroom_washmachine_%d_%d" % (k % 3 + 1, k % 2 + 1), 258.4 + k * 1.8, 455.4, 0)
    for k in range(4): C.pose("bathroom_washmachine_%d_1" % (k % 3 + 1), 268.8, 450.8 + k * 1.8, 1)
    C.pose("park_bench_1", 260, 452.4, 0); C.pose("Washer_fell", 266, 459.4, .4); C.pose("table_office_25", 258.6, 460.6, 1); C.semer([q for q in AFFAIRES if "Clothes" in q], 257, 450, 268, 462, 10, 2, "map_decor"); C.semer(["Decals_puddle_1", "Decals_puddle_3", "Decals_puddle_5"], 257, 456, 268, 462, 5, 0)
    # arriere-boutique de l'epicier
    for k, q in enumerate((5, 7, 12)): C.pose("Warehouse_shelves_%d" % q, 273.4 + k * 4.2, 455.2, 0)
    C.meubler(270, 455, 283, 463, ["shelves_1", "Box_4", "Fridge_2_top", "shelves_restaurant_5"], .5); C.pose("table_office_8", 272.6, 451.4, 1); C.pose("Pallet_12", 281, 459.4, .1); mort(279.6, 458, "ped1", (neuf, 8), (soin,)); debris(271, 456, 282, 462, 6)

    # ================= B, au sud : la reserve du grossiste, puis la boucherie ; un camion coupe la rue =================
    C.piece(230, 473, 262, 491, BETON, 1333); C.piece(262, 473, 283, 491, BRIQUE, 1151); C.ligne(272, 474, 272, 490, BRIQUE)
    C.trou(232, 473, 236, 473); C.trou(262, 479, 262, 482); C.porte(272, 481, "v", "Door_metal_2"); C.porte(278, 473, "h", "Door_metal_1")                               # quai ouvert, mur perce, chambre froide, sortie
    C.semer(["door_1_gibs_1", "door_1_gibs_3", "Dirt_dump_1", "Dirt_dump_2"], 260.4, 478.4, 264, 483, 6, 0)
    C.pose("Container_very_small_1_thin_y", 246, 466.4, 1.06); C.pose("Car_6_8", 245.6, 469.2, .04, depth=29); auto("Car_8_3", 249.9, 469.2, NORD + .1); C.pose("Trash_can_2", 242.2, 464.9, .1); C.pose("wooden_box_6", 242, 470.9, 1.1)      # le camion recule, la berline qui klaxonnait derriere
    fourgon(239, 468.4, EST + .02, "_g", "Car_7_6")
    for y, l in ((477.6, (242.4, 246.8, 251.2)), (483.2, (237, 241.4, 250.2, 254.6)), (488.8, (233, 237.4, 241.8, 246.2, 250.6, 255, 259.4))):
        for x in l: C.pose("Warehouse_shelves_%d" % R.choice((1, 2, 4, 5, 6, 7, 8, 9, 12, 20)), x, y + (0 if y > 488 else R.uniform(-.1, .1)), 0)
    C.pose("Warehouse_shelves_9", 246, 483.8, .24); C.semer(CARTONS + ["warehouse_box_1", "cardboard_9"], 243, 479, 250, 482, 7, 3, "map_decor"); C.pose("forklift_1_body", 257, 476.2, 1.12); C.pose("Pallet_5_solid", 253.8, 480.2, .1, "map_decor"); C.pose("pallet_jack_1", 231.6, 477.8, .1); C.pose("Pallet_8", 231.8, 481.4, 0); C.pose("Pallet_12", 231.8, 485, .05); C.pose("wooden_box_12", 260.6, 485.6, 1)
    mort(249.4, 480.8, "truck", (POMPE,), (cal12, 6), pose="1_15"); mort(234.6, 485.6, "ped4", (neuf, 9)); debris(231, 474, 261, 490, 14)
    # chambre froide, puis l'atelier de decoupe
    C.tapis(263, 474, 271, 490, BOUTIQUE)
    for x, y in ((267.4, 476.2), (266.6, 485.4), (267.4, 488.6)): C.pose("meat_hanger2", x, y, 0)
    C.pose("freezer2", 264.4, 474.9, 0); C.pose("freezer3", 267, 474.9, 0); C.pose("freezer_half_empty", 269.6, 474.9, 0)
    for q, x, y, a in (("steel_table_2", 281.4, 478.4, 1), ("steel_table_4", 281.4, 482.4, 1), ("meat_grinder", 281.4, 482.4, 1), ("steel_table_3", 276.4, 483, 0), ("restaurant_sink_2", 274.2, 489.6, 2), ("restaurant_oven_1", 276.4, 489.6, 2), ("Fridge_1_top", 280.8, 489.6, 2), ("shelves_restaurant_8", 273.2, 487, 3)): C.pose(q, x, y, a, None)
    for q, x, y in (("meat_on_cuttingboard", 281.4, 478), ("tray_of_meat2", 276, 482.8), ("bucket_of_minced_meat", 278.4, 484.8), ("meat_on_cuttingboard2", 277.4, 483)): C.pose(q, x, y, R.uniform(0, 4), "map_decor", depth=45)
    mort(275.6, 487, "chef", (soin,), (neuf, 9)); corps(268.6, 480.4, "chef"); C.semer(SANG, 263, 475, 282, 490, 14, 0)
    # la rue des livraisons, apres le camion
    C.pose("street_dumpster_2", 257.4, 465, 0); C.pose("Trash_can_11", 266.8, 465, 0); C.pose("Pallet_10", 270.4, 471.4, .1); C.pose("street_dumpster_2", 282, 465.2, 0); C.pose("wooden_box_3", 256.2, 471.4, .05); C.pose("Pile_wood_big_3", 261, 471, .1); C.pose("Car_8_6", 272.6, 466.4, EST + .05); mort(254.8, 467.6, "truck", (neuf, 7), (soin,)); debris(251, 464, 283, 472, 18); debris(230, 464, 245, 472, 6)

    # ================= plus de faux passages : un trou qu'on voit se franchit (3 cases), sinon il n'y en a pas =================
    deplacer(224.6, 461.2, -.7); deplacer(228, 459.4, 1)                                                                    # la ruelle : benne et poubelle plaquees contre les murs
    for x, y in ((278.2, 442.9), (272.4, 438.4)): deplacer(x, y, -2, -1.6)                                                  # le semi recule : le trottoir sud passe devant la cabine
    oter(267.2, 441.2); deplacer(270, 444.9, 1.5)
    oter(176, 430.2); oter(178.4, 430.6)                                                                                    # le trottoir de l'electromenager
    oter(207.9, 466.2); oter(189.9, 473.1); oter(251.2, 477.6)                                                              # parking et reserve
    oter(147.4, 456.5); oter(157.3, 441.6); oter(225.4, 444.3)                                                              # K1 et les epaves
    for x, y in ((210.8, 424), (212.5, 424), (209.1, 424.1)): deplacer(x, y, 0, -1.1)                                       # la table du cafe contre la vitrine
    deplacer(219.6, 417.4, 0, -1); deplacer(218.4, 425, 0, 1.2)                                                             # la rue de traverse
    for x, y in ((141, 471.3), (145.4, 471.4), (148.6, 471.6), (137.4, 471.3), (151.6, 471.5)): deplacer(x, y, 0, .8)       # l'arret de bus contre la facade
    deplacer(276.4, 483, 1.6); deplacer(266.6, 485.4, 0, 1.6)                                                               # la boucherie

    oter(208.6, 418.4); oter(210.6, 418.6); oter(206.7, 418)                                                              # le cafe : la table du fond laissait un jour contre la vitre
    oter(262.1, 444.2); oter(236.9, 433.4)                                                                                  # deux voitures qui ne laissaient qu'un jour

    # ================= infectes : seuls, puis par deux =================
    d = C.ennemi(*C.proche(187, 431), n); d["viewAngle"] = d["startViewAngle"] = 0                                        # le premier, de dos, apprend l'approche silencieuse
    for x, y in ((195.6, 425.8), (208.4, 416.6), (218.8, 415.6), (227.4, 447.4), (242.4, 445.6), (252.6, 422.6), (273.4, 420.6), (276.8, 422.4), (281.4, 431), (260.6, 446.6)): C.ennemi(*C.proche(x, y), n)
    for x, y in ((189.6, 460.6), (196.4, 480.4), (213.8, 478.8), (243.6, 456.4), (240.4, 480.6), (257.4, 481), (268.4, 482.4), (278.4, 479), (265.6, 468.4)): C.ennemi(*C.proche(x, y), n)

    # ================= lumieres : une file continue sur le boulevard ; B, des neons mourants =================
    for i, x in enumerate(range(172, 283, 12)): reverbere(x, 429.4 if i % 2 else 448.5, CHAUD, 1 if i % 2 else 3, 200)
    for x, y, a in ((136, 431, 0), (149, 424.5, 1), (163, 429, 2), (135.4, 451, 0), (155, 471.6, 3)): reverbere(x, y, CHAUD, a, 200)
    for x, y, q, coul, f, k in ((173, 453, 105, FROID, .8, 0), (172.6, 470, 140, FROID, .8, 1), (190, 460, 120, FROID, .6, 1), (190, 480, 140, FROID, .8, 0), (208, 480, 130, FROID, .7, 1), (218.4, 470, 140, FROID, .8, 0), (209, 460, 100, ROUGE, .7, 1),
                                (205, 416, 130, CHAUD, .8, 0), (194.6, 411.4, 70, FROID, .6, 1), (255, 418, 130, FROID, .7, 1), (243, 453, 110, CHAUD, .6, 0), (263, 458, 110, FROID, .8, 1), (277, 459, 90, CHAUD, .5, 1), (236, 479, 130, FROID, .8, 0), (254, 480, 130, FROID, .6, 1), (267.4, 481, 100, FROID, 1, 0), (277.6, 480, 120, FROID, .8, 1)): C.lampe(x, y, "lights_2_cold", q, coul, 0, f, bool(k))
    reverbere(149.5, 442.2, CHAUD, 1, 200)                                                                                   # au pied de la statue : le rond-point restait noir
    reverbere(223.4, 463, CHAUD, 0, 140, .7, True); reverbere(259, 464.4, CHAUD, 1, 140, .6, True); reverbere(279, 472.4, CHAUD, 3, 150, .7); reverbere(222.6, 416, CHAUD, 2, 130, .6, True); reverbere(273, 412.6, CHAUD, 1, 170, .8)

    # le coin nord-est du parking : on n'y va que pour fouiller, et ca le vaut (tirages en dernier : rien ne bouge)
    mort(218.6, 453.6, "police", (soin,), (cal12, 6), (neuf, 12), pose="3_8", rot=.6)
    mort(231.8, 433.2, "ped3", (soin,), (neuf, 8), pose="4_16", rot=1.3)                                                      # entre les epaves qui brulent
    C.pose("Bandages_2", 208.8, 411.8, .7, "bandage")                                                                      # au fond du cafe, derriere le comptoir : des pansements avec les balles

    # ================= la voie libre : A puis B, on avance droit (terrain.degager ; rien n'est tire au sort) =================
    voie_B = [(150.5, 452, 150.5, 468.5), (150.5, 468.5, 303, 468.5)]
    degager("T1", [(155, 440.5, 305, 440.5)], part=.5, pas=34)          # reglage mesure : environ la moitie des detours d'origine
    degager("T1", voie_B, part=.68, tout=True)
    reverbere(193.5, 436.5, CHAUD, 1, 150, .8)                              # la fleche passe droit ici
    retirer((211.6, 447.4), (208.7, 440.9), (212.3, 453.8), (249.9, 469.2), (249.6, 440.9))          # fentes laissees par le rangement (diagnostics/carte/impasses.py)
    abriter("T1", .65)          # moins de paquets dans la rue : des infectes attendent dans les pieces (terrain.abriter)
