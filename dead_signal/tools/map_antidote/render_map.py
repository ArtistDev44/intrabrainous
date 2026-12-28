#!/usr/bin/env python3
"""Dessine une carte .gdsmap vue du dessus avec les textures du jeu (outil local : l'image obtenue ne se redistribue pas).
Lit _reference/ (jeu extrait + registre.json des sols et murs).
Usage : render_map.py carte.gdsmap sortie.png [x0 y0 x1 y1 en cases] [--zoom N] [--notes]"""
import json, math, os, re, sys
from PIL import Image, ImageDraw
ICI = os.path.dirname(os.path.abspath(__file__)); RACINE = os.path.join(ICI, "..", "..", "..")
sys.path.insert(0, os.path.join(RACINE, "_reference", "tools")); sys.dont_write_bytecode = True
from bitser_py import load_gdsmap  # noqa: E402
FEUILLES = os.path.join(RACINE, "_reference", "game_extracted", "textures", "spritesheets")
SUF = ["_0000", "_1000", "_1100", "_1110", "_1111", "_1010", "_1011", "_0001", "_0011", "_0111", "_0110", "_1101", "_1001", "_0100", "_0010", "_0101"]


class Textures:
    def __init__(s, extra=()):
        s.q, s.im = {}, {}
        for d in [FEUILLES, *extra]:
            for f in sorted(os.listdir(d)):
                if not f.endswith(".txt"): continue
                for l in open(os.path.join(d, f), encoding="utf-8", errors="replace"):
                    m = re.match(r"(.+?) = (-?\d+) (-?\d+) (\d+) (\d+)", l)
                    if m: s.q.setdefault(m[1], (os.path.join(d, f[:-4] + ".png"), *map(int, m.groups()[1:])))
        s.c = {}

    def get(s, n):
        if n not in s.c:
            if n not in s.q: s.c[n] = None
            else:
                f, x, y, w, h = s.q[n]
                if f not in s.im: s.im[f] = Image.open(f).convert("RGBA")
                s.c[n] = s.im[f].crop((x, y, x + w, y + h))
        return s.c[n]


def render(m, reg, box=None, notes=False, tex=None):
    tex = tex or Textures(); W, H = m["width"], m["height"]; F = {f["id"]: f for f in reg["floors"]}; WL = {w["id"]: w for w in reg["walls"]}
    x0, y0, x1, y1 = box or (0, 0, W, H); out = Image.new("RGBA", ((x1 - x0) * 16, (y1 - y0) * 16), (8, 9, 11, 255))
    def colle(im, cx, cy, ang=0, alpha=255):
        if im is None: return
        if ang: im = im.rotate(-math.degrees(ang), expand=True, resample=Image.NEAREST)
        if alpha < 255: im = im.copy(); im.putalpha(im.getchannel("A").point(lambda v: v * alpha // 255))
        x, y = round(cx - im.width / 2 - x0 * 16), round(cy - im.height / 2 - y0 * 16)
        if x + im.width <= 0 or y + im.height <= 0 or x >= out.width or y >= out.height: return
        if x < 0 or y < 0: im = im.crop((max(0, -x), max(0, -y), im.width, im.height)); x, y = max(0, x), max(0, y)
        out.alpha_composite(im, (x, y))
    S = W + 1                                              # pas de ligne : index = y * (W + 1) + x, x et y a partir de 1
    pos = lambda i: (i % S - 1, i // S - 1)
    manque = {}; walls = {i: v for i, v in m["walls"] if v}
    for i, t in m["tiles"]:
        f = F.get(t); x, y = pos(i)
        if t == 1069: colle(Image.new('RGBA', (16, 16), (22, 52, 62, 255)), x * 16 + 8, y * 16 + 8); continue
        if not f or t == 0 or not (x0 - 1 <= x <= x1 and y0 - 1 <= y <= y1): continue
        q = f["quadName"]
        if isinstance(q, list): q = q[(x * 7 + y * 13 + x * y) % len(q)]
        r = f.get("rotation") or 0; colle(tex.get(q), x * 16 + 8, y * 16 + 8, r if isinstance(r, (int, float)) else 0)
    items = []
    def centre(d, c):                                      # x,y = coin haut gauche de la boite NON tournee (mesure sur 686 objets officiels) ; porte = centre
        if "door" in c and "garage" not in c: return d["x"], d["y"]
        t = tex.q.get(d["quad"], (0, 0, 0, 0, 0)); return d["x"] + (d.get("w") or t[3]) / 2, d["y"] + (d.get("h") or t[4]) / 2
    for g in m["objects"]:
        for d in g["data"]:
            if "quad" in d and isinstance(d["quad"], str): items.append((d.get("z", 0) * 0 + d.get("depth", 30), g["class"], d))
    for z, c, d in sorted(items, key=lambda q: q[0]):
        if z <= 20: colle(tex.get(d["quad"]), *centre(d, c), d.get("angle", 0), d.get("alpha", 255))
    for i, v in walls.items():
        x, y = pos(i)
        if not (x0 - 1 <= x <= x1 and y0 - 1 <= y <= y1): continue
        n = "".join("1" if walls.get(j) else "0" for j in (i - S, i + 1, i + S, i - 1)); w = WL[v]
        colle(tex.get(w["quad"] + "_" + n), x * 16 + 8, y * 16 + 8)
    for z, c, d in sorted(items, key=lambda q: q[0]):
        if z > 20: colle(tex.get(d["quad"]), *centre(d, c), d.get("angle", 0), d.get("alpha", 255))
    if manque: print('textures absentes :', sorted(manque.items(), key=lambda q: -q[1])[:12])
    if notes:
        dr = ImageDraw.Draw(out)
        for g in m["objects"]:
            for d in g["data"]:
                if "quad" in d: continue
                X, Y = d["x"] - x0 * 16, d["y"] - y0 * 16; w, h = d.get("w", 0), d.get("h", 0); k = g["class"]
                if w and h and "trigger" in k or "area" in k: dr.rectangle((X, Y, X + w, Y + h), outline=(255, 220, 0, 255))
                dr.text((X, Y), k[:14], fill=(255, 220, 0, 255))
        for g in m.get("npcs") or []:
            for d in g["data"]:
                X, Y = d["x"] - x0 * 16, d["y"] - y0 * 16; dr.ellipse((X - 7, Y - 7, X + 7, Y + 7), outline=(255, 60, 40, 255), width=2)
    return out


def eclairer(im, m, plancher=.10, gain=1.9):
    """Applique la lumiere cuite de la carte (ambiante + lampes) : apercu proche du jeu, sans le champ de vision."""
    import numpy as np
    H = m["height"]; W = m["width"]; L = np.full((W * 4 * H * 4 + 1, 3), plancher)
    def ajoute(d):
        l = np.array(d.get("lightData") or [], int).reshape(-1, 3); c = np.array([d["castColor"][k] for k in range(3)] if isinstance(d["castColor"], list) else [d["castColor"][k] for k in (1, 2, 3)]) / 255
        k = (l[:, 0] > 0) & (l[:, 0] < len(L)); np.add.at(L, l[k, 0], (l[k, 1:2] / 32768) * c)
    ajoute(m["envLight"])
    for g in m["objects"]:
        for d in g["data"]:
            o = d.get("lightData"); o = o if isinstance(o, dict) and "castColor" in o else (d if g["class"] == "omni_light_caster" else None)
            if o and d.get("enabled", True): ajoute(o)
    A = L[1:].reshape(W * 4, H * 4, 3).transpose(1, 0, 2); A = np.asarray(Image.fromarray((np.clip(A * gain, 0, 1.6) * 159).astype("uint8")).resize(im.size, Image.BILINEAR)) / 159
    return Image.fromarray((np.asarray(im.convert("RGB")) * A).clip(0, 255).astype("uint8"))


def registre():
    p = os.environ.get("DS_REG") or os.path.join(RACINE, "_reference", "registre.json")
    return json.load(open(p))


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if not x.startswith("--")]; z = int(sys.argv[sys.argv.index("--zoom") + 1]) if "--zoom" in sys.argv else 1
    if "--zoom" in sys.argv: a.remove(str(z))
    im = render(load_gdsmap(a[0]), registre(), tuple(map(int, a[2:6])) if len(a) >= 6 else None, "--notes" in sys.argv)
    if "--lumiere" in sys.argv: im = eclairer(im, load_gdsmap(a[0]))
    if z > 1: im = im.resize((im.width * z, im.height * z), Image.NEAREST)
    im.convert("RGB").save(a[1]); print(im.size)
