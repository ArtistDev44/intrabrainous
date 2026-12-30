#!/usr/bin/env python3
"""DEAD SIGNAL : origine de chaque ressource livrée, et droit de la publier.

ASSET_PROVENANCE.txt a une ligne par fichier livré autre que du code :
    STATUT empreinte_sha256 chemin | source
Tout est refusé par défaut : un fichier absent de la liste, modifié depuis sa
déclaration, ou dont le statut n'est pas publiable bloque package.sh --workshop.
Seule exception : EXCEPTIONS, un fichier approuvé un par un par l'auteur du mod.

Usage : provenance.py                 bilan ; code 0 si tout est publiable, 1 sinon
        provenance.py --declare STATUT [--source TEXTE] chemin...
"""
import argparse
import hashlib
import os
import sys

MOD = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
PUBLISHABLE = {'ORIGINAL', 'CC0', 'PUBLIC_DOMAIN'}
# CC_BY : publiable à condition de citer l'auteur dans le jeu ; bloqué tant que l'auteur du mod n'a pas dit oui.
STATUSES = PUBLISHABLE | {'CC_BY', 'DERIVED_GAME', 'DERIVED_WORKSHOP', 'UNKNOWN'}
# Approuvé par l'auteur du mod le 25/12/2026 : l'image de présentation, faite avec un tableau du jeu.
# L'accord vaut pour cette image exacte ; la moindre modification redemande son accord.
EXCEPTIONS = {'preview.png': 'e7e5dfb953d82d80608ece5f9fd69249c088f733e1222b1d512269e5923add69'}
HEADER = """# DEAD SIGNAL — origine des ressources livrées (tools/provenance.py --declare)
# STATUT empreinte_sha256 chemin | source
# Publiables : ORIGINAL, CC0, PUBLIC_DOMAIN. Tout le reste bloque package.sh --workshop,
# sauf l'image approuvée par EXCEPTIONS dans tools/provenance.py.
"""


def sha256(path):
    with open(path, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


def shipped(mod=MOD):
    """Fichiers livrés autres que du code : ceux que package.sh met dans l'archive."""
    found = ['preview.png'] if os.path.isfile(os.path.join(mod, 'preview.png')) else []
    for base, dirs, names in os.walk(os.path.join(mod, 'files')):
        dirs[:] = [d for d in dirs if d != '__pycache__']
        for name in names:
            if not name.endswith(('.lua', '.pyc')):
                found.append(os.path.relpath(os.path.join(base, name), mod).replace(os.sep, '/'))
    return sorted(found)


def read(mod=MOD):
    entries = {}
    path = os.path.join(mod, 'ASSET_PROVENANCE.txt')
    if os.path.isfile(path):
        with open(path, encoding='utf-8') as f:
            for line in f:
                if line.strip() and not line.startswith('#'):
                    left, _, source = line.rstrip('\n').partition(' | ')
                    status, digest, name = left.split(' ', 2)
                    entries[name] = (status, digest, source)
    return entries


def blockers(mod=MOD):
    """[(chemin, raison)] de tout ce qui interdit la publication."""
    entries, bad = read(mod), []
    for name in shipped(mod):
        status, digest, source = entries.get(name, (None, None, None))
        if status is None:
            bad.append((name, 'origine non déclarée'))
        elif digest != sha256(os.path.join(mod, name)):
            bad.append((name, 'modifié depuis sa déclaration'))
        elif status not in PUBLISHABLE and not (status == 'DERIVED_GAME' and EXCEPTIONS.get(name) == digest):
            bad.append((name, '%s : %s' % (status, source)))
    return bad


def declare(status, names, source, mod=MOD):
    entries = read(mod)
    for name in names:
        name = os.path.relpath(os.path.abspath(name), mod).replace(os.sep, '/')
        if name not in shipped(mod):
            sys.exit('ERREUR : %s ne fait pas partie des fichiers livrés' % name)
        entries[name] = (status, sha256(os.path.join(mod, name)), source)
    kept = set(shipped(mod))
    with open(os.path.join(mod, 'ASSET_PROVENANCE.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(HEADER)
        for name in sorted(kept & set(entries)):
            f.write('%s %s %s | %s\n' % (*entries[name][:2], name, entries[name][2]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--declare', choices=sorted(STATUSES))
    ap.add_argument('--source', default='')
    ap.add_argument('paths', nargs='*')
    args = ap.parse_args()
    if args.declare:
        declare(args.declare, args.paths, args.source)
        return 0
    bad = blockers()
    for name, reason in bad:
        print('NON PUBLIABLE  %s — %s' % (name, reason))
    print('%d fichier(s) livré(s), %d non publiable(s)' % (len(shipped()), len(bad)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
