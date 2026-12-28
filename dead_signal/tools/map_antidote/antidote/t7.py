"""Les vestiges de l'armee, de K7 a K8 : une route militaire qui serpente dans la foret, un convoi pris en embuscade ; au sud, tranchees et abris.
Zones, axes de A et de B : outils.TRONCONS["T7"].

Ce qui s'est passe. La colonne battait en retraite du pont vers la base (d'ouest en est). A K7 elle a fait halte et brule ses morts. Au virage, l'engin
de tete a saute ; le semi-remorque derriere lui s'est mis en portefeuille, les autres se sont tamponnes. Les infectes sont sortis du bois par le nord :
la section s'est mise en cercle dans la clairiere et y est morte. Les survivants ont fui par la traverse, au sud, vers les vieilles tranchees (B).

K7, repere : le bucher. Un tas de bois et de corps qui brule au milieu de la halte, seule grande lumiere orange de la rive nord, visible depuis le pont."""
import numpy as np
from antidote.outils import *
from antidote.terrain import abriter, degager

n, r, t, c, h, x_ = "normal", "sprinter", "tank", "spitter", "screamer", "exploder"
BRUN, PLANCHES = 1055, 21                                    # terre battue brune ; planches des tranchees


# ================= la foret, aussi pour K8 (t8.py) =================
def bruit(graine, maille):
    """Bruit doux entre -1 et 1 sur toute la carte, en cases : grille tiree au sort, interpolee."""
    g = np.random.RandomState(graine).uniform(-1, 1, (C.H // maille + 3, C.W // maille + 3)); y, x = np.mgrid[0:C.H, 0:C.W] / maille; j, i = y.astype(int), x.astype(int)
    u, v = x - i, y - j; u, v = u * u * (3 - 2 * u), v * v * (3 - 2 * v)
    return (g[j, i] * (1 - u) + g[j, i + 1] * u) * (1 - v) + (g[j + 1, i] * (1 - u) + g[j + 1, i + 1] * u) * v


def courbe(points, pas=.5):
    """Ligne souple par les points (Catmull-Rom), un point tous les pas cases environ."""
    p = [points[0], *points, points[-1]]; l = []
    for a, b, d, e in zip(p, p[1:], p[2:], p[3:]):
        m = max(1, int(C.hypot(d[0] - b[0], d[1] - b[1]) / pas))
        for k in range(m):
            s = k / m; l.append(tuple(.5 * (2 * b[i] + (d[i] - a[i]) * s + (2 * a[i] - 5 * b[i] + 4 * d[i] - e[i]) * s * s + (3 * b[i] - a[i] - 3 * d[i] + e[i]) * s ** 3) for i in (0, 1)))
    return l + [points[-1]]


def loin(ligne):
    """Distance de chaque case a une ligne de points serres."""
    y, x = np.mgrid[0:C.H, 0:C.W] + .5; d = np.full((C.H, C.W), 1e9)
    for a, b in ligne[::2]: d = np.minimum(d, (x - a) ** 2 + (y - b) ** 2)
    return np.sqrt(d)


def ovale(x, y, a, b): v, u = np.mgrid[0:C.H, 0:C.W] + .5; return np.hypot((u - x) / a, (v - y) / b)
def rect(x0, y0, x1, y1): m = np.zeros((C.H, C.W), bool); m[y0:y1 + 1, x0:x1 + 1] = True; return m


def voisin(m, dy, dx): p = np.pad(m, 1); return p[1 + dy:p.shape[0] - 1 + dy, 1 + dx:p.shape[1] - 1 + dx]
def grossir(m, k):
    for i in range(k):
        o = m.copy()
        for d in ((0, 1), (0, -1), (1, 0), (-1, 0)) + (((1, 1), (1, -1), (-1, 1), (-1, -1)) if i % 2 else ()): o |= voisin(m, *d)
        m = o
    return m


def raccord(zone, dessous, dessus, cote, coin, angle):
    """Bord du sol dessus peint sur les cases dessous qui le touchent : memes numeros et meme ordre que moteur.bordures."""
    m = zone & np.isin(C.sol, dessous); v = np.isin(C.sol, dessus); o = [voisin(v, *d) for d in ((-1, 0), (0, 1), (1, 0), (0, -1))]; s = C.sol.copy()
    for k, d in enumerate(((-1, -1), (-1, 1), (1, 1), (1, -1))): s[m & voisin(v, *d)] = angle + k
    for k in range(4): s[m & o[k]] = cote + k
    for k in range(4): s[m & o[k] & o[(k + 3) % 4]] = coin + k
    C.sol[:] = s


def peindre_herbe(zone):
    """Bords de l'herbe sur la terre, la chaussee et le trottoir."""
    raccord(zone, (137,), (HERBE,), 1439, 1443, 1435); raccord(zone, (1067, 13), (HERBE,), 1403, 1407, 1399); raccord(zone, (1306,), (HERBE,), 1475, 1479, 1471)


def foret(zone, ouvert, graine, garder=None):
    """Sous-bois autour des cases ouvertes : fourre bas au bord, haie qui arrete la vue plus loin, herbe par plaques. Rend la distance (0 a 6) au premier passage."""
    d = np.zeros((C.H, C.W), int); m = ouvert
    for k in range(6): m2 = grossir(m, 1) if k % 2 else grossir(m, 2) if k == 0 else grossir(m, 1); d[m2 & ~m] = k + 1; m = m2
    d[~m] = 7; g = bruit(graine, 5); bois_ = zone & ~ouvert & ~(garder if garder is not None else np.zeros_like(zone))
    C.sol[bois_] = TERRE; C.mur[bois_] = 0; C.mur[bois_ & (d == 1)] = FOURRE; C.mur[bois_ & (d == 2) & (g > .1)] = FOURRE; C.mur[bois_ & (d == 3)] = HAIE; C.mur[bois_ & (d == 4) & (g > 0)] = HAIE; C.mur[147:150][C.mur[147:150] == HAIE] = FOURRE; C.mur[bois_ & (d == 5) & (g < -.35)] = FOURRE
    C.sol[bois_ & (bruit(graine + 1, 6) > .3)] = HERBE
    return d


def futaie(zone, d, nombre, pas=3.6, graine=0, sauf=lambda x, y: False):
    """Cimes au-dessus du sous-bois, serrees comme sur les cartes du jeu ; elles s'effacent quand le joueur passe dessous (map_decor_fade)."""
    ys, xs = np.nonzero(zone & (d >= 2)); poses = []; k = 0; T_ = bruit(graine + 7, 14)
    while len(poses) < nombre and k < nombre * 60:
        k += 1; i = R.randrange(len(xs)); x, y = xs[i] + R.random(), ys[i] + R.random()
        g = 3 if d[int(y), int(x)] >= 3 and R.random() < .55 else R.choice((1, 1, 2)); e = {3: 1.25, 1: 1, 2: .8}[g] * pas
        teinte = R.choice((2, 3, 3, 4) if T_[int(y), int(x)] > 0 else (4, 4, 1, 3)); q = "tree_%d_%d" % (g, teinte); w, b = (v / 32 + .01 for v in C.dim[q])
        if not (zone[int(y - b), int(x - w)] and zone[int(y), int(x)]) or sauf(x, y) or any((x - a) ** 2 + (y - b) ** 2 < ((e + f) / 2) ** 2 for a, b, f in poses): continue
        poses.append((x, y, e)); C.pose(q, x, y, R.uniform(0, 4), "map_decor_fade")
    return poses


def taillis(ouvert, d, m, zone):
    """Buissons et bois mort sur la lisiere, cote passage : simple decor, on marche a cote."""
    ys, xs = np.nonzero(zone & (d == 1) & np.roll(zone, (2, 2), (0, 1)))
    for _ in range(m):
        i = R.randrange(len(xs)); C.pose(R.choice(BUISSONS + ["bush", "bush2"]), xs[i] + R.random(), ys[i] + R.random(), R.uniform(0, 4), "map_decor")


# ================= trace de la route et du sentier, de K7 a K8 =================
ROUTE_T7 = courbe([(200, 199), (200, 181), (202, 174), (208, 169.5), (218, 167.5), (232, 168), (246, 169.5), (260, 169), (272, 166.5), (286, 164.5), (300, 165), (314, 167.5), (328, 168), (341, 166), (351, 163.4), (357.6, 157), (360, 149), (360, 146)])
SENTIER_T7 = courbe([(208, 174), (217, 180), (227, 185)]); SENTIER_E = courbe([(338, 184.6), (343, 180), (351, 172)])
def yc(x): return min(ROUTE_T7, key=lambda p: abs(p[0] - x) + (50 if p[1] > 175 else 0))[1]
D_ROUTE = loin(ROUTE_T7); B1, B2 = bruit(71, 6), bruit(72, 4)
CHAUSSEE = (D_ROUTE < 4.9) & ~rect(0, 200, 499, 499)
BAS_COTE = D_ROUTE < 7.6 + 1.9 * B1 + .8 * B2
CLAIRIERES = (ovale(195, 175, 20.5, 19) < 1 + .12 * B1 + .07 * B2) | (ovale(185, 190, 11, 9) < 1) | (ovale(207, 189, 10, 9.5) < 1) | (ovale(246, 157, 14.5, 7.4) < 1 + .13 * B1 + .08 * B2) | (ovale(306, 158, 11, 6.6) < 1 + .15 * B1 + .08 * B2) | (ovale(328, 175, 8, 4) < 1 + .2 * B2) | (ovale(360, 169, 17.4, 21.6) < 1 + .1 * B1 + .08 * B2) | rect(345, 150, 356, 158)
QUAI = rect(174, 195, 216, 199); SENTE = (loin(SENTIER_T7) < 2.6 + .7 * B2) | (loin(SENTIER_E) < 2.6 + .7 * B2)
TRAVERSE = rect(277, 168, 283, 189) & (ovale(280, 178, 3.6, 14) < 1.05 + .1 * B2)
SOL_LIBRE = (CHAUSSEE | BAS_COTE | CLAIRIERES | QUAI | SENTE | TRAVERSE) & ~rect(0, 0, 499, 149) & ~rect(0, 198, 172, 199) & ~rect(395, 0, 499, 499) | rect(352, 146, 368, 152)
# tranchees : boyaux de 4 a 5 cases en creneaux, revetus de planches ; entre eux, les abris (rectangles, murs compris)
BOYAUX = [(226, 183, 238, 187), (234, 183, 238, 191), (234, 188, 247, 191), (243, 184, 247, 191), (243, 184, 256, 188), (270, 185, 288, 189), (285, 183, 289, 189), (285, 183, 303, 187), (316, 184, 329, 188)]
ABRIS = {"secours": (256, 181, 270, 192), "pc": (288, 190, 301, 196), "soute": (303, 180, 316, 191), "cabane": (329, 180, 338, 190)}
BOYAU, ABRI = (sum(rect(*b) for b in l) > 0 for l in (BOYAUX, ABRIS.values()))
LISIERE_A = grossir(CHAUSSEE | BAS_COTE | CLAIRIERES | QUAI, 4)                                                          # au moins 4 cases de bois entre la route et les tranchees
TERRASSE = grossir(BOYAU | ABRI, 3) & ~SOL_LIBRE & ~LISIERE_A & rect(218, 175, 342, 196)                                 # deblais autour des tranchees : terre nue, souches, barbeles
OUVERT_BOIS = SOL_LIBRE | TERRASSE; INFIRMERIE = rect(204, 155, 215, 163)


def lampadaire(x, cote, coul=CHAUD, R_=190, force=1.0, clignote=False):
    """Au bord de la route qui serpente ; cote = -1 au nord, 1 au sud."""
    reverbere(x, yc(x) + 6.3 * cote, coul, 1 if cote < 0 else 3, R_, force, clignote)


with troncon("T7") as T:
    zone = rect(150, 147, 342, 199)
    # ================= sols et bois =================
    C.mur[zone] = 0; C.sol[zone] = TERRE; d = foret(zone, OUVERT_BOIS, 73, BOYAU | ABRI | INFIRMERIE); C.mur[INFIRMERIE] = 0; ouvert = OUVERT_BOIS & zone
    C.sol[ouvert] = TERRE; C.sol[ouvert & ~TERRASSE & (bruit(75, 5) > .42) & (D_ROUTE > 6)] = HERBE; C.sol[TERRASSE & zone] = BRUN
    C.sol[zone & QUAI] = DALLE; C.sol[zone & CHAUSSEE] = ROUTE[0]
    for x in range(222, 342):                                                                                             # pointilles, la ou la route file a plat
        if x % 9 < 5 and abs(yc(x - 3) - yc(x + 3)) < .5: C.sol[int(yc(x)), x] = LIGNE_H
    for y in range(182, 200):
        if y % 9 < 5: C.sol[y, 200] = LIGNE_V
    C.tapis(218, 198, 342, 199, DALLE); C.mur[198:200, 218:343] = 0; C.ligne(217, 197, 342, 197, FOURRE); C.ligne(217, 195, 217, 199, FOURRE)
    # la mine : la chaussee a saute devant l'engin de tete
    tache(262.6, 168.4, 3, 2.4, TERRE)
    # tranchees : murs de planches (muret du jeu), sol de caillebotis
    bord = grossir(BOYAU, 2) & ~BOYAU & zone & ~ABRI & ~SOL_LIBRE
    C.mur[bord] = MURET; C.sol[bord] = BRUN; C.mur[BOYAU] = 0; C.sol[BOYAU] = PLANCHES
    C.piece(*ABRIS["secours"], BETON, 75); C.piece(*ABRIS["pc"], BETON, PLANCHES); C.piece(*ABRIS["soute"], BETON, 75); C.piece(*ABRIS["cabane"], BRIQUE, PLANCHES)
    C.trou(256, 185, 256, 187); C.trou(270, 186, 270, 188); C.ligne(263, 181, 263, 188, BETON)                             # poste de secours : deux salles, on tourne au sud
    C.trou(293, 188, 295, 190); C.tapis(293, 188, 295, 190, PLANCHES)                                                       # poste de commandement, au sud du boyau
    C.trou(303, 184, 303, 186); C.trou(316, 185, 316, 187); C.ligne(309, 183, 309, 191, BETON); C.trou(309, 188, 309, 190)  # soute a munitions
    C.porte(329, 186, "v"); C.trou(338, 183, 338, 185); C.tapis(338, 183, 339, 185, PLANCHES); C.ligne(332, 190, 335, 190, VITREC); C.ligne(332, 180, 334, 180, VITREC)      # cabane du garde forestier
    peindre_herbe(zone); raccord(zone & ~BOYAU, (137,), (BRUN,), 142, 146, 138)

    # ================= K7 : la halte et son bucher =================
    for q, x, y, a in (("Pile_wood_big_3", 186.4, 172.6, .2), ("Pile_wood_big_4", 188.8, 171.6, 1.3), ("Pile_wood_big_3", 187.6, 174.2, 2.4), ("Pile_wood_big_4", 186.2, 170.4, .7)): C.pose(q, x, y, a, "map_obstacle")
    for q, x, y, a in (("ped1", 186.8, 171.4, .3), ("ped3", 188.4, 172.8, 1.4), ("ped2", 187, 173.8, 2.6), ("merc", 188, 170.6, 3.3)): corps(x, y, q, rot=a)
    C.feu(187.6, 172.4, 300); C.feu(184.4, 172.8, 120); C.feu(190.8, 170.2, 120)
    C.semer(["Dirt_dump_1", "Dirt_dump_2", "Dirt_dump_3"], 183, 168, 192, 177, 7, 0); C.semer(["Pile_wood_small_%d" % i for i in range(1, 9)], 182, 166, 194, 178, 7, 4, "map_decor")
    # les abris de toile verte et leurs caisses, en arc derriere le feu
    for x, y, a in ((180.4, 164.6, 1.32), (188.4, 159.8, 1.9), (197.4, 158.8, .06)): C.pose("Container_small_1_thin_g", x, y, a)
    for x, y, a, k in ((184.2, 162, .5, 1), (193.4, 162.2, .1, 2), (201.4, 161.4, 1.1, 1)): A.caisse(C, x, y, a, k)
    C.pose("Table_wood_4x2_1", 193.6, 166, .1); C.pose("radio_1", 193.2, 166, .1, "map_decor"); C.pose("Chair_fell", 195.6, 167.6, 1.2, "map_decor"); C.pose("Generator_1", 178.4, 171.6, 1.04)
    # infirmerie de campagne : le coin calme
    C.piece(204, 155, 215, 163, BRIQUE2, 932); C.porte(208, 163, "h", "Door_metal_1"); C.ligne(211, 163, 213, 163, VITREC); C.ligne(204, 158, 204, 160, VITRE)
    for x, q in ((206.2, "bed_7"), (209.2, "bed_single_1"), (212.6, "bed_7")): C.pose(q, x, 158.2)
    C.coin("big_locker_white_1", 210.4, 156.1); C.coin("Sink_3", 207.2, 156.1); C.pose("table_office_25", 212.6, 161.4); C.lampe(209.5, 159.4, "lights_2_cold", 150, FROID, 0, .9)
    mort(210.8, 160.4, "truck", (soin,), (soin,), pose="3_8", rot=.4)
    # ils tenaient le pont et l'ecluse : tout regarde le canal
    nid(210.4, 190.4); nid(189.4, 190.8, .12); A.rangee(C, A.barbeles, 209, 196.4, 3); A.rangee(C, A.barbeles, 186, 196.4, 3)
    for x, y, a in ((196.8, 195.6, .1), (203.2, 194.8, -.2), (180.6, 197, .15)): A.barbeles_tombes(C, x, y, a)
    A.herisson(C, 194, 193.4, .3); A.herisson(C, 206.4, 192.8, .8); A.blinde(C, 210.6, 180.6, .1); A.camion(C, 178.4, 179.6, .06)
    mort(211.6, 189, "merc", (cal12, 6), rot=2.1); mort(188.4, 188.8, "merc", (cal556, 15), rot=1.9); mort(192.6, 178.4, "merc", (neuf, 12), rot=.8)
    C.semer(["casing_556_3_1", "casing_762_1_1"], 186, 187, 214, 192, 12, 0); C.semer(SANG, 180, 164, 214, 194, 12, 0); debris(178, 164, 214, 192, 10)

    # ================= A : la queue du convoi, tamponnee =================
    A.blinde(C, 226, 170.6, 3.02); A.camion(C, 236.8, 171, 2.88); verre(231.4, 171.4, 4); C.semer(TACHES, 222, 167, 242, 174, 5, 0)
    A.caisse(C, 229.4, 173.8, .7, 1); A.caisse(C, 243.4, 174.4, 1.8, 2)                                                   # tombees du camion au choc
    mort(233.4, 166.8, "truck", (neuf, 9)); mort(222.6, 163.4, "merc", (soin,), (cal556, 9))
    # --- le semi-remorque en portefeuille : le tracteur dans les arbres, la remorque en travers ---
    A.camion(C, 252.6, 173, .35); C.pose("Container_small_1_g", 250.8, 167.4, .13); C.pose("tire_6", 256.6, 171.6, .4); C.semer(TACHES, 246, 164, 258, 176, 4, 0)
    # --- le cercle de defense : sacs, caisses et corps, les tetes vers le dehors ; ils tiraient vers le bois, au nord ---
    X, Y = 245.6, 155.6
    for a in (42, 74, 106, 138, 222, 254, 286, 318): A.sacs(C, X + 5.3 * C.cos(a * C.pi / 180), Y + 5.3 * C.sin(a * C.pi / 180), a / 90 + 1)
    A.mitrailleuse(C, X - .2, Y - 3.9, 2); A.caisse(C, X + 1.1, Y + .2, .3, 2); A.caisse(C, X - 1.5, Y - .3, 1.2, 1)
    for a, butin in ((255, ((cal556, 12),)), (305, ((G36,), (cal556, 9))), (20, ((soin,),)), (75, ((cal556, 12),)), (135, ((neuf, 9),)), (185, ((cal12, 5),)), (222, ((soin,), (cal556, 9)))):
        mort(X + 3.5 * C.cos(a * C.pi / 180), Y + 3.4 * C.sin(a * C.pi / 180), "bodyg" if a == 185 else "merc", *butin, pose=R.choice(("1_15", "3_8", "2_13")), rot=a / 90 - 1)
    A.rangee(C, A.barbeles, 239, 150.6, 2, .06); A.barbeles_tombes(C, 246.4, 150.4, -.1); A.barbeles_tombes(C, 250.6, 151.2, .3); A.barbeles_tombes(C, 236.6, 153.6, .8)
    C.semer(["casing_556_3_1", "casing_556_3_2", "casing_762_1_1"], 241, 151, 250, 160, 18, 0); C.semer(SANG, 236, 150, 257, 163, 16, 0)
    # --- l'engin de tete a saute ---
    A.blinde_epave(C, 267.6, 167.6, 2.62); C.feu(271.6, 164.4, 170); C.semer(["Dirt_dump_1", "Dirt_dump_2", "Dirt_dump_3"], 258, 164, 267, 173, 8, 0); C.semer(["tire_2", "tire_4", "street_slate_1"], 259, 162, 274, 175, 3, 8, "map_decor")
    mort(261.4, 163.4, "merc", (cal556, 12), (neuf, 7), rot=1.2)
    # --- la traverse : le sang et les sacs montrent par ou les derniers ont fui ---
    A.camion(C, 289, 158.6, 2.6); A.caisse(C, 284.6, 162.6, .4, 2)
    for k in range(9): C.pose(R.choice(SANG), 279.4 + R.uniform(-1, 1), 169 + k * 2.1, R.uniform(0, 4))
    for q, x, y in (("Backpack_3", 278.6, 174.2), ("Backpack_10", 281.4, 180.6), ("Clothes_17", 278.8, 183)): C.pose(q, x, y, R.uniform(0, 4), "map_decor")
    # --- halte des blesses : l'endroit calme du milieu ---
    A.camion(C, 315.2, 155.6, 1.06); A.camion(C, 309, 169.8, 2.52); verre(303.6, 173, 3); C.feu(301.4, 158.6, 170); C.pose("Table_wood_4x2_2", 299.4, 155.2, .1)
    for x, y, q, a in ((303.6, 154.4, "mattress_single_10", .1), (306, 154.2, "mattress_single_3", -.08), (308.4, 154.6, "mattress_single_14", .05)): C.pose(q, x, y, a, "map_decor")
    mort(306, 154.6, "merc", (soin,), (cal556, 12), pose="3_8", rot=0); mort(300.8, 161.4, "truck", (soin,), (neuf, 12)); C.semer(["Bandages_1"] if "Bandages_1" in C.cat["map_decor"] else PAPIERS, 299, 153, 310, 160, 6, 0); C.semer(SANG, 299, 153, 312, 162, 7, 0)
    # --- la tete du convoi, arretee par le poste avance de la base ---
    A.char(C, 324.6, 163.8, 3.14); A.herisson(C, 333, 162, .3); A.herisson(C, 332.4, 172.6, .7)
    A.sacs(C, 337.6, 160.2, 1); A.sacs(C, 337.4, 163.1, 1.05); nid(339.4, 172.4, 1); A.barbeles_tombes(C, 335.4, 166.4, 1.1); A.barbeles_tombes(C, 336, 169, .9); A.barbeles(C, 334.4, 175.4, 1)
    mort(339.4, 162, "merc", (cal556, 12), rot=1); mort(330.6, 170.4, "merc", (cal12, 6), (soin,), rot=2.4); mort(340.6, 174.6, "bodyg", (cal762, 12), rot=.7)
    C.semer(SANG, 316, 160, 341, 175, 10, 0); C.semer(["casing_762_1_1", "casing_556_3_1"], 336, 160, 342, 175, 8, 0); debris(218, 160, 340, 174, 16)

    # ================= B : tranchees, abris, sentier =================
    for x, y, a in ((229, 181.6, 0), (232, 181.6, 0), (241, 193, 0), (244.4, 193, 0), (250, 182.6, 0), (253, 182.6, 0), (274, 183.6, 0), (292, 181.6, 0), (298.6, 181.6, 0), (276, 190.8, 0), (320, 182.6, 0), (323, 182.6, 0)): A.sacs(C, x, y, a)
    for x, y, a in ((230, 179.8, .04), (233.4, 180.2, .1), (241.4, 182.6, .5), (251.6, 180.4, .1), (273.4, 181.4, -.2), (274.4, 193.4, .1), (277.6, 193.2, -.05), (320.4, 180.4, .1)): (A.barbeles if R.random() < .5 else A.barbeles_tombes)(C, x, y, a)
    A.mitrailleuse(C, 236.2, 185, 2); A.caisse(C, 240.6, 191.4, 0, 1); C.pose("wooden_ladder_1", 246.6, 184.6, 1, "map_decor"); A.caisse(C, 286.4, 184.2, 0, 2); C.pose("wooden_box_10", 299, 183.8, 0); A.caisse(C, 318, 184.8, 0, 1); C.feu(275, 186.2, 120)
    C.semer(["Pile_wood_small_%d" % i for i in range(1, 9)] + ["Dirt_dump_2", "Dirt_dump_3"], 220, 178, 342, 196, 26, 0, eviter=lambda x, y: BOYAU[int(y), int(x)] or ABRI[int(y), int(x)] or not TERRASSE[int(y), int(x)])
    # poste de secours enterre
    for x, y, q in ((261.6, 184.1, "bed_7"), (265.4, 184.1, "bed_single_1")): C.pose(q, x, y)
    C.coin("big_locker_white_1", 257.2, 182.1, 0); C.coin("shelves_1", 267.2, 190.7); C.pose("table_office_25", 268.2, 183.2); C.pose("bucket_hospital", 260.4, 188.6, 0, "map_decor"); C.pose("mattress_single_14", 258.4, 188.8, 1, "map_decor")
    # poste de commandement de la section
    C.pose("table_office_9", 297.4, 193); C.pose("radio_3", 296.6, 193, 0, "map_decor"); C.pose("Laptop_1", 298.4, 192.9, 0, "map_decor"); C.coin("locker_1", 289.2, 191.2); C.coin("shelves_12", 289.2, 194.6); C.pose("bed_single_1", 299.8, 193.6)
    # soute a munitions : elle a brule d'un cote
    C.coin("wooden_box_3", 304.2, 181.2); C.coin("wooden_box_10", 304.2, 190, 0); C.coin("Warehouse_shelves_9", 310.6, 181.2); A.caisse(C, 314.2, 190.1, 0, 1); A.caisse(C, 311, 184.4, 1, 2); C.pose("barrel_4", 315.2, 183.6, 0)
    # cabane du garde
    C.pose("bed_9", 334.4, 183.2, 0); C.coin("Kitchen_stove_8", 335.2, 188.2, 2); C.pose("Table_wood_2x2_1", 331.6, 182.2, 0); C.pose("Chair_fell", 332.8, 184.4, .7, "map_decor"); C.coin("log_holder_2", 330.1, 188.6)
    mort(231, 185.6, "merc", (cal556, 9), rot=1.1); mort(245.2, 189.6, "merc", (soin,), (cal12, 5), rot=2); mort(265.4, 187, "truck", (soin,), (soin,), pose="3_8"); mort(260.2, 186.6, "merc", (neuf, 12)); mort(295, 194.4, "bodyg", (FAMAS,), (cal556, 15), rot=1)
    mort(281, 187.2, "merc", (cal556, 9), rot=.2); mort(306, 187.8, "merc", (cal12, 8), (cal762, 12)); mort(323.6, 186.4, "merc", (cal556, 12), rot=1.3); mort(331.8, 187.6, "truck", (soin,), (cal12, 6)); mort(219.4, 180.6, "merc", (neuf, 9), rot=.6)
    for a in ((227, 184, 255, 190), (257, 182, 269, 191), (271, 184, 302, 188), (304, 181, 315, 190), (330, 181, 337, 189)): debris(*a, 5); C.semer(SANG, *a, 4, 0)

    # ================= lumieres : la file de lampadaires suit la route ; presque rien dans les tranchees =================
    for y in (184, 196): reverbere(206.6, y, CHAUD, 2)
    for i, x in enumerate((213, 225, 237.6, 250, 262, 274, 286, 298, 310, 322, 334)): lampadaire(x, -1 if i % 2 == 0 else 1, clignote=x in (262, 322))
    for x, y, q, coul, f, k in ((260, 187, 110, FROID, .7, 1), (267, 188, 100, ROUGE, .7, 0), (294.6, 193, 110, CHAUD, .8, 0), (306, 184, 100, FROID, .6, 1), (313, 187, 100, ROUGE, .8, 0), (333.6, 185.4, 110, CHAUD, .8, 1), (238, 186, 90, CHAUD, .5, 1)): C.lampe(x, y, "lights_2_cold", q, coul, 0, f, bool(k))

    # ================= infectes : 30, par groupes ; rien avant x = 232 (le calme de K7), rien autour de la halte des blesses =================
    for x, y, q in ((239, 163.4, [n, n, r]), (255.6, 157, [n, n, x_, c]), (272.6, 170, [n, r]), (284.4, 168, [n, n, h, r]), (325, 171.6, [t, n, n]), (338.6, 167.6, [r, x_])): C.groupe(x, y, q)
    for x, y, q in ((240.6, 189.6, [n, r]), (260.4, 189.6, [n, c]), (290, 185.4, [r, h]), (312.4, 187, [n, x_]), (334.6, 187, [n]), (339.6, 183, [c, r])): C.groupe(x, y, q, 1.4)

    # ================= cimes et buissons, en dernier : ils s'ecartent des lampes =================
    futaie(zone & ~INFIRMERIE, d, 215, sauf=lambda x, y: INFIRMERIE[int(y) - 3:int(y) + 4, int(x) - 3:int(x) + 4].any()); taillis(OUVERT_BOIS, d, 46, zone)
    bois(222, 193, 326, 196, 4, MORTS_BOIS[2:], eviter=lambda x, y: not TERRASSE[int(y), int(x)] or BOYAU[int(y) - 2:int(y) + 3, int(x) - 2:int(x) + 3].any() or ABRI[int(y) - 3:int(y) + 3, int(x) - 4:int(x) + 5].any())

    # ================= faux passages bouches ou ouverts, et un mort au fond des culs-de-sac gardes (en dernier : les tirages d'avant ne bougent pas) =================
    R.seed("impasses T7")
    C.trou(213, 180, 216, 184)                                                                                              # a droite du blinde : un vrai passage
    A.sacs(C, 215.7, 192.4, 1)                                                                                              # le nid est ferme jusqu'au bois
    A.sacs(C, 188.6, 194.9); A.sacs(C, 192.2, 195.1, .08)                                                                   # plus de boyau entre le nid et les barbeles
    A.sacs(C, 337.6, 157.6, 1)                                                                                              # le barrage va jusqu'a la lisiere
    mort(329.6, 192.0, "ped3", (POMPE,), (cal12, 8), (soin,), rot=1)     # le garde forestier, derriere sa cabane
    mort(214.6, 197.6, "merc", (soin,), (cal556, 12), rot=.4)            # le bout du quai de K7
    mort(225.8, 175.0, "merc", (soin,), (neuf, 12), rot=2.3)             # tombe derriere la queue du convoi
    mort(246.0, 175.6, "truck", (cal12, 8), (soin,), rot=1.6)            # derriere le semi-remorque
    reverbere(248.4, 162.6, CHAUD, 1, 150, .8)                            # la lampe de la section en cercle : plus de trou noir sur la route

    # ================= la voie libre : A puis B, on avance droit (terrain.degager ; rien n'est tire au sort) =================
    voie_B = [(240, 188.5, 342, 188.5)]
    degager("T7", [(240, 168.5, 342, 168.5)], part=.52)
    degager("T7", voie_B, part=.52)
    abriter("T7", .45)          # moins de paquets dans la rue : des infectes attendent dans les pieces (terrain.abriter)
