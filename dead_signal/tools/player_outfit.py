#!/usr/bin/env python3
"""DEAD SIGNAL : apercu de la tenue apocalyptique du personnage joueur.

La tenue est peinte DANS LE JEU, au chargement, par scripts/player_outfit_painter.lua, a
partir des images installees chez le joueur : le mod n'en livre aucune. Cet outil fait
tourner le meme code hors du jeu (tools/atelier.py), pour les essais et les apercus.

Usage : python3 player_outfit.py DOSSIER     ecrit tenue_sean.png et tenue_steve.png
        (avant / apres, cote a cote). Images tirees du jeu : usage local seulement.
"""
import os, re, sys
from PIL import Image
import atelier

SHEETS = ['bs_actor_animations', 'bs_actor_animations_iv2goons', 'bs_actor_animations_iv2cutsnpcs']
CODE = """
local pixels, painter = require('scripts/pixels'), require('scripts/player_outfit_painter')
local outfit = require('scripts/player_outfit')
local t0 = os.clock()
for _, planche in ipairs({ %s }) do
	local s = pixels.gameSheet(api, planche)
	for nom, q in pairs(cadres(planche)) do
		local qui = outfit.wearer(nom)
		if qui then
			local m = pixels.crop(api, s, q.x, q.y, q.w, q.h)
			rendre('avant/' .. nom, q.w, q.h, m.bytes)
			rendre(qui .. '/' .. nom, q.w, q.h, painter.paint(m, qui, nom))
		end
	end
end
print(os.clock() - t0)
""" % ', '.join("'%s'" % s for s in SHEETS)


def images():
    """{ 'avant/<image>': PIL, '<sean|steve>/<image>': PIL } pour toutes les images du personnage."""
    return atelier.peindre(SHEETS, CODE)[0]


def apercu(dossier):
    toutes = images(); Z = 7
    rangs = ['unarmed_idle', 'unarmed_run', 'p89_idle_breathe', '870_idle_breathe', 'ak_reload_fast', 'death_1', 'crawl', 'medkit_use', 'tknife_melee', 'vent', 'get_up']
    for qui, prefixe in (('sean', 'sean_'), ('steve', 'player_')):
        out = Image.new('RGBA', (1500, 3000), (70, 74, 80, 255)); y = 0
        for r in rangs:
            ns = sorted((n for n in toutes if re.fullmatch(qui + '/' + prefixe + r + r'_\d+', n)), key=lambda n: int(n.rsplit('_', 1)[1])); x = 4; hh = 0
            for n in ns[::max(1, len(ns) // 5)][:5]:
                for i in (toutes['avant/' + n.split('/')[1]], toutes[n]):
                    i = i.resize((i.width * Z, i.height * Z), Image.NEAREST)
                    if x + i.width > 1500: break
                    out.alpha_composite(i, (x, y)); x += i.width + 6; hh = max(hh, i.height)
                x += 14
            y += hh + 8
        out.crop((0, 0, 1500, min(3000, y))).save(os.path.join(dossier, 'tenue_%s.png' % qui))


if __name__ == '__main__':
    if len(sys.argv) != 2: sys.exit(__doc__)
    apercu(sys.argv[1])
