#!/usr/bin/env python3
"""Planches avant/après du délabrement, rendues hors jeu avec les textures du joueur et le
code du mod (scripts/patina.lua et scripts/decay.lua, par apercu_delabrement.lua). Les images
produites contiennent des pixels du jeu : elles restent locales (diagnostics/, ignoré par git).

Usage : apercu_delabrement.py [dossier de sortie]"""
import math
import os
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from PIL import Image, ImageDraw

ICI = os.path.dirname(os.path.abspath(__file__))
MOD = os.path.join(ICI, '..')
RACINE = os.path.join(MOD, '..')
sys.path.insert(0, os.path.join(ICI, 'map_antidote'))
import render_map as R  # noqa: E402

SORTIE = os.path.join(RACINE, 'diagnostics', 'delabrement')
LUAJIT = os.path.join(RACINE, '_reference', 'luajit-src', 'src', 'luajit')
FILES = os.path.join(MOD, 'files')
JEU = ['bs_floors_walls', 'bs_objects', 'bs_garage_doors', 'bs_object_animations', 'bs_effects']
MODS = ['ds_world', 'ds_metro', 'ds_horror', 'ds_planks', 'ds_turrets', 'ds_doors']
PROPS = {'map_obstacle', 'map_obstacle_aim', 'map_obstacle_visblocker', 'map_decor', 'door',
         'interactable_object', 'sitable_object', 'dumpster', 'closet', 'vending_machine', 'security_monitor'}


def chemin(feuille):
    base = R.FEUILLES if feuille in JEU else os.path.join(FILES, 'textures', 'world')
    return os.path.join(base, feuille + '.png')


def cadres(feuille):
    out = {}
    for ligne in open(chemin(feuille)[:-4] + '.txt', encoding='utf-8', errors='replace'):
        m = re.match(r'(.+?) = (\d+) (\d+) (\d+) (\d+)', ligne)
        if m:
            out[m[1]] = tuple(map(int, m.groups()[1:]))
    return out


def lua(*args):
    return subprocess.run([LUAJIT, os.path.join(ICI, 'apercu_delabrement.lua'), *args], cwd=FILES,
                          check=True, capture_output=True, text=True).stdout.split()


def patiner(dossier):
    """{ feuille : (avant, après, cadres) }, et le temps de peinture de chaque planche."""
    feuilles, temps = {}, {}
    for f in JEU + MODS:
        avant = Image.open(chemin(f)).convert('RGBA')
        q = cadres(f)
        vus, liste, brut = set(), [], []
        for nom in sorted(q):
            x, y, w, h = q[nom]
            if (x, y, w, h) not in vus and w and h and x + w <= avant.width and y + h <= avant.height:
                vus.add((x, y, w, h))
                liste.append((nom, x, y, w, h))
                brut.append(avant.crop((x, y, x + w, y + h)).tobytes())
        base = os.path.join(dossier, f)
        with open(base + '.txt', 'w') as fd:
            fd.writelines('%s\t%s\t%d\t%d\n' % (f, n, w, h) for n, _, _, w, h in liste)
        with open(base + '.raw', 'wb') as fd:
            fd.write(b''.join(brut))
        n, t = lua('patine', base, base + '.out')
        temps[f] = (int(n), float(t))
        apres, data, pos = avant.copy(), open(base + '.out', 'rb').read(), 0
        for _, x, y, w, h in liste:
            apres.paste(Image.frombytes('RGBA', (w, h), data[pos:pos + w * h * 4]), (x, y))
            pos += w * h * 4
        assert apres.getchannel('A').tobytes() == avant.getchannel('A').tobytes(), 'transparence changée : ' + f
        feuilles[f] = (avant, apres, q)
    return feuilles, temps


# ------------------------------------------------------------------ inventaire par famille
INVENTAIRE = [
    ('Sols intérieurs', 'bs_floors_walls', ['wood_1', 'floor_parquet1_1_1', 'carpet_1', 'tile_1', 'marble_inner_1', 'floor_office_1', 'bathroom_tile_1', 'Interior_ground_plank_horizontal_1']),
    ('Sols extérieurs, eau', 'bs_floors_walls', ['road_1', 'asphalt_1', 'sidewalk_1', 'concrete_1', 'dirt_1', 'grass_1', 'water_1', 'pool_1']),
    ('Toits', 'bs_floors_walls', ['roof_1', 'roof_1_side_1', 'roof_1_corner_1', 'roof_2_fill_1', 'roof_2_side_1']),
    ('Murs, vitres, clôtures', 'bs_floors_walls', ['Wall_High_1111', 'Wall_High_a_1010', 'brick_inner_1', 'stone_inner_1', 'wall_window_0101', 'wall_fence_0101', 'wall_bush_1111', 'railing_thick_0101']),
    ('Véhicules', 'bs_objects', ['Car_1', 'Car_1_var_1', 'Car_2', 'Car_3', 'police_car_1', 'forklift_1_body']),
    ('Bois', 'bs_objects', ['table_office_1', 'Table_wood_1x2_1', 'bookshelf_1', 'cupboard_oak_closed_1', 'Box_1', 'Pallet_1', 'bench_1', 'closet_office_1']),
    ('Tissus', 'bs_objects', ['sofa_3x1_21_joinable_start', 'Sofa_1x1_1', 'bed_1', 'mattress_single_1', 'fancy_bed_1', 'carpet_1', 'office_chair_1', 'beanbag_1']),
    ('Métal, électroménager', 'bs_objects', ['locker_1', 'barrel_1', 'Fridge_1_top', 'Kitchen_stove_1', 'vending_machine_nice1', 'server_rack_1', 'street_dumpster_1', 'roadblock_1', 'Trash_can_1']),
    ('Sanitaires', 'bs_objects', ['toilet', 'sink_fresh_1', 'bathtub', 'Kitchen_sink_1', 'jacuzzi_1', 'prison_toilet_1']),
    ('Écrans, vitres, verre', 'bs_objects', ['Monitor_flat_1', 'tv_1', 'display_1', 'glass_table1', 'aquarium_1', 'mirror_bathroom_1', 'vase_1']),
    ('Végétation', 'bs_objects', ['Tree_big', 'Tree_medium', 'bush_1', 'plant_1', 'big_plant_1', 'palm_tree_1']),
    ('Portes', 'bs_objects', ['Door_wood_1', 'Door_wood_2', 'Door_metal_1', 'door_office_1_1_damaged', 'elevator_door_medium_1']),
    ('Portes de garage', 'bs_garage_doors', ['garage door_medium_1', 'garage door_large_1']),
    ('Divers', 'bs_objects', ['Statue_5_Knight', 'piano_1', 'billiard_1', 'casino_slots_1', 'photocopier', 'printer', 'papers', 'Clothes_1', 'machinery']),
    ('À ramasser (très légèrement)', 'bs_objects', ['world_glock17', 'world_ak103', '9x19mm_box', 'aid_kit', 'keycard_1', 'money_stack_green_1', 'magazine_ak103', 'Bandages_1']),
    ('Décor du mod : ANTIDOTE', 'ds_world', ['ds_tank', 'ds_truck', 'ds_sandbags_1', 'ds_car_burnt_1', 'ds_wire_1']),
    ('Décor du mod : métro', 'ds_metro', ['ds_metro_car', 'ds_metro_suitcase_1', 'ds_metro_rail']),
    ('Décor du mod : horreur, tourelles', 'ds_horror', ['ds_h_counter', 'ds_h_bed', 'ds_h_wardrobe_ajar', 'ds_h_pew']),
    ('Barricades, restes de portes', 'ds_doors', ['ds_door_wood_leaf', 'ds_door_metal_leaf', 'ds_door_office_half']),
]


COUVERTURE = [
    'COUVERT : toutes les images de bs_floors_walls (sols, murs, vitres, clôtures, toits, eau), bs_objects (meubles, objets, véhicules,',
    '  portes, végétation, écrans, objets à ramasser : à peine), bs_garage_doors, bs_object_animations (liquides), éclats de porte et',
    '  portes de placard de bs_effects ; planches du mod ds_world, ds_metro, ds_horror, ds_planks, ds_turrets, ds_doors.',
    'NON TOUCHÉ : personnages et infectés, corps du décor (planches de personnages : leur apparence propre) ; interface, portraits,',
    '  illustrations, menu, cinématiques (ce ne sont pas des objets du monde) ; arme tenue ; effets passagers (tirs, pluie, fumée,',
    '  explosions, sang, impacts) ; taches de bs_decals (déjà de la saleté) ; icônes de world_sprites ; lumières.',
    'LIMITES : deux objets avec la même image ont la même usure ; aucun meuble n\'est déplacé (collisions, sauvegardes) : les',
    '  renversements sont des débris posés au sol ; les arbres nus, déjà noirs, changent à peine.',
]


def inventaire(feuilles, sortie):
    Z, LARGE = 3, 1500
    lignes, y = [], 8
    for titre, f, noms in INVENTAIRE:
        avant, apres, q = feuilles[f]
        # un nom absent : la première image de la même série
        choisis = []
        for n in noms:
            racine = re.sub(r'(_\d+)+$', '', n).lower()
            proches = [k for k in sorted(q) if k.lower().startswith(racine + '_') or k.lower() == racine]
            trouve = n if n in q else (proches[0] if proches else None)
            if trouve and trouve not in choisis:
                choisis.append(trouve)
            elif not trouve:
                print('inventaire : image absente', n)
        noms = choisis
        paires, x, haut, pos = [], 8, 0, []
        for n in noms:
            cx, cy, w, h = q[n]
            z = 6 if w <= 20 and h <= 20 else (2 if max(w, h) > 80 else Z)
            a = avant.crop((cx, cy, cx + w, cy + h)).resize((w * z, h * z), Image.NEAREST)
            b = apres.crop((cx, cy, cx + w, cy + h)).resize((w * z, h * z), Image.NEAREST)
            large = a.width * 2 + 4
            if x + large > LARGE and x > 8:
                x, y_off = 8, haut + 10
                pos.append(y_off)
                haut = y_off
            y0 = pos[-1] if pos else 0
            paires.append((x, y0, a, b))
            x += large + 18
            haut = max(haut, y0 + a.height)
        lignes.append((y, titre, paires))
        y += 22 + haut + 16
    planche = Image.new('RGB', (LARGE, y + 8 + 17 * len(COUVERTURE)), (62, 60, 58))
    d = ImageDraw.Draw(planche)
    for i, texte in enumerate(COUVERTURE):
        d.text((8, y + 17 * i), texte, fill=(255, 255, 255))
    for y, titre, paires in lignes:
        d.text((8, y), titre + '  (avant | après)', fill=(235, 225, 190))
        for x, y0, a, b in paires:
            planche.paste(a, (x, y + 18 + y0), a)
            planche.paste(b, (x + a.width + 4, y + 18 + y0), b)
    planche.save(os.path.join(sortie, 'inventaire_avant_apres.png'))


# ------------------------------------------------------------------ scènes de cartes
def textures(feuilles, apres):
    tex = R.Textures([os.path.join(FILES, 'textures', 'world')])
    for f, (a, b, _) in feuilles.items():
        tex.im[os.path.join(os.path.dirname(chemin(f)), f + '.png')] = b if apres else a
    return tex


def decrire(m, reg, tex, fichier):
    W, H = m['width'], m['height']
    S = W + 1
    noms = {f['id']: (f['name'] + ' ' + str(f.get('surfaceType') or '')).lower() for f in reg['floors']}
    sol, mur = [' '] * (W * H), ['0'] * (W * H)
    toits = {i for i, v in (m.get('roofs') or []) if v} if isinstance(m.get('roofs'), list) else set()
    dehors = ('road', 'asphalt', 'sidewalk', 'pavement', 'grass', 'dirt', 'roof_')
    for i, t in m['tiles']:
        x, y = i % S - 1, i // S - 1
        n = noms.get(t, '')
        if 0 <= x < W and 0 <= y < H and n and not any(k in n for k in ('water', 'no_tile', 'black')):
            sol[y * W + x] = 'i' if i in toits or not any(k in n for k in dehors) else 'o'
    for i, v in m['walls']:
        x, y = i % S - 1, i // S - 1
        if v and 0 <= x < W and 0 <= y < H:
            mur[y * W + x] = '1'
    lignes = ['%d %d 4242' % (W, H), ''.join(sol), ''.join(mur)]
    for g in m['objects']:
        if g['class'] not in PROPS:
            continue
        for d in g['data']:
            nom = d.get('quad') if isinstance(d.get('quad'), str) else ''
            q = tex.q.get(nom, (0, 0, 0, 16, 16))
            w, h = int(d.get('w') or q[3]), int(d.get('h') or q[4])
            porte = g['class'] == 'door'
            if 'x' in d:
                lignes.append('%s\t%s\t%.1f\t%.1f\t%d\t%d' % (g['class'], nom, d['x'] + (0 if porte else w / 2),
                                                             d['y'] + (0 if porte else h / 2), w, h))
    open(fichier, 'w').write('\n'.join(lignes) + '\n')


def poser(image, tex, decals, couches, box):
    x0, y0 = box[0] * 16, box[1] * 16
    for couche, nom, x, y, angle, alpha in decals:
        if couche not in couches or not (x0 - 40 < x < box[2] * 16 + 40 and y0 - 40 < y < box[3] * 16 + 40):
            continue
        im = tex.get(nom)
        if im is None:
            continue
        if angle:
            im = im.rotate(-math.degrees(angle), expand=True, resample=Image.NEAREST)
        if alpha < 1:
            im = im.copy()
            im.putalpha(im.getchannel('A').point(lambda v: int(v * alpha)))
        px, py = round(x - im.width / 2 - x0), round(y - im.height / 2 - y0)
        if px + im.width <= 0 or py + im.height <= 0 or px >= image.width or py >= image.height:
            continue
        if px < 0 or py < 0:
            im = im.crop((max(0, -px), max(0, -py), im.width, im.height))
            px, py = max(0, px), max(0, py)
        image.alpha_composite(im, (px, py))


def scene(m, reg, tex, box, decals=None):
    """Même ordre qu'en jeu : sols, décalques, débris, objets et murs, puis lierre des murs."""
    sols = dict(m, walls=[], objects=[])
    reste = dict(m, tiles=[])
    base = R.render(sols, reg, box, tex=tex)
    if decals:
        poser(base, tex, decals, {1, 2}, box)
    dessus = R.render(reste, reg, box, tex=tex)
    # le fond uni du second rendu redevient transparent
    fond = (8, 9, 11, 255)
    dessus.putdata([(0, 0, 0, 0) if p == fond else p for p in dessus.getdata()])
    base.alpha_composite(dessus)
    if decals:
        poser(base, tex, decals, {3}, box)
    return base


def cadrage(m, classes, taille):
    """Fenêtre (cases) la plus riche en objets des classes données (motifs de nom d'image)."""
    pts = [(d['x'] / 16, d['y'] / 16) for g in m['objects'] if g['class'] in PROPS for d in g['data']
           if 'x' in d and re.search(classes, str(d.get('quad')))]
    w, h = taille

    def score(p):
        return sum(abs(q[0] - p[0]) < w / 2 and abs(q[1] - p[1]) < h / 2 for q in pts)
    cx, cy = max(pts[::max(1, len(pts) // 400)], key=score)
    x0 = max(0, min(m['width'] - w, int(cx - w / 2)))
    y0 = max(0, min(m['height'] - h, int(cy - h / 2)))
    return (x0, y0, x0 + w, y0 + h)


def main():
    sortie = sys.argv[1] if len(sys.argv) > 1 else SORTIE
    os.makedirs(sortie, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        feuilles, temps = patiner(tmp)
        for f, (n, t) in temps.items():
            print('%-22s %5d images  %6.0f ms' % (f, n, t * 1000))
        print('total %d images, %.0f ms (LuaJIT, hors envoi à la carte graphique)'
              % (sum(n for n, _ in temps.values()), 1000 * sum(t for _, t in temps.values())))
        inventaire(feuilles, sortie)
        reg = R.registre()
        avant, apres = textures(feuilles, False), textures(feuilles, True)
        jeu = os.path.join(RACINE, '_reference', 'game_extracted', 'maps')
        cartes = os.path.join(FILES, 'maps')
        for nom, dossier, motif in (('antidote_dehors', cartes, r'Car_|ds_tank|ds_truck'),
                                    ('quarantaine', cartes, r'Car_|sofa|table'),
                                    ('chapitre_jeu_interieur', jeu, r'sofa|bed|table|toilet'),
                                    ('chapitre_jeu_rue', jeu, r'Car_|dumpster|Trash')):
            source = {'antidote_dehors': 'antidote', 'quarantaine': 'quarantine',
                      'chapitre_jeu_interieur': 'iv2_map12', 'chapitre_jeu_rue': 'iv2_map0'}[nom]
            m = R.load_gdsmap(os.path.join(dossier, source + '.gdsmap'))
            fiche = os.path.join(tmp, nom + '.map')
            decrire(m, reg, avant, fiche)
            stats = lua('carte', fiche, fiche + '.out')
            print(nom, '%dx%d : %s au sol, %s aux murs, %s débris, placement %s s'
                  % (m['width'], m['height'], *stats))
            decals = []
            for ligne in open(fiche + '.out'):
                c, n, x, y, a, al = ligne.rstrip('\n').split('\t')
                decals.append((int(c), n, float(x), float(y), float(a), float(al)))
            box = cadrage(m, motif, (48, 32))
            a, b = scene(m, reg, avant, box), scene(m, reg, apres, box, decals)
            a, b = (im.resize((im.width * 2, im.height * 2), Image.NEAREST) for im in (a, b))
            planche = Image.new('RGB', (a.width * 2 + 24, a.height + 30), (30, 28, 26))
            d = ImageDraw.Draw(planche)
            d.text((8, 8), nom + ' : avant', fill=(235, 225, 190))
            d.text((a.width + 24, 8), 'après (mode zombie)', fill=(235, 225, 190))
            planche.paste(a.convert('RGB'), (0, 30))
            planche.paste(b.convert('RGB'), (a.width + 24, 30))
            planche.save(os.path.join(sortie, nom + '_avant_apres.png'))


if __name__ == '__main__':
    main()
