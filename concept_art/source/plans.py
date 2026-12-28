#!/usr/bin/env python3
"""INTRAVENOUS - moteur des plans 2D vus du dessus (tuiles de 16 px ; 1 unite SVG = 1 px du monde) et les trois niveaux du bunker.
Les niveaux partagent les memes coordonnees (96 x 54) : les escaliers se superposent. La surface est dans surface.py.
Sortie : python3 rendu.py"""
import os, re, sys
from pixel import *

GW, GH = 96, 54
W, H = GW * T, GH * T
WARM, COLD, AMB = "#ffc27a", "#d3e4f6", "#ffa851"
r0 = random.Random(1)


class Plan:
    def __init__(s, key, line, ambient=.62, size=(GW, GH), U=1):
        s.key, s.line, s.ambient, s.U = key, line, ambient, U      # U : taille des marqueurs
        s.gw, s.gh = size; s.W, s.H = size[0] * T, size[1] * T
        s.fl = [[None] * s.gw for _ in range(s.gh)]
        s.block = np.zeros((s.gh, s.gw), bool)       # cellules qui arretent la lumiere (portes fermees)
        s.sym, s.L, s.lamps, s.rng = {}, {}, [], random.Random(key)
        s.obs, s.paths, s.marks = [], [], []      # encombrement des objets, trajets, marqueurs : relus par verifie.py
        s.win = (0, 0, s.gw, s.gh)                    # cadrage, en tuiles

    # --- grille
    def room(s, x0, y0, x1, y1, t):
        for y in range(y0, y1):
            for x in range(x0, x1): s.fl[y][x] = t

    def solid(s, x0, y0, x1, y1): s.room(x0, y0, x1, y1, None)

    # --- calques
    def add(s, layer, svg, box=None): s.L.setdefault(layer, []).append((svg, box))

    def use(s, name, spr):
        if name not in s.sym: s.sym[name] = spr() if callable(spr) else spr
        return s.sym[name]

    def put(s, name, spr, x, y, a=0, layer="objets", shadow=True, op=None, k=1):
        """Pose un sprite centre en (x, y), en tuiles ; angle en degres."""
        p = s.use(name, spr); px, py = x * T, y * T
        if a % 90 == 0:
            w, hh = (p.w, p.h) if a % 180 == 0 else (p.h, p.w)
            px, py = round(px - w / 2) + w / 2, round(py - hh / 2) + hh / 2
        tr = f"translate({px:g} {py:g})" + (f" rotate({a:g})" if a else "") + (f" scale({k})" if k != 1 else "") + f" translate({-p.w / 2:g} {-p.h / 2:g})"
        o = f' opacity="{op}"' if op else ""; q = math.hypot(p.w, p.h) * k / 2 + 6; box = (px - q, py - q, px + q, py + q)
        if layer in ("objets", "arbres"): s.obs.append((name, x, y, math.radians(a), p.w / T / 2, p.h / T / 2))
        if shadow:
            s.sym.setdefault(name + "-o", p)
            s.add("ombres", f'<use href="#{s.key}-{name}-o" transform="translate(3 4) {tr}"/>', box)
        s.add(layer, f'<use href="#{s.key}-{name}" transform="{tr}"{o}/>', box)

    def door(s, name, spr, x, y, vertical, block=True, w=3):
        """Porte centree en (x, y) sur un mur ; vertical = le mur court du nord au sud."""
        s.put(name, spr, x, y, 90 if vertical else 0, "portes", False)
        if block:
            for i in range(-(w // 2) - 1, w // 2 + 2):
                cx, cy = (int(x), int(y + i)) if vertical else (int(x + i), int(y))
                if 0 <= cy < s.gh and 0 <= cx < s.gw and s.fl[cy][cx] is not None: s.block[cy, cx] = True

    # --- lumiere
    def opaque(s, x, y, doors=True):
        cx, cy = int(x // T), int(y // T)
        if not (0 <= cx < s.gw and 0 <= cy < s.gh): return True
        return s.fl[cy][cx] is None or (doors and s.block[cy, cx])

    def rays(s, x, y, r, a0=0, a1=360, doors=True, n=None, skip=0):
        n = n or int((a1 - a0) / 1.5); ps = []
        for i in range(n + 1):
            a = math.radians(a0 + (a1 - a0) * i / n); c, q, d = math.cos(a), math.sin(a), skip
            while d < r and not s.opaque(x + c * d, y + q * d, doors): d += 2
            ps.append((x + c * min(d + 1, r), y + q * min(d + 1, r)))
        return ps

    def lamp(s, x, y, r, col=WARM, k=1.0, tint=.55, spr="plafonnier", a=0, doors=True):
        s.lamps.append((x * T, y * T, r * T, col, k, tint, doors, spr is not None))
        if spr == "plafonnier": s.put("plafonnier", s_lamp, x, y, a, "luminaires", False)
        if spr == "tube": s.put("tube", s_tube, x, y, a, "luminaires", False)

    def cone(s, x, y, ang, half, r):
        x, y = x * T, y * T; ps = s.rays(x, y, r * T, ang - half, ang + half, False, 36)
        d = "M" + "L".join(f"{a:.0f} {b:.0f}" for a, b in ps)
        s.add("zones-de-tir", f'<path d="M{x:.0f} {y:.0f}L{d[1:]}Z" fill="#f1ead6" fill-opacity=".13" stroke="#f1ead6" stroke-opacity=".8" stroke-width="1.5" stroke-dasharray="6 4"/>')

    # --- traces
    def route(s, pts, name="chev", spr=lambda: s_chev(0x66AEFF), step=1.15, band="#3f8dff", layer="chemin", start=.6, op=.95):
        u = s.U; step *= u; start *= u; s.paths.append((name, pts))
        s.add(layer, f'<path d="M{"L".join(f"{x * T:g} {y * T:g}" for x, y in pts)}" fill="none" stroke="{band}" stroke-width="{12 * u:g}" stroke-opacity=".2" stroke-linejoin="round"/>')
        left = start
        for a, b in zip(pts, pts[1:]):
            L = math.hypot(b[0] - a[0], b[1] - a[1]); ux, uy = (b[0] - a[0]) / L, (b[1] - a[1]) / L; t = left
            while t < L - .25 * u:
                s.put(name, spr, a[0] + ux * t, a[1] + uy * t, math.degrees(math.atan2(uy, ux)), layer, False, op, u); t += step
            left = max(.35 * u, t - L)

    def horde(s, pts, step=2.6): s.route(pts, "chevr", lambda: s_chev(RED, 2), step, "#ff4034", "couloirs", 1.0, .8)

    def hits(s, x, y, m, skip=()):
        """Objet solide a moins de m tuiles du point, ou None."""
        for n, ox, oy, a, w, hh in s.obs:
            dx, dy = x - ox, y - oy
            if abs(dx * math.cos(a) + dy * math.sin(a)) < w * (.45 if n[:5] in ("arbre", "mort0", "mort1", "mort2") else 1) + m and abs(dy * math.cos(a) - dx * math.sin(a)) < hh * (.45 if n[:5] in ("arbre", "mort0", "mort1", "mort2") else 1) + m and not n.startswith(tuple(skip)): return n

    def zombies(s, n, x0, x1, y0, y1, ang, gap=1.35, jit=22):
        ps, k = [], 0
        while len(ps) < n and k < 5000:
            k += 1; q = (s.rng.uniform(x0, x1), s.rng.uniform(y0, y1))
            if all(math.hypot(q[0] - a, q[1] - b) > gap for a, b in ps) and not s.hits(*q, .55): ps.append(q)
        for x, y in ps:
            v = s.rng.randrange(8); s.put(f"zombie{v}", lambda v=v: s_zombie(v), x, y, round(ang + s.rng.uniform(-jit, jit)), "personnages")

    def link(s, pts):
        d = "M" + "L".join(f"{x * T:g} {y * T:g}" for x, y in pts)
        s.add("liaisons", f'<path d="{d}" fill="none" stroke="#0a0b0d" stroke-width="5"/><path d="{d}" fill="none" stroke="#2fe3dc" stroke-width="2" stroke-dasharray="5 4"/>')

    # --- marqueurs
    def m(s, kind, n, x, y):
        s.marks.append((kind, n, x, y)); f_ = {"res": lambda: b_round(n, GRN), "int": lambda: b_square(n, CYA), "tac": lambda: b_bone(n)}[kind]
        s.put(f"{kind}-{n}", f_, x, y, 0, "marqueurs", False, None, s.U)

    def stairbadge(s, x, y, up, lvl):
        def mk():
            b = Spr(41, 21); b.box(0, 0, 41, 21, CYA, 1.5, .7); ico(b, "escalier", 4, 5, DK)
            for j in range(5):
                w = (2 * j + 1) if up else (9 - 2 * j); b.rect(22 - w // 2, 8 + j, w, 1, DK)
            if lvl == 0: ico(b, "ville", 27, 5, DK)
            else: word(b, str(lvl), 30, 7, DK)
            return b
        s.put(f"esc{'h' if up else 'b'}{lvl}", mk, x, y, 0, "marqueurs", False, None, s.U)

    # --- sortie
    def walls(s):
        a, b, w0, h0 = s.win; x0, y0, x1, y1 = max(0, a - 2), max(0, b - 2), min(s.gw, a + w0 + 2), min(s.gh, b + h0 + 2)
        g = np.array([[c is None for c in r[x0:x1]] for r in s.fl[y0:y1]]); m = np.kron(g, np.ones((T, T), bool)); H, W = m.shape
        out = [f'<path fill="#08090b" d="{mask_path(m)}"/>']
        e = [m]
        for _ in range(16): e.append(erode(e[-1], 1))
        for d, w, c, o in ((0, 1, "#000000", 1), (1, 1, s.line, 1), (4, 1, s.line, .42), (14, 1, s.line, .3)):
            out.append(f'<path fill="{c}" opacity="{o}" d="{mask_path(e[d] & ~e[d + w])}"/>')
        # roche au-dela des murs : a peine visible, donc clairement hors jeu
        deep = e[16]; rr = random.Random(5); s2 = np.zeros_like(m)
        for _ in range(900):
            x, y = rr.randrange(4, W - 12), rr.randrange(4, H - 8); w, q = rr.randrange(2, 9), rr.randrange(1, 4)
            if deep[y:y + q, x:x + w].all(): s2[y:y + q, x:x + w] = True
        out.append(f'<path fill="#17181a" d="{mask_path(s2)}"/>')
        # ombre de contact au pied des murs
        ao, prev = [], m
        for n, o in ((3, .42), (4, .26), (5, .14)):
            big = prev.copy()
            for _ in range(n):
                p = np.pad(big, 1); big = p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
            ao.append(f'<path fill="#000" opacity="{o}" d="{mask_path(big & ~prev)}"/>'); prev = big
        g = f'<g transform="translate({x0 * T} {y0 * T})">'
        return f'<g id="{s.key}_ombres-murs">{g}{"".join(ao)}</g></g>', f'<g id="{s.key}_murs">{g}{"".join(out)}</g></g>'

    def floors(s):
        out = []; a, b, w0, h0 = s.win; rng = random.Random(s.key)
        for y in range(s.gh):
            for x in range(s.gw):
                t = s.fl[y][x]
                if t is None: continue
                gen, n = FLOORS[t]
                if t == "parquet": half = (x + y % 2) % 2; pid = ((x + y % 2) // 2 * 7 + y * 13 + (x + y % 2) // 2 * y) % 4; v = half + 2 * pid
                else: v = rng.randrange(n)
                if not (a <= x < a + w0 and b <= y < b + h0): continue
                nm = f"{t}{v}"
                if nm not in s.sym: s.sym[nm] = gen(random.Random(f"{t}{v}"), v)
                out.append(f'<use href="#{s.key}-{nm}" x="{x * T}" y="{y * T}"/>')
        return "".join(out)

    def svg(s, body_only=False):
        wx, wy, ww, wh = (v * T for v in s.win); hit = lambda q: q is None or (q[2] > wx and q[0] < wx + ww and q[3] > wy and q[1] < wy + wh)
        fl, (ao, wl) = s.floors(), s.walls(); defs, dark, tint, core = [], [], [], []
        defs.append(f'<radialGradient id="{s.key}-halo"><stop offset="0" stop-color="#fff3d6" stop-opacity=".62"/><stop offset=".3" stop-color="#ffe2b0" stop-opacity=".24"/><stop offset="1" stop-color="#ffd9a0" stop-opacity="0"/></radialGradient>')
        for i, (x, y, r, col, k, ti, doors, cr) in enumerate(s.lamps):
            if not hit((x - r, y - r, x + r, y + r)): continue
            pg = " ".join(f"{a:.0f},{b:.0f}" for a, b in s.rays(x, y, r, doors=doors, n=200))
            g = f'gradientUnits="userSpaceOnUse" cx="{x:g}" cy="{y:g}" r="{r:g}"'
            i = f"{s.key}-l{i}"
            defs.append(f'<radialGradient id="{i}" {g}><stop offset="0" stop-opacity="{k}"/><stop offset=".45" stop-opacity="{k * .72:.2f}"/><stop offset="1" stop-opacity="0"/></radialGradient>'
                        f'<radialGradient id="{i}t" {g}><stop offset="0" stop-color="{col}" stop-opacity="{ti}"/><stop offset=".5" stop-color="{col}" stop-opacity="{ti * .55:.2f}"/><stop offset="1" stop-color="{col}" stop-opacity="0"/></radialGradient>')
            if cr: core.append(f'<circle cx="{x:g}" cy="{y:g}" r="34" fill="url(#{s.key}-halo)"/>')
            dark.append(f'<polygon points="{pg}" fill="url(#{i})"/>'); tint.append(f'<polygon points="{pg}" fill="url(#{i}t)"/>')
        R = f'x="{wx}" y="{wy}" width="{ww}" height="{wh}"'
        defs.append(f'<mask id="{s.key}-nuit" maskUnits="userSpaceOnUse" {R}><rect {R} fill="#fff"/>{"".join(dark)}</mask>')
        G = lambda n, x="": f'<g id="{s.key}_{n}"{x}>' + "\n".join(e for e, q in s.L.get(n, []) if hit(q)) + "</g>"
        body = "\n".join([
            f'<g id="{s.key}_sol">{fl}</g>', G("lisieres"), ao, G("couloirs"), G("zones-de-tir"), G("tapis"), G("ombres"), G("objets"), G("arbres"),
            f'<rect id="{s.key}_nuit" {R} fill="#05070c" opacity="{s.ambient}" mask="url(#{s.key}-nuit)"/>',
            f'<g id="{s.key}_teinte" style="mix-blend-mode:overlay">{"".join(tint)}</g>',
            f'<g id="{s.key}_halos" style="mix-blend-mode:screen">{"".join(core)}</g>', G("feux"), G("chemin"), G("personnages"),
            wl, G("portes"), G("luminaires"), G("liaisons"), G("lisibilite"), G("marqueurs")])
        used = set(re.findall(rf'href="#{s.key}-([^"]+)"', body))
        for n, p in s.sym.items():
            if n not in used: continue
            if n.endswith("-o"): defs.append(f'<path id="{s.key}-{n}" fill="#000" fill-opacity=".5" d="{mask_path(p.a >= 0)}"/>')
            else: defs.append(f'<g id="{s.key}-{n}">{p.paths()}</g>')
        if body_only: return "".join(defs), body
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{wx} {wy} {ww} {wh}" width="{ww}" height="{wh}" shape-rendering="crispEdges">\n<title>INTRAVENOUS - plan {s.key}</title>\n'
                f'<defs>{"".join(defs)}</defs>\n<rect {R} fill="#08090b"/>\n{body}\n</svg>\n')


# ==========================================================================
# elements communs
# ==========================================================================
LV = [("ville", None, 0xC9CED2), ("bouclier", "1", 0x8FC3E3), ("engrenage", "2", 0xF0A550), ("maison", "3", 0x8FD79C)]
SA, SB, SC = (63, 28.5), (29.5, 37), (77.5, 21)      # escaliers A (surface-1), B (1-2), C (2-3) : identiques sur chaque plan
HATCH = (72, 19)                                     # trappe surface-niveau 1
EXIT = (5.2, 39.5)                                   # conduit de fuite du niveau 3 : sort sur le quai du canal


def frame(p, cur, title=True):
    x, y, x1, y1 = p.win[0] * T + 12, p.win[1] * T + 12, (p.win[0] + p.win[2]) * T, (p.win[1] + p.win[3]) * T
    def mk():
        s = Spr(56, 108)
        for i, (ic, d, c) in enumerate(LV):
            on = i == cur; yy = i * 27; s.rect(0, yy, 56, 25, INK).rect(1, yy + 1, 54, 23, c if on else 0x14191D)
            s.rect(1, yy + 1, 3, 23, sh(c, 1 if not on else .6)); k = DK if on else sh(c, .55); ico(s, ic, 12, yy + 7, k)
            if d: word(s, d, 32, yy + 6, k, 2)
        return s
    u = p.U; p.put(f"etages{cur}", mk, (x + 28 * u) / T, (y + 54 * u) / T, 0, "marqueurs", False, None, u)
    def ti():
        s = Spr(136, 20); e = word(s, "INTRAVENOUS", 0, 0, BONE, 2); s.rect(0, 17, e - 2, 2, RED); return s
    if title: p.put("titre", ti, (x1 - 84 * u) / T, (y1 - 24 * u) / T, 0, "marqueurs", False, None, u)


def boxsym(w): return lambda: s_crate(w)
CART = [0xC9B48E, 0xB59C74, 0xD8C7A4, 0x9E8A6A]
MED = [0xDDE3DF, 0xC9D4D0, 0xC2554B, 0xE8ECE8]
FOOD = [0xB58A45, 0xA35A3A, 0x7F8F58, 0xC7A860]


# ==========================================================================
# PLAN 1 - DEFENSE ET CONTROLE
# ==========================================================================
def niveau1():
    p = Plan("niveau1", "#7793a3", .76); p.win = (13, 6, 80, 45)
    p.room(57, 22, 70, 36, "acier"); p.room(38, 26, 56, 32, "acier_sombre"); p.room(38, 14, 56, 25, "carrelage"); p.room(38, 33, 56, 44, "beton"); p.room(24, 24, 37, 42, "acier"); p.room(71, 17, 82, 36, "carrelage_vert")
    p.room(56, 27, 57, 31, "acier"); p.room(46, 25, 49, 26, "carrelage"); p.room(46, 32, 49, 33, "beton"); p.room(37, 27, 38, 31, "acier"); p.room(70, 31, 71, 34, "acier")
    p.route([(67.4, 28.5), (68, 28.5), (68, 32.6), (58.6, 32.6), (58.6, 29), (54.4, 29), (54.4, 30.7), (39, 30.7), (39, 29), (29.5, 29), (29.5, 33.7)], start=.9)
    p.cone(40.7, 27.7, 6, 9, 16.5); p.cone(31.4, 27.2, 14, 20, 7)
    p.put("escA-h", lambda: s_stairs(96, 48, False), *SA); p.put("escB-b", lambda: s_stairs(96, 48, True), *SB, 90); p.put("trappe", s_hatch, *HATCH)
    # couloir : chicane + nid de mitrailleuse
    p.put("sacs3v", lambda: s_sandbags(3), 50, 27.7, 90); p.put("sacs3v", lambda: s_sandbags(3), 42.3, 27.7, 90); p.put("mg", s_mg, 41, 27.7, 0)
    # controle
    p.put("pupitre1", lambda: s_console(120), 43, 14.9); p.put("pupitre1", lambda: s_console(120), 51.4, 14.9); p.put("pupitre2", lambda: s_console(74), 38.9, 19.6, -90)
    p.put("table-c", lambda: s_counter(86, 42, 0x4F626C), 48, 19.8); p.put("tabouret", s_stool, 44.4, 17, 5); p.put("tabouret", s_stool, 51.6, 17, -8); p.put("armoire-e", s_panel, 54.4, 24.4, 0)
    # armurerie
    for y in (35.4, 38.4, 41.4): p.put("ratelier4", lambda: s_weapons(56), 38.7, y, 90)
    p.put("etabli", s_bench, 53.6, 34); p.put("rayon-a", lambda: s_rack(104, 30, CART, 11), 47, 42.6)
    for x, y in ((54.8, 42.9), (54.8, 41.4), (53.3, 42.9)): p.put("caisse-v", lambda: s_crate(GRN), x, y)
    p.put("table-a", lambda: s_counter(74, 32, 0x7A4E33), 47.4, 38.2)
    # cage d'escalier A : couverture au pied des marches
    p.put("sacs3h", lambda: s_sandbags(4), 60.4, 24.4, 0); p.put("caisse", s_crate, 68.9, 23); p.put("caisse", s_crate, 68.9, 24.5)
    # infirmerie de triage
    p.put("lit-m", s_medbed, 80, 22); p.put("lit-m", s_medbed, 80, 25); p.put("lit-m", s_medbed, 80, 28); p.put("armoire", s_cabinet, 77, 17.7); p.put("armoire", s_cabinet, 80, 17.7); p.put("comptoir-m", lambda: s_counter(70, 20, 0x8FA39A), 76.4, 35)
    # hall ouest : repli derriere la porte
    p.put("sacs3v", lambda: s_sandbags(3), 33.2, 26.5, 90); p.put("mg", s_mg, 31.8, 27.1, 14); p.put("sacs3h", lambda: s_sandbags(4), 27, 32, 0); p.put("rayon-w", lambda: s_rack(66, 28, CART, 12), 34.6, 40.8); p.put("caisse-v", lambda: s_crate(GRN), 25.2, 25.2); p.put("caisse-v", lambda: s_crate(GRN), 26.7, 25.2)
    p.door("porte4", lambda: s_door(64), 56.5, 29, True, w=4); p.door("porte3", s_door, 47.5, 25.5, False); p.door("porte3", s_door, 47.5, 32.5, False); p.door("porte3", s_door, 70.5, 32.5, True); p.door("verrou4", lambda: s_vault(64), 37.5, 29, True, w=4)
    p.link([(39.4, 21.8), (39.4, 24.2), (37.5, 24.2), (37.5, 26.6)])
    for x, y, r in ((63.5, 25, 9), (63, 33.4, 9), (53.4, 29, 8), (45.6, 29, 8), (43, 19, 9), (51, 19.4, 9), (43, 37, 9), (51.4, 38.4, 9), (30, 27.4, 9), (27, 36.6, 9), (34, 37, 8)): p.lamp(x, y, r, COLD, 1, .42)
    p.lamp(76, 21.4, 9, "#d6ffe9", 1, .45); p.lamp(76, 30.6, 9, "#d6ffe9", .95, .45); p.lamp(72, 19, 4.5, "#7ff0ec", .9, .6, None); p.lamp(39.4, 19.6, 5, "#48f0e8", .8, .6, None); p.lamp(47, 15.4, 8, "#48f0e8", .6, .5, None); p.lamp(37.5, 29, 4, "#48f0e8", .7, .6, None, doors=False)
    p.stairbadge(63, 26, True, 0); p.stairbadge(26.4, 38, False, 2); p.m("int", "echelle", 74, 19)
    p.m("int", "terminal", 41, 19.6); p.m("int", "cadenas", 37.5, 26); p.m("res", "munitions", 53.2, 41.2); p.m("res", "munitions", 26, 26.8); p.m("res", "soin", 78.5, 19.2); p.m("res", "outil", 53.6, 35.7)
    p.m("tac", "viseur", 41, 27.7); p.m("tac", "viseur", 31.6, 25.4); p.m("tac", "bouclier", 60.4, 23); p.m("tac", "goulot", 51.8, 27.4); p.m("tac", "bouclier", 27, 30.6)
    frame(p, 1); return p


# ==========================================================================
# PLAN 2 - TECHNIQUE
# ==========================================================================
def niveau2():
    p = Plan("niveau2", "#a8713f", .76); p.win = (16, 9, 80, 45)
    p.room(24, 30, 36, 44, "grille"); p.room(37, 36, 65, 41, "grille"); p.room(37, 14, 57, 35, "acier_sombre"); p.room(24, 14, 36, 29, "carrelage"); p.room(37, 42, 50, 52, "beton"); p.room(51, 42, 65, 52, "beton"); p.room(58, 24, 65, 35, "acier")
    p.room(66, 31, 82, 47, "grille"); p.room(66, 14, 82, 30, "acier"); p.room(83, 37, 96, 42, "brique")
    for q in ((36, 37, 37, 40), (45, 35, 49, 36), (32, 29, 35, 30), (42, 41, 45, 42), (56, 41, 59, 42), (60, 35, 63, 36), (65, 37, 66, 40), (72, 30, 75, 31)): p.room(*q, "grille")
    p.room(82, 37, 83, 42, "brique")
    p.add("couloirs", f'<rect x="{82 * T}" y="{37 * T}" width="{14 * T}" height="{5 * T}" fill="#ff2f22" opacity=".16"/>'); p.horde([(96, 39.5), (77, 39.5)], 2.4)
    p.route([(29.5, 40.6), (29.5, 42), (33.6, 42), (33.6, 38.5), (71.4, 38.5), (71.4, 34.2), (73.5, 34.2), (73.5, 26.6), (77.5, 26.6), (77.5, 24.3)])
    p.cone(72.6, 42.6, -14, 17, 20)
    p.put("escB-h", lambda: s_stairs(96, 48, False), *SB, 90); p.put("escC-b", lambda: s_stairs(96, 48, True), *SC, -90)
    # groupe electrogene et tuyaux
    p.put("generateur", s_generator, 47, 24.4); p.put("armoire-e2", lambda: s_panel(68), 42, 14.6); p.put("armoire-e2", lambda: s_panel(68), 51.6, 14.6); p.put("sacs3h", lambda: s_sandbags(4), 41, 31.4, 0); p.put("etabli", s_bench, 54.6, 33.9)
    # local electrique
    p.put("armoire-e2", lambda: s_panel(68), 61.4, 24.6); p.put("armoire-v", lambda: s_panel(68), 64.4, 28.6, 90)
    # eau
    for x, y in ((26.4, 16.4), (29.8, 16.4), (33.2, 16.4), (26.4, 20), (29.8, 20)): p.put("cuve", s_tank, x, y)
    p.put("comptoir-e", lambda: s_counter(70, 20, 0x6E8087), 27, 27.8)
    # atelier
    p.put("etabli2", lambda: s_bench(96), 41, 51); p.put("etabli2", lambda: s_bench(96), 46.4, 46.4); p.put("rayon-t", lambda: s_rack(80, 28, CART, 21), 38, 46.6, 90); p.put("caisse-v", lambda: s_crate(GRN), 49.1, 51)
    # carburant
    for i, (x, y) in enumerate([(x, y) for y in (47.6, 49.2, 50.9) for x in (61.4, 62.8, 64.1)] + [(52.2, 50.9), (53.6, 50.9), (52.2, 49.4)]): p.put("fut", s_barrel, x, y)
    p.put("sacs3h", lambda: s_sandbags(4), 57.6, 49.2, 90)
    # salle de la breche
    p.put("sacs4", lambda: s_sandbags(5), 74.4, 43.4, 90); p.put("mg", s_mg, 72.8, 42.6, -14); p.put("sacs3h", lambda: s_sandbags(4), 77.6, 33.6, 0); p.put("caisse-v", lambda: s_crate(GRN), 67.1, 45.8); p.put("caisse-v", lambda: s_crate(GRN), 68.6, 45.8); p.put("caisse", s_crate, 80.8, 45.7)
    for i, (x, y) in enumerate(((82.4, 36.8), (82.6, 42.3), (80.9, 36.6), (81, 42.8))): p.put(f"gravats{i % 4}", lambda i=i: s_rubble(i % 4, 18), x, y, 0, "portes", False)
    p.put("caisse", s_crate, 67.2, 15.2); p.put("sacs3h", lambda: s_sandbags(4), 69.4, 26.6, 0)
    p.zombies(13, 84, 95.6, 37.6, 41.4, 180); p.zombies(3, 77.4, 81, 37.6, 41.4, 180, 1.6)
    for x, y, v, n in ((36.5, 38.5, True, 3), (47, 35.5, False, 4), (33.5, 29.5, False, 3), (43.5, 41.5, False, 3), (57.5, 41.5, False, 3), (61.5, 35.5, False, 3), (65.5, 38.5, True, 3)):
        p.door(f"porte{n}", (lambda n=n: s_door(16 * n)), x, y, v, w=n)
    p.door("verrou3", s_vault, 73.5, 30.5, False)
    p.link([(64.2, 30.8), (64.2, 33), (66.6, 33), (66.6, 30.5), (71.8, 30.5)])
    for x, y, r in ((30, 32.6, 8), (33.4, 40.6, 8), (41, 38.5, 8), (51, 38.5, 8), (60.4, 38.5, 8), (40.4, 19, 9), (53.6, 19.6, 9), (47, 30.6, 10), (61, 30, 8), (43, 44, 8), (45, 49, 8), (55, 45, 9), (60, 45.4, 7), (70, 36, 9), (71, 44, 8), (70.6, 19, 9), (72.6, 27, 8)): p.lamp(x, y, r, AMB if y > 29 or x < 58 else WARM, 1, .5)
    p.lamp(30, 23.6, 10, COLD, 1, .45); p.lamp(94, 39.5, 14, "#ff3a28", 1, .95, None); p.lamp(83, 39.5, 9, "#ff3a28", .9, .85, None); p.lamp(47, 24.4, 8, "#ffbf4d", .9, .6, None); p.lamp(78, 26.4, 7, WARM, .9, .5); p.lamp(64, 28.6, 5, "#48f0e8", .8, .6, None)
    p.stairbadge(26.2, 36, True, 1); p.stairbadge(80, 17.2, False, 3); p.put("danger", b_danger, 88.6, 35.6, 0, "marqueurs", False)
    p.m("int", "eclair", 62.4, 28.6); p.m("int", "cadenas", 75.8, 30.5); p.m("int", "engrenage", 47, 20.8); p.m("res", "eau", 29.8, 18.2); p.m("res", "carburant", 62.8, 46); p.m("res", "outil", 46.4, 48.2); p.m("res", "munitions", 68, 44.2)
    p.m("tac", "viseur", 72.6, 41); p.m("tac", "bouclier", 77.6, 32.2); p.m("tac", "goulot", 80.6, 39.5); p.m("tac", "bouclier", 69.4, 25.2); p.m("tac", "bouclier", 56.2, 48)
    frame(p, 2); return p


# ==========================================================================
# PLAN 3 - REFUGE PROFOND
# ==========================================================================
def niveau3():
    p = Plan("niveau3", "#8d8a58", .74); p.win = (3, 9, 80, 45)
    p.room(70, 14, 82, 29, "acier"); p.room(44, 14, 69, 42, "parquet"); p.room(20, 14, 43, 25, "lattes"); p.room(24, 26, 43, 36, "carrelage_vert"); p.room(20, 37, 43, 42, "beton"); p.room(70, 30, 82, 42, "dalles"); p.room(44, 43, 69, 52, "carrelage"); p.room(4, 37, 19, 42, "brique_froide")
    p.room(69, 20, 70, 24, "acier"); p.room(43, 19, 44, 22, "lattes"); p.room(43, 29, 44, 32, "carrelage_vert"); p.room(43, 38, 44, 41, "beton"); p.room(19, 38, 20, 41, "beton"); p.room(69, 34, 70, 37, "dalles"); p.room(55, 42, 58, 43, "carrelage")
    p.route([(77.5, 17.6), (77.5, 15.8), (73.4, 15.8), (73.4, 22), (62, 22), (62, 28), (58.8, 28)])
    p.route([(53, 33), (47, 33), (47, 39.5), (6.8, 39.5)], "chevc", lambda: s_chev(CYA), 2.0, "#2fe3dc", "chemin", .8, .9)
    p.cone(66.2, 25.4, -52, 22, 5)
    p.put("escC-h", lambda: s_stairs(96, 48, False), *SC, -90)
    # sas
    p.put("armoire", s_cabinet, 72, 28.3); p.put("caisse-v", lambda: s_crate(GRN), 81, 27.8); p.put("sacs3h", lambda: s_sandbags(4), 73.2, 25.6, 0)
    # salle commune
    p.put("tapis", lambda: Spr(150, 112).rect(0, 0, 150, 112, 0x5A3A2C).rect(3, 3, 144, 106, 0x7B4B38).rect(9, 9, 132, 94, 0x5A3A2C).rect(11, 11, 128, 90, 0x84553E), 56, 28, 0, "tapis", False)
    for y in (17.4, 36.6):
        p.put("table-r", lambda: s_counter(100, 38, 0x8E5636), 56, y)
        for x in (53.8, 56, 58.2): p.put("tabouret", s_stool, x, y - 2.1, (x * 7) % 20); p.put("tabouret", s_stool, x, y + 2.1, (x * 5) % 20)
    p.put("sacs3h", lambda: s_sandbags(4), 65.6, 26.6, 0); p.put("mg", s_mg, 66, 25.4, -58); p.put("etabli", s_bench, 46.6, 14.9); p.put("ratelier", lambda: s_weapons(64), 64.4, 14.6)
    p.put("rayon-r", lambda: s_rack(84, 28, CART, 31), 66.2, 40.8); p.put("cuve-p", lambda: s_tank(0x5F8FA8, 16), 45.6, 26)
    # dortoir
    for i, x in enumerate((22, 26.4, 30.8, 35.2, 39.6)):
        c = (0x6C8A74, 0x7D6A8A, 0x8A6A4C, 0x5F7D94, 0x8A5650)[i]; p.put(f"lit{i}", lambda c=c: s_bed(c), x, 15.8, 90); p.put(f"lit{(i + 2) % 5}", lambda i=i: s_bed((0x6C8A74, 0x7D6A8A, 0x8A6A4C, 0x5F7D94, 0x8A5650)[(i + 2) % 5]), x, 23.2, -90) if i < 4 else None
        p.put("caisse-p", lambda: s_crate(None, 16), x + 2.1, 14.7)
    # infirmerie
    for x in (26.2, 30.2, 34.2): p.put("lit-m", s_medbed, x, 34, 90)
    p.put("armoire", s_cabinet, 26, 26.7); p.put("armoire", s_cabinet, 29, 26.7); p.put("rayon-m3", lambda: s_rack(90, 26, MED, 32), 36.4, 27); p.put("comptoir-m", lambda: s_counter(70, 20, 0x8FA39A), 39.8, 34.9)
    # reserve
    p.put("rayon-v1", lambda: s_rack(100, 30, FOOD, 33), 78, 31.3); p.put("rayon-v2", lambda: s_rack(100, 30, FOOD, 34), 78, 40.7); p.put("cuve-p", lambda: s_tank(0x5F8FA8, 16), 80.6, 34.6); p.put("cuve-p", lambda: s_tank(0x5F8FA8, 16), 80.6, 37.2); p.put("caisse-v", lambda: s_crate(GRN), 71, 40.9)
    # serre
    for x in (48, 55.8 + 1, 65): 
        for y in (45.6, 48.2, 50.8): p.put("bac", lambda: s_plants(104), x if x != 56.8 else 56.5, y) if not (x == 56.8 and y == 45.6) else None
    # couloir de fuite
    p.put("sacs3p", lambda: s_sandbags(3), 28, 41.2); p.put("caisse-v", lambda: s_crate(GRN), 21, 41.1); p.put("trappe", s_hatch, *EXIT)
    for i, (x, y) in enumerate(((10.4, 37.4), (13, 41.8))): p.put(f"gravats{i}", lambda i=i: s_rubble(i, 18), x, y, 0)
    p.door("verrou4", lambda: s_vault(64), 69.5, 22, True, w=4); p.door("verrou3", s_vault, 19.5, 39.5, True)
    for x, y, v in ((43.5, 20.5, True), (43.5, 30.5, True), (43.5, 39.5, True), (69.5, 35.5, True), (56.5, 42.5, False)): p.door("porte3", s_door, x, y, v)
    for x, y, r in ((50, 21.6, 11), (62, 20.4, 10), (56, 28, 11), (49.6, 34, 10), (62.6, 34.6, 10)): p.lamp(x, y, r, WARM, 1, .62)
    for x, y, r in ((25, 19.6, 9), (33, 19.6, 9), (40, 19.6, 8), (75, 36, 9)): p.lamp(x, y, r, WARM, .95, .55)
    for x, y, r in ((29, 30.4, 9), (37.6, 31, 9)): p.lamp(x, y, r, "#e6fff2", 1, .4)
    for x in (50, 57, 63): p.lamp(x, 47, 8, "#d5ffb8", 1, .5, "tube")
    p.lamp(73.6, 19.4, 9, COLD, 1, .4); p.lamp(75.6, 25.6, 7, COLD, .8, .4); p.lamp(38, 39.5, 8, WARM, .8, .5); p.lamp(24, 39.5, 8, "#7ff0ec", .8, .5); p.lamp(5.2, 39.5, 12, "#7ff0ec", 1, .6, None); p.lamp(14, 39.5, 6, "#7ff0ec", .7, .5, None)
    p.stairbadge(80, 16, True, 2); p.put("arrivee", lambda: b_diamond("maison", 25, 2), 56, 28, 0, "marqueurs", False)
    p.m("int", "cadenas", 69.5, 19.2); p.m("int", "cadenas", 19.5, 36.8); p.m("int", "sortie", 16.6, 39.5); p.put("sortie2", lambda: b_square("sortie", CYA), 5.4, 35, 0, "marqueurs", False, k=2)
    p.m("res", "soin", 30.2, 31.6); p.m("res", "lit", 31, 19.6); p.m("res", "vivres", 78, 33.2); p.m("res", "eau", 78.6, 36); p.m("res", "vivres", 60.6, 49.5); p.m("res", "munitions", 64.4, 16); p.m("res", "outil", 46.6, 16.7)
    p.m("tac", "viseur", 65, 24.4); p.m("tac", "bouclier", 73.2, 24.2); p.m("tac", "bouclier", 31.2, 41.1)
    frame(p, 3); return p
