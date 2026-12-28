#!/usr/bin/env python3
"""Aperçu de l'arbalète montée, telle que le jeu la compose à partir des vignettes.

Reproduit weapon.lua (_prepareWeaponIcon et ses trois shaders) sur l'atlas du mod : le jeu
garde les pixels aux teintes « survol » des pièces, et ceux de l'arme présents sur elle ET sur
toutes les vignettes posées.

Usage : apercu_arbalete_montee.py [sortie.png]
"""
import os
import sys

from PIL import Image, ImageDraw

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
ATLAS = os.path.join(MOD, 'files', 'textures', 'weapons', 'ds_crossbow')
# weapons.iconPrepareShaderColorTargets.hover
CIBLES = {(231, 116, 40), (183, 38, 38)}
# créneau sélectionné, au repos, survolé : (vignette de la pièce posée par-dessus)
ETATS = {'active': 'active', 'idle': 'inactive', 'hover': 'hover'}


def sprites():
    atlas = Image.open(ATLAS + '.png').convert('RGBA')
    liste = {}
    with open(ATLAS + '.txt') as f:
        for ligne in f:
            nom, rect = ligne.split(' = ')
            x, y, w, h = map(int, rect.split())
            liste[nom] = atlas.crop((x, y, x + w, y + h))
    return liste


def composer(liste, accessoires, etat='active'):
    """L'icône que le jeu fabrique pour l'arbalète portant « accessoires »."""
    if not accessoires:
        return liste['hud_wep_ds_crossbow_' + ('active' if etat == 'active' else 'idle')]
    # _renderBaseSprite : la teinte « au repos » sert aux trois créneaux quand uiIconMods
    # manque.
    base = liste['hud_wep_ds_crossbow_idle']
    survols = [liste['hud_%s_hover' % a] for a in accessoires]
    calques = [liste['hud_%s_%s' % (a, ETATS[etat])] for a in accessoires]
    assert all(c.size == base.size for c in survols + calques), 'cadres différents'
    sortie = Image.new('RGBA', base.size, (0, 0, 0, 0))
    for y in range(base.height):
        for x in range(base.width):
            touches = int(base.getpixel((x, y))[3] > 0)
            couleur, piece = base.getpixel((x, y)), False
            for survol, calque in zip(survols, calques):
                r, v, b, a = survol.getpixel((x, y))
                if not a:
                    continue
                touches += 1
                if (r, v, b) in CIBLES:
                    piece, couleur = True, calque.getpixel((x, y))
            if piece or touches == 1 + len(accessoires):
                sortie.putpixel((x, y), couleur)
    return sortie


ACCESSOIRES = ('reddot', 'scope', 'heavy_string', 'dampers', 'cam_limbs', 'composite_limbs',
               'padded_stock', 'skeleton_stock', 'broadhead', 'steel_bolts')
TOUS = ('reddot', 'heavy_string', 'cam_limbs', 'padded_stock', 'steel_bolts')  # la capture


def planche(sortie):
    liste = sprites()
    cases = [('arme nue', composer(liste, []))]
    cases += [(a, composer(liste, ['ds_xbow_' + a])) for a in ACCESSOIRES]
    tous = ['ds_xbow_' + a for a in TOUS]
    cases += [('tous (5 poses)', composer(liste, tous)),
              ('tous, survol', composer(liste, tous, 'hover')),
              ('tous (autres)', composer(liste, ['ds_xbow_' + a for a in (
                  'scope', 'dampers', 'composite_limbs', 'skeleton_stock', 'broadhead')]))]
    echelle, largeur, hauteur = 4, 101 * 4 + 16, 37 * 4 + 28
    colonnes = 3
    im = Image.new('RGBA', (colonnes * largeur, -(-len(cases) // colonnes) * hauteur),
                   (16, 14, 24, 255))
    d = ImageDraw.Draw(im)
    for i, (nom, icone) in enumerate(cases):
        x, y = (i % colonnes) * largeur, (i // colonnes) * hauteur
        d.rectangle([x + 4, y + 4, x + largeur - 4, y + hauteur - 4], fill=(10, 36, 44, 255))
        d.text((x + 10, y + 8), nom, fill=(200, 210, 210, 255))
        grande = icone.resize((icone.width * echelle, icone.height * echelle), Image.NEAREST)
        im.alpha_composite(grande, (x + 8, y + 22))
    os.makedirs(os.path.dirname(sortie), exist_ok=True)
    im.save(sortie)


if __name__ == '__main__':
    planche(sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        MOD, '..', '_reference', 'apercu_arbalete_montee.png'))
