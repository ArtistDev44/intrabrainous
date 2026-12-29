#!/usr/bin/env python3
"""Aperçu du verre brisé tel que le mod le dessine : les vraies images de files/textures/visor/ et
le vrai GLSL de files/scripts/gasmask_view.lua, exécuté hors écran (OSMesa, aucune fenêtre).

Usage : apercu_visiere.py SCENE.png SORTIE.png [--reseau 1] [--paliers 3,5,8,10] [--retourne] [--images DOSSIER]
SCENE : une capture du jeu, sans masque, en 16:9.
"""
import argparse
import ctypes
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image

OUTILS = Path(__file__).resolve().parent
sys.path.insert(0, str(OUTILS / 'tests'))
from ds_test_shaders_glsl import Offscreen, SCRIPTS, lua_block  # noqa: E402

W, H = 1920, 1080
VUE = (SCRIPTS / 'gasmask_view.lua').read_text(encoding='utf-8')
GLASS_PX = float(re.search(r'view\.GLASS_PX = ([\d.]+)', VUE).group(1))


class Ecran(Offscreen):
    def __init__(self):
        super().__init__(W, H)
        self.composite = self.program(lua_block('gasmask_view', r'view\.SHADER_GLSL'))
        self.teinte = self.program(lua_block('gasmask_view', r'view\.TINT_GLSL'))

    def pose(self, unite, image):
        """Image RVBA (0..1), lissée, sur une unité de texture."""
        data = np.ascontiguousarray(np.round(np.clip(image, 0, 1) * 255), dtype=np.uint8)
        nom = (ctypes.c_uint * 1)()
        self.gl('glActiveTexture', 0x84C0 + unite)
        self.gl('glGenTextures', 1, nom)
        self.gl('glBindTexture', 0x0DE1, int(nom[0]))
        for cle, valeur in ((0x2800, 0x2601), (0x2801, 0x2601), (0x2802, 0x812F), (0x2803, 0x812F)):
            self.gl('glTexParameteri', 0x0DE1, cle, valeur)
        self.gl('glTexImage2D', 0x0DE1, 0, 0x1908, data.shape[1], data.shape[0], 0, 0x1908, 0x1401,
                (ctypes.c_ubyte * data.size).from_buffer_copy(data.tobytes()))
        self.gl('glActiveTexture', 0x84C0)

    def rend(self, programme, textures, valeurs):
        self.gl('glUseProgram', programme)
        for unite, (nom, image) in enumerate(textures):
            self.pose(unite, image)
            place = self.gl('glGetUniformLocation', programme, ctypes.create_string_buffer(nom.encode()), restype=ctypes.c_int)
            self.gl('glUniform1i', place, unite)
        return self.render(programme, valeurs).copy()


def opaque(rvb):
    return np.dstack([rvb, np.ones(rvb.shape[:2])])


def lis(chemin):
    return np.asarray(Image.open(chemin).convert('RGBA')).astype(np.float64) / 255


def lisse(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def bords():
    """view.vignetteAlpha, sans le tramage."""
    u, v = np.meshgrid((np.arange(480) + .5) / 240 - 1, (np.arange(270) + .5) / 135 - 1)
    r = (np.abs(u) ** 4 + np.abs(v) ** 4) ** .25
    n = np.sin(u * 9.1 + np.sin(v * 7.3) * 1.7) * .5 + np.sin(v * 11.7 - u * 4.3) * .3 + np.sin((u + v) * 23) * .2
    a = np.where(r < .7, 0, 232 / 255 * lisse(.76, 1.16, r + .06 * n))
    return np.dstack([np.full_like(a, c / 255) for c in (3, 5, 4)] + [a])


def visiere(ecran, scene, images, reseau, palier, miroir=1):
    """L'image à l'écran à ce palier (0 : masque intact), comme composite, drawVisor et drawCracks."""
    usure = palier / 10
    verre = lis(images / f'ds_glass_{reseau}_{palier}.png') if palier else np.ones((2, 2, 4))
    vue = ecran.rend(ecran.composite, [('ds_tex', opaque(scene)), ('u_glass', verre), ('u_ghost', opaque(scene))], {
        'u_glassOn': 1 if palier else 0, 'u_mirror': miroir, 'u_dirt': lisse(.05, .9, usure) if palier else 0,
        'u_amp': (GLASS_PX / W, GLASS_PX / H), 'u_blur': (11 / W, 11 / H), 'u_grade': .18 * (1 + 1.2 * usure),
        'u_lift': .16, 'u_press': (.5, .5, 0, W / H), 'u_tube': (0, 0, 0, 0)})[..., :3]
    petit = np.asarray(Image.fromarray((vue * 255).astype(np.uint8)).resize((W // 8, H // 8), Image.BILINEAR)) / 255
    couches = [(bords(), {'u_cut': 1 if palier >= 6 else 0, 'u_lit': 0}, 1)]
    if palier:
        dessin = lis(images / f'ds_crack_{reseau}_{palier}.png')
        couches.append((dessin, {'u_cut': 0, 'u_lit': 1}, .95))
    for image, reglages, opacite in couches:
        c = ecran.rend(ecran.teinte, [('ds_tex', image if reglages['u_cut'] or miroir > 0 else image[:, ::-1]),
                                      ('u_scene', opaque(petit)), ('u_glass', verre)],
                       {'u_light': (1, 1, 1), 'u_plain': 1, 'u_mirror': miroir if reglages['u_cut'] else 1, **reglages})
        a = c[..., 3:] * opacite
        vue = vue * (1 - a) + c[..., :3] * a
    return vue


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('scene', type=Path)
    p.add_argument('sortie', type=Path)
    p.add_argument('--reseau', type=int, default=1)
    p.add_argument('--paliers', default='3,5,8,10')
    p.add_argument('--retourne', action='store_true')
    p.add_argument('--images', type=Path, default=SCRIPTS.parent / 'textures' / 'visor')
    o = p.parse_args()
    scene = np.asarray(Image.open(o.scene).convert('RGB').resize((W, H), Image.BICUBIC)).astype(np.float64) / 255
    ecran, paliers = Ecran(), [int(n) for n in o.paliers.split(',')]
    vues = [Image.fromarray((np.clip(visiere(ecran, scene, o.images, o.reseau, n, -1 if o.retourne else 1), 0, 1) * 255)
                            .astype(np.uint8)) for n in paliers]
    if len(vues) == 1:
        vues[0].save(o.sortie)
        return
    planche = Image.new('RGB', (W, H * ((len(vues) + 1) // 2) // 2))
    for i, v in enumerate(vues):
        planche.paste(v.resize((W // 2, H // 2), Image.LANCZOS), (i % 2 * W // 2, i // 2 * H // 2))
    planche.save(o.sortie)


if __name__ == '__main__':
    main()
