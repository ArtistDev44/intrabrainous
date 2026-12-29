#!/usr/bin/env python3
"""Planche « d'après la photo de verre fissuré » : diagnostics/masque/dapres_photo.png.

La photo de référence (diagnostics/masque/reference_verre.png) montre ce que le
jeu ne fait pas : PEU de fissures mais de LONGUES courbes qui traversent toute
la vitre (centre compris), de GRANDES écailles, une étoile d'impact avec ses
rayons et ses cordes, et une luminosité qui varie le long des traits (reflets).

Mesures sur la photo (contraste local > 40) : couverture 0,73 %, luminance
des traits p50 139 / p95 231, densité au centre 1,02 % > densité globale.

Ce outil génère un réseau dans cet esprit (courbes de Bézier, étoile + cordes,
longues traversantes), le rend en 3 maquettes, puis VERIFIE chiffré que le
résultat s'en approche (mêmes statistiques recalculées sur chaque panneau).
Fond : vraie capture du jeu recadrée hors HUD ; vignettage et sang dumpés.

Usage : apercu_masque_photo.py [chemin/vers/luajit]
"""
import math
import pathlib
import random
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

MOD = pathlib.Path(__file__).resolve().parents[1]
RACINE = MOD.parent
OUT = RACINE / "diagnostics" / "masque" / "dapres_photo.png"
PHOTO = RACINE / "diagnostics" / "masque" / "reference_verre.png"
CAPTURE_SANS = RACINE / "diagnostics" / "visuels" / "01_avant_sansmasque.png"
W, H = 640, 360
WEARS = (0.4, 0.9)          # quelques coups, puis très fissuré
CROP = (500, 120, 1920, 930)

LUAJIT = None
for cand in ([sys.argv[1]] if len(sys.argv) > 1 else []) + [
        str(RACINE / "_reference" / "luajit-src" / "src" / "luajit"), "luajit"]:
    if cand and (pathlib.Path(cand).exists() or cand == "luajit"):
        LUAJIT = cand
        break

DUMP = r"""
package.path = 'files/?.lua;' .. package.path
local view = require('scripts/gasmask_view')
local out = arg[1]
local W, H = 640, 360
local f = assert(io.open(out .. '/vignette.raw', 'wb'))
for y = 0, H - 1 do
    local v = (y + 0.5) / H * 2 - 1
    for x = 0, W - 1 do
        local u = (x + 0.5) / W * 2 - 1
        f:write(string.char(math.floor(view.vignetteAlpha(u, v) + 0.5)))
    end
end
f:close()
local g = assert(io.open(out .. '/red.rgba', 'wb'))
g:write(view.redBytes(0.4))
g:close()
"""


def dump(tmp):
    script = pathlib.Path(tmp) / "dump.lua"
    script.write_text(DUMP)
    subprocess.run([LUAJIT, str(script), tmp], cwd=MOD, check=True, capture_output=True, text=True)
    vig = (pathlib.Path(tmp) / "vignette.raw").read_bytes()
    red = Image.frombytes("RGBA", (480, 270), (pathlib.Path(tmp) / "red.rgba").read_bytes())
    return vig, red


def px(x):
    return (x + 1) * W / 2


def py(y):
    return (y + 1) * H / 2


def charge(path):
    img = Image.open(path).convert("RGBA")
    if img.size != (1920, 1080):
        img = img.resize((1920, 1080), Image.LANCZOS)
    return img.crop(CROP).resize((W, H), Image.LANCZOS)


# ---- le réseau : longues courbes, étoile d'impact, grandes écailles -------------
def bezier(p0, p1, p2, n=26):
    pts = []
    for k in range(n + 1):
        t = k / n
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]
        pts.append((x, y))
    return pts


def reseau(seed=7):
    """Polylignes en coordonnées -1..1 (x compressé par H/W pour des courbes rondes).
    Chaque fissure : pts, birth, force (poids de luminosité)."""
    rng = random.Random(seed)
    ASP = H / W  # 0.5625 : une unité x vaut ASP unité y à l'écran
    fissures = []

    def courbe(p0, angle, longueur, courbure, birth, force):
        # p0, direction, longueur (en unités y) ; courbure = flèche perpendiculaire
        p2 = (p0[0] + math.cos(angle) * longueur * ASP, p0[1] + math.sin(angle) * longueur)
        mx, my = (p0[0] + p2[0]) / 2, (p0[1] + p2[1]) / 2
        nx, ny = -math.sin(angle), math.cos(angle)
        p1 = (mx + nx * courbure * ASP, my + ny * courbure)
        fissures.append(dict(pts=bezier(p0, p1, p2), birth=birth, force=force))
        return fissures[-1]["pts"]

    # --- étoile d'impact, à gauche du centre (comme la photo) : rayons COURTS ---
    ix, iy = -0.66, 0.22
    n_rayons = 7
    rayons = []
    for k in range(n_rayons):
        a = k / n_rayons * 2 * math.pi + rng.uniform(-0.18, 0.18)
        L = rng.choice((0.10, 0.14, 0.18, 0.24, 0.30, 0.38))
        pts = courbe((ix, iy), a, L, rng.uniform(-0.08, 0.08) * L,
                     0.04 + 0.03 * k, 1.0 - 0.06 * k)
        fissures[-1]["rayon"] = True  # s'estompe avec la distance au choc
        rayons.append(pts)
    # cordes : relient les rayons proches du choc (petites écailles, comme la photo)
    for t, birth in ((0.45, 0.26), (0.75, 0.40)):
        for k in range(n_rayons):
            a_pts = rayons[k]
            b_pts = rayons[(k + 1) % n_rayons]
            ia = min(len(a_pts) - 1, int(t * (len(a_pts) - 1)))
            ib = min(len(b_pts) - 1, int(t * (len(b_pts) - 1)))
            pa, pb = a_pts[ia], b_pts[ib]
            if math.hypot((pa[0] - pb[0]) / ASP, pa[1] - pb[1]) > 0.42:
                continue  # corde trop longue : l'écaille serait énorme
            mx, my = (pa[0] + pb[0]) / 2, (pa[1] + pb[1]) / 2
            nx, ny = -(pb[1] - pa[1]), (pb[0] - pa[0]) / ASP
            nl = math.hypot(nx, ny) or 1
            courb = rng.uniform(-0.04, 0.04)
            p1 = (mx + nx / nl * courb * ASP, my + ny / nl * courb)
            fissures.append(dict(pts=bezier(pa, p1, pb, 12), birth=birth + rng.uniform(0, 0.06),
                                 force=0.5))

    # --- longues traversantes : d'un bord à l'autre, centre compris, mais FAIBLES ---
    for j in range(4):
        a0 = rng.uniform(0, 2 * math.pi)
        sx, sy = math.cos(a0), math.sin(a0)
        p0 = (max(-0.98, min(0.98, sx * 1.05)), max(-0.98, min(0.98, sy * 1.05)))
        a1 = a0 + math.pi + rng.uniform(-0.5, 0.5)
        ex, ey = math.cos(a1), math.sin(a1)
        p2 = (max(-0.98, min(0.98, ex * 1.05)), max(-0.98, min(0.98, ey * 1.05)))
        mx, my = (p0[0] + p2[0]) / 2 + rng.uniform(-0.25, 0.25), (p0[1] + p2[1]) / 2 + rng.uniform(-0.25, 0.25)
        fissures.append(dict(pts=bezier(p0, (mx, my), p2, 30),
                             birth=0.22 + 0.09 * j, force=0.42 + 0.06 * rng.random()))

    # --- branches secondaires, courtes et faibles ---
    for j in range(3):
        base = fissures[rng.randrange(len(fissures))]
        pts = base["pts"]
        i0 = rng.randrange(len(pts) // 3, 2 * len(pts) // 3)
        x0, y0 = pts[i0]
        x1, y1 = pts[min(i0 + 1, len(pts) - 1)]
        a = math.atan2(y1 - y0, (x1 - x0) / ASP) + rng.choice((-1, 1)) * rng.uniform(0.5, 1.1)
        courbe((x0, y0), a, rng.uniform(0.10, 0.25), rng.uniform(-0.05, 0.05),
               0.55 + 0.05 * j, 0.3)
    return fissures, (ix, iy)


def segments_de(fissures, wear):
    """Aplati les polylignes vivantes en segments pour la réfraction."""
    segs = []
    for f in fissures:
        if f["birth"] > wear:
            continue
        pts = f["pts"]
        for k in range(len(pts) - 1):
            segs.append(dict(x1=pts[k][0], y1=pts[k][1], x2=pts[k + 1][0], y2=pts[k + 1][1],
                             force=f["force"]))
    return segs


# ---- réfraction (numpy), comme view.glassBytes ---------------------------------
def refraction(scene, segs, impact, force=2.6, portee=3.5):
    arr = np.asarray(scene).astype(np.float32)
    dx = np.zeros((H, W), np.float32)
    dy = np.zeros((H, W), np.float32)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    for s in segs:
        x1, y1, x2, y2 = px(s["x1"]), py(s["y1"]), px(s["x2"]), py(s["y2"])
        R = portee
        x0 = max(0, int(min(x1, x2) - R - 1)); x3 = min(W, int(max(x1, x2) + R + 2))
        y0 = max(0, int(min(y1, y2) - R - 1)); y3 = min(H, int(max(y1, y2) + R + 2))
        if x0 >= x3 or y0 >= y3:
            continue
        sx = xx[y0:y3, x0:x3] - x1
        sy = yy[y0:y3, x0:x3] - y1
        vx, vy = x2 - x1, y2 - y1
        L2 = vx * vx + vy * vy
        if L2 < 1e-6:
            continue
        t = np.clip((sx * vx + sy * vy) / L2, 0, 1)
        cx = sx - t * vx
        cy = sy - t * vy
        d = np.sqrt(cx * cx + cy * cy)
        m = d < R
        if not m.any():
            continue
        nl = math.sqrt(L2)
        nx, ny = -vy / nl, vx / nl
        side = np.sign(cx * nx + cy * ny)
        side[side == 0] = 1
        amp = force * s["force"] * (1 - d / R) * m * side
        dx[y0:y3, x0:x3] += nx * amp
        dy[y0:y3, x0:x3] += ny * amp
    cx, cy = px(impact[0]), py(impact[1])  # effet loupe au point de choc
    r = 10.0
    x0 = max(0, int(cx - r - 1)); x3 = min(W, int(cx + r + 2))
    y0 = max(0, int(cy - r - 1)); y3 = min(H, int(cy + r + 2))
    sx = xx[y0:y3, x0:x3] - cx
    sy = yy[y0:y3, x0:x3] - cy
    d = np.sqrt(sx * sx + sy * sy)
    fall = np.where(d < r, 1 - d / r, 0)
    amp = 0.9 * force * fall / np.maximum(d, 0.001)
    dx[y0:y3, x0:x3] += sx * amp
    dy[y0:y3, x0:x3] += sy * amp
    src_x = np.clip(np.round(xx + dx), 0, W - 1).astype(np.int32)
    src_y = np.clip(np.round(yy + dy), 0, H - 1).astype(np.int32)
    return Image.fromarray(arr[src_y, src_x].astype(np.uint8), "RGBA")


# ---- les trois rendus -----------------------------------------------------------
def _traits(fissures, wear, rng, sombre=True, eclats=True):
    """Traits fins dont la luminosité varie LISSEMENT le long de la fissure."""
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(calque)
    for f in fissures:
        if f["birth"] > wear:
            continue
        pts = [(px(x), py(y)) for x, y in f["pts"]]
        n = len(pts) - 1
        phase = rng.uniform(0, 6.28)
        freq = rng.uniform(4, 9)
        rayon = f.get("rayon", False)
        eclat_restant = 0
        for k in range(n):
            t = k / max(1, n - 1)
            ondulation = 0.5 + 0.5 * math.sin(t * freq + phase)
            a = f["force"] * (38 + 105 * ondulation)
            if rayon:
                a *= 1 - 0.6 * t  # le rayon s'estompe en s'éloignant du choc
            a *= 0.85 + 0.3 * rng.random()
            if eclat_restant > 0:  # un reflet franc dure 2-3 segments (un dash lumineux)
                a = rng.uniform(210, 253)
                eclat_restant -= 1
            elif eclats and rng.random() < 0.09:
                a = rng.uniform(210, 253)
                eclat_restant = rng.randint(1, 2)
            a = int(max(12, min(253, a)))
            col = (238, 246, 242) if rng.random() < 0.8 else (198, 212, 208)
            if sombre:
                d.line((pts[k][0] + 1, pts[k][1] + 1, pts[k + 1][0] + 1, pts[k + 1][1] + 1),
                       fill=(6, 9, 11, int(a * 0.3)), width=1)
            d.line((pts[k], pts[k + 1]), fill=col + (a,), width=1)
    return calque


def rendu_photo(fissures, impact, wear):
    """A. fidèle à la photo : traits fins à luminosité variable, ombre légère."""
    rng = random.Random(97)
    calque = _traits(fissures, wear, rng, sombre=True)
    d = ImageDraw.Draw(calque)
    cx, cy = px(impact[0]), py(impact[1])
    d.ellipse((cx - 2, cy - 2, cx + 2, cy + 2), fill=(240, 248, 244, 200))  # cœur du choc
    d.ellipse((cx - 4, cy - 4, cx + 4, cy + 4), outline=(220, 232, 228, 90), width=1)
    return calque


def rendu_epais(fissures, impact, wear):
    """B. verre épais : même réseau, double arête et bande de reflet sur une traversante."""
    rng = random.Random(31)
    calque = _traits(fissures, wear, rng, sombre=True)
    d = ImageDraw.Draw(calque)
    vivantes = [f for f in fissures if f["birth"] <= wear]
    longue = max(vivantes, key=lambda f: len(f["pts"]))
    pts = [(px(x), py(y)) for x, y in longue["pts"]]
    for k in range(len(pts) - 1):  # la bande brillante de la photo (bord d'écaille)
        t = k / max(1, len(pts) - 2)
        a = int(90 + 130 * (0.5 + 0.5 * math.sin(t * 9 + 1.3)))
        d.line((pts[k], pts[k + 1]), fill=(242, 250, 246, a), width=2)
        d.line((pts[k][0] + 2, pts[k][1] + 1, pts[k + 1][0] + 2, pts[k + 1][1] + 1),
               fill=(210, 224, 220, int(a * 0.4)), width=1)
    cx, cy = px(impact[0]), py(impact[1])
    d.ellipse((cx - 3, cy - 3, cx + 3, cy + 3), fill=(238, 246, 242, 210))
    return calque


def rendu_ancien(fissures, impact, wear):
    """C. verre ancien : poussière dans les fissures (cœur sombre), choc écrasé, crazing discret."""
    rng = random.Random(59)
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(calque)
    for f in fissures:
        if f["birth"] > wear:
            continue
        pts = [(px(x), py(y)) for x, y in f["pts"]]
        n = len(pts) - 1
        phase = rng.uniform(0, 6.28)
        rayon = f.get("rayon", False)
        for k in range(n):
            t = k / max(1, n - 1)
            a = int(f["force"] * (26 + 80 * (0.5 + 0.5 * math.sin(t * 7 + phase))))
            if rayon:
                a = int(a * (1 - 0.6 * t))
            d.line((pts[k], pts[k + 1]), fill=(12, 16, 18, min(170, int(a * 0.9) + 30)), width=1)  # poussière
            lèvre = max(12, int(a * 1.15))
            if rng.random() < 0.06:  # reflet franc sur la lèvre
                lèvre = rng.randint(200, 245)
            d.line((pts[k][0] - 1, pts[k][1], pts[k + 1][0] - 1, pts[k + 1][1]),
                   fill=(232, 242, 238, min(250, lèvre)), width=1)  # lèvre éclairée
    cx, cy = px(impact[0]), py(impact[1])
    pts = []
    for j in range(9):  # zone écrasée irrégulière
        a = j / 9 * 2 * math.pi
        r = 3.5 + rng.random() * 3
        pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
    d.polygon(pts, fill=(196, 206, 202, 130))
    d.line(pts + [pts[0]], fill=(236, 244, 240, 160), width=1)
    for _ in range(26):  # crazing discret autour du choc
        a = rng.random() * 2 * math.pi
        r = rng.uniform(6, 26)
        x, y = cx + math.cos(a) * r, cy + math.sin(a) * r
        ang = rng.random() * 6.28
        p2 = (x + math.cos(ang) * rng.uniform(2, 5), y + math.sin(ang) * rng.uniform(2, 5))
        d.line((x, y, p2[0], p2[1]), fill=(210, 224, 228, rng.randint(25, 60)), width=1)
    return calque


# ---- composition ------------------------------------------------------------------
def teinte_verre(scene, fort=1.0):
    """Le verre teint légèrement le monde (photo : R49 V57 B58, sombre et froid)."""
    arr = np.asarray(scene).astype(np.float32)
    arr[..., 0] *= 1 - 0.10 * fort
    arr[..., 1] *= 1 - 0.03 * fort
    arr[..., 2] *= 1 - 0.01 * fort
    arr *= 1 - 0.07 * fort
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def gouttes(wear):
    """Gouttes de sang SUR le verre, comme sur la photo."""
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(calque)
    rng = random.Random(13)
    for _ in range(int(10 + 22 * wear)):
        x, y = rng.uniform(0, W), rng.uniform(0, H * 0.85)
        r = rng.uniform(1.2, 3.4)
        d.ellipse((x - r, y - r, x + r, y + r), fill=(122, 16, 20, rng.randint(150, 220)))
        d.ellipse((x - r * 0.4, y - r * 0.4, x + r * 0.4, y + r * 0.4), fill=(70, 8, 10, 200))
        if rng.random() < 0.3:  # une coulure
            d.line((x, y, x + rng.uniform(-2, 2), y + rng.uniform(4, 12)),
                   fill=(110, 14, 18, 160), width=1)
    return calque


def panneau(scene, vig, red, traits, wear, refract=None, teint=1.0):
    img = teinte_verre(scene, teint)
    if refract:
        img = refract(img)
    voile = Image.new("RGBA", (W, H), (5, 7, 9, 0))
    voile.putalpha(Image.frombytes("L", (W, H), vig))
    img.alpha_composite(voile)
    sang = red.resize((W, H), Image.BILINEAR)
    sang.putalpha(sang.getchannel("A").point(lambda v: int(v * 0.4)))
    img.alpha_composite(sang)
    img.alpha_composite(gouttes(wear))
    if traits is not None:
        img.alpha_composite(traits)
    return img


# ---- vérification chiffrée --------------------------------------------------------
def stats(img):
    g = img.convert("L")
    a = np.asarray(g).astype(np.float32)
    blur = np.asarray(g.filter(ImageFilter.GaussianBlur(6))).astype(np.float32)
    mask = (a - blur) > 40
    vals = a[mask]
    h, w = a.shape
    return dict(
        couv=100 * mask.mean(),
        p50=float(np.percentile(vals, 50)) if vals.size else 0,
        p95=float(np.percentile(vals, 95)) if vals.size else 0,
        centre=100 * mask[h // 4:3 * h // 4, w // 4:3 * w // 4].mean(),
    )


def police(taille, gras=False):
    nom = "DejaVuSans-Bold.ttf" if gras else "DejaVuSans.ttf"
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/" + nom, taille)


GRIS = (154, 150, 140)
CLAIR = (236, 236, 228)


def main():
    with tempfile.TemporaryDirectory() as tmp:
        vig, red = dump(tmp)
    scene = charge(CAPTURE_SANS)
    photo = Image.open(PHOTO).convert("RGBA")
    photo_stats_img = photo.resize((640, int(photo.height * 640 / photo.width)), Image.LANCZOS)
    s_photo = stats(photo_stats_img)

    fissures, impact = reseau()
    rendus = {
        "photo": (rendu_photo, 2.8, 1.0),
        "epais": (rendu_epais, 4.5, 1.0),
        "ancien": (rendu_ancien, 1.8, 1.6),
    }
    panels = {}
    for cle, (fn, force, teint) in rendus.items():
        panels[cle] = {}
        for w in WEARS:
            segs = segments_de(fissures, w)
            panels[cle][w] = panneau(
                scene, vig, red, fn(fissures, impact, w), w, teint=teint,
                refract=lambda img, f=force, s=segs: refraction(img, s, impact, force=f))

    NOMS = {
        "photo": ("A. Fidèle à la photo", "traits fins à luminosité variable, ombre légère,"),
        "epais": ("B. Verre épais", "même réseau, double arête et bande de reflet,"),
        "ancien": ("C. Verre ancien", "poussière dans les fissures, choc écrasé, crazing discret,"),
    }
    DETAILS = {
        "photo": "longues courbes traversantes, étoile et cordes, centre fissuré",
        "epais": "la traversante principale porte la bande brillante de la photo",
        "ancien": "verre sale et teinté ; le choc laisse une zone blanchâtre",
    }

    col, marge = W, 16
    planche = Image.new("RGBA", (3 * col + 4 * marge, 2080), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    d.text((marge, 14), "D'après la photo de verre fissuré — 3 maquettes vérifiées", font=police(22, True), fill=CLAIR)
    d.text((marge, 46), "réseau généré dans l'esprit de la photo (longues courbes, étoile + cordes, grandes écailles) ; statistiques recalculées sur chaque panneau",
           font=police(14), fill=GRIS)

    # référence : la photo + ses mesures
    ph = photo.resize((col, int(photo.height * col / photo.width)), Image.LANCZOS)
    planche.alpha_composite(ph, (marge, 78))
    d.text((marge, 78 + ph.height + 6), "RÉFÉRENCE (photo)", font=police(15, True), fill=CLAIR)
    x = marge + col + marge
    d.text((x, 78), "Mesures sur la photo (contraste local > 40) :", font=police(15, True), fill=CLAIR)
    for k, ligne in enumerate((
            "couverture des traits : %.2f %%" % s_photo["couv"],
            "luminance des traits : p50 %.0f, p95 %.0f" % (s_photo["p50"], s_photo["p95"]),
            "densité au centre : %.2f %% (globale %.2f %%)" % (s_photo["centre"], s_photo["couv"]),
            "",
            "À reproduire : peu de traits mais de longues courbes,",
            "de grandes écailles, des reflets le long des fissures,",
            "et des fissures qui traversent le centre du verre.")):
        d.text((x, 104 + k * 22), ligne, font=police(14), fill=GRIS if ligne else CLAIR)

    y0 = 78 + ph.height + 40
    resultats = {}
    for i, (cle, (titre, detail)) in enumerate(NOMS.items()):
        x = marge + i * (col + marge)
        d.text((x, y0), titre, font=police(19, True), fill=CLAIR)
        d.text((x, y0 + 28), detail, font=police(13), fill=GRIS)
        d.text((x, y0 + 46), DETAILS[cle], font=police(13), fill=GRIS)
        planche.alpha_composite(panels[cle][WEARS[0]], (x, y0 + 72))
        d.text((x, y0 + 436), "quelques coups (usure 40 %)", font=police(13), fill=GRIS)
        planche.alpha_composite(panels[cle][WEARS[1]], (x, y0 + 458))
        d.text((x, y0 + 822), "très fissuré (usure 90 %)", font=police(13), fill=GRIS)
        it = impact
        cx, cy = int(px(it[0])), int(py(it[1]))
        bw, bh = 214, 120
        bx = min(max(0, cx - bw // 2), W - bw)
        by = min(max(0, cy - bh // 2), H - bh)
        zoom = panels[cle][WEARS[1]].crop((bx, by, bx + bw, by + bh)).resize((bw * 3, bh * 3), Image.NEAREST)
        planche.alpha_composite(zoom, (x, y0 + 844))
        d.text((x, y0 + 1208), "détail ×3 autour de l'impact (usure 90 %)", font=police(13), fill=GRIS)
        resultats[cle] = stats(panels[cle][WEARS[1]].convert("RGB"))

    # table de vérification
    yt = y0 + 1240
    d.text((marge, yt), "VÉRIFICATION (mêmes mesures que la photo, sur le panneau usure 90 %) :",
           font=police(15, True), fill=CLAIR)
    entetes = ("", "couverture", "lum. p50", "lum. p95", "densité centre")
    for j, h in enumerate(entetes):
        d.text((marge + j * 150, yt + 26), h, font=police(13, True), fill=CLAIR)
    lignes = [("photo (cible)", s_photo)] + [(NOMS[c][0], resultats[c]) for c in NOMS]
    for k, (nom, s) in enumerate(lignes):
        y = yt + 48 + k * 20
        d.text((marge, y), nom, font=police(13), fill=GRIS)
        d.text((marge + 150, y), "%.2f %%" % s["couv"], font=police(13), fill=GRIS)
        d.text((marge + 300, y), "%.0f" % s["p50"], font=police(13), fill=GRIS)
        d.text((marge + 450, y), "%.0f" % s["p95"], font=police(13), fill=GRIS)
        d.text((marge + 600, y), "%.2f %%" % s["centre"], font=police(13), fill=GRIS)
    d.text((marge, 2036), "Cible : couverture 0,5-1,5 %, p50 120-170, p95 > 200, densité centre >= globale. Planche : tools/apercu_masque_photo.py",
           font=police(13), fill=GRIS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)
    for nom, s in lignes:
        print("%-22s couv %.2f%%  p50 %.0f  p95 %.0f  centre %.2f%%" % (nom, s["couv"], s["p50"], s["p95"], s["centre"]))


main()
