#!/usr/bin/env python3
"""Planche « la visière qui se fracture » : diagnostics/masque/propositions.png.

Les couches de référence (vignettage, sang, fêlures actuelles) et le réseau de
fêlures sortent de files/scripts/gasmask_view.lua lui-même (LuaJIT), comme
apercu_viseur.py le fait pour target_marker.lua. Les trois propositions ne
changent que le RENDU des mêmes segments (même seed, mêmes birth/force) : c'est
ce que remplacerait view.crackBytes, rien d'autre.

Usage : apercu_masque.py [chemin/vers/luajit]
"""
import math
import pathlib
import random
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFilter, ImageFont

MOD = pathlib.Path(__file__).resolve().parents[1]
OUT = MOD.parent / "diagnostics" / "masque" / "propositions.png"
W, H = 640, 360          # grain des fêlures (view.CRACK_W/H) ; la vue fait 480x270
CLEAR = 0.58             # view.CLEAR : rien n'entre dans le centre
SEED = 3
WEARS = (0.35, 0.80)     # fissuré, puis crevé (première brèche à 0.48)

LUAJIT = None
for cand in ([sys.argv[1]] if len(sys.argv) > 1 else []) + [
        str(MOD.parent / "_reference" / "luajit-src" / "src" / "luajit"), "luajit"]:
    if cand and pathlib.Path(cand).exists() or cand == "luajit":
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
-- vignettage réel, évalué sur la grille 640x360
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
-- le réseau complet (toutes les naissances) + les brèches à chaque usure
local segments, shards, impacts = view.cracks(seed, 99)
local f = assert(io.open(out .. '/network.txt', 'w'))
for _, s in ipairs(segments) do
    f:write(('S %s %.5f %.5f %.5f %.5f %.4f %.3f\n'):format(s.kind, s[1], s[2], s[3], s[4], s.birth, s.force))
end
for _, t in ipairs(shards) do
    f:write(('C %.5f %.5f %.5f %.5f %.5f %.5f %.4f\n'):format(t[1], t[2], t[3], t[4], t[5], t[6], t.birth))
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
    segments, shards, impacts, holes = [], [], [], {w: [] for w in WEARS}
    for ligne in (pathlib.Path(tmp) / "network.txt").read_text().splitlines():
        parts = ligne.split()
        if parts[0] == "S":
            segments.append(dict(kind=parts[1], x1=float(parts[2]), y1=float(parts[3]),
                                 x2=float(parts[4]), y2=float(parts[5]),
                                 birth=float(parts[6]), force=float(parts[7])))
        elif parts[0] == "C":
            shards.append(dict(pts=[float(v) for v in parts[1:7]], birth=float(parts[7])))
        elif parts[0] == "I":
            impacts.append(dict(i=int(parts[1]), x=float(parts[2]), y=float(parts[3]),
                                birth=float(parts[4]), hole_at=float(parts[5]), hole_size=float(parts[6])))
        elif parts[0] == "P":
            wear = float(parts[1])
            pts = [tuple(float(v) for v in p.split(",")) for p in parts[3:]]
            holes[wear].append(pts)
    return vig, red, cracks, segments, shards, impacts, holes


def radius(u, v):
    return (abs(u) ** 4 + abs(v) ** 4) ** 0.25


def px(x):
    return (x + 1) * W / 2


def py(y):
    return (y + 1) * H / 2


def vivant(items, wear):
    return [s for s in items if s["birth"] <= max(wear, 0.02)]


# ---- le sol : un carrefour sombre vu de dessus, déterministe ------------------
def sol():
    rng = random.Random(11)
    img = Image.new("RGBA", (W, H), (30, 35, 41, 255))
    d = ImageDraw.Draw(img)
    for y in range(0, H, 4):
        for x in range(0, W, 4):
            v = rng.randint(-6, 6)
            d.rectangle((x, y, x + 3, y + 3), fill=(30 + v, 35 + v, 41 + v, 255))
    for bx, by, bw, bh in ((60, 40, 90, 60), (470, 60, 110, 70), (90, 250, 120, 70), (430, 260, 80, 60)):
        d.rectangle((bx, by, bx + bw, by + bh), fill=(84, 78, 64, 255), outline=(14, 14, 16, 255))
        d.line((bx, by, bx + bw, by + bh), fill=(62, 57, 46, 255))
    for cx, cy, r in ((180, 120, 26), (520, 200, 30), (300, 300, 22), (560, 320, 18), (40, 180, 20)):
        d.ellipse((cx - r, cy - r * 0.7, cx + r, cy + r * 0.7), fill=(30, 46, 36, 255))
    for _ in range(240):
        x, y = rng.randrange(W), rng.randrange(H)
        d.point((x, y), fill=(60, 66, 70, 255))
    return img


def panneau(vig, red, scene, couche_fissures, holes, wear, masquer_trous=False):
    """scène -> vignettage réel -> sang réel -> brèches -> couche de fêlures."""
    img = scene.copy()
    voile = Image.new("RGBA", (W, H), (5, 7, 9, 0))
    voile.putalpha(Image.frombytes("L", (W, H), vig))
    img.alpha_composite(voile)
    img.alpha_composite(red.resize((W, H), Image.BILINEAR))
    masque = None
    if holes:  # la brèche laisse voir le monde sans le verre (plus lumineux)
        masque = Image.new("L", (W, H), 0)
        md = ImageDraw.Draw(masque)
        for points in holes:
            md.polygon([(px(x), py(y)) for x, y in points], fill=255)
        clair = scene.point(lambda v: min(255, int(v * 1.18)))
        img.paste(clair, (0, 0), masque)
        d = ImageDraw.Draw(img)
        for points in holes:
            pts = [(px(x), py(y)) for x, y in points]
            d.line(pts + [pts[0]], fill=(8, 10, 12, 255), width=2)
            rng = random.Random(5)
            for _ in range(40):  # la tranche accroche la lumière par endroits
                k = rng.randrange(len(pts))
                x, y = pts[k]
                d.point((x + rng.randint(-1, 1), y + rng.randint(-1, 1)),
                        fill=(226, 240, 236, rng.randint(120, 230)))
    if masquer_trous and masque is not None:
        # comme view.crackBytes : dans la brèche, plus rien ne se dessine
        from PIL import ImageChops
        inverse = masque.point(lambda v: 255 - v)
        couche_fissures = couche_fissures.copy()
        couche_fissures.putalpha(ImageChops.multiply(couche_fissures.getchannel("A"), inverse))
    img.alpha_composite(couche_fissures)
    return img


# ---- proposition 1 : « Impact trempé » (éclat de pare-brise) -------------------
def rendu_impact(segments, impacts, wear):
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(calque)
    clair, sombre = (234, 242, 238), (8, 10, 12)
    actifs = [it for it in impacts if it["birth"] <= max(wear, 0.02)]

    def pres_impact(s, it, limite=0.13):
        for x, y in ((s["x1"], s["y1"]), (s["x2"], s["y2"])):
            if math.hypot((x - it["x"]) * 0.56, y - it["y"]) < limite:
                return True
        return False

    for s in vivant(segments, wear):
        x1, y1, x2, y2 = px(s["x1"]), py(s["y1"]), px(s["x2"]), py(s["y2"])
        if s["kind"] == "trunk":
            continue  # les grandes lignes d'un impact à l'autre disparaissent
        if s["kind"] in ("ray", "branch"):
            it = next((i for i in actifs if pres_impact(s, i)), None)
            if it is None:
                continue  # les branches lointaines s'effacent : l'impact domine
            age = min(1.0, (wear - it["birth"]) * 1.6)
            a = int((120 + 110 * s["force"]) * (0.55 + 0.45 * age))
            d.line((x1 + 1, y1 + 1, x2 + 1, y2 + 1), fill=sombre + (min(255, a + 40),), width=1)
            d.line((x1, y1, x2, y2), fill=clair + (a,), width=1)
            if s["kind"] == "ray":  # l'épice près du cœur est plus franche
                mx, my = (x1 + x2) / 2, (y1 + y2) / 2
                d.line((x1, y1, mx, my), fill=(246, 252, 248, min(255, a + 60)), width=1)
        # les cordes (toile) disparaissent : plus de toile d'araignée
    for it in actifs:
        age = min(1.0, (wear - it["birth"]) * 1.5)
        cx, cy = px(it["x"]), py(it["y"])
        rng = random.Random(it["i"] * 977 + 13)
        for k, rr in enumerate((0.045 + 0.075 * age, 0.10 + 0.13 * age)):  # anneaux polygonaux
            if rr > 0.34:
                continue
            pts = []
            for j in range(16):
                a = j / 16 * 2 * math.pi
                r = rr * (0.93 + rng.random() * 0.14) * (1 - 0.15 * k)
                pts.append((cx + math.cos(a) * r * H, cy + math.sin(a) * r * H))
            d.line(pts + [pts[0]], fill=sombre + (190,), width=2)
            d.line([(x - 1, y - 1) for x, y in pts] + [(pts[0][0] - 1, pts[0][1] - 1)],
                   fill=clair + (150 - 40 * k,), width=1)
        for j in range(7):  # les éclats rayonnants dans l'anneau interne
            a = rng.random() * 2 * math.pi
            r0 = (0.012 + rng.random() * 0.02) * H
            r1 = r0 + (0.02 + rng.random() * 0.035) * H * (0.5 + age)
            d.line((cx + math.cos(a) * r0, cy + math.sin(a) * r0,
                    cx + math.cos(a) * r1, cy + math.sin(a) * r1),
                   fill=clair + (170,), width=1)
        r = 2 + 2 * age  # cœur d'impact
        d.ellipse((cx - r - 1, cy - r - 1, cx + r + 1, cy + r + 1), fill=sombre + (220,))
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(246, 252, 248, 235))
    return calque


# ---- proposition 2 : « Fêlures lumineuses » (halo NVG) --------------------------
def rendu_lumineux(segments, impacts, wear):
    ombre = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    halo = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    coeur = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    do, dh, dc = ImageDraw.Draw(ombre), ImageDraw.Draw(halo), ImageDraw.Draw(coeur)
    for s in vivant(segments, wear):
        x1, y1, x2, y2 = px(s["x1"]), py(s["y1"]), px(s["x2"]), py(s["y2"])
        age = min(1.0, max(0.0, wear - s["birth"]) * 2)
        corde = 0.35 if s["kind"] == "chord" else (0.45 if s["kind"] == "trunk" else 1.0)
        a = (0.55 + 0.45 * age) * corde
        do.line((x1 + 1, y1 + 1, x2 + 1, y2 + 1), fill=(0, 26, 16, int(120 * a)), width=1)
        dh.line((x1, y1, x2, y2), fill=(96, 255, 196, int((30 + 34 * s["force"]) * a)), width=3)
        dc.line((x1, y1, x2, y2), fill=(216, 255, 238, int((110 + 120 * s["force"]) * a)), width=1)
    for it in impacts:
        if it["birth"] > max(wear, 0.02):
            continue
        cx, cy = px(it["x"]), py(it["y"])
        dh.ellipse((cx - 5, cy - 5, cx + 5, cy + 5), fill=(120, 255, 205, 90))
        dc.ellipse((cx - 2, cy - 2, cx + 2, cy + 2), fill=(226, 255, 240, 230))
    halo = halo.filter(ImageFilter.GaussianBlur(1.6))
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    calque.alpha_composite(ombre)
    calque.alpha_composite(halo)
    calque.alpha_composite(coeur)
    return calque


# ---- proposition 3 : « Verre givré » (crystallisation) --------------------------
BAYER = ((0, 8, 2, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))


def rendu_givre(segments, shards, impacts, holes, wear):
    calque = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    pix = calque.load()
    rng = random.Random(23)

    def trou(x, y):
        u, v = (x + 0.5) / W * 2 - 1, (y + 0.5) / H * 2 - 1
        for points in holes:
            inside = False
            j = len(points) - 1
            for i in range(len(points)):
                xi, yi = points[i]
                xj, yj = points[j]
                if (yi > v) != (yj > v) and u < (xj - xi) * (v - yi) / (yj - yi) + xi:
                    inside = not inside
                j = i
            if inside:
                return True
        return False

    for it in impacts:
        if it["birth"] > max(wear, 0.02):
            continue
        age = min(1.0, (wear - it["birth"]) * 1.4)
        R = 0.09 + 0.21 * age  # rayon en unités v
        cx, cy = px(it["x"]), py(it["y"])
        rp = R * H / 2
        for y in range(max(0, int(cy - rp)), min(H, int(cy + rp) + 1)):
            for x in range(max(0, int(cx - rp)), min(W, int(cx + rp) + 1)):
                u, v = (x + 0.5) / W * 2 - 1, (y + 0.5) / H * 2 - 1
                if radius(u, v) < CLEAR or trou(x, y):
                    continue
                d = math.hypot(x - cx, y - cy) / rp
                if d > 1:
                    continue
                densite = (1 - d) * 0.8 + 0.2
                if BAYER[y % 4][x % 4] / 16 >= densite:
                    continue
                a = int(70 + 150 * densite * (0.55 + 0.45 * rng.random()))
                if rng.random() < 0.07:
                    pix[x, y] = (240, 251, 253, min(255, a + 60))  # étincelle
                else:
                    pix[x, y] = (208, 230, 240, a)
    d = ImageDraw.Draw(calque)
    for t in vivant(shards, wear):  # les facettes givrent plus dense
        pts = [(px(t["pts"][0]), py(t["pts"][1])), (px(t["pts"][2]), py(t["pts"][3])),
               (px(t["pts"][4]), py(t["pts"][5]))]
        d.polygon(pts, fill=(210, 232, 240, 46))
        d.line(pts + [pts[0]], fill=(226, 242, 248, 110), width=1)
    for k, s in enumerate(vivant(segments, wear)):  # les fêlures : separations sombres
        x1, y1, x2, y2 = px(s["x1"]), py(s["y1"]), px(s["x2"]), py(s["y2"])
        d.line((x1, y1, x2, y2), fill=(8, 12, 16, 200), width=1)
        if k % 4 == 0:  # un éclat de lumière sur une arête sur quatre
            d.line((x1 - 1, y1, x2 - 1, y2), fill=(230, 244, 250, 180), width=1)
    return calque


def police(taille, gras=False):
    nom = "DejaVuSans-Bold.ttf" if gras else "DejaVuSans.ttf"
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/" + nom, taille)


GRIS = (154, 150, 140)
CLAIR = (236, 236, 228)


def legende(d, x, y, texte, taille=13, couleur=GRIS):
    d.text((x, y), texte, font=police(taille), fill=couleur)


def main():
    with tempfile.TemporaryDirectory() as tmp:
        vig, red, cracks, segments, shards, impacts, holes = dump(tmp)
    scene = sol()
    rendus = {
        "impact": {w: rendu_impact(segments, impacts, w) for w in WEARS},
        "lumineux": {w: rendu_lumineux(segments, impacts, w) for w in WEARS},
        "givre": {w: rendu_givre(segments, shards, impacts, holes[w], w) for w in WEARS},
    }
    panels = {w: panneau(vig, red, scene, cracks[w], holes[w], w) for w in WEARS}
    propo = {k: {w: panneau(vig, red, scene, rendus[k][w], holes[w], w, masquer_trous=True) for w in WEARS} for k in rendus}

    NOMS = {
        "impact": ("1. Impact trempé", "éclat de pare-brise : cœur lumineux, anneaux polygonaux,"),
        "lumineux": ("2. Fêlures lumineuses", "cœur clair, halo vert NVG, ombre portée : lisible dans le noir,"),
        "givre": ("3. Verre givré", "le givre crystallise autour des impacts (trame Bayer), les fêlures"),
    }
    DETAILS = {
        "impact": "épines courtes autour du point de choc ; les branches lointaines s'effacent",
        "lumineux": "suit la palette des lunettes ; la toile d'araignée devient un réseau lumineux",
        "givre": "deviennent des separations sombres entre facettes ; la matière remplace le trait",
    }

    col, marge = W, 16
    largeur = 3 * col + 4 * marge
    planche = Image.new("RGBA", (largeur, 1900), (14, 14, 17, 255))
    d = ImageDraw.Draw(planche)
    d.text((marge, 14), "La visière qui se fracture — 3 propositions", font=police(22, True), fill=CLAIR)
    d.text((marge, 46), "même réseau de fêlures (seed 3, gasmask_view.lua), trois rendus ; usure 35 % puis 80 % — centre dégagé (rayon 0,58)",
           font=police(14), fill=GRIS)

    # bande de référence : le rendu actuel, dumpé du jeu
    d.text((marge, 78), "ACTUEL — traits blancs d'1 px (référence, dump du jeu)", font=police(16, True), fill=CLAIR)
    for j, w in enumerate(WEARS):
        x = marge + j * (col + marge)
        planche.alpha_composite(panels[w], (x, 104))
        legende(d, x, 468, "usure 35 % — fissuré" if w < 0.5 else "usure 80 % — crevé (brèches)")
    x = marge + 2 * (col + marge)
    d.text((x, 104), "Ce qui fatigue :", font=police(15, True), fill=CLAIR)
    for k, ligne in enumerate((
            "• des traits d'1 px qui ressemblent à des rayures", 
            "• une toile d'araignée uniforme, sans matière",
            "• l'impact ne se lit pas : ni cœur, ni anneau",
            "• le verre n'accroche pas la lumière",
            "• à 80 %, les brèches noient les fêlures")):
        legende(d, x, 130 + k * 22, ligne, 14)

    y0 = 510
    for i, (cle, (titre, detail)) in enumerate(NOMS.items()):
        x = marge + i * (col + marge)
        d.text((x, y0), titre, font=police(19, True), fill=CLAIR)
        legende(d, x, y0 + 28, detail)
        legende(d, x, y0 + 46, DETAILS[cle])
        planche.alpha_composite(propo[cle][WEARS[0]], (x, y0 + 72))
        legende(d, x, y0 + 436, "usure 35 % — fissuré")
        planche.alpha_composite(propo[cle][WEARS[1]], (x, y0 + 458))
        legende(d, x, y0 + 822, "usure 80 % — crevé (brèches)")
        # détail x3 autour d'un impact SANS brèche à 80 % (le premier est crevé)
        it = next(i for i in impacts if i["hole_at"] < 0 or i["hole_at"] > WEARS[1])
        cx, cy = int(px(it["x"])), int(py(it["y"]))
        bw, bh = 214, 120
        bx = min(max(0, cx - bw // 2), W - bw)
        by = min(max(0, cy - bh // 2), H - bh)
        zoom = propo[cle][WEARS[1]].crop((bx, by, bx + bw, by + bh)).resize((bw * 3, bh * 3), Image.NEAREST)
        planche.alpha_composite(zoom, (x, y0 + 844))
        legende(d, x, y0 + 1208, "détail ×3 autour d'un impact sans brèche (usure 80 %)")

    d.text((marge, 1852), "Piste : seul le rendu de view.crackBytes (gasmask_view.lua) change — réseau (birth/force), brèches et config.gasmask.crack restent. Planche : tools/apercu_masque.py",
           font=police(13), fill=GRIS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    planche.convert("RGB").save(OUT)
    print(OUT)


main()
