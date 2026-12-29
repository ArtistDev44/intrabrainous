#!/usr/bin/env python3
"""Aperçu du changement de masque (files/scripts/gasmask_swap.lua), temps par temps.

Les places, le bord du masque et la vignette viennent du vrai Lua ; le verre et les fêlures, des
vraies images et du vrai GLSL de gasmask_view.lua, exécuté hors écran (OSMesa, aucune fenêtre).

Usage : apercu_changement_masque.py SCENE.png SORTIE.png [--palier 5] [--reseau 1] [--temps 0,0.1,...]
        [--seul T] (une seule image, en 1920 x 1080) [--reduit] (mouvements réduits)
SCENE : une capture du jeu, sans masque, en 16:9.
"""
import argparse
import json
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from apercu_visiere import Ecran, GLASS_PX, H, W, lis, lisse, opaque

MOD = Path(__file__).resolve().parents[1]
LUAJIT = MOD.parent / '_reference' / 'luajit-src' / 'src' / 'luajit'
TEMPS = '0,0.08,0.16,0.22,0.28,0.45,0.60,0.66,0.72,0.82,0.90,1.10'
LUA = r'''
package.path = package.path .. ';./files/?.lua'
package.loaded['scripts/log'] = { write = print }
local view, swap = require('scripts/gasmask_view'), require('scripts/gasmask_swap')
local out = io.open(arg[1], 'wb')
for y = -swap.MY, swap.H + swap.MY - 1 do
	for x = -swap.MX, swap.W + swap.MX - 1 do
		local r, g, b, a = swap.rimAt(x, y, view.vignetteAlpha)
		if x >= 0 and x < swap.W and y >= 0 and y < swap.H then
			r, g, b, a = 3, 5, 4, view.vignetteAlpha((x + 0.5) / swap.W * 2 - 1, (y + 0.5) / swap.H * 2 - 1)
		end
		out:write(string.char(math.floor(r), math.floor(g), math.floor(b), math.floor(a)))
	end
end
out:close()
local poses = {}
for t in arg[2]:gmatch('[^,]+') do
	t = tonumber(t)
	local p = t < swap.DONE and swap.pose(t) or t >= swap.DONE and { y = 0, angle = 0, sx = 1, sy = 1 } or nil
	local x, y = swap.rows(p, 1920, 1080)
	poses[#poses + 1] = p and ('{"y":%.6f,"a":%.6f,"sx":%.6f,"sy":%.6f,"mx":[%.8f,%.8f,%.8f],"my":[%.8f,%.8f,%.8f],"f":%.4f}')
		:format(p.y, p.angle, p.sx, p.sy, x[1], x[2], x[3], y[1], y[2], y[3], swap.fade(t)) or 'null'
end
print('{"mx":' .. swap.MX .. ',"my":' .. swap.MY .. ',"on":' .. swap.ON .. ',"poses":[' .. table.concat(poses, ',') .. ']}')
'''


def lua(temps):
    with tempfile.TemporaryDirectory() as dossier:
        script, image = Path(dossier) / 'l.lua', Path(dossier) / 'i.raw'
        script.write_text(LUA, encoding='utf-8')
        fait = subprocess.run([str(LUAJIT), str(script), str(image), temps], cwd=MOD, check=True, capture_output=True, text=True)
        donnees = json.loads(fait.stdout)
        l, h = 480 + 2 * donnees['mx'], 270 + 2 * donnees['my']
        return donnees, np.frombuffer(image.read_bytes(), np.uint8).reshape(h, l, 4)


def place(image, pose, x0, y0, l, h, filtre):
    """L'image, dessinée en (x0, y0, l, h) px sur la visière, à l'endroit où la pose la met."""
    inverse = np.array([[1 + pose['mx'][0], pose['mx'][1] * W / H, pose['mx'][2] * W],
                        [pose['my'][0] * H / W, 1 + pose['my'][1], pose['my'][2] * H]])
    ih, il = image.shape[:2]
    m = np.array([[il / l, 0, -x0 * il / l], [0, ih / h, -y0 * ih / h]])
    a = np.vstack([inverse, [0, 0, 1]])
    c = (np.vstack([m, [0, 0, 1]]) @ a)[:2].ravel()
    pre = image.astype(np.float64)
    pre[..., :3] *= pre[..., 3:] / 255
    bandes = [np.asarray(Image.fromarray(pre[..., i].astype(np.float32)).transform((W, H), Image.AFFINE, tuple(c), filtre)) / 255
              for i in range(4)]
    return np.dstack(bandes)  # couleurs prémultipliées


def rendu(ecran, scene, t, pose, on, tour, mx, my, palier, reseau, reduit):
    if pose is None:
        return scene
    if reduit:
        pose = dict(pose, mx=[0, 0, 0], my=[0, 0, 0])
    force = pose['f'] if reduit else 1
    palier = palier if t < on else 0
    usure = palier / 10
    images = MOD / 'files' / 'textures' / 'visor'
    verre = lis(images / f'ds_glass_{reseau}_{palier}.png') if palier else np.ones((2, 2, 4))
    vue = ecran.rend(ecran.composite, [('ds_tex', opaque(scene)), ('u_glass', verre), ('u_ghost', opaque(scene))], {
        'u_glassOn': 1 if palier else 0, 'u_mirror': 1, 'u_dirt': lisse(.05, .9, usure) if palier else 0,
        'u_amp': (GLASS_PX * force / W, GLASS_PX * force / H), 'u_blur': (11 * force / W + 1e-6, 11 * force / H + 1e-6),
        'u_grade': .18 * (1 + 1.2 * usure), 'u_lift': .16, 'u_press': (.5, .5, 0, W / H), 'u_tube': (0, 0, 0, 0),
        'u_moveX': pose['mx'], 'u_moveY': pose['my']})[..., :3].copy()
    sx, sy = W / 480, H / 270
    couches = [(place(tour, pose, -mx * sx, -my * sy, (480 + 2 * mx) * sx, (270 + 2 * my) * sy, Image.NEAREST), force)]
    if palier:
        petit = np.asarray(Image.fromarray((vue * 255).astype(np.uint8)).resize((W // 8, H // 8), Image.BILINEAR)) / 255
        f = ecran.rend(ecran.teinte, [('ds_tex', lis(images / f'ds_crack_{reseau}_{palier}.png')), ('u_scene', opaque(petit)), ('u_glass', verre)],
                       {'u_light': (1, 1, 1), 'u_plain': 1, 'u_mirror': 1, 'u_cut': 0, 'u_lit': 1})
        couches.append((place((f * 255).astype(np.uint8), pose, 0, 0, W, H, Image.BILINEAR), .95 * force))
    for c, opacite in couches:
        vue = vue * (1 - c[..., 3:] * opacite) + c[..., :3] * opacite
    return vue


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('scene', type=Path)
    p.add_argument('sortie', type=Path)
    p.add_argument('--palier', type=int, default=5)
    p.add_argument('--reseau', type=int, default=1)
    p.add_argument('--temps', default=TEMPS)
    p.add_argument('--seul', type=float)
    p.add_argument('--reduit', action='store_true')
    o = p.parse_args()
    scene = np.asarray(Image.open(o.scene).convert('RGB').resize((W, H), Image.BICUBIC)).astype(np.float64) / 255
    temps = str(o.seul) if o.seul is not None else o.temps
    donnees, tour = lua(temps)
    ecran, vues = Ecran(), []
    for t, pose in zip((float(v) for v in temps.split(',')), donnees['poses']):
        vue = rendu(ecran, scene, t, pose, donnees['on'], tour, donnees['mx'], donnees['my'], o.palier, o.reseau, o.reduit)
        vues.append((t, Image.fromarray((np.clip(vue, 0, 1) * 255).astype(np.uint8))))
    if len(vues) == 1:
        vues[0][1].save(o.sortie)
        return
    l, h = 640, 360
    planche = Image.new('RGB', (3 * l + 8, (len(vues) + 2) // 3 * (h + 22)), (24, 26, 25))
    d = ImageDraw.Draw(planche)
    for i, (t, v) in enumerate(vues):
        x, y = i % 3 * (l + 4), i // 3 * (h + 22)
        d.text((x + 6, y + 5), f'{t:.2f} s', fill=(214, 210, 190))
        planche.paste(v.resize((l, h), Image.LANCZOS), (x, y + 20))
    planche.save(o.sortie)


if __name__ == '__main__':
    main()
