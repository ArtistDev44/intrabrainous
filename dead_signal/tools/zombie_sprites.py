#!/usr/bin/env python3
"""DEAD SIGNAL — planches de zombies : mise en page, mesures et aperçus.

QUI DESSINE
-----------
Pas ce fichier. Les zombies sont peints DANS LE JEU, au chargement, par
files/scripts/zombie_painter.lua, à partir des images `player_*` et `bandit1_*`
installées chez le joueur. Le Lua est la seule vérité ; ici on le fait tourner hors
du jeu (atelier.py : même code, vrai LuaJIT) pour regarder et mesurer le résultat.

DROITS
------
Rien de livré ne vient du jeu : les ds_zombie_*.png du mod sont entièrement
transparents et les .txt ne contiennent que des noms et des rectangles. Les images
peintes (painted(), planches de contrôle) dérivent, elles, des sprites du jeu : elles
restent sur cette machine et ne se distribuent pas, comme _reference.

CE QUE FAIT CET OUTIL
---------------------
  - ds_zombie_<classe>.{png,txt} : planche vide et mise en page (sans _reference) ;
  - planches de contrôle et mesures de lisibilité (avec _reference) ;
  - ds_decals et ds_explosion, dessins ORIGINAUX, seulement avec --with-effects.

CONTRAT (consommé par zombie_types.lua et validate_assets.py)
-------------------------------------------------------------
  - IDs ds_zombie_<classe>_<groupe>_<n>, dans l'ordre de GROUPS, relu dans
    files/scripts/zombie_painter_data.lua ; format « id = x y w h », UTF-8 LF.
  - Dimensions de CHAQUE image = celles de l'image source du jeu.
  - safeAnimations ne retient une animation que si TOUTES ses images existent : la
    couverture unarmed_* et legs_* est complète.
  - ANCRAGE : engine/anim.lua calculateOriginOffset fige originOff = (w/2+ox, h/2+oy)
    UNE FOIS depuis l'image du jeu ; les variations ne le recalculent jamais. Mêmes
    dimensions et corps au même endroit : l'ancre reste juste. FRAME_OFFSETS vient des
    dumps (_reference/api_dump/game/actor_unarmed.lua.txt, actor_deaths.lua.txt,
    player/animations/animations.lua.txt, context.lua.txt).
"""
from __future__ import annotations

import argparse
import math
import random
import re
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path
from typing import Sequence

import numpy as np
from PIL import Image, ImageDraw

import atelier

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent.parent
DEFAULT_FILES = HERE.parent / 'files'
PAINTER_DATA = DEFAULT_FILES / 'scripts' / 'zombie_painter_data.lua'
DEFAULT_REFERENCE = atelier.PLANCHES / 'bs_actor_animations.txt'
DEFAULT_PREVIEW = HERE.parent / 'preview_zombies.png'
DEFAULT_DIAG = PROJECT / 'diagnostics' / 'zombie_art_vanilla'

TAU = math.tau

CATEGORIES = ('normal', 'sprinter', 'tank', 'spitter',
              'exploder', 'screamer')          # crawler : pas de planche
FUNGUS_SHEETS = tuple(f'{c}_f{n}' for n in (2, 3) for c in
                      ('normal', 'sprinter', 'tank', 'spitter', 'exploder', 'screamer', 'soldier'))
BOSSES = tuple('boss_' + n for n in ('boucher', 'couveuse', 'sonneur', 'blinde',
                                     'ecorche', 'goule', 'brumeux'))


# ---------------------------------------------------------------------------
# Liste des images : lue dans les données du peintre, jamais recopiée ici
# ---------------------------------------------------------------------------

def _read_groups() -> tuple[tuple[str, str, tuple[tuple[int, int], ...]], ...]:
    """(groupe, préfixe de l'image source, dimensions), dans l'ordre de la planche."""
    text = PAINTER_DATA.read_text(encoding='utf-8')
    block = text[text.index('data.GROUPS = {'):]
    block = block[:block.index('\n}\n')]
    return tuple(
        (name, prefix, tuple((int(w), int(h)) for w, h in re.findall(r'(\d+)x(\d+)', dims)))
        for name, prefix, dims in re.findall(
            r"\{ '(\w+)', '(\w+)',((?:\s*(?:\.\.)?\s*'[^']*')+) \}", block))


def _read_poses() -> tuple[tuple[str, int, int, int], ...]:
    """data.POSES : (groupe, largeur, hauteur, nombre), après les images du jeu."""
    text = PAINTER_DATA.read_text(encoding='utf-8')
    block = text[text.index('data.POSES = {'):]
    block = block[:block.index('\n}\n')]
    return tuple((name, int(w), int(h), int(n))
                 for name, w, h, n in re.findall(r"\{ '(\w+)', '(\d+)x(\d+)', (\d+) \}", block))


POSES = _read_poses()
_GROUPS = _read_groups()
GROUPS = tuple((name, len(dims)) for name, _prefix, dims in _GROUPS)
SOURCE_PREFIX = {name: prefix for name, prefix, _dims in _GROUPS}
VANILLA_FRAME_DIMS = {name: dict(enumerate(dims, 1)) for name, _prefix, dims in _GROUPS}
# Gestes subis (chute, étranglement, assis, réveil, corps porté). Leur ancre est fixée
# par le moteur et peut tomber HORS de l'image (receive_choke : 12 px derrière la
# victime) : seules les dimensions sont vérifiables.
GESTURE_GROUPS = tuple(name for name, prefix, _dims in _GROUPS if prefix == 'bandit1_')
# Debout, en marche, en course : bras de la classe à la place de ceux du jeu.
STANDING_GROUPS = ('unarmed_idle', 'unarmed_walk', 'unarmed_run')

# ---------------------------------------------------------------------------
# FRAME_OFFSETS : originOffset vanilla (ox, oy) par frame, EXTRAITS des dumps
# bytecode du jeu (voir docstring « ANCRAGE »). Frames absentes = (0, 0)
# (défaut moteur). L'ancre dans le canvas dérivé = (w/2+ox, h/2+oy).
# ---------------------------------------------------------------------------
FRAME_OFFSETS = {
    'unarmed_idle': {},
    'unarmed_walk': {},
    'unarmed_run': {},
    'legs_walk': {},
    'unarmed_interact': {1: (0, 0), 2: (0, 0), 3: (-0.5, 0), 4: (-0.5, 3),
                         5: (-0.5, 6.5), 6: (-0.5, 8.5), 7: (-0.5, 8.5),
                         8: (-0.5, 2.5), 9: (0, -0.5), 10: (0, 0)},
    'unarmed_take_item': {1: (0, 0), 2: (0, 0), 3: (-0.5, 3), 4: (-0.5, 8),
                          5: (-0.5, 7), 6: (-0.5, 0.5), 7: (-0.5, -1.5),
                          8: (-0.5, -0.5), 9: (0, -0.5), 10: (0, 0)},
    'unarmed_melee': {1: (0.5, 10), 2: (0.5, 10), 3: (1.5, 5.5), 4: (2, 5),
                      5: (-0.5, 10), 6: (-0.5, 10), 7: (-1.5, 5.5), 8: (-2, 5)},
    'legs_kick': {1: (0, 0), 2: (0, 1), 3: (0, 0.5), 4: (1.5, 7.5),
                  5: (1.5, 6), 6: (0.5, 2.5), 7: (0, 1), 8: (0, 0)},
    'legs_finish_off': {1: (0, 0), 2: (0, 2), 3: (0, 2.5), 4: (0, 0.5),
                        5: (0, 1.5), 6: (0, 1), 7: (0, -0.5), 8: (0, 0),
                        9: (0, 0), 10: (0, 0)},
    'death_1': {5: (0, 1.5), 6: (0, -1), 7: (0, -1), 8: (0, -0.5), 9: (0, 0),
                10: (0, -0.5), 11: (0, 1), 12: (0, 0), 13: (0, 1),
                14: (1, 2), 15: (0.5, 2)},
    'death_2': {2: (0, -8), 3: (2, -9.5), 4: (1.5, -10), 5: (3, -13),
                6: (3, -16.5), 7: (3, -14), 8: (-0.5, -1), 9: (-1, -2),
                10: (-1, -1), 11: (-1, -1.5), 12: (-1, -1.5), 13: (-1, -1.5)},
    'death_3': {3: (0.5, -2), 4: (0, -3), 5: (-3, -3.5), 6: (-1.5, -3.5),
                7: (-1, -4), 8: (-1, -4)},
    'death_4': {5: (1, 4), 6: (0, -1), 7: (0, -1), 8: (0, -1), 9: (0, -0.5),
                10: (0, 1), 11: (0, 2), 12: (0, 5), 13: (-1, 6),
                14: (-1, 6), 15: (-1, 6), 16: (-1, 6)},
}

# ---------------------------------------------------------------------------
# Palette des effets (ds_decals, ds_explosion). Celle des zombies est dans le Lua.
# ---------------------------------------------------------------------------
OUTLINE = (13, 16, 18, 255)
BLOOD_FRESH = (88, 172, 36, 255)   # sang de zombie : vert franc
BLOOD_DARK = (38, 90, 24, 255)     # vert épais (cœur de plaie/flaque)
BLOOD_BROWN = (66, 128, 30, 255)   # vert qui sèche
BLOOD_RUST = (52, 106, 32, 255)    # bord des flaques
BLOOD_LIGHT = (140, 220, 56, 255)  # reflets
BONE = (138, 132, 112, 255)       # os apparent, désaturé
CLAW = (126, 120, 100, 255)       # griffes d'os ASSOMBRIES (lisibles, pas blanches)
SMOKE = (38, 42, 40, 255)          # poussière d'explosion
SMOKE_DARK = (26, 30, 28, 255)
HUMAN_BLOOD = (74, 42, 34, 255)    # sang brun-rouge des decals "decal_blood_*"
HUMAN_BLOOD_DARK = (48, 28, 24, 255)


# ---------------------------------------------------------------------------
# Specs des images (API attendue par validate_assets.py ; marche sans _reference)
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class FrameSpec:
    suffix: str                 # ex. 'unarmed_walk_4'
    category: str
    group: str                  # ex. 'unarmed_walk'
    index: int                  # 1..N
    width: int                  # = dimensions de l'image source
    height: int
    anchor_x: float             # ancre du moteur dans l'image : w/2 + ox
    anchor_y: float             # h/2 + oy

    @property
    def sprite_id(self) -> str:
        return f'ds_zombie_{self.category}_{self.suffix}'

    @property
    def reference_id(self) -> str:
        return SOURCE_PREFIX[self.group] + self.suffix

    @property
    def anchor_in_frame(self) -> bool:
        """Faux pour les gestes subis : le moteur décale la victime hors de
        l'image, l'ancre calculée ici ne veut donc rien dire."""
        return self.group not in GESTURE_GROUPS


def frame_offset(group: str, index: int) -> tuple[float, float]:
    """originOffset vanilla (ox, oy) ; (0, 0) par défaut moteur."""
    return FRAME_OFFSETS.get(group, {}).get(index, (0.0, 0.0))


def make_specs(category: str) -> list[FrameSpec]:
    """Une spec par image, dans l'ordre de la planche."""
    specs: list[FrameSpec] = []
    for group, dims in VANILLA_FRAME_DIMS.items():
        for index, (w, h) in dims.items():
            ox, oy = frame_offset(group, index)
            specs.append(FrameSpec(
                suffix=f'{group}_{index}', category=category, group=group, index=index,
                width=w, height=h, anchor_x=w / 2.0 + ox, anchor_y=h / 2.0 + oy))
    for group, w, h, count in POSES:       # composées par le peintre, ancre au centre
        for index in range(1, count + 1):
            specs.append(FrameSpec(
                suffix=f'{group}_{index}', category=category, group=group, index=index,
                width=w, height=h, anchor_x=w / 2.0, anchor_y=h / 2.0))
    return specs


def read_rects(path: Path) -> dict[str, tuple[int, int, int, int]]:
    """Lit une mise en page, la nôtre ou celle du jeu : {id: (x, y, w, h)}."""
    rects = {}
    for line in Path(path).read_text(encoding='utf-8', errors='replace').splitlines():
        m = re.match(r'(.+?) = (-?\d+) (-?\d+) (\d+) (\d+)\s*$', line)
        if m:
            rects[m.group(1)] = tuple(int(v) for v in m.groups()[1:])
    return rects


# ---------------------------------------------------------------------------
# Peinture, par le Lua du mod
# ---------------------------------------------------------------------------
_LUA_PAINT = r'''
local pixels, painter = require('scripts/pixels'), require('scripts/zombie_painter')
local data = require('scripts/zombie_painter_data')
local quads, sheet = cadres(data.SHEET), pixels.gameSheet(api, data.SHEET)
local started = os.clock()
local sources = painter.prepare(function(frame)
	local q = quads[frame.source]
	return pixels.crop(api, sheet, q.x, q.y, q.w, q.h)
end)
local frames, sheets = painter.frames(), {}
for _, category in ipairs(painter.CATEGORIES) do sheets[category] = painter.paint(sources, category) end
print('temps', os.clock() - started)
for category, bytes in pairs(sheets) do rendre(category, frames.w, frames.h, bytes) end
for name, c in pairs(painter.COLORS) do print('couleur', name, unpack(c)) end
for name, c in pairs(data.BLOOD) do print('sang', name, unpack(c)) end
for color, source in pairs(sources.unknown) do print('inconnue', source, color) end
for i, frame in ipairs(frames) do
	local head = sources[i] and sources[i].head
	if head then print('tete', frame.name, head[1], head[2]) end
end
local function recolor(category, matter, c, label)
	local out = painter.recolor(c, category, matter)
	print('teinte', category, label or matter, c[1], c[2], c[3], out[1], out[2], out[3])
end
for _, category in ipairs(painter.CATEGORIES) do
	for _, classes in ipairs({ data.SOURCE_CLASSES, data.GESTURE_CLASSES }) do
		for matter, colors in pairs(classes) do
			for _, c in ipairs(colors) do recolor(category, matter, c) end
		end
	end
	for _, ink in ipairs({ 'H', 'L' }) do recolor(category, 'shirt', data.HEAD_INK[ink], 'hair') end
end
'''


@dataclass(frozen=True)
class Painted:
    """Résultat du peintre Lua sur les images du jeu extraites localement."""
    sheets: dict        # classe -> planche RVBA (Image)
    colors: dict        # nom (BONE_BRIGHT, ACID…) -> couleur posée par une classe
    blood: frozenset    # couleurs du sang
    tint: dict          # (classe, matière, couleur du jeu) -> couleur peinte
    heads: dict         # image de geste -> centre de la tête (x, y)
    unknown: dict       # couleur du jeu absente des tables -> image où elle apparaît
    seconds: float      # temps de peinture des six planches

    def tints(self, category: str, matter: str) -> set:
        return {out for (c, m, _source), out in self.tint.items() if (c, m) == (category, matter)}


def paint() -> Painted:
    sheets, text = atelier.peindre(['bs_actor_animations'], _LUA_PAINT)
    colors, blood, tint, heads, unknown, seconds = {}, set(), {}, {}, {}, 0.0
    for line in text.splitlines():
        kind, *values = line.split('\t')
        if kind == 'temps':
            seconds = float(values[0])
        elif kind == 'couleur':
            colors[values[0]] = tuple(map(int, values[1:]))
        elif kind == 'sang':
            blood.add(tuple(map(int, values[1:])))
        elif kind == 'inconnue':
            unknown[int(values[1])] = values[0]
        elif kind == 'tete':
            heads[values[0]] = (float(values[1]), float(values[2]))
        elif kind == 'teinte':
            numbers = tuple(map(int, values[2:]))
            tint[values[0], values[1], numbers[:3]] = numbers[3:]
    return Painted(sheets, colors, frozenset(blood), tint, heads, unknown, seconds)


painted = lru_cache(maxsize=1)(paint)       # une seule peinture par programme


@lru_cache(maxsize=1)
def load_source_sheet() -> Image.Image:
    """La planche du jeu extraite localement (lecture seule)."""
    return Image.open(DEFAULT_REFERENCE.with_suffix('.png')).convert('RGBA')


# ---------------------------------------------------------------------------
# Packing Shelf (partagé sprites / effets)
# ---------------------------------------------------------------------------

def _shelf_pack(rendered: Sequence[tuple[str, Image.Image]],
                out_png: Path, out_txt: Path,
                max_width: int = 512, pad: int = 1):
    placements = []
    x = pad
    y = pad
    row_h = 0
    max_x = pad
    for name, img in rendered:
        w, h = img.size
        if x > pad and x + w + pad > max_width:
            x = pad
            y += row_h + pad
            row_h = 0
        placements.append((name, img, x, y))
        x += w + pad
        max_x = max(max_x, x)
        row_h = max(row_h, h)
    width = max_x + pad
    height = y + row_h + pad
    sheet = Image.new('RGBA', (width, height), (0, 0, 0, 0))
    lines = []
    for name, img, px, py in placements:
        sheet.paste(img, (px, py))
        lines.append(f'{name} = {px} {py} {img.size[0]} {img.size[1]}')
    out_png.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_png, optimize=True)
    out_txt.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    return sheet.size, len(lines)


# ---------------------------------------------------------------------------
# Fichiers livrés : une planche vide par classe et sa mise en page
# ---------------------------------------------------------------------------

def generate_all_zombies(files_dir: Path = DEFAULT_FILES):
    """Écrit ds_zombie_<classe>.{png,txt}. L'image est transparente : le peintre la
    remplit en jeu, à la mise en page écrite ici (la même que painter.frames())."""
    zdir = Path(files_dir) / 'textures' / 'zombies'
    # 'soldier' et les boss : des allures, pas des classes
    # les allures colonisées (painter.FUNGUS_SHEETS) : la mise en page de la classe
    for category in CATEGORIES + ('soldier', 'elder') + BOSSES + FUNGUS_SHEETS:
        cells = [(s.sprite_id.replace(f'ds_zombie_{category.split("_f")[0]}_', f'ds_zombie_{category}_'),
                  Image.new('RGBA', (s.width, s.height)))
                 for s in make_specs(category.split('_f')[0] if category in FUNGUS_SHEETS else category)]
        png = zdir / f'ds_zombie_{category}.png'
        size, count = _shelf_pack(cells, png, png.with_suffix('.txt'))
        print(f'  {png.name}: {size[0]}x{size[1]}, vide, {count} images à peindre en jeu')
    generate_soldier_corpses(files_dir)


def generate_soldier_corpses(files_dir: Path = DEFAULT_FILES):
    """Écrit world/ds_soldiers.{png,txt} : soldats morts, peints en jeu sur les cadavres
    du jeu. Même mise en page que painter.corpseFrames()."""
    dims = {name: size for name, _, sizes in _read_groups() for size in [sizes]}
    poses = [('death_1', 15), ('death_2', 13), ('death_3', 8), ('death_4', 16)]
    lines, x, height = [], 1, 0
    for camo in ('green', 'brown'):
        for group, n in poses:
            w, h = dims[group][n - 1]
            lines.append(f'ds_soldier_{camo}_{group}_{n} = {x} 1 {w} {h}')
            x, height = x + w + 1, max(height, h)
    out = Path(files_dir) / 'textures' / 'world' / 'ds_soldiers.png'
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.new('RGBA', (x, height + 2)).save(out, optimize=True)
    out.with_suffix('.txt').write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print(f'  {out.name}: {x}x{height + 2}, vide, {len(lines)} images à peindre en jeu')


# ---------------------------------------------------------------------------
# Planches de contrôle (jamais livrées : elles montrent des images peintes)
# ---------------------------------------------------------------------------

PREVIEW_FRAMES = ('unarmed_idle_1', 'unarmed_walk_4', 'unarmed_run_10',
                  'unarmed_melee_1', 'unarmed_melee_5', 'unarmed_interact_6',
                  'unarmed_take_item_5', 'legs_walk_4', 'legs_kick_4',
                  'legs_finish_off_6', 'death_1_15', 'death_2_13')


def generate_contact_sheet(out_png: Path = DEFAULT_PREVIEW, scale: int = 6):
    """Une ligne par classe, images clés agrandies sur fond sombre, croix rouge =
    ancre du moteur (le point posé sur la position de l'acteur)."""
    cell_w, cell_h, header_h = 250, 400, 26
    out = Image.new('RGB', (cell_w * len(PREVIEW_FRAMES),
                            header_h + cell_h * len(CATEGORIES)), (35, 40, 43))
    draw = ImageDraw.Draw(out)
    for col, suffix in enumerate(PREVIEW_FRAMES):
        draw.text((col * cell_w + 6, 6), suffix, fill=(230, 230, 215))
    for row, category in enumerate(CATEGORIES):
        sheet = ClassSheet(category)
        specs = {s.suffix: s for s in make_specs(category)}
        oy = header_h + row * cell_h
        draw.text((4, oy + 4), category, fill=(255, 220, 120))
        for col, suffix in enumerate(PREVIEW_FRAMES):
            frame = _enlarge(sheet.image(suffix), scale)
            fx = col * cell_w + (cell_w - frame.width) // 2
            fy = oy + 24 + (cell_h - 30 - frame.height) // 2
            out.paste(frame, (fx, fy), frame)
            ax = fx + specs[suffix].anchor_x * scale
            ay = fy + specs[suffix].anchor_y * scale
            draw.line([(ax - 5, ay), (ax + 5, ay)], fill=(255, 70, 70))
            draw.line([(ax, ay - 5), (ax, ay + 5)], fill=(255, 70, 70))
    _save_board(out, out_png)


DIAG_FRAMES = ('unarmed_idle_1', 'unarmed_walk_4', 'unarmed_run_10',
               'unarmed_melee_1', 'unarmed_interact_6', 'legs_walk_4',
               'legs_kick_4', 'death_1_15', 'death_2_13', 'death_3_8')
ARMS_ZOOM_FRAMES = ('unarmed_walk_1', 'unarmed_walk_4', 'unarmed_walk_8',
                    'unarmed_walk_11', 'unarmed_run_1', 'unarmed_run_3',
                    'unarmed_run_7', 'unarmed_run_10')


def generate_vanilla_board(out_png: Path, suffixes: Sequence[str], scale: int):
    """Image du jeu à gauche, image peinte à droite, pour chaque classe."""
    rects, source = read_rects(DEFAULT_REFERENCE), load_source_sheet()
    specs = {s.suffix: s for s in make_specs('normal')}
    cell_w = 2 * scale * max(specs[s].width for s in suffixes) + 32
    cell_h = scale * max(specs[s].height for s in suffixes) + 40
    out = Image.new('RGB', (cell_w * len(suffixes), 26 + cell_h * len(CATEGORIES)),
                    (28, 32, 35))
    draw = ImageDraw.Draw(out)
    for col, suffix in enumerate(suffixes):
        draw.text((col * cell_w + 6, 6), f'{suffix}  (jeu | peint)', fill=(230, 230, 215))
        x, y, w, h = rects[specs[suffix].reference_id]
        vanilla = _enlarge(source.crop((x, y, x + w, y + h)), scale)
        for row, category in enumerate(CATEGORIES):
            fx, fy = col * cell_w + 10, 26 + row * cell_h + 24
            after = _enlarge(ClassSheet(category).image(suffix), scale)
            out.paste(vanilla, (fx, fy), vanilla)
            out.paste(after, (fx + vanilla.width + 12, fy), after)
            draw.line([(fx + vanilla.width + 5, fy),
                       (fx + vanilla.width + 5, fy + vanilla.height)], fill=(90, 90, 90))
            if col == 0:
                draw.text((4, fy - 20), category, fill=(255, 220, 120))
    _save_board(out, out_png)


def _enlarge(image: Image.Image, scale: int) -> Image.Image:
    return image.resize((image.width * scale, image.height * scale),
                        Image.Resampling.NEAREST)


def _save_board(board: Image.Image, out_png: Path) -> None:
    out_png = Path(out_png)
    out_png.parent.mkdir(parents=True, exist_ok=True)
    board.save(out_png)
    print(f'  {out_png}: {board.width}x{board.height}')


# ---------------------------------------------------------------------------
# MESURE DE LISIBILITÉ : les classes se distinguent-elles à l'échelle du jeu,
# de nuit ? Utilisé par la planche classes_comparison.png et par le test
# TestLisibiliteDesClasses (ds_test_zombie_sprites.py).
# ---------------------------------------------------------------------------
# Échelle de rendu par classe : DOIT rester égale à zombie_types.RENDER_SCALE
# (Lua) — le test recoupe les deux tables.
RENDER_SCALE = {'normal': 1.0, 'sprinter': 0.92, 'tank': 1.35, 'spitter': 1.08,
                'exploder': 1.18, 'screamer': 1.0}
# Zoom caméra du jeu : floor(largeur écran / 640), soit 3 en 1920 px
# (_reference/api_dump/game/camera_extension.lua.txt, child5).
GAME_ZOOM = 3
# Lumière ambiante des mesures : presque noir, la situation de nuit du mode.
NVG_LIGHT = 0.05
NVG_TINT = np.array([145.0 / 255.0, 1.0, 196.0 / 255.0])
LUMA = np.array([0.2126, 0.7152, 0.0722])

MEASURE_POSES = {
    # pose -> liste de vues ; une vue = sprites superposés, jambes d'abord
    'idle': [('legs_walk_1', f'unarmed_idle_{i}') for i in range(1, 11)],
    'walk': [(f'legs_walk_{i}', f'unarmed_walk_{i}') for i in range(1, 15)],
    'run': [(f'legs_walk_{i}', f'unarmed_run_{i}') for i in range(1, 15)],
    'death': [('death_1_15',), ('death_2_13',), ('death_3_8',), ('death_4_16',)],
}


def nvg_luminance(rgb: np.ndarray, light: float = NVG_LIGHT) -> np.ndarray:
    """Luminance en vision nocturne, grain et exposition exclus.

    Formule de performNVG (_reference/api_dump/game/shaders/
    desaturate_vignette.lua.txt l.51) : pow(lumière*0.33 + luma*0.67, 2.2) * 4,
    puis une teinte FIXE. L'image est donc monochrome : la teinte du sprite
    disparaît, seule sa luminance compte. D'après le code, c'est ce shader qui
    sert en jeu : render:compileShaders() (main.lua.txt l.351-354,
    render.lua.txt l.1690-1735) écrit shaders.nightvision APRÈS le chargement
    de nightvision.lua. Voir nvg_legacy_luminance pour l'autre formule.
    """
    luma = (np.asarray(rgb, dtype=float)[..., :3] / 255.0) @ LUMA
    return np.power(light * 0.33 + luma * 0.67, 2.2) * 4.0


def nvg_legacy_luminance(rgb: np.ndarray) -> np.ndarray:
    """Même mesure avec le shader d'origine game/shaders/nightvision.lua.txt
    (rouge et bleu réduits à 10 %, force = longueur du texel + 0.1) : mesuré
    aussi pour que la lisibilité ne dépende pas du shader effectivement actif."""
    c = np.asarray(rgb, dtype=float)[..., :3] / 255.0
    strength = np.sqrt((c * c).sum(axis=-1)) + 0.1
    return (c * np.array([0.1, 1.0, 0.1]) * strength[..., None]) @ LUMA


class ClassSheet:
    """Planche peinte d'une classe : accès aux images par suffixe."""

    def __init__(self, category: str):
        self.sheet = painted().sheets[category]
        self.pixels = np.asarray(self.sheet)
        self.category = category
        self.entries = read_rects(DEFAULT_FILES / 'textures' / 'zombies'
                                  / f'ds_zombie_{category}.txt')

    def frame(self, suffix: str) -> np.ndarray:
        x, y, w, h = self.entries[f'ds_zombie_{self.category}_{suffix}']
        return self.pixels[y:y + h, x:x + w]

    def image(self, suffix: str) -> Image.Image:
        x, y, w, h = self.entries[f'ds_zombie_{self.category}_{suffix}']
        return self.sheet.crop((x, y, x + w, y + h))


def blit_actor(canvas: np.ndarray, sheet: ClassSheet, view: Sequence[str],
               cx: float, cy: float, scale: float, angle: float = 0.0) -> None:
    """Dessine un acteur comme le moteur : chaque section est tournée et mise
    à l'échelle AUTOUR DE SON ANCRE, posée sur la position de l'acteur."""
    h_c, w_c = canvas.shape[:2]
    cos, sin = math.cos(angle), math.sin(angle)
    reach = int(60 * scale) + 2
    x0, x1 = max(0, int(cx) - reach), min(w_c, int(cx) + reach)
    y0, y1 = max(0, int(cy) - reach), min(h_c, int(cy) + reach)
    yy, xx = np.mgrid[y0:y1, x0:x1]
    dx, dy = xx + 0.5 - cx, yy + 0.5 - cy
    for suffix in view:
        frame = sheet.frame(suffix)
        h, w = frame.shape[:2]
        group, index = suffix.rsplit('_', 1)
        ox, oy = frame_offset(group, int(index))
        sx = np.floor((dx * cos + dy * sin) / scale + w / 2.0 + ox).astype(int)
        sy = np.floor((-dx * sin + dy * cos) / scale + h / 2.0 + oy).astype(int)
        ok = (sx >= 0) & (sx < w) & (sy >= 0) & (sy < h)
        ok[ok] = frame[sy[ok], sx[ok], 3] > 0
        canvas[y0:y1, x0:x1][ok] = frame[sy[ok], sx[ok]]


def class_metrics() -> dict:
    """Mesures par pose, à l'échelle réelle du jeu (zoom × échelle de classe).

    {pose: {'nvg': {classe: luminance moyenne}, 'legacy': idem ancien shader,
            'area': {classe: px écran}, 'iou': {(a, b): recouvrement moyen},
            'iou_same_scale': idem sans échelle de rendu (forme seule),
            'glow': {(a, b): recouvrement de ce qui BRILLE en vision nocturne}}}

    'glow' pondère chaque pixel par sa clarté : deux classes de même surface et
    de même clarté moyenne restent distinctes si l'une brille par les bras et
    l'autre par le dos. 1 = même image, 0 = rien de clair au même endroit.
    """
    sheets = {c: ClassSheet(c) for c in CATEGORIES}
    pairs = [(a, b) for i, a in enumerate(CATEGORIES) for b in CATEGORIES[i + 1:]]
    size = 280
    result = {}
    for pose, views in MEASURE_POSES.items():
        nvg = {c: [] for c in CATEGORIES}
        legacy = {c: [] for c in CATEGORIES}
        area = {c: [] for c in CATEGORIES}
        iou = {p: [] for p in pairs}
        flat = {p: [] for p in pairs}
        glow = {p: [] for p in pairs}
        for view in views:
            masks, plain, light = {}, {}, {}
            for c in CATEGORIES:
                canvas = np.zeros((size, size, 4), dtype=np.uint8)
                blit_actor(canvas, sheets[c], view, size / 2, size / 2,
                           GAME_ZOOM * RENDER_SCALE[c])
                masks[c] = canvas[:, :, 3] > 0
                light[c] = np.minimum(nvg_luminance(canvas), 1.0) * masks[c]
                nvg[c].append(float(nvg_luminance(canvas)[masks[c]].mean()))
                legacy[c].append(
                    float(nvg_legacy_luminance(canvas)[masks[c]].mean()))
                area[c].append(int(masks[c].sum()))
                canvas = np.zeros((size, size, 4), dtype=np.uint8)
                blit_actor(canvas, sheets[c], view, size / 2, size / 2, GAME_ZOOM)
                plain[c] = canvas[:, :, 3] > 0
            for a, b in pairs:
                glow[a, b].append(float(np.minimum(light[a], light[b]).sum()
                                        / np.maximum(light[a], light[b]).sum()))
                for store, m in ((iou, masks), (flat, plain)):
                    store[a, b].append(
                        float((m[a] & m[b]).sum() / (m[a] | m[b]).sum()))
        result[pose] = {
            'nvg': {c: float(np.mean(v)) for c, v in nvg.items()},
            'legacy': {c: float(np.mean(v)) for c, v in legacy.items()},
            'area': {c: float(np.mean(v)) for c, v in area.items()},
            'iou': {p: float(np.mean(v)) for p, v in iou.items()},
            'iou_same_scale': {p: float(np.mean(v)) for p, v in flat.items()},
            'glow': {p: float(np.mean(v)) for p, v in glow.items()},
        }
    return result


def print_metrics(metrics: dict) -> None:
    for pose, m in metrics.items():
        base = m['nvg']['normal']
        print(f'  {pose}: clarté NVG (normal = 1) '
              + ', '.join(f'{c} {v / base:.2f}' for c, v in m['nvg'].items())
              + ' | surface écran '
              + ', '.join(f'{c} {v:.0f}' for c, v in m['area'].items()))
        for (a, b), v in m['iou'].items():
            lo, hi = sorted((m['nvg'][a], m['nvg'][b]))
            lo2, hi2 = sorted((m['legacy'][a], m['legacy'][b]))
            print(f'    {a}/{b}: recouvrement {v:.2f} (forme seule '
                  f'{m["iou_same_scale"][a, b]:.2f}, zones claires '
                  f'{m["glow"][a, b]:.2f}), clarté ×{hi / lo:.2f} '
                  f'(ancien shader ×{hi2 / lo2:.2f})')


def _night_view(rgb: np.ndarray, seed: int, exposure: float = 1.0) -> np.ndarray:
    """Simulation de la vision nocturne pour la planche : luminance NVG,
    grain [0.4 ; 1] de 3 px et trames sombres de 20 %, comme le shader.
    L'exposition automatique du jeu n'est PAS simulée (gain fixe)."""
    h, w = rgb.shape[:2]
    grain = np.random.RandomState(seed).uniform(
        0.4, 1.0, (h // GAME_ZOOM + 1, w // GAME_ZOOM + 1))
    grain = grain.repeat(GAME_ZOOM, 0).repeat(GAME_ZOOM, 1)[:h, :w]
    lines = 1.0 - 0.2 * ((np.arange(h) // GAME_ZOOM) % 2)[:, None]
    light = np.clip(nvg_luminance(rgb) * grain * lines * exposure, 0.0, 1.0)
    return np.round(light[..., None] * NVG_TINT * 255).astype(np.uint8)


BOARD_VIEWS = (
    ('idle', ('legs_walk_1', 'unarmed_idle_1')),
    ('walk', ('legs_walk_4', 'unarmed_walk_4')),
    ('run', ('legs_walk_3', 'unarmed_run_3')),
    ('run', ('legs_walk_10', 'unarmed_run_10')),
    ('melee', ('legs_walk_1', 'unarmed_melee_1')),
    ('death_1', ('death_1_15',)),
    ('death_2', ('death_2_13',)),
    ('death_4', ('death_4_16',)),
)


def generate_classes_comparison(out_png: Path) -> None:
    """Planche des classes à l'échelle réelle du jeu (×3 × échelle de
    classe) : lumière normale, vision nocturne simulée, puis une mêlée aux
    orientations quelconques — le vrai test du coup d'œil."""
    sheets = {c: ClassSheet(c) for c in CATEGORIES}
    cell_w, cell_h, left, top = 176, 196, 84, 22
    grid_w = left + cell_w * len(BOARD_VIEWS)
    grid_h = top + cell_h * len(CATEGORIES)
    floor_rng = np.random.RandomState(7)

    def floor(h: int, w: int) -> np.ndarray:
        tiles = floor_rng.uniform(0.85, 1.15, (h // 48 + 1, w // 48 + 1))
        shade = tiles.repeat(48, 0).repeat(48, 1)[:h, :w, None]
        base = np.empty((h, w, 4))
        base[:] = (62, 58, 52, 255)
        base[..., :3] *= shade
        return base.astype(np.uint8)

    grid = floor(grid_h, grid_w)
    for row, c in enumerate(CATEGORIES):
        for col, (_label, view) in enumerate(BOARD_VIEWS):
            blit_actor(grid, sheets[c], view, left + (col + 0.5) * cell_w,
                       top + (row + 0.5) * cell_h, GAME_ZOOM * RENDER_SCALE[c])
    crowd_w, crowd_h = grid_w, 420
    crowd = floor(crowd_h, crowd_w)
    rng = random.Random('ds-classes-crowd')
    order = [c for c in CATEGORIES for _ in range(7)]
    rng.shuffle(order)
    for k, c in enumerate(order):
        step = rng.randint(1, 14)
        view = (f'legs_walk_{step}', f'unarmed_run_{step}')
        blit_actor(crowd, sheets[c], view,
                   70 + (k % 14) * (crowd_w - 140) / 13 + rng.uniform(-14, 14),
                   110 + (k // 14) * 200 + rng.uniform(-34, 34),
                   GAME_ZOOM * RENDER_SCALE[c], rng.uniform(0, TAU))
    blocks = [('LUMIERE NORMALE', grid[..., :3]),
              ('VISION NOCTURNE SIMULEE', _night_view(grid[..., :3], 1)),
              ('MELEE, LUMIERE NORMALE', crowd[..., :3]),
              ('MELEE, VISION NOCTURNE SIMULEE', _night_view(crowd[..., :3], 2))]
    out = Image.new('RGB', (grid_w * 2 + 12, grid_h + crowd_h + 12), (18, 20, 22))
    spots = ((0, 0), (grid_w + 12, 0), (0, grid_h + 12), (grid_w + 12, grid_h + 12))
    draw = ImageDraw.Draw(out)      # police par défaut : ASCII seulement
    for (title, pixels), (x, y) in zip(blocks, spots):
        out.paste(Image.fromarray(pixels, 'RGB'), (x, y))
        draw.text((x + 6, y + 5), title, fill=(255, 236, 160))
        if y == 0:
            for col, (label, _view) in enumerate(BOARD_VIEWS):
                draw.text((x + left + col * cell_w + 70, y + 5), label,
                          fill=(230, 230, 215))
            for row, c in enumerate(CATEGORIES):
                draw.text((x + 6, y + top + row * cell_h + cell_h // 2),
                          f'{c}\nx{RENDER_SCALE[c]}', fill=(230, 230, 215))
    _save_board(out, out_png)


# ---------------------------------------------------------------------------
# Primitives de dessin (alpha binaire 0/255 uniquement : pas d'anti-aliasing)
# ---------------------------------------------------------------------------

def _rgba(color):
    return color if len(color) == 4 else (*color, 255)


def _ell(draw: ImageDraw.ImageDraw, cx: float, cy: float,
         rx: float, ry: float, fill, outline=OUTLINE):
    if rx < 0.5 or ry < 0.5:
        return
    box = (int(round(cx - rx)), int(round(cy - ry)),
           int(round(cx + rx)), int(round(cy + ry)))
    draw.ellipse(box, fill=_rgba(fill),
                 outline=_rgba(outline) if outline else None, width=1)


def _line(draw: ImageDraw.ImageDraw, points, fill, width: int = 1):
    draw.line([(int(round(x)), int(round(y))) for x, y in points],
              fill=_rgba(fill), width=max(1, int(width)), joint='curve')


def _poly(draw: ImageDraw.ImageDraw, points, fill, outline=OUTLINE):
    pts = [(int(round(x)), int(round(y))) for x, y in points]
    draw.polygon(pts, fill=_rgba(fill))
    if outline:
        draw.line(pts + [pts[0]], fill=_rgba(outline), width=1)


def _blob(draw: ImageDraw.ImageDraw, cx: float, cy: float, r: float,
          rng: random.Random, fill, squash: float = 0.72, n: int = 12,
          jitter: float = 0.28, outline=None):
    """Tache organique irrégulière (flaque, chair) — pas une ellipse parfaite."""
    if r < 1.0:
        return
    pts = []
    for k in range(n):
        ang = TAU * k / n
        rr = r * (1.0 - jitter + 2.0 * jitter * rng.random())
        pts.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang) * squash))
    _poly(draw, pts, fill, outline)


def _limb(draw, start, end, color, width: int):
    """Membre : trait contour + trait couleur + extrémité arrondie."""
    _line(draw, [start, end], OUTLINE, width + 2)
    _line(draw, [start, end], color, width)
    r = max(1, int(round(width * 0.6)))
    _ell(draw, end[0], end[1], r, r, color, None)


def _claw(draw, hand, direction, length: float, spikes: int, spread: float = 0.42):
    """Griffes d'os en éventail dans la direction du membre."""
    dx, dy = direction
    norm = math.hypot(dx, dy) or 1.0
    base_ang = math.atan2(dy / norm, dx / norm)
    for k in range(spikes):
        off = (k - (spikes - 1) / 2.0) * spread
        ang = base_ang + off
        ex = hand[0] + math.cos(ang) * length
        ey = hand[1] + math.sin(ang) * length
        _line(draw, [hand, (ex, ey)], OUTLINE, 3)
        _line(draw, [hand, (ex, ey)], CLAW, 1)


def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


# ---------------------------------------------------------------------------
# Effets : decals de sang + explosion de zombie (assets originaux, inchangés)
# ---------------------------------------------------------------------------

def _draw_pool(decal: Image.Image, seed: str, core, mid, edge,
               droplets: int = 8, scorch: bool = False, bones: int = 0):
    """Flaque irrégulière top-down dans une cellule 64x64."""
    draw = ImageDraw.Draw(decal)
    rng = random.Random(seed)
    size = decal.size[0]
    cx = cy = size / 2.0
    if scorch:
        # Couronne de brûlé sombre autour de la flaque.
        for k in range(26):
            ang = TAU * k / 26 + rng.uniform(-0.06, 0.06)
            rr = size * rng.uniform(0.30, 0.40)
            x = cx + math.cos(ang) * rr
            y = cy + math.sin(ang) * rr * 0.75
            draw.point((int(round(x)), int(round(y))), fill=SMOKE_DARK)
    pts = []
    n = 14
    for k in range(n):
        ang = TAU * k / n
        r = size * (0.15 + 0.13 * rng.random())
        pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang) * 0.72))
    draw.polygon([(int(round(x)), int(round(y))) for x, y in pts], fill=_rgba(core))
    pts2 = [(cx + (x - cx) * 0.62, cy + (y - cy) * 0.62) for x, y in pts]
    draw.polygon([(int(round(x)), int(round(y))) for x, y in pts2], fill=_rgba(mid))
    for _ in range(droplets):
        ang = rng.uniform(0, TAU)
        d = size * rng.uniform(0.20, 0.36)
        x = cx + math.cos(ang) * d
        y = cy + math.sin(ang) * d * 0.72
        r = rng.choice((1, 1, 2))
        draw.ellipse((int(round(x)) - r, int(round(y)) - r,
                      int(round(x)) + r, int(round(y)) + r), fill=_rgba(edge))
    for _ in range(bones):
        ang = rng.uniform(0, TAU)
        d = size * rng.uniform(0.10, 0.26)
        x = cx + math.cos(ang) * d
        y = cy + math.sin(ang) * d * 0.72
        draw.point((int(round(x)), int(round(y))), fill=BONE)
        draw.point((int(round(x)) + 1, int(round(y))), fill=BONE)


def _draw_impact(decal: Image.Image, seed: str):
    """Impact mural : éclats sombres rayonnants."""
    draw = ImageDraw.Draw(decal)
    rng = random.Random(seed)
    size = decal.size[0]
    cx = cy = size / 2.0
    for k in range(9):
        ang = TAU * k / 9 + rng.uniform(-0.15, 0.15)
        r1 = size * 0.06
        r2 = size * rng.uniform(0.16, 0.30)
        _line(draw, [(cx + math.cos(ang) * r1, cy + math.sin(ang) * r1 * 0.8),
                     (cx + math.cos(ang) * r2, cy + math.sin(ang) * r2 * 0.8)],
              SMOKE_DARK, 1)
    _ell(draw, cx, cy, size * 0.07, size * 0.05, (30, 32, 30, 255), None)


def _draw_explosion_frame(frame: Image.Image, index: int, count: int):
    """Burst top-down : noyau de chair, anneau de poussière, projections.

    Alpha binaire uniquement ; la dissipation se fait par densité de points.
    """
    draw = ImageDraw.Draw(frame)
    rng = random.Random(f'explosion:{index}')
    size = frame.size[0]
    cx = cy = size / 2.0
    t = (index - 1) / max(1, count - 1)

    # Éclaboussure au sol qui reste et grandit (garantit une encre minimale).
    splat_r = size * (0.07 + 0.13 * t)
    _ell(draw, cx, cy + 2, splat_r, splat_r * 0.72, BLOOD_DARK, None)
    _ell(draw, cx, cy + 2, splat_r * 0.6, splat_r * 0.42, BLOOD_FRESH, None)

    # Noyau de chair : gonfle puis se disperse.
    core_r = size * (0.05 + 0.15 * min(1.0, t * 2.4)) * (1.0 - 0.55 * max(0.0, t - 0.55))
    if core_r > 1.2:
        _ell(draw, cx, cy, core_r, core_r * 0.82, BLOOD_FRESH, None)
        _ell(draw, cx, cy, core_r * 0.55, core_r * 0.45, BLOOD_BROWN, None)
        if t < 0.5:
            _ell(draw, cx, cy, core_r * 0.28, core_r * 0.22, BLOOD_DARK, None)

    # Anneau de poussière sombre : s'étend et se disperse (densité décroissante).
    ring_r = size * (0.10 + 0.32 * t)
    density = max(0.0, 1.0 - t * 1.15)
    if density > 0.06:
        steps = int(30 * density) + 6
        for k in range(steps):
            ang = TAU * k / steps + rng.uniform(-0.05, 0.05)
            rr = ring_r * rng.uniform(0.85, 1.12)
            x = cx + math.cos(ang) * rr
            y = cy + math.sin(ang) * rr * 0.75
            c = SMOKE if k % 3 else SMOKE_DARK
            draw.point((int(round(x)), int(round(y))), fill=c)
            if density > 0.55:
                draw.point((int(round(x)) + 1, int(round(y))), fill=c)

    # Projections de sang qui s'éloignent.
    for k in range(12):
        ang = rng.uniform(0, TAU)
        spd = rng.uniform(0.45, 1.0)
        d = size * (0.08 + 0.36 * t * spd)
        x = cx + math.cos(ang) * d
        y = cy + math.sin(ang) * d * 0.75
        r = 1 if t < 0.7 else rng.choice((1, 1, 2))
        col = BLOOD_FRESH if k % 3 else (BLOOD_BROWN if k % 3 == 1 else BLOOD_RUST)
        draw.ellipse((int(round(x)) - r, int(round(y)) - r,
                      int(round(x)) + r, int(round(y)) + r), fill=col)

    # Éclats (chair sombre / os pâle) projetés.
    for k in range(5):
        ang = rng.uniform(0, TAU)
        d = size * (0.10 + 0.30 * t * rng.uniform(0.6, 1.0))
        x = cx + math.cos(ang) * d
        y = cy + math.sin(ang) * d * 0.75
        s = 2 if t < 0.5 else 1
        col = BLOOD_DARK if k % 2 else BONE
        draw.rectangle((int(round(x)) - s, int(round(y)) - s,
                        int(round(x)) + s, int(round(y)) + s), fill=col)


SHARD_PALETTE = {
    'e': (184, 176, 108, 255),
    'O': (24, 22, 30, 255),
    'B': (232, 224, 196, 255),
    'b': (166, 154, 128, 255),
    'm': (128, 92, 66, 255),
    'M': (76, 54, 44, 255),
    'H': (170, 232, 82, 255),
    'g': (96, 170, 38, 255),
    'G': (44, 96, 26, 255),
    'h': (70, 64, 52, 255),
    's': (160, 174, 138, 255),
    'S': (112, 126, 104, 255),
}
SHARDS = (
    ('....OOOO....', '..OOhhhsOO..', '.OhhhhsssbO.', 'OhhhsssbBBBO', 'OhhssbBBbbO.', '.OSgGbbGmO..', '..gHmMmgO...', '...gGgG.....', '....g.......'),
    ('..........', '..OOOOOO..', '.OsssssSO.', 'OsSmMMmSSO', 'OmBMBMBMmO', '.GBgBgBbG.', '..gHggGg..', '...g..G...'),
    ('...OOO....', '..OmmgO...', '.OmMmHgO..', 'OgmmMMmgO.', 'OGgmmmMHgO', '.OGMmmggO.', '..OGgHGO..', '....gG....', '.....g....'),
    ('........OO', '.......OBO', '......OBbO', '..g..OBbO.', '.GHgOBbO..', 'gmmBBbO...', '.gMMmgG...', '..gGg.....', '...g......'),
)


def _draw_gib(gib: Image.Image, seed: str):
    """Éclat de tête (14x14) : calotte, mâchoire, chair, esquille."""
    art = SHARDS[(int(seed.rsplit('_', 1)[1]) - 1) % len(SHARDS)]
    width = max(map(len, art))
    x0, y0 = (gib.size[0] - width) // 2, (gib.size[1] - len(art)) // 2
    for y, line in enumerate(art):
        for x, c in enumerate(line):
            if c != '.':
                gib.putpixel((x0 + x, y0 + y), SHARD_PALETTE[c])


# Sang de zombie peint : bord, corps, coeur épais, bourrelet éclairé, reflet.
RIM, BODY, THICK = (30, 64, 18, 255), (56, 114, 26, 255), (40, 86, 22, 255)
LIGHT, GLINT = (98, 168, 38, 255), (190, 232, 116, 255)


def _noise(rng, cell, size):
    n = size // cell + 3
    g = [[rng.uniform(-1, 1) for _ in range(n)] for _ in range(n)]
    def at(x, y):
        fx, fy = x / cell, y / cell
        i, j = int(fx), int(fy); u, v = fx - i, fy - j
        u, v = u*u*(3-2*u), v*v*(3-2*v)
        a = g[j][i] + (g[j][i+1]-g[j][i])*u; b = g[j+1][i] + (g[j+1][i+1]-g[j+1][i])*u
        return a + (b-a)*v
    return at

def _ichor(img, seed, blobs, rough=2.6):
    """Liquide épais à partir de gouttes (x, y, rayon) : contour organique, bord sombre,
    cœur épais, reflet mouillé en haut à gauche."""
    rng = random.Random(seed)
    size = max(img.size)
    nx, ny, fine = _noise(rng, 7, size), _noise(rng, 7, size), _noise(rng, 3, size)
    w, h = img.size
    field = {}
    for y in range(h):
        for x in range(w):
            px = x + nx(x, y)*rough + fine(x, y)*rough*0.35
            py = y + ny(x, y)*rough + fine(y, x)*rough*0.35
            f = 0.0
            for bx, by, r in blobs:
                d2 = (px-bx)**2 + (py-by)**2 + 0.01
                k = r*r/d2
                f += k*k
            if f >= 1.0 and 0 < x < w-1 and 0 < y < h-1:
                field[x, y] = f
    deep = _noise(rng, 9, size)
    for (x, y), f in field.items():
        inside = lambda dx, dy: (x+dx, y+dy) in field
        if not (inside(1,0) and inside(-1,0) and inside(0,1) and inside(0,-1)):
            col = RIM
        elif f > 3.0 and deep(x, y) > -0.1:
            col = THICK
        else:
            col = BODY
        # le bourrelet du côté éclairé accroche la lumière
        if col is not RIM and (not inside(-2,-2)) and inside(2,2) and fine(x, y) > 0.2:
            col = LIGHT
        img.putpixel((x, y), col)
    # quelques reflets francs, dans les zones épaisses
    wet = [p for p, f in field.items() if f > 4.0 and (p[0]-2, p[1]-2) in field]
    rng.shuffle(wet)
    for x, y in wet[:max(0, min(3, len(wet)//60))]:
        for dx, dy, col in ((0,0,GLINT), (1,0,LIGHT), (0,1,LIGHT)):
            if (x+dx, y+dy) in field: img.putpixel((x+dx, y+dy), col)

def _pool_shape(seed, size=64):
    """Une flaque : corps de gouttes qui se chevauchent, langues, gouttelettes détachées."""
    rng = random.Random(seed)
    c = size/2
    body = [(c, c, size*0.13)]
    for _ in range(5):
        a, d = rng.uniform(0, TAU), size*rng.uniform(0.08, 0.17)
        body.append((c + d*math.cos(a), c + d*math.sin(a)*0.8, size*rng.uniform(0.055, 0.10)))
    tongues = []
    for _ in range(rng.randint(2, 3)):
        a = rng.uniform(0, TAU)
        for k, (d, r) in enumerate(((0.19, 0.045), (0.245, 0.034), (0.30, 0.030), (0.355, 0.024))):
            tongues.append((c + size*d*math.cos(a + k*0.06), c + size*d*math.sin(a + k*0.06)*0.85, size*r))
    drops = []
    for _ in range(11):
        a, d = rng.uniform(0, TAU), size*rng.uniform(0.27, 0.45)
        r = size*rng.choice((0.012, 0.016, 0.022, 0.03))
        drops.append((c + d*math.cos(a), c + d*math.sin(a)*0.85, r, a))
    return body, tongues, drops

def _green_pool(img, seed, grow=1.0):
    """grow 0..1 : la flaque s'étale (le jeu fait défiler ses quatre images)."""
    size = img.size[0]; c = size/2
    body, tongues, drops = _pool_shape(seed, size)
    k = 0.45 + 0.55*grow
    def scaled(x, y, r): return (c + (x-c)*k, c + (y-c)*k, r*k)
    blobs = [scaled(*b) for b in body]
    if grow > 0.4: blobs += [scaled(*t) for t in tongues]
    for x, y, r, a in drops[:int(len(drops)*min(1.0, 0.4+grow))]:
        blobs.append((x, y, r*1.15))
        blobs.append((x - math.cos(a)*r*1.7, y - math.sin(a)*r*1.5, r*0.75))  # queue vers la flaque
    _ichor(img, seed, blobs)

def _green_trail(img: Image.Image, seed: str, grow: float = 1.0):
    """Trace d'un corps qui se traîne : l'amas d'où il est parti, trois filets inégaux
    presque parallèles, des gouttes à côté."""
    rng = random.Random(seed)
    size = img.size[0]
    c = size / 2
    a = rng.uniform(0, TAU)
    ux, uy = math.cos(a), math.sin(a)

    def at(t, side, r):
        return (c + ux * t * size - uy * side * size, c + uy * t * size + ux * side * size, r * size)

    blobs = [at(-0.24, rng.uniform(-0.03, 0.03), 0.075 * (0.6 + 0.4 * grow)) for _ in range(3)]
    for side, length, width in ((-0.085, 0.50, 0.026), (0.005, 0.66, 0.040), (0.095, 0.38, 0.022)):
        wob = rng.uniform(0, TAU)
        steps = 22
        for i in range(steps):
            u = i / (steps - 1)
            if u > 0.62 and rng.random() < 0.28:
                continue  # le filet se rompt vers son bout
            blobs.append(at(-0.28 + u * length * (0.55 + 0.45 * grow), side + math.sin(u * 8 + wob) * 0.012,
                            width * (1.05 - 0.55 * u) * rng.uniform(0.8, 1.2)))
    for _ in range(8):
        blobs.append(at(rng.uniform(-0.4, 0.4), rng.choice((-1, 1)) * rng.uniform(0.14, 0.24),
                        rng.choice((0.012, 0.018, 0.024))))
    _ichor(img, seed, blobs, rough=1.6)


def _green_drip(img, seed, grow=1.0):
    """Ce qu'un infecté sème en marchant : deux ou trois gouttes et quelques points."""
    rng = random.Random(seed)
    c = img.size[0] / 2
    k = 0.6 + 0.4 * grow
    blobs = [(c + rng.uniform(-7, 7), c + rng.uniform(-6, 6), rng.uniform(1.8, 3.0) * k) for _ in range(3)]
    blobs += [(c + rng.uniform(-13, 13), c + rng.uniform(-11, 11), 1.3) for _ in range(4)]
    _ichor(img, seed, blobs, rough=1.2)


# Au sol, le sang est resserré autour du centre et laisse voir le décor : un infecté
# couché dessus reste lisible, et les couches qui se recouvrent ne font pas un buisson.
GROUND_SCALE = 0.68
GROUND_TONES = {RIM: (34, 72, 20, 118), BODY: (60, 118, 28, 72), THICK: (46, 96, 24, 98),
                LIGHT: (84, 144, 34, 84), GLINT: (120, 176, 52, 110)}


def _dilute(img):
    side = img.size[0]
    small = max(1, round(side * GROUND_SCALE))
    out = Image.new('RGBA', img.size, (0, 0, 0, 0))
    out.paste(img.resize((small, small), Image.NEAREST), ((side - small) // 2,) * 2)
    out.putdata([GROUND_TONES.get(p, p) if p[3] else (0, 0, 0, 0) for p in out.getdata()])
    return out


def _draw_spray(img, seed, frame, total=6):
    """Gerbe à l'impact, vers +y (le jeu oriente l'image) : éclat au départ, puis des gouttes
    étirées dans le sens de leur course, plus petites et plus loin."""
    rng = random.Random(seed)
    size = img.size[0]; cx, cy = size/2.0, size*0.30
    t = (frame - 1)/(total - 1)
    put = lambda x, y, col: 0 <= int(x) < size and 0 <= int(y) < size and img.putpixel((int(x), int(y)), col)
    reach = size*0.70
    jets = [-0.75, -0.3, 0.05, 0.42, 0.85]
    jets = [j + rng.uniform(-0.12, 0.12) for j in jets]
    for k in range(int(size*0.8)):
        jet = jets[k % len(jets)]
        spread = jet + rng.gauss(0, 0.09)
        a = TAU/4 + spread
        speed = rng.uniform(0.15, 1.0)*(1.0 - 0.25*abs(spread))
        d = reach*speed*(1 - (1 - (0.28 + 0.72*t))**2)
        width = rng.choice((0.8, 1.0, 1.0, 1.4, 1.8, 2.6))*size/52*(1 - 0.45*t)
        length = size*0.30*speed*(1 - t)**1.1
        if t > 0.6 and rng.random() < (t - 0.6)*1.6: continue
        head = (cx + math.cos(a)*d, cy + math.sin(a)*d)
        col = rng.choice((BODY, BODY, THICK, RIM, THICK, BODY, LIGHT))
        if width > 1.4 and col == LIGHT: col = BODY  # pas de grosse goutte claire
        steps = max(1, int(length))
        for i in range(steps + 1):
            u = i/max(1, steps)
            x = head[0] - math.cos(a)*length*u; y = head[1] - math.sin(a)*length*u
            r = max(0.0, width*(1 - 0.75*u))
            for dy in range(-2, 3):
                for dx in range(-2, 3):
                    if dx*dx + dy*dy <= r*r: put(x+dx, y+dy, col)
            put(x, y, col)
        if width > 1.8: put(head[0]-1, head[1]-1, LIGHT)
    if frame <= 3:
        r = size*(0.095 - 0.022*(frame-1))
        blobs = [(cx, cy, r)] + [(cx + rng.uniform(-r, r)*1.4, cy + rng.uniform(-0.3, 1.4)*r, r*0.55) for _ in range(4)]
        _ichor(img, seed + 'c', blobs, rough=2.0)


def _draw_chunk(img: Image.Image, seed: str):
    """Matière dont le jeu découpe les petits débris d'un zombie (gib_generator)."""
    rng = random.Random(seed)
    size = img.size[0]
    c = size / 2.0
    _ichor(img, seed, [(c, c, size * 0.34)] + [(c + rng.uniform(-6, 6), c + rng.uniform(-6, 6), size * 0.16)
                                             for _ in range(5)])
    draw = ImageDraw.Draw(img)
    for _ in range(7):
        x, y = rng.randint(5, size - 8), rng.randint(5, size - 8)
        col = rng.choice((RIM, LIGHT, SHARD_PALETTE['B']))
        draw.rectangle((x, y, x + rng.randint(1, 3), y + rng.randint(1, 2)), fill=col)


# --- champignons dans le sang : les formes et les couleurs de files/scripts/fungus_kit.lua.

def _fungus_kit():
    """Lit les trois palettes et SHAPES dans le Lua : la matière fongique n'est définie que là."""
    text = (Path(__file__).resolve().parent.parent / 'files' / 'scripts'
            / 'fungus_kit.lua').read_text(encoding='utf-8')
    def block(name):
        return re.search(r'kit\.%s = \{(.*?)\n\}' % name, text, re.S).group(1)
    palettes = [{k: (int(r), int(g), int(b)) for k, r, g, b in
                 re.findall(r'(\w+) = \{ (\d+), (\d+), (\d+) \}', block(name))}
                for name in ('PALETTE', 'ROSE', 'ASH')]
    shapes = {k: re.findall(r"'([.rcp]+)'", rows) for k, rows in
              re.findall(r'(\w+) = \{(.*?)\}', block('SHAPES'), re.S)}
    return palettes, shapes


def _sprout(img, name, shapes_wanted):
    """Fragments et petites pousses posés sur la matière déjà peinte (cadrage inchangé)."""
    palettes, shapes = _fungus_kit()
    rng = random.Random('fungus ' + re.sub(r'_\d+$', '', name))  # stable d'une image à l'autre
    px = img.load()
    solid = [(x, y) for y in range(img.height) for x in range(img.width) if px[x, y][3]]
    if not solid:
        return img

    def tint(key, palette):
        return palette[key] + (255,)

    for shape in shapes_wanted:
        cx, cy = solid[rng.randrange(len(solid))]
        g = palettes[rng.randrange(len(palettes))]
        if name.startswith(('ds_blood', 'ds_hit', 'ds_gib')):
            g = palettes[-1]  # dans le sang vert, seule la teinte gris verdâtre : aucun rouge
        rows = shapes[shape]
        half = len(rows) // 2
        cells = [(cx + x - half, cy + y - half, {'r': 'rim', 'c': 'cap', 'p': 'pale'}[c])
                 for y, row in enumerate(rows) for x, c in enumerate(row) if c != '.']
        for x, y, key in [(x + 1, y + 1, 'shadow') for x, y, _ in cells] + cells:
            if 0 <= x < img.width and 0 <= y < img.height and px[x, y][3]:
                # sur un voile dilué, la pousse reste translucide, un peu plus marquée
                alpha = px[x, y][3] if px[x, y][3] == 255 else max(px[x, y][3], 125)
                px[x, y] = tint(key, g)[:3] + (alpha,)
    return img


def generate_effects(files_dir: Path = DEFAULT_FILES):
    """Génère ds_decals.* et ds_explosion.* (effets originaux)."""
    files_dir = Path(files_dir)
    eff = files_dir / 'textures' / 'effects'
    eff.mkdir(parents=True, exist_ok=True)

    # --- ds_decals : mêmes IDs qu'avant (contrat Lua inchangé). ---
    decal_cells: list[tuple[str, Image.Image]] = []
    for i in range(1, 4):
        img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
        _draw_pool(img, f'decal_blood_{i}', HUMAN_BLOOD_DARK, HUMAN_BLOOD,
                   (40, 24, 20, 255), droplets=7)
        decal_cells.append((f'decal_blood_{i}', img))
    img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
    _draw_impact(img, 'decal_impact_1')
    decal_cells.append(('decal_impact_1', img))
    img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
    _draw_pool(img, 'decal_scorch_1', (26, 28, 26, 255), (36, 38, 34, 255),
               SMOKE_DARK, droplets=5, scorch=True)
    decal_cells.append(('decal_scorch_1', img))
    # Contrat Lua (zombie_types.registerBlood + test_zombie_types.lua) :
    # exactemement ds_blood_green_1..4, pas plus.
    # Flaques : trois formes et deux traînées, chacune en quatre images (elle s'étale).
    for prefix, paint in (('ds_blood_green_', _green_pool), ('ds_blood_b_', _green_pool),
                          ('ds_blood_c_', _green_pool), ('ds_blood_trail_', _green_trail),
                          ('ds_blood_drag_', _green_trail), ('ds_blood_drip_', _green_drip)):
        for i in range(1, 5):
            img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
            paint(img, prefix, i / 4)
            img = _dilute(img)
            if 'drip' not in prefix:  # la goutte est trop petite pour porter une pousse
                _sprout(img, f'{prefix}{i}', ('mid', 'mid', 'bud', 'bud'))
            decal_cells.append((f'{prefix}{i}', img))
    for prefix, side in (('ds_hit_green_', 40), ('ds_hitbig_green_', 60)):
        for i in range(1, 7):
            img = Image.new('RGBA', (side, side), (0, 0, 0, 0))
            _draw_spray(img, prefix, i)
            _sprout(img, f'{prefix}{i}', ('bud', 'bud', 'bud') + (('mid',) if 'big' in prefix else ()))
            decal_cells.append((f'{prefix}{i}', img))
    for i in range(1, 4):
        img = Image.new('RGBA', (24, 24), (0, 0, 0, 0))
        _draw_chunk(img, f'ds_gib_blood_{i}')
        _sprout(img, f'ds_gib_blood_{i}', ('bud',))
        decal_cells.append((f'ds_gib_blood_{i}', img))
    size, count = _shelf_pack(decal_cells, eff / 'ds_decals.png',
                              eff / 'ds_decals.txt', max_width=256, pad=2)
    print(f'  ds_decals.png: {size[0]}x{size[1]}, {count} decals '
          f'(sang olive très sombre + brun/rouge désaturé)')

    # --- ds_explosion : burst animé + décals de sol + morceaux de chair.
    boom_cells: list[tuple[str, Image.Image]] = []
    for i in range(1, 7):
        img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
        _draw_explosion_frame(img, i, 6)
        boom_cells.append((f'ds_explosion_{i}', img))
    for i in range(1, 4):
        img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
        _green_pool(img, f'ds_explosion_decal_{i}')
        _sprout(img, f'ds_explosion_decal_{i}', ('big', 'mid', 'mid', 'bud', 'bud', 'bud'))
        # Cratère central quasi noir.
        d = ImageDraw.Draw(img)
        _ell(d, 32, 34, 5.0, 3.6, (20, 22, 20, 255), None)
        boom_cells.append((f'ds_explosion_decal_{i}', img))
    for i in range(1, 5):
        img = Image.new('RGBA', (14, 14), (0, 0, 0, 0))
        _draw_gib(img, f'ds_gib_{i}')
        boom_cells.append((f'ds_gib_{i}', img))
    size, count = _shelf_pack(boom_cells, eff / 'ds_explosion.png',
                              eff / 'ds_explosion.txt', max_width=256, pad=2)
    print(f'  ds_explosion.png: {size[0]}x{size[1]}, {count} frames '
          f'(6 burst + 3 decals + 4 gibs)')


# ---------------------------------------------------------------------------
# Point d'entrée
# ---------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--files', type=Path, default=DEFAULT_FILES)
    parser.add_argument('--preview', type=Path, default=DEFAULT_PREVIEW)
    parser.add_argument('--diag-dir', type=Path, default=DEFAULT_DIAG,
                        help='dossier des planches de contrôle')
    parser.add_argument('--with-effects', action='store_true',
                        help='régénère aussi ds_decals et ds_explosion')
    parser.add_argument('--skip-previews', action='store_true')
    parser.add_argument('--compare-only', action='store_true',
                        help='n\'écrit rien dans le mod : mesure les classes et écrit '
                             'classes_comparison.png dans --diag-dir')
    args = parser.parse_args()
    if not args.compare_only:
        print('== DEAD SIGNAL — planches de zombies vides et mise en page ==')
        generate_all_zombies(args.files)
        if args.with_effects:
            print('== effets (decals + explosion) ==')
            generate_effects(args.files)
        if args.skip_previews:
            return
    if not atelier.disponible():
        print('  _reference absent : ni mesures ni planches de contrôle')
        return
    print(f'== planches de contrôle (peintes par le Lua en {painted().seconds:.2f} s) ==')
    if not args.compare_only:
        generate_contact_sheet(args.preview)
        generate_vanilla_board(args.diag_dir / 'derived_vs_vanilla.png', DIAG_FRAMES, 8)
        generate_vanilla_board(args.diag_dir / 'arms_forward_zoom.png', ARMS_ZOOM_FRAMES, 4)
    print('== lisibilité des classes (échelle du jeu, vision nocturne) ==')
    print_metrics(class_metrics())
    generate_classes_comparison(args.diag_dir / 'classes_comparison.png')


if __name__ == '__main__':
    main()
