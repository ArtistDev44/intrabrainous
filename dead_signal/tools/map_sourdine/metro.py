#!/usr/bin/env python3
"""SOURDINE : les briques du métro (bouche, hall, quai, rame, tunnel, local technique, sortie), pour moteur.Carte.

Chaque brique prend la carte et son coin haut gauche (x, y) en cases, et pose tout : sols, murs, objets,
lumières, collisions. Le trajet va d'ouest en est. Les sols, murs, meubles, escaliers, lampes et sons sont
ceux du jeu, nommés par identifiant (relevés sur la mission METRO du Workshop, qui n'emploie qu'eux) ;
les images ds_metro_* viennent de tools/generate_metro_art.py.

Raccords (cases, depuis le coin de la brique) :
  bouche 18 x 20   sort à l'est par les rangs 8 à 12
  hall   26 x 20   entre à l'ouest rangs 8 à 12, sort à l'est rangs 5 à 9
  quai   60 x 20   entre à l'ouest rangs 5 à 9 ; voie aux rangs 13 à 18, ouverte à l'est
  tunnel 40 x 8    voie aux rangs 1 à 6 (se pose à y_quai + 12) ; au nord, deux portes vers le local
  local  20 x 10   se pose à y_tunnel - 9 : son mur sud est le mur nord du tunnel
  sortie 18 x 20   son bas s'ouvre sur la voie (se pose à y_tunnel - 20)

Usage : python3 metro.py [--image]   construit la carte d'essai, vérifie le trajet et, avec --image,
écrit campagne/maquettes/metro.png. N'écrit dans aucune carte livrée (la carte d'essai est jetable)."""
import math
import os
import re
import sys

sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
from moteur import Carte, RACINE  # noqa: E402
from audit import Terrain  # noqa: E402
from passages import RAYON  # noqa: E402  (rayon du corps du joueur, px)

MOD = os.path.join(RACINE, "dead_signal", "files")
BETON, BRIQUE, MURET, VITRE = 3, 12, 6, 10
BALLAST, BORDURE, QUAI, AZULEJO, NEZ = 1067, 74, 1306, 1305, 73
ROUTE, TROTTOIR, DALLE, BLANC, TECH, BUREAU = [1068] * 6 + [926] * 2, [1306] * 5 + [1319], 1333, 932, 922, 893
FROID, CHAUD, ROUGE, VERT = (176, 192, 214), (228, 176, 104), (224, 74, 58), (134, 196, 150)
PAPIERS = ["Paper_%d" % i for i in range(1, 7)]
SANG = ["death_1_blood_%d" % i for i in (1, 2, 3, 5, 8, 9, 10)]
SACS = ["Trash_bag_%d" % i for i in (1, 2, 3, 5, 6, 7)]


def _lire(*chemin):
    with open(os.path.join(MOD, *chemin), encoding="utf-8") as f:
        return f.read()


IMAGES = {m[1]: (int(m[2]), int(m[3])) for m in re.finditer(r"^(\S+) = \d+ \d+ (\d+) (\d+)$", _lire("textures", "world", "ds_metro.txt"), re.M)}
BOITES = {m[1]: (int(m[2]), int(m[3])) for m in re.finditer(r"^\t\['(ds_metro_\w+)'\] = \{ (\d+), (\d+) \},$", _lire("scripts", "world_art.lua"), re.M)}


# ---------------- les images du mod ----------------
def image(C, quad, x, y, rot=0, depth=30, hauteur=35):
    """Image sans collision, centrée en (x, y) cases ; rot en quarts de tour (sens des aiguilles)."""
    w, h = IMAGES[quad]
    return C.brut("map_decor", quad=quad, x=x * 16 - w / 2, y=y * 16 - h / 2, angle=rot * math.pi / 2, depth=depth, virtualHeight=hauteur)


def obstacle(C, quad, x, y, rot=0, hauteur=90, depth=40):
    """Bloque le passage et les balles ; la vue aussi au-delà de 190 (un homme debout)."""
    w, h = BOITES[quad]
    a = rot * math.pi / 2
    C.obst.append((x * 16, y * 16, w, h, a, quad))
    return C.brut("map_obstacle", quad=quad, x=x * 16 - w / 2, y=y * 16 - h / 2, w=w, h=h, angle=a, depth=depth, virtualHeight=hauteur)


def barriere(C, px, py, w, h, classe="invisible_wall_seethrough"):
    """Collision invisible, en PIXELS (coin haut gauche) : on voit et on tire par-dessus."""
    C.obst.append((px + w / 2, py + h / 2, w, h, 0, "barriere"))
    C.brut(classe, x=px, y=py, w=w, h=h, virtualHeight=1)


def lampe(C, x, y, coul=FROID, R=150, force=.8, genre="lights_2_cold", rot=0, clignote=False):
    C.lampe(x, y, genre, R, coul, rot, force, clignote)


def _meuble(C, quad, x, y, rot=0):
    C.pose(quad, x, y, rot, "map_obstacle")


def _semer(C, quads, x0, y0, x1, y1, n):
    """Débris à plat, posés seulement sur des cases libres. Toujours en décor : sans classe nommée, le moteur
    ferait des sacs poubelle des obstacles, qui bouchent la voie."""
    for _ in range(n):
        x, y = C.rng.uniform(x0, x1), C.rng.uniform(y0, y1)
        if C.libre(x, y, 4):
            q = C.rng.choice(quads)
            C.pose(q, x, y, C.rng.uniform(0, 4), next(c for c in ("map_decal", "map_decor") if q in C.cat[c]))


def _bagages(C, *places):
    for x, y in places:
        image(C, "ds_metro_suitcase_%d" % C.rng.randint(1, 3), x, y, C.rng.uniform(0, 4), depth=25, hauteur=20)


def _corps(C, x, y, qui="merc", balles=0):
    """Un mort, son sang et, juste à côté, ce qu'il portait."""
    for _ in range(2):
        C.pose(C.rng.choice(SANG), x + C.rng.uniform(-.6, .6), y + C.rng.uniform(-.6, .6), C.rng.uniform(0, 4))
    q = "%s_death_1_15" % qui
    w, h = C.dim[q]
    C.brut("map_decor", quad=q, x=x * 16 - w / 2, y=y * 16 - h / 2, angle=C.rng.uniform(0, 6.28), depth=20, virtualHeight=15)
    C.morts.append((x, y, qui))
    if balles:
        C.pose("9x19mm_box", x + 1.2, y + .3, C.rng.uniform(0, 4), "ammo_pickup", ammoID="9x19MM", ammoAmount=balles)


def _voie(C, x0, x1, y):
    """Six rangs de voie à partir de y : bordures, ballast sombre, traverses et rails du mod."""
    C.tapis(x0, y, x1, y + 5, BALLAST)
    C.tapis(x0, y, x1, y, BORDURE)
    C.tapis(x0, y + 5, x1, y + 5, BORDURE)
    for x in range(x0, x1 - 1, 3):
        image(C, "ds_metro_rail", x + 1.5, y + 3, 1, depth=5, hauteur=2)


def _marches(C, x, y, n, rot=1):
    """Volées d'escalier en décor plat (sans collision), centrées en (x, y)."""
    for i in range(n):
        X, Y = (x + 2.5 * i, y) if rot % 2 else (x, y - 2.5 * i)
        C.brut("map_decor", quad="staircase_48_1", x=X * 16 - 20, y=Y * 16 - 24, angle=rot * math.pi / 2, depth=5, virtualHeight=2)


# ---------------- les briques ----------------
def bouche(C, x, y):
    """La rue et la bouche de métro : parapets, mât au M, marches qui descendent vers l'est."""
    C.piece(x, y, x + 18, y + 19, BETON, TROTTOIR, toit=False)
    C.tapis(x + 1, y + 1, x + 4, y + 18, ROUTE)
    C.ligne(x + 7, y + 7, x + 18, y + 7, MURET)
    C.ligne(x + 7, y + 13, x + 18, y + 13, MURET)
    C.piece(x + 12, y + 7, x + 18, y + 13, BETON, DALLE)        # la trémie couverte : on est dessous
    C.trou(x + 12, y + 8, x + 12, y + 12)
    C.trou(x + 18, y + 8, x + 18, y + 12)
    _marches(C, x + 9, y + 10, 4)
    image(C, "ds_metro_totem", x + 6, y + 6, depth=60, hauteur=200)
    image(C, "ds_metro_sign_name", x + 9.5, y + 14.6, depth=45)
    _meuble(C, "Trash_can_1_empty", x + 9, y + 2.2)
    _meuble(C, "chair_waiting_room", x + 13, y + 2.2)
    for bx, by, r in ((7, 17, .15), (14.5, 4.5, 1.1)):
        _meuble(C, "roadblock_6", x + bx, y + by, r)
    _bagages(C, (x + 7.6, y + 9), (x + 6.4, y + 11.6), (x + 8, y + 15.6), (x + 5.5, y + 4))
    _corps(C, x + 6.5, y + 9.6, balles=8)
    _semer(C, PAPIERS + SACS, x + 2, y + 2, x + 11, y + 18, 16)
    lampe(C, x + 5.5, y + 5, CHAUD, 150, .7, "lights_2_warm")
    lampe(C, x + 15, y + 8.6, FROID, 90, .6, clignote=True)


def hall(C, x, y):
    """La salle des billets : une ligne de tourniquets dont une seule allée reste ouverte en son milieu,
    le guichet (passage secondaire : on le traverse par ses deux portes) et le plan de ligne."""
    C.piece(x, y, x + 26, y + 19, BETON, BLANC)
    C.trou(x, y + 8, x, y + 12)
    C.trou(x + 26, y + 5, x + 26, y + 9)
    # la ligne de tourniquets, un caisson toutes les deux cases
    TX = x + 14
    # hauteurs en pixels depuis le haut du hall : les caissons fermés se touchent (2 px), l'allée ouverte fait 42 px
    for py, ferme in ((57, True), (89, True), (116, False), (179, True), (211, True)):
        obstacle(C, "ds_metro_turnstile_2" if ferme else "ds_metro_turnstile_1", TX, y + py / 16, hauteur=60)
    barriere(C, TX * 16 - 15, (y + 1) * 16, 30, 26)                 # grille entre le mur et le premier caisson
    # guichet vitré au sud, qui contourne la ligne : une porte de chaque côté
    C.ligne(TX - 5, y + 14, TX + 5, y + 14, BETON)
    C.piece(TX - 5, y + 14, TX + 5, y + 19, BETON, BUREAU)
    C.ligne(TX - 2, y + 14, TX + 2, y + 14, VITRE)
    C.porte(TX - 5, y + 16, "v", "Door_metal_2")
    C.porte(TX + 5, y + 16, "v", "Door_metal_2")
    _meuble(C, "cash_desk_metal_2", TX, y + 15.6)
    C.pose("9x19mm_box", TX + 2.5, y + 17.6, .3, "ammo_pickup", ammoID="9x19MM", ammoAmount=12)
    C.pose("Bandages_2", TX - 2.5, y + 17.8, 1.2, "bandage")
    lampe(C, TX, y + 17, CHAUD, 90, .7, "lights_1_warm")
    # plan, automates, bancs, nom de la station
    obstacle(C, "ds_metro_map", x + 6, y + 1.9, hauteur=120)
    for i, q in enumerate(("vending_machine_nice1", "vending_machine_nice2", "vending_machine_nice1")):
        C.pose(q, x + 18.5 + i * 2.3, y + 1.6, 0, "vending_machine")
    for bx in (2.2, 4.4, 6.6):                                   # pas devant la porte du guichet
        _meuble(C, "chair_waiting_room", x + bx, y + 17.8, 2)
    image(C, "ds_metro_sign_name", x + 22, y + 17.6, depth=45)
    image(C, "ds_metro_sign_exit", x + 23.5, y + 7, depth=45)
    _meuble(C, "Trash_can_1", x + 2.6, y + 2.2)                     # contre le mur, hors du passage du guichet
    _bagages(C, (x + 9, y + 5), (x + 10.5, y + 6.2), (x + 11.6, y + 4.4), (x + 10.8, y + 9.5), (x + 8, y + 16), (x + 17.5, y + 8.6), (x + 20, y + 14))
    _corps(C, x + 10, y + 7.5, balles=10)
    _corps(C, x + 18, y + 10.5, "bodyg")
    _semer(C, PAPIERS, x + 2, y + 2, x + 24, y + 13, 20)
    _semer(C, SANG, x + 9, y + 8, x + 20, y + 12, 5)
    for lx, ly, k in ((5, 6, False), (20, 6, False), (7, 14, True), (22, 14, False)):
        lampe(C, x + lx, y + ly, FROID, 140, .75, "prison_lights_1", clignote=k)
    C.son("fridge_loop", x + 17, y + 1, x + 26, y + 8, plein=30, portee=90, dedans=True)


def rame(C, x, y):
    """Deux voitures arrêtées qui remplissent la voie (x, y = bout ouest, haut de la voie) : la première se
    traverse, la seconde, fermée, bloque. Portes latérales et soufflet ouest praticables."""
    image(C, "ds_metro_car", x + 10, y + 3, 1, depth=10, hauteur=3)
    X, Y = x * 16, y * 16
    # parois nord et sud, percées aux portes (positions relevées dans generate_metro_art.PORTES)
    for dy in (0, 87):
        debut = 0
        for porte in (36, 140, 244):
            barriere(C, X + debut, Y + dy, porte - debut, 9)
            debut = porte + 40
        barriere(C, X + debut, Y + dy, 320 - debut, 9)
    for x0, x1 in ((8, 30), (82, 136), (186, 240), (290, 312)):      # banquettes
        for dy in (9, 73):
            barriere(C, X + x0, Y + dy, x1 - x0, 14)
    for dy in (9, 68):                                                # cloisons du soufflet ouest
        barriere(C, X, Y + dy, 7, 19)
    barriere(C, X + 313, Y + 9, 7, 78)                                # soufflet est : la voiture de queue est fermée
    obstacle(C, "ds_metro_car_roof", x + 30, y + 3, 1, hauteur=230)
    _bagages(C, (x + 5, y + 2.4), (x + 12.2, y + 3.7), (x + 13, y + 2.3))
    _corps(C, x + 15.5, y + 3.2, "bodyg", balles=9)
    _semer(C, PAPIERS, x + 1, y + 2, x + 19, y + 4, 8)
    for lx, k in ((3.5, False), (10, True), (17, False)):
        lampe(C, x + lx, y + 3, VERT if not k else FROID, 75, .55, clignote=k)


def quai(C, x, y):
    """La station : quai au nord (rangs 1 à 11), voie au sud. La barricade coupe le quai : on passe
    par la rame à l'arrêt. À l'est du quai, on descend sur la voie."""
    C.piece(x, y, x + 60, y + 19, BETON, QUAI)
    C.trou(x, y + 5, x, y + 9)
    C.tapis(x + 1, y + 1, x + 59, y + 1, AZULEJO)
    C.tapis(x + 1, y + 11, x + 59, y + 11, NEZ)
    C.tapis(x + 1, y + 12, x + 59, y + 12, BORDURE)
    _voie(C, x + 1, x + 60, y + 13)
    C.trou(x + 60, y + 13, x + 60, y + 18)
    for px in (8, 19, 40, 51):                                      # piliers carrelés
        C.tapis(x + px - 1, y + 5, x + px + 2, y + 8, AZULEJO)
        C.ligne(x + px, y + 6, x + px + 1, y + 7, BETON)
    rame(C, x + 17, y + 13)
    # la barricade, entre la première et la deuxième porte de la rame, et jusqu'au mur
    BX = x + 23.2
    for i in range(3):
        obstacle(C, "ds_metro_barricade", BX, y + 2.9 + i * 3.6, 1, hauteur=110)
    barriere(C, int(BX * 16) - 11, (y + 1) * 16, 22, 16)
    barriere(C, int(BX * 16) - 11, int((y + 11.6) * 16), 22, int(1.4 * 16))
    for bx in (4, 13.5, 33, 45.5, 55):
        _meuble(C, "chair_waiting_room", x + bx, y + 2.4)
    obstacle(C, "ds_metro_map", x + 14, y + 4.2, hauteur=120)
    C.pose("vending_machine_nice2", x + 29, y + 1.8, 0, "vending_machine")
    for nx in (11, 33, 49):
        image(C, "ds_metro_sign_name", x + nx, y + 1.6, depth=45)
    image(C, "ds_metro_sign_exit", x + 56.5, y + 9, 1, depth=45)
    _bagages(C, (x + 12, y + 8), (x + 15, y + 9.6), (x + 20, y + 3.5), (x + 21, y + 9), (x + 26, y + 4), (x + 30, y + 8.5), (x + 45, y + 3.6), (x + 54, y + 7))
    _corps(C, x + 21, y + 10, balles=14)
    _corps(C, x + 29, y + 5, "bodyg")
    _corps(C, x + 47, y + 9, balles=6)
    _semer(C, PAPIERS + SACS, x + 2, y + 3, x + 58, y + 11, 34)
    _semer(C, SANG, x + 24, y + 7, x + 36, y + 11, 7)
    for i, lx in enumerate((5, 15, 30, 44, 55)):
        lampe(C, x + lx, y + 3, FROID, 135, .7, "prison_lights_1", clignote=i == 2)
    lampe(C, x + 57, y + 15.5, ROUGE, 110, .8)
    C.son("wind_soft_loop_3", x + 40, y + 1, x + 60, y + 19, plein=40, portee=280, dedans=True)


def tunnel(C, x, y):
    """La voie dans le noir, coupée par une voiture déraillée et un éboulis : le local technique au nord
    la contourne. Murs aux rangs 0 et 7."""
    C.tapis(x, y, x + 40, y + 7, BALLAST)
    C.toit[y:y + 8, x:x + 41] = True
    C.toits.append((x, y, x + 40, y + 7))
    C.ligne(x, y, x + 40, y, BETON)
    C.ligne(x, y + 7, x + 40, y + 7, BETON)
    _voie(C, x, x + 40, y + 1)
    C.ligne(x + 40, y, x + 40, y + 7, BETON)                        # le fond : la sortie est avant
    for dx in (13, 27):                                              # les deux portes vers le local
        C.porte(x + dx, y, "h", "Door_metal_2")
        image(C, "ds_metro_sign_exit", x + dx + 3, y + 1.4, 0 if dx == 13 else 2, depth=45)
    # l'éboulis : caisses et palettes d'un mur à l'autre autour de la voiture couchée
    C.ligne(x + 21, y + 1, x + 22, y + 2, BETON)
    C.ligne(x + 20, y + 5, x + 21, y + 6, BETON)
    for dx, dy, r in ((20.6, 3.6, .2), (22, 4, .85), (21.4, 4.8, .4), (20.4, 2.3, 1.1), (22.6, 5.8, .1), (19.6, 4.2, .6), (22.8, 3.2, 1.3)):
        _meuble(C, C.rng.choice(["Box_1x1_1", "Box_7", "box_wood_1", "Barrel_top_1"]), x + dx, y + dy, r)
    barriere(C, (x + 21) * 16, (y + 2) * 16, 24, 70)
    _bagages(C, (x + 4, y + 2.5), (x + 17, y + 5), (x + 33, y + 3))
    _corps(C, x + 9, y + 4.6, balles=11)
    _corps(C, x + 34, y + 4, "bodyg")
    _semer(C, SACS + PAPIERS, x + 1, y + 2, x + 39, y + 6, 20)
    lampe(C, x + 5, y + 1.6, ROUGE, 90, .75)
    lampe(C, x + 16, y + 6, ROUGE, 80, .6, clignote=True)
    lampe(C, x + 26, y + 1.6, ROUGE, 90, .6)
    C.son("wind_soft_loop_5", x, y + 1, x + 40, y + 7, dedans=True)


def local_technique(C, x, y):
    """Groupe électrogène, tableau, chaudière : entrée par sa porte ouest sur le tunnel, sortie par l'est."""
    C.piece(x, y, x + 20, y + 9, BETON, TECH)
    C.trou(x + 2, y + 9, x + 4, y + 9)                               # les portes sont posées par le tunnel
    C.trou(x + 16, y + 9, x + 18, y + 9)
    _meuble(C, "Generator_1", x + 9.5, y + 2.6)
    C.pose("circuit_breaker_1_on", x + 17, y + 2.2, 0, "breaker_box")
    _meuble(C, "boiler_3", x + 2.4, y + 2.4)
    for bx, q in ((13.6, "Barrel_top_2"), (14.8, "Barrel_top_1")):
        _meuble(C, q, x + bx, y + 6.8)
    _meuble(C, "Box_1x2_1", x + 7.5, y + 7.2, 1)
    C.pose("Bandages_2", x + 17.5, y + 4.5, .7, "bandage")
    C.pose("9x19mm_box", x + 2, y + 6.5, .2, "ammo_pickup", ammoID="9x19MM", ammoAmount=15)
    _corps(C, x + 15.5, y + 4, "bodyg")
    for q, dx, dy in (("drainage_center_16X16_1", 5, 5), ("drainage_center_16X16_1", 12, 6)):
        C.pose(q, x + dx, y + dy, 0, "map_decal")
    lampe(C, x + 4, y + 4, CHAUD, 100, .7, "lights_1_warm")
    lampe(C, x + 16, y + 4, ROUGE, 110, .7, clignote=True)
    C.son("generator_loop", x, y, x + 20, y + 9, plein=40, portee=180, dedans=True)


def sortie(C, x, y):
    """L'escalier qui remonte vers le nord et le trottoir de l'hôpital ; en bas, la voie (rang 19 et plus)."""
    C.piece(x, y, x + 17, y + 8, BETON, TROTTOIR, toit=False)
    C.tapis(x + 1, y + 1, x + 16, y + 2, ROUTE)
    C.piece(x + 5, y + 8, x + 12, y + 20, BETON, DALLE)
    C.trou(x + 6, y + 8, x + 11, y + 8)
    C.trou(x + 6, y + 20, x + 11, y + 20)
    _marches(C, x + 8.5, y + 17, 4, rot=0)
    image(C, "ds_metro_totem", x + 4, y + 7, depth=60, hauteur=200)
    image(C, "ds_metro_sign_name", x + 14, y + 7, depth=45)
    image(C, "ds_metro_sign_exit", x + 8.5, y + 9.6, -1, depth=45)
    _meuble(C, "roadblock_6", x + 3, y + 3.6, .1)
    _meuble(C, "roadblock_6", x + 14, y + 4, 1.05)
    _bagages(C, (x + 7, y + 12), (x + 11, y + 6), (x + 7.4, y + 5))
    _corps(C, x + 10.5, y + 11, balles=9)
    _semer(C, PAPIERS, x + 1, y + 3, x + 16, y + 7, 8)
    lampe(C, x + 9, y + 5, CHAUD, 170, .9, "lights_2_warm")
    lampe(C, x + 8.5, y + 14, VERT, 90, .7)


# ---------------- la carte d'essai ----------------
Y_QUAI = 12
DEPART, ARRIVEE = (3.5, Y_QUAI + 10), (140.5, 9.5)


def carte_essai():
    C = Carte(151, 34, 0, 41)
    y = Y_QUAI
    bouche(C, 1, y - 3)
    hall(C, 19, y - 3)
    quai(C, 45, y)
    tunnel(C, 105, y + 12)
    local_technique(C, 115, y + 3)
    sortie(C, 132, y - 8)
    return C


# ---------------- contrôle ----------------
def atteint(C, but, coupe=()):
    """Le corps du joueur (cercle de rayon RAYON, grille de 4 px d'audit.py) va-t-il du départ à but ?
    coupe : rectangles bouchés (cases)."""
    t = Terrain(C)
    b = t.bloque(RAYON, crochetage=True, sans=coupe)
    j, i = t.cell(*but)
    return bool(t.atteint(b, DEPART)[j, i])


def controler(C):
    """Les portes s'ouvrent : leurs cases sont des trous dans le mur, donc praticables."""
    y = Y_QUAI
    if not atteint(C, ARRIVEE):
        t = Terrain(C)
        vu = t.atteint(t.bloque(RAYON, crochetage=True), DEPART)
        raise AssertionError("trajet coupé ; le plus à l'est atteint : case %d" % (vu.any(0).nonzero()[0].max() // 4))
    for nom, rect in (("rame", (62, y + 13, 82, y + 19)), ("local technique", (116, y + 4, 134, y + 11.6)), ("tourniquets et guichet", (32.5, y - 3, 34, y + 17))):
        assert not atteint(C, ARRIVEE, [rect]), "on contourne : " + nom
    assert atteint(C, ARRIVEE, [(28, y + 11, 38, y + 16)]), "l'allée des tourniquets est fermée"
    assert atteint(C, ARRIVEE, [(32.5, y - 3, 34, y + 10.9)]), "le passage par le guichet est fermé"
    return "trajet praticable (rayon %d px) ; rame et local obligatoires ; hall : deux passages" % RAYON


def apercu(C, sortie_png):
    """Image de la carte (textures du jeu : ne se redistribue pas), lumière comprise, avec le nom des lieux."""
    import tempfile
    from PIL import Image, ImageDraw, ImageFont
    import render_map as RM
    from moteur import load_gdsmap
    with tempfile.TemporaryDirectory() as d:
        chemin = os.path.join(d, "essai_metro.gdsmap")
        C.ecrire(chemin, cutscenes=[], dialogueData=[], objectiveData=[])
        m = load_gdsmap(chemin)
    tex = RM.Textures([os.path.join(MOD, "textures", "world")])
    plat = RM.render(m, RM.registre(), tex=tex).convert("RGB")
    nuit = RM.eclairer(plat, m, plancher=.42, gain=1.5)
    k = 2
    haut = 70
    im = Image.new("RGB", (plat.width * k, plat.height * k * 2 + haut * 2), (10, 11, 14))
    police = ImageFont.truetype("DejaVuSans-Bold.ttf", 34)
    d = ImageDraw.Draw(im)
    for i, (vue, titre) in enumerate(((plat, "MÉTRO : plan (textures, sans lumière)"), (nuit, "MÉTRO : éclairage cuit"))):
        y0 = i * (plat.height * k + haut)
        d.text((30, y0 + 16), titre, fill=(235, 235, 235), font=police)
        im.paste(vue.resize((vue.width * k, vue.height * k), Image.NEAREST), (0, y0 + haut))
    for x, y, t in ((10, 7.5, "1. BOUCHE"), (32, 7.5, "2. HALL"), (75, 10.5, "3. QUAI"), (73, 33, "4. RAME"), (115, 33, "5. TUNNEL"), (125, 13.5, "6. LOCAL"), (141, 2.5, "7. SORTIE")):
        d.text((x * 16 * k, haut + y * 16 * k), t, fill=(255, 205, 90), font=police, anchor="mm", stroke_width=4, stroke_fill=(0, 0, 0))
    os.makedirs(os.path.dirname(sortie_png), exist_ok=True)
    im.save(sortie_png)
    return im.size


if __name__ == "__main__":
    C = carte_essai()
    print(controler(C))
    if "--image" in sys.argv:
        print(apercu(C, os.path.join(RACINE, "dead_signal", "campagne", "maquettes", "metro.png")))
