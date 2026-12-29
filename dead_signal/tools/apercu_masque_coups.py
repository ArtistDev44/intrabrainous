#!/usr/bin/env python3
"""Planche « une fêlure qui s'aggrave à chaque coup » : diagnostics/masque/coups.png.

Montre, par captures successives, l'aggravation d'UNE MÊME fêlure quand le masque
prend des coups de plus : zoom ×5 FIXE sur une fêlure témoin (née le plus tôt possible
à mi-rayon, hors brèches), revue depuis sa naissance puis après chaque coup suivant.
Images composées depuis les VRAIS
octets de scripts/gasmask_view.lua (crackBytes, glassBytes dumpés par LuaJIT,
réfraction émulée comme SHADER_GLSL) — donc exactement ce que le jeu dessine.

Sous chaque capture : les mesures du profil perpendiculaire à la fêlure (alpha max,
cases peintes) et de la bande de réfraction — elles croissent avec les coups.

Usage : apercu_masque_coups.py [chemin/vers/luajit] [seed]
"""
import pathlib
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

MOD = pathlib.Path(__file__).resolve().parents[1]
RACINE = MOD.parent
OUT = RACINE / "diagnostics" / "masque" / "coups.png"
CAPTURE_SANS = RACINE / "diagnostics" / "visuels" / "01_avant_sansmasque.png"
W, H = 640, 360
CROP = (500, 120, 1920, 930)
SEED = int(sys.argv[2]) if len(sys.argv) > 2 else 5
ZOOM = 6
CROP_W, CROP_H = 96, 54  # cadres fixes, centrés sur la fêlure témoin

LUAJIT = None
for cand in ([sys.argv[1]] if len(sys.argv) > 1 else []) + [
        str(RACINE / "_reference" / "luajit-src" / "src" / "luajit"), "luajit"]:
    if cand and (pathlib.Path(cand).exists() or cand == "luajit"):
        LUAJIT = cand
        break

DUMP = r"""
package.path = 'files/?.lua;' .. package.path
package.loaded['scripts/log'] = { write = function() end }
local view = require('scripts/gasmask_view')
local out, seed = arg[1], tonumber(arg[2])
-- la fêlure témoin : née le plus tôt possible à mi-rayon (0,35..0,65), dont TOUT le
-- cadre dezoom reste hors des brèches (échantillonné) — loin du choc central et de son hackle
local gone = view.holeMask(seed, 1)
local segs = view.cracks(seed, 1)
local function cadrePropre(mx, my)
    for du = -0.15, 0.15, 0.075 do
        for dv = -0.15, 0.15, 0.075 do
            local gx = math.floor((mx + du + 1) * view.W / 2)
            local gy = math.floor((my + dv + 1) * view.H / 2)
            if gx < 0 or gy < 0 or gx >= view.W or gy >= view.H or gone[gy * view.W + gx] then
                return false
            end
        end
    end
    return true
end
local best, bestBirth = nil, math.huge
for _, s in ipairs(segs) do
    local mx, my = (s[1] + s[3]) / 2, (s[2] + s[4]) / 2
    local d = math.sqrt(mx * mx + my * my)
    -- née tôt, à mi-rayon, cadre propre, et bien visible (pas en bout d'arête effilé, force correcte)
    if d >= 0.35 and d <= 0.65 and s.t < 0.9 and s.force >= 0.5 and s.birth < bestBirth and cadrePropre(mx, my) then
        bestBirth, best = s.birth, s
    end
end
assert(best, 'pas de fêlure témoin')
-- les coups : sa naissance, puis un coup de plus tous les 13 % d'usure, jusqu'à 100 %
local wears = {}
local w = bestBirth + 0.02
while w < 0.97 do
    wears[#wears + 1] = w
    w = w + 0.13
end
wears[#wears + 1] = 1.0
localwf = assert(io.open(out .. '/wears.txt', 'w'))
for _, x in ipairs(wears) do localwf:write(string.format('%.4f\n', x)) end
localwf:close()
for _, x in ipairs(wears) do
    local name = string.format('%.2f', x)
    local f = assert(io.open(out .. '/crack_' .. name .. '.rgba', 'wb'))
    f:write(view.crackBytes(seed, x))
    f:close()
    local g = assert(io.open(out .. '/glass_' .. name .. '.rgba', 'wb'))
    g:write(view.glassBytes(seed, x))
    g:close()
end
local f = assert(io.open(out .. '/vignette.raw', 'wb'))
for y = 0, 359 do
    local v = (y + 0.5) / 360 * 2 - 1
    for x = 0, 639 do
        local u = (x + 0.5) / 640 * 2 - 1
        f:write(string.char(math.floor(view.vignetteAlpha(u, v) + 0.5)))
    end
end
f:close()
local g = assert(io.open(out .. '/red.rgba', 'wb'))
g:write(view.redBytes(0.4))
g:close()
local c = assert(io.open(out .. '/cible.txt', 'w'))
c:write(string.format('%.6f %.6f %.6f %.6f %.6f\n', best[1], best[2], best[3], best[4], best.birth))
c:close()
"""


def dump(tmp):
    script = pathlib.Path(tmp) / "dump.lua"
    script.write_text(DUMP)
    subprocess.run([LUAJIT, str(script), tmp, str(SEED)], cwd=MOD, check=True, capture_output=True, text=True)
    out = {"vig": (pathlib.Path(tmp) / "vignette.raw").read_bytes(),
           "red": Image.frombytes("RGBA", (480, 270), (pathlib.Path(tmp) / "red.rgba").read_bytes()),
           "wears": [float(v) for v in (pathlib.Path(tmp) / "wears.txt").read_text().split()]}
    for w in out["wears"]:
        name = "%.2f" % w
        out["crack_%s" % name] = Image.frombytes("RGBA", (W, H), (pathlib.Path(tmp) / ("crack_%s.rgba" % name)).read_bytes())
        out["glass_%s" % name] = Image.frombytes("RGBA", (480, 270), (pathlib.Path(tmp) / ("glass_%s.rgba" % name)).read_bytes())
    out["cible"] = [float(v) for v in (pathlib.Path(tmp) / "cible.txt").read_text().split()]
    return out


def charge(path):
    img = Image.open(path).convert("RGBA")
    if img.size != (1920, 1080):
        img = img.resize((1920, 1080), Image.LANCZOS)
    return img.crop(CROP).resize((W, H), Image.LANCZOS)


def composer(scene, data, wear, strength=0.8):
    """Miroir de composer() de apercu_masque_porte.py : SHADER_GLSL puis vignette,
    sang et fêlures (drawScreen)."""
    arr = np.asarray(scene.convert("RGB")).astype(np.float32) / 255.0
    g = np.asarray(data["glass_%.2f" % wear]).astype(np.float32)
    gy = np.clip(((np.arange(H) + 0.5) / H * 270).astype(int), 0, 269)
    gx = np.clip(((np.arange(W) + 0.5) / W * 480).astype(int), 0, 479)
    carte = g[gy][:, gx]
    trou = carte[..., 3] < 128
    piece_r = carte[..., 0] / 255.0 - 128 / 255.0
    piece_g = carte[..., 1] / 255.0 - 128 / 255.0
    piece_b = carte[..., 2] / 255.0 - 128 / 255.0
    dx = np.where(trou, 0, piece_r * 12 * strength)
    dy = np.where(trou, 0, piece_g * 12 * strength)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    px, py = xx + 0.5 + dx, yy + 0.5 + dy
    shard = np.sqrt(piece_r ** 2 + piece_g ** 2)
    cell = max(18 * strength / 1920 * 0.26 * W, 0.0005 * W)
    gros = (~trou) & (shard > 0.04)
    px = np.where(gros, (np.floor(px / cell) + 0.5) * cell, px)
    py = np.where(gros, (np.floor(py / cell) + 0.5) * cell, py)
    x0 = np.clip(np.floor(px - 0.5).astype(int), 0, W - 1)
    y0 = np.clip(np.floor(py - 0.5).astype(int), 0, H - 1)
    x1, y1 = np.clip(x0 + 1, 0, W - 1), np.clip(y0 + 1, 0, H - 1)
    fx = np.clip(px - 0.5 - x0, 0, 1)[..., None]
    fy = np.clip(py - 0.5 - y0, 0, 1)[..., None]
    c = (arr[y0, x0] * (1 - fx) + arr[y0, x1] * fx) * (1 - fy) + (arr[y1, x0] * (1 - fx) + arr[y1, x1] * fx) * fy
    c = c * (1 + np.where(trou, 0, piece_b * 0.35))[..., None]
    grade = 0.18 * (1 + 1.2 * wear)
    lum = (c * np.array([0.299, 0.587, 0.114])).sum(-1, keepdims=True)
    c = c * (1 - grade) + lum * np.array([0.92, 1.0, 1.07]) * grade
    c = np.clip(c, 0, 1) ** (1.0 / 1.16)
    img = Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8), "RGB").convert("RGBA")
    voile = Image.new("RGBA", (W, H), (3, 5, 4, 0))
    vig = np.frombuffer(data["vig"], dtype=np.uint8).reshape(H, W).astype(np.float32)
    vig[trou] = 0
    voile.putalpha(Image.fromarray(vig.astype(np.uint8), "L"))
    img.alpha_composite(voile)
    sang = data["red"].resize((W, H), Image.BILINEAR)
    sang.putalpha(sang.getchannel("A").point(lambda v: int(v * 0.5)))
    img.alpha_composite(sang)
    traits = data["crack_%.2f" % wear].copy()
    traits.putalpha(traits.getchannel("A").point(lambda v: int(v * 0.85)))
    img.alpha_composite(traits)
    return img


def mesures(data, wear, cible):
    """Profil perpendiculaire à la fêlure témoin, en son milieu (mêmes mesures que
    le test Lua « un coup de plus aggrave les fêlures déjà présentes »)."""
    x1, y1, x2, y2, birth = cible
    mx, my = (x1 + x2) / 2, (y1 + y2) / 2
    vx, vy = x2 - x1, y2 - y1
    ln = max((vx * vx + vy * vy) ** 0.5, 1e-6)
    nx, ny = -vy / ln, vx / ln
    # trait (crackBytes, 640x360) : alpha max et cases peintes sur ±4
    crack = np.asarray(data["crack_%.2f" % wear])
    px, py = (mx + 1) * W / 2, (my + 1) * H / 2
    alphas, peint = [], 0
    for o in range(-4, 5):
        x = int(np.floor(px + nx * o + 0.5))
        y = int(np.floor(py + ny * o + 0.5))
        if 0 <= x < W and 0 <= y < H:
            a = int(crack[y, x, 3])
            alphas.append(a)
            if a > 0:
                peint += 1
    # réfraction (glassBytes, 480x270) : cases déplacées sur ±6
    glass = np.asarray(data["glass_%.2f" % wear])
    pxg, pyg = (mx + 1) * 480 / 2, (my + 1) * 270 / 2
    bande = 0
    for o in range(-6, 7):
        x = int(np.floor(pxg + nx * o + 0.5))
        y = int(np.floor(pyg + ny * o + 0.5))
        if 0 <= x < 480 and 0 <= y < 270:
            if glass[y, x, 0] != 128 or glass[y, x, 1] != 128:
                bande += 1
    return max(alphas), peint, bande


def police(taille, gras=False):
    nom = "DejaVuSans-Bold.ttf" if gras else "DejaVuSans.ttf"
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/" + nom, taille)


GRIS = (154, 150, 140)
CLAIR = (236, 236, 228)


def main():
    with tempfile.TemporaryDirectory() as tmp:
        data = dump(tmp)
    wears = data["wears"]
    scene = charge(CAPTURE_SANS)
    cible = data["cible"]
    mx, my = (cible[0] + cible[2]) / 2, (cible[1] + cible[3]) / 2
    vx, vy = cible[2] - cible[0], cible[3] - cible[1]
    ln = max((vx * vx + vy * vy) ** 0.5, 1e-6)
    nx, ny = -vy / ln, vx / ln
    cx, cy = (mx + 1) * W / 2, (my + 1) * H / 2

    zw, zh = CROP_W * ZOOM, CROP_H * ZOOM
    cell_w, cell_h = zw + 16, zh + 74
    cols = 4
    rows = (len(wears) + cols - 1) // cols
    marge = 16
    haut = 96
    table_h = 30 + 22 * (len(wears) + 1)
    planche = Image.new("RGBA", (cols * cell_w + marge, haut + rows * cell_h + table_h + 60), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    d.text((marge, 14), "Une même fêlure, coup après coup — elle s'élargit et s'approfondit (seed %d)" % SEED,
           font=police(22, True), fill=CLAIR)
    d.text((marge, 46), "témoin né à %d %% d'usure, à mi-rayon ; zoom ×%d FIXE revu après chaque coup suivant. Octets réels crackBytes/glassBytes" % (round(cible[4] * 100), ZOOM),
           font=police(14), fill=GRIS)
    d.text((marge, 66), "dumpés par LuaJIT, réfraction émulée comme SHADER_GLSL. Le cercle cyan marque la fêlure témoin, la ligne = l'axe du profil mesuré.",
           font=police(14), fill=GRIS)

    resultats = []
    for i, w in enumerate(wears):
        col, row = i % cols, i // cols
        x0 = marge + col * cell_w
        y0 = haut + row * cell_h
        img = composer(scene, data, w)
        bx = int(min(max(0, cx - CROP_W / 2), W - CROP_W))
        by = int(min(max(0, cy - CROP_H / 2), H - CROP_H))
        zoom = img.crop((bx, by, bx + CROP_W, by + CROP_H)).resize((zw, zh), Image.NEAREST)
        # le témoin : un cercle cyan autour de son milieu + l'axe de mesure perpendiculaire
        zd = ImageDraw.Draw(zoom)
        ax, ay = (cx - bx) * ZOOM, (cy - by) * ZOOM
        zd.ellipse((ax - 11, ay - 11, ax + 11, ay + 11), outline=(96, 205, 225, 220), width=2)
        zd.line((ax - nx * 4.5 * ZOOM, ay - ny * 4.5 * ZOOM, ax + nx * 4.5 * ZOOM, ay + ny * 4.5 * ZOOM),
                fill=(96, 205, 225, 190), width=2)
        d.text((x0, y0), "coup %d — usure %d %%" % (i + 1, round(w * 100)), font=police(16, True), fill=CLAIR)
        planche.alpha_composite(zoom, (x0, y0 + 24))
        a_max, peint, bande = mesures(data, w, cible)
        resultats.append((i + 1, w, a_max, peint, bande))
        d.text((x0, y0 + 24 + zh + 6), "alpha max %d · trait %d/9 cases · réfraction %d/13 cases" % (a_max, peint, bande),
               font=police(13), fill=GRIS)

    yt = haut + rows * cell_h + 10
    d.text((marge, yt), "MESURES (profil perpendiculaire à la fêlure témoin, en son milieu) :",
           font=police(15, True), fill=CLAIR)
    entetes = ("coup", "usure", "alpha max", "trait peint", "bande réfraction")
    for j, h in enumerate(entetes):
        d.text((marge + j * 150, yt + 26), h, font=police(13, True), fill=CLAIR)
    for k, (coup, w, a_max, peint, bande) in enumerate(resultats):
        y = yt + 48 + k * 20
        vals = (str(coup), "%d %%" % round(w * 100), str(a_max), "%d/9" % peint, "%d/13" % bande)
        for j, v in enumerate(vals):
            d.text((marge + j * 150, y), v, font=police(13), fill=GRIS)
    d.text((marge, planche.height - 26), "Planche : tools/apercu_masque_coups.py — témoin : fêlure née le plus tôt à mi-rayon (0,35..0,65), hors brèches ; coups échelonnés depuis sa naissance.",
           font=police(13), fill=GRIS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)
    print("fêlure témoin : birth %.3f, milieu (%.3f, %.3f)" % (cible[4], mx, my))
    for coup, w, a_max, peint, bande in resultats:
        print("coup %d  usure %3d %%  alpha max %3d  trait %d/9  réfraction %2d/13" % (coup, round(w * 100), a_max, peint, bande))


main()
