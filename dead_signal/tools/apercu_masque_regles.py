#!/usr/bin/env python3
"""Planche « règles de réalisme appliquées » : diagnostics/masque/regles.png.

Application des règles mesurées sur la photo (diagnostics/masque/reference_verre.png)
et confirmées par la recherche, sur la géométrie choisie (Écailles + centre
fragilisé, Voronoi à densité dégressive) :
  1. rainure sombre + lèvre claire d'un seul côté (lumière haut-gauche) ;
  2. apparence INVERSÉE selon la luminance du fond (rainure sur fond clair,
     lèvre sur fond sombre) — échantillonnée sur le vrai décor composé ;
  3. effilement de la largeur/luminosité le long de chaque fissure ;
  4. reflets localisés (dashes brillants) sur la lèvre ;
  5. double lèvre sur les fissures larges près du choc (parallaxe) ;
  6. réfraction asymétrique (les deux lèvres glissent en sens contraire) ;
  7. teinte froide + assombrissement, poussière, zone écrasée, hackle, flou.

Trois niveaux cumulatifs pour voir l'apport de chaque règle. Statistiques
recalculées (contraste clair ET sombre) et comparées à la photo.

AUCUN changement appliqué au mod.

Usage : apercu_masque_regles.py [chemin/vers/luajit]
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
OUT = RACINE / "diagnostics" / "masque" / "regles.png"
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
            continue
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


def geo_ecailles_centre(seed=31):
    """Écailles + centre fragilisé : Voronoi à densité dégressive autour de (0,0)."""
    rng = random.Random(seed)
    centre = (0.0, 0.0)
    graines = [centre]
    for _ in range(15):
        a = rng.uniform(0, 2 * math.pi)
        r = 1.15 * rng.random() ** 1.7
        graines.append((math.cos(a) * r, math.sin(a) * r * 0.9))
    graines += [(0.95, 0.85), (-0.95, -0.8), (0.9, -0.9), (-0.9, 0.9)]
    aretes = aretes_voronoi(graines, rng)
    dmax = 1.3
    fissures = []
    for pts in aretes:
        mx = sum(p[0] for p in pts) / len(pts)
        my = sum(p[1] for p in pts) / len(pts)
        d = math.hypot(mx - centre[0], my - centre[1])
        fissures.append(dict(pts=pts, birth=0.06 + 0.6 * min(1, d / dmax) + rng.uniform(0, 0.06),
                             force=max(0.3, 1.0 - 0.45 * min(1, d / dmax)),
                             d_centre=d))
    return fissures, centre


# ---- réfraction asymétrique (règle 6) --------------------------------------------
def refraction(scene, segs, impact, force=2.8, portee=3.5, asym=1.0):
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
        # asymétrie : les deux lèvres glissent en sens contraire, pas à la même amplitude
        gagnant = np.where(side > 0, 1.0, asym)
        amp = force * s["force"] * (1 - d / R) * m * side * gagnant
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


def teinte_verre(scene, fort):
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


# ---- traits réalistes : rainure + lèvre, inversion selon le fond ------------------
def traits(fissures, wear, rng, bg_lum, niveau, impact):
    """bg_lum : luminance 0..255 du décor composé SOUS les traits (H x W)."""
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(calque)
    cx0, cy0 = px(impact[0]), py(impact[1])
    for f in fissures:
        if f["birth"] > wear:
            continue
        pts = [(px(x), py(y)) for x, y in f["pts"]]
        n = len(pts) - 1
        phase = rng.uniform(0, 6.28)
        freq = rng.uniform(4, 9)
        eclat_restant = 0
        for k in range(n):
            t = k / max(1, n - 1)
            x1, y1 = pts[k]
            x2, y2 = pts[k + 1]
            mx, my = int((x1 + x2) / 2), int((y1 + y2) / 2)
            mx = min(W - 1, max(0, mx)); my = min(H - 1, max(0, my))
            bg = bg_lum[my, mx] / 255.0
            # règle 3 : effilement le long de la fissure
            effile = 1 - 0.55 * t
            poids = (0.55 + 0.45 * f["force"]) * effile
            # règle 2 : INVERSION selon le fond — rainure sur fond clair, lèvre sur fond sombre
            # (calibré sur les profils mesurés : lèvre +35-45 sur fond sombre, rainure -50-90 sur fond clair)
            a_rainure = (25 + 260 * bg) * poids * (0.85 + 0.3 * rng.random())
            a_lèvre = (10 + 80 * (1 - bg)) * poids * (0.85 + 0.3 * rng.random())
            # règle 4 : reflets localisés sur la lèvre (dashes de 1-2 segments),
            # surtout visibles sur fond sombre, jamais en peinture blanche uniforme
            if eclat_restant > 0:
                a_lèvre = rng.uniform(190, 235)
                eclat_restant -= 1
            elif rng.random() < 0.05 and bg < 0.45:
                a_lèvre = rng.uniform(190, 235)
                eclat_restant = rng.randint(1, 2)
            a_rainure = int(max(10, min(235, a_rainure)))
            a_lèvre = int(max(10, min(253, a_lèvre)))
            # direction de la lèvre : côté lumière (haut-gauche), constant pour toutes
            vx, vy = x2 - x1, y2 - y1
            nl = math.hypot(vx, vy) or 1
            nx, ny = -vy / nl, vx / nl
            if nx + ny > 0:
                nx, ny = -nx, -ny
            ox, oy = int(round(nx)), int(round(ny))
            if ox == 0 and oy == 0:
                ox, oy = -1, 0
            # règle 3 bis : rainure plus large près du choc
            d_centre = math.hypot(mx - cx0, my - cy0) / (H / 2)
            large = niveau >= 1 and d_centre < 0.30 and t < 0.5
            coul_rainure = (8, 11, 13) if niveau < 3 else (16, 14, 11)  # règle 7 : poussière
            d.line((x1, y1, x2, y2), fill=coul_rainure + (a_rainure,), width=2 if large else 1)
            d.line((x1 + ox, y1 + oy, x2 + ox, y2 + oy), fill=(236, 244, 240, a_lèvre), width=1)
            # règle 5 : double lèvre (parallaxe dans l'épaisseur) près du choc, discrète
            if niveau >= 2 and large:
                a2 = int(a_lèvre * 0.30)
                d.line((x1 - 2 * ox, y1 - 2 * oy, x2 - 2 * ox, y2 - 2 * oy),
                       fill=(226, 238, 234, a2), width=1)
    if niveau >= 3:
        # règle 7 : hackle (rugosité) et poussière près du choc
        for _ in range(14):
            a = rng.uniform(0, 2 * math.pi)
            r = rng.uniform(4, 0.22 * H / 2)
            x, y = cx0 + math.cos(a) * r, cy0 + math.sin(a) * r
            ang = a + rng.uniform(-0.5, 0.5)
            ln = rng.uniform(3, 7)
            d.line((x, y, x + math.cos(ang) * ln, y + math.sin(ang) * ln),
                   fill=(10, 12, 14, rng.randint(50, 110)), width=1)
        # diffusion lumineuse : léger mélange flou, la photo reste nette
        calque = Image.blend(calque, calque.filter(ImageFilter.GaussianBlur(0.5)), 0.45)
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


def fond_pour_traits(scene, vig, red, wear, refract_fn, teint):
    """Décor composé SANS les traits : sert à échantillonner la luminance de fond."""
    img = teinte_verre(scene, teint)
    if refract_fn:
        img = refract_fn(img)
    voile = Image.new("RGBA", (W, H), (5, 7, 9, 0))
    voile.putalpha(Image.frombytes("L", (W, H), vig))
    img.alpha_composite(voile)
    sang = red.resize((W, H), Image.BILINEAR)
    sang.putalpha(sang.getchannel("A").point(lambda v: int(v * 0.4)))
    img.alpha_composite(sang)
    return img


def panneau(fond, traits_img, wear, impact, choc):
    img = fond.copy()
    img.alpha_composite(gouttes(wear))
    img.alpha_composite(traits_img)
    d = ImageDraw.Draw(img)
    cx, cy = px(impact[0]), py(impact[1])
    if choc:
        # zone écrasée : cœur sombre (le trou) + bord broyé clair irrégulier, pas un blob blanc
        rng = random.Random(7)
        pts = []
        for j in range(11):
            a = j / 11 * 2 * math.pi
            r = 2.2 + rng.random() * 2.2
            pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        d.polygon(pts, fill=(188, 198, 194, 85))
        d.line(pts + [pts[0]], fill=(226, 236, 232, 110), width=1)
        for _ in range(5):  # éclats broyés rayonnants, courts
            a = rng.uniform(0, 2 * math.pi)
            r0 = rng.uniform(2.5, 4)
            ln = rng.uniform(2, 4)
            d.line((cx + math.cos(a) * r0, cy + math.sin(a) * r0,
                    cx + math.cos(a) * (r0 + ln), cy + math.sin(a) * (r0 + ln)),
                   fill=(228, 238, 234, rng.randint(70, 130)), width=1)
    # le point d'impact est un trou sombre, pas un point lumineux
    d.ellipse((cx - 1.6, cy - 1.6, cx + 1.6, cy + 1.6), fill=(18, 20, 19, 210))
    d.ellipse((cx - 2.6, cy - 2.6, cx + 2.6, cy + 2.6), outline=(200, 210, 206, 90), width=1)
    return img


def stats(img):
    """Contraste local clair ET sombre (les rainures sombres comptent aussi)."""
    g = img.convert("L")
    a = np.asarray(g).astype(np.float32)
    blur = np.asarray(g.filter(ImageFilter.GaussianBlur(6))).astype(np.float32)
    diff = a - blur
    clair = diff > 40
    sombre = diff < -40
    vals = a[clair]
    h, w = a.shape
    return dict(couv_c=100 * clair.mean(), couv_s=100 * sombre.mean(),
                p50=float(np.percentile(vals, 50)) if vals.size else 0,
                p95=float(np.percentile(vals, 95)) if vals.size else 0,
                centre=100 * clair[h // 4:3 * h // 4, w // 4:3 * w // 4].mean())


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

    fissures, impact = geo_ecailles_centre()
    NIVEAUX = {
        1: dict(titre="1. Rainure & lèvre", l1="rainure sombre + lèvre claire d'un côté, inversion selon le fond,",
                l2="effilement le long des fissures, reflets localisés — réfraction douce, teinte légère",
                force=2.2, asym=1.0, teint=lambda w: 0.8, choc=False),
        2: dict(titre="2. + Verre épais", l1="double lèvre près du choc (parallaxe) et réfraction asymétrique :",
                l2="les deux lèvres du décor glissent en sens contraire — teinte froide renforcée",
                force=3.6, asym=0.5, teint=lambda w: 1.2, choc=False),
        3: dict(titre="3. + Matière & usure", l1="poussière dans les rainures, hackle et zone écrasée au centre,",
                l2="flou de diffusion, assombrissement qui croît avec l'usure",
                force=3.0, asym=0.6, teint=lambda w: 0.9 + 0.9 * w, choc=True),
    }
    panels = {}
    for niv, cfg in NIVEAUX.items():
        panels[niv] = {}
        for w in WEARS:
            segs = segments_de(fissures, w)
            teint = cfg["teint"](w)
            refract_fn = (lambda img, f=cfg["force"], a=cfg["asym"], s=segs:
                          refraction(img, s, impact, force=f, asym=a))
            fond = fond_pour_traits(scene, vig, red, w, refract_fn, teint)
            bg_lum = np.asarray(fond.convert("L"))
            traits_img = traits(fissures, w, random.Random(97), bg_lum, niv, impact)
            panels[niv][w] = panneau(fond, traits_img, w, impact, choc=cfg["choc"] and w > 0.5)

    col, marge = W, 16
    planche = Image.new("RGBA", (3 * col + 4 * marge, 2080), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    d.text((marge, 14), "Règles de réalisme appliquées — 3 niveaux cumulatifs", font=police(22, True), fill=CLAIR)
    d.text((marge, 46), "géométrie choisie (Écailles + centre fragilisé) ; chaque niveau ajoute les règles mesurées sur la photo — aucun changement appliqué au mod",
           font=police(14), fill=GRIS)

    ph = photo.resize((col, int(photo.height * col / photo.width)), Image.LANCZOS)
    planche.alpha_composite(ph, (marge, 78))
    d.text((marge, 78 + ph.height + 6), "RÉFÉRENCE (photo)", font=police(15, True), fill=CLAIR)
    x = marge + col + marge
    d.text((x, 78), "Cible (mesures sur la photo, contraste clair et sombre) :", font=police(15, True), fill=CLAIR)
    for k, ligne in enumerate((
            "traits clairs %.2f %% — traits sombres %.2f %%" % (s_photo["couv_c"], s_photo["couv_s"]),
            "luminance des traits clairs : p50 %.0f, p95 %.0f" % (s_photo["p50"], s_photo["p95"]),
            "densité au centre %.2f %%" % s_photo["centre"],
            "",
            "rappel des règles : rainure + lèvre d'un côté, inversion selon",
            "le fond, effilement, reflets localisés, double lèvre, réfraction")):
        d.text((x, 104 + k * 22), ligne, font=police(14), fill=GRIS if ligne else CLAIR)

    y0 = 78 + ph.height + 40
    resultats = {}
    for i, (niv, cfg) in enumerate(NIVEAUX.items()):
        x = marge + i * (col + marge)
        d.text((x, y0), cfg["titre"], font=police(19, True), fill=CLAIR)
        d.text((x, y0 + 28), cfg["l1"], font=police(13), fill=GRIS)
        d.text((x, y0 + 46), cfg["l2"], font=police(13), fill=GRIS)
        planche.alpha_composite(panels[niv][WEARS[0]], (x, y0 + 72))
        d.text((x, y0 + 436), "usure 40 %", font=police(13), fill=GRIS)
        planche.alpha_composite(panels[niv][WEARS[1]], (x, y0 + 458))
        d.text((x, y0 + 822), "usure 90 %", font=police(13), fill=GRIS)
        cx, cy = int(px(impact[0])), int(py(impact[1]))
        bw, bh = 214, 120
        bx = min(max(0, cx - bw // 2), W - bw)
        by = min(max(0, cy - bh // 2), H - bh)
        zoom = panels[niv][WEARS[1]].crop((bx, by, bx + bw, by + bh)).resize((bw * 3, bh * 3), Image.NEAREST)
        planche.alpha_composite(zoom, (x, y0 + 844))
        d.text((x, y0 + 1208), "détail ×3 autour du centre (usure 90 %)", font=police(13), fill=GRIS)
        resultats[niv] = stats(panels[niv][WEARS[1]].convert("RGB"))

    yt = y0 + 1240
    d.text((marge, yt), "VÉRIFICATION (mêmes mesures que la photo, panneau usure 90 %) :",
           font=police(15, True), fill=CLAIR)
    for j, h in enumerate(("", "traits clairs", "traits sombres", "lum. p50", "lum. p95", "densité centre")):
        d.text((marge + j * 130, yt + 26), h, font=police(13, True), fill=CLAIR)
    lignes = [("photo (cible)", s_photo)] + [("niveau %d" % n, resultats[n]) for n in NIVEAUX]
    for k, (nom, s) in enumerate(lignes):
        y = yt + 48 + k * 20
        d.text((marge, y), nom, font=police(13), fill=GRIS)
        d.text((marge + 130, y), "%.2f %%" % s["couv_c"], font=police(13), fill=GRIS)
        d.text((marge + 260, y), "%.2f %%" % s["couv_s"], font=police(13), fill=GRIS)
        d.text((marge + 390, y), "%.0f" % s["p50"], font=police(13), fill=GRIS)
        d.text((marge + 520, y), "%.0f" % s["p95"], font=police(13), fill=GRIS)
        d.text((marge + 650, y), "%.2f %%" % s["centre"], font=police(13), fill=GRIS)
    d.text((marge, 2036), "Aucun changement appliqué au mod : le niveau retenu ira dans crackBytes/glassBytes/build de gasmask_view.lua. Planche : tools/apercu_masque_regles.py",
           font=police(13), fill=GRIS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)
    for nom, s in lignes:
        print("%-22s clair %.2f%%  sombre %.2f%%  p50 %.0f  p95 %.0f  centre %.2f%%"
              % (nom, s["couv_c"], s["couv_s"], s["p50"], s["p95"], s["centre"]))


main()
