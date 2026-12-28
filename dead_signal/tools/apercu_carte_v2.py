#!/usr/bin/env python3
"""Planche : trois versions de la carte d'ensemble des caches (solution C). RIEN n'est
installé. Fonds : captures 1920x1080 de QUARANTAINE (diagnostics/playtest_quarantaine,
n1 sans vision nocturne, o4 avec) ; positions des caches et murs : carte_quarantaine.py ;
la « vue du ciel » est rendue par map_antidote/render_map.py.

Usage : apercu_carte_v2.py [SORTIE.png]"""
import contextlib
import io
import math
import os
import random
import sys

sys.dont_write_bytecode = True
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

ICI = os.path.dirname(os.path.abspath(__file__))
RACINE = os.path.join(ICI, '..', '..')
sys.path.insert(0, ICI)
import apercu_recompenses as R  # noqa: E402  (symboles, police, carte en mémoire)
import render_map  # noqa: E402

Q = R.Q
VERT, TEXTE, DIM, ROUGE, NOIR = R.VERT, R.TEXTE, R.DIM, R.ROUGE, R.NOIR
W, H = 1920, 1080
FONDS = {m: os.path.join(RACINE, 'diagnostics', 'playtest_quarantaine', f)
         for m, f in (('jour', 'n1.png'), ('vision', 'o4.png'))}
JOUEUR_ECRAN = {'jour': (1424, 540), 'vision': (606, 432)}
JOUEUR = (208, 98)                       # sa case sur la carte
CIBLE = max((c for c in Q.CACHES if c[0] == 3), key=lambda c: c[1] - c[2])
VIDES = {1, 4, 8}
ENNEMIS = [(223, 92), (228, 106), (188, 116), (262, 62), (258, 70), (150, 74), (120, 140)]
DIST = '%d m' % (math.hypot(CIBLE[1] - JOUEUR[0], CIBLE[2] - JOUEUR[1]) / 2)
ANGLE = math.atan2(CIBLE[2] - JOUEUR[1], CIBLE[1] - JOUEUR[0])
F = R.police


def fond(mode):
    return Image.open(FONDS[mode]).convert('RGB')


def voile(im, couleur, a):
    return Image.blend(im, Image.new('RGB', im.size, couleur), a)


def texte(d, xy, t, n=24, c=TEXTE, ancre='la'):
    R.texte(d, xy, t, F(n), c, ancre)


def halo(im, forme, couleur, flou=8, force=1.0):
    """Lueur sous un symbole : `forme` dessine en blanc sur un masque."""
    m = Image.new('L', im.size)
    forme(ImageDraw.Draw(m))
    m = m.filter(ImageFilter.GaussianBlur(flou)).point(lambda v: min(255, int(v * force)))
    im.paste(Image.new('RGB', im.size, couleur), (0, 0), m)


def hud(im):
    """Le HUD du mod, carte fermée : mini-carte et bloc du jour."""
    R.minimap(im, 'vision')
    d = ImageDraw.Draw(im)
    for i, (t, c, n) in enumerate((('JOUR 2', TEXTE, 26), ('Nuit dans 1:20', TEXTE, 20),
                                   ('Attaque : NORD', VERT, 20))):
        texte(d, (W - 96, 54 + i * 30), t, n, c, 'ra')


def symboles(d, pos, u, survol=None, choisi=None):
    for i, (palier, x, y) in enumerate(Q.CACHES):
        c = (palier, x, y)
        sx, sy = pos(x, y)
        R.caisse(d, sx, sy, palier, u, vide=i in VIDES, c=VERT if c in (survol, choisi) else TEXTE)


def ennemis_joueur(d, pos, r=5):
    for x, y in ENNEMIS:
        R.point(d, *pos(x, y), r, ROUGE)
    R.point(d, *pos(*JOUEUR), r + 3, VERT)
    bx, by = pos(*Q.DEPART)
    R.carre(d, bx, by, r + 3, TEXTE, creux=True)


def masque_murs(k, ox, oy, taille, epais):
    """Des traits continus entre cases de mur voisines ; la clôture du bord de carte est omise."""
    m = Image.new('L', taille)
    d = ImageDraw.Draw(m)
    mur = Q.C.mur
    h, w = mur.shape
    cases = {(x, y) for y, x in zip(*mur.nonzero()) if 20 < x < w - 20 and 20 < y < h - 20}
    for x, y in cases:
        a = (ox + (x + .5) * k, oy + (y + .5) * k)
        for vx, vy in ((x + 1, y), (x, y + 1)):
            if (vx, vy) in cases:
                d.line([a, (ox + (vx + .5) * k, oy + (vy + .5) * k)], fill=255, width=epais)
    return m


def murs(im, k, ox, oy, couleur, epais, a=1.0):
    m = masque_murs(k, ox, oy, im.size, epais)
    im.paste(Image.new('RGB', im.size, NOIR), (0, 0), m.filter(ImageFilter.MaxFilter(5)).point(lambda v: int(v * .7 * a)))
    im.paste(Image.new('RGB', im.size, couleur), (0, 0), m.point(lambda v: int(v * a)))


# ================================================================ V1 : le voile
def v1_pos(x, y):
    return (W - 340 * 4.9) / 2 + x * 4.9, (H - 216 * 4.9) / 2 + y * 4.9


def v1_ouverte(mode, choisi):
    im = voile(fond(mode), (4, 8, 8), .62)
    murs(im, 4.9, (W - 340 * 4.9) / 2, (H - 216 * 4.9) / 2, TEXTE, 3, .62)
    cx, cy = v1_pos(CIBLE[1], CIBLE[2])
    halo(im, lambda d: d.ellipse([cx - 30, cy - 30, cx + 30, cy + 30], fill=150), VERT, 12)
    d = ImageDraw.Draw(im)
    ennemis_joueur(d, v1_pos)
    symboles(d, v1_pos, 2.0, CIBLE, CIBLE if choisi else None)
    d.ellipse([cx - 24, cy - 28, cx + 24, cy + 20], outline=VERT, width=3 if choisi else 1)
    if choisi:
        px, py = v1_pos(*JOUEUR)
        n = int(math.hypot(cx - px, cy - py) / 18)
        for i in range(1, n - 1):
            x, y = px + (cx - px) * i / n, py + (cy - py) * i / n
            d.ellipse([x - 2, y - 2, x + 2, y + 2], fill=VERT)
    texte(d, (cx + 34, cy - 4), DIST, 28, VERT, 'lm')
    texte(d, (W / 2, H - 30), 'M', 22, DIM, 'ms')
    return im


def bord(mode, marge=56):
    """Point du bord de l'écran dans la direction de la cible, depuis le joueur."""
    px, py = JOUEUR_ECRAN[mode]
    ux, uy = math.cos(ANGLE), math.sin(ANGLE)
    t = min(((W - marge - px) / ux) if ux > 0 else ((marge - px) / ux),
            ((H - marge - py) / uy) if uy > 0 else ((marge - py) / uy))
    return px + ux * t, py + uy * t


def chevron(d, x, y, a, r, c, contour=True):
    def p(da, k):
        return x + math.cos(a + da) * k, y + math.sin(a + da) * k
    for k, col in (((r + 4, NOIR), (r, c)) if contour else ((r, c),)):
        d.polygon([p(0, k), p(2.45, k), p(math.pi, k * .25), p(-2.45, k)], fill=col)


def v1_repere(mode):
    im = fond(mode)
    hud(im)
    d = ImageDraw.Draw(im)
    x, y = bord(mode)
    chevron(d, x, y, ANGLE, 20, VERT)
    R.caisse(d, x - 46, y + 8, 3, 1.8, c=VERT)
    texte(d, (x - 66, y + 8), DIST, 26, VERT, 'rm')
    return im


# ================================================================ V2 : la tablette de Sean
ECRAN = (372, 134, 1548, 912)           # la dalle, à l'écran
K2 = 3.4


def v2_pos(x, y):
    return ECRAN[0] + 10 + x * K2, ECRAN[1] + 22 + y * K2


def v2_ouverte(mode, choisi):
    im = voile(fond(mode), NOIR, .35)
    x0, y0, x1, y1 = ECRAN
    ombre = Image.new('L', im.size)
    ImageDraw.Draw(ombre).rounded_rectangle([x0 - 56, y0 - 30, x1 + 80, y1 + 90], 46, fill=200)
    im.paste(Image.new('RGB', im.size, NOIR), (0, 0), ombre.filter(ImageFilter.GaussianBlur(24)))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([x0 - 56, y0 - 48, x1 + 56, y1 + 62], 38, fill=(34, 38, 34), outline=(84, 92, 80), width=3)
    for cx, cy in ((x0 - 56, y0 - 48), (x1 + 56, y0 - 48), (x0 - 56, y1 + 62), (x1 + 56, y1 + 62)):
        d.rounded_rectangle([cx - 24, cy - 24, cx + 24, cy + 24], 10, fill=(20, 22, 20), outline=(70, 76, 66), width=2)
    d.rounded_rectangle([x1 - 90, y0 - 78, x1 - 62, y0 - 46], 6, fill=(26, 28, 26))     # antenne
    for i in range(3):
        d.ellipse([x0 - 40, y0 + 310 + i * 52, x0 - 14, y0 + 336 + i * 52], fill=(18, 20, 18), outline=(72, 80, 68))
    d.ellipse([x0 - 6, y1 + 26, x0 + 6, y1 + 38], fill=VERT)
    d.rectangle([x0 - 8, y0 - 8, x1 + 8, y1 + 8], fill=(4, 6, 5))
    dalle = Image.new('RGB', (x1 - x0, y1 - y0), (9, 22, 15))
    dd = ImageDraw.Draw(dalle)
    for gx in range(0, dalle.width, 56):
        dd.line([gx, 0, gx, dalle.height], fill=(18, 40, 27))
    for gy in range(0, dalle.height, 56):
        dd.line([0, gy, dalle.width, gy], fill=(18, 40, 27))
    im.paste(dalle, (x0, y0))
    murs(im, K2, x0 + 10, y0 + 22, (104, 180, 120), 2)
    cx, cy = v2_pos(CIBLE[1], CIBLE[2])
    d = ImageDraw.Draw(im)
    if not choisi:                                          # survol : le réticule
        for a, b in (((x0, cy), (cx - 26, cy)), ((cx + 26, cy), (x1, cy)),
                     ((cx, y0), (cx, cy - 30)), ((cx, cy + 26), (cx, y1))):
            d.line([a, b], fill=(78, 140, 92), width=1)
    else:                                                   # choix : le cadre et le cap
        px, py = v2_pos(*JOUEUR)
        d.line([px, py, cx, cy], fill=VERT, width=2)
        for sx in (-1, 1):
            for sy in (-1, 1):
                d.line([cx + sx * 28, cy + sy * 16, cx + sx * 28, cy + sy * 28, cx + sx * 16, cy + sy * 28],
                       fill=VERT, width=3)
    ennemis_joueur(d, v2_pos, 4)
    symboles(d, v2_pos, 1.7, CIBLE, CIBLE if choisi else None)
    R.caisse(d, x0 + 40, y1 - 24, 3, 1.7, c=VERT)
    texte(d, (x0 + 62, y1 - 24), DIST, 30, VERT, 'lm')
    lignes = Image.new('L', (x1 - x0, y1 - y0))
    dl = ImageDraw.Draw(lignes)
    for gy in range(0, y1 - y0, 3):
        dl.line([0, gy, x1 - x0, gy], fill=46)
    im.paste(Image.new('RGB', lignes.size, NOIR), (x0, y0), lignes)
    d = ImageDraw.Draw(im)
    for cote, sens in ((x0 - 40, 1), (x1 + 40, -1)):        # les pouces de Sean
        d.rounded_rectangle([cote - 44, y1 - 130, cote + 44, y1 + 190], 42, fill=(30, 27, 25), outline=(8, 8, 10), width=4)
    return im


def v2_repere(mode):
    im = fond(mode)
    hud(im)
    px, py = JOUEUR_ECRAN[mode]
    a = math.degrees(ANGLE)
    d = ImageDraw.Draw(im)
    r = 82
    for debut in range(0, 360, 30):
        d.arc([px - r, py - r, px + r, py + r], debut + 6, debut + 20, fill=(150, 170, 150), width=2)
    d.arc([px - r - 2, py - r - 2, px + r + 2, py + r + 2], a - 20, a + 20, fill=NOIR, width=10)
    d.arc([px - r, py - r, px + r, py + r], a - 18, a + 18, fill=VERT, width=6)
    chevron(d, px + math.cos(ANGLE) * (r + 18), py + math.sin(ANGLE) * (r + 18), ANGLE, 12, VERT)
    texte(d, (px + math.cos(ANGLE) * (r + 52), py + math.sin(ANGLE) * (r + 52)), DIST, 24, VERT, 'mm')
    return im


# ================================================================ V3 : la vue du ciel
K3 = W / 340
OY3 = (H - 216 * K3) / 2


def v3_pos(x, y):
    return x * K3, OY3 + y * K3


def ciel():
    cache = os.path.join(os.environ.get('TMPDIR', '/tmp'), 'ds_ciel.png')
    if os.path.exists(cache):
        return Image.open(cache).convert('RGB')
    m = render_map.load_gdsmap(os.path.join(ICI, '..', 'files', 'maps', 'quarantine.gdsmap'))
    with contextlib.redirect_stdout(io.StringIO()):
        im = render_map.eclairer(render_map.render(m, render_map.registre()), m, .22, 1.9)
    im = im.resize((W, int(216 * K3)), Image.LANCZOS)
    im.save(cache)
    return im


def v3_ouverte(mode, choisi, plan):
    vraie = Image.new('RGB', (W, H), NOIR)
    vraie.paste(plan, (0, int(OY3)))
    gris = vraie.convert('L')
    teint = (.55, .72, .60) if mode == 'vision' else (.56, .62, .66)
    base = Image.merge('RGB', [gris.point(lambda v, k=k: int(v * k * .85 + 5)) for k in teint])
    # Le jeu reste deviné derrière : l'image du ciel n'est pas tout à fait opaque.
    im = Image.blend(base, fond(mode), .12)
    cx, cy = v3_pos(CIBLE[1], CIBLE[2])
    trou = Image.new('L', im.size)
    ImageDraw.Draw(trou).ellipse([cx - 110, cy - 110, cx + 110, cy + 110], fill=255)
    im.paste(Image.blend(ImageEnhance.Color(vraie).enhance(.25).point(lambda v: min(255, int(v * 1.5))), fond(mode), .08), (0, 0), trou.filter(ImageFilter.GaussianBlur(28)))
    d = ImageDraw.Draw(im)
    ennemis_joueur(d, v3_pos)
    symboles(d, v3_pos, 2.1, CIBLE, CIBLE if choisi else None)
    if choisi:
        for r, w in ((34, 3), (48, 1)):
            d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=VERT, width=w)
    else:
        d.ellipse([cx - 110, cy - 110, cx + 110, cy + 110], outline=(120, 140, 124), width=1)
    texte(d, (cx, cy + 62), DIST, 30, VERT, 'mm')
    bord_ = Image.new('L', im.size, 150)
    ImageDraw.Draw(bord_).ellipse([-260, -200, W + 260, H + 200], fill=0)
    im.paste(Image.new('RGB', im.size, NOIR), (0, 0), bord_.filter(ImageFilter.GaussianBlur(90)))
    return im


def v3_repere(mode):
    im = fond(mode)
    hud(im)
    px, py = JOUEUR_ECRAN[mode]
    ux, uy = math.cos(ANGLE), math.sin(ANGLE)
    calque = Image.new('RGBA', im.size)
    d = ImageDraw.Draw(calque)
    for i in range(6):
        r = 76 + i * 44
        a = 255 - i * 32
        x, y = px + ux * r, py + uy * r
        for dx, col, w in ((0, (*NOIR, a * 3 // 4), 10), (0, (*VERT, a), 5)):
            d.line([(x + math.cos(ANGLE + 2.3) * 15, y + math.sin(ANGLE + 2.3) * 15), (x, y),
                    (x + math.cos(ANGLE - 2.3) * 15, y + math.sin(ANGLE - 2.3) * 15)], fill=col, width=w, joint='curve')
    im.paste(calque, (0, 0), calque)
    d = ImageDraw.Draw(im)
    texte(d, (px + ux * 370, py + uy * 370), DIST, 24, VERT, 'mm')
    return im


# ================================================================ détails
def etats():
    """Les états d'une cache, agrandis x2."""
    im = Image.new('RGB', (420, 135), (10, 16, 13))
    d = ImageDraw.Draw(im)
    for i, (t, p, c, vide) in enumerate((('1', 1, TEXTE, False), ('2', 2, TEXTE, False), ('3', 3, TEXTE, False),
                                          ('survol', 3, VERT, False), ('choisie', 3, VERT, False),
                                          ('vidée', 1, TEXTE, True))):
        x = 35 + i * 70
        if t == 'survol':
            d.ellipse([x - 24, 26, x + 24, 74], outline=VERT, width=1)
        if t == 'choisie':
            d.ellipse([x - 24, 26, x + 24, 74], outline=VERT, width=3)
        R.caisse(d, x, 56, p, 2.0, vide=vide, c=c)
        texte(d, (x, 108), t, 16, DIM, 'mm')
    return im.resize((840, 270), Image.NEAREST)


def arrivee(version):
    """La cache choisie est à l'écran : le repère se pose dessus."""
    im = fond('vision')
    x, y = 616, 572
    d = ImageDraw.Draw(im)
    R.caisse(d, x, y - 62, 3, 1.5, c=VERT)
    if version == 1:
        for sx in (-1, 1):
            for sy in (-1, 1):
                d.line([x + sx * 62, y + sy * 34, x + sx * 62, y + sy * 52, x + sx * 44, y + sy * 52], fill=VERT, width=4)
    elif version == 2:
        for debut in range(0, 360, 45):
            d.arc([x - 66, y - 56, x + 66, y + 56], debut + 8, debut + 32, fill=VERT, width=4)
    else:
        halo(im, lambda m: m.ellipse([x - 70, y - 58, x + 70, y + 58], outline=255, width=8), VERT, 6, 1.4)
        d = ImageDraw.Draw(im)
        d.ellipse([x - 70, y - 58, x + 70, y + 58], outline=VERT, width=2)
    return im.crop((x - 135, y - 90, x + 135, y + 80)).resize((430, 270), Image.LANCZOS)


def main():
    sortie = sys.argv[1] if len(sys.argv) > 1 else os.path.join(R.REF, 'apercu_carte_v2.png')
    plan = ciel()
    M = 20
    L = 2 * W + 3 * M
    planche = Image.new('RGB', (L, 8200), (18, 20, 22))
    d = ImageDraw.Draw(planche)
    y = M
    texte(d, (M, y), "LA CARTE D'ENSEMBLE : TROIS VERSIONS", 64)
    texte(d, (M, y + 76), "Chaque écran est en 1920x1080 réel. M ouvre et ferme. Carré = cache, 1 à 3 points selon "
          "la valeur, creux = vidée. Vert = vous et votre choix, rouge = infectés. Rien n'est installé.", 30, DIM)
    y += 130
    versions = (
        (1, 'V1.  Le voile', "La carte se dessine sur le monde, qui reste visible et continue. Aucun cadre.",
         v1_ouverte, v1_repere, 'Repère : un chevron au bord de l\'écran.'),
        (2, 'V2.  La tablette de Sean', "Un appareil de terrain tenu à deux mains ; le monde dépasse tout autour.",
         v2_ouverte, v2_repere, 'Repère : une boussole aux pieds de Sean.'),
        (3, 'V3.  La vue du ciel', "La vraie carte dézoomée ; la zone survolée s'éclaire et montre les lieux.",
         lambda m, c: v3_ouverte(m, c, plan), v3_repere, 'Repère : des flèches au sol devant Sean.'),
    )
    for n, titre, sous, ouverte, repere, legende in versions:
        texte(d, (M, y), titre, 48, VERT)
        texte(d, (M, y + 58), sous + '  ' + legende, 28, DIM)
        y += 104
        for rang in (((ouverte('jour', False), 'Ouverte, survol d\'une cache (sans vision nocturne)'),
                      (ouverte('vision', True), 'Ouverte, cache choisie (vision nocturne)')),
                     ((repere('jour'), 'Refermée : le repère en jeu (sans vision nocturne)'),
                      (repere('vision'), 'Refermée : le repère en jeu (vision nocturne)'))):
            for i, (im, nom) in enumerate(rang):
                x = M + i * (W + M)
                planche.paste(im, (x, y))
                texte(d, (x + W - 14, y + H - 14), nom, 26, TEXTE, 'rs')
            y += H + M
        fermee = fond('jour')
        hud(fermee)
        for x, im, nom in ((M, fermee.resize((480, 270), Image.LANCZOS), 'Fermée, sans choix (1/4) : rien de plus'),
                           (M + 500, etats(), 'États d\'une cache, x2'),
                           (M + 1360, arrivee(n), 'Arrivé : la cache choisie à l\'écran')):
            planche.paste(im, (x, y))
            texte(d, (x, y + 278), nom, 24, DIM)
        y += 350
    planche.crop((0, 0, L, y)).save(sortie, optimize=True)
    print(sortie, L, y)


if __name__ == '__main__':
    main()
