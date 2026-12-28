#!/usr/bin/env python3
"""Tableaux de l'introduction et de la fin d'ANTIDOTE : le vrai code Lua du mod, sur les vrais tableaux du jeu (jamais livres)."""
import re, sys, unittest
from pathlib import Path
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parents[1])); sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'map_antidote'))
import atelier, story_art

MOD = Path(__file__).resolve().parents[2]
# toile commune : le tableau du jeu au milieu, en bas, et le decor prolonge autour
TOILE = (864, 480)
# coin du tableau d'origine dans la toile : (x, y)
COINS = {'ds_story_city': (83, 97), 'ds_story_home': (112, 116), 'ds_story_bite': (112, 116), 'ds_story_leave': (93, 84),
         'ds_end_rest': (112, 116), 'ds_end_dawn': (83, 97)}
# ce que chaque page montre : cadre (x0, y0, x1, y1, dans le tableau d'origine) et couleurs qui doivent y etre
DETAILS = {'ds_story_city': ((340, 130, 385, 160), {(235, 194, 138), (255, 240, 210)}),       # flammes
           'ds_story_home': ((95, 120, 175, 170), {(132, 123, 112)}),                          # jours coches a la craie
           'ds_story_bite': ((160, 185, 192, 225), {(116, 12, 12), (26, 6, 9), (230, 217, 198)}),   # bandage tache
           'ds_story_leave': ((340, 180, 500, 300), {(14, 14, 22), (201, 125, 82)}),            # infectes a contre-jour
           'ds_end_rest': ((160, 185, 192, 225), {(230, 217, 198)}),                          # pansement propre
           'ds_end_dawn': ((455, 145, 490, 175), {(255, 240, 210)})}                           # le soleil se leve


class RecitLivre(unittest.TestCase):
    def test_aucune_image_de_recit_dans_le_mod(self):
        self.assertFalse((MOD / 'files' / 'textures' / 'story').exists())

    def test_chaque_image_du_recit_a_son_tableau(self):
        from recit import INTRO, FIN
        code = (MOD / 'files' / 'scripts' / 'story_painter.lua').read_text(encoding='utf-8')
        self.assertEqual({image for image, _ in INTRO + FIN}, set(re.findall(r'^\t(ds_(?:story|end)_\w+) = \{ from', code, re.M)))


@unittest.skipUnless(atelier.disponible(), 'code et images du jeu extraits absents')
class RecitPeint(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.images = story_art.tableaux()
        cls.planches = {p: Image.open(atelier.PLANCHES / (p + '.png')).convert('RGBA') for p in story_art.PLANCHES}

    def test_tailles(self): self.assertEqual({n: i.size for n, i in self.images.items()}, {n: TOILE for n in story_art.IMAGES})

    def test_toujours_la_meme_image(self):
        for nom, image in story_art.tableaux().items(): self.assertEqual(image.tobytes(), self.images[nom].tobytes(), nom)

    def test_aucune_couleur_etrangere_aux_tableaux_du_jeu(self):
        palette = {c[:3] for p in self.planches.values() for _, c in p.getcolors(1 << 24) if c[3]}
        for nom, image in self.images.items():
            self.assertFalse({c[:3] for _, c in image.getcolors(1 << 24) if c[3]} - palette, nom)

    def test_retouches_visibles(self):
        for nom, (cadre, couleurs) in DETAILS.items():
            x, y = COINS[nom]
            vues = {c[:3] for _, c in self.images[nom].crop((cadre[0] + x, cadre[1] + y, cadre[2] + x, cadre[3] + y)).getcolors(1 << 16)}
            self.assertFalse(couleurs - vues, nom)

    def test_sean_sort_son_arme_a_la_main(self):
        sean, scene = self.planches['bs_main_menu'].crop((639, 657, 767, 959)), self.images['ds_story_leave']
        boite = (85, 205, 116, 290)                                                             # mains et pistolet, rien devant
        avant, apres = sean.crop(boite), scene.crop((93 + 212 + boite[0], 84 + 99 + boite[1], 93 + 212 + boite[2], 84 + 99 + boite[3]))
        pixels = [(a[:3], b[:3]) for a, b in zip(avant.getdata(), apres.getdata()) if a[3]]
        self.assertGreater(sum(a == b for a, b in pixels), 0.6 * len(pixels))

    def test_plein_ecran_sans_trou_ni_bord(self):
        for nom, image in self.images.items():
            self.assertEqual(image.getchannel('A').getextrema(), (255, 255), nom)

    def test_les_quatre_portes(self):
        code = """
local painter = require('scripts/story_painter')
local quads, planches = {}, {}
for _, planche in ipairs({ 'bs_cutscene_art', 'bs_main_menu' }) do for n, q in pairs(cadres(planche)) do quads[n] = q end end
print(painter.DOOR)
for porte = 0, 3 do
\tpainter.DOOR = porte
\trendre('porte' .. porte, painter.paint(api, quads, planches, 'ds_story_leave'))
end
"""
        portes, texte = atelier.peindre(story_art.PLANCHES, code)
        self.assertEqual(texte.strip(), '1', 'la porte choisie : entrebâillée')
        self.assertEqual(portes['porte1'].tobytes(), self.images['ds_story_leave'].tobytes())
        self.assertEqual(len({p.tobytes() for p in portes.values()}), 4)
        for nom, image in portes.items():
            self.assertEqual(image.getchannel('A').getextrema(), (255, 255), nom)
        # le visage et l'arme restent ceux de la porte actuelle ; le bord coupe de Sean est cache
        sean = self.planches['bs_main_menu'].crop((639, 657, 767, 959))
        dx, dy = 93 + 212, 84 + 99
        for boite in ((34, 8, 88, 68), (66, 205, 116, 285)):                     # visage, mains et pistolet
            cadre = (dx + boite[0], dy + boite[1], dx + boite[2], dy + boite[3])
            opaques = [i for i, a in enumerate(sean.crop(boite).getchannel('A').getdata()) if a]
            reference = list(portes['porte0'].crop(cadre).getdata())
            for porte in (1, 2, 3):
                vus = list(portes['porte%d' % porte].crop(cadre).getdata())
                self.assertEqual([vus[i] for i in opaques], [reference[i] for i in opaques], 'porte %d, %s' % (porte, boite))
        # la coupe droite (bord gauche du dessin) passe sous le battant ; quelques pixels noirs de
        # la porte ont la meme teinte que son pull
        for porte in (1, 2, 3):
            coupe = [(c, portes['porte%d' % porte].getpixel((dx + x, dy + y))) for x in range(4) for y in range(160, 297)
                     for c in [sean.getpixel((x, y))] if c[3]]
            self.assertLess(sum(a[:3] == b[:3] for a, b in coupe), 0.35 * len(coupe), porte)

    def test_tableau_absent_redimensionne_ou_modifie_est_refuse(self):
        code = """
local painter = require('scripts/story_painter')
local pixels = require('scripts/pixels')
local function essai(change)
	local quads, planches = cadres('bs_cutscene_art'), {}
	change(quads, planches)
	local _, resultat = pcall(painter.paint, api, quads, planches, 'ds_story_home')
	print(resultat)
end
essai(function(quads) quads.art_hideout_3_alpha = nil end)
essai(function(quads) quads.art_hideout_2_alpha.w = 641 end)
essai(function(quads) quads.art_hideout_3_alpha.x = 1397 end)
-- un changement ailleurs sur la planche ne gene pas
essai(function(quads, planches)
	local planche = pixels.gameSheet(api, 'bs_cutscene_art')
	planche.data.s = planche.data.s:sub(1, -2000001) .. ('a'):rep(2000000)
	planches.bs_cutscene_art = planche
end)
"""
        lignes = atelier.peindre(['bs_cutscene_art'], code)[1].splitlines()
        self.assertIn('art_hideout_3_alpha : absent', lignes[0]); self.assertIn('art_hideout_2_alpha : absent', lignes[1])
        self.assertIn('art_hideout_3_alpha : modifi', lignes[2]); self.assertEqual(len(lignes), 4); self.assertEqual(lignes[3], '864')


if __name__ == '__main__': unittest.main()
