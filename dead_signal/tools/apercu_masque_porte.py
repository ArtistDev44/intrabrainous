#!/usr/bin/env python3
"""Planche « niveau 3 porté » : diagnostics/masque/porte_niveau3.png.

Compose le rendu À PARTIR DES VRAIS OCTETS de scripts/gasmask_view.lua (dumpés par
LuaJIT) : crackBytes (fêlures 640x360), glassBytes (réfraction 480x270, émulée comme
le fait SHADER_GLSL : déplacement piece.rg * 2 * u_amp, gros pixels dans les éclats,
teinte froide u_grade qui croît avec l'usure, noir relevé u_lift), vignette et sang.
But : vérifier que le port Lua du niveau 3 approved (regles.png) rend pareil.

Usage : apercu_masque_porte.py [chemin/vers/luajit] [seed]
"""
import pathlib
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

MOD = pathlib.Path(__file__).resolve().parents[1]
RACINE = MOD.parent
OUT = RACINE / "diagnostics" / "masque" / "porte_niveau3.png"
PHOTO = RACINE / "diagnostics" / "masque" / "reference_verre.png"
CAPTURE_SANS = RACINE / "diagnostics" / "visuels" / "01_avant_sansmasque.png"
W, H = 640, 360
WEARS = (0.4, 0.9)
CROP = (500, 120, 1920, 930)
SEED = int(sys.argv[2]) if len(sys.argv) > 2 else 5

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
for _, w in ipairs({ 0.4, 0.9 }) do
    local f = assert(io.open(out .. '/crack_' .. w .. '.rgba', 'wb'))
    f:write(view.crackBytes(seed, w))
    f:close()
    local g = assert(io.open(out .. '/glass_' .. w .. '.rgba', 'wb'))
    g:write(view.glassBytes(seed, w))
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
"""


def dump(tmp):
    script = pathlib.Path(tmp) / "dump.lua"
    script.write_text(DUMP)
    subprocess.run([LUAJIT, str(script), tmp, str(SEED)], cwd=MOD, check=True, capture_output=True, text=True)
    out = {"vig": (pathlib.Path(tmp) / "vignette.raw").read_bytes(),
           "red": Image.frombytes("RGBA", (480, 270), (pathlib.Path(tmp) / "red.rgba").read_bytes())}
    for w in WEARS:
        out["crack_%s" % w] = Image.frombytes("RGBA", (W, H), (pathlib.Path(tmp) / ("crack_%s.rgba" % w)).read_bytes())
        out["glass_%s" % w] = Image.frombytes("RGBA", (480, 270), (pathlib.Path(tmp) / ("glass_%s.rgba" % w)).read_bytes())
    return out


def charge(path):
    img = Image.open(path).convert("RGBA")
    if img.size != (1920, 1080):
        img = img.resize((1920, 1080), Image.LANCZOS)
    return img.crop(CROP).resize((W, H), Image.LANCZOS)


def composer(scene, data, wear, strength=0.8):
    """Émule SHADER_GLSL puis pose vignette, sang et fêlures (drawScreen)."""
    arr = np.asarray(scene.convert("RGB")).astype(np.float32) / 255.0
    g = np.asarray(data["glass_%s" % wear]).astype(np.float32)  # 270 x 480 x 4
    # la carte verre est échantillonnée aux uv de l'écran (filtre nearest, comme en jeu)
    gy = np.clip(((np.arange(H) + 0.5) / H * 270).astype(int), 0, 269)
    gx = np.clip(((np.arange(W) + 0.5) / W * 480).astype(int), 0, 479)
    carte = g[gy][:, gx]  # H x W x 4
    trou = carte[..., 3] < 128  # a < 0.5 : le verre manque, l'image passe telle quelle
    piece_r = carte[..., 0] / 255.0 - 128 / 255.0
    piece_g = carte[..., 1] / 255.0 - 128 / 255.0
    piece_b = carte[..., 2] / 255.0 - 128 / 255.0
    # p += piece.rg * 2 * u_amp ; u_amp = 18*force/1080p -> 6*force px dans l'espace 640
    dx = np.where(trou, 0, piece_r * 12 * strength)
    dy = np.where(trou, 0, piece_g * 12 * strength)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    px, py = xx + 0.5 + dx, yy + 0.5 + dy
    # dans un éclat, l'image est en gros pixels : p = (floor(p/cell)+0.5)*cell
    shard = np.sqrt(piece_r ** 2 + piece_g ** 2)
    cell = max(18 * strength / 1920 * 0.26 * W, 0.0005 * W)
    gros = (~trou) & (shard > 0.04)
    px = np.where(gros, (np.floor(px / cell) + 0.5) * cell, px)
    py = np.where(gros, (np.floor(py / cell) + 0.5) * cell, py)
    # échantillonnage bilinéaire de la scène
    x0 = np.clip(np.floor(px - 0.5).astype(int), 0, W - 1)
    y0 = np.clip(np.floor(py - 0.5).astype(int), 0, H - 1)
    x1, y1 = np.clip(x0 + 1, 0, W - 1), np.clip(y0 + 1, 0, H - 1)
    fx = np.clip(px - 0.5 - x0, 0, 1)[..., None]
    fy = np.clip(py - 0.5 - y0, 0, 1)[..., None]
    c = (arr[y0, x0] * (1 - fx) + arr[y0, x1] * fx) * (1 - fy) + (arr[y1, x0] * (1 - fx) + arr[y1, x1] * fx) * fy
    # l'éclat accroche la lumière : c * (1 + piece.b * 0.35)
    c = c * (1 + np.where(trou, 0, piece_b * 0.35))[..., None]
    # air vicié : teinte froide qui croît avec l'usure (u_grade), noir relevé (u_lift)
    grade = 0.18 * (1 + 1.2 * wear)
    lum = (c * np.array([0.299, 0.587, 0.114])).sum(-1, keepdims=True)
    c = c * (1 - grade) + lum * np.array([0.92, 1.0, 1.07]) * grade
    c = np.clip(c, 0, 1) ** (1.0 / 1.16)
    img = Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8), "RGB").convert("RGBA")
    # les bords sombres du verre, percés dans les brèches (holedVignette en jeu)
    voile = Image.new("RGBA", (W, H), (3, 5, 4, 0))
    vig = np.frombuffer(data["vig"], dtype=np.uint8).reshape(H, W).astype(np.float32)
    vig[trou] = 0
    voile.putalpha(Image.fromarray(vig.astype(np.uint8), "L"))
    img.alpha_composite(voile)
    # le sang (drawRed), atténué comme dans les maquettes
    sang = data["red"].resize((W, H), Image.BILINEAR)
    sang.putalpha(sang.getchannel("A").point(lambda v: int(v * 0.5)))
    img.alpha_composite(sang)
    # les fêlures (drawCracks, crackAlpha ~ 0,85)
    traits = data["crack_%s" % wear].copy()
    traits.putalpha(traits.getchannel("A").point(lambda v: int(v * 0.85)))
    img.alpha_composite(traits)
    return img


def stats(img):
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
        data = dump(tmp)
    scene = charge(CAPTURE_SANS)
    photo = Image.open(PHOTO).convert("RGBA")
    s_photo = stats(photo.resize((640, int(photo.height * 640 / photo.width)), Image.LANCZOS))
    panels = {w: composer(scene, data, w) for w in WEARS}

    col, marge = W, 16
    planche = Image.new("RGBA", (3 * col + 4 * marge, 1500), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    d.text((marge, 14), "Niveau 3 PORTÉ dans le mod — octets réels de gasmask_view.lua (seed %d)" % SEED,
           font=police(22, True), fill=CLAIR)
    d.text((marge, 46), "crackBytes + glassBytes dumpés par LuaJIT, réfraction émulée comme SHADER_GLSL ; à comparer au niveau 3 approuvé (regles.png)",
           font=police(14), fill=GRIS)

    ph = photo.resize((col, int(photo.height * col / photo.width)), Image.LANCZOS)
    planche.alpha_composite(ph, (marge, 78))
    d.text((marge, 78 + ph.height + 6), "RÉFÉRENCE (photo)", font=police(15, True), fill=CLAIR)
    x = marge + col + marge
    d.text((x, 78), "Cible (mesures sur la photo) :", font=police(15, True), fill=CLAIR)
    for k, ligne in enumerate((
            "traits clairs %.2f %% — traits sombres %.2f %%" % (s_photo["couv_c"], s_photo["couv_s"]),
            "luminance des traits clairs : p50 %.0f, p95 %.0f" % (s_photo["p50"], s_photo["p95"]),
            "densité au centre %.2f %%" % s_photo["centre"],
            "",
            "rappel du niveau 3 : écailles + centre fragilisé, rainure + lèvre",
            "(inversion naturelle selon le fond), effilement, éclats, double lèvre,",
            "réfraction asymétrique, hackle, zone écrasée, teinte qui croît avec l'usure")):
        d.text((x, 104 + k * 22), ligne, font=police(14), fill=GRIS if ligne else CLAIR)

    y0 = 78 + ph.height + 40
    resultats = {}
    for i, w in enumerate(WEARS):
        x = marge + i * (col + marge)
        d.text((x, y0), "usure %d %%" % (w * 100), font=police(19, True), fill=CLAIR)
        planche.alpha_composite(panels[w], (x, y0 + 30))
        cx, cy = W // 2, H // 2
        bw, bh = 214, 120
        zoom = panels[w].crop((cx - bw // 2, cy - bh // 2, cx + bw // 2, cy + bh // 2)).resize((bw * 3, bh * 3), Image.NEAREST)
        planche.alpha_composite(zoom, (x, y0 + 30 + H + 10))
        d.text((x, y0 + 30 + H + 10 + bh * 3 + 6), "détail ×3 autour du centre", font=police(13), fill=GRIS)
        resultats[w] = stats(panels[w].convert("RGB"))

    x = marge + 2 * (col + marge)
    d.text((x, y0), "VÉRIFICATION (usure 90 %) :", font=police(15, True), fill=CLAIR)
    lignes = [("photo (cible)", s_photo), ("porté 40 %", resultats[WEARS[0]]), ("porté 90 %", resultats[WEARS[1]])]
    for k, (nom, s) in enumerate(lignes):
        y = y0 + 30 + k * 52
        d.text((x, y), nom, font=police(14, True), fill=CLAIR)
        d.text((x, y + 20), "clairs %.2f %%   sombres %.2f %%" % (s["couv_c"], s["couv_s"]), font=police(13), fill=GRIS)
        d.text((x, y + 36), "p50 %.0f   p95 %.0f   centre %.2f %%" % (s["p50"], s["p95"], s["centre"]), font=police(13), fill=GRIS)
    d.text((marge, 1450), "Planche : tools/apercu_masque_porte.py — le rendu en jeu y ajoute le tint des lunettes et le noir de la vision.",
           font=police(13), fill=GRIS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)
    for nom, s in lignes:
        print("%-14s clair %.2f%%  sombre %.2f%%  p50 %.0f  p95 %.0f  centre %.2f%%"
              % (nom, s["couv_c"], s["couv_s"], s["p50"], s["p95"], s["centre"]))


main()
