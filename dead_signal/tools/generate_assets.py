#!/usr/bin/env python3
"""
DEAD SIGNAL — generateur d'assets (textures, spritesheets, icônes).

Icônes et décals sont dessinés par programme avec Pillow, sans
ressource tierce. Les planches de zombies sont livrées VIDES : le jeu les peint
au chargement, à partir de ses propres images (files/scripts/zombie_painter.lua,
voir tools/zombie_sprites.py). Aucun pixel tiré du jeu n'est livré. La direction
artistique suit le brief : sombre, sale, desature, silhouettes lisibles.

Produits (dans ../files/) :
  textures/zombies/ds_zombie_normal.png   + .txt (image vide + mise en page)
  textures/zombies/ds_zombie_sprinter.png + .txt
  textures/zombies/ds_zombie_tank.png     + .txt
  textures/zombies/ds_zombie_spitter.png  + .txt
  textures/zombies/ds_zombie_exploder.png + .txt
  textures/zombies/ds_zombie_screamer.png + .txt
  textures/ui/ds_icons.png                + .txt (icônes UI rework : catégories,
                                                              santé, munitions, vague, alertes, ramassage)
  textures/effects/ds_decals.png          + .txt (sang, impacts)
  preview_zombies.png                     (contrôle local, jamais livré ; seulement
                                           si _reference est présent)
preview.png est dessinée par tools/apercu.py.

Conventions reproducees depuis le jeu (bs_actor_animations.txt) :
  - spritesheet PNG RGBA
  - fichier TXT de parsing homonyme : `sprite_id = x y largeur hauteur`,
    origine en haut a gauche
  - nommage des frames : <categorie>_<animation>_<frame>
  - frames d'acteur de l'ordre de 20x38 px (le moteur les met a l'echelle ;
    virtualHeight goon = 190)

Usage : python3 generate_assets.py
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter

# Les sprites d'acteur sont générés par le générateur top-down dédié. Ne pas
# laisser l'ancien générateur side-view écraser ces sheets lors d'une regen.
import atelier
import zombie_sprites

HERE = os.path.dirname(os.path.abspath(__file__))
FILES = os.path.join(HERE, '..', 'files')

# Palette : gris froid, vert maladie discret, brun sale, noir bleute.
# Sang rouge brun tres sombre, jamais rouge vif.
PALETTE = {
    'skin_normal': (122, 130, 118),      # gris-vert delave
    'skin_sprinter': (140, 146, 138),    # plus clair (silhouette fine lisible)
    'skin_tank': (96, 110, 92),          # verdatre plus visible
    'cloth_normal': (74, 78, 72),        # vêtements gris-vert dechires
    'cloth_sprinter': (48, 50, 54),      # vêtements sombres
    'cloth_tank': (58, 64, 56),          # tissus tendus sombres
    'blood': (74, 26, 22),               # rouge brun tres sombre
    'blood_dark': (52, 20, 18),
    'bone': (176, 172, 158),
    'outline': (18, 20, 24),             # noir bleute
    'ui_ivory': (214, 206, 188),         # ivoire sale
    'ui_grey': (128, 130, 128),
    'ui_alert': (140, 32, 28),           # seule couleur d'alerte : rouge sombre
    'bg_dark': (24, 28, 32),
    # --- teintes UI (rework icônes) : ivoire désaturé lysible, contours fins ---
    'ui_bone': (202, 194, 174),      # corps d'icône — contraste élevé sur fond sombre
    'ui_bone_dim': (162, 154, 136),  # ivoire assombri — secondaire
    'ui_ash': (128, 126, 118),       # gris cendre — détails tertiaires
    'ui_steel': (120, 128, 134),     # gris bleuté — métal (pointes)
    'ui_charcoal': (24, 28, 32),     # contour fin / accents sombres
    'ui_rust': (154, 56, 42),        # rouge désaturé — accent (jamais porteur seul)
    'ui_rust_dark': (100, 38, 32),   # rouge brun sombre — sang / usure
}


# ---------------------------------------------------------------------------
# Dessin des zombies (pixel art programmatique, vue de dessus/3-4 comme IV2)
# ---------------------------------------------------------------------------

def draw_zombie_frame(draw, cx, ground_y, w, h, category, anim, frame, rng):
    """Dessine une frame de zombie centree en cx, pieds a ground_y."""
    p = PALETTE
    if category == 'normal':
        skin, cloth = p['skin_normal'], p['cloth_normal']
        body_w, head_r = w * 0.42, w * 0.16
        hunch = 3
    elif category == 'sprinter':
        skin, cloth = p['skin_sprinter'], p['cloth_sprinter']
        body_w, head_r = w * 0.30, w * 0.13
        hunch = 6  # silhouette penchee
    else:  # tank
        skin, cloth = p['skin_tank'], p['cloth_tank']
        body_w, head_r = w * 0.62, w * 0.20
        hunch = 1

    outline = p['outline']
    top = ground_y - h

    # variation de teinte legere par frame (variation par instance cote moteur)
    tint = rng.randint(-6, 6)
    skin = tuple(max(0, min(255, c + tint)) for c in skin)

    # --- jambes (demarche irreguliere pour normal, pas lourds pour tank) ---
    leg_phase = math.sin(frame * 1.7 + (0 if category != 'sprinter' else 1.2))
    leg_spread = body_w * 0.28
    leg_len = h * 0.34
    for side in (-1, 1):
        phase = leg_phase * side
        if anim == 'walk':
            foot_dx = phase * leg_spread * 0.8
            foot_lift = max(0, phase) * h * 0.06
        elif anim == 'attack':
            foot_dx = side * leg_spread * 0.5
            foot_lift = 0
        else:
            foot_dx = side * leg_spread * 0.3
            foot_lift = 0
        hip_x = cx + side * leg_spread * 0.5
        foot_x = hip_x + foot_dx
        foot_y = ground_y - foot_lift
        draw.line([(hip_x, ground_y - leg_len), (foot_x, foot_y)],
                  fill=cloth, width=max(2, int(w * 0.09)))

    # --- torse (voûtu) ---
    torso_top = top + head_r * 2 + hunch
    torso_bot = ground_y - leg_len + 2
    lean = hunch if anim != 'attack' else hunch - 2
    draw.polygon([
        (cx - body_w / 2 + lean, torso_top),
        (cx + body_w / 2 + lean, torso_top),
        (cx + body_w / 2 - lean * 0.5, torso_bot),
        (cx - body_w / 2 - lean * 0.5, torso_bot),
    ], fill=cloth, outline=outline)

    # plaies / sang sur le torse
    if category == 'tank' or (category == 'sprinter' and frame % 2 == 0):
        for _ in range(2 if category == 'tank' else 1):
            bx = cx + rng.randint(-int(body_w / 3), int(body_w / 3))
            by = rng.randint(int(torso_top) + 2, int(torso_bot) - 2)
            r = rng.randint(1, 3 if category == 'tank' else 2)
            draw.ellipse([bx - r, by - r, bx + r, by + r], fill=p['blood'])

    # --- bras (tendus vers l'avant en attaque) ---
    arm_len = h * 0.30
    shoulder_y = torso_top + 2
    for side in (-1, 1):
        sx = cx + side * body_w * 0.45 + lean
        if anim == 'attack':
            # bras tendus vers le haut de l'image (direction de marche)
            ex = sx + side * 2
            ey = shoulder_y - arm_len * (0.7 + 0.3 * math.sin(frame * 2.1))
        elif anim == 'walk':
            swing = math.sin(frame * 1.7 + side) * arm_len * 0.4
            ex = sx + swing
            ey = shoulder_y + arm_len * 0.8
        elif anim == 'death':
            ex = sx + side * arm_len * 0.6
            ey = shoulder_y + arm_len * (0.3 + frame * 0.2)
        else:
            ex = sx + side * 2
            ey = shoulder_y + arm_len * 0.9
        draw.line([(sx, shoulder_y), (ex, ey)], fill=skin,
                  width=max(2, int(w * 0.07)))
        # main
        draw.ellipse([ex - 2, ey - 2, ex + 2, ey + 2], fill=skin)

    # --- tete ---
    head_cx = cx + lean
    head_cy = top + head_r + (2 if anim == 'death' else 0)
    if anim == 'death':
        # la tete bascule au sol au fil des frames
        head_cy = top + head_r + frame * h * 0.12
        head_cx = cx + lean + frame * w * 0.10
    draw.ellipse([head_cx - head_r, head_cy - head_r,
                  head_cx + head_r, head_cy + head_r],
                 fill=skin, outline=outline)
    # mâchoire / bouche sanglante
    draw.arc([head_cx - head_r * 0.6, head_cy,
              head_cx + head_r * 0.6, head_cy + head_r * 0.8],
             20, 160, fill=p['blood_dark'], width=1)

    # --- etats speciaux ---
    if anim == 'hit':
        # flash d'impact : clair sur le torse
        draw.rectangle([cx - body_w / 2, torso_top,
                        cx + body_w / 2, torso_top + 3],
                       fill=(200, 190, 170))
    if anim == 'death' and frame >= 3:
        # flaque de sang sous le corps
        draw.ellipse([cx - body_w, ground_y - 3,
                      cx + body_w, ground_y + 3], fill=p['blood_dark'])


ANIMS = {
    'idle': 2,
    'walk': 4,
    'attack': 3,
    'hit': 1,
    'death': 4,
}

ZOMBIE_SPECS = {
    'normal': {'w': 26, 'h': 50},
    'sprinter': {'w': 22, 'h': 52},
    'tank': {'w': 40, 'h': 58},
}


def generate_zombie_spritesheet_legacy(category, out_png, out_txt):
    spec = ZOMBIE_SPECS[category]
    fw, fh = spec['w'], spec['h']
    pad = 2  # pixel de garde entre frames
    frames = []
    for anim, count in ANIMS.items():
        for f in range(1, count + 1):
            frames.append((anim, f))
    cols = 8
    rows = math.ceil(len(frames) / cols)
    cell_w, cell_h = fw + pad, fh + pad
    img = Image.new('RGBA', (cols * cell_w, rows * cell_h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    rng = random.Random(hash(category) & 0xFFFF)
    lines = []
    for i, (anim, f) in enumerate(frames):
        col = i % cols
        row = i // cols
        x0 = col * cell_w + pad // 2
        y0 = row * cell_h + pad // 2
        # dessine dans une sous-image puis colle (pour gerer le depassement)
        frame_img = Image.new('RGBA', (fw, fh), (0, 0, 0, 0))
        fdraw = ImageDraw.Draw(frame_img)
        draw_zombie_frame(fdraw, fw // 2, fh - 1, fw, fh, category, anim, f, rng)
        img.paste(frame_img, (x0, y0), frame_img)
        sprite_id = f'ds_{category}_{anim}_{f}'
        lines.append(f'{sprite_id} = {x0} {y0} {fw} {fh}')
    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    img.save(out_png)
    with open(out_txt, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')
    print(f'  {os.path.basename(out_png)} : {img.size[0]}x{img.size[1]}, '
          f'{len(frames)} frames, {len(lines)} entrees parsing')


# ---------------------------------------------------------------------------
# Icônes UI (rework) — catégories zombie, santé, munitions, vague, alertes, ramassage
# ---------------------------------------------------------------------------

# --- Icônes UI (rework) : corps ivoire désaturé lysible, silhouettes distinctes,
# --- contour fin charbon, usure légère, alpha binaire, contenu recentré (ancres stables).
# Hiérarchie : santé / munitions / vague / alertes / ramassage + catégories de zombies.
# Différenciation par la FORME (jamais par la couleur seule) : les trois icônes de
# catégorie zombie partagent la même teinte ivoire et ne se distinguent que par leur
# silhouette (buste droit / coureur penché + lignes de vitesse / brute très large).

_UI_ICON_SIZE = 32


def _ui_shade(c, f):
    """Assombrit une teinte RGB (facteur f<1) pour l'usure/l'ombrage."""
    return tuple(int(v * f) for v in c)


def _center_icon(img, size):
    """Recentre le contenu (bounding-box) au centre du canvas — ancres stables."""
    bbox = img.getbbox()
    if bbox is None:
        return img
    cw, ch = bbox[2] - bbox[0], bbox[3] - bbox[1]
    crop = img.crop(bbox)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(crop, ((size - cw) // 2, (size - ch) // 2), crop)
    return out


def _draw_ui_health(d, rng):
    p = PALETTE
    BONE, CHAR, ASH = p['ui_bone'], p['ui_charcoal'], p['ui_ash']
    cx, cy, r = 16, 16, 13
    pts = [(cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a)))
           for a in range(0, 360, 60)]
    d.polygon(pts, outline=ASH)                      # fin anneau hexagonal
    d.rectangle([12, 6, 19, 25], fill=CHAR)          # contour croix
    d.rectangle([6, 12, 25, 19], fill=CHAR)
    d.rectangle([13, 7, 18, 24], fill=BONE)          # croix ivoire
    d.rectangle([7, 13, 24, 18], fill=BONE)
    d.point((14, 22), fill=_ui_shade(BONE, 0.62))    # usure
    d.point((22, 15), fill=_ui_shade(BONE, 0.62))


def _draw_ui_ammo(d, rng):
    p = PALETTE
    BONE, CHAR = p['ui_bone'], p['ui_charcoal']
    STEEL, BONE_DIM = p['ui_steel'], p['ui_bone_dim']
    for bx in (9, 16, 23):                           # trois cartouches
        d.rectangle([bx - 3, 11, bx + 3, 25], fill=CHAR)
        d.rectangle([bx - 2, 12, bx + 2, 24], fill=BONE)
        d.polygon([(bx - 3, 11), (bx + 3, 11), (bx, 5)], fill=CHAR)
        d.polygon([(bx - 2, 11), (bx + 2, 11), (bx, 7)], fill=STEEL)
        d.rectangle([bx - 3, 24, bx + 3, 26], fill=BONE_DIM)
    d.point((8, 20), fill=_ui_shade(BONE, 0.6))
    d.point((24, 16), fill=_ui_shade(BONE, 0.6))


def _draw_ui_wave(d, rng):
    p = PALETTE
    BONE, BONE_DIM = p['ui_bone'], p['ui_bone_dim']
    cx, cy = 16, 22                                  # « signal » : source + arcs
    d.ellipse([cx - 2, cy - 2, cx + 2, cy + 2], fill=BONE)
    for r, col in ((6, BONE), (10, BONE), (14, BONE_DIM)):
        d.arc([cx - r, cy - r, cx + r, cy + r], 200, 340, fill=col, width=3)
    d.point((cx - 13, cy - 5), fill=_ui_shade(BONE_DIM, 0.6))


def _draw_ui_alert(d, rng):
    p = PALETTE
    BONE, CHAR, RUST_DARK = p['ui_bone'], p['ui_charcoal'], p['ui_rust_dark']
    d.polygon([(16, 4), (3, 27), (29, 27)], fill=CHAR)   # triangle ivoire plein
    d.polygon([(16, 6), (5, 26), (27, 26)], fill=BONE)   # (lisible sur fond sombre)
    d.rectangle([15, 12, 17, 19], fill=RUST_DARK)        # « ! » rouge sombre :
    d.ellipse([14, 21, 18, 25], fill=RUST_DARK)          # la FORME porte l'alerte


def _draw_ui_drop(d, rng):
    p = PALETTE
    BONE, CHAR, ASH = p['ui_bone'], p['ui_charcoal'], p['ui_ash']
    BONE_DIM = p['ui_bone_dim']
    d.pieslice([5, 4, 27, 20], 180, 360, fill=CHAR)      # parachute (dôme)
    d.pieslice([6, 5, 26, 19], 180, 360, fill=BONE)
    d.line([(8, 12), (24, 12)], fill=BONE_DIM, width=1)  # ombre basse canopée
    d.line([(7, 12), (11, 19)], fill=ASH, width=1)       # suspentes
    d.line([(25, 12), (21, 19)], fill=ASH, width=1)
    d.line([(16, 13), (16, 19)], fill=ASH, width=1)
    d.rectangle([9, 18, 23, 28], fill=CHAR)              # caisson à croisillons
    d.rectangle([10, 19, 22, 27], fill=BONE)
    d.line([(16, 19), (16, 27)], fill=ASH, width=1)
    d.line([(10, 23), (22, 23)], fill=ASH, width=1)
    d.point((12, 26), fill=_ui_shade(BONE, 0.6))


def _draw_ui_skull(d, rng):
    p = PALETTE
    BONE, CHAR, ASH = p['ui_bone'], p['ui_charcoal'], p['ui_ash']
    d.ellipse([6, 4, 26, 22], fill=CHAR)                 # crâne ivoire contrasté
    d.ellipse([7, 5, 25, 21], fill=BONE)
    d.rectangle([10, 19, 22, 27], fill=CHAR)
    d.rectangle([11, 19, 21, 26], fill=BONE)
    d.ellipse([10, 10, 15, 15], fill=CHAR)               # yeux
    d.ellipse([17, 10, 22, 15], fill=CHAR)
    d.polygon([(16, 15), (14, 19), (18, 19)], fill=CHAR)  # nez
    for tx in (13, 16, 19):                              # dents
        d.line([(tx, 22), (tx, 26)], fill=ASH, width=1)
    d.point((9, 8), fill=_ui_shade(BONE, 0.62))


def _draw_ui_normal(d, rng):
    p = PALETTE
    BONE, CHAR, BONE_DIM = p['ui_bone'], p['ui_charcoal'], p['ui_bone_dim']
    d.ellipse([11, 5, 21, 15], fill=CHAR)                # buste DROIT symétrique
    d.ellipse([12, 6, 20, 14], fill=BONE)
    d.polygon([(9, 27), (23, 27), (21, 16), (11, 16)], fill=CHAR)
    d.polygon([(10, 26), (22, 26), (20, 17), (12, 17)], fill=BONE)
    d.point((14, 10), fill=CHAR)                         # yeux
    d.point((18, 10), fill=CHAR)
    d.line([(13, 20), (19, 20)], fill=BONE_DIM, width=1)  # pli (usure)
    d.point((13, 24), fill=_ui_shade(BONE, 0.62))


def _draw_ui_sprinter(d, rng):
    p = PALETTE
    BONE, CHAR, ASH = p['ui_bone'], p['ui_charcoal'], p['ui_ash']
    BONE_DIM = p['ui_bone_dim']
    for ly in (11, 15, 19):                              # lignes de vitesse
        d.line([(3, ly), (9, ly)], fill=ASH, width=1)
    d.ellipse([16, 5, 24, 13], fill=CHAR)                # tête penchée en avant
    d.ellipse([17, 6, 23, 12], fill=BONE)
    d.polygon([(13, 26), (19, 26), (22, 14), (17, 13)], fill=CHAR)  # buste diagonal
    d.polygon([(14, 25), (18, 25), (21, 15), (18, 14)], fill=BONE)
    d.line([(15, 25), (12, 29)], fill=BONE_DIM, width=2)  # jambe d'appui
    d.point((19, 9), fill=CHAR)


def _draw_ui_tank(d, rng):
    p = PALETTE
    BONE, CHAR, BONE_DIM = p['ui_bone'], p['ui_charcoal'], p['ui_bone_dim']
    RUST_DARK = p['ui_rust_dark']
    d.ellipse([12, 4, 20, 12], fill=CHAR)                # petite tête
    d.ellipse([13, 5, 19, 11], fill=BONE)
    d.polygon([(3, 28), (29, 28), (26, 14), (6, 14)], fill=CHAR)   # torse TRÈS large
    d.polygon([(4, 27), (28, 27), (25, 15), (7, 15)], fill=BONE)
    d.polygon([(6, 15), (3, 9), (9, 14)], fill=CHAR)     # spikes d'épaules
    d.polygon([(26, 15), (29, 9), (23, 14)], fill=CHAR)
    d.line([(14, 9), (18, 9)], fill=RUST_DARK, width=1)  # gueule (accent parcimonieux)
    d.line([(9, 22), (23, 22)], fill=BONE_DIM, width=1)  # pli pectoral (usure)
    d.point((10, 25), fill=_ui_shade(BONE, 0.6))
    d.point((22, 19), fill=_ui_shade(BONE, 0.6))


_UI_ICONS = [
    ('icon_normal',   _draw_ui_normal),
    ('icon_sprinter', _draw_ui_sprinter),
    ('icon_tank',     _draw_ui_tank),
    ('icon_alert',    _draw_ui_alert),
    ('icon_ammo',     _draw_ui_ammo),
    ('icon_skull',    _draw_ui_skull),
    ('icon_wave',     _draw_ui_wave),
    ('icon_drop',     _draw_ui_drop),
    ('icon_health',   _draw_ui_health),
]


def generate_icons(out_png, out_txt):
    size = _UI_ICON_SIZE
    pad = 2
    cols = 4
    rows = math.ceil(len(_UI_ICONS) / cols)
    img = Image.new('RGBA', (cols * (size + pad), rows * (size + pad)), (0, 0, 0, 0))
    lines = []
    for i, (name, fn) in enumerate(_UI_ICONS):
        col, row = i % cols, i // cols
        x0 = col * (size + pad) + pad // 2
        y0 = row * (size + pad) + pad // 2
        cell = Image.new('RGBA', (size, size), (0, 0, 0, 0))
        fn(ImageDraw.Draw(cell), random.Random(1000 + i))
        cell = _center_icon(cell, size)   # ancres stables : contenu recentré
        img.paste(cell, (x0, y0), cell)
        lines.append(f'{name} = {x0} {y0} {size} {size}')
    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    img.save(out_png)
    with open(out_txt, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')
    print(f'  {os.path.basename(out_png)} : {img.size[0]}x{img.size[1]}, '
          f'{len(_UI_ICONS)} icônes (rework UI)')


# ---------------------------------------------------------------------------
# Décals (sang, impacts)
# ---------------------------------------------------------------------------

def generate_decals(out_png, out_txt):
    size = 64
    pad = 2
    names = ['decal_blood_1', 'decal_blood_2', 'decal_blood_3',
             'decal_impact_1', 'decal_scorch_1',
             'ds_blood_green_1', 'ds_blood_green_2',
             'ds_blood_green_3', 'ds_blood_green_4']
    cols = 3
    rows = math.ceil(len(names) / cols)
    img = Image.new('RGBA', (cols * (size + pad), rows * (size + pad)), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    rng = random.Random(1234)
    p = PALETTE
    lines = []
    for i, name in enumerate(names):
        col, row = i % cols, i // cols
        x0 = col * (size + pad) + pad // 2
        y0 = row * (size + pad) + pad // 2
        cx, cy = x0 + size // 2, y0 + size // 2
        if 'blood' in name:
            # Flaque irrégulière. Les traces DS sont vert maladie très
            # désaturé ; les anciens decals conservent leur brun rouge sombre.
            green = 'green' in name
            blood = (75, 96, 55, 255) if green else p['blood'] + (255,)
            blood_dark = (45, 61, 38, 255) if green else p['blood_dark'] + (255,)
            pts = []
            n = 12
            for k in range(n):
                ang = 2 * math.pi * k / n
                r = size * (0.18 + 0.16 * rng.random())
                pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang) * 0.7))
            draw.polygon(pts, fill=blood)
            for _ in range(6):
                bx = cx + rng.randint(-20, 20)
                by = cy + rng.randint(-12, 12)
                r = rng.randint(1, 3)
                draw.ellipse([bx - r, by - r, bx + r, by + r], fill=blood_dark)
        elif 'impact' in name:
            for k in range(8):
                ang = 2 * math.pi * k / 8 + rng.random() * 0.4
                r1 = size * 0.10
                r2 = size * (0.22 + 0.1 * rng.random())
                draw.line([(cx + r1 * math.cos(ang), cy + r1 * math.sin(ang)),
                           (cx + r2 * math.cos(ang), cy + r2 * math.sin(ang))],
                          fill=p['blood'], width=2)
            draw.ellipse([cx - 4, cy - 4, cx + 4, cy + 4], fill=p['blood_dark'])
        else:  # scorch
            draw.ellipse([cx - 18, cy - 14, cx + 18, cy + 14],
                         fill=(20, 18, 16, 160))
            draw.ellipse([cx - 10, cy - 8, cx + 10, cy + 8], fill=(12, 10, 10, 200))
        lines.append(f'{name} = {x0} {y0} {size} {size}')
    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    img.save(out_png)
    with open(out_txt, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')
    print(f'  {os.path.basename(out_png)} : {img.size[0]}x{img.size[1]}, '
          f'{len(names)} décals')


# ---------------------------------------------------------------------------
# Image d'aperçu (preview) 512x512
# ---------------------------------------------------------------------------

def generate_preview_legacy(out_png, size=512):
    img = Image.new('RGBA', (size, size), PALETTE['bg_dark'] + (255,))
    draw = ImageDraw.Draw(img)
    p = PALETTE
    rng = random.Random(7)
    # sol sale :
    for _ in range(400):
        x, y = rng.randint(0, size), rng.randint(0, size)
        c = rng.randint(-8, 8)
        base = p['bg_dark']
        draw.point((x, y), fill=tuple(max(0, min(255, v + c)) for v in base) + (255,))
    # trois silhouettes de zombies (normal, sprinter, tank) :
    specs = [('normal', 150, 300), ('sprinter', 256, 290), ('tank', 370, 310)]
    for cat, cx, gy in specs:
        spec = ZOMBIE_SPECS[cat]
        scale = 3 if cat != 'tank' else 2.6
        fw, fh = int(spec['w'] * scale), int(spec['h'] * scale)
        frame_img = Image.new('RGBA', (fw, fh), (0, 0, 0, 0))
        fdraw = ImageDraw.Draw(frame_img)
        draw_zombie_frame(fdraw, fw // 2, fh - 1, fw, fh, cat, 'walk', 1, rng)
        img.paste(frame_img, (cx - fw // 2, gy - fh), frame_img)
    # titre :
    draw.rectangle([0, 40, size, 110], fill=(10, 12, 16, 220))
    try:
        from PIL import ImageFont
        font_big = ImageFont.truetype(
            '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 44)
        font_small = ImageFont.truetype(
            '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 22)
    except Exception:
        font_big = font_small = None
    draw.text((size // 2, 62), 'DEAD SIGNAL', fill=p['ui_ivory'],
              anchor='ma', font=font_big)
    draw.text((size // 2, 118), 'QUARANTAINE', fill=p['ui_alert'],
              anchor='ma', font=font_small)
    draw.text((size // 2, size - 40), 'survivez aux vagues infinies',
              fill=p['ui_grey'], anchor='ma', font=font_small)
    vig = Image.new('L', (size, size), 0)
    vdraw = ImageDraw.Draw(vig)
    vdraw.ellipse([-size * 0.25, -size * 0.25, size * 1.25, size * 1.25], fill=255)
    vig = vig.filter(ImageFilter.GaussianBlur(60))
    black = Image.new('RGBA', (size, size), (0, 0, 0, 255))
    img = Image.composite(img, black, vig)
    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    img.convert('RGB').save(out_png)
    print(f'  {os.path.basename(out_png)} : {size}x{size} (apercu)')


def main():
    print('== DEAD SIGNAL — generation des assets ==')
    zombie_sprites.generate_all_zombies(files_dir=FILES)
    # Les décals, le sang olive et les effets d'explosion sont désormais générés
    # par zombie_sprites.generate_effects. Ne plus appeler generate_decals ci-dessous :
    # l'ancienne fonction réécrirait les nouveaux assets avec l'ancien art.
    zombie_sprites.generate_effects(files_dir=FILES)
    if atelier.disponible():
        zombie_sprites.generate_contact_sheet(zombie_sprites.DEFAULT_PREVIEW)
    generate_icons(os.path.join(FILES, 'textures', 'ui', 'ds_icons.png'),
                   os.path.join(FILES, 'textures', 'ui', 'ds_icons.txt'))
    print('== assets generes ==')


if __name__ == '__main__':
    main()
