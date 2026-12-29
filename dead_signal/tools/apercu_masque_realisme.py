#!/usr/bin/env python3
"""Planche « la visière qui se fracture — rendu réaliste » : diagnostics/masque/realisme.png.

Réponse à « le rendu n'est pas réaliste » : les trois variantes ci-dessous ne
changent toujours que le RENDU des mêmes segments (seed 3, dumpés de
gasmask_view.lua), mais avec la physique du verre :
  - réfraction : le décor derrière est décalé de part et d'autre de chaque
    fêlure (comme view.glassBytes, déjà en jeu via config.gasmask.glass) ;
  - zone d'impact écrasée : petit polygone blanchâtre opaque au point de choc ;
  - lumière directionnelle : arête claire d'un côté, ombre de l'autre, avec des
    ruptures spéculaires le long du trait.
Fond : vraie capture du jeu sans masque (diagnostics/visuels), HUD patché ;
vignettage et sang dumpés du jeu. Référence : capture réelle avec masque +
dumps actuels de view.crackBytes.

Usage : apercu_masque_realisme.py [chemin/vers/luajit]
"""
import math
import pathlib
import random
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFont

MOD = pathlib.Path(__file__).resolve().parents[1]
RACINE = MOD.parent
OUT = RACINE / "diagnostics" / "masque" / "realisme.png"
CAPTURE_SANS = RACINE / "diagnostics" / "visuels" / "01_avant_sansmasque.png"
CAPTURE_AVEC = RACINE / "diagnostics" / "visuels" / "01_apres_masque.png"
W, H = 640, 360
CLEAR = 0.58
SEED = 3
WEARS = (0.35, 0.80)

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
local W, H, seed = 640, 360, 3
local function dumpbytes(name, bytes)
    local f = assert(io.open(out .. '/' .. name, 'wb'))
    f:write(bytes)
    f:close()
end
local f = assert(io.open(out .. '/vignette.raw', 'wb'))
for y = 0, H - 1 do
    local v = (y + 0.5) / H * 2 - 1
    for x = 0, W - 1 do
        local u = (x + 0.5) / W * 2 - 1
        f:write(string.char(math.floor(view.vignetteAlpha(u, v) + 0.5)))
    end
end
f:close()
dumpbytes('red.rgba', view.redBytes(0.4))
dumpbytes('cracks_w035.rgba', view.crackBytes(seed, 0.35))
dumpbytes('cracks_w080.rgba', view.crackBytes(seed, 0.80))
local segments, shards, impacts = view.cracks(seed, 99)
local f = assert(io.open(out .. '/network.txt', 'w'))
for _, s in ipairs(segments) do
    f:write(('S %s %.5f %.5f %.5f %.5f %.4f %.3f\n'):format(s.kind, s[1], s[2], s[3], s[4], s.birth, s.force))
end
for i, it in ipairs(impacts) do
    f:write(('I %d %.5f %.5f %.4f %.4f %.4f\n'):format(i, it[1], it[2], it.birth, it.holeAt or -1, it.holeSize or 0))
end
for _, wear in ipairs({0.35, 0.80}) do
    for n, points in ipairs(view.holes(seed, wear)) do
        local parts = {}
        for _, p in ipairs(points) do parts[#parts + 1] = ('%.5f,%.5f'):format(p[1], p[2]) end
        f:write(('P %.2f %d %s\n'):format(wear, n, table.concat(parts, ' ')))
    end
end
f:close()
"""


def dump(tmp):
    script = pathlib.Path(tmp) / "dump.lua"
    script.write_text(DUMP)
    subprocess.run([LUAJIT, str(script), tmp], cwd=MOD, check=True, capture_output=True, text=True)
    vig = (pathlib.Path(tmp) / "vignette.raw").read_bytes()
    red = Image.frombytes("RGBA", (480, 270), (pathlib.Path(tmp) / "red.rgba").read_bytes())
    cracks = {w: Image.frombytes("RGBA", (W, H), (pathlib.Path(tmp) / f"cracks_w{int(w*100):03d}.rgba").read_bytes())
              for w in WEARS}
    segments, impacts, holes = [], [], {w: [] for w in WEARS}
    for ligne in (pathlib.Path(tmp) / "network.txt").read_text().splitlines():
        parts = ligne.split()
        if parts[0] == "S":
            segments.append(dict(kind=parts[1], x1=float(parts[2]), y1=float(parts[3]),
                                 x2=float(parts[4]), y2=float(parts[5]),
                                 birth=float(parts[6]), force=float(parts[7])))
        elif parts[0] == "I":
            impacts.append(dict(i=int(parts[1]), x=float(parts[2]), y=float(parts[3]),
                                birth=float(parts[4]), hole_at=float(parts[5]), hole_size=float(parts[6])))
        elif parts[0] == "P":
            wear = float(parts[1])
            holes[wear].append([tuple(float(v) for v in p.split(",")) for p in parts[3:]])
    return vig, red, cracks, segments, impacts, holes


def px(x):
    return (x + 1) * W / 2


def py(y):
    return (y + 1) * H / 2


def vivant(items, wear):
    return [s for s in items if s["birth"] <= max(wear, 0.02)]


# ---- le décor : vraie capture du jeu, recadrée hors HUD ------------------------
# fenêtre 1920x1080 sans compteur, sans ligne fps ni panneau d'arme, ratio ~16:9
CROP = (500, 120, 1920, 930)


def charge(path):
    img = Image.open(path).convert("RGBA")
    if img.size != (1920, 1080):
        img = img.resize((1920, 1080), Image.LANCZOS)
    return img.crop(CROP).resize((W, H), Image.LANCZOS)


def decor():
    return charge(CAPTURE_SANS)


# ---- réfraction : le décor se décale de part et d'autre de chaque fêlure -------
def refraction(scene, segments, impacts, wear, force=2.6, portee=3.5):
    arr = np.asarray(scene).astype(np.float32)
    dx = np.zeros((H, W), np.float32)
    dy = np.zeros((H, W), np.float32)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    for s in vivant(segments, wear):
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
    for it in impacts:  # effet loupe autour du point de choc
        if it["birth"] > max(wear, 0.02):
            continue
        cx, cy = px(it["x"]), py(it["y"])
        r = 9.0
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


def masque_trous(holes):
    m = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(m)
    for points in holes:
        md.polygon([(px(x), py(y)) for x, y in points], fill=255)
    return m


def panneau(scene_brute, vig, red, traits, holes, refract=None):
    """réfraction -> vignettage réel -> sang réel -> brèches -> traits."""
    img = refract(scene_brute) if refract else scene_brute.copy()
    voile = Image.new("RGBA", (W, H), (5, 7, 9, 0))
    voile.putalpha(Image.frombytes("L", (W, H), vig))
    img.alpha_composite(voile)
    sang = red.resize((W, H), Image.BILINEAR)
    sang.putalpha(sang.getchannel("A").point(lambda v: int(v * 0.45)))  # le dump est plus fort que la session
    img.alpha_composite(sang)
    masque = masque_trous(holes) if holes else None
    if masque is not None:
        clair = scene_brute.point(lambda v: min(255, int(v * 1.18)))
        img.paste(clair, (0, 0), masque)
        d = ImageDraw.Draw(img)
        for points in holes:
            pts = [(px(x), py(y)) for x, y in points]
            d.line(pts + [pts[0]], fill=(8, 10, 12, 255), width=2)
            rng = random.Random(5)
            for _ in range(40):
                k = rng.randrange(len(pts))
                x, y = pts[k]
                d.point((x + rng.randint(-1, 1), y + rng.randint(-1, 1)),
                        fill=(226, 240, 236, rng.randint(120, 230)))
    if traits is not None:
        if masque is not None:  # dans la brèche, plus rien ne se dessine
            traits = traits.copy()
            traits.putalpha(ImageChops.multiply(
                traits.getchannel("A"), masque.point(lambda v: 255 - v)))
        img.alpha_composite(traits)
    return img


# ---- A. « Réfraction » : le verre se lit dans le décor décalé -------------------
def traits_refraction(segments, impacts, wear):
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(calque)
    rng = random.Random(31)
    for s in vivant(segments, wear):
        x1, y1, x2, y2 = px(s["x1"]), py(s["y1"]), px(s["x2"]), py(s["y2"])
        a = int((48 + 62 * s["force"]) * (0.6 if s["kind"] == "chord" else 1.0))
        d.line((x1, y1, x2, y2), fill=(212, 226, 222, a), width=1)
        # la lumière ne accroche que par endroits
        n = max(1, int(math.hypot(x2 - x1, y2 - y1) / 7))
        for k in range(n):
            if rng.random() < 0.5:
                t = rng.random()
                d.point((x1 + (x2 - x1) * t, y1 + (y2 - y1) * t),
                        fill=(238, 246, 242, rng.randint(90, 160)))
    for it in impacts:
        if it["birth"] > max(wear, 0.02):
            continue
        cx, cy = px(it["x"]), py(it["y"])
        d.ellipse((cx - 1, cy - 1, cx + 1, cy + 1), fill=(232, 240, 236, 130))
    return calque


# ---- B. « Verre fêlé, lumière rasante » -----------------------------------------
def traits_lumiere(segments, impacts, wear):
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(calque)
    rng = random.Random(47)
    clair, sombre = (226, 236, 232), (6, 9, 11)
    for s in vivant(segments, wear):
        x1, y1, x2, y2 = px(s["x1"]), py(s["y1"]), px(s["x2"]), py(s["y2"])
        base = (55 + 115 * s["force"]) * (0.55 if s["kind"] == "chord" else 1.0)
        d.line((x1 + 1, y1 + 1, x2 + 1, y2 + 1), fill=sombre + (95,), width=1)
        for k in range(3):  # ruptures spéculaires le long du trait
            t0, t1 = k / 3, (k + 1) / 3
            a = int(base * (0.45 + 0.75 * rng.random()))
            d.line((x1 + (x2 - x1) * t0, y1 + (y2 - y1) * t0,
                    x1 + (x2 - x1) * t1, y1 + (y2 - y1) * t1),
                   fill=clair + (max(20, min(235, a)),), width=1)
    for it in impacts:
        if it["birth"] > max(wear, 0.02):
            continue
        age = min(1.0, (wear - it["birth"]) * 1.5)
        cx, cy = px(it["x"]), py(it["y"])
        r = 2.5 + 2.5 * age
        pts = []
        for j in range(8):  # zone écrasée, blanchâtre et opaque
            a = j / 8 * 2 * math.pi
            rr = r * (0.7 + rng.random() * 0.6)
            pts.append((cx + math.cos(a) * rr, cy + math.sin(a) * rr))
        d.polygon(pts, fill=(202, 212, 208, 120))
        d.line(pts + [pts[0]], fill=(238, 246, 242, 170), width=1)
        d.ellipse((cx - 1, cy - 1, cx + 1, cy + 1), fill=(244, 250, 246, 220))
    return calque


# ---- C. « Plexiglas craquelé » (crazing du vieux polycarbonate) -----------------
def traits_crazing(segments, impacts, wear):
    calque = traits_lumiere(segments, impacts, wear)
    calque.putalpha(calque.getchannel("A").point(lambda v: int(v * 0.75)))
    d = ImageDraw.Draw(calque)
    rng = random.Random(59)
    for it in impacts:
        if it["birth"] > max(wear, 0.02):
            continue
        age = min(1.0, (wear - it["birth"]) * 1.4)
        cx, cy = px(it["x"]), py(it["y"])
        R = (0.09 + 0.16 * age) * H / 2  # rayon en pixels
        for _ in range(int(70 + 90 * age)):  # micro-fissures fines
            a = rng.random() * 2 * math.pi
            r = R * math.sqrt(rng.random())
            if rng.random() > (1 - r / R) * 0.9 + 0.1:
                continue
            x, y = cx + math.cos(a) * r, cy + math.sin(a) * r
            if ((x / W * 2 - 1) ** 4 + abs(y / H * 2 - 1) ** 4) ** 0.25 < CLEAR:
                continue
            ang = rng.random() * 2 * math.pi
            pts = [(x, y)]
            for _step in range(rng.randint(2, 4)):
                ang += (rng.random() - 0.5) * 1.1
                x += math.cos(ang) * rng.uniform(1.5, 3.5)
                y += math.sin(ang) * rng.uniform(1.5, 3.5)
                pts.append((x, y))
            d.line(pts, fill=(208, 222, 226, rng.randint(28, 75)), width=1)
    return calque


def police(taille, gras=False):
    nom = "DejaVuSans-Bold.ttf" if gras else "DejaVuSans.ttf"
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/" + nom, taille)


GRIS = (154, 150, 140)
CLAIR = (236, 236, 228)


def main():
    with tempfile.TemporaryDirectory() as tmp:
        vig, red, cracks, segments, impacts, holes = dump(tmp)
    scene = decor()
    capture = charge(CAPTURE_AVEC)

    rendus = {
        "refraction": dict(
            traits={w: traits_refraction(segments, impacts, w) for w in WEARS},
            force=4.2, portee=4.5),
        "lumiere": dict(
            traits={w: traits_lumiere(segments, impacts, w) for w in WEARS},
            force=1.3, portee=3.5),
        "crazing": dict(
            traits={w: traits_crazing(segments, impacts, w) for w in WEARS},
            force=1.1, portee=3.5),
    }
    panels = {}
    for cle, cfg in rendus.items():
        panels[cle] = {}
        for w in WEARS:
            panels[cle][w] = panneau(
                scene, vig, red, cfg["traits"][w], holes[w],
                refract=lambda s, f=cfg["force"], p=cfg["portee"]: refraction(s, segments, impacts, w, force=f, portee=p))
    refs = {
        WEARS[0]: panneau(scene, vig, red, cracks[WEARS[0]], holes[WEARS[0]]),
        WEARS[1]: panneau(scene, vig, red, cracks[WEARS[1]], holes[WEARS[1]]),
    }

    NOMS = {
        "refraction": ("1. Réfraction", "le verre se lit dans le décor décalé de part et d'autre"),
        "lumiere": ("2. Lumière rasante", "arête claire, ombre portée, ruptures spéculaires,"),
        "crazing": ("3. Plexiglas craquelé", "micro-fissures du vieux polycarbonate autour des impacts,"),
    }
    DETAILS = {
        "refraction": "des traits à peine visibles ; l'impact fait effet loupe",
        "lumiere": "zone d'impact écrasée blanchâtre ; lumière venue de haut-gauche",
        "crazing": "le réseau principal s'estompe sous le craquelé ; verre vieilli",
    }

    col, marge = W, 16
    planche = Image.new("RGBA", (3 * col + 4 * marge, 1900), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    d.text((marge, 14), "La visière qui se fracture — rendus réalistes", font=police(22, True), fill=CLAIR)
    d.text((marge, 46), "même réseau (seed 3) ; réfraction du décor, impact écrasé, lumière directionnelle — usure 35 % puis 80 %",
           font=police(14), fill=GRIS)

    d.text((marge, 78), "ACTUEL — capture réelle puis dumps de view.crackBytes", font=police(16, True), fill=CLAIR)
    planche.alpha_composite(capture, (marge, 104))
    d.text((marge, 468), "capture réelle du jeu (session)", font=police(13), fill=GRIS)
    for j, w in enumerate(WEARS):
        x = marge + (j + 1) * (col + marge)
        planche.alpha_composite(refs[w], (x, 104))
        d.text((x, 468), "dump actuel, usure 35 %" if w < 0.5 else "dump actuel, usure 80 % (brèches)",
               font=police(13), fill=GRIS)

    y0 = 510
    for i, (cle, (titre, detail)) in enumerate(NOMS.items()):
        x = marge + i * (col + marge)
        d.text((x, y0), titre, font=police(19, True), fill=CLAIR)
        d.text((x, y0 + 28), detail, font=police(13), fill=GRIS)
        d.text((x, y0 + 46), DETAILS[cle], font=police(13), fill=GRIS)
        planche.alpha_composite(panels[cle][WEARS[0]], (x, y0 + 72))
        d.text((x, y0 + 436), "usure 35 % — fissuré", font=police(13), fill=GRIS)
        planche.alpha_composite(panels[cle][WEARS[1]], (x, y0 + 458))
        d.text((x, y0 + 822), "usure 80 % — crevé (brèches)", font=police(13), fill=GRIS)
        it = next(i2 for i2 in impacts if i2["hole_at"] < 0 or i2["hole_at"] > WEARS[1])
        cx, cy = int(px(it["x"])), int(py(it["y"]))
        bw, bh = 214, 120
        bx = min(max(0, cx - bw // 2), W - bw)
        by = min(max(0, cy - bh // 2), H - bh)
        zoom = panels[cle][WEARS[1]].crop((bx, by, bx + bw, by + bh)).resize((bw * 3, bh * 3), Image.NEAREST)
        planche.alpha_composite(zoom, (x, y0 + 844))
        d.text((x, y0 + 1208), "détail ×3 autour d'un impact sans brèche (usure 80 %)",
               font=police(13), fill=GRIS)

    d.text((marge, 1852), "Piste : réfraction = view.glassBytes (déjà en jeu, config.gasmask.glass) ; traits = view.crackBytes. Planche : tools/apercu_masque_realisme.py",
           font=police(13), fill=GRIS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)


main()
