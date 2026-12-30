#!/usr/bin/env python3
"""DEAD SIGNAL : le verre brisé de la visière, « grandes plaques » (choisi sur planche le 29/12/2026).

Peu de fissures, longues, qui se rejoignent et découpent le verre en plaques. Chaque plaque montre
l'image un peu à côté et a sa propre clarté ; avec l'usure, des morceaux tombent près des chocs.

Images livrées dans files/textures/visor/, lues par scripts/gasmask_view.lua, pour chaque réseau
(1 à VARIANTES) et chaque palier d'usure (1 à PALIERS, le dernier : masque détruit) :
  ds_glass_R_P.png  réfraction : r, v = décalage de l'image (128 : aucun ; 127 pas = DECALAGE px
                    en 1080p), b = clarté (127 pas = CLARTE), a = 0 là où le verre manque ;
  ds_crack_R_P.png  dessin posé dessus : fissures biseautées, verre broyé, tranche des brèches ;
  ds_hold_R_P.png   où le verre porte encore le sang (alpha 255), une case = 3 px en 1080p comme lui
                    (scripts/visor_blood.lua) : ni les brèches, ni les petites plaques décrochées,
                    si claires ou si sombres qu'elles se lisent comme des morceaux absents.

Usage : generate_visor_glass.py [--sortie DOSSIER] [--reseau R] [--porte]     (Python, numpy, PIL)
--porte : les ds_hold seuls.
"""
import argparse
import math
import multiprocessing
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SORTIE = Path(__file__).resolve().parents[1] / 'files' / 'textures' / 'visor'
VARIANTES, PALIERS = 3, 10
W, H = 1280, 720          # grain du dessin
GW, GH = 960, 540         # grain de la réfraction
DECALAGE, CLARTE = 18, 0.7  # comme view.GLASS_PX et SHADER_GLSL
CENTRE_LIBRE = 0.42       # rayon de visière où aucun morceau ne tombe
BEANT = 0.4               # part du verre tombée, au plus, masque détruit
SW, SH = 640, 360         # cases du sang
# une plaque « absente » : écart de clarté moyen, au moins, et part du verre, au plus
ABSENTES = ((.15, .06), (.07, .02))
CX, CY = W / 2, H / 2
LUMIERE = np.array([-0.55, -0.83])  # d'en haut à gauche
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
xx += 0.5
yy += 0.5
RAYON = (np.abs(xx / W * 2 - 1) ** 4 + np.abs(yy / H * 2 - 1) ** 4) ** 0.25  # view.radius


# --- Outils --------------------------------------------------------------------------------

def lisse(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def bruit1(t, graine):
    """Bruit lisse 0..1 le long d'une ligne."""
    t = np.asarray(t, np.float64)
    i = np.floor(t)
    f = t - i
    f = f * f * (3 - 2 * f)
    h = lambda k: np.modf(np.abs(np.sin(k * 127.1 + graine * 311.7) * 43758.5453))[0]
    return h(i) * (1 - f) + h(i + 1) * f


def bruit2(forme, pas, graine):
    r = np.random.RandomState(graine)
    h, w = forme
    g = r.rand(int(h / pas) + 3, int(w / pas) + 3).astype(np.float32)
    im = Image.fromarray(g).resize((int(g.shape[1] * pas), int(g.shape[0] * pas)), Image.BICUBIC)
    return np.asarray(im)[:h, :w]


# --- Le réseau de fissures ------------------------------------------------------------------

class Reseau:
    """Des fissures qui poussent pas à pas. Celle qui en rencontre une autre s'y arrête : c'est ce
    qui découpe de vraies plaques. Chaque segment porte l'usure à laquelle il apparaît."""

    def __init__(self, graine):
        self.r = np.random.RandomState(graine)
        self.seg = []  # x1, y1, x2, y2, largeur1, largeur2, naissance, longueur parcourue, graine
        self.pris = np.zeros((H, W), np.int32)
        self.n = 0

    def _marque(self, pts):
        im = Image.fromarray(self.pris)
        ImageDraw.Draw(im).line([tuple(p) for p in pts], fill=self.n, width=3)
        self.pris = np.array(im, np.int32)

    def _bute(self, p, q, ident, franc):
        n = max(2, int(math.hypot(q[0] - p[0], q[1] - p[1])))
        for k in range(1, n + 1):
            x, y = p[0] + (q[0] - p[0]) * k / n, p[1] + (q[1] - p[1]) * k / n
            if not (0 <= x < W and 0 <= y < H):
                return x, y
            if k >= franc and self.pris[int(y), int(x)] not in (0, ident):
                return x, y
        return None

    def pousse(self, x, y, angle, longueur, w0, w1, naissance, vitesse, tremble=.05, courbe=0.,
               fourche=0., franc=18, coude=.08):
        self.n += 1
        ident, pas = self.n, 15
        pts, nes, enfants, fait, fin = [(x, y)], [naissance], [], 0, False
        while fait < longueur and not fin:
            angle += courbe * pas / 100 + self.r.normal(0, tremble)
            if self.r.rand() < coude:
                angle += self.r.choice([-1, 1]) * self.r.uniform(.12, .34)
            d = pas * self.r.uniform(.7, 1.4)
            q = (x + math.cos(angle) * d, y + math.sin(angle) * d)
            touche = self._bute((x, y), q, ident, franc - fait)
            if touche:
                q, fin = touche, True
            x, y = q
            fait += d
            pts.append(q)
            nes.append(naissance + vitesse * min(1, fait / longueur))
            if not fin and self.r.rand() < fourche * pas / 100 and 40 < fait < longueur * .8:
                enfants.append((x, y, angle + self.r.choice([-1, 1]) * self.r.uniform(.42, .85),
                                (longueur - fait) * self.r.uniform(.35, .8), nes[-1] + .03, fait / longueur))
        self._marque(pts)
        total, graine, acc = max(fait, 1), self.r.randint(1, 9999), 0
        fin_de = lambda t: w1 + (w0 - w1) * max(0., 1 - t) ** 1.6  # épaisse au choc, un cheveu au loin
        for i, (p, q) in enumerate(zip(pts, pts[1:])):
            l = math.hypot(q[0] - p[0], q[1] - p[1])
            large = lambda a: fin_de(a / total) * (.78 + .44 * float(bruit1(a / 38, graine)))
            self.seg.append((*p, *q, large(acc), large(acc + l), nes[i + 1], acc, graine))
            acc += l
        for ex, ey, ea, el, en, t in enfants:
            self.pousse(ex, ey, ea, el, fin_de(t) * .75, w1 * .8, en, vitesse * .7, tremble, 0, fourche * .6, 8, coude)
        return pts

    def corde(self, p, q, largeur, naissance, bombe):
        """D'un rayon à l'autre : un anneau de vrais segments, presque droits."""
        a, l = math.atan2(q[1] - p[1], q[0] - p[0]), math.hypot(q[0] - p[0], q[1] - p[1])
        self.n += 1
        graine, k, pts, acc = self.r.randint(1, 9999), max(2, int(l / 26)), [], 0
        for i in range(k + 1):
            t = i / k
            e = math.sin(t * math.pi) * bombe * l + (0 if i in (0, k) else self.r.normal(0, l * .018))
            pts.append((p[0] + (q[0] - p[0]) * t + math.sin(a) * e, p[1] + (q[1] - p[1]) * t - math.cos(a) * e))
        self._marque(pts)
        for u, v in zip(pts, pts[1:]):
            d = math.hypot(v[0] - u[0], v[1] - u[1])
            large = lambda x: largeur * (.7 + .6 * float(bruit1(x / 22, graine)))
            self.seg.append((*u, *v, large(acc), large(acc + d), naissance, acc, graine))
            acc += d

    def impact(self, cx, cy, naissance, n, portee, w0, longues, vitesse, anneaux, densite, vers):
        """Un choc : n rayons, les plus longs du côté `vers`, et des morceaux d'anneaux entre eux."""
        base, pas, rayons = self.r.rand() * 2 * math.pi, 2 * math.pi / n, []
        angles = [base + k * pas + self.r.uniform(-.32, .32) * pas for k in range(n)]
        ordre = sorted(self.r.permutation(n),
                       key=lambda k: abs((angles[k] - vers + math.pi) % (2 * math.pi) - math.pi))
        for rang, k in enumerate(ordre):
            long = rang < len(longues)
            l = longues[rang] if long else portee * self.r.uniform(.45, 1.15)
            rayons.append((angles[k], self.pousse(
                cx + math.cos(angles[k]) * 2, cy + math.sin(angles[k]) * 2, angles[k], l,
                w0 * self.r.uniform(.65, 1.1), .9, naissance, vitesse, .025, self.r.uniform(-.05, .05),
                .12 if long else .05, 30)))
        rayons.sort(key=lambda t: t[0])

        def sur(pts, r):
            for u, v in zip(pts, pts[1:]):
                a, b = math.hypot(u[0] - cx, u[1] - cy), math.hypot(v[0] - cx, v[1] - cy)
                if a <= r <= b:
                    t = (r - a) / max(b - a, 1e-6)
                    return u[0] + (v[0] - u[0]) * t, u[1] + (v[1] - u[1]) * t
        for i in range(n):
            a, b, f = rayons[i][1], rayons[(i + 1) % n][1], self.r.uniform(.8, 1.2)
            for j, r in enumerate(anneaux):
                if self.r.rand() > densite * (1 - .09 * j):
                    continue
                p, q = sur(a, r * f * self.r.uniform(.9, 1.1)), sur(b, r * f * self.r.uniform(.9, 1.1))
                if p and q and math.hypot(p[0] - q[0], p[1] - q[1]) < r * 1.9:
                    self.corde(p, q, w0 * (.62 - .07 * j), naissance + .02 + vitesse * .9 * j / len(anneaux),
                               self.r.uniform(-.02, .03))


# --- Champs et plaques ----------------------------------------------------------------------

def champ(segs, marge):
    """Pour chaque case : distance au segment le plus proche, côté, son numéro, abscisse, largeur."""
    D = np.full((H, W), 1e6, np.float32)
    S, A, L = (np.zeros((H, W), np.float32) for _ in range(3))
    I = np.full((H, W), -1, np.int32)
    for i, (x1, y1, x2, y2, w1, w2, _, acc, _) in enumerate(segs):
        vx, vy = x2 - x1, y2 - y1
        l2 = vx * vx + vy * vy
        x0, x3 = int(max(0, min(x1, x2) - marge)), int(min(W, max(x1, x2) + marge + 1))
        y0, y3 = int(max(0, min(y1, y2) - marge)), int(min(H, max(y1, y2) + marge + 1))
        if l2 < .01 or x0 >= x3 or y0 >= y3:
            continue
        z, l = np.s_[y0:y3, x0:x3], math.sqrt(l2)
        px, py = xx[z] - x1, yy[z] - y1
        t = np.clip((px * vx + py * vy) / l2, 0, 1)
        d = np.hypot(px - t * vx, py - t * vy)
        m = d < D[z]
        D[z][m], S[z][m], I[z][m] = d[m], ((py * vx - px * vy) / l)[m], i
        A[z][m], L[z][m] = (acc + t * l)[m], (w1 + (w2 - w1) * t)[m]
    return D, S, I, A, L


def normales(segs):
    n = np.array([(-(g[3] - g[1]), g[2] - g[0]) for g in segs], np.float32)
    return n / np.maximum(np.hypot(n[:, 0], n[:, 1]), 1e-6)[:, None]


def etiquettes(libre):
    """Numéro de la plaque de chaque case (les fissures sont rattachées à une voisine)."""
    ww = W + 2
    f = np.pad(libre, 1).ravel().tolist()
    lab, n = [0] * len(f), 0
    for depart in range(ww, len(f) - ww):
        if not f[depart] or lab[depart]:
            continue
        n += 1
        lab[depart], pile = n, [depart]
        while pile:
            k = pile.pop()
            for j in (k - 1, k + 1, k - ww, k + ww):
                if f[j] and not lab[j]:
                    lab[j] = n
                    pile.append(j)
    lab = np.array(lab, np.int32).reshape(H + 2, ww)[1:-1, 1:-1].copy()
    for _ in range(6):
        for axe, d in ((0, 1), (0, -1), (1, 1), (1, -1)):
            v = np.roll(lab, d, axe)
            m = (lab == 0) & (v > 0)
            lab[m] = v[m]
    return lab, n


# --- La matière -----------------------------------------------------------------------------

def pose(img, couleur, a):
    """Une couleur d'opacité a sur img = [rvb prémultiplié, alpha]."""
    img[0][...] = img[0] * (1 - a[..., None]) + np.asarray(couleur, np.float32) * a[..., None]
    img[1][...] = img[1] * (1 - a) + a


def gris(v, r=.92, g=1., b=.98):
    return np.stack([v * r, v * g, v * b], -1)


def plaques(segs, usure, chocs, chute, dents, avant):
    """Découpe le verre et choisit ce qui tombe. @return décalage, clarté, manque, porte (ce qui tient)"""
    trait = Image.new('L', (W, H))
    d = ImageDraw.Draw(trait)
    for g in segs:
        d.line([(g[0] - .5, g[1] - .5), (g[2] - .5, g[3] - .5)], fill=255, width=2)
    lab, n = etiquettes(np.asarray(trait) == 0)
    plat = lab.ravel()
    aire = np.maximum(np.bincount(plat, minlength=n + 1), 1).astype(np.float32)
    mx, my = np.bincount(plat, xx.ravel(), n + 1) / aire, np.bincount(plat, yy.ravel(), n + 1) / aire
    pres = np.full(n + 1, 9., np.float32)
    np.minimum.at(pres, plat, RAYON.ravel())
    dedans = np.bincount(plat, avant.ravel().astype(np.float32), n + 1) / aire
    au_bord = np.zeros(n + 1, bool)
    au_bord[np.unique(np.concatenate([lab[2], lab[-3], lab[:, 2], lab[:, -3]]))] = True
    tombe = dedans > .5
    for k in range(1, n + 1):
        if tombe[k] or usure >= 1 or aire[k] > .13 * W * H or pres[k] < CENTRE_LIBRE:
            continue
        if au_bord[k] and float(bruit1(mx[k] * .53 + my[k] * .29, 41)) < dents:
            continue  # tenue par le cadre : elle reste, comme une dent
        for (ix, iy, *_), c in zip(chocs, chute):
            r = c(usure)
            if r > 0 and math.hypot(mx[k] - ix, my[k] - iy) < r * (.75 + .5 * float(bruit1(mx[k] * .37 + my[k] * .11, 5))):
                tombe[k] = True
    if usure >= 1:  # masque détruit : du plus près des chocs au plus loin, sauf quelques dents
        loin = np.min([np.hypot(mx - ix, my - iy) for ix, iy, *_ in chocs], 0)
        for k in np.argsort(loin):
            dent = au_bord[k] and aire[k] < .025 * W * H and float(bruit1(mx[k] * .53 + my[k] * .29, 41)) < .5
            if k and not tombe[k] and not dent and pres[k] >= CENTRE_LIBRE \
                    and aire[tombe].sum() + aire[k] <= BEANT * W * H:
                tombe[k] = True
    tombe[0] = False
    manque = tombe[lab] | avant
    # chaque plaque a pris un peu de biais : plus petite et plus près d'un choc, plus inclinée
    angle = np.array([float(bruit1(mx[k] * .21 + my[k] * .53, 3)) * 4 * math.pi for k in range(n + 1)])
    pris = np.zeros(n + 1)
    for ix, iy, ne, _ in chocs:
        if usure >= ne:
            pris = np.maximum(pris, np.exp(-np.hypot(mx - ix, my - iy) / (230 + 260 * usure)) * min(1, .45 + (usure - ne) * 1.6))
    force = 1.15 * np.clip(1.15 - aire / (.42 * W * H), 0, 1) * (.25 + .75 * pris) \
        * (.5 + .6 * np.array([float(bruit1(k * 1.7, 8)) for k in range(n + 1)]))
    tx, ty, F = np.cos(angle) * force, np.sin(angle) * force, force[lab]
    gx, gy = (xx - mx[lab]) / np.sqrt(aire)[lab], (yy - my[lab]) / np.sqrt(aire)[lab]  # un peu bombée
    dx, dy = (tx * 11)[lab] + F * 5 * gx, (ty * 11)[lab] + F * 5 * gy
    clair = ((tx * LUMIERE[0] + ty * LUMIERE[1]) * .62)[lab] \
        + F * .22 * np.clip(gx * np.cos(angle * 1.7)[lab] + gy * np.sin(angle * 1.7)[lab], -1, 1)
    # au milieu de la vue on vise : l'image y bouge peu et n'y est presque pas assombrie
    loin = lisse(.2, .62, RAYON)
    dx, dy = dx * (.4 + .6 * loin), dy * (.4 + .6 * loin)
    clair = np.where(clair < 0, clair * (.25 + .75 * loin), clair * (.6 + .4 * loin))
    nu = manque.copy()
    ecart = np.bincount(plat, np.abs(clair).ravel(), n + 1) / aire
    for seuil, part in ABSENTES:
        nu |= ((ecart > seuil) & (aire < part * W * H))[lab]
    return dx, dy, clair, manque, ~nu


def rubans(img, dx, dy, segs):
    """Les fissures : une facette sombre, une facette qui accroche la lumière par endroits."""
    D, S, I, A, L = champ(segs, 16)
    ok, i0 = I >= 0, np.where(I >= 0, I, 0)
    nor, graine = normales(segs), np.array([g[8] for g in segs])[i0]
    nx, ny = nor[i0, 0], nor[i0, 1]
    ln = nx * LUMIERE[0] + ny * LUMIERE[1]
    sens, demi = np.sign(ln + 1e-6), np.maximum(L / 2, .3)
    couvre = np.clip(demi - D + .5, 0, 1) * np.where(L < 1, np.maximum(L, .35), 1) * ok
    cote = np.clip(S / demi, -1, 1) * sens
    eclat = lisse(.35, .8, bruit1(A / 34 + graine * .13, 21)) * .75 + .25 * bruit1(A / 7, 4)
    face = np.abs(ln) ** 1.2
    # l'épaisseur du verre : la fissure de la face arrière, vue à travers
    ax = np.clip((xx - (xx - CX) / W * 7).astype(int), 0, W - 1)
    ay = np.clip((yy - (yy - CY) / H * 7).astype(int), 0, H - 1)
    pose(img, (.03, .05, .055), (couvre * lisse(1.2, 3.5, L))[ay, ax] * .38)
    pose(img, (.02, .035, .04), np.exp(-np.maximum(D - demi, 0) / 3.2) * lisse(1.4, 4.5, L) * .34 * ok * (cote < 0))
    jour = lisse(-.12, .12, cote + .35 * (bruit1(A / 13 + graine * .7, 33) - .5))
    corps = (.035 + .05 * bruit1(A / 9, 2)) * (1 - jour) + jour * (.20 + .30 * face + .40 * eclat * face)
    pose(img, gris(corps, .90, 1, .99),
         couvre * np.where(jour > .5, .26 + .52 * eclat * (.4 + .6 * face), .50 + .22 * lisse(1.2, 4, L)))
    fil = np.clip(1 - np.abs(S * sens - (demi - .55)) / .75, 0, 1) * ok * (D < demi + 1)
    pose(img, (.90, .97, .95), fil * (.12 + .88 * eclat) * (.25 + .75 * face) * np.clip(L / 1.6, .25, 1) * .92)
    tire = np.where(ok, np.sign(S) * (couvre * 13 * np.clip(L / 3, 0, 1) + np.exp(-D / 5) * 1.6 * np.clip(L / 2, 0, 1)), 0)
    dx += nx * tire
    dy += ny * tire


def coquilles(img, dx, dy, segs, ouvert):
    """De petits éclats levés le long des grosses fissures."""
    for g, o in zip(segs, ouvert):
        if g[4] < 2.6 or bruit1(g[8] * .7 + g[7] * .31, 6) < .52:
            continue
        q = np.random.RandomState(int(g[8] + g[7] * 7) % 99991)
        R, t = q.uniform(3, 7.5) * o * (.6 + .12 * min(6, g[4])), q.rand()
        cx, cy = g[0] + (g[2] - g[0]) * t, g[1] + (g[3] - g[1]) * t
        a, c = math.atan2(g[3] - g[1], g[2] - g[0]), q.choice([-1, 1])
        z = np.s_[int(max(0, cy - 26)):int(min(H, cy + 26)), int(max(0, cx - 26)):int(min(W, cx + 26))]
        px, py = xx[z] - cx, yy[z] - cy
        if min(px.shape) < 3:
            continue
        al, tr = px * math.cos(a) + py * math.sin(a), (py * math.cos(a) - px * math.sin(a)) * c
        rr = np.hypot(al / 2.1, tr) * (.82 + .42 * np.abs(((np.arctan2(tr, al) * 1.3 + t * 5) % 1) - .5) * 2)
        m = np.clip(R - rr + .5, 0, 1) * (tr > -.3)
        vers = -math.sin(a) * c * LUMIERE[0] + math.cos(a) * c * LUMIERE[1]
        v = np.clip(.20 + .30 * (.5 + .2 * np.sin(rr * 1.1 + t * 6)) + .34 * vers * (rr / R), .04, .95)
        pose([img[0][z], img[1][z]], gris(v), m * (.10 + .42 * np.clip(rr / R, 0, 1) ** 5))
        dx[z] += m * 2 * np.cos(rr)
        dy[z] += m * 2 * np.sin(rr)


def broyat(img, dx, dy, usure, chocs):
    """Au point de choc, le verre en grains, chacun sa facette ; de la poussière autour."""
    for ix, iy, ne, R0 in chocs:
        if usure < ne:
            continue
        q, R = np.random.RandomState(int(ix * 7 + iy)), R0 * (.55 + .6 * min(1, (usure - ne) / .4))
        m, n = int(R * 2.3), 260
        z = np.s_[int(max(0, iy - m)):int(min(H, iy + m)), int(max(0, ix - m)):int(min(W, ix + m))]
        px, py = xx[z], yy[z]
        loin, th = np.abs(q.normal(0, R * .62, n)), q.rand(n) * 2 * math.pi
        dist = np.hypot(px[..., None] - ix - np.cos(th) * loin, py[..., None] - iy - np.sin(th) * loin)
        deux = np.partition(dist, 1, -1)
        k, ton = dist.argmin(-1), q.rand(n) ** 1.5
        r0 = np.hypot(px - ix, py - iy) * (1 + .7 * (bruit2(px.shape, 9, int(ix)) - .5))
        dense, joint = lisse(R * 1.35, R * .25, r0) * .6, np.clip(1.15 - (deux[..., 1] - deux[..., 0]), 0, 1)
        sous = [img[0][z], img[1][z]]
        pose(sous, gris(.10 + .72 * ton[k], .93), dense * (.35 + .45 * ton[k]))
        pose(sous, (.03, .05, .05), joint * dense * .55)
        pose(sous, (.95, 1, .98), (ton[k] > .88) * dense * .7)
        a = q.rand(n) * 2 * math.pi
        dx[z] += np.cos(a)[k] * dense * 10
        dy[z] += np.sin(a)[k] * dense * 10
        q = np.random.RandomState(int(ix + iy * 3))
        for _ in range(90):
            r, a = abs(q.normal(0, R0 * 3.4)), q.rand() * 2 * math.pi
            x, y = int(ix + math.cos(a) * r), int(iy + math.sin(a) * r)
            v, c = q.uniform(.35, 1) * max(0, 1 - r / (R0 * 9)) * .8, q.choice([.95, .8, .08])
            if 0 <= x < W and 0 <= y < H:
                pose([img[0][y:y + 1, x:x + 1], img[1][y:y + 1, x:x + 1]], (.94 * c, c, .98 * c), np.full((1, 1), v))


def tranche(img, dx, dy, manque, segs):
    """Le bord des brèches : l'épaisseur du verre en perspective, facette par facette.
    La face arrière est plus loin, donc plus près du centre de la vue. @return verre absent (0..1)"""
    nor, bord, cote = normales(segs), [], []
    for g, (a, b) in zip(segs, nor * 4.5):
        x, y = (g[0] + g[2]) / 2, (g[1] + g[3]) / 2
        ici = lambda s: manque[int(np.clip(y + b * s, 0, H - 1)), int(np.clip(x + a * s, 0, W - 1))]
        if ici(1) != ici(-1):
            bord.append(g)
            cote.append(1 if ici(1) else -1)
    img[0][manque], img[1][manque], dx[manque], dy[manque] = 0, 0, 0, 0
    if not bord:
        return manque.astype(np.float32)
    D, _, I, A, _ = champ(bord, 30)
    j, ok = np.where(I >= 0, I, 0), I >= 0
    vers = -normales(bord) * np.array(cote)[:, None]  # du vide vers le verre
    milieu = np.array([((g[0] + g[2]) / 2 - CX, (g[1] + g[3]) / 2 - CY) for g in bord])
    milieu /= np.maximum(np.hypot(milieu[:, 0], milieu[:, 1]), 1)[:, None]
    vue, jour = np.clip((vers * milieu).sum(1), -1, 1)[j], (vers @ LUMIERE)[j]
    graine = np.array([g[8] for g in bord])[j]
    fuite = .021 * (.8 + .4 * bruit2((H, W), 46, 77))
    ax, ay = CX + (xx - CX) * (1 + fuite), CY + (yy - CY) * (1 + fuite)
    dehors = (ax >= W) | (ax < 0) | (ay >= H) | (ay < 0)
    vide = np.mean([(manque[np.clip((ay + ey).astype(int), 0, H - 1), np.clip((ax + ex).astype(int), 0, W - 1)] | dehors)
                    for ex, ey in ((.4, .4), (-.4, .4), (.4, -.4), (-.4, -.4))], 0, dtype=np.float32)
    epais = fuite * np.hypot(xx - CX, yy - CY)
    E = 1.3 + epais * np.clip(vue, 0, 1)
    mur, t = np.maximum(1 - vide, np.clip(1.6 - D, 0, 1)) * manque, np.clip(D / np.maximum(E, .5), 0, 1)
    arriere = np.clip(1 - np.abs(D - epais * np.clip(-vue, 0, 1)) / 1.1, 0, 1) * ~manque * ok * (vue < -.25)
    pose(img, (.03, .05, .05), arriere * .35)
    fac = np.array([float(bruit1(g[7] / 30 + g[8] * 1.3, 14)) for g in bord])[j]
    strie = bruit1(A * 1.1 + t * 2.2 + graine, 17) * .6 + bruit1(A * .33 - t * 3 + graine, 18) * .4
    v = np.clip(.07 + .50 * fac ** 1.5 * (.45 + .55 * np.clip(-jour, -1, 1)) + .20 * lisse(.55, .95, strie) * (1 - .6 * t) - .08 * t, .03, 1)
    v += lisse(.62, .98, fac) * lisse(.5, .9, strie) * .45
    pose(img, gris(v, .74, 1, .90), mur * .93)
    fil = np.clip(1 - np.abs(D - .6), 0, 1) * ok
    pose(img, (.90, 1, .96), fil * (.25 + .75 * lisse(.3, .8, bruit1(A / 19 + graine, 31))) * (.45 + .55 * np.clip(.5 - jour * .5, 0, 1)) * .95)
    pose(img, (.02, .03, .03), np.clip(1 - np.abs(D - E) / .8, 0, 1) * (manque & ok) * (vue > .1) * (mur > .2) * .65)
    pose(img, (.02, .03, .035), np.exp(-D / 5) * ~manque * ok * .30)
    dx += np.where(mur > .3, vers[j, 0] * 16 * (1 - t), 0)
    dy += np.where(mur > .3, vers[j, 1] * 16 * (1 - t), 0)
    return np.clip(manque - mur, 0, 1).astype(np.float32)


def rend(net, usure, chocs, chute, dents, avant):
    """Un palier d'usure. @return dx, dy (px en 1080p), clarté, verre absent, [rvb, alpha], manque, porte"""
    vus = [g for g in net.seg if g[6] <= usure]
    ouvert = [.5 + .5 * min(1, (usure - g[6]) / .35) for g in vus]  # jeune et fine, puis elle s'ouvre
    segs = [(*g[:4], g[4] * o, g[5] * o, *g[6:]) for g, o in zip(vus, ouvert)]
    dx, dy, clair, manque, porte = plaques(segs, usure, chocs, chute, dents, avant)
    img = [np.zeros((H, W, 3), np.float32), np.zeros((H, W), np.float32)]
    rubans(img, dx, dy, segs)
    coquilles(img, dx, dy, segs, ouvert)
    broyat(img, dx, dy, usure, chocs)
    clair[manque] = 0
    absent = tranche(img, dx, dy, manque, segs) if manque.any() else manque.astype(np.float32)
    return dx, dy, clair, absent, img, manque, porte


# --- Les trois réseaux ----------------------------------------------------------------------

def rampe(debut, fin, rayon):
    """Rayon où le verre tombe autour d'un choc, selon l'usure."""
    return lambda u: rayon * min(1, (u - debut) / (fin - debut)) ** .7 if u > debut else 0


def rupture(n):
    """Masque détruit : le verre casse net autour du centre. Ce qui est au-delà et près d'un choc
    tombe ; le centre tient et reste lisible."""
    pts, pas = [], 26
    for k in range(pas):
        a = 2 * math.pi * (k + n.r.uniform(-.3, .3)) / pas
        c, s = math.cos(a), math.sin(a)
        r = n.r.uniform(.45, .68) / (abs(c) ** 4 + abs(s) ** 4) ** .25
        pts.append((CX + c * r * CX, CY + s * r * CY))
    for p, q in zip(pts, pts[1:] + pts[:1]):
        n.corde(p, q, 3.4, .99, n.r.uniform(-.05, .05))


def reseau(numero):
    """@return réseau, chocs (x, y, naissance, rayon du broyat), chute par choc, part de dents"""
    if numero == 1:  # celui de la planche : choc en bas à gauche, puis à droite
        n = Reseau(29)
        chocs = [(196, 500, .05, 12), (1105, 236, .42, 9)]
        n.impact(196, 500, .05, 11, 200, 6.2, (900, 620, 420, 330, 300), .42, (30, 74, 132, 205), .55, -.35)
        n.impact(1105, 236, .42, 9, 150, 5.4, (1000, 640, 330, 260), .38, (26, 64, 118), .5, 2.75)
        n.pousse(1279, 430, 2.7, 560, 4.4, 1, .58, .25, .03, -.03, .18, 30)
        n.pousse(560, 0, 1.75, 460, 4.6, 1, .55, .25, .035, .05, .18, 30)
        n.pousse(880, 719, -1.9, 420, 5, 1, .68, .2, .03, -.05, .2, 30)
        n.pousse(0, 168, .3, 520, 4.2, 1, .72, .2, .04, .05, .2, 30)
        n.pousse(1010, 0, 1.2, 380, 4.4, 1, .8, .12, .03, .05, .2, 30)
    elif numero == 2:  # choc en haut à droite, puis en bas à gauche
        n = Reseau(65)
        chocs = [(1040, 170, .05, 12), (240, 560, .45, 10)]
        n.impact(1040, 170, .05, 11, 190, 6, (820, 640, 460, 360, 300), .42, (28, 70, 128, 200), .58, 2.7)
        n.impact(240, 560, .45, 10, 170, 5.4, (760, 520, 360, 280), .36, (28, 68, 124), .52, -.5)
        n.pousse(0, 250, .15, 560, 4.4, 1, .55, .25, .035, .04, .18, 30)
        n.pousse(700, 719, -1.3, 380, 4.6, 1, .64, .2, .03, .05, .2, 30)
        n.pousse(1279, 520, -2.9, 460, 4.4, 1, .7, .2, .035, -.04, .2, 30)
        n.pousse(420, 0, 1.4, 340, 4.2, 1, .8, .12, .03, -.05, .2, 30)
    else:  # choc en bas à droite, puis en haut à gauche
        n = Reseau(81)
        chocs = [(1030, 540, .05, 12), (210, 180, .45, 10)]
        n.impact(1030, 540, .05, 12, 190, 6.2, (860, 600, 440, 340, 300), .42, (28, 72, 130, 200), .56, -2.75)
        n.impact(210, 180, .45, 10, 165, 5.4, (780, 520, 340, 260), .36, (26, 66, 120), .52, .5)
        n.pousse(1279, 200, 2.95, 540, 4.4, 1, .56, .25, .035, .05, .18, 30)
        n.pousse(480, 719, -1.35, 380, 4.6, 1, .66, .2, .03, -.05, .2, 30)
        n.pousse(0, 470, -.2, 440, 4.4, 1, .72, .2, .035, .05, .2, 30)
        n.pousse(800, 0, 1.75, 320, 4.2, 1, .8, .12, .03, .05, .2, 30)
    rupture(n)
    return n, chocs, [rampe(.55, .92, 140), rampe(.68, .92, 118)], .85


# --- Les images -----------------------------------------------------------------------------

def octets(v):
    return np.clip(np.round(v), 0, 255).astype(np.uint8)


def image_verre(dx, dy, clair, absent):
    petit = lambda a: np.asarray(Image.fromarray(a.astype(np.float32)).resize((GW, GH), Image.BILINEAR))
    canaux = [128 + petit(np.clip(dx / DECALAGE, -1, 1)) * 127, 128 + petit(np.clip(dy / DECALAGE, -1, 1)) * 127,
              128 + petit(np.clip(clair / CLARTE, -1, 1)) * 127, 255 * (1 - petit(absent))]
    return Image.fromarray(np.stack([octets(c) for c in canaux], -1), 'RGBA')


def image_dessin(rvb, a):
    clair = np.where(a[..., None] > .004, rvb / np.maximum(a, .004)[..., None], 0)
    a = octets(a * 85) * 3  # un peu moins de nuances : des fichiers deux fois plus légers
    couleur = np.where(a[..., None] > 0, (octets(clair * 255) >> 2) << 2, 0).astype(np.uint8)
    return Image.fromarray(np.dstack([couleur, a.astype(np.uint8)]), 'RGBA')


def image_porte(porte):
    a = np.asarray(Image.fromarray(porte.astype(np.uint8) * 255).resize((SW, SH), Image.BOX)) > 127
    return Image.fromarray(np.dstack([np.zeros_like(a, np.uint8), a.astype(np.uint8) * 255]), 'LA')


def genere(tache):
    numero, sortie, seul = tache
    net, chocs, chute, dents = reseau(numero)
    avant = np.zeros((H, W), bool)
    for palier in range(1, PALIERS + 1):
        dx, dy, clair, absent, img, avant, porte = rend(net, palier / PALIERS, chocs, chute, dents, avant)
        image_porte(porte).save(sortie / f'ds_hold_{numero}_{palier}.png', optimize=True)
        if seul:
            continue
        image_verre(dx, dy, clair, absent).save(sortie / f'ds_glass_{numero}_{palier}.png', optimize=True)
        image_dessin(*img).save(sortie / f'ds_crack_{numero}_{palier}.png', optimize=True)
        print(f'réseau {numero}, palier {palier} : {100 * avant.mean():.1f} % de verre tombé', flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--sortie', type=Path, default=SORTIE)
    p.add_argument('--reseau', type=int, choices=range(1, VARIANTES + 1))
    p.add_argument('--porte', action='store_true')
    o = p.parse_args()
    o.sortie.mkdir(parents=True, exist_ok=True)
    numeros = [o.reseau] if o.reseau else range(1, VARIANTES + 1)
    with multiprocessing.Pool(len(numeros)) as pool:
        pool.map(genere, [(n, o.sortie, o.porte) for n in numeros])


if __name__ == '__main__':
    main()
