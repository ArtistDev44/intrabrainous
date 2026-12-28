#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
DEAD SIGNAL — assets ambient « nuages toxiques » ANIMÉS (mode zombie).

Deux sorties, 100 % procédurales et déterministes (graine fixe), aucun asset rippe :

1) Texture de REPLI statique : files/textures/effects/ds_ambient_toxic_clouds.png
   RGBA 1920x1080. Reprend l'algorithme de l'option 2 « nuages toxiques »
   (graine 20240902, mêmes paramètres) avec ALPHA_SCALE = 0.24 (choix
   « encore plus transparent ») :
     A = round(255 * alpha_option2 * 0.24)
       -> max 13/255 ~= 0.051, moyen ~0.021, min 2/255 ~= 0.008, 0 % > 0.25.
   Utilisée par ambient_overlay.lua UNIQUEMENT si le shader procédural échoue.

2) Simulation numpy MIROIR du shader procédural animé de ambient_overlay.lua
   (même hash sin, même fBm 5 octaves, même advection dans deux directions,
   même domain warp, mêmes constantes alpha que SHADER_GLSL) :
     raw = clamp(n1*0.65 + n2*0.55, 0, 1)
     d   = smoothstep(0.36, 0.80, raw)
     a   = mix(0.05, 0.46, d) en partie, mix(0.02, 0.18, d) au chargement
   Le temps avance avec update(dt) côté Lua (dt=0 en pause => animation figée).
   --board produit une planche 3 temps (t=0/2/4 s) dans
   diagnostics/ambient_concepts/ambiance_animee_t0_t2_t4.png, SANS modifier
   les anciennes propositions. Note honnête : le hash sin() numpy diffère
   légérement du GPU ; les statistiques alpha et le mouvement sont
   représentatifs, pas une garantie pixel-exacte du rendu GPU.

Usage :
   python3 generate_ambient_clouds.py [--scale 0.24] [--out CHEMIN]
   python3 generate_ambient_clouds.py --board [--base CHEMIN] [--out PLANCHE.png]

Dépendances déjà présentes : python3, numpy, Pillow. Aucune installation.
"""
import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

SEED = 20240902          # même graine que l'option 2 des concepts
W, H = 1920, 1080
ROOT = Path(__file__).resolve().parents[2]   # racine intrabrainous
DEFAULT_OUT = (Path(__file__).resolve().parent.parent / 'files'
               / 'textures' / 'effects' / 'ds_ambient_toxic_clouds.png')
DEFAULT_BOARD = ROOT / 'diagnostics' / 'ambient_concepts' / 'ambiance_animee_t0_t2_t4.png'
DEFAULT_BASE = ROOT / 'diagnostics' / 'playtest_final_build' / 'round2_24_current.png'

# Constantes du shader (miroir exact de ambient_overlay.SHADER_GLSL) :
SHADER_SCALE = 3.0                    # chargement : cellules par hauteur d'écran
SHADER_CELL = 150.0                   # partie : taille d'une cellule (unités monde)
SHADER_LO, SHADER_HI = 0.36, 0.80     # bornes du smoothstep de densité
SHADER_FLOOR, SHADER_AMAX = 0.05, 0.46          # partie (passe monde)
LOADING_FLOOR, LOADING_AMAX = 0.02, 0.18        # écran de chargement
SHADER_ADV1 = (0.09, 0.032)           # advection direction 1 (units/s)
SHADER_ADV2 = (0.055, 0.11)           # advection direction 2 (autre sens)
SHADER_WARP = 0.8                     # domain warp mutuelle (évolution de forme)
SHADER_MIX = (0.65, 0.55)             # poids n1 / n2
SHADER_OCTAVES = 5
COL_DARK = (0.376, 0.651, 0.337)      # (96,166,86)/255 — vert toxique option 2
COL_LIGHT = (0.690, 0.831, 0.463)     # (176,212,118)/255 — coeur jaune


# --------------------------------------------------------------------------- #
# Bruit procédural déterministe (texture de repli — identique à l'option 2)
# --------------------------------------------------------------------------- #
def value_noise(rng, w, h, cx, cy):
    cx, cy = max(2, int(cx)), max(2, int(cy))
    grid = rng.random((cy + 1, cx + 1), dtype=np.float32)
    xs = np.linspace(0.0, cx, w, endpoint=False, dtype=np.float32)
    ys = np.linspace(0.0, cy, h, endpoint=False, dtype=np.float32)
    x0 = np.floor(xs).astype(np.int32)
    y0 = np.floor(ys).astype(np.int32)
    fx = xs - x0
    fy = ys - y0
    fx = fx * fx * (3.0 - 2.0 * fx)
    fy = fy * fy * (3.0 - 2.0 * fy)
    x1, y1 = x0 + 1, y0 + 1
    g00 = grid[np.ix_(y0, x0)]
    g01 = grid[np.ix_(y0, x1)]
    g10 = grid[np.ix_(y1, x0)]
    g11 = grid[np.ix_(y1, x1)]
    wx = fx[None, :]
    wy = fy[:, None]
    top = g00 + (g01 - g00) * wx
    bot = g10 + (g11 - g10) * wx
    return (top + (bot - top) * wy).astype(np.float32)


def fbm(rng, w, h, base_cells, octaves, persistence=0.5, lacunarity=2.0):
    total = np.zeros((h, w), dtype=np.float32)
    amp, norm = 1.0, 0.0
    cx, cy = float(base_cells[0]), float(base_cells[1])
    for _ in range(octaves):
        total += amp * value_noise(rng, w, h, round(cx), round(cy))
        norm += amp
        amp *= persistence
        cx *= lacunarity
        cy *= lacunarity
    return total / norm


def _box1d(a, r, axis):
    if r < 1:
        return a
    pad = [(r, r) if i == axis else (0, 0) for i in range(a.ndim)]
    p = np.pad(a, pad, mode='edge')
    c = np.cumsum(p, axis=axis, dtype=np.float64)
    zshape = list(c.shape)
    zshape[axis] = 1
    c = np.concatenate([np.zeros(zshape, dtype=np.float64), c], axis=axis)
    k = 2 * r + 1
    hi = [slice(None)] * a.ndim
    lo = [slice(None)] * a.ndim
    hi[axis] = slice(k, None)
    lo[axis] = slice(0, -k)
    return ((c[tuple(hi)] - c[tuple(lo)]) / k).astype(np.float32)


def blur(a, radius, passes=3):
    out = a.astype(np.float32)
    r = max(1, int(round(radius / math.sqrt(passes))))
    for _ in range(passes):
        out = _box1d(out, r, axis=0)
        out = _box1d(out, r, axis=1)
    return out


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def norm01(a):
    lo, hi = float(a.min()), float(a.max())
    return (a - lo) / max(hi - lo, 1e-6)


def tint_field(rng, w, h, c_dark, c_light, cells=(5, 3), blur_radius=60):
    t = norm01(blur(fbm(rng, w, h, cells, octaves=3, persistence=0.55), blur_radius))
    t = t[..., None]
    dark = np.asarray(c_dark, dtype=np.float32) / 255.0
    light = np.asarray(c_light, dtype=np.float32) / 255.0
    return (dark + (light - dark) * t).astype(np.float32)


def variant_2_nuages_toxiques(w, h):
    """Copie conforme de l'option 2 de generate_concepts.py (graine 20240902)."""
    rng = np.random.default_rng(SEED)
    low = norm01(blur(fbm(rng, w, h, (9, 5), octaves=5, persistence=0.60), radius=10))
    high = norm01(fbm(rng, w, h, (36, 20), octaves=4, persistence=0.55))
    clumps = smoothstep(0.32, 0.82, low)
    billow = 0.40 + 0.60 * smoothstep(0.20, 0.80, high)
    density = np.clip(clumps * billow * 1.4, 0.0, 1.0) ** 1.45
    density = norm01(blur(density, radius=4, passes=2))
    alpha = 0.035 + 0.175 * density                       # max 0.210 (option 2)
    color = tint_field(rng, w, h, (96, 166, 86), (176, 212, 118),
                       cells=(6, 4), blur_radius=36)
    warm = (np.clip(density * 1.3 - 0.3, 0.0, 1.0) * 0.25)[..., None]
    yellow = np.asarray((198, 216, 128), dtype=np.float32) / 255.0
    color = (color * (1.0 - warm) + yellow * warm).astype(np.float32)
    return color, alpha.astype(np.float32)


# --------------------------------------------------------------------------- #
# Simulateur numpy MIROIR du shader (mêmes formules que SHADER_GLSL)
# --------------------------------------------------------------------------- #
def ds_hash(px, py):
    d = px * 127.1 + py * 311.7
    s = np.sin(d) * 43758.5453123
    return s - np.floor(s)


def ds_noise(px, py):
    ix = np.floor(px)
    iy = np.floor(py)
    fx = px - ix
    fy = py - iy
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    a = ds_hash(ix, iy)
    b = ds_hash(ix + 1.0, iy)
    c = ds_hash(ix, iy + 1.0)
    d = ds_hash(ix + 1.0, iy + 1.0)
    top = a + (b - a) * ux
    bot = c + (d - c) * ux
    return top + (bot - top) * uy


def ds_fbm(px, py):
    v = np.zeros_like(px)
    amp = 0.5
    for _ in range(SHADER_OCTAVES):
        v = v + amp * ds_noise(px, py)
        px = px * 2.03 + 17.3
        py = py * 2.03 + 9.1
        amp *= 0.5
    return v


def simulate_shader_frame(t, w, h, view=None):
    """Retourne (rgb HxWx3 float, alpha HxW float) — miroir de SHADER_GLSL.

    view=None : écran de chargement ; view=(x, y, largeur, hauteur) en unités
    du monde : passe de jeu, ancrée à la carte.
    """
    if view is None:
        rect = (0.0, 0.0, w / float(h) * SHADER_SCALE, SHADER_SCALE)
        floor, amax = LOADING_FLOOR, LOADING_AMAX
    else:
        rect = tuple(v / SHADER_CELL for v in view)
        floor, amax = SHADER_FLOOR, SHADER_AMAX
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float64)
    px = rect[0] + xs / float(w) * rect[2]
    py = rect[1] + ys / float(h) * rect[3]
    p1x = px + t * SHADER_ADV1[0]
    p1y = py + t * SHADER_ADV1[1]
    n1 = ds_fbm(p1x, p1y)
    p2x = px * 1.7 - t * SHADER_ADV2[0] + n1 * SHADER_WARP
    p2y = py * 1.7 - t * SHADER_ADV2[1] + n1 * SHADER_WARP
    n2 = ds_fbm(p2x, p2y)
    raw = np.clip(n1 * SHADER_MIX[0] + n2 * SHADER_MIX[1], 0.0, 1.0)
    d = smoothstep(SHADER_LO, SHADER_HI, raw)
    alpha = floor + (amax - floor) * d
    col = np.empty((h, w, 3), dtype=np.float64)
    for c in range(3):
        col[..., c] = COL_DARK[c] + (COL_LIGHT[c] - COL_DARK[c]) * d
    return col, alpha


def compose_over_base(rgb, alpha, base_u8):
    base = base_u8.astype(np.float64)
    a = alpha[..., None]
    return np.clip(np.round(base * (1.0 - a) + rgb * 255.0 * a), 0, 255).astype(np.uint8)


def alpha_stats(a):
    return {
        'min': float(a.min()),
        'max': float(a.max()),
        'mean': float(a.mean()),
        'pct_gt_025': float((a > 0.25).mean() * 100.0),
    }


# --------------------------------------------------------------------------- #
# Planche 3 temps (labels HORS des captures)
# --------------------------------------------------------------------------- #
def _load_font(size, bold=False):
    name = 'DejaVuSans-Bold.ttf' if bold else 'DejaVuSans.ttf'
    for p in (f'/usr/share/fonts/truetype/dejavu/{name}',
              f'/usr/share/fonts/dejavu/{name}'):
        if Path(p).is_file():
            try:
                return ImageFont.truetype(p, size)
            except OSError:
                continue
    try:
        return ImageFont.load_default(size=size)
    except TypeError:
        return ImageFont.load_default()


def build_board(frames, times, stats_list, out_path, base_name):
    """frames : liste d'images PIL RGB (même taille). Labels au-dessus, hors captures."""
    cell_w = 640
    margin, title_h, label_h = 16, 64, 46
    n = len(frames)
    cell_h = round(frames[0].height * cell_w / frames[0].width)
    width = margin * (n + 1) + cell_w * n
    height = margin + title_h + label_h + cell_h + margin
    bg, fg, dim, accent = (18, 21, 18), (234, 238, 230), (158, 168, 158), (140, 200, 140)
    sheet = Image.new('RGB', (width, height), bg)
    d = ImageDraw.Draw(sheet)
    f_title = _load_font(24, bold=True)
    f_sub = _load_font(15)
    f_label = _load_font(17, bold=True)
    f_stats = _load_font(14)
    d.text((margin, margin),
           'DEAD SIGNAL — nuages toxiques ANIMÉS (shader procédural, simulation numpy miroir du GLSL)',
           font=f_title, fill=fg)
    d.text((margin, margin + 30),
           f'Base : {base_name} — alpha max {LOADING_AMAX:g} (chargement) — mouvement + déformation entre les temps — labels hors captures',
           font=f_sub, fill=dim)
    y = margin + title_h
    for i, (img, t, st) in enumerate(zip(frames, times, stats_list)):
        x = margin + i * (cell_w + margin)
        d.text((x, y), f't = {t:g} s', font=f_label, fill=accent)
        d.text((x, y + 22),
               f"alpha min {st['min']:.4f} | max {st['max']:.4f} | moyen {st['mean']:.4f}",
               font=f_stats, fill=dim)
        y_img = y + label_h
        sheet.paste(img.resize((cell_w, cell_h), Image.LANCZOS), (x, y_img))
        d.rectangle([x - 1, y_img - 1, x + cell_w, y_img + cell_h], outline=(64, 72, 64))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path, 'PNG')
    return sheet.size


# --------------------------------------------------------------------------- #
# Programme principal
# --------------------------------------------------------------------------- #
def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--scale', type=float, default=0.24,
                    help='échelle alpha de la texture de repli (0.24 -> max 13/255)')
    ap.add_argument('--out', default=str(DEFAULT_OUT))
    ap.add_argument('--board', action='store_true', help='génère aussi la planche 3 temps')
    ap.add_argument('--base', default=str(DEFAULT_BASE))
    ap.add_argument('--board-out', default=str(DEFAULT_BOARD))
    ap.add_argument('--times', default='0,2,4')
    ap.add_argument('--board-w', type=int, default=640)
    args = ap.parse_args()

    # --- 1) texture de repli statique (scale 0.24 -> max 13/255 ~= 0.051) ---
    color, alpha = variant_2_nuages_toxiques(W, H)
    a = np.clip(alpha * args.scale, 0.0, 1.0)
    rgba = np.empty((H, W, 4), dtype=np.uint8)
    rgba[..., :3] = np.clip(color * 255.0 + 0.5, 0, 255).astype(np.uint8)
    rgba[..., 3] = np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgba, 'RGBA').save(out, 'PNG')
    af = rgba[..., 3].astype(np.float64) / 255.0
    st = alpha_stats(af)
    print(f'[texture repli] {out} ({W}x{H} RGBA, graine {SEED}, scale {args.scale})')
    print(f"  alpha min={st['min']:.6f} ({int(rgba[..., 3].min())}/255) "
          f"max={st['max']:.6f} ({int(rgba[..., 3].max())}/255) "
          f"moyen={st['mean']:.6f} % > 0.25 = {st['pct_gt_025']:.3f} %")

    # --- 2) simulation du shader (miroir numpy) ---
    times = [float(x) for x in args.times.split(',') if x.strip()]
    bw = args.board_w
    bh = round(bw * H / W)
    sims = []
    for t in times:
        rgb, alpha_t = simulate_shader_frame(t, bw, bh)
        st_t = alpha_stats(alpha_t)
        sims.append((t, rgb, alpha_t, st_t))
        print(f'[shader sim] t={t:g}s ({bw}x{bh}) alpha min={st_t["min"]:.4f} '
              f'max={st_t["max"]:.4f} moyen={st_t["mean"]:.5f} '
              f'% > 0.25 = {st_t["pct_gt_025"]:.3f} %')
    for i in range(1, len(sims)):
        d = np.abs(sims[i][2] - sims[i - 1][2])
        print(f'[mouvement] |alpha(t={sims[i][0]:g}) - alpha(t={sims[i - 1][0]:g})| '
              f'moyen={float(d.mean()):.5f} max={float(d.max()):.4f}')

    # --- 3) planche 3 temps (optionnelle) ---
    if args.board:
        base_path = Path(args.base)
        base_u8 = np.asarray(Image.open(base_path).convert('RGB'), dtype=np.uint8)
        base_small = np.asarray(Image.fromarray(base_u8).resize((bw, bh), Image.LANCZOS),
                                dtype=np.uint8)
        frames, stats_list = [], []
        for t, rgb, alpha_t, st_t in sims:
            comp = compose_over_base(rgb, alpha_t, base_small)
            frames.append(Image.fromarray(comp, 'RGB'))
            stats_list.append(st_t)
        size = build_board(frames, times, stats_list, Path(args.board_out), base_path.name)
        print(f'[planche] {args.board_out} ({size[0]}x{size[1]}) — ancienne propositions intactes')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
