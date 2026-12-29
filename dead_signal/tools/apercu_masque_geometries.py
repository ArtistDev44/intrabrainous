#!/usr/bin/env python3
"""Planche « géométries réécrites » : diagnostics/masque/geometries.png.

Trois PROPIONS de réseau de fissures (la géométrie, pas seulement le rendu),
dans l'esprit de la photo diagnostics/masque/reference_verre.png. Rendu
identique pour les trois (traits fins à luminosité variable, reflets, légère
réfraction) pour comparer les géométries elles-mêmes. Statistiques recalculées
sur chaque panneau et comparées à la photo.

AUCUN changement n'est appliqué au mod : ces géométries n'existent que dans cet
outil tant que l'utilisateur n'a pas choisi. La géométriretenue ira dans
build()/NODES de files/scripts/gasmask_view.lua.

Usage : apercu_masque_geometries.py [chemin/vers/luajit]
"""
import math
import pathlib
import random
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

MOD = pathlib.Path(__file__).resolve().parents[1]
RACINE = MOD.parent
OUT = RACINE / "diagnostics" / "masque" / "geometries.png"
PHOTO = RACINE / "diagnostics" / "masque" / "reference_verre.png"
CAPTURE_SANS = RACINE / "diagnostics" / "visuels" / "01_avant_sansmasque.png"
W, H = 640, 360
WEARS = (0.4, 0.9)
CROP = (500, 120, 1920, 930)
ASP = H / W  # 0.5625 : une unité x vaut ASP unité y à l'écran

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


def bezier(p0, p1, p2, n=26):
    pts = []
    for k in range(n + 1):
        t = k / n
        pts.append(((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
                    (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]))
    return pts


# ---- géométrie 1 : « Traversantes » (étoile compacte + longues courbes) ---------
def geo_traversantes(seed=7):
    rng = random.Random(seed)
    fissures = []

    def courbe(p0, angle, longueur, courbure, birth, force, rayon=False):
        p2 = (p0[0] + math.cos(angle) * longueur * ASP, p0[1] + math.sin(angle) * longueur)
        mx, my = (p0[0] + p2[0]) / 2, (p0[1] + p2[1]) / 2
        nx, ny = -math.sin(angle), math.cos(angle)
        p1 = (mx + nx * courbure * ASP, my + ny * courbure)
        fissures.append(dict(pts=bezier(p0, p1, p2), birth=birth, force=force, rayon=rayon))
        return fissures[-1]["pts"]

    ix, iy = -0.66, 0.22
    n_rayons = 7
    rayons = []
    for k in range(n_rayons):
        a = k / n_rayons * 2 * math.pi + rng.uniform(-0.18, 0.18)
        L = rng.choice((0.10, 0.14, 0.18, 0.24, 0.30, 0.38))
        rayons.append(courbe((ix, iy), a, L, rng.uniform(-0.08, 0.08) * L,
                             0.04 + 0.03 * k, 1.0 - 0.06 * k, rayon=True))
    for t, birth in ((0.45, 0.26), (0.75, 0.40)):
        for k in range(n_rayons):
            a_pts, b_pts = rayons[k], rayons[(k + 1) % n_rayons]
            ia = min(len(a_pts) - 1, int(t * (len(a_pts) - 1)))
            ib = min(len(b_pts) - 1, int(t * (len(b_pts) - 1)))
            pa, pb = a_pts[ia], b_pts[ib]
            if math.hypot((pa[0] - pb[0]) / ASP, pa[1] - pb[1]) > 0.42:
                continue
            mx, my = (pa[0] + pb[0]) / 2, (pa[1] + pb[1]) / 2
            nx, ny = -(pb[1] - pa[1]), (pb[0] - pa[0]) / ASP
            nl = math.hypot(nx, ny) or 1
            courb = rng.uniform(-0.04, 0.04)
            fissures.append(dict(pts=bezier(pa, (mx + nx / nl * courb * ASP, my + ny / nl * courb), pb, 12),
                                 birth=birth + rng.uniform(0, 0.06), force=0.5))
    for j in range(4):
        a0 = rng.uniform(0, 2 * math.pi)
        sx, sy = math.cos(a0), math.sin(a0)
        p0 = (max(-0.98, min(0.98, sx * 1.05)), max(-0.98, min(0.98, sy * 1.05)))
        a1 = a0 + math.pi + rng.uniform(-0.5, 0.5)
        ex, ey = math.cos(a1), math.sin(a1)
        p2 = (max(-0.98, min(0.98, ex * 1.05)), max(-0.98, min(0.98, ey * 1.05)))
        mx = (p0[0] + p2[0]) / 2 + rng.uniform(-0.25, 0.25)
        my = (p0[1] + p2[1]) / 2 + rng.uniform(-0.25, 0.25)
        fissures.append(dict(pts=bezier(p0, (mx, my), p2, 30),
                             birth=0.22 + 0.09 * j, force=0.42 + 0.06 * rng.random()))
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


# ---- géométrie 2 : « Écailles » (cellules de Voronoi = grandes plaques) ----------
def _clip(poly, mx, my, nx, ny):
    """Garde la partie du polygone où (p - m)·n <= 0 (Sutherland-Hodgman)."""
    out = []
    n = len(poly)
    for k in range(n):
        a, b = poly[k], poly[(k + 1) % n]
        da = (a[0] - mx) * nx + (a[1] - my) * ny
        db = (b[0] - mx) * nx + (b[1] - my) * ny
        if da <= 0:
            out.append(a)
        if (da < 0) != (db < 0) and da != db:
            t = da / (da - db)
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    return out


def geo_ecailles(seed=11):
    """Cellules de Voronoi dans l'espace écran (x/ASP) : les arêtes sont les fissures."""
    rng = random.Random(seed)
    graines = [(-0.66, 0.22), (0.1, -0.55), (0.75, -0.1), (-0.2, 0.6),
               (0.55, 0.55), (-0.85, -0.5), (0.3, 0.15), (-0.45, -0.15),
               (0.9, 0.3), (-0.3, -0.78), (0.85, 0.78), (-0.95, 0.02)]
    pts = [(x / ASP, y) for x, y in graines]  # espace écran
    xmin, xmax = -1 / ASP, 1 / ASP
    cells = []
    for i, p in enumerate(pts):
        poly = [(xmin, -1.0), (xmax, -1.0), (xmax, 1.0), (xmin, 1.0)]
        for j, q in enumerate(pts):
            if i == j:
                continue
            poly = _clip(poly, (p[0] + q[0]) / 2, (p[1] + q[1]) / 2, q[0] - p[0], q[1] - p[1])
            if not poly:
                break
        cells.append(poly)
    # arêtes uniques (une arête partagée par deux cellules n'est tracée qu'une fois)
    aretes = {}
    for poly in cells:
        for k in range(len(poly)):
            a, b = poly[k], poly[(k + 1) % len(poly)]
            ka = (round(a[0], 4), round(a[1], 4))
            kb = (round(b[0], 4), round(b[1], 4))
            cle = tuple(sorted((ka, kb)))
            aretes[cle] = (a, b)
    impact = graines[0]
    ix, iy = impact[0] / ASP, impact[1]
    dmax = max(math.hypot((x / ASP - ix), y - iy) for x, y in graines) or 1
    fissures = []
    for (a, b) in aretes.values():
        ax, ay = a[0] * ASP, a[1]
        bx, by = b[0] * ASP, b[1]
        # les bords du cadre ne sont pas des fissures
        if (abs(abs(ax) - 0.999) < 0.01 and abs(abs(bx) - 0.999) < 0.01) or \
           (abs(abs(ay) - 1.0) < 0.01 and abs(abs(by) - 1.0) < 0.01):
            continue
        d = math.hypot((ax + bx) / 2 / ASP - ix, (ay + by) / 2 - iy)
        birth = 0.08 + 0.55 * (d / dmax) + rng.uniform(0, 0.08)
        force = 0.95 - 0.35 * (d / dmax) + rng.uniform(-0.1, 0.1)
        # arête subdivisée avec un léger bruit perpendiculaire (trait organique)
        pts = []
        for k in range(5):
            t = k / 4
            x = ax + (bx - ax) * t
            y = ay + (by - ay) * t
            if 0 < k < 4:
                nx, ny = -(by - ay), (bx - ax) / ASP
                nl = math.hypot(nx, ny) or 1
                off = rng.uniform(-0.012, 0.012)
                x += nx / nl * off * ASP
                y += ny / nl * off
            pts.append((x, y))
        fissures.append(dict(pts=pts, birth=birth, force=max(0.25, force)))
    # petite étoile au point d'impact (sommet de cellules)
    for k in range(6):
        a = k / 6 * 2 * math.pi + rng.uniform(-0.2, 0.2)
        L = rng.uniform(0.10, 0.22)
        p2 = (ix + math.cos(a) * L * ASP, iy + math.sin(a) * L)
        mx, my = (ix + p2[0]) / 2, (iy + p2[1]) / 2
        fissures.append(dict(pts=bezier((ix, iy), (mx + rng.uniform(-0.02, 0.02), my), p2, 10),
                             birth=0.04 + 0.02 * k, force=1.0, rayon=True))
    return fissures, (ix, iy)


# ---- géométrie 3 : « Double impact » (deux chocs reliés) -------------------------
def geo_double_impact(seed=23):
    rng = random.Random(seed)
    fissures = []

    def etoile(ix, iy, n, birth0, echelle=1.0):
        rayons = []
        for k in range(n):
            a = k / n * 2 * math.pi + rng.uniform(-0.2, 0.2)
            L = rng.uniform(0.08, 0.30) * echelle
            p2 = (ix + math.cos(a) * L * ASP, iy + math.sin(a) * L)
            mx, my = (ix + p2[0]) / 2, (iy + p2[1]) / 2
            pts = bezier((ix, iy), (mx + rng.uniform(-0.03, 0.03) * ASP, my + rng.uniform(-0.03, 0.03)), p2, 12)
            fissures.append(dict(pts=pts, birth=birth0 + 0.03 * k, force=0.95 - 0.05 * k, rayon=True))
            rayons.append(pts)
        for t in (0.5, 0.8):
            for k in range(n):
                a_pts, b_pts = rayons[k], rayons[(k + 1) % n]
                ia = min(len(a_pts) - 1, int(t * (len(a_pts) - 1)))
                ib = min(len(b_pts) - 1, int(t * (len(b_pts) - 1)))
                pa, pb = a_pts[ia], b_pts[ib]
                if math.hypot((pa[0] - pb[0]) / ASP, pa[1] - pb[1]) > 0.3 * echelle:
                    continue
                fissures.append(dict(pts=bezier(pa, ((pa[0] + pb[0]) / 2, (pa[1] + pb[1]) / 2), pb, 10),
                                     birth=birth0 + 0.2 + rng.uniform(0, 0.06), force=0.5))

    a_impact = (-0.66, 0.22)
    b_impact = (0.55, -0.42)
    etoile(*a_impact, 7, 0.04, 1.0)
    etoile(*b_impact, 5, 0.50, 0.75)  # second choc, plus jeune et plus petit
    for j in range(2):  # fissures reliant les deux chocs
        mx = (a_impact[0] + b_impact[0]) / 2 + rng.uniform(-0.2, 0.2)
        my = (a_impact[1] + b_impact[1]) / 2 + rng.uniform(-0.25, 0.25)
        fissures.append(dict(pts=bezier(a_impact, (mx, my), b_impact, 30),
                             birth=0.30 + 0.1 * j, force=0.5))
    for j in range(2):  # traversantes
        a0 = rng.uniform(0, 2 * math.pi)
        sx, sy = math.cos(a0), math.sin(a0)
        p0 = (max(-0.98, min(0.98, sx * 1.05)), max(-0.98, min(0.98, sy * 1.05)))
        a1 = a0 + math.pi + rng.uniform(-0.5, 0.5)
        ex, ey = math.cos(a1), math.sin(a1)
        p2 = (max(-0.98, min(0.98, ex * 1.05)), max(-0.98, min(0.98, ey * 1.05)))
        mx = (p0[0] + p2[0]) / 2 + rng.uniform(-0.25, 0.25)
        my = (p0[1] + p2[1]) / 2 + rng.uniform(-0.25, 0.25)
        fissures.append(dict(pts=bezier(p0, (mx, my), p2, 30),
                             birth=0.35 + 0.12 * j, force=0.42))
    return fissures, a_impact


# ---- rendu identique pour les trois (pour comparer les géométries) --------------
def traits(fissures, wear, rng):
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
                a *= 1 - 0.6 * t
            a *= 0.85 + 0.3 * rng.random()
            if eclat_restant > 0:
                a = rng.uniform(210, 253)
                eclat_restant -= 1
            elif rng.random() < 0.09:
                a = rng.uniform(210, 253)
                eclat_restant = rng.randint(1, 2)
            a = int(max(12, min(253, a)))
            col = (238, 246, 242) if rng.random() < 0.8 else (198, 212, 208)
            d.line((pts[k][0] + 1, pts[k][1] + 1, pts[k + 1][0] + 1, pts[k + 1][1] + 1),
                   fill=(6, 9, 11, int(a * 0.3)), width=1)
            d.line((pts[k], pts[k + 1]), fill=col + (a,), width=1)
    cx, cy = None, None
    return calque


def segments_de(fissures, wear):
    segs = []
    for f in fissures:
        if f["birth"] > wear:
            continue
        pts = f["pts"]
        for k in range(len(pts) - 1):
            segs.append(dict(x1=pts[k][0], y1=pts[k][1], x2=pts[k + 1][0], y2=pts[k + 1][1],
                             force=f["force"]))
    return segs


def refraction(scene, segs, impact, force=2.8, portee=3.5):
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
    cx, cy = px(impact[0]), py(impact[1])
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


def teinte_verre(scene, fort=1.0):
    arr = np.asarray(scene).astype(np.float32)
    arr[..., 0] *= 1 - 0.10 * fort
    arr[..., 1] *= 1 - 0.03 * fort
    arr[..., 2] *= 1 - 0.01 * fort
    arr *= 1 - 0.07 * fort
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def gouttes(wear):
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(calque)
    rng = random.Random(13)
    for _ in range(int(10 + 22 * wear)):
        x, y = rng.uniform(0, W), rng.uniform(0, H * 0.85)
        r = rng.uniform(1.2, 3.4)
        d.ellipse((x - r, y - r, x + r, y + r), fill=(122, 16, 20, rng.randint(150, 220)))
        d.ellipse((x - r * 0.4, y - r * 0.4, x + r * 0.4, y + r * 0.4), fill=(70, 8, 10, 200))
    return calque


def panneau(scene, vig, red, traits_img, wear, segs, impact):
    img = teinte_verre(scene)
    img = refraction(img, segs, impact)
    voile = Image.new("RGBA", (W, H), (5, 7, 9, 0))
    voile.putalpha(Image.frombytes("L", (W, H), vig))
    img.alpha_composite(voile)
    sang = red.resize((W, H), Image.BILINEAR)
    sang.putalpha(sang.getchannel("A").point(lambda v: int(v * 0.4)))
    img.alpha_composite(sang)
    img.alpha_composite(gouttes(wear))
    img.alpha_composite(traits_img)
    # cœur du choc
    d = ImageDraw.Draw(img)
    cx, cy = px(impact[0]), py(impact[1])
    d.ellipse((cx - 2, cy - 2, cx + 2, cy + 2), fill=(240, 248, 244, 200))
    return img


def stats(img):
    g = img.convert("L")
    a = np.asarray(g).astype(np.float32)
    blur = np.asarray(g.filter(ImageFilter.GaussianBlur(6))).astype(np.float32)
    mask = (a - blur) > 40
    vals = a[mask]
    h, w = a.shape
    return dict(couv=100 * mask.mean(),
                p50=float(np.percentile(vals, 50)) if vals.size else 0,
                p95=float(np.percentile(vals, 95)) if vals.size else 0,
                centre=100 * mask[h // 4:3 * h // 4, w // 4:3 * w // 4].mean())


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
    s_photo = stats(photo.resize((640, int(photo.height * 640 / photo.width)), Image.LANCZOS))

    geos = {
        "traversantes": (geo_traversantes, "1. Traversantes",
                         "étoile compacte + 4 longues courbes bord à bord, centre fissuré"),
        "ecailles": (geo_ecailles, "2. Écailles",
                     "cellules de Voronoi : les fissures sont les arêtes de grandes plaques"),
        "double": (geo_double_impact, "3. Double impact",
                   "deux étoiles d'âges différents reliées par des fissures + traversantes"),
    }
    panels, impacts = {}, {}
    for cle, (fn, _, _) in geos.items():
        fissures, impact = fn()
        impacts[cle] = impact
        panels[cle] = {}
        for w in WEARS:
            segs = segments_de(fissures, w)
            panels[cle][w] = panneau(scene, vig, red, traits(fissures, w, random.Random(97)),
                                     w, segs, impact)

    col, marge = W, 16
    planche = Image.new("RGBA", (3 * col + 4 * marge, 2080), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    d.text((marge, 14), "Géométrie réécrite — 3 maquettes à choisir", font=police(22, True), fill=CLAIR)
    d.text((marge, 46), "même rendu pour les trois (traits à luminosité variable, reflets, réfraction) ; seule la géométrie change — aucun changement appliqué au mod",
           font=police(14), fill=GRIS)

    ph = photo.resize((col, int(photo.height * col / photo.width)), Image.LANCZOS)
    planche.alpha_composite(ph, (marge, 78))
    d.text((marge, 78 + ph.height + 6), "RÉFÉRENCE (photo)", font=police(15, True), fill=CLAIR)
    x = marge + col + marge
    d.text((x, 78), "Cible (mesures sur la photo) :", font=police(15, True), fill=CLAIR)
    for k, ligne in enumerate((
            "couverture %.2f %% — luminance p50 %.0f, p95 %.0f" % (s_photo["couv"], s_photo["p50"], s_photo["p95"]),
            "densité au centre %.2f %% (globale %.2f %%)" % (s_photo["centre"], s_photo["couv"]),
            "",
            "peu de traits, longues courbes, grandes écailles,",
            "reflets le long des fissures, centre traversé.")):
        d.text((x, 104 + k * 22), ligne, font=police(14), fill=GRIS if ligne else CLAIR)

    y0 = 78 + ph.height + 40
    resultats = {}
    for i, (cle, (_, titre, detail)) in enumerate(geos.items()):
        x = marge + i * (col + marge)
        d.text((x, y0), titre, font=police(19, True), fill=CLAIR)
        d.text((x, y0 + 28), detail, font=police(13), fill=GRIS)
        planche.alpha_composite(panels[cle][WEARS[0]], (x, y0 + 56))
        d.text((x, y0 + 420), "quelques coups (usure 40 %)", font=police(13), fill=GRIS)
        planche.alpha_composite(panels[cle][WEARS[1]], (x, y0 + 442))
        d.text((x, y0 + 806), "très fissuré (usure 90 %)", font=police(13), fill=GRIS)
        it = impacts[cle]
        cx, cy = int(px(it[0])), int(py(it[1]))
        bw, bh = 214, 120
        bx = min(max(0, cx - bw // 2), W - bw)
        by = min(max(0, cy - bh // 2), H - bh)
        zoom = panels[cle][WEARS[1]].crop((bx, by, bx + bw, by + bh)).resize((bw * 3, bh * 3), Image.NEAREST)
        planche.alpha_composite(zoom, (x, y0 + 828))
        d.text((x, y0 + 1192), "détail ×3 autour de l'impact principal (usure 90 %)", font=police(13), fill=GRIS)
        resultats[cle] = stats(panels[cle][WEARS[1]].convert("RGB"))

    yt = y0 + 1224
    d.text((marge, yt), "VÉRIFICATION (mêmes mesures que la photo, panneau usure 90 %) :",
           font=police(15, True), fill=CLAIR)
    for j, h in enumerate(("", "couverture", "lum. p50", "lum. p95", "densité centre")):
        d.text((marge + j * 150, yt + 26), h, font=police(13, True), fill=CLAIR)
    lignes = [("photo (cible)", s_photo)] + [(geos[c][1], resultats[c]) for c in geos]
    for k, (nom, s) in enumerate(lignes):
        y = yt + 48 + k * 20
        d.text((marge, y), nom, font=police(13), fill=GRIS)
        d.text((marge + 150, y), "%.2f %%" % s["couv"], font=police(13), fill=GRIS)
        d.text((marge + 300, y), "%.0f" % s["p50"], font=police(13), fill=GRIS)
        d.text((marge + 450, y), "%.0f" % s["p95"], font=police(13), fill=GRIS)
        d.text((marge + 600, y), "%.2f %%" % s["centre"], font=police(13), fill=GRIS)
    d.text((marge, 2036), "Aucun changement appliqué au mod : la géométrie retenue ira dans build()/NODES de gasmask_view.lua. Planche : tools/apercu_masque_geometries.py",
           font=police(13), fill=GRIS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)
    for nom, s in lignes:
        print("%-22s couv %.2f%%  p50 %.0f  p95 %.0f  centre %.2f%%" % (nom, s["couv"], s["p50"], s["p95"], s["centre"]))


main()
