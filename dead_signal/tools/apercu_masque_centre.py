#!/usr/bin/env python3
"""Planche « Écailles avec centre fragilisé » : diagnostics/masque/centre.png.

Suite du choix « Écailles » : on garde les plaques polygonales, mais autour
d'un CENTRE où le verre est plus fragilisé (plaques petites et fissures
precoces au centre, grandes plaques et fissures tardives vers les bords).
Trois variantes de ce principe, rendu identique, statistiques comparées à la
photo diagnostics/masque/reference_verre.png.

AUCUN changement appliqué au mod : ces géométries n'existent que dans cet
outil tant que l'utilisateur n'a pas choisi.

Usage : apercu_masque_centre.py [chemin/vers/luajit]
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
OUT = RACINE / "diagnostics" / "masque" / "centre.png"
PHOTO = RACINE / "diagnostics" / "masque" / "reference_verre.png"
CAPTURE_SANS = RACINE / "diagnostics" / "visuels" / "01_avant_sansmasque.png"
W, H = 640, 360
WEARS = (0.4, 0.9)
CROP = (500, 120, 1920, 930)
ASP = H / W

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
    return [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
             (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1])
            for t in (k / n for k in range(n + 1))]


def _clip(poly, mx, my, nx, ny):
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


def aretes_voronoi(graines, rng, jitter=0.012):
    """Arêtes uniques des cellules de Voronoi (espace écran x/ASP), hors cadre."""
    pts = [(x / ASP, y) for x, y in graines]
    xmin, xmax = -1 / ASP, 1 / ASP
    aretes = {}
    for i, p in enumerate(pts):
        poly = [(xmin, -1.0), (xmax, -1.0), (xmax, 1.0), (xmin, 1.0)]
        for j, q in enumerate(pts):
            if i == j:
                continue
            poly = _clip(poly, (p[0] + q[0]) / 2, (p[1] + q[1]) / 2, q[0] - p[0], q[1] - p[1])
            if not poly:
                break
        for k in range(len(poly)):
            a, b = poly[k], poly[(k + 1) % len(poly)]
            cle = tuple(sorted(((round(a[0], 4), round(a[1], 4)), (round(b[0], 4), round(b[1], 4)))))
            aretes[cle] = (a, b)
    fissures = []
    for (a, b) in aretes.values():
        ax, ay = a[0] * ASP, a[1]
        bx, by = b[0] * ASP, b[1]
        if (abs(abs(ax) - 0.999) < 0.01 and abs(abs(bx) - 0.999) < 0.01) or \
           (abs(abs(ay) - 1.0) < 0.01 and abs(abs(by) - 1.0) < 0.01):
            continue  # le cadre n'est pas une fissure
        pts = []
        for k in range(5):
            t = k / 4
            x = ax + (bx - ax) * t
            y = ay + (by - ay) * t
            if 0 < k < 4:
                nx, ny = -(by - ay), (bx - ax) / ASP
                nl = math.hypot(nx, ny) or 1
                off = rng.uniform(-jitter, jitter)
                x += nx / nl * off * ASP
                y += ny / nl * off
            pts.append((x, y))
        fissures.append(pts)
    return fissures


# ---- 1. « Dégradé central » : plaques petites au centre, grandes aux bords ------
def geo_degrade(seed=31):
    rng = random.Random(seed)
    centre = (0.0, 0.0)
    graines = [centre]
    for _ in range(15):  # densité décroissante avec la distance au centre
        a = rng.uniform(0, 2 * math.pi)
        r = 1.15 * rng.random() ** 1.7  # biais fort vers le centre
        graines.append((math.cos(a) * r, math.sin(a) * r * 0.9))
    graines += [(0.95, 0.85), (-0.95, -0.8), (0.9, -0.9), (-0.9, 0.9)]  # coins
    aretes = aretes_voronoi(graines, rng)
    dmax = 1.3
    fissures = []
    for pts in aretes:
        mx = sum(p[0] for p in pts) / len(pts)
        my = sum(p[1] for p in pts) / len(pts)
        d = math.hypot(mx / ASP - centre[0] / ASP, my - centre[1]) / ASP
        d = math.hypot(mx, my)
        fissures.append(dict(pts=pts, birth=0.06 + 0.6 * min(1, d / dmax) + rng.uniform(0, 0.06),
                             force=max(0.3, 1.0 - 0.45 * min(1, d / dmax))))
    return fissures, centre


# ---- 2. « Rayons + anneaux » : le motif d'impact classique, centré --------------
def geo_rayons_anneaux(seed=41):
    rng = random.Random(seed)
    cx, cy = -0.08, 0.06  # centre légèrement excentré, plus organique
    n_rayons = 11
    rayons = []
    fissures = []
    for k in range(n_rayons):
        a = k / n_rayons * 2 * math.pi + rng.uniform(-0.12, 0.12)
        r_max = rng.uniform(0.75, 1.15)
        pts = []
        for j in range(9):
            t = j / 8
            r = 0.03 + (r_max - 0.03) * t
            aa = a + rng.uniform(-0.05, 0.05) * t
            pts.append((cx + math.cos(aa) * r * ASP, cy + math.sin(aa) * r))
        fissures.append(dict(pts=pts, birth=0.05 + 0.02 * k, force=0.95, rayon=True))
        rayons.append(pts)
    for ri, (r, birth) in enumerate(((0.16, 0.22), (0.34, 0.40), (0.56, 0.60), (0.82, 0.80))):
        pts = []
        for k in range(n_rayons):
            a = k / n_rayons * 2 * math.pi
            rr = r * (0.88 + rng.random() * 0.24)
            pts.append((cx + math.cos(a) * rr * ASP, cy + math.sin(a) * rr))
        pts.append(pts[0])
        fissures.append(dict(pts=pts, birth=birth, force=0.62 - 0.06 * ri))
    return fissures, (cx, cy)


# ---- 3. « Front d'usure » : la fragilisation s'étend du centre vers les bords ---
def geo_front(seed=53):
    rng = random.Random(seed)
    centre = (0.05, -0.04)
    graines = [centre]
    for _ in range(13):
        a = rng.uniform(0, 2 * math.pi)
        r = 1.1 * rng.random() ** 1.4
        graines.append((centre[0] + math.cos(a) * r, centre[1] + math.sin(a) * r * 0.9))
    graines += [(0.95, 0.85), (-0.95, -0.8), (0.9, -0.9), (-0.9, 0.9)]
    aretes = aretes_voronoi(graines, rng, jitter=0.016)
    dmax = 1.25
    fissures = []
    for pts in aretes:
        mx = sum(p[0] for p in pts) / len(pts)
        my = sum(p[1] for p in pts) / len(pts)
        d = math.hypot(mx - centre[0], my - centre[1]) / dmax
        # front net : les fissures naissent en vague du centre vers les bords
        birth = 0.10 + 0.75 * min(1, d) ** 1.3 + rng.uniform(0, 0.05)
        fissures.append(dict(pts=pts, birth=birth, force=max(0.3, 1.0 - 0.5 * min(1, d))))
    return fissures, centre


# ---- rendu identique (pour comparer les géométries) ------------------------------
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


def panneau(scene, vig, red, traits_img, wear, segs, impact, choc=False):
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
    d = ImageDraw.Draw(img)
    cx, cy = px(impact[0]), py(impact[1])
    if choc:  # zone écrasée au centre fragilisé
        rng = random.Random(7)
        pts = []
        for j in range(9):
            a = j / 9 * 2 * math.pi
            r = 3.5 + rng.random() * 3
            pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        d.polygon(pts, fill=(196, 206, 202, 120))
        d.line(pts + [pts[0]], fill=(236, 244, 240, 160), width=1)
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
        "degrade": (geo_degrade, "1. Dégradé central", "plaques de Voronoi denses au centre, grandes aux bords ;",
                    "les fissures naissent au centre puis gagnent les bords", False),
        "rayons": (geo_rayons_anneaux, "2. Rayons + anneaux", "étoile à 11 rayons + 4 anneaux polygonaux autour du centre ;",
                   "le motif d'impact classique, cellules entre rayons et anneaux", False),
        "front": (geo_front, "3. Front d'usure", "plaques + naissance en vague : à 40 % seule la zone centrale est fissurée ;",
                  "à 90 % le front a atteint les bords, zone de choc écrasée au centre", True),
    }
    panels, impacts = {}, {}
    for cle, (fn, _, _, _, choc) in geos.items():
        fissures, impact = fn()
        impacts[cle] = impact
        panels[cle] = {}
        for w in WEARS:
            segs = segments_de(fissures, w)
            panels[cle][w] = panneau(scene, vig, red, traits(fissures, w, random.Random(97)),
                                     w, segs, impact, choc=choc and w > 0.5)

    col, marge = W, 16
    planche = Image.new("RGBA", (3 * col + 4 * marge, 2080), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    d.text((marge, 14), "Écailles avec centre fragilisé — 3 maquettes", font=police(22, True), fill=CLAIR)
    d.text((marge, 46), "le verre se fragilise autour d'un centre : plaques petites et fissures précoces au centre, grandes plaques vers les bords — aucun changement appliqué au mod",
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
    for i, (cle, (_, titre, l1, l2, _)) in enumerate(geos.items()):
        x = marge + i * (col + marge)
        d.text((x, y0), titre, font=police(19, True), fill=CLAIR)
        d.text((x, y0 + 28), l1, font=police(13), fill=GRIS)
        d.text((x, y0 + 46), l2, font=police(13), fill=GRIS)
        planche.alpha_composite(panels[cle][WEARS[0]], (x, y0 + 72))
        d.text((x, y0 + 436), "usure 40 %", font=police(13), fill=GRIS)
        planche.alpha_composite(panels[cle][WEARS[1]], (x, y0 + 458))
        d.text((x, y0 + 822), "usure 90 %", font=police(13), fill=GRIS)
        it = impacts[cle]
        cx, cy = int(px(it[0])), int(py(it[1]))
        bw, bh = 214, 120
        bx = min(max(0, cx - bw // 2), W - bw)
        by = min(max(0, cy - bh // 2), H - bh)
        zoom = panels[cle][WEARS[1]].crop((bx, by, bx + bw, by + bh)).resize((bw * 3, bh * 3), Image.NEAREST)
        planche.alpha_composite(zoom, (x, y0 + 844))
        d.text((x, y0 + 1208), "détail ×3 autour du centre fragilisé (usure 90 %)", font=police(13), fill=GRIS)
        resultats[cle] = stats(panels[cle][WEARS[1]].convert("RGB"))

    yt = y0 + 1240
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
    d.text((marge, 2036), "Aucun changement appliqué au mod : la géométrie retenue ira dans build()/NODES de gasmask_view.lua. Planche : tools/apercu_masque_centre.py",
           font=police(13), fill=GRIS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)
    for nom, s in lignes:
        print("%-24s couv %.2f%%  p50 %.0f  p95 %.0f  centre %.2f%%" % (nom, s["couv"], s["p50"], s["p95"], s["centre"]))


main()
