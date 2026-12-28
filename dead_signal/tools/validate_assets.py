#!/usr/bin/env python3
"""
DEAD SIGNAL — validation des assets et de l'integrite du mod.

Verifications (statiques, sans lancer le jeu) :
  1. Chaque PNG reference est lisible (Pillow).
  2. Chaque fichier TXT de parsing : rectangles dans les limites de l'image,
     aucun identifiant de sprite duplique, syntaxe `id = x y w h`.
     Pour les sheets `ds_*` : frames non vides, alpha binaire 0/255, encre
     minimale. Pour les sheets d'EFFETS : contenu non rogné et dimensions
     stables. Pour les sheets ZOMBIE : image ENTIÈREMENT TRANSPARENTE (le jeu la
     peint au chargement ; aucun pixel tiré du jeu n'est livré), toutes les frames
     du contrat, dims == dims vanilla et ancre (vanillaW/2+ox, vanillaH/2+oy) dans
     le canvas. Le contenu peint, lui, est contrôlé par ds_test_zombie_sprites.py.
  3. Chaque fichier reference par le code Lua existe avec exactement la meme
     casse (chemins relatifs minuscules).
  4. Aucun chemin absolu Windows/Linux dans les scripts Lua du mod.
  5. Aucun TODO / placeholder / fichier temporaire / backup dans le mod.
  6. Les fichiers de localisation fr/en contiennent les memes cles.
  7. Tous les scripts Lua passent la validation syntaxique LuaJIT (si
     luajit disponible).
  8. Fichiers UTF-8 sans BOM, fins de ligne LF pour les scripts.

Usage : python3 validate_assets.py [--mod-dir CHEMIN]
Code de sortie : 0 si tout est valide, 1 sinon.
"""
import argparse
import os
import re
import subprocess
import sys

try:
    from PIL import Image
except ImportError:
    print('ERREUR : Pillow requis (pip install Pillow)')
    sys.exit(1)

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_MOD = os.path.join(HERE, '..', 'files')

PARSING_RE = re.compile(r'^([A-Za-z0-9_]+)\s*=\s*(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s*$')

errors = []
warnings = []


def error(msg):
    errors.append(msg)
    print('ERREUR : ' + msg)


def warn(msg):
    warnings.append(msg)
    print('ATTENTION : ' + msg)


def ok(msg):
    print('OK  ' + msg)


def check_png(path):
    try:
        with Image.open(path) as img:
            img.verify()
        with Image.open(path) as img:
            return img.size
    except Exception as e:
        error(f'PNG illisible : {path} ({e})')
        return None


def check_parsing(txt_path, png_path):
    """Verifie un fichier de parsing contre son image.

    Pour les sheets `ds_*` (générées par nos outils), des contrôles
    géométriques supplémentaires garantissent la stabilité du rendu moteur.
    Sheets zombie : image vide et mise en page exacte — voir check_zombie_sheet.
    Sheets d'effets : contenu non rogné et dimensions stables dans une animation.
    """
    size = check_png(png_path)
    if not size:
        return
    W, H = size
    seen_ids = set()
    count = 0
    base = os.path.basename(png_path)
    ds_sheet = base.startswith('ds_')
    zombie_sheet = _zombie_category(base) is not None
    painted = base == 'ds_soldiers.png'  # soldats morts : vide, peinte chez le joueur
    if painted and Image.open(png_path).convert('RGBA').getextrema() != ((0, 0),) * 4:
        error(f'{base} : image non vide — le mod ne livre aucun pixel tiré du jeu')
    image = Image.open(png_path).convert('RGBA') if ds_sheet else None
    binary_alpha_ok = True
    nonempty_ok = True
    frames = []  # (sprite_id, x, y, w, h) pour les contrôles géométriques
    with open(txt_path, 'r', encoding='utf-8') as f:
        for lineno, line in enumerate(f, 1):
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            m = PARSING_RE.match(line)
            if not m:
                error(f'{os.path.basename(txt_path)}:{lineno} : syntaxe invalide : {line!r}')
                continue
            sprite_id, x, y, w, h = m.group(1), int(m.group(2)), int(m.group(3)), int(m.group(4)), int(m.group(5))
            if sprite_id in seen_ids:
                error(f'{os.path.basename(txt_path)}:{lineno} : id duplique : {sprite_id}')
            seen_ids.add(sprite_id)
            rect_valid = not (x < 0 or y < 0 or w <= 0 or h <= 0 or x + w > W or y + h > H)
            if not rect_valid:
                error(f'{os.path.basename(txt_path)}:{lineno} : rectangle hors limites '
                      f'({x},{y},{w},{h}) pour image {W}x{H} : {sprite_id}')
            elif image is not None:
                frames.append((sprite_id, x, y, w, h))
                frame = image.crop((x, y, x + w, y + h))
                if frame.getbbox() is None and not zombie_sheet and not painted:
                    nonempty_ok = False
                    error(f'{os.path.basename(txt_path)}:{lineno} : frame vide : {sprite_id}')
                histogram = frame.getchannel('A').histogram()
                if any(histogram[1:255]):
                    binary_alpha_ok = False
                    error(f'{os.path.basename(txt_path)}:{lineno} : alpha semi-transparent : {sprite_id}')
            count += 1
    if zombie_sheet:
        check_zombie_sheet(os.path.basename(txt_path), image, frames)
        image.close()
    elif image is not None and not painted:
        # --- Contrôles géométriques des sheets générées ---
        check_frame_geometry(os.path.basename(txt_path), image, frames)
        image.close()
    if count == 0:
        error(f'{os.path.basename(txt_path)} : aucune entree de parsing')
    else:
        ok(f'{os.path.basename(txt_path)} : {count} sprites valides dans {W}x{H}')
    if ds_sheet and not zombie_sheet and not painted and nonempty_ok and binary_alpha_ok:
        ok(f'{os.path.basename(txt_path)} : frames non vides, alpha binaire 0/255')


# Tolérances des contrôles géométriques (sheets ds_* hors zombie).
DIM_SPREAD_MAX = 2      # px d'écart w/h toléré dans une même animation (effets)
MIN_INK = 0.02          # ratio minimal de pixels opaques par frame
MIN_BBOX = 3            # px minimaux du rectangle de contenu (largeur/hauteur)
MARGIN_MIN = 1          # px de marge minimale contenu/bord (sheets d'effets)
CENTER_TOL = 0.25       # fraction w/h pour le centrage (contrôle générique adhoc)


def _zombie_category(name):
    """'ds_zombie_normal.txt' ou '.png' -> 'normal' (None si ce n'est pas une sheet zombie)."""
    match = re.fullmatch(r'ds_zombie_(\w+)\.(?:txt|png)', name)
    return match and match.group(1)


def check_zombie_sheet(txt_name, image, frames):
    """Sheet zombie livrée : une image vide et la mise en page que le jeu remplira.

    `calculateOriginOffset` fige originOff = (vanillaW/2+ox, vanillaH/2+oy) à
    l'enregistrement initial et les variations ne le recalculent jamais : les dims
    doivent être celles du vanilla, frame par frame.
    """
    category = _zombie_category(txt_name)
    try:
        if HERE not in sys.path:
            sys.path.insert(0, HERE)
        import zombie_sprites as zs
        specs = {s.sprite_id: s for s in zs.make_specs(category)}
    except Exception as e:  # générateur indisponible : dégradé en avertissement
        warn(f'{txt_name} : contrat zombie non vérifiable ({e})')
        specs = None
    if image.getextrema() != ((0, 0),) * 4:
        error(f'{txt_name} : image non vide — le mod ne livre aucun pixel de zombie, '
              'le jeu les peint au chargement (tools/zombie_sprites.py)')
    else:
        ok(f'{txt_name} : image vide, à peindre en jeu')
    if specs is None:
        return
    missing = sorted(set(specs) - {f[0] for f in frames})
    if missing:
        error(f'{txt_name} : {len(missing)} frame(s) absente(s), dont {missing[0]}')
    for sprite_id, _x, _y, w, h in frames:
        spec = specs.get(sprite_id)
        if spec is None:
            error(f'{txt_name} : frame inconnue du contrat : {sprite_id}')
            continue
        if (w, h) != (spec.width, spec.height):
            error(f'{txt_name} : dims TXT {w}x{h} != spec '
                  f'{spec.width}x{spec.height} : {sprite_id}')
        # Gestes subis : le moteur place l'ancre hors de l'image (la victime
        # est décalée), seules les dimensions sont contrôlables.
        if spec.anchor_in_frame and not (0 <= spec.anchor_x <= w and 0 <= spec.anchor_y <= h):
            error(f'{txt_name} : ancre ({spec.anchor_x:.1f},{spec.anchor_y:.1f}) hors du '
                  f'canvas {w}x{h} : {sprite_id}')


def check_frame_geometry(txt_name, image, frames, zombie_sheet=False):
    """Contrôles heuristiques des sheets dessinées : contenu non rogné, dimensions
    stables dans une animation et, si `zombie_sheet`, centroïde centré.
    """
    groups = {}
    for sprite_id, x, y, w, h in frames:
        frame = image.crop((x, y, x + w, y + h))
        bbox = frame.getbbox()
        if bbox is None:
            continue  # déjà signalé comme frame vide
        bw, bh = bbox[2] - bbox[0], bbox[3] - bbox[1]
        # Accessoires de l'arbalète : de petits calques posés sur elle, petits par nature.
        overlay = sprite_id.startswith('ds_xbow_') and not sprite_id.startswith('ds_xbow_hand')
        if not overlay and (bw < MIN_BBOX or bh < MIN_BBOX):
            error(f'{txt_name} : contenu minuscule ({bw}x{bh}) : {sprite_id}')
        alpha = frame.getchannel('A')
        hist = alpha.histogram()
        ink = sum(hist[1:]) / float(w * h)
        if not overlay and ink < MIN_INK:
            error(f'{txt_name} : frame quasi vide (encre {ink * 100:.1f}%) : {sprite_id}')

        margin = min(bbox[0], bbox[1], w - bbox[2], h - bbox[3])
        if margin < MARGIN_MIN:
            error(f'{txt_name} : contenu rogné au bord de la frame '
                  f'(marge {margin}) : {sprite_id}')
        if zombie_sheet:
            # Centroïde proche du centre du quad.
            px = frame.load()
            sx = sy = n = 0
            for yy in range(h):
                for xx in range(w):
                    if px[xx, yy][3] > 0:
                        sx += xx
                        sy += yy
                        n += 1
            if n:
                ddx = abs(sx / n - w / 2.0)
                ddy = abs(sy / n - h / 2.0)
                if ddx > CENTER_TOL * w or ddy > CENTER_TOL * h:
                    error(f'{txt_name} : contenu décentré '
                          f'(dx={ddx:.1f}/{w}, dy={ddy:.1f}/{h}) : {sprite_id}')
        # Regroupe par animation pour la variation de dims.
        anim = re.sub(r'_\d+$', '', sprite_id)
        groups.setdefault(anim, []).append((sprite_id, w, h))

    for anim, members in sorted(groups.items()):
        if len(members) < 2:
            continue
        ws = [m[1] for m in members]
        hs = [m[2] for m in members]
        if max(ws) - min(ws) > DIM_SPREAD_MAX or max(hs) - min(hs) > DIM_SPREAD_MAX:
            error(f'{txt_name} : variation excessive de dimensions dans '
                  f'l\'animation {anim} : w={min(ws)}..{max(ws)} '
                  f'h={min(hs)}..{max(hs)} (max {DIM_SPREAD_MAX} px)')


def iter_files(root):
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in ('.git', '__pycache__')]
        for fn in filenames:
            yield os.path.join(dirpath, fn)


def check_no_junk(mod_dir):
    junk_patterns = ('~', '.bak', '.tmp', '.swp', '.orig', '.DS_Store')
    for path in iter_files(mod_dir):
        base = os.path.basename(path)
        if any(base.endswith(p) or base.startswith(p) for p in junk_patterns):
            error(f'fichier temporaire/backup dans le mod : {path}')
        if '__pycache__' in path or base.endswith('.pyc'):
            error(f'cache Python dans le mod : {path}')
    ok('aucun fichier temporaire/backup/cache')


def check_lua_scripts(mod_dir, luajit=None):
    lua_files = [p for p in iter_files(mod_dir) if p.endswith('.lua')]
    abs_path_re = re.compile(r'([A-Za-z]:\\|/home/|/Users/|/tmp/)')
    todo_re = re.compile(r'\b(TODO|FIXME|XXX|PLACEHOLDER)\b')
    for path in lua_files:
        rel = os.path.relpath(path, mod_dir)
        with open(path, 'rb') as f:
            raw = f.read()
        if raw.startswith(b'\xef\xbb\xbf'):
            error(f'BOM UTF-8 present : {rel}')
        try:
            text = raw.decode('utf-8')
        except UnicodeDecodeError:
            error(f'encodage non UTF-8 : {rel}')
            continue
        if '\r\n' in text:
            error(f'fins de ligne CRLF (LF requis) : {rel}')
        for lineno, line in enumerate(text.split('\n'), 1):
            if abs_path_re.search(line):
                error(f'chemin absolu dans {rel}:{lineno} : {line.strip()[:80]}')
            if todo_re.search(line) and '--' not in line[:line.find(todo_re.search(line).group(0))]:
                # TODO dans du code (pas dans un commentaire de documentation)
                stripped = line.strip()
                if not stripped.startswith('--'):
                    error(f'TODO/placeholder dans le code : {rel}:{lineno}')
    ok(f'{len(lua_files)} scripts Lua verifies (chemins, BOM, CRLF, TODO)')

    if luajit:
        for path in lua_files:
            rel = os.path.relpath(path, mod_dir)
            r = subprocess.run([luajit, '-e',
                                f"local f,e=loadfile('{path}'); if not f then io.stderr:write(tostring(e)) os.exit(1) end"],
                               capture_output=True, text=True)
            if r.returncode != 0:
                error(f'syntaxe Lua invalide : {rel} : {r.stderr.strip()}')
        ok('validation syntaxique LuaJIT de tous les scripts')


def check_localization(mod_dir):
    loc_dir = os.path.join(mod_dir, 'localization')
    maps_dir = os.path.join(mod_dir, 'maps')
    files = {}
    for d in (loc_dir, maps_dir):
        if os.path.isdir(d):
            for fn in os.listdir(d):
                if fn.endswith('_localization.lua') or fn in ('fr.lua', 'en.lua'):
                    files[fn] = os.path.join(d, fn)
    # extrait les cles des tables de localisation (cle = "valeur" ou cle = 'valeur')
    key_re = re.compile(r"\[?['\"]?([A-Za-z0-9_]+)['\"]?\]?\s*=")
    keysets = {}
    for fn, path in files.items():
        with open(path, 'r', encoding='utf-8') as f:
            text = f.read()
        # ignore les commentaires Lua (-- ligne et --[[ bloc ]]) avant extraction
        text = re.sub(r'--\[\[.*?\]\]', '', text, flags=re.S)
        text = re.sub(r'--[^\n]*', '', text)
        keys = set(key_re.findall(text))
        keysets[fn] = keys
    # compare les fichiers fr/en par paires
    fr = {fn: k for fn, k in keysets.items() if 'fr' in fn.lower() or fn == 'fr.lua'}
    en = {fn: k for fn, k in keysets.items() if 'en' in fn.lower() or fn == 'en.lua'}
    if fr and en:
        fr_keys = set().union(*fr.values())
        en_keys = set().union(*en.values())
        missing_en = fr_keys - en_keys
        missing_fr = en_keys - fr_keys
        if missing_en:
            error(f'cles fr absentes en anglais : {sorted(missing_en)}')
        if missing_fr:
            error(f'cles en absentes en francais : {sorted(missing_fr)}')
        if not missing_en and not missing_fr:
            ok(f'localisation fr/en : {len(fr_keys)} cles identiques')
    else:
        warn('pas de paire fr/en de localisation trouvee (a verifier)')


def check_referenced_textures(mod_dir):
    """Verifie que les textures referencees dans le Lua existent (casse exacte)."""
    ref_re = re.compile(r"['\"](textures/[^'\"]+\.(?:png|txt))['\"]")
    missing = 0
    checked = 0
    for path in iter_files(mod_dir):
        if not path.endswith('.lua'):
            continue
        with open(path, 'r', encoding='utf-8') as f:
            text = f.read()
        for m in ref_re.finditer(text):
            ref = m.group(1)
            checked += 1
            full = os.path.join(mod_dir, ref)
            if not os.path.exists(full):
                error(f'texture referencee absente : {ref} (dans {os.path.basename(path)})')
                missing += 1
    if checked:
        ok(f'{checked} references de textures verifiees ({missing} absentes)')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--mod-dir', default=DEFAULT_MOD)
    ap.add_argument('--luajit', default=None)
    args = ap.parse_args()
    mod_dir = os.path.abspath(args.mod_dir)

    luajit = args.luajit
    if not luajit:
        for cand in (os.path.join(HERE, '..', '..', '_reference', 'luajit-src', 'src', 'luajit'),
                     '/usr/bin/luajit'):
            if os.path.exists(cand):
                luajit = cand
                break

    print(f'== validation du mod : {mod_dir} ==')
    print()

    print('-- PNG et parsing --')
    for path in sorted(iter_files(mod_dir)):
        if path.endswith('.txt') and os.path.splitext(path)[0] + '.png' and \
                os.path.exists(os.path.splitext(path)[0] + '.png'):
            check_parsing(path, os.path.splitext(path)[0] + '.png')
        elif path.endswith('.png'):
            size = check_png(path)
            if size:
                ok(f'{os.path.basename(path)} : PNG lisible {size[0]}x{size[1]}')
    print()

    print('-- scripts Lua --')
    check_lua_scripts(mod_dir, luajit)
    print()

    print('-- localisation --')
    check_localization(mod_dir)
    print()

    print('-- references de textures --')
    check_referenced_textures(mod_dir)
    print()

    print('-- propret du paquet --')
    check_no_junk(mod_dir)
    print()

    print('== bilan ==')
    if errors:
        print(f'{len(errors)} ERREUR(S), {len(warnings)} avertissement(s)')
        sys.exit(1)
    print(f'0 erreur, {len(warnings)} avertissement(s) — assets VALIDES')
    sys.exit(0)


if __name__ == '__main__':
    main()
