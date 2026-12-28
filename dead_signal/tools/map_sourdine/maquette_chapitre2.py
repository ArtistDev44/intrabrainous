#!/usr/bin/env python3
"""Maquette a valider du chapitre 2 (campagne/chapitre2_recit.md) : plan schematique vu de dessus, a l'echelle en cases.
Ne lit ni n'ecrit aucune carte du jeu ; les murs reprennent les coordonnees de carte_chapitre2.py, avec les changements du recit.
La grille dessinee sert aussi de controle : chaque fermeture, seule, doit couper le depart de la sortie (aucun raccourci).
Usage : python3 maquette_chapitre2.py  ->  campagne/maquettes/chapitre2.png"""
import math, os
from PIL import Image, ImageDraw, ImageFont

ICI = os.path.dirname(os.path.abspath(__file__))
SORTIE = os.path.join(ICI, "..", "..", "campagne", "maquettes", "chapitre2.png")
S, OX, OY = 15, 90, 150                                  # pixels par case, origine de la case (0, 0)
LARG, HAUT = 3000, 4040
FOND, SOL, NOIR, MUR, VITRE = (13, 15, 19), (68, 74, 85), (33, 35, 72), (170, 177, 188), (110, 200, 225)
CHEMIN, ROUGE, BLANC, GRIS = (255, 196, 40), (232, 56, 56), (240, 242, 245), (160, 167, 178)
ENNEMIS = {"M": ((226, 82, 70), "Marcheur"), "S": ((214, 90, 230), "Sprinteur"), "H": ((250, 235, 70), "Hurleur"),
           "C": ((100, 220, 100), "Cracheur"), "X": ((255, 140, 20), "Explosif"), "B": ((150, 80, 235), "La Couveuse (boss)")}
W, H = 188, 150
VIDE, PLANCHER, PAROI, VERRE = 0, 1, 2, 3
G = [[VIDE] * W for _ in range(H)]


def salle(x0, y0, x1, y1):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            bord = x in (x0, x1) or y in (y0, y1)
            if bord:
                if G[y][x] == VIDE: G[y][x] = PAROI
            else: G[y][x] = PLANCHER


def bloc(x0, y0, x1, y1, v=PAROI):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1): G[y][x] = v


def ouvre(x0, y0, x1, y1): bloc(x0, y0, x1, y1, PLANCHER)


# ---- surface : planque, avenue, galerie, parvis
salle(12, 18, 24, 42); salle(2, 22, 12, 36)
salle(24, 17, 112, 43); salle(91, 4, 112, 43); ouvre(92, 17, 111, 17)
salle(40, 5, 84, 17)
bloc(65, 18, 67, 42)                                                          # barbeles et epaves
# ---- urgences : accueil, salle des lits, box, admissions, escalier
salle(112, 4, 159, 21); salle(112, 21, 133, 45); salle(133, 21, 159, 45); salle(159, 4, 176, 26); salle(159, 26, 176, 58)
bloc(133, 23, 133, 29, VERRE); bloc(133, 35, 133, 43, VERRE)
# ---- sous-sol
salle(164, 58, 172, 66); salle(158, 66, 176, 80); ouvre(165, 66, 171, 66)
salle(134, 64, 158, 82); salle(92, 68, 134, 73); ouvre(134, 69, 134, 72)
salle(94, 73, 100, 82); salle(64, 82, 100, 96); ouvre(95, 73, 99, 73); ouvre(95, 82, 99, 82)      # trappe de service
salle(40, 76, 64, 96); salle(34, 62, 58, 76)
salle(22, 68, 34, 73); salle(8, 66, 22, 80); ouvre(22, 69, 22, 72)
salle(10, 80, 18, 108); ouvre(12, 80, 16, 80)
# ---- etage
salle(6, 108, 26, 126); ouvre(12, 108, 16, 108)
salle(26, 106, 74, 134)
for y in (113, 124):
    bloc(27, y, 73, y, VERRE)
    for x in (34, 50, 66): ouvre(x - 1, y, x + 1, y)
for x in (42, 58): bloc(x, 107, x, 112); bloc(x, 125, x, 133)
salle(6, 126, 26, 147); salle(26, 134, 74, 147); ouvre(26, 140, 26, 142)        # bureau des medecins : une seule porte
salle(74, 116, 124, 123)
for x0, x1 in ((74, 82), (82, 90), (90, 98), (98, 106), (106, 114), (114, 124)): salle(x0, 107, x1, 116); ouvre((x0 + x1) // 2 - 1, 116, (x0 + x1) // 2 + 1, 116)
for x0, x1 in ((74, 83), (83, 92), (92, 101), (101, 110)): salle(x0, 123, x1, 133); ouvre((x0 + x1) // 2 - 1, 123, (x0 + x1) // 2 + 1, 123)
salle(110, 123, 124, 140)
salle(124, 108, 142, 130); salle(142, 104, 176, 136)
bloc(142, 112, 176, 112); bloc(142, 128, 176, 128)
for x in (149, 169): ouvre(x - 1, 112, x + 1, 112); ouvre(x - 1, 128, x + 1, 128)
for x in (151, 166):
    for y in (116, 123): bloc(x, y, x + 1, y + 1)
salle(176, 108, 186, 134)
ouvre(14, 126, 18, 126); ouvre(158, 69, 158, 71); ouvre(116, 123, 118, 123)

# fermetures derriere le joueur, dans l'ordre : (x0, y0, x1, y1, texte, position du texte en cases)
FERME = [
    (24, 28, 24, 32, "porte de la planque", (31, 40)), (43, 17, 45, 17, "porte verrouillée", (35, 14)),
    (79, 17, 81, 17, "porte verrouillée", (87.5, 7.5)), (112, 28, 112, 32, "porte verrouillée", (105, 34.5)),
    (133, 30, 133, 34, "porte verrouillée", (126, 39)), (136, 21, 138, 21, "porte verrouillée", (127, 24.5)),
    (159, 15, 159, 19, "porte verrouillée", (150, 12)), (166, 26, 170, 26, "porte verrouillée", (182, 26)),
    (166, 58, 170, 58, "porte verrouillée", (156, 55)), (95, 75, 99, 75, "trappe refermée", (110, 77.5)),
    (64, 87, 64, 91, "porte fermée", (56.5, 86)), (47, 76, 51, 76, "porte fermée", (56, 79.5)),
    (34, 69, 34, 72, "porte verrouillée", (30, 64.5)), (26, 116, 26, 120, "porte verrouillée", (20.7, 113)),
    (74, 117, 74, 122, "porte verrouillée", (67, 115.8)), (124, 117, 124, 122, "porte à badge", (128, 134)),
    (142, 117, 142, 122, "le tas, puis le combat", (133, 101)), (176, 117, 176, 122, "ouverte quand elle meurt", (181.5, 137)),
]
PORTES_CLOSES = [(94, 116), (87.5, 123)]                   # s'ouvrent apres le badge (etape 13)
for _x0, _y0, _x1, _y1, *_ in FERME: ouvre(_x0, _y0, _x1, _y1)                    # les passages, ouverts avant d'etre fermes


def controle():
    def atteint(a, ferme):
        vu, pile = {a}, [a]
        while pile:
            x, y = pile.pop()
            for X, Y in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if (X, Y) not in vu and G[Y][X] == PLANCHER and (X, Y) not in ferme: vu.add((X, Y)); pile.append((X, Y))
        return vu
    depart, fin = (16, 29), (181, 120)
    assert fin in atteint(depart, set()), "la sortie est hors d'atteinte"
    for x0, y0, x1, y1, t, _ in FERME:
        f = {(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)}
        assert fin not in atteint(depart, f), "raccourci autour de la fermeture %s en %d,%d" % (t, x0, y0)


# ---- zones sombres (cases)
SOMBRE = [(40, 5, 84, 17), (92, 68, 134, 73), (134, 64, 158, 82), (94, 73, 100, 82), (64, 82, 100, 96), (40, 76, 64, 96), (34, 62, 58, 76), (158, 58, 176, 80), (164, 58, 172, 66)]

TRAJET = [(15, 29), (27, 30), (50, 30), (58, 30), (44, 22), (44, 14), (47, 11), (76, 11), (80, 14), (80, 23), (92, 30), (109, 30), (116, 30), (129, 32),
          (137, 33), (137, 19), (156, 17), (163, 17), (168, 11), (168, 23), (168, 34), (168, 70), (156, 70), (136, 70.5), (97, 70.5), (97, 89),
          (88, 89), (68, 89), (60, 89), (49, 87), (49, 72), (46, 70), (36, 70.5), (14, 70.5), (14, 90), (14, 118), (30, 118.5), (50, 118.5),
          (69, 118.5), (78, 119.5), (100, 119.5), (117, 119.5), (117, 131), (119, 131), (119, 119.5), (128, 119.5), (139, 119.5), (146, 120), (172, 120), (182, 120)]
POCHE = [(16, 120), (16, 136), (26, 141), (48, 141)]

# etapes : (n, case du numero, centre de l'etiquette en cases, nom court)
ETAPES = [
    (1, (19, 29), (13, 48), "La porte de Steve"), (2, (35, 30), (44, 47), "L'avenue et les barbelés"),
    (3, (60, 11), (62, 2.3), "La galerie marchande"), (4, (101, 30), (97, 47), "Le parvis de tri"),
    (5, (121, 31), (122, 52), "L'accueil des urgences"), (6, (137, 26), (149, 47), "La salle des lits et les box"),
    (7, (168, 40), (166, 2.3), "Admissions et escalier"), (8, (122, 70.5), (121, 63.5), "Buanderie et couloir noir"),
    (9, (80, 89), (79, 78), "Chaufferie, morgue, tableau"), (10, (58, 118.5), (50, 150.5), "Sas et quarantaine"),
    (11, (85, 119.5), (99, 103), "Le couloir des chambres"), (12, (117, 131), (108, 144), "La chambre 12"),
    (13, (133, 119.5), (133, 139), "La salle de garde"), (14, (159.5, 120), (159.5, 140), "La maternité, puis dehors"),
]
# ennemis poses (type, x, y) : 32, comme dans le recit
POSES = [("M", 40, 26), ("M", 53, 37), ("M", 57, 25), ("M", 33, 37),
         ("M", 54, 8), ("M", 66, 14), ("M", 73, 8),
         ("M", 95, 22), ("M", 106, 39),
         ("H", 142, 33),
         ("M", 147, 27), ("M", 152, 33), ("M", 147, 39), ("M", 154, 41),
         ("M", 171, 46),
         ("M", 147, 74), ("M", 129, 71.5), ("M", 108, 70),
         ("M", 86, 85), ("M", 77, 93), ("M", 70, 86), ("M", 55, 92), ("M", 45, 82),
         ("C", 46, 110), ("C", 62, 129), ("M", 45, 121), ("M", 55, 115.5), ("M", 67, 122),
         ("M", 91, 121), ("M", 98, 117.8), ("M", 104, 121), ("X", 112, 119.5)]
# arrivees lancees par le script (types, x, y, texte)
ARRIVEES = [("M", 154, 8, "+6"), ("S", 152, 78, "+4"), ("M", 68, 94, "+4"), ("M", 31, 130, "+8"), ("M", 78, 130, "+4"), ("X", 78, 112, "+2 X, 1 S"), ("B", 169, 120, "+ ponte (6 au plus)")]
# objets et mecaniques : (lettre, couleur, x, y, texte, position du texte)
OBJETS = [
    ("R", (90, 170, 255), 7, 27, "Radio", (7, 33)), ("V", (90, 170, 255), 46.5, 14, "Lunettes : allumer, éteindre", (33, 2.3)),
    ("!", (90, 170, 255), 140, 36.5, "Vitre : on voit le hurleur", (122, 57)), ("R", (90, 170, 255), 171, 9, "Registre", (173.5, 13.5)),
    ("T", (90, 170, 255), 41, 66, "Tableau : tenir 6 s", (26, 58.5)), ("P", (90, 170, 255), 30, 122, "Planning (facultatif)", (34.5, 127)),
    ("+", (90, 170, 255), 70, 109, "Médicaments", (62.5, 109)), ("!", (90, 170, 255), 120, 137, "Soldat : badge", (99, 138.5)),
    ("F", (255, 110, 40), 138, 112, "Cocktail sur le tas", (133, 123.5)), ("G", (255, 110, 40), 146, 116, "Gaz : brûler la Couveuse", (159, 108.5)),
    ("E", (90, 170, 255), 181, 112, "Escalier de secours", (176, 101)),
]
SOINS = [(16, 38), (45, 39), (69, 8), (104, 24), (117, 43), (155, 25), (137, 79), (73, 93), (45, 127), (121, 126), (128, 113), (173, 132)]
BALLES = [(21, 22), (74, 15), (108, 24), (117, 25), (173, 20), (114, 72), (37, 73), (63, 119), (113, 138), (130, 127)]
NOTES = [(75, 27, "BARBELÉS ET ÉPAVES", BLANC), (71, 70.5, "COULOIR EFFONDRÉ", GRIS), (48, 137, "Bureau des médecins (facultatif)", BLANC),
         (7, 24.5, "Steve", ROUGE), (94, 130, "2 portes closes : explosifs", ENNEMIS["X"][0])]

CARTES = [
    ("1 min 30", "Planque de nuit. Enfermer Steve.", "Aucun.", "Agir sur la porte.", "La porte, à clé."),
    ("2 min", "Contourner le barrage de l'avenue.", "4 marcheurs.", "Contourner ou tirer. Steve à la radio.", "La planque."),
    ("2 min", "Vitrines, verre au sol, noir entre deux lampes vertes.", "3 marcheurs, dont un couché.", "Les lunettes de vision nocturne.", "La porte d'entrée de la galerie."),
    ("1 min 30", "Souffle. Un cri vient des urgences.", "2 marcheurs, évitables.", "Aucune : respiration.", "La sortie de la galerie."),
    ("1 min 30", "Accueil. La radio ment.", "1 hurleur, derrière la vitre.", "Le voir avant de l'affronter.", "L'entrée des urgences."),
    ("3 min", "Lits et paravents, puis les box.", "4 marcheurs. 6 arrivées.", "Tuer le hurleur quand il inspire.", "La porte vitrée, puis celle des box."),
    ("1 min 30", "Prendre le registre. Le courant saute.", "1 marcheur, de dos.", "Ramasser le registre.", "Les admissions, puis le sous-sol."),
    ("2 min", "Draps, machines, lampes rouges. Trappe.", "3 marcheurs. 4 arrivées (1 sprinteur).", "Batterie des lunettes. Écouter.", "La trappe de service."),
    ("3 min", "Chaudières, tiroirs de la morgue, tableau.", "5 marcheurs. 4 arrivées.", "Rétablir le courant (6 s).", "Les portes, jusqu'au monte-charge."),
    ("2 min 30", "Trouver de quoi ralentir l'infection.", "2 cracheurs, 3 marcheurs. 8 arrivées.", "Esquiver les crachats. Infection.", "La porte du sas."),
    ("2 min", "Onze portes. Trouver la chambre 12.", "3 marcheurs, 1 explosif seul. 4 arrivées.", "Abattre l'explosif de loin.", "La porte du couloir."),
    ("1 min 30", "Une lampe chaude. Le soldat, seul.", "Aucun.", "Prendre le badge d'accès.", "Rien : cul-de-sac, rien ne presse."),
    ("2 min", "Fuir le couloir, puis brûler le tas.", "2 explosifs, 1 sprinteur.", "Refermer la porte. Cocktail.", "La porte à badge, sur les explosifs."),
    ("3 min", "Arène en boucle, gaz. Sortir.", "La Couveuse et sa ponte.", "Le feu. Frapper quand elle gonfle.", "Sortie fermée tant qu'elle vit."),
]
TENSION = [(1, 1.5, [1]), (2, 2, [2]), (3, 2, [3]), (4, 1.5, [1]), (5, 1.5, [2]), (6, 3, [4]), (7, 1.5, [1]), (8, 2, [3]), (9, 3, [4]),
           (10, 2.5, [3]), (11, 2, [4]), (12, 1.5, [0]), (13, 2, [4, 1]), (14, 3, [5])]


def police(t, gras=True): return ImageFont.truetype("DejaVuSans-Bold.ttf" if gras else "DejaVuSans.ttf", t)


im = Image.new("RGB", (LARG, HAUT), FOND); d = ImageDraw.Draw(im)
boites = []                                               # (nom, rectangle) : etiquettes et symboles de la carte


def P(x, y): return OX + x * S, OY + y * S
def C(x, y): return OX + x * S + S / 2, OY + y * S + S / 2


def reserve(nom, r): boites.append((nom, r))


def etiquette(x, y, t, coul=BLANC, taille=22, fond=(8, 9, 12), bord=None, marge=6):
    X, Y = P(x, y); f = police(taille); l = d.textlength(t, font=f); r = (X - l / 2 - marge, Y - taille / 2 - marge, X + l / 2 + marge, Y + taille / 2 + marge)
    d.rounded_rectangle(r, 6, fill=fond, outline=bord, width=2); d.text((X, Y), t, fill=coul, font=f, anchor="mm"); reserve(t, r)
    return r


def symbole(x, y, genre, r=12, creux=False, note=True):
    X, Y = P(x, y); c = ENNEMIS[genre][0]; boite = (X - r, Y - r, X + r, Y + r)
    if creux: d.ellipse(boite, fill=(12, 12, 16), outline=c, width=4)
    elif genre == "S": d.polygon([(X, Y - r - 2), (X + r + 1, Y + r - 2), (X - r - 1, Y + r - 2)], fill=c, outline=(0, 0, 0))
    else: d.ellipse(boite, fill=c, outline=(0, 0, 0), width=2)
    if genre != "M": d.text((X, Y + (2 if genre == "S" else 0)), genre, fill=c if creux else (0, 0, 0), font=police(int(r * 1.15)), anchor="mm")
    if note: reserve("ennemi %s %s,%s" % (genre, x, y), boite)


def objet(X, Y, lettre, coul, r=14):
    d.rounded_rectangle((X - r, Y - r, X + r, Y + r), 4, fill=coul, outline=(0, 0, 0), width=2); d.text((X, Y), lettre, fill=(0, 0, 0), font=police(20), anchor="mm")


def soin(X, Y): d.rectangle((X - 9, Y - 9, X + 9, Y + 9), fill=(235, 240, 235)); d.rectangle((X - 2, Y - 7, X + 2, Y + 7), fill=(30, 160, 70)); d.rectangle((X - 7, Y - 2, X + 7, Y + 2), fill=(30, 160, 70))
def balles(X, Y):
    for k in (-6, 1): d.rectangle((X + k, Y - 4, X + k + 5, Y + 9), fill=(205, 160, 80)); d.polygon([(X + k, Y - 4), (X + k + 2.5, Y - 10), (X + k + 5, Y - 4)], fill=(230, 200, 130))


def fleche(a, b, coul, taille=15):
    ang = math.atan2(b[1] - a[1], b[0] - a[0]); m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    pt = lambda da, l: (m[0] + math.cos(ang + da) * l, m[1] + math.sin(ang + da) * l)
    d.polygon([pt(0, taille), pt(2.5, taille), pt(-2.5, taille)], fill=coul, outline=(0, 0, 0))


def carte():
    sombre = {(x, y) for x0, y0, x1, y1 in SOMBRE for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)}
    for y in range(H):
        for x in range(W):
            v = G[y][x]
            if v == VIDE: continue
            X, Y = P(x, y)
            d.rectangle((X, Y, X + S - 1, Y + S - 1), fill=MUR if v == PAROI else VITRE if v == VERRE else NOIR if (x, y) in sombre else SOL)
            if v == PLANCHER and (x, y) in sombre and (x + y) % 3 == 0: d.line((X, Y + S - 1, X + S - 1, Y), fill=(80, 84, 150), width=2)
    for k in range(46):                                    # gravats du couloir effondre
        x, y = 82 + (k * 7 % 23) * .43, 68.6 + (k * 5 % 11) * .38; X, Y = P(x, y); r = 4 + k % 5
        d.polygon([(X - r, Y + r), (X, Y - r), (X + r + 2, Y + r - 2)], fill=(120, 105, 90), outline=(60, 50, 45))
    for y in range(18, 42, 2):                               # fils barbeles
        X, Y = P(65, y); d.line((X + 4, Y + 4, X + 41, Y + 26), fill=(70, 55, 45), width=4); d.line((X + 41, Y + 4, X + 4, Y + 26), fill=(70, 55, 45), width=4)
    for x, y in PORTES_CLOSES:
        X, Y = P(x - 1, y); d.rectangle((X, Y, X + 3 * S, Y + S - 1), fill=ENNEMIS["X"][0])
    for a, b in zip(POCHE, POCHE[1:]):
        (x0, y0), (x1, y1) = P(*a), P(*b); n = int(math.dist((x0, y0), (x1, y1)) / 22) + 1
        for k in range(n): d.line((x0 + (x1 - x0) * k / n, y0 + (y1 - y0) * k / n, x0 + (x1 - x0) * (k + .55) / n, y0 + (y1 - y0) * (k + .55) / n), fill=CHEMIN, width=5)
    pts = [P(*p) for p in TRAJET]
    d.line(pts, fill=(0, 0, 0), width=17, joint="curve"); d.line(pts, fill=CHEMIN, width=10, joint="curve")
    for a, b in zip(pts, pts[1:]):
        if math.dist(a, b) > 95: fleche(a, b, CHEMIN, 19)
    for x0, y0, x1, y1, t, pos in FERME:
        X0, Y0 = P(x0, y0); X1, Y1 = P(x1 + 1, y1 + 1)
        if x0 == x1: X0, X1 = X0 - 2, X1 + 2
        else: Y0, Y1 = Y0 - 2, Y1 + 2
        d.rectangle((X0, Y0, X1, Y1), fill=ROUGE, outline=(255, 255, 255), width=2); reserve("barre " + t, (X0, Y0, X1, Y1))
    for g, x, y in POSES: symbole(x, y, g)
    for g, x, y, t in ARRIVEES:
        symbole(x, y, g, 17 if g == "B" else 14, creux=g != "B")
    for x, y in SOINS: X, Y = P(x, y); soin(X, Y); reserve("soin %s,%s" % (x, y), (X - 9, Y - 9, X + 9, Y + 9))
    for x, y in BALLES: X, Y = P(x, y); balles(X, Y); reserve("balles %s,%s" % (x, y), (X - 8, Y - 10, X + 8, Y + 10))
    for l, c, x, y, t, _ in OBJETS: X, Y = P(x, y); objet(X, Y, l, c); reserve("objet " + t, (X - 14, Y - 14, X + 14, Y + 14))
    for n, (x, y), _, _ in ETAPES:
        X, Y = P(x, y); r = 25; d.ellipse((X - r, Y - r, X + r, Y + r), fill=CHEMIN, outline=(0, 0, 0), width=4)
        d.text((X, Y), str(n), fill=(0, 0, 0), font=police(29), anchor="mm"); reserve("numero %d" % n, (X - r, Y - r, X + r, Y + r))
    # textes
    for n, _, (x, y), nom in ETAPES: etiquette(x, y, "%d. %s" % (n, nom), (0, 0, 0), 26, CHEMIN, marge=8)
    for x0, y0, x1, y1, t, (x, y) in FERME: etiquette(x, y, t, BLANC, 18, (150, 28, 32), marge=5)
    for l, c, _, _, t, (x, y) in OBJETS: etiquette(x, y, t, c, 19, bord=c, marge=5)
    for g, x, y, t in ARRIVEES:
        dx, dy = {"+ ponte (6 au plus)": (0, 3), "+2 X, 1 S": (0, -2.2)}.get(t, (3.2, 0))
        etiquette(x + dx, y + dy, t, ENNEMIS[g][0], 18, marge=3)
    for x, y, t, c in NOTES: etiquette(x, y, t, c, 18, marge=4)


def controle_dessin():
    pb = []
    for i, (n, a) in enumerate(boites):
        if a[0] < 0 or a[2] > LARG: pb.append("hors image : " + n)
        for m, b in boites[i + 1:]:
            if a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]: pb.append("chevauchement : %s / %s" % (n, m))
    textes = [(n, r) for n, r in boites if not n.startswith(("ennemi", "soin", "balles", "objet", "numero", "barre"))]
    for n, r in textes:
        for a, b in zip(TRAJET, TRAJET[1:]):
            for k in range(81):
                X, Y = P(a[0] + (b[0] - a[0]) * k / 80, a[1] + (b[1] - a[1]) * k / 80)
                if r[0] - 5 < X < r[2] + 5 and r[1] - 5 < Y < r[3] + 5: break
            else: continue
            pb.append("texte sur le trajet : " + n); break
    return pb


def coupe(t, f, largeur):
    lignes = [""]
    for mot in t.split():
        essai = (lignes[-1] + " " + mot).strip()
        if d.textlength(essai, font=f) <= largeur: lignes[-1] = essai
        else: lignes.append(mot)
    return lignes


def fiches(haut):
    d.text((60, haut), "LES 14 ÉTAPES", fill=BLANC, font=police(40), anchor="lm")
    l, h = 411, 370
    for i, ((n, _, _, nom), (duree, quoi, ennemis, meca, ferme)) in enumerate(zip(ETAPES, CARTES)):
        x, y = 60 + (i % 7) * (l + 2), haut + 40 + (i // 7) * (h + 14)
        d.rounded_rectangle((x, y, x + l - 12, y + h), 12, fill=(28, 31, 39), outline=(75, 81, 94), width=2)
        d.ellipse((x + 12, y + 12, x + 60, y + 60), fill=CHEMIN); d.text((x + 36, y + 36), str(n), fill=(0, 0, 0), font=police(27), anchor="mm")
        for k, t in enumerate(coupe(nom, police(22), l - 100)): d.text((x + 72, y + 16 + k * 27), t, fill=CHEMIN, font=police(22))
        d.text((x + 72, y + 16 + 27 * len(coupe(nom, police(22), l - 100))), duree, fill=GRIS, font=police(18, False))
        Y = y + 94
        for titre, texte, c in ((None, quoi, BLANC), ("Ennemis", ennemis, (255, 135, 120)), ("À faire", meca, (130, 195, 255)), ("Se ferme", ferme, (255, 90, 90))):
            if titre: d.text((x + 16, Y), titre.upper(), fill=c, font=police(16)); Y += 22
            for t in coupe(texte, police(19, False), l - 46): d.text((x + 16, Y), t, fill=BLANC, font=police(19, False)); Y += 25
            Y += 10
        assert Y <= y + h + 8, "fiche %d trop longue (%d)" % (n, Y - y)


def courbe(haut):
    d.text((60, haut), "COURBE DE TENSION  (largeur = durée visée, environ 29 min en tout)", fill=BLANC, font=police(40), anchor="lm")
    x0, x1, yb, u = 190, 2940, haut + 390, 58
    for v, t in enumerate(("calme", "1", "2", "3", "4", "pic 5")):
        d.line((x0, yb - v * u, x1, yb - v * u), fill=(55, 60, 70), width=2); d.text((x0 - 16, yb - v * u), t, fill=GRIS, font=police(20, False), anchor="rm")
    total = sum(t[1] for t in TENSION); x = x0; pts, num = [], []
    for n, duree, niveaux in TENSION:
        l = (x1 - x0) * duree / total
        for k, v in enumerate(niveaux): pts.append((x + l * (k + .5) / len(niveaux), yb - v * u))
        d.line((x, yb, x, yb + 12), fill=GRIS, width=2)
        d.text((x + l / 2, yb + 34), str(n), fill=CHEMIN, font=police(27), anchor="mm"); x += l
    d.polygon([(pts[0][0], yb), *pts, (pts[-1][0], yb)], fill=(92, 40, 40))
    d.line(pts, fill=(255, 100, 80), width=6, joint="curve")
    for X, Y in pts: d.ellipse((X - 9, Y - 9, X + 9, Y + 9), fill=CHEMIN, outline=(0, 0, 0), width=2)


def legende(haut):
    d.text((60, haut), "LÉGENDE", fill=BLANC, font=police(40), anchor="lm")
    f = police(23, False)
    def txt(x, y, t): d.text((x, y), t, fill=BLANC, font=f, anchor="lm")
    y = haut + 65; x = 80
    for g, (c, nom) in ENNEMIS.items():
        X, Y = x + 14, y
        d.ellipse((X - 14, Y - 14, X + 14, Y + 14), fill=c) if g != "S" else d.polygon([(X, Y - 16), (X + 15, Y + 12), (X - 15, Y + 12)], fill=c)
        if g != "M": d.text((X, Y + (2 if g == "S" else 0)), g, fill=(0, 0, 0), font=police(17), anchor="mm")
        txt(x + 38, y, nom); x += 85 + d.textlength(nom, font=f)
    d.ellipse((x, y - 14, x + 28, y + 14), outline=ENNEMIS["M"][0], width=4); txt(x + 40, y, "Cercle vide, +N : arrivées lancées par le script, hors de vue")
    y += 60; x = 80
    d.line((x, y, x + 70, y), fill=CHEMIN, width=10); fleche((x + 25, y), (x + 55, y), CHEMIN, 17); txt(x + 85, y, "Trajet unique"); x += 320
    for k in range(3): d.line((x + k * 25, y, x + k * 25 + 14, y), fill=CHEMIN, width=5)
    txt(x + 85, y, "Détour facultatif"); x += 360
    d.rectangle((x, y - 9, x + 44, y + 9), fill=ROUGE, outline=BLANC, width=2); txt(x + 58, y, "Se ferme ou bloque derrière le joueur"); x += 545
    d.rectangle((x, y - 15, x + 45, y + 15), fill=NOIR)
    for k in range(0, 45, 12): d.line((x + k, y + 15, x + k + 10, y - 15), fill=(80, 84, 150), width=2)
    txt(x + 58, y, "Zone sombre"); x += 270
    d.rectangle((x, y - 7, x + 45, y + 7), fill=VITRE); txt(x + 58, y, "Vitre"); x += 180
    d.rectangle((x, y - 7, x + 45, y + 7), fill=MUR); txt(x + 58, y, "Mur"); x += 170
    d.rectangle((x, y - 7, x + 45, y + 7), fill=ENNEMIS["X"][0]); txt(x + 58, y, "Porte close qui s'ouvre après le badge")
    y += 60; x = 80
    soin(x + 14, y); txt(x + 38, y, "Soin"); x += 160
    balles(x + 14, y); txt(x + 38, y, "Balles"); x += 180
    objet(x + 14, y, "R", (90, 170, 255)); txt(x + 38, y, "Objet ou mécanique (nommé sur le plan)"); x += 560
    objet(x + 14, y, "F", (255, 110, 40)); txt(x + 38, y, "Feu"); x += 160
    txt(x, y, "Échelle : 10 cases ="); d.line((x + 260, y, x + 260 + 10 * S, y), fill=BLANC, width=4)
    for X in (x + 260, x + 260 + 10 * S): d.line((X, y - 10, X, y + 10), fill=BLANC, width=4)


controle()
d.text((60, 55), "SOURDINE, chapitre 2 : L'HÔPITAL", fill=BLANC, font=police(56), anchor="lm")
d.text((60, 118), "Maquette à valider, rien n'est construit. Une seule ligne, de 1 à 14 : en haut vers l'est, au milieu vers l'ouest, en bas vers l'est.", fill=GRIS, font=police(30, False), anchor="lm")
carte()
pb = controle_dessin()
fiches(2495); courbe(3325); legende(3830)
os.makedirs(os.path.dirname(SORTIE), exist_ok=True); im.save(SORTIE)
print("ecrit", os.path.normpath(SORTIE), im.size)
print("\n".join(pb) if pb else "aucun chevauchement ; aucun raccourci")
