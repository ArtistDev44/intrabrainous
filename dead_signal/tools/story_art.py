#!/usr/bin/env python3
"""DEAD SIGNAL : apercu des tableaux de l'introduction et de la fin d'ANTIDOTE.

Ils sont peints DANS LE JEU, au debut de la partie, par scripts/story_painter.lua, a partir
des tableaux installes chez le joueur : le mod n'en livre aucun. Cet outil fait tourner le
meme code hors du jeu (tools/atelier.py).

Usage : python3 story_art.py DOSSIER     ecrit <image>.png, <image>_x2.png et <image>_ecran.png
        (en 1920x1080, avec le texte du recit). Images tirees du jeu : usage local seulement.

Depuis un autre outil :  from story_art import tableaux
                         tableaux()['ds_story_leave']     # PIL RGBA, 864x480 (toile plein écran)
"""
import os, sys, textwrap
from PIL import Image, ImageDraw, ImageFont
import atelier

PLANCHES = ['bs_cutscene_art', 'bs_main_menu']
IMAGES = ['ds_story_city', 'ds_story_home', 'ds_story_bite', 'ds_story_leave', 'ds_end_rest', 'ds_end_dawn']
FONDS = {'ds_story_city': (10, 8, 13), 'ds_story_leave': (7, 27, 34), 'ds_end_dawn': (20, 15, 25)}  # painter.PAGES ; sinon celui des recits de la planque
CODE = """
local painter = require('scripts/story_painter')
local quads, planches = {}, {}
for _, planche in ipairs({ %s }) do for nom, q in pairs(cadres(planche)) do quads[nom] = q end end
for _, image in ipairs({ %s }) do
	local debut = os.clock()
	local w, h, octets = painter.paint(api, quads, planches, image)
	print(('%%s %%dx%%d %%.3f s'):format(image, w, h, os.clock() - debut))
	rendre(image, w, h, octets)
end
"""


def tableaux(noms=IMAGES):
    """{ nom: image PIL RGBA }, a la taille du tableau (un pixel du jeu = un pixel)."""
    liste = lambda l: ', '.join("'%s'" % x for x in l)
    images, texte = atelier.peindre(PLANCHES, CODE % (liste(PLANCHES), liste(noms)))
    print(texte, end='')
    return images


def pose(nom, image):
    fond = Image.new('RGBA', image.size, FONDS.get(nom, (15, 20, 27)) + (255,)); fond.alpha_composite(image)
    return fond.convert('RGB')


def ecran(nom, image, texte):
    """La page comme narration_background.lua la compose : echelle 2 dans une interface de 1280x720, posee en bas."""
    e = 1.5; out = Image.new('RGB', (1920, 1080), FONDS.get(nom, (15, 20, 27)))
    im = pose(nom, image); im = im.resize((int(im.width * 2 * e), int(im.height * 2 * e)), Image.NEAREST)
    out.paste(im, ((1920 - im.width) // 2, 1080 - im.height))
    d = ImageDraw.Draw(out, 'RGBA'); f = ImageFont.truetype('DejaVuSans.ttf', int(16 * e)); m = int(80 * e)
    t = '\n'.join(textwrap.wrap(texte, 62)); b = d.multiline_textbbox((0, 0), t, font=f); w, h = b[2], b[3]
    x, y = (1920 - m - w if nom in ('ds_story_leave', 'ds_end_dawn') else m), 1080 - h - m
    d.rounded_rectangle((x - 5, y - 5, x + w + 5, y + h + 5), 9, (0, 0, 0, 150)); d.multiline_text((x, y), t, font=f, fill=(255, 255, 255))
    return out


if __name__ == '__main__':
    if len(sys.argv) != 2: sys.exit(__doc__)
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'map_antidote'))
    from recit import INTRO, FIN
    textes = {image: lignes[0][1] for image, lignes in INTRO + FIN}
    for nom, image in tableaux().items():
        im = pose(nom, image); chemin = os.path.join(sys.argv[1], nom)
        im.save(chemin + '.png'); im.resize((im.width * 2, im.height * 2), Image.NEAREST).save(chemin + '_x2.png')
        ecran(nom, image, textes.get(nom, '')).save(chemin + '_ecran.png')
