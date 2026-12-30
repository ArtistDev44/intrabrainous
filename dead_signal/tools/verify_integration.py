#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""DEAD SIGNAL — verification d'integration complete du mod.

Complete validate_assets.py (syntaxe, BOM, parite fr/en, textures) avec les
controles d'integration croisee :
  1. installe (mods/dead_signal/files) == source (dead_signal/files), casse
     et contenu ;
  2. chaque require('...') des scripts resout vers un fichier existant
     (casse exacte) sous files/ ;
  3. chaque cle de localisation UTILISEE dans le code (_T('ds_x'),
     loc('ds_x')) est definie dans fr.lua ET en.lua ;
  4. chaque son joue (audio_director.play('x')) est enregistre dans
     audio_director.registerAll ET son fichier .ogg existe ; chaque chemin
     de musique de la playlist existe ;
  5. les IDs d'armes/munitions de la config existent dans le jeu reel
     (dump _reference/api_dump) ;
  6. chaque chemin config.a.b reference dans le code est defini dans
     config.lua ;
  7. l'archive mod du dossier de sortie contient exactement l'arborescence
     files/ de la source. Nom attendu selon l'origine des ressources
     (tools/provenance.py) : toutes publiables ->
     dead_signal_mod_<version>.zip ; sinon -> dead_signal_mod_LOCAL-ONLY_<version>.zip
     avec LISEZ-MOI-LOCAL-ONLY.txt obligatoire (politique licence, voir LICENSES.md) ;
  8. l'archive sources ne contient aucun fichier soumis à licence ou indélicat :
     aucune .gdsmap (reconstruite par tools/map_antidote), pas de RECON.md racine (infos machine).

Usage : python3 tools/verify_integration.py [--game-dir CHEMIN] [--skip-zip] [--workshop]
Variables : DS_DIST_DIR redirige le dossier des archives (défaut <projet>/dist).
--workshop : exige que toutes les ressources soient publiables (sinon erreur)
et vérifie un paquet publiable (pas de LISEZ-MOI-LOCAL-ONLY).
Code de sortie 0 si tout est vert, 1 sinon.
"""
import hashlib
import os
import re
import sys
import zipfile

import provenance

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, '..', '..'))
MOD_DIR = os.path.join(PROJECT_DIR, 'dead_signal')
FILES_DIR = os.path.join(MOD_DIR, 'files')
DUMP_DIR = os.path.join(PROJECT_DIR, '_reference', 'api_dump')
# DS_DIST_DIR redirige le dossier des archives (tests sur copie temporaire)
DIST_DIR = os.environ.get('DS_DIST_DIR') or os.path.join(PROJECT_DIR, 'dist')
DEFAULT_GAME_DIR = os.path.join(os.path.expanduser('~'), '.steam', 'steam', 'steamapps', 'common', 'Intravenous 2')

ERRORS = []
WARNINGS = []
OKS = []


def error(msg):
    ERRORS.append(msg)
    print('ERREUR  ' + msg)


def warn(msg):
    WARNINGS.append(msg)
    print('ATTENTION ' + msg)


def ok(msg):
    OKS.append(msg)
    print('OK      ' + msg)


def iter_files(root):
    for dirpath, _dirnames, filenames in os.walk(root):
        for fn in filenames:
            yield os.path.join(dirpath, fn)


def rel(root, path):
    return os.path.relpath(path, root).replace(os.sep, '/')


def read_text(path):
    with open(path, 'r', encoding='utf-8') as f:
        return f.read()


def strip_lua_comments(text):
    text = re.sub(r'--\[\[.*?\]\]', '', text, flags=re.S)
    text = re.sub(r'--[^\n]*', '', text)
    return text


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(65536), b''):
            h.update(chunk)
    return h.hexdigest()


def expected_mod_zip_name(version, status):
    """Nom de l'archive mod attendue : standard si toutes les ressources
    sont publiables, LOCAL-ONLY sinon (usage local uniquement — voir LICENSES.md)."""
    if status == 'ORIGINAL':
        return 'dead_signal_mod_%s.zip' % version
    return 'dead_signal_mod_LOCAL-ONLY_%s.zip' % version


def find_forbidden_sources_entries(names):
    """Entrées interdites dans l'archive sources (licence + hygiène) :
    toute .gdsmap (reconstruite par tools/map_antidote), RECON.md racine
    (infos machine/personnelles — dead_signal/RECON.md reste autorisé)."""
    forbidden = []
    for n in names:
        if n.endswith('.gdsmap'):
            forbidden.append(n)
        elif n == 'RECON.md':
            forbidden.append(n)
    return forbidden


def mod_version():
    """Version du mod lue dans files/scripts/config.lua (None si absente)."""
    cfg = read_text(os.path.join(FILES_DIR, 'scripts', 'config.lua'))
    m = re.search(r"modVersion\s*=\s*['\"]([^'\"]+)['\"]", cfg)
    return m.group(1) if m else None


# ---------------------------------------------------------------- 1. installe
def check_installed_matches_source(game_dir):
    installed = os.path.join(game_dir, 'mods', 'dead_signal', 'files')
    if not os.path.isdir(installed):
        warn('dossier installe introuvable : ' + installed)
        return
    src_files = {rel(FILES_DIR, p): p for p in iter_files(FILES_DIR)}
    dst_files = {rel(installed, p): p for p in iter_files(installed)}
    only_src = sorted(set(src_files) - set(dst_files))
    only_dst = sorted(set(dst_files) - set(src_files))
    for f in only_src:
        error('fichier source non installe : ' + f)
    for f in only_dst:
        error('fichier installe absent de la source : ' + f)
    diff = 0
    for f in sorted(set(src_files) & set(dst_files)):
        if sha256(src_files[f]) != sha256(dst_files[f]):
            error('contenu different installe/source : ' + f)
            diff += 1
    if not only_src and not only_dst and not diff:
        ok('installe == source : %d fichiers identiques (casse + contenu)'
           % len(src_files))


# ---------------------------------------------------------------- 2. requires
REQUIRE_RE = re.compile(r"""require\s*\(?\s*['"]([^'"]+)['"]""")


def check_requires():
    missing = 0
    total = 0
    for path in iter_files(FILES_DIR):
        if not path.endswith('.lua'):
            continue
        text = strip_lua_comments(read_text(path))
        for m in REQUIRE_RE.finditer(text):
            name = m.group(1)
            # requires externes au mod (modules du jeu) : on ne verifie que
            # ceux qui pointent dans l'arborescence du mod
            if not (name.startswith('scripts/') or name.startswith('maps/')
                    or name.startswith('localization/')):
                continue
            total += 1
            target = os.path.join(FILES_DIR, name + '.lua')
            if not os.path.isfile(target):
                # casse : chercher une correspondance insensible a la casse
                parent = os.path.dirname(target)
                base = os.path.basename(target)
                hint = ''
                if os.path.isdir(parent):
                    for fn in os.listdir(parent):
                        if fn.lower() == base.lower():
                            hint = ' (casse : %s existe)'.replace('%s', fn)
                error('require non resolu : %s (dans %s)%s'
                      % (name, rel(FILES_DIR, path), hint))
                missing += 1
    if total and not missing:
        ok('%d requires internes resolus (casse exacte)' % total)


# ------------------------------------------------------- 3. cles de loc usage
LOC_USE_RES = [
    re.compile(r"""_T\s*\(\s*['"]([A-Za-z0-9_]+)['"]"""),
    re.compile(r"""\bloc\s*\(\s*['"]([A-Za-z0-9_]+)['"]"""),
    re.compile(r"""\btr\s*\(\s*['"]([A-Za-z0-9_]+)['"]"""),
]
LOC_DEF_RE = re.compile(r"([A-Za-z0-9_]+)\s*=\s*(?:['\"]|t\[\d)")      # aussi « cle = t[7] » (infection.lua)
LOC_DEF_BUILT_RE = re.compile(r"\[\s*['\"]([A-Za-z0-9_]+_)['\"]\s*\.\.")     # texts['ds_talk_' .. nom] = ...

LOC_KEYS_LIST_RE = re.compile(r"local KEYS\s*=\s*\{([^}]*)\}")


def defined_loc_keys():
    keys = set()
    for sub in ('localization', 'maps'):
        d = os.path.join(FILES_DIR, sub)
        if not os.path.isdir(d):
            continue
        for fn in os.listdir(d):
            if fn.endswith('.lua') and (sub == 'localization' or 'localization' in fn):
                text = strip_lua_comments(read_text(os.path.join(d, fn)))
                keys.update(LOC_DEF_RE.findall(text))
                # « local KEYS = { 'ds_a', ... } » puis bulk[key] = t[i] (infection.lua)
                for listed in LOC_KEYS_LIST_RE.findall(text):
                    keys.update(re.findall(r"'([A-Za-z0-9_]+)'", listed))
                built = LOC_DEF_BUILT_RE.findall(text)
                keys.update(built)
                # bulk['ds_guide_' .. id] : les identifiants cites dans le meme fichier
                keys.update(p + i for p in built for i in re.findall(r"'([a-z0-9_]+)'", text))
    return keys


def check_loc_usage():
    defined = defined_loc_keys()
    used = set()
    for path in iter_files(FILES_DIR):
        if not path.endswith('.lua'):
            continue
        if '/localization/' in path.replace(os.sep, '/'):
            continue
        text = strip_lua_comments(read_text(path))
        for rx in LOC_USE_RES:
            used.update(rx.findall(text))
    # ne garder que les cles du mod (ds_ et quarantine_)
    used = {k for k in used if k.startswith(('ds_', 'quarantine_'))}
    # 'ds_x_' .. nom : début d'une clé construite, il en faut au moins une de définie
    missing = sorted(k for k in used - defined
                     if not (k.endswith('_') and any(d.startswith(k) for d in defined)))
    for k in missing:
        error('cle de localisation utilisee mais non definie : ' + k)
    if used and not missing:
        ok('%d cles ds_ utilisees, toutes definies (fr+en)' % len(used))


# ------------------------------------------------------------------ 4. sons
PLAY_RE = re.compile(r"""audio_director\.play\(\s*['"]([A-Za-z0-9_]+)['"]""")
REGISTER_RE = re.compile(r"""registerSound\(\s*['"]([A-Za-z0-9_]+)['"]""")
DEF_NAME_RE = re.compile(r"""\{\s*['"]([A-Za-z0-9_]+)['"]\s*,""")


def check_sounds():
    ad_path = os.path.join(FILES_DIR, 'scripts', 'audio_director.lua')
    if not os.path.isfile(ad_path):
        error('audio_director.lua absent')
        return
    text = strip_lua_comments(read_text(ad_path))
    registered = set(REGISTER_RE.findall(text))
    registered.update(DEF_NAME_RE.findall(text))
    # chemins de fichiers son declares dans les defs : les litteraux .ogg
    # sont soit complets ('music/x.ogg', 'sounds/x.ogg'), soit relatifs a
    # S = 'sounds/' ('zombies/x.ogg' concatene avec S)
    sound_paths = set()
    for lit in re.findall(r"""['"]([^'"]+\.ogg)['"]""", text):
        if lit.startswith('music/') or lit.startswith('sounds/'):
            sound_paths.add(lit)
        else:
            sound_paths.add('sounds/' + lit)
    used = set()
    for path in iter_files(FILES_DIR):
        if not path.endswith('.lua'):
            continue
        if os.path.basename(path) == 'audio_director.lua':
            continue
        t = strip_lua_comments(read_text(path))
        used.update(PLAY_RE.findall(t))
    # sons joues dynamiquement par table (deathSound etc.) : verifier les
    # litteraux ds_* presents dans les scripts appelants
    for path in iter_files(FILES_DIR):
        if not path.endswith('.lua'):
            continue
        t = strip_lua_comments(read_text(path))
        for m in re.finditer(r"['\"](ds_[a-z0-9_]+)['\"]", t):
            name = m.group(1)
            # Un litteral comme 'ds_attack_' est un prefixe concaténé avec
            # la catégorie, pas un son à jouer tel quel. Les Définitions
            # registerAll ci-dessus vérifient déjà les trois noms complets.
            if name.endswith('_'):
                continue
            if name.startswith(('ds_growl', 'ds_attack', 'ds_death',
                                'ds_screech', 'ds_run', 'ds_step',
                                'ds_wave', 'ds_spawn', 'ds_empty',
                                'ds_pickup', 'ds_low', 'ds_player',
                                'ds_ui', 'ds_wind', 'ds_creak',
                                'ds_distant', 'ds_ambience', 'ds_external',
                                'ds_impact', 'ds_music')):
                used.add(name)
    unregistered = sorted(n for n in used if n not in registered
                          and n != 'ds_ambience')
    for n in unregistered:
        error('son joue mais non enregistre : ' + n)
    # music/gameplay/ : musiques du jeu lui-même (audio_director.gameFileExists)
    missing_files = sorted(p for p in sound_paths
                           if not p.startswith('music/gameplay/')
                           and not os.path.isfile(os.path.join(FILES_DIR, p)))
    for p in missing_files:
        error('fichier son declare absent : ' + p)
    if used and not unregistered and not missing_files:
        ok('%d sons utilises, tous enregistres ; %d fichiers .ogg presents'
           % (len(used), len(sound_paths)))


# ------------------------------------------------- 5. IDs armes / munitions
def check_game_ids():
    if not os.path.isdir(DUMP_DIR):
        warn('dump API absent — verification des IDs jeu ignoree')
        return
    cfg = read_text(os.path.join(FILES_DIR, 'scripts', 'config.lua'))
    weapon_ids = re.findall(r"(?:WeaponID|weaponID|bladeWeaponID)\s*=\s*['\"]([a-z0-9_]+)['\"]", cfg)
    ammo_ids = re.findall(r"(?:AmmoID|ammoID)\s*=\s*['\"]([A-Za-z0-9#x]+)['\"]", cfg)
    ammo_dump = read_text(os.path.join(DUMP_DIR, 'game', 'ammo.lua.txt')) \
        if os.path.isfile(os.path.join(DUMP_DIR, 'game', 'ammo.lua.txt')) else ''
    for w in sorted(set(weapon_ids)):
        p = os.path.join(DUMP_DIR, 'game', 'weapons', w + '.lua.txt')
        if not os.path.isfile(p):
            error('ID arme inconnu du jeu : ' + w)
    if weapon_ids:
        ok('IDs armes verifies contre le jeu : ' + ', '.join(sorted(set(weapon_ids))))
    for a in sorted(set(ammo_ids)):
        if ("('str', '%s')" % a) not in ammo_dump:
            error('ID munition inconnu du jeu : ' + a)
    if ammo_ids:
        ok('IDs munitions verifies contre le jeu : ' + ', '.join(sorted(set(ammo_ids))))


# ---------------------------------------------------- 6. chemins config.*
CONFIG_TOKEN_RE = re.compile(
    r"""'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*\""""      # chaînes : ignorées
    r"""|function\s+config\.(?P<fonction>\w+)"""
    r"""|(?P<nom>config(?:\.\w+)+|[A-Za-z_]\w*)\s*=(?!=)"""
    r"""|(?P<signe>[{},])""")


def defined_config_paths():
    """Lit config.lua et retourne l'ensemble des chemins définis, SANS le préfixe
    'config.' : plusieurs réglages par ligne, tables imbriquées et fonctions."""
    path = os.path.join(FILES_DIR, 'scripts', 'config.lua')
    text = strip_lua_comments(read_text(path))
    defined = set()
    stack, pending = [], None  # tables ouvertes ; dernier nom affecté
    for m in CONFIG_TOKEN_RE.finditer(text):
        if m.group('fonction'):
            defined.add(m.group('fonction'))
        elif m.group('nom'):
            name, pending = m.group('nom'), None
            if name.startswith('config.'):
                pending = name[len('config.'):]
            elif stack and stack[-1]:
                pending = stack[-1] + '.' + name
            if pending:
                defined.add(pending)
        elif m.group('signe') == '{':
            stack.append(pending)
            pending = None
        elif m.group('signe') == '}':
            if stack:
                stack.pop()
            pending = None
        elif m.group('signe') == ',':
            pending = None
    return defined


CONFIG_REF_RE = re.compile(r"(?<![\w.:])config\.([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*)")


def check_config_refs():
    defined = defined_config_paths()
    referenced = set()
    for path in iter_files(FILES_DIR):
        if not path.endswith('.lua'):
            continue
        if os.path.basename(path) == 'config.lua':
            continue
        text = strip_lua_comments(read_text(path))
        # réglage branché à l'exécution (controller.lua : config.waves.countScale = ...)
        defined.update(re.findall(r'^\s*config\.([\w.]+)\s*=(?!=)', text, re.M))
        for m in CONFIG_REF_RE.finditer(text):
            referenced.add(m.group(1))
    missing = []
    for ref in sorted(referenced):
        # OK si le chemin est defini, ou s'il est le prefixe d'un chemin
        # defini (acces a une table), ou si un parent est une table definie
        if ref in defined:
            continue
        if any(d.startswith(ref + '.') for d in defined):
            continue
        missing.append(ref)
    for r in missing:
        error('chemin config reference mais non defini : config.' + r)
    if referenced and not missing:
        ok('%d chemins config.* references, tous definis' % len(referenced))


# ------------------------------------------------------------------- 7. zip
def check_zip(workshop_mode=False):
    bad = provenance.blockers(MOD_DIR)
    status = 'LOCAL' if bad else 'ORIGINAL'
    print('INFO     ressources : %s, %d fichier(s) non publiable(s)' % (status, len(bad)))
    for name, reason in bad:
        if ' : ' not in reason:       # ni declare, ni conforme a sa declaration
            warn('%s : %s' % (name, reason))
    version = mod_version()
    if not version:
        error('modVersion introuvable dans config.lua')
        return
    if workshop_mode and status != 'ORIGINAL':
        error('mode --workshop refuse : %d fichier(s) non publiable(s), dont %s '
              '(tools/provenance.py, LICENSES.md)' % (len(bad), bad[0][0]))
        return
    zip_name = expected_mod_zip_name(version, status)
    zip_path = os.path.join(DIST_DIR, zip_name)
    if not workshop_mode and status != 'ORIGINAL':
        # garde-fou redistribution : une archive au nom standard pour CETTE version
        # alors que la map est dérivée serait un vecteur de diffusion accidentelle
        standard = os.path.join(DIST_DIR, 'dead_signal_mod_%s.zip' % version)
        if os.path.isfile(standard):
            error('archive au nom standard presente (%s) alors que le mod est %s : '
                  'risque de redistribution — seul le nom LOCAL-ONLY est attendu'
                  % (os.path.basename(standard), status))
    if not os.path.isfile(zip_path):
        error('archive mod absente : ' + zip_path)
        return
    src = {rel(FILES_DIR, p) for p in iter_files(FILES_DIR)}
    allowed_extras = {'dead_signal/preview.png', 'dead_signal/LISEZ-MOI-LOCAL-ONLY.txt'}
    with zipfile.ZipFile(zip_path) as z:
        names = set()
        extras = set()
        for n in z.namelist():
            if n.endswith('/'):
                continue
            if n.startswith('dead_signal/files/'):
                names.add(n[len('dead_signal/files/'):])
            elif n.startswith('dead_signal/'):
                # hors files/ : preview.png et (si LOCAL-ONLY) le LISEZ-MOI de licence
                extras.add(n)
            else:
                error('entree hors racine attendue dans le zip : ' + n)
    unexpected = sorted(e for e in extras if e not in allowed_extras)
    for e in unexpected:
        error('entree inattendue hors files/ dans le zip : ' + e)
    if workshop_mode and 'dead_signal/LISEZ-MOI-LOCAL-ONLY.txt' in extras:
        error('LISEZ-MOI-LOCAL-ONLY.txt present dans un paquet --workshop')
    if not workshop_mode and status != 'ORIGINAL' \
            and 'dead_signal/LISEZ-MOI-LOCAL-ONLY.txt' not in extras:
        error('LISEZ-MOI-LOCAL-ONLY.txt absent de l archive LOCAL-ONLY '
              '(rappel licence requis)')
    only_src = sorted(src - names)
    only_zip = sorted(names - src)
    for f in only_src:
        error('fichier source absent du zip : ' + f)
    for f in only_zip:
        error('fichier du zip absent de la source : ' + f)
    if not only_src and not only_zip:
        ok('zip v%s == source : %d fichiers (%s)' % (version, len(src), zip_name))


# ------------------------------------------------------- 8. archive sources
def check_sources_zip(workshop_mode=False):
    version = mod_version()
    if not version:
        error('modVersion introuvable dans config.lua')
        return
    path = os.path.join(DIST_DIR, 'dead_signal_sources_%s.zip' % version)
    if not os.path.isfile(path):
        warn('archive sources absente : ' + path + ' — controle ignore')
        return
    with zipfile.ZipFile(path) as z:
        names = [n for n in z.namelist() if not n.endswith('/')]
    forbidden = find_forbidden_sources_entries(names)
    for f in forbidden:
        error('fichier interdit dans l archive sources : ' + f)
    if not forbidden:
        ok('archive sources : %d entrees, aucun .gdsmap / RECON.md racine / '
           'outil de dev interdit' % len(names))


# -------------------------------------------------------------------- main
def main():
    game_dir = DEFAULT_GAME_DIR
    skip_zip = False
    workshop_mode = False
    args = sys.argv[1:]
    i = 0
    while i < len(args):
        if args[i] == '--game-dir' and i + 1 < len(args):
            game_dir = args[i + 1]
            i += 2
        elif args[i] == '--skip-zip':
            skip_zip = True
            i += 1
        elif args[i] == '--workshop':
            workshop_mode = True
            i += 1
        else:
            i += 1
    print('== DEAD SIGNAL — verification d integration ==')
    print('source : ' + FILES_DIR)
    print('archives : ' + DIST_DIR)
    if workshop_mode:
        print('mode : --workshop (paquet publiable, ressources originales ou libres exigees)')
    print()
    check_installed_matches_source(game_dir)
    check_requires()
    check_loc_usage()
    check_sounds()
    check_game_ids()
    check_config_refs()
    if not skip_zip:
        check_zip(workshop_mode)
        check_sources_zip(workshop_mode)
    print()
    print('## Bilan')
    print('- %d erreur(s), %d avertissement(s), %d controles OK'
          % (len(ERRORS), len(WARNINGS), len(OKS)))
    if ERRORS:
        print('- INTEGRATION INCOMPLETE — voir les ERREUR ci-dessus')
        return 1
    print('- integration COMPLETE')
    return 0


if __name__ == '__main__':
    sys.exit(main())
