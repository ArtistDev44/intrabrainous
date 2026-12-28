#!/usr/bin/env python3
"""Controle de la fleche de guidage d'ANTIDOTE contre les collisions de la carte, et image de la route avec ses fleches.
scripts/guide.lua est pilote tel quel (fleches.lua) : sur la route de chaque etape, aller et retour, dans les passages B et a cote de la route.
Une fleche est fausse si, depuis la ou on la lit, elle entre dans un mur, un meuble ou une porte a carte fermee (« mur »), si la suivre
n'avance pas vers le but (« recul »), ou si, dans un passage B, elle fait faire demi-tour (« demi-tour »). Les indications dites par Sean
et Steve (« a l'est »...) sont comparees au sens de la route (recit.PENSEES).
Usage : python3 fleches.py [--guide ancien_guide.lua] [--image sortie.png --avant ancien_guide.lua]"""
import math, os, random, re, subprocess, sys, tempfile
sys.dont_write_bytecode = True
ICI = os.path.dirname(os.path.abspath(__file__)); RACINE = os.path.abspath(os.path.join(ICI, "..", "..", "..")); MOD = os.path.join(RACINE, "dead_signal", "files")
REF = os.path.join(RACINE, "_reference"); sys.path[:0] = [ICI, os.path.join(REF, "tools")]
import numpy as np
import passages
from bitser_py import load_gdsmap
from antidote.outils import PLACES, TRONCONS
from recit import PENSEES

LUA = os.path.join(REF, "luajit-src", "src", "luajit")
PAS, RAYON = 4, 6.0                      # grille des obstacles ; « dans un mur » : le trait de la fleche passe a moins de 6 px
VOIE = 96                                # px : longueur de la fleche suivie des yeux
# Portes a carte fermees tant qu'on n'a pas la carte : les memes qu'en jeu (guide.lua)
CARTES_AVANT = {"acces": (), "bunker": ("acces",), "quartiers": ("acces",), "etage1": ("acces", "quartiers"), "technique": ("acces", "quartiers"),
                "etage2": ("acces", "quartiers", "technique"), "labo": ("acces", "quartiers", "technique")}


def donnees_portes():
    s = open(os.path.join(MOD, "scripts", "antidote_data.lua"), encoding="utf-8").read(); bloc = s[s.index("guide = {"):]; bloc = bloc[bloc.index("doors = {"):bloc.index("links = {")]
    return [(c, *map(int, v)) for c, *v in re.findall(r"\{ '(\w+)', (\d+), (\d+), (\d+), (\d+) \}", bloc)]


def obstacles():
    m = load_gdsmap(os.path.join(MOD, "maps", "antidote.gdsmap")); C = passages.depuis_gdsmap(m)
    return m, C._bloquer(0, 0, C.W, C.H, C.els, PAS, RAYON)


def piloter(guide="", essais=()):
    """Fait tourner guide.lua. Rend (route {etape: [(x, y)]}, releves [(etape, genre, x, y, cible x, cible y, avance)])."""
    with tempfile.TemporaryDirectory() as d:
        f, e = os.path.join(d, "s"), os.path.join(d, "e")
        open(e, "w").write("".join("%d %.0f %.0f\n" % v for v in essais))
        subprocess.run([LUA, os.path.join(ICI, "fleches.lua"), MOD, f, guide, e], check=True)
        route, releves = {}, []
        for l in open(f, encoding="utf-8"):
            t = l.split()
            if t[0] == "R": route.setdefault(t[1], []).append((float(t[2]), float(t[3])))
            else: releves.append((t[1], t[2], *map(float, t[3:])))
    return route, releves


ORDRE = ("carambolage", "centre", "barrage", "pont", "camp", "perimetre", "acces", "bunker", "quartiers", "etage1", "technique", "etage2", "labo",
         "etage3", "antidote", "evacuation", "monte", "securite", "egouts", "station", "sortie", "steve")


def places(route, bloque):
    """Ou poser le joueur en plus de la route : le long des passages B (etape : celle dont la route traverse le troncon), et a cote de la route."""
    essais, voies = [], []
    libre = lambda x, y: 0 <= x < bloque.shape[1] * PAS and 0 <= y < bloque.shape[0] * PAS and not bloque[int(y // PAS), int(x // PAS)]
    for t in TRONCONS.values():
        milieu = [(n, sum(any(a <= x / 16 <= c and b <= y / 16 <= d for a, b, c, d in t.zones) for x, y in p)) for n, p in route.items() if ORDRE.index(n) < ORDRE.index("antidote")]
        n = max(milieu, key=lambda v: v[1])[0]
        seg = [(a, b, math.dist(a, b)) for a, b in zip(t.B, t.B[1:])]; total = sum(s[2] for s in seg); fait = 0
        for (ax, ay), (bx, by), L in seg:
            for k in range(int(L // 6) + 1):
                f = (fait + k * 6) / total
                x, y = (ax + (bx - ax) * k * 6 / L) * 16 + 8, (ay + (by - ay) * k * 6 / L) * 16 + 8
                if .15 <= f <= .9 and libre(x, y): essais.append((ORDRE.index(n) + 1, x, y)); voies.append(((round(x), round(y)), ((bx - ax) / L, (by - ay) / L)))
            fait += L
    R = random.Random(7)
    for n, p in route.items():
        for x, y in p[2::6]:
            X, Y = x + R.uniform(-110, 110), y + R.uniform(-110, 110)
            if libre(X, Y): essais.append((ORDRE.index(n) + 1, X, Y))
    return essais, dict(voies)


def controler(guide=""):
    """Rend (route, releves, fautes [(motif, etape, x, y, cible x, cible y)])."""
    m, bloque = obstacles(); route, _ = piloter(guide); essais, voies = places(route, bloque); route, releves = piloter(guide, essais)
    portes = donnees_portes(); fermees = {}
    for n in ORDRE:
        cles = CARTES_AVANT.get(n)
        if cles is None: cles = () if ORDRE.index(n) < 6 else ("acces", "quartiers", "technique", "labo", "evacuation")
        b = bloque.copy()
        for c, x0, y0, x1, y1 in portes:
            if c not in cles: b[(y0 + 1) * 8 // PAS:y1 * 8 // PAS, (x0 + 1) * 8 // PAS:x1 * 8 // PAS] = True
        fermees[n] = b
    fautes, contre = [], []
    for n, genre, x, y, tx, ty, avance in releves:
        b = fermees[n]; g = math.hypot(tx - x, ty - y); ux, uy = (tx - x) / g, (ty - y) / g
        # une place ecartee qui touche deja un obstacle : le joueur n'y tient pas
        if b[int(y // PAS), int(x // PAS)] and genre != "route": continue
        k0 = 0
        while k0 < 24 and b[int((y + uy * k0) // PAS), int((x + ux * k0) // PAS)]: k0 += 4              # parti d'un coin : on en sort d'abord
        mur = g > 64 and any(b[int((y + uy * k) // PAS), int((x + ux * k) // PAS)] for k in range(k0, int(min(VOIE, g - 8)), 4))
        v = voies.get((round(x), round(y))) if genre == "ecart" else None
        if mur: fautes.append(("mur", n, x, y, tx, ty))
        elif not avance and g > 48: fautes.append(("recul", n, x, y, tx, ty))
        elif v and ux * v[0] + uy * v[1] < -.5 and not any(a <= x / 16 <= c + 1 and b_ <= y / 16 <= d_ + 1 for a, b_, c, d_ in PLACES.values()): contre.append((n, x, y, tx, ty))
    # un crochet autour d'une epave n'est pas un demi-tour : il en faut deux de suite (places B espacees de 6 cases)
    fautes += [("demi-tour", *c) for c in contre if any(o is not c and o[0] == c[0] and math.dist(o[1:3], c[1:3]) <= 110 for o in contre)]
    return route, releves, fautes


SENS = {"est": (1, 0), "ouest": (-1, 0), "nord": (0, -1), "sud": (0, 1)}


def paroles(route):
    """Les points cardinaux dits en francais, contre le sens de la route apres l'endroit ou la phrase est dite (ou la porte nommee)."""
    s = open(os.path.join(MOD, "scripts", "antidote_data.lua"), encoding="utf-8").read(); zones = {}
    for c, *v in re.findall(r"\{ scene = '(\w+)', id = '\w+', x0 = (\d+), y0 = (\d+), x1 = (\d+), y1 = (\d+) \}", s): zones[c] = ((int(v[0]) + int(v[2])) / 2, (int(v[1]) + int(v[3])) / 2)
    tout = [p for n in ORDRE for p in route.get(n, [])]; fautes = []
    for scene, repliques in PENSEES.items():
        dits = [mot for _, fr, _ in repliques for mot in re.findall(r"(?:à l'|au |vers l'|vers le |sud|porte )(est|ouest|nord|sud)\b", fr)]
        if not dits or scene not in zones or scene in ("ds_pompage", "ds_perimetre"): continue       # porte du local, baraquement : un lieu, pas la route
        zx, zy = zones[scene]; pres = min(math.dist(p, (zx, zy)) for p in tout); k = next(i for i, p in enumerate(tout) if math.dist(p, (zx, zy)) <= pres + 96)      # le premier passage
        suite, fait, caps = tout[k:], 0, set()
        for a, b in zip(suite, suite[1:]):
            d = math.dist(a, b)
            if d > 200 or fait > 2600: break
            fait += d
            for nom, (ux, uy) in SENS.items():
                if (b[0] - zx) * ux + (b[1] - zy) * uy > 400: caps.add(nom)
        for mot in dits:
            if mot not in caps: fautes.append("%s : « %s » alors que la route part vers %s" % (scene, mot, ", ".join(sorted(caps)) or "?"))
    return fautes


def dessiner(sortie, avant, apres, bloque_m):
    """Deux vues cote a cote : avant et apres. Route en bleu, fleches justes en vert, fausses en rouge."""
    from PIL import Image, ImageDraw, ImageFont
    m, bloque = bloque_m
    fond = np.where(bloque, 26, 92).astype("uint8"); fond = Image.fromarray(fond).convert("RGB")       # 1 pixel = 4 px de jeu
    cadres = [("La ville, aller et retour au local de pompage", (0, 20, 500, 480)), ("Bunker : rez-de-chaussée, -1, -2 et armurerie / égouts", (26, 56, 278, 394))]
    police = ImageFont.truetype("DejaVuSans-Bold.ttf", 26)
    def vue(nom, res, cadre):
        route, releves, fautes = res; x0, y0, x1, y1 = cadre; z = 2000 / ((x1 - x0) * 4) if (x1 - x0) > 300 else 1500 / ((x1 - x0) * 4)
        im = fond.crop((x0 * 4, y0 * 4, x1 * 4, y1 * 4)); im = im.resize((round(im.width * z), round(im.height * z)), Image.BOX); d = ImageDraw.Draw(im)
        P = lambda x, y: ((x / 4 - x0 * 4) * z, (y / 4 - y0 * 4) * z)
        for p in route.values():
            for a, b in zip(p, p[1:]):
                if math.dist(a, b) < 200: d.line([P(*a), P(*b)], fill=(70, 150, 255), width=3)
        fausses = {(f[2], f[3]) for f in fautes}
        def fleche(x, y, tx, ty, coul, L):
            g = math.hypot(tx - x, ty - y); ux, uy = (tx - x) / g, (ty - y) / g; X, Y = P(x, y); ex, ey = X + ux * L, Y + uy * L
            d.line([(X, Y), (ex, ey)], fill=coul, width=2); d.polygon([(ex + ux * 6, ey + uy * 6), (ex - uy * 4, ey + ux * 4), (ex + uy * 4, ey - ux * 4)], fill=coul)
        vus = []
        for n, genre, x, y, tx, ty, *_ in releves:
            faux = (x, y) in fausses
            if not faux and (genre != "route" or any(math.hypot(x - a, y - b) < 150 for a, b in vus)): continue
            if not faux: vus.append((x, y))
            fleche(x, y, tx, ty, (240, 60, 50) if faux else (80, 225, 110), 20)
        d.rectangle((0, 0, im.width, 34), fill=(0, 0, 0)); d.text((8, 3), "%s — %d flèches fausses sur %d relevés" % (nom, len(fautes), len(releves)), fill=(255, 255, 255), font=police)
        return im
    lignes = []
    for titre, cadre in cadres:
        a, b = vue("AVANT", avant, cadre), vue("APRÈS", apres, cadre); l = Image.new("RGB", (a.width + b.width + 12, a.height + 36), (0, 0, 0))
        ImageDraw.Draw(l).text((8, 4), titre + "   (bleu : route ; vert : flèche juste ; rouge : fausse)", fill=(255, 220, 120), font=police); l.paste(a, (0, 36)); l.paste(b, (a.width + 12, 36)); lignes.append(l)
    out = Image.new("RGB", (max(l.width for l in lignes), sum(l.height for l in lignes) + 12), (0, 0, 0)); y = 0
    for l in lignes: out.paste(l, (0, y)); y += l.height + 12
    out.save(sortie); print("image :", sortie, out.size)


def main(argv):
    opt = lambda n: argv[argv.index(n) + 1] if n in argv else ""
    res = controler(opt("--guide")); route, releves, fautes = res
    motifs = {}
    for f in fautes: motifs.setdefault((f[0], f[1]), []).append(f)
    print("%d releves, %d fleches fausses" % (len(releves), len(fautes)))
    for (motif, n), l in sorted(motifs.items()): print("  %-10s %-12s %3d  ex. joueur %d,%d -> %d,%d" % (motif, n, len(l), *(v / 16 for v in l[0][2:])))
    dits = paroles(route)
    for d in dits: print("  parole :", d)
    if "--image" in argv: dessiner(opt("--image"), controler(opt("--avant")), res, obstacles())
    return 1 if fautes or dits else 0


if __name__ == "__main__": sys.exit(main(sys.argv[1:]))
