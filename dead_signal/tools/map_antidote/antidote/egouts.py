"""Le retour d'ANTIDOTE : le centre de securite (dans l'armurerie), les egouts et la remontee. Geometrie et liaisons : antidote/etages.py.
Un seul chemin, sans cul-de-sac, et des lieux qui ne se ressemblent ni par la forme ni par la taille : le collecteur et ses deux passerelles, la
conduite etroite en lacets, le local technique, la salle des pompes ronde, l'eboulement, la station de depollution, la citerne aux piliers, les
quartiers des egoutiers, le deversoir en escalier, l'exutoire. Un courant d'eau (les tuiles animees du jeu) et les lampes blanches montrent le chemin.
La traversee dure sept a huit minutes, combats compris (audit.temps_egouts le verifie).
Seuls des murs et des objets visibles arretent ; l'eau des galeries se traverse (C.gue), celle des bassins est derriere un muret.
Les infectes dorment tant que le joueur est loin (files/scripts/far_sleep.lua)."""
import math
import numpy as np
from antidote.etages import (ARMURERIE, ARRIVEE_EGOUTS, ARRIVEE_SURFACE, BATIMENT_SORTIE, DESCENTE_EGOUTS, EGOUTS, EGOUTS_BOITE, SORTIE_EGOUTS, CALME, LOCAL)
from antidote.outils import (BETON, BRIQUE, BRIQUE2, C, CHAUD, DALLE, FROID, MURET, R, ROUGE, VERT, cal12, cal556, cal762, debris, gilet, mort,
                             neuf, soin)

R.seed("egouts")
ax0, ay0, ax1, ay1 = ARMURERIE
EAU_VIVE, BORD_N, BORD_S, BORD_O, BORD_E = 1069, 1076, 1074, 1075, 1077      # eau animee ; beton au nord, au sud, a l'ouest, a l'est
PIERRE, DALLES, CARRELAGE = [71, 72, 73, 74], [897, 898, 899, 900, 901], [934] * 5 + [929] * 2
ROUILLE = ["Decals_puddle_%d" % i for i in (1, 2, 3, 4, 5, 6, 7, 9, 10)]
BAC = ["barrel_1", "barrel_2", "barrel_3", "Barrel_top_1", "Barrel_top_2", "warehouse_barrel_1", "warehouse_barrel_2", "warehouse_barrel_3"]
BONBONNES = ["lab_gas_cylinder_1_1", "lab_gas_cylinder_2_1", "lab_gas_cylinder_2_2", "lab_gas_cylinder_3_1", "lab_gas_cylinder_3_2", "lab_gas_cylinder_3_6"]

# --- centre de securite : pupitres et ecrans sur alimentation de secours, le long du mur ouest ---
C.pose("industrial_terminal_1", ax0 + 1.6, ay0 + 9.6, 3, "map_obstacle")
C.pose("server_rack_1", ax0 + 1.6, ay0 + 11.6, 3, "map_obstacle")
for y in (ay0 + 9.6, ay0 + 11.6): C.pose("monitor_4", ax0 + 1.8, y, 3, "map_decor")
C.lampe(ax0 + 2.5, ay0 + 10.5, "lights_2_cold", 90, VERT, 0, .8)                        # lueur des ecrans
C.lampe(ax0 + 2.5, ay0 + 5.5, "lights_2_cold", 90, ROUGE, 0, .9, True)                  # secours, au-dessus de l'escalier
C.lampe(ax0 + 2.5, ay0 - 2.5, "lights_2_cold", 150, ROUGE, 0, 1.0)                       # dehors, sur la porte : la camera de secours les voit s'y presser
C.lampe(ax0 + 8, ay0 - 11, "lights_2_cold", 170, FROID, 0, .9)                           # et la cour d'ou ils arrivent


# ================= la charpente : d'abord les murs de chaque lieu, puis on vide les interieurs et les passages =================
def rects(nom): r = EGOUTS[nom]; return r if isinstance(r[0], tuple) else (r,)


LIEUX = (("vestibule", BETON, DALLE), ("collecteur", BRIQUE, DALLES), ("local", BETON, DALLE), ("pompes", BRIQUE2, PIERRE),
         ("eboulement", BRIQUE, 137), ("station", BETON, PIERRE), ("citerne", BRIQUE2, DALLES), ("quartiers", BETON, CARRELAGE),
         ("deversoir", BRIQUE, PIERRE), ("exutoire", BETON, DALLE))
# passages : (rectangle, mur, sol). La conduite n'est faite que de cela : trois cases de large, en lacets
CONDUITE = ((175, 294, 186, 296), (184, 297, 186, 306), (187, 304, 196, 306), (194, 297, 196, 303), (194, 294, 204, 296))
PASSAGES = [((123, 300, 124, 304), BETON, DALLE), *[(r, BETON, PIERRE) for r in CONDUITE], ((226, 294, 228, 296), BETON, DALLE),
            ((246, 325, 251, 326), BRIQUE, 137), ((227, 346, 235, 350), BRIQUE, 137), ((169, 339, 173, 343), BETON, PIERRE),
            ((133, 329, 137, 333), BRIQUE2, DALLE), ((126, 357, 128, 359), BRIQUE, PIERRE), ((177, 374, 179, 378), BETON, PIERRE),
            ((233, 372, 249, 376), BETON, DALLE),
            # deux reduits au sud du collecteur : ils attendent dans le noir
            ((138, 312, 144, 316), BRIQUE, DALLE), ((140, 311, 142, 311), BRIQUE, DALLE), ((156, 312, 162, 316), BRIQUE, DALLE), ((158, 311, 160, 311), BRIQUE, DALLE)]
TOUT = [(r, mur, sol) for nom, mur, sol in LIEUX for r in rects(nom)] + PASSAGES
for (x0, y0, x1, y1), mur, sol in TOUT:
    C.tapis(x0 - 1, y0 - 1, x1 + 1, y1 + 1, sol); C.mur[y0 - 1:y1 + 2, x0 - 1:x1 + 2] = mur
    C.toit[y0 - 1:y1 + 2, x0 - 1:x1 + 2] = True; C.toits.append((x0 - 1, y0 - 1, x1 + 1, y1 + 1))
for (x0, y0, x1, y1), mur, sol in TOUT:
    C.mur[y0:y1 + 1, x0:x1 + 1] = 0; C.tapis(x0, y0, x1, y1, sol)


def bloc(x0, y0, x1, y1, mur): C.mur[y0:y1 + 1, x0:x1 + 1] = mur
def eau(x0, y0, x1, y1): C.sol[y0:y1 + 1, x0:x1 + 1] = EAU_VIVE


def ru(x0, x1, y):
    """Caniveau horizontal de trois cases autour de la ligne y : bord de beton, eau, bord."""
    a, b = sorted((x0, x1)); C.sol[y - 1, a:b + 1] = BORD_N; eau(a, y, b, y); C.sol[y + 1, a:b + 1] = BORD_S
def chute(x, y0, y1): a, b = sorted((y0, y1)); C.sol[a:b + 1, x - 1] = BORD_O; eau(x, a, x, b); C.sol[a:b + 1, x + 1] = BORD_E
def vasque(x, y): eau(x - 1, y - 1, x + 1, y + 1)                                       # aux coudes


# volee du jeu, au sol et sans collision, aux deux bouts
def _volee(x, y, angle):
    w, h = C.dim["staircase_64_1"]
    C.brut("map_decor", quad="staircase_64_1", x=x * 16 - w / 2, y=y * 16 - h / 2, angle=angle, depth=12, virtualHeight=0)
for x0, y0, x1, y1 in (DESCENTE_EGOUTS, SORTIE_EGOUTS): _volee((x0 + x1) / 2, (y0 + y1) / 2, math.pi / 2)
_volee(ARRIVEE_EGOUTS[0] - 3.7, ARRIVEE_EGOUTS[1], math.pi / 2)                       # d'ou l'on vient


def rang(quad, x0, x1, y, rot=0, pas=2.0, cls=None):
    x = x0
    while x <= x1: C.pose(R.choice(quad) if isinstance(quad, list) else quad, x, y, rot, cls); x += pas


def lampes(points, coul, rayon=140, force=.75, clignote=False):
    for x, y in points: C.lampe(x, y, "lights_2_cold", rayon, coul, 0, force, clignote)


BASSINS = []
def bassin(a, b, c, d): C.cadre(a, b, c, d, MURET); eau(a + 1, b + 1, c - 1, d - 1); BASSINS.append((a, b, c, d))


# ---- 0. le vestibule : casiers des egoutiers, un caniveau qui part vers l'est
ru(117, 126, 302)
rang("locker_1", 113, 119, 296.8, 0, 1.4); C.pose("table_office_25", 119, 307, 2); C.semer(["Paper_1", "Paper_3"], 112, 298, 121, 307, 5, 0)
lampes([(116, 298), (122.5, 302.5)], CHAUD)

# ---- 1. le collecteur : le canal au milieu (on ne le traverse pas), la passerelle nord eclairee, la passerelle sud sombre et ses reduits
bassin(131, 298, 168, 304)
ru(126, 129, 302); chute(129, 296, 301); ru(130, 170, 295); chute(171, 296, 296); ru(171, 176, 295); vasque(129, 302); vasque(129, 295)
rang("drainage_center_32X16_1", 134, 166, 299.6, 0, 8, "map_decal")
for x in (136, 150, 163): C.pose("Barrel_top_2", x, 301.5, 0, "map_decor"); C.pose("lab_gas_cylinder_1_2", x + 4, 302.4, x % 3, "map_decor")
for x in (140, 156): C.pose("street_water_container_1", x, 292.8, 0); C.pose(R.choice(BONBONNES), x + 2.4, 292.6, 0)
for x in (135, 152, 165): C.pose(R.choice(BAC), x, 309.6, 2); C.pose(R.choice(BAC), x + 1.4, 309.9, 2)
for x in (139, 157): C.pose("box_wood_1", x + .3, 315.4, .1); C.pose("Pallet_2", x + 3.6, 315, 0)
lampes([(130, 293.5), (141, 293.5), (152, 293.5), (163, 293.5), (172, 298)], FROID, 140, .8)
lampes([(146, 309), (170, 309)], ROUGE, 110, .6); lampes([(159, 314)], ROUGE, 80, .5, True)

# ---- 2. la conduite : etroite, noire et rouge, un tuyau d'eau au milieu
ru(177, 185, 295); chute(185, 297, 304); ru(186, 195, 305); chute(195, 297, 304); ru(196, 205, 295)
for x, y in ((185, 295), (185, 305), (195, 305), (195, 295)): vasque(x, y)
for x, y, a in ((180, 294.6, 0), (186.4, 301, 1), (191, 306.4, 2), (194.6, 299, 1), (201, 294.6, 0)): C.pose("Decals_puddle_%d" % R.choice((1, 3, 5)), x, y, a, "map_decal")
lampes([(180, 295), (185, 302), (191, 305), (195, 299), (201, 295)], ROUGE, 95, .7)

# ---- 3. le local technique : au sec, deux murs d'un bout a l'autre et une porte au milieu de chacun
lx0, ly0, lx1, ly1 = LOCAL
for x in (lx0, lx1): C.mur[ly0:ly1 + 1, x] = BETON; C.porte(x, (ly0 + ly1) // 2, "v", "Door_metal_1")
for q, x, y, a in (("locker_1", lx0 + 2.4, ly0 + .8, 0), ("locker_1", lx0 + 3.8, ly0 + .8, 0), ("table_office_25", lx0 + 8, ly0 + 1.1, 0),
                   ("server_rack_1", lx0 + 13, ly0 + .9, 0), ("Generator_1", lx0 + 4, ly1 + .1, 2), ("shelves_1", lx0 + 11, ly1 + .2, 2)):
    C.pose(q, x, y, a)
C.semer(["Paper_1", "Paper_3", "Paper_5"], lx0 + 3, ly0 + 2, lx1 - 3, ly1 - 1, 6, 0)
lampes([((lx0 + lx1) / 2 + .5, (ly0 + ly1) / 2 + .5)], CHAUD, 160, 1.0); lampes([(226, 295)], FROID, 100)

# ---- 4. la salle des pompes : ronde, le bassin au centre, les pompes en couronne
px0, py0, px1, py1 = EGOUTS["pompes"]; PX, PY = 249, 309
for y in range(py0, py1 + 1):                                                          # les quatre coins sont pleins
    for x in range(px0, px1 + 1):
        d = min(x - px0, px1 - x) + min(y - py0, py1 - y)
        if d < 9 and not (x < px0 + 6 and y < 299): C.mur[y, x] = BRIQUE2
for y in range(PY - 9, PY + 10):
    for x in range(PX - 9, PX + 10):
        d = math.hypot(x - PX, y - PY)
        if d < 7.6: eau(x, y, x, y)
        elif d < 9: C.mur[y, x] = MURET
for k in range(10):
    a = (k + .5) * math.tau / 10; x, y = PX + 12.6 * math.cos(a), PY + 12.6 * math.sin(a)
    if k not in (7,): C.pose(("Generator_1", "boiler_2", "street_water_container_2", "boiler_3")[k % 4], x, y, a / (math.pi / 2) + 1)
C.pose("lab_gas_cylinder_1_2", PX - 3, PY - 2, 1, "map_decor"); C.pose("Barrel_top_2", PX + 3, PY + 3, 0, "map_decor")
ru(227, 262, 295); chute(262, 296, 319); ru(249, 262, 320); chute(249, 321, 329); vasque(262, 295); vasque(262, 320); vasque(249, 320)      # par l'est du bassin
C.semer(ROUILLE, px0 + 3, py0 + 3, px1 - 3, py1 - 3, 12, 2)
lampes([(235, 297), (249, 295), (262, 299)], FROID, 150, .8); lampes([(263, 318), (249, 322)], FROID, 130, .8); lampes([(233, 312)], VERT, 130); lampes([(PX, PY)], VERT, 120, .6)

# ---- 5. l'eboulement : la voute est tombee, des pans de brique et de terre, un lacet serre
ex0, ey0, ex1, ey1 = EGOUTS["eboulement"]
for x in range(245, ex1 + 1): bloc(x, 333 - (x * 7 % 3), x, 336 + (x * 5 % 4 > 1), BRIQUE)
for x in range(ex0, 258): bloc(x, 342 - (x * 3 % 4 > 1), x, 344 + (x * 11 % 3 > 0), BRIQUE)
for x, y, l, h in ((236, 327, 3, 2), (236, 330, 1, 3), (265, 327, 3, 1), (267, 328, 1, 3), (266, 348, 2, 3), (262, 350, 4, 1), (251, 350, 3, 1), (241, 327, 2, 0)):
    bloc(x, y, x + l, min(ey1, y + h), BRIQUE)
for x, y in ((239, 334), (242, 337.5), (253, 331), (262, 340), (246, 339.5), (263, 345), (240, 348)): C.pose("Dirt_dump_%d" % R.randint(1, 3), x, y, R.uniform(0, 4), "map_decal")
for x, y in ((237.5, 340), (258, 327.8), (266.5, 338.5), (244, 350)): C.pose(R.choice(("box_wood_2", "wooden_box_1", "Pallet_8")), x, y, R.uniform(-.4, .4))
debris(ex0 + 2, 328, ex1 - 2, 332, 6); debris(ex0 + 2, 337, ex1 - 2, 340, 6)
lampes([(248, 328), (239, 335), (250, 339.5), (263, 342)], CHAUD, 130, .8, False); lampes([(252, 348), (239, 347)], CHAUD, 120, .7, True)

ru(240, 249, 330); chute(240, 331, 338); ru(240, 263, 339); chute(263, 340, 347); ru(236, 263, 348)                        # le courant trouve le passage
for x, y in ((249, 330), (240, 330), (240, 339), (263, 339), (263, 348)): vasque(x, y)

# ---- 6. la station de depollution : trois bassins jointifs, on en fait le tour par le nord ou par le sud
sx0, sy0, sx1, sy1 = EGOUTS["station"]
for a, b in ((182, 193), (193, 204), (204, 215)): bassin(a, sy0 + 7, b, sy1 - 7)
ru(224, 236, 348); chute(224, 348, 350); ru(181, 224, 350); chute(181, 341, 350); ru(169, 181, 341)                   # par le passage sud
for x, y in ((224, 348), (224, 350), (181, 350), (181, 341)): vasque(x, y)
for y, a in ((sy0 + .8, 0), (sy1 + .2, 2)):
    for i, x in enumerate(range(184, 216, 9)):
        C.pose(("Generator_1", "boiler_2", "street_water_container_1", "boiler_3", "street_water_container_2")[(i + a) % 5], x, y + (.4 if a == 0 else -.4), a)
    for x in range(188, 214, 9): C.pose(R.choice(BONBONNES), x, y, a); C.pose(R.choice(BONBONNES), x + 1.1, y, a)
for i, q in enumerate(("industrial_terminal_1", "industrial_terminal_2", "server_rack_1", "server_rack_3")):
    C.pose(q, sx0 + .9, sy0 + 2.4 + i * 2.9, 1, "map_obstacle")                           # la salle de commande, a l'ouest
C.pose("monitor_4", sx0 + 1.1, sy0 + 2.4, 1, "map_decor"); C.pose("table_office_25", 224, sy0 + 3, 1)
C.semer(["Paper_1", "Paper_3", "Paper_6"], 218, sy0 + 2, 225, sy0 + 8, 6, 0)
for a, b, c, d in BASSINS[-3:]: C.pose("lab_gas_cylinder_1_2", a + 3.5, b + 2.5, R.uniform(0, 4), "map_decor"); C.pose("Barrel_top_2", c - 3, d - 2, 0, "map_decor")
C.semer(ROUILLE, sx0 + 2, sy0 + 1, sx1 - 2, sy0 + 5, 8, 2); C.semer(ROUILLE, sx0 + 2, sy1 - 5, sx1 - 2, sy1 - 1, 8, 2)
lampes([(223, sy1 - 4), (211, sy1 - 2), (198, sy1 - 2), (186, sy1 - 2)], FROID, 150, .8); lampes([(211, sy0 + 2), (188, sy0 + 2)], ROUGE, 140, .7, True)
lampes([(178, 341), (223, sy0 + 5), (176, sy0 + 3)], VERT, 140, .8)

# ---- 7. la citerne : une foret de piliers dans l'eau, on voit mal ce qui s'y cache
cx0, cy0, cx1, cy1 = EGOUTS["citerne"]
eau(cx0 + 1, cy0 + 1, cx1 - 1, cy1 - 1)
for y in range(cy0 + 4, cy1 - 2, 7):
    for x in range(cx0 + 4, cx1 - 2, 7): bloc(x, y, x + 1, y + 1, BRIQUE2); C.sol[y - 1:y + 3, x - 1:x + 3] = DALLE
ru(139, 169, 341); ru(134, 148, 331); chute(148, 332, 340); vasque(148, 331); vasque(148, 341)
for x, y in ((141, 328), (161, 327.5), (165, 353), (143, 351), (155, 354.5)): C.pose(R.choice(BAC), x, y, R.uniform(0, 4))
lampes([(166, 341), (155, 339), (147, 336), (139, 331)], FROID, 115, .7); lampes([(156, 351)], VERT, 100, .5); lampes([(164, 329)], ROUGE, 90, .5, True)

# ---- 8. les quartiers des egoutiers : quatre pieces au sec, de porte en porte (reserve, dortoir, refectoire, atelier)
bloc(121, 320, 121, 356, BETON); bloc(110, 338, 132, 338, BETON)
C.porte(121, 328, "v", "Door_wood_1"); C.porte(115, 338, "h", "Door_wood_1"); C.porte(121, 347, "v", "Door_metal_1")
for q, x, y, a in (("Warehouse_shelves_1", 125, 321.5, 0), ("Warehouse_shelves_2", 129.5, 321.5, 0), ("box_wood_1", 131, 336, .2), ("wooden_box_1", 123.5, 336, 0),   # reserve
                   ("bed_single_1", 111.5, 321.8, 0), ("bed_single_2", 114.5, 321.8, 0), ("bed_single_3", 117.5, 321.8, 0), ("locker_1", 111, 333, 3), ("locker_1", 111, 335, 3),   # dortoir
                   ("table_office_25", 112.5, 347, 1), ("table_office_25", 117, 351, 0), ("shelves_1", 112, 355.5, 2), ("Fridge_1_top", 119.5, 355.5, 2),   # refectoire
                   ("cnc_machine_2", 129, 342, 0), ("big_locker_grey_1", 131, 350, 1), ("shelves_2", 123, 355.5, 2), ("Pallet_8", 131, 355, 0)):          # atelier
    C.pose(q, x, y, a)
debris(123, 323, 130, 335, 6); debris(112, 325, 119, 335, 6); debris(112, 341, 119, 354, 6); debris(123, 341, 130, 354, 6)
lampes([(132, 331), (126.5, 328), (115.5, 328), (115.5, 342), (116, 347.5), (126.5, 347.5), (127, 357)], CHAUD, 135, .8); lampes([(128, 323), (112, 354)], ROUGE, 90, .5, True)

# ---- 9. le deversoir : quatre paliers en escalier, l'eau qui devale
chute(127, 357, 364); ru(127, 140, 365); chute(140, 366, 369); ru(140, 154, 369); chute(154, 370, 373); ru(154, 168, 373); chute(168, 374, 376); ru(168, 190, 376)
for x, y in ((127, 365), (140, 365), (140, 369), (154, 369), (154, 373), (168, 373), (168, 376)): vasque(x, y)
for x0, y0, x1, y1 in EGOUTS["deversoir"]:
    C.pose(R.choice(("box_wood_3", "wooden_box_6", "Pallet_2")), x0 + 3, y1 - .4, R.uniform(-.3, .3)); C.pose(R.choice(BAC), x1 - 3, y0 + .8, 0)
    C.pose("drainage_center_32X16_1", x0 + 9, y0 + 2.5, 1, "map_decal"); C.semer(ROUILLE, x0 + 1, y0 + 1, x1 - 1, y1 - 1, 3, 2)
lampes([(122, 362), (136, 366.5), (150, 370.5), (164, 374.5), (174, 378)], FROID, 130, .8)

# ---- 10. l'exutoire : la grande salle du bout, des murets en chicane et des cuves ou s'abriter ; l'escalier est au fond
qx0, qy0, qx1, qy1 = EGOUTS["exutoire"]
for x, y, l, h in ((192, 368, 1, 9), (204, 362, 1, 8), (204, 379, 1, 7), (217, 370, 1, 9)): bloc(x, y, x + l, y + h, BETON)
for x, y, q in ((187, 363, "street_water_container_1"), (198, 385.6, "boiler_2"), (212, 363, "boiler_3"), (224, 385.4, "street_water_container_2"),
                (198, 366, "box_wood_1"), (211, 382, "wooden_box_1"), (226, 366, "box_wood_3"), (186, 383, "Pallet_8")):
    C.pose(q, x, y, 0)
bassin(225, 379, 232, 386)
ru(190, 214, 376); ru(214, 232, 374); vasque(214, 376); chute(214, 374, 376); ru(233, 246, 374)
debris(qx0 + 2, qy0 + 1, qx1 - 3, qy0 + 6, 9); debris(qx0 + 2, qy1 - 6, qx1 - 9, qy1 - 1, 9); C.semer(ROUILLE, qx0 + 2, qy0 + 2, qx1 - 3, qy1 - 2, 10, 2)
lampes([(186, 374), (198, 374), (211, 374), (224, 372), (238, 374), (246, 374)], FROID, 150, .85); lampes([(198, 364), (212, 384), (228, 364)], ROUGE, 140, .7, True)


# C.gue : l'eau ou l'on marche (caniveaux, citerne). Les bassins, derriere leur muret, n'en sont pas ; le vide hors des salles non plus : l'audit le verrait
C.gue = np.zeros_like(C.toit)
gx0, gy0, gx1, gy1 = EGOUTS_BOITE
C.gue[gy0:gy1 + 1, gx0:gx1 + 1] = C.sol[gy0:gy1 + 1, gx0:gx1 + 1] == EAU_VIVE
for a, b, c, d in BASSINS: C.gue[b:d + 1, a:c + 1] = False
C.gue[PY - 9:PY + 10, PX - 9:PX + 10] = False


# ================= les infectes : par groupes, places a la main, de plus en plus durs ; personne pres de l'arrivee ni de la sortie =================
n, r, t, c, h, x_ = "normal", "sprinter", "tank", "spitter", "screamer", "exploder"
R.seed("infectes egouts")
GROUPES = (
    # collecteur : sur les passerelles, puis les reduits qui s'ouvrent dans le dos
    (141, 295, [n, n]), (153, 294.5, [n, r, n]), (165, 295, [n, n, c]), (150, 308, [n, r]), (141, 314, [r, r, n]), (159, 314, [n, x_, n]), (171, 303, [n, h, r]),
    # conduite : des coureurs au bout des coudes, rien dans les rangs du local
    (185, 301, [r, r]), (191, 305, [n, r, n]),
    # salle des pompes : la meute autour du bassin, un colosse de l'autre cote
    (240, 302, [n, n, r]), (259, 299, [n, n, c, n]), (236, 314, [r, r, n]), (263, 310, [n, x_, n]), (249, 321, [t, n, n]), (240, 319, [h, n, r, n]),
    # eboulement : ils attendent derriere chaque pan
    (264, 330, [n, r, r]), (240, 338, [x_, n, n]), (255, 339, [t, c]), (265, 345, [r, r, n]), (246, 348, [n, x_, n]),
    # station : par les deux bords des bassins
    (217, 329, [n, n, r]), (206, 351, [n, r, n, c]), (199, 329, [n, h, n, r]), (188, 351, [n, x_, n]), (178, 331, [t, n, r]), (178, 350, [r, r, c]),
    # citerne : entre les piliers
    (161, 332, [n, r]), (157, 345, [x_, n]), (150, 350, [r, r, r]), (143, 344, [n, n, x_]), (152, 329, [c, n]), (163, 350, [n, h, n]), (141, 353, [t]),
    # quartiers : une chambree derriere chaque porte
    (115, 328, [n, n, r, n]), (115, 351, [n, r, x_, n]), (127, 351, [c, n, n, r]), (127, 342, [h, n]),
    # deversoir
    (135, 371, [n, r, r]), (149, 373, [n, x_, n, c]), (163, 378, [t, r, r]), (172, 375, [n, n, h]),
    # exutoire : tout ce qui reste
    (187, 366, [n, n, r]), (199, 383, [r, r, x_]), (199, 368, [n, c, n]), (211, 372, [t, n, n, n]), (211, 366, [h, r, r]), (223, 381, [n, x_, c, n]), (228, 369, [t, n, r]))
for x, y, classes in GROUPES: C.groupe(x, y, classes, 2.4)

# ================= ceux qui ont essaye avant lui : le materiel a cote =================
R.seed("corps egouts")
CORPS = (
    (133, 293.6, "merc", soin, (neuf, 15), (cal556, 30)), (167, 309, "police", (cal12, 8), (neuf, 12), soin), (173, 293.5, "truck", (cal556, 30), gilet),
    (229, 297, "merc", soin, (cal556, 30), (neuf, 15), (cal12, 8)), (256, 295.5, "bodyg", (cal762, 20), (cal762, 20), soin), (233, 305, "police", (neuf, 15), (cal12, 8), soin),
    (260, 320, "merc", (cal556, 30), (cal556, 30)), (238, 329.5, "truck", soin, (neuf, 15), (cal762, 20)), (262, 347, "merc", (cal556, 30), soin, (cal12, 8)),
    (222, 332, "ped3", soin, (neuf, 15), gilet), (196, 352, "police", (cal762, 20), (cal556, 30), soin), (176, 345, "merc", (cal556, 30), (cal12, 8), soin),
    (141, 327.8, "bodyg", (cal762, 20), (neuf, 15), soin), (131, 326, "truck", soin, soin, (cal12, 8), (cal556, 30)), (112, 341, "merc", (cal556, 30), (neuf, 15), gilet),
    (131, 362, "police", (cal762, 20), soin, (cal556, 30)), (170, 379.5, "merc", soin, (cal556, 30), (cal12, 8)), (183, 379, "bodyg", gilet, (cal762, 20), (cal556, 30), soin),
    (208, 384, "merc", (cal556, 30), soin, (cal12, 8)), (221, 364.5, "truck", (cal762, 20), (neuf, 15), soin))
for x, y, qui, *butin in CORPS:
    x, y = C.proche(x, y, 14); mort(x, y, qui, *[f if isinstance(f, tuple) else (f,) for f in butin])


# ================= la remontee : un local de pompage contre le parking, a vingt pas de la planque =================
R.seed("local de pompage")
bx0, by0, bx1, by1 = BATIMENT_SORTIE


ARBRES, ARRACHES = ("Tree_big_1", "Tree_medium_1", "tree_small_1"), []


def _vider(x0, y0, x1, y1):
    """Retire ce que le parking avait plante la : arbres, buissons, tas de bois."""
    for classe in ("map_decor", "map_obstacle", "map_decal", "map_decor_shadowless"):
        garde = []
        for d in C.obj.get(classe, []):
            if d.get("quad") in ARBRES and x0 <= (d["x"] + C.dim[d["quad"]][0] / 2) / 16 <= x1 and y0 <= (d["y"] + C.dim[d["quad"]][1] / 2) / 16 <= y1: ARRACHES.append(d["quad"])
            w, hh = (d["w"], d["h"]) if "w" in d else C.dim.get(d["quad"], (0, 0))
            if not (x0 <= (d["x"] + w / 2) / 16 <= x1 and y0 <= (d["y"] + hh / 2) / 16 <= y1): garde.append(d)
        if classe in C.obj: C.obj[classe] = garde                     # sans creer de classe vide : le fichier ne la garde pas
    C.obst[:] = [o for o in C.obst if not (x0 <= o[0] / 16 <= x1 and y0 <= o[1] / 16 <= y1)]


_vider(bx0 - 1, by0 - 1, bx1 + 2, by1 + 1)
for i, q in enumerate(ARRACHES):                                                       # replantes a cote : le parc autour de la planque reste aussi fourni
    C.pose(q, bx1 + 5 + (i % 4) * 3.2, by0 + 2 + (i // 4) * 3.5, 0, "map_decor")
C.piece(bx0, by0, bx1, by1, BRIQUE, DALLE)
porte_x = 108
C.porte(porte_x, by1, "h", "Door_metal_1")
_volee(ARRIVEE_SURFACE[0] - 3.5, ARRIVEE_SURFACE[1], math.pi / 2)                        # la trappe d'ou il sort
for q, x, y, a in (("Generator_1", 111.5, 406, 0), ("boiler_2", 98.5, 416.5, 1), ("boiler_3", 100.5, 416.8, 2), ("street_water_container_1", 114, 411, 1),
                   ("shelves_1", 101, 404.8, 0), ("box_wood_3", 113.5, 416.5, .2), ("locker_1", 114.8, 405.5, 3)):
    C.pose(q, x, y, a)
C.semer(["Paper_1", "Paper_3", "Paper_5"], bx0 + 2, by0 + 2, bx1 - 2, by1 - 2, 8, 0)
soin(110.5, 415.5); neuf(111.8, 415.5, 15)
# on doit comprendre d'ou l'on sort avec le seul decor du jeu : cuves, pompes et tuyaux d'un local de pompage, des lampes chaudes jusqu'a la porte
# sud et une lampe dehors. La fleche a l'ecran montre le reste.
for q, x, y, a in (("street_water_container_2", 105.6, 405.2, 0), ("street_water_container_1", 109.4, 405.2, 0), ("boiler_2", 98.5, 409, 1)):
    C.pose(q, x, y, a)
for x, y in ((105.8, 408.2), (109.4, 408.2)): C.pose("drainage_center_32X16_1", x, y, 1, "map_decal")
C.lampe(104, 408, "lights_2_cold", 130, CHAUD, 0, .9); C.lampe(porte_x, by1 - 2.5, "lights_2_cold", 120, CHAUD, 0, .9)
C.lampe(porte_x + .5, by1 + 2.5, "lights_2_cold", 130, FROID, 0, .7)
