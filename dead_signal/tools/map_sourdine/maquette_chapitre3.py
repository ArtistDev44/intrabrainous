#!/usr/bin/env python3
"""Maquette du chapitre 3 (campagne/chapitre3_recit.md) : un seul dessin, a l'echelle en cases, pour valider avant de construire.
Lit la carte actuelle (files/maps/sourdine_3.gdsmap) sans la modifier, ajoute EN MEMOIRE les fermetures proposees, calcule le trajet
sur la grille et controle qu'aucun raccourci ne reste. Ecrit campagne/maquettes/chapitre3.png.
Usage : python3 maquette_chapitre3.py"""
import heapq, math, os, sys
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__)); DS = os.path.join(ICI, "..", "..")
sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
from PIL import Image, ImageDraw, ImageFont
import render_map as RM

# ---------------------------------------------------------------- la carte actuelle
m = RM.load_gdsmap(os.path.join(DS, "files", "maps", "sourdine_3.gdsmap"))
W, H, PAS = m["width"], m["height"], m["width"] + 1
case = lambda i: (i % PAS - 1, i // PAS - 1)
sol = {case(i) for i, t in m["tiles"] if t}
murs = {case(i): v for i, v in m["walls"] if v}
portes = [(d["x"] // 16, d["y"] // 16) for g in m["objects"] if "door" in g["class"] for d in g["data"]]
NIV = [(4, 108, 69, 145), (80, 108, 145, 145), (156, 108, 221, 145), (236, 108, 298, 150)]
def n(k, dx, dy): return (NIV[k][0] + dx, NIV[k][1] + dy)

# on ne garde que les grandes surfaces de sol (le generateur en seme aussi sous les arbres, hors des sentiers)
reste, sol_vu = sol - set(murs), set()
while reste:
    d = reste.pop(); tas, pile = [d], [d]
    while pile:
        x, y = pile.pop()
        for v in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if v in reste: reste.remove(v); tas.append(v); pile.append(v)
    if len(tas) > 25: sol_vu |= set(tas)

# ---------------------------------------------------------------- epaves et barbeles : ils arretent les corps
def empreinte(x, y, w, h, an, marge=4):
    cx, cy, c, s_ = x + w / 2, y + h / 2, math.cos(an), math.sin(an); r = int(math.hypot(w, h) / 32) + 2
    return {(i, j) for i in range(int(cx // 16) - r, int(cx // 16) + r + 1) for j in range(int(cy // 16) - r, int(cy // 16) + r + 1)
            if abs((i * 16 + 8 - cx) * c + (j * 16 + 8 - cy) * s_) <= w / 2 + marge and abs(-(i * 16 + 8 - cx) * s_ + (j * 16 + 8 - cy) * c) <= h / 2 + marge}
EPAVES, BARBELES = set(), set()
for g in m["objects"]:
    for o in g["data"]:
        if g["class"] == "invisible_wall_seethrough": BARBELES |= empreinte(o["x"], o["y"], o["w"], o["h"], 0, 6)
        elif g["class"] == "map_obstacle" and any(k in str(o.get("quad", "")).lower() for k in ("car", "barrel")): EPAVES |= empreinte(o["x"], o["y"], o["w"], o["h"], o.get("angle", 0), 2)

# ---------------------------------------------------------------- les fermetures
def travers(x, y, dx, dy):
    """Cases d'une barriere qui traverse le passage en (x, y), dans la direction (dx, dy), jusqu'aux bords."""
    out = set()
    for s in (1, -1):
        k = 0 if s == 1 else 1
        while k < 25:
            c = (round(x + dx * s * k), round(y + dy * s * k))
            if c not in sol_vu: break
            out |= {c, (c[0] + 1, c[1])} if dx and dy else {c}
            k += 1
    return out

SUD_ = travers(183, 36, 1, -1)                 # portail du sentier sud (ferme a l'aller)
RUIS = travers(182, 20, 1, 1)                  # portail du ruisseau (ferme au retour)
EPIC = travers(148, 27, 0, 1)                  # incendie de l'epicerie (nouveau)
A1 = travers(*n(0, 26, 12), 0, 1); G1 = travers(*n(0, 39, 33), 0, 1)
G2 = travers(*n(1, 14, 33), 0, 1)
A3 = travers(*n(2, 26, 12), 0, 1); G3 = travers(*n(2, 39, 33), 0, 1)
DORT = {n(1, 18, 16), n(1, 19, 16), n(1, 20, 16), n(1, 21, 16), n(1, 22, 16)}
FEUX = BARBELES & sol_vu                       # les coupures deja dans la carte
CAMP = {(21, 61), (22, 61)}                    # la porte de la planque : on y arrive, on ne la passe pas

FIXE = set(murs) | EPAVES | FEUX | EPIC | A1 | G1 | G2 | A3 | G3
ALLER = FIXE | SUD_ | {(168, y) for y in range(20, 36)} | {(167, y) for y in range(24, 31)}
RETOUR = FIXE | RUIS

SOL_P = sol | set(portes)
def chemin(bloc, a, z, marge=True):
    a, z = (int(a[0]), int(a[1])), (int(z[0]), int(z[1]))
    pres = lambda c: sum((c[0] + i, c[1] + j) in bloc or (c[0] + i, c[1] + j) not in SOL_P for i in (-2, -1, 0, 1, 2) for j in (-2, -1, 0, 1, 2))
    libre = lambda c: c not in bloc and (c in sol or c in portes)
    dist, pred, q = {a: 0}, {}, [(0, a)]
    while q:
        d, c = heapq.heappop(q)
        if c == z: break
        if d > dist[c]: continue
        for i, j in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            v = (c[0] + i, c[1] + j)
            if not libre(v) or (i and j and not (libre((c[0] + i, c[1])) and libre((c[0], c[1] + j)))): continue
            nd = d + math.hypot(i, j) * (1 + (.22 * pres(v) if marge else 0))
            if nd < dist.get(v, 1e18): dist[v] = nd; pred[v] = c; heapq.heappush(q, (nd, v))
    if z not in dist: return None
    out = [z]
    while out[-1] != a: out.append(pred[out[-1]])
    return out[::-1]

# ---------------------------------------------------------------- controle des raccourcis
def disque(c, r): return {(c[0] + i, c[1] + j) for i in range(-r, r + 1) for j in range(-r, r + 1)}
def bloc_rect(k, a, b, c, d): return {n(k, i, j) for i in range(a, c) for j in range(b, d)}
CONTROLES = [
    ("le poste ne s'atteint que par le ruisseau", ALLER, (178, 27), (228, 26), disque((200, 11), 6)),
    ("niveau 1 : il faut traverser la salle radio", FIXE, n(0, 5, 22), n(0, 61, 22), bloc_rect(0, 13, 17, 51, 30)),
    ("niveau 2 : un seul couloir vers le hall", FIXE | DORT, n(1, 5, 22), n(1, 61, 22), disque(n(1, 30, 12), 4)),
    ("niveau 3 : il faut traverser le laboratoire", FIXE, n(2, 5, 22), n(2, 61, 22), bloc_rect(2, 13, 17, 51, 30)),
    ("retour : seul le sentier du camion ramene", RETOUR, (222, 34), (170, 27), disque((197, 46), 8)),
    ("retour : la maison est le seul trou", RETOUR, (164, 27), (23, 61), {(x, y) for x in range(117, 149) for y in range(50, 77)}),
]
echecs = [nom for nom, b, a, z, interdit in CONTROLES if chemin(b | interdit, a, z, False) or not chemin(b, a, z, False)]
if echecs: sys.exit("RACCOURCI ou route coupee : " + " / ".join(echecs))

# ---------------------------------------------------------------- toile
IW, IH, S = 3200, 3250, 9.7
ORI = [(50 - 4 * S + 0, 1330 - 108 * S), (50 + 795 - 80 * S, 1330 - 108 * S), (50 + 1590 - 156 * S, 1330 - 108 * S), (50 + 2385 - 236 * S, 1330 - 108 * S)]
HAUT = (50, 180)
def P(x, y):
    if y < 104: return (HAUT[0] + x * S, HAUT[1] + y * S)
    k = 0 if x < 75 else 1 if x < 150 else 2 if x < 228 else 3
    return (ORI[k][0] + x * S, ORI[k][1] + y * S)

FOND, SOLC, MURC, BATI, TXT, GRIS = (16, 18, 23), (62, 66, 76), (190, 184, 170), (36, 38, 46), (236, 236, 232), (150, 154, 164)
OR, CYAN, ROUGE_F = (255, 196, 40), (60, 220, 255), (255, 70, 60)
im = Image.new("RGB", (IW, IH), FOND); d = ImageDraw.Draw(im, "RGBA")
_f = {}
def F(t, gras=True):
    if (t, gras) not in _f: _f[t, gras] = ImageFont.truetype("DejaVuSans-Bold.ttf" if gras else "DejaVuSans.ttf", t)
    return _f[t, gras]
BOITES = []          # (boite, nom) : textes et pastilles poses sur les plans, pour detecter les chevauchements
def reserve(b, nom): BOITES.append((b, nom))

def T(x, y, t, taille=22, coul=TXT, ancre="lm", fond=None, bord=None, gras=True, pad=5, suivi=True):
    f = F(taille, gras); b = d.textbbox((x, y), t, font=f, anchor=ancre)
    bb = (b[0] - pad, b[1] - pad, b[2] + pad, b[3] + pad)
    if fond: d.rounded_rectangle(bb, 5, fill=fond, outline=bord, width=2)
    d.text((x, y), t, font=f, fill=coul, anchor=ancre)
    if suivi: reserve(bb if fond else b, t)
    return bb

# ---- sols et murs
FORET = lambda x, y: 168 <= x < 236 and y < 80
for (x, y) in sol_vu:
    X, Y = P(x, y); d.rectangle((X, Y, X + S, Y + S), fill=(52, 56, 42) if FORET(x, y) else SOLC)
for (x, y), v in murs.items():
    X, Y = P(x, y); d.rectangle((X, Y, X + S, Y + S), fill=(46, 112, 62) if v == 17 else (120, 130, 140) if v == 22 else MURC)
for x, y in portes:
    X, Y = P(x, y); d.rectangle((X - 2, Y - 2, X + S + 2, Y + S + 2), fill=(176, 122, 72))
# gros obstacles (vehicules, piliers)
tex = None
for g in m["objects"]:
    if g["class"] != "map_obstacle": continue
    for o in g["data"]:
        q = str(o.get("quad", "")).lower()
        if any(k in q for k in ("tank", "truck", "car_", "apc", "btr", "humvee", "van")):
            tex = tex or RM.Textures([os.path.join(DS, "files", "textures", "world")])
            v = tex.get(o["quad"])
            if v is None: continue
            v = v.rotate(-math.degrees(o.get("angle", 0)), expand=True); cx, cy = o["x"] + (o.get("w") or tex.q[o["quad"]][3]) / 2, o["y"] + (o.get("h") or tex.q[o["quad"]][4]) / 2
            X, Y = P(cx / 16, cy / 16); v = v.resize((max(1, int(v.width * S / 16)), max(1, int(v.height * S / 16))))
            im.paste(v, (int(X - v.width / 2), int(Y - v.height / 2)), v.point(lambda p: p))

# ---- zones sombres (hachures bleues)
def sombre(x0, y0, x1, y1):
    X0, Y0 = P(x0, y0); X1, Y1 = P(x1, y1); w, h = int(X1 - X0), int(Y1 - Y0)
    c = Image.new("RGBA", (w, h), (10, 10, 45, 120)); e = ImageDraw.Draw(c)
    for k in range(-h, w, 18): e.line((k, h, k + h, 0), fill=(120, 130, 255, 120), width=3)
    im.paste(c, (int(X0), int(Y0)), c)
sombre(249, 57, 276, 70)                                       # hangar
sombre(*n(0, 40, 31), *n(0, 56, 36))                           # gaine niveau 1
sombre(*n(2, 13, 17), *n(2, 51, 30))                           # laboratoire
sombre(*n(2, 41, 31), *n(2, 56, 36))

# ---- trajet
def lisse(p):
    pts = [P(x + .5, y + .5) for x, y in p]
    for _ in range(3): pts = [pts[0]] + [tuple((pts[i - 1][k] + 2 * pts[i][k] + pts[i + 1][k]) / 4 for k in (0, 1)) for i in range(1, len(pts) - 1)] + [pts[-1]]
    return pts
ROUTES = []
def route(points, bloc, coul, pointille=False, large=9, fleches=True):
    p = []
    for a, z in zip(points, points[1:]):
        c = chemin(bloc, a, z)
        if c is None: sys.exit("trajet coupe entre %s et %s" % (a, z))
        p += c if not p else c[1:]
    pts = lisse(p); ROUTES.append(pts)
    if pointille:
        for i in range(0, len(pts) - 1, 4): d.line(pts[i:i + 3], fill=coul, width=large, joint="curve")
    else:
        d.line(pts, fill=(0, 0, 0, 170), width=large + 5, joint="curve"); d.line(pts, fill=coul, width=large, joint="curve")
    if fleches:
        cumul = 0
        for i in range(1, len(pts) - 3):
            cumul += math.dist(pts[i - 1], pts[i])
            if cumul > 130:
                cumul = 0; a, z = pts[i - 2], pts[i + 2]; an = math.atan2(z[1] - a[1], z[0] - a[0]); x, y = pts[i]
                d.polygon([(x + 17 * math.cos(an), y + 17 * math.sin(an)), (x + 14 * math.cos(an + 2.45), y + 14 * math.sin(an + 2.45)), (x + 14 * math.cos(an - 2.45), y + 14 * math.sin(an - 2.45))], fill=coul, outline=(0, 0, 0))

# aller
route([(178, 27), (184, 16), (200, 11), (216, 15), (224, 27), (228, 26), (228, 22)], ALLER, OR)
route([(228, 22), (229, 28), (237, 30), (262, 31), (283, 30), (298, 30), (309, 30)], ALLER - SUD_ | SUD_, OR)
route([n(0, 5, 22), n(0, 9, 13), n(0, 20, 13), n(0, 20, 17), n(0, 30, 26), n(0, 42, 29), n(0, 43, 33), n(0, 54, 30), n(0, 55, 22), n(0, 61, 22)], FIXE, OR)
route([n(1, 5, 22), n(1, 9, 13), n(1, 30, 12), n(1, 45, 11), n(1, 45, 6)], FIXE | DORT, OR)
route([n(1, 46, 6), n(1, 46, 12), n(1, 54, 16), n(1, 55, 22), n(1, 61, 22)], FIXE | DORT, OR)
route([n(2, 5, 22), n(2, 9, 13), n(2, 20, 13), n(2, 20, 17), n(2, 32, 24), n(2, 42, 29), n(2, 43, 33), n(2, 54, 30), n(2, 55, 22), n(2, 61, 22)], FIXE, OR)
route([n(3, 5, 22), n(3, 10, 9), n(3, 16, 9), n(3, 22, 19), n(3, 35, 19), n(3, 50, 21), n(3, 60, 21)], FIXE, OR)
# detour facultatif par le hangar
route([(244, 33), (246, 63), (262, 63), (280, 63), (287, 46), (292, 31)], ALLER, (255, 220, 130, 200), True, 5, False)
# retour
route([(296, 63), (291, 63), (284, 46), (270, 34), (252, 30), (237, 30)], RETOUR, CYAN)
route([(237, 30), (229, 31), (222, 35), (212, 46), (197, 46), (186, 40), (176, 29), (169, 27)], RETOUR, CYAN)
route([(169, 27), (164, 27), (157, 33), (157, 45), (152, 58), (140, 58), (130, 58), (129, 63), (127, 70), (120, 68)], RETOUR, CYAN)
route([(120, 68), (100, 67), (60, 67), (33, 67), (23, 61)], RETOUR, CYAN)

# ---- barrieres
def barriere(cases, coul=ROUGE_F, feu=False):
    for x, y in cases:
        X, Y = P(x, y); d.rectangle((X, Y, X + S, Y + S), fill=(255, 130, 20) if feu else coul)
        if feu and (x + y) % 3 == 0: d.ellipse((X - 1, Y - 1, X + S * .8, Y + S * .8), fill=(255, 220, 80))
barriere(FEUX, feu=True); barriere(EPIC, feu=True)
for c in (A1, G1, G2, A3, G3, SUD_, RUIS): barriere(c)
barriere(DORT)
barriere({(167, y) for y in (26, 27, 28)}); barriere({(236, y) for y in range(29, 32)}); barriere({n(3, 12, y) for y in (7, 8, 9, 10, 32, 33, 34, 35)})
barriere({(x, 61 + j) for x in (19,) for j in (-1, 0, 1)})

def cadenas(x, y, quand):
    """Pastille rouge : cadenas + numero de l'etape ou le passage se ferme."""
    X, Y = P(x, y); t = str(quand); l = d.textlength(t, font=F(21))
    b = (X - 20 - l / 2, Y - 17, X + 20 + l / 2, Y + 17); d.rounded_rectangle(b, 8, fill=(200, 40, 40), outline=(255, 255, 255), width=2)
    cx = b[0] + 14; d.arc((cx - 6, Y - 12, cx + 6, Y + 2), 180, 360, fill="white", width=3); d.rectangle((cx - 8, Y - 3, cx + 8, Y + 9), fill="white")
    d.text((cx + 12, Y), t, font=F(21), fill="white", anchor="lm"); reserve(b, "cadenas %s %d,%d" % (t, x, y))

# ---- ennemis
def ennemi(x, y, genre="m", dort=False):
    X, Y = P(x, y)
    r = {"m": 8, "s": 10, "c": 10, "h": 11, "T": 19, "B": 27, "r": 11, "v": 8}[genre]
    if genre == "m": d.ellipse((X - r, Y - r, X + r, Y + r), fill=(232, 60, 55), outline=(255, 255, 255), width=2)
    elif genre == "v": d.ellipse((X - r, Y - r, X + r, Y + r), fill=(16, 18, 23), outline=(255, 90, 80), width=3)
    elif genre == "r":
        d.ellipse((X - r, Y - r, X + r, Y + r), fill=(120, 20, 30), outline=(255, 255, 255), width=2)
        d.line((X, Y + 6, X, Y - 6), fill="white", width=3); d.polygon([(X, Y - 9), (X - 6, Y - 1), (X + 6, Y - 1)], fill="white")
    elif genre == "s": d.polygon([(X, Y - r), (X + r, Y + r - 2), (X - r, Y + r - 2)], fill=(255, 140, 30), outline=(255, 255, 255))
    elif genre == "c": d.rectangle((X - r + 1, Y - r + 1, X + r - 1, Y + r - 1), fill=(90, 210, 80), outline=(255, 255, 255), width=2)
    elif genre == "h": d.polygon([(X, Y - r), (X + r, Y), (X, Y + r), (X - r, Y)], fill=(185, 95, 235), outline=(255, 255, 255))
    elif genre == "T":
        d.ellipse((X - r, Y - r, X + r, Y + r), fill=(130, 20, 25), outline=(255, 120, 100), width=4); d.text((X, Y), "z" if dort else "C", font=F(22), fill="white", anchor="mm")
    elif genre == "B":
        d.regular_polygon((X, Y, r), 6, fill=(150, 10, 20), outline=(255, 255, 255)); d.text((X, Y), "B", font=F(28), fill="white", anchor="mm")
    reserve((X - r, Y - r, X + r, Y + r), "ennemi %s %d,%d" % (genre, x, y))

def corps(x, y):
    X, Y = P(x, y); d.line((X - 9, Y - 9, X + 9, Y + 9), fill=(120, 230, 140), width=5); d.line((X - 9, Y + 9, X + 9, Y - 9), fill=(120, 230, 140), width=5)
    reserve((X - 9, Y - 9, X + 9, Y + 9), "corps %d,%d" % (x, y))

def objet(x, y, texte, dx=0, dy=0, ancre="mm"):
    """Etiquette claire : un objet ou une mecanique. (x, y) = l'endroit en cases ; dx, dy = decalage de l'etiquette en pixels."""
    X, Y = P(x, y)
    if dx or dy: d.line((X, Y, X + dx, Y + dy), fill=(250, 245, 210), width=2)
    d.polygon([(X, Y - 7), (X + 7, Y), (X, Y + 7), (X - 7, Y)], fill=(255, 250, 200), outline=(0, 0, 0))
    T(X + dx, Y + dy, texte, 21, (20, 20, 20), ancre, fond=(250, 240, 190), bord=(0, 0, 0))

def lieu(x, y, num, nom, dx=0, dy=0, cote="d", en=None):
    """Numero d'etape pose sur la route, nom a cote (cote : d, g, h, b)."""
    X, Y = P(x, y); X += dx; Y += dy; r = 27; coul = OR if num <= 10 else CYAN
    d.ellipse((X - r, Y - r, X + r, Y + r), fill=coul, outline=(0, 0, 0), width=4); d.text((X, Y), str(num), font=F(31), fill=(0, 0, 0), anchor="mm"); reserve((X - r, Y - r, X + r, Y + r), "etape %d" % num)
    if nom is None: return
    pos = {"d": (X + 37, Y, "lm"), "g": (X - 37, Y, "rm"), "h": (X, Y - 56, "mm"), "b": (X, Y + 56, "mm")}[cote]
    if en:
        pos = (*P(*en), "mm"); d.line((X, Y, pos[0], pos[1]), fill=coul, width=2)
        d.ellipse((X - r, Y - r, X + r, Y + r), fill=coul, outline=(0, 0, 0), width=4); d.text((X, Y), str(num), font=F(31), fill=(0, 0, 0), anchor="mm")
    T(pos[0], pos[1], nom, 27, coul, pos[2], fond=(8, 9, 12), bord=coul, pad=7)

def portail(x, y, lettre, texte, dx, dy, ancre="mm"):
    X, Y = P(x, y)
    d.ellipse((X - 19, Y - 19, X + 19, Y + 19), fill=(255, 255, 255), outline=(0, 0, 0), width=3); d.text((X, Y), lettre, font=F(25), fill=(0, 0, 0), anchor="mm"); reserve((X - 19, Y - 19, X + 19, Y + 19), "portail " + lettre)
    if texte: T(X + dx, Y + dy, texte, 22, TXT, ancre, fond=(8, 9, 12), bord=(255, 255, 255))

# ================================================================ pose des elements
# 1. lisiere et ruisseau
X, Y = P(178, 27); d.ellipse((X - 15, Y - 15, X + 15, Y + 15), fill=(120, 255, 120), outline=(0, 0, 0), width=4); reserve((X - 15, Y - 15, X + 15, Y + 15), "depart")
T(X + 30, Y, "DÉPART", 24, (120, 255, 120), "lm", fond=(8, 9, 12))
ennemi(181, 16); ennemi(193, 8); ennemi(204, 15); corps(188, 17); corps(197, 15)
lieu(200, 11, 1, "La lisière et le ruisseau", en=(184, 1.5))
cadenas(167, 21, 1); cadenas(188, 35, 1)
# 2. poste de garde
objet(232, 19, "Badge + Plan de l'essai", 92, -36, "lm"); objet(228, 28, "Tourelle offerte", 0, 185)
for c in ((213, 19), (210, 23), (214, 24), (210, 18), (217, 22), (218, 26)): ennemi(*c, "v")
lieu(227.5, 17.5, 2, "Le poste de garde", en=(250, 3))
# 3. cour
ennemi(271, 27, "T", True)
for c in ((258, 36), (266, 46), (286, 24), (284, 52)): ennemi(*c)
ennemi(258, 66); ennemi(270, 60)
objet(245, 24, "Mitrailleuses vers la grille", 60, -116, "lm")
lieu(262, 31, 3, "La cour aux chars", en=(263, 54))
cadenas(236, 24, 3)
T(*P(258, 76), "Hangar sombre : détour facultatif", 22, (170, 180, 255), "mm", fond=(8, 9, 12))
portail(309, 30, "A", "Bunker : escalier", 12, -55, "rm")
# 11. garage
portail(299, 63, "E", "", 0, 0)
X, Y = P(299, 63); d.line((X, Y + 19, X, P(299, 80)[1]), fill="white", width=2); T(*P(314, 80), "Garage : retour à l'air libre", 22, TXT, "rm", fond=(8, 9, 12), bord=(255, 255, 255))
ennemi(286, 57, "T")
for c in ((291, 53), (279, 50), (276, 39), (264, 24), (256, 24), (248, 38)): ennemi(*c)
lieu(284, 46, 11, "Le garage et la cour", 30, -10, "d")
T(*P(314, 86), "Chrono : STEVE 10:00", 24, (255, 255, 255), "rm", fond=(200, 40, 40))
cadenas(295, 58, 11); cadenas(236, 37, 11)
# 12. sentier du camion
ennemi(205, 49); ennemi(190, 40); ennemi(218, 39); corps(209, 50)
objet(207, 42, "Camion, valises", 0, -46)
lieu(197, 46, 12, "Le sentier du camion", -5, 40, "b")
cadenas(175.5, 19, 12)
# 13. barrage et maison
for c in ((161, 33), (154, 38), (161, 44), (154, 50), (147, 55), (140, 61), (134, 56), (124, 62)): ennemi(*c)
ennemi(155, 68, "T"); ennemi(159, 57, "s"); ennemi(155, 29, "s")
objet(130, 72, "Planches : on referme les portes", 90, 76, "mm")
lieu(157, 45, 13, "Le barrage et la maison", -55, 0, "g")
cadenas(145, 18, 13); cadenas(159.5, 22, 13)
T(*P(128, 37), "Incendie : épicerie coupée", 22, (255, 190, 90), "mm", fond=(8, 9, 12))
# 14. rue du sud
for c in ((98, 71), (84, 64), (66, 71), (52, 63), (40, 71), (27, 66)): ennemi(*c)
objet(115.2, 73.4, "Fusil de Steve (toit, hors d'atteinte)", -230, 66, "mm")
lieu(75, 67, 14, "La rue du sud et la porte", 0, -40, "h")
cadenas(23, 55, 14)
X, Y = P(19.5, 61.5); d.line((X, Y + 8, X, Y + 165), fill=(250, 245, 210), width=2)
T(X - 8, Y + 185, "FIN : la porte de Steve", 26, (0, 0, 0), "lm", fond=(120, 255, 120), bord=(0, 0, 0))

# ---- niveaux
TITRES = ["NIVEAU 1  -  sas et salle radio", "NIVEAU 2  -  armurerie et monte-charge", "NIVEAU 3  -  laboratoire", "NIVEAU 4  -  le quai"]
for k, t in enumerate(TITRES): T(P(*n(k, 0, 0))[0], 1285, t, 29, (255, 224, 150), "lm")
# niveau 1
portail(*n(0, 5, 22), "A", "", 0, 0)
ennemi(*n(0, 8, 5)); ennemi(*n(0, 19, 4)); ennemi(*n(0, 32, 5)); ennemi(*n(0, 16, 13), "r")
T(*P(*n(0, 37.5, 12.5)), "Plafond effondré", 21, (255, 150, 140), "mm", fond=(8, 9, 12))
lieu(*n(0, 9, 15), 4, None)
objet(*n(0, 30, 24), "Bande radio", -95, 115, "mm")
ennemi(*n(0, 16, 27)); ennemi(*n(0, 36, 22))
for c in ((45, 20), (47, 25), (37, 27)): ennemi(*n(0, *c), "r")
lieu(*n(0, 25, 21.5), 5, None)
cadenas(*n(0, 16, 20), 5)
T(*P(*n(0, 48, 40)), "Gaine sombre", 21, (170, 180, 255), "mm", fond=(8, 9, 12))
portail(*n(0, 61, 22), "B", "monte-charge", -6, -62, "mm")
# niveau 2
portail(*n(1, 5, 22), "B", "", 0, 0)
ennemi(*n(1, 26, 14)); ennemi(*n(1, 36, 11)); ennemi(*n(1, 27, 23)); ennemi(*n(1, 40, 23))
objet(*n(1, 41, 4), "Fusil AR-15 + soin", -45, 0, "rm")
lieu(*n(1, 45, 8), 6, None)
cadenas(*n(1, 17, 23), 6)
objet(*n(1, 61, 14), "Ordre signé", -4, -44, "mm")
lieu(*n(1, 56, 28), 7, None)
ennemi(*n(1, 20, 33), "s"); ennemi(*n(1, 26, 33), "c"); ennemi(*n(1, 32, 33)); ennemi(*n(1, 38, 33), "T"); ennemi(*n(1, 44, 33), "h")
ennemi(*n(1, 12, 13), "v"); ennemi(*n(1, 16, 16), "v"); ennemi(*n(1, 22, 12), "c"); ennemi(*n(1, 32, 14), "s")
T(*P(*n(1, 28, 39.5)), "Vagues par le couloir ET la gaine", 21, (255, 150, 140), "mm", fond=(8, 9, 12))
portail(*n(1, 61, 22), "C", "", 0, 0)
# niveau 3
portail(*n(2, 5, 22), "C", "", 0, 0)
objet(*n(2, 32, 24), "Antidote (point de reprise)", -110, 82, "mm")
for c in ((17, 26), (47, 20), (46, 27), (18, 20)): ennemi(*n(2, *c))
lieu(*n(2, 37, 21), 8, None)
T(*P(*n(2, 33, 5)), "Silence : un plateau tombe", 21, TXT, "mm", fond=(8, 9, 12))
portail(*n(2, 61, 22), "D", "escalier", -6, 52, "mm")
# niveau 4
portail(*n(3, 5, 22), "D", "", 0, 0)
objet(*n(3, 6, 5), "Rapport : le feu", -4, -0, "lm")
objet(*n(3, 4, 30), "Cocktails + soins", -4, 0, "lm")
corps(*n(3, 8, 37))
lieu(*n(3, 7, 16), 9, None)
ennemi(*n(3, 38, 27), "B")
lieu(*n(3, 27, 19), 10, None)
for k, noms in enumerate(([(4, "Le sas"), (5, "La salle radio")], [(6, "L'armurerie"), (7, "Tenir 150 s")], [(8, "Le laboratoire")], [(9, "La réserve"), (10, "Le Blindé")])):
    x, y = P(*n(k, 0, 0))[0], P(*n(k, 0, 0))[1] + 43 * S + 62
    for num, nom in noms:
        d.ellipse((x, y - 23, x + 46, y + 23), fill=OR); d.text((x + 23, y), str(num), font=F(26), fill=(0, 0, 0), anchor="mm"); reserve((x, y - 23, x + 46, y + 23), "bas %d" % num)
        x = T(x + 56, y, nom, 27, OR)[2] + 24
cadenas(*n(3, 16, 34), 10)
T(*P(*n(3, 33, 39)), "Seul : aucune vague", 21, (255, 150, 140), "mm", fond=(8, 9, 12))
portail(*n(3, 60, 21), "E", "vers le garage", -8, 52, "mm")

# ================================================================ titre
T(50, 52, "CHAPITRE 3 : LE BUNKER", 62, (255, 224, 150), suivi=False)
T(50, 122, "Maquette à valider. Un seul trajet, 14 étapes, 29 min : suivre les numéros. Entrer, descendre quatre niveaux, rapporter l'antidote à Steve.", 30, suivi=False, gras=False)
def echant(x, y, coul, t):
    d.line((x, y, x + 90, y), fill=coul, width=12); d.polygon([(x + 108, y), (x + 84, y - 16), (x + 84, y + 16)], fill=coul); T(x + 122, y, t, 30, coul, suivi=False)
echant(1960, 52, OR, "ALLER : étapes 1 à 10"); echant(2560, 52, CYAN, "RETOUR : étapes 11 à 14")
T(3150, 122, "Lettres A à E : escaliers et monte-charges, à sens unique", 26, TXT, "rm", suivi=False)
d.line((40, 1230, IW - 40, 1230), fill=(90, 94, 104), width=3)
T(60, 1230, "SOUS TERRE (même échelle)", 24, GRIS, fond=FOND, suivi=False)
# echelle
x0, y0 = P(196, 84); d.line((x0, y0, x0 + 20 * S, y0), fill="white", width=4)
for k in (x0, x0 + 20 * S): d.line((k, y0 - 9, k, y0 + 9), fill="white", width=4)
T(x0 + 10 * S, y0 + 24, "20 cases", 22, TXT, "mm")

# ---- legende
LY = 1900
d.rounded_rectangle((40, LY - 38, IW - 40, LY + 82), 10, fill=(27, 30, 38))
def leg(x, y, dessin, texte):
    dessin(x, y); T(x + 30, y, texte, 23, suivi=False, gras=False)
def pt(coul, forme):
    def f(X, Y):
        if forme == "o": d.ellipse((X - 10, Y - 10, X + 10, Y + 10), fill=coul, outline="white", width=2)
        elif forme == "v": d.ellipse((X - 10, Y - 10, X + 10, Y + 10), fill=(16, 18, 23), outline=coul, width=3)
        elif forme == "t": d.polygon([(X, Y - 12), (X + 12, Y + 9), (X - 12, Y + 9)], fill=coul, outline="white")
        elif forme == "c": d.rectangle((X - 10, Y - 10, X + 10, Y + 10), fill=coul, outline="white", width=2)
        elif forme == "l": d.polygon([(X, Y - 13), (X + 13, Y), (X, Y + 13), (X - 13, Y)], fill=coul, outline="white")
        elif forme == "x": d.line((X - 9, Y - 9, X + 9, Y + 9), fill=coul, width=5); d.line((X - 9, Y + 9, X + 9, Y - 9), fill=coul, width=5)
        elif forme == "b": d.rectangle((X - 7, Y - 16, X + 7, Y + 16), fill=coul)
    return f
def gros(t, coul):
    def f(X, Y): d.ellipse((X - 15, Y - 15, X + 15, Y + 15), fill=coul, outline=(255, 120, 100), width=3); d.text((X, Y), t, font=F(19), fill="white", anchor="mm")
    return f
for i, (f, t) in enumerate([(pt((232, 60, 55), "o"), "marcheur posé"), (pt((255, 90, 80), "v"), "arrive en vague"), (pt((255, 140, 30), "t"), "sprinteur"), (pt((90, 210, 80), "c"), "cracheur"), (pt((185, 95, 235), "l"), "hurleur"),
                             (gros("C", (130, 20, 25)), "colosse (z : endormi)"), (gros("B", (150, 10, 20)), "Blindé (boss)"), (lambda X, Y: (d.ellipse((X - 11, Y - 11, X + 11, Y + 11), fill=(120, 20, 30), outline="white", width=2), d.polygon([(X, Y - 8), (X - 6, Y + 2), (X + 6, Y + 2)], fill="white")), "mort qui se relève")]):
    leg(80 + [0, 290, 610, 850, 1100, 1350, 1730, 2060][i], LY, f, t)
def icone_cadenas(X, Y):
    d.rounded_rectangle((X - 16, Y - 16, X + 16, Y + 16), 7, fill=(200, 40, 40), outline="white", width=2); d.arc((X - 7, Y - 12, X + 7, Y + 2), 180, 360, fill="white", width=3); d.rectangle((X - 9, Y - 3, X + 9, Y + 10), fill="white")
def hachure(X, Y):
    d.rectangle((X - 16, Y - 14, X + 16, Y + 14), fill=(10, 10, 45))
    for k in (-14, -2, 10): d.line((X + k - 4, Y + 13, X + k + 12, Y - 13), fill=(120, 130, 255), width=3)
for x, f, t in ((80, pt((250, 240, 190), "l"), "objet / mécanique"), (370, pt((120, 230, 140), "x"), "mort avec du matériel"), (720, pt(ROUGE_F, "b"), "passage fermé"), (990, icone_cadenas, "se ferme derrière le joueur (n° = étape)"),
                (1590, pt((255, 130, 20), "c"), "incendie"), (1790, hachure, "zone sombre"), (2060, pt((176, 122, 72), "c"), "porte")):
    leg(x, LY + 46, f, t)
d.line((2250, LY + 46, 2320, LY + 46), fill=(255, 220, 130), width=5); d.line((2262, LY + 46, 2276, LY + 46), fill=(27, 30, 38), width=6); d.line((2296, LY + 46, 2308, LY + 46), fill=(27, 30, 38), width=6)
T(2335, LY + 46, "détour facultatif", 23, suivi=False, gras=False)

# ---- fiches
FICHES = [
 ("La lisière et le ruisseau", "Forêt de nuit, lunettes et discrétion.", "La barrière (badge) et le sentier sud sont fermés."),
 ("Le poste de garde", "Badge, plan de l'essai, tourelle. 6 arrivent ensuite.", "La grille exige le badge ET le plan lu."),
 ("La cour aux chars", "Contourner le colosse endormi et les rondes.", "La grille se referme."),
 ("Le sas du niveau 1", "Un mort se relève devant la porte. Il faut l'achever.", "Escalier sans retour, couloir effondré."),
 ("La salle radio", "Écouter la bande (obligatoire), puis les relevés.", "La porte nord se verrouille."),
 ("L'armurerie", "Se réarmer. Le stock est fini.", "Le monte-charge ne remonte pas."),
 ("Le monte-charge : tenir", "Trois vagues, 150 s. L'ordre signé.", "Sortie fermée pendant 150 s."),
 ("Le laboratoire", "Accalmie. Prendre l'antidote, promettre.", "Sortie fermée tant qu'il n'est pas pris."),
 ("La réserve du quai", "Recharger. Le rapport annonce le feu.", "Escalier sans retour."),
 ("Le Blindé", "Le feu fend la carapace, puis les balles.", "Les brèches se ferment."),
 ("Le garage et la cour", "Chrono 10 min. Courir, ne pas tout tuer.", "Porte du garage bloquée, grille refermée."),
 ("Le sentier du camion", "Court répit : Steve parle.", "Le portail du ruisseau est fermé."),
 ("Le barrage et la maison", "Quartier en feu. Fermer les portes derrière soi.", "Barrière refermée, épicerie coupée."),
 ("La rue du sud et la porte", "Ouvrir à Steve, ou rester.", "La porte de la planque se ferme."),
]
def plie(t, f, l):
    out = [""]
    for mot in t.split():
        e = (out[-1] + " " + mot).strip()
        if d.textlength(e, font=f) <= l: out[-1] = e
        else: out.append(mot)
    return out
FY, LA, HA = 2010, 444, 300
for i, (nom, quoi, ferme) in enumerate(FICHES):
    x, y = 40 + (i % 7) * (LA + 2), FY + (i // 7) * (HA + 12); coul = OR if i < 10 else CYAN
    d.rounded_rectangle((x, y, x + LA - 10, y + HA), 10, fill=(27, 30, 38)); d.rectangle((x, y + 8, x + 7, y + HA - 8), fill=coul)
    d.ellipse((x + 18, y + 14, x + 66, y + 62), fill=coul); d.text((x + 42, y + 38), str(i + 1), font=F(28), fill=(0, 0, 0), anchor="mm")
    cy = y + 24
    for l in plie(nom, F(24), LA - 100): T(x + 78, cy, l, 24, coul, suivi=False); cy += 30
    cy = y + 100
    for l in plie(quoi, F(23, False), LA - 44): T(x + 20, cy, l, 23, suivi=False, gras=False); cy += 31
    icone_cadenas(x + 36, y + 214)
    cy = y + 202
    for l in plie(ferme, F(22, False), LA - 92): T(x + 64, cy + 4, l, 22, (255, 170, 160), suivi=False, gras=False); cy += 29

# ---- courbe de tension
CY0 = 2645
d.rounded_rectangle((40, CY0, IW - 40, IH - 25), 10, fill=(27, 30, 38))
T(70, CY0 + 34, "TENSION (0 = calme, 5 = maximum). La largeur de chaque colonne suit la durée de l'étape.", 28, (255, 224, 150), suivi=False)
DUREE = [1.5, 2.5, 2, 2, 2.5, 1.5, 3, 2, 1, 3, 1.5, 1.5, 2, 3]; NIVT = [1, 3, 2, 3, 3, 2, 4, 1, 2, 5, 3, 2, 4, 5]
GX, DX, BAS, U = 130, IW - 90, IH - 110, 80
px = lambda t: GX + (DX - GX) * t / sum(DUREE)
d.rectangle((px(sum(DUREE[:10])), BAS - 5 * U - 30, DX, BAS), fill=(200, 40, 40, 45))
T((px(sum(DUREE[:10])) + DX) / 2, BAS - 5 * U - 58, "compte à rebours de 10 minutes", 25, (255, 150, 140), "mm", suivi=False)
for v in range(6):
    d.line((GX, BAS - v * U, DX, BAS - v * U), fill=(70, 74, 86), width=1); T(GX - 24, BAS - v * U, str(v), 22, GRIS, "mm", suivi=False)
pts, t = [], 0
for i, du in enumerate(DUREE):
    a, z = px(t), px(t + du); t += du; y = BAS - NIVT[i] * U
    if i == 4: pts += [(a + (z - a) * .3, BAS - 2 * U), (a + (z - a) * .75, BAS - 3 * U)]
    elif i == 13: pts += [(a + (z - a) * .4, BAS - 5 * U), (z, BAS)]
    else: pts.append(((a + z) / 2, y))
    d.line((a, BAS, a, BAS + 12), fill=GRIS, width=2)
    T((a + z) / 2, BAS + 30, str(i + 1), 28, OR if i < 10 else CYAN, "mm", suivi=False); T((a + z) / 2, BAS + 62, "%d:%02d" % (int(du), round(du % 1 * 60)), 20, GRIS, "mm", suivi=False, gras=False)
pts = [(GX, BAS - U)] + pts
d.polygon(pts + [(DX, BAS), (GX, BAS)], fill=(255, 120, 60, 55)); d.line(pts, fill=(255, 140, 70), width=8, joint="curve")
for x, y in pts[1:-1]: d.ellipse((x - 9, y - 9, x + 9, y + 9), fill="white", outline=(255, 140, 70), width=3)

# ================================================================ controles de lisibilite
def croise(a, b): return a[0] < b[2] - 1 and b[0] < a[2] - 1 and a[1] < b[3] - 1 and b[1] < a[3] - 1
heurts = [(a[1], b[1]) for i, a in enumerate(BOITES) for b in BOITES[i + 1:] if croise(a[0], b[0])]
sur_route = [nom for b, nom in BOITES if not nom.startswith(("ennemi", "corps", "etape", "portail", "depart")) and any(b[0] < x < b[2] and b[1] < y < b[3] for r in ROUTES for x, y in r)]
dehors = [nom for b, nom in BOITES if b[0] < 0 or b[2] > IW or b[1] < 0 or b[3] > IH]
os.makedirs(os.path.join(DS, "campagne", "maquettes"), exist_ok=True)
sortie = os.path.join(DS, "campagne", "maquettes", "chapitre3.png"); im.save(sortie)
print("controles de raccourci :", len(CONTROLES), "passes")
print("chevauchements :", heurts); print("etiquettes sur le trajet :", sur_route); print("hors image :", dehors); print(sortie)
